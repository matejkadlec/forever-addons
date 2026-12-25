local addonName, ns = ...

-- ForeverCampFeatures: tells you when a camp object (campfire, Iron Oven, Tanning Rack, ...) is near, where it is,
-- and puts a TomTom waypoint on it. It learns about objects three ways (Detect.lua, Share.lua): a recipe you know
-- that needs the object nearby (in range), the object's tooltip under your cursor (hover), and reports of other
-- players who run the AddOn (shared, the long range). This file holds the saved data, the names of the objects,
-- your position, the list of known objects, what a change of the settings does and the slash commands; the settings
-- themselves are declared in SettingsList.lua.

local L = ns.L

local print = print
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim
local table_concat = table.concat
local table_sort = table.sort
local CreateFrame = CreateFrame
local GetTime = GetTime
local time = time

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000",
    GREY = "|cFF9D9D9D"
}

local ADDON_PREFIX = "FCF"
local ADDON_FULL_NAME = "Forever Camp Features"
local SLASH_COMMAND = "/fcf"
-- Seconds between the checks (range, the world cursor, the soft target, the arrow, expiry, zone): 4 a second, so
-- what the client tells without an event is reported within a quarter of a second (FRV-262)
local TICK = 0.25
-- The timing records kept in the saved settings (/fcf debug timing)
local MAX_TIMINGS = 20
-- A notice starts again after this many seconds without a sighting of its object
local NOTICE_KEEP = 30

ns.ADDON_PREFIX = ADDON_PREFIX
ns.ADDON_FULL_NAME = ADDON_FULL_NAME
-- its folder, as the game and TomTom name it
ns.ADDON_NAME = addonName
ns.COLOR = COLOR

--------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------

-- Format general messages with prefix and optional value
local function FormatMessage(prefix, msg, value)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, prefix)
    if value then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, value)
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
local function FormatErrorMessage(prefix, msg)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %s%s %s|r", COLOR.ORANGE, prefix, COLOR.RED, L.FAILED_TO, msg)
end

ns.FormatMessage = FormatMessage
ns.FormatErrorMessage = FormatErrorMessage

-- Print a message with the AddOn prefix
function ns.Print(msg, value)
    print(FormatMessage(ADDON_PREFIX, msg, value))
end

-- Print an error message with the AddOn prefix
function ns.PrintError(msg)
    print(FormatErrorMessage(ADDON_PREFIX, msg))
end

-- True if the client hides this value from addons (WoW: Forever secret values)
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end
ns.IsSecret = IsSecret

