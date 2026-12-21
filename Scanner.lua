-- Que Me: reads the Group Finder and public chat for battleground queue posts,
-- in every client language. The Group Finder and chat channels are realm-wide,
-- so posts from every layer show up.
local _, ns = ...
local QM = ns.QM
local band, bor = bit.band, bit.bor

------------------------------------------------------------------------
-- Text matching
------------------------------------------------------------------------
local function stripLinks(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("{.-}", " ")
    return text
end


-- string.lower only handles A-Z, so also lower-case Cyrillic (Russian clients).
local function lowerText(s)
    s = s:lower()
    s = s:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end) -- А-П
    s = s:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end) -- Р-Я
    s = s:gsub("\208\129", "\209\145") -- Ё
    return s
end
QM.LowerText = lowerText

-- True when the bytes at i are a word edge: start/end, space, punctuation or digit.
local function edge(text, i)
    if i < 1 or i > #text then return true end
    local b = text:byte(i)
    return b < 128 and not string.char(b):find("%a")
end

-- Short codes must stand alone as a word ("ab" will not match "about", "вс" will
-- not match "встанет"). Chinese and Korean have no spaces, so CJK words match anywhere.
local function hasWord(text, word)
    word = lowerText(word)
    local cjk = word:byte(1) and word:byte(1) >= 0xE0
    if cjk then return text:find(word, 1, true) ~= nil end
    if #word <= 8 then
        local start = 1
        while true do
            local i, j = text:find(word, start, true)
            if not i then return false end
            if edge(text, i - 1) and edge(text, j + 1) then return true end
            start = i + 1
        end
    end
    return text:find(word, 1, true) ~= nil
end

local function hasAny(text, list)
    for _, w in ipairs(list) do
        if hasWord(text, w) then return true end
    end
    return false
end

-- Returns: bgMask (0 = none found), mentionsBG (bool)
function QM:DetectBGs(text)
    if not text or text == "" then return 0, false end
    local lower = lowerText(stripLinks(text))
    local mask = 0
    for _, bg in ipairs(ns.BGS) do
        local words = ns.BG_WORDS[bg.key]
        if words and (hasAny(lower, words.long) or hasAny(lower, words.short)) then
            mask = bor(mask, bg.bit)
        end
    end
    local any = mask ~= 0 or hasAny(lower, ns.ANY_BG_WORDS.short) or hasAny(lower, ns.ANY_BG_WORDS.long)
    return mask, any, lower
end

-- "queuer" = offering to queue others, "seeker" = wants a queue, nil = unclear.
function QM:DetectIntent(lower)
    -- Que Me's own "Post to LFG" text names the addon, which would look like "que me".
    if lower:find("with the que me addon", 1, true) then return "queuer" end
    if hasAny(lower, ns.SEEKER_WORDS) then return "seeker" end
    if hasAny(lower, ns.QUEUER_WORDS) then return "queuer" end
    if hasWord(lower, "q") or hasWord(lower, "queue") or hasWord(lower, "que") then return "queuer" end
    return nil
end

local function tipFrom(lower)
    local g = lower:match("(%d+)%s*g%f[%W]") or lower:match("tip%D*(%d+)")
    return tonumber(g) or 0
end

------------------------------------------------------------------------
-- Chat
------------------------------------------------------------------------
-- Only real players: chat from anything else (pets, NPCs) has another GUID type.
-- (WoW Forever names have a space between first name and surname.)
function QM:IsPlayerSender(sender, guid)
    if not sender or sender == "" then return false end
    if guid and guid ~= "" and not guid:find("^Player%-") then return false end
    return true
end

