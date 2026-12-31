local _, FM = ...

-- An item's usual price: the lows of its last days from the scans' records and the daily rollups, and what comes of them
local TC = FM.TradeCalc

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local string_sub = string.sub
local string_byte = string.byte
local string_find = string.find
local string_gmatch = string.gmatch
local string_match = string.match
local string_format = string.format
local table_sort = table.sort

---------------------------------------------------------------- usual price (flips)

local DAY0 = time({ year = 2020, month = 1, day = 1, hour = 0 }) -- local days, counted from 2020-01-01
-- The days a usual price reads (UsualPrice, FlipSignals' u7d): the 7 days before today, a price on 3 of them at least
-- (8 days until 1.139, FRV-487); in FM.FLIP too, for the Flip tab's empty text (FRV-419)
local USUAL_DAYS, USUAL_MIN_DAYS = 7, 3

local function DayOf(seconds)
    return math_floor((seconds - DAY0) / 86400)
end
-- The local day a daily rollup counts on: rollups are of UTC days
local function RollupDay(utcDay)
    return DayOf(FM.EPOCH + utcDay * 86400 + 43200)
end
-- The newest day whose scans leave the 72 hours of records before today is over (FM.PruneDetail): three days ago
local function FoldDay()
    return DayOf(FM.Now() - FM.LIMITS.detailHours * 3600)
end
-- The local day of a scan (minutes since FM.EPOCH) and, up to FoldDay, the day it counts on once folded, else nil. The
-- usual prices count such a scan there from the start, at its day's average, as its rollup will: so a price does not
-- move while a day's scans leave the records one by one (FRV-886)
local function ScanDay(minutes, foldDay)
    local day = DayOf(FM.EPOCH + minutes * 60)
    return day, day <= foldDay and RollupDay(math_floor(minutes / 1440)) or nil
end
-- the day the usual price's window moves on (the Items tab's pass follows it, FRV-77); the price watch's "Cheapest
-- of the last N days" counts the same days (FRV-150, trade/Watch.lua)
FM.UsualDay = DayOf

