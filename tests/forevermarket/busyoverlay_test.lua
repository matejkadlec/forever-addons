-- ForeverMarket ui/table/Busy.lua: the loader over a table whose numbers are computed again (FRV-406; Upgrades' scoring
-- overlay of FRV-293 made one component for every tab, its own test in upgradestab_test.lua).
-- Rules:
--   * what computes a tab's numbers: Picks, Craft, Flip, Learn and the Watchlist, Favorites and Ignored lists of Items
--     the pass of trade/Calc.lua (also a plan made again after an edit); Upgrades and the Gear views Pawn's scoring; Farm
--     its pass; Items' list of every item its prices pass; Sell, Auctions and Profit nothing (no pass computes them)
--   * the overlay shows over the tab shown once that computing has run 0.2 s, and goes when it ends; the list's empty
--     line ("Computing...") gives way to it
--   * its text and bar: the pass "Computing... 43%" (its steps and the share of the one it is in, never 100% while it
--     runs), Farm "Computing farm spots... 43%", Items "Working out prices... 2,000 / 7,674", Upgrades its Pawn line; a
--     computing that cannot tell how far it is shows a block running across the bar
--   * a pass queued behind the one before (the same frame) keeps that one's start: no gap in which the list shows
--   * the overlay takes the mouse and the wheel; the progress bar is 40% of the list wide, its middle a third down
-- How it looks in the client (the dim, the bar, the rows taking no clicks) is the in-game test's.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua",
    H.MARKET_TABLE }

-- The add-on with an empty market at the clock's time; timers run one at a time with env.Step (all: env.FlushTimers)
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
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

H.test("loader: the pass's tabs dim after 0.2 s with its progress, Sell, Auctions and Profit never, gone at its end", function()
    local FM, env = Load()
    H.eq(FM.TableBusyOf("latest"), nil, "nothing computes: no loader")
    FM.ComputeTrade(false)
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
    FM.ComputeTrade(false)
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

H.test("loader: a pass queued behind the one before keeps its start, a later one starts anew", function()
    local FM, env = Load()
    local t0 = env.clock
    FM.ComputeTrade(false)
    FM.ComputeTrade(false) -- queued behind it
    local since = {}
    FM.RefreshTable = function()
        if FM.TradeBusy() then since[#since + 1] = FM.TradeBusySince() end
    end
    env.clock = env.clock + 0.3
    env.FlushTimers()
    H.eq(#since >= 1, true, "the queued pass ran")
    for i, s in ipairs(since) do H.eq(s, t0, "the queued pass keeps the first one's start " .. i) end
    env.clock = env.clock + 5
    FM.ComputeTrade(false)
    H.eq(FM.TradeBusySince(), env.clock, "a pass of a later frame: its own start")
    env.FlushTimers()
end)

H.test("loader: Farm, Items and Upgrades with their own progress, a block when none is known", function()
    local FM, env = Load()
    local f = env.CreateFrame()
    local share, farmSince = 0.437, env.clock
    FM.FarmBusy = function() return true end
    FM.FarmProgress = function() return share, farmSince end
    local busy = FM.TableBusyOf("farm")
    H.same({ busy.since, busy.Progress() }, { env.clock, 0.437, "Computing farm spots... 43%" }, "Farm")
    FM.DatabaseBusy = function() return true end
    FM.DatabaseBusySince = function() return env.clock - 1 end
    FM.DatabaseProgress = function() return 2000, 7674 end
    busy = FM.TableBusyOf("database")
    local s, text = busy.Progress()
    H.same({ busy.since, math.floor(s * 1000), text }, { env.clock - 1, 260, "Working out prices... 2,000 / 7,674" }, "Items")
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

H.test("loader: a plan made again after an edit is computing too", function()
    local FM, env = Load()
    FM.trade = { picks = {}, pickAt = 1, pickNow = env.clock, t = env.clock }
    local seen
    FM.RefreshTable = function()
        if not seen then seen = { FM.TableBusyOf("picks") ~= nil, FM.TradeProgress(), FM.TradeBusySince() } end
    end
    local ok = FM.ReplanPicks(nil)
    H.eq(ok, true, "it runs")
    H.same(seen, { true, 0, env.clock }, "Picks dims while it plans, from 0, from now")
    env.FlushTimers()
    H.eq(FM.TableBusyOf("picks"), nil, "done")
end)
