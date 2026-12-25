-- ForeverFreeMarket scan/SeedLog.lua: which plants and combines of herb seeds the seed log books (FM.SeedSpellCast,
-- FM.SeedCastStart, FM.SeedLootReady, FM.SeedBagUpdate, FM.SeedCheck, and the gather log handing it each new line), its
-- limits, and the shared reading FM.SeedResults. FRV-526.
-- Rules:
--   * a plant is the player's own cast of a "Plant Seeds" spell, the tier by the spell (the cast or the item's use
--     spell; a second one of the same tier within 2 s is the same plant); a secret spell ID and someone else's cast are
--     none. It waits as an open plant (time, tier, map, place, character) in the saved data, so a reload keeps it
--   * its result: a herb the gather log books 7 to 16 minutes later on the same map within 30 yards (the map's size in
--     yards from the client), or a loot window of a grown herb creature; the nearest open plant gets the items (the
--     newest of a tie), and the gather's line is marked "p". A plant nobody picked closes after 16 minutes as one that
--     gave nothing
--   * a combine: the cast of a "Hybridize Seeds" spell; what came out = the change of the five items' bag counts from
--     its start to the first bag update after its success that shows something came out, plus the two seeds that went
--     in. Nothing out within 3 s books nothing; casts in a row each close at the next one's start
--   * the log: "kind,t,tier,char,items" lines, 1000 at most; a reading takes, per kind and tier, the newest 200 results
--     not older than 90 days

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/FarmLog.lua", "scan/GatherLog.lua",
    "scan/SeedLog.lua" }

local HERB = 1235236
local PLANT_UNCOMMON, USE_UNCOMMON, PLANT_COMMONPLACE, PLANT_UNUSUAL = 1282731, 1282736, 1282389, 1282732
local COMBINE_UNCOMMON = 1282618
local MAGEROYAL_NODE = "GameObject-0-5250-0-12-1620-0000ABCD01"
local GROWN_HERB = "Creature-0-5250-0-12-259199-0000ABCD02"
local CORPSE = "Creature-0-5250-0-12-1234-0000ABCD07"
local COMMONPLACE, UNCOMMON, UNUSUAL, RUINED = 268415, 268416, 268417, 291874
local T0 = 1797000000

