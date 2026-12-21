-- Que Me: sharing match stats, profiles and ratings between Que Me users.
--
-- Uses its own addon prefix so leaderboard traffic never delays queue invites,
-- and a small send queue so it stays under the game's addon message limit
-- (about one message a second per prefix).
--
-- Live, when a match ends:
--   M  header (sender saw the match)   R rows   S "I saw this match too"
-- Catching up after login:
--   Q  "what did I miss?" (broadcast)   O "I'm answering X" (broadcast, so others stay quiet)
--   H/HE list of match IDs (whisper)    G "send me these" (whisper)
--   MC header (catch-up, not a witness) R rows   W who vouched for it
--   X  hidden profiles and reset times  VL ratings
-- Any time:
--   P  profile card   PG "send me your card"   V thumbs up/down for a queuer
--   E  equipped gear (one set can take up to 4 parts)
local _, ns = ...
local QM = ns.QM

QM.STATS_PREFIX = "QueMeS"
local SEP = "~"
local MAX_LEN = 245
local CATCHUP_WINDOW = 14 * 86400

------------------------------------------------------------------------
-- Encoding helpers
------------------------------------------------------------------------
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
    n = math.floor(math.max(0, tonumber(n) or 0))
    if n == 0 then return "0" end
    local s = ""
    while n > 0 do
        local d = n % 36
        s = DIGITS:sub(d + 1, d + 1) .. s
        n = math.floor(n / 36)
    end
    return s
end
local function n36(s) return tonumber(s or "", 36) or 0 end
QM.b36, QM.n36 = b36, n36

