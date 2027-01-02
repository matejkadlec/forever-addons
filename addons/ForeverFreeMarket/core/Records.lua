local _, FM = ...

-- An item's records of recent scans (item.d, ";" separated, oldest first): reading them, merging the records of scans close
-- together and adding one. Out of core/Store.lua (FRV-883), which sweeps the items; core/Rollups.lua folds the old ones.
-- Field layout is documented in REFERENCE.md and parsed by tools/fm_analyze.py.

local Enc, Dec = FM.Enc, FM.Dec
local math_min = math.min
local ipairs = ipairs
local type = type
local string_byte = string.byte
local string_find = string.find
local string_gmatch = string.gmatch
local string_match = string.match
local string_sub = string.sub
local table_concat = table.concat

-- Time (minutes since EPOCH) of a record string, it starts with one type letter
local function RecordMinutes(record)
    local comma = string_find(record, ",", 1, true)
    return Dec(string_sub(record, 2, (comma or 0) - 1))
end
FM.RecordMinutes = RecordMinutes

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

-- The last record of a ";" list that fits a pattern (one of the two below), nil without one. Looked for from the end, in a short
-- piece of the list that grows until it holds one (FRV-1224): the newest record is asked for once per item and scan
local TAIL = 300
local DEEP_RECORD = "^.*;(r[^;]*)"                 -- a deep one
local FULL_RECORD = "^.*;(r[^,;]*,[^=;][^;]*)"     -- a deep one that is not "=" (unchanged)
local function LastRecord(list, pattern)
    local size, span = #list, TAIL
    while span < size do
        local record = string_match(string_sub(list, -span), pattern)
        if record then return record end
        span = span * 4
    end
    return string_match(";" .. list, pattern)
end

-- The newest full deep record of a ";" list of records (an unchanged one carries its state): its units listed, what
-- FM.Buyers takes as the units listed before the record after them, and its cheapest price; found false without one
local function NewestFull(detail)
    local record = LastRecord(detail, FULL_RECORD)
    if not record then return nil, nil, false end
    local f = FM.Split(record, ",")
    return Dec(f[3]) or 0, Cheapest(f), true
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
    local record = detail and LastRecord(detail, DEEP_RECORD)
    if not record then return nil end
    local f = FM.Split(record, ",")
    if f[2] ~= "=" then return f end
    local full = LastRecord(detail, FULL_RECORD) -- (the newest one is unchanged: this one is before it)
    return FM.ExpandUnchanged(f, full and FM.Split(full, ","))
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
