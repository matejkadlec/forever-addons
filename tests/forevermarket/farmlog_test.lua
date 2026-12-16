-- ForeverMarket scan/FarmLog.lua: which loot windows the farm log books (FM.FarmLootReady, FM.FarmSpellCast) and the
-- one-time repair of its skins (FM.RepairFarmSkins). FRV-295.
-- Rules:
--   * a corpse seen for the first time is a kill: one more corpse looted (l), its coins (c) and items (d), one more kill
--   * a corpse seen before books nothing: opened again with loot left in it, or LOOT_READY once more for one window
--   * a skin is the loot window that follows the player's own Skinning cast (UNIT_SPELLCAST_SUCCEEDED, at most 2 s
--     before): one more skin (s) with its items (sk), no kill. The first loot window after the cast ends it, whatever
--     it holds; it is a skin only with one corpse and no coins (skin loot holds none), else booked as any other.
--     Skinning is its spell IDs or a spell of Skinning's name; a secret spell ID is no skin
--   * the repair (once per realm bucket, R.farm.skinRepair = 1): every mob's s = 0 and sk = {}; l, k, c, d stay
--   * an elite's kill (QuestieDB's rank 1, FRV-298) counts apart: eliteKills and eliteActive; kills, active and last
--     are only the other kills'. A kill's time since the last kill of either kind goes to its own kind's clock, so
--     the two clocks add up to the time farmed. Without Questie's answer a kill is no elite's. A kill inside an
--     instance (dungeon, raid) counts in neither clock, its loot is booked

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Sources.lua", "scan/FarmLog.lua" }

local NPC = "1234"
local CORPSE = "Creature-0-5250-0-12-" .. NPC .. "-0000ABCD01"
local OTHER = "Creature-0-5250-0-12-" .. NPC .. "-0000ABCD02"
local MONEY, ITEM = 2, 1

-- The AddOn with an empty realm bucket; loot windows come from env.loot: a list of slots
-- { guid, coins } or { guid, item, qty }
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    env.ForeverMarketDB = { realms = {} }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.GetRealZoneText = function() return "Felwood" end
    env.loot = {}
    env.GetNumLootItems = function() return #env.loot end
    env.GetLootSlotType = function(slot) return env.loot[slot].coins and MONEY or ITEM end
    env.GetLootSlotLink = function(slot)
        local s = env.loot[slot]
        return s.item and ("|cffffffff|Hitem:" .. s.item .. "::::::::55:::::|h[Item]|h|r") or nil
    end
    env.GetLootSourceInfo = function(slot)
        local s = env.loot[slot]
        return s.guid, s.coins or s.qty or 1
    end
    env.C_Spell = { GetSpellName = function(id)
        if id == 8613 or id == 1299999 then return "Skinning" end
        if id == 133 then return "Fireball" end
        return nil
    end }
    FM.InitializeSavedData()
    return FM, env, FM.R()
end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end

H.test("farm log: the first loot of a corpse is a kill with its coins and items", function()
    local FM, env, r = Load()
    env.loot = { { guid = CORPSE, coins = 250 }, { guid = CORPSE, item = 4306, qty = 2 } }
    FM.FarmLootReady()
    local mob = r.farm.mobs[NPC]
    H.eq(mob.l, 1, "one corpse looted")
    H.eq(mob.c, 250, "its coins")
    H.same(mob.d, { ["4306"] = 2 }, "its items")
    H.eq(mob.s, 0, "no skin")
    H.same({ r.farm.kills, FM.farmLooted }, { 1, 1 }, "one kill, told to the Farm tab (FRV-673)")
end)

H.test("farm log: LOOT_READY twice for one window books it once", function()
    local FM, env, r = Load()
    env.loot = { { guid = CORPSE, coins = 250 }, { guid = CORPSE, item = 4306, qty = 2 } }
    FM.FarmLootReady()
    FM.FarmLootReady()
    H.eq(FM.farmLooted, 1, "the Farm tab told once")
    local mob = r.farm.mobs[NPC]
    H.eq(mob.l, 1, "one corpse looted")
    H.eq(mob.c, 250, "the coins once")
    H.same(mob.d, { ["4306"] = 2 }, "the items once")
    H.eq(mob.s, 0, "no skin")
    H.same(mob.sk, {}, "no skin loot")
    H.eq(r.farm.kills, 1, "one kill")
end)

