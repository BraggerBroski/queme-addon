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

-- The W button uses Que Me's own window, never the game's chat box.
local function never() error("never open the game's chat box") end
A.env.ChatFrame_SendTell, A.env.ChatFrame_OpenChat = never, never
A.env.ChatFrameUtil = { OpenChat = never, SendTell = never }
local boxes, create = {}, A.env.CreateFrame
A.env.CreateFrame = function(kind, name)
  local f = create(kind, name)
  if kind == "EditBox" then
    f.SetText = function(self, v) self.value = v end
    f.GetText = function(self) return self.value end
    boxes[#boxes + 1] = f
  end
  if name then A.env[name] = f; f.Hide = function(self) self.up = false end; f.Show = function(self) self.up = true end end
  return f
end
A.QM:OpenWhisper("Bob")
local win = A.env.QueMeWhisperWindow
assert(win.up and boxes[1].value == "", "opens empty")
A.QM:SendWhisperBox()
assert(#A.sent == 0 and win.up, "an empty whisper isn't sent")
boxes[1].value = " hi there "
boxes[1].scripts.OnEnterPressed()
assert(#A.sent == 1 and A.sent[1].msg == "hi there" and A.sent[1].chatType == "WHISPER" and A.sent[1].target == "Bob", "sent")
assert(not win.up, "closes after sending")
A.QM:OpenWhisper("Bob")
boxes[1].value = "again"
local send = A.env.SendChatMessage
A.env.SendChatMessage = function() error("blocked") end
boxes[1].scripts.OnEnterPressed()
assert(win.up and boxes[1].value == "again", "a refused whisper keeps the text")
A.env.SendChatMessage = send

A.QM:OfferCopy("/i Que Me: Farm in 0:10")
assert(A.env.QueMeCopyWindow.up and boxes[2].value == "/i Que Me: Farm in 0:10", "copy window")
A.env.IsControlKeyDown = function() return true end
boxes[2].scripts.OnKeyUp(boxes[2], "C")
assert(not A.env.QueMeCopyWindow.up, "closes once copied")
print("CHAT TESTS PASSED")
