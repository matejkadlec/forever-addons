-- ForeverFreeMarket trade/calc/: the flip rule of the Flip tab and of Flip picks (FM.FlipRule, FRV-135; measured in
-- FRV-137, its Confluence page "ForeverFreeMarket Flip: the strategies and the rule (Underpriced, Dip), with the backtest").
-- Rules:
--   * three strategies: Underpriced (cheap units of others under a wall at 85%+ of the usual price, bought in whole price
--     levels when they fit one listing's buyers, listed now just under the cheapest listing that stays, at most 110% of
--     the usual price), Buy-out (FRV-279: the whole market at most 75% of usual, fresh, no flood, a steady price, and
--     every unit under the list price fits two listings: all bought, listed now under what stays) and Dip (the same
--     gates, no Buy-out: one batch of the cheapest units with the margin, a commodity's clean Dip two (FRV-853), listed
--     once the price is back at 95% of usual, behind at most 24 hours of buyers under its target, its chances from that
--     depth, a commodity's also from a slide before it and a price over 1g (FRV-852))
--   * what a flip earns (FM.FlipOutcome): the share of one listing that sells, the rest later at 85%; a Dip's listing
--     once the price is back by what such listings brought in the backtest (FLIP.BACK, FRV-341; a commodity's shallow
--     Dip by its own pair, FRV-375), else near the price now
--   * a flip never lists above a listing of others that stays on the AH after its buy (FRV-172): a thin level is bought
--     too when the margin of 20% after the cut holds, else the list price is just under it
--   * the usual price is the lower of the 72h robust price and the 7 days' price (8 until 1.139, FRV-487); the cases
--     of tests/fixtures/flip_cases.txt hold FM.FlipRule and the port of tools/fm_analyze.py (FRV-139) to the same
--     results
--   * the signals come from the item's records (FM.FlipSignals): the robust price of a record, the usual prices, the
--     units listed, the swing, a fresh price, the buyers (FM.Buyers, also Picks' Demand)
--   * a row's prices are old after 15 minutes (Underpriced, Buy-out) or an hour (Dip), counted from its snapshot or a
--     newer AH search of the item (FM.FlipStale): grey on the tab, no Flip pick
-- The prices are copper. Whether the client's ladders look like this is the in-game test's job.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua" }
local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/" }
local B = F.Base36
local NOW_MINUTES = 400000
local CUT = 0.05

local function Load(files)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    return FM, env
end

-- A copy of a case's signals (FM.FlipOf sets under on them)
local function Copy(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v end
    return out
end

H.test("flip rule: every case of the shared file (FRV-137's and the rule's lines)", function()
    local FM = Load()
    local cases = F.FlipCases("tests/fixtures/flip_cases.txt")
    H.eq(#cases >= 25, true, "the cases are read: " .. #cases)
    for _, case in ipairs(cases) do
        local f, why = FM.FlipRule(case.ladder, Copy(case.st), case.lim and Copy(case.lim) or nil)
        if case.none then
            H.eq(f and f.kind, nil, case.name .. ": no flip")
            H.eq(why, case.none, case.name .. ": the reason")
        else
            H.eq(f ~= nil, true, case.name .. ": a flip, not " .. tostring(why))
            for name, value in pairs(case.expect) do
                H.eq(f[name], value, case.name .. ": " .. name)
            end
        end
    end
end)

-- 1g 03s 99c, 1g 04s, 1g 05s 09c, 1g 10s 98c, 1g 30s 99c, 1g 35s, 1g 36s x2, 8g 20s 98c: 9 listed
local ELIXIR = { { 10399, 1 }, { 10400, 1 }, { 10509, 1 }, { 11098, 1 }, { 13099, 1 }, { 13500, 1 }, { 13600, 2 }, { 82098, 1 } }
-- 5g 88s x2, 5g 98s x2, 9g 29s x4: 8 listed; 110% of the usual price is the 8g 02s of the report
local LEGGINGS = { { 58800, 2 }, { 59800, 2 }, { 92900, 4 } }

local function St(usual, listed, extra)
    local st = { u72 = usual, buyers = 108, listed72 = listed, swing = 0.2, fresh = true, floor = 1 }
    for k, v in pairs(extra or {}) do st[k] = v end
    return st
end

H.test("flip rule: the two ladders of the report (2026-11-25) list above no listing that stays", function()
    local FM = Load()
    -- Recipe: Cleric's Elixir: no level is 20% under the next one, and the market is not under its usual price
    local f, why = FM.FlipRule(ELIXIR, St(13000, 9))
    H.same({ f, why }, { nil, "no cheap units under a wall" }, "Cleric's Elixir: no flip")
    -- Green Dragonscale Leggings: the four units up to 5g 98s are bought, none of them stays under the 8g 02s 01c
    f = FM.FlipRule(LEGGINGS, St(72910, 8, { floor = 100 }))
    H.same({ f.kind, f.units, f.top, f.sell, f.next }, { "under", 4, 59800, 80201, 92900 },
        "all four, listed at 110% of the usual price under the 9g 29s that stays")
end)

-- The cheapest listing of others left after a buy of `units`, and the units left priced under `price`
local function After(ladder, units, price)
    local skip, cheapest, under = units, nil, 0
    for _, level in ipairs(ladder) do
        local q = level[2]
        if skip >= q then
            skip = skip - q
        else
            q = q - skip
            skip = 0
            cheapest = cheapest or level[1]
            if level[1] < price then under = under + q end
        end
    end
    return cheapest, under
end

H.test("flip rule: on 2,000 generated ladders no flip listed now leaves a listing under its price, within its limits", function()
    local FM = Load()
    local seed = 7
    local function Rand(n)
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed % n
    end
    local flips, buyouts, dips = 0, 0, 0
    for _ = 1, 2000 do
        local ladder, price, listed = {}, 1000 + Rand(5000), 0
        for _ = 1, 1 + Rand(7) do
            local q = 1 + Rand(6)
            ladder[#ladder + 1] = { price, q }
            listed = listed + q
            price = price + 1 + Rand(3000)
        end
        local usual = 2000 + Rand(6000)
        local lim = Rand(3) == 0 and { maxUnits = 1 + Rand(6), maxCost = Rand(2) == 0 and 2000 + Rand(20000) or nil } or nil
        local buyers = 40 + Rand(100)
        local f = FM.FlipRule(ladder, St(usual, listed, { buyers = buyers }), lim)
        if f and (f.kind == "under" or f.kind == "buyout") then
            if f.kind == "under" then flips = flips + 1 else buyouts = buyouts + 1 end
            -- FRV-279: a Buy-out too leaves no unit of others under its list price
            local cheapest, under = After(ladder, f.units, f.sell)
            H.eq(under, 0, f.kind .. ": no unit of others left under the list price")
            H.eq(cheapest == nil or cheapest > f.sell, true, f.kind .. ": the cheapest listing that stays is above it")
            H.eq(f.top <= f.sell * (1 - CUT) / 1.2, true, f.kind .. ": the margin on the dearest unit bought")
            H.eq(f.sell <= math.floor(1.1 * usual), true, f.kind .. ": at most 110% of the usual price")
            H.eq(f.hours, 0, f.kind .. ": listed now")
            if f.kind == "buyout" then
                H.eq(f.units <= 2 * f.batch, true, "a Buy-out holds at most two listings")
                H.eq(f.sell <= math.floor(0.95 * usual) or f.wall ~= nil, true, "at most the target without a wall above")
            end
        elseif f then
            dips = dips + 1
            H.eq(f.top <= f.sell * (1 - CUT) / 1.2, true, "a dip's margin at its target")
            H.eq(f.sell, math.floor(0.95 * usual), "a dip lists at 95% of usual")
            H.eq(f.depthHours <= 24, true, "a Dip waits behind 24 hours of buyers at most")
            H.eq(math.abs(f.depthHours - f.depth / (buyers / 24)) < 1e-9, true, "its depth in hours of buyers")
        end
        if f and lim then
            H.eq(f.units <= lim.maxUnits and (not lim.maxCost or f.cost <= lim.maxCost), true, "within the limits")
        end
    end
    H.eq(flips > 50, true, "enough Underpriced flips to mean something: " .. flips)
    H.eq(buyouts > 50, true, "and Buy-outs: " .. buyouts)
    H.eq(dips > 10, true, "and dips: " .. dips)
end)

H.test("flip rule: on 2,000 generated thin markets only a Buy-out, of units at 40% of usual, 5g at most (FRV-336)", function()
    local FM = Load()
    local seed = 11
    local function Rand(n)
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed % n
    end
    local buyouts, why = 0, {}
    for _ = 1, 2000 do
        local usual = 2000 + Rand(200000)
        local ladder, price, listed = {}, math.floor(usual * (5 + Rand(60)) / 100), 0
        for _ = 1, 1 + Rand(4) do
            local q = 1 + Rand(2)
            ladder[#ladder + 1] = { price, q }
            listed = listed + q
            price = price + 1 + math.floor(usual * Rand(40) / 100)
        end
        local buyers = 3 + Rand(700) / 100 -- 3 to 9.99 a day
        local f, reason = FM.FlipRule(ladder, St(usual, listed, { buyers = buyers }))
        if f then
            buyouts = buyouts + 1
            H.same({ f.kind, f.thin }, { "buyout", true }, "a thin market's flip is a Buy-out")
            H.eq(f.top <= 0.40 * usual, true, "its units at 40% of usual at most")
            H.eq(f.cost <= 50000, true, "5g at most")
            H.eq(f.units <= 2, true, "two listings of one unit at most")
            H.eq(f.chance, 0.60, "its listing sells 60% in 8h")
            local cheapest, under = After(ladder, f.units, f.sell)
            H.eq(under, 0, "no unit of others left under the list price")
            H.eq(cheapest == nil or cheapest > f.sell, true, "the cheapest listing that stays is above it")
        else
            why[reason] = true
        end
    end
    H.eq(buyouts > 50, true, "enough thin Buy-outs to mean something: " .. buyouts)
    H.eq(why["a thin market: no unit at 40% of the usual price or under"], true, "the 40% line refuses some")
    H.eq(why["a thin market: a buy over 5g"], true, "and the 5g some")
end)

H.test("flip rule: what a flip earns, a buy over one listing, a Dip with its chance of coming back by its depth", function()
    local FM = Load()
    -- FRV-356: an Underpriced item: 55% sells at 99s 99c (FLIP.SELLS_UNDER), the rest later at 85% of it, its 7s
    -- deposit lost
    local e, w, chance, hours = FM.FlipOutcome({ kind = "under", sell = 9999 }, false, 700, 2, 8000)
    local late = 0.85 * 9999 * 0.95 - 700
    H.eq(math.abs(e - (2 * (0.55 * 9999 * 0.95 + 0.45 * late) - 8000)) < 1e-6, true, "expected")
    H.eq(math.abs(w - (2 * late - 8000)) < 1e-6, true, "worst: nothing sells in 8h")
    H.same({ chance, hours }, { 0.55, 0 }, "55% in 8h, listed now")
    -- an Underpriced commodity: 80% of its listing sells (a commodity's Buy-out keeps 40%)
    e, w, chance = FM.FlipOutcome({ kind = "under", sell = 9999 }, true, 700, 2, 8000)
    H.eq(math.abs(e - (2 * (0.80 * 9999 * 0.95 + 0.20 * late) - 8000)) < 1e-6, true, "a commodity: expected")
    H.eq(math.abs(w - (2 * late - 8000)) < 1e-6, true, "its worst as before")
    H.eq(chance, 0.80, "80% in 8h")
    e, w, chance = FM.FlipOutcome({ kind = "buyout", sell = 9999 }, true, 700, 2, 8000)
    H.eq(math.abs(e - (2 * (0.40 * 9999 * 0.95 + 0.60 * late) - 8000)) < 1e-6, true, "a commodity's Buy-out: 40% as before")
    H.eq(chance, 0.40, "its chance")
    -- a Vendor flip keeps the share of any listing: 75% of an item's
    e, w, chance = FM.FlipOutcome({ kind = "vendor", sell = 9999 }, false, 700, 2, 8000)
    H.eq(math.abs(e - (2 * (0.75 * 9999 * 0.95 + 0.25 * late) - 8000)) < 1e-6, true, "a Vendor flip: 75% as before")
    H.eq(chance, 0.75, "its chance")
    -- FRV-279: a buy over one batch: the units beyond it at half the list price, less their deposit
    e, w, chance, hours = FM.FlipOutcome({ kind = "buyout", sell = 9999, batch = 2 }, false, 700, 5, 20000)
    local half = 0.5 * 9999 * 0.95 - 700
    H.eq(math.abs(e - (2 * (0.75 * 9999 * 0.95 + 0.25 * late) + 3 * half - 20000)) < 1e-6, true, "3 beyond one listing at half")
    H.eq(math.abs(w - (2 * late + 3 * half - 20000)) < 1e-6, true, "worst with them")
    H.same({ chance, hours }, { 0.75, 0 }, "a Buy-out is listed now")
    -- FRV-336: a thin market's Buy-out sells 60% of its listing in 8h, the unit beyond it at half as any Buy-out's
    e, w, chance = FM.FlipOutcome({ kind = "buyout", sell = 9999, batch = 1, thin = true }, false, 700, 2, 4000)
    H.eq(math.abs(e - (0.60 * 9999 * 0.95 + 0.40 * late + half - 4000)) < 1e-6, true, "a thin market: 60% in 8h")
    H.eq(math.abs(w - (late + half - 4000)) < 1e-6, true, "its worst as any Buy-out's")
    H.eq(chance, 0.60, "its chance")
    -- a Dip's cell by its depth: a commodity behind 8 to 12 hours of buyers after a slide, an item behind up to 8
    local far, near = FM.FLIP.WAIT.commodity.slid[5], FM.FLIP.WAIT.item.near
    local e2, w2, c2, h2, cell = FM.FlipOutcome({ kind = "dip", sell = 9500, rp = 6000, wait = far }, true, 100, 10, 50000)
    H.same({ c2, h2, cell == far }, { 0.78, 20, true }, "its cell")
    local e3, w3, c3, h3 = FM.FlipOutcome({ kind = "dip", sell = 9500, rp = 6000, wait = near }, false, 100, 10, 50000)
    H.same({ c3, h3 }, { 0.95, 4 }, "the near cell")
    H.eq(select(4, FM.FlipOutcome({ kind = "dip", sell = 9500, rp = 6000, wait = near, hours = 7 }, false, 100, 10, 50000)), 7,
        "a row's own hours by its depth (FM.FlipWait, FRV-831)")
    -- FRV-341, FRV-375: a Dip's listing once the price is back by what such listings brought (FLIP.BACK): a commodity's
    -- deep Dip's unit 98% of the target after the cut less 0.4 deposits, its shallow Dip's 100% less 0.3, an item's 94%
    -- less 0.9; the price not back: 85% of the price at the buy, the deposit lost, which is also the Worst case
    local miss = 10 * (0.85 * 6000 * 0.95 - 100) - 50000
    local back = 10 * (0.98 * 9500 * 0.95 - 0.4 * 100) - 50000
    H.eq(math.abs(e2 - (0.78 * back + 0.22 * miss)) < 1e-6, true, "a commodity's deep Dip: expected")
    H.eq(math.abs(w2 - miss) < 1e-6, true, "worst: the price does not come back")
    back = 10 * (0.94 * 9500 * 0.95 - 0.9 * 100) - 50000
    H.eq(math.abs(e3 - (0.95 * back + 0.05 * miss)) < 1e-6, true, "an item's Dip: expected")
    H.eq(math.abs(w3 - miss) < 1e-6, true, "worst, the same for an item")
    local e5, w5 = FM.FlipOutcome({ kind = "dip", sell = 9500, rp = 6000, wait = far, shallow = true }, true, 100, 10, 50000)
    back = 10 * (1.00 * 9500 * 0.95 - 0.3 * 100) - 50000
    H.eq(math.abs(e5 - (0.78 * back + 0.22 * miss)) < 1e-6, true, "a commodity's shallow Dip: its own pair")
    H.eq(math.abs(w5 - miss) < 1e-6, true, "worst, the same for a shallow Dip")
    -- shallow is a commodity's alone: an item's row with it counts as an item's Dip
    H.eq(FM.FlipOutcome({ kind = "dip", sell = 9500, rp = 6000, wait = near, shallow = true }, false, 100, 10, 50000), e3,
        "an item keeps its pair")
    -- units beyond one listing (those you hold, in a pick) count at half the list price, as for any flip
    local e4 = FM.FlipOutcome({ kind = "dip", sell = 9500, rp = 6000, wait = near, batch = 4 }, false, 100, 10, 50000)
    back = 4 * (0.94 * 9500 * 0.95 - 0.9 * 100) + 6 * (0.5 * 9500 * 0.95 - 100) - 50000
    H.eq(math.abs(e4 - (0.95 * back + 0.05 * miss)) < 1e-6, true, "a Dip with 6 units beyond one listing")
    -- FRV-853: the second batch of a commodity's clean Dip at 0.96 of the first's yield, the units over two at half
    for _, case in ipairs({ { 4, 0, 0 }, { 7, 3, 0 }, { 8, 4, 0 }, { 10, 4, 2 } }) do
        local n, second, rest = case[1], case[2], case[3]
        local got, bad = FM.FlipOutcome({ kind = "dip", sell = 9500, rp = 6000, wait = far, batch = 4, batches = 2 }, true, 100, n, 5000 * n)
        back = 4 * (0.98 * 9500 * 0.95 - 0.4 * 100) + second * (0.96 * 0.98 * 9500 * 0.95 - 0.4 * 100)
            + rest * (0.5 * 9500 * 0.95 - 100) - 5000 * n
        miss = n * (0.85 * 6000 * 0.95 - 100) - 5000 * n
        H.eq(math.abs(got - (0.78 * back + 0.22 * miss)) < 1e-6, true, "a clean Dip of " .. n .. ", one batch 4")
        H.eq(math.abs(bad - miss) < 1e-6, true, "its worst")
    end
    H.same({ FM.FLIP.DIP_BATCHES, FM.FLIP.SECOND }, { 2, 0.96 }, "the constants (measured in FRV-832)")
    -- the constants as measured; the Buy-out above keeps the share SELLS, Underpriced has SELLS_UNDER
    H.same({ FM.FLIP.SELLS_UNDER.item, FM.FLIP.SELLS_UNDER.commodity, FM.FLIP.SELLS.item, FM.FLIP.SELLS.commodity },
        { 0.55, 0.80, 0.75, 0.40 }, "the sell shares (FRV-356 measured in FRV-342)")
    H.same({ FM.FLIP.BACK.item.yield, FM.FLIP.BACK.item.deposits, FM.FLIP.BACK.commodity.yield, FM.FLIP.BACK.commodity.deposits,
        FM.FLIP.BACK.shallow.yield, FM.FLIP.BACK.shallow.deposits },
        { 0.94, 0.9, 0.98, 0.4, 1.00, 0.3 }, "the measured constants (FRV-375 measured in FRV-357)")
    -- the rule picks the cell: 8 of others under the target are 6.4h of 30 buyers a day (near)
    local f = FM.FlipRule({ { 6000, 3 }, { 6500, 10 } }, St(10000, 13, { buyers = 30, swing = 0.3 }))
    H.same({ f.kind, f.depth, f.wait == near }, { "dip", 8, true }, "near: its cell")
    H.eq(math.abs(f.depthHours - 6.4) < 1e-9, true, "6.4 hours of buyers")
end)

---------------------------------------------------------------- the signals

-- A deep record `minutesAgo`: fields by number, base36 where numbers
local function Record(minutesAgo, fields)
    local f = {}
    for k = 1, 22 do f[k] = "" end
    f[1] = "r" .. B(NOW_MINUTES - minutesAgo)
    for k, v in pairs(fields) do f[k] = type(v) == "number" and B(v) or v end
    return table.concat(f, ",")
end

H.test("flip signals: a record's robust price is one a cheap unit cannot move", function()
    local FM = Load()
    local function Robust(fields)
        local f = { "r1" }
        for k = 2, 21 do f[k] = fields[k] and B(fields[k]) or "" end
        return FM.FlipRobust(f)
    end
    -- 100 listed: 2 units are needed near the cheapest (2% of them, at least 2)
    H.eq(Robust({ [2] = 1000, [3] = 100, [5] = 2, [6] = 10, [7] = 1500 }), 1000, "2 within 5%: the cheapest")
    H.eq(Robust({ [2] = 1000, [3] = 100, [5] = 1, [6] = 2, [7] = 1500 }), 1100, "2 within 20%: 1.1 x the cheapest")
    H.eq(Robust({ [2] = 1000, [3] = 100, [5] = 1, [6] = 1, [7] = 2200 }), 1200 + 0.3 * 1000, "else 1.2 x + 0.3 of the median above")
    H.eq(Robust({ [2] = 1000, [3] = 100, [5] = 1, [6] = 1, [7] = 1100 }), 1200, "a median under 1.2 x adds nothing")
    H.eq(Robust({ [2] = 1000, [3] = 1000, [5] = 15, [6] = 25, [7] = 1500 }), 1100, "1000 listed: 20 are needed")
    -- your auction is the cheapest: never under the cheapest of others
    H.eq(Robust({ [2] = 900, [3] = 100, [5] = 5, [6] = 10, [7] = 1500, [8] = 1, [21] = 1000 }), 1000, "others' cheapest")
    H.eq(Robust({ [3] = 100 }), nil, "no price: none")
end)

H.test("flip signals: the usual prices, the units listed, the swing and a fresh price from the records", function()
    local FM, env = Load()
    FM.ItemStacks = function() return false end
    FM.Deposit = function(_, n) return 70 * n end
    local list = {}
    -- 60 records over the last 5 days, 2h apart: robust price 1g (8 units within 5% of 1g), 40 listed, 3 bought
    for i = 59, 0, -1 do
        list[#list + 1] = Record(i * 120 + 30, { [2] = 10000, [3] = 40, [5] = 8, [6] = 20, [7] = 11000, [9] = 120, [10] = 3,
            [11] = 2, [22] = 3 })
    end
    local r = FM.R()
    r.items["700"] = { d = table.concat(list, ";") }
    local st = FM.FlipSignals("700", env.clock)
    H.eq(st.u72, 10000, "u72: the median robust price of the 72h records")
    H.eq(st.listed72, 40, "the units listed")
    H.eq(st.swing, 0, "a steady price")
    H.eq(st.fresh, true, "above 75% of usual within the day")
    H.eq(st.med24, 10000, "med24: the median robust price of the last 24h's records")
    H.eq(st.records, 60, "60 records")
    -- buyers (the last 72 hours): 3 in an interval of 2h, 36 a day
    H.eq(math.abs(st.buyers - 36) < 1e-9, true, "36 buyers a day: " .. tostring(st.buyers))
    H.eq(st.deposit(4, 9500), 70, "the 8h deposit of one unit")
    H.eq(st.u7d, 10000, "the days of the records give the 7 days' price")
    -- an unchanged record ("=") is its full record before it; under 24 records the item has no 72h price
    local few = {}
    for i = 9, 0, -1 do
        few[#few + 1] = i % 2 == 1 and Record(i * 120, { [2] = 10000, [3] = 40, [5] = 8 })
            or ("r" .. B(NOW_MINUTES - i * 120) .. ",=,78")
    end
    r.items["701"] = { d = table.concat(few, ";") }
    local st2 = FM.FlipSignals("701", env.clock)
    H.same({ st2.records, st2.u72, st2.listed72 }, { 10, nil, 40 }, "10 records (5 unchanged, as their full one): no usual price yet")
    H.eq(FM.FlipRule({ { 5000, 1 }, { 10000, 5 } }, st2), nil, "and no flip")
end)

H.test("flip rule: a dear item's Dip reads the last 24 hours of its records: none after a slide (FRV-310)", function()
    local FM, env = Load()
    FM.ItemStacks = function() return false end
    FM.Deposit = function(_, n) return 70 * n end
    -- An item at 10g for 5 days (records 2h apart, 3 bought in each: 36 buyers a day) whose last 24 hours are at
    -- `day`, the newest record at `newest`
    local function Signals(key, day, newest)
        local list = {}
        for i = 59, 0, -1 do
            local price = i == 0 and newest or i < 12 and day or 100000
            list[#list + 1] = Record(i * 120 + 30, { [2] = price, [3] = 40, [5] = 8, [6] = 20,
                [7] = 110000, [9] = 120, [10] = 3, [11] = 2, [22] = 3 })
        end
        FM.R().items[key] = { d = table.concat(list, ";") }
        local st = FM.FlipSignals(key, env.clock)
        st.floor = 1
        return st
    end
    -- now 3 at 6g 50s and 20 at 6g 60s under the 10g: 65% of usual, more units than two listings (no Buy-out)
    local ladder = { { 65000, 3 }, { 66000, 20 }, { 100000, 30 } }
    local slide = Signals("710", 90000)
    H.same({ slide.u72, slide.u7d, slide.med24, slide.fresh }, { 100000, 100000, 90000, true },
        "the usual price 10g, the last day at 9g: 90% of it")
    local f, why = FM.FlipRule(ladder, Copy(slide))
    H.same({ f, why }, { nil, "under usual for a day: a slide, not a dip" }, "a day under 95% of usual: no Dip")
    -- the price watch's dip (FRV-150) is FM.FlipDip alone: it still tells, with its own line
    H.eq(FM.FlipDip(ladder, slide, 100000, FM.FLIP.DIP), 65000, "the watch's dip is not the Flip's Dip: still a dip")
    -- the last day at 9g 60s (96% of usual): the Dip, one batch of 6 (4 hours of the 36 buyers a day)
    local steady = Signals("711", 96000)
    H.eq(steady.med24, 96000, "the last day at 96%")
    local dip, whyNot = FM.FlipRule(ladder, Copy(steady))
    H.same({ dip and dip.kind, dip and dip.units, dip and dip.sell }, { "dip", 6, 95000 }, "no slide: a Dip, not " .. tostring(whyNot))
    -- the newest record is the dip itself: the day at 10g and only that record down is no slide, the 11 before it count
    local own = Signals("713", 100000, 65000)
    H.same({ own.u72, own.med24 }, { 100000, 100000 }, "the newest record is left out of the day")
    local ownDip = FM.FlipRule(ladder, Copy(own))
    H.eq(ownDip and ownDip.kind, "dip", "the dip is not its own slide")
    -- and a day with no record before the newest one tells nothing: no guard
    FM.R().items["714"] = { d = Record(30, { [2] = 65000, [3] = 40, [5] = 8 }) }
    H.eq(FM.FlipSignals("714", env.clock).med24, nil, "one record: no day before it")
    -- and the same slide of an item at 4g (usual price not over 5g) is none: only a dear item's Dip has the gate
    local function Cheap(key)
        local list = {}
        for i = 59, 0, -1 do
            list[#list + 1] = Record(i * 120 + 30, { [2] = i < 12 and 36000 or 40000, [3] = 40, [5] = 8, [6] = 20,
                [7] = 44000, [9] = 120, [10] = 3, [11] = 2, [22] = 3 })
        end
        FM.R().items[key] = { d = table.concat(list, ";") }
        local st = FM.FlipSignals(key, env.clock)
        st.floor = 1
        return st
    end
    local cheap = FM.FlipRule({ { 26000, 3 }, { 26400, 20 }, { 40000, 30 } }, Cheap("712"))
    H.same({ cheap and cheap.kind, cheap and cheap.units }, { "dip", 6 }, "an item at 4g after the same slide: a Dip")
end)

H.test("flip rule: a commodity's shallow Dip from its records, after a slide too (FRV-319, FRV-376)", function()
    local FM, env = Load()
    FM.ItemStacks = function() return true end
    FM.Deposit = function(_, n) return 100 * n end
    -- A commodity at 1g for 5 days (records 2h apart, 150 listed, 25 bought in each: 300 buyers a day, one listing 6)
    -- whose last 24 hours are at `day` (nil: no record in them), the newest record at 82s
    local function Signals(key, day)
        local list = {}
        for i = 59, 0, -1 do
            if i == 0 or i >= 12 or day then
                local price = i == 0 and 8200 or i < 12 and day or 10000
                list[#list + 1] = Record(i * 120 + 30, { [2] = price, [3] = 150, [5] = 30, [6] = 60,
                    [7] = 11000, [9] = 120, [10] = 25, [11] = 20, [22] = 25 })
            end
        end
        FM.R().items[key] = { d = table.concat(list, ";") }
        local st = FM.FlipSignals(key, env.clock)
        st.floor = 1
        return st
    end
    -- now 10 at 82s and 40 at 83s under the 1g: 82% of usual, over the dip line of 75% and within 87%
    local ladder = { { 8200, 10 }, { 8300, 40 }, { 10000, 100 } }
    local steady = Signals("720", 10000)
    H.same({ steady.commodity, steady.u72, steady.med24, steady.fresh }, { true, 10000, 10000, true },
        "the usual price 1g, the day before the newest record at it")
    local f, why = FM.FlipRule(ladder, Copy(steady))
    H.same({ f and f.kind, f and f.units, f and f.batches, f and f.top, f and f.sell, f and f.shallow, f and f.expected },
        { "dip", 10, 2, 8200, 9500, true, 5807 }, "a shallow Dip: up to two batches at 82% of usual at most, listed at 95%; not " .. tostring(why))
    -- the price watch's dip (FRV-150) keeps the dip line: 82% of usual is none for it
    local rp, notDip, now = FM.FlipDip(ladder, steady, 10000, FM.FLIP.DIP)
    H.eq(rp, nil, "the watch's dip keeps its line of 75%")
    H.eq(notDip, nil, "and gives no reason above it")
    H.eq(now, 8200, "the robust price now is its third value")
    -- the day before at 94s (94% of usual): a slide, still a shallow Dip since 1.136 (FRV-376: until then none), of one
    -- batch and with a slide's chances (FRV-852, FRV-853)
    local slide = Signals("721", 9400)
    H.eq(slide.med24, 9400, "the day before at 94%")
    local slid, why2 = FM.FlipRule(ladder, Copy(slide))
    H.same({ slid and slid.kind, slid and slid.units, slid and slid.batches, slid and slid.top, slid and slid.p48, slid and slid.shallow },
        { "dip", 6, 1, 8200, 0.91, true }, "a day under 95% of usual: one batch, 91% within 48h; not " .. tostring(why2))
    -- no record in the day before the newest one: the same row too (until 1.135 "no price of the day before")
    local blind = Signals("722", nil)
    H.eq(blind.med24, nil, "no record of the day before")
    H.eq(blind.u72, 10000, "the usual price still known")
    local unknown, why3 = FM.FlipRule(ladder, Copy(blind))
    H.same({ unknown and unknown.kind, unknown and unknown.units, unknown and unknown.shallow }, { "dip", 6, true },
        "the day not known: the same shallow Dip; not " .. tostring(why3))
    -- an amount you set: the prices hold, 8 of the units up to 82% of usual
    local set = FM.FlipRule(ladder, Copy(slide), { any = true, maxUnits = 8 })
    H.same({ set and set.kind, set and set.units, set and set.top }, { "dip", 8, 8200 }, "an amount you set: a shallow Dip of it")
    -- a dip under the dip line is the rule's Dip as before, after the same slide too
    local deep = FM.FlipRule({ { 7000, 60 }, { 10000, 100 } }, Copy(slide))
    H.same({ deep and deep.kind, deep and deep.units, deep and deep.shallow }, { "dip", 6, nil }, "70% of usual: the Dip")
end)

H.test("flip signals: the 7 days' price from rollups where no record is left, others' cheapest where they have it", function()
    local FM, env = Load()
    FM.ItemStacks = function() return true end
    -- the local day of a rollup is the day of its UTC day's noon (as FM.UsualPrice reads it)
    local utcToday = math.floor((env.clock - FM.EPOCH) / 86400)
    -- "d<day>,n,nMin,minMin,sumMin,..." with others' fields 11-13 on the second
    local function Roll(daysAgo, nMin, sumMin, others)
        local f = { "d" .. B(utcToday - daysAgo), B(nMin), B(nMin), B(1000), B(sumMin), "", "", "", "", "" }
        if others then f[11], f[12], f[13] = B(others[1]), B(1000), B(others[2]) end
        return table.concat(f, ",")
    end
    FM.R().items["702"] = { r = table.concat({ Roll(2, 4, 4000), Roll(3, 4, 4400, { 4, 6000 }), Roll(4, 2, 2400) }, ";") }
    local st = FM.FlipSignals("702", env.clock)
    -- the days: 10s, others' 15s (not 11s), 12s: the median 12s
    H.eq(st.u7d, 1200, "the median of the days")
    H.eq(st.commodity, true, "a commodity")
    H.eq(st.u72, nil, "no records: no 72h price")
end)

-- FRV-886: a day that leaves the 72 hours of records scan by scan counts at the average of others' cheapest over all its
-- scans from the start, as its rollup will; yesterday and the day before at their median robust price
H.test("flip signals: the 7 days' price stays the same while no scan is added (FRV-886)", function()
    local FM, env = Load()
    FM.ItemStacks = function() return false end
    local start, today = env.clock, FM.UsualDay(env.clock)
    while FM.UsualDay(start - 60) == today do start = start - 60 end
    local function At(daysAgo, hour, fields) return Record(NOW_MINUTES - (start - daysAgo * 86400 + hour * 3600 - FM.EPOCH) / 60, fields) end
    -- three days ago 1s, then yours at 50c under others' 3s, one browse scan at 2s among them: 2s on average
    local list = {}
    for hour = 10, 13 do list[#list + 1] = At(3, hour, { [2] = 100, [3] = 40, [5] = 8 }) end
    list[#list + 1] = (At(3, 13.5, { [2] = 200, [3] = 5 }):gsub("^r", "b"))
    for hour = 14, 17 do list[#list + 1] = At(3, hour, { [2] = 50, [3] = 40, [5] = 8, [8] = 2, [20] = 50, [21] = 300 }) end
    for hour = 10, 14 do list[#list + 1] = At(2, hour, { [2] = 500, [3] = 40, [5] = 8 }) end
    for hour = 10, 14 do list[#list + 1] = At(1, hour, { [2] = hour == 14 and 900 or 100, [3] = 40, [5] = 8 }) end
    local item = { d = table.concat(list, ";") }
    FM.R().items["712"] = item
    local at = start + 9 * 3600 -- the snapshot: before the first of them is folded
    for hour = 9, 23 do
        env.clock = start + hour * 3600
        FM.PruneDetail(item, (env.clock - FM.EPOCH) / 60, "712")
        local st = FM.FlipSignals("712", at)
        H.same({ st.u7d, st.u7dDays }, { 200, 3 }, "at " .. hour .. ":00: 2s, 5s and 1s")
    end
    H.eq(#FM.DetailRecords(item), 10, "(three days ago is in its rollup)")
end)

-- FRV-886: west of UTC the evening scans of three days ago are in the rollup of the day before yesterday (its UTC day),
-- while that day's own scans are still records: the day counts all of them, for both usual prices
H.test("flip signals: a day with a rollup and scans in the records counts them together", function()
    local FM, env = Load()
    FM.ItemStacks = function() return false end
    local today = FM.UsualDay(env.clock)
    local utcDay = math.floor(NOW_MINUTES / 1440)
    local function RollOn(day, count, price) -- the rollup that counts on a local day
        for ago = 0, 9 do
            if FM.UsualDay(FM.EPOCH + (utcDay - ago) * 86400 + 43200) == day then
                return table.concat({ "D" .. B(utcDay - ago), B(count), B(count), B(price), B(count * price), "", "", "", "", "" }, ",")
            end
        end
    end
    local start = env.clock
    while FM.UsualDay(start - 60) == today do start = start - 60 end
    local list = {}
    for daysAgo = 2, 1, -1 do
        for hour = 14, 18 do
            list[#list + 1] = Record(NOW_MINUTES - (start - daysAgo * 86400 + hour * 3600 - FM.EPOCH) / 60, { [2] = 300, [3] = 40, [5] = 8 })
        end
    end
    -- the evening's 5 scans at 1s, then 5 at 3s
    FM.R().items["713"] = { d = table.concat(list, ";"), r = RollOn(today - 3, 20, 100) .. ";" .. RollOn(today - 2, 5, 100) }
    local st = FM.FlipSignals("713", env.clock)
    H.same({ st.u7d, st.u7dDays }, { 200, 3 }, "1s, 2s of all ten scans and 3s")
    H.eq((FM.UsualPrice("713", env.clock)), 200, "FM.UsualPrice the same")
end)

-- FRV-487: a usual price reads the 7 days before today (8 until 1.139). One record a day at this time of day: 8 days
-- ago 3s, 7 to 4 days ago 1s, 3 to 1 days ago 3s. The 7 days give 1s (four of seven); with the 8th day back it would
-- be 2s (FM.FlipSignals' mean of the middle two) or 3s (FM.UsualPrice's upper middle). tests/tools/test_flip_rule.py
-- and tests/tools/test_sell_share.py hold the port of tools/fm_analyze.py to the same numbers on the same days
H.test("usual price: the 7 days before today, the 8th day back left out; under 3 of them none (FRV-487)", function()
    local FM, env = Load()
    FM.ItemStacks = function() return false end
    H.same({ FM.FLIP.USUAL_DAYS, FM.FLIP.USUAL_MIN_DAYS }, { 7, 3 }, "the window: 7 days, a price on 3 of them")
    -- one record on each day given (days ago -> its cheapest, 8 units near it: its robust price)
    local function Days(prices)
        local list = {}
        for daysAgo = 8, 1, -1 do
            if prices[daysAgo] then list[#list + 1] = Record(daysAgo * 1440, { [2] = prices[daysAgo], [3] = 40, [5] = 8 }) end
        end
        return table.concat(list, ";")
    end
    local r = FM.R()
    r.items["710"] = { d = Days({ [8] = 300, [7] = 100, [6] = 100, [5] = 100, [4] = 100, [3] = 300, [2] = 300, [1] = 300 }) }
    H.eq((FM.UsualPrice("710", env.clock)), 100, "FM.UsualPrice: the median daily low of the 7 days")
    H.eq(FM.FlipSignals("710", env.clock).u7d, 100, "FM.FlipSignals: the 7 days' price")
    -- 8, 2 and 1 days ago: 2 days in the window, no usual price (the 8 days had 3)
    r.items["711"] = { d = Days({ [8] = 100, [2] = 100, [1] = 100 }) }
    H.eq(FM.UsualPrice("711", env.clock), nil, "FM.UsualPrice: 2 days, none")
    H.eq(FM.FlipSignals("711", env.clock).u7d, nil, "FM.FlipSignals: none")
end)

---------------------------------------------------------------- old prices

H.test("flip rule: a row's prices are old after 15 minutes (Underpriced) or an hour (Dip), a newer AH search makes them new", function()
    local FM, env = Load()
    local now = env.clock
    local under = { key = "800", kind = "under", t = now - 14 * 60 }
    H.eq(FM.FlipStale(under, now), false, "14 minutes: fresh")
    under.t = now - 15 * 60
    H.same({ FM.FlipStale(under, now) }, { true, 900, now - 900 }, "15 minutes: old, from then")
    local dip = { key = "800", kind = "dip", t = now - 59 * 60 }
    H.eq(FM.FlipStale(dip, now), false, "a Dip at 59 minutes: fresh")
    dip.t = now - 60 * 60
    H.eq(FM.FlipStale(dip, now), true, "an hour: old")
    -- a search of the item after the snapshot (FRV-214) that still shows the row's buy: 3 up to 40s
    local search = { t = now - 60, ladder = { { 3900, 1 }, { 4000, 2 }, { 10000, 20 } } }
    FM.FlipLive = function(key, since) if key == "800" and since < now - 60 then return search end end
    under.t, under.top, under.units = now - 3600, 4000, 3
    H.same({ FM.FlipStale(under, now) }, { false, 60, now - 60 }, "the search a minute ago: fresh")
    -- review round 3 of PR 102: a search without the buy (someone bought them) leaves the row as old as its snapshot
    search.ladder = { { 3900, 1 }, { 10000, 20 } }
    H.same({ FM.FlipStale(under, now) }, { true, 3600, now - 3600 }, "the cheap units gone: still from the snapshot")
    H.eq(FM.FlipStale({ key = "801" }, now), false, "a row without a time is never old")
end)

---------------------------------------------------------------- Picks

-- Four deep scan records, 6h apart, 27 bought in each: 108 buyers a day; their cheapest price 1g (or minPrice)
local function Buyers(minPrice)
    local list = {}
    for i = 3, 0, -1 do
        list[#list + 1] = Record(i * 360, { [2] = minPrice or 10000, [3] = 50, [9] = 360, [10] = 27, [11] = 3, [22] = 27 })
    end
    return table.concat(list, ";")
end

-- The plan of one flip row on its ladder, from a snapshot taken at t (a minute ago by default)
local function PickPass(row, ladder, t, held, minPrice, dips)
    local FM, env = Load(PICK_FILES)
    env.GetMoney = function() return 1000000 end
    FM.Owned = function(key)
        if held and key == row.key then return held, held, held, held end
        return 0, 0, 0, 0
    end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    -- the Dip picks these tests plan: Exclude dip flips (FRV-259, on by default) off; its own test turns it on
    FM.FilterSet("picks").noDip = dips == "excluded"
    FM.R().items[row.key] = { d = Buyers(minPrice) }
    H.ListsAtRow(FM) -- (the flip rule's plan, not the price rule: FRV-1022)
    local qty = 0
    for _, level in ipairs(ladder) do qty = qty + level[2] end
    local view = { t = t or env.clock - 60, Get = function(key)
        if key == row.key then return { ladder = ladder, qty = qty, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    local out = { flips = { row } }
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    return out.picks[1], out, FM
end

-- A Dip row as the pass makes it: 3 at 60s and 40 at 65s, the usual price 1g (FM.FlipRule on its signals): the 43 units
-- under the target are more than two listings (36), so no Buy-out; one batch of 18 bought, 25 of others stay under its
-- 95s, 5.6 hours of the 108 buyers a day
local function DipRow(FM, t)
    local st = { u72 = 10000, buyers = 108, listed72 = 43, swing = 0.3, fresh = true, floor = 100 }
    local ladder = { { 6000, 3 }, { 6500, 40 } }
    local f = FM.FlipRule(ladder, st)
    f.key, f.st, f.usual, f.qty, f.own, f.sold12, f.t = "810", st, f.U, 43, 0, 20, t
    return f, ladder
end

H.test("flip picks: a Dip buys its batch and waits for the price, its score counts the wait", function()
    local FM = Load()
    local row, ladder = DipRow(FM)
    H.same({ row.kind, row.units, row.sell, row.depth }, { "dip", 18, 9500, 25 }, "the row: one batch of 18, listed at 95s, 25 under it")
    local pick, out, PFM = PickPass(row, ladder)
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["810"]))
    H.same({ pick.kind, pick.flipKind, pick.listAt }, { "flip", "dip", 9500 }, "a Flip pick of the Dip, listed at 95s")
    -- FRV-280: the rule's batch (18), not Picks' room (25% of C/24h 40 = 10)
    H.eq(pick.invest, 3 * 6000 + 15 * 6500, "the rule's one listing: 3 at 60s and 15 at 65s")
    -- FRV-279: the wait from the depth: 25 of others under it are 5.6 hours of buyers, the near cell; never back in 4
    -- (FRV-831)
    H.eq(pick.steps[2], "wait until the price is " .. PFM.FormatMoney(9500) .. " (estimated 6h, 85% within a day; 25 of others under it)",
        "its wait step")
    H.eq(pick.steps[3] ~= nil and pick.steps[3]:find("^list ") ~= nil, true, "then the listing: " .. tostring(pick.steps[3]))
    -- the score: the expected profit for 8 of the 14 hours its gold is tied up, x its Confidence (FRV-1022)
    H.eq(math.abs(pick.score - pick.expected * 8 / 14 * pick.conf) < 1e-6, true, "score = expected x 8 / (8 + 6) x Confidence")
    H.eq(math.abs(pick.conf - 0.95 * pick.listConf) < 1e-9, true, "its Confidence: 95% that the price comes back x its listing's")
    H.eq(pick.waitHours, 6, "the hours of the wait")
    local sells, size
    for _, r in ipairs(pick.reasons) do
        if r[2] == "Price back" then sells = r[3] end
        if r[1] == "n" and r[2]:find("^The buy is ") then size = r[2] end
    end
    H.eq(sells, "within 8h about 70%, a day 85%, 2 days 95%|cFF9D9D9D (measured on the author's realm)|r; 25 of others"
        .. " under it (about 6h of buyers)", "its Price back line, its chances marked as the author's realm's (FRV-428)")
    H.eq(size, "The buy is 18, one batch: half of the buyers of 8h (108 a day). Under your price stay 25 of others: about 6h of buyers",
        "its Size line, which names the rule (FRV-853)")
    -- the plan log names the strategy (FRV-139 reads it)
    local plans = PFM.R().plans or {}
    H.eq(plans[#plans] ~= nil and plans[#plans]:match(",dip,ppg,") ~= nil, true, "the plan's line has it and the formula: " .. tostring(plans[#plans]))
end)

H.test("flip picks: a row with old prices is no pick, the reason says how old", function()
    local FM, env = Load()
    local t = env.clock - 2 * 3600
    local row, ladder = DipRow(FM, t)
    local _, out = PickPass(row, ladder, t)
    H.eq(out.picks[1], nil, "no pick")
    H.eq(out.pickWhy["810"], "its prices are from " .. os.date("%H:%M", t)
        .. ": too old for a Dip flip (a new scan or an AH search of it helps)", "the reason")
end)

-- Review round 1 of PR 102: the batch of a Dip bought and held, planned again while the market is still in the dip, waits
-- for the rule's target as a Stock, wait; never listed at once at the dip price. The day's scans saw 80s at most: the
-- rule's dip (above 75% of usual within the day), not Picks' own wait (95% within the day). What you hold fills the
-- Dip's one listing (the rule's batch, 18) first (FRV-280 keeps that for a Dip)
H.test("flip picks: a Dip's batch you hold waits for the rule's target as a Stock, wait", function()
    local FM = Load()
    local row, ladder = DipRow(FM)
    local pick, out, PFM = PickPass(row, ladder, nil, 18, 8000)
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["810"]))
    H.same({ PFM.PickKind(pick), pick.listAt, pick.invest, pick.held }, { "swait", 9500, 0, 18 }, "Stock, wait at 95s, nothing to buy")
    H.eq(pick.steps[1]:find("^wait until the price is " .. PFM.FormatMoney(9500):gsub("%p", "%%%0")) ~= nil, true,
        "its wait step: " .. tostring(pick.steps[1]))
    local note
    for _, r in ipairs(pick.reasons) do
        if r[1] == "n" and r[2] == "A Dip: judged again by each plan until the price is back." then note = r[2] end
    end
    H.eq(note ~= nil, true, "the tooltip says it is the Dip's wait")
    -- 5 held: the Dip buys the 13 its listing still has room for
    pick = PickPass(row, ladder, nil, 5, 8000)
    H.same({ pick and pick.flipKind, pick and pick.listUnits, pick and pick.held }, { "dip", 18, 5 }, "13 bought, 18 listed")
end)

-- FRV-248: a Dip pick's batch bought, then a scan in which the item is no Dip row any more: its units still wait at the
-- Dip's target as a Stock, wait (R.dipWaits remembers the plan's Dip pick), with how long the wait has left; 48 hours
-- after that plan, or once the price is back at the target, they are ordinary stock
H.test("flip picks: units bought for a Dip pick wait at its target after the item leaves the Flip tab, for 48 hours", function()
    local FM, env = Load(PICK_FILES)
    env.GetMoney = function() return 1000000 end
    local held = 0
    FM.Owned = function(key)
        if key == "810" then return held, held, held, held end
        return 0, 0, 0, 0
    end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    FM.FilterSet("picks").noDip = false
    FM.R().items["810"] = { d = Buyers(8000) }
    local row, dipLadder = DipRow(FM)
    -- the item's listings: the Dip's, then those of a market out of the dip (80s, under the 95s target), then back
    local ladder = dipLadder
    local function Pass(flips)
        local qty = 0
        for _, level in ipairs(ladder) do qty = qty + level[2] end
        local view = { t = env.clock - 60, Get = function(key)
            if key == "810" then return { ladder = ladder, qty = qty, own = 0 } end
            return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
        end }
        local out = { flips = flips }
        FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = math.floor((env.clock - FM.EPOCH) / 60) },
            function() end)
        env.FlushTimers()
        for _, p in ipairs(out.picks or {}) do
            if p.key == "810" then return p, out end
        end
        return nil, out
    end
    local planAt = env.clock
    -- another character's entry of the same item, bought: a plan of this one with the item's Dip pick keeps it (review
    -- round 2 of PR 109: entries were keyed by the item alone)
    FM.R().dipWaits = { ["810@Other"] = { k = "810", c = "Other", t = planAt - 60, z = 9000, b = true } }
    local pick = Pass({ row })
    H.same({ pick and pick.flipKind, pick and pick.listAt }, { "dip", 9500 }, "the Dip pick")
    local id = "810@" .. FM.PlayerName()
    local e = FM.R().dipWaits[id]
    H.same({ e.k, e.z, e.t, e.c, e.p, e.h, e.b }, { "810", 9500, planAt, FM.PlayerName(), pick.chance, pick.waitHours, nil },
        "remembered, by item and character")
    H.same({ FM.R().dipWaits["810@Other"].c, FM.R().dipWaits["810@Other"].z }, { "Other", 9000 }, "the other character's kept")
    -- not bought: the item off the Flip tab gives nothing, whatever you hold of it from before
    held, ladder = 13, { { 8000, 20 } }
    env.clock = env.clock + 3600
    H.eq(Pass({}), nil, "units not bought for it: no Stock, wait")
    -- bought for it: 13 a minute after the plan (the purchase log, trade/Cost.lua's FM.BoughtSince)
    local boughtAt = planAt + 60
    FM.BoughtSince = function(key, since) return (key == "810" and boughtAt >= since) and 13 or 0 end
    -- what they cost (the purchase log, FM.PaidBasis): 3 at 60s and 10 at 65s. FRV-344: they count by the Dip's own
    -- outcome, so they wait at what you paid; at the 80s one more costs now an item's Dip would not pay
    FM.PaidBasis = function(key, n) if key == "810" then return n, n * 6385 end return 0, 0 end
    local why
    pick, why = Pass({})
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(why.pickWhy and why.pickWhy["810"]))
    -- all 13: the rule's one listing (18, half the buyers of 8h) sized the buy, a first batch's 10 does not cut it (FRV-956)
    H.same({ FM.PickKind(pick), pick.listAt, pick.invest, pick.held }, { "swait", 9500, 0, 13 }, "Stock, wait at the Dip's 95s")
    local size
    for _, r in ipairs(pick.reasons) do
        if r[1] == "n" and r[2]:find("^No sales of your own yet") then size = r[2] end
    end
    H.eq(size, "No sales of your own yet: one listing of a flip, half of the 36 buyers of 8h = 18", "what sized it")
    H.eq(pick.steps[1]:find("^wait until the price is ") ~= nil, true, "its wait step: " .. pick.steps[1])
    local note
    for _, r in ipairs(pick.reasons) do
        if r[1] == "n" and r[2]:find("^Bought for a Dip pick of the plan at ") then note = r[2] end
    end
    H.eq(note ~= nil and note:find("(47h left)", 1, true) ~= nil, true, "how long the wait has left: " .. tostring(note))
    -- an item's buyouts are counted only for the session: after a /reload the entry's mark keeps it (review round 1 of
    -- PR 109; scan/Search.lua sets it at the buyout)
    FM.BoughtSince = function() return 0 end
    H.eq(Pass({}), nil, "without the purchase in the logs and no mark: nothing")
    FM.R().dipWaits[id].b = true
    pick = Pass({})
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "the mark: still a Stock, wait")
    -- the next day the note names the plan's day (review round 2 of PR 109: a past time is no "today")
    local clock = env.clock
    env.clock = planAt + 25 * 3600
    pick = Pass({})
    local said
    for _, r in ipairs(pick and pick.reasons or {}) do
        if r[1] == "n" and r[2]:find("^Bought for a Dip pick of the plan at ") then said = r[2] end
    end
    local day = os.date("*t", planAt)
    local expectDay = os.date("*t", planAt + 25 * 3600).day - day.day == 1 and " yesterday" or (" on " .. os.date("%d.%m.", planAt))
    H.eq(said ~= nil and said:find(os.date("%H:%M", planAt) .. expectDay, 1, true) ~= nil, true, "the plan's day: " .. tostring(said))
    env.clock = clock
    H.eq(FM.R().dipWaits["810@Other"] ~= nil and FM.R().dipWaits["810@Other"].z, 9000, "the other character's entry is kept")
    -- the price back at the target: ordinary stock
    ladder = { { 9600, 20 } }
    local _, out = Pass({})
    H.eq(out.pickWhy["810"], "the price is back at the Dip's target: list them", "back at 95s")
    -- an entry of 1.76.0 to 1.76.3 (keyed by the item alone) is moved to its key@character, not dropped (review round
    -- 3 of PR 109: those builds were synced into the game)
    ladder = { { 8000, 20 } }
    FM.R().dipWaits = { ["810"] = { c = FM.PlayerName(), t = planAt, z = 9500, p = 0.9, h = 5, b = true } }
    pick = Pass({})
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "the old entry still gives the Stock, wait")
    H.same({ FM.R().dipWaits["810"], FM.R().dipWaits[id] and FM.R().dipWaits[id].k }, { nil, "810" }, "moved to its new key")
    -- 48 hours after the plan: ordinary stock, and the entry goes with the next plan
    env.clock = planAt + 48 * 3600 + 60
    H.eq(Pass({}), nil, "after 48 hours: no Stock, wait")
    H.eq(FM.R().dipWaits, nil, "the entry is gone")
end)

-- Review round 1 of PR 102: an item's signals are read once per snapshot; a pass after a post or a bag change parses no
-- records again, a new record or a new snapshot does
H.test("flip pass: an item's signals are kept for the snapshot while its records are the same", function()
    local FM, env = Load({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
        "scan/Ledger.lua", "trade/sources/", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" })
    env.GetMoney = function() return 100000 end
    local r = FM.R()
    -- one listing at 50s and five at 1g of item 700 (fingerprints "owner:count:buyout:band")
    local fp = ":1:" .. B(5000) .. ":1,:5:" .. B(50000) .. ":1"
    r.items["700"] = { d = Buyers() }
    r.last = { t = env.clock, fp = { ["700"] = fp } }
    local calls = 0
    local signals = FM.FlipSignals
    FM.FlipSignals = function(...)
        calls = calls + 1
        return signals(...)
    end
    local function Pass()
        FM.RequestPass("refresh")
        env.FlushTimers()
        H.eq(FM.trade.err, nil, "the pass ran through")
    end
    Pass()
    H.eq(calls, 1, "the first pass reads the item's records")
    Pass()
    H.eq(calls, 1, "a second pass on the same snapshot reads nothing again")
    r.items["700"].d = r.items["700"].d .. ";" .. Record(0, { [2] = 10000, [3] = 50 })
    Pass()
    H.eq(calls, 2, "a new record of the item: read again")
    env.clock = env.clock + 600
    r.last = { t = env.clock, fp = { ["700"] = fp } }
    Pass()
    H.eq(calls, 3, "a new snapshot: read again")
end)

-- FRV-259: "Exclude dip flips" (on by default) in the set Picks uses keeps every Dip out of the plan, with its reason;
-- an Underpriced flip stays
H.test("flip picks: Exclude dip flips keeps a Dip out of the plan, an Underpriced flip and a Buy-out stay", function()
    local FM = Load()
    local row, ladder = DipRow(FM)
    local pick, out = PickPass(row, ladder, nil, nil, nil, "excluded")
    H.eq(pick, nil, "no pick")
    H.eq(out.pickWhy["810"], "dip flips are off (Exclude dip flips)", "the reason")
    -- an Underpriced flip of the same item (5 at 40s under 55 at 1g) is a pick with the option on
    local st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true, floor = 100 }
    local under = { { 4000, 5 }, { 10000, 55 } }
    local f = FM.FlipRule(under, st)
    f.key, f.st, f.usual, f.qty, f.own, f.sold12 = "810", st, f.U, 60, 0, 10
    pick, out = PickPass(f, under, nil, nil, nil, "excluded")
    H.eq(pick ~= nil and pick.flipKind, "under", "the Underpriced flip is a pick: " .. tostring(out.pickWhy and out.pickWhy["810"]))
    -- FRV-279: a Buy-out (3 at 60s and 10 at 65s, all of the market) lists now: the option does not touch it
    st = { u72 = 10000, buyers = 108, listed72 = 13, swing = 0.3, fresh = true, floor = 100 }
    local whole = { { 6000, 3 }, { 6500, 10 } }
    f = FM.FlipRule(whole, st)
    f.key, f.st, f.usual, f.qty, f.own, f.sold12 = "810", st, f.U, 13, 0, 20
    pick, out = PickPass(f, whole, nil, nil, nil, "excluded")
    H.eq(pick ~= nil and pick.flipKind, "buyout", "the Buy-out is a pick: " .. tostring(out.pickWhy and out.pickWhy["810"]))
    H.same({ pick.listAt, pick.invest, pick.steps[2] }, { 9500, 3 * 6000 + 10 * 6500, "list at " .. FM.FormatMoney(9500) .. " for 8h" },
        "all 13 bought, listed now at the target: no wait")
end)

-- FRV-259: the Flip tab follows "Exclude dip flips" of its own set (the global set is gone since 1.78, FRV-277), apart
-- from Picks' set; the footer says when the dips are hidden
H.test("flip tab: Exclude dip flips hides the Dip rows, the tab's own set decides", function()
    local FM, env = Load({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
        "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    local st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true, floor = 100 }
    local under = FM.FlipRule({ { 4000, 5 }, { 10000, 55 } }, st)
    local dip = DipRow(FM)
    local buyout = FM.FlipRule({ { 6000, 3 }, { 6500, 10 } }, { u72 = 10000, buyers = 108, listed72 = 13, swing = 0.3, fresh = true, floor = 100 })
    under.key, dip.key, buyout.key = "811", "810", "812"
    for _, r in ipairs({ under, dip, buyout }) do r.profit, r.qty, r.own, r.t, r.st = r.expected, 60, 0, env.clock, st end
    FM.trade = { flips = { under, dip, buyout } }
    local function Kinds()
        local kinds = {}
        for _, r in ipairs(FM.TableRowsOf("flips", "")) do kinds[#kinds + 1] = r.kind end
        table.sort(kinds)
        return table.concat(kinds, ",")
    end
    H.eq(Kinds(), "buyout,under", "by default the Dip row is hidden, the Buy-out (listed now) stays")
    H.eq(FM.TableFooterText(1, "flips"):find("dip flips hidden", 1, true) ~= nil,
        true, "the footer says so")
    FM.FilterSet("flips").noDip = false
    H.eq(Kinds(), "buyout,dip,under", "its own filters: dips shown")
    FM.FilterSet("picks").noDip = true
    H.eq(Kinds(), "buyout,dip,under", "Picks' own set does not decide for the Flip tab")
end)

-- FRV-278: the Rarities of Craft, Vendor and Flip. Rule: a row goes while the quality of the item it is about (the item
-- resold, the crafted item) is unchecked on that tab, never by its materials; each tab its own selection (Picks' does not
-- reach them); an item whose quality is not known yet stays; the footer says what is hidden, before the Shift hint
H.test("table: Rarities hide a Flip row by its item's quality, a Craft row by its crafted item's, each tab its own", function()
    local FM, env = Load({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
        "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    local QUALITY = { ["811"] = 1, ["812"] = 2, ["700"] = 2, ["701"] = 1, ["900"] = 1 } -- 813: not known yet
    FM.ItemQuality = function(key) return QUALITY[key] end
    local st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true, floor = 100 }
    local flips = {}
    for _, key in ipairs({ "811", "812", "813" }) do
        local r = FM.FlipRule({ { 4000, 5 }, { 10000, 55 } }, st)
        r.key, r.profit, r.qty, r.own, r.t, r.st = key, r.expected, 60, 0, env.clock, st
        flips[#flips + 1] = r
    end
    -- two crafts whose material 900 is Common: one makes an Uncommon item, one a Common item
    local function Craft(key)
        return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key }, learned = true, sell = 10000,
            usual = 10000, cost = 1000, profit = 8500, p1g = 8.5, qty = 50, own = 0, sold12 = 10,
            parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
    end
    FM.trade = { flips = flips, crafts = { Craft("700"), Craft("701") } }
    FM.GetSettings().tableNoOutliers = false
    local function Keys(tab)
        local keys = {}
        for _, r in ipairs(FM.TableRowsOf(tab, "")) do keys[#keys + 1] = r.key end
        table.sort(keys)
        return table.concat(keys, ",")
    end
    H.eq(Keys("flips"), "811,812,813", "every quality checked: every row")
    H.eq(Keys("latest"), "700,701", "Craft: both")
    H.eq(FM.TableRaritiesNote("flips"), "", "nothing hidden: no note")
    FM.SetTableRarity("flips", 1, false)
    H.eq(Keys("flips"), "812,813", "Common unchecked on Flip: the Common row goes, the one of no known quality stays")
    H.eq(Keys("latest"), "700,701", "Craft keeps its own selection")
    local footer = FM.TableFooterText(2, "flips"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    H.eq(footer:find("  ·  Common hidden  ·  hold Shift", 1, true) ~= nil, true, "the footer says so, before the Shift hint: " .. footer)
    FM.SetTableRarity("latest", 1, false)
    H.eq(Keys("latest"), "700", "Common unchecked on Craft: the Common product goes, the Uncommon one of Common materials stays")
    FM.SetTableRarity("latest", 2, false)
    H.eq(FM.TableRaritiesNote("latest"), "  ·  2 rarities hidden", "two unchecked: their count")
    FM.SetTableRarity("picks", 2, false)
    H.eq(Keys("flips"), "812,813", "Picks' selection does not reach Flip")
end)

-- Review round 1 of PR 105: units of a Dip you hold buy nothing, so Exclude dip flips leaves their Stock, wait at the
-- Dip's target; and an Underpriced row whose listings left for it now make a Dip is no pick with the option on
H.test("flip picks: with Exclude dip flips a Dip's units you hold still wait as a Stock, wait", function()
    local FM = Load()
    local row, ladder = DipRow(FM)
    local pick, out, PFM = PickPass(row, ladder, nil, 13, 8000, "excluded")
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["810"]))
    H.same({ PFM.PickKind(pick), pick.listAt, pick.invest }, { "swait", 9500, 0 }, "Stock, wait at 95s, nothing bought")
    -- review round 2: 5 held of a batch of 18, so a Dip pick would buy the rest; with the option nothing is bought
    pick, out, PFM = PickPass(row, ladder, nil, 5, 8000, "excluded")
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["810"]))
    H.same({ PFM.PickKind(pick), pick.listAt, pick.invest }, { "swait", 9500, 0 }, "5 held: Stock, wait, nothing bought")
    pick = PickPass(row, ladder, nil, 5, 8000)
    H.eq(pick ~= nil and PFM.PickKind(pick) == "flip" and pick.invest > 0, true, "without the option the Dip buys the rest")
end)

-- Review rounds 4 and 5 of PR 112: units you hold of an item whose market is a Buy-out this pick's gold cannot pay for
-- wait at the Dip's target as a Stock, wait (as they did while the same market was a Dip, review round 1 of PR 102),
-- never listed at once at the dip price; behind every unit of others under the target, its cell by that depth, none
-- over 24 hours of buyers
local function HeldOfBuyout(ladder, st, gold, held)
    local FM, env = Load(PICK_FILES)
    env.GetMoney = function() return gold end
    FM.Owned = function(key)
        if key == "810" then return held, held, held, held end
        return 0, 0, 0, 0
    end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    FM.R().items["810"] = { d = Buyers(8000) }
    local qty = 0
    for _, level in ipairs(ladder) do qty = qty + level[2] end
    local row = FM.FlipRule(ladder, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "810", st, row.U, qty, 0, 20
    local view = { t = env.clock - 60, Get = function(key)
        if key == "810" then return { ladder = ladder, qty = qty, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    local out = { flips = { row } }
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    for _, p in ipairs(out.picks or {}) do
        if p.key == "810" then return p, out, row, FM end
    end
    return nil, out, row, FM
end

H.test("flip picks: units you hold of a Buy-out the gold cannot pay for wait at the Dip's target", function()
    -- 5g: the plan's gold (90%) pays for none of the 8g 30s Buy-out of all 13; nothing of others stays above it
    local pick, out, row, FM = HeldOfBuyout({ { 6000, 3 }, { 6500, 10 } },
        { u72 = 10000, buyers = 108, listed72 = 13, swing = 0.3, fresh = true, floor = 100 }, 50000, 5)
    H.same({ row.kind, row.cost }, { "buyout", 83000 }, "the market: a Buy-out of all 13 for 8g 30s")
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["810"]))
    H.same({ FM.PickKind(pick), pick.listAt, pick.invest, pick.held, pick.wait.hours }, { "swait", 9500, 0, 5, 4 },
        "Stock, wait at 95s with the 5 you hold, nothing bought; 13 under it are 3 hours of buyers: the near cell, 4h")
    H.eq(pick.steps[1]:find("^wait until the price is ") ~= nil, true, "its wait step: " .. tostring(pick.steps[1]))
    -- 2 at 11s and 6 thin at 18s, usual 29s 21c, 14 buyers a day: the Buy-out of the 2 lists at 17s 99c under the 6,
    -- which stay under the target; 8 units are 13.7 hours of buyers: the far cell, those hours (FRV-831)
    local st = { u72 = 2921, buyers = 14, listed72 = 8, swing = 0.25, fresh = true, floor = 100 }
    pick, out, row = HeldOfBuyout({ { 1100, 2 }, { 1800, 6 } }, st, 2000, 3)
    H.same({ row.kind, row.sell }, { "buyout", 1799 }, "the market: a Buy-out of 2, listed under the 18s")
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["810"]))
    H.same({ FM.PickKind(pick), pick.listAt, pick.wait.hours, pick.wait.P48 }, { "swait", 2774, 14, 0.95 },
        "Stock, wait at 27s 74c with the far cell")
    -- 14 thin at 18s: 16 units under the target are 27 hours of buyers, more than a Dip waits behind: no Dip wait
    st.listed72 = 16
    pick, out, row = HeldOfBuyout({ { 1100, 2 }, { 1800, 14 } }, st, 2000, 3)
    H.eq(row.kind, "buyout", "still a Buy-out of 2")
    H.eq(pick and pick.wait and pick.wait.dip or nil, nil,
        "no Dip wait behind 27 hours of buyers (Picks' own wait, HeldWait, may still apply)")
end)

H.test("flip picks: an Underpriced row whose listings now make a Dip follows Exclude dip flips", function()
    local FM = Load()
    local st = { u72 = 10000, buyers = 108, listed72 = 43, swing = 0.3, fresh = true, floor = 100 }
    -- the snapshot's row: Underpriced (5 at 40s under 55 at 1g); the listings now: the market in a dip
    local row = FM.FlipRule({ { 4000, 5 }, { 10000, 55 } }, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "810", st, row.U, 13, 0, 20
    H.eq(row.kind, "under", "the row is Underpriced")
    local _, dipLadder = DipRow(FM)
    local pick, out = PickPass(row, dipLadder, nil, nil, nil, "excluded")
    H.eq(pick, nil, "no pick with the option on")
    H.eq(out.pickWhy["810"], "dip flips are off (Exclude dip flips)", "the reason")
    pick = PickPass(row, dipLadder)
    H.eq(pick ~= nil and pick.flipKind, "dip", "with the option off: a Dip pick")
end)
