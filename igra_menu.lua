-- Меню для «Игра слов» (запускать после igra_slov.lua; igra_lang.lua - по желанию, до меню)
local env = (getgenv and getgenv()) or _G
local UIS = game:GetService("UserInputService")
local PG = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
local API = env.SLOVO_API
if not API then return end
local CFG = API.CFG

---------------------------------------------------------------- языки
local RU = { tab_main = "Главная", tab_time = "Время", tab_more = "Ещё", hints = "Подсказки", autopick = "Авто-буква", on = "ВКЛ", off = "ВЫКЛ",
    words = "Слова", rand = "Случайные", long = "Длинные", short = "Короткие", s_opp = "После слова врага, с", s_turn = "После смены хода, с",
    s_key = "Между буквами, с", s_min = "Мин. длина слова", s_max = "Макс. длина слова", dump = "Дамп UI (отладка)", reset = "Сбросить историю слов",
    opp = "Соперник", note = "⚠ Только для игры «Игра слов» 🇷🇺", dict = "слов в словаре", wait = "жду задание...", nowords = "нет слов на",
    fail = "не удалось подобрать слово", ok = "ок", letter = "буква", rej = "не принято", dumped = "дамп в буфере обмена",
    dumpedc = "дамп в консоли (F9)", resetd = "история сброшена", err = "ошибка" }
local I18N = env.SLOVO_I18N or {}
I18N.ru = RU
local NAMES = { ru = "Русский", en = "English", es = "Español", pt = "Português", de = "Deutsch", fr = "Français", tr = "Türkçe",
    id = "Indonesia", it = "Italiano", pl = "Polski", zh = "中文" }
local langs = {}
for _, k in ipairs({ "ru", "en", "es", "pt", "de", "fr", "tr", "id", "it", "pl", "zh" }) do
    if I18N[k] then langs[#langs + 1] = k end
end
local function T(k)
    local d = I18N[CFG.lang] or RU
    return d[k] or RU[k] or k
end
local relang = {}
local function applyLang() for _, f in ipairs(relang) do pcall(f) end end

---------------------------------------------------------------- окно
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

local root = mk("Frame", { Size = UDim2.fromOffset(250, 26), Position = UDim2.fromOffset(56, 40),
    AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = BG, BorderSizePixel = 0 }, gui)
mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, root)
round(root, 8)

local title = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = BLUE, Active = true,
    Text = "  Игра слов 🇷🇺", TextColor3 = TXT, Font = Enum.Font.GothamBold, TextSize = 13,
    TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 0 }, root)
round(title, 8)
local body = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1, LayoutOrder = 1 }, root)
mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, body)
mk("UIPadding", { PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5) }, body)

local function tbtn(text, x, w, fs)
    return mk("TextButton", { Size = UDim2.fromOffset(w, 26), Position = UDim2.new(1, x, 0, 0), BackgroundTransparency = 1,
        Text = text, TextColor3 = TXT, TextSize = fs, Font = Enum.Font.GothamBold }, title)
end
local closeBtn = tbtn("✕", -26, 26, 14)
local minBtn = tbtn("–", -52, 26, 18)
minBtn.MouseButton1Click:Connect(function() root.Visible = false end)
closeBtn.MouseButton1Click:Connect(function() env.__SLOVO_STOP() end)

local statusLbl, lastK, lastA
local function showStatus(k, a)
    lastK, lastA = k, a
    local txt
    if k == "raw" then txt = tostring(a or "")
    elseif a ~= nil then txt = T(k) .. ": " .. tostring(a)
    else txt = T(k) end
    if statusLbl then statusLbl.Text = txt end
end

