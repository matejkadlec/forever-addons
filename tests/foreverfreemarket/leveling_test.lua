-- ForeverFreeMarket trade/Leveling.lua: the Level up route (FRV-539, the rule measured in FRV-531; its modes FRV-629).
-- Rules:
--   * chance of a point at skill s: 1 below yellow, (gray - s) / (gray - yellow) from yellow, 0 from gray; Working
--     Overtime adds 4 points per rank while there is a chance, at most 1
--   * crafts of a stretch a to b: the sum of 1 / chance over a to b - 1
--   * what comes back: a stacking product with 30+ units bought a day, gear with 8+ (FRV-629), on the AH after the cut,
--     at most half a day's buyers per recipe (gear: whole pieces), the rest and everything else at the vendor; nothing
--     on the AH with Vendor only
--   * modes: Cheapest the smallest total (materials - comes back + recipes; a profit lowers it), equal totals take less
--     time; Fastest the least time, equal times the better total; Profitable only stretches in plus after the recipe's
--     price, gaps between them; Balanced between Fastest and Cheapest, about the same share of both given up
--   * a recipe's price counted once, two neighbouring stretches never of one recipe, a range without a recipe a gap, an
--     unknown cast time the median of the others and marked
--   * candidates: known recipes cost nothing to learn, a way's price otherwise; a trainer not opened yet at no price; no
--     vendor without a price, no way behind a standing you lack, no specialization you lack, no unpriced materials, no
--     recipe bound to one place (the Black Anvil), none with a cooldown (FRV-922)
--   * each candidate is priced by the row of the character's own recipe, not by another character's or recipe's of the
--     same product (FRV-923); one without a row of its own stays on the route at the product's row
--   * a stretch goes to Picks and the sniper as the recipe of the character the route is for (FRV-1305)

local H = require("harness")

