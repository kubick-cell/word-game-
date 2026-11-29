-- Меню для «Игра слов». Запускать ПОСЛЕ словарей и igra_slov.lua
local env = (getgenv and getgenv()) or _G
local UIS = game:GetService("UserInputService")
local PG = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
local API = env.SLOVO_API
if not API then
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Игра слов", Text = "Сначала запусти igra_slov.lua", Duration = 6 })
    end)
    return
end
local CFG = API.CFG

local old = PG:FindFirstChild("SlovoMenu")
if old then old:Destroy() end
local gui = Instance.new("ScreenGui")
gui.Name = "SlovoMenu"; gui.ResetOnSpawn = false; gui.DisplayOrder = 999
gui.Parent = PG
local coreStop = env.__SLOVO_STOP
env.__SLOVO_STOP = function() pcall(coreStop); pcall(function() gui:Destroy() end) end

local function mk(cls, props, parent)
    local o = Instance.new(cls)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local BG, BTN, TXT = Color3.fromRGB(28, 30, 38), Color3.fromRGB(48, 52, 66), Color3.fromRGB(235, 235, 240)
local BLUE, GREEN, RED = Color3.fromRGB(60, 110, 230), Color3.fromRGB(40, 120, 70), Color3.fromRGB(120, 50, 50)
local order = 0
local function nextOrder() order = order + 1; return order end
local function round(p, r) mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, p) end

---------------------------------------------------------------- окно
local root = mk("Frame", { Size = UDim2.fromOffset(230, 26), Position = UDim2.fromOffset(12, 60),
    AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = BG, BorderSizePixel = 0 }, gui)
mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, root)
round(root, 8)

local title = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = BLUE, Active = true,
    Text = "  Игра слов", TextColor3 = TXT, Font = Enum.Font.GothamBold, TextSize = 13,
    TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 0 }, root)
round(title, 8)
local body = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1, LayoutOrder = 1 }, root)
mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, body)
mk("UIPadding", { PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5) }, body)

local minBtn = mk("TextButton", { Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -52, 0, 0),
    BackgroundTransparency = 1, Text = "–", TextColor3 = TXT, TextSize = 18, Font = Enum.Font.GothamBold }, title)
local closeBtn = mk("TextButton", { Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -26, 0, 0),
    BackgroundTransparency = 1, Text = "✕", TextColor3 = TXT, TextSize = 14, Font = Enum.Font.GothamBold }, title)
minBtn.MouseButton1Click:Connect(function() body.Visible = not body.Visible end)
closeBtn.MouseButton1Click:Connect(function() env.__SLOVO_STOP() end)

-- перетаскивание за заголовок
do
    local drag, sp, si
    title.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            drag = true; sp = root.Position; si = i.Position
            i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End then drag = false end end)
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - si
            root.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
        end
    end)
end

---------------------------------------------------------------- вкладки
local tabs = mk("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = nextOrder() }, body)
local pages, tabBtns = {}, {}
local function showPage(n)
    for k, p in pairs(pages) do p.Visible = (k == n) end
    for k, b in pairs(tabBtns) do b.BackgroundColor3 = (k == n) and BLUE or BTN end
end
local function newPage(key, label, idx)
    local b = mk("TextButton", { Size = UDim2.new(1 / 3, -2, 1, 0), Position = UDim2.new((idx - 1) / 3, 0, 0, 0),
        BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.GothamBold, TextSize = 12, Text = label }, tabs)
    round(b)
    b.MouseButton1Click:Connect(function() showPage(key) end)
    tabBtns[key] = b
    local p = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, LayoutOrder = nextOrder(), Visible = false }, body)
    mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, p)
    pages[key] = p
    return p
end
local pMain = newPage("main", "Главная", 1)
local pTime = newPage("time", "Время", 2)
local pMore = newPage("more", "Ещё", 3)

---------------------------------------------------------------- элементы
local function button(parent, text, fn)
    local b = mk("TextButton", { Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = BTN, TextColor3 = TXT,
        Font = Enum.Font.Gotham, TextSize = 12, Text = text, LayoutOrder = nextOrder() }, parent)
    round(b)
    b.MouseButton1Click:Connect(function() fn(b) end)
    return b
end

local function toggle(parent, label, key)
    local b = button(parent, "", function(self)
        CFG[key] = not CFG[key]
        API.refreshToggle(self, label, key)
        API.save()
    end)
    function API.refreshToggle(self, l, k)
        self.Text = l .. ": " .. (CFG[k] and "ВКЛ" or "ВЫКЛ")
        self.BackgroundColor3 = CFG[k] and GREEN or RED
    end
    API.refreshToggle(b, label, key)
end

