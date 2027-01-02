local _, FM = ...

-- An item's records of recent scans (item.d, ";" separated, oldest first): the two formats they are saved in, reading them,
-- merging the records of scans close together and adding one. Out of core/Store.lua (FRV-883), which sweeps the items;
-- core/Rollups.lua folds the old ones. Both formats are documented in REFERENCE.md and read by tools/fm_analyze.py.

local Enc, Dec = FM.Enc, FM.Dec
local math_min = math.min
local ipairs = ipairs
local type = type
local string_byte = string.byte
local string_find = string.find
local string_match = string.match
local string_sub = string.sub
local table_concat = table.concat
local strsplit = strsplit or function(sep, s) return unpack(FM.Split(s, sep)) end -- (as core/Codec.lua: none outside the client)

-- Time (minutes since EPOCH) of a record string, it starts with one type letter
local function RecordMinutes(record)
    local comma = string_find(record, ",", 1, true)
    return Dec(string_sub(record, 2, (comma or 0) - 1))
end
FM.RecordMinutes = RecordMinutes

---------------------------------------------------------------- the two formats (FRV-883)
-- The old one: every field between commas ("r<t>,min,qty,...", 22 to 24 of them, most of them empty), "r<t>,=,<gap>" for an
-- unchanged market, "b<t>,..." for a browse. Scans, the feed and every reader speak it. 40% of what the records took was
-- commas, and much of the rest repeated the field beside it (units = auctions for gear, the new cheapest = the cheapest).
-- The compact one, for a full deep record with another before it: "c", the minutes since that one (two characters),
-- three characters that say which fields are empty, repeat another or are written, then the written ones between commas.
-- "d" is the same with two more characters for the fields few records have (yours, full depth, merged scans). What it
-- cannot hold exactly stays in the old one, and so does the first record of an item: the times after it count from there.
-- Nothing saved is rewritten: a list may hold both, its old ones are folded away after LIMITS.detailHours.
-- An older build reads a compact record's time as one far ahead and leaves it where it is (letters and digits only), but its
-- scans still fold the first record of an item, and those behind it then have no time (FM.PruneDetail drops them)
local DEEP, BROWSE = 114, 98         -- "r", "b"
local COMPACT, COMPACT_MORE = 99, 100 -- "c", "d"
local DELTA_MAX = 1295 -- minutes two base36 characters hold (21.6 hours)
local DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
-- The fields of "d", in the order their values follow the others: yours, ladder, sales, new ladder, your cheapest, others'
-- cheapest, scans, scans with a buy
local MORE = { 8, 17, 18, 19, 20, 21, 23, 24 }

-- A number as `width` characters of DIGITS
local function Code(n, width)
    local out = ""
    for _ = 1, width do
        local digit = n % 62
        out = string_sub(DIGITS, digit + 1, digit + 1) .. out
        n = (n - digit) / 62
    end
    return out
end

local function Uncode(text)
    local n = 0
    for i = 1, #text do n = n * 62 + (string_find(DIGITS, string_sub(text, i, i), 1, true) or 1) - 1 end
    return n
end

