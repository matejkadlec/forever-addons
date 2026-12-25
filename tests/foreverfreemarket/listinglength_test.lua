-- ForeverFreeMarket trade/calc/SellShare.lua FM.ListingLength: how long a listing runs, 2 or 8 hours (FRV-828, measured in FRV-803), and
-- Min. price's lost deposit of that length (AddDeposit). The Sell tab's use of it: sell_test.lua; the Profit tab's
-- Expected result: expected_test.lua.
-- Rules:
--   * per unit E(L) = q(L) x m - (1 - q(L)) x d(L); the larger wins, as much from both: 8h. m = the price after the 5% cut
--     less the unit's cost (not known: its vendor price), d(L) = the deposit of the length, q(8h) = FM.SellShare, q(2h) =
--     0.8 x q(8h) of an item sold per auction, 0.75 x q(8h) of a commodity
--   * with d(2h) = d(8h) / 4 an item goes up for 2h while m is under d(8h) x (0.75 - 0.8 q) / (0.2 q): 14.75 deposits at a
--     share of 20%, 5.4 (5.375) at 40%, 2.25 at 60%, 0.17 (0.1667) at 90%; a commodity under (0.75 - 0.8125 q) / (0.25 q)
--   * no price, no buyers known (and no listings of yours that tell the share) or no deposit: 8h
--   * 24h never comes out

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/sources/",
    "trade/calc/", "trade/Crafters.lua" }
local KEY = "2300"
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH

-- The AddOn with a deposit of 10c / 40c / 120c a unit and a share the test sets
local function Load(share)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.Deposit = function(_, n, duration) return n * ({ 10, 40, 120 })[duration] end
    FM.VendorPays = function() return 200 end
    if share then FM.SellShare = function() return share, {} end end
    return FM, env
end

-- A listing whose margin is m: 1g after the cut is 95s
local function At(m, commodity)
    return { n = 1, price = 10000, cost = 9500 - m, commodity = commodity }
end

H.test("listing length: 2h while the margin is under the share's number of 8h deposits, an item sold per auction", function()
    for _, case in ipairs({ { 0.2, 14.75 }, { 0.4, 5.375 }, { 0.6, 2.25 }, { 0.9, 0.03 / 0.18 } }) do
        local q, factor = case[1], case[2]
        local FM = Load(q)
        local what = q * 100 .. "% sells"
        H.eq((FM.ListingLength(KEY, At(40 * factor - 0.5))), 1, what .. ": a margin just under it, 2h")
        H.eq((FM.ListingLength(KEY, At(40 * factor + 0.5))), 2, what .. ": just over it, 8h")
        local _, why = FM.ListingLength(KEY, At(100))
        H.eq(math.abs(why.factor - factor) < 1e-6, true, what .. ": " .. why.factor .. " deposits")
        H.same({ why.margin, why.d8, why.share, why.vendor }, { 100, 40, q, nil }, what .. ": what it was worked out from")
    end
end)

H.test("listing length: a commodity by its own part of the first 2 hours", function()
    for _, case in ipairs({ { 0.4, 4.25 }, { 0.9, (0.75 - 0.8125 * 0.9) / 0.225 } }) do
        local q, factor = case[1], case[2]
        local FM = Load(q)
        H.eq((FM.ListingLength(KEY, At(40 * factor - 0.5, true))), 1, q * 100 .. "%: just under " .. factor .. " deposits, 2h")
        H.eq((FM.ListingLength(KEY, At(40 * factor + 0.5, true))), 2, q * 100 .. "%: just over, 8h")
    end
end)

H.test("listing length: as much from both is 8h; a sale that loses gold is 2h; a listing that all but surely sells 8h", function()
    -- 1c for either length (an item of a few copper): no 2h deposit saves anything, and a sale loses nothing or gains
    local FM = Load(0.5)
    FM.Deposit = function(_, n) return n end
    H.eq((FM.ListingLength(KEY, At(-1))), 2, "E(2h) = E(8h): 8h")
    H.eq((FM.ListingLength(KEY, At(5))), 2, "any gain at the same deposit: 8h")
    FM = Load(0.4)
    H.eq((FM.ListingLength(KEY, At(-500))), 1, "listed under its cost: 2h")
    FM = Load(0.95)
    H.eq((FM.ListingLength(KEY, At(0))), 2, "95% sells: 8h also without a margin")
end)

