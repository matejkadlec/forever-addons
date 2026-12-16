-- ForeverMarket trade/Picks.lua, trade/PickState.lua: a material bought from a vendor counts for the picks that buy it
-- there (FRV-634: 32 Silken Thread bought, the frozen pick's step still said "buy 32"). Rules:
--   * the buy step of a craft pick is its vendor units less what a vendor sold you since its plan, from the saved log
--     (R.vendor, scan/Vendor.lua): "buy 12 more ...", nothing left: "bought the materials"
--   * several picks share them by the rule of AH purchases: the one frozen first, then the next, the plan's others last
--   * units you had before the pick's plan are stock, no progress; what its plan counted until you froze it stays its own
--   * what you bought for a frozen pick is off the gold it still needs and held back for it; an AH purchase of the item is
--     not mixed with them, whatever the vendor's price (Honored) was
--   * a plan made again as of its moment reads your bags without them: no unit counts as stock and as progress
--   * a frozen vendor flip of the same item and a craft share them too
-- tests/forevermarket/pickshares_test.lua runs the sharing at random.
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Vendor.lua", "trade/Cost.lua",
    "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000
local MAT, THREAD = "900", "4291"

local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1], f[2], f[3] = "r" .. B(NOW_MINUTES - i * 360), B(10000), B(50)
        f[9], f[10], f[11], f[22] = B(360), B(perInterval), B(3), B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A craft of one leather (the AH, 10s) and two threads (a vendor, 5s each), sold at 1g
local function Craft(key)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking", skillNow = 150 },
        learned = true, sell = 10000, usual = 10000, cost = 2000, profit = 9500 - 2000, qty = 50, own = 0, sold12 = 43 / 2,
        parts = { { key = MAT, n = 1, unit = 1000, src = "ah" }, { key = THREAD, n = 2, unit = 500, src = "vendor" } } }
end

local VIEW = { Get = function(key)
    local ladder = key == MAT and { { 1000, 100000 } } or { { 10000, 50 } }
    return { ladder = ladder, qty = ladder[1][2], own = 0 }
end }

local function World()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 100 * G, 5
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 200 * G end
    local w = { FM = FM, env = env, bags = {} }
    FM.Owned = function(key) local n = w.bags[key] or 0 return n, n, n, n end
    FM.VendorUnit = function(key) if key == THREAD then return 500, { where = "Saenorion, Ashenvale" } end return nil end
    FM.IsExcluded, FM.IsFavorite = function() return false end, function() return false end
    FM.SuffixUnknown = function() return false end
    for _, key in ipairs({ "201", "202" }) do FM.R().items[key] = { d = Records(27) } end
    w.rows = { crafts = { Craft("201"), Craft("202") }, flips = {}, vendor = {} }
    FM.sources = { profs = {}, byKey = {} }
    FM.Sources = function() return FM.sources end
    function w.Plan()
        local out = {}
        for k, v in pairs(w.rows) do out[k] = v end
        local frozen, _
        frozen, _, out.pickSpent = FM.KeptFrozenPicks()
        FM.ComputePicks(out, { view = VIEW, sources = FM.sources, now = env.clock, nowMinutes = math.floor((env.clock - FM.EPOCH) / 60),
            frozen = frozen, set = FM.KeptSetPicks() }, function() out.done = true end)
        env.FlushTimers()
        H.eq(out.done, true, "the pass finished")
        out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
        FM.trade = out
        FM.R().last = { t = env.clock, fp = {} }
        return out
    end
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, v, extra, place) return replan(edited, v or VIEW, extra, place) end
    FM.PicksNow = function(trade, v) return picksNow(trade, v or VIEW) end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do if p.key == key then return p end end
        return nil
    end
    -- a vendor sold you n, for copper each: in your bags at once, a line of the log
    function w.Vendor(key, n, each)
        w.bags[key] = (w.bags[key] or 0) + n
        FM.R().vendor = FM.R().vendor or {}
        table.insert(FM.R().vendor, string.format("%d,b,%s,%d,%d,%s", env.clock, key, n, n * (each or 500), FM.PlayerName()))
        FM.PickVendorBought(key)
        env.FlushTimers()
    end
    -- what a pick still buys of the thread, by its buy step ("buy N ..."; the leather is bought already)
    function w.Step(key)
        local pick = w.Pick(key)
        local text, done = FM.PickBuyStep(pick)
        text = (text or pick.steps[pick.buyStep]):gsub(" at Saenorion %(.*", " at Saenorion")
        return text, done
    end
    -- the leather of every pick, bought at the AH; this purchase accepts none of them
    function w.Leather()
        local accept = FM.PickBought
        FM.PickBought = nil
        FM.LogPurchase(MAT, 1000, 1000000)
        FM.PickBought = accept
    end
    function w.Threads(pick)
        for _, e in ipairs(pick.purchases) do if e.key == THREAD then return e.vendor end end
        return 0
    end
    function w.Later(n) env.clock = env.clock + n end
    return w, FM, env
end

