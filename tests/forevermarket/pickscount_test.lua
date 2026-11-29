-- ForeverMarket trade/Picks.lua: "Dynamic picks count" (FRV-268), FM.PicksCount(budget, readings, most).
-- Rule: each candidate is read on its own with the whole budget (gold = what it invests, score, min = the least gold
-- it is a pick with); the plan with n places is estimated for n = 1 to most (the share is the gold left over the places
-- still open, the best score per gold with a quarter-share floor, then the gold left flows to the picks that can use
-- more). Only an n whose plan fills all n places counts: the fewest places keeping 95% of the best total, then up to 3
-- places while the plan keeps 75% of it and its largest pick takes a tenth of the budget less. The reason: spread,
-- most, all (one more place would stay empty), gold (under 1% of the budget left), small (one more adds under 5%),
-- empty (no candidate is a pick).

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Calc.lua",
    "trade/Listings.lua", "trade/Picks.lua" }
local G = 10000 -- copper per gold

local function Load()
    local FM = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    return FM
end

-- Readings from { gold, score, min } in gold
local function Readings(list)
    local out = {}
    for _, r in ipairs(list) do
        out[#out + 1] = { gold = r[1] * G, score = r[2] * G, min = (r[3] or 0) * G }
    end
    return out
end

-- Twelve candidates of 3g each, scores 0.60, 0.55, ... down to 0.05
local function Twelve()
    local list = {}
    for i = 0, 11 do list[#list + 1] = { 3, 0.60 - 0.05 * i } end
    return list
end

local function Five(gold, score)
    local list = {}
    for _ = 1, 5 do list[#list + 1] = { gold, score } end
    return list
end

-- The count rule's scenarios of FRV-268: budget (gold), readings, most, the count and the reason
local SCENARIOS = {
    { 10, { { 10, 3 }, { 10, 2.5 }, { 10, 2 }, { 10, 1 } }, nil, 3, "spread" },
    { 10, { { 10, 3 }, { 10, 1 }, { 10, 0.8 } }, nil, 1, "gold" },
    { 10, { { 10, 3 }, { 10, 1.5 }, { 10, 0.5 } }, nil, 2, "spread" },
    { 10, Five(10, 2), nil, 3, "spread" },
    { 30, Twelve(), nil, 9, "small" },
    { 12, Twelve(), nil, 4, "gold" },
    { 27.31, { { 10.018, 7.08, 10.018 } }, nil, 1, "all" },
    { 27.31, { { 1, 0.2 }, { 1, 0.2 }, { 10.018, 7.08, 10.018 } }, nil, 2, "small" },
    { 27, { { 27, 5.4 }, { 10, 3, 10 } }, nil, 2, "all" },
    { 30, { { 1, 0.3 }, { 1, 0.25 }, { 30, 3 } }, nil, 2, "gold" },
    { 10, { { 0, 0.5 }, { 0, 0.4 }, { 0, 0.3 }, { 6, 1.2 }, { 6, 0.9 } }, nil, 5, "all" },
    { 20, { { 8, 2.4 }, { 6, 1.5 }, { 4, 0.8 }, { 0.5, 0.05 }, { 0.5, 0.04 }, { 0.4, 0.03 }, { 0.3, 0.02 } }, nil, 3, "small" },
    { 30, Twelve(), 2, 2, "most" },
    { 10, {}, nil, 1, "empty" },
    { 0, { { 4, 1 } }, nil, 1, "empty" },
}

H.test("picks count: every scenario of FRV-268 gives its count and its reason", function()
    local FM = Load()
    for i, case in ipairs(SCENARIOS) do
        local n, why = FM.PicksCount(case[1] * G, Readings(case[2]), case[3])
        H.same({ n, why }, { case[4], case[5] }, string.format("scenario %d (%sg, %d readings)", i, case[1], #case[2]))
    end
end)

H.test("picks count: no readings table and a most out of range are taken as none and 1 to 12", function()
    local FM = Load()
    H.same({ FM.PicksCount(10 * G, nil) }, { 1, "empty" }, "no readings")
    local n = FM.PicksCount(30 * G, Readings(Twelve()), 40)
    H.eq(n, 9, "a most over 12 is 12")
    H.same({ FM.PicksCount(30 * G, Readings(Twelve()), 0) }, { 1, "most" }, "a most under 1 is 1")
end)
