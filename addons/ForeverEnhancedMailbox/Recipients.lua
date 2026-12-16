local _, ns = ...

-- The recipient list on Send Mail (FRV-658), the part that needs the game: the arrow between the To box and Postage
-- with its menu, and what the list is made of, saved account-wide in ForeverEnhancedMailboxDB:
--   characters["<realm>|<name key>"] = { name, realm, faction, level, class, guid, seen }: every character of the
--     account that logged in with the AddOn (the list shows those of this realm and faction)
--   recents["<realm>|<faction>"] = { { name, time }, ... }, newest first: recorded when the server took a mail
--   known["<realm>|<name key>"] = { level, class, seen }: the level and class of players the game told about
-- The realm is the server's number in the player's GUID: GetRealmName() is empty on Forever. Every value the client may
-- hide is checked with issecretvalue; nothing is written onto Blizzard's frames, SendMail is only hooked
-- (hooksecurefunc). RecipientList.lua holds the logic.

local L = ns.L
local IsSecret = ns.IsSecret

local _G = _G
local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local string_format = string.format
local string_lower = string.lower
local string_upper = string.upper
local CreateFrame = CreateFrame

local BUTTON_NAME = "ForeverEnhancedMailboxRecipientsButton"
local BUTTON_SIZE = 20
-- A list longer than this many pixels scrolls
local MENU_HEIGHT = 400
-- Seconds in which the game's "no such recipient" belongs to the last mail sent
local ANSWER_SECONDS = 15

-- ForeverEnhancedMailboxDB (from ADDON_LOADED on)
local store
-- The name a mail was sent to, until the server answered
local pending
-- { key, time } of the last mail to one of your own characters by its whole name
local toAlt
local button
local hooked = false

--------------------------------------------------------------------------------
-- Reading the game
--------------------------------------------------------------------------------

