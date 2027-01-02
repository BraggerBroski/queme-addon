-- Que Me: core state, saved settings, events and helpers.
local ADDON, ns = ...

local QM = CreateFrame("Frame")
ns.QM = QM
_G.QueMe = QM

-- The packager fills in the version; an unpackaged copy shows "dev build".
do
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = getMeta and getMeta(ADDON, "Version")
    if not v or v == "" or v:find("project%-version") then v = "dev build" end
    QM.version = (v:gsub("^v", ""))   -- release tags already start with "v"
end
QM.PREFIX = "QueMe"
QM.CHANNEL = "QueMeNet"
QM.TEXT_TAG = "QM1:"            -- plain-text fallback tag on the private channel

QM.HOST_TTL = 240               -- addon listings expire after 4 minutes without a refresh
QM.SEEK_TTL = 300
QM.EXTERNAL_TTL = 600           -- Group Finder / chat listings expire after 10 minutes

QM.listings = {}                -- queuers I can join: key -> entry
QM.players = {}                 -- (as queuer) players who want a queue: name -> entry
QM.applied = {}                 -- (as que me) hosts I applied to: name -> { time, status }

local defaults = {
    role = "DPS",               -- "HEAL" or "DPS"
    seekBGs = 15,               -- bitmask of BGs I want
    seekNote = "",
    hostBGs = 1,
    hostMax = 5,
    hostTip = 0,                -- gold
    hostNote = "",
    autoAccept = true,
    showAllBrackets = false,
    scanChat = true,
    scanGroupFinder = true,
    allLanguages = true,
    sound = true,
    raidWarnings = true,        -- show alerts as a raid warning in the middle of the screen
    autoSearch = true,          -- search the Group Finder when opening Find a Queuer / Be the Queuer
    shareLine = true,           -- "Sent with Que Me" line on whispers to players without the addon
    inviteMsg = "",             -- my own invite whisper; empty means the short default
    minimap = { angle = 200, hide = false },
    hideProfile = false,
    minWitnesses = 2,           -- Que Me players who must report the same scoreboard
    minRatioGames = 5,          -- games needed to rank on Win ratio
    board = { stat = "dmg", role = "ALL", class = "ALL", bg = "ALL", bracket = "MINE" },
    -- Battleground tools
    bgTimers = true,            -- base capture countdowns and flag carriers
    bgPredict = true,           -- who wins, when, and bases needed
    bgQueuePop = true,          -- time left to enter a popped queue
    bgEnemies = true,           -- enemy frames
    enemies10 = true,           -- ...by team size: Warsong Gulch,
    enemies15 = true,           -- Arathi Basin and Darkspear Islands,
    enemies40 = true,           -- and Alterac Valley
    enemyTargets = true,        -- how many of my team target each enemy
    enemyHealers = true,        -- healer marks
    enemyPerCol = 15,
    bgLocked = false,
    syncBG = "WSG",             -- synced queue: battleground and how close two pops must be
    syncWindow = 3,
    bgPos = {},
    bgSetup = { auto = false },
    tabPlayersOnly = false,     -- Tab skips pets and totems in battlegrounds
}

-- During a match the game hides some numbers (scoreboard damage, enemy health)
-- as "secret" values: addons may pass them to the game's widgets but not compare
-- or do maths on them. QM:Plain gives nil for those.
function QM.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) and true or false
end
function QM.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Truthiness of a value the game may hide: hidden counts as false.
function QM.Yes(v)
    if issecretvalue and issecretvalue(v) then return false end
    return v and true or false
end

local band, bor = bit.band, bit.bor
QM.band, QM.bor = band, bor

------------------------------------------------------------------------
-- Error guard
--
-- Event handlers, timers and hooks run through QM.Safe, so one bad value from
-- the game (a hidden "secret" number in a battleground, a unit that vanished)
-- can't break the rest of Que Me or spam error popups every quarter second.
-- Each distinct error is kept (with a count and stack) for /qm errors, and
-- Que Me says so once in chat.
------------------------------------------------------------------------
QM.errors = {}
local errorIndex = {}
local MAX_ERRORS = 20

