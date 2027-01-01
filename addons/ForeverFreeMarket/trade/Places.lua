local _, FM = ...

-- Where vendors are and where your characters are (FRV-99, FRV-622). A vendor offer's map (ForeverArtisan's contacts:
-- mapID, else its zone's name) sits in the game's map hierarchy (C_Map.GetMapInfo: mapType, parentMapID): its chain runs
-- from its map up to its continent. A zone is a map right under its continent; maps inside it (a city in a zone) are
-- under it. The logged-in character's own map (C_Map.GetBestMapForUnit, up to the zone level) is read again on every
-- zone change and saved with it (R.charInfo[key].map, scan/Characters.lua), for the order of the characters that can
-- make a pick (trade/Crafters.lua). Until 1.163 the Flip and Picks tabs had a Continent and a Zone dropdown here.
-- And who to go to for goods, a pattern or a recipe: the one rule every tab, tooltip, step and Track names an NPC by
-- (FRV-650, FRV-1321, below).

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
-- made (FRV-63); the names of the NPCs on screen follow (FRV-1321): who is the nearest is asked anew and the rows in view
-- are drawn again, no pass, no plan, no glow
local function Moved()
    local before = playerMap
    playerMap = PlayerMapNow()
    if playerMap == before then return end
    if playerMap and FM.CharacterMoved then FM.CharacterMoved(playerMap) end
    FM.VendorsNewPass()
    if FM.RowsDrawAgain then FM.RowsDrawAgain() end -- (ui/table/Render.lua)
end
FM.PlaceMoved = Moved
FM.On("ZONE_CHANGED_NEW_AREA", Moved)
FM.On("ZONE_CHANGED", Moved)
FM.On("ZONE_CHANGED_INDOORS", Moved)
FM.On("PLAYER_ENTERING_WORLD", Moved)

