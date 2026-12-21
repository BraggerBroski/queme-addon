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
    -- v0.7: more general ones, then seven for each battleground. Battleground
    -- ones carry the battleground key and the stat they count (see BG_STATS).
    { "wins50", "Conqueror", "Win 50 battlegrounds", "INV_Sword_48", "wins", 50 },
    { "wins250", "Warmonger", "Win 250 battlegrounds", "INV_Axe_09", "wins", 250 },
    -- Warsong Gulch
    { "wsg_win", "Gulch Victor", "Win Warsong Gulch", "INV_Misc_Rune_07", "bg", 1, "WSG", "w" },
    { "wsg_win25", "Warsong Veteran", "Win Warsong Gulch 25 times", "INV_BannerPVP_01", "bg", 25, "WSG", "w" },
    { "wsg_cap", "Flag Runner", "Capture a flag in Warsong Gulch", "INV_BannerPVP_02", "bg", 1, "WSG", "cap" },
    { "wsg_cap3", "Hat Trick", "Capture 3 flags in one Warsong Gulch", "Ability_Rogue_Sprint", "bg", 3, "WSG", "cap" },
    { "wsg_ret5", "Not on My Watch", "Return 5 flags in one Warsong Gulch", "Ability_Warrior_ShieldWall", "bg", 5, "WSG", "ret" },
    { "wsg_kb10", "Gulch Butcher", "Get 10 killing blows in one Warsong Gulch", "Ability_Warrior_Decapitate", "bg", 10, "WSG", "kb" },
    { "wsg_flawless", "Ghost of the Gulch", "Win Warsong Gulch without dying", "Spell_Shadow_Twilight", "bg", 1, "WSG", "flawless" },
    -- Arathi Basin
    { "ab_win", "Basin Victor", "Win Arathi Basin", "INV_Misc_Rune_08", "bg", 1, "AB", "w" },
    { "ab_win25", "Arathi Veteran", "Win Arathi Basin 25 times", "INV_Jewelry_Amulet_07", "bg", 25, "AB", "w" },
    { "ab_bas", "Assault!", "Assault a base in Arathi Basin", "Ability_Warrior_Charge", "bg", 1, "AB", "bas" },
    { "ab_bas3", "Land Grab", "Assault 3 bases in one Arathi Basin", "INV_Misc_Map_02", "bg", 3, "AB", "bas" },
    { "ab_bdef3", "Hold the Line", "Defend 3 bases in one Arathi Basin", "Ability_Defend", "bg", 3, "AB", "bdef" },
    { "ab_kb10", "Basin Brawler", "Get 10 killing blows in one Arathi Basin", "Ability_Warrior_Sunder", "bg", 10, "AB", "kb" },
    { "ab_topheal", "Field Hospital", "Do the most healing in an Arathi Basin", "Spell_Holy_Renew", "bg", 1, "AB", "topheal" },
    -- Darkspear Islands
    { "di_win", "Island Victor", "Win Darkspear Islands", "INV_Misc_Rune_09", "bg", 1, "DI", "w" },
    { "di_win25", "Darkspear Veteran", "Win Darkspear Islands 25 times", "INV_Misc_Bone_TrollSkull_01", "bg", 25, "DI", "w" },
    { "di_obj", "Islander", "Score an objective in Darkspear Islands (a flag or a base)", "INV_Misc_Shell_01", "bg", 1, "DI", "obj" },
    { "di_obj5", "Island Conqueror", "Score 5 objectives in one Darkspear Islands", "Spell_Nature_Tranquility", "bg", 5, "DI", "obj" },
    { "di_kb10", "Headhunter", "Get 10 killing blows in one Darkspear Islands", "INV_Spear_04", "bg", 10, "DI", "kb" },
    { "di_topdmg", "Voodoo Fury", "Do the most damage in a Darkspear Islands", "Spell_Shadow_Shadowbolt", "bg", 1, "DI", "topdmg" },
    { "di_flawless", "Untouchable Islander", "Win Darkspear Islands without dying", "Spell_Nature_Invisibilty", "bg", 1, "DI", "flawless" },
    -- Alterac Valley
    { "av_win", "Alterac Victor", "Win Alterac Valley", "INV_Misc_Rune_10", "bg", 1, "AV", "w" },
    { "av_win10", "Lord of the Valley", "Win Alterac Valley 10 times", "INV_Jewelry_Necklace_21", "bg", 10, "AV", "w" },
    { "av_gas2", "Grave Robber", "Assault 2 graveyards in one Alterac Valley", "Spell_Shadow_AnimateDead", "bg", 2, "AV", "gas" },
    { "av_tas2", "Tower Toppler", "Assault 2 towers in one Alterac Valley", "INV_Misc_Bomb_04", "bg", 2, "AV", "tas" },
    { "av_def3", "Bulwark", "Defend 3 graveyards or towers in one Alterac Valley", "INV_Shield_05", "bg", 3, "AV", "def" },
    { "av_hk100", "Meat Grinder", "Get 100 honorable kills in one Alterac Valley", "Ability_Warrior_BloodFrenzy", "bg", 100, "AV", "hk" },
    { "av_dmg500", "Avalanche", "Do 500,000 damage in one Alterac Valley", "Spell_Frost_IceStorm", "bg", 500000, "AV", "dmg" },
}
-- Achievements travel as a bitmask in a number: keep the list at 53 or fewer.
assert(#QM.ACHIEVEMENTS <= 53, "too many achievements for the profile bitmask")

-- Battleground objective columns, matched by name. Each stat is the best in one
-- game; "obj" adds up every objective column, "def" the defended ones.
local STAT_WORDS = {
    { "cap", "flag", "captur" }, { "ret", "flag", "return" },
    { "bas", "base", "assault" }, { "bdef", "base", "defend" },
    { "gas", "graveyard", "assault" }, { "gdef", "graveyard", "defend" },
    { "tas", "tower", "assault" }, { "tdef", "tower", "defend" },
}
-- Column order when the names aren't in English (the game's own order).
local STAT_ORDER = {
    WSG = { "cap", "ret" },
    AB = { "bas", "bdef" },
    AV = { "gas", "gdef", "tas", "tdef" },
}
-- Per battleground: g games, w wins; the rest are bests in one game, or 1 for a feat.
local BG_STATS = { "kb", "hk", "dmg", "heal", "cap", "ret", "bas", "bdef", "gas", "gdef", "tas", "tdef", "def", "obj" }

