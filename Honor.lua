-- Que Me: honor, battleground reputation and marks. Your honor against the cap, what you've
-- gained since logging in and per hour, honorable kills, and how many marks of
-- each battleground you hold.
local _, ns = ...
local QM = ns.QM
local P = QM.Plain

QM.HONOR_CAP = 25000            -- Forever's honor cap (raised from 15,000 in October 2026)
QM.MARKS = {
    { key = "WSG", item = 20558, icon = "Interface\\Icons\\INV_Misc_Rune_07" },
    { key = "AB", item = 20559, icon = "Interface\\Icons\\INV_Jewelry_Amulet_07" },
    { key = "DI", item = 274895, icon = "Interface\\Icons\\INV_Misc_Rune_09" },
    { key = "AV", item = 20560, icon = "Interface\\Icons\\INV_Jewelry_Necklace_21" },
}

-- 12345 -> "12,345"
function QM:Commas(n)
    local s = tostring(math.floor((tonumber(n) or 0) + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""):gsub("^%-,", "-"))
end

-- The honor currency: found by the game's own word for it (works in every
-- language), else the older honor calls.
local honorIndex
function QM:ReadHonor()
    local C = C_CurrencyInfo
    if C and C.GetCurrencyListSize and C.GetCurrencyListInfo then
        local want = {}
        for _, w in ipairs({ HONOR, HONOR_POINTS, PVP_HONOR, "Honor" }) do
            if type(w) == "string" and w ~= "" then want[w:lower()] = true end
        end
        local function check(i)
            local info = C.GetCurrencyListInfo(i)
            local name = info and P(info.name)
            if type(name) == "string" and not info.isHeader and want[name:lower()] then
                return tonumber(P(info.quantity)), tonumber(P(info.maxQuantity)), info.iconFileID
            end
        end
        if honorIndex then
            local q, m, icon = check(honorIndex)
            if q then return q, m, icon end
        end
        for i = 1, (C.GetCurrencyListSize() or 0) do
            local q, m, icon = check(i)
            if q then honorIndex = i; return q, m, icon end
        end
    end
    if GetHonorCurrency then
        local h = tonumber(P(GetHonorCurrency()))
        if h then return h end
    end
    if C and C.GetCurrencyInfo then
        for _, id in ipairs({ 1901, 1792 }) do
            local info = C.GetCurrencyInfo(id)
            if info and P(info.name) and P(info.name) ~= "" and (P(info.quantity) or 0) > 0 then
                return tonumber(P(info.quantity)), tonumber(P(info.maxQuantity)), info.iconFileID
            end
        end
    end
    return nil
end

