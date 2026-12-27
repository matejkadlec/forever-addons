-- ForeverFreeMarket core/Store.lua: the record of a scan that came soon after the one before joins the item's newest
-- record (FRV-436), and the readers see the same market as from the records apart

local H = require("harness")

local SCAN_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua" }
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua",
    "scan/Worth.lua", "trade/Performance.lua", "trade/PriceHistory.lua", "scan/Diff.lua", "trade/Cost.lua" }

local NAMES = { min = 2, qty = 3, n = 4, q5 = 5, q20 = 6, median = 7, own = 8, gap = 9, sold = 10, soldN = 11,
    soldVal = 12, amb = 13, rep = 14, new = 15, newMin = 16, ladder = 17, sales = 18, newLadder = 19, ownMin = 20,
    minOther = 21, soldLow = 22, scans = 23, buyScans = 24 }

local function Load(files)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or FILES)
    FM.InitializeSavedData()
    return FM, env
end

-- A deep record at minutes t with the named fields (numbers base36, strings as they are)
local function Record(FM, t, fields)
    local f = { "r" .. FM.Enc(t) }
    for name, value in pairs(fields) do
        f[NAMES[name]] = type(value) == "number" and FM.Enc(value) or value
    end
    local count = 0
    for i in pairs(f) do count = math.max(count, i) end
    for i = 1, count do f[i] = f[i] or "" end
    return table.concat(f, ",")
end

local function Field(FM, record, name)
    return FM.Split(record, ",")[NAMES[name]]
end

-- Rule: two full records of scans 15 minutes apart are one: the newer state, what both measured summed, the cheapest
-- new listing of both, the sales and new listings of both, the gaps and scans summed, the newer scan's time
H.test("detail merge: two full records of scans 15 minutes apart are one record", function()
    local FM = Load()
    local p = Record(FM, 1000, { min = 100, qty = 40, n = 6, gap = 15, sold = 4, soldN = 2, soldVal = 420, amb = 1,
        new = 3, newMin = 98, sales = "2s:2:0/2u:2:0", newLadder = "2q:3", soldLow = 4 })
    local n = Record(FM, 1015, { min = 104, qty = 37, n = 5, gap = 15, sold = 6, soldN = 1, soldVal = 600, rep = 2,
        new = 1, newMin = 103, sales = "2w:6:0", newLadder = "2v:1/2q:2", soldLow = 6 })
    local merged = FM.MergeDetail(p, n, function() return "" end)
    H.eq(merged ~= nil, true, "merged")
    local f = FM.Split(merged, ",")
    H.eq(f[1], "r" .. FM.Enc(1015), "the newer scan's time")
    H.eq(FM.Dec(f[2]), 104, "the newer state: min")
    H.eq(FM.Dec(f[3]), 37, "the newer state: qty")
    H.eq(FM.Dec(f[9]), 30, "gaps summed")
    H.eq(FM.Dec(f[10]), 10, "sold summed")
    H.eq(FM.Dec(f[11]), 3, "sold auctions summed")
    H.eq(FM.Dec(f[12]), 1020, "sold value summed")
    H.eq(FM.Dec(f[13]), 1, "sold or expired summed")
    H.eq(FM.Dec(f[14]), 2, "reposted summed")
    H.eq(FM.Dec(f[15]), 4, "new summed")
    H.eq(FM.Dec(f[16]), 98, "the cheapest new listing of both")
    H.eq(f[18], "2s:2:0/2u:2:0/2w:6:0", "the sales of both in time order")
    H.eq(f[19], "2q:5/2v:1", "the new listings of both by price")
    H.eq(FM.Dec(f[22]), 10, "units bought summed")
    H.eq(FM.Dec(f[23]), 2, "two scans")
    H.eq(FM.RecordScans(f), 2, "FM.RecordScans reads them")
    H.eq(FM.Dec(f[24]), 2, "both with a buy")
end)

