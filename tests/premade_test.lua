-- Synced queue: linking two leaders, the take/drop call, and passing it to the group.
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local H = require("harness")
-- Ann leads Mia; Bob leads Ned. Zed is a stranger.
local A = H.newClient("Ann", "Realm", 60, "PRIEST")
local M = H.newClient("Mia", "Realm", 60, "MAGE")
local B = H.newClient("Bob", "Realm", 60, "DRUID")
local N = H.newClient("Ned", "Realm", 60, "ROGUE")
local Z = H.newClient("Zed", "Realm", 60, "ROGUE")

-- Groups: party units, leadership, and group messages that stay in the group.
local function group(leader, member)
  for _, c in ipairs({ leader, member }) do
    local other = c == leader and member or leader
    c.env.IsInGroup = function() return true end
    c.env.IsInRaid = function() return false end
    c.env.GetNumGroupMembers = function() return 2 end
    c.env.UnitExists = function(u) return u == "party1" end
    c.env.UnitName = function(u) if u == "player" then return c.name elseif u == "party1" then return other.name end end
    c.env.UnitIsGroupLeader = function(u) return (u == "player" and c == leader) or (u == "party1" and other == leader) end
    c.env.UnitInParty = function(n) return n == other.name end
    local send = c.env.C_ChatInfo.SendAddonMessage
    c.env.C_ChatInfo.SendAddonMessage = function(prefix, msg, chatType, target)
      if chatType == "PARTY" then
        for _, f in ipairs(other.frames) do
          if f.events.CHAT_MSG_ADDON and f.scripts.OnEvent then f.scripts.OnEvent(f, "CHAT_MSG_ADDON", prefix, msg, "PARTY", c.name .. "-Realm") end
        end
        return true
      end
      return send(prefix, msg, chatType, target)
    end
    c.QM:UpdateGroup()
  end
end
group(A, M); group(B, N)

