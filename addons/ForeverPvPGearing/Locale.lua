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
-- Short, for a tooltip's narrow line
L.BATTLEGROUNDS_SHORT = {
    [1] = "AV",
    [2] = "WSG",
    [3] = "AB",
    [1157] = "DI"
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
    finger = "Finger",
    relic = "Relic",
    neck = "Neck",
    onehand = "One-hand",
    mainhand = "Main hand",
    offhand = "Off hand",
    twohand = "Two-hand",
    ranged = "Ranged",
    shield = "Shield",
    held = "Held in off-hand",
    quiver = "Quiver",
    pouch = "Ammo pouch"
}
L.QUALITIES = {
    [3] = "Blue",
    [4] = "Epic"
}

-- An item whose name the game has not loaded, by its ID
L.ITEM_UNNAMED = "item %d"
L.ITEM_LOADING = "Loading..."

-- Chat
L.FAILED_TO = "Failed to"
L.ENABLED = "%s enabled"
L.DISABLED = "%s disabled"
L.ALREADY_ENABLED = "%s is already enabled"
L.ALREADY_DISABLED = "%s is already disabled"

-- The options by their setting (/fpg tracker, tooltip, queue and enchants; the settings page)
L.OPTION_NAMES = {
    enabled = "Enable Forever PvP Gearing",
    trinketFirst = "Buy the PvP trinket first",
    aimEpics = "Aim for the epic pieces (seals)",
    includePicks = "Include picks not bought with Honor",
    countBank = "Count the bank",
    alertAim = "Tell me when I can buy my aim",
    alertText = "Text on the screen",
    alertSound = "Sound",
    alertSoundKit = "Which sound",
    highlightAim = "Highlight my aim at the vendor",
    alertHonor = "Warn before the Honor cap",
    honorWarning = "From this much of the cap",
    alertMarks = "Warn when marks are nearly full",
    marksWarning = "From this many marks of a kind",
    alertRank = "Tell me at the week's cap of Rank Points",
    alertGame = "A line after each battleground",
    alertWeekly = "Remind me of an open Field of Honor week",
    showTracker = "Show the tracker",
    lockTracker = "Lock the tracker",
    hideTrackerInCombat = "Hide the tracker in combat",
    trackerScale = "Scale of the tracker",
    trackerOpacity = "Opacity of the tracker",
    planTooltip = "Show the place in your plan on tooltips",
    soldByTooltip = "Show where to buy PvP items on their tooltips",
    recordGames = "Record my battlegrounds",
    queueTime = "Count queue time in Honor an hour",
    leaveCapped = "Leave games at the Honor cap out of the averages",
    enchantAdvice = "Show enchant advice",
    onlyMyEnchants = "Only enchants my characters can make"
}

-- Prices
L.PRICE_HONOR = "%s Honor"
L.PRICE_GOLD = "%sg"
L.PRICE_SILVER = "%ss"
L.PRICE_COPPER = "%sc"
L.PRICE_MARKS = "%d %s marks"
L.SHORT_MARK = "%d %s Mark"
L.SHORT_MARKS = "%d %s Marks"
L.PRICE_CHANGED = "The vendor asks another price now:"
L.PRICE_CHANGED_TO = "%s, %s: %s (was %s)"
L.PRICES_HEADER = "Prices of your class's PvP rewards:"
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
-- The same in a table's cell
L.RESULTS_SHORT = {
    win = "Won",
    loss = "Lost",
    draw = "Draw",
    left = "Left",
    unknown = "?"
}
-- What a game or a turn-in gave and what is to go after it, in the chat only: the frames say it shorter
L.CHAT_HONOR = "%s Honor Points"
L.CHAT_MARK = "%d %s Mark"
L.CHAT_MARKS = "%d %s Marks"
L.GAIN_NOTHING = "nothing gained"
L.GAIN_CAPPED = "Honor cap reached"
L.GAMES_NONE = "No battleground recorded yet"
L.GAMES_HEADER = "Your last battlegrounds:"
L.GAMES_SHOWN = "%d of %d"
L.GAME_DATE = "%d %b %H:%M"
L.GAME_QUEUE = " (queue %s)"
L.GAME_GROUP = "group of %d"
L.MINUTES = "%d min"
L.SECONDS = "%d s"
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
L.RATE_WAIT_AVERAGE = " and ~%s min in the queue (not read yet: the average of your other battlegrounds)"
-- a number that counts such an average wait
L.ESTIMATED = "~%s"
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
L.RATE_UNKNOWN = "no game yet, estimate: %s marks a game"

-- The plan (/fpg plan)
L.PLAN_AIM = "Your next PvP reward:"
L.PLAN_DONE = "No PvP reward left that would improve your gear"
L.PLAN_SEAL = "%s (with its seal)"
L.PLAN_WORTH = "Worth %s points more than your gear, costs %s"
L.PLAN_RANK_NEVER = "not in sight"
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
L.PLAN_WAITS = "waits for %s"
L.PLAN_AFTER = "After it:"
L.PLAN_ORDER = "In this order:"
L.PLAN_STEP = "%s: +%s, costs %s, %s"
L.PLAN_FROM_NOW = "%s from now"
L.PLAN_TOTAL = "All %d purchases: +%s, %s, %s"
L.PLAN_PAWN = "Values: Pawn's scale %s (/fpg weights)"
L.PLAN_PROFILE = "Values: built-in weights %s (/fpg weights)"
L.PLAN_PROFILE_DEFAULT = "Values: built-in weights %s, your class's starting choice (/fpg weights)"
L.PLAN_PROFILE_ESTIMATE = ", an estimate"
L.PLAN_TIMES = "Times are hours in battlegrounds and their queues, at %s a week"
L.PLAN_ESTIMATED = "Still an estimate, with fewer than %d games of your own: %s"
L.PLAN_RANK_ESTIMATED = "The time to a rank is still an estimate"
L.PLAN_LOADING = "Not counted, the game has not loaded them yet: %d items. Try again in a moment"
L.PLAN_PICKS = "Also worth getting, not bought with Honor (/fpg picks):"
L.PLAN_PICK = "+%s, %s"
L.PLAN_BEATEN = "Left the plan: %s. %s"

