local addonName, ns = ...

-- ForeverCraftQueue: a crafting queue across all your professions. "Add to Queue" and "Add All to Queue" in the
-- profession window (ProfessionButton.lua) queue the selected recipe, the queue panel (Panel.lua) lists it, and one
-- press of Process queue (the panel's button or a key binding) starts a run: it crafts the next row as one batch,
-- opens another row's profession first, and starts every next row when the batch before it ends (FRV-220), as far as
-- the game lets an AddOn do that without a key press; where it does not, the run waits for one (Forever blocks a
-- craft without one, FRV-238, so each row's batch takes a press). Crafted units
-- leave the queue as their casts succeed. This file holds the messages and the saved data; Queue.lua the
-- profession window's state and the queue, Process.lua the run (what Core.lua's state machine decides is carried out
-- there), Events.lua the settings, the events and the key bindings, Commands.lua the slash commands. Written from
-- scratch on Forever's API; the idea comes from Advanced Trade Skill Window.

local L = ns.L

local print = print
local type = type
local tostring = tostring
local string_format = string.format
local math_max = math.max
local table_remove = table.remove

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000",
    GREY = "|cFF9D9D9D"
}

local ADDON_PREFIX = "FCQ"
local ADDON_DISPLAY_NAME = "Forever Craft Queue"
local SLASH_COMMAND = "/fcq"
-- Lines of the runs' trace that are kept
local TRACE_LINES = 80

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

-- What the files cut from this one share (Queue.lua, Process.lua, Events.lua, Commands.lua; FRV-1078): the functions each
-- hands on at its end, and the state a function assigns to, which is read and written only here, as a field:
--   P.saved      The account's saved table (ForeverCraftQueueSettings) once it is loaded. The settings in it are read
--                through ns.GetDB (SettingsList.lua); what stays one for the account is read here: panelPos, auto and
--                debugTrace
--   P.queue      This character's queue (ForeverCraftQueueDB.queue)
--   P.runner     The run of the queue (Core.lua); its auto record is the saved one after ADDON_LOADED
--   P.note       Why the last run ended (the panel's status line), until the next press or a change of the queue
--   P.autoSeen   What the game allowed without a key press when it was last looked at (a change is said in the chat)
--   P.trace      What the last runs did and saw: for the session, with debugTrace also saved (ForeverCraftQueueDB.trace)
-- Queue.lua adds the profession window's: P.tradeSkillOpen, P.lastCall, P.castAt, P.closedAt
local P = { queue = {}, runner = ns.NewRunner(), autoSeen = {}, trace = {} }
ns.Parts = P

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
    P.trace[#P.trace + 1] = string_format("%s %.1f %s", date("%H:%M:%S"), GetTime(), text)
    while #P.trace > TRACE_LINES do
        table_remove(P.trace, 1)
    end
end

-- Fill in and clean up the saved settings and this character's queue (they can hold anything after an edit)
local function InitializeSavedData()
    if type(ForeverCraftQueueSettings) ~= "table" then
        ForeverCraftQueueSettings = {}
    end
    P.saved = ForeverCraftQueueSettings
    ns.LoadSettings(P.saved)
    P.saved.panelPos = CleanPosition(P.saved.panelPos)
    -- what the game allowed without a key press, as seen on this client build
    P.saved.auto = ns.CleanAuto(P.saved.auto, ClientBuild())
    P.saved.debugTrace = P.saved.debugTrace == true or nil
    P.runner = ns.NewRunner(P.saved.auto)
    P.autoSeen = { craft = P.saved.auto.craft, open = P.saved.auto.open }
    if type(ForeverCraftQueueDB) ~= "table" then
        ForeverCraftQueueDB = {}
    end
    P.queue = ns.CleanQueue(ForeverCraftQueueDB.queue)
    ForeverCraftQueueDB.queue = P.queue
    ForeverCraftQueueDB.known = ns.CleanKnown(ForeverCraftQueueDB.known)
    ForeverCraftQueueDB.cooldowns = ns.CleanRecipeSet(ForeverCraftQueueDB.cooldowns)
    ForeverCraftQueueDB.placed = ns.CleanPlaced(ForeverCraftQueueDB.placed, time())
    -- until 1.7.9 the trace was saved for everyone
    P.trace = P.saved.debugTrace and CleanTrace(ForeverCraftQueueDB.trace) or {}
    ForeverCraftQueueDB.trace = P.saved.debugTrace and P.trace or nil
end

-- The settings this character uses: its own set, else All characters' (the defaults before ADDON_LOADED, so early
-- calls never fail)
function ns.GetDB()
    return P.saved and ns.settings:Used() or ns.DEFAULTS
end

-- The free panel's saved place, nil: the middle of the screen
function ns.PanelPosition()
    return P.saved and P.saved.panelPos
end

-- This character's queue (empty before ADDON_LOADED)
function ns.Queue()
    return P.queue
end

-- The recipes this character is known to have learned, per profession (Core.lua: ns.CleanKnown)
function ns.KnownRecipes()
    return type(ForeverCraftQueueDB) == "table" and ForeverCraftQueueDB.known or {}
end

-- True while the AddOn is on (and its saved data is loaded)
function ns.IsEnabled()
    return P.saved ~= nil and ns.GetDB().enabled
end

-- Handed on to the files after this one
P.ShowValue = ShowValue
P.CleanPosition = CleanPosition
P.Trace = Trace
P.InitializeSavedData = InitializeSavedData
