-- ForeverMarket trade/Picks.lua: a plan made over several frames, candidate by candidate (FRV-570).
-- Rules:
--   * the plan is the same wherever its frames end: the tests of the plans below run once more with the frame over after
--     every candidate and every planning pass
--   * a frame does no more than its budget and the candidate at work
--   * given up in the middle, it leaves the plan shown untouched, and the next one is complete
--   * a pick judged between two of its frames (an edit, a tooltip) changes nothing of it
--   * units that came or left meanwhile start it again, three times at most; new tables with the same units do not
--   * an error in a later frame ends the pass with it: nothing runs on, the next plan is made

local H = require("harness")
local M = require("passmarket")
local Frames = require("frames")

---------------------------------------------------------------- the plans of other tests, a frame per candidate

local cuts = 0
do
    local register, load = H.test, H.LoadAddon
    local function LoadCut(...)
        local FM, env = load(...)
        if FM.PlanBreak then
            FM.PlanBreak = function()
                cuts = cuts + 1
                coroutine.yield()
            end
        end
        return FM, env
    end
    for _, name in ipairs({ "picks", "picksformula", "pickscount", "setpicks", "freezepick", "flipvendor", "stations", "usecrafts" }) do
        H.test = function(title, fn)
            register("a frame per candidate: " .. title, function()
                H.LoadAddon = LoadCut
                local ok, err = pcall(fn)
                H.LoadAddon = load
                if not ok then error(err, 0) end
            end)
        end
        dofile("tests/forevermarket/" .. name .. "_test.lua")
    end
    H.test = register
end

H.test("plan over frames: those tests did end its frames", function()
    H.eq(cuts > 1000, true, cuts .. " times")
end)

---------------------------------------------------------------- the fixture market, open on Picks

