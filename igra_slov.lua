local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local VIM = nil
pcall(function() VIM = game:GetService("VirtualInputManager") end)
local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")


-- Ссылка на свой .txt со словами (по одному в строке или через пробел). Можно оставить пустой.
local EXTRA_DICT_URL = ""

local CFG = {
    solver = true, answer = true, autoPick = true, hint = true,
    dOpp = 0.5,   -- пауза после слова противника
    dTurn = 0.6,  -- пауза после перехода хода ко мне
    dKey = 0.12,  -- пауза между буквами
    minLen = 4, maxLen = 12,
    tap = "signal",   -- "signal" (firesignal) или "vim" (тап по координатам)
    pickMode = "rand", -- "rand" случайные, "long" длинные, "short" короткие
    lang = "ru",
}
local env = (getgenv and getgenv()) or _G
if env.__SLOVO_STOP then pcall(env.__SLOVO_STOP) end
local alive = true
env.__SLOVO_STOP = function()
    alive = false
    pcall(function() local g = PG:FindFirstChild("SlovoMenu"); if g then g:Destroy() end end)
end

local API = { CFG = CFG, status = "", hints = {}, hintPrefix = "" }
env.SLOVO_API = API

-- сохранение настроек между запусками
local FILE, HS = "slovo_cfg.json", game:GetService("HttpService")
local KEYS = { "solver", "answer", "autoPick", "hint", "dOpp", "dTurn", "dKey", "minLen", "maxLen", "tap", "pickMode", "lang" }
pcall(function()
    if isfile and isfile(FILE) then
        local t = HS:JSONDecode(readfile(FILE))
        for _, k in ipairs(KEYS) do if type(t[k]) == type(CFG[k]) then CFG[k] = t[k] end end
    end
end)
function API.save()
    pcall(function()
        local t = {}
        for _, k in ipairs(KEYS) do t[k] = CFG[k] end
        writefile(FILE, HS:JSONEncode(t))
    end)
end


---------------------------------------------------------------- утилиты
local function setStatus(k, a) -- k: ключ сообщения, a: аргумент (перевод делает меню)
    API.status, API.statusArg = k, a
    if API.onStatus then pcall(API.onStatus, k, a) end
end
local function jit(x) return math.max(0.02, x * (0.9 + math.random() * 0.2)) end
local function isCyr(c) return (c >= 0x410 and c <= 0x44F) or c == 0x401 or c == 0x451 end

