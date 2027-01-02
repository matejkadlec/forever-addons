-- ForeverFreeMarket trade/picks/: a pick's price and its Confidence, the one number for how likely it sells (FRV-1022).
-- Rules:
--   * a pick lists at the price rule's price (FM.ConfidencePrices, trade/Confidence.lua) for its length: 8h, or 2h where that
--     brings more. A wait lists at its target once the price is back: nobody's auctions of now count; a flip among the ones
--     that stay after its buy
--   * its Confidence is FM.Confidence at that price for its units and that length, times the chance that the price comes back for
--     a wait or a Dip. No other factor: not its first batch, not a short history
--   * Expected = units x (Confidence x (0.95 x price - cost) - (1 - Confidence) x deposit)
--   * a Confidence under 15% or an Expected not above 0 is no pick, and says why
--   * the order counts Expected x Confidence, in each of the three Picks formulas
--   * an item answered within minutes (FRV-1023, scan/AnsweredLog.lua) says so in the section at any Confidence; dropped, the next
--     plan judges it again
--   * the plan log writes the planned price and its Confidence into each line
--   * a pick frozen by a build before keeps what it showed
-- The tests of how a plan is made (gold, places, batches, steps) list at the price of their rows instead: H.ListsAtRow.

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/AnsweredLog.lua", "trade/Places.lua",
    "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" }
local B = F.Base36
local NOW_MINUTES = 400000
local FORMULAS = { "ppg", "optimized", "pph" }

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Near(got, want, what)
    H.eq(math.abs(got - want) <= 1e-6 * math.max(1, math.abs(want)), true, what .. ": " .. tostring(got) .. ", not " .. tostring(want))
end

-- Four deep scan records, 6h apart, each with so many units bought: 4 x perInterval buyers a day
local function Records(perInterval, price)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3], f[9] = B(price), B(50), B(360)
        f[10], f[11], f[22] = B(perInterval), B(3), B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The AddOn with these items: { key, cost of a craft, price of the row, units bought per 6h, deposit of 8h }; gold: 100g
