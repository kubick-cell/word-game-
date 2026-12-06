-- Расширение: окончания слов, человечный режим, память банов, конфиги (сохранить / загрузить), список банов.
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
        ru = { ends = "Окончание слов", human = "Человечный режим", clr = "Очистить память банов", tab = "Конфиг", cfgname = "имя конфига", save = "Сохранить конфиг", load = "Загрузить конфиг", saved = "конфиг (%s) сохранён", loaded = "конфиг (%s) загружен", nocfg = "нет такого конфига", needname = "впиши имя конфига", list = "Мои конфиги", bans = "Забаненные слова (тап - убрать)", nobans = "список пуст" },
        en = { ends = "Word ending", human = "Human mode", clr = "Clear ban memory", tab = "Config", cfgname = "config name", save = "Save config", load = "Load config", saved = "config (%s) saved", loaded = "config (%s) loaded", nocfg = "no such config", needname = "enter a config name", list = "My configs", bans = "Banned words (tap to remove)", nobans = "list is empty" },
        es = { ends = "Terminación", human = "Modo humano", clr = "Borrar memoria de bans", tab = "Config", cfgname = "nombre del config", save = "Guardar config", load = "Cargar config", saved = "config (%s) guardado", loaded = "config (%s) cargado", nocfg = "no existe ese config", needname = "escribe un nombre", list = "Mis configs", bans = "Palabras baneadas (toca: quitar)", nobans = "lista vacía" },
        pt = { ends = "Terminação", human = "Modo humano", clr = "Limpar memória de bans", tab = "Config", cfgname = "nome do config", save = "Salvar config", load = "Carregar config", saved = "config (%s) salvo", loaded = "config (%s) carregado", nocfg = "config não existe", needname = "digite um nome", list = "Meus configs", bans = "Palavras banidas (toque: remover)", nobans = "lista vazia" },
        de = { ends = "Wortendung", human = "Menschlicher Modus", clr = "Ban-Speicher löschen", tab = "Konfig", cfgname = "Konfigname", save = "Konfig speichern", load = "Konfig laden", saved = "Konfig (%s) gespeichert", loaded = "Konfig (%s) geladen", nocfg = "Konfig nicht gefunden", needname = "Namen eingeben", list = "Meine Konfigs", bans = "Gesperrte Wörter (Tippen: entfernen)", nobans = "Liste leer" },
        fr = { ends = "Fin du mot", human = "Mode humain", clr = "Effacer mémoire des bans", tab = "Config", cfgname = "nom de config", save = "Sauvegarder config", load = "Charger config", saved = "config (%s) sauvegardée", loaded = "config (%s) chargée", nocfg = "config introuvable", needname = "entre un nom", list = "Mes configs", bans = "Mots bannis (toucher: retirer)", nobans = "liste vide" },
        tr = { ends = "Kelime sonu", human = "İnsan modu", clr = "Yasak hafızasını sil", tab = "Ayar", cfgname = "ayar adı", save = "Ayarı kaydet", load = "Ayarı yükle", saved = "ayar (%s) kaydedildi", loaded = "ayar (%s) yüklendi", nocfg = "böyle ayar yok", needname = "bir ad yaz", list = "Ayarlarım", bans = "Yasaklı kelimeler (dokun: kaldır)", nobans = "liste boş" },
        id = { ends = "Akhiran kata", human = "Mode manusia", clr = "Hapus memori ban", tab = "Config", cfgname = "nama config", save = "Simpan config", load = "Muat config", saved = "config (%s) disimpan", loaded = "config (%s) dimuat", nocfg = "config tidak ada", needname = "ketik nama", list = "Config saya", bans = "Kata terblokir (ketuk: hapus)", nobans = "daftar kosong" },
        it = { ends = "Finale parola", human = "Modalità umana", clr = "Cancella memoria ban", tab = "Config", cfgname = "nome config", save = "Salva config", load = "Carica config", saved = "config (%s) salvato", loaded = "config (%s) caricato", nocfg = "config inesistente", needname = "inserisci un nome", list = "I miei config", bans = "Parole bannate (tocca: rimuovi)", nobans = "lista vuota" },
        pl = { ends = "Końcówka słowa", human = "Tryb ludzki", clr = "Wyczyść pamięć banów", tab = "Konfig", cfgname = "nazwa konfigu", save = "Zapisz konfig", load = "Wczytaj konfig", saved = "konfig (%s) zapisany", loaded = "konfig (%s) wczytany", nocfg = "brak takiego konfigu", needname = "wpisz nazwę", list = "Moje konfigi", bans = "Zbanowane słowa (dotknij: usuń)", nobans = "lista pusta" },
        zh = { ends = "词尾", human = "拟人模式", clr = "清除封禁记忆", tab = "配置", cfgname = "配置名", save = "保存配置", load = "加载配置", saved = "配置(%s)已保存", loaded = "配置(%s)已加载", nocfg = "没有这个配置", needname = "请输入名称", list = "我的配置", bans = "已封禁词(点击移除)", nobans = "列表为空" },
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

    -- вкладка «Конфиг»: сохранить / загрузить настройки и забаненные слова под своим именем
    local P = ui.newPage("cfg", 4)
    for i, k in ipairs({ "main", "time", "more", "cfg" }) do
        local b = ui.tabBtns[k]
        b.Size = UDim2.new(0.25, -2, 1, 0); b.Position = UDim2.new((i - 1) / 4, 0, 0, 0)
    end
    ui.relang[#ui.relang + 1] = function() ui.tabBtns.cfg.Text = L("tab") end
    ui.tabBtns.cfg.Text = L("tab")

    local CF, store = "slovo_configs.json", {}
    pcall(function() if isfile and isfile(CF) then store = HS:JSONDecode(readfile(CF)) end end)
    if type(store) ~= "table" then store = {} end
    local function saveStore() pcall(function() writefile(CF, HS:JSONEncode(store)) end) end

    local nameBox = ui.mk("TextBox", { Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.GothamBold,
        TextSize = 12, ClearTextOnFocus = false, Text = "", LayoutOrder = ui.order() }, P)
    ui.mk("UICorner", { CornerRadius = UDim.new(0, 5) }, nameBox)
    ui.relang[#ui.relang + 1] = function() nameBox.PlaceholderText = L("cfgname") end
    nameBox.PlaceholderText = L("cfgname")
    local function cname() return nameBox.Text:match("^%s*(.-)%s*$") end

    local toastL, tk = nil, 0
    local function toast(msg) -- маленькое сообщение под кнопками
        tk = tk + 1
        local my = tk
        toastL.Text = msg
        if API.onStatus then pcall(API.onStatus, "raw", msg) end
        task.delay(3.5, function() if tk == my then toastL.Text = "" end end)
    end
    local listF, bansF, bansBtn
    local function refreshNames()
        for _, c in ipairs(listF:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
        local names = {}
        for n in pairs(store) do names[#names + 1] = n end
        table.sort(names)
        for _, n in ipairs(names) do
            local b = ui.mk("TextButton", { Size = UDim2.new(1, -6, 0, 22), BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.Gotham,
                TextSize = 12, Text = n }, listF)
            ui.mk("UICorner", { CornerRadius = UDim.new(0, 5) }, b)
            b.MouseButton1Click:Connect(function() nameBox.Text = n end)
        end
    end
    local function banList()
        local t = {}
        for w in pairs(API.banned) do t[#t + 1] = w end
        table.sort(t)
        return t
    end
    local function refreshBans()
        for _, c in ipairs(bansF:GetChildren()) do if c:IsA("TextButton") or c:IsA("TextLabel") then c:Destroy() end end
        local t = banList()
        if #t == 0 then
            ui.mk("TextLabel", { Size = UDim2.new(1, -6, 0, 22), BackgroundTransparency = 1, TextColor3 = TXT, Font = Enum.Font.Gotham,
                TextSize = 12, Text = L("nobans") }, bansF)
        end
        for i = 1, math.min(#t, 400) do
            local w = t[i]
            local b = ui.mk("TextButton", { Size = UDim2.new(1, -6, 0, 22), BackgroundColor3 = BTN, TextColor3 = TXT, Font = Enum.Font.Gotham,
                TextSize = 12, Text = w .. "   ✕" }, bansF)
            ui.mk("UICorner", { CornerRadius = UDim.new(0, 5) }, b)
            b.MouseButton1Click:Connect(function() API.banned[w] = nil; counts[w] = nil; saveBans(); refreshBans() end)
        end
        if bansBtn then bansBtn.Text = L("bans") .. " (" .. #t .. ")" end
    end

    local function doSave()
        local n = cname()
        if n == "" then toast(L("needname")); return end
        local c = {}
        for _, k in ipairs(API.KEYS) do c[k] = CFG[k] end
        store[n] = { cfg = c, bans = banList() }
        saveStore(); refreshNames()
        toast(string.format(L("saved"), n))
    end
    local function doLoad()
        local n = cname()
        local d = store[n]
        if not (d and d.cfg) then toast(L("nocfg")); return end
        for _, k in ipairs(API.KEYS) do
            if type(d.cfg[k]) == type(CFG[k]) then CFG[k] = d.cfg[k] end
        end
        for _, w in ipairs(d.bans or {}) do
            API.banned[w] = true
            counts[w] = math.max(counts[w] or 0, LIM)
        end
        saveBans(); API.save()
        applyEnds(); box.Text = CFG.ends
        for _, f in ipairs(ui.relang) do pcall(f) end
        if API.onHints then pcall(API.onHints) end
        refreshBans()
        toast(string.format(L("loaded"), n))
    end
    ui.button(P, function() return L("save") end, doSave)
    ui.button(P, function() return L("load") end, doLoad)
    toastL = ui.mk("TextLabel", { Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, TextColor3 = Color3.fromRGB(120, 230, 150),
        Font = Enum.Font.GothamBold, TextSize = 12, Text = "", LayoutOrder = ui.order() }, P)
    ui.button(P, function() return L("list") end, function() listF.Visible = not listF.Visible; bansF.Visible = false; refreshNames() end)
    listF = ui.mk("ScrollingFrame", { Size = UDim2.new(1, 0, 0, 90), BackgroundTransparency = 1, Visible = false, ScrollBarThickness = 4,
        AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), LayoutOrder = ui.order() }, P)
    ui.mk("UIListLayout", { Padding = UDim.new(0, 2) }, listF)
    bansBtn = ui.button(P, function() return L("bans") .. " (" .. #banList() .. ")" end,
        function() bansF.Visible = not bansF.Visible; listF.Visible = false; if bansF.Visible then refreshBans() end end)
    bansF = ui.mk("ScrollingFrame", { Size = UDim2.new(1, 0, 0, 120), BackgroundTransparency = 1, Visible = false, ScrollBarThickness = 4,
        AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), LayoutOrder = ui.order() }, P)
    ui.mk("UIListLayout", { Padding = UDim.new(0, 2) }, bansF)
end
