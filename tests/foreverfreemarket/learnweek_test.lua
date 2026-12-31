-- ForeverFreeMarket: the Learn tab on the weighted week (FRV-749) and at your own pace (FRV-752): FM.LearnProfit and its
-- readers, FM.OwnPace (trade/calc/Learn.lua), Learn's columns (ui/table/Columns.lua), Profitable (ui/table/Rows.lua) and the
-- row tooltip (ui/RowTips.lua).
-- Rules:
--   * a Learn row with a week (row.week, FM.RecipeWeek) shows its profit in Pays back, PPD, PPG, "Adds per day" and the
--     tooltip; one without a week the price now. row.profit, row.p1g and row.payback stay the price now (Craft, Picks)
--   * the tooltip has the price now beside the week, and says when it is 5% or more under the week's listed price: up to
--     30% "make now, list later", beyond "it may have fallen for good"; Craft's tooltip of the same row stays as it was
--   * Profitable: a PPG of at least 1c by the shown numbers, and a week in profit on 80% of its weighted days
--   * the week's price is what buyers paid (FRV-1291, tests/fixtures/week_paid_cases.txt, shared with tools/fm_analyze.py):
--     a day at the lower of its listing and its sales' average, a day without a sale at the week's; sales over 1.3 x the
--     week's median sale left out, those under it by as much held there; under 5 sold in the 7 days the listings alone.
--     FM.ListedWeek stays on the listings (Picks' wait for a price to come back)
--   * your own pace: of the gear you craft and posted 3+ times in 14 days, the units you sold over those the rule counts
--     (0.375 x buyers a day) from each one's first post to now; nil under 5 such items or 50 units; 0.1 to 1; the days of
--     Pays back and "Adds per day" follow it, the crafts do not

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RepRouteData.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE, "ui/RowTips.lua" }
local B = F.Base36
local NOW_MINUTES = 400000

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.InitializeSavedData()
    FM.Owned = function() return 0 end
    FM.InMail = function() return 0 end
    FM.LegacyRankNow = function() return 0 end
    FM.LegacyRankAt = function() return nil end
    FM.LatestRecord = function() return nil end
    env.buyers = 4
    FM.Buyers = function() return { perDay = env.buyers } end
    return FM, env
end

-- A week of 7 days, the first `losing` of them without a profit
local function Week(sell, cost, losing, share)
    local w = { sell = sell, cost = cost, profit = sell * 0.95 - cost, share = share or 1, days = 7, perDay = {} }
    for i = 1, 7 do w.perDay[i] = { day = i, sell = sell, cost = cost, profit = i <= (losing or 0) and -1 or 1, weight = 100 } end
    return w
end

-- The Black Dragonscale Helm of 2026-12-17 (FRV-724): 85.99g on the AH that hour for 86.74g of materials, 106.45g and
-- 91.05g on its week, the pattern 7.01g
local function Helm(week)
    local routes = { { kind = "trainer", req = 0, price = 70100, where = "Nowhere" } }
    local row = { key = "15051", learned = false, route = routes[1], learnCost = 70100,
        craft = { learned = false, prof = "lw", makes = 1, castTime = 3, recipe = "Black Dragonscale Helm", learn = routes,
            learnAll = routes, reagents = {} },
        parts = {}, cost = 867400, sell = 859900, net = 816905, profit = -50495, p1g = -582, qty = 3 }
    row.week = week
    return row
end