H.test("farm log: a corpse opened again changes nothing", function()
    local FM, env, r = Load()
    env.loot = { { guid = CORPSE, coins = 250 }, { guid = CORPSE, item = 4306, qty = 2 }, { guid = CORPSE, item = 3864 } }
    FM.FarmLootReady()
    local before = Copy(r.farm)
    env.clock = env.clock + 30
    env.loot = { { guid = CORPSE, item = 3864 } } -- the green left in it (bags full)
    FM.FarmLootReady()
    H.same(r.farm, before, "the farm log")
end)

H.test("farm log: the window after your Skinning cast is a skin, also of a corpse looted before", function()
    local FM, env, r = Load()
    env.loot = { { guid = CORPSE, item = 3173 } }
    FM.FarmLootReady()
    env.clock = 10
    FM.FarmSpellCast("player", "Cast-1", 8613)
    env.clock = 11
    env.loot = { { guid = CORPSE, item = 4234, qty = 1 } }
    FM.FarmLootReady()
    FM.FarmLootReady() -- the skin window's LOOT_READY once more
    local mob = r.farm.mobs[NPC]
    H.eq(mob.s, 1, "one skin")
    H.same(mob.sk, { ["4234"] = 1 }, "its leather")
    H.eq(mob.l, 1, "still one corpse looted")
    H.same(mob.d, { ["3173"] = 1 }, "the drops unchanged")
    H.eq(r.farm.kills, 1, "still one kill")
end)

H.test("farm log: a beast with nothing to loot is skinned: a skin, no kill", function()
    local FM, env, r = Load()
    env.clock = 100
    FM.FarmSpellCast("player", "Cast-1", 8613)
    env.clock = 101
    env.loot = { { guid = OTHER, item = 4304, qty = 1 } }
    FM.FarmLootReady()
    local mob = r.farm.mobs[NPC]
    H.eq(mob.s, 1, "one skin")
    H.same(mob.sk, { ["4304"] = 1 }, "its leather")
    H.eq(mob.l, 0, "no corpse looted")
    H.same(mob.d, {}, "no drops")
    H.eq(r.farm.kills, 0, "no kill")
end)

H.test("farm log: one cast gives one skin window, and only for 2 seconds", function()
    local FM, env, r = Load()
    env.clock = 100
    FM.FarmSpellCast("player", "Cast-1", 8613)
    env.clock = 101
    env.loot = { { guid = OTHER, item = 4304 } }
    FM.FarmLootReady()
    env.clock = 103
    env.loot = { { guid = CORPSE, coins = 90 } } -- the next corpse after the skin
    FM.FarmLootReady()
    local mob = r.farm.mobs[NPC]
    H.eq(mob.s, 1, "the skin")
    H.eq(mob.l, 1, "the next window is a kill")
    -- a cast whose own window never showed (auto loot): a beast without coins looted 3 s later
    env.clock = 200
    FM.FarmSpellCast("player", "Cast-2", 8613)
    env.clock = 203
    env.loot = { { guid = "Creature-0-5250-0-12-" .. NPC .. "-0000ABCD03", item = 2672 } }
    FM.FarmLootReady()
    H.eq(mob.s, 1, "no second skin")
    H.eq(mob.l, 2, "a kill")
    H.same(mob.sk, { ["4304"] = 1 }, "the skin loot unchanged")
end)

H.test("farm log: the first window after the cast ends it: one with coins is a kill, the next one too", function()
    local FM, env, r = Load()
    env.clock = 100
    FM.FarmSpellCast("player", "Cast-1", 8613) -- the skin's own window never showed
    env.clock = 101
    env.loot = { { guid = CORPSE, coins = 120 }, { guid = CORPSE, item = 4306 } }
    FM.FarmLootReady()
    local mob = r.farm.mobs[NPC]
    H.eq(mob.l, 1, "a kill")
    H.eq(mob.c, 120, "with its coins")
    H.eq(mob.s, 0, "no skin")
    env.clock = 102
    env.loot = { { guid = OTHER, item = 2672 } } -- a beast's meat, no coins
    FM.FarmLootReady()
    H.eq(mob.s, 0, "the next window within 2 s is no skin")
    H.eq(mob.l, 2, "it is a kill")
    H.same(mob.d, { ["4306"] = 1, ["2672"] = 1 }, "with its drops")
end)

