-- ForeverMarket trade/Week.lua: the weighted week of a recipe (FRV-746) and the Learn tab's "Last 7 days", which reads it.
-- Rules:
--   * the 7 local days before today; the newest 3 weigh 100, the others 50 (FM.WEEK)
--   * the product on a day: its daily rollup's average cheapest price, a day without one the mean of its scans' cheapest
--     prices; held within 50% to 125% of the usual price (FRV-776: a day's average is fooled by odd listings)
--   * a material on a day: the cheapest of its vendor price, its own price of that day and crafting it one level down
--     with a recipe one of your characters has learned; never a recipe to learn, one made by using an item, or a second
--     level; a vendor with limited stock is no price
--   * per piece at the craft's average yield, the sale after the AH cut; a day on which the product or a material has no
--     price does not count; fewer than 3 days that count: no week
--   * share: the weight of the days in profit over the weight of all that count
--   * Learn's row reads sell7, cost7, profit7 and p1g7 from it (row.week); with too few days it has none of them

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Sources.lua", "trade/Week.lua", "trade/Calc.lua",
    "trade/Crafters.lua" }
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH
local DAY = 1440

-- sources: byChar (the recipes by character and product) and vendors, as FM.BuildSources leaves them
local function Load(byChar, vendors)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.sources = { me = "Tester", byKey = byChar and byChar.Tester or {}, byChar = byChar or { Tester = {} }, vendors = vendors or {},
        crafts = {} }
    return FM, FM.R()
end

-- A deep scan's record at `minutesAgo` with the lowest price seen
local function Record(minutesAgo, price)
    local f = {}
    for k = 1, 21 do f[k] = "" end
    f[1], f[2], f[3] = "r" .. B(NOW_MINUTES - minutesAgo), B(price), B(5)
    return table.concat(f, ",")
end

-- An item's daily rollups: prices[n] = the average cheapest price n days ago (false: a day without one)
local function Days(prices)
    local lines = {}
    for ago = #prices, 1, -1 do
        local p = prices[ago]
        if p then
            lines[#lines + 1] = table.concat({ "D" .. B(math.floor(NOW_MINUTES / DAY) - ago), B(4), B(4), B(p), B(p * 4), B(40), "", "", "", "" }, ",")
        end
    end
    return { r = table.concat(lines, ";") }
end

-- The same price on all 7 days
local function Flat(price) return Days({ price, price, price, price, price, price, price }) end

-- A recipe: makes, then pairs of a material's key and its count
local function Craft(makes, ...)
    local craft, list = { learned = true, makes = makes, reagents = {} }, { ... }
    for i = 1, #list, 2 do craft.reagents[#craft.reagents + 1] = { key = list[i], n = list[i + 1] } end
    return craft
end

local function Vendor(unit) return { unlimited = { unit = unit } } end

local function Near(got, want, what)
    H.eq(type(got) == "number" and math.abs(got - want) < 1e-6 * math.max(1, math.abs(want)), true,
        what .. ": " .. tostring(got) .. " for " .. tostring(want))
end

H.test("recipe week: the newest 3 days weigh 100, the 4 before 50", function()
    local FM, r = Load()
    r.items["1"] = Days({ 12000, 12000, 12000, 10000, 10000, 10000, 10000 })
    r.items["2"] = Days({ 1000, 1000, 1000, 2000, 2000, 2000, 2000 })
    local week = FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 3) })
    H.eq(week.days, 7, "all 7 days count")
    Near(week.sell, (3 * 100 * 12000 + 4 * 50 * 10000) / 500, "Sell")
    Near(week.cost, (3 * 100 * 3000 + 4 * 50 * 6000) / 500, "Cost")
    Near(week.profit, 11200 * 0.95 - 4200, "Profit after the AH cut")
    Near(week.share, 1, "in profit on every day")
    H.eq(#week.perDay, 7, "a line per day")
    H.same({ week.perDay[1].weight, week.perDay[4].weight, week.perDay[5].weight, week.perDay[7].weight }, { 50, 50, 100, 100 },
        "oldest first")
    Near(week.perDay[1].profit, 10000 * 0.95 - 6000, "the oldest day's profit")
    Near(week.perDay[7].profit, 12000 * 0.95 - 3000, "yesterday's profit")
end)