-- Rule: an unchanged record keeps its form when both are unchanged, and gives way to the full one otherwise
H.test("detail merge: unchanged records join the full record, two unchanged ones stay compact", function()
    local FM = Load()
    local full = Record(FM, 1000, { min = 100, qty = 40, gap = 15, sold = 2, soldLow = 2 })
    local same1 = "r" .. FM.Enc(1015) .. ",=,f"
    H.eq(FM.MergeDetail(full, same1, function() return "" end),
        Record(FM, 1015, { min = 100, qty = 40, gap = 30, sold = 2, soldLow = 2, scans = 2, buyScans = 1 }),
        "full then unchanged: the full record at the newer time")
    local same0 = "r" .. FM.Enc(985) .. ",=,f"
    local full2 = Record(FM, 1000, { min = 101, qty = 39, gap = 15, sold = 1, soldLow = 1 })
    H.eq(FM.MergeDetail(same0, full2, function() return Record(FM, 970, { min = 100, qty = 40, gap = 15 }) end),
        Record(FM, 1000, { min = 101, qty = 39, gap = 30, sold = 1, soldLow = 1, scans = 2, buyScans = 1 }),
        "unchanged then full: the full record")
    H.eq(FM.MergeDetail(same0, full2, function() return "" end), nil,
        "unchanged with no full record before it: apart (nothing tells what it saw)")
    H.eq(FM.MergeDetail(same0, Record(FM, 1000, { qty = 0, gap = 15, sold = 3, soldLow = 3 }), function() return "" end),
        nil, "also when the newer one lists none")
    H.eq(FM.MergeDetail(same0, "r" .. FM.Enc(1000) .. ",=,f", function() return "" end),
        "r" .. FM.Enc(1000) .. ",=,u,2", "two unchanged: one unchanged record of two scans")
    H.eq(FM.MergeDetail("r" .. FM.Enc(1000) .. ",=,u,2", "r" .. FM.Enc(1015) .. ",=,f", function() return "" end),
        "r" .. FM.Enc(1015) .. ",=,19,3", "and a third")
end)

-- Rule: records stay apart when the newer scan came more than 30 minutes after the one before, when both would cover
-- more than an hour, when the older record is not the scan right before, when either has no gap, or for a browse record
H.test("detail merge: records stay apart past the limits", function()
    local FM = Load()
    local function Full(t, gap) return Record(FM, t, { min = 100, qty = 40, gap = gap }) end
    local none = function() return "" end
    H.eq(FM.MergeDetail(Full(1000, 15), Full(1031, 31), none), nil, "31 minutes after")
    H.eq(FM.MergeDetail(Full(1000, 50), Full(1015, 15), none), nil, "65 minutes together")
    H.eq(FM.MergeDetail(Full(1000, 45), Full(1015, 15), none) ~= nil, true, "60 minutes together merge")
    H.eq(FM.MergeDetail(Full(1000, 15), Full(1045, 15), none), nil, "the item was missing from the scans between")
    H.eq(FM.MergeDetail(Full(1000, 15), Full(1016, 15), none) ~= nil, true, "a minute of rounding")
    H.eq(FM.MergeDetail(Full(1000, nil), Full(1015, 15), none), nil, "the older one has no gap (a first scan)")
    H.eq(FM.MergeDetail(Full(1000, 15), Full(1015, nil), none), nil, "the newer one has no gap")
    H.eq(FM.MergeDetail("b" .. FM.Enc(1000) .. ",100,40", Full(1015, 15), none), nil, "a browse record")
    FM.LIMITS.detailMergeMinutes = 0
    H.eq(FM.MergeDetail(Full(1000, 15), Full(1015, 15), none), nil, "a limit of 0 merges nothing")
end)

