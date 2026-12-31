-- ForeverFreeMarket ui/Tooltip.lua FM.CostLines over trade/Cost.lua FM.CostInfo: the item tooltip's cost section (FRV-396).
-- Rules:
--   * it answers three questions in this order: what you have and what it cost, the least to sell one for, what
--     making one costs now. Every money value names one unit ("each", or a label that names one)
--   * an item you have (bags and bank, plus your units on the AH): "You have N" ("(M on the AH)" when some are
--     posted), one row per origin of your pool (trade/Pool.lua: bought, crafted, from a vendor, from earlier, held
--     before Forever Free Market, looted) with its average each, looted units "no cost", units held before the pool
--     started "cost not known" (FRV-423); whole counts that add up to N (largest remainder)
--   * "Sell at least" is the bare floor, no deposit and the same for any listing length: what the units that cost gold
--     cost / 0.95, or what a vendor pays / 0.95 when that is more; rounded up, red when the AH price is under it; no
--     row when neither exists
--   * with Shift (FRV-1021) a price to list what you hold at stands under it for 2, 8 and 24 hours with its Confidence
--     (trade/Confidence.lua, confidenceprice_test.lua), "no price ..." where there is none, grey where a longer listing brings
--     less than a shorter one; under them one note, what lowers the 8h one the most, when that is under 50% or has no price.
--     Without Shift nothing of it; an item whose prices nobody has seen has no such lines
--   * "Crafting one now costs (materials)": for crafted units you have, an item you do not have, or with Shift
--   * an item you do not have: only "You last bought it at" (this character, 30 days), "A vendor sells it for" and
--     "Crafting one now costs"; none of them, or an item that can never be sold: no section
--   * until the character's pool has started, every item is one you do not have
-- Until 1.104 the section was "Material cost" or "Cost" for "N pcs" with "today's prices", "you paid" and an 8h and 24h
-- "Sell at least" that held one lost deposit (and an AH price for looted units). Until 1.257 Shift added grey notes: totals,
-- what the floor is, the deposits, when you bought an item.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Listings.lua",
    "trade/Confidence.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Pool.lua", "ui/Tooltip.lua" }
local NOW = 1800000000

