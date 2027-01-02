-- Que Me: battleground timers. Countdowns on bases being taken, who is carrying a
-- flag, a win prediction from the score, and how long you have to enter a queue
-- that popped. Nothing here reads chat text for words, so it works in every
-- language: bases are followed on the map, and names are matched against the
-- scoreboard.
local _, ns = ...
local QM = ns.QM

local BT = {}
QM.BT = BT

-- Seconds a contested base takes to flip. Darkspear Islands starts at a guess and
-- learns the real time from the first base it sees taken.
BT.CAPTURE = { AB = 60, AV = 240, DI = 60 }
-- Resources per second by bases held, where known (Arathi Basin: 10 every 12, 9, 6
-- and 3 seconds, then 30 a second with all five). Other battlegrounds learn theirs.
BT.RATES = { AB = { [0] = 0, 10 / 12, 10 / 9, 10 / 6, 10 / 3, 30 } }
BT.NODES = { AB = 5, DI = 4 }
BT.FLAG_DROP_RETURN = 10        -- a dropped flag goes home on its own after this long

BT.nodes = {}                   -- poi id -> node
BT.sides = {}                   -- "A" / "H" -> score tracking
BT.flags = {}                   -- WSG: flag owner side -> { state, by, t }
BT.carriers = {}                -- name key -> { side, t }
BT.recent = {}                  -- recent battleground system messages
BT.popMax = {}                  -- queue index -> longest time-to-enter seen

local function now() return GetTime and GetTime() or time() end
BT.now = now

local function other(side) return side == "A" and "H" or (side == "H" and "A" or nil) end
BT.Other = other

local function learn()
    local db = QM.db
    if not db then return { rates = {}, cap = {}, tex = {} } end
    db.bgLearn = db.bgLearn or {}
    local L = db.bgLearn
    L.rates, L.cap, L.tex = L.rates or {}, L.cap or {}, L.tex or {}
    return L
end
BT.Learned = learn

------------------------------------------------------------------------
-- Score
------------------------------------------------------------------------

-- Read "Bases: 3  Resources: 1200/2000" (in any language) into numbers. The
-- "a/b" pair is the score; any other number is the bases held.
function BT.ParseScore(text)
    text = QM.Plain(text)
    if type(text) ~= "string" then return nil end
    local t = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
    t = t:gsub("(%d)[,%.' \194\160](%d%d%d)%f[%D]", "%1%2")    -- thousands separators
    local s, m = t:match("(%d+)%s*/%s*(%d+)")
    if not s then return nil end
    local rest = t:gsub("%d+%s*/%s*%d+", "", 1)
    return { score = tonumber(s), max = tonumber(m), bases = tonumber(rest:match("(%d+)")) }
end

local function hasWord(text, word)
    return type(text) == "string" and type(word) == "string" and word ~= "" and text:find(word, 1, true) ~= nil
end

