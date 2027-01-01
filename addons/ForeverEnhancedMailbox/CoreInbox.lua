local _, ns = ...

-- The pure logic of a new inbox list in the middle of a run (what the run remembers moves over to it), and the chat line
-- of a run. No game calls (Core.lua describes the snapshot and names the test)
local L = ns.L
local S = ns.shared

local ipairs = ipairs
local pairs = pairs
local next = next
local type = type
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove

local Value, Count = ns.Value, ns.Count
local MailKey, HoldsAny, LessTarget, Remembered = S.MailKey, S.HoldsAny, S.LessTarget, S.Remembered
local DropHold = S.DropHold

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
--   pick: what a run of mode "pick" was for and took (CorePick.lua: ns.NewPick); its line names the items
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
        items = info.pick and ns.PickCollected(info.pick) or Count(info.items, L.ITEM, L.ITEMS)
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
        if info.pick then
            line = string_format(L.PICK_FOR, line, ns.PickName(info.pick))
        end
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
    if info.pick and info.reason then
        clauses[#clauses + 1] = ns.PickStopped(info, left)
    elseif info.reason == "bags" then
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