-- A session of "Ada" whose pool has started (unless started is false). state.units[key] = her sellable units in bags
-- and bank, state.ah[key] = the AH price, state.vendor[key] = what a vendor asks (without limit), state.mat[key] = a
-- material's price today, state.recipes[key] = a recipe of the item, state.bound[key] = it can never be sold,
-- state.market[key] = what is known of its market (FM.ConfidenceMarket's; without one: no price seen). What a
-- vendor pays and the stack size are the saved item facts (R.facts "sell:stack"): Pays(key, copper, stack)
local function Session(started)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { units = { ["6948"] = 1 }, ah = {}, vendor = {}, mat = {}, recipes = {}, bound = {}, market = {} }
    env.clock = NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    FM.InitializeSavedData()
    local r = FM.R()
    FM.StockUnits = function()
        local units = {}
        for key, n in pairs(state.units) do
            if n > 0 then units[key] = n end
        end
        return units
    end
    FM.Owned = function(key) return state.units[key] or 0, state.units[key] or 0, state.units[key] or 0, state.units[key] or 0 end
    FM.FreshUnitPrice = function(key) return state.ah[key] end
    FM.VendorUnit = function(key) return state.vendor[key] end
    FM.MaterialUnit = function(key) return state.mat[key] and { unit = state.mat[key] } or nil end
    FM.RecipeOf = function(key) return state.recipes[key] end
    FM.NeverSellable = function(key) return state.bound[key] or false end
    FM.LatestRecord = function() return nil end
    FM.ConfidenceMarket = function(key)
        return state.market[key] or { key = key, now = NOW, commodity = FM.ItemStacks(key) == true, listed = 0, listings = {} }
    end
    function state.Pays(key, copper, stack)
        r.facts = r.facts or {}
        r.facts[key] = tostring(copper) .. ":" .. tostring(stack or 20)
    end
    if started ~= false then
        H.eq(FM.PoolUpdate(), true, "the pool starts")
    end
    return FM, env, state, r
end

-- The section as plain lines: "label | value", " (red)" after a red value, "> note" for a note, false for none
local function Lines(FM, key, shift)
    local lines = FM.CostLines(key, shift)
    if not lines then return false end
    local out = {}
    for _, line in ipairs(lines) do
        local text = line.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")
        if line.kind == "note" then
            text = "> " .. text
        elseif line.value then
            text = text .. " | " .. line.value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if line.color[1] == 1 and line.color[2] == 0.2 then text = text .. " (red)" end
        end
        out[#out + 1] = text
    end
    return out
end

-- An item's pool and units held: Holds(r, state, key, units, "pool text")
local function Holds(r, state, key, units, pool)
    state.units[key] = units
    r.pool.Ada.items[key] = pool
end

H.test("cost section: bought units (case 1): what they cost each, the floor from it, the recipe only with Shift", function()
    local FM, _, state, r = Session()
    Holds(r, state, "1001", 120, "120|50400|b:" .. NOW .. ":120:50400")
    state.Pays("1001", 150, 200)
    state.ah["1001"] = 444
    state.recipes["1001"] = { key = "1001", makes = 1, reagents = { { key = "9001", n = 1 } } }
    state.mat["9001"] = 1023
    H.same(Lines(FM, "1001"), {
        "You have 120",
        "120 bought | 4s 20c each",
        "Sell at least (your cost + AH cut) | 4s 43c each",
    }, "no Material cost, no today's prices, although the item has a recipe")
    state.ah["1001"] = 442
    H.eq(Lines(FM, "1001")[3], "Sell at least (your cost + AH cut) | 4s 43c each (red)", "red at an AH price of 4s 42c")
    H.same(Lines(FM, "1001", true), {
        "You have 120",
        "120 bought | 4s 20c each",
        "Sell at least (your cost + AH cut) | 4s 43c each (red)",
        "Crafting one now costs (materials) | 10s 23c",
    }, "with Shift: the recipe, no grey explanation; no price seen: none to list it at")
end)

H.test("cost section: looted units (case 2) cost nothing; the floor is what a vendor pays, none without one", function()
    local FM, _, state, r = Session()
    Holds(r, state, "2002", 12, "12|0|l:" .. NOW .. ":12:0")
    state.Pays("2002", 500)
    state.ah["2002"] = 1538
    H.same(Lines(FM, "2002"), {
        "You have 12",
        "12 looted or gathered | no cost",
        "Sell at least (a vendor pays 5s 0c) | 5s 27c each",
    }, "the vendor's floor, white")
    H.same(Lines(FM, "2002", true), {
        "You have 12",
        "12 looted or gathered | no cost",
        "Sell at least (a vendor pays 5s 0c) | 5s 27c each",
    }, "the same with Shift")
    Holds(r, state, "2003", 12, "12|0|l:" .. NOW .. ":12:0")
    H.same(Lines(FM, "2003"), { "You have 12", "12 looted or gathered | no cost" }, "no vendor price: no Sell at least")
end)

-- FRV-423: a new player's pool starts with his whole inventory and no log line behind it; those units are not called
-- looted, and their numbers are those of looted units
H.test("cost section: units held before the pool started: their own row, the cost not known, the floor of looted ones", function()
    local FM, _, state, r = Session()
    Holds(r, state, "2004", 52, "52|0|h:0:40:0;l:" .. NOW .. ":12:0")
    state.Pays("2004", 500)
    state.ah["2004"] = 1538
    H.same(Lines(FM, "2004"), {
        "You have 52",
        "40 held before Forever Free Market | cost not known",
        "12 looted or gathered | no cost",
        "Sell at least (a vendor pays 5s 0c) | 5s 27c each",
    }, "40 held before, 12 looted after the start; the vendor's floor as for looted units")
    -- with bought units: the floor is that of the bought ones, as it is with looted units beside them
    Holds(r, state, "2005", 42, "42|6000|b:0:30:6000;h:0:12:0")
    Holds(r, state, "2006", 42, "42|6000|b:0:30:6000;l:0:12:0")
    local held, looted = Lines(FM, "2005"), Lines(FM, "2006")
    H.same(held, { "You have 42", "30 bought | 2s 0c each", "12 held before Forever Free Market | cost not known",
        "Sell at least (your cost + AH cut) | 2s 11c each" }, "30 bought, 12 held before")
    H.eq(held[4], looted[4], "the same Sell at least as with 12 looted units")
end)

H.test("cost section: crafted units (case 3): their materials each, the floor, one craft today", function()
    local FM, _, state, r = Session()
    Holds(r, state, "3003", 3, "3|27588|c:" .. NOW .. ":3:27588")
    state.Pays("3003", 3477, 1)
    state.ah["3003"] = 11000
    state.recipes["3003"] = { key = "3003", makes = 1, reagents = { { key = "9001", n = 2 } } }
    state.mat["9001"] = 4754
    H.same(Lines(FM, "3003"), {
        "You have 3",
        "3 crafted (materials) | 91s 96c each",
        "Sell at least (your cost + AH cut) | 96s 80c each",
        "Crafting one now costs (materials) | 95s 8c",
    }, "case 3")
end)

H.test("cost section: units from a vendor (case 4): the vendor's price each, no second vendor line", function()
    local FM, _, state, r = Session()
    Holds(r, state, "4004", 16, "16|11520|v:" .. NOW .. ":16:11520")
    state.Pays("4004", 200)
    state.ah["4004"] = 288
    state.vendor["4004"] = 720
    H.same(Lines(FM, "4004"), {
        "You have 16",
        "16 from a vendor | 7s 20c each",
        "Sell at least (your cost + AH cut) | 7s 58c each (red)",
    }, "case 4: red, the AH asks 2s 88c")
end)

H.test("cost section: bought and looted units (case 5): a row each, the floor from the bought ones only", function()
    local FM, _, state, r = Session()
    Holds(r, state, "5005", 11, "11|30195|b:" .. NOW .. ":9:30195;l:" .. NOW .. ":2:0")
    state.Pays("5005", 1000)
    state.ah["5005"] = 3372
    local expected = {
        "You have 11",
        "9 bought | 33s 55c each",
        "2 looted or gathered | no cost",
        "Sell at least (your cost + AH cut) | 35s 32c each (red)",
    }
    H.same(Lines(FM, "5005"), expected, "case 5")
    H.same(Lines(FM, "5005", true), expected, "with Shift: no total")
    -- shares of units: 9.107 bought and 1.895 looted show 9 and 2
    Holds(r, state, "5005", 11, "11.002|30195|b:" .. NOW .. ":9.107:30195;l:" .. NOW .. ":1.895:0")
    local lines = Lines(FM, "5005")
    H.same({ lines[2]:match("^(%d+) bought"), lines[3]:match("^(%d+) looted") }, { "9", "2" }, "whole counts that add up")
end)

H.test("cost section: units on the AH (case 6) are yours: You have N (M on the AH)", function()
    local FM, _, state, r = Session()
    Holds(r, state, "6006", 1, "1|9196|c:" .. NOW .. ":1:9196")
    r.pool.Ada.out["6006"] = "13|119548|" .. NOW .. "|c:" .. NOW .. ":13:119548"
    r.posts[1] = table.concat({ FM.Stamp(NOW - 60), "Ada", "6006", "d", FM.Enc(12000), "2", "i", "a1" }, ",")
    state.Pays("6006", 3477, 1)
    local expected = {
        "You have 14 (13 on the AH)",
        "14 crafted (materials) | 91s 96c each",
        "Sell at least (your cost + AH cut) | 96s 80c each",
        "Sold in the last 30 days | 0 of 14 (0%)",
    }
    H.same(Lines(FM, "6006"), expected, "1 in the bags and 13 posted")
    Holds(r, state, "6006", 0, nil)
    H.same(Lines(FM, "6006"), {
        "You have 13 (13 on the AH)",
        "13 crafted (materials) | 91s 96c each",
        "Sell at least (your cost + AH cut) | 96s 80c each",
        "Sold in the last 30 days | 0 of 13 (0%)",
    }, "none in the bags")
    -- an out line of before 1.105 holds units from earlier
    r.pool.Ada.out["6006"] = "13|119548.4|" .. NOW
    H.eq(Lines(FM, "6006")[2], "13 from earlier | 91s 96c each", "the old format")
end)

H.test("cost section: an item you do not have (case 7): only the rows that apply, none of them no section", function()
    local FM, _, state, r = Session()
    state.recipes["7001"] = { key = "7001", makes = 1, reagents = { { key = "9001", n = 2 } } }
    state.mat["9001"] = 4754
    H.same(Lines(FM, "7001"), { "Crafting one now costs (materials) | 95s 8c" }, "a recipe")
    r.buys = { (NOW - 3 * 86400) .. ",7002,10,4890,Ada", (NOW - 86400) .. ",7002,5,9999,Bee" }
    H.same(Lines(FM, "7002"), { "You last bought it at | 4s 89c each" }, "bought 3 days ago, not another character's")
    H.same(Lines(FM, "7002", true), { "You last bought it at | 4s 89c each" }, "with Shift")
    r.buys = { (NOW - 31 * 86400) .. ",7002,10,4890,Ada" }
    H.eq(Lines(FM, "7002"), false, "a purchase older than 30 days: no section")
    state.vendor["7003"] = 720
    H.same(Lines(FM, "7003"), { "A vendor sells it for | 7s 20c each" }, "a vendor sells it")
    H.eq(Lines(FM, "7004"), false, "none of them: no section")
    Holds(r, state, "7005", 3, "3|300|b:" .. NOW .. ":3:300")
    state.bound["7005"] = true
    H.eq(Lines(FM, "7005"), false, "an item that can never be sold: no section")
end)

H.test("cost section: the vendor's floor wins when it is higher (case 8)", function()
    local FM, _, state, r = Session()
    Holds(r, state, "8008", 10, "10|6024|c:" .. NOW .. ":8:6024;l:" .. NOW .. ":2:0")
    state.Pays("8008", 1000)
    H.same(Lines(FM, "8008"), {
        "You have 10",
        "8 crafted (materials) | 7s 53c each",
        "2 looted or gathered | no cost",
        "Sell at least (a vendor pays 10s 0c) | 10s 53c each",
    }, "10s 53c, not the cost floor's 7s 93c")
end)

H.test("cost section: the floor is the same for any listing length (case 9)", function()
    local FM, _, state, r = Session()
    Holds(r, state, "1001", 120, "120|50400|b:" .. NOW .. ":120:50400")
    state.Pays("1001", 150, 200)
    FM.GetSettings().tableSellLength = "8"
    local at8 = Lines(FM, "1001", true)
    FM.GetSettings().tableSellLength = "24"
    H.same(Lines(FM, "1001", true), at8, "the same rows")
end)

---------------------------------------------------------------- the prices to list it at (Shift, FRV-1021)

-- An item (no commodity) you hold n of at 1g each, a vendor pays 10s, so its 8h deposit is 2s; its market as given
local function Listed(n, market)
    local FM, _, state, r = Session()
    Holds(r, state, "3003", n, n .. "|" .. n * 10000 .. "|c:" .. NOW .. ":" .. n .. ":" .. n * 10000)
    state.Pays("3003", 1000, 1)
    local m = { key = "3003", now = NOW, listed = 0, listings = {}, bought = market.perDay, answers = 1 }
    for k, v in pairs(market) do m[k] = v end
    m.known = m.ladder
    state.market["3003"] = m
    return FM, m
end
-- The lines between "Sell at least" and the end
local function Prices(FM, key)
    local lines, out = Lines(FM, key, true), {}
    for i, line in ipairs(lines) do
        if i > 3 then out[#out + 1] = line end
    end
    return out
end

H.test("cost section: with Shift a price for 2, 8 and 24 hours with its Confidence, by the price rule for what you hold", function()
    local FM, market = Listed(2, { perDay = 40, usual = 20000, ladder = { { 20000, 1 } } })
    local prices = FM.ConfidencePrices("3003", 2, { market = market, cost = 10000, floor = 10000 / 0.95 })
    local expected = {}
    for i, hours in ipairs({ 2, 8, 24 }) do
        local line = prices[hours]
        expected[i] = string.format("%dh: %s (%d%% Conf.)%s", hours, (FM.FormatMoney(line.price):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), math.floor(line.chance * 100 + 0.5),
            line.late and ", not worth its deposit" or "")
    end
    H.same(Prices(FM, "3003"), expected, "three lines, no note while 8 hours are over 50%")
    H.eq(prices[8].chance > 0.5, true, "(they are)")
    H.eq(#Lines(FM, "3003"), 3, "nothing of it without Shift")
end)

H.test("cost section: the price lines say what is missing, and why the Confidence is low", function()
    local FM = Listed(2, { perDay = 2, usual = 8000, ladder = { { 8000, 9 } } })
    H.same(Prices(FM, "3003"), { "2h: no price that pays", "8h: no price that pays", "24h: no price that pays", "> above the usual price (80s 0c)" },
        "the market is under your Sell at least")
    FM = Listed(1, { perDay = 3, answers = 60, usual = 30000, ladder = { { 30000, 1 } } })
    local lines = Prices(FM, "3003")
    H.eq(lines[4], "> sellers answer faster than buyers come: 60 answers and 3 buyers a day", "8 hours are under 50%")
    FM = Listed(40, { perDay = 1, answers = 40, usual = 30000, ladder = { { 30000, 1 } } })
    lines = Prices(FM, "3003")
    H.same({ lines[1], lines[2], lines[3] }, { "2h: no price with a fair chance", "8h: no price with a fair chance", "24h: no price with a fair chance" },
        "40 units for a buyer a day")
    FM = Listed(1, { usual = 30000, ladder = { { 30000, 1 } } })
    lines = Prices(FM, "3003")
    H.eq(lines[2], "8h: 2g 99s 99c (46% Conf.), little data", "its buyers are not known")
    H.eq(lines[4], "> its buyers are not known yet", "which the note says too")
end)

H.test("cost section: the lines say that disenchanting gives more only where the market pays what it cost (FRV-1313)", function()
    local FM = Listed(1, { perDay = 40, usual = 20000, ladder = { { 20000, 9 } } })
    local info = FM.CostInfo
    local function With(gives, vendor)
        FM.CostInfo = function(key)
            local i = info(key)
            i.disenchant, i.vendorPays, i.floor, i.floorKind = gives, vendor, gives / 0.95, "disenchant"
            return i
        end
        local lines = Prices(FM, "3003")
        return lines[2]
    end
    H.eq(With(30000), "8h: disenchanting gives more", "1g 90s after the cut, 1g it cost")
    H.eq(With(30000, 25000), "8h: no price that pays", "a vendor pays more than the market too")
    FM = Listed(1, { perDay = 40, usual = 8000, ladder = { { 8000, 9 } } })
    info = FM.CostInfo
    H.eq(With(30000), "8h: no price that pays", "the market is under its cost")
end)

H.test("cost section: an item answered within minutes says so under the prices, also over 50% (FRV-1023)", function()
    local FM, market = Listed(2, { perDay = 40, usual = 20000, ladder = { { 20000, 1 } } })
    FM.AnsweredText = function(mark) return "others answer your price within minutes, seen " .. mark.hours .. "h ago (counted until 12/26 14:00)" end
    market.mark = { hours = 2, weight = 1 }
    local lines = Prices(FM, "3003")
    H.eq(FM.ConfidencePrices("3003", 2, { market = market, cost = 10000, floor = 10000 / 0.95 })[8].chance > 0.5, true, "(over 50%)")
    H.eq(lines[4], "> others answer your price within minutes, seen 2h ago (counted until 12/26 14:00)", "its reason")
end)

H.test("cost section: a longer listing that brings less than a shorter one is grey and says so", function()
    local FM = Listed(1, { perDay = 60, usual = 11500, ladder = { { 11500, 1 } } })
    FM.Deposit = function(_, _, duration) return ({ 10, 40, 5000 })[duration] end
    local lines = FM.CostLines("3003", true)
    H.eq(lines[6].text:find("^%s+24h: .* Conf%.%), not worth its deposit$") ~= nil, true, "24h: " .. lines[6].text)
    H.eq(lines[6].color[1] < 1 and lines[5].color[1] == 1, true, "grey, the 8h line is not")
end)

H.test("cost section: until the pool has started every item is one you do not have", function()
    local FM, _, state = Session(false)
    state.units["3003"] = 3
    state.recipes["3003"] = { key = "3003", makes = 1, reagents = { { key = "9001", n = 2 } } }
    state.mat["9001"] = 4754
    H.eq(FM.PoolActive(), false, "not started")
    H.same(Lines(FM, "3003"), { "Crafting one now costs (materials) | 95s 8c" }, "no You have")
end)

H.test("cost section: no line says you paid, today's prices or pcs; every value names one unit", function()
    local FM, _, state, r = Session()
    Holds(r, state, "5005", 11, "11|30195|b:" .. NOW .. ":9:30195;l:" .. NOW .. ":2:0")
    Holds(r, state, "3003", 3, "3|27588|c:" .. NOW .. ":3:27588")
    state.Pays("5005", 1000)
    state.Pays("3003", 3477, 1)
    state.recipes["3003"] = { key = "3003", makes = 1, reagents = { { key = "9001", n = 2 } } }
    state.mat["9001"] = 4754
    state.vendor["5005"] = 900
    for _, key in ipairs({ "5005", "3003" }) do
        for _, shift in ipairs({ false, true }) do
            for _, line in ipairs(Lines(FM, key, shift)) do
                H.eq(line:find("you paid", 1, true) or line:find("today's prices", 1, true) or line:find("pcs", 1, true), nil,
                    "no old wording: " .. line)
                local value = line:match(" | (.+)$")
                if value and value ~= "no cost" then
                    H.eq(value:find(" each", 1, true) ~= nil or line:find("^Crafting one now costs") ~= nil, true,
                        "a value names one unit: " .. line)
                end
            end
        end
    end
end)

-- FRV-1010: how many of your units sold, one line after what you have (or what you last bought); your last listings, which it
-- replaced (FRV-442), are no line any more, also with Shift
H.test("cost section: how many of your units sold in the last 30 days, after what you have", function()
    local FM, _, state, r = Session()
    Holds(r, state, "1001", 120, "120|50400|b:" .. NOW .. ":120:50400")
    state.Pays("1001", 150, 200)
    state.ah["1001"] = 444
    r.names["1001"], r.names["1002"] = "Heavy Leather", "Light Leather"
    r.batches["1001"] = FM.Stamp(NOW - 6000) .. ",a,3,"
    r.invoices = { table.concat({ FM.Stamp(NOW - 6000), "Ada", "seller", "Heavy Leather", "Bob", FM.Enc(360), "1", "0", "0", "0", "" }, ","),
        table.concat({ FM.Stamp(NOW - 6000), "Ada", "seller", "Light Leather", "Bob", FM.Enc(20), "1", "0", "0", "0", "" }, ",") }
    local expected = {
        "You have 120",
        "120 bought | 4s 20c each",
        "Sell at least (your cost + AH cut) | 4s 43c each",
        "Sold in the last 30 days | 360 of 480 (75%)",
    }
    H.same(Lines(FM, "1001"), expected, "360 sold, 120 left")
    local lines = Lines(FM, "1001", true)
    H.eq(lines[#lines], expected[4], "with Shift: no note under it")
    -- an item you do not have: after what you last bought
    state.vendor["1002"] = 500
    H.same(Lines(FM, "1002"), { "Sold in the last 30 days | 20 of 20 (100%)", "A vendor sells it for | 5s 0c each" },
        "all sold, before the vendor's price")
end)