H.test("recipe week: a day without a rollup is read from that day's scans, today never", function()
    local FM, r = Load()
    local product = Days({ 10000, false, 10000, 10000, 10000, 10000, 10000 })
    product.d = table.concat({ Record(2 * DAY + 60, 9000), Record(2 * DAY, 9600), Record(2 * DAY - 60, 9900), Record(5, 50000) }, ";")
    r.items["1"], r.items["2"] = product, Flat(1000)
    local week = FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 1) })
    H.eq(week.days, 7, "7 days, without today")
    Near(week.perDay[6].sell, 9500, "two days ago: the mean of its scans' cheapest prices")
    Near(week.sell, (2 * 100 * 10000 + 100 * 9500 + 4 * 50 * 10000) / 500, "Sell")
end)

H.test("recipe week: a day on which the product or a material has no price is left out", function()
    local FM, r = Load()
    r.items["1"] = Days({ 10000, 10000, false, 10000, 10000, 10000, 10000 })
    r.items["2"] = Days({ 1000, 1000, 1000, 1000, 1000, 1000, false })
    local week = FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 1) })
    H.eq(week.days, 5, "5 days count")
    local ago = {}
    for i, d in ipairs(week.perDay) do ago[i] = FM.UsualDay(FM.Now()) - d.day end
    H.same(ago, { 6, 5, 4, 2, 1 }, "the product's gap 3 days ago and the material's 7 days ago are missing")
    Near(week.share, 1, "the share is of the days that count")
end)

H.test("recipe week: fewer than 3 days that count give none", function()
    local FM, r = Load()
    r.items["2"] = Flat(1000)
    r.items["1"] = Days({ 10000, 10000 })
    H.eq(FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 1) }), nil, "2 days")
    r.items["3"] = Days({ 10000, 10000, 10000 })
    H.eq(FM.RecipeWeek({ key = "3", craft = Craft(1, "2", 1) }).days, 3, "3 days")
    H.eq(FM.RecipeWeek({ key = "3", craft = Craft(1, "9", 1) }), nil, "a material never seen")
    H.eq(FM.RecipeWeek({ key = "3" }), nil, "a row without a recipe")
end)

H.test("recipe week: a material at the cheapest of its vendor, the AH and one level of crafting, day by day", function()
    local byChar = { Tester = {}, Bankalt = {} }
    local FM, r = Load(byChar, { ["20"] = Vendor(1500), ["30"] = Vendor(50000), ["70"] = { best = { unit = 1, limited = true } } })
    r.items["1"] = Flat(100000)
    local function Cost(key) return FM.RecipeWeek({ key = "1", craft = Craft(1, key, 1) }) end
    -- the vendor's 1500 on the days the AH asks more, the AH's price on the others
    r.items["20"] = Days({ 1000, 2000, 2000, 2000, 2000, 2000, 1200 })
    local week = Cost("20")
    H.same({ week.perDay[1].cost, week.perDay[2].cost, week.perDay[7].cost }, { 1200, 1500, 1000 }, "the cheaper of the two each day")
    r.items["30"] = Flat(1000)
    Near(Cost("30").cost, 1000, "a vendor far above the AH")
    r.items["70"] = Flat(900)
    Near(Cost("70").cost, 900, "a vendor with limited stock is no price")
    -- crafting: another character's learned recipe, 2 pieces a craft
    r.items["40"], r.items["41"] = Flat(5000), Flat(3000)
    byChar.Bankalt["40"] = Craft(2, "41", 2)
    FM.ResetWeeks()
    Near(Cost("40").cost, 3000, "crafted from 2 at 3000 for 2 pieces")
    byChar.Tester["40"] = Craft(2, "41", 1)
    FM.ResetWeeks()
    Near(Cost("40").cost, 1500, "the cheaper of two recipes")
    -- a recipe nobody has learned, and one made by using an item
    r.items["50"] = Flat(5000)
    byChar.Tester["50"] = Craft(1, "41", 1)
    byChar.Tester["50"].learned = false
    r.items["51"] = Flat(5000)
    byChar.Tester["51"] = Craft(1, "41", 1)
    byChar.Tester["51"].useItem = 15846
    -- one level: what the material's material could be crafted for does not count
    r.items["60"] = Flat(9000)
    byChar.Tester["60"] = Craft(1, "40", 1)
    FM.ResetWeeks()
    Near(Cost("50").cost, 5000, "not learned: bought")
    Near(Cost("51").cost, 5000, "made by using an item: bought")
    Near(Cost("60").cost, 5000, "crafted from 40 at its AH price, never from 41")
end)

