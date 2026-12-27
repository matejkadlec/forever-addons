-- ForeverFreeMarket trade/Week.lua: the weighted week of a recipe (FRV-746) and the Learn tab's "Last 7 days", which reads it.
-- Rules:
--   * the 7 local days before today; the newest 3 weigh 100, the others 50 (FM.WEEK)
--   * the product on a day: the mean of that day's scans' cheapest prices, those folded into its daily rollup and those
--     still in the detailed records together (FRV-786), a merged record once per scan it holds; held within 50% to 125% of the usual price (FRV-776: a day's average is fooled by odd listings)
--   * a material on a day: the cheapest of its vendor price, its own price of that day and crafting it one level down
--     with a recipe one of your characters has learned; never a recipe to learn, one made by using an item, or a second
--     level; a vendor with limited stock is no price. Its own price of a day counts at most twice its usual price (FRV-885)
--   * per piece at the craft's average yield, the sale after the AH cut; a day on which the product or a material has no
--     price does not count; fewer than 3 days that count: no week
--   * share: the weight of the days in profit over the weight of all that count
--   * Learn's row reads sell7, cost7, profit7 and p1g7 from it (row.week); with too few days it has none of them
-- The price an item is judged at (FRV-780, FM.JudgedPrice):
--   * its history: the same weights on the product's days alone (FM.WeighDays), none with fewer than 3
--   * a price now at or under it, or without one: the price now. Over it: history + 0.5 x guard x (now - history), at most
--     1.5 x history; the guard by the units bought in the last 8 hours per unit judged: 30 and more 1, 10 0.7, 5 0.4, 2
--     0.2, under 2 none. It never falls when the price now rises
--   * the craft rows of a pass and an older scan it estimates ask it for one unit, Picks for its batch (FRV-784,
--     FM.CountAt: picks_test.lua)
-- The price to list at (FRV-783, FM.RisenListPrice): a price now over the history: half way between the two, at most 1.5 x
--   history, whoever buys at it; the craft rows (row.listAt), the Sell tab and a variant (sell_test.lua) ask it
-- The usual price (FRV-781, FM.UsualPrice): the median of the days with a price, of an even number the lower one in the
--   middle; its 4th value is how many days, 3 at least

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "trade/Week.lua", "trade/calc/",
    "trade/Crafters.lua" }
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH
local DAY = 1440

-- sources: byChar (the recipes by character and product) and vendors, as FM.BuildSources leaves them
local function Load(byChar, vendors)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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

H.test("recipe week: a day whose older scans are in its rollup counts all of its scans", function()
    local FM, r = Load()
    -- the day the 72 hours end in: one odd night scan folded at 1g 60s, three scans still in the records
    local product = Days({ 10000, 10000, false, 10000, 10000, 10000, 10000 })
    product.r = product.r .. ";" .. table.concat({ "D" .. B(math.floor(NOW_MINUTES / DAY) - 3), B(1), B(1), B(16000), B(16000), B(5),
        "", "", "", "" }, ",")
    product.d = table.concat({ Record(3 * DAY + 60, 10000), Record(3 * DAY, 9000), Record(3 * DAY - 60, 9000) }, ";")
    r.items["1"], r.items["2"] = product, Flat(1000)
    local before = { FM.UsualPrice("1", FM.Now()) }
    H.eq(FM.DayPrices("1", FM.Now())[FM.UsualDay(FM.Now()) - 3], 11000, "the average of the four scans")
    Near(FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 1) }).perDay[5].sell, 11000, "and the week reads it")
    H.same(before, { 10000, 10000, nil, 7 }, "the usual price of the 7 days")
    -- a merged record of 5 scans counts 5 times, as its fold would
    local merged = Record(3 * DAY, 9000) .. ",," .. B(5)
    H.eq(FM.RecordScans(FM.Split(merged, ",")), 5, "(a record of 5 scans)")
    product.d = merged
    H.eq(FM.DayPrices("1", FM.Now())[FM.UsualDay(FM.Now()) - 3], (16000 + 5 * 9000) / 6, "one scan and five")