---------------------------------------------------------------- who to go to (FRV-650, FRV-1321)
-- The one rule for which vendor or trainer is named, the same for goods, patterns and trainers, on every tab, in every
-- tooltip and step, and for Track. No other code picks an NPC:
--   1. Who counts: an NPC known to sell the item or the pattern, or to teach the recipe: the ones you opened
--      (ForeverArtisan's contacts) and the vendors QuestieDB names (trade/QuestieVendors.lua). One you opened sells and
--      teaches only what it showed (unless only a part of its list is saved). It has to serve the character: not the other
--      faction's, not in the other faction's city, no faction it stands too low with
--   2. The order is the distance alone: the character's zone or city first, then its continent by the distance
--      (C_Map.GetWorldPosFromMapPos), then the others, last one whose place is not known
--   3. The price does not choose between them: the price shown and counted is the one of the NPC named. Whether a recipe is
--      learned from a trainer, a vendor or the AH is chosen by price, by who asks (FM.LearnWays gives one of each)
--   4. A vendor flip lives on its price: a vendor that asks more does not sell it (most)
--   5. As far away: one you opened first, then the lower NPC ID, so the name never jumps
-- Limited stock: no goods are named at such a vendor (the plan's own offer is); a pattern is, unless it was sold out at
-- your visit and another one sells it.
-- Where the character is: read once per plan pass (FM.VendorsNewPass) and at a zone change (Moved), never while you walk;
-- the order is kept while it stands where it stood before. Another character: the zone it was last in.
--   FM.VendorsNear(key, char)  { count = the vendors known to sell it to that character, only = the single one of them
--                              (also without a place), known = the character's own place is, list = those with a place,
--                              nearest first }, an entry { npc, label = "Trade District" (its subzone in the character's own
--                              zone) or "Ashenvale", offer = what it showed you (nil: not opened yet), place = { npc, mapID,
--                              x, y, where } }. Read only
--   FM.AtVendor(...)           "at Tamar (Trade District, 18s each)" for a step
--   FM.LearnWays(craft)        the ways to learn a recipe, one NPC of each kind; FM.LearnFrom, FM.LearnNear, FM.LearnMaybe
--   FM.NearText(...)           why it is this one, for a tooltip: "nearest to you: Tamar (Trade District), also ..., 9 more"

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

-- Puts an NPC (s) at the place an offer, a way to learn or QuestieDB's entry names (at): its zone, and when it can be gone to
-- (not one of an event, not where no is true) its land, place and spot in yards
local function Stand(s, at, no)
    local map = tonumber(at.mapID) or FM.OfferMap(at)
    s.zone = map and ZoneOf(map, true) or nil
    if s.zone and not EVENT_VENDOR[s.id or 0] and not no then
        s.land, s.place = Land(s.zone), at
        if at.mapID and at.x and at.y then s.world, s.x, s.y = World(map, at.x / 100, at.y / 100) end
    end
    return s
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
        s.sub = s.offer and s.offer.sub or nil
        Stand(s, s.offer or s.quest, s.offer and s.offer.limited)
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

-- A plan pass starts, or you came into another zone: where the characters are is read again at the next question
function FM.VendorsNewPass() passes = passes + 1 end

-- A character's lists as of this pass: new ones once it stands elsewhere or the sources were built again. The client not
-- saying yet where you are is asked again at every question
local function NearOf(char)
    local near = nearOf[char]
    if not near or near.pass ~= passes or (not near.at and char == FM.PlayerName()) then
        local at = Origin(char)
        local old = near and near.at
        -- (still not known: the same lists, FRV-1321)
        local same = near and not at and not old or at and old and at.zone == old.zone and at.world == old.world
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

-- The rule's order of two NPCs
local function Nearer(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.yards ~= b.yards then return a.yards < b.yards end
    if a.opened ~= b.opened then return a.opened end
    if a.id ~= b.id then return a.id < b.id end
    return tostring(a.npc) < tostring(b.npc)
end

-- An NPC (Sellers, Teachers) as an entry of a character's list: at = where it is (Origin), nil while not known
local function Entry(s, at)
    local e = { npc = s.npc, offer = s.offer, route = s.route, place = s.place or s.offer or s.quest, id = s.id or 0,
        opened = s.offer ~= nil and not s.offer.unvisited, rank = 4, yards = math_huge }
    local here = at and s.zone ~= nil and s.zone == at.zone
    e.label = here and s.sub or s.zone and FM.MapName(s.zone) or e.place.zone
    if at and s.place then
        e.rank = here and 1 or s.land == at.land and 2 or 3
        e.yards = Yards(at, s)
    end
    return e
end

function FM.VendorsNear(key, char)
    char = char or FM.PlayerName()
    local sellers = Sellers(key)
    local near = NearOf(char)
    local out = near.byKey[key]
    if out then return out end
    out = { count = 0, list = {}, known = near.at ~= nil }
    near.byKey[key] = out
    for _, s in ipairs(sellers) do
        if Serves(s, char) then
            out.count = out.count + 1
            local e = Entry(s, near.at)
            -- (never one that was sold out at your visit, FRV-714)
            out.only = out.count == 1 and not (s.offer and s.offer.limited == 0) and e or nil
            if e.rank < 4 then out.list[#out.list + 1] = e end
        end
    end
    table_sort(out.list, Nearer)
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

-- For Track, where every vendor known has a limited stock: the nearest of them you opened that serves you and has a spot on
-- the map, one sold out at your visit only when every other is too (FRV-714); nil for none
function FM.VendorLimited(key)
    local known = FM.Sources().vendors[key]
    local me = FM.PlayerName()
    local at = NearOf(me).at
    local best
    for _, offer in ipairs(known and known.offers or EMPTY) do
        local s = Stand({ id = offer.id, npc = offer.npc, offer = offer, sub = offer.sub,
            quest = offer.id and FM.QuestieVendor and FM.QuestieVendor(offer.id) or nil }, offer)
        if offer.mapID and offer.x and offer.y and Serves(s, me) then
            local e = Entry(s, at)
            local out, bestOut = FM.SoldOut(offer), best and FM.SoldOut(best.offer)
            if not best or (bestOut and not out) or (bestOut and true or false) == (out and true or false) and Nearer(e, best) then best = e end
        end
    end
    return best and best.offer
end

-- The rule over a list of its own, in FM.VendorsNear's form, each entry with its offer: the trainers that teach a rank
-- (trade/Ranks.lua). An offer: { id, npc, mapID, x, y, zone, sub, where, by, reaction }, one per NPC that serves your side
function FM.NearestOf(offers, char)
    char = char or FM.PlayerName()
    local at = NearOf(char).at
    local near = { count = 0, list = {}, known = at ~= nil }
    for _, offer in ipairs(offers) do
        local s = Stand({ id = offer.id, npc = offer.npc, offer = offer, sub = offer.sub,
            quest = offer.id and FM.QuestieVendor and FM.QuestieVendor(offer.id) or nil }, offer)
        if Serves(s, char) then
            near.count = near.count + 1
            near.list[near.count] = Entry(s, at)
        end
    end
    table_sort(near.list, Nearer)
    return near
end

-- Where a vendor flip's tooltip sends you: the place of the vendor its step names, "Tamar, Trade District, Stormwind City
-- (55.1, 62.0)" ("vendor" when none is known), and why this one (FM.NearText); nil where no vendor is known
function FM.VendorPlace(key, offer)
    local e = FM.VendorFor(key, offer, nil, offer and offer.unit)
    return e and (e.place.where or e.npc) or "vendor", e and FM.NearText(FM.VendorsNear(key), nil, e)
end

-- "Tamar (Trade District)"
function FM.VendorLabel(e) return tostring(e.npc) .. (e.label and (" (" .. e.label .. ")") or "") end

-- Why an NPC is the one named and who else there is: "nearest to you: Tamar (Trade District), also Edna Mullby (Old Town),
-- Drac Roughcut (Loch Modan), 9 more", "the only one known: Meilosh (Felwood)"; without its name where the line above has
-- it (named). near: FM.VendorsNear's or FM.LearnNear's; who: another character's name; named: the entry a line names (a
-- vendor flip's can be a farther one, the nearer ones ask more). nil when none is known
local NAMED_ALSO = 2
function FM.NearText(near, who, named)
    local first = named or near.list[1] or near.only
    if not first then return nil end
    local text
    if near.count <= 1 then
        text = "the only one known"
    elseif not near.known or first.rank == 4 or not first.rank then
        text = "one of " .. near.count .. " known"
    else
        -- (a dearer one that is nearer does not sell a flip)
        text = (near.list[1].place ~= first.place and "nearest at this price to " or "nearest to ") .. (who or "you")
    end
    if not named then text = text .. ": " .. FM.VendorLabel(first) end
    local also = {}
    for _, other in ipairs(near.list) do
        if other.place ~= first.place and #also < NAMED_ALSO then also[#also + 1] = FM.VendorLabel(other) end
    end
    if also[1] then text = text .. ", also " .. table_concat(also, ", ") end
    local more = near.count - 1 - #also
    return more > 0 and text .. ", " .. more .. " more" or text
end

---------------------------------------------------------------- who teaches a recipe (FRV-1321)
-- A craft's ways to learn (craft.learnAll, trade/sources/) name every trainer and vendor; of each kind only the nearest
-- counts. A kind: a trainer, a vendor paid in gold, a vendor paid in items or a currency, each apart while a reputation the
-- character lacks is in the way; a pattern on the AH and one that only drops have no NPC to choose.

local WEAK = { __mode = "k" }
local teachersOf = setmetatable({}, WEAK) -- [a craft's list of ways] = its NPCs (Teachers)

-- The NPCs of a craft's ways: { route, offer = the same, npc, id, quest, zone, land, place, sub, world, x, y }. With the
-- vendors QuestieDB names for a pattern you saw at another vendor: not opened yet, so at the price of the one you saw (the
-- dearest, unvisited and approx = true; as = that way, whose price the pass worked out)
local function Teachers(routes)
    local list = teachersOf[routes]
    if list then return list end
    list = {}
    teachersOf[routes] = list
    local has, patterns = {}, {}
    local function Add(route, quest)
        local s = { route = route, offer = route, npc = route.npc, id = tonumber(route.id), quest = quest, sub = route.sub }
        if s.id then has[s.id] = true end
        list[#list + 1] = route.npc and Stand(s, route) or s
    end
    for _, route in ipairs(routes) do
        Add(route, route.id and FM.QuestieVendor and FM.QuestieVendor(tonumber(route.id)) or nil)
        if route.kind == "vendor" and route.pattern and not route.unvisited then
            local seen = patterns[route.pattern]
            if not seen then patterns[#patterns + 1] = route.pattern end
            if not seen or (seen.price or 0) < (route.price or 0) then patterns[route.pattern] = route end
        end
    end
    local opened = FM.sources and FM.sources.opened or EMPTY
    for _, pattern in ipairs(patterns) do
        local seen = patterns[pattern]
        for _, id in ipairs(FM.QuestieSellers and FM.QuestieSellers(pattern) or EMPTY) do
            local quest = not has[id] and not opened[id] and FM.QuestieVendor(id)
            if quest then
                Add({ kind = "vendor", unvisited = true, approx = true, as = seen, id = id, npc = quest.npc, where = quest.where,
                    mapID = quest.mapID, x = quest.x, y = quest.y, zone = quest.zone, price = seen.price, costs = seen.costs,
                    gold = seen.gold, req = seen.req, est = seen.est, level = seen.level, spec = seen.spec, prof = seen.prof,
                    pattern = pattern, spell = seen.spell, rep = seen.rep,
                    -- (the pattern's own requirement, not one of that vendor)
                    repReq = seen.repReq and not seen.repReq.vendor and seen.repReq or nil }, quest)
            end
        end
    end
    return list
end

-- The part of a list that passes, the whole list when none does
local function Prefer(list, test)
    local out = {}
    for _, s in ipairs(list) do
        if test(s) then out[#out + 1] = s end
    end
    return out[1] and out or list
end

-- A character's ways to learn a craft as of now: { list = one way of each kind, open = those within its skill cap
-- (craft.learn), near = { [way] = its kind's NPCs, as FM.VendorsNear's } }, kept until it moves or a standing changes
local NO_WAYS = { list = {}, open = {}, near = {} }
local function WaysOf(craft)
    local routes = craft.learnAll or craft.learn
    if not (routes and routes[1]) then return NO_WAYS end
    local char = craft.other and craft.char or FM.PlayerName()
    local near = NearOf(char)
    local rep = FM.reputationVersion or 0
    if near.rep ~= rep then near.rep, near.ways = rep, setmetatable({}, WEAK) end
    local out = near.ways[routes]
    if out then return out end
    out = { list = {}, open = {}, near = {} }
    near.ways[routes] = out
    local open = {}
    for _, route in ipairs(craft.learn or routes) do open[route] = true end
    local function Open(s) return open[s.route] or open[s.route.as or 0] or false end
    local kinds = {}
    for _, s in ipairs(Teachers(routes)) do
        local route = s.route
        local kind = route -- (no NPC to choose: a way of its own)
        if route.npc and (route.kind == "trainer" or route.kind == "vendor") then
            kind = route.kind .. (route.costs and " costs" or "")
                .. (FM.RouteRepLocked and FM.RouteRepLocked(craft, route) and " locked" or "")
        end
        if not kinds[kind] then
            kinds[kind] = {}
            kinds[#kinds + 1] = kinds[kind]
        end
        table.insert(kinds[kind], s)
    end
    for _, all in ipairs(kinds) do
        local list = Prefer(all, function(s) return Serves(s, char) end)
        list = Prefer(list, Open)
        list = Prefer(list, function(s) return s.route.limited ~= 0 end)
        local group = { count = #list, list = {}, known = near.at ~= nil }
        for i, s in ipairs(list) do group.list[i] = Entry(s, near.at) end
        table_sort(group.list, Nearer)
        local first = group.list[1].route
        out.list[#out.list + 1] = first
        if Open(group.list[1]) then out.open[#out.open + 1] = first end
        for _, s in ipairs(all) do out.near[s.route] = group end
    end
    return out
end

-- The ways to learn a craft's recipe, one of each kind: its nearest trainer, its nearest vendor, the pattern on the AH,
-- what drops it. Who asks chooses among them by price. open: only those within its character's skill cap. Read only
function FM.LearnWays(craft, open)
    local ways = WaysOf(craft)
    return open and ways.open or ways.list
end

-- What a character's ways to learn were worked out for: another value once the NPCs named can be others
function FM.LearnMark(craft)
    WaysOf(craft)
    local near = NearOf(craft.other and craft.char or FM.PlayerName())
    return near.ways
end

-- The NPCs of a way's kind, nearest first (FM.VendorsNear's form, an entry also with its route); nil for a way without one to
-- choose: the AH, and what drops a pattern (its route names the first mob).
-- way: one of the craft's, or of the craft as it was before its sources were built again: then its kind counts
function FM.LearnNear(craft, way)
    if way.kind ~= "trainer" and way.kind ~= "vendor" then return nil end
    local ways = WaysOf(craft)
    local near = ways.near[way]
    for _, route in ipairs(not near and way.npc and ways.list or EMPTY) do
        if route.npc and route.kind == way.kind and (route.costs ~= nil) == (way.costs ~= nil) then
            -- (with a reputation in the way of some: those its own NPC is among)
            local group, own = ways.near[route], false
            for _, e in ipairs(group.list) do own = own or e.npc == way.npc end
            if own or not near then near = group end
            if own then break end
        end
    end
    return near and near.list[1].route.npc and near or nil
end

-- The way of now for one chosen earlier: the same kind from the nearest NPC (a plan's, a row's drawn in another zone)
function FM.LearnFrom(craft, way)
    local near = FM.LearnNear(craft, way)
    return near and near.list[1].route or way
end

-- Why a way's NPC is the one named (FM.NearText): "nearest to you, also Faldron (Darnassus), 2 more"
function FM.LearnNearText(craft, way)
    local near = FM.LearnNear(craft, way)
    return near and FM.NearText(near, FM.CraftOtherChar(craft), near.list[1]) or nil
end

-- A profession's trainers you have not opened yet that could teach a recipe of this skill, nearest first, in
-- FM.VendorsNear's form; nil while nobody knows them. They come from QuestieDB (FM.QuestieTrainers): it names a trainer's
-- profession and, in its title, its rank, not what it teaches, and neither ForeverArtisan's data that can be read does.
-- So none of them is ever the one a row names
local trainersOf = {}
function FM.TrainersNear(profName, req, char)
    local trainers = FM.QuestieTrainers and FM.QuestieTrainers(profName)
    if not trainers then return nil end
    char = char or FM.PlayerName()
    local sellers = trainersOf[trainers]
    if not sellers then
        sellers = {}
        trainersOf[trainers] = sellers
        for _, t in ipairs(trainers) do
            local quest = FM.QuestieVendor(t.id)
            local s = quest and Stand({ id = t.id, npc = quest.npc, quest = quest, most = t.most }, quest)
            if s and s.place then sellers[#sellers + 1] = s end
        end
    end
    local met = FM.sources and FM.sources.met or EMPTY
    local at = NearOf(char).at
    local out = { count = 0, list = {}, known = at ~= nil }
    for _, s in ipairs(at and sellers or EMPTY) do
        if not met[s.id] and (not s.most or s.most >= (req or 0)) and Serves(s, char) then
            out.count = out.count + 1
            out.list[out.count] = Entry(s, at)
        end
    end
    table_sort(out.list, Nearer)
    return out
end

-- "maybe also Georgio Bolero (Stormwind City), not opened yet": a trainer of a profession and skill (FM.TrainersNear) nearer
-- than the one named (an entry, nil: none is); nil without one and while the trainers are read
function FM.TrainerMaybe(profName, req, char, named)
    local near = FM.TrainersNear(profName, req, char)
    local maybe = near and near.list[1]
    if not maybe or named and not (maybe.rank < named.rank or (maybe.rank == named.rank and maybe.yards < named.yards)) then
        return nil
    end
    return "maybe " .. (named and "also " or "") .. FM.VendorLabel(maybe) .. ", not opened yet"
end

-- The same for a way to learn a recipe; nil for any way but a trainer's
function FM.LearnMaybe(craft, way)
    if way.kind ~= "trainer" then return nil end
    local near = FM.LearnNear(craft, way)
    return FM.TrainerMaybe(craft.profName, tonumber(way.req), craft.other and craft.char or nil, near and near.list[1])
end

-- A fresh session's caches (the tests change the map hierarchy between cases)
function FM.PlacesReset()
    infoCache, chainCache, byName, indexed, playerMap, indexedSources = {}, {}, {}, {}, false, nil
    sellersOf, sellersFrom, nearOf = {}, nil, {}
    teachersOf, trainersOf = setmetatable({}, WEAK), {}
end