local function recordError(label, err)
    err = tostring(err)
    local key = label .. "|" .. err
    local e = errorIndex[key]
    if e then e.count = e.count + 1; return end
    if #QM.errors >= MAX_ERRORS then return end
    e = { label = label, msg = err, count = 1, t = time and time() or 0,
        stack = debugstack and debugstack(3, 8, 0) or "" }
    errorIndex[key] = e
    QM.errors[#QM.errors + 1] = e
    if not QM.errorNoticeShown and DEFAULT_CHAT_FRAME then
        QM.errorNoticeShown = true
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffQue Me:|r |cffff8040Something went wrong (" .. label ..
            "). Que Me keeps working; type /qm errors to see the details for a bug report.|r")
    end
end
QM.RecordError = recordError

-- QM.handlerDepth > 0 while an event, timer or hook runs: never a click, so
-- nothing protected (channel text) may be sent from there.
QM.handlerDepth = 0
function QM.Safe(label, fn)
    local function handler(err) recordError(label, err); return err end
    return function(...)
        local n, args = select("#", ...), { ... }
        QM.handlerDepth = QM.handlerDepth + 1
        local ok, a, b, c, d = xpcall(function() return fn(unpack(args, 1, n)) end, handler)
        QM.handlerDepth = QM.handlerDepth - 1
        if ok then return a, b, c, d end
    end
end

-- True only when this code runs from a click or a typed command.
function QM:InClick(fromClick)
    return fromClick and self.handlerDepth == 0 and true or false
end

-- WoW Forever allows one protected action (Group Finder search, channel text)
-- per click. Claim it before making one; a second claim in the same frame is refused.
function QM:ClaimProtected()
    local t = GetTime and GetTime() or 0
    if self.protectedAt == t then return false end
    self.protectedAt = t
    return true
end

-- C_Timer.After / NewTicker with the guard.
function QM.After(delay, label, fn)
    return C_Timer.After(delay, QM.Safe(label, fn))
end
function QM.Ticker(delay, label, fn)
    return C_Timer.NewTicker(delay, QM.Safe(label, fn))
end

function QM:PrintErrors()
    if #self.errors == 0 then self:Print("No errors this session.") return end
    self:Print(#self.errors .. " error(s) this session (Que Me v" .. self.version .. "):")
    for i, e in ipairs(self.errors) do
        DEFAULT_CHAT_FRAME:AddMessage(string.format("|cffff8040%d. [%s] x%d|r %s", i, e.label, e.count, e.msg))
        local first = e.stack and e.stack:match("^[^\n]+")
        if first and first ~= "" then DEFAULT_CHAT_FRAME:AddMessage("   |cff888888" .. first .. "|r") end
    end
end

------------------------------------------------------------------------
-- Versions: "0.6.2", "v0.7.0-beta" -> comparable list; nil for dev builds.
------------------------------------------------------------------------
function QM.ParseVersion(v)
    if type(v) ~= "string" then return nil end
    local a, b, c = v:match("^v?(%d+)%.(%d+)%.?(%d*)")
    if not a then return nil end
    return { tonumber(a), tonumber(b), tonumber(c) or 0 }
end

-- 1 when a is newer than b, -1 when older, 0 when equal or either is unknown.
function QM.CompareVersions(a, b)
    local x, y = QM.ParseVersion(a), QM.ParseVersion(b)
    if not x or not y then return 0 end
    for i = 1, 3 do
        if x[i] ~= y[i] then return x[i] > y[i] and 1 or -1 end
    end
    return 0
end

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
function QM:Print(...)
    local msg = strjoin(" ", tostringall(...))
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffQue Me:|r " .. msg)
end

function QM:Notify(msg)
    self:Print(msg)
    if self.db and self.db.sound then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960, "Master")
        if FlashClientIcon then pcall(FlashClientIcon) end
    end
    if self.db and self.db.raidWarnings == false then return end
    if RaidNotice_AddMessage and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, "Que Me: " .. msg, ChatTypeInfo["RAID_WARNING"])
    end
end

------------------------------------------------------------------------
-- Names
--
-- WoW Forever characters have a first name and a surname ("Bragger Broski"),
-- and no realm in their name. There, UnitName returns (first, surname) where
-- other versions return (name, realm), and chat and addon senders arrive as
-- "First Surname". Elsewhere names are "Name-Realm" as usual.
------------------------------------------------------------------------
local function trim(s) return (s or ""):match("^%s*(.-)%s*$") end
local function squash(s) return (s or ""):gsub("[%s%-']", ""):lower() end

