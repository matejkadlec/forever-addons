-- ForeverFreeMarket ui/table/Busy.lua: the loader over a table whose numbers are computed again (FRV-406; Upgrades' scoring
-- overlay of FRV-293 made one component for every tab, its own test in upgradestab_test.lua).
-- Rules:
--   * what computes a tab's numbers: Picks, Craft, Flip, Learn and the Watchlist, Favorites and Ignored lists of Items
--     the pass of trade/calc/ (also a plan made again after an edit); Upgrades and the Gear views Pawn's scoring; Farm
--     its pass; Sell, Auctions and Profit nothing (no pass computes them); Items' list of every item is never covered
--     (FRV-485: its prices pass runs in the background, its rows show at once, its footer says how far the pass is)
--   * the overlay shows over the tab shown once that computing has run 0.2 s, and goes when it ends; the list's empty
--     line ("Computing...") gives way to it
--   * its text and bar: the pass "Computing... 43%" (its steps and the share of the one it is in, never 100% while it
--     runs), Farm "Computing farm spots... 43%", Upgrades its Pawn line; a computing that cannot tell how far it is
--     shows a block running across the bar
--   * under the bar what started it, "Started by: a purchase" (FRV-950): the pass's cause, Farm's, Upgrades' and Level up's
--     own; nothing where it is not known
--   * a pass queued behind the one before (the same frame) keeps that one's start: no gap in which the list shows; its
--     share starts from 0 again and its text says so, "Computing again... 0%" (FRV-479)
--   * within one pass the share never goes back (FRV-479): the plan step's planning passes (FRV-240) each fill their own
--     slice of it (the first 0 to 0.7, each later one half of what is left), a share of a step that falls (the places
--     counted again, a second sliced list in one step) holds the highest it reached
--   * the overlay takes the mouse and the wheel; the progress bar is 40% of the list wide, its middle a third down
--   * a Cancel button (FRV-1208) under "Started by", right under the bar without that line; it goes with the overlay, stops the
--     computing of the tab shown (trade/calc/Cancel.lua) and does nothing once that ended
-- How it looks in the client (the dim, the bar, the rows taking no clicks) is the in-game test's.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
    H.MARKET_TABLE }

-- The add-on with an empty market at the clock's time; timers run one at a time with env.Step (all: env.FlushTimers)
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.TableTip = function() end -- (ui/Filters.lua)
    FM.InitializeSavedData()
    H.AutoRefresh(FM, true) -- Auto-refresh on: an edit plans the others again (off: heldplan_test.lua)
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    env.clock = FM.EPOCH + 1000 * 60
    env.GetMoney = function() return 100000 end
    FM.R().last = { t = env.clock, fp = {} }
    local queue = {}
    env.C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
    function env.Step()
        local fn = table.remove(queue, 1)
        if fn then fn() end
        return fn ~= nil
    end
    function env.FlushTimers()
        for _ = 1, 100000 do
            if not env.Step() then return end
        end
        error("timers keep queueing new timers")
    end
    return FM, env
end

local TAB = function(FM, id) return FM.TableUI.TAB_BY_ID[id] end

-- A pass in the middle of its plan, and a plan asked for then: it runs alone behind the pass (FRV-568)
local function PassWithOneBehind(FM, env)
    FM.ComputePicks = function(out, _, done)
        out.picks = {}
        env.C_Timer.After(0, done)
    end
    FM.RequestPass("inputs")
    while FM.TradeProgress() < 13 / 14 do env.Step() end
    FM.RequestPass("inputs")
end

