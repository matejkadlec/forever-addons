local _, FM = ...

-- Farm's farming areas (FRV-700): you farm a place, not one mob. Out of the points Questie knows of the mobs of your
-- level range, per zone, in yards:
--   1. areas: the circle of 150 yards around a point that holds the most points not in an area yet becomes one and takes
--      them, until the best circle holds fewer than 8 (FM.FarmAreaSearch). A mob with points in several areas counts in
--      each by its points there
--   2. the mobs worth killing there: the most valuable one, the best two, ... : the set with the most gold an hour. Its
--      pace is your level's (FRV-698), slower by the walk once its points stand over 30 yards apart, at most 12 kills an
--      hour per point where all of them are spawn points (FM.FarmAreaPlan)
--   3. your own kills there (FRV-702): the farm log's cells whose middle lies inside the circle (FM.FarmAreaCells). Once
--      the mobs worth killing hold 30 minutes of them, their pace replaces the modelled one: the walk, the respawn, the
--      crowd and the elites are all in it. The subzone most of the kills there have names the area
--   4. rows: areas of one zone with the same mobs worth killing are one row with the number of spots, the best one's
--      numbers and every centre (FM.FarmAreaRows); one with your own pace there only while it brings as much as the others
-- Danger (the maintainer, 2026-12-16: a solo player cannot stay among elites): an area whose circle or the 40 yards
-- around it hold hostile elites. It stays listed, but its pace counts only the share of its mobs that stand clear of
-- them, so it ranks below an equal area without any: below, not left out, because one elite at the edge must not hide a
-- good place; only where every mob stands beside them is nothing left to pull and no row. With the Elites checkbox on you
-- came for them: nothing is taken off, the row only names them. One that stands nowhere in numbers is a route of its own
-- then (FRV-703, trade/FarmRoutes.lua) and never one of the mobs worth killing in the areas it stands in.
-- No frames and no other AddOn here: trade/Farm.lua reads Questie and the map sizes and hands them in.
--   FM.FarmMapYards(map)            a map's width and height in yards, nil without them (the zone then has no area)
--   FM.FarmField(zone, w, h)        a zone's points; FM.FarmFieldPoint, FM.FarmFieldElite add one
--   FM.FarmFieldUnits(fields)       the search cut into steps for FM.RunSliced; each field then has its .areas
--   FM.FarmCellsNear(field, x, y, cells, fn)   the farm log's cells around a place (also of trade/FarmRoutes.lua)
--   FM.FarmAreaCells(area, log)     your kills in an area by mob and by subzone
--   FM.FarmAreaPlan(area, mobOf, elites, log)   the mobs worth killing, pace, gold and place of one area
--   FM.FarmAreaRows(plans, mobOf)   the rows
--   FM.FarmAreaParts(row, list)     the items a kill of a row gives, its mobs' put together
--   FM.FarmZoneRows(rows)           "By zone" (FRV-701): one row per zone
--   FM.FarmNearestSpot(row, ...)    the centre of a row nearest to you (FRV-701); FM.FarmMobsText, FM.FarmRowText its texts

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_huge = math.huge
local table_concat = table.concat
local table_sort = table.sort

-- The first four numbers are those of FRV-665's prototype, tried on the zones of level 45 to 62
local YARDS = 150    -- an area's circle: what you clear before you are back at its first mob
local POINTS = 8     -- fewer points are no place to stay: 8 spawn points give at most 96 kills an hour, 4 only 48
local REACH = 30     -- the walk up to 30 yards to the next mob is in your kills per hour already: they were measured so
local SPEED = 7      -- yards a second on foot, the game's running speed
local MARGIN = 40    -- an elite this close to a mob comes along when you fight it (FRV-700): it notices you from about 20
                     -- yards, farther the more levels it is above you, and it walks around
local ELITE_BELOW = 10 -- an elite 10 or more levels below you is (about) grey: no danger
local SIGHTED = 5    -- Questie's points of Forever's new mobs are sightings (FM.FarmSpawnCap): fewer than 5 of them say that
                     -- somebody saw the mob there, not that you can stay for it