function QM:OnChat(msg, sender, channelName, guid)
    if not self.db or not self.db.scanChat or not msg or not sender then return end
    if not self:IsPlayerSender(sender, guid) then return end
    if self:IsMe(self:FullName(sender)) then return end
    local mask, any, lower = self:DetectBGs(msg)
    if not any then return end
    local intent = self:DetectIntent(lower)
    if not intent then return end
    local full = self:FullName(sender)
    local key = "chat:" .. full
    -- People who post a queue offer go in the queuer list. People asking for a queue
    -- go in the player list, so a queuer can whisper or invite them.
    if intent == "queuer" then
        if self.listings["addon:" .. full] then return end -- already have their addon listing
        local old = self.listings[key]
        self.listings[key] = {
            since = old and old.since or time(),
            source = "chat", name = full, bgs = mask, bracket = nil, max = nil, cur = nil,
            tip = tipFrom(lower), note = stripLinks(msg):sub(1, 120), channel = channelName, time = time(),
        }
    else
        local p = self.players[full]
        if not p or (p.source == "chat" and p.status == "chat") then
            self.players[full] = {
                since = p and p.since or time(), inviteNote = p and p.inviteNote,
                name = full, source = "chat", bgs = mask, role = (lower:find("heal") or lower:find("хил") or lower:find("heil") or lower:find("soin") or lower:find("cura")) and "HEAL" or "?",
                note = stripLinks(msg):sub(1, 120), status = "chat", time = time(),
            }
        end
    end
    self:Changed()
end

------------------------------------------------------------------------
-- Group Finder (LFG tool)
------------------------------------------------------------------------
QM.SCAN_TIMEOUT = 6

-- Group Finder tables can come back with fields the game hides from addons
-- ("secret" values: name, leader, comment, isDelisted...). Copy only what
-- can be read; hidden fields read as missing, so the result is skipped.
local function readable(t, depth)
    if QM.IsSecret(t) or type(t) ~= "table" then return nil end
    local out = {}
    for k, v in pairs(t) do
        if not QM.IsSecret(k) and not QM.IsSecret(v) then
            if type(v) == "table" then
                if (depth or 0) < 2 then out[k] = readable(v, (depth or 0) + 1) end
            else
                out[k] = v
            end
        end
    end
    return out
end
QM.ReadableTable = readable

local function resultInfo(id)
    local ok, info = pcall(C_LFGList.GetSearchResultInfo, id)
    if ok then return readable(info) end
end

local function lfgAvailable()
    return C_LFGList and C_LFGList.GetSearchResults and C_LFGList.GetSearchResultInfo
end

local function categoryName(id)
    if C_LFGList.GetLfgCategoryInfo then
        local ok, info = pcall(C_LFGList.GetLfgCategoryInfo, id)
        info = ok and readable(info)
        if info and info.name then return info.name end
    end
    if C_LFGList.GetCategoryInfo then
        local ok, name = pcall(C_LFGList.GetCategoryInfo, id)
        if ok and type(name) == "string" then return name end
        if ok and type(name) == "table" then return name.name end
    end
end

function QM:FindPvPCategory()
    if self.pvpCategory then return self.pvpCategory end
    if not (C_LFGList and C_LFGList.GetAvailableCategories) then return end
    local ok, cats = pcall(C_LFGList.GetAvailableCategories)
    if not ok or type(cats) ~= "table" or #cats == 0 then
        -- Categories only arrive after the game is asked for them, which the
        -- Group Finder window normally does when it opens. Use the one found
        -- last session meanwhile.
        if C_LFGList.RequestAvailableActivities and not self.requestedActivities then
            self.requestedActivities = true
            pcall(C_LFGList.RequestAvailableActivities)
        end
        return self.db and self.db.pvpCategory
    end
    for _, id in ipairs(cats) do
        local name = categoryName(id)
        if name and hasAny(lowerText(name), ns.PVP_CATEGORY_WORDS) then
            self.pvpCategory = id
            if self.db then self.db.pvpCategory = id end
            return id
        end
    end
end

-- Every language the client knows about, so listings in any language are returned.
function QM:AllLanguagesFilter()
    local langs = {}
    if C_LFGList and C_LFGList.GetAvailableLanguageSearchFilter then
        local ok, list = pcall(C_LFGList.GetAvailableLanguageSearchFilter)
        if ok and type(list) == "table" then
            for k, v in pairs(list) do
                if type(v) == "string" then langs[v] = true elseif v == true then langs[k] = true end
            end
        end
    end
    for _, code in ipairs(ns.CLIENT_LANGUAGES) do langs[code] = true end
    return langs
