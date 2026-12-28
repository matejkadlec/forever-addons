-- Random markets of ForeverFreeMarket and what happens on them, by a seed: a fresh plan of the real planner, and a session of
-- random steps on a plan (freeze, accept, amounts, purchases, crafts, hidden picks, new and automatic plans). Shared by the
-- test of what must always hold (random_plans_test.lua, FRV-930) and the text dump that a refactor compares
-- (tests/tools/plan_dump.lua, FRV-1068). Every seed is the same run on every machine.
local H = require("harness")
local F = require("fixtures")

local R = {}
local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/picks/", H.MARKET_TABLE }
local NOW_MINUTES = 400000
local STEPS = 14 -- of one session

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
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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

local function Compute(w, out, ctx)
    local done
    w.FM.ComputePicks(out, ctx, function(err) done = err or true end)
    w.env.FlushTimers()
    if done ~= true then error("the plan did not finish: " .. tostring(done)) end
    return out
end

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

-- A seed's market planned once: the market with its AddOn, and the plan
function R.FreshPlan(seed)
    local w = FreshMarket(seed)
    local FM, env = Start(w)
    FM.Deposit = function(_, n) return n or 1 end
    return w, Compute(w, { crafts = w.crafts }, { view = w.view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES })
end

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
    local FM, accept = w.FM, Rand(3) == 1 or nil
    if not (accept and p.extra) then
        FM.FreezePick(p.key, accept)
        return "freeze " .. p.key
    end
    -- one out of scope that you act on while a pass keeps the plan shown: in the plan once that is done
    local busy = FM.TradeBusy
    FM.TradeBusy = function() return true end
    FM.FreezePick(p.key, accept)
    FM.TradeBusy = busy
    FM.PicksSettle(true)
    w.env.FlushTimers()
    return "freeze " .. p.key .. " meanwhile"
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
    for _, q in ipairs(w.out.picks) do before[q.key] = { q.amount, q.invest or 0, q.extra, q.madeRoom } end
    local ok = w.FM.SetPickAmount(p.key, n)
    w.env.FlushTimers()
    for _, q in ipairs(w.out.picks) do
        local b = before[q.key]
        -- (one that made room for yours or comes back keeps its numbers, FRV-1146)
        local moved = b and b[3] ~= q.extra
        if q.key ~= p.key and b and (b[1] ~= q.amount or math.abs(b[2] - (q.invest or 0)) > 0.5
            or moved and (q.frozen or q.amountSet or not (q.extra and q.madeRoom or b[4]))) then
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

-- A seed's session. visit(w, step, what): after its first plan (step 0) and after every step that did something, what it
-- did as text; w.out is the plan shown, w.FM and w.env its AddOn. Bad(w, step, text): what an amount you set must not do.
-- follow: the amounts follow what can be made (trade/PickCut.lua, FRV-1211), judged 2 seconds after each step; else they stay
function R.Session(seed, visit, Bad, follow)
    local w = SessionMarket(seed)
    local FM, env = Start(w)
    H.AutoRefresh(FM, true)
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, view, ...) return replan(edited, view or w.view, ...) end
    FM.PicksNow = function(trade, view) return picksNow(trade, view or follow and { t = env.clock, Get = w.view.Get } or w.view) end
    local cutSoon = FM.CutSoon
    FM.CutSoon = function() end
    function w.Follow()
        env.clock = env.clock + 2
        cutSoon()
        env.FlushTimers()
    end
    NewPlan(w)
    if follow then w.Follow() end
    visit(w, 0, "first plan")
    for step = 1, STEPS do
        env.clock = env.clock + Rand(120)
        local op, what = OPS[Rand(#OPS)], nil
        if type(op) == "string" then
            NewPlan(w, op == "auto")
            what = op .. " plan"
        else
            what = op(w, function(text) Bad(w, step, text) end)
            env.FlushTimers()
            if what then w.fresh = false end
        end
        if follow and what then w.Follow() end
        if what then visit(w, step, what) end
    end
end

R.CopyLadders, R.Walk = CopyLadders, Walk

return R
