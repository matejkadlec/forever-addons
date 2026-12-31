-- ForeverFreeMarket trade/calc/: what a request does that comes while a pass runs (FRV-568).
-- Rules:
--   * a new plan asked for before the plan step (the rows' state unchanged, FM.RowsSignature): the pass makes it with the
--     new input, also one that kept the plan; nothing follows. Asked for in the plan step: the plan alone runs after it
--   * what the rows are made of changed (the sources dropped, a new snapshot): the pass starts again at the first step in
--     the next frame; its rows, plan and history are those of a pass started after the change. The numbers before stay
--     shown meanwhile, the scan has one line in the history, every onDone runs once, the plan asked for is made, the
--     completed picks that left for it are still told to the sniper
--   * a newer snapshot during the first three steps: the line of the one before is stored first
--   * the data deleted meanwhile (/ffm wipe confirm): the pass ends without numbers, the next scan's computes again
--   * three starts again at most, then one whole pass follows; several requests are one
--   * item data that arrives while it runs does not make it start again
--   * the session's first pass waits for the Questie read and is the only one; an error in the read does not stop it
--   * its record (/ffm perf) has what it started again for and what it took along

local H = require("harness")
local M = require("passmarket")
local Frames = require("frames")

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The fixture market; every step of a pass in a frame of its own (no frame has time left after one)
local function Load(files)
    local FM, env = M.Load(files)
    Frames(env, 0.05)
    FM.FRAME_BUDGET.quiet, FM.FRAME_BUDGET.loader = 0, 0
    return FM, env
end

-- The step the pass that runs is in (1 to 14, FM.TIMING_STEPS; under its first one while it waits), nil when none runs
local function StepNow(FM)
    if not FM.TradeBusy() then return nil end
    for i = 1, 10 do
        local name, pass = debug.getupvalue(FM.TradeProgress, i)
        if name == "pass" then return pass.first + pass.step - 1 end
    end
end

-- Frames until the pass is in this step or behind it
local function Until(FM, env, step)
    while (StepNow(FM) or 99) < step do env.Frame() end
    H.eq(FM.TradeBusy(), true, "(it runs still)")
    return StepNow(FM)
end

local function End(FM, env)
    env.AllFrames()
    H.eq(FM.TradeBusy(), false, "nothing runs any more")
    H.eq(FM.trade.err, nil, "no error")
end

local function History(FM)
    local h = {}
    for i, line in ipairs(FM.R().track.h) do h[i] = line end
    table.sort(h)
    return h
end

-- The records of the passes since the first n
local function Passes(FM, n)
    local list = {}
    for i, record in ipairs(FM.TimingRecords()) do
        if i > (n or 0) then list[#list + 1] = record end
    end
    return list
end

-- The files with the Questie read
local QUESTIE_FILES = {}
for i, file in ipairs(M.FILES) do QUESTIE_FILES[i] = file end
table.insert(QUESTIE_FILES, 10, "trade/QuestieVendors.lua")

-- QuestieDB with n items, none of them a recipe; fails: its data breaks the read
local function Questie(env, n, fails)
    local ids = {}
    for i = 1, n do ids[i] = i end
    env.LibQuestieDB = { RequireContract = function() return true end, Npc = {},
        Item = { GetAllIds = function() return ids end, class = function() return 9 end, subClass = function() return 1 end,
            name = function() return "Pattern: Something" end, vendors = function() return {} end } }
    if fails then env.LibQuestieDB.Item.class = nil end
end

-- Inputs of the plan; a set pick has a row of its own (step 12)
local INPUTS = {
    gold = function(FM) FM.GetSettings().tableInvestPct = 5 end,
    ["an amount of a flip the market left out"] = function(FM, env)
        FM.SaveSetPick(M.FEW, { n = 3, from = "flip", pos = 1, at = env.clock })
    end,
}

H.test("pass and a new plan: asked for in any step before the plan, one pass with the rows and the plan of a single one", function()
    for name, input in pairs(INPUTS) do
        local FM, env = Load()
        input(FM, env)
        FM.RequestPass("refresh")
        End(FM, env)
        local want = M.Text(FM, FM.trade)
        H.eq(#FM.trade.setRows, name == "gold" and 0 or 1, "(its row among your set picks')")
        local seen = {}
        for step = 1, 13 do
            FM, env = Load()
            local done = 0
            FM.RequestPass("refresh")
            seen[#seen + 1] = Until(FM, env, step)
            input(FM, env)
            FM.ViewChanged()
            FM.RequestPass("inputs")
            FM.RequestPass("inputs", function() done = done + 1 end)
            End(FM, env)
            local passes = Passes(FM)
            H.eq(#passes, 1, name .. " in step " .. step .. ": one pass")
            H.same({ passes[1].why, passes[1].again, passes[1].took }, { "refresh", "", "inputs" }, "its record")
            H.eq(M.Text(FM, FM.trade) == want, true, name .. " in step " .. step .. ": the rows and the plan of a single pass")
            H.eq(done, 1, "onDone once")
        end
        H.same(seen, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 }, "asked for in each step")
    end
end)

H.test("pass and a new plan: a pass that keeps the plan makes one when asked while it runs", function()
    local FM, env = Load()
    FM.RequestPass("refresh")
    End(FM, env)
    local at = FM.trade.pickAt
    env.clock = env.clock + 60
    FM.RequestPass("late")
    Until(FM, env, 6)
    FM.RequestPass("inputs")
    End(FM, env)
    H.eq(#Passes(FM, 1), 1, "one pass")
    H.same({ FM.trade.pickAt, FM.trade.pickNow }, { at + 60, env.clock }, "with a new plan, as of its start")
end)

H.test("pass and a new plan: asked for in the plan step the plan alone runs after it, for several requests once", function()
    local FM, env = Load()
    INPUTS.gold(FM)
    FM.RequestPass("refresh")
    End(FM, env)
    local want = M.Text(FM, FM.trade)
    FM, env = Load()
    local done = 0
    FM.RequestPass("refresh")
    H.eq(Until(FM, env, 14), 14, "in the plan step")
    INPUTS.gold(FM)
    for _ = 1, 3 do FM.RequestPass("inputs") end
    FM.RequestPass("reputation", function() done = done + 1 end) -- (nothing changed for it)
    H.eq(done, 0, "not yet")
    End(FM, env)
    local passes = Passes(FM)
    H.eq(#passes, 2, "one follows")
    H.same({ passes[2].why, passes[2].flags }, { "inputs+reputation", "bqakp" }, "the plan alone, behind the pass")
    H.same({ passes[1].again, passes[1].took }, { "", "" }, "the first one took nothing along")
    H.eq(M.Text(FM, FM.trade) == want, true, "the rows and the plan of a single pass with the input")
    H.eq(done, 1, "onDone once")
end)

-- The boots are learned and the belt needs more leather: the crafts, their history and the plan change
local function ChangeRecipes(env)
    local recipes = env.ForeverArtisanLeatherworkingDB.chars["Tester--0000000A"].recipes
    recipes.Boots.learned = true
    recipes.Belt.reagents[1].n = 9
end

-- The market with two deep scans before its snapshot, whose lines of the history are made from the items' records
local function LoadScanned()
    local FM, env = Load()
    local r, now = FM.R(), math.floor((FM.R().last.t - FM.EPOCH) / 60)
    for _, ago in ipairs({ 480, 240 }) do r.scans[#r.scans + 1] = "r" .. FM.Enc(now - ago) .. ",fm,9,9,0,0,0,Tester,0,0" end
    return FM, env
end

H.test("pass and changed sources: it starts again at once, the rows, plan and history of a pass started after the change", function()
    local FM, env = LoadScanned()
    ChangeRecipes(env)
    FM.RequestPass("refresh")
    End(FM, env)
    local want, history, plans = M.Text(FM, FM.trade), History(FM), #FM.R().plans
    H.eq(#history, 3, "(a line of each scan)")
    for step = 2, 14 do -- (in step 1 the sources are being built: the test below)
        FM, env = LoadScanned()
        local first, second = 0, 0
        local alive = {} -- whether each sliced list of the pass still counts
        local RunSliced = FM.RunSliced
        FM.RunSliced = function(list, perFrame, fn, onDone, timing, counts)
            alive[#alive + 1] = counts
            return RunSliced(list, perFrame, fn, onDone, timing, counts)
        end
        FM.trade = { t = 1, crafts = { "the rows before" } }
        FM.RequestPass("scan", function() first = first + 1 end)
        FM.RequestPass("inputs")
        Until(FM, env, step)
        ChangeRecipes(env)
        FM.ForgetSources()
        FM.RequestPass("recipes", function() second = second + 1 end)
        H.same({ FM.TradeProgress() }, { 0, true }, "step " .. step .. ": the loader starts from 0 and says so")
        H.eq(FM.trade.crafts[1], "the rows before", "the rows before stay")
        H.eq(#alive >= 1, true, "(a list was read)")
        for _, counts in ipairs(alive) do H.eq(counts(), false, "the work of before is given up") end
        local frames = env.frames
        env.Frame()
        H.eq(StepNow(FM), 1, "the first step in the next frame")
        H.eq(env.frames, frames + 1, "(one frame)")
        H.same({ first, second }, { 0, 0 }, "nothing is done yet")
        End(FM, env)
        local passes = Passes(FM)
        H.eq(#passes, 1, "step " .. step .. ": one record")
        H.same({ passes[1].why, passes[1].again, passes[1].took }, { "scan", "recipes", "inputs" }, "what came")
        H.eq(M.Text(FM, FM.trade) == want, true, "step " .. step .. ": the rows and the plan of a pass started after it")
        H.same(History(FM), history, "step " .. step .. ": the history of one, each scan once")
        H.eq(#FM.R().plans, plans, "step " .. step .. ": the plan given up is not in the plan log")
        H.same({ first, second }, { 1, 1 }, "each onDone once")
    end
end)

H.test("pass and changed sources: a plan on the rows kept becomes a whole pass", function()
    local FM, env = Load()
    FM.RequestPass("refresh")
    End(FM, env)
    env.Frame()
    FM.RequestPass("inputs")
    env.Frame()
    H.eq(StepNow(FM), 12, "(only the plan's steps)")
    FM.ForgetSources()
    FM.RequestPass("inputs")
    End(FM, env)
    local passes = Passes(FM, 1)
    H.same({ #passes, passes[1].flags, passes[1].again }, { 1, "ap", "inputs" }, "started again, no row kept")
    H.same({ passes[1].steps[1][1], #passes[1].steps }, { 1, 15 }, "every step")
end)

H.test("pass and changed sources: while they are built the build alone starts again, the rows are of the new ones (FRV-867)", function()
    local FM, env = Load()
    ChangeRecipes(env)
    FM.RequestPass("refresh")
    End(FM, env)
    local want = M.Text(FM, FM.trade)
    -- after every one of the build's first frames
    local frames, built = -1, false
    while not built do
        frames = frames + 1
        FM, env = Load()
        FM.FRAME_BUDGET.quiet, FM.FRAME_BUDGET.loader = 0, 0
        local done = 0
        FM.RequestPass("refresh")
        for _ = 1, frames do env.Frame() end
        built = FM.sources ~= nil -- (from here on it starts again as a whole: the test above)
        local again = built and "recipes" or ""
        ChangeRecipes(env)
        FM.ForgetSources()
        FM.RequestPass("recipes", function() done = done + 1 end)
        FM.FRAME_BUDGET.quiet, FM.FRAME_BUDGET.loader = 4, 8
        End(FM, env)
        local passes = Passes(FM)
        H.same({ #passes, passes[1].again, passes[1].took, done }, { 1, again, built and "" or "recipes", 1 }, frames .. " frames: one pass")
        H.eq(M.Text(FM, FM.trade) == want, true, frames .. " frames: never the recipes of before")
    end
    H.eq(frames > 10, true, "(the build takes several frames)")
end)

H.test("pass and changed sources: dropped again and again while they are built, the pass still ends (FRV-867)", function()
    local FM, env = Load()
    FM.FRAME_BUDGET.quiet, FM.FRAME_BUDGET.loader = 0, 0
    FM.RequestPass("refresh")
    local n = 0
    while not FM.sources and n < 5000 do
        n = n + 1
        env.Frame()
        if not FM.sources then
            FM.ForgetSources()
            FM.RequestPass("recipes")
        end
    end
    H.eq(FM.sources ~= nil, true, "the third build runs through")
    FM.FRAME_BUDGET.quiet, FM.FRAME_BUDGET.loader = 4, 8
    End(FM, env)
    H.eq(#Passes(FM), 1, "one pass")
end)

H.test("pass and a new snapshot: both scans keep their line of the history, the rows are the new one's", function()
    local function NewSnapshot(FM, env)
        local r = FM.R()
        env.clock = env.clock + 3600
        local fp = {}
        for key, v in pairs(r.last.fp) do fp[key] = v end
        fp["912"] = nil
        r.last = { t = env.clock, fp = fp }
    end
    for step = 1, 14 do
        local FM, env = Load()
        local r, old = FM.R(), FM.R().last.t
        r.scans[#r.scans + 1] = "r" .. FM.Enc(math.floor((old - FM.EPOCH) / 60)) .. ",fm,9,9,0,0,0,Tester,0,0" -- a deep scan
        FM.RequestPass("scan")
        Until(FM, env, step)
        NewSnapshot(FM, env)
        FM.RequestPass("scan")
        End(FM, env)
        H.eq(#Passes(FM), 1, "step " .. step .. ": one pass")
        H.eq(FM.trade.t, env.clock, "of the new snapshot")
        local lines = {}
        for _, line in ipairs(FM.R().track.h) do
            local minutes, flag = line:match("^([^|]*)|([^|]*)|")
            lines[#lines + 1] = FM.EPOCH + FM.Dec(minutes) * 60 .. flag
        end
        table.sort(lines)
        H.same(lines, { tostring(old), tostring(env.clock) }, "step " .. step .. ": one line each, none of them an estimate")
    end
end)

H.test("pass and deleted data: it ends without numbers, the next scan's pass runs", function()
    -- as /ffm wipe confirm leaves the realm (core/SlashCommands.lua)
    local function Wipe(FM)
        local old = FM.R()
        FM.db.realms[FM.realmKey] = { charInfo = old.charInfo }
        FM.realm = nil
        FM.R()
        FM.dataVersion = FM.dataVersion + 1
        return old.last
    end
    for _, case in ipairs({ "while it waits for Questie", "while it runs" }) do
        local FM, env = Load(case ~= "while it runs" and QUESTIE_FILES or nil)
        local done = 0
        if case ~= "while it runs" then Questie(env, 900) end
        FM.RequestPass("refresh", function() done = done + 1 end)
        if case == "while it runs" then Until(FM, env, 5) else env.Frame() end
        local last = Wipe(FM)
        if case == "while it runs" then FM.RequestPass("inputs") end
        env.AllFrames()
        H.same({ FM.TradeBusy(), FM.trade.empty, done }, { false, true, 1 }, case .. ": it ended, the tables have no numbers")
        H.eq(#Passes(FM), 0, case .. ": no record of it")
        FM.R().last = last
        FM.RequestPass("scan")
        End(FM, env)
        H.eq(FM.trade.t, last.t, case .. ": the next scan's numbers")
    end
end)

H.test("pass and changed sources: three new starts at most, then one whole pass after it", function()
    local FM, env = Load()
    local done = 0
    FM.RequestPass("refresh")
    for i = 1, 8 do
        -- the first three make it start again, the others come after its plan was started
        Until(FM, env, i <= 3 and 2 or 14)
        FM.ForgetSources()
        FM.RequestPass(i % 2 == 0 and "skill" or "recipes", function() done = done + 1 end)
    end
    H.eq(done, 0, "(none is done)")
    End(FM, env)
    local passes = Passes(FM)
    H.eq(#passes, 2, "the pass and one for all the others")
    H.same({ passes[1].again, passes[1].took }, { "recipes+skill", "" }, "what it started again for")
    H.same({ passes[2].flags, passes[2].why }, { "bqap", "skill+recipes" }, "the one behind it: everything")
    H.eq(done, 8, "every onDone once")
end)

H.test("pass and item data: what arrives while it runs takes a new plan along, without a new start", function()
    local FM, env = Load()
    FM.RequestPass("refresh")
    Until(FM, env, 8)
    FM.itemsVersion = (FM.itemsVersion or 0) + 1
    FM.RequestPass("inputs")
    End(FM, env)
    local passes = Passes(FM)
    H.same({ #passes, passes[1].again, passes[1].took }, { 1, "", "inputs" }, "one pass")
end)

H.test("pass and changed sources: the completed picks that left for the plan given up are still told to the sniper", function()
    local FM, env = Load()
    local calls, told = 0, nil
    FM.KeptFrozenPicks = function()
        calls = calls + 1
        return nil, calls == 1 and { "777" } or {}
    end
    FM.SnipeFollowPlan = function(picks) told = picks end
    FM.RequestPass("refresh")
    Until(FM, env, 14)
    FM.ForgetSources()
    FM.RequestPass("skill")
    End(FM, env)
    H.eq(calls, 2, "(the plan was started twice)")
    H.same({ told[1].key, #told[1].buys }, { "777", 0 }, "it buys nothing more")
    H.eq(told[2] ~= nil, true, "with the plan's picks")
end)

---------------------------------------------------------------- the session's first pass and Questie

H.test("the first pass waits for Questie's data: one pass, its requests served, the loader shown meanwhile", function()
    local FM, env = Load(QUESTIE_FILES)
    Questie(env, 900)
    local built, done = 0, 0
    local BuildSources = FM.BuildSources
    FM.BuildSources = function(...)
        H.eq(type(FM.QuestiePatterns()), "table", "the read has ended before")
        built = built + 1
        return BuildSources(...)
    end
    FM.RequestPass("refresh")
    for _ = 1, 5 do env.Frame() end
    H.same({ FM.TradeBusy(), FM.TradeProgress() }, { true, 0, false }, "it waits, its loader at 0")
    H.eq(built, 0, "nothing read yet")
    FM.ForgetSources()
    FM.RequestPass("skill", function() done = done + 1 end)
    End(FM, env)
    local passes = Passes(FM)
    H.same({ #passes, passes[1].why, passes[1].again, passes[1].took }, { 1, "refresh", "", "skill" }, "one pass, started once")
    H.same({ built, done }, { 1, 1 }, "one build of the sources, onDone once")
    H.eq(#FM.trade.picks > 0, true, "with its plan")
    -- the next one waits for nothing
    FM.RequestPass("refresh")
    env.Frame()
    H.eq(StepNow(FM), 1, "it starts in the next frame (FRV-867)")
    End(FM, env)
end)

H.test("the first pass and Questie: an error in the read ends it, the pass runs without it", function()
    local FM, env = Load(QUESTIE_FILES)
    Questie(env, 900)
    local errors = 0
    env.geterrorhandler = function() return function() errors = errors + 1 end end
    FM.RecipeNameOf = function() error("broken data") end
    FM.RequestPass("refresh")
    End(FM, env)
    H.same({ #Passes(FM), errors, FM.QuestiePatterns() }, { 1, 1, false }, "one pass, the error said once, no QuestieDB")
    H.eq(#FM.trade.crafts > 0, true, "with its rows")
end)

---------------------------------------------------------------- /ffm perf

H.test("pass: /ffm perf says what it started again for and what it took along", function()
    local FM, env = Load()
    FM.GetSettings().timingChat = true
    local from = #env.printed
    FM.RequestPass("refresh")
    Until(FM, env, 5)
    FM.sources = nil
    FM.RequestPass("recipes")
    env.Frame()
    Until(FM, env, 5)
    FM.RequestPass("inputs")
    End(FM, env)
    local line = FM.TimingLines()[2]
    H.eq(line:find("started again for your recipes, took along a changed filter", 1, true) ~= nil, true, line)
    H.eq(Plain(env.printed[from + 1]):find("[FFM] Everything computed for Refresh (started again for your recipes, took along a changed filter, the rows had changed (the recipes and vendors were read again)): ",
        1, true), 1, "the chat line")
    -- a plan alone
    FM.RequestPass("inputs")
    FM.RequestPass("inputs")
    End(FM, env)
    for _, text in ipairs(FM.TimingLines()) do
        if text:find("Last new plan", 1, true) then line = text end
    end
    H.eq(line:find("for a changed filter (took along a changed filter): ", 1, true) ~= nil, true, line)
    -- a line of 1.169, without the two fields
    env.ForeverMarketDB.timings[#env.ForeverMarketDB.timings + 1] = "pass,1,1.169.0,open,w,1,2,0.10,2,,1:1:2"
    local old = FM.TimingLast("pass")
    H.same({ old.version, old.again, old.took }, { "1.169.0", "", "" }, "an older record")
end)
