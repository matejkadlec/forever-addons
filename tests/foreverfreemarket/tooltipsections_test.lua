-- ForeverFreeMarket Settings > Tooltips (FRV-546): the row tooltips' sections and their switches (ui/RowTips.lua
-- FM.ROW_TIP_TABS, FM.RowTipView, the writer; ui/table/Tooltips.lua RowViews, ShowRowTooltip, RowLines).
-- Rules:
--   * one registry per tab, in the tooltip's order: 40 sections with an id, a label, a default and a tip; Market and
--     Room on the AH off on Picks, Market off on Craft and Items, Backtest off on Flip, every other section on; Upgrades
--     and Buy have none and follow only "Enable row tooltips"
--   * a missing saved switch reads the default; a click saves only what differs from the default
--   * a section that is off writes no line: its heading and the blank line before it go too; the lines outside a
--     section (the name, the recipe under it, You have, Also on) stay while one section of the tab is on
--   * every section of the tab off: no hover tooltip, no hints; a sticky window that would be empty shows every section
--   * "Enable row tooltips" off: no hover tooltip on any tab; a sticky window still opens; the switches keep their choice
--   * a row of the Watchlist, Favorites and Ignored lists follows its best use's tab (an item in no tab: Items' switches,
--     its note alone), the Watchlist's watch its own switch
--   * Extended Materials off: no grey note under a material line, but the red notes and the ones that explain the
--     dearer way stay; Extended Result off: Cost, After the 5% AH cut, Profit (and the estimates' note) only
--   * FRV-948: a tooltip ends in one line, "Hold Shift to show details"; while Shift is held the click hints stand in its
--     place, also with "Show full tooltip while holding Shift" off; a sticky window has neither
--   * Click hints off: neither the line nor the hints, and no blank line before them; Shift held shows the hints only
--     with "Show full tooltip while holding Shift" on
--   * FRV-553, the full tooltip: one view (FM.RowTipView's full) with every section, both Extended parts and the hints
--     on. Shift held on a row with "Show full tooltip while holding Shift" on shows it, also with "Enable row tooltips"
--     off or every section of the tab off; pressing or releasing Shift draws the tooltip again, once; with the checkbox
--     off Shift changes nothing (Upgrades still draws again, for the worn item).
--     While Shift is held the sticky hint is the full one's. A sticky window's lines
--     with full are the same full tooltip. The checkbox is clickable while some switch shortens a row tooltip
--   * FRV-551, no line a column shows: a Farm row's Confidence line only for a guess (yours or rates is the Conf. column's),
--     on the Flip tab a flip's Confidence line only with what lowers it (FRV-1025), never Buy, Gold needed, Expected
--     profit or Worst case; a flip on Favorites, Ignored or the Watchlist keeps them all (no column of a list shows
--     them; review round 1 of PR 217). The Watchlist keeps the Best use note (it has no Best use column), Favorites
--     and Ignored do not
--   * the Shift redraw only while the row itself is under the pointer (IsMouseMotionFocus): over the row's Amount input,
--     an icon of it or a window over it, nothing is drawn (review round 1 of PR 217)

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE, "ui/RowTips.lua" }

