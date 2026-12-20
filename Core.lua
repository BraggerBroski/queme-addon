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
    QM.version = v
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
    minimap = { angle = 200, hide = false },
    hideProfile = false,
    minWitnesses = 2,           -- Que Me players who must report the same scoreboard
    minRatioGames = 5,          -- games needed to rank on Win ratio
    board = { stat = "dmg", role = "ALL", class = "ALL", bg = "ALL", bracket = "MINE" },
}

local band, bor = bit.band, bit.bor
QM.band, QM.bor = band, bor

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
    end
    if FlashClientIcon then pcall(FlashClientIcon) end
    if RaidNotice_AddMessage and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, "Que Me: " .. msg, ChatTypeInfo["RAID_WARNING"])
    end
end

function QM:PlayerName()
    local name, realm = UnitFullName("player")
    realm = realm and realm ~= "" and realm or GetNormalizedRealmName and GetNormalizedRealmName() or ""
    return name, realm
end

-- Full "Name-Realm" so whispers reach the right person on a merged realm.
function QM:FullName(name)
    if not name or name == "" then return name end
    if name:find("-", 1, true) then return name end
    local _, realm = self:PlayerName()
    if realm and realm ~= "" then return name .. "-" .. realm end
    return name
end

function QM:Short(name)
    if not name then return "?" end
    if Ambiguate then return Ambiguate(name, "none") end
    return (name:gsub("%-.*$", ""))
end

function QM:IsMe(name)
    return self:Short(name) == UnitName("player") and (not name:find("-", 1, true) or self:FullName(UnitName("player")) == name)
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
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        C_PartyInfo.InviteUnit(name)
    elseif InviteUnit then
        InviteUnit(name)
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
        if p.status ~= "invited" and now - (p.time or 0) > self.SEEK_TTL then self.players[key] = nil; changed = true end
    end
    if changed then self:Changed() end
end

------------------------------------------------------------------------
-- Hosting (Queuer) and signing up (Que Me)
------------------------------------------------------------------------
function QM:StartHosting()
    self.hosting = true
    self.groupCounted = nil
    self.seeking = false
    self:BroadcastListing(true)
    self:Print(string.format("You are now a Queuer for %s (%s), up to %d people, tip %s.",
        self:BGText(self.db.hostBGs), self:BracketText(self:Bracket()), self.db.hostMax, self:Money(self.db.hostTip)))
    self:Changed()
end

function QM:StopHosting()
    if self.hosting then self:Broadcast("UNLIST", true) end
    self.hosting = false
    wipe(self.players)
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

function QM:Refresh()
    self:Broadcast(self:Encode("REQ", UnitFactionGroup("player"), self:Bracket()), true)
    if self.db.scanGroupFinder and self.ScanGroupFinder then self:ScanGroupFinder() end
end

-- Que Me player asks a queuer for a spot.
function QM:Apply(entry)
    if entry.source == "addon" then
        self.applied[entry.name] = { time = time(), status = "pending" }
        local _, classFile = UnitClass("player")
        self:Whisper(entry.name, self:Encode("APPLY", self.db.role, self.db.seekBGs, UnitLevel("player"), classFile,
            self:Clean(self.db.seekNote, 60)))
        self:Print("Asked " .. self:Short(entry.name) .. " for a queue spot.")
    else
        -- Not an addon user: send a normal whisper (button click, so it is allowed).
        local msg = string.format("Hi! Can you queue me for %s? I'm a level %d %s %s.%s",
            entry.bgs and entry.bgs ~= 0 and self:BGText(entry.bgs) or "BGs", UnitLevel("player"),
            self.db.role == "HEAL" and "healer" or "DPS", (UnitClass("player")),
            entry.tip and entry.tip > 0 and (" Happy to tip " .. entry.tip .. "g.") or "")
        SendChatMessage(msg, "WHISPER", nil, entry.name)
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
    p.status = "invited"
    p.time = time()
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
    if QM.InitSync then QM:InitSync() end
    if QM.InitGear then QM:InitGear() end
    if QM.InitComm then QM:InitComm() end
    if QM.InitProfileUI then QM:InitProfileUI() end
    if QM.InitScanner then QM:InitScanner() end
    if QM.InitUI then QM:InitUI() end
end

function events:PLAYER_ENTERING_WORLD()
    -- Join our private channel a little later so General/Trade keep their numbers.
    C_Timer.After(10, function() QM:JoinNetwork() end)
end

