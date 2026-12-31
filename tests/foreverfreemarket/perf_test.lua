-- ForeverFreeMarket core/Timing.lua and /ffm perf (FRV-564): what the marketplace's own work costs.
-- Rules:
--   * one record for every pass (trade/calc/Triggers.lua FM.RequestPass), every plan made again after an edit (FM.ReplanPicks),
--     every snapshot saved (FM.FinalizeSnapshot), every pass of the Items tab and every scoring run of Upgrades: when, the
--     version, what asked for it, how (the window shown, right behind another one, asked for while another ran, the rows
--     kept, Auto-refresh on, a new plan made, an error), frames, work, wall time, the longest frame; a pass also its steps, the planning passes and the
--     candidates judged; a scoring run its rows, those inside the filters, the items asked for, loaded and left out
--     without data, the rows scored, and calls and time of C_Item.GetItemInfo and of Pawn
--   * the steps' frames and work add up to the pass's
--   * the last ones of each kind are kept in ForeverMarketDB.timings, its oldest goes: 200 light passes and 50 of every other
--     kind (a new plan on the rows shown, everything computed, a snapshot saved, the Items tab, a scoring run), so no kind
--     pushes another one out; records of an earlier version are read as they are, what is no record goes (FRV-772)
--   * /ffm perf prints what started the last passes (triggers_test.lua), the last pass that computed everything (a line per step over 1 ms, then the totals), the last new
--     plan and the last scoring run, then the passes counted by kind and trigger and why light ones became a new plan
--     (FRV-772; a session of them: lightsession_test.lua); /ffm perf on and off (saved, off by default) a chat line after every pass and scoring
--     run
--   * the same rows and plan with and without it; without debugprofilestop nothing is timed and nothing fails

--   * since 1.267 (FRV-866) a record also has the frame rate at its start, the seconds the run was held, the drawing beside a
--     pass's work, and in words why a pass computed more than it was asked for (planrows_test.lua, lightplan_test.lua), the tab
--     shown at its end and what had dropped the scores of a scoring run (upgrades_test.lua); an older line has none of them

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
            if not FM.TimingLast("pass") then frames = frames + 1 end -- (what follows the pass has timers of its own)
            env.clock = env.clock + 1
            fn()
        end)
    end
    local at = env.clock
    FM.TableShown = function() return true end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(#FM.db.timings, 1, "one record")
    local record = FM.TimingLast("pass")
    H.same({ record.kind, record.at, record.version, record.why, record.flags }, { "pass", at, "0.0.0-test", "refresh", "wap" },
        "when, the version, why, the window shown, Auto-refresh on, a new plan")
    H.same({ record.frames, record.wall }, { frames + 1, frames }, "its frames, the one that asked for it included, and wall time")
    H.same(Sums(record), { record.frames, record.work }, "the steps add up to the totals")
    local steps = {}
    for i, s in ipairs(record.steps) do steps[i] = s[1] end
    H.same(steps, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }, "every step of it, the table last")
    H.eq(record.longest >= 1 and record.longest <= record.work, true, "the longest frame")
    H.eq(record.count.plans >= 1 and record.count.evals >= #FM.trade.picks, true, "planning passes and candidates judged")
end)

H.test("perf: two looks at the clock per slice, a clock set back counts nothing", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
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
    Why("refresh", function() FM.TableRefresh() end)
    Why("scan", function() FM.OnDeepScanSaved() end)
    Why("feed", function() FM.OnDeepScanSaved("feed") end)
    -- changed data (FRV-673), as each file names it
    FM.TableShown = function() return true end
    for _, why in ipairs({ "buy", "craft", "post", "cancel", "sale", "mail", "stock", "legacy", "forget" }) do
        Why(why, function() FM.DataMoved(why) FM.EnsureTrade() end)
    end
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
    H.eq(FM.DatabaseStartPass("scan"), true, "the Items tab's pass starts")
    env.FlushTimers()
    record = FM.TimingLast("items")
    H.eq(record.frames >= 1 and record.work >= 1 and record.longest <= record.work, true, "the Items pass")
end)

-- The AddOn's core alone, for records made up; Run(kind, flags, ended) leaves one, each a second after the last
local function Records()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
    FM.InitializeSavedData()
    Clock(env)
    env.clock = 1000000
    return FM, env, function(kind, flags, ended)
        env.clock = env.clock + 1
        local run = FM.TimingStart(kind, "stock", flags)
        FM.TimingIn(run)
        FM.TimingDone(run, ended)
    end
end

