-- ForeverFreeMarket trade/calc/SellShare.lua FM.SellShare and FM.SellShareText: the share of one 8h listing that sells (FRV-441, as
-- FRV-371 measured it on his own listings).
-- Rules:
--   * the load = (the units of the listing + your units of the item already listed) / the buyers of 8h (a day's / 3)
--   * an item: min(0.95, 0.90 / (1 + load / 2.5) x min(1.25, (usual / price)^2)); no usual price: the last factor is
--     1; no buyers known (nil or 0 a day): 0.50
--   * a commodity: 0.90 while the load is up to 0.05, else 0.40; no buyers known: 0.40; no price factor
--   * the pick tooltip's Sells line says where the share comes from: "58% of one listing (22 units for 30 buyers in 8h,
--     listed 12% over its usual price)"; a part that does not apply is left out; "50% of one listing (its buyers are
--     not known yet)"
--   * an item's own listings correct its share (FRV-444, FM.OwnShareCorrection in trade/Listings.lua): + the sum of
--     (the share of a batch that sold - the share counted at its post) / (n + 8) over its last 10 batches (R.batches)
--     that carry a counted share, a 2h batch's (FRV-829) against that share x 0.8, what 2 hours sell of an 8h listing
--     (FM.LengthShare); the result within 3% and 95% (a rule's share under 3% is not raised); a commodity is
--     never corrected; the Sells line names it from 2 points on: "...; your last 7 listings of it sold better than
--     that: +5%)"
--   * tests/fixtures/sell_share_cases.txt holds FM.SellShare and its port in tools/fm_analyze.py (sell_share, FRV-445) to
--     the same shares
-- Until 1.123 Picks counted a flat 75% of an item's listing and 40% of a commodity's.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua" }

local function Load()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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

---------------------------------------------------------------- the item's own listings (FRV-444)

local OWN_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua" }
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH

-- The AddOn with a realm bucket whose R.batches["900"] holds `batches` = { { units, sold, counted share in percent or
-- nil, 2 for a 2h batch }, ... }, oldest first, 10 hours apart
local function LoadOwn(batches)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", OWN_FILES)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.InitializeSavedData()
    local r = FM.R()
    local lines = {}
    for i, b in ipairs(batches or {}) do
        lines[i] = table.concat({ FM.Enc(NOW_MINUTES - (#batches - i + 1) * 600), FM.Enc(b[1]), FM.Enc(b[2]),
            b[3] and FM.Enc(b[3]) or "", b[4] and FM.Enc(b[4]) or nil }, ",")
    end
    if #lines > 0 then r.batches["900"] = table.concat(lines, ";") end
    return FM, r
end

-- n batches of 10 units that sold `sold` of them against a counted share of `q` percent
local function Same(n, sold, q)
    local out = {}
    for i = 1, n do out[i] = { 10, sold, q } end
    return out
end

-- An item's share for 5 units to 30 buyers a day (a load of 0.5) at its usual price: the rule's 75%
local function ItemShare(FM, key)
    return FM.SellShare(5, 0, PER_DAY, false, 1000, 1000, key)
end

H.test("own listings: without batches an item's share is the rule's", function()
    local FM = LoadOwn()
    local q, info = ItemShare(FM, "900")
    H.eq(R2(q), 0.75, "the rule's share")
    H.same({ info.rule, info.own, info.ownDiff }, { q }, "no correction")
    H.eq(FM.OwnShareCorrection("900"), nil, "nothing to correct by")
end)

H.test("own listings: 2 batches that sold out against 60% add 8 points, 10 that sold nothing take 33", function()
    local FM = LoadOwn(Same(2, 10, 60))
    local diff, batches = FM.OwnShareCorrection("900")
    H.same({ R2(diff), batches }, { 0.08, 2 }, "(2 x 0.40) / (2 + 8)")
    local q, info = ItemShare(FM, "900")
    H.eq(R2(q), 0.83, "75% + 8")
    H.same({ R2(info.rule), info.own, R2(info.ownDiff) }, { 0.75, 2, 0.08 }, "how it came about")
    FM = LoadOwn(Same(10, 0, 60))
    diff, batches = FM.OwnShareCorrection("900")
    H.same({ R2(diff), batches }, { -0.33, 10 }, "(10 x -0.60) / (10 + 8)")
    H.eq(R2((ItemShare(FM, "900"))), 0.42, "75% - 33")
end)

H.test("own listings: a 2h batch is held to the share counted for 2 hours, 0.8 of the 8h one (FRV-829)", function()
    local function R3(x) return math.floor(x * 1000 + 0.5) / 1000 end
    local FM
    local function Correction()
        local diff, n = FM.OwnShareCorrection("900")
        return { R3(diff), n }
    end
    -- a counted 75%: 60% of a 2h listing. 6 of 10 sold is what was counted, as 75 of 100 is for an 8h one
    FM = LoadOwn({ { 10, 6, 75, 2 }, { 20, 12, 75, 2 } })
    H.same(Correction(), { 0, 2 }, "2h only, sold as counted: nothing to learn")
    FM = LoadOwn({ { 100, 75, 75 }, { 10, 6, 75, 2 } })
    H.same(Correction(), { 0, 2 }, "both, each sold as counted")
    FM = LoadOwn({ { 10, 6, 75 }, { 10, 6, 75 } })
    H.same(Correction(), { -0.03, 2 }, "the same sales of 8h listings are 15 points under: (2 x -0.15) / 10")
    -- 2h only: sold out against 60%, twice
    FM = LoadOwn({ { 10, 10, 75, 2 }, { 10, 10, 75, 2 } })
    H.same(Correction(), { 0.08, 2 }, "(2 x 0.40) / 10")
    H.eq(R2((ItemShare(FM, "900"))), 0.83, "the 8h share 75% + 8")
    -- both: an 8h batch that sold out (+0.25), a 2h one that sold nothing (-0.60)
    FM = LoadOwn({ { 10, 10, 75 }, { 10, 0, 75, 2 } })
    H.same(Correction(), { -0.035, 2 }, "(0.25 - 0.60) / 10")
    FM = LoadOwn({ { 10, 0, nil, 2 }, { 10, 10, 75, 2 } })
    H.same(Correction(), { 0.044, 1 }, "a 2h batch without a counted share is skipped: 0.40 / 9")
end)

H.test("sell share: what a 2h listing sells of an 8h one's share (FRV-829)", function()
    local FM = Load()
    H.eq(R2(FM.LengthShare(0.5, 8, false)), 0.5, "8h: the share itself")
    H.eq(R2(FM.LengthShare(0.5, 2, false)), 0.4, "2h, an item: 0.8 of it")
    H.eq(R2(FM.LengthShare(0.4, 2, true)), 0.3, "2h, a commodity: 0.75 of it")
end)

H.test("own listings: only the last 10 batches are read, and those without a counted share are skipped", function()
    -- an 11th, older batch that sold out against a counted 0% would move it up
    local batches = Same(10, 0, 60)
    table.insert(batches, 1, { 10, 10, 0 })
    local FM = LoadOwn(batches)
    local diff, n = FM.OwnShareCorrection("900")
    H.same({ R2(diff), n }, { -0.33, 10 }, "the 11th is not read")
    -- 2 batches with a share among 3 of the fill (none counted)
    FM = LoadOwn({ { 10, 0, nil }, { 10, 10, 60 }, { 10, 0, nil }, { 10, 10, 60 }, { 10, 0, nil } })
    diff, n = FM.OwnShareCorrection("900")
    H.same({ R2(diff), n }, { 0.08, 2 }, "the 2 with a counted share")
    FM = LoadOwn({ { 10, 0, nil }, { 10, 5, nil } })
    H.eq(FM.OwnShareCorrection("900"), nil, "none with a counted share: no correction")
end)

H.test("own listings: the corrected share stays within 3% and 95%; a commodity is never corrected", function()
    local FM = LoadOwn(Same(2, 10, 60))
    -- load 0 at 80% of usual: the rule's 95% + 8 points
    H.eq((FM.SellShare(0, 0, PER_DAY, false, 800, 1000, "900")), 0.95, "at most 95%")
    FM = LoadOwn(Same(10, 0, 60))
    -- 60 units for 10 buyers of 8h (a load of 6): the rule's 26% - 33 points
    H.eq((FM.SellShare(60, 0, PER_DAY, false, 1000, 1000, "900")), 0.03, "at least 3%")
    -- 500 units (a load of 50): the rule's 4% - 33 points
    H.eq(R2((FM.SellShare(500, 0, PER_DAY, false, 1000, 1000, "900"))), 0.03, "4% down to 3%")
    -- 1,000 units (a load of 100): the rule's 2.2% is not raised to 3%
    local rule = FM.SellShare(1000, 0, PER_DAY, false, 1000, 1000)
    H.eq((FM.SellShare(1000, 0, PER_DAY, false, 1000, 1000, "900")), rule, "a rule's share under 3% stays")
    -- a commodity: 3,000 buyers a day, 1,000 in 8h
    H.eq((FM.SellShare(50, 0, 3000, true, 1000, 1000, "900")), 0.90, "a commodity's small lot")
    H.eq((FM.SellShare(60, 0, 3000, true, 1000, 1000, "900")), 0.40, "a commodity's larger one")
    H.eq((FM.SellShare(10, 0, nil, true, 1000, 1000, "900")), 0.40, "a commodity without buyers")
    -- an item without buyers known is corrected like any item's
    H.eq(R2((FM.SellShare(10, 0, nil, false, 1000, 1000, "900"))), 0.17, "50% - 33 points")
end)

H.test("own listings: the Sells line names the correction from 2 points on", function()
    local function Text(batches, n, perDay)
        local FM = LoadOwn(batches)
        return FM.SellShareText(FM.SellShare(n or 5, 0, perDay == nil and PER_DAY or perDay, false, 1000, 1000, "900"))
    end
    H.eq(Text(Same(2, 10, 60)), "83% of one listing (5 units for 10 buyers in 8h, listed at its usual price; your last 2 "
        .. "listings of it sold better than that: +8%)", "better")
    H.eq(Text(Same(10, 0, 60)), "42% of one listing (5 units for 10 buyers in 8h, listed at its usual price; your last 10 "
        .. "listings of it sold worse than that: -33%)", "worse")
    -- one batch that sold out against 60%: 0.40 / 9
    H.eq(Text(Same(1, 10, 60)), "79% of one listing (5 units for 10 buyers in 8h, listed at its usual price; your last "
        .. "listing of it sold better than that: +4%)", "one listing")
    -- one batch that sold 7 of 10 against 60%: 0.10 / 9, a point
    H.eq(Text(Same(1, 7, 60)), "76% of one listing (5 units for 10 buyers in 8h, listed at its usual price)",
        "under 2 points: not named")
    H.eq(Text(Same(2, 10, 60), 5, false), "58% of one listing (its buyers are not known yet; your last 2 listings of it "
        .. "sold better than that: +8%)", "no buyers")
end)

---------------------------------------------------------------- the port of tools/fm_analyze.py (FRV-445)

-- The shared cases of tests/fixtures/sell_share_cases.txt: FM.SellShare gives each case's share, as sell_share in
-- tools/fm_analyze.py must (tests/tools/test_sell_share.py)
local function ShareCases(path)
    local out = {}
    for line in io.lines(path) do
        local text = line:gsub("#.*$", "")
        local name = text:match("^%s*case%s+(%S+)")
        if name then
            local case = { name = name }
            for k, v in text:gmatch("(%w+)=(%S+)") do
                if v == "none" then case[k] = nil else case[k] = tonumber(v) end
            end
            out[#out + 1] = case
        end
    end
    return out
end

H.test("sell share: the cases shared with the port of tools/fm_analyze.py", function()
    local FM = Load()
    local cases = ShareCases("tests/fixtures/sell_share_cases.txt")
    H.eq(#cases >= 20, true, "the cases are read")
    for _, c in ipairs(cases) do
        local q = FM.SellShare(c.n, c.listed, c.perDay, c.commodity == 1, c.price, c.usual)
        H.eq(math.abs(q - c.share) < 5e-7, true, c.name .. ": " .. string.format("%.6f", q) .. ", the file says "
            .. string.format("%.6f", c.share))
    end
end)