local function World(items, formula, gold)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula, s.tableInvestPicks, s.tableProfitPct = false, formula or "ppg", 5, 1
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return gold or 1000000 end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    local w = { FM = FM, env = env, rows = {} }
    local by = {}
    for i, e in ipairs(items) do
        by[e.key] = e
        FM.R().items[e.key] = { d = Records(e.sold or 27, e.sell) }
        w.rows[i] = { key = e.key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. e.key, profName = "Leatherworking" }, learned = true,
            sell = e.sell, usual = e.usual or e.sell, cost = e.cost, profit = e.sell * 0.95 - e.cost, qty = 50, own = 0, sold12 = 200,
            parts = { { key = "9" .. e.key, n = 1, unit = e.cost, src = "ah" } } }
    end
    FM.Deposit = function(key, n, duration) return (n or 1) * (by[key] and by[key].dep or 100) * ({ 0.25, 1, 3 })[duration] end
    -- Its plan: the picks by item and the pass's output
    function w.Plan()
        local out, done = { crafts = w.rows }, false
        FM.ComputePicks(out, { view = { Get = function(key)
            local e = by[key]
            if e then return { ladder = e.ladder or { { e.sell + 1, 50 } }, qty = 50, own = 0 } end
            e = by[key:sub(2)]
            return e and { ladder = { { e.cost, 100000 } }, qty = 100000, own = 0 } or nil
        end }, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, function() done = true end)
        env.FlushTimers()
        H.eq(done, true, "(the plan is made)")
        local picks = {}
        for _, p in ipairs(out.picks) do picks[p.key] = p end
        return picks, out
    end
    return w
end

-- Every listing of these items sells with this Confidence, at the price of its row
local function Sells(FM, chances)
    function FM.PickLength(row)
        local dep = FM.Deposit(row.key, 1, 2)
        return { hours = 8, price = row.sell, q = chances[row.key], dep = dep, dep8 = dep, line = { hours = 8, parts = {}, i = { price = row.sell } } }
    end
end

---------------------------------------------------------------- the listing

-- Inside a plan being made: what FM.PickLength reads of it
local function Listing(market, deposits)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.Deposit = function(_, n, duration) return (n or 1) * deposits[duration] end
    FM.ConfidenceMarket = function(key)
        local m = { key = key, now = env.clock, listed = 0, listings = {}, answers = 3, usual = 20000 }
        for k, v in pairs(market) do m[k] = v end
        m.known = m.ladder
        return m
    end
    FM.PicksPlan.P = { now = env.clock, nowMinutes = NOW_MINUTES }
    return FM
end

H.test("pick's listing: the price rule's for the length that brings more, 8h when neither does", function()
    local market = { perDay = 12, bought = 12, ladder = { { 21000, 2 }, { 24000, 4 } } }
    local row = { key = "301", sell = 20999, usual = 20000 }
    -- { deposit of 2h, of 8h, the length }
    for _, case in ipairs({ { 25, 100, 8 }, { 2500, 10000, 2 } }) do
        local FM = Listing(market, { case[1], case[2], 3 * case[2] })
        local L = FM.PickLength(row, 3, 0, 10000, {})
        local lines = FM.ConfidencePrices("301", 3, { market = FM.ConfidenceMarket("301"), listed = 0, cost = 10000, floor = 10000 / 0.95,
            deposits = { [2] = case[1], [8] = case[2] } }, 8)
        local line = lines[case[3]]
        H.same({ L.hours, L.price, L.q, L.dep, L.why }, { case[3], line.price, line.chance, case[3] == 2 and case[1] or case[2] },
            "8h costs " .. case[2])
        local other = lines[case[3] == 2 and 8 or 2]
        H.eq(line.gain > other.gain, true, "which brings more: " .. line.gain .. ", not " .. tostring(other.gain))
    end
end)

H.test("pick's listing: a wait's at its target without the auctions of now, a flip's among the ones that stay", function()
    local market = { perDay = 12, bought = 12, ladder = { { 12000, 30 }, { 24000, 4 } } }
    local FM = Listing(market, { 25, 100, 300 })
    local row = { key = "301", sell = 11999, usual = 20000 }
    local function Of(price, ladder)
        return (FM.Confidence("301", price, 3, 8, { market = FM.ConfidenceMarket("301"), listed = 0, cost = 10000, ladder = ladder }))
    end
    local wait = FM.PickLength(row, 3, 0, 10000, { hours = 8, at = 19000, later = true })
    H.same({ wait.price, wait.q }, { 19000, Of(19000, false) }, "the target")
    H.eq(wait.q > Of(19000) + 0.1, true, "the 30 cheaper ones of now count nothing: " .. wait.q .. ", " .. Of(19000))
    local stay = { { 24000, 4 } }
    local flip = FM.PickLength(row, 3, 0, 10000, { hours = 8, ladder = stay })
    H.eq(flip.price > 12000 and flip.price < 24000, true, "bought away, it lists over the 1g 20s: " .. flip.price)
    H.eq(flip.q, Of(flip.price, stay), "the Confidence there")
end)

H.test("pick's listing: no price with a fair chance and none that pays are said, at the price that came closest", function()
    local FM = Listing({ perDay = 0.2, bought = 0.2, answers = 30, ladder = { { 21000, 40 } } }, { 25, 100, 300 })
    local L = FM.PickLength({ key = "301", sell = 20999, usual = 20000 }, 20, 0, 19000, {})
    H.eq(L.why, "fair", "hardly a buyer")
    H.eq(L.q < 0.15 and L.price >= 19000 / 0.95, true, L.q .. " at " .. L.price)
    FM = Listing({ perDay = 12, bought = 12, ladder = { { 15000, 40 } } }, { 25, 100, 300 })
    H.eq(FM.PickLength({ key = "301", sell = 14999, usual = 15000 }, 3, 0, 19000, {}).why, "pays", "the market under the cost")
end)

---------------------------------------------------------------- the picks

H.test("pick's Confidence: every kind of pick of a whole pass has the price rule's price and FM.Confidence there, nothing else", function()
    local FM, env = M.Load()
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    local kinds = {}
    for _, p in ipairs(FM.trade.picks) do
        local what = p.kind .. " " .. p.key
        kinds[p.kind] = true
        local hours, n = p.listHours or 8, p.listUnits
        local dep = (p.deposit or 0) / n
        -- (the listings of others that stay after a flip's buy)
        local market, ladder = FM.ConfidenceMarket(p.key, FM.trade.pickAt)
        if p.kind == "flip" then
            ladder = {}
            for _, level in ipairs(market.known) do
                if level[1] > p.mainTop then ladder[#ladder + 1] = level end
            end
        end
        local opts = { market = market, cost = p.unitCost, ladder = ladder }
        Near(p.conf, (FM.Confidence(p.key, p.listAt, n, hours, opts)), what .. ": its Confidence")
        H.eq(p.conf >= 0.15, true, what .. ": a fair chance")
        if p.kind ~= "learn" then -- (a recipe's price comes off too)
            Near(p.expected, n * (p.conf * (0.95 * p.listAt - p.unitCost) - (1 - p.conf) * dep), what .. ": its Expected")
        end
        Near(p.score, p.brings * p.conf, what .. ": its score")
    end
    H.same({ kinds.craft, kinds.learn, kinds.vendor, kinds.flip }, { true, true, true, true }, "(each kind)")
end)

H.test("no pick: a Confidence under 15%, or deposits that eat the profit, each with its reason", function()
    local items = { { key = "401", cost = 10000, sell = 20000 }, { key = "402", cost = 10000, sell = 20000 },
        { key = "403", cost = 10000, sell = 12000, dep = 3000 } }
    local w = World(items)
    Sells(w.FM, { ["401"] = 0.15, ["402"] = 0.149, ["403"] = 0.6 })
    local picks, out = w.Plan()
    H.eq(picks["401"] ~= nil, true, "15% is a pick, not " .. Plain(out.pickWhy["401"]))
    H.eq(picks["402"], nil, "14.9% is none")
    H.eq(Plain(out.pickWhy["402"]), "no fair chance to sell: 14% at 2g 0s 0c", "its reason")
    -- 60% of 14s profit against 40% of 30s
    H.eq(picks["403"], nil, "nothing left of its profit")
    H.eq(Plain(out.pickWhy["403"]), "the deposits of what does not sell eat the profit: its Confidence is 60%", "its reason")
end)

---------------------------------------------------------------- the order

-- The better one of 401 and 402 in a plan of both, each as { cost, price, Confidence }
local function First(formula, a, b)
    local w = World({ { key = "401", cost = a[1], sell = a[2] }, { key = "402", cost = b[1], sell = b[2] } }, formula)
    Sells(w.FM, { ["401"] = a[3], ["402"] = b[3] })
    local picks, out = w.Plan()
    return out.picks[1] and out.picks[1].key, picks, out
end

H.test("order: 1g that sells at 90% stands before 50g at 10%, in every Picks formula", function()
    for _, formula in ipairs(FORMULAS) do
        local key, picks, out = First(formula, { 10000, 21053, 0.9 }, { 10000, 536842, 0.1 })
        H.same({ key, picks["402"] }, { "401" }, formula .. ": the sure one, the other is no pick")
        H.eq(Plain(out.pickWhy["402"]):find("^no fair chance to sell: 10%% at ") ~= nil, true, formula .. ": " .. Plain(out.pickWhy["402"]))
        -- at a chance that is a pick the much larger one is worth it
        H.eq((First(formula, { 10000, 21053, 0.9 }, { 10000, 536842, 0.2 })), "402", formula .. ": 50g at 20%")
    end
end)

H.test("order: at about the same Confidence the clearly higher profit first, at about the same Expected the surer one", function()
    for _, formula in ipairs(FORMULAS) do
        H.eq((First(formula, { 10000, 14000, 0.82 }, { 10000, 18000, 0.80 })), "402", formula .. ": 71s against 33s each")
        -- 0.9 x 40s and 0.5 x 72s: 36s a unit both (less a deposit of 1s)
        local key, picks = First(formula, { 10000, 14737, 0.9 }, { 10000, 18200, 0.5 })
        H.eq(math.abs(picks["401"].expected / picks["402"].expected - 1) < 0.05, true, formula .. ": (about the same Expected)")
        H.eq(key, "401", formula .. ": the 90% one")
    end
end)

---------------------------------------------------------------- the plan of 23 December 2026, 12:24

-- Might of the Timbermaw stood second there: 3 units at 49g 89s 97c, "Conf. 100%", Expected 6g 03s 57c. Another craft of the same
-- cost and price, whose market is an ordinary one, beside it
H.test("order: Might of the Timbermaw is no pick at a copper under others, and at the rule's price stands behind a craft like it", function()
    local MIGHT, LIKE = "19050", "401"
    local function Case()
        local w = World({ { key = MIGHT, cost = 393310, sell = 498997, usual = 554608, dep = 2223, sold = 2,
                ladder = { { 498998, 3 }, { 498999, 2 }, { 590000, 1 }, { 659999, 1 } } },
            { key = LIKE, cost = 393310, sell = 498997, usual = 554608, dep = 2223, sold = 2 } }, nil, 10000000)
        local FM, read = w.FM, w.FM.ConfidenceMarket
        FM.ConfidenceMarket = function(key, now)
            local m = read(key, now)
            m.usual, m.listed, m.listings = 554608, 0, {}
            if key == MIGHT then
                -- 4.7 buyers a day whose price holds for 13 answers, one of yours listed, two that came back unsold
                local failed = { t = NOW_MINUTES - 600, unit = 498998, n = 1, sold = 0, cancelled = 1 }
                m.perDay, m.bought, m.answers, m.listed, m.listings = 4.7, 4.3, 13, 1, { failed, failed }
                m.ladder = { { 498998, 3 }, { 498999, 2 }, { 590000, 1 }, { 659999, 1 } }
            else
                m.perDay, m.bought, m.answers, m.ladder = 12, 12, 2, { { 520000, 3 } }
            end
            m.known = m.ladder
            return m
        end
        return w
    end
    local w = Case()
    local FM = w.FM
    local market = FM.ConfidenceMarket(MIGHT, w.env.clock)
    H.eq(FM.Confidence(MIGHT, 498997, 3, 8, { market = market, cost = 393310, listed = 1 }) < 0.1, true, "(that day's whole data: 5%)")
    -- where only that price is asked for: no pick
    local plain = Case()
    local rule = plain.FM.PickLength
    plain.FM.PickLength = function(row, n, listed, cost, o) return rule(row, n, listed, cost, { hours = 8, at = o.at or row.sell }) end
    local picks, out = plain.Plan()
    H.eq(picks[MIGHT], nil, "no pick there")
    H.eq(Plain(out.pickWhy[MIGHT]):find("^no fair chance to sell: %d+%% at 49g 89s 97c$") ~= nil, true, Plain(out.pickWhy[MIGHT]))
    -- the plan as it is made
    picks, out = Case().Plan()
    H.eq(out.picks[1].key, LIKE, "the craft like it first")
    local might = picks[MIGHT]
    H.eq(might ~= nil, true, "the Might a pick at the rule's price, not " .. Plain(out.pickWhy[MIGHT]))
    H.same({ might.listAt < 450000, might.conf < 0.4, might.score < picks[LIKE].score / 3 }, { true, true, true },
        "under 45g, at " .. might.conf .. ", far behind: " .. might.score .. ", " .. picks[LIKE].score)
end)

---------------------------------------------------------------- an item answered within minutes (FRV-1023)

H.test("answered within minutes: no pick while the units near the cheapest price outnumber the buyers, one again once dropped", function()
    -- 12 buyers a day, 4 in 8 hours; five of others at 1g 50s, the next at 3g
    local w = World({ { key = "401", cost = 5000, sell = 14999, sold = 3 }, { key = "402", cost = 5000, sell = 14999, sold = 3 } })
    local FM = w.FM
    local read = FM.ConfidenceMarket
    function FM.ConfidenceMarket(key, now)
        local m = read(key, now)
        m.ladder = { { 15000, 5 }, { 30000, 4 } }
        m.known = m.ladder
        return m
    end
    local first = w.Plan()
    H.eq(first["401"] ~= nil and first["402"] ~= nil, true, "no mark: both are picks")
    local function Said(pick)
        for _, l in ipairs(pick.reasons) do
            if Plain(l[2]):find("Others answer your price within minutes, seen", 1, true) == 1 then return true end
        end
        return false
    end
    H.eq(Said(first["401"]), false, "nothing said")
    FM.R().answeredMarks = { ["401"] = B(NOW_MINUTES - 120) .. ",1" }
    local marked, out = w.Plan()
    H.eq(marked["401"], nil, "marked two hours ago: none")
    H.eq(Plain(out.pickWhy["401"]), "others answer your price within minutes, seen 2h ago", "its reason is the mark (FRV-1358)")
    Near(marked["402"].conf, first["402"].conf, "the other one: its Confidence")
    Near(marked["402"].expected, first["402"].expected, "its Expected")
    -- 60 hours after the sign a quarter of the five counts
    FM.R().answeredMarks["401"] = B(NOW_MINUTES - 60 * 60) .. ",1"
    local later = w.Plan()["401"]
    H.eq(later ~= nil and later.conf < first["401"].conf and Said(later), true, "a pick at a lower Confidence that says why")
    FM.AnsweredForget("401")
    local again = w.Plan()["401"]
    H.same({ again.conf, again.expected, Said(again) }, { first["401"].conf, first["401"].expected, false }, "dropped: as before")
end)

---------------------------------------------------------------- an item you sold before (FRV-1359)

H.test("your record: a pick at any Confidence of one listing where the units sold in the end, none where they did not", function()
    local items = {}
    for i = 1, 4 do items[i] = { key = "40" .. i, cost = 10000, sell = 20000 } end
    local w = World(items)
    local FM = w.FM
    Sells(FM, { ["401"] = 0.05, ["402"] = 0.6, ["403"] = 0.05, ["404"] = 0.6 })
    local recs = { ["401"] = { n = 16, sold = 16, share = 1, price = 0.9, lost = 2, lists = 3, days = 2 },
        ["402"] = { n = 33, sold = 0, share = 0, lost = 6 } }
    FM.EndRecord = function(key) return recs[key] end
    local picks, out = w.Plan()
    local might = picks["401"]
    H.eq(might ~= nil, true, "5%, but 16 of 16 sold: a pick, not " .. Plain(out.pickWhy["401"]))
    Near(might.conf, (16 + 4 * 0.05) / 20, "its Confidence is the record's")
    Near(might.expected / might.listUnits, 0.81 * (18000 * 0.95 - 10000) - 2 * 100, "its Expected a unit, at 90% of the usual price")
    H.eq(might.listAt, 20000, "the price rule's price")
    H.eq(picks["402"], nil, "60%, but none of 33 sold: none")
    H.eq(Plain(out.pickWhy["402"]):find("none of your last 33 sold", 1, true) ~= nil, true, Plain(out.pickWhy["402"]))
    H.eq(Plain(out.pickWhy["402"]):find("no fair chance", 1, true), nil, "nothing of one listing's chance")
    H.eq(Plain(out.pickWhy["403"]), "no fair chance to sell: 5% at 2g 0s 0c", "no record: today's rule")
    -- what a Craft row's tooltip says of one more
    FM.Confidence = function() return 0.3 end
    FM.ConfidencePrices = function() return { [8] = { price = 19000 } } end
    local L = FM.RecordPreview({ key = "401", usual = 20000 }, 10000, w.env.clock)
    H.same({ L.price, L.sale, L.one }, { 19000, 18000, 0.3 }, "the Craft row's listing")
    Near(L.q, (16 + 4 * 0.3) / 20, "its chance in the end")
    H.eq(FM.RecordPreview({ key = "404", usual = 20000 }, 10000, w.env.clock), nil, "nothing without a record")
    -- the price rule has none: the record's, and nothing while no price of the item is known at all
    FM.ConfidencePrices = function() return { [8] = { why = "pays" } } end
    H.eq(FM.RecordPreview({ key = "401", usual = 20000 }, 10000, w.env.clock).price, 18000, "the record's price")
    FM.ConfidencePrices = function() return nil end
    H.eq(FM.RecordPreview({ key = "401" }, 10000, w.env.clock), nil, "nothing while nobody knows a price")
    -- the item without one is the same pick as in a plan without records
    FM.EndRecord = function() return nil end
    local plain = w.Plan()["404"]
    H.same({ picks["404"].conf, picks["404"].expected, picks["404"].listAt }, { plain.conf, plain.expected, plain.listAt }, "and the same numbers")
    local line
    for _, l in ipairs(FM.R().plans) do
        if FM.Split(l, ",")[3] == "401" then line = line or FM.Split(l, ",") end
    end
    H.same({ line[8], line[15] }, { "81", "5" }, "the plan log: the record's chance, then the one listing's")
end)

---------------------------------------------------------------- kept and logged

H.test("plan log: each line has the planned price and its Confidence", function()
    local w = World({ { key = "401", cost = 10000, sell = 20000 } })
    local FM = w.FM
    Sells(FM, { ["401"] = 0.637 })
    w.Plan()
    local f = FM.Split(FM.R().plans[1], ",")
    H.same({ #FM.R().plans, #f, f[13], f[14], f[15] }, { 1, 15, "", "20000", "64" }, "8h, 2g, 64%")
end)

H.test("an earlier build's frozen pick: its Expected, its texts and its status are read as they were saved", function()
    local FM = World({}).FM
    -- as 1.257 saved one: a confidence of trust factors beside the share that sells
    local old = { key = "401", kind = "craft", frozen = true, conf = 0.6, sellShare = 0.75, expected = 9000, unitProfit = 1000, unitCost = 1000,
        profitUnits = 10, listUnits = 10, listAt = 2100, countAt = 2100, listHours = 8, deposit = 0, score = 9000, steps = {},
        reasons = { { "h", "Confidence", "conf" }, { "c", 15000 }, { "n", "little price history" } } }
    H.eq(FM.PickExpected(old), 9000, "its Expected")
    H.eq(FM.PickStatus(old, 2100) ~= "loss", true, "no loss at its price")
    local lower = select(2, FM.PickStatus(old, 1900))
    Near(lower, 9000 - 10 * 200 * 0.95 * 0.6 * 0.75, "a lower price moves what its two numbers let through")
end)
