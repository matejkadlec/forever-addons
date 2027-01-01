local _, ns = ...

-- The pure logic of "Collect items for <pick>" (FRV-1247, mode "pick"): which attachments cover what a pick of Forever Free
-- Market still needs. No game calls (tested in tests/foreverenhancedmailbox/corepick_test.lua; Core.lua describes the
-- snapshot, CoreRun.lua a run). What the run is for is run.pick = { name, all (every pick at once), needs = { { key, itemID,
-- name, count }, ... }, got = { [key] = units this run took } }.
-- An attachment is taken whole (the game splits none), so for each need the fewest that cover it are chosen: the smallest
-- one that covers what is still missing alone, else the largest, and so on. So at most one of them holds more than was
-- missing. Chosen again at every step, from what the inbox lists then
local S = ns.shared
local L = ns.L

local ipairs = ipairs
local type = type
local tostring = tostring
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_remove = table.remove

local Usable, Fits, Value, Count = ns.Usable, ns.Fits, ns.Value, ns.Count
local ItemLeft = S.ItemLeft

-- What a collection is for, from picks as Forever Free Market tells them (Picks.lua): one of them, or several added up (a
-- shared need, a crafting station say, serves them all, so it counts once)
function ns.NewPick(picks, all)
    local pick, at = { name = picks[1] and picks[1].name, all = all or nil, needs = {}, got = {} }, {}
    for _, from in ipairs(picks) do
        for _, need in ipairs(from.needs) do
            local known = at[need.key]
            if not known then
                known = { key = need.key, itemID = need.itemID, name = need.name, count = 0 }
                at[need.key], pick.needs[#pick.needs + 1] = known, known
            end
            known.count = need.shared and math_max(known.count, need.count) or known.count + need.count
        end
    end
    return pick
end

-- A run that took nothing yet, to look at what waits for a pick
function ns.PickLook(pick)
    local look = ns.NewRun("pick")
    look.pick = pick
    return look
end

-- The units of a need the run has not taken yet
local function Missing(pick, need)
    return math_max(0, need.count - (pick.got[need.key] or 0))
end

-- Whether a run for a pick has all it needs (false for any other run)
function ns.PickCovered(run)
    if not run.pick then
        return false
    end
    for _, need in ipairs(run.pick.needs) do
        if Missing(run.pick, need) > 0 then
            return false
        end
    end
    return true
end

-- Count a take that worked (last.itemKey: the key of its item, nil for any other run's)
function ns.PickTaken(run, last)
    if run.pick and last.itemKey then
        run.pick.got[last.itemKey] = (run.pick.got[last.itemKey] or 0) + (last.count or 1)
    end
end

-- The key of an attachment as the needs name it (Picks.lua sets it for items with "of the ..." variants), nil while the
-- game has not named the item
local function KeyOf(item)
    return item.itemID and (item.key or tostring(item.itemID)) or nil
end

-- The place in found of the next attachment for so many missing units: the smallest that covers them alone, else the
-- largest; the topmost of equal ones
local function Next(found, missing)
    local best
    for i, entry in ipairs(found) do
        local count, other = entry.item.count, best and found[best].item.count
        if not best or count >= missing and (other < missing or count < other) or count < missing and other < count then
            best = i
        end
    end
    return best
end

-- What the run takes of a reading of the inbox:
--   list: { { mail, item, need }, ... } the attachments it still takes, in the order of the needs; set: item -> true
--   of: key -> { need, found = those it may take, units = of all of them, missing = units the list does not cover }
--   failed, refused: attachments it could not take and nothing else covers (refused: the server did not give them)
-- room: only attachments that fit whole into a stack the bags hold
function ns.PickChoice(snapshot, run, room)
    local choice = { list = {}, set = {}, of = {}, failed = 0, refused = 0 }
    for _, need in ipairs(run.pick.needs) do
        choice.of[need.key] = { need = need, found = {}, units = 0, missing = Missing(run.pick, need), late = 0, refused = 0 }
    end
    local seen = {}
    for _, mail in ipairs(snapshot.mails) do
        for _, item in ipairs(Usable(mail) and mail.items or {}) do
            local why = ItemLeft(run, mail, item, seen)
            local of = choice.of[KeyOf(item) or ""]
            if of and why == "failed" then
                of.refused = of.refused + 1
            elseif of and why then
                -- (it may still show as taken: nothing else is taken in its place meanwhile)
                of.late, of.missing = of.late + 1, math_max(0, of.missing - item.count)
            elseif of and (not room or Fits(room, item)) then
                of.found[#of.found + 1] = { mail = mail, item = item, need = of.need }
                of.units = of.units + item.count
            end
        end
    end
    for _, need in ipairs(run.pick.needs) do
        local of = choice.of[need.key]
        while of.missing > 0 and #of.found > 0 do
            local entry = table_remove(of.found, Next(of.found, of.missing))
            choice.list[#choice.list + 1], choice.set[entry.item] = entry, true
            of.missing = math_max(0, of.missing - entry.item.count)
        end
        choice.failed = choice.failed + of.late
        if of.missing > 0 then
            choice.failed, choice.refused = choice.failed + of.refused, choice.refused + of.refused
        end
    end
    return choice
end

-- The next step of a run for a pick, as ns.NextStep gives it
function ns.PickStep(snapshot, run, atLimit, room)
    local entry = ns.PickChoice(snapshot, run).list[1]
    if not entry then
        return { action = "done" }
    end
    if atLimit then
        entry = ns.PickChoice(snapshot, run, room or {}).list[1]
        if not entry then
            return { action = "bags" }
        end
    end
    return { action = "item", index = entry.mail.index, slot = entry.item.slot, item = entry.item, mail = entry.mail,
        key = ns.ItemKey(entry.mail, entry.item), topUp = atLimit or nil }
end

-- The attachments nobody can name yet, while the pick still misses something
function ns.PickUnread(snapshot, run)
    local count = 0
    for _, mail in ipairs(ns.PickCovered(run) and {} or snapshot.mails) do
        if Usable(mail) then
            count = count + (mail.unread or 0)
            for _, item in ipairs(mail.items) do
                count = count + (item.itemID and 0 or 1)
            end
        end
    end
    return count
end

-- What waits for a pick, as ns.Waiting gives it (amount: attachments; cod, gm: mails left alone that hold what it misses),
-- with still = { { name, count }, ... }: the units of each need that are there for it and not taken yet
function ns.PickWaiting(snapshot, run, room)
    local choice = ns.PickChoice(snapshot, run)
    local result = { amount = #choice.list, mails = 0, cod = 0, gm = 0, off = 0, failed = choice.failed,
        refused = choice.refused, unread = ns.PickUnread(snapshot, run), needSlot = 0, still = {} }
    local mails, units = {}, {}
    for _, entry in ipairs(choice.list) do
        if not mails[entry.mail] then
            mails[entry.mail], result.mails = true, result.mails + 1
        end
        if not Fits(room, entry.item) then
            result.needSlot = result.needSlot + 1
        end
        units[entry.need] = (units[entry.need] or 0) + entry.item.count
    end
    for _, need in ipairs(run.pick.needs) do
        if units[need] then
            result.still[#result.still + 1] = { name = need.name, count = math_min(units[need], Missing(run.pick, need)) }
        end
    end
    for _, mail in ipairs(snapshot.mails) do
        local wanted = false
        for _, item in ipairs(not mail.unsafe and not Usable(mail) and mail.items or {}) do
            local of = choice.of[KeyOf(item) or ""]
            wanted = wanted or of ~= nil and of.missing > 0
        end
        if wanted then
            local kind = mail.isGM == true and "gm" or "cod"
            result[kind] = result[kind] + 1
        end
    end
    return result
end

-- What of each need is in the mail (an entry's tooltip): { { name, count = what is needed, there = of it in the mail } }
function ns.PickInMail(snapshot, pick)
    local look, list = ns.PickLook(pick), {}
    local still = {}
    for _, entry in ipairs(ns.PickChoice(snapshot, look).list) do
        still[entry.need] = (still[entry.need] or 0) + entry.item.count
    end
    for _, need in ipairs(pick.needs) do
        list[#list + 1] = { name = need.name, count = need.count, there = math_min(need.count, still[need] or 0) }
    end
    return list
end

--------------------------------------------------------------------------------
-- The words of its chat line (CoreInbox.lua: ns.SummaryLine)
--------------------------------------------------------------------------------

-- "180 Rugged Leather and 2 more" of a list of { name, count }, nil for an empty one
local function Named(list)
    if not list[1] then
        return nil
    end
    local text = Value(list[1].count) .. " " .. tostring(list[1].name)
    return #list > 1 and string_format(L.PICK_AND_MORE, text, Value(#list - 1)) or text
end
ns.PickNamed = Named

-- "Devilsaur Leggings", "all picks"
function ns.PickName(pick)
    return pick.all and L.PICK_ALL or tostring(pick.name)
end

-- "180 Rugged Leather and 2 more for Devilsaur Leggings": what a run took, nil for nothing
function ns.PickCollected(pick)
    local got = {}
    for _, need in ipairs(pick.needs) do
        if (pick.got[need.key] or 0) > 0 then
            got[#got + 1] = { name = need.name, count = pick.got[need.key] }
        end
    end
    local named = Named(got)
    return named and string_format(L.PICK_FOR, named, ns.PickName(pick))
end

-- Why a run for a pick ended early and what is still missing of it: "stopped with 5 bag slots free, still in the mail for
-- it: 60 Rune Thread"
function ns.PickStopped(info, left)
    local clause
    if info.reason ~= "bags" then
        clause = string_format(L.STOPPED, info.reason)
    elseif (info.keep or 0) > 0 then
        clause = string_format(L.PICK_STOPPED_BAGS, Count(info.free or 0, L.BAG_SLOT, L.BAG_SLOTS))
    else
        clause = L.PICK_STOPPED_FULL
    end
    local still = type(left.still) == "table" and Named(left.still)
    return still and clause .. string_format(L.PICK_STILL, still) or clause
end
