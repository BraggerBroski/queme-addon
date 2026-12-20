-- Que Me: the group you queued with. Tracks who is in your Que Me group, takes
-- your listing down when the group fills, and asks you to rate your teammates
-- after each battleground.
local _, ns = ...
local QM = ns.QM

local RATE_DAYS = 7

local function inPvP()
    local _, instanceType = GetInstanceInfo()
    return instanceType == "pvp"
end

-- Units of my home group, not counting me.
local function groupUnits()
    local units = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid and IsInRaid() then
        for i = 1, n do
            local u = "raid" .. i
            if UnitExists(u) and not UnitIsUnit(u, "player") then units[#units + 1] = u end
        end
    else
        for i = 1, math.max(0, n - 1) do
            local u = "party" .. i
            if UnitExists(u) then units[#units + 1] = u end
        end
    end
    return units
end

local function unitInGroup(name)
    local short = QM:Short(name)
    if UnitInParty and UnitInParty(short) then return true end
    if UnitInRaid and UnitInRaid(short) then return true end
    return false
end

-- Who leads my Que Me group: me when I'm the queuer, or the queuer who picked me.
-- Nil when my group didn't come from Que Me.
function QM:QueMeGroupLeader()
    if not IsInGroup or not IsInGroup() then return nil end
    if self.hosting then return self:MyName() end
    for host, a in pairs(self.applied or {}) do
        if (a.status == "accepted" or a.status == "joined") and unitInGroup(host) then return host end
    end
    local g = self.S and self.S.qmGroup
    if g and g.leader and (self:IsMe(g.leader) or unitInGroup(g.leader)) then return g.leader end
    return nil
end

function QM:QueMeGroup()
    return self.S and self.S.qmGroup
end

-- Keep a record of my Que Me group and everyone in it. Inside a battleground the
-- raid is the whole team, so the record only changes outside one.
function QM:UpdateGroup()
    if not self.S or inPvP() then return end
    local leader = self:QueMeGroupLeader()
    if not leader then
        self.S.qmGroup = nil
        return
    end
    local g = self.S.qmGroup
    if not g or g.leader ~= leader then
        g = { leader = leader, t = self:Now(), members = {} }
        self.S.qmGroup = g
    end
    local now = self:Now()
    local members = {}
    for _, u in ipairs(groupUnits()) do
        local name = self:UnitFullName(u)
        if name and name ~= "" and name ~= UNKNOWNOBJECT and not self:IsMe(name) then
            local _, class = UnitClass(u)
            local old = g.members[name] or {}
            local pl = self.players and self.players[name]
            members[name] = { class = class or old.class, level = UnitLevel(u) or old.level,
                role = (pl and pl.role) or old.role, joined = old.joined or now }
            self.S.groupedWith[name] = now
        end
    end
    g.members = members
end

-- Teammates from my Que Me group, sorted with the queuer first.
function QM:GroupMembers()
    local g = self:QueMeGroup()
    local out = {}
    if not g then return out end
    for name, m in pairs(g.members) do
        local prof = self.S.profiles[name]
        out[#out + 1] = { name = name, class = m.class or (prof and prof.class), level = m.level,
            role = m.role or (prof and prof.role), leader = (name == g.leader), addon = prof and prof.addon or false }
    end
    table.sort(out, function(a, b)
        if a.leader ~= b.leader then return a.leader end
        return a.name < b.name
    end)
    return out
end

-- My vote for a player: 1, -1 or nil.
function QM:MyRating(name)
    local r = self.S and self.S.ratings[name]
    local mine = r and r[self:MyName()]
    return mine and mine.v or nil
end

function QM:PruneGroupedWith()
    if not self.S then return end
    local cutoff = self:Now() - RATE_DAYS * 86400
    for name, t in pairs(self.S.groupedWith) do
        if t < cutoff then self.S.groupedWith[name] = nil end
    end
end

------------------------------------------------------------------------
-- Listing: off when the group is full, back on when a spot opens
------------------------------------------------------------------------
function QM:IsGroupFull()
    return self.hosting and self:GroupSize() >= (self.db.hostMax or 5)
end

-- Called from BroadcastListing. Returns true when the listing should not go out.
function QM:HoldListingWhenFull()
    -- In a battleground the raid is the whole team; nobody can join mid-match anyway.
    if inPvP() then return true end
    if self:IsGroupFull() then
        if not self.unlistedFull then
            self.unlistedFull = true
            self:Broadcast("UNLIST", true)
            local msg = "Your group is full, so your Que Me listing is down. It comes back if a spot opens."
            if self:IsListedInGroupFinder() then
                msg = msg .. " You're still listed in the Group Finder: open it and remove your listing."
                if StaticPopup_Show then StaticPopup_Show("QUEME_GROUP_FULL") end
            end
            self:Notify(msg)
        end
        return true
    end
    if self.unlistedFull then
        self.unlistedFull = nil
        self:Print("A spot opened up, so your group is listed on Que Me again.")
    end
    return false
end

if StaticPopupDialogs then
    StaticPopupDialogs["QUEME_GROUP_FULL"] = {
        text = "Que Me: your group is full.\n\nYour Que Me listing is down, but you're still listed in the Group Finder. Open the Group Finder and remove your listing there.",
        button1 = OKAY or "OK",
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
end

------------------------------------------------------------------------
-- Rate your group after a battleground
------------------------------------------------------------------------
-- The battleground ended: remember to ask once I'm back outside.
function QM:GroupBGEnded()
    local g = self:QueMeGroup()
    if not g or self.rateAsked then return end
    self.rateAsked = true
    if not next(g.members) then return end
    self.ratePending = self:CurrentBGKey() or "BG"
end

function QM:LeftBG()
    self.rateAsked = nil
    local pending = self.ratePending
    self.ratePending = nil
    if not pending or not self.db.ratePrompt then return end
    local g = self:QueMeGroup()
    if not g or g.noPrompt or not next(g.members) then return end
    C_Timer.After(3, function() QM:ShowRatePrompt(pending) end)
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "UPDATE_BATTLEFIELD_SCORE", "UPDATE_BATTLEFIELD_STATUS" }) do
    events:RegisterEvent(e)
end
pcall(events.RegisterEvent, events, "PVP_MATCH_COMPLETE")
events:SetScript("OnEvent", function(_, event)
    if not QM.S then return end
    if event == "GROUP_ROSTER_UPDATE" then
        QM:UpdateGroup()
        if QM.hosting then
            local wasFull = QM.unlistedFull
            QM:HoldListingWhenFull()
            if wasFull and not QM.unlistedFull then QM:BroadcastListing(false) end
        end
        QM:Changed()
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not inPvP() then
            QM:LeftBG()
            QM:UpdateGroup()
        end
    else
        if inPvP() and GetBattlefieldWinner and GetBattlefieldWinner() ~= nil then QM:GroupBGEnded() end
        if event == "UPDATE_BATTLEFIELD_STATUS" and QM.ui and QM.ui.tab == "group" then QM:Changed() end
    end
end)

function QM:InitGroup()
    self.S.groupedWith = self.S.groupedWith or {}
    if self.db.ratePrompt == nil then self.db.ratePrompt = true end
    self:PruneGroupedWith()
    self:UpdateGroup()
end

-- Queue state for the Group tab: text and whether a queue is active.
function QM:QueueStatusText()
    if not GetBattlefieldStatus then return "|cff888888Not queued|r" end
    local maxId = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or (MAX_BATTLEFIELD_QUEUES or 3)
    for i = 1, maxId do
        local status, mapName = GetBattlefieldStatus(i)
        if status == "active" then
            return "|cff33ff99In " .. (mapName or "a battleground") .. "|r"
        elseif status == "confirm" then
            return "|cffffd100Queue popped for " .. (mapName or "a battleground") .. "!|r"
        elseif status == "queued" then
            local waited = GetBattlefieldTimeWaited and GetBattlefieldTimeWaited(i) or 0
            local txt = "|cff33ccffQueued for " .. (mapName or "a battleground") .. "|r"
            if waited and waited > 0 then txt = txt .. string.format("  (%d:%02d)", math.floor(waited / 60000), math.floor(waited / 1000) % 60) end
            return txt
        end
    end
    return "|cff888888Not queued|r"
end

------------------------------------------------------------------------
-- The rating window
------------------------------------------------------------------------
local MAX_ROWS = 10

local function rateButton(parent, up)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(64, 22)
    b:SetText(up and "|TInterface\\Buttons\\Arrow-Up-Up:14|t Up" or "|TInterface\\Buttons\\Arrow-Down-Up:14|t Down")
    b.sel = b:CreateTexture(nil, "OVERLAY")
    b.sel:SetPoint("TOPLEFT", 3, -3); b.sel:SetPoint("BOTTOMRIGHT", -3, 3)
    if up then b.sel:SetColorTexture(0.2, 1, 0.4, 0.25) else b.sel:SetColorTexture(1, 0.25, 0.25, 0.25) end
    b.sel:Hide()
    return b
end
QM.RateButton = rateButton

function QM:BuildRatePrompt()
    local f = CreateFrame("Frame", "QueMeRateGroup", UIParent, QM.BACKDROP_TEMPLATE)
    QM:StyleWindow(f)
    f:SetSize(380, 120)
    f:SetPoint("CENTER", 0, 140)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:Hide()
    tinsert(UISpecialFrames, "QueMeRateGroup")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 22, -20)
    f.title:SetText("RATE YOUR GROUP")
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.sub:SetPoint("TOPLEFT", 22, -42)
    f.sub:SetWidth(336); f.sub:SetJustifyH("LEFT")
    f.rows = {}
    for i = 1, MAX_ROWS do
        local r = CreateFrame("Frame", nil, f)
        r:SetSize(336, 26)
        r:SetPoint("TOPLEFT", 22, -64 - (i - 1) * 28)
        local bg = r:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", 6, 0); r.name:SetWidth(140); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
        r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        r.tag:SetPoint("LEFT", 150, 0)
        r.up = rateButton(r, true); r.up:SetPoint("RIGHT", -72, 0)
        r.down = rateButton(r, false); r.down:SetPoint("RIGHT", -4, 0)
        r.up:SetScript("OnClick", function() QM:Rate(r.member, 1); QM:RefreshRatePrompt() end)
        r.down:SetScript("OnClick", function() QM:Rate(r.member, -1); QM:RefreshRatePrompt() end)
        f.rows[i] = r
    end
    f.never = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.never:SetSize(22, 22)
    f.never.label = f.never:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.never.label:SetPoint("LEFT", f.never, "RIGHT", 2, 0)
    f.never.label:SetText("Don't ask again for this group")
    f.never:SetScript("OnClick", function(self)
        local g = QM:QueMeGroup()
        if g then g.noPrompt = self:GetChecked() and true or nil end
    end)
    f.done = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.done:SetSize(90, 22); f.done:SetText("Done")
    f.done:SetPoint("BOTTOMRIGHT", -18, 16)
    f.done:SetScript("OnClick", function() f:Hide() end)
    f.never:SetPoint("BOTTOMLEFT", 18, 16)
    self.ratePrompt = f
    return f