-- The picks not bought with Honor (Picks.lua). An item's name is first
L.STANDINGS = {
    [5] = "Friendly",
    [6] = "Honored",
    [7] = "Revered",
    [8] = "Exalted"
}
L.PICK_BETTER = "%s is better: %s"
L.PICK_REALS = "%d Reals"
L.PICK_REALS_READY = "you have the Reals for it"
L.PICK_REALS_AFTER = "%s, after %s"
L.PICK_ITEMS = "%d %s"
L.PICK_QUEST_SHORT = "quest %s"
L.PICK_QUEST_READY = "turn in %s"
L.PICK_QUEST_DONE = "its quest is done"
L.PICK_REPUTATION = "%s reputation"
L.PICK_BUY = "you can buy it for about %s"
L.PICK_REAL_AMOUNT = "%d Tarnished Undermine Real"
L.PICK_REAL = "%s to go: 1 per boss in level 55+ dungeons, once a day per boss; %s, Booty Bay"
L.PICK_REAL_READY = "you can buy it now for %d Tarnished Undermine Real (you have %d); %s, Booty Bay"
L.PICK_REAL_AFTER = "%s. Save for %s first"
L.PICK_QUEST = "quest %s in %s"
L.PICK_QUEST_ITEMS = "%s: %s, you have %d"
L.PICK_QUEST_NOT_TAKEN = ". You do not have the quest yet"
L.PICK_QUEST_IS_DONE = "%s is done"
L.PICK_STANDING = "%s with %s"
L.PICK_STANDING_LEFT = "%s, %s to go"
L.PICK_STANDING_REACHED = "%s: reached, you can buy it for about %s"
-- What no weights tell the worth of
L.PICK_EFFECTS = {
    ranged_speed = "15% ranged attack speed"
}
-- Why a pick is not listed. An item's name is last
L.PICK_WHY = {
    less = "%s less than your %s",
    same = "no better than your %s",
    only = "you can have only one of it and %s, which is better for you",
    slot = "+%s, but %s is better for you",
    set = "it would break a set bonus you wear",
    hands = "no better than what you hold now",
    quiver = "it is for bows and crossbows, not for your weapon",
    pouch = "it is for guns, not for your weapon"
}
L.PICK_AGAINST = "%s against your %s"
-- Its two lines in the window: slot, standing, faction, what is left; vendor, place, price
L.PICK_ROW = "%s, %s with %s: %s"
L.PICK_ROW_SHORT = "%s, %s: %s"
L.PICK_ROW_REACHED = "reached"
L.PICK_ROW_PLACE = "%s, %s, about %s"
L.PICK_ROW_VENDOR = "%s, about %s"
L.PICK_ROW_GOLD = "about %s"
-- How a standing is reached
L.PICK_GAMES = "About %d %s games, at the %s reputation a game gives you"
L.PICK_GAMES_ONE = "About %d %s game, at the %s reputation a game gives you"
L.PICK_GAMES_UNKNOWN = "How many %s games that takes is shown after %d games of yours"
L.PICK_MARKS = "Handing in %d %s marks gives %d reputation too"
L.PICK_MARKS_QUESTS = "Handing in %d %s marks gives %d reputation too, and so do its quests (Quests tab)"
-- The line below the aim, and its tooltip
L.PICKS_TOP = "Also worth getting: %s"
L.PICKS_TOP_MORE = "Also worth getting: %s and %d more"
L.PICKS_TOP_TIP = "Better than what you wear, and not bought with Honor"
L.PICKS_TOP_ROW = "+%s %s: %s"
L.PICKS_TOP_CLICK = "Click to go to them in the list"

-- What to do for a step, one line (Advice.lua). An item's name is first
L.LINE_AND = "%s and %s"
L.LINE_MARK = "%d %s mark"
L.LINE_PAY = "%s: %s"
L.LINE_MARKS = "%s to go, about %s (about %s at your rates)"
L.LINE_MARKS_ESTIMATE = "%s to go, about %s (about %s, partly an estimate)"
L.LINE_HONOR = "%s to go: %s pays you best (about %s an hour%s), about %s"
-- behind "an hour" when the marks of its games are handed in for Honor
L.LINE_WITH_MARKS = " with its marks handed in"
L.LINE_HONOR_ALL = "%s to go: all four battlegrounds for %d marks of each pay you best (about %s an hour), about %s"
L.LINE_HONOR_ONLY = "%s to go: about %s Honor an hour in %s%s, the only one I know yet: about %s"
-- for a rank, when the battleground that pays best gives no Rank Points
L.LINE_HONOR_RANK = "%s to go: %s pays you best of those with Rank Points (about %s an hour%s), about %s"
L.LINE_HONOR_RANK_ANY = "%s to go: play any battleground but %s, which gives no Rank Points: about %s (an estimate)"
L.LINE_HONOR_ANY = "%s to go: about %s (an estimate, I know none of your battlegrounds yet)"
L.LINE_GAMES_OF = "%d %s"
L.LINE_GAMES_OTHER = "other"
L.LINE_GAME = "%s game"
L.LINE_GAMES = "%s games"
L.LINE_HOURS = "%d h"
L.LINE_HOURS_MINUTES = "%d h %d min"
L.LINE_RANK = "needs %s. You are Rank %d with %s to go%s: %s"
L.LINE_RANK_CAP = "; this week's cap allows Rank %d"
L.LINE_RANK_UNKNOWN = "needs %s. The game does not tell your rank now"
L.LINE_ONLY_RANK = "%s %s"
L.LINE_BOTH = "%s: %s. It also %s"
L.LINE_THIS_WEEK = "this week"
L.LINE_WEEK = "about %d week"
L.LINE_WEEKS = "about %d weeks"
L.LINE_ESTIMATE = " (an estimate)"
L.LINE_NOW = "%s: you can buy it now"
L.LINE_NOW_SEVERAL = "%s: you can buy them now"
L.LINE_SEAL_BUY = "Buy the %s (%s) and use it on your %s"
L.LINE_SEAL_USE = "Use your %s on your %s"
L.LINE_SEAL_FOR = "%s for your %s"
-- The line's short form: the tracker's, and what an item's tooltip says of the plan
L.SHORT_NOW = "you can buy it now"
L.SHORT_NOW_SEVERAL = "you can buy them now"
L.SHORT_SEAL = "use the seal you have"
L.SHORT_SEALS = "use the seals you have"
L.SHORT_GAMES = "about %s"
L.SHORT_TO_GO = "%s to go"
L.SHORT_RANK = "needs Rank %d"
L.TO_GO = "%s to go for %s"
L.TO_GO_NOW = "you can buy %s now"
L.TO_GO_RANK = "Rank %d"
L.TO_GO_POINTS = "%s Rank Points"
-- Where the vendors and quest givers stand, by their map or the key of their place
L.PLACES = {
    [1453] = "Champion's Hall, Stormwind",
    [1454] = "Hall of Legends, Orgrimmar",
    [1434] = "Booty Bay, Stranglethorn Vale",
    [1446] = "Gadgetzan, Tanaris",
    [1416] = "Alterac Mountains",
    [1455] = "Ironforge",
    [1459] = "inside Alterac Valley",
    [1440] = "Ashenvale",
    [1413] = "The Barrens",
    refuge = "Refuge Pointe, Arathi Highlands",
    hammerfall = "Hammerfall, Arathi Highlands",
    northwatch = "Northwatch Hold, The Barrens",
    merchant = "The Merchant Coast, The Barrens",
    stormwind = "Stormwind",
    orgrimmar = "Orgrimmar"
}
L.PLACE = "%s, %s (%.1f, %.1f)"
L.PLACE_UNVERIFIED = "%s, %s (about %.1f, %.1f)"

