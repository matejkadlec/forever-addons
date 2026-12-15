-- ForeverMarket core/Timing.lua and /fm perf (FRV-564): what the marketplace's own work costs.
-- Rules:
--   * one record for every pass (trade/Calc.lua FM.ComputeTrade), every plan made again after an edit (FM.ReplanPicks),
--     every snapshot saved (FM.FinalizeSnapshot), every pass of the Items tab and every scoring run of Upgrades: when, the
--     version, what asked for it, how (the window shown, right behind another one, asked for while another ran, the rows
--     kept, an error), frames, work, wall time, the longest frame; a pass also its steps, the planning passes and the
--     candidates judged; a scoring run its rows, those inside the filters, the items asked for, loaded and left out
--     without data, the rows scored, and calls and time of C_Item.GetItemInfo and of Pawn
--   * the steps' frames and work add up to the pass's
--   * the last 50 are kept in ForeverMarketDB.timings, the oldest goes
--   * /fm perf prints the last pass that computed everything (a line per step over 1 ms, then the totals), the last new
--     plan and the last scoring run; /fm perf on and off (saved, off by default) a chat line after every pass and scoring
--     run
--   * the same rows and plan with and without it; without debugprofilestop nothing is timed and nothing fails

local H = require("harness")
local M = require("passmarket")

-- A made-up clock: every look at it finds `step` ms gone by (env.ms: the time now)
local function Clock(env, step)
    env.ms = 1000
    env.debugprofilestop = function()
        env.ms = env.ms + (step or 1)
        return env.ms
    end
end

local function Load(files, step)
    local FM, env = M.Load(files)
    Clock(env, step)
    return FM, env
end

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function Sums(record)
    local frames, work = 0, 0
    for _, s in ipairs(record.steps) do frames, work = frames + s[2], work + s[3] end
    return { frames, work }
end