-- Category of an achievement: a battleground key, or "GEN".
function QM:AchievementCategory(a) return a[7] or "GEN" end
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
    A.bgs = A.bgs or {}               -- bg key -> { g, w, bests..., feats }
    if not A.bgsFilled and S.history then
        -- First run with per-battleground achievements: count the history I have.
        A.bgsFilled = true
        for _, e in ipairs(S.history or {}) do
            QM:CountBGGame(A, e.bg, e.won, e, { dmg = e.rd == 1 and (e.dmg or 0) > 0, heal = e.rh == 1 and (e.heal or 0) > 0 }, e.obj)
        end
    end
    return A
end

function QM:BGRecord(A, bg)
    A.bgs[bg] = A.bgs[bg] or { g = 0, w = 0 }
    return A.bgs[bg]
end

-- Add one game to a battleground's record. row: my scoreboard row (kb, hk, d,
-- dmg, heal); tops: which columns I topped; obj: my objective columns.
function QM:CountBGGame(A, bg, won, row, tops, obj)
    if not bg or bg == "BG" or not A then return end
    local R = self:BGRecord(A, bg)
    R.g = R.g + 1
    if won then
        R.w = R.w + 1
        if (row.d or 0) == 0 then R.flawless = 1 end
    end
    local vals = {}
    for k, v in pairs(obj or {}) do vals[k] = v end
    vals.kb, vals.hk, vals.dmg, vals.heal = row.kb, row.hk, row.dmg, row.heal
    vals.def = (vals.gdef or 0) + (vals.tdef or 0) + (vals.bdef or 0)
    for _, k in ipairs(BG_STATS) do
        local v = tonumber(vals[k]) or 0
        if v > (R[k] or 0) then R[k] = v end
    end
    tops = tops or {}
    if tops.dmg then R.topdmg = 1 end
    if tops.heal then R.topheal = 1 end
    if tops.kb then R.topkb = 1 end
end

-- My objective columns (flag captures, bases assaulted...) from scoreboard row
-- i, or nil when the game doesn't show any.
function QM:ReadObjectives(i, bg)
    local P = self.Plain
    local cols = {}   -- { name, value }
    if C_PvP and C_PvP.GetScoreInfo then
        local ok, s = pcall(C_PvP.GetScoreInfo, i)
        if ok and type(s) == "table" and type(s.stats) == "table" then
            for _, st in ipairs(s.stats) do
                cols[#cols + 1] = { P(st.name), tonumber(P(st.pvpStatValue)) or 0 }
            end
        end
    end
    if #cols == 0 and GetNumBattlefieldStats and GetBattlefieldStatData then
        local ok, n = pcall(GetNumBattlefieldStats)
        for c = 1, (ok and tonumber(P(n)) or 0) do
            local name = GetBattlefieldStatInfo and P((GetBattlefieldStatInfo(c)))
            local okv, v = pcall(GetBattlefieldStatData, i, c)
            cols[#cols + 1] = { name, okv and tonumber(P(v)) or 0 }
        end
    end
    if #cols == 0 then return nil end
    local out, named, total = {}, false, 0
    for _, col in ipairs(cols) do
        total = total + col[2]
        local nm = type(col[1]) == "string" and col[1]:lower() or ""
        for _, w in ipairs(STAT_WORDS) do
            if nm:find(w[2], 1, true) and nm:find(w[3], 1, true) then
                out[w[1]] = (out[w[1]] or 0) + col[2]
                named = true
                break
            end
        end
    end
    if not named and STAT_ORDER[bg] then
        for c, key in ipairs(STAT_ORDER[bg]) do
            if cols[c] then out[key] = cols[c][2] end
        end
    end
    out.obj = total
    return out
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
    if kind == "wins" then return A.wins end
    if kind == "bg" then
        local R = A.bgs[a[7]]
        return R and R[a[8]] or 0
    end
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

-- Count one finished battleground of mine. Data() runs first so the history
-- is counted per battleground before this game is added.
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
    self:CountBGGame(A, m.bg, won, mine, {
        dmg = (mine.dmg or 0) > 0 and mine.dmg >= top.dmg,
        heal = (mine.heal or 0) > 0 and mine.heal >= top.heal,
        kb = (mine.kb or 0) > 0 and mine.kb >= top.kb,
    }, m.myObj)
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
