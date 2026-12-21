-- Que Me: Profile tab (record, reputation and gear), tooltip line and right-click menu entry.
local _, ns = ...
local QM = ns.QM

local pf = {}

function QM:Num(n)
    n = tonumber(n) or 0
    if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
    if n >= 10000 then return string.format("%.0fk", n / 1000) end
    if n >= 1000 then return string.format("%.1fk", n / 1000) end
    return tostring(math.floor(n + 0.5))
end

function QM:Pct(w, g)
    if not g or g == 0 then return "-" end
    return math.floor(w / g * 100 + 0.5) .. "%"
end

local function className(token)
    if not token then return nil end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or (token:sub(1, 1) .. token:sub(2):lower())
end
QM.ClassName = function(_, token) return className(token) end

local function weekText(ws)
    return date("%b %d", ws)
end

------------------------------------------------------------------------
-- Profile tab
------------------------------------------------------------------------
local function label(parent, font, x, y, w)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetJustifyH("LEFT")
    if w then fs:SetWidth(w) end
    return fs
end

local function button(parent, text, w)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22); b:SetText(text)
    return b
end

local RX = 282          -- left edge of the stats column
local RW = 356          -- its width
local BG_COLS = { { "Battleground", 0 }, { "Games", 112 }, { "Win %", 156 }, { "Avg dmg", 200 }, { "Avg heal", 252 }, { "Avg KB", 304 } }

-- Gear layout, like the character window: two columns and a weapon row.
local GEAR_Y = -100
local SLOT = 34
local PITCH = 39
local GEAR_W = 272
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
local WEAPON_SLOTS = { 16, 17, 18 }

local function slotLabel(slot)
    local key = QM.GEAR_SLOT_NAMES[slot]
    local g = key and _G[key:upper()]
    if type(g) == "string" then return g end
    local text = (key or ""):gsub("Slot$", ""):gsub("(%d)", ""):gsub("SecondaryHand", "Off Hand"):gsub("MainHand", "Main Hand")
    return text
end

local function emptyTexture(slot)
    if GetInventorySlotInfo then
        local ok, _, tex = pcall(GetInventorySlotInfo, QM.GEAR_SLOT_NAMES[slot])
        if ok and tex then return tex end
    end
    return "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
end

local function qualityColor(q)
    if not q then return nil end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    if GetItemQualityColor then return GetItemQualityColor(q) end
end

local function GearSlot(parent, slot, x, y)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(SLOT, SLOT)
    b:SetPoint("TOPLEFT", x, y)
    b:RegisterForClicks("LeftButtonUp")
    b.slot = slot
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", -1, 1); bg:SetPoint("BOTTOMRIGHT", 1, -1)
    bg:SetColorTexture(0, 0, 0, 0.6)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.border:SetBlendMode("ADD")
    b.border:SetSize(SLOT * 1.85, SLOT * 1.85)
    b.border:SetPoint("CENTER")
    b.ilvl = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.ilvl:SetPoint("BOTTOMRIGHT", -1, 2)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hl:SetBlendMode("ADD")

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.key then
            GameTooltip:SetHyperlink(QM:ItemStringFromKey(self.key))
        else
            GameTooltip:SetText(slotLabel(self.slot))
            GameTooltip:AddLine(self.unknown and "Unknown" or "Empty", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
        if not self.key then return end
        local _, _, _, _, link = QM:GearItemInfo(self.key)
        if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
            ChatEdit_InsertLink(link)
        elseif IsModifiedClick and IsModifiedClick("DRESSUP") and DressUpItemLink then
            DressUpItemLink(link)
        end
    end)

    function b:SetItem(key, known)
        self.key, self.unknown = key, not known
        if not key then
            self.icon:SetTexture(emptyTexture(self.slot))
            self.icon:SetDesaturated(true)
            self.icon:SetAlpha(known and 0.6 or 0.3)
            self.border:Hide()
            self.ilvl:SetText("")
            return
        end
        local _, quality, ilvl, icon = QM:GearItemInfo(key)
        self.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        self.icon:SetDesaturated(false)
        self.icon:SetAlpha(1)
        local r, g, bl = qualityColor(quality)
        if r and quality and quality >= 2 then
            self.border:SetVertexColor(r, g, bl); self.border:Show()
        else
            self.border:Hide()
        end
        self.ilvl:SetText(ilvl and ilvl > 1 and ilvl or "")
    end
    return b
