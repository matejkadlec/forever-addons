local _, FM = ...

-- Run log (FRV-704): what a dungeon brings you alone, for the Farm tab's Dungeons rows. A dungeon's value is a whole run's:
-- its time from the door back to the door, with every coin and item looted inside.
--   * a run starts when you come into a dungeon (GetInstanceInfo's type "party", so no raid and no battleground) without a
--     group, and ends when you leave it. Somebody in your group at any moment of the stay: no run (group play, shared loot)
--   * a death does not end it: out as a ghost and back in is the same run, with the way back in its time; a spirit healer
--     ends it at the moment you left
--   * a /reload inside goes on with it (the open run is saved). Logging out inside drops it: nobody knows how long you were
--     away, and it is no run from the door. Logged in inside, the next one starts at the door again
--   * a stay under 3 minutes is none: a look inside, a vendor, the wrong door
--   * the loot is what the farm log reads (scan/FarmLog.lua FM.RunLoot): each corpse and skin once; and what its objects
--     held (FM.RunObject), chests, herbs and veins, a chest opened again not twice
-- The client has one instance ID for a dungeon with several wings (Dire Maul, the Scarlet Monastery): their runs are one
-- list.
--
-- R.runs = { [character key] = { open = the run you are on or nil: { id = instance ID, n = the dungeon's name, t = its
--   start, left = when you left it as a ghost, nil inside, c = coins, d = { [itemKey] = units } },
--   done = { [instance ID] = { n = name, l = { { t = start, s = seconds, c = coins, d = { [itemKey] = units } }, ... the
--   newest last, 20 at most } } } } }
--
-- Reading (pure, tests/foreverfreemarket/runlog_test.lua): FM.RunSums(list, valueOf), FM.RunsPerHour(seconds),
-- FM.RunRows(runs, valueOf): the rows of the Farm tab

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_max = math.max
local math_min = math.min
local table_sort = table.sort

local SHORTEST = 180  -- seconds: a shorter stay is no run
local KEPT = 20       -- runs kept per dungeon and character
local ROW_FROM = 2    -- runs before a dungeon has a row: one says nothing about the next
local PER_HOUR = 5    -- new instances the game lets you enter an hour
local RESET = 60      -- seconds between two runs: out, reset, in
local SETTLE = 2      -- seconds after leaving until the client surely knows whether you are a ghost

FM.RUN_LOG = { KEPT = KEPT, PER_HOUR = PER_HOUR }

---------------------------------------------------------------- recording

local asGhost = false -- you left the dungeon you were in last as a ghost and are not alive outside since
local held = {}       -- objects looted this session: GUID -> true; a vein's only while its window is open

local function Dead()
    local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
    return not FM.IsSecret(dead) and dead == true
end

local function InGroup()
    local group = IsInGroup and IsInGroup()
    return FM.IsSecret(group) or (group and true or false) -- one nobody can read is no solo run
end

-- The dungeon you stand in: its instance ID and name; nil outside, in a raid or a battleground, or while the client does
-- not say
local function Dungeon()
    local inside, kind
    if IsInInstance then inside, kind = IsInInstance() end
    if FM.IsSecret(inside) or FM.IsSecret(kind) or not inside or kind ~= "party" or not GetInstanceInfo then return nil end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    if FM.IsSecret(name) or FM.IsSecret(id) or type(id) ~= "number" or type(name) ~= "string" or name == "" then return nil end
    return id, name
end

-- The logged-in character's part of the log, nil before its first run: no empty table is saved, a bucket of a realm the
-- client had not named yet would count as holding data (core/Realm.lua STRAY_MARKET)
local function Mine()
    local r = FM.R()
    local mine = r and type(r.runs) == "table" and r.runs[FM.PlayerName()]
    return type(mine) == "table" and mine or nil
end

-- The run under way is none
local function Drop(mine)
    mine.open = nil
    if not mine.done then FM.R().runs[FM.PlayerName()] = nil end
end

local function Start(id, name)
    local r, me = FM.R(), FM.PlayerName()
    if type(r.runs) ~= "table" then r.runs = {} end
    if type(r.runs[me]) ~= "table" then r.runs[me] = {} end
    r.runs[me].open = { id = id, n = name, t = FM.Now(), c = 0, d = {} }
end

-- The run is over, at the moment you left
local function Finish(mine)
    local run = mine.open
    local seconds = (run.left or FM.Now()) - run.t
    if seconds < SHORTEST then return Drop(mine) end
    mine.open = nil
    if type(mine.done) ~= "table" then mine.done = {} end
    local dungeon = mine.done[run.id]
    if type(dungeon) ~= "table" then
        dungeon = { l = {} }
        mine.done[run.id] = dungeon
    end
    dungeon.n = run.n
    dungeon.l[#dungeon.l + 1] = { t = run.t, s = seconds, c = run.c, d = run.d }
    while #dungeon.l > KEPT do table.remove(dungeon.l, 1) end
    FM.runsBooked = (FM.runsBooked or 0) + 1 -- new data for the Farm tab (trade/Farm.lua FarmDataMoved)
end

-- Outside with a run open: over, unless you are a ghost on your way back
local function Settle()
    if Dungeon() then return end
    local mine = Mine()
    asGhost = Dead()
    if mine and mine.open and not asGhost then Finish(mine) end
end

local function SettleSoon()
    C_Timer.After(SETTLE, function()
        local ok, err = pcall(Settle)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end

-- A loading screen is over: login = the character's first, reload = after a /reload
local function OnWorld(login, reload)
    if not FM.R() then return end
    local id, name = Dungeon()
    local mine = Mine()
    local open = mine and mine.open
    if login == true then
        -- logged out inside or as a ghost on the way back: dropped. One you had left alive waited only for Settle
        if open and open.left and not id and not Dead() then
            Finish(mine)
        elseif open then
            Drop(mine)
        end
        asGhost = not id and Dead()
    elseif not id then
        if open then
            open.left = open.left or FM.Now()
            SettleSoon()
        end
        asGhost = Dead()
    else
        if open and InGroup() then
            Drop(mine)
        elseif open and open.id == id and (not open.left or asGhost) then
            open.left = nil -- back from the graveyard, or a /reload
        else
            if open then Finish(mine) end -- left alive and in again before Settle looked
            -- in as a ghost without an open run: what is left of a dungeon is no run of its own
            if reload ~= true and not asGhost and not InGroup() then Start(id, name) end
        end
        asGhost = false
    end
end

-- Somebody is in your group: the run you are on is none. One you had left alive was over before
local function OnGroup()
    local mine = Mine()
    if not (mine and mine.open and InGroup()) then return end
    if mine.open.left and not Dead() then Finish(mine) else Drop(mine) end
end

-- The run you are on, nil without one
local function Open()
    local mine = Mine()
    local open = mine and mine.open
    return open and not open.left and open or nil
end

-- What the farm log booked of one corpse or skin
function FM.RunLoot(coins, items)
    local open = Open()
    if not open then return end
    open.c = open.c + coins
    for key, n in pairs(items) do open.d[key] = (open.d[key] or 0) + n end
end

-- What an object held: a chest counts the first time it is opened, a vein with every hit (each its own window)
function FM.RunObject(guid, object, coins, items)
    if held[guid] or not Open() then return end
    held[guid] = (FM.VEINS and FM.VEINS[tonumber(object) or 0]) and "vein" or true
    FM.RunLoot(coins, items)
end

local function Safely(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

FM.On("PLAYER_ENTERING_WORLD", Safely(OnWorld))
FM.On("GROUP_ROSTER_UPDATE", Safely(OnGroup))
FM.On("PLAYER_UNGHOST", SettleSoon) -- alive again, at a spirit healer perhaps
FM.On("PLAYER_ALIVE", SettleSoon)
FM.On("LOOT_CLOSED", function()
    for guid, what in pairs(held) do
        if what == "vein" then held[guid] = nil end
    end
end)

---------------------------------------------------------------- reading

-- The middle of a sorted list's values, of an even one between the two
local function Median(list, of)
    local n = #list
    if n % 2 == 1 then return of(list[(n + 1) / 2]) end
    return (of(list[n / 2]) + of(list[n / 2 + 1])) / 2
end

-- Runs of a dungeon put together: list = its saved runs, valueOf(key) = one unit of an item. Returns { n, seconds (the
-- median), value (the median run's gold), mean (what they brought on average), coins and items = { [key] = units } of the
-- median run (of an even number of runs the two in the middle, half of each), runs = { { t, s, value } ... } the newest
-- first }
function FM.RunSums(list, valueOf)
    local runs = {}
    for _, run in ipairs(list) do
        local value = tonumber(run.c) or 0
        for key, n in pairs(type(run.d) == "table" and run.d or {}) do value = value + n * (valueOf(key) or 0) end
        runs[#runs + 1] = { t = run.t, s = run.s, value = value, of = run }
    end
    local sums = { n = #runs, mean = 0, coins = 0, items = {}, runs = runs }
    if sums.n == 0 then return sums end
    for _, run in ipairs(runs) do sums.mean = sums.mean + run.value / sums.n end
    table_sort(runs, function(a, b) return a.s < b.s end)
    sums.seconds = Median(runs, function(run) return run.s end)
    table_sort(runs, function(a, b)
        if a.value ~= b.value then return a.value < b.value end
        return a.t < b.t
    end)
    sums.value = Median(runs, function(run) return run.value end)
    local half = sums.n / 2
    local middle = sums.n % 2 == 1 and { runs[half + 0.5] } or { runs[half], runs[half + 1] }
    for _, run in ipairs(middle) do
        sums.coins = sums.coins + (tonumber(run.of.c) or 0) / #middle
        for key, n in pairs(type(run.of.d) == "table" and run.of.d or {}) do
            sums.items[key] = (sums.items[key] or 0) + n / #middle
        end
    end
    table_sort(runs, function(a, b) return a.t > b.t end)
    return sums
end

-- Runs an hour: one takes its time and a minute to reset the dungeon, and the game lets you into 5 an hour
function FM.RunsPerHour(seconds)
    return math_min(PER_HOUR, 3600 / (seconds + RESET))
end

-- The Farm tab's rows of a character's runs (runs = its part of R.runs): one per dungeon with 2 runs or more. perKill =
-- the median run's gold, kph = runs an hour; luck = what the runs brought on average above the median one, an hour
-- (luckKill a run): one good drop in 20 runs. parts = the items of the median run { key, rate = units, value, per }, the
-- most gold first
function FM.RunRows(runs, valueOf)
    local rows = {}
    for id, dungeon in pairs(type(runs) == "table" and type(runs.done) == "table" and runs.done or {}) do
        local list = type(dungeon) == "table" and type(dungeon.l) == "table" and dungeon.l or {}
        if #list >= ROW_FROM then
            local sums = FM.RunSums(list, valueOf)
            local kph = FM.RunsPerHour(sums.seconds)
            local row = { run = sums, id = id, zone = dungeon.n or "?", mobName = "your " .. sums.n .. " runs", kills = sums.n,
                perKill = sums.value, kph = kph, gph = kph * sums.value, luckKill = math_max(0, sums.mean - sums.value),
                conf = "yours", parts = {}, key = "0" }
            row.luck = kph * row.luckKill
            for key, n in pairs(sums.items) do
                local value = valueOf(key) or 0
                row.parts[#row.parts + 1] = { key = key, rate = n, value = value, per = n * value }
            end
            table_sort(row.parts, function(a, b)
                if a.per ~= b.per then return a.per > b.per end
                return a.key < b.key
            end)
            if row.parts[1] then row.key = row.parts[1].key end
            rows[#rows + 1] = row
        end
    end
    return rows
end
