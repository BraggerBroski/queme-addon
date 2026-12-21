-- Que Me: battleground stats from the end-of-match scoreboard, weekly boards,
-- lifetime profile totals and weekly awards.
--
-- Matches are recorded by every Que Me player in them and shared (Sync.lua).
-- A match counts once enough different players have vouched for the same
-- scoreboard (QueMeDB.minWitnesses, default 2).
local ADDON, ns = ...
local QM = ns.QM
local band = bit.band

local WEEK = 7 * 86400
local KEEP_MATCHES = 21 * 86400     -- full match records
local KEEP_SEEN = 35 * 86400        -- ids of matches already counted

-- Weekly reset fallback: Tuesday 15:00 UTC (US realms). 1700578800 = Tue 2023-11-21 15:00 UTC.
local US_RESET_ANCHOR = 1700578800

-- Instance IDs of battlegrounds whose ID we know. Others are found by name.
local BG_BY_INSTANCE = { [489] = "WSG", [529] = "AB", [30] = "AV" }

QM.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID", "DEATHKNIGHT", "MONK", "DEMONHUNTER", "EVOKER" }
local CLASS_INDEX = {}
for i, c in ipairs(QM.CLASSES) do CLASS_INDEX[c] = i end
QM.CLASS_INDEX = CLASS_INDEX

QM.STAT_TEXT = { dmg = "Damage", heal = "Healing", kb = "Killing blows", hk = "Honorable kills", w = "Wins", ratio = "Win ratio", g = "Games played" }
QM.AWARD_TEXT = { HEAL = "Top Healer", KB = "Most Killing Blows", RATIO = "Best Win Rate" }

------------------------------------------------------------------------
-- Time
------------------------------------------------------------------------
function QM:Now()
    return (GetServerTime and GetServerTime()) or time()
end

-- Start of the reset week that contains t. Uses the game's own reset time when
-- it has one, so every region lines up; otherwise Tuesday 15:00 UTC.
function QM:WeekStart(t)
    t = t or self:Now()
    local anchor = US_RESET_ANCHOR
    local untilReset = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset and C_DateAndTime.GetSecondsUntilWeeklyReset()
    if untilReset and untilReset > 0 and untilReset <= WEEK then
        -- Round to the hour so every client gets exactly the same week start.
        anchor = math.floor((self:Now() + untilReset + 1800) / 3600) * 3600
    end
    return anchor + math.floor((t - anchor) / WEEK) * WEEK
end

function QM:Duration(sec)
    sec = math.max(0, math.floor(sec or 0))
    local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
    if d > 0 then return d .. "d " .. h .. "h" end
    if h > 0 then return h .. "h " .. m .. "m" end
    return m .. "m"
end

------------------------------------------------------------------------
-- Saved data
------------------------------------------------------------------------
function QM:InitStats()
    local db = self.db
    db.stats = db.stats or {}
    -- Before 0.3.7, Forever names ("First Surname") could be stored with the
    -- surname as a realm ("Bragger Broski-Broski"). That data can't be matched up
    -- again, so start the stats over once. My own queuer counts are kept.
    if self:Surnames() and (db.nameFormat or 0) < 3 and db.stats then
        local me = db.stats.me
        db.stats = { me = me }
        self.statsWereReset = true
    end
    db.nameFormat = 3
    local S = db.stats
    S.matches = S.matches or {}     -- fp -> match
    S.seen = S.seen or {}           -- fp -> time, matches already added to lifetime totals
    S.life = S.life or {}           -- name -> { class, bgs = { key -> totals }, streak, heals, dps, t }
    S.profiles = S.profiles or {}   -- name -> shared profile card
    S.ratings = S.ratings or {}     -- queuer -> { rater -> { v, t } }
    S.awards = S.awards or {}       -- name -> { { a, wk, br } }
    S.me = S.me or { groups = 0, pops = 0, tips = 0, tipTrades = 0 }
    S.pickedBy = S.pickedBy or {}   -- queuers who picked me -> time (lets me rate them)
    S.picked = S.picked or {}       -- players I picked -> time (tips from them count)
    S.groupedWith = S.groupedWith or {} -- teammates in my Que Me group -> time (lets us rate each other)
    self.S = S
    if self.statsWereReset and C_Timer then
        C_Timer.After(20, function()
            QM:Print("Que Me now handles Forever's first and last names. Leaderboard stats from before this update were cleared; your queuer counts are kept.")
        end)
    end
    self:PruneStats()
    self:RekeyMatches()
    self:CheckWeekRollover()
    if self.UpdateAchievements then self:UpdateAchievements(false) end
    self:SyncMyProfile()
