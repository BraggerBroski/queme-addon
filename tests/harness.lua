-- Simulates several WoW clients running Que Me against a shared message bus.
local ROOT = arg[1] or "."
local clock = 1766100000   -- fake server time
local timers = {}
local bus = {}            -- pending deliveries
local clients = {}

local function band(a, b) local r, bitv = 0, 1; while a > 0 and b > 0 do if a % 2 == 1 and b % 2 == 1 then r = r + bitv end; a, b, bitv = math.floor(a/2), math.floor(b/2), bitv*2 end; return r end
local function bor(a, b) local r, bitv = 0, 1; while a > 0 or b > 0 do if a % 2 == 1 or b % 2 == 1 then r = r + bitv end; a, b, bitv = math.floor(a/2), math.floor(b/2), bitv*2 end; return r end
local function bxor(a, b) local r, bitv = 0, 1; while a > 0 or b > 0 do if a % 2 ~= b % 2 then r = r + bitv end; a, b, bitv = math.floor(a/2), math.floor(b/2), bitv*2 end; return r end

-- forever: nil, or { surname = "...", style = "unitname" | "fullname" } to act like a
-- WoW Forever client ("unitname": UnitName gives the surname; "fullname": only
-- UnitFullName and GetUnitName do, and there is no realm).
local function newClient(name, realm, level, class, forever)
  local surname = forever and forever.surname
  local env = setmetatable({}, { __index = _G })
  local c = { name = name, realm = realm, env = env, frames = {}, prints = {}, allowedErrors = 0 }
  local function frameObj()
    local f = { events = {}, scripts = {} }
    local mt = { __index = function(t, k) if type(k) == "string" and #k > 2 and k:match("^%u%l") then return function() end end end }
    f.RegisterEvent = function(self, e) self.events[e] = true end
    f.SetScript = function(self, k, fn) self.scripts[k] = fn end
    f.HookScript = f.SetScript
    f.CreateFontString = function() return setmetatable({}, mt) end
    f.CreateTexture = f.CreateFontString
    f.HasScript = function() return false end
    setmetatable(f, mt)
    table.insert(c.frames, f)
    return f
  end
  env.CreateFrame = function() return frameObj() end
  env.C_Timer = {
    After = function(d, fn) table.insert(timers, { t = clock + d, fn = fn, c = c }) end,
    NewTicker = function(d, fn) local tk = { d = d, fn = fn, c = c }; tk.t = clock + d; tk.ticker = true; table.insert(timers, tk); return tk end,
  }
  env.bit = { band = band, bor = bor, bxor = bxor }
  local style = forever and forever.style
  env.UnitName = function(u) if u == "player" then if style == "unitname" then return name, surname end return name end end
  env.UnitFullName = function() if surname then return name, surname end return name, realm end
  env.GetUnitName = function(u) if u == "player" then return surname and (name .. " " .. surname) or name end end
  env.GetBuildInfo = function() return "1.0", "1", "", style == "fullname" and 16001 or 11509 end
  env.UnitClass = function() return class, class end
  env.UnitLevel = function() return level end
  env.UnitRace = function() return "Dwarf", "Dwarf", 3 end
  env.UnitSex = function() return 2 end
  env.UnitFactionGroup = function() return "Alliance" end
  env.GetNormalizedRealmName = function() if style == "fullname" then return nil end return realm end
  env.GetRealmName = env.GetNormalizedRealmName
  env.Ambiguate = function(n) return (n:gsub("%-.*$", "")) end
  env.time = function() return clock end
  env.GetServerTime = function() return clock end
  env.date = os.date
  env.strjoin = function(sep, ...) return table.concat({ ... }, sep) end
  env.tostringall = function(...) local t = { ... }; for i = 1, select("#", ...) do t[i] = tostring(t[i]) end; return unpack(t, 1, select("#", ...)) end
  env.wipe = function(t) for k in pairs(t) do t[k] = nil end; return t end
  env.CopyTable = function(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and env.CopyTable(v) or v end; return o end
  env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(c.prints, m) end }
  env.GetChannelName = function() return 5 end
  env.IsInGuild = function() return false end
  env.IsInGroup = function() return false end
  env.GetNumGroupMembers = function() return 0 end
  env.tinsert = table.insert
  env.UISpecialFrames = {}
  env.SlashCmdList = {}
  env.GameTooltip = frameObj()
  env.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() end,
    SendAddonMessage = function(prefix, msg, chatType, target)
      assert(#msg <= 255, "message too long: " .. #msg .. " " .. msg)
      table.insert(bus, { from = c, prefix = prefix, msg = msg, chatType = chatType, target = target })
      return true
    end,
  }
  c.sent = {}
  env.SendChatMessage = function(msg, chatType, _, target)
    assert(#msg <= 255, "chat message too long: " .. #msg)
    table.insert(c.sent, { msg = msg, chatType = chatType, target = target })
  end
  env.GetInstanceInfo = function() return c.instName, c.instType, 0, "", 0, 0, false, c.instID end
  env.GetBattlefieldWinner = function() return c.winner end
  env.GetNumBattlefieldScores = function() return c.score and #c.score or 0 end
  env.C_PvP = { GetScoreInfo = function(i) return c.score and c.score[i] end }
  env.RequestBattlefieldScoreData = function() end
  env.GetBattlefieldStatus = function() return "none" end
  env.GetInventoryItemLink = function(unit, slot) if unit == "player" and c.gear then return c.gear[slot] end end
  env.UnitExists = function() return false end
  env.UnitIsPlayer = function() return false end
  env.UnitIsEnemy = function() return false end
  env.UnitIsUnit = function() return false end
  env.InCombatLockdown = function() return false end
  env.GetTime = function() return clock end
  env.QueMeDB = nil
  local ns = {}
  for _, file in ipairs({ "Keywords.lua", "Core.lua", "Style.lua", "Comm.lua", "Spec.lua", "Stats.lua", "Sync.lua", "Gear.lua", "Achievements.lua", "History.lua", "Profile.lua", "Group.lua", "Scanner.lua", "Share.lua", "BGTimers.lua", "Premade.lua", "Enemies.lua", "BGSetup.lua", "Honor.lua" }) do
    local chunk = assert(loadfile(ROOT .. "/" .. file))
    setfenv(chunk, env)
    chunk("QueMe", ns)
  end
  c.QM = ns.QM
  c.ns = ns
  ns.QM.InitUI = nil
  ns.QM.Changed = function() end
  -- fire ADDON_LOADED
  for _, f in ipairs(c.frames) do
    if f.events.ADDON_LOADED and f.scripts.OnEvent then f.scripts.OnEvent(f, "ADDON_LOADED", "QueMe") end
  end
  ns.QM.channelWorks = true
  clients[#clients + 1] = c
  return c
end

local function deliver()
  while #bus > 0 do
    local m = table.remove(bus, 1)
    for _, c in ipairs(clients) do
      local to = (m.chatType == "WHISPER") and (m.target == c.name or m.target == c.name .. "-" .. c.realm) or (m.chatType ~= "WHISPER")
      if to and c.online ~= false then
        for _, f in ipairs(c.frames) do
          if f.events.CHAT_MSG_ADDON and f.scripts.OnEvent then
            f.scripts.OnEvent(f, "CHAT_MSG_ADDON", m.prefix, m.msg, m.chatType, m.from.name .. "-" .. m.from.realm)
          end
        end
      end
    end
  end
end

local function advance(sec)
  local target = clock + sec
  while true do
    table.sort(timers, function(a, b) return a.t < b.t end)
    local tm = timers[1]
    if not tm or tm.t > target then break end
    clock = tm.t
    if tm.ticker then tm.t = clock + tm.d else table.remove(timers, 1) end
    if tm.c.online ~= false then tm.fn() end
    deliver()
  end
  clock = target
  deliver()
  -- Que Me catches errors in its handlers and keeps going; a test must not.
  for _, c in ipairs(clients) do
    local errs = c.QM and c.QM.errors
    if errs and #errs > c.allowedErrors then
      local e = errs[#errs]
      error(c.name .. ": Que Me caught an error in " .. e.label .. ": " .. e.msg, 0)
    end
  end
end

return { newClient = newClient, advance = advance, clients = clients, now = function() return clock end, setClock = function(t) clock = t end }
