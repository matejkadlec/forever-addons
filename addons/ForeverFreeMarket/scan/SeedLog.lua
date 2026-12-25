local _, FM = ...

-- Seed log (FRV-526): your plants and combines of herb seeds, recorded by ForeverFreeMarket itself. What a planted seed
-- grows and what a combine gives is decided on the server and published nowhere, so a seed's worth (trade/Seeds.lua,
-- FRV-528) and its later measurement (FRV-530) rest on your own results.
--   * a plant: the player's own cast of a "Plant Seeds" spell (UNIT_SPELLCAST_SUCCEEDED on a frame of its own for
--     "player"; a secret spell ID is skipped), the tier by the spell (PLANT_SPELLS: the cast and the item's use spell
--     of each tier); a second one of the same tier within SAME_PLANT seconds is the same plant. Saved as an open plant
--     with its time, tier, map, place and character, so it survives a reload
--   * its result: a herb the gather log (scan/GatherLog.lua) books RESULT_FROM to RESULT_TO after the plant on the
--     same map within RESULT_RANGE yards (C_Map.GetMapWorldSize; RANGE_NO_SIZE tenths of a percent when the map's size
--     is unknown), or a loot window whose source is one of the 27 "grown herb" creatures (GROWN_HERBS: the client holds
--     both forms, which one the server uses is not verified in game). The nearest open plant gets its items (the newest
--     of a tie: a second seed replaces the first in a Greenhouse), and the gather's line gets the flag FM.GATHER_PLANT.
--     An open plant without a result RESULT_TO after it closes as one that gave nothing
--   * a combine: the cast of a "Hybridize Seeds" spell (COMBINE_SPELLS; Scarce seeds are barred): the counts of the
--     five items (the four seeds and Ruined Herb Seeds) in your bags at its UNIT_SPELLCAST_START (at its success when
--     no start was seen) and at the first BAG_UPDATE_DELAYED after its success that shows something came out give
--     what came out: the change, plus the two seeds of its tier that went in. No change or nothing out within
--     COMBINE_WAIT seconds books nothing (so a cast that gave back exactly its two seeds is never booked: no count
--     changes); casts in a row each close at the next one's start
--
-- R.seeds { "kind,t,tier,char,items", ... }  newest last (a plant is booked when it closes), at most
--   FM.LIMITS.seedMax (1000) lines. kind = FM.SEED_PLANT ("p") or FM.SEED_COMBINE ("c"); t = FM.Now() of the plant or
--   the combine; tier = 1 Commonplace, 2 Uncommon, 3 Unusual, 4 Scarce; char = FM.PlayerName(); items = "key:units"
--   joined by "/", by item ID ("" for a plant that gave nothing)
-- R.seedPlants { "t,tier,map,x,y,char", ... }  the open plants: map = C_Map.GetBestMapForUnit("player"), x, y = the
--   place in tenths of a percent (each "" when unknown), as the gather log saves them

local type = type
local pairs = pairs
local ipairs = ipairs
local next = next
local tonumber = tonumber
local tostring = tostring
local select = select
local math_min = math.min
local math_sqrt = math.sqrt
local string_format = string.format
local table_remove = table.remove
local table_sort = table.sort

local SAME_PLANT = 2                    -- seconds: the cast and the item's use spell of one plant
local RESULT_FROM, RESULT_TO = 7 * 60, 16 * 60 -- a plant's herb: grown after 8 minutes, standing 7 more
local RESULT_RANGE = 30                 -- yards from the plant to where its herb is picked
local RANGE_NO_SIZE = 10                -- tenths of a percent of the map, when the client gives no size
local COMBINE_WAIT = 3                  -- seconds from a combine's success to what came out
local START_KEEP = 10                   -- seconds a combine's start counts stay for its success (a 3 s cast)
local WINDOW_RESULTS = 200              -- the results a reading takes per kind and tier, newest first ...
local WINDOW_DAYS = 90                  -- ... none older than this: a hotfix of the odds washes out
local CHECK_EVERY = 60                  -- seconds between the checks that close plants nobody picked

