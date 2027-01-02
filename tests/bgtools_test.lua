-- Battleground tools: score reading, win prediction, base timers, flags, enemy
-- roster and the settings preset.
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local H = require("harness")
local A = H.newClient("Ann", "Realm", 60, "PRIEST", { surname = "Lee", style = "fullname" })
local QM, BT = A.QM, A.QM.BT
H.advance(5)

-- Score text in different languages and layouts.
local p = BT.ParseScore("Bases: 3  Resources: 1200/2000")
assert(p.score == 1200 and p.max == 2000 and p.bases == 3, "english")
p = BT.ParseScore("|cffffffffStützpunkte: 2  Ressourcen: 1.350/2.000|r")
assert(p.score == 1350 and p.max == 2000 and p.bases == 2, "german separators")
p = BT.ParseScore("Базы: 4 Ресурсы: 80 / 2000")
assert(p.score == 80 and p.bases == 4, "russian")
p = BT.ParseScore("2/3")
assert(p.score == 2 and p.max == 3 and p.bases == nil, "wsg")
assert(BT.ParseScore("Reinforcements: 400") == nil, "no pair")

local sides = BT.AssignSides({ { order = 2, tip = "Horde", score = 5 }, { order = 1, tip = "x", score = 7 } })
assert(sides.A.score == 7 and sides.H.score == 5, "order fallback")
A.env.FACTION_HORDE, A.env.FACTION_ALLIANCE = "Horde", "Alliance"
sides = BT.AssignSides({ { order = 1, tip = "Horde resources", score = 5 }, { order = 2, tip = "Alliance", score = 7 } })
assert(sides.A.score == 7 and sides.H.score == 5, "by faction name")

-- Prediction: AB rates, 3 bases vs 2.
BT:Reset("AB")
local r3, r2 = BT:RateFor("AB", 3), BT:RateFor("AB", 2)
local pr = BT.Predict(1000, r3, 1200, r2, 2000)
assert(pr.winner == "A", "3 bases beat 2 from 200 behind")
assert(math.abs(pr.t - 600) < 1, "600s for 1000 at 10/6s: " .. pr.t)
assert(pr.a == 2000 and pr.h == 1866, "final " .. pr.h)
assert(BT:BasesToWin("AB", 1000, 1200, 2000) == 3, "need 3")
assert(BT:BasesToWin("AB", 100, 1900, 2000) == 5 or BT:BasesToWin("AB", 100, 1900, 2000) == nil, "far behind")
assert(BT.Predict(0, 0, 0, 0, 2000) == nil, "nobody scoring")

-- Measured rates on an unknown battleground are learned per base count.
BT:Reset("DI")
local t = 1000
for i = 0, 4 do BT:Observe("A", { score = i * 10, bases = 2, max = 2000 }, t + i * 5, "DI") end
assert(math.abs(BT.sides.A.rate - 2) < 0.01, "measured 2/s")
assert(math.abs(BT:RateFor("DI", 2) - 2) < 0.01, "learned 2/s")
BT:Observe("A", { score = 60, bases = 3, max = 2000 }, t + 26, "DI")
assert(BT.sides.A.rate == nil, "base change drops the measured rate")

