-- Per-battleground achievements, objective columns, history backfill and the tab.
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local ROOT = arg[1] or "."
local H = require("harness")
local A = H.newClient("Alice", "Realm", 60, "PRIEST")
H.advance(60)
local QM = A.QM

local function board(seed, myStats, myDeaths)
  local rows = {}
  for i = 1, 20 do
    rows[i] = { name = i == 1 and "Alice" or ("P" .. i .. "x" .. seed), classToken = "WARRIOR", faction = i % 2,
      killingBlows = i == 1 and (12 + seed) or 1, honorableKills = i == 1 and 40 or 5, deaths = i == 1 and myDeaths or 2,
      damageDone = 50000 + i, healingDone = i == 1 and 200000 or 100 }
    if i == 1 then rows[i].stats = myStats end
  end
  return rows
end

local function play(inst, id, winner, seed, stats, deaths)
  QM.capturedThisBG = nil
  A.instType, A.instID, A.instName = "pvp", id, inst
  A.score = board(seed, stats, deaths or 0)
  A.winner = winner
  QM:CaptureScoreboard()
  H.advance(5)
end

-- Warsong Gulch, won (Alice is faction 1), 3 caps and 5 returns, no deaths.
play("Warsong Gulch", 489, 1, 1, {
  { name = "Flag Captures", pvpStatValue = 3 }, { name = "Flag Returns", pvpStatValue = 5 } })
local ach = QM.S.ach
local R = ach.bgs.WSG
assert(R and R.g == 1 and R.w == 1, "WSG game counted")
assert(R.cap == 3 and R.ret == 5 and R.obj == 8, "WSG objective columns")
for _, id in ipairs({ "wsg_win", "wsg_cap", "wsg_cap3", "wsg_ret5", "wsg_kb10", "wsg_flawless" }) do
  assert(ach.unlocked[id], "should unlock " .. id)
end
assert(not ach.unlocked.wsg_win25, "25 wins not yet")
assert(QM.S.history[1].obj and QM.S.history[1].obj.cap == 3, "objectives kept in history")

-- Arathi Basin with column names in another language: the game's column order is used.
A.score = nil
local oldScore = A.env.C_PvP.GetScoreInfo
A.env.C_PvP.GetScoreInfo = function(i)
  local s = A.score and A.score[i]
  if s then s.stats = nil end
  return s
end
A.env.GetNumBattlefieldStats = function() return 2 end
A.env.GetBattlefieldStatInfo = function(c) return ({ "Stützpunkte angegriffen", "Stützpunkte verteidigt" })[c] end
A.env.GetBattlefieldStatData = function(row, c) if row == 1 then return ({ 4, 3 })[c] end return 0 end
play("Arathi Basin", 529, 0, 2, nil, 1)
local AB = ach.bgs.AB
assert(AB.g == 1 and AB.w == 0 and AB.bas == 4 and AB.bdef == 3, "AB by column order")
assert(ach.unlocked.ab_bas3 and ach.unlocked.ab_bdef3 and ach.unlocked.ab_topheal, "AB achievements")
assert(not ach.unlocked.ab_win, "lost AB")
A.env.C_PvP.GetScoreInfo = oldScore
A.env.GetNumBattlefieldStats = nil

-- Alterac Valley: graveyards and towers, defended adds up.
play("Alterac Valley", 30, 1, 3, {
  { name = "Graveyards Assaulted", pvpStatValue = 2 }, { name = "Graveyards Defended", pvpStatValue = 1 },
  { name = "Towers Assaulted", pvpStatValue = 2 }, { name = "Towers Defended", pvpStatValue = 2 },
  { name = "Mines Captured", pvpStatValue = 1 } })
local AV = ach.bgs.AV
assert(AV.gas == 2 and AV.tas == 2 and AV.def == 3, "AV columns")
assert(ach.unlocked.av_win and ach.unlocked.av_gas2 and ach.unlocked.av_tas2 and ach.unlocked.av_def3, "AV achievements")
assert(not ach.unlocked.av_hk100, "40 HKs is not 100")

-- Progress text for the tiles.
local function byId(id) return QM:AchievementById(id) end
-- Load the tab first so its helpers exist.
local chunk = assert(loadfile(ROOT .. "/AchievementsUI.lua"))
setfenv(chunk, A.env)
chunk("QueMe", A.ns)
assert(QM:AchievementProgressText(byId("wsg_win25")) == "1 / 25", QM:AchievementProgressText(byId("wsg_win25")))
assert(QM:AchievementProgressText(byId("wsg_win")) == nil, "feats have no count")

-- History backfill gives the same per-battleground record.
local before = {}
for k, v in pairs(ach.bgs) do before[k] = { g = v.g, w = v.w, kb = v.kb, cap = v.cap } end
ach.bgs, ach.bgsFilled = nil, nil
QM.AchievementData()
for k, v in pairs(before) do
  local b = ach.bgs[k]
  assert(b and b.g == v.g and b.w == v.w and b.kb == v.kb and b.cap == v.cap, "backfill " .. k)
end

-- Every achievement fits in the profile bitmask.
for _, a in ipairs(QM.ACHIEVEMENTS) do ach.unlocked[a[1]] = 1 end
local back = QM:AchievementsFromMask(QM:AchievementMask())
assert(#back == #QM.ACHIEVEMENTS, "mask holds all " .. #QM.ACHIEVEMENTS)
assert(QM.n36(QM.b36(QM:AchievementMask())) == QM:AchievementMask(), "mask survives base 36")
ach.unlocked = {}
QM:UpdateAchievements(false)

-- The tab builds and fills for every filter.
QM.CONTENT_W = 642
local panel = A.env.CreateFrame()
QM:BuildAchievementsPanel(panel)
QM:RefreshAchievementsPanel()
for _, key in ipairs({ "GEN", "WSG", "AB", "DI", "AV" }) do
  assert(QM:BGRecordText(key), "record text " .. key)
end
local counts = {}
for _, a in ipairs(QM.ACHIEVEMENTS) do
  local c = QM:AchievementCategory(a)
  counts[c] = (counts[c] or 0) + 1
end
for _, bg in ipairs(A.ns.BGS) do assert(counts[bg.key] == 7, bg.key .. " has 7") end
print("achievements:", #QM.ACHIEVEMENTS, "general", counts.GEN)
print("ACHIEVEMENT TESTS PASSED")
