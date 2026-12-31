local _, FM = ...

-- Where vendors are and where your characters are (FRV-99, FRV-622). A vendor offer's map (ForeverArtisan's contacts:
-- mapID, else its zone's name) sits in the game's map hierarchy (C_Map.GetMapInfo: mapType, parentMapID): its chain runs
-- from its map up to its continent. A zone is a map right under its continent; maps inside it (a city in a zone) are
-- under it. The logged-in character's own map (C_Map.GetBestMapForUnit, up to the zone level) is read again on every
-- zone change and saved with it (R.charInfo[key].map, scan/Characters.lua), for the order of the characters that can
-- make a pick (trade/Crafters.lua). Until 1.163 the Flip and Picks tabs had a Continent and a Zone dropdown here.
-- And the nearest vendor of an item, which the plan's steps and the tooltips name (FRV-650, below).

local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local math_huge = math.huge
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

local EMPTY = {}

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

-- The continents of every vendor offer (FM.sources, trade/sources/), learned once per build of the sources, so a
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

-- The zone of a map: itself, or the zone it lies in (a cave or an inn's own map counts as its zone); nil for a
-- continent and above. open: only of a map everyone can walk into, so a dungeon and a battleground have none
local function ZoneOf(mapID, open)
    local zoneType, dungeon, orphan = MapType("Zone", 3), MapType("Dungeon", 4), MapType("Orphan", 6)
    local id = mapID
    for _ = 1, 12 do
        local info = MapInfo(id)
        if not info then return nil end
        if info.mapType <= zoneType then return info.mapType == zoneType and info.id or nil end
        if open and (info.mapType == dungeon or info.mapType == orphan) then return nil end
        if info.parent <= 0 then return nil end
        id = info.parent
    end
    return nil
end

-- The zone you are in now, or nil
local function PlayerMapNow()
    local api = _G.C_Map and _G.C_Map.GetBestMapForUnit
    if not api then return nil end
    local ok, id = pcall(api, "player")
    if not ok or type(id) ~= "number" or FM.IsSecret(id) then return nil end
    return ZoneOf(id)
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

---------------------------------------------------------------- the nearest vendor of an item (FRV-650)
-- A plan's steps and tooltips name the vendor nearest to the character that buys, not the one whose price the plan
-- read: most materials are sold by many. Who sells an item: the vendors you opened (ForeverArtisan's contacts, FM.Sources)
-- and the ones QuestieDB names (trade/QuestieVendors.lua); a vendor you opened sells only what it showed (unless only a part of its list is saved). Left out: a
-- vendor that does not serve the character (the other faction's, one in the other faction's city, a faction it stands
-- too low with), one seen with limited stock only, and one without a place to send you to (no spot known, in a dungeon
-- or a battleground, there only during an event).
-- Where the character is: read once per plan pass (FM.VendorsNewPass), so a step changes with a Refresh, not while you
-- walk; the order is kept while it stands where it stood at the pass before. Another character: the zone it was last in.
-- The order: its zone or city first, then its continent by the distance (C_Map.GetWorldPosFromMapPos), then the others.
--   FM.VendorsNear(key, char)  { count = the vendors known to sell it to that character, only = the single one of them
--                              (also without a place), list = those with a place, nearest first }, an entry { npc, label =
--                              "Trade District" (its subzone in the character's own zone) or "Ashenvale", offer = what it
--                              showed you (nil: not opened yet), place = { npc, mapID, x, y, where } }. Read only
--   FM.AtVendor(...)           "at Tamar (Trade District, 18s each)" for a step
--   FM.VendorsText(...)        "Tamar (Trade District), Edna Mullby (Old Town)" for a tooltip

-- NPCs that stand there only during an event: the Darkmoon Faire's, the Lunar Festival's and Winter Veil's vendors
local EVENT_VENDOR = {}
for _, id in ipairs({ 13418, 13420, 13429, 13430, 13431, 13432, 13433, 13434, 13435, 13436, 14844, 14845, 14846, 14847,
    14860, 14961, 14962, 14963, 14964, 15124, 15125, 15898 }) do EVENT_VENDOR[id] = true end

-- The cities of each faction, where a vendor friendly to both is out of the other one's reach
local CITIES = { Alliance = { [1453] = true, [1455] = true, [1457] = true }, Horde = { [1454] = true, [1456] = true, [1458] = true } }

-- The reputation behind the faction template of the neutral vendors (the client's FactionTemplate table): Booty Bay,
-- Gadgetzan, Ratchet, Everlook, Argent Dawn, Cenarion Circle, Thorium Brotherhood, Ravenholdt, Shen'dralar, Zandalar
-- Tribe, Brood of Nozdormu
local REPUTATION = { [120] = 21, [474] = 369, [69] = 470, [855] = 577, [794] = 529, [814] = 529, [994] = 609, [1475] = 59,
    [471] = 349, [1354] = 809, [1574] = 270, [776] = 910 }
local NEUTRAL = 4 -- the standing from which a vendor not opened yet is taken to sell

-- The neutral towns, whose trainers and vendors serve both factions (AreaTable IDs): Booty Bay, Ratchet, Gadgetzan,
-- Steamwheedle Port, Thorium Point, Everlook, Light's Hope Chapel, Nighthaven, Cenarion Hold, Shen'dar Village, Valanaar
local NEUTRAL_TOWNS = { 35, 392, 976, 977, 1446, 2255, 2268, 2361, 3425, 16624, 16638 }
-- Places of one faction whose own reputation starts at Neutral, so Neutral says nothing there: Aerie Peak, Wildhammer
-- Keep, Refuge Pointe (the League of Arathor), Hammerfall (the Defilers), Revantusk Village
local SIDE_TOWNS = { 348, 349, 320, 321, 3317 }
local SAME_SPOT = 30 -- yards a character may have moved and still counts as standing where it stood

-- x and y of a vector the client returned, nil when it did not say them
local function XY(pos)
    if type(pos) ~= "table" then return nil end
    local x, y = pos.x, pos.y
    if type(pos.GetXY) == "function" then
        local ok, px, py = pcall(pos.GetXY, pos)
        if ok then x, y = px, py end
    end
    if FM.IsSecret(x) or FM.IsSecret(y) or type(x) ~= "number" or type(y) ~= "number" then return nil end
    return x, y
end

-- A spot of a map (x and y from 0 to 1) in the world: its world map's ID and the yards on it, nil when the client does
-- not say it
local function World(mapID, x, y)
    local api = _G.C_Map and _G.C_Map.GetWorldPosFromMapPos
    if not (api and _G.CreateVector2D) then return nil end
    local ok, world, pos = pcall(api, mapID, _G.CreateVector2D(x, y))
    if not ok or FM.IsSecret(world) or type(world) ~= "number" then return nil end
    local wx, wy = XY(pos)
    if not wx then return nil end
    return world, wx, wy
end

-- A zone's continent, else the zone itself (an island of its own)
local function Land(zone)
    local chain = Chain(zone)
    return chain and chain[#chain] or zone
end

-- Where a character is: { zone, land, world, x, y }, the spot in yards; the middle of the zone where only the zone is
-- known (another character, a zone without your spot); nil while nothing is
local function Origin(char)
    local me = FM.PlayerName()
    local zone = char == me and FM.PlayerZoneMap() or nil
    local x, y = 0.5, 0.5
    if zone then
        local api = _G.C_Map and _G.C_Map.GetPlayerMapPosition
        local ok, pos
        if api then ok, pos = pcall(api, zone, "player") end
        local px, py = XY(ok and pos or nil)
        if px and px >= 0 and px <= 1 and py >= 0 and py <= 1 then x, y = px, py end
    else
        local r = FM.R and FM.R()
        local info = r and type(r.charInfo) == "table" and r.charInfo[char]
        zone = type(info) == "table" and ZoneOf(info.map) or nil
        if not zone then return nil end
    end
    local out = { zone = zone, land = Land(zone) }
    out.world, out.x, out.y = World(zone, x, y)
    return out
end

local function Yards(a, b)
    if not (a.world and a.world == b.world) then return math_huge end
    return ((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) ^ 0.5
end

-- Who sells an item, whoever asks: { npc, offer (what it showed you, its cheapest without a stock limit), quest =
-- QuestieDB's vendor, place, sub, zone, land, world, x, y }, kept until the sources are built again
local sellersOf, sellersFrom = {}, nil
local function Sellers(key)
    local sources = FM.Sources and FM.Sources() or EMPTY
    if sources ~= sellersFrom then sellersOf, sellersFrom = {}, sources end
    local list = sellersOf[key]
    if list then return list end
    list = {}
    sellersOf[key] = list
    local byId = {}
    local function Add(id, npc, offer, quest)
        local s = { id = id, npc = npc, offer = offer, quest = quest }
        byId[id or npc or ""] = s
        list[#list + 1] = s
    end
    local known = type(sources.vendors) == "table" and sources.vendors[key]
    for _, offer in ipairs(known and known.offers or EMPTY) do
        local s = byId[offer.id or offer.npc or ""]
        if not s then
            Add(offer.id, offer.npc, offer, offer.id and FM.QuestieVendor and FM.QuestieVendor(offer.id) or nil)
        elseif s.offer.limited and not offer.limited or (not s.offer.limited == not offer.limited and offer.unit < s.offer.unit) then
            s.offer = offer
        end
    end
    local opened = sources.opened or EMPTY
    for _, id in ipairs(FM.QuestieSellers and FM.QuestieSellers(key) or EMPTY) do
        -- (one you opened that did not show it does not sell it, where its whole list is saved)
        if not byId[id] and not opened[id] then
            local quest = FM.QuestieVendor(id)
            if quest then Add(id, quest.npc, nil, quest) end
        end
    end
    for _, s in ipairs(list) do
        local at = s.offer or s.quest
        local map = tonumber(at.mapID) or FM.OfferMap(at)
        s.zone = map and ZoneOf(map, true) or nil
        if s.zone and not EVENT_VENDOR[s.id or 0] and not (s.offer and s.offer.limited) then
            s.land, s.place, s.sub = Land(s.zone), at, s.offer and s.offer.sub or nil
            if at.mapID and at.x and at.y then s.world, s.x, s.y = World(map, at.x / 100, at.y / 100) end
        end
    end
    return list
end

-- Your faction, nil while the client does not say it
local function MySide()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if FM.IsSecret(faction) then return nil end
    return faction
end

-- Whether a subzone is one of these places (area IDs), by its name in the client's language
local function InTown(sub, towns)
    local api = _G.C_Map and _G.C_Map.GetAreaInfo
    if not api or type(sub) ~= "string" or sub == "" then return false end
    for _, id in ipairs(towns) do
        local ok, name = pcall(api, id)
        if ok and not FM.IsSecret(name) and name == sub then return true end
    end
    return false
end

-- Whether a trainer or vendor of ForeverArtisan's Trade Contacts serves only the other faction (FRV-898). A contact's
-- faction is the one of the character that opened it last, so a neutral NPC carries the other side's too: one in a city of
-- that faction is out of reach, else QuestieDB says whom the NPC is friendly to, else it is neutral in a neutral
-- town, and where it stood at Neutral with its visitor, but for the places whose own faction starts there
function FM.OtherSides(entry)
    local side, mine = entry.faction, MySide()
    if not mine or not CITIES[side or ""] or side == mine then return false end
    local zone = ZoneOf(FM.OfferMap(entry))
    if zone and CITIES[side][zone] then return true end
    local friendly = FM.QuestieFriendly and FM.QuestieFriendly(tonumber(entry.npcId))
    if friendly ~= nil then return not friendly end
    if InTown(entry.subzone, NEUTRAL_TOWNS) then return false end
    return (tonumber(entry.reaction) or NEUTRAL + 1) > NEUTRAL or InTown(entry.subzone, SIDE_TOWNS)
end

-- Whether a vendor sells to a character: one that sold to it when it opened it does
local function Serves(s, char)
    local offer = s.offer
    local first = char == FM.PlayerName() and FM.PlayerFirstName() or char
    if offer and offer.by == first then return true end
    local faction = MySide()
    -- (the characters a plan counts are all of your faction)
    if faction and s.zone and CITIES[faction == "Alliance" and "Horde" or "Alliance"][s.zone] then return false end
    if not s.quest and faction and offer and offer.side and offer.side ~= faction then return false end
    local rep = s.quest and REPUTATION[s.quest.faction or 0]
    local now = rep and FM.RepProgress and FM.RepProgress(rep, char)
    -- (one that sold at Unfriendly sells from there on)
    return not now or now.standing >= math_min(NEUTRAL, offer and offer.reaction or NEUTRAL)
end

local passes = 0
local nearOf = {} -- [character] = { pass = the pass its place was read in, at = Origin or nil, from = the sources its
                  -- lists were made of, byKey = FM.VendorsNear's results }

-- A plan pass starts: where the characters are is read again at the next question
function FM.VendorsNewPass() passes = passes + 1 end

-- A character's lists as of this pass: new ones once it stands elsewhere or the sources were built again. The client not
-- saying yet where you are is asked again at every question
local function NearOf(char)
    local near = nearOf[char]
    if not near or near.pass ~= passes or (not near.at and char == FM.PlayerName()) then
        local at = Origin(char)
        local old = near and near.at
        local same = at and old and at.zone == old.zone and at.world == old.world
            and (not at.world or Yards(at, old) <= SAME_SPOT)
        if not same then
            near = { at = at, byKey = {} }
            nearOf[char] = near
        end
        near.pass = passes
    end
    if near.from ~= sellersFrom then near.from, near.byKey = sellersFrom, {} end
    return near
end

function FM.VendorsNear(key, char)
    char = char or FM.PlayerName()
    local sellers = Sellers(key)
    local near = NearOf(char)
    local out = near.byKey[key]
    if out then return out end
    out = { count = 0, list = {} }
    near.byKey[key] = out
    local at = near.at
    for _, s in ipairs(sellers) do
        if Serves(s, char) then
            out.count = out.count + 1
            local e = { npc = s.npc, offer = s.offer, place = s.place or s.offer or s.quest, id = s.id or 0 }
            local here = at and s.zone == at.zone
            e.label = here and s.sub or s.zone and FM.MapName(s.zone) or e.place.zone
            -- (never one that was sold out at your visit, FRV-714)
            out.only = out.count == 1 and not (s.offer and s.offer.limited == 0) and e or nil
            if at and s.place then
                e.rank = here and 1 or s.land == at.land and 2 or 3
                e.yards = Yards(at, s)
                out.list[#out.list + 1] = e
            end
        end
    end
    table_sort(out.list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.yards ~= b.yards then return a.yards < b.yards end
        if (a.offer ~= nil) ~= (b.offer ~= nil) then return a.offer ~= nil end
        if a.id ~= b.id then return a.id < b.id end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return out
end

-- The vendor a plan's purchase goes to: the nearest, else the only one that sells it; nil = not known. offer: what the
-- plan counts with (FM.VendorUnit): one with limited stock is bought where it is. most: only a vendor not known to ask
-- more than that per unit (a vendor flip lives on its price), the offer's own when all the others do
function FM.VendorFor(key, offer, char, most)
    if offer and offer.limited then
        return { npc = offer.npc, offer = offer, place = offer, label = offer.zone }
    end
    local near = FM.VendorsNear(key, char)
    for _, e in ipairs(near.list) do
        if not (most and e.offer and e.offer.unit > most * 1.001) then return e end
    end
    if most and near.list[1] and offer and offer.npc then
        return { npc = offer.npc, offer = offer, place = offer, label = offer.zone }
    end
    return near.only
end

-- That vendor in a step: "at Tamar (Trade District, 18s each)", its own price when you know it, else the plan's (unit,
-- offer), with your Bartering "(Trade District, 18s each, -5%)" (FRV-477); "at vendor (18s each)" when none is known
function FM.AtVendor(key, unit, offer, char, most)
    local e = FM.VendorFor(key, offer, char, most)
    if e and e.offer then unit, offer = e.offer.unit, e.offer end
    local price = FM.FormatMoney(unit or 0) .. " each" .. (FM.BarterSuffix and FM.BarterSuffix(offer) or "")
    if not (e and e.npc) then return "at vendor (" .. price .. ")" end
    return string_format("at %s (%s%s)", e.npc, e.label and (e.label .. ", ") or "", price)
end

-- Where a vendor flip's tooltip sends you: the place of the vendor its step names, "Tamar, Trade District, Stormwind City
-- (55.1, 62.0)" ("vendor" when none is known), and how many sell it with the next two nearest, "12 vendors sell it, also
-- Edna Mullby (Old Town), Drac Roughcut (Loch Modan)"; nil for a single one
function FM.VendorPlace(key, offer)
    local e = FM.VendorFor(key, offer, nil, offer and offer.unit)
    local near = FM.VendorsNear(key)
    local also = {}
    for _, other in ipairs(near.list) do
        if not (e and other.place == e.place) and #also < 2 then also[#also + 1] = FM.VendorLabel(other) end
    end
    local more = near.count > 1 and (near.count .. " vendors sell it" .. (also[1] and (", also " .. table_concat(also, ", ")) or ""))
        or nil
    return e and (e.place.where or e.npc) or "vendor", more
end

-- "Tamar (Trade District)"
function FM.VendorLabel(e) return tostring(e.npc) .. (e.label and (" (" .. e.label .. ")") or "") end

-- The n vendors nearest to a character, "Tamar (Trade District), Edna Mullby (Old Town)", and how many it names; nil
-- when none is known
function FM.VendorsText(key, char, n)
    local near = FM.VendorsNear(key, char)
    local list = near.list[1] and near.list or { near.only }
    local out = {}
    for i = 1, math_min(#list, n) do out[i] = FM.VendorLabel(list[i]) end
    if not out[1] then return nil end
    return table_concat(out, ", "), #out
end

-- A fresh session's caches (the tests change the map hierarchy between cases)
function FM.PlacesReset()
    infoCache, chainCache, byName, indexed, playerMap, indexedSources = {}, {}, {}, {}, false, nil
    sellersOf, sellersFrom, nearOf = {}, nil, {}
end
