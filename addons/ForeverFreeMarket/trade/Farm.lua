local _, FM = ...

-- Farm tab: where you farm the most gold per hour.
--   * areas (FRV-700, FRV-701): the rows are farming areas, circles of a zone where many mobs worth killing stand
--     (trade/FarmAreas.lua has the search, the mobs worth killing, the pace and the rows). This file reads what they need
--     from Questie, values each mob and hands both over. A mob that stands in no area has no row
--   * routes (FRV-703, trade/FarmRoutes.lua): with the Elites checkbox an elite no area holds in numbers (Un'Goro's
--     devilsaurs) has a row of its own: its points in one zone, the elites' pace, at most what those points give back. The
--     areas it stands in do not count it
--   * mobs: Questie's database (level, rank, spawns per zone); hostile to you (FM.FarmHostile) and no quest giver or
--     town's guard whose faction Questie does not know (FM.FarmAreaMob); within the Mob level range of the Farm filters
--     (your level -15 to +2 until you set one, FM.FarmLevelRange) and of rank 0, with the Elites checkbox also rank 1
--     (FM.FarmRankListed; FRV-298). Hostile elites (rank 1 and 2) are an area's danger (FM.FarmEliteDanger)
--   * drops: Questie's drop rates (its Wowhead table, ~2000 items that quests use: cloth, leather, meat...), without
--     those that rest on a handful of kills (FRV-697, FM.FarmRateArtifact), and, once you killed a mob 20+ times, what
--     it really dropped for you (scan/FarmLog.lua)
--   * other players' counts (FRV-699, trade/FarmPlayers.lua): with the optional AddOn Forever Drop Tables Data a mob you
--     killed fewer than 20 times takes its coins and drops from their 20+ looted corpses, with Questie's quest items on
--     top (their counts leave those out) and none of your average loot; one without 5 skins of yours its skin from their
--     5+ skins of it, else, for a beast known for its leather, from their 10+ of all the mobs known for it (FRV-798),
--     before the skin of its level
--   * coins: your own kills of that mob after 5, else your average at that level; other loot (FRV-299): while a row's
--     drops are not your own, your average of every other item per corpse at that level (FM.FarmAverage), of mobs like
--     the row's: a beast (no coins) takes the beasts' average, a mob with coins that of mobs with coins, any
--     other mob without coins (an elemental, a lasher) that of its like (FRV-664, FM.FarmLootKind); a mob of the open
--     world that of the open world's corpses, a dungeon's that of dungeons (FRV-693, FM.FarmDungeonCorpse)
--   * luck (FRV-693): Gold/h is an ordinary hour. A rare drop is the row's luck, a number of its own (row.luck, gold an
--     hour on average; row.luckParts): an item your average saw fewer than 3 times, a single drop of your own worth a
--     quarter or more of all the mob gave (FM.FarmLuckyDrop), a drop other players' corpses held fewer than 3 times, a
--     rated drop or one of theirs that falls less than once an hour at the row's pace (FRV-697, FM.FarmRareDrop). A
--     part of your average carries `average`: its rate is not the mob's own (FRV-741)
--   * skins: when you skin, from ForeverArtisan's skinning log (which mobs, what yield), else your farm log's skins;
--     a beast known for its leather (Devilsaurs, Mount Hyjal's fel beasts; KNOWN_SKINS, FRV-300) what your skins of all
--     the mobs known for that leather gave once they are 50 (FRV-664, FM.FarmSkinPool); a beast without 5 skins of its
--     own the skin of its level: what your skins of the mobs within 2 levels of it gave (FRV-695, FM.FarmLevelSkins), an
--     estimate. A leather nobody counted is never assumed (FRV-761; until 1.197 one a skin): row.skinLeft names it
--   * prices: the lower of the latest deep scan's (others' cheapest - 1c) and the usual price (FM.UsualPrice, the last
--     7 days; FRV-694: one scan's spike ranks no farm), after the 5% cut, or the vendor price when that is more. An AH
--     good counts at that price only for a share of
--     its buyers per day, the rest of what a session brings at the vendor price (FRV-297, FM.FarmDepthValue); a session's hours: the filter farmSession
--   * kills per hour (FRV-698): yours on mobs of the row's 5 levels (56 to 60) once the farm log's cells hold 30 minutes
--     of them, else of the nearest 5 levels that do (FM.FarmBands, FM.FarmBandPace), an elite's from elites alone; while
--     no 5 levels do, the log's pace over every level (FM.FarmPace), else 60, an elite 25. An area's walk, its spawn
--     points (FM.FarmSpawnCap) and its elites come on top (FM.FarmAreaPlan). An area you killed in for 30 minutes has
--     that pace in place of all of this (FRV-702)
--   * Conf. (confidence; FRV-299, FRV-701, FRV-702; FM.FarmWorth, FM.FarmConf): whose numbers a row has, "yours", "players"
--     or "estimate", an area's as weak as the weakest of its mobs worth killing
--   * dungeons (FRV-303): with the Dungeons checkbox the mobs whose every spawn point is in a dungeon too, rank 0 or 1,
--     with their value per kill and no rate (no Gold/h, no Kills/h: what you kill alone and how a group shares is yours
--     to judge); sorted by Gold/h they stay below the rows with a rate (FM.FarmGphBefore). Above them your own runs of a
--     dungeon alone (FRV-704, scan/RunLog.lua), one row per dungeon with 2 or more: the median run's gold times the runs
--     an hour
--   * herb nodes (FRV-525): with the Nodes checkbox (on by default) one row per herb node and zone with 20+ gathers in
--     the gather log (scan/GatherLog.lua, every character of the realm; the lines the seed log marked a plant's result
--     are no world node), named by the item most of its gathers gave, for a character whose Herbalism reaches the
--     lowest skill it was gathered at (FM.FarmNodeListed). Value per node: the units per gather of each item, with the
--     market's depth as above; an item fewer than 1 in 10 of the node's gathers gave at its rate over every zone
--     (FM.FarmNodeRates); a herb seed at its Best (FRV-528, trade/Seeds.lua: sold, planted or combined, no depth cut
--     when planted or combined). Nodes per hour: the zone's own active time in the log (FM.FarmNodePace); without one the row
--     has no rate, as a dungeon row. Nothing on a guess: no node without your own gathers (FRV-301)
--   * ore veins (FRV-538): the same rows, with the same checkbox, per kind of vein and zone with 20+ veins of yours. A
--     vein takes several hits and the log has a line for each: FM.VeinSums makes one vein of them, so its value is what
--     all its hits gave, and its time holds them too. Named by the vein (FM.VEINS, trade/MiningData.lua), for a
--     character whose Mining reaches the skill the vein asks for (a vein the table does not know: the lowest skill you
--     mined one at)
-- Computed when the Farm tab opens after a new scan or a new gather, and again when its filters change; where the mobs
-- stand is read once a session for each level range (`kept`). Everything reads other AddOns through pcall. Without
-- Questie there is no area (state.questie = false): the rows are the mobs of your farm log, whose level it learned only
-- while Questie was there (scan/FarmLog.lua), the beasts of ForeverArtisan's skinning log, and herb nodes and ore veins
-- (FRV-525, FRV-538); the tab says so (FRV-421, FRV-701).

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local AH_CUT = 0.05
local DEFAULT_KPH = 60
local ELITE_KPH = 25          -- an elite's kills per hour until the farm log holds 30 minutes of yours (FRV-298)
local MIN_ACTIVE = 1800       -- your kills per hour count after 30 minutes of farming
local BAND_LEVELS = 5         -- FRV-698: ... on mobs of the same 5 levels: 56 to 60 is band 12
local RESPAWN_PER_HOUR = 12   -- a spawn point gives at most a kill every 5 minutes
local SIGHTINGS_FROM = 200000 -- FRV-698: Forever's new mobs: Questie's points of them are sightings on a grid of about 25
                              -- yards (up to 128 a mob), no spawn points
local OWN_DROPS_FROM = 20     -- your own drops replace Questie's after 20 kills
local OWN_COINS_FROM = 5
local MIN_DROP_VALUE = 5      -- copper per kill from drops to look at a mob at all
local MAX_ROWS = 60
local LEVEL_BELOW, LEVEL_ABOVE = 15, 2 -- the Mob level range that follows your level (FRV-298)
local AVERAGE_LEVELS = 3      -- your average loot: corpses of mobs within 3 levels
local AVERAGE_FROM = 10       -- ... out of at least 10 corpses
local KIND_FROM = 3           -- FRV-664: a mob whose 3 looted corpses held no coin drops none (about 1 humanoid corpse in 5
                              -- has none: of his 22 cloth mobs looted once 4 showed no coin, of 66 looted 3 times 1)
local CLOTH_RATE = 5          -- ... and one Questie rates with 5% of a cloth or more drops coins (65 of his 66 such mobs)
local OWN_SKINS_FROM = 5      -- your farm log's skins of a mob count from 5
local POOL_SKINS_FROM = 50    -- FRV-664: your skins of all the mobs known for one leather count for each of them from 50
local POOL_OWN_FROM = 100     -- ... and a mob's own replace them from 100: a Fel Hide is one skin in 30, worth as much as
                              -- 20 Fel Leathers, so 15 skins of one mob say little about it
local LEVEL_SKINS = 2         -- FRV-695: the skin of a beast's level: your skins of mobs within 2 levels of it ...
local LEVEL_SKINS_FROM = 20   -- ... out of at least 20. Against the measured skins of 238 mobs its median is 0.97 of the
                              -- truth, off by x1.14 at most for half of them; 1 to 4 skins of the mob itself are further off
-- FRV-300: special leathers whose mobs are known: your skins of them count together (FRV-664), and until a mob's skins
-- are counted its row names the leather (FRV-761). Devilsaur Leather has no source in QuestieDB, so its NPCs are named;
-- Fel Leather's are the mobs QuestieDB's npcDrops lists for it (Hyjal Bear and Stag, their tainted kinds, Wildbreath
-- Chimaerok, ...). Without Questie a mob is known for a leather once a skin of it held it (LevelLogs)
local KNOWN_SKINS = {
    { leather = "15417", npcs = { 6498, 6499, 6500 } }, -- Devilsaur Leather: Devilsaur, Ironhide and Tyrant Devilsaur
    { leather = "248825", dropsOf = 248825 }, -- Fel Leather
}
-- FRV-664: what Questie's drop table says about a mob you have not looted: cloth comes from humanoids and undead (they
-- drop coins); a leather, and what only spiders, scorpids, buzzards, gorillas, silithids and bats drop, from beasts (no coins)
local CLOTHS = { [2589] = true, [2592] = true, [4306] = true, [4338] = true, [14047] = true }  -- Linen to Runecloth
local BEAST_ITEMS = { [2318] = true, [2319] = true, [4234] = true, [4304] = true, [8170] = true, -- Light to Rugged Leather
    [14227] = true, [19933] = true,                -- Ironweb Spider Silk (spiders), Glowing Scorpid Blood (scorpids)
    [3404] = true, [2799] = true, [11837] = true,  -- Buzzard Wing (buzzards, rocs), Gorilla Fang, Gorishi Scent Gland
    [11404] = true }                               -- Evil Bat Eye (bats)
