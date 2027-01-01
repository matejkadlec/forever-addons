local _, ns = ...

-- The pure logic of a collection, no game calls (tested in tests/foreverenhancedmailbox/core_test.lua): the type of
-- a mail (the player reads "mail types", the code and the saved settings call them kinds), which mail and slot the
-- next step takes (the mail types switched on, the free bag slots rule, stacks topped up at the limit), what waits in
-- the inbox, which bags count as normal bags, the color of an inbox row by the days its mail has left, and the texts
-- (money, the click hints). Three files hold the rest of the pure logic (FRV-1076): CoreSelection.lua (the selection,
-- waiting for the next inbox list), CoreRun.lua (a run and the answers to its steps), CoreInbox.lua (a new inbox list
-- while a run goes, the chat line of a run); CorePick.lua has the choice of attachments for a pick (FRV-1247).
-- The inbox comes in as a snapshot read by Inbox.lua:
--   { shown, total, mails = { { index, sender, subject, money, cod, isGM, itemCount, daysLeft, firstLink,
--     firstQuantity, unsafe, noIdentity, kind, selected, items = { { slot, itemID, count, name }, ... } (slot 16 down to 1),
--     slots = { [slot] = item }, unread }, ... } }
-- "unread": the attachments its header counts and the game does not list (yet).
-- A mail is "unsafe" when a value the decisions need was secret or missing: it is never touched. "noIdentity": its
-- days left or first item (its link or count) could not be read, so it cannot be selected. "selected": its entry in the selection, set by
-- ns.PruneSelection.
-- The modes of a run: "gold" (the money), "items" (the items), "all" (the money, then the items of each mail; FRV-351)
-- "selected" (everything of the selected mails; FRV-352) and "pick" (the items a pick of Forever Free Market still needs;
-- CorePick.lua, FRV-1247).

local L = ns.L

-- What the AddOn's split files share with the ones after them, and the state of the collection (FRV-1076): each file
-- takes what it needs from here at its top and hands on what later files need at its end. The state changes, so it is
-- read as a field of this table where it is used: run, auto, lastStep, lastLine, lastRun (Collect.lua)
ns.shared = {}
local S = ns.shared

local ipairs = ipairs
local type = type
local tostring = tostring
local math_floor = math.floor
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
-- (the way ForeverFreeMarket's mail log reads the AH subjects)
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
-- Mode "pick" takes what its pick needs, wherever it lies (CorePick.lua: ns.PickStep)
function ns.NextStep(snapshot, mode, run, freeSlots, keep, room)
    local kinds = run and run.kinds
    local atLimit = type(freeSlots) ~= "number" or freeSlots <= (keep or 0)
    if mode == "pick" then
        return ns.PickStep(snapshot, run, atLimit, room)
    end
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
--   the mode "pick": CorePick.lua, ns.PickWaiting (it needs a run: ns.PickLook)
function ns.Waiting(snapshot, mode, run, kinds, room)
    if mode == "pick" then
        return ns.PickWaiting(snapshot, run, room)
    end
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

-- Handed on to the files after this one
S.MailKey, S.ItemLeft, S.MoneyLeft, S.Wanted = MailKey, ItemLeft, MoneyLeft, Wanted