end

function QM:RefreshRatePrompt()
    local f = self.ratePrompt
    if not f or not f:IsShown() then return end
    local members = self:GroupMembers()
    local shown = 0
    for i = 1, MAX_ROWS do
        local r, m = f.rows[i], members[i]
        if m and self:CanRate(m.name) then
            shown = shown + 1
            r.member = m.name
            r.name:SetText(self:ClassColor(m.class, self:Short(m.name)))
            r.tag:SetText(m.leader and "Queuer" or (m.role == "HEAL" and "Healer" or m.role == "DPS" and "DPS" or ""))
            local v = self:MyRating(m.name)
            r.up.sel:SetShown(v == 1); r.down.sel:SetShown(v == -1)
            r:Show()
        else
            r:Hide()
        end
    end
    -- Pack the shown rows together.
    local y = 0
    for i = 1, MAX_ROWS do
        local r = f.rows[i]
        if r:IsShown() then
            r:ClearAllPoints(); r:SetPoint("TOPLEFT", 22, -64 - y * 28); y = y + 1
        end
    end
    f:SetHeight(64 + math.max(1, shown) * 28 + 50)
    return shown
end

function QM:ShowRatePrompt(bgKey)
    if not self.S then return end
    local f = self.ratePrompt or self:BuildRatePrompt()
    local g = self:QueMeGroup()
    f.never:SetChecked(g and g.noPrompt and true or false)
    local bgName
    for _, bg in ipairs(ns.BGS or {}) do if bg.key == bgKey then bgName = bg.name end end
    f.sub:SetText((bgName and ("How was your " .. bgName .. " group? ") or "How was your group? ")
        .. "Your thumbs go on their Que Me reputation.")
    f:Show()
    if self:RefreshRatePrompt() == 0 then
        f:Hide()
        self:Print("Nobody in your group to rate right now.")
    end
end
