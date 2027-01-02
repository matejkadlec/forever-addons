-- ForeverFreeMarket trade/calc/ and trade/sources/: the price sources of Core without Auctionator (FRV-48).
-- Rules:
--   * Last price (an item not listed now): the cheapest price of its newest record that has one, others' when the
--     record knows them, else its minimum; the per-scan records first, then the daily rollups, then the
--     average of the newest month with a price (FRV-882: the days past 30 are in their month);
--     nothing in 60 days = no price. The table prices a craft's list price and a material from it (source "last")
--   * Usual price: own scans and rollups only, whatever Auctionator holds. Yesterday and the day before count at the median
--     of their scans, an older day at the average of all its scans, still in the records or folded into its rollup: so it
--     does not move while the 72 hours of records do and no scan is added (FRV-886)
--   * A material a vendor sells without limit, listed cheaper on the AH in fewer units than the batch needs (FRV-887): the
--     units under the vendor's price from the AH, the rest at the vendor's; never short
--   * Vendor prices of its own: at an open merchant, what it sells for gold without limit (numAvailable < 0, no
--     extended cost = no price in items or a currency, no currencyID = not a currency it sells) is kept as
--     R.vendorSeen[key] = "<unit price>,<time>,<npc name>,<reader>,<reaction>" (the last two since 1.116, FRV-409:
--     the character that read it and the vendor's reaction to it, empty when not known); a secret NPC name keeps the
--     price without a name. FM.VendorUnit uses it where ForeverArtisan's Trade Contacts have no offer
--   * Crafting time of a Craft row (FRV-69, FM.CraftRowSeconds): its own cast time plus, per material it crafts, the
--     material's seconds per unit (its cast time and its own crafted materials', over the units one craft makes)
--     times the units needed; a bought or vendor material and a cast time not known yet add nothing; nil while the
--     row's own cast time is not known

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "trade/calc/", "trade/Crafters.lua" }
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH
local DAY = 1440

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    return FM, env, FM.R()
end

-- A deep record at `minutesAgo`: lowest price, units; yourMin / othersMin when yours were among them
local function Record(minutesAgo, minPrice, qty, yourMin, othersMin)
    local f = {}
    for k = 1, 21 do f[k] = "" end
    f[1] = "r" .. B(NOW_MINUTES - minutesAgo)
    f[2] = minPrice and B(minPrice) or ""
    f[3] = B(qty)
    if yourMin then
        f[8], f[20] = B(1), B(yourMin)
        f[21] = othersMin and B(othersMin) or ""
    end
    return table.concat(f, ",")
end

-- A daily rollup `daysAgo` days ago: its records' lowest price (minMin); others' lowest apart when given
local function Rollup(daysAgo, minMin, othersLowest)
    local day = math.floor(NOW_MINUTES / DAY) - daysAgo
    local line = table.concat({ "D" .. B(day), B(4), B(4), B(minMin), B(minMin * 4), B(40), "", "", "", "" }, ",")
    if othersLowest then line = line .. "," .. table.concat({ B(4), B(othersLowest), B(othersLowest * 4) }, ",") end
    return line
end

local function NotListed() return { Get = function() return nil end } end

H.test("last price: the newest record's cheapest price of others, else its minimum", function()
    local FM, _, r = Load()
    r.items["100"] = { d = Record(600, 1200, 5) .. ";" .. Record(300, 1100, 3) }
    H.eq(FM.LastPrice("100"), 1100, "the newest record: 11s")
    -- yours among them: others' cheapest
    r.items["101"] = { d = Record(300, 900, 5, 900, 1050) }
    H.eq(FM.LastPrice("101"), 1050, "others' 10s 50c, not your 9s")
    -- only yours in it: its minimum
    r.items["102"] = { d = Record(300, 900, 2, 900, nil) }
    H.eq(FM.LastPrice("102"), 900, "only yours: 9s")
end)

