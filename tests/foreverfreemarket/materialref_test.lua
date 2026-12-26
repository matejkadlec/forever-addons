-- ForeverFreeMarket trade/calc/ and trade/picks/: a material's reference price (FRV-196). Rules:
--   * the reference = the average of the cheapest price of others (FM.OthersMin) over the last tableMatRefHours hours
--     (default 8) of the item's records before the latest snapshot, each price weighted by the time until the next
--     record (at most 4 hours): an hour of 15-minute scans weighs as much as one hourly feed snapshot. A record that
--     cannot tell is left out (the price before it stands on); one with no auction of others ends the price before
--     and adds none
--   * one far dearer snapshot does not lift it (FRV-885): a price counts at most 1.5 times the window's middle price (at
--     or under which it was for over half of the time) and, where the item has one, 3 times its usual price
--   * fewer than 3 prices in the window: it reaches back to the third newest, at most 24 hours; still fewer: none
--   * a material bought on the AH costs the higher of the ladder's batch price and the reference (FM.MaterialUnit):
--     m.now keeps what the ladder asks and m.refHours the window, for the row tooltip; a price that rose counts at the
--     ladder; the setting at 0, an older scan's (estimated) view and a view without references are the ladder alone
--   * the reference guards against a few cheap units only (FRV-1143, FM.BatchRef): it is never more than the price of the
--     unit at 3 times the batch in the listings now (m.refAt: its place); fewer than that listed: the average as before
--   * Picks' Buy counts a unit under the reference at the reference, at most at a vendor's price; AH units under the
--     vendor's price are still bought on the AH; its "up to" (top) stays the ladder's price. Its batch is all the pick
--     buys of the material, so the price a pick counts does not depend on the crafts it was planned in
--   * "Past 3 days" stays the latest scan's own numbers: the history line of a row a reference raised holds its
--     ladder cost
-- The market: Light Hide ("783") at 1s 10c in the scans of the last 8 hours, 78c in the latest one (10 units, then 40
-- at 1s 11c), as in the maintainer's report.

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/sources/",
    "trade/calc/", "trade/Crafters.lua" }
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH
local HIDE = "783"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.VendorUnit = function() return nil end
    FM.dataVersion = 0 -- scan/Snapshot.lua's, bumped whenever the data changes
    FM.R().last = { t = env.clock, fp = {} }
    return FM, env, FM.R()
end

-- A deep record `minutesAgo`: the cheapest price of others (nil: only yours listed)
local function Record(minutesAgo, price)
    local f = {}
    for k = 1, 21 do f[k] = "" end
    f[1] = "r" .. B(NOW_MINUTES - minutesAgo)
    if price then
        f[2], f[3] = B(price), B(20)
    else
        f[2], f[3], f[8], f[20] = B(70), B(5), B(5), B(70) -- yours alone at 70c
    end
    return table.concat(f, ",")
end