H.test("listing length: a unit without a known cost counts its vendor price; a looted one's cost of 0 is known", function()
    local FM = Load(0.4) -- 2h under 2s 15c
    local duration, why = FM.ListingLength(KEY, { n = 1, price = 400 })
    H.same({ duration, why.margin, why.vendor }, { 1, 180, true }, "3s 80c after the cut less the vendor's 2s: 1s 80c")
    duration, why = FM.ListingLength(KEY, { n = 1, price = 400, cost = 0 })
    H.same({ duration, why.margin, why.vendor }, { 2, 380, nil }, "at no cost: 3s 80c")
end)

H.test("listing length: without a price, buyers or a deposit 8h; your own listings tell the share too", function()
    local FM = Load()
    local function Missing(o)
        local duration, why = FM.ListingLength(KEY, o)
        return { duration, why.missing }
    end
    H.same(Missing({ n = 1, cost = 1, perDay = 9 }), { 2, "price" }, "no price")
    H.same(Missing({ n = 0, price = 100, perDay = 9 }), { 2, "price" }, "no units")
    H.same(Missing({ n = 1, price = 100, cost = 90 }), { 2, "share" }, "no buyers known")
    H.same(Missing({ n = 1, price = 100, cost = 90, perDay = 0 }), { 2, "share" }, "none a day")
    H.eq((FM.ListingLength(KEY, { n = 1, price = 100, cost = 90, perDay = 9 })), 1, "buyers: the rule")
    FM.OwnShareCorrection = function() return -0.2, 6 end
    H.eq((FM.ListingLength(KEY, { n = 1, price = 100, cost = 90 })), 1, "no buyers, six listings of yours: the rule")
    FM.Deposit = function() return nil end
    H.same(Missing({ n = 1, price = 100, cost = 90, perDay = 9 }), { 2, "deposit" }, "the vendor price is not known")
    H.eq((FM.SellDuration(KEY)), 2, "no listing asked about: 8h")
end)

H.test("listing length: 24h never comes out", function()
    local FM = Load()
    local seen = {}
    for _, perDay in ipairs({ 0, 0.5, 3, 30, 3000 }) do
        for _, price in ipairs({ 1, 50, 215, 1000, 1000000 }) do
            for _, n in ipairs({ 1, 20, 200 }) do
                for _, commodity in ipairs({ true, false }) do
                    seen[(FM.ListingLength(KEY, { n = n, price = price, perDay = perDay, commodity = commodity, usual = 500 }))] = true
                end
            end
        end
    end
    H.same(seen, { true, true }, "2h and 8h alone")
end)

H.test("listing length: the words of the tooltips", function()
    local FM = Load(0.4)
    local function Why(o)
        local duration, why = FM.ListingLength(KEY, o)
        return duration .. ": " .. FM.LengthWhy(duration, why):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end
    H.eq(Why(At(120)), "1: the margin of 1s 20c is under 5.4 x the 8h deposit of 40c", "2h")
    H.eq(Why(At(300)), "2: the margin of 3s 0c is at least 5.4 x the 8h deposit of 40c", "8h")
    H.eq(Why({ n = 1, price = 400 }), "1: the margin of 1s 80c over the vendor's price is under 5.4 x the 8h deposit of 40c", "no known cost")
    H.eq(Why(At(-120)), "1: a sale at this price loses 1s 20c", "under its cost")
    H.eq(Why({ n = 1 }), "2: no price to list at is known", "no price")
    FM.Deposit = function(_, n, duration) return n * ({ 0.05, 0.2, 0.6 })[duration] end
    H.eq(Why(At(0)), "1: the margin of 0c is under 5.4 x the 8h deposit of under 1c", "a commodity of 1c")
    FM = Load(0.9)
    H.eq(Why(At(100)), "2: the margin of 1s 0c is at least 0.17 x the 8h deposit of 40c", "two decimals under 1")
    FM = Load(0.95)
    H.eq(Why(At(100)), "2: 95% of a listing sells, a lost deposit is rare", "no number of deposits")
    FM.SellShare = function() return 0.5, { noBuyers = true } end
    H.eq(Why(At(100)), "2: its buyers are not known yet", "no buyers")
    FM = Load(0.5)
    FM.Deposit = function() return nil end
    H.eq(Why(At(100)), "2: its deposit is not known yet", "no deposit")
    -- 1c for either length, the least an auction pays: whatever share sells
    for _, share in ipairs({ 0.2, 0.95 }) do
        FM = Load(share)
        FM.Deposit = function(_, n) return n end
        H.eq(Why(At(100)), "2: 2h and 8h cost the same deposit", "the least for both, " .. share)
        H.eq(Why(At(-100)), "1: a sale at this price loses 1s 0c", "under its cost, " .. share)
    end
end)