local function lowerRu(s)
    local ok, r = pcall(function()
        local o = {}
        for _, c in utf8.codes(s) do
            local cc = c
            if cc >= 0x410 and cc <= 0x42F then cc = cc + 32
            elseif cc == 0x401 then cc = 0x451
            elseif cc >= 65 and cc <= 90 then cc = cc + 32 end
            o[#o + 1] = utf8.char(cc)
        end
        return table.concat(o)
    end)
    return ok and r or s:lower()
end
local function ulen(s) return utf8.len(s) or #s end

local function single(txt) -- одна кириллическая буква?
    txt = txt:match("^%s*(.-)%s*$")
    if utf8.len(txt) ~= 1 then return nil end
    local c = utf8.codepoint(txt)
    if not isCyr(c) then return nil end
    return lowerRu(txt), (c <= 0x42F or c == 0x401)
end
local function norm(t)
    t = t:gsub("<[^>]+>", ""):gsub("%s+", " ")
    t = t:match("^%s*(.-)%s*$")
    return lowerRu(t)
end
local function isWord(s)
    if (utf8.len(s) or 0) < 3 then return false end
    for _, c in utf8.codes(s) do if not (isCyr(c) or c == 45) then return false end end
    return true
end

---------------------------------------------------------------- словарь
local RAW = env.SLOVO_RAW or ""

local WORDS, SEEN_W = {}, {}
local function addWord(w)
    w = lowerRu(w)
    if SEEN_W[w] or ulen(w) < 2 then return end
    for _, c in utf8.codes(w) do if not isCyr(c) then return end end
    SEEN_W[w] = true; WORDS[#WORDS + 1] = w
end
for w in RAW:gmatch("%S+") do addWord(w) end
if EXTRA_DICT_URL ~= "" then
    pcall(function() for w in game:HttpGet(EXTRA_DICT_URL):gmatch("[^%s]+") do addWord(w) end end)
end

local used, banned = {}, {}
local function candidates(prefix)
    local lo, hi = CFG.minLen, CFG.maxLen
    if lo > hi then lo, hi = hi, lo end
    local r, pl = {}, #prefix
    for _, w in ipairs(WORDS) do
        if #w >= pl and w:sub(1, pl) == prefix and not used[w] and not banned[w] then
            local n = ulen(w)
            if n >= lo and n <= hi then r[#r + 1] = w end
        end
    end
    return r
end

---------------------------------------------------------------- чтение экрана
local function guiList() -- всё, кроме нашего меню
    local r = {}
    for _, g in ipairs(PG:GetChildren()) do
        if g.Name ~= "SlovoMenu" then
            for _, d in ipairs(g:GetDescendants()) do r[#r + 1] = d end
        end
    end
    return r
end

local function shown(o)
    local p = o
    while p and p ~= PG do
        if p:IsA("GuiObject") then if not p.Visible then return false end
        elseif p:IsA("LayerCollector") then if not p.Enabled then return false end end
        p = p.Parent
    end
    return true
end

local function distinct(t)
    local n, seen = 0, {}
    for _, s in ipairs(t) do if not seen[s.l] then seen[s.l] = true; n = n + 1 end end
    return n
end

local function scan()
    local S = { words = {}, keys = {} }
    local all = {}
    for _, d in ipairs(guiList()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text ~= ""
            and d.AbsoluteSize.X > 0 and shown(d) then
            local l, up = single(d.Text)
            if l then
                all[#all + 1] = { o = d, l = l, up = up }
            else
                local n = norm(d.Text)
                local c = (n:gsub("ё", "е"))
                if c == "ввод" then S.enter = d
                elseif c == "стереть все" then S.clear = d
                elseif c == "стереть" then S.back = d
                elseif c:find("^напиши слово") then S.phase = "type"; S.header = d
                elseif c:find("^выбери перв") then S.phase = "pick"
                elseif isWord(n) then S.words[#S.words + 1] = n end
            end
        end
    end
    local lo, upl = {}, {}
    for _, s in ipairs(all) do table.insert(s.up and upl or lo, s) end
    local ks
    if distinct(lo) >= 20 then ks = lo; S.tiles = upl
    elseif distinct(upl) >= 20 then ks = upl; S.tiles = lo
    else ks = {}; S.tiles = all end
    for _, s in ipairs(ks) do if not S.keys[s.l] then S.keys[s.l] = s.o end end
    S.kb = distinct(ks) >= 20
    return S
end

local function headPos(plr) -- где на экране голова игрока
    local ch = plr.Character
    local h = ch and ch:FindFirstChild("Head")
    local cam = workspace.CurrentCamera
    if h and cam then
        local v, on = cam:WorldToViewportPoint(h.Position)
        if on then return Vector2.new(v.X, v.Y) end
    end
end

-- плитки-буквы над головой игрока (BillboardGui внутри персонажа)
local function charTiles(plr)
    local r = {}
    local ch = plr.Character
    if ch then
        for _, d in ipairs(ch:GetDescendants()) do
            if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text ~= "" and d.AbsoluteSize.X > 0 and shown(d) then
                local l, up = single(d.Text)
                if l then r[#r + 1] = { o = d, l = l, up = up } end
            end
        end
    end
    return r
end

local function typedFrom(tiles) -- что набрано: ряд плиток-букв, ближайший к центру экрана
    if #tiles == 0 then return "" end
    local a = {}
    for i, t in ipairs(tiles) do a[i] = t end
    table.sort(a, function(x, y) return x.o.AbsolutePosition.Y < y.o.AbsolutePosition.Y end)
    local groups, cur, lastY = {}, nil, 0
    for _, t in ipairs(a) do
        local y = t.o.AbsolutePosition.Y
        if not cur or y - lastY > 45 then cur = {}; groups[#groups + 1] = cur end
        cur[#cur + 1] = t; lastY = y
    end
    local cam = workspace.CurrentCamera
    local c = cam and cam.ViewportSize / 2 or Vector2.new(0, 0)
    local best, bd
    for _, g in ipairs(groups) do
        local sx, sy = 0, 0
        for _, t in ipairs(g) do sx = sx + t.o.AbsolutePosition.X; sy = sy + t.o.AbsolutePosition.Y end
        local d = math.abs(sx / #g - c.X) + 0.3 * math.abs(sy / #g - c.Y) - #g * 5
        if not bd or d < bd then best, bd = g, d end
    end
    table.sort(best, function(x, y) return x.o.AbsolutePosition.X < y.o.AbsolutePosition.X end)
    local out = {}
    for _, t in ipairs(best) do out[#out + 1] = t.l end
    return table.concat(out)
end

local function headerPrefix(h)
    if not h then return "" end
    local t = norm(h.Text)
    local rest = t:match("слово на%s+%S+%s*(.*)$")
    if not rest or rest == "" then return "" end
    local tok = rest:match("^%S+") or ""
    local out = {}
    for _, c in utf8.codes(tok) do if isCyr(c) then out[#out + 1] = utf8.char(c) end end
    return lowerRu(table.concat(out))
end

---------------------------------------------------------------- нажатия
local SIGS = { "Activated", "MouseButton1Click", "MouseButton1Down", "TouchTap" }
local function getSig(o, n)
    local ok, s = pcall(function() return o[n] end)
    if ok and typeof(s) == "RBXScriptSignal" then return s end
end
local function vimTap(o)
    if not VIM then return false end
    local p = o.AbsolutePosition + o.AbsoluteSize / 2
    local sg = o:FindFirstAncestorOfClass("ScreenGui")
    local ins = (sg and not sg.IgnoreGuiInset) and GuiService:GetGuiInset() or Vector2.zero
    local x, y = p.X + ins.X, p.Y + ins.Y
    VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
    task.wait(0.03)
    VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
    return true
end
local function press(o)
    if not o or not o.Parent then return false end
    local target, p = o, o
    for _ = 0, 3 do
        if p and p:IsA("GuiButton") then target = p; break end
        p = p and p.Parent
    end
    if CFG.tap == "vim" then return vimTap(target) end
    local fired = false
    if getconnections then
        for _, n in ipairs(SIGS) do
            local s = getSig(target, n)
            if s then
                local ok, conns = pcall(getconnections, s)
                if ok and conns and #conns > 0 then
                    if firesignal then pcall(firesignal, s) else for _, c in ipairs(conns) do pcall(function() c:Fire() end) end end
                    fired = true; break
                end
            end
        end
    elseif firesignal then
        for _, n in ipairs({ "Activated", "MouseButton1Click" }) do
            local s = getSig(target, n)
            if s then pcall(firesignal, s); fired = true end
        end
    end
    if not fired then return vimTap(target) end
    return true
end

---------------------------------------------------------------- логика
local busy, handled = false, false
local lastOpp, lastPick = 0, 0
local peek = {}          -- что видно над головой у каждого игрока
local mineS, pgS = { text = "", first = "", t = 0 }, { text = "", first = "", t = 0 }

-- first = буква(ы) задания: то, что появилось в начале хода (дальше текст только растёт)
-- слово, которое игрок успел набрать над головой, считаем использованным, когда оно стёрто/сменилось/ход закончился
local function commit(s)
    local p = s.peak
    if p and p ~= "" and ulen(p) >= 3 and ulen(p) > ulen(s.first) then
        used[(p:gsub("ё", "е"))] = true
        lastOpp = os.clock()
    end
end

local function track(key, txt)
    local s = peek[key]
    if not s then s = { text = "", first = "", t = 0, base = 0, peak = "" }; peek[key] = s end
    if txt ~= s.text then
        local now = os.clock()
        local ext = s.text ~= "" and txt:sub(1, #s.text) == s.text -- текст просто дописали
        if not ext then commit(s) end
        if txt == "" then
            s.first = ""; s.peak = ""
        elseif not ext then
            local keep = s.first ~= "" and now - s.base >= 0.8 and txt:sub(1, #s.first) == s.first
            if not keep then s.first = txt; s.base = now end
            s.peak = txt
        else
            if now - s.base < 0.8 then s.first = txt end -- задание ещё "дорисовывается"
            s.peak = txt
        end
        s.text = txt; s.t = now
    end
    return s
end

local function run(fn)
    busy = true
    task.spawn(function()
        local ok, e = pcall(fn)
        busy = false
        if not ok then setStatus("err", tostring(e):sub(1, 70)) end
    end)
end

local function typeLetters(S, rest)
    for _, c in utf8.codes(rest) do if not S.keys[utf8.char(c)] then return false end end
    for _, c in utf8.codes(rest) do
        press(S.keys[utf8.char(c)])
        task.wait(jit(CFG.dKey))
    end
    return true
end

-- выбор n слов из списка по режиму (случайные / длинные / короткие)
local function choose(list, n)
    local a = {}
    for i = 1, #list do a[i] = list[i] end
    for i = #a, 2, -1 do local j = math.random(i); a[i], a[j] = a[j], a[i] end
    if CFG.pickMode == "long" then table.sort(a, function(x, y) return ulen(x) > ulen(y) end)
    elseif CFG.pickMode == "short" then table.sort(a, function(x, y) return ulen(x) < ulen(y) end) end
    local r = {}
    for i = 1, math.min(n, #a) do r[i] = a[i] end
    return r
end

local function myTyped(S)
    local t = typedFrom(charTiles(LP))
    if t == "" then t = typedFrom(S.tiles) end
    return t
end

-- ввести слово и нажать Ввод; true если игра приняла
local function submitWord(w)
    local S2 = scan()
    if not (S2.phase == "type" and S2.kb) then return false end
    local typed = myTyped(S2)
    local rest = w
    if typed ~= "" then
        if w:sub(1, #typed) == typed then rest = w:sub(#typed + 1)
        else press(S2.clear or S2.back); task.wait(0.25) end
    end
    if rest ~= "" and not typeLetters(S2, rest) then banned[w] = true; return false end
    task.wait(0.15)
    press(S2.enter)
    task.wait(0.9)
    local S3 = scan()
    if S3.phase == "type" and S3.kb then
        banned[w] = true -- слово не принято
        press(S3.clear or S3.back)
        task.wait(0.3)
        return false
    end
    used[w] = true
    return true
end

local function currentPrefix()
    if pgS.first ~= "" then return pgS.first end
    return mineS.first
end

local function answer()
    task.wait(jit(CFG.dTurn))
    if os.clock() - lastOpp < 3 then task.wait(jit(CFG.dOpp)) end
    local n = 0 -- ждём, пока буква на экране перестанет меняться
    while os.clock() - math.max(mineS.t, pgS.t) < 0.4 and n < 30 do task.wait(0.05); n = n + 1 end
    local S = scan()
    if not (S.phase == "type" and S.kb) then return end
    local prefix = currentPrefix()
    if prefix == "" then setStatus("wait"); handled = false; return end
    for _ = 1, 6 do
        if not alive then return end
        local list = candidates(prefix)
        if #list == 0 then setStatus("nowords", prefix); return end
        local w = choose(list, 1)[1]
        setStatus("raw", prefix .. " > " .. w)
        if not CFG.answer then return end
        if submitWord(w) then setStatus("ok", w); return end
    end
    setStatus("fail")
end

local function pickLetter()
    task.wait(jit(CFG.dTurn))
    local S = scan()
    if S.phase ~= "pick" or #S.tiles == 0 then return end
    local best, bestN = nil, -1
    for _, t in ipairs(S.tiles) do
        local n = #candidates(t.l) + math.random() * 0.5
        if n > bestN then best, bestN = t, n end
    end
    if best then
        setStatus("letter", best.l)
        press(best.o)
        lastPick = os.clock()
    end
end

-- подсказки: для моего хода и для хода соперника
local function setHints(prefix, list)
    API.hintPrefix, API.hints = prefix, list
    if API.onHints then pcall(API.onHints) end
end
local function makeHints(prefix) setHints(prefix, choose(candidates(prefix), 5)) end
function API.reroll() if API.hintPrefix ~= "" then makeHints(API.hintPrefix) end end
function API.pick(w) -- нажали на подсказку: вводим это слово (только в мой ход)
    if busy or API.hintOpp then return end
    run(function()
        if submitWord(w) then setStatus("ok", w) else setStatus("rej", w) end
    end)
end

local function wantHints(S)
    if S.phase ~= "type" then return "", "", false end
    if S.kb then -- на экране моя клавиатура
        if pgS.first ~= "" then return pgS.first, "плитки", false end
        if mineS.first ~= "" then return mineS.first, "голова", false end
    else -- ход соперника: буквы видны над его головой
        if pgS.first ~= "" then return pgS.first, "плитки", true end
        local best
        for _, p in ipairs(Players:GetPlayers()) do
            local s = (p ~= LP) and peek[p.UserId]
            if s and s.first ~= "" and os.clock() - s.t < 40 and (not best or s.t > best.t) then best = s end
        end
        if best then return best.first, "соперн.", true end
    end
    return "", "", false
end

local function refreshHints(S)
    if busy then return end
    local p, src, opp = "", "", false
    if CFG.hint then p, src, opp = wantHints(S) end
    if p ~= API.hintPrefix or opp ~= (API.hintOpp or false) then
        API.hintSrc, API.hintOpp = src, opp
        if p == "" then setHints("", {}) else makeHints(p) end
    end
end

local function step()
    local S = scan()
    for _, w in ipairs(S.words) do
        if not used[w] then used[w] = true; lastOpp = os.clock() end
    end
    mineS = track(LP.UserId, typedFrom(charTiles(LP)))
    pgS = track(-1, typedFrom(S.tiles))
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP then track(p.UserId, typedFrom(charTiles(p))) end
    end
    if not S.kb then handled = false end
    refreshHints(S)
    if busy then return end
    if S.phase == "pick" and CFG.autoPick and os.clock() - lastPick > 4 then
        run(pickLetter)
    elseif S.phase == "type" and S.kb and CFG.solver and not handled then
        handled = true
        run(answer)
    end
end

task.spawn(function()
    while alive do
        task.wait(0.25)
        local ok, e = pcall(step)
        if not ok then setStatus("err", tostring(e):sub(1, 70)) end
    end
end)

---------------------------------------------------------------- сервисные функции для меню
function API.dump()
    local L = {}
    for _, d in ipairs(guiList()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text ~= "" and shown(d) then
            local p = d.AbsolutePosition
            L[#L + 1] = string.format("%s | %s | '%s' | %d,%d", d.ClassName, d:GetFullName():gsub("^Players%.[^.]+%.", ""), d.Text:sub(1, 30), math.floor(p.X), math.floor(p.Y))
            if #L >= 200 then break end
        end
    end
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then
            for _, d in ipairs(p.Character:GetDescendants()) do
                if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text ~= "" and #L < 300 then
                    L[#L + 1] = "[CHAR " .. p.Name .. "] " .. d.ClassName .. " | " .. d.Parent:GetFullName():gsub("^Workspace%.", "") .. " | '" .. d.Text:sub(1, 20) .. "' | shown=" .. tostring(shown(d))
                end
            end
        end
    end
    local ws = 0
    for _, d in ipairs(workspace:GetDescendants()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and single(d.Text) and ws < 40 and not d:IsDescendantOf(Players) then
            ws = ws + 1
            L[#L + 1] = "[WS] " .. d:GetFullName():gsub("^Workspace%.", "") .. " | '" .. d.Text .. "' | shown=" .. tostring(shown(d))
        end
    end
    local txt = table.concat(L, "\n")
    print(txt)
    local ok = pcall(function() setclipboard(txt) end)
    setStatus(ok and "dumped" or "dumpedc")
end
function API.reset() used = {}; banned = {}; setStatus("resetd") end
API.words = #WORDS