H.test("vendor steps: what a vendor sold you since its plan comes off a frozen pick's step, all of it ends it", function()
    local w, FM = World()
    w.Plan()
    local n = w.Threads(w.Pick("201"))
    H.eq(n > 2, true, "it buys threads at the vendor")
    w.Later(60)
    H.eq(FM.FreezePick("201"), true, "frozen")
    w.Later(60)
    w.Leather()
    H.eq(w.Step("201"), "buy " .. n .. " item:4291 at Saenorion", "the leather is there, the threads are to buy")
    -- a part of them, the rest; the price is the vendor's then (Honored: 10% less)
    w.Vendor(THREAD, n - 2, 450)
    H.eq(w.Step("201"), "buy 2 more item:4291 at Saenorion", "2 left")
    w.Vendor(THREAD, 2, 450)
    H.same({ w.Step("201") }, { "bought the materials", true }, "nothing left to buy")
    H.eq(FM.PickStepsText(w.Pick("201")):find("buy " .. n, 1, true), nil, "the steps line too")
    -- it is saved: the copy a /reload puts back says the same, and so does the next plan
    H.same({ FM.PickBuyStep(FM.FrozenPickEntry("201").pick) }, { "bought the materials", true }, "its saved copy")
    w.Later(600)
    w.Plan()
    H.same({ w.Step("201") }, { "bought the materials", true }, "a new plan keeps it")
    H.eq(w.Pick("201").frozenNeed, 0, "it needs no more gold")
    H.eq(w.Threads(w.Pick("202")) > 0, true, "its threads are held back for it: the other pick buys its own")
end)

H.test("vendor steps: two frozen picks share the threads, the one frozen first has them first", function()
    local w, FM = World()
    w.Plan()
    local a, b = w.Threads(w.Pick("201")), w.Threads(w.Pick("202"))
    w.Leather()
    w.Later(60)
    FM.FreezePick("202")
    w.Later(1)
    FM.FreezePick("201")
    w.Later(60)
    w.Vendor(THREAD, b + 1)
    H.same({ w.Step("202") }, { "bought the materials", true }, "frozen first: all of its threads")
    H.eq(w.Step("201"), "buy " .. (a - 1) .. " more item:4291 at Saenorion", "the one unit left is the other's")
    w.Vendor(THREAD, a - 1)
    H.same({ w.Step("201") }, { "bought the materials", true }, "then its own")
end)

H.test("vendor steps: a purchase before the plan is stock, one the plan counted before the freeze stays as it was", function()
    local w, FM = World()
    w.Vendor(THREAD, 3)
    w.Later(60)
    w.Plan()
    local pick = w.Pick("201")
    local n = w.Threads(pick)
    H.eq(pick.mats[THREAD].stock, 3, "the 3 are used from your bags")
    w.Leather()
    w.Later(60)
    FM.FreezePick("201")
    H.eq(w.Step("201"), "buy " .. n .. " item:4291 at Saenorion", "none of them counts for the step")
    -- one bought while the plan was shown: off the step before you froze it, and after
    w, FM = World()
    w.Plan()
    w.Leather()
    w.Later(60)
    n = w.Threads(w.Pick("202"))
    w.Vendor(THREAD, w.Threads(w.Pick("201")) + 2)
    local before = w.Step("202")
    H.eq(before, "buy " .. (n - 2) .. " more item:4291 at Saenorion", "a plan not frozen: in the plan's order")
    w.Later(60)
    FM.FreezePick("202")
    H.same({ w.Step("202"), FM.FrozenPickEntry("202").pick.frozenBought[FM.VendorKey(THREAD)] }, { before, 2 }, "frozen: the same, saved")
    -- not frozen, the next plan has them in your bags
    w.Later(600)
    FM.UnfreezePick("202")
    w.Plan()
    H.eq(w.Pick("201").mats[THREAD].stock, n, "stock of the new plan")
end)

H.test("vendor steps: a pick made again as of the plan's moment reads your bags without them", function()
    local w, FM = World()
    FM.GetSettings().tablePicksLock = false -- Auto-refresh on
    local out = w.Plan()
    local n = w.Threads(w.Pick("201"))
    w.Leather()
    w.Later(60)
    w.Vendor(THREAD, 4)
    out.pickOwned[THREAD] = nil -- as if its pass had never asked about the thread
    FM.ReplanPicks("201")
    H.same({ w.Threads(w.Pick("201")), out.pickOwned[THREAD][1] }, { n, 0 }, "as of the plan: none in your bags")
    H.eq(w.Step("201"), "buy " .. (n - 4) .. " more item:4291 at Saenorion", "the 4 are its progress, once")
end)

H.test("vendor steps: a frozen vendor flip of the thread and a craft never count the same units", function()
    local w, FM, env = World()
    w.Plan()
    local craft = w.Pick("201")
    local n = w.Threads(craft)
    w.Leather()
    w.Later(10)
    FM.FreezePick("201")
    w.Later(10)
    -- a vendor flip of 10 threads, frozen after it
    local flip = { key = THREAD, kind = "vendor", from = "vendor", frozen = true, frozenAt = env.clock, frozenNo = FM.NextFrozenNo(),
        goalBase = 0, amount = 10, buys = {}, steps = {}, reasons = {} }
    FM.trade.picks[#FM.trade.picks + 1] = flip
    w.Later(10)
    w.Vendor(THREAD, n)
    H.same({ FM.PickGoal(flip) }, { 0, 10 }, "the craft's, frozen first")
    w.Vendor(THREAD, 4)
    H.same({ FM.PickGoal(flip) }, { 4, 10 }, "then the flip's")
    H.same({ w.Step("201") }, { "bought the materials", true }, "the craft has its own")
end)