end)

H.test("recipe week: folding a day's records into its rollup does not move its price", function()
    local FM, r = Load()
    local records, now = {}, FM.Now()
    for i = 1, 12 do records[i] = Record(3 * DAY + 260 - i * 20, 8000 + i * 100) end
    r.items["1"] = { d = table.concat(records, ";") }
    local day = FM.UsualDay(now) - 3
    local want = FM.DayPrices("1", now)[day]
    Near(want, 8650, "the mean of the 12 scans")
    for hours = 1, 3 do
        FM.PruneDetail(r.items["1"], NOW_MINUTES - 240 + hours * 60, "1")
        Near(FM.DayPrices("1", now)[day], want, "after " .. hours .. " hours")
    end
    H.eq(r.items["1"].r ~= nil and r.items["1"].d ~= "", true, "(split between the two)")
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

-- FRV-885: one listing at 100g among a day's 24 scans makes its average 41 times the material's price
H.test("recipe week: one far dearer snapshot of a material is not its price of that day", function()
    local FM, r = Load({ Tester = { ["3"] = Craft(1, "2", 1) } })
    r.items["1"], r.items["2"] = Flat(10000), Days({ 1000, 41000, 1900, 1000, 1000, 400, 1000 })
    local week = FM.RecipeWeek({ key = "1", craft = Craft(1, "2", 1) })
    H.eq(FM.UsualPrice("2", FM.Now()), 1000, "the material's usual price")
    H.same({ week.perDay[6].cost, week.perDay[5].cost, week.perDay[2].cost }, { 2000, 1900, 400 },
        "the odd day at twice the usual price; a day it rose and a cheap one as they were")
    Near(week.share, 1, "in profit on every day")
    -- the same where a material is crafted from it, one level down
    r.items["3"] = Flat(50000)
    Near(FM.RecipeWeek({ key = "1", craft = Craft(1, "3", 1) }).perDay[6].cost, 2000, "crafted from it")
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

---------------------------------------------------------------- the Learn tab (trade/calc/Learn.lua LearnInfo)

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

---------------------------------------------------------------- the usual price of a short history (FRV-781)

H.test("usual price: the lower median of an even number of days, the days counted", function()
    local FM, r = Load()
    local function Usual(prices)
        r.items["1"] = Days(prices)
        local usual, _, _, days = FM.UsualPrice("1", FM.Now())
        return { usual, days }
    end
    H.same(Usual({ 400, 100 }), {}, "2 days: none")
    H.same(Usual({ 300, 100, 200 }), { 200, 3 }, "3 days")
    H.same(Usual({ 400, 100, 300, 200 }), { 200, 4 }, "4 days: the lower of 200 and 300")
    H.same(Usual({ 500, 400, 100, 300, 200 }), { 300, 5 }, "5 days")
    H.same(Usual({ 600, 500, 400, 100, 300, 200 }), { 300, 6 }, "6 days: the lower of 300 and 400")
    H.same(Usual({ 700, 600, 500, 400, 100, 300, 200 }), { 400, 7 }, "7 days")
    -- the Gloves of the Greatfather on 19 December 2026 (oldest first: 10g 64s 49c, 5g, 4g 69s 98c, 7g 28s)
    H.same(Usual({ 72800, 46998, 50000, 106449 }), { 50000, 4 }, "the Gloves: 5g, not 7g 28s")
    H.same({ FM.UsualFullWeek({ usualDays = 4 }), FM.UsualFullWeek({ usualDays = 7 }), FM.UsualFullWeek({}) }, { false, true, false },
        "only 7 days make a dip")
end)

---------------------------------------------------------------- the price an item is judged at (FRV-780)

H.test("judged price: the price now under its history, part of the rise over it, by its buyers", function()
    local FM = Load()
    local function Judged(now, history, buyers, units) return (FM.JudgedPrice(now, history, buyers, units)) end
    H.same({ Judged(9000, 10000, 0), Judged(10000, 10000, 0), Judged(15000, nil, 0) }, { 9000, 10000, 15000 },
        "under it, at it, and without a history: the price now")
    H.same({ Judged(15000, 10000, 30), Judged(15000, 10000, 10), Judged(15000, 10000, 5), Judged(15000, 10000, 2), Judged(15000, 10000, 1) },
        { 12500, 11750, 11000, 10500, 10000 }, "30, 10, 5, 2 and 1 bought")
    H.eq(Judged(50000, 10000, 30), 15000, "at most 150% of the history")
    H.same({ Judged(15000, 10000, 30, 3), select(2, FM.JudgedPrice(15000, 10000, 30, 3)) }, { 11750, 0.7 }, "3 units for 30 buyers: 10 each")
    H.eq((FM.JudgedPrice(300, 50, 0, 1, 100)), 100, "never under what an auction of it must ask")
end)

H.test("list price: in a risen market half way from the week to the cheapest price, whatever its buyers (FRV-783)", function()
    local FM = Load()
    H.same({ FM.RisenListPrice(9000, 10000), FM.RisenListPrice(10000, 10000), FM.RisenListPrice(15000, nil) }, { 9000, 10000, 15000 },
        "under it, at it, and without a history: the price now")
    H.same({ FM.RisenListPrice(15000, 10000), FM.RisenListPrice(50000, 10000) }, { 12500, 15000 }, "half way, at most 150% of the history")
    H.eq(FM.RisenListPrice(72982, 52252), 62617, "the Gloves: 6g 26s 17c")
    H.eq(FM.RisenListPrice(300, 50, 100), 100, "never under what an auction of it must ask")
    -- a unit never counts at more than it lists at
    for _, buyers in ipairs({ 0, 1, 5, 30, 500 }) do
        for now = 10000, 40000, 500 do
            H.eq(FM.JudgedPrice(now, 10000, buyers, 1) <= FM.RisenListPrice(now, 10000), true, buyers .. " buyers, " .. now .. " now")
        end
    end
end)

H.test("risen market: what a row counts at by the units, and the confidence its buyers bear out (FRV-784)", function()
    local FM = Load()
    local row = { sell = 11000, sellSrc = "blend", capped = 15000, history = 10000, buyers8 = 9 }
    H.same({ FM.CountAt(row, 1), FM.CountAt(row, 3), FM.CountAt(row, 10) }, { 11000, 10500, 10000 }, "9 buyers for 1, 3 and 10 units")
    H.eq(FM.CountAt({ sell = 9000, sellSrc = "ah", history = 10000 }, 10), 9000, "at or under its history: its price")
    local caps = {}
    for i, buyers in ipairs({ 0, 0.9, 1, 2.9, 3, 9.9, 10, 49, 50, 500 }) do caps[i] = FM.RisenConf(buyers) end
    H.same(caps, { 0.35, 0.35, 0.6, 0.6, 0.75, 0.75, 0.9, 0.9, 1, 1 }, "under 1, 3, 10 and 50, and from there none")
    H.eq(FM.RisenConf(nil), 0.35, "none known")
end)

H.test("judged price: it never falls when the price now rises", function()
    local FM = Load()
    for _, buyers in ipairs({ 0, 1, 2, 5, 10, 30, 500 }) do
        local before = 0
        for now = 10000, 40000, 50 do -- 100% to 400% of the history, over 125% of any usual price too
            local judged = FM.JudgedPrice(now, 10000, buyers, 1)
            H.eq(judged >= before and judged <= now and judged >= 10000, true, buyers .. " buyers, " .. now .. " now: " .. judged)
            before = judged
        end
    end
end)

-- The maintainer's case (FRV-776), 20 December 2026: the cheapest 7g 29s 83c, 1 bought in 8 hours
H.test("judged price: the Gloves of the Greatfather count at 5g 22s 52c, the Sell tab lists them at 6g 26s 17c", function()
    local FM, r = Load()
    r.items["17721"] = Days({ 42547, 72800, 46998, 50300, 106449 })
    H.eq((FM.UsualPrice("17721", FM.Now())), 50300, "usual 5g 3s")
    local today = FM.UsualDay(FM.Now())
    local prices = FM.DayPrices("17721", FM.Now())
    local history, days = FM.WeighDays(prices, 50300, today)
    H.same({ history, days }, { 52252, 5 }, "the two dear days count 6g 28s 75c, the last 3 days double")
    H.eq((FM.JudgedPrice(72982, history, 1)), 52252, "1 buyer: nothing of the rise")
    local sell, src, usual, _, from, why = FM.SellListAt("17721", { ladder = { { 72983, 1 }, { 80000, 2 } }, qty = 3 })
    H.same({ sell, src, usual, from }, { 62617, "blend", 50300, 5 }, "List at")
    H.eq((why:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")),
        "(cheapest now 7g 29s 82c, its week 5g 22s 52c from 5 days, 0 buyers in 8 hours)", "and why")
    sell, src, _, _, _, why = FM.SellListAt("17721", { ladder = { { 72983, 1 } }, qty = 2, own = 1, ownMin = 40000 })
    H.same({ sell, src, why }, { 40000, "own", nil }, "your own cheaper auction is not undercut")
    -- another seller at exactly your price is not cheaper (FRV-912), one copper under it is
    sell, src, _, _, _, why = FM.SellListAt("17721", { ladder = { { 72983, 1 } }, qty = 2, own = 1, ownMin = 72983 })
    H.same({ sell, src, why }, { 72983, "own", nil }, "nor one at the others' price, though over its last days")
    H.eq((FM.SellListAt("17721", { ladder = { { 72983, 1 } }, qty = 1 }, 72983)), 72983, "the same from a newer read of your auctions")
    sell, src = FM.SellListAt("17721", { ladder = { { 72983, 1 } }, qty = 2, own = 1, ownMin = 72984 })
    H.same({ sell, src }, { 62617, "blend" }, "another seller 1c cheaper: List at as without yours")
    sell, src, _, _, _, why = FM.SellListAt("17721", { ladder = {}, qty = 1, own = 1, ownMin = 72983 })
    H.same({ sell, src, why }, { 72983, "own", nil }, "only yours are listed: at your price")
    sell, src = FM.SellListAt("17721", { ladder = { { 45000, 1 } }, qty = 1 })
    H.same({ sell, src }, { 44999, "ah" }, "under its last days: 1c under the cheapest")
    -- too few days: no history
    H.same({ FM.WeighDays({ [today - 1] = 100, [today - 2] = 100 }, nil, today) }, { nil, 2 }, "2 days: none")
    H.eq((FM.WeighDays({ [today - 1] = 100, [today - 2] = 100, [today - 5] = 400 }, 100, today)), 105, "400 counts 125, half as much")
end)

H.test("judged price: an item nobody lists is judged at its last price, and the words do not call it listed", function()
    local FM, r = Load()
    r.items["1"] = Days({ 42547, 72800, 46998, 50300, 106449 })
    local sell, src, _, _, _, why = FM.SellListAt("1", nil)
    H.same({ sell, src, why }, { 42547, "last", nil }, "the last price, under its last days")
    r.items["2"] = Days({ 72983, 42547, 72800, 46998, 50300 })
    sell, src, _, _, _, why = FM.SellListAt("2", nil)
    H.same({ sell, src }, { 63610, "blend" }, "over them")
    H.eq((why:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")),
        "(last seen at 7g 29s 83c, none listed now, its week 5g 42s 37c from 5 days, 0 buyers in 8 hours)", "and why")
end)

-- The belt's records of 5 days, 4 hours apart at 21s, with `rise` = { [scans ago] = { price, units bought } } for the newest
local function BeltRecords(rise)
    local list = {}
    for i = 29, 0, -1 do
        local f, at = {}, rise[i] or { 2100, 40 }
        for k = 1, 22 do f[k] = "" end
        f[1], f[2], f[3], f[7], f[9] = "r" .. B(NOW_MINUTES - i * 240), B(at[1]), B(60), B(at[1]), B(240)
        f[10], f[11], f[12], f[22] = B(at[2]), B(3), B(at[2] * at[1]), B(at[2])
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A pass with the belt listed at `price`
local function BeltRow(price, rise, scans)
    local FM, env = M.Load()
    local r = FM.R()
    r.items[M.BELT].d = BeltRecords(rise)
    r.last.fp[M.BELT] = F.Fingerprint({ owner = "x1", count = 30, buyout = price * 30, band = 3 })
    if scans then r.scans = scans end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    for _, row in ipairs(FM.trade.crafts) do
        if row.key == M.BELT and not (row.craft and row.craft.other) then return row, FM, env end
    end
end

H.test("judged price: a craft row of the pass keeps the price now, its history and why", function()
    -- 60 bought in the last 8 hours (the scans now and 4 hours ago)
    local row = BeltRow(3000, { [0] = { 3000, 30 }, [1] = { 3000, 30 }, [2] = { 2100, 500 } })
    H.same({ row.sell, row.sellSrc, row.capped, row.history, row.usual, row.usualDays, row.buyers8 },
        { 2550, "blend", 2999, 2100, 2100, row.usualDays, 60 }, "half way from 21s to 29s 99c")
    H.eq(row.usualDays >= 3 and row.usualDays < 7, true, "from the days of its records")
    Near(row.profit, 2550 * 0.95 - row.cost, "Profit at the judged price")
    H.eq(row.listAt, 2550, "listed at what it counts at")
    -- 2 bought: a fifth of the half; its list price stays (FRV-783)
    row = BeltRow(3000, { [0] = { 3000, 1 }, [1] = { 3000, 1 } })
    H.same({ row.sell, row.buyers8, row.listAt }, { 2190, 2, 2550 }, "2 bought")
    -- just over 125% of the usual price it was 21s until 1.206, just under it the price now
    local under = BeltRow(2620, { [0] = { 2620, 10 }, [1] = { 2620, 0 } }).sell
    local over = BeltRow(2640, { [0] = { 2640, 10 }, [1] = { 2640, 0 } }).sell
    H.eq(over >= under and under > 2100, true, "no fall at 125%: " .. under .. ", " .. over)
    -- under its last days: the price now, nothing kept
    row = BeltRow(2000, { [0] = { 2000, 40 } })
    H.same({ row.sell, row.sellSrc, row.capped, row.history, row.listAt }, { 1999, "ah", nil, 2100, nil }, "19s 99c")
end)

H.test("judged price: an older scan the pass estimates is judged by the buyers of its own 8 hours", function()
    local stamp = "r" .. B(NOW_MINUTES - 240)
    -- 4 hours ago: 30s, 5 bought then and none 4 hours before; since then 500
    local _, FM = BeltRow(2000, { [0] = { 2000, 500 }, [1] = { 3000, 5 }, [2] = { 2100, 0 } }, { stamp .. ",fm" })
    local line
    for _, entry in ipairs(FM.R().track.h) do
        if entry:find("^" .. B(NOW_MINUTES - 240) .. "|~|") then line = entry end
    end
    H.eq(line ~= nil, true, "a line for the older scan")
    local sell = FM.Dec(line:match("[|;]" .. M.BELT .. ":[^:]*:([^:]*):"))
    H.eq(sell, 2280, "21s + 0.5 x 0.4 x (29s 99c - 21s)")
end)

-- FRV-750: the words of a week in profit on less than 80% of its weighted days, the percent never rounded up to the 80
H.test("recipe week: a short week says on how much of it the recipe is in profit", function()
    local FM = Load()
    H.eq(FM.WeekShort(nil), nil, "no week")
    H.eq(FM.WeekShort({ share = 1 }), nil, "all of it")
    H.eq(FM.WeekShort({ share = 0.8 }), nil, "80%")
    H.eq(FM.WeekShort({ share = 0.7999 }), "in profit on only 79% of the last week", "just under")
    H.eq(FM.WeekShort({ share = 0.57 }), "in profit on only 57% of the last week", "57%")
    H.eq(FM.WeekShort({ share = 0 }), "in profit on only 0% of the last week", "never")
end)