if #langs > 1 then
    title.ZIndex = 5
    local lb = tbtn("", -90, 38, 12)
    lb.BackgroundTransparency = 0.6; lb.BackgroundColor3 = BG; lb.ZIndex = 6
    round(lb, 6)
    -- выпадающий список языков (2 колонки), открывается под заголовком
    local list = mk("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 1, 3), Size = UDim2.fromOffset(240, math.ceil(#langs / 2) * 28 + 6),
        BackgroundColor3 = BG, Visible = false, ZIndex = 6 }, title)
    round(list, 8)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 3), PaddingRight = UDim.new(0, 3), PaddingTop = UDim.new(0, 3) }, list)
    mk("UIGridLayout", { CellSize = UDim2.new(0.5, -2, 0, 24), CellPadding = UDim2.fromOffset(4, 4), SortOrder = Enum.SortOrder.LayoutOrder }, list)
    local items = {}
    for i, k in ipairs(langs) do
        local it = mk("TextButton", { Text = NAMES[k], BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.Gotham,
            TextSize = 12, LayoutOrder = i, ZIndex = 7 }, list)
        round(it, 5)
        items[k] = it
        it.MouseButton1Click:Connect(function()
            CFG.lang = k
            API.save()
            list.Visible = false
            applyLang()
            if API.onHints then API.onHints() end
            showStatus("raw", "🌐 " .. NAMES[k])
        end)
    end
    relang[#relang + 1] = function()
        lb.Text = "🌐" .. CFG.lang:upper()
        for k, it in pairs(items) do it.BackgroundColor3 = (k == CFG.lang) and BLUE or BTN end
    end
    lb.MouseButton1Click:Connect(function() list.Visible = not list.Visible end)
end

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
local function newPage(key, idx)
    local b = mk("TextButton", { Size = UDim2.new(1 / 3, -2, 1, 0), Position = UDim2.new((idx - 1) / 3, 0, 0, 0),
        BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.GothamBold, TextSize = 12, TextScaled = true }, tabs)
    mk("UITextSizeConstraint", { MaxTextSize = 12 }, b)
    round(b)
    b.MouseButton1Click:Connect(function() showPage(key) end)
    relang[#relang + 1] = function() b.Text = T("tab_" .. key) end
    tabBtns[key] = b
    local p = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, LayoutOrder = nextOrder(), Visible = false }, body)
    mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, p)
    pages[key] = p
    return p
end
local pMain, pTime, pMore = newPage("main", 1), newPage("time", 2), newPage("more", 3)

---------------------------------------------------------------- элементы
local function button(parent, textFn, fn, colorFn)
    local b = mk("TextButton", { Size = UDim2.new(1, 0, 0, 24), BackgroundColor3 = BTN, TextColor3 = TXT,
        Font = Enum.Font.Gotham, TextSize = 12, TextScaled = true, LayoutOrder = nextOrder() }, parent)
    mk("UITextSizeConstraint", { MaxTextSize = 12 }, b)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, b)
    round(b)
    local function upd()
        b.Text = textFn()
        if colorFn then b.BackgroundColor3 = colorFn() end
    end
    relang[#relang + 1] = upd
    upd()
    b.MouseButton1Click:Connect(function() fn(b); upd() end)
    return b
end

local function toggle(parent, labelFn, key)
    button(parent, function() return labelFn() .. ": " .. (CFG[key] and T("on") or T("off")) end,
        function() CFG[key] = not CFG[key]; API.save() end,
        function() return CFG[key] and GREEN or RED end)
end

local function fmtv(fmt, v)
    if fmt == "%d" then v = math.floor(v + 0.5) end
    return string.format(fmt, v)
end

local sliders, active = {}, nil
-- ползунок + поле для ввода своего числа (minV/maxV - допустимые границы для ручного ввода)
local function slider(parent, labelKey, key, lo, hi, step, fmt, minV, maxV)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1, Active = true, LayoutOrder = nextOrder() }, parent)
    local lbl = mk("TextLabel", { Size = UDim2.new(1, -60, 0, 20), BackgroundTransparency = 1, TextColor3 = TXT,
        Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }, row)
    local box = mk("TextBox", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(56, 20),
        BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.GothamBold, TextSize = 12, ClearTextOnFocus = true,
        PlaceholderText = "0", Text = "" }, row)
    round(box, 5)
    local track = mk("Frame", { Position = UDim2.new(0, 8, 0, 32), Size = UDim2.new(1, -16, 0, 6), BackgroundColor3 = BTN, BorderSizePixel = 0 }, row)
    round(track, 3)
    local fill = mk("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = BLUE, BorderSizePixel = 0 }, track)
    round(fill, 3)
    local knob = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 2 }, track)
    round(knob, 9)
    local function refresh()
        local t = math.clamp((CFG[key] - lo) / (hi - lo), 0, 1)
        fill.Size = UDim2.new(t, 0, 1, 0)
        knob.Position = UDim2.new(t, 0, 0.5, 0)
        lbl.Text = T(labelKey)
        if not box:IsFocused() then box.Text = fmtv(fmt, CFG[key]) end
    end
    local function fix() -- мин не больше макс
        if key == "minLen" and CFG.minLen > CFG.maxLen then CFG.maxLen = CFG.minLen end
        if key == "maxLen" and CFG.maxLen < CFG.minLen then CFG.minLen = CFG.maxLen end
        for _, f in ipairs(sliders) do f() end
    end
    local function setX(x)
        local w = track.AbsoluteSize.X
        if w <= 0 then return end
        local t = math.clamp((x - track.AbsolutePosition.X) / w, 0, 1)
        local v = math.floor((lo + (hi - lo) * t) / step + 0.5) * step
        CFG[key] = tonumber(string.format("%.3f", math.clamp(v, lo, hi)))
        fix()
    end
    local hit = mk("Frame", { Position = UDim2.new(0, 0, 0, 24), Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, Active = true, ZIndex = 3 }, row)
    hit.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            active = setX; setX(i.Position.X)
        end
    end)
    box.FocusLost:Connect(function()
        local v = tonumber((box.Text:gsub(",", ".")))
        if v then
            v = math.clamp(v, minV, maxV)
            if step >= 1 then v = math.floor(v + 0.5) end
            CFG[key] = v
            API.save()
        end
        fix()
    end)
    sliders[#sliders + 1] = refresh
    relang[#relang + 1] = refresh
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
local grid = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = nextOrder() }, pMain)
mk("UIGridLayout", { CellSize = UDim2.new(0.5, -2, 0, 26), CellPadding = UDim2.fromOffset(4, 4), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
toggle(grid, function() return T("hints") end, "hint")
toggle(grid, function() return "Auto Solver" end, "solver")
toggle(grid, function() return "Auto Answer" end, "answer")
toggle(grid, function() return T("autopick") end, "autoPick")

local NEXT = { rand = "long", long = "short", short = "rand" }
button(pMain, function() return T("words") .. ": " .. T(CFG.pickMode) end,
    function() CFG.pickMode = NEXT[CFG.pickMode] or "rand"; API.save() end)

statusLbl = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(170, 200, 255),
    Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true, LayoutOrder = nextOrder() }, pMain)
