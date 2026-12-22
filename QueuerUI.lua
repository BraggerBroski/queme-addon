-- Que Me: the Find a Queuer and Be the Queuer pages.
-- A setup card at the top, a filter bar, and a list grouped into sections.
local _, ns = ...
local QM = ns.QM
local band, bor, bxor = bit.band, bit.bor, bit.bxor

local BT = BackdropTemplateMixin and "BackdropTemplate" or nil
local W8 = "Interface\\Buttons\\WHITE8x8"
local ROW_H, HEAD_H = 32, 20

local BG_STYLE = {
    WSG = { "Warsong", 0.18, 0.48, 0.23 },
    AB = { "Arathi", 0.71, 0.53, 0.16 },
    DI = { "Darkspear", 0.16, 0.54, 0.63 },
    AV = { "Alterac", 0.45, 0.53, 0.66 },
}
local ROLE_ICON = {
    HEAL = "Interface\\Icons\\Spell_Holy_Renew",
    DPS = "Interface\\Icons\\Ability_DualWield",
    ["?"] = "Interface\\Icons\\INV_Misc_QuestionMark",
}
local SOURCE_TAG = {
    addon = { "Que Me", 0.37, 0.88, 0.54 },
    lfg = { "Group Finder", 0.94, 0.78, 0.25 },
    chat = { "Chat", 0.67, 0.67, 0.67 },
    asked = { "Asked you", 1, 0.82, 0 },
    invited = { "Invited", 0.31, 0.71, 1 },
    joined = { "In group", 0.37, 0.88, 0.54 },
    -- Why an invite didn't land.
    busy = { "In a group", 0.9, 0.45, 0.35 },
    declined = { "Declined", 0.9, 0.45, 0.35 },
    noanswer = { "No answer", 0.67, 0.67, 0.67 },
    offline = { "Not found", 0.67, 0.67, 0.67 },
}

------------------------------------------------------------------------
-- Small widgets
------------------------------------------------------------------------
local function setBackdrop(f, bg, border)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = W8, edgeFile = W8, edgeSize = 1 })
    f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    f:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
end

local function Text(parent, font, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetText(text or "")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- Small upper-case grey label above a control.
local function Caption(parent, text)
    local fs = Text(parent, "GameFontDisableSmall", text:upper())
    return fs
end

local function Tip(widget, title, text)
    widget:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function PanelButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 90, h or 22)
    b:SetText(text)
    return b
end

-- A flat toggle button: dark when off, bronze edge when on.
local function Flat(parent, w, h, text)
    local b = CreateFrame("Button", nil, parent, BT)
    b:SetSize(w, h)
    b.text = Text(b, "GameFontHighlightSmall", text)
    b.text:SetPoint("CENTER")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1); hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(1, 1, 1, 0.06)
    function b:SetOn(on)
        self.on = on
        if on then
            setBackdrop(self, { 0.20, 0.14, 0.06 }, { 0.78, 0.58, 0.28 })
            self.text:SetTextColor(1, 1, 1)
        else
            setBackdrop(self, { 0.08, 0.06, 0.04 }, { 0.29, 0.23, 0.15 })
            self.text:SetTextColor(0.62, 0.56, 0.46)
        end
        if self.OnSetOn then self:OnSetOn(on) end
    end
    b:SetOn(false)
    return b
end

-- Toggle with a check mark: "Only my BGs".
local function Toggle(parent, w, text, get, set)
    local b = Flat(parent, w, 22, text)
    b:SetScript("OnClick", function() set(not get()); QM:AutoRefresh(); QM:Changed() end)
    b.refresh = function() local on = get(); b:SetOn(on); b.text:SetText((on and "|TInterface\\Buttons\\UI-CheckBox-Check:14:14|t" or "") .. text) end
    return b
end

-- Segmented control: { { key, label }, ... }; count(key) adds a number.
local function Segmented(parent, items, w, h, get, set)
    local seg = CreateFrame("Frame", nil, parent)
    seg.buttons = {}
    local x = 0
    for i, it in ipairs(items) do
        local b = Flat(seg, it.w or w, h, it[2])
        b:SetPoint("LEFT", seg, "LEFT", x, 0)
        x = x + (it.w or w) - 1
        b.key = it[1]
        if it.icon then
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetSize(h - 8, h - 8)
            b.icon:SetTexture(it.icon)
            b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            b.text:ClearAllPoints()
            b.text:SetPoint("CENTER", (h - 4) / 2, 0)
            b.icon:SetPoint("RIGHT", b.text, "LEFT", -5, 0)
        end
        b:SetScript("OnClick", function() set(b.key); QM:AutoRefresh(); QM:Changed() end)
        seg.buttons[i] = b
        seg.labels = seg.labels or {}
        seg.labels[i] = it[2]
    end
    seg:SetSize(x + 1, h)
    function seg:Refresh(count)
        local cur = get()
        for i, b in ipairs(self.buttons) do
            b:SetOn(b.key == cur)
            local n = count and count(b.key)
            b.text:SetText(self.labels[i] .. (n and ("  |cffffd100" .. n .. "|r") or ""))
        end
    end
    return seg
end

