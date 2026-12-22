-- Que Me: synced queue. Two groups queue for the same battleground at the same
-- moment, and Que Me tells everyone in both to take the queue or drop it.
--
-- The game doesn't tell addons which battleground instance a queue popped for,
-- so "same battleground" is judged by how close together the two queues popped.
-- Once inside, Que Me looks for the other leader on your team and says so.
--
-- The two party leaders are linked by addon whispers. The one who sent the
-- invite (the host) makes the call, so both groups always get the same answer.
-- Each leader passes it on to their own group with a group addon message.
-- Que Me can't join, enter or leave a queue for anyone: those stay the
-- player's own clicks on the game's buttons.
local _, ns = ...
local QM = ns.QM
local P = {}
QM.Premade = P

P.HEARTBEAT = 20        -- seconds between state refreshes
P.LOST = 50             -- no word for this long: contact lost
P.ASK_TTL = 30          -- how long an unanswered invite waits
P.COUNTDOWN = 5
P.ANSWER_GRACE = 4      -- extra wait for the host's call before giving up on it
P.CHECK_FOR = 60        -- seconds to look for the other group once inside

-- P.link (leaders): { partner, host, bg, me = side, them = side, both, verdict, goAt }
-- P.view (group members): the same shape, as told by their leader.
-- side: { state = "none"|"queued"|"confirm"|"active", popAt, since, size, ready }
-- verdict: { call = "TAKE"|"DROP", why, gap, t }

local function now() return GetTime and GetTime() or time() end

local function inPvP()
    local _, instanceType = GetInstanceInfo()
    return instanceType == "pvp"
end

local function inHomeGroup()
    if not IsInGroup then return false end
    return QM.Yes(IsInGroup(LE_PARTY_CATEGORY_HOME))
end

function P:AmLeader()
    if not inHomeGroup() then return true end
    return UnitIsGroupLeader ~= nil and QM.Yes(UnitIsGroupLeader("player", LE_PARTY_CATEGORY_HOME))
end

local function bgInfo(key)
    for _, bg in ipairs(ns.BGS) do if bg.key == key then return bg end end
end
local function validBG(key) return bgInfo(key) and key or nil end

local STATES = { none = true, queued = true, confirm = true, active = true }
local RANK = { none = 0, queued = 1, confirm = 2, active = 3 }

-- My queue for one battleground. The game names it in the client's language; a
-- name Que Me doesn't know still counts when it's the only queue I have.
function P:ReadState(key)
    if not GetBattlefieldStatus then return "none" end
    local maxId = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or (MAX_BATTLEFIELD_QUEUES or 3)
    local best, unknown, used = "none", nil, 0
    for i = 1, maxId do
        local status, mapName = GetBattlefieldStatus(i)
        status, mapName = QM.Plain(status), QM.Plain(mapName)
        if status and status ~= "none" and RANK[status] then
            used = used + 1
            local mask = QM:DetectBGs(mapName or "")
            if mask == 0 then
                unknown = status
            elseif QM.band(mask, bgInfo(key).bit) ~= 0 and RANK[status] > RANK[best] then
                best = status
            end
        end
    end
    if best == "none" and unknown and used == 1 then best = unknown end
    return best
end

function P:Window() return QM.db.syncWindow or 3 end

local function newSide() return { state = "none" } end

------------------------------------------------------------------------
-- Messages
------------------------------------------------------------------------
local function tell(name, ...) QM:Whisper(name, QM:Encode(...)) end

local function tellGroup(...)
    if inPvP() or not inHomeGroup() then return end
    QM:SendAddon(QM:Encode(...), QM.Yes(IsInRaid and IsInRaid(LE_PARTY_CATEGORY_HOME)) and "RAID" or "PARTY")
end

local function age(side) return side.popAt and math.floor((now() - side.popAt) * 1000 + 0.5) or "" end

function P:SendState()
    local l = self.link
    if not l then return end
    l.sentAt = now()
    tell(l.partner, "PSST", l.bg, l.me.state, age(l.me), l.me.size or 1, l.me.ready and 1 or 0, self:Window())
    self:TellMembers()
end

