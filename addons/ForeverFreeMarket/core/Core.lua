local addonName, FM = ...

-- Namespace, constants, printing helpers and the saved variables root.

local print = print
local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local string_format = string.format

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000",
    GREY = "|cFF9D9D9D",
    HINT = "|cFFC6C6C6", -- the helper texts of the dialogs: a lighter grey, in the size of their labels (FRV-628)
    BLUE = "|cFF66CCFF",
    GREEN = "|cFF33FF66",
    WHITE = "|cFFFFFFFF"
}

FM.COLOR = COLOR
FM.ADDON_PREFIX = "FFM"
FM.ADDON_FULL_NAME = "ForeverFreeMarket" -- the folder: what the game names in its events (ADDON_ACTION_BLOCKED)
FM.DISPLAY_NAME = "Forever Free Market" -- the name players read (FRV-645; the AddOn list adds the blue "[Core]")
FM.SLASH_COMMAND = "/ffm"

-- All stored timestamps are minutes since this moment (2026-01-01 00:00 UTC), base36 encoded
FM.EPOCH = 1767225600

-- FM.dataVersion (scan/Snapshot.lua starts it) rises with every change the windows and tooltips read: their caches go by
-- it. A change no row of the marketplace reads (a setting, an AH search's record) raises it here, so FM.RowsVersion,
-- what changed of the data behind the rows, stays and they need not be computed again (FRV-565). The settings the rows
-- do read count by their values (trade/calc/Triggers.lua FM.ROW_SETTINGS)
function FM.ViewChanged()
    FM.dataVersion = (FM.dataVersion or 0) + 1
    FM.viewVersion = (FM.viewVersion or 0) + 1
end

function FM.RowsVersion()
    return (FM.dataVersion or 0) - (FM.viewVersion or 0)
end

FM.DEFAULTS = {
    marketEnabled = true, -- "Enable marketplace" (FRV-253): the market table opens and plans; off, it never opens and
                          -- nothing of it runs (the scans, the logs, the tooltips and Auctionator's prices go on)
    sniperEnabled = true, -- "Enable sniper" (FRV-253): the sniper window opens and searches; off, it never opens
    autoDeepScan = true, -- run a deep (replicate) scan when the AH opens and the 15 min cooldown is over
    rescanWhileOpen = true, -- and again every 15 min while the AH stays open
    feedAuctionator = true, -- write our prices into Auctionator's price database on every refresh of our data
    tooltip = true, -- the AH price line (where Auctionator leaves none) and the cost section on item tooltips
    chatSummary = true, -- "Chat lines for automatic scans" (FRV-595): one line per scan that started by itself, the feed
                        -- import and Auctionator's scan; a scan you start prints its lines either way
    chatLogin = true, -- "Chat line at login with the keys" (FRV-595); a key taken from another action always says so
    -- what happens by itself at the AH (FRV-596, Settings > General > At the Auction House)
    undercutOnOpen = true, -- "Undercut scan when the AH opens" (ui/AuctionsCancel.lua)
    flipCheck = true, -- "Check the plan's flips at the AH" (FRV-729, scan/Search.lua FM.FlipCheckTick)
    ahButtons = true, -- "Show the FFM: buttons on the Auction House window" (FM.AHButtonShown)
    openWithAH = false, -- "Open the marketplace when the AH opens", once per visit (ui/table/Frame.lua)
    closeWithAH = false, -- its child "Close it with the AH": only a window openWithAH opened
    timingChat = false, -- /ffm perf on: one chat line after each computing with what it took (FRV-564, core/Timing.lua)
    -- price watches (FRV-145, trade/Watch.lua): how a met one says so (FRV-147: ui/WatchAlert.lua), and what a new
    -- watch starts with
    watchChat = true, -- "Chat line when a watch is met"
    watchText = true, -- "Text on the screen"
    watchSound = true, -- "Sound", the one of watchSoundKit
    -- a SOUNDKIT key: the game clock's alarm, neither the sniper's ping nor its coin
    watchSoundKit = "ALARM_CLOCK_WARNING_2",
    watchFlash = false, -- "Flash the taskbar icon"
    watchMinUnits = 1, -- a new watch's min. units: the price that counts is the Nth cheapest unit of others
    watchChangePct = 10, -- a new watch's "Changes by" percent
    watchQuietMin = 60, -- at most one notification per watch in this many minutes (every watch)
    watchLiveCheck = true, -- watched items join the sniper's search round while its window is open at the AH (FRV-151)
    tableNoOutliers = true, -- market table: hide outliers (far off profit per 1g, junk vendor markups)
    -- Settings > Marketplace > Rows (FRV-559; one amount for both, tableMinProfit, until 1.154): the minimum profit per
    -- item of Craft (while its Profitable is checked) and of Flip, each a % of what one item costs (PctOn, Pct) and /
    -- or an amount in copper (AmountOn, Amount); with both checked Logic combines them, "higher" (the higher minimum),
    -- "lower" or "sum" (FM.MIN_LOGIC); neither checked: no minimum. Picks has its own Profit since FRV-126
    tableMinCraftPctOn = true, tableMinCraftPct = 10, tableMinCraftAmountOn = false, tableMinCraftAmount = 0,
    tableMinCraftLogic = "higher",
    tableMinFlipPctOn = true, tableMinFlipPct = 10, tableMinFlipAmountOn = false, tableMinFlipAmount = 0,
    tableMinFlipLogic = "higher",
    tableInvestPct = 90, -- picks: "[X] %": the share of your gold the whole plan may use, in percent (at most 100 counts
                         -- unless tablePicksOverGold, then 999; at most 90 until 1.75, FRV-250)
    tableInvestPicks = 3, -- picks: "Picks [Y]": the plan has up to this many picks
    tableInvestPctOn = true, -- picks: "Invest [X] % [x]" checked: the % of your gold is a budget (FRV-126: one or both)
    tableInvestManual = false, -- picks: "[g] [s] [c] [x]" checked: tableInvestAmount is a budget (FRV-95; FRV-126: one or both)
    tableInvestAmount = 0, -- picks: the budget set by hand, in copper (capped at your gold unless tablePicksOverGold;
                           -- at 90% of it until 1.75, FRV-250)
    tableInvestLogic = "both", -- picks: Invest under "When % and amount are both checked" (settings, Picks tab,
                               -- FRV-126), both boxes checked: "both" = within both budgets (the smaller), "either" =
                               -- within one of them (the larger)
    tableProfitPct = 10, -- picks: "Profit [P] %": a pick earns at least P % of what one unit costs you per item (FRV-126)
    tableProfitPctOn = true, -- picks: the Profit % checked
    tableProfitAmount = 10000, -- picks: "Profit ... [g] [s] [c]": a pick earns at least this in total, all its units, in
                               -- copper (FRV-126; per item and 10c by default until 1.171, FRV-635: a saved one stays)
    tableProfitManual = false, -- picks: the Profit amount checked
    tableProfitLogic = "either", -- picks: Profit under "When % and amount are both checked" (settings, Picks tab,
                                 -- FRV-126), both boxes checked: "either" = one of them is met (the lower), "both" =
                                 -- both are met (the higher)
    tablePicksOverGold = false, -- picks: "Allow a budget over your gold" (settings, Picks tab, FRV-95)
    tablePicksDynamic = true, -- picks: "Let the plan choose the number of picks" (settings panel, FRV-268): each new plan chooses how many
                              -- picks it has; tableInvestPicks stays the last number set by hand and decides while off
    tablePicksFormula = "optimized", -- picks: "Picks formula" (the Picks tab's dropdown, FRV-368, FRV-369): how the plan
                                     -- weighs gold against time, "ppg" (Maximize PPG), "optimized" (Optimized profit)
                                     -- or "pph" (Maximize PPH); FM.PicksFormula reads any other value as "optimized"
    tableCircPct = 25, -- picks: the most of an item's C/24h one pick may add to the AH (your listings count), in percent
    -- picks: the thresholds of "Exclude already listed items" in use (FRV-389; each the box of its row in the Picks
    -- Filters dialog, FRV-587): an item you list is left out once your auctions of it reach every ticked threshold; one
    -- not ticked is ignored
    tableListedCountOn = true, -- at least this many units (listedCount)
    tableListedValueOn = false, -- worth at least this much (listedValue)
    tableListedShare8On = true, -- at least this share of its C/8h (listedShare8)
    tableListedShare24On = false, -- at least this share of its C/24h (listedShare24)
    tableFirstPct = 2, -- picks: a commodity without sales of yours plans a first batch of at most this share of C/24h, in percent
    tableTimePct = 2, -- craft materials: buying one you can craft may cost this many % more per second of crafting it saves (FRV-69)
    tableMatRefHours = 8, -- craft materials: one bought on the AH costs at least the average cheapest price of others of
                          -- the last 8 hours (FRV-196, FM.MaterialRef; 0 = the latest scan alone)
    tablePicksLock = true, -- "Auto-refresh" off, on every tab that computes (FRV-673): only Refresh computes
                           -- (FM.AutoRefresh; Picks' own "Lock plan after refresh" until 1.58): the key and its values
                           -- stay, so a saved choice keeps its behaviour
    -- what computes by itself while "Auto-refresh" is on (Settings > General > "Auto-refresh triggers", FRV-721;
    -- FM.AUTO_TRIGGERS): all but a login and your auctions, which compute everything again for little (FRV-771: what you
    -- hold only has the plan shown read again; 1.199 to 1.212 without those four, FRV-765; a deep scan alone until 1.198;
    -- FM.MigrateAutoTriggers)
    tableAutoScan = true, tableAutoFeed = true, tableAutoMail = true, tableAutoLogin = false, tableAutoInputs = true,
    tableAutoBuy = true, tableAutoCraft = true, tableAutoAuctions = false, tableAutoStock = true,
    tableAutoRecipes = true,
    -- what computes without a new plan (1.226, FRV-950; until then with Auto-refresh on in any case)
    tableAutoCharacter = true, tableAutoLate = true,
    tablePicksLockManual = true, -- picks: "Keep edits" ("Lock manual plan changes" until 1.58): a new plan keeps the
    -- amounts you set (FRV-188)
    tablePicksHideMinutes = 120, -- picks: "Hide plan for" (Settings > Picks, FRV-627): how long "Hide plan from Picks"
                                 -- keeps an item out of the picks, in minutes (FM.HIDE_PICK_MINUTES)
    tablePicksHideDone = true, -- picks: "Hide completed plans automatically" (Settings > Picks, FRV-626): a completed
                               -- pick leaves at the next new plan
    tableShiftTips = true, -- market table and Auction House pages: tooltips of buttons, tabs, inputs, dropdowns and
                           -- checkboxes only while Shift is held (FRV-155, FRV-186, FRV-937); false = all on plain hover
                           -- (the default from 1.164 to 1.223; a saved one stays)
    tableSellLength = "auto", -- "Selling tab length" (FRV-599): what the Sell tab's Length starts at, "auto" (2 or 8 hours by
                              -- the rule of FM.ListingLength; FM.SellLength), "2", "8" or "24" hours
    tableSellBid = false, -- "Starting bid on the Selling tab" (FRV-810): the post bar has a Bid box for an item sold per auction
    ahKey = "SPACE", -- "Action key at the AH" (FRV-505, ui/ah/ActionKey.lua): a key as the bindings name it, "NONE" = off
    recipeLine = true, -- "Show cost and profit in the profession window" (FRV-499, ui/RecipeLine.lua)
    -- Settings > Tooltips (FRV-546): the marketplace's row tooltips, account-wide (ui/RowTips.lua FM.RowTipView)
    rowTips = true, -- "Enable row tooltips": off, no row tooltip on any tab (a sticky window still opens)
    rowTipSections = {}, -- [tabId][sectionId] = true / false: only the switches you changed; a missing one reads the
                         -- default of ui/RowTips.lua FM.ROW_TIP_TABS
    clicks = {}, -- [action id] = binding ("CTRL-BUTTON1", "NONE"): the clicks you changed (Settings > General >
                 -- Keybinds, FRV-709); a missing one reads its default in core/Clicks.lua FM.CLICK_ACTIONS
    rowTipMaterialNotes = true, -- "Extended Materials tooltip": the grey notes under the material lines
    rowTipResultMore = false, -- "Extended Result tooltip": PPG, craft time, PPH, the max and min. prices in Result per craft
    rowTipHints = true, -- "Click hints" at the bottom of a row tooltip
    rowTipShiftFull = true, -- "Show full tooltip while holding Shift" (FRV-553): Shift held on a row, its full tooltip
    clickFindGear = true, -- "Also apply for gear items" (FRV-711): Open item in Forever Free Market on the Dressing Room's click
    clickSnipeMaterials = true, -- "Add craft materials to sniper instead" (FRV-712): what Add item to sniper adds
    clickSnipeCraftable = true, -- "Only switch to materials if craftable", of the option above
    farmDropTables = true, -- "Use Forever Drop Tables Data" (Settings > Marketplace > Farm, FRV-699): with that AddOn
                           -- installed Farm reads other players' drops and skins of mobs you have not killed often
    stockOtherChars = true, -- "Count my other characters" (Settings > Marketplace, FRV-11): what your other characters
                            -- hold shows in the item and row tooltips ("Also on") and counts in Picks (scan/Characters.lua)
    -- Upgrades tab (FRV-203, FRV-205): the rarities listed (item quality -> checked), the slots (an equipLoc set to false
    -- is not listed: every slot by default)
    upgradeRarities = { [0] = false, [1] = false, [2] = true, [3] = true, [4] = true, [5] = true },
    upgradeSlots = {},
    -- Upgrades: "BIS" (the biggest upgrade of each slot) and "BCS" (the best deal of each slot, the "BiS" of 1.100 to
    -- 1.153), never both checked (FRV-605; settings.upgradeBestPerSlot and "Owned" are gone)
    upgradeBIS = true,
    upgradeBCS = false,
    upgradeOnly = true, -- Upgrades: "Upgrade" (FRV-244): only real upgrades; unchecked also the gear that is none
    upgradeSets = true, -- Upgrades: "Set" (FRV-289): the item set bonuses count, set bundles listed; unchecked Pawn's own
    -- Rarities of Picks, Craft, Flip, Learn and Items (FRV-278, FRV-290): per tab the qualities unchecked
    -- ({ [tab] = { [quality] = false } }); every quality checked by default
    tableRarities = {},
    -- Settings > Tabs (FRV-330): the tabs set to false are hidden ({ [tabId] = false }); every tab shown by default
    tableTabs = {},
    -- "Use Auctionator tabs on the auction house" (FRV-807): Auctionator's tabs in the Auction House window in place of ours
    useAuctionatorTabs = false,
    ahOpensOn = "blizzard", -- "Open the Auction House on" (FRV-809): "blizzard" (its Buy page), "buy", "sell" or "auctions"
    -- Settings > Tabs > Tab buttons (FRV-332): the tab buttons' size and their labels' font, "tiny", "small", "medium"
    -- (today's look), "large" or "giant" (ui/table/Tabs.lua TAB_STRIP.sizes; a font too large for its tab is never drawn)
    tableTabSize = "medium",
    tableTabFont = "medium",
    -- Items (FRV-328): the list it shows, "all" (every item with prices), "watch", "favs" or "ignored"
    tableItemsList = "all",
    -- Learn (FRV-539): the list it shows, "learn" (its recipes) or "levelup" (the route to a skill, ui/LevelUp.lua);
    -- Level up's Target skill (levelUpTarget, nil: the profession's cap) and Vendor only (levelUpVendorOnly) are saved
    -- the same way, nil until set
    tableLearnList = "learn",
    -- Level up's mode (FRV-629), how the route is picked: "profitable", "cheapest", "balanced" or "fastest"
    -- (trade/Leveling.lua FM.LEVEL_MODES)
    levelUpMode = "cheapest",
    -- Favorites and Ignored (FRV-207): the view of each, "market" (Marketplace, their market table) or "gear" (Gear, their
    -- gear with the Upgrades tab's columns), the dropdown left of Refresh
    favoritesView = "market",
    ignoredView = "market",
    -- the Buy tab (FRV-97, ui/Buy.lua), for the account: the list it shows ("plan", "flips", "favs", "watch", "selection"
    -- or "search"), "Only what is left to buy", the search texts of Recent (the newest first, at most 30)
    buyList = "plan",
    buyLeftOnly = true,
    buyHistory = {},
    buyLists = {}, -- the named lists (FRV-500, trade/BuyLists.lua), shown by buyList "list:<id>"
    snipeUniversalPct = 50, -- sniper: the budget, % of your gold when it was last refreshed that all items may spend together
    snipeReopen = true, -- sniper: "Reopen it with the Auction House" (FRV-596, ui/sniper/Frame.lua)
    snipeChat = true, -- sniper: "Chat lines for purchases and plan changes" (FRV-595); errors and stops always print
    snipeConfirmClick = false, -- sniper: confirm purchases with a second wheel step (settings panel; the game may switch it on)
    -- sniper: Settings > Sniper > Purchases (FRV-560; one switch for both, snipeSound, until 1.154): the sound of a new
    -- offer and of a purchase, each with its switch (off), its SOUNDKIT key, its sound channel (FM.SOUND_CHANNELS) and
    -- the seconds between two of the same item (0: no limit)
    snipeOfferSound = false, snipeOfferSoundKit = "MAP_PING", snipeOfferChannel = "SFX", snipeOfferGap = 1,
    snipePurchaseSound = false, snipePurchaseSoundKit = "LOOT_WINDOW_COIN_SOUND", snipePurchaseChannel = "SFX",
    snipePurchaseGap = 1,
    snipeOfferFlash = false, -- "Flash the taskbar icon on an offer" (FRV-599): at each new offer, the sound on or off
    -- sniper: Settings > Sniper > Price thresholds (FRV-558, trade/SnipePrice.lua): what a snipe from the marketplace's
    -- table adds to the table's price, one section per tab the click comes from (FM.SNIPE_THR_SECTIONS), each a % of
    -- the price (PctOn, Pct: one decimal) and / or an amount in copper (AmountOn, Amount), with both checked combined by
    -- Logic ("higher", "lower", "sum": FM.MIN_LOGIC); a section's Global uses the Global section instead, Picks' Dynamic
    -- the highest price that still earns the pick's Profit
    snipeThrGlobalPctOn = true, snipeThrGlobalPct = 1, snipeThrGlobalAmountOn = false, snipeThrGlobalAmount = 0,
    snipeThrGlobalLogic = "higher",
    snipeThrPicksGlobal = false, snipeThrPicksDynamic = true, snipeThrPicksPctOn = false, snipeThrPicksPct = 1,
    snipeThrPicksAmountOn = false, snipeThrPicksAmount = 0, snipeThrPicksLogic = "higher",
    snipeThrCraftGlobal = true, snipeThrCraftPctOn = true, snipeThrCraftPct = 1, snipeThrCraftAmountOn = false,
    snipeThrCraftAmount = 0, snipeThrCraftLogic = "higher",
    snipeThrLearnGlobal = true, snipeThrLearnPctOn = true, snipeThrLearnPct = 1, snipeThrLearnAmountOn = false,
    snipeThrLearnAmount = 0, snipeThrLearnLogic = "higher",
    snipeThrFlipGlobal = true, snipeThrFlipPctOn = true, snipeThrFlipPct = 1, snipeThrFlipAmountOn = false,
    snipeThrFlipAmount = 0, snipeThrFlipLogic = "higher",
    snipeThrItemsGlobal = true, snipeThrItemsPctOn = true, snipeThrItemsPct = 1, snipeThrItemsAmountOn = false,
    snipeThrItemsAmount = 0, snipeThrItemsLogic = "higher",
    snipeAutoRefresh = true, -- sniper: "Automatically refresh budget" from your gold every time the window opens (FRV-94)
    snipeManual = false, -- sniper: "Set budget manually": the budget is snipeManualAmount instead of the % (FRV-94)
    snipeManualAmount = 0, -- sniper: the manual budget, in copper
    snipeRequireUnits = true, -- sniper: "Every sniped item needs max units" (FRV-506): an item without a number buys nothing
    -- sniper: "After adding an item without a plan to the sniper" (FRV-506): "dialog" (the Amount dialog), "focus" (added,
    -- the window opens with its max units focused) or "none" (added without a number, only with snipeRequireUnits off)
    snipeNoPlan = "dialog",
    windowMarket = "standard", -- "Marketplace window priority" (settings panel, FRV-219): "standard" = like the game's
    -- own windows, "vanilla" = above them, "anything" = above everything (ui/Layers.lua); "vanilla" was built in until 1.59
    windowSniper = "standard", -- "Sniper window priority", the same choices; "anything" was built in until 1.59
    -- "Scale" beside each priority (FRV-597), in percent: the marketplace with its other windows, and the sniper window
    scaleMarket = 100,
    scaleSniper = 100,
    dateFormat = "auto", -- General > Display, "Date format" (FRV-600): "auto" (the game's order), "mdy", "dmy" or "ymd"
                         -- (FM.FormatDate)
    perfMode = "day", -- Profit tab: one dot per day, week or month
    perfScope = "all", -- Profit tab until 1.68: the switch "All characters" / "This character" ("char"). Since 1.69 the
    -- character dropdown's choice is perfChar, the logged-in character's own (FRV-231, FM.PerfWho): "*" = all of them,
    -- else a character's key; a "char" saved here stays this character until a choice is made
    perfOwn = true, -- Profit tab: "Ignore non-profit purchases" (FRV-467, FM.PerfIgnoreOwn), the character's own
    perfView = "realized", -- Profit tab: the Realized or the Expected result (FRV-474, FM.PerfView, trade/Expected.lua)
    priceMode = "day" -- price graph: one dot per day, week or month
}

FM.LIMITS = {
    detailHours = 72, -- full per-scan records are kept this long, then folded into daily rollups
    detailMergeMinutes = 30, -- a scan this soon after the one before joins the item's newest record (FRV-436)
    rollupDays = 60, -- daily rollups, then folded into monthly ones (365 days of daily ones: about 75 MB, FRV-76)
    monthlyDays = 365, -- monthly rollups of the price graph's Monthly view
    searchDays = 14,
    searchRecords = 40, -- per item
    diffMaxGapHours = 48, -- scans further apart than this are not diffed
    scansMax = 1500,
    postsMax = 10000, -- posts and invoices about as long as the purchases (a year), for the Profit tab
    eventsMax = 4000,
    invoicesMax = 10000,
    goldMax = 2000,
    gatherMax = 3000, -- the gather log (scan/GatherLog.lua, FRV-524): lines kept ...
    gatherDays = 180, -- ... and for how long
    seedMax = 1000, -- the seed log (scan/SeedLog.lua, FRV-526): lines kept
    replicateCooldown = 15 * 60,
    ladderLevels = 12 -- price levels stored for items with full depth (R.depth, FRV-144)
}

-- Why an item keeps full depth in its records (R.depth, FRV-144): "m" added by hand (/ffm watch until 1.80), "p" posted
-- by you, "s" searched; a stronger reason replaces a weaker one
FM.DEPTH_PRIORITY = { m = 3, p = 2, s = 1 }

-- Minimum remaining seconds for each AH time left band (Short, Medium, Long, VeryLong).
-- Conservative values that hold for both the 2/8/24h Forever durations and retail bands:
-- an auction seen in band 3 cannot expire within the next 8 hours.
FM.BAND_MIN_SECONDS = { [0] = 0, [1] = 1800, [2] = 7200, [3] = 28800 }

-- Format general messages with prefix and optional value
function FM.FormatMessage(msg, value)
    if type(msg) ~= "string" then return "" end
    local prefix = string_format("%s[%s]", COLOR.ORANGE, FM.ADDON_PREFIX)
    if value ~= nil then
        return string_format("%s %s%s %s%s|r", prefix, COLOR.YELLOW, msg, COLOR.ORANGE, tostring(value))
    end
    return string_format("%s %s%s|r", prefix, COLOR.YELLOW, msg)
end

function FM.Print(msg, value)
    print(FM.FormatMessage(msg, value))
end

function FM.PrintError(msg)
    if type(msg) ~= "string" then return end
    print(string_format("%s[%s] %s%s|r", COLOR.ORANGE, FM.ADDON_PREFIX, COLOR.RED, msg))
end

-- Read the AddOn version from the .toc file
function FM.GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end

-- Whether the Battle.net feed's data AddOn is installed (FM.FEED_ADDON, named and loaded by scan/Feed.lua): the
-- maintainer's own program writes it, so a player who installs from CurseForge has none (FRV-432). The texts that name
-- the feed ask it when they are built; the client reads the AddOn list once at its start, so the answer holds for the
-- session
function FM.FeedInstalled()
    local addons = C_AddOns
    if type(FM.FEED_ADDON) ~= "string" or type(addons) ~= "table" or type(addons.DoesAddOnExist) ~= "function" then
        return false
    end
    return addons.DoesAddOnExist(FM.FEED_ADDON) == true
end

-- A text that names the feed, or the same text without it when the feed's AddOn is not installed (FRV-432)
function FM.IfFeed(withFeed, withoutFeed)
    if FM.FeedInstalled() then return withFeed end
    return withoutFeed
end

function FM.Now()
    return time()
end

-- 12.x engine can hand out "secret" values; never store or compare those
local issecretvalue = issecretvalue
function FM.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

-- 12345 copper -> "1g 23s 45c" with coin colored letters
function FM.FormatMoney(copper)
    if type(copper) ~= "number" then return "?" end
    copper = math_floor(copper + 0.5)
    local negative = copper < 0
    if negative then copper = -copper end
    local gold = math_floor(copper / 10000)
    local silver = math_floor((copper % 10000) / 100)
    local rest = copper % 100
    local g, s, c = "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r"
    local text
    if gold > 0 then
        text = string_format("%d%s %d%s %d%s", gold, g, silver, s, rest, c)
    elseif silver > 0 then
        text = string_format("%d%s %d%s", silver, s, rest, c)
    else
        text = string_format("%d%s", rest, c)
    end
    return negative and ("-" .. text) or text
end

-- "3h", "45m", "2d" style age
function FM.FormatAge(seconds)
    if type(seconds) ~= "number" or seconds < 0 then return "?" end
    if seconds < 3600 then
        return string_format("%dm", math_floor(seconds / 60))
    elseif seconds < 86400 * 2 then
        return string_format("%dh", math_floor(seconds / 3600))
    end
    return string_format("%dd", math_floor(seconds / 86400))
end

-- Every date the addon shows goes through here (FRV-600): "12/17/2026", short without the year, "12/17". The order is
-- Settings > General > Date format; Automatic is the game's own: day first where the client sets LOCALE_enGB, else month
-- first (Blizzard's FormatShortDate, Blizzard_SharedXML/TimeUtil.lua). A time of day is the caller's
local DATE_FORMATS = {
    mdy = { "%m/%d/%Y", "%m/%d" },
    dmy = { "%d.%m.%Y", "%d.%m." },
    ymd = { "%Y-%m-%d", "%m-%d" },
    autoEU = { "%d/%m/%Y", "%d/%m" },
}
function FM.FormatDate(t, short)
    local f = DATE_FORMATS[FM.GetSettings().dateFormat] or (LOCALE_enGB and DATE_FORMATS.autoEU) or DATE_FORMATS.mdy
    return date(f[short and 2 or 1], t)
end

-- Thousands separator for counts
function FM.FormatCount(n)
    local s = tostring(math_floor(n or 0))
    local formatted, k = s, 1
    while k > 0 do
        formatted, k = formatted:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
    end
    return formatted
end

-- The number inputs of the settings panel (FRV-86) and their whole number ranges (a third value: the decimals kept,
-- rounded): the minimum profit per item of Craft and Flip (FRV-559) as a % (3 digits) and in copper (to 999g 99s 99c),
-- the shares of C/24h in percent (the first batch within the bounds of its old dropdown, 1 to 10)
FM.SETTING_RANGE = {
    tableMinCraftPct = { 0, 999 },
    tableMinCraftAmount = { 0, 999 * 10000 + 9999 },
    tableMinFlipPct = { 0, 999 },
    tableMinFlipAmount = { 0, 999 * 10000 + 9999 },
    tableCircPct = { 1, 100 },
    tableFirstPct = { 1, 10 },
    tableTimePct = { 0, 20 }, -- 0 = always the cheaper route
    tableMatRefHours = { 0, 24 }, -- 0 = no reference price, the latest scan alone (FRV-196)
    snipeManualAmount = { 0, 9999999 * 10000 + 9999 }, -- the sniper's manual budget (its gold box takes 7 digits, FRV-94)
    -- the Picks budget row (FRV-95): the % (its box takes 3 digits; at most 100 counts without "Allow picks budget over
    -- current gold", FM.PicksPctMax, 90 until 1.75) and the amount set by hand (the sniper's boxes, its gold box narrowed to 4 digits,
    -- 9999g, since FRV-221; 6 digits until 1.58: a larger saved amount is clamped to the new limit at load)
    tableInvestPct = { 1, 999 },
    tableInvestAmount = { 0, 9999 * 10000 + 9999 },
    -- the Picks row's Profit (FRV-126): the % of a unit's cost (3 digits) and the amount of a whole pick (FRV-635; 999g
    -- 99s 99c, as the table's minimum profit per item)
    tableProfitPct = { 0, 999 },
    tableProfitAmount = { 0, 999 * 10000 + 9999 },
    -- the Watchlist section (FRV-145): a new watch's min. units and change, the quiet time of every watch (0: none)
    watchMinUnits = { 1, 999 },
    watchChangePct = { 1, 999 },
    watchQuietMin = { 0, 999 },
    -- the sniper's sounds (FRV-560): the seconds between two sounds of the same item (0: no limit)
    snipeOfferGap = { 0, 60 },
    snipePurchaseGap = { 0, 60 },
    -- the windows' scale in percent (FRV-597, ui/Layers.lua)
    scaleMarket = { 70, 130 },
    scaleSniper = { 70, 130 },
    -- the sniper's price thresholds (FRV-558): a % with one decimal (0.1 to 999) and an amount (to 999g 99s 99c) per
    -- section
    snipeThrGlobalPct = { 0.1, 999, 1 }, snipeThrGlobalAmount = { 0, 999 * 10000 + 9999 },
    snipeThrPicksPct = { 0.1, 999, 1 }, snipeThrPicksAmount = { 0, 999 * 10000 + 9999 },
    snipeThrCraftPct = { 0.1, 999, 1 }, snipeThrCraftAmount = { 0, 999 * 10000 + 9999 },
    snipeThrLearnPct = { 0.1, 999, 1 }, snipeThrLearnAmount = { 0, 999 * 10000 + 9999 },
    snipeThrFlipPct = { 0.1, 999, 1 }, snipeThrFlipAmount = { 0, 999 * 10000 + 9999 },
    snipeThrItemsPct = { 0.1, 999, 1 }, snipeThrItemsAmount = { 0, 999 * 10000 + 9999 },
}

-- How the % and the amount of a pair of settings combine with both checked (FRV-558, FRV-559; FM.PicksMinUnit):
-- "higher" the higher value, "lower" the lower one, "sum" both added
FM.MIN_LOGIC = { higher = true, lower = true, sum = true }
-- The sound channels a sound of the sniper plays on (FRV-560): PlaySound's uiSoundSubType, in the dropdown's order;
-- "SFX" (Sound Effects) is the default and the one Blizzard's own Lua passes
FM.SOUND_CHANNELS = {
    { value = "SFX", text = "Sound Effects" },
    { value = "Music", text = "Music" },
    { value = "Ambience", text = "Ambience" },
    { value = "Dialog", text = "Dialog" },
    { value = "Master", text = "Master" },
}
local CHANNEL_SET = {}
for _, c in ipairs(FM.SOUND_CHANNELS) do CHANNEL_SET[c.value] = true end
-- The sections of Settings > Sniper > Price thresholds (FRV-558) in their order: id (the keys' snipeThr<id>...),
-- global (it has "Use global threshold settings"), dynamic (it has "Use dynamic snipe thresholds": Picks)
FM.SNIPE_THR_SECTIONS = {
    { id = "Global" },
    { id = "Picks", global = true, dynamic = true },
    { id = "Craft", global = true },
    { id = "Learn", global = true },
    { id = "Flip", global = true },
    { id = "Items", global = true },
}
-- The settings with a fixed set of choices (FRV-558 to FRV-560, FRV-599, FRV-600, FRV-629): a saved value that is none of them gets the
-- default
FM.SETTING_CHOICES = {
    levelUpMode = { profitable = true, cheapest = true, balanced = true, fastest = true },
    tableMinCraftLogic = FM.MIN_LOGIC, tableMinFlipLogic = FM.MIN_LOGIC,
    snipeOfferChannel = CHANNEL_SET, snipePurchaseChannel = CHANNEL_SET,
    tableSellLength = { auto = true, ["2"] = true, ["8"] = true, ["24"] = true },
    dateFormat = { auto = true, mdy = true, dmy = true, ymd = true },
    ahOpensOn = { blizzard = true, buy = true, sell = true, auctions = true },
}
for _, section in ipairs(FM.SNIPE_THR_SECTIONS) do FM.SETTING_CHOICES["snipeThr" .. section.id .. "Logic"] = FM.MIN_LOGIC end

-- A % and / or amount pair of settings (prefix .. "PctOn", "Pct", "AmountOn", "Amount", "Logic"; FRV-558, FRV-559) as
-- a rule of FM.PicksMinUnit: { pct, amount, logic }, the % and the amount only where checked, the logic only with
-- both; neither checked: {} (no minimum, nothing added)
function FM.SettingRule(s, prefix)
    local rule = {}
    if s[prefix .. "PctOn"] == true then
        rule.pct = tonumber(s[prefix .. "Pct"]) or tonumber(FM.DEFAULTS[prefix .. "Pct"]) or 0
    end
    if s[prefix .. "AmountOn"] == true then rule.amount = tonumber(s[prefix .. "Amount"]) or 0 end
    if rule.pct and rule.amount then
        local logic = s[prefix .. "Logic"]
        rule.logic = FM.MIN_LOGIC[logic] and logic or "higher"
    end
    return rule
end

-- Whether a control of such a pair is live on the settings page (not greyed): the % box ("pct") while its checkbox is
-- checked, the money boxes ("amount") while theirs is, the dropdown ("logic") while both are; the checkboxes
-- ("pctOn", "amountOn") always. A greyed control keeps its value
function FM.SettingPairLive(s, prefix, control)
    if control == "pct" then return s[prefix .. "PctOn"] == true end
    if control == "amount" then return s[prefix .. "AmountOn"] == true end
    if control == "logic" then return s[prefix .. "PctOn"] == true and s[prefix .. "AmountOn"] == true end
    return true
end

-- The two checkboxes of the Picks row's Invest and Profit (FRV-126): the % and the amount; with both checked, the
-- logic setting combines them. At least one box of a pair is always checked
FM.PICK_PAIRS = {
    invest = { pct = "tableInvestPctOn", manual = "tableInvestManual", logic = "tableInvestLogic" },
    profit = { pct = "tableProfitPctOn", manual = "tableProfitManual", logic = "tableProfitLogic" },
}
FM.PICK_LOGIC = { either = true, both = true }
-- The choices of the two window priority settings (FRV-219, ui/Layers.lua), each with its height
FM.WINDOW_PRIORITY = { standard = 1, vanilla = 2, anything = 3 }

-- A click on one box of a pair ("pct" or "manual"): it checks or unchecks that box, but the last checked box of the
-- pair stays checked (the click is refused). Returns true when the setting changed
function FM.PicksToggle(s, pairId, side)
    local pair = FM.PICK_PAIRS[pairId]
    if not pair then return false end
    local key, other = pair[side], pair[side == "pct" and "manual" or "pct"]
    if not key then return false end
    if s[key] == true then
        if s[other] ~= true then return false end -- the last checked box stays checked
        s[key] = false
    else
        s[key] = true
    end
    return true
end

-- Such a setting's value: a whole number (or one with its range's decimals, rounded), clamped to its range; nil when
-- it is no number at all
function FM.SettingClamp(key, value)
    local range = FM.SETTING_RANGE[key]
    local n = tonumber(value)
    if not range or not n or n ~= n then return nil end
    if range[3] then
        local scale = 10 ^ range[3]
        n = math_floor(n * scale + 0.5) / scale
    else
        n = math_floor(n)
    end
    if n < range[1] then n = range[1] end
    if n > range[2] then n = range[2] end
    return n
end

-- Settings of removed features: a tooltip line and the reload offer after the AH that fed price analysis outside the
-- game (FRV-85), the chat alerts for undercuts and buy prices (FRV-87), the Upgrades tab's "BiS" and "Owned" (1.154,
-- FRV-605: BIS and BCS have keys of their own, so everyone starts on their defaults); retired without migration in
-- 1.155: the one minimum profit of Craft and Flip (FRV-559) and the sniper's one sound switch (FRV-560); in 1.164 the
-- Continent and Zone of Picks and Flip (FRV-622: both always show every vendor); in 1.198 the Ctrl+Alt+click on an item
-- (FRV-711, FM.MigrateItemClick)
local REMOVED_SETTINGS = { "adviceLine", "reloadPopup", "alerts", "upgradeBestPerSlot", "upgradeOwned", "tableMinProfit",
    "snipeSound", "tablePlace", "databaseClick" }

-- The saved format's version (ForeverMarketDB.version, FRV-437): raised whenever a build changes the saved format in a
-- way an older build must not touch. A build that loads a higher version than its own (a player who went back to an
-- older release: CurseForge offers every file) runs no one-time repair, migration or cleanup of old data
-- (FM.SavedDataNewer: the conversions of FM.InitializeSavedData, the stray buckets' fold, the key migration and the
-- repairs of FM.R), keeps the higher version and says so once per session; it still fills in and checks the settings
-- it reads, and a realm bucket it makes itself (no keyVersion yet: a new realm or faction, /ffm wipe confirm) gets its
-- marks as on any data. Each repair's own mark is compared with >= too, so data a newer build repaired is left alone.
-- Until 1.118 the version was set to 1 and never read
FM.DB_VERSION = 1

-- Whether the saved data comes from a newer build than this one (ForeverMarketDB.version above FM.DB_VERSION)
function FM.SavedDataNewer()
    return FM.dataNewer == true
end

local NEWER_DATA = "Failed to check the saved data: it was saved by a newer version of Forever Free Market. Update the "
    .. "AddOn; until then nothing is repaired or converted."

-- Create or load the saved variables root and fill in missing settings
function FM.InitializeSavedData()
    -- whether the account had saved data before this load: the tour offers itself to a new install only (FRV-159)
    local existed = type(ForeverMarketDB) == "table"
    if not existed then
        ForeverMarketDB = {}
    end
    local db = ForeverMarketDB
    -- a version that is not a number reads as none: this build's is set
    FM.dataNewer = type(db.version) == "number" and db.version > FM.DB_VERSION
    if not FM.dataNewer then
        db.version = FM.DB_VERSION
    elseif not FM.newerDataSaid then
        -- once per session, after the login lines
        FM.newerDataSaid = true
        if C_Timer and C_Timer.After then
            C_Timer.After(5, function() FM.PrintError(NEWER_DATA) end)
        else
            FM.PrintError(NEWER_DATA)
        end
    end
    local convert = not FM.dataNewer -- the one-time conversions of old data below run only on data of this build or older
    if type(db.settings) ~= "table" then db.settings = {} end
    -- the Invest pair became two checkboxes (FRV-126): a choice saved before stays, the % or the amount alone
    if convert and db.settings.tableInvestPctOn == nil and db.settings.tableInvestManual ~= nil then
        db.settings.tableInvestPctOn = db.settings.tableInvestManual ~= true
    end
    -- the triggers' defaults of 1.213 (FRV-771): before the defaults fill what is missing
    if convert then FM.MigrateAutoTriggers(db) end
    for key, value in pairs(FM.DEFAULTS) do
        -- a setting of the wrong kind (a table default saved as something else) gets the default too
        if db.settings[key] == nil or (type(value) == "table" and type(db.settings[key]) ~= "table") then
            -- a table default is copied: the saved table must never be the default itself
            if type(value) == "table" then
                local copy = {}
                for k, v in pairs(value) do copy[k] = v end
                value = copy
            end
            db.settings[key] = value
        end
    end
    if convert then
        -- the Materials tab is gone (1.18): a table saved on it opens on the default tab, its saved sort goes
        if db.settings.tableTab == "mats" then db.settings.tableTab = nil end
        if type(db.settings.tableSort) == "table" then db.settings.tableSort.mats = nil end
        -- 1.89: the Vendor tab's rows are Flip's (FRV-327), Favorites, Watchlist and Ignored are lists of Items
        -- (FRV-328): a table saved on one of them opens there (each list keeps its saved sort, tableSort.favs / .watch
        -- / .ignored); the Vendor tab's sort goes, Flip has its own
        local savedTab = db.settings.tableTab
        if savedTab == "vendor" then
            db.settings.tableTab = "flips"
        elseif savedTab == "favs" or savedTab == "watch" or savedTab == "ignored" then
            db.settings.tableTab, db.settings.tableItemsList = "database", savedTab
        end
        if type(db.settings.tableSort) == "table" then db.settings.tableSort.vendor = nil end
        -- the global filters go (FRV-277): every table of settings takes their values first, once
        FM.DropGlobalFilters(db)
    end
    -- the filter sets of the tabs, filled in (made from the options of before 1.29 where there are none yet)
    FM.MigrateFilters(db.settings)
    if convert then
        -- the four thresholds of "Exclude already listed items" (FRV-389): once, after the sets are in place
        FM.MigrateListedThresholds(db)
        FM.MigrateItemClick(db)
        for _, key in ipairs(REMOVED_SETTINGS) do db.settings[key] = nil end
    end
    -- the dropdowns became inputs (1.32, FRV-86): a saved step stays, the old "Any" minimum profit (nothing saved)
    -- got the default 1c above, a broken value gets the default
    for key in pairs(FM.SETTING_RANGE) do
        db.settings[key] = FM.SettingClamp(key, db.settings[key]) or FM.DEFAULTS[key]
    end
    -- the settings with fixed choices (FRV-558 to FRV-560): one of them, else the default
    for key, choices in pairs(FM.SETTING_CHOICES) do
        if not choices[db.settings[key]] then db.settings[key] = FM.DEFAULTS[key] end
    end
    -- the Picks pairs (FRV-126): booleans, one box at least checked (the %), a logic of the two choices
    for _, pair in pairs(FM.PICK_PAIRS) do
        local s = db.settings
        s[pair.pct], s[pair.manual] = s[pair.pct] == true, s[pair.manual] == true
        if not s[pair.pct] and not s[pair.manual] then s[pair.pct] = true end
        if not FM.PICK_LOGIC[s[pair.logic]] then s[pair.logic] = FM.DEFAULTS[pair.logic] end
    end
    -- the window priorities (FRV-219): one of the three choices
    for _, key in ipairs({ "windowMarket", "windowSniper" }) do
        if not FM.WINDOW_PRIORITY[db.settings[key]] then db.settings[key] = FM.DEFAULTS[key] end
    end
    if type(db.realms) ~= "table" then db.realms = {} end
    -- the bag and bank counts of the items with full depth (R.inv) were written only for reading outside the game (FRV-85)
    for _, r in pairs(convert and db.realms or {}) do
        if type(r) == "table" then r.inv = nil end
    end
    -- the items with full depth were R.watch until 1.80 (FRV-144: "watch" is the price watch's word now): every bucket,
    -- before FM.R folds stray ones, gets its entries under R.depth, the stronger reason per item where it has both, and
    -- R.watch goes. The old table is its own mark: a bucket without it is left alone, so a second load changes nothing,
    -- and entries an older build writes there again later join R.depth at the next load
    for _, r in pairs(convert and db.realms or {}) do
        if type(r) == "table" and r.watch ~= nil then
            if type(r.watch) == "table" then
                if type(r.depth) ~= "table" then r.depth = {} end
                for key, flag in pairs(r.watch) do
                    local current = r.depth[key]
                    if current == nil or (FM.DEPTH_PRIORITY[flag] or 0) > (FM.DEPTH_PRIORITY[current] or 0) then
                        r.depth[key] = flag
                    end
                end
            end
            r.watch = nil
        end
    end
    -- the tour's state at the root of the saved data (core/Tour.lua, FRV-159): made once, mended where broken
    if FM.TourInit then FM.TourInit(db, existed) end
    -- the gear's required levels and rarities (core/Store.lua, FRV-571): of this client build and of stored items only
    if FM.GearInfoInit then FM.GearInfoInit(db) end
    FM.db = db
end

---------------------------------------------------------------- settings per character (FRV-228), their scope (FRV-254)
-- The settings that decide what a character's plan and rows show (FM.CHAR_SETTINGS) have a scope each
-- character picks on the settings page ("Settings scope"): "All characters" (the default) reads and writes the
-- account's values, shared by every character on it; "This character" its own. Everything else stays one value for
-- the account (windows and their places, tooltips, the open tab, sort orders, Favorites, Ignored, the sniper but its
-- sounds and price thresholds (FRV-558, FRV-560), the scans, Enable marketplace / sniper).
--   * R.settings[char] = { [key] = value }: a character's own values, in the realm and faction bucket, by the
--     character's key (FM.PlayerName); R.settingsScope[char] = { s = "all" | "char", m = SCOPE_RULE } its scope (m: the
--     rule that chose it for a character of before 1.75, nil when you chose it). The account's values are in
--     ForeverMarketDB.settings
--   * the first switch to This character copies the account's values as they are then into its own table; a switch
--     back to All characters keeps that table, so the next switch to This character brings its values back
--   * a character of 1.68 to 1.74 (FRV-228: every character had its own values) gets a scope at its first login with
--     this version: This character when its own values differ from the account's (so nothing it shows changes), else
--     All characters and its table goes (it held the account's values: nothing is lost, and a first switch copies
--     the account's values as they are then). A character with no table starts on All characters
--   * on This character a key its table does not hold (one added by a later version, a broken value dropped at load)
--     takes the account's value at its first read (the default when the account has none), copied into the character's
--     table, so neither a later change on All characters reaches it nor the account's table is changed in place. Where
--     nothing is a choice (FM.CHAR_NIL) a character's nothing stays nothing
--   * FM.GetSettings() is the one way in and out, for every key: it returns a view that reads and writes a key of
--     FM.CHAR_SETTINGS in the table of the character's scope, one of FM.CHAR_FILTERS in the character's filters and every
--     other key in the account's. No file reads
--     ForeverMarketDB.settings itself (tests/foreverfreemarket/charsettings_test.lua checks that)
--   * until the character's key is known (its GUID and the realm, from PLAYER_LOGIN on) the account's values are read,
--     and a key set in that time is kept for the session and goes where the scope says once the key is found (review
--     round 1 of PR 94). Two characters nobody can tell apart (the same first name without a surname) share one key
--     and so one scope and one table, like their other records
-- The tabs' filters (FM.CHAR_FILTERS) have no scope: they are always the character's own (FRV-674), see below
FM.CHAR_SETTINGS = {
    -- the Picks row
    tableInvestPicks = true, tableInvestPct = true, tableInvestPctOn = true, tableInvestManual = true, tableInvestAmount = true,
    tableProfitPct = true, tableProfitPctOn = true, tableProfitAmount = true, tableProfitManual = true,
    tablePicksLock = true,
    -- Settings > General: what computes by itself while it is on (FRV-721)
    tableAutoScan = true, tableAutoFeed = true, tableAutoMail = true, tableAutoLogin = true, tableAutoInputs = true,
    tableAutoBuy = true, tableAutoCraft = true, tableAutoAuctions = true, tableAutoStock = true, tableAutoRecipes = true,
    tableAutoCharacter = true, tableAutoLate = true,
    -- Settings > Picks: how long a hidden pick stays away, completed picks that leave by themselves (FRV-626, FRV-627)
    tablePicksHideMinutes = true, tablePicksHideDone = true,
    -- the Picks formula, the Picks tab's dropdown (FRV-368, FRV-369)
    tablePicksFormula = true,
    -- Settings > Tabs: which tabs the marketplace shows (FRV-330), their buttons' size and font (FRV-332)
    tableTabs = true, tableTabSize = true, tableTabFont = true, useAuctionatorTabs = true,
    -- the Profit tab's Realized / Expected switch (FRV-474)
    perfView = true,
    -- the settings panel's inputs of the plan and of the tabs' rows
    tableNoOutliers = true, tablePicksOverGold = true, tablePicksDynamic = true, tableInvestLogic = true,
    tableProfitLogic = true,
    tableCircPct = true, tableFirstPct = true, tableTimePct = true, tableMatRefHours = true,
    -- the minimum profit of Craft and Flip (FRV-559)
    tableMinCraftPctOn = true, tableMinCraftPct = true, tableMinCraftAmountOn = true, tableMinCraftAmount = true,
    tableMinCraftLogic = true,
    tableMinFlipPctOn = true, tableMinFlipPct = true, tableMinFlipAmountOn = true, tableMinFlipAmount = true,
    tableMinFlipLogic = true,
    -- "Count my other characters" (FRV-11): their stock in the tooltips and Picks
    stockOtherChars = true,
    -- the sniper's sounds (FRV-560) and the taskbar flash of an offer (FRV-599)
    snipeOfferSound = true, snipeOfferSoundKit = true, snipeOfferChannel = true, snipeOfferGap = true, snipeOfferFlash = true,
    snipePurchaseSound = true, snipePurchaseSoundKit = true, snipePurchaseChannel = true, snipePurchaseGap = true,
}
-- and the sniper's price thresholds (FRV-558), every key of every section
for _, section in ipairs(FM.SNIPE_THR_SECTIONS) do
    for _, field in ipairs({ "Global", "Dynamic", "PctOn", "Pct", "AmountOn", "Amount", "Logic" }) do
        local key = "snipeThr" .. section.id .. field
        if FM.DEFAULTS[key] ~= nil then FM.CHAR_SETTINGS[key] = true end
    end
end

-- The filters of the tabs (FRV-674): always the character's own, whatever its Settings scope, so an alt can list only
-- skill-ups while the main lists everything.
--   * R.charFilters[char] = { m = FILTERS_COPIED, v = { [key] = value } }, in the realm and faction bucket by the
--     character's key. Made once, at the character's first login with this version, as a copy of the values it used until
--     then: its own table's (R.settings) on This character, else the account's. m marks that copy (a build that changes
--     how it is made raises it); from then on neither a change on another character nor a switch of the scope reaches it
--   * the values it was copied from stay where they are, read by nothing here any more: a new character starts from the
--     account's
--   * a key its table lacks (one a later version adds, a broken value dropped at load) takes the account's value at its
--     first read, as on This character
FM.CHAR_FILTERS = {
    -- the filters dialogs and the filter rows: each tab's own set (FM.FILTER_SETS)
    tableFilters = true,
    -- the thresholds of "Exclude already listed items" in use, the boxes of the Picks Filters dialog (FRV-389, FRV-587)
    tableListedCountOn = true, tableListedValueOn = true, tableListedShare8On = true, tableListedShare24On = true,
    -- and its Keep edits (FRV-188, FRV-621)
    tablePicksLockManual = true,
    -- the profession and the character dropdown (FRV-622), the Rarities of Picks, Craft, Flip, Learn and Items (FRV-278)
    tableProf = true, tableChar = true, tableRarities = true,
    -- Learn's Level up (FRV-539): its Target skill, Vendor only and mode (FRV-629)
    levelUpTarget = true, levelUpVendorOnly = true, levelUpMode = true,
    -- the Upgrades tab's rarities, slots, "Upgrade" (FRV-244), "BIS", "BCS" (FRV-605) and "Set" (FRV-289; its Level
    -- range and scale are the character's already, R.charInfo)
    upgradeRarities = true, upgradeSlots = true, upgradeBIS = true, upgradeBCS = true, upgradeOnly = true,
    upgradeSets = true,
    -- the Profit tab's character dropdown (FRV-231) and its "Ignore non-profit purchases" (FRV-467)
    perfChar = true, perfOwn = true,
}
local FILTERS_COPIED = 1

-- The keys of a character's settings and filters where nil is a value it chose (or its own state): the profession
-- dropdown's "all", the Profit tab's character before a choice (FM.PerfWho), the character dropdown's logged-in character
-- (FRV-622, FM.TableChar), Level up's Target skill at the cap and Vendor only off (FRV-539). In a character's own table
-- such a key never reads the account's value (review round 4 of PR 108: the account's is written by All characters since
-- 1.75)
FM.CHAR_NIL = { tableProf = true, perfChar = true, tableChar = true, levelUpTarget = true, levelUpVendorOnly = true }

-- The two scopes (FRV-254) and the version of the rule that chose one for a character of before 1.75: a later
-- change of that rule raises it, so a character the earlier rule placed is looked at again
FM.SCOPES = { all = true, char = true }
local SCOPE_RULE = 1

local function CopyValue(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = CopyValue(v) end
    return copy
end

-- Two saved values the same: tables key by key, an empty table the same as none (nothing chosen either way)
local function SameValue(a, b)
    if type(a) == "table" and next(a) == nil then a = nil end
    if type(b) == "table" and next(b) == nil then b = nil end
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not SameValue(v, b[k]) then return false end
    end
    for k, v in pairs(b) do
        if a[k] == nil and not SameValue(nil, v) then return false end
    end
    return true
end

local FillFilterSet -- below (the filters section)

-- A character's saved settings or filters as the rest of the code expects them, like the account's at load: numbers
-- within their ranges, the Picks pairs as booleans with one box checked, a logic of the two choices, tables as tables with
-- every filter set filled in. A value of the wrong kind goes: the account-wide one, or the default, is read then
local function NormalizeCharSettings(own)
    local function Own(key) return own[key] ~= nil and (FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key]) end
    for key in pairs(FM.SETTING_RANGE) do
        if Own(key) then own[key] = FM.SettingClamp(key, own[key]) end
    end
    -- the settings with fixed choices (FRV-558 to FRV-560), a sound's SOUNDKIT key a string
    for key, choices in pairs(FM.SETTING_CHOICES) do
        if Own(key) and not choices[own[key]] then own[key] = nil end
    end
    for _, key in ipairs({ "snipeOfferSoundKit", "snipePurchaseSoundKit" }) do
        if own[key] ~= nil and type(own[key]) ~= "string" then own[key] = nil end
    end
    -- the retired settings a character's table may still hold (REMOVED_SETTINGS; not on a newer build's data)
    if not FM.SavedDataNewer() then
        for _, key in ipairs(REMOVED_SETTINGS) do own[key] = nil end
    end
    for _, pair in pairs(FM.PICK_PAIRS) do
        if own[pair.pct] ~= nil or own[pair.manual] ~= nil then
            own[pair.pct], own[pair.manual] = own[pair.pct] == true, own[pair.manual] == true
            if not own[pair.pct] and not own[pair.manual] then own[pair.pct] = true end
        end
        if own[pair.logic] ~= nil and not FM.PICK_LOGIC[own[pair.logic]] then own[pair.logic] = nil end
    end
    for _, key in ipairs({ "tableFilters", "tableRarities", "tableTabs", "upgradeRarities", "upgradeSlots" }) do
        if own[key] ~= nil and type(own[key]) ~= "table" then own[key] = nil end
    end
    if own.tableFilters then
        for _, name in ipairs(FM.FILTER_SETS) do own.tableFilters[name] = FillFilterSet(own.tableFilters[name]) end
    end
    for key, default in pairs(FM.DEFAULTS) do
        if type(default) == "boolean" and Own(key) and type(own[key]) ~= "boolean" then own[key] = nil end
    end
end

-- Whether a character's own values (normalized) show anything else than the account's: a key it holds that differs,
-- or a key where its nothing is a choice (FM.CHAR_NIL) that the account holds
local function DiffersFromAccount(own)
    for key in pairs(FM.CHAR_SETTINGS) do
        if own[key] ~= nil or FM.CHAR_NIL[key] then
            if not SameValue(own[key], FM.db.settings[key]) then return true end
        end
    end
    return false
end

-- What the view holds while the character's key is not found yet: the keys set in that time (earlyWrites, NONE
-- for a key set to nil), moved where the scope says once the key is found, and the copies of the account's tables it
-- handed out (earlyReads: a caller may change such a table in place, which must never reach the account's before the
-- scope is known)
local NONE = {}
local earlyWrites, earlyReads = {}, {}

-- The logged-in character's key once known: FM.PlayerName is the character's key for good once its GUID can be read
-- and the realm is known. Found once, it stays for the session. Never before PLAYER_LOGIN (loggedIn): the realm and
-- faction are known from then on and FM.R() creates the bucket then (ForeverFreeMarket.lua); a setting read while the
-- AddOn loads (the settings panel's first refresh) must not ask for the bucket earlier (review round 3 of PR 94)
local charKey, charScope
local loggedIn = false

-- The bucket's tables of the characters' own values and their scopes (FM.R() each time: /ffm wipe confirm makes a new
-- bucket that keeps both)
local function OwnTables()
    local r = FM.R()
    if type(r.settings) ~= "table" then r.settings = {} end
    if type(r.settingsScope) ~= "table" then r.settingsScope = {} end
    return r.settings, r.settingsScope
end

-- A character's own table made from the account's values as they are now (a table handed out before the key was
-- known is that copy)
local function CopyOfAccount()
    local own = {}
    for name in pairs(FM.CHAR_SETTINGS) do
        local value = FM.db.settings[name]
        if value ~= nil then own[name] = earlyReads[name] or CopyValue(value) end
    end
    NormalizeCharSettings(own)
    return own
end

-- The character's filters for the session's first look (FRV-674): its saved ones, else the copy of the values it used
-- until now. A character of 1.68 to 1.74 has a table of its own and no scope yet: that table was in use, and is read
-- before ScopeOf may drop it. A table read before the key was known and changed in place is part of the copy of the
-- account's values
local function SettleFilters(key)
    local r = FM.R()
    if type(r.charFilters) ~= "table" then r.charFilters = {} end
    local entry = r.charFilters[key]
    if type(entry) == "table" and type(entry.v) == "table" and type(entry.m) == "number" and entry.m >= FILTERS_COPIED then
        NormalizeCharSettings(entry.v)
        return entry.v
    end
    local owns, scopes = OwnTables()
    local own = type(owns[key]) == "table" and owns[key] or nil
    if own and type(scopes[key]) == "table" and scopes[key].s == "all" then own = nil end
    local values = {}
    for name in pairs(FM.CHAR_FILTERS) do
        if own and (own[name] ~= nil or FM.CHAR_NIL[name]) then
            values[name] = CopyValue(own[name])
        elseif FM.db.settings[name] ~= nil then
            values[name] = not own and earlyReads[name] or CopyValue(FM.db.settings[name])
        end
    end
    NormalizeCharSettings(values)
    r.charFilters[key] = { m = FILTERS_COPIED, v = values }
    return values
end

-- The logged-in character's filters, made again from the values in use if they went missing (never in practice)
local function Filters()
    local all = FM.R().charFilters
    local entry = type(all) == "table" and all[charKey]
    return type(entry) == "table" and type(entry.v) == "table" and entry.v or SettleFilters(charKey)
end

-- The character's scope for the session's first look: its saved one, else the rule for a character of before 1.75
-- (its own values differ from the account's: This character, else All characters and its table goes), else All
-- characters. A scope of an older rule (m below SCOPE_RULE) is looked at again
local function ScopeOf(key)
    local owns, scopes = OwnTables()
    local entry = scopes[key]
    local own = type(owns[key]) == "table" and owns[key] or nil
    if own then NormalizeCharSettings(own) end
    local chosen = type(entry) == "table" and FM.SCOPES[entry.s] and (entry.m == nil or entry.m >= SCOPE_RULE)
    if chosen then return entry.s end
    if own and DiffersFromAccount(own) then
        scopes[key] = { s = "char", m = SCOPE_RULE }
        return "char"
    end
    if own then owns[key] = nil end
    scopes[key] = { s = "all", m = own and SCOPE_RULE or nil }
    return "all"
end

-- The logged-in character's key, nil until it is known; at the session's first look its scope is settled and what was
-- set before the key was known goes where the scope says
local function CharKey()
    if charKey then return charKey end
    if not loggedIn then return nil end
    local guid = FM.db and FM.PlayerGUID and FM.PlayerGUID()
    if not guid then return nil end
    local r = FM.InHouse(nil, FM.R) -- (also asked for by code at a neutral house, core/House.lua)
    if not r or FM.realm ~= r then return nil end
    local key = FM.PlayerName()
    if type(key) ~= "string" or key == "" then return nil end
    local filters = SettleFilters(key) -- first: ScopeOf may drop the table they are copied from
    local scope = ScopeOf(key)
    local owns = OwnTables()
    local target
    if scope == "char" then
        if type(owns[key]) ~= "table" then owns[key] = CopyOfAccount() end
        target = owns[key]
    else
        target = FM.db.settings
        -- a table read before the key was known and changed in place is the account's now
        for name, copy in pairs(earlyReads) do
            if not FM.CHAR_FILTERS[name] then target[name] = copy end
        end
    end
    for name, value in pairs(earlyWrites) do
        local into = FM.CHAR_FILTERS[name] and filters or target
        if value == NONE then into[name] = nil else into[name] = value end
    end
    earlyWrites, earlyReads = {}, {}
    charKey, charScope = key, scope
    return key
end

-- The logged-in character's scope: "all" (All characters) or "char" (This character), nil while its key is not known
function FM.SettingsScope()
    if not CharKey() then return nil end
    return charScope
end

-- Whether the logged-in character's own values are in use (This character)
function FM.SettingsPerCharacter()
    return FM.SettingsScope() == "char"
end

-- The logged-in character picks its scope: This character the first time copies the account's values as they are
-- now, later times bring its own values back; All characters keeps them. Returns true when the scope changed
function FM.SetSettingsScope(scope)
    if not FM.SCOPES[scope] then return false end
    local key = CharKey()
    if not key or FM.SettingsScope() == scope then return false end
    local owns, scopes = OwnTables()
    if scope == "char" and type(owns[key]) ~= "table" then owns[key] = CopyOfAccount() end
    scopes[key] = { s = scope }
    charScope = scope
    FM.ViewChanged()
    return true
end

-- A character's own settings table by its key, nil while it has none
function FM.CharSettingsOf(key)
    local r = FM.R()
    local all = r and type(r.settings) == "table" and r.settings or nil
    return all and type(all[key]) == "table" and all[key] or nil
end

-- The logged-in character's own table on This character (made again from the account's values if it went missing),
-- nil on All characters or while its key is not known
local function OwnInUse()
    if charScope ~= "char" then return nil end
    local owns = OwnTables()
    if type(owns[charKey]) ~= "table" then owns[charKey] = CopyOfAccount() end
    return owns[charKey]
end

local settingsView
-- The table a setting is read from and written to now, and whether every character shares it: the settings page's
-- Defaults (ui/SettingsDefaults.lua) puts an old value back where it was, also after a switch of the scope
function FM.SettingHome(key)
    if FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key] then
        if not CharKey() then return settingsView, true end
        local own
        if FM.CHAR_FILTERS[key] then own = Filters() else own = OwnInUse() end
        if own then return own, false end
    end
    return FM.db.settings, true
end
FM.CopySetting = CopyValue

settingsView = setmetatable({}, {
    __index = function(_, key)
        if FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key] then
            if CharKey() then
                local own
                if FM.CHAR_FILTERS[key] then own = Filters() else own = OwnInUse() end
                if not own then return FM.db.settings[key] end -- All characters: the account's value
                local value = own[key]
                if value ~= nil or FM.CHAR_NIL[key] then return value end
                -- none of its own (a key a later version adds, a broken value dropped at load): the account's value as
                -- it is now becomes the character's own, a table as a copy (the callers change such tables in place),
                -- so a later change on All characters does not reach it (review round 4 of PR 108)
                local shared = FM.db.settings[key]
                if shared ~= nil then
                    shared = CopyValue(shared)
                    own[key] = shared
                end
                return shared
            end
            -- the character's key is not found yet: what was set meanwhile, else the account-wide value (a table
            -- as a copy for the session)
            local early = earlyWrites[key]
            if early ~= nil then
                if early == NONE then return nil end
                return early
            end
            local shared = FM.db.settings[key]
            if type(shared) == "table" then
                earlyReads[key] = earlyReads[key] or CopyValue(shared)
                return earlyReads[key]
            end
            return shared
        end
        return FM.db.settings[key]
    end,
    __newindex = function(_, key, value)
        if FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key] then
            if CharKey() then
                local own
                if FM.CHAR_FILTERS[key] then own = Filters() else own = OwnInUse() end
                if own then own[key] = value else FM.db.settings[key] = value end
            elseif value == nil then
                earlyWrites[key] = NONE
            else
                earlyWrites[key] = value
            end
            return
        end
        FM.db.settings[key] = value
    end,
})

local pinnedView -- while FM.WithSettings runs: the settings with some of them as they were

function FM.GetSettings()
    if not FM.db then return FM.DEFAULTS end
    return pinnedView or settingsView
end

-- Calls fn with the settings named in keys (key = true) read as values has them, nil included, the others as they are
-- saved: a pick of the held plan is made again with the settings its plan was made with (FRV-646). Nothing is written to
-- a pinned one. Returns what fn returns; its error goes on after the settings are back
function FM.WithSettings(values, keys, fn, ...)
    local before = pinnedView
    pinnedView = setmetatable({}, {
        __index = function(_, key)
            if keys[key] then return values[key] end
            return settingsView[key]
        end,
        __newindex = function(_, key, value)
            if not keys[key] then settingsView[key] = value end
        end })
    local function Back(ok, ...)
        pinnedView = before
        if not ok then error((...), 0) end
        return ...
    end
    return Back(pcall(fn, ...))
end

---------------------------------------------------------------- the marketplace and the sniper on or off (FRV-253)
-- Two parts that work without each other: "market" (the market table and what it plans: Picks, Upgrades, the Profit
-- tab) and "sniper" (the sniper window and its searches). A part that is off never opens and none of its work runs;
-- the scans, the feed, the logs, the item tooltips and Auctionator's prices go on, and its saved data stays. Both are
-- account-wide settings
FM.PART_KEYS = { market = "marketEnabled", sniper = "sniperEnabled" }
local PART_OFF = { market = "The marketplace is disabled:", sniper = "The sniper is disabled:" }

function FM.PartEnabled(part)
    local key = FM.PART_KEYS[part]
    return key ~= nil and FM.GetSettings()[key] ~= false
end

function FM.MarketEnabled() return FM.PartEnabled("market") end
function FM.SniperEnabled() return FM.PartEnabled("sniper") end

-- "Auto-refresh" (FRV-673, the marketplace's title bar): whether anything but Refresh may start a computation, on every tab
-- that computes (the rule: trade/calc/, "when the marketplace computes"). The saved key is still tablePicksLock ("Lock
-- plan after refresh" until 1.58: true or nil = off), so a saved choice and the default keep their meaning
function FM.AutoRefresh()
    return FM.GetSettings().tablePicksLock == false
end

-- "Auto-refresh triggers" (FRV-721, Settings > General; on Picks until 1.198, FRV-765): what computes by itself while
-- Auto-refresh is on, in the page's order.
-- key = its setting (FM.DEFAULTS: all but the login and your auctions are ticked, FRV-771), why = the causes it stands for,
-- as FM.RequestPass and FM.DataMoved name them (FM.TIMING_WHY), holds = they change only what you hold, so the plan shown is
-- held and read again (FM.LightPass in trade/calc/Light.lua, FRV-768), next = it in "Waiting for ... or Refresh"; settles = it
-- computes FM.SETTLE_SECONDS after the last change, so often once you have left the Auction House (FRV-950); tabs = it
-- computes Farm and Upgrades; noPlan = it makes no Picks plan. Every cause that starts something by itself belongs to one,
-- but "open" and "tab" (what you open gets its first numbers; tests/foreverfreemarket/triggers_test.lua)
FM.SETTLE_SECONDS = 10 -- seconds without another change before what changed is computed (FM.DataMoved in trade/calc/Triggers.lua)
FM.AUTO_TRIGGERS = {
    { id = "scan", key = "tableAutoScan", label = "Deep scan", next = "a deep scan", why = { "scan" }, tabs = true,
        tip = "A deep scan of the Auction House has finished and is saved." },
    { id = "feed", key = "tableAutoFeed", label = "Data feed import", next = "a data import", why = { "feed" }, tabs = true,
        tip = "Newer AH data came in from the data feed." },
    { id = "mail", key = "tableAutoMail", label = "Mailbox opened or mail collected", next = "your mail", why = { "mail" }, holds = true, settles = true,
        tip = "The mailbox shows new AH mail, or you took items or gold out of it." },
    { id = "login", key = "tableAutoLogin", label = "Game reload or login", next = "the next login", why = { "login" },
        tip = "A few seconds after login or /reload, in the background. The plan saved at logout stays while nothing changed since." },
    { id = "inputs", key = "tableAutoInputs", label = "Filters changed", next = "a changed filter", why = { "inputs" }, tabs = true,
        tip = "You changed a filter or another input of a tab; about 2 seconds after the last change it is computed again:\n- Picks: Invest, Profit, the number of picks, the formula, its filters\n- Craft, Flip, Learn, Items: their filters (they hide and show rows at once either way)\n- Level up: target skill, vendor only, mode\n- Farm: mob level, elites, dungeons, nodes, session\n- Upgrades: level range, Set, Pawn's scales\n- Every tab: the profession and character dropdowns, Rarities, an ignored item, a setting the numbers are made with" },
    { id = "buy", key = "tableAutoBuy", label = "Purchases", next = "a purchase", why = { "buy" }, holds = true, settles = true,
        tip = "You bought something at the Auction House, by hand or with the sniper." },
    { id = "craft", key = "tableAutoCraft", label = "Crafts", next = "a craft", why = { "craft" }, holds = true, settles = true,
        tip = "You crafted something." },
    { id = "auctions", key = "tableAutoAuctions", label = "Your auctions", next = "a change of your auctions", why = { "post", "cancel", "sale" }, settles = true,
        tip = "You posted or cancelled an auction, or one sold or ended. The list of your auctions is also read when you open the Auction House." },
    { id = "stock", key = "tableAutoStock", label = "Bags and bank", next = "a change of your bags", why = { "stock" }, holds = true, settles = true,
        tip = "Units of an item the marketplace counts came into your bags or bank or left them, whatever the reason: looted, crafted, posted, bought from a vendor, traded. Or your gold changed on its own: a vendor sale, a repair, a quest reward, a trade. Gold the Auction House takes for a purchase, a post or a cancel is none of it, also when it leaves you after you closed the window. Mail has its own." },
    { id = "recipes", key = "tableAutoRecipes", label = "Recipes, skills and characters",
        next = "a change of your recipes", why = { "recipes", "skill", "spec", "reputation", "legacy", "forget" }, settles = true,
        tip = "You learned a recipe or a specialization, your skill, a reputation or a Legacy perk changed, or you removed a character from the data. A layer change can count as one when the game reads your recipes again." },
    { id = "character", key = "tableAutoCharacter", label = "Level, gear and farming", why = { "level", "gear", "farm" }, tabs = true, noPlan = true,
        tip = "Farm and Upgrades alone, while you look at them; the Picks plan stays.\n- Upgrades: your level went up, you put on other gear, or gear came into your bags or bank or left them\n- Farm: your level went up, you gathered a herb or a vein, finished a dungeon run, or killed something (at most every 10 minutes)\nUnticked: Refresh on that tab." },
    { id = "late", key = "tableAutoLate", label = "Data loaded late", why = { "late", "questie" }, settles = true, tabs = true, noPlan = true,
        tip = "Data the numbers need was there only after they were made, mostly in the first minutes after a login: they are computed once more with it. The Picks plan stays.\n- Every tab: an item's data from the game (its vendor price, level or rarity)\n- Farm: Questie's mobs and drops" },
}

-- Whether a cause (FM.AUTO_TRIGGERS) makes a new plan now: Auto-refresh is on and its trigger ticked
function FM.AutoTrigger(why)
    if not FM.AutoRefresh() then return false end
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        for _, word in ipairs(trigger.why) do
            if word == why then return FM.GetSettings()[trigger.key] == true end
        end
    end
    return false
end

-- The cause of the newest AH data (FM.TIMING_WHY): "feed" or "scan". Farm and Upgrades follow it with that trigger ticked
function FM.DataCause()
    local r = FM.R()
    return type(r) == "table" and type(r.last) == "table" and r.last.source == "api" and "feed" or "scan"
end

-- Whether data loaded late (an item's, Questie's) may compute Farm or Upgrades once more. With Auto-refresh off it does: it ends
-- what you asked for by opening the tab or by Refresh
function FM.LateDataOn()
    return not FM.AutoRefresh() or FM.AutoTrigger("late")
end

-- The ticked ones that make a Picks plan, by name, for tooltips: "Deep scan, Purchases"; "nothing". tabs: those that
-- compute Farm and Upgrades
function FM.AutoTriggersText(tabs)
    local names = {}
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        local meant = not trigger.noPlan
        if tabs then meant = trigger.tabs == true end
        if meant and FM.GetSettings()[trigger.key] == true then names[#names + 1] = trigger.label end
    end
    return names[1] and table.concat(names, ", ") or "nothing"
end

-- Whether one of the "FFM:" buttons shows on Blizzard's AH window (FRV-596): "table", "scan" or "snipe". Never that of a
-- part that is off; the scans belong to neither part
function FM.AHButtonShown(name)
    if FM.GetSettings().ahButtons == false then return false end
    if name == "table" then return FM.MarketEnabled() end
    if name == "snipe" then return FM.SniperEnabled() end
    return true
end

-- "Use Auctionator tabs on the auction house" (FRV-807, Settings > Tabs, off by default); without Auctionator it is off
function FM.UseAuctionatorTabs()
    return FM.GetSettings().useAuctionatorTabs == true and FM.AuctionatorInstalled ~= nil and FM.AuctionatorInstalled()
end

-- Whether a tab of the Auction House group can be used at the AH: the marketplace on, the tab checked in Settings > Tabs
-- and Auctionator's tabs not used in place of ours
function FM.AHTabOn(id)
    if FM.MarketEnabled and not FM.MarketEnabled() or FM.UseAuctionatorTabs() then return false end
    return not FM.TableTabChecked or FM.TableTabChecked(id)
end

-- The tab of ours the Auction House window opens on (FRV-809, Settings > General), nil for Blizzard's Buy: the choice, or
-- because the chosen tab does not show now
function FM.AHOpensOn()
    local id = FM.GetSettings().ahOpensOn
    if type(id) ~= "string" or id == "blizzard" or not FM.AHTabOn(id) then return nil end
    return id
end

-- Whether the Buying tab is there: a click on a row opens it at the AH (ui/table/Actions.lua), without it Auctionator or
-- Blizzard's own Auction House window searches the same (FM.SearchAtAH, ui/AHButton.lua; FRV-738, FRV-807)
function FM.BuyTabOn()
    return FM.AHTabOn("buy")
end

-- Whether the marketplace shows its data somewhere: its window or a page of the Auction House window (ui/ah/Host.lua)
function FM.TableAnyShown()
    return FM.TableShown ~= nil and FM.TableShown() or FM.AHPageShown ~= nil and FM.AHPageShown() ~= nil
end

-- A key binding's key as it is bound now ("U", "Shift-U"), nil when it has none: the help page, the tour and the
-- settings' tooltips name it
function FM.BoundKey(binding)
    local key = GetBindingKey and GetBindingKey(binding)
    if type(key) ~= "string" or key == "" then return nil end
    return (GetBindingText and GetBindingText(key)) or key
end

-- "Every sniped item needs max units" (FRV-506, Settings > Sniper, on by default): an item without a number buys nothing
function FM.SnipeUnitsRequired()
    return FM.GetSettings().snipeRequireUnits ~= false
end

-- "After adding an item without a plan to the sniper" (FRV-506), the choice in use: "dialog" (the Amount dialog, the
-- default), "focus" (added, the sniper window opens with its max units focused) or "none" (added without a number;
-- only with the requirement off, else the dialog)
FM.SNIPE_NO_PLAN = { "dialog", "focus", "none" }
function FM.SnipeNoPlanMode()
    local mode = FM.GetSettings().snipeNoPlan
    if mode == "focus" or (mode == "none" and not FM.SnipeUnitsRequired()) then return mode end
    return "dialog"
end

-- The one line every way into a part that is off says ("The marketplace is disabled: /ffm options")
function FM.PrintPartOff(part)
    FM.Print(PART_OFF[part] or "Disabled:", FM.SLASH_COMMAND .. " options")
end

-- A part on or off, at once (no reload): off closes its window (FM.CloseTable, FM.HideSnipe); on, the table computes
-- when it opens next. The settings page follows. Returns true when it changed
function FM.SetPartEnabled(part, on)
    local key = FM.PART_KEYS[part]
    if not key then return false end
    on = on and true or false
    if FM.PartEnabled(part) == on then return false end
    FM.GetSettings()[key] = on
    if not on then
        if part == "market" and FM.CloseTable then FM.CloseTable() end
        if part == "sniper" and FM.HideSnipe then FM.HideSnipe() end
    end
    FM.ViewChanged()
    if FM.UpdateAHButton then FM.UpdateAHButton() end -- its button on the AH window comes or goes (FRV-596)
    if FM.AHTabsFollow then FM.AHTabsFollow() end -- and its tabs there (FRV-806)
    if FM.RecipeLineUpdate then FM.RecipeLineUpdate() end -- and its line in the profession window (FRV-499)
    if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end
    return true
end

---------------------------------------------------------------- filters of the Picks, Craft, Flip, Learn and Farm tabs (FRV-89)
-- Each of the five tabs has its own set (tableFilters.picks / .latest / .flips / .learn / .farm; Flip since 1.74, FRV-259,
-- Farm since 1.86, FRV-298) and reads only the options it has (FM.FILTER_TABS). Until 1.78 a tab could use one shared set instead (tableFilters.global,
-- "Use global filters", tableUseGlobal[tab]); FRV-277 removed it (FM.DropGlobalFilters).

FM.FILTER_DEFAULTS = {
    learn = true,         -- Include not learned recipes (Picks, Craft)
    overLevel = false,    -- Over character level: recipes up to the cap above your level (FRV-91)
    overLevelCap = 5,
    overSkill = true,     -- Over skill level: recipes up to the cap above your skill
    overSkillCap = 10,
    overRep = false,      -- Over reputation level (Picks, Craft; FRV-325): also recipes whose every way to learn them
                          -- asks for a standing you do not have; unchecked by default
    learnOverRep = true,  -- Over reputation level (Learn, FRV-325): the same, checked by default
    stations = false,     -- Include not learned crafting stations (Picks, Craft; FRV-362): also recipes that need a
                          -- station you do not have (trade/sources/CraftStations.lua FM.StationsPass); unchecked by default
    stationOverSkill = false, -- its Over skill level: also a station that asks for more skill than yours...
    stationOverSkillCap = 5,  -- ...up to this many points more
    noCraft = false,      -- Exclude crafting (Picks, FRV-209): no Craft and sell, Craft and wait or recipe to learn
    noVendor = false,     -- Exclude vendor flips (Picks; the Flip tab's Vendor flip rows since 1.89, FRV-327)
    noFlip = false,       -- Exclude AH flips (Picks, FRV-209; the Flip tab's Underpriced, Buy-out and Dip rows, FRV-327)
    noDip = true,         -- Exclude dip flips (Picks and the Flip tab, FRV-259): no Dip flip (FRV-135), checked by
                          -- default; its own option, always clickable (FRV-261)
    noListed = false,     -- Exclude already listed items (Picks): left out once your auctions reach every threshold in use
    listedCount = 1,      -- ... at least this many units listed (in use: tableListedCountOn)
    listedValue = 1,      -- ... worth at least this much (copper) at your listing prices (tableListedValueOn)
    listedShare8 = 15,    -- ... at least this % of the item's C/8h (tableListedShare8On, FRV-389)
    listedShare24 = 5,    -- ... at least this % of its C/24h (tableListedShare24On, FRV-389)
    craftDiversity = 12,  -- Crafting diversity (Picks, FRV-364): at most this many different crafted items of yours on the
                          -- AH at once, the plan's new crafts included; 0 = no limit (8 until FRV-453; a saved value stays)
    noStock = false,      -- Exclude stock for crafting (Picks, FRV-90)
    allStock = false,     -- Stock of all characters (Picks, FRV-622): a pick uses what any of your characters holds,
                          -- mailed to the one that makes it; unchecked (default) only what that one holds
    allGold = false,      -- Gold of all characters (Picks, FRV-36): the budget counts your other characters' gold too
    profitable = true,    -- Profitable (Craft, FRV-291): only crafts that earn; unchecked, losing crafts too
    learnProfitable = false, -- Profitable (Learn, FRV-290): only recipes whose craft earns; unchecked by default
    skillUp = 0,          -- Skill up (Picks and Craft, FRV-291): at least this color at your skill now, 0 Gray (every
                          -- recipe), 1 Green, 2 Yellow, 3 Orange (trade/SkillUp.lua)
    farmMinLevel = 0,     -- Mob level from (Farm, FRV-298): 0 follows your level (15 below it, FM.FarmLevelRange)
    farmMaxLevel = 0,     -- Mob level to: 0 follows your level (2 above it)
    farmElites = false,   -- Elites (Farm, FRV-298): open-world elites listed too
    farmDungeons = false, -- Dungeons (Farm, FRV-303): dungeon mobs listed with their value per kill and no rate
    farmNodes = true,     -- Nodes (Farm, FRV-525): herb nodes and ore veins (FRV-538) from your own gathers listed
    farmSession = 2,      -- Session (Farm, FRV-599): the hours you farm one mob at a time; what they bring is set
                          -- against the item's buyers (FM.FarmDepthValue)
    farmZone = "",        -- Zone (Farm, FRV-701): the rows of this zone or dungeon only, by the name they show; "" = all
    farmByZone = false,   -- By zone (Farm, FRV-701): one row per zone instead of its areas (FM.FarmZoneRows)
    farmMeasured = false, -- Only what I measured (Farm, FRV-702): the rows with your own pace there (FM.FarmMeasured)
}
FM.FILTER_SETS = { "picks", "latest", "flips", "learn", "farm" }

-- The options each tab has; the recipe options belong to the tabs with recipes
local ALL_TABS = { picks = true, latest = true, learn = true }
FM.FILTER_TABS = {
    learn = { picks = true, latest = true },
    overLevel = ALL_TABS, overLevelCap = ALL_TABS, overSkill = ALL_TABS, overSkillCap = ALL_TABS,
    overRep = { picks = true, latest = true }, learnOverRep = { learn = true }, -- FRV-325: Learn's own default
    stations = { picks = true, latest = true }, stationOverSkill = { picks = true, latest = true }, -- FRV-362
    stationOverSkillCap = { picks = true, latest = true },
    noCraft = { picks = true }, noVendor = { picks = true, flips = true }, noFlip = { picks = true, flips = true },
    noDip = { picks = true, flips = true },
    noListed = { picks = true }, listedCount = { picks = true }, listedValue = { picks = true },
    listedShare8 = { picks = true }, listedShare24 = { picks = true }, craftDiversity = { picks = true },
    noStock = { picks = true }, allStock = { picks = true }, allGold = { picks = true },
    profitable = { latest = true }, learnProfitable = { learn = true }, skillUp = { picks = true, latest = true },
    farmMinLevel = { farm = true }, farmMaxLevel = { farm = true }, farmElites = { farm = true },
    farmDungeons = { farm = true }, farmNodes = { farm = true }, farmSession = { farm = true },
    farmZone = { farm = true }, farmByZone = { farm = true }, farmMeasured = { farm = true },
}

-- Whole numbers within each box's range: the caps from 0, the thresholds from 1 (0 or empty becomes 1; the shares are
-- percent, FRV-389); Skill up's choice 0 to 3; Farm's Mob level 0 to 99 (0 or empty follows your level); Crafting
-- diversity 0 to 99 (0 or empty: no limit, FRV-364); Farm's Session 1 to 8 hours (FRV-599); a text stays as it is (Farm's
-- Zone, FRV-701)
local FILTER_RANGE = {
    overLevelCap = { 0, 99 }, overSkillCap = { 0, 999 }, stationOverSkillCap = { 0, 999 }, listedCount = { 1, 999 }, listedValue = { 1, 999 * 10000 + 9999 },
    listedShare8 = { 1, 100 }, listedShare24 = { 1, 100 }, craftDiversity = { 0, 99 },
    skillUp = { 0, 3 }, -- a dropdown's choice (Gray to Orange), FRV-291
    farmMinLevel = { 0, 99 }, farmMaxLevel = { 0, 99 },
    farmSession = { 1, 8 },
}
function FM.FilterClamp(key, value)
    local range = FILTER_RANGE[key]
    if type(FM.FILTER_DEFAULTS[key]) == "string" then return type(value) == "string" and value or FM.FILTER_DEFAULTS[key] end
    if not range then return value and true or false end
    local n = math_floor(tonumber(value) or 0)
    if n < range[1] then n = range[1] end
    if n > range[2] then n = range[2] end
    return n
end

-- A set filled in: missing or broken values get their default, numbers their range
FillFilterSet = function(set)
    if type(set) ~= "table" then set = {} end
    for key, default in pairs(FM.FILTER_DEFAULTS) do
        local value = set[key]
        if type(value) ~= type(default) then value = default end
        set[key] = FM.FilterClamp(key, value)
    end
    return set
end

-- 1.29 (FRV-89): the options of the filter row move into the filters dialogs. Today's values carry over into each
-- tab's own set where the meaning is the same ("Not learned" -> Include not learned recipes on Picks and Craft,
-- "Ignore vendor" -> Exclude vendor flips, "Above current skill" / "Max. above current skill" -> Over skill level /
-- its cap on all three); "Ignore stock" has no successor with its meaning, the new options start at their defaults.
-- The old keys go.
local OLD_FILTER_KEYS = { "tableLearn", "tableIgnoreStock", "tableIgnoreVendor", "tableLearnHigher", "tableLearnMaxAbove" }
function FM.MigrateFilters(s)
    if type(s.tableFilters) ~= "table" then
        local sets = {}
        for _, name in ipairs(FM.FILTER_SETS) do sets[name] = FillFilterSet(nil) end
        for _, name in ipairs({ "picks", "latest", "learn" }) do
            local set = sets[name]
            if s.tableLearn ~= nil and name ~= "learn" then set.learn = s.tableLearn and true or false end
            if s.tableLearnHigher ~= nil then set.overSkill = s.tableLearnHigher ~= false end
            if type(s.tableLearnMaxAbove) == "number" then set.overSkillCap = FM.FilterClamp("overSkillCap", s.tableLearnMaxAbove) end
        end
        if s.tableIgnoreVendor ~= nil then sets.picks.noVendor = s.tableIgnoreVendor == true end
        s.tableFilters = sets
    end
    for _, name in ipairs(FM.FILTER_SETS) do s.tableFilters[name] = FillFilterSet(s.tableFilters[name]) end
    for _, key in ipairs(OLD_FILTER_KEYS) do s[key] = nil end
end

-- 1.78 (FRV-277): the global filters go, and nothing a character sees changes. A tab that used the global set ("Use
-- global filters" checked, tableUseGlobal[tab]) takes its values for the options the tab has into its own set; a tab on
-- its own set keeps it; then the global set and tableUseGlobal go. Done once for the account's table and every
-- character's own table of every realm (R.settings[char], FRV-228), marked by db.globalFiltersGone. A character's own
-- table read the account's value for a key it did not hold (its first read copied it): its tabs follow the account's
-- tableUseGlobal then, and a table that held only its own tableUseGlobal gets a copy of the account's sets to merge into.
-- A set the global values come from that is missing or broken reads as the defaults, as FM.FilterSet read it
local GLOBAL_FILTERS_GONE = 1
local GLOBAL_TABS = { "picks", "latest", "flips", "learn" }

-- The global set's values into the sets of the tabs that used it; then the global set goes
local function MergeGlobal(sets, use)
    local global = FillFilterSet(CopyValue(sets.global))
    -- the options a tab got after 1.78 (Flip's Exclude vendor flips and Exclude AH flips, 1.89, FRV-327): the global
    -- set never decided them for that tab (its noFlip was Picks' only)
    local later = { flips = { noVendor = true, noFlip = true } }
    for _, tab in ipairs(GLOBAL_TABS) do
        if use[tab] == true then
            local set = type(sets[tab]) == "table" and sets[tab] or {}
            for key, tabs in pairs(FM.FILTER_TABS) do
                if tabs[tab] and not (later[tab] and later[tab][key]) then set[key] = global[key] end
            end
            sets[tab] = set
        end
    end
    sets.global = nil
end

function FM.DropGlobalFilters(db)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    if (tonumber(db.globalFiltersGone) or 0) >= GLOBAL_FILTERS_GONE then return end
    local account = db.settings
    local accountUse = type(account.tableUseGlobal) == "table" and account.tableUseGlobal or {}
    local accountSets = type(account.tableFilters) == "table" and account.tableFilters or nil
    -- the characters' own tables first, against the account's values as they were
    for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
        for _, own in pairs(type(r) == "table" and type(r.settings) == "table" and r.settings or {}) do
            if type(own) == "table" then
                local ownUse = type(own.tableUseGlobal) == "table" and own.tableUseGlobal or nil
                if type(own.tableFilters) ~= "table" and ownUse and accountSets and not SameValue(ownUse, accountUse) then
                    own.tableFilters = CopyValue(accountSets)
                end
                if type(own.tableFilters) == "table" then MergeGlobal(own.tableFilters, ownUse or accountUse) end
                own.tableUseGlobal = nil
            end
        end
    end
    if accountSets then MergeGlobal(accountSets, accountUse) end
    account.tableUseGlobal = nil
    db.globalFiltersGone = GLOBAL_FILTERS_GONE
end

-- 1.107 (FRV-389): "Exclude already listed items" has four thresholds, each in use or not (FM.LISTED_THRESHOLDS); a
-- filter that was in use excludes exactly what it did before. Once, for the account's table and every character's own
-- table of every realm that holds its own tableFilters (a table without them reads the account's values at its first
-- read, as for every new key), each by its own Picks set: the count in use; the value in use only above 1c (1c was no
-- value threshold); with the filter checked both shares not in use (his call, FRV-389), unchecked the shares at their
-- defaults (C/8h in use, C/24h not). listedCount and listedValue are kept, the two shares start at their defaults
-- (FillFilterSet). Marked by db.listedThresholds
local LISTED_THRESHOLDS = 1
FM.LISTED_THRESHOLDS = {
    { key = "listedCount", setting = "tableListedCountOn" },
    { key = "listedValue", setting = "tableListedValueOn" },
    { key = "listedShare8", setting = "tableListedShare8On" },
    { key = "listedShare24", setting = "tableListedShare24On" },
}

-- One table of settings by its own Picks set (a missing or broken set reads as the defaults)
local function ListedThresholdsOf(t)
    local sets = type(t.tableFilters) == "table" and t.tableFilters or {}
    local picks = type(sets.picks) == "table" and sets.picks or {}
    local value = type(picks.listedValue) == "number" and FM.FilterClamp("listedValue", picks.listedValue) or 1
    local checked = picks.noListed == true
    t.tableListedCountOn = true
    t.tableListedValueOn = value > 1
    t.tableListedShare8On = not checked
    t.tableListedShare24On = false
end

function FM.MigrateListedThresholds(db)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    if (tonumber(db.listedThresholds) or 0) >= LISTED_THRESHOLDS then return end
    for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
        for _, own in pairs(type(r) == "table" and type(r.settings) == "table" and r.settings or {}) do
            if type(own) == "table" and type(own.tableFilters) == "table" then ListedThresholdsOf(own) end
        end
    end
    ListedThresholdsOf(db.settings)
    db.listedThresholds = LISTED_THRESHOLDS
end

-- "Ctrl+Alt+click an item: find it in the Items tab" (databaseClick, until 1.197) became the action Open item in Forever
-- Free Market (FRV-711): an install that had it off gets that action without a click, once; a click you gave it stays.
-- The old key goes with REMOVED_SETTINGS
local ITEM_CLICK = 1
function FM.MigrateItemClick(db)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    if (tonumber(db.itemClick) or 0) >= ITEM_CLICK then return end
    if db.settings.databaseClick == false then
        if type(db.settings.clicks) ~= "table" then db.settings.clicks = {} end
        if db.settings.clicks["item.find"] == nil then db.settings.clicks["item.find"] = "NONE" end
    end
    db.itemClick = ITEM_CLICK
end

-- 1.213 (FRV-771): the triggers of "Auto-refresh" ticked by default are all but the login and your auctions. Triggers that
-- still are the defaults of the version that saved them get the new ones, once: the account's, and those of every character
-- that holds its own (R.settings; one without any reads the account's). Triggers you changed stay as they are. A missing
-- key reads as it did until then: the account's as the old default, a character's as the account's.
-- db.autoTriggers says whose defaults they are, by the last such change: none = until 1.198, a finished deep scan alone;
-- 1 = 1.199 to 1.212, four (FRV-765); 2 = these
local AUTO_TRIGGERS_MARK = 2
local OLD_TRIGGERS = {
    [0] = { tableAutoScan = true, tableAutoFeed = false, tableAutoMail = false, tableAutoLogin = false,
        tableAutoInputs = false, tableAutoBuy = false, tableAutoCraft = false, tableAutoAuctions = false,
        tableAutoStock = false, tableAutoRecipes = false },
    [1] = { tableAutoScan = true, tableAutoFeed = true, tableAutoMail = false, tableAutoLogin = false,
        tableAutoInputs = true, tableAutoBuy = false, tableAutoCraft = false, tableAutoAuctions = false,
        tableAutoStock = false, tableAutoRecipes = true },
}

-- One table's triggers as they were read (base: what a missing one read), then as they are from now on; defaults: those of
-- the version that saved them
local function TriggersOf(t, base, defaults)
    local was, same = {}, true
    for key, old in pairs(defaults) do
        was[key] = t[key]
        if was[key] == nil then was[key] = base[key] end
        if was[key] ~= old then same = false end
    end
    for key in pairs(defaults) do
        if same then t[key] = FM.DEFAULTS[key] else t[key] = was[key] end
    end
    return was
end

function FM.MigrateAutoTriggers(db)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    local mark = tonumber(db.autoTriggers) or 0
    if mark >= AUTO_TRIGGERS_MARK then return end
    local defaults = OLD_TRIGGERS[mark >= 1 and 1 or 0]
    local account = TriggersOf(db.settings, defaults, defaults)
    for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
        for _, own in pairs(type(r) == "table" and type(r.settings) == "table" and r.settings or {}) do
            local any = false
            for key in pairs(defaults) do any = any or type(own) == "table" and own[key] ~= nil end
            if any then TriggersOf(own, account, defaults) end
        end
    end
    db.autoTriggers = AUTO_TRIGGERS_MARK
end

-- Whether a threshold of "Exclude already listed items" is in use (its box in the Picks Filters dialog, FRV-389); key = the
-- filter's key (listedCount, listedValue, listedShare8, listedShare24). nil for any other key
function FM.ListedThresholdOn(key, settings)
    for _, t in ipairs(FM.LISTED_THRESHOLDS) do
        if t.key == key then return (settings or FM.GetSettings())[t.setting] == true end
    end
    return nil
end

-- Every tab's set at its defaults (the settings page's Defaults, ui/SettingsDefaults.lua)
function FM.DefaultFilterSets()
    local sets = {}
    for _, name in ipairs(FM.FILTER_SETS) do sets[name] = FillFilterSet(nil) end
    return sets
end

-- The stored set by name (picks, latest, flips, learn, farm), filled in
function FM.FilterSet(name)
    local s = FM.GetSettings()
    if type(s.tableFilters) ~= "table" then
        if s == FM.DEFAULTS then return FillFilterSet(nil) end -- no saved data yet: the defaults, nothing stored
        FM.MigrateFilters(s)
    end
    local set = s.tableFilters[name]
    if type(set) ~= "table" then
        set = FillFilterSet(nil)
        s.tableFilters[name] = set
    end
    return set
end

-- The filters a tab applies: its own set, and the set's name (the tab's id)
function FM.TableFilters(tab)
    return FM.FilterSet(tab), tab
end

---------------------------------------------------------------- Rarities of Picks, Craft, Flip, Learn and Items (FRV-278)
-- Each of these tabs (Learn since 1.80, FRV-290; Vendor's went with its tab in 1.89, FRV-327) has its own selection (tableRarities[tab]: a quality set to false is unchecked; every quality
-- is checked by default), saved like the tabs' other filters (FM.CHAR_FILTERS). It filters the item a row is about,
-- never its materials: the crafted item (Craft, the crafting picks), the item bought to resell (Flip and its Vendor
-- flips, their picks), the item listed (Stock picks), the item a recipe to learn makes (Learn). Picks applies it in its plan
-- (trade/picks/), the other tabs in ui/table/Rows.lua
FM.RARITY_TABS = { picks = true, latest = true, flips = true, learn = true, database = true } -- Database: FRV-77
local RARITY_ENGLISH = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }

-- A quality's name as the game writes it ("Common"), the English one without it
function FM.RarityName(quality)
    local name = _G["ITEM_QUALITY" .. tostring(quality) .. "_DESC"]
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
    return RARITY_ENGLISH[quality] or tostring(quality)
end

-- The tab's saved selection, nil while every quality is checked
local function RaritySet(tab)
    local all = FM.GetSettings().tableRarities
    local set = type(all) == "table" and all[tab]
    return type(set) == "table" and next(set) ~= nil and set or nil
end

-- Whether the tab lists items of this quality (0 Poor to 5 Legendary)
function FM.TableRarityOn(tab, quality)
    local set = RaritySet(tab)
    return not (set and set[quality] == false)
end

-- A quality checked or unchecked on a tab; true when it changed
function FM.SetTableRarity(tab, quality, on)
    on = on and true or false
    if not FM.RARITY_TABS[tab] or type(quality) ~= "number" or FM.TableRarityOn(tab, quality) == on then return false end
    local s = FM.GetSettings()
    if type(s.tableRarities) ~= "table" then s.tableRarities = {} end
    local set = s.tableRarities[tab]
    if type(set) ~= "table" then
        set = {}
        s.tableRarities[tab] = set
    end
    if on then set[quality] = nil else set[quality] = false end
    return true
end

-- The item's quality is unchecked on the tab (an item whose quality is not known yet stays listed); and that quality
function FM.TableRarityHidden(tab, key)
    if not FM.RARITY_TABS[tab] then return false end
    local set = RaritySet(tab)
    if not set then return false end
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if type(quality) == "number" and set[quality] == false then return true, quality end
    return false
end

-- The footer's note while a quality is unchecked: "  ·  Common hidden", "  ·  2 rarities hidden"; "" else
function FM.TableRaritiesNote(tab)
    if not FM.RARITY_TABS[tab] then return "" end
    local off, first = 0, nil
    for quality = 0, 5 do
        if not FM.TableRarityOn(tab, quality) then
            off = off + 1
            first = first or quality
        end
    end
    if off == 0 then return "" end
    if off == 1 then return "  ·  " .. FM.RarityName(first) .. " hidden" end
    return string_format("  ·  %d rarities hidden", off)
end

-- The tabs' filters are the character's own, whatever the Settings scope (FRV-674): the line of the Filters dialogs
-- (ui/Filters.lua) and the end of a filter's tooltip
FM.FILTERS_OWN = "These filters are this character's own"
FM.FILTER_OWN = "This character's own, whatever the Settings scope."

-- Where a value of the Settings scope is saved, for a tooltip (the Picks formula): its scope (FRV-254) once it is known
function FM.SavedForText()
    local scope = FM.SettingsScope and FM.SettingsScope()
    if scope == "char" then return "Saved for this character." end
    if scope == "all" then return "Saved for all characters." end
    return "Saved."
end

-- Picks' filters exclude every kind of pick (FRV-209): Exclude crafting, Exclude vendor flips and Exclude AH flips are
-- all checked in Picks' set, so its list shows a message in place of rows
function FM.PicksAllExcluded()
    local set = FM.TableFilters("picks")
    return set.noCraft == true and set.noVendor == true and set.noFlip == true
end

-- The player's faction ("Alliance"), "?" while it cannot be read
local function Faction()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if FM.IsSecret(faction) or type(faction) ~= "string" or faction == "" then return "?" end
    return faction
end

-- A saved data key "Realm-Faction" split in its realm and faction (the faction is after the last "-")
local function SplitKey(key)
    if type(key) ~= "string" then return nil, nil end
    return key:match("^(.*)%-([^%-]*)$")
end

-- A realm part that is no realm: an empty name (client 1.60.1.71037 on, before 1.30.2) or "?" (none at all)
local function StrayRealm(realm)
    return realm == nil or realm == "" or realm == "?"
end

-- The server part of a player GUID ("Player-6842-00CB83C3" -> "6842")
local function ServerOf(guid)
    return type(guid) == "string" and guid:match("^Player%-(%d+)%-") or nil
end

-- Whether a saved character was seen after the one kept so far (the newest wins; the same time: the smaller realm, so
-- the choice does not hang on the order pairs() gives)
local function SeenLater(seen, realm, keptSeen, keptRealm)
    if not keptRealm then return true end
    if seen ~= keptSeen then return seen > keptSeen end
    return realm < keptRealm
end

-- The realm's name, the first part of the saved data's key (FRV-92). Since the client 1.60.1.71037 (2026-11-20)
-- GetRealmName() returns "" on Forever (that build's Blizzard Lua stopped comparing realm names), so every bucket
-- saved since is keyed "Server <id>". The realm is the saved one whose characters (charInfo) hold this character's
-- GUID, else one of the same server (the GUID's second part; the most recently seen), and only then the name the
-- client gives (FRV-438: a client that names the realm again keeps writing into the bucket its characters are saved
-- in, nothing is renamed), else the only realm saved for this faction when nothing says it is another server (the GUID
-- cannot be read, or that realm's characters have no GUID saved), else "Server <id>" for a realm without saved data.
-- nil while neither the name nor the GUID can be read and the saved data does not decide it. The realm part is the
-- same for both factions, so a bucket of the other faction names the realm as well
function FM.RealmName()
    local name = GetRealmName and GetRealmName()
    if FM.IsSecret(name) or type(name) ~= "string" then name = "" end
    local guid = FM.PlayerGUID and FM.PlayerGUID()
    local server = ServerOf(guid)
    local faction = Faction()
    local own, ownSeen, sameServer, sameSeen, only, onlyHasGuids, several
    for key, r in pairs(FM.db and FM.db.realms or {}) do
        local realm, keyFaction = SplitKey(key)
        if not StrayRealm(realm) and type(r) == "table" then
            local hasGuids = false
            for _, info in pairs(type(r.charInfo) == "table" and r.charInfo or {}) do
                if type(info) == "table" and type(info.guid) == "string" then
                    hasGuids = true
                    local seen = tonumber(info.seen) or 0
                    if guid and info.guid == guid and SeenLater(seen, realm, ownSeen, own) then
                        own, ownSeen = realm, seen
                    end
                    if server and ServerOf(info.guid) == server and SeenLater(seen, realm, sameSeen, sameServer) then
                        sameServer, sameSeen = realm, seen
                    end
                end
            end
            if keyFaction == faction then
                if only and only ~= realm then several = true end
                if not only then only, onlyHasGuids = realm, hasGuids end
            end
        end
    end
    if own then return own end
    if sameServer then return sameServer end
    if name ~= "" then return name end
    -- its characters are on other servers: a character of a new realm does not write into it
    if only and not several and not (server and onlyHasGuids) then return only end
    return server and ("Server " .. server) or nil
end

function FM.RealmKey()
    return (FM.RealmName() or "?") .. "-" .. Faction()
end

-- The realm as the texts name it (FRV-427: /ffm status, /ffm chars, /ffm wipe, Settings > About): its key, "Realm-Alliance",
-- or "this realm (Alliance)" while the key holds no realm name, only the server's number ("Server 6842-Alliance") or
-- nothing yet ("?-Alliance"). The saved data's key stays as it is
function FM.RealmLabel(key)
    key = key or FM.realmKey
    local realm, faction = SplitKey(key)
    if not realm then return "?" end
    if StrayRealm(realm) or realm:match("^Server %d+$") then return "this realm (" .. faction .. ")" end
    return key
end

local REALM_TABLES = { "scans", "items", "names", "quality", "depth", "posts", "events", "invoices", "invSeen", "owned", "gold",
    "chars", "farm", "worth", "bank", "mailbox", "bags", "charInfo", "sent", "watchlist", "batches", "expected", "gather",
    "seeds" }

-- What a stray bucket must not hold to be dropped: market data and logs that nothing else can bring back
local STRAY_MARKET = { "items", "scans", "posts", "events", "invoices", "owned", "sent", "mailed", "crafts", "buys",
    "deposits", "track", "depth", "mailSeen", "watchlist", "vendor", "gather", "seeds", "runs" }

local function HoldsMarketData(stray)
    for _, name in ipairs(STRAY_MARKET) do
        if type(stray[name]) == "table" and next(stray[name]) ~= nil then return true end
    end
    local snipe, farm = stray.snipe, stray.farm
    if type(snipe) == "table" and ((type(snipe.list) == "table" and next(snipe.list) ~= nil)
        or (type(snipe.saved) == "table" and next(snipe.saved) ~= nil)) then return true end
    if type(farm) == "table" and ((tonumber(farm.kills) or 0) > 0
        or (type(farm.mobs) == "table" and next(farm.mobs) ~= nil)) then return true end
    return false
end

-- Whether every character a stray bucket knows by GUID is the realm bucket's character of the same key: then the
-- sessions behind it were this realm's own (FRV-106)
local function SameCharacters(stray, r)
    local any = false
    for key, info in pairs(type(stray.charInfo) == "table" and stray.charInfo or {}) do
        if type(info) == "table" and type(info.guid) == "string" then
            local own = type(r.charInfo) == "table" and r.charInfo[key]
            if type(own) ~= "table" or own.guid ~= info.guid then return false end
            any = true
        end
    end
    return any
end

-- The logs of a realm bucket and the moment a line of each belongs to (an AH mail: when it was read, as the log is
-- written)
local STRAY_LOGS = {
    invoices = function(line)
        local f = FM.Split(line, ",")
        return FM.Unstamp(f[11]) or FM.Unstamp(f[1])
    end,
    posts = function(line) return FM.Unstamp(line:match("^(%w+),")) end,
    events = function(line) return FM.Unstamp(line:match("^(%w+),")) end,
    gold = function(line) return FM.Unstamp(line:match("^(%w+),")) end,
    buys = function(line) return tonumber(line:match("^(%d+),")) end,
    crafts = function(line) return tonumber(line:match("^(%d+),")) end,
    vendor = function(line) return tonumber(line:match("^(%d+),")) end, -- FRV-469 (scan/Vendor.lua)
    gather = function(line) return tonumber(line:match("^(%d+),")) end, -- FRV-524 (scan/GatherLog.lua)
    seeds = function(line) return tonumber(line:match("^%a,(%d+),")) end, -- FRV-526 (scan/SeedLog.lua)
}

-- The logs of a stray bucket into the realm's, each line at its moment (a line the realm's log holds already is not
-- taken twice). Returns how many lines came over.
-- A realm whose AH mail log was mended already (FM.RepairMailLog, scan/Ledger.lua, runs once per bucket) is never
-- mended again, so the stray bucket's own mails from before 1.38 that were logged twice are paired by the same rule
-- before they join it, and R.mailSeen is made again from the joined log at the next look into the mailbox (the
-- stray's entries are keyed with the other player's name). FRV-114: with two characters the fold can come only in a
-- later session, once both are known in the realm's charInfo. A fold before the repair leaves both to the repair
local function MergeStrayLogs(r, stray)
    local moved = 0
    local mended = FM.MAIL_REPAIR ~= nil and type(r.mailRepair) == "number" and r.mailRepair >= FM.MAIL_REPAIR
    if mended and stray.mailRepair == nil and FM.PairMailTwins and type(stray.invoices) == "table" then
        FM.PairMailTwins(stray.invoices)
    end
    -- the same for the cancel lines of its sales and expiries (FM.RepairCancels, FRV-826)
    if FM.CANCELS_REPAIR and (tonumber(r.cancelsRepair) or 0) >= FM.CANCELS_REPAIR
        and (tonumber(stray.cancelsRepair) or 0) < FM.CANCELS_REPAIR and type(stray.events) == "table" then
        FM.MendCancels(stray.events)
    end
    for name, timeOf in pairs(STRAY_LOGS) do
        local from = type(stray[name]) == "table" and stray[name] or {}
        if #from > 0 then
            if type(r[name]) ~= "table" then r[name] = {} end
            local list, have, rows = r[name], {}, {}
            for i, line in ipairs(list) do
                have[line] = true
                rows[i] = { line = line, t = type(line) == "string" and timeOf(line) or 0, n = i }
            end
            for _, line in ipairs(from) do
                if type(line) == "string" and not have[line] then
                    rows[#rows + 1] = { line = line, t = timeOf(line) or 0, n = #rows + 1 }
                    moved = moved + 1
                end
            end
            table.sort(rows, function(a, b)
                if a.t ~= b.t then return a.t < b.t end
                return a.n < b.n
            end)
            for i, row in ipairs(rows) do list[i] = row.line end
        end
    end
    -- the mails those sessions logged stay known as logged (a mended realm: made again from the joined log); deposits,
    -- names, the items with full depth and the price watches (FRV-145) only where the realm has none
    if mended then
        if (type(stray.invoices) == "table" and #stray.invoices > 0) or (type(stray.mailSeen) == "table" and next(stray.mailSeen) ~= nil) then
            r.mailSeen = nil
        end
    elseif type(stray.mailSeen) == "table" then
        if type(r.mailSeen) ~= "table" then r.mailSeen = {} end
        for base, stamps in pairs(stray.mailSeen) do
            if type(stamps) == "string" then
                local known = r.mailSeen[base]
                r.mailSeen[base] = (type(known) == "string" and known ~= "") and (known .. "," .. stamps) or stamps
            end
        end
    end
    for _, name in ipairs({ "deposits", "names", "quality", "depth", "watchlist" }) do
        if type(stray[name]) == "table" then
            if type(r[name]) ~= "table" then r[name] = {} end
            for key, value in pairs(stray[name]) do
                if r[name][key] == nil then r[name][key] = value end
            end
        end
    end
    -- the item searches of those sessions (items[key].s "s<t>,...;..." and .a "t|...", scan/Search.lua): a search
    -- record the realm lacks joins its item's at its time, the newer listing stays. An item with anything else (scan
    -- records) is not taken: it stays in the stray bucket
    for key, item in pairs(type(stray.items) == "table" and stray.items or {}) do
        local searches = type(item) == "table"
        for field in pairs(searches and item or {}) do
            if field ~= "s" and field ~= "a" then searches = false end
        end
        if searches then
            if type(r.items) ~= "table" then r.items = {} end
            local own = r.items[key]
            if type(own) ~= "table" then
                r.items[key] = item
            else
                if type(item.s) == "string" and item.s ~= "" then
                    local have, rows = {}, {}
                    local function Take(record)
                        if record ~= "" and not have[record] then
                            have[record] = true
                            rows[#rows + 1] = { record = record, t = FM.Dec(record:match("^s(%w+),")) or 0, n = #rows }
                        end
                    end
                    for _, record in ipairs(FM.Split(type(own.s) == "string" and own.s or "", ";")) do Take(record) end
                    for _, record in ipairs(FM.Split(item.s, ";")) do Take(record) end
                    table.sort(rows, function(a, b)
                        if a.t ~= b.t then return a.t < b.t end
                        return a.n < b.n
                    end)
                    local out = {}
                    for i, row in ipairs(rows) do out[i] = row.record end
                    own.s = table.concat(out, ";")
                end
                local theirs = type(item.a) == "string" and FM.Dec(item.a:match("^(%w+)|"))
                local ours = type(own.a) == "string" and FM.Dec(own.a:match("^(%w+)|")) or -1
                if theirs and theirs > ours then own.a = item.a end
            end
            stray.items[key] = nil
        end
    end
    -- a character's list of its auctions from those sessions: the realm's newer list of the same character replaces
    -- it, as the next visit to the AH would; where the realm has none, it comes over
    for char, list in pairs(type(stray.owned) == "table" and stray.owned or {}) do
        if type(r.owned) ~= "table" then r.owned = {} end
        local own = r.owned[char]
        local theirs = type(list) == "table" and tonumber(list.t) or 0
        if type(own) ~= "table" or (tonumber(own.t) or 0) < theirs then r.owned[char] = list end
        stray.owned[char] = nil
    end
    -- what came over is the realm's now
    for name in pairs(STRAY_LOGS) do stray[name] = nil end
    for _, name in ipairs({ "mailSeen", "deposits", "names", "quality", "depth", "watchlist" }) do stray[name] = nil end
    return moved
end

-- Buckets an unreadable realm name made ("-Alliance", "?-Alliance"; FRV-92): the sessions behind them saw none of
-- the real data, so their per-character readings (bags, Profit readings with nothing held) are wrong; their gold
-- lines are real and join the realm's own bucket, the rest goes. One with market data: when its characters are this
-- realm's own (the same keys with the same GUIDs), its logs and item searches join the realm's too (FRV-106: the
-- sales, purchases, posts and crafts of those sessions were missing from the Profit tab; in the maintainer's data 69
-- sale mails worth 54g of the night of 2026-11-21), and it goes when nothing of market data is left in it; what the
-- realm cannot take (scan records, a sniper list, a farm log) stays there. Else it stays whole, and the chat says so
local function FoldStrayBuckets(r, faction)
    for _, realm in ipairs({ "", "?" }) do
        local key = realm .. "-" .. faction
        local stray = FM.db.realms[key]
        if type(stray) == "table" and stray ~= r then
            if not HoldsMarketData(stray) then
                for _, line in ipairs(type(stray.gold) == "table" and stray.gold or {}) do r.gold[#r.gold + 1] = line end
                FM.db.realms[key] = nil
            elseif SameCharacters(stray, r) then
                local moved = MergeStrayLogs(r, stray)
                local rest = HoldsMarketData(stray)
                if not rest then FM.db.realms[key] = nil end
                if moved > 0 or not rest then
                    FM.Print("Folded the saved data under \"" .. key .. "\" into " .. FM.realmKey .. ": lines of its logs (AH mail, posts, purchases, crafts, gold) moved over:", tostring(moved))
                end
                if rest then
                    FM.PrintError("Failed to fold the rest of the saved data under \"" .. key .. "\" into " .. FM.realmKey
                        .. ": it holds scan data. It stays saved apart, nothing is lost.")
                end
            else
                FM.PrintError("Failed to fold the saved data under \"" .. key .. "\" into " .. FM.realmKey
                    .. ": it holds market data. It stays saved apart, nothing is lost.")
            end
        end
    end
end

-- Data of the current realm and faction (the AH is per realm and faction). Kept for the session once the realm is
-- known; while it is not (FM.RealmName nil), each call looks again. In code that works at a neutral Auction House
-- (FM.houseScope, core/House.lua) the view of that house: its own market data, everything else your faction's
local function HomeR()
    if FM.realm then return FM.realm end
    if not FM.db then return nil end
    local key = FM.RealmKey()
    local r = FM.db.realms[key]
    if type(r) ~= "table" then
        r = {}
        FM.db.realms[key] = r
    end
    for _, name in pairs(REALM_TABLES) do
        if type(r[name]) ~= "table" then r[name] = {} end
    end
    r.lastReplicateT = r.lastReplicateT or 0
    -- the FRV-54 test's purchase event lines (1.25 to 1.29): the test is over, they go
    if not FM.SavedDataNewer() then r.ahev = nil end
    FM.realmKey = key
    local realm, faction = SplitKey(key)
    if StrayRealm(realm) then return r end -- not known yet: the next call looks again
    FM.realm = r
    -- data a newer build saved is neither folded, migrated nor repaired (FRV-437: FM.DB_VERSION). A bucket no build has
    -- marked yet (keyVersion, the key migration's mark, every build writes it) is one this session made (a new realm
    -- or faction, /ffm wipe confirm): it holds only this build's data and gets its marks as on any data, each repair
    -- finding nothing to mend, so the newer build does not repair it again after an update (review round 1 of PR 173)
    local newer = FM.SavedDataNewer()
    if not newer then FoldStrayBuckets(r, faction) end
    if not newer or r.keyVersion == nil then
        if FM.MigrateRealm then FM.MigrateRealm(r) end
        -- the one-time repairs, each once per bucket: the AH mail first, the purchase log is mended from it (FRV-113: a
        -- mail logged twice gave the purchase repair a copy), the craft log's material cost from the mended purchase log
        if FM.RepairMailLog then FM.RepairMailLog(r) end -- AH mails logged twice go once (FRV-106, scan/Ledger.lua)
        if FM.RepairBuys then FM.RepairBuys(r) end -- the purchase log mended once from your AH mail (FRV-102, FRV-113, trade/Cost.lua)
        if FM.RepairCrafts then FM.RepairCrafts(r) end -- the craft log's material cost worked out again (FRV-112, trade/Crafts.lua)
        if FM.RepairPool then FM.RepairPool(r) end -- looted units in your pools cost nothing, sold ones leave the out book (FRV-395, FRV-929, trade/Pool.lua)
        if FM.RepairVariants then FM.RepairVariants(r) end -- the random suffix marks an empty name set go (FRV-138, core/Store.lua)
        if FM.RepairItemSearches then FM.RepairItemSearches(r) end -- item searches' last auctions in one unit (FRV-276, scan/Search.lua)
        if FM.RepairFarmSkins then FM.RepairFarmSkins(r) end -- the farm log's false skins go (FRV-295, scan/FarmLog.lua)
        if FM.RepairVendorSales then FM.RepairVendorSales(r) end -- sales to a vendor logged twice go (FRV-508, scan/Vendor.lua)
        -- sales and expiries logged as cancels, before what is read from those lines (FRV-826, scan/Ledger.lua)
        if FM.RepairCancels then FM.RepairCancels(r) end
        -- your batches per item filled once from the logs, after the repairs of the AH mail and the cancels, and once
        -- more from the mended cancels (FRV-442, FRV-826, trade/Listings.lua)
        if FM.FillOwnBatches then FM.FillOwnBatches(r) end
        -- the Profit tab's readings left out because a fall with a sale's mail in it could not heal, judged again after
        -- the log repairs (FRV-468, scan/Worth.lua)
        if FM.RepairHeldMarks then FM.RepairHeldMarks(r) end
        -- frozen picks whose target was over what their plan makes (FRV-890, trade/picks/Frozen.lua)
        if FM.RepairFrozenTargets then FM.RepairFrozenTargets(r) end
    end
    if FM.PruneHiddenPicks then FM.PruneHiddenPicks(r) end -- picks whose hide time is over (FRV-193, FRV-627, trade/PickState.lua)
    return r
end

function FM.R()
    local r = HomeR()
    if FM.houseScope and r then return FM.HouseView(r) end
    return r
end

-- Character names (short and Name-Realm) of the player's own characters on this realm, and their full names:
-- Forever's full scan names the seller of your own auctions "First Surname" (FRV-70, FRV-35)
function FM.IsOwnChar(ownerName)
    if FM.IsSecret(ownerName) or type(ownerName) ~= "string" or ownerName == "" then return false end
    if ownerName == "player" then return true end
    local r = FM.realm
    if not r then return false end
    local short = ownerName:match("^([^%-]+)") or ownerName
    if r.chars[short] ~= nil then return true end
    for _, info in pairs(type(r.charInfo) == "table" and r.charInfo or {}) do
        if type(info) == "table" and (info.full == short or info.full == ownerName) then return true end
    end
    local full = FM.PlayerFullName()
    return full ~= nil and (short == full or ownerName == full)
end

-- The first name alone: the first return of UnitName on Forever (seen in game, docs/forever-api-notes.md)
function FM.PlayerFirstName()
    local name = UnitName and UnitName("player")
    if FM.IsSecret(name) or type(name) ~= "string" or name == "" then return "?" end
    return name
end

-- The logged-in character's level (UnitLevel: SecretArguments only, its result is never secret on forever; guarded
-- anyway), nil while it cannot be read: the recipes' level limit then holds nothing back (FRV-91)
function FM.PlayerLevel()
    local level = UnitLevel and UnitLevel("player")
    if FM.IsSecret(level) or type(level) ~= "number" or level < 1 then return nil end
    return level
end

-- The logged-in character's GUID, nil while it cannot be read
local function PlayerGUID()
    local guid = UnitGUID and UnitGUID("player")
    if FM.IsSecret(guid) or type(guid) ~= "string" or guid == "" then return nil end
    return guid
end
FM.PlayerGUID = PlayerGUID

-- This character's entries in a ForeverArtisan DB, keyed "Name-Realm-GUIDPART" by UnitName's first return (not by
-- ForeverFreeMarket's key, FRV-35). ForeverArtisan builds the realm part from GetRealmName(), which is "" since the client
-- 1.60.1.71037 (FRV-92): it then starts a second entry "Name--GUIDPART" next to the old one, both this character's
-- (the GUID's last part). When no key ends with it: the entries of this name on this realm or without a realm, else
-- the last one of this name.
-- who: another character of yours (FRV-12, FM.CraftCharacters: { first = its first name, guid = its GUID }): only the
-- entries of its name that end with its GUID's last part, none without a GUID (a namesake of another realm is not it)
function FM.ArtisanEntries(db, who)
    local chars = type(db) == "table" and db.chars
    if type(chars) ~= "table" then return {} end
    if who then
        local tail = type(who.guid) == "string" and who.guid:match("%-(%x+)$")
        if not (tail and type(who.first) == "string" and who.first ~= "") then return {} end
        local start, ending, out = who.first .. "-", "-" .. tail, {}
        for key, data in pairs(chars) do
            if type(key) == "string" and type(data) == "table" and key:sub(1, #start) == start and key:sub(-#ending) == ending then
                out[#out + 1] = data
            end
        end
        return out
    end
    local name = FM.PlayerFirstName()
    local guid = FM.PlayerGUID and FM.PlayerGUID()
    local suffix = guid and guid:match("%-(%x+)$")
    suffix = suffix and ("-" .. suffix)
    local prefix = name .. "-"
    local onRealm = name .. "-" .. (FM.RealmName and FM.RealmName() or "") .. "-"
    local noRealm = name .. "--"
    local byGuid, byRealm, fallback = {}, {}, nil
    for key, data in pairs(chars) do
        if type(key) == "string" and type(data) == "table" and key:sub(1, #prefix) == prefix then
            if suffix and key:sub(-#suffix) == suffix then byGuid[#byGuid + 1] = data end
            if key:sub(1, #onRealm) == onRealm or key:sub(1, #noRealm) == noRealm then byRealm[#byRealm + 1] = data end
            fallback = data
        end
    end
    if byGuid[1] then return byGuid end
    if byRealm[1] then return byRealm end
    return { fallback }
end

---------------------------------------------------------------- the character of a craft (FRV-12, trade/sources/Build.lua)

-- Whether a craft is of a profession (its short name, "LW"; nil: all professions). Whose it is decides the character
-- dropdown (FRV-622, trade/Crafters.lua)
function FM.CraftInProf(craft, value)
    return value == nil or (type(craft) == "table" and craft.prof == value)
end

-- fn(row) for every row of a list and every other character's row of the same products (FRV-622: row.variants,
-- trade/Crafters.lua)
function FM.EachCrafterRow(rows, fn)
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        for _, v in ipairs(type(row.variants) == "table" and row.variants or { row }) do fn(v) end
    end
end

-- The profession chosen in the dropdown (settings.tableProf): its short name, nil for all. Until 1.163 another
-- character's profession was an entry of its own ("LW@Bankalt", FRV-12): read as the profession (FRV-622)
function FM.TableProf(settings)
    local value = type(settings) == "table" and settings.tableProf or nil
    if type(value) ~= "string" then return nil end
    return value:match("^([^@]+)")
end

-- The name of the character whose recipe a craft is when that is not the logged-in one (FRV-12), else nil
function FM.CraftOtherChar(craft)
    if type(craft) ~= "table" or not craft.other then return nil end
    return craft.charName or craft.char
end

-- What one craft makes on average (FRV-412): craft.yield where a Legacy perk adds to it (Master Chef on a Cooking
-- recipe, trade/Legacy.lua, set by FM.BuildSources), else craft.makes, the sure whole number; 1 without either. Values
-- per unit (cost, profit, Min. price, gold per hour) and the crafts a material is priced for take it; what must hold
-- for sure keeps craft.makes, and so do a Picks plan's units, crafts and materials (FRV-477)
function FM.CraftYield(craft)
    if type(craft) ~= "table" then return 1 end
    return craft.yield or craft.makes or 1
end

-- The crafts n units take at a craft's average yield (FRV-412): ceil(n / yield), a hair under a whole number counted
-- as that number (1.3 x 10 is not exactly 13 in floating point)
function FM.CraftRunsFor(craft, n)
    return math.ceil(n / FM.CraftYield(craft) - 1e-9)
end

-- Whether a craft makes a different number on average than for sure (a Legacy perk's extra results, FRV-412): a Picks
-- plan then names the extra units in percent, "make 200 (+20%)" (FRV-477)
function FM.CraftYieldAverage(craft)
    return type(craft) == "table" and craft.yield ~= nil and craft.yield ~= (craft.makes or 1)
end

-- The level of a craft's character (FRV-12): yours now, another character's as last saved (nil: not known)
function FM.CraftLevel(craft)
    if type(craft) == "table" and craft.other then return craft.charLevel end
    return FM.PlayerLevel()
end

-- A craft's character in its class color ("Bankalt"): another character's, nil for the logged-in one
function FM.CraftCharLabel(craft)
    if type(craft) ~= "table" or not craft.other then return nil end
    local name = craft.charName or craft.char
    if not name then return nil end
    return FM.CharacterLabel and FM.CharacterLabel({ name = name, class = craft.charClass }) or name
end

-- The key of the logged-in character in every per-character record and log line (FRV-35): its first name, as
-- before 1.23; a second character with the same first name on this realm and faction gets its full name. Every
-- key remembers its character's GUID (R.charInfo[key].guid), so no key moves and old records keep theirs: a key
-- without a GUID yet goes to the first of its characters that logs in. Until the GUID and the saved data can be
-- read, the first name
local charKey
function FM.PlayerName()
    if charKey then return charKey end
    local first = FM.PlayerFirstName()
    local guid = PlayerGUID()
    local r = FM.db and FM.R()
    if not (guid and r) then return first end
    if type(r.charInfo) ~= "table" then r.charInfo = {} end
    local info = r.charInfo
    for key, e in pairs(info) do
        if type(e) == "table" and e.guid == guid then
            charKey = key
            return key
        end
    end
    local key = first
    local taken = info[first]
    if type(taken) == "table" and taken.guid and taken.guid ~= guid then
        -- the first name belongs to another character: the full name (without a surname they stay together)
        local full = FM.PlayerFullName()
        if not full or full == first then
            charKey = first
            return first
        end
        key = full
    end
    -- a record of this key from before the GUID could be read keeps what it holds
    if type(info[key]) == "table" then info[key].guid = guid else info[key] = { guid = guid } end
    -- a full-name key notes when it began: what this character logged under its first name is older (Ledger mail)
    if key ~= first and not info[key].since then info[key].since = FM.Now() end
    charKey = key
    return key
end

-- The logged-in character's first name and surname as Blizzard joins them (Camelot's NameUtil), the way AceDB
-- keys a character; the first name alone without a surname, nil while it cannot be read
function FM.PlayerFullName()
    local read = UnitNameUnmodified or UnitName
    if not read then return nil end
    local name, surname = read("player")
    if FM.IsSecret(name) or FM.IsSecret(surname) or type(name) ~= "string" or name == "" then return nil end
    if type(surname) ~= "string" or surname == "" then return name end
    local consts = Constants and Constants.CharacterNameSeparatorConsts
    local separator = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR or " "
    return name .. separator .. surname
end

-- One event frame for the whole AddOn. FM.On(event, handler) adds a handler; deferRegister = true
-- only stores it (FM.RegisterEvent turns it on later). Unknown events are ignored: the Forever client
-- does not have every retail event.
local eventFrame = CreateFrame("Frame")
local handlers = {}
FM.eventFrame = eventFrame

function FM.RegisterEvent(event)
    pcall(eventFrame.RegisterEvent, eventFrame, event)
end

function FM.UnregisterEvent(event)
    pcall(eventFrame.UnregisterEvent, eventFrame, event)
end

function FM.On(event, handler, deferRegister)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
    end
    list[#list + 1] = handler
    if not deferRegister then
        FM.RegisterEvent(event)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            local handler = geterrorhandler and geterrorhandler()
            if handler then handler(err) end
        end
    end
end)

-- A character's key and settings scope (FRV-228, FRV-254) are found at PLAYER_LOGIN, never earlier (this handler is
-- the first of the AddOn's, so the other files' login handlers read the values of its scope): a character of before
-- 1.75 gets its scope at its first login, whether or not the marketplace is opened. While its GUID cannot be read
-- yet, a later read finds it
FM.On("PLAYER_LOGIN", function()
    loggedIn = true
    FM.SettingsScope()
end)
