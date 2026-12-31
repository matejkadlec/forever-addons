-- ForeverFreeMarket trade/calc/SellShare.lua: what Selling lists units of an item at and how long (FM.SellListing, FRV-1024),
-- over the price rule of trade/Confidence.lua (confidenceprice_test.lua).
-- Rules:
--   * Length: the longest of 2, 8 and 24 hours that is not expected to bring less than a shorter one: 2h when the chance 8h
--     adds earns less than the deposit it adds, 24h only when it brings at least what 8h does; or the setting's one length
--   * List at is the price of that length's line, so the setting's length can have another price than the rule's, or none
--   * never under "Sell at least" and never one copper under an auction of yours, also with another seller at your price
--   * where the rule names no price (rule "fair" or "pays"), a stand-in is the price (FRV-1313), the same for every length, with 8h:
--     1c under the cheapest of others, your own while nobody is cheaper, the usual price while none of others is listed; never
--     under what an auction may ask. why = the first that is true of it: "cost", "vendor", "disenchant", "mark", "fair"
--   * a repost leaves the units it takes the place of out of those you have listed
--   * nothing known of the price: your own auction's, else a variant's estimate, else the last price seen, "Sell at least" at
--     the least

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/sources/", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Confidence.lua" }
local KEY = "2488"

-- An item sold per auction: o.cost, o.vendor per unit; o.deposit = the 8h deposit of a unit (2h a quarter of it, 24h three
-- times); o.market = what is known of it over the defaults
local function Load(o)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + 400000 * 60
    FM.InitializeSavedData()
    FM.PlayerName = function() return "Tester" end
    FM.ItemStacks = function() return false end
    FM.VendorPays = function() return o.vendor end
    FM.HeldCost = function()
        local least = math.max(o.cost or 0, o.disenchant or 0)
        return { costUnit = o.cost, disenchant = o.disenchant, floor = least > 0 and least / 0.95 or nil }
    end
    FM.Deposit = function(_, units, length) return units * o.deposit * ({ 0.25, 1, 3 })[length] end
    FM.ConfidenceMarket = function(_, now, view)
        local m = { key = KEY, now = now, listed = 0, listings = {}, perDay = 12, bought = 12, answers = 3, usual = 20000 }
        for k, v in pairs(o.market or {}) do m[k] = v end
        if m.usual == 0 then m.usual = nil end
        m.known, m.ladder = view.ladder, view.ladder
        return m
    end
    return FM
end
local function Sell(FM, ladder, o)
    o = o or {}
    o.view = { ladder = ladder, t = FM.Now() }
    return FM.SellListing(KEY, o.units or 1, o)
end

-- What a length is expected to bring at the price of its line: chance x (95% of the price - cost) - (1 - chance) x deposit
local function Brings(line, cost, deposit)
    return line.chance * (0.95 * line.price - cost) - (1 - line.chance) * deposit
end

H.test("selling: 2 hours when what 8 hours add to the chance earns less than what they add to the deposit", function()
    -- 1s 90c a unit earns 1s; 8 hours sell more often, and cost 60c a unit that does not sell in place of 15c
    local FM = Load({ cost = 18900, deposit = 600 })
    local L = Sell(FM, { { 20001, 30 } })
    local two, eight = L.lines[2], L.lines[8]
    H.same({ two.price, eight.price }, { 20000, 20000 }, "one price")
    H.eq(eight.chance > two.chance, true, "8 hours sell more often")
    H.eq((eight.chance - two.chance) * (0.95 * 20000 - 18900 + 150) < (1 - eight.chance) * 450, true, "for less than the deposit they add")
    H.eq(Brings(eight, 18900, 600) < Brings(two, 18900, 150), true, "so they bring less")
    H.same({ L.duration, L.listAt, L.why or "a price" }, { 1, 20000, "a price" }, "2h")
end)

H.test("selling: 24 hours only when they bring at least what 8 hours do", function()
    local seen = {}
    for deposit = 0, 16000, 500 do
        local FM = Load({ cost = 10000, deposit = deposit })
        local L = Sell(FM, { { 20001, 30 } })
        local two, eight, day = L.lines[2], L.lines[8], L.lines[24]
        local want = 1
        local best = two.price and Brings(two, 10000, deposit / 4) or 0
        if eight.price and Brings(eight, 10000, deposit) >= best then want, best = 2, Brings(eight, 10000, deposit) end
        if day.price and Brings(day, 10000, 3 * deposit) >= best then want = 3 end
        H.eq(L.duration, want, "a deposit of " .. deposit)
        seen[want] = true
    end
    H.same(seen, { true, true, true }, "each length comes out")
end)

