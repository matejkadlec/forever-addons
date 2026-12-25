-- ForeverFreeMarket's Profit tab: the percent of a dot (FRV-284), trade/Performance.lua (FM.PerfPercent, FM.PerfSeries).
-- Rules:
--   * a dot's % = its change against the AH result before it: the grey "since" amount of its tooltip less its change
--     (the maintainer's 11/30: +18g 59s 1c on 206g 40s 56c = +9.0%; 11/29: +7g 69s 94c on 198g 70s 62c = +3.9%)
--   * a loss the same way, with its minus
--   * no % where the result before is 0 or less: the first dot (growth from nothing has no percentage, it is not
--     100%) and any dot after a result at or under 0; the line then shows the change alone
--   * Daily, Weekly and Monthly alike
--   * until 1.82 (FRV-17) the % was of the dot's capital: all that was spent on the AH by the dot plus the result
--     before; nothing of it is left in the series

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Worth.lua", "scan/Characters.lua",
    "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua" }
local NOW = 1795100000 -- epoch seconds
local DAY = 86400
local CLOTH, CLOTH_NAME = 2592, "Wool Cloth"

-- A session of the character "Ada" on a new install; her bags hold a hearthstone (nothing from the AH)
local function Session()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    env.GetMoney = function() return 50000 end
    FM.InitializeSavedData()
    FM.FairPrice = function() return nil end
    FM.Deposit = function() return 0 end
    FM.BagIndex = function() return { [6948] = { all = 1, free = 1 } } end
    local r = FM.R()
    r.names[tostring(CLOTH)] = CLOTH_NAME
    return FM, env, r
end

-- A sale's mail read at t: money = the sale's total, no cut and no deposit (an item never bought on the AH: all profit)
local function Sale(FM, r, t, name, money)
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(t - 60), "Ada", "seller", name, "Buyer", B(1), B(money),
        B(money), B(0), B(0), FM.Stamp(t) }, ",")
end