function events:GROUP_ROSTER_UPDATE()
    if QM.hosting then
        -- Players who made it into the group are no longer "waiting".
        for name, p in pairs(QM.players) do
            if p.status == "invited" and (UnitInParty(QM:Short(name)) or UnitInRaid(QM:Short(name))) then
                p.status = "joined"
                if QM.CountGroupFormed then QM:CountGroupFormed() end
            end
        end
        if QM.lastRosterBroadcast == nil or GetTime() - QM.lastRosterBroadcast > 5 then
            QM.lastRosterBroadcast = GetTime()
            QM:BroadcastListing(false)
        end
        QM:Changed()
    end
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
    for i = 1, maxId do
        local status, mapName = GetBattlefieldStatus(i)
        if status == "queued" and QM.lastQueued ~= mapName then
            QM.lastQueued = mapName
            if IsInGroup() then
                QM:SendAddon(QM:Encode("QUEUED", QM:Clean(mapName, 40)), IsInRaid() and "RAID" or "PARTY")
            end
        end
    end
end

QM:SetScript("OnEvent", function(self, event, ...)
    if events[event] then events[event](self, ...) end
    if self.OnEventExtra then self:OnEventExtra(event, ...) end
end)
for event in pairs(events) do QM:RegisterEvent(event) end
QM.events = events

-- Heartbeat: refresh listing / sign-up and expire old entries.
C_Timer.NewTicker(15, function()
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
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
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
    elseif msg == "board" or msg == "leaderboard" then
        QM:ShowUI("board")
    elseif msg:match("^profile") then
        local name = msg:match("^profile%s+(%S+)")
        if name then
            name = name:sub(1, 1):upper() .. name:sub(2)
        elseif UnitIsPlayer("target") then
            local n, r = UnitName("target")
            name = r and r ~= "" and (n .. "-" .. r) or n
        else
            name = UnitName("player")
        end
        QM:ShowProfile(name)
    elseif msg == "minimap" then
        QM.db.minimap.hide = not QM.db.minimap.hide
        if QM.UpdateMinimapButton then QM:UpdateMinimapButton() end
    else
        QM:ToggleUI()
    end
end

------------------------------------------------------------------------
-- Post my queue group to the LookingForGroup channel (queuers only).
-- The game only lets this happen from a click, so it's a button, with a cooldown.
------------------------------------------------------------------------
QM.LFG_COOLDOWN = 90
local LFG_CHANNELS = { "lookingforgroup", "suchenachgruppe", "recherchedegroupe", "buscargrupo", "procurandogrupo",
    "cercagruppo", "поискспутников", "寻求组队", "尋求組隊", "파티찾기" }

function QM:FindLFGChannel()
    if not GetChannelName then return nil end
    for i = 1, 20 do
        local id, name = GetChannelName(i)
        if id and id > 0 and name then
            local base = name:gsub("%s*%-.*$", ""):lower()
            for _, n in ipairs(LFG_CHANNELS) do
                if base == n then return id, name end
            end
        end
    end
end

function QM:LFGPostText()
    local db = self.db
    local cur, max = self:GroupSize(), db.hostMax or 5
    local need = math.max(0, max - cur)
    local bgs = self:BGText(db.hostBGs, true)
    if bgs == "All" or bgs == "Any" then bgs = "any BG" end
    local text = string.format("Queuing %s (lvl %s) at the battlemaster, %d/%d, need %d more",
        bgs, self:BracketText(self:Bracket()), cur, max, need)
    if (db.hostTip or 0) > 0 then text = text .. " (tip " .. db.hostTip .. "g)" end
    return text .. ". Whisper me, or sign up with the Que Me addon (on CurseForge)!"
end

function QM:LFGCooldownLeft()
    return math.max(0, (self.lastLFGPost or 0) + self.LFG_COOLDOWN - GetTime())
end

function QM:PostToLFG()
    if not self.hosting then self:Print("Start queuing first, then post your group."); return end
    local left = self:LFGCooldownLeft()
    if left > 0 then self:Print(string.format("You can post again in %d seconds.", math.ceil(left))); return end
    local id = self:FindLFGChannel()
    if not id then
        self:Print("You're not in the LookingForGroup channel. Type /join LookingForGroup, then try again.")
        return
    end
    local ok = pcall(SendChatMessage, self:LFGPostText(), "CHANNEL", nil, id)
    if not ok then self:Print("The game didn't let Que Me post that. Try again in a moment."); return end
    self.lastLFGPost = GetTime()
    C_Timer.After(self.LFG_COOLDOWN + 0.1, function() QM:Changed() end)
    self:Changed()
end

function QM:CountListings()
    local n = 0
    for _ in pairs(self.listings) do n = n + 1 end
    return n
end