function P:TellMembers()
    local l = self.link
    if not l then return end
    tellGroup("PSP", l.partner, l.bg, l.me.state, l.them.state)
end

local function sendVerdictToMembers(l)
    local v = l.verdict
    if v then tellGroup("PSPV", l.partner, l.bg, v.call, v.why, v.gap or "") end
end

------------------------------------------------------------------------
-- Linking two leaders
------------------------------------------------------------------------
function P:Say(text)
    self.note = text
    QM:Print(text)
    QM:Changed()
end

function P:Ask(name, redirected)
    name = QM:FullName(name)
    if not name or name == "" then return self:Say("Type the other party leader's name first.") end
    if QM:IsMe(name) then return self:Say("That's you. Type the leader of the other group.") end
    if inPvP() then return self:Say("Link up after this battleground.") end
    if not self:AmLeader() then return self:Say("Only your party leader can link two groups.") end
    if QM:InMyGroup(name) then return self:Say(QM:Short(name) .. " is already in your group. Pick the leader of another group.") end
    if self.link then self:End() end
    local bg = validBG(QM.db.syncBG) or "WSG"
    local ask = { name = name, t = now(), redirected = redirected }
    self.asking = ask
    tell(name, "PSASK", UnitFactionGroup("player"), QM:Bracket(), bg, QM:GroupSize())
    self:Say("Asked " .. QM:Short(name) .. " to sync queues for " .. QM:BGName(bg) .. ".")
    QM.After(self.ASK_TTL, "synced queue", function()
        if P.asking == ask then
            P.asking = nil
            P:Say("No answer from " .. QM:Short(name) .. ". They need to be online with this version of Que Me or newer.")
        end
    end)
end

function P:StartLink(partner, host, bg, size)
    self.asking, self.asked, self.view = nil, nil, nil
    self.link = { partner = partner, host = host, bg = bg, me = newSide(), them = newSide(), heard = now() }
    self.link.them.size = size
    self.link.me.size = QM:GroupSize()
    self.link.me.state = self:ReadState(bg)
    self:Say("Synced with " .. QM:Short(partner) .. "'s group for " .. QM:BGName(bg) .. ".")
    self:SendState()
    self:Update()
end

function P:End(reason, quiet)
    local l = self.link
    if not l then return end
    if not quiet then tell(l.partner, "PSEND") end
    self.link = nil
    tellGroup("PSPEND")
    self:Say(reason or ("Synced queue with " .. QM:Short(l.partner) .. " ended."))
    self:Update()
end

-- The invite popup's answer.
function P:Answer(yes)
    local a = self.asked
    if not a then return end
    self.asked = nil
    if not yes then tell(a.name, "PSNO", "declined"); return QM:Changed() end
    if now() - a.t > self.ASK_TTL then return self:Say("That invite ran out. Ask " .. QM:Short(a.name) .. " to send it again.") end
    if not self:AmLeader() then return self:Say("Only your party leader can link two groups.") end
    if self.link then self:End() end
    tell(a.name, "PSYES", QM:GroupSize())
    self:StartLink(a.name, false, a.bg, a.size)
end

function P:SetBG(key)
    if not validBG(key) then return end
    local l = self.link
    if l and not l.host then return self:Say(QM:Short(l.partner) .. " picks the battleground, since they sent the invite.") end
    if l and (l.me.state ~= "none" or l.them.state ~= "none") then return self:Say("Leave the queue before you change the battleground.") end
    QM.db.syncBG = key
    if l then
        l.bg, l.verdict, l.both = key, nil, nil
        l.me.state = self:ReadState(key)
        tell(l.partner, "PSBG", key)
        self:SendState()
    end
    self:Update()
end

function P:SetReady(on, auto)
    local l = self.link
    if not l or (l.me.ready or false) == on then return end
    if auto and not on and not l.readyAuto then return end   -- ticked by hand: keep it
    l.me.ready, l.readyAuto = on, on and auto or nil
    self:SendState()
    self:Update()
end

function P:Go()
    local l = self.link
    if not l then return end
    if not (l.me.ready and l.them.ready) then return self:Say("Both leaders need to be ready first.") end
    if l.me.state ~= "none" or l.them.state ~= "none" then return self:Say("A group is already in the queue. Both groups need to leave it first.") end
    tell(l.partner, "PSGO", self.COUNTDOWN)
    self:Countdown(self.COUNTDOWN)