-- A PvP item's tooltip
L.TIP_SOLD_BY = "Sold by: %s"
L.TIP_PLAN = "PvP Gearing: %s"
L.TIP_AIM = "your aim"
L.TIP_STEP = "step %d of your plan"
L.TIP_FOR = "%s for %s"

-- The way to the vendor or quest giver
L.WAY_TOMTOM = "TomTom shows the way to"
L.WAY_PIN = "A map pin shows the way to"
L.WAY_VENDOR = "Your vendor:"
L.WAY_GIVER = "Your quest giver:"
L.WAY_OWN_PIN = "You have a map pin of your own, so I set none."
L.WAY_NONE = "No PvP reward to buy, so there is no vendor to go to"

-- Alerts
L.ALERT_AIM = "You can buy your PvP reward now:"
L.ALERT_AIM_SCREEN = "You can buy %s now"
L.ALERT_SEAL = "You have the seal for your PvP reward:"
L.ALERT_HONOR = "Your Honor is nearly full (%s of %s)."
L.ALERT_HONOR_BUY = "Buy now: %s"
L.ALERT_HONOR_SAVE = "Nothing in the plan can be bought yet, it saves for %s"
L.ALERT_HONOR_NOTHING = "The plan has nothing left to buy"
L.ALERT_REAL = "Your Tarnished Undermine Reals are nearly full (%d of %d)."
L.ALERT_MARKS = "Your %s marks are nearly full:"
L.ALERT_MARKS_VALUE = "%d of %d. %s"
L.ALERT_RANK = "You reached this week's cap of Rank Points:"
L.ALERT_RANK_VALUE = "Rank %d, more from the weekly reset on"
L.ALERTS_HEADER = "Alerts (name one to switch it):"
L.ALERT_NAMES = {
    aim = "Your aim can be bought",
    text = "Text on the screen for it",
    sound = "Sound for it",
    game = "Gains after a battleground",
    honor = "Honor or Reals nearly full",
    marks = "Marks nearly full",
    rank = "Weekly Rank Point cap reached",
    weekly = "Field of Honor week open, at login",
    vendor = "Highlight your aim at the vendor"
}

-- Field of Honor, the weekly quests (Weekly.lua). The objectives by the kind in Data/Weekly.lua: how many ("25", or
-- "3 of 25" for one in the quest log), the battleground
L.WEEKLY_NAME = "Field of Honor:"
L.WEEKLY_OBJECTIVES = {
    duels = "win %s duels",
    battles = "%s %s battles",
    kills = "%s enemy players killed in %s",
    arena = "%s players killed in the Battle Ring at Gurubashi Arena"
}
L.WEEKLY_OPEN = "week %d is open (%s): %s"
L.WEEKLY_PROGRESS = "%d of %d"
L.WEEKLY_ON = "week %d is not finished yet: %s"
-- all of it counted, while the client does not call it finished
L.WEEKLY_ON_ALL = "week %d is in your quest log: %s"
L.WEEKLY_ON_UNKNOWN = "week %d is in your quest log, not finished yet"
L.WEEKLY_READY = "week %d is finished. Hand it in to %s"
L.WEEKLY_OPEN_ONLY = "week %d is open: %s"
-- The Plan tab's line, by the quest's state
L.WEEKLY_TASKS = {
    off = "week %d is open (Quests tab)",
    on = "week %d is in your quest log (Quests tab)",
    ready = "week %d is finished, hand it in (Quests tab)"
}
L.WEEKLY_TITLE = "Field of Honor week %d"
L.WEEKLY_TAKE = "Take the quest first: only what you do after that counts"
L.WEEKLY_AND = ", and %s"
L.WEEKLY_IT = "it"
L.WEEKLY_COUNTS = "%s counts for Field of Honor week %d"
L.WEEKLY_COUNTS_TAKE = "%s counts for Field of Honor week %d once you have its quest"
L.TURN_IN = "Field of Honor week %d handed in:"
L.TURN_IN_UNKNOWN = "the game did not tell what it gave"
L.HONOR = "Honor"
L.CLICK_WAY = "Click: show the way"
L.CLICK_QUESTS = "Click: open the Quests tab"

-- What a quest pays (Quests.lua)
L.REWARD = "Reward: %s"
L.REWARD_NOT_YET = "not known yet"
L.REWARD_HONOR_UNKNOWN = "Honor (how much is not known yet)"
L.REWARD_MORE = "the rest is not known yet"
L.REWARD_LEGACY = "%d Legacy Point"
L.REWARD_CHOICE = "one of these: %s"
L.REWARD_REPUTATION = "%d reputation with %s"
L.REWARD_REPUTATION_ALSO = "%d with %s"
L.REWARD_COMMA = ", "
L.REWARD_AND = " and "

