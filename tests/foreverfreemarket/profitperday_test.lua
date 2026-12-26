-- ForeverFreeMarket: PPD, profit per day (FRV-1144, in place of PPH on Craft and Learn): FM.ProfitPerDay
-- (trade/calc/Learn.lua), its column (ui/table/Columns.lua), a sort saved by PPH (ui/table/Rows.lua) and the row tooltip's
-- line (ui/RowTips.lua, FM.PerDayText).
-- Rules:
--   * the profit of what you sell of a row's item in a day / (1 + the hours of crafting that takes); the pieces a day are
--     the buyers a day x 0.375 x your own pace (1 while it is not known), those of "Adds per day"
--   * a loss counts without the time; nobody buying is 0; no price, no buyers known or no craft time is not known: a grey
--     "?", last both ways
--   * the column, the sort and the tooltip have one number, on Craft at the price now, on Learn by the week
--   * a sort saved by PPH sorts by PPD, in its direction; a sort by another column stays
--   * every row of Craft has its buyers and your pace after a pass, another character's recipe of the item too

local H = require("harness")
local M = require("passmarket")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RepRouteData.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE, "ui/RowTips.lua" }

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function Load()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.CraftSeconds = function(craft) return craft.testSecs end
    return FM
end

-- A craft row: profit in copper a craft, seconds a craft, buyers a day, your pace
local function Row(key, profit, seconds, buyers, pace)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, learned = true, testSecs = seconds },
        learned = true, cost = 1000, sell = 2000, net = 1900, profit = profit, p1g = profit and profit / 1000 * 10000,
        parts = {}, qty = 5, buyersDay = buyers, ownPace = pace }
end

local function Tip(FM, row, tabId)
    local out
    FM.TipCraft({ AddLine = function(_, text)
        if Plain(text):find("^PPD:") then out = Plain(text) end
    end }, row, tabId)
    return out
end

H.test("PPD: the profit of a day's sales by the hours they take to craft, the ticket's four examples", function()
    local FM = Load()
    local function Gold(...) return math.floor((FM.ProfitPerDay(Row("700", ...))) / 100 + 0.5) / 100 end
    H.eq(Gold(4926000, 3.5, 2.6, 0.23), 110.44, "492g 60s each, one in five days: about 110g, not 506678g")
    H.eq(Gold(50000, 3.5, 50, 0.23), 21.47, "5g each, 4.3 a day, 15 s: about 21g 50s")
    H.eq(Gold(50000, 600, 50, 0.23), 12.55, "5g each, 4.3 a day, 43 min: about 12g 50s")
    H.eq(Gold(10000, 600, 1000, 0.23), 5.61, "1g each, 86 a day, 14 h: about 5g 60s")
    H.eq((FM.ProfitPerDay(Row("700", 50000, 600, 50))), 50000 * 18.75 / (1 + 18.75 / 6), "no pace known: the rule's own")
    -- a recipe that makes 2: half the crafts for the same pieces, the profit is a craft's
    local two = Row("700", 50000, 600, 32)
    two.craft.makes = 2
    local gold, pieces, seconds = FM.ProfitPerDay(two)
    H.same({ gold, pieces, seconds }, { 50000 * 6 / 2, 12, 3600 }, "12 pieces, 6 crafts, one hour: half")
    local _, always = FM.LearnPerDay(two)
    H.eq(gold * 2, always, "the pieces and the profit of \"Adds per day\"")
end)

H.test("PPD: a loss without the time, nobody buying 0, and why it is not known", function()
    local FM = Load()
    H.eq((FM.ProfitPerDay(Row("700", -1000, 600, 8))), -3000, "3 a day: the loss of 3, however long they take")
    H.eq((FM.ProfitPerDay(Row("700", -1000, 1, 8))), -3000, "a quick loss is no worse")
    for _, profit in ipairs({ 1000, -1000 }) do
        local gold = FM.ProfitPerDay(Row("700", profit, 600, 0))
        H.eq(gold == 0 and 1 / gold > 0, true, "no buyers a day: 0, without a minus")
    end
    local function Why(...)
        local gold, pieces, seconds, why = FM.ProfitPerDay(Row("700", ...))
        H.same({ gold, pieces, seconds }, {}, "not known")
        return why
    end
    H.eq(Why(nil, 3, 8), "no price yet", "no price")
    H.eq(Why(1000, 3, nil), "its buyers are not known yet", "no buyers known")
    H.eq(Why(1000, nil, 8), "craft time unknown until the recipe is read in the profession window", "no craft time")
end)

