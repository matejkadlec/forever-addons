local _, ns = ...

-- The pure logic of the selection (FRV-352): which mails can be selected, a mail's identity and matching it to the inbox,
-- the ticks while a run goes; and whether a run waits for the next inbox list. No game calls (Core.lua describes the
-- snapshot and names the test)
local L = ns.L
local S = ns.shared

local ipairs = ipairs
local pairs = pairs
local type = type
local tostring = tostring
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove

local Value = ns.Value
local MailKey = S.MailKey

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

-- Handed on to the files after this one
S.HoldsAny, S.ShiftBelow, S.LessTarget, S.After = HoldsAny, ShiftBelow, LessTarget, After
