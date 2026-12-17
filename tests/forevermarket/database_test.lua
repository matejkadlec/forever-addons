-- ForeverMarket's Database tab (FRV-77): trade/Database.lua (the rows and their numbers), ui/Database.lua (the columns,
-- filters, sort and Ctrl+Alt+click) and its branches in ui/table/.
-- Rules:
--   * every item ForeverMarket has data for (R.items) is one row, ignored items too; the search finds it by name
--   * its numbers are the ones the other tabs and the item tooltip use: the cheapest price now (FM.FreshUnitPrice), the
--     usual price (FM.UsualPrice) and its trend against the usual price of 7 days before, On AH from the latest
--     snapshot (yours in brackets), C/8h and C/24h from the rate of 12 hours (3 days when 12 hours have too little),
--     when it was last seen listed; one parse of the item's records gives the same numbers as each function alone
--   * the numbers are worked out by a pass in the background (FRV-485): after every saved deep scan or feed import and
--     a few seconds after login, without the tab shown; it waits in combat and while another pass runs, and keeps its
--     budget per frame; once it is through, opening the tab starts nothing (no progress in the footer)
--   * the columns (FRV-486): Item, Type / Slot, Price, 7d Avg, 7d Diff, On AH, C/8h, C/24h, Bags, Last seen, filling the
--     window's 932 px, every header with its sort arrow inside its column (measured with the header font's advances);
--     the level and the vendor price ("Vendor:") in the row tooltip; a sort saved by Lvl or Vendor starts by Item
--   * Rarities (the tab's own selection) and Level (1 to 60, this session) filter; an item whose quality or level is not
--     known yet stays listed
--   * sorted by name by default; typing in the search box filters the sorted list without sorting it again
--   * Ctrl+Alt+click (Shift up, the setting on) on an item link finds the item: the Database tab, its name in the
--     search box, its row lit

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "scan/Diff.lua",
    "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", "trade/Cost.lua", "trade/Database.lua", "ui/Database.lua", H.MARKET_TABLE }
local CLOTH, BOLT, CHEST, RING, PEBBLE = "2592", "2997", "2470", "1980", "3000"
local NAMES = { [CLOTH] = "Wool Cloth", [BOLT] = "Bolt of Woolen Cloth", [CHEST] = "Reinforced Leather Vest",
    [RING] = "Underworld Band", [PEBBLE] = "Shiny Pebble" }
-- what the client knows: quality, required level (nil: not loaded), vendor price, type, subtype, slot, class
local ITEMS = {
    [CLOTH] = { 1, 1, 33, "Tradeskill", "Cloth", "", 7 },
    [BOLT] = { 1, 1, 100, "Tradeskill", "Cloth", "INVTYPE_NON_EQUIP_IGNORE", 7 }, -- the client's token for none
    [CHEST] = { 2, 25, 1840, "Armor", "Leather", "INVTYPE_CHEST", 4 },
    [RING] = { 4, nil, nil, "Armor", "Miscellaneous", "INVTYPE_FINGER", 4 }, -- not loaded yet
    [PEBBLE] = { 0, 1, 1, "Miscellaneous", "Junk", "", 15 },
}
local DAY = 86400

-- A deep record: listed at min with qty units, gap minutes since the scan before, sold and ambiguous units
local function Deep(FM, t, min, qty, gap, sold, amb)
    return table.concat({ "r" .. FM.Stamp(t), B(min), B(qty), B(1), "", "", "", "", B(gap), B(sold or 0), "", "", B(amb or 0) }, ",")
end

-- A daily rollup of day d (UTC days since the epoch) with its cheapest price of every scan at min
local function Rollup(FM, t, min, n)
    local day = math.floor((t - FM.EPOCH) / DAY)
    return table.concat({ "D" .. B(day), B(n), B(n), B(min), B(min * n), B(100 * n), "0", "0", "0", B(60 * n) }, ",")
end