H.test("farm log: an empty window after the cast ends it, one with two corpses is no skin", function()
    local FM, env, r = Load()
    env.clock = 100
    FM.FarmSpellCast("player", "Cast-1", 8613)
    env.loot = {} -- auto loot emptied the skin's window
    FM.FarmLootReady()
    env.clock = 101
    env.loot = { { guid = CORPSE, item = 2672 } }
    FM.FarmLootReady()
    local mob = r.farm.mobs[NPC]
    H.eq(mob.s, 0, "no skin")
    H.eq(mob.l, 1, "a kill")
    env.clock = 200
    FM.FarmSpellCast("player", "Cast-2", 8613)
    env.clock = 201
    env.loot = { { guid = OTHER, item = 2672 }, { guid = "Creature-0-5250-0-12-" .. NPC .. "-0000ABCD04", item = 2672 } }
    FM.FarmLootReady()
    H.eq(mob.s, 0, "two corpses: no skin")
    H.eq(mob.l, 3, "two kills")
end)

H.test("farm log: Skinning by its name counts, another spell or a secret spell ID does not", function()
    local FM, env, r = Load()
    local function Skinned(spellID, guidEnd)
        env.clock = env.clock + 100
        FM.FarmSpellCast("player", "Cast", spellID)
        env.clock = env.clock + 1
        env.loot = { { guid = "Creature-0-5250-0-12-" .. NPC .. "-0000ABCD" .. guidEnd, item = 4234 } }
        local before = (r.farm.mobs and r.farm.mobs[NPC] or { s = 0 }).s
        FM.FarmLootReady()
        return r.farm.mobs[NPC].s - before
    end
    H.eq(Skinned(1299999, "10"), 1, "a new ID with Skinning's name")
    H.eq(Skinned(133, "11"), 0, "Fireball")
    H.eq(Skinned(8617, "12"), 1, "a rank of Skinning")
    local SECRET = 8613.5
    env.issecretvalue = function(v) return v == SECRET end
    H.eq(Skinned(SECRET, "13"), 0, "a secret spell ID")
    H.eq(r.farm.mobs[NPC].l, 2, "the windows that were no skin are kills")
end)

H.test("farm log: someone else's cast is no skin", function()
    local FM, env, r = Load()
    env.clock = 100
    FM.FarmSpellCast("party1", "Cast-1", 8613)
    env.clock = 101
    env.loot = { { guid = OTHER, item = 4304 } }
    FM.FarmLootReady()
    H.eq(r.farm.mobs[NPC].s, 0, "no skin")
    H.eq(r.farm.mobs[NPC].l, 1, "a first loot")
end)

