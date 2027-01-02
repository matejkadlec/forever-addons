-- ForeverFreeMarket core/Store.lua: the sweep after login (FRV-435) applies to every item the limits the writes apply to the
-- item they write: what no later scan or search touches leaves the saved data too

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua" }

local NOW = 900 * 1440 + 17 * 60 -- minutes since FM.EPOCH (mid 2028: a year of months before it)

local function Load(before)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES, before)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW * 60
    return FM, env
end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end

-- A full deep record at minutes t: min 100, qty 40, gap 60, one sold
local function Deep(FM, t)
    return table.concat({ "r" .. FM.Enc(t), "2s", "14", "5", "", "", "", "", "1o", "1", "1", "2s", "", "", "", "", "",
        "", "", "", "", "1" }, ",")
end

-- The game's tonumber, which reads no base36 number above 2^32-1 (FRV-924)
local function ClientNumbers(env) env.tonumber = H.ClientToNumber end

-- The sweep to its end: what it returned (the keys it changed, nil when it did not run)
local function Sweep(FM, env)
    local result = "not done"
    FM.SweepItems(function(changed) result = changed end)
    env.FlushTimers()
    return result
end

-- Rule: an item last seen 5 days ago has its records folded into the daily rollups exactly as FM.PruneDetail folds them
-- at the item's next scan; an item seen an hour ago keeps every value as it was
H.test("sweep: an item that left the AH is folded as its next scan would, a fresh one stays as it is", function()
    local FM, env = Load()
    local r = FM.R()
    local old, fresh = FM.Item("2589"), FM.Item("4306")
    old.d = Deep(FM, NOW - 5 * 1440 - 60) .. ";" .. Deep(FM, NOW - 5 * 1440) .. ";r" .. FM.Enc(NOW - 5 * 1440 + 60) .. ",=,1o"
    fresh.d = Deep(FM, NOW - 120) .. ";" .. Deep(FM, NOW - 60)
    fresh.r = "D" .. FM.Enc(math.floor(NOW / 1440) - 3) .. ",4,4,2s,b4,2s,1,2s,0,3c"
    local expected = Copy(old)
    FM.PruneDetail(expected, NOW, "2589")
    local before = Copy(fresh)
    local version = FM.dataVersion or 0
    H.eq(Sweep(FM, env), 1, "one item changed")
    H.same(r.items["2589"], expected, "folded as FM.PruneDetail folds")
    H.eq(r.items["2589"].d, nil, "no record left")
    H.eq(type(r.items["2589"].r), "string", "a daily rollup")
    H.same(r.items["4306"], before, "the fresh item untouched")
    H.eq(FM.dataVersion, version + 1, "the readers read the data again")
    H.eq(Sweep(FM, env), 0, "a second sweep changes nothing")
    H.eq(FM.dataVersion, version + 1, "and asks for no new read")
end)

-- Rule (FRV-924): a sum of prices above 2^32-1 copper (429,496g) is read back right, so the average price stays that of the
-- scans: a day of 10 scans at 60,000g, folded record by record, and a month of 10 such days, folded day by day
H.test("sweep: a day's and a month's average price stay right above 429,496g", function()
    local FM, env = Load(ClientNumbers)
    local price = 60000 * 10000
    local day = math.floor(NOW / 1440) - 5
    local records = {}
    for i = 0, 9 do
        records[#records + 1] = table.concat({ "r" .. FM.Enc(day * 1440 + i * 60), FM.Enc(price), "1", "1", "", "", "", "", "1o",
            "1", "1", FM.Enc(price), "", "", "", "", "", "", "", "", "", "1" }, ",")
    end
    local item = FM.Item("19019")
    item.d = table.concat(records, ";")
    Sweep(FM, env)
    H.eq(item.d, nil, "every record folded")
    local f = FM.Split(item.r, ",")
    H.eq(f[1], "D" .. FM.Enc(day), "one day")
    H.eq(FM.Dec(f[3]), 10, "10 scans with a price")
    H.eq(FM.Dec(f[4]), price, "the lowest price")
    H.eq(FM.Dec(f[5]) / 10, price, "the average price")
    H.eq(FM.Dec(f[8]) / FM.Dec(f[7]), price, "the average price of the units sold")
    -- the first 10 days of March 2028, all older than FM.LIMITS.rollupDays
    local days = {}
    for d = 790, 799 do
        days[#days + 1] = table.concat({ "D" .. FM.Enc(d), "1", "1", FM.Enc(price), FM.Enc(price), "1", "1", FM.Enc(price), "0", "1o" }, ",")
    end
    item.r = table.concat(days, ";")
    Sweep(FM, env)
    H.eq(item.r, nil, "every day folded")
    local m = FM.Split(item.m, ",")
    H.eq(m[1], "M" .. FM.Enc(FM.MonthOfDay(790)), "one month")
    H.eq(FM.Dec(m[2]), 10, "10 days with a price")
    H.eq(FM.Dec(m[3]) / 10, price, "the average of the days' prices")
    H.eq(FM.Dec(m[9]) / FM.Dec(m[8]), price, "the average price of the units sold in the month")
end)

