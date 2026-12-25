-- ForeverFreeMarket trade/Crafts.lua with trade/Pool.lua: a craft's materials at your pool's average (FRV-225).
-- Rules:
--   * a craft takes its materials at the pool's average of that moment (the moving average behind "you paid", FRV-88):
--     units x average for the units the pool holds. Until 1.66 the craft log worked their cost out from the logs' lots,
--     oldest first, so a material's "you paid" and what a craft booked for the same units could disagree
--   * looted, skinned or gathered materials cost nothing (FRV-395): the pool holds them at 0, so its average is lower
--     by them and no material is without a price. Until 1.104 they counted at their AH price
--   * units of a material the pool does not hold (held where the pool does not look) keep the rule for units nobody
--     recorded: the vendor's price when a vendor sells it without limit, else no cost (units in the pool are from a
--     vendor only when scan/Vendor.lua recorded their purchase, FRV-492)
--   * the pool is set against the bags right before the craft: units collected a moment ago count
--   * the product enters its own pool at the line's copper, so its "you paid" is the sum of its materials' averages
--     also a unit that arrives after the next craft closed its batch (FRV-507): a look takes as many of a line's
--     units as the bags rose, the rest at the next look
--   * units of the product taken out of the mail while its batch is open are no crafted units (FRV-905): they come back
--     at their own cost, a purchase at its price, and the crafted unit costs what its craft cost. A line written before
--     1.225.0 that counted them gives only the units its crafts can make (the schematic's most, not known for Cooking)
--   * the line's format is unchanged ("key:units:copper:held" per material)
--   * while the pool has not started, the lots of the logs as before
--   * the one-time repairs of the craft log replay the purchase log's lots: they leave every line from the bucket's
--     first pool line on (R.craftsPoolAt) as it is
-- A vendor sells item 3 for 30c without limit; the AH price is what the test sets.
local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Vendor.lua", "trade/Crafts.lua", "trade/Cost.lua",
    "trade/Pool.lua" }
local NOW = 1800000000
local LEATHER, THREAD, SCALE, BRACERS = "2318", "3", "8167", "100"

