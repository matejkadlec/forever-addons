-- ForeverFreeMarket trade/Places.lua: where vendors and your characters are on the game's map (FRV-99, FRV-622).
-- Rule: a vendor offer's map (its mapID, else the map named like its zone on a continent other vendors are on) sits in the
-- game's map hierarchy (C_Map.GetMapInfo: mapType, parentMapID) up to its continent (mapType 2). Where you are is the map
-- you are in, taken up to the zone level (a micro map inside a zone counts as that zone); it is saved with the character
-- (R.charInfo[key].map) when it changes, for the order of the characters that can make a pick (crafters_test.lua).

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "trade/Places.lua" }

-- The maps of these tests, as the client's map hierarchy has them (mapType 2 continent, 3 zone, 4 dungeon, 5 micro)
local MAPS = {
    [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
    [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
    [947] = { name = "Azeroth", mapType = 1, parentMapID = 946 },
    [1438] = { name = "Teldrassil", mapType = 3, parentMapID = 1414 },
    [1457] = { name = "Darnassus", mapType = 3, parentMapID = 1438 },
    [1439] = { name = "Darkshore", mapType = 3, parentMapID = 1414 },
    [1429] = { name = "Elwynn Forest", mapType = 3, parentMapID = 1415 },
    [1453] = { name = "Stormwind City", mapType = 3, parentMapID = 1429 },
    [2257] = { name = "Deeprun Tram", mapType = 4, parentMapID = 1453 },
    [9001] = { name = "Lion's Pride Inn", mapType = 5, parentMapID = 1429 },
}

local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.UnitGUID = function() return "Player-1-0000000A" end
    FM.InitializeSavedData()
    FM.R().charInfo[FM.PlayerName()] = { guid = "Player-1-0000000A" }
    env.maps = MAPS
    FM.PlacesReset()
    return FM, env
end

local DARNASSUS = { npc = "Darnassus vendor", mapID = 1457, zone = "Darnassus" }
local STORMWIND = { npc = "Stormwind vendor", mapID = 1453, zone = "Stormwind City" }
local TRAM = { npc = "Tram vendor", zone = "Deeprun Tram" } -- only its zone's name
local NOWHERE = { npc = "Lost vendor" }

H.test("places: a map's chain runs up to its continent", function()
    local FM = Setup()
    H.same(FM.MapChain(1457), { 1457, 1438, 1414 }, "Darnassus, Teldrassil, Kalimdor")
    H.same(FM.MapChain(2257), { 2257, 1453, 1429, 1415 }, "the Deeprun Tram up to the Eastern Kingdoms")
    H.eq(FM.MapChain(947), nil, "the world: on no continent")
end)

H.test("places: a vendor's map is its mapID, else the one named like its zone, else not known", function()
    local FM = Setup()
    FM.sources = { vendors = { ["600"] = { offers = { STORMWIND, TRAM } } } }
    H.eq(FM.OfferMap(DARNASSUS), 1457, "its mapID")
    H.eq(FM.OfferMap(TRAM), 2257, "Deeprun Tram's map by its name")
    H.eq(FM.OfferMap(NOWHERE), nil, "no place")
end)

H.test("places: the zone you are in, a micro map inside it counts as the zone; a move is saved with the character", function()
    local FM, env = Setup()
    env.playerMap = 9001 -- Lion's Pride Inn, a micro map in Elwynn Forest
    H.eq(FM.PlayerZoneMap(), 1429, "Elwynn Forest")
    env.playerMap = 1457
    FM.PlaceMoved()
    H.eq(FM.PlayerZoneMap(), 1457, "a zone change follows you")
    H.eq(FM.R().charInfo[FM.PlayerName()].map, 1457, "saved with the character")
    -- where you are is not known (an instance without a map): the last one known stays saved
    env.playerMap = nil
    FM.PlaceMoved()
    H.eq(FM.PlayerZoneMap(), nil, "not known now")
    H.eq(FM.R().charInfo[FM.PlayerName()].map, 1457, "the last known one stays")
end)
