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
-- Sending the whole scoreboard works (it used a helper removed in 0.3.5).
local okSend, errSend = pcall(A.QM.SendMatch, A.QM, fpA, nil, "M")
assert(okSend, "SendMatch: " .. tostring(errSend))

-- Achievements from Alice's own scoreboard: 900k healing, 124k damage, a win.
local ach = A.QM.S.ach
assert(ach.games == 1 and ach.wins == 1 and ach.streak == 1, "games/wins/streak")
for _, id in ipairs({ "heal150", "heal300", "heal500", "dmg100", "topheal" }) do
  assert(ach.unlocked[id], "should unlock " .. id)
end
assert(not ach.unlocked.dmg200 and not ach.unlocked.kb15 and not ach.unlocked.flawless)
A.QM:RecordMyMatch(fpA, mA)
assert(ach.games == 1, "a match only counts once")
local mask = A.QM:AchievementMask()
local back = A.QM:AchievementsFromMask(mask)
local cnt = 0; for _ in pairs(ach.unlocked) do cnt = cnt + 1 end
assert(#back == cnt and cnt >= 5, "mask round trip")
A.QM:BroadcastProfile()
H.advance(10)
assert(B.QM.S.profiles["Alice-Realm"].ach == mask, "achievements travel on the profile card")
print("achievements ok", cnt)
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

-- Ratings go both ways: a queuer can rate players they picked, too.
assert(not A.QM:CanRate("Carl-Realm"))
A.QM.S.picked["Carl-Realm"] = H.now()
assert(A.QM:CanRate("Carl-Realm"), "queuer can rate who they picked")
assert(not A.QM:CanRate("Alice-Realm"), "never yourself")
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

-- WoW Forever: "First Surname" names, no realms. Two ways the client reports them.
for _, style in ipairs({ "unitname", "fullname" }) do
  local D = H.newClient("Dana", "Realm", 60, "MAGE", { surname = "Stone", style = style })
  D.online = false
  local QD = D.QM
  assert(QD:Surnames(), style .. ": should detect Forever surnames")
  assert(QD:MyName() == "Dana Stone", style .. ": " .. tostring(QD:MyName()))
  assert(QD:FullName("Bob Smith") == "Bob Smith")
  assert(QD:FullName("Bob Smith-Stone") == "Bob Smith", "old surname-as-realm suffix should go")
  assert(QD:FullName("Bragger Broski-Broski") == "Bragger Broski", "any suffix after a two-part name goes")
  assert(QD:FullName("Bob Smith-Realm") == "Bob Smith")
  assert(QD:FullName("  Bob Smith ") == "Bob Smith")
  assert(QD:FullName("Dana") == "Dana Stone")
  assert(QD:IsMe("Dana Stone") and QD:IsMe("Dana-Stone") and QD:IsMe("Dana Stone-Stone") and QD:IsMe("dana stone") and not QD:IsMe("Dana Smith"))
  assert(QD:Short("Bob Smith") == "Bob Smith" and QD:Target("Bob Smith") == "Bob Smith" and QD:Target("Bob Smith-Stone") == "Bob Smith")
  assert(QD:NormName("Bob Smith") == "Bob Smith", "scoreboard names keep their space")
  assert(QD:TypedName("bob smith") == "Bob Smith")
  assert(QD:IsPlayerSender("Blamethe Pet", "Player-1-0000"), "Forever names have spaces")
end
D = H.newClient("Dina", "Realm", 60, "MAGE", { surname = "Stone", style = "fullname" })
D.online = false
QD = D.QM
assert(not A.QM:Surnames(), "normal realms are not surname mode")
assert(A.QM:FullName("Bob Smith") == "Bob Smith", "never add a realm to a two-part name")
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

-- Sharing: nothing goes to chat unless the player asks.
for _, c in ipairs({ A, B, C, D }) do assert(#c.sent == 0, c.name .. " posted to chat on its own") end
local QS = A.QM
assert(QS.db.shareLine == true, "Get Que Me line should be on by default")
local w = QS:WithGetLine("Hi! Can you queue me for Arathi Basin?")
assert(w:find("Que Me (free addon on CurseForge)", 1, true), w)
assert(QS:WithGetLine(string.rep("x", 240)) == string.rep("x", 240), "line is dropped when the whisper would be too long")
QS.db.shareLine = false
assert(QS:WithGetLine("hi") == "hi")
assert(QS:InviteWhisperText() == nil)
QS.players["Zed-Realm"] = { name = "Zed-Realm", source = "chat", status = "chat", time = 0 }
QS:InviteExternal("Zed-Realm")
assert(#A.sent == 0, "no whisper with the invite when the line is off")
QS.db.shareLine = true
QS:InviteExternal("Zed-Realm")
assert(#A.sent == 1 and A.sent[1].chatType == "WHISPER" and A.sent[1].target == "Zed", "invite whisper")
print("invite whisper:", A.sent[1].msg)
assert(QS.players["Zed-Realm"].status == "invited")
-- Invite message: short default with a small tag, or the player's own.
QS.db.hostBGs = 1; QS.db.hostTip = 0
local def = QS:InviteWhisperText()
print("default invite:", def, #def)
assert(#def < 100 and def:find(" %- Que Me$") and not def:find("CurseForge"), def)
QS:SetInviteMessage("  inv for {bg}, no tip needed{tip}  ")
assert(QS:InviteWhisperText() == "inv for " .. QS:BGText(1) .. ", no tip needed - Que Me", QS:InviteWhisperText())
QS.db.hostTip = 5
assert(QS:InviteWhisperText():find("no tip needed Tip 5g%. %- Que Me$"))
QS:SetInviteMessage("Queued via Que Me {bg}")
assert(QS:InviteWhisperText() == "Queued via Que Me " .. QS:BGText(1), "no second tag when it already says Que Me")
QS:SetInviteMessage("100% {bg} | go")
assert(QS:InviteWhisperText() == "100% " .. QS:BGText(1) .. "   go - Que Me", QS:InviteWhisperText())
QS.db.shareLine = false
assert(QS:InviteWhisperText() == "100% " .. QS:BGText(1) .. "   go", "custom message still goes out without the tag")
assert(QS:InviteWhisperText("") == nil and QS:InviteWhisperText("hey") == "hey", "preview")
QS.db.shareLine = true
A.env.SlashCmdList.QUEME("invitemsg Inviting you, {bg}!")
assert(QS.db.inviteMsg == "Inviting you, {bg}!", "/qm invitemsg")
QS:SetInviteMessage(string.rep("y", 300))
assert(#QS.db.inviteMsg == QS.INVITE_MAX and #QS:InviteWhisperText() <= 255)
QS.db.hostTip = 0
A.env.SlashCmdList.QUEME("invitemsg reset")
assert(QS.db.inviteMsg == "" and QS:InviteWhisperText() == def, "reset")
QS.db.hostTip = 99999
for _, c in ipairs({ A, B }) do
  c.instType, c.instID, c.instName = "pvp", 30, "Alterac Valley"
  c.score = scoreboard(40); c.winner = 0; c.QM.capturedThisBG = nil
end
A.QM:CaptureScoreboard(); B.QM:CaptureScoreboard()
H.advance(120)
local share = QS:BoardShareText({ stat = "heal", bracket = 60, role = "HEAL", class = "ALL", bg = "AV" })
print("board share:", share)
assert(share and share:find("^#1 in healing this week") and share:find("Alterac Valley", 1, true) and #share <= 255, tostring(share))
assert(B.QM:BoardShareText({ stat = "heal", bracket = 60, role = "HEAL" }) == nil, "Bob is not on the healer board")
local award = QS:AwardShareText({ a = "HEAL", wk = H.now() - 7 * 86400, br = 50 })
print("award share:", award)
assert(award:find("^Top Healer for the week of") and award:find("level 50%-59"))
assert(#QS.GUILD_TEXT <= 255, "guild text too long")
assert(not QS:TellGuild() and #A.sent == 1, "no guild post without a guild")
A.env.IsInGuild = function() return true end
assert(QS:TellGuild() and A.sent[2].chatType == "GUILD" and A.sent[2].msg == QS.GUILD_TEXT)
A.env.SlashCmdList.QUEME("guild")
assert(#A.sent == 3 and A.sent[3].chatType == "GUILD", "/qm guild")
local chans = QS:ShareChannels(true)
assert(#chans == 1 and chans[1][1] == "GUILD")
-- Forever: the invite whisper goes to the full first and last name.
QD.players["Ann Lee"] = { name = "Ann Lee", source = "lfg", status = "lfg", time = 0 }
QD:InviteExternal("Ann Lee")
assert(#D.sent == 1 and D.sent[1].target == "Ann Lee", "Forever invite whisper target " .. tostring(D.sent[1] and D.sent[1].target))
print("share ok")

-- Forever: two Que Me players in the same match verify it even when their clients
-- show names differently ("Bragger" vs "Bragger Broski") and read damage a moment apart.
do
  local X = H.newClient("Bragger", "Realm", 60, "PRIEST", { surname = "Broski", style = "fullname" })
  local Y = H.newClient("Smackie", "Realm", 60, "WARRIOR", { surname = "Mcfly", style = "fullname" })
  local function board(full, bump)
    local rows = {}
    local names = { "Bragger Broski", "Smackie Mcfly", "Ann Lee", "Bo Rook", "Cy Dale", "Di Fenn" }
    for i, nm in ipairs(names) do
      rows[i] = { name = full and nm or nm:match("^%S+"), classToken = "MAGE", faction = i % 2, killingBlows = i,
        honorableKills = i * 2, deaths = i % 3, damageDone = 50000 * i + (bump or 0), healingDone = 1000 * i }
    end
    return rows
  end
  for _, c in ipairs({ X, Y }) do c.instType, c.instID, c.instName, c.winner = "pvp", 489, "Warsong Gulch", 1 end
  X.score = board(true)
  Y.score = board(false, 37)
  X.QM:CaptureScoreboard(); Y.QM:CaptureScoreboard()
  H.advance(120)
  assert(X.QM.lastMatch == Y.QM.lastMatch, "Forever fingerprints differ")
  assert(X.QM.S.matches[X.QM.lastMatch].ok and Y.QM.S.matches[Y.QM.lastMatch].ok, "Forever match not verified")
  assert(#X.QM:BoardRows({ stat = "dmg", bracket = "ALL" }) >= 6, "Forever board empty")
  -- Matches stored by 0.4.1 under the old ID get the new one and are offered again.
  local rows = X.QM.S.matches[X.QM.lastMatch].rows
  for i, c in ipairs({ X, Y }) do
    c.QM.S.matches = {}
    c.QM.S.seen = {}
    c.QM.S.matches[i == 1 and "aaaaaaaa" or "bbbbbbbb"] = { bg = "WSG", win = 1, t = H.now(), rows = rows,
      complete = true, mine = true, wit = { [c.QM:MyName()] = true }, created = H.now() }
    c.QM.db.fpVersion = nil
    c.QM:RekeyMatches()
    c.QM.statsSyncStarted = nil
    c.QM:StartStatsSync()
  end
  H.advance(150)
  local nfp = X.QM:MatchFingerprint("WSG", 1, rows)
  assert(X.QM.S.matches[nfp] and X.QM.S.matches[nfp].ok and Y.QM.S.matches[nfp].ok, "old matches verified after update")
  X.online, Y.online = false, false
  print("forever verify ok")
end

-- History: every battleground I finish is saved, once, with my line from the scoreboard.
do
  local QA = A.QM
  local hist = QA.S.history
  assert(#hist >= 1, "history recorded")
  local seen = {}
  for _, e in ipairs(hist) do assert(not seen[e.fp], "history entry twice"); seen[e.fp] = true end
  local e = hist[#hist]
  assert(e.bg and e.dmg and e.n and e.rd, "history fields")
  assert(QA:AddHistory(e.fp, QA.S.matches[e.fp]) == e and #QA.S.history == #hist, "AddHistory is idempotent")
  local s = QA:HistorySummary({ { won = true, dmg = 1, heal = 0, kb = 0, hk = 0, d = 0 }, { won = true, dmg = 1, heal = 0, kb = 0, hk = 0, d = 0 },
    { won = false, dmg = 1, heal = 0, kb = 0, hk = 0, d = 0 }, { won = true, dmg = 1, heal = 0, kb = 0, hk = 0, d = 0 },
    { won = true, dmg = 1, heal = 0, kb = 0, hk = 0, d = 0 }, { won = true, dmg = 1, heal = 0, kb = 0, hk = 0, d = 0 } })
  assert(s.games == 6 and s.wins == 5 and s.streak == 2 and s.best == 3, "summary streaks")
  assert(#QA:HistoryRows("ALL", "ALL") == #hist)
  assert(#QA:HistoryRows("NOPE", "ALL") == 0)
  -- Backfill on first run from stored scoreboards.
  QA.S.history = nil; QA.db.historyInit = nil
  QA:InitHistory()
  assert(#QA.S.history >= 1, "history backfilled")
  print("history ok", #QA.S.history)
end

-- My Group: Que Me group tracking, full listing, rating after a battleground.
do
  local G = H.newClient("Gus", "Realm", 60, "WARRIOR", { surname = "Hale", style = "fullname" })
  local QG, E = G.QM, G.env
  E.GetTime = function() return H.now() end
  local party = { party1 = { "Ann Lee", "PRIEST", 58 }, party2 = { "Bo Rook", "MAGE", 60 } }
  local size = 1
  E.IsInGroup = function() return size > 1 end
  E.IsInRaid = function() return false end
  E.GetNumGroupMembers = function() return size > 1 and size or 0 end
  E.UnitExists = function(u) return party[u] ~= nil and tonumber(u:match("%d+")) < size end
  E.UnitIsUnit = function(a, b) return a == b end
  local baseGUN, baseClass, baseLevel = E.GetUnitName, E.UnitClass, E.UnitLevel
  E.GetUnitName = function(u, ...) if party[u] then return party[u][1] end return baseGUN(u, ...) end
  E.UnitClass = function(u) if party[u] then return party[u][2], party[u][2] end return baseClass(u) end
  E.UnitLevel = function(u) if party[u] then return party[u][3] end return baseLevel(u) end
  E.UnitInParty = function(n) for i = 1, size - 1 do if party["party" .. i][1]:match("^%S+") == n or party["party" .. i][1] == n then return true end end return false end
  E.UnitInRaid = function() return false end
  E.UnitIsGroupLeader = function(u) return u == "player" end
  local function roster() for _, f in ipairs(G.frames) do if f.events.GROUP_ROSTER_UPDATE and f.scripts.OnEvent then f.scripts.OnEvent(f, "GROUP_ROSTER_UPDATE") end end end
  local function fire(ev) for _, f in ipairs(G.frames) do if f.events[ev] and f.scripts.OnEvent then f.scripts.OnEvent(f, ev) end end end

  assert(QG.db.ratePrompt == true, "rate prompt on by default")
  assert(QG:QueMeGroup() == nil and not QG:CanRate("Ann Lee"))
  -- Any group shows, even one that didn't come from Que Me, and its members can be rated.
  size = 2; roster()
  assert(QG:QueMeGroup() and not QG:QueMeGroup().queMe and QG:QueMeGroup().members["Ann Lee"], "plain group tracked")
  assert(QG:CanRate("Ann Lee"))
  size = 1; roster()
  assert(QG:QueMeGroup() == nil)

  QG.db.hostMax = 3
  QG:StartHosting()
  size = 2; roster()
  local g = QG:QueMeGroup()
  assert(g and g.queMe and QG:IsMe(g.leader) and g.members["Ann Lee"] and g.members["Ann Lee"].class == "PRIEST", "queuer's group tracked")
  assert(QG:CanRate("Ann Lee"), "can rate a Que Me groupmate")
  assert(not QG.unlistedFull)
  local before = #G.prints
  size = 3; roster()
  assert(QG.unlistedFull, "listing comes down when full")
  local foundFull = false
  for i = before + 1, #G.prints do if G.prints[i]:find("group is full") then foundFull = true end end
  assert(foundFull, "told the group is full")
  -- While full, the heartbeat does not relist.
  local sentLists = 0
  local realBroadcast = QG.Broadcast
  QG.Broadcast = function(self, m, ...) if m:find("^LIST") then sentLists = sentLists + 1 end return realBroadcast(self, m, ...) end
  QG:BroadcastListing(false)
  assert(sentLists == 0, "no LIST while full")
  size = 2; roster()
  assert(not QG.unlistedFull and sentLists >= 1, "relisted when a spot opens")
  size = 3; roster()
  QG.Broadcast = realBroadcast
  assert(#QG:GroupMembers() == 2 and QG:GroupMembers()[1].name == "Ann Lee")

  -- Battleground ends: the roster inside doesn't change the record, and the prompt waits until I'm out.
  G.instType, G.instName = "pvp", "Warsong Gulch"
  G.winner = 1
  fire("UPDATE_BATTLEFIELD_SCORE")
  assert(QG.ratePending, "prompt queued at BG end")
  size = 10; roster()
  assert(#QG:GroupMembers() == 2, "BG raid doesn't replace the group")
  local shown
  QG.ShowRatePrompt = function(self, bg) shown = bg or "none" end
  size = 3
  G.instType, G.instName, G.winner = "none", nil, nil
  fire("PLAYER_ENTERING_WORLD")
  H.advance(5)
  assert(shown, "rate prompt shown after leaving the BG")
  -- Rating a groupmate works and goes out to the network.
  QG:Rate("Bo Rook", 1)
  assert(QG:MyRating("Bo Rook") == 1)
  -- Turned off: no prompt.
  shown = nil
  QG.db.ratePrompt = false
  G.instType, G.winner = "pvp", 1; fire("UPDATE_BATTLEFIELD_SCORE")
  G.instType, G.winner = "none", nil; fire("PLAYER_ENTERING_WORLD"); H.advance(5)
  assert(not shown, "no prompt when turned off")
  -- Leaving the group clears it; the week-long right to rate stays.
  QG:StopHosting()
  size = 1; roster()
  assert(QG:QueMeGroup() == nil and QG:CanRate("Ann Lee"))
  print("group ok")
end

A.QM:PrintStatsStatus()
for _, p in ipairs(A.prints) do print("A>", p) end
print("ALL TESTS PASSED")
