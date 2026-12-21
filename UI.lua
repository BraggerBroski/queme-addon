-- Que Me: window, tabs, lists and minimap button.
local _, ns = ...
local QM = ns.QM
local band, bor, bxor = bit.band, bit.bor, bit.bxor

local ROWS = 11
local ROW_H = 26
local W, H = 850, 580
QM.CONTENT_W = W - 208   -- width of the panel beside the sidebar

local ui = {}
QM.ui = ui

------------------------------------------------------------------------
-- Small widget helpers
------------------------------------------------------------------------
local function Button(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 90, h or 22)
    b:SetText(text)
    return b
end

local function Check(parent, label, onClick)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    local fs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", c, "RIGHT", 2, 0)
    fs:SetText(label)
    c.label = fs
    c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return c
end

local function Label(parent, text, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    fs:SetText(text)
    fs:SetJustifyH("LEFT")
    return fs
end

local function EditBox(parent, w, numeric, onChange)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(w, 20)
    e:SetAutoFocus(false)
    if numeric then e:SetNumeric(true); e:SetMaxLetters(5) else e:SetMaxLetters(60) end
    e:SetScript("OnTextChanged", function(self, user) if user then onChange(self:GetText()) end end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return e
end

local function Tooltip(widget, title, text)
    widget:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- BG checkboxes bound to a bitmask field in the saved settings.
local function BGChecks(parent, field, x, y)
    local checks = {}
    for i, bg in ipairs(ns.BGS) do
        local c = Check(parent, bg.name .. " (" .. bg.minLevel .. "+)", function(on)
            local m = QM.db[field] or 0
            if on then m = bor(m, bg.bit) else m = band(m, bxor(0xFF, bg.bit)) end
            QM.db[field] = m
            if field == "hostBGs" and QM.hosting then QM:BroadcastListing(false) end
            if field == "seekBGs" and QM.seeking then QM:BroadcastSeek(false) end
            QM:Changed()
        end)
        c:SetPoint("TOPLEFT", parent, "TOPLEFT", x + ((i - 1) % 2) * 190, y - math.floor((i - 1) / 2) * 24)
        c.bit = bg.bit
        checks[#checks + 1] = c
    end
    return checks
end

-- A scrolling list of rows; fill(row, item) draws one item.
local function List(parent, y, columns, fill)
    local box = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, y)
    box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 40)
    if box.SetBackdrop then
        box:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        QM:StyleCard(box, 0.8)
    end
    local header = CreateFrame("Frame", nil, box)
    header:SetPoint("TOPLEFT", 6, -4); header:SetPoint("TOPRIGHT", -6, -4); header:SetHeight(16)
    for _, col in ipairs(columns) do
        local fs = Label(header, col[1], "GameFontNormalSmall")
        fs:SetPoint("LEFT", header, "LEFT", col[2], 0)
    end
    box.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Frame", nil, box)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -22 - (i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -22 - (i - 1) * ROW_H)
        local bg = r:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
        r.cells = {}
        for c, col in ipairs(columns) do
            local fs = Label(r, "", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", r, "LEFT", col[2], 0)
            fs:SetWidth(col[3]); fs:SetWordWrap(false)
            r.cells[c] = fs
        end
        r.btn1 = Button(r, "", 64, 20); r.btn1:SetPoint("RIGHT", r, "RIGHT", -70, 0)
        r.btn2 = Button(r, "", 64, 20); r.btn2:SetPoint("RIGHT", r, "RIGHT", -2, 0)
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self)
            if not self.item or not self.item.name then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetText(QM:Short(self.item.name))
            if self.item.note and self.item.note ~= "" then GameTooltip:AddLine(self.item.note, 1, 1, 1, true) end
            GameTooltip:AddLine("Click to see their profile and gear", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- Clicking a row (not its buttons) opens that player's profile.
        r:SetScript("OnMouseUp", function(self, button)
            if button == "LeftButton" and self.item and self.item.name then QM:ShowProfile(self.item.name) end
        end)
        box.rows[i] = r
    end
    box.empty = Label(box, "", "GameFontDisableSmall")
    box.empty:SetPoint("CENTER")
    box.offset = 0
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(self, delta)
        self.offset = math.max(0, math.min((self.count or 0) - ROWS, self.offset - delta))
        QM:RefreshUI()
    end)
    function box:Fill(items, emptyText)
        self.count = #items
        if self.offset > math.max(0, #items - ROWS) then self.offset = math.max(0, #items - ROWS) end
        for i = 1, ROWS do
            local r, item = self.rows[i], items[i + self.offset]
            r.item = item
            if item then r:Show(); fill(r, item) else r:Hide() end
        end
        self.empty:SetText(#items == 0 and emptyText or "")
    end
    return box
end

local function setButton(b, text, onClick, enabled)
    if not text then b:Hide(); return end
    b:Show(); b:SetText(text)
    b:SetScript("OnClick", onClick)
    if enabled == false then b:Disable() else b:Enable() end
end

local SOURCE_TEXT = { addon = "|cff33ff99Que Me|r", lfg = "|cffffd100Group Finder|r", chat = "|cffaaaaaaChat|r" }

------------------------------------------------------------------------
-- Find tab (Que Me)
------------------------------------------------------------------------
local function BuildFind(p)
    local t = Label(p, "1. What are you?")
    t:SetPoint("TOPLEFT", 12, -8)
    ui.heal = Check(p, "|cff33ff99Healer|r", function() QM.db.role = "HEAL"; if QM.seeking then QM:BroadcastSeek(false) end; QM:Changed() end)
    ui.heal:SetPoint("TOPLEFT", 130, -4)
    ui.dps = Check(p, "|cffff6060DPS|r", function() QM.db.role = "DPS"; if QM.seeking then QM:BroadcastSeek(false) end; QM:Changed() end)
    ui.dps:SetPoint("LEFT", ui.heal, "RIGHT", 70, 0)

    local t2 = Label(p, "2. Battlegrounds you want:")
    t2:SetPoint("TOPLEFT", 12, -34)
    ui.seekChecks = BGChecks(p, "seekBGs", 12, -50)

    local nl = Label(p, "Note:", "GameFontNormalSmall")
    nl:SetPoint("TOPLEFT", 12, -106)
    ui.seekNote = EditBox(p, 250, false, function(v) QM.db.seekNote = v end)
    ui.seekNote:SetPoint("LEFT", nl, "RIGHT", 10, 0)

    ui.seekBtn = Button(p, "Sign me up", 150, 26)
    ui.seekBtn:SetPoint("TOPRIGHT", -12, -100)
    ui.seekBtn:SetScript("OnClick", function() if QM.seeking then QM:StopSeeking() else QM:StartSeeking() end end)
    Tooltip(ui.seekBtn, "Sign up as Que Me", "Queuers on your faction and bracket will see you and can pick you. You can also ask a queuer below for a spot.")

    ui.findList = List(p, -132, {
        { "Queuer", 0, 110 }, { "BGs", 112, 90 }, { "Lvl", 204, 40 }, { "Group", 246, 46 }, { "Tip", 294, 40 }, { "From", 336, 90 },
    }, function(r, e)
        r.cells[1]:SetText(QM:ClassLabel(e.class, QM:Short(e.name)))
        r.cells[2]:SetText(QM:BGText(e.bgs, true))
        r.cells[3]:SetText(e.bracket and QM:BracketText(e.bracket) or "?")
        r.cells[4]:SetText(e.max and (e.cur .. "/" .. e.max) or (e.cur and (e.cur .. "/?") or "?"))
        r.cells[5]:SetText(e.tip and e.tip > 0 and ("|cffffd100" .. e.tip .. "g|r") or "-")
        r.cells[6]:SetText(SOURCE_TEXT[e.source] or e.source)
        local a = QM.applied[e.name]
        local full = e.max and e.cur and e.cur >= e.max
        if a and a.status == "accepted" then
            setButton(r.btn1, "Picked!", nil, false)
        elseif a and a.status == "joined" then
            setButton(r.btn1, "Joined", nil, false)
        elseif a and a.status == "declined" then
            setButton(r.btn1, "Declined", nil, false)
        elseif a then
            setButton(r.btn1, "Sent", nil, false)
        elseif e.source == "addon" then
            setButton(r.btn1, full and "Full" or "Ask spot", function() QM:Apply(e) end, not full)
        else
            setButton(r.btn1, "Whisper", function() QM:Apply(e) end)
        end
        setButton(r.btn2, "Chat", function() ChatFrame_SendTell(QM:Target(e.name)) end)
    end)

    ui.refreshBtn = Button(p, "Refresh", 90, 22)
    ui.refreshBtn:SetPoint("BOTTOMLEFT", 10, 12)
    ui.refreshBtn:SetScript("OnClick", function() QM:Refresh() end)
    Tooltip(ui.refreshBtn, "Refresh", "Asks every Que Me queuer to announce, and searches the Group Finder battleground listings in all languages.")

    ui.scanBtn = Button(p, "Scan Group Finder", 140, 22)
    ui.scanBtn:SetPoint("LEFT", ui.refreshBtn, "RIGHT", 6, 0)
    ui.scanBtn:SetScript("OnClick", function() QM:ScanGroupFinder() end)

    ui.findStatus = Label(p, "", "GameFontDisableSmall")
    ui.findStatus:SetPoint("BOTTOMRIGHT", -12, 18)
end

------------------------------------------------------------------------
-- Host tab (Queuer)
------------------------------------------------------------------------
local ROLE_FILTERS = { "ALL", "HEAL", "DPS" }
local ROLE_FILTER_TEXT = { ALL = "Show: Everyone", HEAL = "Show: Healers", DPS = "Show: DPS" }

local function BuildHost(p)
    local t = Label(p, "Battlegrounds you will queue:")
    t:SetPoint("TOPLEFT", 12, -8)
    ui.hostChecks = BGChecks(p, "hostBGs", 12, -24)

    local ml = Label(p, "Max people (with you):", "GameFontNormalSmall")
    ml:SetPoint("TOPLEFT", 12, -80)
    ui.maxMinus = Button(p, "-", 22, 20); ui.maxMinus:SetPoint("LEFT", ml, "RIGHT", 8, 0)
    ui.maxText = Label(p, "5", "GameFontHighlight"); ui.maxText:SetPoint("LEFT", ui.maxMinus, "RIGHT", 8, 0)
    ui.maxPlus = Button(p, "+", 22, 20); ui.maxPlus:SetPoint("LEFT", ui.maxMinus, "RIGHT", 30, 0)
    local function setMax(n)
        QM.db.hostMax = math.max(2, math.min(40, n))
        if QM.hosting then QM:BroadcastListing(false) end
        QM:Changed()
    end
    ui.maxMinus:SetScript("OnClick", function() setMax((QM.db.hostMax or 5) - 1) end)
    ui.maxPlus:SetScript("OnClick", function() setMax((QM.db.hostMax or 5) + 1) end)
    Tooltip(ui.maxPlus, "Max people", "Over 5 turns the group into a raid when it fills. Check the battlemaster for how big a group can queue together.")

    local tl = Label(p, "Tip request (gold, 0 = none):", "GameFontNormalSmall")
    tl:SetPoint("TOPLEFT", 300, -80)
    ui.tipBox = EditBox(p, 50, true, function(v)
        QM.db.hostTip = tonumber(v) or 0
        if QM.hosting then QM:BroadcastListing(false) end
    end)
    ui.tipBox:SetPoint("LEFT", tl, "RIGHT", 10, 0)

    local nl = Label(p, "Note:", "GameFontNormalSmall")
    nl:SetPoint("TOPLEFT", 12, -106)
    ui.hostNote = EditBox(p, 250, false, function(v) QM.db.hostNote = v end)
    ui.hostNote:SetPoint("LEFT", nl, "RIGHT", 10, 0)

    ui.hostBtn = Button(p, "Start queuing", 150, 26)
    ui.hostBtn:SetPoint("TOPRIGHT", -12, -100)
    ui.hostBtn:SetScript("OnClick", function() if QM.hosting then QM:StopHosting() else QM:StartHosting() end end)
    Tooltip(ui.hostBtn, "Be the Queuer", "Go to a battlemaster (or a world queue point), start here, pick your players, then use Join as Group at the battlemaster.")

    ui.hostList = List(p, -132, {
        { "Player", 0, 110 }, { "Role", 112, 44 }, { "Lvl", 158, 30 }, { "BGs", 190, 80 }, { "Status", 272, 70 }, { "From", 344, 80 },
    }, function(r, pl)
        r.cells[1]:SetText(QM:ClassLabel(pl.class, QM:Short(pl.name)))
        r.cells[2]:SetText(pl.role == "HEAL" and "|cff33ff99Heal|r" or pl.role == "DPS" and "|cffff6060DPS|r" or "?")
        r.cells[3]:SetText(pl.level and pl.level > 0 and pl.level or "?")
        r.cells[4]:SetText(QM:BGText(pl.bgs, true))
        local st = { applied = "|cffffd100Asked you|r", available = "Signed up", invited = "|cff33ccffInvited|r",
            joined = "|cff33ff99In group|r", chat = "Chat post", lfg = "Group Finder" }
        r.cells[5]:SetText(st[pl.status] or pl.status or "")
        r.cells[6]:SetText(SOURCE_TEXT[pl.source or "addon"])
        local full = QM:GroupSize() >= (QM.db.hostMax or 5)
        if pl.status == "joined" then
            setButton(r.btn1, nil)
            setButton(r.btn2, nil)
        elseif pl.status == "invited" then
            setButton(r.btn1, "Re-invite", function() QM:Invite(pl.name) end)
            setButton(r.btn2, "Remove", function() QM:DeclinePlayer(pl.name) end)
        elseif pl.source == "chat" or pl.source == "lfg" then
            setButton(r.btn1, "Invite", function() QM:InviteExternal(pl.name) end, not full)
            setButton(r.btn2, "Hide", function() QM.players[pl.name] = nil; QM:Changed() end)
        else
            setButton(r.btn1, full and "Full" or "Pick", function() QM:AcceptPlayer(pl.name) end, not full)
            setButton(r.btn2, "Decline", function() QM:DeclinePlayer(pl.name) end)
        end
    end)

    ui.roleFilter = Button(p, ROLE_FILTER_TEXT.ALL, 130, 22)
    ui.roleFilter:SetPoint("BOTTOMLEFT", 10, 12)
    ui.roleFilter:SetScript("OnClick", function()
        local idx = 1
        for i, v in ipairs(ROLE_FILTERS) do if v == (ui.roleFilterValue or "ALL") then idx = i end end
        ui.roleFilterValue = ROLE_FILTERS[idx % #ROLE_FILTERS + 1]
        QM:Changed()
    end)

    ui.hostRefresh = Button(p, "Refresh", 90, 22)
    ui.hostRefresh:SetPoint("LEFT", ui.roleFilter, "RIGHT", 6, 0)
    ui.hostRefresh:SetScript("OnClick", function() QM:Refresh(); QM:BroadcastListing(true) end)

    ui.lfgBtn = Button(p, "List in Group Finder", 150, 22)
    ui.lfgBtn:SetPoint("LEFT", ui.hostRefresh, "RIGHT", 6, 0)
    ui.lfgBtn:SetScript("OnClick", function() QM:ShowGroupFinderHelper() end)
    Tooltip(ui.lfgBtn, "List in Group Finder", "List your group under Battlegrounds in the Group Finder, with a description that points players to Que Me.")

    ui.hostStatus = Label(p, "", "GameFontDisableSmall")
    ui.hostStatus:SetPoint("BOTTOMRIGHT", -12, 18)
end

------------------------------------------------------------------------
-- My Group tab
------------------------------------------------------------------------
local function BuildGroup(p)
    local card = QM:Card(p, "Your group")
    card:SetPoint("TOPLEFT", 10, -4); card:SetPoint("TOPRIGHT", -10, -4); card:SetHeight(92)
    ui.grpLead = Label(card, "", "GameFontHighlight")
    ui.grpLead:SetPoint("TOPLEFT", 12, -28)
    ui.grpQueue = Label(card, "", "GameFontHighlightSmall")
    ui.grpQueue:SetPoint("TOPLEFT", 12, -48)
    ui.grpListing = Label(card, "", "GameFontHighlightSmall")
    ui.grpListing:SetPoint("TOPLEFT", 12, -66)
    ui.grpListing:SetWidth(440); ui.grpListing:SetWordWrap(false)

    ui.grpRate = Button(card, "Rate my group", 140, 24)
    ui.grpRate:SetPoint("TOPRIGHT", -12, -24)
    ui.grpRate:SetScript("OnClick", function() QM:ShowRatePrompt() end)
    Tooltip(ui.grpRate, "Rate my group", "Thumbs up or down for each teammate. It goes on their Que Me reputation. You can change your vote for a week.")
    ui.grpStop = Button(card, "Stop queuing", 140, 22)
    ui.grpStop:SetPoint("TOPRIGHT", ui.grpRate, "BOTTOMRIGHT", 0, -6)
    ui.grpStop:SetScript("OnClick", function() QM:StopHosting() end)
    Tooltip(ui.grpStop, "Stop queuing", "Takes your group off Que Me for good. Your group stays together.")

    ui.grpList = List(p, -104, {
        { "Player", 0, 140 }, { "Role", 142, 56 }, { "Lvl", 200, 30 }, { "Que Me", 232, 64 }, { "Your vote", 300, 80 },
    }, function(r, m)
        r.cells[1]:SetText((m.leader and "|cffffd100*|r " or "") .. QM:ClassColor(m.class, QM:Short(m.name)))
        r.cells[2]:SetText(m.leader and "|cffffd100Leader|r" or m.role == "HEAL" and "|cff33ff99Heal|r"
            or m.role == "DPS" and "|cffff6060DPS|r" or "|cff888888?|r")
        r.cells[3]:SetText(m.level and m.level > 0 and m.level or "?")
        r.cells[4]:SetText(m.addon and "|cff33ff99Yes|r" or "|cff888888No|r")
        local v = QM:MyRating(m.name)
        r.cells[5]:SetText(v == 1 and "|cff33ff99Thumbs up|r" or v == -1 and "|cffff6060Thumbs down|r" or "|cff888888None yet|r")
        if QM:CanRate(m.name) then
            setButton(r.btn1, v == 1 and "|cff33ff99Up|r" or "Up", function() QM:Rate(m.name, 1); QM:Changed() end)
            setButton(r.btn2, v == -1 and "|cffff6060Down|r" or "Down", function() QM:Rate(m.name, -1); QM:Changed() end)
        else
            setButton(r.btn1, nil); setButton(r.btn2, nil)
        end
    end)

    ui.grpAsk = Check(p, "Ask me to rate my group after each battleground", function(on) QM.db.ratePrompt = on end)
    ui.grpAsk:SetPoint("BOTTOMLEFT", 10, 10)
    ui.grpStatus = Label(p, "", "GameFontDisableSmall")
    ui.grpStatus:SetPoint("BOTTOMRIGHT", -12, 18)
end

function QM:RefreshGroupTab()
    local g = self:QueMeGroup()
    local leader = g and g.leader
    local members = self:GroupMembers()
    local how = (g and (g.queMe or self.hosting)) and "  ·  |cff33ff99formed with Que Me|r" or ""
    if not g then
        ui.grpLead:SetText("|cff888888You're not in a group.|r")
        ui.grpListing:SetText("|cff888888Find a queuer, or be the queuer, and your group shows here.|r")
    elseif self.hosting then
        ui.grpLead:SetText("You're the |cffffd100Queuer|r  ·  " .. self:GroupSize() .. " in group" .. how)
    elseif leader and self:IsMe(leader) then
        ui.grpLead:SetText("You lead this group  ·  " .. self:GroupSize() .. " in group" .. how)
    elseif leader then
        ui.grpLead:SetText("In |cffffd100" .. self:Short(leader) .. "|r's group  ·  " .. self:GroupSize() .. " in group" .. how)
    else
        ui.grpLead:SetText("Your group  ·  " .. self:GroupSize() .. " in group" .. how)
    end
    ui.grpQueue:SetText("Queue: " .. self:QueueStatusText())
    if self.hosting then
        local size = self:GroupSize() .. "/" .. (self.db.hostMax or 5)
        local txt = self.unlistedFull and ("|cffffd100Full (" .. size .. "): your Que Me listing is down.|r")
            or ("|cff33ff99Listed on Que Me (" .. size .. ").|r")
        if self:IsListedInGroupFinder() then
            txt = txt .. (self.unlistedFull and " |cffff6060Still in the Group Finder: remove it there.|r" or " Also in the Group Finder.")
        end
        ui.grpListing:SetText(txt)
    elseif g then
        ui.grpListing:SetText("")
    end
    ui.grpStop:SetShown(self.hosting and true or false)
    if #members > 0 then ui.grpRate:Enable() else ui.grpRate:Disable() end
    ui.grpList:Fill(members, g and "Nobody else in your group yet." or "Not in a group.")
    ui.grpAsk:SetChecked(self.db.ratePrompt and true or false)
    ui.grpStatus:SetText("Votes can be changed for a week after you group.")
end

------------------------------------------------------------------------
-- Leaderboard tab
------------------------------------------------------------------------
local STATS = { "dmg", "heal", "kb", "hk", "w", "ratio", "g" }
-- Tiles on the overview, in order.
local TILE_STATS = { "dmg", "heal", "kb", "w", "ratio", "hk" }
local ROLES = { "ALL", "HEAL", "DPS" }
local ROLE_TEXT = { ALL = "All roles", HEAL = "Healers", DPS = "DPS" }
local CLASS_CHOICES = { "ALL", "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local BRACKETS = { "MINE", "ALL", 10, 20, 30, 40, 50, 60 }

local function cycle(list, cur)
    for i, v in ipairs(list) do if v == cur then return list[i % #list + 1] end end
    return list[1]
end

local function boardOpt()
    local b = QM.db.board
    local br = b.bracket
    if br == "MINE" then br = QM:Bracket() end
    return { stat = b.stat, role = b.role, class = b.class, bg = b.bg, bracket = br }
end

local function statValue(a, stat)
    if stat == "ratio" then return QM:Pct(a.w, a.g) end
    if stat == "w" then return tostring(a.w) end
    if stat == "kb" or stat == "hk" or stat == "g" then return tostring(a[stat]) end
    return QM:Num(a[stat])
end

local function BuildBoard(p)
    local defs = {
        { "role", ROLES, function(v) return ROLE_TEXT[v] end },
        { "class", CLASS_CHOICES, function(v) return v == "ALL" and "All classes" or QM:ClassColor(v, QM:ClassName(v)) end },
        { "bg", { "ALL", "WSG", "AB", "DI", "AV" }, function(v) return v == "ALL" and "All battlegrounds" or QM:BGName(v) end },
        { "bracket", BRACKETS, function(v)
            if v == "MINE" then return "My bracket (" .. QM:BracketText(QM:Bracket()) .. ")" end
            if v == "ALL" then return "All brackets" end
            return "Bracket " .. QM:BracketText(v)
        end },
    }
    ui.boardBtns = {}
    local widths = { 90, 100, 130, 130 }
    -- "All boards" goes back from one board to the overview tiles.
    ui.boardBack = Button(p, "< All boards", 110, 22)
    ui.boardBack:SetPoint("TOPLEFT", 10, -6)
    ui.boardBack:SetScript("OnClick", function() ui.boardView = "tiles"; QM:Changed() end)
    local prev = ui.boardBack
    for i, d in ipairs(defs) do
        local b = Button(p, "", widths[i], 22)
        b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(_, button)
            local list, cur = d[2], QM.db.board[d[1]]
            if button == "RightButton" then
                -- Right-click steps backwards.
                local idx = 1
                for j, v in ipairs(list) do if v == cur then idx = j end end
                QM.db.board[d[1]] = list[(idx - 2) % #list + 1]
            else
                QM.db.board[d[1]] = cycle(list, cur)
            end
            ui.boardList.offset = 0
            QM:Changed()
        end)
        b.def = d
        ui.boardBtns[i] = b
        prev = b
    end
    Tooltip(ui.boardBtns[1], "Filters", "Click to change, right-click to go back. Filters apply to every board.")
    ui.boardTitle = Label(p, "", "GameFontNormalLarge")
    ui.boardTitle:SetPoint("TOPLEFT", 12, -36)

    -- Overview: one tile per board with the top players and your place.
    ui.boardTiles = CreateFrame("Frame", nil, p)
    ui.boardTiles:SetPoint("TOPLEFT", 0, -34)
    ui.boardTiles:SetPoint("BOTTOMRIGHT", 0, 40)
    ui.tiles = {}
    local cols, gap = 3, 8
    local tw = math.floor((QM.CONTENT_W - 20 - (cols - 1) * gap) / cols)
    for i, stat in ipairs(TILE_STATS) do
        local t = CreateFrame("Button", nil, ui.boardTiles, QM.BACKDROP_TEMPLATE)
        QM:StyleCard(t)
        t:SetSize(tw, 206)
        t:SetPoint("TOPLEFT", 10 + ((i - 1) % cols) * (tw + gap), -4 - math.floor((i - 1) / cols) * (206 + gap))
        local hl = t:CreateTexture(nil, "HIGHLIGHT")
        hl:SetPoint("TOPLEFT", 3, -3); hl:SetPoint("BOTTOMRIGHT", -3, 3)
        hl:SetColorTexture(1, 0.82, 0, 0.08)
        t.title = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t.title:SetPoint("TOPLEFT", 10, -9)
        t.title:SetText(QM.STAT_TEXT[stat]:upper())
        t.more = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        t.more:SetPoint("TOPRIGHT", -10, -10)
        t.more:SetText("View all >")
        t.rows = {}
        for j = 1, 5 do
            local y = -32 - (j - 1) * 22
            local rank = t:CreateFontString(nil, "OVERLAY", j == 1 and "GameFontNormal" or "GameFontHighlightSmall")
            rank:SetPoint("TOPLEFT", 10, y); rank:SetWidth(18); rank:SetJustifyH("LEFT")
            local name = t:CreateFontString(nil, "OVERLAY", j == 1 and "GameFontHighlight" or "GameFontHighlightSmall")
            name:SetPoint("TOPLEFT", 30, y); name:SetWidth(tw - 100); name:SetJustifyH("LEFT"); name:SetWordWrap(false)
            local val = t:CreateFontString(nil, "OVERLAY", j == 1 and "GameFontNormal" or "GameFontHighlightSmall")
            val:SetPoint("TOPRIGHT", -10, y); val:SetJustifyH("RIGHT")
            t.rows[j] = { rank = rank, name = name, val = val }
        end
        local rule = QM:Rule(t)
        rule:SetPoint("BOTTOMLEFT", 10, 34); rule:SetPoint("BOTTOMRIGHT", -10, 34)
        t.you = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        t.you:SetPoint("BOTTOMLEFT", 10, 13)
        t.you:SetWidth(tw - 20); t.you:SetJustifyH("LEFT")
        t.stat = stat
        t:SetScript("OnClick", function()
            QM.db.board.stat = stat
            ui.boardView = "list"
            ui.boardList.offset = 0
            QM:Changed()
        end)
        ui.tiles[i] = t
    end

    ui.boardList = List(p, -60, {
        { "#", 0, 26 }, { "Player", 28, 150 }, { "Stat", 180, 80 }, { "Games", 262, 46 }, { "W-L", 310, 60 }, { "Win %", 372, 50 },
    }, function(r, a)
        local me = QM:IsMe(a.name)
        r.cells[1]:SetText(a.rank)
        r.cells[2]:SetText((me and "|cffffd100>|r " or "") .. QM:ClassColor(a.class, QM:Short(a.name)))
        r.cells[3]:SetText(statValue(a, QM.db.board.stat))
        r.cells[4]:SetText(a.g)
        r.cells[5]:SetText(a.w .. "-" .. (a.g - a.w))
        r.cells[6]:SetText(QM:Pct(a.w, a.g))
        setButton(r.btn1, nil)
        setButton(r.btn2, "Profile", function() QM:ShowProfile(a.name) end)
    end)

    ui.myProfileBtn = Button(p, "My profile", 100, 22)
    ui.myProfileBtn:SetPoint("BOTTOMLEFT", 10, 12)
    ui.myProfileBtn:SetScript("OnClick", function() QM:ShowProfile(QM:MyName()) end)

    ui.syncBtn = Button(p, "Sync now", 90, 22)
    ui.syncBtn:SetPoint("LEFT", ui.myProfileBtn, "RIGHT", 6, 0)
    ui.syncBtn:SetScript("OnClick", function() QM:RequestSync(); QM:BroadcastProfile(); QM:Print("Asked other Que Me users for this week's matches.") end)
    Tooltip(ui.syncBtn, "Sync now", "Asks other Que Me users on the realm for matches you missed. This also happens on its own after you log in.")

    ui.shareBoardBtn = Button(p, "Share my rank", 120, 22)
    ui.shareBoardBtn:SetPoint("LEFT", ui.syncBtn, "RIGHT", 6, 0)
    ui.shareBoardBtn:SetScript("OnClick", function()
        QM:ShowShare("Share my rank", QM:BoardShareText(boardOpt()))
    end)
    Tooltip(ui.shareBoardBtn, "Share my rank", "Post your place on this board, with the filters you picked, to guild, party or battleground chat. You see the message first.")

    ui.boardStatus = Label(p, "", "GameFontDisableSmall")
    ui.boardStatus:SetPoint("BOTTOMRIGHT", -12, 12)
    ui.boardStatus:SetWidth(QM.CONTENT_W - 350)
    ui.boardStatus:SetJustifyH("RIGHT")
end

------------------------------------------------------------------------
-- History tab
------------------------------------------------------------------------
local HIST_BGS = { "ALL" }
for _, bg in ipairs(ns.BGS) do HIST_BGS[#HIST_BGS + 1] = bg.key end
local HIST_PERIODS = { "ALL", "WEEK", "TODAY" }
local HIST_PERIOD_TEXT = { ALL = "All time", WEEK = "This week", TODAY = "Last 24 hours" }

local function histDate(t)
    if not t then return "?" end
    if QM:Now() - t < 86400 and date("%d", t) == date("%d", QM:Now()) then return "Today " .. date("%H:%M", t) end
    return date("%b %d %H:%M", t)
end

local function BuildHistory(p)
    ui.histFilter = { bg = "ALL", period = "ALL" }
    local card = QM:Card(p, "Your record")
    card:SetPoint("TOPLEFT", 10, -4); card:SetPoint("TOPRIGHT", -10, -4); card:SetHeight(64)
    ui.histSum1 = Label(card, "", "GameFontHighlight")
    ui.histSum1:SetPoint("TOPLEFT", 12, -26)
    ui.histSum2 = Label(card, "", "GameFontHighlightSmall")
    ui.histSum2:SetPoint("TOPLEFT", 12, -44)
    ui.histBG = Button(card, "All battlegrounds", 150, 22)
    ui.histBG:SetPoint("TOPRIGHT", -12, -8)
    ui.histBG:SetScript("OnClick", function() ui.histFilter.bg = cycle(HIST_BGS, ui.histFilter.bg); QM:Changed() end)
    ui.histPeriod = Button(card, "All time", 150, 22)
    ui.histPeriod:SetPoint("TOPRIGHT", ui.histBG, "BOTTOMRIGHT", 0, -4)
    ui.histPeriod:SetScript("OnClick", function() ui.histFilter.period = cycle(HIST_PERIODS, ui.histFilter.period); QM:Changed() end)

    ui.histList = List(p, -76, {
        { "When", 0, 86 }, { "Battleground", 88, 108 }, { "Result", 198, 40 }, { "Damage", 240, 56 },
        { "Healing", 298, 56 }, { "KB", 356, 26 }, { "HK", 384, 28 }, { "Died", 414, 28 }, { "Honor", 444, 44 }, { "Counted", 490, 58 },
    }, function(r, e)
        r.cells[1]:SetText(histDate(e.t))
        r.cells[2]:SetText(QM:BGName(e.bg))
        r.cells[3]:SetText(e.won and "|cff33ff99Won|r" or "|cffff6060Lost|r")
        r.cells[4]:SetText(QM:Num(e.dmg) .. (e.rd == 1 and e.dmg > 0 and " |cffffd100#1|r" or ""))
        r.cells[5]:SetText(QM:Num(e.heal) .. (e.rh == 1 and e.heal > 0 and " |cffffd100#1|r" or ""))
        r.cells[6]:SetText(e.kb); r.cells[7]:SetText(e.hk); r.cells[8]:SetText(e.d)
        r.cells[9]:SetText(e.honor and ("|cffffd100" .. QM:Commas(e.honor) .. "|r") or "|cff888888-|r")
        local ok = QM:HistoryStatus(e)
        r.cells[10]:SetText(ok == true and "|cff33ff99Verified|r" or ok == false and "|cffffd100Waiting|r" or "|cff888888-|r")
        setButton(r.btn1, nil)
        local m = QM.S.matches[e.fp]
        setButton(r.btn2, "Scoreboard", function() QM:ShowScoreboard(e.fp) end, m and m.rows and true or false)
    end)
    -- Rows here aren't players: clicking one opens its scoreboard instead of a profile.
    for _, r in ipairs(ui.histList.rows) do
        r:SetScript("OnMouseUp", function(self, button)
            if button == "LeftButton" and self.item and self.item.fp then QM:ShowScoreboard(self.item.fp) end
        end)
        r:SetScript("OnEnter", function(self)
            local e = self.item
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetText(QM:BGName(e.bg) .. (e.won and "  |cff33ff99Won|r" or "  |cffff6060Lost|r"))
            GameTooltip:AddLine(date("%A %b %d, %H:%M", e.t), 1, 1, 1)
            GameTooltip:AddLine(string.format("Damage #%d and healing #%d of %d players", e.rd or 0, e.rh or 0, e.n or 0), 0.8, 0.8, 0.8)
            if e.honor then GameTooltip:AddLine(QM:Commas(e.honor) .. " honor gained", 1, 0.82, 0) end
            local ok = QM:HistoryStatus(e)
            GameTooltip:AddLine(ok == true and "Verified: counts on the leaderboard."
                or ok == false and "Waiting for a second Que Me player in this match to agree."
                or "Scoreboard no longer stored (kept 3 weeks).", 0.6, 0.6, 0.6, true)
            GameTooltip:AddLine("Click to see the scoreboard", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
    end
    ui.histStatus = Label(p, "", "GameFontDisableSmall")
    ui.histStatus:SetPoint("BOTTOMLEFT", 12, 18)
end

function QM:RefreshHistory()
    local f = ui.histFilter
    ui.histBG:SetText(f.bg == "ALL" and "All battlegrounds" or self:BGName(f.bg))
    ui.histPeriod:SetText(HIST_PERIOD_TEXT[f.period])
    local rows = self:HistoryRows(f.bg, f.period)
    local s = self:HistorySummary(rows)
    if s.games == 0 then
        ui.histSum1:SetText("|cff888888No battlegrounds yet for this filter.|r")
        ui.histSum2:SetText("|cff888888Each battleground you finish with Que Me running shows up here.|r")
    else
        ui.histSum1:SetText(string.format("%d played  ·  |cff33ff99%d won|r  ·  |cffff6060%d lost|r  ·  %s win rate",
            s.games, s.wins, s.games - s.wins, self:Pct(s.wins, s.games)))
        local hon = s.honorGames > 0 and string.format("  ·  |cffffd100%s honor|r (%s a game)",
            self:Commas(s.honor), self:Commas(s.honor / s.honorGames)) or ""
        ui.histSum2:SetText(string.format("Streak %d (best %d)  ·  Avg %s damage, %s healing, %.1f KB, %.1f deaths%s",
            s.streak, s.best, self:Num(math.floor(s.dmg / s.games)), self:Num(math.floor(s.heal / s.games)), s.kb / s.games, s.d / s.games, hon))
    end
    ui.histList:Fill(rows, "Nothing here yet. Play a battleground with Que Me running.")
    ui.histStatus:SetText(#(self.S.history or {}) .. " battlegrounds saved. Scoreboards are kept for 3 weeks.")
end

-- Full scoreboard for one stored match.
function QM:ShowScoreboard(fp)
    local m = self.S.matches[fp]
    if not m or not m.rows then self:Print("That scoreboard is no longer stored."); return end
    if not ui.sb then
        local f = CreateFrame("Frame", "QueMeScoreboard", UIParent, QM.BACKDROP_TEMPLATE)
        QM:StyleWindow(f)
        f:SetSize(620, 440)
        f:SetPoint("CENTER", 0, 40)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetClampedToScreen(true)
        tinsert(UISpecialFrames, "QueMeScoreboard")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -6, -6)
        f.title = Label(f, "", "GameFontNormalLarge")
        f.title:SetPoint("TOPLEFT", 22, -20)
        f.sub = Label(f, "", "GameFontHighlightSmall")
        f.sub:SetPoint("TOPLEFT", 22, -42)
        local body = CreateFrame("Frame", nil, f)
        body:SetPoint("TOPLEFT", 8, -56); body:SetPoint("BOTTOMRIGHT", -8, 0)
        f.list = List(body, 0, {
            { "Player", 0, 150 }, { "Team", 152, 60 }, { "KB", 214, 30 }, { "HK", 246, 34 }, { "Died", 282, 30 },
            { "Damage", 314, 70 }, { "Healing", 386, 70 },
        }, function(r, row)
            r.cells[1]:SetText((QM:IsMe(row.name) and "|cffffd100>|r " or "") .. QM:ClassColor(row.c, QM:Short(row.name)))
            r.cells[2]:SetText(row.f == 0 and "|cffff6060Horde|r" or "|cff4fa3ffAlliance|r")
            r.cells[3]:SetText(row.kb); r.cells[4]:SetText(row.hk); r.cells[5]:SetText(row.d)
            r.cells[6]:SetText(QM:Num(row.dmg)); r.cells[7]:SetText(QM:Num(row.heal))
            setButton(r.btn1, nil); setButton(r.btn2, nil)
        end)
        f.list:SetScript("OnMouseWheel", function(self, delta)
            self.offset = math.max(0, math.min((self.count or 0) - ROWS, self.offset - delta))
            QM:FillScoreboard()
        end)
        ui.sb = f
    end
    ui.sb.fp = fp
    ui.sb.list.offset = 0
    ui.sb:Show()
    self:FillScoreboard()
end

function QM:FillScoreboard()
    local f = ui.sb
    local m = f and self.S.matches[f.fp]
    if not m then return end
    local rows = {}
    for _, r in ipairs(m.rows) do
        rows[#rows + 1] = { name = r.n, c = r.c, f = r.f, kb = r.kb, hk = r.hk, d = r.d, dmg = r.dmg, heal = r.heal }
    end
    table.sort(rows, function(a, b)
        if a.f ~= b.f then return a.f == m.win end
        return (a.dmg + a.heal) > (b.dmg + b.heal)
    end)
    local winner = m.win == 0 and "Horde" or "Alliance"
    f.title:SetText(self:BGName(m.bg):upper())
    f.sub:SetText(string.format("%s  ·  %s won  ·  %d players  ·  %s", date("%b %d %H:%M", m.t or 0), winner, #rows,
        m.ok and "|cff33ff99Verified|r" or "|cffffd100Waiting for a second Que Me player|r"))
    f.list:Fill(rows, "")
end

------------------------------------------------------------------------
-- Options tab
------------------------------------------------------------------------
local function BuildOptions(p)
    local opts = {
        { "autoAccept", "Accept the party invite automatically after a queuer picks me" },
        { "showAllBrackets", "Show queuers from every level bracket (not just mine)" },
        { "scanChat", "Read public chat (all channels, all languages) for queue posts" },
        { "scanGroupFinder", "Read Group Finder results for battleground posts" },
        { "allLanguages", "Make the Group Finder show listings in every language" },
        { "sound", "Play a sound when someone asks for a spot or picks me" },
        { "shareLine", "Add a short \"Que Me (free addon on CurseForge)\" line to whispers and invites I send to players without Que Me" },
    }
    ui.optChecks = {}
    for i, o in ipairs(opts) do
        local c = Check(p, o[2], function(on)
            QM.db[o[1]] = on
            if o[1] == "allLanguages" then QM:ApplyAllLanguages() end
            QM:Changed()
        end)
        c:SetPoint("TOPLEFT", 12, -10 - (i - 1) * 28)
        c.key = o[1]
        ui.optChecks[#ui.optChecks + 1] = c
    end
    local mm = Check(p, "Show minimap button", function(on) QM.db.minimap.hide = not on; QM:UpdateMinimapButton() end)
    mm:SetPoint("TOPLEFT", 12, -10 - #opts * 28)
    ui.mmCheck = mm

    local hide = Check(p, "Hide my profile (takes me off the leaderboard; unhiding starts my leaderboard stats from zero)", function(on)
        QM:SetProfileHidden(on)
    end)
    hide:SetPoint("TOPLEFT", 12, -10 - (#opts + 1) * 28)
    ui.hideCheck = hide

    local function stepper(text, x, y, key, lo, hi, tip)
        local l = Label(p, text, "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", x, y)
        local minus = Button(p, "-", 22, 20); minus:SetPoint("LEFT", l, "RIGHT", 8, 0)
        local val = Label(p, "", "GameFontHighlight"); val:SetPoint("LEFT", minus, "RIGHT", 8, 0)
        local plus = Button(p, "+", 22, 20); plus:SetPoint("LEFT", minus, "RIGHT", 30, 0)
        local function set(n) QM.db[key] = math.max(lo, math.min(hi, n)); QM:Changed() end
        minus:SetScript("OnClick", function() set((QM.db[key] or lo) - 1) end)
        plus:SetScript("OnClick", function() set((QM.db[key] or lo) + 1) end)
        Tooltip(plus, text, tip)
        return val
    end
    local y = -16 - (#opts + 2) * 28
    ui.witText = stepper("Match counts when Que Me players agree:", 16, y, "minWitnesses", 2, 5,
        "How many Que Me players in the same match must report the same scoreboard before it counts (2 to 5). Higher is harder to fake but needs more Que Me users per match.")
    ui.ratioText = stepper("Games to rank on Win ratio:", 340, y, "minRatioGames", 1, 20,
        "Players need this many games this week to show on the Win ratio board (1 to 20).")

    local help = Label(p, "", "GameFontHighlightSmall")
    help:SetPoint("TOPLEFT", 16, -36 - (#opts + 3) * 28)
    help:SetWidth(QM.CONTENT_W - 30)
    help:SetText(
        "|cffffd100How it works|r\n" ..
        "Queuer: stand at a battlemaster (or a world queue point), open the Be the Queuer tab, pick your battlegrounds, max people and tip, then Start queuing. Pick players from the list, then press Join as Group at the battlemaster.\n\n" ..
        "Que Me: choose Healer or DPS and your battlegrounds, then Sign me up. Queuers see you, and you can ask any queuer for a spot. When you're picked you get an invite (accepted for you if the option above is on).\n\n" ..
        "Que Me users talk through a hidden channel, whispers and guild, so it works across layers. Group Finder and chat posts from people without the addon show up too; use Whisper/Invite for them.\n\n" ..
        "Leaderboard: after each battleground, Que Me players in it share the final scoreboard. A match counts once enough of them report the same one. Boards reset at the weekly reset.\n\n" ..
        "Commands: /qm, /qm host, /qm find, /qm group, /qm rate, /qm history, /qm board, /qm bg, /qm bgtest, /qm bgsetup, /qm bgrestore, /qm profile [name], /qm stats, /qm scan, /qm stop, /qm status, /qm guild, /qm minimap")
end

------------------------------------------------------------------------
-- BG Tools tab: timers, enemy frames and battleground settings
------------------------------------------------------------------------
local function BuildBGTools(p)
    local colW = math.floor((QM.CONTENT_W - 36) / 2)

    local left = QM:Card(p, "Timers")
    left:SetPoint("TOPLEFT", 8, -6)
    left:SetSize(colW, 118)
    local function toggle(parent, key, text, tip, y, after)
        local c = Check(parent, text, function(on) QM.db[key] = on; if after then after(on) end; QM:Changed() end)
        c:SetPoint("TOPLEFT", 8, y)
        c.key = key
        if tip then Tooltip(c, text, tip) end
        ui.bgChecks[#ui.bgChecks + 1] = c
        return c
    end
    ui.bgChecks = {}
    toggle(left, "bgTimers", "Base timers and flag carriers",
        "A countdown on every base being taken, colored by the side that takes it, and who has the flag. Click a timer to tell your team in battleground chat, like \"Que Me: Stables will be captured by Horde in 0:42\".", -26)
    toggle(left, "bgPredict", "Win prediction",
        "Works out from the score who reaches the end first, when, the final score, and how many bases you need to win.", -50)
    toggle(left, "bgQueuePop", "Time left to enter a popped queue", nil, -74)

    local en = QM:Card(p, "Enemy frames")
    en:SetPoint("TOPLEFT", left, "BOTTOMLEFT", 0, -8)
    en:SetSize(colW, 176)
    toggle(en, "bgEnemies", "Show enemy frames in battlegrounds",
        "A bar for every enemy player, from the scoreboard. Click one to target them. Health shows when anyone on your team can see them.", -26,
        function() QM:EnemyTick() end)
    toggle(en, "enemyTargets", "Show how many of my team target each enemy", nil, -50)
    toggle(en, "enemyHealers", "Mark healers", "Players with more healing than damage on the scoreboard get a healing icon.", -74)
    local perL = Label(en, "Bars per column:", "GameFontNormalSmall")
    perL:SetPoint("TOPLEFT", 14, -108)
    local minus = Button(en, "-", 22, 20); minus:SetPoint("LEFT", perL, "RIGHT", 8, 0)
    ui.perColText = Label(en, "", "GameFontHighlight"); ui.perColText:SetPoint("LEFT", minus, "RIGHT", 8, 0)
    local plus = Button(en, "+", 22, 20); plus:SetPoint("LEFT", minus, "RIGHT", 30, 0)
    local function setPer(n)
        QM.db.enemyPerCol = math.max(5, math.min(40, n))
        if QM.enemyFrame and QM.enemyFrame:IsShown() then QM:LayoutEnemies() end
        QM:Changed()
    end
    minus:SetScript("OnClick", function() setPer((QM.db.enemyPerCol or 15) - 5) end)
    plus:SetScript("OnClick", function() setPer((QM.db.enemyPerCol or 15) + 5) end)
    local legend = Label(en, "|cffffd100Number|r: your team targeting them   |cffff3333Red edge|r: targeting you", "GameFontDisableSmall")
    legend:SetPoint("TOPLEFT", 14, -140)
    legend:SetWidth(colW - 24)

    local move = Button(p, "Show and move frames", 160, 24)
    move:SetPoint("TOPLEFT", en, "BOTTOMLEFT", 0, -10)
    move:SetScript("OnClick", function() QM:ToggleBGPreview(); QM:Changed() end)
    Tooltip(move, "Show and move frames", "Shows sample timers and enemy frames so you can drag them where you want them. Press again to hide. Same as /qm bgtest.")
    ui.bgMoveBtn = move
    local reset = Button(p, "Reset positions", 120, 24)
    reset:SetPoint("LEFT", move, "RIGHT", 6, 0)
    reset:SetScript("OnClick", function() QM:ResetBGPositions() end)
    local lock = Check(p, "Lock frames", function(on) QM.db.bgLocked = on; QM:Changed() end)
    lock:SetPoint("TOPLEFT", move, "BOTTOMLEFT", 0, -6)
    lock.key = "bgLocked"
    ui.bgChecks[#ui.bgChecks + 1] = lock

    -- Battleground setup
    local set = QM:Card(p, "Battleground setup")
    set:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
    set:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -8, 8)
    local intro = Label(set, "Game settings that help in a battleground. Pick the ones you want, then Apply. Restore puts your own back.", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", 10, -26)
    intro:SetWidth(colW - 20)
    ui.cvarChecks = {}
    local y = -58
    for _, c in ipairs(QM:AvailableBGCVars()) do
        local name = c[1]
        local cb = Check(set, c[3], function(on) QM:BGSetupDB().picks[name] = on; QM:Changed() end)
        cb:SetPoint("TOPLEFT", 8, y)
        cb.label:SetWidth(colW - 50)
        cb.label:SetJustifyH("LEFT")
        cb.label:SetWordWrap(false)
        cb.cvar = name
        cb.value = c[2]
        cb:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(c[3])
            GameTooltip:AddLine(string.format("Setting %s: yours is %s, battlegrounds use %s.", name,
                tostring((C_CVar and C_CVar.GetCVar and C_CVar.GetCVar(name)) or (GetCVar and GetCVar(name)) or "?"), c[2]), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        cb:HookScript("OnLeave", function() GameTooltip:Hide() end)
        ui.cvarChecks[#ui.cvarChecks + 1] = cb
        y = y - 24
    end
    local auto = Check(set, "Apply on entering a battleground, restore on leaving", function(on)
        QM:BGSetupDB().auto = on; QM:Changed()
    end)
    auto:SetPoint("TOPLEFT", 8, y - 6)
    auto.label:SetWidth(colW - 50)
    ui.cvarAuto = auto
    local tab = Check(set, "Tab targets enemy players only (skips pets and totems)", function(on)
        QM.db.tabPlayersOnly = on
        QM:UpdateTabTargeting()
        if on and QM.tabPending then QM:Print("Tab targeting changes when combat ends.") end
        QM:Changed()
    end)
    tab:SetPoint("TOPLEFT", 8, y - 30)
    tab.label:SetWidth(colW - 50)
    tab.label:SetWordWrap(false)
    tab.key = "tabPlayersOnly"
    Tooltip(tab, "Tab targets enemy players only",
        "In battlegrounds, the keys you use for Target Nearest Enemy (Tab) and Target Previous Enemy pick enemy players only, so you never tab onto a pet, totem or guardian. Your key bindings aren't changed: it switches back when you leave the battleground or untick this. Takes effect right away, no need to press Apply.")
    ui.bgChecks[#ui.bgChecks + 1] = tab
    local apply = Button(set, "Apply now", 110, 24)
    apply:SetPoint("BOTTOMLEFT", 10, 30)
    apply:SetScript("OnClick", function() QM:ApplyBGSetup() end)
    local restore = Button(set, "Restore mine", 110, 24)
    restore:SetPoint("LEFT", apply, "RIGHT", 6, 0)
    restore:SetScript("OnClick", function() QM:RestoreBGSetup() end)
    ui.cvarStatus = Label(set, "", "GameFontDisableSmall")
    ui.cvarStatus:SetPoint("BOTTOMLEFT", 12, 12)
    ui.cvarStatus:SetWidth(colW - 20)
end

function QM:RefreshBGTools()
    local db = self.db
    for _, c in ipairs(ui.bgChecks) do c:SetChecked(db[c.key] and true or false) end
    ui.perColText:SetText(db.enemyPerCol or 15)
    ui.bgMoveBtn:SetText(self.BT.preview and "Hide sample frames" or "Show and move frames")
    local s = self:BGSetupDB()
    for _, c in ipairs(ui.cvarChecks) do c:SetChecked(s.picks[c.cvar] and true or false) end
    ui.cvarAuto:SetChecked(s.auto and true or false)
    ui.cvarStatus:SetText(self:BGSetupApplied() and "|cff33ff99Battleground settings are on.|r Restore mine puts yours back."
        or "Your own settings are in use.")
end

------------------------------------------------------------------------
-- General tab: quick options, my week, achievements
------------------------------------------------------------------------
local function Tile(parent, x, y, w, labelText)
    local t = CreateFrame("Frame", nil, parent, QM.BACKDROP_TEMPLATE)
    QM:StyleCard(t, 0.9)
    t:SetSize(w, 50)
    t:SetPoint("TOPLEFT", x, y)
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t.label:SetPoint("TOPLEFT", 9, -8)
    t.label:SetText(labelText:upper())
    t.value = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    t.value:SetPoint("TOPLEFT", 9, -24)
    return t
end

local function BuildGeneral(p)
    local CW = QM.CONTENT_W
    local LW = 300
    local RW = CW - LW - 8

    -- Quick options
    local q = QM:Card(p, "Quick options")
    q:SetPoint("TOPLEFT", 0, 0); q:SetSize(LW, 256)
    local rl = Label(q, "I play:", "GameFontHighlightSmall")
    rl:SetPoint("TOPLEFT", 12, -34)
    ui.gHeal = Check(q, "|cff33ff99Healer|r", function() QM.db.role = "HEAL"; if QM.seeking then QM:BroadcastSeek(false) end; QM:ProfileChanged(); QM:Changed() end)
    ui.gHeal:SetPoint("TOPLEFT", 60, -28)
    ui.gDps = Check(q, "|cffff6060DPS|r", function() QM.db.role = "DPS"; if QM.seeking then QM:BroadcastSeek(false) end; QM:ProfileChanged(); QM:Changed() end)
    ui.gDps:SetPoint("LEFT", ui.gHeal, "RIGHT", 60, 0)

    ui.gSeek = Button(q, "Sign me up", 132, 24)
    ui.gSeek:SetPoint("TOPLEFT", 12, -60)
    ui.gSeek:SetScript("OnClick", function() if QM.seeking then QM:StopSeeking() else QM:StartSeeking() end end)
    Tooltip(ui.gSeek, "Sign up as Que Me", "Uses the battlegrounds picked on the Find a Queuer tab.")
    local host = Button(q, "Be the Queuer", 132, 24)
    host:SetPoint("LEFT", ui.gSeek, "RIGHT", 8, 0)
    host:SetScript("OnClick", function() QM:ShowTab("host") end)

    local quick = {
        { "autoAccept", "Accept the invite when a queuer picks me" },
        { "sound", "Sound when someone asks or picks me" },
        { "showAllBrackets", "Show queuers from every bracket" },
        { "scanChat", "Read public chat for queue posts" },
    }
    ui.gChecks = {}
    for i, o in ipairs(quick) do
        local c = Check(q, o[2], function(on) QM.db[o[1]] = on; QM:Changed() end)
        c:SetPoint("TOPLEFT", 10, -94 - (i - 1) * 24)
        c.key = o[1]
        ui.gChecks[i] = c
    end
    ui.gMinimap = Check(q, "Show minimap button", function(on) QM.db.minimap.hide = not on; QM:UpdateMinimapButton() end)
    ui.gMinimap:SetPoint("TOPLEFT", 10, -94 - #quick * 24)
    ui.gHide = Check(q, "Hide my profile", function(on) QM:SetProfileHidden(on) end)
    ui.gHide:SetPoint("TOPLEFT", 10, -94 - (#quick + 1) * 24)
    Tooltip(ui.gHide, "Hide my profile", "Takes you off the leaderboard and hides your stats and gear. Unhiding starts your leaderboard stats from zero.")

    -- My stats
    local st = QM:Card(p, "Your week")
    st:SetPoint("TOPLEFT", LW + 8, 0); st:SetSize(RW, 256)
    local tw = math.floor((RW - 28) / 3)
    ui.gTiles = {
        games = Tile(st, 10, -30, tw, "Games"),
        win = Tile(st, 14 + tw, -30, tw, "Win rate"),
        ilvl = Tile(st, 18 + 2 * tw, -30, tw, "Item level"),
        dmg = Tile(st, 10, -86, tw, "Damage"),
        heal = Tile(st, 14 + tw, -86, tw, "Healing"),
        kb = Tile(st, 18 + 2 * tw, -86, tw, "Killing blows"),
    }
    ui.gStats = Label(st, "", "GameFontHighlightSmall")
    ui.gStats:SetPoint("TOPLEFT", 12, -146)
    ui.gStats:SetWidth(RW - 24)
    ui.gStats:SetSpacing(4)
    local bw = math.floor((RW - 32) / 3)
    local prof = Button(st, "My profile", bw, 22)
    prof:SetPoint("BOTTOMLEFT", 10, 10)
    prof:SetScript("OnClick", function() QM:ShowProfile(QM:MyName()) end)
    local board = Button(st, "Leaderboard", bw, 22)
    board:SetPoint("LEFT", prof, "RIGHT", 6, 0)
    board:SetScript("OnClick", function() QM:ShowTab("board") end)
    local guild = Button(st, "Tell my guild", bw, 22)
    guild:SetPoint("LEFT", board, "RIGHT", 6, 0)
    guild:SetScript("OnClick", function() QM:ShowShare("Tell my guild", QM.GUILD_TEXT, true) end)
    Tooltip(guild, "Tell my guild", "Que Me works best when your guildmates have it too. Shows a short message about Que Me to post in guild chat. Same as /qm guild.")

    -- Achievements
    local ac = QM:Card(p, "Achievements")
    ac:SetPoint("TOPLEFT", 0, -264); ac:SetPoint("RIGHT", 0, 0); ac:SetHeight(150)
    ui.gAchCount = Label(ac, "", "GameFontNormalSmall")
    ui.gAchCount:SetPoint("TOPRIGHT", -12, -9)
    ui.gAchCount:SetJustifyH("RIGHT")
    local per = 11
    local size, gap = 36, math.floor((CW - 24 - per * 36) / (per - 1))
    ui.gAch = {}
    for i, a in ipairs(QM.ACHIEVEMENTS) do
        local b = CreateFrame("Frame", nil, ac, QM.BACKDROP_TEMPLATE)
        b:SetSize(size, size)
        b:SetPoint("TOPLEFT", 12 + ((i - 1) % per) * (size + gap), -30 - math.floor((i - 1) / per) * (size + 8))
        QM:StyleCard(b, 1)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetPoint("TOPLEFT", 3, -3); b.tex:SetPoint("BOTTOMRIGHT", -3, 3)
        b.tex:SetTexture("Interface\\Icons\\" .. a[4])
        b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.a = a
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(self)
            local A = QM.AchievementData()
            local when = A and A.unlocked[self.a[1]]
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.a[2], when and 1 or 0.6, when and 0.82 or 0.6, when and 0 or 0.6)
            GameTooltip:AddLine(self.a[3], 1, 1, 1, true)
            if when then
                GameTooltip:AddLine("Unlocked " .. date("%b %d", when), 0.2, 1, 0.6)
            else
                local cur, goal = QM:AchievementProgress(self.a), self.a[6]
                if goal > 1 then
                    local fmt = goal >= 1000 and QM:Num(cur) .. " / " .. QM:Num(goal) or (cur .. " / " .. goal)
                    GameTooltip:AddLine("Progress: " .. fmt, 0.8, 0.8, 0.8)
                end
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ui.gAch[i] = b
    end
    ui.gBests = Label(ac, "", "GameFontHighlightSmall")
    ui.gBests:SetPoint("BOTTOMLEFT", 12, 26)
    ui.gBests:SetWidth(CW - 24)
    ui.gStreak = Label(ac, "", "GameFontHighlightSmall")
    ui.gStreak:SetPoint("BOTTOMLEFT", 12, 10)
    ui.gStreak:SetWidth(CW - 24)

    -- Honor and marks
    local hm = QM:Card(p, "Honor and marks")
    hm:SetPoint("TOPLEFT", ac, "BOTTOMLEFT", 0, -8); hm:SetPoint("BOTTOMRIGHT", 0, 0)
    ui.hIcon = hm:CreateTexture(nil, "ARTWORK")
    ui.hIcon:SetSize(18, 18)
    ui.hIcon:SetPoint("TOPLEFT", 12, -28)
    ui.hIcon:SetTexture("Interface\\Icons\\INV_BannerPVP_02")
    ui.hIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    ui.hBar = CreateFrame("StatusBar", nil, hm)
    ui.hBar:SetSize(110, 12)
    ui.hBar:SetPoint("LEFT", ui.hIcon, "RIGHT", 6, 0)
    ui.hBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    ui.hBar:SetStatusBarColor(0.85, 0.6, 0.15)
    ui.hBar:SetMinMaxValues(0, 1)
    local hbg = ui.hBar:CreateTexture(nil, "BACKGROUND"); hbg:SetAllPoints(); hbg:SetColorTexture(0, 0, 0, 0.5)
    ui.hText = Label(hm, "", "GameFontHighlightSmall")
    ui.hText:SetPoint("LEFT", ui.hBar, "RIGHT", 8, 0)
    ui.hText:SetPoint("RIGHT", hm, "RIGHT", -12, 0)
    ui.hText:SetWordWrap(false)
    ui.marks = {}
    for i, m in ipairs(QM.MARKS) do
        local b = CreateFrame("Frame", nil, hm)
        b:SetSize(110, 20)
        b:SetPoint("TOPLEFT", 12 + (i - 1) * 118, -52)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(18, 18); b.icon:SetPoint("LEFT")
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.text = Label(b, "", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.mark = m
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.mark.item)
            else GameTooltip:SetText(QM:BGName(self.mark.key) .. " Mark of Honor") end
            GameTooltip:AddLine("In your bags and bank.", 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ui.marks[i] = b
    end
    ui.hHK = Label(hm, "", "GameFontDisableSmall")
    ui.hHK:SetPoint("TOPLEFT", 12 + #QM.MARKS * 118, -55)
    ui.hHK:SetPoint("RIGHT", hm, "RIGHT", -12, 0)
end

function QM:RefreshGeneral()
    local db = self.db
    ui.gHeal:SetChecked(db.role == "HEAL")
    ui.gDps:SetChecked(db.role ~= "HEAL")
    ui.gSeek:SetText(self.seeking and "Stop (signed up)" or "Sign me up")
    for _, c in ipairs(ui.gChecks) do c:SetChecked(db[c.key] and true or false) end
    ui.gMinimap:SetChecked(not db.minimap.hide)
    ui.gHide:SetChecked(db.hideProfile and true or false)

    local me = self:MyName()
    local wk = self:WeeklyTotals()[me]
    local T = ui.gTiles
    T.games.value:SetText(wk and (wk.g .. "  |cff888888" .. wk.w .. "-" .. (wk.g - wk.w) .. "|r") or "0")
    T.win.value:SetText(wk and self:Pct(wk.w, wk.g) or "-")
    T.dmg.value:SetText(wk and self:Num(wk.dmg) or "-")
    T.heal.value:SetText(wk and self:Num(wk.heal) or "-")
    T.kb.value:SetText(wk and tostring(wk.kb) or "-")
    local avg = self.GearAverage and self:GearAverage(self:GetGear(me))
    T.ilvl.value:SetText(avg and string.format("%.1f", avg) or "-")

    local lines = {}
    local br = self:Bracket()
    local rows = self:BoardRows({ stat = "w", bracket = br })
    for _, a in ipairs(rows) do
        if a.name == me then
            lines[#lines + 1] = string.format("Leaderboard: |cffffd100#%d|r of %d by wins in bracket %s", a.rank, #rows, self:BracketText(br))
        end
    end
    if #lines == 0 then lines[1] = "Not on this week's leaderboard yet. Play a battleground with another Que Me user." end
    local ws = self:WeekStart()
    lines[#lines + 1] = string.format("Verified matches this week: %d  ·  Resets in %s", self:VerifiedThisWeek(), self:Duration(ws + 7 * 86400 - self:Now()))
    lines[#lines + 1] = string.format("Queuers listed right now: %d  ·  Network: %s", self:CountListings(), self:NetworkStatus())
    ui.gStats:SetText(table.concat(lines, "\n"))

    -- Achievements
    local A = self.AchievementData()
    local n = 0
    for _, b in ipairs(ui.gAch) do
        local got = A and A.unlocked[b.a[1]]
        if got then n = n + 1 end
        b.tex:SetDesaturated(not got)
        b.tex:SetAlpha(got and 1 or 0.35)
        if got and b.SetBackdropBorderColor then b:SetBackdropBorderColor(1, 0.82, 0, 1) else QM:StyleCard(b, 1) end
    end
    ui.gAchCount:SetText(n .. " / " .. #ui.gAch .. " unlocked")

    -- Honor and marks
    local H = self:HonorInfo()
    if H.icon then ui.hIcon:SetTexture(H.icon) end
    if H.honor then
        ui.hBar:SetValue(math.min(1, H.honor / H.max))
        local t = string.format("|cffffd100%s|r / %s honor", self:Commas(H.honor), self:Commas(H.max))
        if H.honor >= H.max then t = t .. "  |cffff6060capped: spend some|r" end
        t = t .. string.format("  ·  Session: |cffffd100+%s|r", self:Commas(H.gained))
        t = t .. (H.perHour and string.format(", |cffffd100%s per hour|r", self:Commas(H.perHour)) or ", per hour after 5 min")
        ui.hText:SetText(t)
    else
        ui.hBar:SetValue(0)
        ui.hText:SetText("|cff888888Honor shows here once the game reports it.|r")
    end
    for _, m in ipairs(self:MarkCounts()) do
        for _, b in ipairs(ui.marks) do
            if b.mark.key == m.key then
                b.icon:SetTexture(m.icon)
                b.text:SetText(string.format("%s  |cffffd100%d|r", m.key, m.count))
                b.icon:SetDesaturated(m.count == 0)
            end
        end
    end
    local hk = {}
    if H.hkToday then hk[#hk + 1] = H.hkToday .. " HKs today" end
    if H.hkLife then hk[#hk + 1] = self:Num(H.hkLife) .. " lifetime" end
    ui.hHK:SetText(table.concat(hk, "  ·  "))
    if A then
        ui.gBests:SetText(string.format("|cffffd100Best in one battleground:|r  %s damage  ·  %s healing  ·  %d killing blows  ·  %d honorable kills",
            self:Num(A.best.dmg), self:Num(A.best.heal), A.best.kb or 0, A.best.hk or 0))
        ui.gStreak:SetText(string.format("|cffffd100Win streak:|r  %d now  ·  best %d  ·  %d wins from %d battlegrounds",
            A.streak, A.bestStreak, A.wins, A.games))
    end
end

------------------------------------------------------------------------
-- Group Finder helper: the description to paste, and the steps.
------------------------------------------------------------------------
function QM:ShowGroupFinderHelper()
    if not ui.gf then
        local f = CreateFrame("Frame", "QueMeGroupFinderHelper", UIParent, QM.BACKDROP_TEMPLATE)
        QM:StyleWindow(f)
        f:SetSize(440, 250)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetClampedToScreen(true)
        tinsert(UISpecialFrames, "QueMeGroupFinderHelper")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -6, -6)
        local title = Label(f, "LIST IN GROUP FINDER", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 22, -20)
        local steps = Label(f, "", "GameFontHighlightSmall")
        steps:SetPoint("TOPLEFT", 22, -46)
        steps:SetWidth(396)
        steps:SetSpacing(3)
        steps:SetText(
            "1. Open the Group Finder (the eye button, or your Group Finder key) and choose |cffffd100Battlegrounds|r.\n" ..
            "2. Tick the battlegrounds you're queuing.\n" ..
            "3. Type this in the description box (the game doesn't allow pasting there), then press List:")
        local box = QM:Card(f)
        box:SetPoint("TOPLEFT", 18, -112); box:SetPoint("TOPRIGHT", -18, -112); box:SetHeight(64)
        local e = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        e:SetPoint("TOPLEFT", 12, -10); e:SetPoint("BOTTOMRIGHT", -12, 10)
        e:SetJustifyH("CENTER"); e:SetJustifyV("MIDDLE")
        f.edit = e
        f.status = Label(f, "", "GameFontHighlightSmall")
        f.status:SetPoint("TOPLEFT", 22, -188)
        f.status:SetWidth(396)
        local done = Button(f, "Done", 90, 22)
        done:SetPoint("BOTTOMRIGHT", -18, 16)
        done:SetScript("OnClick", function() f:Hide() end)
        local note = Label(f, "The description is optional: Que Me users see your listing either way.", "GameFontDisableSmall")
        note:SetPoint("BOTTOMLEFT", 22, 22)
        note:SetWidth(290)
        f:SetScript("OnUpdate", function(self, elapsed)
            self.t = (self.t or 0) + elapsed
            if self.t < 1 then return end
            self.t = 0
            self.status:SetText(QM:IsListedInGroupFinder() and "|cff33ff99You're listed in the Group Finder.|r"
                or "|cffaaaaaaNot listed yet.|r")
        end)
        ui.gf = f
    end
    local f = ui.gf
    if not self.hosting then
        self:Print("Tip: press Start queuing too, so Que Me users can find and ask you.")
    end
    f.edit:SetText(self:GroupFinderShortText())
    f.t = 1
    f:Show()
end

------------------------------------------------------------------------
-- Main frame
------------------------------------------------------------------------
local function sortedListings()
    local out = {}
    local myBracket = QM:Bracket()
    for _, e in pairs(QM.listings) do
        local okBracket = QM.db.showAllBrackets or not e.bracket or e.bracket == myBracket
        local okBG = e.bgs == 0 or QM.db.seekBGs == 0 or band(e.bgs, QM.db.seekBGs) ~= 0
        if okBracket and okBG then out[#out + 1] = e end
    end
    local rank = { addon = 1, lfg = 2, chat = 3 }
    table.sort(out, function(a, b)
        if a.source ~= b.source then return rank[a.source] < rank[b.source] end
        return (a.time or 0) > (b.time or 0)
    end)
    return out
end

local function sortedPlayers()
    local out = {}
    local filter = ui.roleFilterValue or "ALL"
    local myBracket = QM:Bracket()
    for _, pl in pairs(QM.players) do
        local okRole = filter == "ALL" or pl.role == filter
        local okBracket = not pl.bracket or pl.bracket == myBracket or QM.db.showAllBrackets
        if okRole and okBracket then out[#out + 1] = pl end
    end
    local rank = { joined = 1, invited = 2, applied = 3, available = 4, lfg = 5, chat = 6 }
    table.sort(out, function(a, b)
        local ra, rb = rank[a.status] or 9, rank[b.status] or 9
        if ra ~= rb then return ra < rb end
        if a.role ~= b.role then return a.role == "HEAL" end
        return (a.time or 0) > (b.time or 0)
    end)
    return out
end

-- Sidebar tabs: key, label, icon, one-line description shown above the panel.
local TABS = {
    { "general", "General", "Interface\\Icons\\INV_Misc_Book_09", "Quick options, your week and achievements." },
    { "find", "Find a Queuer", "Interface\\Icons\\INV_BannerPVP_02", "Sign up as Healer or DPS and ask a queuer for a spot." },
    { "host", "Be the Queuer", "Interface\\Icons\\Ability_Warrior_BattleShout", "At a battlemaster? Pick who joins your queue group." },
    { "group", "My Group", "Interface\\Icons\\Ability_Warrior_RallyingCry", "Your group, the queue, and rating your teammates." },
    { "board", "Leaderboard", "Interface\\Icons\\INV_Misc_Coin_01", "This week's boards. Click a tile to see the whole board." },
    { "history", "History", "Interface\\Icons\\INV_Scroll_03", "Every battleground you've played. Click one to see its scoreboard." },
    { "profile", "Profiles", "Interface\\Icons\\INV_Chest_Plate06", "Records, reputation and gear. Click any player in a list to open theirs." },
    { "bgtools", "BG Tools", "Interface\\Icons\\INV_Misc_PocketWatch_01", "Timers, enemy frames and battleground settings." },
    { "options", "Options", "Interface\\Icons\\INV_Misc_Gear_01", "Settings, and how Que Me works." },
}
QM.TABS = TABS

function QM:ShowTab(name)
    if not ui.panels[name] then name = "general" end
    ui.tab = name
    for key, panel in pairs(ui.panels) do panel:SetShown(key == name) end
    for key, b in pairs(ui.tabs) do b:SetTabSelected(key == name) end
    for _, def in ipairs(TABS) do
        if def[1] == name then ui.pageTitle:SetText(def[2]); ui.pageSub:SetText(def[4]) end
    end
    self:RefreshUI()
end

local SIDE_W = 176
local TAB_H = 36

local function TabButton(parent, def, index)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(SIDE_W - 12, TAB_H)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -64 - (index - 1) * (TAB_H + 2))

    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    b.sel:SetColorTexture(0.85, 0.6, 0.15, 0.22)
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT"); b.bar:SetWidth(4)
    b.bar:SetColorTexture(1, 0.82, 0, 0.9)
    local line = b:CreateTexture(nil, "BACKGROUND")
    line:SetPoint("BOTTOMLEFT", 8, -1); line:SetPoint("BOTTOMRIGHT", -8, -1); line:SetHeight(1)
    line:SetColorTexture(1, 1, 1, 0.07)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.07)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(24, 24)
    b.icon:SetPoint("LEFT", 12, 0)
    b.icon:SetTexture(def[3])
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 10, 0)
    b.text:SetText(def[2])

    b.badge = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.badge:SetPoint("RIGHT", -8, 0)

    function b:SetTabSelected(on)
        self.sel:SetShown(on); self.bar:SetShown(on)
        if on then self.text:SetTextColor(1, 1, 1) else self.text:SetTextColor(1, 0.82, 0) end
        self.icon:SetDesaturated(not on)
        self.icon:SetAlpha(on and 1 or 0.8)
    end
    b:SetScript("OnClick", function() QM:ShowTab(def[1]) end)
    return b
end

function QM:InitUI()
    local f = CreateFrame("Frame", "QueMeFrame", UIParent, QM.BACKDROP_TEMPLATE)
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:SetFrameStrata("DIALOG")
    f:Hide()
    tinsert(UISpecialFrames, "QueMeFrame")
    QM:StyleWindow(f)
    QM:TitlePlate(f, "Que Me")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    local ver = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ver:SetPoint("RIGHT", close, "LEFT", -4, 0)
    ver:SetText(QM.version == "dev build" and QM.version or ("v" .. QM.version))
    ui.frame = f

    -- Sidebar
    local side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT", 12, -30)
    side:SetPoint("BOTTOMLEFT", 12, 12)
    side:SetWidth(SIDE_W)
    local sbg = side:CreateTexture(nil, "BACKGROUND")
    sbg:SetAllPoints()
    sbg:SetColorTexture(0.03, 0.025, 0.02, 0.75)
    local edge = side:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT"); edge:SetWidth(2)
    local bz = QM.COLORS.bronze
    edge:SetColorTexture(bz[1], bz[2], bz[3], 0.7)
    ui.side = side

    local logo = side:CreateTexture(nil, "ARTWORK")
    logo:SetSize(40, 40)
    logo:SetPoint("TOPLEFT", 10, -10)
    logo:SetTexture("Interface\\Icons\\INV_BannerPVP_02")
    logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local name = side:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    name:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, -3)
    name:SetText("Que Me")
    local tag = side:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    tag:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
    tag:SetText("Battleground queues")
    local srule = QM:Rule(side)
    srule:SetPoint("TOPLEFT", 8, -58); srule:SetPoint("TOPRIGHT", -8, -58)

    ui.tabs, ui.panels = {}, {}
    for i, def in ipairs(TABS) do
        ui.tabs[def[1]] = TabButton(side, def, i)
        local panel = CreateFrame("Frame", nil, f)
        panel:SetPoint("TOPLEFT", side, "TOPRIGHT", 4, -36)
        panel:SetPoint("BOTTOMRIGHT", -12, 12)
        ui.panels[def[1]] = panel
    end

    -- Status block at the bottom of the sidebar.
    ui.sideStatus = side:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.sideStatus:SetPoint("BOTTOMLEFT", 12, 52)
    ui.sideStatus:SetWidth(SIDE_W - 20)
    ui.sideStatus:SetJustifyH("LEFT")
    ui.sideName = side:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ui.sideName:SetPoint("BOTTOMLEFT", 12, 26)
    ui.sideName:SetJustifyH("LEFT")
    ui.sideLevel = side:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.sideLevel:SetPoint("BOTTOMLEFT", 12, 12)
    ui.sideLevel:SetJustifyH("LEFT")
    local me = CreateFrame("Button", nil, side)
    me:SetPoint("BOTTOMLEFT", 6, 6); me:SetSize(SIDE_W - 12, 40)
    local mhl = me:CreateTexture(nil, "HIGHLIGHT"); mhl:SetAllPoints(); mhl:SetColorTexture(1, 1, 1, 0.06)
    me:SetScript("OnClick", function() QM:ShowProfile(QM:MyName()) end)
    Tooltip(me, "My profile", "Your record, reputation and gear as other Que Me users see them.")

    -- Page heading
    ui.pageTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    ui.pageTitle:SetPoint("TOPLEFT", side, "TOPRIGHT", 14, -8)
    ui.pageSub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.pageSub:SetPoint("LEFT", ui.pageTitle, "RIGHT", 12, -1)
    ui.pageSub:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    ui.pageSub:SetJustifyH("LEFT")
    ui.pageSub:SetWordWrap(false)
    local rule = QM:Rule(f)
    rule:SetPoint("TOPLEFT", side, "TOPRIGHT", 10, -32)
    rule:SetPoint("RIGHT", f, "RIGHT", -14, 0)

    BuildGeneral(ui.panels.general)
    BuildFind(ui.panels.find)
    BuildHost(ui.panels.host)
    BuildGroup(ui.panels.group)
    BuildBoard(ui.panels.board)
    BuildHistory(ui.panels.history)
    QM:BuildProfilePanel(ui.panels.profile)
    BuildBGTools(ui.panels.bgtools)
    BuildOptions(ui.panels.options)

    f:SetScript("OnShow", function() QM:RefreshUI() end)
    QM:CreateMinimapButton()
    QM:ShowTab("general")
end

-- Sidebar badges and status; cheap, so it runs on every refresh.
function QM:RefreshSidebar()
    local asked, picked = 0, 0
    if self.hosting then
        for _, pl in pairs(self.players) do
            if pl.status == "applied" then asked = asked + 1 end
        end
    end
    for _, a in pairs(self.applied) do
        if a.status == "accepted" then picked = picked + 1 end
    end
    local n = self:CountListings()
    ui.tabs.find.badge:SetText(picked > 0 and "|cff33ff99Picked!|r" or (n > 0 and ("|cffaaaaaa" .. n .. "|r") or ""))
    ui.tabs.host.badge:SetText(self.hosting and (asked > 0 and ("|cffffd100" .. asked .. " new|r")
        or ("|cff33ff99" .. self:GroupSize() .. "/" .. (self.db.hostMax or 5) .. "|r")) or "")

    local g = self.QueMeGroup and self:QueMeGroup()
    local gn = 0
    if g then for _ in pairs(g.members) do gn = gn + 1 end end
    ui.tabs.group.badge:SetText(g and ("|cff33ff99" .. (gn + 1) .. "|r") or "")

    local lines = {}
    if self.hosting then lines[#lines + 1] = "|cff33ff99*|r Queuing (" .. self:GroupSize() .. "/" .. (self.db.hostMax or 5) .. ")" end
    if self.seeking then lines[#lines + 1] = "|cff33ff99*|r Signed up as " .. (self.db.role == "HEAL" and "Healer" or "DPS") end
    if #lines == 0 then lines[1] = "|cff888888Not queuing or signed up|r" end
    lines[#lines + 1] = "|cff888888Network: " .. self:NetworkStatus() .. "|r"
    ui.sideStatus:SetText(table.concat(lines, "\n"))

    local _, classFile = UnitClass("player")
    local className = self.ClassName and self:ClassName(classFile) or ""
    ui.sideName:SetText(self:ClassColor(classFile, self:MyName() or ""))
    ui.sideLevel:SetText("Level " .. (UnitLevel("player") or "?") .. " " .. (className or "") .. "  |cff888888(" .. self:BracketText(self:Bracket()) .. ")|r")
end

function QM:ShowUI(tab)
    if not ui.frame then return end
    ui.frame:Show()
    self:ShowTab(tab or ui.tab or "general")
end

function QM:ToggleUI()
    if not ui.frame then return end
    if ui.frame:IsShown() then ui.frame:Hide() else self:ShowUI() end
end

function QM:RefreshUI()
    if not ui.frame or not ui.frame:IsShown() then return end
    self:RefreshSidebar()
    if ui.tab == "profile" then self:RefreshProfile() end
    local db = self.db
    local net = "Network: " .. self:NetworkStatus() .. "  |  Bracket " .. self:BracketText(self:Bracket())

    if ui.tab == "general" then
        self:RefreshGeneral()
    elseif ui.tab == "find" then
        ui.heal:SetChecked(db.role == "HEAL")
        ui.dps:SetChecked(db.role ~= "HEAL")
        for _, c in ipairs(ui.seekChecks) do c:SetChecked(band(db.seekBGs, c.bit) ~= 0) end
        if not ui.seekNote:HasFocus() then ui.seekNote:SetText(db.seekNote or "") end
        ui.seekBtn:SetText(self.seeking and "Stop (signed up)" or "Sign me up")
        ui.findList:Fill(sortedListings(), "No queuers found yet. Press Refresh, or Sign me up so queuers can find you.")
        ui.findStatus:SetText(net)
    elseif ui.tab == "host" then
        for _, c in ipairs(ui.hostChecks) do c:SetChecked(band(db.hostBGs, c.bit) ~= 0) end
        ui.maxText:SetText(db.hostMax or 5)
        if not ui.tipBox:HasFocus() then ui.tipBox:SetText(tostring(db.hostTip or 0)) end
        if not ui.hostNote:HasFocus() then ui.hostNote:SetText(db.hostNote or "") end
        ui.hostBtn:SetText(self.hosting and "Stop queuing" or "Start queuing")
        ui.roleFilter:SetText(ROLE_FILTER_TEXT[ui.roleFilterValue or "ALL"])
        ui.lfgBtn:SetText(self:IsListedInGroupFinder() and "|cff33ff99Listed|r in Group Finder" or "List in Group Finder")
        ui.hostList:Fill(self.hosting and sortedPlayers() or {},
            self.hosting and "Nobody signed up yet. Players who sign up or ask you show here."
            or "Press Start queuing to see who wants a queue.")
        ui.hostStatus:SetText(string.format("Group %d/%d  |  %s", self:GroupSize(), db.hostMax or 5, net))
    elseif ui.tab == "group" then
        self:RefreshGroupTab()
    elseif ui.tab == "history" then
        self:RefreshHistory()
    elseif ui.tab == "board" then
        for _, b in ipairs(ui.boardBtns) do b:SetText(b.def[3](db.board[b.def[1]])) end
        local tiles = ui.boardView ~= "list"
        ui.boardTiles:SetShown(tiles)
        ui.boardList:SetShown(not tiles)
        ui.boardTitle:SetShown(not tiles)
        ui.boardBack:SetShown(not tiles)
        ui.shareBoardBtn:SetShown(not tiles)
        if tiles then
            local me = self:MyName()
            local base = boardOpt()
            for _, t in ipairs(ui.tiles) do
                base.stat = t.stat
                local rows = self:BoardRows(base)
                for j, row in ipairs(t.rows) do
                    local a = rows[j]
                    row.rank:SetText(a and (j .. ".") or "")
                    row.name:SetText(a and ((self:IsMe(a.name) and "|cffffd100>|r " or "") .. self:ClassColor(a.class, self:Short(a.name))) or "")
                    row.val:SetText(a and statValue(a, t.stat) or "")
                end
                if #rows == 0 then t.rows[1].name:SetText("|cff888888Nobody yet this week|r") end
                local mine
                for _, a in ipairs(rows) do if a.name == me then mine = a; break end end
                if self.db.hideProfile then
                    t.you:SetText("|cff888888You: hidden|r")
                elseif mine then
                    t.you:SetText(string.format("|cffffd100You: #%d|r of %d  ·  %s", mine.rank, #rows, statValue(mine, t.stat)))
                else
                    t.you:SetText(t.stat == "ratio" and ("|cff888888You: needs " .. (db.minRatioGames or 5) .. "+ games this week|r")
                        or "|cff888888You: not on this board yet|r")
                end
            end
            ui.boardStatus:SetText(string.format("Resets in %s  |  %d verified matches this week  |  %s",
                self:Duration(self:WeekStart() + 7 * 86400 - self:Now()), self:VerifiedThisWeek(), self:NetworkStatus()))
            return
        end
        ui.boardTitle:SetText(self.STAT_TEXT[db.board.stat] or "")
        local rows = self:BoardRows(boardOpt())
        local empty
        if self.db.hideProfile then
            empty = "Your profile is hidden, so you're not on the board. Others still show."
        end
        if #rows == 0 then
            empty = (db.board.stat == "ratio" and ("Nobody has " .. (db.minRatioGames or 5) .. "+ verified games this week for these filters.")
                or "No verified matches this week for these filters yet. Matches count once Que Me players in them agree.")
        end
        ui.boardList:Fill(rows, empty or "")
        local me, mine = self:MyName(), false
        for _, a in ipairs(rows) do if a.name == me then mine = true; break end end
        if mine then ui.shareBoardBtn:Enable() else ui.shareBoardBtn:Disable() end
        local ws = self:WeekStart()
        ui.boardStatus:SetText(string.format("Resets in %s  |  %d verified matches this week  |  %s",
            self:Duration(ws + 7 * 86400 - self:Now()), self:VerifiedThisWeek(), self:NetworkStatus()))
    elseif ui.tab == "bgtools" then
        self:RefreshBGTools()
    elseif ui.tab == "options" then
        for _, c in ipairs(ui.optChecks) do c:SetChecked(db[c.key] and true or false) end
        ui.mmCheck:SetChecked(not db.minimap.hide)
        ui.hideCheck:SetChecked(db.hideProfile and true or false)
        ui.witText:SetText(db.minWitnesses or 2)
        ui.ratioText:SetText(db.minRatioGames or 5)
    end
end

------------------------------------------------------------------------
-- Minimap button
------------------------------------------------------------------------
function QM:CreateMinimapButton()
    local b = CreateFrame("Button", "QueMeMinimapButton", Minimap)
    b:SetSize(32, 32)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture("Interface\\Icons\\INV_BannerPVP_02")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local function place()
        local a = math.rad(QM.db.minimap.angle or 200)
        b:ClearAllPoints()
        b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
    end
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            QM.db.minimap.angle = math.deg(math.atan2(cy / s - my, cx / s - mx))
            place()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then QM:ShowUI("host") else QM:ToggleUI() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Que Me")
        GameTooltip:AddLine("Left-click: open", 1, 1, 1)
        GameTooltip:AddLine("Right-click: Be the Queuer", 1, 1, 1)
        GameTooltip:AddLine("/qm board: Leaderboard", 1, 1, 1)
        if QM.hosting then GameTooltip:AddLine("You are queuing (" .. QM:GroupSize() .. "/" .. QM.db.hostMax .. ")", 0.2, 1, 0.6) end
        if QM.seeking then GameTooltip:AddLine("Signed up as Que Me", 0.2, 1, 0.6) end
        GameTooltip:AddLine(QM:CountListings() .. " queuers listed", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ui.minimap = b
    place()
    self:UpdateMinimapButton()
end

function QM:UpdateMinimapButton()
    if not ui.minimap then return end
    ui.minimap:SetShown(not self.db.minimap.hide)
end