-- A session of "Ada": state.units[key] = what she holds (bags and bank, also what C_Item.GetItemCount says),
-- state.ah[key] = the item's AH price now. Look() = the bags changed and the pool takes its look;
-- Collect(key, n) = mail taken until n units are held; Craft(spell, casts, changes) = Create All, then the bags
-- change by `changes` and the client settles them
local function Session(saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    -- beyond[key] = units of it where the pool does not look (the account bank): a craft may take them
    local state = { units = { ["6948"] = 1 }, ah = {}, beyond = {} }
    env.clock = NOW
    env.ForeverMarketDB = saved
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    env.GetMoney = function() return 100000 end
    env.C_Item = { GetItemCount = function(id) return (state.units[tostring(id)] or 0) + (state.beyond[tostring(id)] or 0) end }
    env.schematics = {}
    env.C_TradeSkillUI = { CraftRecipe = function() end, GetRecipeSchematic = function(spell) return env.schematics[spell] end }
    FM.InitializeSavedData()
    local r = FM.R()
    FM.StockUnits = function()
        local units = {}
        for key, n in pairs(state.units) do
            if n > 0 then units[key] = n end
        end
        return units
    end
    FM.FreshUnitPrice = function(key) return state.ah[key] end
    FM.VendorUnit = function(key) return key == THREAD and 30 or nil end
    FM.Owned = function(key) return state.units[key] or 0, state.units[key] or 0, state.units[key] or 0, state.units[key] or 0 end
    FM.LatestRecord = function() return nil end
    FM.MailOpen = function() return state.mail end -- scan/Ledger.lua's (crafts_test.lua has it loaded)
    r.names[LEATHER], r.names[BRACERS] = "Light Leather", "Turtle Scale Bracers"
    env.FireEvent("PLAYER_LOGIN") -- hooks CraftRecipe
    function state.Look()
        env.FireEvent("BAG_UPDATE_DELAYED")
        return FM.PoolUpdate()
    end
    function state.Collect(key, n)
        state.mail = true
        env.FireEvent("MAIL_SHOW")
        state.units[key] = n
        local looked = state.Look()
        env.FireEvent("MAIL_CLOSED")
        state.mail = false
        return looked
    end
    function state.Craft(spell, casts, changes)
        env.C_TradeSkillUI.CraftRecipe(spell, casts)
        for key, d in pairs(changes) do state.units[key] = (state.units[key] or 0) + d end
        env.FireEvent("BAG_UPDATE_DELAYED")
    end
    return FM, env, state, r
end

-- A recipe's schematic: product and { key, units per craft } basic reagents
local function Schematic(product, reagents)
    local slots = {}
    for i, g in ipairs(reagents) do
        slots[i] = { reagentType = 1, quantityRequired = g[2], reagents = { { itemID = tonumber(g[1]) } } }
    end
    return { outputItemID = tonumber(product), quantityMin = 1, quantityMax = 1, reagentSlotSchematics = slots }
end

local function Line(t, key, units, crafts, spell, mats)
    return string.format("%d,%s,%d,%d,Ada,%d,%s", t, key, units, crafts, spell, mats)
end

-- A purchase from a vendor as scan/Vendor.lua writes it when its units reach the bags (FRV-469): R.vendor
-- "t,b,key,qty,money,char", t = now; since FRV-492 the only units that enter a pool "from a vendor"
local function VendorBuy(env, r, key, qty, money)
    if type(r.vendor) ~= "table" then r.vendor = {} end
    r.vendor[#r.vendor + 1] = table.concat({ tostring(env.clock), "b", key, tostring(qty), tostring(money), "Ada" }, ",")
end

-- An item's pool as "units at average"
local function Pool(FM, key)
    local p = FM.PoolOf(key)
    if not p then return "none" end
    return string.format("%s at %d", tostring(math.floor(p.n + 0.5)), math.floor(p.unit + 0.5))
end

-- 20 leather held at 4s, then 20 more bought at 2s: the pool holds 40 at 3s
local function LeatherAt3s()
    local FM, env, state, r = Session(nil)
    H.eq(state.Look(), true, "the pool starts")
    FM.LogPurchase(LEATHER, 20, 20 * 400)
    state.Collect(LEATHER, 20)
    FM.LogPurchase(LEATHER, 20, 20 * 200)
    state.Collect(LEATHER, 40)
    H.eq(Pool(FM, LEATHER), "40 at 300", "20 at 4s and 20 at 2s: 40 at 3s")
    return FM, env, state, r
end

H.test("craft pool: a craft right after buying 20 at 2s on top of 20 held at 4s books its leather at 3s a unit", function()
    local FM, env, state, r = LeatherAt3s()
    env.schematics[900] = Schematic(BRACERS, { { LEATHER, 4 } })
    state.Craft(900, 2, { [LEATHER] = -8, [BRACERS] = 2 })
    -- the lots of the logs said the oldest units, the 4s ones: 8 x 4s = 32s
    H.same(r.crafts, { Line(NOW, BRACERS, 2, 2, 900, LEATHER .. ":8:2400:40") }, "8 leather at the pool's 3s: 24s")
    state.Look()
    H.eq(Pool(FM, LEATHER), "32 at 300", "the leather left: the same 3s")
    H.eq(Pool(FM, BRACERS), "2 at 1200", "the bracers' you paid: 4 leather at 3s each")
end)

H.test("craft pool: the product's you paid is the sum of its materials' averages at the craft", function()
    local FM, env, state, r = LeatherAt3s()
    -- thread bought from a vendor (the line scan/Vendor.lua writes, FRV-492): in the pool at the 30c paid
    VendorBuy(env, r, THREAD, 5, 150)
    state.units[THREAD] = 5
    state.Look()
    H.eq(Pool(FM, THREAD), "5 at 30", "the thread at the vendor's price")
    env.schematics[901] = Schematic(BRACERS, { { LEATHER, 4 }, { THREAD, 1 } })
    state.Craft(901, 3, { [LEATHER] = -12, [THREAD] = -3, [BRACERS] = 3 })
    H.same(r.crafts, { Line(NOW, BRACERS, 3, 3, 901, LEATHER .. ":12:3600:40/" .. THREAD .. ":3:90:5") }, "the line")
    state.Look()
    H.eq(Pool(FM, BRACERS), "3 at 1230", "4 x 3s + 30c a unit")
    H.eq(FM.PoolOf(BRACERS).cost, 3600 + 90, "the pool's cost is the line's copper")
end)

H.test("craft pool: looted materials cost nothing, a material bought from a vendor counts at the price paid", function()
    local FM, env, state, r = Session(nil)
    state.Look()
    -- scales looted while the AH asks 60c, thread bought from a vendor at 30c, a reagent without any price
    state.ah[SCALE] = 60
    VendorBuy(env, r, THREAD, 2, 60)
    state.units[SCALE], state.units[THREAD], state.units["4"] = 6, 2, 1
    state.Look()
    H.eq(Pool(FM, SCALE), "6 at 0", "the looted scales at no cost")
    H.eq(Pool(FM, THREAD), "2 at 30", "the thread at the 30c paid")
    env.schematics[902] = Schematic(BRACERS, { { SCALE, 3 }, { THREAD, 1 } })
    state.Craft(902, 2, { [SCALE] = -6, [THREAD] = -2, [BRACERS] = 2 })
    H.same(r.crafts, { Line(NOW, BRACERS, 2, 2, 902, SCALE .. ":6:0:6/" .. THREAD .. ":2:60:2") },
        "the scales at no cost, the thread at its price")
    -- a material without any price is no gap any more: it cost nothing
    env.schematics[903] = Schematic(BRACERS, { { "4", 1 } })
    env.clock = NOW + 60
    state.Craft(903, 1, { ["4"] = -1, [BRACERS] = 1 })
    H.eq(r.crafts[2], Line(NOW + 60, BRACERS, 1, 1, 903, "4:1:0:1"), "no price anywhere: no cost")
end)

-- The acceptance case of FRV-395: 6 scales bought at 1s and 4 looted, 5 of them used
H.test("craft pool: a material partly bought and partly looted books the pool's average, the product enters at it", function()
    local FM, env, state, r = Session(nil)
    state.Look()
    FM.LogPurchase(SCALE, 6, 6 * 100)
    state.Collect(SCALE, 6)
    state.ah[SCALE] = 60
    state.units[SCALE] = 10 -- 4 looted
    state.Look()
    H.eq(Pool(FM, SCALE), "10 at 60", "6 at 1s and 4 at no cost: 10 at 60c")
    env.schematics[904] = Schematic(BRACERS, { { SCALE, 5 } })
    state.Craft(904, 1, { [SCALE] = -5, [BRACERS] = 1 })
    H.same(r.crafts, { Line(NOW, BRACERS, 1, 1, 904, SCALE .. ":5:300:10") }, "5 of them at the pool's 60c: 3s")
    state.Look()
    H.eq(r.pool.Ada.items[BRACERS], "1|300|c:" .. NOW .. ":1:300", "the bracers crafted, at the line's 3s")
    H.eq(Pool(FM, SCALE), "5 at 60", "the scales left at the same 60c")
end)

H.test("craft pool: a pool that holds fewer units than the craft uses gives its units, the rest is unrecorded", function()
    local FM, env, state, r = Session(nil)
    state.Look()
    FM.LogPurchase(SCALE, 5, 5 * 200)
    state.Collect(SCALE, 5)
    -- 5 more lie in the account bank, where the pool does not look: the craft may use them
    state.beyond[SCALE] = 5
    state.ah[SCALE] = 60
    env.schematics[904] = Schematic(BRACERS, { { SCALE, 4 } })
    state.Craft(904, 2, { [SCALE] = -5, [BRACERS] = 2 })
    state.beyond[SCALE] = 2
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.same(r.crafts, { Line(NOW, BRACERS, 2, 2, 904, SCALE .. ":8:1000:10") }, "5 at the pool's 2s, 3 at no cost")
    -- a material a vendor sells: the units beyond the pool at the vendor's price
    local FM2, env2, state2, r2 = Session(nil)
    state2.Look()
    VendorBuy(env2, r2, THREAD, 2, 60) -- 2 bought from a vendor at 30c
    state2.units[THREAD] = 2
    state2.Look()
    state2.beyond[THREAD] = 3
    env2.schematics[905] = Schematic(BRACERS, { { THREAD, 5 } })
    state2.Craft(905, 1, { [THREAD] = -2, [BRACERS] = 1 })
    state2.beyond[THREAD] = 0
    env2.FireEvent("BAG_UPDATE_DELAYED")
    H.same(r2.crafts, { Line(NOW, BRACERS, 1, 1, 905, THREAD .. ":5:150:5") }, "2 in the pool and 3 beyond it at 30c")
end)

H.test("craft pool: units collected a moment before the craft are in the pool it reads", function()
    local FM, env, state, r = Session(nil)
    state.Look()
    FM.LogPurchase(LEATHER, 20, 20 * 250)
    -- taken out of the mail; the craft starts before the pool's own look (2 s after a bag change)
    env.FireEvent("MAIL_SHOW")
    state.units[LEATHER] = 20
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("MAIL_CLOSED")
    state.ah[LEATHER] = 900
    env.schematics[900] = Schematic(BRACERS, { { LEATHER, 4 } })
    state.Craft(900, 1, { [LEATHER] = -4, [BRACERS] = 1 })
    H.same(r.crafts, { Line(NOW, BRACERS, 1, 1, 900, LEATHER .. ":4:1000:20") }, "at the 2s 50c they were bought for, not the AH's 9s")
end)

H.test("craft pool: while the pool has not started, the lots of the logs as before", function()
    local FM, env, state, r = Session(nil)
    r.buys = { (NOW - 7200) .. "," .. LEATHER .. ",20,8000,Ada", (NOW - 3600) .. "," .. LEATHER .. ",20,4000,Ada" }
    state.units[LEATHER] = 40
    H.eq(FM.PoolActive(), false, "no look yet")
    env.schematics[900] = Schematic(BRACERS, { { LEATHER, 4 } })
    state.Craft(900, 2, { [LEATHER] = -8, [BRACERS] = 2 })
    H.same(r.crafts, { Line(NOW, BRACERS, 2, 2, 900, LEATHER .. ":8:3200:40") }, "the oldest units of the lots: 8 x 4s")
    H.eq(r.craftsPoolAt, nil, "no line from the pool yet")
end)

H.test("craft pool: the repairs of the craft log leave the lines from the pool as they are", function()
    local FM, env, state, r = LeatherAt3s()
    -- a line from before the pool (the lots: 8 of 40 held, the 4s ones) and the purchases as they are logged
    table.insert(r.crafts, 1, Line(NOW - 3600, BRACERS, 2, 2, 900, LEATHER .. ":8:9999:40"))
    r.buys = { (NOW - 7200) .. "," .. LEATHER .. ",40,16000,Ada", (NOW - 60) .. "," .. LEATHER .. ",20,8000,Ada",
        (NOW - 30) .. "," .. LEATHER .. ",20,4000,Ada" }
    env.schematics[900] = Schematic(BRACERS, { { LEATHER, 4 } })
    env.clock = NOW + 10
    state.Craft(900, 2, { [LEATHER] = -8, [BRACERS] = 2 })
    H.eq(r.craftsPoolAt, NOW + 10, "the bucket's first line from the pool is marked")
    local fromPool = r.crafts[2]
    H.eq(fromPool, Line(NOW + 10, BRACERS, 2, 2, 900, LEATHER .. ":8:2400:40"), "the line from the pool")
    r.craftsRepair = nil
    local result = FM.RepairCrafts(r)
    H.eq(r.crafts[1], Line(NOW - 3600, BRACERS, 2, 2, 900, LEATHER .. ":8:3200:40"), "the old line is mended from the lots")
    H.eq(r.crafts[2], fromPool, "the pool's line is not touched")
    H.same({ result.lines, result.mats }, { 1, 1 }, "one line, one material")
    H.eq(FM.RepairCraftBasis(r, { (NOW - 7200) .. "," .. LEATHER .. ",40,20000,Ada" }), 0, "the purchase log's repair leaves it too")
    H.eq(r.crafts[2], fromPool, "still as the pool wrote it")
end)

-- FRV-507: the next craft (ForeverCraftQueue's next row) closed the batch right after its last cast, before that cast's
-- bracers arrived. The line has both; the pool's look at the next craft takes the one in the bags, the other enters
-- at the line's copper when it arrives (until 1.142 the look marked the whole line and it came in at no cost)
H.test("craft pool: a unit that arrives after the next craft closed its batch enters at the line's copper", function()
    local FM, env, state, r = LeatherAt3s()
    env.schematics[902] = Schematic(BRACERS, { { LEATHER, 4 } })
    env.schematics[903] = Schematic(SCALE, { { LEATHER, 2 } })
    env.C_TradeSkillUI.CraftRecipe(902, 2)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-1", 902)
    state.units[LEATHER], state.units[BRACERS] = 36, 1
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-2", 902)
    state.units[LEATHER] = 32 -- the second craft's leather is gone, its bracers are on their way
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.C_TradeSkillUI.CraftRecipe(903, 1)
    H.eq(r.crafts[1], Line(NOW, BRACERS, 2, 2, 902, LEATHER .. ":8:2400:40"), "the line has both bracers")
    H.eq(Pool(FM, BRACERS), "1 at 1200", "the look at the next craft took the one in the bags")
    state.units[BRACERS] = 2
    state.Look()
    H.eq(Pool(FM, BRACERS), "2 at 1200", "the second at the line's copper, not at no cost")
    H.eq(FM.PoolOf(BRACERS).cost, 2400, "the pool's cost is the line's copper")
end)

-- 2 bracers crafted at 12s each and posted; a third is crafted, and while it casts both auctions are cancelled and
-- taken out of the mail (the Gloves of the Greatfather of 2026-12-20). during = what else comes out of the mail then
local function CancelledDuringCraft(during)
    local FM, env, state, r = Session(nil)
    H.eq(state.Look(), true, "the pool starts")
    env.schematics[900] = Schematic(BRACERS, { { LEATHER, 4 } })
    FM.LogPurchase(LEATHER, 40, 40 * 300)
    state.Collect(LEATHER, 40)
    state.Craft(900, 2, { [LEATHER] = -8, [BRACERS] = 2 })
    state.Look()
    H.eq(Pool(FM, BRACERS), "2 at 1200", "2 bracers at 12s")
    env.clock = NOW + 600
    env.FlushTimers() -- the first batch has ended
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(env.clock), "Ada", BRACERS, FM.Enc(2), FM.Enc(9000), "2", "i" }, ",")
    state.units[BRACERS] = 0
    state.Look()
    H.eq(FM.PoolPosted(BRACERS).n, 2, "both on the AH")
    env.clock = NOW + 1200
    env.C_TradeSkillUI.CraftRecipe(900, 1)
    state.Collect(BRACERS, 2)
    H.eq(Pool(FM, BRACERS), "2 at 1200", "the cancelled ones are back at their 12s")
    H.eq(r.pool.Ada.out[BRACERS], nil, "nothing left on the AH")
    if during then during(FM, env, state, r) end
    env.clock = NOW + 1245
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 900)
    state.units[LEATHER], state.units[BRACERS] = state.units[LEATHER] - 4, state.units[BRACERS] + 1
    state.Look()
    return FM, env, state, r
