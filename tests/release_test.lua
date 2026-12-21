-- Version check, the error guard, hidden values in chat, and the new options.
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local H = require("harness")
local A = H.newClient("Ann", "Realm", 60, "PRIEST")
local B = H.newClient("Bob", "Realm", 60, "DRUID")
local C = H.newClient("Cid", "Realm", 60, "MAGE")
local D = H.newClient("Dee", "Realm", 60, "ROGUE")
H.advance(30)

-- Versions compare by number, not by text.
local cmp = A.QM.CompareVersions
assert(cmp("0.10.0", "0.9.5") == 1 and cmp("0.6.1", "v0.6.2-beta") == -1 and cmp("1.0", "1.0.0") == 0, "compare")
assert(cmp("dev build", "0.6.1") == 0, "dev builds never warn")

A.QM.version, B.QM.version, C.QM.version, D.QM.version = "0.7.0", "0.6.1", "0.9.0", "0.9.0"

-- Ann and Bob are grouped. Ann (newer) says her version to the group: Bob is told.
for _, c in ipairs({ A, B }) do
  c.env.IsInGroup = function() return true end
  c.env.GetNumGroupMembers = function() return 2 end
end
A.QM:SendGroupVersion(true)
H.advance(1)
assert(B.QM.newerVersion == "0.7.0", "group member with newer version warns")
assert(not A.QM.newerVersion, "older group member doesn't warn the newer one")
local told = 0
for _, m in ipairs(B.prints) do if m:find("A newer Que Me is out: v0.7.0", 1, true) then told = told + 1 end end
assert(told == 1, "told once")

-- Outside the group, one player claiming a newer version isn't enough; two are.
C.QM:Broadcast(C.QM:VersionMessage(), false)
H.advance(1)
assert(B.QM.newerVersion == "0.7.0", "one stranger can't fake a version")
D.QM:Broadcast(D.QM:VersionMessage(), false)
H.advance(1)
assert(B.QM.newerVersion == "0.9.0", "two players agree on a newer version")

-- An older copy speaks in the group: the newer one answers there, once.
local A2 = H.newClient("Amy", "Realm", 60, "PALADIN")
local B2 = H.newClient("Ben", "Realm", 60, "HUNTER")
for _, c in ipairs({ A2, B2 }) do
  c.env.IsInGroup = function() return true end
  c.env.GetNumGroupMembers = function() return 2 end
end
A2.QM.version, B2.QM.version = "0.8.0", "0.6.0"
H.advance(30)
B2.QM:SendGroupVersion(true)
H.advance(10)
assert(B2.QM.newerVersion == "0.8.0", "newer copy answers an older one in the group")

-- The error guard keeps going and records the error once, with a count.
A.allowedErrors = 1
local f = A.QM.Safe("test", function(x) if x then error("boom") end; return "ok" end)
assert(f(false) == "ok", "guard passes results through")
f(true); f(true)
assert(#A.QM.errors == 1 and A.QM.errors[1].count == 2 and A.QM.errors[1].msg:find("boom"), "error recorded once")
local notices = 0
for _, m in ipairs(A.prints) do if m:find("/qm errors", 1, true) then notices = notices + 1 end end
assert(notices == 1, "one chat notice")

-- Hidden ("secret") chat values are skipped, not compared.
local secret = setmetatable({}, { __eq = function() error("compared a secret") end, __index = function() error("indexed a secret") end })
C.env.issecretvalue = function(v) return v == nil and false or rawequal(v, secret) end
for _, fr in ipairs(C.frames) do
  if fr.events.CHAT_MSG_CHANNEL and fr.scripts.OnEvent then
    fr.scripts.OnEvent(fr, "CHAT_MSG_CHANNEL", secret, "Someone", "", "", "", "", 0, 0, secret)
  end
  if fr.events.CHAT_MSG_ADDON and fr.scripts.OnEvent then
    fr.scripts.OnEvent(fr, "CHAT_MSG_ADDON", "QueMe", secret, "PARTY", secret)
  end
end
H.advance(1)

-- New options: raid warnings and sound can be turned off; auto-search too.
local warned = false
A.env.RaidNotice_AddMessage = function() warned = true end
A.env.RaidWarningFrame = {}
A.env.ChatTypeInfo = { RAID_WARNING = {} }
A.QM.db.sound = false
A.QM.db.raidWarnings = false
A.QM:Notify("test")
assert(not warned, "raid warnings off")
A.QM.db.raidWarnings = true
A.QM:Notify("test")
assert(warned, "raid warnings on")
local searched = false
A.QM.ScanGroupFinder = function() searched = true end
A.QM.db.autoSearch = false
A.QM.lastScan, A.QM.lastRefresh = nil, nil
A.QM:AutoRefresh()
assert(not searched, "auto-search off")
A.QM.db.autoSearch = true
A.QM:AutoRefresh()
assert(searched, "auto-search on")

-- Channel text (protected) never goes out from an event or timer, even when a
-- caller says it came from a click; it still does from a real click.
do
  local chat = 0
  local real = A.env.SendChatMessage
  A.env.SendChatMessage = function(...) chat = chat + 1; return real(...) end
  A.QM.channelWorks = false
  A.QM.protectedAt = nil
  A.QM.Safe("event", function() A.QM:Broadcast("UNLIST", true) end)()
  assert(chat == 0, "no channel text from an event")
  -- Group full while hosting, noticed from the roster event.
  A.QM.hosting, A.QM.unlistedFull = true, nil
  A.QM.db.hostMax = 1
  A.QM.Safe("roster", function() A.QM:BroadcastListing(true) end)()
  assert(chat == 0 and A.QM.unlistedFull, "full-group unlist from an event sends no chat")
  A.QM.hosting, A.QM.unlistedFull, A.QM.db.hostMax = false, nil, 5
  A.QM:Broadcast("UNLIST", true)
  assert(chat == 1, "a click still sends")
  A.env.SendChatMessage = real
  A.QM.channelWorks = true
end

print("RELEASE TESTS PASSED")