local function Uncolored(text)
    return (tostring(text):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.IsExcluded = function() return false end -- trade/sources/Items.lua's, not loaded here
    FM.TipTextWidth = function(text) return #Uncolored(text) * 7 end
    local r = FM.R()
    r.names["800"], r.names["910"], r.names["911"], r.names["912"] = "Thick Armor Kit", "Cured Thick Hide", "Thick Hide", "Salt"
    r.names["913"], r.names["914"] = "Heavy Leather", "Medium Leather"
    return FM, env
end

-- A craft of Thick Armor Kit (as tests/foreverfreemarket/rowtips_test.lua's): Cured Thick Hide crafted (17s 66c on the AH),
-- Heavy Leather bought (crafting it from Medium Leather costs more), Salt at a vendor
local function CraftRow()
    return { key = "800", craft = { makes = 1, prof = "lw", recipe = "Thick Armor Kit", profName = "Leatherworking", learned = true },
        learned = true, sell = 50000, sellSrc = "ah", sellMin = 48000, sellMax = 52000, avgN = 6, cost = 4000, net = 47500,
        profit = 43500, p1g = 10.9, qty = 30, own = 2, sold12 = 12, sold3d = 10, minSell = 4300, mainKey = "910", maxMat = 9000,
        parts = {
            { key = "910", n = 2, unit = 1477, src = "craft", makes = 1, buy = { unit = 1766, src = "ah", now = 1700, refHours = 8 },
                parts = { { key = "911", n = 1, unit = 1342, src = "ah" }, { key = "912", n = 3, unit = 45, src = "vendor" } } },
            { key = "913", n = 1, unit = 500, src = "ah", short = true, craftAlt = { unit = 700, src = "craft", makes = 2, parts = {
                { key = "914", n = 1, unit = 700, src = "ah" } } } },
        } }
end

-- The headings of recorded lines in order
local function Headers(lines)
    local out = {}
    for _, line in ipairs(lines) do
        if (line.text or ""):find("^|cFFFFD100") then out[#out + 1] = Uncolored(line.text) end
    end
    return out
end

local function Texts(lines)
    local out = {}
    for i, line in ipairs(lines) do out[i] = Uncolored(line.text or "") end
    return out
end

local function Has(lines, start)
    for _, line in ipairs(lines) do
        if Uncolored(line.text or ""):find(start, 1, true) then return true end
    end
    return false
end

-- No blank line right before another blank line or at the end: a dropped section leaves no gap
local function NoDoubleBlank(lines, what)
    for i, line in ipairs(lines) do
        if line.text == " " then
            H.eq(lines[i + 1] ~= nil and lines[i + 1].text ~= " ", true, what .. ": no blank line left alone at " .. i)
        end
    end
end

-- A GameTooltip that records its lines; Shown: whether :Show() came
local function HoverTip(env)
    local tip = { lines = {}, shown = false }
    env.GameTooltip = setmetatable(tip, { __index = function(_, key)
        if key == "AddLine" then return function(self, text) self.lines[#self.lines + 1] = { text = text } end end
        if key == "Show" then return function(self) self.shown = true end end
        return function() end
    end })
    return tip
end

-- The hover tooltip of a row of a tab
local function Hover(FM, env, tabId, row)
    local tip = HoverTip(env)
    FM.TableUI.view.tab = tabId
    FM.TableUI.ShowRowTooltip({ row = row })
    return tip
end

H.test("tooltip sections: 40 sections in each tab's order, their defaults, a tip each; Upgrades and Buy have none", function()
    local FM = Load()
    local ids, off, n = {}, {}, 0
    for _, t in ipairs(FM.ROW_TIP_TABS) do
        local list = {}
        for _, s in ipairs(t.sections or {}) do
            n = n + 1
            list[#list + 1] = s.id
            if not s.default then off[#off + 1] = t.id .. "." .. s.id end
            H.eq(type(s.tip) == "string" and #s.tip > 20 and type(s.label) == "string", true, t.id .. "." .. s.id .. ": a label and a tip")
        end
        ids[#ids + 1] = t.id .. ":" .. table.concat(list, ",")
    end
    H.eq(n, 41, "41 checkboxes")
    H.same(ids, { "picks:steps,listing,wait,learn,materials,result,sell,market,room,conf,sniped",
        "latest:learn,materials,result,sell,market,picks", "flips:flip,sell,why,backtest,market,picks", "buy:", "sell:market,listing",
        "auctions:market,money,cancel", "learn:learn,materials,result,sell,market,week,picks", "farm:kill,hour,luck", "upgrades:",
        "database:item,market", "watch:watch" }, "the tabs in the strip's order, the sections in the tooltip's")
    H.same(off, { "picks.market", "picks.room", "latest.market", "flips.backtest", "database.market" }, "off by default")
    local view = FM.RowTipView("picks")
    H.same({ view.on.market, view.on.room, view.on.materials, view.any, view.materialNotes, view.resultMore, view.hints },
        { false, false, true, true, true, false, true }, "the defaults read with nothing saved")
    H.same({ FM.RowTipView("upgrades").any, FM.RowTipView("buy").any }, { true, true }, "no sections: the master alone")
    H.same({ FM.DEFAULTS.rowTips, FM.DEFAULTS.rowTipMaterialNotes, FM.DEFAULTS.rowTipResultMore, FM.DEFAULTS.rowTipHints },
        { true, true, false, true }, "the saved defaults")
    local full = FM.RowTipView("picks", true)
    H.same({ full.on.market, full.on.room, full.resultMore }, { true, true, true }, "full: everything on")
end)

H.test("tooltip sections: a click saves only what differs from the default", function()
    local FM = Load()
    FM.SetRowTipSection("picks", "materials", false)
    FM.SetRowTipSection("picks", "market", true)
    H.same(FM.GetSettings().rowTipSections, { picks = { materials = false, market = true } }, "two changes saved")
    H.same({ FM.RowTipSectionOn("picks", "materials"), FM.RowTipSectionOn("picks", "market") }, { false, true }, "and read")
    FM.SetRowTipSection("picks", "materials", true)
    FM.SetRowTipSection("picks", "market", false)
    H.same(FM.GetSettings().rowTipSections, {}, "back at the defaults: nothing saved")
    FM.SetRowTipSection("picks", "nosuch", false)
    H.same({ FM.GetSettings().rowTipSections, FM.RowTipSectionOn("picks", "nosuch") }, { {}, false }, "an unknown section: nothing")
    H.same(FM.DEFAULTS.rowTipSections, {}, "the default's own table is never changed")
end)

H.test("tooltip sections: a section off drops its heading, its lines and the blank line before; Craft's defaults", function()
    local FM, env = Load()
    local row = CraftRow()
    row.craft.makes = 2 -- a recipe line under the name (FRV-547: only when it says more than the name)
    FM.trade = { crafts = { row } }
    local lines = FM.StickyContent("latest", "800")
    H.same(Headers(lines), { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell" },
        "the defaults: Market hidden on Craft")
    H.eq(Has(lines, "Thick Armor Kit, Leatherworking, makes 2"), true, "the recipe under the name stays")
    NoDoubleBlank(lines, "defaults")
    FM.SetRowTipSection("latest", "materials", false)
    lines = FM.StickyContent("latest", "800")
    H.same(Headers(lines), { "Result per craft", "Sell" }, "Materials off")
    H.eq(Has(lines, "Cured Thick Hide"), false, "none of its lines")
    H.eq(lines[1].text ~= " " and Texts(lines)[2], "Thick Armor Kit, Leatherworking, makes 2", "the name, the recipe under it")
    H.eq(Texts(lines)[3]:find("Can be crafted by Tester", 1, true) ~= nil, true, "who crafts it (FRV-622): " .. Texts(lines)[3])
    H.eq(lines[4].text, " ", "one blank line before Result per craft")
    NoDoubleBlank(lines, "Materials off")
    -- the hover tooltip: the same lines, then the hints
    local tip = Hover(FM, env, "latest", row)
    H.same(Headers(tip.lines), { "Result per craft", "Sell" }, "the hover tooltip follows the same switches")
    H.eq(tip.shown, true, "shown")
    H.eq(Has(tip.lines, "Hold Shift to show details"), true, "with its line about Shift")
    -- another tab is unchanged
    H.eq(FM.RowTipSectionOn("learn", "materials"), true, "Learn's Materials stays on")
end)

H.test("tooltip sections: every section off, no hover tooltip and no hints; a sticky window then shows them all", function()
    local FM, env = Load()
    local row = CraftRow()
    FM.trade = { crafts = { row } }
    for _, id in ipairs({ "learn", "materials", "result", "sell", "picks" }) do FM.SetRowTipSection("latest", id, false) end
    local tip = Hover(FM, env, "latest", row)
    H.same({ #tip.lines, tip.shown }, { 0, false }, "no tooltip at all: no name, no hints")
    H.same(Headers(FM.StickyContent("latest", "800")), { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell", "Market" },
        "a sticky window that would be empty shows every section")
end)

H.test("tooltip sections: Enable row tooltips off hides every row tooltip, a sticky window still opens, choices kept", function()
    local FM, env = Load()
    local row = CraftRow()
    FM.trade = { crafts = { row } }
    FM.SetRowTipSection("latest", "materials", false)
    FM.GetSettings().rowTips = false
    for _, tabId in ipairs({ "latest", "learn", "upgrades", "database" }) do
        local tip = Hover(FM, env, tabId, row)
        H.same({ #tip.lines, tip.shown }, { 0, false }, tabId .. ": no tooltip")
    end
    H.same(Headers(FM.StickyContent("latest", "800")), { "Result per craft", "Sell" }, "a sticky window: its switches")
    FM.GetSettings().rowTips = true
    H.same(Headers(Hover(FM, env, "latest", row).lines), { "Result per craft", "Sell" }, "on again: the choice as it was")
end)

-- review round 1 of PR 216: the Gear view of Favorites and Ignored is a list with the Upgrades tab's tooltip, so it
-- follows the master alone, never the Items tab's switches
H.test("tooltip sections: Favorites' and Ignored's Gear views follow the master alone, as Upgrades", function()
    local FM, env = Load()
    local shown = 0
    FM.UpgradeRowTooltip, FM.UpgradePctText = function() shown = shown + 1 end, function() return "21%" end
    FM.SetRowTipSection("database", "item", false)
    FM.SetRowTipSection("database", "market", false)
    local gear = { key = "900", sell = 5000 }
    for _, tabId in ipairs({ "favsGear", "ignoredGear" }) do
        Hover(FM, env, tabId, gear)
    end
    H.eq(shown, 2, "both show the gear tooltip with every Items section off")
    FM.GetSettings().rowTips = false
    Hover(FM, env, "favsGear", gear)
    H.eq(shown, 2, "Enable row tooltips off: none")
end)

H.test("tooltip sections: a favorite or a watch follows its best use's tab, an item in no tab only says so", function()
    local FM, env = Load()
    local craft = CraftRow()
    local fav = { key = "800", use = "latest", src = craft }
    -- the defaults: Craft's Market off, Materials on
    local tip = Hover(FM, env, "favs", fav)
    H.same(Headers(tip.lines), { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell" }, "a favorite: Craft's switches")
    FM.SetRowTipSection("latest", "materials", false)
    FM.SetRowTipSection("latest", "market", true)
    tip = Hover(FM, env, "favs", fav)
    H.same(Headers(tip.lines), { "Result per craft", "Sell", "Market" }, "Craft's changed switches")
    H.eq(Has(tip.lines, "Best use"), false, "no Best use note: the Best use column shows it (FRV-551)")
    -- an item in no tab: the note alone, its columns show its price and what is listed (FRV-551)
    local none = { key = "800", sell = 900, qty = 3 }
    tip = Hover(FM, env, "favs", none)
    H.same({ Headers(tip.lines), Has(tip.lines, "In no tab right now") }, { {}, true }, "no tab: the note")
    FM.SetRowTipSection("database", "market", true)
    tip = Hover(FM, env, "favs", none)
    H.same({ Headers(tip.lines), Has(tip.lines, "Cheapest now") }, { {}, false }, "no Market lines with Items' Market on either")
    -- every section of its best use's tab off: no tooltip for the favorite
    for _, id in ipairs({ "learn", "result", "sell", "market", "picks" }) do FM.SetRowTipSection("latest", id, false) end
    H.same(#Hover(FM, env, "favs", fav).lines, 0, "every section of Craft off: no tooltip")
    -- a watch: its own section, then the row by its best use's switches; it shows while the watch's section is on
    FM.WatchTooltipLines = function(_, Header, Line)
        Header("Price watch")
        Line("Watch", "Drops to 1g")
    end
    local watch = { key = "800", use = "latest", src = craft, watch = {} }
    tip = Hover(FM, env, "watch", watch)
    H.same(Headers(tip.lines), { "Price watch" }, "the watch shows, the Craft sections off")
    FM.SetRowTipSection("watch", "watch", false)
    H.same(#Hover(FM, env, "watch", watch).lines, 0, "the watch off too: no tooltip")
    FM.SetRowTipSection("latest", "sell", true)
    H.same(Headers(Hover(FM, env, "watch", watch).lines), { "Sell" }, "the watch off, Craft's Sell on")
end)

H.test("tooltip sections: Extended Materials off keeps the red notes and the ones that explain the dearer way", function()
    local FM = Load()
    local row = CraftRow()
    local function Notes(materialNotes)
        local rec = { lines = {} }
        function rec:AddLine(text) self.lines[#self.lines + 1] = { text = text } end
        local view = FM.RowTipView("latest")
        view.materialNotes = materialNotes
        FM.TipMaterials(FM.RowTipWriter(rec, view), row)
        local out = {}
        for _, line in ipairs(rec.lines) do
            local text = Uncolored(line.text)
            -- the notes: every line under the heading that is no material line ("2x Cured Thick Hide ...")
            if not text:find("^%s*[%d%.]+x ") and not text:find("^Materials per craft") and text ~= " " then
                out[#out + 1] = (text:gsub("^%s+", ""))
            end
        end
        return out
    end
    local on = Notes(true)
    H.same(on, { "8h average; now " .. Uncolored(FM.MoneyShort(1700)), "crafted: buying 20% dearer",
        "too few listed for a batch" }, "on: the reference price, how much dearer buying is, the red note")
    H.same(Notes(false), { "too few listed for a batch" }, "off: only the red note")
    -- a material crafted because too few are listed: that note explains the dearer way and stays
    row.parts[1].buy.short = true
    local off = Notes(false)
    H.same(off, { "crafted: too few on the AH for a batch", "too few listed for a batch" }, "off: the reason stays")
    -- a pick: the plan's notes that explain why it buys stay, "bought: crafting costs ..." goes
    local function PlanTexts(mats)
        local rec = { lines = {} }
        function rec:AddLine(text) self.lines[#self.lines + 1] = { text = text } end
        local view = FM.RowTipView("picks")
        view.materialNotes = false
        FM.TipMaterials(FM.RowTipWriter(rec, view), row, { key = "800", row = row, matRuns = 5, mats = mats })
        return table.concat(Texts(rec.lines), " | ")
    end
    local texts = PlanTexts({ ["910"] = { ah = 10, top = 1766, buyWhy = { missing = "911" } },
        ["913"] = { ah = 5, top = 500, noCraft = "recipe not learned" } })
    H.eq(texts:find("bought: no Thick Hide left to craft it", 1, true) ~= nil, true, "off: no units left to craft it stays")
    H.eq(texts:find("bought: recipe not learned", 1, true) ~= nil, true, "off: recipe not learned stays")
    H.eq(texts:find("average of the cheapest", 1, true), nil, "off: no reference price note")
    texts = PlanTexts({ ["910"] = { ah = 10, top = 1766, buyWhy = { at = 1477, vs = 1766 } }, ["913"] = { ah = 5, top = 500 } })
    H.eq(texts:find("bought: crafting costs", 1, true), nil, "off: no \"bought: crafting costs\"")
end)

H.test("tooltip sections: Learn's Last 7 days shows the weighted week, or that there are too few days (FRV-746)", function()
    local FM, env = Load()
    for _, id in ipairs({ "learn", "materials", "result", "sell", "market", "picks" }) do FM.SetRowTipSection("learn", id, false) end
    local row = CraftRow()
    row.learned, row.craft.learned = false, false
    local function Block()
        local out, on = {}, false
        for _, text in ipairs(Texts(Hover(FM, env, "learn", row).lines)) do
            if text == "Last 7 days" then on = true elseif text == " " then on = false elseif on then out[#out + 1] = text end
        end
        return out
    end
    H.same(Block(), { "Not enough price history yet (3 days of the product and every AH material)." }, "no week: no numbers")
    local days = {}
    for i = 1, 7 do days[i] = { profit = i == 1 and -5 or 5 } end
    row.week = { sell = 1064400, cost = 910500, profit = 100700, share = 0.9, days = 7, perDay = days }
    row.sell7, row.cost7, row.profit7, row.p1g7 = 1064400, 910500, 100700, 1106
    local block = Block()
    H.same({ block[1], block[2], block[3] }, { "Sells for:  106g 44s  few sales: at the listed price", "Materials:  91g 05s", "Profit:  +10g 07s" }, "Sell, Cost, Profit")
    H.same({ block[4]:match("^PPG:"), block[5], #block }, { "PPG:", "In profit on 6 of 7 days (weighted 90%)", 5 }, "PPG and the days")
    -- by what buyers paid (FRV-1291)
    row.week.paid, row.week.sold, row.week.listed = true, 23, 1158900
    block = Block()
    H.same({ block[1], block[2], block[3], #block }, { "Buyers paid:  106g 44s  (23 sold, 3.3 a day)", "Listed from:  115g 89s",
        "Materials:  91g 05s", 6 }, "what buyers paid, how many they took, and the listings")
    row.week.sold = 1400
    H.eq(Block()[1], "Buyers paid:  106g 44s  (1,400 sold, 200 a day)", "a day's sales from 10 up without a decimal")
end)

H.test("tooltip sections: Extended Result off shows Cost, After the 5% AH cut, Profit and PPD; on the rest too", function()
    local FM = Load()
    local row = CraftRow()
    local function Labels(resultMore)
        local rec = { lines = {} }
        function rec:AddLine(text) self.lines[#self.lines + 1] = { text = text } end
        local view = FM.RowTipView("latest")
        view.resultMore = resultMore
        FM.TipResult(FM.RowTipWriter(rec, view), row)
        local out = {}
        for _, text in ipairs(Texts(rec.lines)) do
            local label = text:match("^([^:]+):")
            if label then out[#out + 1] = label end
        end
        return out
    end
    H.same(Labels(false), { "Cost", "After the 5% AH cut", "Profit", "PPD" }, "off (the default); PPD in both (FRV-1144)")
    H.same(Labels(true), { "Cost", "After the 5% AH cut", "Profit", "PPG", "PPD", "Max Cured Thick Hide", "Min. price" },
        "on: the lines of before")
    -- a tip that is no writer (the item tooltip, a test's recorder): everything, as before
    local rec = { lines = {} }
    function rec:AddLine(text) self.lines[#self.lines + 1] = { text = text } end
    FM.TipResult(rec, row)
    H.eq(Has(rec.lines, "PPG:"), true, "no writer: the extended lines")
end)

H.test("tooltip sections: Click hints off, no hint line and no blank line before them", function()
    local FM, env = Load()
    local row = CraftRow()
    FM.trade = { crafts = { row } }
    local with = Hover(FM, env, "latest", row)
    FM.GetSettings().rowTipHints = false
    local without = Hover(FM, env, "latest", row)
    H.eq(Has(with.lines, "Hold Shift to show details"), true, "on: the line about Shift")
    H.eq(Has(without.lines, "Hold Shift") or Has(without.lines, "RMB"), false, "off: none")
    H.eq(#with.lines - #without.lines, 2, "the line and the blank line before it gone")
    H.eq(without.lines[#without.lines].text ~= " ", true, "no blank line left at the bottom")
end)

H.test("tooltip sections: a pick's headings carry their section, its shared sections set theirs", function()
    local FM, env = Load()
    local row = CraftRow()
    local pick = { key = "800", kind = "craft", rank = 1, score = 1, invest = 1000, row = row, made = 5, matRuns = 5,
        mats = { ["910"] = { craft = 10 }, ["913"] = { ah = 5, top = 500 } }, demand = { perDay = 20 },
        reasons = { { "n", "Not in the plan: test" }, { "s", "recipe" }, { "h", "One listing", "listing" }, { "l", "You hold", "3" },
            { "h", "Why wait", "wait" }, { "l", "Price now", "1g" }, { "s", "materials" }, { "s", "result" }, { "s", "sell" },
            { "s", "market" }, { "l", "Sells", "about 4 of 5 in 8h" }, { "h", "Room on the AH", "room" }, { "n", "A first batch" },
            { "h", "Confidence", "conf" }, { "l", "Confidence", "90%" } } }
    FM.trade = { crafts = { row }, picks = { pick } }
    local lines = FM.StickyContent("picks", "800")
    H.same(Headers(lines), { "One listing", "Why wait", "Materials for 5 crafts", "Result per craft", "Sell", "Confidence" },
        "the defaults: Market (with its Sells) and Room on the AH hidden")
    H.eq(Has(lines, "Not in the plan: test"), true, "a note under the name stays")
    H.eq(Has(lines, "A first batch"), false, "Room's note goes with it")
    FM.SetRowTipSection("picks", "wait", false)
    FM.SetRowTipSection("picks", "conf", false)
    FM.SetRowTipSection("picks", "room", true)
    lines = FM.StickyContent("picks", "800")
    H.same(Headers(lines), { "One listing", "Materials for 5 crafts", "Result per craft", "Sell", "Room on the AH" },
        "Why wait and Confidence off, Room on")
    NoDoubleBlank(lines, "a pick")
    H.eq(Has(lines, "Price now"), false, "Why wait's lines go")
end)

-- FRV-553: Shift held, the full tooltip
local function Shift(env, down)
    env.shiftDown = down
    local tip = HoverTip(env)
    env.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", down and 1 or 0)
    return tip
end

H.test("full tooltip: Shift held shows every section and both Extended parts, released the short one again", function()
    local FM, env = Load()
    env.IsShiftKeyDown = function() return env.shiftDown == true end
    local row = CraftRow()
    FM.trade = { crafts = { row } }
    local tip = Hover(FM, env, "latest", row)
    H.same(Headers(tip.lines), { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell" }, "the defaults: no Market")
    H.same({ Has(tip.lines, "PPG:"), Has(tip.lines, "Hold Shift to show details"), Has(tip.lines, "Ctrl+Alt+") },
        { false, true, false }, "short: no Extended Result, the line about Shift, no click")
    tip = Shift(env, true)
    H.same(Headers(tip.lines), { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell", "Market" },
        "Shift pressed: drawn again with Market")
    H.same({ Has(tip.lines, "PPG:"), Has(tip.lines, "Hold Shift"),
        Has(tip.lines, "Ctrl+Alt+Shift+LMB: make the full tooltip sticky"), tip.shown },
        { true, false, true, true }, "full: Extended Result, the clicks in place of the line about Shift, the full sticky one")
    H.same(Headers(FM.StickyContent("latest", "800", true)), Headers(tip.lines), "a sticky window's full lines are the same")
    tip = Shift(env, false)
    H.same(Headers(tip.lines), { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell" }, "released: short again")
    -- Click hints off: Shift brings them back
    FM.GetSettings().rowTipHints = false
    tip = Shift(env, true)
    H.eq(Has(tip.lines, "RMB for more options"), true, "full: the hints, Click hints off")
end)

H.test("full tooltip: the checkbox off, Shift shows the click hints alone; the master or every section off, Shift alone shows it", function()
    local FM, env = Load()
    env.IsShiftKeyDown = function() return env.shiftDown == true end
    local row = CraftRow()
    FM.trade = { crafts = { row } }
    FM.GetSettings().rowTipShiftFull = false
    Hover(FM, env, "latest", row)
    local tip = Shift(env, true)
    H.same({ tip.shown, Headers(tip.lines), Has(tip.lines, "Hold Shift"), Has(tip.lines, "Ctrl+Alt+LMB: make this tooltip sticky") },
        { true, { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell" }, false, true },
        "Shift held, the checkbox off: the same sections, the clicks in place of the line, the plain sticky one")
    tip = Shift(env, false)
    H.same({ Has(tip.lines, "Hold Shift to show details"), Has(tip.lines, "RMB") }, { true, false }, "released: the line again")
    -- Click hints off too: nothing left for Shift to show
    FM.GetSettings().rowTipHints = false
    tip = Shift(env, true)
    H.same({ #tip.lines, tip.shown }, { 0, false }, "both off: not drawn again")
    tip = Hover(FM, env, "latest", row)
    H.same({ #tip.lines > 0, Has(tip.lines, "Hold Shift"), Has(tip.lines, "RMB") }, { true, false, false }, "both off: no blue line")
    FM.GetSettings().rowTipHints = true
    -- the master off: a tooltip only while Shift is held
    FM.GetSettings().rowTipShiftFull = true
    FM.GetSettings().rowTips = false
    env.shiftDown = false
    H.same(#Hover(FM, env, "latest", row).lines, 0, "the master off: no tooltip")
    tip = Shift(env, true)
    H.same({ tip.shown, Headers(tip.lines)[4] }, { true, "Market" }, "Shift held: the full one")
    tip = Shift(env, false)
    H.same({ #tip.lines, tip.shown }, { 0, false }, "released: none again")
    -- every section of the tab off
    FM.GetSettings().rowTips = true
    for _, id in ipairs({ "learn", "materials", "result", "sell", "picks" }) do FM.SetRowTipSection("latest", id, false) end
    H.same(#Hover(FM, env, "latest", row).lines, 0, "every section off: no tooltip")
    H.eq(#Headers(Shift(env, true).lines), 4, "Shift held: the full one")
end)

H.test("full tooltip: Upgrades draws again once per Shift change, with the checkbox off too", function()
    local FM, env = Load()
    env.IsShiftKeyDown = function() return env.shiftDown == true end
    local shown, withHints = 0, 0
    FM.UpgradePctText, FM.UpgradeHints = function() return "21%" end, function(tip) tip:AddLine("a hint") end
    FM.UpgradeRowTooltip = function(_, _, hints)
        shown = shown + 1
        local before = #env.GameTooltip.lines
        hints()
        if #env.GameTooltip.lines > before then withHints = withHints + 1 end
    end
    local gear = { key = "900", sell = 5000 }
    Hover(FM, env, "upgrades", gear)
    Shift(env, true)
    H.same({ shown, withHints }, { 2, 2 }, "drawn once more")
    FM.GetSettings().rowTipShiftFull = false
    Shift(env, false)
    H.eq(shown, 3, "the checkbox off: drawn again for the worn item")
    -- the master off: Shift held with the checkbox brings the whole tooltip, with its hints
    FM.GetSettings().rowTipShiftFull, FM.GetSettings().rowTips, FM.GetSettings().rowTipHints = true, false, false
    Shift(env, true)
    H.same({ shown, withHints }, { 4, 4 }, "the master and Click hints off: Shift shows it with the hints")
    FM.GetSettings().rowTips = true
    Shift(env, false)
    H.same({ shown, withHints }, { 5, 4 }, "Click hints off, without Shift: none")
end)

H.test("full tooltip: what shortens a tooltip, and the rule that greys the Shift checkbox", function()
    local FM = Load()
    H.eq(FM.RowTipShortened(), true, "the defaults shorten (Market, Room, Backtest, Extended Result off)")
    for _, t in ipairs(FM.ROW_TIP_TABS) do
        for _, sec in ipairs(t.sections or {}) do FM.SetRowTipSection(t.id, sec.id, true) end
    end
    H.eq(FM.RowTipShortened(), true, "every section on, Extended Result off: shortened")
    FM.GetSettings().rowTipResultMore = true
    H.eq(FM.RowTipShortened(), false, "everything on: nothing shortened, the checkbox greyed")
    for _, key in ipairs({ "rowTips", "rowTipMaterialNotes", "rowTipHints" }) do
        FM.GetSettings()[key] = false
        H.eq(FM.RowTipShortened(), true, key .. " off: shortened")
        FM.GetSettings()[key] = true
    end
    FM.SetRowTipSection("watch", "watch", false)
    H.eq(FM.RowTipShortened(), true, "one section off: shortened")
    FM.GetSettings().rowTipResultMore = false
    local full = FM.RowTipView("watch", true)
    H.same({ full.on.watch, full.hints }, { true, true }, "full: everything on")
    full = FM.RowTipView("picks", true)
    H.same({ full.materialNotes, full.resultMore }, { true, true }, "full: both Extended parts")
    H.eq(FM.DEFAULTS.rowTipShiftFull, true, "the checkbox on by default")
end)

-- FRV-948: one line about Shift on every tab, the click hints of the tab in its place while Shift is held
H.test("click hints: one line without Shift on every tab, the whole list with it, none in a sticky window", function()
    local FM, env = Load()
    env.IsShiftKeyDown = function() return env.shiftDown == true end
    FM.WatchTooltipLines, FM.DatabaseTooltipLines = function() end, function() end
    FM.UpgradePctText, FM.UpgradeHints = function() return "21%" end, function(tip) tip:AddLine("LMB: a hint") end
    FM.UpgradeRowTooltip = function(_, _, hints) hints() end
    local craft = CraftRow()
    local pick = { key = "800", kind = "craft", rank = 1, score = 1, invest = 1000, row = craft, made = 5, matRuns = 5, mats = {},
        demand = { perDay = 20 }, reasons = { { "s", "recipe" }, { "h", "One listing", "listing" }, { "l", "You hold", "3" } } }
    FM.trade = { crafts = { craft }, picks = { pick } }
    local rows = { picks = pick, latest = craft, learn = craft, upgrades = { key = "900", sell = 5000 },
        flips = { key = "800", kind = "under", strategy = "Underpriced", units = 5, batch = 6, chance = 0.6, minSell = 6500, sell = 9999,
            usual = 10000, top = 6000, rp = 6000, wall = 10000, buyers = 20, listed = 30, qty = 60, buy = 30000, profit = 5000,
            expected = 4000, worst = -500 },
        farm = { mobName = "Ironhide Devilsaur", minL = 50, maxL = 52, zone = "Un'Goro Crater", x = 50, y = 50, conf = "yours",
            dropSource = "your kills", paceOwn = true, kph = 40, gph = 6000, perKill = 150, coins = 0, items = 0, loot = 0, parts = {} },
        database = { key = "800", sell = 900, qty = 3 }, favs = { key = "800", use = "latest", src = craft },
        ignored = { key = "800", use = "latest", src = craft }, watch = { key = "800", use = "latest", src = craft, watch = {} } }
    -- the lines after the last blank one
    local function Bottom(lines)
        local out = {}
        for _, text in ipairs(Texts(lines)) do
            if text == " " then out = {} else out[#out + 1] = text end
        end
        return out
    end
    for tabId, row in pairs(rows) do
        for _, full in ipairs({ true, false }) do
            FM.GetSettings().rowTipShiftFull = full
            env.shiftDown = false
            local what = tabId .. (full and "" or ", the Shift checkbox off")
            H.same(Bottom(Hover(FM, env, tabId, row).lines), { "Hold Shift to show details" }, what .. ": the line alone")
            local held = Shift(env, true)
            local list = HoverTip(env)
            FM.TableRowHints(row)
            H.eq(#list.lines > 1, true, what .. ": the tab has hints")
            H.same(Bottom(held.lines), Bottom(list.lines), what .. ": Shift pressed, the whole list in its place")
            H.same(Bottom(Shift(env, false).lines), { "Hold Shift to show details" }, what .. ": released")
        end
    end
    for _, down in ipairs({ false, true }) do
        env.shiftDown = down
        for _, full in ipairs({ false, true }) do
            local lines = FM.StickyContent("latest", "800", full)
            H.same({ #lines > 3, Has(lines, "Hold Shift"), Has(lines, "RMB") }, { true, false, false }, "a sticky window: neither")
        end
    end
end)

-- FRV-551: a Farm row (as tests/foreverfreemarket/scarce_test.lua's): the Confidence line only for an estimate
local function FarmRow(conf)
    return { mobName = "Ironhide Devilsaur", minL = 50, maxL = 52, zone = "Un'Goro Crater", x = 50, y = 50, conf = conf,
        dropSource = "your kills", paceOwn = true, kph = 40, gph = 6000, perKill = 150, coins = 0, items = 0, loot = 0,
        parts = {}, skin = 150, skinSource = "your skins", skinKey = "8170",
        skinParts = { { key = "8170", rate = 1.4, value = 100, per = 140 } } }
end

H.test("tooltip sections: a Farm row's Confidence line only for an estimate; no Per kill total or Gold per hour (FRV-551)", function()
    local FM = Load()
    local function Lines(row) return Texts(FM.TableUI.RowLines({ farm = true }, row)) end
    local function Find(lines, start)
        for _, line in ipairs(lines) do if line:find(start, 1, true) then return line end end
    end
    H.eq(Find(Lines(FarmRow("yours")), "Confidence"), nil, "yours: the Conf. column says it")
    local guess = Lines(FarmRow("estimate"))
    H.eq(Find(guess, "Confidence") ~= nil, true, "an estimate keeps its line, it says what is estimated")
    for _, gone in ipairs({ "Per kill:", "Gold per hour", "Drop rates:" }) do
        H.eq(Find(guess, gone), nil, "no " .. gone .. " line")
    end
end)

H.test("tooltip sections: a flip's Confidence line only with what lowers it; no Buy, Gold needed, Expected profit, Worst case (FRV-551)", function()
    local FM = Load()
    local function Flip(kind, units, batch)
        return { key = "800", kind = kind, strategy = kind == "buyout" and "Buy-out" or "Underpriced", units = units,
            batch = batch, chance = 0.6, minSell = 6500, sell = 9999, clear = 9999, usual = 10000, top = 6000, rp = 6000, wall = 10000,
            buyers = 20, listed = 30, qty = 60, buy = 30000, profit = 5000, expected = 4000, worst = -500 }
    end
    local function Lines(row) return Texts(FM.TableUI.RowLines({ flips = true, id = "flips" }, row)) end
    local function Find(lines, start)
        for _, line in ipairs(lines) do if line:find(start, 1, true) then return line end end
    end
    local plain = Lines(Flip("under", 5, 6))
    H.eq(Find(plain, "Confidence:"), nil, "a plain flip: the Conf. column's number")
    local buyout = Lines(Flip("buyout", 9, 3))
    H.eq(Find(buyout, "Confidence:"), nil, "a Buy-out of more than one listing the same (FRV-1025)")
    H.eq(Find(buyout, "Buys:"), "Buys:  every unit of others under " .. Uncolored(FM.FormatMoney(9999)), "what a Buy-out buys")
    FM.ConfidenceWhy = function(line, chance) return line.low and chance == 0.32 and "few buyers for the units" or nil end
    local low = Flip("under", 5, 6)
    low.chance, low.line = 0.32, { low = true }
    H.eq(Find(Lines(low), "Confidence:"), "Confidence:  32%  few buyers for the units", "with what lowers it the most")
    for _, gone in ipairs({ "Buy:", "Gold needed", "Expected profit", "Worst case" }) do
        H.eq(Find(plain, gone) or Find(buyout, gone), nil, "no " .. gone .. " line")
    end
    H.eq(Find(plain, "Usual price:"), "Usual price:  1g 00s", "Usual price: the price alone, no parts")
    H.eq(Find(plain, "Cheap listings go fast: a click searches the AH.") ~= nil, true, "the short orange note")
end)

-- review round 1 of PR 217: a flip on a list keeps what the Flip tab's columns show and the list's do not
H.test("tooltip sections: a flip on Favorites, Ignored or the Watchlist keeps Buy, Gold needed, Confidence, Expected, Worst", function()
    local FM, env = Load()
    local function Flip(kind)
        return { key = "800", kind = kind, strategy = kind == "vendor" and "Vendor flip" or "Underpriced", units = 5,
            batch = 6, chance = 0.6, minSell = 6500, sell = 9999, usual = 10000, top = 6000, rp = 6000, wall = 10000,
            buyers = 20, listed = 30, qty = 60, cost = 30000, expected = 4000, worst = -500, unitProfit = 800,
            offer = { where = "Stormwind", price = 6000 } }
    end
    local function Find(lines, start)
        for _, line in ipairs(lines) do if Uncolored(line.text or ""):find(start, 1, true) then return true end end
        return false
    end
    for _, kind in ipairs({ "under", "vendor" }) do
        local flip = Flip(kind)
        local onTab = Hover(FM, env, "flips", flip).lines
        for _, tabId in ipairs({ "favs", "ignored", "watch" }) do
            local lines = Hover(FM, env, tabId, { key = "800", use = "flips", src = flip }).lines
            for _, label in ipairs({ "Buy:", "Gold needed:", "Confidence:", "Expected profit:", "Worst case:" }) do
                H.same({ Find(lines, label), Find(onTab, label) }, { true, false },
                    kind .. " on " .. tabId .. ": " .. label .. " on the list, not on the Flip tab")
            end
        end
    end
end)

H.test("tooltip sections: the Watchlist keeps the Best use note; an item in no tab has its own (review round 1 of PR 217)", function()
    local FM, env = Load()
    FM.WatchTooltipLines = function() end
    local craft = CraftRow()
    H.eq(Has(Hover(FM, env, "watch", { key = "800", use = "latest", src = craft, watch = {} }).lines, "Best use: Craft"), true,
        "the Watchlist: no Best use column, the note stays")
    H.eq(Has(Hover(FM, env, "favs", { key = "800", use = "latest", src = craft }).lines, "Best use"), false,
        "Favorites: the Best use column shows it")
    local tip = Hover(FM, env, "favs", { key = "800", sell = 900, qty = 3 })
    H.same({ Has(tip.lines, "In no tab right now"), Has(tip.lines, "Hold Shift to show details") }, { true, true },
        "in no tab: the note and the line about Shift")
end)

H.test("full tooltip: Shift redraws only while the row itself has the pointer, not a child or a window over it", function()
    local FM, env = Load()
    env.IsShiftKeyDown = function() return env.shiftDown == true end
    local row = CraftRow()
    FM.trade = { crafts = { row } }
    local focus = true
    local button = { row = row, IsVisible = function() return true end, IsMouseOver = function() return true end,
        IsMouseMotionFocus = function() return focus end }
    HoverTip(env)
    FM.TableUI.view.tab = "latest"
    FM.TableUI.ShowRowTooltip(button)
    local tip = Shift(env, true)
    H.eq(tip.shown, true, "the row has the pointer: drawn again")
    focus = false -- the pointer on the row's Amount input, an icon or a sticky window over it (IsMouseOver still true)
    tip = Shift(env, false)
    H.same({ #tip.lines, tip.shown }, { 0, false }, "not the row's: nothing drawn")
    focus = true
    tip = Shift(env, true)
    H.eq(tip.shown, false, "the row is forgotten until the pointer enters it again")
end)