-- Marks to hand in (Marks.lua): the marks, their Honor, who takes them
L.OFFER = "Now: hand in %s for %s at %s"
L.OFFER_MARKS = "%d %s marks"
L.OFFER_ALL = "%d marks of each battleground"
L.OFFER_TAKER = "%s (%s)"
L.OFFER_TURN_INS = "%d turn-ins, %s each"
L.OFFER_TURN_IN = "%d turn-in, %s"
L.OFFER_EACH = "%d marks"
L.OFFER_EACH_ALL = "%d marks of each battleground"
L.OFFER_REWARD = "Each pays: %s"
-- several, and the first one gives more reputation than those after it
L.OFFER_REWARD_FIRST = "The first pays: %s"
L.OFFER_REWARD_AFTER = "Each after it pays: %s"
L.OFFER_SAVES = "Saves about %s of battlegrounds, by your own Honor an hour"
L.OFFER_BANK = "Some of these marks are in your bank"
L.OFFER_ALSO = "Also: %s"
L.MARKS_BEFORE_LOST = ". Do it before more are lost"
L.MARKS_FULL = "Your %s marks are nearly full (%d of %d). %s"
L.MARKS_AIM = "Your aim needs them, so keep them"
L.MARKS_NEEDED = "A later step of your plan needs them. Hand in %d at %s before your next game there, or its marks can be lost"
L.MARKS_LEVEL = "They can be handed in from level %d on"
L.MARKS_NO_ROOM = "Your Honor has no room for what they pay: spend Honor first"

-- The fastest way to Honor (Advice.lua, ns.FastestText): the way, what it pays an hour
L.FASTEST = "Fastest Honor for you: %s (about %s an hour)"
L.FASTEST_RANK = "Fastest Honor with Rank Points for you: %s (about %s an hour)"
L.FASTEST_ONLY = "The only battleground I know yet: %s (about %s Honor an hour)"
L.FASTEST_MARKS = "%s, and hand in every %d marks"
L.FASTEST_ALL = "play all four battlegrounds for %d marks of each, and hand them in together"
L.FASTEST_NO_RANK = "Handing in marks brings no Rank Points"
-- The ways compared, in the tooltips
L.WAYS_HEADER = "Your ways to Honor, an hour with the queue:"
L.WAYS_LINE = "%s: %s"
L.WAYS_KEPT = "%s: %s with its marks handed in, %s without"
L.WAYS_ALL = "All four for %d marks of each"
L.WAYS_ABOUT = "about %s"
L.WAYS_FEW = "\"About\": fewer than %d games. The plan counts your average of all battlegrounds with them"

-- The Quests tab (Quests.lua). A row's second line: what to do, who has it and where
L.QUESTS_HINT = "Click a quest for the way to who has it. Shift+click: link it in the chat"
L.QUEST_TIP = "Click: show the way. Shift+click: link in chat"
L.QUEST_GROUPS = {
    weekly = "Field of Honor",
    marks = "Marks for Honor",
    done = "Done (%d)"
}
L.QUEST_LINE = "%s. %s"
L.QUEST_HAND_IN = "Hand it in"
L.QUEST_TODO_UNKNOWN = "What it asks for is not known yet"
L.QUEST_TODO_MARKS = "Bring %d %s marks"
L.QUEST_TODO_MARKS_ALL = "Bring %d marks of each battleground"
L.QUEST_WEEK_DONE = "Week %d done"
L.QUEST_WEEKS_DONE = "Weeks 1 to %d done"
-- How a quest stands
L.QUEST_TAKE = "to take"
L.QUEST_ON = "in your quest log"
L.QUEST_ON_COUNT = "in your quest log: %d of %d"
L.QUEST_ON_GOALS = "in your quest log: %d of %d goals"
L.QUEST_READY = "to hand in"
L.QUEST_DONE = "done"
L.QUEST_UNKNOWN = "not read yet"
L.QUEST_OPENS = "opens on %s"
L.QUEST_DATE = "%a %d %b"
L.QUEST_AFTER_WEEK = "after week %d"
L.QUEST_NOT_OPEN = "not known if it is open"
L.QUEST_LEVEL = "from level %d"
L.QUEST_STANDING = "needs %s"
L.QUEST_STANDING_NOTE = "Needs %s with %s"
-- it follows a quest the character did in another bracket of levels
L.QUEST_BRACKET = "may need the level %d quest"
L.QUEST_BRACKET_NOTE = "It follows \"%s\" of level %d. You did that quest at another level, and whether that counts "
    .. "is not known: ask the quest giver"
L.STANDING_END = "all of Exalted"
L.QUEST_MARKS_ENOUGH = "enough for %d turn-ins"
L.QUEST_MARKS_ONCE = "enough for 1 turn-in"
L.QUEST_MARKS_FEW = "you have %d of %d"
L.QUEST_MARKS_FEW_ALL = "not enough marks yet"
L.QUEST_MARKS_PLAN = "Your plan needs some of these marks"

