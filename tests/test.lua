package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local H = require("harness")
local A = H.newClient("Alice", "Realm", 60, "PRIEST")
local B = H.newClient("Bob", "Realm", 60, "WARRIOR")
local C = H.newClient("Carl", "Realm", 60, "MAGE")
C.online = false
H.advance(60)

local function scoreboard(n)
  local rows = {}
  local classes = { "WARRIOR", "PRIEST", "MAGE", "ROGUE", "DRUID" }
  for i = 1, n do
    local nm = ({ "Alice", "Bob" })[i] or ("Player" .. i .. (i % 3 == 0 and "-Otherrealm" or ""))
    rows[i] = { name = nm, classToken = classes[i % 5 + 1], faction = i % 2, killingBlows = i, honorableKills = i * 3,
      deaths = i % 4, damageDone = 1000 * i + 123456, healingDone = (i == 1) and 900000 or 500 * i }
  end
  return rows
end

for _, c in ipairs({ A, B }) do
  c.instType, c.instID, c.instName = "pvp", 30, "Alterac Valley"
  c.score = scoreboard(80)
  c.winner = 1
end
A.QM:CaptureScoreboard()
B.QM:CaptureScoreboard()
H.advance(120)
local fpA = A.QM.lastMatch
assert(fpA == B.QM.lastMatch, "fingerprints differ")
local mA = A.QM.S.matches[fpA]
print("A witnesses", A.QM:WitnessCount(mA), "ok", mA.ok)
assert(mA.ok, "A not verified")
assert(B.QM.S.matches[fpA].ok, "B not verified")
local rows = A.QM:BoardRows({ stat = "heal", bracket = 60 })
print("top healer", rows[1].name, rows[1].heal, "#rows", #rows)
assert(rows[1].name == "Alice-Realm")
local roleRows = A.QM:BoardRows({ stat = "dmg", role = "HEAL" })
assert(#roleRows == 1)

-- Carl logs in later and catches up.
C.online = true
C.QM:RequestSync()
H.advance(200)
local mC = C.QM.S.matches[fpA]
assert(mC and mC.complete, "C did not get match rows")
print("C witnesses", C.QM:WitnessCount(mC), "ok", mC.ok)
assert(mC.ok, "C match not verified")
assert(#C.QM:BoardRows({ stat = "kb", bracket = "ALL" }) == 80)
local other = C.QM:BoardRows({ stat = "kb" })[1]
print("C top KB", other.name, other.kb)

-- A single reporter cannot verify alone.
for _, c in ipairs({ A }) do c.capturedThisBG = nil end
A.QM.capturedThisBG = nil
A.score = scoreboard(20); A.score[5].killingBlows = 99; A.instID = 489
A.QM:CaptureScoreboard()
H.advance(60)
local solo = B.QM.S.matches[A.QM.lastMatch]
assert(solo and solo.complete and not solo.ok, "solo match should be unverified")
print("solo match witnesses at B", B.QM:WitnessCount(solo))

-- Tampered rows are thrown away.
local fp2 = "deadbeef"
B.QM:HandleStats("M~deadbeef~WSG~1~" .. A.QM.b36(H.now()) .. "~60~1", "Mallory-Realm")
B.QM:HandleStats("R~deadbeef~1~Mallory,1,1,zz,0,0,zzzz,0", "Mallory-Realm")
assert(not B.QM.S.matches[fp2].complete, "tampered match accepted")

-- Hide, then unhide: off the board, then back at zero.
A.QM:SetProfileHidden(true)
H.advance(30)
assert(B.QM.S.profiles["Alice-Realm"].hidden, "B didn't learn hide")
for _, r in ipairs(B.QM:BoardRows({ stat = "heal", bracket = "ALL" })) do assert(r.name ~= "Alice-Realm") end
H.advance(5)
A.QM:SetProfileHidden(false)
H.advance(30)
local found = false
for _, r in ipairs(B.QM:BoardRows({ stat = "heal", bracket = "ALL" })) do if r.name == "Alice-Realm" then found = true end end
assert(not found, "Alice should be reset to zero after unhide")
assert(not B.QM.S.profiles["Alice-Realm"].hidden)
-- Carl syncs and learns the reset too (via profile broadcast he heard)
assert(C.QM.S.profiles["Alice-Realm"].resetAt, "C didn't learn reset")

-- Ratings: Bob picked by Alice can rate her.
B.QM.S.pickedBy["Alice-Realm"] = H.now()
B.QM:Rate("Alice-Realm", 1)
H.advance(10)
local up, down = C.QM:ThumbCounts("Alice-Realm")
assert(up == 1 and down == 0)

-- Week rollover gives awards.
H.setClock(H.now() + 8 * 86400)
A.QM:CheckWeekRollover()
local aw = A.QM.S.awards
local n = 0; for name, l in pairs(aw) do n = n + #l; print("award", name, l[1].a) end
assert(n > 0, "no awards")
assert(not A.QM.S.awards["Alice-Realm"], "hidden/reset player should not get awards from before reset")
-- Gear: item keys, encoding, sharing on request and in several parts.
local QMa = A.QM
assert(QMa:ItemKeyFromLink("|cff1eff00|Hitem:15210:0:0:0:0:0:1024:0:60:0:0:0:0|h[Raider's Shortsword of the Tiger]|h|r") == "15210:0:1024")
assert(QMa:ItemKeyFromLink("|cffa335ee|Hitem:19019:1900:::::-12:0:60|h[Thunderfury]|h|r") == "19019:1900:-12")
assert(QMa:ItemKeyFromLink(nil) == nil)
for _, key in ipairs({ "19019:1900:-12", "16922:0:0", "15210:0:1024", "1:5:0" }) do
  local slot, back = QMa:DecodeGearItem(QMa:EncodeGearItem(16, key))
  assert(slot == 16 and back == key, "round trip " .. key .. " -> " .. tostring(back))
end
local big = {}
for _, slot in ipairs(QMa.GEAR_SLOTS) do big[slot] = (900000 + slot) .. ":" .. (3000 + slot) .. ":-" .. (2000 + slot) end
local chunks = QMa:GearChunks(big, 60)
assert(#chunks > 1, "expected several parts")
for _, ch in ipairs(chunks) do assert(#ch <= 60, "chunk too long") end

A.gear = { [1] = "|Hitem:16921:0:0:0:0:0:0:0|h", [5] = "|Hitem:16923:1891:0:0:0:0:0:0|h", [16] = "|Hitem:18608:0:0:0:0:0:0:0|h",
  [11] = "|Hitem:15210:0:0:0:0:0:1024:0|h" }
assert(A.QM:CaptureMyGear(), "capture should report a change")
assert(not A.QM:CaptureMyGear(), "same gear should not report a change")
B.QM:RequestProfile("Alice-Realm")
H.advance(20)
local bg = B.QM:GetGear("Alice-Realm")
assert(bg and bg.src == "addon", "B did not get Alice's gear")
assert(bg.items[5] == "16923:1891:0" and bg.items[16] == "18608:0:0" and bg.items[11] == "15210:0:1024" and bg.items[1] == "16921:0:0")
assert(not bg.parts, "gear set should be complete")
assert(bg.race == 3 and bg.sex == 2, "race and sex should travel with gear")
-- A full set goes out in more than one message and still arrives whole.
A.gear = {}
for _, slot in ipairs(A.QM.GEAR_SLOTS) do A.gear[slot] = "|Hitem:" .. (990000 + slot) .. ":" .. (2500 + slot) .. ":0:0:0:0:-" .. (1900 + slot) .. ":0|h" end
H.setClock(H.now() + 5)
A.QM:CaptureMyGear()
A.QM:BroadcastGear()
H.advance(20)
bg = C.QM:GetGear("Alice-Realm")
local cnt = 0; for _ in pairs(bg.items) do cnt = cnt + 1 end
assert(cnt == #A.QM.GEAR_SLOTS, "C got " .. cnt .. " items")
assert(bg.items[18] == (990018) .. ":2518:-1918")
-- Hiding the profile hides the gear too.
A.QM:SetProfileHidden(true)
H.advance(30)
assert(not B.QM:GetGear("Alice-Realm"), "hidden profile should drop gear")
B.QM:RequestProfile("Alice-Realm")
H.advance(20)
assert(not B.QM:GetGear("Alice-Realm"), "hidden profile should not send gear")
A.QM:SetProfileHidden(false)
H.advance(30)
assert(B.QM:GetGear("Alice-Realm"), "unhiding should share gear again")
print("gear ok")

-- WoW Forever: "First Surname" names, no realms.
local D = H.newClient("Dana", "Realm", 60, "MAGE", "Stone")
D.online = false
local QD = D.QM
assert(QD:Surnames(), "should detect Forever surnames")
assert(QD:MyName() == "Dana Stone", QD:MyName())
assert(QD:FullName("Bob Smith") == "Bob Smith")
assert(QD:FullName("Bob Smith-Stone") == "Bob Smith", "old surname-as-realm suffix should go")
assert(QD:FullName("Bob Smith-Realm") == "Bob Smith")
assert(QD:FullName("  Bob Smith ") == "Bob Smith")
assert(QD:IsMe("Dana Stone") and QD:IsMe("Dana-Stone") and QD:IsMe("dana stone") and not QD:IsMe("Dana Smith"))
assert(QD:Short("Bob Smith") == "Bob Smith" and QD:Target("Bob Smith") == "Bob Smith")
assert(QD:NormName("Bob Smith") == "Bob Smith", "scoreboard names keep their space")
assert(QD:TypedName("bob smith") == "Bob Smith")
assert(QD:IsPlayerSender("Blamethe Pet", "Player-1-0000"), "Forever names have spaces")
assert(not A.QM:Surnames(), "normal realms are not surname mode")
print("names ok")
assert(A.QM:Short("Bob-Realm") == "Bob", "own realm should be dropped")
assert(A.QM:Short("Bob") == "Bob")
assert(not A.QM:IsPlayerSender("Wolf", "Pet-0-1-2-3"), "pets are not players")
assert(A.QM:IsPlayerSender("Bob", "Player-1-0000ABCD") and A.QM:IsPlayerSender("Bob-Realm", nil))

-- LFG post text: short enough for chat, and other Que Me users read it as a queuer.
A.QM.db.hostBGs = 0xFF; A.QM.db.hostMax = 40; A.QM.db.hostTip = 99999
local post = A.QM:GroupFinderText()
print("LFG post:", post, #post)
assert(#post <= 255, "Group Finder text too long")
assert(B.QM:DetectIntent(post:lower()) == "queuer", "LFG post should read as a queuer offer")

A.QM:PrintStatsStatus()
for _, p in ipairs(A.prints) do print("A>", p) end
print("ALL TESTS PASSED")
