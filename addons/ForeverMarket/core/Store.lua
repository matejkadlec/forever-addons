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
local string_find = string.find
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
    if isDeep then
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

    n = n + 1
    if minPrice then
        nMin = nMin + 1
        sumMin = sumMin + minPrice
        minMin = minMin and math_min(minMin, minPrice) or minPrice
    end
    if othersPrice then
        nOth = nOth + 1
        sumOth = sumOth + othersPrice
        minOth = minOth and math_min(minOth, othersPrice) or othersPrice
    end
    sumQty = sumQty + qty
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

-- An unchanged deep record "r<t>,=,<gap>" copies the market state of the previous full deep record
local CARRIED = { 2, 3, 4, 5, 6, 7, 8, 17, 20, 21 }
function FM.ExpandUnchanged(f, previous)
    local out = { f[1] }
    if previous then
        for _, i in ipairs(CARRIED) do out[i] = previous[i] end
    end
    out[9] = f[3]
    out.unchanged = true
    for i = 2, 21 do
        if out[i] == nil then out[i] = "" end
    end
    local count = 21
    while count > 1 and out[count] == "" do count = count - 1 end
    for i = count + 1, 21 do out[i] = nil end
    return out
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

function FM.AppendDetail(key, record, nowMinutes)
    local item = FM.Item(key)
    if item.d and item.d ~= "" then
        item.d = item.d .. ";" .. record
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
    if f[2] == "=" then
        local records = FM.DetailRecords(item)
        return records[#records]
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
function FM.GearSnapshot()
    local last = FM.R().last
    if type(last) == "table" and type(last.gear) == "table" and type(last.fp) == "table" then return last.t end
    return nil
end

-- One gear item's listings of others in the latest snapshot: { { variant, bonus, buyout, n, band }, ... } (buyout =
-- the cheapest of that variant, n = its auctions, band = the time left of the cheapest). A key without an entry in
-- r.last.gear has one variant "" with the cheapest of its fingerprints not marked "@". nil without gear data or when
-- the snapshot has no auction of others of it
function FM.GearListings(key)
    if not FM.GearSnapshot() then return nil end
    local last = FM.R().last
    local list = {}
    local entry = last.gear[key]
    if type(entry) == "string" then
        for variant, min, n, band in string.gmatch(entry, "([%d:]*)=(%w+):(%w+):(%d)") do
            list[#list + 1] = { variant = variant, bonus = FM.GearBonusKey(variant), buyout = Dec(min), n = Dec(n),
                band = tonumber(band) }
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
                best = { variant = "", bonus = "", buyout = buyout, band = band }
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

-- Items you posted or searched (and those added by hand with /fm watch until 1.80) keep full depth (the ladder, single
-- sales, new listings) in their records: R.depth[key] = the reason (FRV-144: R.watch until 1.80)
local DEPTH_PRIORITY = FM.DEPTH_PRIORITY
function FM.KeepsDepth(key)
    local r = FM.R()
    return r.depth[key] and true or false
end

-- flag: "p" posted by you, "s" searched ("m" by hand until 1.80); a stronger reason replaces a weaker one
function FM.KeepDepth(key, flag)
    local depth = FM.R().depth
    local current = depth[key]
    if not current or (DEPTH_PRIORITY[flag] or 0) > (DEPTH_PRIORITY[current] or 0) then
        depth[key] = flag
    end
end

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

-- The mails of one purchase (FRV-113). A mail holds at most ATTACHMENTS_MAX_RECEIVE (16, Blizzard_MailFrame) stacks:
-- a commodity purchase of more units arrives as several "buyer" mails sent together, the first ones full, each with
-- its part of the total (seen in the maintainer's mail of 2026-11-20 and 21: 480 Ruined Leather Scraps as 320 + 160,
-- 403 Medium Leather as 320 + 83, 407 Light Leather as 320 + 87; 16 stacks of 20). The purchase log has one line for
-- such a purchase and no mail of its units. The Profit tab (trade/Performance.lua) and the purchase log's repair
-- (trade/Cost.lua) give a line those mails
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
