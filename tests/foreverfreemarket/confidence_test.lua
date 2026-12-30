-- ForeverFreeMarket trade/Confidence.lua: the real chance that a listing sells within 2, 8 and 24 hours (FRV-1020, measured in
-- FRV-1015), and the day's buyers and answers of a daily rollup (core/Rollups.lua) it reads.
-- Rules:
--   * the calculation (FM.ConfidenceOf) on the ticket's examples, within 0.2 points
--   * a term whose input is missing counts nothing; buyers not known: one fixed chance; the result is 1% to 99%
--   * an answer = a record whose new auctions' cheapest is at or under the cheapest of the record before it, a post of yours
--     at that price aside
--   * buyers and answers a day come from 7 days: the 72 hours of records and the daily lines that hold both; a line from an
--     older version holds neither and counts nothing
--   * a view is at most 90 minutes old: your last search, also as it was saved, else the latest scan
--   * your listings that did not sell out: of 3 days, at the price or up to 1% dearer, 30 minutes old or cancelled

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/Confidence.lua" }
local B = F.Base36
local NOW = 400000 -- minutes since FM.EPOCH
local KEY = "2488"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + NOW * 60
    FM.InitializeSavedData()
    FM.PlayerName = function() return "Tester" end
    return FM, FM.R(), env
end

-- A chance within 0.2 points of the percent given
local function Near(got, percent, what)
    H.eq(math.abs(got * 100 - percent) <= 0.2, true, string.format("%s: %.2f%%, expected %.1f%%", what, got * 100, percent))
end
local function Three(FM, i, expected, what)
    for n, hours in ipairs({ 2, 8, 24 }) do Near((FM.ConfidenceOf(i, hours)), expected[n], what .. ", " .. hours .. "h") end
end

local function With(base, more)
    local out = {}
    for k, v in pairs(base) do out[k] = v end
    for k, v in pairs(more) do
        if v == "none" then out[k] = nil else out[k] = v end
    end
    return out
end

---------------------------------------------------------------- the calculation

local ITEM = { units = 3, listed = 1, perDay = 4.7, bought = 4.3, answers = 13.0, price = 498997, usual = 554608, unsold = 2, cost = 393310 }

H.test("confidence: an item's chance for 2, 8 and 24 hours (the ticket's examples)", function()
    local FM = Load()
    Three(FM, ITEM, { 3.4, 5.0, 6.8 }, "3 units over one listed, two of three days unsold")
    Three(FM, With(ITEM, { listed = 0, price = 434970, unsold = 0 }), { 17.4, 25.9, 32.6 }, "cheaper, none listed, none unsold")
    local one = { units = 1, listed = 0, perDay = 3.3, bought = 4.3, answers = 13.0, price = 428996, usual = 554608, unsold = 0,
        cost = 393310, under = 0, at = 0 }
    Three(FM, one, { 36.2, 50.0, 58.1 }, "a view with none under or at the price")
    Three(FM, With(one, { under = 4 }), { 26.6, 38.3, 46.2 }, "4 units of others under it")
    Three(FM, { units = 8, listed = 0, perDay = 96.5, bought = 66.2, answers = 11.8, price = 12046, usual = 12144, unsold = 0,
        cost = 9818, under = 0, at = 0 }, { 83.4, 91.0, 93.3 }, "a busy item")
    Three(FM, { units = 5, listed = 0, perDay = 12, bought = 10, answers = 10, price = 20000, usual = 16000, unsold = 1 },
        { 23.3, 34.1, 41.7 }, "over its usual price, cost not known")
end)

H.test("confidence: a commodity's chance goes by its load and its price over the week's median", function()
    local FM = Load()
    Three(FM, { commodity = true, units = 40, listed = 0, perDay = 300, price = 1100, median = 1000 }, { 28.2, 39.7, 47.6 }, "10% dear")
    local cheap = { commodity = true, units = 200, listed = 20, perDay = 90, price = 950, median = 1000 }
    Three(FM, cheap, { 10.5, 14.5, 19.0 }, "a large lot under it")
    H.eq((FM.ConfidenceOf(With(cheap, { unsold = 5, bought = 1, answers = 9, cost = 1, under = 50 }), 8)), (FM.ConfidenceOf(cheap, 8)),
        "what counts for an item only changes nothing")
end)