end

-- Model of the character in their gear, between the two gear columns.
local RACE_FILES = { [1] = "Human", [2] = "Orc", [3] = "Dwarf", [4] = "NightElf", [5] = "Scourge", [6] = "Tauren", [7] = "Gnome", [8] = "Troll" }

local function BuildModel(parent, w, h)
    local box = CreateFrame("Frame", nil, parent, QM.BACKDROP_TEMPLATE)
    box:SetSize(w, h)
    QM:StyleCard(box, 1)
    box.bg = box:CreateTexture(nil, "BACKGROUND", nil, 1)
    box.bg:SetPoint("TOPLEFT", 4, -4); box.bg:SetPoint("BOTTOMRIGHT", -4, 4)
    box.shade = box:CreateTexture(nil, "BACKGROUND", nil, 2)
    box.shade:SetPoint("TOPLEFT", 4, -4); box.shade:SetPoint("BOTTOMRIGHT", -4, 4)
    box.shade:SetColorTexture(0, 0, 0, 0.25)

    local m = CreateFrame("DressUpModel", nil, box)
    m:SetPoint("TOPLEFT", 4, -4); m:SetPoint("BOTTOMRIGHT", -4, 4)
    m:EnableMouse(true)
    m:EnableMouseWheel(true)
    m.facing = 0
    m.zoom = 0
    m:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" then self.dragX = GetCursorPosition() end
    end)
    m:SetScript("OnMouseUp", function(self) self.dragX = nil end)
    m:SetScript("OnHide", function(self) self.dragX = nil end)
    m:SetScript("OnUpdate", function(self)
        if not self.dragX then return end
        local x = GetCursorPosition()
        self.facing = (self.facing + (x - self.dragX) * 0.015) % (2 * math.pi)
        self.dragX = x
        pcall(self.SetFacing, self, self.facing)
    end)
    m:SetScript("OnMouseWheel", function(self, delta)
        self.zoom = math.max(0, math.min(0.7, self.zoom + delta * 0.1))
        if self.SetPortraitZoom then pcall(self.SetPortraitZoom, self, self.zoom) end
    end)
    box.model = m

    box.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.hint:SetPoint("BOTTOM", 0, 10)
    box.hint:SetText("Drag to rotate")
    box.note = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.note:SetPoint("TOP", 0, -10)
    box.note:SetWidth(w - 16)
    return box
end

local function setBackground(box, raceId)
    local race = RACE_FILES[raceId or 0]
    if race then
        box.bg:SetTexture("Interface\\DressUpFrame\\DressUpBackground-" .. race .. "1")
        -- The art is wider than this box: show the middle of it.
        box.bg:SetTexCoord(0.18, 0.82, 0, 1)
        box.bg:SetVertexColor(0.75, 0.75, 0.75)
    else
        box.bg:SetColorTexture(0.12, 0.1, 0.08, 1)
        box.bg:SetTexCoord(0, 1, 0, 1)
    end
end

