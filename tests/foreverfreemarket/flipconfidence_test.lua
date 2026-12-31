-- ForeverFreeMarket trade/calc/, trade/Confidence.lua, trade/picks/: a flip's Confidence is its own listing's (FRV-1025). Rules:
--   * an Underpriced flip, a Buy-out and a Vendor flip are listed at the price rule's price for 8 hours, among the listings
--     that stay after the buy, with what the units cost as the least; their Confidence is FM.Confidence of that listing
--   * their Expected: units x (Confidence x (0.95 x price - cost) - (1 - Confidence) x deposit)
--   * the Flip tab and the plan show the same price and the same Confidence for the same flip
--   * a flip without a price that has 15% or more is no flip, the least share a pick needs, and Picks names the reason
--   * a Dip keeps its own number: how often the price came back
-- The rule's own cases are tests/fixtures/flip_cases.txt (flips_test.lua), the price rule's list_price_cases.txt.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "scan/Search.lua", "trade/sources/", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Confidence.lua", "trade/picks/" }
local B = F.Base36
local NOW_MINUTES = 400000
local DEPOSIT = 60 -- an unsold unit's, 8h

-- Four deep scan records, 6h apart, with `bought` units bought in each and the cheapest price 1g
local function Records(bought)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3], f[9], f[10], f[11], f[22] = B(10000), B(50), B(360), B(bought), B(3), B(bought)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A snapshot's fingerprints of a ladder: one auction of others per level ("owner:count:buyout:band", base 36)
local function Fp(ladder)
    local parts = {}
    for i, level in ipairs(ladder) do parts[i] = ":" .. B(level[2]) .. ":" .. B(level[1] * level[2]) .. ":1" end
    return table.concat(parts, ",")
end

-- The AddOn with the item `key` listed as `ladder`, bought of it `buyers` units a day at a usual price of 1g
local function Setup(key, ladder, buyers, signals, commodity)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    FM.FilterSet("picks").noDip = false
    env.GetMoney = function() return 10000000 end
    FM.PlayerName = function() return "Tester" end
    FM.IsOwnChar = function() return false end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return commodity or false end
    FM.BoughtSince = function() return 0 end
    FM.Deposit = function(_, n, duration) return n * (duration == 1 and DEPOSIT / 4 or DEPOSIT) end
    FM.FlipSignals = function()
        local st = { u72 = 10000, buyers = buyers, listed72 = 60, swing = 0.2, fresh = true, deposit = function() return DEPOSIT end,
            commodity = commodity or false }
        for k, v in pairs(signals or {}) do st[k] = v end
        return st
    end
    FM.R().items[key] = { d = Records(buyers / 4) }
    FM.R().last = { t = FM.Now() - 120, fp = { [key] = Fp(ladder) } }
    FM.dataVersion = FM.dataVersion or 0
    return FM, env
end

local function Pass(FM, env)
    FM.RequestPass("inputs")
    for _ = 1, 400 do
        if not FM.TradeBusy() then break end
        env.FlushTimers()
    end
    H.eq(FM.TradeBusy(), false, "(the pass ends)")
    H.eq(FM.trade.err, nil, "the pass ran through")
    return (FM.trade.flips or {})[1], (FM.trade.picks or {})[1]
end

-- What the rule says a flip brings: units x (Confidence x (0.95 x price - cost) - (1 - Confidence) x deposit)
local function Expected(units, cost, price, chance, dep)
    return chance * (units * 0.95 * price - cost) - (1 - chance) * units * dep
end