-- The window
L.WINDOW_TITLE = "Forever PvP Gearing"
L.TAB_PLAN = "Plan"
L.TAB_BATTLEGROUNDS = "Battlegrounds"
L.TAB_QUESTS = "Quests"
L.TAB_CHARACTERS = "Characters"
L.TAB_ENCHANTS = "Enchants"
L.WINDOW_HONOR = "Honor %s of %s"
L.WINDOW_HONOR_ONLY = "Honor %s"
L.WINDOW_HONOR_UNKNOWN = "Honor not known now"
L.WINDOW_RANK = "Rank %d: %s of %s Rank Points"
L.WINDOW_RANK_ONLY = "Rank %d: %s Rank Points"
L.WINDOW_RANK_UNKNOWN = "Rank not available now"
L.WINDOW_MARKS = "%d of %d"
L.WINDOW_HONOR_FULL = "Your Honor is nearly full: what you earn above the cap is lost"
L.WINDOW_MARKS_FULL = "Nearly full: you cannot carry more than %d"
L.WINDOW_AIM = "Your aim"
L.WINDOW_AIM_PINNED = "Your aim (pinned)"
-- An aim of several pieces: all of them are needed for the next set bonus, or not
L.WINDOW_AIM_BONUS = {
    pair = "Your aim (both for the set bonus)",
    three = "Your aim (all 3 for the set bonus)"
}
L.WINDOW_AIM_BETTER = "Your aim (better together)"
-- The pieces of one step (ns.GroupOf)
L.GROUPS = {
    pair = "both pieces",
    three = "all 3 pieces",
    seal = "the piece and its seal"
}
L.WINDOW_FOR = "For %s"
L.WINDOW_ONE_AT_A_TIME = "You can buy them one at a time."
L.WINDOW_NEXT = "Next"
L.WINDOW_TASKS = "Also to do"
L.WINDOW_DONE = "Done"
L.WINDOW_SKIPPED = "Left out"
L.WINDOW_PICKS = {
    reputation = "Also worth getting: for reputation",
    real = "Also worth getting: for Reals",
    quest = "Also worth getting: from quests"
}
L.WINDOW_PICKS_REALS = "Also worth getting: for Reals (you have %s)"
L.WINDOW_PICKS_OTHER = "Other gear not bought with Honor (%d), and why it is not in your plan"
L.WINDOW_PICKS_OTHER_TIP = "Click to show or hide it"
L.WINDOW_PICK_WHY = "Not worth it for you now: %s"
L.WINDOW_PICK_EFFECT = "It gives %s. Your stat weights cannot tell what that is worth, so compare it with the one you have"
L.WINDOW_PICK_GOLD = "Costs about %s then"
L.WINDOW_REALS_FULL = "Your Tarnished Undermine Reals are nearly full: what you loot above the cap is lost"
L.WINDOW_ROW_GAIN = "+%s"
L.WINDOW_PICK_SOURCES = {
    real = "Tarnished Undermine Reals",
    quest = "Quest reward",
    reputation = "Reputation reward"
}
L.WINDOW_PICK_BEATS = "Better than %s, so that left the plan"
L.WINDOW_BEATEN = "It left the plan: %s. Right-click that pick in the list and choose \"I will not get this\" to bring it back"
L.WINDOW_NEEDS_REALS = "Reals"
L.WINDOW_NEEDS_REPUTATION = "Reputation"
L.WINDOW_OFF = "Forever PvP Gearing is off. Switch it on with /fpg on or in the settings"
L.WINDOW_NO_PLAN = "The game does not tell your class and faction now"
L.WINDOW_LOADING = "The game is still loading %d items, the plan may change in a moment"
L.WINDOW_ALL_OWNED = "No PvP reward left that would improve your gear"
L.WINDOW_ROW_RANK = "Rank %d"
L.WINDOW_ROW_SEAL = "with its seal"
L.WINDOW_ROW_FREE = "you hold its seal"
L.WINDOW_PIECE = "Piece %d of %d of %s"
L.WINDOW_PIECE_SET = "its set"
L.WINDOW_BONUS = "Completes the bonus for %d pieces"
L.WINDOW_BONUS_TEXT = "Completes the bonus for %d pieces: %s"
L.WINDOW_GAIN = "Adds %s points to your gear (%s)"
L.WINDOW_GAIN_GROUP = {
    pair = "Both pieces together add %s points to your gear (%s)",
    three = "All 3 pieces together add %s points to your gear (%s)",
    seal = "The piece and its seal together add %s points to your gear (%s)"
}
L.WINDOW_WEIGHTS_PAWN = "Pawn's scale %s"
L.WINDOW_WEIGHTS_BUILT_IN = "built-in weights %s"
L.WINDOW_NEEDS_HONOR = "Honor"
L.WINDOW_NEEDS_MARKS = "%s marks"
L.WINDOW_NEEDS_RANK = "Rank"
L.WINDOW_NEEDS = "%s of %s"
L.WINDOW_GOLD = "Also costs %s"
L.WINDOW_LATER = "It comes after the purchases above it in the list: %s"
L.WINDOW_OWNED = "You have it"
L.WINDOW_IS_SKIPPED = "You left it out of the plan. Right-click it in the list to bring it back"
L.WINDOW_VENDOR = "Sold by"
L.WINDOW_WAY = "Show the way"
L.WINDOW_SETTINGS = "Settings"
L.WINDOW_WHY = "Why now: %s"
L.WINDOW_HINT = "Right-click: pin or skip. Shift+click: link in chat. Ctrl+click: Dressing Room"
-- The plan of another character (FRV-692)
L.WINDOW_OTHER = "You are looking at %s, last seen %s"
L.WINDOW_OTHER_BACK = "Back to my plan"
L.WINDOW_OTHER_HINT = "Shift+click: link in chat. Ctrl+click: Dressing Room"
L.WINDOW_OTHER_SKIPPED = "It is left out of this character's plan"
L.WINDOW_OTHER_BEATEN = "It left the plan: %s"
L.MENU_PIN = "Pin as my next aim"
L.MENU_UNPIN = "Remove pin"
L.MENU_SKIP = "Skip this item"
L.MENU_UNSKIP = "Remove skip"
L.MENU_PICK_SKIP = "I will not get this"
L.MENU_PICK_UNSKIP = "I may get this"
L.BINDING_TOGGLE = "Open or close Forever PvP Gearing"