-- The shared cases of tests/fixtures/confidence_cases.txt: FM.ConfidenceOf gives each case's chances, as confidence_of in
-- tools/fm_analyze.py must (FRV-1026, tests/tools/test_confidence.py)
H.test("confidence: the cases shared with the port of tools/fm_analyze.py", function()
    local FM = Load()
    local count = 0
    for line in io.lines("tests/fixtures/confidence_cases.txt") do
        local text = line:gsub("#.*$", "")
        local name = text:match("^%s*case%s+(%S+)")
        if name then
            local i = {}
            for k, v in text:gmatch("(%w+)=(%S+)") do i[k] = tonumber(v) end -- (none: not known)
            i.commodity = i.commodity == 1
            for _, hours in ipairs({ 2, 8, 24 }) do
                local got, said = FM.ConfidenceOf(i, hours), i["h" .. hours]
                H.eq(math.abs(got - said) < 5e-7, true, string.format("%s, %dh: %.7f, the file says %.7f", name, hours, got, said))
            end
            count = count + 1
        end
    end
    H.eq(count >= 15, true, "the cases are read")
end)

H.test("confidence: buyers not known give one chance and no other part", function()
    local FM = Load()
    for _, perDay in ipairs({ "none", 0 }) do
        local chance, parts = FM.ConfidenceOf(With(ITEM, { perDay = perDay }), 8)
        Near(chance, 46, "an item")
        H.eq(parts.unknown ~= nil and next(parts, "unknown") == nil and next(parts) == "unknown", true, "one part")
        Near((FM.ConfidenceOf({ commodity = true, units = 40, listed = 0, perDay = perDay ~= "none" and perDay or nil, price = 1 }, 8)),
            79, "a commodity")
    end
end)