end

function QM:SyncMyProfile()
    local me = self:MyName()
    local p = self.S.profiles[me] or {}
    local _, classFile = UnitClass("player")
    p.role = self.db.role
    p.hidden = self.db.hideProfile and true or nil
    p.resetAt = self.db.resetAt
    p.groups, p.pops, p.tips, p.tipTrades = self.S.me.groups, self.S.me.pops, self.S.me.tips, self.S.me.tipTrades
    p.level, p.class = UnitLevel("player"), classFile
    p.t = self:Now()
    p.addon = true
    if self.AchievementMask then
        p.ach = self:AchievementMask()
        p.bestStreak = self.S.ach and self.S.ach.bestStreak or 0
    end
    self.S.profiles[me] = p
    return p
end

function QM:PruneStats()
    local now = self:Now()
    for fp, m in pairs(self.S.matches) do
        if m.complete then
            if now - (m.t or 0) > KEEP_MATCHES then self.S.matches[fp] = nil end
        elseif now - (m.created or 0) > 3600 then
            -- Never got the scoreboard for this one; drop the stub.
            self.S.matches[fp] = nil
        end
    end
    for fp, t in pairs(self.S.seen) do
        if now - t > KEEP_SEEN then self.S.seen[fp] = nil end
    end
end

------------------------------------------------------------------------
-- Match ID: a hash of the battleground, winner and every row. Players who saw
-- the same final scoreboard get the same ID.
------------------------------------------------------------------------
local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return string.format("%08x", h)
end

function QM:NormName(name)
    if not name or name == "" then return nil end
    -- Scoreboards can show "Name - Realm"; Forever names keep their space.
    if not self:Surnames() then name = name:gsub("%s", "") end
    return self:FullName(name)
end

-- Every Que Me player in the match must get the same ID, whoever they are. So the
-- ID uses each row's first name in lower case (a name can come through as
-- "Ann", "Ann Lee" or "Ann Lee-Lee" depending on the client), plus the small
-- counts that are final when the match ends. Damage and healing are left out:
-- they're big numbers that one client can read a moment before another.
local function fpName(n)
    return ((n or ""):match("^[^%s%-]+") or ""):lower()
end

function QM:MatchFingerprint(bg, winner, rows)
    local keys = {}
    for i, r in ipairs(rows) do
        keys[i] = table.concat({ fpName(r.n), tonumber(r.kb) or 0, tonumber(r.hk) or 0, tonumber(r.d) or 0 }, ":")
    end
    table.sort(keys)
    return hash((bg or "?") .. ";" .. tostring(winner) .. ";" .. table.concat(keys, ";"))
end

-- Match IDs changed in 0.4.2. Give my stored, not yet verified matches their new
-- ID so they can still be verified with players who saw the same scoreboard.
function QM:RekeyMatches()
    local db = self.db
    if (db.fpVersion or 1) >= 2 then return end
    db.fpVersion = 2
    local moved = {}
    for fp, m in pairs(self.S.matches) do
        if m.complete and not m.ok and m.rows and #m.rows > 1 then
            local nfp = self:MatchFingerprint(m.bg, m.win, m.rows)
            if nfp ~= fp then moved[fp] = nfp end
        end
    end
    for old, new in pairs(moved) do
        if not self.S.matches[new] then self.S.matches[new] = self.S.matches[old] end
        self.S.matches[old] = nil
    end
end

function QM:RowRole(r)
    return (r.heal or 0) > (r.dmg or 0) and "HEAL" or "DPS"
end

------------------------------------------------------------------------
-- Reading the scoreboard
------------------------------------------------------------------------
function QM:CurrentBGKey()
    local name, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
    if instanceType ~= "pvp" then return nil end
    if instanceID and BG_BY_INSTANCE[instanceID] then return BG_BY_INSTANCE[instanceID] end
    local mask = self:DetectBGs(name or (GetRealZoneText and GetRealZoneText()) or "")
    for _, bg in ipairs(ns.BGS) do
        if band(mask, bg.bit) ~= 0 then return bg.key end
    end
    return "BG"
