local _, FM = ...

-- Farm's routes (FRV-703): with the Elites checkbox an elite that stands nowhere in numbers is farmed by going around its
-- few points, as Un'Goro's devilsaurs: 7 of them over a whole zone. Inside an area's circle one such point among the
-- ordinary mobs is no place to stay for it: it comes back every few minutes, not at the area's pace.
--   1. which elites: those no area's circle holds in numbers: 8 points of elites, its own among them (as many as an area
--      needs, trade/FarmAreas.lua). The others are farmed where they stand, as an area's mobs
--   2. its place: the zone with most of its points
--   3. its pace: yours on elites, at most what its points give back: every point once in a respawn. The client tells no
--      respawn time: 10 minutes, until the farm log (FRV-696) has 5 gaps between two kills of it at one of its points
--      (FM.FarmRouteRespawn)
-- The map is shared: somebody else on the route takes the same spawns, the row's tooltip says it.
-- Only an elite with real spawn points has one: Questie's points of Forever's new mobs are places where somebody saw them
-- (FM.FarmSpawnCap).
-- No frames and no other AddOn here: trade/Farm.lua hands in the fields of trade/FarmAreas.lua and the farm log's cells.
--   FM.FarmRoutes(fields, isElite)        the route of each such elite
--   FM.FarmRouteSpots(route)              its points as FM.FarmNearestSpot reads them
--   FM.FarmRouteRespawn(route, cells)     its respawn out of your kills there
--   FM.FarmRoutePace(row, route, cells)   a row's kills an hour

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local math_min = math.min
local table_sort = table.sort

local RESPAWN = 600  -- seconds until a spawn point has its elite back, while your kills do not say: a long one, so the
                     -- limit promises no kill too many
local GAPS = 5       -- gaps between two of your kills at one point that make its usual one
local SHORT = 60     -- two kills at a point within a minute were two mobs standing there
local AWAY = 1800    -- over half an hour between them you were away, not waiting for it

FM.FARM_ROUTE = { RESPAWN = RESPAWN, GAPS = GAPS }

-- The elites of the fields that are a route: { [NPC ID] = { npc, field, zone, points = the numbers of its points in the
-- field } }. isElite(npc): the listed mob is one (QuestieDB's rank 1)
function FM.FarmRoutes(fields, isElite)
    local elite, stays, byNpc = {}, {}, {}
    local function IsElite(npc)
        if elite[npc] == nil then elite[npc] = isElite(npc) == true end
        return elite[npc]
    end
    for _, field in ipairs(fields) do
        for i = 1, field.n do
            local npc = field.npc[i]
            if IsElite(npc) then
                local zones = byNpc[npc] or {}
                byNpc[npc] = zones
                zones[field] = zones[field] or {}
                zones[field][#zones[field] + 1] = i
            end
        end
        for _, area in ipairs(field.areas) do
            local n, here = 0, {}
            for _, i in ipairs(area.list) do
                local npc = field.npc[i]
                if IsElite(npc) then n, here[npc] = n + 1, true end
            end
            if n >= FM.FARM_AREA.POINTS then
                for npc in pairs(here) do stays[npc] = true end
            end
        end
    end
    local routes = {}
    for npc, zones in pairs(byNpc) do
        if not stays[npc] and FM.FarmSpawnCap(npc, 1) then
            local best
            for field, points in pairs(zones) do
                if not best or #points > #best.points or (#points == #best.points and field.zone < best.zone) then
                    best = { npc = npc, field = field, zone = field.zone, points = points }
                end
            end
            routes[npc] = best
        end
    end
    return routes
end

-- Its points in percent of the map, each with its part of the zone
function FM.FarmRouteSpots(route)
    local field, out = route.field, {}
    for k, i in ipairs(route.points) do
        local x, y = field.x[i] / field.w * 100, field.y[i] / field.h * 100
        out[k] = { x = x, y = y, place = FM.FarmCompass(x, y) }
    end
    return out
end

-- The middle of a sorted list, of an even one between the two
local function Median(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- How long its points take to bring it back, out of your kills (FRV-703): cells = the farm log's of the zone's map
-- (R.farm.cells), whose entry of an elite keeps the times of its last kills there (at, scan/FarmLog.lua). A cell belongs
-- to the nearest of its points, within 150 yards. The gaps between two kills at one point, without those under a minute
-- and over half an hour: from 5 of them their middle one; of several points the shortest, the one you came back to as soon
-- as it stood there. A point with another one of it within 150 yards tells nothing: two spawns take turns there. Returns
-- the seconds and how many gaps say so, nil without
function FM.FarmRouteRespawn(route, cells)
    if type(cells) ~= "table" then return nil end
    local field, points, npc, yards = route.field, route.points, tostring(route.npc), FM.FARM_AREA.YARDS
    local function Nearest(x, y, but)
        local best, away
        for _, i in ipairs(points) do
            local d = (field.x[i] - x) ^ 2 + (field.y[i] - y) ^ 2
            if i ~= but and (not away or d < away) then best, away = i, d end
        end
        return best, away
    end
    local seconds, count
    for _, i in ipairs(points) do
        local _, next_ = Nearest(field.x[i], field.y[i], i)
        if not next_ or next_ > yards ^ 2 then
            local times = {}
            FM.FarmCellsNear(field, field.x[i], field.y[i], cells, function(cell, _, x, y)
                local entry = cell[npc]
                local at = type(entry) == "table" and entry.at
                if type(at) ~= "table" or Nearest(x, y) ~= i then return end
                for _, t in ipairs(at) do
                    if type(t) == "number" then times[#times + 1] = t end
                end
            end)
            table_sort(times)
            local gaps = {}
            for k = 2, #times do
                local gap = times[k] - times[k - 1]
                if gap >= SHORT and gap <= AWAY then gaps[#gaps + 1] = gap end
            end
            table_sort(gaps)
            local usual = #gaps >= GAPS and Median(gaps)
            if usual and (not seconds or usual < seconds) then seconds, count = usual, #gaps end
        end
    end
    return seconds, count
end

-- A route row's kills an hour: the pace it has (row.kph, yours on elites or the default), at most every point once in a
-- respawn. Sets routeKph (the pace without the limit), respawn (seconds), respawnGaps (of your kills, nil for the
-- default), routeMax (the limit) and routeCapped on the row
function FM.FarmRoutePace(row, route, cells)
    local seconds, gaps = FM.FarmRouteRespawn(route, cells)
    row.respawn, row.respawnGaps = seconds or RESPAWN, gaps
    row.routeKph, row.routeMax = row.kph, #route.points * 3600 / row.respawn
    row.routeCapped = row.routeMax < row.kph or nil
    row.kph = math_min(row.kph, row.routeMax)
end
