local addonName, FM = ...

-- Recipe patterns that vendors sell, from QuestieDB (FRV-199): the Learn tab knows a vendor's patterns only once the
-- character opened that vendor (ForeverArtisan_Contacts), so a recipe sold only by vendors not visited yet had no way
-- to learn it; and where the other patterns come from (FRV-535): a mob or a chest drops them, a quest rewards them.
-- QuestieDB, the database Questie installs (Questie supports Forever officially), publishes a read API for other
-- AddOns, GetLibQuestieDB (FRV-906), with a version contract: Item.class / subClass / name / vendors / npcDrops / objectDrops /
-- questRewards, Npc.name / friendlyToFaction / spawns / zoneID, Object.name / spawns / zoneID and Quest.name /
-- zoneOrSort / requiredRaces, one getter per field. Nothing of it is copied into this AddOn; without QuestieDB (or with
-- a contract this code does not know) everything here returns nothing and the Learn tab stays as before.
--   FM.QuestiePatterns()   [profession name][recipe] = { ids = { pattern item IDs }, vendors = { NPC IDs }, spell, name,
--                          drops }: the recipe items (class 9) a vendor sells or something drops, read once per session
--                          in slices; nil while the read runs (it starts with the first call), false without QuestieDB.
--                          recipe: the spell the item teaches by the client's data (FRV-458, FM.PatternSpell: any client
--                          language), else for an item the data does not have the recipe its English name says
--                          (QuestieDB's names are English); name: that English recipe name. drops (FRV-535): where the
--                          pattern comes from besides vendors, { list = up to FM.DROP_SOURCES_SHOWN sources, more = how
--                          many others }, a source { kind = "npc", "object" or "quest", name, zone, mapID, x, y }; nil
--                          for none. A recipe no vendor sells is in the table only with drops
--   FM.DropSources(route)  the sources of a drop route (trade/sources/) as Learn shows them (FRV-799): with other
--                          players' counts (trade/FarmPlayers.lua) the mobs they saw drop it first, else its own
--   FM.QuestieVendor(id)   { npc, mapID, x, y, zone, where, faction = its faction template } of a vendor friendly to your
--                          faction, nil else
--   FM.QuestieSellers(key) the NPC IDs of every vendor it names for an item, of any faction (FRV-650: the nearest
--                          vendor, trade/Places.lua), nil for none
--   FM.QuestieSells(key)   whether such a vendor sells an item at all (FRV-233: the flip rule), per item on request
--   FM.QuestieTrainers(prof) the trainers of a profession (FRV-1321), for the tooltips' "maybe also ..."
--   FM.QuestieWhenRead(fn, alive)  starts the read when it has not run yet; true = it runs, and fn is called once it has
--                          ended, false = nothing to wait for (read, or no QuestieDB). alive, when given, is asked as
--                          FM.NextFrame asks it: a number holds fn, and the read while nobody else waits for it (the
--                          first pass of a session in a fight, FRV-569)
-- The read ends with FM.sources dropped, so the next pass has the new routes without a /reload: the pass that waits for
-- it (FRV-568, trade/calc/), else the session's first one. An error in it ends it as without QuestieDB.

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local string_format = string.format

local CONTRACT = 3     -- the QuestieDB contract this reader was written against (ForeverArtisan reads the same one)
local SLICE = 800      -- items read per frame without the client's clock (else what a frame has time for, FM.RunSliced)
local RECIPE_CLASS = 9 -- the item class of recipes; its subclass is the profession
-- Where a pattern comes from (FRV-535): the sources kept by name per recipe, how many of its source IDs are read for
-- them (a world drop has over 500 mobs: the rest is only counted), and the recipes whose sources are read per frame
FM.DROP_SOURCES_SHOWN = 5
local SOURCES_READ = 30
local SOURCES_SLICE = 20
-- Recipe spells from FM.TRAINER_SPELL_BELOW (100,000) up to this ID are leftovers of another game version in both the
-- client's data and QuestieDB: of their 90 patterns the Auction House never showed one that only drops (0 of 38,
-- measured 2026-12-13 on the maintainer's saved prices; 308 of 366 below and 192 of 291 above), so they get no drops
local LEFTOVER_SPELL_BELOW = 1200000
local PROFESSION_OF = { [1] = "Leatherworking", [2] = "Tailoring", [3] = "Engineering", [4] = "Blacksmithing",
    [5] = "Cooking", [6] = "Alchemy", [7] = "First Aid" }

-- The library, or nil: missing, or a contract outside its supported range. GetLibQuestieDB(contract, our name) gives it
-- (QuestieDB from 1.1.16 on), asked once a session: QuestieDB itself tells the player about a contract it refuses. The
-- global LibQuestieDB is going away and is read only with an older QuestieDB, which has nothing else (FRV-906)
local askedOf, given -- the GetLibQuestieDB that was asked, and what it gave
local function Lib()
    local lib
    local get = _G.GetLibQuestieDB
    if type(get) == "function" then
        if askedOf ~= get then
            local ok, answer = pcall(get, CONTRACT, addonName)
            askedOf, given = get, ok and answer or nil
        end
        lib = given
    else
        lib = _G.LibQuestieDB
        if type(lib) ~= "table" or type(lib.RequireContract) ~= "function" then return nil end
        local ok, good = pcall(lib.RequireContract, CONTRACT)
        if not (ok and good) then return nil end
    end
    if type(lib) ~= "table" or type(lib.Item) ~= "table" or type(lib.Npc) ~= "table" then return nil end
    return lib
end

-- One field of an entity, nil when the getter is missing or fails
local function Field(entity, name, id)
    local getter = entity and entity[name]
    if type(getter) ~= "function" then return nil end
    local ok, value = pcall(getter, id)
    if not ok then return nil end
    return value
end

local patterns -- the finished read; false: no QuestieDB
local reading = false
local waiting = {} -- what runs once the read has ended, each { fn, alive } (FM.QuestieWhenRead)

-- The first ID of a list field, nil for none
local function First(ids)
    return type(ids) == "table" and ids[1] or nil
end

-- The IDs of a list field added to a list without doubles. Only a recipe with several pattern items has any to look
-- for: the first item's list is taken as it is
local function AddIds(list, ids)
    if not First(ids) then return end
    local known = {}
    for _, id in ipairs(list) do known[id] = true end
    for _, id in ipairs(ids) do
        if type(id) == "number" and not known[id] then
            known[id] = true
            list[#list + 1] = id
        end
    end
end

-- Whether a recipe's spell can have a drop route (FRV-535): the client's data knows it and it is no leftover
local function DropSpell(spell)
    return type(spell) == "number" and (spell < FM.TRAINER_SPELL_BELOW or spell >= LEFTOVER_SPELL_BELOW)
end

-- After the read: the sources are built again with the new patterns, by the pass that waited for them or the session's
-- first one, which never starts without them. So a read nobody waited for (an item tooltip started it before the
-- marketplace was opened) is no change of the data: it must not cost the plan kept over a /reload (FRV-673)
local function ReadDone(result)
    patterns, reading = result, false
    if FM.ForgetSources then FM.ForgetSources() end
    local list = waiting
    waiting = {}
    for _, w in ipairs(list) do FM.NextFrame(w.fn, nil, w.alive) end
end

-- fn as a part of the read: an error in it ends the read, so nobody waits for one that stopped
local function Part(fn)
    return function(...)
        if not reading then return end
        local ok, err = pcall(fn, ...)
        if ok then return end
        if geterrorhandler then geterrorhandler()(err) end
        ReadDone(false)
    end
end

-- Whether the read goes on, as FM.NextFrame asks: held (a number) while everything that waits for it is
local function GoesOn()
    if not reading then return false end
    local held
    for _, w in ipairs(waiting) do
        held = w.alive and w.alive()
        if type(held) ~= "number" then return true end
    end
    return held or true
end

-- The read's lists, in slices of what each frame has time for (FRV-567), until it ends
local function InSlices(list, perFrame, fn, onDone)
    FM.RunSliced(list, perFrame, Part(fn), Part(onDone), nil, GoesOn)
end

local function StartRead(lib)
    local okIds, ids = pcall(lib.Item.GetAllIds)
    if not (okIds and type(ids) == "table") then
        patterns = false
        return
    end
    reading = true
    local out = {}
    local dropped = {} -- the recipes with something that drops their pattern

    local function ReadItem(id)
        if Field(lib.Item, "class", id) == RECIPE_CLASS then
            local vendors = Field(lib.Item, "vendors", id)
            -- the profession by the client's data of the pattern (a Mining Blueprint is a "Book", subclass 0:
            -- FRV-537), else by its subclass
            local packed = FM.PATTERN_SKILL and FM.PATTERN_SKILL[id]
            local prof = (type(packed) == "number" and FM.PATTERN_SKILL_LINES
                and FM.PATTERN_SKILL_LINES[math.floor(packed / 1000)])
                or PROFESSION_OF[Field(lib.Item, "subClass", id) or -1]
            local spell = FM.PatternSpell and FM.PatternSpell(id) or nil
            local name = Field(lib.Item, "name", id)
            local english = type(name) == "string" and FM.RecipeNameOf and FM.RecipeNameOf(name) or nil
            local recipe = spell or english
            -- what drops or rewards it (FRV-535), for a recipe the client's data knows
            local npcs, objects, quests
            if DropSpell(spell) then
                npcs = Field(lib.Item, "npcDrops", id)
                objects = Field(lib.Item, "objectDrops", id)
                quests = Field(lib.Item, "questRewards", id)
            end
            local sold = type(vendors) == "table" and vendors[1]
            local drops = First(npcs) or First(objects) or First(quests)
            if prof and (sold or drops) and recipe then
                -- one recipe can have several pattern items (an ID of another game version teaching it); name: the
                -- English recipe name, for a spell the client does not name
                local byRecipe = out[prof] or {}
                out[prof] = byRecipe
                local e = byRecipe[recipe] or { ids = {}, vendors = {}, spell = spell, name = english }
                byRecipe[recipe] = e
                e.ids[#e.ids + 1] = id
                AddIds(e.vendors, vendors)
                if drops then
                    if not e.npcs then
                        e.npcs, e.objects, e.quests = {}, {}, {}
                        dropped[#dropped + 1] = e
                    end
                    AddIds(e.npcs, npcs)
                    AddIds(e.objects, objects)
                    AddIds(e.quests, quests)
                end
            end
        end
    end

    -- a recipe no vendor sells and whose sources are none of this game's is no entry
    local function Finish()
        for _, byRecipe in pairs(out) do
            for recipe, e in pairs(byRecipe) do
                if not e.vendors[1] and not e.drops then byRecipe[recipe] = nil end
            end
        end
        ReadDone(out)
    end

    InSlices(ids, SLICE, ReadItem, function()
        -- the library keeps every row it decoded: let the read's rows go again, as ForeverArtisan does after its own
        if type(lib.InvalidateCache) == "function" then pcall(lib.InvalidateCache, "Item") end
        -- the sources of the dropped patterns by name, after the items are read
        InSlices(dropped, SOURCES_SLICE, function(e)
            e.drops = FM.QuestieSources(e.npcs, e.objects, e.quests)
            e.npcs, e.objects, e.quests = nil, nil, nil
        end, Finish)
    end)
end

function FM.QuestiePatterns()
    if patterns ~= nil then return patterns end
    if reading then return nil end
    local lib = Lib()
    if not lib then
        -- QuestieDB loads before ForeverFreeMarket when it is installed (Questie needs it); nothing now = nothing later
        patterns = false
        return false
    end
    StartRead(lib)
    return patterns -- the read may have finished at once (a small database)
end

function FM.QuestieWhenRead(fn, alive)
    if patterns ~= nil then return false end
    local list = waiting
    local n = #list + 1
    list[n] = { fn = fn, alive = alive }
    FM.QuestiePatterns()
    -- it runs, or ended within the call (a small database): fn runs in the next frame then
    if reading or waiting ~= list then return true end
    list[n] = nil
    return false
end

---------------------------------------------------------------- vendors

-- Questie's own zone table, nil without Questie
local function ZoneDB()
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
    local ok, zoneDB = pcall(loader.ImportModule, loader, "ZoneDB")
    return ok and type(zoneDB) == "table" and zoneDB or nil
end

-- A QuestieDB area ID to the game's map ID (as the Farm tab reads it)
local function UiMap(areaId)
    local zoneDB = ZoneDB()
    if not (zoneDB and zoneDB.GetUiMapIdByAreaId) then return nil end
    local okMap, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, areaId)
    return okMap and type(map) == "number" and map > 0 and map or nil
end

-- The name of a map (or of an area without one)
local function ZoneName(map, areaId)
    if map and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, map)
        if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then return info.name end
    end
    if C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, areaId)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return nil
