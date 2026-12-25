-- ForeverFreeMarket scan/GatherLog.lua: which gathers the gather log books (FM.GatherSpellCast, FM.GatherLootReady,
-- FM.GatherBagUpdate), its limits, and the shared functions its readers use (FM.GatherSums, FM.GatherNewest,
-- FM.GatherVeins, FM.VeinSums). FRV-524, with the ore veins of FRV-531 and their sums of FRV-538.
-- Rules:
--   * a gather is the player's own cast of a gather spell (Herbalism 1235236, 2366, 2368, 3570, 11993 (FRV-917), Mining
--     1235230, 2575, 2576, 3564, 10248, or a spell with the client's name of any of them); a secret spell ID and someone else's cast are none
--   * its loot within 3 s: the loot window's items of a GameObject source (the node its object ID, the mark the end
--     of its spawn part), else, with an empty window (auto loot), the rise of the bag counts at the first
--     BAG_UPDATE_DELAYED that shows one (the node "i" and the main item). One cast books one line; a cast without
--     loot and a loot without a cast book nothing; a corpse's window ends the cast with nothing; the farm log's mobs
--     are not touched
--   * a line: t, skill line, node, mark, map, x, y (tenths of a percent), character, skill, items, flag; 3000 lines and
--     180 days at most
--   * the sums per node and map (gathers, units, the gathers each item came in, the lowest skill, the zone's active
--     time: gaps of up to 5 minutes, to the map of the gather that closes them) and per node over all maps leave out
--     the lines the seed log marked; a line without a GUID takes the object node of its main item
--   * a vein: the hits of one mark, node and map within 5 minutes; unmarked hits right after each other within 30 s;
--     objects of one name (FM.VEINS' kind) are one kind of vein
--   * the sums of veins (FRV-538): one vein counts as one gather; a vein whose character hit another node at most 5
--     minutes before it is paced, and its time runs from that hit to its own last one
--   * the skill: the client's list; 0 when that was read and does not name the profession (FRV-542); ForeverArtisan's
--     only when it could not be read

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/FarmLog.lua", "scan/GatherLog.lua" }

local HERB, MINE = 1235236, 1235230
local PEACEBLOOM_NODE = "GameObject-0-5250-0-12-1618-0000ABCD01"
local COPPER_VEIN = "GameObject-0-5250-0-12-1731-00003F2A9C"
local CORPSE = "Creature-0-5250-0-12-1234-0000ABCD07"

-- The AddOn with an empty realm bucket on map 1429 at (43.6, 70.9), Herbalism 40 and Mining 60 in the client's
-- profession list; loot windows come from env.loot: a list of slots { guid, item, qty } (guid nil: no readable
-- source), bags from env.bags = { [itemID] = units }
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = { realms = {} }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.playerMap = 1429
    env.C_Map.GetPlayerMapPosition = function(map, unit)
        if map ~= 1429 or unit ~= "player" then return nil end
        return { x = 0.4361, y = 0.7094, GetXY = function(self) return self.x, self.y end }
    end
    env.loot = {}
    env.GetNumLootItems = function() return #env.loot end
    env.GetLootSlotType = function() return 1 end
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
        if id == 2366 or id == HERB or id == 1299001 then return "Herb Gathering" end
        if id == 2575 or id == MINE then return "Mining" end
        if id == 133 then return "Fireball" end
        return nil
    end }
    env.GetProfessions = function() return 1, 2, nil, nil, nil end
    env.GetProfessionInfo = function(index)
        if index == 1 then return "Herbalism", "icon", 40, 75, 1, 0, 182 end
        if index == 2 then return "Mining", "icon", 60, 75, 1, 0, 186 end
    end
    env.bags = {}
    FM.InitializeSavedData()
    FM.BagSlots = function()
        local out = {}
        for id, n in pairs(env.bags) do out[#out + 1] = { id = id, count = n } end
        return out
    end
    return FM, env, FM.R()
end

local function Gather(FM, env, spell, loot)
    FM.GatherSpellCast("player", "Cast-1", spell or HERB)
    env.clock = env.clock + 0.5
    env.loot = loot
    FM.GatherLootReady()
end

H.test("gather log: a herb pick with its loot window books one line with the node, mark, place and items", function()
    local FM, env, r = Load()
    env.clock = 1797000000
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 3 }, { guid = PEACEBLOOM_NODE, item = 268415 } })
    FM.GatherLootReady() -- the window's LOOT_READY once more
    FM.FarmLootReady() -- the farm log reads the same window
    H.same(r.gather, { "1797000000,182,1618,ABCD01,1429,436,709," .. FM.PlayerName() .. ",40,2447:3/268415:1," },
        "one line")
    local g = FM.ParseGather(r.gather[1])
    H.same({ g.t, g.line, g.node, g.mark, g.map, g.x, g.y, g.skill, g.flag }, { 1797000000, 182, "1618", "ABCD01", 1429,
        436, 709, 40, "" }, "its fields")
    H.same(g.items, { ["2447"] = 3, ["268415"] = 1 }, "its items")
    H.same(r.farm.mobs or {}, {}, "the farm log's mobs untouched")