end

function QM:ApplyAllLanguages()
    if self.db.allLanguages and C_LFGList and C_LFGList.SaveLanguageSearchFilter then
        pcall(C_LFGList.SaveLanguageSearchFilter, self:AllLanguagesFilter())
    end
end

-- Runs from a button click. Search may need a hardware event on some clients.
function QM:ScanGroupFinder(quiet)
    if not lfgAvailable() or not C_LFGList.Search then
        if not quiet then self:Print("The Group Finder can't be read on this client. Chat and addon listings still work.") end
        return
    end
    self:ApplyAllLanguages()
    local cat = self:FindPvPCategory()
    if not cat then
        if quiet then return end
        self:Print("No battleground category found in the Group Finder. Open it and search any category; Que Me will pick up BG posts from the results.")
        return
    end
    -- On WoW Forever a click allows only one protected call, and Search is
    -- protected. A failed first try (wrong arguments) uses that one call up and
    -- the next try is blocked, so make exactly one call, in the form the client
    -- accepts: the category alone. The saved language filter (all languages,
    -- set above) applies to it. Callers must search before anything else
    -- protected in the same click, such as sending to the channel.
    if self.handlerDepth > 0 or not self:ClaimProtected() then
        -- Not a click (an event or timer), or something else protected already
        -- ran in this click: the game would block it.
        self.searchBlocked = time()
        return
    end
    self.searchBlocked = nil
    local ok = pcall(C_LFGList.Search, cat)
    if ok then
        self.lastScan = time()
        self.scanPending = true
        self.scanQuiet = quiet
        if not quiet then self:Print("Searching the Group Finder (all languages)...") end
        local token = self.lastScan
        C_Timer.After(QM.SCAN_TIMEOUT, function()
            if QM.scanPending and QM.lastScan == token then
                QM.scanPending = false
                if QM.scanQuiet then return end
                QM:Print("The Group Finder didn't answer within " .. QM.SCAN_TIMEOUT .. " seconds. Try again, or open the Group Finder and press Search there.")
            end
        end)
    elseif not quiet then
        self:Print("The Group Finder search was refused. Open the Group Finder and press Search; Que Me reads its results.")
    end
end