local function Recorder()
    local t = { lines = {} }
    function t:AddLine(text) self.lines[#self.lines + 1] = Plain(text) end
    function t:Find(text)
        for _, line in ipairs(self.lines) do
            if line:find(text, 1, true) then return line end
        end
        return nil
    end
    return t
end

local function Tip(FM, row, tabId)
    local tt = Recorder()
    FM.TipCraft(tt, row, tabId)
    return tt
end

local function Column(FM, title)
    for _, col in ipairs(FM.TableUI.LEARN_COLUMNS) do
        if col.title == title then return col end
    end
end

H.test("learn week: the helm pays back with its first craft on its week, never at the price now", function()
    local FM = Load()
    FM.CraftRowSeconds = function() return 36 end
    local row, hour = Helm(Week(1064500, 910500)), Helm()
    local weekProfit = 1064500 * 0.95 - 910500
    H.same({ (FM.LearnProfit(row)), (FM.LearnProfit(hour)) }, { weekProfit, -50495 }, "the week's profit, else the price now")
    H.same({ row.profit, row.p1g, row.payback }, { -50495, -582, nil }, "the row's own numbers stay the price now (Craft, Picks)")
    H.eq(FM.LearnPayback(row), 70100 / weekProfit, "under one craft")
    H.eq(Plain(FM.TablePaybackCell(hour)), "never", "without a week: never")
    FM.LearnRoute(row, { Get = function() end }, NOW_MINUTES)
    H.eq(Plain(FM.TablePaybackCell(row)), "1 craft (1 d)", "Pays back")
    H.eq(row.paybackDays, 1 / (0.375 * 4), "the days of the payback shown")
    local p1g = weekProfit / 910500 * 10000
    H.same({ Column(FM, "PPG").sort(row), Column(FM, "PPG").sort(hour) }, { p1g, -582 }, "PPG sorts by what it shows")
    H.eq(Plain(Column(FM, "PPG").text(row)), Plain(FM.P1gText(p1g)), "PPG")
    -- 4 buyers a day: 1.5 crafts of 36 s; the loss of the one without a week counts without the time (FRV-1144)
    hour.buyersDay = 4
    local perDay = weekProfit * 1.5 / (1 + 1.5 * 36 / 3600)
    H.same({ Column(FM, "PPD").sort(row), Column(FM, "PPD").sort(hour) }, { perDay, -50495 * 1.5 }, "PPD too")
    H.eq(Plain(Column(FM, "PPD").text(row)), Plain(FM.P1gText(perDay)), "PPD's cell")
    H.same({ Column(FM, "Pays back").sort(row), Column(FM, "Pays back").sort(hour) }, { 70100 / weekProfit, nil }, "Pays back too")
    -- two units a craft: the week is per piece, the payback per craft
    row.craft.makes = 2
    H.eq((FM.LearnProfit(row)), weekProfit * FM.CraftYield(row.craft), "per craft at its yield")
end)

H.test("learn week: Profitable follows the week and its 80%", function()
    local FM = Load()
    local good, few, losing, hour = Helm(Week(1064500, 910500)), Helm(Week(1064500, 910500, 4, 0.79)),
        Helm(Week(859900, 867400)), Helm()
    local edge = Helm(Week(1064500, 910500, 1, 0.8))
    losing.profit, losing.p1g = 5000, 60 -- earns this hour, not on its week
    H.same({ FM.LearnPays(good), FM.LearnPays(few), FM.LearnPays(edge), FM.LearnPays(losing), FM.LearnPays(hour) },
        { true, false, true, false, false }, "in profit on the week; under 80%; at 80%; a losing week; no week and a loss now")
    hour.profit, hour.p1g = 5000, 60
    H.eq(FM.LearnPays(hour), true, "no week: the price now")
    good.key, few.key, losing.key, hour.key = "701", "702", "703", "704"
    FM.trade = { learn = { good, few, losing, hour }, crafts = {} }
    local function Keys()
        local out = {}
        for i, row in ipairs(FM.TableRowsOf("learn", "")) do out[i] = row.key end
        table.sort(out)
        return table.concat(out, ",")
    end
    FM.FilterSet("learn").learnProfitable = true
    H.eq(Keys(), "701,704", "the list")
    FM.FilterSet("learn").learnProfitable = false
    H.eq(Keys(), "701,702,703,704", "unchecked: all")
end)

H.test("learn week: the tooltip has the week and the price now; Craft's stays at the price now", function()
    local FM = Load()
    local M = function(c) return Plain(FM.P1gText(c)) end
    local row = Helm(Week(1064500, 910500))
    local tt = Tip(FM, row, "learn")
    H.eq(tt:Find("Profit:"), "Profit:  " .. M(1064500 * 0.95 - 910500) .. " (last 7 days) · now " .. M(-50495), "both profits")
    H.eq(tt:Find("Price now is"), "Price now is 19% under the week's listings: make now, list later", "a low hour")
    H.eq(tt:Find("PPD:"), "PPD:  ? (its buyers are not known yet)", "PPD with why it is not known (FRV-1144)")
    row.buyersDay, FM.CraftRowSeconds = 4, function() return 36 end
    tt = Tip(FM, row, "learn")
    H.eq(tt:Find("PPD:"), "PPD:  " .. M((1064500 * 0.95 - 910500) * 1.5 / 1.015) .. " (last 7 days) · now " .. M(-50495 * 1.5)
        .. "  2 a day, 54 s of crafting", "the week's PPD as the column's, the one now beside it")
    H.eq(tt:Find("Cheapest:"):find("pays back after 1 crafts", 1, true) ~= nil, true, "the week's payback")
    tt = Tip(FM, row, "latest")
    H.eq(tt:Find("Profit:"), "Profit:  " .. M(-50495), "Craft: the price now alone")
    H.same({ tt:Find("Price now is"), tt:Find("pays back"), tt:Find("Adds per day") }, {}, "and nothing of the week")
    tt = Tip(FM, Helm(), "learn")
    H.eq(tt:Find("Profit:"), "Profit:  " .. M(-50495), "no week: as before")
    row.sell = 660000
    H.eq(Tip(FM, row, "learn"):Find("Price now is"), "Price now is 38% under the week's listings: it may have fallen for good", "under 70%")
    row.sell = 1064500 * 0.7
    H.eq(Tip(FM, row, "learn"):Find("Price now is"), "Price now is 30% under the week's listings: make now, list later", "at 70%: still a low hour")
    row.sell = 1064500 * 0.96
    H.eq(Tip(FM, row, "learn"):Find("Price now is"), nil, "4% under: nothing to say")
    -- what buyers paid does not move that line: the price now is a listing (FRV-1291)
    row.sell, row.week = 600000, Week(780000, 610000)
    row.week.paid, row.week.sold, row.week.listed = true, 23, 900000
    H.eq(Tip(FM, row, "learn"):Find("Price now is"),
        "Price now is 33% under the week's listings: it may have fallen for good", "a third under the listings, 23% under the paid price")
    row.sell = 840000
    H.eq(Tip(FM, row, "learn"):Find("Price now is"),
        "Price now is 7% under the week's listings: make now, list later", "under the listings, over the paid price")
    row.week = Week(1064500, 910500, 4, 0.43)
    H.eq(Tip(FM, row, "learn"):Find("In profit on"),
        "In profit on 3 of 7 days (weighted 43%): under 80%, not counted as profitable", "its share")
end)

H.test("learn pace: the days and Adds per day at your own pace, the crafts as they are", function()
    local FM = Load()
    local M = function(c) return Plain(FM.MoneyShort(c)) end
    local row = Helm(Week(1064500, 910500))
    row.learnCost = 500000 -- 5 crafts
    FM.LearnRoute(row, { Get = function() end }, NOW_MINUTES)
    local always = (1064500 * 0.95 - 910500) * 0.375 * 4
    H.eq(row.paybackDays, 5 / (0.375 * 4), "no factor: the rule")
    H.eq(Plain(FM.TablePaybackCell(row)), "5 crafts (4 d)", "its cell")
    H.same({ FM.LearnPerDay(row) }, { always, always }, "a day, if always listed")
    H.eq(Tip(FM, row, "learn"):Find("Adds per day"), "Adds per day:  " .. M(always) .. " if always listed", "the tooltip says so")
    row.ownPace = 0.38
    FM.LearnRoute(row, { Get = function() end }, NOW_MINUTES)
    H.eq(row.paybackDays, 5 / (0.375 * 4 * 0.38), "a factor: longer")
    H.eq(Plain(FM.TablePaybackCell(row)), "5 crafts (9 d)", "the crafts stay")
    H.same({ FM.LearnPerDay(row) }, { always * 0.38, always }, "both")
    H.eq(Tip(FM, row, "learn"):Find("Adds per day"), "Adds per day:  " .. M(always * 0.38) .. " at your pace (38% of always listed: "
        .. M(always) .. ")", "both in the tooltip")
    row.buyersDay = nil
    H.eq(Tip(FM, row, "learn"):Find("Adds per day"), nil, "no buyers known: no line")
end)

---------------------------------------------------------------- what buyers paid (FRV-1291)

-- An item listed at listed[n] n days ago (false: not) with sales = { { days ago, units, copper a unit }, ... }: 1 and 2 days
-- ago in the scans' records, one per sale, before that in the daily rollups
local function Sold(listed, sales)
    local rolls, records = {}, {}
    for ago = 7, 1, -1 do
        local price, mine, n, value = listed[ago], {}, 0, 0
        for _, s in ipairs(sales) do
            if s[1] == ago then
                mine[#mine + 1] = s
                n, value = n + s[2], value + s[2] * s[3]
            end
        end
        if ago > 2 then
            rolls[#rolls + 1] = table.concat({ "D" .. B(math.floor(NOW_MINUTES / 1440) - ago), B(4), B(price and 4 or 0),
                B(price or 0), B((price or 0) * 4), B(40), n > 0 and B(n) or "", n > 0 and B(value) or "", "", "" }, ",")
        else
            for i = 1, math.max(1, #mine) do
                local f = {}
                for k = 1, 21 do f[k] = "" end
                f[1], f[2], f[3] = "r" .. B(NOW_MINUTES - ago * 1440 - 60 + i * 5), price and B(price) or "", B(5)
                if mine[i] then f[10], f[11], f[12] = B(mine[i][2]), B(1), B(mine[i][2] * mine[i][3]) end
                records[#records + 1] = table.concat(f, ",")
            end
        end
    end
    return { r = table.concat(rolls, ";"), d = table.concat(records, ";") }
end

local function Flat(price) return { price, price, price, price, price, price, price } end

-- The week of item 1, made of one of item 2 (listed at cost), as a pass reads it now
local function PaidWeek(FM, listed, sales, cost)
    local r = FM.R()
    r.items["1"], r.items["2"] = Sold(listed, sales), Sold(Flat(cost or 100), {})
    FM.sources = { me = "Tester", byKey = {}, byChar = { Tester = {} }, vendors = {}, crafts = {} }
    FM.ResetWeeks(FM.Now())
    local row = { key = "1", craft = { learned = false, makes = 1, reagents = { { key = "2", n = 1 } } } }
    return FM.RecipeWeek(row), row
end

-- { name, listed, sales, units, counted (nil: none), sell } of each case of the shared fixture
local function PaidCases()
    local out = {}
    local function Days(text)
        local list, ago = {}, 0
        for price in text:gmatch("[^,]+") do
            ago = ago + 1
            list[ago] = tonumber(price) or false
        end
        return list
    end
    for line in io.lines("tests/fixtures/week_paid_cases.txt") do
        local name = line:match("^case%s+(%S+)")
        if name then
            local case = { name = name, sales = {} }
            local got = {}
            for k, v in line:gmatch("(%w+)=(%S+)") do got[k] = v end
            for ago, n, unit in got.sales:gmatch("(%d+):(%d+)@(%d+)") do
                case.sales[#case.sales + 1] = { tonumber(ago), tonumber(n), tonumber(unit) }
            end
            case.listed, case.units, case.sell = Days(got.listed), tonumber(got.units), tonumber(got.sell)
            case.counted = got.counted ~= "none" and Days(got.counted) or nil
            out[#out + 1] = case
        end
    end
    return out
end

local function Near(got, want, what)
    H.eq(type(got) == "number" and math.abs(got - want) < 1e-5, true, what .. ": " .. tostring(got) .. " for " .. tostring(want))
end

H.test("learn week: what buyers paid, the cases shared with tools/fm_analyze.py (FRV-1291)", function()
    local FM = Load()
    local cases = PaidCases()
    H.eq(#cases >= 13, true, "the cases are read")
    for _, c in ipairs(cases) do
        local week, row = PaidWeek(FM, c.listed, c.sales)
        H.same({ week.sold, week.paid }, { c.units, c.counted ~= nil }, c.name .. ": the units sold, and whether they count")
        for _, d in ipairs(week.perDay) do
            local ago = FM.UsualDay(FM.Now()) - d.day
            Near(d.sell, (c.counted or c.listed)[ago], c.name .. ", " .. ago .. " days ago")
        end
        Near(week.sell, c.sell, c.name .. ": the week")
        local listed = FM.ListedWeek(row)
        H.same({ listed.sell, listed.cost, listed.paid }, { week.listed, week.cost, false }, c.name .. ": the week of the listings alone")
    end
end)

H.test("learn week: one odd sale moves the week by a quarter at most, too few sales not at all (FRV-1291)", function()
    local FM = Load()
    local sales = { { 1, 1, 1000 }, { 2, 1, 1000 }, { 4, 1, 1000 }, { 6, 2, 1000 } }
    H.eq(PaidWeek(FM, Flat(1100), sales).sell, 1000, "five sales at 1000")
    for _, odd in ipairs({ 1, 100, 700, 1290, 1310, 90000 }) do
        for ago = 1, 7 do
            local with = { { ago, 1, odd } }
            for i, s in ipairs(sales) do with[i + 1] = s end
            local sell = PaidWeek(FM, Flat(1100), with).sell
            H.eq(sell >= 750 and sell <= 1100, true, "one at " .. odd .. ", " .. ago .. " days ago: " .. sell)
        end
    end
    local week = PaidWeek(FM, Flat(1100), { { 1, 4, 1 } })
    H.same({ week.sell, week.paid, week.sold }, { 1100, false, 4 }, "4 sales: the listed price")
end)

H.test("learn week: a day's sales folding into its rollup do not move the week (FRV-1291)", function()
    local FM = Load()
    local records = {}
    for i = 1, 12 do
        local f = {}
        for k = 1, 21 do f[k] = "" end
        f[1], f[2], f[3], f[9] = "r" .. B(NOW_MINUTES - 3 * 1440 - 260 + i * 20), B(1000), B(5), B(20)
        f[10], f[11], f[12] = B(1), B(1), B(700 + i * 10)
        records[i] = table.concat(f, ",")
    end
    PaidWeek(FM, Flat(1000), {})
    local item, now = FM.R().items["1"], FM.Now()
    item.d = table.concat(records, ";") .. ";" .. item.d
    -- (without the rollup of that day the fixture wrote)
    local rolls = {}
    for roll in item.r:gmatch("[^;]+") do
        if roll:match("^D([^,]*)") ~= B(math.floor(NOW_MINUTES / 1440) - 3) then rolls[#rolls + 1] = roll end
    end
    item.r = table.concat(rolls, ";")
    local want = FM.DaySales("1", now)
    H.same(want, { FM.UsualDay(now) - 3, 12, 12 * 700 + 780 }, "the day's sales as one sum")
    for hours = 1, 3 do
        FM.PruneDetail(item, NOW_MINUTES - 240 + hours * 60, "1")
        H.same(FM.DaySales("1", now), want, "after " .. hours .. " hours")
    end
    H.eq(item.r:find("D" .. B(math.floor(NOW_MINUTES / 1440) - 3), 1, true) ~= nil, true, "(folded)")
end)

H.test("learn week: a recipe that pays at the listings and not at what buyers paid is not Profitable (FRV-1291)", function()
    local FM = Load()
    local function Row(sales)
        local week, row = PaidWeek(FM, Flat(1000), sales, 900)
        row.week, row.profit, row.p1g = week, 40, 444
        return row
    end
    H.eq(FM.LearnPays(Row({})), true, "nothing sold: 950 for 900 of materials")
    local row = Row({ { 1, 3, 800 }, { 5, 3, 800 } })
    H.same({ FM.LearnPays(row), row.week.share, FM.ListedWeek(row).share }, { false, 0, 1 }, "buyers paid 800")
    -- far under the listings a day still counts at half the usual price at least
    H.eq(PaidWeek(FM, Flat(1000), { { 1, 6, 300 } }).sell, 500, "held at 50% of the usual price")
end)

---------------------------------------------------------------- FM.OwnPace

-- An 8h post of n single auctions at 1g and its sold ones' mails, `days` days before now
local function Post(FM, key, days, n, sold, kind)
    local r, t = FM.R(), NOW_MINUTES - math.floor(days * 1440)
    r.posts[#r.posts + 1] = table.concat({ B(t), "Tester", key, B(n), B(10000), "2", kind or "i", "" }, ",")
    for i = 1, sold do
        r.invoices[#r.invoices + 1] = table.concat({ B(t + i), "Tester", "seller", FM.GetName(key), "", B(1), B(10000), B(1),
            "0", "0", B(t + i + 60) }, ",")
    end
end

local KEYS = { "801", "802", "803", "804", "805" }
-- Each key posted `posts` times, the first 10 days ago, `sold` of 20 sold each time
local function Posts(FM, keys, posts, sold)
    for _, key in ipairs(keys) do
        FM.R().names[key] = "Gear " .. key
        for i = 1, posts do Post(FM, key, 10 - (i - 1) * 2, 20, sold) end
    end
end
local function Crafted(...)
    local out = {}
    for _, keys in ipairs({ ... }) do
        for _, key in ipairs(keys) do out[key] = true end
    end
    return out
end

H.test("own pace: the units sold over the rule's, from each item's first post to now", function()
    local FM, env = Load()
    env.buyers = 16 -- the rule: 6 a day, 60 in the 10 days
    Posts(FM, KEYS, 3, 8) -- 24 sold of each
    local pace, of = FM.OwnPace(Crafted(KEYS), NOW_MINUTES)
    H.same({ of.items, of.sold, of.rule }, { 5, 120, 300 }, "5 items, 120 of 300")
    H.eq(pace, 0.4, "40%")
    -- an item posted twice, one you craft no recipe of and one whose buyers are not known count for nothing
    Posts(FM, { "806" }, 2, 20)
    Posts(FM, { "807" }, 3, 20)
    H.eq((FM.OwnPace(Crafted(KEYS, { "806" }), NOW_MINUTES)), 0.4, "two posts; no recipe")
    -- a stacking product (a commodity post) neither
    FM.R().names["808"] = "Potion"
    for i = 1, 3 do Post(FM, "808", i, 20, 0, "c") end
    H.eq((FM.OwnPace(Crafted(KEYS, { "808" }), NOW_MINUTES)), 0.4, "a commodity")
    H.eq(next(FM.R().batches or {}), nil, "it records nothing")
    env.buyers = nil
    H.eq((FM.OwnPace(Crafted(KEYS), NOW_MINUTES)), nil, "no buyers known")
end)

H.test("own pace: older posts are out of the window; under 5 items or 50 units nothing; 10% to 100%", function()
    local FM, env = Load()
    env.buyers = 16
    Posts(FM, KEYS, 3, 3)
    for _, key in ipairs(KEYS) do Post(FM, key, 20, 20, 20) end
    local pace, of = FM.OwnPace(Crafted(KEYS), NOW_MINUTES)
    H.same({ pace, of.sold }, { nil, 45 }, "45 units in the 14 days: too few")
    H.eq((FM.OwnPace(Crafted({ "801", "802", "803", "804" }), NOW_MINUTES)), nil, "4 items: too few")
    FM, env = Load()
    Posts(FM, KEYS, 3, 8)
    env.buyers = 1000
    H.eq((FM.OwnPace(Crafted(KEYS), NOW_MINUTES)), 0.1, "at least 10%")
    env.buyers = 2
    H.eq((FM.OwnPace(Crafted(KEYS), NOW_MINUTES)), 1, "at most 100%")
end)
