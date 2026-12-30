local _, FM = ...

-- Gather log (FRV-524): what each herb node and ore vein gives you, recorded by ForeverFreeMarket itself. Read by the Farm
-- tab's node rows (trade/Farm.lua, FRV-525), the seed log (scan/SeedLog.lua, FRV-526: each new line is handed to it,
-- FM.SeedGatherBooked) and the measurement of veins (FRV-540).
--   * a gather is the player's own cast of a gather spell (UNIT_SPELLCAST_SUCCEEDED on a frame of its own registered
--     for "player", as scan/FarmLog.lua; a secret spell ID is skipped): GATHER_SPELLS per skill line, Herbalism (182)
--     "Herb Gathering" 1235236 (the client's table) and vanilla's four ranks 2366, 2368, 3570 and 11993 (FRV-917: with
--     2366 alone no pick past Apprentice was booked), Mining (186, FRV-531) "Mining" 1235230, 2575, 2576, 3564 and 10248,
--     or a spell with the client's name of any of them. Seen in game for Mining (FRV-538) and for a herb's Apprentice
--     rank (FRV-859); which ID a later rank casts is not
--   * its loot comes within GATHER_WINDOW seconds of the cast: from the loot window (LOOT_READY: each slot's item and
--     units per source, GetLootSourceInfo; a GameObject's GUID gives the node, its sixth field the object ID, and the
--     mark, the end of its spawn part), else, when the window holds no item (auto loot on Forever can skip it), from
--     the rise of the bag counts between the cast and the first BAG_UPDATE_DELAYED that shows one (the craft log's
--     way). One cast books one line at most and ends with it; a cast without loot and a loot without a cast book
--     nothing. A window of corpses (a Creature's GUID: the farm log's loot) ends the cast without a line, since the
--     bag counts would hold that loot too. The Farm log's mobs (scan/FarmLog.lua) are not touched, and the item cost
--     pool is unchanged: a gathered unit costs nothing (trade/Pool.lua, FRV-395)
--   * each hit of an ore vein is a cast of its own and books its own line; the hits of one vein share its mark, which
--     FM.GatherVeins and FM.VeinSums (Farm's vein rows, FRV-538) group them by
--
-- R.gather { "t,line,node,mark,map,x,y,char,skill,items,flag", ... }  newest last, at most FM.LIMITS.gatherDays (180)
--   days and FM.LIMITS.gatherMax (3000) lines
--   t = FM.Now(); line = the skill line (182 Herbalism, 186 Mining); node = the object ID of the source's GUID, or "i"
--   and the main item's ID when no GUID came (the item of the most units, the lower ID on a tie: a herb before its
--   seed, an ore before its stone); mark = the last 6 characters of the GUID's spawn part ("" without a GUID);
--   map = C_Map.GetBestMapForUnit("player") ("" unknown); x, y = the player's place on that map in tenths of a percent
--   ("" unknown); char = FM.PlayerName(); skill = the skill line's rank then (0 unknown); items = "key:units" joined
--   by "/", by item ID; flag = "" or FM.GATHER_PLANT ("p"), set by the seed log (FRV-526) on a plant's result: no
--   world node

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local select = select
local math_floor = math.floor
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort

local GATHER_WINDOW = 3 -- seconds from the gather cast to its loot: the server's one reply brings both
local ACTIVE_GAP = 300  -- gathering time: gaps between gathers up to 5 minutes count, as the farm log's
local VEIN_GAP = 300    -- the marked hits of one vein: within 5 minutes of its last hit
local LOOSE_GAP = 30    -- unmarked hits (no GUID) of one vein: one right after the other, within 30 seconds
local MARK_LENGTH = 6   -- the characters of the spawn part a line keeps

FM.GATHER_HERBALISM, FM.GATHER_MINING = 182, 186
FM.GATHER_PLANT = "p"

-- The gather spells per skill line (the client's tables' and vanilla's of each rank, Apprentice to Artisan); a spell with
-- the client's name of any of them counts too
local GATHER_SPELLS = {
    [182] = { 1235236, 2366, 2368, 3570, 11993 }, -- Herbalism: "Herb Gathering"
    [186] = { 1235230, 2575, 2576, 3564, 10248 }, -- Mining: "Mining"
}
local FALLBACK_NAME = { [182] = "Herb Gathering", [186] = "Mining" }
-- ForeverArtisan's database of each skill line: its skill when the client's profession list says nothing
-- Enchanting (333) beside them: whether the character can disenchant (FRV-550, trade/Disenchant.lua)
local ARTISAN_DB = { [182] = "ForeverArtisanHerbalismDB", [186] = "ForeverArtisanMiningDB", [333] = "ForeverArtisanEnchantingDB" }

local spellLine = {}
for line, ids in pairs(GATHER_SPELLS) do
    for _, id in ipairs(ids) do spellLine[id] = line end
end

local function SpellName(id)
    local getName = C_Spell and C_Spell.GetSpellName
    if not getName then return nil end
    local ok, name = pcall(getName, id)
    if ok and type(name) == "string" and not FM.IsSecret(name) and name ~= "" then return name end
    return nil
end

-- [the client's name of a gather spell] = its skill line, once per session: every listed spell's name (the client may
-- name the table's spell and the ranks differently, FRV-917), the English one for a line without any
local lineOfName
local function LineOfName()
    if lineOfName then return lineOfName end
    lineOfName = {}
    for line, ids in pairs(GATHER_SPELLS) do
        local named = false
        for _, id in ipairs(ids) do
            local name = SpellName(id)
            if name then lineOfName[name], named = line, true end
        end
        if not named then lineOfName[FALLBACK_NAME[line]] = line end
    end
    return lineOfName
end

-- The skill line of a gather spell (182 or 186), nil for any other spell and a secret spell ID
-- (docs/forever-api-notes.md, Spell casts)
function FM.GatherSpellLine(spellID)
    if FM.IsSecret(spellID) or type(spellID) ~= "number" then return nil end
    if spellLine[spellID] then return spellLine[spellID] end
    local name = SpellName(spellID)
    return name and LineOfName()[name] or nil
end

-- Everything a call returned, nil ones included: n = how many
local function Pack(...)
    return { n = select("#", ...), ... }
end

-- The logged-in character's rank in a skill line: the client's profession list (GetProfessions, every index it returns,
-- FRV-619; GetProfessionInfo: rank and skill line, as Blizzard's Camelot profession book reads them); 0 when that list
-- was read and does not name the line (a profession you dropped, FRV-542). Only when it could not be read (no API, an
-- error, no profession in it yet, a value that cannot be read) the highest of ForeverArtisan's entries of the character
-- in that profession's database (FM.ArtisanEntries); 0 when neither knows
function FM.GatherSkill(line)
    if GetProfessions and GetProfessionInfo then
        local list = Pack(pcall(GetProfessions)) -- whether it went through, then the indexes
        local listed, unread = 0, false
        for i = 2, list[1] and list.n or 0 do
            local index = list[i]
            if FM.IsSecret(index) then
                unread = true
            elseif type(index) == "number" then
                listed = listed + 1
                local okInfo, _, _, rank, _, _, _, skillLine = pcall(GetProfessionInfo, index)
                if not okInfo or FM.IsSecret(skillLine) or type(skillLine) ~= "number" then
                    unread = true
                elseif skillLine == line then
                    if type(rank) == "number" and not FM.IsSecret(rank) then return rank end
                    unread = true
                end
            end
        end
        if listed > 0 and not unread then return 0 end
    end
    local skill = 0
    local db = ARTISAN_DB[line] and _G[ARTISAN_DB[line]]
    for _, data in ipairs(FM.ArtisanEntries and FM.ArtisanEntries(db) or {}) do
        local value = tonumber(data.skill) or 0
        if value > skill then skill = value end
    end
    return skill
end

---------------------------------------------------------------- the log

local function Log()
    local r = FM.R()
    if type(r.gather) ~= "table" then r.gather = {} end
    return r.gather
end

-- Drop lines older than the days kept, then the oldest beyond the size cap
local function Prune()
    local log = Log()
    local since = FM.Now() - FM.LIMITS.gatherDays * 86400
    local drop = 0
    for i, line in ipairs(log) do
        local t = tonumber(line:match("^(%d+),"))
        if t and t >= since and #log - drop <= FM.LIMITS.gatherMax then break end
        drop = i
    end
    for _ = 1, drop do table_remove(log, 1) end
end

-- The item of the most units, the lower item ID on a tie (a herb before its seed, an ore before its stone)
local function MainItem(items)
    local best, bestN
    for key, n in pairs(items) do
        if not best or n > bestN or (n == bestN and (tonumber(key) or 0) < (tonumber(best) or 0)) then
            best, bestN = key, n
        end
    end
    return best
end

local function EncodeItems(items)
    local keys = {}
    for key in pairs(items) do keys[#keys + 1] = key end
    table_sort(keys, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
    for i, key in ipairs(keys) do keys[i] = key .. ":" .. math_floor(items[key]) end
    return table_concat(keys, "/")
end

-- The player's map and place on it in tenths of a percent; nil for what the client does not tell (an instance has no
-- place)
local function Where()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or FM.IsSecret(map) or type(map) ~= "number" then return nil end
    if not C_Map.GetPlayerMapPosition then return map end
    local okPos, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
    if not okPos or type(pos) ~= "table" then return map end
    local x, y = pos.x, pos.y
    if type(pos.GetXY) == "function" then
        local okXY, px, py = pcall(pos.GetXY, pos)
        if okXY then x, y = px, py end
    end
    if FM.IsSecret(x) or FM.IsSecret(y) or type(x) ~= "number" or type(y) ~= "number" or x < 0 or x > 1 or y < 0
        or y > 1 then
        return map
    end
    return map, math_floor(x * 1000 + 0.5), math_floor(y * 1000 + 0.5)
end

-- Shared with the seed log (scan/SeedLog.lua, FRV-526): where the player stands, saved the same way, and the items text
FM.GatherWhere = Where
FM.GatherItemsText = EncodeItems

-- One line at the end of the log; the seed log then looks whether it is a plant's result (FM.SeedGatherBooked)
local function Book(line, node, mark, items)
    local map, x, y = Where()
    local log = Log()
    log[#log + 1] = string_format("%d,%d,%s,%s,%s,%s,%s,%s,%d,%s,", FM.Now(), line, node, mark or "",
        map and tostring(map) or "", x and tostring(x) or "", y and tostring(y) or "", FM.PlayerName(),
        math_floor(FM.GatherSkill(line) or 0), EncodeItems(items))
    Prune()
    if FM.SeedGatherBooked then
        local ok, err = pcall(FM.SeedGatherBooked, log, #log)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

---------------------------------------------------------------- recording

-- Units of each item in your bags ([key] = units), nil without a reading (FM.BagSlots, trade/sources/Owned.lua)
local function BagCounts()
    if not FM.BagSlots then return nil end
    local ok, slots = pcall(FM.BagSlots)
    if not ok or type(slots) ~= "table" then return nil end
    local counts = {}
    for _, s in ipairs(slots) do
        local id, n = s.id, s.count
        if type(id) == "number" and type(n) == "number" and not FM.IsSecret(id) and not FM.IsSecret(n) then
            local key = tostring(id)
            counts[key] = (counts[key] or 0) + n
        end
    end
    return counts
end

-- The gather cast whose loot has not come yet: { line, at = GetTime(), before = bag counts at the cast }, nil when none
local cast

local function OnSpellCast(unit, _, spellID)
    if FM.IsSecret(unit) or unit ~= "player" then return end
    local line = FM.GatherSpellLine(spellID)
    if not line then return end
    cast = { line = line, at = GetTime(), before = BagCounts() }
end

-- The cast still waiting for its loot, nil once GATHER_WINDOW is over
local function Pending()
    if cast and GetTime() - cast.at > GATHER_WINDOW then cast = nil end
    return cast
end

-- A GUID's kind ("GameObject", "Creature", ...), its sixth field (the object or NPC ID) and the end of its spawn part
local function GuidParts(guid)
    local f = FM.Split(guid, "-")
    local spawn = f[7] or ""
    return f[1], f[6], spawn:sub(-MARK_LENGTH)
end

-- What one loot window holds: objects = { [GUID] = { [key] = units } } of its GameObject sources, loose = the items of
-- slots without a readable source (GetLootSlotInfo's quantity), corpse = a creature is among the sources
local function ReadWindow(n)
    local objects, loose, corpse = {}, {}, false
    for slot = 1, n do
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        local key = not FM.IsSecret(link) and FM.KeyFromLink(link) or nil
        if key then
            local readable = false
            local sources = GetLootSourceInfo and Pack(pcall(GetLootSourceInfo, slot)) or { n = 0 }
            for i = 2, sources[1] and sources.n or 0, 2 do
                local guid, qty = sources[i], sources[i + 1]
                if type(guid) == "string" and not FM.IsSecret(guid) then
                    readable = true
                    local kind = GuidParts(guid)
                    if kind == "GameObject" then
                        if type(qty) == "number" and not FM.IsSecret(qty) and qty > 0 then
                            local items = objects[guid] or {}
                            objects[guid] = items
                            items[key] = (items[key] or 0) + qty
                        end
                    elseif kind == "Creature" or kind == "Vehicle" then
                        corpse = true
                    end
                end
            end
            if not readable and GetLootSlotInfo then
                local ok, _, _, qty = pcall(GetLootSlotInfo, slot)
                if ok and type(qty) == "number" and not FM.IsSecret(qty) and qty > 0 then
                    loose[key] = (loose[key] or 0) + qty
                end
            end
        end
    end
    return objects, loose, corpse
end

-- A loot window while a gather cast waits: the object source with the most units is the node (one gather loots one);
-- without one the items of slots whose source cannot be read, with the main item as the node; a corpse's window ends
-- the cast with nothing; a window without items (auto loot emptied it, coins only) leaves it to the bag counts
local function OnLootReady()
    local c = Pending()
    if not (c and GetNumLootItems) then return end
    local n = GetNumLootItems()
    if FM.IsSecret(n) or type(n) ~= "number" or n <= 0 then return end
    local objects, loose, corpse = ReadWindow(n)
    local guid, items, units
    for g, its in pairs(objects) do
        local total = 0
        for _, u in pairs(its) do total = total + u end
        if not guid or total > units or (total == units and g < guid) then guid, items, units = g, its, total end
    end
    if guid then
        cast = nil
        local _, node, mark = GuidParts(guid)
        Book(c.line, (node and node ~= "") and node or ("i" .. MainItem(items)), mark, items)
    elseif corpse then
        cast = nil
    elseif next(loose) ~= nil then
        cast = nil
        Book(c.line, "i" .. MainItem(loose), "", loose)
    end
end

-- The bags changed while a gather cast waits: what rose since the cast is its loot, the main item its node
local function OnBags()
    local c = Pending()
    if not (c and c.before) then return end
    local now = BagCounts()
    if not now then return end
    local rises = {}
    for key, n in pairs(now) do
        local rise = n - (c.before[key] or 0)
        if rise > 0 then rises[key] = rise end
    end
    if next(rises) == nil then return end
    cast = nil
    Book(c.line, "i" .. MainItem(rises), "", rises)
end

FM.On("LOOT_READY", function()
    local ok, err = pcall(OnLootReady)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

FM.On("BAG_UPDATE_DELAYED", function()
    local ok, err = pcall(OnBags)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- The player's own casts only: a frame of its own with the unit filter (FM.On registers for every unit)
local castFrame = CreateFrame("Frame")
pcall(castFrame.RegisterUnitEvent, castFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
castFrame:SetScript("OnEvent", function(_, _, ...)
    local ok, err = pcall(OnSpellCast, ...)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

---------------------------------------------------------------- reading (the shared functions)

-- One line of the log -> { t, line, node, mark, map, x, y, char, skill, items = { [key] = units }, flag }; nil for a
-- broken one. map, x and y are nil when unknown
function FM.ParseGather(text)
    if type(text) ~= "string" then return nil end
    local f = FM.Split(text, ",")
    local t, line, node = tonumber(f[1]), tonumber(f[2]), f[3]
    if not (t and line and type(node) == "string" and node ~= "") then return nil end
    local items = {}
    for key, n in (f[10] or ""):gmatch("(%d+):(%d+)") do items[key] = (items[key] or 0) + tonumber(n) end
    return { t = t, line = line, node = node, mark = f[4] or "", map = tonumber(f[5]), x = tonumber(f[6]),
        y = tonumber(f[7]), char = f[8] or "", skill = tonumber(f[9]) or 0, items = items, flag = f[11] or "" }
end

-- The lines of one skill line, parsed, in time order (the log's order on a tie); with world = true without the lines
-- the seed log marked a plant's result
local function Lines(lines, line, world)
    local out = {}
    for i, text in ipairs(type(lines) == "table" and lines or {}) do
        local g = FM.ParseGather(text)
        if g and g.line == line and not (world and g.flag == FM.GATHER_PLANT) then
            g.index = i
            out[#out + 1] = g
        end
    end
    table_sort(out, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.index < b.index
    end)
    return out
end

-- The node of each line: one without a GUID ("i" and its main item) takes the object node whose lines most often had
-- that main item, so a kind of node stays one node whether its loot window came or not
local function NodeResolver(parsed)
    local votes = {}
    for _, g in ipairs(parsed) do
        if g.node:sub(1, 1) ~= "i" then
            local main = MainItem(g.items)
            if main then
                local v = votes[main] or {}
                votes[main] = v
                v[g.node] = (v[g.node] or 0) + 1
            end
        end
    end
    local objectOf = {}
    for main, v in pairs(votes) do
        local best, bestN
        for node, n in pairs(v) do
            if not best or n > bestN or (n == bestN and node < best) then best, bestN = node, n end
        end
        objectOf[main] = best
    end
    return function(g)
        if g.node:sub(1, 1) == "i" then return objectOf[g.node:sub(2)] or g.node end
        return g.node
    end
end

local function MapKey(map)
    return map and tostring(map) or "?"
end

-- Adds one gather to a sum: its gathers, the units of each item, the gathers each item came in, the lowest known skill
-- and the first and last time
local function AddTo(sum, g)
    sum.gathers = sum.gathers + 1
    for key, n in pairs(g.items) do
        sum.items[key] = (sum.items[key] or 0) + n
        sum.hauls[key] = (sum.hauls[key] or 0) + 1
    end
    if g.skill > 0 and (not sum.minSkill or g.skill < sum.minSkill) then sum.minSkill = g.skill end
    if not sum.first or g.t < sum.first then sum.first = g.t end
    if not sum.last or g.t > sum.last then sum.last = g.t end
end

local function NewSum(node, map)
    return { node = node, map = map, gathers = 0, items = {}, hauls = {} }
end

-- The sums of FM.GatherSums and FM.VeinSums, finished: the middle of a node's places (places = { ["node@map"] = { x
-- sum, y sum, count } } in tenths of a percent) and the item the most gathers gave
local function Finish(nodes, totals, zones, places)
    for id, sum in pairs(nodes) do
        local p = places[id]
        if p then sum.x, sum.y = p[1] / p[3] / 10, p[2] / p[3] / 10 end
        sum.main = MainItem(sum.hauls)
    end
    for _, sum in pairs(totals) do sum.main = MainItem(sum.hauls) end
    return { nodes = nodes, totals = totals, zones = zones }
end

-- The sums of one skill line (FRV-524, point 4; the Farm tab's node rows, FRV-525), without the lines the seed log
-- marked a plant's result (no world node):
--   nodes  = { ["node@map"] = { node, map, gathers, items = { [key] = units }, hauls = { [key] = the gathers that gave
--            it }, minSkill (the lowest known skill, nil unknown), first, last (times), x, y (the middle of its places
--            in percent, nil unknown), main (the item the most gathers gave) } }
--   totals = { [node] = the same over every map, without map, x and y }
--   zones  = { [map or "?"] = { gathers, paced (the gathers that closed a counted gap), active (seconds) } }
-- The active time is the farm log's clock: each gather adds the time since the same character's gather before it in
-- this skill line when that is at most 5 minutes, to the map of the gather that closes the gap (a node's active time
-- is its zone's: a route mixes the kinds of node)
function FM.GatherSums(lines, line)
    local parsed = Lines(lines, line, true)
    local nodeOf = NodeResolver(parsed)
    local nodes, totals, zones = {}, {}, {}
    local places = {}  -- ["node@map"] = { x sum, y sum, count }
    local lastOf = {}  -- [char] = time of its last gather
    for _, g in ipairs(parsed) do
        local node, mapKey = nodeOf(g), MapKey(g.map)
        local id = node .. "@" .. mapKey
        local sum = nodes[id]
        if not sum then
            sum = NewSum(node, g.map)
            nodes[id] = sum
        end
        AddTo(sum, g)
        local total = totals[node]
        if not total then
            total = NewSum(node, nil)
            totals[node] = total
        end
        AddTo(total, g)
        if g.x and g.y then
            local p = places[id] or { 0, 0, 0 }
            places[id] = p
            p[1], p[2], p[3] = p[1] + g.x, p[2] + g.y, p[3] + 1
        end
        local zone = zones[mapKey]
        if not zone then
            zone = { gathers = 0, paced = 0, active = 0 }
            zones[mapKey] = zone
        end
        zone.gathers = zone.gathers + 1
        local prev = lastOf[g.char]
        if prev and g.t - prev <= ACTIVE_GAP then
            zone.active = zone.active + (g.t - prev)
            zone.paced = zone.paced + 1
        end
        lastOf[g.char] = g.t
    end
    return Finish(nodes, totals, zones, places)
end

-- The newest gather (of one skill line, or of any with line nil), parsed, with index = its place in the log; nil
-- without one. For the seed log (FRV-526): its time, map and place give a plant its result
function FM.GatherNewest(lines, line)
    lines = type(lines) == "table" and lines or {}
    for i = #lines, 1, -1 do
        local g = FM.ParseGather(lines[i])
        if g and (line == nil or g.line == line) then
            g.index = i
            return g
        end
    end
    return nil
end

-- The veins of one skill line in time order, each { id = "node@map", node, map, hits, items = { [key] = units }, first,
-- last (times), mark, skill (the lowest known of its hits, nil unknown), x, y (where its first hit was, tenths of a
-- percent, nil unknown), paced, active }; node = its kind: the client has several objects of one name ("Copper Vein"),
-- which FM.VEINS (trade/MiningData.lua) joins.
-- A hit with a mark joins the vein of the same node, map and mark whose last hit was at most 5 minutes before; a hit
-- without one (no GUID came) joins the same character's hit right before it when that one had the same node and map, no
-- mark either, and came at most 30 seconds before; any other hit starts a vein. Lines the seed log marked are left
-- out, as in FM.GatherSums.
-- paced: the same character's hit before its first one was at most 5 minutes before, so its time is known: active =
-- the seconds from that hit to its last one (each gap at most 5 minutes; hits of another vein in between keep theirs)
local function VeinList(lines, line)
    local parsed = Lines(lines, line, true)
    local nodeOf = NodeResolver(parsed)
    local veins = {}
    local open = {}   -- ["node@map@mark"] = the vein of that mark
    local lastOf = {} -- [char] = { vein, t, marked } of its last hit
    for _, g in ipairs(parsed) do
        local node = nodeOf(g)
        local known = FM.VEINS and FM.VEINS[tonumber(node) or 0]
        if known and known.kind then node = tostring(known.kind) end
        local id = node .. "@" .. MapKey(g.map)
        local prev = lastOf[g.char]
        local gap = prev and g.t - prev.t or nil
        local vein
        if g.mark ~= "" then
            local v = open[id .. "@" .. g.mark]
            if v and g.t - v.last <= VEIN_GAP then vein = v end
        elseif prev and not prev.marked and prev.vein.id == id and gap <= LOOSE_GAP then
            vein = prev.vein
        end
        if not vein then
            vein = { id = id, node = node, map = g.map, hits = 0, items = {}, first = g.t, last = g.t, mark = g.mark,
                x = g.x, y = g.y, paced = gap ~= nil and gap <= ACTIVE_GAP, active = 0 }
            veins[#veins + 1] = vein
            if g.mark ~= "" then open[id .. "@" .. g.mark] = vein end
        end
        if vein.paced and gap and gap <= ACTIVE_GAP then vein.active = vein.active + gap end
        vein.hits = vein.hits + 1
        vein.last = g.t
        if g.skill > 0 and (not vein.skill or g.skill < vein.skill) then vein.skill = g.skill end
        for key, n in pairs(g.items) do vein.items[key] = (vein.items[key] or 0) + n end
        lastOf[g.char] = { vein = vein, t = g.t, marked = g.mark ~= "" }
    end
    return veins
end

-- The veins per kind and map (FRV-531; their measurement, FRV-540): { ["node@map"] = { node, map, hits, veins = { the
-- veins of VeinList in time order } } }
function FM.GatherVeins(lines, line)
    local out = {}
    for _, vein in ipairs(VeinList(lines, line)) do
        local entry = out[vein.id]
        if not entry then
            entry = { node = vein.node, map = vein.map, hits = 0, veins = {} }
            out[vein.id] = entry
        end
        entry.veins[#entry.veins + 1] = vein
        entry.hits = entry.hits + vein.hits
    end
    return out
end

-- The same sums as FM.GatherSums with one vein in the place of one gather (the Farm tab's vein rows, FRV-538): gathers
-- = the veins, hauls = the veins that gave the item in any of their hits, hits = the hits of them all; a zone's paced =
-- its veins whose time is known (VeinList) and active = that time, the hits' own included
function FM.VeinSums(lines, line)
    local nodes, totals, zones = {}, {}, {}
    local places = {} -- ["node@map"] = { x sum, y sum, count }
    for _, vein in ipairs(VeinList(lines, line)) do
        local sum = nodes[vein.id] or NewSum(vein.node, vein.map)
        local total = totals[vein.node] or NewSum(vein.node, nil)
        nodes[vein.id], totals[vein.node] = sum, total
        for _, s in ipairs({ sum, total }) do
            AddTo(s, { t = vein.first, items = vein.items, skill = vein.skill or 0 })
            if vein.last > s.last then s.last = vein.last end
            s.hits = (s.hits or 0) + vein.hits
        end
        if vein.x and vein.y then
            local p = places[vein.id] or { 0, 0, 0 }
            places[vein.id] = p
            p[1], p[2], p[3] = p[1] + vein.x, p[2] + vein.y, p[3] + 1
        end
        local mapKey = MapKey(vein.map)
        local zone = zones[mapKey] or { gathers = 0, paced = 0, active = 0 }
        zones[mapKey] = zone
        zone.gathers = zone.gathers + 1
        if vein.paced then
            zone.paced = zone.paced + 1
            zone.active = zone.active + vein.active
        end
    end
    return Finish(nodes, totals, zones, places)
end

-- For the tests
FM.GatherSpellCast = OnSpellCast
FM.GatherLootReady = OnLootReady
FM.GatherBagUpdate = OnBags
