-- ForeverFreeMarket ui/RowTips.lua: the row tooltips' shared sections (FRV-68).
-- Rules:
--   * a craft on Craft and the same craft as a pick on Picks show the same sections in one order: the recipe, (Learn
--     it), on Picks the plan, Materials per craft, Result per craft, Sell, Market; Result per craft and Sell carry the
--     same lines in both, from the craft's row
--   * the material lines are columns: name, unit price (right-aligned), source and on Picks what the plan does; each
--     column starts at one position on every line, whatever the length of a name or price (transparent pads of the
--     missing width), and such a line keeps its columns (no wrap; a sticky window widens to it)
--   * a material that can be crafted shows its buy price in the price column and "(craft price X)" in the source
--     column, the cheaper one green; one that is crafted lists its own materials under it, counted for all units of
--     the line above ("6x" for 2 crafts that need 3 each, "0.5x" for one of a recipe that makes 2)
--   * on Picks the plan column says what the plan does: "your 14 (bags and bank)", "from the mailbox 90", "buy 112 up
--     to 2s 29c", "buy 84 at 45c", "craft 28", what an earlier pick takes of yours; the reasons go under the line
--   * a plan cell that would make its line wider than FM.TIP_FIT_MAX goes on in lines that start at the plan column,
--     the line before ending with ",", every line within FM.TIP_FIT_MAX and nothing of the cell left out (FRV-343)
--   * Sell's "usual price" names the AH's price a vendor row was capped from (its ahSell) and leaves "(cheapest now ...)"
--     out when it is not known, never "-" (FRV-343)
--   * a craft whose price now is over its last days says what it counts at and why: their average, the cheapest now and
--     the units bought in 8h (FRV-780), and of how many days the average is (FRV-781)
--   * a craft whose material has no price says to open a vendor of it once, "a vendor sells it" where QuestieDB names
--     one (FRV-424)
--   * FRV-547: a pick's Cost, After the 5% AH cut and Profit carry the plan's total (the value times pick.matRuns, the
--     plan's crafts also once some are crafted), its Craft time the plan's time; Craft and the ratios have none; the
--     Make line shows once some are crafted; the recipe line only when its name differs from the item's or it makes
--     more than one, Also known by not on a pick; Confidence reads "85% of the expected X = Y" and is left out at 100%
--     with no note
-- How wide the client draws each text, and that the columns look aligned there, is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE, "ui/RowTips.lua" }

local GREEN = "|cFF33FF66"
local CHAR = 7 -- the width of one character in these tests

