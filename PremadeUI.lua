-- Que Me: the Synced Queue page and the banner that says take it or drop it.
local _, ns = ...
local QM = ns.QM
local P = QM.Premade
local W = QM.Widgets
local Text, Caption, Tip, PanelButton = W.Text, W.Caption, W.Tip, W.PanelButton

local WINDOWS = { { 2, "2 sec" }, { 3, "3 sec" }, { 5, "5 sec" }, { 10, "10 sec" } }

local function clock(sec)
    sec = math.max(0, math.floor(sec))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end
local function now() return GetTime and GetTime() or time() end

local function stateText(side)
    if side.state == "queued" then
        return "|cff33ccffIn queue|r" .. (side.since and ("  " .. clock(now() - side.since)) or "")
    elseif side.state == "confirm" then return "|cffffd100Queue popped!|r"
    elseif side.state == "active" then return "|cff33ff99In the battleground|r"
    elseif side.ready then return "|cff33ff99Ready|r" end
    return "|cff9a8b73Not queued|r"
end

------------------------------------------------------------------------
-- Banner
------------------------------------------------------------------------
local banner
local function buildBanner()
    local f = CreateFrame("Frame", "QueMeSyncBanner", UIParent, QM.BACKDROP_TEMPLATE)
    QM:StyleCard(f, 0.92)
    f:SetSize(360, 58)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); QM.BT.SavePos(self, "sync") end)
    QM.BT.PlaceFrame(f, "sync", "TOP", 0, -12)   -- above the game's own queue popup
    f.title = Text(f, "GameFontNormalSmall", ""); f.title:SetPoint("TOPLEFT", 12, -8)
    f.big = Text(f, "GameFontNormalHuge", ""); f.big:SetPoint("TOP", 0, -24)
    f.sub = Text(f, "GameFontHighlight", ""); f.sub:SetPoint("BOTTOMLEFT", 12, 10)
    f.sub:SetWidth(336); f.sub:SetWordWrap(true)
    f.tell = PanelButton(f, "Tell party", 90, 20); f.tell:SetPoint("TOPRIGHT", -8, -6)
    f.tell:SetScript("OnClick", function()
        local text = P:TellPartyText()
        if text then QM.BT.Announce(text) end
    end)
    Tip(f.tell, "Tell party", "Posts the call in party chat, for anyone in your group without Que Me.")
    f:Hide()
    return f
end

-- What the banner shows: big word, color and the line under it.
function P:BannerContent(l)
    local v = l.verdict
    if v and not v.over then
        if v.call == "TAKE" then return "TAKE IT", { 0.3, 1, 0.45 }, (self:VerdictText(l):gsub("^TAKE THE QUEUE! ", "")) end
        return "DROP IT", { 1, 0.3, 0.25 }, (self:VerdictText(l):gsub("^DROP THE QUEUE! ", ""))
    end
    if l.me.state == "confirm" or l.them.state == "confirm" then
        return "WAIT", { 1, 0.82, 0 }, "Checking whether both queues popped together..."
    end
    if l.goAt and l.me.state == "none" then
        local left = l.goAt - now()
        if left > 0 then return tostring(math.ceil(left)), { 1, 0.82, 0 }, "Get ready to press Join as Group." end
        if left > -8 then return "QUEUE NOW", { 0.3, 1, 0.45 }, "Press Join as Group for " .. QM:BGName(l.bg) .. "." end
    end
    return nil, nil, "You: " .. stateText(l.me) .. "     Them: " .. (self:Lost(l) and "|cffff6a5aNo contact|r" or stateText(l.them))
end

function P:RefreshBanner()
    local l = self.link or self.view
    local _, instanceType = GetInstanceInfo()
    local show = l and instanceType ~= "pvp"
    -- A call is over once I'm out of the queue.
    if show and l.verdict and l.me.state == "none" and now() - l.verdict.t > 10 then l.verdict.over = true end
    self.bannerShown = show and true or false
    if not show then if banner then banner:Hide() end return end
    banner = banner or buildBanner()
    local big, color, sub = self:BannerContent(l)
    banner.title:SetText("Synced queue  |cffaaaaaa" .. QM:BGName(l.bg) .. " with " .. QM:Short(l.partner) .. "|r")
    banner.big:SetShown(big ~= nil)
    if big then
        banner.big:SetText(big)
        banner.big:SetTextColor(color[1], color[2], color[3])
    end
    banner.sub:SetText(sub)
    banner:SetHeight(big and 104 or 50)
    banner.tell:SetShown(l == self.link and l.verdict ~= nil and not l.verdict.over and IsInGroup() and true or false)
    banner:Show()