local SAME = 0.9     -- a set that brings 90% of the best one's gold is as good, and the largest of those is the one to
                     -- kill: what a skin is worth is off by up to 14% for half of the mobs and by more for the others
                     -- (FRV-695), so it must not send you past a bear worth 22s to a chimaerok worth 25s
local STRAY = 0.1    -- a mob with fewer than 1 in 10 of a set's points does not make it another kind of place
local ALONE = 1000   -- the way to the next mob of a set of one point: there is none, you wait for this one
local ZONE_NEAR = 0.8 -- FRV-701: By zone counts the spots within 80% of the zone's best
local MEASURED_FROM = 1800 -- FRV-702: your own pace in an area counts from 30 minutes of it, as the one of a level does
local ALIKE = 0.01   -- ... and it stays in a row with other spots while its gold an hour is within 1% of theirs

FM.FARM_AREA = { YARDS = YARDS, POINTS = POINTS, REACH = REACH, SPEED = SPEED, MARGIN = MARGIN, NEAR = ZONE_NEAR }

-- A map's width and height in yards, nil where the client does not say them (scan/SeedLog.lua reads them the same way)
function FM.FarmMapYards(map)
    if not (map and C_Map and C_Map.GetMapWorldSize) then return nil end
    local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
    if not ok or FM.IsSecret(w) or FM.IsSecret(h) then return nil end
    if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
    return w, h
end

---------------------------------------------------------------- a zone's points

-- The points of one zone: x, y in yards and the NPC of each, the hostile elites apart. w and h are its map's yards
function FM.FarmField(zone, w, h)
    return { zone = zone, w = w, h = h, n = 0, x = {}, y = {}, npc = {}, elites = {}, areas = {} }
end

