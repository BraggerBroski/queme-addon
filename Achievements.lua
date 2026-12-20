-- Que Me: personal battleground achievements, win streak and personal bests.
--
-- Worked out from the scoreboard of every battleground you finish (your own
-- copy, so they unlock straight away). Unlocked achievements and your best win
-- streak are shared on your profile card.
local _, ns = ...
local QM = ns.QM

-- Order matters: it is the bit order shared with other players. Add new ones
-- at the end only.
-- id, name, description, icon, kind, goal
QM.ACHIEVEMENTS = {
    { "dmg100", "Bruiser", "Do 100,000 damage in one battleground", "Ability_Warrior_DecisiveStrike", "dmg", 100000 },
    { "dmg200", "Wrecking Ball", "Do 200,000 damage in one battleground", "Ability_Warrior_Cleave", "dmg", 200000 },
    { "dmg400", "Siege Engine", "Do 400,000 damage in one battleground", "Ability_Warrior_SavageBlow", "dmg", 400000 },
    { "heal150", "Field Medic", "Heal 150,000 in one battleground", "Spell_Holy_Heal", "heal", 150000 },
    { "heal300", "Lifeline", "Heal 300,000 in one battleground", "Spell_Holy_GreaterHeal", "heal", 300000 },
    { "heal500", "Miracle Worker", "Heal 500,000 in one battleground", "Spell_Holy_Resurrection", "heal", 500000 },
    { "kb15", "Executioner", "Get 15 killing blows in one battleground", "Ability_Rogue_Eviscerate", "kb", 15 },
    { "kb30", "Reaper", "Get 30 killing blows in one battleground", "Spell_Shadow_DeathCoil", "kb", 30 },
    { "hk75", "In the Thick of It", "Get 75 honorable kills in one battleground", "Ability_Warrior_BattleShout", "hk", 75 },
    { "flawless", "Untouchable", "Win a battleground without dying", "Spell_Holy_DivineIntervention", "flag", 1 },
    { "topdmg", "Top of the Charts", "Do the most damage on the scoreboard", "INV_Sword_39", "flag", 1 },
    { "topheal", "Backbone", "Do the most healing on the scoreboard", "Spell_Nature_HealingTouch", "flag", 1 },
    { "topkb", "Apex Predator", "Get the most killing blows on the scoreboard", "Ability_Hunter_SniperShot", "flag", 1 },
    { "streak3", "On a Roll", "Win 3 battlegrounds in a row", "Spell_Nature_Bloodlust", "streak", 3 },
    { "streak5", "Unstoppable", "Win 5 battlegrounds in a row", "Ability_Warrior_Rampage", "streak", 5 },
    { "streak10", "Legendary", "Win 10 battlegrounds in a row", "INV_Misc_Head_Dragon_01", "streak", 10 },
    { "games10", "Regular", "Finish 10 battlegrounds", "INV_BannerPVP_01", "games", 10 },
    { "games100", "Veteran", "Finish 100 battlegrounds", "INV_BannerPVP_02", "games", 100 },
    { "tour", "Grand Tour", "Win Warsong Gulch, Arathi Basin, Darkspear Islands and Alterac Valley", "INV_Misc_Map_01", "tour", 4 },
    { "award", "Champion", "Earn a weekly award (Top Healer, Most Killing Blows or Best Win Rate)", "INV_Jewelry_Talisman_07", "award", 1 },
    { "queuer", "Organizer", "Form 10 groups as a queuer", "INV_Misc_Note_01", "groups", 10 },
    { "trusted", "Trusted", "Get 10 thumbs up from players you queued with", "Spell_Holy_SealOfWisdom", "thumbs", 10 },
}
local BY_ID = {}
for i, a in ipairs(QM.ACHIEVEMENTS) do BY_ID[a[1]] = i end

local function data()
    local S = QM.S
    if not S then return nil end
    S.ach = S.ach or {}
    local A = S.ach
    A.unlocked = A.unlocked or {}     -- id -> time
    A.best = A.best or { dmg = 0, heal = 0, kb = 0, hk = 0 }
    A.flags = A.flags or {}           -- id -> true for one-off feats
    A.wonBG = A.wonBG or {}           -- bg key -> true
    A.games = A.games or 0
    A.wins = A.wins or 0
    A.streak = A.streak or 0
    A.bestStreak = A.bestStreak or 0
    A.seen = A.seen or {}             -- match id -> true
    return A