-- (the row's Expected is a whole number of coppers)
local function Near(a, b, what, by)
    H.eq(type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (by or 1e-9), true,
        what .. ": " .. tostring(a) .. " and " .. tostring(b))
end

H.test("flip confidence: the Flip tab and the plan give the same flip the same price and Confidence, its own listing's", function()
    for _, c in ipairs({
        { "under", { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }, nil, 5, 26000, { { 10000, 55 } } },
        { "buyout", { { 6000, 3 }, { 6500, 10 } }, { listed72 = 13, swing = 0.3 }, 13, 83000, {} },
    }) do
        local name = c[1]
        local FM, env = Setup("700", c[2], 108, c[3])
        local row, pick = Pass(FM, env)
        H.same({ row and row.kind, row and row.units, row and row.cost }, { name, c[4], c[5] }, name .. ": the flip")
        H.eq(pick and pick.flipKind, name, name .. ": a pick, not " .. tostring(FM.trade.pickWhy and FM.trade.pickWhy["700"]))
        H.same({ pick.listUnits, pick.invest, pick.listAt }, { row.units, row.cost, row.sell }, name .. ": the same units, gold and price")
        Near(pick.conf, row.chance, name .. ": the same Confidence")
        Near(pick.expected, row.expected, name .. ": the same Expected", 0.5)
        -- it is FM.Confidence of that listing: for its units and 8h, among what stays, the purchase price as the cost
        -- (the item's days tell no usual price here: the flip rule's own, 1g)
        local market = FM.ConfidenceMarket("700", FM.Now())
        market.usual = market.usual or 10000
        local own = FM.Confidence("700", row.sell, row.units, 8, { market = market, ladder = c[6], cost = row.cost / row.units })
        Near(row.chance, own, name .. ": its Confidence")
        Near(row.expected, Expected(row.units, row.cost, row.sell, row.chance, DEPOSIT), name .. ": its Expected", 0.5)
        H.eq(row.sell * 0.95 > row.cost / row.units, true, name .. ": never listed under what a unit cost")
    end
end)

H.test("flip confidence: a Dip keeps its own number, how often the price came back", function()
    local FM, env = Setup("700", { { 6000, 3 }, { 6500, 40 } }, 108, { listed72 = 43, swing = 0.3 })
    local row, pick = Pass(FM, env)
    H.same({ row and row.kind, row and row.sell, row and row.chance }, { "dip", 9500, 0.95 }, "95% within 2 days at its target")
    H.eq(pick and pick.flipKind, "dip", "a pick")
end)

H.test("flip confidence: no price with a fair chance or a profit is no flip, and Picks says why", function()
    local LADDER = { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }
    -- (no Dip either, which would be its next chance: the market has stood there for days)
    local OLD = { fresh = false }
    for _, c in ipairs({ { "fair", 0.12, "no fair chance to sell: 12%% in 8h" }, { "pays", 0.40, "no profit" } }) do
        H.eq((Pass(Setup("700", LADDER, 108, OLD)) or {}).kind, "under", "(a flip with the price rule's own answer)")
        local FM, env = Setup("700", LADDER, 108, OLD)
        -- the price rule finds none for this listing (its cases: confidenceprice_test.lua)
        local Prices = FM.ConfidencePrices
        FM.ConfidencePrices = function(key, units, opts, last)
            local lines = Prices(key, units, opts, last)
            lines[8] = { hours = 8, why = c[1], chance = c[2], parts = lines[8].parts, i = lines[8].i }
            return lines
        end
        local row, pick = Pass(FM, env)
        H.same({ row and row.kind or "none", pick or "none" }, { "none", "none" }, c[1] .. ": no row and no pick")
        local why = FM.trade.pickWhy and FM.trade.pickWhy["700"]
        H.eq(type(why) == "string" and why:find(c[3]) ~= nil, true, c[1] .. ": the reason: " .. tostring(why))
    end
end)

H.test("flip confidence: the least a flip needs is the price rule's 15%", function()
    local FM = Setup("700", { { 10000, 5 } }, 108)
    H.eq(FM.FLIP.LEAST, FM.CONFIDENCE_PRICE.LEAST, "one number")
end)

H.test("flip confidence: a price that reaches past a listing that stays says so", function()
    local FM = Setup("700", { { 10000, 5 } }, 108)
    local M = FM.FormatMoney
    H.eq(FM.FlipNextText({ kind = "under", next = 8000, nextQty = 1, sell = 9999 }, 9999), "above 1 at " .. M(8000) .. " that stays", "over one of others")
end)