local noteLbl = mk("TextLabel", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(240, 190, 90),
    Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true, LayoutOrder = nextOrder() }, pMain)
relang[#relang + 1] = function() noteLbl.Text = T("note") end
API.onStatus = showStatus
showStatus("dict", API.words)

---------------------------------------------------------------- вкладка «Время»
slider(pTime, "s_opp", "dOpp", 0, 5, 0.1, "%.1f", 0, 60)
slider(pTime, "s_turn", "dTurn", 0, 5, 0.1, "%.1f", 0, 60)
slider(pTime, "s_key", "dKey", 0.02, 1, 0.01, "%.2f", 0.01, 5)
slider(pTime, "s_min", "minLen", 1, 20, 1, "%d", 1, 40)
slider(pTime, "s_max", "maxLen", 2, 25, 1, "%d", 1, 60)

---------------------------------------------------------------- вкладка «Ещё»
button(pMore, function() return "Tap: " .. CFG.tap:upper() end,
    function() CFG.tap = (CFG.tap == "signal") and "vim" or "signal"; API.save() end)
button(pMore, function() return T("dump") end, function() API.dump() end)
button(pMore, function() return T("reset") end, function() API.reset() end)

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
    label((opp and (T("opp") .. " ") or "") .. upperRu(API.hintPrefix) .. ":", 0, 14, Color3.fromRGB(170, 200, 255))
    for i, w in ipairs(API.hints) do
        chip(w, i, (not opp) and function() API.pick(w) end or nil, opp and BTN or BLUE)
    end
    chip("↻", 99, function() API.reroll() end, BTN)
end

-- плавающая кнопка «K»: нажал - окно открылось/свернулось; двигается пальцем
local startOpen = false -- true: при запуске окно сразу открыто
root.Visible = startOpen
local fab = mk("TextButton", { Name = "fab", Size = UDim2.fromOffset(44, 44), Position = UDim2.fromOffset(8, 40), BackgroundColor3 = BLUE,
    Text = "K", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 22, AutoButtonColor = false, ZIndex = 20 }, gui)
mk("UICorner", { CornerRadius = UDim.new(1, 0) }, fab)
mk("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2, Transparency = 0.4 }, fab)
do
    local drag, moved, sp, si
    fab.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            drag = true; moved = false; sp = fab.Position; si = i.Position
            i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End then
                    if drag and not moved then root.Visible = not root.Visible end
                    drag = false
                end
            end)
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - si
            if d.Magnitude > 8 then moved = true end
            if moved then fab.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y) end
        end
    end)
end

showPage("main")
applyLang()
