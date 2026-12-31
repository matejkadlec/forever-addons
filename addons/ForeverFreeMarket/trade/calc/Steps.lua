local _, FM = ...

-- How a pass runs: its state, its steps and their slices over the frames, with the two parts of it that several steps
-- share: the scans it fills in (Backfill) and the price a craft row is judged at (JudgeSell)
local TC = FM.TradeCalc

local Dec = FM.Dec
local type = type
local ipairs = ipairs
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_byte = string.byte

local HISTORY_MIN, RecordView, RecordIndex = TC.HISTORY_MIN, TC.RecordView, TC.RecordIndex
local CraftRow, Track, EntryMinutes, AddHistory = TC.CraftRow, TC.Track, TC.EntryMinutes, TC.AddHistory
local JudgedBy = TC.JudgedBy

---------------------------------------------------------------- the pass

local function Safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- How far the pass that runs is (FRV-406: the loader over the tables, ui/table/Busy.lua): the steps of its Chain, the
-- one it is in and the share of that one done (Sliced: its entries; the plan: its places, FM.ComputePicks's
-- ctx.onStep, each planning pass in its own slice, FM.PlanPassShare); since = GetTime() at its start, ended = GetTime()
-- at the end of the pass before, again = it follows that one in the same frame. Within one pass the share never goes
-- back (FRV-479): a step's share is held at the highest it reached. plan = the moment of the plan it makes
-- (FM.PlanMoment); alone = it makes only a plan (FM.TradeBusyDelay, FRV-565); timing = its run of core/Timing.lua
-- (FRV-564).
-- What a request that comes while it runs goes by (FRV-568, Join): start = begins its work at the first step; run = the
-- token of the work that counts: the slices of one
-- given up find another and end; first = the number of the Chain's first step; rowsOf = what its rows are made of (nil
-- until it reads anything); planning = its plan step has started, for a request (asked: planRequested
-- then); stale = a request came after its set picks' rows; everything = no row of the pass before stays; restarts = how
-- often it started again; due = it starts again once this scan's line is stored; building = its sources are being built
-- (FRV-867: what drops them meanwhile is the build's to see, not a change of its rows); completed = the completed picks that
-- left for its plan; dones = what runs after it; quiet = the session's first pass, which nobody asked for yet (FRV-569,
-- GoesOn); cause = what started it (words of FM.TIMING_WHY joined by "+"), kept until the next one
-- For a Cancel (trade/calc/Cancel.lua, FRV-1208): before = the trade shown before it; dropped = what its plan step took out of
-- your saved picks; made = its plan is there and logged, only the table is left to draw
local pass = { since = 0, step = 0, steps = 1, first = 1, part = 0, ended = nil, again = false, plan = nil, alone = false,
    timing = nil, start = nil, run = nil, rowsOf = nil, planning = false, asked = false, stale = false,
    everything = false, restarts = 0, due = false, building = false, completed = {}, dones = {}, quiet = false, before = nil, dropped = nil,
    made = false }

-- A pass starts. One that follows the pass before in the same frame (queued) keeps that one's start, so the loader stays
-- up without a gap; its share starts from 0 again, and the loader says so
-- ("Computing again...", FRV-479)
local function PassStart()
    local now = GetTime and GetTime() or 0
    pass.again = pass.ended == now
    if not pass.again then pass.since = now end
    pass.step, pass.steps, pass.first, pass.part, pass.ended, pass.plan, pass.alone, pass.timing = 0, 1, 1, 0, nil, nil, false, nil
    pass.start, pass.run, pass.rowsOf, pass.planning, pass.stale, pass.everything = nil, nil, nil, false, false, false
    pass.restarts, pass.due, pass.completed, pass.dones, pass.quiet = 0, false, {}, {}, false
    pass.before, pass.dropped, pass.made, pass.building = nil, nil, false, false
    TC.storedNow = {}
end

-- Whether the pass's work `mine` (its token) goes on now, as FM.NextFrame asks it: false once it was given up (FRV-568);
-- a number, the seconds until it looks again, while the session's first pass waits for what it stays out of the way of
-- (FM.BackgroundHeld: combat, a deep scan, a feed import; FRV-569). Once you look at the marketplace only the Market Data still
-- being read holds it, for the first second after a login (FRV-1225)
local HOLD_SECONDS, PACK_SECONDS = 0.5, 0.05
local function GoesOn(mine)
    if pass.run ~= mine then return false end
    if FM.PackReading and FM.PackReading() then return PACK_SECONDS end
    if pass.quiet and not FM.TableAnyShown() and FM.BackgroundHeld and FM.BackgroundHeld() then
        return HOLD_SECONDS
    end
    return true