end

function P:Countdown(sec)
    local l = self.link
    l.goAt = now() + sec
    l.verdict = nil
    QM:Notify("Synced queue in " .. sec .. " seconds. Have the battlemaster window open.")
    for i = 0, sec do
        QM.After(sec - i, "synced queue", function()
            if P.link ~= l then return end
            if i == 0 then QM:Notify("QUEUE NOW! Press Join as Group for " .. QM:BGName(l.bg) .. ".") end
            P:Update()
        end)
    end
    QM.After(sec + 8, "synced queue", function() P:Update() end)
    self:Update()
end

------------------------------------------------------------------------
-- The call
------------------------------------------------------------------------
-- A side changed state. Joining a queue starts a new round.
function P:SetState(l, side, state, popAt)
    local old = side.state
    side.state = state
    if state ~= old then side.since = now() end
    if state == "queued" and old ~= "queued" then
        l.verdict, l.both = nil, nil
    end
    if state == "confirm" then
        side.popAt = popAt or side.popAt or now()
    elseif state == "active" then
        side.popAt = side.popAt or popAt or now()
    else
        side.popAt = nil
    end
    if l.me.state ~= "none" and l.them.state ~= "none" then l.both = true end
    if state == "confirm" and old ~= "confirm" then
        QM.After(self:Window() + 0.1, "synced queue", function() if P.link == l then P:Judge() end end)
    end
end

-- Host only. Returns the call and why, or nil while it's too early to say.
function P.Decide(me, them, both, window, t)
    if me.popAt and them.popAt then
        local gap = math.abs(me.popAt - them.popAt)
        if gap <= window then return "TAKE", "synced", gap end
        return "DROP", "gap", gap
    end
    local pop = me.popAt or them.popAt
    if pop then
        if t - pop > window then return "DROP", "solo" end
        return nil
    end
    -- Nobody popped, but one of two queued groups left: the other should too.
    if both and ((me.state == "none" and them.state == "queued") or (me.state == "queued" and them.state == "none")) then
        return "DROP", "left"
    end
end

function P:Judge()
    local l = self.link
    if not l or l.verdict then return end
    -- Both already playing: nothing to decide.
    if l.me.state == "active" and l.them.state == "active" then return end
    if l.host then
        local call, why, gap = self.Decide(l.me, l.them, l.both, self:Window(), now())
        if call then
            tell(l.partner, "PSV", call, why, gap and math.floor(gap * 1000 + 0.5) or "")
            self:SetVerdict(l, call, why, gap)
        end
    elseif l.me.state == "confirm" and l.me.popAt then
        local wait = (l.window or self:Window()) + self.ANSWER_GRACE
        local left = wait - (now() - l.me.popAt)
        if left <= 0 then
            self:SetVerdict(l, "DROP", "noanswer")
        elseif not l.waiting then
            l.waiting = true
            QM.After(left + 0.1, "synced queue", function() l.waiting = nil; if P.link == l then P:Judge() end end)
        end
    end
end

function P:SetVerdict(l, call, why, gap)
    l.verdict = { call = call, why = why, gap = gap, t = now() }
    if l == self.link then sendVerdictToMembers(l) end
    if call == "TAKE" then self.expect = { name = l.partner, t = now() } else self.expect = nil end
    QM:Notify(self:VerdictText(l))
    self:Update()
end

-- What to do, in words that fit where this player stands.
function P:VerdictText(l)
    local v = l.verdict
    if not v then return "" end
    if v.call == "TAKE" then
        return string.format("TAKE THE QUEUE! Both groups popped %.1f seconds apart, so it's most likely the same battleground.", v.gap or 0)
    end
    local why
    if v.why == "gap" then
        why = string.format("The queues popped %.0f seconds apart.", v.gap or 0)
    elseif v.why == "left" then
        why = "The other group isn't in the queue any more."
        if l.me.state == "none" then why = "Your group left the queue." end
    elseif v.why == "noanswer" then
        why = "No word from " .. QM:Short(l.partner) .. "'s group."
    elseif l.me.popAt or l.me.state == "confirm" then
        why = "Only your group's queue popped."
    else
        why = "Only the other group's queue popped."
    end
    local act = ""
    if l.me.state == "confirm" then
        act = " Press Leave Queue on the popup."
    elseif l.me.state == "queued" then
        act = l == self.link and " Leave the queue, then queue again together." or " Your leader takes the group out of the queue."
    end
    return "DROP THE QUEUE! " .. why .. act
