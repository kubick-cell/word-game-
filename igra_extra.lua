-- Расширение: окончания слов, человечный режим, память банов.
-- Запускать ПОСЛЕ igra_slov.lua и igra_menu.lua
local env = (getgenv and getgenv()) or _G
local API = env.SLOVO_API
if not API then return end
local CFG = API.CFG
local HS = game:GetService("HttpService")

-- новые настройки сохраняются вместе с остальными
for _, k in ipairs({ "ends", "human" }) do
    local have = false
    for _, x in ipairs(API.KEYS) do if x == k then have = true end end
    if not have then API.KEYS[#API.KEYS + 1] = k end
end
if type(CFG.ends) ~= "string" then CFG.ends = "" end
if type(CFG.human) ~= "boolean" then CFG.human = false end
API.load()

---------------------------------------------------------------- окончания слов
local function low(s)
    local o = {}
    for _, c in utf8.codes(s) do
        local cc = c
        if cc >= 0x410 and cc <= 0x42F then cc = cc + 32 elseif cc == 0x401 then cc = 0x451 end
        o[#o + 1] = utf8.char(cc)
    end
    return table.concat(o)
end

-- по правилу игры слово на ы, ъ, ь, й даёт следующему игроку предпоследнюю (или последнюю возможную) букву
local SKIP = { ["ы"] = true, ["ъ"] = true, ["ь"] = true, ["й"] = true }
local function stem(w)
    local cps = {}
    for _, c in utf8.codes(w) do cps[#cps + 1] = utf8.char(c) end
    local i = #cps
    while i > 1 and SKIP[cps[i]] do i = i - 1 end
    return table.concat(cps, "", 1, i)
end

local tokens = {}
local function applyEnds()
    tokens = {}
    local ok = pcall(function()
        for tok in low(CFG.ends):gmatch("[^%s,;./]+") do tokens[#tokens + 1] = tok end
    end)
    if not ok or #tokens == 0 then API.accept = nil; return end
    API.accept = function(w)
        local st = stem(w)
        for _, t in ipairs(tokens) do
            if #t <= #st and st:sub(-#t) == t then return true end
        end
        return false
    end
end
applyEnds()

---------------------------------------------------------------- человечный режим
local typos, typoed = 0, false
function API.think()
    typos, typoed = 0, false
    if CFG.human then
        task.wait(0.2 + math.random() * 1.2)
        if math.random() < 0.15 then task.wait(0.8 + math.random() * 1.2) end
    end
end
function API.keyWait(base)
    if not CFG.human then return math.max(0.02, base * (0.9 + math.random() * 0.2)) end
    if math.random() < 0.08 then base = base + 0.2 + math.random() * 0.3 end
    return math.max(0.03, base * (0.6 + math.random()))
end
function API.beforeKey(S, ch) -- иногда нажать не ту букву и стереть
    if not CFG.human or typos > 0 or not S.back or math.random() > 0.02 then return end
    local keys = {}
    for k in pairs(S.keys) do if k ~= ch then keys[#keys + 1] = k end end
    if #keys == 0 then return end
    typos, typoed = 1, true
    API.press(S.keys[keys[math.random(#keys)]])
    task.wait(0.15 + math.random() * 0.25)
    API.press(S.back)
    task.wait(0.1 + math.random() * 0.2)
end

---------------------------------------------------------------- память банов
-- слово, которое игра отвергла в двух разных сессиях, запоминается навсегда
local BF, LIM, counts = "slovo_bans.json", 2, {}
pcall(function()
    if isfile and isfile(BF) then counts = HS:JSONDecode(readfile(BF)) end
end)
if type(counts) ~= "table" then counts = {} end
local function saveBans() pcall(function() writefile(BF, HS:JSONEncode(counts)) end) end
local function applyBans() for w, c in pairs(counts) do if c >= LIM then API.banned[w] = true end end end
local function bansCount()
    local n = 0
    for _, c in pairs(counts) do if c >= LIM then n = n + 1 end end
    return n
end
function API.onBan(w)
    if typoed then return end -- слово могло не пройти из-за нашей опечатки
    counts[w] = (counts[w] or 0) + 1
    saveBans()
end
function API.onReset() applyBans() end
applyBans()

---------------------------------------------------------------- строки меню (вкладка «Ещё»)
local ui = API.ui
if ui then
    local TR = {
        ru = { ends = "Окончание слов", human = "Человечный режим", clr = "Очистить память банов" },
        en = { ends = "Word ending", human = "Human mode", clr = "Clear ban memory" },
        es = { ends = "Terminación", human = "Modo humano", clr = "Borrar memoria de bans" },
        pt = { ends = "Terminação", human = "Modo humano", clr = "Limpar memória de bans" },
        de = { ends = "Wortendung", human = "Menschlicher Modus", clr = "Ban-Speicher löschen" },
        fr = { ends = "Fin du mot", human = "Mode humain", clr = "Effacer mémoire des bans" },
        tr = { ends = "Kelime sonu", human = "İnsan modu", clr = "Yasak hafızasını sil" },
        id = { ends = "Akhiran kata", human = "Mode manusia", clr = "Hapus memori ban" },
        it = { ends = "Finale parola", human = "Modalità umana", clr = "Cancella memoria ban" },
        pl = { ends = "Końcówka słowa", human = "Tryb ludzki", clr = "Wyczyść pamięć banów" },
        zh = { ends = "词尾", human = "拟人模式", clr = "清除封禁记忆" },
    }
    local function L(k) return (TR[CFG.lang] or TR.en)[k] end
    local BTN, TXT = Color3.fromRGB(48, 52, 66), Color3.fromRGB(235, 235, 240)

    local row = ui.mk("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = ui.order() }, ui.page)
    local lbl = ui.mk("TextLabel", { Size = UDim2.new(0.5, -4, 1, 0), BackgroundTransparency = 1, TextColor3 = TXT,
        Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }, row)
    local box = ui.mk("TextBox", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0.5, 0, 1, 0),
        BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.GothamBold, TextSize = 12, PlaceholderText = "ю щ э",
        Text = CFG.ends, ClearTextOnFocus = false }, row)
    ui.mk("UICorner", { CornerRadius = UDim.new(0, 5) }, box)
    box.FocusLost:Connect(function()
        CFG.ends = box.Text
        applyEnds()
        API.save()
    end)
    ui.relang[#ui.relang + 1] = function() lbl.Text = L("ends") end
    lbl.Text = L("ends")

    ui.toggle(ui.page, function() return L("human") end, "human")
    ui.button(ui.page, function() return L("clr") .. " (" .. bansCount() .. ")" end,
        function() counts = {}; saveBans(); API.reset() end)
end
