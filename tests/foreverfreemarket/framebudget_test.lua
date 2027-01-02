-- ForeverFreeMarket core/Timing.lua, scan/Snapshot.lua and trade/calc/: how much work a frame gets (FRV-567).
-- Rules:
--   * the sliced work of a frame (one value of GetTime()) shares one deadline, set by its first slice: 8 ms of work while
--     the marketplace shows a tab that waits for its numbers, 4 ms otherwise and always in combat (FM.FRAME_BUDGET)
--   * FM.RunSliced: a list of at most perFrame entries is done within the call; a longer one works until the deadline, at
--     least one entry a frame; without debugprofilestop perFrame entries a frame, as until 1.169
--   * the steps of a pass and of its plan start in the same frame while it has time left; onDone runs once, also when the
--     whole pass fits into the call that asked for it, and an error in it is no step's
--   * the rows, the plan and the records saved are the same for every budget; the loader's share never goes back
--   * a logout in the middle of a save finishes it
--   * the feed's import: nothing of it within the login, then what each frame has time for (FRV-1225)
--   * a deep scan's list: at least 200 auctions a frame, then up to 8 ms, also without a loader (FRV-1224)

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")
local Frames = require("frames")

local function Load(tick)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Snapshot.lua" })
    FM.InitializeSavedData()
    Frames(env, tick)
    return FM, env
end

