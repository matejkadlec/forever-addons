-- ForeverMarket trade/Calc.lua (FM.VendorFlipRow, FM.FlipTabRows), ui/table/*.lua: the Vendor tab's rows as the Flip tab's
-- Vendor flips (FRV-327).
-- Rules:
--   * a vendor row with units from a vendor pick's demand rules (row.flipMax, FM.VendorFlipSizer) is a Flip row of
--     strategy "Vendor flip": Buy = its units at the vendor's price, never more than the vendor's limited stock; Sells,
--     Profit and Worst by FM.FlipOutcome as for the AH flips; none without units or without Expected
--   * Flip lists the AH flips and the Vendor flips; Exclude vendor flips and Exclude AH flips each leave out one kind,
--     Exclude dip flips the Dips; the place filter (saved under the Vendor tab's key) takes a Vendor flip to the
--     cheapest vendor there and drops one with no vendor there, never an AH flip; the Vendor flips are made once per
--     pass and place
--   * the Buy cell reads "N at <price>" for a Vendor flip, "N up to <price>" for an AH flip; there is no Vendor column
--   * Hide outliers hides a Vendor flip listed at over 10x the vendor price; its profit per 1g is fenced apart from
--     the AH flips' (each kind its own Tukey fences, as each tab had until 1.88; review round 1 of PR 127)
--   * a Vendor flip is bought from its vendor: it is never sent to the sniper (Shift+click, the menu's Snipe), also
--     as a favorite's best use; an AH flip still is (review round 1 of PR 127)
--   * the footer says what of the AH flips and of the Vendor flips is hidden, the Vendor flips' "circulated in the last
--     3 days" note and the place
-- How the rows look and whether the sizes suit the market is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua", "trade/Upgrades.lua", "ui/Upgrades.lua",
    "ui/Chart.lua", H.MARKET_TABLE }

-- The maps of these tests (as places_test.lua): Kalimdor with Teldrassil, Darnassus in it, and Darkshore
local MAPS = {
    [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
    [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
    [947] = { name = "Azeroth", mapType = 1, parentMapID = 946 },
    [1438] = { name = "Teldrassil", mapType = 3, parentMapID = 1414 },
    [1457] = { name = "Darnassus", mapType = 3, parentMapID = 1438 },
    [1439] = { name = "Darkshore", mapType = 3, parentMapID = 1414 },
}
local DARKSHORE = { npc = "Darkshore vendor", mapID = 1439, zone = "Darkshore", unit = 90 }
local DARNASSUS = { npc = "Darnassus vendor", mapID = 1457, zone = "Darnassus", unit = 120, limited = 4 }

local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.maps = MAPS
    FM.PlacesReset()
    return FM, env
end

-- A Vendor tab row as the pass makes it (trade/Calc.lua), sized by the demand rules (flipMax, flipDep, flipCommodity)
local function VendorRow(key, over)
    local row = { key = key, sell = 800, offer = DARKSHORE, offers = { DARKSHORE, DARNASSUS }, vendorUnit = 90,
        profit = 800 * 0.95 - 90, p1g = (800 * 0.95 - 90) / 90 * 10000, minSell = 90 / 0.95, usual = 800,
        flipMax = 20, flipDep = 5, flipCommodity = true, qty = 60, own = 0 }
    for k, v in pairs(over or {}) do row[k] = v end
    return row
end

-- An AH flip of the pass (FM.FlipRule's row, cut down to what the table reads)
local function AHFlip(key, kind)
    return { key = key, kind = kind, strategy = kind == "dip" and "Dip" or "Underpriced", units = 3, top = 500, cost = 1500,
        sell = 900, expected = 600, worst = 100, profit = 600, p1g = 4000, score = 600, chance = 0.75, hours = 0, batch = 3 }
end

local function Keys(rows)
    local keys = {}
    for i, row in ipairs(rows) do keys[i] = row.key .. ":" .. tostring(row.kind) end
    table.sort(keys)
    return keys
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("vendor flips: a vendor row with units is a Flip row, its Buy at most the vendor's limited stock", function()
    local FM = Setup()
    local row = FM.VendorFlipRow(VendorRow("500"))
    H.same({ row.kind, row.strategy, row.vendorFlip, row.units, row.top, row.cost }, { "vendor", "Vendor flip", true, 20, 90, 1800 },
        "20 at the vendor's 90c")
    local expected = FM.FlipOutcome({ kind = "vendor", sell = 800, batch = 20 }, true, 5, 20, 1800)
    H.same({ row.expected, row.profit, row.unitProfit }, { expected, expected, 800 * 0.95 - 90 },
        "Profit by FM.FlipOutcome, the per unit kept")
    H.eq(row.expected > 0, true, "it earns")
    local limited = FM.VendorFlipRow(VendorRow("501", { offer = DARNASSUS, vendorUnit = 120 }))
    H.eq(limited.units, 4, "never more than the vendor's limited stock")
    local unsized = VendorRow("502", { flipWhy = "too few buyers" })
    unsized.flipMax = nil
    H.eq(FM.VendorFlipRow(unsized), nil, "no units (the demand rules found none): no row")
    H.eq(FM.VendorFlipRow(VendorRow("503", { flipMax = 0.6 })), nil, "under one unit: no row")
    H.eq(FM.VendorFlipRow(VendorRow("504", { sell = 95, vendorUnit = 90 })), nil, "no Expected: no row")
end)

H.test("vendor flips: Flip lists both kinds, each Exclude leaves one out, the place filter only touches Vendor flips", function()
    local FM = Setup()
    local trade = { flips = { AHFlip("900", "under"), AHFlip("901", "dip") }, vendor = { VendorRow("500"), VendorRow("501") } }
    H.same(Keys(FM.FlipTabRows(trade)), { "500:vendor", "501:vendor", "900:under", "901:dip" }, "both kinds")
    H.same(Keys(FM.FlipTabRows(trade, { noVendor = true })), { "900:under", "901:dip" }, "Exclude vendor flips")
    H.same(Keys(FM.FlipTabRows(trade, { noFlip = true })), { "500:vendor", "501:vendor" }, "Exclude AH flips")
    local darnassus = FM.PlaceResolve({ c = 1414, z = 1457 })
    local there = FM.FlipTabRows(trade, { place = darnassus })
    H.same(Keys(there), { "500:vendor", "501:vendor", "900:under", "901:dip" }, "a place keeps the AH flips")
    for _, row in ipairs(there) do
        if row.kind == "vendor" then
            H.same({ row.offer, row.vendorUnit, row.units }, { DARNASSUS, 120, 4 }, row.key .. ": at the vendor there, its stock")
        end
    end
    H.same(Keys(FM.FlipTabRows(trade, { place = FM.PlaceResolve({ c = 1415 }) })), { "900:under", "901:dip" },
        "no vendor there: no Vendor flip")
    local again = FM.FlipTabRows(trade, { place = darnassus })
    H.eq(again[#again], there[#there], "made once per pass and place")
    trade.vendor = { VendorRow("505") }
    H.same(Keys(FM.FlipTabRows(trade, { noFlip = true })), { "505:vendor" }, "a new pass: made again")
end)

H.test("vendor flips: the Flip tab's filters, place, Buy cell, outlier rule and footer", function()
    local FM = Setup()
    FM.IsExcluded = function() return false end -- trade/Sources.lua's, not loaded here
    FM.trade = { flips = { AHFlip("900", "under"), AHFlip("901", "dip") },
        vendor = { VendorRow("500"), VendorRow("501", { sell = 20000, profit = 20000 * 0.95 - 90 }) } }
    local tab
    for _, t in ipairs(FM.TableTabs) do
        if t.id == "flips" then tab = t end
    end
    local titles = {}
    for i, col in ipairs(tab.columns) do titles[i] = col.title end
    H.eq(table.concat(titles, ","):find("Vendor", 1, true), nil, "no Vendor column")
    -- the defaults: Exclude dip flips on, Hide outliers on (the vendor item listed at over 10x its price goes)
    H.same(Keys(FM.TableRowsOf("flips", "")), { "500:vendor", "900:under" }, "the Dip and the outlier hidden")
    FM.GetSettings().tableNoOutliers = false
    H.same(Keys(FM.TableRowsOf("flips", "")), { "500:vendor", "501:vendor", "900:under" }, "Hide outliers off: the outlier too")
    local f = FM.FilterSet("flips")
    f.noVendor = true
    H.same(Keys(FM.TableRowsOf("flips", "")), { "900:under" }, "Exclude vendor flips")
    H.eq(Plain(FM.TableFooterText(1, "flips")):find("vendor flips hidden", 1, true) ~= nil, true, "the footer says so")
    f.noVendor, f.noFlip = false, true
    H.same(Keys(FM.TableRowsOf("flips", "")), { "500:vendor", "501:vendor" }, "Exclude AH flips")
    local footer = Plain(FM.TableFooterText(2, "flips"))
    H.eq(footer:find("AH flips hidden", 1, true) ~= nil, true, "the footer: AH flips hidden")
    H.eq(footer:find("circulated", 1, true), nil, "what the Vendor flips are is the tab's tooltip, not the footer (FRV-27)")
    FM.SetPlace("flips", 1414, 1457)
    H.same(FM.GetSettings().tablePlace.vendor, { c = 1414, z = 1457 }, "Flip's place saved under the Vendor tab's key")
    local rows = FM.TableRowsOf("flips", "")
    H.same({ rows[1].offer, rows[1].units }, { DARNASSUS, 4 }, "the Vendor flips at the vendor there")
    H.eq(Plain(FM.TableFooterText(2, "flips")):find("vendors in Darnassus", 1, true) ~= nil, true, "the footer names it")
    local buy
    for _, col in ipairs(tab.columns) do
        if col.title == "Buy" then buy = col end
    end
    H.eq(Plain(buy.text(rows[1])):find("4 at ", 1, true) == 1, true, "a Vendor flip: N at the vendor's price")
    H.eq(Plain(buy.text(AHFlip("900", "under"))):find("3 up to ", 1, true) == 1, true, "an AH flip: N up to its dearest unit")
end)

-- FRV-559: Min. Flip profit (Settings > Marketplace > Rows) always applies, to the AH and the Vendor flips: a % of what
-- one item costs and / or an amount per item; neither checked, no minimum. Every flip the tab finds earns its own floor
-- already (FLIP.MIN_PROFIT, VENDOR_MIN_PROFIT), so these flips earn well over it
H.test("flip: Min. Flip profit hides the AH and Vendor flips under it, the footer names it", function()
    local FM, env = Setup()
    FM.IsExcluded = function() return false end
    FM.trade = { flips = { AHFlip("900", "under") }, vendor = { VendorRow("500") } }
    FM.GetSettings().tableNoOutliers = false
    local s = FM.GetSettings()
    -- the AH flip: 3 units for 15s, 6s profit, 2s per item on 5s; the Vendor flip: its Expected per unit on 90c
    local rows = FM.TableRowsOf("flips", "")
    H.same(Keys(rows), { "500:vendor", "900:under" }, "the default 10%: both")
    local vendorPer
    for _, row in ipairs(rows) do
        if row.kind == "vendor" then vendorPer = math.floor(row.profit / row.units) end
    end
    H.eq(vendorPer > 200, true, "the Vendor flip earns more per item than the AH flip: " .. vendorPer)
    local footer = Plain(FM.TableFooterText(2, "flips"))
    H.eq(footer:find("min. profit per item 10%", 1, true) ~= nil, true, "the footer names it: " .. footer)
    s.tableMinFlipPct = 40
    H.same(Keys(FM.TableRowsOf("flips", "")), { "500:vendor", "900:under" }, "40% of 5s = 2s: earned")
    s.tableMinFlipPct = 41
    H.same(Keys(FM.TableRowsOf("flips", "")), { "500:vendor" }, "41%: the AH flip under it")
    s.tableMinFlipPctOn, s.tableMinFlipAmountOn, s.tableMinFlipAmount = false, true, vendorPer + 1
    H.same(Keys(FM.TableRowsOf("flips", "")), {}, "1c over the Vendor flip's profit per item: neither")
    H.eq(FM.TableEmptyText("flips"), "Everything here is hidden by your filters: Min. Flip profit (Settings).", "named")
    s.tableMinFlipAmount = vendorPer
    H.same(Keys(FM.TableRowsOf("flips", "")), { "500:vendor" }, "its profit per item: the Vendor flip")
    s.tableMinFlipAmountOn = false
    H.same(Keys(FM.TableRowsOf("flips", "")), { "500:vendor", "900:under" }, "neither box checked: no minimum")
    footer = Plain(FM.TableFooterText(2, "flips"))
    H.eq(footer:find("min. profit", 1, true), nil, "the footer names none")
end)

H.test("vendor flips: never sent to the sniper, also as a favorite's best use; an AH flip still is", function()
    local FM = Setup()
    FM.SnipeKind = function() return "commodity" end
    local vendor = FM.VendorFlipRow(VendorRow("500"))
    local ah = AHFlip("900", "under")
    FM.TableSelectTab("flips")
    H.eq(FM.TableSnipeTargets(vendor), nil, "a Vendor flip: nothing to snipe")
    local list = FM.TableSnipeTargets(ah)
    H.same({ list[1].key, list[1].price, list[1].units }, { "900", 505, 3 },
        "an AH flip: its units up to its price, with Flip's price threshold (FRV-558: the Global section's 1% by default)")
    FM.TableSelectTab("favs")
    H.eq(FM.TableSnipeTargets({ key = "500", src = vendor, use = "flips" }), nil, "a favorite whose best use is a Vendor flip")
    H.eq(FM.TableSnipeTargets({ key = "900", src = ah, use = "flips" })[1].key, "900", "a favorite whose best use is an AH flip")
end)

H.test("vendor flips: Hide outliers fences their profit per 1g apart from the AH flips'", function()
    local FM = Setup()
    FM.IsExcluded = function() return false end -- trade/Sources.lua's, not loaded here
    local flips = {}
    for i = 1, 8 do flips[i] = AHFlip(tostring(900 + i), "under") end -- p1g 4000 each
    FM.trade = { flips = flips, vendor = { VendorRow("500"), VendorRow("501") } }
    local vendor = FM.VendorFlipRow(VendorRow("500"))
    H.eq(vendor.p1g ~= 4000, true, "the fixture: a Vendor flip's profit per 1g is not the AH flips'")
    local keys = Keys(FM.TableRowsOf("flips", ""))
    H.eq(#keys, 10, "every row stays: the AH flips' fences (no spread) never hide a Vendor flip")
    H.eq(keys[1], "500:vendor", "the Vendor flips among them")
end)