-- The game's own realm name, or "" when there isn't one (WoW Forever has none).
local function realmName()
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if (not r or r == "") and GetRealmName then r = GetRealmName() end
    return r or ""
end

-- First name and surname of a unit on Forever. The game hands the surname back
-- in different places depending on the call, so look at all of them.
local function surnameParts(unit)
    local P = QM.Plain
    unit = P(unit)
    if not unit then return nil end
    local full = GetUnitName and P(GetUnitName(unit, false))
    if type(full) == "string" and full:find(" ", 1, true) then
        return full:match("^(%S+)%s+(.+)$")
    end
    local first, second = UnitName(unit)
    first, second = P(first), P(second)
    if second and second ~= "" then return first, second end
    if UnitFullName then
        local f2, s2 = UnitFullName(unit)
        f2, s2 = P(f2), P(s2)
        if s2 and s2 ~= "" and squash(s2) ~= squash(realmName()) then return f2 or first, s2 end
    end
    return first, nil
end

-- True on WoW Forever, where names are "First Surname" and there are no realms.
function QM:Surnames()
    if self.surnameMode == nil then
        local toc = GetBuildInfo and select(4, GetBuildInfo())
        if toc and toc >= 16000 and toc < 20000 then
            self.surnameMode = true            -- the Forever client (1.60.x)
        else
            local _, surname = surnameParts("player")
            self.surnameMode = surname ~= nil
        end
    end
    return self.surnameMode
end

-- The full name of a unit: "First Surname" on Forever, "Name-Realm" elsewhere.
function QM:UnitFullName(unit)
    if self:Surnames() then
        local first, surname = surnameParts(unit)
        if not first or first == "" then return nil end
        return surname and (first .. " " .. surname) or first
    end
    unit = self.Plain(unit)
    if not unit then return nil end
    local n, realm = UnitName(unit)
    n, realm = self.Plain(n), self.Plain(realm)
    if not n or n == "" then return nil end
    if realm and realm ~= "" then return n .. "-" .. realm end
    return self:FullName(n)
end

-- My full name, as other players and the network see it.
function QM:MyName()
    if not self.myName then
        if self:Surnames() then
            local first, surname = surnameParts("player")
            if not surname then return first end   -- not loaded yet: don't cache a half name
            self.myName = first .. " " .. surname
        else
            local name, realm = UnitFullName("player")
            name = name or UnitName("player")
            realm = realm and realm ~= "" and realm or realmName()
            self.myName = realm ~= "" and (name .. "-" .. realm) or name
        end
    end
    return self.myName
end

local function myRealm() return realmName() end

-- The one form of a name Que Me stores and sends: "First Surname" on Forever,
-- "Name-Realm" elsewhere.
function QM:FullName(name)
    if not name then return name end
    name = trim(name)
    if name == "" then return name end
    if self:Surnames() then
        -- No realms on Forever, so a name never ends in "-Something". Older
        -- versions of Que Me added the surname or a realm that way: drop it.
        local first, surname = surnameParts("player")
        local base, suffix = name:match("^(.-)%-([^%-]+)$")
        if base and base ~= "" then
            local s = squash(suffix)
            if base:find(" ", 1, true) or s == squash(surname) or s == squash(realmName()) then
                name = base
            end
        end
        if name == first and surname then return first .. " " .. surname end
        return name
    end
    -- A name with a space is never "Name" + realm; leave it alone.
    if name:find("-", 1, true) or name:find(" ", 1, true) then return name end
    local r = myRealm()
    if r ~= "" then return name .. "-" .. r end
    return name
end

-- Name for display: drop the realm when it's my own realm.
function QM:Short(name)
    if not name then return "?" end
    name = self:FullName(name)
    if self:Surnames() then return name end
    local base, realm = name:match("^([^%-]+)%-(.+)$")
    if not base then return name end
    if squash(realm) == squash(myRealm()) then return base end
    if Ambiguate then return Ambiguate(name, "none") end
    return name
end

-- The name to whisper or invite.
function QM:Target(name)
    if self:Surnames() then return self:FullName(name) end
    return self:Short(name)
end

function QM:IsMe(name)
    if not name then return false end
    return squash(self:FullName(name)) == squash(self:MyName())
end