-- The two team scores from the score display at the top of the screen.
function BT:ReadScores()
    local W = C_UIWidgetManager
    if not (W and W.GetAllWidgetsBySetID and W.GetTopCenterWidgetSetID) then return nil end
    local ok, setID = pcall(W.GetTopCenterWidgetSetID)
    local list = ok and setID and W.GetAllWidgetsBySetID(setID)
    if not list then return nil end
    local found = {}
    for i, w in ipairs(list) do
        local info = W.GetIconAndTextWidgetVisualizationInfo and W.GetIconAndTextWidgetVisualizationInfo(w.widgetID)
        if info and QM.Plain(info.shownState) ~= 0 then
            local p = BT.ParseScore(info.text)
            if p then
                p.order = info.orderIndex or info.layoutIndex or i
                p.tip = (QM.Plain(info.tooltip) or "") .. " " .. QM.Plain(info.text)
                found[#found + 1] = p
            end
        end
        local bar = W.GetDoubleStatusBarWidgetVisualizationInfo and W.GetDoubleStatusBarWidgetVisualizationInfo(w.widgetID)
        local lv, lm, rv, rm = QM.Plain(bar and bar.leftBarValue), QM.Plain(bar and bar.leftBarMax),
            QM.Plain(bar and bar.rightBarValue), QM.Plain(bar and bar.rightBarMax)
        if bar and bar.shownState ~= 0 and type(lm) == "number" and lm > 0 then
            return { A = { score = tonumber(lv) or 0, max = lm },
                     H = { score = tonumber(rv) or 0, max = tonumber(rm) or lm } }
        end
    end
    return BT.AssignSides(found)
end

-- Which score is whose: by the faction name in the text or tooltip, else the left
-- one (first) is the Alliance.
function BT.AssignSides(found)
    if #found < 2 then return nil end
    table.sort(found, function(a, b) return a.order < b.order end)
    local out = {}
    for _, p in ipairs(found) do
        if hasWord(p.tip, FACTION_HORDE) and not out.H then out.H = p
        elseif hasWord(p.tip, FACTION_ALLIANCE) and not out.A then out.A = p end
    end
    for _, p in ipairs(found) do
        if out.A ~= p and out.H ~= p then
            if not out.A then out.A = p elseif not out.H then out.H = p end
        end
    end
    if not (out.A and out.H) then return nil end
    return out
end

-- Track how fast each side scores. A rate is measured between two score ticks
-- with the same bases held, and remembered per battleground and base count.
function BT:Observe(side, p, t, bg)
    local s = self.sides[side]
    if not s then s = {}; self.sides[side] = s end
    if s.score and p.score < s.score then wipe(s) end           -- a new game
    if s.score and p.score > s.score then
        if s.t and s.basesAtT == p.bases and s.bases == p.bases then
            local dt, d = t - s.t, p.score - s.score
            if dt > 0.5 and dt < 60 then
                local r = d / dt
                s.rate = s.rate and (s.rate * 0.5 + r * 0.5) or r
                if bg and p.bases then
                    local L = learn()
                    L.rates[bg] = L.rates[bg] or {}
                    local old = L.rates[bg][p.bases]
                    L.rates[bg][p.bases] = old and (old * 0.7 + r * 0.3) or r
                end
            end
        end
        s.t, s.basesAtT = t, p.bases
    end
    if p.bases ~= s.bases then s.rate = nil end
    s.score, s.bases, s.max = p.score, p.bases, p.max
end

-- Points per second for a side holding this many bases.
function BT:RateFor(bg, bases, measured)
    if measured then return measured end
    if bases == 0 then return 0 end
    if not bases then return nil end
    local known = BT.RATES[bg]
    if known and known[bases] then return known[bases] end
    local L = learn().rates[bg]
    return L and L[bases]
end

-- Who reaches max first, when, and the final score.
function BT.Predict(a, ra, h, rh, max)
    if not (a and h and max and ra and rh) then return nil end
    local function eta(s, r)
        if s >= max then return 0 end
        if r <= 0 then return math.huge end
        return (max - s) / r
    end
    local ta, th = eta(a, ra), eta(h, rh)
    if ta == math.huge and th == math.huge then return nil end
    local t = math.min(ta, th)
    local winner = ta <= th and "A" or "H"
    return { winner = winner, t = t,
        a = winner == "A" and max or math.min(max, math.floor(a + ra * t)),
        h = winner == "H" and max or math.min(max, math.floor(h + rh * t)) }
end

-- The fewest bases my side must hold (the rest going to them) to win from here.
function BT:BasesToWin(bg, mine, theirs, max)
    local total = BT.NODES[bg]
    if not total then return nil end
    for k = 0, total do
        local rm, rt = self:RateFor(bg, k), self:RateFor(bg, total - k)
        if rm and rt then
            local p = BT.Predict(mine, rm, theirs, rt, max)
            if p and p.winner == "A" then return k end
        end
    end
    return nil
end

function BT:UpdateScores(t)
    local sc = self:ReadScores()
    self.score = sc
    if not sc then return end
    local bg = self.bg
    -- A Warsong Gulch capture shows up as a score change: both flags go home.
    if bg == "WSG" and self.lastFlagScore and (sc.A.score ~= self.lastFlagScore.A or sc.H.score ~= self.lastFlagScore.H) then
        self:ResetFlags()
    end
    self.lastFlagScore = { A = sc.A.score, H = sc.H.score }
    if (sc.A.max or 0) < 100 then self.prediction = nil; return end   -- flags, not resources
    self:Observe("A", sc.A, t, bg)
    self:Observe("H", sc.H, t, bg)
    local ra = self:RateFor(bg, sc.A.bases, self.sides.A.rate)
    local rh = self:RateFor(bg, sc.H.bases, self.sides.H.rate)
    self.prediction = BT.Predict(sc.A.score, ra, sc.H.score, rh, sc.A.max)
    if self.prediction then
        local me = self:MySide()
        local mine, theirs = sc[me], sc[other(me)]
        self.prediction.need = mine and theirs and self:BasesToWin(bg, mine.score, theirs.score, sc.A.max)
    end
end

------------------------------------------------------------------------
-- Bases
--
-- Each base is a map marker whose picture changes when it is assaulted, taken
-- or defended. A change starts a countdown unless it ends one: back to the
-- picture it had before (defended), or the same side again or the capture time
-- up (taken). Pictures seen at the end of a capture are remembered, so a later
-- change straight to one of them (an Alterac mine, say) starts no countdown.
------------------------------------------------------------------------
function BT:CaptureTime(bg)
    local L = learn().cap
    return L[bg] or BT.CAPTURE[bg] or 60
end

local function texInfo(bg, tex)
    local L = learn().tex
    return L[bg] and L[bg][tex]
end

local function learnTex(bg, tex, kind, side)
    if not (bg and tex) then return end
    local L = learn().tex
    L[bg] = L[bg] or {}
    local cur = L[bg][tex]
    if cur and cur.kind == "held" and kind == "contested" then return end
    L[bg][tex] = { kind = kind, side = side or (cur and cur.side) }
end

-- A base's picture changed. side is who did it, when known. Returns what happened.
function BT:NodeChange(id, name, tex, t, side, secondsLeft)
    local bg = self.bg
    local n = self.nodes[id]
    if not n then
        n = { name = name, tex = tex }
        self.nodes[id] = n
        local info = texInfo(bg, tex)
        if secondsLeft and secondsLeft > 0 then
            n.start, n.dur, n.side = t - (self:CaptureTime(bg) - secondsLeft), self:CaptureTime(bg), info and info.side
        end
        return "seen"
    end
    n.name = name or n.name
    if secondsLeft and secondsLeft > 0 and n.start then
        n.start = t - (n.dur - secondsLeft)    -- the game knows better than our clock
    end
    if n.tex == tex then return nil end
    local old = n.tex
    n.tex = tex
    local info = texInfo(bg, tex)
    side = side or (info and info.side)
    if n.start then
        local elapsed = t - n.start
        if tex == n.before then
            n.start = nil
            return "defended"
        end
        if (side and side == n.side) or math.abs(elapsed - n.dur) <= 3 then
            local by = n.side or side
            n.start = nil
            learnTex(bg, tex, "held", by)
            if side and side == n.side and elapsed > 10 and elapsed < 400 and not BT.CAPTURE_FIXED[bg] then
                learn().cap[bg] = math.floor(elapsed + 0.5)
            end
            return "captured", by
        end
        if info and info.kind == "held" then
            n.start = nil
            return "taken", side
        end
        n.start, n.side = t, side or other(n.side)
        learnTex(bg, tex, "contested", n.side)
        return "assaulted", n.side
    end
    if info and info.kind == "held" then return "taken", side end
    n.start, n.dur, n.side, n.before = t, self:CaptureTime(bg), side, old
    learnTex(bg, tex, "contested", side)
    return "assaulted", side
end
BT.CAPTURE_FIXED = { AB = true, AV = true }

-- Who caused the newest base change: a system message naming the base, else any
-- message from one side a moment ago.
function BT:SideFor(name, t)
    local best
    for i = #self.recent, 1, -1 do
        local m = self.recent[i]
        if t - m.t > 3 then break end
        if m.side and name and name ~= "" and m.msg:lower():find(name:lower(), 1, true) then return m.side end
        if not best and m.side and t - m.t <= 1 then best = m.side end
    end
    return best
end

-- The map a battleground's bases are drawn on, for when the game doesn't say
-- which map the player is on.
BT.UIMAP = { WSG = 1460, AB = 1461, AV = 1459 }

-- What a base marker looks like right now: its icon number, or the name of its
-- picture when the game draws it from an atlas (Arathi Basin on WoW Forever).
function BT.Picture(info)
    if type(info) ~= "table" then return nil end
    local idx = QM.Plain(info.textureIndex)
    if type(idx) == "number" and idx > 0 then return idx end
    local atlas = QM.Plain(info.atlasName)
    if type(atlas) == "string" and atlas ~= "" then
        local kit = QM.Plain(info.uiTextureKit)
        return type(kit) == "string" and kit ~= "" and (kit .. "-" .. atlas) or atlas
    end
    return nil
end

-- Alterac Valley marker icons that mean "being taken", and by whom. Its takeovers
-- are often announced by yells, not battleground messages, so the icon is the
-- surest way to tell.
BT.CONTESTED = { [4] = "A", [14] = "H", [9] = "A", [12] = "H" }    -- graveyards, then towers
local POI_ICONS = "Interface\\Minimap\\POIIcons"

-- Draw a map marker's own picture (tower, graveyard, farm...) on a texture.
-- Returns false when the game can't show it.
local function drawMarker(tex, pic)
    if type(pic) == "number" then
        local get = (C_Minimap and C_Minimap.GetPOITextureCoords) or GetPOITextureCoords
        if not get then return false end
        local ok, l, r, t, b = pcall(get, pic)
        if not (ok and l and r and t and b) then return false end
        tex:SetTexture(POI_ICONS)
        tex:SetTexCoord(l, r, t, b)
        return true
    elseif type(pic) == "string" and tex.SetAtlas and C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, pic)
        if not (ok and info) then return false end
        tex:SetTexCoord(0, 1, 0, 1)
        return (pcall(tex.SetAtlas, tex, pic))
    end
    return false
