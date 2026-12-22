-- Que Me: addon-to-addon messages.
--
-- How messages travel (each works across layers):
--   * A private chat channel ("QueMeNet") that every Que Me user joins. Addon messages
--     are sent there first. If the server refuses addon messages in custom channels,
--     broadcasts that come from a button click fall back to tagged text in that
--     channel, which Que Me hides from every chat window.
--   * Your guild, as an extra path.
--   * Whispers for everything sent to one person (apply, accept, decline).
local _, ns = ...
local QM = ns.QM
local band = bit.band

local SEP = "~"

function QM:Encode(...)
    local parts = { ... }
    for i = 1, select("#", ...) do parts[i] = self:Clean(parts[i]) end
    return table.concat(parts, SEP)
end

local function split(msg)
    local t = {}
    for part in (msg .. SEP):gmatch("(.-)" .. SEP) do t[#t + 1] = part end
    return t
end

------------------------------------------------------------------------
-- Channel
------------------------------------------------------------------------
function QM:GetChannelId()
    local id = GetChannelName(self.CHANNEL)
    if id and id > 0 then return id end
end

function QM:JoinNetwork()
    if not self:GetChannelId() then
        -- Changing channels can refresh the game's chat settings window on the spot,
        -- inside our call. That marks the window's own data as touched by Que Me, and
        -- it then errors on every later refresh. So it sits this one out: it refreshes
        -- by itself on the next channel change and whenever it's opened.
        local config = ChatConfigFrame
        local paused = config and config.IsEventRegistered and config:IsEventRegistered("CHANNEL_UI_UPDATE")
        if paused then config:UnregisterEvent("CHANNEL_UI_UPDATE") end
        local ok, err = pcall(JoinTemporaryChannel or JoinChannelByName, self.CHANNEL)
        if paused then config:RegisterEvent("CHANNEL_UI_UPDATE") end
        if not ok then error(err, 0) end
    end
    C_Timer.After(2, function()
        -- Never take the channel out of the chat windows with ChatFrame_RemoveChannel:
        -- it edits the windows' own channel lists, which breaks the game's chat
        -- settings window. The chat filters below keep the channel out of sight.
        if QM.StartStatsSync then QM:StartStatsSync() end
        if QM:GetChannelId() then
            QM:ProbeChannel()
            QM:Broadcast(QM:Encode("REQ", UnitFactionGroup("player"), QM:Bracket()), false)
        end
    end)
end

-- Send one test message to ourselves through the channel to learn whether the
-- server delivers addon messages there.
function QM:ProbeChannel()
    local id = self:GetChannelId()
    if not id then return end
    self.channelWorks = nil
    self.probeToken = tostring(math.random(100000, 999999))
    self:SendAddon(self:Encode("PROBE", self.probeToken), "CHANNEL", id)
    C_Timer.After(8, function()
        if QM.channelWorks == nil then QM.channelWorks = false end
        if QM.Changed then QM:Changed() end
    end)
end

function QM:NetworkStatus()
    if not self:GetChannelId() then return "not connected" end
    if self.channelWorks then return "connected" end
    if self.channelWorks == false then return "connected (text mode)" end
    return "connecting"
end

------------------------------------------------------------------------
-- Sending
------------------------------------------------------------------------
function QM:SendAddon(msg, chatType, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, self.PREFIX, msg, chatType, target)
    if not ok then return false end
    return res == nil or res == true or res == 0
end

function QM:Whisper(name, msg)
    return self:SendAddon(msg, "WHISPER", self:Target(name))
end

-- fromClick: true when this runs straight from a button press, which lets us
-- use plain chat as a fallback.
function QM:Broadcast(msg, fromClick)
    local id = self:GetChannelId()
    if id and self.channelWorks ~= false then
        self:SendAddon(msg, "CHANNEL", id)
    end
    if IsInGuild() then self:SendAddon(msg, "GUILD") end
    -- Plain chat in a channel is protected: only from a click or typed command,
    -- never from an event or timer (Interface action blocked).
    if id and self:InClick(fromClick) and self.channelWorks ~= true and self:ClaimProtected() then
        pcall(SendChatMessage, self.TEXT_TAG .. msg, "CHANNEL", nil, id)
    end
end

function QM:BroadcastListing(fromClick)
    if not self.hosting then return end
    self.db.hostingAt = time()
    if self.HoldListingWhenFull and self:HoldListingWhenFull(fromClick) then return end
    self:Broadcast(self:ListMessage(), fromClick)
end

-- My queue group, as other Que Me users see it. Fields 9 to 11 (class, level,
-- spec) were added in 0.6.0; older clients ignore them.
function QM:ListMessage()
    local _, classFile = UnitClass("player")
    return self:Encode("LIST", UnitFactionGroup("player"), self:Bracket(), self.db.hostBGs,
        self.db.hostMax, self:GroupSize(), self.db.hostTip or 0, self:Clean(self.db.hostNote, 60),
        classFile or "", UnitLevel("player") or 0, (self:MySpec()) or "")
end

function QM:BroadcastSeek(fromClick)
    if not self.seeking then return end
    local _, classFile = UnitClass("player")
    local spec, points = self:MySpec()
    self:Broadcast(self:Encode("SEEK", UnitFactionGroup("player"), self:Bracket(), self.db.seekBGs,
        self.db.role, UnitLevel("player"), classFile, self:Clean(self.db.seekNote, 60), spec or "", points or ""), fromClick)
end

------------------------------------------------------------------------
-- Receiving
------------------------------------------------------------------------
local handlers = {}
QM.commHandlers = handlers        -- Premade.lua adds its own

local function sameSide(faction, bracket)
    if faction and faction ~= "" and faction ~= UnitFactionGroup("player") then return false end
    return true
end

-- A queuer announces (or refreshes) their listing.
function handlers.LIST(sender, t, via)
    local faction, bracket = t[2], tonumber(t[3]) or 0
    if not sameSide(faction) then return end
    local old = QM.listings["addon:" .. sender]
    QM.listings["addon:" .. sender] = {
        source = "addon", name = sender, faction = faction, bracket = bracket,
        bgs = tonumber(t[4]) or 0, max = math.min(tonumber(t[5]) or 5, 40), cur = tonumber(t[6]) or 1,
        tip = tonumber(t[7]) or 0, note = t[8] or "", time = time(), since = old and old.since or time(),
        class = t[9] ~= "" and t[9] or nil, level = tonumber(t[10]), spec = t[11] ~= "" and t[11] or nil,
    }
    QM:Changed()
end

function handlers.UNLIST(sender)
    QM.listings["addon:" .. sender] = nil
    if QM.applied[sender] and QM.applied[sender].status == "pending" then QM.applied[sender] = nil end
    QM:Changed()
end

-- Someone asks every queuer to announce. Answer by whisper so it is reliable.
function handlers.REQ(sender, t)
    if not sameSide(t[2]) then return end
    if QM.hosting then
        QM:Whisper(sender, QM:ListMessage())
    end
    if QM.seeking then
        local _, classFile = UnitClass("player")
        local spec, points = QM:MySpec()
        QM:Whisper(sender, QM:Encode("SEEK", UnitFactionGroup("player"), QM:Bracket(), QM.db.seekBGs,
            QM.db.role, UnitLevel("player"), classFile, QM:Clean(QM.db.seekNote, 60), spec or "", points or ""))
    end
end

local function upsertPlayer(sender, fields)
    local p = QM.players[sender] or { name = sender, status = "available", since = time() }
    for k, v in pairs(fields) do p[k] = v end
    p.time = time()
    -- A Que Me sign-up replaces what the Group Finder or chat said about them.
    if p.source and p.source ~= "addon" then p.source = "addon"; p.since = p.since or time() end
    if p.status == "lfg" or p.status == "chat" then p.status = "available" end
    QM.players[sender] = p
    return p
end

-- A Que Me player has signed up. Everyone keeps the list, queuing or not, so
-- Be the Queuer shows who is waiting before you start.
function handlers.SEEK(sender, t)
    if not sameSide(t[2]) then return end
    upsertPlayer(sender, {
        bracket = tonumber(t[3]) or 0, bgs = tonumber(t[4]) or 0, role = t[5] == "HEAL" and "HEAL" or "DPS",
        level = tonumber(t[6]) or 0, class = t[7], note = t[8] or "",
        spec = t[9] ~= "" and t[9] or nil, points = t[10] ~= "" and t[10] or nil,
    })
    QM:Changed()
end

function handlers.UNSEEK(sender)
    local p = QM.players[sender]
    if p and not p.applied and p.status ~= "invited" then QM.players[sender] = nil; QM:Changed() end
end

-- A Que Me player asks me (the queuer) for a spot.
function handlers.APPLY(sender, t)
    if not QM.hosting then
        QM:Whisper(sender, "UNLIST")
        return
    end
    local level = tonumber(t[4]) or 0
    local p = upsertPlayer(sender, {
        role = t[2] == "HEAL" and "HEAL" or "DPS", bgs = tonumber(t[3]) or 0, level = level,
        bracket = QM:Bracket(level), class = t[5], note = t[6] or "", applied = true,
        spec = t[7] ~= "" and t[7] or nil, points = t[8] ~= "" and t[8] or nil,
    })
    if p.status ~= "invited" and p.status ~= "joined" then p.status = "applied" end
    QM:Notify(string.format("%s (%s, %d) wants a queue spot.", QM:Short(sender), p.role == "HEAL" and "Healer" or "DPS", level))
    QM:Changed()
end

function handlers.WITHDRAW(sender)
    local p = QM.players[sender]
    if p and p.status ~= "joined" then QM.players[sender] = nil; QM:Changed() end
end

-- The queuer picked me.
function handlers.ACCEPT(sender, t)
    local tip = tonumber(t[2]) or 0
    QM.applied[sender] = { time = time(), status = "accepted", tip = tip }
    if QM.S then QM.S.pickedBy[sender] = QM:Now() end
    local msg = QM:Short(sender) .. " picked you for " .. (t[3] or "BGs") .. "! An invite is coming."
    if tip > 0 then msg = msg .. " They asked for a " .. tip .. "g tip." end
    QM:Notify(msg)
    QM:Changed()
end

function handlers.DECLINE(sender)
    if QM.applied[sender] then QM.applied[sender].status = "declined" end
    QM:Print(QM:Short(sender) .. " is full or picked someone else.")
    QM:Changed()
end

-- Only the first "queued" for each battleground in a few minutes alerts: older
-- versions of Que Me sent it again on every queue update.
local QUEUED_QUIET = 300
local queuedHeard = {}
function handlers.QUEUED(sender, t)
    local key = sender .. "|" .. (t[2] or "")
    local now = time()
    if queuedHeard[key] and now - queuedHeard[key] < QUEUED_QUIET then return end
    queuedHeard[key] = now
    QM:Notify(QM:Short(sender) .. " queued the group for " .. ((t[2] and t[2] ~= "") and t[2] or "a battleground") .. ".")
end

function handlers.PROBE(sender, t, via)
    if via == "CHANNEL" and t[2] == QM.probeToken then
        QM.channelWorks = true
        QM:Changed()
    end
end

------------------------------------------------------------------------
-- Version check
--
-- Each Que Me says its version when it logs in (hidden channel and guild) and
-- when someone joins its group. A copy that hears a newer version tells the
-- player once per session. In a group, a newer copy that hears an older one
-- answers in the group (at most every 5 minutes), so old betas learn about the
-- update even if nobody new logs in. From outside the group a newer version
-- only counts once two different players have it, so one person can't fake it.
------------------------------------------------------------------------
QM.peerVersions = {}            -- name -> version heard
local newerFrom = {}            -- version -> { [name] = true }
local warnedVersion
local lastGroupVersion = 0
local groupVersionPending = false

local GROUP_VIA = { PARTY = true, RAID = true, INSTANCE_CHAT = true, BATTLEGROUND = true }

function QM:GroupChatType()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end

local function sendToGroup(msg)
    local chat = QM:GroupChatType()
    if not chat then return false end
    if not QM:SendAddon(msg, chat) and chat == "INSTANCE_CHAT" then QM:SendAddon(msg, "RAID") end
    return true
end

function QM:VersionMessage() return self:Encode("VER", self.version) end

-- At login: tell the network and the guild, and the group if I'm in one.
function QM:SendVersion()
    self:Broadcast(self:VersionMessage(), false)
    self:SendGroupVersion(true)
end

-- Tell my group my version, at most once a minute (force skips the wait).
function QM:SendGroupVersion(force)
    if not self:GroupChatType() then return end
    if not force and time() - lastGroupVersion < 60 then return end
    lastGroupVersion = time()
    sendToGroup(self:VersionMessage())
end

function QM:NewerVersionNotice(v)
    if warnedVersion and QM.CompareVersions(v, warnedVersion) <= 0 then return end
    warnedVersion = v
    self.newerVersion = v
    self:Print(string.format("|cffff8040A newer Que Me is out: v%s (you have v%s). Update it on CurseForge so you and your group stay in step.|r",
        v, self.version))
    self:Changed()
end

function handlers.VER(sender, t, via)
    local v = t[2]
    if not QM.ParseVersion(v) then return end
    QM.peerVersions[sender] = v
    local cmp = QM.CompareVersions(v, QM.version)
    if cmp > 0 then
        if GROUP_VIA[via] then
            QM:NewerVersionNotice(v)
        else
            newerFrom[v] = newerFrom[v] or {}
            newerFrom[v][sender] = true
            local n = 0
            for _ in pairs(newerFrom[v]) do n = n + 1 end
            if n >= 2 then QM:NewerVersionNotice(v) end
        end
    elseif cmp < 0 and GROUP_VIA[via] and not groupVersionPending and time() - lastGroupVersion >= 300 then
        -- Wait a moment: another newer copy in the group may answer first.
        groupVersionPending = true
        QM.After(1 + math.random() * 4, "version", function()
            groupVersionPending = false
            if time() - lastGroupVersion >= 300 then QM:SendGroupVersion(true) end
        end)
    end
end

function QM:PrintVersions()
    self:Print("You have Que Me " .. (self.version == "dev build" and "(dev build)" or ("v" .. self.version)) ..
        (self.newerVersion and ("; v" .. self.newerVersion .. " is out.") or "."))
    local list = {}
    for name, v in pairs(self.peerVersions) do list[#list + 1] = self:Short(name) .. " v" .. v end
    table.sort(list)
    if #list > 0 then self:Print("Heard from: " .. table.concat(list, ", ")) end
end

-- Someone joined my group: say my version once things settle.
local lastGroupSize = 0
function QM:VersionRosterChanged()
    local n = GetNumGroupMembers and tonumber(QM.Plain(GetNumGroupMembers())) or 0
    local grew = n > lastGroupSize
    lastGroupSize = n
    if not grew or n < 2 or self.versionRosterPending then return end
    self.versionRosterPending = true
    QM.After(3, "version", function()
        QM.versionRosterPending = nil
        QM:SendGroupVersion(false)
    end)
end

function QM:HandleMessage(msg, sender, via)
    if not msg or not sender then return end
    sender = self:FullName(sender)
    local t = split(msg)
    local kind = t[1]
    if kind ~= "PROBE" and self:IsMe(sender) then return end
    local fn = handlers[kind]
    if fn then fn(sender, t, via) end
end

function QM:InitComm()
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_ADDON")
    f:RegisterEvent("CHAT_MSG_CHANNEL")
    f:RegisterEvent("GROUP_ROSTER_UPDATE")
    local P = QM.Plain
    f:SetScript("OnEvent", QM.Safe("addon messages", function(_, event, ...)
        if event == "GROUP_ROSTER_UPDATE" then
            QM:VersionRosterChanged()
        elseif event == "CHAT_MSG_ADDON" then
            local prefix, msg, chatType, sender = ...
            prefix, msg, sender = P(prefix), P(msg), P(sender)
            if prefix == QM.PREFIX then QM:HandleMessage(msg, sender, chatType) end
        else
            local msg, sender, _, _, _, _, _, _, baseName = ...
            msg, sender, baseName = P(msg), P(sender), P(baseName)
            if type(baseName) == "string" and baseName:lower() == QM.CHANNEL:lower()
                and type(msg) == "string" and msg:sub(1, #QM.TEXT_TAG) == QM.TEXT_TAG then
                QM:HandleMessage(msg:sub(#QM.TEXT_TAG + 1), sender, "TEXT")
            end
        end
    end))

    -- Hide our tagged text and the channel's join/leave notices from chat windows.
    if ChatFrame_AddMessageEventFilter then
        -- Chat filters run inside the chat window's own code: never let them
        -- error, and never touch a hidden value, or chat itself breaks.
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL", function(_, _, msg, _, _, _, _, _, _, _, baseName)
            local ok, hide = pcall(function()
                msg, baseName = P(msg), P(baseName)
                return (type(baseName) == "string" and baseName:lower() == QM.CHANNEL:lower())
                    or (type(msg) == "string" and msg:sub(1, #QM.TEXT_TAG) == QM.TEXT_TAG)
            end)
            if ok and hide then return true end
        end)
        local function hideNotice(_, _, _, _, _, _, _, _, _, _, baseName)
            baseName = P(baseName)
            if type(baseName) == "string" and baseName:lower() == QM.CHANNEL:lower() then return true end
        end
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE", hideNotice)
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE_USER", hideNotice)
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_JOIN", hideNotice)
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_LEAVE", hideNotice)
    end
end
