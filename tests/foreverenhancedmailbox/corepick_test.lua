local H = require("harness")

-- ForeverEnhancedMailbox CorePick.lua: which attachments a collection for a pick of Forever Free Market takes (FRV-1247).
-- Rules:
--   * whole attachments only: for each need the fewest that cover it, so at most one holds more than was missing
--   * never from COD, GM or secret mail; a refused attachment is replaced by another one, one whose answer is open is not
--   * at the free slots limit only what fits whole into a stack; "bags" when nothing of what is missing does
--   * several picks at once: their needs added up, a shared need (a crafting station) once

local ns = H.LoadAddon("addons/ForeverEnhancedMailbox", { "Locale.lua", "Core.lua", "CoreSelection.lua", "CoreRun.lua",
    "CoreInbox.lua", "CorePick.lua" })
local LEATHER, THREAD, GLOVES = 8170, 14341, 9999

-- A mail of so many attachments { { itemID, count, key }, ... }, the first one in the highest slot
local function Mail(index, attached, fields)
    local mail = { index = index, sender = "Auction House", subject = "Auction won", money = 0, cod = 0, isGM = false, items = {}, slots = {},
        kind = "won", itemCount = #attached, unread = 0 }
    for i, a in ipairs(attached) do
        local item = { slot = #attached + 1 - i, itemID = a[1], count = a[2], name = "Item " .. tostring(a[1]), key = a[3] }
        mail.items[i], mail.slots[item.slot] = item, item
    end
    for field, value in pairs(fields or {}) do mail[field] = value end
    return mail
end

local function Snapshot(mails)
    return ns.AddPlaces({ shown = #mails, total = #mails, mails = mails })
end

local function Need(id, count, shared)
    return { key = tostring(id), itemID = id, name = id == LEATHER and "Rugged Leather" or id == THREAD and "Rune Thread" or "Gloves", count = count,
        shared = shared }
end

local function Run(needs, name)
    return ns.PickLook(ns.NewPick({ { name = name or "Devilsaur Leggings", needs = needs } }))
end

-- The counts of the attachments a run takes, one step after the other, and how it ends
local function Take(snapshot, run, free, keep, room)
    local counts = {}
    for _ = 1, 50 do
        local step = ns.NextStep(snapshot, "pick", run, free or 20, keep or 0, room)
        if step.action ~= "item" then return counts, step.action end
        counts[#counts + 1] = step.item.count
        ns.PickTaken(run, { itemKey = step.item.key or tostring(step.item.itemID), count = step.item.count })
        for i, item in ipairs(step.mail.items) do
            if item == step.item then table.remove(step.mail.items, i) break end
        end
    end
    error("the run does not end")
end

local function Stacks(...)
    local attached = {}
    for i, count in ipairs({ ... }) do attached[i] = { LEATHER, count } end
    return attached
end

H.test("pick: 180 of 320 Rugged Leather: nine stacks of 20, not all", function()
    local mail = Mail(1, Stacks(20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20))
    local counts, ended = Take(Snapshot({ mail }), Run({ Need(LEATHER, 180) }))
    H.same({ #counts, ended, #mail.items }, { 9, "done", 7 }, "180 taken, 140 stay")
end)

H.test("pick: the fewest attachments: the smallest that covers the rest, else the largest", function()
    local function Of(need, ...) return (Take(Snapshot({ Mail(1, Stacks(...)) }), Run({ Need(LEATHER, need) }))) end
    H.same(Of(5, 20, 5, 10), { 5 }, "the exact one")
    H.same(Of(6, 20, 5, 10), { 10 }, "the smallest that covers it")
    H.same(Of(25, 20, 5, 10), { 20, 5 }, "the largest, then what is left")
    H.same(Of(60, 20, 5, 10), { 20, 10, 5 }, "all there is")
    H.same(Of(0.0 + 1, 200), { 200 }, "one big stack is taken whole")
end)

H.test("pick: random mailboxes: what is there is covered, with at most one attachment more than needed", function()
    math.randomseed(1247)
    for round = 1, 500 do
        local mails, total = {}, 0
        for i = 1, math.random(1, 6) do
            local list = {}
            for a = 1, math.random(1, 8) do
                list[a] = { LEATHER, math.random(1, 20) }
                total = total + list[a][2]
            end
            mails[i] = Mail(i, list)
        end
        local need = math.random(1, 200)
        local counts = Take(Snapshot(mails), Run({ Need(LEATHER, need) }))
        local sum, smallest = 0, math.huge
        for _, count in ipairs(counts) do sum, smallest = sum + count, math.min(smallest, count) end
        H.eq(sum >= math.min(need, total), true, "round " .. round .. " covers it")
        H.eq(sum - smallest < need, true, "round " .. round .. " takes none in vain")
    end
end)

H.test("pick: never from COD, GM or secret mail; the line names those that hold what is missing", function()
    local mails = { Mail(1, Stacks(20), { cod = 5 }), Mail(2, Stacks(20), { isGM = true }), Mail(3, Stacks(20), { unsafe = true }),
        Mail(4, Stacks(5)), Mail(5, { { GLOVES, 1 } }, { cod = 5 }) }
    local run = Run({ Need(LEATHER, 20) })
    local waiting = ns.Waiting(Snapshot(mails), "pick", run)
    H.same({ waiting.amount, waiting.mails, waiting.cod, waiting.gm }, { 1, 1, 1, 1 }, "what waits")
    H.same((Take(Snapshot(mails), run)), { 5 }, "the usable mail alone")
    mails[4] = Mail(4, Stacks(5))
    run = Run({ Need(LEATHER, 5) })
    H.eq(ns.Waiting(Snapshot(mails), "pick", run).cod, 0, "nothing is missing: no word of the COD mail")
end)

H.test("pick: the bag limit: only what tops up a stack, then it says what is missing", function()
    local snapshot = Snapshot({ Mail(1, { { LEATHER, 20 }, { LEATHER, 6 }, { THREAD, 5 } }) })
    local run = Run({ Need(LEATHER, 26), Need(THREAD, 5) })
    local step = ns.NextStep(snapshot, "pick", run, 4, 4, { [LEATHER] = 8 })
    H.same({ step.action, step.item.count, step.topUp }, { "item", 6, true }, "the 6 that fit")
    H.eq(ns.NextStep(snapshot, "pick", run, 4, 4).action, "bags", "no stack with room")
    local counts, ended = Take(snapshot, run, 4, 4, { [LEATHER] = 8 })
    H.same({ counts, ended }, { { 6 }, "bags" }, "the rest waits for a slot")
    local left = ns.Waiting(snapshot, "pick", run)
    H.same(left.still, { { name = "Rugged Leather", count = 20 }, { name = "Rune Thread", count = 5 } }, "what is missing")
    H.same({ (Take(snapshot, run, 20, 4)) }, { { 20, 5 } }, "with slots again: the same entry goes on")
end)

H.test("pick: a refused attachment is replaced, one without an answer is not", function()
    local function After(why)
        local mail = Mail(1, { { LEATHER, 20 }, { LEATHER, 19 } })
        local run = Run({ Need(LEATHER, 20) })
        local key = ns.ItemKey(mail, mail.items[1])
        run.skip[key], run.why[key] = 1, why
        local step = ns.NextStep(Snapshot({ mail }), "pick", run, 20, 0)
        local left = ns.Waiting(Snapshot({ mail }), "pick", run)
        return { step.action, step.item and step.item.count or 0, left.failed, left.refused }
    end
    H.same(After("failed"), { "item", 19, 1, 1 }, "refused: the other stack instead")
    H.same(After("noeffect"), { "done", 0, 1, 0 }, "its answer is open: nothing in its place")
end)

H.test("pick: an attachment the game has not named is waited for only while something is missing", function()
    local snapshot = Snapshot({ Mail(1, { { LEATHER, 20 }, { nil, 1 } }, { unread = 2 }) })
    local run = Run({ Need(LEATHER, 20) })
    H.eq(ns.Unread(snapshot, "pick", run), 3, "something is missing")
    Take(snapshot, run)
    H.same({ ns.Unread(snapshot, "pick", run), ns.PickCovered(run) }, { 0, true }, "covered")
    H.eq(ns.RetryWait(run, snapshot, 20, 0), nil, "no more passes")
end)

H.test("pick: gear goes by its full key, not by its item ID", function()
    local snapshot = Snapshot({ Mail(1, { { GLOVES, 1, "9999:1700" }, { GLOVES, 1, "?" }, { GLOVES, 1, "9999:1701" } }) })
    local need = Need(GLOVES, 2)
    H.eq(#(Take(snapshot, Run({ need }))), 0, "a plain need takes no variant")
    need.key = "9999:1701"
    H.eq(#(Take(snapshot, Run({ need }))), 1, "its own variant alone")
end)

H.test("pick: several picks: the needs add up, a shared one counts once", function()
    local pick = ns.NewPick({ { name = "A", needs = { Need(LEATHER, 80), Need(GLOVES, 1, true) } },
        { name = "B", needs = { Need(THREAD, 5), Need(LEATHER, 40), Need(GLOVES, 1, true) } } }, true)
    local counts = {}
    for i, need in ipairs(pick.needs) do counts[i] = need.count end
    H.same({ counts, ns.PickName(pick) }, { { 120, 1, 5 }, "all picks" }, "the sum")
end)

H.test("pick: an entry's tooltip: what of each need is in the mail", function()
    local snapshot = Snapshot({ Mail(1, { { LEATHER, 200 }, { THREAD, 2 } }) })
    H.same(ns.PickInMail(snapshot, Run({ Need(LEATHER, 180), Need(THREAD, 5), Need(GLOVES, 1) }).pick), {
        { name = "Rugged Leather", count = 180, there = 180 }, { name = "Rune Thread", count = 5, there = 2 }, { name = "Gloves", count = 1, there = 0 } },
        "no more than is needed")
end)

-- A chat line without its color codes
local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

H.test("pick: the chat line names what was taken, for which pick, and what is missing when it stopped", function()
    local pick = Run({ Need(LEATHER, 180), Need(THREAD, 5), Need(GLOVES, 1) }).pick
    local function Line(fields, left)
        local info = { mode = "pick", pick = pick, gold = 0, items = 11, mails = 4, startMails = 6, free = 4, keep = 4, left = left or {}, shown = 9, total = 9 }
        for field, value in pairs(fields or {}) do info[field] = value end
        return Plain(ns.SummaryLine(info))
    end
    pick.got = { [tostring(LEATHER)] = 180, [tostring(THREAD)] = 5, [tostring(GLOVES)] = 1 }
    H.eq(Line(), "Collected 180 Rugged Leather and 2 more for Devilsaur Leggings from 4 mails.", "done")
    pick.got = { [tostring(LEATHER)] = 180 }
    local left = { still = { { name = "Rune Thread", count = 5 }, { name = "Gloves", count = 1 } }, amount = 2, mails = 1 }
    H.eq(Line({ reason = "bags" }, left), "Collected 180 Rugged Leather for Devilsaur Leggings from 4 mails, stopped with 4 bag slots free, still missing: "
        .. "5 Rune Thread and 1 more.", "the bag limit")
    H.eq(Line({ reason = "bags", keep = 0, free = 0 }, left), "Collected 180 Rugged Leather for Devilsaur Leggings from 4 mails, stopped, your bags are full, "
        .. "still missing: 5 Rune Thread and 1 more.", "full bags")
    H.eq(Line({ reason = "you stopped it" }, left), "Collected 180 Rugged Leather for Devilsaur Leggings from 4 of 6 mails, stopped: you stopped it, still "
        .. "missing: 5 Rune Thread and 1 more.", "stopped")
    pick.got = {}
    H.eq(Line({ items = 0, mails = 0 }), "Nothing to collect for Devilsaur Leggings.", "nothing there")
end)