end

-- Short text for the group, sent only when the leader clicks for it.
function P:TellPartyText()
    local v = self.link and self.link.verdict
    if not v then return end
    if v.call == "TAKE" then return "TAKE the queue, the other group popped with us." end
    return "DROP the queue, we're not in sync with the other group."
end

------------------------------------------------------------------------
-- My own queue
------------------------------------------------------------------------
function P:Check()
    local l = self.link
    if l then
        local state = self:ReadState(l.bg)
        local size = inPvP() and l.me.size or QM:GroupSize()
        if state ~= l.me.state or size ~= l.me.size then
            if state ~= l.me.state then
                self:SetState(l, l.me, state)
                if state ~= "none" then l.me.ready, l.readyAuto, l.goAt = nil, nil, nil end
            end
            l.me.size = size
            self:SendState()
            self:Judge()
            self:Update()
        end
    elseif self.view then
        local v = self.view
        local state = self:ReadState(v.bg)
        if state ~= v.me.state then
            v.me.state = state
            if state == "queued" then v.verdict = nil end
            self:Update()
        end
    end
end

-- Inside after a TAKE: is the other leader on my team?
local function onMyTeam(name)
    if QM:InMyGroup(name) then return true end
    local short = QM:Short(name)
    for i = 1, 40 do
        local u = "raid" .. i
        if QM.Yes(UnitExists(u)) then
            local n = QM:UnitFullName(u)
            if n and QM:Short(n) == short then return true end
        end
    end
    return false
end

function P:LookForPartner()
    local e = self.expect
    if not e or not inPvP() then return end
    e.from = e.from or now()
    if onMyTeam(e.name) then
        self.expect = nil
        QM:Notify("Synced! " .. QM:Short(e.name) .. "'s group is in this battleground with you.")
    elseif now() - e.from >= self.CHECK_FOR then
        self.expect = nil
        QM:Print(QM:Short(e.name) .. " isn't on your team after a minute, so the other group probably got a different battleground.")
    else
        QM.After(5, "synced queue", function() if P.expect == e then P:LookForPartner() end end)
    end
end

function P:Update()
    if self.RefreshBanner then self:RefreshBanner() end
    QM:Changed()
end

-- Once a second: lost contact, heartbeats, old verdicts.
function P:Tick()
    if not QM.db then return end
    local l = self.link
    if self.view and inPvP() then self.view.heard = now() end   -- leaders are quiet in there
    if l and not inPvP() then
        self:Check()
        l = self.link
        if l and now() - (l.sentAt or 0) >= self.HEARTBEAT then self:SendState() end
        if l and l.host and not l.verdict then self:Judge() end
    elseif self.view and not inPvP() then
        if now() - self.view.heard > 3 * self.HEARTBEAT then self.view = nil else self:Check() end
    end
    if (l or self.view or self.bannerShown) and self.RefreshBanner then self:RefreshBanner() end
end

function P:Lost(l) return l == self.link and not inPvP() and l.them.state ~= "active" and now() - (l.heard or 0) > self.LOST end

------------------------------------------------------------------------
-- Receiving
------------------------------------------------------------------------
local H = QM.commHandlers
local GROUP_VIA = { PARTY = true, RAID = true }
local lastAsk = {}

-- A typed name may differ in capitals from the one the game sends.
local function askedPlayer(sender)
    local a = P.asking
    return a and a.name:lower() == sender:lower() and a or nil
end

local function fromPartner(sender, via)
    local l = P.link
    if via == "WHISPER" and l and l.partner == sender then l.heard = now(); return l end
end

