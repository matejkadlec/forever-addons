local _, FM = ...

-- Level up (FRV-539, the rule measured in FRV-531): the recipes from a character's skill in a profession to a target
-- skill, as stretches of one recipe each, chosen by one of four modes (FRV-629). Learn's "Level up" list shows it
-- (ui/LevelUp.lua).
--   * Candidates: every recipe of the profession the character knows or can learn through a way to learn it (trainer,
--     vendor, a pattern on the AH, a trainer not opened yet at no price, FRV-534), from the skill that way asks; not a
--     vendor QuestieDB names without a price, a way behind a standing the character lacks, a recipe of a
--     specialization it has none of, one whose crafting station it lacks, one bound to a place (the Black Anvil), one
--     with a cooldown (a transmute, Mooncloth: a stretch needs many crafts in a row, FRV-922), nor one whose materials
--     have no price
--   * Chance of a point at skill s: 1 below the yellow point, (gray - s) / (gray - yellow) from yellow, 0 from gray (the
--     client's bands, FM.SkillUpBands); the Legacy perk Working Overtime adds 4 points per rank while there is a chance,
--     at most 1 (an estimate until seen in game)
--   * Crafts of a stretch a to b with one recipe: the sum of 1 / chance over the skills a to b - 1
--   * Cost per craft: the materials as the character's own row of the recipe prices them (the cheapest of the AH, a
--     vendor and crafting them with its own recipes, trade/calc/; FRV-923)
--   * Comes back: a product that really sells on the AH counts there at its price after the cut (the recipe's row.sell,
--     capped as Craft caps it), when that beats the vendor, for at most FM.LEVEL_AH_SHARE of a day's buyers per recipe
--     on the route; the units above that and every other product at the vendor's price, or at what disenchanting gives
--     when that is more and one of your characters can (FRV-550, trade/Disenchant.lua); neither AH nor that with "Vendor
--     only". It sells: a stacking product from FM.LEVEL_SELL_MIN units bought a day, gear (sold unit by unit: whole
--     units only) from FM.LEVEL_GEAR_MIN (FRV-629)
--   * The recipe's price: once, the first stretch that uses it (the cheapest usable way to learn it)
--   * Time: the crafts' cast time plus the gap (FM.CraftSeconds); a recipe whose cast time is not known counts with the
--     median of the profession's others, and its stretch says that its time is an estimate
--   * Modes (FM.LEVEL_MODES), each by dynamic programming over the skill points:
--       cheapest    the smallest total of materials - comes back + recipes (a profit lowers it); equal totals take
--                   less time
--       fastest     the least time; equal times take the better result
--       profitable  only stretches in plus after the recipe's price, the best total result of them; the skills left
--                   over, where no recipe adds a profit (one's AH buyers may be used up by then), are gaps
--       balanced    as far from the fastest route's time as from the cheapest one's result (BALANCE below)
--   * Two neighbouring stretches never use one recipe (one recipe's run is one stretch, its AH share counted once); a
--     skill where no recipe gives a point is a stretch of its own without a recipe (gap) in every mode
--   * Filters (FRV-1322, the "Level up filters" dialog): the ways to learn that count (vendor, trainer, AH), ways and
--     products over the character's level. They decide what is a candidate; what they leave out is counted
--   * Ranks (FRV-1307, trade/Ranks.lua): a stretch is cut in two at every cap the character still trains past; with
--     ranks over its level left out the route ends at the cap before. What the ranks cost is one sum for every route
--     (route.training), so no mode's choice reads it and it stays out of route.total
--   * Only recipes that still give a point at a stretch's start are tried; the search is sliced (FM.LEVEL_BUDGET steps
--     of work a frame), and each mode's result is kept until the prices, the recipes, the skill or the choices change

local type = type
local ipairs = ipairs
local pairs = pairs
local next = next
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local math_abs = math.abs
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local math_huge = math.huge
local table_sort = table.sort
local table_concat = table.concat

-- The modes in the order the dropdown lists them (settings.levelUpMode), the default first used where none is saved
FM.LEVEL_MODES = { "profitable", "cheapest", "balanced", "fastest" }
FM.LEVEL_SELL_MIN = 30       -- units bought a day from which a stacking product counts as sold on the AH
-- ... and gear. Measured in FRV-629 on the maintainer's own gear listings (319 batches of 73 items, 15.11. to 7.12.2026;
-- lots of at most half a day's buyers): from 8 bought a day 59 to 77% of the units sold within one 8h listing, at 4 to 8
-- a day 40%, under 4 a day 4 to 18%. And gear's buyers come again: the next day's took 88 to 91% of such a lot (1,301
-- item days from 8 a day on)
FM.LEVEL_GEAR_MIN = 8
FM.LEVEL_AH_SHARE = 0.5      -- of a day's buyers, the most one recipe sells on the AH on a route
FM.LEVEL_SECONDS = 10        -- a craft's seconds where no recipe of the profession has a known cast time
FM.WORKING_OVERTIME_STEP = 0.04 -- Working Overtime's chance per rank (FRV-400: 4, 8, 12, 16, 20%)
FM.LEVEL_BUDGET = 10000      -- steps of the search per frame
FM.LEVEL_RECIPE_STEPS = 100  -- what reading one recipe counts as of them
FM.LEVEL_PART_STEPS = 2      -- ... and one stretch of a route that changes over (Balanced, step 4)
FM.LEVEL_KEEP = 4            -- ways kept per skill of the dynamic program, each with another last recipe
local AH_CUT = 0.05
local TIE = 0.01             -- copper: totals this close are equal
local PLUS = 0.5             -- copper: a stretch earns from here on (less reads as 0c)
local EPS = 1e-6             -- seconds (and the second keys): closer than this is equal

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

-- Whether the filters take a way to learn (FRV-1322): its kind is ticked, and its level is not over the character's
-- (a level not known, the way's or the character's, leaves nothing out)
local function WayAllowed(route, filters, level)
    if filters[route.kind] == false then return false end
    return filters.learnOver ~= false or not level or type(route.level) ~= "number" or route.level <= level
end

-- The cheapest way to learn a recipe the character can use, each from its nearest trainer or vendor (FM.LearnWays):
-- { cost, req, where, unknown (no price yet: a trainer not opened yet), ah (the pattern's key) }, nil when none is usable.
-- A known recipe costs nothing. filters and level: FM.LevelCandidate's; second result: the filters alone left every usable way out, the lowest skill one of those asks
local function LearnWay(craft, filters, level)
    if craft.learned then return { cost = 0, req = 0 } end
    local best, left
    for _, route in ipairs(FM.LearnWays(craft)) do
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
            if filters and not WayAllowed(route, filters, level) then
                left = math_min(left or route.req, route.req)
            elseif not best or price < best.cost or (price == best.cost and route.req < best.req) then
                best = { cost = price, req = route.req, unknown = unknown, route = route,
                    ah = route.kind == "ah" and route.key or nil }
            end
        end
    end
    return best, not best and left or nil
end
FM.LevelLearnWay = LearnWay -- for the tests

-- Units of an item bought a day (FM.Buyers on its records), nil when not known
local function BuyersDay(key, nowMinutes)
    local r = FM.R and FM.R()
    if not (r and r.items and FM.DetailRecords and FM.Buyers) then return nil end
    local ok, b = pcall(FM.Buyers, FM.DetailRecords(r.items[key]), nowMinutes, key)
    return ok and type(b) == "table" and b.perDay or nil
end

-- One candidate of a craft, or nil when it cannot level (no bands, no usable way, no price of its materials, a
-- specialization or a crafting station missing, a spell focus in one place only: the Black Anvil, FRV-532, as the
-- measured route left them out; a cooldown, FRV-922: one craft in hours or days levels nothing). row: the recipe's own
-- row of the marketplace's pass (its materials' prices). filters (FRV-1322, nil: none): { vendor, trainer, ah = false where
-- that way to learn does not count, craftOver = false: no product over the character's level, learnOver = false: no way
-- over it }, level = the character's (nil: not known, it limits nothing). Second result: what the filters alone left out,
-- { lo, gray } = the skills it would give points at
function FM.LevelCandidate(craft, row, nowMinutes, filters, level)
    if type(craft) ~= "table" or type(row) ~= "table" or craft.specNeed then return nil end
    if type(craft.focusPlaces) == "table" and next(craft.focusPlaces) ~= nil then return nil end
    if FM.RecipeCooldownData and FM.RecipeCooldownData(craft.spell) then return nil end
    if type(row.cost) ~= "number" or row.missing then return nil end
    local yellow, _, gray = FM.SkillUpBands(craft)
    if not yellow then return nil end
    for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft) or {}) do
        if not s.have then return nil end
    end
    local way, left = LearnWay(craft, filters, level)
    if not way then return nil, left and { lo = left, gray = gray } or nil end
    local key = craft.key
    if filters and filters.craftOver == false and level then
        local needs = FM.TradeSources and FM.TradeSources.ItemLevelReq and FM.TradeSources.ItemLevelReq(key)
        if needs and needs > level then return nil, { lo = way.req, gray = gray } end -- (not known yet: it stays)
    end
    local makes = FM.CraftYield(craft)
    local vendor = FM.VendorPays and FM.VendorPays(key) or nil
    local c = { key = key, craft = craft, row = row, yellow = yellow, gray = gray, learnAt = way.req,
        learnCost = way.cost, way = way, cost = row.cost, makes = makes, vendor = type(vendor) == "number" and vendor or 0,
        vendorKnown = type(vendor) == "number", seconds = FM.CraftSeconds and FM.CraftSeconds(craft) or nil }
    -- a piece one of your characters can disenchant for more than the vendor pays (FRV-550)
    local gives = FM.DisenchantFor and FM.DisenchantFor(key, craft.char)
    if gives and gives > c.vendor then c.disenchant = gives end
    -- the AH: a product with buyers enough for its kind (a stack, or gear sold unit by unit), at its price after the
    -- cut, when that beats the vendor and disenchanting; the price Craft and Picks count (row.sell): one odd listing far above its last
    -- days (row.capped, trade/calc/Steps.lua JudgeSell) is not it. Whether it stacks is not known yet: the vendor
    local sell = row.sell
    local stacks = FM.ItemStacks and FM.ItemStacks(key)
    if type(sell) == "number" and type(stacks) == "boolean" then
        local net = sell * (1 - AH_CUT)
        if net > (c.disenchant or c.vendor) then
            local perDay = row.buyersDay or BuyersDay(key, nowMinutes)
            c.buyersDay = perDay
            if type(perDay) == "number" and perDay >= (stacks and FM.LEVEL_SELL_MIN or FM.LEVEL_GEAR_MIN) then
                c.ahNet, c.cap = net, perDay * FM.LEVEL_AH_SHARE
                if not stacks then c.cap = math_floor(c.cap) end
            end
        end
    end
    return c
