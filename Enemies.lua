-- Que Me: enemy frames. One bar per enemy player in the battleground, built from
-- the scoreboard: class, healer mark, last seen health, how many of your team are
-- targeting them, whether they are targeting you, and who has the flag. Click a
-- bar to target that player.
local _, ns = ...
local QM = ns.QM
local BT = QM.BT

local ROW_W, ROW_H = 170, 18
local MAX_ROWS = 40

QM.BGRoster = {}            -- everyone on the scoreboard: { key, name, short, side, class, healer }
QM.BGRosterByKey = {}
local enemies = {}          -- sorted enemy entries shown in rows
local seen = {}             -- key -> { hp, t, dead, onMe }
local pending               -- roster changed in combat; apply after

-- Names come through as "Ann", "Ann Lee" or "Ann-Realm" depending on where they
-- were read; the first name, lower case, is what they all share.
local plain, isSecret = QM.Plain, QM.IsSecret

local function keyOf(name)
    name = plain(name)
    if type(name) ~= "string" then return "" end
    return ((name:match("^[^%s%-]+")) or ""):lower()
end
QM.BGKey = keyOf

-- nil when the scoreboard hides the numbers (during a match on newer clients).
local function isHealer(r)
    local heal, dmg = tonumber(plain(r.heal)), tonumber(plain(r.dmg))
    if not heal then return nil end
    return heal > 3000 and heal > (dmg or 0) * 1.2
end

-- Read the scoreboard into the roster. Returns true when the enemy list changed.
function QM:ReadBGRoster(rows, mySide)
    rows = rows or {}
    local list, byKey = {}, {}
    for _, r in ipairs(rows) do
        local n, f = plain(r.n), tonumber(plain(r.f))
        if type(n) == "string" and n ~= "" and f and keyOf(n) ~= "" then
            local key = keyOf(n)
            local healer = isHealer(r)
            if healer == nil then
                local old = self.BGRosterByKey[key]
                healer = old and old.healer or false
            end
            local e = { key = key, name = n, short = self:Short(n), class = plain(r.c),
                side = (f == 0) and "H" or "A", healer = healer }
            list[#list + 1] = e
            byKey[key] = e
        end
    end
    self.BGRoster, self.BGRosterByKey = list, byKey
    local out = {}
    for _, e in ipairs(list) do
        if e.side ~= mySide then out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        if (a.class or "") ~= (b.class or "") then return (a.class or "") < (b.class or "") end
        return a.key < b.key
    end)
    local changed = #out ~= #enemies
    if not changed then
        for i, e in ipairs(out) do
            if enemies[i].name ~= e.name then changed = true; break end
        end
    end
    -- Healer marks can change without a new roster.
    for i, e in ipairs(out) do if enemies[i] and enemies[i].key == e.key then enemies[i].healer = e.healer end end
    return changed, out
end