local function split(msg, sep)
    local t = {}
    for part in (msg .. sep):gmatch("(.-)" .. (sep == "~" and "~" or "%" .. sep)) do t[#t + 1] = part end
    return t
end

local function realmOf(full)
    return full and full:match("%-(.+)$")
end

-- Leave out the realm when it's the sender's own, to save space.
local function packName(name, senderRealm)
    local realm = realmOf(name)
    if realm and realm == senderRealm then return (name:gsub("%-.*$", "")) end
    return name
end

local function unpackName(name, sender)
    -- Forever has no realms: never add one (the sender's "-Surname" isn't a realm).
    if QM:Surnames() then return QM:FullName(name) end
    if name:find("-", 1, true) then return name end
    local realm = realmOf(sender)
    return realm and (name .. "-" .. realm) or QM:FullName(name)
end

-- My realm, as names in shared scoreboards are packed against it ("" on Forever,
-- which has no realms).
local function myRealm()
    if QM:Surnames() then return "" end
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if (not r or r == "") and GetRealmName then r = GetRealmName() end
    return r or ""
end

local function encodeRow(r, senderRealm)
    return table.concat({ packName(r.n, senderRealm), QM.CLASS_INDEX[r.c or ""] or 0, r.f or 0,
        b36(r.kb), b36(r.hk), b36(r.d), b36(r.dmg), b36(r.heal) }, ",")
end

local function decodeRow(s, sender)
    local p = split(s, ",")
    if #p < 8 or p[1] == "" then return nil end
    return { n = unpackName(p[1], sender), c = QM.CLASSES[tonumber(p[2]) or 0], f = tonumber(p[3]) or 0,
        kb = n36(p[4]), hk = n36(p[5]), d = n36(p[6]), dmg = n36(p[7]), heal = n36(p[8]) }
end

------------------------------------------------------------------------
-- Send queue (token bucket: bursts of 4, then one a second)
------------------------------------------------------------------------
local queue = {}
local tokens = 4

local function rawSend(msg, chatType, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    pcall(C_ChatInfo.SendAddonMessage, QM.STATS_PREFIX, msg, chatType, target)
end

local function pump()
    while tokens >= 1 and #queue > 0 do
        local item = table.remove(queue, 1)
        tokens = tokens - 1
        if item.chatType == "BROADCAST" then
            local id = QM:GetChannelId()
            if id and QM.channelWorks ~= false then rawSend(item.msg, "CHANNEL", id)
            elseif IsInGuild() then rawSend(item.msg, "GUILD") end
        else
            rawSend(item.msg, item.chatType, item.target)
        end
    end
end

QM.Ticker(1, "sync", function()
    tokens = math.min(4, tokens + 1)
    pump()
end)

function QM:StatsSend(msg, target)
    queue[#queue + 1] = { msg = msg, chatType = target and "WHISPER" or "BROADCAST", target = target and self:Target(target) }
    pump()
end

function QM:StatsQueueLength() return #queue end

local function enc(...)
    local parts = { ... }
    for i = 1, select("#", ...) do parts[i] = QM:Clean(parts[i]) end
    return table.concat(parts, SEP)
end

------------------------------------------------------------------------
-- Sending a match
------------------------------------------------------------------------
function QM:SendMatch(fp, target, header)
    local m = self.S.matches[fp]
    if not m or not m.complete then return end
    local myRealm = myRealm()
    self:StatsSend(enc(header or "M", fp, m.bg, m.win, b36(m.t), m.br or 0, #m.rows), target)
    local chunk, start = {}, 1
    local len = 0
    local base = 14
    for i, r in ipairs(m.rows) do
        local s = encodeRow(r, myRealm)
        if len + #s + 1 + base > MAX_LEN and #chunk > 0 then
            self:StatsSend(enc("R", fp, start, table.concat(chunk, ";")), target)
            chunk, len, start = {}, 0, i
        end
        chunk[#chunk + 1] = s
        len = len + #s + 1
    end
    if #chunk > 0 then self:StatsSend(enc("R", fp, start, table.concat(chunk, ";")), target) end
end

local function sendNameList(kind, fp, names, target)
    local myRealm = myRealm()
    local chunk, len = {}, 0
    for _, n in ipairs(names) do
        local s = packName(n, myRealm)
        if len + #s + 1 > MAX_LEN - 20 and #chunk > 0 then
            QM:StatsSend(enc(kind, fp, table.concat(chunk, ",")), target)
            chunk, len = {}, 0
        end
        chunk[#chunk + 1] = s
        len = len + #s + 1
    end
    if #chunk > 0 then QM:StatsSend(enc(kind, fp, table.concat(chunk, ",")), target) end
end

-- After recording a match: wait a moment, then send the whole scoreboard if
-- nobody else has, or just a "saw it" note if someone has.
function QM:ShareMatch(fp)
    C_Timer.After(3 + math.random() * 6, function()
        local m = QM.S.matches[fp]
        if not m then return end
        if m.fullFrom then
            QM:StatsSend(enc("S", fp))
        else
            m.sentFull = true
            QM:SendMatch(fp, nil, "M")
        end
    end)
end

------------------------------------------------------------------------
-- Profiles and ratings
------------------------------------------------------------------------
local function profileMsg()
    local p = QM:SyncMyProfile()
    return enc("P", p.role or "DPS", p.groups or 0, p.pops or 0, p.tips or 0, p.tipTrades or 0,
        p.hidden and 1 or 0, b36(p.resetAt or 0), p.level or 0, QM.CLASS_INDEX[p.class or ""] or 0,
        b36(p.ach or 0), p.bestStreak or 0)
end

function QM:BroadcastProfile()
    self.lastProfileSent = self:Now()
    self:StatsSend(profileMsg())
end

-- Gear goes out as "E~time~part~total~items~race~sex" (see Gear.lua for the item format).
local function gearMsgs()
    if QM.db.hideProfile or not QM.CaptureMyGear then return {} end
    QM:CaptureMyGear()
    local g = QM:GetGear(QM:MyName())
    if not g then return {} end
    local ts = b36(g.t or QM:Now())
    local chunks = QM:GearChunks(g.items, MAX_LEN - 20 - #ts)
    local out = {}
    for i, body in ipairs(chunks) do out[i] = enc("E", ts, i, #chunks, body, g.race or 0, g.sex or 0) end
    return out
end

function QM:BroadcastGear(target)
    for _, m in ipairs(gearMsgs()) do self:StatsSend(m, target) end
end

function QM:RequestProfile(name)
    if not name or self:IsMe(name) then return end
    self:StatsSend("PG", name)
end

-- Queuers and Que Me players rate each other: you can rate the queuer who picked
-- you, the players you picked, and anyone in your Que Me group, for a week afterwards.
function QM:CanRate(name)
    if not name or self:IsMe(name) then return false end
    local t = math.max(self.S.pickedBy[name] or 0, self.S.picked[name] or 0,
        self.S.groupedWith and self.S.groupedWith[name] or 0)
    return t > 0 and self:Now() - t < 7 * 86400
end

function QM:Rate(queuer, v)
    if not self:CanRate(queuer) then
        self:Print("You can rate players you queued with in the last week: the queuer who picked you, the players you picked, or anyone in your Que Me group.")
        return
    end
    local me = self:MyName()
    self.S.ratings[queuer] = self.S.ratings[queuer] or {}
    self.S.ratings[queuer][me] = { v = v, t = self:Now() }
    self:StatsSend(enc("V", queuer, v))
    self:Changed()
end

------------------------------------------------------------------------
-- Catching up
------------------------------------------------------------------------
local function catchupIds()
    local since = QM:Now() - CATCHUP_WINDOW
    local ids = {}
    for fp, m in pairs(QM.S.matches) do
        if m.ok and m.complete and (m.t or 0) >= since then ids[#ids + 1] = fp end
    end
    return ids
end

function QM:RequestSync()
    self.syncAsked = self:Now()
    self.syncHave = {}
    self:StatsSend(enc("Q", #catchupIds()))
end

local offers = {}   -- requester -> time someone offered to answer

local function answerSync(requester)
    local ids = catchupIds()
    QM:StatsSend(enc("O", requester))
    local chunk = {}
    for _, fp in ipairs(ids) do
        chunk[#chunk + 1] = fp
        if #chunk == 28 then QM:StatsSend("H~" .. table.concat(chunk), requester); chunk = {} end
    end
    if #chunk > 0 then QM:StatsSend("H~" .. table.concat(chunk), requester) end
    QM:StatsSend("HE", requester)

    -- Hidden profiles and reset times, so the requester leaves the right people off.
    local items = {}
    for name, p in pairs(QM.S.profiles) do
        if p.hidden or p.resetAt then
            items[#items + 1] = table.concat({ name, b36(p.resetAt or 0), p.hidden and 1 or 0, b36(p.t or 0) }, ":")
        end
    end
    local chunkS, len = {}, 0
    for _, s in ipairs(items) do
        if len + #s > MAX_LEN - 4 and #chunkS > 0 then QM:StatsSend("X~" .. table.concat(chunkS, ","), requester); chunkS, len = {}, 0 end
        chunkS[#chunkS + 1] = s; len = len + #s + 1
    end
    if #chunkS > 0 then QM:StatsSend("X~" .. table.concat(chunkS, ","), requester) end

    -- Ratings from the last 30 days.
    local cutoff = QM:Now() - 30 * 86400
    local vl, vlen = {}, 0
    for queuer, raters in pairs(QM.S.ratings) do
        for rater, r in pairs(raters) do
            if (r.t or 0) >= cutoff then
                local s = table.concat({ queuer, rater, r.v, b36(r.t) }, ":")
                if vlen + #s > MAX_LEN - 4 and #vl > 0 then QM:StatsSend("VL~" .. table.concat(vl, ","), requester); vl, vlen = {}, 0 end
                vl[#vl + 1] = s; vlen = vlen + #s + 1
            end
        end
    end
    if #vl > 0 then QM:StatsSend("VL~" .. table.concat(vl, ","), requester) end
end

------------------------------------------------------------------------
-- Receiving
------------------------------------------------------------------------
local H = {}

local function tryComplete(fp, m)
    if m.complete or not m.n or not m.rowsIn then return end
    local got = 0
    for _ in pairs(m.rowsIn) do got = got + 1 end
    if got < m.n then return end
    local rows = {}
    for i = 1, m.n do
        if not m.rowsIn[i] then return end
        rows[i] = m.rowsIn[i]
    end
    if QM:MatchFingerprint(m.bg, m.win, rows) ~= fp then
        -- Rows don't match the ID they came with: throw them away.
        m.rowsIn, m.n = nil, nil
        return
    end
    m.rows, m.complete, m.rowsIn = rows, true, nil
    QM:CheckVerified(fp)
end

local function header(sender, t, witness)
    local fp = t[2]
    if not fp or #fp ~= 8 then return end
    if QM.S.seen[fp] and not QM.S.matches[fp] then return end   -- old match already counted and pruned
    local m = QM:GetMatch(fp)
    if witness then
        m.wit[sender] = true
        m.fullFrom = m.fullFrom or sender
    end
    if not m.complete then
        m.bg, m.win, m.t, m.br = t[3], tonumber(t[4]) or 0, n36(t[5]), tonumber(t[6]) or 0
        m.n = math.min(tonumber(t[7]) or 0, 80)
        m.rowsIn = m.rowsIn or {}
    end
    tryComplete(fp, m)
    QM:CheckVerified(fp)
end

function H.M(sender, t) header(sender, t, true) end
function H.MC(sender, t) header(sender, t, false) end

function H.R(sender, t)
    local fp, start = t[2], tonumber(t[3]) or 1
    local m = QM.S.matches[fp]
    if not m or m.complete or not m.rowsIn then return end
    local i = start
    for s in (t[4] or ""):gmatch("[^;]+") do
        local r = decodeRow(s, sender)
        if r and i <= (m.n or 0) then m.rowsIn[i] = r end
        i = i + 1
    end
    tryComplete(fp, m)
end

function H.S(sender, t)
    local fp = t[2]
    if not fp or #fp ~= 8 or (QM.S.seen[fp] and not QM.S.matches[fp]) then return end
    local m = QM:GetMatch(fp)
    m.wit[sender] = true
    QM:CheckVerified(fp)
end

function H.W(sender, t)
    local m = QM.S.matches[t[2] or ""]
    if not m then return end
    for n in (t[3] or ""):gmatch("[^,]+") do m.wit[unpackName(n, sender)] = true end
    QM:CheckVerified(t[2])
end

function H.Q(sender, t)
    local theirs = tonumber(t[2]) or 0
    if #catchupIds() <= theirs then return end
    offers[sender] = nil
    C_Timer.After(1 + math.random() * 5, function()
        if offers[sender] and QM:Now() - offers[sender] < 60 then return end
        answerSync(sender)
    end)
end

function H.O(sender, t)
    if t[2] then offers[t[2]] = QM:Now() end
end

function H.H(sender, t)
    QM.syncHave = QM.syncHave or {}
    local list = QM.syncHave[sender] or {}
    QM.syncHave[sender] = list
    local s = t[2] or ""
    for i = 1, #s - 7, 8 do list[#list + 1] = s:sub(i, i + 7) end
end

function H.HE(sender)
    local list = QM.syncHave and QM.syncHave[sender]
    if not list then return end
    QM.syncHave[sender] = nil
    local want = {}
    for _, fp in ipairs(list) do
        local m = QM.S.matches[fp]
        if not QM.S.seen[fp] and not (m and m.complete) then want[#want + 1] = fp end
        if #want >= 60 then break end
    end
    for i = 1, #want, 28 do
        QM:StatsSend("G~" .. table.concat(want, "", i, math.min(i + 27, #want)), sender)
    end
end

function H.G(sender, t)
    local s = t[2] or ""
    for i = 1, #s - 7, 8 do
        local fp = s:sub(i, i + 7)
        local m = QM.S.matches[fp]
        if m and m.ok then
            QM:SendMatch(fp, sender, "MC")
            local names = {}
            for n in pairs(m.wit) do names[#names + 1] = n end
            sendNameList("W", fp, names, sender)
        end
    end
end

function H.X(sender, t)
    for item in (t[2] or ""):gmatch("[^,]+") do
        local p = split(item, ":")
        local name, resetAt, hidden, ts = p[1], n36(p[2]), p[3] == "1", n36(p[4])
        if name and name ~= "" and not QM:IsMe(name) then
            local prof = QM.S.profiles[name] or {}
            if ts >= (prof.t or 0) then
                prof.hidden = hidden or nil
                prof.resetAt = resetAt > 0 and resetAt or prof.resetAt
                prof.t = ts
                QM.S.profiles[name] = prof
            end
        end
    end
    QM:Changed()
end

function H.P(sender, t)
    local prof = QM.S.profiles[sender] or {}
    prof.role = t[2] == "HEAL" and "HEAL" or "DPS"
    prof.groups, prof.pops, prof.tips, prof.tipTrades = tonumber(t[3]) or 0, tonumber(t[4]) or 0, tonumber(t[5]) or 0, tonumber(t[6]) or 0
    prof.hidden = t[7] == "1" or nil
    local resetAt = n36(t[8])
    prof.resetAt = resetAt > 0 and resetAt or nil
    prof.level = tonumber(t[9]) or prof.level
    prof.class = QM.CLASSES[tonumber(t[10]) or 0] or prof.class
    if t[11] then prof.ach = n36(t[11]) end
    if t[12] then prof.bestStreak = tonumber(t[12]) end
    prof.t = QM:Now()
    prof.addon = true
    QM.S.profiles[sender] = prof
    -- A hidden profile hides its gear too.
    if prof.hidden and QM.S.gear and QM.S.gear[sender] and QM.S.gear[sender].src == "addon" then QM.S.gear[sender] = nil end
    QM:Changed()
end

function H.PG(sender)
    QM:StatsSend(profileMsg(), sender)
    QM:BroadcastGear(sender)
end

function H.E(sender, t)
    if not QM.ReceiveGear then return end
    QM:ReceiveGear(sender, n36(t[2]), tonumber(t[3]) or 0, tonumber(t[4]) or 0, t[5], tonumber(t[6]), tonumber(t[7]))
end

function H.V(sender, t)
    local queuer, v = t[2], tonumber(t[3]) or 0
    if not queuer or queuer == "" or v == 0 then return end
    queuer = QM:FullName(queuer)
    QM.S.ratings[queuer] = QM.S.ratings[queuer] or {}
    QM.S.ratings[queuer][sender] = { v = v > 0 and 1 or -1, t = QM:Now() }
    if QM:IsMe(queuer) and QM.UpdateAchievements then QM:UpdateAchievements(true) end
    QM:Changed()
end

function H.VL(sender, t)
    for item in (t[2] or ""):gmatch("[^,]+") do
        local p = split(item, ":")
        local queuer, rater, v, ts = p[1], p[2], tonumber(p[3]) or 0, n36(p[4])
        if queuer and rater and v ~= 0 then
            QM.S.ratings[queuer] = QM.S.ratings[queuer] or {}
            local cur = QM.S.ratings[queuer][rater]
            if not cur or (cur.t or 0) < ts then
                QM.S.ratings[queuer][rater] = { v = v > 0 and 1 or -1, t = ts }
            end
        end
    end
end

function QM:HandleStats(msg, sender, via)
    if not msg or not sender or not self.S then return end
    sender = self:FullName(sender)
    if self:IsMe(sender) then return end
    local t = split(msg, SEP)
    local fn = H[t[1]]
    if fn then fn(sender, t, via) end
end

function QM:InitSync()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(self.STATS_PREFIX)
    end
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_ADDON")
    f:SetScript("OnEvent", QM.Safe("sync", function(_, _, prefix, msg, chatType, sender)
        if prefix == QM.STATS_PREFIX then QM:HandleStats(msg, sender, chatType) end
    end))
end

-- Called once the hidden channel is up.
function QM:StartStatsSync()
    if self.statsSyncStarted then return end
    self.statsSyncStarted = true
    C_Timer.After(30, function() QM:RequestSync() end)
    -- Offer my recent matches that nobody has vouched for yet, newest first, so a
    -- teammate who came online later (or updated Que Me) can still verify them.
    C_Timer.After(45, function()
        local list = {}
        for fp, m in pairs(QM.S.matches) do
            if m.mine and m.complete and not m.ok and QM:Now() - (m.t or 0) < 3 * 86400 then
                list[#list + 1] = { fp = fp, t = m.t or 0 }
            end
        end
        table.sort(list, function(a, b) return a.t > b.t end)
        for i = 1, math.min(5, #list) do
            local m = QM.S.matches[list[i].fp]
            m.fullFrom = nil
            QM:ShareMatch(list[i].fp)
        end
    end)
    C_Timer.After(40, function() QM:BroadcastProfile(); QM:BroadcastGear() end)
    QM.Ticker(1200, "sync", function()
        QM:PruneStats()
        if QM.PruneGear then QM:PruneGear() end
        QM:CheckWeekRollover()
        QM:BroadcastProfile()
    end)
end