local function resultActivityText(info)
    local ids = info.activityIDs or (info.activityID and { info.activityID }) or {}
    local out = {}
    for _, id in ipairs(ids) do
        if C_LFGList.GetActivityInfoTable then
            local ok, a = pcall(C_LFGList.GetActivityInfoTable, id)
            a = ok and readable(a)
            if a then out[#out + 1] = a.fullName or a.shortName or "" end
        end
    end
    return table.concat(out, " "), ids
end

-- The leader's class, level and role from a Group Finder result. The call
-- differs between clients, so try each known form.
local ROLE_FROM_LFG = { HEALER = "HEAL", DAMAGER = "DPS", TANK = "DPS" }
local function leaderInfo(id)
    local L = C_LFGList
    local ok, t
    if L.GetSearchResultLeaderInfo then ok, t = pcall(L.GetSearchResultLeaderInfo, id) end
    if not (ok and type(t) == "table") and L.GetSearchResultPlayerInfo then ok, t = pcall(L.GetSearchResultPlayerInfo, id, 1) end
    t = ok and readable(t)
    if t then
        local role = ROLE_FROM_LFG[t.assignedRole or ""]
        if t.lfgRoles then
            if t.lfgRoles.healer and not t.lfgRoles.dps and not t.lfgRoles.tank then role = "HEAL"
            elseif not t.lfgRoles.healer and (t.lfgRoles.dps or t.lfgRoles.tank) then role = "DPS" end
        end
        return t.classFilename, t.level, role
    end
    if L.GetSearchResultMemberInfo then
        local ok2, role, classFile = pcall(L.GetSearchResultMemberInfo, id, 1)
        if ok2 then return QM.Plain(classFile), nil, ROLE_FROM_LFG[QM.Plain(role) or ""] end
    end
end

-- Drop Group Finder entries that are no longer listed. `keep` is the set of
-- leader names still listed; entries not in it go. A player I already invited
-- (or who joined) stays: they are past the Group Finder now.
function QM:PruneGroupFinder(keep)
    local changed = false
    for key, e in pairs(self.listings) do
        if e.source == "lfg" and not keep[e.name] then self.listings[key] = nil; changed = true end
    end
    for key, p in pairs(self.players) do
        if p.source == "lfg" and p.status == "lfg" and not keep[p.name] then self.players[key] = nil; changed = true end
    end
    return changed
end

-- Read whatever the Group Finder last returned (our search or the user's own).
-- `fresh` is true after a new search came back, false when the game only
-- updated results it already had (someone delisted, a member joined...).
function QM:ReadGroupFinderResults(fresh)
    if not lfgAvailable() then return end
    local fromOurScan = self.scanPending
    self.scanPending = false
    local ok, count, results = pcall(C_LFGList.GetSearchResults)
    if not ok then return end
    if type(count) == "table" then results = count end
    if type(results) ~= "table" then return end
    local pvpCat = self:FindPvPCategory()
    local found = 0
    local listed = {}        -- leaders still listed in these results
    local bgSearch = fromOurScan
    local changed = false
    local now = time()
    self.lfgSeen = self.lfgSeen or {}   -- leader -> when a new search last showed them
    for name, t in pairs(self.lfgSeen) do
        if now - t > self.EXTERNAL_TTL then self.lfgSeen[name] = nil end
    end
    for _, id in ipairs(results) do
        local info = resultInfo(id)
        local ok2 = info ~= nil
        if ok2 and info.leaderName and not info.isDelisted then
            listed[self:FullName(info.leaderName)] = true
        end
        if ok2 and not info.isDelisted and info.leaderName then
            local actText = resultActivityText(info)
            local text = table.concat({ info.name or "", info.comment or "", actText }, " ")
            local mask, any, lower = self:DetectBGs(text)
            local inPvPCat = false
            if pvpCat and info.activityIDs and C_LFGList.GetActivityInfoTable then
                for _, aid in ipairs(info.activityIDs) do
                    local ok3, a = pcall(C_LFGList.GetActivityInfoTable, aid)
                    a = ok3 and readable(a)
                    if a and a.categoryID == pvpCat then inPvPCat = true end
                end
            end
            if inPvPCat then bgSearch = true end
            if any or inPvPCat then
                local full = self:FullName(info.leaderName)
                -- Only a new search proves a post is still up. Updates to old
                -- results keep the time it was last seen, so it can age out.
                if fresh then self.lfgSeen[full] = now end
                local seenAt = self.lfgSeen[full] or 0   -- never in a new search: skip
                local members = info.numMembers or 1
                local class, level, role = leaderInfo(id)
                local intent = self:DetectIntent(lower or "")
                -- A group (2+), or a post that offers to queue, is a queuer listing.
                -- A solo "need a queue" post is a player looking for a queuer.
                local queuer = members > 1 or intent == "queuer"
                local ttl = queuer and self.EXTERNAL_TTL or self.SEEK_TTL
                if now - seenAt > ttl then
                    -- Not in a new search for too long: it expired, don't bring it back.
                elseif queuer and not self.listings["addon:" .. full] and not self:IsMe(full) then
                    local old = self.listings["lfg:" .. full]
                    self.listings["lfg:" .. full] = {
                        since = old and old.since or seenAt,
                        source = "lfg", name = full, bgs = mask, cur = members, max = nil, class = class, level = level,
                        tip = tipFrom(lower or ""), note = ((info.name or "") .. " " .. (info.comment or "")):sub(1, 120),
                        time = seenAt,
                    }
                    found = found + 1
                elseif not self:IsMe(full) then
                    local p = self.players[full]
                    if not p or (p.source == "lfg" and p.status == "lfg") then
                        self.players[full] = {
                            since = p and p.since or seenAt,
                            name = full, source = "lfg", bgs = mask, role = role or "?", status = "lfg",
                            class = class, level = level, inviteNote = p and p.inviteNote,
                            note = ((info.name or "") .. " " .. (info.comment or "")):sub(1, 120), time = seenAt,
                        }
                        found = found + 1
                    end
                end
            end
        end
    end
    -- A fresh battleground search is the whole list: anyone missing from it has
    -- delisted. A search of another category (dungeons, say) says nothing about
    -- BG posts, so those only lose the entries the game marked delisted.
    if fresh and bgSearch then
        changed = self:PruneGroupFinder(listed) or changed
    else
        local gone = {}
        for _, id in ipairs(results) do
            local info = resultInfo(id)
            if info and info.isDelisted and info.leaderName then
                gone[self:FullName(info.leaderName)] = true
            end
        end
        if next(gone) then
            local keep = setmetatable({}, { __index = function(_, k) return not gone[k] end })
            changed = self:PruneGroupFinder(keep) or changed
        end
    end
    if found > 0 or changed then self:Changed() end
    if fresh then self.lfgCheckedAt = now end
    if fromOurScan and not self.scanQuiet then
        self:Print(found > 0 and ("Group Finder: " .. found .. " battleground listing(s) found.")
            or "Group Finder: no battleground listings right now.")
    end
end

function QM:InitScanner()
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_CHANNEL")
    f:RegisterEvent("CHAT_MSG_SAY")
    f:RegisterEvent("CHAT_MSG_YELL")
    f:RegisterEvent("CHAT_MSG_WHISPER")
    f:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    f:RegisterEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    pcall(f.RegisterEvent, f, "LFG_LIST_SEARCH_FAILED")
    pcall(f.RegisterEvent, f, "LFG_LIST_AVAILABILITY_UPDATE")
    pcall(f.RegisterEvent, f, "ADDON_ACTION_BLOCKED")
    f:SetScript("OnEvent", QM.Safe("chat and Group Finder", function(_, event, ...)
        if event == "LFG_LIST_AVAILABILITY_UPDATE" then
            QM.pvpCategory = nil
            QM:FindPvPCategory()
            return
        elseif event == "LFG_LIST_SEARCH_FAILED" then
            QM.scanPending = false
            QM.searchFailedAt = time()
            QM:Changed()
            return
        elseif event == "ADDON_ACTION_BLOCKED" then
            local addon, fn = ...
            if addon == "QueMe" and type(fn) == "string" and fn:find("Search") then
                QM.scanPending = false
                QM.searchBlocked = time()
                QM:Changed()
            end
            return
        end
        if event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" or event == "LFG_LIST_SEARCH_RESULT_UPDATED" then
            if QM.db.scanGroupFinder then
                if event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then QM.lfgFresh = true end
                -- Coalesce bursts of updates.
                if not QM.lfgPending then
                    QM.lfgPending = true
                    QM.After(0.5, "Group Finder", function()
                        local fresh = QM.lfgFresh
                        QM.lfgPending, QM.lfgFresh = false, false
                        QM:ReadGroupFinderResults(fresh)
                    end)
                end
            end
            return
        end
        local msg, sender, _, _, _, _, _, _, baseName, _, _, guid = ...
        local P = QM.Plain
        msg, sender, baseName, guid = P(msg), P(sender), P(baseName), P(guid)
        if type(msg) ~= "string" or type(sender) ~= "string" then return end
        if event == "CHAT_MSG_CHANNEL" and type(baseName) == "string" and baseName:lower() == QM.CHANNEL:lower() then return end
        QM:OnChat(msg, sender, baseName or event, guid)
    end))
    C_Timer.After(5, function()
        QM:ApplyAllLanguages()
        QM:FindPvPCategory()   -- asks the game for categories if it has none yet
    end)
end
