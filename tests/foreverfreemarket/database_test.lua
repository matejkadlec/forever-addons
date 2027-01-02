-- ForeverFreeMarket's Database tab (FRV-77): trade/Database.lua (the rows and their numbers), ui/Database.lua (the columns,
-- filters, sort and Ctrl+Alt+click) and its branches in ui/table/.
-- Rules:
--   * every item ForeverFreeMarket has data for (R.items) is one row, ignored items too; the search finds it by name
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
--   * while the pass runs only the rows in view and the footer are drawn, once a second; the list is made once, at its end,
--     with every row at the place its numbers give it. Without a search the tab gets the kept list itself, a new one only
--     when what it depends on changed (FRV-1219)
--   * for the pass in the background the rows are made in pieces (FRV-1312): the same rows as in one go, those of the newest
--     data when it changes meanwhile, and all of them for whoever reads them before they are done
--   * FM.DatabaseFind (the click on an item anywhere, itemclicks_test.lua) finds the item: the Database tab, its name in
--     the search box, its row lit

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "scan/Diff.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Cost.lua", "trade/Database.lua", "ui/Database.lua", H.MARKET_TABLE }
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
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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
    -- FRV-882: gone for 40 days, its days are in their months: about (day 330 is 2026-11-27: 60 to 31 days ago are 09-28 to
    -- 10-27, of October the 1st to the 27th, their middle the 14th)
    local saved = FM.R().items[CHEST]
    FM.R().items[CHEST] = { r = Rollup(FM, now - 40 * DAY, 35000, 2) }
    FM.PruneRollups(FM.R().items[CHEST], math.floor((now - FM.EPOCH) / 60))
    local gone = FM.DatabaseNumbers(CHEST, now, FM.FpView(FM.R().last))
    H.eq(gone.seen, FM.EPOCH + 286 * DAY + 43200, "the middle of October's days")
    H.eq(gone.seenAbout, true, "about")
    FM.R().items[CHEST] = { r = Rollup(FM, now - 95 * DAY, 35000, 2) }
    FM.PruneRollups(FM.R().items[CHEST], math.floor((now - FM.EPOCH) / 60))
    H.eq(FM.DatabaseNumbers(CHEST, now, FM.FpView(FM.R().last)).seen, nil, "not in the last 60 days")
    FM.R().items[CHEST] = saved
    H.eq(vest.seenAbout, nil, "a daily rollup tells the day")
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
    -- the first second of the next local day, as trade/calc/ counts days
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
    FM.IsGear = function(key) return ITEMS[key][7] == 4 end -- (trade/sources/ is not loaded here)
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
    H.eq(Plain(cols[10].text({ seen = cloth.seen - 45 * DAY, seenAbout = true })), "~45d", "by its month alone: about")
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
    H.eq(tips["7d Avg"]:find(FM.FLIP.USUAL_DAYS .. " days", 1, true) ~= nil, true, "of the window trade/calc/ uses")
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

