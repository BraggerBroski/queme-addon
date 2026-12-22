-- Joining the Que Me channel must leave the game's chat windows and chat settings alone.
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local H = require("harness")
local A = H.newClient("Ann", "Realm", 60, "PRIEST")

local joined, id, registered, refreshedInsideCall, removed = 0, 0, true, 0, 0
A.env.GetChannelName = function() return id end
A.env.NUM_CHAT_WINDOWS = 10
for i = 1, 10 do A.env["ChatFrame" .. i] = {} end
A.env.ChatFrame_RemoveChannel = function() removed = removed + 1 end
A.env.ChatConfigFrame = {
  IsEventRegistered = function(_, e) return e == "CHANNEL_UI_UPDATE" and registered end,
  UnregisterEvent = function(_, e) assert(e == "CHANNEL_UI_UPDATE"); registered = false end,
  RegisterEvent = function(_, e) assert(e == "CHANNEL_UI_UPDATE"); registered = true end,
}
local fail = false
A.env.JoinTemporaryChannel = function(name)
  assert(name == A.QM.CHANNEL)
  joined = joined + 1
  if registered then refreshedInsideCall = refreshedInsideCall + 1 end  -- the event fires during the call
  if fail then error("join failed") end
  id = 5
end

A.QM:JoinNetwork()
H.advance(5)
assert(joined == 1, "joins the channel")
assert(refreshedInsideCall == 0, "chat settings don't refresh inside our call")
assert(registered, "chat settings listen again afterwards")
assert(removed == 0, "chat windows' channel lists are never edited")

A.QM:JoinNetwork()
H.advance(5)
assert(joined == 1 and removed == 0, "already joined: nothing to do")

id, fail = 0, true
local ok = pcall(A.QM.JoinNetwork, A.QM)
assert(not ok, "a failed join still reports its error")
assert(joined == 2 and registered, "chat settings listen again even if joining fails")

id, fail, registered = 0, false, false
A.QM:JoinNetwork()
assert(not registered, "doesn't turn the event on if it was off")
print("CHAT TESTS PASSED")
