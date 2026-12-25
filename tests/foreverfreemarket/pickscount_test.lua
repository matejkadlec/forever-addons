-- ForeverFreeMarket trade/Picks.lua: "Let the plan choose the number of picks" (FRV-268), FM.PicksCount(budget, readings, most).
-- Rule: each candidate is read on its own with the whole budget (gold = what it invests, score, min = the least gold
-- it is a pick with); the plan with n places is estimated for n = 1 to most (the share is the gold left over the places
-- still open, the best score per gold with a quarter-share floor, then the gold left flows to the picks that can use
-- more). Only an n whose plan fills all n places counts: the fewest places keeping 95% of the best total, then up to 3
-- places while the plan keeps 75% of it and its largest pick takes a tenth of the budget less. The reason: spread,
-- most, all (one more place would stay empty), gold (under 1% of the budget left), small (one more adds under 5%),
-- empty (no candidate). FRV-282: when no count fills all its places, the most places any count fills ("all"), its
-- minimum score counted over the fewest places that fill them.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Picks.lua" }
local G = 10000 -- copper per gold

local function Load()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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

-- FRV-282: the maintainer's plan with Auto-refresh after five of its flips were bought (2026-11-30, 41g 20s): two small
-- flips are left, 15s and 9s of score. No count's plan fills all its places (2 places want 20s 60c each, 5 places 8s 24c
-- fill only 2), so the count was 1, "empty", and its minimum score of 41s 21c emptied the plan. The count is now the most
-- places any count fills, its minimum score that of the fewest places that fill them (the third value)
H.test("picks count: candidates no count fills every place with still make a plan (FRV-282)", function()
    local FM = Load()
    local his = { { gold = 12200, score = 1503, min = 12200 }, { gold = 1707, score = 904, min = 1707 } }
    H.same({ FM.PicksCount(412092, his) }, { 2, "all", 5 }, "both, counted over 5 places")
    -- with the Scroll of the plan before its search: three, still counted over 5 places
    his[3] = { gold = 2340, score = 1589, min = 2340 }
    H.same({ FM.PicksCount(412092, his) }, { 3, "all", 5 }, "all three")
    -- one candidate that no count takes (it needs half the budget, its score is a tenth of 1% of it): one place at the
    -- readings' own floor (12 places), so it is still judged with all the gold
    H.same({ FM.PicksCount(100 * G, Readings({ { 50, 0.1, 50 } })) }, { 1, "all", 12 }, "one place, the floor of 12")
    -- a count that fills its places gives no third value
    H.same({ FM.PicksCount(10 * G, Readings({ { 10, 3 }, { 10, 1 }, { 10, 0.8 } })) }, { 1, "gold" }, "as before")
end)

H.test("picks count: no readings table and a most out of range are taken as none and 1 to 12", function()
    local FM = Load()
    H.same({ FM.PicksCount(10 * G, nil) }, { 1, "empty" }, "no readings")
    local n = FM.PicksCount(30 * G, Readings(Twelve()), 40)
    H.eq(n, 9, "a most over 12 is 12")
    H.same({ FM.PicksCount(30 * G, Readings(Twelve()), 0) }, { 1, "most" }, "a most under 1 is 1")
end)

-- FRV-364: Crafting diversity. A reading with place (a craft of an item new to your crafted listings) takes one of
-- `free` places; the estimate skips the others once they are used, and a count is only one whose plan fills its places
H.test("picks count: at most free readings with place count, the others fill the rest", function()
    local FM = Load()
    local SIM = FM.PICKS_COUNT.Simulate
    local readings = Readings(Twelve())
    for i = 1, 12 do readings[i].place = true end
    H.same({ FM.PicksCount(30 * G, Readings(Twelve())) }, { 9, "small" }, "no limit: 9")
    H.same({ FM.PicksCount(30 * G, readings, nil, 0, nil) }, { 9, "small" }, "free nil: no limit either")
    H.same({ FM.PicksCount(30 * G, readings, nil, 0, 4) }, { 4, "all" }, "4 free places: 4, a fifth would stay empty")
    H.eq(select(2, SIM(30 * G, readings, 6, 0, 4)), 4, "the estimate of 6 places fills 4")
    -- half of them with place: two free; the plan of 6 takes the two best with place and the four best without
    for i = 1, 12 do readings[i].place = i % 2 == 1 or nil end -- 0.60, 0.50, 0.40, ... take places
    H.eq(select(2, SIM(30 * G, readings, 6, 0, 2)), 6, "6 places filled: 2 with place, 4 without")
    local total = SIM(30 * G, readings, 3, 0, 1)
    local all = Readings(Twelve())
    local expect = SIM(30 * G, { all[1], all[2], all[4] }, 3, 0)
    H.eq(math.abs(total - expect) < 1e-6, true, "1 free: 0.60 with place, then 0.55 and 0.45 without (0.50 skipped)")
    local six = {}
    for i, r in ipairs(Readings(Twelve())) do
        if i % 2 == 0 then six[#six + 1] = r end
    end
    H.same({ FM.PicksCount(30 * G, readings, nil, 0, 0) }, { FM.PicksCount(30 * G, six) },
        "none free: the count of the six without place alone")
end)
