local _, FM = ...

-- Level up (FRV-539, the rule measured in FRV-531): the cheapest recipes from a character's skill in a profession to a
-- target skill, as stretches of one recipe each. Learn's "Level up" list shows it (ui/LevelUp.lua).
--   * Candidates: every recipe of the profession the character knows or can learn through a way to learn it (trainer,
--     vendor, a pattern on the AH, a trainer not opened yet at no price, FRV-534), from the skill that way asks; not a
--     vendor QuestieDB names without a price, a way behind a standing the character lacks, a recipe of a
--     specialization it has none of, one whose crafting station it lacks, one bound to a place (the Black Anvil), nor
--     one whose materials have no price
--   * Chance of a point at skill s: 1 below the yellow point, (gray - s) / (gray - yellow) from yellow, 0 from gray (the
--     client's bands, FM.SkillUpBands); the Legacy perk Working Overtime adds 4 points per rank while there is a chance,
--     at most 1 (an estimate until seen in game)
--   * Crafts of a stretch a to b with one recipe: the sum of 1 / chance over the skills a to b - 1
--   * Cost per craft: the materials as the recipe's row prices them (the cheapest of the AH, a vendor and crafting them,
--     trade/Calc.lua)
--   * Comes back: a product that stacks and has at least FM.LEVEL_SELL_MIN units bought a day sells on the AH (after the
--     cut) for at most FM.LEVEL_AH_SHARE of a day's buyers per stretch; the units above that and every other product
--     (gear) at the vendor's price; nothing on the AH with "Vendor only"
--   * The recipe's price: once, the first stretch that uses it (the cheapest usable way to learn it)
--   * Choice: the stretches with the smallest total (materials - comes back + recipes) by dynamic programming over the
--     skill points; a profit lowers the total; equal totals (within half a copper) prefer fewer crafts; two neighbouring
--     stretches never use one recipe (one recipe's run is one stretch, its AH share counted once); a skill where no
--     recipe gives a point is a stretch of its own without a recipe (gap)
--   * Only recipes that still give a point at a stretch's start are tried; the run is sliced (FM.LEVEL_BUDGET steps of
--     work a frame), and its result is kept until the prices, the recipes, the skill or the choices change

local type = type
local ipairs = ipairs
local pairs = pairs
local next = next
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local math_min = math.min
local math_max = math.max
local math_huge = math.huge
local table_sort = table.sort
local table_concat = table.concat

FM.LEVEL_SELL_MIN = 30       -- units bought a day from which a stacking product counts as sold on the AH
FM.LEVEL_AH_SHARE = 0.5      -- of a day's buyers, the most one stretch sells on the AH
FM.WORKING_OVERTIME_STEP = 0.04 -- Working Overtime's chance per rank (FRV-400: 4, 8, 12, 16, 20%)
FM.LEVEL_BUDGET = 20000      -- steps of the dynamic program (or recipes read) per frame
local AH_CUT = 0.05
local TIE = 0.5              -- copper: totals this close are equal, the fewer crafts win

---------------------------------------------------------------- the chance of a point

-- The chance of a skill point at skill s of a recipe that turns yellow and gray there; bonus: Working Overtime's, added
-- while there is a chance, at most 1
function FM.LevelChance(yellow, gray, s, bonus)
    if type(yellow) ~= "number" or type(gray) ~= "number" or s >= gray then return 0 end
    local chance = s < yellow and 1 or (gray - s) / (gray - yellow)
    if bonus and bonus > 0 then chance = math_min(1, chance + bonus) end
    return chance
end

-- Working Overtime's bonus of a character (p: an entry of FM.sources.profs): its rank x FM.WORKING_OVERTIME_STEP, and
-- the rank
function FM.LevelBonus(p)
    local rank = 0
    if FM.LegacyRankNow and type(p) == "table" and p.current then
        rank = FM.LegacyRankNow("workingOvertime") or 0
    elseif FM.LegacyRankAt and type(p) == "table" then
        rank = FM.LegacyRankAt(p.char, "workingOvertime") or 0
    end
    return rank * FM.WORKING_OVERTIME_STEP, rank
end

---------------------------------------------------------------- the candidates

