local addonName, ns = ...

-- ForeverEnhancedMailbox: more ways to collect mail from the default inbox. A small arrow on Open All
-- (MailButton.lua) opens a menu with "Collect gold" (the money of every mail), "Collect items" (every item, while
-- the free bag slots stay above "Keep free bag slots", and at that limit what tops up a stack you carry), "Collect
-- gold and items" (both, mail by mail; FRV-351), all only from the mail types switched on (AH sold, won, expired,
-- cancelled, outbid, other mail; "kinds" in the code), and "Collect selected" (everything of the mails ticked on their
-- inbox rows, Selection.lua; FRV-352). Every run leaves COD mail and mail from a GM alone, never deletes or returns a
-- mail, and (but a selected one) waits for the next inbox list when the server holds more. Items and gold are also
-- collected without a click once per visit to the mailbox (FRV-661, FRV-603). Around it: inbox rows colored by the
-- days the mail has left (RowColors.lua, FRV-657) and a recipient list on Send Mail (Recipients.lua, FRV-658).
-- This file holds the messages, the saved settings, the inbox as the collection reads it, the collection itself (one
-- take per step from OnUpdate, like Blizzard's Open All), its automatic start, the events and the slash commands.
-- Core.lua holds the pure logic it uses.

local L = ns.L
local COLOR = ns.COLOR

local print = print
local ipairs = ipairs
local pairs = pairs
local next = next
local pcall = pcall
local type = type
local tostring = tostring
local select = select
local string_format = string.format
local string_lower = string.lower
local string_upper = string.upper
local table_concat = table.concat
local table_sort = table.sort
local math_max = math.max
local math_min = math.min
local strsplit = strsplit
local strtrim = strtrim
local CreateFrame = CreateFrame

local ADDON_PREFIX = "FEM"
local ADDON_FULL_NAME = "ForeverEnhancedMailbox"
local ADDON_DISPLAY_NAME = "Forever Enhanced Mailbox"
local SLASH_COMMAND = "/fem"
-- Seconds at least between two takes (twice Open All's 0.15 s); then the step waits until no command is pending
local STEP_DELAY = 0.3
-- Seconds a pending command may go without an answer before the run stops
local ANSWER_TIMEOUT = 10
-- Seconds between two looks while an answered take does not show in the inbox yet (up to ns.LATE_WAIT)
local LATE_POLL = 0.2
-- Calls not made in a row because the mail at the index changed before the call: then the run stops
local MAX_REFUSED = 5
-- Mails /fem debug lists (all the inbox can show: it says of each why the last run left it)
local DEBUG_MAILS = ns.MAX_INBOX
-- Seconds between two looks at the inbox while a run waits for the next list (a MAIL_INBOX_UPDATE looks at once)
local WAIT_POLL = 1
-- The automatic collection (FRV-603, FRV-661): seconds after the mailbox opened, or a list came, until it looks at the
-- inbox (the game fills in an AH mail's invoice a moment after it lists the mail, and ForeverMarket logs it from there),
-- seconds between two looks while it cannot start yet, and seconds it stays ready after the wait the game puts before
-- the next list (a mailbox opened again within a minute shows the list of before until then)
local AUTO_SETTLE, AUTO_POLL, AUTO_LIMIT = 1, 0.2, 30

ns.ADDON_PREFIX = ADDON_PREFIX
ns.ADDON_FULL_NAME = ADDON_FULL_NAME
ns.ADDON_DISPLAY_NAME = ADDON_DISPLAY_NAME
ns.SLASH_COMMAND = SLASH_COMMAND

--------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------

-- Format general messages with prefix and optional value
local function FormatMessage(prefix, msg, value)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, prefix)
    if value then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, value)
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
local function FormatErrorMessage(prefix, msg)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %s%s %s|r", COLOR.ORANGE, prefix, COLOR.RED, L.FAILED_TO, msg)
end

ns.FormatMessage = FormatMessage
ns.FormatErrorMessage = FormatErrorMessage

-- Print a message with the AddOn prefix
function ns.Print(msg, value)
    print(FormatMessage(ADDON_PREFIX, msg, value))
end

-- Print an error message with the AddOn prefix
function ns.PrintError(msg)
    print(FormatErrorMessage(ADDON_PREFIX, msg))
end

-- True if the client hides this value from addons (WoW: Forever secret values)
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end
ns.IsSecret = IsSecret

-- "secret" for a hidden value, else the value as text (debug lines)
local function ShowValue(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

-- A number that is not secret, else nil
local function Num(value)
    if IsSecret(value) or type(value) ~= "number" or value ~= value then
        return nil
    end
    return value
end

-- A string that is not secret, else nil
local function Str(value)
    if IsSecret(value) or type(value) ~= "string" then
        return nil
    end
    return value
end

-- Read the AddOn version from the .toc file
local function GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end
ns.GetVersion = GetVersion

--------------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------------

-- Account-wide settings (ForeverEnhancedMailboxSettings)
local DEFAULTS = {
    enabled = true,
    -- Collect items stops while this many bag slots are free (0: until the bags are full)
    keepFree = 5,
    -- at that limit, still take an attachment that fits whole into one stack the bags hold (FRV-349)
    stacks = true,
    -- when the server holds more mail than the inbox shows, wait for the next list and go on (FRV-350)
    refresh = true,
    -- the items (FRV-661) and the gold (FRV-603) are collected without a click when the mailbox opens
    autoItems = true,
    autoGold = true,
    -- the Shift+click line in an inbox row's tooltip
    hint = true,
    -- inbox rows colored by the days the mail has left, only the expiring ones, and the days under which a mail is
    -- expiring (FRV-657; Core.lua: ns.RowBand)
    rowColors = true,
    rowColorsExpiring = false,
    expireDays = 3,
    -- the recipient list on Send Mail, every alt in it, and how many of the last recipients who are no alts (FRV-658)
    recipients = true,
    recipientsAlts = true,
    recentCount = 5,
    -- "gold" as the subject of a mail that sends only gold (FRV-672)
    goldSubject = true,
    -- the mail types a collection takes from (FRV-348; Core.lua: ns.KINDS), all on
    kinds = ns.CleanKinds(nil)
}
ns.DEFAULTS = DEFAULTS

-- The boolean settings
local BOOLEANS = { "enabled", "stacks", "refresh", "autoItems", "autoGold", "hint", "rowColors", "rowColorsExpiring",
    "recipients", "recipientsAlts", "goldSubject" }
-- The numbers whose value outside the range becomes the nearest end
local NUMBERS = {
    expireDays = { ns.EXPIRE_MIN, ns.EXPIRE_MAX },
    recentCount = { ns.RECIPIENTS_MIN, ns.RECIPIENTS_MAX }
}

local db

-- Fill in and clean up the saved settings (they can hold anything after an edit)
local function InitializeSavedData()
    if type(ForeverEnhancedMailboxSettings) ~= "table" then
        ForeverEnhancedMailboxSettings = {}
    end
    db = ForeverEnhancedMailboxSettings
    for _, key in ipairs(BOOLEANS) do
        if type(db[key]) ~= "boolean" then
            db[key] = DEFAULTS[key]
        end
    end
    db.keepFree = ns.CleanKeep(db.keepFree) or DEFAULTS.keepFree
    -- 1.3 saved the number of recipients as recipientsCount, 3 unless it was changed: only a changed one stays
    if db.recentCount == nil and db.recipientsCount ~= 3 then
        db.recentCount = db.recipientsCount
    end
    db.recipientsCount = nil
    for key, range in pairs(NUMBERS) do
        db[key] = ns.ClampNumber(db[key], range[1], range[2]) or DEFAULTS[key]
    end
    db.kinds = ns.CleanKinds(db.kinds)
end

-- The saved settings (defaults before ADDON_LOADED, so early calls never fail)
function ns.GetDB()
    return db or DEFAULTS
end

-- True while the AddOn is on (and its settings are loaded)
function ns.IsEnabled()
    return db ~= nil and db.enabled
end

--------------------------------------------------------------------------------
-- The inbox as the collection sees it (every value checked with issecretvalue before it is compared)
--------------------------------------------------------------------------------

-- The subjects of AH mail as patterns (Core.lua: ns.PatternFromFormat), built at the first reading. Expired and
-- cancelled are what ForeverMarket's mail log reads in game; outbid, and sold and won (read from the invoice first),
-- are not yet verified in game
local subjectPatterns
local function SubjectPatterns()
    if not subjectPatterns then
        subjectPatterns = {
            sold = ns.PatternFromFormat(AUCTION_SOLD_MAIL_SUBJECT),
            won = ns.PatternFromFormat(AUCTION_WON_MAIL_SUBJECT),
            expired = ns.PatternFromFormat(AUCTION_EXPIRED_MAIL_SUBJECT),
            cancelled = ns.PatternFromFormat(AUCTION_REMOVED_MAIL_SUBJECT),
            outbid = ns.PatternFromFormat(AUCTION_OUTBID_MAIL_SUBJECT)
        }
    end
    return subjectPatterns
end

-- The invoice type of a mail ("seller", "seller_temp_invoice", "buyer"; nil for any other mail or a secret value)
local function InvoiceType(index)
    if not GetInboxInvoiceInfo then
        return nil
    end
    return Str((GetInboxInvoiceInfo(index)))
end

-- One mail of the inbox (Core.lua describes the fields); unsafe when a value the decisions need is secret or missing;
-- its kind from the invoice and the subject (a secret one: other mail); its days left and first item's link and count
-- for its identity (FRV-352; noIdentity when one of them is secret). headersOnly: the header alone, no attachment
-- read (the selection's checkboxes)
function ns.ReadMail(index, headersOnly)
    local _, _, sender, subject, money, cod, daysLeft, itemCount, _, _, _, _, isGM, firstQuantity, firstLink =
        GetInboxHeaderInfo(index)
    local mail = { index = index, sender = Str(sender), subject = Str(subject), money = 0, cod = 0, isGM = false,
        itemCount = 0, items = {}, slots = {} }
    mail.kind = ns.KindOf(InvoiceType(index), mail.subject, SubjectPatterns())
    if IsSecret(sender) or IsSecret(subject) or IsSecret(money) or IsSecret(cod) or IsSecret(itemCount)
        or IsSecret(isGM) or Num(cod) == nil then
        mail.unsafe = true
        return mail
    end
    mail.money = Num(money) or 0
    mail.cod = Num(cod)
    mail.isGM = isGM == true
    mail.itemCount = Num(itemCount) or 0
    mail.daysLeft = Num(daysLeft)
    mail.firstLink = Str(firstLink)
    mail.firstQuantity = Num(firstQuantity)
    if mail.daysLeft == nil or IsSecret(firstLink) or IsSecret(firstQuantity) then
        mail.noIdentity = true
    end
    if mail.itemCount <= 0 or headersOnly then
        return mail
    end
    -- the attachments from the highest slot down, as Open All takes them
    for slot = ns.SLOTS, 1, -1 do
        local has = HasInboxItem(index, slot)
        if IsSecret(has) then
            mail.unsafe = true
        elseif has then
            local name, itemID, _, count = GetInboxItem(index, slot)
            if IsSecret(itemID) or IsSecret(count) then
                mail.unsafe = true
            end
            local item = { slot = slot, itemID = Num(itemID), count = Num(count) or 1, name = Str(name) }
            mail.items[#mail.items + 1] = item
            mail.slots[slot] = item
            if #mail.items >= mail.itemCount then
                break
            end
        end
    end
    -- what the header counts and the game does not list (yet)
    mail.unread = math_max(0, mail.itemCount - #mail.items)
    return mail
end

-- Every mail the inbox shows, and how many the server holds in all (headersOnly: as ns.ReadMail)
function ns.ReadInbox(headersOnly)
    local shown, total = GetInboxNumItems()
    shown = Num(shown) or 0
    total = Num(total) or shown
    local mails = {}
    for index = 1, shown do
        mails[index] = ns.ReadMail(index, headersOnly)
    end
    return ns.AddPlaces({ shown = shown, total = total, mails = mails })
end

-- The item class and subclass of the bag in a bag slot (1, 0 for a normal bag), nil for the backpack (no item) and
-- when the game does not tell
local function BagClass(bag)
    local container, item = C_Container, C_Item
    if bag == (BACKPACK_CONTAINER or 0) or not (container and container.ContainerIDToInventoryID and GetInventoryItemID
        and item and item.GetItemInfoInstant) then
        return nil
    end
    local slot = Num(container.ContainerIDToInventoryID(bag))
    local itemID = slot and Num((GetInventoryItemID("player", slot)))
    if not itemID then
        return nil
    end
    local _, _, _, _, _, classID, subclassID = item.GetItemInfoInstant(itemID)
    return Num(classID), Num(subclassID)
end

-- The normal bags (FRV-656): { { bag, free }, ... }, the backpack and the bags in the normal bag slots that hold any
-- item (Core.lua: ns.IsNormalBag). The reagent bag has a slot of its own past NUM_BAG_SLOTS, which is never looked at
local function NormalBags()
    local api = C_Container
    local bags = {}
    if not (api and api.GetContainerNumFreeSlots) then
        return bags
    end
    for bag = BACKPACK_CONTAINER or 0, NUM_BAG_SLOTS or 4 do
        local free, family = api.GetContainerNumFreeSlots(bag)
        free, family = Num(free), Num(family)
        if free and ns.IsNormalBag(family, BagClass(bag)) then
            bags[#bags + 1] = { bag = bag, free = free }
        end
    end
    return bags
end

-- The free slots of the normal bags
function ns.FreeSlots()
    local free = 0
    for _, normal in ipairs(NormalBags()) do
        free = free + normal.free
    end
    return free
end

-- The largest room of one stack per item ID in the normal bags (those FreeSlots counts), for the item IDs of wanted
-- (a set): the most of that item one more attachment may bring without a new slot (FRV-349). A locked stack is
-- passed over
function ns.StackRoom(wanted)
    local container, item = C_Container, C_Item
    local room = {}
    if not (container and container.GetContainerNumSlots and container.GetContainerItemInfo and item
        and item.GetItemMaxStackSizeByID) then
        return room
    end
    local maxStack = {}
    for _, normal in ipairs(NormalBags()) do
        for slot = 1, Num(container.GetContainerNumSlots(normal.bag)) or 0 do
            local info = container.GetContainerItemInfo(normal.bag, slot)
            local itemID = type(info) == "table" and Num(info.itemID)
            local count = itemID and Num(info.stackCount)
            local locked = itemID and (IsSecret(info.isLocked) or info.isLocked == true)
            if itemID and count and not locked and wanted[itemID] then
                if maxStack[itemID] == nil then
                    maxStack[itemID] = Num(item.GetItemMaxStackSizeByID(itemID)) or 0
                end
                local free = maxStack[itemID] - count
                if free > (room[itemID] or 0) then
                    room[itemID] = free
                end
            end
        end
    end
    return room
end

-- The item IDs of the attachments the inbox shows (a set)
local function InboxItemIDs(snapshot)
    local ids = {}
    for _, mail in ipairs(snapshot.mails) do
        for _, attached in ipairs(mail.items) do
            if attached.itemID then
                ids[attached.itemID] = true
            end
        end
    end
    return ids
end

-- C_Mail.CanCheckInbox(): whether the game lets the inbox ask for a new list now, and the seconds until it does
-- (nil for a secret or missing value)
local function CanCheckInbox()
    local api = C_Mail
    if not (api and api.CanCheckInbox) then
        return nil, nil
    end
    local canCheck, seconds = api.CanCheckInbox()
    if IsSecret(canCheck) or type(canCheck) ~= "boolean" then
        canCheck = nil
    end
    return canCheck, Num(seconds)
end

-- The inbox tab of a mailbox is on screen
function ns.InboxOpen()
    return InboxFrame ~= nil and InboxFrame:IsVisible() == true
end

-- Blizzard's Open All runs (its button is disabled exactly between StartOpening and StopOpening)
function ns.OpenAllRunning()
    return OpenAllMail ~= nil and OpenAllMail:IsEnabled() == false
end

-- A mail command waits for the server's answer (a secret answer counts as pending)
function ns.CommandPending()
    local api = C_Mail
    if not (api and api.IsCommandPending) then
        return false
    end
    local pending = api.IsCommandPending()
    return IsSecret(pending) or pending == true
end

-- The player's money, 0 when secret
local function Money()
    return Num(GetMoney and GetMoney()) or 0
end

--------------------------------------------------------------------------------
-- The collection (one take per step, from OnUpdate)
--------------------------------------------------------------------------------

local engine = CreateFrame("Frame")
ns.engine = engine

-- The running collection (Core.lua: ns.NewRun), or nil
local run
-- The automatic collection of this visit to the mailbox (FRV-603): { nextLook, untilAt, updated } from MAIL_SHOW
-- until it started or gave up; nil otherwise (so it starts at most once per visit, also not again after the player
-- stopped it)
local auto
-- What the automatic runs of this session could not take, per key (Core.lua: ns.LeftCounts): it starts no other one
local refused = {}
-- The takes of the last runs that may still show in the inbox (Core.lua: ns.KeepOpenTakes, FRV-1048)
local openTakes = {}
-- The last step and what it did, and the chat line of the last run (/fem debug)
local lastStep
local lastLine
-- What the last run left in the inbox and what its answers were (/fem debug): { left = { { ns.Identity(mail)..., why } },
-- answers }
local lastRun

local STOP_TEXTS = {
    closed = L.STOP_CLOSED,
    inbox = L.STOP_INBOX,
    stopped = L.STOP_STOPPED,
    off = L.STOP_OFF,
    world = L.STOP_WORLD,
    timeout = L.STOP_TIMEOUT,
    openAll = L.STOP_OPEN_ALL,
    blocked = L.STOP_BLOCKED,
    error = L.STOP_ERROR,
    changed = L.STOP_CHANGED,
    refresh = L.STOP_REFRESH,
    list = L.STOP_LIST
}

-- True while a collection runs; its mode ("gold", "items", "all" or "selected")
function ns.IsRunning()
    return run ~= nil
end

function ns.RunMode()
    return run and run.mode
end

-- True while the running collection waits for the next inbox list
function ns.IsWaiting()
    return run ~= nil and run.waiting ~= nil
end

-- The stacks' room for the step a run that takes items takes at the bag limit (nil while the stack rule is off for
-- it, or its safety net turned the rule off, or the bags are above the limit)
local function RoomAtLimit(current, snapshot, free)
    if current.mode == "gold" or not current.stacks or current.netted or type(free) ~= "number"
        or free > (current.keep or 0) then
        return nil
    end
    return ns.StackRoom(InboxItemIDs(snapshot))
end

-- While no run goes: match the selection to the inbox, once what a late take did to it is told from the rest. Not on a list
-- in transit
function ns.MatchInbox(selection, snapshot)
    if ns.InTransit(snapshot) then
        return
    end
    ns.WatchOpenTakes(openTakes, selection, snapshot.mails, GetTime())
    ns.PruneSelection(selection, snapshot.mails)
end

-- A run of another mode does not follow the ticks: note once, before its first take, which mails are ticked (Core.lua:
-- ns.NoteTicks; its end finds them again, ns.FollowTicks). On a list in transit it waits for the first list that shows mails
local function NoteTicks(current)
    local selection = ns.GetSelection and ns.GetSelection()
    if current.mode == "selected" or current.ticks or not selection or #selection == 0 then
        return
    end
    -- (a reading of its own: the run's mails stay without the selection's entries)
    local snapshot = ns.ReadInbox(true)
    if ns.InTransit(snapshot) then
        return
    end
    ns.MatchInbox(selection, snapshot)
    current.ticks = ns.NoteTicks(snapshot.mails)
end

-- A selected run: its entries follow the mail of a take that worked (Core.lua: ns.FollowSelected, which also moves
-- the other entries' places up when the take emptied its mail), be it the last one or the held one whose effect showed late
-- (gone: ns.CountLate; never both), and the snapshot's mails are matched to the selection (mail.selected) before the
-- next step is chosen
local function FollowSelection(current, snapshot, last, outcome, gone)
    if current.mode ~= "selected" then
        return
    end
    local selection = ns.GetSelection and ns.GetSelection()
    if not selection then
        return
    end
    -- a list in transit (no mail shown while the server holds some) is not matched: the selection waits for the list
    if ns.InTransit(snapshot) then
        return
    end
    local take = outcome == "success" and last or gone[1]
    local kept = true
    if take and take.entry then
        kept = ns.FollowSelected(selection, take, snapshot) or take.empties
    end
    local count = #selection
    ns.PruneSelection(selection, snapshot.mails)
    -- (a selected mail that is not found again after a new list: the line says so)
    if current.newList and not (kept and #selection == count) then
        current.lost = true
    end
    -- (a new list while an earlier run's take may still show: its mail may have left in the same moment, so the mails like it
    -- and those a new one looks like are not known any more)
    if current.unsure then
        current.unsure = nil
        local like = ns.Lookalikes(selection, snapshot.mails)
        for key in pairs(openTakes) do
            like[key] = true
        end
        count = #selection
        ns.DropTicks(selection, snapshot.mails, like)
        if #selection < count then
            current.unclear, current.lost = true, true
        end
    end
    current.newList = nil
end

local OnUpdate

-- Run the steps only while a collection runs
local function SetTicking(on)
    engine:SetScript("OnUpdate", on and OnUpdate or nil)
end

-- The arrow and the selection's checkboxes follow the run (the checkboxes hide while one goes)
local function RefreshButton()
    if ns.RefreshButton then
        ns.RefreshButton()
    end
    if ns.RefreshSelection then
        ns.RefreshSelection()
    end
end

-- How many mails were emptied since the last look
local function Emptied(current, snapshot)
    return math_max(0, (current.fullBefore or #snapshot.full) - #snapshot.full)
end

-- The takes that were counted late and topped up a stack
local function CountStacked(current, takes)
    for _, late in ipairs(takes) do
        if late.topUp then
            current.stacked = current.stacked + 1
        end
    end
end

-- Count what came of the takes that had no effect in time (Core.lua: ns.CountLate). lastEmptied: the last take emptied
-- its mail in this look
local function CountLate(current, snapshot, targets, now, lastEmptied)
    local gone = ns.CountLate(current, targets, snapshot, Emptied(current, snapshot) - (lastEmptied and 1 or 0))
    for _, late in ipairs(gone) do
        current.answers.slowest = math_max(current.answers.slowest, now - late.at)
    end
    CountStacked(current, gone)
    return gone
end

-- A new inbox list may have come since the run's last reading: what the run remembers moves over to it (Core.lua:
-- ns.NewList), and the mails it brought count as the run's. signals: what the game said of the open take. Returns true
-- when one brought new mails
local function FollowList(current, snapshot, signals)
    if ns.InTransit(snapshot) then
        return
    end
    local before, last = current.list, current.last
    current.list = snapshot
    if not before then
        NoteTicks(current)
    end
    -- (FollowSelection: a mail that came can hide one that left, so what ns.NewList says is not enough)
    if before and ns.OpenSeconds(openTakes, GetTime()) and ns.Brought(before, snapshot) then
        current.unsure = true
    end
    local new = before and ns.NewList(current, before, snapshot,
        current.mode == "selected" and ns.GetSelection and ns.GetSelection() or nil,
        last ~= nil and ns.Confirmed(last, signals))
    if not new then
        return
    end
    if current.mode == "selected" then
        -- (its mails were all in the list before)
        current.newList, current.lost = true, current.lost or new.lost
        current.unclear = current.unclear or new.unclear
        return true
    end
    local waiting = ns.Waiting({ mails = new.fresh or snapshot.mails }, current.mode, nil, current.kinds).mails
    if new.fresh then
        -- (those pushed out wait on the server again)
        current.startMails = current.startMails + waiting
            - ns.Waiting({ mails = new.out }, current.mode, nil, current.kinds).mails
    else
        current.startMails = math_max(current.startMails, current.mails + waiting)
    end
    -- a run that waits counts the list it waited for itself (WaitStep), and one that brought nothing for it is none
    if not current.waiting and waiting > 0 then
        current.lists = current.lists + 1
    end
    return true
end

-- Whether a take that worked emptied its mail (it held nothing else, so of the emptied mails one is its own; after a new
-- list that cannot be compared with the one before they are not known)
local function EmptiedIts(current, last, snapshot)
    return last.empties and (last.arrived or Emptied(current, snapshot) > 0)
end

-- Keep how many mails hold something for the next look (nothing can be told from a list in transit)
local function KeepFull(current, snapshot, lastEmptied)
    if not ns.InTransit(snapshot) then
        current.fullBefore = #snapshot.full
    elseif current.fullBefore and lastEmptied then
        current.fullBefore = current.fullBefore - 1
    end
end

-- Keep why the run left what is still in the inbox, by the identity of each mail (/fem debug)
local function KeepReasons(current, snapshot, reason)
    local ended = "it came after the last step"
    if reason == "bags" then
        ended = string_format("no free bag slot for it (%d free, keeps %d)", current.free or 0, current.keep or 0)
    elseif reason then
        ended = "the run ended first: " .. (STOP_TEXTS[reason] or reason)
    end
    local left = {}
    for _, entry in ipairs(ns.WhyLeft(snapshot, current, ended)) do
        local identity = ns.Identity(entry.mail)
        identity.why = entry.why
        left[#left + 1] = identity
    end
    local answers = current.answers
    lastRun = { left = left, at = GetTime(), answers = string_format("%d taken, %d refused by the server, %d without "
        .. "effect, %d shown late in the inbox but taken, the slowest shown after %.2f s, %d more passes", answers.taken,
        answers.failed, answers.noeffect, answers.late, answers.slowest, answers.passes) }
end

-- End the run with its chat line: reason nil (nothing left), "bags" or a key of STOP_TEXTS
local function Finish(reason)
    local current = run
    if not current then
        return
    end
    run = nil
    SetTicking(false)
    -- once the mailbox closed the inbox cannot be read again: the run's last reading counts
    local snapshot = current.snapshot
    local open = ns.InboxOpen()
    if open then
        snapshot = ns.ReadInbox()
    end
    snapshot = snapshot or ns.AddPlaces({ shown = 0, total = 0, mails = {} })
    -- a take made before the stop: count its answer when there is one (else the line says it is missing)
    local last = current.last
    local unanswered = false
    local outcome, lastEmptied, unshown
    local signals = current.signals or {}
    if last then
        signals.moneyDelta = Money() - last.moneyBefore
    end
    if open then
        FollowList(current, snapshot, signals)
    end
    local targets = open and ns.ListTargets(snapshot) or nil
    ns.OwnedLeft(current, targets, snapshot, ns.GetSelection and ns.GetSelection())
    if last then
        local confirmed = ns.Confirmed(last, signals)
        if open and (confirmed or not ns.CommandPending()) then
            last.moved = ns.OthersLeft(current, targets, last.key)
            outcome = ns.Outcome(last, targets, snapshot, signals)
        elseif confirmed then
            outcome = "late"
        end
        -- (its mail may still leave after the run)
        if outcome == "late" or outcome == "noeffect" or not outcome then
            unshown = last
            ns.LinkTries(current, last)
        end
        if outcome == "late" then
            ns.DropTaken(snapshot, last)
            targets = open and ns.ListTargets(snapshot) or nil
            outcome = "success"
        end
        if outcome == "success" then
            lastEmptied = EmptiedIts(current, last, snapshot)
            ns.RecordOutcome(current, last, outcome, lastEmptied)
        elseif not outcome then
            -- (a run stopped for want of an answer says so already)
            unanswered = reason ~= "timeout"
        end
        lastStep = last.text .. ": " .. (outcome or "no answer before the stop")
    end
    -- the selection follows the takes only with the inbox open (else its last reading is old)
    if open then
        FollowSelection(current, snapshot, last, outcome, CountLate(current, snapshot, targets, GetTime(), lastEmptied))
    end
    -- what the game confirmed counts, also when the inbox still lists it
    local counted = ns.CountConfirmed(current, snapshot)
    CountStacked(current, counted)
    ns.GiveUp(current, true)
    counted[#counted + 1] = unshown
    -- (the reading of now: snapshot has lost what the game confirmed)
    local listed = open and ns.ReadInbox(true) or snapshot
    local transit = ns.InTransit(listed)
    listed = transit and current.list or listed
    if current.mode ~= "selected" and ns.GetSelection then
        ns.FollowTicks(ns.GetSelection(), current.ticks or {}, listed.mails, current.took)
    end
    -- (one of an earlier run may have shown during this one)
    ns.WatchOpenTakes(openTakes, current.mode ~= "selected" and ns.GetSelection and ns.GetSelection() or nil, listed.mails,
        GetTime(), current.took)
    ns.KeepOpenTakes(openTakes, { current.owned, current.open, counted }, listed.mails)
    if current.mode == "selected" and ns.GetSelection then
        -- (the selection did not follow a take after which no mail is shown until the next list, FRV-1048)
        counted[#counted + 1] = transit and (last or current.list and current.list.took) or nil
        ns.DropGivenUp(current, ns.GetSelection(), counted)
        -- (the places as the inbox lists the mails, with those the game confirmed: they leave only later)
        for _, mail in ipairs(open and not transit and snapshot.mails or {}) do
            if mail.selected then
                mail.selected.place = listed.mails[mail.index].place
            end
        end
    end
    -- (at the bag limit nothing else says that a take is still without an answer)
    unanswered = unanswered or reason == "bags" and ns.Unanswered(current)
    if current.auto then
        local left = ns.LeftCounts(snapshot, current)
        -- a run that ended early did not try everything again: what the runs before could not take still counts, as far
        -- as the inbox lists it
        if reason and reason ~= "bags" then
            local listed = ns.ListTargets(snapshot)
            for key, count in pairs(refused) do
                left[key] = math_max(left[key] or 0, listed and math_min(count, listed.count[key] or 0) or count)
            end
        end
        refused = left
    end
    KeepReasons(current, snapshot, reason)
    -- at the bag limit: which of the items left would top up a stack, read once more (only with the inbox open)
    local room
    if reason == "bags" and open then
        room = RoomAtLimit(current, snapshot, ns.FreeSlots())
    end
    local line = ns.SummaryLine({
        mode = current.mode,
        gold = current.gold,
        items = current.items,
        mails = current.mails,
        startMails = current.startMails,
        reason = reason == "bags" and "bags" or (reason and STOP_TEXTS[reason] or nil),
        free = current.free,
        keep = current.keep,
        left = ns.Waiting(snapshot, current.mode, current, nil, room),
        shown = snapshot.shown,
        total = snapshot.total,
        unanswered = unanswered,
        stacked = current.stacked,
        stacks = current.stacks,
        netted = current.netted,
        lists = current.lists,
        lost = current.lost and reason ~= "list"
    })
    lastLine = line
    ns.Print(line)
    RefreshButton()
    -- the automatic run is at the bag limit while the server holds more mail: gold needs no slot, so it goes on for it
    if reason == "bags" and current.auto and current.mode == "all" and ns.ShouldWait(snapshot, current.refresh) then
        ns.Start("gold")
    end
end

-- Stop the running collection (the stop sign, /fem stop, /fem off, the mailbox closing, ...); false when none ran
function ns.Stop(reason)
    -- Open All takes everything itself
    if reason == "openAll" then
        auto = nil
    end
    if not run then
        return false
    end
    Finish(reason or "stopped")
    return true
end

-- A step as text (/fem debug)
local function StepText(step)
    if step.action == "money" then
        return string_format("TakeInboxMoney(%d): %s from %s", step.index, ns.FormatMoney(step.mail.money),
            tostring(step.mail.sender))
    end
    return string_format("TakeInboxItem(%d, %d): %s x%d from %s%s", step.index, step.slot,
        tostring(step.item.name or step.item.itemID), step.item.count or 1, tostring(step.mail.sender),
        step.topUp and " (tops up a stack)" or "")
end

-- A selected mail's whole identity is still that of the step's reading (FRV-352): money, item count, first item
-- and days left, read again right before the call (a mismatch skips the mail: the next step matches it again)
local function SameIdentity(mail, money, itemCount, daysLeft, firstQuantity, firstLink)
    return (Num(money) or 0) == mail.money and (Num(itemCount) or 0) == mail.itemCount
        and Num(daysLeft) == mail.daysLeft and not IsSecret(firstLink) and Str(firstLink) == mail.firstLink
        and not IsSecret(firstQuantity) and Num(firstQuantity) == mail.firstQuantity
end

-- Make one take. COD (and a GM's mail) are read again from the header of this very index right before the call:
-- such a mail is never touched, whatever an earlier reading said. snapshot: the step's reading, targets: its
-- ns.ListTargets
local function Take(step, snapshot, targets)
    local mail = step.mail
    local _, _, sender, subject, money, cod, daysLeft, itemCount, _, _, _, _, isGM, firstQuantity, firstLink =
        GetInboxHeaderInfo(step.index)
    local sameMail = Num(cod) == 0 and not IsSecret(isGM) and isGM ~= true and Str(sender) == mail.sender
        and Str(subject) == mail.subject and (step.action ~= "money" or (Num(money) or 0) == mail.money)
        and (run.mode ~= "selected" or SameIdentity(mail, money, itemCount, daysLeft, firstQuantity, firstLink))
    if not sameMail then
        run.refused = (run.refused or 0) + 1
        lastStep = "not called: the mail at index " .. step.index .. " changed before the call"
        if run.refused >= MAX_REFUSED then
            Finish("changed")
        else
            run.nextAt = GetTime() + STEP_DELAY
        end
        return
    end
    local text = StepText(step)
    run.refused = 0
    run.last = {
        kind = step.action, index = step.index, slot = step.slot, key = step.key, money = mail.money,
        itemID = step.item and step.item.itemID, count = step.item and step.item.count,
        sender = mail.sender, subject = mail.subject, at = GetTime(), moneyBefore = Money(),
        text = text, topUp = step.topUp,
        place = mail.place, holding = #snapshot.full,
        empties = (mail.money > 0 and 1 or 0) + mail.itemCount == 1,
        -- a selected run: the selection's entry of this mail (it follows the mail once the take worked)
        entry = type(mail.selected) == "table" and mail.selected or nil
    }
    run.last.listed = ns.Listed(targets, run.last)
    run.lateUntil = nil
    run.signals = {}
    run.nextAt = GetTime() + STEP_DELAY
    run.steps = run.steps + 1
    -- the globals by name at the time of the call, so hooks made after this file ran (ForeverMarket's) see it
    local ok, err
    if step.action == "money" then
        ok, err = pcall(_G.TakeInboxMoney, step.index)
    else
        ok, err = pcall(_G.TakeInboxItem, step.index, step.slot)
    end
    lastStep = text .. (ok and ", called" or (", failed: " .. tostring(err)))
    -- (an ADDON_ACTION_BLOCKED during the call may have ended the run already)
    if not ok and run then
        Finish("error")
    end
end

-- Nothing left that this pass takes: when something could not be taken or read, look at it again in a moment (FRV-932,
-- Core.lua: ns.RetryWait); false when there is nothing to try again, and "bags" when only the bag limit keeps it from
-- trying (what it could not take then waits for a free slot like the rest)
local function TryAgainLater(snapshot, now, free)
    local wait, atLimit = ns.RetryWait(run, snapshot, free, run.keep, RoomAtLimit(run, snapshot, free))
    if atLimit then
        ns.ClearPass(run)
        return "bags"
    end
    if not wait and ns.GiveUp(run) then
        wait = 0
    end
    if not wait then
        return false
    end
    run.nextPass = true
    run.nextAt = now + wait
    lastStep = string_format("trying again in %d s what could not be taken or read (pass %d of %d)", wait, run.pass + 1,
        #ns.RETRY_WAITS)
    return true
end

-- Start waiting for the next inbox list (FRV-350): one chat line with the mails left on the server and the wait
local function StartWait(snapshot, now)
    local canCheck, seconds = CanCheckInbox()
    local wait = ns.WaitSeconds(canCheck, seconds)
    run.waiting = { start = now, seconds = wait, shown = snapshot.shown, checked = false, nextLook = now + WAIT_POLL }
    run.pendingSince = nil
    lastStep = string_format("waiting %d s for the next inbox list (%d of %d mails shown)", wait, snapshot.shown,
        snapshot.total)
    ns.Print(ns.WaitLine(snapshot.total - snapshot.shown, wait, SLASH_COMMAND))
    RefreshButton()
end

-- A look at the inbox while the run waits: go on with a new list, end, stop, or ask for the list once the wait is
-- over (CheckInbox, only while the game allows it and once per wait). The 10 s answer stop does not count here
local function WaitStep(now)
    local wait = run.waiting
    if not wait.updated and now < wait.nextLook then
        return
    end
    wait.updated = false
    wait.nextLook = now + WAIT_POLL
    local snapshot = ns.ReadInbox()
    run.snapshot = snapshot
    local came = FollowList(run, snapshot)
    CountLate(run, snapshot, ns.ListTargets(snapshot), now, false)
    KeepFull(run, snapshot)
    local free
    if run.mode ~= "gold" then
        free = ns.FreeSlots()
        run.free = free
    end
    local step = ns.NextStep(snapshot, run.mode, run, free, run.keep, RoomAtLimit(run, snapshot, free))
    local canCheck = CanCheckInbox()
    local action = ns.WaitNext(wait, now, snapshot, step, canCheck)
    local newList = came or snapshot.shown > wait.shown
    if newList then
        -- what the new list brings gets all its passes
        run.pass = 0
    end
    if action == "resume" then
        if newList then
            run.lists = run.lists + 1
        end
        -- "from 2 of 9 mails" counts the mails of the new list too
        run.startMails = run.mails + ns.Waiting(snapshot, run.mode, run).mails
        run.waiting = nil
        run.nextAt = now
        lastStep = string_format("a new inbox list: %d of %d mails shown", snapshot.shown, snapshot.total)
        RefreshButton()
    elseif action == "bags" then
        Finish("bags")
    elseif action == "end" then
        -- (a new list may come before its attachments can be read)
        local again = newList and TryAgainLater(snapshot, now, free)
        if again == true then
            -- when they give nothing, the run ends with this list
            run.lastList = true
            run.waiting = nil
            RefreshButton()
        else
            Finish(again or nil)
        end
    elseif action == "timeout" then
        Finish("refresh")
    elseif action == "check" then
        wait.checked = true
        -- the global by name at the time of the call, as Blizzard's MailMixin:RefreshInbox calls it
        local ok, err = pcall(_G.CheckInbox)
        lastStep = "CheckInbox()" .. (ok and ", called" or (", failed: " .. tostring(err)))
    end
end

-- Whether something is collected without a click
local function AutoOn()
    return db.enabled and (db.autoGold or db.autoItems)
end

-- The mailbox opened: the automatic collection is ready until it started or its time is over
local function ArmAuto()
    if run or not AutoOn() then
        return
    end
    local now = GetTime()
    auto = { nextLook = now + AUTO_SETTLE,
        untilAt = now + ns.WaitSeconds(CanCheckInbox()) + AUTO_LIMIT }
    SetTicking(true)
end

-- An inbox list came: look a moment later (the first update after a look counts, so a burst does not put it off)
local function AutoUpdated()
    if auto and not auto.updated then
        auto.updated = true
        auto.nextLook = GetTime() + AUTO_SETTLE
    end
end

-- The mode of the automatic run when it finds something to take in this list, else nil (items that do not fit at the
-- bag limit, and what an automatic run was refused before, are nothing to take), and whether the list holds
-- attachments the game has not loaded yet
local function AutoMode(snapshot)
    local mode = db.autoGold and (db.autoItems and "all" or "gold") or "items"
    local look = ns.NewRun(mode)
    look.kinds, look.stacks, look.keep = db.kinds, db.stacks, db.keepFree
    look.skip = refused
    local free
    if mode ~= "gold" then
        free = ns.FreeSlots()
    end
    local step = ns.NextStep(snapshot, mode, look, free, look.keep, RoomAtLimit(look, snapshot, free))
    return (step.action == "money" or step.action == "item") and mode or nil, ns.Unread(snapshot, mode, look) > 0
end

-- A look at whether it can start now. Quiet: nothing is printed while it waits or when there is nothing to take
local function AutoStep(now)
    if now > auto.untilAt then
        auto = nil
        return
    end
    if now < auto.nextLook then
        return
    end
    auto.nextLook, auto.updated = now + AUTO_POLL, nil
    if not AutoOn() or ns.OpenAllRunning() then
        auto = nil
        return
    end
    if not ns.InboxOpen() or ns.CommandPending() then
        return
    end
    -- (for the gold alone the headers are enough) no mail shown: the list has not come yet
    local snapshot = ns.ReadInbox(not db.autoItems)
    if snapshot.shown == 0 then
        return
    end
    local mode, unread = AutoMode(snapshot)
    if mode then
        auto = nil
        ns.Start(mode)
        if run then
            run.auto = true
        end
    elseif unread then
        auto.nextLook = now + AUTO_SETTLE
    else
        -- this may still be the list of the visit before: the next one is looked at when it comes
        auto.nextLook = auto.untilAt
    end
end

-- One step: once the last take has its answer, read the inbox, count the answer, then take the next thing
OnUpdate = function()
    local now = GetTime()
    if not run then
        if auto then
            AutoStep(now)
        end
        if not (run or auto) then
            SetTicking(false)
        end
        return
    end
    if run.waiting then
        WaitStep(now)
        return
    end
    if now < run.nextAt then
        return
    end
    local last = run.last
    -- one mail command at a time: wait for the answer to ours (or to anyone's)
    if ns.CommandPending() then
        run.pendingSince = run.pendingSince or now
        if now - (last and last.at or run.pendingSince) >= ANSWER_TIMEOUT then
            Finish("timeout")
        end
        return
    end
    run.pendingSince = nil
    local snapshot = ns.ReadInbox()
    run.snapshot = snapshot
    if last then
        run.signals.moneyDelta = Money() - last.moneyBefore
    end
    FollowList(run, snapshot, run.signals)
    local targets = ns.ListTargets(snapshot)
    ns.OwnedLeft(run, targets, snapshot, ns.GetSelection and ns.GetSelection())
    local outcome, lastEmptied
    if last then
        last.moved = ns.OthersLeft(run, targets, last.key)
        outcome = ns.Outcome(last, targets, snapshot, run.signals)
        -- answered, but the inbox still lists it: it gets a moment to show it, taking it twice would be refused
        if outcome == "late" or outcome == "noeffect" then
            run.lateUntil = run.lateUntil or now + ns.LATE_WAIT
            if now < run.lateUntil then
                run.nextAt = now + LATE_POLL
                return
            end
        end
        lastEmptied = outcome == "success" and EmptiedIts(run, last, snapshot)
        ns.RecordOutcome(run, last, outcome, lastEmptied)
        if outcome == "success" then
            if run.list and ns.InTransit(snapshot) then
                run.list.took = last
            end
            run.answers.slowest = math_max(run.answers.slowest, now - last.at)
            if last.topUp then
                run.stacked = run.stacked + 1
            end
        end
        lastStep = last.text .. ": " .. outcome
        run.last = nil
    end
    local gone = CountLate(run, snapshot, targets, now, lastEmptied)
    local free
    if run.mode ~= "gold" then
        free = ns.FreeSlots()
        run.free = free
    end
    if run.nextPass then
        run.nextPass = nil
        ns.NextPass(run)
    end
    -- a selected run: which mails are still selected (a mail that changed before the call drops out here)
    FollowSelection(run, snapshot, last, outcome, gone)
    KeepFull(run, snapshot, lastEmptied)
    -- the stack rule's safety net: a take at the limit that used a slot after all (the free slots fell below what
    -- they were at the first top-up) turns the rule off for the rest of the run
    if run.limitFree and free and free < run.limitFree then
        run.netted = true
        run.stacked = math_max(0, run.stacked - (run.limitFree - free))
        run.limitFree = nil
    end
    local step = ns.NextStep(snapshot, run.mode, run, free, run.keep, RoomAtLimit(run, snapshot, free))
    if step.action == "done" or step.action == "bags" then
        local again = TryAgainLater(snapshot, now, free)
        if again == true then
            return
        end
        if step.action == "bags" or again == "bags" then
            Finish("bags")
        elseif run.lost then
            Finish("list")
        elseif not run.lastList and ns.ShouldWait(snapshot, run.refresh) then
            StartWait(snapshot, now)
        else
            Finish(nil)
        end
    elseif run.unclear then
        -- (which of the mails were ticked is not known for sure any more)
        Finish("list")
    else
        if step.topUp then
            run.limitFree = run.limitFree or free
        else
            run.limitFree = nil
        end
        Take(step, snapshot, targets)
    end
end

-- Start a collection ("gold", "items", "all" or "selected") from the menu or /fem gold, items, all, selected
function ns.Start(mode)
    if not db then
        return
    end
    if not db.enabled then
        ns.PrintError(string_format(L.ERROR_START_DISABLED, ADDON_DISPLAY_NAME, SLASH_COMMAND))
        return
    end
    if run then
        ns.PrintError(string_format(L.ERROR_START_RUNNING, SLASH_COMMAND))
        return
    end
    if not ns.InboxOpen() then
        ns.PrintError(L.ERROR_START_CLOSED)
        return
    end
    if ns.OpenAllRunning() then
        ns.PrintError(L.ERROR_START_OPEN_ALL)
        return
    end
    if ns.CommandPending() then
        ns.PrintError(L.ERROR_START_PENDING)
        return
    end
    local snapshot = ns.ReadInbox()
    -- Collect selected: the selection matched to the inbox now (entries whose mail is gone drop out; not on a list in
    -- transit, where the run then finds nothing to take and the selection stays)
    if mode == "selected" then
        local selection = ns.GetSelection and ns.GetSelection()
        if selection then
            ns.MatchInbox(selection, snapshot)
        end
        if not selection or #selection == 0 then
            ns.PrintError(L.ERROR_START_NONE_SELECTED)
            return
        end
        -- an earlier take may still show: then nothing tells which mail left, so no mail may look like a ticked one
        local seconds = ns.OpenSeconds(openTakes, GetTime())
        if seconds and (ns.InTransit(snapshot) or next(ns.Lookalikes(selection, snapshot.mails))) then
            ns.PrintError(string_format(L.ERROR_START_OPEN_TAKE, seconds))
            return
        end
    end
    -- the player started a collection: the automatic one is not needed in this visit any more
    auto = nil
    run = ns.NewRun(mode)
    -- the settings as they are at the start hold for the whole run; the selected mails are the player's pick, so
    -- the kinds do not apply to them, and they are all in the list shown (no waiting for the next one)
    run.kinds = ns.CleanKinds(db.kinds)
    run.stacks = mode ~= "gold" and db.stacks
    run.refresh = db.refresh and mode ~= "selected"
    run.snapshot = snapshot
    -- the last reading that was not in transit, to tell a new list by (FollowList)
    run.list = not ns.InTransit(snapshot) and snapshot or nil
    NoteTicks(run)
    run.startMails = ns.Waiting(snapshot, mode, run).mails
    run.keep = db.keepFree
    run.moneyStart = Money()
    run.nextAt = 0
    SetTicking(true)
    RefreshButton()
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

-- Apply the settings to every part (the arrow, the row colors, the recipient arrow, the settings page)
function ns.ApplySettings()
    RefreshButton()
    if ns.RefreshRowColors then
        ns.RefreshRowColors()
    end
    if ns.RefreshRecipients then
        ns.RefreshRecipients()
    end
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

-- Turn the AddOn on or off without a reload (off: no arrow, no hint, a running collection stops)
function ns.SetAddonEnabled(enabled)
    if db.enabled == enabled then
        ns.Print(string_format(enabled and L.ALREADY_ENABLED or L.ALREADY_DISABLED, ADDON_DISPLAY_NAME))
        return
    end
    db.enabled = enabled
    if not enabled then
        ns.Stop("off")
    end
    ns.ApplySettings()
    ns.Print(string_format(enabled and L.ENABLED or L.DISABLED, ADDON_DISPLAY_NAME))
end

-- Set "Keep free bag slots" (a whole number from 0 to 20); false for any other value
function ns.SetKeep(value)
    local keep = ns.CleanKeep(value)
    if not keep then
        return false
    end
    db.keepFree = keep
    ns.ApplySettings()
    return true
end

-- Set a number setting ("expireDays", "recentCount"): a value outside its range becomes the nearest end; false
-- for no whole number
function ns.SetNumber(key, value)
    local range = NUMBERS[key]
    local number = range and ns.ClampNumber(value, range[1], range[2])
    if not number then
        return false
    end
    db[key] = number
    ns.ApplySettings()
    return true
end

-- The name of a mail type as the player reads it ("AH sold", ..., "Other mail")
function ns.KindLabel(kind)
    return L["TYPE_" .. string_upper(tostring(kind))] or tostring(kind)
end

-- A mail type switched on (the saved settings; defaults before they load)
function ns.IsKindOn(kind)
    local kinds = ns.GetDB().kinds
    return type(kinds) ~= "table" or kinds[kind] ~= false
end

-- Switch a mail type on or off (Core.lua: ns.KINDS); false for an unknown one
function ns.SetKind(kind, on)
    if not db or type(db.kinds) ~= "table" or type(db.kinds[kind]) ~= "boolean" then
        return false
    end
    db.kinds[kind] = on and true or false
    ns.ApplySettings()
    return true
end

-- Change a boolean setting other than enabled ("hint", "stacks", "refresh", "autoItems", "rowColors", ...)
function ns.SetOption(key, value)
    if type(DEFAULTS[key]) ~= "boolean" or key == "enabled" then
        return
    end
    db[key] = value and true or false
    ns.ApplySettings()
end

-- Restore the default settings
function ns.ResetToDefaults()
    for key, value in pairs(DEFAULTS) do
        db[key] = value
    end
    -- the mail types get a table of their own (a switch must never change DEFAULTS)
    db.kinds = ns.CleanKinds(nil)
    ns.ApplySettings()
    ns.Print(L.DEFAULTS_RESTORED)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local function HookMailFrame()
    if ns.HookMailFrame then
        ns.HookMailFrame()
    end
end

engine:RegisterEvent("ADDON_LOADED")
engine:RegisterEvent("PLAYER_LOGIN")
engine:RegisterEvent("MAIL_SHOW")
engine:RegisterEvent("MAIL_CLOSED")
engine:RegisterEvent("MAIL_SUCCESS")
engine:RegisterEvent("MAIL_FAILED")
engine:RegisterEvent("MAIL_INBOX_UPDATE")
engine:RegisterEvent("PLAYER_LEAVING_WORLD")
engine:RegisterEvent("ADDON_ACTION_BLOCKED")
engine:RegisterEvent("ADDON_ACTION_FORBIDDEN")

engine:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loaded = ...
        if loaded == addonName then
            InitializeSavedData()
            if ns.InitRecipients then
                ns.InitRecipients()
            end
        elseif loaded == "Blizzard_MailFrame" and db then
            HookMailFrame()
        end
        return
    end
    if not db then
        return
    end
    if event == "PLAYER_LOGIN" then
        -- the mail frame loads with the game, before or after this AddOn
        HookMailFrame()
    elseif event == "MAIL_SHOW" then
        HookMailFrame()
        ArmAuto()
    elseif event == "MAIL_SUCCESS" then
        if run and run.last and ns.IsAnswerTo(run.last, Num((...))) then
            run.signals.success = true
        end
    elseif event == "MAIL_FAILED" then
        if run and run.last and ns.IsAnswerTo(run.last, Num((...))) then
            run.signals.failed = true
        end
    elseif event == "MAIL_INBOX_UPDATE" then
        -- a waiting run looks at the inbox at its next frame (a new list may have come)
        if run and run.waiting then
            run.waiting.updated = true
        end
        AutoUpdated()
    elseif event == "MAIL_CLOSED" then
        auto = nil
        ns.Stop("closed")
        -- the selection lasts while the mailbox is open
        if ns.ClearSelection then
            ns.ClearSelection()
        end
    elseif event == "PLAYER_LEAVING_WORLD" then
        auto = nil
        ns.Stop("world")
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        -- the game refused a call of this AddOn: stop with a clean line instead of trying again
        local blocked = ...
        if run and not IsSecret(blocked) and blocked == addonName then
            ns.Stop("blocked")
        end
    end
end)

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Print the help text (also the bare command)
local function PrintHelp()
    ns.Print(L.HELP_HEADER)
    local lines = {
        { "", L.HELP_BARE },
        { " on", L.HELP_ON },
        { " off", L.HELP_OFF },
        { " gold", L.HELP_GOLD },
        { " items", L.HELP_ITEMS },
        { " all", L.HELP_ALL },
        { " selected", L.HELP_SELECTED },
        { " clear", L.HELP_CLEAR },
        { " stop", L.HELP_STOP },
        { " keep <n>", L.HELP_KEEP },
        { " stacks <on|off>", L.HELP_STACKS },
        { " refresh <on|off>", L.HELP_REFRESH },
        { " types", L.HELP_TYPES },
        { " type <type> <on|off>", L.HELP_TYPE },
        { " options", L.HELP_OPTIONS },
        { " debug", L.HELP_DEBUG },
        { " help", L.HELP_HELP }
    }
    for _, line in ipairs(lines) do
        print(string_format("  %s%s%s %s- %s|r", COLOR.ORANGE, SLASH_COMMAND, line[1], COLOR.YELLOW, line[2]))
    end
end

-- One mail as text (/fem debug)
local function MailText(mail, why)
    local items = {}
    for _, item in ipairs(mail.items) do
        items[#items + 1] = string_format("%s x%d [%d]", tostring(item.name or item.itemID), item.count, item.slot)
    end
    if (mail.unread or 0) > 0 then
        items[#items + 1] = string_format("%d not loaded yet", mail.unread)
    end
    local state = mail.unsafe and "secret, left alone" or (mail.isGM and "GM, left alone")
        or (mail.cod ~= 0 and ("COD " .. ns.FormatMoney(mail.cod) .. ", left alone")) or "usable"
    return string_format("%d. %s | %s | money %s | %s | %s | %s%s%s", mail.index, tostring(mail.sender),
        tostring(mail.subject), ns.FormatMoney(mail.money), #items > 0 and table_concat(items, ", ") or "no items",
        state, ns.KindLabel(mail.kind), ns.IsKindOn(mail.kind) and "" or " (switched off)",
        why and " | last run: " .. why or "")
end

-- Why the last run left each mail of the inbox (/fem debug), matched by the mail's identity as the selection does:
-- { [mail] = text }, empty before the first run
local function ReasonsNow(snapshot)
    local reasons = {}
    if not lastRun or run then
        return reasons
    end
    -- (the days left go down between two inbox lists, by no more than the time since)
    local matched = ns.MatchSelection(lastRun.left, snapshot.mails, ns.SELECT_DRIFT + GetTime() - lastRun.at)
    for _, mail in ipairs(snapshot.mails) do
        if matched[mail] then
            reasons[mail] = matched[mail].why
        elseif ns.SelectBlock(mail) == nil then
            reasons[mail] = "not in the inbox as it left it"
        end
    end
    return reasons
end

-- The mail types with on / off, as one line (/fem debug)
local function KindsText()
    local parts = {}
    for _, kind in ipairs(ns.KINDS) do
        parts[#parts + 1] = ns.KindLabel(kind) .. " " .. (ns.IsKindOn(kind) and L.ON or L.OFF)
    end
    return table_concat(parts, ", ")
end

-- The room of one stack in the bags for each item the inbox shows ("none": no stack with room; /fem debug)
local function RoomText(snapshot)
    local names, ids = {}, {}
    for _, mail in ipairs(snapshot.mails) do
        for _, attached in ipairs(mail.items) do
            if attached.itemID and not names[attached.itemID] then
                names[attached.itemID] = tostring(attached.name or attached.itemID)
                ids[#ids + 1] = attached.itemID
            end
        end
    end
    if #ids == 0 then
        return "no items"
    end
    table_sort(ids)
    local wanted = {}
    for _, id in ipairs(ids) do
        wanted[id] = true
    end
    local room = ns.StackRoom(wanted)
    local parts = {}
    for _, id in ipairs(ids) do
        parts[#parts + 1] = string_format("%s %s", names[id], (room[id] or 0) > 0 and tostring(room[id]) or "none")
    end
    return table_concat(parts, ", ")
end

-- Every bag slot with what the game reports and whether its free room counts (FRV-656; the reagent bag's own slot
-- too, which never counts; /fem debug)
local function BagsText()
    local api = C_Container
    if not (api and api.GetContainerNumFreeSlots) then
        return "missing"
    end
    local normal = {}
    for _, entry in ipairs(NormalBags()) do
        normal[entry.bag] = true
    end
    local parts = {}
    for bag = BACKPACK_CONTAINER or 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        local free, family = api.GetContainerNumFreeSlots(bag)
        local classID, subclassID = BagClass(bag)
        parts[#parts + 1] = string_format("%d: %s free, family %s, class %s/%s, %s", bag, ShowValue(free),
            ShowValue(family), tostring(classID), tostring(subclassID), normal[bag] and "counts" or "does not count")
    end
    return table_concat(parts, "; ")
end

-- Print the state, the inbox as the collection sees it and the last step (for the in-game test)
local function PrintDebug()
    ns.Print(string_format(L.DEBUG_HEADER, ADDON_FULL_NAME, GetVersion()), db.enabled and L.ON or L.OFF)
    local api = C_Mail or {}
    local pending = api.IsCommandPending and ShowValue(api.IsCommandPending()) or "missing"
    local lines = {
        string_format("state: inbox open %s, Open All running %s, command pending %s, free bag slots %d (keep %d), "
            .. "collecting %s, hint %s, modifier %s", tostring(ns.InboxOpen()), tostring(ns.OpenAllRunning()),
            pending, ns.FreeSlots(), db.keepFree, run and run.mode or "nothing", tostring(db.hint),
            ShowValue(GetModifiedClick and GetModifiedClick("MAILAUTOLOOTTOGGLE"))),
        string_format("options: top up stacks %s, go on after the inbox refreshes %s; when the mailbox opens: items %s, "
            .. "gold %s",
            db.stacks and L.ON or L.OFF, db.refresh and L.ON or L.OFF, db.autoItems and L.ON or L.OFF,
            db.autoGold and L.ON or L.OFF),
        "bags: " .. BagsText(),
        ns.RecipientDebug and ns.RecipientDebug() or "recipients: missing",
        "mail types: " .. KindsText(),
        "last step: " .. (lastStep or "none"),
        "last run: " .. (lastLine or "none"),
        "its answers: " .. (lastRun and lastRun.answers or "none")
    }
    if run then
        lines[#lines + 1] = string_format("this run: %d steps, %s and %d items (%d into stacks) from %d mails, %d "
            .. "inbox lists, money since its start %s%s", run.steps, ns.FormatMoney(run.gold), run.items, run.stacked,
            run.mails, run.lists, ns.FormatMoney(Money() - (run.moneyStart or 0)),
            run.netted and ", stack rule off (safety net)" or "")
        if run.waiting then
            lines[#lines + 1] = string_format("waiting for the next inbox list: %d s so far (wait %d s, stops at %d s), "
                .. "CheckInbox %s", GetTime() - run.waiting.start, run.waiting.seconds,
                run.waiting.seconds + ns.REFRESH_GRACE, run.waiting.checked and "sent" or "not sent")
        end
    end
    if ns.InboxOpen() then
        local snapshot = ns.ReadInbox()
        local canCheck, seconds = "missing", nil
        if api.CanCheckInbox then
            canCheck, seconds = api.CanCheckInbox()
        end
        lines[#lines + 1] = string_format("inbox: %d mails shown (numItems), %d on the server (totalItems), "
            .. "CanCheckInbox %s (%s s)", snapshot.shown, snapshot.total, ShowValue(canCheck), ShowValue(seconds))
        lines[#lines + 1] = "stack room: " .. RoomText(snapshot)
        -- the selection (FRV-352), each entry with the mail it matches now
        if ns.SelectionLines then
            for _, line in ipairs(ns.SelectionLines(snapshot)) do
                lines[#lines + 1] = line
            end
        end
        local reasons = ReasonsNow(snapshot)
        for index, mail in ipairs(snapshot.mails) do
            if index > DEBUG_MAILS then
                lines[#lines + 1] = string_format("... %d more", snapshot.shown - DEBUG_MAILS)
                break
            end
            lines[#lines + 1] = MailText(mail, reasons[mail])
        end
    else
        lines[#lines + 1] = "inbox: not open"
    end
    for _, line in ipairs(lines) do
        print("  " .. COLOR.YELLOW .. line .. "|r")
    end
end

local function EnableAddon()
    ns.SetAddonEnabled(true)
end

local function DisableAddon()
    ns.SetAddonEnabled(false)
end

local function CollectGold()
    ns.Start("gold")
end

local function CollectItems()
    ns.Start("items")
end

local function CollectAll()
    ns.Start("all")
end

local function CollectSelected()
    ns.Start("selected")
end

-- /fem clear: the selection emptied
local function ClearCommand()
    local count = ns.ClearSelection and ns.ClearSelection() or 0
    if count > 0 then
        ns.Print(string_format(L.SELECTION_CLEARED, count, count == 1 and L.MAIL or L.MAILS))
    else
        ns.Print(L.NOTHING_SELECTED)
    end
end

local function StopCommand()
    if not ns.Stop("stopped") then
        ns.Print(L.NOT_RUNNING)
    end
end

local function KeepCommand(value)
    if not ns.SetKeep(value) then
        ns.PrintError(string_format(L.ERROR_INVALID_VALUE, value, "keep", L.ERROR_KEEP_RANGE))
        return
    end
    ns.Print(L.KEEP_SET, tostring(db.keepFree))
end

-- "on" -> true, "off" -> false, anything else nil
local function OnOff(value)
    if value == "on" then
        return true
    elseif value == "off" then
        return false
    end
    return nil
end

-- /fem stacks <on|off> and /fem refresh <on|off>: a boolean option
local function OptionCommand(key, subcommand, setText)
    return function(value)
        local on = OnOff(value)
        if on == nil then
            ns.PrintError(string_format(L.ERROR_INVALID_VALUE, value, subcommand, L.ERROR_ON_OFF))
            return
        end
        ns.SetOption(key, on)
        ns.Print(setText, on and L.ON or L.OFF)
    end
end

-- /fem types: every mail type with on / off
local function TypesCommand()
    ns.Print(L.TYPES_HEADER)
    for _, kind in ipairs(ns.KINDS) do
        print(string_format("  %s%s %s- %s: %s%s|r", COLOR.ORANGE, kind, COLOR.YELLOW, ns.KindLabel(kind), COLOR.ORANGE,
            ns.IsKindOn(kind) and L.ON or L.OFF))
    end
end

-- /fem type <type> <on|off>
local function TypeCommand(rawArgs)
    local kind, value = strsplit(" ", rawArgs)
    local known = false
    for _, name in ipairs(ns.KINDS) do
        if name == kind then
            known = true
        end
    end
    if not known then
        ns.PrintError(string_format(L.ERROR_INVALID_VALUE, kind, "type", L.ERROR_TYPE_NAME))
        return
    end
    local on = OnOff(value)
    if on == nil then
        ns.PrintError(string_format(L.ERROR_INVALID_VALUE, value, "type", L.ERROR_ON_OFF))
        return
    end
    ns.SetKind(kind, on)
    ns.Print(string_format(L.TYPE_SET, ns.KindLabel(kind)), on and L.ON or L.OFF)
end

local function OpenOptions()
    if ns.OpenSettings then
        ns.OpenSettings()
    end
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["gold"] = { handler = CollectGold, args = 0 },
    ["items"] = { handler = CollectItems, args = 0 },
    ["all"] = { handler = CollectAll, args = 0 },
    ["selected"] = { handler = CollectSelected, args = 0 },
    ["clear"] = { handler = ClearCommand, args = 0 },
    ["stop"] = { handler = StopCommand, args = 0 },
    ["keep"] = { handler = KeepCommand, args = 1 },
    ["stacks"] = { handler = OptionCommand("stacks", "stacks", L.STACKS_SET), args = 1 },
    ["refresh"] = { handler = OptionCommand("refresh", "refresh", L.REFRESH_SET), args = 1 },
    ["types"] = { handler = TypesCommand, args = 0 },
    ["type"] = { handler = TypeCommand, args = 2 },
    ["options"] = { handler = OpenOptions, args = 0 },
    ["debug"] = { handler = PrintDebug, args = 0 },
    ["help"] = { handler = PrintHelp, args = 0 }
}

-- /fem: without a subcommand it shows the help
SLASH_FEM1 = SLASH_COMMAND
SlashCmdList["FEM"] = function(msg)
    if not db then
        return
    end
    local normalizedMsg = string_lower(strtrim(msg or ""))
    if normalizedMsg == "" then
        PrintHelp()
        return
    end

    local subcommand, rawArgs = strsplit(" ", normalizedMsg, 2)
    local command = SUBCOMMANDS[subcommand]
    rawArgs = strtrim(rawArgs or "")

    if not command then
        ns.PrintError(string_format(L.ERROR_UNKNOWN_COMMAND, subcommand, SLASH_COMMAND))
        return
    end

    local argCount = rawArgs == "" and 0 or select("#", strsplit(" ", rawArgs))
    if argCount ~= command.args then
        ns.PrintError(string_format(L.ERROR_ARGUMENT_COUNT, subcommand, tostring(command.args)))
        return
    end

    command.handler(rawArgs)
end
