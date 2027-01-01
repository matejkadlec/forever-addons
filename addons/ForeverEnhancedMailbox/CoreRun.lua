local _, ns = ...

-- The pure logic of a run: what it remembers, what a step's answer means, what is tried again or given up, and why a mail
-- is left. No game calls (Core.lua describes the snapshot and names the test)
local S = ns.shared

local ipairs = ipairs
local pairs = pairs
local type = type
local tostring = tostring
local math_max = math.max
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove

local Usable = ns.Usable
local MailKey, ItemLeft, MoneyLeft, Wanted, ShiftBelow = S.MailKey, S.ItemLeft, S.MoneyLeft, S.Wanted, S.ShiftBelow
local After = S.After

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
--   pick: what a run of mode "pick" is for and the units it took (CorePick.lua: ns.NewPick)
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
        ns.PickTaken(run, last)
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
    elseif mode == "pick" then
        return ns.PickUnread(snapshot, run)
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
    look.owned, look.pick = run.owned, run.pick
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
    local chosen = run.pick and ns.PickChoice(snapshot, run).set
    for _, mail in ipairs(snapshot.mails) do
        if Usable(mail) and (mail.money > 0 or mail.itemCount > 0) then
            local parts = {}
            if not Wanted(run.mode, run.kinds, mail) then
                parts[1] = run.mode == "selected" and "not selected" or "mail type switched off"
            else
                if mail.money > 0 then
                    parts[1] = "money: " .. ((run.mode == "items" or chosen) and "not taken by this kind of collection"
                        or WHY_TEXTS[MoneyLeft(run, mail, seen)] or ended)
                end
                for _, item in ipairs(mail.items) do
                    local why = run.mode == "gold" and "not taken by this kind of collection"
                        or WHY_TEXTS[ItemLeft(run, mail, item, seen)]
                    parts[#parts + 1] = string_format("slot %d: %s", item.slot, why
                        or chosen and not chosen[item] and "the pick does not need it" or ended)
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

-- Handed on to the files after this one
S.Remembered, S.DropHold = Remembered, DropHold