end

-- The tower or graveyard marker for a base whose own picture can't be drawn,
-- going by its name.
function BT.MarkerFor(name, pic, side)
    local s = ((type(name) == "string" and name or "") .. " " .. (type(pic) == "string" and pic or "")):lower()
    if s:find("graveyard", 1, true) then return side == "A" and 4 or 14 end
    if s:find("tower", 1, true) or s:find("bunker", 1, true) then return side == "A" and 9 or 12 end
    return nil
end

-- A bar row's icon: a fixed one, else the base's map marker, else the side's banner.
function BT.SetRowIcon(tex, it)
    if not it.icon and it.pic and (drawMarker(tex, it.pic) or drawMarker(tex, BT.MarkerFor(it.text, it.pic, it.side))) then
        return
    end
    tex:SetTexture(it.icon or (it.side == "A" and "Interface\\Icons\\INV_BannerPVP_02"
        or it.side == "H" and "Interface\\Icons\\INV_BannerPVP_01" or "Interface\\Icons\\Ability_DualWield"))
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

-- The base markers on the battleground map: the map I'm on, else the one the
-- battleground is known to use.
function BT:NodeMap()
    local P = C_AreaPoiInfo
    if not (P and P.GetAreaPOIForMap) then return nil end
    local tried = {}
    local maps = { C_Map and C_Map.GetBestMapForUnit and QM.Plain(C_Map.GetBestMapForUnit("player")), BT.UIMAP[self.bg or ""] }
    for i = 1, 2 do
        local map = maps[i]
        if type(map) == "number" and not tried[map] then
            tried[map] = true
            local ok, ids = pcall(P.GetAreaPOIForMap, map)
            if ok and type(ids) == "table" and #ids > 0 then return map, ids end
        end
    end
    return maps[1] or maps[2], nil
end

