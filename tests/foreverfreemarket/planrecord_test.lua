-- ForeverFreeMarket trade/picks/: the whole plan of a fixed market against the one recorded before FRV-1220 changed how a trial is
-- kept: every pick with its order, amounts, coppers, materials and reasons, and why the other candidates are none.
-- Rules:
--   * a change that only makes the plan faster gives the same text, in fixtures/plan_picks.txt
--   * the market uses every part of a trial but a camp station's time (campstation_test.lua): units you hold, a vendor's, ladders
--     that climb, a material counted at its price of the last hours, spare units of a run, one recipe's cooldown, a material
--     cheaper to buy, one that runs out, a pick with your max price; beside the crafts a flip, and two crafts that are no pick:
--     one that earns nothing, one with too little of a material listed
--   * a trial has only the parts something was written into, and an empty part in its place is written by nobody
-- A change that is meant to plan otherwise records it again and reads the fixture's diff:
--   RECORD_PLAN=1 lua5.1 tests/run.lua tests/foreverfreemarket/planrecord_test.lua

local H = require("harness")
local F = require("fixtures")
local Market = require("passmarket")

local FIXTURE = "tests/fixtures/plan_picks.txt"
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/CooldownData.lua",
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Cooldowns.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local LEATHER, HIDE, PEARL, SCALE, SALT, DYE = "900", "901", "902", "903", "905", "906"
local CURED, THREAD, BAR, PATCH, RARE = "910", "911", "912", "913", "914"
local FLIP = "301"
local MOONCLOTH = 18560 -- a recipe with a cooldown of its own (cooldowns_test.lua)

-- { price of the last hours, the AH's ladder }
local MATERIALS = {
    [LEATHER] = { 100, { { 60, 30 }, { 95, 60 }, { 120, 400 }, { 200, 5000 } } },
    [HIDE] = { 1000, { { 1000, 8 }, { 1150, 20 }, { 1400, 60 }, { 2600, 500 } } },
    [PEARL] = { 310, { { 250, 12 }, { 300, 25 }, { 390, 700 } } },
    [SCALE] = { 700, { { 700, 9 } } },
    [CURED] = { 1500, { { 1300, 4 }, { 1700, 10 }, { 2100, 300 } } },
    [THREAD] = { 60, { { 60, 12 }, { 150, 10 }, { 400, 90 } } },
    [BAR] = { 9000, { { 9000, 3 }, { 9900, 40 } } },
    [PATCH] = { 80, { { 80, 2000 } } },
    [RARE] = { 5000, { { 5000, 2 } } },
}
-- The flip: a few units far under the usual price
local FLIP_USUAL, FLIP_LADDER = 10000, { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }
local VENDOR = { [SALT] = 50, [DYE] = 35, [PEARL] = 380 }
local OWNED = { [LEATHER] = 25, [HIDE] = 3, [CURED] = 2, [DYE] = 4, ["203"] = 1 }

local function Part(key, n, extra)
    local part = { key = key, n = n, unit = MATERIALS[key] and MATERIALS[key][2][1][1] or VENDOR[key], src = VENDOR[key] and "vendor" or "ah" }
    for k, v in pairs(extra or {}) do part[k] = v end
    return part
end

-- The intermediates: how each is made
local function Cured(n)
    return Part(CURED, n, { src = "craft", makes = 1, secs = 3, recipe = "Cured Hide", parts = { Part(HIDE, 1), Part(SALT, 3) } })
end
local function Thread(n)
    return Part(THREAD, n, { src = "craft", makes = 3, secs = 2, recipe = "Thread", parts = { Part(LEATHER, 2), Part(DYE, 1) } })
end
local function Bar(n)
    return Part(BAR, n, { src = "craft", makes = 1, recipe = "Bar", spell = MOONCLOTH, parts = { Part(HIDE, 4), Part(PEARL, 2) } })
end
local function Patch(n) -- the AH sells it cheaper than its leather
    return Part(PATCH, n, { craftAlt = { makes = 1, secs = 3, recipe = "Patch", parts = { Part(LEATHER, 1) } } })
end
local function Rare(n) -- its scales run out after nine
    return Part(RARE, n, { src = "craft", makes = 1, secs = 3, recipe = "Rare Scale", parts = { Part(SCALE, 3) } })
end

-- { key, what it sells at, buyers per 6 hours, made per craft, parts }
local function Products()
    return {
        { "201", 5200, 40, 1, { Part(LEATHER, 8), Cured(1), Part(SALT, 2) } },
        { "202", 2300, 60, 1, { Part(PEARL, 2), Thread(1), Part(LEATHER, 3) } },
        { "203", 9800, 27, 1, { Cured(2), Thread(4), Part(HIDE, 1) } },
        { "204", 26000, 27, 1, { Bar(1), Part(LEATHER, 10) } },
        { "205", 900, 200, 2, { Patch(4), Part(LEATHER, 5) } },
        { "206", 11000, 27, 1, { Rare(1), Part(PEARL, 1) } },
        { "207", 1500, 90, 1, { Part(LEATHER, 6), Part(DYE, 2) } },
        { "208", 4100, 27, 1, { Part(HIDE, 2), Part(PEARL, 1) } },
        { "209", 24000, 27, 1, { Bar(1), Part(PEARL, 3) } },
        { "210", 500, 60, 1, { Part(LEATHER, 10) } }, -- no pick: it earns nothing
        { "211", 30000, 27, 1, { Part(SCALE, 10) } }, -- no pick: nine scales are listed
    }
end

-- An item's records: 12 deep scans, two hours apart
local function Records(price, sold)
    local list = {}
    for i = 11, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 120)
        f[2], f[3], f[9] = B(price), B(50), B(120)
        f[10], f[11], f[22] = B(sold), B(3), B(sold)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The Flip tab's row of the flip (trade/calc/FlipRule.lua)
