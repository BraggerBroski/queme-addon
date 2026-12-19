-- Que Me: profile window, tooltip line and right-click menu entry.
local _, ns = ...
local QM = ns.QM

local W, H = 460, 470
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
-- Window
------------------------------------------------------------------------
local function label(parent, font, x, y, w)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetJustifyH("LEFT")
    if w then fs:SetWidth(w) end
    return fs
end

local BG_COLS = { { "Battleground", 0 }, { "Games", 140 }, { "Win %", 190 }, { "Avg dmg", 240 }, { "Avg heal", 305 }, { "Avg KB", 370 } }

local function build()
    local f = CreateFrame("Frame", "QueMeProfileFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(W, H)
    f:SetPoint("CENTER", 260, 0)
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:SetFrameStrata("DIALOG")
    f:Hide()
    tinsert(UISpecialFrames, "QueMeProfileFrame")
    local title = f.TitleText or f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetText("Que Me profile")
    if not f.TitleText then title:SetPoint("TOP", 0, -5) end

    pf.name = label(f, "GameFontNormalLarge", 16, -32, W - 32)
    pf.sub = label(f, "GameFontHighlightSmall", 16, -54, W - 32)
    pf.hidden = label(f, "GameFontDisable", 16, -90, W - 32)

    pf.weekHead = label(f, "GameFontNormal", 16, -84)
    pf.week = label(f, "GameFontHighlightSmall", 16, -102, W - 32)

    pf.bgHead = label(f, "GameFontNormal", 16, -132)
    pf.bgHead:SetText("Battlegrounds (all verified matches)")
    pf.bgCols = {}
    for c, col in ipairs(BG_COLS) do
        local fs = label(f, "GameFontNormalSmall", 20 + col[2], -150)
        fs:SetText(col[1])
    end
    pf.bgRows = {}
    for i = 1, #ns.BGS + 1 do
        local row = {}
        for c, col in ipairs(BG_COLS) do
            row[c] = label(f, "GameFontHighlightSmall", 20 + col[2], -150 - i * 16)
        end
        pf.bgRows[i] = row
    end

    pf.repHead = label(f, "GameFontNormal", 16, -258)
    pf.repHead:SetText("Queuer reputation")
    pf.rep = label(f, "GameFontHighlightSmall", 16, -276, W - 32)

    pf.awardHead = label(f, "GameFontNormal", 16, -336)
    pf.awardHead:SetText("Weekly awards")
    pf.awards = label(f, "GameFontHighlightSmall", 16, -354, W - 32)

    local function btn(text, w)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(w, 22); b:SetText(text)
        return b
    end
    pf.up = btn("Thumbs up", 100); pf.up:SetPoint("BOTTOMLEFT", 14, 12)
    pf.down = btn("Thumbs down", 100); pf.down:SetPoint("LEFT", pf.up, "RIGHT", 6, 0)
    pf.up:SetScript("OnClick", function() QM:Rate(pf.current, 1); QM:RefreshProfile() end)
    pf.down:SetScript("OnClick", function() QM:Rate(pf.current, -1); QM:RefreshProfile() end)
    pf.refresh = btn("Refresh", 80); pf.refresh:SetPoint("BOTTOMRIGHT", -14, 12)
    pf.refresh:SetScript("OnClick", function() QM:RequestProfile(pf.current); C_Timer.After(2, function() QM:RefreshProfile() end) end)
    pf.note = label(f, "GameFontDisableSmall", 16, -440, W - 32)
    pf.note:ClearAllPoints(); pf.note:SetPoint("BOTTOMLEFT", 16, 40); pf.note:SetWidth(W - 32)
    pf.frame = f
end

function QM:ShowProfile(name)
    if not name or name == "" then return end
    if not pf.frame then build() end
    pf.current = self:FullName(name)
    self:RequestProfile(pf.current)
    pf.frame:Show()
    self:RefreshProfile()
    C_Timer.After(2, function() QM:RefreshProfile() end)
end

function QM:RefreshProfile()
    if not pf.frame or not pf.frame:IsShown() or not pf.current then return end
    local P = self:GetProfile(pf.current)
    local card = P.card
    pf.name:SetText(self:ClassColor(P.class, self:Short(P.name)))

    local isMe = self:IsMe(P.name)
    local showAll = not P.hidden or isMe
    local function setShown(shown)
        for _, w in ipairs({ pf.weekHead, pf.week, pf.bgHead, pf.repHead, pf.rep, pf.awardHead, pf.awards }) do w:SetShown(shown) end
        for _, row in ipairs(pf.bgRows) do for _, fs in ipairs(row) do fs:SetShown(shown) end end
    end

    local bits = {}
    if card.level and card.level > 0 then bits[#bits + 1] = "Level " .. card.level end
    if P.class then bits[#bits + 1] = className(P.class) end
    bits[#bits + 1] = card.addon and "|cff33ff99Que Me user|r" or "|cffaaaaaaSeen in matches|r"
    local line2 = {}
    if P.role then line2[#line2 + 1] = "Usual role: " .. (P.role == "HEAL" and "|cff33ff99Healer|r" or "|cffff6060DPS|r") end
    if P.fav then line2[#line2 + 1] = "Favourite: " .. self:BGName(P.fav) end
    if P.life and P.life.streak then line2[#line2 + 1] = "Win streak: " .. P.life.streak .. " (best " .. (P.life.best or 0) .. ")" end
    pf.sub:SetText(table.concat(bits, "  ·  ") .. "\n" .. table.concat(line2, "  ·  "))

    if P.hidden and not isMe then
        setShown(false)
        pf.hidden:Show()
        pf.hidden:SetText("This player has hidden their Que Me profile, so they're not on the leaderboard.")
        pf.up:Hide(); pf.down:Hide()
        pf.note:SetText("")
        return
    end
    pf.hidden:SetShown(isMe and P.hidden)
    pf.hidden:SetText(isMe and P.hidden and "|cffff6060Your profile is hidden.|r Others can't see this and you're off the leaderboard." or "")
    setShown(true)
    if isMe and P.hidden then
        pf.weekHead:Hide(); pf.week:Hide()
    end

    local ws = self:WeekStart()
    pf.weekHead:SetText("This week (since " .. weekText(ws) .. ")")
    local wk = P.week
    if wk then
        pf.week:SetText(string.format("%d games  ·  %d-%d (%s)  ·  Damage %s  ·  Healing %s  ·  Killing blows %d",
            wk.g, wk.w, wk.g - wk.w, self:Pct(wk.w, wk.g), self:Num(wk.dmg), self:Num(wk.heal), wk.kb))
    else
        pf.week:SetText("|cffaaaaaaNo verified matches this week.|r")
    end

    local i = 1
    local totals = { g = 0, w = 0, dmg = 0, heal = 0, kb = 0 }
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
    rep[#rep + 1] = string.format("Thumbs: |cff33ff99%d up|r / |cffff6060%d down|r from players they picked", P.up, P.down)
    pf.rep:SetText(table.concat(rep, "\n"))

    local aw = {}
    for j = #P.awards, math.max(1, #P.awards - 5), -1 do
        local a = P.awards[j]
        aw[#aw + 1] = string.format("|cffffd100%s|r  ·  week of %s  ·  bracket %s", self.AWARD_TEXT[a.a] or a.a, weekText(a.wk), self:BracketText(a.br))
    end
    pf.awards:SetText(#aw > 0 and table.concat(aw, "\n") or "|cffaaaaaaNo awards yet. Top Healer, Most Killing Blows and Best Win Rate are given each week.|r")

    local canRate = not isMe and self:CanRate(P.name)
    pf.up:SetShown(canRate); pf.down:SetShown(canRate)
    if canRate then
        local mine = self.S.ratings[P.name] and self.S.ratings[P.name][self:FullName(UnitName("player"))]
        if mine and mine.v > 0 then pf.up:LockHighlight() else pf.up:UnlockHighlight() end
        if mine and mine.v < 0 then pf.down:LockHighlight() else pf.down:UnlockHighlight() end
    end
    pf.note:SetText(P.known and "" or "Nothing known about this player yet. Stats appear after a verified match they played in.")
end

------------------------------------------------------------------------
-- Tooltip line
------------------------------------------------------------------------
local function unitFullName(unit)
    local n, r = UnitName(unit)
    if not n then return nil end
    return QM:FullName(r and r ~= "" and (n .. "-" .. r) or n)
end

local function addTooltipLine(tooltip)
    if not QM.S or not tooltip or not tooltip.GetUnit then return end
    local _, unit = tooltip:GetUnit()
    if not unit or not UnitIsPlayer(unit) then return end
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
    if contextData.unit and UnitIsPlayer(contextData.unit) then return unitFullName(contextData.unit) end
    local n = contextData.name
    if not n then return nil end
    if contextData.server and contextData.server ~= "" and not n:find("-", 1, true) then n = n .. "-" .. contextData.server end
    return n
end

function QM:InitProfileUI()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip == GameTooltip then addTooltipLine(tooltip) end
        end)
    elseif GameTooltip:HasScript("OnTooltipSetUnit") then
        GameTooltip:HookScript("OnTooltipSetUnit", addTooltipLine)
    end

    if Menu and Menu.ModifyMenu then
        for _, tag in ipairs(MENU_TAGS) do
            pcall(Menu.ModifyMenu, tag, function(_, rootDescription, contextData)
                local name = menuName(contextData)
                if not name then return end
                rootDescription:CreateDivider()
                rootDescription:CreateButton("Que Me profile", function() QM:ShowProfile(name) end)
            end)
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
    if self.lastMatch and S.matches[self.lastMatch] then
        local m = S.matches[self.lastMatch]
        local withDmg = 0
        for _, r in ipairs(m.rows or {}) do if (r.dmg or 0) > 0 or (r.heal or 0) > 0 then withDmg = withDmg + 1 end end
        self:Print(string.format("Last match: %s, %d players (%d with damage or healing), vouched by %d, %s.",
            self:BGName(m.bg), #(m.rows or {}), withDmg, self:WitnessCount(m), m.ok and "verified" or "not verified yet"))
    end
    self:Print(string.format("Sync: %s, %d stats messages waiting to send. Profile %s.",
        self:NetworkStatus(), self:StatsQueueLength(), self.db.hideProfile and "hidden" or "visible"))
end
