-- ForeverFreeMarket scan/FarmLog.lua: which loot windows the farm log books (FM.FarmLootReady, FM.FarmSpellCast) and the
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
--   * the kill event (PARTY_KILL, FRV-696): a creature killed by you or your pet, in the open world, is one kill more (k
--     one above the mob's kills so far); its experience message (matched by the name, either may come first, within 2
--     seconds) and its loot do not count it again. A message or a corpse no event told counts as before. A secret GUID,
--     another player's kill, a target that is no creature and anything inside an instance book nothing
--   * the event's kill goes to a cell (a 50 x 50 grid over the map you stand on) per mob: kills and the seconds since
--     the event's kill before it, none when that is over 5 minutes ago; an elite's entry keeps the times of its last 10
--     kills there (FRV-703); the cell keeps the subzone's name last read there. A place the client does not tell, or a
--     secret one, books no cell; the kill still counts

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "scan/FarmLog.lua",
    "scan/GatherLog.lua" }

local NPC = "1234"
local CORPSE = "Creature-0-5250-0-12-" .. NPC .. "-0000ABCD01"
local OTHER = "Creature-0-5250-0-12-" .. NPC .. "-0000ABCD02"
local MONEY, ITEM = 2, 1

-- The AddOn with an empty realm bucket; loot windows come from env.loot: a list of slots
-- { guid, coins } or { guid, item, qty }
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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

---------------------------------------------------------------- the kill event and the places (FRV-696)

local ME, PET = "Player-6842-00CB83C3", "Pet-0-5250-0-12-1860-0100AB00CD"

-- The AddOn with the kill event's world: Questie's names, a hunter's pet, a place on a map (env.place = { map, x, y,
-- subzone }, x and y from 0 to 1) and env.secret, the value the client keeps secret
local function LoadKills()
    local FM, env, r = Load()
    env.COMBATLOG_XPGAIN_FIRSTPERSON = "%s dies, you gain %d experience."
    env.UnitGUID = function(unit) return unit == "player" and ME or unit == "pet" and PET or nil end
    env.IsInInstance = function() return env.inside == true, env.inside and "party" or "none" end
    env.place = { 1448, 0.501, 0.25, "Jadefire Glen" }
    env.C_Map = { GetBestMapForUnit = function() return env.place[1] end,
        GetPlayerMapPosition = function() return { GetXY = function() return env.place[2], env.place[3] end } end }
    env.GetSubZoneText = function() return env.place[4] end
    FM.IsSecret = function(value) return value ~= nil and value == env.secret end
    FM.QuestieNPC = function(id)
        if id == 7428 then return { name = "Frostmaul Giant", minLevel = 57, maxLevel = 58, rank = 1 } end
        if id == 1234 then return { name = "Ghoul", minLevel = 55, maxLevel = 56, rank = 0 } end
        return nil
    end
    env.clock = 1000
    return FM, env, r
end

local function Guid(npc, spawn) return "Creature-0-5250-0-12-" .. npc .. "-0000AB" .. spawn end
local function Ghoul(spawn) return Guid(NPC, spawn) end
local GHOUL_XP = "Ghoul dies, you gain 120 experience."

