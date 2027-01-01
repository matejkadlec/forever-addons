local _, ns = ...

-- The collection: one take per step from OnUpdate (like Blizzard's Open All), waiting for the next inbox list, its end
-- with the chat line, and its automatic start when the mailbox opens (FRV-603, FRV-661). What a step takes and what its
-- answer means is decided in Core.lua, CoreRun.lua and CoreInbox.lua; the events reach it from ForeverEnhancedMailbox.lua
local L = ns.L
local S = ns.shared

local ipairs = ipairs
local pairs = pairs
local next = next
local pcall = pcall
local type = type
local tostring = tostring
local math_max = math.max
local math_min = math.min
local string_format = string.format

local ADDON_DISPLAY_NAME, SLASH_COMMAND, IsSecret = ns.ADDON_DISPLAY_NAME, ns.SLASH_COMMAND, ns.IsSecret
local engine = ns.engine
local Num, Str, RefreshButton, InboxItemIDs = S.Num, S.Str, S.RefreshButton, S.InboxItemIDs
local CanCheckInbox, Money = S.CanCheckInbox, S.Money

-- Seconds at least between two takes (twice Open All's 0.15 s); then the step waits until no command is pending
local STEP_DELAY = 0.3
-- Seconds a pending command may go without an answer before the run stops
local ANSWER_TIMEOUT = 10
-- Seconds between two looks while an answered take does not show in the inbox yet (up to ns.LATE_WAIT)
local LATE_POLL = 0.2
-- Calls not made in a row because the mail at the index changed before the call: then the run stops
local MAX_REFUSED = 5
-- Seconds between two looks at the inbox while a run waits for the next list (a MAIL_INBOX_UPDATE looks at once)
local WAIT_POLL = 1
-- The automatic collection (FRV-603, FRV-661): seconds after the mailbox opened, or a list came, until it looks at the
-- inbox (the game fills in an AH mail's invoice a moment after it lists the mail, and ForeverFreeMarket logs it from there),
-- seconds between two looks while it cannot start yet, and seconds it stays ready after the wait the game puts before
-- the next list (a mailbox opened again within a minute shows the list of before until then)
local AUTO_SETTLE, AUTO_POLL, AUTO_LIMIT = 1, 0.2, 30
-- The sound at the end of a run (a SOUNDKIT key: a completed quest; FRV-593), and the ends that are the player's own
-- doing, which stay silent
local END_SOUND = "IG_QUEST_LIST_COMPLETE"
local SILENT_ENDS = { stopped = true, closed = true, inbox = true, off = true, openAll = true, world = true }
-- The other ends after which no empty letter is deleted either: the game or the server refused the calls (FRV-1259)
local FAILED_ENDS = { timeout = true, blocked = true, error = true }

--------------------------------------------------------------------------------
-- The collection (one take per step, from OnUpdate)
--------------------------------------------------------------------------------

-- The running collection (CoreRun.lua: ns.NewRun), or nil
S.run = nil
-- The automatic collection of this visit to the mailbox (FRV-603): { nextLook, untilAt, updated } from MAIL_SHOW
-- until it started or gave up; nil otherwise (so it starts at most once per visit, also not again after the player
-- stopped it)
S.auto = nil
-- What the automatic runs of this session could not take, per key (CoreRun.lua: ns.LeftCounts): it starts no other one
local refused = {}
-- The takes of the last runs that may still show in the inbox (CoreSelection.lua: ns.KeepOpenTakes, FRV-1048)
local openTakes = {}
-- The last step and what it did, and the chat line of the last run (/fem debug)
S.lastStep = nil
S.lastLine = nil
-- What the last run left in the inbox and what its answers were (/fem debug): { left = { { ns.Identity(mail)..., why } },
-- answers }
S.lastRun = nil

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

-- True while a collection runs; its mode ("gold", "items", "all", "selected" or "pick")
function ns.IsRunning()
    return S.run ~= nil
end

function ns.RunMode()
    return S.run and S.run.mode
end

-- True while the running collection waits for the next inbox list
function ns.IsWaiting()
    return S.run ~= nil and S.run.waiting ~= nil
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

-- A run of another mode does not follow the ticks: note once, before its first take, which mails are ticked (CoreSelection.lua:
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

-- A selected run: its entries follow the mail of a take that worked (CoreSelection.lua: ns.FollowSelected, which also moves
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

-- Count what came of the takes that had no effect in time (CoreRun.lua: ns.CountLate). lastEmptied: the last take emptied
-- its mail in this look
local function CountLate(current, snapshot, targets, now, lastEmptied)
    local gone = ns.CountLate(current, targets, snapshot, Emptied(current, snapshot) - (lastEmptied and 1 or 0))
    for _, late in ipairs(gone) do
        current.answers.slowest = math_max(current.answers.slowest, now - late.at)
    end
    CountStacked(current, gone)
    return gone
end

-- A new inbox list may have come since the run's last reading: what the run remembers moves over to it (CoreInbox.lua:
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
    local look = current.pick and ns.PickLook(current.pick) or nil
    local waiting = ns.Waiting({ mails = new.fresh or snapshot.mails }, current.mode, look, current.kinds).mails
    if new.fresh then
        -- (those pushed out wait on the server again)
        current.startMails = current.startMails + waiting
            - ns.Waiting({ mails = new.out }, current.mode, look, current.kinds).mails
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
    S.lastRun = { left = left, at = GetTime(), answers = string_format("%d taken, %d refused by the server, %d without "
        .. "effect, %d shown late in the inbox but taken, the slowest shown after %.2f s, %d more passes", answers.taken,
        answers.failed, answers.noeffect, answers.late, answers.slowest, answers.passes) }
end

-- The sound at the end of a run (off by default), also of one that started by itself
local function PlayEndSound(reason)
    local kit = type(SOUNDKIT) == "table" and SOUNDKIT[END_SOUND]
    if ns.GetDB().endSound and not SILENT_ENDS[reason or ""] and type(kit) == "number" and PlaySound then
        PlaySound(kit)
    end
end

-- End the run with its chat line: reason nil (nothing left), "bags" or a key of STOP_TEXTS
local function Finish(reason)
    local current = S.run
    if not current then
        return
    end
    S.run = nil
    SetTicking(false)
    -- once the mailbox closed the inbox cannot be read again: the run's last reading counts
    local snapshot = current.snapshot
    local open = ns.InboxOpen()
    if open then
        snapshot = ns.ReadInbox(false, current.pick)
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
        S.lastStep = last.text .. ": " .. (outcome or "no answer before the stop")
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
        pick = current.pick,
        gold = current.gold,
        items = current.items,
        mails = current.mails,
        startMails = current.startMails,
        reason = reason == "bags" and "bags" or (reason and STOP_TEXTS[reason] or nil),
        free = current.free,
        keep = current.keep,
        left = ns.Waiting(snapshot, current.mode, current, nil, room),
        shown = snapshot.shown,
        -- (what the server still holds is no news for a pick that has all it needs)
        total = ns.PickCovered(current) and snapshot.shown or snapshot.total,
        unanswered = unanswered,
        stacked = current.stacked,
        stacks = current.stacks,
        netted = current.netted,
        lists = current.lists,
        lost = current.lost and reason ~= "list"
    })
    S.lastLine = line
    ns.Print(line)
    RefreshButton()
    -- the automatic run is at the bag limit while the server holds more mail: gold needs no slot, so it goes on for it
    if reason == "bags" and current.auto and current.mode == "all" and ns.ShouldWait(snapshot, current.refresh) then
        ns.Start("gold")
    end
    if not S.run then
        PlayEndSound(reason)
        -- the empty letters go after a collection, unless the player or a failed call ended it (Letters.lua)
        if reason and (SILENT_ENDS[reason] or FAILED_ENDS[reason]) then
            ns.EndLetters(reason)
        else
            ns.ArmLetters()
        end
    end
end

-- Stop the running collection, or the deleting of empty letters (the stop sign, /fem stop, /fem off, the mailbox closing,
-- ...); false when neither ran
function ns.Stop(reason)
    -- Open All takes everything itself
    if reason == "openAll" then
        S.auto = nil
    end
    if not S.run then
        -- the inbox hides for a moment while the mailbox opens (MailFrame_Show), and Send Mail may be looked at before
        -- anything goes: only a deleting that has begun ends with it
        if reason == "inbox" and not ns.IsClearing() then
            return false
        end
        return ns.EndLetters(reason or "stopped")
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
        and (S.run.mode ~= "selected" or SameIdentity(mail, money, itemCount, daysLeft, firstQuantity, firstLink))
    if not sameMail then
        S.run.refused = (S.run.refused or 0) + 1
        S.lastStep = "not called: the mail at index " .. step.index .. " changed before the call"
        if S.run.refused >= MAX_REFUSED then
            Finish("changed")
        else
            S.run.nextAt = GetTime() + STEP_DELAY
        end
        return
    end
    local text = StepText(step)
    S.run.refused = 0
    S.run.last = {
        kind = step.action, index = step.index, slot = step.slot, key = step.key, money = mail.money,
        itemID = step.item and step.item.itemID, count = step.item and step.item.count,
        -- (a run for a pick counts its units by the key it chose the item by)
        itemKey = S.run.pick and step.item and (step.item.key or tostring(step.item.itemID)) or nil,
        sender = mail.sender, subject = mail.subject, at = GetTime(), moneyBefore = Money(),
        text = text, topUp = step.topUp,
        place = mail.place, holding = #snapshot.full,
        empties = (mail.money > 0 and 1 or 0) + mail.itemCount == 1,
        -- a selected run: the selection's entry of this mail (it follows the mail once the take worked)
        entry = type(mail.selected) == "table" and mail.selected or nil
    }
    S.run.last.listed = ns.Listed(targets, S.run.last)
    S.run.lateUntil = nil
    S.run.signals = {}
    S.run.nextAt = GetTime() + STEP_DELAY
    S.run.steps = S.run.steps + 1
    -- the globals by name at the time of the call, so hooks made after this file ran (ForeverFreeMarket's) see it
    local ok, err
    if step.action == "money" then
        ok, err = pcall(_G.TakeInboxMoney, step.index)
    else
        ok, err = pcall(_G.TakeInboxItem, step.index, step.slot)
    end
    S.lastStep = text .. (ok and ", called" or (", failed: " .. tostring(err)))
    -- (an ADDON_ACTION_BLOCKED during the call may have ended the run already)
    if not ok and S.run then
        Finish("error")
    end
end

-- Nothing left that this pass takes: when something could not be taken or read, look at it again in a moment (FRV-932,
-- CoreRun.lua: ns.RetryWait); false when there is nothing to try again, and "bags" when only the bag limit keeps it from
-- trying (what it could not take then waits for a free slot like the rest)
local function TryAgainLater(snapshot, now, free)
    local wait, atLimit = ns.RetryWait(S.run, snapshot, free, S.run.keep, RoomAtLimit(S.run, snapshot, free))
    if atLimit then
        ns.ClearPass(S.run)
        return "bags"
    end
    if not wait and ns.GiveUp(S.run) then
        wait = 0
    end
    if not wait then
        return false
    end
    S.run.nextPass = true
    S.run.nextAt = now + wait
    S.lastStep = string_format("trying again in %d s what could not be taken or read (pass %d of %d)", wait, S.run.pass + 1,
        #ns.RETRY_WAITS)
    return true
end

-- Start waiting for the next inbox list (FRV-350): one chat line with the mails left on the server and the wait
local function StartWait(snapshot, now)
    local canCheck, seconds = CanCheckInbox()
    local wait = ns.WaitSeconds(canCheck, seconds)
    S.run.waiting = { start = now, seconds = wait, shown = snapshot.shown, checked = false, nextLook = now + WAIT_POLL }
    S.run.pendingSince = nil
    S.lastStep = string_format("waiting %d s for the next inbox list (%d of %d mails shown)", wait, snapshot.shown,
        snapshot.total)
    ns.Print(ns.WaitLine(snapshot.total - snapshot.shown, wait, SLASH_COMMAND))
    RefreshButton()
end

-- A look at the inbox while the run waits: go on with a new list, end, stop, or ask for the list once the wait is
-- over (CheckInbox, only while the game allows it and once per wait). The 10 s answer stop does not count here
local function WaitStep(now)
    local wait = S.run.waiting
    if not wait.updated and now < wait.nextLook then
        return
    end
    wait.updated = false
    wait.nextLook = now + WAIT_POLL
    local snapshot = ns.ReadInbox(false, S.run.pick)
    S.run.snapshot = snapshot
    local came = FollowList(S.run, snapshot)
    CountLate(S.run, snapshot, ns.ListTargets(snapshot), now, false)
    KeepFull(S.run, snapshot)
    -- (a take that showed late was the last thing its pick needed)
    if ns.PickCovered(S.run) then
        Finish(nil)
        return
    end
    local free
    if S.run.mode ~= "gold" then
        free = ns.FreeSlots()
        S.run.free = free
    end
    local step = ns.NextStep(snapshot, S.run.mode, S.run, free, S.run.keep, RoomAtLimit(S.run, snapshot, free))
    local canCheck = CanCheckInbox()
    local action = ns.WaitNext(wait, now, snapshot, step, canCheck)
    local newList = came or snapshot.shown > wait.shown
    if newList then
        -- what the new list brings gets all its passes
        S.run.pass = 0
    end
    if action == "resume" then
        if newList then
            S.run.lists = S.run.lists + 1
        end
        -- "from 2 of 9 mails" counts the mails of the new list too
        S.run.startMails = S.run.mails + ns.Waiting(snapshot, S.run.mode, S.run).mails
        S.run.waiting = nil
        S.run.nextAt = now
        S.lastStep = string_format("a new inbox list: %d of %d mails shown", snapshot.shown, snapshot.total)
        RefreshButton()
    elseif action == "bags" then
        Finish("bags")
    elseif action == "end" then
        -- (a new list may come before its attachments can be read)
        local again = newList and TryAgainLater(snapshot, now, free)
        if again == true then
            -- when they give nothing, the run ends with this list
            S.run.lastList = true
            S.run.waiting = nil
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
        S.lastStep = "CheckInbox()" .. (ok and ", called" or (", failed: " .. tostring(err)))
    end
end

-- Whether something is collected without a click
local function AutoOn()
    local db = ns.GetDB()
    return db.enabled and (db.autoGold or db.autoItems)
end

-- The mailbox opened: the automatic collection is ready until it started or its time is over
local function ArmAuto()
    if S.run or not AutoOn() then
        return
    end
    local now = GetTime()
    S.auto = { nextLook = now + AUTO_SETTLE,
        untilAt = now + ns.WaitSeconds(CanCheckInbox()) + AUTO_LIMIT }
    SetTicking(true)
end

-- An inbox list came: look a moment later (the first update after a look counts, so a burst does not put it off)
local function AutoUpdated()
    if S.auto and not S.auto.updated then
        S.auto.updated = true
        S.auto.nextLook = GetTime() + AUTO_SETTLE
    end
end

-- The mode of the automatic run when it finds something to take in this list, else nil (items that do not fit at the
-- bag limit, and what an automatic run was refused before, are nothing to take), and whether the list holds
-- attachments the game has not loaded yet
local function AutoMode(snapshot)
    local db = ns.GetDB()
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
    if now > S.auto.untilAt then
        S.auto = nil
        return
    end
    if now < S.auto.nextLook then
        return
    end
    S.auto.nextLook, S.auto.updated = now + AUTO_POLL, nil
    if not AutoOn() or ns.OpenAllRunning() then
        S.auto = nil
        return
    end
    if not ns.InboxOpen() or ns.CommandPending() or (S.letters and S.letters.last) then
        return
    end
    -- (for the gold alone the headers are enough) no mail shown: the list has not come yet
    local snapshot = ns.ReadInbox(not ns.GetDB().autoItems)
    if snapshot.shown == 0 then
        return
    end
    local mode, unread = AutoMode(snapshot)
    -- (the empty letters wait for the first look that finds nothing to collect)
    S.auto.looked = S.auto.looked or not (mode or unread)
    if mode then
        S.auto = nil
        ns.Start(mode)
        if S.run then
            S.run.auto = true
            -- (the "#" button stays usable while this one runs)
            RefreshButton()
        end
    elseif unread then
        S.auto.nextLook = now + AUTO_SETTLE
    else
        -- this may still be the list of the visit before: the next one is looked at when it comes
        S.auto.nextLook = S.auto.untilAt
    end
end

-- One step: once the last take has its answer, read the inbox, count the answer, then take the next thing
OnUpdate = function()
    local now = GetTime()
    if not S.run then
        if S.auto then
            AutoStep(now)
        end
        if S.letters and not S.run then
            ns.LettersStep(now)
        end
        if not (S.run or S.auto or ns.LettersAwake()) then
            SetTicking(false)
        end
        return
    end
    if S.run.waiting then
        WaitStep(now)
        return
    end
    if now < S.run.nextAt then
        return
    end
    local last = S.run.last
    -- one mail command at a time: wait for the answer to ours (or to anyone's)
    if ns.CommandPending() then
        S.run.pendingSince = S.run.pendingSince or now
        if now - (last and last.at or S.run.pendingSince) >= ANSWER_TIMEOUT then
            Finish("timeout")
        end
        return
    end
    S.run.pendingSince = nil
    local snapshot = ns.ReadInbox(false, S.run.pick)
    S.run.snapshot = snapshot
    if last then
        S.run.signals.moneyDelta = Money() - last.moneyBefore
    end
    FollowList(S.run, snapshot, S.run.signals)
    local targets = ns.ListTargets(snapshot)
    ns.OwnedLeft(S.run, targets, snapshot, ns.GetSelection and ns.GetSelection())
    local outcome, lastEmptied
    if last then
        last.moved = ns.OthersLeft(S.run, targets, last.key)
        outcome = ns.Outcome(last, targets, snapshot, S.run.signals)
        -- answered, but the inbox still lists it: it gets a moment to show it, taking it twice would be refused
        if outcome == "late" or outcome == "noeffect" then
            S.run.lateUntil = S.run.lateUntil or now + ns.LATE_WAIT
            if now < S.run.lateUntil then
                S.run.nextAt = now + LATE_POLL
                return
            end
        end
        lastEmptied = outcome == "success" and EmptiedIts(S.run, last, snapshot)
        ns.RecordOutcome(S.run, last, outcome, lastEmptied)
        if outcome == "success" then
            if S.run.list and ns.InTransit(snapshot) then
                S.run.list.took = last
            end
            S.run.answers.slowest = math_max(S.run.answers.slowest, now - last.at)
            if last.topUp then
                S.run.stacked = S.run.stacked + 1
            end
        end
        S.lastStep = last.text .. ": " .. outcome
        S.run.last = nil
    end
    local gone = CountLate(S.run, snapshot, targets, now, lastEmptied)
    local free
    if S.run.mode ~= "gold" then
        free = ns.FreeSlots()
        S.run.free = free
    end
    if S.run.nextPass then
        S.run.nextPass = nil
        ns.NextPass(S.run)
    end
    -- a selected run: which mails are still selected (a mail that changed before the call drops out here)
    FollowSelection(S.run, snapshot, last, outcome, gone)
    KeepFull(S.run, snapshot, lastEmptied)
    -- the stack rule's safety net: a take at the limit that used a slot after all (the free slots fell below what
    -- they were at the first top-up) turns the rule off for the rest of the run
    if S.run.limitFree and free and free < S.run.limitFree then
        S.run.netted = true
        S.run.stacked = math_max(0, S.run.stacked - (S.run.limitFree - free))
        S.run.limitFree = nil
    end
    local step = ns.NextStep(snapshot, S.run.mode, S.run, free, S.run.keep, RoomAtLimit(S.run, snapshot, free))
    if step.action == "done" or step.action == "bags" then
        local again = TryAgainLater(snapshot, now, free)
        if again == true then
            return
        end
        if step.action == "bags" or again == "bags" then
            Finish("bags")
        elseif S.run.lost then
            Finish("list")
        elseif not S.run.lastList and ns.ShouldWait(snapshot, S.run.refresh) and not ns.PickCovered(S.run) then
            StartWait(snapshot, now)
        else
            Finish(nil)
        end
    elseif S.run.unclear then
        -- (which of the mails were ticked is not known for sure any more)
        Finish("list")
    else
        if step.topUp then
            S.run.limitFree = S.run.limitFree or free
        else
            S.run.limitFree = nil
        end
        Take(step, snapshot, targets)
    end
end

-- Start a collection ("gold", "items", "all" or "selected") from the menu or /fem gold, items, all, selected; "pick" with what
-- it is for (CorePick.lua: ns.NewPick) from the "#" button's menu or /fem pick
function ns.Start(mode, pick)
    if not ns.settings then
        return
    end
    local db = ns.GetDB()
    if not db.enabled then
        ns.PrintError(string_format(L.ERROR_START_DISABLED, ADDON_DISPLAY_NAME, SLASH_COMMAND))
        return
    end
    if S.run then
        ns.PrintError(string_format(L.ERROR_START_RUNNING, SLASH_COMMAND))
        return
    end
    if mode == "selected" and not db.selectBoxes then
        ns.PrintError(string_format(L.ERROR_START_NO_BOXES, L.SETTINGS_BOXES, SLASH_COMMAND))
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
    local snapshot = ns.ReadInbox(false, pick)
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
    S.auto = nil
    ns.PauseLetters()
    S.run = ns.NewRun(mode)
    -- the settings as they are at the start hold for the whole run; the selected mails are the player's pick, so
    -- the kinds do not apply to them, and they are all in the list shown (no waiting for the next one); nor do the kinds apply
    -- to what a pick of Forever Free Market needs
    S.run.kinds = mode ~= "pick" and ns.CleanKinds(db.kinds) or nil
    S.run.pick = pick
    S.run.stacks = mode ~= "gold" and db.stacks
    S.run.refresh = db.refresh and mode ~= "selected"
    S.run.snapshot = snapshot
    -- the last reading that was not in transit, to tell a new list by (FollowList)
    S.run.list = not ns.InTransit(snapshot) and snapshot or nil
    NoteTicks(S.run)
    S.run.startMails = ns.Waiting(snapshot, mode, S.run).mails
    S.run.keep = db.keepFree
    S.run.moneyStart = Money()
    S.run.nextAt = 0
    SetTicking(true)
    RefreshButton()
end

-- Handed on to the events (ForeverEnhancedMailbox.lua calls them when they come)
S.ArmAuto, S.AutoUpdated = ArmAuto, AutoUpdated
-- ... and to the empty letters (Letters.lua), which go at the same pace
S.SetTicking, S.STOP_TEXTS = SetTicking, STOP_TEXTS
S.STEP_DELAY, S.ANSWER_TIMEOUT, S.LATE_POLL = STEP_DELAY, ANSWER_TIMEOUT, LATE_POLL
