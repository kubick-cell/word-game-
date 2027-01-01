local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local HS = game:GetService("HttpService")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local env = (getgenv and getgenv()) or _G

if env.__MS_STOP then
    pcall(env.__MS_STOP)
end

local CFG_FILE = "ms_solver_cfg.json"
local CFG = {
    showMines = true,
    showSafe = true,
    showProbs = true,
    showBest = true,
    showWrong = true,
    antiMine = false,
    autoFlag = false,
    flagMethod = 1, -- 1=Click(ЛКМ), 2=Click(ПКМ), 3=PlaceFlag
    flagDist = 26,
    flagDelay = 0.14,
    tileAlpha = 0.45,
    hideFab = false,
    menuX = 0.50, menuY = 0.45,
    fabX = 0.06, fabY = 0.14,
}

pcall(function()
    if isfile and isfile(CFG_FILE) then
        local t = HS:JSONDecode(readfile(CFG_FILE))
        if type(t) == "table" then
            for k, v in pairs(CFG) do
                if type(t[k]) == type(v) then CFG[k] = t[k] end
            end
        end
    end
end)

local function saveCfg()
    pcall(function()
        if writefile then writefile(CFG_FILE, HS:JSONEncode(CFG)) end
    end)
end

local alive = true
local conns = {}
local function bind(sig, fn)
    local c = sig:Connect(fn)
    conns[#conns + 1] = c
    return c
end

local placeFlagRemote = nil
pcall(function()
    local ev = RS:FindFirstChild("Events")
    local fe = ev and ev:FindFirstChild("FlagEvents")
    placeFlagRemote = fe and fe:FindFirstChild("PlaceFlag")
end)

-- Контейнер подсветок — ScreenGui с ResetOnSpawn = false, чтобы не удалялся при смерти
local visContainer = nil
local function getVisContainer()
    if visContainer and visContainer.Parent then
        return visContainer
    end
    local old = PG:FindFirstChild("MsSolverVisuals")
    if old then old:Destroy() end
    local sg = Instance.new("ScreenGui")
    sg.Name = "MsSolverVisuals"
    sg.ResetOnSpawn = false
    sg.Parent = PG
    visContainer = sg
    return sg
end
getVisContainer()

local barFolder = nil
local function getBarFolder()
    if barFolder and barFolder.Parent then
        return barFolder
    end
    local old = workspace:FindFirstChild("_MS_Barriers")
    if old then old:Destroy() end
    local f = Instance.new("Folder")
    f.Name = "_MS_Barriers"
    f.Parent = workspace
    barFolder = f
    return f
end
getBarFolder()

local Board = {
    partsRef = nil,
    count = 0,
    tiles = {},
    grid = {},
    step = 5,
    overlays = {},
    barriers = {},
    lastFlagTry = {},
    lastGlobalFlag = 0,
    stats = { mines = 0, safe = 0, probs = 0, wrong = 0 },
}

local function clearVisuals()
    for _, sg in pairs(Board.overlays) do
        pcall(function() sg:Destroy() end)
    end
    table.clear(Board.overlays)
    for _, b in pairs(Board.barriers) do
        pcall(function() b:Destroy() end)
    end
    table.clear(Board.barriers)
    table.clear(Board.lastFlagTry)
end

local function rebuildBoard(partsFolder)
    clearVisuals()
    Board.partsRef = partsFolder
    Board.tiles = {}
    Board.grid = {}

    local children = partsFolder:GetChildren()
    Board.count = #children
    local step = 5
    for _, p in ipairs(children) do
        if p:IsA("BasePart") then
            step = math.max(1, math.floor(p.Size.X + 0.5))
            break
        end
    end
    Board.step = step

    local id = 0
    for _, p in ipairs(children) do
        if p:IsA("BasePart") then
            id = id + 1
            local gx = math.floor(p.Position.X / step + 0.5)
            local gz = math.floor(p.Position.Z / step + 0.5)
            local key = gx * 10000 + gz
            local tile = {
                id = id, part = p, gx = gx, gz = gz,
                lbl = nil, cd = p:FindFirstChildOfClass("ClickDetector"),
                open = false, num = nil, flagged = false,
                nbrs = {},
            }
            Board.tiles[id] = tile
            Board.grid[key] = tile
        end
    end

    for _, t in ipairs(Board.tiles) do
        for dx = -1, 1 do
            for dz = -1, 1 do
                if dx ~= 0 or dz ~= 0 then
                    local nb = Board.grid[(t.gx + dx) * 10000 + (t.gz + dz)]
                    if nb then t.nbrs[#t.nbrs + 1] = nb.id end
                end
            end
        end
    end
end

local function getBoardFolder()
    local f = workspace:FindFirstChild("Flag")
    return f and f:FindFirstChild("Parts")
end

-- Математический решатель (детерминированный + точный перебор компонент)
local function solveBoard()
    local tiles = Board.tiles
    local known = {} -- [id] = 0 (безоп) или 1 (мина)
    local probs = {} -- [id] = 0..1

    for _, t in ipairs(tiles) do
        if t.part and t.part.Parent then
            if not t.lbl or not t.lbl.Parent then
                t.lbl = t.part:FindFirstChildWhichIsA("TextLabel", true)
            end
            local isOpen, numVal = false, nil
            if t.lbl and t.lbl.Parent then
                local sg = t.lbl:FindFirstAncestorOfClass("SurfaceGui")
                if t.lbl.Visible and (not sg or sg.Enabled) then
                    local txt = t.lbl.Text
                    if txt == "" then
                        isOpen = true
                        numVal = 0
                    else
                        local n = tonumber(txt)
                        if n and n >= 0 and n <= 8 then
                            isOpen = true
                            numVal = n
                        end
                    end
                end
            end
            if isOpen then
                t.open = true
                t.num = numVal
                t.flagged = false
            else
                t.open = false
                t.num = nil
                t.flagged = (t.part:FindFirstChildWhichIsA("Model") ~= nil)
            end
        end
    end

    local rawCons = {}
    for _, t in ipairs(tiles) do
        if t.open and t.num and t.num > 0 then
            local closed = {}
            for _, nid in ipairs(t.nbrs) do
                if not tiles[nid].open then
                    closed[#closed + 1] = nid
                end
            end
            if #closed > 0 then
                rawCons[#rawCons + 1] = { vars = closed, num = t.num }
            end
        end
    end

    -- Фаза 1: базовая логика + перекрытия
    local changed = true
    local activeCons = {}
    local iter = 0
    while changed and iter < 40 do
        changed = false
        iter = iter + 1
        activeCons = {}

        for _, rc in ipairs(rawCons) do
            local rem = rc.num
            local unk = {}
            for _, vid in ipairs(rc.vars) do
                local k = known[vid]
                if k == 1 then
                    rem = rem - 1
                elseif k == nil then
                    unk[#unk + 1] = vid
                end
            end
            if #unk > 0 and rem >= 0 and rem <= #unk then
                if rem == 0 then
                    for _, vid in ipairs(unk) do known[vid] = 0 end
                    changed = true
                elseif rem == #unk then
                    for _, vid in ipairs(unk) do known[vid] = 1 end
                    changed = true
                else
                    local set = {}
                    for _, vid in ipairs(unk) do set[vid] = true end
                    activeCons[#activeCons + 1] = { vars = unk, set = set, rem = rem }
                end
            end
        end

        if not changed and #activeCons > 1 then
            local varToCons = {}
            for ci, c in ipairs(activeCons) do
                for _, vid in ipairs(c.vars) do
                    local list = varToCons[vid]
                    if not list then list = {}; varToCons[vid] = list end
                    list[#list + 1] = ci
                end
            end
            local checkedPair = {}
            for _, list in pairs(varToCons) do
                for i = 1, #list do
                    for j = i + 1, #list do
                        local a, b = list[i], list[j]
                        if a > b then a, b = b, a end
                        local pk = a * 10000 + b
                        if not checkedPair[pk] then
                            checkedPair[pk] = true
                            local ca, cb = activeCons[a], activeCons[b]
                            local onlyA, onlyB = {}, {}
                            for _, v in ipairs(ca.vars) do
                                if not cb.set[v] then onlyA[#onlyA + 1] = v end
                            end
                            for _, v in ipairs(cb.vars) do
                                if not ca.set[v] then onlyB[#onlyB + 1] = v end
                            end
                            if #onlyA + #onlyB > 0 then
                                local diff = cb.rem - ca.rem
                                if diff == #onlyB then
                                    for _, v in ipairs(onlyB) do known[v] = 1 end
                                    for _, v in ipairs(onlyA) do known[v] = 0 end
                                    changed = true
                                elseif -diff == #onlyA then
                                    for _, v in ipairs(onlyA) do known[v] = 1 end
                                    for _, v in ipairs(onlyB) do known[v] = 0 end
                                    changed = true
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Фаза 2: точный перебор компонент (50/50, 33/67 и т.д.)
    if #activeCons > 0 then
        local varCons = {}
        local frontierVars = {}
        for ci, c in ipairs(activeCons) do
            for _, vid in ipairs(c.vars) do
                local list = varCons[vid]
                if not list then
                    list = {}
                    varCons[vid] = list
                    frontierVars[#frontierVars + 1] = vid
                end
                list[#list + 1] = ci
            end
        end

        local visitedV = {}
        local visitedC = {}
        for _, startV in ipairs(frontierVars) do
            if not visitedV[startV] then
                local compV, compC = {}, {}
                local q = { startV }
                visitedV[startV] = true
                local head = 1
                while head <= #q do
                    local v = q[head]; head = head + 1
                    compV[#compV + 1] = v
                    for _, ci in ipairs(varCons[v]) do
                        if not visitedC[ci] then
                            visitedC[ci] = true
                            compC[#compC + 1] = ci
                            for _, nv in ipairs(activeCons[ci].vars) do
                                if not visitedV[nv] then
                                    visitedV[nv] = true
                                    q[#q + 1] = nv
                                end
                            end
                        end
                    end
                end

                local exactDone = false
                if #compV <= 22 then
                    table.sort(compV, function(a, b) return #varCons[a] > #varCons[b] end)
                    local nV, nC = #compV, #compC
                    local cMap = {}
                    local need, left = {}, {}
                    for i, ci in ipairs(compC) do
                        cMap[ci] = i
                        need[i] = activeCons[ci].rem
                        left[i] = #activeCons[ci].vars
                    end
                    local vTouch = {}
                    for i, vid in ipairs(compV) do
                        local arr = {}
                        for _, ci in ipairs(varCons[vid]) do
                            arr[#arr + 1] = cMap[ci]
                        end
                        vTouch[i] = arr
                    end

                    local assign, mineHits = {}, {}
                    for i = 1, nV do mineHits[i] = 0 end
                    local totalSol, steps, aborted = 0, 0, false
                    local MAX_STEPS = 35000

                    local function dfs(idx)
                        steps = steps + 1
                        if steps > MAX_STEPS then aborted = true; return end
                        if idx > nV then
                            totalSol = totalSol + 1
                            for i = 1, nV do
                                if assign[i] == 1 then mineHits[i] = mineHits[i] + 1 end
                            end
                            return
                        end
                        local touch = vTouch[idx]
                        for val = 0, 1 do
                            local ok = true
                            for k = 1, #touch do
                                local ci = touch[k]
                                local nn = need[ci] - val
                                local nl = left[ci] - 1
                                if nn < 0 or nn > nl then ok = false; break end
                            end
                            if ok then
                                for k = 1, #touch do
                                    local ci = touch[k]
                                    need[ci] = need[ci] - val
                                    left[ci] = left[ci] - 1
                                end
                                assign[idx] = val
                                dfs(idx + 1)
                                for k = 1, #touch do
                                    local ci = touch[k]
                                    need[ci] = need[ci] + val
                                    left[ci] = left[ci] + 1
                                end
                                if aborted then return end
                            end
                        end
                    end

                    dfs(1)
                    if not aborted and totalSol > 0 then
                        exactDone = true
                        for i, vid in ipairs(compV) do
                            local p = mineHits[i] / totalSol
                            if mineHits[i] == 0 then
                                known[vid] = 0
                            elseif mineHits[i] == totalSol then
                                known[vid] = 1
                            else
                                probs[vid] = p
                            end
                        end
                    end
                end

                if not exactDone then
                    for _, vid in ipairs(compV) do
                        local sum, cnt = 0, 0
                        for _, ci in ipairs(varCons[vid]) do
                            local c = activeCons[ci]
                            sum = sum + (c.rem / #c.vars)
                            cnt = cnt + 1
                        end
                        probs[vid] = math.clamp(sum / math.max(1, cnt), 0.01, 0.99)
                    end
                end
            end
        end
    end

    return known, probs
end
local function setOverlay(tile, col, txt, txtCol)
    local sg = Board.overlays[tile.id]
    if not col then
        if sg and sg.Parent then sg.Enabled = false end
        return
    end
    local vc = getVisContainer()
    if not sg or not sg.Parent or sg.Parent ~= vc then
        if sg then pcall(function() sg:Destroy() end) end
        sg = Instance.new("SurfaceGui")
        sg.Name = "Ov_" .. tile.id
        sg.Face = Enum.NormalId.Top
        sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
        sg.PixelsPerStud = 30
        sg.LightInfluence = 0
        sg.ClipsDescendants = true
        sg.Adornee = tile.part
        sg.Parent = vc

        local bg = Instance.new("Frame")
        bg.Name = "Bg"
        bg.Size = UDim2.fromScale(1, 1)
        bg.BorderSizePixel = 0
        bg.Parent = sg

        local lbl = Instance.new("TextLabel")
        lbl.Name = "Lbl"
        lbl.Size = UDim2.fromScale(0.92, 0.92)
        lbl.Position = UDim2.fromScale(0.04, 0.04)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamBold
        lbl.TextScaled = true
        lbl.TextStrokeTransparency = 0.25
        lbl.TextStrokeColor3 = Color3.new(0, 0, 0)
        lbl.Parent = bg

        Board.overlays[tile.id] = sg
    end
    sg.Adornee = tile.part
    sg.Enabled = true
    local bg = sg.Bg
    bg.BackgroundColor3 = col
    bg.BackgroundTransparency = math.clamp(CFG.tileAlpha, 0.1, 0.9)
    local lbl = bg.Lbl
    lbl.Text = txt or ""
    lbl.TextColor3 = txtCol or Color3.new(1, 1, 1)
end

local function setBarrier(tile, on)
    local bar = Board.barriers[tile.id]
    if not on then
        if bar then pcall(function() bar:Destroy() end); Board.barriers[tile.id] = nil end
        return
    end
    local bf = getBarFolder()
    if not bar or not bar.Parent or bar.Parent ~= bf then
        if bar then pcall(function() bar:Destroy() end) end
        bar = Instance.new("Part")
        bar.Name = "B_" .. tile.id
        bar.Anchored = true
        bar.CanCollide = true
        bar.CanTouch = false
        bar.CanQuery = false
        bar.Transparency = 1
        bar.Size = Vector3.new(Board.step - 0.3, 5.5, Board.step - 0.3)
        bar.Position = tile.part.Position + Vector3.new(0, Board.step * 0.5 + 2.75, 0)
        bar.Parent = bf
        Board.barriers[tile.id] = bar
    end
end

local function tryPlaceFlag(tile, dist)
    local now = os.clock()
    if now - Board.lastGlobalFlag < CFG.flagDelay then return false end
    if now - (Board.lastFlagTry[tile.id] or 0) < 1.2 then return false end

    Board.lastFlagTry[tile.id] = now
    Board.lastGlobalFlag = now

    local m = CFG.flagMethod
    if m == 1 or m == 2 then
        local cd = tile.cd
        if not cd or not cd.Parent then
            cd = tile.part:FindFirstChildOfClass("ClickDetector")
            tile.cd = cd
        end
        if cd and fireclickdetector then
            pcall(function()
                if m == 2 then
                    fireclickdetector(cd, dist, "RightMouseClick")
                else
                    fireclickdetector(cd, dist)
                end
            end)
            return true
        end
    elseif m == 3 and placeFlagRemote then
        pcall(function() placeFlagRemote:FireServer(tile.part) end)
        return true
    end
    return false
end

local statusLbl = nil

local function updateTick()
    local pf = getBoardFolder()
    if not pf then
        clearVisuals()
        Board.partsRef = nil
        Board.count = 0
        Board.tiles = {}
        if statusLbl then statusLbl.Text = "Ожидание поля..." end
        return
    end
    local first = Board.tiles[1]
    local stale = (not first) or (not first.part) or (first.part.Parent ~= pf)
    if pf ~= Board.partsRef or #pf:GetChildren() ~= Board.count or stale then
        rebuildBoard(pf)
    end

    local known, probs = solveBoard()
    local hrp = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    local pPos = hrp and hrp.Position

    local hasSafe = false
    for _, v in pairs(known) do
        if v == 0 then hasSafe = true; break end
    end

    local bestId, bestProb = nil, 2
    for id, p in pairs(probs) do
        if p < bestProb then
            bestProb = p
            bestId = id
        end
    end

    local cMine, cSafe, cProb, cWrong = 0, 0, 0, 0
    local flagQueue = {}

    for _, t in ipairs(Board.tiles) do
        if not t.open then
            local k = known[t.id]
            local pr = probs[t.id]

            if k == 1 then
                cMine = cMine + 1
                if CFG.showMines then
                    setOverlay(t, Color3.fromRGB(220, 45, 45), t.flagged and "🚩" or "💣", Color3.new(1, 1, 1))
                else
                    setOverlay(t, nil)
                end
                setBarrier(t, CFG.antiMine)
                if CFG.autoFlag and not t.flagged and pPos then
                    local d = (t.part.Position - pPos).Magnitude
                    if d <= CFG.flagDist then
                        flagQueue[#flagQueue + 1] = { tile = t, dist = d }
                    end
                end
            elseif k == 0 then
                cSafe = cSafe + 1
                setBarrier(t, false)
                if t.flagged and CFG.showWrong then
                    cWrong = cWrong + 1
                    setOverlay(t, Color3.fromRGB(245, 195, 35), "! ФЛАГ", Color3.fromRGB(255, 255, 255))
                elseif CFG.showSafe then
                    setOverlay(t, Color3.fromRGB(45, 200, 95), "✓", Color3.new(1, 1, 1))
                else
                    setOverlay(t, nil)
                end
            elseif pr then
                cProb = cProb + 1
                setBarrier(t, false)
                if CFG.showProbs or (CFG.showBest and t.id == bestId) then
                    local bp = math.floor(pr * 100 + 0.5)
                    local sp = 100 - bp
                    if CFG.showBest and t.id == bestId and not hasSafe then
                        setOverlay(t, Color3.fromRGB(40, 185, 235), "★" .. bp .. "%\n✓" .. sp .. "%", Color3.new(1, 1, 1))
                    elseif CFG.showProbs then
                        local col = Color3.fromRGB(
                            math.floor(235 * math.min(1, pr * 1.4 + 0.35)),
                            math.floor(195 * (1 - pr * 0.75)),
                            45
                        )
                        setOverlay(t, col, "💣" .. bp .. "%\n✓" .. sp .. "%", Color3.new(1, 1, 1))
                    else
                        setOverlay(t, nil)
                    end
                else
                    setOverlay(t, nil)
                end
            else
                setOverlay(t, nil)
                setBarrier(t, false)
            end
        else
            setOverlay(t, nil)
            setBarrier(t, false)
        end
    end

    if #flagQueue > 0 then
        table.sort(flagQueue, function(a, b) return a.dist < b.dist end)
        for _, item in ipairs(flagQueue) do
            if tryPlaceFlag(item.tile, item.dist) then break end
        end
    end

    Board.stats = { mines = cMine, safe = cSafe, probs = cProb, wrong = cWrong }
    if statusLbl then
        statusLbl.Text = string.format("💣%d  ✓%d  ?%d  !%d", cMine, cSafe, cProb, cWrong)
    end
end

-- === ИНТЕРФЕЙС ===
local oldGui = PG:FindFirstChild("MsSolverGui")
if oldGui then oldGui:Destroy() end
local gui = Instance.new("ScreenGui")
gui.Name = "MsSolverGui"
gui.ResetOnSpawn = false
gui.DisplayOrder = 998
gui.Parent = PG

local function mk(cls, props, parent)
    local o = Instance.new(cls)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local function round(p, r)
    mk("UICorner", { CornerRadius = UDim.new(0, r or 8) }, p)
end
local function vpSize()
    local c = workspace.CurrentCamera
    return (c and c.ViewportSize) or Vector2.new(1000, 600)
end

local BG = Color3.fromRGB(26, 28, 36)
local BTN = Color3.fromRGB(48, 52, 66)
local TXT = Color3.fromRGB(240, 240, 245)
local BLUE = Color3.fromRGB(60, 110, 230)
local GREEN = Color3.fromRGB(40, 135, 80)
local RED = Color3.fromRGB(135, 50, 50)
local GOLD = Color3.fromRGB(205, 155, 35)

local function makeDrag(hit, target, kx, ky, onTap)
    local inp, sp, si, moved
    hit.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            inp, sp, si, moved = i, target.Position, i.Position, false
        end
    end)
    bind(UIS.InputChanged, function(i)
        if not inp then return end
        local isT = inp.UserInputType == Enum.UserInputType.Touch and i == inp
        local isM = inp.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseMovement
        if isT or isM then
            local d = i.Position - si
            if d.Magnitude > 6 then moved = true end
            if moved then
                local vp = vpSize()
                local nx = math.clamp(sp.X.Scale + d.X / math.max(1, vp.X), 0.04, 0.96)
                local ny = math.clamp(sp.Y.Scale + d.Y / math.max(1, vp.Y), 0.05, 0.95)
                target.Position = UDim2.fromScale(nx, ny)
            end
        end
    end)
    bind(UIS.InputEnded, function(i)
        if inp == i then
            if moved then
                CFG[kx] = tonumber(string.format("%.4f", target.Position.X.Scale))
                CFG[ky] = tonumber(string.format("%.4f", target.Position.Y.Scale))
                saveCfg()
            elseif onTap then
                onTap()
            end
            inp = nil
        end
    end)
end

local root = mk("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(CFG.menuX, CFG.menuY),
    Size = UDim2.fromOffset(248, 290),
    BackgroundColor3 = BG,
    BorderSizePixel = 0,
    Active = true,
}, gui)
round(root, 8)

local title = mk("TextLabel", {
    Size = UDim2.new(1, 0, 0, 26),
    BackgroundColor3 = BLUE,
    Active = true,
    Text = "  Minesweeper Solver",
    TextColor3 = TXT,
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextXAlignment = Enum.TextXAlignment.Left,
}, root)
round(title, 8)
makeDrag(title, root, "menuX", "menuY", nil)

local function tbtn(txt, x)
    return mk("TextButton", {
        Size = UDim2.fromOffset(26, 26),
        Position = UDim2.new(1, x, 0, 0),
        BackgroundTransparency = 1,
        Text = txt,
        TextColor3 = TXT,
        Font = Enum.Font.GothamBold,
        TextSize = 15,
    }, title)
end
local closeBtn = tbtn("✕", -26)
local minBtn = tbtn("–", -52)

statusLbl = mk("TextLabel", {
    Position = UDim2.fromOffset(0, 28),
    Size = UDim2.new(1, 0, 0, 20),
    BackgroundTransparency = 1,
    Text = "Запуск...",
    TextColor3 = TXT,
    Font = Enum.Font.GothamBold,
    TextSize = 12,
}, root)

local scroll = mk("ScrollingFrame", {
    Position = UDim2.fromOffset(0, 50),
    Size = UDim2.new(1, 0, 1, -54),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 4,
    CanvasSize = UDim2.fromOffset(0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, root)
mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, scroll)
mk("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 10), PaddingBottom = UDim.new(0, 6) }, scroll)

local fab = mk("TextButton", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(CFG.fabX, CFG.fabY),
    Size = UDim2.fromOffset(38, 38),
    BackgroundColor3 = BLUE,
    Text = "MS",
    TextColor3 = TXT,
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    AutoButtonColor = false,
    ZIndex = 20,
}, gui)
round(fab, 19)
local fabStroke = mk("UIStroke", { Color = TXT, Thickness = 1.5, Transparency = 0.4 }, fab)

local function syncFab()
    if (not root.Visible) and CFG.hideFab then
        fab.BackgroundTransparency = 1
        fab.TextTransparency = 1
        fabStroke.Transparency = 1
    else
        fab.BackgroundTransparency = 0.2
        fab.TextTransparency = 0
        fabStroke.Transparency = 0.4
    end
end

makeDrag(fab, fab, "fabX", "fabY", function()
    root.Visible = not root.Visible
    syncFab()
end)
minBtn.MouseButton1Click:Connect(function() root.Visible = false; syncFab() end)
closeBtn.MouseButton1Click:Connect(function() env.__MS_STOP() end)

local order, upds = 0, {}
local function nextO() order = order + 1; return order end

local function addBtn(txtFn, fn, colFn)
    local b = mk("TextButton", {
        Size = UDim2.new(1, 0, 0, 25),
        BackgroundColor3 = BTN,
        TextColor3 = TXT,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        LayoutOrder = nextO(),
    }, scroll)
    round(b, 6)
    local function upd()
        b.Text = txtFn()
        if colFn then b.BackgroundColor3 = colFn() end
    end
    upds[#upds + 1] = upd
    b.MouseButton1Click:Connect(function() fn(); for _, u in ipairs(upds) do u() end end)
    return b
end

local activeSlider = nil
local function addSlider(label, key, lo, hi, step, fmt)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = nextO() }, scroll)
    local lbl = mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        TextColor3 = TXT,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local track = mk("Frame", { Position = UDim2.new(0, 4, 0, 22), Size = UDim2.new(1, -8, 0, 8), BackgroundColor3 = BTN, BorderSizePixel = 0 }, row)
    round(track, 4)
    local fill = mk("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = BLUE, BorderSizePixel = 0 }, track)
    round(fill, 4)
    local hit = mk("Frame", { Position = UDim2.new(0, 0, 0, 14), Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, Active = true }, row)

    local function upd()
        local t = math.clamp((CFG[key] - lo) / (hi - lo), 0, 1)
        fill.Size = UDim2.new(t, 0, 1, 0)
        lbl.Text = label .. ": " .. fmt(CFG[key])
    end
    upds[#upds + 1] = upd

    local function setX(x)
        local w = track.AbsoluteSize.X
        if w <= 0 then return end
        local t = math.clamp((x - track.AbsolutePosition.X) / w, 0, 1)
        local v = math.floor((lo + (hi - lo) * t) / step + 0.5) * step
        CFG[key] = tonumber(string.format("%.3f", math.clamp(v, lo, hi)))
        for _, u in ipairs(upds) do u() end
    end
    hit.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            activeSlider = setX; setX(i.Position.X)
        end
    end)
end

bind(UIS.InputChanged, function(i)
    if activeSlider and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
        activeSlider(i.Position.X)
    end
end)
bind(UIS.InputEnded, function(i)
    if activeSlider and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1) then
        activeSlider = nil; saveCfg()
    end
end)

local METHODS = { "ClickDetector (ЛКМ)", "ClickDetector (ПКМ)", "PlaceFlag (Remote)" }

addBtn(function() return "Подсветка 100% мин: " .. (CFG.showMines and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.showMines = not CFG.showMines; saveCfg() end,
    function() return CFG.showMines and GREEN or RED end)

addBtn(function() return "Подсветка 100% безоп: " .. (CFG.showSafe and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.showSafe = not CFG.showSafe; saveCfg() end,
    function() return CFG.showSafe and GREEN or RED end)

addBtn(function() return "Проценты (50/50 и т.д.): " .. (CFG.showProbs and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.showProbs = not CFG.showProbs; saveCfg() end,
    function() return CFG.showProbs and GREEN or RED end)

addBtn(function() return "Лучший ход при 50/50: " .. (CFG.showBest and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.showBest = not CFG.showBest; saveCfg() end,
    function() return CFG.showBest and BLUE or BTN end)

addBtn(function() return "Ошибочные флаги (!): " .. (CFG.showWrong and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.showWrong = not CFG.showWrong; saveCfg() end,
    function() return CFG.showWrong and GOLD or BTN end)

addBtn(function() return "Барьер от бомб: " .. (CFG.antiMine and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.antiMine = not CFG.antiMine; saveCfg() end,
    function() return CFG.antiMine and GREEN or BTN end)

addBtn(function() return "Автофлаг (только 100%): " .. (CFG.autoFlag and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.autoFlag = not CFG.autoFlag; saveCfg() end,
    function() return CFG.autoFlag and GREEN or RED end)

addBtn(function() return "Способ флага: " .. (METHODS[CFG.flagMethod] or "?") end,
    function() CFG.flagMethod = (CFG.flagMethod % 3) + 1; saveCfg() end,
    function() return BTN end)

addSlider("Дистанция автофлага", "flagDist", 5, 32, 1, function(v) return math.floor(v + 0.5) .. " стад." end)
addSlider("Задержка автофлага", "flagDelay", 0.05, 0.50, 0.05, function(v) return string.format("%.2f с", v) end)
addSlider("Прозрачность клеток", "tileAlpha", 0.15, 0.85, 0.05, function(v) return math.floor(v * 100 + 0.5) .. "%" end)

addBtn(function() return "Скрывать кнопку MS: " .. (CFG.hideFab and "ВКЛ" or "ВЫКЛ") end,
    function() CFG.hideFab = not CFG.hideFab; saveCfg(); syncFab() end,
    function() return CFG.hideFab and GREEN or BTN end)

for _, u in ipairs(upds) do u() end
syncFab()

task.spawn(function()
    while alive do
        pcall(updateTick)
        task.wait(0.22)
    end
end)

env.__MS_STOP = function()
    alive = false
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    table.clear(conns)
    clearVisuals()
    pcall(function() if visContainer and visContainer.Parent then visContainer:Destroy() end end)
    pcall(function() if barFolder and barFolder.Parent then barFolder:Destroy() end end)
    pcall(function() if gui and gui.Parent then gui:Destroy() end end)
end