function H.PSASK(sender, t, via)
    if via ~= "WHISPER" then return end
    if t[2] ~= UnitFactionGroup("player") then return end
    if lastAsk[sender] and now() - lastAsk[sender] < 2 then return end
    lastAsk[sender] = now()
    local bg = validBG(t[4])
    if not bg then return end
    if inPvP() then return tell(sender, "PSNO", "inbg") end
    if not P:AmLeader() then
        QM:UpdateGroup()
        return tell(sender, "PSLEAD", QM:QueMeGroupLeader() or "")
    end
    if (tonumber(t[3]) or 0) ~= QM:Bracket() then return tell(sender, "PSNO", "bracket") end
    local size = tonumber(t[5]) or 1
    local l = P.link
    if l and l.partner == sender then      -- they reloaded: pick the link back up
        tell(sender, "PSYES", QM:GroupSize())
        return P:StartLink(sender, false, bg, size)
    end
    if l or P.asking or (P.asked and now() - P.asked.t < P.ASK_TTL) then return tell(sender, "PSNO", "busy") end
    P.asked = { name = sender, bg = bg, size = size, t = now() }
    QM:Notify(QM:Short(sender) .. " wants to sync queues with your group for " .. QM:BGName(bg) .. ".")
    if StaticPopup_Show then StaticPopup_Show("QUEME_SYNC_ASK", QM:Short(sender), QM:BGName(bg)) end
    QM:Changed()
end

function H.PSYES(sender, t, via)
    local a = askedPlayer(sender)
    if via ~= "WHISPER" or not a then return end
    P:StartLink(sender, true, validBG(QM.db.syncBG) or "WSG", tonumber(t[2]) or 1)
    tell(sender, "PSBG", P.link.bg)
end

local NO_TEXT = {
    declined = "%s said no to syncing queues.",
    busy = "%s is already syncing with another group.",
    bracket = "%s is in a different level bracket, so you can't get the same battleground.",
    inbg = "%s is in a battleground. Try again when they're out.",
}
function H.PSNO(sender, t, via)
    if via ~= "WHISPER" or not askedPlayer(sender) then return end
    P.asking = nil
    P:Say(string.format(NO_TEXT[t[2]] or NO_TEXT.declined, QM:Short(sender)))
end

-- I asked someone who isn't the leader: ask their leader instead, once.
function H.PSLEAD(sender, t, via)
    local a = askedPlayer(sender)
    if via ~= "WHISPER" or not a then return end
    P.asking = nil
    local leader = t[2]
    if a.redirected or not leader or leader == "" or QM:IsMe(leader) then
        return P:Say(QM:Short(sender) .. " isn't their party leader. Ask the leader instead.")
    end
    QM:Print(QM:Short(sender) .. " isn't the leader of that group, " .. QM:Short(leader) .. " is.")
    P:Ask(leader, true)
end

function H.PSEND(sender, _, via)
    if fromPartner(sender, via) then P:End(QM:Short(sender) .. " ended the synced queue.", true) end
end

function H.PSBG(sender, t, via)
    local l = fromPartner(sender, via)
    if not l or l.host or not validBG(t[2]) or l.bg == t[2] then return end
    l.bg, l.verdict, l.both = t[2], nil, nil
    l.me.state, l.me.popAt = P:ReadState(l.bg), nil
    l.them.state, l.them.popAt = "none", nil
    P:Say(QM:Short(sender) .. " switched the synced queue to " .. QM:BGName(l.bg) .. ".")
    P:SendState()
    P:Update()
end

function H.PSST(sender, t, via)
    local l = fromPartner(sender, via)
    if not l then
        -- I reloaded and lost the link: let them know instead of leaving them waiting.
        if via == "WHISPER" and not askedPlayer(sender) then tell(sender, "PSEND") end
        return
    end
    if t[2] ~= l.bg or not STATES[t[3]] then return end
    local ago = tonumber(t[4])
    l.them.size = tonumber(t[5]) or l.them.size
    l.them.ready = t[6] == "1"
    if not l.host then l.window = tonumber(t[7]) end
    local before = l.them.state
    P:SetState(l, l.them, t[3], ago and l.them.popAt == nil and now() - ago / 1000 or nil)
    if before ~= t[3] then P:TellMembers() end
    P:Judge()
    P:Update()
end