local function fire(c, event, ...)
  for _, f in ipairs(c.frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end end
end
local names = { WSG = "Warsong Gulch", AB = "Arathi Basin" }
local function queue(state, name, ...)
  for _, c in ipairs({ ... }) do
    c.env.GetBattlefieldStatus = function(i) if i == 1 and state ~= "none" then return state, name or names.WSG end return "none" end
    fire(c, "UPDATE_BATTLEFIELD_STATUS")
  end
end
local PA, PB, PM, PN = A.QM.Premade, B.QM.Premade, M.QM.Premade, N.QM.Premade
local function calls() 
  local out = {}
  for i, l in ipairs({ PA.link or {}, PB.link or {}, PM.view or {}, PN.view or {} }) do out[i] = l.verdict and l.verdict.call or "-" end
  return table.concat(out, " ")
end
local function expect(want, what) assert(calls() == want, what .. ": " .. calls()) end
local function reset() queue("none", nil, A, M, B, N); H.advance(1); queue("queued", nil, A, M); queue("queued", nil, B, N); H.advance(3); expect("- - - -", "new round") end
H.advance(5)

-- Only leaders link. Asking a member finds their leader.
PM:Ask("Bob")
assert(not PM.asking, "a member can't link")
PA:Ask("Ned"); PA.asking.name = "nEd-Realm"; H.advance(1)
assert(PB.asked and PB.asked.name == "Ann-Realm", "the ask went on to Ned's leader")
PB:Answer(true); H.advance(1)
assert(PA.link and PA.link.partner == "Bob-Realm" and PA.link.host, "Ann hosts")
assert(PB.link and PB.link.partner == "Ann-Realm" and not PB.link.host, "Bob linked")
assert(PM.view and PM.view.partner == "Bob-Realm" and PN.view and PN.view.partner == "Ann-Realm", "members know")
assert(PA.link.them.size == 2 and PB.link.them.size == 2, "sizes shared")

-- Countdown needs both ready.
PA:Go(); assert(not PA.link.goAt, "not ready yet")
fire(A, "BATTLEFIELDS_SHOW"); PB:SetReady(true); H.advance(1)
assert(PA.link.them.ready and PB.link.them.ready, "ready shared")
fire(B, "BATTLEFIELDS_CLOSED"); assert(PB.link.me.ready, "ready pressed by hand stays")
PB:Go(); H.advance(1)
assert(PA.link.goAt and PB.link.goAt, "countdown on both sides")
H.advance(6)

-- Both pop together: take it, everyone.
queue("queued", nil, A, M); queue("queued", nil, B, N); H.advance(40)
queue("confirm", nil, A, M); H.advance(1); expect("- - - -", "one pop: wait")
queue("confirm", nil, B, N); H.advance(1); expect("TAKE TAKE TAKE TAKE", "in sync")
-- In the battleground Ann finds Bob on her team.
M.instType, N.instType = "pvp", "pvp"
A.instType = "pvp"; A.env.UnitInRaid = function(n) return n == "Bob" end
queue("active", nil, A); fire(A, "PLAYER_ENTERING_WORLD"); H.advance(2)
assert(A.prints[#A.prints]:find("Synced!"), "found the other group: " .. A.prints[#A.prints])
B.instType = "pvp"; queue("active", nil, B); fire(B, "PLAYER_ENTERING_WORLD"); H.advance(120)
assert(table.concat(B.prints, "\n"):find("isn't on your team"), "says when the other group isn't there")
-- Coming out one at a time isn't "left the queue".
A.instType = nil; queue("none", nil, A); H.advance(30)
B.instType, M.instType, N.instType = nil, nil, nil; queue("none", nil, B, M, N); H.advance(30)
assert(PA.link and PB.link, "still linked after the match")
expect("TAKE TAKE TAKE TAKE", "no new call after the match")

-- Only one pops, either side: everyone drops, still-queued group too.
reset()
queue("confirm", nil, A, M); H.advance(5); expect("DROP DROP DROP DROP", "only the host popped")
assert(PB:VerdictText(PB.link):find("Leave the queue"), "Bob is told to leave")
assert(PM:VerdictText(PM.view):find("Leave Queue on the popup"), "Mia is told to decline")
assert(PN:VerdictText(PN.view):find("Your leader"), "Ned waits for Bob")
reset()
queue("confirm", nil, B, N); H.advance(5); expect("DROP DROP DROP DROP", "only the other group popped")
-- The second pop comes too late.
queue("confirm", nil, A, M); H.advance(2); expect("DROP DROP DROP DROP", "late pop doesn't change the call")
-- One group leaves before any pop.
reset()
queue("none", nil, B, N); H.advance(2); expect("DROP DROP DROP DROP", "one group left the queue")
-- A different battleground's queue doesn't count.
reset()
queue("confirm", names.AB, A); H.advance(1)
assert(PA.link.me.state == "none", "Arathi pop isn't a Warsong pop")

-- The wider setting is the host's, for both.
A.QM.db.syncWindow = 10
reset()
queue("confirm", nil, B, N); H.advance(8); expect("- - - -", "waiting for the longer window")
queue("confirm", nil, A, M); H.advance(1); expect("TAKE TAKE TAKE TAKE", "8 seconds with a 10 second window")
A.QM.db.syncWindow = 3

-- The host vanishes: the other group is told to drop, not left hanging.
reset()
H.advance(25)
A.online = false
queue("confirm", nil, B, N); H.advance(9)
assert(PB.link.verdict and PB.link.verdict.why == "noanswer" and PN.view.verdict.call == "DROP", "no word from the host")
H.advance(60); assert(PB:Lost(PB.link), "contact lost shows")
A.online = true

-- Strangers can't steer a linked group.
Z.QM:Whisper("Bob-Realm", "PSV~TAKE~synced~100"); Z.QM:Whisper("Bob-Realm", "PSEND"); H.advance(1)
assert(PB.link and PB.link.verdict.call == "DROP", "ignored")
Z.QM.Premade:Ask("Bob"); H.advance(1)
assert(not Z.QM.Premade.asking and Z.QM.Premade.note:find("already"), "busy")

-- Bracket mismatch and no answer.
PB:End(); H.advance(3)
assert(not PB.link and not PA.link and not PM.view and not PN.view, "ended everywhere")
Z.env.UnitLevel = function() return 45 end
Z.QM.Premade:Ask("Bob"); H.advance(6)
assert(Z.QM.Premade.note:find("bracket"), "bracket")
Z.QM.Premade:Ask("Nobody"); H.advance(31)
assert(not Z.QM.Premade.asking and Z.QM.Premade.note:find("No answer"), "no answer")

-- Changing the battleground reaches the other side; only the host may.
A.env.UnitInRaid = nil
PA:Ask("Bob"); H.advance(1); PB:Answer(true); H.advance(1)
queue("none", nil, A, M, B, N); H.advance(1)
PB:SetBG("AB"); assert(PB.link.bg == "WSG", "host picks")
PA:SetBG("AB"); H.advance(1)
assert(PB.link.bg == "AB" and PN.view.bg == "AB", "battleground shared")
-- Nothing here ever types into chat by itself.
for _, c in ipairs({ A, B, M, N, Z }) do assert(#c.sent == 0, "no chat sent") end
print("SYNCED QUEUE TESTS PASSED")