local function Flip(FM)
    local st = { u72 = FLIP_USUAL, buyers = 108, listed72 = 60, swing = 0.3, fresh = true, conf = 0.8, floor = 100 }
    local row = FM.FlipRule(FLIP_LADDER, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = FLIP, st, row.U, 60, 0, 54
    return row
end

-- The market's plan with these settings, made on a new AddOn
local function Plan(settings)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.date = function(format, t) return os.date("!" .. format, t) end -- UTC: the reasons name times, the record is the same on every machine
    env.GetMoney = function() return 3000000 end
    FM.Owned = function(key) local n = OWNED[key] or 0 return n, n, n, n end
    FM.VendorUnit = function(key) if VENDOR[key] then return VENDOR[key], { where = "Vendor Vic, Town" } end return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return 5 * (n or 1) end
    for key, value in pairs(settings) do FM.GetSettings()[key] = value end
    local ladders, crafts, r = {}, {}, FM.R()
    for key, m in pairs(MATERIALS) do ladders[key], r.items[key] = m[2], { d = Records(m[1], 100) } end
    for i, p in ipairs(Products()) do
        local key, sell, sold, makes, parts = unpack(p)
        local cost = 0
        for _, part in ipairs(parts) do cost = cost + part.n * part.unit end
        crafts[i] = { key = key, craft = { makes = makes, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking",
            learned = true, char = FM.PlayerName() }, learned = true, sell = sell, usual = sell, cost = cost / makes,
            profit = sell * makes * 0.95 - cost, qty = 50, own = 0, sold12 = sold * 2, parts = parts }
        ladders[key], r.items[key] = { { sell, 50 } }, { d = Records(sell, math.ceil(sold / 3)) }
    end
    ladders[FLIP], r.items[FLIP] = FLIP_LADDER, { d = Records(FLIP_USUAL, 27) }
    -- your own pick, its leather for at most 95 copper: what is not listed at that counts at it
    FM.SaveSetPick("207", { n = 40, from = "craft", added = true, prices = { [LEATHER] = 95 } })
    local view = { t = env.clock, Get = function(key)
        if not ladders[key] then return nil end
        local copy, qty = {}, 0
        for i, level in ipairs(ladders[key]) do copy[i], qty = { level[1], level[2] }, qty + level[2] end
        return { ladder = copy, qty = qty, own = 0 }
    end }
    local out, done = { crafts = crafts, flips = { Flip(FM) } }, nil
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, set = FM.KeptSetPicks() },
        function(err) done = err or true end)
    env.FlushTimers()
    H.eq(done, true, "the plan was made")
    return out, FM