local function Uncolored(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.IsExcluded = function() return false end -- trade/sources/Items.lua's, not loaded here
    -- every character CHAR wide, a texture nothing (the pads are what the test measures)
    FM.TipTextWidth = function(text) return #Uncolored(text):gsub("|T.-|t", "") * CHAR end
    local r = FM.R()
    r.names["800"], r.names["910"], r.names["911"], r.names["912"] = "Thick Armor Kit", "Cured Thick Hide", "Thick Hide", "Salt"
    r.names["913"], r.names["914"] = "Heavy Leather", "Medium Leather"
    return FM, env
end

-- A tooltip that records its lines
local function Recorder()
    local t = { lines = {} }
    function t:AddLine(text, _, _, _, wrap) self.lines[#self.lines + 1] = { text = text, wrap = wrap and true or false } end
    function t:MarkFit() self.lines[#self.lines].fit = true end
    return t
end

-- A craft of 8x Thick Armor Kit: 2 Cured Thick Hide (crafted at 14s 77c, 17s 66c on the AH; its recipe takes 1 Thick
-- Hide and 3 Salt) and 1 Heavy Leather (5s on the AH, crafting it from 2 Medium Leather makes 2 for 7s)
local function CraftRow()
    return { key = "800", craft = { makes = 1, prof = "lw", recipe = "Thick Armor Kit", profName = "Leatherworking" },
        learned = true, sell = 50000, sellSrc = "ah", sellMin = 48000, sellMax = 52000, avgN = 6, cost = 4000, net = 47500,
        profit = 43500, p1g = 10.9, qty = 30, own = 2, sold12 = 12, sold3d = 10, minSell = 4300,
        parts = {
            { key = "910", n = 2, unit = 1477, src = "craft", makes = 1, buy = { unit = 1766, src = "ah" }, parts = {
                { key = "911", n = 1, unit = 1342, src = "ah" }, { key = "912", n = 3, unit = 45, src = "vendor" } } },
            { key = "913", n = 1, unit = 500, src = "ah", craftAlt = { unit = 700, src = "craft", makes = 2, parts = {
                { key = "914", n = 1, unit = 700, src = "ah" } } } },
        } }
end

-- The x position each text starts at and its width, in order: pads by their px, an item's icon 16, text by FM.TipTextWidth
local function Cells(FM, text)
    local cells, x = {}, 0
    local rest = text
    while rest ~= "" do
        local a, b, tex = rest:find("(|T.-|t)")
        local run = a and rest:sub(1, a - 1) or rest
        if run ~= "" then
            local w = FM.TipTextWidth(run)
            cells[#cells + 1] = { text = Uncolored(run), raw = run, x = x, w = w }
            x = x + w
        end
        if not a then break end
        x = x + (tonumber(tex:match(":1:(%d+)|t$")) or 16)
        rest = rest:sub(b + 1)
    end
    return cells
end

-- The material lines of a recorded tooltip: the lines marked to keep their columns
local function MaterialLines(tt)
    local out = {}
    for _, line in ipairs(tt.lines) do
        if line.fit then out[#out + 1] = line end
    end
    return out
end

-- The plan cell of each material line of a Picks tooltip, its lines joined again: a line of one cell goes on the plan
-- of the line before. Checks that every material line has its four cells, every plan line starts at one position
-- and none is wider than FM.TIP_FIT_MAX; returns the plans, the number of lines that went on, the plan column's x and
-- the plan lines themselves
local function Plans(FM, tt)
    local plans, more, planAt, planLines = {}, 0, nil, {}
    for i, line in ipairs(MaterialLines(tt)) do
        H.eq(line.wrap, false, "line " .. i .. " does not wrap")
        local cells = Cells(FM, line.text)
        local last = cells[#cells]
        H.eq(last.x + last.w <= FM.TIP_FIT_MAX, true, "line " .. i .. " within FM.TIP_FIT_MAX")
        planLines[#planLines + 1] = last.text
        if #cells == 1 then
            more = more + 1
            plans[#plans] = plans[#plans] .. " " .. cells[1].text
        else
            H.eq(#cells, 4, "line " .. i .. ": name, price, source, plan")
            plans[#plans + 1] = cells[4].text
        end
        planAt = planAt or last.x
        H.eq(last.x, planAt, "line " .. i .. ": the plan starts where the others' do")
    end
    return plans, more, planAt, planLines
end

H.test("row tooltips: the material lines' columns start at one position on every line", function()
    local FM = Load()
    local tt = Recorder()
    FM.TipMaterials(tt, CraftRow())
    local lines = MaterialLines(tt)
    H.eq(#lines, 4, "Cured Thick Hide, its Thick Hide and Salt, Heavy Leather (bought: no lines under it)")
    local priceEnd, srcAt
    for i, line in ipairs(lines) do
        H.eq(line.wrap, false, "line " .. i .. " does not wrap")
        local cells = Cells(FM, line.text)
        H.eq(#cells, 3, "line " .. i .. ": name, price, source")
        priceEnd = priceEnd or (cells[2].x + cells[2].w)
        srcAt = srcAt or cells[3].x
        H.eq(cells[2].x + cells[2].w, priceEnd, "line " .. i .. ": the price ends where the others' do")
        H.eq(cells[3].x, srcAt, "line " .. i .. ": the source starts where the others' do")
    end
    H.eq(Cells(FM, lines[2].text)[1].x - Cells(FM, lines[1].text)[1].x, 18, "a crafted material's own materials are indented")
    -- the gap after the widest name: 10
    local widest = 0
    for _, line in ipairs(lines) do
        local name = Cells(FM, line.text)[1]
        widest = math.max(widest, name.x + name.w)
    end
    local cells = Cells(FM, lines[1].text)
    H.eq(srcAt - priceEnd, 10, "a gap of 10 between price and source")
    H.eq(priceEnd - widest - 10 >= 0, true, "the prices right of the widest name and its gap")
    H.eq(cells[1].text, "2x Cured Thick Hide", "the first cell")
end)

H.test("row tooltips: a craftable material shows its buy price and its craft price, the cheaper green", function()
    local FM = Load()
    local tt = Recorder()
    FM.TipMaterials(tt, CraftRow())
    H.eq(tt.lines[2].text, "|cFFFFD100Materials per craft (priced for 5 crafts)|r", "Craft's header")
    local lines = MaterialLines(tt)
    local cured = Cells(FM, lines[1].text)
    H.eq(cured[2].text, Uncolored(FM.MoneyShort(1766)), "Cured Thick Hide: the AH's price in the price column")
    H.eq(cured[2].raw:find(GREEN, 1, true), nil, "not green: crafting is cheaper")
    H.eq(cured[3].text, "(craft price " .. Uncolored(FM.MoneyShort(1477)) .. ")", "its craft price in the source column")
    H.eq(cured[3].raw:find(GREEN, 1, true) ~= nil, true, "the craft price green")
    local heavy = Cells(FM, lines[4].text)
    H.eq(heavy[2].raw:find(GREEN, 1, true) ~= nil, true, "Heavy Leather: the AH's price green, buying is cheaper")
    H.eq(heavy[3].text, "(craft price " .. Uncolored(FM.MoneyShort(700)) .. ")", "its craft price")
    H.eq(Cells(FM, lines[2].text)[3].text, "AH", "a material without a recipe: its source")
    H.eq(Cells(FM, lines[3].text)[3].text, "vendor", "a vendor's")
    -- the reason under the crafted one
    local note
    for i, line in ipairs(tt.lines) do
        if line == lines[1] then note = tt.lines[i + 1] end
    end
    H.eq(Uncolored(note.text:gsub("|T.-|t", "")), "crafted: buying 20% dearer", "why it is crafted")
end)

H.test("row tooltips: a crafted material's own materials are counted for all its units", function()
    local FM = Load()
    local tt = Recorder()
    local row = CraftRow()
    FM.TipMaterials(tt, row)
    local lines = MaterialLines(tt)
    H.eq(Cells(FM, lines[2].text)[1].text, "2x Thick Hide", "2 Cured Thick Hide x 1 Thick Hide")
    H.eq(Cells(FM, lines[3].text)[1].text, "6x Salt", "2 x 3 Salt")
    -- a recipe that makes 2: one unit is half a craft
    row.parts = { { key = "913", n = 1, unit = 350, src = "craft", makes = 2, buy = { unit = 500, src = "ah" }, parts = {
        { key = "914", n = 1, unit = 700, src = "ah" } } } }
    tt = Recorder()
    FM.TipMaterials(tt, row)
    H.eq(Cells(FM, MaterialLines(tt)[2].text)[1].text, "0.5x Medium Leather", "1 Heavy Leather of a recipe that makes 2")
end)

H.test("row tooltips: on Picks the plan column says what the plan does, the reasons under the line", function()
    local FM = Load()
    local row = CraftRow()
    local pick = { key = "800", kind = "craft", row = row, matRuns = 15, mats = {
        ["910"] = { stock = 14, where = "bags and bank", mail = 6, own = 20, ah = 8, top = 1700, craft = 2,
            craftWhy = { at = 1477, vs = 1766 } },
        ["911"] = { ah = 2, top = 1342 },
        ["912"] = { vendor = 6, vendorUnit = 45 },
        ["913"] = { stock = 30, where = "bank", own = 150, taken = { { rank = 1, n = 120 } }, ah = 5, top = 520,
            vendor = 2, vendorUnit = 600, buyWhy = { at = 500, vs = 520, secs = 2 } },
    } }
    local tt = Recorder()
    FM.TipMaterials(tt, row, pick)
    H.eq(Uncolored(tt.lines[2].text), "Materials per craft (for 15 crafts)", "the pick's header: its crafts")
    local plans = Plans(FM, tt)
    local M = function(c) return Uncolored(FM.MoneyShort(c)) end
    H.eq(plans[1], "your 14 (bags and bank), from the mailbox 6, buy 8 up to " .. M(1700) .. ", craft 2", "where yours come from, then buy and craft")
    H.eq(plans[2], "buy 2 up to " .. M(1342), "the AH's")
    H.eq(plans[3], "buy 6 at " .. M(45), "a vendor's")
    H.eq(plans[4], "your 30 (bank; of your 150, pick #1 uses 120), buy 5 up to " .. M(520) .. ", buy 2 at " .. M(600)
        .. " from a vendor", "what an earlier pick takes, AH and vendor")
    local notes = {}
    for _, line in ipairs(tt.lines) do
        if not line.fit and line.wrap then notes[#notes + 1] = Uncolored(line.text:gsub("|T.-|t", "")) end
    end
    H.same(notes, { "crafted: buying 20% dearer", "bought: crafting costs " .. M(500) .. " each, buying 4% dearer, saves 2s per unit" },
        "the reasons under their lines")
    -- nothing of it: none of yours an earlier pick took
    pick.mats["913"] = { own = 100, taken = { { rank = 1, n = 100 } }, ah = 20, top = 520 }
    tt = Recorder()
    FM.TipMaterials(tt, row, pick)
    H.eq(Plans(FM, tt)[4], "none of your 100 (pick #1 uses 100), buy 20 up to " .. M(520), "where yours went")
    -- units on your other characters, by their names (FRV-11); an earlier pick's share goes with the last of yours
    pick.mats["913"] = { stock = 9, where = "bags", mail = 4, chars = 25, charNames = "Bankalt and Miner", own = 158,
        taken = { { rank = 2, n = 120 } }, ah = 3, top = 520 }
    tt = Recorder()
    FM.TipMaterials(tt, row, pick)
    H.eq(Plans(FM, tt)[4], "your 9, from the mailbox 4, from Bankalt and Miner 25 (of your 158, pick #2 uses 120), buy 3 up to "
        .. M(520), "yours, your mail, then your other characters")
    -- a vendor's price your Legacy perk Bartering lowered names the discount (FRV-477)
    pick.mats["912"].barterPct = 10
    pick.mats["913"] = { ah = 5, top = 520, vendor = 2, vendorUnit = 600, barterPct = 5 }
    tt = Recorder()
    FM.TipMaterials(tt, row, pick)
    plans = Plans(FM, tt)
    H.eq(plans[3], "buy 6 at " .. M(45) .. " (-10%)", "a vendor's with Bartering 2/2")
    H.eq(plans[4], "buy 5 up to " .. M(520) .. ", buy 2 at " .. M(600) .. " from a vendor (-5%)", "and with the AH's")
end)

H.test("row tooltips: a long plan cell goes on at the plan column, every line within the limit, nothing left out", function()
    local FM = Load()
    local row = CraftRow()
    local M = function(c) return Uncolored(FM.MoneyShort(c)) end
    -- short cells: one line each
    local pick = { key = "800", kind = "craft", row = row, matRuns = 5, mats = { ["910"] = { craft = 10 },
        ["911"] = { ah = 10, top = 1342 }, ["912"] = { vendor = 30, vendorUnit = 45 }, ["913"] = { ah = 5, top = 500 } } }
    local tt = Recorder()
    FM.TipMaterials(tt, row, pick)
    local _, more, planAt = Plans(FM, tt)
    H.eq(more, 0, "short plans stay on their line")
    H.eq(#MaterialLines(tt), 4, "one line per material")
    -- an earlier pick's share, your mail, your other characters, the AH and a vendor: far past the limit
    pick.mats["913"] = { stock = 9, where = "bags and bank", mail = 4, chars = 25, charNames = "Bankalt and Miner",
        own = 158, taken = { { rank = 2, n = 120 } }, ah = 3, top = 520, vendor = 2, vendorUnit = 600 }
    tt = Recorder()
    FM.TipMaterials(tt, row, pick)
    local full = "your 9 (bags and bank), from the mailbox 4, from Bankalt and Miner 25 (of your 158, pick #2 uses 120), buy 3 up to "
        .. M(520) .. ", buy 2 at " .. M(600) .. " from a vendor"
    H.eq(planAt + FM.TipTextWidth(full) > FM.TIP_FIT_MAX, true, "the cell would pass the limit on one line")
    local long, more2, planAt2, planLines = Plans(FM, tt)
    H.eq(more2, 3, "it goes on in lines of its own")
    H.eq(long[4], full, "the whole cell, in order")
    H.eq(planAt2, planAt, "the plan column stays where it was")
    -- room for the plan: 720 - its column; as many whole parts as fit, a part too wide alone between its words, a price
    -- never cut
    H.same({ planLines[4], planLines[5], planLines[6], planLines[7] }, { "your 9 (bags and bank), from the mailbox 4,",
        "from Bankalt and Miner 25 (of your 158, pick #2", "uses 120), buy 3 up to " .. M(520) .. ",",
        "buy 2 at " .. M(600) .. " from a vendor" }, "whole parts first, a too wide one between its words")
    H.eq(#planLines, 7, "three lines go on")
    local lines = MaterialLines(tt)
    local first = Cells(FM, lines[4].text)
    -- the name, price and source columns of the other lines did not move
    local srcAt = Cells(FM, lines[1].text)[3].x
    H.eq(first[3].x, srcAt, "the source column at one position")
end)

H.test("row tooltips: Sell's usual price names the AH price it was capped from, or none, never \"-\"", function()
    local FM = Load()
    local M = function(c) return Uncolored(FM.MoneyShort(c)) end
    -- a vendor row capped at its usual price (the vendor resell pick, a Vendor flip: row.ahSell)
    H.eq(Uncolored(FM.TipSellText({ sell = 900, sellSrc = "usual", ahSell = 1500, vendorUnit = 500 })),
        M(900) .. "  usual price (cheapest now " .. M(1500) .. ")", "a vendor row: the AH's price before the cap")
    -- none known: no "(cheapest now ...)"
    local none = Uncolored(FM.TipSellText({ sell = 900, sellSrc = "usual" }))
    H.eq(none, M(900) .. "  usual price", "no AH price known: the usual price alone")
    H.eq(none:find("-", 1, true), nil, "never \"-\"")
end)

H.test("row tooltips: a craft over its last days says what to list it at and what it counts at (FRV-780, FRV-783)", function()
    local FM = Load()
    local M = function(c) return Uncolored(FM.MoneyShort(c)) end
    local function Text(row)
        row.sellSrc = "blend"
        return Uncolored(FM.TipSellText(row))
    end
    H.eq(Text({ sell = 12500, listAt = 12500, capped = 15000, history = 10000, buyers8 = 30, usualDays = 7 }), M(12500)
        .. "  (cheapest now 1g 50s, its week 1g 00s, 30 buyers in 8 hours)", "enough buyers: one number")
    H.eq(Text({ sell = 52252, listAt = 62617, capped = 72982, history = 52252, buyers8 = 1, usualDays = 7 }), M(62617)
        .. "  (cheapest now 7g 29s, its week 5g 22s); counted at 5g 22s: 1 buyer in 8 hours", "too few: both")
    H.eq(Text({ sell = 52252, listAt = 62617, capped = 72982, history = 52252, buyers8 = 1, usualDays = 5 }), M(62617)
        .. "  (cheapest now 7g 29s, its week 5g 22s from 5 days); counted at 5g 22s: 1 buyer in 8 hours", "from 5 days")
    H.eq(Text({ sell = 10000, listAt = 12500, capped = 15000, history = 10000, buyers8 = 0, usualDays = 7, unlisted = true }), M(12500)
        .. "  (last seen at 1g 50s, none listed now, its week 1g 00s); counted at 1g 00s: 0 buyers in 8 hours", "nobody lists it")
    H.same({ FM.UsualDaysText(4), FM.UsualDaysText(1), FM.UsualDaysText(7), FM.UsualDaysText(nil) },
        { " (from 4 days)", " (from 1 day)", "", "" }, "a usual price of fewer than 7 days")
end)

-- The headers of a recorded tooltip in order
local function Headers(lines)
    local out = {}
    for _, line in ipairs(lines) do
        local text = line.text or ""
        if text:find("^|cFFFFD100") then out[#out + 1] = Uncolored(text) end
    end
    return out
end

-- The lines of one section (from its header to the next)
local function Section(lines, header)
    local out, inside = {}, false
    for _, line in ipairs(lines) do
        local text = line.text or ""
        if text:find("^|cFFFFD100") then inside = Uncolored(text):find(header, 1, true) == 1 end
        if inside and text ~= " " then out[#out + 1] = text end
    end
    return out
end

H.test("row tooltips: Craft and Picks show one craft in the same sections and order, with the same numbers", function()
    local FM = Load()
    -- every section on (Settings > Tooltips, FRV-546: Market and Room on the AH are off by default)
    FM.GetSettings().rowTipSections = { latest = { market = true }, picks = { market = true, room = true } }
    local row = CraftRow()
    FM.trade = { crafts = { row } }
    local craftLines = FM.StickyContent("latest", "800")
    H.same(Headers(craftLines), { "Materials per craft (priced for 5 crafts)", "Result per craft", "Sell", "Market" },
        "Craft: the recipe under the name, then the sections")
    local pick = { key = "800", kind = "craft", rank = 1, score = 1, invest = 1000, row = row, made = 5, matRuns = 5,
        mats = { ["910"] = { craft = 10 }, ["911"] = { ah = 10, top = 1342 }, ["912"] = { vendor = 30, vendorUnit = 45 },
            ["913"] = { ah = 5, top = 500 } },
        demand = { perDay = 20, sold72 = 3 },
        reasons = { { "s", "recipe" }, { "h", "One listing", "listing" }, { "l", "Expected profit", "1g" }, { "s", "materials" },
            { "s", "result" }, { "s", "sell" }, { "s", "market" }, { "l", "Sells", "about 4 of 5 in 8h" },
            { "h", "Room on the AH", "room" }, { "h", "Confidence", "conf" } } }
    FM.trade = { crafts = { row }, picks = { pick } }
    local pickLines = FM.StickyContent("picks", "800")
    H.same(Headers(pickLines), { "One listing", "Materials per craft (for 5 crafts)", "Result per craft", "Sell", "Market",
        "Room on the AH", "Confidence" }, "Picks: the plan, the same sections, then its own")
    -- the recipe line: none on either, the recipe is named as its item and makes one (FRV-547)
    local recipe = function(lines)
        for _, line in ipairs(lines) do
            if Uncolored(line.text):find("^Thick Armor Kit, Leatherworking") then return Uncolored(line.text) end
        end
    end
    H.same({ recipe(pickLines), recipe(craftLines) }, { nil, nil }, "no recipe line on either")
    -- Result per craft: the same lines, the pick's with the plan's totals for its 5 crafts (FRV-547)
    local noTotal = function(lines)
        local out = {}
        for i, text in ipairs(lines) do out[i] = (text:gsub("|cFF9D9D9D  %(|r.- total%)|r$", "")) end
        return out
    end
    H.same(noTotal(Section(pickLines, "Result per craft")), Section(craftLines, "Result per craft"),
        "Result per craft: the same lines")
    H.same(Section(pickLines, "Sell"), Section(craftLines, "Sell"), "Sell: the same lines")
    local market = Section(pickLines, "Market")
    H.eq(Uncolored(market[2]), "On AH:  30 (2 yours)", "On AH with yours")
    H.eq(Uncolored(market[#market - 2]), "Buyers:  20 per day", "the plan's buyers")
    H.eq(Uncolored(market[#market - 1]), "Your sales:  3 in 3 days", "your sales")
    H.eq(Uncolored(market[#market]), "Sells:  about 4 of 5 in 8h", "then the plan's time to sell")
    -- the material lines keep their columns in a sticky window
    local fit = 0
    for _, line in ipairs(pickLines) do
        if line.fit then fit = fit + 1 end
    end
    H.eq(fit, 4, "Cured Thick Hide and its two materials, Heavy Leather")
end)

H.test("row tooltips: a wait lists at its target in Sell", function()
    local FM = Load()
    local row = CraftRow()
    local tt = Recorder()
    FM.TipPickSection(tt, "sell", { row = row, listAt = 60000, wait = { T = 60000 } })
    H.eq(Uncolored(tt.lines[3].text), "List at:  " .. Uncolored(FM.MoneyShort(60000)) .. "  the target, once the price is back",
        "the target price")
    tt = Recorder()
    FM.TipPickSection(tt, "sell", { row = row, listAt = 50000 })
    H.eq(Uncolored(tt.lines[3].text), "List at:  " .. Uncolored(FM.MoneyShort(50000)) .. "  cheapest of others - 1c", "as on Craft")
end)

H.test("row tooltips: a pick into a risen market lists over what its units count at (FRV-783, FRV-784)", function()
    local FM = Load()
    local row = CraftRow()
    -- the row's price for one unit, 5g + 0.5 x 0.4 x 3g; 3 units: 2 buyers for each, 0.2
    row.sellSrc, row.capped, row.history, row.buyers8, row.sell, row.listAt = "blend", 80000, 50000, 6, 56000, 65000
    local pick = { row = row, countAt = 53000, listAt = 65000, listUnits = 3 }
    local tt = Recorder()
    FM.TipPickSection(tt, "sell", pick)
    H.eq(Uncolored(tt.lines[3].text), "List at:  " .. Uncolored(FM.MoneyShort(65000)) .. "  between its week and the cheapest now", "Sell")
    tt = Recorder()
    FM.TipPickSection(tt, "result", pick)
    H.eq(Uncolored(tt.lines[4].text), "After the 5% AH cut:  " .. Uncolored(FM.MoneyShort(50350)), "Result per craft at 5g 30s")
    H.same({ row.sell, row.net }, { 56000, 47500 }, "the row is left as it was")
end)

H.test("row tooltips: a pick into a risen market keeps the lost deposit in its break-even (FRV-784)", function()
    local FM = Load()
    local row = CraftRow()
    row.sellSrc, row.capped, row.history, row.buyers8, row.sell, row.listAt = "blend", 80000, 50000, 6, 56000, 65000
    row.depUnit, row.depHours = 950, 8
    local tt = Recorder()
    FM.TipPickSection(tt, "result", { row = row, countAt = 53000, listAt = 65000, listUnits = 3 })
    local lines = {}
    for _, line in ipairs(tt.lines) do lines[#lines + 1] = Uncolored(line.text or "") end
    local text = table.concat(lines, "\n")
    -- its cost after the cut and the deposit after the cut: 4000 / 0.95 + 950 / 0.95
    local want = "Break-even today:  " .. Uncolored(FM.MoneyShort(4000 / 0.95 + 1000))
    H.eq(text:find(want, 1, true) ~= nil, true, want .. " in " .. text)
end)

H.test("row tooltips: Min. price names its lost deposit's length and why (FRV-828)", function()
    local FM = Load()
    local why = { margin = 120, d8 = 40, factor = 5.375, share = 0.4 }
    local function Note(row) return Uncolored(FM.TipDepNote(row)) end
    H.eq(Note({ depUnit = 10, depHours = 2, depWhy = why }), ", incl. a lost 2h deposit (" .. Uncolored(FM.MoneyShort(10))
        .. " per unit; the margin of 1s 20c is under 5.4 x the 8h deposit of 40c)", "2h")
    H.eq(Note({ depUnit = 40, depHours = 8, depWhy = { missing = "share" } }), ", incl. a lost 8h deposit ("
        .. Uncolored(FM.MoneyShort(40)) .. " per unit; its buyers are not known yet)", "8h, nothing measured")
    H.eq(Note({}), "", "no deposit known: no note")
end)

H.test("row tooltips: Last 3 days says so where it is not the list price's range (FRV-783)", function()
    local FM = Load()
    local function Last(change)
        local row, tt = CraftRow(), Recorder()
        if change then change(row) end
        FM.TipSell(tt, row)
        for _, line in ipairs(tt.lines) do
            local text = Uncolored(line.text or "")
            if text:find("Last 3 days", 1, true) then return text end
        end
    end
    local range = "Last 3 days:  " .. Uncolored(FM.MoneyShort(48000)) .. " - " .. Uncolored(FM.MoneyShort(52000))
    H.eq(Last(), range, "the list price's")
    H.eq(Last(function(row)
        row.sellSrc, row.capped, row.history, row.buyers8, row.listAt = "blend", 80000, 50000, 0, 65000
    end), range .. "  what a unit counted at", "in a risen market")
end)

-- FRV-424: a craft whose material has no price says what to do: no vendor of it was opened yet, or, where QuestieDB names
-- a vendor that sells it, that one exists and opening it once reads its price
H.test("row tooltips: a material without a price says to open a vendor of it once (FRV-424)", function()
    local FM = Load()
    local row = CraftRow()
    row.missing = "912"
    local tt = Recorder()
    FM.TipCraft(tt, row)
    H.eq(Uncolored(tt.lines[#tt.lines].text),
        "No price for Salt: it is not listed on the AH, and no vendor that sells it was opened yet.", "no vendor known")
    FM.QuestieSells = function(key) return key == "912" end
    tt = Recorder()
    FM.TipCraft(tt, row)
    H.eq(Uncolored(tt.lines[#tt.lines].text),
        "No price for Salt: it is not listed on the AH, and a vendor sells it: open one once to read its price.", "QuestieDB knows one")
end)

-- FRV-547: a pick's Result per craft carries the plan's total after Cost, After the 5% AH cut and Profit: the value per
-- craft times the plan's crafts (pick.matRuns), also for a recipe that makes 2 and for a pick partly crafted; the Make
-- line shows once some are crafted; Craft has no plan and no totals, and no ratio (PPG, PPD) has one
H.test("row tooltips: a pick's Result per craft carries the plan's totals, Craft none; Make once crafted (FRV-547)", function()
    local FM = Load()
    local row = CraftRow()
    row.craft.makes = 2 -- its values are per craft already (trade/calc/: net = sell x makes x 0.95)
    local crafted = 0
    FM.CraftedSince = function() return crafted end
    local pick = { key = "800", kind = "craft", rank = 1, score = 1, invest = 1000, row = row, made = 14, matRuns = 7,
        target = 14, since = 0, makes = 2,
        reasons = { { "s", "recipe" }, { "h", "One listing", "listing" }, { "p", "Make" }, { "l", "You hold", "2" },
            { "s", "result" } } }
    FM.trade = { crafts = { row }, picks = { pick } }
    local function Total(text) return "  (" .. Uncolored(text) .. " total)" end
    local want = { "Result per craft",
        "Cost:  " .. Uncolored(FM.MoneyShort(4000)) .. Total(FM.MoneyShort(4000 * 7)),
        "After the 5% AH cut:  " .. Uncolored(FM.MoneyShort(47500)) .. Total(FM.MoneyShort(47500 * 7)),
        "Profit:  " .. Uncolored(FM.P1gText(43500)) .. Total(FM.P1gText(43500 * 7)),
        "PPD:  ? (its buyers are not known yet)" }
    local function Plain(lines)
        local out = {}
        for i, text in ipairs(lines) do out[i] = Uncolored(text) end
        return out
    end
    local lines = FM.StickyContent("picks", "800")
    H.same(Plain(Section(lines, "Result per craft")), want, "the plan's 7 crafts of 2")
    H.same(Plain(Section(lines, "One listing")), { "One listing", "You hold:  2" }, "nothing crafted yet: no Make line")
    -- partly crafted: the totals stay the plan's, the Make line counts what you crafted
    crafted = 6
    lines = FM.StickyContent("picks", "800")
    H.same(Plain(Section(lines, "Result per craft")), want, "6 of 14 crafted: still the plan's 7 crafts")
    H.eq(Uncolored(Section(lines, "One listing")[2]):find("^Make:  6 / 14") ~= nil, true, "the Make line once crafted")
    -- Craft: the same lines, no totals
    local craft = Plain(Section(FM.StickyContent("latest", "800"), "Result per craft"))
    for i = 2, 4 do H.eq(craft[i]:find("total", 1, true), nil, "Craft has no total: " .. craft[i]) end
    -- Extended Result on: the craft time with the plan's, no total on PPG or PPD
    FM.GetSettings().rowTipResultMore = true
    row.p1g = 10.9
    FM.CraftRowSeconds = function() return 74, 0 end
    row.buyersDay = 32 -- 12 sold a day, 6 crafts of 2: 7m 24s
    local more = Plain(Section(FM.StickyContent("picks", "800"), "Result per craft"))
    local seen = {}
    for _, text in ipairs(more) do
        local label = text:match("^(.-):  ")
        if label then seen[label] = text end
    end
    H.eq(seen["Craft time"], "Craft time:  1m 14s  (8m 38s total)", "the time and the plan's")
    H.eq(seen["PPG"] and seen["PPG"]:find("total", 1, true), nil, "no total on PPG")
    H.eq(seen["PPD"], "PPD:  " .. Uncolored(FM.P1gText(43500 * 6 / (1 + 6 * 74 / 3600))) .. "  12 a day, 7 min of crafting",
        "PPD with what it is made of, no total (FRV-1144)")
    H.eq(seen["PPG"] ~= nil and seen["PPH"] == nil, true, "PPG shown, PPH no more")
end)

-- FRV-547: the recipe under the name only when it says more than the item's name; FRV-622: who crafts or learns it
H.test("row tooltips: the recipe line only when it says more than the name, then who crafts it (FRV-547, FRV-622)", function()
    local FM = Load()
    FM.CharacterLabel = function(e) return e.name or e end
    local function Lines(craft, key, who)
        local tt = Recorder()
        FM.TipRecipe(tt, craft, key, who)
        local out = {}
        for i, line in ipairs(tt.lines) do out[i] = Uncolored(line.text) end
        return out
    end
    local same = { makes = 1, recipe = "Thick Armor Kit", profName = "Leatherworking" }
    H.same(Lines(same, "800"), {}, "named as its item, makes 1: no recipe line")
    local who = { { name = "Tester", level = 60, class = "HUNTER", prof = "Leatherworking", skill = 300, learned = true } }
    H.same(Lines(same, "800", who), { "Can be crafted by Tester (level 60 HUNTER, Leatherworking 300)" }, "one character")
    who[2] = { name = "Bankalt", prof = "Leatherworking", skill = 210, learned = true }
    H.same(Lines(same, "800", who), { "Can be crafted by", "  Tester · level 60 HUNTER · Leatherworking 300",
        "  Bankalt · Leatherworking 210" }, "two: a line each")
    same.other, same.scanned, same.charName = true, 5, "Bankalt"
    FM.ReadingAge = function() return "2d ago" end
    FM.CraftCharLabel = function(craft) return craft.charName end
    H.same(Lines(same, "800", { who[2] }), { "Can be crafted by Bankalt (Leatherworking 210)", "Recipes read 2d ago" },
        "another character's: how old the reading is")
    local two = { makes = 2, recipe = "Thick Armor Kit", profName = "Leatherworking" }
    H.same(Lines(two, "800"), { "Thick Armor Kit, Leatherworking, makes 2" }, "makes 2: the recipe line")
    local other = { makes = 1, recipe = "Smelt Iron", profName = "Mining" }
    H.same(Lines(other, "800"), { "Smelt Iron, Mining" }, "another name: the recipe line")
end)

-- FRV-547: Confidence's first line is the sum, "85% of the expected 69s 85c = 59s 37c", written from pick.conf; at 100%
-- with no note the section is left out, a note keeps it
H.test("row tooltips: a pick's Confidence is the sum, left out at 100% with no note (FRV-547)", function()
    local FM = Load()
    local row = CraftRow()
    local pick = { key = "800", kind = "craft", rank = 1, score = 1, invest = 1000, row = row, conf = 0.85,
        reasons = { { "h", "One listing", "listing" }, { "l", "You hold", "2" }, { "h", "Confidence", "conf" }, { "c", 6985 } } }
    FM.trade = { crafts = { row }, picks = { pick } }
    local function Conf()
        local out = {}
        for i, text in ipairs(Section(FM.StickyContent("picks", "800"), "Confidence")) do out[i] = Uncolored(text) end
        return out
    end
    H.same(Conf(), { "Confidence", "85% of the expected " .. Uncolored(FM.MoneyShort(6985)) .. " = "
        .. Uncolored(FM.MoneyShort(5937)) }, "85%: the sum")
    pick.conf = 1
    H.same(Conf(), {}, "100% and no note: no section")
    H.same(Headers(FM.StickyContent("picks", "800")), { "One listing" }, "the rest stays")
    pick.reasons[#pick.reasons + 1] = { "n", "Price swing: the price moved 40% in 3 days.", "|cFFFF9933" }
    H.same(Conf(), { "Confidence", "100% of the expected " .. Uncolored(FM.MoneyShort(6985)) .. " = "
        .. Uncolored(FM.MoneyShort(6985)), "Price swing: the price moved 40% in 3 days." }, "100% with a note: shown")
end)
