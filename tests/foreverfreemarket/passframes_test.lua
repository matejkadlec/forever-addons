-- ForeverFreeMarket trade/calc/: no frame of a pass blocks (FRV-867). Steps 1 (recipes, vendors, material prices), 2, 3, 5 and
-- 8 (Learn) end their frames where they stand; step 11 and 14 are framebudget_test.lua's and planframes_test.lua's.
-- Rules:
--   * the rows and the plan are the same wherever the frames of these steps end: with the frame over after every entry too
--   * who asks for a pass goes on at once: none of its work runs in that frame, no row is built, the loader is told
--   * after the sources were dropped they are built again in the background, in pieces: whoever needs them meanwhile gets
--     whole ones at once, and the background's are never put over newer ones
--   * that work waits for a pass, a scan or an import, and is not done for a session that had none yet

local H = require("harness")
local M = require("passmarket")
local Frames = require("frames")

-- The market in a client with frames. cut: every piece ends after one entry
local function Load(cut)
    local FM, env = M.Load()
    Frames(env, 0.05)
    FM.TableShown = function() return true end
    if cut then FM.FRAME_BUDGET = { loader = 0, quiet = 0 } end
    return FM, env
end

local function Run(FM, env, why)
    FM.RequestPass(why or "refresh")
    env.AllFrames()
    H.same({ FM.TradeBusy(), FM.trade.err }, { false, nil }, "it ran through")
    return M.Text(FM, FM.trade)
end