end
QM.AchievementData = function() return data() end

-- Current value towards an achievement.
function QM:AchievementProgress(a)
    local A = data()
    if not A then return 0 end
    local kind = a[5]
    if kind == "dmg" or kind == "heal" or kind == "kb" or kind == "hk" then return A.best[kind] or 0 end
    if kind == "flag" then return A.flags[a[1]] and 1 or 0 end
    if kind == "streak" then return A.bestStreak end
    if kind == "games" then return A.games end
    if kind == "tour" then
        local n = 0
        for _, bg in ipairs(ns.BGS) do if A.wonBG[bg.key] then n = n + 1 end end
        return n
    end
    if kind == "award" then
        local aw = self.S.awards[self:MyName()]
        return aw and #aw or 0
    end
    if kind == "groups" then return self.S.me.groups or 0 end
    if kind == "thumbs" then return (self:ThumbCounts(self:MyName())) end
    return 0
end

-- Unlock anything newly reached. Announce when `announce` is true.
function QM:UpdateAchievements(announce)
    local A = data()
    if not A then return end
    local new = {}
    for _, a in ipairs(self.ACHIEVEMENTS) do
        if not A.unlocked[a[1]] and self:AchievementProgress(a) >= a[6] then
            A.unlocked[a[1]] = self:Now()
            new[#new + 1] = a
        end
    end
    if #new > 0 then
        if announce then
            for _, a in ipairs(new) do
                self:Print("|cffffd100Achievement unlocked:|r " .. a[2] .. " (" .. a[3] .. ")")
            end
            self:Notify("Achievement: " .. new[1][2] .. (#new > 1 and (" +" .. (#new - 1) .. " more") or ""))
        end
        if self.ProfileChanged then self:ProfileChanged() end
    end
    return new
end

-- Count one finished battleground of mine.
function QM:RecordMyMatch(fp, m)
    local A = data()
    if not A or not m or not m.rows or A.seen[fp] then return end
    local mine
    local top = { dmg = 0, heal = 0, kb = 0 }
    for _, r in ipairs(m.rows) do
        if self:IsMe(r.n) then mine = r end
        top.dmg = math.max(top.dmg, r.dmg or 0)
        top.heal = math.max(top.heal, r.heal or 0)
        top.kb = math.max(top.kb, r.kb or 0)
    end
    if not mine then return end
    A.seen[fp] = true
    local won = mine.f == m.win
    A.games = A.games + 1
    if won then
        A.wins = A.wins + 1
        A.streak = A.streak + 1
        A.bestStreak = math.max(A.bestStreak, A.streak)
        if m.bg then A.wonBG[m.bg] = true end
        if (mine.d or 0) == 0 then A.flags.flawless = true end
    else
        A.streak = 0
    end
    for _, k in ipairs({ "dmg", "heal", "kb", "hk" }) do
        A.best[k] = math.max(A.best[k] or 0, mine[k] or 0)
    end
    if (mine.dmg or 0) > 0 and mine.dmg >= top.dmg then A.flags.topdmg = true end
    if (mine.heal or 0) > 0 and mine.heal >= top.heal then A.flags.topheal = true end
    if (mine.kb or 0) > 0 and mine.kb >= top.kb then A.flags.topkb = true end
    self:UpdateAchievements(true)
end

-- Bitmask of unlocked achievements, for the profile card.
function QM:AchievementMask()
    local A = data()
    if not A then return 0 end
    local mask, bitv = 0, 1
    for _, a in ipairs(self.ACHIEVEMENTS) do
        if A.unlocked[a[1]] then mask = mask + bitv end
        bitv = bitv * 2
    end
    return mask
end

-- List of achievements in a mask (from another player's card).
function QM:AchievementsFromMask(mask)
    local out = {}
    mask = tonumber(mask) or 0
    for _, a in ipairs(self.ACHIEVEMENTS) do
        if mask % 2 == 1 then out[#out + 1] = a end
        mask = math.floor(mask / 2)
    end
    return out
end

function QM:AchievementById(id) return self.ACHIEVEMENTS[BY_ID[id]] end