H.test("farm log: a kill without loot counts by the kill event, looted afterwards it counts once (FRV-696)", function()
    local FM, env, r = LoadKills()
    FM.FarmPartyKill(ME, CORPSE)
    local mob = r.farm.mobs[NPC]
    H.same({ FM.FarmKills(mob), mob.l, FM.farmLooted }, { 1, 0, 1 }, "one kill, no corpse looted, told to the Farm tab")
    H.same({ mob.n, mob.lv, mob.el }, { "Ghoul", 55, nil }, "its name and level, no elite")
    FM.FarmPartyKill(ME, CORPSE)
    H.eq(FM.FarmKills(mob), 1, "the event twice for one mob: one kill")
    env.loot = { { guid = CORPSE, coins = 250 } }
    FM.FarmLootReady()
    H.same({ FM.FarmKills(mob), mob.l, mob.c }, { 1, 1, 250 }, "its loot booked, still one kill")
    -- corpses looted before the event was there: the event adds one to them, the loot catches up
    mob.l, mob.k = 10, 0
    FM.FarmPartyKill(ME, OTHER)
    H.eq(FM.FarmKills(mob), 11, "the eleventh kill")
    env.loot = { { guid = OTHER, coins = 250 } }
    FM.FarmLootReady()
    H.eq(FM.FarmKills(mob), 11, "looted: still eleven")
    -- a corpse no event told (a group member's kill): the loot counts it
    env.loot = { { guid = Ghoul("CD03"), coins = 250 } }
    FM.FarmLootReady()
    H.eq(FM.FarmKills(mob), 12, "a kill only its loot told")
end)

H.test("farm log: experience counts a kill only when no event took it, whichever comes first (FRV-696)", function()
    local FM, env, r = LoadKills()
    FM.FarmPartyKill(ME, Ghoul("0001"))
    FM.FarmXP(GHOUL_XP)
    env.FlushTimers()
    local mob = r.farm.mobs[NPC]
    H.eq(FM.FarmKills(mob), 1, "event, then experience: one")
    FM.FarmXP(GHOUL_XP)
    FM.FarmPartyKill(ME, Ghoul("0002"))
    env.FlushTimers()
    H.eq(FM.FarmKills(mob), 2, "experience, then event: one more")
    FM.FarmXP(GHOUL_XP)
    FM.FarmXP(GHOUL_XP)
    FM.FarmPartyKill(ME, Ghoul("0003"))
    FM.FarmPartyKill(ME, Ghoul("0004"))
    env.FlushTimers()
    H.eq(FM.FarmKills(mob), 4, "two mobs at once: two more")
    FM.FarmXP(GHOUL_XP)
    H.eq(FM.FarmKills(mob), 4, "a message alone waits for its event")
    env.FlushTimers()
    H.eq(FM.FarmKills(mob), 5, "none came: experience counts it, as before")
    -- another mob's event does not take the message
    FM.FarmXP(GHOUL_XP)
    FM.FarmPartyKill(ME, Guid("7428", "0005"))
    env.FlushTimers()
    H.same({ FM.FarmKills(mob), FM.FarmKills(r.farm.mobs["7428"]) }, { 6, 1 }, "the ghoul and the giant")
    H.eq(r.farm.mobs["7428"].el, true, "the giant is an elite")
end)

H.test("farm log: a message's kill is taken by an event whose mob has no name (FRV-696)", function()
    local FM, env, r = LoadKills()
    FM.QuestieNPC = nil
    FM.FarmPartyKill(ME, CORPSE)
    FM.FarmXP(GHOUL_XP)
    env.FlushTimers()
    H.same({ FM.FarmKills(r.farm.mobs[NPC]), next(r.farm.names) }, { 1, nil }, "one kill, booked by its NPC ID")
end)

H.test("farm log: the pet's kill counts; another's, a player killed and a secret GUID do not (FRV-696)", function()
    local FM, env, r = LoadKills()
    FM.FarmPartyKill(PET, CORPSE)
    local mob = r.farm.mobs[NPC]
    H.eq(FM.FarmKills(mob), 1, "the pet's")
    FM.FarmPartyKill("Player-6842-0BADCAFE", OTHER)
    FM.FarmPartyKill(ME, "Player-6842-0BADCAFE")
    FM.FarmPartyKill(nil, OTHER)
    FM.FarmPartyKill(ME, nil)
    env.secret = OTHER
    FM.FarmPartyKill(ME, OTHER)
    env.secret = ME
    FM.FarmPartyKill(ME, Ghoul("0002"))
    H.same({ FM.FarmKills(mob), FM.farmLooted }, { 1, 1 }, "a party member's, a player, nothing, a secret target or attacker: none")
    H.eq(next(r.farm.mobs, NPC), nil, "no other mob")
end)

H.test("farm log: a place's cell, 0 to 2499 from the top left of the map (FRV-696)", function()
    local FM = LoadKills()
    H.same({ FM.FarmCell(0, 0), FM.FarmCell(19, 0), FM.FarmCell(20, 0), FM.FarmCell(0, 20), FM.FarmCell(501, 250),
        FM.FarmCell(1000, 1000) }, { 0, 0, 1, 50, 12 * 50 + 25, 2499 }, "50 columns of 50 rows")
end)

H.test("farm log: kills of one place share a cell with their seconds, a longer pause adds none (FRV-696)", function()
    local FM, env, r = LoadKills()
    local cell = 12 * 50 + 25
    for i, at in ipairs({ 1000, 1040, 1100, 1400, 1701 }) do
        env.clock = at
        FM.FarmPartyKill(ME, Ghoul("000" .. i))
    end
    -- 0 + 40 + 60 + 300 (the longest pause that counts) + 0 (301 seconds)
    H.same(r.farm.cells, { [1448] = { [cell] = { [NPC] = { k = 5, t = 400 } } } }, "five kills, 400 seconds")
    H.same(r.farm.cellNames, { [1448] = { [cell] = "Jadefire Glen" } }, "the subzone")
    -- a giant a step away, in the same cell, where the client names no subzone; then another cell
    env.place = { 1448, 0.505, 0.255, "" }
    env.clock = 1711
    FM.FarmPartyKill(ME, Guid("7428", "0006"))
    H.same(r.farm.cells[1448][cell], { [NPC] = { k = 5, t = 400 }, ["7428"] = { k = 1, t = 10, at = { 1711 } } },
        "an entry per mob, the elite's with when it was")
    H.eq(r.farm.cellNames[1448][cell], "Jadefire Glen", "an empty name does not replace it")
    env.place = { 1448, 0.521, 0.255, "Bloodvenom Post" }
    env.clock = 1731
    FM.FarmPartyKill(ME, Ghoul("0007"))
    H.same(r.farm.cells[1448][cell + 1], { [NPC] = { k = 1, t = 20 } }, "the next cell: the seconds go with the kill they end in")
    H.eq(r.farm.cellNames[1448][cell + 1], "Bloodvenom Post", "its subzone")
    -- the pace of the looted corpses stays the old log's
    H.same({ r.farm.kills, r.farm.active }, { 0, 0 }, "kills and active count corpses looted only")
end)

H.test("farm log: an elite's cell keeps the times of its last 10 kills there, an ordinary mob's none (FRV-703)", function()
    local FM, env, r = LoadKills()
    for i = 1, 12 do
        env.clock = 1000 + i * 240
        FM.FarmPartyKill(ME, Guid("7428", "01" .. i))
        FM.FarmPartyKill(ME, Ghoul("02" .. i))
    end
    local cell = r.farm.cells[1448][12 * 50 + 25]
    local times = {}
    for i = 3, 12 do times[#times + 1] = 1000 + i * 240 end
    H.same(cell["7428"], { k = 12, t = 11 * 240, at = times }, "12 kills, the last 10 times")
    H.eq(cell[NPC].at, nil, "an ordinary mob's: none")
end)

H.test("farm log: no cell from a place the client does not tell or keeps secret, the kill still counts (FRV-696)", function()
    local FM, env, r = LoadKills()
    env.secret = 0.501
    FM.FarmPartyKill(ME, Ghoul("0001"))
    env.secret = nil
    env.place = {}
    FM.FarmPartyKill(ME, Ghoul("0002"))
    H.same({ r.farm.cells, r.farm.cellNames, FM.FarmKills(r.farm.mobs[NPC]) }, { nil, nil, 2 }, "two kills, no place")
    env.place = { 1448, 0.501, 0.25, "Jadefire Glen" }
    env.secret = "Jadefire Glen"
    env.clock = 1030
    FM.FarmPartyKill(ME, Ghoul("0003"))
    H.same({ r.farm.cells[1448][625], r.farm.cellNames }, { { [NPC] = { k = 1, t = 30 } }, nil }, "a secret name: the cell without one")
end)

H.test("farm log: the kill event books nothing inside an instance, loot and experience count there as before (FRV-696)", function()
    local FM, env, r = LoadKills()
    FM.FarmPartyKill(ME, Ghoul("0001"))
    env.FlushTimers()
    env.inside = true
    env.clock = 1010
    FM.FarmPartyKill(ME, CORPSE)
    local mob = r.farm.mobs[NPC]
    H.same({ FM.FarmKills(mob), r.farm.killLast }, { 1, 1000 }, "no kill, no clock")
    H.same(r.farm.cells, { [1448] = { [625] = { [NPC] = { k = 1, t = 0 } } } }, "no place")
    FM.FarmXP(GHOUL_XP)
    env.FlushTimers()
    H.eq(FM.FarmKills(mob), 2, "its experience counts")
    env.loot = { { guid = CORPSE, coins = 250 } }
    FM.FarmLootReady()
    H.eq(mob.l, 1, "its loot is booked")
end)

H.test("farm log: PARTY_KILL reaches the log (FRV-696)", function()
    local FM, env, r = LoadKills()
    env.FireEvent("PARTY_KILL", ME, CORPSE)
    H.eq(r.farm.mobs[NPC] and FM.FarmKills(r.farm.mobs[NPC]), 1, "one kill")
end)

H.test("farm log: the skinning skill from ForeverArtisan, without its Skinning module from the client's professions (FRV-908)", function()
    local FM, env = Load()
    H.eq(FM.SkinningSkill(), 0, "neither knows")
    env.GetProfessions = function() return 1, 2, nil, nil, nil end
    env.GetProfessionInfo = function(index)
        if index == 1 then return "Skinning", 1, 215, 225, 0, 0, 393 end
        return "Herbalism", 1, 300, 300, 0, 0, 182
    end
    H.eq(FM.SkinningSkill(), 215, "the client's own list")
    env.ForeverArtisanSkinningDB = { chars = {} }
    H.eq(FM.SkinningSkill(), 215, "the module without this character")
    env.ForeverArtisanSkinningDB.chars["Tester-TestRealm-00CB83C3"] = { skill = 220 }
    H.eq(FM.SkinningSkill(), 220, "ForeverArtisan's entry")
end)

H.test("farm log: the experience message in the client's language, with positions and a rested bonus (FRV-909)", function()
    for _, case in ipairs({
        { "%s dies, you gain %d experience.", "Timber Wolf dies, you gain 50 experience.", "Timber Wolf" },
        { "%s dies, you gain %d experience.", "Timber Wolf dies, you gain 75 experience. (+25 exp Rested bonus)", "Timber Wolf" },
        { "%1$s stirbt, Ihr bekommt %2$d Erfahrung.", "Waldwolf stirbt, Ihr bekommt 50 Erfahrung.", "Waldwolf" },
        { "%s погибает, вы получаете %d |4очко:очка:очков; опыта.", "Лесной волк погибает, вы получаете 50 очков опыта.", "Лесной волк" },
    }) do
        local FM, env, r = Load()
        env.COMBATLOG_XPGAIN_FIRSTPERSON = case[1]
        env.FireEvent("CHAT_MSG_COMBAT_XP_GAIN", case[2])
        env.FlushTimers()
        H.same(r.farm.pending, { [case[3]] = 1 }, case[2])
    end
end)
