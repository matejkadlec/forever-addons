local _, FM = ...

-- The weighted week of a recipe (FRV-746, designed in FRV-724): what one piece of it sold for, cost and earned on each
-- of the 7 local days before today (the days FM.UsualPrice reads), the newest days weighing more. This hour's price says
-- what a craft earns now; the week says whether it earns at all, which is what a recipe to learn is bought for.
--
--   the product on a day    that day's average cheapest listing (its daily rollup; a day without one: the average of its
--                           scans' cheapest prices), held within DAY_FLOOR to DAY_CLIP of the item's usual price: a day's
--                           average is fooled by odd listings (FRV-776: gloves buyers paid 5g for, first listed at 40g)
--   a material on a day     the cheapest of its vendor price, its own price of that day and crafting it with a recipe
--                           one of your characters has learned, from materials bought that day (one level, never deeper)
--   the day                 the sale after the AH cut less the materials, per piece at the craft's average yield. A day
--                           on which the product or a material has no price does not count
--
-- The constants of the rule; SHARE: the part of the weighted days a good recipe earns on (Learn's Profitable, FM.LearnPays)
FM.WEEK = {
    DAYS = 7, -- the days before today it reads: at most the 7 of FM.DayPrices
    RECENT_DAYS = 3, -- the newest of them weigh RECENT, the others OLDER
    RECENT = 100,
    OLDER = 50,
    MIN_DAYS = 3, -- fewer days that count: no week
    SHARE = 0.8,
    DAY_CLIP = 1.25, -- the product's price of a day: at most this much of its usual price,
    DAY_FLOOR = 0.5, -- and at least this much
}
local WEEK = FM.WEEK

local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

-- What a pass has read so far: each row's week (false: none), each item's prices by day and its vendor price (false:
-- none), the learned recipes by product, and the pass's time
local cache

-- A new pass reads everything anew, at its time (trade/Calc.lua, where it drops its usual prices too)
function FM.ResetWeeks(now)
    cache = { now = now or FM.Now(), rows = {}, days = {}, vendor = {} }
    cache.today = FM.UsualDay(cache.now)
end

-- The smaller of two prices, either of which may be missing
local function Cheaper(a, b)
    if not a then return b end
    if not b then return a end
    return math_min(a, b)
end

-- An item's price on each day of the week that has one: { [local day] = copper }
local function DayPrices(key)
    local days = cache.days[key]
    if not days then
        days = FM.DayPrices(key, cache.now)
        cache.days[key] = days
    end
    return days
end

-- The recipes your characters have learned, by product: { [key] = { craft, ... } }. One made by using an item is never
-- a material's (FRV-544: one use in days does not supply a batch), as in FM.MaterialUnit
local function LearnedCrafts()
    if cache.learned then return cache.learned end
    local learned = {}
    local sources = FM.Sources()
    for _, crafts in pairs(sources.byChar or { sources.byKey }) do
        for key, craft in pairs(crafts) do
            if craft.learned and not craft.useItem and type(craft.reagents) == "table" then
                learned[key] = learned[key] or {}
                learned[key][#learned[key] + 1] = craft
            end
        end
    end
    cache.learned = learned
    return learned
end

-- What a unit of a material costs to buy on a day: a vendor without a stock limit, or its price of that day
local function BuyUnit(key, day)
    local vendor = cache.vendor[key]
    if vendor == nil then
        vendor = FM.VendorUnit(key, false) or false
        cache.vendor[key] = vendor
    end
    return Cheaper(vendor or nil, DayPrices(key)[day])
end

-- What one craft's materials cost on a day, each at unit(key, day); nil when one has no price
local function MaterialsCost(craft, day, unit)
    local total = 0
    for _, g in ipairs(craft.reagents) do
        local price = unit(g.key, day)
        if not price then return nil end
        total = total + price * g.n
    end
    return total
end

-- What a unit of a material costs on a day: bought, or crafted from bought materials where that is cheaper
local function MaterialDay(key, day)
    local best = BuyUnit(key, day)
    for _, craft in ipairs(LearnedCrafts()[key] or {}) do
        local cost = MaterialsCost(craft, day, BuyUnit)
        if cost then best = Cheaper(best, cost / FM.CraftYield(craft)) end
    end
    return best
end

local function Week(key, craft)
    local prices, yield = DayPrices(key), FM.CraftYield(craft)
    local usual = FM.UsualNow(key, cache.now)
    local perDay = {}
    local weights, sell, cost, won = 0, 0, 0, 0
    for day = cache.today - WEEK.DAYS, cache.today - 1 do
        local price = prices[day]
        local materials = price and MaterialsCost(craft, day, MaterialDay)
        if materials then
            if usual then price = math_max(usual * WEEK.DAY_FLOOR, math_min(usual * WEEK.DAY_CLIP, price)) end
            local d = { day = day, sell = price, cost = materials / yield,
                weight = day >= cache.today - WEEK.RECENT_DAYS and WEEK.RECENT or WEEK.OLDER }
            d.profit = d.sell * (1 - FM.TRADE.AH_CUT) - d.cost
            perDay[#perDay + 1] = d
            weights, sell, cost = weights + d.weight, sell + d.weight * d.sell, cost + d.weight * d.cost
            if d.profit > 0 then won = won + d.weight end
        end
    end
    if #perDay < WEEK.MIN_DAYS then return nil end
    sell, cost = sell / weights, cost / weights
    return { sell = sell, cost = cost, profit = sell * (1 - FM.TRADE.AH_CUT) - cost, share = won / weights,
        days = #perDay, perDay = perDay }
end

-- The weighted week of a craft row of the pass (FM.trade.crafts, FM.trade.learn and their variants), read once per pass
-- and row: { sell, cost, profit (the weighted averages of a piece, in copper; profit after the AH cut), share (the weight
-- of the days in profit over the weight of all that count), days (how many count), perDay = { { day, sell, cost, profit,
-- weight }, ... } oldest first }; nil with fewer than FM.WEEK.MIN_DAYS days that count
function FM.RecipeWeek(row)
    local craft = type(row) == "table" and row.craft
    if type(craft) ~= "table" or type(craft.reagents) ~= "table" then return nil end
    if not cache then FM.ResetWeeks() end
    local week = cache.rows[row]
    if week == nil then
        week = Week(row.key, craft) or false
        cache.rows[row] = week
    end
    return week or nil
end

-- "In profit on 6 of 7 days (weighted 86%)": the days that count, and their share by weight
function FM.WeekShareText(week)
    local won = 0
    for _, d in ipairs(week.perDay) do
        if d.profit > 0 then won = won + 1 end
    end
    return string_format("In profit on %d of %d days (weighted %d%%)", won, week.days, math_floor(week.share * 100 + 0.5))
end