end

-- The pass ended: the table draws its new numbers
local function PassEnd()
    pass.ended = GetTime and GetTime() or 0
end

-- The share of the step done, from the plan's places (FM.ComputePicks: ctx.onStep), held at the highest it reached: a
-- plan whose places fall (a dynamic count, a pick dropped for another) does not move the bar back (FRV-479)
local function PassPart(share)
    if type(share) == "number" then pass.part = math_max(pass.part, math_min(1, share)) end
end

-- FM.RunSliced inside the pass: how far it is goes into the step's share (the Chain starts each step at 0); a second
-- one in the same step (the vendor step's flip sizes) holds the share the first reached until it passes it (FRV-479)
local function Sliced(list, perFrame, fn, onDone)
    local total, mine = #list, pass.run
    FM.RunSliced(list, perFrame, function(entry, i)
        pass.part = math_max(pass.part, i / total)
        return fn(entry, i)
    end, onDone, pass.timing, function() return GoesOn(mine) end)
end

-- A step's work that goes through no one list (FRV-867): work(pause) stops where it calls pause(), once the frame's time is up,
-- and goes on there in the next frame. An error in any of its pieces ends the pass, as one in the step's own call does. Never
-- call pause inside a pcall, a sort's comparison or a loop of pairs over a table that others write (FM.PieceBreak)
local function Pieces(work, done, fail)
    local mine = pass.run
    FM.InPieces(function() work(FM.PieceBreak) end, function() return GoesOn(mine) end, function(err)
        if err then return fail(err) end
        done()
    end, pass.timing, true)
end

local RECORD_STEP = 3 -- the step that stores this scan's line of the craft numbers' history

-- Run steps one after another, each step(done, fail): the next one in the same frame while it has time left (FRV-567),
-- else in the next. first: the number of the first one among the pass's steps (FM.TIMING_STEPS; a plan on the rows kept
-- starts later). onDone runs once, outside the steps: an error of its own is not a step's; onDone(err) when a step ended
-- with one, in its call or in a later frame of its work (fail(err): it was reported already, FRV-570). A work given up
-- meanwhile (FRV-568) ends before its next step, without onDone
local function Chain(steps, onDone, first)
    local i = 0
    pass.steps, pass.first = #steps, first or 1
    local timing, mine = pass.timing, pass.run
    local function Alive() return GoesOn(mine) end
    local inside, ready = false, false -- a step's call runs now; it said done before it returned
    local run
    local function done()
        if inside then
            ready = true
        elseif FM.FrameTimeLeft() then
            return run()
        else
            FM.NextFrame(run, timing, Alive)
        end
    end
    local function fail(err)
        if pass.run == mine and onDone then onDone(err) end
    end
    run = function()
        repeat
            if pass.run ~= mine then return end
            i = i + 1
            if pass.due and pass.first + i - 1 > RECORD_STEP then return TC.StartAgain() end
            pass.step, pass.part = i, 0
            if i > #steps then
                if onDone then onDone() end
                return
            end
            FM.TimingStep(timing, pass.first + i - 1)
            inside, ready = true, false
            local ok, err = pcall(steps[i], done, fail)
            inside = false
            if not ok then
                if geterrorhandler then geterrorhandler()(err) end
                return fail(err)
            end
        until not (ready and FM.FrameTimeLeft())
        if ready then FM.NextFrame(run, timing, Alive) end
    end
    run()
end

local JudgeSell

