-- ForeverMarket trade/Calc.lua FM.SellShare and FM.SellShareText: the share of one 8h listing that sells (FRV-441, as
-- FRV-371 measured it on his own listings).
-- Rules:
--   * the load = (the units of the listing + your units of the item already listed) / the buyers of 8h (a day's / 3)
--   * an item: min(0.95, 0.90 / (1 + load / 2.5) x min(1.25, (usual / price)^2)); no usual price: the last factor is
--     1; no buyers known (nil or 0 a day): 0.50
--   * a commodity: 0.90 while the load is up to 0.05, else 0.40; no buyers known: 0.40; no price factor
--   * the pick tooltip's Sells line says where the share comes from: "58% of one listing (22 units for 30 buyers in 8h,
--     listed 12% over its usual price)"; a part that does not apply is left out; "50% of one listing (its buyers are
--     not known yet)"
-- Until 1.123 Picks counted a flat 75% of an item's listing and 40% of a commodity's.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Calc.lua" }

local function Load()
    local FM = H.LoadAddon("addons/ForeverMarket", FILES)
    return FM
end

-- A share rounded to two places, as the ticket gives them
local function R2(q)
    return math.floor(q * 100 + 0.5) / 100
end

-- 30 buyers a day: 10 in 8h, so n units are a load of n / 10
local PER_DAY = 30

H.test("sell share: an item's share falls with its load and with its price over the usual price", function()
    local FM = Load()
    local function Item(load, price, usual)
        return R2((FM.SellShare(load * 10, 0, PER_DAY, false, price, usual)))
    end
    H.eq(Item(0.5, 1000, 1000), 0.75, "load 0.5 at the usual price")
    H.eq(Item(1, 1000, 1000), 0.64, "load 1")
    H.eq(Item(2, 1000, 1000), 0.50, "load 2")
    H.eq(Item(5, 1000, 1000), 0.30, "load 5")
    H.eq(Item(0.5, 1200, 1000), 0.52, "load 0.5 at 120% of usual")
    H.eq(Item(0.5, 850, 1000), 0.94, "load 0.5 at 85% of usual: the price factor at most 1.25")
    H.eq(Item(0, 800, 1000), 0.95, "load 0 at 80% of usual: at most 95%")
    H.eq(Item(1, 1000, nil), 0.64, "no usual price, load 1: no price factor")
    H.eq(R2((FM.SellShare(5, 0, nil, false, 1000, 1000))), 0.50, "no buyers known")
    H.eq(R2((FM.SellShare(5, 0, 0, false, 1000, 1000))), 0.50, "no buyers a day")
end)

H.test("sell share: your units already listed count in the load", function()
    local FM = Load()
    -- 5 units and your 5 listed for 10 buyers of 8h: a load of 1, as 10 units alone
    local q, info = FM.SellShare(5, 5, PER_DAY, false, 1000, 1000)
    H.eq(R2(q), 0.64, "load 1")
    H.same({ info.units, info.listed, info.b8, info.load }, { 10, 5, 10, 1 }, "how it came about")
    H.eq(q, (FM.SellShare(10, 0, PER_DAY, false, 1000, 1000)), "the same share as 10 units alone")
end)

H.test("sell share: a commodity's small lot sells 90%, a larger one 40%, never by its price", function()
    local FM = Load()
    -- 3,000 buyers a day: 1,000 in 8h
    H.eq((FM.SellShare(50, 0, 3000, true, 1000, 1000)), 0.90, "load 0.05")
    H.eq((FM.SellShare(60, 0, 3000, true, 1000, 1000)), 0.40, "load 0.06")
    H.eq((FM.SellShare(30, 20, 3000, true, 1000, 1000)), 0.90, "30 and your 20 listed: load 0.05")
    H.eq((FM.SellShare(10, 0, 3000, true, 2000, 1000)), 0.90, "twice its usual price: no price factor")
    H.eq((FM.SellShare(10, 0, nil, true, 1000, 1000)), 0.40, "no buyers known")
end)

H.test("sell share: the Sells line says where the share comes from", function()
    local FM = Load()
    local function Text(n, listed, perDay, commodity, price, usual)
        return FM.SellShareText(FM.SellShare(n, listed, perDay, commodity, price, usual))
    end
    -- 22 units for 30 buyers of 8h (90 a day), 12% over the usual price
    H.eq(Text(22, 0, 90, false, 1120, 1000), "55% of one listing (22 units for 30 buyers in 8h, listed 12% over its usual price)",
        "units, buyers and the price")
    H.eq(Text(17, 5, 90, false, 900, 1000), "86% of one listing (17 units and your 5 already listed for 30 buyers in 8h, listed "
        .. "10% under its usual price)", "your units listed and a price under usual")
    H.eq(Text(1, 0, 90, false, 1000, 1000), "89% of one listing (1 unit for 30 buyers in 8h, listed at its usual price)",
        "one unit at its usual price")
    H.eq(Text(10, 0, 90, false, 1000, nil), "79% of one listing (10 units for 30 buyers in 8h)", "no usual price: no price part")
    H.eq(Text(10, 0, nil, false, 1000, 1000), "50% of one listing (its buyers are not known yet)", "no buyers")
    H.eq(Text(100, 0, 3000, true, 1000, 1000), "40% of one listing (100 units for 1,000 buyers in 8h)",
        "a commodity: no price part")
    H.eq(Text(10, 0, 1, false, 1000, 1000), "7% of one listing (10 units for under 1 buyer in 8h, listed at its usual price)",
        "under one buyer of 8h")
end)
