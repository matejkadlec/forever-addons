local _, ns = ...

-- Every text the player sees, in English, in one place. A translation overrides the keys for its client
-- language below (GetLocale(): "deDE", "frFR", ...); a key it leaves out keeps the English text.
-- Object names are not here: the AddOn reads them from the client (recipes, camp items, placement spells).

local L = {
    -- chat
    FAILED_TO = "Failed to",
    ENABLED = "%s enabled.",
    DISABLED = "%s disabled.",
    ALREADY_ENABLED = "%s is already enabled.",
    ALREADY_DISABLED = "%s is already disabled.",
    DISABLED_HINT = "%s is disabled. Use %s on to enable it.",
    ON = "on",
    OFF = "off",
    UNKNOWN_ZONE = "unknown zone",
    -- once per character, after an earlier version's channel took number 1 (FRV-287)
    CHANNEL_MOVED = "Moved its sharing channel behind your chat channels. If your channel numbers still look shifted, relog to get them back.",

    -- alerts: "Iron Oven at 38.5, 73.6, Ironforge"
    ALERT_AT = "%s at %s",
    ALERT_RANGE = "%s in range at %s",
    ALERT_HOVER = "%s in sight near %s",
    -- the TomTom waypoint of a hover find: it marks where you stood
    WAYPOINT_HOVER = "%s (seen from here)",
    PLACED_AGO = "placed %s ago",
    AGE_SECONDS = "%d s",
    AGE_MINUTES = "%d min",
    AGE_HOURS = "%d h %02d min",
    DISTANCE_YARDS = "%d yd",
    SEEN_AGO = "seen %s ago",
    TEST_SUFFIX = "(test)",
    -- /fcf test while the text is switched off: the option's label
    TEST_TEXT_OFF = "\"%s\" is switched off in the settings, so alerts show no text.",
    MOVE_HINT = "Drag to move · right-click or Done when finished",
    -- the line under the three shown alerts, and the last chat line of a burst (FRV-265)
    ALERT_MORE = "... and %d more Camp Features",
    ALERT_MORE_ONE = "... and 1 more Camp Feature",

    -- how an object was found (the list)
    SOURCE_PLACED = "placed by you",
    SOURCE_RANGE = "in range",
    SOURCE_HOVER = "in sight from there",
    SOURCE_SHARED = "shared",

    -- /fcf
    LIST_HEADER = "Camp objects in %s:",
    LIST_EMPTY = "No known camp objects in %s.",
    HELP_HEADER = "Available commands:",
    HELP_LIST = "List the known camp objects of your zone",
    HELP_ON = "Enable Forever Camp Features",
    HELP_OFF = "Disable Forever Camp Features",
    HELP_TEST = "Show a test alert",
    HELP_OPTIONS = "Open the settings",
    HELP_DEBUG = "Print what each way of finding objects sees right now",
    HELP_DEBUG_OBJECTS = "Print every camp object with its item and placement spell",
    HELP_DEBUG_TIMING = "Measure how fast each alert comes (on or off)",
    HELP_DEBUG_RESET = "Let every known camp object alert once more",
    HELP_HELP = "Show this help",
    TEST_DISABLED = "show a test alert. %s is disabled",
    OPTIONS_IN_COMBAT = "open settings. Not available in combat",
    ERROR_UNKNOWN_COMMAND = "find subcommand '%s'. Use %s help to see available commands",
    ERROR_ARGUMENT_COUNT = "execute command. Wrong number of arguments for '%s' (expected %s)",
    ERROR_ARGUMENT_VALUE = "execute command. Invalid value '%s' for '%s' (expected %s)",

    -- /fcf debug
    DEBUG_HEADER = "%s v%s debug, enabled:",
    DEBUG_POSITION = "Position:",
    DEBUG_NO_POSITION = "no position (the client gives none here)",
    DEBUG_NO_MAP = "no map",
    DEBUG_RANGE = "1. In range (recipes that need an object nearby):",
    DEBUG_HOVER = "2. Hover (the tooltip of the thing under your cursor):",
    DEBUG_PLACED = "3. Placed by you:",
    DEBUG_SHARED = "3. Shared between players:",
    DEBUG_KNOWN = "Known objects:",
    DEBUG_KNOWN_COUNTS = "%d (%d in this zone)",
    DEBUG_NONE = "none",
    DEBUG_WINDOW = "Profession window: %s",
    DEBUG_OPEN = "open",
    DEBUG_CLOSED = "closed",
    DEBUG_SCAN = "Recipes last read %s ago: %d listed, %d known, %d spell focus requirements",
    DEBUG_SCAN_NEVER = "Recipes not read yet this session (open each profession window once)",
    DEBUG_PROBE = "%s (%d), known: %s: %s; IsSpellUsable: %s",
    DEBUG_NOT_ASKED = "not asked yet",
    DEBUG_NO_ANSWER = "no answer",
    DEBUG_NO_REQUIREMENTS = "no requirement returned",
    DEBUG_FOCI = "Requirements of your recipes: %s",
    DEBUG_FOCUS_UNTRACKED = " (no camp object)",
    DEBUG_FOCUS_WORLD = " (also a world object: not used)",
    DEBUG_IN_RANGE = "In range now: %s",
    DEBUG_NOT_TRACKED = "no camp object",
    DEBUG_HOVER_LAST = "Last world tooltip %s ago: %s \"%s\" -> %s",
    DEBUG_HOVER_NONE = "No world tooltip since login",
    DEBUG_HOVER_COUNTS = "World tooltips: %d, camp objects: %d, hidden by the client: %d",
    DEBUG_HOVER_LATE = "Read by the cursor timer: %d; without a name at first: %d, named later: %d",
    DEBUG_SOFT = "4. Soft target (the interact key) and nameplates:",
    DEBUG_SOFT_CVAR = "Interact key (softTargetInteract): %s",
    DEBUG_SOFT_CVAR_VALUES = { [0] = "0, off", [1] = "1, gamepad only", [2] = "2, keyboard and mouse only",
        [3] = "3, always" },
    DEBUG_SOFT_LAST = "Last soft target %s ago: %s %s \"%s\" -> %s",
    DEBUG_SOFT_NONE = "No soft target since login",
    DEBUG_SOFT_COUNTS = "Soft targets: %d, camp objects: %d, without a name at first: %d, hidden by the client: %d",
    DEBUG_PLATE_LAST = "Last nameplate %s ago: \"%s\" -> %s",
    DEBUG_PLATE_NONE = "No nameplate since login",
    DEBUG_PLATE_COUNTS = "Nameplates: %d, camp objects: %d, hidden by the client: %d",
    DEBUG_TIMING = "Timing of the last alerts (/fcf debug timing: %s):",
    DEBUG_TIMING_LINE = "%s %s ago: alert %.2f s after the first notice; %s",
    DEBUG_TIMING_NONE = "No alert measured yet",
    DEBUG_ARROW = "Arrow: %s",
    DEBUG_ARROW_NONE = "not set by the AddOn",
    DEBUG_ARROW_TARGET = "%s (priority %d)",
    -- /fcf debug reset: the number of them follows
    ALERTS_RESET = "Known camp objects that may alert once more:",
    TIMING_ON = "Timing is on: each alert prints how fast it came (/fcf debug timing again to stop)",
    TIMING_OFF = "Timing is off",
    TIMING_ALERT = "Timing: %s alerted %.2f s after the first notice (%s)",
    -- the ways that notice an object (the timing lines)
    WAY_CURSOR = "world cursor",
    WAY_DATA = "name arrived",
    WAY_POLL = "cursor timer",
    WAY_SOFT = "soft target",
    WAY_PLATE = "nameplate",
    WAY_RANGE = "in range",
    WAY_PLACED = "placed",
    WAY_SHARED = "shared",
    DEBUG_PLACE_LAST = "Last placement %s ago: spell %d \"%s\" -> %s",
    DEBUG_PLACE_NONE = "No placement since login",
    DEBUG_PLACE_COUNTS = "Placement spells known: %d of %d objects; casts hidden by the client: %d; crafting casts ignored: %d",
    DEBUG_OBJECTS_HEADER = "Camp objects:",
    DEBUG_OBJECT_ITEM = "item %d \"%s\"",
    DEBUG_OBJECT_RECIPE = "recipe %d",
    DEBUG_OBJECT_SPELL = "placement spell %d \"%s\": %s",
    DEBUG_OBJECT_NO_SPELL = "placement spell not known yet",
    DEBUG_CHANNEL = "Channel %s: %s (join tries %d, last answer %s)",
    DEBUG_CHANNEL_JOINED = "joined as %d",
    DEBUG_BLOCKED = "the game blocked %s",
    DEBUG_CHANNEL_NOT_JOINED = "not joined (the guild and the group are used)",
    DEBUG_CHANNEL_ORDER = "Channel order: your last other channel %d; %s; old channel repair: %s",
    DEBUG_CHANNEL_BEHIND = "behind your channels",
    DEBUG_CHANNEL_SETTLING = "waiting until your chat channels stop changing",
    DEBUG_CHANNEL_NO_TEMPORARY = "the client has no JoinTemporaryChannel",
    DEBUG_CHANNEL_FULL = "no channel number left after your channels",
    DEBUG_CHANNEL_NO_JOIN = "joining it did not work",
    DEBUG_CHANNEL_HOLDING = "taking the free numbers between your channels for a moment, to get behind them",
    DEBUG_CHANNEL_NO_HOLD = "the free numbers between your channels could not be taken, so it cannot get behind them",
    DEBUG_CHANNEL_NO_PLACE = "it ended up in front of one of your channels again and again",
    DEBUG_CHANNEL_OLD_STAYS = "the channel of an earlier version would not be left",
    DEBUG_CHANNEL_REPAIR_DONE = "done",
    DEBUG_CHANNEL_REPAIR_DUE = "not yet",
    DEBUG_SEND_STATE = "Outgoing AddOn messages restricted (the tournament realm flag): %s; chat lockdown: %s; chat restriction: %s; prefix: %s",
    DEBUG_SHARE_WITH = "Share with: %s",
    DEBUG_ROUTES = "In a guild: %s; in a group: %s; in a raid: %s",
    DEBUG_SENT = "Sent: %s; not sent: %d in chat lockdown, %d without channel, guild or group",
    DEBUG_RECEIVED = "Received: %s; dropped: %d invalid (last: %s), %d rate-limited, %d over their sender's %d camp features, %d ignored",
    DEBUG_SHARED_KNOWN = "Shared objects known: %d",
    DEBUG_WAYPOINTS = "TomTom waypoints:",
    DEBUG_TOMTOM = "TomTom: %s; waypoint option: %s; arrow option: %s; TomTom's own arrow: %s",
    DEBUG_LOADED = "loaded",
    DEBUG_NOT_LOADED = "not loaded",
    DEBUG_UNKNOWN = "unknown",
    DEBUG_WAYPOINTS_HELD = "Waypoints set: %d, still in TomTom: %d",
    DEBUG_WAYPOINT_LAST = "Last request %s ago: %s -> %s",
    DEBUG_WAYPOINT_NONE = "No waypoint asked for since login",
    DEBUG_WAYPOINT_SET = "set",
    DEBUG_WAYPOINT_KEPT = "kept, TomTom still holds it",
    DEBUG_WAYPOINT_REFUSED = "TomTom returned no waypoint",
    DEBUG_WAYPOINT_ERROR = "TomTom failed: %s",

    -- settings page: the cards' titles, then each setting with its tooltip (SettingsList.lua), then the other controls
    PANEL_NAME = "Camp Features",
    PANEL_DESCRIPTION = "Alerts for camp objects nearby (Iron Oven, Tanning Rack, campfires)",
    PANEL_GENERAL = "General",
    PANEL_TEXT = "Text",
    PANEL_SOUND = "Sound",
    PANEL_WAYPOINT = "Waypoint and chat",
    PANEL_WHEN = "When it alerts",
    PANEL_SHARING = "Sharing",
    PANEL_SHARING_NOTE = "Sharing sends the camp feature, its map, its coordinates and when it was placed or seen, "
        .. "nothing else. While either option is on, your character is in the AddOn's chat channel, whose member "
        .. "list anyone who joins it can see. \"My guild and group only\" keeps you out of that channel.",
    PANEL_OBJECTS = "Features",
    PANEL_NOTE = "Placed camp features stay about 15 minutes. Hover works for everything but the Anvil: that one is "
        .. "found only when someone places or reports it.",

    OPTION_ENABLED = "Enable Forever Camp Features",
    OPTION_ENABLED_TIP = "Tells you when a camp feature is near: a campfire, the Iron Oven, the Tanning Rack and every "
        .. "other one of the professions.",
    OPTION_ALERT_TEXT = "Text on the screen",
    OPTION_ALERT_TEXT_TIP = "Shows what was found and where, a quarter of the screen above its center until you move it. "
        .. "At most three alerts show at once, the most important on top.",
    OPTION_ALERT_SECONDS = "Stays for",
    OPTION_ALERT_SECONDS_TIP = "How long an alert stays on the screen before it fades.",
    OPTION_FONT = "Font",
    OPTION_FONT_TIP = "The font of the alerts: the game's own fonts, and those of LibSharedMedia when another AddOn has "
        .. "loaded it.",
    FONT_DEFAULT = "Game default",
    FONT_SHARED = "LibSharedMedia",
    OPTION_FONT_SIZE = "Size",
    OPTION_FONT_SIZE_TIP = "The size of the alerts' text.",
    OPTION_TEXT_COLOR = "Text color",
    OPTION_TEXT_COLOR_TIP = "Click to change the color of the alerts' text.",
    OPTION_BACKGROUND = "Background",
    OPTION_BACKGROUND_TIP = "Click to change the color and the opacity of the box behind the text. At 0% there is no box.",
    OPTION_BACKGROUND_OPACITY = "Background, opacity",
    OPTION_ALERT_SOUND = "Sound",
    OPTION_ALERT_SOUND_TIP = "Plays a sound with an alert, once when several are found at the same time.",
    OPTION_SOUND_KIT = "Alert sound",
    OPTION_SOUND_KIT_TIP = "Every sound of the game. Rest the mouse on one in the list to hear it.",
    OPTION_WAYPOINT = "Set a TomTom waypoint",
    OPTION_WAYPOINT_TIP = "Marks the camp feature on the minimap and the world map with the TomTom AddOn. One found by "
        .. "hovering gets its waypoint where you stood.",
    OPTION_WAYPOINT_ARROW = "Point TomTom's arrow at it",
    OPTION_WAYPOINT_ARROW_TIP = "Points TomTom's arrow at the most important camp feature of your zone, the highest "
        .. "priority first, then the nearest. Off: the arrow keeps its target.",
    OPTION_CHAT_LINE = "Chat line",
    OPTION_CHAT_LINE_TIP = "When an alert also prints the camp feature and its coordinates in the chat. Only you see it.",
    CHAT_LINE_NO_WAYPOINT = "Only without a waypoint",
    CHAT_LINE_ALWAYS = "Always",
    CHAT_LINE_NEVER = "Never",
    OPTION_ALERT_ONCE = "Alert me only once per feature",
    OPTION_ALERT_ONCE_TIP = "A camp feature that alerted stays quiet for as long as it is known, also when you "
        .. "leave its zone and come back. Off: it alerts again every time you come back to its zone.",
    OPTION_ALERT_OWN = "Alert for camp features I place",
    OPTION_ALERT_OWN_TIP = "Off: a camp feature you placed on this character causes no text, no sound, no waypoint "
        .. "and no chat line. /fcf still lists it, and sharing is not changed. On: it alerts like any other as soon "
        .. "as it is found in range or by hovering.",
    OPTION_HOLD_ALERTS = "Hold alerts until the fight is over",
    OPTION_HOLD_ALERTS_TIP = "The text and the sound of a camp feature found in a fight come when the fight ends, if it "
        .. "still stands then. Its waypoint and its chat line do not wait.",
    OPTION_SHARE = "Share the camp features I place or find",
    OPTION_SHARE_TIP = "Tells the players under \"Share with\" about a camp feature you place, and about one you are in "
        .. "range of.",
    OPTION_SHOW_SHARED = "Show camp features others found",
    OPTION_SHOW_SHARED_TIP = "Alerts you to the camp features of your zone that other players share, and lists them "
        .. "with /fcf.",
    OPTION_SHARE_WITH = "Share with",
    OPTION_SHARE_WITH_TIP = "Everyone: through the AddOn's hidden chat channel. My guild and group only: you leave the "
        .. "channel, and camp features go to and come from your guild, party and raid alone. Players who share with "
        .. "everyone send through the channel, so you hear only of those who picked this too or could not join it.",
    SHARE_EVERYONE = "Everyone who runs the AddOn",
    SHARE_GUILD = "My guild and group only",
    OPTION_SHARED_DISTANCE = "Shared camp features only within",
    OPTION_SHARED_DISTANCE_TIP = "A camp feature another player reports from farther away causes no alert until you come "
        .. "this close. /fcf lists it all the same. Where the game does not tell your position, there is no limit.",
    SHARED_DISTANCE_OFF = "whole zone",
    SHARED_DISTANCE_YARDS = "%d yards",
    OPTION_OBJECT_TIP = "Alerts you when this camp feature is near. It is found when you are in range and know a recipe "
        .. "that needs it nearby, when you point at it, and when the game offers it to interact with, which needs the "
        .. "interact key switched on in the game's Controls options or a gamepad. Off: no alert, not listed and not shared.",
    OPTION_OBJECT_ANVIL_TIP = "Alerts you when someone places or reports one. The anvils of the towns have the same name, so "
        .. "it is not found by hovering or in range. Off: no alert, not listed and not shared.",

    PANEL_PLAY_SOUND = "Play the sound",
    PANEL_PLAY_SOUND_TIP = "Plays the chosen sound once.",
    PANEL_MOVE = "Move",
    PANEL_MOVE_DONE = "Done",
    PANEL_MOVE_TIP = "Shows the alerts as a preview you can drag anywhere on the screen. The place is the same for all "
        .. "your characters.",
    PANEL_RESET_POSITION = "Reset position",
    PANEL_RESET_POSITION_TIP = "Puts the alerts back a quarter of the screen above its center.",
    PANEL_TEST = "Test",
    PANEL_TEST_TIP = "Shows an alert as a real one would come now, with the settings this character uses.",
    PANEL_ARROW_WARNING = "You have TomTom arrows disabled",
    PANEL_ALL_ON = "All on",
    PANEL_ALL_ON_TIP = "Switches every camp feature on.",
    PANEL_ALL_OFF = "All off",
    PANEL_ALL_OFF_TIP = "Switches every camp feature off.",
    PANEL_SEARCH = "Search",
    PANEL_SEARCH_TIP = "Greys out every camp feature whose name or profession does not contain this text.",
    PANEL_PROFESSION_TIP = "Click to switch all %s features on, or off when all of them are on.",
    -- why a control is greyed: a setting's label
    PANEL_NEEDS = "Needs \"%s\".",
    PANEL_NEEDS_EITHER = "Needs \"%s\" or \"%s\".",
    PANEL_NEEDS_TOMTOM = "Needs TomTom.",
    PANEL_AT_DEFAULT_PLACE = "They are at that place now.",

    -- professions
    PROFESSION_COOKING = "Cooking",
    PROFESSION_ALCHEMY = "Alchemy",
    PROFESSION_BLACKSMITHING = "Blacksmithing",
    PROFESSION_ENCHANTING = "Enchanting",
    PROFESSION_ENGINEERING = "Engineering",
    PROFESSION_FIRST_AID = "First Aid",
    PROFESSION_FISHING = "Fishing",
    PROFESSION_HERBALISM = "Herbalism",
    PROFESSION_LEATHERWORKING = "Leatherworking",
    PROFESSION_MINING = "Mining",
    PROFESSION_SKINNING = "Skinning",
    PROFESSION_TAILORING = "Tailoring"
}

-- Translations go here, for example:
-- if GetLocale() == "deDE" then
--     L.ALERT_AT = "%s bei %s"
-- end

-- A missing key shows its own name instead of failing
ns.L = setmetatable(L, { __index = function(_, key) return key end })
