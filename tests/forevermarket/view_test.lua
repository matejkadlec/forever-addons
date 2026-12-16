-- ForeverMarket trade/Calc.lua: FM.ParseFps, the market of one item from the latest scan's fingerprints
-- ("owner:count:buyout:band", count and buyout base36, owner "@" = marked as yours).
-- Rule: ladder = the units not marked as yours per unit price, ascending; own / ownLevels = the marked ones,
-- in all and per unit price; unit price = buyout / count, rounded.
-- Also FM.FpView's source and when the table computes again (FM.EnsureTrade, FM.ComputeTrade; FRV-673, every kind of
-- change in heldplan_test.lua).

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/Calc.lua", "trade/Crafters.lua" }

local function Fps(auctions)
    local list = {}
    for i, a in ipairs(auctions) do list[i] = F.Fingerprint({ owner = a[1], count = a[2], buyout = a[3], band = 3 }) end
    return table.concat(list, ",")
end

H.test("view: marked and unmarked units are kept apart, each per unit price", function()
    local FM = H.LoadAddon("addons/ForeverMarket", FILES)
    local p = FM.ParseFps(Fps({
        { "@", 1, 9999 },          -- yours, one unit at 99s 99c
        { "@", 20, 20 * 1000 },    -- marked as yours: a stack of 20 at 10s each
        { "@", 5, 5 * 1000 },      -- and 5 more at 10s
        { "?", 200, 200 * 999 },   -- not marked: 200 at 9s 99c
        { "ab12", 3, 3 * 1000 }    -- another seller's 3 at 10s
    }))
    H.eq(p.qty, 229, "all units")
    H.eq(p.own, 26, "marked units")
    H.eq(p.ownMin, 1000, "your cheapest marked unit")
    H.same(p.ownLevels, { [9999] = 1, [1000] = 25 }, "marked units per unit price")
    H.same(p.ladder, { { 999, 200 }, { 1000, 3 } }, "unmarked units per unit price, ascending")
end)

H.test("view: the latest scan's view carries its time and its source", function()
    local FM = H.LoadAddon("addons/ForeverMarket", FILES)
    local view = FM.FpView({ t = 1234, source = "api", fp = {} })
    H.eq(view.t, 1234, "time")
    H.eq(view.source, "api", "a feed snapshot")
    H.eq(FM.FpView({ t = 5, source = "fm", fp = {} }).source, "fm", "a deep scan")
end)

