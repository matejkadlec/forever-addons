local _, FM = ...

-- Where vendors are and where your characters are (FRV-99, FRV-622). A vendor offer's map (ForeverArtisan's contacts:
-- mapID, else its zone's name) sits in the game's map hierarchy (C_Map.GetMapInfo: mapType, parentMapID): its chain runs
-- from its map up to its continent. A zone is a map right under its continent; maps inside it (a city in a zone) are
-- under it. The logged-in character's own map (C_Map.GetBestMapForUnit, up to the zone level) is read again on every
-- zone change and saved with it (R.charInfo[key].map, scan/Characters.lua), for the order of the characters that can
-- make a pick (trade/Crafters.lua). Until 1.163 the Flip and Picks tabs had a Continent and a Zone dropdown here.

local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber

-- Enum.UIMapType: Continent 2, Zone 3; Dungeon 4, Micro 5, Orphan 6 lie inside a zone
local function MapType(name, fallback)
    local enum = _G.Enum and _G.Enum.UIMapType
    return enum and type(enum[name]) == "number" and enum[name] or fallback
end

-- C_Map.GetMapInfo of a map, cached for the session (the hierarchy never changes while playing): { name, mapType,
-- parent } or false
local infoCache = {}
local function MapInfo(mapID)
    mapID = tonumber(mapID)
    if not mapID or mapID <= 0 then return false end
    local cached = infoCache[mapID]
    if cached ~= nil then return cached end
    local api = _G.C_Map and _G.C_Map.GetMapInfo
    local info = false
    if api then
        local ok, data = pcall(api, mapID)
        if ok and type(data) == "table" and type(data.name) == "string" and not FM.IsSecret(data.name)
            and type(data.mapType) == "number" and not FM.IsSecret(data.mapType) then
            local parent = data.parentMapID
            if type(parent) ~= "number" or FM.IsSecret(parent) then parent = 0 end
            info = { id = mapID, name = data.name, mapType = data.mapType, parent = parent }
        end
    end
    infoCache[mapID] = info
    return info
end

-- The name of a map ("Darnassus"), or nil
function FM.MapName(mapID)
    local info = MapInfo(mapID)
    return info and info.name or nil
end

-- A map's chain up to its continent: { map, its parent, ..., the continent }, or nil when no continent is above it
local chainCache = {}
local function Chain(mapID)
    mapID = tonumber(mapID)
    if not mapID then return nil end
    local cached = chainCache[mapID]
    if cached ~= nil then return cached or nil end
    local continentType = MapType("Continent", 2)
    local chain, id = {}, mapID
    for _ = 1, 12 do
        local info = MapInfo(id)
        if not info then break end
        chain[#chain + 1] = id
        if info.mapType == continentType then
            chainCache[mapID] = chain
            return chain
        end
        if info.parent <= 0 then break end
        id = info.parent
    end
    chainCache[mapID] = false
    return nil
end
FM.MapChain = Chain

-- Map IDs by name: every map under the continents vendors are on (C_Map.GetMapChildrenInfo, all descendants), for an
-- offer that has only its zone's name. Built once a session, again when a new continent shows up
local byName, indexed = {}, {}
local function IndexContinent(continent)
    if indexed[continent] then return end
    indexed[continent] = true
    local info = MapInfo(continent)
    if info then byName[info.name] = byName[info.name] or continent end
    local api = _G.C_Map and _G.C_Map.GetMapChildrenInfo
    if not api then return end
    local ok, children = pcall(api, continent, nil, true)
    if not (ok and type(children) == "table") then return end
    for _, child in ipairs(children) do
        local id, name = type(child) == "table" and child.mapID, type(child) == "table" and child.name
        if type(id) == "number" and type(name) == "string" and not FM.IsSecret(id) and not FM.IsSecret(name) then
            byName[name] = byName[name] or id
        end
    end
end

-- Learns the continents of these offers, so a zone name alone finds its map (FM.OfferMap)
local function IndexOffers(offers)
    for _, offer in ipairs(offers) do
        local chain = Chain(offer.mapID)
        if chain then IndexContinent(chain[#chain]) end
    end
end

-- The continents of every vendor offer (FM.sources, trade/Sources.lua), learned once per build of the sources, so a
-- name lookup works from the first plan of a session on
local indexedSources = nil
local function IndexSources()
    local sources = FM.sources
    if not sources or sources == indexedSources or type(sources.vendors) ~= "table" then return end
    indexedSources = sources
    for _, v in pairs(sources.vendors) do
        if type(v) == "table" and type(v.offers) == "table" then IndexOffers(v.offers) end
    end
end

-- The map of a vendor offer: its mapID, else the map named like its zone (on a continent other vendors are on);
-- nil = no place known
function FM.OfferMap(offer)
    if type(offer) ~= "table" then return nil end
    local id = tonumber(offer.mapID)
    if id and Chain(id) then return id end
    local zone = offer.zone
    if type(zone) ~= "string" or zone == "" then return nil end
    if byName[zone] == nil then IndexSources() end
    return byName[zone]
end

---------------------------------------------------------------- where you are

-- The map you are in now at the zone level or below it (a cave or an inn's own map counts as its zone), or nil
local function PlayerMapNow()
    local api = _G.C_Map and _G.C_Map.GetBestMapForUnit
    if not api then return nil end
    local ok, id = pcall(api, "player")
    if not ok or type(id) ~= "number" or FM.IsSecret(id) then return nil end
    local zoneType = MapType("Zone", 3)
    for _ = 1, 12 do
        local info = MapInfo(id)
        if not info then return nil end
        if info.mapType <= zoneType then return info.mapType == zoneType and id or nil end
        if info.parent <= 0 then return nil end
        id = info.parent
    end
    return nil
end

local playerMap = false -- not read yet
function FM.PlayerZoneMap()
    if playerMap == false then playerMap = PlayerMapNow() end
    return playerMap
end

-- A zone change: where the logged-in character is, kept with it (scan/Characters.lua). The Picks plan stays as it was
-- made (FRV-63)
local function Moved()
    local before = playerMap
    playerMap = PlayerMapNow()
    if playerMap and playerMap ~= before and FM.CharacterMoved then FM.CharacterMoved(playerMap) end
end
FM.PlaceMoved = Moved
FM.On("ZONE_CHANGED_NEW_AREA", Moved)
FM.On("ZONE_CHANGED", Moved)
FM.On("ZONE_CHANGED_INDOORS", Moved)
FM.On("PLAYER_ENTERING_WORLD", Moved)

-- A fresh session's caches (the tests change the map hierarchy between cases)
function FM.PlacesReset()
    infoCache, chainCache, byName, indexed, playerMap, indexedSources = {}, {}, {}, {}, false, nil
end