H.test("pass over frames: the frame over after every entry, the rows and the plan are the same", function()
    local FM, env = Load()
    local whole, frames = Run(FM, env), env.frames
    H.eq(#FM.trade.crafts > 0 and #FM.trade.learn > 0 and #FM.trade.flips > 0 and #FM.trade.picks > 0, true, "rows of every kind")
    local again = Run(FM, env)
    H.eq(again, whole, "a second pass says the same")

    FM, env = Load(true)
    H.eq(Run(FM, env), whole, "the first pass")
    H.eq(env.frames > 2 * frames, true, "over many more frames: " .. env.frames .. ", " .. frames .. " before")
    H.eq(Run(FM, env), whole, "and the next one")
end)

H.test("pass over frames: a change of the recipes in any of the first frames, the rows are the ones of a pass after it", function()
    local function Learn(env)
        env.ForeverArtisanLeatherworkingDB.chars["Tester--0000000A"].recipes["Boots"].learned = true
    end
    local FM, env = Load(true)
    Learn(env)
    local want = Run(FM, env)
    for frame = 1, 60 do
        FM, env = Load(true)
        FM.RequestPass("refresh")
        for _ = 1, frame do env.Frame() end
        H.eq(FM.TradeBusy(), true, "(it runs)")
        Learn(env)
        FM.ForgetSources()
        FM.RequestPass("recipes")
        env.AllFrames()
        H.eq(M.Text(FM, FM.trade) == want, true, "asked in frame " .. frame)
    end
end)

H.test("pass over frames: who asks for it goes on at once", function()
    local FM, env = Load()
    Run(FM, env)
    local built, busy, rows = 0, 0, 0
    local build = FM.BuildSources
    FM.BuildSources = function(...)
        built = built + 1
        return build(...)
    end
    FM.TableBusy = function() busy = busy + 1 end
    FM.RefreshTable = function() rows = rows + 1 end
    local crafts, ms = FM.trade.crafts, env.ms
    FM.RequestPass("refresh")
    H.same({ FM.TradeBusy(), FM.trade.busy, built, busy, rows }, { true, true, 0, 1, 0 }, "asked: the loader, no row, no recipe read")
    H.eq(FM.trade.crafts, crafts, "the rows shown stay")
    H.eq(env.ms - ms < 2, true, "in " .. (env.ms - ms) .. " ms of this clock")
    env.Frame()
    H.eq(built, 1, "the next frame starts it")
    env.AllFrames()
    H.eq(rows > 0, true, "its end draws the rows")
end)

H.test("pass over frames: your own pace on what you craft, in pieces the same, and an error in it is its own", function()
    local FM, env = Load(true)
    local answers, breaks = {}, 0
    local item = { kind = "i", t = 1 }
    FM.ListingsRecord = function()
        local byKey = {}
        for i = 1, 8 do byKey["9" .. i] = { item, item, item } end
        return { byKey = byKey, SoldIn = function(key) return 10 + tonumber(key) end }
    end
    FM.ItemDemand = function() return { buyers = { perDay = 40 } } end
    local crafted = {}
    for i = 1, 8 do crafted["9" .. i] = true end
    local real = FM.OwnPace
    local want, seen = real(crafted, 400000)
    H.eq(type(want), "number", "(known)")
    FM.InPieces(function() answers = { FM.OwnPaceNow(crafted, 400000, function(step)
        breaks = breaks + 1
        return FM.PieceBreak(step)
    end) } end, nil, nil, nil, true)
    H.eq(answers[1], nil, "not in the first frame")
    env.AllFrames()
    H.same(answers, { want, seen }, "the same")
    H.eq(breaks, 9, "after the logs and after each item")
    FM.OwnPace = function() error("a broken line") end
    crafted.more = true -- (another count of items: measured again)
    local after
    FM.InPieces(function() after = { "ran on", FM.OwnPaceNow(crafted, 400000, FM.PieceBreak) } end, nil, nil, nil, true)
    H.same(after, { "ran on" }, "no pace, and the pass goes on")
end)

---------------------------------------------------------------- the recipes and vendors, built again behind the game

H.test("sources: dropped, they are built again in pieces, the same ones", function()
    local FM, env = Load(true)
    Run(FM, env)
    local before = M.ValueText(FM.sources)
    local from = env.frames
    FM.ForgetSources()
    H.eq(FM.sources, nil, "out of date at once")
    env.AllFrames()
    H.eq(M.ValueText(FM.sources), before, "built")
    H.eq(env.frames - from > 5, true, "over " .. env.frames - from .. " frames")
end)

H.test("sources: asked for while the background builds them, whole ones come at once and stay", function()
    for frame = 0, 12 do
        local FM, env = Load(true)
        Run(FM, env)
        local before = M.ValueText(FM.sources)
        FM.ForgetSources()
        for _ = 1, frame do env.Frame() end
        local asked = FM.Sources()
        H.eq(M.ValueText(asked) == before, true, "frame " .. frame .. ": whole")
        env.AllFrames()
        H.eq(FM.sources, asked, "frame " .. frame .. ": not made twice")
    end
end)

H.test("sources: dropped again while the background builds them, what it read before is not kept", function()
    for frame = 1, 12 do
        local FM, env = Load(true)
        Run(FM, env)
        FM.ForgetSources()
        for _ = 1, frame do env.Frame() end
        env.ForeverArtisanLeatherworkingDB.chars["Tester--0000000A"].recipes["Boots"].learned = true
        FM.ForgetSources()
        env.AllFrames()
        H.eq(FM.sources.byKey[M.BOOTS].learned, true, "frame " .. frame .. ": with the recipe learned meanwhile")
    end
end)

H.test("sources: the background waits for a pass and for a scan or an import, and makes none for a session without", function()
    local FM, env = Load()
    FM.ForgetSources()
    H.eq(env.Frame(), false, "nothing was built yet: nothing waits")
    Run(FM, env)
    local built, build = 0, FM.BuildSources
    FM.BuildSources = function(...)
        built = built + 1
        return build(...)
    end
    local held = true
    FM.BackgroundHeld = function() return held end
    FM.ForgetSources()
    for _ = 1, 200 do env.Frame() end
    H.same({ built, FM.sources }, { 0, nil }, "held for three seconds")
    held = false
    env.AllFrames()
    H.same({ built, FM.sources ~= nil }, { 1, true }, "then built")
    -- a pass makes its own
    FM.ForgetSources()
    FM.RequestPass("refresh")
    env.AllFrames()
    H.eq(built, 2, "once, by the pass")
end)
