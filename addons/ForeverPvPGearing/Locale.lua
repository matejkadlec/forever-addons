local _, ns = ...

-- Every text the AddOn shows (English); %s and %d are filled in where the text is used

local L = {}
ns.L = L

-- The battlegrounds by their BattlemasterList ID (Data/Items.lua, ns.MARKS)
L.BATTLEGROUNDS = {
    [1] = "Alterac Valley",
    [2] = "Warsong Gulch",
    [3] = "Arathi Basin",
    [1157] = "Darkspear Islands"
}

-- Chat
L.FAILED_TO = "Failed to"
L.ENABLED = "%s enabled"
L.DISABLED = "%s disabled"
L.ALREADY_ENABLED = "%s is already enabled"
L.ALREADY_DISABLED = "%s is already disabled"

-- Errors (after "Failed to")
L.ERROR_UNKNOWN_COMMAND = "find subcommand '%s'. Use %s help to see available commands"
L.ERROR_ARGUMENT_COUNT = "execute command. Wrong number of arguments for '%s' (expected %s)"
L.ERROR_SETTINGS_COMBAT = "open settings. Not available in combat"

-- Slash command help
L.HELP_HEADER = "Commands:"
L.HELP_BARE = "Show this help"
L.HELP_ON = "Enable Forever PvP Gearing"
L.HELP_OFF = "Disable Forever PvP Gearing"
L.HELP_DEBUG = "Print what the game tells now: your rank, Rank Points, Honor, marks and the active AddOn restrictions"
L.HELP_HELP = "Show this help"

-- /fpg debug
L.ON = "on"
L.OFF = "off"
L.DEBUG_HEADER = "%s v%s is"

-- Settings panel
L.SETTINGS_NAME = "PvP Gearing"
L.SETTINGS_DESCRIPTION = "Your PvP rank, Honor and marks (more to come)"
L.SETTINGS_TITLE = "|cFFFF8000Forever|r PvP Gearing"
L.SETTINGS_USER = "User Settings"
L.SETTINGS_ENABLE = "Enable PvP Gearing"