H.test("database: the shown list is made once, at the end of the pass, in the order of the numbers (FRV-1219)", function()
    local FM, env = Setup()
    Stepper(env)
    local tab = FM.TableUI.TAB_BY_ID.database
    local levels = { { col = 3, desc = true } } -- by Price, the dearest first
    local function List() return FM.DatabaseTabRows(nil, levels, tab.columns) end
    local drawn, filled = 0, 0
    FM.TableTabShown = function() return "database" end
    FM.RefreshTable = function() drawn = drawn + 1 end
    FM.RefreshTableRows = function() filled = filled + 1 end
    local clock = 100
    env.GetTime = function() return clock end
    local ms = 0 -- a frame of the pass works out two rows
    env.debugprofilestop = function()
        ms = ms + 4
        return ms
    end
    local first = List()
    H.same(Keys(first), { BOLT, CHEST, PEBBLE, RING, CLOTH }, "no prices yet: by name")
    for _ = 1, 2 do
        clock = clock + 2
        env.Step()
    end
    H.same({ FM.DatabaseBusy(), drawn, filled }, { true, 0, 2 }, "at work: the rows in view, no new list")
    H.eq(List() == first, true, "whoever draws the tab meanwhile gets the same list")
    clock = clock + 2
    RunPass(FM, env)
    H.same({ drawn, filled }, { 1, 2 }, "the end: the list once")
    local last = List()
    H.same(Keys(last), { RING, BOLT, CLOTH, PEBBLE, CHEST }, "by price, the one without last")
    -- the same order as a sort of all rows made from scratch
    local prices = {}
    for _, key in ipairs({ CLOTH, BOLT, CHEST, RING, PEBBLE }) do prices[key] = FM.DatabaseNumbers(key).price or -1 end
    local expected = { CLOTH, BOLT, CHEST, RING, PEBBLE }
    table.sort(expected, function(a, b) return prices[a] > prices[b] end)
    H.same(Keys(last), expected, "as sorted from scratch")
    H.eq(List() == last, true, "nothing new: the kept list itself")
    local function Search(text) return FM.DatabaseTabRows(text, levels, tab.columns) end
    local wool = Search("wool")
    H.eq(wool == last, false, "a search: a list of its own")
    H.eq(Search("wool") == wool, true, "kept while it stands")
    H.same({ #Search("e") > #wool, Search("wool") == wool }, { true, false }, "another search: another list")
    H.eq(#last, 5, "which leaves the kept one whole")
    FM.SetTableRarity("database", 0, false)
    H.same({ List() == last, #last, #List() }, { false, 5, 4 }, "a filter: a new list, the old one unchanged")
    H.eq(#Search("e") < 5, true, "the search follows the filter")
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
    for _ = 1, 20 do -- (the rows are made first, FRV-1312)
        if FM.DatabaseProgress() > 0 then break end
        env.Step()
    end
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

---------------------------------------------------------------- the rows in pieces (FRV-1312)

-- 205 more items, a frame that is over at every look, and the names read in the longest frame so far
local function Many()
    local FM, env, r = Setup()
    Stepper(env)
    FM.RequestPass = function() end
    for i = 1, 205 do
        local key = tostring(50000 + i)
        r.names[key], r.items[key] = "Item " .. i, { d = Deep(FM, env.clock - 3600, 100 + i, 5, 60, 0) }
    end
    local now, ms = 100, 0
    env.GetTime = function() return now end
    env.debugprofilestop = function()
        ms = ms + 10
        return ms
    end
    local seen = { reads = 0, longest = 0 }
    local GetName = FM.GetName
    FM.GetName = function(...)
        seen.reads = seen.reads + 1
        return GetName(...)
    end
    -- one frame: every timer that waited at its start
    function seen.Frame()
        now = now + 1
        seen.reads = 0
        env.Step()
        seen.longest = math.max(seen.longest, seen.reads)
    end
    return FM, env, r, seen
end

-- Frames until the pass is through; each(n) after the n-th
local function Through(FM, seen, each)
    for n = 1, 5000 do
        if not FM.DatabaseBusy() then return n end
        seen.Frame()
        if each then each(n) end
    end
    error("the pass never ended")
end

-- The rows are those of R.items as it is now, each once, with its name and its numbers
local function CheckRows(FM, r, text)
    local expected, names = {}, {}
    for key in pairs(r.items) do expected[#expected + 1] = key end
    local keys = Keys(FM.DatabaseRows())
    for _, row in ipairs(FM.DatabaseRows()) do
        names[row.key] = row.name
        H.eq(FM.DatabaseRow(row.key) == row, true, text .. ": " .. row.key .. " is found by its key")
        H.eq(row.price, FM.DatabaseNumbers(row.key).price, text .. ": the price of " .. row.key)
    end
    table.sort(expected)
    table.sort(keys)
    H.same(keys, expected, text .. ": every item once")
    for _, key in ipairs(keys) do H.eq(names[key], r.names[key], text .. ": the name of " .. key) end
end

H.test("database: the rows are made in pieces in the background, the same as in one go (FRV-1312)", function()
    local FM, env, r, seen = Many()
    H.eq(FM.DatabaseStartPass("scan"), true, "asked for")
    H.same({ FM.DatabaseBusy(), seen.reads }, { true, 0 }, "at work, nothing in the frame that asked")
    H.eq(FM.DatabaseWaits(), nil, "nothing waits for Refresh")
    Through(FM, seen)
    H.eq(seen.longest, 40, "40 names a frame at most (its first look at the clock never ends it)")
    local order = {}
    for key in pairs(r.items) do order[#order + 1] = key end
    H.same(Keys(FM.DatabaseRows()), order, "in the order of the data, as in one go")
    CheckRows(FM, r, "first call")
    -- later: a name that came, nothing else
    local _, names = FM.DatabaseVersion()
    r.names["50007"] = "Another name"
    FM.dataVersion = (FM.dataVersion or 0) + 1
    r.last = { t = env.clock, fp = r.last.fp }
    seen.longest = 0
    FM.DatabaseStartPass("scan")
    H.eq(seen.reads <= 20, true, "a later call: nothing in the frame that asked either")
    Through(FM, seen)
    H.eq(seen.longest, 40, "and in pieces")
    H.eq(select(2, FM.DatabaseVersion()), names + 1, "the names' version tells of it once")
    CheckRows(FM, r, "later call")
end)

H.test("database: data that changes while the rows are made ends in the rows of the newest (FRV-1312)", function()
    -- an item more, one less, another name
    local FM, _, r, seen = Many()
    FM.DatabaseStartPass("scan")
    Through(FM, seen, function(n)
        if n ~= 4 then return end
        for i = 1, 60 do r.names["6" .. i], r.items["6" .. i] = "New " .. i, { d = r.items["50001"].d } end
        r.items["50002"], r.items[CLOTH] = nil, nil
        r.names["50003"] = "Renamed"
        FM.dataVersion = (FM.dataVersion or 0) + 1
    end)
    CheckRows(FM, r, "changed")
    H.eq(FM.DatabaseRow(CLOTH), nil, "a gone item has no row")
    -- the realm's data deleted
    local env
    FM, env, r, seen = Many()
    FM.DatabaseStartPass("scan")
    local other = { items = { [BOLT] = r.items[BOLT] }, names = { [BOLT] = NAMES[BOLT] }, last = r.last }
    local R = FM.R
    Through(FM, seen, function(n)
        if n ~= 4 then return end
        setmetatable(other, { __index = r })
        FM.R = function() return other end
        FM.dataVersion = (FM.dataVersion or 0) + 1
    end)
    H.same(Keys(FM.DatabaseRows()), { BOLT }, "another bucket: its rows alone")
    -- back to the first one without a change of it
    FM.R = R
    H.eq(#FM.DatabaseRows(), 210, "and the first one's again")
    -- a change at every look: after three tries at once, never without an end
    FM, env, r, seen = Many()
    FM.DatabaseStartPass("scan")
    local frames = 0
    Through(FM, seen, function()
        frames = frames + 1
        if #env.asked == 0 and FM.DatabaseProgress() == 0 then FM.dataVersion = (FM.dataVersion or 0) + 1 end
    end)
    CheckRows(FM, r, "always changing")
end)

H.test("database: the tab opened while the rows are made shows every item and starts the pass (FRV-1312)", function()
    local FM, _, r, seen = Many()
    FM.DatabaseStartPass("scan")
    for _ = 1, 4 do seen.Frame() end
    H.eq(#FM.TableRowsOf("database", ""), 210, "every item at once")
    H.eq(FM.DatabaseFooterNote():find("prices of 0 of 210 items", 1, true) ~= nil, true, "the pass has begun")
    Through(FM, seen)
    CheckRows(FM, r, "opened")
    -- a row asked for meanwhile, then asked for again
    FM, _, r, seen = Many()
    FM.DatabaseStartPass("scan")
    for _ = 1, 4 do seen.Frame() end
    H.eq(FM.DatabaseRow("50205").name, "Item 205", "a row nobody has made yet")
    H.eq(FM.DatabaseBusy(), true, "the pass still comes")
    FM.DatabaseStartPass("feed")
    Through(FM, seen)
    CheckRows(FM, r, "a row asked for")
    -- twice before the first one is done
    FM, _, r, seen = Many()
    FM.DatabaseStartPass("scan")
    for _ = 1, 4 do seen.Frame() end
    FM.DatabaseStartPass("feed")
    Through(FM, seen)
    CheckRows(FM, r, "asked for twice")
end)

H.test("database: the rows wait in a fight, also in the middle, and a pass that runs waits for them (FRV-1312)", function()
    local FM, env, r, seen = Many()
    local combat = false
    env.InCombatLockdown = function() return combat end
    FM.DatabaseStartPass("scan")
    for _ = 1, 4 do seen.Frame() end
    combat = true
    for _ = 1, 5 do
        seen.Frame()
        H.eq(seen.reads, 0, "a fight: nothing")
    end
    combat = false
    for _ = 1, 30 do seen.Frame() end
    H.eq(FM.DatabaseProgress() > 0, true, "then the rows, then the pass")
    FM.dataVersion = (FM.dataVersion or 0) + 1
    r.last = { t = env.clock, fp = r.last.fp }
    FM.DatabaseStartPass("feed")
    local before = FM.DatabaseProgress()
    for _ = 1, 4 do seen.Frame() end
    H.eq(FM.DatabaseProgress(), before, "new data: the pass of the old stands still")
    Through(FM, seen)
    H.same({ FM.DatabaseProgress() }, { 210, 210 }, "and is made for the new")
    CheckRows(FM, r, "after a fight")
end)

---------------------------------------------------------------- an item found from outside

H.test("database: an item found from outside: by its link, its item ID or its key", function()
    local FM = Setup()
    H.eq(FM.DatabaseKeyOf("|cff1eff00|Hitem:2592::::::::25:::::|h[Wool Cloth]|h|r"), CLOTH, "a chat link")
    H.eq(FM.DatabaseKeyOf(2592), CLOTH, "an item ID")
    H.eq(FM.DatabaseKeyOf("item:2470:0:0"), CHEST, "an item string")
    H.eq(FM.DatabaseKeyOf("|Hspell:1234|h[Spell]|h"), nil, "a spell link is no item")
    -- the window cannot be made in the tests: what it would show
    FM.DatabaseFind("|cff1eff00|Hitem:2592::::::::25:::::|h[Wool Cloth]|h|r")
    H.same({ FM.TableFound() }, { CLOTH, "Wool Cloth" }, "found: its name in the search box, its row lit")
end)

-- Review round 1 of PR 119: an item hidden by Rarities or Level read as "no prices" when a click outside found it
H.test("database: the item a click outside found is listed whatever Rarities and Level say; no prices only without data", function()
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
