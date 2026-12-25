local addonName, ns = ...

-- ForeverCraftQueue: a crafting queue across all your professions. "Add to Queue" and "Add All to Queue" in the
-- profession window (ProfessionButton.lua) queue the selected recipe, the queue panel (Panel.lua) lists it, and one
-- press of Process queue (the panel's button or a key binding) starts a run: it crafts the next row as one batch,
-- opens another row's profession first, and starts every next row when the batch before it ends (FRV-220), as far as
-- the game lets an AddOn do that without a key press; where it does not, the run waits for one (Forever blocks a
-- craft without one, FRV-238, so each row's batch takes a press). Crafted units
-- leave the queue as their casts succeed. This file holds the messages, the saved data, the settings, the
-- profession window's state, the run (what Core.lua's state machine decides is carried out here), the events and
-- the slash commands. Written from scratch on Forever's API; the idea comes from Advanced Trade Skill Window.

local L = ns.L

local print = print
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local select = select
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim
local math_max = math.max
local table_remove = table.remove
local CreateFrame = CreateFrame

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000",
    GREY = "|cFF9D9D9D"
}

local ADDON_PREFIX = "FCQ"
local ADDON_DISPLAY_NAME = "Forever Craft Queue"
local SLASH_COMMAND = "/fcq"
-- Successful casts kept for /fcq debug
local DEBUG_CASTS = 5
-- Lines of the runs' trace that are kept, and how many /fcq debug prints
local TRACE_LINES = 80
local DEBUG_TRACE = 12
-- Seconds between two looks of a going run at the game
local TICK = 0.2
-- Seconds a count of casts left may stand without any cast before it is taken as stale (a batch that ended early)
local RECAST_GRACE = 3
-- Seconds a closed profession window may stay closed before a going run ends: a window you switch to another
-- profession by hand closes and shows again (0.24 s, 0.69 s and 2.17 s between the two in a saved log of the game,
-- docs/forever-api-notes.md). Nothing starts in that time.
local CLOSE_GRACE = 3

ns.ADDON_PREFIX = ADDON_PREFIX
ns.ADDON_DISPLAY_NAME = ADDON_DISPLAY_NAME
ns.SLASH_COMMAND = SLASH_COMMAND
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
local function ShowValue(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

-- Read the AddOn version from the .toc file
local function GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end
ns.GetVersion = GetVersion

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

-- The account's saved table (ForeverCraftQueueSettings) once it is loaded. The settings in it are read through ns.GetDB
-- (SettingsList.lua); what stays one for the account is read here: panelPos, auto and debugTrace
local saved
-- This character's queue (ForeverCraftQueueDB.queue)
local queue = {}
-- The crafts made since the queue was last empty (the "done" line); done: the last row was crafted, the line only waits
-- for the end of a batch that goes on beyond it (FRV-1001)
local run = ns.NewRun()
-- The run of the queue (Core.lua); its auto record is the saved one after ADDON_LOADED
local runner = ns.NewRunner()
-- Why the last run ended (the panel's status line), until the next press or a change of the queue
local note
-- What the game allowed without a key press when it was last looked at (a change is said in the chat)
local autoSeen = {}
-- What the last runs did and saw: for the session, with debugTrace also saved (ForeverCraftQueueDB.trace)
local trace = {}

-- A saved panel position { point, relPoint, x, y }, or nil
local function CleanPosition(value)
    if type(value) ~= "table" or type(value.point) ~= "string" or type(value.relPoint) ~= "string"
        or type(value.x) ~= "number" or type(value.y) ~= "number" or value.x ~= value.x or value.y ~= value.y then
        return nil
    end
    return { point = value.point, relPoint = value.relPoint, x = value.x, y = value.y }
end

-- The client build as "1.60.1.71139" (what worked without a key press is checked again on another build), or nil
local function ClientBuild()
    if not GetBuildInfo then
        return nil
    end
    local version, build = GetBuildInfo()
    if type(version) ~= "string" or type(build) ~= "string" then
        return nil
    end
    return version .. "." .. build
end

-- The saved trace of the last runs: its newest TRACE_LINES lines of text
local function CleanTrace(lines)
    local kept = {}
    if type(lines) == "table" then
        for index = math_max(1, #lines - TRACE_LINES + 1), #lines do
            if type(lines[index]) == "string" then
                kept[#kept + 1] = lines[index]
            end
        end
    end
    return kept
end

-- Note what a run did or saw, with the time: /fcq debug prints the end, and the file saved with debugTrace on tells
-- after a test what the game answered
local function Trace(text)
    trace[#trace + 1] = string_format("%s %.1f %s", date("%H:%M:%S"), GetTime(), text)
    while #trace > TRACE_LINES do
        table_remove(trace, 1)
    end
end

-- Fill in and clean up the saved settings and this character's queue (they can hold anything after an edit)
local function InitializeSavedData()
    if type(ForeverCraftQueueSettings) ~= "table" then
        ForeverCraftQueueSettings = {}
    end
    saved = ForeverCraftQueueSettings
    ns.LoadSettings(saved)
    saved.panelPos = CleanPosition(saved.panelPos)
    -- what the game allowed without a key press, as seen on this client build
    saved.auto = ns.CleanAuto(saved.auto, ClientBuild())
    saved.debugTrace = saved.debugTrace == true or nil
    runner = ns.NewRunner(saved.auto)
    autoSeen = { craft = saved.auto.craft, open = saved.auto.open }
    if type(ForeverCraftQueueDB) ~= "table" then
        ForeverCraftQueueDB = {}
    end
    queue = ns.CleanQueue(ForeverCraftQueueDB.queue)
    ForeverCraftQueueDB.queue = queue
    ForeverCraftQueueDB.known = ns.CleanKnown(ForeverCraftQueueDB.known)
    ForeverCraftQueueDB.cooldowns = ns.CleanRecipeSet(ForeverCraftQueueDB.cooldowns)
    ForeverCraftQueueDB.placed = ns.CleanPlaced(ForeverCraftQueueDB.placed, time())
    -- until 1.7.9 the trace was saved for everyone
    trace = saved.debugTrace and CleanTrace(ForeverCraftQueueDB.trace) or {}
    ForeverCraftQueueDB.trace = saved.debugTrace and trace or nil
end

-- The settings this character uses: its own set, else All characters' (the defaults before ADDON_LOADED, so early
-- calls never fail)
function ns.GetDB()
    return saved and ns.settings:Used() or ns.DEFAULTS
end

-- The free panel's saved place, nil: the middle of the screen
function ns.PanelPosition()
    return saved and saved.panelPos
end

-- This character's queue (empty before ADDON_LOADED)
function ns.Queue()
    return queue
end

-- The recipes this character is known to have learned, per profession (Core.lua: ns.CleanKnown)
function ns.KnownRecipes()
    return type(ForeverCraftQueueDB) == "table" and ForeverCraftQueueDB.known or {}
end

-- True while the AddOn is on (and its saved data is loaded)
function ns.IsEnabled()
    return saved ~= nil and ns.GetDB().enabled
end

