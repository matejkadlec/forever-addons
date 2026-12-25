-- ForeverFreeMarket: the Legacy perk Master Chef in what a Cooking craft makes (FRV-412; trade/Legacy.lua, trade/Sources.lua
-- FM.BuildSources, core/Core.lua FM.CraftYield, trade/Calc.lua, trade/Picks.lua, ui/RowTips.lua).
-- Rules:
--   * a Cooking craft makes makes + 0.10 x rank on average (an extra result counts as one more unit): craft.yield, with
--     the rank of the recipe's character (the logged-in one's now, another character's newest saved rank, 0 for one
--     never read); craft.makes stays the sure, whole number; a recipe of another profession never changes
--   * values per unit (the cost, the profit per craft and per unit, the break-even) take the average; the crafts of n
--     units a material is priced for are ceil(n / average) (FM.CraftRunsFor)
--   * a Picks plan (FRV-477, the maintainer's rule of 2026-12-09) counts its units at the sure yield: the amount (yours,
--     an automatic batch, a carried target) is what the crafts make for sure, and the crafts, the materials, the buy
--     step and what the sniper and the two dialogs buy follow from them (Plain Ol' Paletusk: 200, 2 meat a craft: 200
--     crafts, 400 meat). The extra units the perk adds on average (whole ones) come on top: listed with the rest and
--     counted in Expected and the cost per item, never in the materials; the make step names them in percent, "make 200
--     (+20%)", with the crafts when one makes several, "make 30 (15 crafts, +10%)"
--   * progress (FRV-104) counts the crafts at the sure yield: the extra units they made never cut the crafts or the
--     materials still to do, and the units you hold of them are listed with the pick
--   * rank 0, and a recipe that makes a sure number: every number as before; the percent and the grey line ("With your
--     Legacy perk Master Chef (3/5): 1.3 per craft on average") only above it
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
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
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
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "trade/Legacy.lua" })
    local function Craft(rank) return { makes = 1, yield = rank > 0 and FM.MasterChefYield(1, rank) or nil } end
    H.same({ FM.CraftRunsFor(Craft(0), 30), FM.CraftRunsFor(Craft(3), 30), FM.CraftRunsFor(Craft(5), 30) }, { 30, 24, 20 },
        "30 units at ranks 0, 3 and 5")
    H.eq(FM.CraftRunsFor(Craft(3), 13), 10, "13 units at 1.3 are 10 crafts, not 11 (1.3 x 10 in floating point)")
    H.same({ FM.CraftYieldAverage(Craft(0)), FM.CraftYieldAverage(Craft(3)) }, { false, true }, "average only with the perk")
    H.eq(FM.CraftYield({ makes = 2 }), 2, "without the perk: makes")
end)

---------------------------------------------------------------- per unit and per craft (trade/Calc.lua)

local CALC_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Places.lua", "trade/Legacy.lua", "trade/Calc.lua", "trade/Crafters.lua" }

-- A Cooking craft at a rank that sells at 1s from one material of 30c (n of it a craft, default 1) and makes `makes`
-- (default 1)
local function CookRow(FM, rank, n, makes)
    n, makes = n or 1, makes or 1
    local craft = { key = "3001", makes = makes, prof = "Cook", profName = "Cooking", recipe = "Roast Boar", learned = true,
        reagents = { { key = "2672", n = n } } }
    if rank > 0 then craft.yield, craft.chefRank = FM.MasterChefYield(makes, rank), rank end
    return { key = "3001", craft = craft, sell = 100, cost = 30 * n, parts = { { key = "2672", n = n, unit = 30, src = "ah" } } }
end

H.test("master chef: the profit per craft and the break-even per unit at the average, rank 0 as before", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", CALC_FILES)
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
    local FM = H.LoadAddon("addons/ForeverFreeMarket", CALC_FILES)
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
    "trade/Legacy.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Cost.lua", "trade/Crafts.lua", "trade/Picks.lua",
    "trade/AddPick.lua", "ui/RowTips.lua" }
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

local VIEW = { Get = function(key)
    if key == "2672" then return { ladder = { { 30, 100000 } }, qty = 100000, own = 0 } end
    return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
end }

