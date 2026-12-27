local _, FM = ...

-- Per item time series storage.
--
-- R.items[key] = {
--   d = detail records of recent scans, ";" separated, oldest first
--       "r<t>,..." deep (replicate) scan record, "b<t>,..." browse (Auctionator incremental) record
--   r = daily rollups of records older than LIMITS.detailHours, ";" separated
--   m = monthly rollups of daily rollups older than LIMITS.rollupDays (the price graph's Monthly view), ";" separated
--   s = targeted search records (commodity / item search results), ";" separated
--   a = auctions of the last targeted search, used to diff the next one
-- }
-- Field layout is documented in REFERENCE.md and parsed by tools/fm_analyze.py.

local Enc, Dec = FM.Enc, FM.Dec
local math_floor = math.floor
local math_min = math.min
local math_abs = math.abs
local ipairs = ipairs
local tonumber = tonumber
local string_byte = string.byte
local string_find = string.find
local string_gmatch = string.gmatch
local string_sub = string.sub
local table_concat = table.concat
local type = type
local pairs = pairs
local tostring = tostring

function FM.Item(key)
    local items = FM.R().items
    local item = items[key]
    if not item then
        item = {}
        items[key] = item
    end
    return item
end

-- Items with random suffixes ("Sorcerer Hat of Spirit", "... of the Whale") share one key, so their prices mix
-- variants of different value: items[key].v = 1 once two different names were seen for the key. An item that stacks
-- (a commodity: Heavy Leather, Silk Cloth) never has a suffix: it is never marked and never counts as marked (FRV-138:
-- an empty name of an item not loaded yet had marked 94% of all items, commodities included)
local function Stacks(key)
    return FM.ItemStacks ~= nil and FM.ItemStacks(key) == true
end

function FM.MarkVariants(key)
    if Stacks(key) then return end
    local item = FM.Item(key)
    if item.v ~= 1 then
        item.v = 1
        FM.dataVersion = FM.dataVersion + 1
    end
end

function FM.HasVariants(key)
    local item = FM.R().items[key]
    return item ~= nil and item.v == 1 and not Stacks(key)
end

-- The marks of FRV-138 mended once per bucket (r.variantsRepair = 1): every v = 1 goes, since nearly all of them came
-- from an empty name. The feed's list of variant items marks its items again at its next load (scan/Feed.lua), the
-- deep scan's link check looks at gear again (until then gear counts as not checked, which Flip and Picks skip);
-- v = 0 (checked, no variants) stays. Bump the mark when this logic changes after a build with it was synced
local VARIANTS_REPAIR = 1
FM.VARIANTS_REPAIR = VARIANTS_REPAIR

function FM.RepairVariants(r)
    if type(r) ~= "table" or (type(r.variantsRepair) == "number" and r.variantsRepair >= VARIANTS_REPAIR) then return end
    local dropped = 0
    for _, item in pairs(type(r.items) == "table" and r.items or {}) do
        if type(item) == "table" and item.v == 1 then
            item.v = nil
            dropped = dropped + 1
        end
    end
    r.variantsRepair = VARIANTS_REPAIR
    r.variantsRepaired = { t = FM.Now(), dropped = dropped }
    if dropped > 0 then FM.dataVersion = (FM.dataVersion or 0) + 1 end -- scan/Snapshot.lua starts it, it loads later
end

-- Time (minutes since EPOCH) of a record string, it starts with one type letter
local function RecordMinutes(record)
    local comma = string_find(record, ",", 1, true)
    return Dec(string_sub(record, 2, (comma or 0) - 1))
end
FM.RecordMinutes = RecordMinutes

-- The scans of the Battle.net feed (source "api" in the scan log), by record stamp; built again when the log changes
local feedStamps, feedSig = {}, nil
function FM.FeedStamp(stamp)
    local scans = FM.R().scans
    local sig = #scans .. ":" .. tostring(scans[#scans])
    if feedSig ~= sig or feedStamps.list ~= scans then
        feedStamps, feedSig = { list = scans }, sig
        for _, line in ipairs(scans) do
            local st, source
            if type(line) == "string" then st, source = line:match("^([rb][^,]*),([^,]*)") end
            if source == "api" then feedStamps[st] = true end
        end
    end
    return feedStamps[stamp] == true
end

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

-- Fold one detail record into the item's daily rollup string
-- rollup: "D<day>,n,nMin,minMin,sumMin,sumQty,sold,soldVal,amb,gap[,nOth,minOth,sumOth]"
local function AddToRollup(item, record, key)
    local f = FM.Split(record, ",")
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
    local merge = false
    if last then
        local lf = FM.Split(last, ",")
        if Dec(string_sub(lf[1], 2)) == day then
            merge = true
            n, nMin, minMin = Dec(lf[2]) or 0, Dec(lf[3]) or 0, Dec(lf[4])
            sumMin, sumQty = Dec(lf[5]) or 0, Dec(lf[6]) or 0
            rSold, rSoldVal, rAmb, rGap = Dec(lf[7]) or 0, Dec(lf[8]) or 0, Dec(lf[9]) or 0, Dec(lf[10]) or 0
            nOth, minOth, sumOth = FM.RollupOthers(lf)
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
    while detail ~= "" do
        local pos = string_find(detail, ";", 1, true)
        local record = pos and string_sub(detail, 1, pos - 1) or detail
        local minutes = RecordMinutes(record)
        if minutes and minutes >= cutoff then break end
        local f = FM.Split(record, ",")
        if f[2] == "=" then
            f = FM.ExpandUnchanged(f, lastFull)
            record = table_concat(f, ",")
        end
        if string_sub(record, 1, 1) == "r" and f[2] ~= "=" then lastFull = f end
        AddToRollup(item, record, key)
        detail = pos and string_sub(detail, pos + 1) or ""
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

-- An unchanged deep record "r<t>,=,<gap>[,<scans>]" copies the market state of the previous full deep record; scans
-- (field 23 of a full record) = the scans a merged record holds (FRV-436, below), empty for one; an unchanged record
-- saw no buy (field 24 of a merged full record: its scans with a buy)
local CARRIED = { 2, 3, 4, 5, 6, 7, 8, 17, 20, 21 }
local DEEP_FIELDS = 24
function FM.ExpandUnchanged(f, previous)
    local out = { f[1] }
    if previous then
        for _, i in ipairs(CARRIED) do out[i] = previous[i] end
    end
    out[9] = f[3]
    out[23] = f[4]
    out.unchanged = true
    for i = 2, DEEP_FIELDS do
        if out[i] == nil then out[i] = "" end
    end
    local count = DEEP_FIELDS
    while count > 1 and out[count] == "" do count = count - 1 end
    for i = count + 1, DEEP_FIELDS do out[i] = nil end
    return out
end

-- The scans a deep record (expanded fields) holds: field 23 of a merged record, else 1 (FRV-436)
function FM.RecordScans(f)
    return Dec(f and f[23]) or 1
end

-- All detail records of an item as expanded field tables (oldest first)
function FM.DetailRecords(item)
    local list = {}
    local detail = item and item.d
    if not detail or detail == "" then return list end
    local lastFull
    for _, record in ipairs(FM.Split(detail, ";")) do
        local f = FM.Split(record, ",")
        if string_sub(f[1], 1, 1) == "r" then
            if f[2] == "=" then
                f = FM.ExpandUnchanged(f, lastFull)
            else
                lastFull = f
            end
        end
        list[#list + 1] = f
    end
    return list
end

-- Merged deep records (FRV-436). A player who keeps the AH open scans every 15 minutes, and on his file (FRV-408) 77%
-- of an item's records then differed from the one before (new listings, sales, reposts: the market itself, no one
-- field), about 0.35 MB of saved file per scan. So the record of a scan that came at most LIMITS.detailMergeMinutes
-- after the one before takes the place of the item's newest record while the two cover at most twice that together:
-- the market state of the newer one, the sums of what both measured, the scans both hold (field 23) and those of them
-- with a buy (field 24). An item keeps usually at most two records an hour however often the AH is scanned, every sale is
-- still counted, and scans further apart than the limit write records as before. A price drop the outlier check of
-- "Cheapest now" waits to see confirmed keeps the records apart (below), so the record of the scan before still tells it
FM.OUTLIER_DROP = 0.75 -- a cheapest price under 75% of the scan before counts only once a later scan shows it too
-- A merged record's older scans lie within its gap before its time, give or take the rounding of whole minutes (each
-- stamp floored, each gap rounded: up to 3 minutes over the 4 scans an hour holds)
local MERGE_ROUNDING = 5
local SUMMED = { 10, 11, 12, 13, 14, 15 } -- sold, sold auctions, sold value, sold or expired, reposted, new
local SALES_MAX = 40   -- a record's sales list holds at most this many sales (FM.DiffFingerprints)
local NEW_LEVELS = 6   -- and its new listings ladder this many price levels