end

-- The mail of a won auction of 2 bracers for 1g
local function WonBracers(FM)
    FM.PoolMail({ "Ada", "buyer", "Turtle Scale Bracers", "Seller", FM.Enc(2), FM.Enc(10000), FM.Enc(10000), FM.Enc(0), FM.Enc(0) })
end

H.test("craft pool: 2 auctions taken back while a third is crafted: 1 crafted unit at its cost, the 2 at theirs (FRV-905)", function()
    local FM, env, state, r = CancelledDuringCraft()
    H.eq(r.crafts[2], Line(NOW + 1200, BRACERS, 1, 1, 900, LEATHER .. ":4:1200:32"), "1 craft made 1 unit")
    H.eq(Pool(FM, BRACERS), "3 at 1200", "3 bracers that cost 12s each")
    H.eq(FM.PoolOf(BRACERS).cost, 3600, "36s in all")
    -- no unit of the line is left over: the next ones that arrive are the purchase
    env.clock = NOW + 3600
    WonBracers(FM)
    state.Collect(BRACERS, 5)
    H.eq(#r.pool.Ada.wait, 0, "nothing waits")
    H.eq(FM.PoolOf(BRACERS).cost, 3600 + 10000, "3 at 12s and 2 bought for 1g")
end)

H.test("craft pool: a purchase collected while the item is crafted enters by its waiting line, not as crafted (FRV-905)", function()
    local FM, _, _, r = CancelledDuringCraft(function(FM, env, state, r)
        WonBracers(FM)
        H.eq(#r.pool.Ada.wait, 1, "the purchase waits")
        state.Collect(BRACERS, 4)
        H.eq(#r.pool.Ada.wait, 0, "its units took it")
        H.eq(FM.PoolOf(BRACERS).cost, 2400 + 10000, "at their price")
    end)
    H.eq(r.crafts[2], Line(NOW + 1200, BRACERS, 1, 1, 900, LEATHER .. ":4:1200:32"), "1 craft made 1 unit")
    H.eq(FM.PoolOf(BRACERS).cost, 2400 + 10000 + 1200, "and the crafted one at its materials")
end)

H.test("craft pool: a line of before 1.225.0 with more units than its crafts make gives only those (FRV-905)", function()
    local function Old(prof, most, units)
        local FM, env, state, r = Session(nil)
        state.Look()
        env.schematics[900] = Schematic(BRACERS, { { LEATHER, 4 } })
        env.schematics[900].quantityMax = most
        FM.Sources = function() return { crafts = { { spell = 900, key = BRACERS, profName = prof } } } end
        env.clock = NOW + 60
        r.crafts = { Line(NOW + 60, BRACERS, units, 1, 900, LEATHER .. ":4:1200:32") }
        state.units[BRACERS] = 1
        state.Look()
        return FM, env, state
    end
    local FM, env, state = Old("Leatherworking", 1, 3)
    H.eq(Pool(FM, BRACERS), "1 at 1200", "the unit at what the craft cost, not a third of it")
    WonBracers(FM)
    env.clock = NOW + 120
    state.Collect(BRACERS, 3)
    H.eq(FM.PoolOf(BRACERS).cost, 1200 + 10000, "the next 2 are the purchase, not the line's other units")
    H.eq(Pool((Old("Leatherworking", 3, 3)), BRACERS), "1 at 400", "a recipe that makes up to 3: a third each")
    H.eq(Pool((Old("Cooking", 1, 2)), BRACERS), "1 at 600", "Cooking: Master Chef's extra unit is a crafted one")
    H.eq(Pool((Old(nil, 1, 2)), BRACERS), "1 at 600", "a recipe of an unknown profession: as the line says")
end)