-- Capitalise each word of a typed name ("bragger broski" -> "Bragger Broski").
function QM:TypedName(text)
    text = trim(text)
    return (text:gsub("(%S)(%S*)", function(a, b) return a:upper() .. b end))
end

function QM:Bracket(level)
    level = tonumber(level) or UnitLevel("player")
    if level >= 60 then return 60 end
    if level < 10 then return 0 end
    return math.floor(level / 10) * 10
end

function QM:BracketText(b)
    b = tonumber(b) or 0
    if b == 60 then return "60" end
    if b == 0 then return "<10" end
    return b .. "-" .. (b + 9)
end

function QM:BGText(mask, short)
    local out = {}
    for _, bg in ipairs(ns.BGS) do
        if band(mask or 0, bg.bit) ~= 0 then out[#out + 1] = short and bg.key or bg.name end
    end
    if #out == 0 then return short and "Any" or "Any battleground" end
    if #out == #ns.BGS then return short and "All" or "All battlegrounds" end
    return table.concat(out, short and "/" or ", ")
end

function QM:ClassColor(classFile, text)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, text) end
    return text
end

-- Class icon as inline text, so a list cell can show it before a name.
function QM:ClassIcon(classFile, size)
    local t = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
    if not t then return "" end
    size = size or 14
    return string.format("|TInterface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes:%d:%d:0:0:256:256:%d:%d:%d:%d|t ",
        size, size, t[1] * 256, t[2] * 256, t[3] * 256, t[4] * 256)
end

-- Icon plus class-colored name; plain name when the class isn't known.
function QM:ClassLabel(classFile, text)
    return self:ClassIcon(classFile) .. self:ClassColor(classFile, text)
end

function QM:Money(gold)
    gold = tonumber(gold) or 0
    if gold <= 0 then return "none" end
    return gold .. "g"
end

function QM:Clean(s, maxLen)
    s = tostring(s or "")
    s = s:gsub("[~|\r\n\t]", " ")
    if maxLen and #s > maxLen then s = s:sub(1, maxLen) end
    return s
end

function QM:GroupSize()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n == 0 then n = 1 end
    return n
end

function QM:Invite(name)
    -- Remember who I picked, so a tip they trade me counts toward my reputation.
    if self.S and name then self.S.picked[self:FullName(name)] = self.Now and self:Now() or time() end
    local target = self:Target(name)
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        C_PartyInfo.InviteUnit(target)
    elseif InviteUnit then
        InviteUnit(target)
    end
end

function QM:ConvertToRaidIfNeeded()
    if IsInRaid and IsInRaid() then return end
    if (self.db.hostMax or 5) > 5 and self:GroupSize() >= 5 then
        if C_PartyInfo and C_PartyInfo.ConvertToRaid then pcall(C_PartyInfo.ConvertToRaid)
        elseif ConvertToRaid then pcall(ConvertToRaid) end
    end
end

------------------------------------------------------------------------
-- State changes the UI listens for
------------------------------------------------------------------------
function QM:Changed()
    if self.RefreshUI then self:RefreshUI() end
end

function QM:Expire()
    local now = time()
    local changed = false
    for key, e in pairs(self.listings) do
        local ttl = e.source == "addon" and self.HOST_TTL or self.EXTERNAL_TTL
        if now - (e.time or 0) > ttl then self.listings[key] = nil; changed = true end
    end
    for key, p in pairs(self.players) do
        if p.status == "invited" then
            -- Already in my group (the roster can change while no one is watching),
            -- or the invite ran out without an answer.
            if self:InMyGroup(key) then p.status = "joined"; changed = true
            elseif now - (p.invitedAt or p.time or 0) > self.INVITE_TTL then self:InviteFailed(p, "noanswer"); changed = true end
        elseif now - (p.time or 0) > self.SEEK_TTL then self.players[key] = nil; changed = true end
    end
    if changed then self:Changed() end
end

------------------------------------------------------------------------
-- Invites I sent: pending until they join, and cleared when they can't.
------------------------------------------------------------------------
QM.INVITE_TTL = 150   -- a group invite times out after two minutes

function QM:InMyGroup(name)
    local short = self:Short(name)
    return self.Yes(UnitInParty and UnitInParty(short)) or self.Yes(UnitInRaid and UnitInRaid(short))
end