-- Draw the player: the real unit when they're nearby, otherwise their race
-- dressed in their shared gear.
function QM:UpdateProfileModel(name, gear, isMe)
    local box = pf.modelBox
    if not box then return end
    local m = box.model
    local unit = isMe and "player" or self:UnitForName(name)
    local sig = name .. "|" .. tostring(unit) .. "|" .. tostring(gear and gear.t)
    if pf.modelSig == sig then return end
    pf.modelSig = sig
    m.facing, m.zoom = 0, 0
    box.note:SetText("")
    if unit then
        local race = self:UnitLook(unit)
        setBackground(box, race)
        pcall(m.SetUnit, m, unit)
    else
        setBackground(box, gear and gear.race)
        if not gear or not next(gear.items or {}) then
            pcall(m.ClearModel, m)
            box.note:SetText("No gear known yet")
            return
        end
        pcall(m.SetUnit, m, "player")
        local customOk = false
        if gear.race and m.SetCustomRace then
            customOk = pcall(m.SetCustomRace, m, gear.race, (gear.sex == 3) and 1 or 0)
        end
        if not customOk then box.note:SetText("Their gear, shown on your character") end
        local function dress()
            pcall(m.Undress, m)
            for _, slot in ipairs(self.GEAR_SLOTS) do
                local key = gear.items[slot]
                if key then pcall(m.TryOn, m, self:ItemStringFromKey(key)) end
            end
        end
        dress()
        C_Timer.After(0.3, dress)   -- the model may still be loading the first time
    end
    pcall(m.SetFacing, m, 0)
    if m.SetPortraitZoom then pcall(m.SetPortraitZoom, m, 0) end
end

