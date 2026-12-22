-- Que Me: sharing. Lines that tell other players about Que Me, the leaderboard
-- and award Share buttons, and the guild message.
--
-- Nothing here ever posts on its own. Every chat message goes out from a click
-- or a typed command, because Forever restricts addons that talk for players.
local _, ns = ...
local QM = ns.QM

QM.GET_LINE = "Que Me (free addon on CurseForge)"
QM.GUILD_TEXT = "I'm using Que Me: one player at a battlemaster queues the whole group for battlegrounds, "
    .. "so the rest of us can keep questing anywhere. Sign up as Healer or DPS, or be the queuer. "
    .. "Weekly BG leaderboard too. Free on CurseForge, search \"Que Me\"."

local MAX_CHAT = 255
local FROM_LINE = "From the Que Me battleground leaderboard, a free addon on CurseForge."

local function fit(text)
    if #text > MAX_CHAT then text = text:sub(1, MAX_CHAT) end
    return text
end

------------------------------------------------------------------------
-- "Get Que Me" line on whispers to players without the addon
------------------------------------------------------------------------
-- Adds the line to a whisper the player is already sending, when the option is on.
function QM:WithGetLine(msg)
    if not (self.db and self.db.shareLine) then return msg end
    local tagged = msg .. " Sent with " .. self.GET_LINE .. "."
    if #tagged > MAX_CHAT then return msg end
    return tagged
end

-- The whisper that goes with an invite to someone found in chat or the Group Finder.
-- Players can write their own (Options, or /qm invitemsg). {bg} and {tip} are
-- filled in. Que Me adds a small "- Que Me" tag when the share option is on and
-- the message doesn't already mention it. With no custom message and the option
-- off, the invite goes out on its own, as before.
QM.INVITE_DEFAULT = "Invited you to my {bg} group. I'll queue us, stay where you are.{tip}"
QM.INVITE_TAG = " - Que Me"
QM.INVITE_MAX = 200

local function plain(s) return (s:gsub("%%", "%%%%")) end

function QM:InviteTemplate()
    local custom = self.db and self.db.inviteMsg
    if type(custom) == "string" then custom = custom:match("^%s*(.-)%s*$") end
    if custom and custom ~= "" then return custom, true end
    return self.INVITE_DEFAULT, false
end

-- The message with {bg} and {tip} filled in and the tag added, or nil when none goes out.
-- template: optional, to preview text the player is still typing.
function QM:InviteWhisperText(template)
    local db = self.db
    if not db then return nil end
    local custom
    if template then
        template = template:match("^%s*(.-)%s*$")
        custom = template ~= ""
        if not custom then template = self.INVITE_DEFAULT end
    else
        template, custom = self:InviteTemplate()
    end
    if not custom and not db.shareLine then return nil end
    local bgs = self:BGText(db.hostBGs)
    if bgs == "All battlegrounds" or bgs == "Any battleground" then bgs = "BG" end
    local tip = (db.hostTip or 0) > 0 and (" Tip " .. db.hostTip .. "g.") or ""
    local text = template:gsub("{[Bb][Gg]}", plain(bgs)):gsub("{[Tt][Ii][Pp]}", plain(tip))
    text = text:gsub("%s+$", "")
    if db.shareLine and not text:lower():find("que ?me") and #text + #self.INVITE_TAG <= MAX_CHAT then
        text = text .. self.INVITE_TAG
    end
    return fit(text)
end

-- Saves the player's own invite message. Empty or "reset" goes back to the default.
function QM:SetInviteMessage(text)
    text = (text or ""):gsub("[\r\n|]", " "):match("^%s*(.-)%s*$")
    if text:lower() == "reset" or text:lower() == "default" then text = "" end
    if #text > self.INVITE_MAX then text = text:sub(1, self.INVITE_MAX) end
    self.db.inviteMsg = text
    return text
end

-- Queuer invites a player found in chat or the Group Finder (a button press).
function QM:InviteExternal(name)
    local p = self.players[name]
    if p then self:MarkInvited(p) end
    self:ConvertToRaidIfNeeded()
    self:Invite(name)
    local msg = self:InviteWhisperText()
    if msg then SendChatMessage(msg, "WHISPER", nil, self:Target(name)) end
    self:Changed()
end

------------------------------------------------------------------------
-- Share texts
------------------------------------------------------------------------
local ROLE_WORD = { HEAL = "Healers", DPS = "DPS" }