H.test("confidence: the parts add up to the 8 hours' logit, and a missing input has no part", function()
    local FM = Load()
    local function Total(i)
        local chance, parts = FM.ConfidenceOf(i, 8)
        local sum = 0
        for _, term in pairs(parts) do sum = sum + term end
        H.eq(math.abs(sum - math.log(chance / (1 - chance))) < 1e-9, true, "their sum is the logit")
        return parts
    end
    local all = Total(With(ITEM, { under = 2, at = 1 }))
    local names = {}
    for name in pairs(all) do names[#names + 1] = name end
    table.sort(names)
    H.eq(table.concat(names, " "), "gain load over race start unsold view", "every term of a listing with a known cost over it")
    H.eq(all.over, 0, "at or under its usual price: nothing")
    local bare = Total({ units = 1, listed = 0, perDay = 5, price = 100 })
    names = {}
    for name in pairs(bare) do names[#names + 1] = name end
    table.sort(names)
    H.eq(table.concat(names, " "), "load noCost start", "nothing known but the buyers")
    local loss = Total({ units = 1, listed = 0, perDay = 5, price = 100, cost = 96 })
    H.eq(loss.loss < 0 and loss.gain == 0 and loss.noCost == nil, true, "95 copper after the cut for a cost of 96: a loss, no gain")
    H.eq(Total({ units = 1, listed = 0, perDay = 5, price = 100, cost = 95 }).loss, nil, "at its cost: no loss")
end)

H.test("confidence: it stays within 1% and 99%, and the price over usual counts up to 1.5 on the log scale", function()
    local FM = Load()
    H.eq((FM.ConfidenceOf({ units = 5000, listed = 0, perDay = 1, price = 9000000, usual = 100, unsold = 20 }, 2)), 0.01, "at least 1%")
    H.eq((FM.ConfidenceOf({ units = 1, listed = 0, perDay = 1e9, price = 100, usual = 100, cost = 95 }, 24)), 0.99, "at most 99%")
    local function Over(price) return (select(2, FM.ConfidenceOf({ units = 1, listed = 0, perDay = 5, price = price, usual = 100 }, 8))).over end
    H.eq(Over(100 * math.exp(1.5) * 3), Over(100 * math.exp(1.5) * 9), "no further")
end)

---------------------------------------------------------------- the day's buyers and answers

-- A deep record at a minute: its cheapest price, minutes since the scan before, new auctions and their cheapest, units bought
local function Record(t, min, gap, new, newMin, bought)
    local f = { "r" .. B(t), min and B(min) or "", min and B(5) or "0", B(3), "", "", "", "", gap and B(gap) or "" }
    for i = 10, 14 do f[i] = "" end
    f[15], f[16] = new and B(new) or "", newMin and B(newMin) or ""
    for i = 17, 21 do f[i] = "" end
    f[22] = bought and B(bought) or ""
    return table.concat(f, ",")
end

-- "t,char,key,qty,unit,duration,kind[,auction]" of an item post
local function Post(t, unit, units, char, aid, key, duration)
    return table.concat({ B(t), char or "Tester", key or KEY, B(units or 1), B(unit), tostring(duration or 2), "i", aid and B(aid) or nil }, ",")
end

H.test("rollup: a day's line gets its buyers and answers at its end", function()
    local FM, r = Load()
    local item = FM.Item(KEY)
    local day = 270 * 1440
    item.d = table.concat({ Record(day + 60, 1000, 60, nil, nil, 2),
        Record(day + 120, 1000, 60, 1, 1000, 1), -- a new one at the price: an answer
        Record(day + 180, 1000, 60, 2, 1100),    -- dearer ones: none
        "r" .. B(day + 240) .. ",=," .. B(60),   -- unchanged: none
        Record(day + 300, 900, 60, 1, 900, 3),   -- a cheaper one: an answer
        Record(day + 360, 850, 60, 1, 850),      -- yours: none
        Record(NOW - 60, 1000, 60) }, ";")
    r.posts[1] = Post(day + 330, 850)
    FM.PruneDetail(item, NOW, KEY)
    local f = FM.Split(item.r, ",")
    H.eq(#f, 15, "15 fields: " .. item.r)
    H.same({ f[11], f[12], f[13] }, { "", "", "" }, "others' prices are the line's: empty")
    H.same({ FM.RollupFlow(f) }, { 6, 2 }, "6 bought, 2 answers")
    H.same({ FM.RollupOthers(f) }, { FM.Dec(f[3]), FM.Dec(f[4]), FM.Dec(f[5]) }, "read as before")
    H.eq(item.d, Record(NOW - 60, 1000, 60), "the rest of the records as it was")
end)

H.test("rollup: the answer to the last folded record is told by the one that stays, and counts once", function()
    local FM = Load()
    local item = FM.Item(KEY)
    local cut = NOW - 72 * 60
    local stays = { Record(cut + 20, 990, 60, 1, 990), Record(cut + 80, 980, 60, 1, 980) }
    item.d = Record(cut - 40, 1000, 60, nil, nil, 1) .. ";" .. table.concat(stays, ";")
    FM.PruneDetail(item, NOW, KEY)
    H.same({ FM.RollupFlow(FM.Split(item.r, ",")) }, { 1, 1 }, "the line has the answer")
    FM.PruneDetail(item, NOW + 60, KEY)
    H.same({ FM.RollupFlow(FM.Split(item.r:match("[^;]+$"), ",")) }, { 1, 2 }, "the second one with the next fold")
end)

H.test("rollup: a line an older version began stays without the two, its day goes on, a new day has them", function()
    local FM = Load()
    local item = FM.Item(KEY)
    local day = 270
    local old = table.concat({ "D" .. B(day), B(2), B(2), B(900), B(1900), B(10), "0", "0", "0", B(120) }, ",")
    item.r = old
    H.eq(FM.RollupFlow(FM.Split(old, ",")), nil, "an old line tells neither")
    item.d = Record(day * 1440 + 600, 1000, 60, nil, nil, 4) .. ";" .. Record((day + 1) * 1440 + 60, 1000, 60, nil, nil, 5)
    FM.PruneDetail(item, NOW, KEY)
    local lines = FM.Split(item.r, ";")
    H.eq(#lines, 2, "two days")
    local f = FM.Split(lines[1], ",")
    H.eq(#f, 10, "the old day has its ten fields")
    H.same({ FM.Dec(f[2]), FM.Dec(f[3]), FM.Dec(f[4]), FM.Dec(f[5]), FM.Dec(f[6]), FM.Dec(f[10]) }, { 3, 3, 900, 2900, 15, 180 },
        "what it held and the new record")
    H.same({ FM.RollupFlow(FM.Split(lines[2], ",")) }, { 5, 0 }, "the new day: 5 bought, no answer")
    -- the 60 days' fold into a month reads the line as before
    local nowMinutes = (day + FM.LIMITS.rollupDays + 3) * 1440
    FM.PruneRollups(item, nowMinutes)
    H.eq(item.r, nil, "both days left the daily lines")
    H.eq(FM.Dec(FM.Split(item.m, ",")[6]), 4, "4 records in the month")
end)

---------------------------------------------------------------- what the item's data tells

-- The item with buyers told by its records: every hour of the last `hours` one with these units bought
local function Sold(FM, hours, each, last)
    local lines = {}
    for i = hours, 1, -1 do lines[#lines + 1] = Record(NOW - i * 60, 1000, 60, nil, nil, each) end
    if last then lines[#lines + 1] = last end
    FM.Item(KEY).d = table.concat(lines, ";")
end

H.test("confidence: buyers and answers a day come from the records and the daily lines that hold them", function()
    local FM, r = Load()
    FM.ItemStacks = function() return false end
    Sold(FM, 48, 1, Record(NOW - 30, 990, 30, 1, 990, 0))
    local m = FM.ConfidenceMarket(KEY, FM.Now())
    local cover = 48 * 60 + 30
    H.same({ m.bought, m.answers }, { 48 / cover * 1440, 1 / cover * 1440 }, "the records alone")
    -- a day with both fields, one without them, one from before the 7 days
    local today = math.floor(NOW / 1440)
    local function Line(ago, tail) return "D" .. B(today - ago) .. ",1,1," .. B(1000) .. "," .. B(1000) .. ",5,0,0,0," .. B(1000) .. tail end
    r.items[KEY].r = Line(9, ",,,," .. B(900) .. "," .. B(90)) .. ";" .. Line(5, "") .. ";" .. Line(4, ",,,," .. B(10) .. "," .. B(4))
    m = FM.ConfidenceMarket(KEY, FM.Now())
    cover = cover + 1000
    H.same({ m.bought, m.answers }, { 58 / cover * 1440, 5 / cover * 1440 }, "and the one line that holds them")
    -- too little of it
    r.items[KEY].r, r.items[KEY].d = nil, Record(NOW - 60, 1000, 60, nil, nil, 1)
    m = FM.ConfidenceMarket(KEY, FM.Now())
    H.same({ m.bought or "none", m.answers or "none" }, { "none", "none" }, "one hour tells neither")
end)

H.test("confidence: a view is your last search, else the search as saved, else the latest scan, each 90 minutes at most", function()
    local FM, r, env = Load()
    FM.ItemStacks = function() return false end
    Sold(FM, 24, 1)
    local now = FM.Now()
    local function Under(price)
        local _, parts, i = FM.Confidence(KEY, price, 1, 8)
        H.eq(parts.view ~= nil, i.under ~= nil, "a part only with a view")
        return { i.under or "none", i.at or "none" }
    end
    H.same(Under(1000), { "none", "none" }, "nothing at hand")
    r.last = { t = now - 3600, fp = { [KEY] = "x:1:" .. B(950) .. ":3;y:2:" .. B(2000) .. ":3" } }
    H.same(Under(1000), { 1, 2 }, "the latest scan")
    r.last.t = now - 91 * 60
    H.same(Under(1000), { "none", "none" }, "too old")
    r.last = { t = now - 3600, fp = {} }
    H.same(Under(1000), { 0, 0 }, "a scan without the item: none listed")
    -- the search of before a reload: 2 at 9s each, one of yours, 3 at the price
    r.items[KEY].a = FM.Stamp(now - 1800) .. "|1|" .. B(1) .. ":2:" .. B(1800) .. ":" .. B(7200) .. ":ab," .. B(2) .. ":1:" .. B(800) .. ":"
        .. B(7200) .. ":@," .. B(3) .. ":3:" .. B(3000) .. ":" .. B(7200) .. ":cd"
    H.same(Under(1000), { 2, 3 }, "the saved search, yours left out")
    r.items[KEY].a = r.items[KEY].a:gsub("|1|", "|0|")
    H.same(Under(1000), { 0, 0 }, "an incomplete one is no view")
    FM.live = { [KEY] = { t = now - 60, kind = "i", ladder = { { 700, 1 }, { 1000, 2 }, { 1100, 9 } }, qty = 12, own = 0, list = {} } }
    H.same(Under(1000), { 1, 2 }, "this session's search")
    H.same(Under(1100), { 3, 9 }, "at another price")
    -- a variant's own listings in its place
    local _, _, i = FM.Confidence(KEY, 1000, 1, 8, { ladder = { { 1000, 4 } } })
    H.same({ i.under, i.at }, { 0, 4 }, "the caller's")
    env.clock = env.clock + 91 * 60
    H.same(Under(1000), { "none", "none" }, "an hour and a half later")
end)

H.test("confidence: your listings of 3 days that did not sell out count from 30 minutes on, a cancelled one at once", function()
    local FM, r = Load()
    FM.ItemStacks = function() return false end
    Sold(FM, 24, 1)
    r.posts = { Post(NOW - 10, 1000, 1, nil, 7) }
    local function Unsold(price) return (select(3, FM.Confidence(KEY, price, 1, 8))).unsold end
    H.eq(Unsold(1000), 0, "10 minutes old")
    H.eq((select(3, FM.Confidence(KEY, 1000, 1, 8))).listed, 1, "and listed")
    r.events = { table.concat({ B(NOW - 2), "Tester", "ocancel", KEY, "1", B(1000), B(7), B(NOW - 5) }, ",") }
    FM.listingsVersion = (FM.listingsVersion or 0) + 1
    H.eq(Unsold(1000), 1, "cancelled after 8 minutes")
    H.eq((select(3, FM.Confidence(KEY, 1000, 1, 8))).listed, 0, "not listed any more")
    H.eq(Unsold(991), 1, "a price under 1% cheaper")
    H.eq(Unsold(990), 0, "the listing is more than 1% dearer")
    H.eq(Unsold(5000), 1, "a dearer price: it was cheaper")
    -- one that ran out, one from before the 3 days, one that sold
    r.posts = { Post(NOW - 73 * 60, 900, 1, nil, 3), Post(NOW - 20 * 60, 900, 1, nil, 4), Post(NOW - 60, 900, 1, nil, 5) }
    r.events = {}
    FM.listingsVersion = FM.listingsVersion + 1
    H.eq(Unsold(1000), 2, "one expired and one standing for an hour")
end)

H.test("confidence: one reading of the item serves every price, and gives what a reading each gives", function()
    local FM = Load()
    FM.ItemStacks = function() return false end
    Sold(FM, 48, 1)
    local market = FM.ConfidenceMarket(KEY, FM.Now())
    local reads = 0
    local Real = FM.DetailRecords
    FM.DetailRecords = function(...) reads = reads + 1; return Real(...) end
    local was = 1
    for _, price in ipairs({ 900, 1000, 1200, 1500, 2500 }) do
        local chance = FM.Confidence(KEY, price, 2, 8, { market = market, cost = 700 })
        H.eq(chance < was, true, "a dearer price has less of a chance: " .. price)
        was = chance
    end
    H.eq(reads, 0, "the records are not read again")
    H.eq((FM.Confidence(KEY, 1200, 2, 8, { cost = 700 })), (FM.Confidence(KEY, 1200, 2, 8, { market = market, cost = 700 })), "the same")
    H.eq(reads, 1, "one reading of them")
end)

H.test("confidence: a pass gives what a reading between passes gives, and reads an item's records no second time", function()
    local FM, r = Load()
    local today = math.floor(NOW / 1440)
    Sold(FM, 70, 1)
    local lines = {}
    for ago = 7, 3, -1 do lines[#lines + 1] = "D" .. B(today - ago) .. ",1,1," .. B(900 + ago) .. "," .. B(900 + ago) .. ",5,0,0,0," .. B(1000) .. ",,,,7,3" end
    r.items[KEY].r = table.concat(lines, ";")
    r.last = { t = FM.Now() - 600, fp = { [KEY] = "x:1:" .. B(950) .. ":3" } }
    FM.SuffixUnknown = function() return false end -- (scan/DeepScan.lua, asked by the flip rule)
    for _, commodity in ipairs({ false, true }) do
        FM.ItemStacks = function() return commodity end
        local _, _, alone = FM.Confidence(KEY, 1000, 2, 8, { cost = 500 })
        H.eq((alone.bought or alone.median) ~= nil and (commodity or alone.usual ~= nil), true, "(it knows them)")
        local TC = FM.TradeCalc
        TC.reader = { now = FM.Now(), nowMinutes = NOW, view = FM.FpView(r.last), items = {}, hours = 0 }
        local reads = 0
        local Real = FM.DetailRecords
        FM.DetailRecords = function(...) reads = reads + 1; return Real(...) end
        TC.Reading(KEY)
        TC.reader.key, reads = nil, 0 -- (the pass went on to another item)
        for _ = 1, 3 do
            local _, _, inPass = FM.Confidence(KEY, 1000, 2, 8, { cost = 500 })
            H.same(inPass, alone, "the same numbers")
        end
        H.eq(reads, 0, "its buyers and answers came with the pass's reading (FRV-1022)")
        TC.reader, FM.DetailRecords = nil, Real
    end
end)

H.test("confidence: a commodity is judged by its buyers and the median of its days' prices", function()
    local FM, r = Load()
    FM.ItemStacks = function() return true end
    Sold(FM, 24, 10)
    local today = math.floor(NOW / 1440)
    local function Line(ago, price) return "D" .. B(today - ago) .. ",1,1," .. B(price) .. "," .. B(price) .. ",5,0,0,0," .. B(1000) end
    r.items[KEY].r = Line(6, 800) .. ";" .. Line(5, 900) .. ";" .. Line(4, 5000)
    local _, parts, i = FM.Confidence(KEY, 1000, 20, 8)
    H.eq(i.commodity, true, "a commodity")
    H.eq(i.median > 800 and i.median < 5000, true, "a middle one of its days: " .. tostring(i.median))
    H.eq(parts.over ~= nil and parts.race == nil and parts.view == nil and parts.noCost == nil, true, "its own terms alone")
end)

