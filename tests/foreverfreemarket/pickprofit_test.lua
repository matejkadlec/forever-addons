-- ForeverFreeMarket trade/picks/: the Profit's % of a craft of an item holds for what a unit of its batch is expected to bring
-- (FRV-957).
-- Rules:
--   * expected of a unit = Confidence x (95% of the price - its cost) - (1 - Confidence) x its deposit, at the listing of that many
--     units; it must reach P % of what a unit costs. The batch is cut to the most units at which it does
--   * not even one craft: no pick, and why. Units of it you hold are then listed alone
--   * the amount per pick and "one is enough / both" stay: one enough and the amount reached, the batch stays whole
--   * commodities, a number you set and a pick you crafted of already keep their units; without the % nothing changes
--   * in a risen market a unit counts at the price for as many as are left
--   * the tooltip names the units, the whole batch and what a unit needs and brings

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" }
local B = F.Base36
local NOW_MINUTES = 400000
local CUT = 0.95
local WHY = "earns under your minimum profit per item once the unsold units and their deposits count: "

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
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

-- The AddOn with these crafts: { key, cost, sell, dep (of 8h), sold (units bought per 6h: a batch of a sixth of a day's), makes,
-- held, steps (the material's price rises by this much a craft), row (more fields of its row) }. Its own sales of a whole batch
-- are known. settings: of the Picks row; q(key, units, cost) = the Confidence of a listing, nil: as FM.Confidence has it
local function World(items, settings, q)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.SoldBefore(FM)
    FM.InitializeSavedData()
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula, s.tableInvestPicks = false, "ppg", 5
    for name, value in pairs(settings or {}) do s[name] = value end
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 2000000 end -- 200g over 5 places: a pick of 36g at most, which must bring 36s
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    local w = { FM = FM, env = env, rows = {}, asked = 0 }
    local by = {}
    for i, e in ipairs(items) do
        by[e.key] = e
        FM.R().items[e.key] = { d = Records(e.sold or 27, e.sell) }
        local makes = e.makes or 1
        w.rows[i] = { key = e.key, craft = { makes = makes, prof = "lw", recipe = "Recipe " .. e.key, profName = "Leatherworking" }, learned = true,
            sell = e.sell, usual = e.sell, cost = e.cost * makes, profit = (e.sell * CUT - e.cost) * makes, qty = 50, own = 0, sold12 = 2000,
            parts = { { key = "9" .. e.key, n = 1, unit = e.cost * makes, src = "ah" } } }
        for name, value in pairs(e.row or {}) do w.rows[i][name] = value end
    end
    FM.Owned = function(key) local n = by[tostring(key)] and by[tostring(key)].held or 0 return n, n, 0 end
    FM.ItemStacks = function(key) return by[key] ~= nil and by[key].stacks == true end
    FM.Deposit = function(key, n, duration) return (n or 1) * (by[key] and by[key].dep or 100) * ({ 0.25, 1, 3 })[duration] end
    if q then
        FM.PickLength = function(row, n, _, cost, o)
            w.asked = w.asked + 1
            local dep, price = FM.Deposit(row.key, 1, 2), o.at or row.listAt or row.sell
            return { hours = 8, price = price, q = q(row.key, n, cost), dep = dep, dep8 = dep, line = { hours = 8, parts = {}, i = { price = price } } }
        end
    end
    -- Its plan: the picks by item and the pass's output. more: of the pass's context (set, carry)
    function w.Plan(more)
        local out, done = { crafts = w.rows }, false
        local ctx = { view = { Get = function(key)
            local e = by[key]
            if e then return { ladder = { { e.sell + 1, 50 } }, qty = 50, own = 0 } end
            e = by[key:sub(2)]
            if not e then return nil end
            local ladder, makes = {}, e.makes or 1
            for i = 1, e.steps and 100 or 1 do ladder[i] = { e.cost * makes + (i - 1) * (e.steps or 0), e.steps and 1 or 100000 } end
            return { ladder = ladder, qty = 100000, own = 0 }
        end }, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }
        for name, value in pairs(more or {}) do ctx[name] = value end
        FM.ComputePicks(out, ctx, function() done = true end)
        env.FlushTimers()
        H.eq(done, true, "(the plan is made)")
        local picks = {}
        for _, p in ipairs(out.picks) do picks[p.key] = p end
        return picks, out
    end
    return w
end

-- What a unit is expected to bring
local function Brings(q, price, cost, dep) return q * (price * CUT - cost) - (1 - q) * dep end

local function Note(pick, text)
    for _, l in ipairs(pick.reasons) do
        if l[1] == "n" and Plain(l[2]):find(text, 1, true) then return Plain(l[2]) end
    end
end

---------------------------------------------------------------- the headband

-- A cost of 33s 55c, a margin of 5s 95c, 182 buyers of 8h, a deposit of 5s 80c: 10% is 3s 35.5c
local HEADBAND = { key = "401", cost = 3355, sell = 4158, dep = 580, sold = 137 }

H.test("profit %: the headband of 5s 95c margin and 5s 80c deposit is not planned at its whole batch of 91", function()
    -- its market: 548 buyers a day, sellers that answer a price 2500 times a day, others at a copper more, its usual price
    local function Market(w)
        local read = w.FM.ConfidenceMarket
        function w.FM.ConfidenceMarket(key, now)
            local m = read(key, now)
            m.perDay, m.bought, m.answers, m.usual, m.ladder = 548, 548, 2500, 4158, { { 4159, 400 } }
            m.known = m.ladder
            return m
        end
        return w
    end
    local p = Market(World({ HEADBAND }, { tableProfitPctOn = false, tableProfitManual = true, tableProfitAmount = 1 })).Plan()["401"]
    H.same({ p.listUnits, p.listAt }, { 91, 4158 }, "without the %: all of them, a copper under others")
    H.eq(p.expected / 91 < 335.5, true, "each expected to bring " .. p.expected / 91)
    local w = Market(World({ HEADBAND }))
    local less = w.Plan()["401"]
    H.eq(less.listUnits < 91 and less.conf > p.conf, true, "10%: " .. less.listUnits .. " at " .. less.conf .. ", the 91 at " .. p.conf)
    H.eq(less.expected / less.listUnits >= 335.5, true, "each expected to bring " .. less.expected / less.listUnits)
    -- at a Confidence known for each size, 75% for the 91: 78% x 5s 95c - 22% x 5s 80c = 3s 36c
    w = World({ HEADBAND }, nil, function(_, n) return n <= 24 and 0.78 or 0.75 end)
    p = w.Plan()["401"]
    H.eq(p.listUnits, 24, "24 of the 91")
    H.eq(math.abs(p.expected / 24 - Brings(0.78, 4158, 3355, 580)) < 1e-6, true, "each " .. p.expected / 24)
    H.eq(Plain(table.concat(p.steps, "; ")):find("list at 41s 58c", 1, true) ~= nil, true, "its steps: " .. Plain(table.concat(p.steps, "; ")))
end)

---------------------------------------------------------------- the size

H.test("profit %: a batch that holds stays whole, one that does not is cut to the most units that hold, or is none", function()
    local at = 0
    local w = World({ { key = "401", cost = 10000, sell = 20000 } }, nil, function(_, n) at = math.max(at, n) return 0.9 - n * 0.01 end)
    H.eq(w.Plan()["401"].listUnits, 18, "a wide margin: all 18 (72% sell)")
    H.eq(w.asked < 20, true, "one listing looked at a time, " .. w.asked)
    -- 11g 40s after the cut on 10g, a deposit of 1s: 72% bring 9s 80c, 73.4% are needed for 10s
    w = World({ { key = "401", cost = 10000, sell = 12000 } }, nil, function(_, n) return 0.9 - n * 0.01 end)
    local p, out = w.Plan()["401"], nil
    H.eq(p.listUnits, 16, "cut to 16")
    H.eq(Brings(0.74, 12000, 10000, 100) >= 1000 and Brings(0.73, 12000, 10000, 100) < 1000, true, "(17 do not)")
    -- 55% at best
    w = World({ { key = "401", cost = 10000, sell = 12000 } }, nil, function(_, n) return 0.6 - n * 0.01 end)
    p, out = w.Plan()
    H.eq(p["401"], nil, "none")
    H.eq(Plain(out.pickWhy["401"]), WHY .. "7s 85c a unit expected, 10% = 10s 0c", "its reason")
end)

H.test("profit %: the cut is the same as trying every size, with dearer materials, units held and several a craft", function()
    local seed = 7
    local function Random(n) seed = (seed * 16807) % 2147483647 return seed % n end
    local cut, none, whole = 0, 0, 0
    for _ = 1, 6 do
        local items = {}
        for i = 1, 12 do
            local cost = 2000 + Random(9000)
            items[i] = { key = tostring(400 + i), cost = cost, sell = math.floor(cost * (1.2 + Random(30) / 100)), dep = 50 + Random(500),
                sold = 27 + Random(90), makes = ({ 1, 1, 2, 5 })[1 + Random(4)], steps = ({ nil, 0, 20, 60 })[1 + Random(4)],
                fall = (2 + Random(12)) / 1000, best = 0.55 + Random(43) / 100 }
        end
        local by = {}
        for _, e in ipairs(items) do by[e.key] = e end
        local function Q(key, n) return math.max(0.01, by[key].best - by[key].fall * n) end
        local w = World(items, nil, Q)
        local picks, out = w.Plan()
        local free = World(items, { tableProfitPct = 0 }, Q)
        local all = free.Plan()
        for _, e in ipairs(items) do
            local p = picks[e.key]
            -- what n crafts bring a unit, and need
            local function Holds(runs)
                local value = 0
                for i = 1, runs do value = value + e.cost * e.makes + (i - 1) * (e.steps or 0) end
                local n = runs * e.makes
                local q = Q(e.key, n)
                return q >= 0.15 and Brings(q, e.sell, value / n, e.dep) >= 0.1 * value / n - 1e-6
            end
            if p then
                local runs = p.runs
                H.eq(Holds(runs), true, e.key .. ": " .. runs .. " crafts hold")
                if Note(p, "more are expected") then
                    cut = cut + 1
                    H.eq(Holds(runs + 1), false, e.key .. ": one more craft than " .. runs .. " does not")
                    H.eq(all[e.key] == nil or all[e.key].runs > runs, true, e.key .. ": fewer than without the %")
                else
                    whole = whole + 1
                end
            elseif Plain(out.pickWhy[e.key]):find(WHY, 1, true) then
                none = none + 1
                H.eq(Holds(1), false, e.key .. ": not one craft")
            end
        end
    end
    H.eq(cut >= 10 and none >= 3 and whole >= 3, true, "(each case: " .. cut .. " cut, " .. none .. " none, " .. whole .. " whole)")
end)

H.test("profit %: units you hold are listed with fewer new ones, alone when not one new one holds", function()
    local function Q(_, n) return 0.9 - n * 0.01 end
    local p = World({ { key = "401", cost = 10000, sell = 12000, held = 6 } }, nil, Q).Plan()["401"]
    H.same({ p.kind, p.listUnits, p.made }, { "craft", 16, 10 }, "the 6 and 10 new ones")
    local picks, out = World({ { key = "401", cost = 10000, sell = 12000, held = 6 } }, nil, function() return 0.6 end).Plan()
    p = picks["401"]
    H.same({ p and p.kind, p and p.listUnits }, { "stock", 6 }, "the 6 alone, not " .. Plain(out.pickWhy["401"]))
end)

---------------------------------------------------------------- the rest of the Profit

H.test("profit %: the amount per pick and its logic stay", function()
    local item = { key = "401", cost = 10000, sell = 12000 } -- 14s a unit: 18 make 2g 52s, 16 make 2g 24s
    local function Q(_, n) return 0.9 - n * 0.01 end
    local function Units(settings)
        local picks, out = World({ item }, settings, Q).Plan()
        return picks["401"] and picks["401"].listUnits or Plain(out.pickWhy["401"])
    end
    H.eq(Units({ tableProfitPctOn = false, tableProfitManual = true, tableProfitAmount = 24000 }), 18, "the amount alone")
    H.eq(Units({ tableProfitManual = true, tableProfitAmount = 24000, tableProfitLogic = "either" }), 18, "one is enough: 18 make the 2g 40s")
    H.eq(Units({ tableProfitManual = true, tableProfitAmount = 30000, tableProfitLogic = "either" }), 16, "they do not make 3g: the %")
    H.eq(Units({ tableProfitManual = true, tableProfitAmount = 20000, tableProfitLogic = "both" }), 16, "both: 16 make the 2g")
    H.eq(Units({ tableProfitManual = true, tableProfitAmount = 24000, tableProfitLogic = "both" }),
        "it earns 2g 24s 0c on its 16 units, under 2g 40s 0c per pick", "both: 16 do not make 2g 40s")
    H.eq(Units({ tableProfitPct = 0 }), 18, "0%: only no loss")
end)

H.test("profit %: neither one enough: the reason names both", function()
    local picks, out = World({ { key = "401", cost = 10000, sell = 12000 } }, { tableProfitManual = true, tableProfitAmount = 90000,
        tableProfitLogic = "either" }, function() return 0.6 end).Plan()
    H.eq(picks["401"], nil, "no pick")
    H.eq(Plain(out.pickWhy["401"]), WHY .. "8s 0c a unit expected, 10% = 10s 0c, and under 9g 0s 0c per pick", "both")
end)

H.test("profit %: a commodity, a number you set and a pick you crafted of keep their units", function()
    local function Q(_, n) return 0.9 - n * 0.01 end
    local item = { key = "401", cost = 10000, sell = 12000 }
    local w = World({ { key = "401", cost = 10000, sell = 12000, stacks = true, sold = 300 } }, nil, function() return 0.6 end)
    local p, out = w.Plan()
    H.eq(p["401"] ~= nil and p["401"].listUnits > 1, true, "a commodity whose units bring 8s of 10s: " .. Plain(out.pickWhy["401"]))
    w = World({ item }, nil, Q)
    p = w.Plan({ set = { { key = "401", from = "craft", n = 30, since = w.env.clock, at = w.env.clock, held = 0, pos = 1 } } })["401"]
    H.same({ p.listUnits, p.amountSet }, { 30, true }, "your 30")
    -- an automatic plan: the target of the plan before
    local function Carried(crafted)
        w = World({ { key = "401", cost = 10000, sell = 12000, held = crafted } }, nil, Q)
        w.FM.CraftedSince = function() return crafted end
        return w.Plan({ carry = { ["401"] = { target = 18, since = 1, held = 0 } } })["401"]
    end
    p = Carried(4)
    H.same({ p.listUnits, p.target }, { 18, 18 }, "4 of 18 crafted: the 14 left stay")
    p = Carried(0)
    H.same({ p.listUnits, p.target, p.targetWhole }, { 16, 16, 18 }, "none crafted yet: 16, the plan's own number kept for later")
end)

H.test("profit %: in a risen market a unit counts at the price for as many as are left", function()
    -- 1g 50s now over a history of 1g, 70 buyers in 8 hours: for 18 units one counts at less than for the 13 whose Confidence
    -- (59%) brings 40% of 70s
    local item = { key = "401", cost = 7000, sell = 12500, row = { sellSrc = "blend", capped = 15000, history = 10000, buyers8 = 70, listAt = 12500 } }
    local w = World({ item }, { tableProfitPct = 40 }, function(_, n) return 0.98 - n * 0.03 end)
    local p, out = w.Plan()
    p = p["401"]
    H.eq(p ~= nil, true, "a pick, not " .. Plain(out.pickWhy["401"]))
    H.eq(Note(p, "more are expected") ~= nil and p.listUnits < 18, true, "cut to " .. p.listUnits)
    local row = w.rows[1]
    H.eq(w.FM.CountAt(row, 18) < w.FM.CountAt(row, p.listUnits), true, "(18 count at less)")
    H.eq(p.marketAt, w.FM.CountAt(row, p.listUnits), "what a unit counts at: for " .. p.listUnits)
end)

---------------------------------------------------------------- the texts

H.test("profit %: the tooltip names the units, the whole batch, what a unit needs and what these bring", function()
    local p = World({ { key = "401", cost = 10000, sell = 12000 } }, nil, function(_, n) return 0.9 - n * 0.01 end).Plan()["401"]
    H.eq(Note(p, "more are expected"), "16 of the 18 units: more are expected to bring under your minimum profit per item (10% = 10s 0c a unit), "
        .. "the unsold ones and their deposits counted; these bring 10s 10c", "its Room section")
    p = World({ { key = "401", cost = 10000, sell = 20000 } }, nil, function(_, n) return 0.9 - n * 0.01 end).Plan()["401"]
    H.eq(Note(p, "more are expected"), nil, "none for a whole batch")
end)