end

------------------------------------------------------------------------
-- Page
------------------------------------------------------------------------
function QM:BuildSyncPanel(p)
    local s = {}
    self.ui.sync = s

    local c = W.Card(p)
    c:SetPoint("TOPLEFT", 0, -2); c:SetPoint("TOPRIGHT", 0, -2); c:SetHeight(134)
    local cap = Caption(c, "Other group's leader"); cap:SetPoint("TOPLEFT", 12, -10)
    local name = ""
    s.name = W.Input(c, 200, false, function() return name end, function(v) name = v end)
    s.name:SetPoint("TOPLEFT", 18, -26)
    local function ask() s.name:ClearFocus(); P:Ask(QM:TypedName(name)) end
    s.name:SetScript("OnEnterPressed", ask)
    s.ask = PanelButton(c, "Sync with them", 120, 24); s.ask:SetPoint("LEFT", s.name, "RIGHT", 10, 0)
    s.ask:SetScript("OnClick", ask)
    Tip(s.ask, "Sync with them", "Asks the other leader to link up. If you name someone who isn't the leader, Que Me asks their leader for you.")
    s.target = PanelButton(c, "Use my target", 110, 24); s.target:SetPoint("LEFT", s.ask, "RIGHT", 6, 0)
    s.target:SetScript("OnClick", function()
        if not QM.Yes(UnitIsPlayer("target")) then return P:Say("Target a player in the other group first.") end
        name = QM:UnitFullName("target") or ""
        s.name:SetText(name)
        P:Ask(name)
    end)
    local cap2 = Caption(c, "Battleground"); cap2:SetPoint("TOPLEFT", 12, -58)
    local items = {}
    for _, bg in ipairs(ns.BGS) do items[#items + 1] = { bg.key, bg.name } end
    s.bg = W.Segmented(c, items, 130, 24, function()
        return P.link and P.link.bg or QM.db.syncBG or "WSG"
    end, function(key) P:SetBG(key) end)
    s.bg:SetPoint("TOPLEFT", 12, -74)
    s.note = Text(c, "GameFontHighlightSmall", ""); s.note:SetPoint("TOPLEFT", 12, -110)
    s.note:SetPoint("RIGHT", -12, 0)

    local d = W.Card(p)
    d:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 0, -10); d:SetPoint("TOPRIGHT", c, "BOTTOMRIGHT", 0, -10); d:SetHeight(140)
    local function side(x, title)
        local h = Caption(d, title); h:SetPoint("TOPLEFT", x, -10)
        local o = {}
        o.who = Text(d, "GameFontNormal", ""); o.who:SetPoint("TOPLEFT", x, -28); o.who:SetWidth(290)
        o.state = Text(d, "GameFontHighlight", ""); o.state:SetPoint("TOPLEFT", x, -48); o.state:SetWidth(290)
        return o
    end
    s.me, s.them = side(12, "Your group"), side(326, "Other group")
    s.size = Text(d, "GameFontHighlightSmall", ""); s.size:SetPoint("TOPLEFT", 12, -72); s.size:SetPoint("RIGHT", -12, 0)
    s.ready = PanelButton(d, "I'm ready", 130, 26); s.ready:SetPoint("BOTTOMLEFT", 12, 12)
    s.ready:SetScript("OnClick", function() if P.link then P:SetReady(not P.link.me.ready) end end)
    Tip(s.ready, "I'm ready", "Press this when you're at the battlemaster. Opening the battlemaster window can also do it for you.")
    s.go = PanelButton(d, "Start countdown", 140, 26); s.go:SetPoint("LEFT", s.ready, "RIGHT", 8, 0)
    s.go:SetScript("OnClick", function() P:Go() end)
    Tip(s.go, "Start countdown", "Counts down from 5 for both leaders, so you press Join as Group at the same moment.")
    s.stop = PanelButton(d, "End sync", 100, 26); s.stop:SetPoint("BOTTOMRIGHT", -12, 12)
    s.stop:SetScript("OnClick", function() P:End() end)

    local w = Text(p, "GameFontHighlightSmall", "Queues count as in sync when they pop within"); w:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 2, -18)
    s.window = W.Segmented(p, WINDOWS, 58, 22, function() return P:Window() end, function(v)
        QM.db.syncWindow = v
        if P.link then P:SendState() end
    end)
    s.window:SetPoint("LEFT", w, "RIGHT", 10, 0)

    local how = Text(p, "GameFontHighlightSmall",
        "1. Both groups: the party leader links up here. Everyone in both groups should have Que Me.\n" ..
        "2. Both leaders open the battlemaster and press I'm ready.\n" ..
        "3. Start the countdown and press Join as Group together.\n" ..
        "4. When a queue pops, wait a few seconds. Que Me tells both groups TAKE IT or DROP IT.\n" ..
        "5. On DROP IT, everyone leaves the queue and the leaders start again.\n\n" ..
        "|cff9a8b73The game doesn't show which battleground a queue is for, so Que Me goes by how close together the two queues\n" ..
        "pop. That's a strong hint, not a promise. Once you're in, Que Me checks whether the other group is there. The leader\n" ..
        "who sent the invite sets the time for both groups.|r")
    how:SetWordWrap(true); how:SetSpacing(3)
    how:SetPoint("TOPLEFT", w, "BOTTOMLEFT", 0, -18); how:SetPoint("RIGHT", -6, 0)