-- Open on Picks with its rows and a plan; then w.Cut() = a frame per candidate, w.pieces counts the plan's frames, w.plans
-- its planning passes
local function Planned()
    local FM, env = M.Load()
    Frames(env, 0.05)
    FM.TableShown, FM.PicksShown = function() return true end, function() return true end
    FM.EnsureTrade()
    env.AllFrames()
    H.same({ FM.trade.err, #FM.trade.picks > 0 }, { nil, true }, "(a plan shown)")
    local w = { breaks = 0, plans = 0 }
    local pass, stop = FM.PlanPass, FM.PlanBreak
    FM.PlanPass = function(...)
        w.plans = w.plans + 1
        return pass(...)
    end
    FM.PlanBreak = function(step)
        w.breaks = w.breaks + 1
        if w.onBreak then w.onBreak(w.breaks) end
        return stop(step)
    end
    function w.Cut()
        FM.FRAME_BUDGET = { loader = 0, quiet = 0 }
        env.Frame()
    end
    -- Frames until the plan that runs has stopped n times
    function w.To(n)
        for _ = 1, 10000 do
            if w.breaks >= n then return H.eq(FM.TradeBusy(), true, "(it runs)") end
            env.Frame()
        end
        error("it never stopped " .. n .. " times")
    end
    function w.End()
        env.AllFrames()
        H.same({ FM.TradeBusy(), FM.trade.err }, { false, nil }, "it ran through")
    end
    return FM, env, w
end

-- The new plan of a Refresh with less gold to invest, made in one frame
local function Less(FM) FM.GetSettings().tableInvestPct = 5 end
local function Want()
    local FM, _, w = Planned()
    Less(FM)
    FM.PlanPicks("refresh")
    w.End()
    return M.Text(FM, FM.trade), w.plans
end

H.test("plan over frames: the new plan is the same, and no frame does more than its budget and one candidate", function()
    local want, plans = Want()
    local FM, env, w = Planned()
    H.eq(M.Text(FM, FM.trade) == want, false, "(another plan than the one shown)")
    Less(FM)
    w.Cut()
    FM.PlanPicks("refresh")
    w.End()
    H.same({ M.Text(FM, FM.trade) == want, w.plans }, { true, plans }, "a frame per candidate")
    -- 1 ms a candidate, 4 ms a frame
    FM, env, w = Planned()
    Less(FM)
    FM.FRAME_BUDGET = { loader = 4, quiet = 4 }
    local count, evals, inFrame, most, frames = FM.TimingCount, 0, {}, 0, 0
    FM.TimingCount = function(run, what, n)
        if what == "evals" then
            env.ms, evals = env.ms + 1, evals + 1
            inFrame[env.frames] = (inFrame[env.frames] or 0) + 1
        end
        return count(run, what, n)
    end
    env.Frame()
    FM.PlanPicks("refresh")
    w.End()
    for _, n in pairs(inFrame) do most, frames = math.max(most, n), frames + 1 end
    H.eq(M.Text(FM, FM.trade), want, "4 ms a frame: the same plan")
    H.eq(evals > 12 and most <= 5 and frames >= evals / 5, true,
        evals .. " candidates in " .. frames .. " frames, at most " .. most .. " in one")
end)

H.test("plan over frames: given up in the middle, the plan shown stays as it is and the next one is complete", function()
    local want = Want()
    local FM, env, w = Planned()
    local shown, picks = M.Text(FM, FM.trade), FM.trade.picks
    Less(FM)
    w.Cut()
    FM.PlanPicks("refresh")
    w.To(12)
    H.same({ FM.trade.picks == picks, M.Text(FM, FM.trade) == shown }, { true, true }, "the plan before, while it works")
    local made, after = w.plans, 0
    w.onBreak = function() if w.plans == made then after = after + 1 end end
    FM.sources = nil -- your skill changed: the pass that runs starts again at its first step (FRV-568)
    FM.ComputeTrade(false, nil, "skill")
    env.Frame()
    H.same({ FM.TradeBusy(), FM.trade.picks == picks, M.Text(FM, FM.trade) == shown }, { true, true, true }, "given up: untouched")
    w.End()
    H.eq(M.Text(FM, FM.trade), want, "the next plan, complete")
    H.same({ w.plans > made, after }, { true, 0 }, "made from its start, the one given up did no more work")
    H.eq(FM.PlanPending(), false, "nothing is asked for any more")
end)

H.test("plan over frames: a pick judged between its frames changes nothing of it", function()
    local want = Want()
    local FM, env, w = Planned()
    Less(FM)
    w.Cut()
    FM.PlanPicks("refresh")
    local judged = 0
    local rows = { crafts = FM.trade.crafts, learn = {}, vendor = {}, flips = {}, picks = {} }
    for n = 4, 24, 4 do
        w.To(n)
        -- as FM.ReplanPicks does it: one pick with your number, with its own view, gold and formula
        local ctx = { view = { Get = function() return { ladder = { { 100, 1000 } }, qty = 1000, own = 0 } end }, sources = FM.sources,
            now = env.clock, nowMinutes = math.floor((env.clock - FM.EPOCH) / 60), formula = "pph", slots = 1 }
        rows.picks = {}
        local pick = FM.RemakePick(rows, ctx, M.BELT, { key = M.BELT, n = 3, from = "craft", pos = 1, at = env.clock, since = env.clock, held = 0 })
        if pick and pick.amount == 3 then judged = judged + 1 end
    end
    H.eq(judged, 6, "(a pick made each time)")
    w.End()
    H.eq(M.Text(FM, FM.trade), want, judged .. " times: the same plan")
end)

H.test("plan over frames: units that came start it again, three times at most", function()
    -- the units of the belt and the tables they are read from, as the client's bags would have them
    local function Bags(FM)
        local bags = { tables = { {}, {}, {} }, belts = 0 }
        local owned = FM.Owned
        FM.StockTables = function() return unpack(bags.tables) end
        FM.Owned = function(key)
            if tostring(key) == M.BELT then return bags.belts, bags.belts, bags.belts, bags.belts end
            return owned(key)
        end
        function bags.Set(n) bags.tables, bags.belts = { {}, bags.tables[2], bags.tables[3] }, n end
        return bags
    end
    -- the plan with 7 belts in the bags from its start
    local FM, _, w = Planned()
    Bags(FM).Set(7)
    FM.PlanPicks("refresh")
    w.End()
    local want, once = M.Text(FM, FM.trade), w.plans

    FM, _, w = Planned()
    local bags = Bags(FM)
    w.Cut()
    FM.PlanPicks("refresh")
    w.To(10)
    bags.Set(0)
    w.To(20)
    H.eq(w.plans, 1, "new tables, the same units: it goes on")
    bags.Set(7)
    w.End()
    H.same({ w.plans, M.Text(FM, FM.trade) == want }, { 1 + once, true }, "7 belts came: the plan of 7 belts")

    -- units that come and go at every look
    FM, _, w = Planned()
    bags = Bags(FM)
    w.Cut()
    w.onBreak = function(n) bags.Set(n) end
    FM.PlanPicks("refresh")
    w.End()
    H.eq(w.plans >= 1 + FM.PLAN_RESTARTS and w.plans <= (1 + FM.PLAN_RESTARTS) * math.max(1, once), true,
        "moving all the time: it ends all the same (" .. w.plans .. " planning passes)")
end)

H.test("plan over frames: an error in a later frame ends the pass with it; the next plan is made", function()
    local want = Want()
    local FM, env, w = Planned()
    local told = {}
    env.geterrorhandler = function() return function(err) told[#told + 1] = tostring(err) end end
    Less(FM)
    w.Cut()
    w.onBreak = function(n) if n == 9 then error("a broken candidate") end end
    FM.PlanPicks("refresh")
    env.AllFrames()
    H.same({ FM.TradeBusy(), #told, (told[1] or ""):find("a broken candidate", 1, true) ~= nil }, { false, 1, true }, "told once, nothing runs")
    H.eq(tostring(FM.trade.err):find("a broken candidate", 1, true) ~= nil, true, "the table says so")
    w.onBreak = nil
    FM.PlanPicks("refresh")
    w.End()
    H.eq(M.Text(FM, FM.trade), want, "asked for again: the plan")
end)