-- A list of n entries that cost ms each; the frame each was done in, and how often it ended
local function Work(FM, env, n, perFrame, ms)
    local list, log = {}, { frames = {}, order = {}, done = 0 }
    for i = 1, n do list[i] = i end
    log.finish = FM.RunSliced(list, perFrame, function(entry)
        env.ms = env.ms + ms
        log.order[#log.order + 1] = entry
        log.frames[env.frames] = (log.frames[env.frames] or 0) + 1
    end, function() log.done = log.done + 1 end)
    return log
end

local function Counts(log)
    local frames, out = {}, {}
    for frame in pairs(log.frames) do frames[#frames + 1] = frame end
    table.sort(frames)
    for i, frame in ipairs(frames) do out[i] = log.frames[frame] end
    return out
end

H.test("frame budget: a slice ends at the deadline, in the list's order, 4 ms while nobody waits and 8 ms for the loader", function()
    local FM, env = Load()
    H.same(FM.FRAME_BUDGET, { loader = 8, quiet = 4 }, "the two budgets")
    local log = Work(FM, env, 10, 2, 1)
    H.same({ Counts(log), log.done }, { { 4 }, 0 }, "four entries of 1 ms in the frame that asked for it")
    env.AllFrames()
    H.same({ Counts(log), log.done }, { { 4, 4, 2 }, 1 }, "four a frame, done once")
    H.same(log.order, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }, "in order")
    FM.TableLoading = function() return true end
    env.Frame()
    log = Work(FM, env, 10, 2, 1)
    env.AllFrames()
    H.same(Counts(log), { 8, 2 }, "eight a frame while the loader waits for it")
    env.InCombatLockdown = function() return true end
    env.Frame()
    log = Work(FM, env, 10, 2, 1)
    env.AllFrames()
    H.same(Counts(log), { 4, 4, 2 }, "in combat the small budget")
end)

H.test("frame budget: at least one entry a frame, a short list within the call, the fixed count without the clock", function()
    local FM, env = Load()
    local log = Work(FM, env, 3, 1, 30)
    env.AllFrames()
    H.same({ Counts(log), log.done }, { { 1, 1, 1 }, 1 }, "entries longer than the budget: one a frame")
    log = Work(FM, env, 5, 5, 30)
    H.same({ Counts(log), log.done }, { { 5 }, 1 }, "at most perFrame entries: done within the call, whatever they cost")
    log = Work(FM, env, 0, 5, 30)
    H.eq(log.done, 1, "an empty list is done at once")
    env.debugprofilestop = nil
    log = Work(FM, env, 7, 3, 0)
    H.same(Counts(log), { 3 }, "without the clock perFrame entries")
    env.AllFrames()
    H.same({ Counts(log), log.done }, { { 3, 3, 1 }, 1 }, "a frame")
end)

H.test("frame budget: two lists in one frame share its deadline", function()
    local FM, env = Load()
    env.Frame()
    local a, b = Work(FM, env, 9, 2, 1), Work(FM, env, 9, 2, 1)
    H.same({ Counts(a), Counts(b) }, { { 4 }, { 1 } }, "the first took the frame's time, the second does its one entry")
    local from = env.ms
    env.Frame()
    H.eq(env.ms - from, 5, "together about one budget in the next frame, not two")
    env.AllFrames()
    H.same({ #a.order, #b.order, a.done, b.done }, { 9, 9, 1, 1 }, "both done")
end)

H.test("frame budget: a profiling clock another AddOn starts again ends no frame late", function()
    local FM, env = Load()
    env.ms = 500000
    local started = false
    local list, n, first = {}, 0, nil
    for i = 1, 40 do list[i] = i end
    FM.RunSliced(list, 2, function()
        if not started then -- as Pawn or a profiler could inside our own calls
            started, env.ms = true, 0
        end
        env.ms = env.ms + 1
        n = n + 1
    end)
    first = n
    H.eq(first <= 6, true, "the frame ends by the clock started again, not at the old one's deadline (" .. first .. " entries)")
    env.AllFrames()
    H.eq(n, 40, "all done")
end)

H.test("frame budget: the rest of a list at once", function()
    local FM, env = Load()
    local log = Work(FM, env, 10, 2, 1)
    log.finish()
    H.same({ log.order, log.done }, { { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }, 1 }, "done now, each entry once")
    log.finish()
    env.AllFrames()
    H.same({ #log.order, log.done }, { 10, 1 }, "and nothing twice, the frame that waited included")
end)

H.test("frame budget: a list given up is dropped at its next slice, without its end", function()
    local FM, env = Load()
    local list, n, done, alive = {}, 0, 0, true
    for i = 1, 10 do list[i] = i end
    FM.RunSliced(list, 2, function()
        env.ms = env.ms + 1
        n = n + 1
    end, function() done = done + 1 end, nil, function() return alive end)
    env.Frame()
    H.same({ n, done }, { 8, 0 }, "(two slices of four)")
    alive = false
    env.AllFrames()
    H.same({ n, done }, { 8, 0 }, "no more")
end)

---------------------------------------------------------------- the pass

-- A pass on the fixture market with its plan: budget nil = the fixed counts without a clock, else the work of a frame (ms,
-- the clock moves on 0.05 ms per look: dozens of frames). Returns its text, its frames and the lowest step back of the loader's share
local function Pass(budget)
    local FM, env = M.Load()
    Frames(env, 0.05)
    if budget then
        FM.FRAME_BUDGET.quiet = budget
    else
        env.debugprofilestop = nil
    end
    local done, back, last = 0, 0, 0
    FM.RequestPass("scan", function() done = done + 1 end)
    for _ = 1, 100000 do
        if not FM.TradeBusy() then break end
        local share = FM.TradeProgress()
        back, last = math.min(back, share - last), share
        env.Frame()
    end
    H.eq(FM.trade.err, nil, "no error")
    H.eq(done, 1, "onDone once")
    local frames = env.frames
    FM.RequestPass("refresh")
    env.AllFrames()
    return M.Text(FM, FM.trade), frames, back
end

H.test("frame budget: a pass gives the same rows and plan for every budget and for the fixed counts", function()
    local want, frames = Pass(nil)
    local seen = {}
    for _, budget in ipairs({ 4, 8, 0.5, 100000 }) do
        local text, n, back = Pass(budget)
        H.eq(text == want, true, budget .. " ms: the same rows and plan")
        H.eq(back, 0, budget .. " ms: the loader's share never goes back")
        seen[#seen + 1] = n
    end
    H.eq(seen[3] > seen[1] and seen[1] >= seen[2], true, "a smaller budget takes more frames: " .. table.concat(seen, ", "))
    -- the pass starts in the frame after the one that asked (FRV-867); your own pace has two frames for itself in step 8,
    -- your record over all listings one more (FRV-1359)
    H.eq(seen[4], 6, "steps that cost nothing share a frame (" .. frames .. " frames until 1.169)")
end)

H.test("frame budget: a pick made again after an edit fits into one call, an error after it stops nothing", function()
    local FM, env = M.Load()
    Frames(env)
    FM.RequestPass("refresh")
    env.AllFrames()
    H.eq(FM.TradeBusy(), false, "the first pass is done")
    local edits = FM.trade.pickEdit or 0
    local key
    for _, p in ipairs(FM.trade.picks) do
        if p.amountEdit then key = p.key end
    end
    H.eq(FM.ReplanPicks(key), true, "made again")
    H.same({ FM.TradeBusy(), FM.trade.busy, FM.trade.pickEdit }, { false, false, edits + 1 }, "done within the call")
    -- drawing the table fails after the plan is there: no error of the plan, which stands
    local draws = 0
    FM.RefreshTable = function()
        draws = draws + 1
        if not FM.TradeBusy() then error("a broken row") end
    end
    local ok, err = pcall(FM.ReplanPicks, key)
    H.same({ ok, tostring(err):find("a broken row", 1, true) ~= nil }, { false, true }, "the error is the table's")
    H.same({ FM.TradeBusy(), FM.trade.pickEdit, draws }, { false, edits + 2, 1 }, "counted once, drawn once when done")
end)

---------------------------------------------------------------- saving a deep scan

-- The records of the fixture market's scan an hour after its snapshot
local function Saved(prepare)
    local FM, env = M.Load()
    Frames(env, 0.05)
    FM.OnDeepScanSaved = function() FM.followed = (FM.followed or 0) + 1 end
    env.clock = env.clock + 3600
    local snap, done = M.Snapshot(FM), 0
    snap.t = env.clock
    local keep = FM.AppendDetail
    local written = {}
    FM.AppendDetail = function(key, record, minutes)
        H.eq(written[key], nil, key .. " written once")
        written[key] = record
        return keep(key, record, minutes)
    end
    local RunSliced = FM.RunSliced
    FM.RunSliced = function(list, _, ...) return RunSliced(list, 1, ...) end -- every list is a long one
    prepare(FM, env)
    FM.FinalizeSnapshot(snap, function() done = done + 1 end)
    return FM, env, written, function() return done end
end

H.test("frame budget: a deep scan is saved with the same records for every budget", function()
    local _, env0, want = Saved(function(_, env) env.debugprofilestop = nil end)
    env0.AllFrames()
    for _, budget in ipairs({ 0.2, 4, 8 }) do
        local FM, env, written, Done = Saved(function(FM) FM.FRAME_BUDGET.quiet = budget end)
        env.AllFrames()
        H.same(written, want, budget .. " ms: the records")
        H.same({ Done(), FM.followed, FM.R().last.t }, { 1, 1, env.clock }, budget .. " ms: saved once, the pass follows")
    end
end)

-- The saved lists in order: scenarios the feed's Python port shares (tests/fixtures/market_snapshots.txt), by the frame
for _, scenario in ipairs(F.Snapshots("tests/fixtures/market_snapshots.txt")) do
    H.test("frame budget: the shared fixtures' records, an entry or two a frame: " .. scenario.name, function()
        local FM, env = Load(1)
        FM.FRAME_BUDGET.quiet = 2
        local written
        local AppendDetail = FM.AppendDetail
        FM.AppendDetail = function(key, record, nowMinutes)
            written[key] = record
            return AppendDetail(key, record, nowMinutes)
        end
        local RunSliced = FM.RunSliced
        FM.RunSliced = function(list, _, ...) return RunSliced(list, 1, ...) end -- every list is a long one
        for index, snapshot in ipairs(scenario.snapshots) do
            written = {}
            env.clock = FM.EPOCH + snapshot.minutes * 60
            local snap = FM.NewSnapshot("test")
            for _, a in ipairs(snapshot.auctions) do FM.SnapshotAdd(snap, a.item, nil, a.count, a.buyout, nil, a.band) end
            FM.FinalizeSnapshot(snap)
            env.AllFrames()
            H.same(written, snapshot.expected, "scan " .. index)
        end
    end)
end

H.test("frame budget: a logout in the middle of a save finishes it, and starts no pass", function()
    local _, env0, want = Saved(function(_, env) env.debugprofilestop = nil end)
    env0.AllFrames()
    local FM, env, written, Done = Saved(function(FM) FM.FRAME_BUDGET.quiet = 0.2 end)
    env.Frame()
    H.eq(Done(), 0, "(half saved)")
    H.eq(FM.R().last.t < env.clock, true, "(the newest snapshot is still the one before)")
    FM.RecordGold(true)
    local gold = FM.R().goldLast.Tester.copper
    env.GetMoney = function() return 0 end -- what the client says at a logout (FRV-106)
    env.FireEvent("PLAYER_LOGOUT")
    H.same(written, want, "every record")
    H.same({ Done(), FM.R().last.t, FM.followed }, { 1, env.clock, nil }, "the snapshot is the newest, no pass at a logout")
    H.same({ gold, FM.R().goldLast.Tester.copper }, { 5000000, 5000000 }, "the gold recorded before stays")
    H.eq(FM.Split(FM.R().scans[#FM.R().scans], ",")[7], F.Base36(5000000), "in the scan's line too")
end)

---------------------------------------------------------------- the feed's import

H.test("frame budget: the feed's import leaves the login's frame alone, then takes what each frame has time for", function()
    local function Import(n, clock, quiet)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
            "scan/Snapshot.lua", "scan/Feed.lua" })
        FM.InitializeSavedData()
        Frames(env, 0.5)
        if not clock then env.debugprofilestop = nil end
        FM.ItemStacks = function() return false end
        FM.FeedAuctionatorKeys = function() end
        local t = FM.EPOCH + 400000 * 60
        env.clock = t + 600
        local recs = {}
        for i = 1, n do
            local f = {}
            for k = 1, 22 do f[k] = "" end
            f[1], f[2], f[3], f[9] = "r" .. F.Base36(400000), F.Base36(100 + i), F.Base36(5), F.Base36(60)
            recs[i] = i .. "|" .. table.concat(f, ",")
        end
        env.C_AddOns.DoesAddOnExist = function() return true end
        local loads = 0
        env.C_AddOns.LoadAddOn = function()
            loads = loads + 1
            env.ForeverMarketFeedData = { v = 1, faction = "Alliance", bucket = "", variants = "",
                snapshots = { { t = t, n = n, items = n, recs = table.concat(recs, ";") } }, last = { t = t, fp = {} } }
            return true
        end
        local done = 0
        FM.OnDeepScanSaved = function() done = done + 1 end
        FM.GetSettings().chatSummary = not quiet
        env.FireEvent("PLAYER_LOGIN")
        local function Count()
            local count = 0
            for _ in pairs(FM.R().items) do count = count + 1 end
            return count
        end
        H.same({ loads, Count(), done, FM.feedImporting }, { 0, 0, 0, true }, "the login loads and imports nothing, what waits for it waits")
        env.Frame()
        H.same({ loads, Count(), FM.feedImporting }, { 1, 0, true }, "the file in a frame of its own")
        env.Frame()
        H.same({ loads, Count(), FM.feedImporting }, { 1, 0, true }, "then what is new in it")
        env.Frame()
        local first = Count()
        env.AllFrames()
        H.eq(FM.feedImporting, nil, "over")
        local items = {}
        for key, item in pairs(FM.R().items) do items[key] = item.d end
        return items, first, done, env.frames, #env.printed
    end
    local want = Import(900, false)
    local items, first, done, frames = Import(900, true)
    H.same(items, want, "the same records")
    H.eq(first > 0 and first < 20, true, "what a frame has time for (" .. first .. ")")
    H.eq(done, 1, "followed by one pass")
    H.eq(frames > 20, true, "the others over the frames (" .. frames .. ")")
    H.same({ (select(2, Import(300, false))), (select(2, Import(900, false))) }, { 300, 400 }, "without the clock 400")
    -- its chat line is one of the "Chat lines for automatic scans" (FRV-595)
    H.same({ (select(5, Import(10, true))), (select(5, Import(10, true, true))) }, { 1, 0 }, "one line, none with them off")
end)

H.test("frame budget: a feed that brings nothing, or breaks, holds nothing up", function()
    local function Login(data, load)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
            "scan/Snapshot.lua", "scan/Feed.lua" })
        FM.InitializeSavedData()
        Frames(env, 0.5)
        FM.FeedAuctionatorKeys = function() end
        env.geterrorhandler = function() return function() FM.failed = (FM.failed or 0) + 1 end end
        env.C_AddOns.DoesAddOnExist = function() return true end
        env.C_AddOns.LoadAddOn = load or function()
            env.ForeverMarketFeedData = data
            return true
        end
        env.FireEvent("PLAYER_LOGIN")
        H.eq(FM.feedImporting, true, "(it may bring something)")
        env.AllFrames()
        return FM.feedImporting, FM.failed
    end
    local now = 1795000000
    H.same({ Login({ v = 2 }) }, {}, "another version")
    H.same({ Login({ v = 1, faction = "Horde" }) }, {}, "the other faction")
    H.same({ Login({ v = 1, snapshots = {} }) }, {}, "nothing new")
    H.same({ Login(nil, function() return false, "DISABLED" end) }, {}, "not loaded")
    H.same({ Login({ v = 1, snapshots = { { t = now, recs = "2589|x;;|" } }, last = { t = now, fp = {}, gear = 5 } }) }, {},
        "a broken record")
    local importing, failed = Login({ v = 1, variants = {} })
    H.same({ importing == nil, failed }, { true, 1 }, "an error is told and ends it")
end)

H.test("frame budget: a caller's own loader has 8 ms of a frame, whoever looked at the clock first, never in combat", function()
    local FM, env = Load()
    local function Left(ms, loader)
        env.ms = env.ms + ms
        return FM.FrameTimeLeft(loader)
    end
    env.Frame()
    H.same({ Left(0, true), Left(7, true), Left(1, true) }, { true, true, false }, "8 ms")
    env.Frame()
    H.same({ Left(0), Left(5), Left(0, true), Left(2), Left(1, true) }, { true, false, true, true, false },
        "after other work took the frame's 4: up to 8 from the frame's first look")
    env.InCombatLockdown = function() return true end
    env.Frame()
    H.same({ Left(0, true), Left(5, true) }, { true, false }, "in combat 4")
end)
