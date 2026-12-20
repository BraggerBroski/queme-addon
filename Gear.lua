-- Que Me: equipped gear for profiles.
--
-- Your own gear is read from your character and shared with other Que Me users
-- (message "E" on the stats prefix, see Sync.lua). Players without the addon can
-- still be inspected when they are close by.
local _, ns = ...
local QM = ns.QM

local KEEP_GEAR = 30 * 86400
local SEND_DELAY = 20

-- Inventory slot ids, in the order they are shared.
QM.GEAR_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
QM.GEAR_SLOT_NAMES = {
    [1] = "HeadSlot", [2] = "NeckSlot", [3] = "ShoulderSlot", [4] = "ShirtSlot", [5] = "ChestSlot",
    [6] = "WaistSlot", [7] = "LegsSlot", [8] = "FeetSlot", [9] = "WristSlot", [10] = "HandsSlot",
    [11] = "Finger0Slot", [12] = "Finger1Slot", [13] = "Trinket0Slot", [14] = "Trinket1Slot",
    [15] = "BackSlot", [16] = "MainHandSlot", [17] = "SecondaryHandSlot", [18] = "RangedSlot", [19] = "TabardSlot",
}
-- Shirts and tabards don't count towards average item level.
local COSMETIC = { [4] = true, [19] = true }