H.test("last price: a newest record without a price falls back to the one before, then to the rollups of 60 days", function()
    local FM, _, r = Load()
    -- the item is gone in the newest scan: the record before has its price
    r.items["110"] = { d = Record(600, 1300, 4) .. ";" .. Record(300, nil, 0) }
    H.eq(FM.LastPrice("110"), 1300, "the record before: 13s")
    -- no per-scan record with a price: the newest rollup of the last 60 days
    r.items["111"] = { d = Record(300, nil, 0), r = Rollup(20, 1500) .. ";" .. Rollup(5, 1400) }
    H.eq(FM.LastPrice("111"), 1400, "the newest rollup: 14s")
    r.items["112"] = { r = Rollup(5, 1400, 1450) }
    H.eq(FM.LastPrice("112"), 1450, "others' lowest of the rollup when yours were apart")
    r.items["113"] = { r = Rollup(61, 1400) }
    H.eq(FM.LastPrice("113"), nil, "nothing in 60 days: no price")
    H.eq(FM.LastPrice("114"), nil, "never seen: no price")
end)

-- FRV-882: day 277 is 2026-10-05: 31 to 60 days ago are 2026-08-06 to 09-04
H.test("last price: an item last listed 31 to 60 days ago is priced at the average of its month", function()
    local FM, _, r = Load()
    for i, ago in ipairs({ 31, 45, 60 }) do
        local key = tostring(130 + i)
        r.items[key] = { r = Rollup(ago, 1400) }
        FM.PruneRollups(r.items[key], NOW_MINUTES)
        H.eq(r.items[key].r, nil, ago .. " days ago: folded")
        H.eq(FM.LastPrice(key), 1400, ago .. " days ago: still 14s")
    end
    r.items["134"] = { r = Rollup(50, 1000) .. ";" .. Rollup(40, 1400) }
    FM.PruneRollups(r.items["134"], NOW_MINUTES)
    H.eq(FM.LastPrice("134"), 1200, "two days of August: their average")
    r.items["135"] = { r = Rollup(50, 1000) .. ";" .. Rollup(31, 1500) }
    FM.PruneRollups(r.items["135"], NOW_MINUTES)
    H.eq(FM.LastPrice("135"), 1500, "the newest month")
    r.items["136"] = { m = r.items["135"].m, r = Rollup(20, 1700) }
    H.eq(FM.LastPrice("136"), 1700, "a daily rollup comes first")
    r.items["137"] = { r = Rollup(75, 1400) }
    FM.PruneRollups(r.items["137"], NOW_MINUTES)
    H.eq(FM.LastPrice("137"), nil, "a month over before the 60 days: no price")
    r.items["138"] = { r = Rollup(40, 1400, 1450) }
    FM.PruneRollups(r.items["138"], NOW_MINUTES)
    H.eq(FM.LastPrice("138"), 1450, "others' price, yours apart")
end)

H.test("fair price: the sniper window's usual price of an item last listed 40 days ago is its month's average", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/calc/", "scan/worth/" })
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    local r = FM.R()
    r.items["150"] = { r = Rollup(40, 1400) }
    FM.PruneRollups(r.items["150"], NOW_MINUTES)
    H.eq(FM.FairPrice("150"), 1400, "now: about 14s")
    H.eq(FM.FairPrice("150", env.clock - 39 * 86400), nil, "at a moment of then: not known")
    H.eq(FM.FairPrice("150", env.clock - 39 * 86400, true), nil, "nor to judge a purchase")
end)