function H.PSGO(sender, t, via)
    if fromPartner(sender, via) then P:Countdown(math.max(1, math.min(tonumber(t[2]) or P.COUNTDOWN, 15))) end
end

local CALLS = { TAKE = true, DROP = true }
function H.PSV(sender, t, via)
    local l = fromPartner(sender, via)
    if not l or l.host or not CALLS[t[2]] then return end
    local gap = tonumber(t[4])
    P:SetVerdict(l, t[2], t[3], gap and gap / 1000)
end

-- From my own party leader, for group members.
local function leaderView(sender, t, via)
    if not GROUP_VIA[via] or P.link or inPvP() or P:AmLeader() then return end
    local leader = QM:QueMeGroupLeader()
    if leader and QM:Short(leader) ~= QM:Short(sender) then return end
    local bg = validBG(t[3])
    if not bg then return end
    local v = P.view
    if not v or v.partner ~= t[2] or v.bg ~= bg then
        v = { partner = t[2], bg = bg, me = { state = P:ReadState(bg) }, them = newSide() }
        P.view = v
    end
    v.heard = now()
    return v
end

function H.PSP(sender, t, via)
    local fresh = not P.view
    local v = leaderView(sender, t, via)
    if not v then return end
    if STATES[t[5]] then v.them.state = t[5] end
    -- A new round, seen from the leader's side.
    if t[4] == "queued" and v.lead ~= "queued" then v.verdict = nil end
    v.lead = t[4]
    if fresh then QM:Print("Your leader synced your queue with " .. QM:Short(v.partner) .. "'s group for " .. QM:BGName(v.bg) .. ". Que Me tells you when to take it or drop it.") end
    P:Update()
end

function H.PSPV(sender, t, via)
    local v = leaderView(sender, t, via)
    if not v or not CALLS[t[4]] then return end
    v.me.state = P:ReadState(v.bg)
    P:SetVerdict(v, t[4], t[5], tonumber(t[6]))
end

function H.PSPEND(sender, _, via)
    if GROUP_VIA[via] and P.view and not P.link then P.view = nil; P:Update() end
end

------------------------------------------------------------------------
-- Popup, events, commands
------------------------------------------------------------------------
if StaticPopupDialogs then
    StaticPopupDialogs["QUEME_SYNC_ASK"] = {
        text = "Que Me: %s wants to sync queues with your group for %s.\n\nYou both queue at the same time, and Que Me tells both groups to take the queue or drop it.",
        button1 = ACCEPT or "Accept", button2 = DECLINE or "Decline",
        OnAccept = function() P:Answer(true) end,
        OnCancel = function() P:Answer(false) end,
        timeout = P.ASK_TTL, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "UPDATE_BATTLEFIELD_STATUS", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "BATTLEFIELDS_SHOW", "BATTLEFIELDS_CLOSED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", QM.Safe("synced queue", function(_, event)
    if not QM.db then return end
    if event == "UPDATE_BATTLEFIELD_STATUS" then
        P:Check()
    elseif event == "BATTLEFIELDS_SHOW" then
        P:SetReady(true, true)
    elseif event == "BATTLEFIELDS_CLOSED" then
        P:SetReady(false, true)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if inPvP() then P:LookForPartner() end
        P:Update()
    elseif (P.link or P.view) and not inPvP() then
        -- The roster can be half loaded right after a zone change: look again shortly.
        QM.After(5, "synced queue", function()
            if inPvP() then return end
            if P.link and not P:AmLeader() then P:End("You're not the party leader any more, so the synced queue ended.") end
            if P.view and not inHomeGroup() then P.view = nil; P:Update() end
        end)
        P:Check()
    end
end))
QM.Ticker(1, "synced queue", function() P:Tick() end)

function P:Command(rest)
    rest = (rest or ""):match("^%s*(.-)%s*$")
    local word = rest:lower()
    if word == "" then QM:ShowUI("sync")
    elseif word == "stop" then
        if self.link then self:End() else QM:Print("No synced queue to stop.") end
    elseif word == "go" then
        if self.link then self:Go() else QM:Print("Link another group first: /qm sync <leader's name>") end
    else self:Ask(QM:TypedName(rest)) end
end