H.test("perf: a pass leaves its record: what asked for it, its steps adding up to its totals, the plan's counts", function()
    local FM, env = Load()
    local frames = 0
    local after = env.C_Timer.After
    env.C_Timer.After = function(delay, fn) -- a second of wall time per frame
        after(delay, function()
            frames = frames + 1
            env.clock = env.clock + 1
            fn()
        end)
    end
    local at = env.clock
    FM.TableShown = function() return true end
    FM.PlanPicks(nil, "first")
    M.Settle(FM, env)
    H.eq(#FM.db.timings, 1, "one record")
    local record = FM.TimingLast("pass")
    H.same({ record.kind, record.at, record.version, record.why, record.flags }, { "pass", at, "0.0.0-test", "first", "w" },
        "when, the version, why, the window shown")
    H.same({ record.frames, record.wall }, { frames + 1, frames }, "its frames, the one that asked for it included, and wall time")
    H.same(Sums(record), { record.frames, record.work }, "the steps add up to the totals")
    local steps = {}
    for i, s in ipairs(record.steps) do steps[i] = s[1] end
    H.same(steps, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }, "every step of it, the table last")
    H.eq(record.longest >= 1 and record.longest <= record.work, true, "the longest frame")
    H.eq(record.count.plans >= 1 and record.count.evals >= #FM.trade.picks, true, "planning passes and candidates judged")
end)

H.test("perf: two looks at the clock per slice, a clock set back counts nothing", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua" })
    FM.InitializeSavedData()
    local now, reads = 100, 0
    env.debugprofilestop = function()
        reads = reads + 1
        return now
    end
    local run = FM.TimingStart("items")
    H.eq(FM.TimingIn(run), true, "a slice opens")
    H.eq(FM.TimingIn(run), false, "once")
    now = 130
    FM.TimingOut(run)
    H.eq(reads, 2, "two looks")
    FM.TimingOut(run)
    H.eq(reads, 2, "none open: none")
    FM.TimingFrame(run, function() now = 5 end)() -- another AddOn started the client's one clock again
    FM.TimingFrame(run, function() now = now + 12.34 end)()
    FM.TimingDone(run)
    FM.TimingDone(run)
    H.eq(#FM.db.timings, 1, "one record")
    local record = FM.TimingLast("items")
    H.same({ record.frames, record.work, record.longest }, { 3, 42, 30 }, "30 ms, 0 and 12.34")
    -- a slice belongs to the step it ends in, its work to the steps it was in
    run = FM.TimingStart("pass", "open")
    FM.TimingIn(run)
    FM.TimingStep(run, 1)
    now = now + 5
    FM.TimingStep(run, 2)
    now = now + 2
    FM.TimingOut(run)
    FM.TimingDone(run, "e")
    record = FM.TimingLast("pass")
    H.same(record.steps, { { 1, 0, 5, 5 }, { 2, 1, 2, 2 } }, "5 ms of step 1, 2 ms and the frame of step 2")
    H.eq(record.flags, "e", "ended with an error")
end)

H.test("perf: a plan made again after an edit has a record of its own", function()
    local FM, env = Load()
    FM.PlanPicks()
    M.Settle(FM, env)
    H.eq(FM.ReplanPicks(), true, "an edit")
    M.Settle(FM, env)
    local record = FM.TimingLast("plan")
    H.same({ record.kind, record.why, record.flags }, { "plan", "edit", "" }, "a plan, the window closed")
    H.eq(record.frames >= 1 and record.work >= 1 and record.count.evals >= 1, true, "its frames, work and candidates")
    H.same(Sums(record), { record.frames, record.work }, "its steps add up")
end)

H.test("perf: every trigger's reason is recorded", function()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    files[#files + 1] = "trade/Legacy.lua"
    files[#files + 1] = H.MARKET_TABLE
    local FM, env = Load(files)
    local function Why(want, ask)
        ask()
        M.Settle(FM, env)
        H.eq(FM.TimingLast("pass").why, want, want)
        H.eq(type(FM.TIMING_WHY[want]), "string", want .. ": in words")
    end
    Why("open", function() FM.EnsureTrade() end)
    FM.GetSettings().tablePicksLock = true -- (with Auto-refresh on the pass before has the plan)
    FM.trade.picks = nil
    Why("first", function() FM.TableEnsurePlan("picks") end)
    FM.GetSettings().tablePicksLock = false
    Why("input", function() FM.TableFiltersChanged("picks") end)
    Why("refresh", function() FM.TableRefresh() end)
    Why("scan", function() FM.OnDeepScanSaved() end)
    Why("feed", function() FM.OnDeepScanSaved("feed") end)
    Why("auto", function() FM.PlanPicks(true, "auto") end)
    -- your recipes: one learned
    Why("recipes", function() env.FireEvent("NEW_RECIPE_LEARNED", 1) end)
    -- your skill
    Why("skill", function()
        env.ForeverArtisanLeatherworkingDB.chars["Tester--0000000A"].skill = 151
        env.FireEvent("SKILL_LINES_CHANGED")
    end)
    -- your reputation: a first reading, then another standing
    local standing = 4
    env.C_Reputation = { GetNumFactions = function() return 1 end, GetFactionDataByIndex = function()
        return { name = "Timbermaw Hold", reaction = standing, factionID = 576, isHeader = false }
    end }
    env.FireEvent("UPDATE_FACTION")
    M.Settle(FM, env)
    env.clock = env.clock + 60
    standing = 5
    Why("reputation", function() env.FireEvent("UPDATE_FACTION") end)
    -- every call in the AddOn names one
    local handle = io.popen("grep -rhoE 'FM\\.(PlanPicks|ComputeTrade)\\([^)]*\\)' addons/ForeverMarket --include=*.lua")
    local seen = {}
    for call in handle:lines() do
        local why = call:match('"(%w+)"')
        if why then
            H.eq(type(FM.TIMING_WHY[why]), "string", call)
            seen[why] = true
        else
            H.eq(call ~= "FM.ComputeTrade(false)" and call ~= "FM.ComputeTrade(true)", true, "no reason: " .. call)
        end
    end
    handle:close()
    for _, why in ipairs({ "reputation", "skill", "recipes", "legacy", "questie", "spec", "open", "refresh", "dropdown", "auto" }) do
        H.eq(seen[why], true, why .. ": asked for somewhere")
    end
end)

H.test("perf: a snapshot saved and the Items tab's pass", function()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    files[#files + 1] = "trade/Database.lua"
    local FM, env = Load(files)
    env.clock = env.clock + 3600
    local done = false
    FM.OnDeepScanSaved = nil -- what follows a saved snapshot is the pass's own record
    FM.FinalizeSnapshot(M.Snapshot(FM), function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "saved")
    local record = FM.TimingLast("save")
    H.same({ record.why, record.flags, record.count }, { "scan", "", {} }, "a deep scan's")
    H.eq(record.frames >= 1 and record.work >= 1, true, "its frames and work")
    H.eq(FM.DatabaseStartPass(), true, "the Items tab's pass starts")
    env.FlushTimers()
    record = FM.TimingLast("items")
    H.eq(record.frames >= 1 and record.work >= 1 and record.longest <= record.work, true, "the Items pass")
end)

H.test("perf: the last 50 records are kept, also over a reload; an unreadable line is left out", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua" })
    FM.InitializeSavedData()
    Clock(env)
    for i = 1, 53 do
        env.clock = 1000000 + i
        local run = FM.TimingStart("pass", "input", "k")
        FM.TimingIn(run)
        FM.TimingDone(run)
    end
    local records = FM.TimingRecords()
    H.same({ #records, records[1].at, records[50].at }, { 50, 1000004, 1000053 }, "the oldest three are gone")
    local saved = env.ForeverMarketDB
    H.eq(#saved.timings, 50, "in the saved data")
    table.insert(saved.timings, "nonsense")
    table.insert(saved.timings, 5)
    H.eq(FM.TimingLast("pass").at, 1000053, "what is no record is left out")
end)

H.test("perf: /fm perf prints the last pass, the last plan and the last scoring run; on and off are saved", function()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    table.insert(files, 2, "core/SlashCommands.lua")
    local FM, env = Load(files, 2)
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERMARKET
    local function Said(text)
        local from = #env.printed
        slash(text)
        local lines = {}
        for i = from + 1, #env.printed do lines[#lines + 1] = Plain(env.printed[i]) end
        return lines
    end
    local lines = Said("perf")
    H.same({ #lines, lines[2], lines[3] }, { 3, "  No pass timed yet: open the marketplace.",
        "  No scoring run of Upgrades timed yet: open the Upgrades tab (it needs Pawn)." }, "nothing yet")
    FM.PlanPicks(nil, "first")
    M.Settle(FM, env)
    FM.PlanPicks()
    M.Settle(FM, env)
    lines = Said("perf")
    local whole, plan = FM.TimingRecords()[1], FM.TimingRecords()[2]
    H.eq(lines[2], "  Last pass, " .. os.date("%H:%M", whole.at) .. " (version 0.0.0-test): everything computed for Picks shown (the window was closed)",
        "the pass that computed everything")
    H.eq(lines[3], string.format("    %s: %d ms in the frames of the steps around it, longest %d ms", FM.TIMING_STEPS[1], whole.steps[1][3],
        whole.steps[1][4]), "its first step, which shares its frame (FRV-567)")
    H.eq(lines[18], string.format("    In all: %d frames, %d ms of work in 0.0 s, longest frame %d ms; the plan: %d planning %s, %d candidates judged",
        whole.frames, whole.work, whole.longest, whole.count.plans, whole.count.plans == 1 and "pass" or "passes", whole.count.evals),
        "its totals after the 15 steps")
    H.eq(lines[19], string.format("  Last new plan, %s (version 0.0.0-test): on the rows shown, for a Picks input: %d frames, %d ms of work in 0.0 s, longest frame %d ms; %d candidates judged",
        os.date("%H:%M", plan.at), plan.frames, plan.work, plan.longest, plan.count.evals), "the new plan")
    -- the chat line
    H.eq(FM.GetSettings().timingChat, false, "off by default")
    H.same(Said("perf on"), { "[FM] Chat line after each computing: on" }, "on")
    H.eq(env.ForeverMarketDB.settings.timingChat, true, "saved")
    local from = #env.printed
    FM.PlanPicks()
    M.Settle(FM, env)
    plan = FM.TimingLast("pass")
    H.eq(Plain(env.printed[from + 1]), string.format("[FM] A new plan on the rows shown for a Picks input: %d frames, %d ms of work in 0.0 s, longest frame %d ms",
        plan.frames, plan.work, plan.longest), "a line after it")
    FM.ReplanPicks()
    M.Settle(FM, env)
    H.eq(#env.printed, from + 1, "none after a plan made again after an edit")
    H.same(Said("perf off"), { "[FM] Chat line after each computing: off" }, "off")
    from = #env.printed
    FM.PlanPicks()
    M.Settle(FM, env)
    H.eq(#env.printed, from, "no line")
    H.eq(Said("perf now")[1]:find("Invalid argument 'now' for 'perf'", 1, true) ~= nil, true, "another word")
end)

H.test("perf: the same rows and plan with and without it, and without the client's clock nothing is timed", function()
    local texts = {}
    for i = 1, 2 do
        local FM, env = M.Load()
        if i == 1 then Clock(env) end
        FM.PlanPicks()
        M.Settle(FM, env)
        env.clock = env.clock + 10
        FM.PlanPicks()
        M.Settle(FM, env)
        FM.ReplanPicks()
        M.Settle(FM, env)
        texts[i] = M.Text(FM, FM.trade)
        H.eq(#FM.TimingRecords(), i == 1 and 3 or 0, i == 1 and "three records" or "none")
        if i == 2 then
            H.eq(FM.TimingStart("pass"), nil, "no run")
            H.same(FM.TimingLines(), { "The client's profiling clock is missing: nothing is timed." }, "/fm perf says so")
        end
    end
    H.eq(texts[1] == texts[2], true, "the same numbers")
end)
