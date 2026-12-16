local _, ns = ...

-- The pure logic of a collection, no game calls (tested in tests/foreverenhancedmailbox/core_test.lua): the type of
-- a mail (the player reads "mail types", the code and the saved settings call them kinds), which mail and slot the
-- next step takes (the mail types switched on, the free bag slots rule, stacks topped up at the limit), what a step's
-- answer means, what waits in the inbox, whether a run waits for the next inbox list, the selection of mails (a mail's
-- identity, matching it to the inbox), which bags count as normal bags, the color of an inbox row by the days its mail
-- has left, and the texts (money, the chat lines of a run, the Shift+click hint). The inbox comes in as a snapshot
-- read by ForeverEnhancedMailbox.lua:
--   { shown, total, mails = { { index, sender, subject, money, cod, isGM, itemCount, daysLeft, firstLink,
--     firstQuantity, unsafe, noIdentity, kind, selected, items = { { slot, itemID, count, name }, ... } (slot 16 down to 1),
--     slots = { [slot] = item } }, ... } }
-- A mail is "unsafe" when a value the decisions need was secret or missing: it is never touched. "noIdentity": its
-- days left or first item (its link or count) could not be read, so it cannot be selected. "selected": its entry in the selection, set by
-- ns.PruneSelection.
-- The modes of a run: "gold" (the money), "items" (the items), "all" (the money, then the items of each mail; FRV-351)
-- and "selected" (everything of the selected mails; FRV-352).

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local tostring = tostring
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local string_format = string.format
local string_upper = string.upper
local string_lower = string.lower
local table_concat = table.concat
local table_remove = table.remove

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}
ns.COLOR = COLOR

