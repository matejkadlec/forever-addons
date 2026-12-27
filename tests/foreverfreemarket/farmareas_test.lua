-- ForeverFreeMarket trade/FarmAreas.lua: the Farm tab's farming areas (FRV-700) and its views of them (FRV-701).
-- Rules:
--   * an area is the circle of 150 yards around a point that holds the most points not in another area yet, at least 8; a
--     mob counts in every area by its points there; the search in buckets finds what a search over every pair finds
--   * the mobs worth killing: the sets are the most valuable mob, the best two, ...; the largest one within 10% of the
--     best gold an hour. A set that holds a new mob (no limit by spawn points) counts from 5 points
--   * pace: the mobs' own, slower by the walk over 30 yards to the next point at 7 yards a second, at most 12 an hour per
--     point while all its mobs have real spawn points (NPC IDs under 200000)
--   * hostile elites in the circle or within 40 yards of it take their share of the pace, not with the Elites checkbox;
--     an elite 10 levels below you is none
--   * areas of a zone with the same mobs worth killing are one row (a mob with under 1 in 10 of those points makes no
--     difference), with and without elites apart
--   * your own kills in the farm log's cells whose middle is inside the circle (FRV-702): 30 minutes of the mobs worth
--     killing there are the area's pace in place of all of the above; such an area leaves a row of several spots unless
--     its gold an hour is within 1% of theirs; the subzone most of all the kills there have is the area's name
--   * routes (FRV-703, trade/FarmRoutes.lua): an elite with real spawn points that no area's circle holds in numbers (8
--     points of elites, its own among them) is no mob of the areas: a row of its own, in the zone with most of its points.
--     Its pace is at most its points x what a respawn gives back: 10 minutes, or the middle one of 5+ gaps (1 to 30
--     minutes) between your kills at one of its points, the shortest of them
--   * By zone: one row per zone, its best area, ordered by the zone's second-best spot; the arrow goes to the nearest spot

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "scan/FarmLog.lua",
    "scan/GatherLog.lua", "trade/MiningData.lua", "trade/FarmPlayers.lua", "trade/FarmAreas.lua",
    "trade/FarmRoutes.lua", "trade/FarmQuestie.lua", "trade/Farm.lua" }

local function Load(files)
    return (H.LoadAddon("addons/ForeverFreeMarket", files or FILES))
end

local function Near(actual, expected, what, off)
    H.eq(type(actual) == "number" and math.abs(actual - expected) < (off or 0.001), true, what .. ": " .. tostring(actual))
end

-- A zone of 2000 x 2000 yards: percent = yards / 20
local SIDE = 2000
local function Field(FM, zone) return FM.FarmField(zone or 616, SIDE, SIDE) end

-- n points of a mob in rows of `wide` from (x, y) yards on, `step` yards apart
local function Put(FM, field, npc, n, x, y, step, wide)
    for i = 0, n - 1 do
        FM.FarmFieldPoint(field, npc, (x + i % wide * step) / SIDE * 100, (y + math.floor(i / wide) * step) / SIDE * 100)
    end
end

-- The areas of fields, searched as the pass does it: step by step
local function Search(FM, ...)
    for _, unit in ipairs(FM.FarmFieldUnits({ ... })) do unit() end
end

-- What the pass knows of a mob: 75 kills an hour unless given
local function Mob(name, value, extra)
    local row = { mobName = name, perKill = value, luckKill = 0, kph = 75, minL = 57, maxL = 58, worth = "estimate", kills = 0,
        parts = {}, skinParts = {}, luckParts = {}, paceOwn = true, paceKill = value, paperKill = value, key = "1" }
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end

