local _, FM = ...

-- How the gear of the Upgrades tab ranks by what it gives for its price (out of trade/Upgrades.lua, FRV-1208)

local ipairs = ipairs
local pairs = pairs
local math_floor = math.floor
local math_max = math.max
local table_sort = table.sort

-- The median of a list of prices, rounded to whole copper; nil for none
function FM.MedianPrice(prices)
    local count = #prices
    if count == 0 then return nil end
    table_sort(prices)
    local median
    if count % 2 == 1 then
        median = prices[(count + 1) / 2]
    else
        median = (prices[count / 2] + prices[count / 2 + 1]) / 2
    end
    return math_floor(median + 0.5)
end

-- Cost-Benefit of rows (each with price in copper and gain, Pawn's value gained): typical = the median price
-- (rounded to whole copper); row.cbRaw = gain / (price + typical); row.cb = cbRaw as a whole % of the largest one
-- (the best row is 100, a row above 0 is at least 1). The typical price added keeps a cheap small upgrade from
-- pushing every other row down: a row far cheaper than usual is ranked by what it gives, a far dearer one by what
-- it gives per gold. The caller passes the rows after the level and rarity filters and before the name search, so
-- the search changes no number. extra (FRV-289: the set bundles, their summed prices): rows worked out with the same
-- typical price, which stays the rows' own (the extra rows' own only when there are no rows), and in the same scale of
-- 100. typical (FRV-609): the typical price to use when there are no rows (the pairs' own, FM.UpgradePairs). Returns
-- typical (nil without rows)
function FM.CostBenefit(rows, extra, typical)
    local prices = {}
    for i, row in ipairs(rows or {}) do prices[i] = row.price or 0 end
    if #prices > 0 or not typical then
        if #prices == 0 then
            for i, row in ipairs(extra or {}) do prices[i] = row.price or 0 end
        end
        typical = FM.MedianPrice(prices)
        if not typical then return nil end
    end
    local best = 0
    for _, list in ipairs({ rows, extra or {} }) do
        for _, row in ipairs(list) do
            local cost = (row.price or 0) + typical
            row.cbRaw = cost > 0 and (row.gain or 0) / cost or 0
            if row.cbRaw > best then best = row.cbRaw end
        end
    end
    for _, list in ipairs({ rows, extra or {} }) do
        for _, row in ipairs(list) do
            if best > 0 and row.cbRaw > 0 then
                row.cb = math_max(1, math_floor(row.cbRaw / best * 100 + 0.5))
            else
                row.cb = 0
            end
        end
    end
    return typical
end