-- Percent of the map to yards; nil for a point that is none (Questie's -1, -1 of a dungeon)
local function Yards(field, px, py)
    if type(px) ~= "number" or type(py) ~= "number" or px < 0 or py < 0 or px > 100 or py > 100 then return nil end
    return px / 100 * field.w, py / 100 * field.h
end

function FM.FarmFieldPoint(field, npc, px, py)
    local x, y = Yards(field, px, py)
    if not x then return end
    local n = field.n + 1
    field.n, field.x[n], field.y[n], field.npc[n] = n, x, y, npc
end

function FM.FarmFieldElite(field, npc, px, py)
    local x, y = Yards(field, px, py)
    if x then field.elites[#field.elites + 1] = { npc = npc, x = x, y = y } end
end

-- Whether a hostile elite is a danger at your level
function FM.FarmEliteDanger(rank, maxLevel, level)
    return (rank == 1 or rank == 2) and type(maxLevel) == "number" and maxLevel > (tonumber(level) or 1) - ELITE_BELOW
end

---------------------------------------------------------------- the areas

-- The search of one zone in steps a frame has time for. Count(from, to): how many points the circle around each of these
-- points holds, all of them before the first Step(). Step(): the fullest circle becomes an area and is returned, { field,
-- at = its centre's point, list = its points, elites = the hostile elites in or next to it, near = [point] = true for
-- those within 40 yards of one }; the steps after it take its points out of the circles around theirs, then comes the
-- next one, nil for good once none holds 8. Of two as full the one around the earlier point. Buckets of 150 yards: a
-- circle reaches into the nine around its centre's, the areas are those of a search over every pair of points
local TAKE_STEP = 40 -- an area's points taken out in one step
function FM.FarmAreaSearch(field)
    local xs, ys, n = field.x, field.y, field.n
    local buckets, count, taken = {}, {}, {}
    local function Cell(v) return math_floor(v / YARDS) + 1 end -- from 1: the cells beside the map's edge exist
    for i = 1, n do
        local key = Cell(xs[i]) * 1000 + Cell(ys[i])
        local bucket = buckets[key]
        if not bucket then
            bucket = {}
            buckets[key] = bucket
        end
        bucket[#bucket + 1] = i
    end
    local found = {} -- Near's result, used again by every call
    local function Near(i)
        local x, y, size = xs[i], ys[i], 0
        local cx, cy = Cell(x), Cell(y)
        for bx = cx - 1, cx + 1 do
            for by = cy - 1, cy + 1 do
                local bucket = buckets[bx * 1000 + by]
                if bucket then
                    for b = 1, #bucket do
                        local j = bucket[b]
                        if not taken[j] then
                            local dx, dy = xs[j] - x, ys[j] - y
                            if dx * dx + dy * dy <= YARDS * YARDS then
                                size = size + 1
                                found[size] = j
                            end
                        end
                    end
                end
            end
        end
        return size
    end
    local search, over = {}, false
    local taking, took = nil, 0 -- the points of the area found last, how many of them are out of the other circles
    function search.Count(from, to)
        for i = from, math_min(to, n) do count[i] = Near(i) end
    end
    function search.Step()
        if over then return nil end
        if taking then
            local stop = math_min(#taking, took + TAKE_STEP)
            for t = took + 1, stop do
                for k = 1, Near(taking[t]) do
                    local j = found[k]
                    count[j] = count[j] - 1
                end
            end
            took = stop
            if took == #taking then taking = nil end
            return nil
        end
        local best, at = POINTS - 1, nil
        for i = 1, n do
            if not taken[i] and count[i] > best then best, at = count[i], i end
        end
        if not at then
            over = true
            return nil
        end
        local list = {}
        for k = 1, Near(at) do list[k] = found[k] end
        table_sort(list)
        for _, i in ipairs(list) do taken[i] = true end
        taking, took = list, 0
        local area = { field = field, at = at, list = list }
        local reach = (YARDS + MARGIN) ^ 2
        for _, e in ipairs(field.elites) do
            if (e.x - xs[at]) ^ 2 + (e.y - ys[at]) ^ 2 <= reach then
                area.elites = area.elites or {}
                area.near = area.near or {}
                area.elites[#area.elites + 1] = e
                for _, i in ipairs(list) do
                    if (e.x - xs[i]) ^ 2 + (e.y - ys[i]) ^ 2 <= MARGIN * MARGIN then area.near[i] = true end
                end
            end
        end
        return area
    end
    return search
end

-- The searches of several zones as a list of steps, each a function of a few thousand distances at most, for
-- FM.RunSliced; after the last one every field's areas are in field.areas
local COUNT_STEP = 60 -- points counted in one step
function FM.FarmFieldUnits(fields)
    local units = {}
    for _, field in ipairs(fields) do
        if field.n >= POINTS then
            local search
            local function Search()
                search = search or FM.FarmAreaSearch(field)
                return search
            end
            for from = 1, field.n, COUNT_STEP do
                units[#units + 1] = function() Search().Count(from, from + COUNT_STEP - 1) end
            end
            -- an area has 8 points or more, its points go in steps of 40 with one begun for the rest: never more steps than
            -- this, the ones after the last do nothing
            for _ = 1, 2 * math_floor(field.n / POINTS) + math_floor(field.n / TAKE_STEP) + 1 do
                units[#units + 1] = function()
                    local area = Search().Step()
                    if area then field.areas[#field.areas + 1] = area end
                end
            end
        end
    end
    return units
end

---------------------------------------------------------------- what an area brings

-- A compass direction of a spot of a map (percent): "north-east"; the middle of it "centre"
function FM.FarmCompass(px, py)
    local ns = py < 38 and "north" or py > 62 and "south" or nil
    local ew = px < 38 and "west" or px > 62 and "east" or nil
    if ns and ew then return ns .. "-" .. ew end
    return ns or ew or "centre"
end

-- A place on the field in percent of its map
local function Percent(field, x, y)
    return x / field.w * 100, y / field.h * 100
end

-- Where a plan's spot is, in percent: the point worth killing nearest to the middle of them all (the middle itself can be
-- a lake or a mountain)
local function Spot(plan)
    local field, sx, sy, n = plan.area.field, 0, 0, 0
    for k = 1, plan.killed do
        for _, i in ipairs(plan.mobs[k].at) do sx, sy, n = sx + field.x[i], sy + field.y[i], n + 1 end
    end
    sx, sy = sx / n, sy / n
    local at, away = nil, math_huge
    for k = 1, plan.killed do
        for _, i in ipairs(plan.mobs[k].at) do
            local d = (field.x[i] - sx) ^ 2 + (field.y[i] - sy) ^ 2
            if d < away then at, away = i, d end
        end
    end
    return Percent(field, field.x[at], field.y[at])
end

-- fn(cell, its number, the x and y of its middle in yards) for every cell of the farm log (FRV-696; cells = a map's in
-- R.farm.cells) whose middle lies within 150 yards of a place of the field, in yards
function FM.FarmCellsNear(field, x, y, cells, fn)
    local grid = FM.FARM_GRID
    local w, h = field.w / grid, field.h / grid -- a cell's yards
    for row = math_max(0, math_floor((y - YARDS) / h)), math_min(grid - 1, math_floor((y + YARDS) / h)) do
        for col = math_max(0, math_floor((x - YARDS) / w)), math_min(grid - 1, math_floor((x + YARDS) / w)) do
            local id = row * grid + col
            local cell, cx, cy = cells[id], (col + 0.5) * w, (row + 0.5) * h
            if type(cell) == "table" and (cx - x) ^ 2 + (cy - y) ^ 2 <= YARDS ^ 2 then fn(cell, id, cx, cy) end
        end
    end
end

-- Your kills in an area (FRV-702): the cells of the farm log (FRV-696) whose middle lies inside its circle. log = {
-- cells = the zone's map in R.farm.cells, names = in R.farm.cellNames } or nil. Returns { [NPC ID] = { k = kills, t =
-- seconds } } and the subzone most of all the kills there have (nil: none was named)
function FM.FarmAreaCells(area, log)
    local mobs, byName, best = {}, {}, nil
    local cells = type(log) == "table" and log.cells
    if type(cells) ~= "table" then return mobs, nil end
    local names = type(log.names) == "table" and log.names or {}
    local field = area.field
    FM.FarmCellsNear(field, field.x[area.at], field.y[area.at], cells, function(cell, id)
        local text, kills = names[id], 0
        for npc, entry in pairs(cell) do
            local key, k = tonumber(npc), type(entry) == "table" and tonumber(entry.k) or 0
            if key and k > 0 then
                local sum = mobs[key] or { k = 0, t = 0 }
                mobs[key] = sum
                sum.k, sum.t, kills = sum.k + k, sum.t + (tonumber(entry.t) or 0), kills + k
            end
        end
        if kills > 0 and type(text) == "string" and text ~= "" then
            byName[text] = (byName[text] or 0) + kills
        end
    end)
    for text, kills in pairs(byName) do
        if not best or kills > byName[best] or (kills == byName[best] and text < best) then best = text end
    end
    return mobs, best
end

-- The mobs worth killing in an area. mobOf(npc): what Farm's pass knows of a mob, { perKill, luckKill, kph = the pace at
-- its level } or nil (nothing: it counts as worth 0, as one with a route of its own: route, FRV-703). The sets are the
-- most valuable mob, the best two, ... until all;
-- the most gold an hour decides, and the largest set within 10% of it is the one. A set's pace: the mean seconds a kill
-- of its points at their mobs' own pace, the walk on top (over 30 yards to the nearest of its points on average, at 7
-- yards a second), at most 12 kills an hour per point while every mob of it has real spawn points (FM.FarmSpawnCap).
-- elites: the Elites checkbox is on, so nothing is taken off for danger. log: your kills in the zone (FM.FarmAreaCells):
-- 30 minutes of the mobs worth killing inside the circle are the pace there, whatever the model says (FRV-702). Returns {
-- area, mobs = { { npc, n = its points, value }, ... } the most valuable first, killed = how many of them are worth
-- killing, points = theirs, value and luck (a kill), kph, gph, modelKph (the modelled pace), measured = { k, t, kph, counts
-- = it is the pace } or nil without a kill of yours, yards (the mean way to the next), capped, danger = { n = points of
-- hostile elites, npcs = { ids }, clear = the share of the pace it leaves } or nil, x, y = Spot's, place = the subzone
-- of your kills there, else the compass direction }, nil when nothing there is worth a kill
function FM.FarmAreaPlan(area, mobOf, elites, log)
    local xs, ys, npcOf = area.field.x, area.field.y, area.field.npc
    local mobs, by = {}, {}
    for _, i in ipairs(area.list) do
        local npc = npcOf[i]
        local mob = by[npc]
        if not mob then
            local row = mobOf(npc)
            if row and row.route then row = nil end
            mob = { npc = npc, n = 0, at = {}, value = row and row.perKill or 0, luck = row and row.luckKill or 0,
                kph = row and row.kph or 0 }
            by[npc] = mob
            mobs[#mobs + 1] = mob
        end
        mob.n = mob.n + 1
        mob.at[mob.n] = i
    end
    table_sort(mobs, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.npc < b.npc
    end)
    local set, gap, n = {}, {}, 0 -- the set's points and the square of each one's way to the nearest other
    local value, luck, seconds, cap = 0, 0, 0, 0
    -- what a solo player can pull without an elite: the share of the area's points clear of them, the elites' own among all
    local clear = 1
    if area.elites and not elites then
        clear = 0
        for _, i in ipairs(area.list) do
            if not area.near[i] then clear = clear + 1 end
        end
        clear = clear / (#area.list + #area.elites)
    end
    local sets, most = {}, 0
    for k, mob in ipairs(mobs) do
        if mob.value <= 0 or mob.kph <= 0 then break end
        for _, i in ipairs(mob.at) do
            local x, y, nearest = xs[i], ys[i], math_huge
            for s = 1, n do
                local d = (xs[set[s]] - x) ^ 2 + (ys[set[s]] - y) ^ 2
                if d < nearest then nearest = d end
                if d < gap[s] then gap[s] = d end
            end
            n = n + 1
            set[n], gap[n] = i, nearest
        end
        value, luck = value + mob.n * mob.value, luck + mob.n * mob.luck
        seconds = seconds + mob.n * 3600 / mob.kph
        local own = FM.FarmSpawnCap(mob.npc, mob.n)
        cap = cap and own and cap + own or nil -- one mob without real spawn points: no limit known
        local way = 0
        for s = 1, n do way = way + math_min(ALONE, gap[s] ^ 0.5) end
        way = way / n
        local pace = 3600 / (seconds / n + math_max(0, way - REACH) / SPEED)
        local capped = cap ~= nil and cap < pace
        if capped then pace = cap end
        if cap or n >= SIGHTED then
            sets[#sets + 1] = { area = area, mobs = mobs, killed = k, points = n, value = value / n, luck = luck / n,
                kph = pace, gph = pace * value / n, yards = way, capped = capped }
            most = math_max(most, sets[#sets].gph)
        end
    end
    local best
    for _, set_ in ipairs(sets) do
        if set_.gph > 0 and set_.gph >= SAME * most then best = set_ end
    end
    if not best then return nil end
    -- the pace: the model's share clear of the elites, or your own there
    local own, place = FM.FarmAreaCells(area, log)
    local kills, time = 0, 0
    for k = 1, best.killed do
        local sum = own[mobs[k].npc]
        if sum then kills, time = kills + sum.k, time + sum.t end
    end
    best.modelKph = best.kph * clear
    best.kph = best.modelKph
    if kills > 0 and time > 0 then
        best.measured = { k = kills, t = time, kph = kills / (time / 3600), counts = time >= MEASURED_FROM }
        if best.measured.counts then best.kph = best.measured.kph end
    end
    if best.kph <= 0 then return nil end
    best.gph = best.kph * best.value
    best.x, best.y = Spot(best)
    best.place = place or FM.FarmCompass(best.x, best.y)
    -- the elites you came for (the Elites checkbox) are no danger of the place
    local farmed, seen, danger = {}, {}, { n = 0, npcs = {}, clear = clear }
    for k = 1, best.killed do farmed[mobs[k].npc] = true end
    for _, e in ipairs(area.elites or {}) do
        if not farmed[e.npc] then
            danger.n = danger.n + 1
            if not seen[e.npc] then
                seen[e.npc] = true
                danger.npcs[#danger.npcs + 1] = e.npc
            end
        end
    end
    table_sort(danger.npcs)
    if danger.n > 0 then best.danger = danger end
    return best
end

-- How many points the mobs worth killing of an area row have
local function KilledPoints(row)
    local all = 0
    for _, mob in ipairs(row.mobs) do
        if mob.killed then all = all + mob.n end
    end
    return all
end

-- What a kill of an area row has of a field of its mobs' rows (coins, loot, ...) on average: the mobs worth killing by
-- their share of the points
function FM.FarmAreaMean(row, field)
    local sum, all = 0, KilledPoints(row)
    for _, mob in ipairs(row.mobs) do
        if mob.killed then sum = sum + (mob.row[field] or 0) * mob.n / all end
    end
    return sum
end

-- The items a kill of an area row gives on average (list = "parts", "skinParts" or "luckParts" of its mobs' rows): each
-- item once, the mobs worth killing weighted by their share of the points, the most gold first. Each as the tooltip reads
-- a mob's part (trade/Farm.lua Part): { key, rate (units a kill), value, per (gold a kill), part = the mob's that gives
-- most of it, and where the market's depth cuts one of them cut, perDay, hours, units (what a session here brings) }
function FM.FarmAreaParts(row, list)
    local out, byKey, all = {}, {}, KilledPoints(row)
    for _, mob in ipairs(row.mobs) do
        for _, part in ipairs(mob.killed and mob.row[list] or {}) do
            local e = byKey[part.key]
            if not e then
                e = { key = part.key, rate = 0, per = 0, most = -1, average = true } -- average: of no mob's own rate
                byKey[part.key] = e
                out[#out + 1] = e
            end
            local per = part.per * mob.n / all
            e.rate, e.per = e.rate + part.rate * mob.n / all, e.per + per
            if per > e.most then e.most, e.part, e.value = per, part, part.value end
            e.average = e.average and part.average or nil
            if part.cut then e.cut, e.perDay, e.hours = true, part.perDay, part.hours end
        end
    end
    for _, e in ipairs(out) do
        if e.cut then e.units = e.rate * (row.kph or 0) * (e.hours or 1) end
    end
    table_sort(out, function(a, b)
        if a.per ~= b.per then return a.per > b.per end
        return a.key < b.key
    end)
    return out
end

-- The row of one group of plans with the same mobs worth killing, the best one first
local function AreaRow(id, group, mobOf)
    local plan = group[1]
    local field = plan.area.field
    local row = { area = true, id = id, zoneId = field.zone, uiMap = field.map, x = plan.x, y = plan.y, place = plan.place,
        mobs = {}, killed = plan.killed, perKill = plan.value, luckKill = plan.luck, kph = plan.kph, gph = plan.gph,
        luck = plan.luck * plan.kph, yards = plan.yards, spawnCapped = plan.capped or nil, spots = #group, centres = {},
        kills = 0, paceOwn = true, paceSame = true, worth = "yours", danger = plan.danger, modelKph = plan.modelKph,
        measured = plan.measured, paceHere = plan.measured and plan.measured.counts or nil }
    for i, p in ipairs(group) do row.centres[i] = { x = p.x, y = p.y, gph = p.gph, place = p.place } end
    local main
    for k, mob in ipairs(plan.mobs) do
        local of = mobOf(mob.npc)
        local entry = { npc = mob.npc, name = of and of.mobName, n = mob.n, share = mob.n / #plan.area.list,
            killed = k <= plan.killed, row = of }
        row.mobs[k] = entry
        if entry.killed then
            if not main or entry.n > main.n then main = entry end
            row.minL, row.maxL = math_min(row.minL or of.minL, of.minL), math_max(row.maxL or of.maxL, of.maxL)
            row.elite = row.elite or of.elite or nil
            row.kills = row.kills + (of.kills or 0)
            row.worth = FM.FarmWeaker(row.worth, of.worth) -- whose numbers: as weak as the weakest of them
            row.paceOwn, row.paceSame = row.paceOwn and of.paceOwn == true, row.paceSame and of.paceSame == true
            if of.paceFrom then
                row.paceFrom = math_min(row.paceFrom or of.paceFrom, of.paceFrom)
                row.paceTo = math_max(row.paceTo or of.paceTo, of.paceTo)
            end
        end
    end
    row.conf = FM.FarmConf({ worth = row.worth, paceOwn = row.paceOwn, paceHere = row.paceHere, area = true })
    row.mainMob = main.row.mobName
    row.mobName = row.place .. ", " .. row.mainMob -- the tooltip's title, the arrow's and the chat's name of it
    row.paperGph = row.kph * FM.FarmAreaMean(row, "paperKill")
    local parts, skins = FM.FarmAreaParts(row, "parts"), FM.FarmAreaParts(row, "skinParts")
    local best = parts[1]
    if skins[1] and (not best or skins[1].per > best.per) then best = skins[1] end
    row.key = best and best.key or main.row.key
    return row
end

-- A group of plans with the same mobs worth killing, best first, cut where your own pace makes one of them another row
-- (FRV-702): the modelled ones are one row, each measured one joins a row while its gold an hour is within 1% of that
-- row's and is then the one it shows, else it is a row of its own. Returns { { id, plans... }, ... }; the first keeps the
-- group's ID, the others have their place behind it
local function SplitMeasured(group)
    local out, modelled = {}, { id = group.id }
    for _, plan in ipairs(group) do
        if not (plan.measured and plan.measured.counts) then modelled[#modelled + 1] = plan end
    end
    if modelled[1] then out[1] = modelled end
    for _, plan in ipairs(group) do
        if plan.measured and plan.measured.counts then
            local home
            for _, row in ipairs(out) do
                if not home and math.abs(plan.gph - row[1].gph) <= ALIKE * row[1].gph then home = row end
            end
            if not home then
                home = { id = out[1] and string.format("%s@%.1f,%.1f", group.id, plan.x, plan.y) or group.id }
                out[#out + 1] = home
            end
            table.insert(home, home[1] and home[1].measured and home[1].measured.counts and #home + 1 or 1, plan)
        end
    end
    return out
end

-- The rows of the plans (FM.FarmAreaPlan): areas of one zone with the same mobs worth killing are one row, with the best
-- one's numbers (a mob with fewer than 1 in 10 of the points worth killing makes no other row), but for the ones whose
-- pace you measured (SplitMeasured). Areas with elites and
-- without stay apart: one is a warning, the other is not. mobOf as above. Returns the rows, most gold an hour first:
-- { area = true, id, zoneId, uiMap, x, y (percent), place ("north-east" or the subzone), mainMob (the one with most
-- points of those worth killing), mobName ("north-east, Wildbreath Chimaerok"), mobs = { { npc, n, share, killed, row =
-- the mob's and name = its name, both nil when it is worth nothing } ... } the most valuable first, those with a route of
-- their own last, killed, minL, maxL,
-- elite, perKill, luckKill, kph, gph, paperGph (with every unit at the AH price), luck (an hour), yards, spawnCapped,
-- spots, centres = { { x, y, gph, place } ... } best first, kills (yours), worth, paceOwn, paceSame, paceFrom, paceTo,
-- modelKph, measured, paceHere = your own pace there is the row's, conf, key (its best item), danger (the plan's) }
function FM.FarmAreaRows(plans, mobOf)
    local groups, byId = {}, {}
    for i, plan in ipairs(plans) do
        local ids = {}
        for k = 1, plan.killed do
            if plan.mobs[k].n >= STRAY * plan.points then ids[#ids + 1] = plan.mobs[k].npc end
        end
        table_sort(ids)
        local id = plan.area.field.zone .. ":" .. table_concat(ids, ",") .. (plan.danger and "!" or "")
        local group = byId[id]
        if not group then
            group = { id = id }
            byId[id] = group
            groups[#groups + 1] = group
        end
        group[#group + 1] = plan
        plan.order = i -- of two as good the one found first
    end
    local rows = {}
    for _, group in ipairs(groups) do
        table_sort(group, function(a, b)
            if a.gph ~= b.gph then return a.gph > b.gph end
            return a.order < b.order
        end)
        for _, part in ipairs(SplitMeasured(group)) do rows[#rows + 1] = AreaRow(part.id, part, mobOf) end
    end
    table_sort(rows, function(a, b)
        if a.gph ~= b.gph then return a.gph > b.gph end
        return a.id < b.id
    end)
    return rows
end

---------------------------------------------------------------- the tab's views of the rows (FRV-701)

-- "By zone": one row per zone out of the area rows: the best one's fields with zoneRow = true, spots = the zone's areas,
-- near = how many of them come within 80% of the best, second = the gold an hour of its second-best spot (0 without one).
-- Ordered by that: a zone with one good spot is worth less than one where you can go on when somebody else is there.
-- Rows of another kind (herb nodes, dungeons) have no spots and are left out
function FM.FarmZoneRows(rows)
    local byZone, out = {}, {}
    for _, row in ipairs(rows) do
        if row.area and row.gph then
            local zone = byZone[row.zoneId]
            if not zone then
                zone = { spots = {} }
                byZone[row.zoneId] = zone
                out[#out + 1] = zone
            end
            if not zone.best or row.gph > zone.best.gph then zone.best = row end
            for _, centre in ipairs(row.centres) do zone.spots[#zone.spots + 1] = centre.gph end
        end
    end
    for i, zone in ipairs(out) do
        local row = {}
        for k, v in pairs(zone.best) do row[k] = v end
        table_sort(zone.spots, function(a, b) return a > b end)
        row.zoneRow, row.id, row.spots = true, "zone:" .. row.zoneId, #zone.spots
        row.second, row.near = zone.spots[2] or 0, 0
        for _, gph in ipairs(zone.spots) do
            if gph >= ZONE_NEAR * row.gph then row.near = row.near + 1 end
        end
        out[i] = row
    end
    table_sort(out, FM.FarmZoneBefore)
    return out
end

-- Whether a row's pace is measured at its very place (FRV-702, the filter "Only what I measured"): an area with 30
-- minutes of your kills, a herb node or an ore vein with your gathers an hour, your runs of a dungeon (FRV-704)
function FM.FarmMeasured(row)
    return row.paceHere == true or (row.node ~= nil and not row.noRate) or row.run ~= nil
end

-- The order of two zones by Gold/h: the second-best spot's, then the best one's
function FM.FarmZoneBefore(a, b)
    if a.second ~= b.second then return a.second > b.second end
    if a.gph ~= b.gph then return a.gph > b.gph end
    return a.zoneId < b.zoneId
end

-- The text a row is found by (the tab's search) and sorted by where nothing else decides: its place, its zone and the
-- name of every mob in it, of another kind of row its name and its zone. Kept on the row: a pass makes new ones
function FM.FarmRowText(row)
    if not row.text then
        local out = { row.area and row.place or row.mobName or "", row.zone or "" }
        for _, mob in ipairs(row.area and row.mobs or {}) do out[#out + 1] = mob.name or "" end
        row.text = table_concat(out, " ")
    end
    return row.text
end

-- The mobs worth killing of an area row as its Mobs column names them: the ones with the most points first, up to three
-- names while they fit (a name more only within `width` letters), then how many more: "Deadwood Den Watcher, +2"
function FM.FarmMobsText(row, width)
    local mobs = {}
    for _, mob in ipairs(row.mobs) do
        if mob.killed then mobs[#mobs + 1] = mob end
    end
    table_sort(mobs, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.npc < b.npc
    end)
    local text, shown = mobs[1] and (mobs[1].name or "?") or "?", 1
    for i = 2, math_min(3, #mobs) do
        local longer = text .. ", " .. (mobs[i].name or "?")
        if #longer > width then break end
        text, shown = longer, i
    end
    if #mobs > shown then return text .. ", +" .. (#mobs - shown), #mobs end
    return text, #mobs
end

-- The centre of a row to go to: the one nearest to you while you stand in its zone (x, y in percent of its map, w and h
-- its yards), else its best one
function FM.FarmNearestSpot(row, x, y, w, h)
    local centres = row.centres or {}
    if #centres < 2 or not (x and y) then return centres[1] end
    w, h = w or 1, h or 1
    local best, away
    for _, centre in ipairs(centres) do
        local d = ((centre.x - x) * w) ^ 2 + ((centre.y - y) * h) ^ 2
        if not away or d < away then best, away = centre, d end
    end
    return best
end