-- Rule: daily rollups older than LIMITS.rollupDays go into the monthly ones and monthly ones past LIMITS.monthlyDays
-- leave, also for an item without records; an entry with nothing left is removed
H.test("sweep: old rollups age and an empty entry leaves", function()
    local FM, env = Load()
    local r = FM.R()
    local today = math.floor(NOW / 1440)
    local aged = FM.Item("1")
    aged.r = "D" .. FM.Enc(today - 70) .. ",4,4,2s,b4,2s,1,2s,0,3c;D" .. FM.Enc(today - 2) .. ",4,4,2s,b4,2s,1,2s,0,3c"
    local gone = FM.Item("2")
    gone.m = "M" .. FM.Enc(FM.MonthOfDay(today - 500)) .. ",1,2s,2s,4,4,14"
    local expected = Copy(aged)
    FM.PruneDetail(expected, NOW, "1") -- no records: nothing
    H.eq(expected.r, aged.r, "PruneDetail alone leaves an item without records as it is")
    H.eq(Sweep(FM, env), 2, "both changed")
    H.eq(r.items["1"].r, "D" .. FM.Enc(today - 2) .. ",4,4,2s,b4,2s,1,2s,0,3c", "the recent day stays")
    H.eq(type(r.items["1"].m), "string", "the old day in its month")
    H.eq(r.items["2"], nil, "a month past a year gone, and the entry with it")
end)

-- Rule: search records older than LIMITS.searchDays and the last search's auctions of that age leave; newer ones stay
H.test("sweep: old searches and the old last search's auctions leave", function()
    local FM, env = Load()
    local r = FM.R()
    local cutoff = NOW - FM.LIMITS.searchDays * 1440
    local item = FM.Item("2589")
    item.s = "s" .. FM.Enc(cutoff - 10) .. ",i,1,1,2s:1;s" .. FM.Enc(cutoff + 10) .. ",i,1,1,2t:1"
    item.a = FM.Enc(cutoff + 10) .. "|1|2t:1"
    local old = FM.Item("4306")
    old.s = "s" .. FM.Enc(cutoff - 20) .. ",i,1,1,2s:1"
    old.a = FM.Enc(cutoff - 20) .. "|1|2s:1"
    old.v = "1"
    H.eq(Sweep(FM, env), 2, "two changed")
    H.eq(r.items["2589"].s, "s" .. FM.Enc(cutoff + 10) .. ",i,1,1,2t:1", "the newer search stays")
    H.eq(r.items["2589"].a, FM.Enc(cutoff + 10) .. "|1|2t:1", "with its auctions")
    H.same(r.items["4306"], { v = "1" }, "both gone, the variants mark stays")
end)