---------------------------------------------------------------- Min. price

-- A pass with one craft of 11s of materials, listed at 50s with 800 buyers a day; stack = how many of it stack, d8 = the
-- 8h deposit of a unit. The craft's row
local function CraftRow(stack, d8, sold)
    local FM, env = Load()
    FM.GetSettings().tablePicksDynamic = false
    FM.VendorUnit = function() return nil end
    FM.dataVersion = 0
    FM.Deposit = function(_, n, duration) return n * d8 * ({ 0.25, 1, 3 })[duration] end
    env.C_Item = { GetItemMaxStackSizeByID = function() return stack end }
    local r = FM.R()
    local function Record(minutesAgo, price, bought)
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - minutesAgo)
        f[2], f[3], f[9], f[10], f[11], f[22] = B(price), B(50), B(360), B(bought), B(3), B(bought)
        return table.concat(f, ",")
    end
    local hide, thing = {}, {}
    for i = 3, 0, -1 do
        hide[#hide + 1] = Record(i * 360, 110, 200)
        if sold then thing[#thing + 1] = Record(i * 360, 5000, sold) end
    end
    r.items["783"] = { d = table.concat(hide, ";") }
    if sold then r.items[KEY] = { d = table.concat(thing, ";") } end
    local craft = { key = KEY, learned = true, makes = 1, reagents = { { key = "783", n = 10 } }, recipe = "Thing", prof = "lw",
        profName = "Leatherworking" }
    FM.BuildSources = function() return { crafts = { craft }, byKey = {}, later = {}, vendors = {} } end
    FM.RunSliced = function(list, _, fn, done)
        for i, v in ipairs(list) do fn(v, i) end
        if done then done() end
    end
    FM.SuffixUnknown = function() return false end
    r.last = { t = env.clock, fp = { ["783"] = ":" .. B(500) .. ":" .. B(500 * 110) .. ":3", [KEY] = ":1:" .. B(5000) .. ":3" } }
    FM.RequestPass("refresh")
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through")
    return FM.trade.crafts[1], FM
end

local function Near(a, b, what)
    H.eq(type(a) == "number" and math.abs(a - b) < 0.01, true, string.format("%s: %s against %s", what, tostring(a), tostring(b)))
end

H.test("listing length: Min. price holds the lost deposit of the length the rule gives a stack at List at", function()
    -- a stack of 20 of a commodity against 266 buyers in 8h: 40% sells, 2h under 4.25 deposits. The margin: 49s 99c after
    -- the cut less 11s, 36s 49c
    local margin = 4999 * 0.95 - 1100
    local row = CraftRow(20, margin / 4.25 + 5, 200)
    H.same({ row.sell, row.depHours }, { 4999, 2 }, "the margin just under 4.25 deposits: 2h")
    Near(row.depUnit, (margin / 4.25 + 5) / 4, "a unit's 2h deposit")
    Near(row.breakEven, (1100 + row.depUnit) / 0.95, "in today's break-even")
    Near(row.depWhy.margin, margin, "the margin over the row's cost")
    row = CraftRow(20, margin / 4.25 - 5, 200)
    H.eq(row.depHours, 8, "just over: 8h")
    Near(row.depUnit, margin / 4.25 - 5, "a unit's 8h deposit")
    -- sold per auction, one unit: nearly all of it sells
    row = CraftRow(1, 900, 200)
    H.eq(row.depHours, 8, "one auction of an item many buy: 8h")
    -- no buyers known: until 1.215 the 24h deposit
    row = CraftRow(20, 5000, nil)
    H.same({ row.depHours, row.depWhy.missing }, { 8, "share" }, "nothing measured: 8h")
    Near(row.depUnit, 5000, "its deposit")
end)
