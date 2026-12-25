-- ForeverFreeMarket trade/SnipePrice.lua: the sniper's price thresholds (FRV-558).
-- Rules:
--   * a snipe from the marketplace's table goes to the sniper at the table's price plus its tab's threshold, rounded up
--     to a whole copper: a % of the price and / or an amount, with both checked the higher, the lower or their sum; a
--     section with neither checked adds nothing; "Use global threshold settings" takes the Global section's
--   * the defaults: Global 1%; Craft, Learn, Flip and Items on the Global section (their own 1% kept); Picks dynamic:
--     a Flip row at 13s 69c goes in at 13s 83c
--   * applied once, where the table builds its targets: the click's hint shows the raised price, and the Amount dialog
--     (FRV-506) carries it into the sniper as it is
--   * Picks dynamic: each AH purchase of a pick at the highest price at which the pick still earns the plan's Profit
--     minimum with every unit at that price (one share for all of a craft's AH materials; a flip on its Expected), never
--     under the plan's "up to"; no room: the plan's prices; a pick added with your max prices (FRV-381) keeps them
-- Whether the live AH fills a snipe at these prices is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", "trade/Upgrades.lua", "ui/Upgrades.lua",
    "ui/Chart.lua", H.MARKET_TABLE, "scan/SearchQueue.lua", "scan/Sniper.lua" }

local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end } -- every item a commodity
    FM.IsExcluded = function() return false end
    return FM, env
end

-- An AH flip of the pass at up to top
local function AHFlip(key, top)
    return { key = key, kind = "under", strategy = "Underpriced", units = 3, top = top, cost = 3 * top, sell = 2 * top,
        expected = 600, worst = 100, profit = 600, p1g = 4000, score = 600, chance = 0.75, hours = 0, batch = 3 }
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("snipe price: the higher, the lower or the sum, rounded up to a copper; nothing checked adds nothing", function()
    local FM = Setup()
    H.eq(FM.SnipeThrPrice(1000, {}), 1000, "neither: the price")
    H.eq(FM.SnipeThrPrice(1000, { pct = 1 }), 1010, "1%")
    H.eq(FM.SnipeThrPrice(1000, { pct = 1.1 }), 1011, "1.1% of 10s: 11c, no copper more from the float")
    H.eq(FM.SnipeThrPrice(999, { pct = 1 }), 1009, "1% of 9s 99c = 9.99c: up to 10c")
    H.eq(FM.SnipeThrPrice(1000, { amount = 7 }), 1007, "7c")
    H.eq(FM.SnipeThrPrice(1000, { pct = 2, amount = 7, logic = "higher" }), 1020, "higher: 20c over 7c")
    H.eq(FM.SnipeThrPrice(1000, { pct = 2, amount = 7, logic = "lower" }), 1007, "lower: 7c")
    H.eq(FM.SnipeThrPrice(1000, { pct = 2, amount = 7, logic = "sum" }), 1027, "sum: 27c")
    H.eq(FM.PicksMinUnit({ pct = 10, amount = 25, logic = "sum" }, 500), 75, "the shared rule: the sum")
    H.eq(Plain(FM.PicksProfitText({ pct = 10, amount = 25, logic = "sum" }, nil, "short")), "10% + 25c", "the sum in words")
    H.eq(Plain(FM.PicksProfitText({ pct = 10, amount = 25, logic = "higher" }, nil, "short")), "10% and 25c, the higher",
        "the higher in words")
end)