-- FRV-695: of those what only beasts without a skin drop: spiders, carrion birds and rocs, the Gorishi silithids (no mob
-- Questie names one of them for has a leather there)
local NO_SKIN_ITEMS = { [14227] = true, [3404] = true, [11837] = true }
-- Beasts by NPC ID that none of these items names: the hostile ones Questie rates a drop for. A drop cannot tell them
-- (owlbeasts share the birds' Giant Egg and drop coins); the 36 of them in the maintainer's log never dropped a coin
local BEASTS = {
    -- scorpids, the Barrens' silithids
    3125, 3250, 3251, 3252,
    -- wolves, hyenas, cats
    118, 833, 834, 923, 1547, 1549, 1765, 1922, 2042, 2043, 2070, 2237, 2730, 2926, 2958, 2960, 3121, 3566,
    3619, 3823, 3824, 4067, 4126, 4127, 4688, 5984, 8959, 8960, 9690, 11361, 11365, 209524,
    -- bears, boars
    345, 822, 1186, 1188, 1778, 1815, 2163, 2351, 2966, 3225, 3809, 3810, 3811, 4535, 7443, 7445,
    -- thunderhawks, hippogryphs, gryphons, wyverns, chimaeras
    3249, 4011, 4012, 4013, 4014, 4031, 6377, 6378, 6379, 6380, 7447, 7449, 12801, 12802, 221312, 221324,
    -- raptors, lizards, crocolisks, turtles, snakes
    1353, 1693, 2089, 3130, 3131, 3231, 3238, 3239, 3240, 3254, 3257, 3473, 4042, 4044, 4841, 6501, 6504, 8095,
    9163, 9166, 9318, 9683, 9684, 11371,
    -- sea
    2185, 3721, 4374, 6347, 6349, 12207,
}
-- ... and the ones no skinning knife works on (FRV-695): never the skin of their level
local BEASTS_NO_SKIN = {
    -- spiders
    30, 43, 217, 442, 471, 505, 539, 569, 769, 930, 949, 1111, 1184, 1185, 1195, 1505, 1555, 1780, 1781, 1986,
    1998, 1999, 2000, 2001, 2348, 2349, 2350, 2563, 2565, 3819, 3820, 3821, 4005, 4006, 4007, 4040, 4263, 4264,
    4376, 4377, 4378, 4379, 4412, 4413, 4414, 4415, 5856, 11921, 14532, 221169,
    -- silithids, beetles, worms
    3281, 3503, 4130, 4131, 4133, 5244, 5245, 5246, 5247, 5455, 5456, 5457, 5458, 5459, 8925, 8932, 11787, 11788,
    11789,
    -- vultures, crows, swoops
    154, 199, 428, 1109, 2536, 2969, 2970, 2971, 4154, 4158, 222699,
    -- crabs, a shark
    3228, 4821, 4822, 5434,
}
-- Battlegrounds Questie's dungeon table holds too (Alterac Valley, Warsong Gulch, Arathi Basin): no dungeon (FRV-303)
local NOT_DUNGEONS = { [2597] = true, [3277] = true, [3358] = true }
local MAX_DUNGEON_ROWS = 60   -- dungeon rows are cut on their own: below the rows with a rate they would never show
local FARM_SESSION_HOURS = 2  -- FRV-297: what one session farms (the filter "Session", farmSession, FRV-599) ...
local FARM_BUYER_SHARE = 0.25 -- ... sells at the AH price to at most this share of an item's buyers per day
local NODE_ROWS_FROM = 20     -- FRV-525: a herb node's row from 20 of your gathers of it in one zone, an ore vein's from
                              -- 20 veins (FRV-538)
local NODE_RARE_SHARE = 0.1   -- ... an item fewer than 1 gather (vein) in 10 gave counts at its rate over every zone
FM.FARM_NODE_RARE_SHARE = NODE_RARE_SHARE -- the row tooltip names it
local POOL_SEEN_FROM = 3      -- FRV-693: an item your average of a level saw fewer than 3 times is luck (two rings were
                              -- half of the level 58 average) ...
local OWN_LUCK_SHARE = 0.25   -- ... so is a drop of your own that came once and is a quarter or more of all the mob gave
local RARE_AN_HOUR = 1        -- FRV-697: ... and one Questie rates that falls less than once an hour at the row's pace
local ARTIFACT_MOBS = 20      -- FRV-697: a rate of 1% or more, over 5 times the median of the item's rates over 20 or
local ARTIFACT_PERCENT = 1    -- more mobs, is one drop in a handful of Wowhead's kills (Scarlet Medic's libram: 1 in 26
local ARTIFACT_TIMES = 5      -- kills, 3.85%; the median of its 157 mobs is 0.06%): 590 of the table's 12,015 such rates
local TREND_DAYS = 7          -- FRV-694: the usual price now against the one of 7 days ago ...
local TREND_FROM = 0.25       -- ... a quarter or more: the row tooltip says rising or falling

---------------------------------------------------------------- the rules (pure functions, FRV-297 to FRV-299)

-- What `units` of an item bring (FRV-297): at the AH value for at most a quarter of its buyers per day, the rest at
-- the vendor value (0 without one). perDay nil (no buyers figure): all at the AH value, as before. Returns the value,
-- whether the share cut it, and the units the share takes at the AH value
function FM.FarmDepthValue(units, ahValue, vendorValue, perDay)
    units, ahValue, vendorValue = tonumber(units) or 0, tonumber(ahValue) or 0, tonumber(vendorValue) or 0
    if units <= 0 then return 0, false, 0 end
    if type(perDay) ~= "number" then return units * ahValue, false, units end
    local sellable = FARM_BUYER_SHARE * math_max(0, perDay)
    if units <= sellable then return units * ahValue, false, units end
    return sellable * ahValue + (units - sellable) * vendorValue, true, sellable
end

-- The Mob level range of the Farm filters (FRV-298): from and to as set (farmMinLevel, farmMaxLevel), 0 follows your
-- level (15 below it, at least 1, and 2 above it); a from above the to swaps them
function FM.FarmLevelRange(set, level)
    level = tonumber(level) or 1
    local from = type(set) == "table" and tonumber(set.farmMinLevel) or 0
    local to = type(set) == "table" and tonumber(set.farmMaxLevel) or 0
    local lo = from > 0 and from or math_max(1, level - LEVEL_BELOW)
    local hi = to > 0 and to or level + LEVEL_ABOVE
    if lo > hi then lo, hi = hi, lo end
    return lo, hi
end

-- Whether a mob of these levels is in the range: any of its levels in it
function FM.FarmLevelFits(minL, maxL, lo, hi)
    return type(minL) == "number" and type(maxL) == "number" and maxL >= lo and minL <= hi
end

-- Whether a mob of Questie's rank is listed (FRV-298): 0 (or none) always, 1 (elite) with the Elites checkbox; 2 (rare
-- elite), 3 (boss) and 4 (rare) never: one kill per long respawn is no rate per hour
function FM.FarmRankListed(rank, elites)
    rank = rank or 0
    if rank == 0 then return true end
    return rank == 1 and elites == true
end

-- Kills per hour from the farm log (FRV-298): yours once it holds 30 minutes of farming with a kill, else the default.
-- Returns the pace and whether it is yours
function FM.FarmPace(active, kills, default)
    active, kills = tonumber(active) or 0, tonumber(kills) or 0
    if active >= MIN_ACTIVE and kills > 0 then return kills / (active / 3600), true end
    return default, false
end

-- The band of 5 levels a level is in (FRV-698): 1 = 1 to 5, 12 = 56 to 60
local function Band(level)
    return math_max(1, math.ceil(level / BAND_LEVELS))
end

-- Your kills and seconds per band of 5 mob levels (FRV-698), out of the farm log's cells (scan/FarmLog.lua, FRV-696) and
-- its mobs, which hold each one's level and whether it is an elite. A mob without a level (no Questie) is in no band.
-- Returns { [band] = { k = kills, t = seconds } } of the ordinary mobs and the same of the elites
function FM.FarmBands(cells, mobs)
    local ordinary, elites = {}, {}
    for _, map in pairs(type(cells) == "table" and cells or {}) do
        for _, cell in pairs(map) do
            for npc, entry in pairs(cell) do
                local mob = type(mobs) == "table" and mobs[npc]
                if mob and type(mob.lv) == "number" then
                    local bands, band = mob.el and elites or ordinary, Band(mob.lv)
                    local sum = bands[band] or { k = 0, t = 0 }
                    bands[band] = sum
                    sum.k, sum.t = sum.k + (tonumber(entry.k) or 0), sum.t + (tonumber(entry.t) or 0)
                end
            end
        end
    end
    return ordinary, elites
end

-- Your kills per hour on mobs of a level (FRV-698): of its band once that holds 30 minutes with a kill, else of the
-- nearest band that does (of two as near the higher one: its mobs die slower). Returns the pace, the lowest and highest
-- level of the band it is from and whether that is the level's own band; nil while no band holds 30 minutes
function FM.FarmBandPace(bands, level)
    local own, best, away = Band(level), nil, nil
    for band, sum in pairs(bands) do
        if sum.t >= MIN_ACTIVE and sum.k > 0 then
            local d = math.abs(band - own)
            if not best or d < away or (d == away and band > best) then best, away = band, d end
        end
    end
    if not best then return nil end
    return bands[best].k / (bands[best].t / 3600), (best - 1) * BAND_LEVELS + 1, best * BAND_LEVELS, away == 0
end

-- The most kills an hour a mob's spawn points give (FRV-698): 12 each, points = those of the row's zone; nil without a
-- limit: no points known, or one of Forever's new mobs, whose points are sightings
function FM.FarmSpawnCap(npc, points)
    npc, points = tonumber(npc), tonumber(points) or 0
    if not npc or npc >= SIGHTINGS_FROM or points <= 0 then return nil end
    return points * RESPAWN_PER_HOUR
end