FM.SEED_PLANT, FM.SEED_COMBINE = "p", "c"
-- The herb seeds by tier (Commonplace, Uncommon, Unusual, Scarce) and what a failed combine leaves
FM.SEED_ITEMS = { "268415", "268416", "268417", "268418" }
FM.SEED_RUINED = "291874"

-- "Plant Seeds" per tier: the cast 1282389 / 1282731 / 1282732 / 1282734 and the items' use spells 1282398 /
-- 1282736 / 1282737 / 1282738 (the client's tables, FRV-517); which of them the live client reports is not verified
local PLANT_SPELLS = { [1282389] = 1, [1282398] = 1, [1282731] = 2, [1282736] = 2, [1282732] = 3, [1282737] = 3,
    [1282734] = 4, [1282738] = 4 }
-- "Hybridize Seeds": two Commonplace, two Uncommon, two Unusual
local COMBINE_SPELLS = { [1282617] = 1, [1282618] = 2, [1282619] = 3 }
-- The 27 "grown herb" creatures (258553, 259198 to 259202, 259206 to 259208, 260117, 260119 to 260135)
local GROWN_HERBS = { [258553] = true, [260117] = true }
for id = 259198, 259202 do GROWN_HERBS[id] = true end
for id = 259206, 259208 do GROWN_HERBS[id] = true end
for id = 260119, 260135 do GROWN_HERBS[id] = true end

-- The five items a combine's counts follow
local COUNTED = { FM.SEED_ITEMS[1], FM.SEED_ITEMS[2], FM.SEED_ITEMS[3], FM.SEED_ITEMS[4], FM.SEED_RUINED }
local counted = {}
for _, key in ipairs(COUNTED) do counted[key] = true end

---------------------------------------------------------------- the log

local function Seeds()
    local r = FM.R()
    if type(r.seeds) ~= "table" then r.seeds = {} end
    return r.seeds
end

local function OpenPlants()
    local r = FM.R()
    if type(r.seedPlants) ~= "table" then r.seedPlants = {} end
    return r.seedPlants
end

-- One line at the end of the log, the oldest beyond the size cap dropped
local function Book(kind, t, tier, char, items)
    local log = Seeds()
    log[#log + 1] = string_format("%s,%d,%d,%s,%s", kind, t, tier, char or "", FM.GatherItemsText(items or {}))
    while #log > FM.LIMITS.seedMax do table_remove(log, 1) end
end

-- One open plant -> { t, tier, map, x, y, char }; nil for a broken one (map, x and y nil when unknown)
local function ParseOpen(text)
    if type(text) ~= "string" then return nil end
    local f = FM.Split(text, ",")
    local t, tier = tonumber(f[1]), tonumber(f[2])
    if not (t and tier) then return nil end
    return { t = t, tier = tier, map = tonumber(f[3]), x = tonumber(f[4]), y = tonumber(f[5]), char = f[6] or "" }
end

-- The plants nobody picked: open longer than RESULT_TO, each booked as a plant that gave nothing
local function CloseExpired(now)
    local open = OpenPlants()
    for i = #open, 1, -1 do
        local p = ParseOpen(open[i])
        if not p then
            table_remove(open, i)
        elseif now - p.t > RESULT_TO then
            table_remove(open, i)
            Book(FM.SEED_PLANT, p.t, p.tier, p.char, {})
        end
    end
end

-- A map's size in yards (C_Map.GetMapWorldSize), nil while the client gives none
local function MapSize(map)
    if not (C_Map and C_Map.GetMapWorldSize) then return nil end
    local ok, w, h = pcall(C_Map.GetMapWorldSize, map)
    if not ok or FM.IsSecret(w) or FM.IsSecret(h) or type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then
        return nil
    end
    return w, h
end

-- The open plant whose herb was picked at time `at` on `map` at (x, y) (tenths of a percent): RESULT_FROM to
-- RESULT_TO after the plant, on the same map, within RESULT_RANGE yards (sizeOf(map) -> width, height in yards; without
-- a size within RANGE_NO_SIZE tenths of a percent); the nearest, the newest of a tie (a second seed replaces the first
-- in a Greenhouse). Returns its index in the list, nil for none; nil also without a map or place
function FM.SeedPlantFor(list, at, map, x, y, sizeOf)
    if not (map and x and y) then return nil end
    local w, h
    if sizeOf then w, h = sizeOf(map) end
    local best, bestD, bestT
    for i, text in ipairs(type(list) == "table" and list or {}) do
        local p = ParseOpen(text)
        if p and p.map == map and p.x and p.y and at - p.t >= RESULT_FROM and at - p.t <= RESULT_TO then
            local d, limit
            if w and h then
                local dx, dy = (x - p.x) / 1000 * w, (y - p.y) / 1000 * h
                d, limit = math_sqrt(dx * dx + dy * dy), RESULT_RANGE
            else
                local dx, dy = x - p.x, y - p.y
                d, limit = math_sqrt(dx * dx + dy * dy), RANGE_NO_SIZE
            end
            if d <= limit and (not best or d < bestD or (d == bestD and p.t >= bestT)) then
                best, bestD, bestT = i, d, p.t
            end
        end
    end
    return best
end

-- A herb picked: the nearest open plant gets its items. Returns true when one did
local function PlantResult(at, map, x, y, items)
    local open = OpenPlants()
    local i = FM.SeedPlantFor(open, at, map, x, y, MapSize)
    if not i then return false end
    local p = ParseOpen(open[i])
    table_remove(open, i)
    Book(FM.SEED_PLANT, p.t, p.tier, p.char, items)
    return true
end

---------------------------------------------------------------- recording

-- The plant of the last cast, against the second event of the same plant: { tier, at = GetTime() }
local lastPlant

local function Plant(tier)
    local at = GetTime()
    if lastPlant and lastPlant.tier == tier and at - lastPlant.at <= SAME_PLANT then return end
    lastPlant = { tier = tier, at = at }
    local now = FM.Now()
    CloseExpired(now)
    local map, x, y = FM.GatherWhere()
    local open = OpenPlants()
    open[#open + 1] = string_format("%d,%d,%s,%s,%s,%s", now, tier, map and tostring(map) or "",
        x and tostring(x) or "", y and tostring(y) or "", FM.PlayerName())
end

-- The gather log booked a line (scan/GatherLog.lua calls it with the log and the line's index): a herb picked where
-- and when an open plant's herb grows is that plant's result, and its line is marked as one (no world node)
function FM.SeedGatherBooked(log, index)
    local text = type(log) == "table" and log[index]
    local g = FM.ParseGather(text)
    if not (g and g.line == FM.GATHER_HERBALISM and g.flag == "") then return end
    CloseExpired(g.t)
    if PlantResult(g.t, g.map, g.x, g.y, g.items) and text:sub(-1) == "," then
        log[index] = text .. FM.GATHER_PLANT -- the line ends with its empty flag field
    end
end

local function Pack(...)
    return { n = select("#", ...), ... }
end

-- A loot source that is a grown herb creature (its GUID's kind and sixth field, the NPC ID)
local function GrownHerb(guid)
    local f = FM.Split(guid, "-")
    return (f[1] == "Creature" or f[1] == "Vehicle") and GROWN_HERBS[tonumber(f[6]) or 0] == true
end

-- The grown herbs booked this session: a loot window can come twice
local booked = {}

-- A loot window with a grown herb creature among its sources: its items are the nearest open plant's result (the gather
-- log books no line for a creature's window)
local function OnLootReady()
    if not (GetNumLootItems and GetLootSourceInfo) then return end
    local n = GetNumLootItems()
    if FM.IsSecret(n) or type(n) ~= "number" or n <= 0 then return end
    local found = {} -- [GUID] = { [key] = units }
    for slot = 1, n do
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        local key = not FM.IsSecret(link) and FM.KeyFromLink(link) or nil
        if key then
            local sources = Pack(pcall(GetLootSourceInfo, slot))
            for i = 2, sources[1] and sources.n or 0, 2 do
                local guid, qty = sources[i], sources[i + 1]
                if type(guid) == "string" and not FM.IsSecret(guid) and not booked[guid] and GrownHerb(guid)
                    and type(qty) == "number" and not FM.IsSecret(qty) and qty > 0 then
                    local items = found[guid] or {}
                    found[guid] = items
                    items[key] = (items[key] or 0) + qty
                end
            end
        end
    end
    if next(found) == nil then return end
    local now = FM.Now()
    CloseExpired(now)
    local map, x, y = FM.GatherWhere()
    for guid, items in pairs(found) do
        booked[guid] = true
        PlantResult(now, map, x, y, items)
    end
end

-- Units of the five items in your bags ([key] = units), nil without a reading (FM.BagSlots, trade/sources/Owned.lua)
local function SeedCounts()
    if not FM.BagSlots then return nil end
    local ok, slots = pcall(FM.BagSlots)
    if not ok or type(slots) ~= "table" then return nil end
    local counts = {}
    for _, s in ipairs(slots) do
        local id, units = s.id, s.count
        if type(id) == "number" and type(units) == "number" and not FM.IsSecret(id) and not FM.IsSecret(units) then
            local key = tostring(id)
            if counted[key] then counts[key] = (counts[key] or 0) + units end
        end
    end
    return counts
end

-- What came out of a combine of two seeds of `tier`: the change of the five items' counts from before to now, plus
-- the two seeds that went in; nil when nothing came out, and nil when no count changed (the bags have not shown the
-- cast yet: a cast that gave back exactly its two seeds of the same tier looks the same and is never booked)
function FM.SeedCombineOut(before, now, tier)
    if type(before) ~= "table" or type(now) ~= "table" then return nil end
    local out, any, changed = {}, false, false
    for _, key in ipairs(COUNTED) do
        local units = (now[key] or 0) - (before[key] or 0)
        if units ~= 0 then changed = true end
        if key == FM.SEED_ITEMS[tier] then units = units + 2 end
        if units > 0 then
            out[key] = units
            any = true
        end
    end
    return (any and changed) and out or nil
end

-- The combine cast waiting for what came out: { tier, t = FM.Now(), at = GetTime(), before = counts }; the counts
-- at the start of a combine cast: { tier, at, counts }
local combine, started

-- Books the waiting combine when something came out by these counts; true when it did
local function CloseCombine(counts)
    local c = combine
    if not (c and counts) then return false end
    local out = FM.SeedCombineOut(c.before, counts, c.tier)
    if not out then return false end
    combine = nil
    Book(FM.SEED_COMBINE, c.t, c.tier, FM.PlayerName(), out)
    return true
end

local function OnCastStart(unit, _, spellID)
    if FM.IsSecret(unit) or unit ~= "player" or FM.IsSecret(spellID) or type(spellID) ~= "number" then return end
    local tier = COMBINE_SPELLS[spellID]
    if not tier then return end
    local counts = SeedCounts()
    -- casts in a row: the one before closes at this one's start
    if combine then
        CloseCombine(counts)
        combine = nil
    end
    started = { tier = tier, at = GetTime(), counts = counts }
end

local function CombineDone(tier)
    local now = GetTime()
    local before
    if started and started.tier == tier and now - started.at <= START_KEEP then before = started.counts end
    started = nil
    if combine then
        -- a cast before it that no start closed
        local counts = SeedCounts()
        CloseCombine(counts)
        combine = nil
        before = before or counts
    end
    before = before or SeedCounts()
    if not before then return end
    combine = { tier = tier, t = FM.Now(), at = now, before = before }
end

local function OnSpellCast(unit, _, spellID)
    if FM.IsSecret(unit) or unit ~= "player" or FM.IsSecret(spellID) or type(spellID) ~= "number" then return end
    if PLANT_SPELLS[spellID] then return Plant(PLANT_SPELLS[spellID]) end
    if COMBINE_SPELLS[spellID] then return CombineDone(COMBINE_SPELLS[spellID]) end
end

-- The bags changed while a combine waits: what came out books it; nothing within COMBINE_WAIT books nothing
local function OnBags()
    if not combine then return end
    if GetTime() - combine.at > COMBINE_WAIT then
        combine = nil
        return
    end
    CloseCombine(SeedCounts())
end

-- The check that closes the plants nobody picked, once the realm's data is known (FM.realm)
local function Check()
    if FM.realm then CloseExpired(FM.Now()) end
end

local function Safely(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

FM.On("LOOT_READY", Safely(OnLootReady))
FM.On("BAG_UPDATE_DELAYED", Safely(OnBags))
FM.On("PLAYER_ENTERING_WORLD", Safely(Check))
FM.On("PLAYER_LOGIN", function()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(CHECK_EVERY, Safely(Check)) end
end)

-- The player's own casts only: a frame of its own with the unit filter (FM.On registers for every unit)
local castFrame = CreateFrame("Frame")
pcall(castFrame.RegisterUnitEvent, castFrame, "UNIT_SPELLCAST_START", "player")
pcall(castFrame.RegisterUnitEvent, castFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
castFrame:SetScript("OnEvent", Safely(function(_, event, ...)
    if event == "UNIT_SPELLCAST_START" then return OnCastStart(...) end
    return OnSpellCast(...)
end))

---------------------------------------------------------------- reading (the shared functions)

-- One line of the seed log -> { kind, t, tier, char, items = { [key] = units } }; nil for a broken one
function FM.ParseSeed(text)
    if type(text) ~= "string" then return nil end
    local f = FM.Split(text, ",")
    local kind, t, tier = f[1], tonumber(f[2]), tonumber(f[3])
    if not ((kind == FM.SEED_PLANT or kind == FM.SEED_COMBINE) and t and tier) then return nil end
    local items = {}
    for key, n in (f[5] or ""):gmatch("(%d+):(%d+)") do items[key] = (items[key] or 0) + tonumber(n) end
    return { kind = kind, t = t, tier = tier, char = f[4] or "", items = items }
end

-- The results of one kind (FM.SEED_PLANT, FM.SEED_COMBINE) and tier (FRV-526, point 4): the newest WINDOW_RESULTS
-- (200) that are not older than WINDOW_DAYS (90) at `now`. { n = results, items = { [key] = units over them }, per =
-- { [key] = units per result }, nothing = the plants among them that gave nothing (0 for combines), first, last }
function FM.SeedResults(lines, kind, tier, now)
    local since = (now or FM.Now()) - WINDOW_DAYS * 86400
    local list = {}
    for i, text in ipairs(type(lines) == "table" and lines or {}) do
        local s = FM.ParseSeed(text)
        if s and s.kind == kind and s.tier == tier and s.t >= since then
            s.index = i
            list[#list + 1] = s
        end
    end
    table_sort(list, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        return a.index > b.index
    end)
    local out = { n = 0, items = {}, per = {}, nothing = 0 }
    for i = 1, math_min(#list, WINDOW_RESULTS) do
        local s = list[i]
        out.n = out.n + 1
        if next(s.items) == nil then out.nothing = out.nothing + 1 end
        for key, units in pairs(s.items) do out.items[key] = (out.items[key] or 0) + units end
        if not out.last then out.last = s.t end
        out.first = s.t
    end
    for key, units in pairs(out.items) do out.per[key] = units / out.n end
    return out
end

-- For the tests
FM.SeedSpellCast = OnSpellCast
FM.SeedCastStart = OnCastStart
FM.SeedLootReady = OnLootReady
FM.SeedBagUpdate = OnBags
FM.SeedCheck = CloseExpired