end

local PLANS = {
    { "three picks, profit per gold", { tablePicksDynamic = false, tablePicksFormula = "ppg", tableInvestPicks = 3 } },
    { "the plan's own number of picks", { tablePicksDynamic = true, tablePicksFormula = "optimized" } },
    { "a budget of 8g, profit per hour", { tablePicksDynamic = false, tablePicksFormula = "pph", tableInvestPicks = 6,
        tableInvestManual = true, tableInvestPctOn = false, tableInvestAmount = 80000 } },
}

-- What a plan says, a line per field of a pick and one for every other field of the plan
local function Lines()
    local lines = {}
    for _, plan in ipairs(PLANS) do
        lines[#lines + 1] = "== " .. plan[1]
        local out, FM = Plan(plan[2])
        for i, pick in ipairs(out.picks) do
            local fields = {}
            for field in pairs(pick) do fields[#fields + 1] = field end
            table.sort(fields)
            for _, field in ipairs(fields) do
                if type(pick[field]) ~= "function" then
                    lines[#lines + 1] = string.format("pick %d %s = %s", i, field, Market.ValueText(pick[field]))
                end
            end
        end
        for _, field in ipairs(FM.PICK_FIELDS) do
            if field ~= "picks" and field ~= "pickAt" then lines[#lines + 1] = field .. " = " .. Market.ValueText(out[field]) end
        end
    end
    return lines
end

H.test("plan record: the plan of a fixed market is the recorded one", function()
    local lines = Lines()
    if os.getenv("RECORD_PLAN") == "1" then
        local file = assert(io.open(FIXTURE, "w"))
        file:write(table.concat(lines, "\n"), "\n")
        file:close()
    end
    local n = 0
    for line in io.lines(FIXTURE) do
        n = n + 1
        if line ~= lines[n] then
            local at = 1
            while lines[n] and line:sub(at, at) == lines[n]:sub(at, at) do at = at + 1 end
            local from = math.max(1, at - 60)
            error(string.format("line %d (%s): recorded ...%s, now ...%s", n, line:match("^[^=]*"), line:sub(from, at + 60),
                lines[n] and lines[n]:sub(from, at + 60) or "nothing"), 0)
        end
    end
    H.eq(#lines, n, "lines")
end)

H.test("plan record: the recorded market uses the parts of a trial", function()
    local file = assert(io.open(FIXTURE))
    local text = file:read("*a")
    file:close()
    for what, part in pairs({ ["units you hold"] = "stock=%d", ["a vendor's"] = "vendor=%d", ["your max price, nothing listed at it"] = "short=%d",
        ["crafted on the way"] = "craft=%d", ["why it is crafted"] = "craftWhy={at=", ["why it is bought"] = "buyWhy={at=",
        ["its cooldown"] = "cooldown=its cooldown is used", ["what ran out"] = "buyWhy={missing=",
        ["a flip"] = "kind = flip" }) do
        H.eq(text:find(part) ~= nil, true, what)
    end
end)

H.test("plan record: a trial has the parts something was written into, the empty ones stay empty", function()
    local FM = Market.Load()
    local plan = FM.PicksPlan
    local trial = plan.NewTrial()
    H.eq(next(trial), nil, "a new one has none")
    plan.TrialAdd(trial, "used", "900", 3)
    plan.TrialAdd(trial, "used", "900", 2)
    plan.TrialPut(trial, "top", "900", 95)
    H.same(trial, { used = { ["900"] = 5 }, top = { ["900"] = 95 } }, "two parts")
    H.eq(next(plan.EMPTY), nil, "what a missing part is read as")
    local out, planned = Plan(PLANS[1][2])
    H.eq(#out.picks > 0, true, "(a plan)")
    H.eq(next(planned.PicksPlan.EMPTY), nil, "after a plan too")
end)