local FILES = { "core/Core.lua", "trade/SkillUp.lua", "trade/Places.lua", "trade/Ranks.lua", "trade/Leveling.lua", "trade/LevelSpans.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    return FM, env
end

-- A candidate as FM.LevelCandidate makes one: bands, the skill its way asks, its price, cost per craft, what a unit
-- brings at a vendor and on the AH (net, cap per stretch)
local function Cand(key, o)
    return { key = key, craft = { key = key }, yellow = o.yellow, gray = o.gray, learnAt = o.learnAt or 0,
        learnCost = o.learnCost or 0, way = { unknown = o.unknown }, cost = o.cost or 0, makes = o.makes or 1,
        vendor = o.vendor or 0, ahNet = o.ahNet, cap = o.cap, seconds = o.seconds }
end

-- "from-to key" per stretch ("gap" for a range without a recipe)
local function Shape(route)
    local parts = {}
    for i, st in ipairs(route.stretches) do parts[i] = st.from .. "-" .. st.to .. " " .. (st.gap and "gap" or st.key) end
    return table.concat(parts, ", ")
end

local function Near(a, b) return math.abs(a - b) < 1e-6 end

H.test("level up: the chance of a point and the crafts a stretch takes", function()
    local FM = Load()
    H.eq(FM.LevelChance(50, 90, 49), 1, "below yellow: every craft")
    H.eq(FM.LevelChance(50, 90, 50), 1, "at yellow: (90 - 50) / 40")
    H.eq(FM.LevelChance(50, 90, 70), 0.5, "halfway to gray")
    H.eq(FM.LevelChance(50, 90, 90), 0, "gray: none")
    H.eq(FM.LevelChance(50, 90, 70, 0.08), 0.58, "Working Overtime 2/5: 8 points more")
    H.eq(FM.LevelChance(50, 90, 40, 0.2), 1, "never above 1")
    H.eq(FM.LevelChance(50, 90, 95, 0.2), 0, "gray stays none")
    H.eq(FM.LevelChance(20, 20, 19), 1, "yellow and gray in one point: every craft below it")
    -- 68 to 72 of one recipe (yellow 50, gray 90): 1/0.55 + 1/0.525 + 1/0.5 + 1/0.475
    local route = FM.LevelPlan({ Cand("1", { yellow = 50, gray = 90 }) }, 68, 72)
    H.eq(Shape(route), "68-72 1", "one stretch")
    H.eq(Near(route.stretches[1].crafts, 1 / 0.55 + 1 / 0.525 + 1 / 0.5 + 1 / 0.475), true, "the expected crafts")
    H.same({ route.stretches[1].chanceFrom, route.stretches[1].chanceTo }, { 0.55, 0.475 }, "the chance at its start and end")
    route = FM.LevelPlan({ Cand("1", { yellow = 50, gray = 90 }) }, 68, 72, { bonus = 0.08 })
    H.eq(Near(route.stretches[1].crafts, 1 / 0.63 + 1 / 0.605 + 1 / 0.58 + 1 / 0.555), true, "fewer with Working Overtime")
end)

H.test("level up: the cheaper of two recipes, and equal totals take less time", function()
    local FM = Load()
    local cheap = Cand("1", { yellow = 100, gray = 100, cost = 10 })
    local dear = Cand("2", { yellow = 100, gray = 100, cost = 20 })
    local route = FM.LevelPlan({ dear, cheap }, 1, 51)
    H.eq(Shape(route), "1-51 1", "the cheaper one all the way")
    H.same({ route.total.materials, route.total.result, route.total.crafts }, { 500, -500, 50 }, "50 crafts at 10c")
    -- both cost nothing: the one that needs fewer crafts (chance 1 against 0.5 from yellow 1)
    local sure = Cand("3", { yellow = 100, gray = 100 })
    local slow = Cand("4", { yellow = 1, gray = 199 })
    route = FM.LevelPlan({ slow, sure }, 1, 11)
    H.eq(Shape(route), "1-11 3", "the same total: fewer crafts take less time")
    -- and the one whose crafts are quicker, though it needs more of them
    sure.seconds, slow.seconds = 60, 5
    route = FM.LevelPlan({ slow, sure }, 1, 11)
    H.eq(Shape(route), "1-11 4", "the same total: the quicker one")
end)

H.test("level up: a recipe's price is counted once, also when the route comes back to it", function()
    local FM = Load()
    -- A from 1 (10c a craft, a plan of 50c), B only from 50 to 60 at 1c a craft: B saves 90c, more than A's plan again
    local a = Cand("A", { yellow = 100, gray = 200, cost = 10, learnCost = 50, learnAt = 1 })
    local b = Cand("B", { yellow = 60, gray = 60, cost = 1, learnAt = 50 })
    local route = FM.LevelPlan({ a, b }, 1, 100)
    H.eq(Shape(route), "1-50 A, 50-60 B, 60-100 A", "A, B in between, A again")
    H.same({ route.stretches[1].recipe, route.stretches[3].recipe }, { 50, 0 }, "A's plan on its first stretch only")
    H.eq(route.total.recipes, 50, "the recipes once")
    H.eq(route.total.result, -(49 * 10 + 10 * 1 + 40 * 10) - 50, "the result counts it once")
    -- a plan whose cheaper crafts pay for it over a long stretch wins
    local plan = Cand("P", { yellow = 100, gray = 100, cost = 5, learnCost = 200 })
    local known = Cand("K", { yellow = 100, gray = 100, cost = 10 })
    route = FM.LevelPlan({ plan, known }, 1, 99)
    H.eq(Shape(route), "1-99 P", "98 crafts save 490c, the plan costs 200c")
    H.eq(route.total.recipes, 200, "its price")
end)

H.test("level up: the AH takes at most half a day's buyers per stretch, the rest goes to the vendor", function()
    local FM = Load()
    -- 40 bought a day: 20 per stretch at 1s after the cut, the rest at 10c
    local stone = Cand("S", { yellow = 100, gray = 100, cost = 50, ahNet = 100, cap = 20, vendor = 10 })
    local net, back, sold = FM.LevelNet(stone, 30, false)
    H.same({ net, back, sold }, { 30 * 50 - (20 * 100 + 10 * 10), 2100, 20 }, "30 crafts: 20 on the AH, 10 at the vendor")
    local route = FM.LevelPlan({ stone }, 1, 31)
    H.eq(Shape(route), "1-31 S", "one stretch")
    H.same({ route.stretches[1].sold, route.stretches[1].vendorUnits, route.stretches[1].back }, { 20, 10, 2100 },
        "its AH share once")
    -- one recipe's run is one stretch: never split to sell its share twice
    route = FM.LevelPlan({ stone, Cand("G", { yellow = 100, gray = 100, cost = 1000 }) }, 1, 61)
    H.eq(Shape(route), "1-61 S", "a single stretch of 60 crafts")
    H.eq(route.stretches[1].sold, 20, "20 on the AH, not 40")
    -- Vendor only: nothing on the AH
    route = FM.LevelPlan({ stone }, 1, 31, { vendorOnly = true })
    H.same({ route.stretches[1].sold, route.stretches[1].back, route.vendorOnly }, { 0, 300, true }, "30 at the vendor")
    -- a product made two at a time: twice the units
    local pair = Cand("2", { yellow = 100, gray = 100, cost = 50, ahNet = 100, cap = 20, vendor = 10, makes = 2 })
    H.same({ select(2, FM.LevelNet(pair, 30, false)), select(3, FM.LevelNet(pair, 30, false)) }, { 20 * 100 + 40 * 10, 20 },
        "60 units: 20 on the AH")
end)

H.test("level up: a profit that pays for a plan lowers the total", function()
    local FM = Load()
    local plan = Cand("P", { yellow = 100, gray = 100, cost = 100, learnCost = 5000, ahNet = 400, cap = 1000 })
    local known = Cand("K", { yellow = 100, gray = 100, cost = 50 })
    local route = FM.LevelPlan({ known, plan }, 1, 51)
    H.eq(Shape(route), "1-51 P", "the plan: 50 crafts bring 15,000c over their materials")
    H.same({ route.total.materials, route.total.back, route.total.recipes, route.total.result },
        { 5000, 20000, 5000, 10000 }, "a result of +1g")
    H.eq(route.stretches[1].result, 10000, "the stretch's own result")
end)

H.test("level up: a range no recipe covers is a stretch of its own; the route starts at your skill", function()
    local FM = Load()
    local low = Cand("L", { yellow = 20, gray = 20 })
    local high = Cand("H", { yellow = 50, gray = 50, learnAt = 30 })
    local route = FM.LevelPlan({ low, high }, 1, 50)
    H.eq(Shape(route), "1-20 L, 20-30 gap, 30-50 H", "the gap from 20 to 30")
    H.eq(route.stretches[2].crafts, nil, "no crafts in it")
    -- from 25: the gap first
    route = FM.LevelPlan({ low, high }, 25, 50)
    H.eq(Shape(route), "25-30 gap, 30-50 H", "from your skill")
    -- at the target already: nothing
    route = FM.LevelPlan({ low, high }, 50, 50)
    H.eq(#route.stretches, 0, "no stretch")
    -- a recipe from 150: a route from 150 to 300
    local late = Cand("T", { yellow = 300, gray = 300, learnAt = 100 })
    route = FM.LevelPlan({ late }, 150, 300)
    H.eq(Shape(route), "150-300 T", "from 150")
end)

H.test("level up: the time of a stretch; an unknown cast time counts with the median and is marked", function()
    local FM = Load()
    local route = FM.LevelPlan({ Cand("1", { yellow = 100, gray = 100, seconds = 3.5 }) }, 1, 11)
    H.same({ route.stretches[1].seconds, route.total.seconds, route.total.secondsEst }, { 35, 35, nil }, "10 x 3.5s")
    -- unknown: the median of the others (3, 4 and 20 s: 4 s), not dropped; Fastest takes it where it is the quickest
    local cands = { Cand("1", { yellow = 20, gray = 20, seconds = 3 }), Cand("2", { yellow = 1, gray = 2, seconds = 20 }),
        Cand("3", { yellow = 1, gray = 2, seconds = 4 }), Cand("4", { yellow = 100, gray = 100, learnAt = 20 }) }
    route = FM.LevelPlan(cands, 1, 30, { mode = "fastest" })
    H.eq(Shape(route), "1-20 1, 20-30 4", "the one without a cast time is there")
    H.same({ route.stretches[1].secondsEst, route.stretches[2].secondsEst, route.stretches[2].seconds },
        { nil, true, 40 }, "10 crafts of 4 s, an estimate")
    H.same({ route.total.seconds, route.total.secondsEst }, { 19 * 3 + 40, true }, "so is the total")
    -- none known: a usual craft
    route = FM.LevelPlan({ Cand("1", { yellow = 100, gray = 100 }) }, 1, 11)
    H.same({ route.total.seconds, route.total.secondsEst }, { 10 * FM.LEVEL_SECONDS, true }, "nothing known at all")
end)

---------------------------------------------------------------- the modes (FRV-629)

-- Six recipes from 1 to 100: quick and dear, slow and cheap, gear that earns on the AH for a while, a plan to buy
local function Recipes()
    return {
        Cand("quick", { yellow = 100, gray = 120, cost = 900, vendor = 100, seconds = 5 }),
        Cand("middle", { yellow = 80, gray = 120, cost = 420, vendor = 60, seconds = 14 }),
        Cand("slow", { yellow = 60, gray = 140, cost = 120, vendor = 40, seconds = 60 }),
        Cand("knife", { yellow = 70, gray = 110, learnAt = 30, cost = 300, vendor = 100, ahNet = 420, cap = 12, seconds = 25 }),
        Cand("plan", { yellow = 90, gray = 130, learnAt = 40, learnCost = 2000, cost = 100, vendor = 90, seconds = 45 }),
        Cand("stone", { yellow = 20, gray = 40, cost = 50, vendor = 10, ahNet = 60, cap = 20, seconds = 4 }),
    }
end

-- Each mode against the others and against what it promises, over a set of recipes
local function CheckModes(FM, cands, from, target, label)
    local r = {}
    for _, mode in ipairs(FM.LEVEL_MODES) do r[mode] = FM.LevelPlan(cands, from, target, { mode = mode }).total end
    for mode, t in pairs(r) do
        H.eq(r.fastest.seconds <= t.seconds + 1e-6 or mode == "profitable", true, label .. ": Fastest is no slower than " .. mode)
        -- Profitable leaves the points that lose gold out, so only a Profitable route without gaps is comparable
        H.eq(r.cheapest.result >= t.result - 1 or (mode == "profitable" and t.gaps > 0), true,
            label .. ": Cheapest leaves no less than " .. mode)
    end
    H.same({ r.balanced.seconds <= r.cheapest.seconds + 1e-6, r.balanced.seconds >= r.fastest.seconds - 1e-6,
        r.balanced.result <= r.cheapest.result + 1, r.balanced.result >= r.fastest.result - 1 }, { true, true, true, true },
        label .. ": Balanced lies between both")
    return r
end

H.test("level up modes: Fastest, Cheapest and Balanced between them", function()
    local FM = Load()
    local r = CheckModes(FM, Recipes(), 1, 100, "1 to 100")
    H.eq(r.cheapest.result > r.fastest.result + 10000, true, "far apart in gold")
    H.eq(r.cheapest.seconds > 2 * r.fastest.seconds, true, "and in time")
    H.eq(r.balanced.seconds > r.fastest.seconds and r.balanced.seconds < r.cheapest.seconds, true, "Balanced is neither")
    local x = (r.balanced.seconds - r.fastest.seconds) / (r.cheapest.seconds - r.fastest.seconds)
    local y = (r.cheapest.result - r.balanced.result) / (r.cheapest.result - r.fastest.result)
    H.eq(math.max(x, y) < 0.5, true, string.format("less than half of each given up: %.2f of the time, %.2f of the gold", x, y))
    H.eq(math.abs(x - y) < 0.15, true, string.format("about the same share: %.2f and %.2f", x, y))
    H.eq(FM.LevelPlan(Recipes(), 1, 100).total.result, r.cheapest.result, "Cheapest without a mode")
end)

H.test("level up modes: one route fastest and cheapest is Balanced's too", function()
    local FM = Load()
    local best = Cand("1", { yellow = 100, gray = 100, cost = 10, seconds = 5 })
    local worse = Cand("2", { yellow = 100, gray = 100, cost = 20, seconds = 9 })
    local route = FM.LevelPlan({ worse, best }, 1, 50, { mode = "balanced" })
    H.eq(Shape(route), "1-50 1", "the same route at both ends")
    -- equal times: Fastest takes the better total
    local same = Cand("3", { yellow = 100, gray = 100, cost = 8, seconds = 5 })
    H.eq(Shape(FM.LevelPlan({ best, same }, 1, 50, { mode = "fastest" })), "1-50 3", "as quick and cheaper")
end)

H.test("level up modes: the modes keep their promises over many sets of recipes", function()
    local FM = Load()
    local seed = 7
    local function Rand(lo, hi) -- the same sets on every machine
        seed = (seed * 16807) % 2147483647
        return lo + seed % (hi - lo + 1)
    end
    for case = 1, 25 do
        local cands = { Cand("base", { yellow = 60, gray = 160, cost = 40, seconds = 10 }) } -- every point has a recipe
        for i = 1, 8 do
            local learnAt = Rand(0, 50)
            local yellow = learnAt + Rand(0, 30)
            local cost = Rand(20, 400)
            local c = { learnAt = learnAt, yellow = yellow, gray = yellow + Rand(5, 40), cost = cost,
                learnCost = Rand(0, 2) * 300, vendor = math.floor(cost * Rand(0, 60) / 100), seconds = Rand(3, 60) }
            if Rand(1, 3) == 1 then c.ahNet, c.cap = math.floor(cost * Rand(70, 160) / 100), Rand(4, 30) end
            if c.ahNet and c.ahNet <= c.vendor then c.ahNet, c.cap = nil, nil end
            cands[#cands + 1] = Cand("r" .. i, c)
        end
        CheckModes(FM, cands, 1, 80, "set " .. case)
        local route = FM.LevelPlan(cands, 1, 80, { mode = "profitable" })
        local at, plus = 1, true
        for _, st in ipairs(route.stretches) do
            if st.from ~= at or not (st.gap or st.result > 0) then plus = false end
            at = st.to
        end
        H.same({ plus, at }, { true, 80 }, "set " .. case .. ": every stretch of Profitable in plus, the rest gaps")
    end
end)

H.test("level up modes: Profitable skips what loses gold, its recipes pay their price", function()
    local FM = Load()
    -- gear that earns 20c a craft at the vendor from 10 to 20; a plan that earns 5c a craft and costs 60c pays over 20
    -- points (40c of it), not over 10; nothing earns from 1 to 10 or from 60
    local gear = Cand("G", { yellow = 20, gray = 20, learnAt = 10, cost = 10, vendor = 30 })
    local plan = Cand("P", { yellow = 60, gray = 60, learnAt = 30, cost = 10, vendor = 15, learnCost = 60 })
    local loss = Cand("L", { yellow = 100, gray = 100, cost = 10, vendor = 4 })
    local route = FM.LevelPlan({ gear, plan, loss }, 1, 80, { mode = "profitable" })
    H.eq(Shape(route), "1-10 gap, 10-20 G, 20-30 gap, 30-60 P, 60-80 gap", "the profitable stretches and the gaps")
    H.same({ route.total.gaps, route.total.result }, { 9 + 10 + 20, 200 + 90 }, "39 points without one, the best total")
    H.eq(route.stretches[4].result, 30 * 5 - 60, "the plan paid for")
    plan.gray, plan.yellow = 40, 40
    route = FM.LevelPlan({ gear, plan, loss }, 1, 80, { mode = "profitable" })
    H.eq(Shape(route), "1-10 gap, 10-20 G, 20-80 gap", "over 10 points the plan does not pay")
    -- the AH's buyers used up: a gap rather than a loss
    local ring = Cand("R", { yellow = 100, gray = 100, cost = 10, vendor = 4, ahNet = 30, cap = 15 })
    route = FM.LevelPlan({ ring }, 1, 41, { mode = "profitable" })
    H.eq(route.total.gaps > 0 and route.total.result >= 15 * 20 - 10, true, "it stops where its buyers do: " .. Shape(route))
    -- everything at the vendor: nothing earns
    route = FM.LevelPlan({ ring }, 1, 41, { mode = "profitable", vendorOnly = true })
    H.eq(Shape(route), "1-41 gap", "Vendor only works in every mode")
end)

-- The ticket's case: at Blacksmithing 87 the old route crafted leggings that only a vendor takes, at a loss, while a
-- knife and a dagger that sell on the AH earn
H.test("level up modes: gear that sells on the AH beats a pair of leggings sold to the vendor at a loss", function()
    local FM = Load()
    local function Cands()
        return {
            Cand("leggings", { yellow = 115, gray = 130, cost = 1753, vendor = 577, seconds = 8.5 }),
            Cand("knife", { yellow = 110, gray = 140, cost = 2524, vendor = 915, ahNet = 3353, cap = 14, seconds = 25.5 }),
            Cand("dagger", { yellow = 115, gray = 145, cost = 5126, vendor = 2107, ahNet = 5892, cap = 17, seconds = 25.5 }),
        }
    end
    for _, mode in ipairs({ "cheapest", "profitable" }) do
        local route = FM.LevelPlan(Cands(), 87, 112, { mode = mode })
        for _, st in ipairs(route.stretches) do
            H.eq(st.key == "knife" or st.key == "dagger", true, mode .. ": " .. Shape(route))
            H.eq(st.result > 0 and st.vendorUnits < 1e-6, true, mode .. ": on the AH, in plus")
        end
        H.eq(route.total.gaps, 0, mode .. ": no gap")
    end
    H.eq(Shape(FM.LevelPlan(Cands(), 87, 112, { mode = "fastest" })), "87-112 leggings", "Fastest: the quick leggings")
    -- Vendor only: the leggings lose the least
    H.eq(Shape(FM.LevelPlan(Cands(), 87, 112, { vendorOnly = true })), "87-112 leggings", "Vendor only: all at the vendor")
end)

-- The candidates from the sources and the pass's rows (FM.LevelCandidates)
local CHAR = "Smith-Realm"

local function Sources(FM, crafts, later, rows)
    local byKey = {}
    for _, c in ipairs(crafts) do byKey[c.key] = c end
    FM.sources = { byChar = { [CHAR] = byKey }, laterByChar = { [CHAR] = later or {} }, built = 1 }
    FM.trade = { crafts = rows, learn = {}, nowMinutes = 100 }
end

local function Craft(key, spell, o)
    o = o or {}
    return { key = key, spell = spell, profName = o.prof or "Blacksmithing", learned = o.learned ~= false,
        learnAll = o.learnAll, specNeed = o.specNeed, makes = 1 }
end

H.test("level up: the candidates: a known recipe costs nothing to learn, a way's price otherwise", function()
    local FM = Load()
    FM.SKILL_UP_BANDS = { [10] = 50090, [11] = 55095, [12] = 40055, [13] = 60100, [14] = 60100, [15] = 60100, [16] = 60100,
        [17] = 60100, [18] = 60100 }
    FM.ItemStacks = function(key) return key == "103" end
    FM.VendorPays = function(key) return key == "103" and 5 or 25 end
    FM.CraftStations = function() return {} end
    FM.RouteRepLocked = function(_, route) return route.rep end
    local crafts = {
        Craft("101", 10),
        Craft("102", 11, { learned = false, learnAll = { { kind = "trainer", price = 300, req = 15 } } }),
        Craft("103", 12, { learned = false, learnAll = { { kind = "trainer", unvisited = true, est = true, req = 40 } } }),
        -- a vendor QuestieDB names (no price): no candidate
        Craft("104", 13, { learned = false, learnAll = { { kind = "vendor", unvisited = true, req = 50 } } }),
        -- only behind a standing you lack: none
        Craft("105", 14, { learned = false, learnAll = { { kind = "vendor", price = 100, req = 50, rep = true } } }),
        -- a specialization you have none of: none
        Craft("106", 15, { learned = false, specNeed = "Weaponsmith", learnAll = { { kind = "trainer", price = 1, req = 1 } } }),
        -- another profession: none
        Craft("107", 16, { prof = "Mining" }),
        -- materials without a price: none
        Craft("108", 17),
    }
    -- only at the Black Anvil (a spell focus in one place): none
    local anvil = Craft("110", 10)
    anvil.focusPlaces = { ["Black Anvil"] = "Blackrock Depths" }
    crafts[#crafts + 1] = anvil
    local later = { Craft("109", 18, { learned = false, learnAll = { { kind = "trainer", price = 900, req = 125 } } }) }
    local rows = {}
    for _, key in ipairs({ "101", "102", "103", "104", "105", "106", "107", "109", "110" }) do
        rows[#rows + 1] = { key = key, cost = 40, sell = 200, buyersDay = 60 }
    end
    rows[#rows + 1] = { key = "108", cost = 40, missing = "999" }
    Sources(FM, crafts, later, rows)
    local cands = FM.LevelCandidates({ char = CHAR, name = "Blacksmithing", skill = 1, current = true })
    local got = {}
    for _, c in ipairs(cands) do
        got[#got + 1] = string.format("%s:%d@%d%s", c.key, c.learnCost, c.learnAt, c.way.unknown and "?" or "")
    end
    H.eq(table.concat(got, " "), "101:0@0 102:300@15 103:0@40? 109:900@125", "known, trainer, not opened yet, later")
    -- the AH: 103 stacks with 60 bought a day: 30 per recipe at 2s less the cut; 101 is gear with 60 bought a day, so it
    -- counts there too (FRV-629)
    local byKey = {}
    local function Read()
        for _, c in ipairs(FM.LevelCandidates({ char = CHAR, name = "Blacksmithing", skill = 1, current = true })) do
            byKey[c.key] = c
        end
    end
    Read()
    H.same({ byKey["103"].ahNet, byKey["103"].cap, byKey["103"].vendor }, { 190, 30, 5 }, "a stone on the AH")
    H.same({ byKey["101"].ahNet, byKey["101"].cap, byKey["101"].vendor }, { 190, 30, 25 }, "gear on the AH")
    -- a stone under 30 bought a day and gear under 8: the vendor; gear sells whole pieces of half a day's buyers
    rows[3].buyersDay, rows[1].buyersDay = 29, 7.9
    Read()
    H.same({ byKey["103"].ahNet, byKey["101"].ahNet, byKey["101"].buyersDay }, { nil, nil, 7.9 }, "too few: the vendor")
    rows[1].buyersDay = 29.1
    Read()
    H.same({ byKey["101"].ahNet, byKey["101"].cap }, { 190, 14 }, "gear with 29.1 bought a day: 14 pieces")
    -- gear the vendor pays more for goes there; whether an item stacks is not known yet: the vendor
    rows[1].sell = 26
    Read()
    H.eq(byKey["101"].ahNet, nil, "24.7c after the cut against 25c")
    rows[1].sell = 200
    local stacks = FM.ItemStacks
    FM.ItemStacks = function() return nil end
    Read()
    H.eq(byKey["101"].ahNet, nil, "not known: the vendor")
    FM.ItemStacks = stacks
    -- one odd listing far above its last days (JudgeSell: capped the listing, sell what it counts at): the lower one counts
    rows[3].buyersDay, rows[3].sell, rows[3].capped = 60, 100, 800
    cands = FM.LevelCandidates({ char = CHAR, name = "Blacksmithing", skill = 1, current = true })
    for _, c in ipairs(cands) do byKey[c.key] = c end
    H.eq(byKey["103"].ahNet, 95, "a cornered listing: what it counts at, after the cut")
    -- the route over them starts at the character's skill and buys 102's recipe once
    local route = FM.LevelPlan(cands, 1, 60)
    H.eq(route.from, 1, "from skill 1")
    H.eq(route.stretches[#route.stretches].to, 60, "to the target")
end)

-- FRV-922: 50 Arcanite transmutes for 275 to 290 looked like 21 minutes and +699g; one takes 47 hours
H.test("level up: a recipe with a cooldown is on no route, in every mode, also with Vendor only (FRV-922)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "trade/CooldownData.lua", "trade/SkillUpData.lua",
        "trade/SkillUp.lua", "trade/Leveling.lua", "trade/LevelSpans.lua", "trade/Cooldowns.lua" })
    FM.ItemStacks = function() return true end
    FM.VendorPays = function(key) return key == "3577" and 50000 or 100 end
    FM.CraftStations = function() return {} end
    FM.CraftSeconds = function() return 25 end
    FM.SKILL_UP_BANDS[990001] = 300310
    local function Known(key, spell)
        return { key = key, spell = spell, profName = "Alchemy", learned = true, makes = 1 }
    end
    -- the Arcanite Bar and a second transmute of its group with the best prices, Iron to Gold (a cooldown of its own)
    -- that earns at the vendor too, and a potion that loses a little
    local crafts = { Known("12360", 17187), Known("7080", 17561), Known("3577", 11479), Known("900", 990001) }
    local rows = { { key = "12360", cost = 85864, sell = 239209, buyersDay = 650 },
        { key = "7080", cost = 1000, sell = 90000, buyersDay = 650 }, { key = "3577", cost = 10, sell = 60000, buyersDay = 650 },
        { key = "900", cost = 150, sell = 110, buyersDay = 650 } }
    for i, row in ipairs(rows) do row.craft = crafts[i] end
    Sources(FM, crafts, nil, rows)
    local p = { char = CHAR, name = "Alchemy", skill = 225, current = true }
    local cands = FM.LevelCandidates(p, 100)
    H.eq(#cands == 1 and cands[1].key, "900", "the potion alone is a candidate")
    for _, vendorOnly in ipairs({ false, true }) do
        for _, mode in ipairs(FM.LEVEL_MODES) do
            H.eq(Shape(FM.LevelPlan(FM.LevelCandidates(p, 100), 225, 290, { mode = mode, vendorOnly = vendorOnly })),
                mode == "profitable" and "225-290 gap" or "225-290 900", mode .. (vendorOnly and ", Vendor only" or ""))
        end
    end
    -- every recipe with a cooldown in the client's data
    for spell in pairs(FM.RECIPE_COOLDOWN) do
        H.eq(FM.LevelCandidate(Known("1", spell), { cost = 1 }, 100), nil, "spell " .. spell)
    end
end)

-- FRV-923: one row per character that has a recipe of the product (row.variants), each priced from its own recipes
H.test("level up: a recipe is priced by its own row, not by another character's or recipe's (FRV-923)", function()
    local FM = Load()
    FM.SKILL_UP_BANDS = { [10] = 50090, [11] = 50090, [12] = 50090 }
    FM.ItemStacks = function() return true end
    FM.CraftStations = function() return {} end
    local function Of(char, key, spell)
        local craft = Craft(key, spell)
        craft.char = char
        return craft
    end
    -- the Vest: both know it, the other character (the base row's) crafts its leather, this one buys it
    local theirs, mine = Of("Other", "101", 10), Of(CHAR, "101", 10)
    local base, own = { key = "101", cost = 460, craft = theirs }, { key = "101", cost = 595, craft = mine }
    base.variants, own.variants = { base, own }, { base, own }
    -- a bar two recipes make: the other character's is the base row
    local smelt, melt = Of("Other", "102", 11), Of(CHAR, "102", 12)
    local bar, ownBar = { key = "102", cost = 10, craft = smelt }, { key = "102", cost = 700, craft = melt }
    bar.variants, ownBar.variants = { bar, ownBar }, { bar, ownBar }
    -- one character, one recipe
    local plain = Of(CHAR, "103", 10)
    local rows = { base, bar, { key = "103", cost = 33, craft = plain } }
    Sources(FM, { mine, melt, plain }, nil, rows)
    local p = { char = CHAR, name = "Blacksmithing", skill = 1 }
    local function Read()
        local out = {}
        for _, c in ipairs(FM.LevelCandidates(p)) do out[c.key] = c end
        return out
    end
    local got = Read()
    H.same({ got["101"].cost, got["102"].cost, got["103"].cost }, { 595, 700, 33 }, "each at its own row's materials")
    H.eq(got["101"].row, own, "the stretch's row (its tooltip, clicks and menu) is this character's")
    -- the other character's route: the base rows
    FM.sources.byChar.Other = { ["101"] = theirs, ["102"] = smelt }
    p.char = "Other"
    got = Read()
    H.same({ got["101"].cost, got["102"].cost }, { 460, 10 }, "the other character's own")
    -- the sources read again since the pass: other tables of the same recipes
    p.char = CHAR
    Sources(FM, { Of(CHAR, "101", 10), Of(CHAR, "102", 12) }, nil, rows)
    got = Read()
    H.same({ got["101"].cost, got["102"].cost }, { 595, 700 }, "found by its character and spell")
    -- no own row (a recipe for a higher skill, another recipe of the product known): the same recipe's row of another
    -- character, else the product's; it stays a candidate
    local third = { key = "102", cost = 650, craft = Of("Third", "102", 12) }
    base.variants, bar.variants = nil, { bar, third }
    got = Read()
    H.same({ got["101"].cost, got["102"].cost }, { 460, 650 }, "another character's row of the same recipe")
    bar.variants = nil
    H.eq(Read()["102"].cost, 10, "else the product's row")
end)

H.test("level up: Working Overtime's rank gives the bonus, yours or another character's as saved", function()
    local FM = Load()
    FM.LegacyRankNow = function(key) return key == "workingOvertime" and 3 or 0 end
    FM.LegacyRankAt = function(char, key) return (char == "Alt" and key == "workingOvertime") and 1 or nil end
    local bonus, rank = FM.LevelBonus({ current = true })
    H.same({ Near(bonus, 0.12), rank }, { true, 3 }, "3/5: 12 points")
    bonus, rank = FM.LevelBonus({ char = "Alt" })
    H.same({ Near(bonus, 0.04), rank }, { true, 1 }, "another character's saved rank")
    H.same({ FM.LevelBonus({ char = "Nobody" }) }, { 0, 0 }, "none saved: none")
end)

---------------------------------------------------------------- the lengths of a stretch (FRV-1338)

local LONG = { min = 15, usual = 30, usualLow = 50 }
local function Plan(FM, cands, from, target, o)
    local opts = {}
    for k, v in pairs(LONG) do opts[k] = v end
    for k, v in pairs(o or {}) do opts[k] = v end
    return FM.LevelPlan(cands, from, target, opts)
end
-- A known recipe that gives a point with every craft up to a skill
local function Sure(key, gray, cost, o)
    o = o or {}
    o.yellow, o.gray, o.cost = gray, gray, cost
    return Cand(key, o)
end

H.test("level up lengths: an item is crafted at least Min. crafts times before the next one (FRV-1338)", function()
    local FM = Load()
    -- B is cheaper for 5 points in the middle alone
    local function Cands() return { Sure("A", 200, 10), Sure("B", 110, 1, { learnAt = 105 }) } end
    H.eq(Shape(FM.LevelPlan(Cands(), 100, 130)), "100-105 A, 105-110 B, 110-130 A", "no lengths: the cheapest at every skill")
    H.eq(Shape(Plan(FM, Cands(), 100, 130, { min = 1, usual = 999, usualLow = 999 })), "100-105 A, 105-110 B, 110-130 A", "Min. 1: the same")
    for _, mode in ipairs({ "cheapest", "balanced", "fastest" }) do
        local route = Plan(FM, Cands(), 100, 130, { mode = mode })
        H.same({ Shape(route), route.total.short }, { "100-130 A", 0 }, mode .. ": no 5 crafts of B")
    end
    -- B for 20 points is a run of its own
    local long = { Sure("A", 200, 10), Sure("B", 125, 1, { learnAt = 105 }) }
    H.eq(Shape(Plan(FM, long, 90, 145)), "90-105 A, 105-125 B, 125-145 A", "15, 20 and 20 crafts")
end)

H.test("level up lengths: shorter only where the route ends or nothing else leads up to a recipe (FRV-1338)", function()
    local FM = Load()
    local route = Plan(FM, { Sure("A", 200, 10) }, 100, 107)
    H.same({ Shape(route), route.total.short }, { "100-107 A", 0 }, "the route ends after 7")
    -- B starts at 110 where A gives no point any more
    route = Plan(FM, { Sure("A", 110, 10), Sure("B", 200, 10, { learnAt = 110 }) }, 100, 130)
    H.eq(Shape(route), "100-110 A, 110-130 B", "10 crafts of A, then B")
    -- two recipes for the 10 points before B: the dearer one alone, never both
    route = Plan(FM, { Sure("A", 105, 1), Sure("C", 110, 10), Sure("B", 200, 10, { learnAt = 110 }) }, 100, 130)
    H.eq(Shape(route), "100-110 C, 110-130 B", "no two short runs where one recipe covers both")
end)

H.test("level up lengths: Profitable keeps a short run that earns where nothing else does, and no gaps to get around the rule", function()
    local FM = Load()
    local loses = function() return Sure("B", 200, 10) end
    -- A earns from 110 to 122; before and after it nothing does
    local a = Sure("A", 122, 10, { learnAt = 110, vendor = 20 })
    local route = Plan(FM, { a, loses() }, 100, 130, { mode = "profitable" })
    H.same({ Shape(route), route.total.result, route.total.short }, { "100-110 gap, 110-122 A, 122-130 gap", 120, 0 }, "12 crafts between two gaps")
    route = Plan(FM, { Sure("A", 112, 10, { vendor = 20 }), loses() }, 100, 130, { mode = "profitable" })
    H.eq(Shape(route), "100-112 A, 112-130 gap", "as from the start")
    -- C earns everywhere: no 5 crafts of the dearer D behind a gap of a point
    local c, d = Sure("C", 200, 10, { vendor = 11 }), Sure("D", 116, 10, { learnAt = 111, vendor = 50 })
    route = Plan(FM, { c, d }, 100, 130, { mode = "profitable" })
    H.same({ Shape(route), route.total.short }, { "100-130 C", 0 }, "no gap as a way around")
end)

H.test("level up lengths: a rank's cap does not cut a run, and the span ends after 30 or 50 crafts (FRV-1338)", function()
    local FM = Load()
    local route = Plan(FM, { Sure("A", 200, 10), Sure("B", 300, 20) }, 140, 165, { cuts = { [150] = true } })
    H.same({ Shape(route), route.total.short }, { "140-150 A, 150-165 A", 0 }, "10 and 15 crafts: one run of 25")
    route = Plan(FM, { Sure("A", 300, 10) }, 100, 200)
    H.eq(Shape(route), "100-130 A, 130-160 A, 160-200 A", "30 each, the last 10 stay with it")
    route = Plan(FM, { Sure("A", 300, 10) }, 1, 120)
    H.eq(Shape(route), "1-51 A, 51-81 A, 81-120 A", "50 under 75, past it 30")
    -- the AH share counts once over all of its spans
    route = Plan(FM, { Sure("A", 300, 10, { ahNet = 100, cap = 20 }) }, 100, 160)
    H.same({ route.stretches[1].sold, route.stretches[2].sold, route.total.back }, { 20, 0, 2000 }, "20 units on the AH")
end)

H.test("level up lengths: a recipe to learn is a trip, and the route with fewer wins a near tie (FRV-1338)", function()
    local FM = Load()
    local function New(key, gray, cost, kind, learnAt)
        local c = Sure(key, gray, cost, { learnAt = learnAt })
        c.learn, c.trip, c.way = true, kind ~= "ah" and FM.LEVEL_TRIP or nil, {} -- (as FM.LevelCandidate sets them)
        return c
    end
    local trainer = Plan(FM, { New("T", 200, 10, "trainer") }, 100, 120)
    local pattern = Plan(FM, { New("P", 200, 10, "ah") }, 100, 120)
    H.same({ trainer.stretches[1].trip, pattern.stretches[1].trip, trainer.total.learn, pattern.total.learn },
        { FM.LEVEL_TRIP, nil, 1, 1 }, "3 minutes to the trainer, none for a pattern")
    H.eq(Near(trainer.total.seconds - pattern.total.seconds, FM.LEVEL_TRIP), true, "in the time")
    -- N saves 20 x 0.1 of 30 x 100: within the share; 20 x 20: far more than it
    for _, mode in ipairs({ "cheapest", "profitable" }) do
        local function Cands(cost)
            local a, n = Sure("A", 200, 100, { vendor = 200 }), New("N", 200, cost, "trainer", 110)
            n.vendor = 200
            return { a, n }
        end
        H.eq(Plan(FM, Cands(99.9), 90, 130, { mode = mode }).total.learn, 0, mode .. ": not learned for next to nothing")
        H.eq(Plan(FM, Cands(80), 90, 130, { mode = mode }).total.learn, 1, mode .. ": learned for a fifth of the materials")
    end
end)

---------------------------------------------------------------- the spans' options and your choices (FRV-1339)

H.test("level up options: the route's recipe first, then the next best, and only those that fit the whole span", function()
    local FM = Load()
    local cands = { Sure("C", 200, 30), Sure("A", 200, 1), Sure("B", 200, 20), Sure("D", 200, 40), Sure("S", 110, 1),
        Sure("L", 200, 9, { learnAt = 105 }) }
    for i, c in ipairs(cands) do c.seconds = 10 - i end
    local route = Plan(FM, cands, 100, 120, { usual = 300 })
    local function Options(count, mode)
        FM.LevelOptions(route, count, mode)
        local parts = {}
        for i, o in ipairs(route.stretches[1].options) do parts[i] = o.st.key .. (o.ticked and "*" or "") end
        return table.concat(parts, " ")
    end
    H.eq(Shape(route), "100-120 A", "one span")
    H.same({ Options(3, "cheapest"), Options(1, "cheapest"), Options(5, "cheapest") }, { "A* B C", "A*", "A* B C D" },
        "S ends and L starts within it: never")
    H.eq(Options(3, "fastest"), "A* D B", "Fastest: the quickest ones after it")
    H.same({ route.stretches[1].options[2].st.crafts, route.stretches[1].options[2].st.materials }, { 20, 800 }, "its own numbers alone")
end)

H.test("level up options: several ticked share the crafts, and the sums follow", function()
    local FM = Load()
    local a, b, c = Sure("A", 200, 10, { ahNet = 30, cap = 5, vendor = 2 }), Sure("B", 200, 20, { learnCost = 500 }), Sure("C", 200, 30)
    for i, one in ipairs({ a, b, c }) do one.craft.spell = i end
    local r = {}
    FM.R = function() return r end
    local p = { char = "Smith", name = "Blacksmithing", skill = 100 }
    local route = Plan(FM, { a, b, c }, 100, 125)
    local span = route.stretches[1]
    H.same({ Shape(route), span.crafts, span.back }, { "100-125 A", 25, 5 * 30 + 20 * 2 }, "A alone")
    H.eq(FM.LevelTick(p, route, span, b), true, "B as well")
    H.same({ span.shares[1].crafts, span.shares[2].crafts, span.crafts }, { 13, 12, 25 }, "13 and 12")
    H.same({ span.materials, span.recipe, span.back, route.total.recipes }, { 13 * 10 + 12 * 20, 500, 5 * 30 + 8 * 2, 500 }, "priced for the smaller amounts")
    FM.LevelTick(p, route, span, c)
    H.same({ span.shares[1].crafts, span.shares[2].crafts, span.shares[3].crafts }, { 9, 8, 8 }, "a third each")
    -- two crafts left for three: the third is not paid for
    local list = { Sure("A", 200, 10), Sure("C", 200, 30), Sure("B", 200, 20, { learnCost = 500, trip = 180 }) }
    local few = Plan(FM, list, 100, 102, { pins = { { from = 100, to = 102, list = list } } })
    local last = few.stretches[1].shares[3]
    H.same({ last.key, last.crafts, last.recipe, last.seconds, few.total.recipes }, { "B", 0, 0, 0, 0 }, "no craft, no recipe to buy")
    list = { Sure("A", 200, 10), Sure("C", 200, 30), Sure("B", 200, 9, { learnCost = 500 }) }
    few = Plan(FM, list, 100, 130, { pins = { { from = 100, to = 102, list = list } } })
    H.same({ Shape({ stretches = { few.stretches[2] } }), few.total.recipes }, { "102-130 A", 0 }, "and not free for the search after it")
    FM.LevelTick(p, route, span, c, true)
    H.same({ span.key, span.crafts, span.shares == nil, route.total.materials }, { "C", 25, true, 750 }, "C alone")
    H.eq(FM.LevelTick(p, route, span, c), false, "the last one stays")
    H.eq(r.levelPicks.Smith.Blacksmithing[1].s[1], 3, "saved")
    FM.LevelTick(p, route, span, a, true)
    H.eq(r.levelPicks, nil, "the route's own recipe alone again: nothing chosen")
end)

H.test("level up options: a recipe chosen for one span is paid there and free in the later ones", function()
    local FM = Load()
    local a, b = Sure("A", 300, 10), Sure("B", 300, 20, { learnCost = 500 })
    a.craft.spell, b.craft.spell = 1, 2
    local r = {}
    FM.R = function() return r end
    local p = { char = "Smith", name = "Blacksmithing", skill = 100 }
    local route = Plan(FM, { a, b }, 100, 160)
    H.eq(Shape(route), "100-130 A, 130-160 A", "two spans")
    FM.LevelOptions(route, 3, "cheapest")
    H.eq(route.stretches[2].options[2].st.recipe, 500, "B in the second span: its price")
    FM.LevelTick(p, route, route.stretches[1], b, true)
    FM.LevelOptions(route, 3, "cheapest")
    H.same({ route.stretches[1].recipe, route.stretches[2].options[2].st.recipe, route.total.recipes }, { 500, 0, 500 }, "bought in the first")
end)

H.test("level up choices: the next route keeps a chosen span and its end, also from a skill within it", function()
    local FM = Load()
    local r = {}
    FM.R = function() return r end
    local function Cands()
        local list = { Sure("A", 300, 10), Sure("B", 300, 20), Sure("C", 300, 30) }
        for i, c in ipairs(list) do c.craft.spell = i end
        return list
    end
    local function Route(skill, mode, cands)
        cands = cands or Cands()
        local p = { char = "Smith", name = "Blacksmithing", skill = skill }
        local pins, lost = FM.LevelPins(p, cands, skill, 190, mode)
        return Plan(FM, cands, skill, 190, { pins = pins, mode = mode }), p, lost, cands
    end
    local route, p, _, cands = Route(100)
    H.eq(Shape(route), "100-130 A, 130-160 A, 160-190 A", "no choice")
    FM.LevelTick(p, route, route.stretches[2], cands[2], true)
    FM.LevelTick(p, route, route.stretches[2], cands[3])
    for _, mode in ipairs({ "cheapest", "profitable", "balanced", "fastest" }) do
        route = Route(100, mode)
        local span
        for _, s in ipairs(route.stretches) do if s.from == 130 then span = s end end
        H.same({ span and span.to, span and #span.ticks, span and span.shares and span.shares[1].crafts }, { 160, 2, 15 }, mode .. ": 130 to 160, B and C")
    end
    route = Route(140)
    H.same({ route.stretches[1].to, route.stretches[1].shares[1].crafts, route.stretches[1].shares[2].crafts }, { 160, 10, 10 }, "20 left: 10 each")
    -- a recipe that is none any more: the other one stays, then the best, and the choice counts again once it is back
    local few = Cands()
    table.remove(few, 3)
    local _, lost
    route, _, lost = Route(100, nil, few)
    H.same({ #lost, lost[1].key, route.stretches[2].key }, { 1, "C", "B" }, "B alone")
    table.remove(few, 2)
    route, _, lost = Route(100, nil, few)
    H.same({ #lost, Shape(route) }, { 2, "100-130 A, 130-160 A, 160-190 A" }, "the best one")
    H.eq(#Route(100).stretches[2].ticks, 2, "back again")
    Route(160)
    H.eq(r.levelPicks, nil, "over at its end")
end)

H.test("level up choices: the span you are in keeps its recipe and its end while you craft through it", function()
    local FM = Load()
    local r = {}
    FM.R = function() return r end
    local function Route(skill, mode, costA)
        local cands = { Sure("A", 300, costA or 10), Sure("B", 300, 20) }
        for i, c in ipairs(cands) do c.craft.spell = i end
        local p = { char = "Smith", name = "Blacksmithing", skill = skill }
        local route = Plan(FM, cands, skill, 190, { pins = (FM.LevelPins(p, cands, skill, 190, mode)), mode = mode })
        FM.LevelKeepFirst(p, route, mode)
        return route, p
    end
    local route, p = Route(100, "cheapest")
    H.same({ route.stretches[1].key, route.stretches[1].to, FM.LevelPicked(p) }, { "A", 130, false }, "A to 130, no choice of yours")
    H.eq(Route(100, "cheapest", 50).stretches[1].key, "B", "not started yet: the best one now")
    Route(100, "cheapest")
    route = Route(122, "cheapest", 50)
    H.same({ route.stretches[1].key, route.stretches[1].to, route.stretches[1].crafts, route.stretches[2].key }, { "A", 130, 8, "B" },
        "8 crafts of A left, then the new best")
    H.eq(Route(122, "fastest", 50).stretches[1].to ~= 130, true, "another mode has its own")
    -- your own choice there goes first, and Reset choices leaves the span you are in
    route, p = Route(122, "cheapest", 50)
    FM.LevelTick(p, route, route.stretches[1], route.cands[2], true)
    H.same({ FM.LevelPicked(p), Route(124, "cheapest", 50).stretches[1].key }, { true, "B" }, "your choice")
    route, p = Route(124, "cheapest", 50)
    FM.LevelResetPicks(p, route)
    H.same({ FM.LevelPicked(p), Route(125, "cheapest", 50).stretches[1].key }, { false, "A" }, "A again, to its end")
end)

---------------------------------------------------------------- Learn's Level up list (ui/LevelUp.lua)

local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/SkillUpData.lua",
    "trade/SkillUp.lua", "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
    "trade/AddPick.lua", "trade/Ranks.lua", "trade/Leveling.lua", "trade/LevelSpans.lua", "ui/LevelUp.lua", "ui/LevelTicks.lua", H.MARKET_TABLE }

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- A blacksmith at skill 1: Stone known (to 40, sells on the AH), Mace from a trainer at 30 (1s, to 70), Boots from a
-- trainer not opened yet at 60 (to 90). The marketplace's pass priced their materials; Target skill 80
local function Table(o)
    o = o or {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", TABLE_FILES)
    FM.InitializeSavedData()
    FM.PlayerName = function() return "Smith" end
    FM.SKILL_UP_BANDS[990001] = 20040
    FM.SKILL_UP_BANDS[990002] = 50070
    FM.SKILL_UP_BANDS[990003] = 80090
    local stone = { key = "901", spell = 990001, profName = "Blacksmithing", prof = "BS", learned = true, makes = 1 }
    local mace = { key = "902", spell = 990002, profName = "Blacksmithing", prof = "BS", learned = false, makes = 1,
        learnAll = { { kind = "trainer", price = 100, req = 30, where = "Trainer Bob, Elwynn Forest (41.2, 65.8)" } } }
    local boots = { key = "903", spell = 990003, profName = "Blacksmithing", prof = "BS", learned = false, makes = 1,
        learnAll = { { kind = "trainer", unvisited = true, est = true, req = 60, where = "a Blacksmithing trainer" } } }
    FM.sources = { profs = { { name = "Blacksmithing", short = "BS", skill = o.skill or 1, max = 300, char = "Smith",
        current = true, value = "BS" } }, byChar = { Smith = { ["901"] = stone, ["902"] = mace } },
        laterByChar = { Smith = { boots } }, crafts = {}, byKey = {}, built = 1 }
    FM.trade = { t = 5, nowMinutes = 100,
        crafts = { { key = "901", cost = 10, sell = 100, buyersDay = 40, craft = stone, learned = true,
            parts = { { key = "2840", n = 2, unit = 5, src = "ah" } } } },
        learn = { { key = "902", cost = 30, craft = mace, learned = false, parts = { { key = "2840", n = 6, unit = 5, src = "ah" } } },
            { key = "903", cost = 20, craft = boots, learned = false, parts = { { key = "2840", n = 4, unit = 5, src = "ah" } } } } }
    FM.ItemStacks = function(key) return key == "901" end
    FM.VendorPays = function(key) return ({ ["901"] = 2, ["902"] = 12, ["903"] = 8 })[key] end
    FM.CraftStations = function() return {} end
    local s = FM.GetSettings()
    s.tableProf = o.prof == nil and "BS" or (o.prof or nil)
    s.tableLearnList = "levelup"
    s.levelUpTarget = o.target or 80
    FM.TableSelectTab("learn")
    return FM, env
end

H.test("level up list: Learn's dropdown shows the route of the profession chosen, one row per stretch", function()
    local FM = Table()
    H.eq(FM.TableUI.CurrentTab().id, "levelup", "Learn with Level up chosen")
    local rows = FM.TableTabRows("levelup")
    local shape = {}
    for i, row in ipairs(rows) do shape[i] = row.stretch.from .. "-" .. row.stretch.to .. " " .. (row.key or "gap") end
    -- the Stone two points past the Mace's 30: two crafts of it at 50% (16c after the vendor) and 2.2 at 45% (17.8c) beat
    -- one Mace each (18c)
    H.eq(table.concat(shape, ", "), "1-32 901, 32-60 902, 60-80 903", "Stone, Mace, Boots")
    H.eq(rows[1].stretch.recipe, 0, "a known recipe costs nothing")
    H.eq(rows[2].stretch.recipe, 100, "the Mace's trainer once")
    H.eq(rows[3].stretch.learnUnknown, true, "the Boots' trainer not opened yet: no price")
    -- the cells
    local cols = FM.LEVEL_COLUMNS
    H.eq(Plain(cols[1].text(rows[2])), "32 - 60", "Skill")
    H.eq(Plain(cols[2].text(rows[2])):find("Trainer Bob", 1, true) ~= nil, true, "Recipe: where, without coordinates")
    H.eq(Plain(cols[2].text(rows[2])):find("65.8", 1, true), nil, "no coordinates")
    H.eq(Plain(cols[2].text(rows[3])):find("a Blacksmithing trainer, not opened yet", 1, true) ~= nil, true, "not opened yet")
    H.eq(Plain(cols[2].text(rows[1])):find("known", 1, true) ~= nil, true, "known")
    H.eq(Plain(cols[5].text(rows[1])):find("AH", 1, true) ~= nil, true, "the Stone comes back on the AH")
    H.eq(Plain(cols[5].text(rows[2])):find("vendor", 1, true) ~= nil, true, "the Mace at the vendor")
    -- the summary line and the footer
    local summary = Plain(FM.LevelUpSummary())
    H.eq(summary:find("Blacksmithing 1 - 80 (Cheapest):", 1, true) ~= nil, true, "the summary: " .. summary)
    H.eq(summary:find("recipes 1s 00c", 1, true) ~= nil, true, "the recipes once")
    H.eq(summary:find("time ~", 1, true) ~= nil, true, "no cast time known: an estimate: " .. summary)
    H.eq(Plain(cols[7].text(rows[1])):sub(1, 1), "~", "so is the stretch's")
    local short = Plain(FM.LevelUpSummary(true))
    H.same({ short:find("materials", 1, true), short:find("result", 1, true) ~= nil }, { nil, true }, "the short line: " .. short)
    local footer = Plain(FM.TableFooterText(#rows, "levelup"))
    H.eq(footer:find("1-3 of 3 rows  ·  3 spans, 3 options", 1, true) ~= nil, true, "the footer: " .. footer)
    H.eq(footer:find("1 recipe from trainers not opened yet, not priced", 1, true) ~= nil, true, "the price not known: " .. footer)
    H.eq(FM.TableEmptyText("levelup", #rows), nil, "rows: no empty text")
end)

-- The marketplace's next pass, with the same numbers (new data or Refresh: only then a changed choice counts, FRV-673)
local function NextPass(FM) FM.trade = setmetatable({}, { __index = FM.trade }) end

-- FRV-765: Level up's choices go through "Filters changed", the trigger of what you set on every tab
H.test("level up list: with Filters changed ticked a choice makes the route again without a pass (FRV-765)", function()
    for _, on in ipairs({ true, false }) do
        local FM, env = Table()
        local tab, s = FM.TableUI.TAB_BY_ID.levelup, FM.GetSettings()
        s.tablePicksLock, s.tableAutoInputs = false, on
        local shown, passes = true, 0
        FM.TableShown = function() return shown end
        FM.TableShows = FM.TableShown
        FM.RequestPass = function() passes = passes + 1 end
        local what = on and "ticked: " or "not ticked: "
        local function Draw()
            FM.FollowTabInputs(tab)
            return FM.TableTabRows("levelup")
        end
        local before = Draw()[1].stretch
        s.levelUpVendorOnly = true
        H.same({ Draw()[1].stretch == before, FM.LevelWaits() }, { true, true }, what .. "Vendor only checked: not yet")
        env.FlushTimers()
        H.same({ Draw()[1].stretch == before, FM.LevelWaits(), passes }, { not on, not on, 0 }, what .. "once it settled")
    end
end)

H.test("level up list: Vendor only, Target skill, no profession, and the route at your skill", function()
    local FM = Table()
    local before = FM.TableTabRows("levelup")[1].stretch
    H.eq(FM.LevelWaits(), false, "nothing waits")
    FM.GetSettings().levelUpVendorOnly = true
    H.same({ FM.TableTabRows("levelup")[1].stretch == before, FM.LevelWaits(), FM.LevelBusy() }, { true, true, false },
        "Vendor only checked: the route stays, Refresh glows, nothing is computed")
    NextPass(FM)
    local after = FM.TableTabRows("levelup")[1].stretch
    H.eq(FM.LevelWaits(), false, "the next pass has it")
    H.same({ before.sold > 0, after.sold }, { true, 0 }, "Vendor only: nothing on the AH")
    H.eq(Plain(FM.LevelUpSummary()):find("vendor only", 1, true) ~= nil, true, "the summary says so")
    -- a route that ends at the target; already there: no rows, and why
    FM = Table({ skill = 80 })
    H.eq(#FM.TableTabRows("levelup"), 0, "at Target skill")
    H.eq(FM.TableEmptyText("levelup", 0), "Your Blacksmithing is 80, at Target skill 80 already: raise Target skill.", "why")
    -- from 40: the route starts there
    FM = Table({ skill = 40 })
    H.eq(FM.TableTabRows("levelup")[1].stretch.from, 40, "from your skill")
    -- any profession on the other tabs: the one this character has (FRV-1260)
    FM = Table({ prof = false })
    H.eq(#FM.TableTabRows("levelup"), 3, "a route at once")
    H.eq(FM.GetSettings().tableProf, nil, "the other tabs stay on any profession")
    -- the default target is the profession's cap
    FM.GetSettings().levelUpTarget = nil
    H.eq(FM.LevelUpTarget(), 300, "300")
end)

-- FRV-622: the profession is the one of the character chosen; with All characters the logged-in one's, then the higher
-- skill
H.test("level up list: the character chosen decides whose profession it is", function()
    local FM = Table()
    local profs = FM.sources.profs
    profs[2] = { name = "Blacksmithing", short = "BS", skill = 200, max = 300, char = "Alt", value = "BS" }
    profs[3] = { name = "Tailoring", short = "Tail", skill = 90, max = 300, char = "Alt", value = "Tail" }
    profs[4] = { name = "Tailoring", short = "Tail", skill = 120, max = 300, char = "Other", value = "Tail" }
    FM.CraftCharacters = function() return { { key = "Smith", current = true }, { key = "Alt" }, { key = "Other" } } end
    H.eq(FM.LevelUpProf(), profs[1], "the logged-in one by default")
    local s = FM.GetSettings()
    s.tableChar = "Alt"
    H.eq(FM.LevelUpProf(), profs[2], "Alt chosen: Alt's")
    s.tableChar = "all"
    H.eq(FM.LevelUpProf(), profs[1], "All characters: yours first")
    s.tableProf = "Tail"
    H.eq(FM.LevelUpProf(), profs[4], "one you do not have: the higher skill")
    s.tableChar = nil
    H.eq(FM.LevelUpProf(), profs[1], "you chosen: you have no Tailoring, so your Blacksmithing (FRV-1260)")
    H.eq(s.tableProf, "Tail", "the other tabs keep it")
end)

---------------------------------------------------------------- Level up's own profession (FRV-1260)

-- Professions of three characters: Smith (logged in) Blacksmithing 1, Cooking 300 and Tailoring 50, Alt Tailoring 90,
-- Bare none
local function Professions(o)
    local FM, env = Table(o)
    FM.CraftCharacters = function() return { { key = "Smith", current = true, name = "Smith" }, { key = "Alt", name = "Alt" },
        { key = "Bare", name = "Bare" } } end
    FM.CharacterLabel = function(c) return c.name end -- (scan/Characters.lua)
    local profs = FM.sources.profs
    profs[2] = { name = "Tailoring", short = "Tail", skill = 50, max = 300, char = "Smith", current = true, value = "Tail" }
    profs[3] = { name = "Cooking", short = "Cook", skill = 300, max = 300, char = "Smith", current = true, value = "Cook" }
    profs[4] = { name = "Tailoring", short = "Tail", skill = 90, max = 300, char = "Alt", value = "Tail" }
    return FM, env
end

H.test("level up's profession: its own choice, then the other tabs' one, then the first under Target skill, then the first", function()
    local FM = Professions({ prof = false })
    local s, profs = FM.GetSettings(), FM.sources.profs
    H.eq(FM.LevelUpProf(), profs[1], "nothing chosen: Blacksmithing, the first by name")
    profs[1].skill = 80
    H.eq(FM.LevelUpProf(), profs[2], "Blacksmithing and Cooking at Target skill (80): Tailoring")
    profs[2].skill = 80
    H.eq(FM.LevelUpProf(), profs[1], "all at Target skill: the first")
    s.tableProf = "Cook"
    H.eq(FM.LevelUpProf(), profs[3], "the other tabs on Cooking: Cooking, also at Target skill")
    s.levelUpProf = "Tail"
    H.eq(FM.LevelUpProf(), profs[2], "Tailoring chosen here")
    s.levelUpProf = "Gone"
    H.eq(FM.LevelUpProf(), profs[3], "one nobody has: the next rule")
    H.same({ s.tableProf, s.levelUpProf }, { "Cook", "Gone" }, "reading it saves nothing")
end)

H.test("level up's profession: a choice is Level up's alone and survives /reload; another character has its own", function()
    local FM = Professions()
    local s, profs, drawn = FM.GetSettings(), FM.sources.profs, 0
    FM.RefreshTable = function() drawn = drawn + 1 end
    H.eq(FM.SetLevelUpProf("BS"), false, "the one shown: nothing to draw")
    H.same({ s.levelUpProf, drawn }, { "BS", 0 }, "but chosen from now on")
    H.eq(FM.SetLevelUpProf("Tail"), true, "Tailoring chosen")
    H.same({ FM.LevelUpProf() == profs[2], s.levelUpProf, s.tableProf, drawn }, { true, "Tail", "BS", 1 }, "Picks, Craft and Recipes keep theirs")
    s.tableProf = "Cook"
    H.eq(FM.LevelUpProf(), profs[2], "nor does theirs change Level up")
    -- the character dropdown: a profession that character has
    FM.SetTableChar("Alt")
    H.eq(FM.LevelUpProf(), profs[4], "Alt's Tailoring")
    s.levelUpProf = "BS"
    H.eq(FM.LevelUpProf(), profs[4], "Alt has no Blacksmithing: what it has")
    FM.SetTableChar("Smith")
    H.eq(FM.LevelUpProf(), profs[1], "back on Smith: Smith's choice")
    FM.SetTableChar("all")
    s.levelUpProf = "Tail"
    H.eq(FM.LevelUpProf(), profs[2], "All characters: yours before Alt's higher one")
end)

H.test("level up's profession: a character without one, or whose recipes were never read, says so", function()
    local FM = Professions()
    FM.SetTableChar("Bare")
    H.eq(FM.LevelUpProf(), nil, "none")
    H.same({ #FM.TableTabRows("levelup"), Plain(FM.TableEmptyText("levelup", 0)), FM.LevelUpSummary() },
        { 0, "Bare has no crafting profession yet.", "" }, "said once")
    FM.sources.unread = { { char = "Bare", prof = "Alchemy" }, { char = "Alt", prof = "Mining" } }
    H.eq(Plain(FM.TableEmptyText("levelup", 0)),
        "Recipes of Bare not read yet: open the profession's window once on that character (Alchemy).", "not read")
    FM.sources.profs = {}
    FM.SetTableChar("all")
    H.eq(Plain(FM.TableEmptyText("levelup", 0)),
        "Recipes not read yet: open each profession's window once, Alchemy on Bare, Mining on Alt.", "of all characters")
    FM.sources.unread = {}
    FM.RecipesMissing = function() return "none" end
    H.eq(Plain(FM.TableEmptyText("levelup", 0)), "None of your characters has a crafting profession yet.", "nobody has one")
    FM.SetTableChar("Smith")
    H.eq(Plain(FM.TableEmptyText("levelup", 0)), "Smith has no crafting profession yet.", "you")
    FM.RecipesMissing = function() return "artisan" end
    H.eq(FM.TableEmptyText("levelup", 0), FM.RECIPES_MISSING_TEXT.artisan, "ForeverArtisan's modules are missing")
end)

H.test("level up's profession: the dropdown lists the character's professions there, the 'any' entries elsewhere", function()
    local FM, env = Professions({ prof = false })
    FM.sources.unread = { { char = "Bare", prof = "Alchemy" } }
    require("ui_stubs").Install(env)
    local make, text = env.CreateFrame, nil
    env.CreateFrame = function(...)
        local f = make(...)
        function f:SetSelectionText(fn) text = fn end
        return f
    end
    FM.TableTipHook = function() end
    local dd = FM.TableUI.ProfDropdown(env.CreateFrame("Frame"))
    local function Entries()
        local out, pick = {}, {}
        dd.fillMenu(dd, {
            CreateRadio = function(_, name, isSelected, choose, value)
                out[#out + 1] = name .. (isSelected(value) and "*" or "")
                pick[name] = function() choose(value) end
            end,
            CreateTitle = function(_, title) out[#out + 1] = "[" .. Plain(title) .. "]" end })
        return out, pick
    end
    H.same((Entries()), { "Blacksmithing*", "Cooking", "Tailoring" }, "Smith's, by name, none of them 'any'")
    H.same({ dd:IsEnabled(), text() }, { true, nil }, "enabled, its text the entry selected")
    select(2, Entries())["Tailoring"]()
    H.same((Entries()), { "Blacksmithing", "Cooking", "Tailoring*" }, "Tailoring picked")
    H.eq(FM.GetSettings().tableProf, nil, "Picks stays on any profession")
    FM.SetTableChar("Alt")
    H.same((Entries()), { "Tailoring*" }, "Alt's")
    FM.SetTableChar("Bare")
    H.same((Entries()), { "[Recipes not read yet: open the window once on]", "[Alchemy: Bare]" }, "none, and why")
    H.same({ dd:IsEnabled(), text() }, { false, "No profession" }, "greyed, and what it says")
    -- Learn's recipes: the other tabs' entries
    FM.SetTableLearnList("learn")
    H.same((Entries()), { "Any profession (this character)*", "Any profession (all characters)", "Blacksmithing", "Cooking",
        "Tailoring", "[Recipes not read yet: open the window once on]", "[Alchemy: Bare]" }, "everyone's")
    H.same({ dd:IsEnabled(), text() }, { true, nil }, "enabled again")
end)

H.test("level up list: the mode picks the route, is saved, and a mode looked at before shows at once", function()
    local FM, env = Table()
    local s = FM.GetSettings()
    H.eq(FM.LevelUpMode(), "cheapest", "Cheapest by default")
    local cheapest = FM.TableTabRows("levelup")[1].stretch
    H.eq(FM.SetLevelUpMode("profitable"), true, "Profitable chosen")
    H.same({ FM.TableTabRows("levelup")[1].stretch == cheapest, FM.LevelWaits() }, { true, true }, "its route is not there: it waits (FRV-673)")
    H.eq(Plain(FM.LevelUpSummary()):find("(Cheapest):", 1, true) ~= nil, true, "the summary names the route shown")
    NextPass(FM)
    H.eq(s.levelUpMode, "profitable", "saved")
    H.eq(FM.SetLevelUpMode("profitable"), false, "again: nothing changes")
    H.eq(FM.SetLevelUpMode("dearest"), false, "no such mode")
    local rows = FM.TableTabRows("levelup")
    H.eq(rows[#rows].key, nil, "the Mace and the Boots lose gold: a gap")
    H.eq(Plain(FM.LEVEL_COLUMNS[2].text(rows[#rows])),
        string.format("No profitable run from %d to 80", rows[#rows].stretch.from), "and the row says so")
    local summary = Plain(FM.LevelUpSummary())
    H.eq(summary:find("Blacksmithing 1 - 80 (Profitable):", 1, true), 1, "the summary: " .. summary)
    H.eq(summary:find(string.format("%d points without a profitable recipe", 80 - rows[#rows].stretch.from), 1, true) ~= nil,
        true, "with the points it leaves: " .. summary)
    for _, mode in ipairs({ "fastest", "cheapest", "balanced" }) do
        FM.SetLevelUpMode(mode)
        NextPass(FM)
        H.eq(#FM.TableTabRows("levelup") > 0, true, mode .. " has a route")
        H.eq(FM.LevelWaits(), false, mode .. ": nothing waits")
    end
    -- Balanced starts from Cheapest and Fastest: both are there since the pass, with no search, at once
    FM.LevelSearch = nil
    FM.SetLevelUpMode("cheapest")
    cheapest = FM.TableTabRows("levelup")[1].stretch
    H.same({ FM.LevelWaits(), Plain(FM.LevelUpSummary()):find("(Cheapest):", 1, true) ~= nil }, { false, true }, "Cheapest at once")
    FM.SetLevelUpMode("fastest")
    H.same({ FM.LevelWaits(), Plain(FM.LevelUpSummary()):find("(Fastest):", 1, true) ~= nil }, { false, true }, "Fastest at once")
    FM.SetLevelUpMode("cheapest")
    H.eq(FM.TableTabRows("levelup")[1].stretch == cheapest, true, "the very same route")
    -- an unknown saved value reads as Cheapest
    s.levelUpMode = "dearest"
    H.eq(FM.LevelUpMode(), "cheapest", "an unknown value")
    -- every mode has its name and its line
    for _, mode in ipairs(FM.LEVEL_MODES) do
        H.same({ type(FM.LEVEL_MODES_UI.name[mode]), type(FM.LEVEL_MODES_UI.line[mode]), FM.SETTING_CHOICES.levelUpMode[mode] },
            { "string", "string", true }, mode)
    end
    H.eq(table.concat(FM.LEVEL_MODES, " "), "profitable cheapest balanced fastest", "in this order")
end)

H.test("level up list: another mode with a new pass while a route is worked out takes over", function()
    local FM, env = Table()
    FM.LEVEL_BUDGET = 10
    FM.trade = setmetatable({}, { __index = FM.trade }) -- a new pass
    FM.RefreshTable = function() end
    FM.GetSettings().levelUpMode = "balanced"
    H.eq(#FM.TableTabRows("levelup"), 0, "Balanced is worked out")
    FM.GetSettings().levelUpMode = "fastest"
    NextPass(FM)
    H.eq(#FM.TableTabRows("levelup"), 0, "then Fastest")
    env.FlushTimers()
    H.eq(#FM.TableTabRows("levelup") > 0, true, "Fastest is there")
    H.eq(FM.LevelBusy(), false, "nothing runs on")
    FM.GetSettings().levelUpMode = "balanced"
    FM.TableTabRows("levelup")
    H.eq(FM.LevelBusy(), false, "Balanced waits")
    NextPass(FM)
    FM.TableTabRows("levelup")
    H.eq(FM.LevelBusy(), true, "and starts with the next pass")
    env.FlushTimers()
    H.eq(#FM.TableTabRows("levelup") > 0, true, "and is there")
    FM.LevelRoute(FM.sources.profs[1], 80, false, "profitable")
    H.same({ FM.LevelBusy() and true, (select(4, FM.LevelBusy())) }, { true, "inputs" }, "another mode on the same numbers: a choice of yours (FRV-950)")
end)

-- FRV-630: Cheapest and Fastest are kept while Balanced, which starts from them, is still worked out
H.test("level up list: every mode's route has Working Overtime's rank, also one taken while Balanced is worked out", function()
    local FM, env = Table()
    FM.LegacyRankNow = function(key) return key == "workingOvertime" and 3 or 0 end
    FM.LEVEL_BUDGET = 1
    FM.trade = setmetatable({}, { __index = FM.trade }) -- a new pass
    FM.RefreshTable = function() end
    local timers = {}
    env.C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
    local p = FM.sources.profs[1]
    H.eq(FM.LevelRoute(p, 80, false, "balanced"), nil, "Balanced is worked out")
    while #timers > 0 and not (FM.LevelRouteKept("cheapest") and FM.LevelRouteKept("fastest")) do table.remove(timers, 1)() end
    H.same({ FM.LevelRouteKept("cheapest"), FM.LevelRouteKept("fastest"), FM.LevelRouteKept("balanced") }, { true, true, false },
        "its two ends are there, Balanced is not")
    for _, mode in ipairs({ "cheapest", "fastest" }) do
        H.eq((FM.LevelRoute(p, 80, false, mode) or {}).rank, 3, mode .. ": 3/5 for the footer")
    end
    FM.LevelRoute(p, 80, false, "balanced")
    while #timers > 0 do table.remove(timers, 1)() end
    H.eq((FM.LevelRoute(p, 80, false, "balanced") or {}).rank, 3, "Balanced once it is ready")
end)

H.test("level up list: a mode whose route Balanced worked out keeps its own span you are in (FRV-1339)", function()
    local FM = Table()
    local p = FM.sources.profs[1]
    local function Own(mode)
        for _, e in ipairs(((FM.R().levelPicks or {}).Smith or {}).Blacksmithing or {}) do if e.m == mode then return e end end
    end
    local function At(skill)
        p.skill = skill
        FM.trade = setmetatable({}, { __index = FM.trade })
    end
    At(1)
    FM.LevelRoute(p, 80, false, "balanced")
    H.same({ FM.LevelRouteKept("cheapest"), Own("balanced") ~= nil, Own("cheapest") }, { true, true, nil }, "Balanced: only its own span is kept")
    FM.LevelRoute(p, 80, false, "cheapest")
    local first = Own("cheapest")
    H.same({ first and first.f, first and first.t }, { 1, FM.LevelRoute(p, 80, false, "cheapest").stretches[1].to }, "looked at: Cheapest's too")
    -- one route best at both: Balanced shows Cheapest's own, and each mode keeps the span, in either order
    for _, order in ipairs({ { "balanced", "cheapest" }, { "cheapest", "balanced" } }) do
        FM.R().levelPicks = nil
        At(1)
        local a, b = FM.LevelRoute(p, 30, false, order[1]), FM.LevelRoute(p, 30, false, order[2])
        H.same({ a == b, Own("balanced") ~= nil, Own("cheapest") ~= nil }, { true, true, true }, order[1] .. " first")
    end
    -- within it, Balanced first: Cheapest still comes with the span it is in
    FM.R().levelPicks.Smith.Blacksmithing = { { f = 1, t = 17, s = { first.s[1] }, m = "cheapest" } }
    At(9)
    FM.LevelRoute(p, 80, false, "balanced")
    H.eq(FM.LevelRouteKept("cheapest"), false, "not the one Balanced worked out")
    local route = FM.LevelRoute(p, 80, false, "cheapest")
    H.same({ route.stretches[1].from, route.stretches[1].to, route.inside }, { 9, 17, true }, "its span, to its end")
end)

H.test("level up list: the route is worked out in slices and the table drawn again when it is ready", function()
    local FM, env = Table()
    H.eq(#FM.TableTabRows("levelup") > 0, true, "(looked at before)")
    FM.LEVEL_BUDGET = 10
    FM.TradeCause = function() return "scan" end
    FM.trade = setmetatable({}, { __index = FM.trade }) -- a new pass
    local drawn = 0
    FM.RefreshTable = function() drawn = drawn + 1 end
    H.eq(#FM.TableTabRows("levelup"), 0, "not ready yet")
    H.eq(FM.TableEmptyText("levelup", 0), "Working out the route...", "says so")
    H.eq(FM.LevelBusy(), true, "busy")
    -- the loader over the list says how far it is (ui/table/Busy.lua)
    local busy = FM.TableBusyOf("levelup")
    local share, text = busy.Progress()
    H.same({ type(busy.since), type(share), (text:find("Working out the route... ", 1, true)) }, { "number", "number", 1 },
        "the loader: " .. text)
    H.eq(busy.cause, "scan", "and what started it: the new pass's cause (FRV-950)")
    H.eq(FM.TableBusyOf("learn"), nil, "not over Learn's recipes")
    local profs = FM.sources.profs
    FM.sources.profs = {}
    H.eq(FM.TableBusyOf("levelup"), nil, "not over the line of a character without a profession")
    FM.sources.profs = profs
    env.FlushTimers()
    H.eq(FM.TableBusyOf("levelup"), nil, "gone with the route")
    H.eq(drawn, 1, "drawn again once")
    H.eq(#FM.TableTabRows("levelup"), 3, "the route")
end)

-- FRV-1208
H.test("level up list: Cancel stops the route's search, the one of before stays until Refresh or another choice", function()
    local FM, env = Table()
    local timers = {}
    local first = FM.TableTabRows("levelup")
    H.eq(#first, 3, "a route")
    H.eq(FM.CancelLevelRoute(), false, "nothing to stop")
    FM.LEVEL_BUDGET = 10
    FM.RefreshTable = function() end
    env.C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
    NextPass(FM)
    FM.TableTabRows("levelup")
    H.eq(FM.LevelBusy() and true or false, true, "worked out again")
    H.eq(FM.TableBusyOf("levelup").Cancel(), true, "stopped")
    for _ = 1, 3 do
        local rows = FM.TableTabRows("levelup")
        H.same({ #rows, rows[1].stretch == first[1].stretch, FM.LevelBusy() and true or false }, { 3, true, false }, "the route of before")
        while timers[1] do table.remove(timers, 1)() end
    end
    H.eq(FM.TabWaits(FM.TableUI.TAB_BY_ID.levelup) ~= nil, true, "Refresh glows")
    FM.LevelRelease() -- Refresh, or another choice
    FM.TableTabRows("levelup")
    H.eq(FM.LevelBusy() and true or false, true, "worked out again")
    while timers[1] do table.remove(timers, 1)() end
    H.same({ #FM.TableTabRows("levelup"), FM.LevelStopped() }, { 3, false }, "and there")
end)

H.test("level up list: a first route's search stopped says that it is not computed yet (FRV-1208)", function()
    local FM, env = Table()
    env.C_Timer.After = function() end
    FM.LEVEL_BUDGET = 10
    FM.RefreshTable = function() end
    FM.TableTabRows("levelup")
    H.eq(FM.CancelLevelRoute(), true, "stopped")
    H.eq(#FM.TableTabRows("levelup"), 0, "no route")
    H.eq(FM.TableEmptyText("levelup", 0), "Not computed yet: click Refresh.", "the one line")
    H.eq(Plain(FM.LevelUpSummary()):find("not computed yet", 1, true) ~= nil, true, "the summary: " .. Plain(FM.LevelUpSummary()))
end)

H.test("level up list: a row's menu adds the stretch's items to Picks, its clicks act on its recipe", function()
    local FM = Table()
    local rows = FM.TableTabRows("levelup")
    local T = FM.TableUI
    local tab, src = T.RowSource(rows[2])
    H.same({ tab.id, src.key }, { "learn", "902" }, "the Mace: its Learn row")
    H.eq(FM.AddPickFrom(tab, src), "learn", "added as a recipe to learn")
    tab = T.RowSource(rows[1])
    H.eq(FM.AddPickFrom(tab, rows[1].src), "craft", "the Stone: a craft")
    H.eq(FM.LevelUpAmount(rows[2]), math.ceil(rows[2].stretch.crafts - 1e-6), "the stretch's crafts")
    -- whose recipe goes to Picks and the sniper: the route's character's (FRV-1305), also one above its skill, from a
    -- trainer not opened yet, and also while another character, whose row the table shows, knows it
    H.same({ FM.LevelUpCrafter(rows[1]) }, { "Smith", "craft" }, "the Stone, known")
    H.same({ FM.LevelUpCrafter(rows[2]) }, { "Smith", "learn" }, "the Mace, at 30")
    local boots
    for _, row in ipairs(rows) do boots = row.key == "903" and row or boots end
    H.same({ FM.LevelUpCrafter(boots) }, { "Smith", "learn" }, "the Boots, at 60, their trainer not opened yet")
    boots.src = { key = "903", learned = true, craft = { key = "903", char = "Alt", learned = true } }
    H.same({ FM.LevelUpCrafter(boots) }, { "Smith", "learn" }, "Alt knows them: still Smith's")
    boots.stretch.craft = { key = "903", char = "Alt", learned = false }
    H.same({ FM.LevelUpCrafter(boots) }, { "Alt", "learn" }, "a route of Alt's")
    H.eq(FM.LevelUpCrafter({ key = "903" }), nil, "a stretch without a recipe")
    -- a sticky window per stretch
    H.eq(T.RowId(FM.TableUI.TAB_BY_ID.levelup, rows[2]), "levelup:902:32", "its id")
    -- the tooltip: the skill, the colors, the chance, one craft's materials, where the products go (FRV-1340)
    local lines
    local tip = { AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }
    local function Tip(row)
        lines = {}
        FM.LevelUpTooltipLines(tip, row)
        return table.concat(lines, "\n")
    end
    local function Has(t, want, what) H.eq(t:find(want, 1, true) ~= nil, true, what .. ": " .. t) end
    local text = Tip(rows[1])
    Has(text, "Chance:  100% at 1, 45% at 31", "the chance")
    Has(text, "\nKnown\n", "a known recipe")
    H.same({ text:find("Needs", 1, true), text:find("Learn:", 1, true) }, {}, "needs nothing, nothing to learn")
    rows[2].stretch.cand.craft.skillNow = 1
    local mace = Tip(rows[2])
    Has(mace, "Needs:  Blacksmithing 30   (you have 1)", "the skill it is learned at")
    Has(mace, "Colors:  orange 30", "its colors")
    Has(mace, "This stretch:  32 - 60, ", "its stretch")
    Has(mace, " crafts on average", "its crafts")
    Has(mace, "Learn:  ", "where to learn it")
    H.eq(Plain(FM.LEVEL_COLUMNS[2].text(rows[2])):find("  from 30  ", 1, true) ~= nil, true, "the row says from which skill")
    H.eq(Plain(FM.LEVEL_COLUMNS[2].text(rows[1])):find("  from ", 1, true), nil, "a known one does not")
    local way = rows[2].stretch.cand.way
    local route = way.route
    way.route = setmetatable({ est = true }, { __index = route })
    Has(Tip(rows[2]), "Blacksmithing 30*", "an estimated skill keeps its star")
    Has(Plain(FM.LEVEL_COLUMNS[2].text(rows[2])), "from 30*", "on the row too")
    way.route = route
    text = Tip(rows[1])
    H.eq(text:find("x 5c  AH", 1, true) ~= nil, true, "a material and its source")
    H.eq(text:find("AH:  20 at 95c after the cut", 1, true) ~= nil, true, "half a day's buyers on the AH")
end)

---------------------------------------------------------------- the ranks to train (FRV-1307)

-- "Journeyman@75 Expert@150!" per rank ahead (! = the route ends there), and the skill the route reaches
local function Ranks(FM, p, target, level, limit)
    local list, to = FM.ProfessionRanksAhead(p, target, level, limit)
    local out = {}
    for i, rank in ipairs(list) do out[i] = rank.name .. "@" .. rank.at .. (rank.stop and "!" or rank.low and "?" or "") end
    return table.concat(out, " "), to, list
end

H.test("ranks: those ahead up to the target, none already trained, none past it", function()
    local FM = Load()
    local function P(skill, max, name) return { name = name or "Alchemy", skill = skill, max = max, char = "Smith", current = true } end
    H.same({ (Ranks(FM, P(58, 75), 300)) }, { "Journeyman@75 Expert@150 Artisan@225" }, "58 of 75: all three")
    H.same({ (Ranks(FM, P(140, 225), 300)) }, { "Artisan@225" }, "140 of 225: Expert is trained")
    H.same({ (Ranks(FM, P(150, 150), 300)) }, { "Expert@150 Artisan@225" }, "150 of 150")
    H.same({ (Ranks(FM, P(58, 75), 75)), (Ranks(FM, P(58, 75), 60)), (Ranks(FM, P(58, 75), 76)) }, { "", "", "Journeyman@75" },
        "Target at or under the cap: none")
    H.same({ (Ranks(FM, P(290, 300), 300)), (Ranks(FM, P(58), 300)) }, { "", "" }, "nothing left, and a cap not known")
    -- the level
    H.same({ Ranks(FM, P(130, 150), 300, 18) }, { "Expert@150? Artisan@225?", 300, select(3, Ranks(FM, P(130, 150), 300, 18)) }, "18: both too high")
    H.same({ select(2, Ranks(FM, P(130, 150), 300, 18, true)), (Ranks(FM, P(130, 150), 300, 18, true)) }, { 150, "Expert@150!" }, "limited: to 150")
    H.same({ select(2, Ranks(FM, P(130, 150), 300, 20, true)), (Ranks(FM, P(130, 150), 300, 20, true)) }, { 225, "Expert@150 Artisan@225!" }, "20: to 225")
    H.same({ select(2, Ranks(FM, P(130, 150), 300, 35, true)) }, { 300, select(3, Ranks(FM, P(130, 150), 300, 35, true)) }, "35: all the way")
    H.eq(select(2, Ranks(FM, P(130, 225), 200, 5, true)), 200, "a rank held already counts at any level")
    H.eq(select(2, Ranks(FM, P(130, 150), 300, nil, true)), 300, "a level not known limits nothing")
    H.eq(select(2, Ranks(FM, P(1, 75, "Mining"), 300, 1, true)), 300, "Mining's ranks ask for no level")
end)

H.test("ranks: what each asks for and costs; books and quests; a trainer you opened", function()
    local FM, env = Load()
    env.UnitFactionGroup = function() return "Alliance" end
    local function Of(name, max)
        return FM.ProfessionRanksAhead({ name = name, skill = 1, max = max or 75, char = "Smith", current = true }, 300)
    end
    local function Short(e) return { e.title, e.kind, e.skill, e.level or "-", e.cost or "-", e.place or "-" } end
    local r = Of("Tailoring")
    H.same(Short(r[1]), { "Journeyman Tailoring", "trainer", 50, 10, 500, "-" }, "Journeyman")
    H.same(Short(r[2]), { "Expert Tailoring", "trainer", 125, 20, 5000, "-" }, "Expert")
    H.same(Short(r[3]), { "Artisan Tailoring", "trainer", 200, 35, 50000, "-" }, "Artisan")
    H.same({ Of("Mining")[2].level or "-", Of("Cooking")[1].level or "-" }, { "-", "-" }, "no level")
    r = Of("Cooking")
    H.same(Short(r[2]), { "Expert Cooking", "book", 125, "-", 10000, "Shandrina, Mystral Lake, Ashenvale" }, "the book, its level not known")
    H.same(Short(r[3]), { "Artisan Cooking", "quest", 225, 35, "-", "Dirge Quikcleave, Gadgetzan, Tanaris" }, "the quest, no price")
    H.eq(Of("First Aid")[2].book, "Expert First Aid - Under Wraps", "First Aid's book")
    env.UnitFactionGroup = function() return nil end
    H.eq(Of("First Aid")[3].place, nil, "no faction known: no place guessed")
    -- the vendor nearest to you that sells the book, at its price
    FM.VendorFor = function(key) return key == "16072" and { npc = "Cooky", label = "Elsewhere", offer = { unit = 9000 } } or nil end
    r = Of("Cooking")
    H.same({ r[2].place, r[2].cost }, { "Cooky, Elsewhere", 9000 }, "the book's vendor")
    -- trainers opened: the nearest (here none has a place: by name, FRV-1321), its own skill, level and price; not the other faction's, not a class trainer
    local function Line(name, skill, price, level, status)
        return { name = name, skillReq = skill, priceCopper = price, levelReq = level, status = status or "available" }
    end
    FM.OtherSides = function(entry) return entry.faction == "Horde" end
    env.ForeverArtisanContactsDB = { entries = {
        a = { kind = "trainer", name = "Dear", skills = { Line("Expert Alchemist", "Alchemy 125", 5000, 20) } },
        b = { kind = "trainer", name = "Cheap", skills = { Line("Expert Alchemist", "Alchemy 100", 4500, 20, "used"),
            Line("Elixir of Wisdom", "Alchemy 90", 100, 0) } },
        c = { kind = "trainer", name = "Foe", faction = "Horde", skills = { Line("Expert Alchemist", "Alchemy 125", 100, 20) } },
        d = { kind = "trainer", name = "Class", skills = { Line("Expert Something", nil, 1, 20) } },
        e = { kind = "vendor", name = "Shop" } } }
    r = Of("Alchemy")
    H.same(Short(r[2]), { "Expert Alchemy", "trainer", 100, 20, 4500, "Cheap" }, "one of yours, also one that knows it was learned")
    H.same({ r[1].place or "-", r[1].usual, r[2].usual or "-" }, { "-", true, "-" }, "nobody opened teaches Journeyman: the usual price")
end)

H.test("level up: a stretch is cut at a cap, with the same totals, in every mode", function()
    local FM = Load()
    local function Cands()
        return { Cand("A", { yellow = 60, gray = 140, cost = 20, vendor = 3, seconds = 4, ahNet = 30, cap = 20, learnCost = 70 }),
            Cand("B", { yellow = 90, gray = 160, cost = 31, vendor = 2, seconds = 2, learnAt = 40 }) }
    end
    for _, mode in ipairs(FM.LEVEL_MODES) do
        local whole = FM.LevelPlan(Cands(), 50, 150, { mode = mode })
        local cut = FM.LevelPlan(Cands(), 50, 150, { mode = mode, cuts = { [75] = true, [149] = true } })
        for _, field in ipairs({ "materials", "back", "recipes", "result", "seconds", "gaps" }) do
            H.eq(math.abs(whole.total[field] - cut.total[field]) < 1e-3, true, mode .. ": " .. field)
        end
        local crosses, starts = false, {}
        for _, st in ipairs(cut.stretches) do
            starts[st.from] = true
            if st.from < 75 and st.to > 75 then crosses = true end
        end
        H.same({ crosses, starts[75], starts[149] }, { false, true, true }, mode .. ": none across a cap")
    end
    local one = FM.LevelPlan({ Cand("A", { yellow = 200, gray = 200, learnCost = 70 }) }, 58, 100, { cuts = { [75] = true } })
    H.same({ Shape(one), one.stretches[1].recipe, one.stretches[2].recipe }, { "58-75 A, 75-100 A", 70, 0 }, "its price once")
    H.eq(Shape(FM.LevelPlan({}, 58, 100, { cuts = { [75] = true } })), "58-75 gap, 75-100 gap", "a gap too")
end)

-- The rows of the list as "skill:what"
local function RowShape(FM)
    local out = {}
    for i, row in ipairs(FM.TableTabRows("levelup")) do
        out[i] = Plain(FM.LEVEL_COLUMNS[1].text(row)) .. " " .. (row.key or row.stretch.rank and row.stretch.rank.name or "gap")
    end
    return table.concat(out, ", ")
end

H.test("level up list: a rank has a row of its own before the stretch at its cap; its cost counts", function()
    local FM, env = Table({ skill = 1 })
    local p = FM.sources.profs[1]
    local function At(skill, max, level, target)
        p.skill, p.max = skill, max
        FM.PlayerLevel = function() return level end
        FM.GetSettings().levelUpTarget = target or 80
        NextPass(FM)
    end
    At(1, 300, 60)
    FM.TableTabRows("levelup")
    local result = FM.LevelRoute(p, 80, false, "cheapest", nil, FM.LevelUpFilters(), 60).total.result
    At(1, 75, 60)
    H.eq(RowShape(FM), "1 - 32 901, 32 - 60 902, 60 - 75 903, 75 Journeyman, 75 - 80 903", "the Boots cut at 75")
    local rows = FM.TableTabRows("levelup")
    local rank, cols = rows[4], FM.LEVEL_COLUMNS
    H.eq(Plain(cols[2].text(rank)), "Train Journeyman Blacksmithing  a Blacksmithing trainer 5s 00c", "what, where, its price")
    H.eq(cols[2].text(rank):sub(1, 10), "|cFF66CCFF", "light blue while the cap is ahead (FRV-1340)")
    H.eq(type(rank.iconTexture) == "string" and rank.iconTexture:find("Interface\\Icons\\", 1, true) == 1, true, "the profession's icon")
    H.eq(rank.iconTexture, FM.ProfessionIcon("Blacksmithing"), "Blacksmithing's")
    H.same({ cols[3].text(rank), cols[4].text(rank), cols[5].text(rank), cols[7].text(rank) }, { "", "", "", "" }, "no crafts, no materials")
    H.eq(cols[6].text(rank), FM.P1gText(-500), "its cost in Result")
    local summary = Plain(FM.LevelUpSummary())
    H.eq(summary:find("ranks 5s", 1, true) ~= nil, true, "the line above: " .. summary)
    H.eq(summary:find("result " .. Plain(FM.P1gText(result - 500)), 1, true) ~= nil, true, "its result with the rank: " .. summary)
    H.eq(Plain(FM.TableFooterText(#rows, "levelup")):find("of 5 rows  ·  4 spans, 4 options", 1, true) ~= nil, true, "the footer")
    -- sorted down: the rank between the same two stretches; a search leaves it out; its sticky window's own id
    local down = FM.LevelUpTabRows(nil, { { col = 1, desc = true } }, cols)
    H.same({ down[1].stretch.from, down[2].stretch.rank ~= nil, down[3].stretch.from }, { 75, true, 60 }, "the other way round")
    H.eq(#FM.LevelUpTabRows("no such recipe", nil, cols), 0, "a search")
    H.eq(FM.LevelUpRowId(rank), "levelup:rank:75", "its id")
    -- clicks as on a stretch without a recipe
    local T = FM.TableUI
    H.same({ (FM.RowClickAction("BUTTON1", rank, T.TAB_BY_ID.levelup) or {}).id, FM.LevelUpAmount(rank), (FM.LevelUpCrafter(rank)) }, {}, "nothing to do")
    local lines = {}
    FM.LevelUpTooltipLines({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }, rank)
    local tip = table.concat(lines, "\n")
    H.eq(tip:find("From:  Blacksmithing 50 and level 10", 1, true) ~= nil, true, "the tooltip: " .. tip)
    H.eq(tip:find("You can do it on the way: until then crafts past 75 give no skill.", 1, true) ~= nil, true, "until when: " .. tip)
    -- at the cap: orange, first
    At(75, 75, 60)
    rows = FM.TableTabRows("levelup")
    H.same({ RowShape(FM), cols[2].text(rows[1]):sub(1, 10) }, { "75 Journeyman, 75 - 80 903", "|cFFFF9933" }, "75 of 75")
    -- each mode
    for _, mode in ipairs(FM.LEVEL_MODES) do
        At(1, 75, 60)
        FM.GetSettings().levelUpMode = mode
        H.eq(RowShape(FM):find("75 Journeyman", 1, true) ~= nil, true, mode)
    end
    FM.GetSettings().levelUpMode = "cheapest"
    -- the target under the cap, or the rank trained
    At(1, 75, 60, 75)
    H.eq(RowShape(FM):find("Journeyman", 1, true), nil, "Target skill 75")
    At(1, 150, 60)
    H.eq(RowShape(FM):find("Journeyman", 1, true), nil, "trained")
end)

H.test("level up list: a level too low ends the route at its cap, with Learn over character level it goes on in red", function()
    local FM = Table({ skill = 1 })
    local p, s = FM.sources.profs[1], FM.GetSettings()
    p.max = 75
    FM.PlayerLevel = function() return 8 end
    NextPass(FM)
    H.eq(RowShape(FM), "1 - 32 901, 32 - 60 902, 60 - 75 903, 75 Journeyman", "off: to 75")
    local cell = FM.LEVEL_COLUMNS[2].text(FM.TableTabRows("levelup")[4])
    H.same({ Plain(cell), cell:sub(1, 10) }, { "Journeyman Blacksmithing needs level 10 (you are 8)  the route ends here", "|cFFFF5555" }, "and why")
    H.eq(Plain(FM.LevelUpSummary()):find("ranks", 1, true), nil, "not trained: no cost")
    p.skill = 75
    NextPass(FM)
    H.same({ RowShape(FM), FM.TableEmptyText("levelup", 1), Plain(FM.LevelUpSummary()) },
        { "75 Journeyman", nil, "Blacksmithing: Journeyman Blacksmithing needs level 10 (you are 8)." }, "at the cap: the row alone")
    FM.FilterSet("levelup").levelLearnOver = true
    NextPass(FM)
    H.eq(RowShape(FM), "75 Journeyman, 75 - 80 903", "on: to Target skill")
    cell = FM.LEVEL_COLUMNS[2].text(FM.TableTabRows("levelup")[1])
    H.same({ Plain(cell), cell:sub(1, 10) }, { "Train Journeyman Blacksmithing  needs level 10, you are 8  a Blacksmithing trainer 5s 00c",
        "|cFFFF5555" }, "red, over the cap's orange")
    -- another character's route goes by its own level
    FM.FilterSet("levelup").levelLearnOver = false
    p.current, p.char, s.tableChar = nil, "Alt", "Alt"
    FM.CraftCharacters = function() return { { key = "Smith", current = true }, { key = "Alt" } } end
    FM.sources.byChar.Alt, FM.sources.laterByChar.Alt = FM.sources.byChar.Smith, FM.sources.laterByChar.Smith
    FM.R().charInfo = { Alt = { level = 9 } }
    NextPass(FM)
    H.eq(Plain(FM.LEVEL_COLUMNS[2].text(FM.TableTabRows("levelup")[1])):find("(Alt is 9)", 1, true) ~= nil, true, "Alt's level")
    FM.R().charInfo.Alt.level = 10
    NextPass(FM)
    H.eq(RowShape(FM), "75 Journeyman, 75 - 80 903", "level 10 trains it")
    FM.R().charInfo.Alt.level = nil
    NextPass(FM)
    H.eq(RowShape(FM), "75 Journeyman, 75 - 80 903", "not known: no limit")
end)

---------------------------------------------------------------- the filters (FRV-1322)

H.test("level up: each way to learn counts only while its box is ticked; a recipe with two ways takes the one left", function()
    local FM = Load()
    FM.LatestRecord = function(key) return key == "50" and { 0, 900 } or nil end
    FM.Dec = function(v) return v end
    local trainer, ah = { kind = "trainer", price = 100, req = 30, level = 12 }, { kind = "ah", key = "50", req = 25 }
    local vendor = { kind = "vendor", price = 400, req = 20, level = 25 }
    local function Way(ways, o, level, learned)
        o = o or {}
        local way, left = FM.LevelLearnWay({ learnAll = ways, learned = learned },
            { vendor = o.vendor, trainer = o.trainer, ah = o.ah, learnOver = o.learnOver }, level)
        return way and way.cost or false, left or false
    end
    local all = { trainer, ah, vendor }
    H.same({ Way(all) }, { 100, false }, "all: the cheapest")
    H.same({ Way(all, { trainer = false, vendor = false }) }, { 900, false }, "AH only: the pattern's price")
    H.same({ Way(all, { ah = false, vendor = false }) }, { 100, false }, "trainers only")
    H.same({ Way(all, { ah = false, trainer = false }) }, { 400, false }, "vendors only")
    H.same({ Way({ trainer, vendor }, { trainer = false, vendor = false }) }, { false, 20 }, "none left: from the lowest skill of them")
    H.same({ Way(all, { trainer = false, vendor = false, ah = false }, nil, true) }, { 0, false }, "a known recipe always")
    H.same({ Way({ { kind = "drop" } }, { ah = false }) }, { false, false }, "one that only drops is not left out by a filter")
    H.same({ Way({ { kind = "trainer", unvisited = true, req = 5 } }, { trainer = false }) }, { false, 5 }, "a trainer not opened yet")
    -- the level
    H.same({ Way({ trainer }, { learnOver = false }, 11) }, { false, 30 }, "level 11 for a way from 12")
    H.same({ Way({ trainer }, { learnOver = false }, 12), }, { 100, false }, "level 12")
    H.same({ Way({ trainer }, {}, 11) }, { 100, false }, "Learn over character level on")
    H.same({ Way({ trainer }, { learnOver = false }) }, { 100, false }, "a level not known")
    H.same({ Way(all, { learnOver = false }, 11) }, { 900, false }, "the pattern's level is not known: it stays")
end)

H.test("level up list: the filters decide what is on the route, say so, and wait for the next pass", function()
    local FM = Table()
    local set = FM.FilterSet("levelup")
    local plain = RowShape(FM)
    H.eq(plain, "1 - 32 901, 32 - 60 902, 60 - 80 903", "the defaults: as before")
    set.levelTrainer = false
    H.same({ RowShape(FM), FM.LevelWaits() }, { plain, true }, "changed: it waits")
    NextPass(FM)
    H.same({ RowShape(FM), FM.LevelWaits() }, { "1 - 37 901, 37 - 40 901, 40 - 80 gap", false }, "no trainer: the known Stone alone, a new span after 50 crafts")
    local gap = FM.TableTabRows("levelup")[3]
    H.eq(Plain(FM.LEVEL_COLUMNS[2].text(gap)), "no recipe gives a point here with your filters", "the row says why")
    H.eq(Plain(FM.TableFooterText(2, "levelup")):find("2 recipes left out by filters", 1, true) ~= nil, true, "the footer counts them")
    local lines = {}
    FM.LevelUpTooltipLines({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }, gap)
    H.eq(table.concat(lines, "\n"):find("Your filters leave out 2 recipes that would give points here", 1, true) ~= nil, true, "the tooltip")
    set.levelVendor, set.levelAH = false, false
    NextPass(FM)
    H.eq(RowShape(FM), "1 - 37 901, 37 - 40 901, 40 - 80 gap", "all three off: what you know")
    set.levelVendor, set.levelTrainer, set.levelAH = true, true, true
    NextPass(FM)
    H.eq(RowShape(FM), plain, "all on again")
    H.eq(Plain(FM.TableFooterText(3, "levelup")):find("left out", 1, true), nil, "nothing left out")
    -- a gap no filter made says nothing of them
    FM.GetSettings().levelUpTarget = 100
    NextPass(FM)
    local rows = FM.TableTabRows("levelup")
    H.eq(Plain(FM.LEVEL_COLUMNS[2].text(rows[#rows])), "no recipe gives a point here", "past every recipe")
    -- Craft over character level: products by their own level
    FM.GetSettings().levelUpTarget = 80
    FM.PlayerLevel = function() return 20 end
    FM.TradeSources.ItemLevelReq = function(key) return ({ ["901"] = 0, ["902"] = 21 })[key] end
    set.levelCraftOver = false
    NextPass(FM)
    H.eq(RowShape(FM):find("902", 1, true), nil, "the Mace needs 21")
    H.eq(RowShape(FM):find("903", 1, true) ~= nil and RowShape(FM):find("901", 1, true) ~= nil, true, "no level and one not known stay")
    FM.PlayerLevel = function() return 21 end
    NextPass(FM)
    H.eq(RowShape(FM), plain, "at 21")
    -- Learn > Recipes keeps its own set
    H.same({ FM.FilterSet("learn").levelCraftOver, FM.FilterSet("learn").learnNoBop }, { true, true }, "its own values")
end)

-- Review round 1 of PR 587: a level gained is no change of a choice, but the route goes by it
H.test("level up list: a level gained is followed with its trigger ticked, else it waits for Refresh", function()
    local FM, env = Table({ skill = 1 })
    local p, level = FM.sources.profs[1], 8
    p.max = 75
    FM.PlayerLevel = function() return level end
    NextPass(FM)
    local short, long = "1 - 32 901, 32 - 60 902, 60 - 75 903, 75 Journeyman", "1 - 32 901, 32 - 60 902, 60 - 75 903, 75 Journeyman, 75 - 80 903"
    H.same({ RowShape(FM), FM.LevelWaits() }, { short, false }, "level 8")
    local ticked = false
    FM.AutoTrigger = function(why) return ticked and why == "level" end
    level = 10
    H.same({ RowShape(FM), FM.LevelWaits() }, { short, true, "your level changed" }, "unticked: the route stays, Refresh glows")
    H.eq(FM.TabWaits(FM.TableUI.TAB_BY_ID.levelup), "your level changed", "and says why")
    level = nil
    H.eq((FM.LevelWaits()), false, "a level that cannot be read now says nothing")
    level = 10
    FM.FilterSet("levelup").levelAH = false
    H.same({ FM.LevelWaits() }, { true }, "a filter changed too: the settings")
    FM.FilterSet("levelup").levelAH = true
    NextPass(FM)
    H.same({ RowShape(FM), FM.LevelWaits() }, { long, false }, "Refresh")
    level, ticked = 9, true
    H.same({ RowShape(FM), FM.LevelWaits() }, { short, false }, "ticked: at once, without a pass")
    -- another character chosen is a choice, not a level gained: the route shown keeps its own (review round 2)
    local s = FM.GetSettings()
    FM.CraftCharacters = function() return { { key = "Smith", current = true }, { key = "Alt" } } end
    FM.sources.profs[2] = { name = "Blacksmithing", short = "BS", skill = 1, max = 75, char = "Alt", value = "BS" }
    FM.R().charInfo = { Alt = { level = 60 } }
    s.tableChar = "Alt"
    local first = FM.TableTabRows("levelup")[4]
    H.same({ RowShape(FM), first.level, FM.LevelWaits() }, { short, 9, true }, "ticked, Alt of level 60 chosen: it waits")
    s.tableChar = nil
    H.same({ RowShape(FM), FM.LevelWaits() }, { short, false }, "back: nothing waits")
    -- a rank trained with its trigger unticked: the sources are built anew, the route stays and says that it waits
    local trained = {}
    for k, v in pairs(p) do trained[k] = v end
    trained.max = 150
    FM.sources.profs[1] = trained
    H.same({ RowShape(FM), FM.LevelWaits() }, { short, true, "your skill changed" }, "trained, no pass")
    H.eq(FM.TabWaits(FM.TableUI.TAB_BY_ID.levelup), "your skill changed", "Refresh says why")
    NextPass(FM)
    H.same({ RowShape(FM), FM.LevelWaits() }, { "1 - 32 901, 32 - 60 902, 60 - 80 903", false }, "Refresh: no row for it")
    -- the event draws the list again a moment later
    local drawn = 0
    FM.RefreshTable = function() drawn = drawn + 1 end
    env.FireEvent("PLAYER_LEVEL_UP", 10)
    H.eq(drawn, 0, "not at the event itself")
    env.FlushTimers()
    H.eq(drawn, 1, "a second later")
end)

H.test("level up list: each span lists its options; a tick changes the sums at once, is saved and can be reset (FRV-1339)", function()
    local FM = Table()
    FM.GetSettings().levelUpTarget = 30
    local function Rows(needle) return FM.LevelUpTabRows(needle, {}, FM.LEVEL_COLUMNS) end
    -- a second recipe known from the start
    local axe = { key = "904", spell = 990004, profName = "Blacksmithing", prof = "BS", learned = true, makes = 1 }
    FM.SKILL_UP_BANDS[990004] = 30060
    FM.sources.byChar.Smith["904"] = axe
    FM.trade.crafts[2] = { key = "904", cost = 40, sell = nil, craft = axe, learned = true, parts = { { key = "2840", n = 8, unit = 5, src = "ah" } } }
    FM.VendorPays = function(key) return ({ ["901"] = 2, ["902"] = 12, ["903"] = 8, ["904"] = 3 })[key] end
    local rows = Rows()
    H.same({ #rows, rows[1].key, rows[1].ticked, rows[2].key, rows[2].ticked }, { 2, "901", true, "904", false }, "two options")
    H.same({ Plain(FM.LEVEL_COLUMNS[1].text(rows[1])), FM.LEVEL_COLUMNS[1].text(rows[2]) }, { "1 - 30", "" }, "the skills on the first row")
    H.eq(FM.LevelUpRowId(rows[1]) ~= FM.LevelUpRowId(rows[2]), true, "a row each for the sticky windows")
    H.eq(Plain(FM.TableFooterText(#rows, "levelup")):find("1-2 of 2 rows  ·  1 span, 2 options", 1, true) ~= nil, true, "the footer")
    local before, alone = FM.LevelUpSummary(), rows[1].crafts
    H.eq(FM.LevelUpTick(rows[2]), true, "the Axe as well")
    rows = Rows()
    H.same({ rows[1].ticked, rows[2].ticked, rows[1].crafts < alone }, { true, true, true }, "both, fewer of each")
    H.eq(FM.LevelUpSummary() ~= before, true, "the line above the list follows")
    H.eq(FM.LevelUpAmount(rows[2]), rows[2].crafts, "the queue and the sniper take its share")
    H.same({ #Rows("904"), FM.LevelUpHasChoices() }, { 2, true }, "the search shows the whole span")
    H.eq(FM.R().levelPicks.Smith.Blacksmithing ~= nil, true, "saved")
    FM.LevelUpResetChoices()
    rows = Rows()
    H.same({ rows[1].ticked, rows[2].ticked, FM.LevelUpHasChoices(), FM.LevelUpSummary() == before }, { true, false, false, true }, "Reset choices")
    FM.LevelUpTick(rows[2], true)
    rows = Rows()
    H.same({ rows[1].ticked, rows[2].ticked }, { false, true }, "Ctrl: only the Axe")
    NextPass(FM)
    rows = Rows()
    H.same({ rows[1].key, rows[1].ticked, rows[2].key, rows[2].ticked }, { "901", false, "904", true }, "the next route keeps it, the best one still on top")
    FM.LevelUpResetChoices()
    rows = Rows()
    H.same({ rows[1].key, rows[1].ticked }, { "901", true }, "Reset choices there: the best one, worked out anew")
    FM.LevelUpTick(rows[2], true)
    rows = Rows()
    H.eq(FM.LevelUpTick(rows[2]), false, "the last one stays")
    -- a ticked recipe that gets no craft was not bought before either
    local function Learn(crafts) return FM.LevelLearnText({ cand = { craft = {}, way = { ah = "9" }, learnCost = 5 }, recipe = 0, crafts = crafts }) end
    H.same({ Learn(0), Learn(3) }, { "Pattern on the AH", "Pattern on the AH, bought above" }, "bought only where it is crafted")
    -- one option: as before, the ticked one
    FM.GetSettings().levelUpOptions = 1
    rows = Rows()
    H.same({ #rows, rows[1].key, FM.LevelUpIconRoom() }, { 1, "904", 22 }, "one option")
end)

H.test("level up list: another column sorts the spans by what is ticked, their options stay together (FRV-1339)", function()
    local FM = Table()
    local function Shown(desc)
        local parts = {}
        for i, row in ipairs(FM.LevelUpTabRows(nil, { { col = 4, desc = desc } }, FM.LEVEL_COLUMNS)) do
            parts[i] = row.stretch.from .. ":" .. tostring(row.key) .. (row.ticked and "*" or "")
        end
        return parts
    end
    for _, desc in ipairs({ true, false }) do
        local seen, last = {}, nil
        for _, part in ipairs(Shown(desc)) do
            local from, ticked = part:match("^(%d+):"), part:sub(-1) == "*"
            if from ~= last then
                H.same({ seen[from], ticked }, { nil, true }, "a span once, its route's recipe first: " .. part)
                seen[from], last = true, from
            end
        end
    end
end)