end

-- Your faction's letter in QuestieDB's friendlyToFaction ("A", "H"); nil while the game does not say
local function MyFaction()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if FM.IsSecret(faction) then return nil end
    return (faction == "Alliance" and "A") or (faction == "Horde" and "H") or nil
end

-- Whether an NPC is friendly to your faction; nil when QuestieDB does not say (FRV-898)
function FM.QuestieFriendly(npcId)
    local lib, mine = Lib(), MyFaction()
    local friendly = lib and mine and npcId and Field(lib.Npc, "friendlyToFaction", npcId)
    if type(friendly) ~= "string" then return nil end
    return friendly:find(mine, 1, true) ~= nil
end

local vendorCache = {}

function FM.QuestieVendor(npcId)
    local cached = vendorCache[npcId]
    if cached ~= nil then return cached or nil end
    local lib = Lib()
    if not lib then return nil end
    local name = Field(lib.Npc, "name", npcId)
    local friendly = Field(lib.Npc, "friendlyToFaction", npcId)
    local mine = MyFaction()
    -- a vendor hostile to both factions sells nothing; one of the other faction is none of yours
    if type(name) ~= "string" or type(friendly) ~= "string" or not mine or not friendly:find(mine, 1, true) then
        vendorCache[npcId] = false
        return nil
    end
    local out = { npc = name, faction = Field(lib.Npc, "factionID", npcId) }
    local spawns = Field(lib.Npc, "spawns", npcId)
    for areaId, points in pairs(type(spawns) == "table" and spawns or {}) do
        local p = type(points) == "table" and points[1]
        -- a spot on a map (an instance's spawns have none: -1)
        if type(areaId) == "number" and type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 then
            out.mapID = UiMap(areaId)
            out.zone = ZoneName(out.mapID, areaId)
            if out.mapID then out.x, out.y = p[1], p[2] end
            break
        end
    end
    -- as ForeverArtisan_Contacts' places read: "Name, Zone (30.6, 42.7)"
    out.where = name .. ", " .. (out.zone or "?") .. (out.x and string_format(" (%.1f, %.1f)", out.x, out.y) or "")
    vendorCache[npcId] = out
    return out
end

---------------------------------------------------------------- where a pattern drops (FRV-535)

-- The name of an area: its map's or the client's, else the one Questie knows a dungeon by (an instance's area the
-- client does not name); nil when none has one
local function AreaName(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    local map = UiMap(areaId)
    local name = ZoneName(map, areaId)
    if name then return name, map end
    local zoneDB = ZoneDB()
    if not (zoneDB and zoneDB.GetLocalizedDungeonName) then return nil, map end
    local ok, dungeon = pcall(zoneDB.GetLocalizedDungeonName, zoneDB, areaId)
    return ok and type(dungeon) == "string" and dungeon ~= "" and dungeon or nil, map
end

-- The race mask of the other faction's quests (a quest only it can do gives you nothing); nil while not known
local function OtherFactionRaces(lib)
    local mine = MyFaction()
    local masks = type(lib.Enum) == "table" and lib.Enum.factionRaceMasks
    if not mine or type(masks) ~= "table" then return nil end
    return masks[mine == "A" and "Horde" or "Alliance"]
end

-- Whether an area is a dungeon by Questie's zone table (false without it)
local function IsDungeonArea(areaId)
    local zoneDB = ZoneDB()
    if not (zoneDB and zoneDB.IsDungeonZone) then return false end
    local ok, yes = pcall(zoneDB.IsDungeonZone, areaId)
    return ok and yes == true
end

-- One source of a pattern, { kind, name, zone, mapID, x, y }; false for one this game does not have: a mob or an
-- object without a spawn (QuestieDB keeps other game versions' without one), a quest of the other faction. zone: the
-- area with the most of its spawns (the lower ID on a tie); mapID, x and y only with a spot on a map (an instance's
-- spawns have none: -1). A mob's also has points = its spawns in that area and dungeon = all of them are in dungeons
local sourceCache = {}

local function Source(lib, kind, id)
    local cacheKey = kind .. id
    local cached = sourceCache[cacheKey]
    if cached ~= nil then return cached end
    sourceCache[cacheKey] = false
    local entity = (kind == "npc" and lib.Npc) or (kind == "object" and lib.Object) or lib.Quest
    local name = Field(entity, "name", id)
    if type(name) ~= "string" or name == "" then return false end
    local out = { kind = kind, name = name }
    if kind == "quest" then
        local races = Field(entity, "requiredRaces", id)
        if races ~= nil and races == OtherFactionRaces(lib) then return false end
        out.zone = AreaName(Field(entity, "zoneOrSort", id))
    else
        local spawns = Field(entity, "spawns", id)
        local area, points
        for areaId, list in pairs(type(spawns) == "table" and spawns or {}) do
            if type(areaId) == "number" and type(list) == "table" and list[1]
                and (not points or #list > #points or (#list == #points and areaId < area)) then
                area, points = areaId, list
            end
        end
        if not points then return false end
        if kind == "npc" then
            out.points = #points
            out.dungeon = FM.FarmDungeonMob and FM.FarmDungeonMob(spawns, IsDungeonArea, 0) or nil
        end
        local map
        out.zone, map = AreaName(area)
        if not out.zone then out.zone = AreaName(Field(entity, "zoneID", id)) end
        local p = points[1]
        if map and type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 then
            out.mapID, out.x, out.y = map, p[1], p[2]
        end
    end
    sourceCache[cacheKey] = out
    return out
end

-- Where a pattern comes from, by the IDs of the mobs, objects and quests QuestieDB names: { list, more } as
-- FM.QuestiePatterns describes it, the mobs first, then the objects, then the quests; nil when none is one of this
-- game's. Sources of one name in one zone (three Battered Chests) are one. Up to SOURCES_READ of each kind are read,
-- the others of a world drop only counted; quest = true when a quest is among them, also one only counted (FRV-1282)
function FM.QuestieSources(npcs, objects, quests)
    local lib = Lib()
    if not lib then return nil end
    local list, seen, more, quest = {}, {}, 0, nil
    for _, of in ipairs({ { "npc", npcs }, { "object", objects }, { "quest", quests } }) do
        local kind, ids = of[1], of[2] or {}
        for i, id in ipairs(ids) do
            if i > SOURCES_READ then
                more = more + #ids - SOURCES_READ
                break
            end
            local source = Source(lib, kind, id)
            local sourceKey = source and (kind .. source.name .. "|" .. (source.zone or ""))
            if source and kind == "quest" then quest = true end
            if source and not seen[sourceKey] then
                seen[sourceKey] = true
                if #list < FM.DROP_SOURCES_SHOWN then list[#list + 1] = source else more = more + 1 end
            end
        end
    end
    if not list[1] then return nil end
    return { list = list, more = more, quest = quest }
end

---------------------------------------------------------------- ... and how likely (FRV-799)

-- Whether a map is a dungeon's (C_Map.GetMapInfo's mapType), for a mob Questie knows no spawn of
local function IsDungeonMap(map)
    if not (map and C_Map and C_Map.GetMapInfo) then return nil end
    local enum = _G.Enum and _G.Enum.UIMapType
    local ok, info = pcall(C_Map.GetMapInfo, map)
    return ok and type(info) == "table" and info.mapType == (enum and enum.Dungeon or 4) or nil
end

-- A mob other players' counts name (an entry of FM.FarmPlayersItem) as a source: where QuestieDB says it stands, else
-- the map they killed it on. players = true, npc = its ID, corpses and chance (nil: too few to say) are theirs
local function CountedSource(lib, counted)
    local out = { kind = "npc" }
    local known = Source(lib, "npc", counted.npc)
    if known then
        for field, value in pairs(known) do out[field] = value end
    else
        local name = Field(lib.Npc, "name", counted.npc)
        out.name = type(name) == "string" and name ~= "" and name or counted.name or ("NPC " .. counted.npc)
        out.zone = counted.map and ZoneName(counted.map, 0) or nil
        out.dungeon = IsDungeonMap(counted.map)
    end
    out.players, out.npc, out.corpses, out.chance = true, counted.npc, counted.corpses, counted.chance
    return out
end

local function SourceKey(source) return source.kind .. source.name .. "|" .. (source.zone or "") end

-- What other players' counts say about a recipe's pattern items together, the likeliest mob first; nil while they are not
-- read yet, empty when nobody saw one drop
local function CountedMobs(patternIds)
    local out = {}
    for _, id in ipairs(patternIds) do
        local mobs = FM.FarmPlayersItem(id)
        if not mobs then return nil end
        for _, counted in ipairs(mobs) do out[#out + 1] = counted end
    end
    -- (one item's are sorted already)
    if patternIds[2] then
        table.sort(out, function(a, b)
            if a.chance ~= b.chance then return (a.chance or 0) > (b.chance or 0) end
            if a.drops ~= b.drops then return a.drops > b.drops end
            return a.npc < b.npc
        end)
    end
    return out
end

-- The sources of a drop route as Learn shows them (FRV-799), { list, more } as FM.QuestieSources gives them. With other
-- players' counts the mobs they saw drop the pattern come first, the best chance on top, also one QuestieDB does not name
-- (of the 288 patterns it names one mob for, that mob had 20 to 99 looted corpses and never dropped it for 60), then
-- QuestieDB's in their order; still up to FM.DROP_SOURCES_SHOWN and how many more. Without them the route's own table.
-- Read when a row is drawn and kept for the session, never on the route: Picks and the saved plan know nothing of it
local shownSources = setmetatable({}, { __mode = "k" })

function FM.DropSources(route)
    local own = route.sources
    if not (own and route.patterns and FM.FarmPlayersOn and FM.FarmPlayersOn()) then return own end
    local kept = shownSources[route]
    if kept then return kept end
    local lib = Lib()
    local counted = lib and CountedMobs(route.patterns)
    if not counted then return own end
    if not counted[1] then
        shownSources[route] = own
        return own
    end
    local list, seen, more = {}, {}, own.more or 0
    local function Add(source)
        local key = SourceKey(source)
        if seen[key] then return false end
        seen[key] = true
        if #list < FM.DROP_SOURCES_SHOWN then list[#list + 1] = source else more = more + 1 end
        return true
    end
    -- the place of each mob in QuestieDB's list: one it names beyond its first five is counted in its "more" already
    local place, npcs, listed = {}, {}, {}
    for _, id in ipairs(route.patterns) do AddIds(npcs, Field(lib.Item, "npcDrops", id)) end
    for i, npcId in ipairs(npcs) do place[npcId] = i end
    for _, source in ipairs(own.list) do listed[SourceKey(source)] = true end
    for _, mob in ipairs(counted) do
        local source, at = CountedSource(lib, mob), place[mob.npc]
        if Add(source) and at and not listed[SourceKey(source)] and (at > SOURCES_READ or Source(lib, "npc", mob.npc)) then
            more = math.max(0, more - 1)
        end
    end
    for _, source in ipairs(own.list) do Add(source) end
    kept = { list = list, more = more }
    shownSources[route] = kept
    return kept
end

-- Where an item drops, for the tooltip of a row of Items (FRV-800), by other players' counts: { list = up to ITEM_DROPS_SHOWN
-- mobs { name, zone (nil: not known), chance (per kill), corpses (looted ones) }, the best chance first, more = how many
-- others have a chance, widely = how many mobs dropped it when that is over WIDELY_OVER (more is 0 then) }. Only mobs with
-- a chance (FM.FarmPlayersItem: 20 looted corpses, 3 drops) are listed or counted in more; mobs of one name in one zone are
-- one, at their best chance. nil without such a mob, without the AddOn, with its setting off and while the counts are read.
-- Names and zones as Learn's (CountedSource); without QuestieDB, or where it knows no zone, the counts' own
local ITEM_DROPS_SHOWN = 3
local WIDELY_OVER = 20

function FM.ItemDrops(key)
    local counted = FM.FarmPlayersItem and FM.FarmPlayersItem(key)
    if not (counted and counted[1] and counted[1].chance) then return nil end
    local lib = Lib()
    local out, seen = { list = {}, more = 0, widely = #counted > WIDELY_OVER and #counted or nil }, {}
    for _, mob in ipairs(counted) do
        -- those without a chance come last; of a world drop's hundreds of mobs only the shown ones are looked up
        if not mob.chance or (out.widely and #out.list == ITEM_DROPS_SHOWN) then break end
        local source = lib and CountedSource(lib, mob) or { kind = "npc", name = mob.name or ("NPC " .. mob.npc) }
        local entry = { kind = "npc", name = source.name, zone = source.zone or (mob.map and ZoneName(mob.map, 0)) or nil,
            chance = mob.chance, corpses = mob.corpses }
        local sourceKey = SourceKey(entry)
        if not seen[sourceKey] then
            seen[sourceKey] = true
            if #out.list < ITEM_DROPS_SHOWN then out.list[#out.list + 1] = entry else out.more = out.more + 1 end
        end
    end
    return out
end

-- Where Track leads for a drop route: the first mob or object Learn shows when its spot is known, else the route's own
-- first one (a dungeon's mob has no spot on a map)
function FM.DropSpot(route)
    local sources = FM.DropSources(route)
    local first = sources and sources ~= route.sources and sources.list[1]
    if not (first and first.mapID and first.x and first.y) then return route end
    return { kind = "drop", npc = first.name, mapID = first.mapID, x = first.x, y = first.y, zone = first.zone }
end

-- The vendors QuestieDB names for an item, whoever they serve: the library's own list (read only), nil for none
function FM.QuestieSellers(key)
    local lib = Lib()
    local id = FM.ItemIDFromKey(key)
    local vendors = lib and id and Field(lib.Item, "vendors", id)
    return type(vendors) == "table" and vendors or nil
end

-- Whether QuestieDB names a vendor friendly to your faction for an item (FRV-233: such an item is no AH flip, also
-- while nobody opened that vendor). One row of the library per item asked, kept per session; false without QuestieDB,
-- and not kept while the game does not say your faction yet
local sellsCache = {}

function FM.QuestieSells(key)
    local cached = sellsCache[key]
    if cached ~= nil then return cached end
    if not (Lib() and FM.ItemIDFromKey(key)) then return false end
    if not MyFaction() then return false end
    local sells = false
    for _, npc in ipairs(FM.QuestieSellers(key) or {}) do
        if type(npc) == "number" and FM.QuestieVendor(npc) then
            sells = true
            break
        end
    end
    sellsCache[key] = sells
    return sells
end

---------------------------------------------------------------- trainers (FRV-1321)
-- QuestieDB names an NPC's title ("Expert Tailor", "First Aid Trainer") and whether it trains, which tells a trainer's
-- profession and often its rank; what it teaches it does not know. Read once per session in slices, at the first question
local TRAINS = 16            -- the bit of a trainer in npcFlags
local TRAINERS_SLICE = 1500  -- NPCs read per frame without the client's clock
local TRAINER_WORDS = { Alchemy = { "alchem" }, Blacksmithing = { "blacksmith" }, Enchanting = { "enchant" },
    Engineering = { "engineer" }, ["First Aid"] = { "first aid", "medic", "physician" }, Leatherworking = { "leatherwork" },
    Mining = { "miner", "mining" }, Tailoring = { "tailor" }, Cooking = { "cook", "chef" } }
-- The highest skill of the recipes a trainer of a rank teaches: on Forever a Journeyman's go to 70, an Expert's to 150, an
-- Artisan's to 215 (the lists of 50 trainers the maintainer opened, 2027-01-01). A title without a rank teaches maybe all
local TRAINER_RANKS = { { "apprentice", 75 }, { "junior", 75 }, { "journeyman", 75 }, { "expert", 150 }, { "artisan", 225 } }
-- One that teaches a specialization's recipes only
local SPECIALIST = { "dragonscale", "elemental", "tribal", "shadoweave", "gnom", "goblin", "armorsmith", "weaponsmith" }

local trainers          -- [profession] = { { id, most = the highest skill it teaches (nil: not known) }, ... }; false: none
local readingTrainers = false

local function Has(text, words)
    for _, word in ipairs(words) do
        if text:find(word, 1, true) then return true end
    end
    return false
end

function FM.QuestieTrainers(profName)
    if trainers then return trainers[profName] end
    if trainers == false or readingTrainers then return nil end
    local lib = Lib()
    local ok, ids = false, nil
    if lib and type(lib.Npc.GetAllIds) == "function" then ok, ids = pcall(lib.Npc.GetAllIds) end
    if not ok or type(ids) ~= "table" then
        trainers = false
        return nil
    end
    readingTrainers = true
    local out = {}
    for name in pairs(TRAINER_WORDS) do out[name] = {} end
    FM.RunSliced(ids, TRAINERS_SLICE, function(id)
        local flags = Field(lib.Npc, "npcFlags", id)
        if type(flags) ~= "number" or flags % (2 * TRAINS) < TRAINS then return end
        local title = Field(lib.Npc, "subName", id)
        title = type(title) == "string" and title:lower() or ""
        if Has(title, SPECIALIST) then return end
        for name, words in pairs(TRAINER_WORDS) do
            if Has(title, words) then
                local t = { id = id }
                for _, rank in ipairs(TRAINER_RANKS) do
                    if title:find(rank[1], 1, true) then t.most = rank[2] end
                end
                table.insert(out[name], t)
            end
        end
    end, function()
        if type(lib.InvalidateCache) == "function" then pcall(lib.InvalidateCache, "Npc") end
        trainers, readingTrainers = out, false
    end)
    return trainers and trainers[profName] or nil -- (a small database is read at once)
end

-- For the tests: forget the read, the vendors and the sources (a new QuestieDB stub)
function FM.QuestieReset()
    patterns, reading = nil, false
    trainers, readingTrainers = nil, false
    for k in pairs(sourceCache) do sourceCache[k] = nil end
    for k in pairs(vendorCache) do vendorCache[k] = nil end
    for k in pairs(sellsCache) do sellsCache[k] = nil end
    for k in pairs(shownSources) do shownSources[k] = nil end
end