H.test("snipe price: the sections and their rules, global and dynamic", function()
    local FM = Setup()
    local SECTIONS = { picks = "Picks", latest = "Craft", learn = "Learn", levelup = "Learn", flips = "Flip",
        database = "Items", watch = "Items", favs = "Items", ignored = "Items" }
    for tab, section in pairs(SECTIONS) do H.eq(FM.SnipeThrSection(tab), section, tab) end
    H.eq(FM.SnipeThrSection("sell"), nil, "a tab that snipes nothing")
    local s = FM.GetSettings()
    H.same(FM.SnipeThrRule("Global"), { pct = 1 }, "Global: 1%")
    H.eq(FM.SnipeThrRule("Picks"), "dynamic", "Picks: dynamic")
    s.snipeThrGlobalAmountOn, s.snipeThrGlobalAmount = true, 5
    H.same(FM.SnipeThrRule("Craft"), { pct = 1, amount = 5, logic = "higher" }, "Craft: the Global section's")
    s.snipeThrCraftGlobal, s.snipeThrCraftPctOn, s.snipeThrCraftAmountOn, s.snipeThrCraftAmount = false, false, true, 30
    H.same(FM.SnipeThrRule("Craft"), { amount = 30 }, "Craft on its own")
    s.snipeThrPicksGlobal = true
    H.same(FM.SnipeThrRule("Picks"), { pct = 1, amount = 5, logic = "higher" }, "Picks on global: no dynamic")
    s.snipeThrPicksGlobal, s.snipeThrPicksDynamic, s.snipeThrPicksPctOn, s.snipeThrPicksPct = false, false, true, 2.5
    H.same(FM.SnipeThrRule("Picks"), { pct = 2.5 }, "Picks with dynamic off: its own")
end)

H.test("snipe price: which controls of a section are greyed", function()
    local FM = Setup()
    local s = FM.GetSettings()
    local CONTROLS = { "global", "dynamic", "pctOn", "pct", "amountOn", "amount", "logic" }
    local function Live(section)
        local out = {}
        for i, c in ipairs(CONTROLS) do out[i] = FM.SnipeThrLive(section, c) and 1 or 0 end
        return table.concat(out)
    end
    -- global, dynamic, pctOn, pct, amountOn, amount, logic
    H.eq(Live("Global"), "1111100", "Global: the % checked, the amount not")
    H.eq(Live("Picks"), "1100000", "Picks dynamic: the pair greyed")
    H.eq(Live("Craft"), "1000000", "Craft on global: only its switch")
    s.snipeThrPicksGlobal = true
    H.eq(Live("Picks"), "1000000", "Picks on global: dynamic greyed too")
    s.snipeThrPicksGlobal, s.snipeThrPicksDynamic = false, false
    H.eq(Live("Picks"), "1110100", "Picks on its own, nothing checked: the boxes live, not their inputs")
    s.snipeThrPicksPctOn, s.snipeThrPicksAmountOn = true, true
    H.eq(Live("Picks"), "1111111", "both checked: the dropdown too")
    s.snipeThrCraftGlobal, s.snipeThrCraftPctOn, s.snipeThrCraftAmountOn = false, false, true
    H.eq(Live("Craft"), "1110110", "Craft on its own, the amount alone")
end)

H.test("snipe price: the defaults send a Flip row at 13s 69c at 13s 83c, its hint says so", function()
    local FM = Setup()
    FM.trade = { flips = { AHFlip("900", 1369) }, vendor = {} }
    FM.TableSelectTab("flips")
    local targets = FM.TableSnipeTargets(FM.trade.flips[1])
    H.same({ targets[1].key, targets[1].price, targets[1].units }, { "900", 1383, 3 }, "13s 69c + 1% = 13s 83c")
    H.eq(Plain(FM.TableSnipeLabel(targets)):find("up to 13s 83c", 1, true) ~= nil, true,
        "the click's hint names the price sent: " .. Plain(FM.TableSnipeLabel(targets)))
    -- Flip on its own with neither box checked: the table's price
    local s = FM.GetSettings()
    s.snipeThrFlipGlobal, s.snipeThrFlipPctOn = false, false
    H.eq(FM.TableSnipeTargets(FM.trade.flips[1])[1].price, 1369, "nothing added")
    s.snipeThrFlipAmountOn, s.snipeThrFlipAmount = true, 31
    H.eq(FM.TableSnipeTargets(FM.trade.flips[1])[1].price, 1400, "31c added")
end)