end

-- The row that prices a craft (FRV-923): of a product's rows, one per character that has a recipe of it (row.variants,
-- FRV-622), the craft's own; read again since the pass, the craft is another table: then the one of its character and
-- spell. base: the product's row in the pass's lists. The pass makes no own row for a recipe of a higher skill whose
-- product the character makes with another recipe (Smelt Gold next to Transmute: Iron to Gold): then another
-- character's row of the same recipe, else the base row, so the recipe stays on the route
local function RowOf(craft, base)
    if not base then return nil end
    local again, same
    for _, row in ipairs(type(base.variants) == "table" and base.variants or { base }) do
        local c = row.craft
        if c == craft then return row end
        if type(c) == "table" and c.spell == craft.spell then
            same = same or row
            if c.char == craft.char then again = again or row end
        end
    end
    return again or same or base
end

-- The recipes of a character's profession (p: an entry of FM.sources.profs): its crafts (learned and learnable now) and
-- its recipes for a higher skill, in the order of their product's key (a tie keeps the same route from pass to pass),
-- and the row of the marketplace's last pass (FM.trade) that prices each: { [craft] = row }
local function Recipes(p)
    local sources = FM.sources
    local trade = FM.trade
    if type(p) ~= "table" or not sources or type(trade) ~= "table" then return {}, {} end
    local bases = {}
    for _, list in ipairs({ trade.crafts or {}, trade.learn or {} }) do
        for _, row in ipairs(list) do
            if row.key and not bases[row.key] then bases[row.key] = row end
        end
    end
    local crafts, rows, seen = {}, {}, {}
    local function add(craft)
        if type(craft) == "table" and craft.profName == p.name and not seen[craft.key] then
            seen[craft.key] = true
            crafts[#crafts + 1] = craft
            rows[craft] = RowOf(craft, bases[craft.key])
        end
    end
    for _, craft in pairs(sources.byChar and sources.byChar[p.char] or {}) do add(craft) end
    for _, craft in ipairs(sources.laterByChar and sources.laterByChar[p.char] or {}) do add(craft) end
    table_sort(crafts, function(a, b) return tostring(a.key) < tostring(b.key) end)
    return crafts, rows
end

-- The candidates of a character's profession at once, and what the filters left out (the tests; FM.LevelRoute reads them
-- in slices)
function FM.LevelCandidates(p, nowMinutes, filters, level)
    local crafts, rows = Recipes(p)
    local out, leftOut = {}, {}
    for _, craft in ipairs(crafts) do
        local c, left = FM.LevelCandidate(craft, rows[craft], nowMinutes, filters, level)
        if c then out[#out + 1] = c else leftOut[#leftOut + 1] = left end -- nil: nothing added
    end
    return out, leftOut
end

---------------------------------------------------------------- the route

-- What a unit brings that does not go to the AH: disenchanted when that gives more, else (and always with Vendor only) at
-- the vendor
local function Unsold(c, vendorOnly)
    return not vendorOnly and c.disenchant or c.vendor
end

-- What a stretch of n crafts loses (materials - comes back) and what comes back, with the units sold on the AH; left:
-- the units of the recipe's AH share still open on this route (its whole share when nil)
local function Net(c, crafts, vendorOnly, left)
    local units = crafts * c.makes
    local sold = 0
    if c.ahNet and not vendorOnly then sold = math_max(0, math_min(units, left or c.cap)) end
    local back = sold * (c.ahNet or 0) + (units - sold) * Unsold(c, vendorOnly)
    return crafts * c.cost - back, back, sold
end
FM.LevelNet = Net -- for the tests

-- What the dynamic program of each mode makes small: t = loss x its weight + seconds x its weight, totals within tie
-- equal; then fewer points without a recipe, then the other of the two (u), then fewer stretches. plus: only stretches
-- whose result is in plus, a gap wherever that is better. Balanced makes its own (BalanceNext)
local RULES = {
    cheapest = { loss = 1, seconds = 0, tie = TIE },
    profitable = { loss = 1, seconds = 0, tie = TIE, plus = true },
    fastest = { loss = 0, seconds = 1, tie = EPS },
}

-- The candidates made ready for routes from skill `from` to `target`: each one's chance per skill from where it may
-- start (its way's skill, the route's start) to gray, the units it makes from a skill on to its end (rest), and the
-- seconds a craft counts with (timeEst: the profession's median, its cast time is not known)
local function Ready(cands, from, target, bonus)
    local known = {}
    for _, c in ipairs(cands) do
        if type(c.seconds) == "number" then known[#known + 1] = c.seconds end
    end
    table_sort(known)
    local n = #known
    local usual = n == 0 and FM.LEVEL_SECONDS or (known[math_floor((n + 1) / 2)] + known[math_floor(n / 2) + 1]) / 2
    for _, c in ipairs(cands) do
        c.time, c.timeEst = c.seconds or usual, c.seconds == nil or nil
        c.lo = math_max(from, c.learnAt or 0)
        local last = math_min(c.gray, target)
        c.ch, c.rest = {}, { [last] = 0 }
        for s = last - 1, c.lo, -1 do
            local chance = FM.LevelChance(c.yellow, c.gray, s, bonus)
            c.ch[s] = chance
            c.rest[s] = c.rest[s + 1] + (chance > 0 and c.makes / chance or 0)
        end
    end
end

-- Whether a way (its total t, points without a recipe, second key u, stretches e) beats state s
local function Better(tie, t, gaps, u, e, s)
    if t < s.t - tie then return true end
    if t > s.t + tie then return false end
    if gaps ~= s.gaps then return gaps < s.gaps end
    if u < s.u - EPS then return true end
    if u > s.u + EPS then return false end
    return e < s.e
end

-- A way to reach skill b: { at = b, loss, seconds, gaps = points without a recipe, e = stretches, k = its last stretch's
-- candidate (0: a gap), sold = that stretch's units on the AH, pred = the state it continues, t and u = its rule's keys,
-- used = per candidate the AH units its stretches sold so far (a candidate in it is bought) }. Each skill keeps the best
-- FM.LEVEL_KEEP with different last candidates, best first: the next stretch never continues with the same recipe, and
-- a way that bought or sold something else than the best one can still win later. Insert is called once per last
-- candidate and skill
local function Insert(run, b, t, u, gaps, e, loss, seconds, k, sold, pred)
    local tie, list = run.rule.tie, run.states[b]
    local n = #list
    if n >= FM.LEVEL_KEEP then
        if not Better(tie, t, gaps, u, e, list[n]) then return end
        list[n] = nil
        n = n - 1
    end
    while n >= 1 and Better(tie, t, gaps, u, e, list[n]) do
        list[n + 1] = list[n]
        n = n - 1
    end
    list[n + 1] = { at = b, loss = loss, seconds = seconds, gaps = gaps, e = e, k = k, sold = sold, pred = pred, t = t, u = u }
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

-- One run of the dynamic program with a rule over a search's candidates; open: per candidate the stretches of it that
-- can still grow by a point; free: the tables of those that cannot, used again
local function Run(search, rule)
    return { rule = rule, b = search.from + 1, open = {}, free = {}, states = { [search.from] = { { at = search.from, loss = 0,
        seconds = 0, gaps = 0, e = 0, k = -1, sold = 0, t = 0, u = 0, used = {} } } } }
end

-- Whether the open stretch w can never beat `best`, another one of the same candidate: from here on both grow by the
-- same crafts, so only what w can still sell more on the AH (more: what a unit brings there above the vendor; rest: the
-- units the candidate can still make) and, in Profitable, a stretch nearer to its profit can make w the better one
local function Beaten(w, best, rule, rest, more)
    if rule.plus and best.own > -PLUS and w.own < best.own then return false end
    local extra = more > 0 and math_max(0, math_min(w.left, rest) - math_min(best.left, rest)) * more or 0
    local t = w.t - rule.loss * extra
    if t > best.t + rule.tie then return true end
    if t < best.t - rule.tie then return false end
    if rule.loss > 0 then return extra <= TIE end
    return w.gaps > best.gaps or w.u - extra >= best.u - EPS
end

-- The stretches of candidate k that end at skill b: those of b - 1 one point longer, and one new from each way kept at
-- b - 1 whose last recipe is another; the best of them goes into b's ways (Profitable: the best with a profit)
local function Grow(search, run, b, k, c)
    local rule, plus = run.rule, run.rule.plus
    local tie, perLoss, perSecond = rule.tie, rule.loss, rule.seconds
    local crafts = 1 / c.ch[b - 1]
    local units, seconds = crafts * c.makes, crafts * c.time
    local unsold = Unsold(c, search.vendorOnly)
    local each = crafts * c.cost - units * unsold -- the point's loss with nothing on the AH
    local cap = not search.vendorOnly and c.ahNet and c.cap or 0
    local more = cap > 0 and c.ahNet - unsold or 0 -- what a unit brings more on the AH
    local free, open = run.free, run.open[k]
    if not open then
        open = {}
        run.open[k] = open
    end
    for _, p in ipairs(run.states[b - 1]) do
        if p.k ~= k then
            local had = p.used[k]
            local learn = had and 0 or c.learnCost
            local w = free[#free] or {}
            free[#free] = nil
            w.pred, w.own, w.sold, w.left, w.seconds = p, learn, 0, math_max(0, cap - (had or 0)), p.seconds
            w.t, w.u, w.gaps, w.e = p.t + perLoss * learn, p.u + (perLoss > 0 and 0 or learn), p.gaps, p.e + 1
            open[#open + 1] = w
        end
    end
    local best, close
    for _, w in ipairs(open) do
        local loss, sold = each, 0
        if w.left > 0 then
            sold = math_min(units, w.left)
            loss = each - sold * more
            w.left, w.sold = w.left - sold, w.sold + sold
        end
        w.own, w.seconds = w.own + loss, w.seconds + seconds
        w.t = w.t + perLoss * loss + perSecond * seconds
        w.u = w.u + (perLoss > 0 and seconds or loss)
        if not best or Better(tie, w.t, w.gaps, w.u, w.e, best) then best = w end
        if plus and w.own <= -PLUS and (not close or Better(tie, w.t, w.gaps, w.u, w.e, close)) then close = w end
    end
    if not plus then close = best end
    if close then
        Insert(run, b, close.t, close.u, close.gaps, close.e, close.pred.loss + close.own, close.seconds, k, close.sold, close.pred)
    end
    -- only the stretches that can still become the best one grow on
    local n, rest = #open, c.rest[b]
    local kept = 0
    for i = 1, n do
        local w = open[i]
        open[i] = nil
        if w == best or not Beaten(w, best, rule, rest, more) then
            kept = kept + 1
            open[kept] = w
        else
            free[#free + 1] = w
        end
    end
    return n
end

-- One slice of a run: skills until about budget steps are done. Returns whether it is complete, and the steps
local function RunStep(search, run, budget)
    local work = 0
    local cands, states, plus = search.cands, run.states, run.rule.plus
    while run.b <= search.target do
        local b = run.b
        local list = {}
        states[b] = list
        local any = false
        for k, c in ipairs(cands) do
            local chance = c.ch[b - 1]
            if chance and chance > 0 then
                any = true
                work = work + Grow(search, run, b, k, c)
            end
        end
        -- no recipe gives a point here (Profitable: or none with a profit): a gap of one point (one stretch with the
        -- gap before it)
        local p = states[b - 1][1]
        if p and (plus or not any) then
            Insert(run, b, p.t, p.u, p.gaps + 1, p.e + (p.k == 0 and 0 or 1), p.loss, p.seconds, 0, 0, p)
        end
        for _, s in ipairs(list) do Used(s) end
        work = work + #cands
        run.b = b + 1
        if work >= budget and run.b <= search.target then return false, work end
    end
    return true, work
end

-- The stretches of a complete run, in order: { from, to, c = its candidate (nil: a gap) }; none without a way to the
-- target
local function RunParts(search, run)
    local parts = {}
    local last = run.states[search.target]
    local s = last and last[1]
    while s and s.pred do
        table.insert(parts, 1, { from = s.pred.at, to = s.at, c = search.cands[s.k] })
        s = s.pred
    end
    return parts
end

-- The route of some stretches in order (neighbours of one recipe, and of gaps, joined, but for a cut at each skill of
-- search.cuts, the caps of the ranks still to train, FRV-1307): { from, to, mode, stretches,
-- total = { materials, back, recipes, result, seconds, secondsEst, crafts, gaps }, bonus, vendorOnly }. A stretch: {
-- from, to, gap, cand, key, craft, crafts, materials, back, sold (units on the AH), vendorUnits, recipe (its price, the
-- first stretch of a recipe), learnUnknown, result, seconds, secondsEst (an estimate), chanceFrom, chanceTo }
local function RouteOf(search, parts)
    local stretches = {}
    local function Add(from, to, c)
        local prev = stretches[#stretches]
        if prev and prev.cand == c and not search.cuts[from] then
            prev.to = to
        else
            stretches[#stretches + 1] = { from = from, to = to, gap = c == nil or nil, cand = c }
        end
    end
    for _, part in ipairs(parts) do
        local from = part.from
        for s = part.from + 1, part.to - 1 do
            if search.cuts[s] then
                Add(from, s, part.c)
                from = s
            end
        end
        Add(from, part.to, part.c)
    end
    local total = { materials = 0, back = 0, recipes = 0, result = 0, seconds = 0, crafts = 0, gaps = 0 }
    local sold = {}
    for _, st in ipairs(stretches) do
        local c = st.cand
        if c then
            local crafts = 0
            for x = st.from, st.to - 1 do crafts = crafts + 1 / c.ch[x] end
            local had = sold[c]
            local net, back, ah = Net(c, crafts, search.vendorOnly, c.cap and (c.cap - (had or 0)))
            st.key, st.craft, st.crafts = c.key, c.craft, crafts
            st.materials, st.back, st.sold = crafts * c.cost, back, ah
            st.vendorUnits = crafts * c.makes - ah
            st.disenchant = not search.vendorOnly and c.disenchant or nil -- they are disenchanted, at this each
            st.recipe = had and 0 or c.learnCost
            st.learnUnknown = not had and c.way.unknown or nil
            sold[c] = (had or 0) + ah
            st.result = -net - st.recipe
            st.seconds, st.secondsEst = crafts * c.time, c.timeEst
            st.chanceFrom, st.chanceTo = c.ch[st.from], c.ch[st.to - 1]
            total.materials = total.materials + st.materials
            total.back = total.back + back
            total.recipes = total.recipes + st.recipe
            total.result = total.result + st.result
            total.crafts = total.crafts + crafts
            total.seconds = total.seconds + st.seconds
            total.secondsEst = total.secondsEst or st.secondsEst
        else
            total.gaps = total.gaps + st.to - st.from
        end
    end
    return { from = search.from, to = search.target, stretches = stretches, total = total, bonus = search.bonus,
        vendorOnly = search.vendorOnly, parts = parts }
end

---------------------------------------------------------------- Balanced

-- Balanced (FRV-629): of the routes between the Fastest and the Cheapest one, the one that gives up the same share of
-- both: x = how much of the time between the two ends it takes more than Fastest, y = how much of the gold between them
-- it makes less than Cheapest; the smallest max(x, y) wins. The ends are (0, 1) and (1, 0), so both shares of a route
-- in between are under 1, and about the same.
--   1. Fastest and Cheapest. Equal time or an equal result: one route is best at both, and Balanced is it
--   2. The dynamic program on loss + price x seconds, the price of a second being what it is worth between the two ends
--      (the gold between them / the time between them): its route lies furthest under the line between them
--   3. Once more between that route and the end on the other side of x = y, until the shares are even (BALANCE.EVEN),
--      no route is left under the line, or BALANCE.RUNS
--   4. Where routes of one price jump over the middle (a dear recipe for a long range), a route that changes over once
--      from one neighbour to the other at some skill often lies nearer: each skill is tried both ways round
local BALANCE = { RUNS = 6, EVEN = 0.05 }
FM.LEVEL_BALANCE = BALANCE

-- A route's shares x and y between the ends, and the larger one
local function Shares(search, loss, seconds)
    local fast, cheap = search.ends.fastest.total, search.ends.cheapest.total
    local x = (seconds - fast.seconds) / (cheap.seconds - fast.seconds)
    local y = (loss + cheap.result) / (cheap.result - fast.result)
    return x, y, math_max(x, y)
end

-- A route as a neighbour or the best so far
local function Point(search, route)
    local p = { route = route, loss = -route.total.result, seconds = route.total.seconds }
    p.x, p.y, p.far = Shares(search, p.loss, p.seconds)
    return p
end

-- The route that follows `first` to skill `at` and `second` from there on: its stretches (step 4), its loss and seconds
local function Crossed(search, over, first, second, at)
    local parts, used, loss, seconds = {}, {}, 0, 0
    local function Add(from, to, c)
        if from >= to then return end
        local prev = parts[#parts]
        if prev and prev.c == c then
            prev.to = to
        else
            parts[#parts + 1] = { from = from, to = to, c = c }
        end
    end
    for _, part in ipairs(first) do Add(part.from, math_min(part.to, at), part.c) end
    for _, part in ipairs(second) do Add(math_max(part.from, at), part.to, part.c) end
    for _, part in ipairs(parts) do
        local c = part.c
        if c then
            -- crafts of a candidate from its first skill to s, so a part of a stretch is one subtraction
            local sum, had = over.sums[c], used[c]
            if not sum then
                sum = { [c.lo] = 0 }
                for s = c.lo, math_min(c.gray, search.target) - 1 do sum[s + 1] = sum[s] + (c.ch[s] > 0 and 1 / c.ch[s] or 0) end
                over.sums[c] = sum
            end
            local crafts = sum[part.to] - sum[part.from]
            local net, _, sold = Net(c, crafts, search.vendorOnly, c.cap and (c.cap - (had or 0)))
            loss, seconds = loss + net + (had and 0 or c.learnCost), seconds + crafts * c.time
            used[c] = (had or 0) + sold
        end
    end
    return parts, loss, seconds
end

-- One slice of step 4: the route that changes over once between Balanced's two neighbours and lies nearest to even, when
-- one is nearer than the best so far. Returns whether every skill was tried, and the steps
local function OverStep(search, budget)
    local over, work = search.over, 0
    local one, two = over.one, over.two
    while over.at < search.target do
        for way = 1, 2 do
            local parts, loss, seconds = Crossed(search, over, way == 1 and one or two, way == 1 and two or one, over.at)
            local _, _, far = Shares(search, loss, seconds)
            if far < over.far - EPS then over.parts, over.far = parts, far end
            work = work + FM.LEVEL_PART_STEPS * (#one + #two)
        end
        over.at = over.at + 1
        if work >= budget then return false, work end
    end
    search.route = over.parts and RouteOf(search, over.parts) or search.best and search.best.route or search.ends.cheapest
    return true, work
end

-- The next run Balanced needs, or its route (search.route)
local function BalanceNext(search)
    local ends = search.ends
    for _, mode in ipairs({ "fastest", "cheapest" }) do
        if not ends[mode] then
            search.run, search.runMode = Run(search, RULES[mode]), mode
            return
        end
    end
    local fast, cheap = ends.fastest.total, ends.cheapest.total
    if cheap.seconds - fast.seconds <= EPS or cheap.result - fast.result <= TIE then
        search.route = ends.cheapest
        return
    end
    if not search.low then search.low, search.high = Point(search, ends.fastest), Point(search, ends.cheapest) end
    local low, high = search.low, search.high
    if not search.even and search.runs < BALANCE.RUNS then
        local price = (low.loss - high.loss) / (high.seconds - low.seconds)
        search.line = low.loss + price * low.seconds
        search.run, search.runMode = Run(search, { loss = 1, seconds = price, tie = TIE }), nil
        search.runs = search.runs + 1
        return
    end
    if search.even then
        search.route = search.best.route
    else
        search.over = { at = search.from + 1, one = low.route.parts, two = high.route.parts, sums = {},
            far = search.best and search.best.far or 1 }
    end
end

-- Balanced's run between its neighbours is complete: a route under their line is the neighbour on its side of x = y
local function BalanceRan(search, route)
    local p = Point(search, route)
    local low, high = search.low, search.high
    local price = (low.loss - high.loss) / (high.seconds - low.seconds)
    if p.loss + price * p.seconds >= search.line - TIE or p.seconds <= low.seconds + EPS or p.seconds >= high.seconds - EPS
        or p.loss >= low.loss or p.loss <= high.loss then
        search.runs = BALANCE.RUNS -- none in between
        return
    end
    if not search.best or p.far < search.best.far then search.best = p end
    if math_abs(p.x - p.y) <= BALANCE.EVEN then search.even = true end
    if p.x < p.y then search.low = p else search.high = p end
end

---------------------------------------------------------------- the search of a route

-- A search for the route of a mode over candidates from skill `from` to `target`; opts: mode (FM.LEVEL_MODES, Cheapest
-- by default), vendorOnly, bonus (Working Overtime's), ends (Balanced: the Fastest and Cheapest routes of the same
-- inputs where known, { fastest, cheapest }; those it works out are added), cuts ({ [skill] = true }: RouteOf)
function FM.LevelSearch(cands, from, target, opts)
    opts = opts or {}
    from = math_max(1, math_floor(tonumber(from) or 1))
    target = math_floor(tonumber(target) or FM.PROFESSION_MAX_SKILL)
    local mode = (RULES[opts.mode] or opts.mode == "balanced") and opts.mode or "cheapest"
    local search = { cands = cands, from = from, target = target, vendorOnly = opts.vendorOnly and true or false,
        bonus = opts.bonus or 0, mode = mode, ends = opts.ends or {}, runs = 0, ran = 0, cuts = opts.cuts or {} }
    Ready(cands, from, target, search.bonus)
    return search
end

-- One slice of the search, about budget steps of work; true when search.route is there
function FM.LevelSearchStep(search, budget)
    budget = budget or math_huge
    while not search.route do
        if not search.run and not search.over then
            if search.mode == "balanced" then
                BalanceNext(search)
            else
                search.run, search.runMode = Run(search, RULES[search.mode]), search.mode
            end
        end
        local run = search.run
        if search.over then
            local _, work = OverStep(search, budget)
            budget = budget - work
            if budget <= 0 and not search.route then return false end
        elseif run then
            local done, work = RunStep(search, run, budget)
            budget = budget - work
            if done then
                local route = RouteOf(search, RunParts(search, run))
                search.run, search.ran = nil, search.ran + 1
                if search.mode ~= "balanced" then
                    search.route = route
                elseif search.runMode then
                    search.ends[search.runMode] = route
                else
                    BalanceRan(search, route)
                end
            end
            if budget <= 0 and not search.route then return false end
        end
    end
    return true
end

-- How far a search is, 0 to 1: its run's skills; Balanced counts every run it may need and its change-over, so it can
-- end early
function FM.LevelSearchProgress(search)
    local run, over = search.run, search.over
    local span = math_max(1, search.target - search.from)
    if search.mode ~= "balanced" then return run and (run.b - search.from - 1) / span or 0 end
    local runs = BALANCE.RUNS + 2
    if over then return math_min(1, (runs + (over.at - search.from - 1) / span) / (runs + 1)) end
    return (search.ran + (run and (run.b - search.from - 1) / span or 0)) / (runs + 1)
end

-- The whole route of a mode at once (the tests; FM.LevelRoute slices it)
function FM.LevelPlan(cands, from, target, opts)
    local search = FM.LevelSearch(cands, from, target, opts)
    FM.LevelSearchStep(search)
    return search.route
end

---------------------------------------------------------------- the route shown (Learn's Level up list)

-- The inputs the routes kept belong to (sig), the routes by mode, the candidates, the mode asked for last, and the work
-- that runs: { mode, next = the recipe to read, search, since }
local shown = { sig = nil, routes = {}, mode = nil, job = nil }

-- A mode's route when it is there, with what every mode's has alike (FM.LevelRoute gives routes out only through here: the
-- two Balanced starts from are kept before it is ready, FRV-630): the rank of Working Overtime its footer names, the
-- profession's ranks still to train (FM.ProfessionRanksAhead) and what those cost together, what the filters left out
-- (one { lo, gray } per recipe) and the character's level
local function Kept(mode)
    local route = shown.routes[mode]
    if route then
        route.rank, route.ranks, route.training = shown.rank, shown.ranks, shown.training
        route.left, route.level = shown.left, shown.level
    end
    return route
end

-- The filters as a part of a route's key
local function FiltersKey(filters)
    local parts = {}
    for i, name in ipairs({ "vendor", "trainer", "ah", "craftOver", "learnOver" }) do
        parts[i] = filters and filters[name] == false and "0" or "1"
    end
    return table_concat(parts)
end
FM.LevelFiltersKey = FiltersKey

-- The route of a character's profession (p: an entry of FM.sources.profs) to a target skill in a mode (FM.LEVEL_MODES,
-- Cheapest by default): the route when it is ready, else nil and "busy" while it is worked out in slices (the table is
-- drawn again when it is ready). Every mode's route is kept until the marketplace's pass (which reads the recipes and the
-- skill), the profession, Target skill, a filter or Vendor only asked for change; Balanced keeps the two it starts from too. It
-- computes whatever it is asked for: the list asks only for what Auto-refresh or Refresh let through (FRV-673,
-- ui/LevelUp.lua). there: only a route that is ready, no search starts (you cancelled it, FRV-1208). filters and level:
-- FM.LevelCandidate's (FRV-1322); with learnOver false the route ends at the cap its level can train to
function FM.LevelRoute(p, target, vendorOnly, mode, there, filters, level)
    if type(p) ~= "table" then return nil, "none" end
    local trade = FM.trade
    if type(trade) ~= "table" or trade.empty or trade.busy then return nil, "busy" end
    mode = mode or "cheapest"
    local sig = table_concat({ tostring(p.char), tostring(p.name), tostring(p.skill), tostring(p.max), tostring(target),
        vendorOnly and "1" or "0", FiltersKey(filters), tostring(level), tostring(trade) }, "|")
    if there then return shown.sig == sig and Kept(mode) or nil, "stopped" end
    local cause = "inputs" -- what starts its search, for the loader (FRV-950): another mode, or as follows
    if shown.sig ~= sig then
        if shown.trade ~= trade then cause = shown.trade and FM.TradeCause() or "tab" end -- new numbers, or its first look
        shown = { sig = sig, routes = {}, cands = {}, trade = trade }
        shown.bonus, shown.rank = FM.LevelBonus(p) -- Working Overtime's
        shown.crafts, shown.rows = Recipes(p)
        shown.next, shown.left, shown.level = 1, {}, level
        shown.ranks, shown.target = FM.ProfessionRanksAhead(p, target, level, filters and filters.learnOver == false)
        shown.training, shown.cuts = 0, {}
        for _, rank in ipairs(shown.ranks) do
            shown.cuts[rank.at] = true
            if not rank.stop then shown.training = shown.training + (rank.cost or 0) end
        end
    end
    shown.mode = mode
    local kept = Kept(mode)
    if kept then return kept end
    if shown.job and shown.job.mode == mode then return nil, "busy" end
    local state = shown
    local job = { mode = mode, since = GetTime and GetTime() or 0, cause = cause }
    state.job = job
    local inline = true
    local function Step()
        if shown ~= state or state.job ~= job then return end -- other inputs or another mode replaced this one
        local budget = FM.LEVEL_BUDGET
        -- the candidates first, once for all modes
        while state.crafts and budget > 0 do
            local craft = state.crafts[state.next]
            if craft then
                local c, left = FM.LevelCandidate(craft, state.rows[craft], trade.nowMinutes, filters, level) -- the pass's time
                if c then state.cands[#state.cands + 1] = c else state.left[#state.left + 1] = left end
                state.next = state.next + 1
                budget = budget - FM.LEVEL_RECIPE_STEPS
            else
                state.crafts, state.rows = nil, nil
            end
        end
        if not state.crafts and budget > 0 then
            job.search = job.search or FM.LevelSearch(state.cands, p.skill, state.target, { mode = mode,
                vendorOnly = vendorOnly, bonus = state.bonus, ends = state.routes, cuts = state.cuts })
            if FM.LevelSearchStep(job.search, budget) then
                state.routes[mode] = job.search.route
                state.job = nil
                if not inline and state.mode == mode and FM.RefreshTable then FM.RefreshTable() end
                return
            end
        end
        if C_Timer and C_Timer.After then C_Timer.After(0, Step) end
    end
    Step()
    inline = false
    kept = Kept(mode)
    if kept then return kept end
    return nil, "busy"
end

-- Whether a mode's route is there for the inputs asked for last
function FM.LevelRouteKept(mode)
    return shown.routes[mode] ~= nil
end

-- The search that runs ends without a route (FM.CancelLevelRoute); the routes kept stay
function FM.LevelRouteStop()
    shown.job = nil
end

-- Whether the route asked for last is being worked out now, since when (GetTime()), how far it is, 0 to 1, and what
-- started it (FM.TIMING_WHY) (the loader over the list, ui/table/Busy.lua)
function FM.LevelBusy()
    local job = shown.job
    if not job or job.mode ~= shown.mode then return false end
    return true, job.since, job.search and FM.LevelSearchProgress(job.search) or 0, job.cause
end
