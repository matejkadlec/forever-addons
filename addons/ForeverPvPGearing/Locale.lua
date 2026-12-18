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

-- The kinds and slots of the rewards (Data/Prices.lua)
L.KINDS = {
    armor = "Blue armor",
    seal = "Seals",
    accessory = "Accessories",
    weapon = "Weapons"
}
L.SLOTS = {
    head = "Head",
    shoulder = "Shoulders",
    chest = "Chest",
    wrist = "Wrist",
    hands = "Hands",
    waist = "Waist",
    legs = "Legs",
    feet = "Feet",
    trinket = "Trinket",
    back = "Back",
    neck = "Neck",
    onehand = "One-hand",
    mainhand = "Main hand",
    offhand = "Off hand",
    twohand = "Two-hand",
    ranged = "Ranged",
    shield = "Shield",
    held = "Held in off-hand"
}

-- Chat
L.FAILED_TO = "Failed to"
L.ENABLED = "%s enabled"
L.DISABLED = "%s disabled"
L.ALREADY_ENABLED = "%s is already enabled"
L.ALREADY_DISABLED = "%s is already disabled"

-- Prices
L.PRICE_HONOR = "%s Honor"
L.PRICE_MARKS = "%d %s marks"
L.PRICE_CHANGED = "The vendor asks another price now:"
L.PRICE_CHANGED_TO = "%s, %s: %s (was %s)"
L.PRICES_HEADER = "Prices of your class's PvP rewards:"
L.PRICES_CONFIRMED = "%d of %d confirmed at the vendor"
L.CONFIRMED = "confirmed"
L.NOT_CONFIRMED = "not confirmed"
L.PARTLY_CONFIRMED = "%d of %d confirmed"
L.VENDOR = "%s, %s %.1f, %.1f"
L.VENDOR_UNVERIFIED = "%s, %s about %.1f, %.1f"

-- Purchases and seals (an item's name first)
L.BOUGHT = "Bought"
L.BOUGHT_VALUE = "%s for %s"
L.BOUGHT_SEVERAL = "%s for %s each (%d)"
L.SEAL_USED = "Seal used:"
L.SEAL_USED_VALUE = "%s is now %s"

-- Errors (after "Failed to")
L.ERROR_UNKNOWN_COMMAND = "find subcommand '%s'. Use %s help to see available commands"
L.ERROR_ARGUMENT_COUNT = "execute command. Wrong number of arguments for '%s' (expected %s)"
L.ERROR_PRICES = "list the prices. The game does not tell your class and faction now"
L.ERROR_SETTINGS_COMBAT = "open settings. Not available in combat"

-- Slash command help
L.HELP_HEADER = "Commands:"
L.HELP_BARE = "Show this help"
L.HELP_ON = "Enable Forever PvP Gearing"
L.HELP_OFF = "Disable Forever PvP Gearing"
L.HELP_PRICES = "List what every PvP reward of your class costs and whether a vendor has confirmed it"
L.HELP_DEBUG = "Print what the game tells now: your rank, Rank Points, Honor, marks, owned rewards and the active AddOn restrictions"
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