-- "secret" for a hidden value, else the value as text (debug lines)
function ns.ShowValue(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

-- A plain (not secret) string, else nil
function ns.PlainString(value)
    if IsSecret(value) or type(value) ~= "string" then
        return nil
    end
    return value
end

-- Read the AddOn version from the .toc file
local function GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end
ns.GetVersion = GetVersion

--------------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------------

-- The SOUNDKIT ID of a sound key, or nil when the client has no such sound
function ns.SoundKitID(key)
    local id = type(key) == "string" and type(SOUNDKIT) == "table" and SOUNDKIT[key]
    return type(id) == "number" and id or nil
end

-- ForeverCampFeaturesSettings: the settings of "All characters" (SettingsList.lua) and what is one for the account
local saved
-- The last alerts /fcf debug timing measured, kept for the session; saved only while it is on
local timings = {}
-- True from the AddOn's own login on: before it a change of the settings has nothing to apply to
local loggedIn = false

-- Fill in and clean up ForeverCampFeaturesSettings (it can hold anything after an edit or an old version)
local function InitializeSavedData()
    if type(ForeverCampFeaturesSettings) ~= "table" then
        ForeverCampFeaturesSettings = {}
    end
    saved = ForeverCampFeaturesSettings
    ns.LoadSettings(saved)
    -- where the newest alert stands, as offsets from the screen center (nil: the default place, a quarter of the screen
    -- above the center)
    saved.alertPosition = ns.CleanPosition(saved.alertPosition)
    -- placement spells seen: spellID -> object key
    if type(saved.placeSpells) ~= "table" then
        saved.placeSpells = {}
    end
    for spellID, key in pairs(saved.placeSpells) do
        if type(spellID) ~= "number" or not ns.OBJECT_BY_KEY[key] then
            saved.placeSpells[spellID] = nil
        end
    end
    -- per character: the spell focus requirements of the recipes you know (name -> recipe spell ID)
    if type(saved.chars) ~= "table" then
        saved.chars = {}
    end
    for charKey, data in pairs(saved.chars) do
        if type(data) ~= "table" or type(data.foci) ~= "table" then
            saved.chars[charKey] = nil
        end
    end
    -- /fcf debug timing: on or off, and the last alerts it measured while it is on
    if type(saved.debugTiming) ~= "boolean" then
        saved.debugTiming = false
    end
    timings = saved.debugTiming and ns.CleanTimings(saved.timings, ns.OBJECT_BY_KEY, MAX_TIMINGS) or {}
    saved.timings = saved.debugTiming and timings or nil
    -- known objects: drop broken and expired entries (a /reload keeps the live ones and whether they alerted; one whose
    -- text and sound still waited for the end of a fight alerts again, so the /reload does not lose it)
    local known = {}
    if type(saved.known) == "table" then
        local now = time()
        for _, entry in ipairs(saved.known) do
            if ns.IsValidEntry(entry, ns.OBJECT_BY_KEY) and not ns.IsForgotten(entry, now) then
                entry.alerted = entry.alerted == true and not entry.held
                entry.held = nil
                known[#known + 1] = entry
            end
        end
    end
    saved.known = known
end

-- The settings this character uses, its own or those of All characters (nothing is on before ADDON_LOADED)
local NOT_LOADED = {}
function ns.GetDB()
    return ns.settings and ns.settings:Used() or NOT_LOADED
end

-- Where the newest alert stands: { x, y } from the screen center, nil at its default place; one for the account
function ns.AlertPosition()
    return saved and saved.alertPosition
end

-- Move the alerts there (nil: back to the default place)
function ns.SetAlertPosition(position)
    saved.alertPosition = ns.CleanPosition(position)
    ns.ApplyAlertStyle()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

-- True when the object is switched on in the settings
function ns.IsObjectEnabled(key)
    return saved ~= nil and ns.GetDB().objects[key] ~= false
end

-- The known objects that still stand (empty before ADDON_LOADED), without the finished placements
function ns.Known()
    local standing = {}
    local now = time()
    for _, entry in ipairs(saved and saved.known or {}) do
        if not ns.IsFinished(entry, now) then
            standing[#standing + 1] = entry
        end
    end
    return standing
end

-- What tells this character from your others in the saved data: its GUID when the client gives it, else its name
function ns.CharKey()
    local guid = UnitGUID and UnitGUID("player")
    return ns.PlainString(guid) or ns.PlainString(UnitName("player")) or "?"
end

-- This character's saved data
function ns.CharData()
    if not saved then
        return { foci = {} }
    end
    local charKey = ns.CharKey()
    local data = saved.chars[charKey]
    if not data then
        data = { foci = {} }
        saved.chars[charKey] = data
    end
    return data
end

--------------------------------------------------------------------------------
-- Object names (the client's language)
--------------------------------------------------------------------------------

-- Lowercase name -> object: the English names, and the client's names of each object's recipe, camp item and
-- placement spell (a recipe and its object share their name, a campfire's kit item does not). A name or spell
-- that two objects claim (a shared "place" spell, say) is false: it matches neither.
local nameIndex = {}
-- Placement spell ID -> object (from the camp items, and casts seen before)
local placeSpells = {}
-- The client's display name per object key
local localNames = {}

-- Map a key to an object in an index; a second object for the same key makes it ambiguous
local function Claim(index, key, object)
    local current = index[key]
    if current == nil then
        index[key] = object
    elseif current ~= object then
        index[key] = false
    end
end

-- Add a name of an object to the index
local function IndexName(name, object)
    name = ns.PlainString(name)
    if name and name ~= "" then
        Claim(nameIndex, string_lower(name), object)
    end
end

-- Read the client's names and placement spell of one object (an item's data may still be loading)
local function RefreshObjectNames(object)
    IndexName(object.name, object)
    if object.recipe and C_Spell and C_Spell.GetSpellName then
        local recipeName = ns.PlainString(C_Spell.GetSpellName(object.recipe))
        if recipeName then
            IndexName(recipeName, object)
            localNames[object.key] = recipeName
        end
    end
    if not (object.item and C_Item) then
        return
    end
    local itemName = C_Item.GetItemNameByID and ns.PlainString(C_Item.GetItemNameByID(object.item))
    if itemName and not object.kit then
        IndexName(itemName, object)
        localNames[object.key] = localNames[object.key] or itemName
    end
    if C_Item.GetItemSpell then
        local spellName, spellID = C_Item.GetItemSpell(object.item)
        if type(spellID) == "number" and not IsSecret(spellID) then
            Claim(placeSpells, spellID, object)
            object.placeSpell = spellID
            IndexName(spellName, object)
        end
    end
    if not itemName and C_Item.RequestLoadItemDataByID then
        C_Item.RequestLoadItemDataByID(object.item)
    end
end

-- Read every object's names (at login, again when item data arrives)
function ns.RefreshNames()
    for _, object in ipairs(ns.OBJECTS) do
        RefreshObjectNames(object)
    end
    if saved then
        for spellID, key in pairs(saved.placeSpells) do
            Claim(placeSpells, spellID, ns.OBJECT_BY_KEY[key])
        end
    end
end

-- Refresh the object whose camp item just loaded
local function OnItemLoaded(itemID)
    for _, object in ipairs(ns.OBJECTS) do
        if object.item == itemID then
            RefreshObjectNames(object)
            ns.RebuildProbes()
        end
    end
end

-- The object with this name (any case), or nil
function ns.MatchName(text)
    text = ns.PlainString(text)
    if not text then
        return nil
    end
    return nameIndex[string_lower(strtrim(text))] or nil
end

-- The object placed by this spell, or nil
function ns.ObjectForPlaceSpell(spellID)
    return placeSpells[spellID] or nil
end

-- Remember a placement spell found by its name
function ns.LearnPlaceSpell(spellID, object)
    Claim(placeSpells, spellID, object)
    if saved then
        saved.placeSpells[spellID] = object.key
    end
end

-- The object's name as the player's client writes it
function ns.ObjectName(object)
    return localNames[object.key] or object.name
end

--------------------------------------------------------------------------------
-- Maps and your position
--------------------------------------------------------------------------------

local mapSizes = {}

-- The zone a map belongs to: a building's or a cave's map counts as the zone around it
function ns.ZoneOf(mapID)
    local zone = mapID
    for _ = 1, 10 do
        local info = C_Map.GetMapInfo(zone)
        if not info then
            break
        end
        local isInside = info.mapType == Enum.UIMapType.Micro or info.mapType == Enum.UIMapType.Dungeon
        if not (isInside and info.parentMapID and info.parentMapID > 0) then
            break
        end
        zone = info.parentMapID
    end
    return zone
end

-- Your zone's map and your position on it (x, y 0-1); the map alone where the client gives no position
-- (instances), nothing where it gives no map
function ns.PlayerPosition()
    local best = C_Map.GetBestMapForUnit("player")
    if IsSecret(best) or type(best) ~= "number" then
        return nil
    end
    local zone = ns.ZoneOf(best)
    local position = C_Map.GetPlayerMapPosition(zone, "player")
    if not position and zone ~= best then
        zone = best
        position = C_Map.GetPlayerMapPosition(best, "player")
    end
    if not position then
        return zone
    end
    local x, y = position:GetXY()
    if IsSecret(x) or IsSecret(y) or type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then
        return zone
    end
    return zone, x, y
end

-- A map's name ("Ironforge")
function ns.MapName(mapID)
    local info = mapID and C_Map.GetMapInfo(mapID)
    return (info and ns.PlainString(info.name)) or L.UNKNOWN_ZONE
end

-- A map's size in yards (cached; 0, 0 when the client does not know it)
function ns.MapSize(mapID)
    local size = mapSizes[mapID]
    if not size then
        local width, height = 0, 0
        if C_Map.GetMapWorldSize then
            width, height = C_Map.GetMapWorldSize(mapID)
        end
        if IsSecret(width) or IsSecret(height) or type(width) ~= "number" or type(height) ~= "number" then
            width, height = 0, 0
        end
        size = { width, height }
        mapSizes[mapID] = size
    end
    return size[1], size[2]
end

-- A spot of a map in the world: the continent's ID and the place on it in yards, so spots of two maps can be compared;
-- nil where the client gives none
function ns.WorldPosition(mapID, x, y)
    if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then
        return nil
    end
    local ok, continent, position = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if not ok or IsSecret(continent) or type(continent) ~= "number" or IsSecret(position) or type(position) ~= "table" then
        return nil
    end
    local worldX, worldY = position:GetXY()
    if IsSecret(worldX) or IsSecret(worldY) or type(worldX) ~= "number" or type(worldY) ~= "number" then
        return nil
    end
    return continent, worldX, worldY
end

-- Yards from you to an entry, or nil when you are elsewhere
function ns.DistanceTo(entry)
    local map, x, y = ns.PlayerPosition()
    if map ~= entry.map or not x then
        return nil
    end
    local width, height = ns.MapSize(map)
    return ns.Distance(x, y, entry.x, entry.y, width, height)
end

--------------------------------------------------------------------------------
-- Known objects
--------------------------------------------------------------------------------

local currentZone

-- True when this known object shows (the list, alerts, waypoints): it still stands, its object is on, and a shared one
-- only with "Show objects others found" on (switching either off also hides what is known already)
function ns.IsEntryShown(entry)
    return not ns.IsFinished(entry, time()) and ns.IsObjectEnabled(entry.key)
        and not (entry.source == ns.SOURCE_SHARED and not ns.GetDB().showShared)
end

-- True for an object this character placed while "Alert for camp features I place" is off: no alert of any kind
local function IsQuietOwn(entry)
    return not ns.GetDB().alertOwn and entry.owner ~= nil and entry.owner == ns.CharKey()
end

-- True when this known object may alert now
local function MayAlert(entry)
    return ns.IsEntryShown(entry) and not IsQuietOwn(entry)
end

-- Yards from you to an entry for "Shared camp features only within", also over a map's border; nil where the client gives
-- no position or no size of the map: there the limit does not apply
local function ReachDistance(entry)
    local map, x, y = ns.PlayerPosition()
    if not x then
        return nil
    end
    if map == entry.map then
        local width, height = ns.MapSize(map)
        return width > 0 and height > 0 and ns.Distance(x, y, entry.x, entry.y, width, height) or nil
    end
    return ns.WorldDistance(entry, { map = map, x = x, y = y }, ns.WorldPosition)
end

-- Alert the objects of your zone that have not alerted yet (Alert.lua), and across, a known one just over its border.
-- A shared one farther away than the settings' limit stays due (CheckReach), unless it is seen, the one you just found
-- yourself
local function AlertDue(across, seen)
    local limit = ns.GetDB().sharedDistance
    if not ns.GetDB().enabled or not currentZone then
        return
    end
    local function IsDue(entry)
        return MayAlert(entry) and (entry == seen or limit == 0 or entry.source ~= ns.SOURCE_SHARED
            or not ns.IsBeyond(ReachDistance(entry), limit))
    end
    for _, entry in ipairs(ns.TakeAlerts(saved.known, currentZone, IsDue, across)) do
        ns.ShowAlert(entry)
    end
end

-- At every check while "Shared camp features only within" is on, and once after it was switched off: a shared object you
-- have come close enough to alerts now
local lastLimit = 0
local function CheckReach()
    local limit = ns.GetDB().sharedDistance
    if limit > 0 or lastLimit > 0 then
        AlertDue()
    end
    lastLimit = limit
end

--------------------------------------------------------------------------------
-- How fast an object alerts (/fcf debug timing, FRV-262)
--------------------------------------------------------------------------------

-- The open notices: key -> { first, last, ways (way -> GetTime()), record }
local notices = {}

-- A way noticed an object at a moment (GetTime(), now when nil)
function ns.NoticeObject(key, way, at)
    ns.AddNotice(notices, key, way, at or GetTime(), NOTICE_KEEP)
end

-- An object alerts: keep how fast that was (the last MAX_TIMINGS, saved only with timing on), and with timing on say it in
-- the chat
function ns.NoteAlert(entry)
    local notice = notices[entry.key]
    local now = GetTime()
    if not notice or now - notice.last > NOTICE_KEEP then
        return
    end
    local record = ns.TimingRecord(notice, entry.key, now, time(), entry.source)
    timings[#timings + 1] = record
    while #timings > MAX_TIMINGS do
        table.remove(timings, 1)
    end
    if saved.debugTiming then
        ns.Print(string_format(L.TIMING_ALERT, ns.ObjectName(ns.OBJECT_BY_KEY[entry.key]), record.delay,
            ns.TimingWays(record)))
    end
end

-- Switch /fcf debug timing on or off
local function ToggleTiming()
    saved.debugTiming = not saved.debugTiming
    saved.timings = saved.debugTiming and timings or nil
    ns.Print(saved.debugTiming and L.TIMING_ON or L.TIMING_OFF)
end

-- /fcf debug reset: every known object may alert once more, those of your zone now; your own placements stay quiet, as
-- when placed
local function ResetAlerted()
    local count = 0
    for _, entry in ipairs(saved.known) do
        if not entry.placedByYou then
            entry.alerted = false
            entry.held = nil
            count = count + (MayAlert(entry) and 1 or 0)
        end
    end
    ns.Print(L.ALERTS_RESET, tostring(count))
    AlertDue()
end

-- Debug lines of the last measured alerts, the newest first
function ns.DebugTimingLines()
    local lines = {}
    for index = #timings, math.max(1, #timings - 4), -1 do
        local record = timings[index]
        lines[#lines + 1] = string_format(L.DEBUG_TIMING_LINE, ns.ObjectName(ns.OBJECT_BY_KEY[record.key]),
            ns.FormatAge(time() - record.at), record.delay, ns.TimingWays(record))
    end
    if #lines == 0 then
        lines[1] = L.DEBUG_TIMING_NONE
    end
    return lines
end

-- Take a find of one of the ways: find = { key, map, x, y, time, kind ("p"/"s"), source, way (the timing's name of
-- the way that noticed it; a shared report's is its source), sender (of a shared report) };
-- returns the entry and true when it is new; nil, false and true for a report dropped because its sender has
-- SENDER_LIMIT known objects already (Core.lua). New finds alert in your zone. Your own placement is shared once
-- (also one that merged into a known entry);
-- an object in range is shared when found and again every few minutes while you stay at it (Share.lua), so
-- players who come later hear of it too; only players at the object send, so reports never loop. An object whose
-- time is over is no find, and what is still seen of a finished placement changes nothing and goes to nobody
function ns.ReportFind(find)
    if not ns.GetDB().enabled or not ns.IsObjectEnabled(find.key) then
        return nil, false
    end
    local object = ns.OBJECT_BY_KEY[find.key]
    local now = time()
    if find.time + object.duration <= now then
        return nil, false
    end
    local entry, isNew, placed = ns.AddFind(saved.known, find, object.duration, ns.MapSize, now, ns.WorldPosition)
    if not entry then
        return nil, false, true
    end
    ns.NoticeObject(find.key, find.way or find.source)
    if ns.IsFinished(entry, now) then
        return entry, false
    end
    if not isNew then
        -- a hover find that just got its exact place takes its waypoint along (Alert.lua)
        ns.MoveWaypoint(entry)
    end
    if isNew and find.source == ns.SOURCE_PLACED then
        -- you just placed it: no alert now; finding it in range or by hovering alerts like any object only with
        -- "Alert for camp features I place" on, or on another character of yours
        entry.alerted = true
        entry.placedByYou = true
    elseif not isNew and entry.placedByYou and not IsQuietOwn(entry)
        and (find.source == ns.SOURCE_RANGE or find.source == ns.SOURCE_HOVER) then
        entry.placedByYou = nil
        entry.alerted = false
    end
    if find.source == ns.SOURCE_PLACED and placed then
        -- your placement, also one in a spot already known: the others' copy must get its new time at once
        ns.ShareEntry(entry, true)
    elseif find.source == ns.SOURCE_RANGE then
        ns.ShareEntry(entry)
    end
    -- an object known on the neighbouring map that you see from here, or that is reported on your map too, alerts now:
    -- this find has no entry of its own that would
    local fromHere = find.source ~= ns.SOURCE_SHARED or find.map == currentZone
    AlertDue(entry.map ~= find.map and fromHere and entry or nil, find.source ~= ns.SOURCE_SHARED and entry or nil)
    return entry, isNew
end

-- Drop the expired objects and their waypoints; a finished placement stays known a little longer, its waypoint goes now
local function PruneKnown()
    local now = time()
    for _, entry in ipairs(ns.Prune(saved.known, now)) do
        ns.RemoveWaypoint(entry)
    end
    for _, entry in ipairs(saved.known) do
        if ns.IsFinished(entry, now) then
            ns.RemoveWaypoint(entry)
        end
    end
end

-- True when this known object may have a waypoint: none while the AddOn is off
local function MayHaveWaypoint(entry)
    return ns.GetDB().enabled and ns.IsEntryShown(entry)
end

-- True when this known object may get back the waypoint the settings took away
local function MayReturnWaypoint(entry)
    return ns.GetDB().enabled and MayAlert(entry)
end

-- The settings changed what shows: the waypoints follow at once (Alert.lua), the arrow at the next check
local function UpdateWaypoints()
    PruneKnown()
    ns.UpdateWaypoints(MayHaveWaypoint, MayReturnWaypoint)
end

-- Follow your zone: its objects that have not alerted yet do now. With "Alert me only once per feature" off,
-- leaving a zone also lets its objects alert again when you come back
local function UpdateZone()
    local zone = ns.PlayerPosition()
    if zone and zone ~= currentZone then
        currentZone = zone
        if not ns.GetDB().alertOnce then
            ns.ResetAlerts(saved.known, zone)
        end
        AlertDue()
    end
end

-- Your current zone's map (nil before the first check)
function ns.CurrentZone()
    return currentZone
end

-- True once the waypoints of the known objects were set again after this login or /reload
local waypointsRestored = false

-- The work of every check (4 a second): expiry, zone, the shared objects you came close to, the alerts held during a
-- fight that is over (Alert.lua), the in-range check, the world cursor and the soft target (Detect.lua), what could not
-- go out to the others yet (Share.lua), the arrow (Alert.lua); the first one after a login or /reload, when every AddOn
-- has loaded, also gives the known objects their waypoints back (Alert.lua)
local function Tick()
    if not ns.GetDB().enabled then
        return
    end
    PruneKnown()
    UpdateZone()
    if not waypointsRestored then
        waypointsRestored = true
        ns.RestoreWaypoints(saved.known, MayAlert)
    end
    CheckReach()
    ns.ReleaseHeld(saved.known, MayAlert)
    ns.PollRange()
    ns.PollNear()
    ns.SharePending(saved.known)
    ns.CheckArrow()
end

--------------------------------------------------------------------------------
-- Enable / disable
--------------------------------------------------------------------------------

local ticker

local function StartTicker()
    if not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(TICK, Tick)
    end
end

local function StopTicker()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

-- Apply the enabled state and the settings to every part. changedNow: the player just changed what the channel
-- depends on (/fcf on or off, a sharing option, another set of settings), so out of combat it is joined or left at once
-- and a player who reloads right after is not left in it; the scheduled check follows as always (Share.lua: never right
-- at login, never in combat, again while a join or a leave has not taken)
function ns.ApplySettings(changedNow)
    if ns.GetDB().enabled then
        StartTicker()
    else
        StopTicker()
        -- nothing waits for the end of a fight any more
        for _, entry in ipairs(saved.known) do
            entry.held = nil
        end
    end
    UpdateWaypoints()
    if changedNow then
        -- does nothing in combat (Share.lua), the scheduled check then waits for the fight to end
        ns.UpdateChannel(true)
    end
    ns.ScheduleChannel()
    ns.ApplyAlertStyle()
end

-- What a change of these settings needs besides ApplySettings: the look alone, or the channel at once
local LOOK = { alertSeconds = true, alertFont = true, alertFontSize = true, alertTextColor = true,
    alertBackground = true, alertBackgroundOpacity = true, alertSoundKit = true }
local CHANNEL = { enabled = true, share = true, showShared = true, shareWith = true }

-- Clear the screen when the text or the AddOn is off now: the preview of the Move button goes too
local function HideWhenOff()
    local db = ns.GetDB()
    if not (db.enabled and db.alertText) then
        ns.HideAlerts()
    end
end

-- One setting of the set in use changed
local function ApplySetting(path)
    if LOOK[path] then
        ns.ApplyAlertStyle()
        return
    end
    HideWhenOff()
    ns.ApplySettings(CHANNEL[path])
    if path == "enabled" then
        ns.Print(string_format(ns.GetDB().enabled and L.ENABLED or L.DISABLED, ADDON_FULL_NAME))
    end
end

-- The set in use changed as a whole: another one, Defaults, Undo, an import
function ns.OnSetReplaced()
    if loggedIn then
        HideWhenOff()
        ns.ApplySettings(true)
    end
end

-- Change one setting (SettingsList.lua) of a set: the one the page shows, or, without key, the one in use. A value that
-- is not valid changes nothing; a set that is not in use is only saved
function ns.SetOption(path, value, key)
    local settings = ns.settings
    if settings:Change(key or settings:GetUsedKey(), path, value) then
        ApplySetting(path)
    end
    settings:Refresh()
end

-- Turn the AddOn on or off without a reload
function ns.SetAddonEnabled(enabled)
    if ns.GetDB().enabled == enabled then
        ns.Print(string_format(enabled and L.ALREADY_ENABLED or L.ALREADY_DISABLED, ADDON_FULL_NAME))
        return
    end
    ns.SetOption("enabled", enabled)
end

-- Switch several objects of a set (key: as SetOption's) on or off: the waypoints and the settings page follow
local function SetObjects(objects, enabled, key)
    local settings = ns.settings
    key = key or settings:GetUsedKey()
    local isUsed = false
    for _, object in ipairs(objects) do
        isUsed = settings:Change(key, "objects." .. object.key, enabled) or isUsed
    end
    if isUsed then
        UpdateWaypoints()
    end
    settings:Refresh()
end

-- Switch one object on or off
function ns.SetObjectEnabled(objectKey, enabled, key)
    SetObjects({ ns.OBJECT_BY_KEY[objectKey] }, enabled, key)
end

-- Switch every object on or off
function ns.SetAllObjects(enabled, key)
    SetObjects(ns.OBJECTS, enabled, key)
end

-- Switch every object of one profession on, or off when all of them are on already (a click on the profession's
-- name in the settings); returns the new state, nil for a profession without objects
function ns.ToggleProfession(profession, key)
    local set = ns.settings:GetSet(key or ns.settings:GetUsedKey())
    local objects, allOn = {}, true
    for _, object in ipairs(ns.OBJECTS) do
        if object.profession == profession then
            objects[#objects + 1] = object
            allOn = allOn and set.objects[object.key]
        end
    end
    if #objects == 0 then
        return nil
    end
    SetObjects(objects, not allOn, key)
    return not allOn
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local FCF = CreateFrame("Frame")
FCF:RegisterEvent("ADDON_LOADED")
FCF:RegisterEvent("PLAYER_LOGIN")
FCF:RegisterEvent("PLAYER_ENTERING_WORLD")
FCF:RegisterEvent("ZONE_CHANGED_NEW_AREA")
FCF:RegisterEvent("ITEM_DATA_LOAD_RESULT")

FCF:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            InitializeSavedData()
            ns.RegisterSettingsPanel()
            self:UnregisterEvent("ADDON_LOADED")
        end
        return
    end
    if not saved then
        return
    end
    if event == "PLAYER_LOGIN" then
        loggedIn = true
        ns.RefreshNames()
        ns.InitDetect()
        ns.InitShare()
        ns.ApplySettings()
        -- no "loaded" line of its own: JimsForeverAddOns.lua prints the one [JFA] line for every AddOn
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.ScheduleChannel()
        if ns.GetDB().enabled then
            UpdateZone()
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        if ns.GetDB().enabled then
            UpdateZone()
        end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        local itemID, success = ...
        if success and not IsSecret(itemID) then
            OnItemLoaded(itemID)
        end
    end
end)

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- "placed 3 min ago" / "seen 3 min ago" for an entry
function ns.AgeText(entry)
    local age = ns.FormatAge(time() - entry.time)
    return string_format(entry.kind == "p" and L.PLACED_AGO or L.SEEN_AGO, age)
end

-- One line of the list: name, place, distance, age, how it was found
local function EntryLine(entry)
    local object = ns.OBJECT_BY_KEY[entry.key]
    local parts = { ns.FormatCoords(entry.x, entry.y) }
    local distance = ns.DistanceTo(entry)
    if distance then
        parts[#parts + 1] = ns.FormatDistance(distance)
    end
    parts[#parts + 1] = ns.AgeText(entry)
    parts[#parts + 1] = L["SOURCE_" .. string.upper(entry.source)]
    return string_format("  %s%s %s%s|r", COLOR.ORANGE, ns.ObjectName(object), COLOR.YELLOW, table_concat(parts, " · "))
end

-- The known objects of your zone, nearest first, and nothing else (no pointer to the help: FRV-181)
local function PrintList()
    if not ns.GetDB().enabled then
        ns.Print(string_format(L.DISABLED_HINT, ADDON_FULL_NAME, SLASH_COMMAND))
        return
    end
    PruneKnown()
    local zone = ns.PlayerPosition()
    local entries, distances = {}, {}
    for _, entry in ipairs(saved.known) do
        if entry.map == zone and ns.IsEntryShown(entry) then
            entries[#entries + 1] = entry
            distances[entry] = ns.DistanceTo(entry) or math.huge
        end
    end
    table_sort(entries, function(a, b)
        if distances[a] ~= distances[b] then
            return distances[a] < distances[b]
        end
        return a.time > b.time
    end)
    local zoneName = zone and ns.MapName(zone) or L.UNKNOWN_ZONE
    if #entries == 0 then
        ns.Print(string_format(L.LIST_EMPTY, zoneName))
    else
        ns.Print(string_format(L.LIST_HEADER, zoneName), tostring(#entries))
        for _, entry in ipairs(entries) do
            print(EntryLine(entry))
        end
    end
end

-- Print the help text
local function PrintHelp()
    ns.Print(L.HELP_HEADER)
    local lines = {
        { "", L.HELP_LIST },
        { " on", L.HELP_ON },
        { " off", L.HELP_OFF },
        { " test", L.HELP_TEST },
        { " options", L.HELP_OPTIONS },
        { " debug", L.HELP_DEBUG },
        { " debug objects", L.HELP_DEBUG_OBJECTS },
        { " debug timing", L.HELP_DEBUG_TIMING },
        { " debug reset", L.HELP_DEBUG_RESET },
        { " help", L.HELP_HELP }
    }
    for _, line in ipairs(lines) do
        print(string_format("  %s%s%s %s- %s|r", COLOR.ORANGE, SLASH_COMMAND, line[1], COLOR.YELLOW, line[2]))
    end
end

-- Print what each way of finding objects sees right now (for the in-game test)
local function PrintDebug(args)
    if args == "timing" then
        ToggleTiming()
        return
    end
    if args == "reset" then
        ResetAlerted()
        return
    end
    if args == "objects" then
        ns.Print(L.DEBUG_OBJECTS_HEADER)
        for _, line in ipairs(ns.DebugObjectLines()) do
            print("  " .. line)
        end
        return
    end
    ns.Print(string_format(L.DEBUG_HEADER, ADDON_FULL_NAME, GetVersion()),
        ns.GetDB().enabled and L.ON or L.OFF)
    local map, x, y = ns.PlayerPosition()
    local best = C_Map.GetBestMapForUnit("player")
    if map then
        ns.Print(L.DEBUG_POSITION, string_format("%s (map %s, best map %s) %s", ns.MapName(map), tostring(map),
            IsSecret(best) and "secret" or tostring(best), x and ns.FormatCoords(x, y) or L.DEBUG_NO_POSITION))
    else
        ns.Print(L.DEBUG_POSITION, L.DEBUG_NO_MAP)
    end
    local sections = {
        { L.DEBUG_RANGE, ns.DebugRangeLines() },
        { L.DEBUG_HOVER, ns.DebugHoverLines() },
        { L.DEBUG_PLACED, ns.DebugPlaceLines() },
        { L.DEBUG_SHARED, ns.DebugShareLines() },
        { L.DEBUG_SOFT, ns.DebugSoftLines() },
        { L.DEBUG_WAYPOINTS, ns.DebugWaypointLines() },
        { string_format(L.DEBUG_TIMING, saved.debugTiming and L.ON or L.OFF), ns.DebugTimingLines() }
    }
    for _, section in ipairs(sections) do
        ns.Print(section[1])
        for _, line in ipairs(section[2]) do
            print("  " .. COLOR.YELLOW .. line .. "|r")
        end
    end
    local known, inZone = ns.Known(), 0
    for _, entry in ipairs(known) do
        if entry.map == currentZone then
            inZone = inZone + 1
        end
    end
    ns.Print(L.DEBUG_KNOWN, string_format(L.DEBUG_KNOWN_COUNTS, #known, inZone))
end

local function EnableAddon()
    ns.SetAddonEnabled(true)
end

local function DisableAddon()
    ns.SetAddonEnabled(false)
end

local function ShowTest()
    if not ns.GetDB().enabled then
        ns.PrintError(string_format(L.TEST_DISABLED, ADDON_FULL_NAME))
        return
    end
    ns.ShowTestAlert()
end

local function OpenOptions()
    ns.OpenSettings()
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, minArgs = 0, maxArgs = 0 },
    ["off"] = { handler = DisableAddon, minArgs = 0, maxArgs = 0 },
    ["test"] = { handler = ShowTest, minArgs = 0, maxArgs = 0 },
    ["options"] = { handler = OpenOptions, minArgs = 0, maxArgs = 0 },
    ["debug"] = { handler = PrintDebug, minArgs = 0, maxArgs = 1, values = { objects = true, timing = true, reset = true } },
    ["help"] = { handler = PrintHelp, minArgs = 0, maxArgs = 0 }
}

-- /fcf (also /campfeatures): without a subcommand it lists the known objects of your zone
SLASH_FCF1 = SLASH_COMMAND
SLASH_FCF2 = "/campfeatures"
SlashCmdList["FCF"] = function(msg)
    if not saved then
        return
    end
    local normalizedMsg = string_lower(strtrim(msg or ""))
    if normalizedMsg == "" then
        PrintList()
        return
    end

    local subcommand, rawArgs = strsplit(" ", normalizedMsg, 2)
    local command = SUBCOMMANDS[subcommand]
    rawArgs = strtrim(rawArgs or "")

    if not command then
        ns.PrintError(string_format(L.ERROR_UNKNOWN_COMMAND, subcommand, SLASH_COMMAND))
        return
    end

    local argCount = rawArgs == "" and 0 or select("#", strsplit(" ", rawArgs))
    if argCount < command.minArgs or argCount > command.maxArgs then
        -- "0", or "0-1" for a range
        local expected = command.minArgs == command.maxArgs and tostring(command.maxArgs)
            or string_format("%d-%d", command.minArgs, command.maxArgs)
        ns.PrintError(string_format(L.ERROR_ARGUMENT_COUNT, subcommand, expected))
        return
    end
    if argCount > 0 and command.values and not command.values[rawArgs] then
        local expected = {}
        for value in pairs(command.values) do
            expected[#expected + 1] = value
        end
        table_sort(expected)
        ns.PrintError(string_format(L.ERROR_ARGUMENT_VALUE, rawArgs, subcommand, table_concat(expected, ", ")))
        return
    end

    command.handler(rawArgs)
end