end)

-- How many lines a cast of the spell with this node's loot books
local function Booked(FM, env, r, spell, node, item)
    local before = #r.gather
    env.clock = env.clock + 100
    Gather(FM, env, spell, { { guid = node, item = item, qty = 2 } })
    return #r.gather - before
end

-- FRV-917: with 2366 alone no pick past Apprentice was booked
H.test("gather log: every rank of Herb Gathering is a herb pick, as every rank of Mining is a vein hit", function()
    local FM, env, r = Load()
    env.C_Spell.GetSpellName = function() return nil end -- the IDs alone decide
    for _, spell in ipairs({ 1235236, 2366, 2368, 3570, 11993 }) do
        H.eq(Booked(FM, env, r, spell, PEACEBLOOM_NODE, 2447), 1, "Herb Gathering " .. spell)
        H.eq(FM.ParseGather(r.gather[#r.gather]).line, 182, "Herbalism's line")
    end
    for _, spell in ipairs({ 1235230, 2575, 2576, 3564, 10248 }) do
        H.eq(Booked(FM, env, r, spell, COPPER_VEIN, 2770), 1, "Mining " .. spell)
        H.eq(FM.ParseGather(r.gather[#r.gather]).line, 186, "Mining's line")
    end
end)

H.test("gather log: a spell with the client's name of any listed gather spell counts, not only the first one's", function()
    local FM, env, r = Load()
    local names = { [1235236] = "Kräuterkunde", [2368] = "Kräutersammeln", [1299001] = "Kräutersammeln",
        [1299002] = "Kräuterkunde", [1299003] = "Herb Gathering", [1235230] = "Bergbau", [1299004] = "Bergbau" }
    env.C_Spell.GetSpellName = function(id) return names[id] end
    H.eq(Booked(FM, env, r, 1299001, PEACEBLOOM_NODE, 2447), 1, "the name of 2368")
    H.eq(Booked(FM, env, r, 1299002, PEACEBLOOM_NODE, 2447), 1, "the name of 1235236")
    H.eq(Booked(FM, env, r, 1299004, COPPER_VEIN, 2770), 1, "Mining's name")
    H.eq(Booked(FM, env, r, 1299003, PEACEBLOOM_NODE, 2447), 0, "the English name only when the client names none")
end)

H.test("gather log: with auto loot the bags' rise at the first update that shows one books it, the main item its node", function()
    local FM, env, r = Load()
    env.bags = { [2447] = 5, [765] = 2 }
    env.clock = 1000
    Gather(FM, env, 2366, {}) -- vanilla's ID; the window came empty
    H.eq(#r.gather, 0, "the empty window books nothing")
    FM.GatherBagUpdate() -- an update with no rise
    H.eq(#r.gather, 0, "nothing rose: still waiting")
    env.clock = 1001
    env.bags = { [2447] = 8, [765] = 2, [268415] = 1 }
    FM.GatherBagUpdate()
    env.bags[2447] = 11
    FM.GatherBagUpdate() -- the next update books nothing more
    H.eq(#r.gather, 1, "one line")
    local g = FM.ParseGather(r.gather[1])
    H.same({ g.node, g.mark, g.line }, { "i2447", "", 182 }, "the main item as the node, no mark")
    H.same(g.items, { ["2447"] = 3, ["268415"] = 1 }, "what rose")
end)

H.test("gather log: a window whose sources cannot be read books its items with the main item as the node", function()
    local FM, env, r = Load()
    Gather(FM, env, HERB, { { item = 785, qty = 2 }, { item = 268415, qty = 1 } })
    H.eq(#r.gather, 1, "one line")
    local g = FM.ParseGather(r.gather[1])
    H.same({ g.node, g.mark }, { "i785", "" }, "Mageroyal's node, no mark")
    H.same(g.items, { ["785"] = 2, ["268415"] = 1 }, "its items")
end)

H.test("gather log: a cast without loot, a loot without a cast and a loot after the window book nothing", function()
    local FM, env, r = Load()
    env.loot = { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } }
    FM.GatherLootReady()
    H.eq(#r.gather, 0, "no cast")
    env.clock = 100
    FM.GatherSpellCast("player", "Cast-1", HERB)
    env.clock = 104
    FM.GatherLootReady()
    env.bags = { [2447] = 2 }
    FM.GatherBagUpdate()
    H.eq(#r.gather, 0, "4 s after the cast")
    env.clock = 200
    FM.GatherSpellCast("player", "Cast-2", HERB) -- the cast failed to loot: the next one decides
    env.clock = 210
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } })
    H.eq(#r.gather, 1, "only the cast that looted")
end)

H.test("gather log: a secret spell ID, someone else's cast and another spell are no gather; the client's name counts", function()
    local FM, env, r = Load()
    -- a spell ID the client hides: its name would make it a gather, the guard stops it first
    local SECRET = 1235236.5
    local getName = env.C_Spell.GetSpellName
    env.C_Spell.GetSpellName = function(id) return id == SECRET and "Herb Gathering" or getName(id) end
    FM.IsSecret = function(v) return v == SECRET end
    local function Booked(unit, spell)
        local before = #r.gather
        env.clock = env.clock + 100
        FM.GatherSpellCast(unit, "Cast", spell)
        env.clock = env.clock + 0.5
        env.loot = { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } }
        FM.GatherLootReady()
        return #r.gather - before
    end
    H.eq(Booked("player", SECRET), 0, "a secret spell ID")
    H.eq(Booked("party1", HERB), 0, "someone else's cast")
    H.eq(Booked("player", 133), 0, "Fireball")
    H.eq(Booked("player", 1299001), 1, "a new ID with Herb Gathering's name")
    H.eq(Booked("player", 2575), 1, "Mining's vanilla ID")
    H.eq(FM.ParseGather(r.gather[2]).line, 186, "a Mining line")
end)

H.test("gather log: a corpse's window ends the cast with nothing, and the farm log books the corpse as before", function()
    local FM, env, r = Load()
    env.bags = { [2447] = 0 }
    Gather(FM, env, HERB, { { guid = CORPSE, item = 4306, qty = 2 } })
    env.bags = { [2447] = 0, [4306] = 2 }
    FM.GatherBagUpdate()
    H.eq(#r.gather, 0, "no line")
    FM.FarmLootReady()
    H.eq(r.farm.mobs["1234"].l, 1, "the farm log has its corpse")
end)

H.test("gather log: a vein mined three times books three lines with one mark; FM.GatherVeins counts one vein", function()
    local FM, env, r = Load()
    env.clock = 5000
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 3 } })
    for i = 1, 3 do
        env.clock = 5000 + i * 6
        Gather(FM, env, MINE, { { guid = COPPER_VEIN, item = 2770, qty = 2 }, { guid = COPPER_VEIN, item = i == 3 and 2835 or 2770 } })
    end
    H.eq(#r.gather, 4, "a herb and three hits")
    for i = 2, 4 do
        local g = FM.ParseGather(r.gather[i])
        H.same({ g.line, g.node, g.mark, g.skill }, { 186, "1731", "3F2A9C", 60 }, "hit " .. (i - 1))
    end
    local veins = FM.GatherVeins(r.gather, 186)
    local copper = veins["1731@1429"]
    H.eq(copper.hits, 3, "three hits")
    H.eq(#copper.veins, 1, "one vein")
    H.same(copper.veins[1].items, { ["2770"] = 8, ["2835"] = 1 }, "what the vein gave")
    H.eq(veins["1618@1429"], nil, "the herb is no vein")
    local herbs = FM.GatherSums(r.gather, 182)
    H.same({ herbs.nodes["1618@1429"].gathers, herbs.nodes["1618@1429"].items }, { 1, { ["2447"] = 3 } },
        "the herb line untouched")
end)

H.test("gather log: veins: another mark, the same mark after 5 minutes and unmarked hits in a row", function()
    local FM = Load()
    local name = "Tester"
    local function L(t, node, mark, items)
        return string.format("%d,186,%s,%s,1429,,,%s,60,%s,", t, node, mark, name, items)
    end
    local lines = {
        L(100, "1731", "AAAAAA", "2770:2"), L(106, "1731", "AAAAAA", "2770:1"),
        L(130, "1731", "BBBBBB", "2770:2"),                      -- another vein of copper
        L(700, "1731", "AAAAAA", "2770:2"),                      -- the same spawn 10 minutes later: a new vein
        L(800, "i2771", "", "2771:2"), L(810, "i2771", "", "2771:1"), L(825, "i2771", "", "2771:1"), -- no GUID, in a row
        L(900, "i2771", "", "2771:2"),                           -- 75 s later: another vein
    }
    local veins = FM.GatherVeins(lines, 186)
    local copper = veins["1731@1429"]
    H.same({ copper.hits, #copper.veins }, { 4, 3 }, "copper: four hits in three veins")
    H.same({ copper.veins[1].hits, copper.veins[2].hits, copper.veins[3].hits }, { 2, 1, 1 }, "the hits per vein")
    local tin = veins["i2771@1429"]
    H.same({ tin.hits, #tin.veins, tin.veins[1].hits, tin.veins[2].hits }, { 4, 2, 3, 1 }, "tin without GUIDs")
end)

H.test("gather log: the sums per node and map, per node over all maps, the zone's active time, marked lines left out", function()
    local FM = Load()
    local function L(t, node, map, skill, items, char, flag)
        return string.format("%d,182,%s,,%s,,,%s,%d,%s,%s", t, node, map, char or "A", skill, items, flag or "")
    end
    local lines = {
        L(1000, "1618", 1429, 12, "2447:2"),
        L(1060, "1618", 1429, 14, "2447:3/268415:1"), -- 60 s
        L(1180, "1617", 1429, 15, "765:2"),           -- 120 s
        L(1700, "1618", 1429, 9, "2447:2"),           -- 520 s: a new session, no time
        L(1730, "i2447", 1429, 0, "2447:4"),          -- no GUID: Peacebloom's object node, skill unknown
        L(1750, "1618", 1436, 30, "2447:1"),          -- Westfall: 20 s to the new map
        L(1760, "1618", 1429, 40, "2447:9", "A", "p"), -- a plant's result: left out
        L(1765, "1618", 1429, 40, "2447:2", "B"),     -- another character: its first gather
        "broken line",
        "1770,186,1731,AAAAAA,1429,,,A,60,2770:2,",    -- Mining: another skill line
    }
    local sums = FM.GatherSums(lines, 182)
    local elwynn = sums.nodes["1618@1429"]
    H.same({ elwynn.gathers, elwynn.minSkill, elwynn.first, elwynn.last, elwynn.main }, { 5, 9, 1000, 1765, "2447" },
        "Peacebloom in Elwynn: the line without a GUID too")
    H.same(elwynn.items, { ["2447"] = 13, ["268415"] = 1 }, "its units")
    H.same(elwynn.hauls, { ["2447"] = 5, ["268415"] = 1 }, "the gathers each item came in")
    H.eq(sums.nodes["i2447@1429"], nil, "no node of its own")
    H.same(sums.nodes["1618@1436"].gathers, 1, "Peacebloom in Westfall")
    H.same({ sums.totals["1618"].gathers, sums.totals["1618"].items["2447"] }, { 6, 14 }, "Peacebloom over all maps")
    H.same(sums.zones["1429"], { gathers = 6, paced = 3, active = 210 }, "Elwynn's clock: 60 + 120 + 30 s")
    H.same(sums.zones["1436"], { gathers = 1, paced = 1, active = 20 }, "Westfall's: the 20 s to it")
    H.eq(sums.totals["1731"], nil, "no Mining node")
end)

H.test("gather log: the places of a node and the newest gather for the seed log", function()
    local FM, env, r = Load()
    env.clock = 10
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } })
    env.C_Map.GetPlayerMapPosition = function() return { x = 0.4, y = 0.6 } end
    env.clock = 20
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } })
    env.clock = 30
    Gather(FM, env, MINE, { { guid = COPPER_VEIN, item = 2770, qty = 1 } })
    local sums = FM.GatherSums(r.gather, 182)
    local node = sums.nodes["1618@1429"]
    H.same({ math.floor(node.x * 100 + 0.5), math.floor(node.y * 100 + 0.5) }, { 4180, 6545 }, "the middle in percent")
    local newest = FM.GatherNewest(r.gather, 182)
    H.same({ newest.t, newest.map, newest.x, newest.y, newest.index }, { 20, 1429, 400, 600, 2 }, "the newest herb")
    H.eq(FM.GatherNewest(r.gather).line, 186, "the newest of any skill line")
    H.eq(FM.GatherNewest({}, 182), nil, "none")
    env.playerMap = nil
    env.clock = 40
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } })
    local g = FM.ParseGather(r.gather[4])
    H.same({ g.map, g.x, g.y }, { nil, nil, nil }, "no map: no place")
end)

H.test("gather log: the sums of veins: hits grouped, items per vein, the clock with the hits' own time (FRV-538)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { FILES[1], FILES[2], FILES[3], FILES[4], FILES[5], "trade/MiningData.lua" })
    local function L(t, node, mark, skill, items, map, char, x)
        return string.format("%d,186,%s,%s,%d,%s,%s,%s,%d,%s,", t, node, mark, map or 1429, x or "", x and 500 or "", char or "A", skill, items)
    end
    local lines = {
        L(1000, "1731", "AAAAAA", 20, "2770:2", nil, nil, 400), L(1004, "1731", "AAAAAA", 20, "2770:1/2835:1", nil, nil, 400),
        L(1008, "1731", "AAAAAA", 21, "2770:1/774:1", nil, nil, 400),               -- one vein, three hits, the first of the session
        L(1068, "2055", "BBBBBB", 22, "2770:3", nil, nil, 600), L(1072, "2055", "BBBBBB", 19, "2835:2", nil, nil, 600), -- another object of the same name
        L(1100, "1732", "CCCCCC", 65, "2771:2"),                                    -- tin: 28 s
        L(1700, "1731", "DDDDDD", 30, "2770:2"), L(1705, "1731", "DDDDDD", 30, "2770:2"), -- 10 minutes later: no time known
        L(1710, "3763", "EEEEEE", 30, "2770:4", 1436),                              -- Westfall: 5 s to it
        L(1720, "1731", "FFFFFF", 30, "2770:1", nil, "B"),                          -- another character's first
        "1730,182,1618,GGGGGG,1429,,,A,40,2447:2,",                                 -- a herb
    }
    local sums = FM.VeinSums(lines, 186)
    local copper = sums.nodes["1731@1429"]
    H.same({ copper.gathers, copper.hits }, { 4, 8 }, "four veins of copper in Elwynn, eight hits")
    H.same(copper.items, { ["2770"] = 12, ["2835"] = 3, ["774"] = 1 }, "what they gave")
    H.same(copper.hauls, { ["2770"] = 4, ["2835"] = 2, ["774"] = 1 }, "the veins each item came in")
    H.same({ copper.minSkill, copper.first, copper.last, copper.main }, { 19, 1000, 1720, "2770" }, "skill, since when, its main item")
    H.same({ copper.x, copper.y }, { 50, 50 }, "the middle of the veins that know their place, each once")
    H.eq(sums.nodes["2055@1429"], nil, "the second object of the name is the same kind")
    H.eq(sums.nodes["1731@1436"].gathers, 1, "a third one in Westfall too")
    H.same({ sums.totals["1731"].gathers, sums.totals["1731"].hits, sums.totals["1731"].items["2770"] }, { 5, 9, 16 }, "over every zone")
    -- B: 60 s to its first hit and 4 s of its own; tin 28 s; the first vein, the one 10 minutes later and the other
    -- character's have no time known, so they count neither as paced nor with their own hits' seconds
    H.same(sums.zones["1429"], { gathers = 5, paced = 2, active = 92 }, "Elwynn's clock")
    H.same(sums.zones["1436"], { gathers = 1, paced = 1, active = 5 }, "Westfall's")
    H.eq(sums.totals["1618"], nil, "no herb")
    H.same(FM.VeinSums(nil, 186), { nodes = {}, totals = {}, zones = {} }, "no log: nothing")
    local veins = FM.GatherVeins(lines, 186)["1731@1429"]
    H.same({ veins.hits, #veins.veins }, { 8, 4 }, "FM.GatherVeins has the same veins")
end)

H.test("gather log: 0 for a profession you dropped, ForeverArtisan's only when the list cannot be read (FRV-542)", function()
    local FM, env = Load()
    local info = env.GetProfessionInfo
    env.ForeverArtisanHerbalismDB = { chars = { ["Tester--00CB83C3"] = { skill = 42 } } }
    env.ForeverArtisanMiningDB = { chars = { ["Tester--00CB83C3"] = { skill = 130 } } }
    env.GetProfessions = function() return 1, nil, nil, nil, nil end
    H.same({ FM.GatherSkill(182), FM.GatherSkill(186) }, { 40, 0 }, "Herbalism alone in the list: Mining was dropped")
    env.GetProfessions = function() return nil, nil, nil, nil, nil end
    H.eq(FM.GatherSkill(186), 130, "no profession in the list (not read yet): ForeverArtisan's")
    env.GetProfessions = function() error("not now") end
    H.eq(FM.GatherSkill(186), 130, "the list gives an error")
    env.GetProfessions = function() return 1, 2, nil, nil, nil end
    env.GetProfessionInfo = function(index) if index == 2 then error("not now") end return info(index) end
    H.same({ FM.GatherSkill(182), FM.GatherSkill(186) }, { 40, 130 }, "one entry gives an error: it may be the one")
    env.GetProfessions = nil
    H.eq(FM.GatherSkill(186), 130, "no such API")
end)

-- Blizzard's Camelot profession window reads seven returns, its profession book five
H.test("gather log: a profession in any return of the client's list counts (FRV-619)", function()
    local FM, env = Load()
    env.GetProfessions = function() return nil, nil, nil, nil, nil, 1, 2 end
    H.same({ FM.GatherSkill(182), FM.GatherSkill(186), FM.GatherSkill(165) }, { 40, 60, 0 }, "the sixth and the seventh")
end)

H.test("gather log: the skill from the client's list, else ForeverArtisan's", function()
    local FM, env = Load()
    H.same({ FM.GatherSkill(182), FM.GatherSkill(186), FM.GatherSkill(165) }, { 40, 60, 0 }, "the client's list")
    env.GetProfessions = function() return nil, nil, nil, nil, nil end
    env.ForeverArtisanHerbalismDB = { chars = { ["Tester--00CB83C3"] = { skill = 42 } } }
    H.eq(FM.GatherSkill(182), 42, "ForeverArtisan's")
    H.eq(FM.GatherSkill(186), 0, "neither")
end)

H.test("gather log: 3000 lines and 180 days at most", function()
    local FM, env, r = Load()
    env.clock = 200 * 86400
    local old = string.format("%d,182,1618,,1429,,,A,1,2447:1,", env.clock - 181 * 86400)
    local kept = string.format("%d,182,1618,,1429,,,A,1,2447:1,", env.clock - 179 * 86400)
    r.gather = { old, kept }
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } })
    H.eq(#r.gather, 2, "the line older than 180 days went")
    H.eq(r.gather[1], kept, "the one within them stays")
    r.gather = {}
    for i = 1, 3000 do r.gather[i] = string.format("%d,182,1618,,1429,,,A,1,2447:%d,", env.clock - 10, i) end
    Gather(FM, env, HERB, { { guid = PEACEBLOOM_NODE, item = 2447, qty = 2 } })
    H.eq(#r.gather, 3000, "3000 lines")
    H.eq(r.gather[1]:match("2447:(%d+)"), "2", "the oldest went")
end)

H.test("gather log: a realm table with its limits", function()
    local FM, env, r = Load()
    H.same(r.gather, {}, "a realm table")
    H.eq(FM.LIMITS.gatherMax, 3000, "the cap")
    H.eq(FM.LIMITS.gatherDays, 180, "the days")
end)