H.test("selling: Selling tab length lists for that one, at the price of its line", function()
    -- 6 buyers a day: the two units at 1g stand before a dearer price for the half buyer of 2 hours, not for the two of 8
    local FM = Load({ cost = 6000, deposit = 10, market = { perDay = 6, bought = 6, answers = 1, usual = 14000 } })
    local ladder = { { 10000, 2 }, { 13000, 9 }, { 15000, 30 } }
    local want = { ["2"] = 1, ["8"] = 2, ["24"] = 3 }
    local prices = {}
    for choice, duration in pairs(want) do
        FM.GetSettings().tableSellLength = choice
        local L = Sell(FM, ladder)
        H.same({ L.duration, L.set, L.listAt }, { duration, true, L.lines[FM.LISTING_LENGTHS[duration]].price }, choice .. "h")
        prices[duration] = L.listAt
    end
    H.same(prices, { 9999, 12999, 12999 }, "a price of its own for 2 hours")
    FM.GetSettings().tableSellLength = "auto"
    local L = Sell(FM, ladder)
    for d, price in pairs(prices) do H.eq(FM.SellPriceFor(L, d), price, "the bar's price for that length") end
end)

H.test("selling: never under Sell at least, never one copper under an auction of yours (FRV-912)", function()
    local FM = Load({ cost = 9500, deposit = 60 })
    for _, own in ipairs({ 0, 9000, 10000, 12000, 15000, 20000, 25000 }) do
        for _, others in ipairs({ {}, { { 9999, 1 } }, { { 12000, 1 } }, { { 15000, 2 }, { 16000, 1 } }, { { 26000, 1 } } }) do
            local mine = own > 0 and own or nil
            local L = Sell(FM, others, { own = mine, listed = mine and 1 or 0 })
            for _, hours in ipairs(FM.LISTING_LENGTHS) do
                local price = L.lines[hours].price
                local what = "yours at " .. own .. ", others from " .. tostring(others[1] and others[1][1]) .. ", " .. hours .. "h: " .. tostring(price)
                H.eq(price == nil or price >= 10000, true, "Sell at least: " .. what)
                H.eq(price ~= own - 1, true, "not a copper under yours: " .. what)
                if mine and own >= 10000 and not (others[1] and others[1][1] < own) then
                    H.eq(price == nil or price >= own, true, "nobody is cheaper than you: " .. what)
                end
            end
        end
    end
    -- another seller at your price is not cheaper: beside it, never under it
    H.eq(Sell(FM, { { 15000, 1 } }, { own = 15000 }).listAt >= 15000, true, "at your price")
    H.eq(Sell(FM, { { 14999, 30 } }, { own = 15000 }).listAt, 14998, "a copper cheaper than you is")
end)

