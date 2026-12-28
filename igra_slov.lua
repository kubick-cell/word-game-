local DICT_URLS = {
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar2.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar3.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar4.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar5.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar6.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar7.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar8.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar9.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar10.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar11.lua",
    "https://raw.githubusercontent.com/kubick-cell/word-game-/main/slovar12.lua",
}
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local HS = game:GetService("HttpService")
local VIM = nil
pcall(function() VIM = game:GetService("VirtualInputManager") end)

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local env = (getgenv and getgenv()) or _G

if env.__SLOVO_STOP then
    pcall(env.__SLOVO_STOP)
end

local alive = true
local conns = {}
local function bind(sig, fn)
    local c = sig:Connect(fn)
    conns[#conns + 1] = c
    return c
end

---------------------------------------------------------------- настройки и сохранение
local CFG = {
    solver = true,
    answer = true,
    autoPick = true,
    hint = true,
    dOpp = 0.5,
    dTurn = 0.6,
    dKey = 0.12,
    minLen = 4,
    maxLen = 12,
    tap = "signal",
    pickMode = "rand",
    ends = "",
    human = false,
    fabTrans = 0,
    fabX = 8,
    fabY = 40,
}

local CFG_FILE = "slovo_cfg.json"
local BAN_FILE = "slovo_bans.json"
local PROFILES_FILE = "slovo_configs.json"
local CFG_KEYS = {
    "solver", "answer", "autoPick", "hint",
    "dOpp", "dTurn", "dKey", "minLen", "maxLen",
    "tap", "pickMode", "ends", "human",
    "fabTrans", "fabX", "fabY",
}

local function loadCfg()
    pcall(function()
        if isfile and isfile(CFG_FILE) then
            local t = HS:JSONDecode(readfile(CFG_FILE))
            if type(t) == "table" then
                for _, k in ipairs(CFG_KEYS) do
                    if type(t[k]) == type(CFG[k]) then
                        CFG[k] = t[k]
                    end
                end
            end
        end
    end)
end

local function saveCfg()
    pcall(function()
        if not writefile then return end
        local t = {}
        for _, k in ipairs(CFG_KEYS) do
            t[k] = CFG[k]
        end
        writefile(CFG_FILE, HS:JSONEncode(t))
    end)
end

loadCfg()

---------------------------------------------------------------- текстовые утилиты
local function jit(x)
    return math.max(0.02, x * (0.9 + math.random() * 0.2))
end

local function isCyr(c)
    return (c >= 0x410 and c <= 0x44F) or c == 0x401 or c == 0x451
end

local function ulen(s)
    return utf8.len(s) or #s
end

local function lowerRu(s)
    if type(s) ~= "string" or s == "" then return "" end
    if not utf8.len(s) then return s:lower() end
    local o = {}
    for _, c in utf8.codes(s) do
        local cc = c
        if cc >= 0x410 and cc <= 0x42F then
            cc = cc + 32
        elseif cc == 0x401 then
            cc = 0x451
        elseif cc >= 65 and cc <= 90 then
            cc = cc + 32
        end
        o[#o + 1] = utf8.char(cc)
    end
    return table.concat(o)
end

local function upperRu(s)
    if type(s) ~= "string" or s == "" or not utf8.len(s) then return tostring(s or "") end
    local o = {}
    for _, c in utf8.codes(s) do
        local cc = c
        if cc >= 0x430 and cc <= 0x44F then
            cc = cc - 32
        elseif cc == 0x451 then
            cc = 0x401
        end
        o[#o + 1] = utf8.char(cc)
    end
    return table.concat(o)
end

local function foldYo(s)
    return (s:gsub("ё", "е"))
end

local function firstChar(s)
    if not s or s == "" or not utf8.len(s) then return "" end
    local cp = utf8.codepoint(s, 1)
    return cp and utf8.char(cp) or ""
end

local function single(txt)
    if type(txt) ~= "string" then return nil end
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
    local n = utf8.len(s)
    if not n or n < 3 then return false end
    for _, c in utf8.codes(s) do
        if not (isCyr(c) or c == 45) then return false end
    end
    return true
end

local SKIP_END = { ["ы"] = true, ["ъ"] = true, ["ь"] = true, ["й"] = true }
local function stemWord(w)
    if not utf8.len(w) then return w end
    local cps = {}
    for _, c in utf8.codes(w) do
        cps[#cps + 1] = utf8.char(c)
    end
    local i = #cps
    while i > 1 and SKIP_END[cps[i]] do
        i = i - 1
    end
    return table.concat(cps, "", 1, i)
end

---------------------------------------------------------------- статус и словарь
local onStatus, onHints, onBansChanged
local function setStatus(text)
    if onStatus then
        pcall(onStatus, text)
    end
end

local WORDS_BY_FIRST = {}
local SEEN_W = {}
local WORDS_COUNT = 0
local dictReady = false

local function addWord(rawWord)
    if not rawWord or rawWord == "" then return end
    local w = lowerRu(rawWord)
    local n = utf8.len(w)
    if not n or n < 2 then return end
    for _, c in utf8.codes(w) do
        if not isCyr(c) then return end
    end
    local wf = foldYo(w)
    if SEEN_W[wf] then return end
    SEEN_W[wf] = true

    local fc = firstChar(wf)
    local bucket = WORDS_BY_FIRST[fc]
    if not bucket then
        bucket = {}
        WORDS_BY_FIRST[fc] = bucket
    end
    bucket[#bucket + 1] = {
        w = w,
        wf = wf,
        len = n,
        stem = stemWord(wf),
    }
    WORDS_COUNT = WORDS_COUNT + 1
end

local function ingestBlock(text)
    if type(text) ~= "string" or text == "" then return end
    local count = 0
    for w in text:gmatch("%S+") do
        addWord(w)
        count = count + 1
        if count % 6000 == 0 then
            if not alive then return end
            task.wait()
        end
    end
end

local function ingestSource(src)
    if type(src) ~= "string" or src == "" then return end
    local pos = 1
    local foundBracket = false
    while true do
        local s = src:find("[[", pos, true)
        if not s then break end
        local e = src:find("]]", s + 2, true) or (#src + 1)
        foundBracket = true
        ingestBlock(src:sub(s + 2, e - 1))
        pos = e + 2
        if not alive then return end
    end
    if not foundBracket then
        ingestBlock(src)
    end
end

---------------------------------------------------------------- окончания, баны и подбор
local endTokens = {}
local function applyEnds()
    endTokens = {}
    local clean = foldYo(lowerRu(CFG.ends))
    for tok in clean:gmatch("[^%s,;./]+") do
        if tok ~= "" then
            endTokens[#endTokens + 1] = tok
        end
    end
end
applyEnds()

local function matchEnds(st)
    for i = 1, #endTokens do
        local t = endTokens[i]
        if #t <= #st and st:sub(-#t) == t then
            return true
        end
    end
    return false
end

local used, banned = {}, {}
local BAN_LIM = 2
local banCounts = {}

local function loadBans()
    banCounts = {}
    pcall(function()
        if isfile and isfile(BAN_FILE) then
            local raw = HS:JSONDecode(readfile(BAN_FILE))
            if type(raw) == "table" then
                for w, c in pairs(raw) do
                    if type(w) == "string" and type(c) == "number" then
                        local wf = foldYo(lowerRu(w))
                        banCounts[wf] = math.max(banCounts[wf] or 0, c)
                    end
                end
            end
        end
    end)
end

local function saveBans()
    pcall(function()
        if writefile then
            writefile(BAN_FILE, HS:JSONEncode(banCounts))
        end
    end)
end

local function applyBans()
    for w, c in pairs(banCounts) do
        if c >= BAN_LIM then
            banned[w] = true
        end
    end
end

local function permBansCount()
    local n = 0
    for _, c in pairs(banCounts) do
        if c >= BAN_LIM then n = n + 1 end
    end
    return n
end

local function banList()
    local t = {}
    for w in pairs(banned) do
        t[#t + 1] = w
    end
    table.sort(t)
    return t
end

loadBans()
applyBans()

local function candidates(prefix, nofilter)
    if not prefix or prefix == "" then return {} end
    local pf = foldYo(lowerRu(prefix))
    local bucket = WORDS_BY_FIRST[firstChar(pf)]
    if not bucket then return {} end

    local lo, hi = CFG.minLen, CFG.maxLen
    if lo > hi then lo, hi = hi, lo end
    local pl = #pf
    local useEnds = (not nofilter) and (#endTokens > 0)
    local r = {}

    for i = 1, #bucket do
        local e = bucket[i]
        if e.len >= lo and e.len <= hi then
            local wf = e.wf
            if #wf >= pl and wf:sub(1, pl) == pf and not used[wf] and not banned[wf] then
                if not useEnds or matchEnds(e.stem) then
                    r[#r + 1] = e.w
                end
            end
        end
    end

    if #r == 0 and useEnds then
        return candidates(prefix, true)
    end
    return r
end
---------------------------------------------------------------- чтение экрана игры
local function guiList()
    local r = {}
    for _, g in ipairs(PG:GetChildren()) do
        if g.Name ~= "SlovoMenu" then
            for _, d in ipairs(g:GetDescendants()) do
                r[#r + 1] = d
            end
        end
    end
    return r
end

local function shown(o)
    local p = o
    while p and p ~= PG do
        if p:IsA("GuiObject") then
            if not p.Visible then return false end
        elseif p:IsA("LayerCollector") then
            if not p.Enabled then return false end
        end
        p = p.Parent
    end
    return true
end

local function distinct(t)
    local n, seen = 0, {}
    for _, s in ipairs(t) do
        if not seen[s.l] then
            seen[s.l] = true
            n = n + 1
        end
    end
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
                local c = foldYo(n)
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
    for _, s in ipairs(all) do
        table.insert(s.up and upl or lo, s)
    end
    local ks
    if distinct(lo) >= 20 then
        ks = lo; S.tiles = upl
    elseif distinct(upl) >= 20 then
        ks = upl; S.tiles = lo
    else
        ks = {}; S.tiles = all
    end
    for _, s in ipairs(ks) do
        if not S.keys[s.l] then S.keys[s.l] = s.o end
    end
    S.kb = distinct(ks) >= 20
    return S
end

local function charTiles(plr)
    local r = {}
    local ch = plr.Character
    if ch then
        for _, d in ipairs(ch:GetDescendants()) do
            if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text ~= ""
                and d.AbsoluteSize.X > 0 and shown(d) then
                local l, up = single(d.Text)
                if l then
                    r[#r + 1] = { o = d, l = l, up = up }
                end
            end
        end
    end
    return r
end

local function typedFrom(tiles)
    if #tiles == 0 then return "" end
    local a = {}
    for i, t in ipairs(tiles) do a[i] = t end
    table.sort(a, function(x, y) return x.o.AbsolutePosition.Y < y.o.AbsolutePosition.Y end)
    local groups, cur, lastY = {}, nil, 0
    for _, t in ipairs(a) do
        local y = t.o.AbsolutePosition.Y
        if not cur or y - lastY > 45 then
            cur = {}
            groups[#groups + 1] = cur
        end
        cur[#cur + 1] = t
        lastY = y
    end
    local cam = workspace.CurrentCamera
    local c = cam and cam.ViewportSize / 2 or Vector2.new(0, 0)
    local best, bd
    for _, g in ipairs(groups) do
        local sx, sy = 0, 0
        for _, t in ipairs(g) do
            sx = sx + t.o.AbsolutePosition.X
            sy = sy + t.o.AbsolutePosition.Y
        end
        local d = math.abs(sx / #g - c.X) + 0.3 * math.abs(sy / #g - c.Y) - #g * 5
        if not bd or d < bd then
            best, bd = g, d
        end
    end
    table.sort(best, function(x, y) return x.o.AbsolutePosition.X < y.o.AbsolutePosition.X end)
    local out = {}
    for _, t in ipairs(best) do out[#out + 1] = t.l end
    return table.concat(out)
end

---------------------------------------------------------------- нажатия и человечный режим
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
                local ok, cs = pcall(getconnections, s)
                if ok and cs and #cs > 0 then
                    if firesignal then
                        pcall(firesignal, s)
                    else
                        for _, c in ipairs(cs) do pcall(function() c:Fire() end) end
                    end
                    fired = true
                    break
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

local typos, typoed = 0, false
local function humanThink()
    typos, typoed = 0, false
    if CFG.human then
        task.wait(0.2 + math.random() * 1.2)
        if math.random() < 0.15 then
            task.wait(0.8 + math.random() * 1.2)
        end
    end
end

local function humanKeyWait(base)
    if not CFG.human then return jit(base) end
    if math.random() < 0.08 then
        base = base + 0.2 + math.random() * 0.3
    end
    return math.max(0.03, base * (0.6 + math.random()))
end

local function humanMaybeTypo(S, ch)
    if not CFG.human or typos > 0 or not S.back or math.random() > 0.02 then return end
    local keys = {}
    for k in pairs(S.keys) do
        if k ~= ch then keys[#keys + 1] = k end
    end
    if #keys == 0 then return end
    typos, typoed = 1, true
    press(S.keys[keys[math.random(#keys)]])
    task.wait(0.15 + math.random() * 0.25)
    press(S.back)
    task.wait(0.1 + math.random() * 0.2)
end

local function resolveKey(keys, ch)
    if keys[ch] then return keys[ch] end
    if ch == "ё" and keys["е"] then return keys["е"] end
    if ch == "е" and keys["ё"] then return keys["ё"] end
    return nil
end

---------------------------------------------------------------- игровая логика
local busy, handled = false, false
local lastOpp, lastPick = 0, 0
local peek = {}
local mineS = { text = "", first = "", t = 0 }
local pgS = { text = "", first = "", t = 0 }

local hintPrefix, hints, hintOpp = "", {}, false

local function commit(s)
    local p = s.peak
    if p and p ~= "" and ulen(p) >= 2 and ulen(p) > ulen(s.first) then
        used[foldYo(p)] = true
        lastOpp = os.clock()
    end
end

local function track(key, txt)
    local s = peek[key]
    if not s then
        s = { text = "", first = "", t = 0, base = 0, peak = "" }
        peek[key] = s
    end
    if txt ~= s.text then
        local now = os.clock()
        local ext = s.text ~= "" and txt:sub(1, #s.text) == s.text
        if not ext then commit(s) end
        if txt == "" then
            s.first = ""; s.peak = ""
        elseif not ext then
            local keep = s.first ~= "" and now - s.base >= 0.8 and txt:sub(1, #s.first) == s.first
            if not keep then
                s.first = txt
                s.base = now
            end
            s.peak = txt
        else
            if now - s.base < 0.8 then s.first = txt end
            s.peak = txt
        end
        s.text = txt
        s.t = now
    end
    return s
end

local function runAsync(fn)
    busy = true
    task.spawn(function()
        local ok, e = pcall(fn)
        busy = false
        if not ok then
            setStatus("ошибка: " .. tostring(e):sub(1, 70))
        end
    end)
end

local function choose(list, n)
    local a = {}
    for i = 1, #list do a[i] = list[i] end
    for i = #a, 2, -1 do
        local j = math.random(i)
        a[i], a[j] = a[j], a[i]
    end
    if CFG.pickMode == "long" then
        table.sort(a, function(x, y) return ulen(x) > ulen(y) end)
    elseif CFG.pickMode == "short" then
        table.sort(a, function(x, y) return ulen(x) < ulen(y) end)
    end
    local r = {}
    for i = 1, math.min(n, #a) do r[i] = a[i] end
    return r
end

local function myTyped(S)
    local t = typedFrom(charTiles(LP))
    if t == "" then t = typedFrom(S.tiles) end
    return t
end

local function typeLetters(S, rest)
    for _, c in utf8.codes(rest) do
        if not resolveKey(S.keys, utf8.char(c)) then return false end
    end
    for _, c in utf8.codes(rest) do
        if not alive then return false end
        local ch = utf8.char(c)
        local keyObj = resolveKey(S.keys, ch)
        if not keyObj then return false end
        humanMaybeTypo(S, ch)
        press(keyObj)
        task.wait(humanKeyWait(CFG.dKey))
    end
    return true
end

local function recordBan(w)
    local wf = foldYo(w)
    banned[wf] = true
    if not typoed then
        banCounts[wf] = (banCounts[wf] or 0) + 1
        saveBans()
    end
    if onBansChanged then pcall(onBansChanged) end
end

local function clearInput(S2)
    if S2.clear then
        press(S2.clear)
        task.wait(0.25)
    elseif S2.back then
        local cur = myTyped(S2)
        local count = math.clamp(ulen(cur), 1, 20)
        for _ = 1, count do
            press(S2.back)
            task.wait(0.05)
        end
        task.wait(0.2)
    end
end

local function submitWord(w)
    local S2 = scan()
    if not (S2.phase == "type" and S2.kb and S2.enter) then return "abort" end

    local wf = foldYo(w)
    local typed = myTyped(S2)
    local rest = w

    if typed ~= "" then
        local tf = foldYo(typed)
        if wf:sub(1, #tf) == tf then
            rest = w:sub(#typed + 1)
        else
            clearInput(S2)
            local SAfter = scan()
            if not (SAfter.phase == "type" and SAfter.kb) then return "abort" end
            local afterTyped = myTyped(SAfter)
            if afterTyped ~= "" then
                local af = foldYo(afterTyped)
                if wf:sub(1, #af) == af then
                    rest = w:sub(#afterTyped + 1)
                end
            end
            S2 = SAfter
        end
    end

    if rest ~= "" and not typeLetters(S2, rest) then
        recordBan(w)
        return "rej"
    end

    task.wait(0.15)
    press(S2.enter)
    task.wait(0.85)

    local S3 = scan()
    if S3.phase == "type" and S3.kb then
        recordBan(w)
        clearInput(S3)
        return "rej"
    end

    used[wf] = true
    return "ok"
end

local function currentPrefix()
    if pgS.first ~= "" then return pgS.first end
    return mineS.first
end

local function answer()
    task.wait(jit(CFG.dTurn))
    if os.clock() - lastOpp < 3 then
        task.wait(jit(CFG.dOpp))
    end
    local n = 0
    while (os.clock() - math.max(mineS.t, pgS.t) < 0.4 or not dictReady) and n < 35 do
        if not alive then return end
        task.wait(0.05)
        n = n + 1
    end
    humanThink()
    if not alive or not CFG.solver then return end

    local S = scan()
    if not (S.phase == "type" and S.kb) then return end
    local prefix = currentPrefix()
    if prefix == "" then
        setStatus("жду задание...")
        handled = false
        return
    end

    for _ = 1, 6 do
        if not alive or not CFG.solver then return end
        local list = candidates(prefix)
        if #list == 0 then
            setStatus("нет слов на: " .. prefix)
            return
        end
        local w = choose(list, 1)[1]
        setStatus(prefix .. " > " .. w)
        if not CFG.answer then return end
        local res = submitWord(w)
        if res == "ok" then
            setStatus("ок: " .. w)
            return
        elseif res == "abort" then
            return
        end
    end
    setStatus("не удалось подобрать слово")
end

local function pickLetter()
    task.wait(jit(CFG.dTurn))
    if not alive or not CFG.autoPick then return end
    local S = scan()
    if S.phase ~= "pick" or #S.tiles == 0 then return end
    local best, bestN = nil, -1
    for _, t in ipairs(S.tiles) do
        local n = #candidates(t.l) + math.random() * 0.5
        if n > bestN then
            best, bestN = t, n
        end
    end
    if best then
        setStatus("буква: " .. best.l)
        press(best.o)
        lastPick = os.clock()
    end
end

local function setHints(prefix, list)
    hintPrefix, hints = prefix, list
    if onHints then pcall(onHints) end
end

local function makeHints(prefix)
    setHints(prefix, choose(candidates(prefix), 5))
end

local function rerollHints()
    if hintPrefix ~= "" then
        makeHints(hintPrefix)
    end
end

local function pickHintWord(w)
    if busy or hintOpp then return end
    runAsync(function()
        local res = submitWord(w)
        if res == "ok" then
            setStatus("ок: " .. w)
        elseif res == "rej" then
            setStatus("не принято: " .. w)
        end
    end)
end

local function wantHints(S)
    if S.phase == "pick" then return "", false end
    if S.kb then
        if pgS.first ~= "" then return pgS.first, false end
        if mineS.first ~= "" then return mineS.first, false end
    else
        local best
        for _, p in ipairs(Players:GetPlayers()) do
            local s = (p ~= LP) and peek[p.UserId]
            if s and s.text ~= "" and s.first ~= "" and os.clock() - s.t < 40 and (not best or s.t > best.t) then
                best = s
            end
        end
        if best then return best.first, true end
        if S.phase == "type" and pgS.first ~= "" then return pgS.first, true end
    end
    return "", false
end

    if S.phase ~= "type" then return "", false end
    if S.kb then
        if pgS.first ~= "" then return pgS.first, false end
        if mineS.first ~= "" then return mineS.first, false end
    else
        if pgS.first ~= "" then return pgS.first, true end
        local best
        for _, p in ipairs(Players:GetPlayers()) do
            local s = (p ~= LP) and peek[p.UserId]
            if s and s.first ~= "" and os.clock() - s.t < 40 and (not best or s.t > best.t) then
                best = s
            end
        end
        if best then return best.first, true end
    end
    return "", false
end

local function refreshHints(S)
    if busy then return end
    local p, opp = "", false
    if CFG.hint then
        p, opp = wantHints(S)
    end
    if p ~= hintPrefix or opp ~= hintOpp then
        hintOpp = opp
        if p == "" then
            setHints("", {})
        else
            makeHints(p)
        end
    end
end

local function dumpUI()
    local L = {}
    for _, d in ipairs(guiList()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")) and d.Text ~= "" and shown(d) then
            local p = d.AbsolutePosition
            L[#L + 1] = string.format("%s | %s | '%s' | %d,%d",
                d.ClassName,
                d:GetFullName():gsub("^Players%.[^.]+%.", ""),
                d.Text:sub(1, 30),
                math.floor(p.X), math.floor(p.Y))
            if #L >= 200 then break end
        end
    end
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then
            for _, d in ipairs(p.Character:GetDescendants()) do
                if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text ~= "" and #L < 300 then
                    L[#L + 1] = "[CHAR " .. p.Name .. "] " .. d.ClassName
                        .. " | " .. d.Parent:GetFullName():gsub("^Workspace%.", "")
                        .. " | '" .. d.Text:sub(1, 20) .. "' | shown=" .. tostring(shown(d))
                end
            end
        end
    end
    local ws = 0
    for _, d in ipairs(workspace:GetDescendants()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and single(d.Text) and ws < 40 and not d:IsDescendantOf(Players) then
            ws = ws + 1
            L[#L + 1] = "[WS] " .. d:GetFullName():gsub("^Workspace%.", "")
                .. " | '" .. d.Text .. "' | shown=" .. tostring(shown(d))
        end
    end
    local txt = table.concat(L, "\n")
    print(txt)
    local clip = setclipboard or toclipboard or (Clipboard and Clipboard.set)
    local ok = clip and pcall(clip, txt)
    setStatus(ok and "дамп в буфере обмена" or "дамп в консоли (/console)")
end

local function resetHistory()
    used = {}
    for k in pairs(banned) do banned[k] = nil end
    applyBans()
    if onBansChanged then pcall(onBansChanged) end
    setStatus("история сброшена")
end
---------------------------------------------------------------- интерфейс
local gui = Instance.new("ScreenGui")
gui.Name = "SlovoMenu"
gui.ResetOnSpawn = false
gui.DisplayOrder = 999

local oldGui = PG:FindFirstChild("SlovoMenu")
if oldGui then oldGui:Destroy() end
gui.Parent = PG

env.__SLOVO_STOP = function()
    alive = false
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(conns)
    pcall(function()
        if gui and gui.Parent then gui:Destroy() end
    end)
end

do
    local function mk(cls, props, parent)
        local o = Instance.new(cls)
        for k, v in pairs(props) do o[k] = v end
        o.Parent = parent
        return o
    end
    local function round(p, r)
        mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, p)
    end

    local BG = Color3.fromRGB(28, 30, 38)
    local BTN = Color3.fromRGB(48, 52, 66)
    local TXT = Color3.fromRGB(235, 235, 240)
    local BLUE = Color3.fromRGB(60, 110, 230)
    local GREEN = Color3.fromRGB(40, 120, 70)
    local RED = Color3.fromRGB(120, 50, 50)

    local order = 0
    local function nextOrder() order = order + 1; return order end
    local refreshUI = {}
    local function syncAllUI()
        for _, f in ipairs(refreshUI) do pcall(f) end
    end

    local root = mk("Frame", {
        Size = UDim2.fromOffset(256, 26),
        Position = UDim2.fromOffset(58, 40),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = BG,
        BorderSizePixel = 0,
        Visible = true,
    }, gui)
    mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, root)
    round(root, 8)

    local title = mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundColor3 = BLUE,
        Active = true,
        Text = "  Игра слов 🇷🇺",
        TextColor3 = TXT,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 0,
    }, root)
    round(title, 8)

    local body = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        LayoutOrder = 1,
    }, root)
    mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, body)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5) }, body)

    local function tbtn(text, x, w, fs)
        return mk("TextButton", {
            Size = UDim2.fromOffset(w, 26),
            Position = UDim2.new(1, x, 0, 0),
            BackgroundTransparency = 1,
            Text = text,
            TextColor3 = TXT,
            TextSize = fs,
            Font = Enum.Font.GothamBold,
        }, title)
    end

    local closeBtn = tbtn("✕", -26, 26, 14)
    local minBtn = tbtn("–", -52, 26, 18)
    local ghostBtn = tbtn("◎", -78, 26, 14)

    local cam0 = workspace.CurrentCamera
    local vp0 = cam0 and cam0.ViewportSize or Vector2.new(1000, 600)
    local startX = math.clamp(CFG.fabX, 0, math.max(0, vp0.X - 46))
    local startY = math.clamp(CFG.fabY, 0, math.max(0, vp0.Y - 46))

    local fab = mk("TextButton", {
        Name = "fab",
        Size = UDim2.fromOffset(44, 44),
        Position = UDim2.fromOffset(startX, startY),
        BackgroundColor3 = BLUE,
        Text = "K",
        TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.GothamBold,
        TextSize = 22,
        AutoButtonColor = false,
        ZIndex = 20,
    }, gui)
    mk("UICorner", { CornerRadius = UDim.new(1, 0) }, fab)
    local fabStroke = mk("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2, Transparency = 0.4 }, fab)

    local function updateFabAppearance()
        local tr = math.clamp(CFG.fabTrans, 0, 1)
        if root.Visible and tr >= 0.99 then
            fab.BackgroundTransparency = 0.65
            fab.TextTransparency = 0.3
            fabStroke.Transparency = 0.5
        else
            fab.BackgroundTransparency = tr
            fab.TextTransparency = tr
            fabStroke.Transparency = (tr >= 0.99) and 1 or math.clamp(tr + 0.35, 0, 1)
        end
        ghostBtn.TextColor3 = (tr >= 0.99) and Color3.fromRGB(140, 230, 160) or TXT
    end
    refreshUI[#refreshUI + 1] = updateFabAppearance

    local function setMenuVisible(v)
        root.Visible = v
        updateFabAppearance()
    end

    minBtn.MouseButton1Click:Connect(function() setMenuVisible(false) end)
    closeBtn.MouseButton1Click:Connect(function() env.__SLOVO_STOP() end)
    ghostBtn.MouseButton1Click:Connect(function()
        CFG.fabTrans = (CFG.fabTrans >= 0.99) and 0 or 1
        saveCfg()
        syncAllUI()
        setStatus(CFG.fabTrans >= 0.99 and "Кнопка K: невидима при сворачивании" or "Кнопка K: видна")
    end)

    do
        local dragInput, sp, si
        title.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
                dragInput = i; sp = root.Position; si = i.Position
            end
        end)
        bind(UIS.InputChanged, function(i)
            if not dragInput then return end
            local isT = dragInput.UserInputType == Enum.UserInputType.Touch and i == dragInput
            local isM = dragInput.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseMovement
            if isT or isM then
                local d = i.Position - si
                root.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
            end
        end)
        bind(UIS.InputEnded, function(i)
            if dragInput == i then dragInput = nil end
        end)
    end

    do
        local dragInput, moved, sp, si
        fab.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
                dragInput = i; moved = false; sp = fab.AbsolutePosition; si = i.Position
            end
        end)
        bind(UIS.InputChanged, function(i)
            if not dragInput then return end
            local isT = dragInput.UserInputType == Enum.UserInputType.Touch and i == dragInput
            local isM = dragInput.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseMovement
            if isT or isM then
                local d = i.Position - si
                if d.Magnitude > 8 then moved = true end
                if moved then
                    local cam = workspace.CurrentCamera
                    local vp = cam and cam.ViewportSize or Vector2.new(1000, 600)
                    local nx = math.clamp(sp.X + d.X, 0, math.max(0, vp.X - fab.AbsoluteSize.X))
                    local ny = math.clamp(sp.Y + d.Y, 0, math.max(0, vp.Y - fab.AbsoluteSize.Y))
                    fab.Position = UDim2.fromOffset(nx, ny)
                end
            end
        end)
        bind(UIS.InputEnded, function(i)
            if dragInput == i then
                if moved then
                    CFG.fabX = math.floor(fab.Position.X.Offset)
                    CFG.fabY = math.floor(fab.Position.Y.Offset)
                    saveCfg()
                else
                    setMenuVisible(not root.Visible)
                end
                dragInput = nil
            end
        end)
    end

    local tabs = mk("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = nextOrder() }, body)
    local pages, tabBtns = {}, {}
    local function showPage(n)
        for k, p in pairs(pages) do p.Visible = (k == n) end
        for k, b in pairs(tabBtns) do b.BackgroundColor3 = (k == n) and BLUE or BTN end
    end
    local function newPage(key, labelTxt, idx)
        local b = mk("TextButton", {
            Size = UDim2.new(0.25, -2, 1, 0),
            Position = UDim2.new((idx - 1) / 4, 0, 0, 0),
            BackgroundColor3 = BTN,
            TextColor3 = TXT,
            Font = Enum.Font.GothamBold,
            TextSize = 11,
            TextScaled = true,
            Text = labelTxt,
        }, tabs)
        mk("UITextSizeConstraint", { MaxTextSize = 11 }, b)
        round(b)
        b.MouseButton1Click:Connect(function() showPage(key) end)
        tabBtns[key] = b
        local p = mk("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            LayoutOrder = nextOrder(),
            Visible = false,
        }, body)
        mk("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, p)
        pages[key] = p
        return p
    end

    local pMain = newPage("main", "Главная", 1)
    local pTime = newPage("time", "Время", 2)
    local pMore = newPage("more", "Ещё", 3)
    local pCfg = newPage("cfg", "Конфиг", 4)

    local function button(parent, textFn, fn, colorFn)
        local b = mk("TextButton", {
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundColor3 = BTN,
            TextColor3 = TXT,
            Font = Enum.Font.Gotham,
            TextSize = 12,
            TextScaled = true,
            LayoutOrder = nextOrder(),
        }, parent)
        mk("UITextSizeConstraint", { MaxTextSize = 12 }, b)
        mk("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, b)
        round(b)
        local function upd()
            b.Text = textFn()
            if colorFn then b.BackgroundColor3 = colorFn() end
        end
        refreshUI[#refreshUI + 1] = upd
        upd()
        b.MouseButton1Click:Connect(function() fn(b); upd() end)
        return b, upd
    end

    local function toggle(parent, label, key)
        return button(parent,
            function() return label .. ": " .. (CFG[key] and "ВКЛ" or "ВЫКЛ") end,
            function() CFG[key] = not CFG[key]; saveCfg() end,
            function() return CFG[key] and GREEN or RED end)
    end

    local sliders, activeSlider = {}, nil
    local function fmtv(fmt, v)
        if fmt == "%d" then v = math.floor(v + 0.5) end
        return string.format(fmt, v)
    end
    local function slider(parent, labelTxt, key, lo, hi, step, fmt, minV, maxV)
        local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1, Active = true, LayoutOrder = nextOrder() }, parent)
        mk("TextLabel", {
            Size = UDim2.new(1, -60, 0, 20),
            BackgroundTransparency = 1,
            TextColor3 = TXT,
            Font = Enum.Font.Gotham,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Text = labelTxt,
        }, row)
        local box = mk("TextBox", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, 0, 0, 0),
            Size = UDim2.fromOffset(56, 20),
            BackgroundColor3 = BTN,
            TextColor3 = TXT,
            Font = Enum.Font.GothamBold,
            TextSize = 12,
            ClearTextOnFocus = true,
            PlaceholderText = "0",
            Text = "",
        }, row)
        round(box, 5)
        local track = mk("Frame", { Position = UDim2.new(0, 8, 0, 32), Size = UDim2.new(1, -16, 0, 6), BackgroundColor3 = BTN, BorderSizePixel = 0 }, row)
        round(track, 3)
        local fill = mk("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = BLUE, BorderSizePixel = 0 }, track)
        round(fill, 3)
        local knob = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(18, 18), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 2 }, track)
        round(knob, 9)

        local function refresh()
            local t = math.clamp((CFG[key] - lo) / (hi - lo), 0, 1)
            fill.Size = UDim2.new(t, 0, 1, 0)
            knob.Position = UDim2.new(t, 0, 0.5, 0)
            if not box:IsFocused() then box.Text = fmtv(fmt, CFG[key]) end
        end
        local function fix()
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
                activeSlider = setX
                setX(i.Position.X)
            end
        end)
        box.FocusLost:Connect(function()
            local v = tonumber((box.Text:gsub(",", ".")))
            if v then
                v = math.clamp(v, minV, maxV)
                if step >= 1 then v = math.floor(v + 0.5) end
                CFG[key] = v
                saveCfg()
            end
            fix()
        end)
        sliders[#sliders + 1] = refresh
        refreshUI[#refreshUI + 1] = refresh
        refresh()
    end

    bind(UIS.InputChanged, function(i)
        if activeSlider and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            activeSlider(i.Position.X)
        end
    end)
    bind(UIS.InputEnded, function(i)
        if activeSlider and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1) then
            activeSlider = nil
            saveCfg()
        end
    end)

    -- Вкладка «Главная»
    local grid = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = nextOrder() }, pMain)
    mk("UIGridLayout", { CellSize = UDim2.new(0.5, -2, 0, 26), CellPadding = UDim2.fromOffset(4, 4), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
    toggle(grid, "Подсказки", "hint")
    toggle(grid, "Auto Solver", "solver")
    toggle(grid, "Auto Answer", "answer")
    toggle(grid, "Авто-буква", "autoPick")

    local MODE_NEXT = { rand = "long", long = "short", short = "rand" }
    local MODE_NAME = { rand = "Случайные", long = "Длинные", short = "Короткие" }
    button(pMain,
        function() return "Слова: " .. (MODE_NAME[CFG.pickMode] or "Случайные") end,
        function() CFG.pickMode = MODE_NEXT[CFG.pickMode] or "rand"; saveCfg() end)

    local FAB_STEPS = { 0, 0.45, 0.8, 1 }
    button(pMain,
        function()
            local p = math.floor(math.clamp(CFG.fabTrans, 0, 1) * 100 + 0.5)
            return p >= 100 and "Кнопка K: 100% (невидима)" or ("Прозрачность K: " .. p .. "%")
        end,
        function()
            local idx = 1
            for i, v in ipairs(FAB_STEPS) do
                if math.abs(v - CFG.fabTrans) < 0.08 then idx = i; break end
            end
            CFG.fabTrans = FAB_STEPS[(idx % #FAB_STEPS) + 1]
            saveCfg()
            updateFabAppearance()
        end)

    local statusLbl = mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(170, 200, 255),
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextWrapped = true,
        Text = "Загрузка словаря...",
        LayoutOrder = nextOrder(),
    }, pMain)
    onStatus = function(txt)
        if statusLbl and statusLbl.Parent then statusLbl.Text = tostring(txt) end
    end

    mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(240, 190, 90),
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextWrapped = true,
        Text = "⚠ Только для игры «Игра слов» 🇷🇺",
        LayoutOrder = nextOrder(),
    }, pMain)

    -- Вкладка «Время»
    slider(pTime, "После слова врага, с", "dOpp", 0, 5, 0.1, "%.1f", 0, 60)
    slider(pTime, "После смены хода, с", "dTurn", 0, 5, 0.1, "%.1f", 0, 60)
    slider(pTime, "Между буквами, с", "dKey", 0.02, 1, 0.01, "%.2f", 0.01, 5)
    slider(pTime, "Мин. длина слова", "minLen", 2, 20, 1, "%d", 2, 40)
    slider(pTime, "Макс. длина слова", "maxLen", 2, 25, 1, "%d", 2, 60)

    -- Вкладка «Ещё»
    button(pMore,
        function() return "Tap: " .. CFG.tap:upper() end,
        function() CFG.tap = (CFG.tap == "signal") and "vim" or "signal"; saveCfg() end)

    local endsRow = mk("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = nextOrder() }, pMore)
    mk("TextLabel", {
        Size = UDim2.new(0.5, -4, 1, 0),
        BackgroundTransparency = 1,
        TextColor3 = TXT,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Text = "Окончание слов",
    }, endsRow)
    local endsBox = mk("TextBox", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.new(0.5, 0, 1, 0),
        BackgroundColor3 = BTN,
        TextColor3 = TXT,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        PlaceholderText = "ю щ э ф ц",
        Text = CFG.ends,
        ClearTextOnFocus = false,
    }, endsRow)
    round(endsBox, 5)
    endsBox.FocusLost:Connect(function()
        CFG.ends = endsBox.Text
        applyEnds()
        saveCfg()
        if hintPrefix ~= "" then makeHints(hintPrefix) end
    end)
    refreshUI[#refreshUI + 1] = function()
        if not endsBox:IsFocused() then endsBox.Text = CFG.ends end
    end

    toggle(pMore, "Человечный режим", "human")
    local _, updClearBansBtn = button(pMore,
        function() return "Очистить память банов (" .. permBansCount() .. ")" end,
        function()
            banCounts = {}
            saveBans()
            resetHistory()
        end)
    button(pMore, function() return "Дамп UI (отладка)" end, dumpUI)
    button(pMore, function() return "Сбросить историю слов" end, resetHistory)

    -- Вкладка «Конфиг»
    do
        local store = {}
        pcall(function()
            if isfile and isfile(PROFILES_FILE) then
                local dec = HS:JSONDecode(readfile(PROFILES_FILE))
                if type(dec) == "table" then store = dec end
            end
        end)
        local function saveStore()
            pcall(function()
                if writefile then writefile(PROFILES_FILE, HS:JSONEncode(store)) end
            end)
        end

        local nameBox = mk("TextBox", {
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundColor3 = BTN,
            TextColor3 = TXT,
            Font = Enum.Font.GothamBold,
            TextSize = 12,
            ClearTextOnFocus = false,
            PlaceholderText = "имя конфига",
            Text = "",
            LayoutOrder = nextOrder(),
        }, pCfg)
        round(nameBox, 5)
        local function cname() return nameBox.Text:match("^%s*(.-)%s*$") end

        local toastL, tk = nil, 0
        local function toast(msg)
            tk = tk + 1
            local my = tk
            if toastL then toastL.Text = msg end
            setStatus(msg)
            task.delay(3.5, function()
                if tk == my and toastL and toastL.Parent then toastL.Text = "" end
            end)
        end

        local listF, bansF, bansBtn
        local function refreshNames()
            for _, c in ipairs(listF:GetChildren()) do
                if c:IsA("TextButton") then c:Destroy() end
            end
                     local names = {}
            for n in pairs(store) do names[#names + 1] = n end
            table.sort(names)
            for _, n in ipairs(names) do
                local b = mk("TextButton", {
                    Size = UDim2.new(1, -6, 0, 22),
                    BackgroundColor3 = BTN,
                    TextColor3 = TXT,
                    Font = Enum.Font.Gotham,
                    TextSize = 12,
                    Text = n,
                }, listF)
                round(b, 5)
                b.MouseButton1Click:Connect(function() nameBox.Text = n end)
            end
        end

        local function refreshBans()
            local t = banList()
            if bansBtn then
                bansBtn.Text = "Забаненные слова (" .. #t .. ")"
            end
            updClearBansBtn()
            if not (bansF and bansF.Visible) then return end
            for _, c in ipairs(bansF:GetChildren()) do
                if c:IsA("TextButton") or c:IsA("TextLabel") then c:Destroy() end
            end
            if #t == 0 then
                mk("TextLabel", {
                    Size = UDim2.new(1, -6, 0, 22),
                    BackgroundTransparency = 1,
                    TextColor3 = TXT,
                    Font = Enum.Font.Gotham,
                    TextSize = 12,
                    Text = "список пуст",
                }, bansF)
                return
            end
            for i = 1, math.min(#t, 400) do
                local w = t[i]
                local b = mk("TextButton", {
                    Size = UDim2.new(1, -6, 0, 22),
                    BackgroundColor3 = BTN,
                    TextColor3 = TXT,
                    Font = Enum.Font.Gotham,
                    TextSize = 12,
                    Text = w .. "   ✕",
                }, bansF)
                round(b, 5)
                b.MouseButton1Click:Connect(function()
                    banned[w] = nil
                    banCounts[w] = nil
                    saveBans()
                    refreshBans()
                end)
            end
        end
        onBansChanged = refreshBans

        button(pCfg, function() return "Сохранить конфиг" end, function()
            local n = cname()
            if n == "" then toast("впиши имя конфига"); return end
            local c = {}
            for _, k in ipairs(CFG_KEYS) do c[k] = CFG[k] end
            store[n] = { cfg = c, bans = banList() }
            saveStore()
            refreshNames()
            toast("конфиг (" .. n .. ") сохранён")
        end)

        button(pCfg, function() return "Загрузить конфиг" end, function()
            local n = cname()
            local d = store[n]
            if not (d and d.cfg) then toast("нет такого конфига"); return end
            for _, k in ipairs(CFG_KEYS) do
                if type(d.cfg[k]) == type(CFG[k]) then CFG[k] = d.cfg[k] end
            end
            for _, w in ipairs(d.bans or {}) do
                local wf = foldYo(lowerRu(w))
                banned[wf] = true
                banCounts[wf] = math.max(banCounts[wf] or 0, BAN_LIM)
            end
            saveBans()
            saveCfg()
            applyEnds()
            syncAllUI()
            refreshBans()
            if hintPrefix ~= "" then makeHints(hintPrefix) end
            toast("конфиг (" .. n .. ") загружен")
        end)

        toastL = mk("TextLabel", {
            Size = UDim2.new(1, 0, 0, 18),
            BackgroundTransparency = 1,
            TextColor3 = Color3.fromRGB(120, 230, 150),
            Font = Enum.Font.GothamBold,
            TextSize = 12,
            Text = "",
            LayoutOrder = nextOrder(),
        }, pCfg)

        button(pCfg, function() return "Мои конфиги" end, function()
            listF.Visible = not listF.Visible
            bansF.Visible = false
            if listF.Visible then refreshNames() end
        end)

        listF = mk("ScrollingFrame", {
            Size = UDim2.new(1, 0, 0, 90),
            BackgroundTransparency = 1,
            Visible = false,
            ScrollBarThickness = 4,
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            CanvasSize = UDim2.new(),
            LayoutOrder = nextOrder(),
        }, pCfg)
        mk("UIListLayout", { Padding = UDim.new(0, 2) }, listF)

        bansBtn = button(pCfg,
            function() return "Забаненные слова (" .. #banList() .. ")" end,
            function()
                bansF.Visible = not bansF.Visible
                listF.Visible = false
                if bansF.Visible then refreshBans() end
            end)

        bansF = mk("ScrollingFrame", {
            Size = UDim2.new(1, 0, 0, 120),
            BackgroundTransparency = 1,
            Visible = false,
            ScrollBarThickness = 4,
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            CanvasSize = UDim2.new(),
            LayoutOrder = nextOrder(),
        }, pCfg)
        mk("UIListLayout", { Padding = UDim.new(0, 2) }, bansF)
end
    -- Панель подсказок
    do
        local bar = mk("Frame", {
            AnchorPoint = Vector2.new(0.5, 0),
            Position = UDim2.new(0.5, 0, 0, 4),
            Size = UDim2.fromOffset(0, 30),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = BG,
            BackgroundTransparency = 0.1,
            Visible = false,
        }, gui)
        round(bar, 8)
        mk("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 4),
        }, bar)
        mk("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 6) }, bar)

        local handle = mk("TextLabel", {
            Name = "handle",
            Size = UDim2.fromOffset(24, 24),
            BackgroundColor3 = BTN,
            Active = true,
            Text = "✥",
            TextColor3 = TXT,
            TextSize = 14,
            Font = Enum.Font.GothamBold,
            LayoutOrder = -1,
        }, bar)
        round(handle)

        local dragInput, sp, si
        handle.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
                dragInput = i; sp = bar.Position; si = i.Position
            end
        end)
        bind(UIS.InputChanged, function(i)
            if not dragInput then return end
            local isT = dragInput.UserInputType == Enum.UserInputType.Touch and i == dragInput
            local isM = dragInput.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseMovement
            if isT or isM then
                local d = i.Position - si
                bar.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
            end
        end)
        bind(UIS.InputEnded, function(i)
            if dragInput == i then dragInput = nil end
        end)

        local function chip(text, lo, fn, color)
            local b = mk("TextButton", {
                Name = "chip",
                Size = UDim2.fromOffset(0, 24),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = color or BLUE,
                TextColor3 = TXT,
                Font = Enum.Font.GothamBold,
                TextSize = 13,
                Text = text,
                LayoutOrder = lo,
                AutoButtonColor = fn ~= nil,
            }, bar)
            mk("UIPadding", { PaddingLeft = UDim.new(0, 7), PaddingRight = UDim.new(0, 7) }, b)
            round(b)
            if fn then b.MouseButton1Click:Connect(fn) end
        end

        onHints = function()
            for _, c in ipairs(bar:GetChildren()) do
                if c.Name == "chip" then c:Destroy() end
            end
            if not CFG.hint or #hints == 0 then
                bar.Visible = false
                return
            end
            bar.Visible = true
            mk("TextLabel", {
                Name = "chip",
                Size = UDim2.fromOffset(0, 24),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                TextColor3 = Color3.fromRGB(170, 200, 255),
                Font = Enum.Font.GothamBold,
                TextSize = 14,
                LayoutOrder = 0,
                Text = (hintOpp and "Соперник " or "") .. upperRu(hintPrefix) .. ":",
            }, bar)
            for i, w in ipairs(hints) do
                chip(w, i, (not hintOpp) and function() pickHintWord(w) end or nil, hintOpp and BTN or BLUE)
            end
            chip("↻", 99, rerollHints, BTN)
        end
    end

    showPage("main")
    syncAllUI()
end
---------------------------------------------------------------- загрузка словарей
task.spawn(function()
    if type(env.SLOVO_RAW) == "string" and env.SLOVO_RAW ~= "" then
        ingestSource(env.SLOVO_RAW)
    end

    env.__SLOVO_URL_CACHE = env.__SLOVO_URL_CACHE or {}
    for i, url in ipairs(DICT_URLS) do
        if not alive then return end
        if type(url) == "string" and url ~= "" then
            local src = env.__SLOVO_URL_CACHE[url]
            if not src then
                setStatus(string.format("Качаю словарь %d/%d...", i, #DICT_URLS))
                local ok, res = pcall(function() return game:HttpGet(url) end)
                if ok and type(res) == "string" and #res > 0 then
                    src = res
                    env.__SLOVO_URL_CACHE[url] = src
                else
                    warn("[Slovo] Ошибка загрузки словаря:", url, res)
                end
            end
            if src then
                ingestSource(src)
            end
        end
    end

    dictReady = true
    if WORDS_COUNT > 0 then
        setStatus("слов в словаре: " .. WORDS_COUNT)
        if hintPrefix ~= "" then makeHints(hintPrefix) end
    else
        setStatus("Словарь пуст! Добавь ссылки в DICT_URLS")
    end
end)

---------------------------------------------------------------- основной цикл
local function step()
    local S = scan()
    for _, w in ipairs(S.words) do
        local wf = foldYo(w)
        if not used[wf] then
            used[wf] = true
            lastOpp = os.clock()
        end
    end
    mineS = track(LP.UserId, typedFrom(charTiles(LP)))
    pgS = track(-1, typedFrom(S.tiles))
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP then
            track(p.UserId, typedFrom(charTiles(p)))
        end
    end
    if not S.kb then handled = false end
    refreshHints(S)
    if busy then return end
    if S.phase == "pick" and CFG.autoPick and os.clock() - lastPick > 4 then
        runAsync(pickLetter)
    elseif S.phase == "type" and S.kb and CFG.solver and not handled then
        handled = true
        runAsync(answer)
    end
end

task.spawn(function()
    while alive do
        task.wait(0.25)
        local ok, e = pcall(step)
        if not ok then
            setStatus("ошибка: " .. tostring(e):sub(1, 70))
        end
    end
end)
