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
-- The same weights give an item's history, the weighted week of its price alone (FM.WeighDays), and with it the one price
-- everything that lists an item is judged at (FRV-780, measured in FRV-776): FM.JudgedPrice, for the craft rows
-- (trade/Calc.lua JudgeSell), the Sell tab (FM.SellListAt) and one "of the ..." variant (trade/Variants.lua)
--
-- The constants of the rule; SHARE: the part of the weighted days a good recipe earns on (Learn's Profitable,
-- FM.LearnPays; in Picks a recipe to learn under it is no pick, a learned craft counts with CONF, and a pick that earns
-- only once its price is back needs it: FRV-748, FRV-750)
FM.WEEK = {
    DAYS = 7, -- the days before today it reads: at most the 7 of FM.DayPrices
    RECENT_DAYS = 3, -- the newest of them weigh RECENT, the others OLDER
    RECENT = 100,
    OLDER = 50,
    MIN_DAYS = 3, -- fewer days that count: no week
    SHARE = 0.8,
    CONF = 0.85, -- Picks' confidence in a learned craft in profit on less than SHARE (FRV-750, measured in FRV-724: 18%
    -- of such recipe-days sold under cost, 3% of the others)
    DAY_CLIP = 1.25, -- the product's price of a day: at most this much of its usual price,
    DAY_FLOOR = 0.5, -- and at least this much
    -- the price now over the history (FM.JudgedPrice)
    NOW = 0.5, -- how much of the rise counts with buyers enough: the price now then weighs 50%, the last 3 days 30%,
    -- the 4 before 20%
    CAP = 1.5, -- at most this much of the history, whatever is asked now
    GUARD = { { 30, 1 }, { 10, 0.7 }, { 5, 0.4 }, { 2, 0.2 } }, -- { the buyers of the last 8 hours per unit judged
    -- (FM.Buyers' last8), at least; the part of NOW that counts }; with fewer none of the rise
    CORNERED = 1.25, -- listings now over this much of the usual price: Picks trusts the pick less ("maybe cornered")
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

-- A day's price held within DAY_FLOOR to DAY_CLIP of the usual price (none known: as it is)
local function Clipped(price, usual)
    if not usual then return price end
    return math_max(usual * WEEK.DAY_FLOOR, math_min(usual * WEEK.DAY_CLIP, price))
end

local function DayWeight(day, today)
    return day >= today - WEEK.RECENT_DAYS and WEEK.RECENT or WEEK.OLDER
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
            local d = { day = day, sell = Clipped(price, usual), cost = materials / yield, weight = DayWeight(day, cache.today) }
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

-- Why a week is under SHARE, "in profit on only 57% of the last week" (rounded down, so 79.6% never reads as the 80% it
-- misses); nil for a week that has it, or without a week
function FM.WeekShort(week)
    if not week or week.share >= WEEK.SHARE then return nil end
    return string_format("in profit on only %d%% of the last week", math_floor(week.share * 100 + 1e-9))
end

-- "In profit on 6 of 7 days (weighted 86%)": the days that count, and their share by weight
function FM.WeekShareText(week)
    local won = 0
    for _, d in ipairs(week.perDay) do
        if d.profit > 0 then won = won + 1 end
    end
    return string_format("In profit on %d of %d days (weighted %d%%)", won, week.days, math_floor(week.share * 100 + 0.5))
end

---------------------------------------------------------------- the price an item is judged at (FRV-780)

-- An item's history: the weighted average of its prices on the days before today ({ [FM.UsualDay] = copper }), each held
-- to its usual price as in the week above. Every day with a price counts, also one on which a material has none. Second
-- value on how many days; nil with fewer than FM.WEEK.MIN_DAYS
function FM.WeighDays(prices, usual, today)
    local weights, sum, days = 0, 0, 0
    for day = today - WEEK.DAYS, today - 1 do
        local price = prices[day]
        if price then
            local weight = DayWeight(day, today)
            weights, sum, days = weights + weight, sum + weight * Clipped(price, usual), days + 1
        end
    end
    if days < WEEK.MIN_DAYS then return nil, days end
    return math_floor(sum / weights + 0.5), days
end

-- The price an item is judged at: the price now (1c under the cheapest listing of others) while it is not over the
-- item's history, or without one. Over it the rise counts in part, as far as somebody buys at it (a listing at 40g that
-- nobody takes is no price): history + NOW x guard x (now - history), at most CAP x history. buyers = the units bought
-- in the last 8 hours, units = how many are judged (1 outside a pick), floor = the least an auction of it may ask.
-- It never falls when the price now rises. Second value the guard, nil when the price now counts
function FM.JudgedPrice(now, history, buyers, units, floor)
    if not history or now <= history then return now, nil end
    local perUnit, guard = (buyers or 0) / math_max(1, units or 1), 0
    for _, step in ipairs(WEEK.GUARD) do
        if perUnit >= step[1] - 1e-9 then
            guard = step[2]
            break
        end
    end
    local judged = math_min(history + WEEK.NOW * guard * (now - history), WEEK.CAP * history)
    return math_min(now, math_max(floor or 1, math_floor(judged + 0.5))), guard
end

-- Why an item counts under its price now, for the tooltips: "its average of the last 7 days (cheapest now 7g 29s, 1
-- bought in 8h)", "between its average of the last 7 days, 1g, and the cheapest now, 1g 50s (30 bought in 8h)"; days =
-- how many of them have a price ("its average of 5 of the last 7 days"); unlisted = nobody lists it, now is the last
-- price seen ("last seen at 7g 29s, none listed now")
function FM.JudgedText(judged, now, history, buyers, days, unlisted)
    local M = FM.MoneyShort or FM.FormatMoney -- as the tooltips write the price it counts at (ui/table/Base.lua)
    local average = "its average of " .. (days and days < WEEK.DAYS and days .. " of " or "") .. "the last " .. WEEK.DAYS .. " days"
    local bought = FM.FormatCount(math_floor((buyers or 0) + 0.5)) .. " bought in 8h"
    if judged <= history then
        return string_format(unlisted and "%s (last seen at %s, none listed now, %s)" or "%s (cheapest now %s, %s)", average, M(now), bought)
    end
    return string_format(unlisted and "between %s, %s, and the last price seen, %s (none listed now, %s)"
        or "between %s, %s, and the cheapest now, %s (%s)", average, M(history), M(now), bought)
end
