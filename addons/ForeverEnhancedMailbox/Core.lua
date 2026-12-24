local _, ns = ...

-- The pure logic of a collection, no game calls (tested in tests/foreverenhancedmailbox/core_test.lua): the type of
-- a mail (the player reads "mail types", the code and the saved settings call them kinds), which mail and slot the
-- next step takes (the mail types switched on, the free bag slots rule, stacks topped up at the limit), what a step's
-- answer means, what waits in the inbox, whether a run waits for the next inbox list, what a run remembers when one
-- comes in the middle of it, the selection of mails (a mail's identity, matching it to the inbox), which bags count as normal bags, the color of an inbox row by the days its mail
-- has left, and the texts (money, the chat lines of a run, the Shift+click hint). The inbox comes in as a snapshot
-- read by ForeverEnhancedMailbox.lua:
--   { shown, total, mails = { { index, sender, subject, money, cod, isGM, itemCount, daysLeft, firstLink,
--     firstQuantity, unsafe, noIdentity, kind, selected, items = { { slot, itemID, count, name }, ... } (slot 16 down to 1),
--     slots = { [slot] = item }, unread }, ... } }
-- "unread": the attachments its header counts and the game does not list (yet).
-- A mail is "unsafe" when a value the decisions need was secret or missing: it is never touched. "noIdentity": its
-- days left or first item (its link or count) could not be read, so it cannot be selected. "selected": its entry in the selection, set by
-- ns.PruneSelection.
-- The modes of a run: "gold" (the money), "items" (the items), "all" (the money, then the items of each mail; FRV-351)
-- and "selected" (everything of the selected mails; FRV-352).

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local next = next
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
-- What a run could not take or read is tried again once the rest is done (FRV-932): the seconds it waits before each of
-- these passes. Only a take that worked starts them again, so a run always ends
ns.RETRY_WAITS = { 1, 2, 4 }
-- Seconds the inbox gets to show what an answered take did (the game may answer before it updates the list)
ns.LATE_WAIT = 2
-- Seconds after its call that a take a run left without an effect is expected to show one at the latest (FRV-1048)
ns.OPEN_TAKE = 60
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

-- The mails with the same sender and subject (a mail or a take of one)
local function MailKey(mail)
    return (mail.sender or "") .. "\001" .. (mail.subject or "")
end

-- Why a target of a selected mail (slot: the item's, nil for the money) is left alone for the rest of the run because a
-- take was given up (ns.GiveUp), nil when it is not: that mail, and every identical one, which holds the same target. Once
-- that take shows after all, nothing tells which of them left, so the next take could be of one that is not selected.
-- The outcome of that take for its own target, "alike" for all the others: they were not tried (FRV-1048)
local function LikeGivenUp(run, mail, slot)
    local why
    for _, take in ipairs(run.owned) do
        if not take.ending then
            if take.entry == mail.selected and take.slot == slot then
                return take.why
            end
            if take.entry == mail.selected or take.kind == "money" and mail.money > 0 and ns.MoneyKey(mail) == take.key then
                why = "alike"
            end
            for _, item in ipairs(take.kind == "item" and mail.items or {}) do
                -- (an attachment the game has not named yet may be the same)
                local unread = (item.itemID == nil or take.itemID == nil) and item.slot == take.slot
                    and mail.sender == take.sender and mail.subject == take.subject
                if unread or ns.ItemKey(mail, item) == take.key then
                    why = "alike"
                end
            end
        end
    end
    return why
end

-- The run ended: the mails whose take was given up, and every one with the same sender and subject, lose their tick. Such
-- a take may still show, and nothing tells then which of them left: a tick would move to a mail that never had one.
-- counted: those counted at the end although the inbox still lists them (ns.CountConfirmed) and the one the end met
-- before its answer showed, the same goes for them
function ns.DropGivenUp(run, selection, counted)
    local like = {}
    for _, takes in ipairs({ run.owned, counted }) do
        for _, take in ipairs(takes) do
            like[MailKey(take)] = true
        end
    end
    for i = #selection, 1, -1 do
        if like[MailKey(selection[i])] then
            table_remove(selection, i)
        end
    end
end

-- Why this pass leaves a target alone, nil when it takes it. Identical mails (the same AH sale or win) share a key, so
-- the run counts, top down among the mails that hold it, as many of them as it could not take in this pass
-- (run.skip[key]) and passes over only those; seen counts the mails of each key one walk through the inbox has met.
-- A selected mail is known by its entry (mail.selected), so there it is that mail's own target; and while the effect
-- of one take is open (run.hold) every other target is "held": what changes in the inbox is then that take's doing,
-- so the run never moves over to an identical mail that is not selected
local function LeftAlone(run, mail, key, seen, slot)
    if not run then
        return nil
    end
    local entry = run.mode == "selected" and mail.selected
    if type(entry) == "table" then
        local hold = run.hold
        local given = LikeGivenUp(run, mail, slot)
        if given then
            -- (one the server refused before that was tried)
            return given == "alike" and run.denied[entry] and run.denied[entry][key] and "failed" or given
        end
        return run.dead[entry] and run.dead[entry][key] or run.passed[entry] and run.passed[entry][key]
            or hold and not (hold.last.entry == entry and hold.last.key == key) and "held" or nil
    end
    seen[key] = (seen[key] or 0) + 1
    return seen[key] <= (run.skip[key] or 0) and (run.why[key] or "noeffect") or nil
end

-- Why the run does not take an item now, nil when it does: "unread" (the game has not named the item yet; the last
-- pass takes it as it is), "failed" (the server refused it), "late" or "noeffect" (ns.Outcome), "alike" (LikeGivenUp)
local function ItemLeft(run, mail, item, seen)
    if run and item.itemID == nil and not run.asTheyAre then
        return "unread"
    end
    return LeftAlone(run, mail, ns.ItemKey(mail, item), seen, item.slot)
end

-- The same for the money of a mail that has some
local function MoneyLeft(run, mail, seen)
    return LeftAlone(run, mail, ns.MoneyKey(mail), seen)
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
            if takesMoney and mail.money > 0 and not MoneyLeft(run, mail, seen) then
                return { action = "money", index = mail.index, mail = mail, key = ns.MoneyKey(mail) }
            end
            if takesItems then
                for _, item in ipairs(mail.items) do
                    if not ItemLeft(run, mail, item, seen) then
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

-- Count what a usable mail holds for the mode into result (ns.Waiting)
local function WaitingIn(result, mode, run, mail, seen, room)
    local both = result.gold ~= nil
    -- what the run could not take: in a mode of its own as failed / refused, else apart for the money and the items
    local function Left(why, kind)
        if why == "alike" then
            result["alike" .. kind] = (result["alike" .. kind] or 0) + 1
            return
        end
        local failed, refused = "failed" .. (both and kind or ""), "refused" .. (both and kind or "")
        result[failed] = result[failed] + 1
        if why == "failed" then
            result[refused] = result[refused] + 1
        end
    end
    local gold, items = 0, 0
    if mode ~= "items" and mail.money > 0 then
        local why = MoneyLeft(run, mail, seen)
        if why then
            Left(why, "Money")
        else
            gold = mail.money
        end
    end
    if mode ~= "gold" then
        for _, item in ipairs(mail.items) do
            local why = ItemLeft(run, mail, item, seen)
            if why == "unread" then
                result.unread = result.unread + 1
            elseif why then
                Left(why, "Items")
            else
                items = items + 1
                if not Fits(room, item) then
                    result.needSlot = result.needSlot + 1
                end
            end
        end
        -- without a run (the menu) the header's count is what waits
        local unread = mail.unread or 0
        if run then
            result.unread = result.unread + unread
        else
            items, result.needSlot = items + unread, result.needSlot + unread
        end
    end
    if both then
        result.gold, result.items = result.gold + gold, result.items + items
        if items > 0 then
            result.itemMails = result.itemMails + 1
        end
    else
        result.amount = result.amount + gold + items
    end
    if gold > 0 or items > 0 then
        result.mails = result.mails + 1
    end
end

-- What waits in the inbox for a mode (the menu's entries, the end of a run), from the types switched on (kinds, else
-- run.kinds; none: every kind) or, in mode "selected", from the selected mails:
--   amount: copper (gold) or items; mails: the usable mails that hold it; cod, gm: mails left alone that hold what
--   the mode takes; off: usable mails of a kind switched off that hold it; failed: what the run could not take (items,
--   or mails whose money it could not take), refused: those of them the server refused; unread: attachments the run
--   could not read (without a run they count in amount); needSlot: the items of amount that fit into no stack (room as
--   in NextStep; nil: all of them)
--   the modes "all" and "selected" (amount, failed and refused stay 0): gold, items, itemMails (the mails that hold the
--   items), failedMoney, refusedMoney (mails), failedItems, refusedItems; mails: the mails that hold either;
--   alikeMoney (mails), alikeItems: not tried because of a take that was given up (LikeGivenUp), nil for none
function ns.Waiting(snapshot, mode, run, kinds, room)
    kinds = kinds or (run and run.kinds)
    local result = { amount = 0, mails = 0, cod = 0, gm = 0, off = 0, failed = 0, refused = 0, unread = 0, needSlot = 0 }
    if mode == "all" or mode == "selected" then
        result.gold, result.items, result.itemMails = 0, 0, 0
        result.failedMoney, result.failedItems, result.refusedMoney, result.refusedItems = 0, 0, 0, 0
    end
    local seen = {}
    for _, mail in ipairs(snapshot.mails) do
        local holds = (mode ~= "items" and mail.money > 0)
            or (mode ~= "gold" and (#mail.items > 0 or (mail.unread or 0) > 0))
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
            else
                WaitingIn(result, mode, run, mail, seen, room)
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

-- A mail that holds something (an unreadable one counts)
local function HoldsAny(mail)
    return mail.unsafe or mail.money > 0 or mail.itemCount > 0
end

-- The places of an inbox reading: snapshot.full = the mails that hold something, in the inbox's order, mail.place = its
-- place among them. A run and the selection know a mail by its place, not its index: the row of an emptied mail may
-- stay for a moment and then leave, which moves the indexes below it and no place. Returns the reading
function ns.AddPlaces(snapshot)
    local full = {}
    for _, mail in ipairs(snapshot.mails) do
        if HoldsAny(mail) then
            full[#full + 1] = mail
            mail.place = #full
        end
    end
    snapshot.full = full
    return snapshot
end

-- A mail's identity, what its header says (sender, subject, money, COD, item count, the first item's link and count,
-- days left): the selection follows the mail by it, not by its index. The place where it was seen last only breaks a
-- tie between two mails of the same identity
function ns.Identity(mail)
    return { sender = mail.sender, subject = mail.subject, money = mail.money, cod = mail.cod,
        itemCount = mail.itemCount, firstLink = mail.firstLink, firstQuantity = mail.firstQuantity,
        daysLeft = mail.daysLeft, place = mail.place }
end

-- Two gaps of days left closer than a second are a tie
local TIE = 1 / 86400

-- The list is in transit: no mail shown while the server holds some (the selection is not matched to it)
function ns.InTransit(snapshot)
    return snapshot.shown == 0 and snapshot.total > 0
end

-- The days left of two readings are those of one mail (within drift seconds, SELECT_DRIFT without it)
local function Near(a, b, drift)
    return type(a) == "number" and type(b) == "number" and math_abs(a - b) * 86400 <= (drift or ns.SELECT_DRIFT)
end

-- The part of the identity a take does not change: sender, subject, COD and days left
local function SameMail(entry, mail, drift)
    return mail.sender == entry.sender and mail.subject == entry.subject and mail.cod == entry.cod
        and Near(mail.daysLeft, entry.daysLeft, drift)
end

-- The part a take changes: the money, the item count, the first item and its count
local function SameContent(entry, mail)
    return mail.money == entry.money and mail.itemCount == entry.itemCount and mail.firstLink == entry.firstLink
        and mail.firstQuantity == entry.firstQuantity
end

-- How far a mail sits from where the entry's mail was seen last (0 without a place)
local function Distance(entry, mail)
    if type(entry.place) ~= "number" or type(mail.place) ~= "number" then
        return 0
    end
    return math_abs(mail.place - entry.place)
end

-- Match the selection to the mails of the inbox: each entry, in the order they were ticked, to the selectable mail of
-- its identity that no entry before it took, the nearest days left first; on a tie (two mails of one identity sent
-- in the same moment) the mail nearest to where the entry's mail was seen last, so a tick on the lower of two such
-- mails stays on it and a run never moves over to the other. drift: how many seconds the days left may differ, when
-- not SELECT_DRIFT. Returns mail -> entry
function ns.MatchSelection(selection, mails, drift)
    local byMail = {}
    for _, entry in ipairs(selection) do
        local best, bestGap, bestDistance
        for _, mail in ipairs(mails) do
            if not byMail[mail] and ns.SelectBlock(mail) == nil and SameMail(entry, mail, drift)
                and SameContent(entry, mail) then
                local gap = math_abs(mail.daysLeft - entry.daysLeft)
                local distance = Distance(entry, mail)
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
-- the others take their mail's days left (it steps from list to list) and place; each matched mail gets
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
            selection[i].daysLeft, selection[i].place = mail.daysLeft, mail.place
            mail.selected = selection[i]
            i = i + 1
        else
            table_remove(selection, i)
        end
    end
    return byMail
end

-- Takes that a run left without an effect may still show after it (FRV-1048). What is known of them, by mail key:
--   { takes = how many, untilAt = when they are not expected any more, content = the targets the inbox lists of these mails,
--   sign = these mails as text }
-- Nothing tells which of several identical mails then left, so a tick could move to one that never had one.

-- What the inbox lists of the mails of a key: how many targets, and the mails as text (a new list changes their days left)
local function ContentOf(mails, key)
    local content, parts = 0, {}
    for _, mail in ipairs(mails) do
        if MailKey(mail) == key and HoldsAny(mail) then
            content = content + (mail.money > 0 and 1 or 0) + mail.itemCount
            parts[#parts + 1] = mail.money .. ":" .. mail.itemCount .. ":" .. tostring(mail.daysLeft)
        end
    end
    return content, table_concat(parts, " ")
end

-- The mail keys of ticked mails that a mail without a tick shares: { [mail key] = true }
function ns.Lookalikes(selection, mails)
    local byMail = ns.MatchSelection(selection, mails)
    local ticked, like = {}, {}
    for mail in pairs(byMail) do
        ticked[MailKey(mail)] = true
    end
    for _, mail in ipairs(mails) do
        if not byMail[mail] and ticked[MailKey(mail)] and ns.SelectBlock(mail) == nil then
            like[MailKey(mail)] = true
        end
    end
    return like
end

-- The mails of these keys lose their tick
function ns.DropTicks(selection, mails, keys)
    for i = #selection, 1, -1 do
        if keys[MailKey(selection[i])] then
            table_remove(selection, i)
        end
    end
    for _, mail in ipairs(mails) do
        if keys[MailKey(mail)] then
            mail.selected = nil
        end
    end
end

-- A run of another mode than Collect selected does not follow the ticks (FRV-1060): what is known of the ticked mails when it
-- starts, to find them again at its end. mails: a reading the selection was matched to (ns.PruneSelection). Returns, by mail
-- key: { list = the identities of all mails of the key in the inbox's order, nth = selection entry -> its mail's number in
-- that list, ticked = how many entries, alike = a mail without a tick is among them }
function ns.NoteTicks(mails)
    local ticks = {}
    for _, mail in ipairs(mails) do
        if mail.selected then
            ticks[MailKey(mail)] = ticks[MailKey(mail)] or { list = {}, nth = {}, ticked = 0, alike = false }
        end
    end
    for _, mail in ipairs(mails) do
        local known = ticks[MailKey(mail)]
        if known and HoldsAny(mail) then
            known.list[#known.list + 1] = ns.Identity(mail)
            if mail.selected then
                known.nth[mail.selected] = #known.list
                known.ticked = known.ticked + 1
            else
                known.alike = true
            end
        end
    end
    return ticks
end

-- Whether the mails of a key are still the same ones: as many, each with what it held, the days left of all moved by the
-- same step (a new list; a mail that came in it was sent at another time)
local function SameList(list, mails)
    if #mails ~= #list then
        return false
    end
    for i, old in ipairs(list) do
        local mail = mails[i]
        if not (SameMail(old, mail) and SameContent(old, mail)
            and math_abs((mail.daysLeft - old.daysLeft) - (mails[1].daysLeft - list[1].daysLeft)) <= TIE) then
            return false
        end
    end
    return true
end

-- The end of such a run: which of several identical mails the run took is not told from the list, so all mails with the
-- sender and subject of what it took (took: run.took) lose their tick. The others keep theirs, each on its own mail,
-- whatever left above it: found by its number among the mails of its key while these are the same ones (SameList). When
-- they are not (one taken by hand, a new list brought one), they keep their ticks only if no mail without one is like them
function ns.FollowTicks(selection, ticks, mails, took)
    local drop = {}
    for key in pairs(took) do
        drop[key] = true
    end
    for key, known in pairs(ticks) do
        local list = {}
        for _, mail in ipairs(mails) do
            if MailKey(mail) == key and HoldsAny(mail) then
                list[#list + 1] = mail
            end
        end
        if SameList(known.list, list) then
            for entry, number in pairs(known.nth) do
                entry.daysLeft, entry.place = list[number].daysLeft, list[number].place
            end
        elseif known.alike or #list > known.ticked then
            drop[key] = true
        end
    end
    ns.DropTicks(selection, mails, drop)
end

-- Whether a take of a run is, or is another try of, one of these: of a selected mail's same target, or linked by
-- ns.LinkTries. Never told by their places, which the end of a run moves one by one
local function SameTarget(takes, take)
    for _, other in ipairs(takes) do
        if other == take or take.earlier == other or other.earlier == take
            or take.entry and other.entry == take.entry and other.key == take.key then
            return true
        end
    end
    return false
end

-- A run ended: remember its takes that may still show (lists of them; one that left already is none), each target once, and
-- what the inbox lists now, so what the run itself took is not read as one of them. Never more takes than targets listed: a
-- target may be one that an earlier run left too
function ns.KeepOpenTakes(open, lists, mails)
    local seen = {}
    for _, takes in ipairs(lists) do
        for _, take in ipairs(takes) do
            if not take.left then
                local key = MailKey(take)
                local known = open[key] or { takes = 0, untilAt = 0 }
                if not SameTarget(seen, take) then
                    known.takes = known.takes + 1
                end
                known.untilAt = math_max(known.untilAt, take.at + ns.OPEN_TAKE)
                open[key] = known
                seen[#seen + 1] = take
            end
        end
    end
    for key, known in pairs(open) do
        known.content, known.sign = ContentOf(mails, key)
        known.takes = math_min(known.takes, known.content)
    end
end

-- A look at the inbox while no run goes, before the selection is matched to it: when the mails of an open take changed, one
-- of them left or a new list came. They lose their tick, and so does every ticked mail another one looks like (its place
-- may have moved). As many takes as targets left are answered. At the end of a run (before ns.KeepOpenTakes) the targets it
-- took itself (took: run.took) answer none; Collect selected gives no selection, its ticks followed the run
function ns.WatchOpenTakes(open, selection, mails, now, took)
    local drop
    for key, known in pairs(open) do
        local content, sign = ContentOf(mails, key)
        if sign ~= known.sign then
            drop = drop or selection and ns.Lookalikes(selection, mails) or {}
            drop[key] = true
            known.takes = known.takes - math_max(0, known.content - content - (took and took[key] or 0))
            known.content, known.sign = content, sign
        end
        if known.takes <= 0 or content == 0 or now >= known.untilAt then
            open[key] = nil
        end
    end
    if drop and selection then
        ns.DropTicks(selection, mails, drop)
    end
end

-- The seconds until no take is expected to show any more, nil when none is open
function ns.OpenSeconds(open, now)
    local seconds = 0
    for _, known in pairs(open) do
        seconds = math_max(seconds, math_ceil(known.untilAt - now))
    end
    return seconds > 0 and seconds or nil
end

-- The mail at a place was emptied: the mails below it moved up one, so do the places kept of them
local function ShiftBelow(list, place)
    for _, other in ipairs(list) do
        if type(other.place) == "number" and other.place > place then
            other.place = other.place - 1
        end
    end
end

-- A mail holds what another one (or an entry's mail) does once a take from it worked: its money gone, or one item less
local function LessTarget(old, mail, kind)
    if kind == "money" then
        return mail.money == 0 and mail.itemCount == old.itemCount
    end
    return mail.money == old.money and mail.itemCount == old.itemCount - 1
end

-- The entry's mail after a take from it worked
local function After(entry, mail, kind)
    return mail ~= nil and SameMail(entry, mail) and LessTarget(entry, mail, kind)
end

-- After a take of a selected run worked (last: with its entry, place, holding and empties, ns.Outcome): the entry leaves
-- the selection when the take emptied its mail, else it follows the mail, found at the take's place, or one above when
-- a mail above it was emptied by hand, with its money gone (a money take) or one item less (an item take); not found, it
-- leaves too. The places of the other entries below an emptied mail move up one, so the tie of ns.MatchSelection keeps
-- each on its own mail and never moves it to an unselected twin below (FRV-363). After a new list that left no places
-- (last.arrived) the whole list is looked through. Returns true when the entry stays
function ns.FollowSelected(selection, last, snapshot)
    local entry, full = last.entry, snapshot.full
    local found
    if not last.empties then
        for place = last.arrived and #full or last.place, last.arrived and 1 or last.place - 1, -1 do
            if not found and After(entry, full[place], last.kind) then
                found = full[place]
            end
        end
    end
    if #full < last.holding and not (found and found.place == last.place) then
        ShiftBelow(selection, last.place)
    end
    if found then
        entry.money, entry.itemCount, entry.daysLeft, entry.place = found.money, found.itemCount, found.daysLeft,
            found.place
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

-- A new run of a mode. What it could not take (FRV-932):
--   pass: the passes in a row that took nothing (0: the first one, or one that took something), at most #RETRY_WAITS
--   skip: key -> how many mails of the key, top down, this pass passes over; why: key -> the last take's outcome
--   expected: key -> what the inbox should list of the key (as ns.Listed gives it); template: key -> the last take of it
--   that showed no effect (ns.CountLate)
--   open: the takes whose effect the inbox has not shown, each once; take.confirmed: the game said that it worked
--   Collect selected goes by the selection's entries (LeftAlone): passed: entry -> { key -> outcome } this pass passes
--   over; hold: { last, tries, why } the take whose effect is still open, the only one tried until it is answered or
--   given up; dead: entry -> { key -> outcome } given up after all its tries; owned: the takes given up, which may still
--   leave the inbox (ns.OwnedLeft): take.counted: counted already, take.left: not listed any more, take.ending: only
--   because the run ended; still: key -> { take, listed = what the inbox should list of the key }
--   denied: entry -> { key -> true } the server refused it at least once
--   took: mail key -> how many targets the run counted (ns.WatchOpenTakes, ns.FollowTicks)
--   ticks: the ticked mails when a run of another mode than "selected" started (ns.NoteTicks), nil without any
--   gave: the mails that gave something and still hold more, each { place, group = its mail key } (CountTaken)
--   asTheyAre: the last pass was reached, so attachments the game has not named are taken as they are from now on
--   answers: what the answers were (/fem debug)
function ns.NewRun(mode)
    return {
        mode = mode,
        gold = 0, items = 0, mails = 0, startMails = 0, steps = 0, stacked = 0, lists = 1,
        pass = 0, skip = {}, why = {}, expected = {}, template = {}, open = {},
        passed = {}, hold = nil, dead = {}, owned = {}, still = {}, gave = {},
        denied = {}, took = {},
        answers = { taken = 0, failed = 0, noeffect = 0, late = 0, slowest = 0, passes = 0 }
    }
end

-- The attachments in one slot of the mails with the same sender and subject (an item or a take of one)
local function SlotKey(mail, slot)
    return MailKey(mail) .. "\001" .. tostring(slot)
end

-- The targets the inbox lists: { count = { [key] = how many mails hold it }, unread = { [mail key] = attachments not
-- listed, or without their item yet }, slots = { [slot key] = attachments listed there, named or not }, unlisted =
-- { [mail key] = attachments not listed } }; nil while the list is in transit (nothing can be told from it)
function ns.ListTargets(snapshot)
    if ns.InTransit(snapshot) then
        return nil
    end
    local count, unread, slots, unlisted = {}, {}, {}, {}
    local function Add(list, key, number)
        list[key] = (list[key] or 0) + number
    end
    for _, mail in ipairs(snapshot.mails) do
        if not mail.unsafe then
            if mail.money > 0 then
                Add(count, ns.MoneyKey(mail), 1)
            end
            Add(unread, MailKey(mail), mail.unread or 0)
            Add(unlisted, MailKey(mail), mail.unread or 0)
            for _, item in ipairs(mail.items) do
                Add(slots, SlotKey(mail, item.slot), 1)
                if item.itemID then
                    Add(count, ns.ItemKey(mail, item), 1)
                else
                    Add(unread, MailKey(mail), 1)
                end
            end
        end
    end
    return { count = count, unread = unread, slots = slots, unlisted = unlisted }
end

-- How many targets like that of a take the inbox lists: { count, unread = the attachments of the same mails it cannot
-- read }. One of a selected run whose item was not named yet goes by its slot, so a name that loads is none that left (no
-- other take of such a mail is open there)
function ns.Listed(targets, last)
    if last.kind == "money" then
        return { count = targets.count[last.key] or 0, unread = 0 }
    end
    local unread = targets.unread[MailKey(last)] or 0
    if not last.itemID and last.entry then
        return { count = targets.slots[SlotKey(last, last.slot)] or 0, unread = targets.unlisted[MailKey(last)] or 0 }
    end
    if not last.itemID then
        return { count = unread, unread = 0 }
    end
    return { count = targets.count[last.key] or 0, unread = unread }
end

-- How many of them left the inbox between two looks. One that only became unreadable did not
local function Gone(before, now)
    return before.count - now.count - math_max(0, now.unread - before.unread)
end

-- The same for a take of a selected run, by the header of its mail alone, whatever attachments of identical mails can be
-- read meanwhile: a mail that holds something less when it held nothing else (no other take is open), else its content
local function TakenFrom(last, snapshot)
    -- (confirmed, and a new list pushed its mail out: ns.NewList)
    if last.arrived then
        return true
    end
    if last.empties then
        return #snapshot.full < last.holding
    end
    return After(last.entry, snapshot.full[last.place], last.kind)
end

-- Whether MAIL_SUCCESS or MAIL_FAILED with this item ID (nil without one) can be the answer to the take: one that names
-- another item answers an earlier take
function ns.IsAnswerTo(last, itemID)
    return itemID == nil or itemID == 0 or (last.kind == "item" and (last.itemID == nil or last.itemID == itemID))
end

-- Whether a mail still holds the target of a take, as far as the game lists it
local function Holds(mail, last)
    if not mail or mail.sender ~= last.sender or mail.subject ~= last.subject then
        return false
    end
    if last.kind == "money" then
        return mail.money == last.money
    end
    local item = mail.slots[last.slot]
    if not item then
        return (mail.unread or 0) > 0
    end
    return (last.itemID == nil or item.itemID == last.itemID and item.count == last.count)
end

-- The mail of a take in a reading that still lists its target: at its place, or above it when mails above left since
function ns.TakenMail(snapshot, last)
    for place = last.place, 1, -1 do
        if Holds(snapshot.full[place], last) then
            return snapshot.full[place]
        end
    end
end

-- The game said that a take worked: MAIL_SUCCESS, or more money after a money take (signals: ns.Outcome)
function ns.Confirmed(last, signals)
    return signals.success == true
        or (last.kind == "money" and type(signals.moneyDelta) == "number" and signals.moneyDelta > 0)
end

-- What the answer to a take was, read once the command is no longer pending:
--   last: the step as it was called { kind = "money" | "item", index, slot, key, itemID, count, money, sender, subject,
--   holding = the mails that hold something, place = the mail's among them (ns.AddPlaces), empties = it holds nothing
--   else, listed = ns.Listed before the call, entry = the selection's, moved = ns.OthersLeft since };
--   targets: ns.ListTargets now; snapshot: the inbox now; signals:
--   { success = MAIL_SUCCESS came, failed = MAIL_FAILED came, moneyDelta = GetMoney() now less before }
-- "success" (the inbox lists one such target less), "failed" (MAIL_FAILED), "late" (the game says it worked, the inbox
-- still lists it), "noeffect" (nothing says anything). The last two are final only after LATE_WAIT
function ns.Outcome(last, targets, snapshot, signals)
    signals = signals or {}
    -- (confirmed before a new list came that cannot be compared with the one before: ns.NewList)
    if last.arrived then
        return "success"
    end
    local worked = ns.Confirmed(last, signals)
    if targets and (Gone(last.listed, ns.Listed(targets, last)) > 0 or last.entry and TakenFrom(last, snapshot)) then
        return "success"
    end
    if signals.failed then
        return "failed"
    end
    if not targets then
        -- no mail shown any more while the server holds some: it was the last one, or the list is in transit
        return (worked or last.holding == 1) and "success" or "noeffect"
    end
    if not worked then
        return "noeffect"
    end
    -- the game says it worked: done once the inbox moved on (another number of mails that hold something, the target gone
    -- from its place), unless an earlier take that showed late is what moved it
    local movedOn = #snapshot.full ~= last.holding or not Holds(snapshot.full[last.place], last)
    return movedOn and not last.moved and "success" or "late"
end

-- Whether a target of an earlier take that had shown no effect left the inbox since the last look (key: the current
-- take's, left out)
function ns.OthersLeft(run, targets, key)
    for other, expected in pairs(targets and run.expected or {}) do
        if other ~= key and Gone(expected, ns.Listed(targets, run.template[other])) > 0 then
            return true
        end
    end
    return false
end

-- The takes a run remembers, each once
local function Remembered(run)
    local takes, seen = {}, {}
    for _, list in ipairs({ run.template, run.open, run.owned }) do
        for _, take in pairs(list) do
            if not seen[take] then
                seen[take] = true
                takes[#takes + 1] = take
            end
        end
    end
    return takes
end

-- The mail at a place was emptied: what the run keeps of the mails below it moves up one
local function ShiftRun(run, place)
    ShiftBelow(run.gave, place)
    ShiftBelow(Remembered(run), place)
end

-- The open take of the same target and its number in run.open, nil when there is none
local function OpenTake(run, last)
    for i, take in ipairs(run.open) do
        if take.key == last.key and take.place == last.place then
            return take, i
        end
    end
end

-- Take the open take of the same target out of run.open and return it, nil when there is none
local function CloseTake(run, last)
    local take, i = OpenTake(run, last)
    return take and table_remove(run.open, i)
end

-- A take the end of the run met before its answer was read: note the try before it that is still open, while their places
-- agree (ns.KeepOpenTakes)
function ns.LinkTries(run, last)
    last.earlier = OpenTake(run, last)
end

-- Take an open take of a key whose effect showed out of run.open and return it: of identical mails one the game
-- confirmed, else the topmost; nil when no take of the key is open
local function CloseShown(run, key)
    local best
    for i, take in ipairs(run.open) do
        local other = run.open[best]
        if take.key == key and (not other or take.confirmed and not other.confirmed
            or (take.confirmed == other.confirmed and take.place < other.place)) then
            best = i
        end
    end
    return best and table_remove(run.open, best)
end

-- Count a take that worked: what was collected and from how many mails. A run may come back to a mail, so those that
-- gave something and hold more are kept with their place. emptied: the take emptied its mail
local function CountTaken(run, last, emptied)
    -- the inbox changed: what could not be taken gets all its passes again
    run.pass = 0
    if run.lastList then
        -- (the new list gave something after all)
        run.lastList = nil
        run.lists = run.lists + 1
    end
    run.answers.taken = run.answers.taken + 1
    if last.kind == "money" then
        run.gold = run.gold + last.money
    else
        run.items = run.items + 1
    end
    local group, known = MailKey(last), nil
    run.took[group] = (run.took[group] or 0) + 1
    for i, mail in ipairs(run.gave) do
        if mail.place == last.place and mail.group == group then
            known = i
            break
        end
    end
    if not known then
        run.mails = run.mails + 1
        known = #run.gave + 1
        run.gave[known] = { place = last.place, group = group }
    end
    if emptied then
        table_remove(run.gave, known)
        ShiftRun(run, last.place)
    end
end

-- Let go of the take that is held: the other targets are tried without it, it is not tried again
local function DropHold(run)
    local hold = run.hold
    if hold then
        local entry = hold.last.entry
        run.dead[entry] = run.dead[entry] or {}
        run.dead[entry][hold.last.key] = hold.why
        run.hold = nil
        run.pass = 0
    end
end

-- Give up the take that is held (it had all its tries, none is possible any more, or the run ends: ending). One the game
-- confirmed is counted, whatever the inbox lists, any other one once it leaves the inbox. Returns true when there was one
function ns.GiveUp(run, ending)
    local hold = run.hold
    if not hold then
        return false
    end
    DropHold(run)
    local take = hold.last
    take.why, take.ending = hold.why, ending
    if take.confirmed then
        CountTaken(run, take, false)
        run.answers.late = run.answers.late + 1
        take.counted = true
    end
    run.owned[#run.owned + 1] = take
    run.still[take.key] = run.still[take.key] or { take = take,
        listed = { count = take.listed.count, unread = take.listed.unread } }
    return true
end

-- Whether a take is left without a word of the game: the inbox still lists it
function ns.Unanswered(run)
    for _, take in ipairs(run.owned) do
        if take.why == "noeffect" and not take.counted and not take.left then
            return true
        end
    end
    return #run.open > 0
end

-- A take of a selected mail that did not work. Refused: the server did not take it, it is tried again in the next pass.
-- No effect: its target may still leave, so it is held (LeftAlone) until it does or all its tries are over. Each target
-- is given up at most once, so the passes that starts again come to an end
local function RecordSelected(run, last, outcome)
    local entry = last.entry
    run.passed[entry] = run.passed[entry] or {}
    run.passed[entry][last.key] = outcome
    if outcome == "failed" then
        run.denied[entry] = run.denied[entry] or {}
        run.denied[entry][last.key] = true
    end
    if not run.hold then
        if outcome == "failed" then
            return
        end
        run.hold = { tries = 0 }
        run.pass = 0
    end
    local hold = run.hold
    -- (each try is of the same target: what the game confirmed once stays confirmed, also when the next try is refused)
    last.confirmed = outcome == "late" or hold.last ~= nil and hold.last.confirmed or nil
    hold.last, hold.why, hold.tries = last, outcome, hold.tries + 1
    if hold.tries > #ns.RETRY_WAITS then
        ns.GiveUp(run)
    end
end

-- Count a step's answer into the run. A target that was not taken is passed over for this pass, alone: the mails below
-- it, identical ones too, are tried (FRV-932: until 1.5.2 one refusal left every mail with that item)
function ns.RecordOutcome(run, last, outcome, emptied)
    local key = last.key
    if outcome == "success" then
        -- (before the mails below an emptied one move up: an identical one would stand at its place)
        CloseTake(run, last)
        CountTaken(run, last, emptied)
        -- (a selected run: the only one that was open)
        run.hold = nil
        if run.expected[key] then
            run.expected[key].count = run.expected[key].count - 1
        end
        return
    end
    run.answers[outcome] = run.answers[outcome] + 1
    if last.entry then
        RecordSelected(run, last, outcome)
        return
    end
    run.skip[key] = (run.skip[key] or 0) + 1
    run.why[key] = outcome
    if outcome ~= "failed" then
        local before = CloseTake(run, last)
        last.confirmed = outcome == "late" or before ~= nil and before.confirmed or nil
        -- (a new list pushed its mail out meanwhile: ns.CountLate counts it)
        last.arrived = before ~= nil and before.arrived or nil
        run.open[#run.open + 1] = last
    end
    -- (what the server refused at its first try cannot leave by a take of ours)
    if outcome ~= "failed" or run.expected[key] then
        run.expected[key], run.template[key] = last.listed, last
    end
end

-- Takes that showed no effect in time and left the inbox since: they are counted as taken, and as many mails less are
-- passed over, so no identical mail is left in their place. emptied: how many mails were emptied since the last look,
-- without the current take's own. Returns them
function ns.CountLate(run, targets, snapshot, emptied)
    local gone = {}
    if not targets then
        return gone
    end
    if run.hold and TakenFrom(run.hold.last, snapshot) then
        gone[1] = run.hold.last
        run.hold = nil
    end
    for key, expected in pairs(run.expected) do
        local listed = ns.Listed(targets, run.template[key])
        for _ = 1, Gone(expected, listed) do
            gone[#gone + 1] = CloseShown(run, key) or run.template[key]
            run.skip[key] = math_max(0, (run.skip[key] or 0) - 1)
        end
        run.expected[key] = listed
    end
    for i = #run.open, 1, -1 do
        if run.open[i].arrived then
            gone[#gone + 1] = table_remove(run.open, i)
        end
    end
    for i, last in ipairs(gone) do
        CountTaken(run, last, i <= emptied or last.arrived and last.empties)
        run.answers.late = run.answers.late + 1
    end
    for _, known in pairs(run.still) do
        known.listed = ns.Listed(targets, known.take)
    end
    return gone
end

-- Take one that was given up out of what the run and the selection know of the inbox, now that it left, and count it when
-- it was not. others: the takes that are open
local function OwnedGone(run, take, snapshot, selection, others)
    local entry, place = take.entry, take.place
    take.left = true
    if not take.counted then
        take.counted = true
        CountTaken(run, take, false)
        run.answers.late = run.answers.late + 1
    end
    for _, other in ipairs(others) do
        if other.key == take.key then
            other.listed.count = math_max(0, other.listed.count - 1)
        end
    end
    local rest = (entry.money > 0 and 1 or 0) + entry.itemCount - 1
    if rest > 0 then
        -- the mail holds more: its entry follows it
        local mail = snapshot.full[place]
        if After(entry, mail, take.kind) then
            entry.firstLink, entry.firstQuantity = mail.firstLink, mail.firstQuantity
        end
        if take.kind == "money" then
            entry.money = 0
        else
            entry.itemCount = entry.itemCount - 1
        end
        for _, other in ipairs(others) do
            if other.entry == entry then
                other.empties = rest == 1
            end
        end
        return
    end
    -- it was the mail's last one: the mails below it move up
    for i = #run.gave, 1, -1 do
        if run.gave[i].place == place then
            table_remove(run.gave, i)
        end
    end
    for i = #selection, 1, -1 do
        if selection[i] == entry then
            table_remove(selection, i)
        end
    end
    ShiftRun(run, place)
    ShiftBelow(selection, place)
    ShiftBelow(others, place)
    for _, other in ipairs(others) do
        other.holding = other.holding - 1
    end
    run.fullBefore = run.fullBefore and run.fullBefore - 1
end

-- Takes of a selected run that were given up may leave the inbox at any later look. Told before anything else of the
-- look, so the open take's answer is not read from it: by how many targets like theirs the inbox lists, never by what
-- stands in their place. No other take of the run is of such a target (LikeGivenUp), so one less is theirs
function ns.OwnedLeft(run, targets, snapshot, selection)
    if not targets then
        return
    end
    local others = { run.last }
    if run.hold and run.hold.last ~= run.last then
        others[#others + 1] = run.hold.last
    end
    for key, known in pairs(run.still) do
        local gone = Gone(known.listed, ns.Listed(targets, known.take))
        for _, take in ipairs(run.owned) do
            if gone > 0 and take.key == key and not take.left then
                gone, known.listed.count = gone - 1, known.listed.count - 1
                OwnedGone(run, take, snapshot, selection or {}, others)
            end
        end
    end
end

-- A take the game confirmed is no longer in a reading of the inbox that still lists it. Returns true when it did
function ns.DropTaken(snapshot, last)
    -- (by its place: the row of a mail emptied before may have left since, FRV-955)
    local mail = ns.TakenMail(snapshot, last)
    if not mail then
        return false
    end
    if last.kind == "money" then
        mail.money = 0
    else
        for i, item in ipairs(mail.items) do
            if item.slot == last.slot then
                table_remove(mail.items, i)
                mail.slots[item.slot] = nil
                mail.itemCount = math_max(0, mail.itemCount - 1)
                break
            end
        end
    end
    ns.AddPlaces(snapshot)
    return true
end

-- The run ends: a take the game confirmed is yours although the inbox still lists it. It is counted and taken out of the
-- last reading, so it is not named as left. One no longer listed was counted when it left (of identical mails maybe as
-- another one's take), unless no list is there to tell. One given up was counted then (ns.GiveUp). Returns them all
function ns.CountConfirmed(run, snapshot)
    local counted = {}
    local function Count(take)
        if not (ns.DropTaken(snapshot, take) or ns.InTransit(snapshot)) then
            return
        end
        CountTaken(run, take, take.empties)
        run.answers.late = run.answers.late + 1
        run.skip[take.key] = math_max(0, (run.skip[take.key] or 0) - 1)
        counted[#counted + 1] = take
    end
    if run.hold and run.hold.last.confirmed then
        local take = run.hold.last
        run.hold = nil
        Count(take)
    end
    for i = #run.open, 1, -1 do
        if run.open[i].confirmed then
            Count(table_remove(run.open, i))
        end
    end
    for _, take in ipairs(run.owned) do
        if take.counted then
            if not take.left then
                ns.DropTaken(snapshot, take)
            end
            counted[#counted + 1] = take
        end
    end
    return counted
end

-- The attachments a run takes but cannot read yet
function ns.Unread(snapshot, mode, run)
    local count = 0
    if mode == "gold" then
        return count
    end
    for _, mail in ipairs(snapshot.mails) do
        if Usable(mail) and Wanted(mode, run.kinds, mail) then
            count = count + (mail.unread or 0)
            for _, item in ipairs(mail.items) do
                if ItemLeft(run, mail, item, {}) == "unread" then
                    count = count + 1
                end
            end
        end
    end
    return count
end

-- Nothing left that this pass takes: the seconds until the next pass, nil when there is none to make (no pass left, or
-- nothing it could take or read); nil, true when passes are left but the bags are at the limit for all of it
function ns.RetryWait(run, snapshot, freeSlots, keep, room)
    local wait = ns.RETRY_WAITS[run.pass + 1]
    if not wait then
        return nil
    end
    local look = ns.NewRun(run.mode)
    look.kinds, look.asTheyAre, look.hold, look.dead = run.kinds, run.asTheyAre, run.hold, run.dead
    look.owned = run.owned
    local step = ns.NextStep(snapshot, run.mode, look, freeSlots, keep, room)
    -- (a take that cannot be tried again now, at the bag limit say, may still show its effect)
    if step.action == "money" or step.action == "item" or run.hold or (step.action == "bags" and #run.open > 0)
        or (step.action == "done" and ns.Unread(snapshot, run.mode, run) > 0) then
        return wait
    end
    return nil, step.action == "bags"
end

-- Everything this pass passed over may be tried again
function ns.ClearPass(run)
    run.skip, run.passed = {}, {}
end

-- Start the next pass: everything left is tried again
function ns.NextPass(run)
    run.pass = run.pass + 1
    run.answers.passes = run.answers.passes + 1
    if run.pass >= #ns.RETRY_WAITS then
        run.asTheyAre = true
    end
    ns.ClearPass(run)
end

-- What the run could not take in the end, per key (an automatic run does not start for these alone)
function ns.LeftCounts(snapshot, run)
    local counts, seen = {}, {}
    local function Note(why, key)
        if why and why ~= "unread" then
            counts[key] = (counts[key] or 0) + 1
        end
    end
    for _, mail in ipairs(snapshot.mails) do
        if Usable(mail) and Wanted(run.mode, run.kinds, mail) then
            if run.mode ~= "items" and mail.money > 0 then
                Note(MoneyLeft(run, mail, seen), ns.MoneyKey(mail))
            end
            if run.mode ~= "gold" then
                for _, item in ipairs(mail.items) do
                    Note(ItemLeft(run, mail, item, seen), ns.ItemKey(mail, item))
                end
            end
        end
    end
    return counts
end

-- Why a run left what is still in a mail (/fem debug): a list of { mail, why }, without the mails that are never touched
-- (COD, GM, secret) and those with nothing in them. ended: why it left what it could still take ("your bags ...")
local WHY_TEXTS = {
    failed = "the server refused it",
    late = "the server took it, the inbox still lists it",
    noeffect = "taking it had no effect",
    alike = "not tried: an earlier take from the same or an identical mail did not show in time",
    unread = "not loaded by the game yet"
}

function ns.WhyLeft(snapshot, run, ended)
    local list, seen = {}, {}
    for _, mail in ipairs(snapshot.mails) do
        if Usable(mail) and (mail.money > 0 or mail.itemCount > 0) then
            local parts = {}
            if not Wanted(run.mode, run.kinds, mail) then
                parts[1] = run.mode == "selected" and "not selected" or "mail type switched off"
            else
                if mail.money > 0 then
                    parts[1] = "money: " .. (run.mode == "items" and "not taken by this kind of collection"
                        or WHY_TEXTS[MoneyLeft(run, mail, seen)] or ended)
                end
                for _, item in ipairs(mail.items) do
                    parts[#parts + 1] = string_format("slot %d: %s", item.slot, run.mode == "gold"
                        and "not taken by this kind of collection" or WHY_TEXTS[ItemLeft(run, mail, item, seen)] or ended)
                end
                if (mail.unread or 0) > 0 then
                    parts[#parts + 1] = string_format("%d of %d items: %s", mail.unread, mail.itemCount, WHY_TEXTS.unread)
                end
            end
            list[#list + 1] = { mail = mail, why = table_concat(parts, ", ") }
        end
    end
    return list
end

--------------------------------------------------------------------------------
-- A new inbox list while a run goes (FRV-995)
--------------------------------------------------------------------------------

-- Blizzard's mail frame asks for the next list by itself (InboxMixin:Update), so one can come at any moment of a run,
-- also between a take and its answer. What the run remembers of the inbox (the places, how many mails hold a target)
-- belongs to the list before, so ns.NewList moves it over: from then on it reads as if the new mails had been there all
-- along, and every comparison of before and after holds. It counts on this: the mails shown before stay together in
-- their order, the new ones come above or below them (where is not verified in game) and may push the lowest ones out of
-- a full inbox, back to the server, and the days left of all of them went down by the same time.

-- A day in seconds
local DAY = 86400

-- At least how many mails a new list brought between two readings, nil when none came. A take only lowers the mails
-- shown and does not change how many the server holds back (total less shown). 0: only the days left tell it, a value no
-- mail had before (they step from list to list, not between two readings of one)
local function Brought(before, now)
    local count = math_max(now.shown - before.shown,
        math_max(0, before.total - before.shown) - math_max(0, now.total - now.shown))
    if count > 0 then
        return count
    end
    local days = {}
    for _, mail in ipairs(before.mails) do
        if mail.daysLeft then
            days[mail.daysLeft] = true
        end
    end
    for _, mail in ipairs(now.mails) do
        if mail.daysLeft and not days[mail.daysLeft] then
            return 0
        end
    end
    return nil
end
ns.Brought = Brought

-- Two values that both could be read and are not the same (the client may tell a name or a link only a moment later)
local function Differs(a, b)
    return a ~= nil and b ~= nil and a ~= b
end

-- Whether a mail of the new list can be this one of the list before. effect: what a take did to it, "money" or "item"
-- (the open take worked), "maybe" (an earlier take that shows late may have), nil (nothing)
local function IsStill(old, new, effect)
    if old.unsafe or new.unsafe then
        return true
    end
    if Differs(old.sender, new.sender) or Differs(old.subject, new.subject) or new.cod ~= old.cod then
        return false
    end
    if effect == "maybe" then
        return (new.money == old.money or new.money == 0) and new.itemCount <= old.itemCount
    elseif effect then
        return LessTarget(old, new, effect)
    end
    return new.money == old.money and new.itemCount == old.itemCount and not Differs(old.firstLink, new.firstLink)
        and not Differs(old.firstQuantity, new.firstQuantity)
end

-- Whether a mail of the list before may be missing in the new one: a take has emptied it, or it held nothing (true, true)
local function MayBeGone(old, effect)
    local targets = (old.money > 0 and 1 or 0) + old.itemCount
    return not old.unsafe and (targets == 0 or targets == 1 and effect ~= nil), targets == 0
end

-- The mails at the lower end of the list before that are missing in the new one and that an earlier take without an
-- answer may have emptied (maybe, top down): as many of the lowest ones were pushed out as the server holds more for them
-- (more: beyond those in out, where they are added), never one for each take the game has confirmed
local function PushedOut(run, maybe, out, more)
    local confirmed, open = {}, {}
    for _, takes in ipairs({ run.open, run.owned }) do
        for _, take in ipairs(takes) do
            if take.confirmed and not take.left then
                confirmed[take.key] = (confirmed[take.key] or 0) + 1
            end
        end
    end
    for _, mail in ipairs(maybe) do
        local key = mail.money > 0 and ns.MoneyKey(mail) or mail.items[1] and ns.ItemKey(mail, mail.items[1]) or ""
        if (confirmed[key] or 0) > 0 then
            confirmed[key] = confirmed[key] - 1
        else
            open[#open + 1] = mail
        end
    end
    for i = #open, math_max(1, #open - (more - #out) + 1), -1 do
        out[#out + 1] = open[i]
    end
end

-- Lay the list before over the new one with this many new mails above it: { above, below = the new mails below it, out =
-- the mails before that the new ones pushed out, short = the server holds fewer more than these, rows = how many are
-- missing that held nothing, uneven = the days left did not go down alike, long = by more than SELECT_DRIFT, seconds = by
-- how much (0 when uneven) }; nil when a mail is missing that no take emptied. effects: what the takes did (IsStill)
local function Fit(run, before, now, above, effects)
    local at = above + 1
    local low, high
    -- maybe: the missing mails below the last one found that an earlier take may have emptied
    local compared, rows, out, maybe = 0, 0, {}, {}
    for _, old in ipairs(before.mails) do
        local new = now.mails[at]
        if new and IsStill(old, new, effects[old]) then
            at, maybe = at + 1, {}
            if old.daysLeft and new.daysLeft then
                local seconds = (old.daysLeft - new.daysLeft) * DAY
                low, high = math_min(low or seconds, seconds), math_max(high or seconds, seconds)
                compared = compared + 1
            end
        else
            local gone, empty = MayBeGone(old, effects[old])
            if gone then
                rows = rows + (empty and 1 or 0)
                if effects[old] == "maybe" and not empty then
                    maybe[#maybe + 1] = old
                end
            elseif new or above == 0 or now.total <= now.shown then
                return nil
            else
                out[#out + 1] = old
            end
        end
    end
    -- (a few mails at the end that look like the first ones before are no proof that all the others were pushed out)
    if #out > 0 and at - above - 1 <= #out then
        return nil
    end
    local more = (now.total - now.shown) - (before.total - before.shown)
    -- (none of them is left: there is no above and below)
    if at == above + 1 then
        above, at = 0, 1
        PushedOut(run, maybe, out, more)
    elseif above > 0 and at > #now.mails then
        PushedOut(run, maybe, out, more)
    end
    -- (mails that only look alike: their days left say nothing about the others'. A list may be old when the next one
    -- comes, but one mail alone does not show that)
    local long = low ~= nil and high > ns.SELECT_DRIFT
    local uneven = low ~= nil and (high - low > 1 or low < -1 or long and compared < 2)
    return { above = above, below = #now.mails - at + 1, out = out, short = #out > math_max(0, more), rows = rows,
        uneven = uneven, long = long, seconds = not uneven and low or 0 }
end

-- The fit that explains the new list best: the days left went down alike, then as many new mails as it brought, few
-- mails gone without a take and a short time between the lists, then what the game said of the open take (worked). A
-- mail at the lower end that the take may have emptied was pushed out only when the server holds more for it (short; no
-- proof where no take explains it: whether the server counts new mails before their list is not verified in game).
-- unclear: another place of the new mails explains it as well, but for that word of the game; uneven: only mails that
-- look alike are there
local function BestFit(run, before, now, brought, open, worked)
    local effects = {}
    if next(run.expected) or next(run.still) then
        for _, mail in ipairs(before.mails) do
            local money = ns.MoneyKey(mail)
            if run.expected[money] or run.still[money] then
                effects[mail] = "maybe"
            end
            for _, item in ipairs(mail.items) do
                local key = ns.ItemKey(mail, item)
                if run.expected[key] or run.still[key] then
                    effects[mail] = "maybe"
                end
            end
        end
    end
    local taken = open and ns.TakenMail(before, open)
    local fits, best = {}, nil
    local function Try(unlikely)
        for above = 0, #now.mails do
            local fit = Fit(run, before, now, above, effects)
            if fit then
                fit.off = math_abs(fit.above + fit.below - #fit.out - brought) + #fit.out + fit.rows
                    + (fit.short and 1 or 0) + (fit.uneven and 1000 or fit.long and 1 or 0)
                fits[#fits + 1] = fit
                if not best or fit.off < best.off or fit.off == best.off and best.unlikely and not unlikely then
                    best = fit
                end
                fit.unlikely = unlikely
            end
        end
    end
    -- the open take did not work, then: it did
    Try(worked)
    if taken then
        effects[taken] = open.kind
        Try(not worked)
    end
    for _, fit in ipairs(fits) do
        if fit.off == best.off and fit.above ~= best.above then
            best.unclear = true
        end
    end
    return best
end

-- The held take cannot be followed into a new list: one the game confirmed is taken (ns.CountLate counts it, or its
-- last try does, last.arrived), any other is let go
local function LetGo(run)
    local held = run.hold and run.hold.last
    if held and held.confirmed and not run.last then
        held.arrived = true
    else
        DropHold(run)
    end
end

-- The new list cannot be laid over the one before (a mail taken by hand in the same moment, say): the run forgets the
-- places, an open take the game has confirmed is taken (last.arrived), of those that show late one the game confirmed
-- and no mail holds any more
local function Forget(run, now)
    local targets = ns.ListTargets(now)
    local last = run.last
    local open = last or run.hold and run.hold.last
    local gave = {}
    for _, mail in ipairs(run.gave) do
        if open and mail.place == open.place and mail.group == MailKey(open) then
            gave[1] = mail
        end
    end
    run.gave = gave
    for key, template in pairs(run.template) do
        run.expected[key] = ns.Listed(targets, template)
    end
    for _, take in ipairs(run.open) do
        take.arrived = take.arrived or take.confirmed and run.expected[take.key].count == 0 or nil
    end
    for _, known in pairs(run.still) do
        known.listed = ns.Listed(targets, known.take)
    end
    for _, take in ipairs(run.owned) do
        take.left = take.left or run.still[take.key].listed.count == 0 or nil
    end
    if last then
        last.listed, last.holding = ns.Listed(targets, last), #now.full
    end
    LetGo(run)
    run.fullBefore = #now.full
end

-- A reading of the inbox after another one (before; neither is in transit): when a new list came between them, move what
-- the run remembers over to it. selection: that of a selected run; worked: the game confirmed the open take; before.took:
-- a take counted since that reading (while the list was in transit).
-- Returns nil when no new mail came, else { fresh = the new mails, nil when they cannot be told, out = the mails they
-- pushed out that gave nothing yet, lost = a selected one was pushed out (it left the selection), unclear = the run no
-- longer knows for sure which mails were there before }
function ns.NewList(run, before, now, selection, worked)
    local brought = Brought(before, now)
    if not brought then
        return nil
    end
    local last, held = run.last, run.hold and run.hold.last
    local open = last or before.took or held
    -- (the open take of a selected run is another try of the held one)
    worked = worked or held ~= nil and held.confirmed or false
    local fit = BestFit(run, before, now, brought, open, worked or before.took ~= nil)
    if not fit then
        Forget(run, now)
        if last then
            last.arrived = worked or nil
        end
        run.pass = 0
        return { unclear = true }
    end
    local fresh, above, full = {}, 0, 0
    for i, mail in ipairs(now.mails) do
        if i <= fit.above or i > #now.mails - fit.below then
            fresh[#fresh + 1] = mail
            if HoldsAny(mail) then
                full = full + 1
                above = above + (i <= fit.above and 1 or 0)
            end
        end
    end
    -- the mails pushed out, by their place. A selected one leaves the selection: a mail that looks like it is another.
    -- The places of those that gave something are kept: they come back at the lower end
    local out, lost = {}, nil
    for _, mail in ipairs(fit.out) do
        if HoldsAny(mail) then
            out[mail.place] = mail
            full = full - 1
        end
    end
    for i = #(selection or {}), 1, -1 do
        if out[selection[i].place] then
            table_remove(selection, i)
            lost = true
        end
    end
    local counted, waiting = {}, {}
    for _, mail in ipairs(run.gave) do
        counted[mail.place] = true
    end
    local pushed = last or held
    if pushed and out[pushed.place] then
        counted[pushed.place] = counted[pushed.place] or worked
        if last then
            last.arrived = worked or nil
        end
        LetGo(run)
        -- (one that is counted moves along, so its mail is known among those that gave something)
        held = run.hold and run.hold.last
    end
    -- (outside Collect selected too: ns.CountLate counts it)
    for _, take in ipairs(run.open) do
        if take.confirmed and out[take.place] then
            take.arrived, counted[take.place] = true, true
        end
    end
    for _, take in ipairs(run.owned) do
        take.left = take.left or out[take.place] ~= nil or nil
    end
    for place, mail in pairs(out) do
        if not counted[place] then
            waiting[#waiting + 1] = mail
        end
    end
    local function Move(list)
        for _, known in pairs(list) do
            if type(known.place) == "number" then
                known.place = known.place + above
            end
        end
    end
    Move(run.gave)
    Move(Remembered(run))
    Move(selection or {})
    for _, entry in ipairs(selection or {}) do
        if type(entry.daysLeft) == "number" then
            entry.daysLeft = entry.daysLeft - fit.seconds / DAY
        end
    end
    if #fresh == 0 then
        -- (none came, or only mails that look alike hide them)
        return fit.uneven and { fresh = fresh, out = {}, unclear = true } or nil
    end
    for _, take in pairs({ last, held }) do
        take.place, take.holding = take.place + above, take.holding + full
    end
    -- what the new mails hold is no sign that a take did not work, what was pushed out none that it did
    local came = ns.ListTargets({ shown = #fresh, total = #fresh, mails = fresh })
    local left = ns.ListTargets({ shown = #fit.out, total = #fit.out, mails = fit.out })
    local function Add(listed, take)
        local new, old = ns.Listed(came, take), ns.Listed(left, take)
        listed.count = math_max(0, listed.count + new.count - old.count)
        listed.unread = math_max(0, listed.unread + new.unread - old.unread)
    end
    for key, expected in pairs(run.expected) do
        Add(expected, run.template[key])
    end
    for _, known in pairs(run.still) do
        Add(known.listed, known.take)
    end
    for _, take in pairs({ last, held }) do
        Add(take.listed, take)
    end
    run.fullBefore = run.fullBefore and run.fullBefore + full
    -- the new mails get all their passes
    run.pass = 0
    return { fresh = fresh, out = waiting, lost = lost, unclear = fit.unclear or fit.uneven or nil }
end

--------------------------------------------------------------------------------
-- The chat line of a run
--------------------------------------------------------------------------------

-- One line for the end of a run (without the [FEM] prefix):
--   info: { mode, gold, items, mails, startMails, reason = nil (done) | "bags" | a stop text, free, keep,
--   left = ns.Waiting at the end, shown, total, unanswered, stacked (items that went into stacks at the limit),
--   stacks (the stack rule was on for the run), netted (its safety net turned it off), lists (inbox lists gone
--   through), lost (a selected mail was not found again in a new list, and the reason does not say so) }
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
        -- (what could not be taken or read is not "nothing")
        local kept = (left.failed or 0) + (left.failedMoney or 0) + (left.failedItems or 0) + (left.unread or 0)
            + (left.alikeMoney or 0) + (left.alikeItems or 0)
        line = (info.reason or kept > 0) and L.NOTHING_COLLECTED or L.NOTHING_TO_COLLECT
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
        local clause = string_format(L.STOPPED, info.reason)
        if mode ~= "gold" and leftAmount > 0 then
            clause = clause .. string_format(L.STOPPED_LEFT, Count(leftAmount, L.ITEM, L.ITEMS),
                Count(leftMails, mailOne, mailMany), leftAmount == 1 and L.IS_LEFT or L.ARE_LEFT)
        end
        clauses[#clauses + 1] = clause
    end
    if #clauses > 0 then
        line = line .. ", " .. table_concat(clauses, ", ")
    end
    line = line .. "."

    -- what could not be taken, and why: refused by the server, no effect, not loaded by the game
    local failedMoney, failedItems = left.failedMoney or 0, left.failedItems or 0
    local refusedMoney, refusedItems = left.refusedMoney or 0, left.refusedItems or 0
    if mode == "gold" then
        failedMoney, refusedMoney = left.failed or 0, left.refused or 0
    elseif not both then
        failedItems, refusedItems = left.failed or 0, left.refused or 0
    end
    local function Add(text, count, one, many)
        if count > 0 then
            line = line .. " " .. string_format(text, Count(count, one, many))
        end
    end
    Add(L.MONEY_REFUSED, refusedMoney, mailOne, mailMany)
    Add(L.MONEY_NO_EFFECT, failedMoney - refusedMoney, mailOne, mailMany)
    Add(L.ITEMS_REFUSED, refusedItems, L.ITEM, L.ITEMS)
    Add(L.ITEMS_NO_EFFECT, failedItems - refusedItems, L.ITEM, L.ITEMS)
    local alikeMoney, alikeItems = left.alikeMoney or 0, left.alikeItems or 0
    Add(L.MONEY_ALIKE, alikeMoney, mailOne, mailMany)
    Add(alikeItems == 1 and L.ITEM_ALIKE or L.ITEMS_ALIKE, alikeItems, L.ITEM, L.ITEMS)
    if alikeMoney + alikeItems > 0 then
        line = line .. " " .. L.TICK_AGAIN
    end
    Add(L.ITEMS_UNREAD, left.unread or 0, L.ITEM, L.ITEMS)
    if info.lost then
        line = line .. " " .. L.LOST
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