-- Cycles through options on click: "Sort: Waiting longest".
local function Cycle(parent, w, options, get, set)
    local b = Flat(parent, w, 22, "")
    b:SetScript("OnClick", function()
        local idx = 1
        for i, o in ipairs(options) do if o[1] == get() then idx = i end end
        set(options[idx % #options + 1][1])
        QM:AutoRefresh(); QM:Changed()
    end)
    b.refresh = function()
        local label = options[1][2]
        for _, o in ipairs(options) do if o[1] == get() then label = o[2] end end
        b.text:SetText("|cff9a8b73Sort|r  " .. label)
    end
    return b
end

-- One battleground toggle with its colored code badge.
local function BGChip(parent, bg, w, field)
    local st = BG_STYLE[bg.key] or { bg.name, 0.4, 0.4, 0.4 }
    local b = Flat(parent, w, 24, "")
    b.badge = b:CreateTexture(nil, "ARTWORK")
    b.badge:SetSize(26, 16); b.badge:SetPoint("LEFT", 4, 0)
    b.badge:SetColorTexture(st[2], st[3], st[4], 1)
    b.code = Text(b, "GameFontHighlightSmall", bg.key)
    b.code:SetPoint("CENTER", b.badge, "CENTER", 0, 0)
    b.text:ClearAllPoints(); b.text:SetPoint("LEFT", b.badge, "RIGHT", 6, 0)
    b.text:SetText(st[1])
    b.lvl = Text(b, "GameFontDisableSmall", bg.minLevel .. "+")
    b.lvl:SetPoint("RIGHT", -6, 0)
    function b:OnSetOn(on) self.badge:SetAlpha(on and 1 or 0.35); self.code:SetAlpha(on and 1 or 0.5) end
    b:SetOn(b.on)
    b:SetScript("OnClick", function()
        local m = QM.db[field] or 0
        if band(m, bg.bit) ~= 0 then m = band(m, bxor(0xFF, bg.bit)) else m = bor(m, bg.bit) end
        QM.db[field] = m
        if field == "hostBGs" and QM.hosting then QM:BroadcastListing(false) end
        if field == "seekBGs" and QM.seeking then QM:BroadcastSeek(false) end
        QM:AutoRefresh()
        QM:Changed()
    end)
    b.bit = bg.bit
    return b
end

local function Card(parent)
    local f = CreateFrame("Frame", nil, parent, BT)
    setBackdrop(f, { 0.11, 0.085, 0.06, 0.92 }, { 0.36, 0.27, 0.15 })
    return f
end

local function Input(parent, w, numeric, get, set)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(w, 20)
    e:SetAutoFocus(false)
    if numeric then e:SetNumeric(true); e:SetMaxLetters(5) else e:SetMaxLetters(60) end
    e:SetScript("OnTextChanged", function(self, user) if user then set(self:GetText()) end end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e.refresh = function() if not e:HasFocus() then e:SetText(get() or "") end end
    return e
end

QM.Widgets = { Text = Text, Caption = Caption, Tip = Tip, PanelButton = PanelButton, Segmented = Segmented, Card = Card, Input = Input }

local function ago(t)
    local s = time() - (t or time())
    if s < 60 then return "now" end
    if s < 3600 then return math.floor(s / 60) .. "m" end
    return math.floor(s / 3600) .. "h"
end

local function classIcon(tex, classFile)
    local t = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
    if t then
        tex:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
        tex:SetTexCoord(t[1], t[2], t[3], t[4])
    else
        tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

local function classRGB(classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return c.r, c.g, c.b end
    return 0.9, 0.86, 0.77
end

------------------------------------------------------------------------
-- Row parts
------------------------------------------------------------------------
local function Badges(row)
    row.badges = {}
    for i = 1, 4 do
        local f = CreateFrame("Frame", nil, row)
        f:SetSize(28, 14)
        f.tex = f:CreateTexture(nil, "ARTWORK"); f.tex:SetAllPoints()
        f.fs = Text(f, "GameFontHighlightSmall", ""); f.fs:SetPoint("CENTER")
        row.badges[i] = f
    end
end

local function SetBadges(row, mask, x)
    local n = 0
    for _, bg in ipairs(ns.BGS) do
        if band(mask or 0, bg.bit) ~= 0 then
            n = n + 1
            local f, st = row.badges[n], BG_STYLE[bg.key]
            f.tex:SetColorTexture(st[2], st[3], st[4], 1)
            f.fs:SetText(bg.key)
        end
    end
    if n == #ns.BGS then
        n = 1
        row.badges[1].tex:SetColorTexture(0.55, 0.42, 0.2, 1)
        row.badges[1].fs:SetText("All")
    elseif n == 0 then
        n = 1
        row.badges[1].tex:SetColorTexture(0.3, 0.27, 0.22, 1)
        row.badges[1].fs:SetText("Any")
    end
    for i, f in ipairs(row.badges) do
        f:ClearAllPoints()
        f:SetPoint("LEFT", row, "LEFT", x + (i - 1) * 31, 0)
        f:SetShown(i <= n)
    end
end

local function Tag(row)
    local f = CreateFrame("Frame", nil, row, BT)
    f:SetHeight(16)
    f.fs = Text(f, "GameFontHighlightSmall", ""); f.fs:SetPoint("CENTER")
    row.tag = f
end

local function SetTag(row, key)
    local st = SOURCE_TAG[key]
    if not st then row.tag:Hide(); return end
    row.tag:Show()
    row.tag.fs:SetText(st[1])
    row.tag.fs:SetTextColor(st[2], st[3], st[4])
    setBackdrop(row.tag, { st[2] * 0.18, st[3] * 0.18, st[4] * 0.18, 0.9 }, { st[2] * 0.45, st[3] * 0.45, st[4] * 0.45 })
    row.tag:SetWidth(row.tag.fs:GetStringWidth() + 14)
end

-- A list row: role icon, class icon, name, level and a second line.
local function BaseRow(box)
    local r = CreateFrame("Button", nil, box)
    r:SetHeight(ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
    r.bar = r:CreateTexture(nil, "ARTWORK"); r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT"); r.bar:SetWidth(3)
    local hl = r:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.05)
    local line = r:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT"); line:SetHeight(1)
    line:SetColorTexture(0.2, 0.15, 0.09, 0.8)
    r.cls = r:CreateTexture(nil, "ARTWORK"); r.cls:SetSize(22, 22)
    r.name = Text(r, "GameFontNormal", "")
    r.lvl = Text(r, "GameFontDisableSmall", "")
    r.sub = Text(r, "GameFontDisableSmall", "")
    r.btn1 = PanelButton(r, "", 76, 22); r.btn1:SetPoint("RIGHT", r, "RIGHT", -34, 0)
    r.btn2 = PanelButton(r, "x", 26, 22); r.btn2:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r:RegisterForClicks("LeftButtonUp")
    r:SetScript("OnClick", function(self) if self.item and self.item.name then QM:ShowProfile(self.item.name) end end)
    r:SetScript("OnEnter", function(self)
        local it = self.item
        if not it or not it.name then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(QM:Short(it.name))
        if it.spec then GameTooltip:AddLine("Spec: " .. it.spec .. (it.points and (" (" .. it.points .. ")") or ""), 0.9, 0.86, 0.77) end
        if it.note and it.note ~= "" then GameTooltip:AddLine(it.note, 1, 1, 1, true) end
        GameTooltip:AddLine("Click to see their profile and gear", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

local function SetWho(r, x, item, subText)
    r.cls:ClearAllPoints(); r.cls:SetPoint("LEFT", r, "LEFT", x, 0)
    classIcon(r.cls, item.class)
    r.name:ClearAllPoints()
    r.name:SetPoint(subText and "BOTTOMLEFT" or "LEFT", r.cls, subText and "RIGHT" or "RIGHT", 8, subText and 0 or 0)
    r.name:SetText(QM:Short(item.name))
    r.name:SetTextColor(classRGB(item.class))
    r.lvl:ClearAllPoints(); r.lvl:SetPoint("LEFT", r.name, "RIGHT", 4, 0)
    r.lvl:SetText(item.level and item.level > 0 and item.level or "")
    r.sub:ClearAllPoints(); r.sub:SetPoint("TOPLEFT", r.cls, "RIGHT", 8, -1)
    r.sub:SetText(subText or "")
    r.sub:SetShown(subText ~= nil)
end

local function SetHighlight(r, kind, i)
    if kind == "gold" then
        r.bar:Show(); r.bar:SetColorTexture(1, 0.82, 0, 1)
        r.bg:SetColorTexture(0.25, 0.19, 0.05, 0.45)
    elseif kind == "blue" then
        r.bar:Show(); r.bar:SetColorTexture(0.31, 0.71, 1, 1)
        r.bg:SetColorTexture(0.05, 0.12, 0.18, 0.4)
    else
        r.bar:Hide()
        r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.025 or 0)
    end
end

local function setBtn(b, text, onClick, enabled, tipTitle, tipText)
    if not text then b:Hide(); return end
    b:Show(); b:SetText(text)
    b:SetScript("OnClick", function(...) if onClick then onClick(...) end; QM:AutoRefresh() end)
    if enabled == false then b:Disable() else b:Enable() end
    b.tipTitle, b.tipText = tipTitle, tipText
    if not b.tipHooked then
        b.tipHooked = true
        b:HookScript("OnEnter", function(self)
            if not self.tipTitle then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.tipTitle)
            if self.tipText then GameTooltip:AddLine(self.tipText, 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
end

------------------------------------------------------------------------
-- A scrolling list of rows and section headers.
-- Items are rows, or { section = "Title", count = n, hint = "..." }.
------------------------------------------------------------------------
local function SectionList(parent, makeRow, fillRow)
    local box = CreateFrame("Frame", nil, parent, BT)
    setBackdrop(box, { 0.055, 0.04, 0.03, 0.92 }, { 0.23, 0.17, 0.10 })
    box.rows, box.heads, box.offset = {}, {}, 0
    box.top = 1
    box.thumb = box:CreateTexture(nil, "OVERLAY")
    box.thumb:SetWidth(4)
    box.thumb:SetColorTexture(0.45, 0.35, 0.2, 0.9)
    box.empty = Text(box, "GameFontDisableSmall", "")
    box.empty:SetPoint("CENTER")
    box.empty:SetWidth(420); box.empty:SetWordWrap(true); box.empty:SetJustifyH("CENTER")

    local function head(i)
        local h = box.heads[i]
        if h then return h end
        h = CreateFrame("Frame", nil, box)
        h:SetHeight(HEAD_H)
        local bg = h:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.09, 0.07, 0.045, 1)
        local line = h:CreateTexture(nil, "BORDER")
        line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT"); line:SetHeight(1)
        line:SetColorTexture(0.25, 0.19, 0.11, 1)
        h.title = Text(h, "GameFontDisableSmall", ""); h.title:SetPoint("LEFT", 10, 0)
        h.count = Text(h, "GameFontNormalSmall", ""); h.count:SetPoint("LEFT", h.title, "RIGHT", 6, 0)
        h.hint = Text(h, "GameFontDisableSmall", ""); h.hint:SetPoint("RIGHT", -10, 0)
        h.hint:SetTextColor(0.45, 0.4, 0.33)
        box.heads[i] = h
        return h
    end
    local function row(i)
        local r = box.rows[i]
        if r then return r end
        r = makeRow(box)
        box.rows[i] = r
        return r
    end

    function box:Fill(items, emptyText)
        local height = self:GetHeight() - 2
        if self.offset > math.max(0, #items - 1) then self.offset = math.max(0, #items - 1) end
        local y, ri, hi, i = -self.top, 0, 0, self.offset + 1
        local shown = 0
        while items[i] do
            local it = items[i]
            local h = it.section and HEAD_H or ROW_H
            if -y + h > height then break end
            local f
            if it.section then
                hi = hi + 1; f = head(hi)
                f.title:SetText(it.section:upper())
                f.count:SetText(it.count or "")
                f.hint:SetText(it.hint or "")
            else
                ri = ri + 1; f = row(ri)
                f.item = it
                fillRow(f, it, ri)
            end
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", self, "TOPLEFT", 1, y)
            f:SetPoint("TOPRIGHT", self, "TOPRIGHT", -7, y)
            f:Show()
            y = y - h
            i = i + 1
            shown = shown + 1
        end
        for k = ri + 1, #self.rows do self.rows[k]:Hide(); self.rows[k].item = nil end
        for k = hi + 1, #self.heads do self.heads[k]:Hide() end
        self.count, self.shown = #items, shown
        self.empty:SetText(#items == 0 and emptyText or "")
        if #items > shown and #items > 0 then
            local track = height - 8
            local size = math.max(20, track * shown / #items)
            self.thumb:SetHeight(size)
            self.thumb:ClearAllPoints()
            self.thumb:SetPoint("TOPRIGHT", -2, -4 - (track - size) * self.offset / math.max(1, #items - shown))
            self.thumb:Show()
        else
            self.thumb:Hide()
        end
    end
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(self, delta)
        self.offset = math.max(0, math.min((self.count or 0) - (self.shown or 0), self.offset - delta))
        QM:AutoRefresh()
        QM:RefreshUI()
    end)
    return box
end

------------------------------------------------------------------------
-- "Live · Group Finder checked 8s ago", top right of both pages.
------------------------------------------------------------------------
local function LiveLine(p)
    local f = CreateFrame("Frame", nil, p)
    f:SetSize(220, 14)
    f:SetPoint("BOTTOMRIGHT", p, "TOPRIGHT", -4, 14)
    f.dot = f:CreateTexture(nil, "ARTWORK"); f.dot:SetSize(6, 6)
    f.text = Text(f, "GameFontDisableSmall", ""); f.text:SetPoint("RIGHT")
    f.dot:SetPoint("RIGHT", f.text, "LEFT", -5, 0)
    local acc = 0
    local function update()
        local t = QM.lfgCheckedAt
        if not QM.db or not QM.db.scanGroupFinder then
            f.dot:SetColorTexture(0.45, 0.45, 0.4, 1)
            f.text:SetText("Group Finder reading is off (Options)")
        elseif QM.searchBlocked and (not t or QM.searchBlocked > t) then
            f.dot:SetColorTexture(0.9, 0.3, 0.25, 1)
            f.text:SetText("Group Finder search was blocked. Press Refresh")
        elseif QM.searchFailedAt and (not t or QM.searchFailedAt > t) then
            f.dot:SetColorTexture(0.9, 0.6, 0.2, 1)
            f.text:SetText("Group Finder busy, trying again soon")
        elseif t then
            local s = time() - t
            f.dot:SetColorTexture(0.27, 0.88, 0.48, 1)
            f.text:SetText("Live  |cff6f6352·|r  Group Finder checked " .. (s < 60 and (s .. "s") or (math.floor(s / 60) .. "m")) .. " ago")
        else
            f.dot:SetColorTexture(0.85, 0.65, 0.2, 1)
            f.text:SetText("Checking the Group Finder...")
        end
    end
    f:SetScript("OnUpdate", function(_, e)
        acc = acc + e
        if acc < 1 then return end
        acc = 0
        update()
    end)
    f:SetScript("OnShow", update)
    return f
end

------------------------------------------------------------------------
-- Shared filtering
------------------------------------------------------------------------
local function opt(key, default)
    local v = QM.db[key]
    if v == nil then return default end
    return v
end

local function wantsMyBGs(entryBGs, myBGs)
    return (entryBGs or 0) == 0 or (myBGs or 0) == 0 or band(entryBGs, myBGs) ~= 0
end

------------------------------------------------------------------------
-- Be the Queuer
------------------------------------------------------------------------
local HOST_SECTIONS = {
    { "group", "In your group", "Invited players show here until they accept" },
    { "asked", "Asked you", "They pressed \"Ask for spot\" on your listing" },
    { "addon", "Signed up with Que Me", "Healer or DPS, from every layer" },
    { "other", "Waiting in Group Finder & chat", "No addon needed: Invite or Whisper them" },
}

local function hostBucket(pl)
    if pl.status == "joined" or pl.status == "invited" then return "group" end
    if pl.status == "applied" then return "asked" end
    if pl.source == "lfg" or pl.source == "chat" then return "other" end
    return "addon"
end

-- Everyone waiting for a queue, filtered and sorted, plus counts by role.
function QM:HostPlayers()
    local roleFilter = opt("hostFilter", "ALL")
    local myBGs = opt("hostMyBGs", true)
    local sort = opt("hostSort", "wait")
    local myBracket = self:Bracket()
    local counts = { ALL = 0, HEAL = 0, DPS = 0 }
    local buckets = { group = {}, asked = {}, addon = {}, other = {} }
    for _, pl in pairs(self.players) do
        local okBracket = not pl.bracket or pl.bracket == 0 or pl.bracket == myBracket or self.db.showAllBrackets
        local okBG = not myBGs or wantsMyBGs(pl.bgs, self.db.hostBGs)
        local b = hostBucket(pl)
        if (okBracket and okBG) or b == "group" then
            if b ~= "group" then
                counts.ALL = counts.ALL + 1
                if pl.role == "HEAL" then counts.HEAL = counts.HEAL + 1 elseif pl.role == "DPS" then counts.DPS = counts.DPS + 1 end
            end
            if b == "group" or roleFilter == "ALL" or pl.role == roleFilter then
                table.insert(buckets[b], pl)
            end
        end
    end
    local function cmp(a, b)
        if sort == "level" and (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        if sort == "new" then return (a.since or a.time or 0) > (b.since or b.time or 0) end
        if sort == "role" and a.role ~= b.role then return a.role == "HEAL" end
        return (a.since or a.time or 0) < (b.since or b.time or 0)
    end
    local out = {}
    for _, sec in ipairs(HOST_SECTIONS) do
        local list = buckets[sec[1]]
        if #list > 0 and (sec[1] ~= "group" or self.hosting) then
            table.sort(list, cmp)
            out[#out + 1] = { section = sec[2], count = #list, hint = sec[3] }
            for _, pl in ipairs(list) do out[#out + 1] = pl end
        end
    end
    return out, counts
end

local function fillHostRow(r, pl, i)
    local bucket = hostBucket(pl)
    SetHighlight(r, bucket == "asked" and "gold" or pl.status == "invited" and "blue" or nil, i)
    r.role:SetTexture(ROLE_ICON[pl.role] or ROLE_ICON["?"])
    local sub
    if pl.spec then sub = QM:SpecText(pl.spec, pl.points, true) end
    if pl.source == "lfg" or pl.source == "chat" then
        local n = pl.note and pl.note ~= "" and ("\"" .. pl.note .. "\"") or nil
        sub = sub and n and (sub .. "  " .. n) or sub or n
    end
    SetWho(r, 30, pl, sub)
    SetBadges(r, pl.bgs, 262)
    SetTag(r, pl.status == "applied" and "asked" or pl.status == "invited" and "invited"
        or pl.status == "joined" and "joined" or pl.inviteNote or pl.source or "addon")
    r.wait:SetText(pl.status == "joined" and "" or ago(pl.since or pl.time))

    local full = QM:GroupSize() >= (QM.db.hostMax or 5)
    local name = pl.name
    if pl.status == "joined" then
        setBtn(r.btn1, nil); setBtn(r.btn2, nil)
    elseif pl.status == "invited" then
        setBtn(r.btn1, "Re-invite", function() QM:Invite(name) end)
        setBtn(r.btn2, "x", function() QM:DeclinePlayer(name) end, true, "Remove", "Take them off your list.")
    elseif pl.source == "lfg" or pl.source == "chat" then
        setBtn(r.btn1, "Invite", function() QM:InviteExternal(name) end, not full,
            "Invite", "Whispers them first, so they know who you are, then invites them.")
        setBtn(r.btn2, "W", function() ChatFrame_SendTell(QM:Target(name)) end, true, "Whisper", "Open a whisper to " .. QM:Short(name) .. ".")
    else
        local can = QM.hosting and not full
        setBtn(r.btn1, full and "Full" or "Pick", function() QM:AcceptPlayer(name) end, can,
            "Pick", not QM.hosting and "Press Start queuing first." or "Invites them to your group.")
        setBtn(r.btn2, "x", function() QM:DeclinePlayer(name) end, true,
            pl.status == "applied" and "Decline" or "Hide", pl.status == "applied" and "Tell them no, politely." or "Take them off your list.")
    end
end

local function makeHostRow(box)
    local r = BaseRow(box)
    r.role = r:CreateTexture(nil, "ARTWORK"); r.role:SetSize(16, 16); r.role:SetPoint("LEFT", 8, 0)
    r.role:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    Badges(r)
    Tag(r); r.tag:SetPoint("LEFT", r, "LEFT", 392, 0)
    r.wait = Text(r, "GameFontDisableSmall", ""); r.wait:SetPoint("RIGHT", r, "RIGHT", -120, 0)
    r.sub:SetWidth(198)
    return r
end

-- Up to 5 squares for the group, colored by class.
local function groupClasses()
    local out = {}
    local _, me = UnitClass("player")
    out[1] = me
    local raid = IsInRaid and IsInRaid()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, n do
        local unit = raid and ("raid" .. i) or ("party" .. i)
        if QM.Yes(UnitExists(unit)) and not QM.Yes(UnitIsUnit(unit, "player")) then
            local _, c = UnitClass(unit)
            out[#out + 1] = QM.Plain(c) or "?"
        end
    end
    return out
end

function QM:BuildHostPanel(p)
    local ui = self.ui
    local h = {}
    ui.host = h
    h.live = LiveLine(p)

    -- Banner: who is waiting, before you start.
    h.banner = Card(p)
    h.banner:SetPoint("TOPLEFT", 0, -2); h.banner:SetPoint("TOPRIGHT", 0, -2); h.banner:SetHeight(36)
    setBackdrop(h.banner, { 0.16, 0.13, 0.05, 0.95 }, { 0.35, 0.27, 0.08 })
    h.bannerNum = Text(h.banner, "GameFontNormalHuge", "0"); h.bannerNum:SetPoint("LEFT", 12, 0)
    h.bannerText = Text(h.banner, "GameFontHighlight", ""); h.bannerText:SetPoint("TOPLEFT", 50, -5)
    h.bannerSub = Text(h.banner, "GameFontDisableSmall", ""); h.bannerSub:SetPoint("TOPLEFT", 50, -20)

    -- Setup card.
    local c = Card(p)
    h.card = c
    c:SetHeight(104)
    local cap = Caption(c, "Battlegrounds you will queue"); cap:SetPoint("TOPLEFT", 12, -10)
    h.chips = {}
    for i, bg in ipairs(ns.BGS) do
        local chip = BGChip(c, bg, 110, "hostBGs")
        chip:SetPoint("TOPLEFT", 12 + (i - 1) * 114, -26)
        h.chips[i] = chip
    end
    local cs = Caption(c, "Group size"); cs:SetPoint("TOPLEFT", 12, -58)
    h.minus = Flat(c, 22, 22, "-"); h.minus:SetPoint("TOPLEFT", 12, -72)
    h.maxText = Text(c, "GameFontHighlight", "5"); h.maxText:SetPoint("LEFT", h.minus, "RIGHT", 6, 0)
    h.maxText:SetWidth(20); h.maxText:SetJustifyH("CENTER")
    h.plus = Flat(c, 22, 22, "+"); h.plus:SetPoint("LEFT", h.minus, "RIGHT", 32, 0)
    local function setMax(n)
        QM.db.hostMax = math.max(2, math.min(40, n))
        if QM.hosting then QM:BroadcastListing(false) end
        QM:Changed()
    end
    h.minus:SetScript("OnClick", function() setMax((QM.db.hostMax or 5) - 1) end)
    h.plus:SetScript("OnClick", function() setMax((QM.db.hostMax or 5) + 1) end)
    Tip(h.plus, "Group size", "Counting you. Over 5 turns the group into a raid when it fills.")
    local ct = Caption(c, "Tip (gold)"); ct:SetPoint("TOPLEFT", 112, -58)
    h.tip = Input(c, 46, true, function() return tostring(QM.db.hostTip or 0) end, function(v)
        QM.db.hostTip = tonumber(v) or 0
        if QM.hosting then QM:BroadcastListing(false) end
    end)
    h.tip:SetPoint("TOPLEFT", 118, -73)
    local coin = c:CreateTexture(nil, "ARTWORK"); coin:SetSize(12, 12)
    coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon"); coin:SetPoint("LEFT", h.tip, "RIGHT", 2, 0)
    Tip(h.tip, "Tip", "Gold you ask for queuing someone. 0 means free.")
    local cn = Caption(c, "Note"); cn:SetPoint("TOPLEFT", 196, -58)
    h.note = Input(c, 262, false, function() return QM.db.hostNote end, function(v) QM.db.hostNote = v end)
    h.note:SetPoint("TOPLEFT", 202, -73)

    local div = c:CreateTexture(nil, "BORDER")
    div:SetPoint("TOPLEFT", 474, -10); div:SetPoint("BOTTOMLEFT", 474, 10); div:SetWidth(1)
    div:SetColorTexture(0.29, 0.22, 0.13, 1)
    h.groupCap = Caption(c, "Your group"); h.groupCap:SetPoint("TOPLEFT", 486, -10)
    h.slots = {}
    for i = 1, 5 do
        local s = CreateFrame("Frame", nil, c, BT)
        s:SetSize(26, 26)
        s:SetPoint("TOPLEFT", 486 + (i - 1) * 30, -26)
        s.fill = s:CreateTexture(nil, "ARTWORK"); s.fill:SetPoint("TOPLEFT", 4, -4); s.fill:SetPoint("BOTTOMRIGHT", -4, 4)
        s.plus = Text(s, "GameFontDisableSmall", "+"); s.plus:SetPoint("CENTER")
        h.slots[i] = s
    end
    h.more = Text(c, "GameFontDisableSmall", ""); h.more:SetPoint("LEFT", h.slots[5], "RIGHT", 4, 0)
    h.start = PanelButton(c, "Start queuing", 146, 28); h.start:SetPoint("BOTTOMRIGHT", -10, 10)
    h.start:SetScript("OnClick", function() if QM.hosting then QM:StopHosting() else QM:AutoRefresh(); QM:StartHosting(true) end end)
    Tip(h.start, "Be the Queuer", "Go to a battlemaster (or a world queue point), start here, pick your players, then use Join as Group at the battlemaster.")

    -- Filter bar.
    h.bar = CreateFrame("Frame", nil, p)
    h.bar:SetHeight(24)
    h.seg = Segmented(h.bar, {
        { "ALL", "Everyone", w = 96 },
        { "HEAL", "Healers", w = 100, icon = ROLE_ICON.HEAL },
        { "DPS", "DPS", w = 84, icon = ROLE_ICON.DPS },
    }, 90, 24, function() return opt("hostFilter", "ALL") end, function(v) QM.db.hostFilter = v end)
    h.seg:SetPoint("LEFT", h.bar, "LEFT", 0, 0)
    h.myBGs = Toggle(h.bar, 100, "Only my BGs", function() return opt("hostMyBGs", true) end, function(v) QM.db.hostMyBGs = v end)
    h.myBGs:SetPoint("LEFT", h.seg, "RIGHT", 8, 0)
    Tip(h.myBGs, "Only my BGs", "Hide players who want only battlegrounds you aren't queuing.")
    h.refresh = PanelButton(h.bar, "Refresh", 80, 22); h.refresh:SetPoint("RIGHT", h.bar, "RIGHT", 0, 0)
    h.refresh:SetScript("OnClick", function() QM:Refresh(); QM:BroadcastListing(true) end)
    Tip(h.refresh, "Refresh", "Asks every Que Me player to announce, and searches the Group Finder in all languages. Que Me also does this on its own every 30 seconds while you click around this page.")
    h.sort = Cycle(h.bar, 150, { { "wait", "Waiting longest" }, { "new", "Newest" }, { "role", "Healers first" }, { "level", "Highest level" } },
        function() return opt("hostSort", "wait") end, function(v) QM.db.hostSort = v end)
    h.sort:SetPoint("RIGHT", h.refresh, "LEFT", -6, 0)

    -- List.
    h.list = SectionList(p, makeHostRow, fillHostRow)
    h.list:SetPoint("BOTTOMLEFT", 0, 34); h.list:SetPoint("BOTTOMRIGHT", 0, 34)

    -- Footer.
    h.lfg = PanelButton(p, "List my group in Group Finder", 200, 22); h.lfg:SetPoint("BOTTOMLEFT", 0, 6)
    h.lfg:SetScript("OnClick", function() QM:ShowGroupFinderHelper() end)
    Tip(h.lfg, "List in Group Finder", "List your group under Battlegrounds in the Group Finder, with a description that points players to Que Me.")
    h.listed = Text(p, "GameFontHighlightSmall", ""); h.listed:SetPoint("LEFT", h.lfg, "RIGHT", 8, 0)
    h.foot = Text(p, "GameFontDisableSmall", ""); h.foot:SetPoint("BOTTOMRIGHT", -2, 12)
end

function QM:RefreshHostPanel()
    local h, db = self.ui.host, self.db
    if not h then return end
    local items, counts = self:HostPlayers()

    -- Banner only before you start.
    local top = -2
    if self.hosting then
        h.banner:Hide()
    else
        h.banner:Show()
        h.bannerNum:SetText(counts.ALL)
        if counts.ALL > 0 then
            h.bannerText:SetText(counts.ALL == 1 and "player in your bracket is waiting for someone to queue them"
                or "players in your bracket are waiting for someone to queue them")
            h.bannerSub:SetText(string.format("%d healer%s, %d DPS. Set up below and press Start queuing to pick them.",
                counts.HEAL, counts.HEAL == 1 and "" or "s", counts.DPS))
        else
            h.bannerText:SetText("Nobody in your bracket is waiting right now")
            h.bannerSub:SetText("Que Me keeps checking Que Me players, the Group Finder and chat while this page is open.")
        end
        top = -44
    end
    h.card:ClearAllPoints()
    h.card:SetPoint("TOPLEFT", 0, top); h.card:SetPoint("TOPRIGHT", 0, top)
    h.bar:ClearAllPoints()
    h.bar:SetPoint("TOPLEFT", h.card, "BOTTOMLEFT", 0, -8); h.bar:SetPoint("TOPRIGHT", h.card, "BOTTOMRIGHT", 0, -8)
    h.list:SetPoint("TOPLEFT", h.bar, "BOTTOMLEFT", 0, -6)

    for _, chip in ipairs(h.chips) do chip:SetOn(band(db.hostBGs or 0, chip.bit) ~= 0) end
    h.maxText:SetText(db.hostMax or 5)
    h.tip.refresh(); h.note.refresh()

    -- Group slots.
    local size, max = self:GroupSize(), db.hostMax or 5
    local classes = groupClasses()
    local pending = 0
    for _, pl in pairs(self.players) do if pl.status == "invited" then pending = pending + 1 end end
    h.groupCap:SetText(("Your group  " .. size .. " / " .. max):upper())
    for i, s in ipairs(h.slots) do
        if i > max then
            s:Hide()
        else
            s:Show()
            local cls = classes[i]
            if cls then
                setBackdrop(s, { 0.16, 0.12, 0.08 }, { 0.48, 0.38, 0.22 })
                s.fill:Show(); s.fill:SetColorTexture(classRGB(cls ~= "?" and cls or nil)); s.fill:SetAlpha(1); s.plus:Hide()
            elseif i <= #classes + pending then
                setBackdrop(s, { 0.06, 0.1, 0.14 }, { 0.18, 0.4, 0.55 })
                s.fill:Show(); s.fill:SetColorTexture(0.31, 0.71, 1); s.fill:SetAlpha(0.35); s.plus:Hide()
            else
                setBackdrop(s, { 0.07, 0.05, 0.035 }, { 0.29, 0.23, 0.15 })
                s.fill:Hide(); s.plus:Show()
            end
        end
    end
    h.more:SetText(max > 5 and ("of " .. max) or "")
    h.start:SetText(self.hosting and "Stop queuing" or "Start queuing")

    h.seg:Refresh(function(k) return counts[k] end)
    h.myBGs.refresh(); h.sort.refresh()
    h.list:Fill(items, self.hosting and "Nobody is waiting yet. Players who sign up, ask you, or post in the Group Finder show here."
        or "Nobody is waiting right now. Que Me checks again every 30 seconds while you click around, or press Refresh.")
    local listed = self:IsListedInGroupFinder()
    h.listed:SetText(listed and "|cff5fe08aListed in Group Finder|r" or "")
    h.foot:SetText(string.format("Bracket %s  ·  %s  ·  every layer, every language",
        self:BracketText(self:Bracket()), UnitFactionGroup("player") or ""))
end

------------------------------------------------------------------------
-- Find a Queuer
------------------------------------------------------------------------
local FIND_X = { who = 10, bgs = 182, group = 262, tip = 352, note = 396 }

function QM:FindListings()
    local src = opt("findSource", "ALL")
    local myBGs = opt("findMyBGs", true)
    local room = opt("findHasRoom", true)
    local sort = opt("findSort", "new")
    local myBracket = self:Bracket()
    local counts = { ALL = 0, addon = 0, lfg = 0, chat = 0 }
    local out = {}
    for _, e in pairs(self.listings) do
        local okBracket = self.db.showAllBrackets or not e.bracket or e.bracket == myBracket
        local okBG = not myBGs or wantsMyBGs(e.bgs, self.db.seekBGs)
        local okRoom = not room or not (e.max and e.cur and e.cur >= e.max)
        if okBracket and okBG and okRoom then
            counts.ALL = counts.ALL + 1
            counts[e.source] = (counts[e.source] or 0) + 1
            if src == "ALL" or e.source == src then out[#out + 1] = e end
        end
    end
    local rank = { addon = 1, lfg = 2, chat = 3 }
    table.sort(out, function(a, b)
        local aa, ba = self.applied[a.name] and 0 or 1, self.applied[b.name] and 0 or 1
        if aa ~= ba then return aa < ba end
        if sort == "room" then
            local ra = a.max and a.cur and (a.max - a.cur) or -1
            local rb = b.max and b.cur and (b.max - b.cur) or -1
            if ra ~= rb then return ra > rb end
        elseif sort == "tip" then
            if (a.tip or 0) ~= (b.tip or 0) then return (a.tip or 0) < (b.tip or 0) end
        elseif sort == "source" then
            if a.source ~= b.source then return (rank[a.source] or 9) < (rank[b.source] or 9) end
        end
        return (a.time or 0) > (b.time or 0)
    end)
    return out, counts
end

local function fillFindRow(r, e, i)
    local a = QM.applied[e.name]
    SetHighlight(r, a and (a.status == "accepted" or a.status == "pending" or a.status == "whispered") and "gold" or nil, i)
    SetWho(r, FIND_X.who, e, e.spec and QM:SpecText(e.spec) or (e.source ~= "addon" and SOURCE_TAG[e.source] and SOURCE_TAG[e.source][1]) or nil)
    SetBadges(r, e.bgs, FIND_X.bgs)
    -- Group: pips when the size is known.
    if e.max and e.cur then
        local n = math.min(e.max, 5)
        local filled = math.max(e.cur > 0 and 1 or 0, math.floor(e.cur / e.max * n + 0.5))
        for k, pip in ipairs(r.pips) do
            pip:SetShown(k <= n)
            if k <= filled then pip:SetColorTexture(0.94, 0.75, 0.38, 1) else pip:SetColorTexture(0.2, 0.15, 0.1, 1) end
        end
        r.groupText:ClearAllPoints(); r.groupText:SetPoint("LEFT", r, "LEFT", FIND_X.group + n * 11 + 4, 0)
        r.groupText:SetText(e.cur .. "/" .. e.max)
    else
        for _, pip in ipairs(r.pips) do pip:Hide() end
        r.groupText:ClearAllPoints(); r.groupText:SetPoint("LEFT", r, "LEFT", FIND_X.group, 0)
        r.groupText:SetText(e.cur and (e.cur .. " in group") or "?")
    end
    if e.tip and e.tip > 0 then
        r.tipText:SetText("|cffffd100" .. e.tip .. "|r"); r.coin:Show()
    else
        r.tipText:SetText("|cff6f6352-|r"); r.coin:Hide()
    end
    local note = e.note or ""
    if note ~= "" and e.source ~= "addon" then note = "\"" .. note .. "\"" end
    r.note:SetText(note)
    r.wait:SetText(ago(e.since or e.time))

    local full = e.max and e.cur and e.cur >= e.max
    if a and a.status == "accepted" then
        setBtn(r.btn1, "Picked!", nil, false); setBtn(r.btn2, nil)
    elseif a and a.status == "joined" then
        setBtn(r.btn1, "Joined", nil, false); setBtn(r.btn2, nil)
    elseif a and a.status == "declined" then
        setBtn(r.btn1, "Declined", nil, false); setBtn(r.btn2, nil)
    elseif a then
        setBtn(r.btn1, a.status == "whispered" and "Whispered" or "Asked", nil, false)
        setBtn(r.btn2, "W", function() ChatFrame_SendTell(QM:Target(e.name)) end, true, "Whisper", "Open a whisper to " .. QM:Short(e.name) .. ".")
    elseif e.source == "addon" then
        setBtn(r.btn1, full and "Full" or "Ask for spot", function() QM:Apply(e) end, not full,
            "Ask for spot", "Sends your role, spec and level. You get an alert when they pick you.")
        setBtn(r.btn2, "W", function() ChatFrame_SendTell(QM:Target(e.name)) end, true, "Whisper", "Open a whisper to " .. QM:Short(e.name) .. ".")
    else
        setBtn(r.btn1, "Whisper", function() QM:Apply(e) end, true,
            "Whisper", "Sends a short, friendly ask for a queue spot with your class and level.")
        setBtn(r.btn2, nil)
    end
end

local function makeFindRow(box)
    local r = BaseRow(box)
    Badges(r)
    r.pips = {}
    for k = 1, 5 do
        local t = r:CreateTexture(nil, "ARTWORK"); t:SetSize(8, 8)
        t:SetPoint("LEFT", r, "LEFT", FIND_X.group + (k - 1) * 11, 0)
        r.pips[k] = t
    end
    r.groupText = Text(r, "GameFontDisableSmall", "")
    r.tipText = Text(r, "GameFontHighlightSmall", ""); r.tipText:SetPoint("LEFT", r, "LEFT", FIND_X.tip, 0)
    r.coin = r:CreateTexture(nil, "ARTWORK"); r.coin:SetSize(10, 10)
    r.coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon"); r.coin:SetPoint("LEFT", r.tipText, "RIGHT", 2, 0)
    r.note = Text(r, "GameFontDisableSmall", ""); r.note:SetPoint("LEFT", r, "LEFT", FIND_X.note, 0)
    r.note:SetWidth(76); r.note:SetTextColor(0.72, 0.66, 0.53)
    r.wait = Text(r, "GameFontDisableSmall", ""); r.wait:SetPoint("RIGHT", r, "RIGHT", -130, 0)
    r.btn1:SetWidth(90); r.btn1:ClearAllPoints(); r.btn1:SetPoint("RIGHT", r, "RIGHT", -34, 0)
    r.sub:SetWidth(130)
    return r
end

function QM:BuildFindPanel(p)
    local ui = self.ui
    local f = {}
    ui.find = f
    f.live = LiveLine(p)

    local c = Card(p)
    f.card = c
    c:SetPoint("TOPLEFT", 0, -2); c:SetPoint("TOPRIGHT", 0, -2); c:SetHeight(104)
    local cap = Caption(c, "I play"); cap:SetPoint("TOPLEFT", 12, -10)
    f.role = Segmented(c, {
        { "HEAL", "Healer", w = 80, icon = ROLE_ICON.HEAL },
        { "DPS", "DPS", w = 70, icon = ROLE_ICON.DPS },
    }, 70, 26, function() return QM.db.role == "HEAL" and "HEAL" or "DPS" end, function(v) QM:SetRole(v) end)
    f.role:SetPoint("TOPLEFT", 12, -26)
    f.spec = Text(c, "GameFontDisableSmall", ""); f.spec:SetPoint("TOPLEFT", 12, -60)
    f.spec:SetWidth(150); f.spec:SetWordWrap(true)
    Tip(f.role, "Your role", "Set from your talents: the tree with the most points. Pick the other one if you play it anyway.")

    local cb = Caption(c, "Battlegrounds I want"); cb:SetPoint("TOPLEFT", 176, -10)
    f.chips = {}
    for i, bg in ipairs(ns.BGS) do
        local chip = BGChip(c, bg, 136, "seekBGs")
        chip:SetPoint("TOPLEFT", 176 + ((i - 1) % 2) * 140, -26 - math.floor((i - 1) / 2) * 28)
        f.chips[i] = chip
    end

    local div = c:CreateTexture(nil, "BORDER")
    div:SetPoint("TOPLEFT", 466, -10); div:SetPoint("BOTTOMLEFT", 466, 10); div:SetWidth(1)
    div:SetColorTexture(0.29, 0.22, 0.13, 1)
    local cs = Caption(c, "Let queuers pick me"); cs:SetPoint("TOPLEFT", 478, -10)
    f.sign = PanelButton(c, "Sign me up", 154, 28); f.sign:SetPoint("TOPLEFT", 478, -28)
    f.sign:SetScript("OnClick", function() QM:AutoRefresh(); if QM.seeking then QM:StopSeeking() else QM:StartSeeking() end end)
    Tip(f.sign, "Sign up as Que Me", "Queuers on your faction and bracket see you, with your role and spec, and can pick you.")
    f.signHint = Text(c, "GameFontDisableSmall", ""); f.signHint:SetPoint("TOPLEFT", 478, -62)
    f.signHint:SetWidth(156); f.signHint:SetWordWrap(true)

    -- Filter bar.
    f.bar = CreateFrame("Frame", nil, p)
    f.bar:SetHeight(24)
    f.bar:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 0, -8); f.bar:SetPoint("TOPRIGHT", c, "BOTTOMRIGHT", 0, -8)
    f.seg = Segmented(f.bar, {
        { "ALL", "All", w = 52 }, { "addon", "Que Me", w = 76 }, { "lfg", "Group Finder", w = 96 }, { "chat", "Chat", w = 58 },
    }, 70, 24, function() return opt("findSource", "ALL") end, function(v) QM.db.findSource = v end)
    f.seg:SetPoint("LEFT")
    f.myBGs = Toggle(f.bar, 92, "Only my BGs", function() return opt("findMyBGs", true) end, function(v) QM.db.findMyBGs = v end)
    f.myBGs:SetPoint("LEFT", f.seg, "RIGHT", 6, 0)
    f.room = Toggle(f.bar, 80, "Has room", function() return opt("findHasRoom", true) end, function(v) QM.db.findHasRoom = v end)
    f.room:SetPoint("LEFT", f.myBGs, "RIGHT", 4, 0)
    Tip(f.room, "Has room", "Hide Que Me groups that are already full.")
    f.refresh = PanelButton(f.bar, "Refresh", 64, 22); f.refresh:SetPoint("RIGHT")
    f.refresh:SetScript("OnClick", function() QM:Refresh() end)
    Tip(f.refresh, "Refresh", "Asks every Que Me queuer to announce, and searches the Group Finder in all languages. Que Me also does this on its own every 30 seconds while you click around this page.")
    f.sort = Cycle(f.bar, 110, { { "new", "Newest" }, { "room", "Most room" }, { "tip", "Lowest tip" }, { "source", "Que Me first" } },
        function() return opt("findSort", "new") end, function(v) QM.db.findSort = v end)
    f.sort:SetPoint("RIGHT", f.refresh, "LEFT", -4, 0)

    -- Column headings.
    local hd = CreateFrame("Frame", nil, p)
    hd:SetHeight(16)
    hd:SetPoint("TOPLEFT", f.bar, "BOTTOMLEFT", 1, -6); hd:SetPoint("TOPRIGHT", f.bar, "BOTTOMRIGHT", -7, -6)
    for _, col in ipairs({ { "Queuer", FIND_X.who }, { "BGs", FIND_X.bgs }, { "Group", FIND_X.group }, { "Tip", FIND_X.tip }, { "Note", FIND_X.note } }) do
        local t = Caption(hd, col[1]); t:SetPoint("LEFT", col[2], 0)
    end
    local up = Caption(hd, "Up"); up:SetPoint("RIGHT", -130, 0)

    f.list = SectionList(p, makeFindRow, fillFindRow)
    f.list:SetPoint("TOPLEFT", hd, "BOTTOMLEFT", -1, -2)
    f.list:SetPoint("BOTTOMRIGHT", 0, 34)

    -- Footer: note to queuers.
    local nl = Text(p, "GameFontNormalSmall", "Note to queuers:"); nl:SetPoint("BOTTOMLEFT", 2, 12)
    f.note = Input(p, 260, false, function() return QM.db.seekNote end, function(v) QM.db.seekNote = v end)
    f.note:SetPoint("LEFT", nl, "RIGHT", 10, 0)
    Tip(f.note, "Note to queuers", "Shown with your sign-up and when you ask for a spot. For example: \"geared resto, on voice\".")
    f.foot = Text(p, "GameFontDisableSmall", ""); f.foot:SetPoint("BOTTOMRIGHT", -2, 12)
end

function QM:RefreshFindPanel()
    local f, db = self.ui.find, self.db
    if not f then return end
    local items, counts = self:FindListings()
    f.role:Refresh()
    if self.mySpec then
        f.spec:SetText("Talents: " .. self.mySpec .. " |cff6f6352" .. (self.myPoints or "") .. "|r"
            .. (db.roleManual and "\n|cff9a8b73Role picked by hand|r" or ""))
    else
        f.spec:SetText("|cff6f6352No talents read yet|r")
    end
    for _, chip in ipairs(f.chips) do chip:SetOn(band(db.seekBGs or 0, chip.bit) ~= 0) end
    f.sign:SetText(self.seeking and "Stop (signed up)" or "Sign me up")
    f.signHint:SetText(self.seeking and "|cff5fe08aQueuers can see you and pick you.|r"
        or "You can ask queuers below without signing up.")
    f.seg:Refresh(function(k) return counts[k] or 0 end)
    f.myBGs.refresh(); f.room.refresh(); f.sort.refresh()
    f.list:Fill(items, "No queuers right now. Que Me checks again every 30 seconds while you click around, or press Refresh. Sign me up so queuers can find you.")
    f.note.refresh()
    f.foot:SetText(string.format("Bracket %s  ·  %s  ·  every layer, every language",
        self:BracketText(self:Bracket()), UnitFactionGroup("player") or ""))
end

------------------------------------------------------------------------
-- My Group
------------------------------------------------------------------------
local function fillGroupRow(r, m, i)
    SetHighlight(r, m.leader and "gold" or nil, i)
    local p = QM.players[m.name]
    local spec = m.spec or (p and p.spec)
    local role = m.role or (p and p.role)
    r.role:SetTexture(ROLE_ICON[role] or ROLE_ICON["?"])
    local sub = m.leader and "|cffffd100Leader|r" or nil
    if spec then sub = (sub and (sub .. "  ") or "") .. QM:SpecText(spec, p and p.points, true) end
    SetWho(r, 30, m, sub)
    SetTag(r, m.addon and "addon" or nil)
    if not m.addon then
        r.tag:Show(); r.tag.fs:SetText("No addon"); r.tag.fs:SetTextColor(0.6, 0.6, 0.6)
        setBackdrop(r.tag, { 0.12, 0.11, 0.1, 0.9 }, { 0.25, 0.24, 0.22 })
        r.tag:SetWidth(r.tag.fs:GetStringWidth() + 14)
    end
    local v = QM:MyRating(m.name)
    r.vote:SetText(v == 1 and "|cff5fe08aThumbs up|r" or v == -1 and "|cffff6a5aThumbs down|r" or "|cff6f6352No vote yet|r")
    local name = m.name
    if QM:CanRate(name) then
        setBtn(r.btn1, v == 1 and "|cff5fe08aUp|r" or "Up", function() QM:Rate(name, 1); QM:Changed() end, true,
            "Thumbs up", "Goes on their Que Me reputation. You can change it for a week.")
        setBtn(r.btn2, v == -1 and "|cffff6a5aDown|r" or "Down", function() QM:Rate(name, -1); QM:Changed() end, true,
            "Thumbs down", "Goes on their Que Me reputation. You can change it for a week.")
    else
        setBtn(r.btn1, nil); setBtn(r.btn2, nil)
    end
end

local function makeGroupRow(box)
    local r = BaseRow(box)
    r.role = r:CreateTexture(nil, "ARTWORK"); r.role:SetSize(16, 16); r.role:SetPoint("LEFT", 8, 0)
    r.role:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    Tag(r); r.tag:SetPoint("LEFT", r, "LEFT", 262, 0)
    r.vote = Text(r, "GameFontHighlightSmall", ""); r.vote:SetPoint("LEFT", r, "LEFT", 360, 0)
    r.btn1:SetWidth(56); r.btn1:ClearAllPoints(); r.btn1:SetPoint("RIGHT", r, "RIGHT", -64, 0)
    r.btn2:SetWidth(56); r.btn2:ClearAllPoints(); r.btn2:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.sub:SetWidth(200)
    return r
end

function QM:BuildGroupPanel(p)
    local g = {}
    self.ui.grp = g

    local c = Card(p)
    g.card = c
    c:SetPoint("TOPLEFT", 0, -2); c:SetPoint("TOPRIGHT", 0, -2); c:SetHeight(104)
    local cap = Caption(c, "Your group"); cap:SetPoint("TOPLEFT", 12, -10)
    g.lead = Text(c, "GameFontHighlight", ""); g.lead:SetPoint("TOPLEFT", 12, -28)
    g.lead:SetWidth(440)
    g.queue = Text(c, "GameFontHighlightSmall", ""); g.queue:SetPoint("TOPLEFT", 12, -48)
    g.queue:SetWidth(440)
    g.listing = Text(c, "GameFontHighlightSmall", ""); g.listing:SetPoint("TOPLEFT", 12, -66)
    g.listing:SetWidth(440)
    g.slots = {}
    for i = 1, 5 do
        local s = CreateFrame("Frame", nil, c, BT)
        s:SetSize(22, 22)
        s:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 26, 8)
        s.fill = s:CreateTexture(nil, "ARTWORK"); s.fill:SetPoint("TOPLEFT", 4, -4); s.fill:SetPoint("BOTTOMRIGHT", -4, 4)
        s.plus = Text(s, "GameFontDisableSmall", "+"); s.plus:SetPoint("CENTER")
        g.slots[i] = s
    end
    g.more = Text(c, "GameFontDisableSmall", ""); g.more:SetPoint("LEFT", g.slots[5], "RIGHT", 6, 0)

    local div = c:CreateTexture(nil, "BORDER")
    div:SetPoint("TOPLEFT", 474, -10); div:SetPoint("BOTTOMLEFT", 474, 10); div:SetWidth(1)
    div:SetColorTexture(0.29, 0.22, 0.13, 1)
    local ca = Caption(c, "After the battleground"); ca:SetPoint("TOPLEFT", 486, -10)
    g.rate = PanelButton(c, "Rate my group", 146, 28); g.rate:SetPoint("TOPLEFT", 486, -28)
    g.rate:SetScript("OnClick", function() QM:ShowRatePrompt() end)
    Tip(g.rate, "Rate my group", "Thumbs up or down for each teammate. It goes on their Que Me reputation. You can change your vote for a week.")
    g.stop = PanelButton(c, "Stop queuing", 146, 24); g.stop:SetPoint("TOPLEFT", 486, -62)
    g.stop:SetScript("OnClick", function() QM:StopHosting() end)
    Tip(g.stop, "Stop queuing", "Takes your group off Que Me for good. Your group stays together.")

    g.list = SectionList(p, makeGroupRow, fillGroupRow)
    g.list:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 0, -10)
    g.list:SetPoint("BOTTOMRIGHT", 0, 34)

    g.ask = Toggle(p, 300, "Ask me to rate my group after each battleground",
        function() return QM.db.ratePrompt and true or false end, function(v) QM.db.ratePrompt = v end)
    g.ask:SetPoint("BOTTOMLEFT", 0, 6)
    g.foot = Text(p, "GameFontDisableSmall", "Votes can be changed for a week after you group.")
    g.foot:SetPoint("BOTTOMRIGHT", -2, 12)
end

function QM:RefreshGroupPanel()
    local g = self.ui.grp
    if not g then return end
    local grp = self:QueMeGroup()
    local leader = grp and grp.leader
    local members = self:GroupMembers()
    local how = (grp and (grp.queMe or self.hosting)) and "  |cff6f6352·|r  |cff5fe08aformed with Que Me|r" or ""
    if not grp then
        g.lead:SetText("|cff9a8b73You're not in a group.|r")
    elseif self.hosting then
        g.lead:SetText("You're the |cffffd100Queuer|r  |cff6f6352·|r  " .. self:GroupSize() .. " in group" .. how)
    elseif leader and self:IsMe(leader) then
        g.lead:SetText("You lead this group  |cff6f6352·|r  " .. self:GroupSize() .. " in group" .. how)
    elseif leader then
        g.lead:SetText("In |cffffd100" .. self:Short(leader) .. "|r's group  |cff6f6352·|r  " .. self:GroupSize() .. " in group" .. how)
    else
        g.lead:SetText("Your group  |cff6f6352·|r  " .. self:GroupSize() .. " in group" .. how)
    end
    g.queue:SetText("|cff9a8b73Queue:|r " .. self:QueueStatusText())
    if self.hosting then
        local size = self:GroupSize() .. "/" .. (self.db.hostMax or 5)
        local txt = self.unlistedFull and ("|cffffd100Full (" .. size .. "): your Que Me listing is down.|r")
            or ("|cff5fe08aListed on Que Me (" .. size .. ").|r")
        if self:IsListedInGroupFinder() then
            txt = txt .. (self.unlistedFull and " |cffff6a5aStill in the Group Finder: remove it there.|r" or " Also in the Group Finder.")
        end
        g.listing:SetText(txt)
    elseif not grp then
        g.listing:SetText("|cff6f6352Find a queuer, or be the queuer, and your group shows here.|r")
    else
        g.listing:SetText("")
    end

    local classes = groupClasses()
    local max = self.hosting and (self.db.hostMax or 5) or math.max(5, #classes)
    for i, s in ipairs(g.slots) do
        local cls = classes[i]
        if i > max then
            s:Hide()
        elseif cls and grp then
            s:Show()
            setBackdrop(s, { 0.16, 0.12, 0.08 }, { 0.48, 0.38, 0.22 })
            s.fill:Show(); s.fill:SetColorTexture(classRGB(cls ~= "?" and cls or nil)); s.plus:Hide()
        else
            s:Show()
            setBackdrop(s, { 0.07, 0.05, 0.035 }, { 0.29, 0.23, 0.15 })
            s.fill:Hide(); s.plus:Show()
        end
    end
    g.more:SetText(grp and (#classes > 5 and ("+" .. (#classes - 5)) or "") or "")

    g.stop:SetShown(self.hosting and true or false)
    if #members > 0 then g.rate:Enable() else g.rate:Disable() end
    local items = {}
    local mates = 0
    for _, m in ipairs(members) do if not m.leader then mates = mates + 1 end end
    for _, m in ipairs(members) do
        if m.leader then
            items[#items + 1] = { section = "Leader", hint = "Queues the group at the battlemaster" }
            items[#items + 1] = m
        end
    end
    if mates > 0 then
        items[#items + 1] = { section = "Teammates", count = mates, hint = "Thumbs up or down goes on their Que Me reputation" }
        for _, m in ipairs(members) do if not m.leader then items[#items + 1] = m end end
    end
    g.list:Fill(items, grp and "Nobody else in your group yet." or "Not in a group.")
    g.ask.refresh()
end