------------------------------------------------------------------------
-- Item strings
------------------------------------------------------------------------
-- We keep just what changes how an item looks and reads: item id, enchant and
-- random suffix ("of the Bear"). Stored as "id:enchant:suffix".
function QM:ItemKeyFromLink(link)
    if type(link) ~= "string" then return nil end
    local s = link:match("item:([%-%d:]+)")
    if not s then return nil end
    local f = {}
    for v in (s .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
    local id = tonumber(f[1])
    if not id or id <= 0 then return nil end
    local ench, suffix = tonumber(f[2]) or 0, tonumber(f[7]) or 0
    return id .. ":" .. ench .. ":" .. suffix
end

function QM:ItemKeyParts(key)
    local id, ench, suffix = (key or ""):match("^(%d+):(%-?%d*):?(%-?%d*)$")
    return tonumber(id), tonumber(ench) or 0, tonumber(suffix) or 0
end

-- A link-like string the game accepts for tooltips and chat links.
function QM:ItemStringFromKey(key)
    local id, ench, suffix = self:ItemKeyParts(key)
    if not id then return nil end
    return string.format("item:%d:%d:0:0:0:0:%d:0", id, ench, suffix)
end

local function itemInfo(item)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not fn then return nil end
    return fn(item)
end

-- name, quality, item level, icon (any may be nil until the game has the item cached)
function QM:GearItemInfo(key)
    local str = self:ItemStringFromKey(key)
    if not str then return nil end
    local name, link, quality, ilvl, _, _, _, _, _, icon = itemInfo(str)
    if not icon then
        local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if instant then
            local id = self:ItemKeyParts(key)
            local _, _, _, _, ic = instant(id)
            icon = ic
        end
    end
    return name, quality, ilvl, icon, link or str
end

------------------------------------------------------------------------
-- Encoding for the "E" message: "slot:id:enchant:suffix" with base-36 numbers,
-- empty fields left out, items separated by commas.
------------------------------------------------------------------------
local function sb36(n)
    n = tonumber(n) or 0
    if n == 0 then return "" end
    if n < 0 then return "-" .. QM.b36(-n) end
    return QM.b36(n)
end
local function sn36(s)
    if not s or s == "" then return 0 end
    if s:sub(1, 1) == "-" then return -QM.n36(s:sub(2)) end
    return QM.n36(s)
end

function QM:EncodeGearItem(slot, key)
    local id, ench, suffix = self:ItemKeyParts(key)
    if not id then return nil end
    local s = QM.b36(slot) .. ":" .. QM.b36(id)
    if ench ~= 0 or suffix ~= 0 then s = s .. ":" .. sb36(ench) end
    if suffix ~= 0 then s = s .. ":" .. sb36(suffix) end
    return s
end

function QM:DecodeGearItem(s)
    local p = {}
    for v in (s .. ":"):gmatch("([^:]*):") do p[#p + 1] = v end
    local slot, id = QM.n36(p[1]), QM.n36(p[2])
    if not QM.GEAR_SLOT_NAMES[slot] or id <= 0 then return nil end
    return slot, id .. ":" .. sn36(p[3]) .. ":" .. sn36(p[4])
end

-- Split one gear set into message bodies of at most maxLen characters.
function QM:GearChunks(items, maxLen)
    local chunks, cur = {}, {}
    local len = 0
    for _, slot in ipairs(self.GEAR_SLOTS) do
        local e = items[slot] and self:EncodeGearItem(slot, items[slot])
        if e then
            if len > 0 and len + 1 + #e > maxLen then
                chunks[#chunks + 1] = table.concat(cur, ",")
                cur, len = {}, 0
            end
            cur[#cur + 1] = e
            len = len + (len > 0 and 1 or 0) + #e
        end
    end
    if #cur > 0 or #chunks == 0 then chunks[#chunks + 1] = table.concat(cur, ",") end
    return chunks
end

------------------------------------------------------------------------
-- Stored gear: S.gear[name] = { t = time, src = "addon" | "inspect" | "self", items = { [slot] = key } }
------------------------------------------------------------------------
function QM:GetGear(name)
    if not self.S or not self.S.gear then return nil end
    return self.S.gear[self:FullName(name)]
end

-- Average item level (nil when nothing is known), and how many items it covers.
function QM:GearAverage(gear)
    if not gear or not gear.items then return nil, 0 end
    local sum, n, missing = 0, 0, 0
    for slot, key in pairs(gear.items) do
        if not COSMETIC[slot] then
            local _, _, ilvl = self:GearItemInfo(key)
            if ilvl and ilvl > 0 then sum, n = sum + ilvl, n + 1 else missing = missing + 1 end
        end
    end
    if n == 0 then return nil, 0, missing end
    return sum / n, n, missing
end

function QM:ReadUnitGear(unit)
    if not GetInventoryItemLink then return {} end
    local items = {}
    for slot in pairs(self.GEAR_SLOT_NAMES) do
        local key = self:ItemKeyFromLink(GetInventoryItemLink(unit, slot))
        if key then items[slot] = key end
    end
    return items
end

-- Race id and sex (2 male, 3 female) for drawing the character model.
function QM:UnitLook(unit)
    local race, sex
    if UnitRace then race = select(3, UnitRace(unit)) end
    if UnitSex then sex = UnitSex(unit) end
    return tonumber(race), tonumber(sex)
end

local function sameItems(a, b)
    if not a or not b then return false end
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- Read my own gear. Returns true if it changed since last time.
function QM:CaptureMyGear()
    if not self.S then return false end
    self.S.gear = self.S.gear or {}
    local me = self:FullName(UnitName("player"))
    local items = self:ReadUnitGear("player")
    local race, sex = self:UnitLook("player")
    local old = self.S.gear[me]
    if old and sameItems(old.items, items) then old.race, old.sex = race, sex; return false end
    self.S.gear[me] = { t = self:Now(), src = "self", items = items, race = race, sex = sex }
    return true
end

-- Gear received from another Que Me user. Parts of one set share a timestamp.
function QM:ReceiveGear(sender, ts, part, total, body, race, sex)
    if not self.S then return end
    self.S.gear = self.S.gear or {}
    if ts <= 0 or part < 1 or total < 1 or part > total or total > 4 then return end
    local cur = self.S.gear[sender]
    if cur and (cur.t or 0) > ts then return end           -- we already have newer gear
    if cur and cur.src == "inspect" and (cur.t or 0) >= ts then return end
    if not cur or cur.t ~= ts or cur.src ~= "addon" then
        cur = { t = ts, src = "addon", items = {}, parts = {} }
        self.S.gear[sender] = cur
    end
    if race and race > 0 then cur.race = race end
    if sex and sex > 0 then cur.sex = sex end
    cur.parts = cur.parts or {}
    cur.parts[part] = true
    cur.total = total
    for s in (body or ""):gmatch("[^,]+") do
        local slot, key = self:DecodeGearItem(s)
        if slot then cur.items[slot] = key end
    end
    local done = true
    for i = 1, total do if not cur.parts[i] then done = false end end
    if done then cur.parts, cur.total = nil, nil end
    self:Changed()
end

function QM:PruneGear()
    if not self.S or not self.S.gear then return end
    local now = self:Now()
    local me = self:FullName(UnitName("player"))
    for name, g in pairs(self.S.gear) do
        if name ~= me and now - (g.t or 0) > KEEP_GEAR then self.S.gear[name] = nil end
    end
end

------------------------------------------------------------------------
-- Sharing my gear
------------------------------------------------------------------------
function QM:GearChanged()
    if not self:CaptureMyGear() then return end
    self:Changed()
    if self.gearTimer or not self.statsSyncStarted then return end
    self.gearTimer = true
    C_Timer.After(SEND_DELAY, function()
        QM.gearTimer = nil
        QM:BroadcastGear()
    end)
end

------------------------------------------------------------------------
-- Inspecting players close by (works for players without the addon)
------------------------------------------------------------------------
function QM:UnitForName(name)
    local short = QM:Short(name)
    local units = { "target", "mouseover", "focus" }
    for i = 1, 4 do units[#units + 1] = "party" .. i end
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
    for _, u in ipairs(units) do
        if UnitExists and UnitExists(u) and UnitIsPlayer(u) then
            local n, r = UnitName(u)
            if n and (QM:FullName(r and r ~= "" and (n .. "-" .. r) or n) == QM:FullName(name) or n == short) then
                return u
            end
        end
    end
end

-- Returns a reason string when it can't inspect, or nil when an inspect was sent.
function QM:InspectGear(name)
    if not NotifyInspect then return "Inspecting isn't available." end
    if self:IsMe(name) then self:CaptureMyGear(); self:Changed(); return nil end
    local unit = self:UnitForName(name)
    if not unit then return "Target them, or group with them, to inspect their gear." end
    if InCombatLockdown and InCombatLockdown() then return "Can't inspect in combat." end
    if CanInspect and not CanInspect(unit) then return "Can't inspect " .. self:Short(name) .. " right now." end
    if CheckInteractDistance and not CheckInteractDistance(unit, 1) then return self:Short(name) .. " is too far away to inspect." end
    if InspectFrame and InspectFrame:IsShown() then return "Close the Inspect window first." end
    self.inspecting = { name = self:FullName(name), unit = unit, guid = UnitGUID and UnitGUID(unit), t = GetTime and GetTime() or 0 }
    NotifyInspect(unit)
    return nil
end

local function finishInspect()
    local p = QM.inspecting
    if not p then return end
    local items = QM:ReadUnitGear(p.unit)
    if next(items) then
        QM.S.gear = QM.S.gear or {}
        local race, sex = QM:UnitLook(p.unit)
        QM.S.gear[p.name] = { t = QM:Now(), src = "inspect", items = items, race = race, sex = sex }
    end
    QM.inspecting = nil
    if ClearInspectPlayer and not (InspectFrame and InspectFrame:IsShown()) then ClearInspectPlayer() end
    QM:Changed()
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
function QM:InitGear()
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("INSPECT_READY")
    f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    f:SetScript("OnEvent", function(_, event, arg1)
        if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
            -- Swaps often come in bursts (sets, weapon swaps); read once they settle.
            if QM.gearReadPending then return end
            QM.gearReadPending = true
            C_Timer.After(2, function() QM.gearReadPending = nil; QM:GearChanged() end)
        elseif event == "INSPECT_READY" then
            local p = QM.inspecting
            if p and (not p.guid or p.guid == arg1) then
                -- Links can lag a moment behind the event.
                C_Timer.After(0.5, finishInspect)
            end
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            if QM.gearInfoPending then return end
            QM.gearInfoPending = true
            C_Timer.After(0.3, function() QM.gearInfoPending = nil; if QM.RefreshProfile then QM:RefreshProfile() end end)
        end
    end)
    self:CaptureMyGear()
    self:PruneGear()
end