function QM:BuildProfilePanel(p)
    pf.frame = p

    -- Look up a player
    local fl = label(p, "GameFontNormalSmall", 8, -10)
    fl:SetText("Player:")
    pf.search = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    pf.search:SetSize(130, 20)
    pf.search:SetPoint("LEFT", fl, "RIGHT", 10, 0)
    pf.search:SetAutoFocus(false)
    pf.search:SetMaxLetters(48)
    pf.search:SetScript("OnEnterPressed", function(self)
        local n = (self:GetText() or ""):match("^%s*(.-)%s*$")
        self:ClearFocus()
        if n ~= "" then QM:ShowProfile(QM:TypedName(n)) end
    end)
    pf.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local go = button(p, "Show", 56); go:SetPoint("LEFT", pf.search, "RIGHT", 6, 0)
    go:SetScript("OnClick", function() pf.search:GetScript("OnEnterPressed")(pf.search) end)
    local me = button(p, "Me", 44); me:SetPoint("LEFT", go, "RIGHT", 4, 0)
    me:SetScript("OnClick", function() QM:ShowProfile(QM:MyName()) end)
    local tg = button(p, "Target", 64); tg:SetPoint("LEFT", me, "RIGHT", 4, 0)
    tg:SetScript("OnClick", function()
        if not UnitIsPlayer("target") then QM:Print("Target a player first."); return end
        QM:ShowProfile(QM:UnitFullName("target"))
    end)
    pf.refresh = button(p, "Refresh", 76); pf.refresh:SetPoint("TOPRIGHT", -6, -6)
    pf.refresh:SetScript("OnClick", function()
        QM:RequestProfile(pf.current)
        if not QM:IsMe(pf.current) then QM:InspectGear(pf.current) end
        pf.modelSig = nil
        C_Timer.After(2, function() QM:RefreshProfile() end)
    end)
    pf.inspect = button(p, "Inspect", 76); pf.inspect:SetPoint("RIGHT", pf.refresh, "LEFT", -4, 0)
    pf.inspect:SetScript("OnClick", function()
        pf.modelSig = nil
        QM:ShowProfileStatus(QM:InspectGear(pf.current))
        C_Timer.After(1.5, function() QM:RefreshProfile() end)
    end)
    pf.status = label(p, "GameFontDisableSmall", 0, 0, 220)
    pf.status:ClearAllPoints()
    pf.status:SetPoint("TOPRIGHT", pf.refresh, "BOTTOMRIGHT", 0, -4)
    pf.status:SetJustifyH("RIGHT")

    -- Header
    pf.name = label(p, "GameFontNormalHuge", 8, -38, 420)
    pf.sub = label(p, "GameFontHighlightSmall", 8, -64, 440)
    pf.sub:SetSpacing(2)
    pf.ilvlHead = label(p, "GameFontNormalSmall", 0, 0, 150)
    pf.ilvlHead:ClearAllPoints()
    pf.ilvlHead:SetPoint("TOPRIGHT", p, "TOPRIGHT", -10, -48)
    pf.ilvlHead:SetJustifyH("RIGHT")
    pf.ilvl = label(p, "GameFontNormalHuge", 0, 0, 150)
    pf.ilvl:ClearAllPoints()
    pf.ilvl:SetPoint("TOPRIGHT", pf.ilvlHead, "BOTTOMRIGHT", 0, -2)
    pf.ilvl:SetJustifyH("RIGHT")

    -- Gear and model card
    local gearBox = QM:Card(p)
    gearBox:SetPoint("TOPLEFT", 2, GEAR_Y)
    gearBox:SetSize(GEAR_W, 8 * PITCH + 64)
    pf.gearBox = gearBox
    pf.slots = {}
    for i, slot in ipairs(LEFT_SLOTS) do pf.slots[slot] = GearSlot(gearBox, slot, 8, -8 - (i - 1) * PITCH) end
    for i, slot in ipairs(RIGHT_SLOTS) do pf.slots[slot] = GearSlot(gearBox, slot, GEAR_W - SLOT - 8, -8 - (i - 1) * PITCH) end
    local wx = (GEAR_W - (3 * SLOT + 2 * 8)) / 2
    for i, slot in ipairs(WEAPON_SLOTS) do pf.slots[slot] = GearSlot(gearBox, slot, wx + (i - 1) * (SLOT + 8), -8 - 8 * PITCH - 2) end
    pf.modelBox = BuildModel(gearBox, GEAR_W - 2 * SLOT - 32, 8 * PITCH - 4)
    pf.modelBox:SetPoint("TOP", gearBox, "TOP", 0, -8)
    pf.gearSrc = gearBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pf.gearSrc:SetPoint("BOTTOM", 0, 8)
    pf.gearSrc:SetWidth(GEAR_W - 16)

    pf.hidden = label(p, "GameFontDisable", RX + 10, GEAR_Y - 10, RW - 20)

    -- Stats cards
    local week = QM:Card(p, "This week")
    week:SetPoint("TOPLEFT", RX, GEAR_Y); week:SetSize(RW, 62)
    pf.weekHead = week.title
    pf.week = label(week, "GameFontHighlightSmall", 10, -26, RW - 20)

    local bgs = QM:Card(p, "Battlegrounds")
    bgs:SetPoint("TOPLEFT", week, "BOTTOMLEFT", 0, -6); bgs:SetSize(RW, 124)
    pf.bgCols = {}
    for c, col in ipairs(BG_COLS) do
        local fs = label(bgs, "GameFontNormalSmall", 10 + col[2], -26)
        fs:SetText(col[1])
        pf.bgCols[c] = fs
    end
    pf.bgRows = {}
    for i = 1, #ns.BGS + 1 do
        local row = {}
        for c, col in ipairs(BG_COLS) do
            row[c] = label(bgs, "GameFontHighlightSmall", 10 + col[2], -28 - i * 15)
        end
        pf.bgRows[i] = row
    end

    local rep = QM:Card(p, "Reputation")
    rep:SetPoint("TOPLEFT", bgs, "BOTTOMLEFT", 0, -6); rep:SetSize(RW, 76)
    pf.rep = label(rep, "GameFontHighlightSmall", 10, -26, RW - 20)
    pf.rep:SetSpacing(2)

    local aw = QM:Card(p, "Achievements & awards")
    aw:SetPoint("TOPLEFT", rep, "BOTTOMLEFT", 0, -6); aw:SetSize(RW, 82)
    pf.achText = label(aw, "GameFontNormalSmall", 0, 0, 120)
    pf.achText:ClearAllPoints()
    pf.achText:SetPoint("TOPRIGHT", -10, -9)
    pf.achText:SetJustifyH("RIGHT")
    pf.achIcons = {}
    -- One row of icons; the count on the right covers the rest.
    for i = 1, math.min(#QM.ACHIEVEMENTS, math.floor((RW - 20) / 15)) do
        local b = CreateFrame("Frame", nil, aw)
        b:SetSize(14, 14)
        b:SetPoint("TOPLEFT", 10 + (i - 1) * 15, -25)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(self)
            if not self.a then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.a[2])
            GameTooltip:AddLine(self.a[3], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pf.achIcons[i] = b
    end
    pf.awards = label(aw, "GameFontHighlightSmall", 10, -44, RW - 20)
    pf.awards:SetSpacing(2)
    pf.cards = { week, bgs, rep, aw }

    pf.up = button(p, "Thumbs up", 100); pf.up:SetPoint("BOTTOMLEFT", RX, 4)
    pf.down = button(p, "Thumbs down", 100); pf.down:SetPoint("LEFT", pf.up, "RIGHT", 6, 0)
    pf.share = button(p, "Share award", 110); pf.share:SetPoint("BOTTOMLEFT", RX, 4)
    pf.share:SetScript("OnClick", function() QM:ShowShare("Share award", QM:AwardShareText(QM:MyLatestAward())) end)
    pf.share:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Share award")
        GameTooltip:AddLine("Post your latest weekly award to guild, party or battleground chat. You see the message first.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    pf.share:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pf.up:SetScript("OnClick", function() QM:Rate(pf.current, 1); QM:RefreshProfile() end)
    pf.down:SetScript("OnClick", function() QM:Rate(pf.current, -1); QM:RefreshProfile() end)
end

function QM:ShowProfileStatus(reason)
    if not pf.status then return end
    pf.status:SetText(reason or "Inspecting...")
    C_Timer.After(6, function() if pf.status then pf.status:SetText("") end end)
end

function QM:ShowProfile(name)
    if not name or name == "" then return end
    if not pf.frame then return end
    pf.current = self:FullName(name)
    self:RequestProfile(pf.current)
    pf.search:SetText(self:Short(pf.current))
    pf.status:SetText("")
    -- No fresh gear? Inspect them if they're close enough (silently).
    local g = self:GetGear(pf.current)
    if not self:IsMe(pf.current) and (not g or self:Now() - (g.t or 0) > 3600) then self:InspectGear(pf.current) end
    self:ShowUI("profile")
    C_Timer.After(2, function() QM:RefreshProfile() end)
end

local function gearSourceText(g, isMe)
    if isMe then return "Your gear, shared with Que Me users" end
    if not g then return nil end
    local ago = QM:Duration(QM:Now() - (g.t or 0)) .. " ago"
    if g.src == "inspect" then return "Inspected " .. ago end
    return "Shared by their Que Me " .. ago
end

function QM:RefreshProfile()
    if not pf.frame or not pf.frame:IsVisible() then return end
    if not pf.current then pf.current = self:MyName() end
    local P = self:GetProfile(pf.current)
    local card = P.card
    pf.name:SetText(self:ClassColor(P.class, self:Short(P.name)))

    local isMe = self:IsMe(P.name)
    local hiddenFromMe = P.hidden and not isMe

    local bits = {}
    if card.level and card.level > 0 then bits[#bits + 1] = "Level " .. card.level end
    if P.class then bits[#bits + 1] = className(P.class) end
    bits[#bits + 1] = card.addon and "|cff33ff99Que Me user|r"
        or (P.life and "|cffaaaaaaSeen in matches|r" or "|cffaaaaaaNot using Que Me|r")
    local line2 = {}
    if P.role then line2[#line2 + 1] = "Usual role: " .. (P.role == "HEAL" and "|cff33ff99Healer|r" or "|cffff6060DPS|r") end
    if P.fav then line2[#line2 + 1] = "Favourite: " .. self:BGName(P.fav) end
    if P.life and P.life.streak then line2[#line2 + 1] = "Win streak: " .. P.life.streak .. " (best " .. (P.life.best or 0) .. ")" end
    local gear = self:GetGear(P.name)
    if not P.known and not gear then
        line2[#line2 + 1] = "|cffaaaaaaNo stats yet. Target them and press Inspect to see their gear.|r"
    end
    -- Players found through chat or the Group Finder: show what they posted.
    local post
    local pl = self.players[P.name]
    if pl and pl.note and pl.note ~= "" then post = pl.note end
    for _, e in pairs(self.listings) do
        if not post and e.name == P.name and e.note and e.note ~= "" then post = e.note end
    end
    local text = table.concat(bits, "  ·  ") .. "\n" .. table.concat(line2, "  ·  ")
    if post then text = text .. "\n|cffaaaaaaTheir post:|r " .. post:sub(1, 80) end
    pf.sub:SetText(text)

    for _, c in ipairs(pf.cards) do c:SetShown(not hiddenFromMe) end
    pf.gearBox:SetShown(not hiddenFromMe)
    pf.ilvl:SetShown(not hiddenFromMe); pf.ilvlHead:SetShown(not hiddenFromMe)

    if hiddenFromMe then
        pf.hidden:Show()
        pf.hidden:SetText("This player has hidden their Que Me profile, so their stats and gear aren't shown and they're not on the leaderboard.")
        pf.up:Hide(); pf.down:Hide(); pf.share:Hide()
        return
    end
    pf.hidden:SetShown(isMe and P.hidden and true or false)
    if isMe and P.hidden then
        pf.hidden:SetText("|cffff6060Your profile is hidden.|r Others can't see your stats or gear, and you're off the leaderboard.")
        pf.cards[1]:Hide()
    end

    -- Gear
    local items = gear and gear.items or {}
    for slot, b in pairs(pf.slots) do b:SetItem(items[slot], gear ~= nil) end
    local avg, n = self:GearAverage(gear)
    pf.ilvl:SetText(avg and string.format("%.1f", avg) or "|cff888888-|r")
    pf.ilvlHead:SetText("AVG ITEM LEVEL")
    pf.gearSrc:SetText(gearSourceText(gear, isMe) or "No gear yet. Inspect them when they're close by.")
    pf.inspect:SetShown(not isMe)
    self:UpdateProfileModel(P.name, gear, isMe)

    local ws = self:WeekStart()
    pf.weekHead:SetText(("This week (since " .. weekText(ws) .. ")"):upper())
    local wk = P.week
    if wk then
        pf.week:SetText(string.format("%d games  ·  %d-%d (%s)  ·  Damage %s  ·  Healing %s  ·  Killing blows %d",
            wk.g, wk.w, wk.g - wk.w, self:Pct(wk.w, wk.g), self:Num(wk.dmg), self:Num(wk.heal), wk.kb))
    else
        pf.week:SetText("|cffaaaaaaNo verified matches this week.|r")
    end

    local i = 1
    local keys = {}
    for _, bg in ipairs(ns.BGS) do keys[#keys + 1] = bg.key end
    keys[#keys + 1] = "BG"
    for _, row in ipairs(pf.bgRows) do for _, fs in ipairs(row) do fs:SetText("") end end
    for _, key in ipairs(keys) do
        local b = P.life and P.life.bgs[key]
        if b and b.g > 0 and pf.bgRows[i] then
            local row = pf.bgRows[i]
            row[1]:SetText(key == "BG" and "Other" or self:BGName(key))
            row[2]:SetText(b.g)
            row[3]:SetText(self:Pct(b.w, b.g))
            row[4]:SetText(self:Num(b.dmg / b.g))
            row[5]:SetText(self:Num(b.heal / b.g))
            row[6]:SetText(string.format("%.1f", b.kb / b.g))
            i = i + 1
        end
    end
    if i == 1 then pf.bgRows[1][1]:SetText("|cffaaaaaaNo verified matches yet.|r") end

    local rep = {}
    if card.addon then
        rep[#rep + 1] = string.format("Groups formed %d  ·  Queues popped %d  ·  Tips received %s (%d trades)",
            card.groups or 0, card.pops or 0, self:Money(card.tips or 0), card.tipTrades or 0)
        rep[#rep + 1] = "|cffaaaaaaThese counts come from the player's own addon.|r"
    end
    rep[#rep + 1] = string.format("Thumbs: |cff33ff99%d up|r / |cffff6060%d down|r from players they queued with", P.up, P.down)
    pf.rep:SetText(table.concat(rep, "\n"))

    -- Achievements: mine from my own data, others' from their profile card.
    local got
    if isMe then
        got = {}
        local A = self.AchievementData and self.AchievementData()
        for _, a in ipairs(self.ACHIEVEMENTS) do if A and A.unlocked[a[1]] then got[#got + 1] = a end end
    else
        got = self:AchievementsFromMask(card.ach or 0)
    end
    for i, b in ipairs(pf.achIcons) do
        local a = got[i]
        b.a = a
        if a then b.tex:SetTexture("Interface\\Icons\\" .. a[4]); b:Show() else b:Hide() end
    end
    local streak = isMe and (self.S.ach and self.S.ach.bestStreak) or card.bestStreak
    pf.achText:SetText(#got .. "/" .. #self.ACHIEVEMENTS .. ((streak and streak > 0) and ("  ·  best streak " .. streak) or ""))

    local aw = {}
    if #got == 0 then aw[1] = "|cffaaaaaaNo achievements yet.|r" end
    for j = #P.awards, math.max(1, #P.awards - 1), -1 do
        local a = P.awards[j]
        aw[#aw + 1] = string.format("|cffffd100%s|r  ·  week of %s  ·  bracket %s", self.AWARD_TEXT[a.a] or a.a, weekText(a.wk), self:BracketText(a.br))
    end
    if #P.awards == 0 then aw[#aw + 1] = "|cffaaaaaaNo weekly awards yet.|r" end
    pf.awards:SetText(table.concat(aw, "\n"))

    pf.share:SetShown(isMe and not P.hidden and #P.awards > 0)

    local canRate = not isMe and self:CanRate(P.name)
    pf.up:SetShown(canRate); pf.down:SetShown(canRate)
    if canRate then
        local mine = self.S.ratings[P.name] and self.S.ratings[P.name][self:MyName()]
        if mine and mine.v > 0 then pf.up:LockHighlight() else pf.up:UnlockHighlight() end
        if mine and mine.v < 0 then pf.down:LockHighlight() else pf.down:UnlockHighlight() end
    end
end

------------------------------------------------------------------------
-- Tooltip line
------------------------------------------------------------------------
local function unitFullName(unit)
    return QM:UnitFullName(unit)
end

local function addTooltipLine(tooltip)
    if not QM.S or not tooltip or not tooltip.GetUnit then return end
    local _, unit = tooltip:GetUnit()
    unit = QM.Plain(unit)           -- the game can hide which unit it is
    if not unit or not QM.Plain(UnitIsPlayer(unit)) then return end
    local name = unitFullName(unit)
    if not name then return end
    local p = QM.S.profiles[name]
    local L = QM.S.life[name]
    if not p and not L then return end
    if p and p.hidden then
        tooltip:AddLine("Que Me: profile hidden", 0.6, 0.6, 0.6)
    else
        local wk = QM:WeeklyTotals()[name]
        local up, down = QM:ThumbCounts(name)
        local parts = {}
        if wk then parts[#parts + 1] = string.format("%d-%d this week (%s)", wk.w, wk.g - wk.w, QM:Pct(wk.w, wk.g)) end
        if up + down > 0 then parts[#parts + 1] = up .. " up / " .. down .. " down" end
        local aw = QM.S.awards[name]
        if aw and #aw > 0 then parts[#parts + 1] = QM.AWARD_TEXT[aw[#aw].a] end
        if #parts == 0 then parts[1] = "profile known" end
        tooltip:AddLine("Que Me: " .. table.concat(parts, "  ·  "), 0.2, 0.8, 1)
    end
    tooltip:Show()
end

------------------------------------------------------------------------
-- Right-click menu
------------------------------------------------------------------------
local MENU_TAGS = { "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_FRIEND",
    "MENU_UNIT_ENEMY_PLAYER", "MENU_UNIT_TARGET", "MENU_UNIT_FOCUS", "MENU_UNIT_CHAT_ROSTER",
    "MENU_UNIT_COMMUNITIES_GUILD_MEMBER", "MENU_UNIT_GUILD" }

local function menuName(contextData)
    if not contextData then return nil end
    local unit = QM.Plain(contextData.unit)
    if unit and QM.Plain(UnitIsPlayer(unit)) then return unitFullName(unit) end
    local n = QM.Plain(contextData.name)
    if type(n) ~= "string" then return nil end
    local second = QM.Plain(contextData.server)
    if second and second ~= "" and not n:find("[%- ]") then
        -- On Forever the second part is the surname, elsewhere the realm.
        n = QM:Surnames() and (n .. " " .. second) or (n .. "-" .. second)
    end
    return QM:FullName(n)
end

function QM:InitProfileUI()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, QM.Safe("tooltip", function(tooltip)
            if tooltip == GameTooltip then addTooltipLine(tooltip) end
        end))
    elseif GameTooltip:HasScript("OnTooltipSetUnit") then
        GameTooltip:HookScript("OnTooltipSetUnit", QM.Safe("tooltip", addTooltipLine))
    end

    if Menu and Menu.ModifyMenu then
        for _, tag in ipairs(MENU_TAGS) do
            pcall(Menu.ModifyMenu, tag, QM.Safe("right-click menu", function(_, rootDescription, contextData)
                local name = menuName(contextData)
                if not name then return end
                rootDescription:CreateDivider()
                rootDescription:CreateButton("Que Me profile", function() QM:ShowProfile(name) end)
            end))
        end
        self.menuHooked = true
    end
end

------------------------------------------------------------------------
-- /qm stats
------------------------------------------------------------------------
function QM:PrintStatsStatus()
    local S = self.S
    local total, verified, pending = 0, 0, 0
    for _, m in pairs(S.matches) do
        total = total + 1
        if m.ok then verified = verified + 1 elseif m.complete then pending = pending + 1 end
    end
    local ws = self:WeekStart()
    self:Print(string.format("Week started %s; resets in %s (%s).", date("%a %b %d %H:%M", ws),
        self:Duration(ws + 7 * 86400 - self:Now()), date("%a %b %d %H:%M", ws + 7 * 86400)))
    self:Print(string.format("Matches: %d verified this week, %d stored, %d waiting for a second Que Me player. Need %d to agree.",
        self:VerifiedThisWeek(), total, pending, self.db.minWitnesses or 2))
    local lastFp = self.lastMatch
    if not (lastFp and S.matches[lastFp]) then
        for fp, m in pairs(S.matches) do
            if m.mine and m.complete and (not lastFp or (m.t or 0) > (S.matches[lastFp].t or 0)) then lastFp = fp end
        end
    end
    if lastFp and S.matches[lastFp] then
        local m = S.matches[lastFp]
        local withDmg = 0
        for _, r in ipairs(m.rows or {}) do if (r.dmg or 0) > 0 or (r.heal or 0) > 0 then withDmg = withDmg + 1 end end
        self:Print(string.format("Last match: %s, %d players (%d with damage or healing), vouched by %d, %s.",
            self:BGName(m.bg), #(m.rows or {}), withDmg, self:WitnessCount(m), m.ok and "verified" or "not verified yet"))
        local names = {}
        for n in pairs(m.wit or {}) do names[#names + 1] = self:Short(n) end
        table.sort(names)
        self:Print("Match ID " .. lastFp .. ", vouched by: " .. (#names > 0 and table.concat(names, ", ") or "nobody"))
    end
    -- Other Que Me players' matches heard about recently, to compare IDs.
    local heard = {}
    for fp, m in pairs(S.matches) do
        if not m.mine and self:Now() - (m.created or m.t or 0) < 6 * 3600 then
            heard[#heard + 1] = fp .. (m.complete and "" or "*")
        end
    end
    if #heard > 0 then self:Print("Heard from others (last 6h): " .. table.concat(heard, ", ")) end
    self:Print(string.format("Sync: %s, %d stats messages waiting to send. Profile %s.",
        self:NetworkStatus(), self:StatsQueueLength(), self.db.hideProfile and "hidden" or "visible"))
end
