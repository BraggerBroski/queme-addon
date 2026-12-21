-- Que Me: the Achievements tab. Every achievement as a tile with its progress,
-- filtered by battleground, and your record for the battleground picked.
local _, ns = ...
local QM = ns.QM

local W8 = "Interface\\Buttons\\WHITE8x8"
local COLS, ROWS = 2, 8
local TILE_H, GAP = 46, 6
local FILTERS = { { "ALL", "All" }, { "GEN", "General" } }
for _, bg in ipairs(ns.BGS) do FILTERS[#FILTERS + 1] = { bg.key, bg.key } end

local ui = {}

local function label(parent, font, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if text then fs:SetText(text) end
    return fs
end

local function bar(parent, w, h)
    local b = CreateFrame("StatusBar", nil, parent)
    b:SetSize(w, h)
    b:SetStatusBarTexture(W8)
    b:SetStatusBarColor(0.85, 0.6, 0.15)
    b:SetMinMaxValues(0, 1)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.5)
    return b
end

local function fmtNum(v, goal)
    if goal >= 1000 then return QM:Num(v) end
    return tostring(math.floor(v))
end

-- "3 / 25", or nil for one-off feats.
function QM:AchievementProgressText(a)
    local goal = a[6]
    if goal <= 1 then return nil end
    local cur = math.min(self:AchievementProgress(a), goal)
    return fmtNum(cur, goal) .. " / " .. fmtNum(goal, goal)
end

function QM:AchievementCategoryName(a)
    local c = self:AchievementCategory(a)
    return c == "GEN" and "General" or self:BGName(c)
end

-- Tooltip for one achievement of mine (also used on the General tab).
function QM:AchievementTooltip(owner, a)
    local A = self.AchievementData()
    local when = A and A.unlocked[a[1]]
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(a[2], when and 1 or 0.6, when and 0.82 or 0.6, when and 0 or 0.6)
    GameTooltip:AddLine(a[3], 1, 1, 1, true)
    GameTooltip:AddLine(self:AchievementCategoryName(a), 0.6, 0.6, 0.6)
    if when then
        GameTooltip:AddLine("Unlocked " .. date("%b %d, %Y", when), 0.2, 1, 0.6)
    else
        local p = self:AchievementProgressText(a)
        if p then GameTooltip:AddLine("Progress: " .. p, 0.8, 0.8, 0.8) end
    end
    if a[8] and ({ cap = 1, ret = 1, bas = 1, bdef = 1, gas = 1, tas = 1, def = 1, obj = 1 })[a[8]] then
        GameTooltip:AddLine("Read from the objective columns of the scoreboard.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

-- How close I am to an achievement, 0 to 1.
function QM:AchievementFraction(a)
    return math.min(1, self:AchievementProgress(a) / math.max(1, a[6]))
end

local function Tile(parent, w)
    local t = CreateFrame("Frame", nil, parent, QM.BACKDROP_TEMPLATE)
    t:SetSize(w, TILE_H)
    QM:StyleCard(t, 0.9)
    t.iconBg = CreateFrame("Frame", nil, t, QM.BACKDROP_TEMPLATE)
    t.iconBg:SetSize(36, 36)
    t.iconBg:SetPoint("LEFT", 5, 0)
    QM:StyleCard(t.iconBg, 1)
    t.icon = t.iconBg:CreateTexture(nil, "ARTWORK")
    t.icon:SetPoint("TOPLEFT", 3, -3); t.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t.name = label(t, "GameFontNormal")
    t.name:SetPoint("TOPLEFT", 48, -7)
    t.name:SetPoint("RIGHT", t, "RIGHT", -92, 0)
    t.name:SetWordWrap(false)
    t.status = label(t, "GameFontHighlightSmall")
    t.status:SetPoint("TOPRIGHT", -8, -8)
    t.status:SetJustifyH("RIGHT")
    t.desc = label(t, "GameFontHighlightSmall")
    t.desc:SetPoint("TOPLEFT", 48, -23)
    t.desc:SetPoint("RIGHT", t, "RIGHT", -8, 0)
    t.desc:SetWordWrap(false)
    t.bar = bar(t, 10, 3)
    t.bar:SetPoint("BOTTOMLEFT", 48, 6)
    t.bar:SetPoint("BOTTOMRIGHT", -8, 6)
    t:EnableMouse(true)
    t:SetScript("OnEnter", function(self) if self.a then QM:AchievementTooltip(self, self.a) end end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return t
end

function QM:BuildAchievementsPanel(p)
    local CW = QM.CONTENT_W
    ui.filter = "ALL"
    ui.offset = 0

    local card = QM:Card(p, "Your achievements")
    card:SetPoint("TOPLEFT", 0, 0); card:SetPoint("RIGHT", 0, 0); card:SetHeight(88)
    ui.count = label(card, "GameFontHighlightLarge")
    ui.count:SetPoint("TOPLEFT", 12, -30)
    ui.bar = bar(card, 200, 6)
    ui.bar:SetPoint("TOPLEFT", 12, -54)
    ui.line = label(card, "GameFontHighlightSmall")
    ui.line:SetPoint("BOTTOMLEFT", 12, 10)
    ui.line:SetPoint("RIGHT", card, "RIGHT", -12, 0)
    ui.line:SetWordWrap(false)
    ui.record = label(card, "GameFontHighlightSmall")
    ui.record:SetPoint("TOPRIGHT", -12, -38)
    ui.record:SetPoint("LEFT", card, "LEFT", 230, 0)
    ui.record:SetJustifyH("RIGHT")
    ui.record:SetSpacing(3)

    ui.filters = {}
    local fw = 58
    for i = #FILTERS, 1, -1 do
        local f = FILTERS[i]
        local b = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
        b:SetSize(fw, 20)
        b:SetText(f[2])
        b:SetPoint("TOPRIGHT", -10 - (#FILTERS - i) * (fw + 4), -7)
        b.key = f[1]
        b:SetScript("OnClick", function(self)
            ui.filter = self.key
            ui.offset = 0
            QM:RefreshAchievementsPanel()
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.key == "ALL" and "All achievements" or self.key == "GEN" and "General achievements"
                or QM:BGName(self.key))
            if self.of then GameTooltip:AddLine(self.n .. " / " .. self.of .. " unlocked", 1, 1, 1) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ui.filters[i] = b
    end

    local grid = CreateFrame("Frame", nil, p)
    grid:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -8)
    grid:SetPoint("BOTTOMRIGHT", 0, 18)
    local tw = math.floor((CW - (COLS - 1) * 8) / COLS)
    ui.tiles = {}
    for i = 1, COLS * ROWS do
        local t = Tile(grid, tw)
        local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
        t:SetPoint("TOPLEFT", col * (tw + 8), -row * (TILE_H + GAP))
        ui.tiles[i] = t
    end
    grid:EnableMouseWheel(true)
    grid:SetScript("OnMouseWheel", function(_, delta)
        local maxOff = math.max(0, math.ceil((ui.n or 0) / COLS) - ROWS)
        ui.offset = math.max(0, math.min(maxOff, ui.offset - delta))
        QM:RefreshAchievementsPanel()
    end)
    ui.status = label(p, "GameFontDisableSmall")
    ui.status:SetPoint("BOTTOMLEFT", 2, 2)
    ui.status:SetPoint("RIGHT", p, "RIGHT", -2, 0)
end

-- One line on my record in a battleground, with its objective bests.
local OBJ_TEXT = {
    WSG = { { "cap", "flag captures" }, { "ret", "flag returns" } },
    AB = { { "bas", "bases assaulted" }, { "bdef", "bases defended" } },
    DI = { { "obj", "objectives" } },
    AV = { { "gas", "graveyards assaulted" }, { "tas", "towers assaulted" }, { "def", "defended" } },
}

function QM:BGRecordText(key)
    local A = self.AchievementData()
    local R = A and A.bgs[key]
    if not R or R.g == 0 then return "|cff888888No games of " .. self:BGName(key) .. " counted yet.|r" end
    local l1 = string.format("|cffffd100%s:|r %d played  ·  |cff33ff99%d won|r  ·  %s", self:BGName(key), R.g, R.w, self:Pct(R.w, R.g))
    local best = {}
    for _, o in ipairs(OBJ_TEXT[key] or {}) do best[#best + 1] = (R[o[1]] or 0) .. " " .. o[2] end
    best[#best + 1] = (R.kb or 0) .. " killing blows"
    return l1 .. "\n|cffaaaaaaBest in one game:|r " .. table.concat(best, ", ")
end

function QM:RefreshAchievementsPanel()
    if not ui.tiles then return end
    local A = self.AchievementData()
    local list, got = {}, 0
    for _, a in ipairs(self.ACHIEVEMENTS) do
        local unlocked = A and A.unlocked[a[1]]
        if unlocked then got = got + 1 end
        if ui.filter == "ALL" or self:AchievementCategory(a) == ui.filter then list[#list + 1] = a end
    end
    ui.n = #list
    local maxOff = math.max(0, math.ceil(#list / COLS) - ROWS)
    if ui.offset > maxOff then ui.offset = maxOff end

    ui.count:SetText(string.format("|cffffd100%d|r / %d unlocked", got, #self.ACHIEVEMENTS))
    ui.bar:SetValue(got / math.max(1, #self.ACHIEVEMENTS))
    for _, b in ipairs(ui.filters) do
        if b.key == ui.filter then b:LockHighlight() else b:UnlockHighlight() end
        local n, of = 0, 0
        for _, a in ipairs(self.ACHIEVEMENTS) do
            if b.key == "ALL" or self:AchievementCategory(a) == b.key then
                of = of + 1
                if A and A.unlocked[a[1]] then n = n + 1 end
            end
        end
        b.n, b.of = n, of
    end

    if ui.filter == "ALL" or ui.filter == "GEN" then
        ui.record:SetText(A and string.format("Win streak |cffffd100%d|r (best %d)  ·  %d wins from %d battlegrounds",
            A.streak, A.bestStreak, A.wins, A.games) or "")
    else
        ui.record:SetText(self:BGRecordText(ui.filter))
    end
    if A then
        ui.line:SetText(string.format("|cffffd100Best in one battleground:|r  %s damage  ·  %s healing  ·  %d killing blows  ·  %d honorable kills",
            self:Num(A.best.dmg), self:Num(A.best.heal), A.best.kb or 0, A.best.hk or 0))
    end

    for i, t in ipairs(ui.tiles) do
        local a = list[i + ui.offset * COLS]
        t.a = a
        if not a then
            t:Hide()
        else
            t:Show()
            local when = A and A.unlocked[a[1]]
            t.icon:SetTexture("Interface\\Icons\\" .. a[4])
            t.icon:SetDesaturated(not when)
            t.icon:SetAlpha(when and 1 or 0.45)
            if when and t.iconBg.SetBackdropBorderColor then t.iconBg:SetBackdropBorderColor(1, 0.82, 0, 1)
            else QM:StyleCard(t.iconBg, 1) end
            local cat = self:AchievementCategory(a)
            local tag = (ui.filter == "ALL" and cat ~= "GEN") and ("  |cff888888" .. cat .. "|r") or ""
            t.name:SetText((when and a[2] or ("|cffaaaaaa" .. a[2] .. "|r")) .. tag)
            t.desc:SetText(a[3])
            local prog = self:AchievementProgressText(a)
            if when then
                t.status:SetText("|cff33ff99" .. date("%b %d", when) .. "|r")
                t.bar:Hide()
            else
                t.status:SetText(prog and ("|cffaaaaaa" .. prog .. "|r") or "|cff666666Locked|r")
                t.bar:SetShown(prog ~= nil)
                t.bar:SetValue(self:AchievementFraction(a))
            end
        end
    end

    local first, last = ui.offset * COLS + 1, math.min(#list, (ui.offset + ROWS) * COLS)
    local f = ui.filter
    local fname = f == "ALL" and "All" or f == "GEN" and "General" or self:BGName(f)
    local shown = 0
    for _, a in ipairs(list) do if A and A.unlocked[a[1]] then shown = shown + 1 end end
    local s = string.format("%s: %d of %d unlocked", fname, shown, #list)
    if #list > COLS * ROWS then s = s .. string.format("  ·  showing %d-%d, scroll for more", first, last) end
    ui.status:SetText(s .. "  ·  Unlocks when you finish a battleground with Que Me running.")
end
