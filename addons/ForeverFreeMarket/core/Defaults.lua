local _, FM = ...

-- The settings: every one's default (FM.DEFAULTS: a new setting starts here), their ranges and choices, the pairs of a %
-- and an amount with their rules, and the settings that are gone

local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor

FM.CoreParts = {} -- the files that came out of core/Core.lua share their top-level locals here (FRV-1072)
local CP = FM.CoreParts

FM.DEFAULTS = {
    marketEnabled = true, -- "Enable marketplace" (FRV-253): the market table opens and plans; off, it never opens and
                          -- nothing of it runs (the scans, the logs, the tooltips and Auctionator's prices go on)
    sniperEnabled = true, -- "Enable sniper" (FRV-253): the sniper window opens and searches; off, it never opens
    autoDeepScan = true, -- run a deep (replicate) scan when the AH opens and the 15 min cooldown is over
    rescanWhileOpen = true, -- and again every 15 min while the AH stays open
    feedAuctionator = true, -- write our prices into Auctionator's price database on every refresh of our data
    tooltip = true, -- the AH price line (where Auctionator leaves none) and the cost section on item tooltips
    disenchantTooltip = false, -- its child "Show disenchant value" (FRV-550): also on a character without Enchanting
    disenchantMode = "optimized", -- "Disenchanting" (FRV-1299): how much less than selling the piece still counts as even, the
                                  -- line's color (trade/Disenchant.lua): "optimized", "profit" or "leveling"
    disenchantDrops = true, -- "Show what it can give" (FRV-1299): a line per material; off, only while Shift is held
    chatSummary = true, -- "Chat lines for automatic scans" (FRV-595): one line per scan that started by itself, the feed
                        -- import and Auctionator's scan; a scan you start prints its lines either way
    chatLogin = true, -- "Chat line at login with the keys" (FRV-595); a key taken from another action always says so
    -- what happens by itself at the AH (FRV-596, Settings > General > At the Auction House)
    undercutOnOpen = true, -- "Undercut scan when the AH opens" (ui/AuctionsCancel.lua)
    flipCheck = true, -- "Check the plan's flips at the AH" (FRV-729, scan/FlipCheck.lua FM.FlipCheckTick)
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
    tableProfitPct = 10, -- picks: "Profit [P] %": a pick earns at least P % of what one unit costs you per item (FRV-126),
                         -- a craft sold per auction also by what a unit of its batch is expected to bring (FRV-957)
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
    -- Filters dialog, FRV-587): an item you list is left out once your auctions of it reach every ticked threshold (or
    -- one of them, tableListedLogic); one not ticked is ignored
    tableListedCountOn = true, -- at least this many units (listedCount)
    tableListedValueOn = false, -- worth at least this much (listedValue)
    tableListedShare8On = true, -- at least this share of its C/8h (listedShare8)
    tableListedShare24On = false, -- at least this share of its C/24h (listedShare24)
    tableListedLogic = "all", -- with several ticked: "all" must be reached, or "any" one of them (settings, Picks tab, FRV-1087)
    tableFirstPct = 2, -- picks: a commodity without sales of yours plans a first batch of at most this share of C/24h, in percent
    tableTimePct = 2, -- craft materials: buying one you can craft may cost this many % more per second of crafting it saves (FRV-69)
    tableMatRefHours = 8, -- craft materials: one bought on the AH costs at least the average cheapest price of others of
                          -- the last 8 hours (FRV-196, FM.BatchRef; 0 = the latest scan alone)
    tablePicksLock = false, -- "Auto-refresh" on, on every tab that computes (FRV-673; off by default until 1.235,
                            -- FRV-1080). The key and its values are those of Picks' own "Lock plan after refresh" (until
                            -- 1.58; true = off, FM.AutoRefresh), so a saved choice keeps its behaviour
    -- what computes by itself while "Auto-refresh" is on (Settings > General > "Auto-refresh triggers", FRV-721;
    -- FM.AUTO_TRIGGERS): new AH data, a changed filter, your recipes and data loaded late (FRV-1080, the maintainer's own;
    -- the defaults of earlier versions and their one-time change: FM.MigrateAutoTriggers)
    tableAutoScan = true, tableAutoFeed = true, tableAutoMail = false, tableAutoLogin = false, tableAutoInputs = true,
    tableAutoBuy = false, tableAutoCraft = false, tableAutoAuctions = false, tableAutoStock = false,
    tableAutoRecipes = true,
    -- what computes without a new plan (1.226, FRV-950; until then with Auto-refresh on in any case)
    tableAutoCharacter = false, tableAutoLate = true,
    tablePicksLockManual = true, -- picks: "Keep edits" ("Lock manual plan changes" until 1.58): a new plan keeps the
    -- amounts you set (FRV-188)
    tablePicksHideMinutes = 120, -- picks: "Hide plan for" (Settings > Picks, FRV-627): how long "Hide plan from Picks"
                                 -- keeps an item out of the picks, in minutes (FM.HIDE_PICK_MINUTES)
    tablePicksHideDone = true, -- picks: "Hide completed plans automatically" (Settings > Picks, FRV-626): a completed
                               -- pick leaves at the next new plan
    tableShiftTips = true, -- market table and Auction House pages: tooltips of buttons, tabs, inputs, dropdowns and
                           -- checkboxes only while Shift is held (FRV-155, FRV-186, FRV-937); false = all on plain hover
                           -- (the default from 1.164 to 1.223; a saved one stays)
    tableSellLength = "auto", -- "Selling tab length" (FRV-599): what the Sell tab's Length starts at, "auto" (the longest
                              -- that earns its deposit; FM.SellListing), "2", "8" or "24" hours
    tableSellBid = false, -- "Starting bid on the Selling tab" (FRV-810): the post bar has a Bid box for an item sold per auction
    tableSellCheck = true, -- "Check price before selling at a loss" (FRV-1232): the post bar's button reads "Check price" for a
                           -- price it filled in that is under what the units cost (ui/sell/Post.lua Doubt)
    ahKey = "SPACE", -- "Action key at the AH" (FRV-505, ui/ah/ActionKey.lua): a key as the bindings name it, "NONE" = off
    recipeLine = true, -- "Show cost and profit in the profession window" (FRV-499, FRV-939, ui/RecipeLine.lua)
    -- Settings > Tooltips (FRV-546): the marketplace's row tooltips, account-wide (ui/RowTips.lua FM.RowTipView)
    rowTips = true, -- "Enable row tooltips": off, no row tooltip on any tab (a sticky window still opens)
    rowTipSections = {}, -- [tabId][sectionId] = true / false: only the switches you changed; a missing one reads the
                         -- default of ui/RowTips.lua FM.ROW_TIP_TABS
    clicks = {}, -- [action id] = binding ("CTRL-BUTTON1", "NONE"): the clicks you changed (Settings > General >
                 -- Keybinds, FRV-709); a missing one reads its default in core/Clicks.lua FM.CLICK_ACTIONS
    rowTipMaterialNotes = true, -- "Extended Materials tooltip": the grey notes under the material lines
    rowTipResultMore = false, -- "Extended Result tooltip": PPG, craft time, the max and min. prices in Result per craft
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
    ahRightClick = "sell", -- "Right-click an item while the AH is open" (FRV-1239): "sell" (into Selling) or "blizzard" (its Sell page)
    -- Settings > Tabs > Tab buttons (FRV-332): the tab buttons' size and their labels' font, "tiny", "small", "medium"
    -- (today's look), "large" or "giant" (ui/table/Tabs.lua TAB_STRIP.sizes; a font too large for its tab is never drawn)
    tableTabSize = "medium",
    tableTabFont = "medium",
    -- Items (FRV-328): the list it shows, "all" (every item with prices), "watch", "favs" or "ignored"
    tableItemsList = "all",
    -- Learn (FRV-539): the list it shows, "learn" (its recipes) or "levelup" (the route to a skill, ui/LevelUp.lua);
    -- Level up's Target skill (levelUpTarget, nil: the profession's cap), Sell products to vendors only (levelUpVendorOnly) and the profession
    -- chosen there (levelUpProf, FRV-1260) are saved the same way, nil until set
    tableLearnList = "learn",
    -- Level up's mode (FRV-629), how the route is picked: "profitable", "cheapest", "balanced" or "fastest"
    -- (trade/Leveling.lua FM.LEVEL_MODES)
    levelUpMode = "cheapest",
    -- its lengths and options (Settings > Learn > Level up): the fewest crafts of one item before the next, the crafts after which
    -- every recipe is compared again, that number under skill 75 (FRV-1338), the recipes listed per span (FRV-1339)
    levelUpMin = 15,
    levelUpUsual = 30,
    levelUpUsualLow = 50,
    levelUpOptions = 3,
    -- Favorites and Ignored (FRV-207): the view of each, "market" (Marketplace, their market table) or "gear" (Gear, their
    -- gear with the Upgrades tab's columns), the dropdown left of Refresh
    favoritesView = "market",
    ignoredView = "market",
    -- the Buy tab (FRV-97, ui/buy/), for the account: the list it shows ("plan", "flips", "disenchant", "favs", "watch", "selection"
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
    -- sniper: Settings > Sniper > Vendor items (trade/VendorSnipe.lua): "Add vendor items to sniper" (FRV-1319), what it may pay
    -- above the vendor's price (a pair as the thresholds'; neither checked: the vendor's price), "Only snipe selected vendor
    -- items" and its list { [item key] = true } (FRV-1320)
    snipeVendor = true, snipeVendorPctOn = false, snipeVendorPct = 10, snipeVendorAmountOn = true, snipeVendorAmount = 100,
    snipeVendorLogic = "higher", snipeVendorOnly = false, snipeVendorList = {},
    -- the items removed from Selling (FRV-1342, trade/ItemLists.lua): { [item key] = true }
    sellRemoved = {},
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
    -- Level up's lengths and options (FRV-1338, FRV-1339)
    levelUpMin = { 1, 100 }, levelUpUsual = { 1, 300 }, levelUpUsualLow = { 1, 300 }, levelUpOptions = { 1, 5 },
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
    -- and above a vendor's price (FRV-1319)
    snipeVendorPct = { 0.1, 999, 1 }, snipeVendorAmount = { 0, 999 * 10000 + 9999 },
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
    tableListedLogic = { all = true, any = true },
    tableMinCraftLogic = FM.MIN_LOGIC, tableMinFlipLogic = FM.MIN_LOGIC,
    snipeOfferChannel = CHANNEL_SET, snipePurchaseChannel = CHANNEL_SET, snipeVendorLogic = FM.MIN_LOGIC,
    tableSellLength = { auto = true, ["2"] = true, ["8"] = true, ["24"] = true },
    dateFormat = { auto = true, mdy = true, dmy = true, ymd = true },
    ahOpensOn = { blizzard = true, buy = true, sell = true, auctions = true },
    ahRightClick = { sell = true, blizzard = true },
    disenchantMode = { optimized = true, profit = true, leveling = true },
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

CP.REMOVED_SETTINGS = REMOVED_SETTINGS