H.test("recipe week: per piece at the craft's average yield", function()
    local FM, r = Load()
    r.items["1"], r.items["2"] = Flat(1000), Flat(500)
    local craft = Craft(2, "2", 2)
    local week = FM.RecipeWeek({ key = "1", craft = craft })
    Near(week.cost, 500, "2 of 500 for 2 pieces")
    Near(week.profit, 450, "a piece's profit")
    craft.yield = 2.5 -- Master Chef (FRV-412)
    Near(FM.RecipeWeek({ key = "1", craft = craft }).cost, 400, "2.5 pieces on average")
end)

H.test("recipe week: the share of the weighted days in profit, and its line", function()
    local FM, r = Load()
    r.items["1"] = Flat(10000)
    r.items["2"] = Days({ 5000, 9600, 5000, 5000, 5000, 5000, 5000 })
    local week = FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 1) })
    Near(week.share, 0.8, "a loss two days ago: 100 of 500")
    H.eq(FM.WeekShareText(week), "In profit on 6 of 7 days (weighted 80%)", "the line")
    r.items["3"] = Days({ 5000, 5000, 5000, 5000, 5000, 5000, 9500 })
    week = FM.RecipeWeek({ key = "1", craft = Craft(1, "3", 1) })
    Near(week.share, 0.9, "nothing earned 7 days ago: 50 of 500")
    H.eq(FM.WeekShareText(week), "In profit on 6 of 7 days (weighted 90%)", "a day without a profit or a loss is not one in profit")
end)

H.test("recipe week: an odd day of the product counts at most 125% and at least 50% of its usual price", function()
    local FM, r = Load()
    r.items["1"], r.items["2"] = Days({ 10000, 80000, 10000, 10000, 100, 10000, 10000 }), Flat(1000)
    local week = FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 1) })
    H.eq(FM.UsualPrice("1", FM.Now()), 10000, "the usual price")
    H.same({ week.perDay[6].sell, week.perDay[3].sell, week.perDay[7].sell }, { 12500, 5000, 10000 }, "80000, 100 and 10000")
    Near(week.sell, (2 * 100 * 10000 + 100 * 12500 + 3 * 50 * 10000 + 50 * 5000) / 500, "Sell")
end)

H.test("recipe week: read once per row until the next pass", function()
    local FM, r = Load()
    r.items["1"], r.items["2"] = Flat(10000), Flat(1000)
    local row = { key = "1", craft = Craft(1, "2", 1) }
    local week = FM.RecipeWeek(row)
    r.items["2"] = Flat(2000)
    H.eq(FM.RecipeWeek(row), week, "the same table")
    FM.ResetWeeks(FM.Now())
    Near(FM.RecipeWeek(row).cost, 2000, "a new pass reads the prices again")
end)