H.test("farm log repair: every skin goes, kills, coins and drops stay, once", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    local farm = { active = 900, kills = 12, last = 5, names = { Brute = "5232" }, mobs = {
        ["5232"] = { n = "Brute", z = "Feralas", lv = 45, l = 10, k = 12, c = 3000, s = 6,
            d = { ["2589"] = 4 }, sk = { ["12000"] = 6 } },
        ["2931"] = { n = "Black Slayer", l = 2, k = 0, c = 0, s = 13, d = {}, sk = { ["5114"] = 9, ["3404"] = 4 } },
        ["1"] = { l = 1, k = 1, c = 5, s = 0, d = {}, sk = {} } } }
    env.ForeverMarketDB = { realms = { ["TestRealm-Alliance"] = { farm = farm } } }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    FM.InitializeSavedData()
    local r = FM.R() -- FM.R runs the repair
    H.eq(r.farm, farm, "the same farm log")
    H.eq(farm.skinRepair, 1, "the mark")
    H.same(farm.mobs, {
        ["5232"] = { n = "Brute", z = "Feralas", lv = 45, l = 10, k = 12, c = 3000, s = 0, d = { ["2589"] = 4 }, sk = {} },
        ["2931"] = { n = "Black Slayer", l = 2, k = 0, c = 0, s = 0, d = {}, sk = {} },
        ["1"] = { l = 1, k = 1, c = 5, s = 0, d = {}, sk = {} } }, "the mobs")
    H.same({ farm.active, farm.kills, farm.last }, { 900, 12, 5 }, "the farming time and kills")
    env.FlushTimers()
    H.eq(env.printed[#env.printed]:find("19 skins of 2 mobs", 1, true) ~= nil, true, "the chat says what went")
    -- a skin booked after the repair stays at the next load
    farm.mobs["5232"].s, farm.mobs["5232"].sk = 1, { ["4304"] = 1 }
    H.eq(FM.RepairFarmSkins(r), nil, "it runs once")
    H.eq(farm.mobs["5232"].s, 1, "the new skin stays")
    H.same(farm.mobs["5232"].sk, { ["4304"] = 1 }, "with its items")
end)

H.test("farm log repair: a new realm bucket is marked and nothing is said", function()
    local FM, env, r = Load()
    H.eq(r.farm.skinRepair, 1, "the mark")
    env.FlushTimers()
    H.eq(#env.printed, 0, "no chat line")
end)

H.test("farm log: an elite's kill counts apart and changes no ordinary pace (FRV-298)", function()
    local FM, env, r = Load()
    local GIANT = "7428"
    local GIANT_CORPSE = "Creature-0-5250-0-12-" .. GIANT .. "-0000ABCD03"
    local GIANT_CORPSE2 = "Creature-0-5250-0-12-" .. GIANT .. "-0000ABCD04"
    FM.QuestieNPC = function(id)
        if id == 7428 then return { name = "Frostmaul Giant", minLevel = 57, maxLevel = 58, rank = 1 } end
        if id == 1234 then return { name = "Ghoul", minLevel = 55, maxLevel = 56, rank = 0 } end
        return nil
    end
    env.clock = 1000
    env.loot = { { guid = CORPSE, coins = 100 } }
    FM.FarmLootReady()
    env.clock = 1060
    env.loot = { { guid = GIANT_CORPSE, coins = 900 } }
    FM.FarmLootReady()
    env.clock = 1120
    env.loot = { { guid = OTHER, coins = 100 } }
    FM.FarmLootReady()
    env.clock = 1300
    env.loot = { { guid = GIANT_CORPSE2, coins = 900 } }
    FM.FarmLootReady()
    local farm = r.farm
    -- 1000 ordinary, 1060 giant (60 s of the giant), 1120 ordinary (60 s), 1300 giant (180 s): 300 s in all
    H.same({ farm.kills, farm.active, farm.last }, { 2, 60, 1120 }, "the ordinary kills: two, the minute before the second")
    H.same({ farm.eliteKills, farm.eliteActive, farm.eliteLast }, { 2, 240, 1300 }, "the elites: the minute and 3 minutes before them")
    H.eq(farm.active + farm.eliteActive, 300, "no second counts twice")
    H.eq(farm.mobs[GIANT].l, 2, "the giant's corpses are in its mob as any other")
    H.eq(farm.mobs[GIANT].c, 1800, "with their coins")
end)

H.test("farm log: a dungeon's kill books its loot but counts in no pace (FRV-298)", function()
    local FM, env, r = Load()
    FM.QuestieNPC = function(id) return { name = "Mob", minLevel = 55, maxLevel = 56, rank = id == 7428 and 1 or 0 } end
    local inside = false
    env.IsInInstance = function() return inside, inside and "party" or "none" end
    env.clock = 1000
    env.loot = { { guid = CORPSE, coins = 100 } }
    FM.FarmLootReady()
    inside = true
    env.clock = 1060
    env.loot = { { guid = "Creature-0-5250-0-12-7428-0000ABCD05", coins = 900 } }
    FM.FarmLootReady()
    env.clock = 1090
    env.loot = { { guid = OTHER, coins = 100 } }
    FM.FarmLootReady()
    local farm = r.farm
    H.same({ farm.kills, farm.active, farm.last }, { 1, 0, 1000 }, "the instance's ordinary kill: no pace")
    H.same({ farm.eliteKills, farm.eliteActive, farm.eliteLast }, { nil, nil, nil }, "the instance's elite: no pace")
    H.eq(farm.mobs["7428"].l, 1, "its corpse is booked")
    H.eq(farm.mobs["7428"].c, 900, "with its coins")
    inside = false
    env.clock = 1150
    env.loot = { { guid = "Creature-0-5250-0-12-1234-0000ABCD06", coins = 100 } }
    FM.FarmLootReady()
    H.same({ farm.kills, farm.active }, { 2, 150 }, "outside again: the gap from the last kill outside (a run longer than 5 minutes adds none)")
end)

H.test("farm log: a kill Questie does not answer for is no elite's", function()
    local FM, env, r = Load()
    FM.QuestieNPC = function() return nil end
    env.loot = { { guid = CORPSE, coins = 100 } }
    FM.FarmLootReady()
    H.eq(r.farm.kills, 1, "an ordinary kill")
    H.eq(r.farm.eliteKills, nil, "no elite kill")
end)