-- Attachment slots of a received mail (ATTACHMENTS_MAX_RECEIVE in Blizzard's MailFrame.lua)
ns.SLOTS = 16
-- Keep free bag slots: 0 to 20 (0 = until the bags are full)
ns.KEEP_MIN, ns.KEEP_MAX = 0, 20
-- Expiration warning threshold in days (FRV-657): a mail with at least that many left is green, below it orange, red
-- under one day
ns.EXPIRE_MIN, ns.EXPIRE_MAX = 1, 29
-- A mail whose target is still there after this many answers in a row is passed over for the rest of the run
ns.MAX_TRIES = 2
-- The mail types a run takes from (FRV-348; "kinds" in the code and in the saved settings), in the order of the menu,
-- the settings page and /fem types
ns.KINDS = { "sold", "won", "expired", "cancelled", "outbid", "other" }
-- The mails the inbox shows at most (MAX_INBOX_SIZE, a local of Blizzard's MailFrame.lua): it asks the server for the
-- next list only while it shows fewer (FRV-350)
ns.MAX_INBOX = 100
-- Seconds a run waits for the next inbox list at least, and when the game names no wait
ns.MIN_WAIT, ns.DEFAULT_WAIT = 2, 60
-- Seconds past the wait after which a run that got no new list stops
ns.REFRESH_GRACE = 15
-- Seconds the days left of a selected mail may move and it is still that mail (FRV-352): the server sends daysLeft
-- with each inbox list, so the value steps from one list to the next, not between reads of one list
ns.SELECT_DRIFT = 600

--------------------------------------------------------------------------------
-- Texts
--------------------------------------------------------------------------------

-- Copper as "12g 34s 56c" (parts that are 0 left out, "0c" for nothing)
function ns.FormatMoney(copper)
    if type(copper) ~= "number" or copper <= 0 then
        return "0c"
    end
    copper = math_floor(copper)
    local gold = math_floor(copper / 10000)
    local silver = math_floor((copper % 10000) / 100)
    local rest = copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "g" end
    if silver > 0 then parts[#parts + 1] = silver .. "s" end
    if rest > 0 then parts[#parts + 1] = rest .. "c" end
    return table_concat(parts, " ")
end

-- A value in orange inside a yellow chat line
local function Value(value)
    return COLOR.ORANGE .. tostring(value) .. COLOR.YELLOW
end
ns.Value = Value

-- "1 mail" / "9 mails" with the number in orange
local function Count(number, one, many)
    return Value(number) .. " " .. (number == 1 and one or many)
end
ns.Count = Count

-- A whole number from 0 to 20 for "Keep free bag slots", or nil
function ns.CleanKeep(value)
    if type(value) == "string" then
        if not value:match("^%d+$") then
            return nil
        end
        value = tonumber(value)
    end
    if type(value) ~= "number" or value ~= value or value ~= math_floor(value) then
        return nil
    end
    if value < ns.KEEP_MIN or value > ns.KEEP_MAX then
        return nil
    end
    return value
end

-- A whole number (or its text, also a negative one) moved to the nearest end of a range when it lies outside it
-- (0 -> 1, 30 -> 29 for 1 to 29); nil for anything else
function ns.ClampNumber(value, low, high)
    if type(value) == "string" then
        value = value:match("^%s*%-?%d+%s*$") and tonumber(value) or nil
    end
    if type(value) ~= "number" or value ~= value or value ~= math_floor(value) then
        return nil
    end
    return math_max(low, math_min(high, value))
end

-- The keys of GetModifiedClick ("SHIFT", "ALT-CTRL", ...) as the player reads them ("Shift", "Alt+Ctrl"); nil when
-- no key is set ("NONE")
local KEY_NAMES = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt", META = "Cmd" }
function ns.ModifierText(modifier)
    if type(modifier) ~= "string" or modifier == "" or string_upper(modifier) == "NONE" then
        return nil
    end
    local names = {}
    for key in modifier:gmatch("[^%-]+") do
        local upper = string_upper(key)
        names[#names + 1] = KEY_NAMES[upper] or (upper:sub(1, 1) .. string_lower(upper:sub(2)))
    end
    return table_concat(names, "+")
end

-- The line an inbox row's tooltip gets: a COD mail says how to pay, a mail with money or items names the modified
-- click that takes all of it (Blizzard's own InboxFrame_OnModifiedClick); "cod" or "take" as the second value
function ns.HintLine(mail, modifierText)
    if type(mail) ~= "table" then
        return nil
    end
    if type(mail.cod) == "number" and mail.cod > 0 then
        return L.HINT_COD, "cod"
    end
    local money = type(mail.money) == "number" and mail.money or 0
    local itemCount = type(mail.itemCount) == "number" and mail.itemCount or 0
    if modifierText and (money > 0 or itemCount > 0) then
        return string_format(L.HINT_TAKE, modifierText), "take"
    end
    return nil
end

--------------------------------------------------------------------------------
-- Normal bags (FRV-656) and row colors (FRV-657)
--------------------------------------------------------------------------------

-- Whether free room in a bag counts: only a normal bag, one that holds any item. A quiver, an ammo pouch, a soul bag
-- or a profession bag reports a bag family other than 0; a reagent bag may report 0 like a normal bag, so the bag's
-- own item decides too: a normal bag is item class 1 (container), subclass 0 (both nil for the backpack, which is no
-- item, and when the item could not be read: then the family alone decides)
function ns.IsNormalBag(family, classID, subclassID)
    if family ~= 0 then
        return false
    end
    return classID == nil or (classID == 1 and (subclassID == nil or subclassID == 0))
end

-- The color of a row by the days its mail has left and the warning threshold: "green" (at least the threshold),
-- "orange" (from 1 day up to it), "red" (less than 1 day); nil when the days are no number
function ns.ExpiryBand(daysLeft, threshold)
    if type(daysLeft) ~= "number" or daysLeft ~= daysLeft then
        return nil
    end
    if daysLeft < 1 then
        return "red"
    end
    return daysLeft >= threshold and "green" or "orange"
end

-- The color a row gets with the settings as they are: none with rowColors off, no green with rowColorsExpiring on
function ns.RowBand(daysLeft, settings)
    if not settings.rowColors then
        return nil
    end
    local band = ns.ExpiryBand(daysLeft, settings.expireDays)
    if band == "green" and settings.rowColorsExpiring then
        return nil
    end
    return band
end

--------------------------------------------------------------------------------
-- The kind of a mail (FRV-348)
--------------------------------------------------------------------------------

-- A subject format of the client ("Auction expired: %s") as a pattern that matches the subjects it makes, or nil
-- (the way ForeverMarket's mail log reads the AH subjects)
function ns.PatternFromFormat(format)
    if type(format) ~= "string" then
        return nil
    end
    local before, after = format:match("^(.-)%%s(.*)$")
    if not before then
        return nil
    end
    local function Escape(text)
        return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
    end
    return "^" .. Escape(before) .. "(.+)" .. Escape(after) .. "$"
end

-- The subjects tried after the invoice, in this order (sold and won only when the mail has no invoice type)
local SUBJECT_KINDS = { "expired", "cancelled", "outbid", "sold", "won" }

-- The kind of a mail: its invoice type first ("seller", and a pending sale's "seller_temp_invoice": sold; "buyer":
-- won), then its subject against patterns ({ [kind] = ns.PatternFromFormat(...) }); "other" for any other mail and
-- for a value that could not be read (nil: a secret value is passed in as nil)
function ns.KindOf(invoiceType, subject, patterns)
    if invoiceType == "seller" or invoiceType == "seller_temp_invoice" then
        return "sold"
    end
    if invoiceType == "buyer" then
        return "won"
    end
    if type(subject) == "string" and type(patterns) == "table" then
        for _, kind in ipairs(SUBJECT_KINDS) do
            local pattern = patterns[kind]
            if pattern and subject:match(pattern) then
                return kind
            end
        end
    end
    return "other"
end

-- The mail types switched on, every one a boolean (a broken or missing value takes its default: on)
function ns.CleanKinds(value)
    local kinds = {}
    for _, kind in ipairs(ns.KINDS) do
        kinds[kind] = not (type(value) == "table" and value[kind] == false)
    end
    return kinds
end

-- A mail of a kind the run takes from (no kinds given: every kind)
local function KindOn(kinds, mail)
    return type(kinds) ~= "table" or kinds[mail.kind or "other"] ~= false
end
ns.KindOn = KindOn

--------------------------------------------------------------------------------
-- Which mail a step takes from
--------------------------------------------------------------------------------

-- A mail a collection may touch at all: every value read, not from a GM, not COD
local function Usable(mail)
    return not mail.unsafe and mail.isGM ~= true and mail.cod == 0
end
ns.Usable = Usable

-- The target of a money take and of an item take, the same for the same mail whatever its index
function ns.MoneyKey(mail)
    return table_concat({ "m", mail.sender or "", mail.subject or "", tostring(mail.money) }, "\001")
end

function ns.ItemKey(mail, item)
    return table_concat({ "i", mail.sender or "", mail.subject or "", tostring(item.slot), tostring(item.itemID),
        tostring(item.count) }, "\001")
end

-- A target the run passes over: identical mails (the same AH sale or win) share a key, so the run counts, top down
-- among the mails that hold it, as many of them as got stuck (run.skip[key]) and passes over only those; seen
-- counts the mails of each key one walk through the inbox has met so far
local function Passed(run, key, seen)
    seen[key] = (seen[key] or 0) + 1
    return run ~= nil and seen[key] <= (run.skip[key] or 0)
end

-- An item of a mail the run still takes (not an item whose MAIL_FAILED came, not a stuck target)
local function Takeable(run, mail, item, seen)
    if run and item.itemID and run.failed[item.itemID] then
        return false
    end
    return not Passed(run, ns.ItemKey(mail, item), seen)
end

-- The money of a mail the run still takes
local function MoneyTakeable(run, mail, seen)
    return mail.money > 0 and not Passed(run, ns.MoneyKey(mail), seen)
end

-- An attachment that fits whole into one stack the bags hold (room: item ID -> the largest room of one stack)
local function Fits(room, item)
    return type(room) == "table" and item.itemID ~= nil and (room[item.itemID] or 0) >= (item.count or 1)
end
ns.Fits = Fits

-- A mail a run of the mode takes from: a selected one (mode "selected": the kinds do not count, the player picked
-- it), else one of the types switched on
local function Wanted(mode, kinds, mail)
    if mode == "selected" then
        return type(mail.selected) == "table"
    end
    return KindOn(kinds, mail)
end

-- The next step of a run, from the top of the list down, only from mails the mode takes (Wanted: run.kinds, or the
-- selected mails):
--   { action = "money", index, mail, key } the money of the first usable mail that has some (modes "gold", "all",
--     "selected"; in the last two before the items of that mail)
--   { action = "item", index, slot, item, mail, key, topUp } the highest slot of the first usable mail with an item
--     (modes "items", "all", "selected") while the free bag slots are above keep; at the limit only an item that
--     fits whole into one stack the bags hold (room, nil while that rule is off: FRV-349), then topUp is true; the
--     money of the mails below is still taken (gold needs no slot)
--   { action = "bags" } items are left but none may be taken at the limit; { action = "done" } nothing left
function ns.NextStep(snapshot, mode, run, freeSlots, keep, room)
    local kinds = run and run.kinds
    local atLimit = type(freeSlots) ~= "number" or freeSlots <= (keep or 0)
    local takesMoney, takesItems = mode ~= "items", mode ~= "gold"
    local left = false
    local seen = {}
    for _, mail in ipairs(snapshot.mails) do
        if Usable(mail) and Wanted(mode, kinds, mail) then
            if takesMoney and MoneyTakeable(run, mail, seen) then
                return { action = "money", index = mail.index, mail = mail, key = ns.MoneyKey(mail) }
            end
            if takesItems then
                for _, item in ipairs(mail.items) do
                    if Takeable(run, mail, item, seen) then
                        local topUp = atLimit and Fits(room, item)
                        if not atLimit or topUp then
                            return { action = "item", index = mail.index, slot = item.slot, item = item, mail = mail,
                                key = ns.ItemKey(mail, item), topUp = topUp or nil }
                        end
                        left = true
                    end
                end
            end
        end
    end
    if left then
        return { action = "bags" }
    end
    return { action = "done" }
end

-- What the modes "all" and "selected" find in a mail: its money and its items (the same counts as for one mode)
local function WaitingBoth(result, run, mail, seen, room)
    local got = false
    if mail.money > 0 then
        if MoneyTakeable(run, mail, seen) then
            result.gold = result.gold + mail.money
            got = true
        else
            result.failedMoney = result.failedMoney + 1
        end
    end
    local items = 0
    for _, item in ipairs(mail.items) do
        if Takeable(run, mail, item, seen) then
            items = items + 1
            if not Fits(room, item) then
                result.needSlot = result.needSlot + 1
            end
        else
            result.failedItems = result.failedItems + 1
        end
    end
    if items > 0 then
        result.items = result.items + items
        result.itemMails = result.itemMails + 1
    end
    if got or items > 0 then
        result.mails = result.mails + 1
    end
end

-- What waits in the inbox for a mode (the menu's entries, the end of a run), from the types switched on (kinds, else
-- run.kinds; none: every kind) or, in mode "selected", from the selected mails:
--   amount: copper (gold) or items; mails: the usable mails that hold it; cod, gm: mails left alone that hold what
--   the mode takes; off: usable mails of a kind switched off that hold it; failed: what the run could not take (items,
--   or mails whose money it skipped); needSlot: the items of amount that fit into no stack (room as in NextStep;
--   nil: all of them)
--   the modes "all" and "selected" (amount and failed stay 0): gold, items, itemMails (the mails that hold the
--   items), failedMoney (mails whose money the run skipped), failedItems; mails: the mails that hold either
function ns.Waiting(snapshot, mode, run, kinds, room)
    kinds = kinds or (run and run.kinds)
    local both = mode == "all" or mode == "selected"
    local result = { amount = 0, mails = 0, cod = 0, gm = 0, off = 0, failed = 0, needSlot = 0 }
    if both then
        result.gold, result.items, result.itemMails, result.failedMoney, result.failedItems = 0, 0, 0, 0, 0
    end
    local seen = {}
    for _, mail in ipairs(snapshot.mails) do
        local holds
        if both then
            holds = mail.money > 0 or #mail.items > 0
        else
            holds = (mode == "gold" and mail.money > 0) or (mode ~= "gold" and #mail.items > 0)
        end
        -- a selected run counts only the selected mails (COD, GM and secret mail cannot be selected)
        if mode == "selected" and not Wanted(mode, kinds, mail) then
            holds = false
        end
        if holds and not mail.unsafe then
            if mail.isGM == true then
                result.gm = result.gm + 1
            elseif mail.cod ~= 0 then
                result.cod = result.cod + 1
            elseif not Wanted(mode, kinds, mail) then
                result.off = result.off + 1
            elseif both then
                WaitingBoth(result, run, mail, seen, room)
            elseif mode == "gold" then
                if MoneyTakeable(run, mail, seen) then
                    result.amount = result.amount + mail.money
                    result.mails = result.mails + 1
                else
                    result.failed = result.failed + 1
                end
            else
                local taken = 0
                for _, item in ipairs(mail.items) do
                    if Takeable(run, mail, item, seen) then
                        taken = taken + 1
                        if not Fits(room, item) then
                            result.needSlot = result.needSlot + 1
                        end
                    else
                        result.failed = result.failed + 1
                    end
                end
                if taken > 0 then
                    result.amount = result.amount + taken
                    result.mails = result.mails + 1
                end
            end
        end
    end
    return result
end

--------------------------------------------------------------------------------
-- The selection (FRV-352): mails picked with the checkbox on their inbox row
--------------------------------------------------------------------------------

-- Why a mail cannot be selected: "unread" (a value could not be read), "gm", "cod", "empty" (nothing to take); nil
-- when it can
function ns.SelectBlock(mail)
    if mail.unsafe then
        return "unread"
    end
    if mail.isGM == true then
        return "gm"
    end
    if mail.cod ~= 0 then
        return "cod"
    end
    if mail.noIdentity or type(mail.daysLeft) ~= "number" then
        return "unread"
    end
    if mail.money <= 0 and mail.itemCount <= 0 then
        return "empty"
    end
    return nil
end

-- A mail's identity, what its header says (sender, subject, money, COD, item count, the first item's link and count,
-- days left): the selection follows the mail by it, not by its index. The index where it was seen last only breaks a
-- tie between two mails of the same identity
function ns.Identity(mail)
    return { sender = mail.sender, subject = mail.subject, money = mail.money, cod = mail.cod,
        itemCount = mail.itemCount, firstLink = mail.firstLink, firstQuantity = mail.firstQuantity,
        daysLeft = mail.daysLeft, index = mail.index }
end

-- Two gaps of days left closer than a second are a tie
local TIE = 1 / 86400

-- The list is in transit: no mail shown while the server holds some (the selection is not matched to it)
function ns.InTransit(snapshot)
    return snapshot.shown == 0 and snapshot.total > 0
end

-- The days left of two readings are those of one mail (within SELECT_DRIFT)
local function Near(a, b)
    return type(a) == "number" and type(b) == "number" and math_abs(a - b) * 86400 <= ns.SELECT_DRIFT
end

-- The part of the identity a take does not change: sender, subject, COD and days left
local function SameMail(entry, mail)
    return mail.sender == entry.sender and mail.subject == entry.subject and mail.cod == entry.cod
        and Near(mail.daysLeft, entry.daysLeft)
end

-- The part a take changes: the money, the item count, the first item and its count
local function SameContent(entry, mail)
    return mail.money == entry.money and mail.itemCount == entry.itemCount and mail.firstLink == entry.firstLink
        and mail.firstQuantity == entry.firstQuantity
end

-- How far a mail sits from where the entry's mail was seen last (0 without an index)
local function IndexDistance(entry, mail)
    if type(entry.index) ~= "number" or type(mail.index) ~= "number" then
        return 0
    end
    return math_abs(mail.index - entry.index)
end

-- Match the selection to the mails of the inbox: each entry, in the order they were ticked, to the selectable mail of
-- its identity that no entry before it took, the nearest days left first; on a tie (two mails of one identity sent
-- in the same moment) the mail nearest to where the entry's mail was seen last, so a tick on the lower of two such
-- mails stays on it and a run never moves over to the other. Returns mail -> entry
function ns.MatchSelection(selection, mails)
    local byMail = {}
    for _, entry in ipairs(selection) do
        local best, bestGap, bestDistance
        for _, mail in ipairs(mails) do
            if not byMail[mail] and ns.SelectBlock(mail) == nil and SameMail(entry, mail) and SameContent(entry, mail) then
                local gap = math_abs(mail.daysLeft - entry.daysLeft)
                local distance = IndexDistance(entry, mail)
                if not best or gap < bestGap - TIE or (gap <= bestGap + TIE and distance < bestDistance) then
                    best, bestGap, bestDistance = mail, gap, distance
                end
            end
        end
        if best then
            byMail[best] = entry
        end
    end
    return byMail
end

-- Look at the inbox with the selection: an entry that matches no mail drops out (its mail left, changed or emptied),
-- the others take their mail's days left (it steps from list to list) and index; each matched mail gets
-- mail.selected = its entry. Returns mail -> entry
function ns.PruneSelection(selection, mails)
    local byMail = ns.MatchSelection(selection, mails)
    local matched = {}
    for mail, entry in pairs(byMail) do
        matched[entry] = mail
    end
    local i = 1
    while i <= #selection do
        local mail = matched[selection[i]]
        if mail then
            selection[i].daysLeft, selection[i].index = mail.daysLeft, mail.index
            mail.selected = selection[i]
            i = i + 1
        else
            table_remove(selection, i)
        end
    end
    return byMail
end

-- A mail at or above index left the inbox: the mails below index moved up one, so do the indexes the entries keep
local function ShiftBelow(selection, index)
    for _, other in ipairs(selection) do
        if type(other.index) == "number" and other.index > index then
            other.index = other.index - 1
        end
    end
end

-- After a take of a selected run worked: the entry follows its mail, found at the take's index or one above (a mail
-- above it left) with its money gone (a money take) or one item less (an item take); it leaves the selection when
-- that mail is empty or not found (the server removed it). An identical mail that moved up holds what ours held
-- before, so it is never taken for ours. With shown (the mails shown now) below last.shown and the mail no longer at
-- the take's index, a mail at or above that index left: the other entries' indexes below it move up one, so the tie
-- of ns.MatchSelection keeps each on its own mail and never moves it to an unselected twin below (FRV-363). Returns
-- true when the entry stays
function ns.FollowSelected(selection, entry, mails, last, shown)
    local function After(mail)
        if not (mail and SameMail(entry, mail)) then
            return false
        end
        if last.kind == "money" then
            return mail.money == 0 and mail.itemCount == entry.itemCount
        end
        return mail.money == entry.money and mail.itemCount == entry.itemCount - 1
    end
    local found
    if After(mails[last.index]) then
        found = mails[last.index]
    elseif After(mails[last.index - 1]) then
        found = mails[last.index - 1]
    end
    if type(shown) == "number" and type(last.shown) == "number" and shown < last.shown
        and found ~= mails[last.index] then
        ShiftBelow(selection, last.index)
    end
    if found and (found.money > 0 or found.itemCount > 0) then
        entry.money, entry.itemCount, entry.daysLeft, entry.index = found.money, found.itemCount, found.daysLeft,
            found.index
        entry.firstLink, entry.firstQuantity = found.firstLink, found.firstQuantity
        return true
    end
    for i, other in ipairs(selection) do
        if other == entry then
            table_remove(selection, i)
            break
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- Waiting for the next inbox list (FRV-350)
--------------------------------------------------------------------------------

-- Whether a run whose shown list holds nothing more for it waits for the next list: the option is on, the server
-- holds more than the inbox shows, and the inbox shows fewer than it can (Blizzard's inbox asks for a list only then)
function ns.ShouldWait(snapshot, refreshOn)
    return refreshOn == true and snapshot.total > snapshot.shown and snapshot.shown < ns.MAX_INBOX
end

-- The seconds a run waits for the next list: C_Mail.CanCheckInbox()'s secondsUntilAllowed, at least MIN_WAIT;
-- DEFAULT_WAIT when the game says no without a readable number
function ns.WaitSeconds(canCheck, seconds)
    if type(seconds) ~= "number" or seconds ~= seconds or seconds < 0 then
        return canCheck == true and ns.MIN_WAIT or ns.DEFAULT_WAIT
    end
    return math_max(ns.MIN_WAIT, math_ceil(seconds))
end

-- What a waiting run does at a check, from its wait { start, seconds, shown, checked }, the time, the inbox now, the
-- step NextStep finds in it and C_Mail.CanCheckInbox():
--   "resume" a step to take; "bags" items left at the bag limit; "end" the server holds no more, or a new list came
--   (more mails shown) without anything for the run; "timeout" no new list within the wait and REFRESH_GRACE;
--   "check" call CheckInbox() (after the wait, while the game allows it, once per wait); "wait"
function ns.WaitNext(wait, now, snapshot, step, canCheck)
    if step.action == "money" or step.action == "item" then
        return "resume"
    end
    if step.action == "bags" then
        return "bags"
    end
    if snapshot.total <= snapshot.shown or snapshot.shown > wait.shown then
        return "end"
    end
    if now >= wait.start + wait.seconds + ns.REFRESH_GRACE then
        return "timeout"
    end
    if not wait.checked and canCheck == true and now >= wait.start + wait.seconds then
        return "check"
    end
    return "wait"
end

-- The chat line of a run that starts to wait (without the [FEM] prefix)
function ns.WaitLine(more, seconds, slashCommand)
    return string_format(L.WAITING, Value(more), more == 1 and L.MAIL or L.MAILS, Value(seconds), slashCommand)
end

--------------------------------------------------------------------------------
-- A run and the answers to its steps
--------------------------------------------------------------------------------

-- A new run of a mode ("gold" or "items")
function ns.NewRun(mode)
    return {
        mode = mode,
        gold = 0, items = 0, mails = 0, startMails = 0, steps = 0, stacked = 0, lists = 1,
        failed = {}, tries = {}, skip = {}
    }
end

-- What the answer to a take was, read once the command is no longer pending:
--   last: the step as it was called { kind = "money" | "item", index, slot, itemID, count, money, sender, subject,
--   shown }; mailNow: the mail at that index now (nil when gone); shownNow: the mails the inbox shows now;
--   signals: { success = MAIL_SUCCESS came, failed = MAIL_FAILED came, moneyDelta = GetMoney() now less before }
-- "failed" (MAIL_FAILED), "success" (the target is gone, or the game said so), "noeffect" (it is still there)
function ns.Outcome(last, mailNow, shownNow, signals)
    signals = signals or {}
    if signals.failed then
        return "failed"
    end
    if signals.success then
        return "success"
    end
    if type(shownNow) == "number" and shownNow < last.shown then
        -- a mail left the inbox (an emptied mail the server removed)
        return "success"
    end
    if not mailNow or mailNow.sender ~= last.sender or mailNow.subject ~= last.subject then
        return "success"
    end
    if last.kind == "money" then
        if (type(signals.moneyDelta) == "number" and signals.moneyDelta > 0) or mailNow.money ~= last.money then
            return "success"
        end
        return "noeffect"
    end
    local item = mailNow.slots[last.slot]
    if not item or item.itemID ~= last.itemID or item.count ~= last.count then
        return "success"
    end
    return "noeffect"
end

-- Count a step's answer into the run: what was collected and from how many mails; an item of a MAIL_FAILED is
-- skipped for the rest of the run, and a mail whose target is still there after MAX_TRIES answers in a row is passed
-- over for the rest of it (never retried in a loop; an identical mail below it gets its own tries)
function ns.RecordOutcome(run, last, outcome, mailLeft, failedItemID)
    if outcome == "success" then
        -- the tries count the answers in a row without effect: the next mail of this key starts again
        run.tries[last.key] = nil
        if last.kind == "money" then
            run.gold = run.gold + last.money
        else
            run.items = run.items + 1
        end
        local previous = run.lastMail
        if not previous or previous.index ~= last.index or previous.sender ~= last.sender
            or previous.subject ~= last.subject then
            run.mails = run.mails + 1
        end
        -- a mail that left the inbox makes the next one at its index a new mail
        if mailLeft then
            run.lastMail = nil
        else
            run.lastMail = { index = last.index, sender = last.sender, subject = last.subject }
        end
        return
    end
    if outcome == "failed" and last.kind == "item" then
        run.failed[failedItemID or last.itemID or 0] = true
        return
    end
    -- no effect (or a failed money take): one more try of this target
    run.tries[last.key] = (run.tries[last.key] or 0) + 1
    if run.tries[last.key] >= ns.MAX_TRIES then
        run.skip[last.key] = (run.skip[last.key] or 0) + 1
        run.tries[last.key] = nil
    end
end

--------------------------------------------------------------------------------
-- The chat line of a run
--------------------------------------------------------------------------------

-- One line for the end of a run (without the [FEM] prefix):
--   info: { mode, gold, items, mails, startMails, reason = nil (done) | "bags" | a stop text, free, keep,
--   left = ns.Waiting at the end, shown, total, unanswered, stacked (items that went into stacks at the limit),
--   stacks (the stack rule was on for the run), netted (its safety net turned it off), lists (inbox lists gone
--   through) }
--   The modes "all" and "selected" name the gold and the items ("12g and 18 items"); "selected" counts its mails as
--   "selected mails"
function ns.SummaryLine(info)
    local mode = info.mode
    local both = mode == "all" or mode == "selected"
    local left = info.left or {}
    local leftAmount, leftMails = left.amount or 0, left.mails or 0
    if both then
        leftAmount, leftMails = left.items or 0, left.itemMails or 0
    end
    local mailOne, mailMany = L.MAIL, L.MAILS
    if mode == "selected" then
        mailOne, mailMany = L.SELECTED_MAIL, L.SELECTED_MAILS
    end
    local gold, items
    if mode ~= "items" and (info.gold or 0) > 0 then
        gold = Value(ns.FormatMoney(info.gold))
    end
    if mode ~= "gold" and (info.items or 0) > 0 then
        items = Count(info.items, L.ITEM, L.ITEMS)
        if (info.stacked or 0) > 0 then
            items = items .. " " .. string_format(L.INTO_STACKS, Value(info.stacked))
        end
    end
    local collected = gold or items
    if gold and items then
        collected = string_format(L.GOLD_AND_ITEMS, gold, items)
    end

    local line
    if collected then
        local mails = info.mails or 0
        if info.reason and info.reason ~= "bags" then
            local of = info.startMails or 0
            if of < mails then
                of = mails
            end
            line = string_format(L.COLLECTED_OF, collected, Value(mails), Count(of, mailOne, mailMany))
        else
            line = string_format(L.COLLECTED, collected, Count(mails, mailOne, mailMany))
        end
        if (info.lists or 1) > 1 then
            line = line .. string_format(L.IN_LISTS, Value(info.lists))
        end
    else
        line = info.reason and L.NOTHING_COLLECTED or L.NOTHING_TO_COLLECT
    end

    local clauses = {}
    if (left.cod or 0) > 0 then
        clauses[#clauses + 1] = string_format(L.COD_SKIPPED, Value(left.cod), left.cod == 1 and L.MAIL or L.MAILS)
    end
    if (left.gm or 0) > 0 then
        clauses[#clauses + 1] = string_format(L.GM_SKIPPED, Value(left.gm), left.gm == 1 and L.MAIL or L.MAILS)
    end
    if (left.off or 0) > 0 then
        clauses[#clauses + 1] = string_format(left.off == 1 and L.TYPES_OFF_ONE or L.TYPES_OFF, Value(left.off))
    end
    if info.reason == "bags" then
        local itemsLeft = Count(leftAmount, L.ITEM, L.ITEMS)
        local mails = Count(leftMails, mailOne, mailMany)
        local verb = leftAmount == 1 and L.IS_LEFT or L.ARE_LEFT
        local clause
        if info.netted then
            clause = string_format(L.STOPPED_NETTED, itemsLeft, mails, verb)
        elseif (info.keep or 0) > 0 then
            clause = string_format(L.STOPPED_BAGS, Count(info.free or 0, L.BAG_SLOT, L.BAG_SLOTS), itemsLeft, mails,
                verb)
        else
            clause = string_format(L.STOPPED_BAGS_FULL, itemsLeft, mails, verb)
        end
        -- with the stack rule on: how many of the items left need a free slot (the others would top up a stack)
        if info.stacks and not info.netted and leftAmount > 0 then
            local need = left.needSlot or leftAmount
            local text
            if leftAmount == 1 then
                text = need >= 1 and L.NEED_SLOT_IT or L.NEED_SLOT_IT_FITS
            elseif need >= leftAmount then
                text = L.NEED_SLOT_NONE_FIT
            else
                text = string_format(need == 1 and L.NEED_SLOT_ONE or L.NEED_SLOT, Value(need))
            end
            clause = clause .. ", " .. text
        end
        clauses[#clauses + 1] = clause
    elseif info.reason then
        clauses[#clauses + 1] = string_format(L.STOPPED, info.reason)
    end
    if #clauses > 0 then
        line = line .. ", " .. table_concat(clauses, ", ")
    end
    line = line .. "."

    local failedMoney, failedItems = left.failedMoney or 0, left.failedItems or 0
    if not both then
        failedMoney = mode == "gold" and (left.failed or 0) or 0
        failedItems = mode ~= "gold" and (left.failed or 0) or 0
    end
    if failedMoney > 0 then
        line = line .. " " .. string_format(L.MONEY_FAILED, Count(failedMoney, mailOne, mailMany))
    end
    if failedItems > 0 then
        line = line .. " " .. string_format(L.ITEMS_FAILED, Count(failedItems, L.ITEM, L.ITEMS))
    end
    if info.unanswered then
        line = line .. " " .. L.UNANSWERED
    end
    local more = (info.total or 0) - (info.shown or 0)
    if more > 0 then
        line = line .. " " .. string_format(more == 1 and L.SERVER_MORE_ONE or L.SERVER_MORE, Value(more),
            more == 1 and L.MAIL or L.MAILS)
    end
    return line
end