-- Rule: records stay apart when others' cheapest price drops under 75% of the scan before (the drop "Cheapest now"
-- waits to see confirmed, trade/Cost.lua), or appears or vanishes; others' cheapest is field 21, else the cheapest
H.test("detail merge: a price drop of others keeps the records apart", function()
    local FM = Load()
    local none = function() return "" end
    local function Rec(t, fields)
        fields.gap, fields.qty = 15, fields.qty or 40
        return Record(FM, t, fields)
    end
    H.eq(FM.MergeDetail(Rec(1000, { min = 100 }), Rec(1015, { min = 74 }), none), nil, "74 after 100: apart")
    H.eq(FM.MergeDetail(Rec(1000, { min = 100 }), Rec(1015, { min = 75 }), none) ~= nil, true, "75 after 100: merged")
    H.eq(FM.MergeDetail(Rec(1000, { min = 100 }), Rec(1015, { min = 300 }), none) ~= nil, true, "a rise: merged")
    H.eq(FM.MergeDetail(Rec(1000, { min = 50, minOther = 100 }), Rec(1015, { min = 50, minOther = 80 }), none) ~= nil,
        true, "your cheaper auction aside: others' 80 after 100 merged")
    H.eq(FM.MergeDetail(Rec(1000, { min = 100, minOther = 120 }), Rec(1015, { min = 100, minOther = 70 }), none), nil,
        "others' 70 after 120: apart")
    H.eq(FM.MergeDetail(Rec(1000, { qty = 0 }), Rec(1015, { min = 100 }), none), nil, "listed again: apart")
    H.eq(FM.MergeDetail(Rec(1000, { min = 100 }), Rec(1015, { qty = 0 }), none), nil, "gone: apart")
    H.eq(FM.MergeDetail(Rec(1000, { qty = 0 }), Rec(1015, { qty = 0 }), none) ~= nil, true, "none in both: merged")
    -- an unchanged older record has the state of the full record before it
    local same = "r" .. FM.Enc(1000) .. ",=,f"
    H.eq(FM.MergeDetail(same, Rec(1015, { min = 70 }), function() return Rec(985, { min = 100 }) end), nil,
        "70 after an unchanged 100: apart")
    H.eq(FM.MergeDetail(same, Rec(1015, { min = 90 }), function() return Rec(985, { min = 100 }) end) ~= nil, true,
        "90 after an unchanged 100: merged")
end)

