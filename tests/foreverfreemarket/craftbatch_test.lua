-- ForeverFreeMarket trade/calc/CraftRows.lua, trade/picks/Craft.lua: a craft's one profit (FRV-1143).
-- Rules:
--   * a Craft or Learn row is priced for as many crafts as the plan's budget (FM.PlanFunds) pays for, at least 1 and at most
--     5 (row.batch): a craft of 90g with 100g to spend counts the units one craft buys, one of 1g those of five
--   * your gold and Invest are no part of what the rows stand on (FM.RowsSignature): a plan alone keeps the rows and prices
--     again only those whose crafts the budget changed, to what a whole pass makes of them. The rows of the numbers before
--     stay as they were, and nothing changed leaves the same tables
--   * the lines of the history ("Past 3 days") are priced for 5 crafts whatever the budget
--   * why a craft is no pick names what one listing brings, of how many crafts, and what a pick needs; it is never more than
--     the row's Profit times those crafts

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")

-- The market with a budget (Invest at 100%: all your gold); leather: other listings of it
local function Load(gold, leather)
    local FM, env = M.Load()
    FM.GetSettings().tableInvestPct = 100
    env.GetMoney = function() return gold end
    if leather then
        local parts = {}
        for i, level in ipairs(leather) do
            parts[i] = F.Fingerprint({ owner = "x" .. i, count = level[2], buyout = level[1] * level[2], band = 3 })
        end
        FM.R().last.fp[M.LEATHER] = table.concat(parts, ",")
    end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    return FM, env
end

local function Row(FM, key, tab)
    for _, row in ipairs(FM.trade[tab or "crafts"]) do
        if row.key == key and row.craft.char ~= "Bankalt" then return row end
    end
end

local function Plan(FM, env, why)
    env.clock = env.clock + 60
    FM.RequestPass(why)
    M.Settle(FM, env)
end

H.test("craft batch: a craft of 90g with 100g to spend is priced for 1, one of 6s for 5", function()
    -- 2 leather at 45g for the belt, the others at 90g: five belts would count at 162g each
    local FM = Load(1000000, { { 450000, 2 }, { 900000, 500 } })
    local belt, vest = Row(FM, M.BELT), Row(FM, M.VEST)
    H.same({ belt.batch, belt.cost, belt.batchMore }, { 1, 900000, 900000 + 1800000 }, "the belt: one")
    H.same({ vest.batch, vest.batchMore }, { 5, nil }, "the vest: five")
    H.eq(Row(FM, M.BOOTS, "learn").batch, 1, "a recipe to learn too")
    -- the history compares scans, not what you had to spend
    local line
    for _, entry in ipairs(FM.R().track.h) do line = entry end
    H.eq(line:match("[|;]" .. M.BELT .. ":([^:]*):"), FM.Enc((2 * 450000 + 8 * 900000) / 5), "the history: five belts")
end)

H.test("craft batch: the largest number of crafts the budget pays for, at least 1", function()
    for _, case in ipairs({ { 900, 5 }, { 899, 4 }, { 720, 4 }, { 719, 3 }, { 360, 2 }, { 359, 1 }, { 10, 1 }, { 0, 1 } }) do
        local belt = Row(Load(case[1]), M.BELT) -- 2 leather at 90c: 1s 80c a belt
        H.same({ belt.batch, belt.cost }, { case[2], 180 }, "with " .. case[1] .. "c")
    end
end)

H.test("craft batch: a plan alone prices the rows for your gold as a whole pass does", function()
    local LEATHER = { { 90, 3 }, { 100, 5 }, { 130, 2000 } } -- dearer with each craft
    for _, to in ipairs({ 5000000, 1200, 700, 250, 0 }) do
        for _, from in ipairs({ 5000000, 450 }) do
            local texts = {}
            for i = 1, 2 do
                local FM, env = Load(from, LEATHER)
                local before, belt = FM.trade.crafts, Row(FM, M.BELT)
                local was = { belt.batch, belt.cost, belt.profit, belt.depUnit }
                env.GetMoney = function() return to end
                Plan(FM, env, i == 1 and "inputs" or "refresh")
                texts[i] = M.Text(FM, FM.trade)
                if i == 1 then
                    H.eq(FM.TimingLast == nil or FM.trade.rowsAt < env.clock, true, "the rows kept")
                    H.same({ belt.batch, belt.cost, belt.profit, belt.depUnit }, was, "the rows shown before stay as they were")
                    H.eq(FM.trade.crafts == before, to == from, "new tables only when a row changed")
                    local now = Row(FM, M.BELT)
                    H.eq(now.variants == nil or now.variants[1] == now or now.variants[2] == now, true, "a row is one of its variants")
                end
            end
            H.eq(texts[1] == texts[2], true, from .. "c, then " .. to .. "c: the rows and the plan of a whole pass")
        end
    end
end)

-- "1g 2s 3c" in copper
local function Copper(text)
    local g, s, c = text:match("(%d+)g") or 0, text:match("(%d+)s") or 0, text:match("(%d+)c") or 0
    return g * 10000 + s * 100 + c
end

H.test("craft batch: why a craft is no pick starts from its Profit", function()
    local FM = Load(5000000000) -- a pick has to bring more than any of them can
    local n = 0
    for _, tab in ipairs({ "crafts", "learn" }) do
        for _, row in ipairs(FM.trade[tab]) do
            local why = tostring(FM.trade.pickWhy[row.key]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            local brings, crafts = why:match("^one %d+h listing would bring about ([%dgsc ]+) %((%d+) crafts?, %d+%% sells, %d+%% confidence%)")
            if brings and row.craft.char ~= "Bankalt" then
                n = n + 1
                H.eq(Copper(brings) <= row.profit * crafts, true, row.key .. ": at most " .. row.profit .. "c x " .. crafts .. ": " .. why)
                H.eq(why:find(", a pick needs %d+g") ~= nil, true, "and what a pick needs: " .. why)
            end
        end
    end
    H.eq(n >= 2, true, "crafts and recipes to learn say it: " .. n)
end)