-- The cheapest way to learn a recipe the character can use: { cost, req, where, unknown (no price yet: a trainer not
-- opened yet), ah (the pattern's key) }, nil when none is usable. A known recipe costs nothing
local function LearnWay(craft)
    if craft.learned then return { cost = 0, req = 0 } end
    local best
    for _, route in ipairs(craft.learnAll or craft.learn or {}) do
        local price, unknown
        if route.kind == "ah" then
            local f = FM.LatestRecord and FM.LatestRecord(route.key)
            price = f and FM.Dec and FM.Dec(f[2]) or nil
        elseif route.unvisited and route.kind == "trainer" then
            price, unknown = 0, true -- FRV-534: its price comes with the visit
        else
            price = route.price
        end
        local locked = FM.RouteRepLocked and FM.RouteRepLocked(craft, route)
        if type(price) == "number" and type(route.req) == "number" and not locked then
            local way = { cost = price, req = route.req, unknown = unknown, route = route,
                ah = route.kind == "ah" and route.key or nil }
            if not best or price < best.cost or (price == best.cost and route.req < best.req) then best = way end
        end
    end
    return best
end
FM.LevelLearnWay = LearnWay -- for the tests

-- Units of an item bought a day (FM.Buyers on its records), nil when not known
local function BuyersDay(key, nowMinutes)
    local r = FM.R and FM.R()
    if not (r and r.items and FM.DetailRecords and FM.Buyers) then return nil end
    local ok, b = pcall(FM.Buyers, FM.DetailRecords(r.items[key]), nowMinutes)
    return ok and type(b) == "table" and b.perDay or nil
end

-- One candidate of a craft, or nil when it cannot level (no bands, no usable way, no price of its materials, a
-- specialization or a crafting station missing, a spell focus in one place only: the Black Anvil, FRV-532, as the
-- measured route left them out). row: the recipe's row of the marketplace's pass (its materials' prices)
function FM.LevelCandidate(craft, row, nowMinutes)
    if type(craft) ~= "table" or type(row) ~= "table" or craft.specNeed then return nil end
    if type(craft.focusPlaces) == "table" and next(craft.focusPlaces) ~= nil then return nil end
    if type(row.cost) ~= "number" or row.missing then return nil end
    local yellow, _, gray = FM.SkillUpBands(craft)
    if not yellow then return nil end
    for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft) or {}) do
        if not s.have then return nil end
    end
    local way = LearnWay(craft)
    if not way then return nil end
    local key = craft.key
    local makes = FM.CraftYield(craft)
    local vendor = FM.VendorPays and FM.VendorPays(key) or nil
    local c = { key = key, craft = craft, row = row, yellow = yellow, gray = gray, learnAt = way.req,
        learnCost = way.cost, way = way, cost = row.cost, makes = makes, vendor = type(vendor) == "number" and vendor or 0,
        vendorKnown = type(vendor) == "number", seconds = FM.CraftSeconds and FM.CraftSeconds(craft) or nil }
    -- the AH: a stacking product with buyers enough, at its price after the cut, when that beats the vendor; the price
    -- Craft and Picks count (row.sell): one odd listing far above the usual price (row.capped, CapSell) is not it
    local sell = row.sell
    if type(sell) == "number" and FM.ItemStacks and FM.ItemStacks(key) == true then
        local perDay = row.buyersDay or BuyersDay(key, nowMinutes)
        c.buyersDay = perDay
        local net = sell * (1 - AH_CUT)
        if type(perDay) == "number" and perDay >= FM.LEVEL_SELL_MIN and net > c.vendor then
            c.ahNet, c.cap = net, perDay * FM.LEVEL_AH_SHARE
        end
    end
    return c
end

-- The candidates of a character's profession (p: an entry of FM.sources.profs): its crafts (learned and learnable now)
-- and its recipes for a higher skill, priced by the marketplace's last pass (FM.trade), in the order of their product's
-- key (a tie keeps the same route from pass to pass)
function FM.LevelCandidates(p, nowMinutes)
    local sources = FM.sources
    local trade = FM.trade
    if type(p) ~= "table" or not sources or type(trade) ~= "table" then return {} end
    local rows = {}
    for _, list in ipairs({ trade.crafts or {}, trade.learn or {} }) do
        for _, row in ipairs(list) do
            if row.key and not rows[row.key] then rows[row.key] = row end
        end
    end
    local crafts, seen = {}, {}
    local function add(craft)
        if type(craft) == "table" and craft.profName == p.name and not seen[craft.key] then
            seen[craft.key] = true
            crafts[#crafts + 1] = craft
        end
    end
    for _, craft in pairs(sources.byChar and sources.byChar[p.char] or {}) do add(craft) end
    for _, craft in ipairs(sources.laterByChar and sources.laterByChar[p.char] or {}) do add(craft) end
    table_sort(crafts, function(a, b) return tostring(a.key) < tostring(b.key) end)
    local out = {}
    for _, craft in ipairs(crafts) do
        local c = FM.LevelCandidate(craft, rows[craft.key], nowMinutes)
        if c then out[#out + 1] = c end
    end
    return out
end

---------------------------------------------------------------- the route

-- What a stretch of n crafts loses (materials - comes back) and what comes back, with the units sold on the AH; left:
-- the units of the recipe's AH share still open on this route (its whole share when nil)
local function Net(c, crafts, vendorOnly, left)
    local units = crafts * c.makes
    local sold = 0
    if c.ahNet and not vendorOnly then sold = math_max(0, math_min(units, left or c.cap)) end
    local back = sold * (c.ahNet or 0) + (units - sold) * c.vendor
    return crafts * c.cost - back, back, sold
end
FM.LevelNet = Net -- for the tests

-- Whether total t with n crafts in e stretches beats state s: a smaller total, within TIE fewer crafts, then fewer
-- stretches
local function Better(t, n, e, s)
    if s == nil then return true end
    if t < s.t - TIE then return true end
    if t > s.t + TIE then return false end
    if n < s.n - 1e-9 then return true end
    if n > s.n + 1e-9 then return false end
    return e < s.e
end

-- A way to reach skill b: { at = b, t = total, n = crafts, e = stretches, k = its last stretch's candidate (0: a gap), sold =
-- that stretch's units on the AH, pred = the state it continues, used = per candidate the AH units its stretches sold so
-- far (a candidate in it is bought) }. Each skill keeps the best two with different last candidates (s1, s2), so the
-- next stretch never continues with the same recipe
local function Insert(job, b, t, n, e, k, sold, pred)
    local s1 = job.s1[b]
    if s1 and s1.k == k then
        if Better(t, n, e, s1) then job.s1[b] = { at = b, t = t, n = n, e = e, k = k, sold = sold, pred = pred } end
        return
    end
    if Better(t, n, e, s1) then
        job.s2[b] = s1
        job.s1[b] = { at = b, t = t, n = n, e = e, k = k, sold = sold, pred = pred }
    elseif Better(t, n, e, job.s2[b]) then
        job.s2[b] = { at = b, t = t, n = n, e = e, k = k, sold = sold, pred = pred }
    end
end

-- A state's AH units and bought recipes along its way: its predecessor's, with its own stretch
local function Used(s)
    if s.k == 0 then
        s.used = s.pred.used
        return
    end
    local used = {}
    for k, v in pairs(s.pred.used) do used[k] = v end
    used[s.k] = (used[s.k] or 0) + s.sold
    s.used = used
end

-- A new run of the route over candidates from skill `from` to `target`; opts: vendorOnly, bonus (Working Overtime's)
function FM.LevelJob(cands, from, target, opts)
    opts = opts or {}
    from = math_max(1, math.floor(tonumber(from) or 1))
    target = math.floor(tonumber(target) or FM.PROFESSION_MAX_SKILL)
    local job = { cands = cands, from = from, target = target, vendorOnly = opts.vendorOnly and true or false,
        bonus = opts.bonus or 0, b = from + 1, s1 = {}, s2 = {} }
    job.s1[from] = { at = from, t = 0, n = 0, e = 0, k = -1, sold = 0, used = {} }
    -- each candidate's chance per skill from where it may start (its way's skill, the route's start) to gray
    for _, c in ipairs(cands) do
        c.lo = math_max(from, c.learnAt or 0)
        c.ch = {}
        for s = c.lo, math_min(c.gray, target) - 1 do c.ch[s] = FM.LevelChance(c.yellow, c.gray, s, job.bonus) end
    end
    return job
end

-- One slice of the run: skills until about budget steps are done; true when the route is complete
function FM.LevelJobStep(job, budget)
    budget = budget or math_huge
    local work = 0
    local cands, vendorOnly, s1, s2 = job.cands, job.vendorOnly, job.s1, job.s2
    while job.b <= job.target do
        local b = job.b
        local any = false
        for k, c in ipairs(cands) do
            local last = c.ch[b - 1]
            if last and last > 0 then
                any = true
                local crafts = 0
                for a = b - 1, c.lo, -1 do
                    crafts = crafts + 1 / c.ch[a]
                    -- from either way kept at a whose last recipe is another: what its recipes already sold and bought
                    -- makes their totals differ by more than their own
                    for slot = 1, 2 do
                        local p = slot == 1 and s1[a] or s2[a]
                        if p and p.k ~= k then
                            local had = p.used[k]
                            local net, _, sold = Net(c, crafts, vendorOnly, c.cap and (c.cap - (had or 0)))
                            Insert(job, b, p.t + (had and 0 or c.learnCost) + net, p.n + crafts, p.e + 1, k, sold, p)
                        end
                    end
                end
                work = work + 2 * (b - c.lo)
            end
        end
        -- no recipe gives a point here: a gap of one point (one stretch with the gap before it)
        local p = s1[b - 1]
        if not any and p then Insert(job, b, p.t, p.n, p.e + (p.k == 0 and 0 or 1), 0, 0, p) end
        if s1[b] then Used(s1[b]) end
        if s2[b] then Used(s2[b]) end
        work = work + #cands
        job.b = b + 1
        if work >= budget and job.b <= job.target then return false end
    end
    return true
end

-- The finished route: { from, to, stretches, total = { materials, back, recipes, result, seconds, secondsKnown,
-- crafts }, bonus, vendorOnly }. A stretch: { from, to, gap, cand, key, craft, crafts, materials, back, sold (units on
-- the AH), vendorUnits, recipe (its price, the first stretch of a recipe), learnUnknown, result, seconds, chanceFrom,
-- chanceTo }. No way to the target (a recipe missing below it and no gap to bridge): no stretches
function FM.LevelJobRoute(job)
    local list = {}
    local s = job.s1[job.target]
    while s and s.pred do
        local p = s.pred
        -- a gap's points, one state each, are one stretch
        if s.k == 0 then
            while p.k == 0 and p.pred do p = p.pred end
        end
        list[#list + 1] = { from = p.at, to = s.at, k = s.k }
        s = p
    end
    local stretches = {}
    for i = #list, 1, -1 do
        local e = list[i]
        stretches[#stretches + 1] = { from = e.from, to = e.to, gap = e.k == 0 or nil, cand = job.cands[e.k] }
    end
    local total = { materials = 0, back = 0, recipes = 0, result = 0, seconds = 0, secondsKnown = true, crafts = 0 }
    local sold = {}
    for _, st in ipairs(stretches) do
        local c = st.cand
        if c then
            local crafts = 0
            for x = st.from, st.to - 1 do crafts = crafts + 1 / c.ch[x] end
            local had = sold[c.key]
            local net, back, ah = Net(c, crafts, job.vendorOnly, c.cap and (c.cap - (had or 0)))
            st.key, st.craft, st.crafts = c.key, c.craft, crafts
            st.materials, st.back, st.sold = crafts * c.cost, back, ah
            st.vendorUnits = crafts * c.makes - ah
            st.recipe = had and 0 or c.learnCost
            st.learnUnknown = not had and c.way.unknown or nil
            sold[c.key] = (had or 0) + ah
            st.result = -net - st.recipe
            st.seconds = c.seconds and crafts * c.seconds or nil
            st.chanceFrom, st.chanceTo = c.ch[st.from], c.ch[st.to - 1]
            total.materials = total.materials + st.materials
            total.back = total.back + back
            total.recipes = total.recipes + st.recipe
            total.result = total.result + st.result
            total.crafts = total.crafts + crafts
            if st.seconds then total.seconds = total.seconds + st.seconds else total.secondsKnown = false end
        end
    end
    return { from = job.from, to = job.target, stretches = stretches, total = total, bonus = job.bonus,
        vendorOnly = job.vendorOnly }
end

-- The whole route at once (the tests; FM.LevelRoute slices it)
function FM.LevelPlan(cands, from, target, opts)
    local job = FM.LevelJob(cands, from, target, opts)
    FM.LevelJobStep(job)
    return FM.LevelJobRoute(job)
end

---------------------------------------------------------------- the route shown (Learn's Level up list)

local shown = { sig = nil, route = nil, gen = nil }

-- The route of a character's profession (p: an entry of FM.sources.profs) to a target skill: the route when it is
-- ready, else nil and "busy" while it is worked out in slices (the table is drawn again when it is ready). Kept until
-- the marketplace's pass, the recipes, the skill, Working Overtime's rank or the choices change
function FM.LevelRoute(p, target, vendorOnly)
    if type(p) ~= "table" then return nil, "none" end
    local trade = FM.trade
    if type(trade) ~= "table" or trade.empty or trade.busy then return nil, "busy" end
    local bonus, rank = FM.LevelBonus(p)
    local sig = table_concat({ tostring(p.char), tostring(p.name), tostring(p.skill), tostring(target),
        vendorOnly and "1" or "0", tostring(trade), tostring(FM.sources and FM.sources.built), tostring(rank) }, "|")
    if shown.sig == sig then
        if shown.route then return shown.route end
        return nil, "busy"
    end
    shown.sig, shown.route = sig, nil
    local gen = {}
    shown.gen = gen
    local nowMinutes = trade.nowMinutes -- the pass's time, for the buyers a day
    local job = FM.LevelJob(FM.LevelCandidates(p, nowMinutes), p.skill, target, { vendorOnly = vendorOnly, bonus = bonus })
    job.rank = rank
    local inline = true
    local function Step()
        if shown.gen ~= gen then return end -- a newer route replaced this one
        if FM.LevelJobStep(job, FM.LEVEL_BUDGET) then
            shown.route = FM.LevelJobRoute(job)
            shown.route.rank = rank
            if not inline and FM.RefreshTable then FM.RefreshTable() end
        elseif C_Timer and C_Timer.After then
            C_Timer.After(0, Step)
        end
    end
    Step()
    inline = false
    if shown.route then return shown.route end
    return nil, "busy"
end

-- Whether a route is being worked out now (the loader over the list, ui/table/Busy.lua)
function FM.LevelBusy()
    return shown.sig ~= nil and shown.route == nil
end
