local _, ns = ...

local L = ns.L

-- Pure logic without game calls (tests/forevercampfeatures/ runs it outside the client): the shared message
-- format and its validation, the rate limit per sender, the list of known objects (merging, expiry, alerting
-- once), distances, the texts of coordinates, ages and distances, the checks of the alert's sound and look, the
-- match of the settings' feature search, the priorities (the order of the alerts, the arrow's target), the
-- timing records of /fcf debug timing and the read of a unit's GUID.

local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_sqrt = math.sqrt
local pairs = pairs
local select = select
local string_find = string.find
local string_format = string.format
local string_lower = string.lower
local string_sub = string.sub
local string_upper = string.upper
local table_concat = table.concat
local table_sort = table.sort
local tonumber = tonumber
local type = type

-- Shared messages: "1,<key>,<mapID>,<x>,<y>,<kind>,<age>"; x and y in thousandths of the map (0-1000),
-- kind "p" (placed, age = since it was placed) or "s" (seen, age = since it was seen)
local MESSAGE_VERSION = "1"
local MAX_MESSAGE_LENGTH = 80
local MAX_MAP_ID = 1000000
ns.MESSAGE_VERSION = MESSAGE_VERSION

-- A sender may report this many objects per window (seconds); more are dropped
ns.RATE_LIMIT = 6
ns.RATE_WINDOW = 60
-- At most this many known objects at once stand on one sender's reports; a report of one more is dropped (FRV-1014)
ns.SENDER_LIMIT = 12

-- Two reports of one object closer than this are the same object (yards); a hover is only "near where you
-- stood", so it merges from further away
ns.MERGE_RADIUS = 30
ns.HOVER_MERGE_RADIUS = 100
-- Maps without a known size count as this many yards across
ns.FALLBACK_MAP_YARDS = 1000
-- A placement is remembered this much longer than its lifetime (seconds), as a finished one: the game takes the object
-- away a moment after the AddOn counts it as expired, and a sighting in between would alert as a new object, yours
-- (FRV-654) or another player's, and go out to everyone as seen just now (FRV-1011)
ns.FINISHED_GRACE = 60
-- A placement reported this much earlier or later than yours in the same spot is another player's (seconds); a
-- smaller difference is your own report, back from the channel or passed on by a player at your object
ns.SAME_PLACEMENT = 30

ns.SOURCE_PLACED = "placed"
ns.SOURCE_RANGE = "range"
ns.SOURCE_HOVER = "hover"
ns.SOURCE_SHARED = "shared"

-- True for a whole number between low and high
local function IsIntegerIn(value, low, high)
    return type(value) == "number" and value == math_floor(value) and value >= low and value <= high
end

--------------------------------------------------------------------------------
-- Message format
--------------------------------------------------------------------------------

-- Build the message of one find: report = { key, map, x, y (0-1), kind ("p"/"s"), age (seconds) }
function ns.EncodeReport(report)
    local x = math_floor(report.x * 1000 + 0.5)
    local y = math_floor(report.y * 1000 + 0.5)
    local age = math_max(0, math_floor(report.age + 0.5))
    return string_format("%s,%s,%d,%d,%d,%s,%d", MESSAGE_VERSION, report.key, report.map, x, y, report.kind, age)
end