-- Honor gained since login, counting only increases (spending doesn't undo it).
local session = { gained = 0 }
QM.honorSession = session

-- Honor gained in the current battleground. It keeps counting for a little
-- while after you leave, because the end-of-match bonus can arrive late.
local BG_GRACE = 90
local run                       -- { gained, entry, closeAt, rep, repBy, repBase, repCloseAt }

local function inBG()
    local _, instanceType = GetInstanceInfo()
    return instanceType == "pvp"
end

local function addToRun(n)
    if not run then return end
    run.gained = run.gained + n
    if run.entry then run.entry.honor = math.max(run.entry.scoreHonor or 0, run.gained) end
end

-- Reputation gained in the current battleground. Every faction's standing is
-- noted on the way in and compared as it changes, so no faction list is needed
-- and it works in every language. Standing lost is ignored. The window after
-- leaving is short: turning in marks at the battlemaster also gives reputation.
local REP_GRACE = 10
local MAX_FACTION_ID = 5000

local function readFaction(id)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local d = C_Reputation.GetFactionDataByID(id)
        if not d then return nil end
        return tonumber(P(d.currentStanding)), P(d.name)
    elseif GetFactionInfoByID then
        local name, _, _, _, _, value = GetFactionInfoByID(id)
        return tonumber(P(value)), P(name)
    end
end

local function startRep()
    local base, any = {}, false
    for id = 1, MAX_FACTION_ID do
        local v = readFaction(id)
        if v then base[id] = v; any = true end
    end
    if any then run.repBase, run.rep, run.repBy = base, 0, {} end   -- otherwise the game isn't telling
end

local function repToEntry()
    if run.entry and run.rep then run.entry.rep, run.entry.repBy = run.rep, run.repBy end
end

-- id: the faction the game says changed, when it says.
function QM:UpdateRep(id, now)
    if not run or not run.repBase then return end
    if run.repCloseAt and (now or time()) > run.repCloseAt then return end
    local base = run.repBase
    id = tonumber(P(id))
    -- Not there on the way in: a faction met for the first time, starting from 0.
    if id and id <= MAX_FACTION_ID and base[id] == nil then base[id] = 0 end
    for fid, was in pairs(base) do
        local v, name = readFaction(fid)
        if v and v ~= was then
            base[fid] = v
            if v > was then
                name = name or "?"
                run.rep = run.rep + (v - was)
                run.repBy[name] = (run.repBy[name] or 0) + (v - was)
            end
        end
    end
    repToEntry()
end

-- History made an entry for this battleground: honor and reputation gained so
-- far go on it.
function QM:LinkHonorToHistory(e)
    if not run or run.entry then return end
    run.entry = e
    e.scoreHonor = e.honor
    addToRun(0)
    repToEntry()
end

function QM:HonorEnteredWorld(now)
    now = now or time()
    if inBG() then
        if not run or run.closeAt then run = { gained = 0 }; startRep() end
    elseif run and not run.closeAt then
        run.closeAt = now + BG_GRACE
        run.repCloseAt = now + REP_GRACE
    end
end

function QM:CurrentBGHonor() return run and run.gained end

function QM:UpdateHonor(now)
    now = now or time()
    local h = self:ReadHonor()
    if not h then return end
    if session.last == nil then
        session.last, session.start = h, session.start or now
    elseif h > session.last then
        session.gained = session.gained + (h - session.last)
        if run and run.closeAt and now > run.closeAt then run = nil end
        addToRun(h - session.last)
    end
    session.last = h
    session.start = session.start or now
end

-- Everything the General tab shows.
function QM:HonorInfo(now)
    now = now or time()
    local h, max, icon = self:ReadHonor()
    local out = { honor = h, max = (max and max > 0) and max or self.HONOR_CAP, icon = icon, gained = session.gained }
    local hours = session.start and (now - session.start) / 3600 or 0
    out.perHour = hours >= 5 / 60 and math.floor(session.gained / hours + 0.5) or nil
    out.minutes = math.floor(hours * 60)
    if GetPVPSessionStats then
        local ok, hk = pcall(GetPVPSessionStats)
        out.hkToday = ok and tonumber(P(hk)) or nil
    end
    if GetPVPLifetimeStats then
        local ok, hk = pcall(GetPVPLifetimeStats)
        out.hkLife = ok and tonumber(P(hk)) or nil
    end
    return out
end

local function itemCount(id)
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not f then return 0 end
    local ok, n = pcall(f, id, true)
    return ok and tonumber(P(n)) or 0
end

local function itemIcon(id)
    local f = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if not f then return nil end
    local ok, icon = pcall(f, id)
    return ok and P(icon) or nil
end

-- Marks held (bags and bank), in battleground order.
function QM:MarkCounts()
    local out = {}
    for _, m in ipairs(self.MARKS) do
        out[#out + 1] = { key = m.key, item = m.item, count = itemCount(m.item), icon = itemIcon(m.item) or m.icon }
    end
    return out
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "CURRENCY_DISPLAY_UPDATE", "HONOR_CURRENCY_UPDATE", "PLAYER_PVP_KILLS_CHANGED", "BAG_UPDATE_DELAYED",
    "UPDATE_FACTION", "FACTION_STANDING_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", QM.Safe("honor", function(_, event, arg1)
    if not QM.db then return end
    if event == "UPDATE_FACTION" or event == "FACTION_STANDING_CHANGED" then
        QM:UpdateRep(event == "FACTION_STANDING_CHANGED" and arg1 or nil)
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        QM:UpdateHonor()            -- honor before entering counts as before the battleground
        QM:HonorEnteredWorld()
    elseif event ~= "BAG_UPDATE_DELAYED" then
        QM:UpdateHonor()
    end
    if QM.ui and QM.ui.tab == "general" and QM.RefreshUI then QM:RefreshUI() end
end))