-- The plan of Roast Boar (sells at 1g, one material of 30c a craft; C/24h 120: the share of 25% is 30) at a rank.
-- opts: n = its material a craft, makes = its units a craft (sure), parts / cost = other materials, owned = your units
-- by key, set = your numbers
-- (ctx.set), carry = an automatic plan's carry (ctx.carry), FM / env = the AddOn of an earlier plan (its saved data and
-- craft log), row = the earlier plan's row
local function Plan(rank, opts)
    opts = opts or {}
    local FM, env = opts.FM, opts.env
    if not FM then
        FM, env = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
        H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
        FM.InitializeSavedData()
        FM.GetSettings().tablePicksDynamic = false
        FM.GetSettings().tablePicksFormula = "ppg"
        env.clock = FM.EPOCH + NOW_MINUTES * 60
        env.GetMoney = function() return 1000000 end
        FM.VendorUnit = function() return nil end
        FM.IsExcluded = function() return false end
        FM.SuffixUnknown = function() return false end
        FM.Deposit = function(_, n) return n or 1 end
        FM.R().items["3001"] = { d = Records() }
    end
    local owned = opts.owned or {}
    FM.Owned = function(key) local u = owned[key] or 0 return u, u, u, u end
    local row = opts.row
    if not row then
        row = CookRow(FM, rank, opts.n, opts.makes)
        if opts.parts then row.parts, row.cost = opts.parts, opts.cost end
        row.sell, row.usual, row.qty, row.own, row.sold12, row.learned = 10000, 10000, 50, 0, 60, true
        row = FM.DeriveCraft(row)
    end
    local out, done = { crafts = { row } }, false
    local ctx = { view = VIEW, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, set = opts.set,
        carry = opts.carry }
    FM.ComputePicks(out, ctx, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    local pick
    for _, p in ipairs(out.picks) do if p.key == "3001" then pick = p end end
    H.eq(pick ~= nil, true, "Roast Boar is a pick at rank " .. rank)
    FM.trade, FM.sources = out, ctx.sources
    return FM, pick, env, row, out
end

-- A batch of crafts of Roast Boar in the craft log, started at `t`: `crafts` crafts that made `units` units
local function Cooked(FM, t, units, crafts)
    local r = FM.R()
    r.crafts = r.crafts or {}
    r.crafts[#r.crafts + 1] = string.format("%d,3001,%d,%d,%s,1,2672:%d::%d", t, units, crafts, FM.PlayerName(), crafts, crafts)
end

-- The units of the material the plan buys at the AH
local function Bought(pick)
    for _, b in ipairs(pick.buys or {}) do
        if b.key == "2672" then return b.ah end
    end
    return 0
end

-- FRV-477, point 3: an automatic batch sizes the sure units as before, the extra units go over it
H.test("master chef: an automatic plan of 30 makes 30 crafts at ranks 0, 3 and 5; the extra units go on top", function()
    local FM0, p0 = Plan(0)
    local FM3, p3 = Plan(3)
    local FM5, p5 = Plan(5)
    H.same({ p0.made, p3.made, p5.made }, { 30, 30, 30 }, "the batch of 30, at the sure yield")
    H.same({ p0.runs, p3.runs, p5.runs }, { 30, 30, 30 }, "30 crafts each")
    H.same({ Bought(p0), Bought(p3), Bought(p5) }, { 30, 30, 30 }, "the materials of 30 crafts each")
    H.same({ p0.bonus, p3.bonus, p5.bonus }, { nil, 9, 15 }, "the extra units on average: 30 x 0.3 and 30 x 0.5")
    H.same({ p0.listUnits, p3.listUnits, p5.listUnits }, { 30, 39, 45 }, "listed with the rest")
    Near(p0.unitCost, 30, "rank 0: 30c a unit")
    Near(p3.unitCost, 900 / 39, "rank 3: 30 crafts of 30c for 39 units")
    Near(p5.unitCost, 20, "rank 5: 30 crafts of 30c for 45 units")
    H.eq(p3.expected > p0.expected and p5.expected > p3.expected, true, "Expected counts them: "
        .. table.concat({ p0.expected, p3.expected, p5.expected }, ", "))
    -- the steps and the Make line: the percent only with the perk
    local function Step(FM, p) return (FM.PickMakeStep(p)) end
    H.same({ Step(FM0, p0), Step(FM3, p3), Step(FM5, p5) }, { "make 30", "make 30 (+30%)", "make 30 (+50%)" }, "the make step")
    H.same({ p0.steps[p0.makeStep], p3.steps[p3.makeStep] }, { "make 30", "make 30 (+30%)" }, "as the plan wrote it")
    H.same({ FM0.PickMakeText(p0), FM3.PickMakeText(p3) }, { "0 / 30", "0 / 30 (+30%, about 9 more on average)" },
        "the Make line")
    H.same({ FM0.PickRunsLeft(p0), FM3.PickRunsLeft(p3), FM5.PickRunsLeft(p5) }, { 30, 30, 30 },
        "Ctrl+click's count: the plan's crafts")
end)

-- FRV-477, the maintainer's case: Plain Ol' Paletusk, 2 Chunk of Boar Meat a craft, its amount set to 200 (your number,
-- ctx.set) at rank 2
local function Paletusk(rank)
    return Plan(rank, { n = 2, set = { { key = "3001", n = 200, from = "craft", since = 0, held = 0, pos = 1 } } })
end

H.test("master chef: your amount of 200 at 2 meat a craft buys 400 meat and makes 200 (+20%) at rank 2", function()
    local FM, p = Paletusk(2)
    local _, p0 = Paletusk(0)
    H.same({ p.made, p.runs, Bought(p) }, { 200, 200, 400 }, "200 crafts, the materials of 200 crafts")
    H.eq(p.amount, 200, "the Amount column: your number")
    H.eq(p.steps[p.makeStep], "make 200 (+20%)", "the make step names the extra yield")
    H.eq(p.steps[p.buyStep]:find("^buy 400 ") ~= nil, true, "the buy step: " .. p.steps[p.buyStep])
    H.same({ p.bonus, p.listUnits }, { 40, 240 }, "about 40 more, listed with the 200")
    Near(p.unitCost, 200 * 60 / 240, "the cost per item over the 240")
    H.eq(p.expected > p0.expected, true, "Expected counts the 40: " .. p.expected .. " against " .. p0.expected)
    -- "Add plan to sniper" (FRV-405) and Shift+click snipe the plan's AH purchases: 400
    H.same({ p.buys[1].key, p.buys[1].ah }, { "2672", 400 }, "the sniper's purchase")
    H.eq(FM.PickBuysLeft(p)[1].ah, 400, "nothing bought since the plan: all 400 still to snipe")
    H.same({ p0.made, p0.runs, Bought(p0), p0.bonus, p0.steps[p0.makeStep] }, { 200, 200, 400, nil, "make 200" },
        "rank 0: the same crafts and materials, no percent")
end)

-- FRV-477, point 6: a Cooking intermediate the plan crafts on the way (Boar Stock, 1.5 a craft on average at 5/5) is
-- crafted for its sure yield too: 30 of it are 30 crafts and their 30 meat, not about 20
H.test("master chef: an intermediate the plan crafts at 1.5 on average buys the materials of its sure crafts", function()
    local stock = { key = "3010", n = 1, unit = 20, src = "craft", makes = 1.5, sure = 1, recipe = "Boar Stock",
        parts = { { key = "2672", n = 1, unit = 30, src = "ah" } } }
    local _, p = Plan(0, { parts = { stock }, cost = 20 })
    H.same({ p.runs, p.mats["3010"].craft, Bought(p) }, { 30, 30, 30 }, "30 crafts of each, 30 meat")
end)

-- FRV-477, point 6: "Add item to Picks..." (FRV-381) and "Snipe materials..." (FRV-382) price the same crafts
H.test("master chef: the dialogs of 200 Paletusk need 400 meat, the sniper's line 400 with none held", function()
    local FM = Plan(2, { n = 2 })
    local preview = FM.PickPreview("3001", "craft", 200, nil, VIEW)
    H.eq(type(preview), "table", "a preview")
    H.same({ preview.pick.made, preview.pick.runs, preview.pick.listUnits }, { 200, 200, 240 }, "200 crafts, 240 listed")
    local lines = FM.AddPickLines(preview)
    H.same({ lines[1].key, lines[1].need, lines[1].ah }, { "2672", 400, 400 }, "Add item to Picks...: 400 meat")
    H.eq(FM.AddPickSummary(preview.pick).made, 200, "its live line: 200 made")
    local needs = FM.SnipeNeeds(lines, function() return 0 end)
    H.same({ needs.buys[1].key, needs.buys[1].units }, { "2672", 400 }, "Snipe materials...: 400 to snipe")
    local held = FM.SnipeNeeds(lines, function() return 150 end)
    H.eq(held.buys[1].units, 250, "with 150 in your bags: 250")
end)

-- FRV-477, point 4: the progress follows the crafts at the sure yield
H.test("master chef: after 20 crafts that made 25, 10 crafts are left and the next plan buys their 10, not 5", function()
    local FM, p, env, row, out = Plan(5)
    Cooked(FM, p.since, 25, 20)
    H.same({ FM.PickProgress(p) }, { 20, 30, 10 }, "20 crafts of the 30 counted, not the 25 units")
    H.eq((FM.PickMakeStep(p)), "make 10 more (+50%)", "the make step")
    H.eq(FM.PickMakeText(p), "20 / 30 (+50%, about 15 more on average)", "the Make line")
    H.eq(FM.PickRunsLeft(p), 10, "Ctrl+click's count: 10 crafts")
    -- an automatic plan carries it (FM.PickCarry): the 25 units you hold are its own and go to the AH with it
    local carry = FM.PickCarry(out.picks)
    H.eq(carry["3001"].sure, 1, "carried with its sure yield")
    local _, q = Plan(5, { FM = FM, env = env, row = row, carry = carry, owned = { ["3001"] = 25 } })
    H.same({ q.target, q.base, q.runs, Bought(q) }, { 30, 20, 10, 10 }, "its target stays, 10 crafts and their 10 materials")
    H.same({ q.craftedHeld, q.held, q.bonus, q.listUnits }, { 25, 25, 5, 40 }, "the 25 crafted, 10 more and 5 extra")
    H.eq((FM.PickMakeStep(q)), "make 10 more (+50%)", "its make step")
    Cooked(FM, p.since + 60, 14, 10)
    H.same({ (FM.PickMakeStep(q)) }, { "made 30" }, "done after the 10 crafts")
end)

-- FRV-477, point 4: your number counts the crafts at the sure yield too (FM.SetPickLeft)
H.test("master chef: your number of 200 after 50 crafts that made 60: 150 left, the 60 units listed with it", function()
    local FM, _, env = Plan(2, { n = 2 })
    local craft = CookRow(FM, 2, 2).craft
    local e = { key = "3001", n = 200, from = "craft", since = env.clock }
    Cooked(FM, env.clock + 60, 60, 50)
    H.same({ FM.SetPickLeft(e) }, { 140, 60, 60 }, "without the recipe known: the units, as before")
    FM.Sources = function() return { byKey = { ["3001"] = craft } } end
    H.eq(FM.SureMakesOf("3001"), 1, "the recipe makes 1 for sure")
    H.same({ FM.SetPickLeft(e) }, { 150, 50, 60 }, "50 crafts done, 150 left; 60 units made")
    craft.yield = nil
    H.eq(FM.SureMakesOf("3001"), nil, "rank 0: none")
end)

-- FRV-477, point 5: a recipe that makes a sure number of several is unchanged; with the perk it keeps its crafts
H.test("master chef: a recipe that makes 2 plans 15 crafts for 30; with the perk the step keeps them, \"(15 crafts, +10%)\"", function()
    local FM0, p0 = Plan(0, { makes = 2 })
    H.same({ p0.made, p0.runs, Bought(p0), p0.bonus }, { 30, 15, 15, nil }, "rank 0: 15 crafts")
    H.same({ p0.steps[p0.makeStep], FM0.PickMakeText(p0) }, { "make 30", "0 / 30 (15 crafts)" }, "as before")
    local FM2, p2 = Plan(2, { makes = 2 })
    H.same({ p2.made, p2.runs, Bought(p2), p2.bonus }, { 30, 15, 15, 3 }, "rank 2: 15 crafts, 3 more on average")
    H.eq(p2.steps[p2.makeStep], "make 30 (15 crafts, +10%)", "the make step")
    H.eq(FM2.PickMakeText(p2), "0 / 30 (15 crafts, +10%, about 3 more on average)", "the Make line")
end)

H.test("master chef: the percent of the extra yield, under 1% with a decimal, none for a sure yield", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    H.same({ FM.YieldPctText(1, 1.2), FM.YieldPctText(5, 5.2), FM.YieldPctText(20, 20.1), FM.YieldPctText(1, nil),
        FM.YieldPctText(2, 2) }, { "+20%", "+4%", "+0.5%", nil, nil }, "the percent")
    H.same({ FM.MakeExtraText(1, 1.2, 200), FM.MakeExtraText(5, 5.2, 10), FM.MakeExtraText(2, nil, 15) },
        { " (+20%)", " (10 crafts, +4%)", "" }, "after make N")
end)

H.test("master chef: the row tooltips' recipe section (Picks, Craft, Learn) has the grey line only with the perk", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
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