-- What the three characters say, by their text and by their number. A state of a field: EMPTY, WRITTEN, or what it repeats.
-- For reading it is turned into places: layout[i] = where field i stands in the row { "", "0", gap, the written values... }
-- (Compact below), so a record is read without a question per field: a pass reads hundreds of thousands
local EMPTY, WRITTEN = 0, 3
local NONE, ZERO, GAP = 1, 2, 3 -- the row's places before the values
local codes, layouts = {}, {}
local function Layout(text)
    local n = Uncode(text)
    local function Take(states)
        local state = n % states
        n = (n - state) / states
        return state
    end
    local priced = Take(2) == 1  -- the cheapest price and the units near it (2, 5, 6) are known
    local same4, same5, same6 = Take(2) == 1, Take(2) == 1, Take(2) == 1 -- auctions = units; field 5 = units; 6 = 5
    local median, gap = Take(4), Take(4) -- 1 = the cheapest price; 1 = the minutes since the record before, 2 = one more
    local sold, same11 = Take(2) == 1, Take(2) == 1 -- fields 10 to 12 are written; 11 = the units sold
    local low = Take(4)          -- soldLow: 1 = "0", 2 = the units sold
    local amb, rep, new = Take(2) == 1, Take(2) == 1, Take(2) == 1 -- written
    local newMin = Take(4)       -- 1 = the cheapest price, 2 = the median
    local at = GAP
    local function Written(is)
        if not is then return NONE end
        at = at + 1
        return at
    end
    local l = { after = gap == 2 and 1 or 0 }
    l[2] = Written(priced)
    l[3] = Written(true)
    l[4] = same4 and l[3] or Written(true)
    l[5] = same5 and l[3] or Written(priced)
    l[6] = same6 and l[5] or Written(priced)
    l[7] = median == 1 and l[2] or Written(median == WRITTEN)
    l[9] = (gap == 1 or gap == 2) and GAP or Written(gap == WRITTEN)
    l[10] = Written(sold)
    l[11] = same11 and l[10] or Written(sold)
    l[12] = Written(sold)
    l[13], l[14], l[15] = Written(amb), Written(rep), Written(new)
    l[16] = newMin == 1 and l[2] or newMin == 2 and l[7] or Written(newMin == WRITTEN)
    l[22] = low == 1 and ZERO or low == 2 and l[10] or Written(low == WRITTEN)
    l.last = at -- the values of "d" follow
    layouts[text] = l
    return l
end

