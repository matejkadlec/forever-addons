-- ForeverFreeMarket trade/picks/Kept.lua "the smallest score out of scope", trade/picks/Plan.lua: what "Also good, but out of
-- scope" lists goes by no pick of the plan (FRV-1141).
-- Rules (the maintainer's, 2026-12-26):
--   * his case: with Might of the Timbermaw (+8g 93s) as the plan's only pick only 2 of 6 crafts were listed, as a row there
--     needed 1% of one pick's share, and one pick's share was the whole budget
--   * a row out of scope needs the smallest score any plan asks for: 1% of the budget over 12 picks, at least 2s, whatever
--     the number of picks is. The plan's own picks need what they needed: the plan stays as it is
--   * one that is no pick by the plan's own minimum alone says so: "the plan earns more per time without it", in the list and
--     in the tooltips of Craft, Flip and Learn
--   * so taking an item away never makes the whole list longer (but for one refused by its share of the budget, which grows)

local H = require("harness")
local F = require("fixtures")
local Plans = require("randomplans")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G, S = 10000, 100
local MIGHT, BRACERS, CLOAK, GLOVES, HELM, BOOTS = "201", "202", "203", "204", "205", "206"
local WITHOUT = "Not in the plan: the plan earns more per time without it."

local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3], f[9] = B(10000), B(50), B(360)
        f[10], f[11], f[22] = B(perInterval), B(3), B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- His case: 145g 52s of budget, one pick; the Might costs 70g and brings 8g 93s, the others are small
local function World()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1616900 end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.SuffixUnknown = function() return false end
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tableInvestPicks = false, 1
    local w = { FM = FM, env = env, rows = {} }
    local ladders = {}
    for i, e in ipairs({ { MIGHT, 70 * G, 89300 }, { BRACERS, 60 * S, 30 * S }, { CLOAK, 55 * S, 27 * S }, { GLOVES, 60 * S, 15 * S },
        { HELM, 70 * S, 17 * S }, { BOOTS, 50 * S, 13 * S } }) do
        local key, cost, sell = e[1], e[2], math.floor((e[2] + e[3]) / 0.95)
        w.rows[i] = { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" }, learned = true,
            sell = sell, usual = sell, cost = cost, profit = sell * 0.95 - cost, qty = 50, own = 0, sold12 = 200,
            parts = { { key = "9" .. key, n = 1, unit = cost, src = "ah" } } }
        ladders["9" .. key], ladders[key] = { { cost, 100000 } }, { { sell + 1, 50 } }
        FM.R().items[key] = { d = Records(8) }
    end
    local view = { Get = function(key) return ladders[key] and { ladder = ladders[key], qty = 50, own = 0 } or nil end }
    local replan = FM.ReplanPicks
    FM.ReplanPicks = function(edited, _, ...) return replan(edited, view, ...) end
    -- A new plan without the items in `without`, shown in the table
    function w.Plan(without)
        FM.IsExcluded = function(key) return without and without[key] or false end
        local out, ready = { crafts = w.rows }, false
        FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, set = FM.KeptSetPicks() },
            function() ready = true end)
        env.FlushTimers()
        H.eq(ready, true, "the plan is there")
        out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
        FM.R().last, FM.trade, FM.sources = { t = env.clock, fp = {} }, out, { profs = {} }
        return out
    end
    return w
end