local function boardFilterText(self, opt)
    local parts = {}
    if opt.role and ROLE_WORD[opt.role] then parts[#parts + 1] = ROLE_WORD[opt.role] end
    if opt.class and opt.class ~= "ALL" then parts[#parts + 1] = self:ClassName(opt.class) end
    if opt.bg and opt.bg ~= "ALL" then parts[#parts + 1] = self:BGName(opt.bg) end
    if tonumber(opt.bracket) then parts[#parts + 1] = "level " .. self:BracketText(opt.bracket) end
    return table.concat(parts, ", ")
end

local function statShown(self, a, stat)
    if stat == "ratio" then return self:Pct(a.w, a.g) end
    if stat == "w" then return a.w .. "-" .. (a.g - a.w) end
    if stat == "kb" then return tostring(a.kb) end
    return self:Num(a[stat])
end

-- My row on a leaderboard, or nil when I'm not on it.
function QM:MyBoardRow(opt)
    local me = self:MyName()
    for _, a in ipairs(self:BoardRows(opt)) do
        if a.name == me then return a end
    end
end

function QM:BoardShareText(opt)
    local a = self:MyBoardRow(opt)
    if not a then return nil end
    local stat = opt.stat or "dmg"
    local what = (self.STAT_TEXT[stat] or stat)
    local text = string.format("#%d in %s this week", a.rank, what:lower())
    text = text .. " (" .. statShown(self, a, stat) .. ")"
    local filters = boardFilterText(self, opt)
    if filters ~= "" then text = text .. ": " .. filters end
    return fit(text .. ". " .. FROM_LINE)
end

function QM:AwardShareText(award)
    if not award then return nil end
    local name = self.AWARD_TEXT[award.a] or award.a
    local wk = award.wk and date("%b %d", award.wk) or "last week"
    return fit(string.format("%s for the week of %s, level %s. %s", name, wk, self:BracketText(award.br), FROM_LINE))
end

function QM:MyLatestAward()
    local list = self.S and self.S.awards[self:MyName()]
    return list and list[#list]
end

------------------------------------------------------------------------
-- Where a share can go
------------------------------------------------------------------------
-- { chatType, label } for each chat the player can post in right now.
function QM:ShareChannels(guildOnly)
    local out = {}
    if IsInGuild and IsInGuild() then out[#out + 1] = { "GUILD", "Guild" } end
    if guildOnly then return out end
    local home = LE_PARTY_CATEGORY_HOME
    local inst = LE_PARTY_CATEGORY_INSTANCE
    if IsInGroup and IsInGroup(home) then
        if IsInRaid and IsInRaid(home) then out[#out + 1] = { "RAID", "Raid" }
        else out[#out + 1] = { "PARTY", "Party" } end
    end
    if inst and IsInGroup and IsInGroup(inst) then out[#out + 1] = { "INSTANCE_CHAT", "Battleground" } end
    return out
end

-- Sends one message. Only ever called from a click or a typed command.
function QM:PostShare(text, chatType)
    if not text or text == "" or not chatType then return false end
    SendChatMessage(fit(text), chatType)
    return true
end

-- /qm guild, and the Tell my guild button.
function QM:TellGuild()
    if not (IsInGuild and IsInGuild()) then
        self:Print("You're not in a guild.")
        return false
    end
    return self:PostShare(self.GUILD_TEXT, "GUILD")
end

------------------------------------------------------------------------
-- Share window: shows the exact message, then one button per chat.
-- The message is only sent when one of those buttons is pressed.
------------------------------------------------------------------------
local popup

local function makeButton(parent, text, w)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 100, 22)
    b:SetText(text)
    return b
end

local function buildPopup()
    local f = CreateFrame("Frame", "QueMeShareWindow", UIParent, QM.BACKDROP_TEMPLATE)
    QM:StyleWindow(f)
    f:SetSize(440, 196)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    tinsert(UISpecialFrames, "QueMeShareWindow")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 22, -20)
    local box = QM:Card(f)
    box:SetPoint("TOPLEFT", 18, -48); box:SetPoint("TOPRIGHT", -18, -48); box:SetHeight(76)
    f.text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", 12, -10); f.text:SetPoint("BOTTOMRIGHT", -12, 10)
    f.text:SetJustifyH("LEFT"); f.text:SetJustifyV("MIDDLE")
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("TOPLEFT", 22, -132)
    f.note:SetWidth(396)
    f.note:SetJustifyH("LEFT")
    f.buttons = {}
    for i = 1, 4 do
        local b = makeButton(f, "", 96)
        b:SetPoint("BOTTOMLEFT", 18 + (i - 1) * 102, 16)
        f.buttons[i] = b
    end
    return f
end

-- title: window heading; text: the exact message; guildOnly: offer only guild chat.
function QM:ShowShare(title, text, guildOnly)
    if not text then return end
    popup = popup or buildPopup()
    popup.title:SetText(title:upper())
    popup.text:SetText(text)
    local chans = self:ShareChannels(guildOnly)
    popup.note:SetText(#chans > 0 and "Pick where to post it. Nothing is sent until you press one."
        or (guildOnly and "Join a guild to send this." or "Join a guild or a group to share this."))
    for i, b in ipairs(popup.buttons) do
        local c = chans[i]
        if c then
            b:SetText(c[2])
            b:SetScript("OnClick", function()
                QM:PostShare(text, c[1])
                popup:Hide()
            end)
            b:Show()
        else
            b:Hide()
        end
    end
    popup:Show()
end

------------------------------------------------------------------------
-- Que Me's own text windows
--
-- Que Me never opens the game's chat box (ChatFrame_OpenChat, ChatFrame_SendTell).
-- Doing that from an addon marks the game's "which chat box is active" value as
-- touched by Que Me, and every whisper tab opened later then errors when it fades.
------------------------------------------------------------------------
local function buildInput(name)
    local f = CreateFrame("Frame", name, UIParent, QM.BACKDROP_TEMPLATE)
    QM:StyleWindow(f)
    f:SetSize(440, 130)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 22, -20)
    f.edit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.edit:SetAutoFocus(false)
    f.edit:SetHeight(20)
    f.edit:SetPoint("TOPLEFT", 28, -50)
    f.edit:SetMaxLetters(255)
    f.edit:SetMaxBytes(256)   -- counts the end marker: 255 bytes of text
    f.edit:SetScript("OnEscapePressed", function() f:Hide() end)
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("TOPLEFT", 22, -84)
    f.note:SetWidth(396)
    f.note:SetJustifyH("LEFT")
    f:Hide()
    return f
end

local whisperBox
function QM:SendWhisperBox()
    local text = (whisperBox.edit:GetText() or ""):match("^%s*(.-)%s*$")
    if text == "" then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not pcall(send, text, "WHISPER", nil, whisperBox.target) then
        self:Print("The game didn't let Que Me send that whisper. Your text is still in the window.")
        return false
    end
    whisperBox:Hide()
    return true
end

-- The W buttons: type a whisper to someone.
function QM:OpenWhisper(name)
    if not whisperBox then
        whisperBox = buildInput("QueMeWhisperWindow")
        whisperBox.edit:SetWidth(300)
        whisperBox.edit:SetScript("OnEnterPressed", function() QM:SendWhisperBox() end)
        local b = makeButton(whisperBox, "Send", 76)
        b:SetPoint("LEFT", whisperBox.edit, "RIGHT", 8, 0)
        b:SetScript("OnClick", function() QM:SendWhisperBox() end)
        whisperBox.note:SetText("Press Enter to send, Escape to close. Replies show in your chat as usual.")
    end
    whisperBox.target = self:Target(name)
    whisperBox.title:SetText("Whisper " .. self:Short(name))
    whisperBox.edit:SetText("")
    whisperBox:Show()
    whisperBox.edit:SetFocus()
end

-- Text the game won't let Que Me post itself: ready to copy into chat.
local copyBox
function QM:OfferCopy(text)
    if not copyBox then
        copyBox = buildInput("QueMeCopyWindow")
        copyBox.edit:SetWidth(384)
        copyBox.edit:SetScript("OnEnterPressed", function() copyBox:Hide() end)
        -- Copied: get out of the way so Enter opens the chat box.
        copyBox.edit:SetScript("OnKeyUp", function(_, key)
            if key == "C" and ((IsControlKeyDown and IsControlKeyDown()) or (IsMetaKeyDown and IsMetaKeyDown())) then
                copyBox:Hide()
            end
        end)
        copyBox.title:SetText("Tell your team")
        copyBox.note:SetText("The game didn't let Que Me post this. Press Ctrl+C, then Enter, Ctrl+V and Enter to post it yourself.")
    end
    copyBox.edit:SetText(text)
    copyBox:Show()
    copyBox.edit:SetFocus()
    copyBox.edit:HighlightText()
end