H.test("usual price: the same before and after the days past 30 are folded", function()
    local FM, _, r = Load()
    local lines = {}
    for ago = 60, 3, -1 do lines[#lines + 1] = Rollup(ago, 1000 + ago * 13 % 170) end
    r.items["140"] = { d = Record(600, 1100, 5) .. ";" .. Record(300, 1120, 3), r = table.concat(lines, ";") }
    local now = FM.EPOCH + NOW_MINUTES * 60
    local function Numbers()
        local usual, a, b, days = FM.UsualPrice("140", now)
        local flip = FM.FlipSignals("140", now)
        return { usual or false, a or false, b or false, days or false, FM.UsualPrice("140", now - 7 * 86400) or false, flip.u7d or false,
            flip.u72 or false, FM.LastPrice("140") or false }
    end
    local before = Numbers()
    H.eq(type(before[1]), "number", "a usual price")
    FM.PruneRollups(r.items["140"], NOW_MINUTES)
    H.eq(type(r.items["140"].m), "string", "folded")
    FM.dataVersion = (FM.dataVersion or 0) + 1
    H.same(Numbers(), before, "the same numbers")
end)

H.test("last price: a material not listed now is priced from it, marked last and estimated", function()
    local FM, _, r = Load()
    FM.Sources = function() return { vendors = {}, byKey = {} } end
    r.items["120"] = { d = Record(300, 1200, 5) }
    local m = FM.MaterialUnit("120", 5, NotListed(), 0, {})
    H.eq(m and m.unit, 1200, "12s")
    H.eq(m and m.src, "last", "source last")
    H.eq(m and m.approx, true, "an estimate")
    H.eq(FM.MaterialUnit("121", 5, NotListed(), 0, {}), nil, "never seen: no price")
    -- an older scan's view (the 3 day history) never uses it
    H.eq(FM.MaterialUnit("120", 5, { estimated = true, Get = function() return nil end }, 0, {}), nil, "not for older scans")
end)

H.test("usual price: the same with Auctionator's history present or not", function()
    local FM, env, r = Load()
    -- three days of own records, the days without any left out
    local now = env.clock
    local records = {}
    for _, daysAgo in ipairs({ 1, 2, 4 }) do records[#records + 1] = Record(daysAgo * DAY, 1000 + daysAgo, 5) end
    r.items["130"] = { d = table.concat(records, ";") }
    local without = FM.UsualPrice("130", now)
    -- Auctionator's database with daily lows on every day (it filled the gaps before 1.32)
    local days = {}
    local day0 = os.time({ year = 2020, month = 1, day = 1, hour = 0 })
    for d = 1, 8 do days[tostring(math.floor((now - d * 86400 - day0) / 86400))] = 500 end
    env.Auctionator = { Database = { db = { ["130"] = { h = days, l = days } } } } -- the stubs' _G is env
    H.eq(FM.UsualPrice("130", now), without, "Auctionator's lows change nothing")
    H.eq(without ~= nil, true, "the own records give one")
end)

-- The start of the local day the usual prices count by, and a scan at an hour of the day `daysAgo` before it
local function DayStart(FM, now)
    local today = FM.UsualDay(now)
    while FM.UsualDay(now - 60) == today do now = now - 60 end
    return now
end
local function At(FM, start, daysAgo, hour, price, scans)
    local minutes = (start - daysAgo * 86400 + hour * 3600 - FM.EPOCH) / 60
    return Record(NOW_MINUTES - minutes, price, 5) .. (scans and ",," .. B(scans) or "")
end

H.test("usual price: a day that leaves the 72 hours of records keeps its price while no scan is added (FRV-886)", function()
    local FM, env, r = Load()
    local start = DayStart(FM, env.clock)
    -- three days ago hourly at 1s from 10:00, at 3s from 14:00: 2s on average, 3s the median of its last scans
    local records = {}
    for hour = 10, 17 do records[#records + 1] = At(FM, start, 3, hour, hour < 14 and 100 or 300) end
    for hour = 10, 14 do records[#records + 1] = At(FM, start, 2, hour, 500) end
    for hour = 10, 14 do records[#records + 1] = At(FM, start, 1, hour, hour == 10 and 900 or 100) end
    r.items["140"] = { d = table.concat(records, ";") }
    -- scans at every hour of the week, merged ones too: a rollup's day is a UTC day, wherever the player is
    records = {}
    for daysAgo = 6, 1, -1 do
        for hour = 0, 23 do records[#records + 1] = At(FM, start, daysAgo, hour, 100 + daysAgo * 40 + (hour * 37) % 90, hour % 5 == 4 and 3) end
    end
    r.items["141"] = { d = table.concat(records, ";") }
    local first, left = {}, nil
    for hour = 0, 23 do
        env.clock = start + hour * 3600
        for _, key in ipairs({ "140", "141" }) do
            FM.PruneDetail(r.items[key], (env.clock - FM.EPOCH) / 60, key)
            local now = { FM.UsualPrice(key, env.clock) }
            now.days = FM.DayPrices(key, env.clock)
            first[key] = first[key] or now
            H.same(now, first[key], key .. " at " .. hour .. ":00")
        end
        left = #FM.DetailRecords(r.items["140"])
    end
    H.eq(left, 10, "(three days ago is in its rollup)")
    H.same({ first["140"][1], first["140"][2], first["140"][4] }, { 200, 500, 3 },
        "2s three days ago, 5s and 1s after it (their medians): 2s of 3 days")
end)

H.test("usual price: yesterday and the day before count at the median of their scans", function()
    local FM, env, r = Load()
    local start = DayStart(FM, env.clock)
    local records = {}
    for daysAgo = 3, 1, -1 do
        for hour = 10, 14 do records[#records + 1] = At(FM, start, daysAgo, hour, hour == 14 and 5000 or daysAgo * 100) end
    end
    r.items["142"] = { d = table.concat(records, ";") }
    local usual, recent, todays, days = FM.UsualPrice("142", env.clock)
    H.same({ usual, recent, todays, days }, { 200, 200, nil, 3 }, "one odd scan of 5 moves neither 1s nor 2s; 12s 40c three days ago")
end)

H.test("vendor material: the AH only while it is cheaper, the rest of the batch at the vendor (FRV-887)", function()
    local FM, _, r = Load()
    FM.VendorUnit = function(key) if key ~= "152" then return 100, { unit = 100, where = "a vendor" } end return nil end
    local ladders = {
        ["150"] = { { 10, 3 } }, -- 3 units at 10c
        ["151"] = { { 10, 3 }, { 50, 100 } }, -- the whole batch under the vendor's 1s
        ["152"] = { { 10, 3 } }, -- no vendor sells it
        ["153"] = { { 10, 3 }, { 90, 2 }, { 150, 100 } }, -- 5 units under 1s, enough for the batch over it
        ["154"] = { { 100, 100 } }, -- the AH asks what the vendor asks
    }
    local view = { Get = function(key)
        local qty = 0
        for _, level in ipairs(ladders[key] or {}) do qty = qty + level[2] end
        return ladders[key] and { ladder = ladders[key], qty = qty, own = 0 } or nil
    end }
    local function Unit(key, crafts) return FM.MaterialUnit(key, 25, view, 0, crafts or {}) end
    local m = Unit("150")
    H.same({ m.unit, m.src, m.short, m.atVendor, m.of, m.vendorUnit }, { (3 * 10 + 22 * 100) / 25, "ah", false, 22, 25, 100 },
        "89.2c: 3 at 10c, 22 at the vendor's 1s, not short")
    m = Unit("151")
    H.same({ m.unit, m.src, m.short, m.atVendor }, { (3 * 10 + 22 * 50) / 25, "ah", false }, "the whole batch from the AH, as before")
    m = Unit("152")
    H.same({ m.unit, m.src, m.short, m.atVendor }, { 10, "ah", true }, "without a vendor as before: short")
    m = Unit("153")
    H.same({ m.unit, m.src, m.short, m.atVendor }, { (3 * 10 + 2 * 90 + 20 * 100) / 25, "ah", false, 20 }, "no unit over the vendor's price")
    m = Unit("154")
    H.same({ m.unit, m.src, m.short }, { 100, "vendor" }, "no cheaper on the AH: the vendor")
    -- crafting it at 95c a unit: dearer than the 89.2c, so it is bought; before, being short on the AH alone made it win
    local crafts = { ["150"] = { learned = true, makes = 1, reagents = { { key = "155", n = 1 } }, recipe = "Thread" } }
    ladders["155"] = { { 95, 100 } }
    H.eq(Unit("150", crafts).src, "ah", "bought")
    ladders["155"] = { { 60, 100 } }
    H.same({ Unit("150", crafts).src, Unit("150", crafts).unit }, { "craft", 60 }, "crafted where that is cheaper")
end)

H.test("vendor material: a few cheaper units on the AH do not make it a craft's main material", function()
    local FM = Load()
    FM.VendorUnit = function(key) if key == "157" then return 100, { unit = 100 } end return nil end
    local view = { Get = function(key)
        if key == "157" then return { ladder = { { 90, 1 }, { 150, 50 } }, qty = 51, own = 0 } end
        return { ladder = { { 30, 500 } }, qty = 500, own = 0 }
    end }
    local function Part(key, n)
        local m = FM.MaterialUnit(key, n * 5, view, 0, {})
        m.key, m.n = key, n
        return m
    end
    -- 2 cloth at 30c and one thread, 98c of 90c once and the vendor's 1s four times: the thread is the dearer part
    local cloth, thread = Part("158", 2), Part("157", 1)
    H.same({ thread.unit, thread.src, thread.atVendor }, { 98, "ah", 4 }, "the thread")
    H.same({ FM.FromVendor(thread), FM.FromVendor(cloth), FM.FromVendor({ src = "vendor" }) }, { true, false, true }, "who supplies it")
    local row = FM.DeriveCraft({ key = "159", craft = { makes = 1 }, sell = 2000, cost = 60 + 98, parts = { cloth, thread } })
    H.eq(row.mainKey, "158", "the cloth is what to buy at the AH")
    H.eq(math.abs(row.maxMat - (2000 * 0.95 / 1.1 - 98) / 2) < 1e-6, true, "its highest price: " .. row.maxMat)
    row = FM.DeriveCraft({ key = "159", craft = { makes = 1 }, sell = 2000, cost = 98, parts = { thread } })
    H.same({ row.mainKey, row.maxMat }, {}, "the thread alone: as any craft of vendor materials, none")
end)

H.test("vendor material: its average of the last hours counts for the units from the AH alone", function()
    local FM, env, r = Load()
    FM.VendorUnit = function() return 100, { unit = 100 } end
    FM.dataVersion = 0
    local list = {}
    for ago = 480, 0, -60 do list[#list + 1] = Record(ago, ago == 0 and 10 or 40, 5) end
    r.items["156"] = { d = table.concat(list, ";") }
    r.last = { t = env.clock, fp = {} }
    local view = { t = env.clock, Get = function() return { ladder = { { 10, 5 } }, qty = 5, own = 0 } end }
    local m = FM.MaterialUnit("156", 25, view, 0, {})
    H.same({ m.unit, m.now, m.refHours, m.atVendor }, { (5 * 40 + 20 * 100) / 25, (5 * 10 + 20 * 100) / 25, 8, 20 },
        "5 at the 40c average (now 10c), 20 at the vendor's 1s")
    list = {}
    for ago = 480, 0, -60 do list[#list + 1] = Record(ago, ago == 0 and 10 or 130, 5) end
    r.items["156"] = { d = table.concat(list, ";") }
    FM.dataVersion = 1
    m = FM.MaterialUnit("156", 25, view, 0, {})
    H.same({ m.unit, m.src }, { 100, "vendor" }, "an average over the vendor's price: the vendor's price")
end)

-- The merchant of these tests: items by index, as C_MerchantFrame.GetItemInfo returns them
local function Merchant(env, items, npc)
    env.GetMerchantNumItems = function() return #items end
    env.C_MerchantFrame = { GetItemInfo = function(index) return items[index] and items[index].info end }
    env.GetMerchantItemLink = function(index) return items[index] and ("|Hitem:" .. items[index].id .. "::::|h[x]|h") end
    env.UnitName = function(unit) if unit == "npc" then return npc end return "Tester" end
end

local function Info(price, stack, available, extra)
    local info = { price = price, stackCount = stack, numAvailable = available, hasExtendedCost = false }
    for k, v in pairs(extra or {}) do info[k] = v end
    return info
end

H.test("vendor prices: a merchant's unlimited offers for gold are kept, limited stock, extended costs and currencies are not", function()
    local FM, env, r = Load()
    Merchant(env, {
        { id = 2678, info = Info(10, 1, -1) },                        -- Mild Spices, 10c, unlimited
        { id = 4289, info = Info(25, 5, -1) },                        -- Salt, 25c for 5
        { id = 7005, info = Info(80, 1, 3) },                         -- limited: 3 left
        { id = 7006, info = Info(80, 1, 0) },                         -- sold out
        { id = 7007, info = Info(0, 1, -1, { hasExtendedCost = true }) }, -- paid in items or a currency only
        { id = 7009, info = Info(30, 1, -1, { hasExtendedCost = true }) }, -- gold plus items or a currency
        { id = 7008, info = Info(50, 1, -1, { currencyID = 42 }) },   -- a currency the merchant sells
    }, "Drac Roughcut")
    H.eq(FM.ReadMerchant(), 2, "two offers recorded")
    local stamp = B(NOW_MINUTES)
    H.eq(r.vendorSeen["2678"], "10," .. stamp .. ",Drac Roughcut,Tester,", "Mild Spices: 10c, now, the NPC, the reader")
    H.eq(r.vendorSeen["4289"], "5," .. stamp .. ",Drac Roughcut,Tester,", "Salt: 5c per unit")
    for _, key in ipairs({ "7005", "7006", "7007", "7008", "7009" }) do
        H.eq(r.vendorSeen[key], nil, key .. " not recorded")
    end
end)

H.test("vendor prices: a secret NPC name keeps the price without a name, a later visit replaces what it saw", function()
    local FM, env, r = Load()
    local SECRET = {}
    local isSecret = FM.IsSecret
    FM.IsSecret = function(v) return v == SECRET or isSecret(v) end
    Merchant(env, { { id = 2678, info = Info(10, 1, -1) }, { id = 159, info = Info(5, 1, -1) } }, SECRET)
    FM.ReadMerchant()
    H.eq(r.vendorSeen["2678"], "10," .. B(NOW_MINUTES) .. ",,Tester,", "the price, no name")
    local unit, offer = FM.VendorUnit("2678", false)
    H.eq(unit, 10, "its vendor price")
    H.eq(offer and offer.where, "a vendor", "where: a vendor")
    -- a day later another merchant sells Mild Spices for 12c (with 3 decimal places for a stack of 3)
    env.clock = env.clock + 86400
    Merchant(env, { { id = 2678, info = Info(37, 3, -1) } }, "Tharynn Bouden")
    FM.ReadMerchant()
    H.eq(r.vendorSeen["2678"], "12.3333," .. B(NOW_MINUTES + DAY) .. ",Tharynn Bouden,Tester,", "replaced by the newer visit")
    H.eq(r.vendorSeen["159"], "5," .. B(NOW_MINUTES) .. ",,Tester,", "what the second visit did not see stays")
    unit, offer = FM.VendorUnit("2678", false)
    H.eq(math.floor(unit * 10000 + 0.5), 123333, "12.3333c per unit")
    H.eq(offer.where, "a vendor (seen at Tharynn Bouden)", "where: the NPC")
end)

H.test("vendor prices: FM.VendorUnit takes ForeverArtisan's offer first, the seen one where it has none", function()
    local FM, env, r = Load()
    r.vendorSeen = { ["2678"] = "9," .. B(NOW_MINUTES) .. ",Drac Roughcut", ["4289"] = "5," .. B(NOW_MINUTES) .. ",Drac Roughcut" }
    env.ForeverArtisanContactsDB = { entries = { v1 = { kind = "vendor", name = "Vendor Bob", zone = "Town", items = {
        { itemId = 2678, priceCopper = 10, stack = 1 },             -- Trade Contacts know Mild Spices
        { itemId = 4289, priceCopper = 4, stack = 1, limited = 2 }, -- and only a limited offer of Salt
    } } } }
    FM.BuildSources()
    local unit, offer = FM.VendorUnit("2678", false)
    H.eq(unit, 10, "Trade Contacts' 10c, not the 9c seen")
    H.eq(offer.npc, "Vendor Bob", "their offer, with its place")
    unit, offer = FM.VendorUnit("4289", false)
    H.eq(unit, 5, "no unlimited Salt in Trade Contacts: the 5c seen without limit")
    H.eq(offer.where, "a vendor (seen at Drac Roughcut)", "seen at the NPC")
    H.eq(FM.VendorUnit("4289", true), 4, "the limited offer still counts where limited stock may")
    H.eq(FM.VendorUnit("999", false), nil, "never seen: no vendor")
end)

H.test("vendor prices: the merchant is read when it opens and when its list changes, not after it closed", function()
    local FM, env, r = Load()
    Merchant(env, { { id = 2678, info = Info(10, 1, -1) } }, "Drac Roughcut")
    env.FireEvent("MERCHANT_SHOW")
    H.eq(r.vendorSeen["2678"] ~= nil, true, "read at MERCHANT_SHOW")
    r.vendorSeen = {}
    env.FireEvent("MERCHANT_UPDATE")
    H.eq(r.vendorSeen["2678"] ~= nil, true, "read again at MERCHANT_UPDATE")
    r.vendorSeen = {}
    env.FireEvent("MERCHANT_CLOSED")
    env.FireEvent("MERCHANT_UPDATE")
    env.FlushTimers() -- the second read after MERCHANT_SHOW comes after the close
    H.eq(next(r.vendorSeen), nil, "nothing read after the close")
end)

-- FRV-69: the crafting time of a Craft row (PPD, time per 1g) counts the materials it crafts, none it buys
H.test("craft seconds: a row's own cast time plus its crafted materials' per unit, bought ones and unknown casts 0", function()
    local FM = Load()
    FM.CraftSeconds = function(craft) return craft.testSecs end -- the cast time plus the gap, as the spell gives it
    local row = { craft = { testSecs = 3.5 }, parts = {
        { src = "craft", secs = 2.5, makes = 1, n = 3 }, -- an intermediate: 3 x 2.5s
        { src = "craft", secs = 3, makes = 2, n = 4 },   -- a recipe that makes 2: 4 x 1.5s
        { src = "ah", n = 5 },                            -- bought: 0
        { src = "vendor", n = 2 },                        -- from a vendor: 0
        { src = "craft", makes = 1, n = 2 },              -- its cast time not known yet: 0
        { src = "craft", secs = 2, makes = 1, n = 1, parts = { -- with a crafted material of its own: 2s + 2 x 1.5s
            { src = "craft", secs = 1.5, makes = 1, n = 2 },
            { src = "ah", n = 3 },
        } },
    } }
    local total, mats = FM.CraftRowSeconds(row)
    H.eq(mats, 18.5, "7.5 + 6 + 5 for the crafted materials")
    H.eq(total, 22, "3.5 of its own")
    row.parts = { { src = "ah", n = 5 } }
    total, mats = FM.CraftRowSeconds(row)
    H.eq(total, 3.5, "only bought materials: its own cast time")
    H.eq(mats, 0, "and nothing for them")
    row.craft = { testSecs = nil }
    H.eq(FM.CraftRowSeconds(row), nil, "its own cast time not known yet: no time")
    H.eq(FM.CraftRowSeconds({ parts = {} }), nil, "no craft: no time")
end)