local function Text(reason) return (tostring(reason):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The plan, then what is out of scope: "201 | 202 10, 203 10"; numbers: with what a row shows
local function Shape(out, numbers)
    local plan, extra = {}, {}
    for _, p in ipairs(out.picks) do
        local text = p.key
        if numbers then
            text = string.format("%s x%s %.0f %+.0f %.4f %s", p.key, tostring(p.amount), p.invest or 0, p.expected or 0, p.score or 0,
                Text(p.reasons[1][2]))
        end
        table.insert(p.extra and extra or plan, text)
    end
    table.sort(extra)
    return table.concat(plan, ", ") .. " | " .. table.concat(extra, ", ")
end

local function PickOf(out, key)
    for _, p in ipairs(out.picks) do if p.key == key then return p end end
end

H.test("out of scope: his case, beside the one big pick all five small crafts are listed", function()
    local w = World()
    local out = w.Plan()
    H.eq(Shape(out), "201 | 202, 203, 204, 205, 206", "the Might is the plan, the others out of scope")
    for _, key in ipairs({ GLOVES, HELM, BOOTS }) do
        H.eq(Text(PickOf(out, key).reasons[1][2]), WITHOUT, key .. ": under what the plan asks for, and says so")
        H.eq(PickOf(out, key).score < 0.01 * out.pickBudget, true, key .. ": under 1% of the one pick's share")
        H.eq(Text(out.pickWhy[key] or out.pickRank[key] or ""):find("does not", 1, true), nil, key .. ": no reason of its own against it")
    end
    -- the smallest score out of scope: 1% of the budget over 12 picks, at least 2s
    H.eq(PickOf(out, BOOTS).score >= math.max(2 * S, 0.01 * out.pickBudget / 12), true, "over the smallest of any plan")
end)

H.test("out of scope: an item taken away never makes the list longer, his case item by item", function()
    local w = World()
    local all, without = #w.Plan().picks, {}
    for _, key in ipairs({ MIGHT, BRACERS, CLOAK, GLOVES, HELM }) do
        without[key] = true
        local n = #w.Plan(without).picks
        H.eq(n, all - 1, "without " .. key .. " one less")
        all = n
    end
end)

H.test("out of scope: a new plan, your number and its reset give the same rows", function()
    local w = World()
    local FM, env = w.FM, w.env
    local out = w.Plan()
    local rows = Shape(out, true)
    H.eq(Shape(w.Plan(), true), rows, "Refresh drops none")
    out = FM.trade
    for _, key in ipairs({ GLOVES, BRACERS }) do
        local amount = PickOf(out, key).amount
        H.same({ FM.SetPickAmount(key, 3) }, { true }, key .. ": your 3")
        env.FlushTimers()
        H.same({ PickOf(out, key).extra, PickOf(out, key).amount }, { true, 3 }, "out of scope with your number")
        H.same({ FM.SetPickAmount(key, nil) }, { true }, "reset")
        env.FlushTimers()
        H.same({ PickOf(out, key).extra, PickOf(out, key).amount }, { true, amount }, "its own number back, still listed")
        H.eq(Shape(out, true), rows, key .. ": as the plan had it")
    end
    -- the light pass judges them the same (FM.LightPass, trade/calc/Light.lua: its context for a plan without picks of yours)
    local only = {}
    for _, p in ipairs(out.picks) do if p.extra then only[p.key] = true end end
    local again, ready = { crafts = w.rows }, false
    local view = { Get = function(key)
        for _, row in ipairs(w.rows) do
            if key == row.key then return { ladder = { { row.sell + 1, 50 } }, qty = 50, own = 0 } end
            if key == "9" .. row.key then return { ladder = { { row.cost, 100000 } }, qty = 50, own = 0 } end
        end
    end }
    FM.ComputePicks(again, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
        set = { FM.PlanPin(out.picks[1], 1, env.clock) }, dynamic = false, slots = out.pickSlots, minSlots = out.pickMinSlots,
        formula = out.pickFormula, light = { only = only, stock = {}, after = {}, share = out.pickShare, places = out.pickPlaces, changed = {},
        beats = 1 } }, function() ready = true end)
    env.FlushTimers()
    H.eq(ready, true, "read again")
    H.eq(Shape(again), Shape(out), "the light pass lists the same")
end)

H.test("out of scope: a candidate taken away adds no item to the plan and the list, on random markets", function()
    -- what a bigger share of the budget lets in is no matter of the list: a craft that costs more than one pick's share
    local SHARE = { "does not pay for it", "no craft earns its margin with the materials" }
    local runs, under, bad = 0, 0, {}
    for seed = 1, tonumber(os.getenv("RANDOM_RUNS")) or 45 do
        local w, out = Plans.FreshPlan(seed)
        local FM, before, list = w.FM, {}, {}
        for _, p in ipairs(out.picks) do
            before[p.key], list[#list + 1] = true, p.key
            if p.extra and Text(p.reasons[1][2]) == WITHOUT then under = under + 1 end
        end
        for _, gone in ipairs(#list < 20 and list or {}) do
            FM.IsExcluded = function(key) return key == gone end
            local again, ready = { crafts = w.crafts }, false
            FM.ComputePicks(again, { view = w.view, sources = { profs = {} }, now = w.env.clock, nowMinutes = NOW_MINUTES }, function() ready = true end)
            w.env.FlushTimers()
            H.eq(ready, true, "planned again")
            runs = runs + 1
            for _, p in ipairs(again.picks) do
                local why, share = Text(out.pickWhy[p.key]), false
                for _, text in ipairs(SHARE) do share = share or why:find(text, 1, true) ~= nil end
                if not (before[p.key] or share) then
                    bad[#bad + 1] = string.format("seed %d without %s: %s is new (%s)", seed, gone, p.key, why)
                end
            end
        end
    end
    H.eq(table.concat(bad, "\n"), "", "new items")
    H.eq(runs > 50 and under > 0, true, "it met something: " .. runs .. " runs, " .. under .. " under the plan's own minimum")
end)
