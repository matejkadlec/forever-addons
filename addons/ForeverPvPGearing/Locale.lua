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

-- Battleground games: what one gave (/fpg games and the line after a game), and the rates (/fpg rates)
L.RESULTS = {
    win = "Won %s",
    loss = "Lost %s",
    draw = "Draw in %s",
    left = "Left %s early",
    unknown = "Played %s"
}
L.GAIN_HONOR = "+%s Honor"
L.GAIN_MARK = "+%s mark"
L.GAIN_MARKS = "+%s marks"
L.GAIN_RANK = "+%s Rank Points"
L.GAIN_NOTHING = "nothing gained"
L.GAIN_CAPPED = "Honor cap reached"
L.GAMES_NONE = "No battleground recorded yet"
L.GAMES_HEADER = "Your last battlegrounds:"
L.GAMES_SHOWN = "%d of %d"
L.GAME_DATE = "%d %b %H:%M"
L.GAME_QUEUE = " (queue %s)"
L.GAME_GROUP = "group of %d"
L.MINUTES = "%d min"
L.SCORE = {
    kills = "killing blows %s",
    honorable = "honorable kills %s",
    deaths = "deaths %s",
    damage = "damage %s",
    healing = "healing %s"
}
L.RATES_HEADER = "What battlegrounds give you, from the last games of each:"
L.RATES_OF = "up to %d"
L.RATE_GAMES = "games %d (won %d, lost %d, draws %d, left early %d), win rate %s"
L.RATE_LENGTH = "%s min a game"
L.RATE_WAIT = " and %s min in the queue"
L.RATE_KINDS = {
    game = "a game",
    hour = "an hour",
    queued = "an hour with the queue"
}
L.RATE = {
    honor = "%s Honor",
    marks = "%s marks",
    rank = "%s Rank Points"
}
L.RATE_UNKNOWN = "not known yet (%d of %d games played to the end), estimate: %s marks a game"

-- The plan (/fpg plan)
L.PLAN_AIM = "Your next PvP reward:"
L.PLAN_DONE = "No PvP reward left that would improve your gear"
L.PLAN_SEAL = "%s (with its seal)"
L.PLAN_WORTH = "Worth %s points more than your gear, costs %s"
L.PLAN_NOW = "You can buy it now"
L.PLAN_MISSING = "Missing: %s"
L.PLAN_RANK = "Needs Rank %d (you are Rank %d): %s"
L.PLAN_RANK_NEVER = "not in sight"
L.PLAN_TIME = "Time until you can buy it: %s"
L.PLAN_REASON = "Why now: %s"
L.PLAN_NOTHING = "nothing"
L.PLAN_MINUTES = "about %d minutes"
L.PLAN_HOURS = "about %s hours"
L.PLAN_HOURS_UNKNOWN = "time not known yet"
L.PLAN_WHY = {
    pinned = "you pinned it",
    trinket = "the PvP trinket comes first",
    cap = "your Honor is nearly full",
    before = "fits in while the aim waits for its rank"
}
L.PLAN_BONUS = "completes a set's bonus for %d pieces"
L.PLAN_WAITS = "waits for Rank %d"
L.PLAN_AFTER = "After it:"
L.PLAN_ORDER = "In this order:"
L.PLAN_STEP = "%s: +%s, costs %s, %s"
L.PLAN_FROM_NOW = "%s from now"
L.PLAN_TOTAL = "All %d purchases: +%s, %s, %s"
L.PLAN_PAWN = "Values: Pawn's scale %s (/fpg weights)"
L.PLAN_PROFILE = "Values: built-in weights %s (/fpg weights)"
L.PLAN_PROFILE_DEFAULT = "Values: built-in weights %s, your class's starting choice (/fpg weights)"
L.PLAN_PROFILE_ESTIMATE = ", an estimate"
L.PLAN_NO_RATES = "Times: not known before %d battlegrounds played to the end; until then the order goes by worth for Honor"
L.PLAN_TIMES = "Times are hours in battlegrounds and their queues, at %s a week"
L.PLAN_ESTIMATED = "Marks are still an estimate for: %s"
L.PLAN_RANK_ESTIMATED = "The time to a rank is still an estimate"
L.PLAN_LOADING = "Not counted, the game has not loaded them yet: %d items. Try again in a moment"
L.PROFILES = {
    ranged = "Ranged physical",
    agility = "Melee Agility",
    strength = "Melee Strength",
    caster = "Caster damage",
    healer = "Healer"
}
L.PINNED = "Pinned, your aim until you buy it:"
L.UNPINNED = "No longer pinned:"
L.PINNED_NONE = "No reward is pinned"
L.SKIPPED = "Left out of the plan:"
L.UNSKIPPED = "Back in the plan:"
L.SKIPPED_LIST = "Left out of the plan (skip one again to bring it back):"
L.SKIPPED_NONE = "No reward is left out of the plan"
L.WEIGHTS_HEADER = "What values the items:"
L.WEIGHTS_PAWN = "%s (Pawn)"
L.WEIGHTS_BUILT_IN = "%s (built-in)"
L.WEIGHTS_SET = "Items are valued by"
L.TRINKET_FIRST = "Buy the PvP trinket first:"