-- Rule: "Cheapest now" leaves a price far under the scan before out until a later scan shows it too, also when the
-- later scans' records merge: the scan before is the merged record's older scan
H.test("detail merge: Cheapest now confirms a drop as with the records apart", function()
    local FM = Load()
    local t0 = 500000
    local function Scan(t, min)
        FM.AppendDetail("2589", Record(FM, t, { min = min, qty = 40, gap = 15 }), t)
    end
    -- a search at minutes t with others' auctions at 50 and 100 (FM.FreshUnitPrice reads the newer search)
    local function SearchAt(t)
        FM.Item("2589").a = FM.Enc(t) .. "|1|x:" .. FM.Enc(10) .. ":" .. FM.Enc(500) .. ":x:o,x:" .. FM.Enc(10) .. ":"
            .. FM.Enc(1000) .. ":x:o"
        return FM.FreshUnitPrice("2589")
    end
    Scan(t0, 100)
    Scan(t0 + 15, 50)
    H.eq(#FM.DetailRecords(FM.Item("2589")), 2, "the drop stays its own record")
    H.eq(SearchAt(t0 + 18), 100, "one scan at 50: not yet")
    Scan(t0 + 30, 50)
    H.eq(#FM.DetailRecords(FM.Item("2589")), 2, "the next scan joins the drop's record")
    H.eq(SearchAt(t0 + 33), 50, "two scans at 50: confirmed")
    Scan(t0 + 45, 50)
    H.eq(SearchAt(t0 + 48), 50, "three: still")
    H.eq(SearchAt(t0 + 52), 50, "a search after the merged record")
end)

-- Rule: a relist burst is capped scan by scan when records merge (FM.Buyers would have capped each record apart), and a
-- merged record is never capped again, also when its sums look like a burst
H.test("detail merge: the relist cap of buyers applies scan by scan and never again", function()
    local FM = Load()
    -- 100 listed before; the older scan: 10 of 100 gone (no burst); the newer: 40 of 95 gone, 30 new (a burst)
    local before = Record(FM, 985, { min = 100, qty = 100, gap = 15 })
    local p = Record(FM, 1000, { min = 100, qty = 95, gap = 15, sold = 10, new = 5, soldLow = 10 })
    local n = Record(FM, 1015, { min = 100, qty = 85, gap = 15, sold = 40, new = 30, soldLow = 40 })
    local merged = FM.MergeDetail(p, n, function() return before end)
    -- 10 + min(40, 0.15 x 95 = 14.25) = 24.25, whole units
    H.eq(FM.Dec(Field(FM, merged, "soldLow")), 24, "units bought, the burst capped against the scan right before")
    local f = FM.Split(merged, ",")
    H.eq((FM.BoughtUnits(f, 100)), 24, "never capped again (50 of 100 gone, 35 new would be a burst)")
    H.eq((FM.BoughtUnits(FM.Split(n, ","), 95)), 95 * 0.15, "a record of one scan is capped")
    H.eq((FM.BoughtUnits(FM.Split(p, ","), 100)), 10, "no burst: soldLow")
    -- the older part a burst against what was listed before it (an unchanged record carries its full record's)
    local p2 = Record(FM, 1000, { min = 100, qty = 95, gap = 15, sold = 50, new = 45, soldLow = 50 })
    local n2 = Record(FM, 1015, { min = 100, qty = 95, gap = 15 })
    local beforeList = before .. ";r" .. FM.Enc(970) .. ",=,f"
    H.eq(FM.Dec(Field(FM, FM.MergeDetail(p2, n2, function() return beforeList end), "soldLow")), 15,
        "the older part capped against the units listed before it")
end)

-- Rule: an unchanged record carries the scans it holds (its fourth field) when it is expanded and when the record it
-- refers to is folded away
H.test("detail merge: an unchanged record of several scans keeps them when expanded and materialized", function()
    local FM, env = Load()
    local f = FM.ExpandUnchanged(FM.Split("r" .. FM.Enc(1015) .. ",=,u,2", ","), FM.Split(Record(FM, 1000,
        { min = 100, qty = 40, gap = 15 }), ","))
    H.eq(f[9], "u", "the gap")
    H.eq(FM.RecordScans(f), 2, "the scans")
    H.eq(FM.RecordScans(FM.ExpandUnchanged(FM.Split("r" .. FM.Enc(1015) .. ",=,f", ","), nil)), 1, "one scan")
    -- the full record folded into the daily rollup: the unchanged one after it is written out with its scans
    local item = FM.Item("2589")
    item.d = Record(FM, 1000, { min = 100, qty = 40, gap = 15 }) .. ";r" .. FM.Enc(5000) .. ",=,u,2"
    FM.PruneDetail(item, 1000 + 72 * 60 + 10, "2589")
    H.eq(item.d, Record(FM, 5000, { min = 100, qty = 40, gap = 30, scans = 2 }), "materialized with its scans")
    H.eq(env ~= nil, true, "loaded")
end)

-- Rule: a merged record folds into the daily rollup as the scans it holds: its prices and units listed count as
-- often, so the day's snapshots and averages stay what the records apart give
-- Rule (FRV-925): the 72 hour fold makes an unchanged record full, a copy of the state before it that measured nothing
-- itself. It names no units gone, so it is no record from before 1.4 and the item's buyers stay measured
H.test("fold: an unchanged record made full leaves the item's buyers measured, units without soldLow are an estimate", function()
    local FM = Load()
    local t0 = 500000
    local function Buyers(item, now)
        local b = FM.Buyers(FM.DetailRecords(item), now)
        return { b.perDay, b.oldStyle, b.intervals }
    end
    local function Scan(at, qty, sold, soldLow)
        return Record(FM, t0 + at, { min = 1000, qty = qty, n = 4, gap = 60, sold = sold, soldN = sold and 1, soldLow = soldLow })
    end
    local later = t0 + 72 * 60 + 30 -- the first record is over 72 hours old
    local rest = { "r" .. FM.Enc(t0 + 60) .. ",=," .. FM.Enc(60), Scan(120, 17, 3, 3), Scan(180, 15, 2, 2) }
    local item = { d = Scan(0, 20, nil, 0) .. ";" .. table.concat(rest, ";") }
    H.same(Buyers(item, t0 + 190), { 5 / 240 * 1440, false, 2 }, "before the fold: 5 units over 4 hours")
    FM.PruneDetail(item, later, "2589")
    H.eq(Field(FM, item.d:match("^[^;]*"), "min"), FM.Enc(1000), "the unchanged record was made full")
    H.same(Buyers(item, later), { 5 / 180 * 1440, false, 2 }, "after it: 5 units over the 3 hours left, no estimate")

    local old = { d = Scan(120, 17, 10) .. ";" .. Scan(180, 15, 2, 2) }
    H.same(Buyers(old, t0 + 190), { 5 / 120 * 1440, true, 2 }, "10 units gone without soldLow: 30% of them, an estimate")
end)

H.test("detail merge: a merged record folds into the daily rollup as its scans", function()
    local FM = Load()
    local apart, joined = FM.Item("1"), FM.Item("2")
    apart.d = Record(FM, 1000, { min = 100, qty = 40, gap = 15, sold = 1 }) .. ";"
        .. Record(FM, 1015, { min = 100, qty = 40, gap = 15, sold = 2 })
    joined.d = Record(FM, 1015, { min = 100, qty = 40, gap = 30, sold = 3, scans = 2 })
    FM.PruneDetail(apart, 1015 + 72 * 60 + 10, "1")
    FM.PruneDetail(joined, 1015 + 72 * 60 + 10, "2")
    H.eq(joined.d, nil, "folded")
    H.eq(joined.r, apart.r, "the same daily rollup")
end)

---------------------------------------------------------------- an evening at the AH, merged and apart

-- A small market of two items scanned every `every` minutes for `count` scans from `start` (minutes since FM.EPOCH):
-- a commodity with buyers, new listings, a quiet hour and a relist burst, and a single item that sells once in a while.
-- The same pseudo random market every run
local function Market(FM, env, start, every, count)
    local seed = 12345
    local function Random(n)
        seed = (seed * 1103515245 + 12345) % 2147483648
        return math.floor(seed / 65536) % n -- the high bits: the low ones of this generator repeat soon
    end
    -- lot sizes in turn, so a lot bought is seldom read as reposted (the Diff takes a gone auction with a new one of
    -- its size near its price for a repost)
    local serial = 0
    local function Lot()
        serial = serial + 1
        return 5 + serial % 40
    end
    local cloth, gear = {}, {}
    for i = 1, 30 do cloth[#cloth + 1] = { count = Lot(), unit = 95 + Random(20) } end
    for i = 1, 4 do gear[#gear + 1] = { count = 1, unit = 2400 + 50 * i } end
    local function Cheapest(list)
        table.sort(list, function(a, b) return a.unit < b.unit end)
    end
    for scan = 1, count do
        local quiet = scan >= 14 and scan <= 18
        if scan > 1 and not quiet then
            Cheapest(cloth)
            -- buyers: whole auctions off the cheapest end
            for _ = 1, Random(4) do table.remove(cloth, 1) end
            for _ = 1, Random(4) do cloth[#cloth + 1] = { count = Lot(), unit = 95 + Random(25) } end
            -- sellers keep the market stocked over days
            if #cloth < 15 then
                for _ = 1, 3 do cloth[#cloth + 1] = { count = Lot(), unit = 95 + Random(25) } end
            end
            if scan == 25 then
                -- a relist burst: most auctions gone from the cheap end and as many posted again
                Cheapest(cloth)
                for _ = 1, math.floor(#cloth * 0.6) do table.remove(cloth, 1) end
                -- (larger lots than any other: the Diff reads a gone auction with a new one of its size as reposted)
                for _ = 1, 6 do cloth[#cloth + 1] = { count = 50 + Random(10), unit = 100 + Random(10) } end
            end
            if Random(5) == 0 and #gear > 1 then
                Cheapest(gear)
                table.remove(gear, 1)
            end
            if Random(6) == 0 then gear[#gear + 1] = { count = 1, unit = 2300 + 25 * Random(10) } end
        end
        env.clock = FM.EPOCH + (start + (scan - 1) * every) * 60
        local snap = FM.NewSnapshot("test")
        for _, a in ipairs(cloth) do FM.SnapshotAdd(snap, "2589", nil, a.count, a.count * a.unit, nil, 3) end
        for _, a in ipairs(gear) do FM.SnapshotAdd(snap, "4306", nil, a.count, a.unit, nil, 3) end
        FM.FinalizeSnapshot(snap, function() end)
        env.FlushTimers()
    end
    return start + (count - 1) * every
end

-- The evening's scans (a load of the scan files alone: no trade pass after them), then its items in a load of the
-- readers, whose clock stands at the last scan
local function Evening(mergeMinutes, every, count)
    local scanner, scanEnv = Load(SCAN_FILES)
    if mergeMinutes then scanner.LIMITS.detailMergeMinutes = mergeMinutes end
    local last = Market(scanner, scanEnv, 300 * 1440 + 17 * 60, every, count)
    local FM, env = Load()
    FM.R().items = scanner.R().items
    FM.R().scans = scanner.R().scans
    env.clock = FM.EPOCH + last * 60
    return FM, env, last
end

-- Sums over an item's expanded records: a field, the gaps, the scans held
local function Sums(FM, key)
    local out = { records = 0, scans = 0, gap = 0 }
    for name in pairs(NAMES) do out[name] = 0 end
    for _, f in ipairs(FM.DetailRecords(FM.R().items[key])) do
        out.records = out.records + 1
        out.scans = out.scans + FM.RecordScans(f)
        if not f.unchanged then
            for _, name in ipairs({ "sold", "soldN", "soldVal", "amb", "rep", "new" }) do
                out[name] = out[name] + (FM.Dec(f[NAMES[name]]) or 0)
            end
        end
        out.gap = out.gap + (FM.Dec(f[9]) or 0)
    end
    return out
end

local function Near(a, b, share, what)
    H.eq(a ~= nil and b ~= nil, true, what .. ": both known")
    if math.abs(a - b) > share * math.max(math.abs(a), math.abs(b)) then
        error(string.format("%s: %s and %s differ by more than %d%%", what, tostring(a), tostring(b), share * 100), 2)
    end
end

-- Rule (the ticket's measure): an evening of 15-minute scans keeps at most two records an hour, every sale and every
-- minute of the scans is still counted, and C/8h, C/24h, the buyers, the usual and fair price and the flip signals
-- read the same market as from the records apart (the buyers to the unit the relist cap rounds)
H.test("detail merge: 10 hours of 15-minute scans read the same as the records apart", function()
    local merged, _, now = Evening(nil, 15, 41)
    local apart = Evening(0, 15, 41)
    local nowMinutes, nowT = now, merged.EPOCH + now * 60
    for _, key in ipairs({ "2589", "4306" }) do
        local a, b = Sums(merged, key), Sums(apart, key)
        H.eq(a.records < b.records, true, key .. ": fewer records (" .. a.records .. " of " .. b.records .. ")")
        H.eq(a.scans, b.records, key .. ": the scans the records hold")
        for _, name in ipairs({ "gap", "sold", "soldN", "soldVal", "amb", "rep", "new" }) do
            H.eq(a[name], b[name], key .. ": " .. name .. " summed")
        end
        -- at most two records in any clock hour
        local perHour = {}
        for _, f in ipairs(merged.DetailRecords(merged.R().items[key])) do
            local hour = math.floor(merged.RecordMinutes(f[1]) / 60)
            perHour[hour] = (perHour[hour] or 0) + 1
            H.eq(perHour[hour] <= 2, true, key .. ": at most two records in hour " .. hour)
        end
        -- C/8h and C/24h (the rate of 12 hours; of 3 days), from the stored records and from the expanded ones
        for _, window in ipairs({ 12 * 60, 72 * 60 }) do
            H.eq(merged.SoldPer12h(key, nowMinutes, window), apart.SoldPer12h(key, nowMinutes, window),
                key .. ": sold per 12h over " .. window)
            H.eq(merged.SoldPer12h(key, nowMinutes, window, merged.DetailRecords(merged.R().items[key])),
                apart.SoldPer12h(key, nowMinutes, window), key .. ": the same from the expanded records")
        end
        local ba = merged.Buyers(merged.DetailRecords(merged.R().items[key]), nowMinutes)
        local bb = apart.Buyers(apart.DetailRecords(apart.R().items[key]), nowMinutes)
        H.eq(ba.auctions, bb.auctions, key .. ": the auctions buyers took")
        H.eq(ba.intervals, bb.intervals, key .. ": the scans with a buy (Picks' trust)")
        if bb.perDay then
            -- whole units: the relist cap's units are rounded once per merged record
            H.eq(math.abs(ba.perDay - bb.perDay) * 10 * 60 / 1440 <= 1, true,
                key .. ": buyers a day " .. tostring(ba.perDay) .. " and " .. tostring(bb.perDay))
        else
            H.eq(ba.perDay, nil, key .. ": no buyers either")
        end
        local _, _, na = merged.PriceRange3d(key, nowT)
        local _, _, nb = apart.PriceRange3d(key, nowT)
        H.eq(na, nb, key .. ": the 3 days' scans with a price")
        Near(merged.FairPrice(key, nowT, true), apart.FairPrice(key, nowT, true), 0.05, key .. ": fair price")
        -- the price history's day: the scans with the item and those that carried the price before
        local pa, pb = merged.PriceSeries(key, "day").periods, apart.PriceSeries(key, "day").periods
        H.eq(#pa, #pb, key .. ": price history days")
        for i, p in ipairs(pb) do
            H.eq(pa[i].n, p.n, key .. ": scans with it on day " .. i)
            H.eq(pa[i].car, p.car, key .. ": scans without it on day " .. i)
            Near(pa[i].value, p.value, 0.05, key .. ": the day's average price")
        end
        -- the view of each scan as "Past 3 days" rebuilds it: every scan finds the item
        local idx = merged.RecordIndex()
        for _, line in ipairs(merged.R().scans) do
            local stamp = line:match("^(r[^,]*)")
            local va = merged.RecordView(stamp, idx).Get(key)
            local vb = apart.RecordView(stamp, apart.RecordIndex()).Get(key)
            H.eq(va ~= nil, vb ~= nil, key .. ": a view of scan " .. stamp)
        end
    end
    -- the relist burst was capped: the buyers of the records apart are under their raw units
    local raw = 0
    for _, f in ipairs(apart.DetailRecords(apart.R().items["2589"])) do raw = raw + (apart.Dec(f[22]) or 0) end
    local bought = apart.Buyers(apart.DetailRecords(apart.R().items["2589"]), nowMinutes)
    H.eq(raw * 1440 / Sums(apart, "2589").gap > bought.perDay + 1, true, "the relist burst was capped apart")
    -- the flip signals: the scans counted, the usual price known in both
    local sa = merged.FlipSignals("2589", nowT)
    local sb = apart.FlipSignals("2589", nowT)
    H.eq(sa.records, sb.records, "flip signals: the scans their records hold")
    H.eq(sb.records >= 24, true, "flip signals: enough scans for a usual price")
    Near(sa.u72, sb.u72, 0.05, "flip signals: the 72h usual price")
    Near(sa.swing, sb.swing, 0.25, "flip signals: the swing")
end)

-- Rule: the swing of the flip rule is known after as many scans as with the records apart (6 hours of 15-minute scans:
-- 25 scans in 7 records)
H.test("detail merge: the flip rule's swing after 6 hours of 15-minute scans", function()
    local merged, _, now = Evening(nil, 15, 25)
    local apart = Evening(0, 15, 25)
    local nowT = merged.EPOCH + now * 60
    local sa, sb = merged.FlipSignals("2589", nowT), apart.FlipSignals("2589", nowT)
    H.eq(sb.swing ~= nil and sb.u72 ~= nil, true, "apart: a swing and a usual price")
    H.eq(sa.swing ~= nil and sa.u72 ~= nil, true, "merged: a swing and a usual price")
    Near(sa.swing, sb.swing, 0.25, "the swing")
end)

-- Rule: over 4 days of 15-minute scans the usual price (the median of each day's scan minimums, the folded days from
-- their rollups), the 3 days' sales and the flip rule's usual prices, units listed and swing read the same as from the
-- records apart
H.test("detail merge: 4 days of 15-minute scans give the same usual price and 3 days' sales", function()
    local merged, _, now = Evening(nil, 15, 4 * 96)
    local apart = Evening(0, 15, 4 * 96)
    local nowT = merged.EPOCH + now * 60
    for _, key in ipairs({ "2589", "4306" }) do
        local ua, ra = merged.UsualPrice(key, nowT)
        local ub, rb = apart.UsualPrice(key, nowT)
        Near(ua, ub, 0.03, key .. ": usual price")
        Near(ra, rb, 0.03, key .. ": usual price of the last 2 days")
        Near(merged.SoldPer12h(key, now, 72 * 60), apart.SoldPer12h(key, now, 72 * 60), 0.03, key .. ": sold per 12h, 3 days")
        H.eq(merged.R().items[key].r ~= nil and apart.R().items[key].r ~= nil, true, key .. ": folded days in both")
        local sa, sb = merged.FlipSignals(key, nowT), apart.FlipSignals(key, nowT)
        Near(sa.u72, sb.u72, 0.03, key .. ": the flip rule's 72h usual price")
        Near(sa.u7d, sb.u7d, 0.03, key .. ": its 7 days' usual price")
        Near(sa.listed72, sb.listed72, 0.1, key .. ": the units listed")
        Near(sa.swing, sb.swing, 0.1, key .. ": the swing")
    end
end)

-- Rule: a scan that missed the item is never read as one a merged record holds, also when the scans' times are off whole
-- minutes (stamps floored, gaps rounded: the record's time less its gap lands a minute before the scan before its first)
H.test("detail merge: the scan before a merged record's first keeps its own state", function()
    local scanner, scanEnv = Load(SCAN_FILES)
    local start = 300 * 1440 + 10 * 60
    local stamps = {}
    -- the cloth listed, gone for two scans, listed again for two that merge; scans 15 min 40 s apart
    for scan, listed in ipairs({ true, false, false, true, true }) do
        scanEnv.clock = scanner.EPOCH + start * 60 + (scan - 1) * 940
        local snap = scanner.NewSnapshot("test")
        if listed then scanner.SnapshotAdd(snap, "2589", nil, 20, 2000, nil, 3) end
        scanner.SnapshotAdd(snap, "4306", nil, 1, 2500, nil, 3)
        scanner.FinalizeSnapshot(snap, function() end)
        scanEnv.FlushTimers()
        stamps[scan] = "r" .. scanner.Enc(math.floor((scanEnv.clock - scanner.EPOCH) / 60))
    end
    local FM, env = Load()
    FM.R().items, FM.R().scans = scanner.R().items, scanner.R().scans
    env.clock = scanEnv.clock
    local records = FM.DetailRecords(FM.R().items["2589"])
    local newest = records[#records]
    H.eq(FM.RecordScans(newest), 2, "the last two scans in one record")
    H.eq(FM.RecordMinutes(newest[1]) - FM.Dec(newest[9]) < FM.RecordMinutes(stamps[3]), true,
        "its time less its gap lands before the scan that missed the item")
    -- the price history's day: three scans with the cloth, the two without it carry its price
    local day = FM.PriceSeries("2589", "day").periods[1]
    H.eq(day.n, 3, "scans with it")
    H.eq(day.car, 2, "scans without it")
    -- the view of each scan as "Past 3 days" rebuilds it (the second scan's record: none listed)
    local idx = FM.RecordIndex()
    for scan, has in ipairs({ true, false, false, true, true }) do
        H.eq(FM.RecordView(stamps[scan], idx).Get("2589") ~= nil, has, "a view of scan " .. scan)
    end
end)

-- Rule: the scans a merged record holds come from the scan log, so its first scan counts also when its gap counts from a
-- feed import a few minutes before it (the import takes R.last: the gap is short, the record's span starts late)
H.test("detail merge: a merged record's first scan counts after a feed import", function()
    local scanner, scanEnv = Load(SCAN_FILES)
    local start = 300 * 1440 + 10 * 60
    local stamps = {}
    local function Scan(minutes)
        scanEnv.clock = scanner.EPOCH + (start + minutes) * 60
        local snap = scanner.NewSnapshot("test")
        scanner.SnapshotAdd(snap, "2589", nil, 20, 2000, nil, 3)
        scanner.SnapshotAdd(snap, "4306", nil, 1, 2500, nil, 3)
        scanner.FinalizeSnapshot(snap, function() end)
        scanEnv.FlushTimers()
        stamps[#stamps + 1] = "r" .. scanner.Enc(start + minutes)
    end
    Scan(0)
    -- a feed snapshot of 10:12 imported at a /reload: the scan log's "api" line and R.last (scan/Feed.lua, Finish)
    local r = scanner.R()
    r.last = { t = scanner.EPOCH + (start + 12) * 60, fp = r.last.fp, source = "api" }
    r.scans[#r.scans + 1] = "r" .. scanner.Enc(start + 12) .. ",api,1,1"
    Scan(15)
    Scan(30)
    local FM, env = Load()
    FM.R().items, FM.R().scans = scanner.R().items, scanner.R().scans
    env.clock = scanEnv.clock
    local records = FM.DetailRecords(FM.R().items["2589"])
    H.eq(#records, 2, "the first scan's record and one of the two after the import")
    H.eq(FM.Dec(records[2][9]), 18, "its gap counts from the feed snapshot")
    H.eq(FM.RecordScans(records[2]), 2, "two scans")
    local day = FM.PriceSeries("2589", "day").periods[1]
    H.eq(day.n, 3, "scans with it")
    H.eq(day.car, 0, "none without it")
    local idx = FM.RecordIndex()
    for i, stamp in ipairs(stamps) do
        H.eq(FM.RecordView(stamp, idx).Get("2589") ~= nil, true, "a view of scan " .. i)
    end
end)

-- Rule: scans further apart than 30 minutes write their records as before
H.test("detail merge: 40-minute scans write a record each", function()
    local merged = Evening(nil, 40, 12)
    local apart = Evening(0, 40, 12)
    H.eq(merged.R().items["2589"].d, apart.R().items["2589"].d, "the same records")
    H.eq(merged.R().items["4306"].d, apart.R().items["4306"].d, "the same records of the single item")
end)