H.test("perf: the last 50 records of a kind are kept, also over a reload; an unreadable line is left out and goes", function()
    local FM, env, Run = Records()
    for _ = 1, 53 do Run("pass", "k") end
    local records = FM.TimingRecords()
    H.same({ #records, records[1].at, records[50].at }, { 50, 1000004, 1000053 }, "the oldest three are gone")
    local saved = env.ForeverMarketDB
    H.eq(#saved.timings, 50, "in the saved data")
    table.insert(saved.timings, "nonsense")
    table.insert(saved.timings, 5)
    H.eq(FM.TimingLast("pass").at, 1000053, "what is no record is left out")
    Run("save", "")
    H.same({ #saved.timings, #FM.TimingRecords() }, { 51, 51 }, "and gone with the next record")
end)

H.test("perf: each kind keeps its own last records, light passes push no other out (FRV-772)", function()
    local FM, env, Run = Records()
    -- 60 of each other kind, the light ones between them: flags as trade/calc/ gives them
    for _ = 1, 60 do
        Run("pass", "wa", "p")
        Run("pass", "wa", "kp")
        Run("save", "")
        Run("items", "")
        Run("upgrades", "")
        for _, ended in ipairs({ "l", "l", "lx", "lxr", "lxo" }) do Run("pass", "wa", ended) end
    end
    local function Kept()
        local n, first = {}, {}
        for _, r in ipairs(FM.TimingRecords()) do
            local kind = r.kind ~= "pass" and r.kind or r.flags:find("l") and "light" or r.flags:find("k") and "plan" or "whole"
            n[kind], first[kind] = (n[kind] or 0) + 1, first[kind] or r.at
        end
        return n, first
    end
    local n, first = Kept()
    H.same(n, { whole = 50, plan = 50, save = 50, items = 50, upgrades = 50, light = 200 }, "the last ones of each")
    H.same({ first.whole, first.light }, { 1000101, 1000206 }, "the oldest of each went")
    for _ = 1, 500 do Run("pass", "wa", "l") end
    n, first = Kept()
    H.same(n, { whole = 50, plan = 50, save = 50, items = 50, upgrades = 50, light = 200 }, "500 light ones more: the same number")
    H.same({ first.whole, first.light }, { 1000101, 1000901 }, "they pushed out light ones only")
    local at = 0
    for _, r in ipairs(FM.TimingRecords()) do
        H.eq(r.at > at, true, "in the order they ran")
        at = r.at
    end
    H.eq(#env.ForeverMarketDB.timings, 450, "never more than this in the saved data")
end)

H.test("perf: a record has the frame rate, the seconds held, the drawing beside its work and its words (FRV-866)", function()
    local FM, env = Records()
    local ms = 0
    env.debugprofilestop = function() return ms end
    env.GetFramerate = function() return 59.7 end
    FM.TableTabShown = function() return "database" end
    H.eq(FM.TimingOwnIn(), nil, "no pass runs: no look at the clock")
    local run = FM.TimingStart("pass", "inputs", "wa")
    FM.TimingFrame(run, function()
        ms = ms + 20
        H.eq(FM.TimingOwnIn(), nil, "drawn inside a slice: its work already")
    end)()
    FM.TimingHold(run)
    env.clock = env.clock + 2
    FM.TimingHold(run) -- still held
    env.clock = env.clock + 1.5
    local own = FM.TimingOwnIn()
    H.eq(FM.TimingOwnIn(), nil, "one inside another counts once")
    ms = ms + 7
    FM.TimingOwnOut(own)
    FM.TimingFrame(run, function() ms = ms + 10 end)()
    env.clock = env.clock + 1
    FM.TimingNote(run, "again", "buy")
    FM.TimingNote(run, "moved", "items")
    FM.TimingNote(run, "moved", "items")
    FM.TimingNote(run, "moved", "tableTimePct")
    FM.TimingNote(run, "light", "market")
    FM.TimingDone(run, "p")
    local line = env.ForeverMarketDB.timings[1]
    H.eq(line, "pass,1000000,0.0.0-test,inputs,wap,2,30,4.50,20,fps=60 held=3.5 own=7,,buy,,moved=items+tableTimePct light=market tab=database",
        "the line saved")
    local record = FM.TimingLast("pass")
    H.same({ record.wall, record.count, record.moved, record.light, record.tab, record.dropped, record.again, record.took },
        { 4.5, { fps = 60, held = 3.5, own = 7 }, "items+tableTimePct", "market", "database", "", "buy", "" }, "read back")
    H.eq(FM.TimingSummary(record), "Everything computed for a changed filter (the plan shown couldn't be kept (the market's data had changed), "
        .. "started again for a purchase, the rows had changed (item data and the setting tableTimePct)): "
        .. "2 frames, 30 ms of work in 4.5 s (1.0 s without the 3.5 s it was held), longest frame 20 ms, 7 ms of drawing beside it, "
        .. "60 frames a second as it started", "in words")
    H.eq(table.concat(FM.TimingLines(), "\n"):find("tab at its end: database", 1, true) ~= nil, true, "/ffm perf names the tab")
    record.again = ""
    H.eq(FM.TimingSummary(record):find(", everything computed: the rows had changed (item data", 1, true) ~= nil, true, "one that ran once")
    -- held to its end; the window closed; a frame rate the client hides
    FM.TableTabShown = function() return nil end
    FM.IsSecret = function(value) return value == 59.7 end
    run = FM.TimingStart("items", "")
    FM.TimingHold(run)
    env.clock = env.clock + 4
    FM.TimingDone(run)
    record = FM.TimingLast("items")
    H.same({ record.count, record.tab }, { { held = 4 }, "" }, "all of it held, no tab, no frame rate")
    -- a line of before
    env.ForeverMarketDB.timings = { "pass,1,1.266.0,buy,wap,2,30,4.50,20,plans=1,1:2:30:20,mail," }
    record = FM.TimingLast("pass")
    H.same({ record.moved, record.light, record.tab, record.dropped, record.again, record.count },
        { "", "", "", "", "mail", { plans = 1 } }, "an old line has none of them")
    H.eq(FM.TimingSummary(record), "Everything computed for a purchase (started again for your mail): 2 frames, 30 ms of work in 4.5 s, longest frame 20 ms",
        "and prints as before")
end)

-- A saved line: a pass (or another kind) with what /ffm perf counts of it
local function Saved(at, why, flags, work, wall, longest, kind)
    return string.format("%s,%d,1.211.1,%s,%s,3,%s,%s,%s,evals=3,14:3:%s:%s", kind or "pass", at, why, flags, work, wall, longest, work, longest)
end

-- The lines /ffm perf ends with, from the passes counted on
local function Counted(FM)
    local lines
    for _, line in ipairs(FM.TimingLines()) do
        if line:find("The passes counted", 1, true) then lines = {} end
        if lines then lines[#lines + 1] = line end
    end
    return lines
end

H.test("perf: /ffm perf counts the passes by kind and trigger, and says why light ones became a new plan (FRV-772)", function()
    local FM, env = Records()
    H.eq(Counted(FM), nil, "no pass: nothing counted")
    env.ForeverMarketDB.timings = {
        Saved(1, "stock", "wal", 10, "0.10", 8),
        Saved(2, "stock", "wal", 40, "0.40", 9),
        Saved(3, "stock", "alxr", 20, "0.20", 8),
        Saved(4, "stock", "kbap", 500, "2.00", 12),
        Saved(5, "buy", "walxc", 30, "0.30", 8),
        Saved(6, "buy", "walxr", 32, "0.50", 8),
        Saved(7, "mail", "walxo", 5, "0.05", 5),
        Saved(8, "craft", "walxg", 5, "0.05", 5),
        Saved(9, "craft", "walxn", 5, "0.05", 5),
        Saved(10, "craft", "walx", 5, "0.05", 5),
        Saved(11, "scan", "wap", 4000, "9.00", 30),
        Saved(12, "refresh", "wap", 5000, "8.00", 20),
        Saved(13, "scan", "wap", 4400, "10.00", 25),
        Saved(14, "skill+spec+scan", "wakp", 600, "2.50", 11), -- two causes of one trigger, one of another
        Saved(15, "", "", 1, "0.01", 1, "items"), -- no pass
    }
    H.same(Counted(FM), {
        "The passes counted (the last 200 light ones, 50 of each other kind), the median and the most:",
        "  Light pass, Bags and bank: 3 times, 20 ms of work (most 40), done in 0.20 s (most 0.40), longest frame 9 ms",
        "  Light pass, Crafts: 3 times, 5 ms of work (most 5), done in 0.05 s (most 0.05), longest frame 5 ms",
        "  Light pass, Purchases: 2 times, 31 ms of work (most 32), done in 0.40 s (most 0.50), longest frame 8 ms",
        "  Light pass, Mailbox opened or mail collected: 1 time, 5 ms of work (most 5), done in 0.05 s (most 0.05), longest frame 5 ms",
        "  New plan on the rows shown, Bags and bank: 1 time, 500 ms of work (most 500), done in 2.00 s (most 2.00), longest frame 12 ms",
        "  New plan on the rows shown, Deep scan + Recipes, skills and characters: 1 time, 600 ms of work (most 600), done in 2.50 s (most 2.50), longest frame 11 ms",
        "  Everything computed, Deep scan: 2 times, 4200 ms of work (most 4400), done in 9.50 s (most 10.00), longest frame 30 ms",
        "  Everything computed, Refresh: 1 time, 5000 ms of work (most 5000), done in 8.00 s (most 8.00), longest frame 20 ms",
        "  Of 9 light passes 6 became a new plan (a pick can't keep its number: 1; the gold doesn't fit: 1; there is room for another pick: 2; "
            .. "something new to sell or make: 1; the plan shown couldn't be read again: 1); 1 gave way to another pass",
    }, "a line for each kind and trigger, the most frequent first, then the light ones that became a new plan")
    env.ForeverMarketDB.timings = { Saved(1, "stock", "wal", 10, "0.10", 8) }
    H.eq(Counted(FM)[3], "  Of 1 light pass none became a new plan", "one that held the plan")
    env.ForeverMarketDB.timings = { Saved(1, "scan", "wap", 10, "0.10", 8) }
    H.eq(#Counted(FM), 2, "no light one: no such line")
end)

H.test("perf: the passes listed name a light one's end, and the whole ones before the last eight (FRV-772)", function()
    local FM, env = Records()
    local log = {}
    for at = 1, 7 do log[at] = Saved(at, "scan", "wap", 4000, "9.00", 30) end
    for at = 8, 16 do log[at] = Saved(at, "stock", "wal", 10, "0.10", 8) end
    log[15], log[16] = Saved(15, "mail", "walxo", 5, "0.05", 5), Saved(16, "buy", "walxc", 5, "0.05", 5)
    env.ForeverMarketDB.timings = log
    local function At(at) return "  " .. FM.FormatDate(at, true) .. " " .. os.date("%H:%M:%S", at) .. "  " end
    local held = ": the plan shown read again, Auto-refresh on"
    local lines, want = FM.TimingLines(), { "What started the last passes (newest first):",
        At(16) .. "a purchase: the plan shown read again, then a new one was needed: a pick can't keep its number, Auto-refresh on",
        At(15) .. "your mail: the plan shown read again, given up for another pass, Auto-refresh on" }
    for at = 14, 9, -1 do want[#want + 1] = At(at) .. FM.TIMING_WHY.stock .. held end
    want[#want + 1] = "And the last ones before them that computed everything:"
    for at = 7, 3, -1 do want[#want + 1] = At(at) .. FM.TIMING_WHY.scan .. ": a new Picks plan, Auto-refresh on" end
    H.same({ (table.unpack or unpack)(lines, 1, #want) }, want, "eight, then five of the whole ones")
    H.eq(lines[#want + 1]:find("^Last pass, ") ~= nil, true, "then the last one's steps")
end)

H.test("perf: records of an earlier version are read or dropped, never an error (FRV-772)", function()
    local FM, env, Run = Records()
    env.ForeverMarketDB.timings = {
        "pass,1,1.150.0,scan,w,220,4458,5.20,80,plans=1 evals=300,1:3:12 14:200:4400:80", -- before the requests of FRV-568
        "plan,2,1.150.0,edit,,20,300,0.40,20,evals=90,12:20:300:20", -- an edit's own kind, until 1.174
        "pass,3,1.209.0,inputs,wakp,20,300,0.40,20,evals=90,12:20:300:20,,",
        "pass,4,1.180.0,stock", -- cut off
        "", 7, false, {},
        "pass,x,?,,,x,y,z,?,?,?", -- fields that are no numbers
    }
    H.eq(#FM.TimingRecords(), 4, "the four that are records")
    H.same(Counted(FM), {
        "The passes counted (the last 200 light ones, 50 of each other kind), the median and the most:",
        "  New plan on the rows shown, Filters changed: 1 time, 300 ms of work (most 300), done in 0.40 s (most 0.40), longest frame 20 ms",
        "  New plan on the rows shown, " .. FM.TIMING_WHY.edit .. ": 1 time, 300 ms of work (most 300), done in 0.40 s (most 0.40), longest frame 20 ms",
        "  Everything computed, Deep scan: 1 time, 4458 ms of work (most 4458), done in 5.20 s (most 5.20), longest frame 80 ms",
        "  Everything computed, no cause kept: 1 time, 0 ms of work (most 0), done in 0.00 s (most 0.00), longest frame 0 ms",
    }, "counted with the others")
    Run("pass", "wa", "l")
    H.eq(#env.ForeverMarketDB.timings, 5, "what is no record is gone, the others stay")
    env.ForeverMarketDB.timings = "nonsense"
    H.same({ #FM.TimingRecords(), Counted(FM) }, { 0 }, "no list at all")
    Run("pass", "wa", "l")
    H.eq(#env.ForeverMarketDB.timings, 1, "a new one")
end)

H.test("perf: /ffm perf prints the last pass, the last plan and the last scoring run; on and off are saved", function()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    table.insert(files, 2, "core/SlashCommands.lua")
    local FM, env = Load(files, 2)
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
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
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    lines = Said("perf")
    local whole, plan = FM.TimingRecords()[1], FM.TimingRecords()[2]
    -- what started the last passes, newest first (FRV-721)
    H.eq(lines[2], "  What started the last passes (newest first):", "their list")
    local at = FM.FormatDate(plan.at, true) .. " " .. os.date("%H:%M:%S", plan.at)
    H.same({ lines[3], lines[4] }, { "    " .. at .. "  a changed filter: a new Picks plan, Auto-refresh on, the window was closed",
        "    " .. at .. "  Refresh: a new Picks plan, Auto-refresh on, the window was closed" }, "each with its cause")
    H.eq(lines[5], "  Last pass, " .. os.date("%H:%M", whole.at) .. " (version 0.0.0-test): everything computed for Refresh (the window was closed)",
        "the pass that computed everything")
    H.eq(lines[6], string.format("    %s: %d ms in the frames of the steps around it, longest %d ms", FM.TIMING_STEPS[1], whole.steps[1][3],
        whole.steps[1][4]), "its first step, which shares its frame (FRV-567)")
    H.eq(lines[21], string.format("    In all: %d frames, %d ms of work in 0.0 s, longest frame %d ms; the plan: %d planning %s, %d candidates judged",
        whole.frames, whole.work, whole.longest, whole.count.plans, whole.count.plans == 1 and "pass" or "passes", whole.count.evals),
        "its totals after the 15 steps")
    H.eq(lines[22], string.format("  Last new plan, %s (version 0.0.0-test): on the rows shown, for a changed filter: %d frames, %d ms of work in 0.0 s, longest frame %d ms; %d candidates judged",
        os.date("%H:%M", plan.at), plan.frames, plan.work, plan.longest, plan.count.evals), "the new plan")
    -- the chat line
    H.eq(FM.GetSettings().timingChat, false, "off by default")
    H.same(Said("perf on"), { "[FFM] Chat line after each computing: on" }, "on")
    H.eq(env.ForeverMarketDB.settings.timingChat, true, "saved")
    local from = #env.printed
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    plan = FM.TimingLast("pass")
    H.eq(Plain(env.printed[from + 1]), string.format("[FFM] A new plan on the rows shown for a changed filter: %d frames, %d ms of work in 0.0 s, longest frame %d ms",
        plan.frames, plan.work, plan.longest), "a line after it")
    FM.ReplanPicks(FM.trade.picks[1].key)
    M.Settle(FM, env)
    H.eq(#env.printed, from + 1, "none after an edit, which is no pass (FRV-673)")
    H.same(Said("perf off"), { "[FFM] Chat line after each computing: off" }, "off")
    from = #env.printed
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    H.eq(#env.printed, from, "no line")
    H.eq(Said("perf now")[1]:find("Invalid argument 'now' for 'perf'", 1, true) ~= nil, true, "another word")
end)

H.test("perf: the same rows and plan with and without it, and without the client's clock nothing is timed", function()
    local texts = {}
    for i = 1, 2 do
        local FM, env = M.Load()
        if i == 1 then Clock(env) end
        FM.RequestPass("inputs")
        M.Settle(FM, env)
        env.clock = env.clock + 10
        FM.RequestPass("inputs")
        M.Settle(FM, env)
        texts[i] = M.Text(FM, FM.trade)
        H.eq(#FM.TimingRecords(), i == 1 and 2 or 0, i == 1 and "two records" or "none")
        if i == 2 then
            H.eq(FM.TimingStart("pass"), nil, "no run")
            H.same(FM.TimingLines(), { "The client's profiling clock is missing: nothing is timed." }, "/ffm perf says so")
        end
    end
    H.eq(texts[1] == texts[2], true, "the same numbers")
end)