-- The AddOn on map 1429 (3000 x 2000 yards: a tenth of a percent is 3 yards across and 2 down) at env.pos, Herbalism
-- 40; loot windows from env.loot (slots { guid, item, qty }), bags from env.bags = { [itemID] = units }. db: the saved
-- data to load (a reload), else empty
local function Load(db)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = db or { realms = {} }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.playerMap = 1429
    env.pos = { x = 0.436, y = 0.709 }
    env.C_Map.GetPlayerMapPosition = function(map, unit)
        if map ~= 1429 or unit ~= "player" or not env.pos then return nil end
        return { x = env.pos.x, y = env.pos.y }
    end
    env.C_Map.GetMapWorldSize = function(map)
        if map == 1429 then return 3000, 2000 end
        return 0, 0
    end
    env.loot = {}
    env.GetNumLootItems = function() return #env.loot end
    env.GetLootSlotLink = function(slot)
        return "|cffffffff|Hitem:" .. env.loot[slot].item .. "::::::::20:::::|h[Item]|h|r"
    end
    env.GetLootSourceInfo = function(slot)
        local s = env.loot[slot]
        if not s.guid then return nil end
        return s.guid, s.qty or 1
    end
    env.GetLootSlotInfo = function(slot) return "icon", "Item", env.loot[slot].qty or 1 end
    env.C_Spell = { GetSpellName = function(id)
        if id == HERB then return "Herb Gathering" end
        return nil
    end }
    env.GetProfessions = function() return 1, nil, nil, nil, nil end
    env.GetProfessionInfo = function(index)
        if index == 1 then return "Herbalism", "icon", 40, 75, 1, 0, 182 end
    end
    env.bags = {}
    FM.InitializeSavedData()
    FM.BagSlots = function()
        local out = {}
        for id, n in pairs(env.bags) do out[#out + 1] = { id = id, count = n } end
        return out
    end
    env.clock = T0
    return FM, env, FM.R()
end

-- A herb picked at env.pos with its loot window
local function Pick(FM, env, items)
    FM.GatherSpellCast("player", "Cast-H", HERB)
    env.clock = env.clock + 0.5
    env.loot = {}
    for _, it in ipairs(items) do env.loot[#env.loot + 1] = { guid = MAGEROYAL_NODE, item = it[1], qty = it[2] } end
    FM.GatherLootReady()
end

local function Plant(FM, spell)
    FM.SeedSpellCast("player", "Cast-P", spell)
end

H.test("seed log: a plant waits as an open plant, its use spell within 2 s is the same plant", function()
    local FM, env, r = Load()
    Plant(FM, PLANT_UNCOMMON)
    env.clock = env.clock + 1
    Plant(FM, USE_UNCOMMON) -- the item's use spell of the same plant
    H.same(r.seedPlants, { T0 .. ",2,1429,436,709," .. FM.PlayerName() }, "one open plant: time, tier, map, place, character")
    H.same(r.seeds, {}, "nothing booked yet")
    env.clock = env.clock + 5
    Plant(FM, PLANT_UNCOMMON) -- 6 s later: another seed
    H.eq(#r.seedPlants, 2, "a second plant")
    FM.SeedSpellCast("player", "Cast-X", 133) -- any other spell
    FM.SeedSpellCast("target", "Cast-Y", PLANT_UNUSUAL) -- someone else's cast
    local secret = setmetatable({}, { __secret = true })
    env.issecretvalue = function(v) return v == secret end
    FM.SeedSpellCast("player", "Cast-Z", secret)
    H.eq(#r.seedPlants, 2, "none of those plants")
end)

H.test("seed log: the herb picked 7 to 16 minutes later within 30 yards is the plant's result, its gather line marked", function()
    local FM, env, r = Load()
    Plant(FM, PLANT_UNCOMMON)
    env.clock = T0 + 5 * 60
    Pick(FM, env, { { 785, 2 } }) -- 5 minutes later: no grown herb yet
    H.eq(#r.seeds, 0, "too early: no result")
    H.eq(FM.ParseGather(r.gather[1]).flag, "", "a world node's line")
    env.clock = T0 + 9 * 60
    env.pos = { x = 0.444, y = 0.709 } -- 8 tenths across: 24 yards
    Pick(FM, env, { { 785, 2 }, { UNCOMMON, 1 } })
    H.same(r.seeds, { "p," .. T0 .. ",2," .. FM.PlayerName() .. ",785:2/268416:1" }, "the plant booked with its items")
    H.same(r.seedPlants, {}, "no open plant left")
    local g = FM.ParseGather(r.gather[2])
    H.eq(g.flag, FM.GATHER_PLANT, "the gather's line marked a plant's result")
    H.eq(FM.GatherSums(r.gather, FM.GATHER_HERBALISM).totals["1620"].gathers, 1, "no world node: Farm counts only the first")
end)

H.test("seed log: a herb picked farther than 30 yards, on another map or after 16 minutes is no result", function()
    local FM, env, r = Load()
    Plant(FM, PLANT_UNCOMMON)
    env.clock = T0 + 9 * 60
    env.pos = { x = 0.447, y = 0.709 } -- 11 tenths across: 33 yards
    Pick(FM, env, { { 785, 1 } })
    env.pos = { x = 0.436, y = 0.725 } -- 16 tenths down: 32 yards
    Pick(FM, env, { { 785, 1 } })
    H.eq(#r.seeds, 0, "too far")
    env.playerMap, env.pos = 1430, { x = 0.436, y = 0.709 }
    Pick(FM, env, { { 785, 1 } })
    H.eq(#r.seeds, 0, "another map")
    env.playerMap = 1429
    env.clock = T0 + 16 * 60 + 2
    Pick(FM, env, { { 785, 1 } })
    H.same(r.seeds, { "p," .. T0 .. ",2," .. FM.PlayerName() .. "," }, "after 16 minutes: the plant gave nothing")
    for _, line in ipairs(r.gather) do H.eq(FM.ParseGather(line).flag, "", "no line marked") end
end)

H.test("seed log: a plant nobody picked closes after 16 minutes as one that gave nothing", function()
    local FM, env, r = Load()
    Plant(FM, PLANT_COMMONPLACE)
    FM.SeedCheck(T0 + 16 * 60)
    H.eq(#r.seeds, 0, "16 minutes: still open")
    FM.SeedCheck(T0 + 16 * 60 + 1)
    H.same(r.seeds, { "p," .. T0 .. ",1," .. FM.PlayerName() .. "," }, "booked with no items")
    H.same(r.seedPlants, {}, "closed")
    local res = FM.SeedResults(r.seeds, FM.SEED_PLANT, 1, T0 + 3600)
    H.same({ res.n, res.nothing }, { 1, 1 }, "one plant, it gave nothing")
end)

H.test("seed log: a grown herb creature's loot is the nearest plant's result, once per creature", function()
    local FM, env, r = Load()
    Plant(FM, PLANT_UNUSUAL)
    env.clock = T0 + 10 * 60
    FM.GatherSpellCast("player", "Cast-H", HERB)
    env.loot = { { guid = GROWN_HERB, item = 3818, qty = 2 }, { guid = GROWN_HERB, item = UNUSUAL, qty = 1 } }
    FM.GatherLootReady() -- the gather log: a creature's window ends its cast without a line
    FM.SeedLootReady()
    FM.SeedLootReady() -- the same window once more
    H.same(r.gather, {}, "no gather line")
    H.same(r.seeds, { "p," .. T0 .. ",3," .. FM.PlayerName() .. ",3818:2/268417:1" }, "the plant booked once")
    -- a corpse is no grown herb
    Plant(FM, PLANT_UNUSUAL)
    env.clock = env.clock + 9 * 60
    env.loot = { { guid = CORPSE, item = 3818, qty = 1 } }
    FM.SeedLootReady()
    H.eq(#r.seeds, 1, "a corpse's loot: nothing")
    H.eq(#r.seedPlants, 1, "the plant still open")
end)

H.test("seed log: of two open plants the nearest gets the herb, the newest of a tie", function()
    local FM, env, r = Load()
    Plant(FM, PLANT_COMMONPLACE) -- A at (43.6, 70.9)
    env.clock = T0 + 30
    env.pos = { x = 0.446, y = 0.709 } -- B 30 yards east, Unusual
    Plant(FM, PLANT_UNUSUAL)
    env.clock = T0 + 9 * 60
    env.pos = { x = 0.443, y = 0.709 } -- 21 yards from A, 9 from B
    Pick(FM, env, { { 3818, 1 } })
    H.same(r.seeds, { "p," .. (T0 + 30) .. ",3," .. FM.PlayerName() .. ",3818:1" }, "B, the nearer one")
    env.pos = { x = 0.436, y = 0.709 }
    Pick(FM, env, { { 2447, 3 } })
    H.eq(r.seeds[2], "p," .. T0 .. ",1," .. FM.PlayerName() .. ",2447:3", "then A")
    -- two seeds in one Greenhouse: the second replaced the first, so its herb is the newer plant's
    env.clock = T0 + 3600
    Plant(FM, PLANT_COMMONPLACE)
    env.clock = T0 + 3600 + 60
    Plant(FM, PLANT_UNCOMMON)
    env.clock = T0 + 3600 + 10 * 60
    Pick(FM, env, { { 785, 2 } })
    H.eq(r.seeds[3], "p," .. (T0 + 3660) .. ",2," .. FM.PlayerName() .. ",785:2", "the newer of the tie")
    FM.SeedCheck(T0 + 3600 + 17 * 60)
    H.eq(r.seeds[4], "p," .. (T0 + 3600) .. ",1," .. FM.PlayerName() .. ",", "the replaced one gave nothing")
end)

H.test("seed log: an open plant survives a reload and gets its herb after it", function()
    local FM, env, r = Load()
    Plant(FM, PLANT_UNCOMMON)
    local db = env.ForeverMarketDB
    local FM2, env2, r2 = Load(db) -- /reload: the saved data comes back
    H.eq(r2, r, "the same realm data")
    env2.clock = T0 + 12 * 60
    Pick(FM2, env2, { { 2450, 1 } })
    H.same(r2.seeds, { "p," .. T0 .. ",2," .. FM2.PlayerName() .. ",2450:1" }, "booked after the reload")
end)

H.test("seed log: without the map's size the place counts within 1% of the map", function()
    local FM, env, r = Load()
    env.C_Map.GetMapWorldSize = nil
    Plant(FM, PLANT_UNCOMMON)
    env.clock = T0 + 9 * 60
    env.pos = { x = 0.447, y = 0.709 } -- 11 tenths: too far
    Pick(FM, env, { { 785, 1 } })
    H.eq(#r.seeds, 0, "11 tenths of a percent: no result")
    env.pos = { x = 0.446, y = 0.709 }
    Pick(FM, env, { { 785, 1 } })
    H.eq(#r.seeds, 1, "10 tenths: the result")
end)

-- A combine of two Uncommon seeds: its start, its success 3 s later, then the bags as `after` at the next update
local function Combine(FM, env, after)
    FM.SeedCastStart("player", "Cast-C", COMBINE_UNCOMMON)
    env.clock = env.clock + 3
    FM.SeedSpellCast("player", "Cast-C", COMBINE_UNCOMMON)
    if after then
        env.bags = after
        FM.SeedBagUpdate()
    end
end

H.test("seed log: a combine books what came out: the next tier, the same tier, ruined", function()
    local FM, env, r = Load()
    env.bags = { [UNCOMMON] = 10, [COMMONPLACE] = 4, [2447] = 7 }
    Combine(FM, env, { [UNCOMMON] = 8, [UNUSUAL] = 1, [COMMONPLACE] = 4, [2447] = 7 })
    H.same(r.seeds, { "c," .. (T0 + 3) .. ",2," .. FM.PlayerName() .. ",268417:1" }, "the next tier's seed")
    Combine(FM, env, { [UNCOMMON] = 9, [UNUSUAL] = 1, [COMMONPLACE] = 4, [2447] = 7 })
    H.eq(r.seeds[2], "c," .. (T0 + 6) .. ",2," .. FM.PlayerName() .. ",268416:3", "three of the same tier")
    Combine(FM, env, { [UNCOMMON] = 7, [UNUSUAL] = 1, [RUINED] = 1, [COMMONPLACE] = 4, [2447] = 7 })
    H.eq(r.seeds[3], "c," .. (T0 + 9) .. ",2," .. FM.PlayerName() .. ",291874:1", "Ruined Herb Seeds")
    local res = FM.SeedResults(r.seeds, FM.SEED_COMBINE, 2, T0 + 60)
    H.same({ res.n, res.items, res.nothing }, { 3, { ["268417"] = 1, ["268416"] = 3, ["291874"] = 1 }, 0 }, "three casts")
end)

H.test("seed log: a combine with no change within 3 s books nothing; the seeds gone first wait for what came out", function()
    local FM, env, r = Load()
    env.bags = { [UNCOMMON] = 10 }
    Combine(FM, env, { [UNCOMMON] = 10 }) -- no change
    env.clock = env.clock + 4
    env.bags = { [UNCOMMON] = 8, [UNUSUAL] = 1 }
    FM.SeedBagUpdate() -- 4 s after the success
    H.same(r.seeds, {}, "nothing within 3 s: nothing booked")
    env.bags = { [UNCOMMON] = 8 }
    Combine(FM, env, { [UNCOMMON] = 6 }) -- the two seeds went, nothing came yet
    H.same(r.seeds, {}, "nothing came out yet")
    env.clock = env.clock + 1
    env.bags = { [UNCOMMON] = 6, [UNUSUAL] = 1 }
    FM.SeedBagUpdate()
    FM.SeedBagUpdate()
    H.eq(#r.seeds, 1, "booked once")
    H.eq(FM.ParseSeed(r.seeds[1]).items["268417"], 1, "the Unusual seed")
end)

H.test("seed log: casts in a row each close at the next one's start", function()
    local FM, env, r = Load()
    env.bags = { [UNCOMMON] = 10 }
    FM.SeedCastStart("player", "C1", COMBINE_UNCOMMON)
    env.clock = env.clock + 3
    FM.SeedSpellCast("player", "C1", COMBINE_UNCOMMON)
    env.bags = { [UNCOMMON] = 8, [UNUSUAL] = 1 } -- no update came before the next start
    env.clock = env.clock + 0.1
    FM.SeedCastStart("player", "C2", COMBINE_UNCOMMON)
    H.eq(#r.seeds, 1, "the first closed at the second's start")
    env.clock = env.clock + 3
    FM.SeedSpellCast("player", "C2", COMBINE_UNCOMMON)
    env.bags = { [UNCOMMON] = 6, [UNUSUAL] = 1, [RUINED] = 1 }
    FM.SeedBagUpdate()
    H.same({ FM.ParseSeed(r.seeds[1]).items, FM.ParseSeed(r.seeds[2]).items },
        { { ["268417"] = 1 }, { ["291874"] = 1 } }, "each its own result")
end)

H.test("seed log: 1000 lines at most, the oldest go", function()
    local FM, env, r = Load()
    for i = 1, 1000 do r.seeds[i] = "c," .. (T0 + i) .. ",1,Old,268415:3" end
    env.bags = { [UNCOMMON] = 10 }
    env.clock = T0 + 5000
    Combine(FM, env, { [UNCOMMON] = 8, [UNUSUAL] = 1 })
    H.eq(#r.seeds, 1000, "still 1000")
    H.eq(r.seeds[1], "c," .. (T0 + 2) .. ",1,Old,268415:3", "the oldest went")
    H.eq(FM.ParseSeed(r.seeds[1000]).kind, FM.SEED_COMBINE, "the new one is last")
end)

H.test("seed log: a reading takes the newest 200 results of a kind and tier, none older than 90 days", function()
    local FM = Load()
    local DAY = 86400
    local now = T0 + 100 * DAY
    local lines = {}
    -- 30 Uncommon plants 95 days ago (outside), then 250 within the window, every 5th gave nothing
    for i = 1, 30 do lines[#lines + 1] = string.format("p,%d,2,A,785:1", now - 95 * DAY + i) end
    for i = 1, 250 do
        lines[#lines + 1] = i % 5 == 0 and string.format("p,%d,2,A,", now - 80 * DAY + i)
            or string.format("p,%d,2,A,785:%d", now - 80 * DAY + i, i <= 50 and 9 or 1)
    end
    lines[#lines + 1] = "c," .. (now - 10) .. ",2,A,268417:1" -- a combine
    lines[#lines + 1] = "p," .. (now - 10) .. ",3,A,3818:1" -- another tier
    lines[#lines + 1] = "broken"
    local res = FM.SeedResults(lines, FM.SEED_PLANT, 2, now)
    H.eq(res.n, 200, "200 results")
    H.eq(res.nothing, 40, "40 of them gave nothing")
    H.eq(res.items["785"], 160, "the newest 200: the 9s of the first 50 left out")
    H.eq(res.per["785"], 0.8, "0.8 a plant")
    H.same({ res.last, res.first }, { now - 80 * DAY + 250, now - 80 * DAY + 51 }, "newest and oldest taken")
    local none = FM.SeedResults(lines, FM.SEED_PLANT, 2, now + 90 * DAY)
    H.same({ none.n, none.nothing }, { 0, 0 }, "all older than 90 days: none")
    H.eq(FM.SeedResults(lines, FM.SEED_COMBINE, 2, now).n, 1, "the combine apart")
end)

H.test("seed log: a stray bucket of the realm's own character gives its seed lines to the realm by their time", function()
    local GUID = "Player-6842-00CB83C3"
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local main = { charInfo = { Tester = { guid = GUID, seen = 100 } }, seeds = { "p,100,1,A,2447:1", "c,300,2,A,268417:1" } }
    local stray = { charInfo = { Tester = { guid = GUID } }, seeds = { "p,200,1,A,2447:2" } }
    env.ForeverMarketDB = { realms = { ["Old Realm-Alliance"] = main, ["-Alliance"] = stray } }
    env.GetRealmName = function() return "" end
    env.UnitGUID = function() return GUID end
    env.UnitFactionGroup = function() return "Alliance", "Alliance" end
    FM.InitializeSavedData()
    local r = FM.R()
    H.eq(r, main, "the realm's bucket")
    H.same(r.seeds, { "p,100,1,A,2447:1", "p,200,1,A,2447:2", "c,300,2,A,268417:1" }, "joined in time order")
    H.eq(env.ForeverMarketDB.realms["-Alliance"], nil, "the stray bucket is gone")
end)

-- FRV-917: a pick past Apprentice was no gather, so its plant closed as one that gave nothing
H.test("seed log: a planted seed's herb picked with a later rank of Herb Gathering is the plant's result", function()
    for _, spell in ipairs({ 2366, 2368, 3570, 11993 }) do
        local FM, env, r = Load()
        env.C_Spell.GetSpellName = function() return nil end -- the IDs alone decide
        Plant(FM, PLANT_UNCOMMON)
        env.clock = T0 + 9 * 60
        FM.GatherSpellCast("player", "Cast-H", spell)
        env.clock = env.clock + 0.5
        env.loot = { { guid = MAGEROYAL_NODE, item = 785, qty = 3 } }
        FM.GatherLootReady()
        env.clock = T0 + 17 * 60
        FM.SeedCheck(env.clock) -- past 16 minutes an open plant closes with nothing
        H.same(r.seeds, { "p," .. T0 .. ",2," .. FM.PlayerName() .. ",785:3" }, "the herbs of the pick with " .. spell)
    end
end)
