-- ForeverFreeMarket trade/Crafts.lua: the craft log (the item tooltip's cost section is tests/foreverfreemarket/costsection_test.lua).
-- Rules:
--   * a Create / Create All batch (C_TradeSkillUI.CraftRecipe) is one line "t,key,units,crafts,char,spell,mats":
--     written once crafts and units have moved, then rewritten in place. Counted step by step (FRV-507), so what
--     moves for another reason while the batch runs is no part of it:
--       - crafts done = the player's cast successes of the recipe (UNIT_SPELLCAST_SUCCEEDED), at most the batch's
--         casts; without a readable one (a secret spell ID, no event) the fewest of (a material's falls / its units
--         per craft), a material that came in left out
--       - units = the sum of the product's rises, units that left (posted, mailed) left out; when the batch ends at
--         least crafts x the recipe's least units per craft (quantityMin), unless the next craft makes the same item
--       - a rise at the open mailbox is mail, no crafted unit (FRV-905), but for a craft done that has no other unit
--   * the Profit tab's recipe of a product (trade/Basis.lua) is its first line that is not short of units
--   * a material's basis (while your pool has not started, else tests/foreverfreemarket/craftpool_test.lua): the units you
--     hold are your newest acquisitions (purchases, own crafts, less what your earlier crafts used of them) and the
--     craft uses the oldest first; units no record covers are the oldest, at the vendor price, else at no cost (FRV-395:
--     looted, skinned or gathered units cost nothing; until 1.104 the AH price at the craft, else unknown, "" in the
--     line); each material also records the units held before the batch
--   * a line written before 1.105 with a material without a price ("") still names it in /ffm item

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "trade/Sources.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Crafts.lua", "trade/Cost.lua" }
local NOW = 1800000000

-- Items: 1 Thick Leather, 2 Turtle Scale, 3 Heavy Silken Thread (a vendor sells it for 30c), 4 a reagent with no
-- price anywhere, 100 Turtle Scale Bracers, 200 Cured Thick Hide, 300 a kit made from the hide

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = NOW
    env.counts = {}
    env.C_Item = {
        GetItemCount = function(id) return env.counts[tostring(id)] or 0 end,
        GetItemMaxStackSizeByID = function() return 20 end
    }
    env.schematics = {}
    env.C_TradeSkillUI = {
        CraftRecipe = function() end,
        GetRecipeSchematic = function(spell) return env.schematics[spell] end
    }
    FM.sources = { crafts = {}, byKey = {}, later = {}, profs = {},
        vendors = { ["3"] = { best = { unit = 30 }, unlimited = { unit = 30 }, offers = {} } } }
    local r = FM.R()
    r.last = { t = NOW - 600, fp = {} }
    env.FireEvent("PLAYER_LOGIN")
    return FM, env, r
end

-- Others' auctions of an item in the latest snapshot: qty units at unit copper
local function Ladder(r, key, unit, qty)
    r.last.fp[key] = F.Fingerprint({ owner = "?", count = qty or 100, buyout = unit * (qty or 100), band = 3 })
end

-- A recipe's schematic: product and { itemID, units per craft } basic reagents
local function Schematic(product, reagents)
    local slots = {}
    for i, g in ipairs(reagents) do
        slots[i] = { reagentType = 1, quantityRequired = g[2], reagents = { { itemID = g[1] } } }
    end
    return { outputItemID = product, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = slots }
end

-- The bags change (key -> units added or taken), then the client settles them
local function Bags(env, changes)
    for key, d in pairs(changes) do env.counts[key] = (env.counts[key] or 0) + d end
    env.FireEvent("BAG_UPDATE_DELAYED")
end

local function Line(t, key, units, crafts, spell, mats)
    return string.format("%d,%s,%d,%d,Tester,%d,%s", t, key, units, crafts, spell, mats)
end

-- The player's cast of a recipe succeeds (UNIT_SPELLCAST_SUCCEEDED: unit, cast GUID, spell ID)
local function Cast(env, spell)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-1", spell)
end