-- Which base a marker is. Arathi Basin on WoW Forever swaps a base's marker for a
-- different one (a new id) each time it is assaulted or taken, so a base is known
-- by its name, else by where it sits on the map, and only then by the marker id.
function BT.NodeKey(id, name, info)
    if type(name) == "string" and name ~= "" then return "n:" .. name end
    local pos = type(info) == "table" and QM.Plain(info.position)
    local x, y = type(pos) == "table" and QM.Plain(pos.x), type(pos) == "table" and QM.Plain(pos.y)
    if type(x) == "number" and type(y) == "number" then
        return string.format("p:%.2f:%.2f", x, y)
    end
    return id
end

function BT:ScanNodes(t)
    if not (C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIInfo) then return end
    local map, ids = self:NodeMap()
    if not ids then return end
    local changed
    for _, id in ipairs(ids) do
        id = QM.Plain(id)
        local info = id and C_AreaPoiInfo.GetAreaPOIInfo(map, id)
        local pic = BT.Picture(info)
        if pic then
            local left = C_AreaPoiInfo.GetAreaPOISecondsLeft and QM.Plain(C_AreaPoiInfo.GetAreaPOISecondsLeft(id))
            local name = QM.Plain(info.name)
            local what = self:NodeChange(BT.NodeKey(id, name, info), name, pic, t,
                (self.bg == "AV" and BT.CONTESTED[pic]) or self:SideFor(name, t),
                type(left) == "number" and left or nil)
            if what then changed = true end
        end
    end
    return changed
end