H.test("PPD: the column, the sort and the tooltip have one number; a row without one sorts last both ways", function()
    local FM = Load()
    local rows = { Row("701", 50000, 600, 50, 0.23), Row("702", 4926000, 3.5, 2.6, 0.23), Row("703", -1000, 3, 8),
        Row("704", 90000, nil, 50), Row("705", 90000, 3, nil), Row("706", 50000, 3, 0) }
    FM.trade = { crafts = rows, learn = {} }
    FM.FilterSet("latest").profitable = false
    local function Order()
        local keys = {}
        for i, row in ipairs(FM.TableRowsOf("latest", "")) do keys[i] = row.key end
        return table.concat(keys, ",")
    end
    local col = FM.TableUI.TAB_BY_ID.latest.columns[3]
    H.eq(col.title, "PPD", "Craft's third column")
    H.eq(Order():sub(1, 15), "702,701,706,703", "the default sort: the most per day first")
    FM.TableUI.view.tab = "latest"
    FM.TableSortClick(3, false)
    H.eq(Order():sub(1, 15), "703,706,701,702", "the least first, what is not known still last")
    for i, sold in ipairs({ "4 a day, 43 min of crafting", "0.2 a day, 1 s of crafting", "3 a day, 9 s of crafting" }) do
        local shown = Plain(col.text(rows[i]))
        H.eq(shown, Plain(FM.P1gText(col.sort(rows[i]))), "the cell is the sort's number")
        H.eq(Tip(FM, rows[i], "latest"), "PPD:  " .. shown .. "  " .. sold, "and the tooltip's, with what it is made of")
    end
    H.same({ Plain(col.text(rows[4])), Plain(col.text(rows[5])), col.sort(rows[4]), col.sort(rows[5]) }, { "?", "?" }, "\"?\"")
    H.eq(Tip(FM, rows[4], "latest"), "PPD:  ? (craft time unknown until the recipe is read in the profession window)", "why")
    H.eq(Tip(FM, rows[6], "latest"):find("nobody buys it now", 1, true) ~= nil, true, "nobody buys it")
    -- Learn by the week, Craft's tooltip of the same row at the price now
    local learn = Row("707", -1000, 600, 16)
    learn.learned, learn.craft.learned = false, false
    learn.week = { sell = 12000, cost = 1400, profit = 10000, share = 1, days = 7, perDay = {} }
    local week = FM.TableUI.TAB_BY_ID.learn.columns[6]
    H.same({ week.title, week.sort(learn), col.sort(learn) }, { "PPD", 60000 / 2, -6000 }, "6 a day, an hour")
    H.eq(Tip(FM, learn, "learn"), "PPD:  " .. Plain(week.text(learn)) .. " (last 7 days) · now " .. Plain(FM.P1gText(-6000))
        .. "  6 a day, 1 h of crafting", "Learn's tooltip")
end)

H.test("PPD: what a day is made of, in words", function()
    local FM = Load()
    local function Text(pieces, seconds) return Plain(FM.PerDayText(pieces, seconds)) end
    H.eq(Text(86.25, 51750), "  86 a day, 14.4 h of crafting", "hours")
    H.eq(Text(1, 7200), "  1 a day, 2 h of crafting", "whole hours")
    H.eq(Text(0.96, 59.6), "  1 a day, 1 min of crafting", "a minute")
    H.eq(Text(3, 3590), "  3 a day, 1 h of crafting", "never 60 min")
    H.eq(Text(0.94, 0.2), "  0.9 a day, 1 s of crafting", "under one a day")
    H.eq(Text(0.01, 3), "  under 0.1 a day, 3 s of crafting", "hardly any")
end)

H.test("PPD: a sort saved by PPH sorts by PPD, one by another column stays (FRV-1144)", function()
    for _, tab in ipairs({ "latest", "learn" }) do
        for _, desc in ipairs({ true, false }) do
            local FM = Load()
            local titles, at = {}, nil
            for i, col in ipairs(FM.TableUI.TAB_BY_ID[tab].columns) do
                titles[i] = col.title == "PPD" and "PPH" or col.tipTitle or col.title
                if col.title == "PPD" then at = i end
            end
            local s = FM.GetSettings()
            local v = FM.TableUI.TAB_BY_ID[tab].sortVersion
            s.tableSort = { [tab] = { list = { { col = at, desc = desc }, { col = 1, desc = false } }, sig = table.concat(titles, "|"), v = v } }
            H.same(FM.TableSortOf(tab).list, { { col = at, desc = desc }, { col = 1, desc = false } }, tab .. ": by PPD, its direction kept")
            H.eq(s.tableSort[tab].sig:find("PPH", 1, true), nil, tab .. ": saved with the new title")
            s.tableSort = { [tab] = { list = { { col = at + 1, desc = desc } }, sig = table.concat(titles, "|"), v = v } }
            H.same(FM.TableSortOf(tab).list, { { col = at + 1, desc = desc } }, tab .. ": the column after it stays")
        end
    end
end)

H.test("PPD: no text of Craft, Learn or a craft's tooltip says PPH any more", function()
    local FM = Load()
    for _, id in ipairs({ "latest", "learn" }) do
        local tab = FM.TableUI.TAB_BY_ID[id]
        for _, col in ipairs(tab.columns) do
            H.eq((col.title .. " " .. (type(col.tip) == "string" and col.tip or "")):find("PPH", 1, true), nil, id .. ": " .. col.title)
        end
    end
    for _, word in ipairs(FM.GUIDE.words) do
        if word.id == "pph" then H.eq(word.text:find("Picks formula", 1, true) ~= nil, true, "the help's PPH is the Picks formula's") end
    end
end)

H.test("PPD: after a pass every row of Craft has its buyers and your pace, another character's recipe too", function()
    local FM, env = M.Load()
    FM.OwnPaceNow = function(crafted)
        H.eq(crafted[M.BELT] and crafted[M.HAT] and not crafted[M.BOOTS], true, "of the items you can craft, any character")
        return 0.5, { items = 5 }
    end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(FM.trade.err, nil, "the pass ran through")
    H.eq(#FM.trade.crafts > 3, true, "rows on Craft")
    local others = 0
    for _, row in ipairs(FM.trade.crafts) do
        for _, own in ipairs(row.variants or { row }) do
            if own ~= row then others = others + 1 end
            H.same({ type(own.buyersDay), own.ownPace }, { "number", 0.5 }, own.key .. " of " .. tostring(own.craft.charName))
        end
    end
    H.eq(others > 0, true, "one of them another character's")
end)