-- Errors (after "Failed to")
L.ERROR_UNKNOWN_COMMAND = "find subcommand '%s'. Use %s help to see available commands"
L.ERROR_ARGUMENT_COUNT = "execute command. Wrong number of arguments for '%s' (expected %s)"
-- What a subcommand takes when it is not a number of words
L.ARGUMENT_TEXT = "an item's link, ID or name"
L.ERROR_PLAN = "make the plan. The game does not tell your class and faction now"
L.ERROR_NO_REWARD = "find this PvP reward of your class. Use its link, its ID or its name"
L.ERROR_REWARDS = "find one reward. %d of your class's rewards have '%s' in their name"
L.ERROR_OWNED = "pin %s. You already have it"
L.ERROR_WEIGHTS = "find '%s'. Use its number or its name from /fpg weights"
L.ERROR_PRICES = "list the prices. The game does not tell your class and faction now"
L.ERROR_SETTINGS_COMBAT = "open settings. Not available in combat"

-- Slash command help
L.HELP_HEADER = "Commands:"
L.HELP_BARE = "Show this help"
L.HELP_ON = "Enable Forever PvP Gearing"
L.HELP_OFF = "Disable Forever PvP Gearing"
L.HELP_PLAN = "Show the next PvP reward to aim for, what is missing for it and what comes after"
L.HELP_PIN = "Make a reward your aim until you buy it (its link, ID or name)"
L.HELP_UNPIN = "Let the plan choose the aim again"
L.HELP_SKIP = "Leave a reward out of the plan or bring it back (without one: list those left out)"
L.HELP_WEIGHTS = "List or choose what values the items: a Pawn scale or built-in weights"
L.HELP_TRINKET = "Turn \"Buy the PvP trinket first\" on or off (off: the plan leaves the trinket out)"
L.HELP_GAMES = "List your last battlegrounds and what each gave"
L.HELP_RATES = "Show what each battleground gives you a game and an hour"
L.HELP_PRICES = "List what every PvP reward of your class costs and whether a vendor has confirmed it"
L.HELP_DEBUG = "Print what the game tells now: your rank, Rank Points, Honor, marks, owned rewards, battleground and the active AddOn restrictions"
L.HELP_HELP = "Show this help"

-- /fpg debug
L.ON = "on"
L.OFF = "off"
L.DEBUG_HEADER = "%s v%s is"

-- Settings panel
L.SETTINGS_NAME = "PvP Gearing"
L.SETTINGS_DESCRIPTION = "Picks your next PvP reward from your gear, Honor, marks, rank and battlegrounds (/fpg plan)"
L.SETTINGS_TITLE = "|cFFFF8000Forever|r PvP Gearing"
L.SETTINGS_USER = "User Settings"
L.SETTINGS_ENABLE = "Enable PvP Gearing"
L.SETTINGS_TRINKET = "Buy the PvP trinket first"
L.SETTINGS_WEIGHTS = "Items are valued by"
L.SETTINGS_DEFAULTS = "Defaults"