-- Split a message at its commas (empty fields included)
local function SplitFields(text)
    local fields = {}
    for field in (text .. ","):gmatch("([^,]*),") do
        fields[#fields + 1] = field
    end
    return fields
end

-- Read and validate a received message; returns the report or nil and the reason it was rejected
function ns.DecodeReport(text, objectsByKey)
    if type(text) ~= "string" or text == "" then
        return nil, "empty"
    end
    if #text > MAX_MESSAGE_LENGTH then
        return nil, "too long"
    end
    local fields = SplitFields(text)
    if fields[1] ~= MESSAGE_VERSION then
        return nil, "version"
    end
    if #fields ~= 7 then
        return nil, "fields"
    end
    local object = objectsByKey[fields[2]]
    if not object then
        return nil, "object"
    end
    local map, x, y, age = tonumber(fields[3]), tonumber(fields[4]), tonumber(fields[5]), tonumber(fields[7])
    if not IsIntegerIn(map, 1, MAX_MAP_ID) then
        return nil, "map"
    end
    if not (IsIntegerIn(x, 0, 1000) and IsIntegerIn(y, 0, 1000)) or (x == 0 and y == 0) then
        return nil, "coordinates"
    end
    local kind = fields[6]
    if kind ~= "p" and kind ~= "s" then
        return nil, "kind"
    end
    -- an object as old as its lifetime is gone already
    if not IsIntegerIn(age, 0, object.duration - 1) then
        return nil, "age"
    end
    return { key = object.key, map = map, x = x / 1000, y = y / 1000, kind = kind, age = age }
end

--------------------------------------------------------------------------------
-- Rate limit per sender
--------------------------------------------------------------------------------

-- True when this sender may report another object now; state is a table kept by the caller
function ns.AllowSender(state, sender, now)
    local times = state[sender]
    if not times then
        times = {}
        state[sender] = times
    end
    -- forget the reports that left the window
    local kept = {}
    for _, t in ipairs(times) do
        if now - t < ns.RATE_WINDOW then
            kept[#kept + 1] = t
        end
    end
    if #kept >= ns.RATE_LIMIT then
        state[sender] = kept
        return false
    end
    kept[#kept + 1] = now
    state[sender] = kept
    return true
end

-- Drop senders whose last report left the window (keeps the state small)
function ns.PruneSenders(state, now)
    for sender, times in pairs(state) do
        if #times == 0 or now - times[#times] >= ns.RATE_WINDOW then
            state[sender] = nil
        end
    end
end

--------------------------------------------------------------------------------
-- Distances and texts
--------------------------------------------------------------------------------

-- Yards between two points of one map (coordinates 0-1); width and height are the map's size in yards
function ns.Distance(x1, y1, x2, y2, width, height)
    if not (x1 and y1 and x2 and y2) then
        return nil
    end
    if not (type(width) == "number" and width > 0 and type(height) == "number" and height > 0) then
        width, height = ns.FALLBACK_MAP_YARDS, ns.FALLBACK_MAP_YARDS
    end
    local dx = (x2 - x1) * width
    local dy = (y2 - y1) * height
    return math_sqrt(dx * dx + dy * dy)
end

-- True when a distance in yards is over the limit of "Shared camp features only within"; a distance the client does not
-- give is not
function ns.IsBeyond(distance, limit)
    return distance ~= nil and distance > limit
end

-- "38.5, 73.6" (as the map and /way show it)
function ns.FormatCoords(x, y)
    return string_format("%.1f, %.1f", x * 100, y * 100)
end

-- "45 s", "3 min", "1 h 05 min" (the units are in Locale.lua)
function ns.FormatAge(seconds)
    seconds = math_max(0, math_floor(seconds))
    if seconds < 60 then
        return string_format(L.AGE_SECONDS, seconds)
    end
    local minutes = math_floor(seconds / 60)
    if minutes < 60 then
        return string_format(L.AGE_MINUTES, minutes)
    end
    return string_format(L.AGE_HOURS, math_floor(minutes / 60), minutes % 60)
end

-- "45 yd"
function ns.FormatDistance(yards)
    return string_format(L.DISTANCE_YARDS, math_floor(yards + 0.5))
end

--------------------------------------------------------------------------------
-- Known objects
--------------------------------------------------------------------------------

-- An entry: { key, map, x, y, time (placed or last seen), kind ("p"/"s"), expires, source, alerted, owner (the
-- character who placed it, only for your account's own placements), toSend (your placement still has to go out to the
-- channel, Share.lua), sender (the player whose report it stands on, nil once you see it yourself), inRange (you found it
-- in range after another way did) }

-- True for a placement whose lifetime is over: it stays in the list for FINISHED_GRACE only to take what is still seen
-- or reported of it, and counts as gone for everything else (the list, alerts, waypoints, sharing)
function ns.IsFinished(entry, now)
    return entry.kind == "p" and entry.expires <= now
end

-- True when an entry can leave the list: a placement FINISHED_GRACE after its lifetime, a sighting at its end
function ns.IsForgotten(entry, now)
    return entry.expires + (entry.kind == "p" and ns.FINISHED_GRACE or 0) <= now
end

-- True when a find of the same object may belong to this entry, once it is close enough (FindEntry). Your own placement
-- has an entry of its own, never one with someone else's object (FRV-654): it joins only your earlier one, and a
-- placement others report joins yours only at the same time (your own report coming back). A finished one takes no
-- other placement: that is a new object
local function MayMerge(entry, find, now)
    if find.kind == "p" and ns.IsFinished(entry, now) then
        return math_abs(find.time - entry.time) <= ns.SAME_PLACEMENT
    end
    if find.owner then
        return entry.owner == find.owner
    end
    if entry.owner and find.kind == "p" then
        return math_abs(find.time - entry.time) <= ns.SAME_PLACEMENT
    end
    return true
end

-- Yards between two places ({ map, x, y }) of different maps, nil where the client gives no world position for one of
-- them or they are on different continents; worldOf(map, x, y) returns the continent and the place on it in yards
function ns.WorldDistance(a, b, worldOf)
    if not worldOf then
        return nil
    end
    local continentA, ax, ay = worldOf(a.map, a.x, a.y)
    if not continentA then
        return nil
    end
    local continentB, bx, by = worldOf(b.map, b.x, b.y)
    if continentA ~= continentB then
        return nil
    end
    return math_sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay))
end

-- The entry of the same object close enough to this find, or nil; sizeOf(map) returns the map's size in yards. The
-- map under your feet changes within a few steps at a border or a city's gate, so an entry on another map is compared
-- in the world (ns.WorldDistance, FRV-1009); one on the find's own map goes before it. One of your own placements goes
-- first (the nearest of them), so your object seen again is never taken for another one.
-- A finished one (at now) goes after the placements that stand, whose place and time no sighting changes, and before
-- an object only seen, which its last sighting would move and keep alive
function ns.FindEntry(list, find, sizeOf, now, worldOf)
    local width, height
    if sizeOf then
        width, height = sizeOf(find.map)
    end
    local other, own, ownDistance, finished
    for _, entry in ipairs(list) do
        if entry.key == find.key and MayMerge(entry, find, now) then
            local hover = entry.source == ns.SOURCE_HOVER or find.source == ns.SOURCE_HOVER
            local limit = hover and ns.HOVER_MERGE_RADIUS or ns.MERGE_RADIUS
            local sameMap = entry.map == find.map
            local distance
            if sameMap then
                distance = ns.Distance(entry.x, entry.y, find.x, find.y, width, height)
            else
                distance = ns.WorldDistance(entry, find, worldOf)
            end
            if distance and distance <= limit then
                if ns.IsFinished(entry, now) then
                    finished = finished or entry
                elseif not entry.owner then
                    if not other or (sameMap and other.map ~= find.map) then
                        other = entry
                    end
                elseif not own or distance < ownDistance then
                    own, ownDistance = entry, distance
                end
            end
        end
    end
    if finished and not own and not (other and other.kind == "p") then
        return finished
    end
    return own or other
end

-- How many known objects that still stand are there by this sender's reports
function ns.CountFrom(list, sender, now)
    local count = 0
    for _, entry in ipairs(list) do
        if entry.sender == sender and entry.expires > now then
            count = count + 1
        end
    end
    return count
end

-- True when a placement reported by others gives the entry its time: a later one is a new object in the same spot, an
-- earlier one the exact time of an object only seen, but never of one you found in range yourself, whose time it would
-- shorten (FRV-1014). Your own placement's time is exact already
local function TakesPlacement(entry, find)
    if entry.owner then
        return false
    end
    if entry.kind == "p" then
        return find.time > entry.time
    end
    local foundInRange = entry.inRange or entry.source == ns.SOURCE_RANGE
    return not foundInRange or find.time >= entry.time
end

-- Add a find (key, map, x, y, time, kind, source, and owner for your own placement) to the list or merge it into
-- the entry of the same object; returns the entry, true when it is a new one, and true when the find's placement time
-- became the entry's (a new object in a known spot). A placement time is exact, a sighting only says the object stood
-- there then, so it lasts at most its lifetime from the latest sighting. now is the time of the call (the find's own
-- when nil, as for a sighting); a find of a finished placement changes nothing. worldOf compares finds of different
-- maps (ns.FindEntry; without it they never meet). A report has its find.sender: the entry it adds or gives a new time
-- counts for that player until another one's report does the same or you see the object. Returns nil and changes nothing
-- when the sender has SENDER_LIMIT of them already and this is none of them
function ns.AddFind(list, find, duration, sizeOf, now, worldOf)
    now = now or find.time
    local entry = ns.FindEntry(list, find, sizeOf, now, worldOf)
    if find.sender and not (entry and entry.sender == find.sender)
        and ns.CountFrom(list, find.sender, now) >= ns.SENDER_LIMIT then
        return nil, false, false
    end
    if not entry then
        entry = {
            key = find.key,
            map = find.map,
            x = find.x,
            y = find.y,
            time = find.time,
            kind = find.kind,
            expires = find.time + duration,
            source = find.source,
            owner = find.owner,
            sender = find.sender,
            alerted = false
        }
        list[#list + 1] = entry
        return entry, true, find.kind == "p"
    end
    if ns.IsFinished(entry, now) then
        return entry, false, false
    end
    local placed = false
    if not find.sender then
        entry.sender = nil
    end
    if find.source == ns.SOURCE_RANGE then
        entry.inRange = true
    end
    if find.kind == "p" then
        if find.owner then
            -- you placed it again: the new one's place and time
            entry.map, entry.x, entry.y = find.map, find.x, find.y
            entry.time = find.time
            entry.expires = find.time + duration
            placed = true
        elseif TakesPlacement(entry, find) then
            entry.kind = "p"
            entry.time = find.time
            entry.expires = find.time + duration
            entry.sender = find.sender
            placed = true
        end
    elseif entry.kind == "s" and find.time > entry.time then
        entry.time = find.time
        entry.expires = find.time + duration
        entry.sender = find.sender
    end
    if entry.source == ns.SOURCE_HOVER and find.source ~= ns.SOURCE_HOVER then
        -- an exact place replaces where you stood when you saw it
        entry.map, entry.x, entry.y = find.map, find.x, find.y
        entry.source = find.source
    elseif entry.map ~= find.map and find.source == ns.SOURCE_RANGE then
        -- you are at it, on the other map: it belongs to the zone you are in (its list, the arrow)
        entry.map, entry.x, entry.y = find.map, find.x, find.y
    end
    return entry, false, placed
end

-- Remove the entries whose time is over (a placement stays FINISHED_GRACE longer); returns them
function ns.Prune(list, now)
    local removed = {}
    local index = 1
    while index <= #list do
        local entry = list[index]
        if ns.IsForgotten(entry, now) then
            removed[#removed + 1] = table.remove(list, index)
        else
            index = index + 1
        end
    end
    return removed
end

-- The entries of one map that have not alerted yet, marked as alerted; isShown(entry), when given, leaves out
-- the entries the settings hide now (they stay unmarked and alert once they are shown again). across, when given, is
-- an entry just over the border of this map, which alerts too
function ns.TakeAlerts(list, map, isShown, across)
    local due = {}
    for _, entry in ipairs(list) do
        if (entry.map == map or entry == across) and not entry.alerted and (not isShown or isShown(entry)) then
            entry.alerted = true
            due[#due + 1] = entry
        end
    end
    return due
end

-- After a zone change: the objects of every other zone alert again when you come back
function ns.ResetAlerts(list, map)
    for _, entry in ipairs(list) do
        if entry.map ~= map then
            entry.alerted = false
        end
    end
end

-- Check one saved entry (SavedVariables can hold anything); true when it can be kept
function ns.IsValidEntry(entry, objectsByKey)
    return type(entry) == "table" and objectsByKey[entry.key] ~= nil
        and IsIntegerIn(entry.map, 1, MAX_MAP_ID)
        and type(entry.x) == "number" and entry.x >= 0 and entry.x <= 1
        and type(entry.y) == "number" and entry.y >= 0 and entry.y <= 1
        and type(entry.time) == "number" and type(entry.expires) == "number"
        and (entry.kind == "p" or entry.kind == "s")
        and type(entry.source) == "string"
end

--------------------------------------------------------------------------------
-- The alert's sound and look (the settings)
--------------------------------------------------------------------------------

-- True when the search text is part of one of the names given after it (any case, as plain text, spaces around it
-- ignored); an empty search matches everything. The settings' feature search asks it with a feature's name and
-- its profession's
function ns.MatchesSearch(search, ...)
    if type(search) ~= "string" then
        return true
    end
    search = string_lower((search:gsub("^%s+", ""):gsub("%s+$", "")))
    if search == "" then
        return true
    end
    for index = 1, select("#", ...) do
        local name = select(index, ...)
        if type(name) == "string" and string_find(string_lower(name), search, 1, true) then
            return true
        end
    end
    return false
end

-- Words a sound's name keeps in capitals
local SOUND_ACRONYMS = { UI = true, IG = true, GS = true, PVP = true, LFG = true, NPC = true, AH = true }

-- A SOUNDKIT key as a readable name: "RAID_WARNING" -> "Raid Warning", "UI_EPICLOOT_TOAST" -> "UI Epicloot Toast"
function ns.SoundName(key)
    local words = {}
    for word in key:gmatch("[^_]+") do
        local upper = string_upper(word)
        if SOUND_ACRONYMS[upper] then
            words[#words + 1] = upper
        else
            words[#words + 1] = string_upper(string_sub(word, 1, 1)) .. string_lower(string_sub(word, 2))
        end
    end
    return table_concat(words, " ")
end

-- Every sound of a SOUNDKIT table as { key, name, id }, A-Z by its readable name (the key breaks a tie)
function ns.SoundList(soundKit)
    local list = {}
    if type(soundKit) ~= "table" then
        return list
    end
    for key, id in pairs(soundKit) do
        if type(key) == "string" and type(id) == "number" then
            list[#list + 1] = { key = key, name = ns.SoundName(key), sortName = string_lower(ns.SoundName(key)), id = id }
        end
    end
    table_sort(list, function(a, b)
        if a.sortName ~= b.sortName then
            return a.sortName < b.sortName
        end
        return a.key < b.key
    end)
    return list
end

-- True for a number that is not NaN or infinite
local function IsFinite(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- A saved position: a new table { x, y } of offsets from the screen center, or nil (the default place)
function ns.CleanPosition(value)
    if type(value) == "table" and IsFinite(value.x) and IsFinite(value.y) then
        return { x = value.x, y = value.y }
    end
    return nil
end

--------------------------------------------------------------------------------
-- Priorities: the order of the alerts and the TomTom arrow's target (FRV-263 to FRV-265)
--------------------------------------------------------------------------------

-- An object's priority, 1 (highest) to the lowest (Data.lua); objectsByKey maps keys to objects
function ns.PriorityOf(key, objectsByKey)
    local object = objectsByKey and objectsByKey[key]
    if object and type(object.priority) == "number" then
        return object.priority
    end
    return ns.LOWEST_PRIORITY or 3
end

-- True when alert a goes above alert b: the higher priority (the lower number) first, then the newer one (the later
-- time, then the later number in the order they came). An alert is { priority, at, seq }
function ns.AlertBefore(a, b)
    if a.priority ~= b.priority then
        return a.priority < b.priority
    end
    if a.at ~= b.at then
        return a.at > b.at
    end
    return a.seq > b.seq
end

-- The line under the shown alerts: "... and 4 more Camp Features", "... and 1 more Camp Feature", nil for none
function ns.MoreText(count)
    if type(count) ~= "number" or count < 1 then
        return nil
    end
    if count == 1 then
        return L.ALERT_MORE_ONE
    end
    return string_format(L.ALERT_MORE, count)
end

-- The chat lines of a burst of alerts ({ text, priority, at, seq }): the max first in the order of AlertBefore, then
-- one line for the rest
function ns.BurstLines(alerts, max)
    local sorted = {}
    for index, alert in ipairs(alerts) do
        sorted[index] = alert
    end
    table_sort(sorted, ns.AlertBefore)
    local lines = {}
    for index = 1, math_min(max, #sorted) do
        lines[index] = sorted[index].text
    end
    local more = ns.MoreText(#sorted - #lines)
    if more then
        lines[#lines + 1] = more
    end
    return lines
end

-- True when candidate a takes the arrow before b: the higher priority, then the nearer one (no distance is the
-- farthest), then the newer one (its entry's time), then the key (so equal finds never take turns)
local function ArrowBefore(a, b)
    if a.priority ~= b.priority then
        return a.priority < b.priority
    end
    local da, db = a.distance or math.huge, b.distance or math.huge
    if da ~= db then
        return da < db
    end
    if a.entry.time ~= b.entry.time then
        return a.entry.time > b.entry.time
    end
    return a.entry.key < b.entry.key
end

-- The find the TomTom arrow points to; candidates are { entry, priority, distance (yards or nil) }; nil for none
function ns.PickArrowTarget(candidates)
    local best
    for _, candidate in ipairs(candidates) do
        if not best or ArrowBefore(candidate, best) then
            best = candidate
        end
    end
    return best
end

--------------------------------------------------------------------------------
-- Measuring how fast an object alerts (/fcf debug timing, FRV-262)
--------------------------------------------------------------------------------

-- The ways that notice an object, in the order /fcf debug prints them
ns.WAYS = { "cursor", "data", "poll", "soft", "plate", "range", "placed", "shared" }

-- Seconds with two decimals
local function Round(seconds)
    return math_floor(seconds * 100 + 0.5) / 100
end

-- Note that a way noticed an object at a moment (GetTime); notices is a table kept by the caller, key -> notice.
-- A notice older than keep seconds since its last sighting starts again. A way that comes after the alert is added
-- to the alert's record, so the record shows every way and when it came
function ns.AddNotice(notices, key, way, at, keep)
    local notice = notices[key]
    if notice and at - notice.last > keep then
        notice = nil
    end
    if not notice then
        notice = { first = at, last = at, ways = {} }
        notices[key] = notice
    end
    notice.last = at
    if at < notice.first then
        notice.first = at
    end
    if not notice.ways[way] then
        notice.ways[way] = at
        if notice.record then
            notice.record.ways[way] = Round(at - notice.first)
        end
    end
    return notice
end

-- The record of an alert from its notice: { key, at (time()), delay (seconds from the first notice), ways (way ->
-- seconds from the first notice), source }; nil without a notice
function ns.TimingRecord(notice, key, alertAt, now, source)
    if not notice then
        return nil
    end
    local record = { key = key, at = now, delay = Round(alertAt - notice.first), ways = {}, source = source }
    for way, at in pairs(notice.ways) do
        record.ways[way] = Round(at - notice.first)
    end
    notice.record = record
    return record
end

-- "world cursor +0.00, name arrived +0.40" (the ways by their time, then in the order of WAYS)
function ns.TimingWays(record)
    local order = {}
    for index, way in ipairs(ns.WAYS) do
        order[way] = index
    end
    local ways = {}
    for way in pairs(record.ways) do
        if order[way] then
            ways[#ways + 1] = way
        end
    end
    table_sort(ways, function(a, b)
        if record.ways[a] ~= record.ways[b] then
            return record.ways[a] < record.ways[b]
        end
        return order[a] < order[b]
    end)
    local parts = {}
    for index, way in ipairs(ways) do
        parts[index] = string_format("%s +%.2f", L["WAY_" .. string_upper(way)], record.ways[way])
    end
    return table_concat(parts, ", ")
end

-- Saved timing records as a clean list of the newest max (SavedVariables can hold anything)
function ns.CleanTimings(list, objectsByKey, max)
    local kept = {}
    if type(list) ~= "table" then
        return kept
    end
    for _, record in ipairs(list) do
        if type(record) == "table" and objectsByKey[record.key] and type(record.at) == "number"
            and type(record.delay) == "number" and type(record.ways) == "table" then
            local ways = {}
            for way, seconds in pairs(record.ways) do
                if type(way) == "string" and type(seconds) == "number" then
                    ways[way] = seconds
                end
            end
            kept[#kept + 1] = { key = record.key, at = record.at, delay = record.delay, ways = ways,
                source = type(record.source) == "string" and record.source or nil }
        end
    end
    while #kept > max do
        table.remove(kept, 1)
    end
    return kept
end

-- A unit's GUID read: its type ("GameObject", "Creature" or "Vehicle", what a camp feature can be) and the object's
-- or creature's ID (the sixth field, "GameObject-0-<server>-<instance>-<zone>-<ID>-<spawn>"); nil for anything else,
-- players and pets among them (a pet or a player can be named like a camp feature)
function ns.GUIDInfo(guid)
    if type(guid) ~= "string" then
        return nil
    end
    local fields = {}
    for field in guid:gmatch("[^%-]+") do
        fields[#fields + 1] = field
    end
    local kind = fields[1]
    if kind ~= "GameObject" and kind ~= "Creature" and kind ~= "Vehicle" then
        return nil
    end
    return kind, tonumber(fields[6])
end