H.test("crafts: a Create All batch is one line with its crafts, units and the materials' basis", function()
    local FM, env, r = Load()
    r.buys = { (NOW - 3600) .. ",1,10,500,Tester", (NOW - 3600) .. ",2,5,1000,Tester" }
    env.counts = { ["1"] = 10, ["2"] = 5 }
    env.schematics[900] = Schematic(100, { { 1, 2 }, { 2, 1 } })
    local told = {} -- the Picks plan hears of a craft once it is in the log (FRV-626)
    FM.PickCrafted = function(key) told[#told + 1] = { key, #r.crafts } end
    env.C_TradeSkillUI.CraftRecipe(900, 3)
    Bags(env, { ["1"] = -2, ["2"] = -1 })
    H.eq(#r.crafts, 0, "materials gone, no product yet: nothing written")
    Bags(env, { ["100"] = 1 })
    H.same(told, { { "100", 1 } }, "the first craft told")
    H.same(r.crafts, { Line(NOW, "100", 1, 1, 900, "1:2:100:10/2:1:200:5") }, "first craft")
    Bags(env, { ["1"] = -2, ["2"] = -1, ["100"] = 1 })
    Bags(env, { ["1"] = -2, ["2"] = -1, ["100"] = 1 })
    H.same(r.crafts, { Line(NOW, "100", 3, 3, 900, "1:6:300:10/2:3:600:5") }, "the batch's line, rewritten in place")
end)

H.test("crafts: a multi-unit recipe counts the units that came out", function()
    local FM, env, r = Load()
    r.buys = { (NOW - 3600) .. ",1,4,200,Tester" }
    env.counts = { ["1"] = 4 }
    env.schematics[901] = Schematic(200, { { 1, 2 } })
    env.C_TradeSkillUI.CraftRecipe(901, 2)
    Bags(env, { ["1"] = -4, ["200"] = 10 })
    H.same(r.crafts, { Line(NOW, "200", 10, 2, 901, "1:4:200:4") }, "2 crafts, 10 units")
end)

H.test("crafts: units beyond your records are the oldest, at no cost; a vendor material at the vendor", function()
    local FM, env, r = Load()
    r.buys = { (NOW - 3600) .. ",1,4,200,Tester" } -- 4 bought at 50c, the other 6 you hold were skinned
    Ladder(r, "1", 60)
    env.counts = { ["1"] = 10, ["3"] = 5 }
    env.schematics[902] = Schematic(100, { { 1, 4 }, { 3, 1 } })
    env.C_TradeSkillUI.CraftRecipe(902, 2)
    Bags(env, { ["1"] = -8, ["3"] = -2, ["100"] = 2 })
    -- the 6 skinned ones first at no cost (never the AH's 60c), then 2 of the bought ones at 50c; the thread at the
    -- vendor's 30c
    H.same(r.crafts, { Line(NOW, "100", 2, 2, 902, "1:8:100:10/3:2:60:5") }, "line")
end)

H.test("crafts: a material without any price costs nothing, the basis is known", function()
    local FM, env, r = Load()
    r.buys = { (NOW - 3600) .. ",1,2,100,Tester" }
    Ladder(r, "1", 60)
    env.counts = { ["1"] = 2, ["4"] = 1 }
    env.schematics[903] = Schematic(100, { { 1, 2 }, { 4, 1 } })
    env.C_TradeSkillUI.CraftRecipe(903, 1)
    Bags(env, { ["1"] = -2, ["4"] = -1, ["100"] = 1 })
    H.same(r.crafts, { Line(NOW, "100", 1, 1, 903, "1:2:100:2/4:1:0:1") }, "line")
end)

H.test("crafts: an intermediate you crafted passes its recorded basis on", function()
    local FM, env, r = Load()
    r.buys = { (NOW - 3600) .. ",1,4,200,Tester" }
    env.counts = { ["1"] = 4, ["3"] = 2 }
    env.schematics[904] = Schematic(200, { { 1, 2 } })
    env.schematics[905] = Schematic(300, { { 200, 1 }, { 3, 1 } })
    env.C_TradeSkillUI.CraftRecipe(904, 2)
    Bags(env, { ["1"] = -4, ["200"] = 2 })
    env.clock = NOW + 60
    env.C_TradeSkillUI.CraftRecipe(905, 2)
    Bags(env, { ["200"] = -2, ["3"] = -2, ["300"] = 2 })
    H.same(r.crafts, {
        Line(NOW, "200", 2, 2, 904, "1:4:200:4"),
        Line(NOW + 60, "300", 2, 2, 905, "200:2:200:2/3:2:60:2")
    }, "the hide at 100c each goes into the kit")
end)

H.test("crafts: materials your earlier crafts used are gone, units you skin later cost nothing", function()
    local FM, env, r = Load()
    r.buys = { (NOW - 3600) .. ",1,10,1000,Tester" } -- 10 hides at 1s each
    Ladder(r, "1", 30)
    env.counts = { ["1"] = 10 }
    env.schematics[904] = Schematic(200, { { 1, 2 } })
    env.C_TradeSkillUI.CraftRecipe(904, 5)
    Bags(env, { ["1"] = -10, ["200"] = 5 })
    env.clock = NOW + 60
    env.FlushTimers()
    env.counts["1"] = 10 -- skinned 10 more
    env.C_TradeSkillUI.CraftRecipe(904, 5)
    Bags(env, { ["1"] = -10, ["200"] = 5 })
    H.same(r.crafts, {
        Line(NOW, "200", 5, 5, 904, "1:10:1000:10"),
        Line(NOW + 60, "200", 5, 5, 904, "1:10:0:10")
    }, "the bought hides went into the first batch, the skinned ones cost nothing (not the AH's 30c)")
end)

H.test("crafts: a line of before 1.105 names only the materials without a price, wherever they stand", function()
    local FM, env, r = Load()
    r.names["4"] = "Salt"
    r.crafts = { Line(NOW - 60, "100", 1, 1, 900, "4:1::1/1:2:100:2") }
    env.counts = { ["100"] = 1 }
    H.eq(FM.CraftReport("100"):find("(no price: Salt)", 1, true) ~= nil, true, FM.CraftReport("100"))
end)

H.test("crafts: a finished batch ends once nothing changed for 3 s, later bag changes leave its line", function()
    local FM, env, r = Load()
    r.buys = { (NOW - 3600) .. ",1,6,300,Tester" }
    env.counts = { ["1"] = 6 }
    env.schematics[904] = Schematic(200, { { 1, 2 } })
    env.C_TradeSkillUI.CraftRecipe(904, 1)
    Bags(env, { ["1"] = -2, ["200"] = 1 })
    env.clock = NOW + 5
    env.FlushTimers()
    Bags(env, { ["1"] = -4, ["200"] = 5 }) -- sold, mailed or crafted elsewhere: not this batch
    H.same(r.crafts, { Line(NOW, "200", 1, 1, 904, "1:2:100:6") }, "line")
end)

-- Timers that keep their delay (the harness's C_Timer.After only queues): the returned Run(seconds) moves the clock
-- on and runs every timer that falls due on the way, at its time
local function Timed(env)
    local due = {}
    env.C_Timer.After = function(delay, callback) due[#due + 1] = { at = env.clock + delay, fn = callback } end
    return function(seconds)
        local stop = env.clock + seconds
        while true do
            local first, index
            for i, timer in ipairs(due) do
                if timer.at <= stop and (not first or timer.at < first.at) then first, index = timer, i end
            end
            if not first then break end
            table.remove(due, index)
            env.clock = math.max(env.clock, first.at)
            first.fn()
        end
        env.clock = stop
    end
end

-- The player's cast bar: a profession cast running until castEnd (UnitCastingInfo's sixth value, isTradeskill)
local function CastBar(env)
    local bar = {}
    env.UnitCastingInfo = function(unit)
        if unit == "player" and bar.castEnd and env.clock < bar.castEnd then
            return "Dusky Boots", "Dusky Boots", 0, 0, bar.castEnd * 1000, true
        end
    end
    return bar
end

-- Rule (FRV-107): a craft casts long on Forever (Dusky Boots 45 s in the maintainer's TradeskillQueue log of
-- 2026-11-22); while a profession cast runs the batch waits for it, so its line is written when the cast ends. Until
-- 1.38.5 the batch ended after 30 s without a change, before the first craft took its reagents
H.test("crafts: a craft that casts 45 s writes its line, the batch waits while the cast runs", function()
    local FM, env, r = Load()
    local Run, bar = Timed(env), CastBar(env)
    env.counts = { ["1"] = 16, ["3"] = 4 }
    env.schematics[906] = Schematic(100, { { 1, 8 }, { 3, 2 } })
    env.C_TradeSkillUI.CraftRecipe(906, 2)
    bar.castEnd = env.clock + 45
    Run(45)
    Bags(env, { ["1"] = -8, ["3"] = -2, ["100"] = 1 }) -- the first cast ends, the second starts at once
    H.same(r.crafts, { Line(NOW, "100", 1, 1, 906, "1:8:0:16/3:2:60:4") }, "the first craft's line")
    bar.castEnd = env.clock + 45
    Run(45)
    Bags(env, { ["1"] = -8, ["3"] = -2, ["100"] = 1 })
    Run(10)
    Bags(env, { ["1"] = -4, ["100"] = 1 }) -- after the batch: not its own
    H.same(r.crafts, { Line(NOW, "100", 2, 2, 906, "1:16:0:16/3:4:120:4") }, "both crafts, the batch ended after them")
end)

-- Rule: without a cast bar to tell, the recipe's cast time (C_Spell.GetSpellInfo castTime, FM.CraftSeconds) is
-- added to the 30 s; a batch that never moves (interrupted, nothing cast) still ends, after 30 s without either
H.test("crafts: a batch waits 30 s plus the recipe's cast time, then an interrupted one ends", function()
    local FM, env, r = Load()
    local Run = Timed(env)
    env.C_Spell = { GetSpellInfo = function(spell) return spell == 906 and { castTime = 45000 } or nil end }
    env.counts = { ["1"] = 16, ["3"] = 4 }
    env.schematics[906] = Schematic(100, { { 1, 8 }, { 3, 2 } })
    env.schematics[907] = Schematic(100, { { 1, 8 } }) -- a recipe whose cast time the client does not give
    env.C_TradeSkillUI.CraftRecipe(906, 1)
    Run(45)
    Bags(env, { ["1"] = -8, ["3"] = -2, ["100"] = 1 })
    H.same(r.crafts, { Line(NOW, "100", 1, 1, 906, "1:8:0:16/3:2:60:4") }, "logged after the 45 s cast")
    -- interrupted: nothing moves for 30 s + 45.5 s, the batch ends and a later change is not its own
    env.C_TradeSkillUI.CraftRecipe(906, 1)
    Run(76)
    Bags(env, { ["1"] = -8, ["3"] = -2, ["100"] = 1 })
    H.eq(#r.crafts, 1, "the interrupted batch wrote nothing")
    -- without a cast time and without a cast running, 30 s as before
    env.counts["1"] = 8
    env.C_TradeSkillUI.CraftRecipe(907, 1)
    Run(31)
    Bags(env, { ["1"] = -8, ["100"] = 1 })
    H.eq(#r.crafts, 1, "ended after 30 s")
end)

H.test("crafts: lines older than a year go, the log keeps its newest 5000", function()
    local FM, env, r = Load()
    r.crafts = { Line(NOW - 366 * 86400, "200", 1, 1, 904, "1:2:100") }
    for i = 1, 4999 do r.crafts[#r.crafts + 1] = Line(NOW - 100, "200", 1, 1, 904, "1:2:" .. i) end
    env.counts = { ["1"] = 2 }
    env.schematics[904] = Schematic(200, { { 1, 2 } })
    env.C_TradeSkillUI.CraftRecipe(904, 1)
    Bags(env, { ["1"] = -2, ["200"] = 1 })
    H.eq(#r.crafts, 5000, "the line older than a year made room")
    H.eq(r.crafts[1], Line(NOW - 100, "200", 1, 1, 904, "1:2:1"), "oldest kept")
    env.clock = NOW + 60
    env.counts["1"] = 4
    env.C_TradeSkillUI.CraftRecipe(904, 2)
    Bags(env, { ["1"] = -4, ["200"] = 2 })
    H.eq(#r.crafts, 5000, "capped at 5000")
    H.eq(r.crafts[1], Line(NOW - 100, "200", 1, 1, 904, "1:2:2"), "the oldest one made room")
end)

-- FRV-112: Hillman's Cloak (3719) from Heavy Leather (4234) and Fine Thread (2321, from a vendor), the maintainer's
-- saved variables of 2026-11-21 with the character's name replaced. The craft lines were worked out from the purchase
-- log as it was then: FRV-102 mended it later (sniper purchases logged with the quote before: 16 at 9815, 1 at 3680,
-- 31 at 34374, 75 at 29819 ...), so the cloaks of 17:47 read 75 Heavy Leather at 5g 56s 84c, 7s 42c a unit; the
-- replay that should have followed the repair never ran on his bucket. Rules of FM.RepairCrafts, once per bucket:
--   * each character's crafts replayed in time order with the purchase log as it is (the units held are the newest
--     lots, the craft uses the oldest first, units no lot covers are older still and go first)
--   * a material whose used units the lots cover in full gets the replay's copper
--   * one that used units no lot covers keeps its copper: they were priced at the AH or vendor price of that moment
H.test("crafts: the repair works the material cost out again from the mended purchase log (FRV-112)", function()
    local FM, env, r = Load()
    r.buys = {
        "1795269409,4234,34,7786,Tester", -- 11/21 14:56, 229 a unit
        "1795269414,4234,18,4122,Tester", -- 229
        "1795275194,4234,16,3680,Tester", -- 16:33, 230
        "1795275197,4234,1,230,Tester",
        "1795275222,4234,3,690,Tester",
        "1795275727,4234,31,6430,Tester", -- 16:42, 207.4
        "1795275729,4234,25,5150,Tester", -- 206
        "1795275733,4234,75,16425,Tester", -- 219
        "1795275742,4234,80,17204,Tester", -- 215.05
    }
    r.crafts = {
        "1795271228,3719,6,6,Tester,3760,4234:30:4351:59/2321:12:1080:20",
        "1795271413,3719,4,4,Tester,3760,4234:20:5107:29/2321:8:720:8",
        "1795279675,3719,15,15,Tester,3760,4234:75:55684:240/2321:30:2700:30",
    }
    r.craftsRepair = nil -- FM.R() above marked the new bucket
    local result = FM.RepairCrafts(r)
    H.same(r.crafts, {
        -- 15:27: held 59, the lots cover 52 (34 + 18): the 7 older units went first, at the AH price then: kept
        "1795271228,3719,6,6,Tester,3760,4234:30:4351:59/2321:12:1080:20",
        -- 15:30: held 29 = what is left of the lots (11 of the 34 and the 18): 20 x 229
        "1795271413,3719,4,4,Tester,3760,4234:20:4580:29/2321:8:720:8",
        -- 17:47: held 240 = the 9 left of the 18 and the purchases of 16:33 and 16:42; the oldest 75: 9 x 229 +
        -- 16 x 230 + 230 + 3 x 230 + 6430 + 15 x 206 = 16181, 2s 16c a unit
        "1795279675,3719,15,15,Tester,3760,4234:75:16181:240/2321:30:2700:30",
    }, "the cloaks' Heavy Leather from the mended purchases, the thread (no purchase) as it was")
    H.same({ result.lines, result.mats }, { 2, 2 }, "two lines, one material each")
    env.FlushTimers()
    H.eq(env.printed[#env.printed]:find("material cost of 2 crafts", 1, true) ~= nil, true, "the chat says so")
    H.eq(FM.RepairCrafts(r), nil, "once per bucket")
end)

H.test("crafts: /ffm item reports your crafts of an item", function()
    local FM, env, r = Load()
    r.names["100"] = "Turtle Scale Bracers"
    r.crafts = { Line(NOW - 7200, "100", 2, 2, 900, "1:4:200/2:2:400"), Line(NOW - 3600, "100", 3, 3, 900, "1:6:300/2:3:600") }
    H.eq(FM.CraftReport("100"), "crafted 5 in 2 batches; newest 1h ago, 3 units, materials " .. FM.FormatMoney(300)
        .. " per unit", "report")
    H.eq(FM.CraftReport("1"), nil, "never crafted")
end)

---------------------------------------------------------------- counted step by step (FRV-507)

-- Turtle Scale Bracers (100) from 8 Thick Leather (1), 12 Turtle Scale (2) and 1 Heavy Silken Thread (3, 30c at a vendor)
local function Bracers(env)
    env.schematics[908] = Schematic(100, { { 1, 8 }, { 2, 12 }, { 3, 1 } })
end

-- The maintainer's session of 2026-12-07 15:24 (FRV-490): the 7 bracers of the batch before were posted while the
-- first of a batch of 3 cast. Until 1.142 the count never rose above its start, and the batch had no line
H.test("crafts: units posted while the batch casts do not shorten its line (the bracers of 2026-12-07)", function()
    local FM, env, r = Load()
    Bracers(env)
    env.counts = { ["1"] = 24, ["2"] = 36, ["3"] = 3, ["100"] = 7 }
    env.C_TradeSkillUI.CraftRecipe(908, 3)
    Bags(env, { ["100"] = -7 }) -- posted at the AH
    for _ = 1, 3 do
        Cast(env, 908)
        Bags(env, { ["1"] = -8, ["2"] = -12, ["3"] = -1, ["100"] = 1 })
    end
    H.same(r.crafts, { Line(NOW, "100", 3, 3, 908, "1:24:0:24/2:36:0:36/3:3:90:3") }, "3 units, 3 crafts, the materials of 3")
    -- the post and the first craft's bracers in one reading (a net fall): the batch ends with its 3 units
    env.clock = NOW + 60
    env.FlushTimers()
    env.counts = { ["1"] = 24, ["2"] = 36, ["3"] = 3, ["100"] = 7 }
    env.C_TradeSkillUI.CraftRecipe(908, 3)
    Cast(env, 908)
    Bags(env, { ["1"] = -8, ["2"] = -12, ["3"] = -1, ["100"] = 1 - 7 })
    for _ = 1, 2 do
        Cast(env, 908)
        Bags(env, { ["1"] = -8, ["2"] = -12, ["3"] = -1, ["100"] = 1 })
    end
    env.clock = NOW + 65
    env.FlushTimers()
    H.eq(r.crafts[2], Line(NOW + 60, "100", 3, 3, 908, "1:24:0:24/2:36:0:36/3:3:90:3"), "3 units once the batch ended")
end)

-- Light Leather Reagent Bag of 2026-11-27 14:22: 22 units posted while the batch ran, the line said 22 of 30 crafts
H.test("crafts: 30 crafts with 22 units posted after the 22nd make 30 units", function()
    local FM, env, r = Load()
    env.counts = { ["1"] = 60 }
    env.schematics[904] = Schematic(200, { { 1, 2 } })
    env.C_TradeSkillUI.CraftRecipe(904, 30)
    for i = 1, 30 do
        Cast(env, 904)
        Bags(env, { ["1"] = -2, ["200"] = 1 })
        if i == 22 then Bags(env, { ["200"] = -22 }) end
    end
    H.same(r.crafts, { Line(NOW, "200", 30, 30, 904, "1:60:0:60") }, "30 units, 30 crafts")
end)

-- Dark Leather Tunic of 2026-11-24 00:08: thread and dye came in during the batch, the line said 3 crafts of 5
H.test("crafts: materials that arrive during a batch cut neither its crafts nor its materials", function()
    local FM, env, r = Load()
    env.counts = { ["1"] = 30, ["3"] = 10 }
    env.schematics[909] = Schematic(100, { { 1, 6 }, { 3, 2 } })
    env.C_TradeSkillUI.CraftRecipe(909, 5)
    for i = 1, 5 do
        Cast(env, 909)
        Bags(env, { ["1"] = -6, ["3"] = -2, ["100"] = 1 })
        if i == 3 then Bags(env, { ["3"] = 20 }) end -- thread bought from a vendor
    end
    H.same(r.crafts, { Line(NOW, "100", 5, 5, 909, "1:30:0:30/3:10:300:10") }, "5 crafts, 5 units, the materials of 5")
    -- the cast successes decide: a purchase in the same reading as a craft, and leather mailed away, change nothing
    env.clock = NOW + 60
    env.FlushTimers()
    env.counts = { ["1"] = 40, ["3"] = 6, ["100"] = 0 }
    env.C_TradeSkillUI.CraftRecipe(909, 3)
    Cast(env, 909)
    Bags(env, { ["1"] = -6, ["3"] = -2 + 10, ["100"] = 1 })
    Bags(env, { ["1"] = -10 }) -- mailed to another character
    Cast(env, 909)
    Bags(env, { ["1"] = -6, ["3"] = -2, ["100"] = 1 })
    H.eq(r.crafts[2], Line(NOW + 60, "100", 2, 2, 909, "1:12:0:40/3:4:120:6"), "2 crafts by their casts")
end)

-- Herbalist's Gloves of 2026-12-06 16:42: the next batch started in the second the eighth cast ended, before its
-- gloves arrived; the line said 7 units of 8 crafts
H.test("crafts: a batch the next craft closes right after its last cast succeeded has all its units", function()
    local FM, env, r = Load()
    env.counts = { ["1"] = 16, ["2"] = 4 }
    env.schematics[910] = Schematic(100, { { 1, 2 } })
    env.schematics[911] = Schematic(300, { { 2, 1 } })
    env.C_TradeSkillUI.CraftRecipe(910, 8)
    for i = 1, 8 do
        Cast(env, 910)
        Bags(env, { ["1"] = -2, ["100"] = i < 8 and 1 or 0 })
    end
    H.same(r.crafts, { Line(NOW, "100", 7, 8, 910, "1:16:0:16") }, "the eighth pair of gloves is not in the bags yet")
    env.clock = NOW + 1
    env.C_TradeSkillUI.CraftRecipe(911, 4) -- the queue's next row
    H.eq(r.crafts[1], Line(NOW, "100", 8, 8, 910, "1:16:0:16"), "closed with its 8 units")
    Bags(env, { ["100"] = 1 }) -- the gloves arrive: no part of the next batch
    Cast(env, 911)
    Bags(env, { ["2"] = -1, ["300"] = 1 })
    H.same(r.crafts, { Line(NOW, "100", 8, 8, 910, "1:16:0:16"), Line(NOW + 1, "300", 1, 1, 911, "2:1:0:4") }, "both lines")
    -- the next craft makes the same item: its batch counts the unit on its way when it arrives
    env.clock = NOW + 60
    env.FlushTimers()
    env.counts = { ["1"] = 8, ["100"] = 0 }
    env.C_TradeSkillUI.CraftRecipe(910, 2)
    Cast(env, 910)
    Bags(env, { ["1"] = -2, ["100"] = 1 })
    Cast(env, 910)
    Bags(env, { ["1"] = -2 })
    env.clock = NOW + 61
    env.C_TradeSkillUI.CraftRecipe(910, 2)
    Bags(env, { ["100"] = 1 }) -- the second craft's gloves
    for _ = 1, 2 do
        Cast(env, 910)
        Bags(env, { ["1"] = -2, ["100"] = 1 })
    end
    H.eq(r.crafts[3], Line(NOW + 60, "100", 1, 2, 910, "1:4:0:8"), "the first batch keeps its unit in the bags")
    H.eq(r.crafts[4], Line(NOW + 61, "100", 3, 2, 910, "1:4:0:4"), "the second counts the unit that arrived during it")
end)

-- The event is SecretWhenUnitSpellCastRestricted: a secret spell ID cannot be compared, the bags decide
-- One craft of the bracers (4 leather each) after 10 s of casting: what `during` does, then its cast ends and its unit
-- comes. makes = the units it brings
local function OneCraft(during, makes, least, most)
    local FM, env, r = Load()
    env.counts["1"] = 40
    r.buys = { (NOW - 3600) .. ",1,40,8000,Tester" }
    env.schematics[900] = Schematic(100, { { 1, 4 } })
    env.schematics[900].quantityMin, env.schematics[900].quantityMax = least or 1, most or 1
    env.C_TradeSkillUI.CraftRecipe(900, 1)
    env.clock = env.clock + 10
    during(env)
    env.clock = env.clock + 20
    Cast(env, 900)
    Bags(env, { ["1"] = -4, ["100"] = makes or 1 })
    env.clock = env.clock + 5
    env.FlushTimers()
    return r.crafts
end

-- The maintainer's line of 2026-12-20: 3 Gloves of the Greatfather of 1 craft, 2 of them his cancelled auctions
H.test("crafts: units of the product taken out of the mail while its craft casts are not crafted (FRV-905)", function()
    local function Mail(env)
        env.FireEvent("MAIL_SHOW")
        Bags(env, { ["100"] = 2 })
        env.FireEvent("MAIL_CLOSED")
    end
    H.same(OneCraft(function() end), { Line(NOW, 100, 1, 1, 900, "1:4:800:40") }, "without the mail: 1 unit")
    H.same(OneCraft(Mail), { Line(NOW, 100, 1, 1, 900, "1:4:800:40") }, "with 2 units from the mail: 1 unit")
    H.same(OneCraft(Mail, 3, 1, 3), { Line(NOW, 100, 3, 1, 900, "1:4:800:40") }, "a craft that makes 1 to 3 made 3")
    -- the bags settle a moment after the mailbox closed
    H.same(OneCraft(function(env)
        env.FireEvent("MAIL_SHOW")
        env.FireEvent("MAIL_CLOSED")
        env.clock = env.clock + 1
        Bags(env, { ["100"] = 2 })
    end), { Line(NOW, 100, 1, 1, 900, "1:4:800:40") }, "read 1 s after the mailbox closed")
end)

H.test("crafts: a craft that finishes while the mailbox is open has its unit (FRV-905)", function()
    local open = { Line(NOW, 100, 1, 1, 900, "1:4:800:40") }
    H.same(OneCraft(function(env) env.FireEvent("MAIL_SHOW") end), open, "nothing taken out")
    H.same(OneCraft(function(env)
        env.FireEvent("MAIL_SHOW")
        Bags(env, { ["100"] = 2 })
    end), open, "2 units taken out before")
    H.same(OneCraft(function(env) env.FireEvent("MAIL_SHOW") end, 2, 2, 2), { Line(NOW, 100, 2, 1, 900, "1:4:800:40") },
        "a recipe that makes 2")
    -- also when the next craft of the same item closes the batch
    local FM, env, r = Load()
    env.counts["1"] = 40
    r.buys = { (NOW - 3600) .. ",1,40,8000,Tester" }
    env.schematics[900] = Schematic(100, { { 1, 4 } })
    env.C_TradeSkillUI.CraftRecipe(900, 1)
    env.FireEvent("MAIL_SHOW")
    Cast(env, 900)
    Bags(env, { ["1"] = -4, ["100"] = 1 })
    env.clock = env.clock + 1
    env.C_TradeSkillUI.CraftRecipe(900, 1)
    Cast(env, 900)
    Bags(env, { ["1"] = -4, ["100"] = 1 })
    env.clock = env.clock + 5
    env.FlushTimers()
    H.same(r.crafts, { Line(NOW, 100, 1, 1, 900, "1:4:800:40"), Line(NOW + 1, 100, 1, 1, 900, "1:4:800:36") }, "1 unit each")
end)

H.test("crafts: without a readable cast success the bags decide, by the materials' falls and the product's rises", function()
    local FM, env, r = Load()
    local SECRET = {}
    env.issecretvalue = function(v) return v == SECRET end
    env.counts = { ["1"] = 10, ["200"] = 4 }
    env.schematics[904] = Schematic(200, { { 1, 2 } })
    env.C_TradeSkillUI.CraftRecipe(904, 5)
    for i = 1, 5 do
        Cast(env, SECRET)
        Bags(env, { ["1"] = -2, ["200"] = 1 })
        if i == 1 then Bags(env, { ["200"] = -5 }) end -- posted
        if i == 2 then Bags(env, { ["1"] = 4 }) end -- bought
    end
    H.same(r.crafts, { Line(NOW, "200", 5, 5, 904, "1:10:0:10") }, "5 crafts by the falls, 5 units by the rises")
    -- no cast event at all: the same
    env.clock = NOW + 60
    env.FlushTimers()
    env.counts = { ["1"] = 4, ["200"] = 3 }
    env.C_TradeSkillUI.CraftRecipe(904, 2)
    Bags(env, { ["1"] = -2, ["200"] = 1 })
    Bags(env, { ["200"] = -4 })
    Bags(env, { ["1"] = -2, ["200"] = 1 })
    H.eq(r.crafts[2], Line(NOW + 60, "200", 2, 2, 904, "1:4:0:4"), "2 crafts, 2 units")
end)

-- Wild Leather Shoulders of 2026-12-05 19:39: 2 units of 5 crafts, until 1.142 the Profit tab's recipe of the item
-- (materials / units) and 2.5 times the real one
H.test("crafts: the Profit tab's recipe of an item skips a line short of units when another line has it", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/Crafts.lua", "trade/Basis.lua" })
    local r = { crafts = {
        Line(NOW - 7200, "100", 2, 5, 912, "1:40:0:40"),
        Line(NOW - 3600, "100", 3, 3, 912, "1:24:0:30"),
        Line(NOW - 1800, "300", 1, 2, 913, "2:2:0:2"),
    } }
    local recipes = FM.LoggedRecipes(r)
    H.same(recipes["100"], { { key = "1", n = 8 } }, "8 leather a unit, from the line of 3, not 20 from the short one")
    H.same(recipes["300"], { { key = "2", n = 2 } }, "a short line is the recipe when the item has no other")
end)