local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 330 * DAY + 13 * 3600 -- mid-day
    local now = env.clock
    env.C_Item = {
        GetItemInfoInstant = function(id)
            local e = ITEMS[tostring(id)]
            if not e then return nil end
            return id, e[4], e[5], e[6], 134400, e[7], 0
        end,
        GetItemInfo = function(id)
            local e = ITEMS[tostring(id)]
            if not (e and e[2]) then return nil end
            return NAMES[tostring(id)], "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. NAMES[tostring(id)] .. "]|h|r", e[1], 1, e[2],
                e[4], e[5], 20, e[6], 134400, e[3]
        end,
        GetItemQualityByID = function(id)
            local e = ITEMS[tostring(id)]
            return e and e[1] or nil
        end,
        RequestLoadItemDataByID = function(id) env.asked[#env.asked + 1] = id end,
    }
    env.asked = {}
    local r = FM.R()
    for key, name in pairs(NAMES) do r.names[key] = name end
    -- Wool Cloth: rollups of the last two weeks (usual 2s a week ago, 2s 40c now), scans of today with sales
    local cloth = {}
    for d = 15, 3, -1 do cloth[#cloth + 1] = Rollup(FM, now - d * DAY, d >= 8 and 200 or 240, 4) end
    r.items[CLOTH] = { r = table.concat(cloth, ";"), d = table.concat({
        Deep(FM, now - 2 * DAY, 240, 300, 60, 10),
        Deep(FM, now - 6 * 3600, 250, 280, 120, 20, 4),
        "r" .. FM.Stamp(now - 4 * 3600) .. ",=," .. B(120), -- unchanged: no sales, its gap counts
        Deep(FM, now - 2 * 3600, 245, 260, 120, 15),
    }, ";") }
    -- the bolt: listed now only, no history
    r.items[BOLT] = { d = Deep(FM, now - 3600, 900, 12, 60, 0) }
    -- the vest: seen four days ago only (a daily rollup)
    r.items[CHEST] = { r = Rollup(FM, now - 4 * DAY, 35000, 2) }
    r.items[RING] = { d = Deep(FM, now - 3600, 990000, 1, 60, 0) }
    r.items[PEBBLE] = { d = Deep(FM, now - 3600, 5, 40, 60, 0) }
    -- the latest snapshot: cloth 260 listed (20 yours), the bolt 12, the ring 1, pebbles 40
    r.last = { t = now - 3600, fp = {
        [CLOTH] = "x:" .. B(240) .. ":" .. B(240 * 245) .. ":2,@:" .. B(20) .. ":" .. B(20 * 260) .. ":2",
        [BOLT] = "x:" .. B(12) .. ":" .. B(12 * 900) .. ":2",
        [RING] = "x:1:" .. B(990000) .. ":2",
        [PEBBLE] = "x:" .. B(40) .. ":" .. B(200) .. ":2",
    } }
    FM.IsExcluded = function(key) return key == PEBBLE end
    FM.IsFavorite = function() return false end
    FM.OwnedCount = function(key) return key == CLOTH and 37 or 0, key == CLOTH and 37 or 0 end
    -- the slot's name as Blizzard writes it (ui/Upgrades.lua, not loaded here)
    -- (an unknown token comes back as it is)
    FM.UpgradeSlotName = function(equipLoc) return ({ INVTYPE_CHEST = "Chest", INVTYPE_FINGER = "Finger" })[equipLoc] or equipLoc end
    FM.trade = {}
    H.AutoRefresh(FM, true) -- Auto-refresh on: new data works the prices out again (off: its own test)
    return FM, env, r
end

local function Keys(rows)
    local keys = {}
    for i, row in ipairs(rows) do keys[i] = row.key end
    return keys
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

---------------------------------------------------------------- the numbers

H.test("database: one parse of an item's records gives the numbers each function gives alone", function()
    local FM, env = Setup()
    local now = env.clock
    local nowMinutes = math.floor((now - FM.EPOCH) / 60)
    for _, key in ipairs({ CLOTH, BOLT, CHEST, RING, PEBBLE }) do
        local n = FM.DatabaseNumbers(key, now, FM.FpView(FM.R().last))
        H.eq(n.price, FM.FreshUnitPrice(key), key .. ": the cheapest price now, as the item tooltip's")
        H.eq(n.usual, (FM.UsualPrice(key, now)), key .. ": the usual price")
        H.eq(n.usualThen, (FM.UsualPrice(key, now - 7 * DAY)), key .. ": the usual price 7 days before")
        local records = FM.DetailRecords(FM.R().items[key])
        for _, window in ipairs({ 12 * 60, 72 * 60 }) do
            H.same({ FM.SoldPer12h(key, nowMinutes, window, records) }, { FM.SoldPer12h(key, nowMinutes, window) },
                key .. ": the sales rate over " .. window .. " minutes, from the records as from the saved text")
        end
    end
    local cloth = FM.DatabaseNumbers(CLOTH, now, FM.FpView(FM.R().last))
    H.same({ cloth.price, cloth.usual, cloth.usualThen }, { 245, 240, 200 }, "Wool Cloth: 2s 45c now, usual 2s 40c, a week ago 2s")
    H.eq(Plain(FM.DatabaseTrendText(cloth.trend)), "+20%", "its trend over 7 days")
    H.same({ cloth.qty, cloth.own }, { 260, 20 }, "On AH: 260, 20 of them yours")
    -- the last 12 hours: 35 sold and 2 of 4 ambiguous over 6 hours of scans (the unchanged one counts its 2 hours)
    H.eq(cloth.sold12, 37 * 720 / 360, "C/8h and C/24h come from the 12 hour rate")
    H.eq(cloth.soldWide, false, "from 12 hours, not the 3 day window")
    H.eq(cloth.seen, now - 2 * 3600, "last seen: its newest record with a price")
    local vest = FM.DatabaseNumbers(CHEST, now, FM.FpView(FM.R().last))
    H.same({ vest.price, vest.qty, vest.usual, vest.trend }, { nil, 0, nil, nil }, "the vest: not listed, no usual price")
    H.eq(vest.seen, FM.EPOCH + math.floor((now - 4 * DAY - FM.EPOCH) / DAY) * DAY + 43200, "seen four days ago (its rollup's day)")
    H.eq(Plain(FM.DatabaseTrendText(-2.6)), "-3%", "a fall in red with its minus")
    H.eq(Plain(FM.DatabaseTrendText(0.2)), "0%", "no move")
    H.eq(Plain(FM.DatabaseTrendText(nil)), "-", "no trend without both")
end)

-- Review round 5 of PR 119: the usual price's window moves at the local day's start (FM.UsualDay); a row on screen
-- follows it then, without new data
H.test("database: a new local day works a row on screen out again, its usual price of that day", function()
    local FM, env = Setup()
    FM.TableRowsOf("database", "")
    env.FlushTimers()
    local row = FM.DatabaseRow(CLOTH)
    local before = row.sig
    FM.DatabaseFresh(row)
    H.eq(row.sig, before, "the same day and data: nothing worked out again")
    -- the first second of the next local day, as trade/Calc.lua counts days
    local day = FM.UsualDay(env.clock)
    local t = env.clock
    while FM.UsualDay(t) == day do t = t + 600 end
    env.clock = t
    FM.DatabaseFresh(row)
    H.eq(row.sig ~= before, true, "a new day: worked out again")
    H.eq(row.usual, (FM.UsualPrice(CLOTH, t)), "its usual price of the new day, as the item tooltip's")
end)

---------------------------------------------------------------- the rows

H.test("database: every item with data is a row, ignored ones too, found by name, sorted by name", function()
    local FM, env = Setup()
    FM.IsGear = function(key) return ITEMS[key][7] == 4 end -- (trade/Sources.lua is not loaded here)
    local rows = FM.TableRowsOf("database", "")
    env.FlushTimers()
    rows = FM.TableRowsOf("database", "")
    H.same(Keys(rows), { BOLT, CHEST, PEBBLE, RING, CLOTH }, "every item, A to Z; the ignored pebble too")
    H.same(Keys(FM.TableRowsOf("database", "WOOL")), { BOLT, CLOTH }, "the search: any case, part of the name")
    H.same(Keys(FM.TableRowsOf("database", "vest")), { CHEST }, "one item")
    H.same(Keys(FM.TableRowsOf("database", "nothing like it")), {}, "none")
    local cloth = FM.DatabaseRow(CLOTH)
    H.same({ cloth.level, cloth.vendor, cloth.typeText, cloth.typeFull }, { 1, 33, "Cloth", "Tradeskill · Cloth" },
        "level, vendor price and type from the client")
    local vest = FM.DatabaseRow(CHEST)
    H.same({ vest.level, vest.typeText, vest.typeFull }, { 25, "Chest", "Armor · Leather · Chest" }, "gear: its slot")
    local bolt = FM.DatabaseRow(BOLT)
    H.same({ bolt.typeText, bolt.typeFull }, { "Cloth", "Tradeskill · Cloth" },
        "an item that is no gear: its subtype, never the client's INVTYPE_NON_EQUIP_IGNORE")
    local ring = FM.DatabaseRow(RING)
    H.same({ ring.level, ring.info }, { nil, nil }, "the ring: the client has not loaded it")
    H.eq(env.asked[1], 1980, "so its data was asked for")
    H.same(FM.db.gearInfo.items, { [2470] = 252 },
        "the loaded gear's level and rarity are kept for the Upgrades tab (FRV-571): level * 10 + rarity, no cloth, no ring yet")
    -- the columns read (FRV-486)
    local cols = FM.DATABASE_COLUMNS
    H.eq(Plain(cols[9].text(cloth)), "37", "Bags: bags and bank")
    H.eq(Plain(cols[9].text(vest)), "-", "none")
    H.eq(Plain(cols[4].text(cloth)), "2s 40c", "7d Avg: the usual price")
    H.eq(Plain(cols[5].text(cloth)), "+20%", "7d Diff: its move over 7 days")
    H.eq(Plain(cols[6].text(cloth)), "260 (20)", "On AH with yours in brackets")
    H.eq(Plain(cols[10].text(cloth)), "2h", "last seen 2 hours ago")
    -- the level and the vendor price in the tooltip only, "Vendor:" (FRV-486)
    local tip = {}
    FM.DatabaseTooltipLines({ AddLine = function(_, text) tip[#tip + 1] = Plain(text) end }, ring)
    H.same({ tip[4], tip[5] }, { "Required level:  not known yet", "Vendor:  not known yet" }, "the ring: not loaded yet")
    H.eq(table.concat(tip, "|"):find("Type:", 1, true), nil, "no Type line: the Type column shows it (FRV-551)")
    tip = {}
    FM.DatabaseTooltipLines({ AddLine = function(_, text) tip[#tip + 1] = Plain(text) end }, vest)
    H.same({ tip[4], tip[5] }, { "Required level:  25", "Vendor:  18s 40c" }, "the vest: its level and what a vendor pays")
    -- the tooltip's You have names the soulbound units (review round 1 of PR 119: the second value was cut off)
    FM.OwnedCount = function() return 37, 30 end
    local lines = {}
    FM.DatabaseTooltipLines({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }, cloth)
    H.eq(lines[#lines], "You have:  37  bags and bank, 7 soulbound", "the last line: what you have, 7 of it soulbound")
    -- your other characters' units under it (FRV-11, review round 1 of PR 135), also for an item only they hold
    FM.OtherCharsStock = function() return { { char = "Bankalt", name = "Bankalt", all = 40, free = 40, t = env.clock } }, 40, 40 end
    lines = {}
    FM.DatabaseTooltipLines({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }, cloth)
    H.same({ lines[#lines - 1], lines[#lines] }, { "You have:  37  bags and bank, 7 soulbound", "Also on:  Bankalt 40" },
        "Also on under You have")
    FM.OwnedCount = function() return 0, 0 end
    lines = {}
    FM.DatabaseTooltipLines({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }, cloth)
    H.same({ lines[#lines - 1], lines[#lines] }, { " ", "Also on:  Bankalt 40" }, "only on Bankalt: a blank line, then the row")
end)

H.test("database: Rarities and Level filter, an unknown quality or level stays; the sort is kept while you type", function()
    local FM, env = Setup()
    FM.TableRowsOf("database", "")
    env.FlushTimers()
    FM.SetTableRarity("database", 0, false) -- Poor unchecked
    H.same(Keys(FM.TableRowsOf("database", "")), { BOLT, CHEST, RING, CLOTH }, "the pebble (Poor) is hidden")
    H.eq(Plain(FM.TableFooterText(4, "database")):find("Poor hidden", 1, true) ~= nil, true, "the footer says so")
    FM.SetTableRarity("database", 0, true)
    FM.DatabaseSetLevelRange(20, 30)
    H.same(Keys(FM.TableRowsOf("database", "")), { CHEST, RING }, "level 20 to 30: the vest; the ring's level is not known")
    H.same({ FM.DatabaseSetLevelRange("70", "") }, { 60, 60 }, "clamped to 1 to 60, empty = the end")
    H.same({ FM.DatabaseSetLevelRange(30, 5) }, { 5, 30 }, "the two swapped")
    FM.DatabaseSetLevelRange(1, 60)
    -- by price, dearest first: the ring, the vest has none (last)
    FM.TableSortOf("database").list = { { col = 3, desc = true } }
    H.same(Keys(FM.TableRowsOf("database", "")), { RING, BOLT, CLOTH, PEBBLE, CHEST }, "by price; an item not listed last")
    -- typing filters the kept order: no new sort while nothing it depends on changed
    local sorts = 0
    local sort = table.sort
    table.sort = function(...) sorts = sorts + 1 return sort(...) end
    local found = Keys(FM.TableRowsOf("database", "o"))
    table.sort = sort
    H.same(found, { RING, BOLT, CLOTH, CHEST }, "the rows holding \"o\", in the kept order")
    H.eq(sorts, 0, "no sort while typing")
end)

---------------------------------------------------------------- the columns (FRV-486)

-- Friz Quadrata TT's advances, per 1000 units of its em, for the characters 32 (space) to 126: fonts/FRIZQT__.TTF (file
-- 615960 on wago.tools), the font of the headers' GameFontNormal (Blizzard_Fonts_Shared Fonts.xml: SystemFont_Shadow_Med1,
-- 12 px)
local ADVANCES = { 261, 426, 640, 640, 556, 738, 852, 426, 322, 325, 640, 640, 257, 393, 257, 430, 640, 640, 640, 640, 640,
    640, 640, 640, 640, 640, 257, 257, 521, 640, 521, 532, 889, 767, 633, 670, 743, 550, 469, 793, 791, 304, 290, 657, 552, 1003,
    788, 856, 577, 855, 633, 580, 538, 752, 655, 1002, 722, 638, 654, 333, 374, 328, 521, 521, 521, 545, 588, 521, 624, 582, 333,
    619, 589, 256, 254, 528, 252, 926, 593, 631, 627, 625, 349, 467, 347, 589, 568, 833, 552, 561, 517, 333, 521, 333, 695 }

-- A header's width on the screen at 12 px (kerning left out: it narrows these headers by a few tenths of a pixel)
local function HeaderWidth(text)
    local units = 0
    for i = 1, #text do units = units + ADVANCES[text:byte(i) - 31] end
    return units * 12 / 1000
end

H.test("database: ten columns in the maintainer's order fill the window, every header with its sort arrow fits", function()
    local FM = Setup()
    local titles, width = {}, 0
    for i, col in ipairs(FM.DATABASE_COLUMNS) do
        titles[i] = col.title
        width = width + col.width
    end
    H.eq(table.concat(titles, ", "), "Item, Type / Slot, Price, 7d Avg, 7d Diff, On AH, C/8h, C/24h, Bags, Last seen",
        "the ten columns, no Lvl and no Vendor")
    H.eq(width, 932, "they fill the window's 932 px (it has one width), nothing past it")
    -- ui/table/Layout.lua: a header is its column less 4 px, its text 2 px in from its aligned side, the sort arrow (12 px)
    -- 2 px beyond the text; the text taken 20% wider than the font file says, for the client's rounding to pixels
    for _, col in ipairs(FM.DATABASE_COLUMNS) do
        local need = math.ceil(HeaderWidth(col.title) * 1.2) + 2 + 2 + 12 + 4
        H.eq(col.width >= need, true, string.format("%s: %d px hold %d", col.title, col.width, need))
    end
    -- the tips say what the numbers are
    local tips = {}
    for _, col in ipairs(FM.DATABASE_COLUMNS) do tips[col.title] = col.tip end
    H.eq(tips["7d Avg"]:find("usual price", 1, true) ~= nil, true, "7d Avg: the usual price")
    H.eq(tips["7d Avg"]:find(FM.FLIP.USUAL_DAYS .. " days", 1, true) ~= nil, true, "of the window trade/Calc.lua uses")
    H.eq(tips["Bags"]:find("bags and bank", 1, true) ~= nil, true, "Bags: this character's bags and bank")
end)

H.test("database: a sort saved by Lvl or Vendor (before FRV-486) starts by Item, A to Z, without an error", function()
    local OLD = "Item|Lvl|Type / Slot|Price|Usual|Trend 7d|On AH|C/8h|C/24h|Vendor|You have|Last seen"
    for _, col in ipairs({ 2, 10 }) do
        local FM, env = Setup()
        FM.GetSettings().tableSort = { database = { list = { { col = col, desc = true } }, sig = OLD } }
        local state = FM.TableSortOf("database")
        H.same({ #state.list, state.list[1].col, state.list[1].desc }, { 1, 1, false }, "saved by column " .. col .. ": Item, A to Z")
        FM.TableRowsOf("database", "")
        env.FlushTimers()
        H.same(Keys(FM.TableRowsOf("database", "")), { BOLT, CHEST, PEBBLE, RING, CLOTH }, "the rows by name")
    end
end)

---------------------------------------------------------------- the pass in the background (FRV-485)

-- Timers one at a time (env.Step); the clock moves only by hand
local function Stepper(env)
    local queue = {}
    env.C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
    function env.Step()
        local fn = table.remove(queue, 1)
        if fn then fn() end
        return fn ~= nil
    end
end

-- Steps the timers until the prices pass is through
local function RunPass(FM, env)
    for _ = 1, 1000 do
        if not FM.DatabaseBusy() then return end
        env.Step()
    end
    error("the pass never ended")
end

H.test("database: a saved deep scan or feed import works the prices out in the background, the tab not shown", function()
    local FM, env, r = Setup()
    Stepper(env)
    FM.RequestPass = function() end -- the trade pass is another test's
    FM.OnDeepScanSaved()
    H.eq(FM.DatabaseBusy(), true, "the pass runs")
    RunPass(FM, env)
    H.same({ FM.DatabaseProgress() }, { 5, 5 }, "every row worked out")
    local cloth = FM.DatabaseRow(CLOTH)
    H.same({ cloth.price, cloth.usual, cloth.qty, cloth.own }, { 245, 240, 260, 20 }, "Wool Cloth's numbers, as the tab shows them")
    H.eq(FM.TableTabShown(), nil, "the tab was never shown")
    -- opening Items now: nothing to work out, no progress in the footer
    FM.TableRowsOf("database", "")
    H.eq(FM.DatabaseBusy(), false, "opening Items starts nothing")
    H.eq(FM.DatabaseFooterNote(), "", "the footer shows no progress")
    -- a newer snapshot: worked out again, the footer says how far while it runs
    r.last = { t = env.clock, fp = r.last.fp }
    FM.OnDeepScanSaved()
    H.eq(FM.DatabaseFooterNote():find("prices of 0 of 5 items worked out", 1, true) ~= nil, true, "a new snapshot: the pass again")
    RunPass(FM, env)
    H.same({ FM.DatabaseProgress() }, { 5, 5 }, "through again")
    -- the marketplace off (FRV-253): nothing in the background
    FM.GetSettings().marketEnabled = false
    r.last = { t = env.clock + 60, fp = r.last.fp }
    FM.OnDeepScanSaved()
    H.eq(FM.DatabaseBusy(), false, "the marketplace off: no pass")
end)

-- FRV-673: with Auto-refresh off only the first view of the session and Refresh work the prices out
H.test("database: Auto-refresh off: the first view works the prices out, then only Refresh; a row on screen stays current", function()
    local FM, env, r = Setup()
    Stepper(env)
    FM.GetSettings().tablePicksLock = true
    FM.RequestPass, FM.EnsureTrade = function() end, function() end
    FM.OnDeepScanSaved()
    H.eq(FM.DatabaseBusy(), false, "a deep scan, Items not seen yet: nothing in the background")
    FM.TableRowsOf("database", "")
    H.eq(FM.DatabaseBusy(), true, "the first view of the session: the pass")
    RunPass(FM, env)
    H.same({ FM.DatabaseProgress() }, { 5, 5 }, "every row worked out")
    H.eq(FM.DatabaseWaits(), nil, "nothing waits")
    r.last = { t = env.clock, fp = r.last.fp }
    FM.OnDeepScanSaved()
    FM.TableRowsOf("database", "")
    H.eq(FM.DatabaseBusy(), false, "a newer snapshot: no pass")
    H.eq(FM.DatabaseWaits(), "newer AH data", "it waits for Refresh")
    local row = FM.DatabaseRow(BOLT)
    row.price = 1
    FM.DatabaseFresh(row)
    H.eq(row.price, 900, "a row on screen: worked out as it is drawn")
    -- what you change yourself starts nothing either
    FM.SetTableRarity("database", 0, false)
    FM.DatabaseSetLevelRange(1, 60)
    FM.TableRowsOf("database", "wool")
    H.eq(FM.DatabaseBusy(), false, "Rarities, Level and the search: no pass")
    FM.DatabaseRefresh()
    H.eq(FM.DatabaseBusy(), true, "Refresh: the pass")
    RunPass(FM, env)
    H.eq(FM.DatabaseWaits(), nil, "nothing waits any more")
    -- Auto-refresh switched on: the next newer snapshot starts it again
    H.AutoRefresh(FM, true)
    r.last = { t = env.clock + 60, fp = r.last.fp }
    FM.TableRowsOf("database", "")
    H.same({ FM.DatabaseBusy(), FM.DatabaseWaits() }, { false, "newer AH data" }, "Auto-refresh on: looking at the tab starts nothing")
    FM.OnDeepScanSaved()
    H.eq(FM.DatabaseBusy(), true, "a deep scan does")
    RunPass(FM, env)
    for _, case in ipairs({ { "tableAutoScan", "scan" }, { "tableAutoFeed", "feed" }, { "tableAutoLogin", "login" } }) do
        r.last = { t = r.last.t + 60, fp = r.last.fp }
        FM.GetSettings()[case[1]] = false
        H.eq(FM.DatabaseStartPass(case[2]), false, case[2] .. ": not with its trigger unticked (FRV-721)")
        FM.GetSettings()[case[1]] = true
        H.eq(FM.DatabaseStartPass(case[2]), true, case[2] .. ": ticked")
        RunPass(FM, env)
    end
end)

H.test("database: after login the pass waits a few seconds, then works every price out", function()
    local FM, env = Setup()
    Stepper(env)
    FM.SweepItems = function() end -- the saved data's sweep is its own test's
    FM.RequestPass = function() end -- and so is the marketplace's first pass, which goes first (firstpass_test.lua)
    env.FireEvent("PLAYER_LOGIN")
    for _ = 1, 10 do env.Step() end
    H.eq(FM.DatabaseBusy(), true, "started by the login")
    H.eq(FM.DatabaseHeld(), "login", "it waits out the login's first seconds")
    H.eq((FM.DatabaseProgress()), 0, "nothing worked out yet")
    env.clock = env.clock + 5
    RunPass(FM, env)
    H.same({ FM.DatabaseProgress() }, { 5, 5 }, "five seconds on: every row")
end)

H.test("database: the pass waits in combat and while another pass runs, and keeps its budget per frame", function()
    local FM, env = Setup()
    Stepper(env)
    local combat, trade = true, false
    env.InCombatLockdown = function() return combat end
    FM.TradeBusy = function() return trade end
    local ms = 0 -- 4 ms per look at the clock: a frame of the pass works out two rows in its 6 ms
    env.debugprofilestop = function()
        ms = ms + 4
        return ms
    end
    FM.DatabaseStartPass("scan")
    for _ = 1, 5 do env.Step() end
    H.eq(FM.DatabaseHeld(), "combat", "in combat it waits")
    H.eq((FM.DatabaseProgress()), 0, "nothing worked out in combat")
    combat, trade = false, true
    for _ = 1, 5 do env.Step() end
    H.eq(FM.DatabaseHeld(), "pass", "the trade pass runs: it waits")
    H.eq((FM.DatabaseProgress()), 0, "nothing worked out beside it")
    trade = false
    env.Step()
    H.eq((FM.DatabaseProgress()), 2, "one frame: two rows")
    RunPass(FM, env)
    H.same({ FM.DatabaseProgress() }, { 5, 5 }, "then the rest, frame by frame")
    -- a row on screen is worked out at once also in combat (FM.DatabaseFresh): what you look at is current
    combat = true
    FM.R().last = { t = env.clock, fp = FM.R().last.fp }
    local row = FM.DatabaseRow(BOLT)
    FM.DatabaseFresh(row)
    H.eq(row.price, 900, "the bolt on screen: worked out in combat")
end)

---------------------------------------------------------------- Ctrl+Alt+click

H.test("database: Ctrl+Alt+click finds the item: Ctrl and Alt only, the setting on; the link, an item ID or a key", function()
    local FM, env = Setup()
    local ctrl, alt, shift = true, true, false
    env.IsControlKeyDown = function() return ctrl end
    env.IsAltKeyDown = function() return alt end
    env.IsShiftKeyDown = function() return shift end
    H.eq(FM.DatabaseFindClick(), true, "Ctrl+Alt")
    shift = true
    H.eq(FM.DatabaseFindClick(), false, "with Shift: the link goes to the chat, not here")
    shift, alt = false, false
    H.eq(FM.DatabaseFindClick(), false, "Ctrl alone: the Dressing Room")
    alt, ctrl = true, false
    H.eq(FM.DatabaseFindClick(), false, "Alt alone: Auctionator's and bag AddOns' own")
    ctrl = true
    FM.GetSettings().databaseClick = false
    H.eq(FM.DatabaseFindClick(), false, "the setting off")
    FM.GetSettings().databaseClick = true
    H.eq(FM.DatabaseKeyOf("|cff1eff00|Hitem:2592::::::::25:::::|h[Wool Cloth]|h|r"), CLOTH, "a chat link")
    H.eq(FM.DatabaseKeyOf(2592), CLOTH, "an item ID")
    H.eq(FM.DatabaseKeyOf("item:2470:0:0"), CHEST, "an item string")
    H.eq(FM.DatabaseKeyOf("|Hspell:1234|h[Spell]|h"), nil, "a spell link is no item")
    -- the window cannot be made in the tests: what it would show
    FM.DatabaseFind("|cff1eff00|Hitem:2592::::::::25:::::|h[Wool Cloth]|h|r")
    H.same({ FM.TableFound() }, { CLOTH, "Wool Cloth" }, "found: its name in the search box, its row lit")
end)

-- Review round 1 of PR 119: an item hidden by Rarities or Level read as "no prices" when Ctrl+Alt+click found it
H.test("database: the item a Ctrl+Alt+click found is listed whatever Rarities and Level say; no prices only without data", function()
    local FM, env = Setup()
    FM.TableRowsOf("database", "")
    env.FlushTimers()
    FM.SetTableRarity("database", 0, false) -- Poor unchecked: the pebble is hidden
    FM.DatabaseSetLevelRange(50, 60)       -- and every item under level 50
    H.same(Keys(FM.TableRowsOf("database", "")), { RING }, "the ring alone: its level is not known")
    env.clock = env.clock + 1
    FM.DatabaseFind(3000) -- the pebble
    H.same({ FM.TableFound() }, { PEBBLE, "Shiny Pebble" }, "found")
    H.same(Keys(FM.TableRowsOf("database")), { PEBBLE }, "listed although Poor and level 1 are hidden")
    H.eq(Plain(FM.DatabaseEmptyText("shiny pebble", PEBBLE)):find("no prices", 1, true), nil, "an item with data never reads \"no prices\"")
    H.eq(Plain(FM.DatabaseEmptyText("thunderfury", "19019")):find("no prices for", 1, true) ~= nil, true, "an item without data does")
end)

H.test("database: the game's modified item click is hooked, after its own handling, with Ctrl+Alt only", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua" })
    FM.InitializeSavedData()
    local handled = {}
    env.HandleModifiedItemClick = function(link) handled[#handled + 1] = link return false end
    -- ui/Database.lua runs after the game defined the function, as in the client
    local chunk = assert(loadfile("addons/ForeverMarket/ui/Database.lua"))
    setfenv(chunk, env)
    chunk("ForeverMarket", FM)
    local found = {}
    FM.TableFind = function(key) found[#found + 1] = key return true end
    local ctrl, alt = true, true
    env.IsControlKeyDown = function() return ctrl end
    env.IsAltKeyDown = function() return alt end
    env.IsShiftKeyDown = function() return false end
    env.clock = 100
    env.HandleModifiedItemClick("|Hitem:2592:::|h[Wool Cloth]|h")
    H.same({ handled[1] ~= nil, found[1] }, { true, CLOTH }, "the game's handling first, then the find")
    env.clock = 101
    alt = false
    env.HandleModifiedItemClick("|Hitem:2470:::|h[Vest]|h")
    H.same({ #handled, #found }, { 2, 1 }, "Ctrl alone: the game's only")
    alt = true
    env.HandleModifiedItemClick("|Hitem:2470:::|h[Vest]|h")
    env.HandleModifiedItemClick("|Hitem:2470:::|h[Vest]|h") -- a second hook seeing the same click
    H.same(found, { CLOTH, CHEST }, "one find per click")
    env.clock = 102
    env.GetMouseButtonClicked = function() return "RightButton" end
    env.HandleModifiedItemClick("|Hitem:2592:::|h[Wool Cloth]|h")
    H.same(found, { CLOTH, CHEST }, "a right-click finds nothing")

    -- the AH's own lists, hooked when its UI loads: the browse list, a Buy page's item and its icon (review round 2 of
    -- PR 119: the icon passes its click on as a method call, no script of the display runs)
    local function Scripted()
        local frame = { hooks = {} }
        function frame:HookScript(name, fn) self.hooks[name] = fn end
        return frame
    end
    local display = Scripted()
    display.ItemButton = Scripted()
    function display:GetItemKey() return { itemID = 4234 } end
    local browse = { OnBrowseResultSelected = function() end }
    env.AuctionHouseFrame = { BrowseResultsFrame = browse, ItemBuyFrame = { ItemDisplay = display } }
    env.FireEvent("ADDON_LOADED", "Blizzard_AuctionHouseUI")
    env.clock = 103
    browse:OnBrowseResultSelected({ itemKey = { itemID = 2997 } })
    env.clock = 104
    display.ItemButton.hooks.OnClick(display.ItemButton, "LeftButton")
    env.clock = 105
    display.hooks.OnClick(display, "RightButton")
    H.same(found, { CLOTH, CHEST, "2997", "4234" }, "the browse list's row and the icon find; a right-click on the item does not")
end)