H.test("snipe price: applied once on the Amount dialog's path (FRV-506)", function()
    local FM = Setup()
    local key = "2318"
    -- a Craft row: its main material at its max buy price, no units: the Amount dialog asks
    FM.trade = { crafts = { { key = "700", mainKey = key, maxMat = 1369, profit = 500, cost = 1000,
        craft = { makes = 1, prof = "lw", recipe = "Recipe 700", spell = 7, learned = true }, learned = true } } }
    FM.TableSelectTab("latest")
    local targets = FM.TableSnipeTargets(FM.trade.crafts[1])
    H.same({ targets[1].key, targets[1].price, targets[1].units }, { key, 1383, nil }, "Craft: the Global section's 1%")
    local asked
    FM.SnipeAskAmount = function(k, price, mode) asked = { key = k, price = price, mode = mode } end
    H.same({ FM.SnipeFromTable(targets[1].key, targets[1].price, targets[1].units, "add") }, { false, "ask" }, "it asks")
    H.same({ asked.key, asked.price }, { key, 1383 }, "the dialog holds the price sent")
    -- its Enter: the same path again with the number typed
    H.eq(FM.SnipeFromTable(asked.key, asked.price, 5, asked.mode), true, "Enter 5: added")
    H.same({ FM.SnipeSaved(key).p, FM.SnipeSaved(key).n }, { 1383, 5 }, "sniped at 13s 83c, not 1% more again")
end)

H.test("snipe price: the most a craft's or a flip's item may cost to earn the minimum", function()
    local FM = Setup()
    local function Near(a, b) return math.abs(a - b) < 0.01 end
    H.eq(Near(FM.MaxCostFor({ pct = 10 }, 1000), 909.09), true, "10%: 1000 / 1.1")
    H.eq(FM.MaxCostFor({ amount = 100 }, 1000), 900, "an amount: 1000 - 100")
    H.eq(FM.MaxCostFor({ pct = 10, amount = 100, logic = "higher" }, 1000), 900, "higher: both must hold, the lower cost")
    H.eq(Near(FM.MaxCostFor({ pct = 10, amount = 100, logic = "lower" }, 1000), 909.09), true, "lower: either holds")
    H.eq(Near(FM.MaxCostFor({ pct = 10, amount = 100, logic = "sum" }, 1000), 818.18), true, "sum: (1000 - 100) / 1.1")
    H.eq(FM.MaxCostFor({}, 1000), 1000, "no minimum: what it brings")
end)