local sliders, active = {}, nil
local function slider(parent, label, key, lo, hi, step, fmt)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, Active = true, LayoutOrder = nextOrder() }, parent)
    local lbl = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, TextColor3 = TXT,
        Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left }, row)
    local track = mk("Frame", { Position = UDim2.new(0, 8, 0, 26), Size = UDim2.new(1, -16, 0, 6), BackgroundColor3 = BTN, BorderSizePixel = 0 }, row)
    round(track, 3)
    local fill = mk("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = BLUE, BorderSizePixel = 0 }, track)
    round(fill, 3)
    local knob = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 2 }, track)
    round(knob, 9)
    local function refresh()
        local t = (CFG[key] - lo) / (hi - lo)
        fill.Size = UDim2.new(t, 0, 1, 0)
        knob.Position = UDim2.new(t, 0, 0.5, 0)
        lbl.Text = label .. ": " .. string.format(fmt, CFG[key])
    end
    local function setX(x)
        local w = track.AbsoluteSize.X
        if w <= 0 then return end
        local t = math.clamp((x - track.AbsolutePosition.X) / w, 0, 1)
        local v = math.floor((lo + (hi - lo) * t) / step + 0.5) * step
        CFG[key] = tonumber(string.format("%.3f", math.clamp(v, lo, hi)))
        if key == "minLen" and CFG.minLen > CFG.maxLen then CFG.maxLen = CFG.minLen end
        if key == "maxLen" and CFG.maxLen < CFG.minLen then CFG.minLen = CFG.maxLen end
        for _, f in ipairs(sliders) do f() end
    end
    row.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            active = setX; setX(i.Position.X)
        end
    end)
    sliders[#sliders + 1] = refresh
    refresh()
end
UIS.InputChanged:Connect(function(i)
    if active and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
        active(i.Position.X)
    end
end)
UIS.InputEnded:Connect(function(i)
    if active and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1) then
        active = nil; API.save()
    end
end)

---------------------------------------------------------------- вкладка «Главная»
toggle(pMain, "Подсказки", "hint")
toggle(pMain, "Auto Solver", "solver")
toggle(pMain, "Auto Answer", "answer")
toggle(pMain, "Авто-буква", "autoPick")

local MODES = { rand = "Случайные", long = "Длинные", short = "Короткие" }
local NEXT = { rand = "long", long = "short", short = "rand" }
button(pMain, "", function(self)
    CFG.pickMode = NEXT[CFG.pickMode] or "rand"
    self.Text = "Слова: " .. MODES[CFG.pickMode]
    API.save()
end).Text = "Слова: " .. (MODES[CFG.pickMode] or MODES.rand)

local statusLbl = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(170, 200, 255),
    Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true, Text = "слов в словаре: " .. tostring(API.words or "?"),
    LayoutOrder = nextOrder() }, pMain)
API.onStatus = function(t) statusLbl.Text = t end

---------------------------------------------------------------- вкладка «Время»
slider(pTime, "После слова врага, с", "dOpp", 0, 5, 0.1, "%.1f")
slider(pTime, "После смены хода, с", "dTurn", 0, 5, 0.1, "%.1f")
slider(pTime, "Между буквами, с", "dKey", 0.02, 1, 0.01, "%.2f")
slider(pTime, "Мин. длина слова", "minLen", 1, 20, 1, "%d")
slider(pTime, "Макс. длина слова", "maxLen", 2, 25, 1, "%d")

---------------------------------------------------------------- вкладка «Ещё»
button(pMore, "Тап: " .. CFG.tap:upper(), function(self)
    CFG.tap = (CFG.tap == "signal") and "vim" or "signal"
    self.Text = "Тап: " .. CFG.tap:upper()
    API.save()
end)
button(pMore, "Дамп UI (отладка)", function() API.dump() end)
button(pMore, "Сбросить историю слов", function() API.reset() end)

---------------------------------------------------------------- панель подсказок
local function upperRu(t)
    local o = {}
    for _, c in utf8.codes(t) do
        local cc = c
        if cc >= 0x430 and cc <= 0x44F then cc = cc - 32 elseif cc == 0x451 then cc = 0x401 end
        o[#o + 1] = utf8.char(cc)
    end
    return table.concat(o)
end

-- панель висит у самого верха экрана; двигается за значок ✥
local bar = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 0), Size = UDim2.fromOffset(0, 30),
    AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = BG, BackgroundTransparency = 0.1, Visible = false }, gui)
round(bar, 8)
mk("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
    SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, bar)
mk("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 6) }, bar)

local handle = mk("TextLabel", { Name = "handle", Size = UDim2.fromOffset(24, 24), BackgroundColor3 = BTN, Active = true,
    Text = "✥", TextColor3 = TXT, TextSize = 14, Font = Enum.Font.GothamBold, LayoutOrder = -1 }, bar)
round(handle)
do
    local drag, sp, si
    handle.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            drag = true; sp = bar.Position; si = i.Position
            i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End then drag = false end end)
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - si
            bar.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
        end
    end)
end

local function chip(text, lo, fn, color)
    local b = mk("TextButton", { Name = "chip", Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = color or BLUE, TextColor3 = TXT, Font = Enum.Font.GothamBold, TextSize = 13, Text = text,
        LayoutOrder = lo, AutoButtonColor = fn ~= nil }, bar)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 7), PaddingRight = UDim.new(0, 7) }, b)
    round(b)
    if fn then b.MouseButton1Click:Connect(fn) end
end

local function label(text, lo, size, color)
    mk("TextLabel", { Name = "chip", Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
        TextColor3 = color, Font = Enum.Font.GothamBold, TextSize = size, LayoutOrder = lo, Text = text }, bar)
end

API.onHints = function()
    for _, c in ipairs(bar:GetChildren()) do if c.Name == "chip" then c:Destroy() end end
    if not CFG.hint or #API.hints == 0 then bar.Visible = false; return end
    bar.Visible = true
    local opp = API.hintOpp
    label((opp and "Соперник " or "") .. upperRu(API.hintPrefix) .. ":", 0, 14, Color3.fromRGB(170, 200, 255))
    for i, w in ipairs(API.hints) do
        chip(w, i, (not opp) and function() API.pick(w) end or nil, opp and BTN or BLUE)
    end
    chip("↻", 99, function() API.reroll() end, BTN)
    label(API.hintSrc or "", 100, 10, Color3.fromRGB(130, 135, 150))
end

showPage("main")
pcall(function()
    game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Игра слов", Text = "Меню готово", Duration = 4 })
end)