local function Backfill(sources, latestMinutes, nowMinutes, done)
    local r = FM.R()
    local h = Track().h
    local have = {}
    for _, entry in ipairs(h) do
        local minutes = EntryMinutes(entry)
        -- an estimate this pass stored itself is made again (FRV-568); a scan's own line stays, also when the pass stored
        -- it and started again with a newer snapshot: the scan is one of the past then
        have[minutes] = TC.storedNow[minutes] ~= "~"
    end
    local stamps = {}
    for _, scan in ipairs(r.scans) do
        -- deep scans "r<stamp>,source,...", not the Battle.net feed's: its items only have a record when
        -- something changed, so a view of one of its stamps would miss most items
        if string_byte(scan, 1) == 114 and not scan:find("^r[^,]*,api,") then
            local stamp = scan:match("^(r[^,]*)")
            local minutes = stamp and Dec(string_sub(stamp, 2))
            if minutes and minutes >= nowMinutes - HISTORY_MIN and minutes ~= latestMinutes and not have[minutes] then
                stamps[#stamps + 1] = stamp
                have[minutes] = true
            end
        end
    end
    if #stamps == 0 then return done() end
    local recordsOf = RecordIndex()
    Sliced(stamps, 1, Safe(function(stamp)
        local view = RecordView(stamp, recordsOf)
        local rows, minutes = {}, Dec(string_sub(stamp, 2))
        local function BoughtThen(key) return FM.Buyers(recordsOf(key).list, minutes).last8 end
        for _, craft in ipairs(sources.crafts) do
            local row = CraftRow(craft, view)
            JudgeSell(row, BoughtThen)
            rows[#rows + 1] = row
        end
        AddHistory(minutes, "~", rows)
    end), done)
end

-- The price a craft row is judged at (FM.JudgedPrice, FRV-780; until 1.206 the price now up to 125% of the usual price,
-- the usual price over it): a price now over the item's last days counts as far as it finds buyers. The row keeps its
-- usual price with the days it comes from (row.usual, row.usualDays), its history (row.history) and, judged lower than the
-- price now, that price (row.capped), the units bought in the last 8 hours (row.buyers8), row.sellSrc = "blend" and the
-- price to list it at (row.listAt, FM.RisenListPrice, FRV-783: any other row lists at row.sell). Your own listing's price
-- stays. judgeNow: the pass's time. boughtThen(key): those units at an older scan (Backfill), whose row is judged against
-- the history of now, as the rows of the pass. now: the time to judge at without a pass (trade/RecipeLine.lua)
TC.judgeNow = 0
JudgeSell = function(row, boughtThen, now)
    if not row.sell or row.sellSrc == "own" then return end
    local bought
    row.usual, row.usualDays, row.history, bought = JudgedBy(row.key, now or TC.judgeNow)
    if not row.history or row.sell <= row.history then return end
    if boughtThen then bought = boughtThen(row.key) end
    local judged = FM.JudgedPrice(row.sell, row.history, bought, 1, row.floor)
    if judged < row.sell then
        row.unlisted = row.sellSrc == "last" or nil -- (for the tooltip: the price now is the last one seen)
        row.listAt = FM.RisenListPrice(row.sell, row.history, row.floor)
        row.capped, row.sell, row.sellSrc, row.buyers8 = row.sell, judged, "blend", bought
        row.profit, row.p1g, row.maxMat, row.mainKey, row.payback = nil, nil, nil, nil, nil
        FM.DeriveCraft(row)
    end
end

FM.trade = nil
TC.running = false

-- What makes the pass that runs (or the next one) make a plan (FRV-721); none of the three: it makes the tabs' rows alone
TC.planRequested = false -- you asked for it: Refresh, or a changed input with its trigger ticked
TC.planAuto = nil        -- the ticked trigger of "Auto-refresh triggers" that does ("login" only while no other does)

-- The causes that change only what you hold (your bags, mail and gold), not what the tabs' rows are made of (FRV-767):
-- those of the triggers with holds, { mail, stock, buy, craft = true }
local HOLDINGS = {}
for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
    for _, why in ipairs(trigger.holds and trigger.why or {}) do HOLDINGS[why] = true end
end

-- Handed on to the files after this one
TC.Safe, TC.pass, TC.PassStart, TC.HOLD_SECONDS, TC.GoesOn = Safe, pass, PassStart, HOLD_SECONDS, GoesOn
TC.PassEnd, TC.PassPart, TC.Sliced, TC.RECORD_STEP, TC.Chain = PassEnd, PassPart, Sliced, RECORD_STEP, Chain
TC.Pieces = Pieces
TC.JudgeSell, TC.Backfill, TC.HOLDINGS = JudgeSell, Backfill, HOLDINGS