local function Median(list)
    if #list == 0 then return nil end
    table_sort(list)
    return list[math_floor(#list / 2) + 1]
end

-- fn(day, average) for each day the usual price reads that you have no price of ({ [day] = true } of those you have), as
-- far as the Market Data has one (FRV-817, scan/MarketData.lua): a day without a scan of yours, all of a new player's
local function PackFill(key, today, have, fn)
    if not FM.PackDays then return end
    local all = true
    for day = today - USUAL_DAYS, today - 1 do all = all and have[day] ~= nil end
    if all then return end
    FM.PackDays(key, function(utcDay, average)
        local day = RollupDay(utcDay)
        if day >= today - USUAL_DAYS and day < today and have[day] == nil then fn(day, average) end
    end)
end

-- The end of an item's daily rollups (item.r, oldest day first) that holds every line of the local day `from` and later:
-- found from the end, so the up to 60 lines before the days asked for are not read (FRV-869)
local function RollupsFrom(rolls, from)
    local size, back = #rolls, 512 -- (about the 7 days a usual price reads)
    while back < size do
        local cut = string_find(rolls, ";", size - back, true)
        local utcDay = cut and Dec(string_match(rolls, "^D([^,;]*)", cut + 1))
        if utcDay and RollupDay(utcDay) < from then return string_sub(rolls, cut + 1) end
        back = back * 2
    end
    return rolls
end

-- What an item's records and rollups say of its cheapest price by local day: { today, ours = { [day] = our scans'
-- minimums, of the days whose scans are all in the records }, folded = { [day] = true: one with scans in its rollup or
-- that the fold reaches today }, todays = today's scans' minimums, sums, counts = { [day] = the sum of all its scans'
-- minimums and their number, of the rollup and the records alike } }, the days before today as far as the usual price
-- reads. The day the 72 hours of the records end in has both: folding takes a record out of them (FM.PruneDetail), so no
-- scan counts twice (FRV-786). A day without a price of yours has the Market Data's average, as a folded day (PackFill).
-- sales (FRV-1291): what buyers paid on those days, { day, units, copper, day, units, copper, ... }, nil without a sale:
-- one entry per scan that saw units sold while a day's scans are all in the records, else the day's sum, folded or not, so
-- folding moves nothing here either
-- records: FM.DetailRecords(item) when the caller has it already
local function DayLows(key, now, records)
    local today, foldDay = DayOf(now), FoldDay()
    local ours, folded = {}, {}
    local todays = {}
    local sums, counts = {}, {}
    local function Add(day, sum, count)
        sums[day], counts[day] = (sums[day] or 0) + sum, (counts[day] or 0) + count
    end
    local sales, units, copper -- (most items have no sale: no tables for them)
    local function Sale(day, foldsTo, n, value)
        n, value = Dec(n), Dec(value)
        if not n or n <= 0 or not value or value <= 0 then return end
        sales, units, copper = sales or {}, units or {}, copper or {}
        if foldsTo then
            units[day], copper[day] = (units[day] or 0) + n, (copper[day] or 0) + value
        else
            local at = #sales
            sales[at + 1], sales[at + 2], sales[at + 3] = day, n, value
        end
    end
    local item = FM.R().items[key]
    for _, f in ipairs(records or FM.DetailRecords(item)) do
        local minutes = Dec(string_sub(f[1], 2))
        local minPrice = Dec(f[2])
        local sold = f[10] and f[10] ~= "" -- (also in a scan that found none left)
        if minutes and (minPrice or sold) then
            local day, foldsTo = ScanDay(minutes, foldDay)
            local on = foldsTo or day
            local reads = on >= today - USUAL_DAYS and on < today
            if sold and reads then Sale(on, foldsTo, f[10], f[12]) end
            if minPrice and day == today then todays[#todays + 1] = minPrice end
            if minPrice and reads then
                -- a merged record counts once per scan it holds, as in the rollup (FRV-436)
                local scans = FM.RecordScans(f)
                Add(on, scans * minPrice, scans)
                if foldsTo then
                    folded[on] = true
                else
                    local list = ours[day] or {}
                    ours[day] = list
                    list[#list + 1] = minPrice
                end
            end
        end
    end
    for roll in string_gmatch(RollupsFrom(item and item.r or "", today - USUAL_DAYS), "[^;]+") do
        local stamp, count, sum, sold, value = string_match(roll, "^D([^,]*),[^,]*,([^,]*),[^,]*,([^,]*),?[^,]*,?([^,]*),?([^,]*)")
        local utcDay = Dec(stamp)
        local day = utcDay and RollupDay(utcDay)
        if day and day >= today then break end
        if day and day >= today - USUAL_DAYS then
            local nMin, sumMin = Dec(count), Dec(sum)
            if nMin and nMin > 0 and sumMin then
                Add(day, sumMin, nMin)
                folded[day] = true
            end
            if sold ~= "" then Sale(day, true, sold, value) end
        end
    end
    for day = today - USUAL_DAYS, today - 1 do
        if units and units[day] then
            local at = #sales
            sales[at + 1], sales[at + 2], sales[at + 3] = day, units[day], copper[day]
        end
    end
    PackFill(key, today, counts, function(day, average)
        Add(day, average, 1)
        folded[day] = true
    end)
    return { today = today, ours = ours, folded = folded, todays = todays, sums = sums, counts = counts, sales = sales }
end

-- The average cheapest price of each of those days that has one over all its scans, folded into its rollup or not,
-- { [day] = copper } (FRV-746: the weighted week of a recipe, trade/Week.lua; FRV-786)
local function DayAverages(lows)
    local averages = {}
    for day, sum in pairs(lows.sums) do averages[day] = sum / lows.counts[day] end
    return averages
end

-- Median of the daily lowest prices of the last 7 days (today left out; of an even number of days the lower of the two
-- in the middle: an item's first days are its dear ones, FRV-781) and of the last 2 of them, and today's: the median of
-- today's scans' minimums so far (FRV-214, nil before today's first scan; it never counts for the usual). The 4th value:
-- on how many of the 7 days it has a price; nil for all four under 3 of them.
-- Per day: the median of our scans' minimums while all of them are in the records (yesterday and the day before), else
-- their average, folded into the daily rollup or not: the day three days ago is folded scan by scan while today runs, and
-- its median would follow what is left of it (FRV-886). No other source (FRV-48: Auctionator's daily lows filled the days
-- without either until 1.32)
local function UsualOf(lows)
    local today, ours, folded, todays = lows.today, lows.ours, lows.folded, lows.todays
    local values, recent = {}, {}
    for day = today - USUAL_DAYS, today - 1 do
        local v
        if folded[day] then
            v = lows.sums[day] / lows.counts[day]
        elseif ours[day] then
            v = Median(ours[day])
        end
        if v then
            values[#values + 1] = v
            if day >= today - 2 then recent[#recent + 1] = v end
        end
    end
    if #values < USUAL_MIN_DAYS then return nil end
    table_sort(values)
    return values[math_floor((#values + 1) / 2)], Median(recent), todays[1] and Median(todays) or nil, #values
end

-- The usual price of an item at now (UsualOf); records: its FM.DetailRecords when the caller has them already (the Items
-- tab, FRV-77)
local function UsualPrice(key, now, records)
    return UsualOf(DayLows(key, now, records))
end
FM.UsualPrice = UsualPrice

-- Whether a row's usual price comes from all 7 days. Only then is a price under it a dip that Picks may wait for
-- (FRV-781): from 3 to 6 days it is about a third too high at the median, so an ordinary price looks like a dip. A flip
-- row has the days of its 7 days' price apart (weekDays): its usual price may be the 72h median, which counts no days
function FM.UsualFullWeek(row)
    return (row.weekDays or row.usualDays or 0) >= USUAL_DAYS
end

-- " (from 4 days)" after a usual price that comes from fewer than 7 days, else ""
function FM.UsualDaysText(days)
    if not days or days < 1 or days >= USUAL_DAYS then return "" end
    return string_format(" (from %d day%s)", days, days == 1 and "" or "s")
end

-- An item's history at its daily averages (FM.WeighDays, trade/Week.lua), nil with too few days
local function HistoryOf(averages, usual, today)
    return FM.WeighDays and (FM.WeighDays(averages, usual, today)) or nil
end

-- On how many of the USUAL_DAYS days before today a deep scan or a feed import was saved (FRV-419: the Flip tab's
-- empty text; a usual price needs USUAL_MIN_DAYS of them) or the Market Data has prices (FRV-817). The answer is kept
-- while the scan log, the pack and the day stay
local scanDaysMemo = {}
function FM.ScanDays(now)
    local today = DayOf(now or FM.Now())
    local scans = FM.R().scans
    local count = type(scans) == "table" and #scans or 0
    local last = type(scans) == "table" and scans[count] or nil
    local memo = scanDaysMemo
    if memo.scans == scans and memo.count == count and memo.last == last and memo.today == today and memo.pack == FM.pack then
        return memo.days
    end
    local seen, days = {}, 0
    for _, scan in ipairs(type(scans) == "table" and scans or {}) do
        local stamp = type(scan) == "string" and string_byte(scan, 1) == 114 and scan:match("^r([^,]+)") -- "r": a deep scan
        local minutes = stamp and Dec(stamp)
        local day = minutes and DayOf(FM.EPOCH + minutes * 60)
        if day and day >= today - USUAL_DAYS and day < today and not seen[day] then
            seen[day] = true
            days = days + 1
        end
    end
    for ago in pairs(FM.pack and FM.pack.covered or {}) do
        local day = RollupDay(FM.pack.day - ago)
        if day >= today - USUAL_DAYS and day < today and not seen[day] then days = days + 1 end
    end
    scanDaysMemo = { scans = scans, count = count, last = last, today = today, days = days, pack = FM.pack }
    return days
end

-- Handed on to the files after this one
TC.USUAL_DAYS, TC.USUAL_MIN_DAYS, TC.DayOf, TC.RollupDay = USUAL_DAYS, USUAL_MIN_DAYS, DayOf, RollupDay
TC.FoldDay, TC.ScanDay, TC.DayLows, TC.DayAverages, TC.UsualOf = FoldDay, ScanDay, DayLows, DayAverages, UsualOf
TC.UsualPrice, TC.HistoryOf, TC.PackFill, TC.RollupsFrom = UsualPrice, HistoryOf, PackFill, RollupsFrom
