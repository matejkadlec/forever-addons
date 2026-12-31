-- ForeverFreeMarket trade/picks/: the Picks formula (FRV-368, designed and measured in FRV-366) and its dropdown
-- (FRV-369, ui/table/FilterRow.lua).
-- Rules:
--   * a pick's time (FM.PickSeconds): fixed seconds and seconds that grow with its size. Stock and "Stock, wait": 25 s
--     for its listing; a flip and a vendor resell: 80 s for the item bought + 25 s; a craft: 80 s per material bought on
--     the AH (vendor materials none) + 95 s + 25 s, and each craft's cast + 0.5 s (with the materials it crafts itself;
--     13 s when the client does not tell the cast) grows; a recipe to learn: + 60 s. The mails grow: 6 s per unit of an
--     item, 18 s for a commodity
--   * the order: score / (gold^(1 - theta) x seconds^theta), the gold at least a quarter of one share; theta 0 = Maximize
--     PPG (the plan of 1.102), 0.5 = Optimized profit (the default), 1 = Maximize PPH. Optimized profit's rate is the
--     geometric mean of the other two
--   * the count (FM.PicksCount with theta over 0): among the counts that fill every place, the highest total /
--     (240 + the plan's seconds)^theta, the fewest places on a tie; then the spread rule as before; "time" when one more
--     place would have been filled. theta 0 or nil: the count of FRV-268 unchanged (pickscount_test.lua)
--   * the setting tablePicksFormula is the character's (Settings scope), any unknown value reads as "optimized"; the plan
--     log names each plan's formula as its 12th field; the dropdown saves a choice and plans again once, the entry
--     already chosen plans nothing
--   * a change of the formula plans with the formula chosen, whatever was chosen before and also while the pass of the
--     change before still runs: the plan is the one Refresh gives with it (FRV-480); Maximize PPG never names "time"

local H = require("harness")
local F = require("fixtures")

local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/" }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000 -- copper per gold

---------------------------------------------------------------- a pick's time

local function Load(files)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or PICK_FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    H.AutoRefresh(FM, true) -- Auto-refresh on: an edit plans the others again (off: heldplan_test.lua)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    return FM, env
end

H.test("picks formula: a pick's time by kind, an item's mails against a commodity's", function()
    local FM = Load()
    FM.CraftSeconds = function(craft) return craft.spell == "known" and 3.5 or nil end
    H.same({ FM.PickSeconds({ kind = "stock", listUnits = 10 }) }, { 25, 60 }, "Stock of an item: its listing, a mail per unit")
    H.same({ FM.PickSeconds({ kind = "stock", listUnits = 40, commodity = true }) }, { 25, 18 }, "a commodity: 3 mails")
    H.same({ FM.PickSeconds({ kind = "stock", wait = {}, listUnits = 4 }) }, { 25, 24 }, "Stock, wait: as Stock")
    H.same({ FM.PickSeconds({ kind = "flip", listUnits = 5 }) }, { 105, 30 }, "a flip: its item bought and listed")
    H.same({ FM.PickSeconds({ kind = "vendor", listUnits = 20, commodity = true }) }, { 105, 18 }, "a vendor resell")
    -- a craft of two AH materials (pick.buys holds only those: a vendor material is no AH buy), 6 crafts of 3.5 s
    local craft = { kind = "craft", listUnits = 6, runs = 6, buys = { { key = "900" }, { key = "901" } } }
    local c = { row = { craft = { spell = "known" }, parts = { { key = "900", src = "ah" }, { key = "901", src = "ah" },
        { key = "902", src = "vendor" } } } }
    H.same({ FM.PickSeconds(craft, c) }, { 2 * 80 + 95 + 25, 6 * 3.5 + 6 * 6 }, "a craft: 2 AH materials, 6 casts, 6 mails")
    craft.kind = "wait"
    H.same({ FM.PickSeconds(craft, c) }, { 280, 57 }, "Craft and wait: as a craft")
    -- a material it crafts itself: 2 per craft, each a 2 s cast (FM.CraftRowSeconds)
    c.row.parts[3] = { key = "903", src = "craft", secs = 2, makes = 1, n = 2, parts = {} }
    craft.kind = "craft"
    H.same({ FM.PickSeconds(craft, c) }, { 280, 6 * (3.5 + 2 * 2) + 36 }, "its own material's casts grow with it")
    -- a recipe to learn: as its craft, and the learning
    craft.kind = "learn"
    H.same({ FM.PickSeconds(craft, c) }, { 280 + 60, 6 * 7.5 + 36 }, "a recipe to learn")
    -- a cast time the client does not tell: 12.5 s + 0.5 s
    c.row.craft.spell = "unknown"
    craft.kind, craft.buys = "craft", {}
    H.same({ FM.PickSeconds(craft, c) }, { 95 + 25, 6 * (13 + 4) + 36 }, "13 s a craft, no AH material")
    H.same({ FM.PickSeconds({ kind = "craft", runs = 2, listUnits = 2 }) }, { 120, 2 * 13 + 12 }, "no candidate: 13 s")
end)

---------------------------------------------------------------- the order and the plan

-- Four deep scan records, 6h apart, each with `perInterval` units bought at the lowest price `minPrice`
local function Records(perInterval, minPrice)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(minPrice or 10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The small slow craft: sells at 1g, one material of 10s a craft, a cast of 60 s; 43 circulate a day: 11 crafts
local function SlowCraft()
    return { key = "100", craft = { makes = 1, prof = "lw", recipe = "Recipe 100", profName = "Leatherworking", spell = "slow" },
        learned = true, sell = 10000, usual = 10000, cost = 1000, profit = 8500, qty = 50, own = 0, sold12 = 21.5,
        parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- The large quick flip: a Buy-out of all 13 for 8g 30s, its usual price 1g (flips_test.lua's market)
local FLIP_LADDER = { { 6000, 3 }, { 6500, 10 } }
local function QuickFlip(FM)
    local st = { u72 = 10000, buyers = 108, listed72 = 13, swing = 0.3, fresh = true, conf = 0.8, floor = 100 }
    local row = FM.FlipRule(FLIP_LADDER, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "810", st, row.U, 13, 0, 20
    return row
end

-- One plan of the two with this formula and count set by hand (ctxFormula: the plan's own, as an edit's ReplanContext
-- passes it); returns the picks by key, the plan and FM
local function PlanOf(formula, slots, gold, ctxFormula)
    local FM, env = Load()
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tableInvestPicks, s.tablePicksFormula = false, slots, formula
    env.GetMoney = function() return gold end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.CraftSeconds = function(craft) return craft.spell == "slow" and 60.5 or nil end -- a cast of 60 s and the gap
    FM.R().items["100"] = { d = Records(27) }
    FM.R().items["810"] = { d = Records(27, 8000) }
    local view = { t = env.clock - 60, Get = function(key)
        if key == "810" then return { ladder = FLIP_LADDER, qty = 13, own = 0 } end
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    local out = { crafts = { SlowCraft() }, flips = { QuickFlip(FM) } }
    local done = false
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
        formula = ctxFormula }, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    local byKey = {}
    for _, p in ipairs(out.picks) do byKey[p.key] = p end
    return byKey, out, FM
end

-- 20g of gold, a budget of 90% of it (18g) in one place: its share is all of the budget, the order's floor a quarter of
-- that (4g 50s). The craft invests 1g 10s for about 4g 91s of score in 931.5 s (200 s fixed: 80 for its material bought,
-- 95 + 25; 11 crafts of 60.5 s and 11 mails); the flip 8g 30s for about 2g 36s in 183 s (80 + 25, 13 mails). By gold the
-- craft leads (4g 91s over the floor of 4g 50s against 2g 36s over 8g 30s), by time the flip (2g 36s in 183 s against
-- 4g 91s in 931.5 s)
H.test("picks formula: Maximize PPG orders by gold, Maximize PPH by time, Optimized profit between them", function()
    local rates = {}
    for _, formula in ipairs({ "ppg", "optimized", "pph" }) do
        local picks, out = PlanOf(formula, 1, 20 * G)
        local craft, flip = picks["100"], picks["810"]
        H.eq(craft and flip and true, true, formula .. ": both are in the list")
        H.same({ craft.secsFixed, craft.secsGrow, flip.secsFixed, flip.secsGrow }, { 200, 11 * 60.5 + 66, 105, 78 },
            formula .. ": their seconds")
        H.eq(craft.secs, craft.secsFixed + craft.secsGrow, "a pick's seconds")
        H.same({ out.pickPlan, out.pickSlots, out.pickFormula }, { 1, 1, formula }, formula .. ": one pick, the count set")
        rates[formula] = { craft = craft.rate, flip = flip.rate, first = craft.rank == 1 and "100" or "810",
            craftScore = craft.score, flipScore = flip.score }
    end
    H.eq(rates.ppg.first, "100", "Maximize PPG plans the craft: the more gold for the gold")
    H.eq(math.abs(rates.ppg.craft - rates.ppg.craftScore / (0.25 * 0.9 * 20 * G)) < 1e-9, true, "score over a quarter share")
    H.eq(math.abs(rates.ppg.flip - rates.ppg.flipScore / 83000) < 1e-9, true, "score over its gold")
    H.eq(rates.pph.first, "810", "Maximize PPH plans the flip: the more gold for the time")
    H.eq(math.abs(rates.pph.flip - rates.pph.flipScore / 183) < 1e-9, true, "score over seconds")
    H.eq(math.abs(rates.pph.craft - rates.pph.craftScore / (200 + 11 * 60.5 + 66)) < 1e-9, true, "the craft's too")
    -- Optimized profit: score / sqrt(gold x seconds), the geometric mean of the other two rates
    for _, key in ipairs({ "craft", "flip" }) do
        H.eq(math.abs(rates.optimized[key] - math.sqrt(rates.ppg[key] * rates.pph[key])) < 1e-9, true,
            "optimized " .. key .. ": between gold and time")
    end
    H.eq(rates.optimized.first, "100", "here still the craft: its lead by gold is larger than the flip's by time")
end)

-- The note of a pick out of scope says what the plan's picks earn more of, in the words of the plan's formula (review
-- round 1 of PR 154: "more per gold" was wrong for Optimized profit and Maximize PPH)
H.test("picks formula: a pick out of scope says the plan's picks earn more by its formula", function()
    local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    local words = { ppg = "more per gold put in", optimized = "more for the gold and the time put in", pph = "more per hour" }
    local outside = { ppg = "810", optimized = "810", pph = "100" }
    for formula, key in pairs(outside) do
        local picks = PlanOf(formula, 1, 20 * G)
        H.eq(picks[key].extra, true, formula .. ": out of scope")
        H.eq(Plain(picks[key].reasons[1][2]), "Not in the plan: its 1 pick earns " .. words[formula] .. ".", formula)
    end
end)

H.test("picks formula: the plan keeps its own formula; an unknown one is the setting's", function()
    local picks, out = PlanOf("ppg", 1, 20 * G, "pph")
    H.same({ picks["810"].rank, out.pickFormula }, { 1, "pph" }, "an edit's plan: the formula it was made with")
    picks, out = PlanOf("pph", 1, 20 * G, "fast")
    H.same({ picks["810"].rank, out.pickFormula }, { 1, "pph" }, "no formula of its own: the setting's")
end)

H.test("picks formula: the plan log names each plan's formula as its 12th field", function()
    local function Field(line, i)
        local fields = {}
        for field in (line .. ","):gmatch("([^,]*),") do fields[#fields + 1] = field end
        return fields[i], #fields
    end
    for _, formula in ipairs({ "ppg", "optimized", "pph" }) do
        local _, _, FM = PlanOf(formula, 1, 20 * G)
        local plans = FM.R().plans or {}
        H.eq(#plans >= 1, true, formula .. ": logged")
        for _, line in ipairs(plans) do
            local f, n = Field(line, 12)
            H.same({ f, n }, { formula, 15 }, formula .. ": " .. line)
            H.eq(Field(line, 11), Field(line, 4) == "flip" and "buyout" or "", "the 11th: a flip's strategy")
        end
    end
end)

---------------------------------------------------------------- the count

local function Readings(list)
    local out = {}
    for _, r in ipairs(list) do
        out[#out + 1] = { gold = r[1] * G, score = r[2] * G, min = 0, fixed = r[3], grow = r[4] }
    end
    return out
end

H.test("picks formula: the constants of FRV-366, and the plan estimate returns its seconds", function()
    local FM = Load()
    local COUNT = FM.PICKS_COUNT
    H.same(COUNT.THETA, { ppg = 0, optimized = 0.5, pph = 1 }, "theta per formula")
    H.same(COUNT.TIME, { BUY = 80, CRAFT = 95, CAST = 13, POST = 25, MAIL = 6, COMMODITY_MAILS = 3, LEARN = 60,
        SESSION = 240 }, "a pick's time")
    -- 10g over 2 places: the first reading takes its share of 5g, the second all its 4g, the 1g left flows to the first
    -- (6g of its 10g: 105 + 30 x 0.6 s); the second at its full size (200 + 100 s)
    local readings = Readings({ { 10, 3, 105, 30 }, { 4, 1, 200, 100 } })
    H.same({ COUNT.Simulate(10 * G, readings, 2) }, { 2.8 * G, 2, 0, 6 * G, 123 + 300 }, "total, places, left, largest, seconds")
    H.same({ COUNT.Simulate(10 * G, readings, 1) }, { 3 * G, 1, 0, 10 * G, 135 }, "one place: the first, all of it")
    H.eq(COUNT.Seconds({ gold = 0, fixed = 25, grow = 60 }, 0), 85, "a pick that invests nothing: all of its seconds")
end)

H.test("picks formula: the count weighs the plan's time; Maximize PPG's count is the count of FRV-268", function()
    local FM = Load()
    local function Count(budget, list, theta) return { FM.PicksCount(budget * G, Readings(list), nil, theta) } end
    -- two quick flips of 10g and five slow small crafts of 2g (330 s fixed, 400 s at full size): by gold six places,
    -- by time two
    local slow = { { 10, 3, 105, 30 }, { 10, 2.8, 105, 30 } }
    for i = 0, 4 do slow[#slow + 1] = { 2, 0.5 - 0.05 * i, 330, 400 } end
    H.same(Count(30, slow, 0), { 6, "small" }, "Maximize PPG: six")
    H.same(Count(30, slow, nil), { 6, "small" }, "no theta: Maximize PPG")
    H.same(Count(30, slow, 0.5), { 2, "time" }, "Optimized profit: the two quick ones")
    H.same(Count(30, slow, 1), { 2, "time" }, "Maximize PPH: the two quick ones")
    -- twelve of 3g each, slower the smaller their score: fewer places the more time counts
    local twelve = {}
    for i = 0, 11 do twelve[#twelve + 1] = { 3, 0.6 - 0.05 * i, 200 + 100 * i, 300 } end
    H.same({ Count(30, twelve, 0)[1], Count(30, twelve, 0.5)[1], Count(30, twelve, 1)[1] }, { 9, 6, 2 }, "9, 6, 2")
    -- all of the same time: Optimized profit keeps Maximize PPG's count here, Maximize PPH takes fewer
    for i = 0, 11 do twelve[i + 1][3] = 105 end
    H.same({ Count(30, twelve, 0)[1], Count(30, twelve, 0.5)[1], Count(30, twelve, 1)[1] }, { 9, 9, 3 }, "9, 9, 3")
    -- the spread rule for every formula: three places while the plan keeps 75% and its largest pick is smaller
    local four = { { 10, 3, 30, 10 }, { 10, 2.5, 30, 10 }, { 10, 2, 30, 10 }, { 10, 1, 30, 10 } }
    for _, theta in ipairs({ 0, 0.5, 1 }) do
        H.same(Count(10, four, theta), { 3, "spread" }, "spread at " .. theta)
    end
    -- one place used up by gold: the same count, the reason is the formula's
    local three = { { 10, 3, 30, 10 }, { 10, 1, 30, 10 }, { 10, 0.8, 30, 10 } }
    H.same(Count(10, three, 0), { 1, "gold" }, "Maximize PPG: gold")
    H.same(Count(10, three, 0.5), { 1, "time" }, "Optimized profit: time")
    -- FRV-282 unchanged: no count fills every place
    local his = { { gold = 12200, score = 1503, min = 12200, fixed = 105, grow = 30 },
        { gold = 1707, score = 904, min = 1707, fixed = 105, grow = 30 } }
    for _, theta in ipairs({ 0, 0.5, 1 }) do
        H.same({ FM.PicksCount(412092, his, nil, theta) }, { 2, "all", 5 }, "FRV-282 at " .. theta)
    end
    H.same({ FM.PicksCount(10 * G, {}, nil, 1) }, { 1, "empty" }, "no candidate")
end)

---------------------------------------------------------------- the setting and the dropdown

H.test("picks formula: the setting is the character's, Optimized profit by default and for any unknown value", function()
    local FM = Load()
    H.eq(FM.CHAR_SETTINGS.tablePicksFormula, true, "the Settings scope covers it")
    H.eq(FM.DEFAULTS.tablePicksFormula, "optimized", "the default")
    H.eq(FM.PicksFormula(), "optimized", "a new character")
    for _, value in ipairs({ "ppg", "optimized", "pph" }) do
        FM.GetSettings().tablePicksFormula = value
        H.eq(FM.PicksFormula(), value, value)
    end
    for _, value in ipairs({ "fast", 1, true }) do
        FM.GetSettings().tablePicksFormula = value
        H.eq(FM.PicksFormula(), "optimized", "unknown: " .. tostring(value))
    end
end)

H.test("picks formula: the dropdown saves a choice and plans nothing: it waits for the next plan (FRV-673)", function()
    local files = {}
    for _, f in ipairs(PICK_FILES) do files[#files + 1] = f end
    files[#files + 1] = H.MARKET_TABLE
    local FM = Load(files)
    local UI = FM.PICKS_FORMULA_UI
    H.same(UI.order, { "optimized", "ppg", "pph" }, "Optimized profit first")
    H.same({ UI.name.optimized, UI.name.ppg, UI.name.pph }, { "Optimized profit", "Maximize PPG", "Maximize PPH" }, "names")
    local calls = {}
    FM.TableFromTop = function(tab) calls[#calls + 1] = "top " .. tostring(tab) end
    FM.RequestPass = function() calls[#calls + 1] = "plan" end
    FM.RefreshTable = function() calls[#calls + 1] = "refresh" end
    H.eq(UI.Label(), "Optimized profit", "the default's label")
    H.eq(UI.Choose("optimized"), false, "the entry chosen: nothing")
    H.same(calls, {}, "no plan")
    H.eq(UI.Choose("pph"), true, "another entry")
    H.same({ FM.GetSettings().tablePicksFormula, UI.Label() }, { "pph", "Maximize PPH" }, "saved and shown")
    H.same(calls, { "refresh" }, "the table drawn again (Refresh glows), no plan")
    calls = {}
    H.eq(UI.Choose("fast"), false, "no such formula")
    H.same(calls, {}, "nothing")
    FM.GetSettings().tablePicksFormula = "fast"
    H.eq(UI.Label(), "Optimized profit", "an unknown saved value: Optimized profit")
end)

---------------------------------------------------------------- the plan after a change of the formula (FRV-480)

local PASS_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
    H.MARKET_TABLE }

-- The market of PlanOf in the real pass (the dropdown's Choose, FM.PlanPicks, trade/calc/'s pass, FM.ComputePicks):
-- its plan step gets the slow craft and the quick flip, the scan their ladders. castSecs: the craft's cast and gap (60.5:
-- Optimized profit plans the craft, Maximize PPH the flip; 200.5: Maximize PPG the craft, the other two the flip).
-- Timers run one at a time (env.Step) so a switch can come while a pass runs
local function PassMarket(formula, castSecs)
    local FM, env = Load(PASS_FILES)
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tableInvestPicks, s.tablePicksFormula = false, 1, formula
    env.GetMoney = function() return 20 * G end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.CraftSeconds = function(craft) return craft.spell == "slow" and castSecs or nil end
    FM.R().items["100"] = { d = Records(27) }
    FM.R().items["810"] = { d = Records(27, 8000) }
    -- the scan's ladders, one auction of others per level ("owner:count:buyout:band", base 36)
    local function Fp(ladder)
        local parts = {}
        for i, level in ipairs(ladder) do parts[i] = ":" .. B(level[2]) .. ":" .. B(level[1] * level[2]) .. ":1" end
        return table.concat(parts, ",")
    end
    FM.R().last = { t = env.clock - 60, fp = { ["810"] = Fp(FLIP_LADDER), ["900"] = Fp({ { 1000, 100000 } }),
        ["100"] = Fp({ { 10000, 50 } }) } }
    local compute = FM.ComputePicks
    FM.ComputePicks = function(out, ctx, done)
        if not ctx.again then out.crafts, out.flips = { SlowCraft() }, { QuickFlip(FM) } end
        return compute(out, ctx, done)
    end
    local queue = {}
    env.C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
    function env.Step()
        local fn = table.remove(queue, 1)
        if fn then fn() end
        return fn ~= nil
    end
    function env.FlushTimers()
        for _ = 1, 100000 do
            if not env.Step() then return end
        end
        error("timers keep queueing new timers")
    end
    return FM, env
end

-- The plan shown, in a line: its picks in order (out of scope ones marked), its count and the formula it was made with
local function PlanLine(FM)
    local trade = FM.trade
    local parts = {}
    for _, p in ipairs(trade.picks or {}) do
        parts[#parts + 1] = p.key .. (p.extra and "(out)" or "#" .. tostring(p.rank)) .. ":" .. tostring(p.kind)
    end
    return table.concat(parts, " ") .. " | " .. tostring(trade.pickPlan) .. " " .. tostring(trade.pickFormula)
end

-- A fresh plan with the formula (Refresh on a new install of the same market)
local function FreshPlan(formula, castSecs)
    local FM, env = PassMarket(formula, castSecs)
    FM.RequestPass("inputs")
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the fresh pass ran through")
    H.eq(FM.trade.pickPlan, 1, formula .. ": one pick planned")
    return PlanLine(FM)
end

H.test("picks formula: switching the formula and back gives the plan Refresh gives with it (FRV-480)", function()
    for _, case in ipairs({ { 60.5, "pph" }, { 200.5, "ppg" } }) do
        local castSecs, other = case[1], case[2]
        local fresh = { optimized = FreshPlan("optimized", castSecs), [other] = FreshPlan(other, castSecs) }
        H.eq(fresh.optimized ~= fresh[other], true, other .. ": the two formulas plan differently here")
        local FM, env = PassMarket("optimized", castSecs)
        FM.RequestPass("inputs")
        env.FlushTimers()
        H.eq(PlanLine(FM), fresh.optimized, other .. ": Optimized profit first")
        for _, formula in ipairs({ other, "optimized", other, "optimized" }) do
            env.clock = env.clock + 60
            local before = PlanLine(FM)
            H.eq(FM.PICKS_FORMULA_UI.Choose(formula), true, "chosen: " .. formula)
            env.FlushTimers()
            H.same({ PlanLine(FM), FM.PlanWaits() }, { before, "settings changed" }, formula .. ": it waits (FRV-673)")
            FM.TableRefresh("picks")
            env.FlushTimers()
            H.eq(FM.trade.err, nil, "the pass ran through")
            H.eq(PlanLine(FM), fresh[formula], "Optimized profit -> " .. other .. " ...: " .. formula .. " as a fresh plan")
        end
    end
end)

H.test("picks formula: Refresh while the pass of the Refresh before still runs plans with the last choice (FRV-480)", function()
    local fresh = { optimized = FreshPlan("optimized", 60.5), pph = FreshPlan("pph", 60.5) }
    for steps = 0, 40, 4 do
        local FM, env = PassMarket("optimized", 60.5)
        FM.RequestPass("inputs")
        env.FlushTimers()
        FM.PICKS_FORMULA_UI.Choose("pph")
        FM.TableRefresh("picks")
        for _ = 1, steps do env.Step() end -- the PPH pass part way (or done)
        FM.PICKS_FORMULA_UI.Choose("optimized")
        FM.TableRefresh("picks")
        env.FlushTimers()
        H.eq(PlanLine(FM), fresh.optimized, steps .. " steps into the PPH pass: back to Optimized profit's plan")
        H.eq(FM.TradeBusy(), false, "no pass left running")
    end
end)

H.test("picks formula: a Maximize PPG plan never gives the count reason time (FRV-480)", function()
    local FM = Load()
    -- readings of every shape: quick and slow, large and small, the session's time dominating or not
    local seed = 7
    local function Rand(n)
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed % n
    end
    for _ = 1, 300 do
        local list = {}
        for i = 1, 1 + Rand(12) do
            list[i] = { gold = (1 + Rand(40)) * G, score = (1 + Rand(30)) * 1000, min = 0, fixed = 25 + Rand(400),
                grow = Rand(900) }
        end
        local budget = (1 + Rand(60)) * G
        local _, why = FM.PicksCount(budget, list, nil, 0)
        H.eq(why ~= "time", true, "theta 0: " .. tostring(why))
        _, why = FM.PicksCount(budget, list, nil, nil)
        H.eq(why ~= "time", true, "no theta: " .. tostring(why))
    end
    -- and a plan of the pass with Maximize PPG and a dynamic count names no time either
    local PFM, env = PassMarket("ppg", 60.5)
    PFM.GetSettings().tablePicksDynamic = true
    PFM.RequestPass("inputs")
    env.FlushTimers()
    H.same({ PFM.trade.pickFormula, PFM.trade.pickPlan >= 1, PFM.trade.pickCountWhy ~= "time" }, { "ppg", true, true },
        "a dynamic PPG plan: " .. tostring(PFM.trade.pickCountWhy))
end)
