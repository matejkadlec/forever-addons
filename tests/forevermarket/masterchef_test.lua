-- ForeverMarket: the Legacy perk Master Chef in what a Cooking craft makes (FRV-412; trade/Legacy.lua, trade/Sources.lua
-- FM.BuildSources, core/Core.lua FM.CraftYield, trade/Calc.lua, trade/Picks.lua, ui/RowTips.lua).
-- Rules:
--   * a Cooking craft makes makes + 0.10 x rank on average (an extra result counts as one more unit): craft.yield, with
--     the rank of the recipe's character (the logged-in one's now, another character's newest saved rank, 0 for one
--     never read); craft.makes stays the sure, whole number; a recipe of another profession never changes
--   * values per unit (the cost, the profit per craft and per unit, the break-even) take the average; the crafts of a
--     plan's units are ceil(units / average) and its materials those of that many crafts; the units stay whole
--   * rank 0: every number as before; "about N crafts" and the grey line ("With your Legacy perk Master Chef (3/5): 1.3
--     per craft on average") only above it
-- Whether a recipe that makes several gets one more unit or its whole result again is the in-game test's job.

local H = require("harness")

local NOW_MINUTES = 400000 -- minutes since FM.EPOCH
local ME, ALT = "Player-1-0000000A", "Player-1-0000000B"

---------------------------------------------------------------- the yield of a recipe (FM.BuildSources)

local SOURCE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "trade/Legacy.lua",
    "trade/Sources.lua" }

local function Recipe(itemId)
    return { itemId = itemId, learned = true, reagents = { { id = 2672, n = 1 } } }
end

-- Tester (logged in, Master Chef at `rank`) cooks Roast Boar and makes Belts; Bankalt (rank `altRank` in its saved
-- history, none when nil) alone cooks Boar Ribs
local function Sources(rank, altRank)
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.UnitName = function() return "Tester" end
    env.UnitNameUnmodified = function() return "Tester" end
    env.UnitGUID = function() return ME end
    env.UnitLevel = function() return 60 end
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    env.C_TooltipInfo = { GetItemByID = function() return nil end }
    FM.InitializeSavedData()
    FM.LegacyRankNow = function(perk) return perk == "masterChef" and rank or 0 end
    local r = FM.R()
    r.charInfo.Tester = { guid = ME }
    r.charInfo.Bankalt = { guid = ALT, full = "Bankalt Alt", class = "MAGE", level = 40, seen = env.clock - 100 }
    if altRank then r.legacy = { Bankalt = { masterChef = { { env.clock - 5000, 1 }, { env.clock - 1000, altRank } } } } end
    env.ForeverArtisanCookingDB = { chars = {
        ["Tester--0000000A"] = { skill = 200, skillMax = 225, recipes = { ["Roast Boar"] = Recipe(3001) } },
        ["Bankalt--0000000B"] = { skill = 200, skillMax = 225, recipes = { ["Boar Ribs"] = Recipe(3002) } },
    } }
    env.ForeverArtisanLeatherworkingDB = { chars = {
        ["Tester--0000000A"] = { skill = 200, skillMax = 225, recipes = { ["Belt"] = Recipe(3003) } },
    } }
    return FM, FM.BuildSources()
end

local function Near(got, want, what)
    H.eq(math.abs((got or -1) - want) < 1e-6, true, what .. ": " .. tostring(got) .. " for " .. tostring(want))
end

H.test("master chef: a Cooking craft makes 0.1 more per rank on average, of the recipe's own character", function()
    local _, s = Sources(3, 5)
    local boar, ribs, belt = s.byKey["3001"], s.byKey["3002"], s.byKey["3003"]
    H.same({ boar.makes, boar.chefRank }, { 1, 3 }, "makes stays 1, the rank is the logged-in character's")
    Near(boar.yield, 1.3, "Roast Boar, rank 3")
    H.same({ ribs.char, ribs.chefRank }, { "Bankalt", 5 }, "Boar Ribs: Bankalt's newest saved rank")
    Near(ribs.yield, 1.5, "Boar Ribs, rank 5")
    H.same({ belt.yield, belt.chefRank, belt.makes }, { nil, nil, 1 }, "Leatherworking never changes")
    local _, s0 = Sources(0, nil)
    H.same({ s0.byKey["3001"].yield, s0.byKey["3002"].yield }, { nil, nil }, "rank 0, and a character never read: none")
end)