-- A text that is not secret and not empty, else nil
local function Text(value)
    if IsSecret(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

-- A level that is not secret and known (an unknown one is 0 or -1), else nil
local function Level(value)
    if IsSecret(value) or type(value) ~= "number" or value < 1 then
        return nil
    end
    return value
end

local function Now()
    return (GetServerTime and GetServerTime()) or time()
end

-- A class the client has a name for ("HUNTER"), else nil
local function ClassToken(value)
    value = Text(value)
    return value and type(LOCALIZED_CLASS_NAMES_MALE) == "table" and LOCALIZED_CLASS_NAMES_MALE[value] and value or nil
end

-- The class of a name in the client's language ("Hunter"; the friends list gives no more)
local function TokenOfClassName(className)
    className = Text(className)
    if not className then
        return nil
    end
    for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
        for token, name in pairs(names) do
            if name == className then
                return token
            end
        end
    end
    return nil
end

-- A unit's first name and surname as Blizzard joins them (Camelot's NameUtil), nil while it cannot be read
local function FullName(unit)
    local read = UnitNameUnmodified or UnitName
    local name, surname = read(unit)
    if IsSecret(surname) then
        return nil
    end
    name, surname = Text(name), Text(surname)
    if not name or name == UNKNOWNOBJECT then
        return nil
    end
    if not surname then
        return name
    end
    local separators = Constants and Constants.CharacterNameSeparatorConsts
    return name .. (separators and separators.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
end

-- The character you are on: { name, realm, faction, level, class, guid }, nil while the game does not tell all of who
-- it is (a realm without a GUID to read: nil too)
local function ReadOwn()
    local name = FullName("player")
    local guid = Text(UnitGUID and UnitGUID("player"))
    local realm = guid and guid:match("^Player%-(%d+)%-")
    local faction = Text((UnitFactionGroup("player")))
    if not (name and realm and faction) then
        return nil
    end
    local _, class = UnitClass("player")
    return { name = name, realm = realm, faction = faction, level = Level(UnitLevel("player")),
        class = ClassToken(class), guid = guid }
end

--------------------------------------------------------------------------------
-- What is saved
--------------------------------------------------------------------------------

local function Table(value)
    return type(value) == "table" and value or {}
end

-- Load and clean the saved lists (they can hold anything after an edit)
function ns.InitRecipients()
    ForeverEnhancedMailboxDB = Table(ForeverEnhancedMailboxDB)
    store = ForeverEnhancedMailboxDB
    store.characters, store.recents, store.known = Table(store.characters), Table(store.recents), Table(store.known)
    for key, saved in pairs(store.characters) do
        if not (type(saved) == "table" and ns.NameKey(saved.name) and type(saved.realm) == "string"
            and type(saved.faction) == "string") then
            store.characters[key] = nil
        else
            saved.level, saved.class = Level(saved.level), Text(saved.class)
        end
    end
    for group, list in pairs(store.recents) do
        local clean = {}
        for _, recent in ipairs(Table(list)) do
            if type(recent) == "table" and ns.NameKey(recent.name) and type(recent.time) == "number" then
                clean[#clean + 1] = recent
            end
        end
        store.recents[group] = clean
    end
    for key, saved in pairs(store.known) do
        if type(saved) ~= "table" or type(saved.seen) ~= "number" then
            store.known[key] = nil
        else
            saved.level, saved.class = Level(saved.level), Text(saved.class)
        end
    end
end

-- Record the character you are on (at login, when it levels and when the list is used) and return it, nil while it
-- cannot be read. The same character under an earlier name goes
local function RecordOwn(level)
    local me = store and ReadOwn()
    if not me then
        return nil
    end
    me.level = Level(level) or me.level
    me.seen = Now()
    local key = me.realm .. "|" .. ns.NameKey(me.name)
    for other, saved in pairs(store.characters) do
        if other ~= key and saved.guid == me.guid then
            store.characters[other] = nil
        end
    end
    local before = store.characters[key]
    if before then
        me.level, me.class = me.level or before.level, me.class or before.class
    end
    store.characters[key] = me
    return me
end

-- Your characters that share the realm and the faction of the one you are on (this one too), and the recipients
-- mailed from them
local function Alts(me)
    local alts = {}
    for _, saved in pairs(store.characters) do
        if saved.realm == me.realm and saved.faction == me.faction then
            alts[#alts + 1] = saved
        end
    end
    return alts
end

local function Recents(me)
    local group = me.realm .. "|" .. me.faction
    store.recents[group] = store.recents[group] or {}
    return store.recents[group]
end

-- Keep the saved players within their limit; the recipients' own records stay
local function PruneKnown()
    local keep = {}
    for group, list in pairs(store.recents) do
        local realm = group:match("^(.-)|")
        for _, recent in ipairs(list) do
            keep[tostring(realm) .. "|" .. ns.NameKey(recent.name)] = true
        end
    end
    ns.PruneKnown(store.known, ns.KNOWN_MAX, keep)
end

-- The realm part of the known players' keys, read once
local ownRealm
local function OwnRealm()
    if not ownRealm then
        local me = ReadOwn()
        ownRealm = me and me.realm
    end
    return ownRealm
end

-- Remember the level and class of a player; a part the game does not tell keeps what was seen before
local newPlayers = 0
local function Remember(name, level, class)
    local key = ns.NameKey(Text(name))
    level, class = Level(level), ClassToken(class)
    local realm = key and (level or class) and OwnRealm()
    if not realm then
        return
    end
    key = realm .. "|" .. key
    local saved = store.known[key]
    if not saved then
        saved = {}
        store.known[key] = saved
        newPlayers = newPlayers + 1
    end
    saved.level, saved.class, saved.seen = level or saved.level, class or saved.class, Now()
    -- in a crowd the list does not grow without end between two logins
    if newPlayers >= 100 then
        newPlayers = 0
        PruneKnown()
    end
end

-- A unit that is a player (a target, the mouseover, a group member)
local function SeeUnit(unit)
    local isPlayer = UnitIsPlayer(unit)
    if IsSecret(isPlayer) or not isPlayer then
        return
    end
    local _, class = UnitClass(unit)
    Remember(FullName(unit), UnitLevel(unit), class)
end

local function SeeGroup()
    local inRaid = IsInRaid()
    for i = 1, inRaid and 40 or 4 do
        local unit = (inRaid and "raid" or "party") .. i
        if UnitExists(unit) then
            SeeUnit(unit)
        end
    end
end

local function SeeWho()
    local api = C_FriendList
    for i = 1, api.GetNumWhoResults() or 0 do
        local info = api.GetWhoInfo(i)
        if type(info) == "table" then
            Remember(info.fullName, info.level, ClassToken(info.filename) or TokenOfClassName(info.classStr))
        end
    end
end

local function SeeFriends()
    local api = C_FriendList
    for i = 1, api.GetNumFriends() or 0 do
        local info = api.GetFriendInfoByIndex(i)
        if type(info) == "table" then
            Remember(info.name, info.level, TokenOfClassName(info.className))
        end
    end
end

-- The guild members among the wanted names ({ [name key] = true }); a name the client gives in its own escape code
-- ("|K...") cannot be compared
local function SeeGuild(wanted)
    local clubId = C_Club.GetGuildClubId()
    if IsSecret(clubId) or not clubId then
        return
    end
    local members = C_Club.GetClubMembers(clubId)
    if IsSecret(members) or type(members) ~= "table" then
        return
    end
    for _, memberId in ipairs(members) do
        local info = C_Club.GetMemberInfo(clubId, memberId)
        local name = type(info) == "table" and Text(info.name)
        if name and not name:find("|", 1, true) and wanted[ns.NameKey(name)] then
            local classInfo = not IsSecret(info.classID) and info.classID and C_CreatureInfo.GetClassInfo(info.classID)
            Remember(name, info.level, classInfo and classInfo.classFile)
        end
    end
end

-- Look for the wanted recipients in the guild and the friends list. A lookup that fails (the lists not loaded yet,
-- values hidden) only leaves a recipient unknown
local function LookUp(wanted)
    if next(wanted) == nil then
        return
    end
    pcall(SeeGuild, wanted)
    pcall(SeeFriends)
end

--------------------------------------------------------------------------------
-- Mails sent
--------------------------------------------------------------------------------

-- After any SendMail (Blizzard's Send button, another AddOn's): who it goes to, until the server answered
local function OnSendMail(recipient)
    pending, toAlt = nil, nil
    local name = ns.CleanName(Text(recipient))
    if not (name and store and ns.IsEnabled()) then
        return
    end
    pending = name
    local me = RecordOwn()
    local key = me and not name:find("-", 1, true) and (me.realm .. "|" .. ns.NameKey(name))
    if key and store.characters[key] then
        toAlt = { key = key, time = Now() }
    end
end

-- The server took the mail: its recipient is the latest one
local function OnMailSent()
    local name = pending
    pending, toAlt = nil, nil
    local me = name and RecordOwn()
    if not me then
        return
    end
    local alts = Alts(me)
    local alt = ns.FindAlt(alts, name)
    name = alt and alt.name or ns.Capitalized(name)
    ns.AddRecent(Recents(me), name, Now(), alts)
    if not alt then
        LookUp({ [ns.NameKey(name)] = true })
    end
end

-- "Cannot find mail recipient" for one of your characters by its whole name: it was deleted or renamed, so it leaves
-- the list (a character that still exists comes back at its next login)
local function OnErrorMessage(message)
    if not toAlt or IsSecret(message) or type(message) ~= "string" or message ~= ERR_MAIL_TARGET_NOT_FOUND then
        return
    end
    local key, sentAt = toAlt.key, toAlt.time
    toAlt = nil
    local gone = store.characters[key]
    if not gone or Now() - sentAt > ANSWER_SECONDS then
        return
    end
    store.characters[key] = nil
    local recents = Recents(gone)
    for i = #recents, 1, -1 do
        if ns.NameKey(recents[i].name) == ns.NameKey(gone.name) then
            table.remove(recents, i)
        end
    end
    ns.Print(string_format(L.RECIPIENT_GONE, ns.Value(gone.name)))
end

--------------------------------------------------------------------------------
-- The arrow and its list
--------------------------------------------------------------------------------

-- The client's name of a class ("Hunter") and its color code ("|cffaad372")
local function ClassName(token)
    if not token then
        return nil
    end
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]
        or (string_upper(token:sub(1, 1)) .. string_lower(token:sub(2)))
end

local function ClassColorCode(token)
    local color = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    return color and color.colorStr and ("|c" .. color.colorStr) or nil
end

-- The list as it opens now: { { name (what the To box gets), text }, ... }
function ns.RecipientEntries()
    local me = RecordOwn()
    if not me then
        return {}
    end
    local settings, recents = ns.GetDB(), Recents(me)
    local wanted = {}
    for _, recent in ipairs(recents) do
        wanted[ns.NameKey(recent.name)] = true
    end
    LookUp(wanted)
    local list = ns.RecipientList(Alts(me), recents, { alts = settings.recipientsAlts, count = settings.recipientsCount,
        own = me.name })
    local names = ns.RecipientNames(list)
    local entries = {}
    for i, entry in ipairs(list) do
        local level, class = entry.level, entry.class
        if not entry.alt then
            local saved = store.known[me.realm .. "|" .. ns.NameKey(entry.name)]
            level, class = saved and saved.level, saved and saved.class
        end
        entries[i] = { name = entry.name,
            text = ns.RecipientText(names[i], level, ClassName(class), ClassColorCode(class)) }
    end
    return entries
end

-- A picked recipient goes into the To box; typing goes on in the subject, so a key does not change the name
local function Pick(name)
    local box = SendMailNameEditBox
    box:SetText(name)
    if box:HasFocus() and SendMailSubjectEditBox then
        SendMailSubjectEditBox:SetFocus()
    end
end

-- The list, with the menu look of the arrow on Open All
function ns.ShowRecipients(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    local entries = ns.RecipientEntries()
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:SetScrollMode(MENU_HEIGHT)
        if #entries == 0 then
            root:CreateButton(L.RECIPIENTS_NONE, function() end):SetEnabled(false)
        end
        for _, entry in ipairs(entries) do
            root:CreateButton(entry.text, function()
                Pick(entry.name)
            end)
        end
    end)
end

-- Show or hide the arrow with the settings
function ns.RefreshRecipients()
    if button then
        button:SetShown(ns.IsEnabled() and ns.GetDB().recipients)
    end
end

-- The arrow in the gap between the To box and "Postage", a frame of the AddOn's on Send Mail. It sits right of the
-- box's drawn border (its right end's texture): in some languages the box itself reaches further, under the arrow
local function CreateArrow()
    button = CreateFrame("Button", BUTTON_NAME, SendMailFrame)
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:SetPoint("LEFT", _G.SendMailNameEditBoxRight or SendMailNameEditBox, "RIGHT", 0, 0)
    button:SetFrameLevel(SendMailNameEditBox:GetFrameLevel() + 2)
    local textures = ns.ARROW_TEXTURES
    button:SetNormalTexture(textures.normal)
    button:SetPushedTexture(textures.pushed)
    button:SetHighlightTexture(textures.highlight, "ADD")
    button:SetScript("OnClick", ns.ShowRecipients)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.RECIPIENTS_TITLE)
        GameTooltip:AddLine(L.RECIPIENTS_TEXT, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- The arrow and the hook on SendMail, once the mail frame exists (from ns.HookMailFrame)
function ns.HookRecipients()
    if hooked or not (SendMailFrame and SendMailNameEditBox and type(_G.SendMail) == "function") then
        return
    end
    hooked = true
    CreateArrow()
    hooksecurefunc("SendMail", OnSendMail)
    ns.RefreshRecipients()
end

-- What is saved, as a line of /fem debug
function ns.RecipientDebug()
    local me = RecordOwn()
    if not me then
        return "recipients: this character cannot be read now"
    end
    local known = 0
    for _ in pairs(store.known) do
        known = known + 1
    end
    return string_format("recipients: you are %s (realm %s, %s); %d of your characters here, %d recent recipients, %d "
        .. "players remembered", me.name, me.realm, me.faction, #Alts(me), #Recents(me), known)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local events = CreateFrame("Frame")

-- What the game tells about players, only while the AddOn is on
local SIGHTS = {
    PLAYER_TARGET_CHANGED = function() SeeUnit("target") end,
    UPDATE_MOUSEOVER_UNIT = function() SeeUnit("mouseover") end,
    GROUP_ROSTER_UPDATE = SeeGroup,
    WHO_LIST_UPDATE = SeeWho,
    FRIENDLIST_UPDATE = SeeFriends
}

for event in pairs(SIGHTS) do
    events:RegisterEvent(event)
end
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("MAIL_SEND_SUCCESS")
events:RegisterEvent("MAIL_FAILED")
events:RegisterEvent("UI_ERROR_MESSAGE")

events:SetScript("OnEvent", function(_, event, ...)
    if not store then
        return
    end
    if SIGHTS[event] then
        if ns.IsEnabled() then
            SIGHTS[event]()
        end
    elseif event == "PLAYER_LOGIN" then
        RecordOwn()
        PruneKnown()
    elseif event == "PLAYER_LEVEL_UP" then
        RecordOwn((...))
    elseif event == "MAIL_SEND_SUCCESS" then
        OnMailSent()
    elseif event == "MAIL_FAILED" then
        pending = nil
    elseif event == "UI_ERROR_MESSAGE" then
        OnErrorMessage((select(2, ...)))
    end
end)