-- The Battlegrounds tab
L.PERIODS = {
    week = "This week",
    days = "Last 7 days",
    all = "All time"
}
L.STATS_QUEUE = "With queue time"
L.STATS_QUEUE_TIP = "Honor an hour counts the time you waited in the queue. ~ marks a number that counts the average wait of your other battlegrounds"
L.STATS_QUEUE_NONE = "No queue was read in these games yet, so the numbers have none"
L.STATS_TOTAL = "All battlegrounds"
L.STATS_COLUMNS = {
    battleground = "Battleground",
    games = "Games",
    wins = "Won",
    losses = "Lost",
    winRate = "Win rate",
    minutes = "Length",
    honor = "Honor",
    hour = "Honor/h",
    rank = "Rank Pts",
    marks = "Marks"
}
L.STATS_TIPS = {
    battleground = "Click a column to sort by it. This week is the PvP week, from one weekly reset to the next. Numbers in grey come from fewer than 3 games and can still change a lot",
    games = "Every battleground recorded, those you left early too",
    wins = "Games won",
    losses = "Games lost",
    winRate = "Games won of those played to the end with a result",
    minutes = "Average time from entering to leaving",
    honor = "Average Honor of a game. Games that ended at the Honor cap are left out, unless the settings count them",
    hour = "Honor an hour, with or without the time in the queue (the switch above). Games that ended at the Honor cap are left out, unless the settings count them",
    rank = "Average Rank Points of a game. Games that ended at the week's cap are left out",
    marks = "Average marks of a game. Games that filled your marks are left out"
}
L.STATS_ROW_TIP = "Draws: %d, left early: %d. The Honor comes from %d of %d games"
L.STATS_FEW_ONE = "Only %d game so far, this will still change a lot"
L.STATS_FEW = "Only %d games so far, this will still change a lot"
L.STATS_ALL_CAPPED = {
    honor = "Its Honor is not known: every game ended at the Honor cap",
    rank = "Its Rank Points are not known: every game ended at the week's cap",
    marks = "Its marks are not known: every game filled your marks"
}
L.NO_RANK = "%s gives no Rank Points"
L.STATS_WAIT_TIP = "Its queue was not read yet, so the average wait of your other battlegrounds counts (%s)"
L.STATS_LAST = "Your last %d games"
L.GAMES_COLUMNS = {
    entered = "Time",
    battleground = "Battleground",
    result = "Result",
    minutes = "Length",
    queue = "Queue",
    honor = "Honor",
    marks = "Marks",
    rank = "Rank P.",
    kills = "KB",
    honorable = "HK",
    deaths = "Deaths",
    damage = "Damage",
    damagePlace = "#",
    healing = "Healing",
    healingPlace = "#"
}
L.GAMES_TIPS = {
    entered = "When you entered. Click a column to sort by it",
    battleground = "The battleground",
    result = "Left: you left before the end",
    minutes = "Time from entering to leaving",
    queue = "How long you waited in the queue",
    honor = "Honor gained",
    marks = "Marks of honor gained",
    rank = "Rank Points gained",
    kills = "Your killing blows. Empty where the game did not tell them",
    honorable = "Your honorable kills. Empty where the game did not tell them",
    deaths = "Your deaths. Empty where the game did not tell them",
    damage = "Your damage. Empty where the game did not tell it",
    damagePlace = "Your place in your team by damage. Empty where the game did not tell it",
    healing = "Your healing. Empty where the game did not tell it",
    healingPlace = "Your place in your team by healing. Empty where the game did not tell it"
}
-- A place's tooltip: the place, of how many
L.PLACE_TIPS = {
    damage = "%s of %d in your team by damage",
    healing = "%s of %d in your team by healing"
}
-- A number as a place, by its last digit; the others and 11 to 13 are L.ORDINAL
L.ORDINALS = { "%dst", "%dnd", "%drd" }
L.ORDINAL = "%dth"
L.STATS_RESET = "Reset statistics"
L.STATS_CONFIRM = "Delete the %d battlegrounds recorded for this character? This cannot be undone"
L.STATS_DELETE = "Delete"
L.STATS_KEEP = "Keep"
L.STATS_DELETED = "Battlegrounds deleted for this character:"
L.ADVICE_MARKS = "Queue %s: you need %d of its marks (%s)"
L.ADVICE_GAME = "about %d game"
L.ADVICE_GAMES = "about %d games"
L.ADVICE_ESTIMATE = ", an estimate"
L.ADVICE_RANK_ANY = "Queue any battleground but %s for your rank: it gives no Rank Points"
L.ADVICE_UNKNOWN = "Which battleground pays you best is not known yet: play one to the end, below the Honor cap"
L.ADVICE_CALL_IT = ", and it is this week's Call to Arms"
L.ADVICE_CALL_THIS = ". %s is also this week's Call to Arms"
L.ADVICE_CALL = ". This week's Call to Arms: %s (more Honor and Rank Points)"
L.ADVICE_CALL_CAPPED = ". This week's Call to Arms: %s (more Honor)"
L.CALL_TIP = "Call to Arms until %s: more Honor and Rank Points. No quest is needed"
L.CALL_DATE = "!%d %b"
L.ADVICE_CAP = "You reached this week's cap of Rank Points: more games give Honor and marks only"
L.PACE_WEEK = "Rank Points this week: %s"
L.PACE_OF = "%s of %s (cap: Rank %d)"
L.PACE_SINCE = "%s or more"
L.PACE_TO_CAP = ", %s to the cap (Rank %d)"
L.PACE_UNKNOWN = "not known now"
L.PACE_NO_RANK = "The game does not tell your rank now"
L.PACE_LAST_RANK = "You have the highest rank"
L.PACE_THIS_WEEK = "Rank %d this week at your pace"
L.PACE_IN_WEEK = "Rank %d in about %d week at your pace"
L.PACE_IN_WEEKS = "Rank %d in about %d weeks at your pace"
L.PACE_NEVER = "Rank %d is not in sight at your pace"

-- The Characters tab
L.CHARACTERS_HINT = "Click a character to see its plan. Right-click it for more. The numbers are those of its last login"
L.CHARACTERS_COLUMNS = {
    name = "Character",
    honor = "Honor",
    rank = "Rank",
    aim = "Next reward",
    seen = "Last seen"
}
L.CHARACTERS_TIPS = {
    name = "Every character you have logged in on with this AddOn. The game gives the server as a number only",
    honor = "Honor and its cap, orange when it is nearly full",
    marks = "%s marks, orange when they are nearly full",
    rank = "PvP rank, and the Rank Points into it",
    aim = "What its plan would get next, and what is missing for that",
    seen = "When the AddOn last read this character"
}
L.CHARACTERS_SERVER = "Server %s"
L.CHARACTERS_LEVEL = "Level %d %s"
L.CHARACTERS_OF = "of %s"
L.CHARACTERS_SEEN = "Last seen: %s"
L.SEEN_PLAYED = "playing now"
L.SEEN_NOW = "under 1 h ago"
L.SEEN_HOURS = "%d h ago"
L.SEEN_DAY = "%d day ago"
L.SEEN_DAYS = "%d days ago"
L.CHARACTERS_LOG_IN = "Log in to refresh"
L.CHARACTERS_LOG_IN_TIP = "What is saved of this character is not complete or comes from an older version. Log in on it once"
L.CHARACTERS_LOADING = "Items are still loading"
L.CHARACTERS_NO_AIM = "Nothing left to buy"
L.CHARACTERS_WEIGHTS = "by built-in weights %s"
L.CHARACTERS_WEIGHTS_TIP = "Its items are valued by the built-in weights %s: Pawn's scales are known only for the character you play. Its own plan may differ"
L.CHARACTERS_HONOR_FULL = "Honor nearly full: %s of %s"
L.CHARACTERS_MARKS_FULL = "%s marks nearly full: %d of %d"
L.CHARACTERS_CLICK = "Click: see its plan. Right-click: menu"
L.CHARACTERS_CLICK_OWN = "Click: your plan"
L.CHARACTERS_CLICK_FORGET = "Right-click: menu"
L.MENU_CHARACTER_PLAN = "Show the plan"
L.MENU_CHARACTER_FORGET = "Forget this character"
L.CHARACTERS_CONFIRM = "Forget %s? What is saved of it and its %d recorded battlegrounds are deleted. This cannot be undone"
L.CHARACTERS_FORGET = "Forget"
L.CHARACTERS_KEEP = "Keep"
L.CHARACTERS_FORGOTTEN = "Forgotten:"

