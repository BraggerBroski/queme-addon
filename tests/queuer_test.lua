-- Be the Queuer sees waiting players before you start; specs travel with sign-ups.
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local H = require("harness")
local A = H.newClient("Ann", "Realm", 60, "PRIEST")
local B = H.newClient("Bob", "Realm", 60, "DRUID")
H.advance(5)

-- Bob is a Restoration druid: talents suggest Healer and name his spec.
local tabs = { { "Balance", 0 }, { "Feral Combat", 5 }, { "Restoration", 46 } }
B.env.GetNumTalentTabs = function() return 3 end
B.env.GetTalentTabInfo = function(i) return tabs[i][1], "icon", tabs[i][2], "file" end
B.QM:UpdateRoleFromSpec()
local spec, points, role = B.QM:MySpec()
assert(spec == "Restoration" and points == "0/5/46" and role == "HEAL", "spec from talents")
assert(B.QM.db.role == "HEAL", "role follows talents")

-- The other client form: (id, name, desc, icon, points, ...).
A.env.GetNumTalentTabs = function() return 3 end
A.env.GetTalentTabInfo = function(i) return 100 + i, ({ "Discipline", "Holy", "Shadow" })[i], "", "icon", ({ 5, 0, 31 })[i] end
A.QM:UpdateRoleFromSpec()
assert(A.QM.mySpec == "Shadow" and A.QM.db.role == "DPS", "shadow priest is DPS")

-- Picking a role by hand sticks; picking the suggested one goes back to automatic.
B.QM:SetRole("DPS")
B.QM:UpdateRoleFromSpec()
assert(B.QM.db.role == "DPS" and B.QM.db.roleManual, "manual role kept")
B.QM:SetRole("HEAL")
assert(not B.QM.db.roleManual, "back to automatic")

-- Ann is not queuing, but still sees Bob sign up, with his spec.
assert(not A.QM.hosting)
B.QM:StartSeeking()
H.advance(2)
local p = A.QM.players["Bob-Realm"]
assert(p, "sign-up seen before Start queuing")
assert(p.role == "HEAL" and p.spec == "Restoration" and p.points == "0/5/46", "spec shared")
assert(p.since, "wait time recorded")

-- Group Finder players also show before Start queuing.
local results = { { leaderName = "Cat-Realm", name = "need q wsg", comment = "", numMembers = 1, activityIDs = { 1 } } }
A.env.C_LFGList = {
  GetSearchResults = function() local ids = {}; for id in pairs(results) do ids[#ids + 1] = id end; return #ids, ids end,
  GetSearchResultInfo = function(id) return results[id] end,
  GetActivityInfoTable = function() return { categoryID = 9, fullName = "Battlegrounds" } end,
}
A.QM.FindPvPCategory = function() return 9 end
for _, f in ipairs(A.frames) do
  if f.events.LFG_LIST_SEARCH_RESULTS_RECEIVED then f.scripts.OnEvent(f, "LFG_LIST_SEARCH_RESULTS_RECEIVED") end
end
H.advance(1)
assert(A.QM.players["Cat-Realm"], "Group Finder player seen before Start queuing")
assert(A.QM.lfgCheckedAt, "time of last Group Finder results kept")

-- Starting and stopping keeps the waiting players.
A.QM:StartHosting()
H.advance(1)
A.QM:StopHosting()
assert(A.QM.players["Bob-Realm"] and A.QM.players["Cat-Realm"], "waiting players kept after Stop queuing")

-- Auto refresh searches at most every 30 seconds.
local searches = 0
A.env.C_LFGList.Search = function() searches = searches + 1 end
A.QM.lastRefresh, A.QM.lastScan, A.QM.protectedAt = nil, nil, nil   -- a new click
A.QM:AutoRefresh(); A.QM:AutoRefresh()
assert(searches == 1, "throttled")
H.advance(31)
A.QM:AutoRefresh()
assert(searches == 2, "searches again after 30s")
for _, m in ipairs(A.prints) do assert(not m:find("Searching the Group Finder"), "auto search is quiet") end

-- The browse pane keeps its shown flag while the Group Finder is closed: that
-- must not stop the search when the tab opens.
_G.LFGBrowseFrame = { IsShown = function() return true end, IsVisible = function() return false end }
_G.LFGParentFrame = { IsShown = function() return false end, IsVisible = function() return false end }
A.QM.lastRefresh, A.QM.lastScan, A.QM.protectedAt = nil, nil, nil   -- a new click
searches = 0
A.QM:AutoRefresh()
assert(searches == 1, "searches with the Group Finder closed")
_G.LFGParentFrame.IsVisible = function() return true end
A.QM.lastRefresh, A.QM.lastScan, A.QM.protectedAt = nil, nil, nil   -- a new click
A.QM:AutoRefresh()
assert(searches == 1, "leaves an open Group Finder alone")
_G.LFGParentFrame, _G.LFGBrowseFrame = nil, nil

-- One Search call per click, with the category alone (WoW Forever allows one
-- protected call per click), made before any chat send.
local calls, order = {}, {}
A.env.C_LFGList.Search = function(...) calls[#calls + 1] = select("#", ...); order[#order + 1] = "search" end
local realSend = A.env.SendChatMessage
A.env.SendChatMessage = function(...) order[#order + 1] = "chat"; return realSend(...) end
A.QM.protectedAt = nil
A.QM:Refresh()
assert(#calls == 1 and calls[1] == 1, "exactly one Search(category) call")
assert(order[1] == "search", "search comes first")
A.env.SendChatMessage = realSend

-- Text mode: the search used this click's one protected action, so the channel
-- text isn't sent in the same click (the game would block it).
A.QM.channelWorks = false
order = {}
A.env.SendChatMessage = function(...) order[#order + 1] = "chat"; return realSend(...) end
A.QM.protectedAt = nil
A.QM:Refresh()
assert(#order == 1 and order[1] == "search", "no second protected action in one click")
-- Resuming a queue group after /reload runs from a timer: never sends chat.
A.QM.protectedAt = nil
A.QM:StopHosting()
order = {}
A.QM:StartHosting(false)
assert(#order == 0, "no chat from a timer")
A.env.SendChatMessage = realSend
A.QM.channelWorks = true

print("QUEUER TESTS PASSED")
