-- Random plans (FRV-930): small random markets through the real planner, and random sessions on them (freeze, accept, amounts,
-- purchases, crafts, hidden picks, new and automatic plans), after each step what must always hold of the plan shown: inside
-- its budget and your gold, no unit given to two picks, a frozen pick as it was, the totals the sum of the rows.
-- Found FRV-889 and FRV-888 in the bug hunt of FRV-859. Every seed is the same run on every machine; a failure names its
-- seed and step. More seeds: RANDOM_RUNS=700 RANDOM_FIRST=1 lua5.1 tests/run.lua tests/forevermarket/random_plans_test.lua

local H = require("harness")
local F = require("fixtures")
-- the check of a saved plan (FRV-930) must find these plans sound too, after every step
local Check = assert(loadfile("addons/ForeverMarket/tools/check_saved.lua"))("module")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/Calc.lua",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Picks.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local RUNS, FIRST = tonumber(os.getenv("RANDOM_RUNS")), tonumber(os.getenv("RANDOM_FIRST")) or 1
local STEPS = 14 -- of one session

-- Sessions beyond the first ones that found something: the ticket of an open bug leaves its session out. Its fix sets true
-- here: from then on the session runs with the others (FRV-888 gave units that a pick frozen out of scope uses to another
-- pick, FRV-889 valued a set pick on its own, FRV-958 left out what a frozen pick buys again, FRV-1017 gave units a frozen
-- pick's crafts need to another pick, FRV-1018 left an unfrozen completed pick out of the plan's count, FRV-1030 kept
-- listings from the plan's picks that a frozen one has no price for)
local FOUND = { [144] = true, [499] = true, [573] = true, [598] = true, [670] = true, [756] = true, [1029] = true, [1192] = true, [1714] = true,
    [1908] = true, [2229] = true }

-- A generator of its own: math.random differs between machines
local state = 1
local function Rand(n)
    state = (state * 1103515245 + 12345) % 2147483648
    return math.floor(state / 65536) % n + 1
end
local function OneOf(list) return list[Rand(#list)] end

-- A day of history in 6 hour records: perInterval units sold in each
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

local function CopyLadders(ladders)
    local out = {}
    for key, ladder in pairs(ladders) do
        out[key] = {}
        for i, level in ipairs(ladder) do out[key][i] = { level[1], level[2] } end
    end
    return out
end

-- What a ladder's cheapest n units cost (up to the price top), taken off it, and the units it does not have
local function Walk(ladder, n, top)
    local cost, need = 0, n
    for _, level in ipairs(ladder or {}) do
        if top and level[1] > top then break end
        local take = math.min(need, level[2])
        cost, level[2], need = cost + take * level[1], level[2] - take, need - take
    end
    return cost, need
end

-- The AddOn on a market w = { ladders, owned, buyers, gold, settings }
local function Start(w)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return w.gold end
    FM.Owned = function(key) local n = w.owned[key] or 0 return n, n, n, n end
    FM.StockKnown = function() return true end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    for key, per in pairs(w.buyers) do FM.R().items[key] = { d = Records(per, w.ladders[key][1][1]) } end
    for key, value in pairs(w.settings) do FM.GetSettings()[key] = value end
    w.FM, w.env = FM, env
    w.view = { Get = function(key)
        if not w.ladders[key] then return nil end
        local copy, qty = {}, 0
        for _, level in ipairs(w.ladders[key]) do
            if level[2] > 0 then
                copy[#copy + 1] = { level[1], level[2] }
                qty = qty + level[2]
            end
        end
        return { ladder = copy, qty = qty, own = 0 }
    end }
    return FM, env
end

-- The picks as text, for a failure
local function Shape(out)
    local parts = {}
    for _, p in ipairs(out.picks) do
        parts[#parts + 1] = string.format("%s%s%s%s%s x%s (%.0f)", p.extra and "x" or "", p.frozen and "f" or "", p.amountSet and "s" or "",
            p.done and "d" or "", p.key, tostring(p.amount), p.invest or 0)
    end
    return table.concat(parts, ", ")
end

local function Compute(w, out, ctx)
    local done
    w.FM.ComputePicks(out, ctx, function(err) done = err or true end)
    w.env.FlushTimers()
    if done ~= true then error("the plan did not finish: " .. tostring(done)) end
    return out
end

-- Runs the first count seeds and those of found that are true (RANDOM_RUNS: exactly the seeds asked for, open bugs included);
-- run(seed, Bad) reports what does not hold
local function Seeds(count, found, run)
    local seeds, problems = {}, {}
    for seed = FIRST, FIRST + (RUNS or count) - 1 do
        if RUNS or found[seed] == nil then seeds[#seeds + 1] = seed end
    end
    for seed, runs in pairs(RUNS and {} or found) do
        if runs == true then seeds[#seeds + 1] = seed end
    end
    table.sort(seeds)
    for _, seed in ipairs(seeds) do
        local ok, err = pcall(run, seed, function(text) problems[#problems + 1] = string.format("seed %d, %s", seed, text) end)
        if not ok then problems[#problems + 1] = string.format("seed %d stopped: %s", seed, tostring(err)) end
    end
    for i = #problems, 9, -1 do problems[i] = nil end
    H.eq(table.concat(problems, "\n"), "", "what does not hold")
end

-- What the runs did: a market where nothing is planned, bought or made proves nothing. names: what must have happened
local function Did(done, names)
    for _, name in ipairs(names) do
        H.eq(RUNS ~= nil or (done[name] or 0) > 0, true, "some run has: " .. name)
    end
end
local function Count(done, name) done[name] = (done[name] or 0) + 1 end

---------------------------------------------------------------- fresh plans

local function FreshMarket(seed)
    state = seed * 7919 + 13
    local w = { crafts = {}, ladders = {}, owned = {}, buyers = {} }
    local mats = { "900", "901", "902", "903" }
    -- material ladders: 1 to 4 levels, rising, few to many units
    for _, key in ipairs(mats) do
        local price, ladder = OneOf({ 50, 200, 1000, 5000, 20000 }), {}
        for _ = 1, Rand(4) do
            ladder[#ladder + 1] = { price, OneOf({ 1, 3, 10, 40, 200, 5000 }) }
            price = math.floor(price * OneOf({ 1.02, 1.1, 1.3, 2 })) + 1
        end
        w.ladders[key] = ladder
        if Rand(3) == 1 then w.owned[key] = OneOf({ 1, 5, 20, 100 }) end
    end
    for i = 1, Rand(8) + 1 do
        local key, makes = tostring(100 + i), OneOf({ 1, 1, 1, 2, 5 })
        local parts, cost, used = {}, 0, {}
        for _ = 1, Rand(2) do
            local mat = OneOf(mats)
            if not used[mat] then
                used[mat] = true
                local n, unit = OneOf({ 1, 1, 2, 4, 8 }), w.ladders[mat][1][1]
                parts[#parts + 1] = { key = mat, n = n, unit = unit, src = "ah" }
                cost = cost + n * unit
            end
        end
        local sell = math.floor(cost / makes * OneOf({ 1.2, 1.5, 2, 3, 1.12 })) + 10
        w.crafts[i] = { key = key, craft = { makes = makes, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" }, learned = true,
            sell = sell, usual = sell, cost = cost, profit = sell * makes * 0.95 - cost, qty = 50, own = 0, sold12 = OneOf({ 8, 40, 200, 1000 }) / 2, parts = parts }
        w.buyers[key] = OneOf({ 2, 10, 27, 100, 600 })
        w.ladders[key] = { { sell, 50 } }
        if Rand(5) == 1 then w.owned[key] = OneOf({ 1, 3, 10 }) end
    end
    w.gold = OneOf({ 3000, 20000, 100000, 1000000, 5000000 })
    w.settings = { tablePicksDynamic = Rand(2) == 1, tablePicksFormula = OneOf({ "ppg", "optimized", "pph" }), tableInvestPicks = Rand(6),
        tableInvestPct = OneOf({ 10, 50, 80, 100, 100 }) }
    if Rand(4) == 1 then
        w.settings.tableInvestManual, w.settings.tableInvestAmount = true, OneOf({ 1000, 15000, 80000, 400000 })
        w.settings.tableInvestPctOn = Rand(2) == 1
    end
    return w
end

local function CheckFresh(w, out, Bad)
    local budget, gold = out.pickBudget, out.pickFunds.gold
    local seen, sawExtra, count = {}, false, 0
    local invest, deposits, expected = 0, 0, 0
    local left, stock = CopyLadders(w.ladders), {}
    for key, n in pairs(w.owned) do stock[key] = n end
    local function Use(p, key, n)
        stock[key] = (stock[key] or 0) - n
        if stock[key] < -0.001 then Bad(string.format("pick %s uses %s of yours that is not left (%.1f short)", p.key, key, -stock[key])) end
    end
    for i, p in ipairs(out.picks) do
        if seen[p.key] then Bad("item twice: " .. p.key) end
        seen[p.key] = true
        if p.rank ~= i then Bad("rank " .. tostring(p.rank) .. " at place " .. i) end
        if p.extra then
            sawExtra = true
        else
            if sawExtra then Bad("a pick of the plan after one out of scope: " .. p.key) end
            count = count + 1
            invest, deposits, expected = invest + (p.invest or 0), deposits + (p.deposit or 0), expected + (p.expected or 0)
            if (p.invest or 0) < -0.5 then Bad("negative Invest: " .. p.key) end
            if (p.expected or 0) <= 0 then Bad("a pick that earns nothing: " .. p.key) end
            -- its AH units at the prices the picks before it left
            local cost = 0
            for key, n in pairs(p.took.used) do
                local c, missing = Walk(left[key], n)
                cost = cost + c
                if missing > 0.001 then Bad(string.format("pick %s buys %g %s more than the picks before it left", p.key, missing, key)) end
            end
            if math.abs(cost - (p.invest or 0)) > 1 + 0.001 * cost then Bad(string.format("pick %s: Invest %.1f, its units cost %.1f", p.key, p.invest or 0, cost)) end
            for key, n in pairs(p.took.stock) do Use(p, key, n) end
            if (p.took.held or 0) > 0 then Use(p, p.key, p.took.held) end
            for key, n in pairs(p.took.made) do stock[key] = (stock[key] or 0) + n end
        end
    end
    if invest > budget + 1 then Bad(string.format("over the budget: %.1f of %.1f", invest, budget)) end
    if not out.pickFunds.over and invest + deposits > gold + 1 then Bad(string.format("over your gold: %.1f + deposits %.1f of %.1f", invest, deposits, gold)) end
    if out.pickPlan ~= count then Bad("pickPlan " .. tostring(out.pickPlan) .. ", rows " .. count) end
    if not out.pickLinked then
        if math.abs(out.pickNeed - invest) > count + 1 then Bad(string.format("pickNeed %.1f, rows %.1f", out.pickNeed, invest)) end
        if math.abs(out.pickDeposits - deposits) > 1 then Bad(string.format("pickDeposits %.1f, rows %.1f", out.pickDeposits, deposits)) end
        if math.abs(out.pickExpected - expected) > 1 then Bad(string.format("pickExpected %.1f, rows %.1f", out.pickExpected, expected)) end
    end
    if not out.pickDynamic and count > out.pickSlots then Bad(count .. " picks for " .. out.pickSlots .. " places") end
end

H.test("random fresh plans: inside budget and gold, every unit given once, totals the rows', the same plan twice", function()
    local done = {}
    Seeds(60, {}, function(seed, Bad)
        local shapes = {}
        for i = 1, 2 do
            local w = FreshMarket(seed)
            local FM, env = Start(w)
            FM.Deposit = function(_, n) return n or 1 end
            local out = Compute(w, { crafts = w.crafts }, { view = w.view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES })
            shapes[i] = Shape(out)
            for _, p in ipairs(out.picks) do
                Count(done, p.extra and "a pick out of scope" or "a pick of the plan")
                if not p.extra and next(p.took.used) then Count(done, "a pick that buys at the AH") end
                if not p.extra and next(p.took.stock) then Count(done, "a pick that uses yours") end
            end
            if (out.pickPlan or 0) > 1 then Count(done, "a plan of several picks") end
            if i == 1 then CheckFresh(w, out, function(text) Bad(text .. "  [" .. shapes[1] .. "]") end) end
        end
        if shapes[1] ~= shapes[2] then Bad("the same market planned twice differs: " .. shapes[1] .. " / " .. shapes[2]) end
    end)
    Did(done, { "a pick of the plan", "a plan of several picks", "a pick out of scope", "a pick that buys at the AH", "a pick that uses yours" })
end)

---------------------------------------------------------------- sessions

local function SessionMarket(seed)
    state = seed * 104729 + 7
    local w = { ladders = {}, owned = {}, rows = {}, buyers = {}, frozen = {}, bought = {}, hidden = {} }
    local mats = { "900", "901", "902" }
    for _, key in ipairs(mats) do
        local price, ladder = OneOf({ 200, 1000, 5000, 20000 }), {}
        for _ = 1, Rand(3) do
            ladder[#ladder + 1] = { price, OneOf({ 3, 10, 40, 200, 5000 }) }
            price = math.floor(price * OneOf({ 1.05, 1.2, 1.5, 2 })) + 1
        end
        w.ladders[key] = ladder
        if Rand(4) == 1 then w.owned[key] = OneOf({ 2, 10, 50 }) end
    end
    for i = 1, Rand(4) + 2 do
        local key, parts, cost, used = tostring(200 + i), {}, 0, {}
        for _ = 1, Rand(2) do
            local mat = OneOf(mats)
            if not used[mat] then
                used[mat] = true
                local n = OneOf({ 1, 1, 2, 4 })
                parts[#parts + 1] = { key = mat, n = n }
                cost = cost + n * w.ladders[mat][1][1]
            end
        end
        local sell = math.floor(cost * OneOf({ 1.3, 1.5, 2, 3 })) + 10
        w.rows[i] = { key = key, sell = sell, cost = cost, parts = parts }
        w.buyers[key] = OneOf({ 10, 27, 100, 600 })
        w.ladders[key] = { { sell, 50 } }
    end
    w.gold = OneOf({ 200000, 1000000, 5000000 })
    w.settings = { tablePicksDynamic = Rand(2) == 1, tablePicksFormula = OneOf({ "ppg", "optimized", "pph" }), tableInvestPicks = Rand(5),
        tableInvestManual = true, tableInvestPctOn = false, tableInvestAmount = math.floor(w.gold * OneOf({ 0.2, 0.5, 0.8, 1 })) }
    return w
end

-- A new plan as ui/table/Frame.lua makes one: around the frozen picks and the numbers you set; auto also carries what you began
local function NewPlan(w, auto)
    local FM, env, held = w.FM, w.env, w.out
    local out = { crafts = {} }
    for i, row in ipairs(w.rows) do
        local parts = {}
        for k, p in ipairs(row.parts) do parts[k] = { key = p.key, n = p.n, unit = w.ladders[p.key][1][1], src = "ah" } end
        out.crafts[i] = { key = row.key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. row.key, profName = "Leatherworking" }, learned = true,
            sell = row.sell, usual = row.sell, cost = row.cost, profit = row.sell * 0.95 - row.cost, qty = 50, own = 0, sold12 = 200, parts = parts }
    end
    local carry = auto and FM.PickCarry(held.picks) or nil
    local frozen, _, spent = FM.KeptFrozenPicks()
    out.pickSpent = spent
    local sources = { profs = {} }
    Compute(w, out, { view = w.view, sources = sources, now = env.clock, nowMinutes = math.floor((env.clock - FM.EPOCH) / 60), set = FM.KeptSetPicks(),
        frozen = frozen, carry = carry, soldBack = held and held.pickSoldBack })
    FM.DropFailedSetPicks(out)
    out.t, out.pickAt, out.pickT = env.clock, math.max(env.clock, (held and held.pickAt or 0) + 1), env.clock
    FM.R().last = { t = env.clock, fp = {} }
    FM.trade, FM.sources, w.out = out, sources, out
    -- fresh: nothing was done since the plan; stale: its totals wait for the next plan
    w.fresh, w.stale = true, false
end

local function CheckSession(w, Bad)
    local FM, out = w.FM, w.out
    local budget, gold = out.pickBudget or 0, w.gold
    local seen, sawExtra, count = {}, false, 0
    local order = {} -- the frozen picks buy first (FM.FrozenTake), then the others in their order
    for i, p in ipairs(out.picks) do
        if seen[p.key] then Bad("item twice: " .. p.key) end
        seen[p.key] = true
        if p.rank ~= i then Bad("rank " .. tostring(p.rank) .. " at place " .. i) end
        if p.extra then sawExtra = true elseif sawExtra then Bad("a pick of the plan after one out of scope: " .. p.key) end
        if not p.extra and not p.done then
            count = count + 1
            if p.frozen then order[#order + 1] = p end
        end
        local was = w.frozen[p.key]
        if p.frozen and was and not p.done
            and (p.amount ~= was.amount or math.abs((p.invest or 0) - was.invest) > 0.5 or math.abs((p.expected or 0) - was.expected) > 0.5) then
            Bad(string.format("the frozen pick %s changed: amount %s -> %s, Invest %.0f -> %.0f, Expected %.0f -> %.0f", p.key, tostring(was.amount),
                tostring(p.amount), was.invest, p.invest or 0, was.expected, p.expected or 0))
        end
    end
    for _, p in ipairs(out.picks) do
        if not p.extra and not p.done and not p.frozen then order[#order + 1] = p end
    end
    local again = 0
    local forced, own, deposits = 0, 0, 0 -- forced: what you froze or set yourself, own: what the plan chose
    local left = CopyLadders(w.ladders)
    for _, p in ipairs(order) do
        local cost, plans = 0, not p.frozen and not p.amountSet
        for _, b in ipairs(FM.PickBuysLeft(p)) do
            local c, missing = Walk(left[b.key], b.ah, p.frozen and b.top or nil)
            cost = cost + c
            if missing > 0.001 and plans and w.fresh then Bad(string.format("pick %s buys %g %s more than the picks before it left", p.key, missing, b.key)) end
        end
        if plans then
            own = own + (p.invest or 0)
            if w.fresh and math.abs(cost - (p.invest or 0)) > 1 + 0.001 * cost then
                Bad(string.format("pick %s: Invest %.1f, what it still buys costs %.1f", p.key, p.invest or 0, cost))
            end
        else
            forced = forced + (p.frozen and p.frozenNeed or p.invest or 0)
            -- (the units of its own that its crafts took from what another pick needs: it buys them again, FM.FrozenNeeds)
            for _, b in ipairs(p.frozenNeed and p.buys or {}) do again = again + (p.frozenSpent[b.key] or 0) * (b.top or 0) end
        end
        deposits = deposits + (p.deposit or 0)
    end
    if out.pickLinked then again = 0 end -- (the other picks can give them these units: then only the totals' check tells)
    local need = forced + own + again
    if w.fresh and own > 0.5 then
        if need > budget + 1 then Bad(string.format("a new plan over its budget: frozen and set %.0f, its own %.0f, budget %.0f", forced + again, own, budget)) end
        if need + deposits > gold + 1 then Bad(string.format("a new plan over your gold: %.0f, deposits %.0f, gold %.0f", need, deposits, gold)) end
    end
    if not out.pickLinked and not w.stale and math.abs((out.pickNeed or 0) - need) > count + 1 then
        Bad(string.format("pickNeed %.1f, rows %.1f", out.pickNeed or 0, need))
    end
    if out.pickPlan ~= count then Bad("pickPlan " .. tostring(out.pickPlan) .. ", rows " .. count) end
    -- every unit you bought counts for one pick only
    for key, n in pairs(w.bought) do
        local counted = 0
        for _, p in ipairs(out.picks) do
            for _, b in ipairs(p.buys or {}) do
                if b.key == key then counted = counted + math.min(b.ah or 0, FM.UnitsBought(p, key)) end
            end
        end
        if counted > n then Bad(string.format("%d %s bought, the picks count %d", n, key, counted)) end
    end
    local noted = false
    Check.Plan("the check of a saved plan", out, { Bad = function(_, text) Bad(text) end, Note = function() noted = true end })
    -- and one with a wrong count of picks is not, unless it says that it cannot judge the plan
    local found = false
    Check.Plan("", setmetatable({ pickPlan = count + 1 }, { __index = out }), { Bad = function() found = true end, Note = function() end })
    if not (found or noted) then Bad("the check of a saved plan misses a wrong count") end
    return found
end

-- The steps: each does one thing and returns it as text, or nil when there is nothing to do it on
local function AnyPick(w, filter)
    local list = {}
    for _, p in ipairs(w.out.picks) do
        if filter(p) then list[#list + 1] = p end
    end
    return list[1] and OneOf(list)
end

local function Freeze(w)
    local p = AnyPick(w, function(p) return not p.frozen and not p.done end)
    if not p then return nil end
    w.FM.FreezePick(p.key, Rand(3) == 1 or nil)
    return "freeze " .. p.key
end

local function Unfreeze(w)
    local p = AnyPick(w, function(p) return p.frozen end)
    if not p then return nil end
    w.FM.UnfreezePick(p.key)
    w.frozen[p.key], w.stale = nil, true
    return "unfreeze " .. p.key
end

local function Amount(w, Bad)
    local p = AnyPick(w, function(p) return not p.frozen and not p.done and p.kind ~= "stock" end)
    if not p then return nil end
    local n = Rand(3) ~= 1 and math.max(1, math.floor((p.amount or 1) * OneOf({ 0.3, 0.5, 1, 2, 4 }))) or nil
    local before = {}
    for _, q in ipairs(w.out.picks) do before[q.key] = { q.amount, q.invest or 0, q.extra } end
    local ok = w.FM.SetPickAmount(p.key, n)
    w.env.FlushTimers()
    for _, q in ipairs(w.out.picks) do
        local b = before[q.key]
        if q.key ~= p.key and b and (b[1] ~= q.amount or math.abs(b[2] - (q.invest or 0)) > 0.5 or b[3] ~= q.extra) then
            Bad(string.format("the amount of %s changed the pick %s: %s -> %s", p.key, q.key, tostring(b[1]), tostring(q.amount)))
        end
        if q.key == p.key and ok then
            if n and q.amount ~= n and not q.amountNote then Bad(string.format("%s set to %d shows %s without a note", p.key, n, tostring(q.amount))) end
            if (n ~= nil) ~= (q.amountSet and true or false) then Bad(string.format("%s set to %s, marked as set: %s", p.key, tostring(n), tostring(q.amountSet))) end
        end
    end
    return "amount " .. p.key .. " = " .. tostring(n)
end

-- Some or all of what a pick still buys of one item, the cheapest listings first
local function Buy(w)
    local FM = w.FM
    local p = AnyPick(w, function(p) return not p.extra and not p.done end)
    local buys = p and FM.PickBuysLeft(p) or {}
    local b = buys[1] and OneOf(buys)
    if not b or b.ah <= 0 then return nil end
    local n = math.max(1, math.floor(b.ah * OneOf({ 0.3, 0.5, 1, 1 })))
    local cost, missing = Walk(w.ladders[b.key], n)
    n = n - missing
    if n <= 0 or cost > w.gold then return nil end
    w.gold, w.owned[b.key], w.bought[b.key] = w.gold - cost, (w.owned[b.key] or 0) + n, (w.bought[b.key] or 0) + n
    FM.LogPurchase(b.key, n, cost)
    return string.format("buy %d %s for %s", n, b.key, p.key)
end

-- Some of what a pick still makes, from the materials you hold: a line of the craft log as trade/Crafts.lua writes it
local function Craft(w)
    local FM = w.FM
    local p = AnyPick(w, function(p) return not p.extra and not p.done and (p.kind == "craft" or p.kind == "wait") end)
    if not p then return nil end
    local _, _, can = FM.PickProgress(p)
    local parts = {}
    for _, row in ipairs(w.rows) do if row.key == p.key then parts = row.parts end end
    for _, part in ipairs(parts) do can = math.min(can or 0, math.floor((w.owned[part.key] or 0) / part.n)) end
    if not can or can < 1 then return nil end
    local n, used = math.max(1, math.floor(can * OneOf({ 0.3, 0.5, 1, 1 }))), {}
    for i, part in ipairs(parts) do
        w.owned[part.key] = w.owned[part.key] - part.n * n
        used[i] = part.key .. ":" .. part.n * n
    end
    w.owned[p.key] = (w.owned[p.key] or 0) + n
    local r = FM.R()
    r.crafts = r.crafts or {}
    r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d,%s,,%s", w.env.clock, p.key, n, n, FM.PlayerName(), table.concat(used, "/"))
    FM.LinksStale()
    return string.format("craft %d %s", n, p.key)
end

local function FrozenAmount(w)
    local p = AnyPick(w, function(p) return p.frozen and not p.done and not p.extra end)
    if not p then return nil end
    local n = Rand(4) ~= 1 and math.max(1, math.floor((p.amount or 1) * OneOf({ 0.5, 1, 2, 3 }))) or nil
    w.FM.SetFrozenAmount(p.key, n)
    w.frozen[p.key], w.stale = nil, true
    return "frozen amount " .. p.key .. " = " .. tostring(n)
end

local function Hide(w)
    local p = AnyPick(w, function(p) return not p.done end)
    if not p then return nil end
    w.FM.HidePick(p.key)
    w.hidden[#w.hidden + 1] = p.key
    w.frozen[p.key], w.stale = nil, true
    return "hide " .. p.key
end

local function Unhide(w)
    local key = table.remove(w.hidden)
    if not key then return nil end
    w.FM.UnhidePick(key)
    w.stale = true
    return "show again " .. key
end

local function Budget(w)
    local amount = math.floor(w.gold * OneOf({ 0.2, 0.5, 0.8, 1 }))
    w.FM.GetSettings().tableInvestAmount = amount
    return "budget " .. amount
end

local OPS = { Freeze, Freeze, Unfreeze, Amount, Amount, Buy, Buy, Budget, "auto", "new", Craft, Craft, FrozenAmount, Hide, Unhide }

H.test("random sessions: every new plan inside its budget, frozen picks as they were, totals the rows', units counted once", function()
    local done = {}
    Seeds(40, FOUND, function(seed, Bad)
        local w = SessionMarket(seed)
        local FM, env = Start(w)
        H.AutoRefresh(FM, true)
        local replan, picksNow = FM.ReplanPicks, FM.PicksNow
        FM.ReplanPicks = function(edited, view, extra, place) return replan(edited, view or w.view, extra, place) end
        FM.PicksNow = function(trade, view) return picksNow(trade, view or w.view) end
        NewPlan(w)
        CheckSession(w, function(text) Bad(string.format("first plan: %s  [%s]", text, Shape(w.out))) end)
        for step = 1, STEPS do
            env.clock = env.clock + Rand(120)
            local op, what = OPS[Rand(#OPS)], nil
            local function StepBad(text) Bad(string.format("step %d (%s): %s  [%s]", step, what or "amount", text, Shape(w.out))) end
            if type(op) == "string" then
                NewPlan(w, op == "auto")
                what = op .. " plan"
            else
                what = op(w, StepBad)
                env.FlushTimers()
                if what then w.fresh = false end
            end
            if what then
                Count(done, what:match("^(%a+)"))
                if (w.out.pickPlan or 0) > 1 then Count(done, "several") end
                -- what a pick froze with is what it must stay at
                for _, p in ipairs(w.out.picks) do
                    if not p.frozen then
                        w.frozen[p.key] = nil
                    elseif not w.frozen[p.key] then
                        w.frozen[p.key] = { amount = p.amount, invest = p.invest or 0, expected = p.expected or 0 }
                    end
                end
                for key in pairs(w.frozen) do
                    if not FM.FrozenPickEntry(key) then w.frozen[key] = nil end
                end
                if CheckSession(w, StepBad) then Count(done, "judged") end
            end
        end
    end)
    Did(done, { "new", "auto", "several", "freeze", "unfreeze", "amount", "buy", "craft", "frozen", "hide", "show", "budget", "judged" })
end)