-- Rule (FRV-673): with Auto-refresh on the table computes its numbers again for a newer scan and when a change of the data
-- was told (FM.DataMoved); the counters Refresh's tooltip compares (a post, your bags, a recipe) alone do nothing. Off,
-- nothing does
H.test("trade: with Auto-refresh on a newer scan or a change of the data computes again, off neither does", function()
    for _, auto in ipairs({ true, false }) do
        local what = auto and "on: " or "off: "
        local FM = H.LoadAddon("addons/ForeverMarket", FILES)
        FM.InitializeSavedData()
        FM.GetSettings().tablePicksLock = not auto
        FM.R().last = { t = 1000, fp = {} }
        local computes = {}
        FM.ComputeTrade = function(_, _, why) computes[#computes + 1] = why end
        FM.trade = { t = 1000, listingsVersion = 0, stockVersion = 0, recipesVersion = 0 }
        FM.EnsureTrade()
        H.same(computes, {}, what .. "numbers of the latest scan")
        FM.listingsVersion, FM.stockVersion, FM.recipesVersion = 1, 1, 1 -- a post, bags, a recipe
        FM.EnsureTrade()
        H.same(computes, {}, what .. "the counters alone: nothing")
        FM.DataMoved("post")
        FM.EnsureTrade()
        H.same(computes, auto and { "post" } or {}, what .. "a post told")
        computes = {}
        FM.trade = { t = 900 }
        FM.EnsureTrade()
        H.same(computes, auto and { "open" } or {}, what .. "a newer scan")
    end
end)

-- Rule (FRV-63, FRV-673): with Auto-refresh off only a plan you ask for (FM.PlanPicks: Refresh, the first view of Picks)
-- replaces the Picks plan; on, every pass makes one, and a pass runs only for changed data
local PLAN_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua" }

local function Pass(FM, env, how)
    if how == "plan" then FM.PlanPicks("refresh") else FM.ComputeTrade(how == "scan") end
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through (" .. how .. ")")
end

H.test("trade: with Auto-refresh off a pass keeps the plan, a plan you ask for replaces it; on, the pass plans", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", PLAN_FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    H.eq(FM.GetSettings().tablePicksLock, true, "on by default")
    env.clock = FM.EPOCH + 1000 * 60
    local gold = 100000
    env.GetMoney = function() return gold end
    FM.R().last = { t = env.clock, fp = {} }
    Pass(FM, env, "auto")
    H.eq(FM.trade.picks, nil, "no plan yet: an automatic pass does not make the first one while Picks is not shown")
    Pass(FM, env, "plan")
    local plan = FM.trade.picks
    H.eq(type(plan), "table", "the plan you asked for")
    H.eq(FM.trade.pickGold, 100000, "made with your gold of that moment")
    H.eq(FM.trade.pickAt, env.clock, "and its time")
    -- you spend gold, a new snapshot arrives: the other tabs are computed again, the plan stays
    gold = 50000
    env.clock = env.clock + 3600
    FM.R().last = { t = env.clock, fp = {} }
    Pass(FM, env, "scan")
    H.eq(FM.trade.t, env.clock, "the other tabs: the new snapshot")
    H.eq(FM.trade.picks, plan, "the same plan")
    H.eq(FM.trade.pickGold, 100000, "with the gold it was made with")
    H.eq(FM.trade.pickAt, env.clock - 3600, "and its time")
    Pass(FM, env, "plan")
    H.eq(FM.trade.pickGold, 50000, "Refresh: a new plan with your gold now")
    -- Auto-refresh on: a pass, which only changed data starts, makes a new plan (FRV-673)
    FM.GetSettings().tablePicksLock = false
    gold = 20000
    Pass(FM, env, "auto")
    H.eq(FM.trade.pickGold, 20000, "on: planned with your gold now")
    env.clock = env.clock + 60
    FM.R().last = { t = env.clock, fp = {} }
    Pass(FM, env, "scan")
    H.eq(FM.trade.pickGold, 20000, "and after a newer snapshot")
    H.eq(FM.trade.pickT, env.clock, "with that snapshot")
end)

H.test("trade: a held plan keeps its dynamic count and why over an automatic pass (FRV-268)", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", PLAN_FILES)
    FM.InitializeSavedData()
    H.eq(FM.PicksDynamic(), true, "dynamic by default")
    env.clock = FM.EPOCH + 1000 * 60
    local gold = 100000
    env.GetMoney = function() return gold end
    FM.R().last = { t = env.clock, fp = {} }
    Pass(FM, env, "plan")
    local held = { FM.trade.pickDynamic, FM.trade.pickSlots, FM.trade.pickCountWhy }
    H.eq(held[1], true, "a dynamic plan")
    H.eq(type(held[2]) == "number" and type(held[3]) == "string", true, "with its count and why")
    -- a planned count the held plan carries: an automatic pass of a new snapshot keeps it, whatever it would choose now
    FM.trade.pickSlots, FM.trade.pickCountWhy = 7, "small"
    gold = 50000
    env.clock = env.clock + 3600
    FM.R().last = { t = env.clock, fp = {} }
    Pass(FM, env, "scan")
    H.same({ FM.trade.pickDynamic, FM.trade.pickSlots, FM.trade.pickCountWhy, FM.trade.pickGold }, { true, 7, "small", 100000 },
        "the held plan's count and why")
end)

H.test("trade: with the plan locked, the table shown on Picks without a plan plans once", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", PLAN_FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + 1000 * 60
    FM.R().last = { t = env.clock, fp = {} }
    FM.PicksShown = function() return true end
    Pass(FM, env, "auto")
    H.eq(type(FM.trade.picks), "table", "planned: the first view of Picks")
    -- a plan with a pick (the market here has none to pick: one is put into it) is held from then on
    FM.trade.picks[1] = { key = "700" }
    local plan = FM.trade.picks
    Pass(FM, env, "auto")
    H.eq(FM.trade.picks, plan, "then held")
end)

H.test("view: an item without auctions has no view", function()
    local FM = H.LoadAddon("addons/ForeverMarket", FILES)
    H.eq(FM.ParseFps(""), nil, "empty")
end)