H.test("loader: the pass's tabs dim after 0.2 s with its progress, Sell, Auctions and Profit never, gone at its end", function()
    local FM, env = Load()
    H.eq(FM.TableBusyOf("latest"), nil, "nothing computes: no loader")
    FM.RequestPass("scan")
    H.eq(FM.TradeBusy(), true, "a pass runs")
    for _, id in ipairs({ "picks", "latest", "flips", "learn", "watch", "favs", "ignored" }) do
        H.eq(FM.TableBusyOf(id) ~= nil, true, id .. ": computed by the pass")
    end
    for _, id in ipairs({ "sell", "auctions", "perf", "database", "farm", "upgrades", "favsGear" }) do
        H.eq(FM.TableBusyOf(id), nil, id .. ": not the pass's")
    end
    H.eq(FM.TableBusyDue("latest"), false, "just started: not yet")
    H.eq(FM.TableEmptyText("latest", 0), "Computing...", "the empty list's line until then")
    env.clock = env.clock + 0.1
    H.eq(FM.TableBusyDue("latest"), false, "0.1 s: not yet")
    env.clock = env.clock + 0.15
    H.eq(FM.TableBusyDue("latest"), true, "0.25 s: due")
    H.eq(FM.TableEmptyText("latest", 0), nil, "the empty list's line gives way to it")
    -- its progress grows step by step and never says 100% while it runs
    local shares, last = {}, -1
    while FM.TradeBusy() do
        local share, text = FM.TableBusyOf("latest").Progress()
        H.eq(share >= last, true, "never back: " .. share)
        H.eq(text, string.format("Computing... %d%%", math.min(99, math.floor(share * 100))), "the text")
        last = share
        shares[#shares + 1] = share
        H.eq(env.Step(), true, "a step to run")
    end
    H.eq(shares[1], 0, "from 0")
    H.eq(last > 0.8, true, "near the end at its last step: " .. last)
    H.eq(FM.TableBusyOf("latest"), nil, "done: no loader")
    H.eq(FM.TradeProgress(), nil, "no progress without a pass")
end)

H.test("loader: the overlay over the list follows the tab shown and the pass", function()
    local FM, env = Load()
    local f = env.CreateFrame()
    FM.RequestPass("scan")
    FM.TableShowBusy(f, TAB(FM, "latest"))
    local o = f.busyOverlay
    H.same({ o:IsShown(), o.driver:IsShown() }, { false, true }, "just started: hidden, the driver looking")
    env.clock = env.clock + 0.25
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.eq(o:IsShown(), true, "0.25 s: shown")
    H.eq(o.text:GetText():find("^Computing%.%.%. %d+%%$") ~= nil, true, "its text: " .. tostring(o.text:GetText()))
    H.same({ o.bar:IsShown(), o.sweep:IsShown() }, { true, false }, "a fill: the pass tells how far it is")
    FM.TableShowBusy(f, TAB(FM, "sell"))
    H.eq(o:IsShown(), false, "Sell: not the pass's numbers, nothing over it")
    FM.TableShowBusy(f, TAB(FM, "auctions"))
    H.eq(o:IsShown(), false, "Auctions: neither")
    FM.TableShowBusy(f, nil)
    H.same({ o:IsShown(), o.driver:IsShown() }, { false, false }, "the Profit graph: hidden, the driver resting")
    FM.TableShowBusy(f, TAB(FM, "picks"))
    H.eq(o:IsShown(), true, "Picks while the pass runs: shown at once")
    -- the bar's place on Picks: the list from its header's top (moved down by the budget row and the summary) to the last row
    local edge = {}
    function o.edge:SetWidth(w) edge.width = w end
    function o.edge:SetPoint(...) edge.point = { ... } end
    FM.TableShowBusy(f, TAB(FM, "picks"))
    H.same({ edge.width, edge.point[1], edge.point[3], edge.point[5] }, { 372, "CENTER", "TOP", -154 },
        "40% of the list's width, a third of its height down")
    env.FlushTimers()
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.eq(o:IsShown(), false, "the pass done: gone")
end)

-- FRV-950
H.test("loader: it says what started the computing, for each tab its own", function()
    local FM, env = Load()
    local f = env.CreateFrame()
    local function Says(id)
        FM.TableShowBusy(f, TAB(FM, id))
        env.clock = env.clock + 0.25
        f.busyOverlay.driver.scripts.OnUpdate(f.busyOverlay.driver, 1)
        H.eq(f.busyOverlay:IsShown(), true, id .. ": shown")
        return f.busyOverlay.cause:GetText()
    end
    FM.RequestPass("scan")
    H.same({ Says("latest"), Says("picks") }, { "Started by: a deep scan", "Started by: a deep scan" }, "the pass of a deep scan")
    env.FlushTimers()
    FM.RequestPass("refresh")
    H.eq(Says("learn"), "Started by: Refresh", "Refresh")
    env.FlushTimers()
    FM.FarmBusy, FM.FarmProgress = function() return true end, function() return 0.4, env.clock - 1 end
    FM.FarmCause = function() return "level" end
    H.eq(Says("farm"), "Started by: your level", "Farm's pass")
    FM.UpgradesBusy, FM.UpgradesBusySince = function() return true end, function() return env.clock - 1 end
    FM.UpgradesProgress, FM.UpgradesProgressText = function() return 1, 2 end, function() return "Scoring" end
    FM.UpgradesCause = function() return "gear" end
    H.eq(Says("upgrades"), "Started by: your gear", "Pawn's scoring")
    FM.UpgradesCause = function() return nil end
    H.eq(Says("upgrades"), "", "a cause nobody knows: no line")
end)

-- FRV-1208
H.test("loader: its Cancel button stops what the tab shown waits for, under what started it", function()
    local FM, env = Load()
    local f = env.CreateFrame()
    FM.trade = { t = env.clock, crafts = {}, flips = {}, learn = {} }
    local before = FM.trade
    local function Shown(id)
        FM.TableShowBusy(f, TAB(FM, id))
        env.clock = env.clock + 0.25
        f.busyOverlay.driver.scripts.OnUpdate(f.busyOverlay.driver, 1)
        return f.busyOverlay
    end
    FM.RequestPass("scan")
    local o = Shown("latest")
    H.same({ o:IsShown(), o.cancel:GetText() }, { true, "Cancel" }, "the loader and its button")
    local under
    function o.cancel:SetPoint(...) under = { ... } end
    Shown("latest")
    H.same({ under[1], under[2] == o.cause, under[3], under[5] < 0 }, { "TOP", true, "BOTTOM", true }, "under \"Started by\"")
    o.cancel.scripts.OnClick(o.cancel)
    H.same({ FM.TradeBusy(), o:IsShown(), FM.trade == before }, { false, false, true }, "clicked: nothing runs, no loader, the table of before")
    -- the click comes in the frame the computing ended: nothing
    FM.RequestPass("refresh")
    Shown("latest")
    env.FlushTimers()
    local made = FM.trade
    o.cancel.scripts.OnClick(o.cancel)
    H.same({ o:IsShown(), FM.trade == made, FM.Cancelled() }, { false, true, false }, "ended before the click: its table stays")
    -- each tab stops its own
    local stopped = {}
    FM.FarmBusy, FM.FarmProgress = function() return true end, function() return 0.4, env.clock - 1 end
    FM.CancelFarm = function() stopped[#stopped + 1] = "farm" end
    Shown("farm")
    H.eq(under[2] == o.edge, true, "nothing says what started it: right under the bar")
    o.cancel.scripts.OnClick(o.cancel)
    FM.UpgradesBusy, FM.UpgradesBusySince = function() return true end, function() return env.clock - 1 end
    FM.UpgradesProgress, FM.UpgradesProgressText = function() return 1, 2 end, function() return "Scoring" end
    FM.CancelUpgrades = function() stopped[#stopped + 1] = "scoring" end
    for _, id in ipairs({ "upgrades", "favsGear", "ignoredGear" }) do
        Shown(id)
        o.cancel.scripts.OnClick(o.cancel)
    end
    H.same(stopped, { "farm", "scoring", "scoring", "scoring" }, "Farm, Upgrades and the Gear views")
end)

H.test("loader: a pass queued behind the one before keeps its start, a later one starts anew", function()
    local FM, env = Load()
    local t0 = env.clock
    PassWithOneBehind(FM, env)
    local since = {}
    FM.TableBusy = function() -- (a pass's start, FRV-867)
        if FM.TradeBusy() then since[#since + 1] = FM.TradeBusySince() end
    end
    env.clock = env.clock + 0.3
    env.FlushTimers()
    H.eq(#since >= 1, true, "the queued pass ran")
    for i, s in ipairs(since) do H.eq(s, t0, "the queued pass keeps the first one's start " .. i) end
    env.clock = env.clock + 5
    FM.RequestPass("scan")
    H.eq(FM.TradeBusySince(), env.clock, "a pass of a later frame: its own start")
    env.FlushTimers()
end)

H.test("loader: Farm and Upgrades with their own progress, Items never covered, a block when none is known", function()
    local FM, env = Load()
    local f = env.CreateFrame()
    local share, farmSince = 0.437, env.clock
    FM.FarmBusy = function() return true end
    FM.FarmProgress = function() return share, farmSince end
    local busy = FM.TableBusyOf("farm")
    H.same({ busy.since, busy.Progress() }, { env.clock, 0.437, "Computing farm spots... 43%" }, "Farm")
    -- Items' prices pass (FRV-485): its list shows at once, the loader never covers it, also long after the pass began
    FM.DatabaseBusy = function() return true end
    FM.DatabaseProgress = function() return 2000, 7674 end
    H.eq(FM.TableBusyOf("database"), nil, "Items: nothing covers its list while its prices pass runs")
    H.eq(FM.TableBusyDue("database", env.clock + 60), false, "not a minute later either")
    H.eq(FM.TableBusyOf("watch"), nil, "the Watchlist is the pass's numbers, not the prices pass's")
    FM.UpgradesBusy = function() return true end
    FM.UpgradesBusySince = function() return env.clock end
    FM.UpgradesProgress = function() return 611, 28111 end
    FM.UpgradesProgressText = function(d, t) return "Scoring " .. d .. " / " .. t end
    for _, id in ipairs({ "upgrades", "favsGear", "ignoredGear" }) do
        H.eq(select(2, FM.TableBusyOf(id).Progress()), "Scoring 611 / 28111", id .. ": Pawn's scoring")
    end
    -- a Farm pass that cannot tell how far it is: the block runs across the bar
    share = nil
    FM.TableShowBusy(f, TAB(FM, "farm"))
    local o = f.busyOverlay
    env.clock = env.clock + 0.25
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.same({ o:IsShown(), o.bar:IsShown(), o.sweep:IsShown(), o.text:GetText() },
        { true, false, true, "Computing farm spots..." }, "no share: the block, the text without a number")
    FM.FarmBusy = function() return false end
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.eq(o:IsShown(), false, "the Farm pass done: gone")
end)

H.test("loader: an edit computes nothing, so nothing dims (FRV-673)", function()
    local FM, env = Load()
    FM.trade = { picks = {}, pickAt = 1, pickNow = env.clock, t = env.clock }
    local seen
    FM.RefreshTable = function()
        if not seen then seen = { FM.TableBusyOf("picks") ~= nil, FM.TradeBusy() } end
    end
    H.eq((FM.ReplanPicks("900")), true, "done within the call")
    H.same(seen, { false, false }, "Picks does not dim, nothing runs")
    H.eq(FM.TableBusyOf("picks"), nil, "nor after it")
end)

---------------------------------------------------------------- the share never goes back within a pass (FRV-479)

H.test("loader: each planning pass of the plan step fills its own slice of it (FRV-479)", function()
    local FM = Load()
    local S = FM.PlanPassShare
    H.same({ S(1, 0), S(1, 0.5), S(1, 1) }, { 0, 0.35, 0.7 }, "the first pass: 0 to 0.7")
    H.same({ S(2, 0), S(2, 1) }, { 0.7, 0.85 }, "the second: half of what is left")
    H.eq(math.abs(S(3, 1) - 0.925) < 1e-12 and math.abs(S(4, 1) - 0.9625) < 1e-12, true, "then 0.925, 0.9625")
    H.same({ S(nil, 2), S(1, -1), S(0, 0.5) }, { 0.7, 0, 0.35 }, "out of range: clamped")
    for k = 1, 4 do
        for _, fill in ipairs({ 0, 0.3, 1 }) do
            H.eq(S(k + 1, 0) >= S(k, fill), true, "pass " .. (k + 1) .. " starts where pass " .. k .. " can end")
        end
    end
end)

H.test("loader: a plan whose places fall (a dynamic count, a pick dropped) holds its share (FRV-479)", function()
    local FM, env = Load()
    local onStep
    FM.ComputePicks = function(out, ctx, done)
        onStep = ctx.onStep
        out.picks = {}
        env.C_Timer.After(0, function() env.C_Timer.After(0, done) end)
    end
    FM.RequestPass("inputs")
    local function Run() -- steps until the plan step holds its onStep
        for _ = 1, 1000 do
            if onStep then return end
            env.Step()
        end
    end
    Run()
    local before = FM.TradeProgress()
    onStep(0.7)
    local high = FM.TradeProgress()
    H.eq(high > before, true, "0.7 of the step: further")
    onStep(0.2) -- the places counted again: 1 of 5 where it was 7 of 10
    H.eq(FM.TradeProgress(), high, "a lower share holds")
    onStep(0.9)
    H.eq(FM.TradeProgress() > high, true, "a higher one moves on")
    env.FlushTimers()
end)

-- The market of picksformula_test.lua: a slow craft and a quick flip, three places and the count set by hand; the craft
-- sells enough to use more than one share, so the plan is planned again with the places it filled (FRV-240)
local B = require("fixtures").Base36
local G = 10000
local function Records(now, perInterval, minPrice)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(now - i * 360)
        f[2], f[3], f[9], f[10], f[11], f[22] = B(minPrice or 10000), B(50), B(360), B(perInterval), B(3), B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end
local function Fp(ladder)
    local parts = {}
    for i, level in ipairs(ladder) do parts[i] = ":" .. B(level[2]) .. ":" .. B(level[1] * level[2]) .. ":1" end
    return table.concat(parts, ",")
end

H.test("loader: a plan planned again with the places it filled goes on from where its first pass ended (FRV-479)", function()
    local FM, env = Load()
    local s = FM.GetSettings()
    s.tableInvestPicks = 3
    env.GetMoney = function() return 20 * G end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.CraftSeconds = function() return 60.5 end
    env.clock = FM.EPOCH + 400000 * 60 -- the records' 18 hours lie after the epoch
    local now = 400000
    FM.R().items["100"] = { d = Records(now, 270) } -- a craft that sells 1080 a day: it could use more gold
    FM.R().items["810"] = { d = Records(now, 27, 8000) }
    local flipLadder = { { 6000, 3 }, { 6500, 10 } }
    FM.R().last = { t = env.clock - 60, fp = { ["810"] = Fp(flipLadder), ["900"] = Fp({ { 1000, 100000 } }),
        ["100"] = Fp({ { 10000, 500 } }) } }
    local plan, passes = FM.PlanPass, {}
    FM.PlanPass = function(out, ctx)
        passes[#passes + 1] = ctx.again and ctx.again.pass or 1
        if not ctx.again then
            local st = { u72 = 10000, buyers = 108, listed72 = 13, swing = 0.3, fresh = true, conf = 0.8, floor = 100 }
            local flip = FM.FlipRule(flipLadder, st)
            flip.key, flip.st, flip.usual, flip.qty, flip.own, flip.sold12 = "810", st, flip.U, 13, 0, 20
            out.crafts = { { key = "100", craft = { makes = 1, prof = "lw", recipe = "Recipe 100",
                profName = "Leatherworking", spell = "slow" }, learned = true, sell = 10000, usual = 10000, cost = 1000,
                profit = 8500, qty = 500, own = 0, sold12 = 215, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } } }
            out.flips = { flip }
        end
        return plan(out, ctx)
    end
    FM.RequestPass("inputs")
    local last, seen = -1, 0
    while FM.TradeBusy() do
        local share, again = FM.TradeProgress()
        H.eq(share >= last, true, "never back: " .. share .. " after " .. last)
        H.eq(again, false, "one pass: no again")
        last, seen = share, seen + 1
        H.eq(env.Step(), true, "a step to run")
    end
    H.eq(FM.trade.err, nil, "the pass ran through")
    H.eq(#passes >= 2, true, "the plan was planned again: " .. #passes .. " planning passes")
    local craft = FM.trade.picks[1]
    H.same({ craft.key, craft.invest > 18 * G / 3 }, { "100", true }, "the craft took more than one share of the three")
end)

H.test("loader: a pass queued behind the one before starts from 0 and says so (FRV-479)", function()
    local FM, env = Load()
    PassWithOneBehind(FM, env)
    local texts, first = {}, true
    while FM.TradeBusy() do
        local share, text = FM.TableBusyOf("latest").Progress()
        local _, again = FM.TradeProgress()
        if again and first then
            first = false
            H.same({ share, text }, { 0, "Computing again... 0%" }, "the queued pass: from 0, its text says why")
        end
        texts[again and "again" or "first"] = text
        H.eq(env.Step(), true, "a step to run")
    end
    H.eq(first, false, "the queued pass ran")
    H.eq(texts.first:find("^Computing%.%.%. %d+%%$") ~= nil, true, "the first pass: " .. texts.first)
    H.eq(texts.again:find("^Computing again%.%.%. %d+%%$") ~= nil, true, "the queued one: " .. texts.again)
    -- a pass of a later frame is a pass of its own
    env.clock = env.clock + 5
    FM.RequestPass("scan")
    H.eq(select(2, FM.TradeProgress()), false, "a later pass: no again")
    env.FlushTimers()
end)