-- The kills per hour one drop of a mob takes its time from (FRV-799, Learn's dropped patterns), without a pass of the
-- tab: yours where it stands, of everything you killed in the cells of the farm log (farm = R.farm) that hold a kill of
-- it, once they hold 30 minutes; else the tab's default, an elite's its own. Never more than its spawn points give
-- (points = those of its zone). rank = Questie's. Returns the pace, whether it is yours, and whether the points limit it;
-- nil for a rare or a boss, which the tab has no pace for (FM.FarmRankListed)
function FM.FarmMobPace(farm, npc, rank, points)
    farm = type(farm) == "table" and farm or {}
    local key = tostring(npc)
    local mob = type(farm.mobs) == "table" and farm.mobs[key]
    if not FM.FarmRankListed(rank, true) then return nil end
    local kills, active = 0, 0
    for _, map in pairs(type(farm.cells) == "table" and farm.cells or {}) do
        for _, cell in pairs(type(map) == "table" and map or {}) do
            if type(cell) == "table" and type(cell[key]) == "table" then
                for _, entry in pairs(cell) do
                    if type(entry) == "table" then
                        kills, active = kills + (tonumber(entry.k) or 0), active + (tonumber(entry.t) or 0)
                    end
                end
            end
        end
    end
    local elite = rank == 1 or (type(mob) == "table" and mob.el)
    local kph, own = FM.FarmPace(active, kills, elite and ELITE_KPH or DEFAULT_KPH)
    local cap = FM.FarmSpawnCap(npc, points)
    if cap and cap < kph then return cap, own, true end
    return kph, own, false
end

-- The Conf. column's answers, the weakest first (FRV-699; until 1.191 "yours", "rates" or "guess", FRV-299)
local CONF = { estimate = 1, players = 2, yours = 3 }
FM.FARM_CONF = CONF

-- The weaker of two of them; none at all is an estimate
function FM.FarmWeaker(a, b)
    a, b = a or "estimate", b or "estimate"
    return CONF[b] < CONF[a] and b or a
end

-- Whose numbers the worth of a kill is (FRV-699, FRV-702), from where its coins and drops come (a row's dropSource: "your
-- kills" = 20+ of yours, "players" = other players' counts, anything else is an estimate) and its skin (FM.FarmSkinSource;
-- nil: none): yours are also your skins of its kind, but not the skin of its level
local SKIN_WORTH = { players = "players", ["its level"] = "estimate" }
function FM.FarmWorth(drops, skin)
    local worth = drops == "your kills" and "yours" or drops == "players" and "players" or "estimate"
    return FM.FarmWeaker(worth, skin and SKIN_WORTH[skin] or "yours")
end

-- Whose numbers a row's are (the Conf. column), p = { worth = the weakest FM.FarmWorth of its kills, paceOwn = the kills
-- per hour are yours at its level, paceHere = they are yours in this very area (FRV-702), area = the row is an area,
-- noRate = it has no pace (a dungeon's, FRV-303) }. A pace that is not yours makes every row an estimate; an area is
-- "yours" only with its own pace: your level's, with the walk and the spawn points worked out, is a model of it
function FM.FarmConf(p)
    if not (p.paceHere or p.paceOwn or p.noRate) then return "estimate" end
    if p.worth == "yours" then return p.area and not p.paceHere and "estimate" or "yours" end
    return p.worth == "players" and "players" or "estimate"
end

-- What kind of loot a mob has (FRV-664): "coins" (humanoids and the like, with their cloth and gear), "beast" (no
-- coins, skinned or with what only beasts drop) or "none" (no coins, no beast: an elemental, a lasher). Your own corpses
-- of it first: a coin on any of them, or none on 3. Else cloth of 5% or more in Questie's table (clothRate, percent)
-- means coins, and beast (your skins, a leather it is known for, one of BEAST_ITEMS Questie names for it, or the BEASTS)
-- makes it a beast. nil when nothing tells: most such mobs drop coins (250 of the maintainer's 299 with 3 corpses), so the row
-- keeps the average of all. mob = the farm log's entry or nil
function FM.FarmLootKind(mob, clothRate, beast)
    local looted = type(mob) == "table" and tonumber(mob.l) or 0
    if type(mob) == "table" and (tonumber(mob.c) or 0) > 0 then return "coins" end
    if looted < KIND_FROM and (tonumber(clothRate) or 0) >= CLOTH_RATE then return "coins" end
    if beast then return "beast" end
    if looted >= KIND_FROM then return "none" end
    return nil
end

-- Your average loot per corpse around a level (FRV-299): the farm log's mobs within 3 levels of lv that you looted,
-- their corpses (looted, or your skins of it when they are more: a corpse without loot opens no loot window, its skin
-- still counts it), coins and every item, AH or vendor, but none of exclude (the items Questie's drop table rates mob by
-- mob: a row counts them from its own rates, so nothing counts twice). With a kind (FRV-664) only the mobs of it,
-- kindOf(npc, mob) = FM.FarmLootKind's; with counts(npc, mob) (FRV-693) only the mobs it says yes to (the open world's or
-- the dungeons'). nil under 10 corpses; else { kills, coins (per corpse), items = { [key] = units in all }, luck = the
-- same for the items seen fewer than 3 times (FRV-693: no ordinary loot) }
function FM.FarmAverage(mobs, lv, exclude, kind, kindOf, counts)
    local kills, coins, seen = 0, 0, {}
    for npc, mob in pairs(type(mobs) == "table" and mobs or {}) do
        local looted = type(mob) == "table" and math_max(tonumber(mob.l) or 0, tonumber(mob.s) or 0) or 0
        if looted > 0 and type(mob.lv) == "number" and math.abs(mob.lv - lv) <= AVERAGE_LEVELS
            and (kind == nil or kindOf(npc, mob) == kind) and (counts == nil or counts(npc, mob)) then
            kills = kills + looted
            coins = coins + (tonumber(mob.c) or 0)
            for key, n in pairs(type(mob.d) == "table" and mob.d or {}) do
                if type(n) == "number" and not (exclude and exclude[key]) then seen[key] = (seen[key] or 0) + n end
            end
        end
    end
    if kills < AVERAGE_FROM then return nil end
    local items, luck = {}, {}
    for key, n in pairs(seen) do
        if n < POOL_SEEN_FROM then luck[key] = n else items[key] = n end
    end
    return { kills = kills, coins = coins / kills, items = items, luck = luck }
end

-- Whether a drop of your own kills is luck (FRV-693): it dropped once (one unit in the farm log) and is worth a quarter
-- or more of everything the mob's corpses gave (total: their coins and all their drops). One that came twice is ordinary
function FM.FarmLuckyDrop(units, worth, total)
    units, worth, total = tonumber(units) or 0, tonumber(worth) or 0, tonumber(total) or 0
    return units > 0 and units <= 1 and worth > 0 and worth >= OWN_LUCK_SHARE * total
end

-- Whether a rated drop is luck (FRV-697): at kph kills per hour it falls less than once an hour
function FM.FarmRareDrop(rate, kph)
    return (tonumber(rate) or 0) * (tonumber(kph) or 0) < RARE_AN_HOUR
end

-- The median of an item's rates in Questie's drop table (FRV-697), rates = { [npcId] = percent }; nil with fewer than 20
-- mobs rated above 0: too few to say what is usual for it (the Blasted Lands' buff items, most quest drops)
function FM.FarmRateMedian(rates)
    local list = {}
    for _, rate in pairs(type(rates) == "table" and rates or {}) do
        if type(rate) == "number" and rate > 0 then list[#list + 1] = rate end
    end
    local n = #list
    if n < ARTIFACT_MOBS then return nil end
    table.sort(list)
    local mid = math_floor(n / 2)
    return n % 2 == 1 and list[mid + 1] or (list[mid] + list[mid + 1]) / 2
end

-- Whether a rate (percent) is an artifact (FRV-697): 1% or more and over 5 times the item's median (FM.FarmRateMedian;
-- nil: never)
function FM.FarmRateArtifact(rate, median)
    return type(rate) == "number" and type(median) == "number" and rate >= ARTIFACT_PERCENT and rate > ARTIFACT_TIMES * median
end

-- Whether your corpses of a mob are a dungeon's (FRV-693): the farm log's zone is a dungeon (names = { [name] = true }:
-- Questie knows no spawn of many mobs in Forever's new dungeons), or every spawn point Questie knows is in one, whatever
-- its rank (FM.FarmDungeonMob lists no boss)
function FM.FarmDungeonCorpse(zone, spawns, isDungeon, names)
    if type(zone) == "string" and names and names[zone] then return true end
    return (FM.FarmDungeonMob(spawns, isDungeon, 0))
end

-- What one unit of an item sells for on the AH, before the cut (FRV-694): the lower of its listing price (one copper
-- under others' cheapest) and its usual price; without a usual price the listing price alone
function FM.FarmSellPrice(listing, usual)
    if type(usual) == "number" and usual < listing then return usual end
    return listing
end

-- How a usual price moved (FRV-694): "rising" or "falling" when it is a quarter or more above or under the one before;
-- nil for a steady one or without either
function FM.FarmPriceTrend(before, usual)
    if type(before) ~= "number" or type(usual) ~= "number" or before <= 0 then return nil end
    local moved = (usual - before) / before
    if moved >= TREND_FROM then return "rising" end
    if moved <= -TREND_FROM then return "falling" end
    return nil
end

-- Your skins of all the mobs known for one leather, summed (FRV-664): logs = one { artisan, own } per mob, each
-- { n = skins, items = { [key] = units } } or nil: ForeverArtisan's log of the mob and your farm log's. Both book the
-- same skin, so the one with more skins counts, never both. Returns { n, items, mobs = how many of them you skinned }
function FM.FarmSkinPool(logs)
    local pool = { n = 0, items = {}, mobs = 0 }
    for _, pair in ipairs(logs) do
        local log, own = pair.artisan, pair.own
        if own and (not log or (tonumber(own.n) or 0) > (tonumber(log.n) or 0)) then log = own end
        if log and (tonumber(log.n) or 0) > 0 then
            pool.n, pool.mobs = pool.n + log.n, pool.mobs + 1
            for key, n in pairs(log.items or {}) do pool.items[key] = (pool.items[key] or 0) + n end
        end
    end
    return pool
end

-- The skin of a level (FRV-695), for a beast without skins of its own: your skins of every other mob within 2 levels of
-- level, summed as FM.FarmSkinPool does. logs = one { name, lv, special, artisan, own } per mob; left out are the mob
-- itself (name), the mobs known for a special leather (special) and every item the pool gave fewer than 3 times. nil
-- under 20 skins, or when no item is left
function FM.FarmLevelSkins(logs, level, name)
    local near = {}
    for _, log in ipairs(logs) do
        if not log.special and log.name ~= name and type(log.lv) == "number" and math.abs(log.lv - level) <= LEVEL_SKINS then
            near[#near + 1] = log
        end
    end
    local pool = FM.FarmSkinPool(near)
    if pool.n < LEVEL_SKINS_FROM then return nil end
    for key, n in pairs(pool.items) do
        if n < POOL_SEEN_FROM then pool.items[key] = nil end
    end
    return next(pool.items) ~= nil and pool or nil
end

-- Which skins a row counts (FRV-300): ForeverArtisan's skinning log of the mob (artisanN skins) or your farm log's own
-- (ownN, from 5); nil for none. Your own skins win: ForeverArtisan's from the first one, for a mob known for a special
-- leather (known = true) from the first 5 (as the farm log's). Such a mob's kind (poolN = your skins of every mob known
-- for that leather, its own with them, FM.FarmSkinPool) comes before its own skins from 50 until its own are 100
-- (FRV-664). Other players' skins of the mob (playersN, FRV-699) come after 5 of your own in either log; without them
-- those of every mob known for its leather (playersKindN, FM.FarmPlayersKind, FRV-798), "players' kind"; both before the
-- skin of its level (level = true, FM.FarmLevelSkins, FRV-695). The leather a mob is known for is no source of its own:
-- what nobody counted is not assumed (FRV-761)
function FM.FarmSkinSource(artisanN, ownN, known, poolN, level, playersN, playersKindN)
    artisanN, ownN = tonumber(artisanN) or 0, tonumber(ownN) or 0
    if known and (tonumber(poolN) or 0) >= POOL_SKINS_FROM and math_max(artisanN, ownN) < POOL_OWN_FROM then
        return "its kind"
    end
    local players = (tonumber(playersN) or 0) > 0
    if artisanN >= ((known or level or players) and OWN_SKINS_FROM or 1) then return "ForeverArtisan" end
    if ownN >= OWN_SKINS_FROM then return "your skins" end
    if players then return "players" end
    if known and (tonumber(playersKindN) or 0) > 0 then return "players' kind" end
    if level then return "its level" end
    return nil
end

-- Whether the Dungeons checkbox lists a mob (FRV-303): every spawn point it has is in a dungeon (a battleground is
-- none), and its rank is 0 or 1 (dungeon mobs are elites; rare, rare elite and boss never). Returns that, the dungeon
-- with the most spawn points and their count. spawns is QuestieDB's { [areaId] = { { x, y }, ... } }
function FM.FarmDungeonMob(spawns, isDungeon, rank)
    rank = rank or 0
    if (rank ~= 0 and rank ~= 1) or type(spawns) ~= "table" then return false, nil, 0 end
    local bestZone, bestCount = nil, 0
    for areaId, points in pairs(spawns) do
        local n = type(points) == "table" and #points or 0
        if n > 0 then
            if NOT_DUNGEONS[areaId] or not isDungeon(areaId) then return false, nil, 0 end
            if n > bestCount then bestZone, bestCount = areaId, n end
        end
    end
    return bestZone ~= nil, bestZone, bestCount
end

-- The order of two rows by Gold/h (FRV-303): the rows with a rate first, the most gold per hour first; the rows without
-- one (a dungeon's) after them, the most per kill first
function FM.FarmGphBefore(a, b)
    local ra, rb = a.gph ~= nil, b.gph ~= nil
    if ra ~= rb then return ra end
    if ra then return a.gph > b.gph end
    return (a.perKill or 0) > (b.perKill or 0)
end

-- Whether a herb node or an ore vein of one zone gets its row (FRV-525, FRV-538): 20+ of your gathers of it there
-- (FM.GatherSums' sum; FM.VeinSums': veins), and a skill in its profession of at least what it asks for (asks, a vein's
-- in FM.VEINS), else of the lowest one it was gathered at (any skill above 0 when none was known)
function FM.FarmNodeListed(sum, skill, asks)
    skill = tonumber(skill) or 0
    if type(sum) ~= "table" or (tonumber(sum.gathers) or 0) < NODE_ROWS_FROM or skill <= 0 then return false end
    return skill >= (tonumber(asks) or tonumber(sum.minSkill) or 0)
end

-- The units per gather of each item of a herb node in one zone (FRV-525), or per vein of an ore vein (FRV-538): sum =
-- the node's sum there, total = the same node's over every zone (FM.GatherSums, FM.VeinSums). An item fewer than 1 in
-- 10 of the node's gathers gave (all zones together: a seed, a gem, a Scarce material) counts at its rate over every
-- zone, pooled = true; the others at the zone's own. Returns { { key, rate, pooled }, ... }, the most units first
function FM.FarmNodeRates(sum, total)
    local out = {}
    if type(sum) ~= "table" or (tonumber(sum.gathers) or 0) <= 0 then return out end
    if type(total) ~= "table" or (tonumber(total.gathers) or 0) <= 0 then total = sum end
    for key, units in pairs(total.items or {}) do
        local rate, pooled
        if (total.hauls[key] or 0) / total.gathers < NODE_RARE_SHARE then
            rate, pooled = units / total.gathers, true
        else
            rate, pooled = (sum.items[key] or 0) / sum.gathers, false
        end
        if rate > 0 then out[#out + 1] = { key = key, rate = rate, pooled = pooled } end
    end
    table.sort(out, function(a, b)
        if a.rate ~= b.rate then return a.rate > b.rate end
        return a.key < b.key
    end)
    return out
end

-- Nodes per hour in a zone (FRV-525) from the gather log's own active time there (FM.GatherSums' zone: the gathers
-- that closed a gap of at most 5 minutes over those gaps; FM.VeinSums': the veins, with the time of their own hits);
-- nil while it has none
function FM.FarmNodePace(zone)
    local active = type(zone) == "table" and tonumber(zone.active) or 0
    local paced = type(zone) == "table" and tonumber(zone.paced) or 0
    if active <= 0 or paced <= 0 then return nil end
    return paced / (active / 3600)
end

---------------------------------------------------------------- other AddOns

local function Questie(module)
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
    local ok, m = pcall(loader.ImportModule, loader, module)
    return ok and type(m) == "table" and m or nil
end

function FM.QuestieNPC(id)
    local db = Questie("QuestieDB")
    if not (db and db.GetNPC and id) then return nil end
    local ok, npc = pcall(db.GetNPC, db, id)
    return ok and type(npc) == "table" and npc or nil
end

-- The IDs of every NPC Questie knows, and true; an empty list and false in a Questie without that list
local function NpcIds()
    local db, ids = Questie("QuestieDB"), {}
    if not (db and type(db.NPCPointers) == "table") then return ids, false end
    for id in pairs(db.NPCPointers) do
        if type(id) == "number" then ids[#ids + 1] = id end
    end
    return ids, #ids > 0
end

-- Whether Questie has read what the pass needs: in the seconds after a login it reads its NPCs first and the drop table
-- some steps later. Once it calls itself ready (Questie.API.isReady) a table still missing stays missing
local function QuestieReady()
    local db, drops = Questie("QuestieDB"), Questie("DropDB")
    if not (db and type(db.NPCPointers) == "table" and next(db.NPCPointers) ~= nil) then return false end
    if drops and type(drops.tableWowhead) == "table" then return true end
    local questie = _G.Questie
    local api = type(questie) == "table" and questie.API
    return type(api) == "table" and api.isReady == true
end

-- One field of an NPC, without Questie making a whole object of it: thousands are asked for their level alone
local function NpcField(id, field)
    local db = Questie("QuestieDB")
    if db and db.QueryNPCSingle then
        local ok, value = pcall(db.QueryNPCSingle, id, field)
        if ok then return value end
        return nil
    end
    local npc = FM.QuestieNPC(id)
    return npc and npc[field]
end

local function AreaName(id)
    if C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, id)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return "zone " .. tostring(id)
end

-- Whether an area is a dungeon, by Questie's ZoneDB (false without it)
local function IsDungeon(areaId)
    local zoneDB = Questie("ZoneDB")
    if not (zoneDB and zoneDB.IsDungeonZone) then return false end
    local ok, yes = pcall(zoneDB.IsDungeonZone, areaId)
    return ok and yes == true
end

-- A dungeon's name (FRV-303): Questie's (the client's name of its area first), else the area's
local function DungeonName(areaId)
    local zoneDB = Questie("ZoneDB")
    if zoneDB and zoneDB.GetLocalizedDungeonName then
        local ok, name = pcall(zoneDB.GetLocalizedDungeonName, zoneDB, areaId)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return AreaName(areaId)
end

-- The names of Questie's dungeons (no battleground), as the farm log's zone reads inside one (FRV-693); empty without it
local function DungeonNames()
    local zoneDB, names = Questie("ZoneDB"), {}
    if not (zoneDB and zoneDB.GetDungeons) then return names end
    local ok, list = pcall(zoneDB.GetDungeons, zoneDB)
    for areaId in pairs(ok and type(list) == "table" and list or {}) do
        if type(areaId) == "number" and not NOT_DUNGEONS[areaId] then names[DungeonName(areaId)] = true end
    end
    return names
end

-- The NPCs QuestieDB names as dropping an item (its npcDrops; FRV-300 reads Fel Leather's), an empty list without it
local function ItemDropNPCs(itemId)
    local db = Questie("QuestieDB")
    if not (db and db.QueryItemSingle) then return {} end
    local ok, list = pcall(db.QueryItemSingle, itemId, "npcDrops")
    return ok and type(list) == "table" and list or {}
end

-- [npcId] = the KNOWN_SKINS entry of the leather the mob is known for (FRV-300)
local function KnownSkins()
    local byNpc = {}
    for _, entry in ipairs(KNOWN_SKINS) do
        for _, id in ipairs(entry.dropsOf and ItemDropNPCs(entry.dropsOf) or entry.npcs or {}) do
            if type(id) == "number" then byNpc[id] = entry end
        end
    end
    return byNpc
end

-- Whether a mob is hostile to you (FRV-296), from QuestieDB's raw friendlyToFaction: "A", "H", "AH", or nil when it
-- is hostile to both factions. Questie's own npc.friendly is true for nil too, so it hid every ordinary mob. Hostile:
-- nil, or only the other faction's letter; a faction that cannot be read takes only nil
function FM.FarmHostile(friendlyToFaction, faction)
    if friendlyToFaction == nil then return true end
    if faction == "Alliance" then return friendlyToFaction == "H" end
    if faction == "Horde" then return friendlyToFaction == "A" end
    return false
end

-- Whether a mob is one of the farming areas' (FRV-700), hostile and nobody to talk to. known = Questie rates a drop for
-- it or you killed it 5 times. One friendly to the other faction only when known: its towns are full of vendors. talks =
-- it starts or ends quests: Questie has no faction of Forever's new NPCs, so a friendly one reads as hostile to both
function FM.FarmAreaMob(friendlyToFaction, faction, known, talks)
    if not FM.FarmHostile(friendlyToFaction, faction) then return false end
    return known == true or (friendlyToFaction == nil and not talks)
end

-- A mob's spawn points outside dungeons: how many, the area with the most of them and their count. spawns is
-- QuestieDB's { [areaId] = { { x, y }, ... } }, isDungeon(areaId) tells a dungeon
function FM.FarmWorldSpawns(spawns, isDungeon)
    local total, bestZone, bestCount = 0, nil, 0
    if type(spawns) ~= "table" then return total, bestZone, bestCount end
    for areaId, points in pairs(spawns) do
        local n = type(points) == "table" and #points or 0
        if n > 0 and not isDungeon(areaId) then
            total = total + n
            if n > bestCount then bestZone, bestCount = areaId, n end
        end
    end
    return total, bestZone, bestCount
end

-- Whether the Farm tab lists a mob QuestieDB knows, by its spawns (FRV-296), and FM.FarmWorldSpawns' values: a spawn
-- point outside dungeons lists it; a mob of a dungeon never; one with no spawn at all only when you killed it (Questie's
-- drop table also holds NPCs that are not in Forever's world, with rates and no spawn: Season of Discovery's)
function FM.FarmSpawnsListed(spawns, isDungeon, killed)
    local total, bestZone, bestCount = FM.FarmWorldSpawns(spawns, isDungeon)
    if total > 0 then return true, total, bestZone, bestCount end
    for areaId in pairs(type(spawns) == "table" and spawns or {}) do
        if isDungeon(areaId) then return false, 0, nil, 0 end
    end
    return killed == true, 0, nil, 0
end

local function UiMap(areaId)
    local zoneDB = Questie("ZoneDB")
    if zoneDB and zoneDB.GetUiMapIdByAreaId then
        local ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, areaId)
        if ok and type(map) == "number" then return map end
    end
    return nil
end

-- What a vendor pays for an item, nil for nothing; second value: whether the client has not loaded the item, so cannot tell
local function VendorSell(key)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local id = tonumber(key)
    if not (getInfo and id) then return nil end
    local ok, name, _, _, _, _, _, _, _, _, _, price = pcall(getInfo, id)
    return (ok and type(price) == "number" and price > 0) and price or nil, ok and name == nil
end

-- Skinnable mobs and what one skin gives, from ForeverArtisan's skinning log: { [mob] = { n = skins, items = { [key] =
-- units }, lv = the mean level of the mob skinned (nil: the log has none) } }
local function SkinLog()
    local db = _G.ForeverArtisanSkinningDB
    local raw = type(db) == "table" and db.raw
    local byMob, levels = {}, {}
    if type(raw) ~= "table" then return byMob end
    for _, skin in pairs(raw) do
        if type(skin) == "table" and type(skin.mob) == "string" then
            local items = {}
            for _, it in pairs(type(skin.items) == "table" and skin.items or {}) do
                if type(it) == "table" and it.id then items[tostring(it.id)] = (items[tostring(it.id)] or 0) + (it.n or 1) end
            end
            local m = byMob[skin.mob] or { n = 0, items = {} }
            byMob[skin.mob] = m
            m.n = m.n + 1
            for key, n in pairs(items) do m.items[key] = (m.items[key] or 0) + n end
            if type(skin.level) == "number" then
                local sum = levels[skin.mob] or { 0, 0 }
                levels[skin.mob] = sum
                sum[1], sum[2] = sum[1] + skin.level, sum[2] + 1
                m.lv = sum[1] / sum[2]
            end
        end
    end
    return byMob
end

-- Skinnable mobs ForeverArtisan saw, by name: levels, the zone you skinned them most in, the map spot
local function SkinMobs()
    local db = _G.ForeverArtisanSkinningDB
    local zones = type(db) == "table" and db.zones
    local out = {}
    if type(zones) ~= "table" then return out end
    for _, z in pairs(zones) do
        if type(z) == "table" and type(z.mobs) == "table" then
            for name, m in pairs(z.mobs) do
                if type(m) == "table" and (not out[name] or (m.n or 0) > out[name].n) then
                    out[name] = { n = m.n or 0, minL = m.minL, maxL = m.maxL or m.minL, zone = z.zone or "?", map = z.mapID }
                end
            end
        end
    end
    local raw = type(db.raw) == "table" and db.raw or {}
    local sums = {}
    for _, skin in pairs(raw) do
        local m = type(skin) == "table" and out[skin.mob]
        if m and skin.mapID == m.map and skin.x and skin.y then
            local sm = sums[skin.mob] or { 0, 0, 0 }
            sums[skin.mob] = sm
            sm[1], sm[2], sm[3] = sm[1] + skin.x, sm[2] + skin.y, sm[3] + 1
        end
    end
    for name, sm in pairs(sums) do out[name].x, out[name].y = sm[1] / sm[3], sm[2] / sm[3] end
    return out
end

-- Skinning skill a mob needs
local function SkinReq(level)
    if level <= 10 then return 1 end
    if level <= 20 then return (level - 10) * 10 end
    return level * 5
end

---------------------------------------------------------------- the pass

local state = { rows = nil, t = nil, busy = false }
FM.farm = state

-- Where the mobs of a level range stand (FRV-700): key = the range, the Elites checkbox, your level and faction they were
-- read for, fields = the zones with their areas, mobs = the NPC IDs in them. Questie's places do not change in a session
local kept = {}

function FM.FarmBusy()
    return state.busy
end

-- What started the pass that runs, or the last one (a word of FM.TIMING_WHY), for the loader (FRV-950)
function FM.FarmCause()
    return state.why
end

-- How far the pass that runs is, from 0 to 1 (its first half the drops per item, its second the mobs), and when it
-- started (GetTime()); nil while none runs. For the loader over the Farm tab (FRV-406, ui/table/Busy.lua)
function FM.FarmProgress()
    if not state.busy then return nil end
    return state.share or 0, state.since
end

-- The Farm filters now: the Mob level range for this level, whether elites are listed (FRV-298), whether dungeon
-- mobs are (FRV-303), whether herb nodes are (FRV-525, on unless unchecked) and the hours of a session (FRV-599)
local function FarmFilters(level)
    local set = FM.FilterSet and FM.FilterSet("farm") or {}
    local lo, hi = FM.FarmLevelRange(set, level)
    return lo, hi, set.farmElites == true, set.farmDungeons == true, set.farmNodes ~= false,
        tonumber(set.farmSession) or FARM_SESSION_HOURS
end

-- The gather log's newest line: a new gather is new data for the pass (FarmDataMoved)
local function GatherHead(r)
    local lines = type(r.gather) == "table" and r.gather or nil
    return lines and lines[#lines] or nil
end

-- The pass. why: what starts it (a word of FM.TIMING_WHY; Refresh without one)
function FM.ComputeFarm(onDone, why)
    why = why or "refresh"
    if state.busy then
        state.again = why -- Refresh while a pass runs: one more when it ends
        return
    end
    state.busy, state.why = true, why
    state.again = false
    -- the loader's start and progress (FRV-406); a pass that follows the one before in the same frame (Refresh while it
    -- ran) keeps that one's start, so the loader stays up without a gap (review round 1)
    local now = GetTime and GetTime() or 0
    if state.ended ~= now then state.since = now end
    state.share, state.ended = 0, nil
    -- a pass that counted items before the client had them may have left mobs out of the areas (ReadFields' known): read anew
    if state.unsure then kept.key = nil end
    state.unsure, state.late = nil, nil
    state.run = (state.run or 0) + 1
    local run = state.run
    local r = FM.R()
    local view = FM.FpView(r.last)
    local now = FM.Now()
    local nowMinutes = math_floor((now - (FM.EPOCH or 0)) / 60)
    local farm = r.farm or {}
    local mobs = farm.mobs or {}
    local level = UnitLevel and UnitLevel("player") or 1
    if FM.IsSecret(level) or type(level) ~= "number" then level = 1 end
    local lo, hi, elites, dungeons, nodes, hours = FarmFilters(level)
    local skinSkill = FM.SkinningSkill and FM.SkinningSkill() or 0
    local herbSkill = FM.GatherSkill and FM.GatherSkill(FM.GATHER_HERBALISM) or 0 -- FRV-525: the node rows' gate
    local mineSkill = FM.GatherSkill and FM.GatherSkill(FM.GATHER_MINING) or 0    -- FRV-538: the vein rows'
    local gatherHead = GatherHead(r)
    local looted = FM.farmLooted or 0
    local players = FM.FarmPlayersOn() -- FRV-699: other players' counts are there and used
    local myRuns = dungeons and type(r.runs) == "table" and r.runs[FM.PlayerName()] or nil -- FRV-704: your dungeon runs
    local runsBooked = FM.runsBooked or 0
    local skinByMob = SkinLog()
    local leatherOf = KnownSkins() -- FRV-300: the mobs known for their leather
    local knownSkin = skinSkill > 0 and leatherOf or {}
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if FM.IsSecret(faction) then faction = nil end

    -- an item's usual price (FM.UsualPrice, the 7 days before today) and its buyers per day (FM.Buyers in trade/calc/FlipRule.lua,
    -- as Picks and the flip rule read them), false without one: both from one reading of its records, the slow part
    local usuals, buyers = {}, {}
    local function ReadMarket(key)
        local item = type(r.items) == "table" and r.items[key]
        local records = item and FM.DetailRecords and FM.DetailRecords(item) or nil
        usuals[key] = FM.UsualPrice and FM.UsualPrice(key, now, records) or false
        local ok, out
        if records and FM.Buyers then ok, out = pcall(FM.Buyers, records, nowMinutes) end
        buyers[key] = ok and type(out) == "table" and type(out.perDay) == "number" and out.perDay or false
    end
    local function Usual(key)
        if usuals[key] == nil then ReadMarket(key) end
        return usuals[key] or nil
    end
    local function Buyers(key)
        if buyers[key] == nil then ReadMarket(key) end
        return buyers[key] or nil
    end

    -- what selling one unit of an item brings: the value, where it sells ("AH" or "vendor") and the vendor's price. On
    -- the AH the lower of its listing price and its usual price (FRV-694; until 1.182 the usual one only for an item with
    -- under 3 listed): a farm sells over days, not into one scan's spike
    -- An item whose data the client has not loaded has no vendor's price: it counts at its AH value or as nothing, and
    -- `unloaded` keeps what it counted at first for the end of the pass (LoadLate, FRV-757)
    local values, unloaded = {}, {}
    local function SellValue(key)
        local v = values[key]
        if v then return v[1], v[2], v[3] end
        local value, src = 0, nil
        local p = view.Get(key)
        if p and p.ladder[1] then
            local listing = math_max(FM.MinListPrice(key, p), p.ladder[1][1] - 1)
            local sell = FM.FarmSellPrice(listing, Usual(key))
            value, src = sell * (1 - AH_CUT), "AH"
        end
        local vendor, notLoaded = VendorSell(key)
        vendor = vendor or 0
        if vendor > value then value, src = vendor, "vendor" end
        if notLoaded and not unloaded[key] then unloaded[key] = value end
        values[key] = { value, src, vendor }
        return value, src, vendor
    end

    -- what one unit of an item is worth to you: its SellValue; a herb seed its Best (FRV-528, trade/Seeds.lua: sold,
    -- planted in a Greenhouse someone placed or combined, from the seed log's results), where planting or combining
    -- names its use ("plant", "combine") in place of where it sells, so the market's depth does not cut it
    local seedValues = {}
    local function Value(key)
        local tier = FM.SeedTier and FM.SeedTier(key)
        if not (tier and FM.SeedWorth and FM.SeedLogResults) then return SellValue(key) end
        local v = seedValues[key]
        if v == nil then
            local plants, combines = FM.SeedLogResults(tier, now)
            local w = FM.SeedWorth(tier, function(k) return (SellValue(k)) end, plants, combines, nil)
            local _, _, vendor = SellValue(key)
            v = (w.best and w.best ~= "sell") and { w.bestValue, w.best, vendor } or false
            seedValues[key] = v
        end
        if not v then return SellValue(key) end
        return v[1], v[2], v[3]
    end

    -- one item of a row (FRV-297): rate = units per kill at kph kills per hour. { key, rate, value (one unit), per (a
    -- kill's worth with the market's depth), paper (without it), noBuyers (an AH good without a buyers figure), cut
    -- (the depth cut it: perDay, units of a session, sellable = the units sold at the AH price), use (a herb seed
    -- valued planted or combined, FRV-528: "plant" or "combine"), ah (it sells on the AH: FM.FarmPartTrend) }
    local function Part(key, rate, kph)
        local value, src, vendor = Value(key)
        local part = { key = key, rate = rate, value = value, per = rate * value, paper = rate * value }
        if src == "plant" or src == "combine" then part.use = src end
        if src == "AH" then part.ah = true end
        if src == "AH" and rate > 0 and value > 0 then
            local perDay = Buyers(key)
            if perDay == nil then
                part.noBuyers = true
            else
                local units = kph * hours * rate
                local total, cut, sellable = FM.FarmDepthValue(units, value, vendor, perDay)
                if cut then
                    part.per = total / units * rate
                    part.cut, part.perDay, part.units, part.sellable, part.hours = true, perDay, units, sellable, hours
                end
            end
        end
        return part
    end

    -- what one skin is worth per kill at a row's pace; the most valuable skin item goes to row.skinKey / row.skinPer,
    -- every item to row.skinParts
    local function SkinValue(log, row, kph)
        local skin, paper = 0, 0
        row.skinParts = {}
        for key, n in pairs(log.items) do
            local part = Part(key, n / log.n, kph)
            skin, paper = skin + part.per, paper + part.paper
            row.skinParts[#row.skinParts + 1] = part
            if part.per > (row.skinPer or 0) then row.skinKey, row.skinPer = key, part.per end
        end
        table.sort(row.skinParts, function(a, b) return a.per > b.per end)
        return skin, paper
    end

    -- kills per hour: yours by mob level (FRV-698), an elite's apart (FRV-298); while no 5 levels hold 30 minutes the
    -- log's pace over every level, else the default. Returns the pace, whether it is yours, and FM.FarmBandPace's levels
    local bands, eliteBands = FM.FarmBands(farm.cells, mobs)
    local function PaceAt(lv, elite)
        local rate, from, to, same = FM.FarmBandPace(elite and eliteBands or bands, lv)
        if rate then return rate, true, from, to, same end
        if elite then return FM.FarmPace(farm.eliteActive, farm.eliteKills, ELITE_KPH) end
        return FM.FarmPace(farm.active, farm.kills, DEFAULT_KPH)
    end

    local rows, valued = {}, {} -- the tab's rows; the mobs the pass valued, [NPC ID] = row
    local questieItems = {} -- items Questie's drop table rates mob by mob: never in your average (FRV-299)
    local wowhead
    local dropDB = Questie("DropDB")
    if dropDB then wowhead = dropDB.tableWowhead end
    local mapped = Questie("QuestieDB") ~= nil -- its map of where mobs stand: areas, else the mobs of your log (FRV-700)
    state.questie = mapped
    state.early = mapped and not QuestieReady() -- FM.EnsureFarm runs the pass again once it is

    -- fn(entry) over a list in slices of what a frame has time for, an error in one entry kept to it; the loader goes
    -- from one share to the other meanwhile
    local function Sliced(list, perFrame, from, to, fn, next_)
        FM.RunSliced(list, perFrame, function(entry, i)
            state.share = from + (to - from) * i / #list
            local ok, err = pcall(fn, entry)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end, next_)
    end

    -- FRV-664: what kind of loot a mob has (FM.FarmLootKind), from your corpses, your skins and Questie's table
    local clothRate, beastRated = {}, {} -- [npcId] = its best cloth rate in percent; whether it is a beast (BEASTS,
                                         -- BEASTS_NO_SKIN, or one of BEAST_ITEMS is named for it) ...
    local noSkin = {}                    -- ... and one without a skin (BEASTS_NO_SKIN, NO_SKIN_ITEMS; FRV-695)
    for _, npcId in ipairs(BEASTS) do beastRated[npcId] = true end
    for _, npcId in ipairs(BEASTS_NO_SKIN) do beastRated[npcId], noSkin[npcId] = true, true end
    local function ReadKinds(wowheadTable)
        for item in pairs(CLOTHS) do
            for npcId, rate in pairs(type(wowheadTable[item]) == "table" and wowheadTable[item] or {}) do
                if type(rate) == "number" then clothRate[npcId] = math_max(clothRate[npcId] or 0, rate) end
            end
        end
        for item in pairs(BEAST_ITEMS) do
            for npcId in pairs(type(wowheadTable[item]) == "table" and wowheadTable[item] or {}) do
                beastRated[npcId] = true
                if NO_SKIN_ITEMS[item] then noSkin[npcId] = true end
            end
        end
    end
    local function KindOf(npc, mob, name)
        local id = tonumber(npc) or 0
        name = name or (mob and mob.n)
        local skinned = (mob and (tonumber(mob.s) or 0) > 0) or (name ~= nil and skinByMob[name] ~= nil)
        return FM.FarmLootKind(mob, clothRate[id], skinned or leatherOf[id] ~= nil or beastRated[id] == true)
    end

    -- FRV-695: your skins per mob name, made once: its level (the mean of its skins' in ForeverArtisan's log, else the farm
    -- log's), both logs, and the KNOWN_SKINS entry of the special leather it is known for (special). Questie's IDs say
    -- which mobs are; without Questie one is known for a leather once a skin of it held it, in either log (FRV-761)
    local levelLogs, logOf
    local function LevelLogs()
        if levelLogs then return levelLogs end
        levelLogs, logOf = {}, {}
        local special = {}
        for id, entry in pairs(leatherOf) do
            local info, own = FM.QuestieNPC(id), mobs[tostring(id)]
            local name = info and info.name or (own and own.n)
            if name then special[name] = entry end
        end
        local function Entry(name)
            local e = logOf[name]
            if not e then
                e = { name = name, special = special[name] }
                logOf[name] = e
                levelLogs[#levelLogs + 1] = e
            end
            return e
        end
        for name, log in pairs(skinByMob) do
            local e = Entry(name)
            e.artisan, e.lv = log, log.lv
        end
        for npc, mob in pairs(mobs) do
            -- a mob logged while Questie was off has no name; with none now either its skins are left out, ForeverArtisan's
            -- log has the same ones under its name
            local info = not mob.n and FM.QuestieNPC(tonumber(npc)) or nil
            local name = mob.n or (info and info.name)
            if name and (tonumber(mob.s) or 0) > 0 then
                local e = Entry(name) -- NPCs of one name together, as ForeverArtisan's log has them
                e.lv, e.own = e.lv or mob.lv, e.own or { n = 0, items = {} }
                e.own.n = e.own.n + mob.s
                for key, n in pairs(mob.sk or {}) do e.own.items[key] = (e.own.items[key] or 0) + n end
            end
        end
        for _, e in ipairs(mapped and {} or levelLogs) do
            for _, entry in ipairs(KNOWN_SKINS) do
                if (e.artisan and e.artisan.items[entry.leather]) or (e.own and e.own.items[entry.leather]) then
                    e.special = e.special or entry
                end
            end
        end
        return levelLogs
    end

    -- the KNOWN_SKINS entry of a mob; FRV-664: your skins of every mob known for one leather, summed once
    local function LeatherOf(npc, name)
        local known = leatherOf[tonumber(npc) or 0]
        if known or mapped then return known end
        LevelLogs()
        local e = logOf[name]
        return e and e.special
    end
    local pools = {}
    local function SkinPool(entry)
        if not pools[entry] then
            local logs = {}
            for _, e in ipairs(LevelLogs()) do
                if e.special == entry then logs[#logs + 1] = e end
            end
            pools[entry] = FM.FarmSkinPool(logs)
        end
        return pools[entry]
    end
    -- FRV-798: other players' skins of every mob known for one leather, read once; nil under 10. Only of the mobs whose NPC
    -- ID is known: without Questie that is Devilsaur Leather's
    local theirPools = {}
    local function TheirPool(entry)
        if not players then return nil end
        if theirPools[entry] == nil then
            local npcs = {}
            for id, of in pairs(leatherOf) do
                if of == entry then npcs[#npcs + 1] = id end
            end
            theirPools[entry] = FM.FarmPlayersKind(npcs) or false
        end
        return theirPools[entry] or nil
    end

    -- the skin of its level for a beast with under 5 skins of its own (skins), also one known for a special leather
    -- (FRV-761); nil for any other mob and, until you skinned one, a beast without a skin (a spider, a vulture)
    local function LevelSkins(npc, own, name, lv, skins)
        if skins >= OWN_SKINS_FROM or KindOf(npc, own, name) ~= "beast" then return nil end
        if skins == 0 and noSkin[tonumber(npc) or 0] then return nil end
        return FM.FarmLevelSkins(LevelLogs(), lv, name)
    end

    -- a row's skin, for a skinner who may skin it: ForeverArtisan's skinning log when it has the mob, your farm log's skins
    -- only otherwise (FRV-295: both tell a skin by the Skinning cast now, ForeverArtisan's holds the skins from before); a
    -- beast known for its leather: your skins of every mob known for it from 50 (FRV-664); a mob without 5 skins of yours:
    -- what it gave other players (theirs, FRV-699), else what every mob known for its leather gave them (FRV-798; the row's
    -- source stays "players", with skinMobs and skinLeather), else for a beast the skin of its level (FRV-695). The leather
    -- it is known for counts only from skins that were counted (FRV-761): until then row.skinLeft names it. Returns its
    -- worth a kill and the one on paper
    local function RowSkin(row, npc, own, name, lv, pace, theirs)
        local log, known = skinByMob[name], LeatherOf(npc, name)
        local pool = known and SkinPool(known)
        local artisanN, ownN = log and log.n or 0, own and own.s or 0
        local atLevel = LevelSkins(npc, own, name, lv, math_max(artisanN, ownN))
        -- a row made from ForeverArtisan's log alone has no NPC ID, so nobody can say that other players have no 5 skins of it
        local theirPool = known and row.npc and TheirPool(known) or nil
        local source = FM.FarmSkinSource(artisanN, ownN, known ~= nil, pool and pool.n, atLevel ~= nil, theirs and theirs.n,
            theirPool and theirPool.n)
        if known and (source == nil or source == "its level") then
            row.skinLeft = { key = known.leather, value = (Value(known.leather)) }
        end
        if source == "players" then
            log = theirs
            row.skinN = theirs.n
        elseif source == "players' kind" then
            log, source = theirPool, "players"
            row.skinN, row.skinMobs, row.skinLeather = theirPool.n, theirPool.mobs, known.leather
        elseif source == "its level" then
            log = atLevel
            row.skinN, row.skinMobs = atLevel.n, atLevel.mobs
        elseif source == "its kind" then
            log = pool
            row.skinN, row.skinMobs, row.skinLeather = pool.n, pool.mobs, known.leather
        elseif source == "your skins" then
            log = { n = own.s, items = own.sk or {} }
        end
        row.skinSource = source
        if not source then return 0, 0 end
        return SkinValue(log, row, pace)
    end

    -- FRV-693: whether your corpses of a mob are a dungeon's, the open world's otherwise
    local dungeonNames, dungeonMobs = nil, {}
    local function IsDungeonMob(npc, mob)
        local yes = dungeonMobs[npc]
        if yes == nil then
            dungeonNames = dungeonNames or DungeonNames()
            local info = FM.QuestieNPC(tonumber(npc))
            yes = FM.FarmDungeonCorpse(mob.z, info and info.spawns, IsDungeon, dungeonNames)
            dungeonMobs[npc] = yes
        end
        return yes
    end
    local function IsWorldMob(npc, mob) return not IsDungeonMob(npc, mob) end

    -- your average coins and other loot per corpse at a level, of mobs of one kind (FRV-664; nil: all of them) in the
    -- open world or in dungeons (FRV-693), valued at a pace (FRV-299): { coins, loot, paper, kills, cut (how many of its
    -- items the market's depth cut), kind, luck (FRV-693: a part per item it saw fewer than 3 times, not in loot) }, nil
    -- under 10 corpses. Too few with coins: of all mobs; too few of the others: none, they never take humanoids' loot
    local averages, averageValues = {}, {}
    local function AverageAt(lv, pace, kind, dungeon)
        local slot = lv .. ":" .. (kind or "all") .. (dungeon and ":dungeon" or "")
        local a = averages[slot]
        if a == nil then
            a = FM.FarmAverage(mobs, lv, questieItems, kind, KindOf, dungeon and IsDungeonMob or IsWorldMob) or false
            averages[slot] = a
        end
        if not a and kind == "coins" then return AverageAt(lv, pace, nil, dungeon) end
        if not a then return nil end
        local id = slot .. ":" .. math_floor(pace + 0.5)
        local v = averageValues[id]
        if v then return v end
        local loot, paper, cut = 0, 0, 0
        for key, n in pairs(a.items) do
            local part = Part(key, n / a.kills, pace)
            loot, paper = loot + part.per, paper + part.paper
            if part.cut then cut = cut + 1 end
        end
        local luck = {}
        for key, n in pairs(a.luck) do
            local part = Part(key, n / a.kills, pace)
            part.average = true -- (its rate is of all those mobs, not of this one: the tooltip says so, FRV-741)
            if part.paper > 0 then luck[#luck + 1] = part end
        end
        v = { coins = a.coins, loot = loot, paper = paper, kills = a.kills, cut = cut, kind = kind, luck = luck }
        averageValues[id] = v
        return v
    end

    -- a mob's kills per hour: yours at its level or an elite's (paceFrom, paceTo: the levels it is from, FRV-698;
    -- paceSame: they are the mob's); an area's walk and spawn points come on top (FM.FarmAreaPlan), a route's own points here
    -- (FRV-703, FM.FarmRoutePace). A dungeon row has none
    -- (FRV-303). Returns the pace that tells which of its rated drops are rare (FRV-697), a dungeon row's that of its rank
    local function RowPace(row, route)
        local rate, own, from, to, same = PaceAt(math_floor((row.minL + (row.maxL or row.minL)) / 2), row.elite)
        if row.noRate then
            row.paceOwn, row.kph = false, nil
            return rate
        end
        row.paceOwn, row.paceFrom, row.paceTo, row.paceSame = own, from, to, same
        row.kph = rate
        if route then
            local cells = type(farm.cells) == "table" and farm.cells or {}
            FM.FarmRoutePace(row, route, cells[route.field.map])
        end
        return row.kph
    end

    -- a row's sums: per kill and per hour with the market's depth, the same without it (paper), what its rare drops add
    -- an hour on average (luck, FRV-693; a kill: luckKill), and how sure it is (its ordinary hour: luck makes no guess)
    local function Finish(row, paper)
        row.perKill = row.items + row.coins + row.loot + row.skin
        -- a dungeon row (FRV-303): its value per kill, no rate
        row.gph = row.kph and row.kph * row.perKill or nil
        row.paperKill = paper + row.coins
        row.paperGph = row.kph and row.kph * row.paperKill or nil
        local luck = 0
        if row.luckParts then
            for _, part in ipairs(row.luckParts) do luck = luck + part.per end
            table.sort(row.luckParts, function(a, b)
                if a.per ~= b.per then return a.per > b.per end
                return a.key < b.key
            end)
        end
        row.luckKill, row.luck = luck, row.kph and row.kph * luck or nil
        local noBuyers, cut = 0, 0
        for _, list in ipairs({ row.parts, row.skinParts or {} }) do
            for _, part in ipairs(list) do
                if part.noBuyers then noBuyers = noBuyers + 1 end
                if part.cut then cut = cut + 1 end
            end
        end
        row.noBuyers, row.cutParts = noBuyers, cut -- the tooltip names them
        row.worth = FM.FarmWorth(row.dropSource, row.skinSource)
        -- a route's kills an hour are its respawn's where that limits them, yours once you measured it (FRV-703)
        local paceOwn = row.paceOwn
        if row.routeCapped then paceOwn = row.respawnGaps ~= nil end
        row.conf = FM.FarmConf({ worth = row.worth, paceOwn = paceOwn, noRate = row.noRate })
    end

    -- the herb node rows (FRV-525): one per node and zone with 20+ gathers in the gather log (every character of the
    -- realm), for a character whose Herbalism reaches the lowest skill it was gathered at; the items per node at their
    -- value with the market's depth (a rare one at its rate over every zone), the nodes per hour from the zone's active
    -- time (none yet: no rate, as a dungeon row). The lines the seed log marked are no world node (FM.GatherSums).
    -- And the ore vein rows (FRV-538, veins = true): the same per kind of vein, one vein in place of one gather
    -- (FM.VeinSums), for a character whose Mining reaches what the vein asks for (FM.VEINS)
    local function NodeRows(veins)
        local skill, Sums = herbSkill, FM.GatherSums
        if veins then skill, Sums = mineSkill, FM.VeinSums end
        if not (nodes and skill > 0 and Sums) then return end
        local sums = Sums(r.gather, veins and FM.GATHER_MINING or FM.GATHER_HERBALISM)
        for _, sum in pairs(sums.nodes) do
            local known = veins and FM.VEINS and FM.VEINS[tonumber(sum.node) or 0] or nil -- { skill, ore, name }
            if FM.FarmNodeListed(sum, skill, known and known[1]) then
                local zone = sums.zones[sum.map and tostring(sum.map) or "?"]
                local pace = FM.FarmNodePace(zone)
                local row = { node = sum.node, parts = {}, kills = sum.gathers, first = sum.first,
                    minSkill = sum.minSkill, uiMap = sum.map, x = sum.x, y = sum.y, key = sum.main or "0", kph = pace,
                    paceOwn = pace ~= nil, noRate = pace == nil or nil, active = zone and zone.active or 0,
                    paced = zone and zone.paced or 0, dropSource = "your gathers", coins = 0, loot = 0, skin = 0 }
                if veins then
                    row.vein, row.hits = true, sum.hits
                    -- its ore, not the stone that came as often; the skill it asks for
                    if known and (sum.items[tostring(known[2])] or 0) > 0 then row.key = tostring(known[2]) end
                    if known then row.minSkill = known[1] end
                end
                row.mobName = known and known[3] or FM.GetName and FM.GetName(row.key) or row.key
                row.zone = (sum.map and FM.MapName and FM.MapName(sum.map)) or (sum.map and ("map " .. sum.map)) or "?"
                local items, paper, noBuyers, cut = 0, 0, 0, 0
                for _, rate in ipairs(FM.FarmNodeRates(sum, sums.totals[sum.node])) do
                    local part = Part(rate.key, rate.rate, pace or 0)
                    part.pooled = rate.pooled
                    items, paper = items + part.per, paper + part.paper
                    if part.noBuyers then noBuyers = noBuyers + 1 end
                    if part.cut then cut = cut + 1 end
                    row.parts[#row.parts + 1] = part
                end
                table.sort(row.parts, function(a, b)
                    if a.per ~= b.per then return a.per > b.per end
                    return a.rate > b.rate
                end)
                row.items, row.perKill = items, items
                row.gph = pace and pace * items or nil
                row.paperGph = pace and pace * paper or nil
                row.noBuyers, row.cutParts = noBuyers, cut -- the tooltip names them
                row.conf = FM.FarmConf({ worth = "yours", paceOwn = row.paceOwn, noRate = row.noRate })
                if row.perKill > 0 then rows[#rows + 1] = row end
            end
        end
    end

    -- your own runs of a dungeon alone (FRV-704, scan/RunLog.lua), with the Dungeons checkbox: one row per dungeon with 2 or
    -- more of this character, its items at their value (no market depth: a run's are a few of each)
    local function RunRows()
        if not (dungeons and FM.RunRows) then return end
        for _, row in ipairs(FM.RunRows(myRuns, function(key) return (Value(key)) end)) do rows[#rows + 1] = row end
    end

    -- one mob as the pass values it: its levels, drops, coins, other loot and skin per kill, its pace and what is luck. c =
    -- { id = its NPC ID, q = its drops out of Questie's table or nil, players = other players' counts of it or nil (FRV-699,
    -- FM.FarmPlayersMob) }. nil for a mob that is not listed: out of the level range, friendly, of a rank or a place left
    -- out, or worth nothing
    local function MobRow(c)
        local info = FM.QuestieNPC(c.id)
        local own = mobs[tostring(c.id)]
        local minL = info and info.minLevel or (own and own.lv)
        local maxL = info and info.maxLevel or minL
        if not minL then return end
        if not FM.FarmLevelFits(minL, maxL, lo, hi) then return end
        local name = (info and info.name) or (own and own.n) or ("NPC " .. c.id)
        local kills = own and FM.FarmKills(own) or 0
        -- where: the zone with the most spawn points outside dungeons
        local bestZone, bestCount = nil, 0
        -- a mob of a dungeon, with the Dungeons checkbox (FRV-303): rank 0 or 1, the dungeon as its zone, no rate
        local inDungeon = false
        if info and dungeons and FM.FarmHostile(info.friendlyToFaction, faction) then
            inDungeon, bestZone, bestCount = FM.FarmDungeonMob(info.spawns, IsDungeon, info.rank)
            if not inDungeon then bestZone, bestCount = nil, 0 end
        end
        if info and not inDungeon then
            -- rare, rare elite and boss never, an elite with the Elites checkbox (FRV-298); none that is friendly or
            -- spawns only in dungeons
            if not FM.FarmRankListed(info.rank, elites) or not FM.FarmHostile(info.friendlyToFaction, faction) then return end
            local listed, _
            listed, _, bestZone, bestCount = FM.FarmSpawnsListed(info.spawns, IsDungeon, kills > 0)
            if not listed then return end
        end
        -- an elite no area holds in numbers (FRV-703): its route in the zone with most of its points
        local route = not inDungeon and kept.routes and kept.routes[c.id] or nil
        if route then bestZone, bestCount = route.zone, #route.points end
        local avgLevel = (minL + maxL) / 2
        local row = { npc = c.id, mobName = name, minL = minL, maxL = maxL, parts = {},
            elite = info ~= nil and info.rank == 1, noRate = inDungeon or nil, dungeon = inDungeon or nil, route = route and true }
        row.zone = (inDungeon and DungeonName(bestZone)) or (bestZone and AreaName(bestZone)) or (own and own.z) or "?"
        row.zoneId, row.spawns = bestZone, bestCount
        -- a dungeon row's spot is its entrance (FM.FarmWaypoint), never a point on the dungeon's own map
        if bestZone and info.spawns[bestZone] and not inDungeon then
            local sx, sy, n = 0, 0, 0
            for _, pt in ipairs(info.spawns[bestZone]) do
                if type(pt) == "table" and pt[1] and pt[2] then
                    sx, sy, n = sx + pt[1], sy + pt[2], n + 1
                end
            end
            if n > 0 then row.x, row.y = sx / n, sy / n end
        end
        if route then -- its points, the arrow goes to the nearest one
            row.centres = FM.FarmRouteSpots(route)
            row.uiMap, row.x, row.y = route.field.map, row.centres[1].x, row.centres[1].y
        end
        local rarePace = RowPace(row, route)
        -- drops: yours after enough kills, else what other players' corpses held (FRV-699), else Questie's rates; each
        -- valued with the market's depth (a dungeon row has no pace: its drops at their value, FRV-303). A lucky one
        -- (FRV-693, FRV-697) goes to luckParts
        local pace = row.kph or 0
        row.kills, row.luckParts = kills, {}
        local corpse, theirSkins = c.players and c.players.corpse, c.players and c.players.skins
        local items, paper, mainKey, mainValue = 0, 0, nil, 0
        local function AddPart(key, rate, lucky)
            local part = Part(key, rate, pace)
            if part.paper <= 0 then return end
            if lucky then
                row.luckParts[#row.luckParts + 1] = part
                return
            end
            items, paper = items + part.per, paper + part.paper
            row.parts[#row.parts + 1] = part
            if part.per > mainValue then mainKey, mainValue = key, part.per end
        end
        if own and kills >= OWN_DROPS_FROM then
            row.dropSource = "your kills"
            local gave = own.c or 0 -- all its corpses gave you, coins and drops
            for key, n in pairs(own.d or {}) do gave = gave + n * Value(key) end
            for key, n in pairs(own.d or {}) do
                AddPart(key, n / kills, FM.FarmLuckyDrop(n, n * Value(key), gave))
            end
        elseif corpse then
            row.dropSource, row.dropCorpses, row.questItems = "players", corpse.corpses, 0
            local held = {}
            for _, d in ipairs(corpse.drops) do
                held[d.key] = true
                AddPart(d.key, d.rate, d.seen < POOL_SEEN_FROM or FM.FarmRareDrop(d.chance, rarePace))
            end
            -- their counts leave quest items out: those at Questie's rates
            for _, d in ipairs(c.q and c.q.drops or {}) do
                if not held[d.key] and FM.FarmQuestItem(d.key) then
                    row.questItems = row.questItems + 1
                    AddPart(d.key, d.rate, FM.FarmRareDrop(d.rate, rarePace))
                end
            end
        elseif c.q then
            row.dropSource = "Questie"
            for _, d in ipairs(c.q.drops) do AddPart(d.key, d.rate, FM.FarmRareDrop(d.rate, rarePace)) end
        end
        -- coins: other players' with their drops, else yours with this mob, else your average at its level; while the
        -- drops are neither yours nor theirs, your average of the other loot at its level too (FRV-299), of mobs of its
        -- kind (FRV-664) in the open world or, for a dungeon's mob, in dungeons; what it saw fewer than 3 times is luck
        -- (FRV-693)
        local coins, loot = 0, 0
        if row.dropSource == "players" then
            coins, row.coinsSource = corpse.coins, "players"
        elseif own and kills >= OWN_COINS_FROM then
            coins, row.coinsSource = (own.c or 0) / kills, "your kills"
        end
        if row.dropSource ~= "your kills" and row.dropSource ~= "players" then
            local kind = KindOf(c.id, own, name)
            local avg = AverageAt(avgLevel, pace, kind, inDungeon)
            if avg then
                if not row.coinsSource and kind ~= "beast" and kind ~= "none" then
                    coins, row.coinsSource = avg.coins, "your average"
                end
                loot, paper = avg.loot, paper + avg.paper
                row.lootKills, row.lootPaper, row.lootCut = avg.kills, avg.paper, avg.cut
                row.lootKind = avg.kind
                for _, part in ipairs(avg.luck) do row.luckParts[#row.luckParts + 1] = part end
            end
        end
        local skin = 0
        if skinSkill > 0 and skinSkill >= SkinReq(maxL) then
            local skinPaper
            skin, skinPaper = RowSkin(row, c.id, own, name, avgLevel, pace, theirSkins)
            paper = paper + skinPaper
        end
        row.items, row.coins, row.loot, row.skin = items, coins, loot, skin
        Finish(row, paper)
        if row.perKill <= 0 then return end
        row.key = mainKey or (own and next(own.d or {})) or "0"
        table.sort(row.parts, function(a, b) return a.per > b.per end)
        return row
    end

    -- the values of items you may not have seen this session, read over the frames: first the client loads their data, a
    -- vendor's price is nothing before (FM.FarmPlayersLoad). One the pass has asked for already without a vendor's price is
    -- asked again, also when its data came by itself meanwhile
    local waited = {} -- asked for and waited for here: not asked for again at the end of the pass
    local function ReadPrices(items, from, to, next_)
        FM.FarmPlayersLoad(items, function()
            for _, key in ipairs(items) do
                waited[key] = true
                local v = values[key]
                if v and v[3] == 0 then values[key], seedValues[key] = nil, nil end
            end
            Sliced(items, 150, from, to, function(key) Value(key) end, next_)
        end)
    end

    -- 1. the drops per NPC from Questie's table, then next()
    local perNpc = {}
    local function ReadDrops(next_)
        local items = {}
        if type(wowhead) == "table" then
            ReadKinds(wowhead)
            for itemId in pairs(wowhead) do
                items[#items + 1] = itemId
                questieItems[tostring(itemId)] = true
            end
        end
        -- the items of your averages at these levels too: their prices are read here over the frames, not all in the one
        -- step of the first mob that asks for an average (FRV-694: each item's usual price now)
        local asked = {}
        for _, mob in pairs(mobs) do
            if type(mob.lv) == "number" and mob.lv >= lo - AVERAGE_LEVELS and mob.lv <= hi + AVERAGE_LEVELS then
                for key in pairs(type(mob.d) == "table" and mob.d or {}) do
                    if not questieItems[key] and not asked[key] then
                        asked[key] = true
                        items[#items + 1] = key
                    end
                end
            end
        end
        Sliced(items, 150, 0, 0.5, function(itemId)
            local key = tostring(itemId)
            local value = Value(key)
            local rates = type(wowhead) == "table" and wowhead[itemId]
            if value <= 0 or type(rates) ~= "table" then return end
            local median = FM.FarmRateMedian(rates)
            for npcId, rate in pairs(rates) do
                -- an artifact of the table (FRV-697) is left out of the mob's row altogether
                if type(rate) == "number" and rate > 0 and type(npcId) == "number" and not FM.FarmRateArtifact(rate, median) then
                    local e = perNpc[npcId]
                    if not e then
                        e = { value = 0, drops = {} }
                        perNpc[npcId] = e
                    end
                    e.value = e.value + rate / 100 * value
                    e.drops[#e.drops + 1] = { key = key, rate = rate / 100 }
                end
            end
        end, next_)
    end

    -- 2. where the mobs of the range stand (FRV-700): Questie's points of each zone and the areas in them
    -- (trade/FarmAreas.lua), kept for the session. Which mobs count: FM.FarmAreaMob
    local function ReadFields(next_)
        local key = table.concat({ lo, hi, tostring(elites), level, tostring(faction) }, ":")
        if kept.key == key then return next_() end
        local ids, all = NpcIds()
        if not all then -- another Questie without its list of NPCs: the mobs it rates a drop for and yours
            for id in pairs(perNpc) do ids[#ids + 1] = id end
            for npc in pairs(mobs) do
                if not perNpc[tonumber(npc)] then ids[#ids + 1] = tonumber(npc) end
            end
        end
        local near, fields, byZone, list = {}, {}, {}, {}
        local function Field(areaId)
            local field = byZone[areaId]
            if field == nil then
                local map = not IsDungeon(areaId) and UiMap(areaId) or nil
                local w, h = FM.FarmMapYards(map)
                field = w and FM.FarmField(areaId, w, h) or false -- a zone without a size has no areas
                byZone[areaId] = field
                if field then
                    field.map = map
                    fields[#fields + 1] = field
                end
            end
            return field
        end
        local function Search()
            Sliced(FM.FarmFieldUnits(fields), 4, 0.65, 0.8, function(unit) unit() end, function()
                -- not for the session while Questie still read: which mobs are known comes from its drop table too
                kept.key, kept.fields, kept.mobs = all and not state.early and key or nil, fields, list
                -- the elites that no area holds in numbers (FRV-703)
                kept.routes = elites and FM.FarmRoutes(fields, function(id) return NpcField(id, "rank") == 1 end) or nil
                next_()
            end)
        end
        Sliced(ids, 400, 0.5, 0.6, function(id)
            local minL, maxL, rank = NpcField(id, "minLevel"), NpcField(id, "maxLevel"), NpcField(id, "rank")
            maxL = maxL or minL
            if FM.FarmLevelFits(minL, maxL, lo, hi) and FM.FarmRankListed(rank, elites)
                or FM.FarmEliteDanger(rank, maxL, level) then
                near[#near + 1] = id
            end
        end, function()
            table.sort(near) -- Questie's list has no order, the areas must not change with it
            Sliced(near, 40, 0.6, 0.65, function(id)
                local rank, friendly = NpcField(id, "rank"), NpcField(id, "friendlyToFaction")
                local minL, maxL = NpcField(id, "minLevel"), NpcField(id, "maxLevel")
                local own = mobs[tostring(id)]
                local known = perNpc[id] ~= nil or (own ~= nil and FM.FarmKills(own) >= OWN_COINS_FROM)
                local talks = next(NpcField(id, "questStarts") or {}) ~= nil or next(NpcField(id, "questEnds") or {}) ~= nil
                local farmed = FM.FarmLevelFits(minL, maxL or minL, lo, hi) and FM.FarmRankListed(rank, elites)
                    and FM.FarmAreaMob(friendly, faction, known, talks)
                local danger = FM.FarmEliteDanger(rank, maxL or minL, level) and FM.FarmHostile(friendly, faction)
                    and (friendly ~= nil or known or not talks)
                if not (farmed or danger) then return end
                if farmed then list[#list + 1] = id end
                for areaId, points in pairs(NpcField(id, "spawns") or {}) do
                    local field = type(points) == "table" and Field(areaId)
                    for _, point in ipairs(field and points or {}) do
                        if type(point) == "table" then
                            if farmed then FM.FarmFieldPoint(field, id, point[1], point[2]) end
                            if danger then FM.FarmFieldElite(field, id, point[1], point[2]) end
                        end
                    end
                end
            end, Search)
        end)
    end

    -- other players' counts of the mobs (FRV-699), and the prices of the items they name, read here over the frames and not
    -- all in the step of the mob that asks first; nothing without the AddOn
    local function ReadPlayers(candidates, from, to, next_)
        if not players then return next_() end
        local items, asked = {}, {}
        local function Ask(key)
            if asked[key] then return end
            asked[key] = true
            items[#items + 1] = key
        end
        local mid = (from + to) / 2
        Sliced(candidates, 200, from, mid, function(c)
            local minL, maxL = NpcField(c.id, "minLevel"), NpcField(c.id, "maxLevel")
            if minL and not FM.FarmLevelFits(minL, maxL or minL, lo, hi) then return end -- MobRow has no row for it
            c.players = FM.FarmPlayersMob(c.id)
            local kind = knownSkin[c.id] and TheirPool(knownSkin[c.id])
            for key in pairs(kind and kind.items or {}) do Ask(key) end
            if not c.players then return end
            for _, d in ipairs(c.players.corpse and c.players.corpse.drops or {}) do Ask(d.key) end
            for key in pairs(c.players.skins and c.players.skins.items or {}) do Ask(key) end
        end, function()
            ReadPrices(items, mid, to, next_)
        end)
    end

    -- 3. what the mobs are worth: with Questie's map those of the areas, and of the others only a dungeon's get a row (the
    -- Dungeons checkbox) and an elite with a route (the Elites checkbox, FRV-703); without it each one a row, as before the
    -- areas: the ones with enough drop value or 5 kills of yours, and for a skinner the beasts known for their leather
    -- (FRV-300: Questie rates no drop of a Devilsaur) and those that can be skinned (FRV-838)
    local function ReadMobs(next_)
        local candidates, seen = {}, {}
        local function Add(id)
            if seen[id] then return end
            seen[id] = true
            candidates[#candidates + 1] = { id = id, q = perNpc[id] }
        end
        for _, id in ipairs(mapped and kept.mobs or {}) do Add(id) end
        if dungeons or not mapped then
            for npcId, e in pairs(perNpc) do
                if e.value >= MIN_DROP_VALUE then Add(npcId) end
            end
            for npc, mob in pairs(mobs) do
                local id = tonumber(npc)
                if id and FM.FarmKills(mob) >= OWN_COINS_FROM then Add(id) end -- (whatever its rated drops are worth, FRV-741)
            end
            for id in pairs(knownSkin) do Add(id) end
            -- for a skinner the beasts that can be skinned too, whatever Questie rates their drops (FRV-838): a dungeon's is
            -- worth the skin of its level, and nothing else lists it
            for id in pairs(skinSkill > 0 and beastRated or {}) do
                if not noSkin[id] then Add(id) end
            end
        end
        local from, to = mapped and 0.8 or 0.5, mapped and 0.95 or 1
        local start = players and (from + to) / 2 or from
        ReadPlayers(candidates, from, start, function()
            Sliced(candidates, 120, start, to, function(c)
                local row = MobRow(c)
                if not row then return end
                valued[c.id] = row
                if row.dungeon or row.route or not mapped then rows[#rows + 1] = row end
            end, next_)
        end)
    end

    -- 4. what the areas bring, and their rows
    local function ReadAreas(next_)
        if not mapped then return next_() end
        local areas, plans = {}, {}
        for _, field in ipairs(kept.fields) do
            for _, area in ipairs(field.areas) do areas[#areas + 1] = area end
        end
        -- what your kills there say (FRV-702): the farm log's cells and their subzone names
        local cells = type(farm.cells) == "table" and farm.cells or {}
        local names = type(farm.cellNames) == "table" and farm.cellNames or {}
        local function MobOf(npc) return valued[npc] end
        Sliced(areas, 30, 0.95, 1, function(area)
            local map = area.field.map
            plans[#plans + 1] = FM.FarmAreaPlan(area, MobOf, elites, { cells = cells[map], names = names[map] })
        end, function()
            for _, row in ipairs(FM.FarmAreaRows(plans, MobOf)) do
                row.zone = AreaName(row.zoneId)
                for _, mob in ipairs(row.mobs) do mob.name = mob.name or NpcField(mob.npc, "name") or ("NPC " .. mob.npc) end
                if row.danger then
                    local list, minL, maxL = {}, nil, nil
                    for _, id in ipairs(row.danger.npcs) do
                        local lvl, top = NpcField(id, "minLevel"), NpcField(id, "maxLevel")
                        list[#list + 1] = NpcField(id, "name") or ("NPC " .. id)
                        if lvl then minL, maxL = math_min(minL or lvl, lvl), math_max(maxL or lvl, top or lvl) end
                    end
                    row.danger.names, row.danger.minL, row.danger.maxL = list, minL, maxL
                end
                rows[#rows + 1] = row
            end
            next_()
        end)
    end

    -- 5. beasts with no drops worth a note but skins: from ForeverArtisan's skinning log. Only without Questie's map: with
    -- it a mob counts where it stands, and its rank and its faction are known
    local function SkinRows()
        if mapped or skinSkill <= 0 then return end
        local listed = {}
        for _, row in ipairs(rows) do listed[row.mobName] = true end
        for name, m in pairs(SkinMobs()) do
            local log = skinByMob[name]
            if not listed[name] and m.minL and FM.FarmLevelFits(m.minL, m.maxL, lo, hi) and log and log.n > 0
                and skinSkill >= SkinReq(m.maxL) then
                local ownId = farm.names and farm.names[name]
                local own = ownId and mobs[ownId]
                local kills = own and FM.FarmKills(own) or 0
                local row = { mobName = name, minL = m.minL, maxL = m.maxL, zone = m.zone,
                    uiMap = m.map, x = m.x, y = m.y, parts = {}, items = 0, loot = 0,
                    dropSource = "-", kills = kills }
                RowPace(row)
                local skin, paper = RowSkin(row, ownId, own, name, (m.minL + m.maxL) / 2, row.kph)
                row.coins = (own and kills >= OWN_COINS_FROM) and (own.c or 0) / kills or 0
                if row.coins > 0 then row.coinsSource = "your kills" end
                row.skin = skin
                Finish(row, paper)
                if row.perKill > 0 then
                    row.key = row.skinKey or next(log.items) or "0"
                    rows[#rows + 1] = row
                end
            end
        end
    end

    -- 6. your dungeon runs (FRV-704), from the run log alone: the prices of what they brought, then their rows
    local function ReadRuns(next_)
        local items, asked = {}, {}
        for _, dungeon in pairs(type(myRuns) == "table" and type(myRuns.done) == "table" and myRuns.done or {}) do
            for _, run in ipairs(dungeon.l or {}) do
                for key in pairs(run.d or {}) do
                    if not asked[key] then
                        asked[key] = true
                        items[#items + 1] = key
                    end
                end
            end
        end
        if not items[1] then return next_() end
        ReadPrices(items, 1, 1, next_)
    end

    -- FRV-757: what the pass counted before the client had it (after a login most of Questie's 1,200 rated items and of your
    -- farm log's) is asked for once the rows show: waiting for it first would hold them back by seconds. When an answer
    -- brings a vendor's price over what the item counted at, the tab runs the pass once more (state.late, FM.EnsureFarm).
    -- One the pass waited for itself is not asked for again, but the mobs valued before that wait had it without its price
    -- too. state.unsure: not known yet
    local function LoadLate()
        if not next(unloaded) then return end
        local keys = {}
        for key in pairs(unloaded) do
            if not waited[key] then keys[#keys + 1] = key end
        end
        state.unsure = true
        FM.FarmPlayersLoad(keys, function()
            if state.run ~= run then return end -- a newer pass counted them itself
            for key, counted in pairs(unloaded) do
                if (VendorSell(key) or 0) > counted then
                    state.late = true
                    return
                end
            end
            state.unsure = nil
        end)
    end

    -- 7. the pass is done: its rows and what they were made with
    local function Done()
        -- every area (the Zone filter and By zone look among all of them), every route (FRV-703) and every dungeon you run
        -- (FRV-704), the best 60 of the other rows with a rate and
        -- the best 60 without one by their value per kill (FRV-303: a dungeon's, a herb node's without a pace yet)
        table.sort(rows, FM.FarmGphBefore)
        local list, rated, unrated = {}, 0, 0
        for _, row in ipairs(rows) do
            if row.area or row.route or row.run then
                list[#list + 1] = row
            elseif row.gph ~= nil then
                rated = rated + 1
                if rated <= MAX_ROWS then list[#list + 1] = row end
            else
                unrated = unrated + 1
                if unrated <= MAX_DUNGEON_ROWS then list[#list + 1] = row end
            end
        end
        for i, row in ipairs(list) do row.rank = i end
        state.rows, state.mobs = list, valued
        state.t = r.last and r.last.t
        state.at = now
        state.kph, state.kphOwn = PaceAt(level) -- the footer's: on mobs of your level
        state.eliteKph, state.eliteOwn = PaceAt(level, true)
        state.level = level
        state.lo, state.hi, state.elites, state.dungeons, state.hours = lo, hi, elites, dungeons, hours
        state.nodes, state.herbSkill, state.mineSkill, state.gatherHead = nodes, herbSkill, mineSkill, gatherHead
        state.skinSkill, state.looted, state.players, state.runs = skinSkill, looted, players, runsBooked
        state.busy = false
        state.ended = GetTime and GetTime() or 0
        if FM.RefreshTable then FM.RefreshTable() end
        if onDone then onDone() end
        LoadLate()
        -- Refresh while it ran: once more
        if state.again then FM.ComputeFarm(nil, state.again) end
    end

    local function Steps()
        ReadDrops(function()
            local function Rest()
                ReadMobs(function()
                    ReadAreas(function()
                        SkinRows()
                        -- the herb nodes (FRV-525), from the gather log alone: Questie is not needed for them
                        for _, veins in ipairs({ false, true }) do -- and the ore veins (FRV-538)
                            local okNodes, errNodes = pcall(NodeRows, veins)
                            if not okNodes and geterrorhandler then geterrorhandler()(errNodes) end
                        end
                        ReadRuns(function()
                            local okRuns, errRuns = pcall(RunRows)
                            if not okRuns and geterrorhandler then geterrorhandler()(errRuns) end
                            Done()
                        end)
                    end)
                end)
            end
            if mapped then ReadFields(Rest) else Rest() end
        end)
    end
    local ok, err = pcall(Steps)
    if not ok then
        state.busy = false
        if geterrorhandler then geterrorhandler()(err) end
    end
end

local function PlayerLevel()
    local level = UnitLevel and UnitLevel("player") or 1
    if FM.IsSecret(level) or type(level) ~= "number" then return 1 end
    return level
end

-- How the usual price of an item of a row moved in the 7 days before its pass (FRV-694): "rising" or "falling", the price
-- then and now (before the cut); nil for a steady one, one without both prices and one that sells at a vendor. Read when
-- the tooltip asks (two usual prices an item), then kept with the part
function FM.FarmPartTrend(part)
    if not (part and part.ah and FM.UsualPrice) then return nil end
    local t = part.trend
    if t == nil then
        local at = state.at or FM.Now()
        local item = FM.R().items[part.key]
        local records = item and FM.DetailRecords and FM.DetailRecords(item) or nil
        local before = FM.UsualPrice(part.key, at - TREND_DAYS * 86400, records)
        local usual = before and FM.UsualPrice(part.key, at, records)
        local way = FM.FarmPriceTrend(before, usual)
        t = way and { way, before, usual } or false
        part.trend = t
    end
    if not t then return nil end
    return t[1], t[2], t[3]
end

-- What changed of the data since the rows were made: a newer scan, your level, a new gather (FRV-525), a dungeon run
-- while the Dungeons checkbox lists them (FRV-704), and what you killed, which counts once the rows are 10 minutes old (else every corpse would start a pass); nil: nothing
-- Second: its cause (FM.TIMING_WHY). ticked: only what has its trigger ticked (the tab computes it by itself), false: only
-- what has not (it waits for Refresh; with Auto-refresh off all of it)
local KILLS_EVERY = 600
local function FarmDataMoved(ticked)
    local r = FM.R()
    local function Is(changed, cause) return changed and FM.AutoTrigger(cause) == ticked end
    local data = FM.DataCause()
    if Is(state.t ~= (r.last and r.last.t), data) then return "newer AH data", data end
    if Is(state.level ~= PlayerLevel(), "level") then return "your level changed", "level" end
    if Is(state.gatherHead ~= GatherHead(r), "farm") then return "new gathers logged", "farm" end
    if Is(state.dungeons and state.runs ~= (FM.runsBooked or 0), "farm") then return "a new dungeon run logged", "farm" end
    if Is(state.looted ~= (FM.farmLooted or 0) and FM.Now() - (state.at or 0) >= KILLS_EVERY, "farm") then
        return "new kills logged", "farm"
    end
    return nil
end

-- The Farm tab is shown: computed when it has no rows yet, when they were made too early after a login (Questie still read
-- its data, the client had not loaded an item that counts: FRV-757) unless the trigger of data loaded late is not ticked
-- (FM.LateDataOn), and when the data changed whose trigger is ticked (FRV-673, FRV-950)
function FM.EnsureFarm()
    if state.busy then return end
    local why = not state.rows and "tab"
        or FM.LateDataOn() and (state.late and "late" or state.early and QuestieReady() and "questie")
        or select(2, FarmDataMoved(true))
    if why then FM.ComputeFarm(nil, why) end
end

-- What waits for the next pass (FM.TabWaits): its filters choose which mobs and nodes it works out (the level range,
-- elites, dungeons, nodes: FRV-298, FRV-303, FRV-525) and what a session brings (FRV-599), so a changed one waits, either
-- way, as the setting "Use Forever Drop Tables Data" does (FRV-699), unless the trigger "Filters changed" takes it
-- (FRV-765, FM.FollowTabInputs); the data too while their trigger is not ticked or Auto-refresh off
function FM.FarmWaits()
    if not state.rows or state.busy then return nil end
    local lo, hi, elites, dungeons, nodes, hours = FarmFilters(state.level or 1)
    if state.lo ~= lo or state.hi ~= hi or state.elites ~= elites or state.dungeons ~= dungeons or state.nodes ~= nodes
        or state.hours ~= hours then
        return "filters changed"
    end
    if state.players ~= FM.FarmPlayersOn() then return "settings changed" end
    local moved = FarmDataMoved(false)
    if moved or FM.LateDataOn() then return moved end
    return state.late and "item data that came late" or state.early and QuestieReady() and "Questie has read its data" or nil
end

-- A dungeon's entrance as Questie knows it (FRV-303): the zone's area ID and x, y in percent; nil without one
local function DungeonEntrance(areaId)
    local zoneDB = Questie("ZoneDB")
    if not (areaId and zoneDB and zoneDB.GetDungeonLocation) then return nil end
    local ok, list = pcall(zoneDB.GetDungeonLocation, zoneDB, areaId)
    local first = ok and type(list) == "table" and list[1]
    if type(first) == "table" and type(first[1]) == "number" and type(first[2]) == "number" and type(first[3]) == "number" then
        return first[1], first[2], first[3]
    end
    return nil
end

-- The area ID of one of Questie's dungeons by the name the client gives it (FRV-704); nil for one it does not know
local function DungeonByName(name)
    local zoneDB = Questie("ZoneDB")
    if not (zoneDB and zoneDB.GetDungeons) then return nil end
    local ok, list = pcall(zoneDB.GetDungeons, zoneDB)
    local best
    for areaId in pairs(ok and type(list) == "table" and list or {}) do
        -- of several of one name the one whose entrance it knows
        if type(areaId) == "number" and DungeonName(areaId) == name and (not best or DungeonEntrance(areaId)) then best = areaId end
    end
    return best
end

-- Click on a farm row: a TomTom arrow to the middle of the area (FRV-701: of several spots the nearest one), to the
-- nearest point of a route (FRV-703), to the spot of a herb node, an ore vein or a mob; on a dungeon's mob (FRV-303) or your runs of one (FRV-704) to the dungeon's
-- entrance where Questie knows it, else the dungeon's name in the chat
function FM.FarmWaypoint(row)
    local tomtom = _G.TomTom
    if row and (row.dungeon or row.run) then
        local zone, x, y = DungeonEntrance(row.run and DungeonByName(row.zone) or row.zoneId)
        local map = zone and UiMap(zone)
        if zone and tomtom and tomtom.AddWaypoint and map then
            local ok = pcall(tomtom.AddWaypoint, tomtom, map, x / 100, y / 100,
                { title = (row.zone or "?") .. " entrance", persistent = false })
            if ok then
                FM.Print(string.format("TomTom arrow: the entrance of %s, %s (%.1f, %.1f)", row.zone or "?", AreaName(zone), x, y))
                return
            end
        end
        FM.Print(string.format("%s%s (dungeon)%s", row.run and "" or (row.mobName or "?") .. ": ", row.zone or "?",
            zone and string.format(", its entrance in %s (%.1f, %.1f)", AreaName(zone), x, y) or ""))
        return
    end
    if not (row and (row.zoneId or row.uiMap) and row.x and row.y) then
        FM.Print("No spawn points known for " .. (row and row.mobName or "?") .. ".")
        return
    end
    local map = row.uiMap or UiMap(row.zoneId)
    local x, y, title = row.x, row.y, row.mobName
    if row.centres then
        -- of several spots the one nearest to you while you are in their zone (FM.GatherWhere: tenths of a percent)
        local here, px, py = FM.GatherWhere()
        local w, h = FM.FarmMapYards(map)
        if here ~= map then px, py = nil, nil end
        local spot = FM.FarmNearestSpot(row, px and px / 10, py and py / 10, w, h)
        x, y, title = spot.x, spot.y, spot.place .. ", " .. (row.mainMob or row.mobName)
    end
    if tomtom and tomtom.AddWaypoint and map then
        local ok = pcall(tomtom.AddWaypoint, tomtom, map, x / 100, y / 100, { title = title, persistent = false })
        if ok then
            FM.Print(string.format("TomTom arrow: %s, %s (%.1f, %.1f)", title, row.zone, x, y))
            return
        end
    end
    FM.Print(string.format("%s: %s (%.1f, %.1f)", title, row.zone, x, y))
end