-- The maintainer's case (FRV-724, 2026-12-17): a piece cost about 87g to make, Learn's "Last 7 days" said 591g, since it
-- took the 50g a vendor asks for a Pristine Scale that the AH sells for under 1g. The days' prices of his data
H.test("recipe week: Black Dragonscale Helm costs the cheapest source of each material, not the vendor's 50g scales", function()
    local RUGGED, THICK, BLACK, ENCHANTED, CURED, HIDE, SALT = "8170", "4304", "15416", "12810", "15407", "8171", "15409"
    local SCALE, THREAD, FEL = "249429", "14341", "248825"
    local helm = Craft(1, RUGGED, 20, BLACK, 40, ENCHANTED, 12, CURED, 4, SCALE, 10, THREAD, 2, FEL, 20)
    helm.learned = false
    local FM, r = Load({ Tester = { [RUGGED] = Craft(1, THICK, 6), [CURED] = Craft(2, HIDE, 1, SALT, 1) } },
        { [SCALE] = Vendor(500000), [THREAD] = Vendor(4500) })
    for key, prices in pairs({
        ["252605"] = { 960388, 1005161, 1024954, 1174784, 1078771, 1168250, 1241998 },
        [RUGGED] = { 1231, 1266, 1365, 1245, 1336, 1347, 1345 },
        [THICK] = { 469, 472, 475, 462, 497, 564, 574 },
        [BLACK] = { 2782, 1789, 1932, 1958, 2165, 1438, 1649 },
        [ENCHANTED] = { 13491, 15344, 15173, 15718, 17112, 17710, 17844 },
        [CURED] = { 101793, 120945, 141206, 145619, 145330, 151071, 177189 },
        [HIDE] = { 612, 515, 525, 582, 748, 625, 502 },
        [SALT] = { 185041, 224410, 262685, 265542, 265014, 274230, 327518 },
        [SCALE] = { 11110, 8589, 5959, 6750, 4788, 5493, 5155 },
        [THREAD] = { 4380, 4372, 4440, 4444, 4716, 4387, 4420 },
        [FEL] = { 2302, 2005, 1754, 1519, 1608, 1271, 2073 },
    }) do r.items[key] = Days(prices) end
    local week = FM.RecipeWeek({ key = "252605", craft = helm })
    local function Gold(copper) return string.format("%.2f", copper / 10000) end
    H.same({ week.days, Gold(week.sell), Gold(week.cost), Gold(week.profit), week.share }, { 7, "106.45", "91.05", "10.07", 1 },
        "7 days: Sell, Cost, Profit and the share, as FRV-724 measured them")
    -- yesterday: the hide crafted from a Rugged Hide and Refined Deeprock Salt (9g 28s for one, 10g 18s on the AH), the rest
    -- bought, the thread on the AH a little under the vendor
    Near(week.perDay[7].cost, 20 * 1231 + 40 * 2782 + 12 * 13491 + 4 * (612 + 185041) / 2 + 10 * 11110 + 2 * 4380 + 20 * 2302,
        "yesterday's materials")
end)

---------------------------------------------------------------- the Learn tab (trade/Calc.lua LearnInfo)

local function LearnRow(FM)
    for _, row in ipairs(FM.trade.learn) do
        if row.key == M.BOOTS then return row end
    end
end

H.test("recipe week: a pass gives the Learn row its week's numbers", function()
    local FM, env = M.Load()
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    local row = LearnRow(FM)
    H.eq(row.week, FM.RecipeWeek(row), "the row keeps its week")
    H.same({ row.sell7, row.cost7 }, { row.week.sell, row.week.cost }, "Sells for and Materials")
    Near(row.sell7, 5200, "the boots' price of the last days")
    Near(row.cost7, 240, "2 leather at 120")
    Near(row.profit7, 5200 * 0.95 - 240, "Profit")
    Near(row.p1g7, (5200 * 0.95 - 240) / 240 * 10000, "PPG")
end)

H.test("recipe week: a Learn row with fewer than 3 days has no week and no numbers of it", function()
    local FM, env = M.Load()
    local item, newest = FM.R().items[M.BOOTS], {}
    for record in item.d:gmatch("[^;]+") do newest[#newest + 1] = record end
    item.d = table.concat(newest, ";", #newest - 5) -- today's scans and yesterday's
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    local row = LearnRow(FM)
    H.eq(row ~= nil, true, "still on the Learn tab")
    H.same({ row.week, row.sell7, row.cost7, row.profit7, row.p1g7 }, {}, "nothing to show")
end)