-- The tracker
L.TRACKER_BAR = "%s: %s of %s"
L.TRACKER_TIP = "LMB: open the window. RMB: menu. Drag: move it"
L.TRACKER_WAY = "Show the way to the vendor"
L.TRACKER_LOCK = "Lock"
L.TRACKER_UNLOCK = "Unlock"
L.TRACKER_HIDE = "Hide the tracker"
L.TRACKER_HIDDEN = "The tracker is hidden. Bring it back in the settings or with"

-- What values the items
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
L.INCLUDE_PICKS = "Include picks not bought with Honor:"

-- Enchants (/fpg enchants)
L.ENCHANT_SLOTS = "Name a slot to see its best enchants:"
L.ENCHANTS_HEADER = "The best enchants for"
L.ENCHANT_LINE = "%d. %s: %s, worth %s points (%s)"
L.ENCHANT_SKILL = "%s %d, %s"
L.ENCHANT_SKILL_ABOUT = "%s about %d, %s"
L.ENCHANT_TRAINER = "from a trainer"
L.ENCHANT_FOUND = "from a quest or a drop"
-- What teaches a recipe that no trainer does
L.ENCHANT_TAUGHT = {
    Enchanting = "from a formula",
    Leatherworking = "from a pattern",
    Blacksmithing = "from plans",
    Engineering = "from a schematic"
}
L.ENCHANTS_NONE = "No enchant for this slot is worth anything to you"
L.ENCHANTS_NOT_OPEN = "Nothing better can be had yet: what would help you here comes from raids that are not open on Forever"
L.ENCHANTS_UNKNOWN = "Not ranked, what they give is not known as a number: %s"
L.ENCHANTS_NONE_MINE = "None of your characters can make an enchant for this slot that is worth anything to you. /fpg enchants mine shows the others too"

-- Enchants in the window
L.ENCHANTS_SECTION = "Enchants for this slot"
L.ENCHANT_TITLE = "%d. %s: %s"
L.ENCHANT_MATERIAL = "%dx %s"
L.ENCHANT_COST = "Materials: %s"
L.COST_UNKNOWN = "price unknown"
L.COST_AT_LEAST = "at least %s"
L.COST_MISSING = "(no price for %s)"
L.ENCHANT_YOU = "You"
L.ENCHANT_MAKERS = "%s can make it (%s)"
L.ENCHANT_NEEDS = "needs %s"
L.ENCHANT_AFTER_SEAL = "Enchant after the seal when the seal is close: it is not known whether the seal keeps the enchant"
L.ENCHANTS_NO_PRICES = "Prices come from the Auctionator AddOn, which is not loaded"
L.ENCHANTS_WORN = "You wear"
L.ENCHANTS_BEST = "Best enchant"
L.ENCHANTS_NO_GEAR = "You wear nothing that takes an enchant"
L.ENCHANT_NO = "no enchant"
L.ENCHANT_NOT_KNOWN = "an enchant this AddOn does not know"
L.ENCHANT_DONE = "done"
L.ENCHANT_NOTHING = "none to recommend"
L.ENCHANT_NOT_OPEN = "nothing better can be had yet"
L.ENCHANT_BEST = "%s (%s)"
L.ENCHANT_NOW = "%s: %s"
L.ENCHANTS_HINT = "Click a piece for its best enchants. Shift+click an enchant: its materials into the open chat box"
L.ENCHANTS_HINT_LEARN = "Open the profession window once on each character who crafts: then this tab says who can make what"
L.ENCHANT_NO_MATERIALS = "This one has no materials, it is from a quest or a drop"
L.ENCHANT_NO_CHAT = "Open a chat box first (Enter), then Shift+click the enchant to put its materials into it"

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
L.ERROR_ALERT = "find the alert '%s'. Use /fpg alerts to see their names"
L.ERROR_TRACKER = "find the tracker option '%s'. Use lock, combat, scale or opacity"
L.ERROR_TRACKER_NUMBER = "set the tracker's %s. Use a number from %d to %d"
L.ERROR_ENCHANTS = "list the enchants. The game does not tell your class and faction now"
L.ERROR_ENCHANT_SLOT = "find the slot '%s'. Use one of: %s"
L.ERROR_PRICES = "list the prices. The game does not tell your class and faction now"
L.ERROR_SETTINGS_COMBAT = "open settings. Not available in combat"

-- Slash command help
L.HELP_HEADER = "Commands:"
L.HELP_BARE = "Open or close the window"
L.HELP_ON = "Enable Forever PvP Gearing"
L.HELP_OFF = "Disable Forever PvP Gearing"
L.HELP_PLAN = "Show the next PvP reward to aim for, what is missing for it and what comes after"
L.HELP_PIN = "Make a reward your aim until you buy it (its link, ID or name)"
L.HELP_UNPIN = "Let the plan choose the aim again"
L.HELP_SKIP = "Leave a reward or a pick out of the plan or bring it back (without one: list those left out)"
L.HELP_WEIGHTS = "List or choose what values the items: a Pawn scale or built-in weights"
L.HELP_TRINKET = "Turn \"Buy the PvP trinket first\" on or off (off: the plan leaves the trinket out)"
L.HELP_PICKS = "Turn \"Include picks not bought with Honor\" on or off (Reals, quests, reputation)"
L.HELP_ENCHANTS = "Show the best enchants for a slot (without one: list the slots)"
L.HELP_ENCHANTS_ADVICE = "Turn the enchant advice in the window on or off"
L.HELP_ENCHANTS_MINE = "Turn showing only enchants your characters can make on or off"
L.HELP_WAY = "Show the way to the vendor of your aim"
L.HELP_ALERTS = "Turn an alert on or off by its name (without one: list them)"
L.HELP_TRACKER = "Show or hide the tracker, the small frame with your aim"
L.HELP_TRACKER_LOCK = "Lock or unlock the tracker's place"
L.HELP_TRACKER_COMBAT = "Turn hiding the tracker in combat on or off"
L.HELP_TRACKER_SCALE = "Set the tracker's scale (%d-%d, default 100)"
L.HELP_TRACKER_OPACITY = "Set the tracker's opacity (%d-%d, default 100)"
L.HELP_TOOLTIP = "Turn the line about your plan on item tooltips on or off"
L.HELP_QUEUE = "Turn counting the queue time in the Battlegrounds tab's Honor an hour on or off"
L.HELP_GAMES = "List your last battlegrounds and what each gave"
L.HELP_RATES = "Show what each battleground gives you a game and an hour"
L.HELP_PRICES = "List what every PvP reward of your class costs and who sells it"
L.HELP_OPTIONS = "Open the settings"
L.HELP_DEBUG = "Print what the game tells now: your rank, Rank Points, Honor, marks, owned rewards, battleground and the active AddOn restrictions"
L.HELP_HELP = "Show this help"

