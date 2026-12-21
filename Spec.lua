-- Que Me: your talent spec, and the role it suggests.
-- The tree with the most points names your spec ("Holy 31/20/0"). Healing
-- trees suggest Healer; anything else suggests DPS. Players can still pick
-- the other role by hand, since some hybrids heal from other trees.
local _, ns = ...
local QM = ns.QM

-- Talent trees that heal, by class and tree number (the game's order).
local HEAL_TREES = {
    PRIEST = { [1] = true, [2] = true },   -- Discipline, Holy
    PALADIN = { [1] = true },              -- Holy
    DRUID = { [3] = true },                -- Restoration
    SHAMAN = { [3] = true },               -- Restoration
}
QM.HEAL_TREES = HEAL_TREES

-- Name and points of one tree. GetTalentTabInfo returns different things on
-- different clients: (name, icon, points, file) or (id, name, desc, icon, points, ...).
local function tabInfo(i)
    local r = { pcall(GetTalentTabInfo, i) }
    if not r[1] then return end
    if type(r[2]) == "number" and type(r[3]) == "string" then
        return r[3], tonumber(r[6]) or 0
    end
    if type(r[2]) == "string" then
        return r[2], tonumber(r[4]) or 0
    end
end

-- Returns spec name, points text ("31/20/0") and the suggested role, or nil
-- before level 10 or when talents can't be read.
function QM:MySpec()
    if not (GetNumTalentTabs and GetTalentTabInfo) then return end
    local ok, n = pcall(GetNumTalentTabs)
    if not ok or not n or n < 1 then return end
    local best, bestPts, total, pts = nil, -1, 0, {}
    for i = 1, n do
        local name, p = tabInfo(i)
        p = p or 0
        pts[i] = p
        total = total + p
        if name and p > bestPts then best, bestPts = i, p end
    end
    if not best or total == 0 then return end
    local name = tabInfo(best)
    local _, classFile = UnitClass("player")
    local heals = HEAL_TREES[classFile] and HEAL_TREES[classFile][best]
    return name, table.concat(pts, "/"), heals and "HEAL" or "DPS"
end

-- Short label for a list: "Holy", "Resto 0/5/46".
function QM:SpecText(spec, points, withPoints)
    if not spec or spec == "" then return "" end
    local s = spec
    if #s > 11 then s = s:sub(1, 5) .. "." end
    if withPoints and points and points ~= "" then s = s .. " |cff888888" .. points .. "|r" end
    return s
end

-- Follow the talents unless the player picked a role by hand.
function QM:UpdateRoleFromSpec()
    if not self.db then return end
    local spec, points, role = self:MySpec()
    local changed = spec ~= self.mySpec or points ~= self.myPoints
    self.mySpec, self.myPoints, self.mySpecRole = spec, points, role
    if role and not self.db.roleManual and self.db.role ~= role then
        self.db.role = role
        changed = true
    end
    if changed then
        if self.seeking then self:BroadcastSeek(false) end
        self:Changed()
    end
end

-- Picking a role by hand. Picking the one the talents suggest goes back to automatic.
function QM:SetRole(role)
    self.db.role = role
    self.db.roleManual = (self.mySpecRole ~= nil and role ~= self.mySpecRole) or nil
    if self.seeking then self:BroadcastSeek(false) end
    self:Changed()
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "SPELLS_CHANGED" }) do
    pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", function()
    if QM.specPending then return end
    QM.specPending = true
    QM.After(1, "spec", function() QM.specPending = false; QM:UpdateRoleFromSpec() end)
end)