H.test("master chef: the grey line names the rank and the average, another character's by its name", function()
    local FM, s = Sources(3, 5)
    H.eq(FM.MasterChefText(s.byKey["3001"]), "With your Legacy perk Master Chef (3/5): 1.3 per craft on average", "yours")
    H.eq(FM.MasterChefText(s.byKey["3002"]), "With Bankalt's Legacy perk Master Chef (5/5): 1.5 per craft on average",
        "Bankalt's recipe")
    H.eq(FM.MasterChefText(s.byKey["3003"]), nil, "a recipe of another profession: none")
    H.eq(FM.MasterChefText({ makes = 1 }), nil, "rank 0: none")
end)

H.test("master chef: the crafts of n units are ceil(n / average), a whole number never one more", function()
    local FM = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "trade/Legacy.lua" })
    local function Craft(rank) return { makes = 1, yield = rank > 0 and FM.MasterChefYield(1, rank) or nil } end
    H.same({ FM.CraftRunsFor(Craft(0), 30), FM.CraftRunsFor(Craft(3), 30), FM.CraftRunsFor(Craft(5), 30) }, { 30, 24, 20 },
        "30 units at ranks 0, 3 and 5")
    H.eq(FM.CraftRunsFor(Craft(3), 13), 10, "13 units at 1.3 are 10 crafts, not 11 (1.3 x 10 in floating point)")
    H.same({ FM.CraftYieldAverage(Craft(0)), FM.CraftYieldAverage(Craft(3)) }, { false, true }, "average only with the perk")
    H.eq(FM.CraftYield({ makes = 2 }), 2, "without the perk: makes")
end)

---------------------------------------------------------------- per unit and per craft (trade/Calc.lua)

local CALC_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Places.lua", "trade/Legacy.lua", "trade/Calc.lua" }

-- A Cooking craft at a rank that sells at 1s from one material of 30c
local function CookRow(FM, rank)
    local craft = { key = "3001", makes = 1, prof = "Cook", profName = "Cooking", recipe = "Roast Boar", learned = true,
        reagents = { { key = "2672", n = 1 } } }
    if rank > 0 then craft.yield, craft.chefRank = FM.MasterChefYield(1, rank), rank end
    return { key = "3001", craft = craft, sell = 100, cost = 30, parts = { { key = "2672", n = 1, unit = 30, src = "ah" } } }
end

H.test("master chef: the profit per craft and the break-even per unit at the average, rank 0 as before", function()
    local FM = H.LoadAddon("addons/ForeverMarket", CALC_FILES)
    FM.InitializeSavedData()
    local r0, r3, r5 = FM.DeriveCraft(CookRow(FM, 0)), FM.DeriveCraft(CookRow(FM, 3)), FM.DeriveCraft(CookRow(FM, 5))
    Near(r0.profit, 100 * 0.95 - 30, "rank 0: one unit a craft")
    Near(r3.profit, 100 * 1.3 * 0.95 - 30, "rank 3: 1.3 units a craft")
    Near(r5.profit, 100 * 1.5 * 0.95 - 30, "rank 5: 1.5 units a craft")
    Near(r0.breakEven, 30 / 0.95, "rank 0: 30c a unit before the cut")
    Near(r5.breakEven, 20 / 0.95, "rank 5: 20c a unit before the cut")
    Near(r5.p1g, r5.profit / 30 * 10000, "profit per 1g of materials")
end)

H.test("master chef: a crafted Cooking material costs its materials over the average, for ceil(n / average) crafts", function()
    local FM = H.LoadAddon("addons/ForeverMarket", CALC_FILES)
    FM.InitializeSavedData()
    FM.VendorUnit = function() return nil end
    local view = { noRef = true, Get = function(key)
        if key == "2672" then return { ladder = { { 30, 100000 } }, qty = 100000, own = 0 } end
        return nil
    end }
    local function Unit(rank)
        local craft = CookRow(FM, rank).craft
        return FM.MaterialUnit("3001", 30, view, 0, { ["3001"] = craft })
    end
    local m0, m3, m5 = Unit(0), Unit(3), Unit(5)
    H.same({ m0.src, m3.src, m5.src }, { "craft", "craft", "craft" }, "crafted, none on the AH")
    Near(m0.unit, 30, "rank 0")
    Near(m3.unit, 30 / 1.3, "rank 3")
    Near(m5.unit, 20, "rank 5")
    H.same({ m0.makes, m5.makes }, { 1, 1.5 }, "its units a craft: the average, for the plan's runs")
end)