H.test("selling: where the rule names no price, 1c under the cheapest of others with the reason that is true of it (FRV-1313)", function()
    -- { price, where it comes from, why, the rule's own word, length }
    local function At(o, ladder, more)
        local L = Sell(Load(o), ladder, more)
        return { L.listAt, L.src, L.why or "the rule's", L.rule or "none", L.duration }
    end
    local OTHERS = { { 20000, 30 } }
    H.same(At({ cost = 25000, deposit = 60 }, OTHERS), { 19999, "ah", "cost", "pays", 2 }, "the market is under its cost")
    H.same(At({ vendor = 19500, deposit = 60 }, OTHERS), { 19999, "ah", "vendor", "pays", 2 }, "a vendor pays 1g 95s, the AH 1g 90s after its cut")
    H.same(At({ cost = 25000, vendor = 19500, disenchant = 30000, deposit = 60 }, OTHERS), { 19999, "ah", "cost", "pays", 2 }, "all three: the cost first")
    H.same(At({ cost = 10000, vendor = 19500, disenchant = 30000, deposit = 60 }, OTHERS), { 19999, "ah", "vendor", "pays", 2 }, "then the vendor")
    local slow = { perDay = 0.3, bought = 0.3, answers = 40 }
    H.same(At({ cost = 1000, deposit = 60, market = slow }, { { 20000, 1 } }, { units = 20 }), { 19999, "ah", "fair", "fair", 2 }, "20 units, a buyer every three days")
    -- Ironfeather Leggings, 31.12.2026: materials 43g 78s, disenchanting about 57g, 25 listed from 54g 62s
    H.same(At({ cost = 437800, disenchant = 570000, deposit = 60, market = { usual = 560000 } }, { { 546200, 25 } }),
        { 546199, "ah", "disenchant", "pays", 2 }, "it pays, disenchanting gives more")
    H.eq(At({ cost = 437800, deposit = 60, market = { usual = 560000 } }, { { 546200, 25 } })[3], "the rule's", "without it the rule has a price")
    -- every price has a gain, the lost deposits eat it
    H.same(At({ cost = 18990, deposit = 5000 }, OTHERS), { 19999, "ah", "pays", "pays", 2 }, "1s of profit against a deposit of 50s")
end)

H.test("selling: a marked item with more units near the cheapest price than buyers come has the stand-in too (FRV-1313)", function()
    -- 18 units within 2% of the cheapest and 9 buyers a day; it cost nothing
    local mark = { hours = 2, weight = 1 }
    local FM = Load({ deposit = 60, market = { perDay = 9, bought = 9, mark = mark } })
    local L = Sell(FM, { { 20000, 10 }, { 20200, 8 }, { 26000, 5 } })
    H.same({ L.listAt, L.src, L.why, L.mark }, { 19999, "ah", "mark", mark }, "said to be the mark")
    H.eq(Sell(Load({ deposit = 60, market = { perDay = 9, bought = 9 } }), { { 20000, 10 }, { 20200, 8 } }).why, nil, "no mark: the rule's price")
    -- with buyers for all of them the mark is no reason, the low chance is
    L = Sell(Load({ deposit = 60, market = { perDay = 60, bought = 1, answers = 200, mark = mark } }), { { 20000, 18 } }, { units = 2000 })
    H.same({ L.listAt, L.why }, { 19999, "fair" }, "under 15%")
end)

H.test("selling: the stand-in is your own price while nobody is cheaper, the usual one with none listed, never under the least (FRV-1313)", function()
    local function At(ladder, own, market, stacks)
        local FM = Load({ cost = 90000, deposit = 60, market = market })
        FM.ItemStacks = function() return stacks or false end
        local L = Sell(FM, ladder, { own = own })
        return { L.listAt, L.src or "none", L.why }
    end
    H.same(At({ { 20000, 3 } }, 15000), { 15000, "own", "cost" }, "yours is the cheapest: its price")
    H.same(At({ { 20000, 3 } }, 20000), { 20000, "own", "cost" }, "another seller at your price is not cheaper")
    H.same(At({ { 20000, 3 } }, 20001), { 19999, "ah", "cost" }, "one a copper cheaper is")
    H.same(At({}, nil, { usual = 23000.4 }), { 23000, "usual", "cost" }, "none listed: the usual price")
    H.same(At({}, nil, { usual = 0, commodity = true, median = 700 }, true), { 700, "median", "cost" }, "a commodity's median")
    H.same(At({ { 100, 3 } }), { 100, "ah", "cost" }, "the 1s an auction must ask")
    H.same(At({ { 40, 3 } }), { 100, "none", "cost" }, "also over an older listing under it")
    H.same(At({ { 1, 3 } }, nil, { commodity = true, median = 5 }, true), { 1, "ah", "cost" }, "1c for a commodity")
    H.same(At({}, nil, { usual = 23000, upTo = 21000 }), { 21000, "none", "cost" }, "a first part without one: at most its last price")
end)

H.test("selling: whatever it cost, a vendor or disenchanting gives and the market asks, every length has a price (FRV-1313, random)", function()
    math.randomseed(1313)
    local R = math.random
    local function Maybe(share, v) if R() < share then return v end end
    local seen, stood = {}, 0
    local base = Load({ deposit = 1 })
    for n = 1, 1500 do
        local scale = 10 ^ (2 + R() * 4)
        local function Near(spread) return math.max(1, math.floor(scale * (1 + (R() * 2 - 1) * spread))) end
        local FM, commodity, ladder = base, R() < 0.4, {}
        for i = 1, R(0, 4) do ladder[i] = { Near(0.5), R(1, 40) } end
        table.sort(ladder, function(a, b) return a[1] < b[1] end)
        local cost, vendor, disenchant, own = Maybe(0.7, Near(0.9)), Maybe(0.6, Near(0.9)), Maybe(0.4, Near(0.9)), Maybe(0.3, Near(0.5))
        local deposit, usual = R() * scale * 0.2, Maybe(0.7, Near(0.5))
        FM.ItemStacks = function() return commodity end
        FM.VendorPays = function() return vendor end
        FM.HeldCost = function()
            local gives = disenchant and disenchant > (vendor or 0) and disenchant or nil
            local least = math.max(cost or 0, vendor or 0, gives or 0)
            return { costUnit = cost, disenchant = gives, vendorPays = vendor, floor = least > 0 and least / 0.95 or nil }
        end
        FM.Deposit = function(_, units, length) return units * deposit * ({ 0.25, 1, 3 })[length] end
        local market = { key = KEY, commodity = commodity, listed = R(0, 5), listings = {}, perDay = Maybe(0.9, R() * 60), bought = R() * 60,
            answers = R() * 60, usual = not commodity and usual or nil, median = commodity and usual or nil,
            mark = not commodity and Maybe(0.4, { hours = 2, weight = R() }) or nil }
        FM.ConfidenceMarket = function(_, now, view)
            market.now, market.known, market.ladder = now, view.ladder, view.ladder
            return market
        end
        FM.GetSettings().tableSellLength = ({ "auto", "2", "8", "24" })[R(4)]
        local L = Sell(FM, ladder, { units = R(1, 30), own = own })
        local what = "case " .. n
        if ladder[1] or usual then
            local least, cheapest = commodity and 1 or 100, ladder[1] and ladder[1][1]
            local short = {}
            for d, hours in ipairs(FM.LISTING_LENGTHS) do
                local price, why = FM.SellPriceFor(L, d)
                local line = L.lines[hours]
                H.eq(type(price), "number", what .. ": a price")
                if line.price then
                    H.same({ price, why }, { line.price, nil }, what .. ": the rule's as it is")
                else
                    H.eq(price >= math.min(least, own or least), true, what .. ": what an auction may ask")
                    H.eq(own == nil or (cheapest and cheapest < own) or price == own, true, what .. ": yours is not undercut")
                    if cheapest and not (own and own <= cheapest) then H.eq(price, math.max(least, cheapest - 1), what .. ": 1c under others") end
                    short[#short + 1] = price
                    H.eq(price, short[1], what .. ": the same for every length")
                    local net = price * 0.95
                    local want = cost and net < cost - 1e-6 and "cost" or vendor and net < vendor and "vendor"
                        or disenchant and disenchant > (vendor or 0) and net < disenchant - 1e-6 and "disenchant"
                    if want then H.eq(why, want, what .. ": the first that is true") end
                    seen[why], stood = true, stood + 1
                end
            end
            H.same({ L.listAt, L.why }, { FM.SellPriceFor(L, L.duration) }, what .. ": List at is its Length's")
            H.eq((L.why == nil) == (L.rule == nil), true, what .. ": the rule's word stays beside it")
        end
    end
    H.eq(stood > 300, true, "(" .. stood .. " lengths without a price of the rule)")
    H.same(seen, { cost = true, vendor = true, disenchant = true, mark = true, fair = true, pays = true }, "every reason came up")
end)

H.test("selling: a repost counts without the units it takes the place of", function()
    local FM = Load({ cost = 5000, deposit = 60, market = { listed = 6 } })
    H.same({ Sell(FM, { { 20000, 1 } }).lines[8].i.listed, Sell(FM, { { 20000, 1 } }, { less = 5 }).lines[8].i.listed,
        Sell(FM, { { 20000, 1 } }, { less = 9 }).lines[8].i.listed, Sell(FM, { { 20000, 1 } }, { listed = 2 }).lines[8].i.listed },
        { 6, 1, 0, 2 }, "the units of yours it counts")
end)

H.test("selling: nothing known of the price: your auction's, a variant's estimate, the last one seen; Sell at least at the least", function()
    local FM = Load({ cost = 950, deposit = 60, market = { usual = 0 } })
    FM.LastPrice = function() return 7000 end
    local function At(o)
        local L = Sell(FM, {}, o)
        return { L.listAt, L.src, L.duration, L.lines and "lines" or "none" }
    end
    H.same(At({ own = 8000, guess = 5000 }), { 8000, "own", 2, "none" }, "yours")
    H.same(At({ guess = 5000 }), { 5000, "est", 2, "none" }, "the estimate")
    H.same(At(), { 7000, "last", 2, "none" }, "the last price")
    H.same(At({ guess = 400 }), { 1000, "est", 2, "none" }, "an estimate under it: still marked as one")
    FM.LastPrice = function() return 300 end
    H.same(At(), { 1000, "floor", 2, "none" }, "Sell at least")
    FM.LastPrice = function() end
    H.same(At(), { nil, nil, 2, "none" }, "never seen: the player types one")
end)
