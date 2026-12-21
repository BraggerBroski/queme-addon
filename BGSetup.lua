-- Que Me: battleground setup. Game settings that help in a battleground, set in
-- one click and put back the way they were afterwards. Only settings the game
-- client actually has are offered.
local _, ns = ...
local QM = ns.QM

-- cvar, value in battlegrounds, label, on by default, only ever raise it
QM.BG_CVARS = {
    { "nameplateMaxDistance", "41", "See enemy nameplates from as far as the game allows", true, true },
    { "nameplateShowEnemies", "1", "Always show enemy nameplates", true },
    { "ShowClassColorInNameplate", "1", "Class colors on enemy nameplates", true },
    { "nameplateShowEnemyTotems", "1", "Show enemy totems' nameplates", true },
    { "nameplateShowEnemyPets", "0", "Hide enemy pets' nameplates (less clutter)", false },
    { "nameplateShowEnemyGuardians", "0", "Hide enemy guardians' nameplates", false },
    { "nameplateShowFriends", "0", "Hide friendly nameplates", false },
    { "nameplateMotion", "1", "Stack nameplates so they don't overlap", false },
    { "UnitNameEnemyPlayerName", "1", "Show enemy player names", true },
    { "showTargetOfTarget", "1", "Show the target of your target", true },
    { "cameraDistanceMaxZoomFactor", "2.6", "Let the camera zoom out further", true, true },
}

local function getCVar(name)
    if C_CVar and C_CVar.GetCVar then return C_CVar.GetCVar(name) end
    return GetCVar and GetCVar(name)
end

local function setCVar(name, value)
    if C_CVar and C_CVar.SetCVar then return pcall(C_CVar.SetCVar, name, value) end
    return pcall(SetCVar, name, value)
end

function QM:BGSetupDB()
    local s = self.db.bgSetup
    if type(s) ~= "table" then s = {}; self.db.bgSetup = s end
    s.picks = s.picks or {}
    s.saved = s.saved or {}
    for _, c in ipairs(QM.BG_CVARS) do
        if s.picks[c[1]] == nil then s.picks[c[1]] = c[4] end
    end
    return s
end

-- The settings this client has.
function QM:AvailableBGCVars()
    local out = {}
    for _, c in ipairs(QM.BG_CVARS) do
        if getCVar(c[1]) ~= nil then out[#out + 1] = c end
    end
    return out
end

function QM:BGSetupApplied()
    return next(self:BGSetupDB().saved) ~= nil
end

-- Turn on the picked settings, remembering what they were. Returns how many changed.
function QM:ApplyBGSetup(quiet)
    if InCombatLockdown and InCombatLockdown() then
        self.bgSetupPending = "apply"
        if not quiet then self:Print("You're in combat. Your battleground settings go on when combat ends.") end
        return 0
    end
    local s = self:BGSetupDB()
    local n = 0
    for _, c in ipairs(self:AvailableBGCVars()) do
        local name, value = c[1], c[2]
        if s.picks[name] then
            local cur = getCVar(name)
            local lower = c[5] and tonumber(cur) and tonumber(cur) >= tonumber(value)
            if not lower and tostring(cur) ~= value then
                if s.saved[name] == nil then s.saved[name] = cur end
                if setCVar(name, value) then n = n + 1 end
            end
        end
    end
    if not quiet then self:Print(string.format("Battleground settings on (%d changed). \"Restore\" puts yours back.", n)) end
    self:Changed()
    return n
end

-- Put back every setting Que Me changed.
function QM:RestoreBGSetup(quiet)
    if InCombatLockdown and InCombatLockdown() then
        self.bgSetupPending = "restore"
        if not quiet then self:Print("You're in combat. Your settings go back when combat ends.") end
        return 0
    end
    local s = self:BGSetupDB()
    local n = 0
    for name, old in pairs(s.saved) do
        if setCVar(name, old) then n = n + 1 end
        s.saved[name] = nil
    end
    if not quiet then self:Print(string.format("Your own settings are back (%d).", n)) end
    self:Changed()
    return n
end

------------------------------------------------------------------------
-- Tab targets enemy players only. While in a battleground, the keys you use
-- for "Target nearest enemy" (Tab) and "Target previous enemy" are pointed at
-- the players-only versions of those, so Tab skips pets, totems and guardians.
-- These are temporary key bindings: your own bindings are never changed, and
-- they go away when you leave the battleground or turn the option off.
------------------------------------------------------------------------
local bindOwner = CreateFrame("Frame")
local TAB_SWAPS = {
    { "TARGETNEARESTENEMY", "TARGETNEARESTENEMYPLAYER" },
    { "TARGETPREVIOUSENEMY", "TARGETPREVIOUSENEMYPLAYER" },
}

local function inBG()
    local _, instanceType = GetInstanceInfo()
    return instanceType == "pvp"
end

-- Returns how many keys now target players only.
function QM:UpdateTabTargeting()
    if InCombatLockdown and InCombatLockdown() then
        self.tabPending = true
        return 0
    end
    self.tabPending = nil
    if ClearOverrideBindings then ClearOverrideBindings(bindOwner) end
    if not (self.db.tabPlayersOnly and inBG() and SetOverrideBinding and GetBindingKey) then
        self.tabKeys = 0
        return 0
    end
    local n = 0
    for _, swap in ipairs(TAB_SWAPS) do
        for _, key in ipairs({ GetBindingKey(swap[1]) }) do
            if type(key) == "string" and key ~= "" then
                SetOverrideBinding(bindOwner, false, key, swap[2])
                n = n + 1
            end
        end
    end
    self.tabKeys = n
    return n
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", QM.Safe("bg setup", function(_, event)
    if not QM.db then return end
    if event == "PLAYER_REGEN_ENABLED" then
        if QM.tabPending then QM:UpdateTabTargeting() end
        local p = QM.bgSetupPending
        QM.bgSetupPending = nil
        if p == "apply" then QM:ApplyBGSetup(true) elseif p == "restore" then QM:RestoreBGSetup(true) end
        return
    end
    QM:UpdateTabTargeting()
    local s = QM:BGSetupDB()
    if not s.auto then return end
    local _, instanceType = GetInstanceInfo()
    if instanceType == "pvp" then
        QM:ApplyBGSetup(true)
        QM.bgSetupAuto = true
    elseif QM:BGSetupApplied() and (QM.bgSetupAuto or s.autoApplied) then
        QM:RestoreBGSetup(true)
        QM.bgSetupAuto = nil
    end
    s.autoApplied = QM.bgSetupAuto
end))
