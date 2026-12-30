local _, FM = ...

-- The rollups of an item: its records of recent scans (item.d) older than FM.LIMITS.detailHours are folded into one line a
-- day (item.r), the days older than FM.LIMITS.rollupDays into one a month (item.m); and what tells the price of others in a
-- record, which the lines keep apart. Out of core/Store.lua (FRV-1020), which appends the records and sweeps the items.
-- Field layout is documented in REFERENCE.md and parsed by tools/fm_analyze.py.

local Enc, Dec = FM.Enc, FM.Dec
local math_floor = math.floor
local math_min = math.min
local math_abs = math.abs
local ipairs = ipairs
local tonumber = tonumber
local string_find = string.find
local string_sub = string.sub
local string_match = string.match
local table_concat = table.concat
local type = type
local tostring = tostring
local RecordMinutes = FM.RecordMinutes

-- Your posts by item while they ran (minutes since FM.EPOCH, POST_HOURS by their duration) and their unit price;
-- built again when the post log changes
local POST_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
local postIndex, postSig = {}, nil
local function PostsOf(key)
    local posts = FM.R().posts
    local sig = #posts .. ":" .. tostring(posts[#posts])
    if postSig ~= sig or postIndex.list ~= posts then
        postIndex, postSig = { list = posts }, sig
        for _, line in ipairs(posts) do
            local stamp, k, unit, duration
            if type(line) == "string" then
                stamp, k, unit, duration = line:match("^([^,]*),[^,]*,([^,]*),[^,]*,([^,]*),([^,]*)")
            end
            local minutes, u, hours = Dec(stamp), Dec(unit), POST_HOURS[tonumber(duration)]
            if k and minutes and u and hours then
                local list = postIndex[k] or {}
                postIndex[k] = list
                list[#list + 1] = { from = minutes, to = minutes + hours * 60, unit = u }
            end
        end
    end
    return postIndex[key]
end

-- A feed record knows no seller (the API names none, its fields 8, 20, 21 stay empty): its minimum may be yours when
-- one of your posts of the item ran at that moment at that price (1c either way)
local function MaybeYours(key, stamp, price)
    local list = PostsOf(key)
    if not list then return false end
    local minutes = Dec(string_sub(stamp, 2))
    if not minutes then return false end
    for _, post in ipairs(list) do
        if post.from <= minutes and minutes < post.to and math_abs(post.unit - price) <= 1 then
            return FM.FeedStamp(stamp)
        end
    end
    return false
end

-- The cheapest unit price of others in one detail record (expanded fields) of item key, the price "List at" starts
-- from: price, true; or nil, false when that scan had no auction of others (none at all, or only yours); or nil, nil
-- when the record cannot tell (an Auctionator browse record with yours among them, a feed record at the price of
-- one of your running posts: their minimum may be yours). Without key the feed check is left out
function FM.OthersMin(f, key)
    local p
    if string_sub(f[1] or "", 1, 1) == "b" then
        if f[4] == "1" then return nil, nil end
        p = Dec(f[2])
    else
        -- deep records: othersMin (21) once yours were among them; with none of yours (20 empty) the minimum (2)
        p = Dec(f[21])
        if not p then
            if f[20] and f[20] ~= "" then return nil, false end
            p = Dec(f[2])
            if p and key and MaybeYours(key, f[1], p) then return nil, nil end
        end
    end
    if p and p > 0 then return p, true end
    return nil, false
end

-- Others' cheapest prices of a daily rollup line (split): count, lowest, sum. Fields 11-13 are written only when
-- they differ from nMin / minMin / sumMin (a day with auctions of yours, 1.26 on); without them those count
-- (rollups from before 1.26 never had yours apart)
function FM.RollupOthers(f)
    if f[11] and f[11] ~= "" then return Dec(f[11]) or 0, Dec(f[12]), Dec(f[13]) or 0 end
    return Dec(f[3]) or 0, Dec(f[4]), Dec(f[5]) or 0
end

-- Whether a deep record (expanded fields) answers the price of the one before it (FRV-1020): its new auctions' cheapest is at
-- or under that record's cheapest, and no post of yours of the time between them is at that price
function FM.RecordAnswers(f, before, key)
    local newMin, price = Dec(f[16]), Dec(before[2])
    if not newMin or not price or newMin > price or (Dec(f[15]) or 0) <= 0 then return false end
    local from, to = Dec(string_sub(before[1], 2)), Dec(string_sub(f[1], 2))
    for _, post in ipairs(PostsOf(key) or {}) do
        if post.unit == newMin and from < post.from and post.from <= to then return false end
    end
    return true
end

-- The same of the first record of a list of them ("" or nil: none): an unchanged record or one of a browse answers nothing
local function NextAnswers(list, before, key)
    local record = list and string_match(list, "^r[^;]*")
    if not record or string_find(record, "^r[^,]*,=") then return false end
    return FM.RecordAnswers(FM.Split(record, ","), before, key)
end

-- A daily rollup line's (split) buyers and answers: the units bought at the cheapest price and the records that answered the
-- price before them. nil for a line, or a day, an older version began (FRV-1020)
function FM.RollupFlow(f)
    local buyers = Dec(f[14])
    if not buyers then return nil end
    return buyers, Dec(f[15]) or 0
end

-- The part of a ";" list before its last entry (with the separator) and that last entry, or "", nil
local function SplitLast(list)
    local lastStart = 1
    local pos = string_find(list, ";", 1, true)
    while pos do
        lastStart = pos + 1
        pos = string_find(list, ";", lastStart, true)
    end
    if list == "" then return "", nil end
    return string_sub(list, 1, lastStart - 1), string_sub(list, lastStart)
end

-- Fold one detail record (its expanded fields) into the item's daily rollup string; answered: the record after it answered
-- its price (FM.RecordAnswers)
-- rollup: "D<day>,n,nMin,minMin,sumMin,sumQty,sold,soldVal,amb,gap[,nOth,minOth,sumOth[,buyers[,answers]]]"
local function AddToRollup(item, f, key, answered)
    local minutes = Dec(string_sub(f[1], 2))
    if not minutes then return end
    local isDeep = string_sub(f[1], 1, 1) == "r"
    local day = math_floor(minutes / 1440)
    local minPrice = Dec(f[2])
    local othersPrice = FM.OthersMin(f, key)
    local qty = Dec(f[3]) or 0
    local sold, soldVal, amb, gap = 0, 0, 0, 0
    local w = 1 -- the scans the record holds (a merged deep record, field 23, FRV-436): its prices and units count as many
    if isDeep then
        w = Dec(f[23]) or 1
        gap = Dec(f[9]) or 0
        sold = Dec(f[10]) or 0
        soldVal = Dec(f[12]) or 0
        amb = Dec(f[13]) or 0
    end

    local rollups = item.r or ""
    local before, last = SplitLast(rollups)

    local n, nMin, minMin, sumMin, sumQty, rSold, rSoldVal, rAmb, rGap = 0, 0, nil, 0, 0, 0, 0, 0, 0
    local nOth, minOth, sumOth = 0, nil, 0
    -- nil = a day an older version began (measured, without the two): it stays without them
    local buyers, answers = 0, 0
    local merge = false
    if last then
        local lf = FM.Split(last, ",")
        if Dec(string_sub(lf[1], 2)) == day then
            merge = true
            n, nMin, minMin = Dec(lf[2]) or 0, Dec(lf[3]) or 0, Dec(lf[4])
            sumMin, sumQty = Dec(lf[5]) or 0, Dec(lf[6]) or 0
            rSold, rSoldVal, rAmb, rGap = Dec(lf[7]) or 0, Dec(lf[8]) or 0, Dec(lf[9]) or 0, Dec(lf[10]) or 0
            nOth, minOth, sumOth = FM.RollupOthers(lf)
            if rGap > 0 or lf[14] then buyers, answers = FM.RollupFlow(lf) end
        end
    end

    n = n + w
    if minPrice then
        nMin = nMin + w
        sumMin = sumMin + w * minPrice
        minMin = minMin and math_min(minMin, minPrice) or minPrice
    end
    if othersPrice then
        nOth = nOth + w
        sumOth = sumOth + w * othersPrice
        minOth = minOth and math_min(minOth, othersPrice) or othersPrice
    end
    sumQty = sumQty + w * qty
    rSold, rSoldVal, rAmb, rGap = rSold + sold, rSoldVal + soldVal, rAmb + amb, rGap + gap

    local fields = { "D" .. Enc(day), Enc(n), Enc(nMin), Enc(minMin), Enc(sumMin), Enc(sumQty),
        Enc(rSold), Enc(rSoldVal), Enc(rAmb), Enc(rGap) }
    -- others' prices apart only when yours made a difference that day
    if nOth ~= nMin or sumOth ~= sumMin or minOth ~= minMin then
        fields[11], fields[12], fields[13] = Enc(nOth), Enc(minOth), Enc(sumOth)
    end
    -- the day's buyers and answers (FRV-1020), of every measured gap: the line has one sum of them (field 10)
    if buyers then
        if gap > 0 then buyers = buyers + (Dec(f[22]) or 0) end
        if answered then answers = answers + 1 end
        if rGap > 0 or answers > 0 then
            for i = 11, 13 do fields[i] = fields[i] or "" end
            fields[14] = Enc(buyers)
            if answers > 0 then fields[15] = Enc(answers) end
        end
    end
    local out = table_concat(fields, ",")
    if merge then
        item.r = before .. out
    elseif rollups ~= "" then
        item.r = rollups .. ";" .. out
    else
        item.r = out
    end
end

-- Civil (UTC) year and month of a day number (days since FM.EPOCH), from the days since 1970 (Howard Hinnant's
-- civil_from_days); no date() call, so it does not depend on the client's time zone
local EPOCH_DAYS = math_floor(FM.EPOCH / 86400)
local function CivilOfDay(day)
    local z = EPOCH_DAYS + day + 719468
    local era = math_floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math_floor((doe - math_floor(doe / 1460) + math_floor(doe / 36524) - math_floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math_floor(yoe / 4) - math_floor(yoe / 100))
    local mp = math_floor((5 * doy + 2) / 153)
    local month = mp < 10 and mp + 3 or mp - 9
    local year = yoe + era * 400 + (month <= 2 and 1 or 0)
    return year, month
end
local EPOCH_YEAR, EPOCH_MONTH = CivilOfDay(0)

-- Months since FM.EPOCH's month (UTC) of a day number, and back: the year and month of such a month number
function FM.MonthOfDay(day)
    local year, month = CivilOfDay(day)
    return (year - EPOCH_YEAR) * 12 + (month - EPOCH_MONTH)
end

function FM.MonthYear(index)
    local m = EPOCH_MONTH - 1 + index
    return EPOCH_YEAR + math_floor(m / 12), m % 12 + 1
end

-- Fold a daily rollup that leaves the daily list into the item's monthly rollups (item.m, for the price graph's
-- Monthly view): "M<month>,days,sumDay,low,scans,n,sumQty[,sold,soldVal,soldDays]" = the days with a price of others,
-- the sum of those days' average price, the lowest such price, the scans that had one, all records and their units
-- listed; then (1.90, FRV-317) the units that left the AH and their value, summed over every folded day, and the
-- folded days whose departures a deep diff measured (gap > 0). A month line written before 1.90 had days folded
-- without them, so it keeps no such fields for the days folded into it later either: its demand stays unknown
local function AddToMonth(item, rollup)
    local f = FM.Split(rollup, ",")
    local day = Dec(string_sub(f[1], 2))
    if not day then return end
    local month = FM.MonthOfDay(day)
    local nOth, minOth, sumOth = FM.RollupOthers(f)

    local months = item.m or ""
    local before, last = SplitLast(months)
    local days, sumDay, low, scans, n, sumQty = 0, 0, nil, 0, 0, 0
    -- a new month line counts the departures from its first day; nil = a line from before 1.90 (unknown)
    local sold, soldVal, soldDays = 0, 0, 0
    local merge = false
    if last then
        local lf = FM.Split(last, ",")
        if Dec(string_sub(lf[1], 2)) == month then
            merge = true
            days, sumDay, low = Dec(lf[2]) or 0, Dec(lf[3]) or 0, Dec(lf[4])
            scans, n, sumQty = Dec(lf[5]) or 0, Dec(lf[6]) or 0, Dec(lf[7]) or 0
            sold, soldVal, soldDays = Dec(lf[8]), Dec(lf[9]), Dec(lf[10])
            if not (sold and soldVal and soldDays) then sold, soldVal, soldDays = nil, nil, nil end
        end
    end

    if nOth > 0 and sumOth > 0 then
        days = days + 1
        sumDay = sumDay + sumOth / nOth
        scans = scans + nOth
        if minOth then low = low and math_min(low, minOth) or minOth end
    end
    n = n + (Dec(f[2]) or 0)
    sumQty = sumQty + (Dec(f[6]) or 0)

    local fields = { "M" .. Enc(month), Enc(days), Enc(sumDay), Enc(low), Enc(scans), Enc(n), Enc(sumQty) }
    if sold then
        -- the day's sold units and value (fields 7 and 8 of the daily rollup), measured when its gap (10) is above 0
        sold, soldVal = sold + (Dec(f[7]) or 0), soldVal + (Dec(f[8]) or 0)
        if (Dec(f[10]) or 0) > 0 then soldDays = soldDays + 1 end
        fields[8], fields[9], fields[10] = Enc(sold), Enc(soldVal), Enc(soldDays)
    end
    local out = table_concat(fields, ",")
    if merge then
        item.m = before .. out
    elseif months ~= "" then
        item.m = months .. ";" .. out
    else
        item.m = out
    end
end

-- Drop rollups older than LIMITS.rollupDays into the monthly rollups; drop monthly rollups whose month ended more
-- than LIMITS.monthlyDays ago
local function PruneRollups(item, nowMinutes)
    local today = math_floor(nowMinutes / 1440)
    local rollups = item.r
    if rollups and rollups ~= "" then
        local cutoffDay = today - FM.LIMITS.rollupDays
        while rollups ~= "" do
            local comma = string_find(rollups, ",", 1, true)
            local day = Dec(string_sub(rollups, 2, (comma or 0) - 1))
            if not day or day >= cutoffDay then break end
            local pos = string_find(rollups, ";", 1, true)
            AddToMonth(item, pos and string_sub(rollups, 1, pos - 1) or rollups)
            rollups = pos and string_sub(rollups, pos + 1) or ""
        end
        item.r = rollups ~= "" and rollups or nil
    end
    local months = item.m
    if months and months ~= "" then
        -- a month is kept while its last day is within LIMITS.monthlyDays: from the month of that cutoff on
        local cutoffMonth = FM.MonthOfDay(today - FM.LIMITS.monthlyDays)
        while months ~= "" do
            local comma = string_find(months, ",", 1, true)
            local month = Dec(string_sub(months, 2, (comma or 0) - 1))
            if not month or month >= cutoffMonth then break end
            local pos = string_find(months, ";", 1, true)
            months = pos and string_sub(months, pos + 1) or ""
        end
        item.m = months ~= "" and months or nil
    end
end

-- Move detail records older than LIMITS.detailHours into rollups (key: the item's, for others' prices)
function FM.PruneDetail(item, nowMinutes, key)
    local detail = item.d
    if not detail or detail == "" then return end
    local cutoff = nowMinutes - FM.LIMITS.detailHours * 60
    local first = RecordMinutes(detail)
    if not first or first >= cutoff then return end
    local lastFull -- fields of the last full deep record, to expand "=" records
    local priced -- fields of the last record with a price, which the next one can answer
    while detail ~= "" do
        local pos = string_find(detail, ";", 1, true)
        local record = pos and string_sub(detail, 1, pos - 1) or detail
        local minutes = RecordMinutes(record)
        if minutes and minutes >= cutoff then break end
        local f = FM.Split(record, ",")
        if f[2] == "=" then
            f = FM.ExpandUnchanged(f, lastFull)
        end
        if string_sub(record, 1, 1) == "r" and f[2] ~= "=" then lastFull = f end
        if (Dec(f[2]) or 0) > 0 then priced = f end
        detail = pos and string_sub(detail, pos + 1) or ""
        AddToRollup(item, f, key, priced ~= nil and NextAnswers(detail, priced, key))
    end
    -- "=" records refer to the previous full deep record: materialize those that lost it
    if lastFull and detail ~= "" then
        local records = FM.Split(detail, ";")
        local changed = false
        for i, record in ipairs(records) do
            local kind = string_sub(record, 1, 1)
            if kind == "r" then
                local f = FM.Split(record, ",")
                if f[2] ~= "=" then break end
                records[i] = table_concat(FM.ExpandUnchanged(f, lastFull), ",")
                changed = true
                break
            end
        end
        if changed then detail = table_concat(records, ";") end
    end
    item.d = detail ~= "" and detail or nil
    PruneRollups(item, nowMinutes)
end
FM.PruneRollups = PruneRollups