end

local function readRow(i)
    if C_PvP and C_PvP.GetScoreInfo then
        local s = C_PvP.GetScoreInfo(i)
        if s and s.name then
            return { n = s.name, c = s.classToken, f = s.faction, kb = s.killingBlows, hk = s.honorableKills,
                d = s.deaths, dmg = s.damageDone, heal = s.healingDone, hon = s.honorGained }
        end
    end
    if GetBattlefieldScore then
        local a = { GetBattlefieldScore(i) }
        if not a[1] then return nil end
        -- Classic-style returns have a PvP rank before race; retail-style don't.
        local classic = type(a[10]) == "string"
        return { n = a[1], kb = a[2], hk = a[3], d = a[4], hon = a[5], f = a[6],
            c = classic and a[10] or a[9], dmg = classic and a[11] or a[10], heal = classic and a[12] or a[11] }
    end
end

function QM:ReadScoreRow(i) return readRow(i) end

function QM:CaptureScoreboard()
    if self.capturedThisBG then return end
    local winner = GetBattlefieldWinner and self.Plain(GetBattlefieldWinner())
    if winner == nil then return end
    if SetBattlefieldScoreFaction then pcall(SetBattlefieldScoreFaction, nil) end
    local n = GetNumBattlefieldScores and tonumber(self.Plain(GetNumBattlefieldScores())) or 0
    if n < 2 then return end
    -- Numbers the game still hides: wait for the next update rather than record
    -- them wrong. If they stay hidden, record what can be read.
    local P = self.Plain
    local hidden = false
    for i = 1, n do
        local r = readRow(i)
        if r then
            for _, k in ipairs({ "n", "f", "kb", "hk", "d", "dmg", "heal" }) do
                if self.IsSecret(r[k]) then hidden = true end
            end
        end
    end
    if hidden then
        self.hiddenScoreTries = (self.hiddenScoreTries or 0) + 1
        if self.hiddenScoreTries < 10 then
            QM.After(3, "scoreboard", function() QM:CaptureScoreboard() end)
            return
        end
    end
    self.hiddenScoreTries = nil
    local rows, myObj = {}, nil
    for i = 1, n do
        local r = readRow(i)
        if r then
            for k, v in pairs(r) do r[k] = P(v) end
        end
        if r and type(r.n) == "string" and r.n ~= "" then
            r.n = self:NormName(r.n)
            r.kb, r.hk, r.d = math.floor(tonumber(r.kb) or 0), math.floor(tonumber(r.hk) or 0), math.floor(tonumber(r.d) or 0)
            r.dmg, r.heal = math.floor(tonumber(r.dmg) or 0), math.floor(tonumber(r.heal) or 0)
            r.f = tonumber(r.f) or 0
            r.hon = tonumber(r.hon)
            rows[#rows + 1] = r
            if self:IsMe(r.n) and self.ReadObjectives then myObj = self:ReadObjectives(i, self:CurrentBGKey()) end
        end
    end
    if #rows < 2 then return end
    self.capturedThisBG = true
    local bg = self:CurrentBGKey() or "BG"
    local fp = self:MatchFingerprint(bg, winner, rows)
    local me = self:MyName()
    local m = self:GetMatch(fp)
    m.bg, m.win, m.br, m.rows, m.complete = bg, winner, self:Bracket(), rows, true
    m.t = m.t or self:Now()
    m.wit[me] = true
    m.mine = true
    m.myObj = myObj or m.myObj   -- my flag captures, bases assaulted... (kept here only)
    self.lastMatch = fp
    if self.RecordMyMatch then self:RecordMyMatch(fp, m) end
    if self.AddHistory then self:AddHistory(fp, m) end
    self:Print(string.format("Recorded %s (%d players). It counts once %d Que Me players in it agree.",
        self:BGName(bg), #rows, self.db.minWitnesses or 2))
    self:CheckVerified(fp)
    if self.ShareMatch then self:ShareMatch(fp) end
    self:Changed()
end

function QM:BGName(key)
    for _, bg in ipairs(ns.BGS) do if bg.key == key then return bg.name end end
    return "Battleground"
end

------------------------------------------------------------------------
-- Match store and verification
------------------------------------------------------------------------
function QM:GetMatch(fp)
    local m = self.S.matches[fp]
    if not m then
        m = { wit = {}, created = self:Now() }
        self.S.matches[fp] = m
    end
    return m
end

function QM:WitnessCount(m)
    local n = 0
    for _ in pairs(m.wit or {}) do n = n + 1 end
    return n
end

function QM:CheckVerified(fp)
    local m = self.S.matches[fp]
    if not m or not m.complete or m.ok then return end
    if self:WitnessCount(m) < (self.db.minWitnesses or 2) then return end
    m.ok = true
    if not self.S.seen[fp] then
        self.S.seen[fp] = m.t or self:Now()
        self:AddToLifetime(m)
    end
    if m.mine then self:Print("Your " .. self:BGName(m.bg) .. " match is verified and on the leaderboard.") end
    self:Changed()
end

function QM:AddToLifetime(m)
    for _, r in ipairs(m.rows or {}) do
        local L = self.S.life[r.n] or { bgs = {}, streak = 0, heals = 0, dps = 0 }
        self.S.life[r.n] = L
        L.class = r.c or L.class
        local b = L.bgs[m.bg] or { g = 0, w = 0, kb = 0, hk = 0, d = 0, dmg = 0, heal = 0 }
        L.bgs[m.bg] = b
        local won = r.f == m.win
        b.g, b.w = b.g + 1, b.w + (won and 1 or 0)
        b.kb, b.hk, b.d = b.kb + r.kb, b.hk + r.hk, b.d + r.d
        b.dmg, b.heal = b.dmg + r.dmg, b.heal + r.heal
        if self:RowRole(r) == "HEAL" then L.heals = L.heals + 1 else L.dps = L.dps + 1 end
        -- Streak follows match time; a late-arriving older match doesn't break it.
        if (m.t or 0) >= (L.t or 0) then
            L.streak = won and (L.streak or 0) + 1 or 0
            L.best = math.max(L.best or 0, L.streak)
            L.t = m.t
        end
    end
end

------------------------------------------------------------------------
-- Boards
------------------------------------------------------------------------
-- True when this row should be left off boards (hidden profile, or a row from
-- before the player unhid their profile).
function QM:RowExcluded(name, t)
    local p = self.S.profiles[name]
    if not p then return false end
    if p.hidden then return true end
    if p.resetAt and (t or 0) < p.resetAt then return true end
    return false
end

-- Weekly totals per player. opt: role, class, bg, bracket ("ALL" or value), week (start time).
function QM:WeeklyTotals(opt)
    opt = opt or {}
    local ws = opt.week or self:WeekStart()
    local out = {}
    for _, m in pairs(self.S.matches) do
        if m.ok and m.t and m.t >= ws and m.t < ws + WEEK
            and (not opt.bg or opt.bg == "ALL" or m.bg == opt.bg)
            and (not opt.bracket or opt.bracket == "ALL" or m.br == opt.bracket) then
            for _, r in ipairs(m.rows) do
                if not self:RowExcluded(r.n, m.t)
                    and (not opt.class or opt.class == "ALL" or r.c == opt.class)
                    and (not opt.role or opt.role == "ALL" or self:RowRole(r) == opt.role) then
                    local a = out[r.n] or { name = r.n, class = r.c, g = 0, w = 0, kb = 0, hk = 0, d = 0, dmg = 0, heal = 0 }
                    out[r.n] = a
                    a.g = a.g + 1
                    if r.f == m.win then a.w = a.w + 1 end
                    a.kb, a.hk, a.d = a.kb + r.kb, a.hk + r.hk, a.d + r.d
                    a.dmg, a.heal = a.dmg + r.dmg, a.heal + r.heal
                end
            end
        end
    end
    return out
end

function QM:BoardRows(opt)
    local stat = opt.stat or "dmg"
    local minGames = self.db.minRatioGames or 5
    local list = {}
    for _, a in pairs(self:WeeklyTotals(opt)) do
        a.l = a.g - a.w
        a.ratio = a.g > 0 and a.w / a.g or 0
        if stat ~= "ratio" or a.g >= minGames then list[#list + 1] = a end
    end
    table.sort(list, function(x, y)
        if x[stat] ~= y[stat] then return x[stat] > y[stat] end
        if x.g ~= y.g then return x.g > y.g end
        return x.name < y.name
    end)
    for i, a in ipairs(list) do a.rank = i end
    return list
end

function QM:VerifiedThisWeek()
    local ws, n = self:WeekStart(), 0
    for _, m in pairs(self.S.matches) do
        if m.ok and m.t and m.t >= ws then n = n + 1 end
    end
    return n
end

------------------------------------------------------------------------
-- Weekly awards: worked out when the week rolls over, from last week's
-- verified matches, one set per bracket.
------------------------------------------------------------------------
function QM:CheckWeekRollover()
    local cur = self:WeekStart()
    local S = self.S
    if not S.awardWeek then S.awardWeek = cur; return end
    if S.awardWeek >= cur then return end
    S.awardWeek = cur
    local last = cur - WEEK
    local brackets = {}
    for _, m in pairs(S.matches) do
        if m.ok and m.t and m.t >= last and m.t < cur and m.br then brackets[m.br] = true end
    end
    for br in pairs(brackets) do
        local totals = self:WeeklyTotals({ week = last, bracket = br })
        local best = {}
        for _, a in pairs(totals) do
            if a.heal > 0 and (not best.HEAL or a.heal > best.HEAL.heal) then best.HEAL = a end
            if a.kb > 0 and (not best.KB or a.kb > best.KB.kb) then best.KB = a end
            if a.g >= 10 then
                local r = a.w / a.g
                if not best.RATIO or r > best.RATIO.r or (r == best.RATIO.r and a.g > best.RATIO.a.g) then
                    best.RATIO = { a = a, r = r }
                end
            end
        end
        if best.RATIO then best.RATIO = best.RATIO.a end
        for award, a in pairs(best) do
            local list = S.awards[a.name] or {}
            S.awards[a.name] = list
            list[#list + 1] = { a = award, wk = last, br = br }
            while #list > 30 do table.remove(list, 1) end
        end
    end
    if self.UpdateAchievements then self:UpdateAchievements(true) end
end

------------------------------------------------------------------------
-- Profiles
------------------------------------------------------------------------
function QM:ThumbCounts(name)
    local up, down = 0, 0
    for _, r in pairs(self.S.ratings[name] or {}) do
        if r.v > 0 then up = up + 1 elseif r.v < 0 then down = down + 1 end
    end
    return up, down
end

-- Everything known about a player, for the profile window and tooltip.
function QM:GetProfile(name)
    name = self:FullName(name)
    local p = self.S.profiles[name] or {}
    local L = self.S.life[name]
    local week = self:WeeklyTotals()[name]
    local fav, favG = nil, 0
    if L then
        for key, b in pairs(L.bgs) do
            if b.g > favG then fav, favG = key, b.g end
        end
    end
    local role = p.role
    if L and (L.heals + L.dps) > 0 then role = L.heals > L.dps and "HEAL" or "DPS" end
    local up, down = self:ThumbCounts(name)
    return {
        name = name, card = p, life = L, week = week, fav = fav, role = role,
        class = (L and L.class) or p.class, hidden = p.hidden, up = up, down = down,
        awards = self.S.awards[name] or {}, known = (L ~= nil) or (self.S.profiles[name] ~= nil),
    }
end

------------------------------------------------------------------------
-- Queuer reputation (my own counts, shared on my profile card)
------------------------------------------------------------------------
function QM:CountGroupFormed()
    if self.groupCounted then return end
    self.groupCounted = true
    self.S.me.groups = (self.S.me.groups or 0) + 1
    if self.UpdateAchievements then self:UpdateAchievements(true) end
    self:ProfileChanged()
end

function QM:CountQueuePop()
    self.S.me.pops = (self.S.me.pops or 0) + 1
    self:ProfileChanged()
end

function QM:ProfileChanged()
    self:SyncMyProfile()
    if self.BroadcastProfile then
        -- Wait a little so several changes go out as one message.
        if self.profileTimer then return end
        self.profileTimer = true
        C_Timer.After(20, function() QM.profileTimer = nil; QM:BroadcastProfile() end)
    end
end

-- Privacy: hiding takes you off every board. Unhiding sets a reset time, and
-- every copy then counts your leaderboard stats only from matches after it.
function QM:SetProfileHidden(hide)
    if hide then
        self.db.hideProfile = true
        self:Print("Your profile is hidden and you're off the leaderboard. Unhiding later starts your leaderboard stats from zero.")
    else
        if self.db.hideProfile then self.db.resetAt = self:Now() end
        self.db.hideProfile = false
        self:Print("Your profile is visible again. Your leaderboard stats start from zero now.")
    end
    self:SyncMyProfile()
    if self.BroadcastProfile then self:BroadcastProfile() end
    if not hide and self.BroadcastGear then self:BroadcastGear() end
    self:Changed()
end

------------------------------------------------------------------------
-- Events: scoreboard, queue pops, tips by trade
------------------------------------------------------------------------
local f = CreateFrame("Frame")
for _, e in ipairs({ "UPDATE_BATTLEFIELD_SCORE", "UPDATE_BATTLEFIELD_STATUS", "PLAYER_ENTERING_WORLD",
    "TRADE_SHOW", "TRADE_ACCEPT_UPDATE", "TRADE_CLOSED", "UI_INFO_MESSAGE" }) do
    f:RegisterEvent(e)
end
pcall(f.RegisterEvent, f, "PVP_MATCH_COMPLETE")   -- not on every client

local popState = {}
local trade = {}

f:SetScript("OnEvent", QM.Safe("stats", function(_, event, ...)
    if not QM.S then return end
    if event == "PLAYER_ENTERING_WORLD" then
        local _, instanceType = GetInstanceInfo()
        if instanceType ~= "pvp" then QM.capturedThisBG = nil; QM.hiddenScoreTries = nil end
        QM:CheckWeekRollover()
    elseif event == "UPDATE_BATTLEFIELD_SCORE" or event == "PVP_MATCH_COMPLETE" then
        if not QM.capturedThisBG and GetBattlefieldWinner and QM.Plain(GetBattlefieldWinner()) ~= nil then
            -- Let the final numbers settle, then read them.
            if not QM.captureTimer then
                QM.captureTimer = true
                if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
                QM.After(2, "scoreboard", function() QM.captureTimer = nil; QM:CaptureScoreboard() end)
            end
        end
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        local maxId = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or (MAX_BATTLEFIELD_QUEUES or 3)
        for i = 1, maxId do
            local status = QM.Plain((GetBattlefieldStatus(i)))
            if status == "confirm" and popState[i] ~= "confirm" and QM.hosting then QM:CountQueuePop() end
            popState[i] = status
        end
        if GetBattlefieldWinner and QM.Plain(GetBattlefieldWinner()) ~= nil and not QM.capturedThisBG and RequestBattlefieldScoreData then
            RequestBattlefieldScoreData()
        end
    elseif event == "TRADE_SHOW" then
        trade.partner = QM:UnitFullName("NPC")
        trade.money, trade.ready = 0, false
    elseif event == "TRADE_ACCEPT_UPDATE" then
        local mine, theirs = ...
        if mine == 1 and theirs == 1 and GetTargetTradeMoney then
            trade.money = GetTargetTradeMoney() or 0
            trade.ready = true
        end
    elseif event == "UI_INFO_MESSAGE" then
        local _, msg = ...
        if type(_) == "string" and not msg then msg = _ end
        if msg and ERR_TRADE_COMPLETE and msg == ERR_TRADE_COMPLETE and trade.ready and trade.partner then
            local pickedAt = QM.S.picked[trade.partner]
            if pickedAt and QM:Now() - pickedAt < 2 * 3600 and (trade.money or 0) > 0 then
                QM.S.me.tips = (QM.S.me.tips or 0) + math.floor(trade.money / 10000)
                QM.S.me.tipTrades = (QM.S.me.tipTrades or 0) + 1
                QM:ProfileChanged()
            end
            trade.ready = false
        end
    elseif event == "TRADE_CLOSED" then
        -- UI_INFO_MESSAGE arrives around the same time; clear a moment later.
        C_Timer.After(1, function() trade.ready = false; trade.partner = nil end)
    end
end))

-- Backup: some clients may not send score updates after the win, so check every few seconds in a BG.
QM.Ticker(5, "stats", function()
    if not QM.S or QM.capturedThisBG then return end
    local _, instanceType = GetInstanceInfo()
    if instanceType == "pvp" and GetBattlefieldWinner and QM.Plain(GetBattlefieldWinner()) ~= nil then
        if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
        QM.After(2, "scoreboard", function() QM:CaptureScoreboard() end)
    end
end)
