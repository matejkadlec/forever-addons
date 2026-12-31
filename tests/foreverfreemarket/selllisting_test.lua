-- ForeverFreeMarket trade/calc/SellShare.lua: what Selling lists units of an item at and how long (FM.SellListing, FRV-1024),
-- over the price rule of trade/Confidence.lua (confidenceprice_test.lua).
-- Rules:
--   * Length: the longest of 2, 8 and 24 hours that is not expected to bring less than a shorter one: 2h when the chance 8h
--     adds earns less than the deposit it adds, 24h only when it brings at least what 8h does; or the setting's one length
--   * List at is the price of that length's line, so the setting's length can have another price than the rule's, or none
--   * never under "Sell at least" and never one copper under an auction of yours, also with another seller at your price
--   * no price ("fair" or "pays") leaves List at empty, with 8h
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
    FM.HeldCost = function() return { costUnit = o.cost, floor = o.cost and o.cost / 0.95 } end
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

H.test("selling: no price without a fair chance or a gain; a vendor's price is the least for what cost nothing", function()
    local L = Sell(Load({ cost = 25000, deposit = 60 }), { { 20000, 30 } })
    H.same({ L.listAt or "none", L.why, L.duration, L.src or "none" }, { "none", "pays", 2, "none" }, "the market is under its cost")
    local slow = Load({ cost = 1000, deposit = 60, market = { perDay = 0.3, bought = 0.3, answers = 40 } })
    L = Sell(slow, { { 20000, 1 } }, { units = 20 })
    H.same({ L.listAt or "none", L.why }, { "none", "fair" }, "20 units, a buyer every three days")
    L = Sell(Load({ vendor = 19500, deposit = 60 }), { { 20000, 30 } })
    H.same({ L.listAt or "none", L.why }, { "none", "pays" }, "a vendor pays 1g 95s, the AH 1g 90s after its cut")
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
