-- Group Finder: players who delist leave the list.
package.path = (arg[0]:match("^(.*)/") or ".") .. "/?.lua;" .. package.path
local H = require("harness")
local A = H.newClient("Ann", "Realm", 60, "PRIEST")
local QM, env = A.QM, A.env
H.advance(5)
QM.db.scanGroupFinder = true
QM.hosting = true

-- A fake Group Finder: results[id] = info. Category 9 is PvP.
local results = {}
env.C_LFGList = {
  GetSearchResults = function() local ids = {}; for id in pairs(results) do ids[#ids + 1] = id end; table.sort(ids); return #ids, ids end,
  GetSearchResultInfo = function(id) return results[id] end,
  GetActivityInfoTable = function() return { categoryID = 9, fullName = "Battlegrounds" } end,
  GetAvailableCategories = function() return { 9 } end,
  GetLfgCategoryInfo = function() return { name = "PvP" } end,
}
QM.FindPvPCategory = function() return 9 end
local function solo(name) return { leaderName = name, name = "need q wsg", comment = "", numMembers = 1, activityIDs = { 1 } } end
local function fire(event)
  for _, f in ipairs(A.frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event) end
  end
  H.advance(1)
end

results = { solo("Bob-Realm"), solo("Cat-Realm"), solo("Dan-Realm") }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
assert(QM.players["Bob-Realm"] and QM.players["Cat-Realm"] and QM.players["Dan-Realm"], "all three listed")

-- The game marks Cat delisted in the old results: Cat goes.
results[2].isDelisted = true
fire("LFG_LIST_SEARCH_RESULT_UPDATED")
assert(not QM.players["Cat-Realm"], "delisted player removed")
assert(QM.players["Bob-Realm"] and QM.players["Dan-Realm"])

-- I invite Dan; then a new search no longer shows Bob or Dan.
QM.players["Dan-Realm"].status = "invited"
results = { solo("Eve-Realm") }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
assert(not QM.players["Bob-Realm"], "player missing from a new search removed")
assert(QM.players["Dan-Realm"], "an invited player stays")
assert(QM.players["Eve-Realm"], "new player added")

-- A search of another category (no BG posts) leaves BG players alone.
env.C_LFGList.GetActivityInfoTable = function() return { categoryID = 2, fullName = "Dungeons" } end
results = { { leaderName = "Gus-Realm", name = "LF healer deadmines", comment = "", numMembers = 3, activityIDs = { 5 } } }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
assert(QM.players["Eve-Realm"], "dungeon search does not prune BG players")

-- Old results that keep updating don't keep a post alive forever.
env.C_LFGList.GetActivityInfoTable = function() return { categoryID = 9, fullName = "Battlegrounds" } end
results = { solo("Eve-Realm") }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
for _ = 1, 25 do H.advance(15); fire("LFG_LIST_SEARCH_RESULT_UPDATED") end
assert(not QM.players["Eve-Realm"], "stale results age out")

-- Queuer listings (groups) follow the same rule.
results = { { leaderName = "Hal-Realm", name = "wsg q", comment = "", numMembers = 3, activityIDs = { 1 } } }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
assert(QM.listings["lfg:Hal-Realm"], "group listed")
results = {}
QM.scanPending = true    -- our own BG search came back empty
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
assert(not QM.listings["lfg:Hal-Realm"], "group gone after empty BG search")

-- The game can hide every field of a result from addons (secret values):
-- such results are skipped, without comparing or testing the hidden values.
do
  local function secretVal()
    return setmetatable({}, { __eq = function() error("compared a secret") end,
      __index = function() error("indexed a secret") end, __len = function() error("secret") end })
  end
  local secrets = {}
  local function S() local v = secretVal(); secrets[v] = true; return v end
  env.issecretvalue = function(v) return secrets[v] == true end
  local hidden = { partyGUID = "Party-1", leaderName = S(), name = S(), comment = S(), isDelisted = S(), numMembers = S(), activityIDs = S() }
  local before = 0
  for _ in pairs(QM.players) do before = before + 1 end
  results = { hidden, solo("Eve-Realm") }
  fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
  assert(QM.players["Eve-Realm"], "readable result still read")
  env.issecretvalue = nil
end

print("GROUP FINDER TESTS PASSED")

-- Class, level and role come from the leader's Group Finder info.
env.C_LFGList.GetSearchResultLeaderInfo = function(id)
  return ({ { classFilename = "PALADIN", level = 60, assignedRole = "HEALER" },
            { classFilename = "ROGUE", level = 58, assignedRole = "DAMAGER" } })[id]
end
results = { solo("Ivy-Realm"), { leaderName = "Jon-Realm", name = "wsg q", comment = "", numMembers = 3, activityIDs = { 1 } } }
fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
local ivy = QM.players["Ivy-Realm"]
assert(ivy and ivy.class == "PALADIN" and ivy.level == 60 and ivy.role == "HEAL", "player class/level/role")
assert(QM.listings["lfg:Jon-Realm"].class == "ROGUE", "group leader class")
env.CLASS_ICON_TCOORDS = { PALADIN = { 0, 0.25, 0.5, 0.75 } }
assert(QM:ClassLabel("PALADIN", "Ivy"):find("UI%-CharacterCreate%-Classes:14:14:0:0:256:256:0:64:128:192|t"), "icon")
assert(QM:ClassLabel(nil, "Ivy") == "Ivy", "unknown class: plain name")
print("GROUP FINDER CLASS TESTS PASSED")
