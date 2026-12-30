local _, ns = ...

-- Every text the AddOn shows (English); %s and %d are filled in where the text is used

local L = {}
ns.L = L

-- Chat
L.FAILED_TO = "Failed to"
L.ENABLED = "%s enabled"
L.DISABLED = "%s disabled"
L.ALREADY_ENABLED = "%s is already enabled"
L.ALREADY_DISABLED = "%s is already disabled"
L.DEFAULTS_RESTORED = "Default settings restored"
L.MACRO = "macro"
L.MACROS = "macros"
-- One line per run that changed something: "Took 1 macro off (Repentance), put 2 back (Holy Shock, Divine Favor)"
L.SUMMARY_TOOK = "took %d %s off (%s)"
L.SUMMARY_PUT = "put %d back (%s)"
-- Records that wait: "Repent waits: its slot 37 is in use, Shock waits: its slot 40 is in use"
L.WAIT_FILLED = "%s waits: its slot %d is in use"
-- Records given up: "No longer holding Repent (the macro is gone)"
L.SUMMARY_DROPPED = "No longer holding %s"
L.DROP_GONE = "%s (the macro is gone)"
L.NOTHING_TO_CHANGE = "Nothing to change on the action bars"
L.NOTHING_TO_UNDO = "Nothing to undo: the last run took no macro off"
L.UNDONE_NOTE = "They go off again at the next swap or login: turn %s off (%s off) to keep them"
L.WAIT_COMBAT = "The action bars cannot change in combat: it happens as soon as the fight ends"
L.WAIT_CURSOR = "Your cursor holds something: put it down first"
L.WAIT_SPELLS = "The game has not told your spells yet: try again in a moment"
L.WAIT_PUSHES = "The game is still putting spells on your action bars: try again in a moment"
L.WAIT_MACROS = "The game does not tell your macros now: try again in a moment"
L.UNDO_COMBAT = "The action bars cannot change in combat: try again after the fight"
L.NO_DUAL_SPEC = "This character has no second talent spec, so there is nothing to do"
L.NO_GROUP = "The game does not tell which talent spec is active"
L.IS_OFF = "%s is off (%s on)"
L.OFF_PUT_BACK = "Putting back the macros it holds, so your bars are as they were without it"
L.DEBUG_ON = "Debug log on: swap your spec each way, then type /reload to save the log. %s debug again stops it"
L.DEBUG_OFF = "Debug log off, %d lines. The next /reload saves them"
L.DEBUG_RESUMED = "The debug log is still on (%d lines): %s debug stops it"

-- Errors (after "Failed to")
L.ERROR_UNKNOWN_COMMAND = "find subcommand '%s'. Use %s help to see available commands"
L.ERROR_ARGUMENT_COUNT = "execute command. Wrong number of arguments for '%s' (expected %s)"
L.ERROR_SETTINGS_COMBAT = "open settings. Not available in combat"
L.ERROR_ON_CURSOR = "put the action of slot %d back. It is on your cursor: put it into the slot yourself"

-- Slash command help
L.HELP_HEADER = "Commands:"
L.HELP_BARE = "Show this help"
L.HELP_ON = "Enable Forever Spec Bars"
L.HELP_OFF = "Disable Forever Spec Bars (puts back the macros it holds)"
L.HELP_STATUS = "List the macros it holds for each talent spec"
L.HELP_RUN = "Apply the rule to your action bars now"
L.HELP_UNDO = "Put back what the last run took off"
L.HELP_OPTIONS = "Open the settings panel"
L.HELP_DEBUG = "Log what the game does to your action bars around a spec swap, again to stop (for the in-game test)"
L.HELP_HELP = "Show this help"

-- /fsb status
L.STATUS_HEADER = "%s v%s:"
L.ON = "on"
L.OFF = "off"
L.STATUS_GROUPS = "Talent spec %s of %s is active"
L.STATUS_SINGLE = "No second talent spec"
L.STATUS_HOLDING = "Talent spec %d%s holds:"
L.STATUS_HOLDING_NONE = "Talent spec %d%s holds no macro"
L.STATUS_RECORD = "%s (slot %d)"
L.STATUS_ACTIVE = " (active)"
L.STATUS_WAITING = "A run waits for the end of the fight"
L.STATUS_BLOCKED = "The game blocked an action of this AddOn:"
L.STATUS_DEBUG = "Debug log: %s, %d lines"

-- Settings panel
L.SETTINGS_NAME = "Spec Bars"
L.SETTINGS_DESCRIPTION = "Macros of the other spec's spells leave the action bars"
L.SETTINGS_TITLE = "Forever Spec Bars"
L.SETTINGS_USER = "User Settings"
L.SETTINGS_DEFAULTS = "Defaults"
L.SETTINGS_ENABLE = "Enable Forever Spec Bars"
L.SETTINGS_RESTORE = "Put macros back when the spec returns"
L.SETTINGS_CHAT = "Chat messages"
L.CHAT_LEVEL_NAMES = { off = "Off", changes = "Changes", all = "All" }
L.SETTINGS_NOTE = "After you swap your talent spec, a macro whose spells the new spec does not know, and the other "
    .. "spec does, leaves your action bars; it returns to its slot when that spec is active again. Macros without a "
    .. "spell, and macros of spells neither spec has learned, are never touched. Nothing changes in combat. Turning "
    .. "the AddOn off puts back every macro it holds."
