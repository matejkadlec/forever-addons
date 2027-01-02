-- ForeverFreeMarket trade/Confidence.lua's price rule (FRV-1021): the price to list units at for 2, 8 and 24 hours, each with
-- its Confidence, and what lowers a Confidence the most, in words.
-- Rules:
--   * no price is under "Sell at least"; with the market under it: "pays" (no price that pays)
--   * of the candidates the one with the most gain x Confidence; none with more units of others under it than buyers come in
--     its hours, none under 15% ("fair": no price with a fair chance), none a longer length would show a lower Confidence at
--   * one copper under a price is a candidate only for a price of others
--   * a longer listing that brings less than a shorter one says so (late)
--   * an item answered within minutes (FRV-1023): the units of others up to 2% above their cheapest price count as standing under
--     your price, as many of them as its mark weighs; its reason is said before any other
--   * buyers not known: nothing above the cheapest price of others; no price of the item known: no lines

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/sources/", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Confidence.lua" }
local NOW = 400000 -- minutes since FM.EPOCH
local KEY = "2488"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + NOW * 60
    FM.InitializeSavedData()
    FM.PlayerName = function() return "Tester" end
    FM.ItemStacks = function() return false end
    return FM
end

-- What is known of an item (FM.ConfidenceMarket's), a quiet one without listings of yours; others = its ladder
local function Market(FM, more)
    local m = { key = KEY, now = FM.EPOCH + NOW * 60, listed = 0, listings = {}, perDay = 12, bought = 12, answers = 3, usual = 20000 }
    for k, v in pairs(more) do
        if v == "none" then m[k] = nil else m[k] = v end
    end
    m.known = m.known or m.ladder
    return m
end
local FREE = { [2] = 10, [8] = 40, [24] = 120 }

-- The FRV-1015 case: Might of the Timbermaw on 23 December
local COST = 393310
local function Timbermaw(FM)
    local listing = { t = NOW - 600, unit = 498998, n = 1, sold = 0, cancelled = 1 }
    return Market(FM, { perDay = 4.7, bought = 4.3, answers = 13.0, usual = 554608, listed = 1, listings = { listing, listing },
        ladder = { { 498998, 3 }, { 498999, 2 }, { 590000, 1 }, { 659999, 1 } } })
end

H.test("price rule: the item of FRV-1015 is listed between Sell at least and 45g, never a copper under 49g 89s 98c", function()
    local FM = Load()
    local market = Timbermaw(FM)
    local floor = COST / 0.95
    local lines = FM.ConfidencePrices(KEY, 3, { market = market, cost = COST, floor = floor, deposits = { [2] = 556, [8] = 2223, [24] = 6669 } })
    local at = {}
    for i, hours in ipairs({ 2, 8, 24 }) do
        local line = lines[hours]
        at[i] = string.format("%dh %s %d%%", line.hours, tostring(line.price), line.chance * 100 + 0.5)
        H.eq(line.price >= floor and line.price < 450000, true, "between Sell at least and 45g: " .. at[i])
    end
    H.same(at, { "2h 434970 20%", "8h 434970 30%", "24h 434970 37%" }, "as measured in FRV-1015")
    H.eq(math.floor(FM.Confidence(KEY, 498997, 3, 8, { market = market, cost = COST }) * 100 + 0.5) < 10, true, "a copper under others: no chance")
end)

-- The shared cases of tests/fixtures/list_price_cases.txt: FM.ConfidencePrices gives each case's prices, as confidence_prices in
-- tools/fm_analyze.py must (FRV-1025, tests/tools/test_confidence.py)
H.test("price rule: the cases shared with the port of tools/fm_analyze.py", function()
    local FM = Load()
    local count = 0
    for text in io.lines("tests/fixtures/list_price_cases.txt") do
        local name = text:match("^case%s+(%S+)")
        if name then
            local w = {}
            for k, v in text:gmatch("(%w+)=(%S+)") do w[k] = tonumber(v) or v ~= "none" and v or nil end
            local ladder = {}
            for unit, units in tostring(w.ladder):gmatch("(%d+)x(%d+)") do
                ladder[#ladder + 1] = { tonumber(unit), tonumber(units) }
            end
            FM.MinListPrice = function() return w.least end
            local market = { key = KEY, now = FM.EPOCH + NOW * 60, listed = 0, listings = {}, commodity = w.commodity == 1,
                perDay = w.perDay, usual = w.usual, median = w.usual, bought = w.bought, answers = w.answers }
            local lines = FM.ConfidencePrices(KEY, w.units, { market = market, ladder = ladder, cost = w.cost, floor = w.floor,
                deposits = { [2] = w.d2, [8] = w.d8, [24] = w.d24 } })
            H.eq(lines == nil, text:find("nothing$") ~= nil, name .. ": lines")
            for _, hours in ipairs(lines and FM.LISTING_LENGTHS or {}) do
                local line, of = lines[hours], name .. ", " .. hours .. "h: "
                H.eq(line.price or line.why, w["p" .. hours], of .. "its price")
                H.eq(math.abs((line.chance or 0) - (w["c" .. hours] or 0)) < 1e-6, true, of .. "its Confidence " .. tostring(line.chance))
                if line.price then
                    H.eq(math.abs(line.gain - w["g" .. hours]) < 0.01, true, of .. "its gain " .. tostring(line.gain))
                end
            end
            count = count + 1
        end
    end
    H.eq(count >= 40, true, "the cases are read")
end)

H.test("price rule: Sell at least is never undercut, and a market under it leaves no price that pays", function()
    local FM = Load()
    local under = Market(FM, { usual = 9000, ladder = { { 9500, 14 }, { 9900, 2 } } })
    local lines = FM.ConfidencePrices(KEY, 2, { market = under, cost = 12000, floor = 12000 / 0.95, deposits = FREE })
    for _, hours in ipairs(FM.LISTING_LENGTHS) do
        H.same({ lines[hours].price or "none", lines[hours].why }, { "none", "pays" }, "the market stands under it, " .. hours .. "h")
    end
    -- a vendor's price as the floor: units that cost nothing are not sold for less either
    lines = FM.ConfidencePrices(KEY, 2, { market = under, floor = 12632, deposits = FREE })
    H.eq(lines[8].why, "pays", "looted units, a vendor pays more than the market")
    -- a cheapest price of others over it: the prices start at the floor
    lines = FM.ConfidencePrices(KEY, 2, { market = Market(FM, { ladder = { { 21000, 1 } } }), cost = 12000, floor = 12000 / 0.95, deposits = FREE })
    for _, hours in ipairs(FM.LISTING_LENGTHS) do
        H.eq(lines[hours].price >= 12000 / 0.95, true, "not under the floor, " .. hours .. "h")
    end
end)

H.test("price rule: the most gain x Confidence wins, one copper under the cheapest where that has it", function()
    local FM = Load()
    local market = Market(FM, { perDay = 60, bought = 60, answers = 1, usual = 20000, ladder = { { 20000, 30 }, { 26000, 9 } } })
    local opts = { market = market, cost = 5000, floor = 5000 / 0.95, deposits = FREE }
    local line = FM.ConfidencePrice(KEY, 1, 8, opts)
    H.eq(line.price, 19999, "one copper under the cheapest")
    -- it is the best of every price there is
    local function Worth(price)
        local chance = FM.Confidence(KEY, price, 1, 8, opts)
        return (chance * (0.95 * price - 5000) - (1 - chance) * 40) * chance
    end
    for price = 5264, 19999, 7 do
        if Worth(price) > Worth(19999) * 1.0001 then error("a better price than the rule's: " .. price) end
    end
    H.eq(math.abs(line.gain * line.chance - Worth(19999)) < 1e-6, true, "its gain")
end)

H.test("price rule: a price with more units of others under it than buyers come in its hours is none", function()
    local FM = Load()
    -- 6 buyers a day, 2 in 8 hours. So many units stand at 10s, the next price is 30s
    local function At(units, hours)
        local market = Market(FM, { perDay = 6, bought = 6, answers = 1, usual = 3000, ladder = { { 1000, units }, { 3000, 2 } } })
        return FM.ConfidencePrice(KEY, 1, hours, { market = market, cost = 400, floor = 400 / 0.95, deposits = FREE }).price
    end
    H.eq(At(2, 2) < 1000, true, "2 hours: half a buyer comes, two stand under the dearer price")
    H.eq(At(2, 8) > 1000, true, "8 hours: they buy the two first")
    H.eq(At(5, 8) < 1000, true, "five under it: more than the two buyers")
    H.eq(At(1, 2) > 1000, true, "one under it is never too many")
end)

H.test("price rule: your own auctions are not undercut", function()
    local FM = Load()
    -- (a ladder holds others only: what you list at 1g 50s is not in it; its count is)
    local market = Market(FM, { listed = 3, listings = { { t = NOW - 60, unit = 15000, n = 3, sold = 0, cancelled = 0 } }, usual = 20000,
        ladder = { { 20000, 1 } } })
    for _, hours in ipairs(FM.LISTING_LENGTHS) do
        local line = FM.ConfidencePrice(KEY, 1, hours, { market = market, cost = 10000, floor = 10000 / 0.95, deposits = FREE })
        H.eq(line.price ~= 14999, true, "no copper under your own price, " .. hours .. "h")
    end
end)

H.test("price rule: under 15% there is no price with a fair chance", function()
    local FM = Load()
    -- 40 units for a buyer every two days, answered all day
    local market = Market(FM, { perDay = 0.5, bought = 0.5, answers = 20, ladder = { { 20000, 1 } } })
    local lines = FM.ConfidencePrices(KEY, 40, { market = market, cost = 10000, floor = 10000 / 0.95, deposits = FREE })
    for _, hours in ipairs(FM.LISTING_LENGTHS) do
        local line = lines[hours]
        H.same({ line.price or "none", line.why, line.chance < 0.15 }, { "none", "fair", true }, hours .. "h")
    end
end)

H.test("price rule: a longer length never shows a lower Confidence, and one that brings less says so", function()
    local FM = Load()
    local market = Market(FM, { perDay = 40, bought = 40, answers = 4, ladder = { { 20000, 2 } } })
    local lines = FM.ConfidencePrices(KEY, 2, { market = market, cost = 18000, floor = 18000 / 0.95, deposits = { [2] = 100, [8] = 400, [24] = 9000 } })
    H.eq(lines[24].price ~= nil and lines[24].gain < lines[8].gain, true, "(a day's deposit eats it)")
    H.eq(lines[24].late, true, "24h is not worth its deposit")
    H.eq(lines[2].late, nil, "nothing is shorter than 2h")
    for _, m in ipairs({ market, Timbermaw(FM), Market(FM, { perDay = 6, usual = 30000, ladder = { { 10000, 5 }, { 30000, 2 } } }) }) do
        for _, cost in ipairs({ 3000, 9000, 18000 }) do
            local shown = 0
            for _, hours in ipairs(FM.LISTING_LENGTHS) do
                local line = FM.ConfidencePrice(KEY, 2, hours, { market = m, cost = cost, floor = cost / 0.95, deposits = FREE })
                if line.price then
                    H.eq(line.chance >= shown, true, "at least the shorter one's")
                    shown = line.chance
                end
            end
        end
    end
end)

H.test("price rule: a commodity goes under the cheapest of others or at the week's middle price, whichever pays more", function()
    local FM = Load()
    FM.ItemStacks = function() return true end
    local function At(median, cheapest, floor)
        local market = Market(FM, { commodity = true, perDay = 300, median = median, bought = "none", answers = "none", usual = "none",
            ladder = cheapest and { { cheapest, 40 }, { cheapest + 5, 900 } } or {} })
        local line = FM.ConfidencePrice(KEY, 20, 8, { market = market, cost = floor and floor * 0.95, floor = floor, deposits = { [8] = 1 } })
        return line.price or line.why
    end
    H.eq(At(1000, 900, 500), 899, "the middle price is dearer: one copper under others")
    H.eq(At(1000, 1020, 900), 1019, "a little over it brings more where the profit is thin")
    H.eq(At(1000, 1600, 500), 1000, "far over it: the middle price")
    H.eq(At(1000, nil, 500), 1000, "none listed: the middle price")
    H.eq(At(1000, 900, 950), "pays", "both under Sell at least")
end)

H.test("price rule: units without a known cost count the whole price, with or without a vendor's floor", function()
    local FM = Load()
    local market = Market(FM, { ladder = { { 20000, 1 } } })
    local line = FM.ConfidencePrice(KEY, 1, 8, { market = market, deposits = FREE })
    local chance = FM.Confidence(KEY, line.price, 1, 8, { market = market })
    H.eq(math.abs(line.gain - (chance * 0.95 * line.price - (1 - chance) * 40)) < 1e-6, true, "95% of the price is its gain")
    H.eq(line.price, 19999, "no floor: no steps from one, under others or the usual price only")
    H.eq(FM.ConfidencePrice(KEY, 1, 8, { market = market, floor = 6000, deposits = FREE }).price >= 6000, true, "a vendor's price as its floor")
end)

H.test("price rule: buyers not known: one copper under others and little data; no price known at all: no lines", function()
    local FM = Load()
    local line = FM.ConfidencePrice(KEY, 1, 8, { market = Market(FM, { perDay = "none", ladder = { { 15000, 1 } } }), cost = 5000,
        floor = 5000 / 0.95, deposits = FREE })
    H.same({ line.price, line.little }, { 14999, true }, "not the dearest price, which has the same chance")
    H.eq(FM.ConfidencePrice(KEY, 1, 8, { market = Market(FM, { perDay = "none", ladder = {} }), cost = 5000, floor = 5000 / 0.95,
        deposits = FREE }).price, 20000, "none listed: the usual price")
    H.eq(FM.ConfidencePrices(KEY, 1, { market = Market(FM, { usual = "none", ladder = {} }), cost = 5000, floor = 5264 }), nil, "no lines")
end)

H.test("price rule: what is known of an item holds its prices last seen, however old, for the prices alone", function()
    local FM = Load()
    local r = FM.R()
    r.items[KEY] = { d = "" }
    r.last = { t = FM.Now() - 5 * 3600, fp = { [KEY] = "x:1:" .. FM.Enc(15000) .. ":3" } }
    local m = FM.ConfidenceMarket(KEY, FM.Now())
    H.eq(m.ladder, nil, "5 hours old: no view the Confidence counts")
    H.same(m.known, { { 15000, 1 } }, "the prices to go under")
    r.last.source = "pack"
    H.same(FM.ConfidenceMarket(KEY, FM.Now()).known, { { 15000, 1 } }, "the Market Data's too")
    r.last.t, r.last.source = FM.Now() - 600, nil
    m = FM.ConfidenceMarket(KEY, FM.Now())
    H.eq(m.known, m.ladder, "a view is both")
end)

---------------------------------------------------------------- what lowers it the most

local function Reason(FM, i)
    local _, parts = FM.ConfidenceOf(i, 8)
    return (FM.ConfidenceReason({ parts = parts, i = i }) or "none"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

H.test("confidence reason: the part that lowers it the most, in words", function()
    local FM = Load()
    local base = { units = 1, listed = 0, perDay = 30, bought = 30, answers = 1, price = 10000, usual = 10000, unsold = 0, cost = 9000 }
    local function With(more)
        local i = {}
        for k, v in pairs(base) do i[k] = v end
        for k, v in pairs(more) do i[k] = v end
        return (Reason(FM, i))
    end
    H.eq(With({ units = 2, listed = 1, perDay = 4 }), "few buyers: about 4 a day for your 3 units", "load")
    H.eq(With({ perDay = 0.4, bought = 1 }), "few buyers: about under 1 a day for your 1 unit", "one unit")
    H.eq(With({ bought = 4, answers = 13 }), "sellers answer faster than buyers come: 13 answers and 4 buyers a day", "race")
    H.eq(With({ price = 20000 }), "above the usual price (1g 0s 0c)", "over")
    H.eq(With({ unsold = 2 }), "2 of your listings at this price did not sell in the last 3 days", "unsold")
    H.eq(With({ under = 9, at = 0 }), "9 units of others are cheaper", "view")
    H.eq(With({ under = 1, at = 0 }), "1 unit of others is cheaper", "view, one")
    H.eq(With({ price = 200000, usual = 200000, cost = 110000 }), "a profit of 8g 0s 0c a unit seldom lasts: others go under it", "gain")
    H.eq(With({ under = 0, at = 0 }), "none", "a profit of 5s lowers it by a point: no reason")
    H.eq((Reason(FM, { units = 1, price = 100 })), "its buyers are not known yet", "no buyers known")
    H.eq((Reason(FM, { commodity = true, units = 1, perDay = 900, price = 200, median = 100 })), "above the usual price (1s 0c)", "a commodity")
end)

---------------------------------------------------------------- an item answered within minutes (FRV-1023)

-- Might of the Timbermaw on 23 December, 14:06
local function Answered(mark)
    return function(FM, more)
        local m = Market(FM, { perDay = 3.3, bought = 3.3, answers = 10, usual = 554608,
            ladder = { { 428997, 3 }, { 428998, 1 }, { 448998, 2 }, { 498998, 3 } }, mark = mark })
        for k, v in pairs(more or {}) do m[k] = v end
        return m
    end
end
local function Mark(FM, hours, weight)
    local t = FM.EPOCH + NOW * 60 - hours * 3600
    return { t = t, hours = hours, signs = 1, weight = weight, till = t + 72 * 3600 }
end
local TIMBER = { [2] = 556, [8] = 2223, [24] = 6669 }

H.test("answered within minutes: no price stands while more units near the cheapest one are there than buyers come", function()
    local FM = Load()
    FM.AnsweredText = function(mark) return "others answer your price within minutes, seen " .. mark.hours .. "h ago" end
    local function Lines(mark, more)
        return FM.ConfidencePrices(KEY, 1, { market = Answered(mark)(FM, more), cost = COST, floor = COST / 0.95, deposits = TIMBER })
    end
    local free, marked = Lines(nil), Lines(Mark(FM, 2, 1))
    for i, hours in ipairs(FM.LISTING_LENGTHS) do
        H.same({ free[hours].price, math.floor(free[hours].chance * 100 + 0.5) }, { 428996, ({ 36, 50, 58 })[i] }, "no mark: a copper under others, " .. hours .. "h")
        H.same({ marked[hours].price, marked[hours].why }, { nil, "mark" }, "marked: none, by the mark alone (FRV-1358), " .. hours .. "h")
        H.eq(FM.ConfidenceWhy(marked[hours]), "others answer your price within minutes, seen 2h ago", "why, " .. hours .. "h")
    end
    -- half of the four: two, as many as 3.3 buyers a day take in 24 hours, not in 8
    local half = Lines(Mark(FM, 48, 0.5))
    H.same({ half[8].price, half[24].price ~= nil }, { nil, true }, "at half its weight a day's buyers take them")
    H.eq(half[24].chance < free[24].chance, true, "at a lower Confidence: " .. half[24].chance)
    H.eq(FM.ConfidenceWhy(half[24]), "others answer your price within minutes, seen 48h ago", "said while it counts")
    -- enough buyers for them
    local many = Lines(Mark(FM, 2, 1), { perDay = 40, bought = 40 })
    H.eq(many[8].price ~= nil, true, "13 buyers in 8 hours take the four")
end)

H.test("answered within minutes: what the Confidence counts, and an item without a mark as before", function()
    local FM = Load()
    local opts = { cost = COST }
    local function At(price, mark, more)
        opts.market = Answered(mark)(FM, more)
        local chance, _, i = FM.Confidence(KEY, price, 1, 8, opts)
        return i, chance
    end
    local full = Mark(FM, 2, 1)
    H.same({ At(428996).under, At(428996).at, At(428996).mark }, { 0, 0 }, "no mark: nobody is cheaper")
    H.same({ At(428996, full).under, At(428996, full).at, At(428996, full).mark }, { 4, 0, full }, "marked: the four within 2%")
    H.same({ At(428997, full).under, At(428997, full).at }, { 4, 0 }, "at their price: they count once")
    H.same({ At(448998, full).under, At(448998, full).at, At(448998, full).mark }, { 4, 2, full }, "above them all four are cheaper anyway")
    local half = Mark(FM, 48, 0.5)
    H.same({ At(428997, half).under, At(428997, half).at }, { 2, 1.5 }, "half of them, the rest stays at the price")
    local _, free = At(428996)
    local _, marked = At(428996, full)
    local _, later = At(428996, half)
    H.eq(marked < later and later < free, true, "the Confidence: " .. marked .. " < " .. later .. " < " .. free)
    H.eq(math.abs(marked - FM.Confidence(KEY, 428996, 1, 8, { market = Answered()(FM), cost = COST,
        ladder = { { 428000, 4 }, { 448998, 2 }, { 498998, 3 } } })) < 1e-9, true, "that of four cheaper ones")
    -- nobody listed, or a listing for later: nothing to count
    H.same({ At(428996, full, { ladder = {} }).under, At(428996, full, { ladder = {} }).mark }, { 0 }, "none listed")
    opts.ladder = false
    H.same({ At(428996, full).under, At(428996, full).mark }, {}, "a listing that goes up later")
end)