local function Buy(r, t, id, qty, total)
    r.buys = r.buys or {}
    r.buys[#r.buys + 1] = string.format("%d,%d,%d,%d,%s", t, id, qty, total, "Ada")
end

-- The dot whose period holds t
local function DotAt(series, t)
    for _, p in ipairs(series.periods) do
        if p.from <= t and t < p.to then return p end
    end
    return nil
end

---------------------------------------------------------------- the rule

H.test("profit percent: a dot's change against the AH result before it; none where that is 0 or less", function()
    local FM = Session()
    local P, T = FM.PerfPercent, FM.PerfPercentText
    -- the maintainer's two days (1.79.6, All characters, Daily): +0.9% and +0.4% of the capital before
    H.eq(T(P(185901, 2064056)), "+9.0%", "11/30: +18g 59s 1c on 206g 40s 56c")
    H.eq(T(P(76994, 1987062)), "+3.9%", "11/29: +7g 69s 94c on 198g 70s 62c")
    H.eq(T(P(-2100, 100000)), "-2.1%", "a loss with its minus")
    H.eq(P(55058, 0), nil, "the first dot: growth from nothing has no percentage")
    H.eq(T(P(55058, 0)), "", "so its line shows the change alone")
    H.eq(P(10000, -5000), nil, "after a result under 0: none")
    H.eq(P(-10000, -5000), nil, "a loss after a result under 0: none either")
    H.eq(P(nil, 100), nil, "no change: none")
end)

H.test("profit percent: the series sets each dot against the result before it, Daily, Weekly and Monthly", function()
    local FM, env, r = Session()
    -- the maintainer's days, four days back to yesterday: his first dot, the rest up to 198g 70s 62c, his 11/29, 11/30
    Sale(FM, r, NOW - 5 * DAY, "Old Sword", 55058)
    Sale(FM, r, NOW - 4 * DAY, "Old Shield", 1987062 - 55058)
    Sale(FM, r, NOW - 3 * DAY, "Old Helm", 76994)
    Sale(FM, r, NOW - 2 * DAY, "Old Boots", 185901)
    -- yesterday: a loss that takes the result under 0 (bought for 500g, sold for 200g)
    Buy(r, NOW - DAY - 600, CLOTH, 1, 5000000)
    Sale(FM, r, NOW - DAY, CLOTH_NAME, 2000000)
    -- today: a gain after a result under 0
    Sale(FM, r, NOW - 60, "Old Ring", 100000)

    local series = FM.PerfSeries("day", NOW, "char")
    local first = DotAt(series, NOW - 5 * DAY)
    H.eq(first, series.periods[1], "tracking starts with the first sale")
    H.same({ first.change, first.pct }, { 55058, nil }, "the first dot: its change, no %")
    H.eq(DotAt(series, NOW - 3 * DAY).change, 76994, "11/29's change")
    H.eq(FM.PerfPercentText(DotAt(series, NOW - 3 * DAY).pct), "+3.9%", "11/29: +3.9%")
    H.eq(DotAt(series, NOW - 2 * DAY).value, 2064056 + 185901, "11/30's since amount")
    H.eq(FM.PerfPercentText(DotAt(series, NOW - 2 * DAY).pct), "+9.0%", "11/30: +9.0%")
    local loss = DotAt(series, NOW - DAY)
    H.eq(loss.change, -3000000, "yesterday: sold 300g under what it cost")
    H.eq(FM.PerfPercentText(loss.pct), "-133%", "a loss against the result before, with its minus")
    local today = series.periods[#series.periods]
    H.eq(today.value - today.change < 0, true, "today starts under 0")
    H.same({ today.change, today.pct }, { 100000, nil }, "a gain after a result under 0: no %")
    H.eq(series.spends, nil, "the capital is gone from the series")

    -- Weekly and Monthly: the same rule on their own periods
    for _, mode in ipairs({ "week", "month" }) do
        local s = FM.PerfSeries(mode, NOW, "char")
        local before = 0
        for i, p in ipairs(s.periods) do
            local want = before > 0 and p.change / before * 100 or nil
            H.eq(p.pct, want, mode .. " dot " .. i .. ": its change against the result before it")
            before = p.value
        end
        H.eq(s.periods[1].pct, nil, mode .. ": the first dot has no %")
    end
    H.eq(env.clock, NOW, "the clock did not move")
end)

-- Review round 2 of PR 119: Daily shows 30 dots; once tracking is older, the AH result before the first dot shown
-- (series.before) is the base of its percent and part of the corner's amount, so the % never restarts with the range
H.test("profit percent: a range that starts after tracking sets its dots against the whole AH result before them", function()
    local FM, env, r = Session()
    Sale(FM, r, NOW - 40 * DAY, "Old Sword", 100000)  -- before the 30 days shown
    Sale(FM, r, NOW - 35 * DAY, "Old Shield", 50000)
    Sale(FM, r, NOW - 29 * DAY, "Old Helm", 20000)    -- the first day shown
    Sale(FM, r, NOW - 5 * DAY, "Old Boots", 30000)
    local series = FM.PerfSeries("day", NOW, "char")
    H.eq(#series.periods, 30, "thirty dots")
    H.eq(series.before, 150000, "the AH result before them: 15g")
    local first = series.periods[1]
    H.same({ first.change, first.value }, { 20000, 20000 }, "the first dot shown: its change, the values count from it")
    H.eq(FM.PerfPercentText(first.pct), "+13%", "2g on the 15g before it, not \"no %\"")
    H.eq(FM.PerfPercentText(DotAt(series, NOW - 5 * DAY).pct), "+18%", "3g on the 17g before it")
    H.eq(series.since > NOW - 40 * DAY - 120 and series.since <= NOW - 40 * DAY, true,
        "the corner counts since the start of tracking: the first sale's mail (its minute)")
    H.eq(series.before + series.periods[#series.periods].value, 200000, "the corner's amount at the last dot: all 20g")
    H.eq(series.change, 50000, "the header: the AH result over the days shown")
    -- Weekly (26 weeks) and Monthly (12 months) hold all of it: nothing before them
    H.eq(FM.PerfSeries("week", NOW, "char").before, 0, "Weekly: the range holds all of tracking")
    H.eq(FM.PerfSeries("month", NOW, "char").before, 0, "Monthly too")
    H.eq(env.clock, NOW, "the clock did not move")
end)