-- /fpg debug
L.ON = "on"
L.OFF = "off"
L.DEBUG_HEADER = "%s v%s is"

-- Settings panel
L.SETTINGS_NAME = "PvP Gearing"
L.SETTINGS_DESCRIPTION = "Picks your next PvP reward from your gear, Honor, marks, rank and battlegrounds (/fpg)"
L.SETTINGS_INSTALLED = "Settings of the installed AddOns:"
L.SETTINGS_PAGE = "Your next PvP reward: the plan, its alerts and what is shown."
L.SETTINGS_WEIGHTS = "Items are valued by"
L.CANCEL = "Cancel"
L.NEEDS = "Needs \"%s\"."
L.NOT_SHOWN = "Belongs to the character you play. Pick the settings it uses in \"Settings for\" to change it."
L.TAB_GENERAL = "General"
L.TAB_ALERTS = "Alerts"
L.TAB_TRACKER = "Tracker"

-- What each option does; its default is added below it
L.OPTION_TIPS = {
    enabled = "Switches the whole AddOn on or off, like /fpg on and /fpg off. What happens while it is off is not recorded.",
    trinketFirst = "The PvP trinket is your aim until you own it. Off: the plan leaves the trinket out.",
    aimEpics = "The plan may aim for epic pieces, which need the blue piece and its slot's seal. Off: only the blue pieces, "
        .. "the weapons and accessories. An epic piece you pin stays your aim.",
    includePicks = "Gear for Tarnished Undermine Reals, from quests and from reputation competes with the Honor rewards.",
    countBank = "Marks and seals in your bank count as if you had them with you. Off: only those in your bags. "
        .. "The bank is known from your last visit. The warning about full marks always counts the bank.",
    alertAim = "A line in the chat as soon as you have the Honor, the marks and the rank for your aim.",
    alertText = "The same as a text in the middle of the screen.",
    alertSound = "Plays a sound with it.",
    alertSoundKit = "Every sound of the game. Rest the mouse on one in the list to hear it.",
    highlightAim = "A glow around what your aim needs, in the window of the vendor who sells it.",
    alertHonor = "A line in the chat when your Honor or your Reals are nearly full, with what you can buy now.",
    honorWarning = "The warning comes at this part of the most Honor (or Reals) you can hold.",
    alertMarks = "A line in the chat when the marks of a battleground are nearly full. You can hold 30 of each.",
    marksWarning = "The warning comes at this many marks of one battleground, those in the bank included.",
    alertRank = "A line in the chat when you reach the most Rank Points this week allows.",
    alertGame = "What the battleground gave you and what is left for your aim.",
    alertWeekly = "A line in the chat at login while a week of the Field of Honor quests is open to you.",
    showTracker = "A small frame with your aim, its Honor and marks and what to do next.",
    lockTracker = "Keeps it from being dragged.",
    hideTrackerInCombat = "Hides it while you fight.",
    trackerScale = "Its size.",
    trackerOpacity = "How solid it is: 100% hides what is behind it the most.",
    planTooltip = "A line on a PvP item's tooltip: your aim, or which step of your plan it is.",
    soldByTooltip = "The vendor, the place and the price on a PvP item's tooltip.",
    recordGames = "Saves each battleground: its result, length and queue and what it gave. The plan's times and the "
        .. "Battlegrounds tab are made of them. Off: nothing new is recorded, what is saved stays.",
    queueTime = "An hour is an hour with the waiting in the queue. Off: only the time inside.",
    leaveCapped = "A game played at the Honor cap gave you less than it is worth, so it does not count for the Honor a game and an hour.",
    enchantAdvice = "The best enchants of a slot beside the item you select, and in the Enchants tab.",
    onlyMyEnchants = "Leaves out enchants that none of your characters can make. Open each one's profession window once."
}

-- The cards and their rows
L.CARD_WINDOW = "Window"
L.WINDOW_KEY = "Opens with the key: %s"
L.NO_KEY = "none"
L.BINDINGS = "Key bindings..."
L.BINDINGS_TIP = "Opens the game's key bindings at Jim's Forever AddOns. /fpg opens the window too."
L.CARD_PROBLEM = "When something looks wrong"
L.DEBUG_LINES = {
    "/fpg debug prints in the chat what the game tells the AddOn now:",
    "your rank, Honor, marks and rewards. Add it when you report a problem."
}
L.CARD_PLAN = "What the plan may choose"
L.CARD_WEIGHTS = "What an item is worth"
L.WEIGHTS_AUTO = "Automatic"
L.WEIGHTS_TIP = "Pawn's scales while Pawn is loaded, and the built-in weights. Automatic takes a Pawn scale for PvP, else "
    .. "Pawn's first one, else your class's built-in weights. Saved for this character only; Defaults does not change it."
L.WEIGHTS_NOW = "Used now: %s"
L.WEIGHTS_MISSING = "Not found: %s. Used in its place: %s"
L.CARD_ITEMS = "Pinned and skipped items"
L.ITEMS_NONE = "None. Right-click an item in the window to pin or skip it."
L.ITEMS_HINT = "A pinned item is your aim until you buy it, a skipped one is left out."
L.ITEM_PINNED = "pinned"
L.ITEM_SKIPPED = "skipped"
L.REMOVE = "Remove"
L.ITEMS_RESET = "Reset all"
L.ITEMS_RESET_TIP = "Unpins your aim and brings back every skipped item, after you confirm it."
L.ITEMS_CONFIRM = "Unpin your aim and bring back every skipped item of this character?"
L.CARD_AIM = "When my aim can be bought"
L.CARD_FULL = "Before something is full"
L.CARD_AFTER = "After a battleground"
L.CARD_LOGIN = "At login"
L.TEST = "Test"
L.TEST_TIP = "Shows the text and plays the sound as they are set here."
L.TEST_NOTHING = "Needs \"Text on the screen\" or \"Sound\"."
L.ALERT_TEST = "This is how your aim is announced"
L.CARD_TOOLTIPS = "Item tooltips"
L.CARD_RECORD = "Recording"
L.GAMES_RECORDED = "Recorded for this character: %d"
L.STATS_RESET_TIP = "Deletes this character's recorded battlegrounds, after you confirm it. The plan's times are made of them."
L.STATS_NOTHING = "No battleground is recorded for this character."
L.CARD_AVERAGES = "Averages"