end

function QM:RefreshSyncPanel()
    local s = self.ui.sync
    if not s then return end
    local l = P.link
    local v = l or P.view
    local leader = P:AmLeader()
    s.name.refresh()
    s.bg:Refresh(); s.window:Refresh()
    s.ask:SetEnabled(leader and not l and not P.asking)
    s.target:SetEnabled(leader and not l and not P.asking)
    if not leader and not l then
        s.note:SetText("|cffffd100Only your party leader can link two groups.|r You'll see the call here and on screen.")
    else
        s.note:SetText(P.note and ("|cffd8c9a8" .. P.note .. "|r") or "|cff9a8b73Type the name of the other party leader, or target them.|r")
    end
    local mine = leader and self:MyName() or (self:QueMeGroupLeader() or "")
    s.me.who:SetText(self:Short(mine) .. "  |cff9a8b73" .. self:GroupSize() .. " in group|r")
    s.me.state:SetText(v and stateText(v.me) or "")
    if v then
        s.them.who:SetText(self:Short(v.partner) .. (v.them.size and ("  |cff9a8b73" .. v.them.size .. " in group|r") or ""))
        s.them.state:SetText(P:Lost(v) and "|cffff6a5aNo contact|r" or stateText(v.them))
    else
        s.them.who:SetText(P.asking and ("|cffaaaaaaWaiting for " .. self:Short(P.asking.name) .. "...|r") or "|cff888888Not linked yet|r")
        s.them.state:SetText("")
    end
    local text = ""
    if v and v.verdict and not v.verdict.over then
        text = (v.verdict.call == "TAKE" and "|cff4dff73" or "|cffff5a4a") .. P:VerdictText(v) .. "|r"
    elseif l then
        local total, max = (l.me.size or 1) + (l.them.size or 1), 40
        for _, bg in ipairs(ns.BGS) do if bg.key == l.bg then max = bg.teamSize end end
        text = "Together: " .. total .. " of " .. max .. " spots on the team."
        if total > max then text = "|cffff6a5a" .. text .. " You can't all fit in one battleground.|r" end
    end
    s.size:SetText(text)
    local idle = l and l.me.state == "none" and l.them.state == "none"
    s.ready:SetText(l and l.me.ready and "Not ready" or "I'm ready")
    s.ready:SetEnabled(idle and true or false)
    s.go:SetEnabled(idle and l.me.ready and l.them.ready and true or false)
    s.stop:SetEnabled(l and true or false)
end