H.test("snipe price: Picks dynamic, a craft's materials by one share, a flip on its Expected, no room, your own prices", function()
    local FM = Setup()
    -- a craft pick: 2 items worth 6s 20c each, 2s of its cost outside its AH units (vendor materials, what you hold), 4
    -- units at up to 1s and 2 at up to 1s 50c on the AH (7s); a 10% minimum: an item may cost 620 / 1.1 = 563.6c, so
    -- the AH units may cost (563.64 x 2 - 200) / 700 = 1.32 times as much
    local craft = { key = "700", snipeDyn = { v = 620, other = 200, div = 2, spend = 700 },
        buys = { { key = "A", ah = 4, top = 100 }, { key = "B", ah = 2, top = 150 } } }
    local prices, k = FM.PickSnipePrices(craft, { pct = 10 })
    H.same(prices, { A = 132, B = 198 }, "each by the same share, down to a copper")
    H.eq(math.abs(k - 0.3247) < 0.001, true, "the share: " .. k)
    local cost = (200 + 4 * prices.A + 2 * prices.B) / 2
    H.eq(620 - cost >= 0.1 * cost, true, "at those prices it still earns 10%: " .. cost)
    H.eq(620 - (cost + 2) < 0.1 * (cost + 2), true, "and a copper more on each unit would not")
    -- FRV-607: at most 1.5 times the "up to" (FM.SNIPE_DYN_MAX_UPLIFT). The same pick worth 10s an item could pay 2.31
    -- times as much: it gets 1.5 times
    H.eq(FM.SNIPE_DYN_MAX_UPLIFT, 0.5, "the cap: 50% over the plan's price")
    prices, k = FM.PickSnipePrices({ snipeDyn = { v = 1000, other = 200, div = 2, spend = 700 }, buys = craft.buys },
        { pct = 10 })
    H.same({ prices.A, prices.B, k }, { 150, 225, 0.5 }, "over the cap: 1.5 times each")
    -- the ticket's case: a craft that sells for 1g 90s after the cut, 50s of a material you hold and one AH reagent at
    -- up to 5c; 10% would let the reagent go up to about 1g 22s 70c, the cap keeps it at 7c
    prices = FM.PickSnipePrices({ snipeDyn = { v = 19000, other = 5000, div = 1, spend = 5 },
        buys = { { key = "R", ah = 1, top = 5 } } }, { pct = 10 })
    H.same(prices, { R = 7 }, "a cheap reagent: 5c x 1.5, down to a copper")
    -- a flip pick: 3 units at up to 5s, its Expected 2s per item: worth 7s an item; 10%: up to 6s 36c
    local flip = { key = "900", snipeDyn = { v = 700, other = 0, div = 3, spend = 1500 },
        buys = { { key = "900", ah = 3, top = 500 } } }
    H.same(FM.PickSnipePrices(flip, { pct = 10 }), { ["900"] = 636 }, "the flip")
    -- a set flip whose units bought since its plan came off its purchases (ShowSet): the plan's spend and items still
    -- give its price, never one raised by 3 / 1 (review round 1 of PR 220)
    flip.buys[1].ah = 1
    H.same(FM.PickSnipePrices(flip, { pct = 10 }), { ["900"] = 636 }, "the flip with 2 of its 3 bought: the same price")
    -- no room: the plan's prices stand
    H.eq(FM.PickSnipePrices({ snipeDyn = { v = 1000, other = 1900, div = 2, spend = 700 }, buys = craft.buys }, { pct = 10 }), nil,
        "earns the minimum only at the plan's prices: none")
    H.eq(FM.PickSnipePrices({ buys = craft.buys }, { pct = 10 }), nil, "a pick without the numbers: none")
    -- FRV-635: the amount of the Profit is of the whole pick: 2s on the flip's 4 units leaves 50c each (7s - 50c = 6s 50c
    -- a unit); a craft's held units that earn 1s of it already leave 1s for its 2 new ones
    local whole = { key = "900", profitUnits = 4, snipeDyn = { v = 700, other = 0, div = 3, spend = 1500 },
        buys = { { key = "900", ah = 3, top = 500 } } }
    H.same(FM.PickSnipePrices(whole, { amount = 200 }), { ["900"] = 650 }, "the amount over the pick's units")
    whole.snipeDyn.units, whole.snipeDyn.earned = 2, 100
    H.same(FM.PickSnipePrices(whole, { amount = 200 }), { ["900"] = 650 }, "... less what its other units earn")
    whole.snipeDyn.earned = 500
    H.same(FM.PickSnipePrices(whole, { amount = 200 }), { ["900"] = 700 }, "... all of it: no loss on the new ones")
    H.eq(FM.PickSnipePrices({ snipeDyn = { v = 1000, other = 200, div = 2 }, buys = craft.buys }, { pct = 10 }), nil,
        "nor without the plan's spend")
    -- through the table: the dynamic prices, never under the plan's "up to"; a pick added with your prices keeps them
    FM.trade = { picks = { craft }, pickProfit = { pct = 10 } }
    FM.TableSelectTab("picks")
    local list = FM.SnipeThrTargets({ { key = "A", price = 100, units = 4 }, { key = "B", price = 150, units = 2 } }, "picks",
        craft)
    H.same({ list[1].price, list[2].price }, { 132, 198 }, "Picks: the dynamic prices")
    list = FM.SnipeThrTargets({ { key = "A", price = 100, units = 4 } }, "picks",
        { snipeDyn = { v = 1000, other = 1900, div = 2, spend = 700 }, buys = craft.buys })
    H.eq(list[1].price, 100, "no room: the plan's")
    list = FM.SnipeThrTargets({ { key = "A", price = 120, units = 4 } }, "picks", { ownPrices = true, snipeDyn = craft.snipeDyn,
        buys = craft.buys })
    H.eq(list[1].price, 120, "your own max prices (FRV-381): as they are")
    FM.GetSettings().snipeThrPicksDynamic = false
    FM.GetSettings().snipeThrPicksPctOn = true
    list = FM.SnipeThrTargets({ { key = "A", price = 100, units = 4 } }, "picks", craft)
    H.eq(list[1].price, 101, "dynamic off: Picks' own 1%")
end)