-- /qm bgdebug: what Que Me can see of the bases, for a bug report.
function BT:DebugNodes()
    QM:Print(string.format("Battleground: %s. Timers %s.", tostring(self.bg), QM.db and QM.db.bgTimers and "on" or "off"))
    local best = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local map, ids = self:NodeMap()
    QM:Print(string.format("Map %s (best %s), %d markers.", tostring(QM.Plain(map)), tostring(QM.Plain(best)), ids and #ids or 0))
    for _, id in ipairs(ids or {}) do
        local info = C_AreaPoiInfo.GetAreaPOIInfo(map, QM.Plain(id) or 0)
        if type(info) == "table" then
            local function show(v)
                if issecretvalue and issecretvalue(v) then return "hidden" end
                return tostring(v)
            end
            QM:Print(string.format("  %s: %s icon=%s atlas=%s kit=%s", show(id), show(info.name), show(info.textureIndex),
                show(info.atlasName), show(info.uiTextureKit)))
        end
    end
    local n = 0
    for _, node in pairs(self.nodes) do
        n = n + 1
        if node.start then QM:Print(string.format("  counting: %s %s", tostring(node.name), tostring(node.side))) end
    end
    QM:Print(n .. " bases followed.")
end

-- Bases counting down, soonest first.
function BT:ActiveTimers(t)
    local out = {}
    for id, n in pairs(self.nodes) do
        if n.start then
            local left = n.dur - (t - n.start)
            if left < -10 then
                n.start = nil              -- missed the flip; let it go
            else
                out[#out + 1] = { id = id, name = n.name or "?", pic = n.tex, side = n.side, left = math.max(0, left), dur = n.dur }
            end
        end
    end
    table.sort(out, function(a, b) return a.left < b.left end)
    return out
end

------------------------------------------------------------------------
-- Flags
--
-- A battleground message that names a player means they picked a flag up,
-- dropped it, captured it or returned one. Warsong Gulch keeps a little state
-- per flag to tell those apart; Darkspear Islands' single flag just toggles.
------------------------------------------------------------------------
function BT:ResetFlags()
    wipe(self.carriers)
    self.flags.A = { state = "base" }
    self.flags.H = { state = "base" }
end

-- p: roster entry { key, name, side, class }. side of the flag = owner.
function BT:FlagEvent(p, t)
    if self.bg == "DI" then
        if self.carriers[p.key] then self.carriers[p.key] = nil
        else wipe(self.carriers); self.carriers[p.key] = { side = p.side, t = t } end
        return
    end
    if self.bg ~= "WSG" then return end
    local theirFlag, ownFlag = other(p.side), p.side
    self.flags[theirFlag] = self.flags[theirFlag] or { state = "base" }
    self.flags[ownFlag] = self.flags[ownFlag] or { state = "base" }
    if self.carriers[p.key] then
        -- They had it: dropped (a capture also resets both flags from the score).
        self.carriers[p.key] = nil
        self.flags[theirFlag] = { state = "dropped", t = t }
    elseif self.flags[ownFlag].state == "dropped" and t - (self.flags[ownFlag].t or 0) <= BT.FLAG_DROP_RETURN then
        self.flags[ownFlag] = { state = "base" }   -- returned their own flag
    else
        for k, c in pairs(self.carriers) do if c.side == p.side then self.carriers[k] = nil end end
        self.carriers[p.key] = { side = p.side, t = t }
        self.flags[theirFlag] = { state = "carried", by = p.key, t = t }
    end
end

function BT:OnSystemMessage(msg, side, t)
    msg = QM.Plain(msg)
    if type(msg) ~= "string" then return end
    self.recent[#self.recent + 1] = { msg = msg or "", side = side, t = t }
    while #self.recent > 20 do table.remove(self.recent, 1) end
    if (self.bg ~= "WSG" and self.bg ~= "DI") or not QM.BGPlayerIn then return end
    local p = QM:BGPlayerIn(msg)
    if p then self:FlagEvent(p, t) end
end

------------------------------------------------------------------------
-- State
------------------------------------------------------------------------
function BT:MySide()
    local f = GetBattlefieldArenaFaction and GetBattlefieldArenaFaction()
    if f == 0 then return "H" elseif f == 1 then return "A" end
    return UnitFactionGroup("player") == "Horde" and "H" or "A"
end

function BT:Reset(bg)
    self.bg = bg
    wipe(self.nodes); wipe(self.sides); wipe(self.recent)
    self.score, self.prediction, self.lastFlagScore = nil, nil, nil
    self:ResetFlags()
end

-- Queues that popped: name and seconds left to enter.
function BT:PoppedQueues()
    local out = {}
    if not GetBattlefieldStatus then return out end
    local maxId = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or (MAX_BATTLEFIELD_QUEUES or 3)
    for i = 1, maxId do
        local status, mapName = GetBattlefieldStatus(i)
        status, mapName = QM.Plain(status), QM.Plain(mapName)
        if status == "confirm" then
            local left = GetBattlefieldPortExpiration and tonumber(QM.Plain(GetBattlefieldPortExpiration(i)))
            if left and left > 1000 then left = left / 1000 end   -- some clients give milliseconds
            BT.popMax[i] = math.max(BT.popMax[i] or 0, left or 0)
            out[#out + 1] = { name = mapName or "Battleground", left = left or 0, dur = BT.popMax[i] }
        else
            BT.popMax[i] = nil
        end
    end
    return out
end

function BT:Tick()
    if not QM.db then return end
    local t = now()
    local bg = QM.CurrentBGKey and QM:CurrentBGKey()
    if bg ~= self.bg then self:Reset(bg); BT.refusedNoted = nil end
    if bg then
        -- A value the game hides must not stop the timers or the bar.
        if QM.db.bgTimers then
            local ok, err = pcall(self.ScanNodes, self, t)
            if not ok and QM.RecordError then QM.RecordError("base timers", err) end
        end
        if QM.db.bgPredict or bg == "WSG" then
            local ok, err = pcall(self.UpdateScores, self, t)
            if not ok and QM.RecordError then QM.RecordError("score", err) end
        end
        for side, f in pairs(self.flags) do
            if f.state == "dropped" and t - (f.t or 0) > BT.FLAG_DROP_RETURN then self.flags[side] = { state = "base" } end
        end
    end
    if QM.RefreshBGBar then QM:RefreshBGBar(t) end
    if QM.RefreshCarriers then QM:RefreshCarriers(t) end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "AREA_POIS_UPDATED", "UPDATE_UI_WIDGET",
    "CHAT_MSG_BG_SYSTEM_ALLIANCE", "CHAT_MSG_BG_SYSTEM_HORDE", "CHAT_MSG_BG_SYSTEM_NEUTRAL", "UPDATE_BATTLEFIELD_STATUS" }) do
    pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterEvent, ev, "ADDON_ACTION_BLOCKED")
ev:SetScript("OnEvent", QM.Safe("bg timers", function(_, event, msg, fn)
    if not QM.db then return end
    if event == "ADDON_ACTION_BLOCKED" then
        -- A timer callout the game refused: say so once, quietly.
        local c = BT.lastCallout
        if msg == "QueMe" and c and now() - c.t < 2 and type(fn) == "string" and fn:find("ChatMessage") then
            BT.lastCallout = nil
            BT.CalloutRefused()
        end
        return
    end
    if event == "CHAT_MSG_BG_SYSTEM_ALLIANCE" then BT:OnSystemMessage(msg, "A", now())
    elseif event == "CHAT_MSG_BG_SYSTEM_HORDE" then BT:OnSystemMessage(msg, "H", now())
    elseif event == "CHAT_MSG_BG_SYSTEM_NEUTRAL" then BT:OnSystemMessage(msg, nil, now()) end
    -- Let the map catch up with the message, then look.
    if C_Timer then QM.After(0.2, "bg timers", function() BT:Tick() end) end
end))
if C_Timer and C_Timer.NewTicker then
    QM.Ticker(1, "bg timers", function()
        local _, instanceType = GetInstanceInfo()
        if instanceType == "pvp" or BT.bg or (QM.db and QM.db.bgQueuePop and #BT:PoppedQueues() > 0) or BT.shown or BT.preview then
            BT:Tick()
        end
    end)
end

------------------------------------------------------------------------
-- The bar: prediction, base timers, flag carriers, queue pops
------------------------------------------------------------------------
local SIDE_COLOR = { A = { 0.25, 0.55, 1 }, H = { 0.95, 0.25, 0.25 } }
BT.SIDE_COLOR = SIDE_COLOR
local BAR_W, ROW_H = 230, 18

local function fmt(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end
BT.Format = fmt

local function sideName(side)
    if side == "A" then return FACTION_ALLIANCE or "Alliance" end
    if side == "H" then return FACTION_HORDE or "Horde" end
    return "?"
end
BT.SideName = sideName

local function savePos(frame, key)
    local point, _, rel, x, y = frame:GetPoint()
    QM.db.bgPos = QM.db.bgPos or {}
    QM.db.bgPos[key] = { point, rel, x, y }
end
BT.SavePos = savePos

function BT.PlaceFrame(frame, key, dp, dx, dy)
    frame:ClearAllPoints()
    local p = QM.db.bgPos and QM.db.bgPos[key]
    if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint(dp, UIParent, dp, dx, dy) end
end

-- Where a callout goes: your raid (or party) first, so it reaches the group you
-- queued with; battleground chat only when you have no group of your own.
function BT.CalloutChat()
    local home = LE_PARTY_CATEGORY_HOME
    if IsInRaid and IsInRaid(home) then return "RAID" end
    if IsInGroup and IsInGroup(home) then return "PARTY" end
    local inst = LE_PARTY_CATEGORY_INSTANCE
    if inst and IsInGroup and IsInGroup(inst) then
        if IsInRaid and IsInRaid(inst) then return "RAID" end
        return "INSTANCE_CHAT"
    end
    return nil
end

-- True while the game stops addons from sending chat (some battleground and
-- combat states on WoW Forever).
function BT.ChatLocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, v = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and QM.Yes(v) then return true end
    end
    local R = C_RestrictedActions
    local kind = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Chat
    if R and R.IsAddOnRestrictionActive and kind then
        local ok, v = pcall(R.IsAddOnRestrictionActive, kind)
        if ok and QM.Yes(v) then return true end
    end
    return false
end

-- The game refused a callout: say so once per battleground, in your own chat
-- only. No window, nothing typed into the chat box.
function BT.CalloutRefused()
    if BT.refusedNoted then return end
    BT.refusedNoted = true
    QM:Print("The game didn't let Que Me post that callout here. Que Me will keep trying on each click.")
end

-- Tell my team about a timer. Only ever from a click, which the game allows: the
-- post is always tried, even while the game reports chat restrictions, because
-- group chat from a click can still go through.
local function announce(text)
    text = "Que Me: " .. text
    local chat = BT.CalloutChat()
    if not chat then QM:Print(text); return "local" end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    BT.lastCallout = { text = text, t = now() }
    local ok = pcall(send, text, chat)
    if not ok and chat == "RAID" then chat = "INSTANCE_CHAT"; ok = pcall(send, text, chat) end
    if not ok then BT.lastCallout = nil; BT.CalloutRefused(); return "refused" end
    return chat
end
BT.Announce = announce

-- What a timer row says when clicked.
function BT.TimerText(name, side, left)
    if side then
        return string.format("%s will be captured by %s in %s", name, sideName(side), fmt(left))
    end
    return string.format("%s will be captured in %s", name, fmt(left))
end

local function makeRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r:SetSize(BAR_W - 12, ROW_H)
    r:SetPoint("TOPLEFT", 6, -6 - (i - 1) * (ROW_H + 2))
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(0, 0, 0, 0.45)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetAllPoints()
    r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    r.bar:SetMinMaxValues(0, 1)
    r.icon = r:CreateTexture(nil, "OVERLAY")
    r.icon:SetSize(ROW_H - 2, ROW_H - 2)
    r.icon:SetPoint("LEFT", 2, 0)
    r.text = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.text:SetPoint("RIGHT", -40, 0)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    r.time = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.time:SetPoint("RIGHT", -4, 0)
    r:RegisterForClicks("LeftButtonUp")
    r:SetScript("OnDragStart", function() if not QM.db.bgLocked then parent:StartMoving() end end)
    r:SetScript("OnDragStop", function() parent:StopMovingOrSizing(); savePos(parent, "bar") end)
    r:SetScript("OnClick", function(self)
        local text = type(self.say) == "function" and self.say() or self.say
        if not text then return end
        if self.sample then QM:Print("Sample, only you see it: Que Me: " .. text) else announce(text) end
    end)
    r:SetScript("OnEnter", function(self)
        if not self.say then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.text:GetText() or "")
        GameTooltip:AddLine("Shift-click (or click) to tell your raid.", 1, 1, 1)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

function QM:BuildBGBar()
    if self.bgBar then return self.bgBar end
    local f = CreateFrame("Frame", "QueMeBGBar", UIParent, QM.BACKDROP_TEMPLATE)
    QM:StyleCard(f, 0.75)
    f:SetSize(BAR_W, 40)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not QM.db.bgLocked then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self, "bar") end)
    BT.PlaceFrame(f, "bar", "TOP", 0, -120)
    f.head = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.head:SetPoint("TOPLEFT", 8, -6)
    f.head:SetPoint("TOPRIGHT", -8, -6)
    f.head:SetJustifyH("LEFT")
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.sub:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", 0, -2)
    f.sub:SetPoint("RIGHT", -8, 0)
    f.sub:SetJustifyH("LEFT")
    f.rows = {}
    f:Hide()
    self.bgBar = f
    return f
end

-- Sample content for placing the bar outside a battleground.
local function previewItems(t)
    local items = {
        { text = "Stables", side = "H", left = 41 - (t % 60), dur = 60, icon = "Interface\\Icons\\Ability_Mount_RidingHorse",
          sample = true, say = BT.TimerText("Stables", "H", math.max(0, 41 - (t % 60))) },
        { text = "Lumber Mill", side = "A", left = 57 - (t % 60), dur = 60, icon = "Interface\\Icons\\INV_TradeskillItem_03" },
        { text = "Stonehearth Bunker", side = "H", left = 240 - (t % 240), dur = 240, pic = 12 },
        { text = "Frostwolf Graveyard", side = "A", left = 200 - (t % 200), dur = 200, pic = 4 },
    }
    for _, it in ipairs(items) do if it.left then it.left = math.max(0, it.left) end end
    return items, "|cff4d8cffAlliance wins in 4:12|r", "Final 2000 – 1630 · hold 3 to win"
end

function QM:RefreshBGBar(t)
    t = t or now()
    local db = self.db
    local inBG = BT.bg ~= nil
    local items, head, sub = {}, nil, nil
    if BT.preview then
        items, head, sub = previewItems(t)
    else
        if inBG and db.bgTimers then
            for _, tm in ipairs(BT:ActiveTimers(t)) do
                local id = tm.id
                items[#items + 1] = { text = tm.name, pic = tm.pic, side = tm.side, left = tm.left, dur = tm.dur,
                    say = function()
                        -- The time at the moment of the click, not of the last refresh.
                        local n = BT.nodes[id]
                        local left = n and n.start and math.max(0, n.dur - (now() - n.start)) or tm.left
                        return BT.TimerText(tm.name, n and n.side or tm.side, left)
                    end }
            end
        end
        if db.bgQueuePop then
            for _, q in ipairs(BT:PoppedQueues()) do
                items[#items + 1] = { text = "Enter " .. q.name, left = q.left, dur = q.dur, side = "Q",
                    icon = "Interface\\Icons\\INV_BannerPVP_02" }
            end
        end
        local pr = inBG and db.bgPredict and BT.prediction
        if pr and pr.t < math.huge then
            local c = SIDE_COLOR[pr.winner]
            head = string.format("|cff%02x%02x%02x%s wins in %s|r", c[1] * 255, c[2] * 255, c[3] * 255,
                sideName(pr.winner), fmt(pr.t))
            sub = string.format("Final %d – %d", pr.a, pr.h)
            local me = BT:MySide()
            if pr.need then
                sub = sub .. (pr.winner == me and " · keep " or " · hold ") .. pr.need .. " to win"
            end
        elseif inBG and db.bgPredict and BT.score and (BT.score.A.max or 0) >= 100 then
            head = "|cffaaaaaaWorking out the score rate…|r"
        end
    end
    if #items == 0 and not head then
        if self.bgBar then self.bgBar:Hide() end
        BT.shown = nil
        return
    end
    local f = self:BuildBGBar()
    f.head:SetText(head or "")
    f.sub:SetText(sub or "")
    local top = head and (sub and 34 or 20) or 0
    for i, it in ipairs(items) do
        local r = f.rows[i] or makeRow(f, i)
        f.rows[i] = r
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 6, -6 - top - (i - 1) * (ROW_H + 2))
        local c = it.side == "Q" and { 1, 0.82, 0 } or SIDE_COLOR[it.side] or { 0.6, 0.6, 0.6 }
        r.bar:SetStatusBarColor(c[1], c[2], c[3], 0.7)
        BT.SetRowIcon(r.icon, it)
        r.text:SetText(it.text)
        if it.left then
            r.bar:SetValue(it.dur and it.dur > 0 and (1 - it.left / it.dur) or 1)
            r.time:SetText(fmt(it.left))
        else
            r.bar:SetValue(1)
            r.time:SetText(it.elapsed and fmt(it.elapsed) or "")
        end
        r.say, r.sample = it.say, it.sample
        -- A drag swallows the click, so rows only drag while placing the bar.
        local drag = BT.preview and not db.bgLocked
        if r.dragOn ~= drag then
            r.dragOn = drag
            if drag then r:RegisterForDrag("LeftButton") else r:RegisterForDrag() end
        end
        r:Show()
    end
    for i = #items + 1, #f.rows do f.rows[i]:Hide() end
    f:SetHeight(12 + top + #items * (ROW_H + 2))
    f:EnableMouse(not db.bgLocked or false)
    f:Show()
    BT.shown = true
end

-- Show sample bars (and enemy frames) so they can be moved into place.
function QM:ToggleBGPreview(on)
    if on == nil then on = not BT.preview end
    BT.preview = on or nil
    if self.SetEnemyPreview then self:SetEnemyPreview(on) end
    BT:Tick()
    if not on and self.bgBar and not BT.shown then self.bgBar:Hide() end
end

function QM:ResetBGPositions()
    self.db.bgPos = {}
    if self.bgBar then BT.PlaceFrame(self.bgBar, "bar", "TOP", 0, -120) end
    if self.enemyFrame then BT.PlaceFrame(self.enemyFrame, "enemies", "RIGHT", -220, 60) end
    if self.carrierFrame and not (InCombatLockdown and InCombatLockdown()) then
        BT.PlaceFrame(self.carrierFrame, "carriers", "TOP", 0, -74)
    end
end

------------------------------------------------------------------------
-- Flag carriers: click to target
--
-- One row per flag being carried. Targeting needs the game's secure buttons, and
-- those can't be changed in combat, so who a row targets is set out of combat
-- (straight away when possible, else as soon as combat ends). The row's name and
-- time update any time.
------------------------------------------------------------------------
local CARRIER_SIDES = { "A", "H" }      -- row 1: an Alliance player has a flag; row 2: a Horde player
local carrierPending

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

-- The macro that targets a carrier: full name, then the short one.
function BT.TargetMacro(p)
    if not p or not p.name then return "" end
    local m = "/targetexact " .. p.name
    if p.short and p.short ~= p.name then m = m .. "\n/targetexact " .. p.short end
    return m
end

function QM:BuildCarrierFrame()
    if self.carrierFrame then return self.carrierFrame end
    if inCombat() then return nil end
    local f = CreateFrame("Frame", "QueMeCarriers", UIParent)
    f:SetSize(BAR_W, 2 * (ROW_H + 2) + 2)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    BT.PlaceFrame(f, "carriers", "TOP", 0, -74)
    f.rows = {}
    for i, side in ipairs(CARRIER_SIDES) do
        local r = CreateFrame("Button", "QueMeCarrier" .. i, f, "SecureActionButtonTemplate")
        r:SetSize(BAR_W - 12, ROW_H)
        r:SetPoint("TOPLEFT", 6, -1 - (i - 1) * (ROW_H + 2))
        r:RegisterForClicks("AnyUp", "AnyDown")
        r:SetAttribute("type1", "macro")
        r:SetAttribute("macrotext1", "")
        r:SetAttribute("shift-type1", "none")        -- shift-click calls them out instead
        r:RegisterForDrag("LeftButton")
        r:SetScript("OnDragStart", function()
            if not QM.db.bgLocked and not inCombat() then f:StartMoving() end
        end)
        r:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePos(f, "carriers") end)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        r.bg:SetColorTexture(0, 0, 0, 0.55)
        r.bar = CreateFrame("StatusBar", nil, r)
        r.bar:SetAllPoints()
        r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        r.bar:SetMinMaxValues(0, 1)
        r.bar:SetValue(1)
        local c = SIDE_COLOR[side]
        r.bar:SetStatusBarColor(c[1], c[2], c[3], 0.7)
        r.icon = r.bar:CreateTexture(nil, "OVERLAY")
        r.icon:SetSize(ROW_H - 2, ROW_H - 2)
        r.icon:SetPoint("LEFT", 2, 0)
        r.icon:SetTexture("Interface\\Icons\\INV_BannerPVP_0" .. (side == "A" and "1" or "2"))
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.text = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
        r.text:SetPoint("RIGHT", -40, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r.time = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.time:SetPoint("RIGHT", -4, 0)
        r:HookScript("OnClick", function(self, _, down)
            if down or not (IsShiftKeyDown and IsShiftKeyDown()) or not self.say then return end
            if self.sample then QM:Print("Sample, only you see it: Que Me: " .. self.say) else announce(self.say) end
        end)
        r:SetScript("OnEnter", function(self)
            if not self.who then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(self.text:GetText() or "")
            if self.stale then
                GameTooltip:AddLine("Click targets them once you're out of combat.", 1, 0.5, 0.25)
            else
                GameTooltip:AddLine("Click to target. Shift-click to tell your raid.", 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetAlpha(0)
        f.rows[i] = r
    end
    f:Hide()
    self.carrierFrame = f
    return f
end

-- Who carries a flag now, by row: { [1] = roster entry or {name}, [2] = ... }.
function BT:CarrierRows(t)
    local rows = {}
    if BT.preview then
        rows[2] = { p = { name = "Their carrier", short = "Their carrier" }, t = t - (t % 90), sample = true }
        return rows
    end
    for key, c in pairs(self.carriers) do
        local i = c.side == "A" and 1 or 2
        local p = QM.BGRosterByKey and QM.BGRosterByKey[key]
        rows[i] = { p = p or { name = key, short = key }, t = c.t }
    end
    return rows
end

function QM:RefreshCarriers(t)
    t = t or now()
    local want = (BT.bg == "WSG" or BT.bg == "DI" or BT.preview) and (self.db.bgTimers or self:EnemiesOn() or BT.preview)
    local f = self.carrierFrame
    if not want then
        if f and f:IsShown() then
            if inCombat() then carrierPending = true else f:Hide() end
        end
        return
    end
    f = f or self:BuildCarrierFrame()
    if not f then carrierPending = true; return end
    local combat = inCombat()
    if not f:IsShown() then
        if combat then carrierPending = true else f:Show() end
    end
    local rows = BT:CarrierRows(t)
    for i, r in ipairs(f.rows) do
        local e = rows[i]
        local macro = e and not e.sample and BT.TargetMacro(e.p) or ""
        if r.macro ~= macro then
            if combat then
                carrierPending = true
                r.stale = true
            else
                r:SetAttribute("macrotext1", macro)
                r.macro, r.stale = macro, nil
            end
        end
        if e then
            local p = e.p
            local nm = p.class and self:ClassColor(p.class, p.short or p.name) or (p.short or p.name)
            r.text:SetText("Flag: " .. nm .. (r.stale and " |cffff8040(after combat)|r" or ""))
            r.time:SetText(fmt(t - (e.t or t)))
            r.say = string.format("%s has the flag (%s)", p.short or p.name, fmt(t - (e.t or t)))
            r.who, r.sample = p.name, e.sample
            r:SetAlpha(1)
        else
            r.who, r.say, r.sample = nil, nil, nil
            r:SetAlpha(0)
        end
    end
end

local carrierEv = CreateFrame("Frame")
pcall(carrierEv.RegisterEvent, carrierEv, "PLAYER_REGEN_ENABLED")
carrierEv:SetScript("OnEvent", QM.Safe("flag carriers", function()
    if carrierPending and QM.db then
        carrierPending = nil
        QM:RefreshCarriers()
    end
end))
