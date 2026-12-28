-- Random plans (FRV-930): small random markets through the real planner, and random sessions on them (freeze, accept, amounts,
-- purchases, crafts, hidden picks, new and automatic plans), after each step what must always hold of the plan shown: inside
-- its budget and your gold, no unit given to two picks, a frozen pick as it was, the totals the sum of the rows.
-- Found FRV-889 and FRV-888 in the bug hunt of FRV-859. Every seed is the same run on every machine; a failure names its
-- seed and step. More seeds: RANDOM_RUNS=700 RANDOM_FIRST=1 lua5.1 tests/run.lua tests/foreverfreemarket/random_plans_test.lua

local H = require("harness")
local Plans = require("randomplans") -- the markets, the plans and the steps
local CopyLadders, Walk = Plans.CopyLadders, Plans.Walk
-- the check of a saved plan (FRV-930) must find these plans sound too, after every step
local Check = assert(loadfile("addons/ForeverFreeMarket/tools/check_saved.lua"))("module")

local RUNS, FIRST = tonumber(os.getenv("RANDOM_RUNS")), tonumber(os.getenv("RANDOM_FIRST")) or 1

-- Sessions beyond the first ones that found something: the ticket of an open bug leaves its session out. Its fix sets true
-- here: from then on the session runs with the others (FRV-888 gave units that a pick frozen out of scope uses to another
-- pick, FRV-889 valued a set pick on its own, FRV-958 left out what a frozen pick buys again, FRV-1017 gave units a frozen
-- pick's crafts need to another pick, FRV-1018 left an unfrozen completed pick out of the plan's count, FRV-1030 kept
-- listings from the plan's picks that a frozen one has no price for)
local FOUND = { [144] = true, [499] = true, [573] = true, [598] = true, [670] = true, [756] = true, [1029] = true, [1192] = true, [1714] = true,
    [1908] = true, [2229] = true }

-- The picks as text, for a failure
local function Shape(out)
    local parts = {}
    for _, p in ipairs(out.picks) do
        parts[#parts + 1] = string.format("%s%s%s%s%s x%s (%.0f)", p.extra and "x" or "", p.frozen and "f" or "", p.amountSet and "s" or "",
            p.done and "d" or "", p.key, tostring(p.amount), p.invest or 0)
    end
    return table.concat(parts, ", ")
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
            local w, out = Plans.FreshPlan(seed)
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

-- follow: the amounts follow the AH; what a pick pays more then waits for the next plan, which it says
local function CheckSession(w, Bad, follow)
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
    -- whatever you did to it, the plan fits its budget or none of its own picks that needs gold is left in it; no amount is
    -- red for the budget while it fits (FRV-1146)
    local over, links = (out.pickNeed or 0) > budget + 1, FM.PlanLinks(out)
    for _, p in ipairs(out.picks) do
        if over and not (p.extra or p.done or p.frozen or p.amountSet) and FM.LinkedTotals(p, links) > 1 and not (follow and out.pickWait) then
            Bad(string.format("needs %.0f of a budget of %.0f with %s still in the plan", out.pickNeed, budget, p.key))
        end
        if not over and select(2, FM.AmountShown(p)) == "over" then Bad(p.key .. " is red for the budget, the plan fits") end
        if p.madeRoom and not p.extra then Bad(p.key .. " is in the plan and marked as one that made room") end
        if p.frozen and p.extra then Bad(p.key .. " is frozen and out of scope") end
    end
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

H.test("random sessions: every new plan inside its budget, frozen picks as they were, totals the rows', units counted once", function()
    local done = {}
    Seeds(40, FOUND, function(seed, Bad)
        Plans.Session(seed, function(w, step, what)
            if step == 0 then
                CheckSession(w, function(text) Bad(string.format("first plan: %s  [%s]", text, Shape(w.out))) end)
                return
            end
            Count(done, what:match("^(%a+)"))
            if what:find("meanwhile", 1, true) then Count(done, "meanwhile") end
            if (w.out.pickPlan or 0) > 1 then Count(done, "several") end
            local out = 0
            for _, p in ipairs(w.out.picks) do out = out + (p.madeRoom and 1 or 0) end
            if out > (w.madeRoom or 0) then Count(done, "room") end
            if out < (w.madeRoom or 0) and not what:find("plan", 1, true) then Count(done, "back") end
            w.madeRoom = out
            -- what a pick froze with is what it must stay at
            for _, p in ipairs(w.out.picks) do
                if not p.frozen then
                    w.frozen[p.key] = nil
                elseif not w.frozen[p.key] then
                    w.frozen[p.key] = { amount = p.amount, invest = p.invest or 0, expected = p.expected or 0 }
                end
            end
            for key in pairs(w.frozen) do
                if not w.FM.FrozenPickEntry(key) then w.frozen[key] = nil end
            end
            local function StepBad(text) Bad(string.format("step %d (%s): %s  [%s]", step, what, text, Shape(w.out))) end
            if CheckSession(w, StepBad) then Count(done, "judged") end
        end, function(w, step, text)
            Bad(string.format("step %d (amount): %s  [%s]", step, text, Shape(w.out)))
        end)
    end)
    Did(done, { "new", "auto", "several", "freeze", "unfreeze", "amount", "buy", "craft", "frozen", "hide", "show", "budget", "judged", "room", "back", "meanwhile" })
end)

-- With the amounts that follow what can be made (FRV-1211): listings go with every purchase, so a pick pays more or makes fewer
H.test("random sessions, the amounts follow the AH: never over the number planned nor under what is there, the rest is listed or said", function()
    local done = {}
    Seeds(40, {}, function(seed, Bad)
        Plans.Session(seed, function(w, step, what)
            local FM = w.FM
            local function StepBad(text) Bad(string.format("step %d (%s): %s  [%s]", step, what, text, Shape(w.out))) end
            local left = CopyLadders(w.ladders)
            local order = {}
            for _, frozen in ipairs({ true, false }) do
                for _, p in ipairs(w.out.picks) do
                    if (p.frozen or false) == frozen and not p.extra and not p.done then order[#order + 1] = p end
                end
            end
            for _, p in ipairs(order) do
                local made, goal = FM.PickProgress(p)
                goal = goal or p.amount
                local whole = (made or 0) >= goal -- (all of it is made: nothing more to buy)
                if p.amount < 1 then StepBad(string.format("%s has the amount %s", p.key, tostring(p.amount))) end
                if p.cut and not whole then
                    Count(done, "cut")
                    if goal > p.cut.of then StepBad(string.format("%s makes %d, planned with %d", p.key, goal, p.cut.of)) end
                    if not (p.limit and p.limit.key) then StepBad(p.key .. " has fewer and does not say why") end
                end
                if goal < math.min(p.cut and p.cut.of or goal, FM.PickSureUnits(p)) then
                    StepBad(string.format("%s makes %d, %d are made or can be of what is there", p.key, goal, FM.PickSureUnits(p)))
                end
                for _, b in ipairs(whole and {} or FM.PickBuysLeft(p)) do
                    local _, missing = Walk(left[b.key], b.ah, b.top)
                    if missing > 0.001 and not p.limit then StepBad(string.format("%s buys %g %s more than there are, without a word", p.key, missing, b.key)) end
                end
                if p.limit then Count(done, "warned") end
                if p.cut and made and made > 0 then Count(done, "begun") end
            end
            -- nothing changed: asked again they stay
            local was = Shape(w.out)
            w.Follow()
            if Shape(w.out) ~= was then StepBad("asked again: " .. was) end
            w.frozen, w.fresh = {}, false
            CheckSession(w, StepBad, true)
        end, function() end, true)
    end)
    Did(done, { "cut", "warned", "begun" })
end)