-- Records every 15 minutes from `from` to `to` minutes ago at `price`
local function Scans(list, from, to, price)
    for ago = from, to, -15 do list[#list + 1] = Record(ago, price) end
    return list
end

-- The latest scan's ladder of Light Hide (78c for 10, then 1s 11c), its time t
local function View(t, ladder)
    ladder = ladder or { { 78, 10 }, { 111, 40 } }
    local qty = 0
    for _, level in ipairs(ladder) do qty = qty + level[2] end
    return { t = t, Get = function(key)
        if key == HIDE then return { ladder = ladder, qty = qty, own = 0 } end
        return nil
    end }
end

-- The maintainer's case: 1s 10c in the scans of 8 hours, 78c in the latest
local function Dip(r)
    local list = Scans({}, 480, 15, 110)
    list[#list + 1] = Record(0, 78)
    r.items[HIDE] = { d = table.concat(list, ";") }
end

local function Round(x) return x and math.floor(x + 0.5) or nil end

H.test("material reference: a dip of one scan prices the batch at the 8 hour average, the tooltip has both numbers", function()
    local FM, env, r = Load()
    Dip(r)
    local m = FM.MaterialUnit(HIDE, 10, View(env.clock), 0, {})
    H.eq(Round(m.unit), 110, "1s 10c, the average of the cheapest")
    H.eq(m.now, 78, "what the ladder asks for the batch now")
    H.eq(m.refHours, 8, "the window")
    H.eq(m.refUsed, true, "marked for the history line")
    H.eq(m.src, "ah", "bought on the AH")
end)

H.test("material reference: a price that rose prices at the ladder", function()
    local FM, env, r = Load()
    Dip(r)
    local m = FM.MaterialUnit(HIDE, 10, View(env.clock, { { 130, 50 } }), 0, {})
    H.eq(m.unit, 130, "1s 30c, what the AH asks now")
    H.eq(m.now, nil, "no reference note")
    H.eq(m.refUsed, nil, "nothing for the history")
end)

H.test("material reference: one or two prices in 24 hours price as today; three reach back up to 24 hours", function()
    local FM, env, r = Load()
    r.items[HIDE] = { d = Record(600, 110) .. ";" .. Record(0, 78) }
    H.eq(FM.MaterialUnit(HIDE, 10, View(env.clock), 0, {}).unit, 78, "two prices: the ladder alone")
    H.eq(FM.MaterialRef(HIDE, env.clock), nil, "no reference")
    -- three: 20 and 10 hours ago and the latest; each of the two older stands for at most 4 hours
    r.items[HIDE] = { d = Record(1200, 120) .. ";" .. Record(600, 100) .. ";" .. Record(0, 78) }
    FM.dataVersion = FM.dataVersion + 1
    local ref, hours = FM.MaterialRef(HIDE, env.clock)
    H.eq(Round(ref), 110, "the average of 1s 20c and 1s 00c, 4 hours each")
    H.eq(Round(hours), 20, "the window reached back 20 hours")
    r.items[HIDE] = { d = Record(1800, 120) .. ";" .. Record(600, 100) .. ";" .. Record(0, 78) }
    FM.dataVersion = FM.dataVersion + 1
    H.eq(FM.MaterialRef(HIDE, env.clock), nil, "the third newest 30 hours ago: none")
end)

H.test("material reference: 0 is the latest scan alone, 4 is a 4 hour window", function()
    local FM, env, r = Load()
    -- 2s from 8 to 4 hours ago, 1s 10c since, 78c now
    local list = Scans({}, 480, 255, 200)
    Scans(list, 240, 15, 110)
    list[#list + 1] = Record(0, 78)
    r.items[HIDE] = { d = table.concat(list, ";") }
    local few = { { 78, 10 }, { 300, 40 } } -- nothing between: the average alone
    H.eq(Round(FM.MaterialUnit(HIDE, 10, View(env.clock, few), 0, {}).unit), 155, "8 hours: half at 2s, half at 1s 10c")
    FM.GetSettings().tableMatRefHours = 4
    local m = FM.MaterialUnit(HIDE, 10, View(env.clock, few), 0, {})
    H.eq(Round(m.unit), 110, "4 hours: 1s 10c")
    H.eq(m.refHours, 4, "the window")
    FM.GetSettings().tableMatRefHours = 0
    m = FM.MaterialUnit(HIDE, 10, View(env.clock), 0, {})
    H.eq(m.unit, 78, "0: what the ladder asks, as in 1.49.0")
    H.eq(m.now, nil, "no reference")
end)

-- The Black Dragonscale Helm's hide (FRV-1143, 26 December 2026): 6g 03s on average over 8 hours, by now 1 listed at 4g 21s,
-- 181 between 4g 96s and 4g 98s, 789 in all
local function Fallen(r)
    local list = Scans({}, 480, 15, 60300)
    list[#list + 1] = Record(0, 42100)
    r.items[HIDE] = { d = table.concat(list, ";") }
    return { { 42100, 1 }, { 49600, 60 }, { 49700, 61 }, { 49800, 60 }, { 53000, 300 }, { 61000, 307 } }
end

H.test("material reference: a price that has fallen counts at the listings, a few cheap units at the average (FRV-1143)", function()
    local FM, env, r = Load()
    local ladder = Fallen(r)
    H.eq(Round(FM.MaterialRef(HIDE, env.clock)), 60300, "6g 03s, the average")
    local m = FM.MaterialUnit(HIDE, 20, View(env.clock, ladder), 0, {})
    H.eq(m.unit, 49600, "20 hides: the 60th listed, 4g 96s, not 6g 03s")
    H.eq(m.now, (42100 + 19 * 49600) / 20, "what the 20 cheapest cost")
    H.same({ m.refAt, m.refHours, m.refUsed }, { 60, 8, true }, "the tooltip's note; the history has the ladder's price")
    m = FM.MaterialUnit(HIDE, 40, View(env.clock, ladder), 0, {})
    H.same({ m.unit, m.refAt }, { 49700, 120 }, "40 hides: the 120th")
    -- 3 times the batch: 600 are listed at 53 or less... the next level is dearer than the average
    m = FM.MaterialUnit(HIDE, 170, View(env.clock, ladder), 0, {})
    H.same({ Round(m.unit), m.refAt }, { 60300, nil }, "170: the 510th costs more than the average, which stands")
    H.eq(Round(FM.MaterialUnit(HIDE, 264, View(env.clock, ladder), 0, {}).unit), 60300, "264: only 789 listed, as before")
    -- the few cheap Light Hides of FRV-196: 3 times the 10 lies in the dearer ones
    Dip(r)
    FM.dataVersion = FM.dataVersion + 1
    m = FM.MaterialUnit(HIDE, 10, View(env.clock), 0, {})
    H.same({ Round(m.unit), m.now, m.refAt }, { 110, 78, nil }, "10 at 78c, the rest at 1s 11c: the average")
    m = FM.MaterialUnit(HIDE, 3, View(env.clock), 0, {})
    H.same({ m.unit, m.now }, { 78, nil }, "3 of them: 9 more like them are listed, the price it is")
end)

H.test("material reference: weighted by time, a record stands at most 4 hours, a record that cannot tell is left out", function()
    local FM, env, r = Load()
    -- one hourly feed snapshot at 2s, then four 15-minute scans at 1s: an hour each
    local list = { Record(120, 200) }
    Scans(list, 60, 15, 100)
    list[#list + 1] = Record(0, 100)
    r.items[HIDE] = { d = table.concat(list, ";") }
    H.eq(Round(FM.MaterialRef(HIDE, env.clock)), 150, "the snapshot's hour weighs as much as the four scans' hour")
    -- 3s 7 hours ago stands for 4 hours, not 6
    r.items[HIDE] = { d = Record(420, 300) .. ";" .. Record(60, 100) .. ";" .. Record(30, 100) .. ";" .. Record(0, 100) }
    FM.dataVersion = FM.dataVersion + 1
    H.eq(Round(FM.MaterialRef(HIDE, env.clock)), 260, "(3s x 4h + 1s x 1h) / 5h")
    -- an Auctionator browse record with yours among them cannot tell: the price before it stands on through it
    local stamp = "b" .. B(NOW_MINUTES - 90)
    r.items[HIDE] = { d = Record(120, 200) .. ";" .. stamp .. "," .. B(50) .. "," .. B(3) .. ",1;" .. Record(60, 100)
        .. ";" .. Record(30, 100) .. ";" .. Record(0, 100) }
    FM.dataVersion = FM.dataVersion + 1
    H.eq(Round(FM.MaterialRef(HIDE, env.clock)), 150, "the browse record's 50c is left out")
    -- only yours listed: the 2s before it ends there, nothing of others is averaged for that time
    list = { Record(180, 200), Record(120, nil) }
    Scans(list, 60, 15, 100)
    list[#list + 1] = Record(0, 100)
    r.items[HIDE] = { d = table.concat(list, ";") }
    FM.dataVersion = FM.dataVersion + 1
    H.eq(Round(FM.MaterialRef(HIDE, env.clock)), 150, "2s for one hour, 1s for one hour")
end)

-- FRV-885: every cheap unit bought, one listing left at 10g of what costs 1s
H.test("material reference: one far dearer snapshot does not lift it many times over", function()
    local FM, env, r = Load()
    -- hourly records, 1s but for one of them
    local function Hours(dear)
        local list = {}
        for hour = 8, 0, -1 do list[#list + 1] = Record(hour * 60, hour == dear and 100000 or 100) end
        r.items[HIDE] = { d = table.concat(list, ";") }
        FM.dataVersion = FM.dataVersion + 1
    end
    for dear = 8, 0, -1 do
        Hours(dear)
        local want = dear == 0 and 100 or (7 * 100 + 150) / 8 -- the newest record has stood for no time yet
        H.eq(math.abs(FM.MaterialRef(HIDE, env.clock) - want) < 1e-6, true, dear .. " hours ago: its hour counts at 1s 50c")
    end
    Hours(3)
    local m = FM.MaterialUnit(HIDE, 50, View(env.clock, { { 100, 100 } }), 0, {})
    H.eq(m.unit < 110, true, "a batch of 50 near the AH's 1s: " .. m.unit)
    H.eq(m.now, 100, "what the ladder asks")
end)

H.test("material reference: a dear snapshot that stood for half of the window is held by the usual price", function()
    local FM, env, r = Load()
    -- two feed records of an item that did not change, 4 hours each, then the latest scan
    local dear = Record(480, 100) .. ";" .. Record(240, 100000) .. ";" .. Record(0, 100)
    local days = {}
    for ago = 5, 2, -1 do
        days[#days + 1] = table.concat({ "D" .. B(math.floor(NOW_MINUTES / 1440) - ago), B(4), B(4), B(100), B(400), B(40), "", "", "", "" }, ",")
    end
    r.items[HIDE] = { d = dear, r = table.concat(days, ";") }
    H.eq(FM.UsualPrice(HIDE, env.clock), 100, "its usual price")
    H.eq(Round(FM.MaterialRef(HIDE, env.clock)), 200, "half of the time at 1s, half at 3 times the usual price")
    -- a price that doubled for good is no odd one
    r.items[HIDE] = { d = Record(480, 100) .. ";" .. Record(240, 200) .. ";" .. Record(0, 200), r = table.concat(days, ";") }
    FM.dataVersion = FM.dataVersion + 1
    H.eq(Round(FM.MaterialRef(HIDE, env.clock)), 150, "1s for 4 hours, 2s for 4: in full")
end)

H.test("material reference: units a pick buys again are bought at most up to 3 times it", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "trade/sources/", "trade/calc/", "trade/Crafters.lua", "trade/PickLinks.lua" })
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.VendorUnit = function() return nil end
    FM.dataVersion = 0
    FM.trade = { pickT = env.clock }
    local r = FM.R()
    local function Top(last, records)
        local list = Scans({}, 480, 15, 100)
        if records then list = records end
        list[#list + 1] = Record(0, last)
        r.items[HIDE] = { d = table.concat(list, ";") }
        FM.dataVersion = FM.dataVersion + 1
        local e = FM.PickRebuy({ purchases = {} }, HIDE)
        H.eq(e.unit, e.top, "counted at it")
        return e.top
    end
    H.eq(Top(78), 100, "a dip: the average of the last hours")
    H.eq(Top(250), 250, "a price that rose: the last one")
    H.eq(Top(100000), 300, "one listing left at 10g: 3 times the average")
    H.eq(Top(100000, {}), 100000, "one price only: no average, the last one")
    -- the hide whose price has fallen (FRV-1143): the last scan's listings tell it, by how many are bought again
    local ladder, fp = Fallen(r), {}
    for i, level in ipairs(ladder) do
        fp[i] = F.Fingerprint({ owner = "x" .. i, count = level[2], buyout = level[1] * level[2], band = 3 })
    end
    r.last = { t = env.clock, fp = { [HIDE] = table.concat(fp, ",") } }
    FM.dataVersion = FM.dataVersion + 1
    H.eq(FM.PickRebuy({ purchases = {} }, HIDE, 20).unit, 49600, "20 again: 4g 96s, as the plan counts them")
    H.eq(Round(FM.PickRebuy({ purchases = {} }, HIDE, 170).unit), 60300, "170: the average")
end)

H.test("material reference: the latest snapshot's time when the view has none, nothing for an older scan's view", function()
    local FM, env, r = Load()
    Dip(r)
    local fresh = View(nil) -- the item tooltip's freshest ladders (trade/Cost.lua) carry no time
    H.eq(Round(FM.MaterialUnit(HIDE, 10, fresh, 0, {}).unit), 110, "the same reference as the table's")
    local past = View(env.clock)
    past.estimated = true -- RecordView: an older scan for "Past 3 days"
    H.eq(FM.MaterialUnit(HIDE, 10, past, 0, {}).unit, 78, "an older scan: its ladder alone")
    local plain = View(env.clock)
    plain.noRef = true
    H.eq(FM.MaterialUnit(HIDE, 10, plain, 0, {}).unit, 78, "a view without references")
end)

H.test("material reference: a crafted material whose own material was raised is marked too", function()
    local FM, env, r = Load()
    Dip(r)
    -- Cured Light Hide ("4231") from 1 Light Hide: crafted, its hide at the reference
    local crafts = { ["4231"] = { learned = true, makes = 1, reagents = { { key = HIDE, n = 1 } }, recipe = "Cured Light Hide" } }
    local m = FM.MaterialUnit("4231", 10, View(env.clock), 0, crafts)
    H.eq(m.src, "craft", "crafted (nothing listed of it)")
    H.eq(Round(m.unit), 110, "its hide at 1s 10c")
    H.eq(Round(m.parts[1].unit), 110, "the hide's line")
    H.eq(m.parts[1].now, 78, "the hide's ladder price for the tooltip")
    H.eq(m.refUsed, true, "the crafted material is marked")
end)

H.test("material reference: the history line of \"Past 3 days\" keeps the latest scan's ladder cost", function()
    local FM, env, r = Load()
    Dip(r)
    -- a pass with one craft: Light Leather Thing ("2300") from 10 Light Hide, 50s on the AH
    local craft = { key = "2300", learned = true, makes = 1, reagents = { { key = HIDE, n = 10 } }, recipe = "Thing",
        prof = "lw", profName = "Leatherworking" }
    FM.BuildSources = function() return { crafts = { craft }, byKey = {}, later = {}, vendors = {} } end
    FM.RunSliced = function(list, _, fn, done)
        for i, v in ipairs(list) do fn(v, i) end
        if done then done() end
    end
    FM.SuffixUnknown = function() return false end
    r.last = { t = env.clock, fp = {
        [HIDE] = ":" .. B(10) .. ":" .. B(780) .. ":3,:" .. B(40) .. ":" .. B(4440) .. ":3",
        ["2300"] = ":1:" .. B(5000) .. ":3",
    } }
    FM.RequestPass("refresh")
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through")
    local row = FM.trade.crafts[1]
    H.eq(Round(row.cost), 1100, "the table: 10 hides at the 1s 10c reference")
    H.eq(row.refUsed, true, "the row is marked")
    -- the batch of 5 crafts asks 50 hides: 10 at 78c and 40 at 1s 11c, 1s 04.4c each
    local line
    for _, entry in ipairs(r.track.h) do
        if entry:match("^" .. FM.Enc(NOW_MINUTES) .. "|") then line = entry end
    end
    H.eq(line ~= nil, true, "the latest scan's history line")
    H.eq(line:match("|2300:([^:]*):"), FM.Enc(1044), "the history holds the ladder's 10s 44c")
end)

-- Picks: Hillman's Cloak ("801") sells at 1g and needs one Medium Leather ("900") per craft; the AH lists 20 at 10s and
-- the others at 20s, the scans of 8 hours saw 15s
H.test("material reference: Picks counts the AH units at the reference, its buy step says what the AH asks", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Cost.lua",
        "trade/Crafts.lua", "trade/picks/" })
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end -- 100g: the gold limits nothing
    FM.dataVersion = 0
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function() return 100 end
    local r = FM.R()
    r.last = { t = env.clock, fp = {} }
    -- the cloak: four scans 6h apart with 200 sold each, so it has buyers
    local cloak = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3], f[9], f[10], f[11], f[22] = B(10000), B(50), B(360), B(200), B(3), B(200)
        cloak[#cloak + 1] = table.concat(f, ",")
    end
    r.items["801"] = { d = table.concat(cloak, ";") }
    r.items["900"] = { d = table.concat(Scans({}, 480, 0, 1500), ";") }
    local leather = { { 1000, 20 }, { 2000, 100000 } }
    local view = { t = env.clock, Get = function(key)
        if key == "900" then return { ladder = leather, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    local function Plan()
        local row = { key = "801", craft = { makes = 1, prof = "lw", recipe = "Hillman's Cloak", profName = "Leatherworking" },
            learned = true, sell = 10000, usual = 10000, cost = 1500, profit = 10000 * 0.95 - 1500, qty = 50, own = 0,
            sold12 = 100, parts = { { key = "900", n = 1, unit = 1500, src = "ah" } } }
        local out = { crafts = { row } }
        FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES },
            function() end)
        env.FlushTimers()
        for _, pick in ipairs(out.picks or {}) do
            if pick.key == "801" then return pick end
        end
    end
    local pick = Plan()
    H.eq(pick ~= nil, true, "a pick")
    local made = pick.made or pick.amount
    H.eq(Round(pick.invest / made), 1500, "each leather counts 15s, the reference")
    H.eq(table.concat(pick.steps, " > "):find("up to " .. FM.FormatMoney(1000), 1, true) ~= nil, true,
        "the buy step: what the AH asks (" .. table.concat(pick.steps, " > ") .. ")")
    FM.GetSettings().tableMatRefHours = 0
    pick = Plan()
    H.eq(Round(pick.invest / (pick.made or pick.amount)), 1000, "the setting at 0: 10s, the ladder")
    -- a vendor sells it at 12s (review round 1 of PR 78): the 10s units are still bought on the AH, counted at 12s
    FM.GetSettings().tableMatRefHours = 8
    FM.VendorUnit = function(key) if key == "900" then return 1200 end return nil end
    pick = Plan()
    H.eq(Round(pick.invest / (pick.made or pick.amount)), 1200, "the reference, at most the vendor's 12s")
    local steps = table.concat(pick.steps, " > ")
    H.eq(steps:find("up to " .. FM.FormatMoney(1000), 1, true) ~= nil, true, "bought on the AH at 10s: " .. steps)
    -- the price has fallen (FRV-1143): 3 times the pick's leather are listed at 10s; one unit fewer, and none of them counts
    -- at it, also those of the crafts planned before the last one
    FM.VendorUnit = function() return nil end
    leather = { { 1000, 3 * made }, { 2000, 100000 } }
    pick = Plan()
    H.same({ pick.made or pick.amount, Round(pick.invest) }, { made, 1000 * made }, "at the AH's 10s")
    leather = { { 1000, 3 * made - 1 }, { 2000, 100000 } }
    pick = Plan()
    H.same({ pick.made or pick.amount, Round(pick.invest) }, { made, 1500 * made }, "all of them at the average again")
end)