function QM:MarkInvited(p)
    if p.status ~= "invited" and p.status ~= "joined" then p.before = p.status end
    p.status = "invited"
    p.inviteNote = nil
    p.time = time()
    p.invitedAt = time()
end

-- The invite didn't land: put them back where they were, with a note why.
function QM:InviteFailed(p, why)
    p.status = (p.before ~= "invited" and p.before ~= "joined" and p.before) or "available"
    p.before = nil
    p.invitedAt = nil
    p.inviteNote = why
    p.time = time()
end

-- Who a system message is about, from my invited players. The game names
-- them short ("Ann" or "Ann Lee"), or with a realm.
function QM:FindInvited(who)
    if not who or who == "" then return end
    local base = who:gsub("%-.*$", "")
    for key, p in pairs(self.players) do
        if p.status == "invited" then
            local short = self:Short(key)
            if short == who or short == base or key == who or key:gsub("%-.*$", "") == base then return key, p end
        end
    end
end

-- The game's own invite errors, in the client's language: "%s is already in a group." etc.
local INVITE_ERRORS = {
    { "ERR_ALREADY_IN_GROUP_S", "busy" },
    { "ERR_DECLINE_GROUP_S", "declined" },
    { "ERR_BAD_PLAYER_NAME_S", "offline" },
    { "ERR_IGNORING_YOU_S", "declined" },
}
local inviteErrorPatterns
local function toPattern(fmt)
    -- Escape magic characters, then turn the escaped %s (or %1$s) into a capture.
    local pat = fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    pat = pat:gsub("%%%%%d?%%?%$?s", "(.-)")
    return "^" .. pat .. "$"