-- A deep record's gap (field 9, an unchanged record's third field) and the scans it holds (field 23, the fourth)
local function GapAndScans(f)
    if f[2] == "=" then return Dec(f[3]), Dec(f[4]) or 1 end
    return Dec(f[9]), Dec(f[23]) or 1
end

local function SumField(a, b)
    local n = (Dec(a) or 0) + (Dec(b) or 0)
    return n ~= 0 and Enc(n) or ""
end

-- Two "u:q:ahead/..." sales lists in time order, at most SALES_MAX sales
local function JoinSales(a, b)
    if (a or "") == "" then return b or "" end
    if (b or "") == "" then return a end
    local parts = FM.Split(a .. "/" .. b, "/")
    return table_concat(parts, "/", 1, math_min(#parts, SALES_MAX))
end

-- Two "u:q/..." new listings ladders as one: the units of a price summed, the cheapest NEW_LEVELS levels
local function JoinLadders(a, b)
    if (a or "") == "" then return b or "" end
    if (b or "") == "" then return a end
    local qty, units = {}, {}
    for _, ladder in ipairs({ a, b }) do
        for u, q in string.gmatch(ladder, "([^:/]+):([^:/]+)") do
            local unit = Dec(u)
            if unit then
                if not qty[unit] then units[#units + 1] = unit end
                qty[unit] = (qty[unit] or 0) + (Dec(q) or 0)
            end
        end
    end
    table.sort(units)
    local parts = {}
    for i = 1, math_min(#units, NEW_LEVELS) do parts[i] = Enc(units[i]) .. ":" .. Enc(qty[units[i]]) end
    return table_concat(parts, "/")
end

-- The units buyers took in one deep record (fields; an unchanged record took none), as FM.Buyers counts them
-- (trade/calc/, FRV-103): the units gone at or under the cheapest price still listed (soldLow, field 22; units without it
-- are from before 1.4: 30% of them and oldStyle true, FRV-925), a relist burst (over 30% of prevQty, the units listed
-- at the scan before, gone while half as many came new) capped at 15% of prevQty. A merged record holds the units of
-- its scans capped scan by scan when they were merged (FRV-436): never capped again. Returns units, oldStyle
local OLD_RECORD_FACTOR, BURST_SHARE, BURST_KEEP = 0.3, 0.3, 0.15
function FM.BoughtUnits(f, prevQty)
    if f[2] == "=" or f.unchanged then return 0, false end
    local sold = Dec(f[10]) or 0
    local units, oldStyle = Dec(f[22]), false
    if not units then units, oldStyle = sold * OLD_RECORD_FACTOR, sold > 0 end
    if (Dec(f[23]) or 1) > 1 then return units, oldStyle end
    if prevQty and prevQty > 0 and sold > BURST_SHARE * prevQty and (Dec(f[15]) or 0) >= 0.5 * sold then
        units = math_min(units, BURST_KEEP * prevQty)
    end
    return units, oldStyle
end

-- Others' cheapest price of a full deep record (field 21, else the cheapest of all, field 2), as trade/Cost.lua's
-- PreviousMin reads it; nil: none listed
local function Cheapest(f)
    return Dec(f[21]) or Dec(f[2])
end

-- The newest full deep record of a ";" list of records (an unchanged one carries its state): its units listed, what
-- FM.Buyers takes as the units listed before the record after them, and its cheapest price; found false without one
local function NewestFull(detail)
    while detail and detail ~= "" do
        local start = string.match(detail, ".*;()") or 1
        local record = string_sub(detail, start)
        if string_sub(record, 1, 1) == "r" then
            local f = FM.Split(record, ",")
            if f[2] ~= "=" then return Dec(f[3]) or 0, Cheapest(f), true end
        end
        detail = start > 1 and string_sub(detail, 1, start - 2) or ""
    end
    return nil, nil, false
end

-- The scans of one part of a merge with a buy: a merged record's field 24, else 1 when its buyers took units
local function BuyScans(f, units, scans)
    if f[2] == "=" then return 0 end
    if scans > 1 then return Dec(f[24]) or (units > 0 and 1 or 0) end
    return units > 0 and 1 or 0
end

-- The newest record of an item (last) and the record of the scan after it as one record, or nil when they stay apart:
-- both deep records with a gap, the newer one's at most the limit, both together at most twice it, the newer one
-- written by the scan right after the older one, its cheapest price not under OUTLIER_DROP of the older one's (and a
-- price of others in both or in neither). before(): the item's records before last (the state before it)
local function MergeDetail(last, record, before)
    if string_sub(last, 1, 1) ~= "r" or string_sub(record, 1, 1) ~= "r" then return nil end
    local p, n = FM.Split(last, ","), FM.Split(record, ",")
    local gapP, scansP = GapAndScans(p)
    local gapN, scansN = GapAndScans(n)
    local limit = FM.LIMITS.detailMergeMinutes
    if not (gapP and gapN and gapP > 0 and gapN > 0 and gapN <= limit and gapP + gapN <= 2 * limit) then return nil end
    -- only the record of the scan right before (an item missing from the scans between keeps its records apart); the
    -- stamp is whole minutes and the gap rounded, so they may differ by one
    local tP, tN = RecordMinutes(last), RecordMinutes(record)
    if not (tP and tN and tN > tP and math.abs(tN - tP - gapN) <= 1) then return nil end
    local gap, scans = Enc(gapP + gapN), Enc(scansP + scansN)
    if p[2] == "=" and n[2] == "=" then return n[1] .. ",=," .. gap .. "," .. scans end
    -- the state before the older part (an unchanged older part carries it; nothing tells it without a full record)
    local listedBefore, cheapestBefore, found
    if p[2] == "=" or scansP == 1 then listedBefore, cheapestBefore, found = NewestFull(before and before() or "") end
    if p[2] == "=" and not found then return nil end
    local listedP, cheapestP
    if p[2] == "=" then
        listedP, cheapestP = listedBefore, cheapestBefore
    else
        listedP, cheapestP = Dec(p[3]) or 0, Cheapest(p)
    end
    -- a price drop "Cheapest now" waits to see confirmed (trade/Cost.lua, Confirmed) needs the scan before as a record
    local cheapestN = n[2] == "=" and cheapestP or Cheapest(n)
    if (cheapestP == nil) ~= (cheapestN == nil) then return nil end
    if cheapestN and cheapestN < FM.OUTLIER_DROP * cheapestP then return nil end
    -- the units buyers took in each part, the relist cap applied scan by scan as FM.Buyers would have: the older
    -- part against the units listed before it, the newer against the older part's (its scan right before); and the
    -- scans with a buy, which Picks' trust counts (FM.Buyers: intervals)
    local unitsP, unitsN = FM.BoughtUnits(p, listedBefore), FM.BoughtUnits(n, listedP)
    local bought = unitsP + unitsN
    local buys = BuyScans(p, unitsP, scansP) + BuyScans(n, unitsN, scansN)
    local f
    if n[2] == "=" then
        -- the market as the newest record left it: its state and what it measured, at the newer scan's time
        f = p
        f[1] = n[1]
    elseif p[2] == "=" then
        f = n -- nothing happened in the older interval
    else
        f = n
        for _, i in ipairs(SUMMED) do f[i] = SumField(p[i], n[i]) end
        local a, b = Dec(p[16]), Dec(n[16]) -- the cheapest new listing of both intervals
        local cheapest = (a and b) and math_min(a, b) or a or b
        f[16] = cheapest and Enc(cheapest) or ""
        f[18] = JoinSales(p[18], n[18])
        f[19] = JoinLadders(p[19], n[19])
    end
    f[22] = Enc(bought) -- always written (empty: a record from before 1.4), whole units
    f[9], f[23], f[24] = gap, scans, buys > 0 and Enc(buys) or ""
    for i = 2, DEEP_FIELDS do
        if f[i] == nil then f[i] = "" end
    end
    local count = DEEP_FIELDS
    while count > 1 and f[count] == "" do count = count - 1 end
    return table_concat(f, ",", 1, count)
end
FM.MergeDetail = MergeDetail

-- The own deep scans of a realm's scan log (R.scans "r<stamp>,<source>,...", the feed's "api" ones left out), oldest
-- first: { list = { { stamp, minutes } }, at = { [stamp] = its place } }
function FM.OwnScans(r)
    local list, at = {}, {}
    for _, line in ipairs(type(r.scans) == "table" and r.scans or {}) do
        local stamp, source
        if type(line) == "string" then stamp, source = string.match(line, "^(r[^,]*),?([^,]*)") end
        local minutes = stamp and Dec(string_sub(stamp, 2))
        if minutes and source ~= "api" and not at[stamp] then
            at[stamp] = true
            list[#list + 1] = { stamp = stamp, minutes = minutes }
        end
    end
    table.sort(list, function(a, b) return a.minutes < b.minutes end)
    for i, s in ipairs(list) do at[s.stamp] = i end
    return { list = list, at = at }
end

-- The stamps of the older scans a merged record holds (its stamp, scans and gap in minutes; own = FM.OwnScans): the
-- scans - 1 own deep scans right before its own in the log, as each part's gap counts from the scan right before it
-- (R.last; a feed import between them would have kept the records apart), only those within its gap of its time
function FM.HeldScans(own, stamp, scans, gap)
    local out = {}
    local i, minutes = own.at[stamp], Dec(string_sub(stamp, 2))
    if not (i and minutes and scans > 1) then return out end
    for j = i - 1, math.max(1, i - scans + 1), -1 do
        local s = own.list[j]
        if s.minutes < minutes - (gap or 0) - MERGE_ROUNDING then break end
        out[#out + 1] = s.stamp
    end
    return out
end

function FM.AppendDetail(key, record, nowMinutes)
    local item = FM.Item(key)
    local detail = item.d
    if detail and detail ~= "" then
        -- the newest record starts after the last ";" (string.match from the end: no walk over every record)
        local start = string.match(detail, ".*;()") or 1
        local merged = MergeDetail(string_sub(detail, start), record, function()
            return start > 1 and string_sub(detail, 1, start - 2) or ""
        end)
        if merged then
            item.d = string_sub(detail, 1, start - 1) .. merged
        else
            item.d = detail .. ";" .. record
        end
    else
        item.d = record
    end
    FM.PruneDetail(item, nowMinutes, key)
end

-- Targeted search records: keep the newest LIMITS.searchRecords within LIMITS.searchDays
function FM.AppendSearch(key, record, nowMinutes)
    local item = FM.Item(key)
    local parts = FM.Split(item.s or "", ";")
    parts[#parts + 1] = record
    local cutoff = nowMinutes - FM.LIMITS.searchDays * 1440
    local keepFrom = math.max(1, #parts - FM.LIMITS.searchRecords + 1)
    while keepFrom < #parts do
        local minutes = Dec(string_sub(parts[keepFrom], 2, (string_find(parts[keepFrom], ",", 1, true) or 0) - 1))
        if minutes and minutes >= cutoff then break end
        keepFrom = keepFrom + 1
    end
    item.s = table_concat(parts, ";", keepFrom, #parts)
end

-- Last detail record of an item as an (expanded) field table, or nil
function FM.LatestRecord(key)
    local item = FM.R().items[key]
    local detail = item and item.d
    if not detail or detail == "" then return nil end
    local lastStart = 1
    local pos = string_find(detail, ";", 1, true)
    while pos do
        lastStart = pos + 1
        pos = string_find(detail, ";", lastStart, true)
    end
    local f = FM.Split(string_sub(detail, lastStart), ",")
    if f[2] == "=" and string_byte(f[1], 1) == 114 then -- "r": unchanged since the last full deep record before it
        local full
        for record in string_gmatch(detail, "[^;]+") do
            if string_byte(record, 1) == 114 and not string_find(record, "^[^,]*,=") then full = record end
        end
        return FM.ExpandUnchanged(f, full and FM.Split(full, ","))
    end
    return f
end

-- Last full deep record (expanded), used to decide whether the next one is unchanged
function FM.LatestDeepRecord(item)
    local detail = item and item.d
    if not detail or detail == "" then return nil end
    local records = FM.Split(detail, ";")
    for i = #records, 1, -1 do
        if string_sub(records[i], 1, 1) == "r" then
            local f = FM.Split(records[i], ",")
            if f[2] ~= "=" then return f end
            local expanded = FM.DetailRecords(item)
            for j = #expanded, 1, -1 do
                if string_sub(expanded[j][1], 1, 1) == "r" then return expanded[j] end
            end
            return nil
        end
    end
    return nil
end

-- Gear variants of the latest snapshot (FRV-200): the time of r.last when it holds them, else nil (a snapshot saved
-- before 1.53, a scan that read no gear, or a Battle.net feed import without them: an older feed or server, FRV-201)
function FM.GearSnapshot(of)
    local last = of or FM.R().last
    if type(last) == "table" and type(last.gear) == "table" and type(last.fp) == "table" then return last.t end
    return nil
end

-- One gear item's listings of others in the latest snapshot: { { variant, bonus, buyout, n, band, t }, ... } (buyout =
-- the cheapest of that variant, n = its auctions, band = the time left of the cheapest, t = FM.GearLast's). A key without
-- an entry in r.last.gear has one variant "" with the cheapest of its fingerprints not marked "@". nil without gear data
-- or when the snapshot has no auction of others of it. of: another snapshot than the latest (FM.OwnLast's)
function FM.GearListings(key, of)
    if not FM.GearSnapshot(of) then return nil end
    local last, t = FM.GearLast(key, of)
    local list = {}
    local entry = last.gear[key]
    if type(entry) == "string" then
        for variant, min, n, band in string.gmatch(entry, "([%d:]*)=(%w+):(%w+):(%d)") do
            list[#list + 1] = { variant = variant, bonus = FM.GearBonusKey(variant), buyout = Dec(min), n = Dec(n),
                band = tonumber(band), t = t }
        end
        return #list > 0 and list or nil
    end
    local fps = last.fp[key]
    if type(fps) ~= "string" then return nil end
    local best, n
    for tag, buyout, band in string.gmatch(fps, "([^:,]+):[^:,]*:([^:,]*):(%d*)") do
        buyout, band = Dec(buyout), tonumber(band) or 0
        if tag ~= "@" and buyout and buyout > 0 then
            n = (n or 0) + 1
            if not best or buyout < best.buyout or (buyout == best.buyout and band > best.band) then
                best = { variant = "", bonus = "", buyout = buyout, band = band, t = t }
            end
        end
    end
    if not best then return nil end
    best.n = n
    return { best }
end

-- Estimated units sold per 24h from deep scan diffs of the last 48 hours.
-- Ambiguous disappearances (could have expired) count half. Returns nil without enough coverage.
function FM.SoldPerDay(key, nowMinutes)
    local item = FM.R().items[key]
    local detail = item and item.d
    if not detail then return nil end
    local since = (nowMinutes or Dec(FM.Stamp())) - 48 * 60
    local sold, gap = 0, 0
    for _, record in ipairs(FM.Split(detail, ";")) do
        if string_sub(record, 1, 1) == "r" then
            local f = FM.Split(record, ",")
            local minutes = Dec(string_sub(f[1], 2))
            local g
            if f[2] == "=" then g = Dec(f[3]) else g = Dec(f[9]) end
            if minutes and minutes >= since and g and g > 0 then
                gap = gap + g
                if f[2] ~= "=" then
                    sold = sold + (Dec(f[10]) or 0) + 0.5 * (Dec(f[13]) or 0)
                end
            end
        end
    end
    if gap < 180 then return nil end
    return sold * 1440 / gap
end

-- Items you posted or searched (and those added by hand with /ffm watch until 1.80) keep full depth (the ladder, single
-- sales, new listings) in their records: R.depth[key] = the reason (FRV-144: R.watch until 1.80)
local DEPTH_PRIORITY = FM.DEPTH_PRIORITY
function FM.KeepsDepth(key)
    local r = FM.R()
    return r.depth[key] and true or false
end

-- flag: "p" posted by you, "s" searched ("m" by hand until 1.80); a stronger reason replaces a weaker one
local depthSession = {} -- the items given a reason this session: the sweep below keeps their flag (FRV-435)
function FM.KeepDepth(key, flag)
    local depth = FM.R().depth
    local current = depth[key]
    if not current or (DEPTH_PRIORITY[flag] or 0) > (DEPTH_PRIORITY[current] or 0) then
        depth[key] = flag
    end
    depthSession[key] = true
end

---------------------------------------------------------------- the sweep (FRV-435)
-- An item's records are pruned when the same item gets a new one (FM.AppendDetail, FM.AppendSearch), so what no later
-- write touches stayed for good: on the maintainer's file of 2026-12-07 (FRV-408) the records of 379 items that left
-- the AH (341 KB), the searches of 794 items not searched again (1.03 MB), 795 depth flags (their records 4.70 MB, a
-- flagged record about 2.4 times as large). Once per session after login the sweep applies to every item the limits
-- the writes apply: detail records older than LIMITS.detailHours folded into the daily rollups as FM.PruneDetail does
-- and the rollups aged as there; search records older than LIMITS.searchDays dropped, and the last search's auctions
-- with them; a depth flag "p" or "s" dropped when the item was neither posted nor searched within LIMITS.searchDays,
-- is not on your price watches, not in the sniper's list, not in a list of your auctions and got no reason this
-- session ("m", added by hand before 1.80, stays: the player's own); an entry with nothing left removed. It marks
-- nothing (only the limits the writes apply: safe every session), works a slice of items per frame and waits while a
-- scan is read or saved, the feed imports, Auctionator scans or a pass that reads the records runs
local SWEEP_PER_FRAME = 200
local SWEEP_DELAY = 20 -- seconds after login: the feed import and the first passes start then
local SWEEP_WAIT = 2   -- seconds between looks while something else runs

-- Search records (oldest first) and the last search's auctions older than cutoff (minutes since FM.EPOCH) dropped
local function PruneSearches(item, cutoff)
    if type(item.s) == "string" then
        local parts = FM.Split(item.s, ";")
        local keepFrom = 1
        while keepFrom <= #parts do
            local minutes = RecordMinutes(parts[keepFrom])
            if minutes and minutes >= cutoff then break end
            keepFrom = keepFrom + 1
        end
        item.s = keepFrom <= #parts and table_concat(parts, ";", keepFrom, #parts) or nil
    end
    if type(item.a) == "string" then
        local minutes = Dec(string.match(item.a, "^([^|]*)|"))
        if minutes and minutes < cutoff then item.a = nil end
    end
end

-- The items whose depth flag stays whatever their searches say: posted within cutoff (minutes), in the last list of
-- your auctions of any character, in the sniper's list
local function DepthKept(r, cutoff)
    local keep = {}
    for _, line in ipairs(type(r.posts) == "table" and r.posts or {}) do
        if type(line) == "string" then
            local stamp, key = string.match(line, "^([^,]*),[^,]*,([^,]*)")
            local minutes = Dec(stamp)
            if key and minutes and minutes >= cutoff then keep[key] = true end
        end
    end
    for _, snap in pairs(type(r.owned) == "table" and r.owned or {}) do
        if type(snap) == "table" and type(snap.list) == "string" then
            for entry in string.gmatch(snap.list, "[^,]+") do
                local key = string.match(entry, "^[^:]*:([^:]+)")
                if key then keep[key] = true end
            end
        end
    end
    local list = type(r.snipe) == "table" and r.snipe.list
    for _, key in ipairs(type(list) == "table" and list or {}) do keep[key] = true end
    return keep
end

-- One key of the sweep; true when it changed something
function FM.SweepKey(r, key, nowMinutes, cutoff, keep)
    local changed = false
    local item = r.items[key]
    if type(item) == "table" then
        local d, rolls, months, s, a = item.d, item.r, item.m, item.s, item.a
        FM.PruneDetail(item, nowMinutes, key)
        PruneRollups(item, nowMinutes)
        PruneSearches(item, cutoff)
        changed = d ~= item.d or rolls ~= item.r or months ~= item.m or s ~= item.s or a ~= item.a
        -- no record, rollup, search or mark (v) left
        if next(item) == nil then
            r.items[key] = nil
            changed = true
        end
    end
    local flag = r.depth[key]
    if (flag == "p" or flag == "s") and not keep[key] and not depthSession[key]
        and not (type(item) == "table" and item.s) and not (type(r.watchlist) == "table" and r.watchlist[key]) then
        r.depth[key] = nil
        changed = true
    end
    return changed
end

-- Something writes or reads the records right now: the sweep waits
function FM.DataBusy()
    if FM.feedImporting or FM.aucScanRunning or FM.aucReplicateRunning then return true end
    local state = FM.deep and FM.deep.state
    if state == "walking" or state == "saving" then return true end
    for _, busy in ipairs({ FM.TradeBusy, FM.DatabaseBusy, FM.FarmBusy }) do
        if type(busy) == "function" and busy() then return true end
    end
    return false
end

-- The sweep over the realm's items and depth flags; onDone(changed) once it is through (changed: the keys it changed,
-- nil when it did not run: no realm yet, or data a newer build saved, FM.SavedDataNewer, which this build leaves alone)
function FM.SweepItems(onDone)
    local r = FM.R()
    if type(r) ~= "table" or type(r.items) ~= "table" or (FM.SavedDataNewer and FM.SavedDataNewer()) then
        if onDone then onDone(nil) end
        return
    end
    if type(r.depth) ~= "table" then r.depth = {} end
    local keys, listed = {}, {}
    for key in pairs(r.items) do
        keys[#keys + 1] = key
        listed[key] = true
    end
    for key in pairs(r.depth) do
        if not listed[key] then keys[#keys + 1] = key end
    end
    local keep
    local index, changed = 1, 0
    local Step
    local again = FM.KeepHouse(function() Step() end) -- (the neutral house's bucket: every step there)
    function Step()
        if FM.DataBusy() then
            C_Timer.After(SWEEP_WAIT, again)
            return
        end
        local nowMinutes = math_floor((FM.Now() - FM.EPOCH) / 60)
        local cutoff = nowMinutes - FM.LIMITS.searchDays * 1440
        keep = keep or DepthKept(r, cutoff)
        local stop = math_min(#keys, index + SWEEP_PER_FRAME - 1)
        for i = index, stop do
            if FM.SweepKey(r, keys[i], nowMinutes, cutoff, keep) then changed = changed + 1 end
        end
        index = stop + 1
        if index <= #keys then
            C_Timer.After(0, again)
            return
        end
        -- the rows and caches read the data again (the Items tab, the tooltips, the last prices)
        if changed > 0 then FM.dataVersion = (FM.dataVersion or 0) + 1 end
        if onDone then onDone(changed) end
    end
    Step()
end

local swept = false
FM.On("PLAYER_LOGIN", function()
    if swept or not (C_Timer and C_Timer.After) then return end
    swept = true
    C_Timer.After(SWEEP_DELAY, function()
        FM.SweepItems(function()
            -- then what was read at a neutral Auction House (FRV-896)
            if FM.NeutralBucket() then FM.InHouse(FM.NEUTRAL_HOUSE, FM.SweepItems) end
        end)
    end)
end)

function FM.SetName(key, name)
    if type(name) ~= "string" or name == "" or FM.IsSecret(name) then return end
    local names = FM.R().names
    if names[key] ~= name then
        names[key] = name
    end
end

-- Names of items that were not cached yet: requested a few at a time, stored when they arrive
local nameQueue, nameRequested, namePending = {}, {}, {}
local namePumping = false
local NAME_REQUESTS_PER_TICK = 20
local NAME_TICK_SECONDS = 0.5

local function BaseName(itemID)
    if not (itemID and C_Item and C_Item.GetItemNameByID) then return nil end
    local name = C_Item.GetItemNameByID(itemID)
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
    return nil
end

local function PumpNames()
    local sent = 0
    while sent < NAME_REQUESTS_PER_TICK and #nameQueue > 0 do
        local itemID = table.remove(nameQueue)
        namePending[itemID] = true
        pcall(C_Item.RequestLoadItemDataByID, itemID)
        sent = sent + 1
    end
    if #nameQueue > 0 then
        C_Timer.After(NAME_TICK_SECONDS, PumpNames)
    else
        namePumping = false
    end
end

local function QueueName(itemID)
    if not itemID or nameRequested[itemID] or not (C_Item and C_Item.RequestLoadItemDataByID and C_Timer) then return end
    nameRequested[itemID] = true
    nameQueue[#nameQueue + 1] = itemID
    if not namePumping then
        namePumping = true
        C_Timer.After(NAME_TICK_SECONDS, PumpNames)
    end
end

-- An item's quality from the client, nil while it has not loaded the item
local function ClientQuality(itemID)
    if not (itemID and C_Item and C_Item.GetItemQualityByID) then return nil end
    local ok, quality = pcall(C_Item.GetItemQualityByID, itemID)
    if ok and not FM.IsSecret(quality) and type(quality) == "number" then return quality end
    return nil
end

-- An item's quality kept with its name (R.quality[itemID], FRV-275): it never changes, so a later session draws the
-- name in its color before the client has loaded the item
local function SaveQuality(r, itemID, quality)
    if type(r) ~= "table" or not quality then return end
    if type(r.quality) ~= "table" then r.quality = {} end
    local key = tostring(itemID)
    if r.quality[key] ~= quality then r.quality[key] = quality end
end

-- Items drawn while no quality of theirs was known (FM.ItemQuality): their arrival tells FM.QualityArrived
local qualityWaiting = {}

local function OnItemData(itemID, success)
    local named, waited = namePending[itemID], qualityWaiting[itemID]
    if not (named or waited) then return end
    namePending[itemID], qualityWaiting[itemID] = nil, nil
    if success == false then return end
    if named then
        local name = BaseName(itemID)
        if name and FM.realm then FM.realm.names[tostring(itemID)] = name end
    end
    local quality = ClientQuality(itemID)
    SaveQuality(FM.realm, itemID, quality)
    if waited and quality and FM.QualityArrived then FM.QualityArrived(itemID) end
end
FM.On("ITEM_DATA_LOAD_RESULT", OnItemData)
FM.On("GET_ITEM_INFO_RECEIVED", OnItemData)

-- The quality of an item for its name's color (FRV-275): the client's (saved when it is new), else the one saved
-- when it was last known, else nil; then the item is asked for through the name queue, and its arrival calls
-- FM.QualityArrived(itemID) so whatever drew it white draws it again
function FM.ItemQuality(key)
    local itemID = key and FM.ItemIDFromKey(key)
    if not itemID then return nil end
    local r = FM.R()
    local quality = ClientQuality(itemID)
    if quality then
        SaveQuality(r, itemID, quality)
        return quality
    end
    local saved = r and type(r.quality) == "table" and r.quality[tostring(itemID)]
    if type(saved) == "number" then return saved end
    qualityWaiting[itemID] = true
    QueueName(itemID)
    return nil
end

-- Name of a scanned item: the client's base name wins over an auction's own name (which can carry
-- a random suffix like "of the Wolf"); items the client does not know yet are loaded in the background.
-- Its quality is kept with it (FRV-275)
function FM.LearnName(key, auctionName)
    local r = FM.R()
    local names = r.names
    local itemID = FM.ItemIDFromKey(key)
    local base = BaseName(itemID)
    if base then
        if names[key] ~= base then names[key] = base end
        SaveQuality(r, itemID, ClientQuality(itemID))
        return
    end
    if not names[key] and type(auctionName) == "string" and auctionName ~= "" and not FM.IsSecret(auctionName) then
        names[key] = auctionName
    end
    QueueName(itemID)
end

function FM.GetName(key)
    local name = FM.R().names[key]
    if name then return name end
    local id = FM.ItemIDFromKey(key)
    if id and C_Item and C_Item.GetItemNameByID then
        name = C_Item.GetItemNameByID(id)
        if type(name) == "string" then return name end
    end
    return "item:" .. tostring(key)
end

-- Item name -> key, from the saved names; an AH mail's name is read with FM.MailKey
function FM.NameKeys(r)
    local map = {}
    for key, name in pairs(type(r.names) == "table" and r.names or {}) do
        if type(name) == "string" and not map[name] then map[name] = key end
    end
    return map
end

-- Whether an item can carry a random suffix: a weapon (item class 2) or armor (4). An item the client tells nothing of
-- counts as one
local function CanVary(key)
    local id = FM.ItemIDFromKey(key)
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not (id and instant) then return true end
    local ok, _, _, _, _, _, class = pcall(instant, id)
    if not ok or type(class) ~= "number" or FM.IsSecret(class) then return true end
    return class == 2 or class == 4
end

-- The key of the item an AH mail names (FRV-929). The mail of gear with a random suffix has the variant's name ("Wild
-- Leather Helmet of the Owl"), the saved names the item's ("Wild Leather Helmet", FM.LearnName). keys = name -> key
-- (FM.NameKeys). An item's own name comes first, so no item is taken for a variant of another; else the longest saved name
-- the mail's name goes on from after a space, of an item that can have a suffix ("Runecloth Bag", not saved yet, is no
-- Runecloth). The suffix is told by no word of it: it is in the client's language. nil without an item
function FM.MailKey(keys, name)
    if type(name) ~= "string" then return nil end
    if keys[name] then return keys[name] end
    for at = #name, 2, -1 do
        if name:byte(at) == 32 then
            local key = keys[name:sub(1, at - 1)]
            if key and CanVary(key) then return key end
        end
    end
    return nil
end

-- An AH search's answer this young tells the item's price: a click on a row of Buying or Selling checks an older one first
-- (seconds). Checked once, the price is good for as long as the row stays selected, as on Blizzard's pages (FRV-933, FRV-934)
FM.PRICE_FRESH = 60
-- Seconds such a check keeps Post or Buy waiting for its answer: a search and its second try. Then the last price known counts
FM.CHECK_WAIT = 8

-- The newest answer of an AH search that tells an item's listings and its time (scan/Search.lua), nil without one. The
-- item as a whole: the last full one (FM.live) or, partSince given, the first batch of a longer one (FM.livePartial) that
-- came at partSince or later. bonus: the listings of that "of the ..." variant, which a search of the variant alone tells
-- too (FRV-727: entry.bonusAt, FM.liveVariant); entry.bonus[bonus] without listings then means none listed.
-- listed: a part of a longer answer that lists nothing of the variant does not count (it may be listed further on); without
-- it the reader looks at entry.partial itself
function FM.LiveAnswer(key, bonus, partSince, listed)
    local best, bestAt
    local function Try(e, since)
        if type(e) ~= "table" then return end
        local at = not e.only and e.t or nil
        local alone = bonus and type(e.bonusAt) == "table" and e.bonusAt[bonus]
        if alone and (not at or alone > at) then at = alone end
        if type(at) ~= "number" or (since and at < since) or (bestAt and at <= bestAt) then return end
        best, bestAt = e, at
    end
    Try(FM.live and FM.live[key])
    local part = partSince and FM.livePartial and FM.livePartial[key]
    if part and listed and bonus and not (type(part.bonus) == "table" and part.bonus[bonus] and part.bonus[bonus][1])
        and not (type(part.bonusAt) == "table" and part.bonusAt[bonus]) then part = nil end
    if part then Try(part, partSince) end
    if bonus then Try(FM.liveVariant and FM.liveVariant[key]) end
    return best, bestAt
end

-- The item's last full answer while it is fresh (not from before what you did to it) and no snapshot came after it, and its time; bonus: of that variant
function FM.FreshAnswer(key, bonus)
    local live, t = FM.LiveAnswer(key, bonus)
    local last = FM.HouseR().last
    if not live or FM.Now() - t >= FM.PRICE_FRESH or FM.ListingsOld(key, bonus, live) or (last and last.t and last.t > t) then return nil end
    return live, t
end

-- Keep only the newest max entries of an append-only list (trimmed in batches)
function FM.CapList(list, max)
    local n = #list
    if n <= max + 100 then return end
    local drop = n - max
    for i = 1, max do
        list[i] = list[i + drop]
    end
    for i = n, max + 1, -1 do
        list[i] = nil
    end
end

function FM.Log(listName, record, max)
    local list = FM.R()[listName]
    list[#list + 1] = record
    FM.CapList(list, max)
end

---------------------------------------------------------------- what is kept between plans (FRV-770)
-- What a plan reads that a change of your bags, mail or gold leaves as it was is kept from one plan to the next, each piece
-- with what it was made of, and made again only once that is another one: the lines of the auction logs (FM.LogLines), your
-- auction lists (FM.KeptOf), the record of your listings (trade/Listings.lua), the deposits, the candidates and the picks
-- judged on their own (trade/picks/Kept.lua). Never saved. Without a piece a plan makes it: FM.kept = {} forgets them all
FM.kept = {}

-- What fn makes of a text, kept by name and id while the text stays the same. Shared: nobody writes into it
function FM.KeptOf(name, id, text, fn)
    local of = FM.kept[name] or {}
    FM.kept[name] = of
    local k = of[id]
    if not k or k.text ~= text then
        k = { text = text, made = fn(text) }
        of[id] = k
    end
    return k.made
end

-- The lines of a log newer than `from` (a minute), read and split: { i = its place, t = its minute, f = its fields } each, in
-- the log's order. The minute is read first: most lines of the logs are older and need no split (FRV-570)
function FM.ReadLog(list, from)
    local lines = {}
    for i, line in ipairs(type(list) == "table" and list or {}) do
        local t = FM.Dec(line:match("^[^,]*"))
        if t and t > from then lines[#lines + 1] = { i = i, t = t, f = FM.Split(line, ",") } end
    end
    return lines
end

-- The same of one of the realm's auction logs ("posts", "events", "invoices"), kept until the log changes: a line more, the
-- oldest gone, or one written again in its place (FM.postsVersion, FM.listingsVersion). Lines of an earlier `from` can be
-- among them: the caller asks each for its minute. Shared: nobody writes into them
function FM.LogLines(r, name, from)
    local list = type(r[name]) == "table" and r[name] or nil
    if not list then return {} end
    local logs = FM.kept.logs or {}
    FM.kept.logs = logs
    local k = logs[name]
    if not (k and k.list == list and k.n == #list and k.first == list[1] and k.last == list[#list]
        and k.posts == FM.postsVersion and k.listings == FM.listingsVersion and k.from <= from) then
        k = { list = list, n = #list, first = list[1], last = list[#list], posts = FM.postsVersion,
            listings = FM.listingsVersion, from = from, lines = FM.ReadLog(list, from) }
        logs[name] = k
    end
    return k.lines
end

-- The mails of one purchase (FRV-113). A mail holds at most ATTACHMENTS_MAX_RECEIVE (16, Blizzard_MailFrame) stacks:
-- a commodity purchase of more units arrives as several "buyer" mails sent together, the first ones full, each with
-- its part of the total (seen in the maintainer's mail of 2026-11-20 and 21: 480 Ruined Leather Scraps as 320 + 160,
-- 403 Medium Leather as 320 + 83, 407 Light Leather as 320 + 87; 16 stacks of 20). The purchase log has one line for
-- such a purchase and no mail of its units. The Profit tab (trade/Performance.lua) and what sets the purchase log by your
-- mail (trade/PurchaseMail.lua) give a line those mails
local SPLIT_WINDOW = 2 * 60 -- the mails of one purchase are sent within this of its line

-- Of `candidates` ({ qty, sent }, the caller's mails not taken yet), the mails of a purchase of qty units logged at t
-- that came as several: two or more sent within SPLIT_WINDOW of t whose units add up to qty, the largest first (the
-- full mails), or nil
function FM.SplitMails(candidates, qty, t)
    local near = {}
    for _, m in ipairs(candidates or {}) do
        if type(m.qty) == "number" and m.qty > 0 and m.qty < qty and type(m.sent) == "number"
            and math_abs(m.sent - t) <= SPLIT_WINDOW then
            near[#near + 1] = m
        end
    end
    if #near < 2 then return nil end
    table.sort(near, function(a, b)
        if a.qty ~= b.qty then return a.qty > b.qty end
        return math_abs(a.sent - t) < math_abs(b.sent - t)
    end)
    local out, sum = {}, 0
    for _, m in ipairs(near) do
        if sum + m.qty <= qty then
            out[#out + 1] = m
            sum = sum + m.qty
            if sum == qty then return #out >= 2 and out or nil end
        end
    end
    return nil
end

-- 1.1.1: every source keys items by plain item ID. Older Auctionator browse records were keyed
-- "itemID:suffixID" (one key per random suffix variant): fold their "b" records into the item ID key,
-- merging records of the same scan (lowest price, summed quantity). Runs once per realm bucket.
local KEY_VERSION = 2
FM.KEY_VERSION = KEY_VERSION -- the test of FRV-437 marks a bucket one above it

local function RecordTime(f)
    return Dec(string_sub(f[1], 2)) or 0
end

function FM.MigrateRealm(r)
    if type(r.keyVersion) == "number" and r.keyVersion >= KEY_VERSION then return end
    local suffixed = {}
    for key in pairs(r.items) do
        if type(key) == "string" and string_find(key, ":", 1, true) then
            suffixed[#suffixed + 1] = key
        end
    end
    local folded = {}
    for _, key in ipairs(suffixed) do
        local base = key:match("^(%d+)")
        local old = r.items[key]
        r.items[key] = nil
        r.names[key] = nil
        if base and r.depth[key] then
            local flag, current = r.depth[key], r.depth[base]
            if not current or (DEPTH_PRIORITY[flag] or 0) > (DEPTH_PRIORITY[current] or 0) then
                r.depth[base] = flag
            end
        end
        r.depth[key] = nil
        if base and type(old) == "table" and type(old.d) == "string" and old.d ~= "" then
            local target = folded[base]
            if not target then
                target = { list = {}, browse = {} }
                local item = r.items[base]
                for _, record in ipairs(FM.Split(item and item.d or "", ";")) do
                    local f = FM.Split(record, ",")
                    target.list[#target.list + 1] = f
                    if string_sub(record, 1, 1) == "b" then target.browse[f[1]] = f end
                end
                folded[base] = target
            end
            for _, record in ipairs(FM.Split(old.d, ";")) do
                if string_sub(record, 1, 1) == "b" then
                    local f = FM.Split(record, ",")
                    local into = target.browse[f[1]]
                    if into then
                        local a, b = Dec(into[2]), Dec(f[2])
                        if b and (not a or b < a) then into[2] = f[2] end
                        into[3] = Enc((Dec(into[3]) or 0) + (Dec(f[3]) or 0))
                        if f[4] == "1" then into[4] = "1" end
                    else
                        target.list[#target.list + 1] = f
                        target.browse[f[1]] = f
                    end
                end
            end
        end
    end
    for base, target in pairs(folded) do
        -- stable time order: deep records keep their order, so "=" records still follow their full record
        local list, rank = target.list, {}
        for i, f in ipairs(list) do rank[f] = i end
        table.sort(list, function(a, b)
            local ta, tb = RecordTime(a), RecordTime(b)
            if ta ~= tb then return ta < tb end
            return rank[a] < rank[b]
        end)
        local out = {}
        for i, f in ipairs(list) do out[i] = table_concat(f, ",") end
        local item = r.items[base]
        if not item then
            item = {}
            r.items[base] = item
        end
        item.d = table_concat(out, ";")
    end
    r.keyVersion = KEY_VERSION
end

---------------------------------------------------------------- whose line (FRV-230)
-- A purchase line written before 1.15.5 names no character ("t,key,qty,total,"). Until 1.63 such a line counted for
-- every character: a character made later got the first one's old purchases in its Profit tab, without what they
-- became. The line belongs to the character that wrote it, which the data cannot say, so it is read as the line of
-- the character whose own log line is nearest to it in time: the gold records, posts, AH mails, purchases and crafts
-- that name their character (a tie goes to the earlier line). With one character known at that time, that is the one.
-- Nothing is rewritten: the rule is applied at every read (trade/Performance.lua, scan/Worth.lua, trade/Crafts.lua,
-- trade/Cost.lua, trade/PriceHistory.lua). The answers are kept while the logs' oldest lines stay (a new line at their
-- end is nowhere near an old one): r -> { sig, list = { { t, who }, ... } by time, memo[t] = who or false }
local ownerIndex = setmetatable({}, { __mode = "k" })
local OWNER_LOGS = { "gold", "posts", "invoices", "buys", "crafts" }

local function OwnerIndex(r)
    local parts = {}
    for i, name in ipairs(OWNER_LOGS) do
        local list = r[name]
        parts[i] = type(list) == "table" and (tostring(list) .. tostring(list[1])) or "-"
    end
    local sig = table_concat(parts, "|")
    local index = ownerIndex[r]
    if index and index.sig == sig then return index end
    local list = {}
    local function Add(t, who)
        if t and who and who ~= "" then list[#list + 1] = { t, who, #list } end
    end
    local function Each(name, fn)
        for _, line in ipairs(type(r[name]) == "table" and r[name] or {}) do
            if type(line) == "string" then fn(line) end
        end
    end
    -- "stamp,char,..." (gold records, posts, AH mails by when they were sent)
    for _, name in ipairs({ "gold", "posts", "invoices" }) do
        Each(name, function(line)
            local stamp, who = line:match("^(%w+),([^,]*),")
            if stamp then Add(FM.Unstamp(stamp), who) end
        end)
    end
    -- "t,key,qty,total,char" and "t,key,units,made,char,..."
    Each("buys", function(line)
        local t, who = line:match("^(%d+),[^,]+,%d+,%d+,([^,]+)$")
        Add(tonumber(t), who)
    end)
    Each("crafts", function(line)
        local t, who = line:match("^(%d+),[^,]*,[^,]*,[^,]*,([^,]*)")
        Add(tonumber(t), who)
    end)
    table.sort(list, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[3] < b[3]
    end)
    index = { sig = sig, list = list, memo = {} }
    ownerIndex[r] = index
    return index
end

-- The character a log line of time t (epoch seconds) without a character belongs to; nil while no log names one
function FM.LineOwner(r, t)
    if type(r) ~= "table" or type(t) ~= "number" then return nil end
    local index = OwnerIndex(r)
    local known = index.memo[t]
    if known ~= nil then return known or nil end
    local list = index.list
    -- the last line of a character at or before t, and the first after it
    local lo, hi, at = 1, #list, 0
    while lo <= hi do
        local mid = math_floor((lo + hi) / 2)
        if list[mid][1] <= t then
            at = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    local before, after = list[at], list[at + 1]
    local who
    if before and after then
        who = (t - before[1] <= after[1] - t) and before[2] or after[2]
    elseif before or after then
        who = (before or after)[2]
    end
    index.memo[t] = who or false
    return who
end

-- The character of a purchase line: the one it names, else the rule above; "" while no log names any character
-- (then the line counts for every character, as all such lines did until 1.63)
function FM.BuyOwner(r, t, who)
    if type(who) == "string" and who ~= "" then return who end
    return FM.LineOwner(r, tonumber(t)) or ""
end

---------------------------------------------------------------- required level and rarity of gear (FRV-571)

-- The client tells an item's required level and rarity only once it has loaded the item, so the Upgrades tab loaded
-- every gear item of a snapshot to find the few inside its Level and Rarities. They belong to the item, not to a
-- character: ForeverMarketDB.gearInfo = { build = the client's version and build, items = { [itemID] = level * 10 +
-- rarity } }, account-wide, learned whenever the client has the item (trade/Upgrades.lua, trade/Database.lua). -1 = the
-- item's "of the ..." variants differ in one of the two: each is read from its own link
local VARIES = -1

local function ClientBuild()
    if type(GetBuildInfo) ~= "function" then return "" end
    local version, build = GetBuildInfo()
    return tostring(version) .. "." .. tostring(build)
end

-- At load (FM.InitializeSavedData): what another build said goes, so do the items no realm stores any more
function FM.GearInfoInit(db)
    local info, build = db.gearInfo, ClientBuild()
    if type(info) ~= "table" or type(info.items) ~= "table" or info.build ~= build then
        db.gearInfo = { build = build, items = {} }
        return
    end
    for itemID, value in pairs(info.items) do
        local stored = false
        for _, r in pairs(type(value) == "number" and db.realms or {}) do
            if type(r) == "table" and type(r.items) == "table" and r.items[tostring(itemID)] then stored = true end
        end
        if not stored then info.items[itemID] = nil end
    end
end

-- A gear item's required level and rarity as kept; nil while they are not known or its variants differ
function FM.GearInfo(itemID)
    local info = FM.db and FM.db.gearInfo
    local value = info and info.items[itemID]
    if not value or value == VARIES then return nil end
    return math_floor(value / 10), value % 10
end

-- Keeps what the client says of a gear item or of one variant of it; true when its variants differ
function FM.GearInfoLearn(itemID, minLevel, quality)
    local info = FM.db and FM.db.gearInfo
    if not info or type(itemID) ~= "number" or type(minLevel) ~= "number" or type(quality) ~= "number" then return false end
    local value, kept = minLevel * 10 + quality, info.items[itemID]
    if kept == nil then
        info.items[itemID] = value
    elseif kept ~= value then
        info.items[itemID] = VARIES
        return true
    end
    return false
end