---------------------------------------------------------------- the plan (trade/Picks.lua)

local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/Legacy.lua", "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua", "ui/RowTips.lua" }
local B = require("fixtures").Base36

-- Four deep scan records 6h apart, 45 units bought in each: 180 buyers a day, 60 in 8h, a first batch of 30
local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(45), B(3)
        f[22] = B(45)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The plan of Roast Boar (sells at 1g, one material of 30c a craft; C/24h 120: the share of 25% is 30) at a rank
local function Plan(rank)
    local FM, env = H.LoadAddon("addons/ForeverMarket", PICK_FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.R().items["3001"] = { d = Records() }
    local row = CookRow(FM, rank)
    row.sell, row.usual, row.qty, row.own, row.sold12, row.learned = 10000, 10000, 50, 0, 60, true
    row = FM.DeriveCraft(row)
    local view = { Get = function(key)
        if key == "2672" then return { ladder = { { 30, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    local out, done = { crafts = { row } }, false
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES },
        function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    local pick
    for _, p in ipairs(out.picks) do if p.key == "3001" then pick = p end end
    H.eq(pick ~= nil, true, "Roast Boar is a pick at rank " .. rank)
    return FM, pick
end

-- The units of the material the plan buys at the AH
local function Bought(pick)
    for _, b in ipairs(pick.buys or {}) do
        if b.key == "2672" then return b.ah end
    end
    return 0
end

H.test("master chef: a plan for 30 units asks for 30, 24 and 20 crafts and their materials at ranks 0, 3 and 5", function()
    local FM0, p0 = Plan(0)
    local FM3, p3 = Plan(3)
    local FM5, p5 = Plan(5)
    H.same({ p0.made, p3.made, p5.made }, { 30, 30, 30 }, "30 units each: the units stay whole")
    H.same({ p0.runs, p3.runs, p5.runs }, { 30, 24, 20 }, "the crafts")
    H.same({ Bought(p0), Bought(p3), Bought(p5) }, { 30, 24, 20 }, "the materials of that many crafts")
    Near(p0.unitCost, 30, "rank 0: 30c a unit")
    Near(p3.unitCost, 24, "rank 3: 24 crafts of 30c for 30 units")
    Near(p5.unitCost, 20, "rank 5: 20c a unit")
    -- the steps and the Make line: "about N crafts" only with the perk
    local function Step(FM, p) return (FM.PickMakeStep(p)) end
    H.same({ Step(FM0, p0), Step(FM3, p3), Step(FM5, p5) },
        { "make 30", "make 30 (about 24 crafts)", "make 30 (about 20 crafts)" }, "the make step")
    H.same({ FM0.PickMakeText(p0), FM3.PickMakeText(p3) }, { "0 / 30", "0 / 30 (about 24 crafts)" }, "the Make line")
    H.same({ FM0.PickRunsLeft(p0), FM3.PickRunsLeft(p3), FM5.PickRunsLeft(p5) }, { 30, 24, 20 },
        "Ctrl+click's count: the plan's crafts")
end)

H.test("master chef: the row tooltips' recipe section (Picks, Craft, Learn) has the grey line only with the perk", function()
    local FM = H.LoadAddon("addons/ForeverMarket", PICK_FILES)
    FM.InitializeSavedData()
    local function Text(rank)
        local tt = { lines = {} }
        function tt:AddLine(text) self.lines[#self.lines + 1] = text end
        FM.TipRecipe(tt, CookRow(FM, rank).craft)
        return table.concat(tt.lines, "\n")
    end
    H.eq(Text(3):find("With your Legacy perk Master Chef (3/5): 1.3 per craft on average", 1, true) ~= nil, true, "rank 3")
    H.eq(Text(0):find("Master Chef", 1, true), nil, "rank 0: none")
end)