end
function QM:InviteErrorFor(msg)
    if not inviteErrorPatterns then
        inviteErrorPatterns = {}
        for _, e in ipairs(INVITE_ERRORS) do
            local fmt = _G[e[1]]
            if type(fmt) == "string" and fmt:find("%%%d?%$?s") then
                inviteErrorPatterns[#inviteErrorPatterns + 1] = { toPattern(fmt), e[2] }
            end
        end
    end
    for _, e in ipairs(inviteErrorPatterns) do
        local who = msg:match(e[1])
        if who then return who, e[2] end
    end
end

------------------------------------------------------------------------
-- Hosting (Queuer) and signing up (Que Me)
------------------------------------------------------------------------
-- fromClick: true only when called straight from a button press. The plain-chat
-- fallback is a protected action the game blocks anywhere else (a timer, an event).
function QM:StartHosting(fromClick)
    self.hosting = true
    self.groupCounted = nil
    self.unlistedFull = nil
    self.seeking = false
    self:BroadcastListing(fromClick)
    self:Print(string.format("You are now a Queuer for %s (%s), up to %d people, tip %s.",
        self:BGText(self.db.hostBGs), self:BracketText(self:Bracket()), self.db.hostMax, self:Money(self.db.hostTip)))
    self:Changed()
end

function QM:StopHosting()
    if self.hosting then self:Broadcast("UNLIST", true) end
    self.hosting = false
    self.db.hostingAt = nil
    self.unlistedFull = nil
    -- Keep the players who are still waiting, so the list stays useful; drop
    -- the ones who asked or were invited, since that was for this group.
    for key, p in pairs(self.players) do
        if p.applied or p.status == "applied" or p.status == "invited" or p.status == "joined" then
            self.players[key] = nil
        end
    end
    self:Changed()
end

function QM:StartSeeking()
    self.seeking = true
    if self.hosting then self:StopHosting() end
    self:BroadcastSeek(true)
    self:Broadcast(self:Encode("REQ", UnitFactionGroup("player"), self:Bracket()), true)
    self:Print(string.format("Signed up as Que Me (%s) for %s.", self.db.role == "HEAL" and "Healer" or "DPS", self:BGText(self.db.seekBGs)))
    self:Changed()
end

function QM:StopSeeking()
    if self.seeking then self:Broadcast("UNSEEK", true) end
    self.seeking = false
    for host in pairs(self.applied) do self:Whisper(host, "WITHDRAW") end
    wipe(self.applied)
    self:Changed()
end

function QM:Refresh(quiet)
    self.lastRefresh = time()
    -- Search first: a click allows only one protected call on WoW Forever, and
    -- the text-mode channel fallback below is one too.
    if self.db.scanGroupFinder and self.ScanGroupFinder then self:ScanGroupFinder(quiet) end
    self:Broadcast(self:Encode("REQ", UnitFactionGroup("player"), self:Bracket()), not quiet)
end

-- The game only lets an addon search the Group Finder right after a click or a
-- key press, so it can't search in the background. Instead Que Me searches
-- quietly whenever you open or click around Find a Queuer / Be the Queuer,
-- at most once every AUTO_REFRESH seconds.
QM.AUTO_REFRESH = 30
function QM:AutoRefresh()
    if not self.db or not self.db.autoSearch then return end
    -- Only a search that went out counts: if the Group Finder wasn't ready
    -- (no battleground category yet), try again on the next click.
    if self.lastScan and time() - self.lastScan < self.AUTO_REFRESH then return end
    if self.lastRefresh and time() - self.lastRefresh < 5 then return end
    -- Don't replace a search the user is looking at in the Group Finder window.
    -- IsVisible, not IsShown: the browse pane keeps its shown flag while its
    -- window is closed.
    for _, n in ipairs({ "LFGParentFrame", "LFGListFrame", "PVEFrame" }) do
        local f = _G[n]
        if f and f.IsVisible and f:IsVisible() then return end
    end
    self:Refresh(true)
end

-- Que Me player asks a queuer for a spot.
function QM:Apply(entry)
    if entry.source == "addon" then
        self.applied[entry.name] = { time = time(), status = "pending" }
        local _, classFile = UnitClass("player")
        local spec, points = self:MySpec()
        self:Whisper(entry.name, self:Encode("APPLY", self.db.role, self.db.seekBGs, UnitLevel("player"), classFile,
            self:Clean(self.db.seekNote, 60), spec or "", points or ""))
        self:Print("Asked " .. self:Short(entry.name) .. " for a queue spot.")
    else
        -- Not an addon user: send a normal whisper (button click, so it is allowed).
        local msg = string.format("Hi! Can you queue me for %s? I'm a level %d %s %s.%s",
            entry.bgs and entry.bgs ~= 0 and self:BGText(entry.bgs) or "BGs", UnitLevel("player"),
            self.db.role == "HEAL" and "healer" or "DPS", (UnitClass("player")),
            entry.tip and entry.tip > 0 and (" Happy to tip " .. entry.tip .. "g.") or "")
        SendChatMessage(self:WithGetLine(msg), "WHISPER", nil, self:Target(entry.name))
        self.applied[entry.name] = { time = time(), status = "whispered" }
    end
    self:Changed()
end

-- Queuer picks a player.
function QM:AcceptPlayer(name)
    local p = self.players[name]
    if not p then return end
    if self:GroupSize() >= (self.db.hostMax or 5) then
        self:Print("Your group is already at the max you set (" .. self.db.hostMax .. ").")
        return
    end
    self:MarkInvited(p)
    self:Whisper(name, self:Encode("ACCEPT", self.db.hostTip or 0, self:BGText(self.db.hostBGs, true)))
    self:ConvertToRaidIfNeeded()
    self:Invite(name)
    self:Changed()
end

function QM:DeclinePlayer(name)
    local p = self.players[name]
    if not p then return end
    if p.applied then self:Whisper(name, "DECLINE") end
    self.players[name] = nil
    self:Changed()
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local events = {}

function events:ADDON_LOADED(name)
    if name ~= ADDON then return end
    QueMeDB = QueMeDB or {}
    for k, v in pairs(defaults) do
        if QueMeDB[k] == nil then QueMeDB[k] = type(v) == "table" and CopyTable(v) or v end
    end
    QM.db = QueMeDB
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(QM.PREFIX)
    end
    if QM.InitStats then QM:InitStats() end
    if QM.InitHistory then QM:InitHistory() end
    if QM.InitGroup then QM:InitGroup() end
    if QM.InitSync then QM:InitSync() end
    if QM.InitGear then QM:InitGear() end
    if QM.InitComm then QM:InitComm() end
    if QM.InitProfileUI then QM:InitProfileUI() end
    if QM.InitScanner then QM:InitScanner() end
    if QM.InitUI then QM:InitUI() end
end

function events:PLAYER_ENTERING_WORLD()
    -- Join our private channel a little later so General/Trade keep their numbers.
    QM.After(10, "join network", function() QM:JoinNetwork() end)
    if QM.MaybeShowWelcome then QM.After(6, "welcome", function() QM:MaybeShowWelcome() end) end
    if QM.SendVersion then QM.After(12, "version", function() QM:SendVersion() end) end
end

function events:GROUP_ROSTER_UPDATE()
    -- Players who made it into the group are no longer "waiting", whether or not
    -- I've pressed Start queuing yet.
    local joined = false
    for name, p in pairs(QM.players) do
        if p.status == "invited" and QM:InMyGroup(name) then
            p.status = "joined"
            joined = true
            if QM.hosting and QM.CountGroupFormed then QM:CountGroupFormed() end
        end
    end
    if joined and not QM.hosting then QM:Changed() end
    if QM.hosting then
        if QM.lastRosterBroadcast == nil or GetTime() - QM.lastRosterBroadcast > 5 then
            QM.lastRosterBroadcast = GetTime()
            QM:BroadcastListing(false)
        end
        QM:Changed()
    end
end

-- "Ann is already in a group.", "Ann declines your group invitation." and the
-- like: that invite is over, so stop showing them as on their way.
function events:CHAT_MSG_SYSTEM(msg)
    if type(msg) ~= "string" or QM.IsSecret(msg) or not QM.players then return end
    local who, why = QM:InviteErrorFor(msg)
    if not who then return end
    local key, p = QM:FindInvited(who)
    if not p then return end
    if QM:InMyGroup(key) then p.status = "joined" else QM:InviteFailed(p, why) end
    QM:Changed()
end

function events:PARTY_INVITE_REQUEST(inviter)
    if not QM.db.autoAccept or not inviter then return end
    for host, a in pairs(QM.applied) do
        if QM:Short(host) == QM:Short(inviter) and a.status == "accepted" then
            AcceptGroup()
            StaticPopup_Hide("PARTY_INVITE")
            QM:Print("Joined " .. QM:Short(host) .. "'s queue group.")
            a.status = "joined"
            QM:Changed()
            return
        end
    end
end

function events:UPDATE_BATTLEFIELD_STATUS()
    if not QM.hosting or not GetBattlefieldStatus then return end
    local maxId = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or (MAX_BATTLEFIELD_QUEUES or 3)
    -- Tell the group once per queue: when a slot turns "queued", not on every
    -- status update while it stays queued (two queues used to take turns and
    -- send it again and again).
    QM.queuedSlots = QM.queuedSlots or {}
    for i = 1, maxId do
        local status, mapName = GetBattlefieldStatus(i)
        status, mapName = QM.Plain(status), QM.Plain(mapName)
        if status == "queued" then
            if not QM.queuedSlots[i] then
                QM.queuedSlots[i] = mapName or true
                if IsInGroup() then
                    QM:SendAddon(QM:Encode("QUEUED", QM:Clean(mapName or "", 40)), IsInRaid() and "RAID" or "PARTY")
                end
            end
        elseif status ~= nil then
            QM.queuedSlots[i] = nil
        end
    end
end

QM:SetScript("OnEvent", QM.Safe("core events", function(self, event, ...)
    if events[event] then events[event](self, ...) end
    if self.OnEventExtra then self:OnEventExtra(event, ...) end
end))
for event in pairs(events) do QM:RegisterEvent(event) end
QM.events = events

-- Heartbeat: refresh listing / sign-up and expire old entries.
QM.Ticker(15, "heartbeat", function()
    if not QM.db then return end
    QM.tick = (QM.tick or 0) + 1
    if QM.hosting and QM.tick % 4 == 0 then QM:BroadcastListing(false) end
    if QM.seeking and QM.tick % 6 == 0 then QM:BroadcastSeek(false) end
    QM:Expire()
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
SLASH_QUEME1 = "/queme"
SLASH_QUEME2 = "/qm"
SlashCmdList.QUEME = function(msg)
    local raw = (msg or ""):match("^%s*(.-)%s*$")
    msg = raw:lower()
    if msg == "host" or msg == "queuer" then
        QM:ShowUI("host")
    elseif msg == "find" or msg == "join" then
        QM:ShowUI("find")
    elseif msg == "stop" then
        QM:StopHosting(); QM:StopSeeking(); QM:Print("Stopped.")
    elseif msg == "scan" then
        QM:ScanGroupFinder()
    elseif msg == "status" then
        QM:Print(string.format("Network: %s. Hosting: %s. Signed up: %s. Listings: %d.",
            QM:NetworkStatus(), tostring(QM.hosting or false), tostring(QM.seeking or false), QM:CountListings()))
    elseif msg == "stats" then
        QM:PrintStatsStatus()
    elseif msg == "history" then
        QM:ShowUI("history")
    elseif msg == "group" then
        QM:ShowUI("group")
    elseif msg == "sync" or msg:match("^sync%s") then
        QM.Premade:Command(raw:sub(5))
    elseif msg == "bg" or msg == "tools" then
        QM:ShowUI("bgtools")
    elseif msg == "bgtest" or msg == "move" then
        QM:ToggleBGPreview()
    elseif msg == "bgsetup" then
        QM:ApplyBGSetup()
    elseif msg == "bgrestore" then
        QM:RestoreBGSetup()
    elseif msg == "rate" then
        QM:ShowRatePrompt()
    elseif msg == "board" or msg == "leaderboard" then
        QM:ShowUI("board")
    elseif msg:match("^profile") then
        local name = raw:match("^%S+%s+(.+)$")
        if name then
            name = QM:TypedName(name)
        elseif UnitIsPlayer("target") then
            name = QM:UnitFullName("target")
        else
            name = QM:MyName()
        end
        QM:ShowProfile(name)
    elseif msg == "guild" then
        QM:TellGuild()
    elseif msg:match("^invitemsg") then
        local text = raw:match("^%S+%s+(.+)$")
        if text then QM:SetInviteMessage(text); QM:Changed() end
        QM:Print("Invite message: " .. (QM:InviteWhisperText() or "(none: invites go out without a whisper)"))
        if not text then QM:Print("Change it with /qm invitemsg <text>, or /qm invitemsg reset. {bg} and {tip} are filled in.") end
    elseif msg == "bgdebug" then
        if QM.BT then QM.BT:DebugNodes() end
    elseif msg == "errors" or msg == "error" then
        QM:PrintErrors()
    elseif msg == "welcome" or msg == "help" then
        QM:ShowWelcome()
    elseif msg == "version" then
        QM:PrintVersions()
    elseif msg == "minimap" then
        QM.db.minimap.hide = not QM.db.minimap.hide
        if QM.UpdateMinimapButton then QM:UpdateMinimapButton() end
    else
        QM:ToggleUI()
    end
end

------------------------------------------------------------------------
-- Listing my queue group in the Group Finder.
-- The game only lets its own Group Finder window create listings (an addon calling
-- C_LFGList.CreateListing, or typing into its description box, is blocked), so
-- Que Me writes the description for you to paste and shows when you're listed.
------------------------------------------------------------------------
function QM:GroupFinderText()
    local db = self.db
    local cur, max = self:GroupSize(), db.hostMax or 5
    local need = math.max(0, max - cur)
    local bgs = self:BGText(db.hostBGs, true)
    if bgs == "All" or bgs == "Any" then bgs = "any BG" end
    local text = string.format("Queuing %s (lvl %s) at the battlemaster, %d/%d, need %d more",
        bgs, self:BracketText(self:Bracket()), cur, max, need)
    if (db.hostTip or 0) > 0 then text = text .. " (tip " .. db.hostTip .. "g)" end
    return text .. ". Whisper me, or sign up with the Que Me addon!"
end

-- A short line to type into the Group Finder description (the game blocks pasting there).
function QM:GroupFinderShortText()
    local db = self.db
    local need = math.max(0, (db.hostMax or 5) - self:GroupSize())
    local bgs = self:BGText(db.hostBGs, true)
    if bgs == "All" or bgs == "Any" then bgs = "any BG" end
    local text = "Que Me queuer: " .. bgs .. ", need " .. need
    if (db.hostTip or 0) > 0 then text = text .. ", tip " .. db.hostTip .. "g" end
    return text
end

function QM:IsListedInGroupFinder()
    if not (C_LFGList and C_LFGList.HasActiveEntryInfo) then return false end
    local ok, listed = pcall(C_LFGList.HasActiveEntryInfo)
    return ok and listed and true or false
end

function QM:CountListings()
    local n = 0
    for _ in pairs(self.listings) do n = n + 1 end
    return n
end
