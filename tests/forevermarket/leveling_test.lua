-- ForeverMarket trade/Leveling.lua: the Level up route (FRV-539, the rule measured in FRV-531).
-- Rules:
--   * chance of a point at skill s: 1 below yellow, (gray - s) / (gray - yellow) from yellow, 0 from gray; Working
--     Overtime adds 4 points per rank while there is a chance, at most 1
--   * crafts of a stretch a to b: the sum of 1 / chance over a to b - 1
--   * what comes back: a stacking product with 30+ units bought a day on the AH after the cut, at most half a day's
--     buyers per stretch, the rest and everything else at the vendor; nothing on the AH with Vendor only
--   * the smallest total (materials - comes back + recipes): a profit lowers it, equal totals take fewer crafts, a
--     recipe's price counted once, two neighbouring stretches never of one recipe, a range without a recipe a gap
--   * candidates: known recipes cost nothing to learn, a way's price otherwise; a trainer not opened yet at no price; no
--     vendor without a price, no way behind a standing you lack, no specialization you lack, no unpriced materials, no
--     recipe bound to one place (the Black Anvil)

local H = require("harness")

local FILES = { "core/Core.lua", "trade/SkillUp.lua", "trade/Leveling.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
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

H.test("level up: the cheaper of two recipes, and equal totals take fewer crafts", function()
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
    H.eq(Shape(route), "1-11 3", "the same total: fewer crafts")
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

H.test("level up: the time of a stretch, and its total only while every craft's time is known", function()
    local FM = Load()
    local route = FM.LevelPlan({ Cand("1", { yellow = 100, gray = 100, seconds = 3.5 }) }, 1, 11)
    H.same({ route.stretches[1].seconds, route.total.seconds, route.total.secondsKnown }, { 35, 35, true }, "10 x 3.5s")
    route = FM.LevelPlan({ Cand("1", { yellow = 100, gray = 100 }) }, 1, 11)
    H.same({ route.stretches[1].seconds, route.total.secondsKnown }, { nil, false }, "not known")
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
    -- the AH: 103 stacks with 60 bought a day: 30 per stretch at 2s less the cut; gear goes to the vendor
    local byKey = {}
    for _, c in ipairs(cands) do byKey[c.key] = c end
    H.same({ byKey["103"].ahNet, byKey["103"].cap, byKey["103"].vendor }, { 190, 30, 5 }, "a stone on the AH")
    H.same({ byKey["101"].ahNet, byKey["101"].vendor }, { nil, 25 }, "gear at the vendor")
    -- under 30 bought a day: the vendor
    rows[3].buyersDay = 29
    cands = FM.LevelCandidates({ char = CHAR, name = "Blacksmithing", skill = 1, current = true })
    for _, c in ipairs(cands) do byKey[c.key] = c end
    H.eq(byKey["103"].ahNet, nil, "29 a day: the vendor")
    -- one odd listing far above the usual price (CapSell: capped the listing, sell the usual): the usual price counts
    rows[3].buyersDay, rows[3].sell, rows[3].capped = 60, 100, 800
    cands = FM.LevelCandidates({ char = CHAR, name = "Blacksmithing", skill = 1, current = true })
    for _, c in ipairs(cands) do byKey[c.key] = c end
    H.eq(byKey["103"].ahNet, 95, "a cornered listing: the usual price after the cut")
    -- the route over them starts at the character's skill and buys 102's recipe once
    local route = FM.LevelPlan(cands, 1, 60)
    H.eq(route.from, 1, "from skill 1")
    H.eq(route.stretches[#route.stretches].to, 60, "to the target")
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

---------------------------------------------------------------- Learn's Level up list (ui/LevelUp.lua)

local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/SkillUpData.lua",
    "trade/SkillUp.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua",
    "trade/AddPick.lua", "trade/Leveling.lua", "ui/LevelUp.lua", H.MARKET_TABLE }

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- A blacksmith at skill 1: Stone known (to 40, sells on the AH), Mace from a trainer at 30 (1s, to 70), Boots from a
-- trainer not opened yet at 60 (to 90). The marketplace's pass priced their materials; Target skill 80
local function Table(o)
    o = o or {}
    local FM, env = H.LoadAddon("addons/ForeverMarket", TABLE_FILES)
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
    -- the Stone one point past the Mace's 30: two crafts of it at 50% (16c after the vendor) beat one Mace (18c)
    H.eq(table.concat(shape, ", "), "1-31 901, 31-60 902, 60-80 903", "Stone, Mace, Boots")
    H.eq(rows[1].stretch.recipe, 0, "a known recipe costs nothing")
    H.eq(rows[2].stretch.recipe, 100, "the Mace's trainer once")
    H.eq(rows[3].stretch.learnUnknown, true, "the Boots' trainer not opened yet: no price")
    -- the cells
    local cols = FM.LEVEL_COLUMNS
    H.eq(Plain(cols[1].text(rows[2])), "31 - 60", "Skill")
    H.eq(Plain(cols[2].text(rows[2])):find("Trainer Bob", 1, true) ~= nil, true, "Recipe: where, without coordinates")
    H.eq(Plain(cols[2].text(rows[2])):find("65.8", 1, true), nil, "no coordinates")
    H.eq(Plain(cols[2].text(rows[3])):find("a Blacksmithing trainer, not opened yet", 1, true) ~= nil, true, "not opened yet")
    H.eq(Plain(cols[2].text(rows[1])):find("known", 1, true) ~= nil, true, "known")
    H.eq(Plain(cols[5].text(rows[1])):find("AH", 1, true) ~= nil, true, "the Stone comes back on the AH")
    H.eq(Plain(cols[5].text(rows[2])):find("vendor", 1, true) ~= nil, true, "the Mace at the vendor")
    -- the summary line and the footer
    local summary = Plain(FM.LevelUpSummary())
    H.eq(summary:find("Blacksmithing 1 - 80:", 1, true) ~= nil, true, "the summary: " .. summary)
    H.eq(summary:find("recipes 1s 00c", 1, true) ~= nil, true, "the recipes once")
    local footer = Plain(FM.TableFooterText(#rows, "levelup"))
    H.eq(footer:find("1-3 of 3 stretches", 1, true) ~= nil, true, "the footer: " .. footer)
    H.eq(footer:find("1 recipe from trainers not opened yet, not priced", 1, true) ~= nil, true, "the price not known: " .. footer)
    H.eq(FM.TableEmptyText("levelup", #rows), nil, "rows: no empty text")
end)

H.test("level up list: Vendor only, Target skill, no profession, and the route at your skill", function()
    local FM = Table()
    local before = FM.TableTabRows("levelup")[1].stretch
    FM.GetSettings().levelUpVendorOnly = true
    local after = FM.TableTabRows("levelup")[1].stretch
    H.same({ before.sold > 0, after.sold }, { true, 0 }, "Vendor only: nothing on the AH")
    H.eq(Plain(FM.LevelUpSummary()):find("vendor only", 1, true) ~= nil, true, "the summary says so")
    -- a route that ends at the target; already there: no rows, and why
    FM = Table({ skill = 80 })
    H.eq(#FM.TableTabRows("levelup"), 0, "at Target skill")
    H.eq(FM.TableEmptyText("levelup", 0), "Your Blacksmithing is 80, at Target skill 80 already: raise Target skill.", "why")
    -- from 40: the route starts there
    FM = Table({ skill = 40 })
    H.eq(FM.TableTabRows("levelup")[1].stretch.from, 40, "from your skill")
    -- All professions: none
    FM = Table({ prof = false })
    H.eq(#FM.TableTabRows("levelup"), 0, "no profession")
    H.eq(FM.TableEmptyText("levelup", 0):find("Choose a profession", 1, true), 1, "choose one")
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
    H.same({ FM.LevelUpProf() }, { nil, "char" }, "you chosen: you have no Tailoring")
    H.eq(FM.TableEmptyText("levelup", 0):find("The character chosen does not have this profession", 1, true), 1, "and it says so")
end)

H.test("level up list: the route is worked out in slices and the table drawn again when it is ready", function()
    local FM, env = Table()
    FM.LEVEL_BUDGET = 10
    FM.trade = setmetatable({}, { __index = FM.trade }) -- a new pass
    local drawn = 0
    FM.RefreshTable = function() drawn = drawn + 1 end
    H.eq(#FM.TableTabRows("levelup"), 0, "not ready yet")
    H.eq(FM.TableEmptyText("levelup", 0), "Working out the route...", "says so")
    H.eq(FM.LevelBusy(), true, "busy")
    env.FlushTimers()
    H.eq(drawn, 1, "drawn again once")
    H.eq(#FM.TableTabRows("levelup"), 3, "the route")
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
    -- a sticky window per stretch
    H.eq(T.RowId(FM.TableUI.TAB_BY_ID.levelup, rows[2]), "levelup:902:31", "its id")
    -- the tooltip: the chance, one craft's materials, where the products go
    local lines = {}
    local tip = { AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }
    FM.LevelUpTooltipLines(tip, rows[1])
    local text = table.concat(lines, "\n")
    H.eq(text:find("Chance:  100% at 1, 50% at 30", 1, true) ~= nil, true, "the chance: " .. text)
    H.eq(text:find("x 5c  AH", 1, true) ~= nil, true, "a material and its source")
    H.eq(text:find("AH:  20 at 95c after the cut", 1, true) ~= nil, true, "half a day's buyers on the AH")
end)