-- Rule: a depth flag "p" or "s" leaves when the item was neither posted nor searched within LIMITS.searchDays, is no
-- price watch, not in the sniper's list, in no list of your auctions and got no reason this session; "m" stays
H.test("sweep: depth flags stay only while there is a reason", function()
    local FM, env = Load()
    local r = FM.R()
    local cutoff = NOW - FM.LIMITS.searchDays * 1440
    r.depth = { stale = "p", staleS = "s", byHand = "m", posted = "p", postedOld = "p", watched = "s", sniped = "s",
        listed = "p", searched = "s", session = "s" }
    r.posts = { FM.Enc(NOW - 1440) .. ",Tester,posted,1,2s,2,i", FM.Enc(cutoff - 5) .. ",Tester,postedOld,1,2s,2,i" }
    r.watchlist = { watched = { lo = 100 } }
    r.snipe = { list = { "sniped" }, saved = {} }
    r.owned = { Tester = { t = 0, list = "9z:listed:1:2s::300", v = 2 } }
    FM.Item("searched").s = "s" .. FM.Enc(NOW - 60) .. ",i,1,1,2s:1"
    FM.Item("stale").d = Deep(FM, NOW - 30)
    FM.KeepDepth("session", "s")
    Sweep(FM, env)
    local left = {}
    for key, flag in pairs(r.depth) do left[#left + 1] = key .. "=" .. flag end
    table.sort(left)
    H.eq(table.concat(left, " "), "byHand=m listed=p posted=p searched=s session=s sniped=s watched=s",
        "the flags with a reason")
    H.eq(r.items.stale.d, Deep(FM, NOW - 30), "the item's records stay without the flag")
end)

-- Rule: the sweep waits while a scan is read or saved, the feed imports or a pass that reads the records runs, and
-- goes on after
H.test("sweep: it waits while something else reads or writes the records", function()
    local FM, env = Load()
    local r = FM.R()
    FM.Item("2589").d = Deep(FM, NOW - 5 * 1440)
    FM.feedImporting = true
    local result = "not done"
    FM.SweepItems(function(changed) result = changed end)
    H.eq(result, "not done", "waiting")
    H.eq(r.items["2589"].d, Deep(FM, NOW - 5 * 1440), "nothing changed yet")
    FM.feedImporting = nil
    env.FlushTimers()
    H.eq(result, 1, "done after")
    H.eq(r.items["2589"].d, nil, "folded")
    FM.deep = { state = "saving" }
    FM.Item("4306").d = Deep(FM, NOW - 5 * 1440)
    result = "not done"
    FM.SweepItems(function(changed) result = changed end)
    H.eq(result, "not done", "waiting while a scan is saved")
    FM.deep = nil
    env.FlushTimers()
    H.eq(result, 1, "done after it")
end)

-- Rule: data a newer build saved is left alone
H.test("sweep: data of a newer build is left alone", function()
    local FM, env = Load()
    FM.Item("2589").d = Deep(FM, NOW - 5 * 1440)
    FM.dataNewer = true
    H.eq(Sweep(FM, env), nil, "did not run")
    H.eq(FM.R().items["2589"].d, Deep(FM, NOW - 5 * 1440), "untouched")
end)

-- Rule: it runs once a session, 20 seconds after login, slice by slice
H.test("sweep: once a session after login, a slice of items at a time", function()
    local FM, env = Load()
    for i = 1, 450 do FM.Item(tostring(i)).d = Deep(FM, NOW - 5 * 1440) end
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_LOGIN")
    local left = 0
    for _ in pairs(FM.R().items) do left = left + 1 end
    H.eq(left, 450, "nothing at login itself")
    env.FlushTimers()
    for i = 1, 450 do H.eq(FM.R().items[tostring(i)].d, nil, "item " .. i .. " folded") end
end)

-- 60 days of lines, the newest 3 days ago: each with its own price, units and departures, every 7th day with yours apart
local function SixtyDays(FM)
    local today, lines = math.floor(NOW / 1440), {}
    for ago = 62, 3, -1 do
        local low = 1000 + ago * 7
        local f = { "D" .. FM.Enc(today - ago), "4", "4", FM.Enc(low), FM.Enc(low * 4 + 40), FM.Enc(50 + ago), FM.Enc(ago % 5),
            FM.Enc(ago % 5 * low), "0", ago % 3 == 0 and "0" or "1o" }
        if ago % 7 == 0 then f[11], f[12], f[13] = "3", FM.Enc(low + 5), FM.Enc((low + 5) * 3 + 9) end
        lines[#lines + 1] = table.concat(f, ",")
    end
    return lines
end

-- Rule (FRV-882): the daily rollups past LIMITS.rollupDays (30) go into their months once at the first sweep: the months hold
-- the same days, scans, sums, lows, units and departures as those days did; the lines within stay byte for byte; the bucket is
-- marked, and a second sweep changes nothing
H.test("sweep: 60 days of daily rollups become 30 and their months, nothing lost", function()
    local FM, env = Load()
    local r = FM.R()
    local lines, today = SixtyDays(FM), math.floor(NOW / 1440)
    H.eq(FM.LIMITS.rollupDays, 30, "30 days")
    r.items["2589"] = { r = table.concat(lines, ";") }
    local want, kept = {}, {}
    for _, text in ipairs(lines) do
        local f = FM.Split(text, ",")
        local day = FM.Dec(f[1]:sub(2))
        if day >= today - 30 then
            kept[#kept + 1] = text
        else
            local id = FM.MonthOfDay(day)
            local m = want[id] or { days = 0, sum = 0, low = math.huge, scans = 0, n = 0, qty = 0, sold = 0, val = 0, measured = 0 }
            want[id] = m
            local n, low, sum = FM.RollupOthers(f)
            m.days, m.sum, m.low, m.scans = m.days + 1, m.sum + sum / n, math.min(m.low, low), m.scans + n
            m.n, m.qty = m.n + FM.Dec(f[2]), m.qty + FM.Dec(f[6])
            m.sold, m.val = m.sold + FM.Dec(f[7]), m.val + FM.Dec(f[8])
            if FM.Dec(f[10]) > 0 then m.measured = m.measured + 1 end
        end
    end
    H.eq(#kept, 28, "the lines of 30 to 3 days ago")
    H.eq(FM.DailyFoldDue(r), true, "not folded yet")
    H.eq(Sweep(FM, env), 1, "the item changed")
    local item = r.items["2589"]
    H.eq(item.r, table.concat(kept, ";"), "the lines within 30 days, byte for byte")
    local months = 0
    for text in item.m:gmatch("[^;]+") do
        months = months + 1
        local f = FM.Split(text, ",")
        local m = want[FM.Dec(f[1]:sub(2))]
        -- a sum of averages is saved in whole copper, rounded as each day joins it
        H.eq(math.abs(FM.Dec(f[3]) - m.sum) <= m.days, true, "the month's sum of its days' averages")
        H.same({ FM.Dec(f[2]), FM.Dec(f[4]), FM.Dec(f[5]), FM.Dec(f[6]), FM.Dec(f[7]), FM.Dec(f[8]), FM.Dec(f[9]), FM.Dec(f[10]) },
            { m.days, m.low, m.scans, m.n, m.qty, m.sold, m.val, m.measured }, "the month's days")
        want[FM.Dec(f[1]:sub(2))] = nil
    end
    H.eq(next(want), nil, "every month of them")
    H.eq(months > 0, true, "months")
    H.eq(r.dailyVersion, 1, "marked")
    local after = Copy(r.items)
    H.eq(Sweep(FM, env), 0, "a second sweep changes nothing")
    H.same(r.items, after, "nothing")
end)

-- Rule (FRV-882): until the mark is set the sweep takes 20 items a frame, then 200; a session that ends before its end leaves
-- no mark; a watch's "Cheapest of the last N days" above 30 becomes 30 with the mark, once; a newer build's mark stays
H.test("sweep: the first fold in small steps, the watches' days with its mark", function()
    local FM, env = Load()
    local r = FM.R()
    local frames = {}
    env.C_Timer.After = function(_, fn) frames[#frames + 1] = fn end
    for i = 1, 50 do FM.Item(tostring(i)).r = table.concat(SixtyDays(FM), ";") end
    r.watchlist = { a = { y = 45, m = { y = 5 } }, b = { y = 7 }, c = { d = 100 } }
    local function Folded()
        local n = 0
        for _, item in pairs(r.items) do if item.m then n = n + 1 end end
        return n
    end
    FM.SweepItems()
    H.eq(Folded(), 20, "20 in the first frame")
    table.remove(frames, 1)()
    H.eq(Folded(), 40, "20 more")
    H.eq(r.dailyVersion, nil, "no mark yet")
    H.eq(r.watchlist.a.y, 45, "nor the watches")
    table.remove(frames, 1)()
    H.eq(Folded(), 50, "all")
    H.eq(r.dailyVersion, 1, "marked at the end")
    H.same(r.watchlist, { a = { y = 30, m = { y = 5 } }, b = { y = 7 }, c = { d = 100 } }, "45 days became 30, the rest stays")
    r.dailyVersion = 2
    r.watchlist.a.y = 45
    FM.SweepItems()
    H.eq(#frames, 0, "marked: all 50 in one frame")
    H.eq(r.dailyVersion, 2, "a newer build's mark stays")
    H.eq(r.watchlist.a.y, 45, "and what it wrote")
end)