-- Which of MORE the two characters name
local mores = {}
local function More(text)
    local n, list = Uncode(text), {}
    for i = 1, #MORE do
        if n % 2 == 1 then list[#list + 1] = MORE[i] end
        n = (n - n % 2) / 2
    end
    mores[text] = list
    return list
end

-- Minutes by their two characters, and the stamp of a deep record by its minutes (every item of a scan asks for the same)
local deltas, stamps = {}, {}
local function Delta(text)
    local delta = Dec(text) or 0
    deltas[text] = delta
    return delta
end
local function Stamp(minutes)
    local stamp = stamps[minutes]
    if not stamp then
        stamp = "r" .. Enc(minutes)
        stamps[minutes] = stamp
    end
    return stamp
end

local function IsCompact(detail, at)
    local letter = string_byte(detail, at)
    return letter == COMPACT or letter == COMPACT_MORE
end

-- Minutes of the record that starts at `at` of a ";" list; before = those of the record before it. nil when nothing tells
-- them: a compact one without a record before it (an older build cut that one off), or a stamp that is no number
local function MinutesAt(detail, at, before)
    if not IsCompact(detail, at) then return Dec(string_match(detail, "^.([^,;]*)", at)) end
    if not before then return nil end
    local text = string_sub(detail, at + 1, at + 2)
    return before + (deltas[text] or Delta(text))
end
FM.RecordMinutesAt = MinutesAt

-- The fields of a compact record, as the old format has them; stamp: its own, the rest as the pattern COMPACT_PARTS cuts it
local COMPACT_PARTS = "^([cd])(..)(...)([^;]*)()" -- the letter, the time, the layout, the values; where it ends
local function Compact(stamp, letter, time, code, body)
    local l = layouts[code] or Layout(code)
    local more
    if letter == "d" then
        more, body = string_sub(body, 1, 2), string_sub(body, 3)
        more = mores[more] or More(more)
    end
    local v = { "", "0", Enc((deltas[time] or Delta(time)) + l.after), strsplit(",", body) }
    local f = { stamp, v[l[2]], v[l[3]], v[l[4]], v[l[5]], v[l[6]], v[l[7]], "", v[l[9]], v[l[10]], v[l[11]], v[l[12]], v[l[13]],
        v[l[14]], v[l[15]], v[l[16]], "", "", "", "", "", v[l[22]] }
    if more then
        local i = l.last
        for _, field in ipairs(more) do
            i = i + 1
            if field == 24 and not f[23] then f[23] = "" end
            f[field] = v[i]
        end
    end
    return f
end

-- The fields of the record that starts at `at` ("=" not expanded), and where the next one starts; minutes: its own (MinutesAt)
local function FieldsAt(detail, at, minutes)
    if not IsCompact(detail, at) then
        local record = string_match(detail, "^[^;]*", at)
        return FM.Split(record, ","), at + #record + 1
    end
    local letter, time, code, body, stop = string_match(detail, COMPACT_PARTS, at)
    return Compact(minutes and Stamp(minutes) or "r", letter, time, code, body), stop + 1
end
FM.RecordFieldsAt = FieldsAt

-- A record (its text in the old format) as it is saved behind one of the minute `before`: compact when it is a full deep
-- record the compact format holds exactly, else as it is
function FM.PackRecord(record, before)
    if not before or string_byte(record, 1) ~= DEEP then return record end
    local f = FM.Split(record, ",")
    local count, minutes = #f, RecordMinutes(record)
    if count < 22 or count > 24 or (count > 22 and f[count] == "") or not minutes then return record end
    local delta = minutes - before
    if delta < 1 or delta > DELTA_MAX or f[1] ~= Stamp(minutes) then return record end
    local min, qty, n, q5, q20, median, sold = f[2], f[3], f[4], f[5], f[6], f[7], f[10]
    local priced, left = min ~= "", sold ~= ""
    if qty == "" or n == "" or (q5 ~= "") ~= priced or (q20 ~= "") ~= priced or (median ~= "" and not priced)
        or (f[11] ~= "") ~= left or (f[12] ~= "") ~= left then
        return record
    end

    local v, number, unit = {}, 0, 1 -- the values written; the layout's number (the order of Layout)
    local function Put(state, states, written)
        number = number + state * unit
        unit = unit * states
        if written then v[#v + 1] = written end
    end
    Put(priced and 1 or 0, 2, priced and min)
    v[#v + 1] = qty
    Put(n == qty and 1 or 0, 2, n ~= qty and n)
    Put(priced and q5 == qty and 1 or 0, 2, priced and q5 ~= qty and q5)
    Put(priced and q20 == q5 and 1 or 0, 2, priced and q20 ~= q5 and q20)
    local state = median == "" and EMPTY or median == min and 1 or WRITTEN
    Put(state, 4, state == WRITTEN and median)
    local gap = f[9]
    state = gap == "" and EMPTY or gap == Enc(delta) and 1 or gap == Enc(delta + 1) and 2 or WRITTEN
    Put(state, 4, state == WRITTEN and gap)
    Put(left and 1 or 0, 2, left and sold)
    Put(left and f[11] == sold and 1 or 0, 2, left and f[11] ~= sold and f[11])
    if left then v[#v + 1] = f[12] end
    local low = f[22]
    local lowState = low == "" and EMPTY or low == "0" and 1 or (left and low == sold) and 2 or WRITTEN
    Put(lowState, 4)
    for i = 13, 15 do Put(f[i] ~= "" and 1 or 0, 2, f[i] ~= "" and f[i]) end
    local newMin = f[16]
    state = newMin == "" and EMPTY or newMin == min and 1 or newMin == median and 2 or WRITTEN
    Put(state, 4, state == WRITTEN and newMin)
    if lowState == WRITTEN then v[#v + 1] = low end

    local more, bit = 0, 1
    for _, field in ipairs(MORE) do
        if f[field] and f[field] ~= "" then
            more = more + bit
            v[#v + 1] = f[field]
        end
        bit = bit * 2
    end
    local code = codes[number]
    if not code then
        code = Code(number, 3)
        codes[number] = code
    end
    local time = Enc(delta)
    if delta < 36 then time = "0" .. time end
    return (more > 0 and "d" or "c") .. time .. code .. (more > 0 and Code(more, 2) or "") .. table_concat(v, ",")
end

-- Where a ";" list of records ends: the start of the newest record, its minutes and those of the one before it; the start
-- and the minutes of the newest deep one, and of the newest deep one that is full (not "=")
local function Ends(detail)
    local at, size = 1, #detail
    local last, lastMinutes, before, deep, deepMinutes, full, fullMinutes
    while at <= size do
        last, before, lastMinutes = at, lastMinutes, MinutesAt(detail, at, lastMinutes)
        if string_byte(detail, at) ~= BROWSE then
            deep, deepMinutes = at, lastMinutes
            if IsCompact(detail, at) or not string_find(detail, "^[^,;]*,=", at) then full, fullMinutes = at, lastMinutes end
        end
        at = (string_find(detail, ";", at, true) or size) + 1
    end
    return last, lastMinutes, before, deep, deepMinutes, full, fullMinutes
end

-- Minutes of the newest record of an item's list, nil without one
function FM.NewestMinutes(detail)
    if type(detail) ~= "string" or detail == "" then return nil end
    local _, minutes = Ends(detail)
    return minutes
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
    local lastFull, minutes
    local at, size, n = 1, #detail, 0
    while at <= size do
        local f
        local letter, time, code, body, stop = string_match(detail, COMPACT_PARTS, at)
        if letter then
            -- one without a record before it has no time and is left out (MinutesAt)
            minutes = minutes and minutes + (deltas[time] or Delta(time))
            if minutes then
                f = Compact(stamps[minutes] or Stamp(minutes), letter, time, code, body)
                lastFull = f
            end
            at = stop + 1
        else
            minutes = MinutesAt(detail, at)
            f, at = FieldsAt(detail, at, minutes)
            if string_byte(f[1], 1) == DEEP then
                if f[2] == "=" then f = FM.ExpandUnchanged(f, lastFull) else lastFull = f end
            end
        end
        if f then
            n = n + 1
            list[n] = f
        end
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
    local _, _, _, _, _, full, fullMinutes = Ends(detail)
    if not full then return nil, nil, false end
    local f = FieldsAt(detail, full, fullMinutes)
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

-- A new record of an item (its text in the old format, as a scan or the feed gives it) behind its others
function FM.AppendDetail(key, record, nowMinutes)
    local item = FM.Item(key)
    local detail = item.d
    if detail and detail ~= "" then
        local start, newest, before = Ends(detail)
        local minutes = RecordMinutes(record)
        local merged
        -- (only a record this close can join the newest one: MergeDetail's own limit)
        if newest and minutes and minutes - newest <= FM.LIMITS.detailMergeMinutes + 1 then
            merged = MergeDetail(table_concat(FieldsAt(detail, start, newest), ","), record, function()
                return start > 1 and string_sub(detail, 1, start - 2) or ""
            end)
        end
        if merged then
            item.d = string_sub(detail, 1, start - 1) .. FM.PackRecord(merged, before)
        else
            item.d = detail .. ";" .. FM.PackRecord(record, newest)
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
    local start, minutes, _, _, _, full, fullMinutes = Ends(detail)
    local f = FieldsAt(detail, start, minutes)
    if f[2] == "=" and string_byte(f[1], 1) == DEEP then -- unchanged since the last full deep record before it
        return FM.ExpandUnchanged(f, full and FieldsAt(detail, full, fullMinutes))
    end
    return f
end

-- Last full deep record (expanded), used to decide whether the next one is unchanged
function FM.LatestDeepRecord(item)
    local detail = item and item.d
    if not detail or detail == "" then return nil end
    local _, _, _, deep, deepMinutes, full, fullMinutes = Ends(detail)
    if not deep then return nil end
    local f = FieldsAt(detail, deep, deepMinutes)
    if f[2] ~= "=" then return f end
    return FM.ExpandUnchanged(f, full and FieldsAt(detail, full, fullMinutes))
end

-- Estimated units sold per 24h from deep scan diffs of the last 48 hours.
-- Ambiguous disappearances (could have expired) count half. Returns nil without enough coverage.
function FM.SoldPerDay(key, nowMinutes)
    local item = FM.R().items[key]
    local detail = item and item.d
    if not detail then return nil end
    local since = (nowMinutes or Dec(FM.Stamp())) - 48 * 60
    local sold, gap = 0, 0
    local at, size, minutes = 1, #detail, nil
    while at <= size do
        minutes = MinutesAt(detail, at, minutes)
        if minutes and minutes >= since and string_byte(detail, at) ~= BROWSE then
            local f = FieldsAt(detail, at, minutes)
            local g = Dec(f[2] == "=" and f[3] or f[9])
            if g and g > 0 then
                gap = gap + g
                if f[2] ~= "=" then
                    sold = sold + (Dec(f[10]) or 0) + 0.5 * (Dec(f[13]) or 0)
                end
            end
        end
        at = (string_find(detail, ";", at, true) or size) + 1
    end
    if gap < 180 then return nil end
    return sold * 1440 / gap
end
