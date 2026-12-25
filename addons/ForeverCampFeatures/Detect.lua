local _, ns = ...

-- How the AddOn finds objects itself (no API lists the game objects around you):
-- 1. In range: a recipe that needs an object nearby lists it in C_TradeSkillUI.GetRecipeRequirements with a
--    "met" flag (the profession window's "Requires: Iron Oven" turns from red to white on it). The recipes you
--    know are read while a profession window is open; their requirements are asked at every check (4 a second).
-- 2. Hover: the tooltip of the thing under your cursor in the world (WORLD_CURSOR_TOOLTIP_UPDATE,
--    C_TooltipInfo.GetWorldCursor) names a tracked object. The client gives no position of that thing, so the
--    find is "in sight near where you stand" and is not shared. Objects whose name a permanent world object
--    shares (city anvils) are skipped here too. A thing whose name the client is still looking up is read again
--    when its data arrives (TOOLTIP_DATA_UPDATE, as Blizzard's tooltip does), and the world cursor is also read at
--    every check, for a thing that comes under a cursor that does not move (FRV-262).
-- 3. Placed: your own cast that places an object (UNIT_SPELLCAST_SUCCEEDED of the player); Share.lua shares it. The
--    cast comes before any sighting of the object, so it also tells your own objects from others' (FRV-654).
-- 4. Soft target and nameplates (FRV-262): the object the game offers to interact with (PLAYER_SOFT_INTERACT_CHANGED,
--    the "softinteract" unit; only while the player has the interact key on, or plays with a gamepad: the AddOn
--    changes no CVar) is within the interact range, so it counts as in range; a nameplate (NAME_PLATE_UNIT_ADDED)
--    names a feature that is a unit, seen from where you stand, so it counts as in sight.
-- Every value the client can hide (secret values) is checked before use. Each way notes when it noticed an object
-- (ns.ReportFind), so /fcf debug timing can tell how fast an alert came.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tonumber = tonumber
local tostring = tostring
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local wipe = wipe
local GetTime = GetTime
local time = time

local IsSecret = ns.IsSecret
local PlainString = ns.PlainString
local Show = ns.ShowValue

local SPELL_FOCUS = (Enum and Enum.RecipeRequirementType and Enum.RecipeRequirementType.SpellFocus) or 0
-- The type of a unit's tooltip (a player, a pet, a creature)
local UNIT_TOOLTIP = (Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit) or 2
-- Read the recipe list this long after the last profession window event (the list event fires in bursts)
local SCAN_DELAY = 0.5
-- The list event also fires after every craft: read the list again after it only this often (seconds)
local RESCAN_INTERVAL = 30

-- True for a plain true (a secret is never compared)
local function IsTrue(value)
    return not IsSecret(value) and value == true
end

-- True while Blizzard's profession window is open (it loads on demand, so it may not exist yet)
local function IsProfessionWindowShown()
    return ProfessionsFrame ~= nil and ProfessionsFrame:IsShown() == true
end

-- A recipe's name for the debug lines
local function RecipeName(recipeID)
    local name = C_Spell and C_Spell.GetSpellName and PlainString(C_Spell.GetSpellName(recipeID))
    return name or "?"
end

--------------------------------------------------------------------------------
-- 1. In range
--------------------------------------------------------------------------------

-- Recipes asked every second: recipeID -> true
local probes = {}
-- The last answer per probe: recipeID -> { at, window, requirements = { { name, met } }, failed }
local probeState = {}
-- Objects in range at the last check: key -> true
local inRange = {}
-- The last read of your recipes
local lastScan
local scanPending = false

-- A recipe's spell focus requirements: { { name, met } } (nil when the client gives nothing)
local function ReadRequirements(recipeID)
    local ok, requirements = pcall(C_TradeSkillUI.GetRecipeRequirements, recipeID)
    if not ok or IsSecret(requirements) or type(requirements) ~= "table" then
        return nil
    end
    local list = {}
    for _, requirement in ipairs(requirements) do
        if type(requirement) == "table" and not IsSecret(requirement.type) and requirement.type == SPELL_FOCUS then
            local met = requirement.met
            if IsSecret(met) then
                met = "secret"
            end
            list[#list + 1] = { name = PlainString(requirement.name), met = met }
        end
    end
    return list
end

-- The object a recipe's spell focus names: the tracked object of that name; else, for a probe that needs this one
-- spell focus only, the object the probe belongs to (the flasks' "Alchemy Lab" is the Alchemy Laboratory, FRV-527).
-- A name the client hides, or gives in another language, so still finds a probe's object
local function FocusObject(name, recipeID, focusCount)
    local object = ns.MatchName(name)
    if object == nil and focusCount == 1 then
        object = ns.PROBE_OBJECT[recipeID]
    end
    return object
end

-- The object a requirement can find: tracked, switched on, and not also a permanent world object
local function RangeObject(name, recipeID, focusCount)
    local object = FocusObject(name, recipeID, focusCount)
    if object and not object.worldTwin and ns.IsObjectEnabled(object.key) then
        return object
    end
    return nil
end

-- The recipes to ask: one per spell focus of your recipes that is a tracked object, and the known recipes
-- of each object (also when you do not know them: whether the client answers for those shows in /fcf debug)
local function RebuildProbes()
    wipe(probes)
    for name, recipeID in pairs(ns.CharData().foci) do
        local object = ns.MatchName(name)
        if object and not object.worldTwin then
            probes[recipeID] = true
        end
    end
    for _, object in ipairs(ns.OBJECTS) do
        for _, recipeID in ipairs(object.probes or {}) do
            probes[recipeID] = true
        end
    end
end

-- Read the spell focus requirements of every recipe the open profession window lists
local function ScanRecipes()
    scanPending = false
    local T = C_TradeSkillUI
    if not (T and T.GetFilteredRecipeIDs and T.GetRecipeInfo and T.GetRecipeRequirements) then
        return
    end
    if T.IsDataSourceChanging and IsTrue(T.IsDataSourceChanging()) then
        -- Blizzard's window waits for the same, so read again shortly
        scanPending = true
        C_Timer.After(SCAN_DELAY, ScanRecipes)
        return
    end
    local ok, recipeIDs = pcall(T.GetFilteredRecipeIDs)
    if not ok or IsSecret(recipeIDs) or type(recipeIDs) ~= "table" then
        return
    end
    local foci = ns.CharData().foci
    local learned, withFocus = 0, 0
    for _, recipeID in ipairs(recipeIDs) do
        if not IsSecret(recipeID) and type(recipeID) == "number" then
            local info = T.GetRecipeInfo(recipeID)
            if type(info) == "table" and IsTrue(info.learned) then
                learned = learned + 1
                for _, requirement in ipairs(ReadRequirements(recipeID) or {}) do
                    if requirement.name then
                        withFocus = withFocus + 1
                        foci[requirement.name] = foci[requirement.name] or recipeID
                    end
                end
            end
        end
    end
    lastScan = { at = time(), recipes = #recipeIDs, learned = learned, withFocus = withFocus }
    RebuildProbes()
end

-- Read the recipes once a burst of profession window events is over; a list update (every craft) reads them
-- again only when the last read is older than RESCAN_INTERVAL or found no recipe
local function QueueScan(force)
    if not force and lastScan and lastScan.recipes > 0 and time() - lastScan.at < RESCAN_INTERVAL then
        return
    end
    if not scanPending then
        scanPending = true
        C_Timer.After(SCAN_DELAY, ScanRecipes)
    end
end

-- At every check (not in combat): ask the probes and report what is in range where you stand
function ns.PollRange()
    if InCombatLockdown() or not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeRequirements) then
        return
    end
    local found = {}
    local window = IsProfessionWindowShown()
    for recipeID in pairs(probes) do
        local requirements = ReadRequirements(recipeID)
        probeState[recipeID] = { at = GetTime(), window = window, requirements = requirements or {}, failed = requirements == nil }
        for _, requirement in ipairs(requirements or {}) do
            local object = requirement.met == true and RangeObject(requirement.name, recipeID, #requirements)
            if object then
                found[object.key] = true
            end
        end
    end
    wipe(inRange)
    local map, x, y = ns.PlayerPosition()
    for key in pairs(found) do
        inRange[key] = true
        if x then
            ns.ReportFind({ key = key, map = map, x = x, y = y, time = time(), kind = "s", source = ns.SOURCE_RANGE,
                way = "range" })
        end
    end
end

-- Debug lines of the in-range check
function ns.DebugRangeLines()
    local lines = {}
    lines[#lines + 1] = string_format(L.DEBUG_WINDOW, IsProfessionWindowShown() and L.DEBUG_OPEN or L.DEBUG_CLOSED)
    if lastScan then
        lines[#lines + 1] = string_format(L.DEBUG_SCAN, ns.FormatAge(time() - lastScan.at), lastScan.recipes,
            lastScan.learned, lastScan.withFocus)
    else
        lines[#lines + 1] = L.DEBUG_SCAN_NEVER
    end
    -- every probe with its last answer and the spell's own usability (the other candidate API)
    local recipeIDs = {}
    for recipeID in pairs(probes) do
        recipeIDs[#recipeIDs + 1] = recipeID
    end
    table_sort(recipeIDs)
    for _, recipeID in ipairs(recipeIDs) do
        local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
        local learned = (okInfo and not IsSecret(info) and type(info) == "table") and Show(info.learned) or "no info"
        local usable = "?"
        if C_Spell and C_Spell.IsSpellUsable then
            local ok, isUsable = pcall(C_Spell.IsSpellUsable, recipeID)
            usable = ok and Show(isUsable) or "error"
        end
        local state = probeState[recipeID]
        local answer
        if not state then
            answer = L.DEBUG_NOT_ASKED
        elseif state.failed then
            answer = L.DEBUG_NO_ANSWER
        elseif #state.requirements == 0 then
            answer = L.DEBUG_NO_REQUIREMENTS
        else
            local parts = {}
            for _, requirement in ipairs(state.requirements) do
                parts[#parts + 1] = string_format("%s = %s", requirement.name or "secret", tostring(requirement.met))
            end
            answer = table_concat(parts, ", ")
        end
        lines[#lines + 1] = string_format(L.DEBUG_PROBE, RecipeName(recipeID), recipeID, learned, answer, usable)
    end
    -- what your recipes need, tracked or not
    local foci = {}
    for name, recipeID in pairs(ns.CharData().foci) do
        -- the count the in-range check saw last (a recipe that is no probe has none)
        local state = probeState[recipeID]
        local object = FocusObject(name, recipeID, state and #state.requirements)
        local note = (not object and L.DEBUG_FOCUS_UNTRACKED) or (object.worldTwin and L.DEBUG_FOCUS_WORLD) or ""
        foci[#foci + 1] = string_format("%s (%s)%s", name, RecipeName(recipeID), note)
    end
    table_sort(foci)
    lines[#lines + 1] = string_format(L.DEBUG_FOCI, #foci > 0 and table_concat(foci, ", ") or L.DEBUG_NONE)
    local now = {}
    for key in pairs(inRange) do
        now[#now + 1] = ns.ObjectName(ns.OBJECT_BY_KEY[key])
    end
    table_sort(now)
    lines[#lines + 1] = string_format(L.DEBUG_IN_RANGE, #now > 0 and table_concat(now, ", ") or L.DEBUG_NONE)
    return lines
end

--------------------------------------------------------------------------------
-- 2. Hover
--------------------------------------------------------------------------------

-- count: world tooltips read, matched: camp objects among them, hidden: secret, polled: reads of the timer that
-- found something new, unnamed: things without a name yet, late: of those, named later
local hover = { count = 0, matched = 0, hidden = 0, polled = 0, unnamed = 0, late = 0 }
-- What the last read of the world cursor saw: its first line's text (marked for a thing that can be no camp feature),
-- "secret", false (a thing without a name yet) or nil (nothing); the timer and a data update act only on something new
local lastCursorText
-- A thing under the cursor without a name yet: { at, way, id (its tooltip data's instance) }
local pendingCursor

-- The name of a tooltip data type for the debug lines
local function TooltipTypeName(dataType)
    if IsSecret(dataType) then
        return "secret"
    end
    for name, value in pairs(Enum and Enum.TooltipDataType or {}) do
        if value == dataType then
            return name
        end
    end
    return tostring(dataType)
end

-- True when the thing of a world tooltip can be a camp feature: an object, or a unit whose GUID is a creature's; never
-- a player or a pet, which can be named like a camp feature, nor a thing whose type or GUID the client hides
local function CanBeFeature(data)
    if IsSecret(data.type) then
        return false
    end
    if data.type ~= UNIT_TOOLTIP then
        return true
    end
    return not IsSecret(data.guid) and ns.GUIDInfo(data.guid) ~= nil
end

-- Read the thing under the cursor in the world: does its tooltip name a tracked object? way: "cursor" (the client
-- said the thing changed), "data" (its data arrived) or "poll" (the check's timer)
local function ReadWorldCursor(way)
    if not ns.GetDB().enabled or not (C_TooltipInfo and C_TooltipInfo.GetWorldCursor) then
        return
    end
    local ok, data = pcall(C_TooltipInfo.GetWorldCursor)
    if not ok or IsSecret(data) or type(data) ~= "table" then
        -- nothing under the cursor: the next thing is a new one
        lastCursorText = nil
        pendingCursor = nil
        return
    end
    local lines = data.lines
    local first = not IsSecret(lines) and type(lines) == "table" and lines[1]
    local text = (first and not IsSecret(first) and type(first) == "table") and first.leftText
    local hidden = IsSecret(lines) or IsSecret(first) or IsSecret(text)
    local plain = not hidden and PlainString(text)
    local seen = (hidden and "secret") or (plain and plain ~= "" and plain) or false
    local canBeFeature = CanBeFeature(data)
    -- a player and the object of the same name behind them are two things
    local mark = (seen and not canBeFeature) and "no feature: " .. seen or seen
    if way ~= "cursor" and mark == lastCursorText then
        return
    end
    lastCursorText = mark
    local now = GetTime()
    hover.count = hover.count + 1
    if way == "poll" then
        hover.polled = hover.polled + 1
    end
    hover.lastAt = now
    hover.lastType = TooltipTypeName(data.type)
    if hidden then
        hover.hidden = hover.hidden + 1
        hover.lastText = "secret"
        hover.lastKey = nil
        pendingCursor = nil
        return
    end
    if not seen then
        -- the client is still looking the name up: read again when its data arrives or at the next check
        if not pendingCursor then
            hover.unnamed = hover.unnamed + 1
            local id = data.dataInstanceID
            pendingCursor = { at = now, way = way, id = (not IsSecret(id) and type(id) == "number") and id or nil }
        end
        hover.lastText = "?"
        hover.lastKey = nil
        return
    end
    local pending = pendingCursor
    pendingCursor = nil
    if pending then
        hover.late = hover.late + 1
    end
    hover.lastText = seen
    local object = canBeFeature and ns.MatchName(seen) or nil
    hover.lastKey = object and object.key
    -- a city anvil has the camp Anvil's name: such objects are not found by hovering either
    if object and not object.worldTwin and ns.IsObjectEnabled(object.key) then
        local map, x, y = ns.PlayerPosition()
        if x then
            hover.matched = hover.matched + 1
            if pending then
                -- the thing was under the cursor before its name came: that is when it was noticed
                ns.NoticeObject(object.key, pending.way, pending.at)
            end
            ns.ReportFind({ key = object.key, map = map, x = x, y = y, time = time(), kind = "s", source = ns.SOURCE_HOVER,
                way = way })
        end
    end
end

-- Some tooltip data arrived: the thing under the cursor may have its name now (any data instance when the event
-- names none, as Blizzard's tooltip reads it)
local function OnTooltipData(dataInstanceID)
    if not pendingCursor then
        return
    end
    if IsSecret(dataInstanceID) or dataInstanceID == nil or pendingCursor.id == nil or dataInstanceID == pendingCursor.id then
        ReadWorldCursor("data")
    end
end

-- Debug lines of the hover check
function ns.DebugHoverLines()
    local lines = {}
    if hover.lastAt then
        local match = hover.lastKey and ns.ObjectName(ns.OBJECT_BY_KEY[hover.lastKey]) or L.DEBUG_NOT_TRACKED
        lines[#lines + 1] = string_format(L.DEBUG_HOVER_LAST, ns.FormatAge(GetTime() - hover.lastAt), hover.lastType,
            hover.lastText, match)
    else
        lines[#lines + 1] = L.DEBUG_HOVER_NONE
    end
    lines[#lines + 1] = string_format(L.DEBUG_HOVER_COUNTS, hover.count, hover.matched, hover.hidden)
    lines[#lines + 1] = string_format(L.DEBUG_HOVER_LATE, hover.polled, hover.unnamed, hover.late)
    return lines
end

--------------------------------------------------------------------------------
-- 4. Soft target and nameplates
--------------------------------------------------------------------------------

-- count: soft targets read, matched: camp objects, unnamed: without a name at first, hidden: secret
local soft = { count = 0, matched = 0, unnamed = 0, hidden = 0 }
-- The soft target that was read to its end (its GUID), so the checks act only on a new one
local lastSoftGUID
-- A soft target without a name yet: { guid, at, way }
local pendingSoft
local plates = { count = 0, matched = 0, hidden = 0 }

-- Report a camp object one of these ways noticed where you stand; source: in range (soft target) or in sight
local function ReportNear(object, way, source, noticedAt)
    if not object or object.worldTwin or not ns.IsObjectEnabled(object.key) then
        return false
    end
    local map, x, y = ns.PlayerPosition()
    if not x then
        return false
    end
    if noticedAt then
        ns.NoticeObject(object.key, way, noticedAt)
    end
    ns.ReportFind({ key = object.key, map = map, x = x, y = y, time = time(), kind = "s", source = source, way = way })
    return true
end

-- Read the object the game offers to interact with (an event or the check's timer); a game object's or a unit's
-- GUID with its name, both checked for secrets
local function ReadSoftTarget(way)
    if not ns.GetDB().enabled or not (UnitGUID and UnitName) then
        return
    end
    local ok, guid = pcall(UnitGUID, "softinteract")
    if not ok or IsSecret(guid) then
        return
    end
    local kind, id = ns.GUIDInfo(guid)
    if not kind then
        -- no soft target (or a player): the next one is new
        lastSoftGUID = nil
        pendingSoft = nil
        return
    end
    if guid == lastSoftGUID then
        return
    end
    local now = GetTime()
    if pendingSoft and pendingSoft.guid ~= guid then
        pendingSoft = nil
    end
    local okName, name = pcall(UnitName, "softinteract")
    if okName and IsSecret(name) then
        soft.count = soft.count + 1
        soft.hidden = soft.hidden + 1
        soft.last = { at = now, kind = kind, id = id, text = "secret" }
        lastSoftGUID = guid
        pendingSoft = nil
        return
    end
    local plain = okName and PlainString(name)
    if not plain or plain == "" then
        -- the name may come a moment later: read again at the next check
        if not pendingSoft then
            soft.count = soft.count + 1
            soft.unnamed = soft.unnamed + 1
            pendingSoft = { guid = guid, at = now, way = way }
            soft.last = { at = now, kind = kind, id = id, text = "?" }
        end
        return
    end
    if not pendingSoft then
        soft.count = soft.count + 1
    end
    local noticedAt = pendingSoft and pendingSoft.at or now
    pendingSoft = nil
    lastSoftGUID = guid
    local object = ns.MatchName(plain)
    soft.last = { at = now, kind = kind, id = id, text = plain, key = object and object.key }
    if ReportNear(object, "soft", ns.SOURCE_RANGE, noticedAt) then
        soft.matched = soft.matched + 1
    end
end

-- A nameplate came: does it name a camp feature that is a unit or an object (the Engineering bots may be)? Only a
-- game object's or a creature's plate counts: a player or a pet can be named like a camp feature
local function OnNamePlateAdded(unit)
    if not ns.GetDB().enabled or IsSecret(unit) or type(unit) ~= "string" or not (UnitName and UnitGUID) then
        return
    end
    local okGUID, guid = pcall(UnitGUID, unit)
    if not okGUID or IsSecret(guid) or not ns.GUIDInfo(guid) then
        return
    end
    local ok, name = pcall(UnitName, unit)
    if not ok then
        return
    end
    plates.count = plates.count + 1
    if IsSecret(name) then
        plates.hidden = plates.hidden + 1
        plates.last = { at = GetTime(), text = "secret" }
        return
    end
    local plain = PlainString(name) or "?"
    local object = ns.MatchName(plain)
    plates.last = { at = GetTime(), text = plain, key = object and object.key }
    if ReportNear(object, "plate", ns.SOURCE_HOVER, GetTime()) then
        plates.matched = plates.matched + 1
    end
end

-- The check's timer (4 a second): the world cursor and the soft target, for what came without an event
function ns.PollNear()
    ReadWorldCursor("poll")
    ReadSoftTarget("poll")
end

-- The player's interact key setting, only read (0 off, 1 gamepad only, 2 keyboard and mouse, 3 always)
local function InteractKeyText()
    local value = C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("SoftTargetInteract")
    if IsSecret(value) then
        return "secret"
    end
    local number = tonumber(value)
    return (number and L.DEBUG_SOFT_CVAR_VALUES[number]) or tostring(value)
end

-- Debug lines of the soft target and the nameplates
function ns.DebugSoftLines()
    local lines = {}
    lines[#lines + 1] = string_format(L.DEBUG_SOFT_CVAR, InteractKeyText())
    if soft.last then
        local match = soft.last.key and ns.ObjectName(ns.OBJECT_BY_KEY[soft.last.key]) or L.DEBUG_NOT_TRACKED
        lines[#lines + 1] = string_format(L.DEBUG_SOFT_LAST, ns.FormatAge(GetTime() - soft.last.at), soft.last.kind,
            tostring(soft.last.id), soft.last.text, match)
    else
        lines[#lines + 1] = L.DEBUG_SOFT_NONE
    end
    lines[#lines + 1] = string_format(L.DEBUG_SOFT_COUNTS, soft.count, soft.matched, soft.unnamed, soft.hidden)
    if plates.last then
        local match = plates.last.key and ns.ObjectName(ns.OBJECT_BY_KEY[plates.last.key]) or L.DEBUG_NOT_TRACKED
        lines[#lines + 1] = string_format(L.DEBUG_PLATE_LAST, ns.FormatAge(GetTime() - plates.last.at), plates.last.text,
            match)
    else
        lines[#lines + 1] = L.DEBUG_PLATE_NONE
    end
    lines[#lines + 1] = string_format(L.DEBUG_PLATE_COUNTS, plates.count, plates.matched, plates.hidden)
    return lines
end

--------------------------------------------------------------------------------
-- 3. Placed by you
--------------------------------------------------------------------------------

local place = { hidden = 0, crafted = 0 }

-- True when the spell is a recipe (crafting a camp item has the object's name but places nothing)
local function IsRecipe(spellID)
    if ns.RECIPE_SPELLS[spellID] then
        return true
    end
    local T = C_TradeSkillUI
    if T and T.GetRecipeInfo then
        local ok, info = pcall(T.GetRecipeInfo, spellID)
        if ok and not IsSecret(info) and type(info) == "table" then
            return true
        end
    end
    -- crafting needs the profession window, placing does not
    return IsProfessionWindowShown()
end

-- One of your casts succeeded: did it place a tracked object?
local function OnSpellcast(spellID)
    if IsSecret(spellID) then
        place.hidden = place.hidden + 1
        return
    end
    if type(spellID) ~= "number" or not ns.GetDB().enabled then
        return
    end
    local object = ns.ObjectForPlaceSpell(spellID)
    local name = C_Spell and C_Spell.GetSpellName and PlainString(C_Spell.GetSpellName(spellID))
    if not object then
        object = ns.MatchName(name)
        if not object then
            return
        end
        if IsRecipe(spellID) then
            place.crafted = place.crafted + 1
            return
        end
        ns.LearnPlaceSpell(spellID, object)
    end
    place.last = { at = GetTime(), spellID = spellID, name = name or "?", key = object.key }
    if ns.IsObjectEnabled(object.key) then
        local map, x, y = ns.PlayerPosition()
        if x then
            ns.ReportFind({ key = object.key, map = map, x = x, y = y, time = time(), kind = "p", source = ns.SOURCE_PLACED,
                way = "placed", owner = ns.CharKey() })
        end
    end
end

-- Debug lines of the placement check
function ns.DebugPlaceLines()
    local lines = {}
    if place.last then
        lines[#lines + 1] = string_format(L.DEBUG_PLACE_LAST, ns.FormatAge(GetTime() - place.last.at), place.last.spellID,
            place.last.name, ns.ObjectName(ns.OBJECT_BY_KEY[place.last.key]))
    else
        lines[#lines + 1] = L.DEBUG_PLACE_NONE
    end
    local known = 0
    for _, object in ipairs(ns.OBJECTS) do
        if object.placeSpell then
            known = known + 1
        end
    end
    lines[#lines + 1] = string_format(L.DEBUG_PLACE_COUNTS, known, #ns.OBJECTS, place.hidden, place.crafted)
    return lines
end

-- One debug line per object: names, item, recipe, placement spell and its text (/fcf debug objects)
function ns.DebugObjectLines()
    local lines = {}
    for _, object in ipairs(ns.OBJECTS) do
        local parts = { string_format("%s%s|r [%s] %s", ns.COLOR.ORANGE, ns.ObjectName(object), object.key,
            ns.IsObjectEnabled(object.key) and L.ON or L.OFF) }
        if object.item then
            local itemName = C_Item and C_Item.GetItemNameByID and PlainString(C_Item.GetItemNameByID(object.item))
            parts[#parts + 1] = string_format(L.DEBUG_OBJECT_ITEM, object.item, itemName or "?")
        end
        if object.recipe then
            parts[#parts + 1] = string_format(L.DEBUG_OBJECT_RECIPE, object.recipe)
        end
        if object.placeSpell then
            local description = C_Spell and C_Spell.GetSpellDescription and PlainString(C_Spell.GetSpellDescription(object.placeSpell))
            parts[#parts + 1] = string_format(L.DEBUG_OBJECT_SPELL, object.placeSpell, RecipeName(object.placeSpell),
                description and description ~= "" and description or "?")
        elseif object.item then
            parts[#parts + 1] = L.DEBUG_OBJECT_NO_SPELL
        end
        lines[#lines + 1] = ns.COLOR.YELLOW .. table_concat(parts, " · ") .. "|r"
    end
    return lines
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local frame = CreateFrame("Frame")

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, _, spellID = ...
        OnSpellcast(spellID)
    elseif event == "WORLD_CURSOR_TOOLTIP_UPDATE" then
        ReadWorldCursor("cursor")
    elseif event == "TOOLTIP_DATA_UPDATE" then
        OnTooltipData(...)
    elseif event == "PLAYER_SOFT_INTERACT_CHANGED" then
        -- its GUIDs can be secret; the "softinteract" unit is read and checked instead
        ReadSoftTarget("soft")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        OnNamePlateAdded(...)
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
        QueueScan(true)
    elseif event == "TRADE_SKILL_LIST_UPDATE" then
        QueueScan(false)
    end
end)

-- Start listening (at login, after the names were read)
function ns.InitDetect()
    frame:RegisterEvent("TRADE_SKILL_SHOW")
    frame:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
    frame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
    frame:RegisterEvent("WORLD_CURSOR_TOOLTIP_UPDATE")
    frame:RegisterEvent("TOOLTIP_DATA_UPDATE")
    frame:RegisterEvent("PLAYER_SOFT_INTERACT_CHANGED")
    frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    RebuildProbes()
end

-- Item names load late: the probes are built again when one arrived
ns.RebuildProbes = RebuildProbes
