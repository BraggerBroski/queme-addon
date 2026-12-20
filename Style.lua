-- Que Me: shared look. Dark warm panels, bronze borders, gold headers.
local _, ns = ...
local QM = ns.QM

QM.COLORS = {
    gold = { 1, 0.82, 0 },
    bronze = { 0.78, 0.58, 0.28 },
    panel = { 0.07, 0.055, 0.04 },
    card = { 0.10, 0.08, 0.06 },
}

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
QM.BACKDROP_TEMPLATE = BACKDROP_TEMPLATE

local CARD_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

-- Give a frame the card look (it must have been made with the backdrop template).
function QM:StyleCard(f, alpha)
    if not f.SetBackdrop then return f end
    local c, b = self.COLORS.card, self.COLORS.bronze
    f:SetBackdrop(CARD_BACKDROP)
    f:SetBackdropColor(c[1], c[2], c[3], alpha or 0.85)
    f:SetBackdropBorderColor(b[1], b[2], b[3], 0.9)
    return f
end

-- A bordered box with an optional gold, upper-case heading.
function QM:Card(parent, title)
    local f = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    self:StyleCard(f)
    if title then
        f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        f.title:SetPoint("TOPLEFT", 10, -8)
        f.title:SetText(title:upper())
    end
    return f
end

-- The main window frame: dark stone with a bronze-tinted dialog border.
function QM:StyleWindow(f)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 11, top = 11, bottom = 11 },
        })
        f:SetBackdropColor(1, 1, 1, 1)
        local b = self.COLORS.bronze
        f:SetBackdropBorderColor(b[1] + 0.15, b[2] + 0.12, b[3] + 0.05, 1)
    end
    -- Warm the background a little.
    local tint = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    tint:SetPoint("TOPLEFT", 11, -11)
    tint:SetPoint("BOTTOMRIGHT", -11, 11)
    local p = self.COLORS.panel
    tint:SetColorTexture(p[1], p[2], p[3], 0.55)
end

-- Gold title plate sitting on the top border.
function QM:TitlePlate(f, text)
    local plate = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    plate:SetSize(230, 34)
    plate:SetPoint("CENTER", f, "TOP", 0, -4)
    plate:SetFrameLevel(f:GetFrameLevel() + 5)
    if plate.SetBackdrop then
        plate:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = false, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        local p, b = self.COLORS.panel, self.COLORS.bronze
        plate:SetBackdropColor(p[1], p[2], p[3], 1)
        plate:SetBackdropBorderColor(b[1] + 0.15, b[2] + 0.12, b[3] + 0.05, 1)
    end
    plate.text = plate:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    plate.text:SetPoint("CENTER", 0, 0)
    plate.text:SetText(text)
    return plate
end

-- A thin bronze rule.
function QM:Rule(parent, layer)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    local b = self.COLORS.bronze
    t:SetColorTexture(b[1], b[2], b[3], 0.5)
    t:SetHeight(1)
    return t
end