-- Base timers.
BT:Reset("AB")
local function change(id, tex, at, side) return BT:NodeChange(id, "Stables", tex, at, side) end
assert(change(1, 10, 0) == "seen")
assert(change(1, 11, 100, "H") == "assaulted")
local tm = BT:ActiveTimers(130)
assert(#tm == 1 and tm[1].side == "H" and math.abs(tm[1].left - 30) < 0.01, "30s left")
assert(change(1, 10, 140, "A") == "defended", "back to old picture")
assert(#BT:ActiveTimers(141) == 0)
assert(change(1, 11, 200, "H") == "assaulted")
local what, by = change(1, 12, 260)
assert(what == "captured" and by == "H", "captured on time")
-- Assault and counter-assault.
assert(change(1, 13, 300, "A") == "assaulted")
assert(change(1, 14, 320, "H") == "assaulted", "horde takes it back to contested")
assert(BT:ActiveTimers(321)[1].side == "H" and math.abs(BT:ActiveTimers(321)[1].left - 59) < 0.01, "restarted")
-- A picture known as "held" never starts a timer.
assert(change(2, 50, 400) == "seen")
assert(change(2, 12, 410) == "taken", "learned held picture")
-- Missed flips expire.
assert(change(3, 1, 0) == "seen" and change(3, 2, 500, "A") == "assaulted")
local found
for _, x in ipairs(BT:ActiveTimers(555)) do if x.id == 3 then found = x end end
assert(found and math.abs(found.left - 5) < 0.01, "5s left")
BT:ActiveTimers(575)   -- 75s on a 60s timer: dropped
for _, x in ipairs(BT:ActiveTimers(576)) do assert(x.id ~= 3, "stale timer dropped") end

-- Darkspear Islands learns its capture time from a capture by the same side.
BT:Reset("DI")
change(5, 1, 0); change(5, 2, 10, "A")
assert(change(5, 3, 55, "A") == "captured")
assert(BT:CaptureTime("DI") == 45, "learned 45s")
assert(BT:CaptureTime("AB") == 60, "AB stays fixed")

-- Which side caused a change: a message naming the base.
BT:Reset("AB")
BT:OnSystemMessage("The Horde has assaulted the Stables!", "H", 10)
assert(BT:SideFor("Stables", 10.5) == "H")
assert(BT:SideFor("Farm", 10.5) == "H", "any side message a moment ago")
assert(BT:SideFor("Farm", 12) == nil, "too old for an unnamed base")

-- Enemy roster from the scoreboard (Forever names).
local rows = {
    { n = "Ann Lee", c = "PRIEST", f = 1, dmg = 1000, heal = 90000 },
    { n = "Bo Rook", c = "WARRIOR", f = 1, dmg = 50000, heal = 0 },
    { n = "Kael Morrow", c = "MAGE", f = 0, dmg = 80000, heal = 0 },
    { n = "Lira Moss", c = "DRUID", f = 0, dmg = 2000, heal = 60000 },
    { n = "Annika Vale", c = "ROGUE", f = 0, dmg = 30000, heal = 0 },
}
local changed, list = QM:ReadBGRoster(rows, "A")
assert(changed and #list == 3, "three enemies")
assert(list[1].class == "DRUID" and list[1].healer, "sorted by class, healer marked")
assert(QM.BGRosterByKey.ann.name == "Ann Lee")
-- Names in messages: whole names only, longest wins.
assert(QM:BGPlayerIn("The Horde flag was picked up by Annika Vale!").key == "annika")
assert(QM:BGPlayerIn("The Alliance flag was picked up by Ann!").key == "ann")
assert(QM:BGPlayerIn("Kael has the flag") .key == "kael")
assert(QM:BGPlayerIn("Nobody here") == nil)

-- Warsong Gulch flags.
BT:Reset("WSG")
local kael, bo, ann = QM.BGRosterByKey.kael, QM.BGRosterByKey.bo, QM.BGRosterByKey.ann
BT:FlagEvent(kael, 0)                        -- Kael (Horde) picks up the Alliance flag
assert(BT.carriers.kael and BT.flags.A.state == "carried")
BT:FlagEvent(kael, 20)                       -- drops it
assert(not BT.carriers.kael and BT.flags.A.state == "dropped")
BT:FlagEvent(bo, 22)                         -- Bo returns the Alliance flag
assert(not BT.carriers.bo and BT.flags.A.state == "base", "return isn't a pickup")
BT:FlagEvent(ann, 30)                        -- Ann picks up the Horde flag
assert(BT.carriers.ann and BT.carriers.ann.side == "A")
BT:FlagEvent(kael, 31)                       -- Kael picks up the Alliance flag again
assert(BT.carriers.kael and BT.carriers.ann, "both carried")
BT:ResetFlags()                              -- a capture
assert(next(BT.carriers) == nil)

-- Seeing enemies and who targets them (I'm raid1: my target counts once).
local env = A.env
local units = {
    target = { name = "Kael", hp = 50, max = 100, enemy = true },
    raid2target = { name = "Kael", hp = 50, max = 100, enemy = true },
    raid3target = { name = "Lira", hp = 20, max = 100, enemy = true, onMe = true },
    nameplate1 = { name = "Annika", hp = 0, max = 100, enemy = true, dead = true },
}
env.IsInRaid = function() return true end
env.GetNumGroupMembers = function() return 3 end
env.UnitExists = function(u) return units[u] ~= nil end
env.UnitIsPlayer = function(u) return units[u] ~= nil end
env.UnitIsEnemy = function(_, u) return units[u] and units[u].enemy end
env.UnitName = function(u) if u == "player" then return "Ann" end return units[u] and units[u].name end
env.UnitHealth = function(u) return units[u].hp end
env.UnitHealthMax = function(u) return units[u].max end
env.UnitIsDeadOrGhost = function(u) return units[u] and units[u].dead end
env.UnitIsUnit = function(a, b) return (a == "raid3targettarget" or a == "raid1") and b == "player" end
local counts = QM:ScanEnemies(100)
assert(counts.kael == 2, "two targeting Kael: " .. tostring(counts.kael))
assert(counts.lira == 1 and counts.annika == nil)
env.UnitIsUnit = function() return false end
env.UnitExists = function() return false end

-- Frames build and paint without errors.
BT.bg = "AB"
QM:LayoutEnemies(list)
QM:PaintEnemies(100, counts)
QM:ToggleBGPreview(true)
QM:RefreshBGBar(100)
QM:ToggleBGPreview(false)
BT.nodes[9] = { name = "Farm", tex = 1, start = 90, dur = 60, side = "A" }
QM:RefreshBGBar(100)
assert(QM.bgBar, "bar built")

-- Battleground settings: apply, remember, restore; nothing in combat.
local cvars = { nameplateMaxDistance = "20", nameplateShowEnemies = "0", ShowClassColorInNameplate = "1", cameraDistanceMaxZoomFactor = "1.9" }
env.C_CVar = {
    GetCVar = function(n) return cvars[n] end,
    SetCVar = function(n, v) cvars[n] = tostring(v); return true end,
}
assert(#QM:AvailableBGCVars() == 4, "only cvars the client has")
local combat = true
env.InCombatLockdown = function() return combat end
assert(QM:ApplyBGSetup(true) == 0 and cvars.nameplateMaxDistance == "20", "waits for combat to end")
combat = false
cvars.cameraDistanceMaxZoomFactor = "3"
QM:BGSetupDB().picks.cameraDistanceMaxZoomFactor = true
assert(QM:ApplyBGSetup(true) == 2, "two changed, zoom never lowered")
assert(cvars.cameraDistanceMaxZoomFactor == "3")
assert(cvars.nameplateMaxDistance == "41" and cvars.nameplateShowEnemies == "1")
assert(QM:BGSetupApplied())
QM:ApplyBGSetup(true)                        -- again: keeps the first saved values
QM:RestoreBGSetup(true)
assert(cvars.nameplateMaxDistance == "20" and cvars.nameplateShowEnemies == "0" and cvars.ShowClassColorInNameplate == "1")
assert(cvars.cameraDistanceMaxZoomFactor == "3")
assert(not QM:BGSetupApplied())

-- The scoreboard event can fire again from inside its own handler (changing the
-- faction filter does that): no loop, and the filter is only reset once.
do
  local function fire(e) for _, f in ipairs(A.frames) do if f.events[e] and f.scripts.OnEvent then f.scripts.OnEvent(f, e) end end end
  local depth, maxDepth, resets = 0, 0, 0
  env.SetBattlefieldScoreFaction = function()
    resets = resets + 1
    depth = depth + 1; maxDepth = math.max(maxDepth, depth)
    if depth < 50 then fire("UPDATE_BATTLEFIELD_SCORE") end
    depth = depth - 1
  end
  env.GetInstanceInfo = function() return "Arathi Basin", "pvp", 0, "", 0, 0, false, 529 end
  BT.bg = "AB"
  A.score = { { name = "Ann Lee", classToken = "PRIEST", faction = 1 }, { name = "Bo Rook", classToken = "WARRIOR", faction = 1 } }
  fire("UPDATE_BATTLEFIELD_SCORE")
  fire("UPDATE_BATTLEFIELD_SCORE")
  assert(resets == 1 and maxDepth == 1, "filter reset once, no loop: " .. resets .. " " .. maxDepth)
  A.score[3] = { name = "Kael Morrow", classToken = "MAGE", faction = 0 }
  fire("UPDATE_BATTLEFIELD_SCORE")
  assert(resets == 1 and QM.BGRosterByKey.kael, "enemy read without touching the filter")
end

-- Hidden ("secret") numbers during a match: no maths or comparisons on them.
do
  local secrets = setmetatable({}, { __mode = "k" })
  local function boom() error("attempt to compare a secret number value") end
  local function secret() local v = setmetatable({}, { __lt = boom, __le = boom, __add = boom, __sub = boom, __mul = boom, __div = boom, __eq = boom }); secrets[v] = true; return v end
  env.issecretvalue = function(v) return secrets[v] == true end
  -- Healer seen while numbers were readable stays marked when they're hidden.
  QM:ReadBGRoster({ { n = "Lira Moss", c = "DRUID", f = 0, dmg = 100, heal = 90000 } }, "A")
  assert(QM.BGRosterByKey.lira.healer)
  local ok, err = pcall(QM.ReadBGRoster, QM, {
    { n = "Lira Moss", c = "DRUID", f = 0, dmg = secret(), heal = secret() },
    { n = "Kael Morrow", c = "MAGE", f = 0, dmg = secret(), heal = secret() },
  }, "A")
  assert(ok, "roster with hidden numbers: " .. tostring(err))
  assert(QM.BGRosterByKey.lira.healer and not QM.BGRosterByKey.kael.healer)
  -- Enemy health hidden: kept for the bar, no text, no error.
  local units2 = { target = { name = "Kael" } }
  env.IsInRaid = function() return false end; env.GetNumGroupMembers = function() return 0 end
  env.UnitExists = function(u) return units2[u] ~= nil end
  env.UnitIsPlayer = env.UnitExists
  env.UnitIsEnemy = function(_, u) return units2[u] ~= nil end
  env.UnitName = function(u) if u == "player" then return "Ann" end return units2[u] and units2[u].name end
  env.UnitHealth = function() return secret() end
  env.UnitHealthMax = function() return secret() end
  env.UnitIsDeadOrGhost = function() return false end
  local ok2, counts2 = pcall(QM.ScanEnemies, QM, 200)
  assert(ok2 and counts2.kael == 1, "scan with hidden health: " .. tostring(counts2))
  BT.bg = "AB"
  QM:LayoutEnemies(select(2, QM:ReadBGRoster({ { n = "Kael Morrow", c = "MAGE", f = 0 } }, "A")))
  assert(pcall(QM.PaintEnemies, QM, 200, counts2), "paint with hidden health")
  -- A hidden name is skipped, not an error.
  env.UnitName = function(u) if u == "player" then return "Ann" end return secret() end
  assert(pcall(QM.ScanEnemies, QM, 201))
  assert(BT.ParseScore(secret()) == nil, "hidden score text")
  -- A hidden unit (as a tooltip can report) has no name, and no error.
  assert(QM:UnitFullName(secret()) == nil, "hidden unit")
  env.UnitExists = function() return false end
  env.issecretvalue = nil
end

-- Honor: found in the currency list by the game's word for it; session gain
-- counts only increases.
do
  env.HONOR = "Honor"
  local honor = 12000
  env.C_CurrencyInfo = {
    GetCurrencyListSize = function() return 3 end,
    GetCurrencyListInfo = function(i)
      if i == 1 then return { name = "PvP", isHeader = true } end
      if i == 2 then return { name = "Other", quantity = 5 } end
      return { name = "Honor", quantity = honor, maxQuantity = 25000, iconFileID = 123 }
    end,
  }
  env.GetPVPSessionStats = function() return 7, 0 end
  env.GetPVPLifetimeStats = function() return 1234, 0, 5 end
  QM:UpdateHonor(1000)
  honor = 12500; QM:UpdateHonor(1600)
  honor = 12100; QM:UpdateHonor(1700)          -- spent 400
  honor = 12300; QM:UpdateHonor(1800)
  local Hn = QM:HonorInfo(1000 + 3600)
  assert(Hn.honor == 12300 and Hn.max == 25000 and Hn.icon == 123)
  assert(Hn.gained == 700 and Hn.perHour == 700, "gained " .. Hn.gained .. " per hour " .. tostring(Hn.perHour))
  assert(Hn.hkToday == 7 and Hn.hkLife == 1234)
  assert(QM:Commas(1234567) == "1,234,567" and QM:Commas(25000) == "25,000" and QM:Commas(999) == "999")
  -- Marks, bags and bank.
  local have = { [20558] = 12, [20559] = 30, [274895] = 3 }
  env.C_Item = { GetItemCount = function(id, bank) assert(bank); return have[id] or 0 end, GetItemIconByID = function() return 77 end }
  local mk = QM:MarkCounts()
  assert(#mk == 4 and mk[1].count == 12 and mk[3].key == "DI" and mk[3].count == 3 and mk[4].count == 0 and mk[1].icon == 77)
end

-- Honor per battleground goes on its History entry, end-of-match bonus included.
do
  local honor = 20000
  env.C_CurrencyInfo.GetCurrencyListInfo = function(i)
    if i == 3 then return { name = "Honor", quantity = honor, maxQuantity = 25000 } end
    return { name = "x", isHeader = true }
  end
  local inst = "none"
  env.GetInstanceInfo = function() return "Arathi Basin", inst, 0, "", 0, 0, false, 529 end
  QM:UpdateHonor(5000)
  inst = "pvp"; QM:UpdateHonor(5000); QM:HonorEnteredWorld(5000)
  honor = 20150; QM:UpdateHonor(5100)                 -- kills
  local e = { fp = "x", honor = 120 }                 -- History entry at match end (scoreboard says 120)
  QM:LinkHonorToHistory(e)
  assert(e.honor == 150, "tracked beats scoreboard: " .. e.honor)
  honor = 20550; QM:UpdateHonor(5200)                 -- end-of-match bonus
  inst = "none"; QM:UpdateHonor(5210); QM:HonorEnteredWorld(5210)
  honor = 20600; QM:UpdateHonor(5250)                 -- late bonus, within the grace time
  assert(e.honor == 600, "bonus counted: " .. e.honor)
  honor = 20700; QM:UpdateHonor(5400)                 -- questing honor long after: not this BG
  assert(e.honor == 600, "after the grace time: " .. e.honor)
  local sum = QM:HistorySummary({ { won = true, dmg = 0, heal = 0, kb = 0, hk = 0, d = 0, honor = 600 },
    { won = false, dmg = 0, heal = 0, kb = 0, hk = 0, d = 0 }, { won = true, dmg = 0, heal = 0, kb = 0, hk = 0, d = 0, honor = 200 } })
  assert(sum.honor == 800 and sum.honorGames == 2)
end

-- Reputation per battleground goes on its History entry too.
do
  local st = { [730] = 3000, [729] = -100, [72] = 9000 }   -- faction standings
  env.C_Reputation = { GetFactionDataByID = function(id) return st[id] and { factionID = id, name = "F" .. id, currentStanding = st[id] } end }
  local inst = "none"
  env.GetInstanceInfo = function() return "Alterac Valley", inst, 0, "", 0, 0, false, 30 end
  QM:HonorEnteredWorld(8000)
  QM:UpdateHonor(8000)
  st[72] = 9500; QM:UpdateRep(72, 8001)                -- questing before the battleground
  inst = "pvp"; QM:HonorEnteredWorld(9000)
  st[730], st[729] = 3005, -105; QM:UpdateRep(730, 9010)   -- a kill: one up, one down
  QM:UpdateRep(nil, 9010)                              -- both events fire for one gain
  local e = { fp = "r" }
  QM:LinkHonorToHistory(e)
  assert(e.rep == 5, "gained so far: " .. tostring(e.rep))
  st[730] = 3205; QM:UpdateRep(nil, 9100)              -- end-of-match reputation
  st[2700] = 50; QM:UpdateRep(2700, 9101)              -- a faction met for the first time
  inst = "none"; QM:HonorEnteredWorld(9110)
  st[730] = 3305; QM:UpdateRep(730, 9140)              -- turning in marks afterwards
  assert(e.rep == 255 and e.repBy.F730 == 205 and e.repBy.F2700 == 50 and not e.repBy.F729, "rep " .. e.rep)
  -- The game tells nothing: no number rather than 0.
  env.C_Reputation = { GetFactionDataByID = function() end }
  QM:HonorEnteredWorld(9500); inst = "pvp"; QM:HonorEnteredWorld(9600)
  QM:UpdateRep(730, 9610)
  local e2 = { fp = "r2" }; QM:LinkHonorToHistory(e2)
  assert(e2.rep == nil)
  inst = "none"; QM:HonorEnteredWorld(9700)
  local base = { won = true, dmg = 0, heal = 0, kb = 0, hk = 0, d = 0 }
  local withRep = { won = true, dmg = 0, heal = 0, kb = 0, hk = 0, d = 0, rep = 255 }
  local sum = QM:HistorySummary({ base, withRep })
  assert(sum.rep == 255 and sum.repGames == 1)
end

-- "Queued" goes to the group once per queue, and alerts once.
do
  local sent, notes = {}, 0
  local origSend, origNotify = QM.SendAddon, QM.Notify
  QM.SendAddon = function(_, msg) sent[#sent + 1] = msg end
  QM.Notify = function() notes = notes + 1 end
  QM.hosting = true
  env.IsInGroup = function() return true end
  env.IsInRaid = function() return false end
  env.GetMaxBattlefieldID = function() return 2 end
  local st = { "queued", "queued" }
  env.GetBattlefieldStatus = function(i) return st[i], i == 1 and "Warsong Gulch" or "Arathi Basin" end
  local function fire() for _, f in ipairs(A.frames) do if f.events.UPDATE_BATTLEFIELD_STATUS and f.scripts.OnEvent then f.scripts.OnEvent(f, "UPDATE_BATTLEFIELD_STATUS") end end end
  for _ = 1, 5 do fire() end
  assert(#sent == 2, "once per queue, sent " .. #sent)
  st[1] = "none"; fire(); st[1] = "queued"; fire()
  assert(#sent == 3, "queued again after leaving the queue")
  QM.queuedSlots = nil
  QM.SendAddon = origSend
  for _ = 1, 4 do QM:HandleMessage(QM:Encode("QUEUED", "Warsong Gulch"), "Bob-Realm", "PARTY") end
  QM:HandleMessage(QM:Encode("QUEUED", "Arathi Basin"), "Bob-Realm", "PARTY")
  assert(notes == 2, "one alert per battleground, got " .. notes)
  QM.Notify, QM.hosting = origNotify, nil
  env.GetBattlefieldStatus = function() return "none" end
end

-- Tab targets enemy players only, in battlegrounds only, never in combat.
do
  local over = {}
  env.ClearOverrideBindings = function() for k in pairs(over) do over[k] = nil end end
  env.SetOverrideBinding = function(_, _, key, action) over[key] = action end
  env.GetBindingKey = function(a)
    if a == "TARGETNEARESTENEMY" then return "TAB", "F1" end
    if a == "TARGETPREVIOUSENEMY" then return "SHIFT-TAB" end
  end
  local inst = "pvp"
  env.GetInstanceInfo = function() return "Warsong Gulch", inst, 0, "", 0, 0, false, 489 end
  local fight = false
  env.InCombatLockdown = function() return fight end
  QM.db.tabPlayersOnly = true
  assert(QM:UpdateTabTargeting() == 3)
  assert(over.TAB == "TARGETNEARESTENEMYPLAYER" and over.F1 == "TARGETNEARESTENEMYPLAYER" and over["SHIFT-TAB"] == "TARGETPREVIOUSENEMYPLAYER")
  inst = "none"
  QM:UpdateTabTargeting()
  assert(next(over) == nil, "cleared outside a battleground")
  inst, fight = "pvp", true
  QM:UpdateTabTargeting()
  assert(next(over) == nil and QM.tabPending, "waits for combat to end")
  fight = false
  for _, f in ipairs(A.frames) do if f.events.PLAYER_REGEN_ENABLED and f.scripts.OnEvent then f.scripts.OnEvent(f, "PLAYER_REGEN_ENABLED") end end
  assert(over.TAB == "TARGETNEARESTENEMYPLAYER", "applied after combat")
  QM.db.tabPlayersOnly = false
  QM:UpdateTabTargeting()
  assert(next(over) == nil, "off")
end

-- Timer callouts: "Que Me: Stables will be captured by Horde in 0:42", to raid or battleground chat.
assert(BT.TimerText("Stables", "H", 42) == "Stables will be captured by Horde in 0:42")
assert(BT.TimerText("Farm", nil, 5) == "Farm will be captured in 0:05")
local said
env.LE_PARTY_CATEGORY_INSTANCE = 2
env.IsInGroup = function(cat) return cat == 2 end
env.C_ChatInfo.SendChatMessage = function(msg, chat) said = { msg, chat } end
BT.Announce(BT.TimerText("Stables", "H", 42))
assert(said[1] == "Que Me: Stables will be captured by Horde in 0:42" and said[2] == "INSTANCE_CHAT")



-- Raid first: the group you queued with, in a raid of your own or the battleground's.
env.LE_PARTY_CATEGORY_HOME = 1
env.IsInRaid = function(cat) return cat == 1 end
env.IsInGroup = function(cat) return cat == 1 or cat == 2 end
said = nil
assert(BT.Announce("Farm will be captured in 0:10") == "RAID" and said[2] == "RAID")
env.IsInRaid = function(cat) return cat == 2 end            -- only the battleground raid
env.IsInGroup = function(cat) return cat == 2 end
assert(BT.Announce("Farm will be captured in 0:10") == "RAID")
env.IsInRaid = function() return false end
assert(BT.Announce("Farm will be captured in 0:10") == "INSTANCE_CHAT")

-- The game refuses the send: no window, no chat box, one line in your own chat.
local copied, printed = nil, 0
env.ChatFrame_OpenChat = function() error("never open the game's chat box") end
QM.OfferCopy = function(_, text) copied = text end
local realPrint = QM.Print
QM.Print = function(self, msg) printed = printed + 1 end
env.C_ChatInfo.SendChatMessage = function() error("blocked") end
env.SendChatMessage = env.C_ChatInfo.SendChatMessage
BT.refusedNoted = nil
assert(BT.Announce("Farm will be captured in 0:10") == "refused")
assert(BT.Announce("Farm will be captured in 0:09") == "refused")
assert(copied == nil and printed == 1, "said once, no copy window")
-- Chat lockdown reported: the click still tries to post.
said = nil
env.C_ChatInfo.SendChatMessage = function(msg, chat) said = { msg, chat } end
env.C_ChatInfo.InChatMessagingLockdown = function() return true end
assert(BT.Announce("Mine will be captured in 0:20") == "INSTANCE_CHAT" and said[2] == "INSTANCE_CHAT")
QM.Print = realPrint
-- Not in a group: only you see it.
env.IsInGroup = function() return false end
assert(BT.Announce("x") == "local")

-- Base pictures: an icon number, or an atlas name when there is no number.
assert(BT.Picture({ textureIndex = 12 }) == 12)
assert(BT.Picture({ textureIndex = 0, atlasName = "ab-mine-contested-a" }) == "ab-mine-contested-a")
assert(BT.Picture({ atlasName = "node", uiTextureKit = "kit" }) == "kit-node")
assert(BT.Picture({}) == nil)

-- Arathi Basin drawn from atlases: the scan follows the picture and starts a timer.
BT:Reset("AB")
local pics = { [7] = "ab-stables-neutral" }
env.C_Map = env.C_Map or {}
env.C_Map.GetBestMapForUnit = function() return nil end      -- game doesn't say: use AB's map
env.C_AreaPoiInfo = {
    GetAreaPOIForMap = function(map) return map == 1461 and { 7 } or {} end,
    GetAreaPOIInfo = function(map, id) return { name = "Stables", textureIndex = 0, atlasName = pics[id] } end,
    GetAreaPOISecondsLeft = function() return 0 end,
}
BT:ScanNodes(1000)
assert(BT.nodes["n:Stables"] and BT.nodes["n:Stables"].tex == "ab-stables-neutral", "seen via the AB map")
pics[7] = "ab-stables-contested-h"
BT:OnSystemMessage("The Horde has assaulted the Stables!", "H", 1010)
BT:ScanNodes(1010.2)
local at = BT:ActiveTimers(1020)
assert(#at == 1 and at[1].side == "H" and math.abs(at[1].left - 50.2) < 0.01, "AB timer running")

-- Arathi Basin on Forever: each base state is a different marker id (from /qm bgdebug).
BT:Reset("AB")
local marker = { id = 1611, icon = 40 }
env.C_Map.GetBestMapForUnit = function() return 1461 end
env.C_AreaPoiInfo = {
    GetAreaPOIForMap = function() return { marker.id, 1616 } end,
    GetAreaPOIInfo = function(map, id)
        if id == 1616 then return { name = "Blacksmith", textureIndex = 30 } end
        return { name = "Stables", textureIndex = marker.icon }
    end,
    GetAreaPOISecondsLeft = function() return 0 end,
}
BT:ScanNodes(2000)
marker.id, marker.icon = 1612, 39                       -- assaulted: new marker, new icon
BT:OnSystemMessage("The Alliance has assaulted the Stables!", "A", 2010)
BT:ScanNodes(2010.2)
at = BT:ActiveTimers(2020)
assert(#at == 1 and at[1].name == "Stables" and at[1].side == "A", "timer follows the base, not the marker")
local count = 0
for _ in pairs(BT.nodes) do count = count + 1 end
assert(count == 2, "two bases followed, not one per marker: " .. count)

-- Flag carriers: a secure row that targets them, set out of combat.
BT:Reset("WSG")
QM:ReadBGRoster({
    { n = "Ann Lee", c = "PRIEST", f = 1 }, { n = "Kael Morrow", c = "MAGE", f = 0 },
}, "A")
local combat = false
env.InCombatLockdown = function() return combat end
QM.db.bgTimers = true
BT:FlagEvent(QM.BGRosterByKey.kael, 5000)               -- Kael (Horde) has the Alliance flag
QM:RefreshCarriers(5003)
local cf = QM.carrierFrame
local row = cf.rows[2]
assert(row.macro == "/targetexact Kael Morrow", tostring(row.macro))
assert(row.who == "Kael Morrow" and row.say == "Kael Morrow has the flag (0:03)", tostring(row.say))
assert(cf.rows[1].macro == "" and cf.rows[1].who == nil, "no Alliance carrier")
-- In combat the target waits; the name still updates.
combat = true
BT:FlagEvent(QM.BGRosterByKey.kael, 5010)               -- dropped
BT:FlagEvent(QM.BGRosterByKey.ann, 5030)                -- Ann (Alliance) picks up the Horde flag
QM:RefreshCarriers(5031)
assert(cf.rows[1].stale and cf.rows[1].who == "Ann Lee", "Ann shown, target after combat")
assert(cf.rows[1].macro == "", "attribute untouched in combat")
combat = false
for _, f in ipairs(A.frames) do
    if f.events.PLAYER_REGEN_ENABLED and f.scripts.OnEvent then f.scripts.OnEvent(f, "PLAYER_REGEN_ENABLED") end
end
assert(cf.rows[1].macro:find("Ann Lee") and not cf.rows[1].stale, "set after combat")
-- Carriers are no longer rows on the timer bar.
QM:RefreshBGBar(5013)
for _, r in ipairs(QM.bgBar and QM.bgBar.rows or {}) do
    assert(not (r.say and tostring(type(r.say) == "function" and r.say() or r.say):find("has the flag")), "no carrier on the bar")
end

print("BG TOOLS TESTS PASSED")

-- Alterac Valley: the side comes from the marker, and the row draws the marker.
do
  local env = A.env
  local function tex() return { SetTexture = function(s, v) s.file = v end, SetTexCoord = function(s, ...) s.coord = { ... } end,
    SetAtlas = function(s, v) s.atlas = v end } end
  env.C_Minimap = { GetPOITextureCoords = function(i) return i / 100, 0.5, 0.25, 0.75 end }
  env.C_Texture = { GetAtlasInfo = function(a) return a == "av-tower" and {} or nil end }
  local pics = { [1] = 11, [2] = 15 }
  local names = { "Stonehearth Bunker", "Stormpike Graveyard" }
  env.C_AreaPoiInfo = { GetAreaPOIForMap = function() return { 1, 2 } end,
    GetAreaPOIInfo = function(_, id) return { name = names[id], textureIndex = pics[id] } end }
  BT:Reset("AV")
  BT:ScanNodes(5000)
  pics[1], pics[2] = 12, 14
  BT:ScanNodes(5010)
  local tm = BT:ActiveTimers(5010)
  assert(#tm == 2 and tm[1].side == "H" and tm[2].side == "H", "horde attack read from the icons")
  for _, x in ipairs(tm) do
    local r = tex()
    BT.SetRowIcon(r, { text = x.name, pic = x.pic, side = x.side })
    assert(r.file:find("POIIcons") and r.coord[1] == pics[x.name == names[1] and 1 or 2] / 100, "marker drawn")
  end
  local r = tex(); BT.SetRowIcon(r, { text = "x", pic = "av-tower" }); assert(r.atlas == "av-tower", "atlas drawn")
  r = tex(); BT.SetRowIcon(r, { text = "Iceblood Tower", pic = "gone", side = "A" }); assert(r.coord[1] == 0.09, "tower by name")
  r = tex(); BT.SetRowIcon(r, { text = "?", pic = "gone" }); assert(not r.file:find("Question"), "never a question mark")

  -- Enemy frames by team size.
  QM.db.bgEnemies = true
  QM.db.enemies40 = false
  assert(not QM:EnemiesOn(), "off in AV")
  BT:Reset("WSG"); assert(QM:EnemiesOn(), "still on in WSG")
  QM.db.enemies15 = false
  BT:Reset("AB"); assert(not QM:EnemiesOn()); BT:Reset("DI"); assert(not QM:EnemiesOn())
  BT:Reset("BG"); assert(QM:EnemiesOn(), "unknown battleground")
  QM.db.bgEnemies = false
  BT:Reset("WSG"); assert(not QM:EnemiesOn(), "main switch")
  QM.db.bgEnemies, QM.db.enemies15, QM.db.enemies40 = true, true, true
  env.C_AreaPoiInfo = nil
end
print("alterac valley and enemy sizes ok")
