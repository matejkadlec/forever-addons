local _, FM = ...

-- The weighted week of a recipe (FRV-746, designed in FRV-724): what one piece of it sold for, cost and earned on each
-- of the 7 local days before today (the days FM.UsualPrice reads), the newest days weighing more. This hour's price says
-- what a craft earns now; the week says whether it earns at all, which is what a recipe to learn is bought for.
--
--   the product on a day    the lower of what its buyers paid that day (on a day without a sale: over the whole week;
--                           FM.PaidPrices, FRV-1291: the cheapest listing of a night nobody buys in is no price) and that
--                           day's average cheapest listing (its daily rollup; a day without one: the average of its scans'
--                           cheapest prices), held within DAY_FLOOR to DAY_CLIP of the item's usual price: a day's
--                           average is fooled by odd listings (FRV-776: gloves buyers paid 5g for, first listed at 40g).
--                           Too few sales in the week: the listing alone
--   a material on a day     the cheapest of its vendor price, its own price of that day (at most COST_CLIP of its usual
--                           price: one far dearer snapshot lifts a day's average many times over, FRV-885) and crafting it
--                           with a recipe one of your characters has learned, from materials bought that day (one level,
--                           never deeper)
--   the day                 the sale after the AH cut less the materials, per piece at the craft's average yield. A day
--                           on which the product or a material has no price does not count
--
-- The same weights give an item's history, the weighted week of its price alone (FM.WeighDays), and with it the two
-- prices of an item whose price now is over its last days (a risen market; FRV-780, measured in FRV-776): what a unit of
-- it counts at (FM.JudgedPrice: the craft rows, trade/calc/Steps.lua JudgeSell, and Picks' batches, FM.CountAt) and what to
-- list it at (FM.RisenListPrice, FRV-783: those rows). Both stay on the listings: a price now is a listing too, and
-- against what buyers paid they came out further from the next sales (measured in FRV-1291)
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
    SHARE = 0.8, -- (FRV-750, measured in FRV-724: 18% of the recipe-days in profit on less sold under cost, 3% of the others)
    DAY_CLIP = 1.25, -- the product's price of a day: at most this much of its usual price,
    DAY_FLOOR = 0.5, -- and at least this much
    COST_CLIP = 2, -- a material's price of a day: at most this much of its usual price (FRV-885: on the maintainer's data
    -- each day over it was lifted by single listings, a day up to it could be a real rise); a low one stays
    -- what buyers paid (FM.PaidPrices, measured in FRV-1291 on 17,624 recipe-days: nearer to the next 3 days' sales in
    -- every group from 5 units a week up, the most where few sell)
    PAID_MIN = 5, -- the units sold in the 7 days, at least; fewer: the listings, one odd sale would be the price
    PAID_ODD = 1.3, -- a sale over this much of the week's median sale does not count, one under the median by as much
    -- counts at that bound
    PAID_OUT = 0.4, -- ... unless more than this part of the units is over it: then the median is the odd one (a folded
    -- day's sum with one sale for 1c in it), and they count at the bound. So one odd sale moves the week by a quarter at most
    -- the price now over the history (FM.JudgedPrice, FM.RisenListPrice)
    NOW = 0.5, -- how much of the rise counts with buyers enough: the price now then weighs 50%, the last 3 days 30%,
    -- the 4 before 20%
    CAP = 1.5, -- at most this much of the history, whatever is asked now
    GUARD = { { 30, 1 }, { 10, 0.7 }, { 5, 0.4 }, { 2, 0.2 } }, -- { the buyers of the last 8 hours per unit judged
    -- (FM.Buyers' last8), at least; the part of NOW that counts }; with fewer none of the rise
    TRIES = { 3, 1 }, -- a pick into a risen market that is none at the plan's batch: the units it is judged at next (FRV-784)
}
local WEEK = FM.WEEK

local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local table_sort = table.sort
local string_format = string.format

-- What a pass has read so far: each row's week (false: none), by what buyers paid and by the listings alone, each item's
-- prices by day, what its buyers paid (Paid), its vendor price and the most a
-- day's price of it counts at as a material (false: none), the learned recipes by product, and the pass's time
local cache

-- A new pass reads everything anew, at its time (trade/calc/, where it drops its usual prices too)
function FM.ResetWeeks(now)
    cache = { now = now or FM.Now(), rows = {}, listed = {}, days = {}, paid = {}, vendor = {}, most = {} }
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

-- What an item counts at on each day, of what its buyers paid (FRV-1291). listed = { [day] = its average cheapest listing },
-- sales = { day, units, copper, ... } of the same days (FM.DaySales, nil: none). The week's median sale (by units, the
-- lower of two) says which sales are odd: one over PAID_ODD x it is left out (a dear listing taken down reads as one), one
-- under it by as much counts at that bound, and so do those over it when they are more than PAID_OUT of the units. A day
-- counts at the lower of its listing and its sales' average, a day without a sale at the lower of its listing and the
-- week's average.
-- Returns { [day] = copper } or nil with fewer than PAID_MIN units sold, and the units sold in all
function FM.PaidPrices(listed, sales)
    local list, units = {}, 0
    for i = 1, sales and #sales or 0, 3 do
        local n = sales[i + 1]
        list[#list + 1] = { day = sales[i], n = n, unit = sales[i + 2] / n }
        units = units + n
    end
    if units < WEEK.PAID_MIN then return nil, units end
    table_sort(list, function(a, b) return a.unit < b.unit end)
    local seen, median = 0, nil
    for _, s in ipairs(list) do
        seen = seen + s.n
        if seen >= units / 2 then
            median = s.unit
            break
        end
    end
    local most, over = median * WEEK.PAID_ODD, 0
    for _, s in ipairs(list) do
        if s.unit > most then over = over + s.n end
    end
    local hold = over > WEEK.PAID_OUT * units
    local sums, counts, sum, count = {}, {}, 0, 0
    for _, s in ipairs(list) do
        if hold or s.unit <= most then
            local value = s.n * math_max(math_min(s.unit, most), median / WEEK.PAID_ODD)
            sums[s.day], counts[s.day] = (sums[s.day] or 0) + value, (counts[s.day] or 0) + s.n
            sum, count = sum + value, count + s.n
        end
    end
    local prices = {}
    for day, price in pairs(listed) do
        prices[day] = math_min(price, counts[day] and sums[day] / counts[day] or sum / count)
    end
    return prices, units
end

-- The same of an item of the pass: { prices (nil: too few sales), units }
local function Paid(key)
    local paid = cache.paid[key]
    if not paid then
        paid = {}
        paid.prices, paid.units = FM.PaidPrices(DayPrices(key), FM.DaySales(key, cache.now))
        cache.paid[key] = paid
    end
    return paid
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

-- An item's price of a day as a material's, held to COST_CLIP of its usual price (none known: as it is)
local function CostDay(key, day)
    local price = DayPrices(key)[day]
    if not price then return nil end
    local most = cache.most[key]
    if most == nil then
        local usual = FM.UsualNow(key, cache.now)
        most = usual and usual * WEEK.COST_CLIP or false
        cache.most[key] = most
    end
    return most and math_min(price, most) or price
end

-- What a unit of a material costs to buy on a day: a vendor without a stock limit, or its price of that day
local function BuyUnit(key, day)
    local vendor = cache.vendor[key]
    if vendor == nil then
        vendor = FM.VendorUnit(key, false) or false
        cache.vendor[key] = vendor
    end
    return Cheaper(vendor or nil, CostDay(key, day))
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

-- paid: what its buyers paid by day (Paid), nil for the week of its listings alone
local function Week(key, craft, paid)
    local prices, yield = DayPrices(key), FM.CraftYield(craft)
    local counted = paid and paid.prices or prices
    local usual = FM.UsualNow(key, cache.now)
    local perDay = {}
    local weights, sell, cost, won, listed = 0, 0, 0, 0, 0
    for day = cache.today - WEEK.DAYS, cache.today - 1 do
        local price = prices[day]
        local materials = price and MaterialsCost(craft, day, MaterialDay)
        if materials then
            local d = { day = day, sell = Clipped(counted[day], usual), cost = materials / yield,
                weight = DayWeight(day, cache.today) }
            d.profit = d.sell * (1 - FM.TRADE.AH_CUT) - d.cost
            perDay[#perDay + 1] = d
            weights, sell, cost = weights + d.weight, sell + d.weight * d.sell, cost + d.weight * d.cost
            listed = listed + d.weight * Clipped(price, usual)
            if d.profit > 0 then won = won + d.weight end
        end
    end
    if #perDay < WEEK.MIN_DAYS then return nil end
    sell, cost = sell / weights, cost / weights
    return { sell = sell, cost = cost, profit = sell * (1 - FM.TRADE.AH_CUT) - cost, share = won / weights,
        days = #perDay, perDay = perDay, listed = listed / weights, sold = paid and paid.units,
        paid = counted ~= prices }
end

-- The weighted week of a craft row of the pass (FM.trade.crafts, FM.trade.learn and their variants), read once per pass
-- and row: { sell, cost, profit (the weighted averages of a piece, in copper; profit after the AH cut), share (the weight
-- of the days in profit over the weight of all that count), days (how many count), perDay = { { day, sell, cost, profit,
-- weight }, ... } oldest first, paid (whether sell is by what buyers paid; false: too few sales, by the listings), sold
-- (the units its buyers took in the 7 days), listed (the same average of its listings alone) }; nil with fewer than
-- FM.WEEK.MIN_DAYS days that count
function FM.RecipeWeek(row)
    local craft = type(row) == "table" and row.craft
    if type(craft) ~= "table" or type(craft.reagents) ~= "table" then return nil end
    if not cache then FM.ResetWeeks() end
    local week = cache.rows[row]
    if week == nil then
        week = Week(row.key, craft, Paid(row.key)) or false
        cache.rows[row] = week
    end
    return week or nil
end

-- The same week by the listings alone, for Picks' wait for a price to come back (FRV-748): that one asks how far a listing
-- fell under the listings before it, and was measured on them
function FM.ListedWeek(row)
    local week = FM.RecipeWeek(row)
    if not week or not week.paid then return week end
    local listed = cache.listed[row]
    if not listed then
        listed = Week(row.key, row.craft)
        cache.listed[row] = listed
    end
    return listed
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

-- history + NOW x part x (now - history), at most CAP x history and the price now, at least floor
local function Between(now, history, part, floor)
    local price = math_min(history + WEEK.NOW * part * (now - history), WEEK.CAP * history)
    return math_min(now, math_max(floor or 1, math_floor(price + 0.5)))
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
    return Between(now, history, guard, floor), guard
end

-- The price to list an item at (FRV-783): the price now while it is not over the item's history, or without one; over it
-- half way from the history to the price now, at most CAP x history, however few buy at it. The guard lowers what a unit
-- counts at, not what is asked for it: a price nobody pays yet costs a deposit, a low one the whole rise
function FM.RisenListPrice(now, history, floor)
    if not history or now <= history then return now end
    return Between(now, history, 1, floor)
end

-- What each of `units` of a craft row counts at (FRV-784): FM.JudgedPrice for that many, where the row is judged under its
-- price now (sellSrc "blend", trade/calc/Steps.lua JudgeSell: row.sell is the price for one), else the row's price
function FM.CountAt(row, units)
    if row.sellSrc ~= "blend" or not row.capped or not row.history then return row.sell end
    return (FM.JudgedPrice(row.capped, row.history, row.buyers8, units, row.floor))
end

-- "1 buyer in 8 hours", "9 buyers in 8 hours"
local function BuyersText(buyers)
    local n = math_floor((buyers or 0) + 0.5)
    return FM.FormatCount(n) .. (n == 1 and " buyer" or " buyers") .. " in 8 hours"
end

-- Where a list price over the item's last days comes from, for the tooltips, behind that price: "(cheapest now 7g 29s,
-- its week 5g 22s, 1 buyer in 8 hours)"; countAt = what a unit counts at, when that is less: "(cheapest now 7g 29s, its
-- week 5g 22s); counted at 5g 22s: 1 buyer in 8 hours". days = how many of the 7 have a price ("its week 5g 22s from 5
-- days"); unlisted = nobody lists it, now is the last price seen
function FM.RisenText(now, history, buyers, days, unlisted, countAt)
    local M = FM.MoneyShort or FM.FormatMoney -- as the tooltips write their prices (ui/table/Base.lua)
    local facts = string_format(unlisted and "last seen at %s, none listed now, its week %s%s" or "cheapest now %s, its week %s%s",
        M(now), M(history), days and days < WEEK.DAYS and string_format(" from %d days", days) or "")
    if not countAt then return string_format("(%s, %s)", facts, BuyersText(buyers)) end
    return string_format("(%s); counted at %s: %s", facts, M(countAt), BuyersText(buyers))
end