local function Rows(FM, fields, mobs, elites, log)
    local function MobOf(npc) return mobs[npc] end
    local plans = {}
    for _, field in ipairs(fields) do
        for _, area in ipairs(field.areas) do plans[#plans + 1] = FM.FarmAreaPlan(area, MobOf, elites, log) end
    end
    return FM.FarmAreaRows(plans, MobOf), plans
end

local function Killed(row)
    local names = {}
    for _, mob in ipairs(row.mobs) do
        if mob.killed then names[#names + 1] = mob.row.mobName end
    end
    return table.concat(names, ", ")
end

---------------------------------------------------------------- the areas of a zone like Mount Hyjal

local FEL, HOUND, STALKER, COURIER = 230001, 230002, 230003, 230004
local HYJAL = { [FEL] = Mob("Fel Beast", 2300), [HOUND] = Mob("Defiling Hound", 1700), [STALKER] = Mob("Fel Stalker", 2300) }

local function Hyjal(FM)
    local field = Field(FM)
    Put(FM, field, FEL, 20, 300, 300, 20, 5) -- two equal fel areas
    Put(FM, field, FEL, 20, 300, 1000, 20, 5)
    Put(FM, field, HOUND, 20, 1000, 300, 20, 5) -- the hound field
    Put(FM, field, STALKER, 8, 1000, 1000, 60, 3) -- the mixed area: few fel beasts far apart among hounds
    Put(FM, field, HOUND, 20, 1010, 1010, 20, 5)
    Put(FM, field, FEL, 20, 1700, 300, 20, 5) -- a fel area with elites beside it
    for i = 0, 4 do FM.FarmFieldElite(field, COURIER, (1800 + i) / SIDE * 100, (300 + i * 15) / SIDE * 100) end
    Search(FM, field)
    return field
end

H.test("farm areas: Mount Hyjal's fel areas above the mixed area and the hounds, equal ones one row (FRV-700)", function()
    local FM = Load()
    local rows = Rows(FM, { Hyjal(FM) }, HYJAL)
    local seen = {}
    for i, row in ipairs(rows) do seen[i] = Killed(row) .. " x" .. row.spots .. (row.danger and " elites" or "") end
    H.same(seen, { "Fel Beast x2", "Fel Stalker x1", "Defiling Hound x1", "Fel Beast x1 elites" }, "best first")
    local fel, mixed, hounds, elites = rows[1], rows[2], rows[3], rows[4]
    H.same({ fel.kph, fel.gph, fel.perKill, #fel.centres }, { 75, 172500, 2300, 2 }, "a pure fel area: the mobs' own pace, every centre kept")
    Near(mixed.yards, 60, "the mixed area's fel beasts stand 60 yards apart")
    Near(mixed.kph, 3600 / (48 + 30 / 7), "30 yards too many at 7 yards a second on 48 seconds a kill")
    H.eq(mixed.kph < fel.kph and mixed.gph < fel.gph, true, "slower than the pure one")
    H.same({ mixed.mobs[2].row.mobName, mixed.mobs[2].killed, mixed.mobs[2].n }, { "Defiling Hound", false, 20 }, "its hounds are skipped")
    Near(mixed.mobs[1].share, 8 / 28, "shares of every point there")
    H.eq(hounds.gph, 127500, "17s a kill")
    H.same({ elites.danger.n, elites.danger.npcs }, { 5, { COURIER } }, "the elites beside the last one")
    H.eq(elites.gph < fel.gph and elites.gph > 0, true, "listed, below the same area without them")
    Near(elites.kph, 75 * elites.danger.clear, "by the share of it that is clear")
end)

H.test("farm areas: with the Elites checkbox elites take nothing off and are still named (FRV-700)", function()
    local FM = Load()
    local rows = Rows(FM, { Hyjal(FM) }, HYJAL, true)
    local danger
    for _, row in ipairs(rows) do danger = row.danger and row or danger end
    H.same({ danger.gph, danger.danger.clear, danger.danger.n }, { 172500, 1, 5 }, "the gold of any other fel area")
    -- the elites are what you farm there: no danger of the place
    local field = Field(FM)
    Put(FM, field, COURIER, 10, 300, 300, 20, 5)
    for i = 0, 9 do FM.FarmFieldElite(field, COURIER, (300 + i % 5 * 20) / SIDE * 100, (300 + math.floor(i / 5) * 20) / SIDE * 100) end
    Search(FM, field)
    local own = Rows(FM, { field }, { [COURIER] = Mob("Blackthorne Courier", 9000, { kph = 25, elite = true }) }, true)[1]
    H.same({ own.mobName, own.danger, own.elite }, { "north-west, Blackthorne Courier", nil, true }, "they are the mobs worth killing")
end)

H.test("farm areas: which elites are a danger (FRV-700)", function()
    local FM = Load()
    H.same({ FM.FarmEliteDanger(1, 60, 60), FM.FarmEliteDanger(2, 55, 60), FM.FarmEliteDanger(1, 51, 60) }, { true, true, true }, "elite, rare elite")
    H.same({ FM.FarmEliteDanger(1, 50, 60), FM.FarmEliteDanger(0, 60, 60), FM.FarmEliteDanger(4, 60, 60), FM.FarmEliteDanger(1, nil, 60) },
        { false, false, false, false }, "10 levels below you, no elite, a rare, a level nobody knows")
    -- out of reach: 40 yards past the circle
    local field = Field(FM)
    Put(FM, field, FEL, 20, 300, 300, 20, 5)
    FM.FarmFieldElite(field, COURIER, 700 / SIDE * 100, 300 / SIDE * 100)
    Search(FM, field)
    H.eq(Rows(FM, { field }, HYJAL)[1].danger, nil, "an elite 300 yards away")
end)

---------------------------------------------------------------- routes (FRV-703)

local DEVILSAUR, GIANT, SHAMAN, SEEN = 6498, 7428, 7439, 230010
local ELITES = { [DEVILSAUR] = true, [GIANT] = true, [SHAMAN] = true, [SEEN] = true }
local function IsElite(npc) return ELITES[npc] == true end

H.test("farm routes: an elite no area holds in numbers is a route, one whose points form an area is none (FRV-703)", function()
    local FM = Load()
    local field, other = Field(FM, 490), Field(FM, 618)
    Put(FM, field, HOUND, 20, 300, 300, 20, 5)
    Put(FM, field, DEVILSAUR, 1, 340, 340, 1, 1) -- one among the hounds, two where nothing else stands
    Put(FM, field, DEVILSAUR, 1, 1000, 1000, 1, 1)
    Put(FM, field, DEVILSAUR, 1, 1800, 300, 1, 1)
    Put(FM, field, SEEN, 2, 1800, 1800, 20, 2) -- a new mob of Forever: somebody saw it there
    Put(FM, other, DEVILSAUR, 2, 300, 1800, 300, 2)
    Put(FM, other, GIANT, 5, 300, 300, 20, 5) -- a camp of two kinds, 5 and 3 points
    Put(FM, other, SHAMAN, 3, 300, 340, 20, 5)
    Put(FM, other, SHAMAN, 1, 1800, 1800, 20, 5)
    Search(FM, field, other)
    local routes = FM.FarmRoutes({ field, other }, IsElite)
    local ids = {}
    for npc in pairs(routes) do ids[#ids + 1] = npc end
    H.same(ids, { DEVILSAUR }, "the giants' camp is an area, a mob only seen has no spawn points")
    local route = routes[DEVILSAUR]
    H.same({ route.zone, #route.points, route.field == field }, { 490, 3, true }, "where most of its points are")
    local places = {}
    for i, spot in ipairs(FM.FarmRouteSpots(route)) do places[i] = string.format("%.0f,%.0f %s", spot.x, spot.y, spot.place) end
    H.same(places, { "17,17 north-west", "50,50 centre", "90,15 north-east" }, "its points")
    -- the area it stands in farms the hounds alone, whatever a devilsaur is worth
    local mobs = { [HOUND] = HYJAL[HOUND], [DEVILSAUR] = Mob("Devilsaur", 90000, { kph = 18, elite = true, route = true }) }
    local row = Rows(FM, { field }, mobs, true)[1]
    H.same({ Killed(row), row.gph, row.elite }, { "Defiling Hound", 127500, nil }, "no devilsaur among the mobs worth killing")
    H.same({ row.mobs[2].name, row.mobs[2].killed, row.mobs[2].n }, { "Devilsaur", false, 1 }, "its tooltip still has it")
    mobs[DEVILSAUR] = Mob("Devilsaur", 3000, { kph = 18, elite = true })
    H.eq(Killed(Rows(FM, { field }, mobs, true)[1]), "Devilsaur, Defiling Hound", "an area's elite would be one of them")
end)

-- Your kills of the devilsaur at places of the field (yards), each with its times, as the farm log's cells of one map
local function Kills(FM, places)
    local cells = {}
    for _, p in ipairs(places) do
        local cell = FM.FarmCell(p[1] / SIDE * 1000, p[2] / SIDE * 1000)
        cells[cell] = cells[cell] or {}
        cells[cell][tostring(DEVILSAUR)] = { k = #p[3], t = 0, at = p[3] }
    end
    return cells
end
-- n times from t on, gap seconds apart
local function Times(t, n, gap)
    local out = {}
    for i = 0, n - 1 do out[i + 1] = t + i * gap end
    return out
end

H.test("farm routes: at most every point once in a respawn, 10 minutes or your usual gap at one of them (FRV-703)", function()
    local FM = Load()
    local field = Field(FM, 490)
    Put(FM, field, DEVILSAUR, 1, 310, 310, 1, 1)
    Put(FM, field, DEVILSAUR, 1, 1010, 1010, 1, 1)
    Put(FM, field, DEVILSAUR, 1, 1810, 310, 1, 1)
    Search(FM, field)
    local route = FM.FarmRoutes({ field }, IsElite)[DEVILSAUR]
    local function Pace(places, kph)
        local row = { kph = kph or 60 }
        FM.FarmRoutePace(row, route, places and Kills(FM, places))
        return row
    end
    local row = Pace(nil)
    H.same({ row.kph, row.routeMax, row.routeKph, row.routeCapped, row.respawn, row.respawnGaps }, { 18, 18, 60, true, 600, nil },
        "3 points, each back after 10 minutes: 18 an hour")
    row = Pace(nil, 12)
    H.same({ row.kph, row.routeMax, row.routeCapped }, { 12, 18, nil }, "a slower pace of yours stays")
    row = Pace({ { 310, 310, Times(1000, 6, 240) } })
    H.same({ row.kph, row.respawn, row.respawnGaps, row.routeCapped }, { 45, 240, 5, true }, "5 gaps of 4 minutes: 45 an hour")
    H.eq(Pace({ { 310, 310, Times(1000, 5, 240) } }).kph, 18, "4 gaps say nothing yet")
    -- a walk of its own: killed in two cells near the point, one after the other
    row = Pace({ { 290, 310, { 1000, 1480, 1960 } }, { 350, 330, { 1240, 1720, 2200 } } })
    H.same({ row.respawn, row.respawnGaps }, { 240, 5 }, "two cells of one point")
    H.eq(Pace({ { 310, 310, { 1000, 1480, 1960 } }, { 1010, 1010, { 1240, 1720, 2200 } } }).respawn, 600, "not two points' kills together")
    -- an hour's pause and two kills in half a minute are no gaps; the middle of the others
    row = Pace({ { 310, 310, { 1000, 1030, 1270, 1570, 5200, 5440, 5680, 6280 } } })
    H.same({ row.respawn, row.respawnGaps }, { 240, 5 }, "240, 300, 240, 240 and 600 seconds: 240")
    row = Pace({ { 310, 310, Times(1000, 7, 500) }, { 1010, 1010, Times(1000, 7, 300) } })
    H.same({ row.respawn, row.respawnGaps, row.kph }, { 300, 6, 36 }, "the point where you came back the soonest")
    H.eq(Pace({ { 700, 1500, Times(1000, 9, 240) } }).respawn, 600, "kills away from its points")
    H.eq(Pace({ { 310, 310, { "x", 5, true } } }).respawn, 600, "a broken list")
    -- two of its points beside each other take turns: their gaps are no respawn
    Put(FM, field, DEVILSAUR, 1, 400, 310, 1, 1)
    route = FM.FarmRoutes({ field }, IsElite)[DEVILSAUR]
    H.same({ #route.points, Pace({ { 310, 310, Times(1000, 8, 120) } }).respawn }, { 4, 600 }, "two spawns in one place")
end)

---------------------------------------------------------------- the search

H.test("farm areas: a mob in two areas counts in both; too few or too far points form none (FRV-700)", function()
    local FM = Load()
    local field = Field(FM)
    Put(FM, field, FEL, 10, 300, 300, 20, 5)
    Put(FM, field, FEL, 12, 1500, 1500, 20, 4)
    Put(FM, field, HOUND, 12, 1500, 1580, 20, 4)
    Put(FM, field, STALKER, 7, 300, 1500, 20, 4) -- 7 in one place
    for i = 0, 8 do Put(FM, field, STALKER, 1, 100 + i * 200, 900, 1, 1) end -- 9 in a line, 200 yards apart
    Search(FM, field)
    local n = {}
    for i, area in ipairs(field.areas) do n[i] = #area.list end
    H.same(n, { 24, 10 }, "two areas, the fullest first")
    local rows, plans = Rows(FM, { field }, HYJAL)
    local points = {}
    for i, plan in ipairs(plans) do
        for _, mob in ipairs(plan.mobs) do
            if mob.npc == FEL then points[i] = mob.n end
        end
    end
    H.same({ points, #rows, rows[1].spots }, { { 12, 10 }, 1, 2 }, "the fel beasts by their points in each, two spots of one row")
    Put(FM, field, STALKER, 1, -20, 300, 1, 1)
    FM.FarmFieldPoint(field, STALKER, -1, -1)
    FM.FarmFieldPoint(field, STALKER, "x", 5)
    H.eq(field.n, 50, "a point off the map or without numbers is none")
end)

-- The areas of a search that looks at every pair of points: the rule as it is written
local function PlainSearch(field)
    local taken, out = {}, {}
    while true do
        local best, at, most = 7, nil, nil
        for i = 1, field.n do
            if not taken[i] then
                local list = {}
                for j = 1, field.n do
                    if not taken[j] and (field.x[i] - field.x[j]) ^ 2 + (field.y[i] - field.y[j]) ^ 2 <= 150 ^ 2 then list[#list + 1] = j end
                end
                if #list > best then best, at, most = #list, i, list end
            end
        end
        if not at then return out end
        for _, j in ipairs(most) do taken[j] = true end
        out[#out + 1] = { at = at, list = most }
    end
end

H.test("farm areas: the search in buckets and steps finds the areas of a plain one (FRV-700)", function()
    local FM = Load()
    local seed = 7
    local function Random(n) -- the same numbers on every run
        seed = (seed * 16807) % 2147483647
        return seed % n
    end
    local all = 0
    for round = 1, 12 do
        local field = FM.FarmField(round, 900 + Random(800), 600 + Random(900))
        for _ = 1, 60 + Random(160) do FM.FarmFieldPoint(field, 1 + Random(5), Random(1001) / 10, Random(1001) / 10) end
        Search(FM, field)
        local plain, found = PlainSearch(field), {}
        for i, area in ipairs(field.areas) do found[i] = { at = area.at, list = area.list } end
        H.same(found, plain, "round " .. round)
        all = all + #plain
    end
    H.eq(all > 30, true, "with areas to find: " .. all)
end)

---------------------------------------------------------------- the mobs worth killing and their pace

H.test("farm areas: old mobs give 12 kills an hour per spawn point, new ones no limit from 5 sightings on (FRV-700)", function()
    local FM = Load()
    local OLD = 7440
    local function Area(npc, n)
        local field = Field(FM)
        Put(FM, field, npc, n, 300, 300, 20, 5)
        Put(FM, field, 999, 10, 300, 360, 20, 5) -- others, worth nothing
        Search(FM, field)
        return Rows(FM, { field }, { [npc] = Mob("Den Watcher", 2300) })[1]
    end
    local old, new = Area(OLD, 5), Area(FEL, 5)
    H.same({ old.kph, old.spawnCapped, old.gph }, { 60, true, 138000 }, "5 spawn points: 60 an hour")
    H.same({ new.kph, new.spawnCapped }, { 75, nil }, "5 places a new mob was seen at: your pace")
    H.eq(Area(FEL, 4), nil, "4 of them are no farm")
    H.same({ Area(OLD, 1).kph, #old.mobs, old.mobs[2].row }, { 12, 2, nil }, "one spawn point still gives its 12; the others have no value")
end)

H.test("farm areas: of two sets as good the larger one, so a mob worth nearly as much is not passed by (FRV-700)", function()
    local FM = Load()
    local field = Field(FM)
    Put(FM, field, FEL, 10, 300, 300, 20, 5)
    Put(FM, field, STALKER, 10, 300, 340, 20, 5)
    Search(FM, field)
    local mobs = { [FEL] = Mob("Chimaerok", 2500), [STALKER] = Mob("Steelbear", 2200) }
    local row = Rows(FM, { field }, mobs)[1]
    H.same({ Killed(row), row.perKill }, { "Chimaerok, Steelbear", 2350 }, "94% of the chimaeroks alone")
    mobs[STALKER].perKill = 1900
    row = Rows(FM, { field }, mobs)[1]
    H.same({ Killed(row), row.perKill }, { "Chimaerok", 2500 }, "88%: passed by")
    H.eq(Rows(FM, { field }, {})[1], nil, "nothing worth a kill: no row")
end)

H.test("farm areas: a stray mob makes no other row, another mob does (FRV-700)", function()
    local FM = Load()
    local field = Field(FM)
    Put(FM, field, FEL, 20, 300, 300, 20, 5)
    Put(FM, field, FEL, 20, 1000, 300, 20, 5)
    Put(FM, field, STALKER, 1, 1000, 400, 20, 5) -- 1 of 21
    Put(FM, field, FEL, 10, 300, 1000, 20, 5)
    Put(FM, field, STALKER, 10, 300, 1040, 20, 5)
    Search(FM, field)
    local rows = Rows(FM, { field }, HYJAL)
    local seen = {}
    for i, row in ipairs(rows) do seen[i] = row.spots .. " " .. Killed(row) end
    table.sort(seen)
    H.eq(#rows, 2, "two kinds of place: " .. table.concat(seen, " | "))
    H.eq(seen[2]:sub(1, 1), "2", "the stray one's area is a spot of the pure one's row")
end)

H.test("farm areas: an area is named by its part of the map or by the subzone of your kills there (FRV-700)", function()
    local FM = Load()
    H.same({ FM.FarmCompass(10, 10), FM.FarmCompass(90, 50), FM.FarmCompass(50, 90), FM.FarmCompass(50, 50) },
        { "north-west", "east", "south", "centre" }, "the compass")
    local field = Field(FM)
    Put(FM, field, FEL, 20, 300, 300, 20, 5)
    Search(FM, field)
    local function MobOf(npc) return HYJAL[npc] end
    -- (FRV-702: the text most of the kills there have, until 1.193 the one most spawn points have)
    local north, south, far = FM.FarmCell(165, 165), FM.FarmCell(165, 185), FM.FarmCell(500, 500)
    local log = { cells = { [north] = { [FEL .. ""] = { k = 5, t = 200 } }, [south] = { ["77"] = { k = 9, t = 300 } },
        [far] = { [FEL .. ""] = { k = 90, t = 3000 } } },
        names = { [north] = "Shrine of Aessina", [south] = "The Scorched Grove", [far] = "Elsewhere" } }
    local plan = FM.FarmAreaPlan(field.areas[1], MobOf, false, log)
    H.eq(plan.place, "The Scorched Grove", "the subzone most of your kills there have, whatever you killed")
    log.cells[north][FEL .. ""].k = 9
    H.eq(FM.FarmAreaPlan(field.areas[1], MobOf, false, log).place, "Shrine of Aessina", "of two with as many the first by name")
    log.names = { [far] = "Elsewhere" }
    H.eq(FM.FarmAreaPlan(field.areas[1], MobOf, false, log).place, "north-west", "kills without a name: the compass")
    Near(plan.x, 17, "its middle mob, in percent", 1)
    H.eq(FM.FarmAreaPlan(field.areas[1], MobOf, false, {}).place, "north-west", "without one the compass")
end)

H.test("farm areas: a map without a size gives no area and no error (FRV-700)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.C_Map = env.C_Map or {}
    env.C_Map.GetMapWorldSize = function(map)
        if map == 1 then return 4000, 2700 elseif map == 2 then return 0, 0 elseif map == 3 then error("no such map") end
    end
    H.same({ FM.FarmMapYards(1) }, { 4000, 2700 }, "a map")
    H.same({ FM.FarmMapYards(2), FM.FarmMapYards(3), FM.FarmMapYards(4), FM.FarmMapYards(nil) }, {}, "0, an error, nothing, no map")
    env.C_Map.GetMapWorldSize = nil
    H.eq(FM.FarmMapYards(1), nil, "a client without it")
    H.same(FM.FarmFieldUnits({}), {}, "no zone: nothing to search")
end)

---------------------------------------------------------------- what a row says

H.test("farm areas: a row's items and sums are its mobs' by their points, its source the weakest (FRV-700)", function()
    local FM = Load()
    local field = Field(FM)
    Put(FM, field, FEL, 15, 300, 300, 20, 5)
    Put(FM, field, STALKER, 5, 300, 360, 20, 5)
    Search(FM, field)
    local function Part(key, rate, value, extra)
        local part = { key = key, rate = rate, value = value, per = rate * value }
        for k, v in pairs(extra or {}) do part[k] = v end
        return part
    end
    local mobs = {
        [FEL] = Mob("Fel Beast", 2000, { worth = "yours", kills = 40, coins = 100, parts = { Part("8170", 1, 1000), Part("7", 0.1, 500) },
            luckKill = 400, luckParts = { Part("50", 0.004, 100000) } }),
        [STALKER] = Mob("Fel Stalker", 2000, { coins = 500, minL = 55, parts = { Part("8170", 2, 1000, { cut = true, perDay = 40, hours = 2, units = 300 }) },
            luckKill = 0 }) }
    local row = Rows(FM, { field }, mobs)[1]
    H.same({ row.conf, row.kills, row.minL, row.maxL, row.key }, { "estimate", 40, 55, 58, "8170" }, "one estimate makes it one")
    Near(FM.FarmAreaMean(row, "coins"), 200, "15 x 1s and 5 x 5s")
    local parts = FM.FarmAreaParts(row, "parts")
    H.same({ #parts, parts[1].key, parts[1].rate, parts[1].per, parts[1].value }, { 2, "8170", 1.25, 1250, 1000 }, "the leather of both once")
    H.same({ parts[1].cut, parts[1].perDay, parts[1].units }, { true, 40, 1.25 * 75 * 2 }, "what a session here brings of it")
    H.eq(parts[2].cut, nil, "the other one is not cut")
    Near(row.luck, 400 * 0.75 * 75, "the luck of an hour")
    Near(FM.FarmAreaParts(row, "luckParts")[1].rate, 0.003, "the rare drop's chance a kill there")
    -- of your average only when no mob there has a rate of its own for it (FRV-741)
    H.eq(FM.FarmAreaParts(row, "luckParts")[1].average, nil, "a mob's own rate")
    for _, mob in ipairs(row.mobs) do
        for _, part in ipairs(mob.row.luckParts) do part.average = true end
    end
    H.eq(FM.FarmAreaParts(row, "luckParts")[1].average, true, "your average's")
    H.eq(FM.FarmMobsText(row, 40), "Fel Beast, Fel Stalker", "the most common first")
    H.eq(FM.FarmMobsText(row, 15), "Fel Beast, +1", "a name that does not fit is counted")
end)

---------------------------------------------------------------- your own kills in an area (FRV-702)

-- A meadow of 20 beasts worth 2000 (and 5 hounds worth 100) around (350, 350) yards, its model 75 kills an hour; a cell is
-- 40 yards wide. Kills(list): the farm log's cells out of { x, y (yards), npc, kills, seconds }
local function Meadow(FM, field, x, y)
    Put(FM, field, FEL, 20, x, y, 20, 5)
    Put(FM, field, HOUND, 5, x, y + 90, 20, 5)
end
local MEADOW_MOBS = { [FEL] = Mob("Fel Beast", 2000, { worth = "yours" }), [HOUND] = Mob("Hound", 100, { worth = "yours" }) }
local function Kills(FM, list)
    local cells = {}
    for _, e in ipairs(list) do
        local cell = FM.FarmCell(e[1] / SIDE * 1000, e[2] / SIDE * 1000)
        cells[cell] = cells[cell] or {}
        cells[cell][tostring(e[3])] = { k = e[4], t = e[5] }
    end
    return { cells = cells }
end

H.test("farm areas: your kills of the cells inside the circle, by mob (FRV-702)", function()
    local FM = Load()
    local field = Field(FM)
    Meadow(FM, field, 300, 300)
    Search(FM, field)
    H.eq(#field.areas, 1, "one area")
    local area = field.areas[1]
    local cx, cy = field.x[area.at], field.y[area.at]
    -- the cells around the centre: one whose middle is 120 yards away, one 170 yards away but with a corner inside
    local function Middle(v) return (math.floor(v / 40) + 0.5) * 40 end
    local near, out = { Middle(cx + 100), Middle(cy) }, { Middle(cx), Middle(cy + 172) }
    H.eq(((near[1] - cx) ^ 2 + (near[2] - cy) ^ 2) ^ 0.5 <= 150, true, "inside")
    H.eq(((out[1] - cx) ^ 2 + (out[2] - cy) ^ 2) ^ 0.5 > 150 and ((out[2] - 20 - cy) ^ 2) ^ 0.5 < 150, true, "its middle outside, an edge inside")
    local mobs = FM.FarmAreaCells(area, Kills(FM, { { cx, cy, FEL, 30, 1000 }, { near[1], near[2], FEL, 10, 500 },
        { near[1], near[2], HOUND, 4, 100 }, { out[1], out[2], FEL, 500, 9000 }, { 1900, 1900, FEL, 500, 9000 } }))
    H.same(mobs, { [FEL] = { k = 40, t = 1500 }, [HOUND] = { k = 4, t = 100 } }, "summed over its cells alone")
    H.same({ FM.FarmAreaCells(area, nil), FM.FarmAreaCells(area, {}), FM.FarmAreaCells(area, { cells = "broken" }) }, { {}, {}, {} },
        "nothing logged, or nothing to read")
    H.same({ FM.FarmAreaCells(area, { cells = { [FM.FarmCell(cx / 2, cy / 2)] = { [tostring(FEL)] = "x", a = { k = 1 }, ["5"] = { t = 3 } } } }) },
        { {} }, "broken entries")
end)

H.test("farm areas: 30 minutes of the mobs worth killing are the area's pace, less are only told (FRV-702)", function()
    local FM = Load()
    local field = Field(FM)
    Meadow(FM, field, 300, 300)
    Search(FM, field)
    local function Row(list, elites) return (Rows(FM, { field }, MEADOW_MOBS, elites, Kills(FM, list))[1]) end
    local row = Row({ { 350, 350, FEL, 72, 3540 }, { 350, 350, HOUND, 300, 600 } })
    H.eq(row.killed, 1, "the hounds are skipped")
    Near(row.kph, 72 / 3540 * 3600, "72 kills in 59 minutes, the skipped hounds not among them")
    Near(row.gph, row.kph * 2000, "its gold an hour at that pace")
    Near(row.modelKph, 75, "and the modelled pace beside it")
    H.same({ row.paceHere, row.measured.k, row.measured.t, row.conf }, { true, 72, 3540, "yours" }, "yours")
    row = Row({ { 350, 350, FEL, 29, 720 } })
    Near(row.kph, 75, "12 minutes: the model")
    H.same({ row.paceHere, row.measured.counts, row.conf }, { nil, false, "estimate" }, "an estimate with what it has so far")
    Near(row.measured.kph, 145, "29 kills in 12 minutes")
    row = Row({ { 1500, 1500, FEL, 72, 3540 } })
    H.same({ row.kph, row.measured }, { 75, nil }, "kills elsewhere: nothing")
    Near(Row({ { 350, 350, FEL, 30, 1800 } }).kph, 60, "from 30 minutes on")
    -- the elites beside it take their share of the model only: your pace was measured among them
    for i = 0, 4 do FM.FarmFieldElite(field, 900, (300 + i * 20) / SIDE * 100, 470 / SIDE * 100) end
    field.areas = {}
    Search(FM, field)
    row = Row({ { 350, 350, FEL, 72, 3540 } })
    H.eq(row.danger ~= nil and row.danger.clear < 1, true, "elites at its edge")
    Near(row.kph, 72 / 3540 * 3600, "the measured pace as it is")
    Near(row.modelKph, 75 * row.danger.clear, "the model with their share off")
end)

H.test("farm areas: a measured spot leaves the row of several spots unless it brings as much (FRV-702)", function()
    local FM = Load()
    local field = Field(FM)
    for i = 0, 2 do Meadow(FM, field, 300 + i * 600, 300) end -- three meadows alike
    Search(FM, field)
    local function Shown(list)
        local out = {}
        for i, row in ipairs(Rows(FM, { field }, MEADOW_MOBS, false, Kills(FM, list))) do
            out[i] = string.format("%d spots, %.0f an hour%s", row.spots, row.kph, row.paceHere and ", measured" or "")
        end
        return table.concat(out, "; ")
    end
    H.eq(Shown({}), "3 spots, 75 an hour", "one row for the three")
    H.eq(Shown({ { 350, 350, FEL, 50, 3600 } }), "2 spots, 75 an hour; 1 spots, 50 an hour, measured", "a slower one is a row of its own")
    H.eq(Shown({ { 350, 350, FEL, 100, 3600 } }), "1 spots, 100 an hour, measured; 2 spots, 75 an hour", "so is a faster one")
    H.eq(Shown({ { 350, 350, FEL, 75, 3600 } }), "3 spots, 75 an hour, measured", "one that brings as much stays, and shows first")
    H.eq(Shown({ { 350, 350, FEL, 50, 3600 }, { 950, 350, FEL, 100, 3600 }, { 1550, 350, FEL, 100, 3600 } }),
        "2 spots, 100 an hour, measured; 1 spots, 50 an hour, measured", "two measured alike are one row")
    local ids = {}
    for _, row in ipairs(Rows(FM, { field }, MEADOW_MOBS, false, Kills(FM, { { 350, 350, FEL, 50, 3600 }, { 950, 350, FEL, 100, 3600 } }))) do
        H.eq(ids[row.id], nil, "each row an ID of its own")
        ids[row.id] = true
    end
    H.eq(ids["616:" .. FEL], true, "the spots without a pace of yours keep the row's")
end)

---------------------------------------------------------------- the tab's views (FRV-701)

local function AreaRow(zone, zoneId, place, gphs, mobs)
    local centres = {}
    for i, gph in ipairs(gphs) do centres[i] = { x = 10 * i, y = 50, gph = gph, place = place } end
    local list = {}
    for i, name in ipairs(mobs or { "Wolf" }) do list[i] = { npc = i, n = 10 - i, name = name, killed = i == 1 } end
    return { area = true, id = zoneId .. ":" .. place, zone = zone, zoneId = zoneId, place = place, gph = gphs[1], spots = #gphs,
        centres = centres, mobs = list, key = "1", mainMob = list[1].name, x = 10, y = 50 }
end

H.test("farm by zone: ordered by the second-best spot, with how many come within 80% of the best (FRV-701)", function()
    local FM = Load()
    local rows = {
        AreaRow("Blasted Lands", 4, "north", { 300 }),
        AreaRow("Mount Hyjal", 616, "centre", { 200, 190 }), AreaRow("Mount Hyjal", 616, "west", { 180, 165, 100 }),
        AreaRow("Silithus", 1377, "east", { 210, 120 }), AreaRow("Azshara", 16, "south", { 90 }),
        { node = "1618", zone = "Elwynn Forest", uiMap = 1429, gph = 500, mobName = "Peacebloom" },
        { dungeon = true, zone = "Scholomance", zoneId = 2057, noRate = true, mobName = "Necromancer" },
    }
    local zones = FM.FarmZoneRows(rows)
    local seen = {}
    for i, z in ipairs(zones) do seen[i] = string.format("%s %d/%d %d %d", z.zone, z.near, z.spots, z.gph, z.second) end
    H.same(seen, { "Mount Hyjal 4/5 200 190", "Silithus 1/2 210 120", "Blasted Lands 1/1 300 0", "Azshara 1/1 90 0" },
        "a zone with one great spot comes after those with a second one; no row for nodes and dungeons")
    H.same({ zones[1].place, zones[1].zoneRow, zones[1].id }, { "centre", true, "zone:616" }, "its best area, with an ID of its own")
    H.eq(rows[2].zoneRow, nil, "the area's own row is left as it is")
end)

H.test("farm arrow: the nearest of a row's spots while you are in its zone, else the best (FRV-701)", function()
    local FM = Load()
    local row = AreaRow("Mount Hyjal", 616, "west", { 200, 190, 180 }) -- at x = 10, 20, 30 percent
    row.centres[3].y = 10
    H.eq(FM.FarmNearestSpot(row), row.centres[1], "somewhere else: the best")
    H.eq(FM.FarmNearestSpot(row, 22, 50, 4000, 2700), row.centres[2], "beside the second")
    -- 10 percent of the width are 400 yards here, 35 of the height 94: the third is nearer than the second
    H.eq(FM.FarmNearestSpot(row, 30, 45, 4000, 270), row.centres[3], "by yards, not by percent")
    H.eq(FM.FarmNearestSpot(row, 30, 45, 4000, 2700), row.centres[2], "with a map as high as it is")
end)

H.test("farm table: Zone, By zone and the search over the rows (FRV-701)", function()
    local files = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/",
        "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/FarmAreas.lua", "ui/Filters.lua", H.MARKET_TABLE }
    local FM = Load(files)
    FM.InitializeSavedData()
    FM.farm = { questie = true, rows = {
        AreaRow("Blasted Lands", 4, "north", { 300 }, { "Black Slayer", "Scorpok Stinger" }),
        AreaRow("Mount Hyjal", 616, "centre", { 200, 190 }, { "Hyjal Bear" }),
        { node = "1618", key = "2447", zone = "Elwynn Forest", uiMap = 1429, gph = 500, mobName = "Peacebloom" },
        { dungeon = true, key = "1", zone = "Scholomance", zoneId = 2057, noRate = true, perKill = 5, mobName = "Necromancer" } } }
    local function Order(search)
        local out = {}
        for i, row in ipairs(FM.TableRowsOf("farm", search or "")) do out[i] = row.zone end
        return table.concat(out, ", ")
    end
    local set = FM.TableFilters("farm")
    H.eq(Order(), "Elwynn Forest, Blasted Lands, Mount Hyjal, Scholomance", "every kind of row by its gold an hour")
    H.eq(Order("scorpok"), "Blasted Lands", "a mob to skip finds its area too")
    H.eq(Order("NORTH"), "Blasted Lands", "the place")
    H.eq(Order("hyjal"), "Mount Hyjal", "the zone")
    set.farmByZone = true
    H.eq(Order(), "Mount Hyjal, Blasted Lands", "by the second-best spot, areas only")
    H.eq(Order("slayer"), "Blasted Lands", "the zones of the areas found")
    set.farmZone = "Mount Hyjal"
    H.eq(Order(), "Mount Hyjal", "one zone")
    set.farmByZone = false
    H.eq(Order(), "Mount Hyjal", "its areas")
    set.farmZone = "Scholomance"
    H.eq(Order(), "Scholomance", "a dungeon")
    local names = {}
    for i, c in ipairs(FM.FarmZoneChoices()) do names[i] = c.text end
    H.same(names, { "All zones", "Blasted Lands", "Elwynn Forest", "Mount Hyjal", "Scholomance" }, "the choices")
    -- only the rows with your own pace at their place (FRV-702)
    set.farmZone, set.farmMeasured = "", true
    H.eq(Order(), "Elwynn Forest", "a herb node's is yours, no area's yet")
    FM.farm.rows[2].paceHere = true
    H.eq(Order(), "Elwynn Forest, Mount Hyjal", "the area you farmed for 30 minutes")
    set.farmByZone = true
    H.eq(Order(), "Mount Hyjal", "by zone: its zone")
    set.farmByZone, FM.farm.rows[2].paceHere, FM.farm.rows[3].noRate = false, nil, true
    H.eq(Order(), "", "a node without a pace is not measured either")
    H.eq(FM.TableEmptyText("farm"), "Everything here is hidden by your filters: Only what I measured.", "which the empty list says")
    set.farmMeasured, FM.farm.rows[3].noRate = false, nil
    set.farmZone = "Winterspring"
    H.eq(#FM.FarmZoneChoices(), 6, "the zone chosen stays a choice without a row")
    H.eq(Order(), "", "and hides the others")
    H.eq(FM.TableEmptyText("farm"), "Everything here is hidden by your filters: Zone.", "which the empty list says")
    -- a sticky window finds its row whatever the view is
    local ids = {}
    for _, row in ipairs(FM.TableTabRows("farm")) do ids[row.id or row.zone] = true end
    H.same({ ids["616:centre"], ids["zone:616"], ids["Elwynn Forest"] }, { true, true, true }, "areas, zones and the others")
end)

H.test("farm tooltip: an area's measured and modelled pace, or what it has so far (FRV-702)", function()
    local FM = Load({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Legacy.lua",
        "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/FarmPlayers.lua", "trade/FarmAreas.lua",
        "trade/FarmQuestie.lua", "trade/Farm.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local function Text(fields)
        local r = AreaRow("Mount Hyjal", 616, "centre", { 150000 }, { "Hyjal Bear" })
        r.mobs[1].row = Mob("Hyjal Bear", 2000, { dropSource = "your kills", coins = 0, loot = 0 })
        r.minL, r.maxL, r.perKill, r.kph, r.modelKph, r.paceOwn, r.paceSame = 57, 58, 2000, 70, 70, true, true
        r.paceFrom, r.paceTo, r.conf, r.luck, r.mobName = 56, 60, "estimate", 0, "centre, Hyjal Bear"
        for k, v in pairs(fields or {}) do r[k] = v end
        local out = {}
        for i, line in ipairs(FM.TableUI.RowLines({ farm = true }, r)) do
            out[i] = (line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        end
        return table.concat(out, "\n")
    end
    local function Has(text, part, what) H.eq(text:find(part, 1, true) ~= nil, true, what .. ": " .. text) end
    local here = Text({ kph = 73.2, paceHere = true, conf = "yours", measured = { k = 72, t = 3540, kph = 73.2, counts = true } })
    Has(here, "Measured:  73 kills an hour over 59 minutes here", "your pace there")
    Has(here, "Modelled:  70  your pace for level 56 to 60", "beside the model and what it is made of")
    H.eq(here:find("Confidence", 1, true), nil, "your own numbers need no word")
    H.eq(here:find("Kills per hour", 1, true), nil, "no third pace")
    local few = Text({ measured = { k = 6, t = 749, kph = 28.8, counts = false } })
    Has(few, "Kills per hour:  70  your pace for level 56 to 60", "the model")
    Has(few, "Measured so far:  29 an hour over 12 minutes (not counted yet)", "what it has so far")
    Has(few, "Confidence:  Estimate  your pace at their level, until 30 minutes of kills here", "your drops at a modelled pace")
    H.eq(Text({ measured = { k = 1, t = 20, kph = 180, counts = false } }):find("Measured", 1, true), nil, "a first kill is no pace")
    H.eq(Text():find("Measured", 1, true), nil, "none")
end)