-- The roster player a battleground message names, if any. Longest name wins so
-- "Ann Lee" beats "Ann".
function QM:BGPlayerIn(msg)
    if not msg or msg == "" then return nil end
    local low = msg:lower()
    local best, bestLen
    for _, e in ipairs(self.BGRoster) do
        for _, cand in ipairs({ e.name, e.short, e.key }) do
            local c = cand and cand:lower()
            if c and c ~= "" and (not bestLen or #c > bestLen) then
                local s, en = low:find(c, 1, true)
                if s then
                    local before, after = low:sub(s - 1, s - 1), low:sub(en + 1, en + 1)
                    if not before:match("%a") and not after:match("%a") then best, bestLen = e, #c end
                end
            end
        end
    end
    return best
end

-- Is the game's scoreboard open? Asking for new scores redraws it.
local function scoreboardShown()
    for _, f in ipairs({ PVPMatchScoreboard, PVPMatchResults, WorldStateScoreFrame }) do
        if f and f.IsShown and f:IsShown() then return true end
    end
    return false
end

local function readScoreboard()
    local rows = {}
    local n = GetNumBattlefieldScores and GetNumBattlefieldScores() or 0
    for i = 1, n do
        local r = QM.ReadScoreRow and QM:ReadScoreRow(i)
        if r then rows[#rows + 1] = r end
    end
    return rows
end

------------------------------------------------------------------------
-- Seeing enemies: targets, nameplates and what my team is targeting
------------------------------------------------------------------------
local UNITS = { "target", "focus", "mouseover" }
for i = 1, 40 do UNITS[#UNITS + 1] = "nameplate" .. i end

local function friendlyUnits()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid and IsInRaid() then
        local out = {}
        for i = 1, n do out[#out + 1] = UnitIsUnit("raid" .. i, "player") and "player" or ("raid" .. i) end
        if #out == 0 then out[1] = "player" end
        return out
    end
    local out = { "player" }
    do
        for i = 1, math.max(0, n - 1) do out[#out + 1] = "party" .. i end
    end
    return out
end

local function yes(v) return plain(v) and true or false end

local function enemyKey(u)
    if not (yes(UnitExists(u)) and yes(UnitIsPlayer(u)) and yes(UnitIsEnemy("player", u))) then return nil end
    local key = keyOf(UnitName(u))
    return key ~= "" and key or nil
end

local function see(u, key, t)
    local s = seen[key] or {}
    seen[key] = s
    local hp, mx = UnitHealth(u), UnitHealthMax(u)
    if isSecret(hp) or isSecret(mx) then
        -- Hidden numbers: the health bar can still show them, the text can't.
        s.rawHp, s.rawMax, s.hp = hp, mx, nil
    else
        s.rawHp, s.rawMax = nil, nil
        s.hp = (mx and mx > 0) and hp / mx or s.hp
    end
    local dead = plain(UnitIsDeadOrGhost(u))
    if dead ~= nil then s.dead = dead end
    if s.dead then s.hp, s.rawHp = 0, nil end
    s.t = t
    if yes(UnitIsUnit(u .. "target", "player")) then s.onMe = t end
end

-- Returns key -> number of my team targeting them.
function QM:ScanEnemies(t)
    local counts = {}
    -- One unit the game won't tell us about must not stop the rest.
    local function look(u, count)
        local key = enemyKey(u)
        if not key then return end
        if count then counts[key] = (counts[key] or 0) + 1 end
        see(u, key, t)
    end
    for _, u in ipairs(UNITS) do pcall(look, u) end
    for _, f in ipairs(friendlyUnits()) do
        pcall(look, f == "player" and "target" or (f .. "target"), true)
    end
    return counts
end

-- Are enemy frames on for the battleground I'm in? One switch for all of them and
-- one per team size. A battleground Que Me doesn't know only needs the main one.
function QM:EnemiesOn()
    local db = self.db
    if not (db and db.bgEnemies) then return false end
    for _, bg in ipairs(ns.BGS) do
        if bg.key == BT.bg then return db["enemies" .. bg.teamSize] ~= false end
    end
    return true
end

------------------------------------------------------------------------
-- Frame
------------------------------------------------------------------------
local frame

local function makeRow(parent, i)
    local r = CreateFrame("Button", "QueMeEnemy" .. i, parent, "SecureActionButtonTemplate")
    r:SetSize(ROW_W, ROW_H)
    r:RegisterForClicks("AnyUp", "AnyDown")
    r:SetAttribute("type1", "macro")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(0, 0, 0, 0.55)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetPoint("TOPLEFT", 1, -1)
    r.bar:SetPoint("BOTTOMRIGHT", -1, 1)
    r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    r.bar:SetMinMaxValues(0, 1)
    r.mark = r.bar:CreateTexture(nil, "OVERLAY")
    r.mark:SetSize(ROW_H - 4, ROW_H - 4)
    r.mark:SetPoint("LEFT", 2, 0)
    r.name = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.mark, "RIGHT", 3, 0)
    r.name:SetPoint("RIGHT", -44, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.count = r.bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.count:SetPoint("RIGHT", -4, 0)
    r.flag = r.bar:CreateTexture(nil, "OVERLAY")
    r.flag:SetSize(ROW_H - 4, ROW_H - 4)
    r.flag:SetPoint("RIGHT", r.count, "LEFT", -2, 0)
    r.flag:SetTexture("Interface\\Icons\\INV_BannerPVP_02")
    r.flag:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.onMe = r.bar:CreateTexture(nil, "OVERLAY")
    r.onMe:SetPoint("TOPLEFT"); r.onMe:SetPoint("BOTTOMLEFT"); r.onMe:SetWidth(3)
    r.onMe:SetColorTexture(1, 0.1, 0.1, 1)
    r.sel = r.bar:CreateTexture(nil, "OVERLAY")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(1, 0.82, 0, 0.22)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.1)
    r:SetScript("OnEnter", function(self)
        if not self.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(QM:ClassColor(self.entry.class, self.entry.short))
        if self.entry.healer then GameTooltip:AddLine("Healer (more healing than damage)", 0.3, 1, 0.3) end
        GameTooltip:AddLine("Click to target.", 1, 1, 1)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

function QM:BuildEnemyFrame()
    if frame then return frame end
    if InCombatLockdown and InCombatLockdown() then return nil end
    frame = CreateFrame("Frame", "QueMeEnemies", UIParent, QM.BACKDROP_TEMPLATE)
    QM:StyleCard(frame, 0.7)
    frame:SetSize(ROW_W + 12, 40)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if not QM.db.bgLocked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); BT.SavePos(self, "enemies") end)
    BT.PlaceFrame(frame, "enemies", "RIGHT", -220, 60)
    frame.head = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.head:SetPoint("TOPLEFT", 8, -6)
    frame.head:SetJustifyH("LEFT")
    frame.rows = {}
    for i = 1, MAX_ROWS do
        frame.rows[i] = makeRow(frame, i)
        frame.rows[i]:Hide()
    end
    frame:Hide()
    self.enemyFrame = frame
    return frame
end

-- Put the enemy list into the rows. Out of combat only: rows are secure buttons.
function QM:LayoutEnemies(list)
    if InCombatLockdown and InCombatLockdown() then pending = list; return end
    pending = nil
    enemies = list or enemies
    local f = self:BuildEnemyFrame()
    if not f then pending = list; return end
    local perCol = math.max(5, self.db.enemyPerCol or 15)
    local n = math.min(#enemies, MAX_ROWS)
    for i = 1, MAX_ROWS do
        local r, e = f.rows[i], enemies[i]
        if i <= n then
            local col, row = math.floor((i - 1) / perCol), (i - 1) % perCol
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 6 + col * (ROW_W + 4), -20 - row * (ROW_H + 2))
            r.entry = e
            local macro = "/targetexact " .. e.name
            if e.short ~= e.name then macro = macro .. "\n/targetexact " .. e.short end
            r:SetAttribute("macrotext1", e.preview and "" or macro)
            r:Show()
        else
            r.entry = nil
            r:Hide()
        end
    end
    local cols = math.max(1, math.ceil(n / perCol))
    f:SetSize(12 + cols * (ROW_W + 4) - 4, 26 + math.min(n, perCol) * (ROW_H + 2))
    f:SetShown(n > 0 and (enemies.preview or self:EnemiesOn()) and true or false)
    self:PaintEnemies(BT.now())
end

-- Update colors, health and marks. Safe in combat.
function QM:PaintEnemies(t, counts)
    if not frame or not frame:IsShown() then return end
    counts = counts or {}
    local healers = 0
    local targetKey = yes(UnitExists("target")) and keyOf(UnitName("target"))
    for i = 1, MAX_ROWS do
        local r = frame.rows[i]
        local e = r.entry
        if e and r:IsShown() then
            if e.healer then healers = healers + 1 end
            local s = seen[e.key]
            local c = e.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class]
            local cr, cg, cb = c and c.r or 0.6, c and c.g or 0.6, c and c.b or 0.6
            local fresh = s and s.t and (t - s.t) < 10
            if s and s.dead and fresh then
                r.bar:SetStatusBarColor(0.3, 0.3, 0.3, 0.8)
                r.bar:SetMinMaxValues(0, 1)
                r.bar:SetValue(1)
                r.name:SetText("|cff888888" .. e.short .. "  (dead)|r")
            else
                r.bar:SetStatusBarColor(cr, cg, cb, fresh and 0.85 or 0.35)
                if not (s and s.rawHp and fresh and pcall(r.bar.SetMinMaxValues, r.bar, 0, s.rawMax)
                        and pcall(r.bar.SetValue, r.bar, s.rawHp)) then
                    r.bar:SetMinMaxValues(0, 1)
                    r.bar:SetValue(s and s.hp or 1)
                end
                local hp = (s and s.hp and fresh) and string.format("  |cffdddddd%d%%|r", s.hp * 100) or ""
                r.name:SetText(e.short .. hp)
            end
            if e.healer and self.db.enemyHealers ~= false then
                r.mark:SetTexture("Interface\\Icons\\Spell_Holy_FlashHeal")
                r.mark:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                r.mark:Show()
            elseif e.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[e.class] then
                r.mark:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
                r.mark:SetTexCoord(unpack(CLASS_ICON_TCOORDS[e.class]))
                r.mark:Show()
            else
                r.mark:Hide()
            end
            local n = counts[e.key] or 0
            r.count:SetText((n > 0 and self.db.enemyTargets ~= false) and ("|cffffd100" .. n .. "|r") or "")
            local carrier = BT.carriers[e.key]
            r.flag:SetShown(carrier and true or false)
            r.onMe:SetShown(s and s.onMe and (t - s.onMe) < 3 and true or false)
            r.sel:SetShown(targetKey == e.key)
        end
    end
    local n = #enemies
    frame.head:SetText(string.format("Enemies %d%s", n, healers > 0 and ("  ·  |cff4dff4d" .. healers .. " healer" .. (healers > 1 and "s" or "") .. "|r") or ""))
end

------------------------------------------------------------------------
-- Preview and driving it
------------------------------------------------------------------------
local PREVIEW = {
    { "Brakka Stonefist", "WARRIOR" }, { "Velis Dawnreach", "PRIEST", true }, { "Ommo Grath", "SHAMAN", true },
    { "Tirra Vex", "ROGUE" }, { "Kael Morrow", "MAGE" }, { "Shen Duskwalker", "HUNTER" },
    { "Nyx Hollow", "WARLOCK" }, { "Durn Ashbeard", "PALADIN" }, { "Lira Mossvein", "DRUID", true }, { "Garr Holt", "WARRIOR" },
}

function QM:SetEnemyPreview(on)
    if InCombatLockdown and InCombatLockdown() then return end
    if on then
        local list = { preview = true }
        for i, p in ipairs(PREVIEW) do
            local key = keyOf(p[1])
            list[i] = { key = key, name = p[1], short = p[1], class = p[2], healer = p[3], preview = true }
            seen[key] = { hp = (i * 37 % 100) / 100 + 0.05, t = BT.now() + 3600, onMe = i == 4 and BT.now() + 3600 or nil }
        end
        self:LayoutEnemies(list)
        self:PaintEnemies(BT.now(), { [keyOf(PREVIEW[1][1])] = 3, [keyOf(PREVIEW[5][1])] = 1 })
    else
        wipe(seen)
        self:LayoutEnemies({})
    end
end

local lastRequest = 0
function QM:EnemyTick()
    if not self.db then return end
    if BT.preview then return end
    local t = BT.now()
    if BT.bg and t - lastRequest > 5 and RequestBattlefieldScoreData
        and not scoreboardShown() then
        lastRequest = t
        RequestBattlefieldScoreData()   -- the roster also names flag carriers
    end
    if not BT.bg or not self:EnemiesOn() then
        if frame and frame:IsShown() and not (InCombatLockdown and InCombatLockdown()) then
            wipe(seen); enemies = {}; frame:Hide()
        end
        return
    end
    if pending and not (InCombatLockdown and InCombatLockdown()) then self:LayoutEnemies(pending) end
    self:PaintEnemies(t, self:ScanEnemies(t))
end

local reading, unfiltered
function QM:OnBGScore()
    if not BT.bg or not self.db or reading then return end
    -- Reading or changing the scoreboard can fire this event again straight away.
    reading = true
    local ok, err = pcall(function()
        local rows = readScoreboard()
        local side = BT:MySide()
        local enemyRows = 0
        for _, r in ipairs(rows) do
            if ((tonumber(plain(r.f)) == 0) and "H" or "A") ~= side then enemyRows = enemyRows + 1 end
        end
        -- The scoreboard can be filtered to one side. Show everyone again, once per
        -- battleground, and only while nobody is looking at it.
        if enemyRows == 0 and #rows > 0 and not unfiltered and SetBattlefieldScoreFaction and not scoreboardShown() then
            unfiltered = true
            pcall(SetBattlefieldScoreFaction, nil)
            return
        end
        local changed, list = self:ReadBGRoster(rows, side)
        if self:EnemiesOn() and (changed or not (frame and frame:IsShown())) and #list > 0 then
            self:LayoutEnemies(list)
        end
    end)
    reading = nil
    if not ok then error(err, 0) end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "UPDATE_BATTLEFIELD_SCORE", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "PLAYER_ENTERING_WORLD" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", QM.Safe("enemy frames", function(_, event)
    if not QM.db then return end
    if event == "UPDATE_BATTLEFIELD_SCORE" then QM:OnBGScore()
    elseif event == "PLAYER_REGEN_ENABLED" then if pending then QM:LayoutEnemies(pending) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(seen)
        unfiltered = nil
        QM.BGRoster, QM.BGRosterByKey = {}, {}
        if not (InCombatLockdown and InCombatLockdown()) and frame then enemies = {}; frame:Hide() end
    else QM:EnemyTick() end
end))
if C_Timer and C_Timer.NewTicker then
    QM.Ticker(0.25, "enemy frames", function() if BT.bg or (frame and frame:IsShown()) then QM:EnemyTick() end end)
end
