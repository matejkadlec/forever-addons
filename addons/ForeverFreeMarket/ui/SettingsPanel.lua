local _, FM = ...

-- Settings page: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Free Market
-- Shares the "Jim's Forever AddOns" parent category with the other Forever AddOns.
--
-- One page with tabs (FRV-255; until then one long column of options): a header on every tab (the title with the
-- version, the one-line description, Defaults and Settings scope at the top right), Blizzard's top tabs under it
-- (General, Marketplace, Picks, Sniper, Watchlist, Tabs (FRV-330: which tabs the marketplace shows), Tooltips (FRV-546:
-- what each tab's row tooltip shows), About; the tab used last comes back for the session), and on each tab
-- groups in thin bordered boxes with a gold header (Tabs and Tooltips: each in its tab group's color). Labels are short, the explanations are the tooltips; an option
-- that depends on another is indented under it and greyed while it is off, a part that is off (FRV-253) greys its
-- controls. Percentages and hours are sliders with a value box, money is gold, silver and copper boxes; every control
-- shows its value. A tab taller than the page scrolls (each tab its own ScrollFrameTemplate).

local CreateFrame = CreateFrame
local string_format = string.format
local math_floor = math.floor
local tostring = tostring
local tonumber = tonumber
local ipairs = ipairs
local pairs = pairs
local type = type

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Free Market"
local CHILD_DESCRIPTION = "Auction House logger, marketplace and sniper"
local REPORT_URL = "https://github.com/matejkadlec/forever-addons/issues"
local AUTHOR_LINE = "Author: Matej Kadlec (Jim Morioriarty)" -- the About card's first line (FRV-331)

-- The page's geometry: the canvas is about 665 x 600 px (Blizzard_SettingsPanel.xml); the tabs' content starts under
-- the header and the tab row, each tab's scroll bar takes 16 px at its right
local CONTENT_W = 649      -- a tab's content: the canvas less the scroll bar, until the scroll frame has its size
local CONTENT_TOP = -92    -- where the tabs' scroll frames start
local LINE_ABOVE = 1       -- the 1 px line under the tab row: its bottom edge this far above CONTENT_TOP
local GROUP_X = 12         -- a group's box from the content's edges
-- The gap above and under a group's gold header (FRV-331): from the line under the tab row to a tab's first header, and
-- from a header to its box's border line, one value on every tab. A header is GameFontNormal (12 px); the box's border
-- line is 3 px inside it (UI-Tooltip-Border at edgeSize 16, measured from the texture), so the header's top is
-- HEAD_H + HEAD_GAP - BORDER_INSET = 18 above its box
local HEAD_H = 12
local HEAD_GAP = 9
local BORDER_INSET = 3
local GROUP_HEAD = HEAD_H + HEAD_GAP - BORDER_INSET -- a header's top to its box's top
local FIRST_HEAD_Y = LINE_ABOVE - HEAD_GAP -- a tab's first header in its content: HEAD_GAP under the line
local GROUP_GAP = 12       -- between a box and the next group's header
local PAD = 10             -- inside a box, above its first row and under its last
local CHECK_ROW = 26       -- a checkbox row
local VALUE_ROW = 32       -- a row of a label and its input, dropdown or slider
local CHILD_INDENT = 20    -- an option that depends on the one above it
local COL2_X = 320         -- the second column of checkboxes in a box
local CONTROL_X = 300      -- where a row's input, dropdown or slider starts in a box
local SLIDER_W = 160
local SLIDER_SAVE_DELAY = 0.3 -- a slider's value is saved once it rests: a drag plans the picks once
-- the backdrop of a group: the tooltip's thin border on a dark, see-through ground (Questie's groups)
local GROUP_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local page -- the canvas Settings shows: the header, the tab row and a scroll frame per tab
local tabs = {} -- per tab: { name, button, scroll, content, y }
local current = 1 -- the tab shown: the one used last, for the session (FRV-255)
local checkboxes = {}
local inputs = {}
local dropdowns = {}
local infoText
local keyTexts = {} -- "key: U" right of Open marketplace and Open sniper (FRV-587): { text, binding }
local tourButton -- "Start the tour" / "Stop the tour" (FRV-161): its label follows the tour's state
-- the sound pickers (FRV-147: a met price watch's; FRV-560: the sniper's offer and purchase): { dd, key, default }
-- each, their text set by Refresh, not by the menu
local soundPickers = {}
-- the controls that belong to a part (FRV-253: greyed while it is off) or to a checkbox above them (FRV-251):
-- { controls, part, part2, parent, label, texts, fade, checkbox }
local dependents = {}
-- every setting the page shows, [key] = "Tab > Group": what Defaults resets (the tests list them)
local pageKeys = {}
-- the checkboxes of the Tabs tab (FRV-330): { checkbox, tab = a tab's id } or { checkbox, group = a group's id }
local tabChecks = {}
-- the binding buttons of the Keybinds group (FRV-710): { button, id = an action of core/Clicks.lua }, the one that
-- listens for its new click, the group's message line and the frame that catches Esc while one listens
local bindRows = {}
local listening
local bindMessage
local bindKeys
local ahKey = {} -- the row "Action key at the AH" (FRV-505): { button, note, catch = the frame that takes its key, listening }
-- the section checkboxes of the Tooltips tab (FRV-546): each with tipTab and tipSection (ui/RowTips.lua FM.ROW_TIP_TABS)
local sectionChecks = {}

local function GetCategoryID(category)
    if not category then return nil end
    return (category.GetID and category:GetID()) or category.ID
end

local function OpenCategory(category)
    if InCombatLockdown() then
        FM.PrintError("Failed to open the settings: they cannot be opened in combat.")
        return
    end
    if Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(GetCategoryID(category))
    end
end

-- Same shared parent page as ForeverTweaks (created by whichever Forever AddOn loads first)
local function EnsureForeverAddOnsCategory()
    local parentPanel = _G[PARENT_PANEL_NAME]
    if parentPanel and parentPanel.foreverCategory then
        return parentPanel
    end

    parentPanel = CreateFrame("Frame", PARENT_PANEL_NAME)
    parentPanel.foreverEntries = {}

    local title = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 16, -16)
    title:SetText(PARENT_CATEGORY_NAME)

    local subtitle = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 18, -40)
    subtitle:SetText("Settings of the installed AddOns:")

    parentPanel.foreverCategory = Settings.RegisterCanvasLayoutCategory(parentPanel, PARENT_CATEGORY_NAME)
    Settings.RegisterAddOnCategory(parentPanel.foreverCategory)
    return parentPanel
end

local function AddOverviewEntry(parentPanel, category)
    local index = #parentPanel.foreverEntries + 1
    local y = -64 - (index - 1) * 30

    local button = CreateFrame("Button", nil, parentPanel, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 16, y)
    button:SetText(CHILD_CATEGORY_NAME)
    button:SetScript("OnClick", function()
        OpenCategory(category)
    end)

    local description = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("LEFT", button, "RIGHT", 12, 0)
    description:SetText(CHILD_DESCRIPTION)

    parentPanel.foreverEntries[index] = { name = CHILD_CATEGORY_NAME, button = button }
end

---------------------------------------------------------------- texts

-- The two parts' switches (FRV-253), both on by default, read when the tooltip shows: the keys as they are bound now
-- (FRV-585, as the login line names them), and for the marketplace the feed and Auctionator's prices only where they are
-- installed (FRV-432)
local function Ways(binding, command) -- not the "FFM:" button: a part that is off has none (FRV-596)
    local key = FM.BoundKey(binding)
    return (key and key .. ", " or "") .. FM.SLASH_COMMAND .. command
end
local PART_TIPS = {
    market = function()
        local goOn = { "the scans" }
        if FM.FeedInstalled() then goOn[#goOn + 1] = "the feed" end
        goOn[#goOn + 1] = "your logs"
        goOn[#goOn + 1] = "the item tooltips"
        if FM.AuctionatorInstalled and FM.AuctionatorInstalled() then goOn[#goOn + 1] = "Auctionator's prices" end
        local list = table.concat(goOn, ", ", 1, #goOn - 1) .. " and " .. goOn[#goOn]
        return "Off: the marketplace does not open (" .. Ways("FOREVERMARKET_TABLE", "")
            .. ") and plans nothing, the price watches stop, and its options here are greyed. "
            .. list:sub(1, 1):upper() .. list:sub(2) .. " go on."
    end,
    sniper = function()
        return "Off: the sniper window does not open (" .. Ways("FOREVERMARKET_SNIPE", " snipe")
            .. "), the mouse wheel buys nothing at the AH and the marketplace sends nothing to it. Its items and budgets are kept."
    end,
}

-- The setting that writes our prices into Auctionator's price database (FRV-434: on by default, the maintainer's
-- decision, so the tooltip says what it does and how to stop it; FRV-432: greyed without Auctionator, and why)
local function AuctionatorTip()
    local text = "After every " .. FM.IfFeed("deep scan, feed import and search", "deep scan and search")
        .. " of an item its lowest price and the units listed go into Auctionator's price database, so Auctionator stays current without a full scan of its own. On by default; untick it to stop it."
    if not FM.AuctionatorInstalled or FM.AuctionatorInstalled() then return text end
    return FM.AUCTIONATOR_MISSING .. "\n\n" .. text
end

-- Farm's third source (FRV-699, trade/FarmPlayers.lua): greyed without the AddOn, and why
local function DropTablesTip()
    local text = "On (the default): until you have killed a mob 20 times, Farm takes its coins and drops from the kills other players sent to Forever Drop Tables, and its skin until you have 5 of your own; Conf. says \"Players\" there. Learn says how likely a pattern that only drops is, and how long one takes; the row tooltips of Items say which mobs drop an item. Off: Questie's drop rates and your averages, no chances on Learn and no mobs on Items, as without that AddOn. A change counts at the next Refresh of Farm, on Learn and Items at once."
    if FM.FarmPlayersInstalled() then return text end
    return FM.FARM_PLAYERS_MISSING .. "\n\n" .. text
end

-- "Deep scan when the AH opens": how you start one yourself, the button only while it shows (FRV-596)
local function AutoScanTip()
    return "A deep scan of the whole Auction House each time you open it, every 15 minutes at most (the AH allows one per 15 minutes). Off: only when you start one ("
        .. (FM.GetSettings().ahButtons and "FFM: scan at the AH, " or "") .. FM.SLASH_COMMAND .. " scan)."
end

-- "Chat lines for automatic scans" (FRV-595): the feed's and Auctionator's lines only where they are installed (FRV-432)
local function AutoChatTip()
    local more = FM.FeedInstalled() and ", a feed import" or ""
    if not FM.AuctionatorInstalled or FM.AuctionatorInstalled() then more = more .. ", a scan of Auctionator" end
    return "One line when a deep scan that started by itself is saved" .. more
        .. ", and one when closing the Auction House cut such a scan off. Off: none of these. A scan you start yourself and every error print either way (default on)."
end

-- Settings scope (FRV-254): which values the Picks row and this page's plan and row settings use on the logged-in
-- character; the tabs' filters are always its own (FRV-674)
local SCOPE_CHOICES = { { value = "all", text = "All characters" }, { value = "char", text = "This character" } }
local SCOPE_TIP = "All characters (default): this character uses the values every character on All characters shares. This character: its own values. It covers the Picks row, the tabs shown and their size (Tabs) and this page's Min. Craft profit and Min. Flip profit, Picks, material and logic settings, Count my other characters and the sniper's sounds, taskbar flash and price thresholds; the rest of the page is the same on every character. The tabs' filters are always each character's own."
local SCOPE_KEPT = "The other scope's values are kept: switching back brings them back."

-- The long explanations of the inputs and sliders (their labels are short, FRV-255); the ranges are FM.SETTING_RANGE in
-- core/Defaults.lua
local COIN = { "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r" }
local COIN_COPPER = { 10000, 100, 1 }
local INPUT_TIPS = {
    -- Market table (FRV-559): Craft's and Flip's minimum profit per item, a % of what one item costs and / or an amount;
    -- Picks has its own Profit in its row since FRV-126
    tableMinCraftPct = "Craft lists only the crafts that earn at least this % of what one item costs them, per item after the AH cut, while its filter Profitable is checked (unchecked, it lists every craft). 0 to 999 (default 10, checked).",
    tableMinCraftAmount = "Craft lists only the crafts that earn at least this much per item after the AH cut, while its filter Profitable is checked. Silver and copper 0 to 99 (default 0, unchecked).",
    tableMinFlipPct = "Flip lists only the flips that earn at least this % of what one item costs, per item after the AH cut, Vendor flips too. An AH flip earns at least 1s in all, a Vendor flip 10c per item. 0 to 999 (default 10).",
    tableMinFlipAmount = "Flip lists only the flips that earn at least this much per item after the AH cut, its Vendor flips too. Silver and copper 0 to 99 (default 0, unchecked).",
    -- the sniper's offer and purchase sounds (FRV-560)
    snipeOfferGap = "At most one offer sound per item in this many seconds: an item whose offers come and go does not ping at every search. 0: no limit. Whole numbers 0 to 60 (default 1).",
    snipePurchaseGap = "At most one purchase sound per item in this many seconds: a purchase in several steps sounds once. Counted apart from the offer sound. 0: no limit. Whole numbers 0 to 60 (default 1).",
    -- the windows' scale (FRV-597, ui/Layers.lua)
    scaleMarket = "How large the marketplace is, with its own windows (filters, sticky tooltips, item history, help, price watch). Never larger than the screen holds. Whole numbers 70 to 130 (default 100).",
    scaleSniper = "How large the sniper window is. Never larger than the screen holds. Whole numbers 70 to 130 (default 100).",
    -- Picks: a pick plans at most this share of what circulates of the item in 24h (C/24h), your listings included
    tableCircPct = "C/24h: the units of an item that leave the AH in 24 hours. A pick lists at most this share of them, what your characters already list included. 1 to 100 (default 25).",
    -- Picks: a commodity without sales of yours plans a first batch of at most this share of its C/24h (FRV-71)
    tableFirstPct = "A stackable item you have no sales of starts small: its first pick makes at most this share of the units that leave the AH in 24 hours (C/24h). 1 to 10 (default 2).",
    -- Craft materials: one bought on the AH costs at least its average cheapest price of these hours (FRV-196)
    tableMatRefHours = "A material bought on the AH costs at least the average of its cheapest price over these hours, so the few cheap units of one scan do not make a craft look good. 0: the latest scan alone. 0 to 24 (default 8).",
    -- Craft materials: buying a material you can craft saves its crafting time, so it may cost a little more (FRV-69)
    tableTimePct = "How much dearer buying a material you could craft may be, for each second of crafting that buying saves. At 2, a craft of 3 seconds allows 6%. 0: always the cheaper way. 0 to 20 (default 2).",
    -- the Watchlist tab (FRV-145, trade/Watch.lua)
    watchMinUnits = "The price that counts is that of the Nth cheapest unit of others, so a single cheap unit does not trip Drops to. For new watches: each keeps its own, set in its dialog. 1 to 999 (default 1).",
    watchChangePct = "A new price watch's Changes by, in percent. Each watch keeps its own, set in its dialog. Whole numbers 1 to 999 (default 10).",
    watchQuietMin = "At most one notification per price watch in this many minutes, also after it was met and re-armed; it holds for every watch. 0: no quiet time. Whole numbers 0 to 999 (default 60).",
}

-- How the % and the amount of the Picks row's Invest and Profit combine with both boxes checked (FRV-126): one dropdown
-- each, its choices named by their outcome (FRV-585; "Either must apply" / "Both must apply" until 1.163)
local LOGIC_CHOICES = {
    tableInvestLogic = { { value = "either", text = "The larger budget" }, { value = "both", text = "The smaller budget" } },
    tableProfitLogic = { { value = "either", text = "One is enough" }, { value = "both", text = "Both are needed" } },
}
-- The settings page's own pairs (FRV-558, FRV-559; FM.MIN_LOGIC): "When both are checked:" with the verb of the pair,
-- "Add higher value" (a price threshold) or "Min. higher value" (a minimum profit)
local function PairChoices(verb)
    return { { value = "higher", text = verb .. " higher value" }, { value = "lower", text = verb .. " lower value" },
        { value = "sum", text = verb .. " sum of values" } }
end
local MIN_TIP = "With both boxes checked: Min. higher value (default) keeps only rows that earn both, so the higher of the two is the minimum; Min. lower value keeps rows that earn either; Min. sum of values needs the % and the amount added together."
local THR_TIP = "With both boxes checked: Add higher value (default) adds the larger of the two, Add lower value the smaller, Add sum of values both."
-- Price thresholds (FRV-558): the tooltips of a section's controls
local THR_GLOBAL_TIP = "Checked: snipes from this tab use the Global section's settings; this section's own are greyed and kept."
local THR_DYNAMIC_TIP = "Checked (the default): a pick's AH purchases go to the sniper at the highest price at which the pick still earns your Profit minimum, never under the plan's \"up to\" and at most 1.5 times it. Unchecked: the % and the amount below."
local THR_PCT_TIP = "Adds this % of the table's price to the price sent to the sniper, rounded up to a whole copper. 0.1 to 999, one decimal."
local THR_AMOUNT_TIP = "Adds this amount to the price sent to the sniper."
-- The sections' names, with the lists that use them
local THR_NAMES = { Global = "Global", Picks = "Picks", Craft = "Craft", Learn = "Learn (Level up too)", Flip = "Flip",
    Items = "Items (Watchlist, Favorites, Ignored)" }
local CHANNEL_TIP = "The game's sound channel the sound plays on, with that channel's volume in the game's Sound settings: Sound Effects (default), Music, Ambience, Dialog or Master. A channel you muted stays silent."
-- the inputs' tooltips of every section
for _, section in ipairs(FM.SNIPE_THR_SECTIONS) do
    INPUT_TIPS["snipeThr" .. section.id .. "Pct"] = THR_PCT_TIP
    INPUT_TIPS["snipeThr" .. section.id .. "Amount"] = THR_AMOUNT_TIP .. " Silver and copper 0 to 99."
end

local LOGIC_TIPS = {
    tableInvestLogic = "With both boxes of Invest checked in the Picks row. The smaller budget (default): the plan stays within the % of your gold and within the amount. The larger budget: within at least one of the two.",
    tableProfitLogic = "With both boxes of Profit checked in the Picks row. One is enough (default): a pick passes when it earns the % per item or the amount per pick. Both are needed: it must earn both.",
}
-- Which layer the Marketplace and the Sniper window show in (FRV-219, ui/Layers.lua): one dropdown each
local PRIORITY_TIPS = {
    windowMarket = "Where the Marketplace window sits among the others. Its own windows (item history, sticky tooltips, filters) stay above it.",
    windowSniper = "Where the Sniper window sits among the other windows.",
}
local PRIORITY_CHOICES_TIP = "Standard (default): like the game's own windows, the one you click comes to the front. Above the game's windows: always above them. Above all windows: above everything but menus and tooltips."
local PRIORITY_NOTE = "Same priority: the window you clicked last is on top."
local RESET_PLACES_TIP = "Every window of Forever Free Market opens where it does on a new install, the sniper at the Auction House's edge; the open ones move there now. Sizes and settings stay."

-- What the Sell tab's Length starts at (FRV-599, FM.SellLength)
local SELL_LENGTH_CHOICES = { { value = "auto", text = "Automatic" }, { value = "2", text = "2 hours" },
    { value = "8", text = "8 hours" }, { value = "24", text = "24 hours" } }
local SELL_LENGTH_TIP = "The auction length Selling starts every post with; the post bar can still change it for one post. Automatic (default): 2 or 8 hours, the one that leaves more: 2 when what a sale earns is small against the deposit an unsold listing loses, else 8; an item on the Picks tab starts with its pick's. 24 hours only when you choose them. The picks, Min. price and the Expected result do not follow this setting."

local SELL_BID_TIP = "On: the post bar of Selling has a Bid box for an item sold per auction (gear, recipes, anything that does not stack). The price stays its buyout, and buyers can also bid from this amount up. Empty, the auction has a buyout only. Off (the default): no box, every post has a buyout only."

-- "Open the Auction House on" (FRV-809): its choices, why one is greyed, and what its tooltip says of the choice as it is
local AH_OPEN_CHOICES = { { value = "blizzard", text = "Blizzard's Buy" }, { value = "buy", text = "Buying" },
    { value = "sell", text = "Selling" }, { value = "auctions", text = "Cancelling" } }
local function AHOpenBlocked(id)
    if id == "blizzard" or not FM.TableTabChecked or FM.TableTabChecked(id) then return nil end
    return "Off in Settings > Tabs"
end
local function AHOpenTip()
    local text = "The page the Auction House window shows each time you open it. Blizzard's Buy (the default) is the game's own."
    if FM.UseAuctionatorTabs() then
        return text .. "\n\nGreyed while Auctionator's tabs are used: Auctionator has its own option for the tab it opens on."
    end
    for _, choice in ipairs(AH_OPEN_CHOICES) do
        if choice.value == FM.GetSettings().ahOpensOn and AHOpenBlocked(choice.value) then
            return text .. "\n\n" .. choice.text .. " is off in Settings > Tabs: the window opens on Blizzard's Buy until it is on again."
        end
    end
    return text
end

-- The order of every date (FRV-600, FM.FormatDate)
local DATE_CHOICES = { { value = "auto", text = "Automatic" }, { value = "mdy", text = "MM/DD/YYYY" },
    { value = "dmy", text = "DD.MM.YYYY" }, { value = "ymd", text = "YYYY-MM-DD" } }
local DATE_TIP = "How Forever Free Market writes a date in its windows, tooltips and chat lines. Automatic (default): the game's own order, month first, or day first on a British English client. Times and month names stay."

-- The sniper's max units (FRV-506): the requirement's tooltip, "After adding an item without a plan to the sniper" with
-- its choices (the third greyed while the requirement is on, with why) and the footnote under it
local REQUIRE_UNITS_TIP = "On (the default): an item without max units is not searched or bought, its row says \"set max units\". So no item spends the whole budget by mistake. Off: an item without them buys whatever the budget allows."
local NO_PLAN_CHOICES = {
    { value = "dialog", text = "Ask for its max units" },
    { value = "focus", text = "Add it and put the cursor in its max units box" },
    { value = "none", text = "Add it without max units*" },
}
local NO_PLAN_TIP = "For an item sent to the sniper without a number of units: from a row of Craft, Learn or Items, or a price watch's Snipe at. Ask for its max units (default): a small window asks, Enter adds it, Esc adds nothing."
local NO_PLAN_LOCKED = "Turn off \"Every sniped item needs max units\" first."
-- a saved "Add it without max units" while the requirement is on (FRV-586): kept, not used
local NO_PLAN_KEPT = "Your choice \"Add it without max units\" is kept, but not used while \"Every sniped item needs max units\" is on."
local function NoPlanKept()
    return FM.SnipeUnitsRequired() and FM.GetSettings().snipeNoPlan == "none"
end
local NO_PLAN_NOTE = "*Highly not recommended. A single item can waste your entire budget unintentionally. Only select if you know what you are doing."

-- The settings of the Watchlist tab (FRV-145, FRV-147, FRV-151): no input of the picks plan
local WATCH_KEY = { watchChat = true, watchText = true, watchSound = true, watchSoundKit = true, watchFlash = true,
    watchMinUnits = true, watchChangePct = true, watchQuietMin = true, watchLiveCheck = true }
local WATCH_CHANNELS_NOTE = "Once per check; held back in combat and after a loading screen."

-- The filters of the Craft and Flip lists set here (Hide outlier rows, Min. Craft profit and Min. Flip profit, FRV-559): a
-- change starts both at their first row (FRV-360, ui/table/Render.lua FM.TableFromTop)
local LIST_FILTER_KEY = { tableNoOutliers = true }
for _, prefix in ipairs({ "tableMinCraft", "tableMinFlip" }) do
    for _, field in ipairs({ "PctOn", "Pct", "AmountOn", "Amount", "Logic" }) do LIST_FILTER_KEY[prefix .. field] = true end
end
local function ListFilterChanged(settingKey)
    if LIST_FILTER_KEY[settingKey] and FM.TableFromTop then FM.TableFromTop("latest", "flips") end
end

-- The Tabs tab (FRV-330): what each tab of the marketplace holds is its checkbox's tooltip, from the help source
-- (FM.GUIDE.tabs, core/Guide.lua; FRV-448); the notes of the Auction House group and of the last tab on outside it (its
-- checkbox greyed)
local TAB_PAGE_NOTE = "A tab of the Auction House window." -- (FRV-806, FRV-808)
local GROUP_PAGE_NOTE = "They are tabs of the Auction House window."
-- "Use Auctionator tabs on the auction house" (FRV-807): why the group is greyed, and the option's own tooltip
local TAB_AUCTIONATOR_NOTE = "Auctionator's tabs are used instead: uncheck \"Use Auctionator tabs on the auction house\" to choose again."
local function AuctionatorTabsTip()
    local text = "Checked: the Auction House window shows Auctionator's tabs in place of this group's, and a click on a row searches on its Shopping tab. Unchecked (the default): Forever Free Market's tabs show and Auctionator's are hidden, unless this group has none on."
    if FM.AuctionatorInstalled and FM.AuctionatorInstalled() then return text end
    return text .. "\n\n" .. FM.AUCTIONATOR_MISSING
end
local TAB_LAST_NOTE = "One tab outside the Auction House group always stays on, and this is the last one: turn another tab on first."
local GROUP_LAST_NOTE = "One tab outside the Auction House group always stays on, and the last ones on are in this group: turn a tab of another group on first."
local TAB_COL_W = 130 -- the tabs of a group side by side under its checkbox
-- Tab buttons (FRV-332): the tooltips of Tab size and Font size
local TAB_SIZE_TIP = "How large the marketplace's tab buttons are: their height and padding (default Medium). A size whose tabs would not fit the window is greyed; turning more tabs on steps a size too wide down to the largest that fits."
local TAB_FONT_TIP = "How large the labels of the tab buttons are (default Medium). A font too large for the tab size is greyed; a smaller tab size steps the font down, a larger one does not raise it again."
local SOUND_MENU_HEIGHT = 400 -- the sound list scrolls (the game has about 900 sounds)
local HOVER_PREVIEW_DELAY = 0.35 -- resting the mouse on a sound plays it after this long

---------------------------------------------------------------- values

-- A box's text with its cursor at the start (FRV-251): a box filled while its page has no size yet (the first refresh
-- at load, before Settings gives the canvas a parent) stays scrolled and shows nothing until you type in it
-- (docs/forever-api-notes.md, input boxes on canvas pages)
local function ShowText(box, text)
    box:SetText(text)
    box:SetCursorPosition(0)
end

-- A setting's value in use: the saved one, else the default
local function ValueOf(settingKey)
    return tonumber(FM.GetSettings()[settingKey]) or tonumber(FM.DEFAULTS[settingKey]) or 0
end

-- After a change of the settings the plan or the windows read: the item tooltips (FM.dataVersion), the price watches, and
-- the market table, whose rows and plan have the new value with the next pass (Refresh glows until then, FRV-673, or the
-- trigger "Filters changed" starts it, FRV-721)
local function Changed(settingKey)
    -- a window's scale: the windows alone (FRV-597)
    if settingKey == "scaleMarket" or settingKey == "scaleSniper" then
        if FM.LayersApply then FM.LayersApply() end
        return
    end
    FM.ViewChanged() -- the item tooltips' material cost follows the buy or craft rate too
    if WATCH_KEY[settingKey] then
        if FM.WatchChanged then FM.WatchChanged() end
        if settingKey == "watchLiveCheck" and FM.RefreshSnipe then FM.RefreshSnipe() end -- the sniper's banner
        return
    end
    ListFilterChanged(settingKey)
    if FM.RefreshTable then FM.RefreshTable() end
end

-- A changed value of an input, a slider or a dropdown
local function SaveSetting(settingKey, value)
    local settings = FM.GetSettings()
    if value == nil or settings[settingKey] == value then return end
    settings[settingKey] = value
    Changed(settingKey)
end

-- A control greyed or not: its part of the AddOn on (FRV-253; part2: a second part it needs) and the checkbox it depends
-- on checked (FRV-251). Only a checkbox's label gets the grey font (UICheckButtonTemplate has no disabled font); a button,
-- a dropdown and a slider grey their own text when disabled
local function ShowEnabled(d, settings)
    local on = (not d.part or FM.PartEnabled(d.part)) and (not d.part2 or FM.PartEnabled(d.part2))
        and (not d.parent or settings[d.parent] == true) and (not d.needs or d.needs())
    local font = on and "GameFontHighlight" or "GameFontDisable"
    for _, control in ipairs(d.controls) do
        if control.SetEnabled then control:SetEnabled(on) end
        if d.checkbox and control.Text and control.Text.SetFontObject then control.Text:SetFontObject(font) end
        if d.fade then control:SetAlpha(on and 1 or 0.45) end
    end
    if d.label then d.label:SetFontObject(font) end
    for _, text in ipairs(d.texts or {}) do text:SetAlpha(on and 1 or 0.45) end
end

-- A checkbox of the Tabs tab (FRV-330): checked as the marketplace shows its tabs, greyed while it is the last tab (or
-- holds the last tabs) on outside the Auction House group, while the marketplace is off, and in the Auction House group
-- while Auctionator's tabs are used (its choice stays saved)
local function ShowTabCheck(c)
    local checked, locked
    if c.tab then
        checked, locked = FM.TableTabChecked(c.tab), FM.TableTabLocked(c.tab)
    else
        checked, locked = FM.TableGroupChecked(c.group), FM.TableGroupLocked(c.group)
    end
    local on = FM.PartEnabled("market") and not locked and not (c.ah and FM.UseAuctionatorTabs())
    c.checkbox:SetChecked(checked)
    if c.checkbox.SetEnabled then c.checkbox:SetEnabled(on) end
    if c.checkbox.Text and c.checkbox.Text.SetFontObject then
        c.checkbox.Text:SetFontObject(on and "GameFontHighlight" or "GameFontDisable")
    end
end

-- The saved values into every control, except an input you are typing in
local function ShowInputs()
    for _, input in ipairs(inputs) do
        local typing = false
        for _, box in ipairs(input.boxes) do typing = typing or box:HasFocus() end
        if not typing then input.Show() end
    end
end

-- The clicks in use on the Keybinds group's buttons; the one that listens asks for its click
local function ShowBindings()
    for _, row in ipairs(bindRows) do
        row.button:SetText(row == listening and "Click now..." or FM.ClickText(row.id))
        if row.note then
            -- what else the click does on an item (FRV-711), as the game and your AddOns have it now
            local notes = FM.ItemClickNotes and FM.ItemClickNotes(row.id) or {}
            row.note:SetText(notes[1] and FM.COLOR.ORANGE .. "Also: " .. table.concat(notes, "; ") .. "|r" or "")
        end
    end
end

local function Refresh()
    if not page then return end
    if ahKey.Show then ahKey.Show() end
    local settings = FM.GetSettings()
    for _, checkbox in ipairs(checkboxes) do
        if checkbox.settingKey then
            local on = settings[checkbox.settingKey]
            if checkbox.inverted then on = on == false end -- Auto-refresh's key is the old lock's (FM.AutoRefresh)
            checkbox:SetChecked(on and true or false)
        end
        if checkbox.part then checkbox:SetChecked(FM.PartEnabled(checkbox.part)) end
    end
    ShowInputs()
    -- the dropdowns show the saved choice's text
    for _, dd in ipairs(dropdowns) do
        if dd.GenerateMenu then dd:GenerateMenu() end
    end
    -- the sound lists show the saved choice (FRV-147, FRV-560; not generated again: each holds every sound of the game)
    for _, picker in ipairs(soundPickers) do
        if picker.dd.OverrideText and FM.SoundName then
            picker.dd:OverrideText(FM.SoundName(FM.SoundKit(settings[picker.key], picker.default)))
        end
    end
    for _, d in ipairs(dependents) do ShowEnabled(d, settings) end
    ShowBindings()
    for _, c in ipairs(tabChecks) do ShowTabCheck(c) end
    for _, c in ipairs(sectionChecks) do c:SetChecked(FM.RowTipSectionOn(c.tipTab, c.tipSection)) end
    for _, k in ipairs(keyTexts) do
        local key = FM.BoundKey(k.binding)
        k.text:SetText(key and ("key: " .. FM.COLOR.ORANGE .. key .. "|r") or "no key")
    end
    if tourButton and FM.TourButtonLabel then tourButton:SetText(FM.TourButtonLabel()) end
    if infoText and FM.realm then
        local r = FM.realm
        local items = 0
        for _ in pairs(r.items) do items = items + 1 end
        local last = r.last and r.last.t and (FM.FormatAge(FM.Now() - r.last.t) .. " ago") or "never"
        infoText:SetText(string_format("%s\nVersion %s\nRealm: %s\nItems tracked: %s  ·  Last deep scan: %s", AUTHOR_LINE,
            FM.GetVersion and FM.GetVersion() or "?", FM.RealmLabel(), FM.FormatCount(items), last))
    end
end
FM.RefreshSettingsPanel = Refresh

-- The tour's button label after the tour started or stopped (ui/Tour.lua)
function FM.RefreshTourButton()
    if tourButton and FM.TourButtonLabel then tourButton:SetText(FM.TourButtonLabel()) end
end

-- The inputs once more a frame after the page or a tab is shown, now that it has its size (FRV-251: the fallback of
-- docs/forever-api-notes.md for a box that still shows nothing)
local function RefreshInputsLater()
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(0, function()
        if page and page:IsVisible() then ShowInputs() end
    end)
end

---------------------------------------------------------------- tooltips

local function ShowTip(owner, anchor, title, text, note)
    if type(text) == "function" then text = text() end -- a text that depends on what is installed (FRV-432)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:AddLine(title)
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    if note then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
    GameTooltip:Show()
end

local function HideTip() GameTooltip:Hide() end

-- A tooltip on a frame whose template has its own OnEnter / OnLeave (a dropdown, a slider): hooked, not replaced
local function HookTip(frame, title, text, note, anchor)
    if type(frame) ~= "table" or not frame.HookScript then return end
    frame:HookScript("OnEnter", function(self) ShowTip(self, anchor, title, text, note) end)
    frame:HookScript("OnLeave", HideTip)
end

-- A tooltip on a checkbox: its label and its text (also while it is greyed, so it can say why)
local function CheckTip(checkbox, label, tip)
    if not tip then return end
    checkbox:SetScript("OnEnter", function(self) ShowTip(self, nil, label, tip) end)
    checkbox:SetScript("OnLeave", HideTip)
    if checkbox.SetMotionScriptsWhileDisabled then checkbox:SetMotionScriptsWhileDisabled(true) end
end

local INPUT_NOTE = "Enter or click elsewhere to apply, Esc keeps the saved value."

local function InputTip(box, label, settingKey)
    box:SetScript("OnEnter", function(self) ShowTip(self, nil, label, INPUT_TIPS[settingKey], INPUT_NOTE) end)
    box:SetScript("OnLeave", HideTip)
end

---------------------------------------------------------------- groups and rows

-- A group of a tab: its gold header and a thin bordered box under it whose height follows its rows (EndGroup); g.y is
-- where the box's next row starts
local function Group(tab, title)
    local header = tab.content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", tab.content, "TOPLEFT", GROUP_X + 4, tab.y)
    header:SetText(title)
    local box = CreateFrame("Frame", nil, tab.content, "BackdropTemplate")
    box:SetPoint("TOPLEFT", tab.content, "TOPLEFT", GROUP_X, tab.y - GROUP_HEAD)
    box:SetPoint("TOPRIGHT", tab.content, "TOPRIGHT", -GROUP_X, tab.y - GROUP_HEAD)
    if box.SetBackdrop then
        box:SetBackdrop(GROUP_BACKDROP)
        box:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4)
    end
    return { tab = tab, box = box, header = header, title = title, y = -PAD }
end

local function EndGroup(g)
    local height = -g.y + PAD
    g.box:SetHeight(height)
    g.tab.y = g.tab.y - GROUP_HEAD - height - GROUP_GAP
end

local function Keep(g, settingKey)
    pageKeys[settingKey] = g.tab.name .. " > " .. g.title
end

-- A checkbox on the group's next row, or (col 2) right of the one before it. def: key (a setting) or part (a part's
-- switch, FRV-253), label, tip (a text, or a function that returns it when it shows); part / part2: greyed while that
-- part is off; parent: indented under that checkbox and greyed while it is off; needs: greyed while it returns false
-- (another AddOn the option works with is not there, FRV-432); replan: an input of the picks plan; indent: its x
-- under the box's edge (else CHILD_INDENT under a parent); title: its tooltip's title when the label is not one
local function Check(g, def, col)
    local checkbox = CreateFrame("CheckButton", "ForeverMarketSettings_" .. (def.key or def.part), g.box, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    if col == 2 then
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", COL2_X, g.lastY)
    else
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", 10 + (def.indent or (def.parent and CHILD_INDENT or 0)), g.y)
        g.lastY = g.y
        g.y = g.y - CHECK_ROW
    end
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(def.label)
    if def.part and not def.key then
        -- a part's switch (FRV-253): on or off at once, the page follows
        checkbox.part = def.part
        checkbox:SetScript("OnClick", function(self)
            FM.SetPartEnabled(self.part, self:GetChecked())
            Refresh()
        end)
        Keep(g, FM.PART_KEYS[def.part])
    else
        checkbox.settingKey = def.key
        checkbox.replan, checkbox.inverted = def.replan, def.inverted
        checkbox:SetScript("OnClick", function(self)
            local key = self.settingKey
            local settings = FM.GetSettings()
            settings[key] = (self:GetChecked() and true or false) ~= (self.inverted == true)
            FM.ViewChanged() -- refresh tooltip lines
            if self.replan then
                -- the budget option off again: the % goes back within 1 to 100 (FRV-95, FRV-250)
                local most = FM.PicksPctMax and FM.PicksPctMax(settings)
                if most and (tonumber(settings.tableInvestPct) or 0) > most then settings.tableInvestPct = most end
            end
            if WATCH_KEY[key] then
                if FM.WatchChanged then FM.WatchChanged() end
                if key == "watchLiveCheck" and FM.RefreshSnipe then FM.RefreshSnipe() end -- the sniper's banner
            end
            ListFilterChanged(key)
            if key == "ahButtons" and FM.UpdateAHButton then FM.UpdateAHButton() end -- at once (FRV-596)
            -- the items without max units stop or start sniping at once (FRV-506)
            if key == "snipeRequireUnits" and FM.SnipeUnitsRuleChanged then FM.SnipeUnitsRuleChanged() end
            if FM.RefreshTable then FM.RefreshTable() end
            Refresh() -- an option that depends on this one follows (FRV-251)
        end)
        if def.part or def.part2 or def.parent or def.needs then
            dependents[#dependents + 1] = { controls = { checkbox }, part = def.part, part2 = def.part2,
                parent = def.parent, needs = def.needs, checkbox = true }
        end
        Keep(g, def.key)
    end
    CheckTip(checkbox, def.title or def.label, def.tip)
    checkboxes[#checkboxes + 1] = checkbox
    return checkbox
end

-- A checkbox of the Tabs tab (FRV-330), def: tab (a tab's id) or group (a group's id), label, tip, ah (the Auction House
-- group's note in the tooltip); col: the tab's place in its group's row under the group's checkbox (nil: a row of its
-- own). A click turns it on or off at once, the marketplace's tab strip follows; a refused change (the last tab on)
-- shows the saved state again
local function TabCheck(g, def, col)
    local name = "ForeverMarketSettings_Tab_" .. (def.tab or ("group_" .. def.group))
    local checkbox = CreateFrame("CheckButton", name, g.box, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    if col then
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", 10 + CHILD_INDENT + (col - 1) * TAB_COL_W, g.y)
    else
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", 10, g.y)
        g.y = g.y - CHECK_ROW
    end
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(def.label)
    checkbox.tabId, checkbox.groupId = def.tab, def.group
    checkbox:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        if self.tabId then FM.SetTableTabChecked(self.tabId, on) else FM.SetTableGroupChecked(self.groupId, on) end
        if FM.RefreshTable then FM.RefreshTable() end
        Refresh()
    end)
    -- the tooltip, also while greyed: why it cannot be turned off
    checkbox:SetScript("OnEnter", function(self)
        local locked = (self.tabId and FM.TableTabLocked(self.tabId)) or (self.groupId and FM.TableGroupLocked(self.groupId))
        local text = def.tip
        if def.ah then text = text .. " " .. (self.groupId and GROUP_PAGE_NOTE or TAB_PAGE_NOTE) end
        ShowTip(self, nil, def.label, text, def.ah and FM.UseAuctionatorTabs() and TAB_AUCTIONATOR_NOTE
            or locked and (self.tabId and TAB_LAST_NOTE or GROUP_LAST_NOTE) or nil)
    end)
    checkbox:SetScript("OnLeave", HideTip)
    if checkbox.SetMotionScriptsWhileDisabled then checkbox:SetMotionScriptsWhileDisabled(true) end
    tabChecks[#tabChecks + 1] = { checkbox = checkbox, tab = def.tab, group = def.group, ah = def.ah }
    return checkbox
end

-- The label of a value row; the row's control sits at CONTROL_X on its middle
local function RowLabel(g, text, indent)
    local label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", g.box, "TOPLEFT", 16 + (indent or 0), g.y - VALUE_ROW / 2)
    label:SetText(text)
    return label
end

-- x: a row whose sentence runs on after its box starts its control further left (FRV-585)
local function AtControl(g, control, x)
    control:SetPoint("LEFT", g.box, "TOPLEFT", x or CONTROL_X, g.y - VALUE_ROW / 2)
end

-- An input's boxes apply on Enter or when they lose focus (out of range clamped, nothing typed keeps the saved
-- value); Esc shows the saved value again
local function WireInput(input, Parse)
    for _, box in ipairs(input.boxes) do
        box:HookScript("OnEditFocusLost", function()
            if input.restore then
                input.restore = nil
            else
                SaveSetting(input.settingKey, Parse())
            end
            input.Show()
        end)
        box:SetScript("OnEscapePressed", function(self)
            input.restore = true
            self:ClearFocus()
        end)
    end
    inputs[#inputs + 1] = input
    return input
end

-- Greyed with its part (FRV-253) and while def.needs returns false (FRV-558 to FRV-560): the label grey, the boxes and
-- their texts faded
local function PartOf(def, input, label)
    if def.part or def.needs then
        dependents[#dependents + 1] = { controls = input.controls or input.boxes, label = label, texts = input.texts,
            part = def.part, needs = def.needs, fade = true }
    end
end

-- Gold, silver and copper boxes, like the AH's price inputs: one value in copper (input.settingKey); Place anchors the
-- first box; title: the boxes' tooltip title. Returns the last box
local function MoneyBoxes(g, input, Place, title)
    local prev
    for i = 1, 3 do
        local box = FM.NumberBox(g.box, i == 1 and 3 or 2)
        if prev then
            box:SetPoint("LEFT", prev.coin, "RIGHT", 10, 0)
        else
            Place(box)
        end
        box.coin = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        box.coin:SetPoint("LEFT", box, "RIGHT", 2, 0)
        box.coin:SetText(COIN[i])
        InputTip(box, title, input.settingKey)
        input.boxes[i] = box
        input.texts[i] = box.coin
        prev = box
    end
    function input.Show()
        local value = ValueOf(input.settingKey)
        ShowText(input.boxes[1], tostring(math_floor(value / 10000)))
        ShowText(input.boxes[2], tostring(math_floor(value / 100) % 100))
        ShowText(input.boxes[3], tostring(value % 100))
    end
    -- an empty box counts 0; all three empty is no value
    WireInput(input, function()
        local total, any = 0, false
        for i, box in ipairs(input.boxes) do
            local n = tonumber(box:GetText() or "")
            if n then
                any = true
                total = total + n * COIN_COPPER[i]
            end
        end
        return any and FM.SettingClamp(input.settingKey, total) or nil
    end)
    return prev
end

-- A checkbox with its input on the same row (FRV-558, FRV-559): "[ ] Add [1] % to snipes", "[x] [10] % of what one item
-- costs", "[ ] Add [g] [s] [c] to snipes". def: key (the checkbox's setting), valueKey (the input's), money (gold,
-- silver and copper boxes) or a % box with decimals (one decimal place: the box takes a point), label (the text before
-- the input, "" for none), suffix (after it), title (the tooltips' title), tip (the checkbox's), indent, part,
-- checkNeeds / inputNeeds (greyed while they return false: FM.SettingPairLive, FM.SnipeThrLive)
local function PairRow(g, def)
    local checkbox = Check(g, { key = def.key, part = def.part, needs = def.checkNeeds, label = def.label,
        title = def.title, tip = def.tip, indent = def.indent })
    local function Place(box)
        if def.label ~= "" then
            box:SetPoint("LEFT", checkbox.Text, "RIGHT", 8, 0)
        else
            box:SetPoint("LEFT", checkbox, "RIGHT", 4, 0)
        end
    end
    local input = { settingKey = def.valueKey, boxes = {}, texts = {} }
    local last
    if def.money then
        last = MoneyBoxes(g, input, Place, def.title)
        last = last.coin
    else
        local box = FM.NumberBox(g.box, def.decimals and 5 or 3)
        if def.decimals then box:SetNumeric(false) end -- "1.5": a point too
        Place(box)
        InputTip(box, def.title, def.valueKey)
        input.boxes[1] = box
        function input.Show() ShowText(box, tostring(ValueOf(def.valueKey))) end
        WireInput(input, function() return FM.SettingClamp(def.valueKey, box:GetText()) end)
        last = box
    end
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", last, "RIGHT", 4, 0)
    suffix:SetText(def.suffix or "")
    -- the suffix reads with its checkbox's state, the boxes with the input's
    dependents[#dependents + 1] = { controls = {}, texts = { suffix }, part = def.part, needs = def.checkNeeds }
    PartOf({ part = def.part, needs = def.inputNeeds }, input)
    Keep(g, def.valueKey)
    return input
end

-- One box of whole numbers and the text after it (suffix); indent: the label's, under a checkbox
local function BoxRow(g, def)
    local label = RowLabel(g, def.label, def.indent)
    local box = FM.NumberBox(g.box, 3)
    AtControl(g, box)
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", box, "RIGHT", 4, 0)
    suffix:SetText(def.suffix or "")
    InputTip(box, def.label, def.key)
    local input = { settingKey = def.key, boxes = { box }, texts = { suffix } }
    function input.Show() ShowText(box, tostring(ValueOf(def.key))) end
    WireInput(input, function() return FM.SettingClamp(def.key, box:GetText()) end)
    PartOf(def, input, label)
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return input
end

-- "Scale [100] %" right of the window priority on the row before it (FRV-597)
local function ScaleBox(g, dd, def)
    local label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", dd, "RIGHT", 14, 0)
    label:SetText("Scale")
    local box = FM.NumberBox(g.box, 3)
    box:SetPoint("LEFT", label, "RIGHT", 10, 0)
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", box, "RIGHT", 4, 0)
    suffix:SetText("%")
    InputTip(box, def.title, def.key)
    local input = { settingKey = def.key, boxes = { box }, texts = { suffix } }
    function input.Show() ShowText(box, tostring(ValueOf(def.key))) end
    WireInput(input, function() return FM.SettingClamp(def.key, box:GetText()) end)
    PartOf(def, input, label)
    Keep(g, def.key)
    return input
end

-- A percentage or hours (FRV-255): Blizzard's slider with steppers (MinimalSliderWithSteppersTemplate, the one of the
-- Settings window's own sliders) and a box with the value after it, which you can type into; each follows the other.
-- A value from the slider is saved once it rests (SLIDER_SAVE_DELAY), so a drag plans the picks once
local function SliderRow(g, def)
    local label = RowLabel(g, def.label)
    local range = FM.SETTING_RANGE[def.key]
    local slider = CreateFrame("Frame", nil, g.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_W, 20)
    AtControl(g, slider, def.x)
    local box = FM.NumberBox(g.box, 3)
    box:SetPoint("LEFT", slider, "RIGHT", 8, 0)
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", box, "RIGHT", 4, 0)
    suffix:SetText(def.suffix or "%")
    InputTip(box, def.label, def.key)
    HookTip(slider.Slider, def.label, INPUT_TIPS[def.key])
    local input = { settingKey = def.key, boxes = { box }, slider = slider, texts = { suffix }, controls = { slider, box } }
    local setting = false -- true while Show puts the saved value into the slider
    local timer
    -- the slider moved: the box follows at once, the value is saved once the slider rests
    function input.OnSlider(value)
        value = math_floor((tonumber(value) or 0) + 0.5)
        if not box:HasFocus() then ShowText(box, tostring(value)) end
        if setting then return end
        if timer then timer:Cancel() end
        local function Save()
            timer = nil
            SaveSetting(def.key, FM.SettingClamp(def.key, value))
        end
        if C_Timer and C_Timer.NewTimer then
            timer = C_Timer.NewTimer(SLIDER_SAVE_DELAY, Save)
        else
            Save()
        end
    end
    function input.Show()
        local value = ValueOf(def.key)
        setting = true
        if slider.SetValue then slider:SetValue(value) end
        setting = false
        ShowText(box, tostring(value))
    end
    if slider.Init and range then
        slider:Init(ValueOf(def.key), range[1], range[2], range[2] - range[1]) -- a step per whole number
        if slider.RegisterCallback and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Event then
            slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
                input.OnSlider(value)
            end, input)
        end
    end
    WireInput(input, function() return FM.SettingClamp(def.key, box:GetText()) end)
    PartOf(def, input, label)
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return input
end

-- Blizzard's dropdown (WowStyle1DropdownTemplate, as the market table's) at CONTROL_X. kind "logic": LOGIC_CHOICES,
-- saved for the next plan (FRV-126, FRV-673); kind "priority": a window's layer, applied
-- at once (FRV-219, FM.LayersApply); kind "pair": a pair's "When both are checked:" (FRV-558, FRV-559) with def.verb
-- ("Add", "Min."); kind "channel": a sound's channel (FRV-560, FM.SOUND_CHANNELS); def.choices: its own choices
-- (FRV-599, FRV-600). def.tip: the tooltip of all but "logic" and "priority"; def.needs: greyed while it returns false;
-- def.blocked(value): why a choice is greyed, its tooltip then, nil for one that can be picked (FRV-809)
local function DropdownRow(g, def)
    local label = RowLabel(g, def.label, def.indent)
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(def.kind == "priority" and 200 or 150) -- "Above the game's windows"
    AtControl(g, dd)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.GetSettings()[def.key] == value end
            local function SetSelected(value)
                if def.kind == "priority" then
                    FM.GetSettings()[def.key] = value
                    if FM.LayersApply then FM.LayersApply() end
                else
                    SaveSetting(def.key, value)
                end
            end
            local choices = def.choices or LOGIC_CHOICES[def.key]
            if def.kind == "priority" then
                choices = FM.WINDOW_PRIORITIES or {}
            elseif def.kind == "pair" then
                choices = PairChoices(def.verb)
            elseif def.kind == "channel" then
                choices = FM.SOUND_CHANNELS
            elseif def.kind == "hide" then
                choices = {}
                for i, m in ipairs(FM.HIDE_PICK_MINUTES or {}) do choices[i] = { value = m, text = FM.HideTimeText(m) } end
            end
            for _, choice in ipairs(choices) do
                local radio = root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value)
                local why = def.blocked and def.blocked(choice.value)
                if why and radio then
                    if radio.SetEnabled then radio:SetEnabled(false) end
                    if radio.SetTooltip then radio:SetTooltip(function(tooltip) GameTooltip_SetTitle(tooltip, why) end) end
                end
            end
        end)
    end
    if def.kind == "priority" then
        HookTip(dd, def.label, PRIORITY_TIPS[def.key] .. "\n\n" .. PRIORITY_CHOICES_TIP, PRIORITY_NOTE)
    else
        HookTip(dd, def.title or def.label, def.tip or LOGIC_TIPS[def.key])
    end
    -- a greyed dropdown keeps its tooltip, so it can say why
    if dd.SetMotionScriptsWhileDisabled then dd:SetMotionScriptsWhileDisabled(true) end
    dd.settingKey = def.key
    dropdowns[#dropdowns + 1] = dd
    if def.part or def.needs then
        dependents[#dependents + 1] = { controls = { dd }, label = label, part = def.part, needs = def.needs }
    end
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return dd
end

-- Tab size and Font size of the marketplace's tab buttons (FRV-332, ui/table/Tabs.lua): Blizzard's dropdown with the five
-- steps; the one in use is selected, a step that does not fit is greyed with its reason as its tooltip (the menu's
-- buttons keep their motion scripts while disabled). A pick applies at once; a smaller tab size steps the font down
local function TabSizeRow(g, def)
    local label = RowLabel(g, def.label)
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(150)
    AtControl(g, dd)
    local font = def.key == "tableTabFont"
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            if not FM.TableTabSizes then return end -- ui/table/ not loaded (the tests)
            local function IsSelected(id) return (font and FM.TableTabFont() or FM.TableTabSize()) == id end
            local function SetSelected(id)
                local changed
                if font then changed = FM.SetTableTabFont(id) else changed = FM.SetTableTabSize(id) end
                if changed and FM.RefreshTable then FM.RefreshTable() end
                Refresh() -- the other dropdown: a stepped-down font, the fonts the new size holds
            end
            for _, size in ipairs(FM.TableTabSizes()) do
                local radio = root:CreateRadio(size.name, IsSelected, SetSelected, size.id)
                local why
                if font then why = FM.TableTabFontBlocked(size.id) else why = FM.TableTabSizeBlocked(size.id) end
                if why and radio then
                    if radio.SetEnabled then radio:SetEnabled(false) end
                    if radio.SetTooltip then
                        radio:SetTooltip(function(tooltip) GameTooltip_SetTitle(tooltip, why) end)
                    end
                end
            end
        end)
    end
    HookTip(dd, def.label, def.tip)
    dd.settingKey = def.key
    dropdowns[#dropdowns + 1] = dd
    dependents[#dependents + 1] = { controls = { dd }, label = label, part = "market" }
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return dd
end

-- "After adding an item without a plan to the sniper" (FRV-506): Blizzard's dropdown of NO_PLAN_CHOICES, the one in use
-- selected (FM.SnipeNoPlanMode: "Add it without max units" reads as the dialog while max units are required), that
-- choice greyed then with its reason as its tooltip; a pick saves at once. A saved "Add it without max units" is kept
-- through the requirement (FRV-586, the tooltips say so). Its long label takes two lines left of it
local NO_PLAN_X = 270 -- its choices are long
local function NoPlanRow(g, def)
    local label = RowLabel(g, def.label)
    label:SetWidth(NO_PLAN_X - 16 - 8)
    label:SetJustifyH("LEFT")
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(340)
    AtControl(g, dd, NO_PLAN_X)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.SnipeNoPlanMode() == value end
            local function SetSelected(value) FM.GetSettings()[def.key] = value end
            for _, choice in ipairs(NO_PLAN_CHOICES) do
                local radio = root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value)
                if choice.value == "none" and FM.SnipeUnitsRequired() and radio then
                    if radio.SetEnabled then radio:SetEnabled(false) end
                    if radio.SetTooltip then
                        radio:SetTooltip(function(tooltip)
                            GameTooltip_SetTitle(tooltip, NO_PLAN_LOCKED .. (NoPlanKept() and " Your choice of it is kept." or ""))
                        end)
                    end
                end
            end
        end)
    end
    HookTip(dd, def.label, function() return NO_PLAN_TIP .. (NoPlanKept() and ("\n\n" .. NO_PLAN_KEPT) or "") end)
    dd.settingKey = def.key
    dropdowns[#dropdowns + 1] = dd
    dependents[#dependents + 1] = { controls = { dd }, label = label, part = def.part }
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return dd
end

-- A button on the group's next row (x: after the button before it)
local function Button(g, text, width, onClick, x, part, tip)
    local button = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetPoint("TOPLEFT", g.box, "TOPLEFT", x or 14, g.y - 4)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    if tip then
        button:SetScript("OnEnter", function(self) ShowTip(self, nil, text, tip) end)
        button:SetScript("OnLeave", HideTip)
    end
    if part then dependents[#dependents + 1] = { controls = { button }, part = part } end
    return button
end

-- A text of the group, as wide as its box; the row grows with its lines
local function Text(g, text, font, x)
    local fs = g.box:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", g.box, "TOPLEFT", x or 16, g.y - 2)
    fs:SetWidth(CONTENT_W - 2 * GROUP_X - (x or 16) - 14)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    local height = fs.GetStringHeight and fs:GetStringHeight()
    if type(height) ~= "number" or height <= 0 then height = 12 end
    g.y = g.y - height - 4
    return fs
end

-- A sound picker (FRV-147: a met price watch's; FRV-560: the sniper's offer and purchase sounds): Blizzard's dropdown of
-- every SOUNDKIT sound A-Z (ui/WatchAlert.lua FM.SoundList, as ForeverCampFeatures' list), scrolling, centered on y;
-- picking one saves and plays it, resting the mouse on one plays it after a moment; the play button plays the one
-- chosen. Each plays on the picker's sound channel. def: key (its SOUNDKIT key setting), default (the key a missing one
-- plays), channelKey (the channel's setting, nil: the client's default), part, parent (greyed while that switch is
-- off). Its text is the saved choice (a key the client no longer has shows and plays the default)
local function SoundPicker(g, def, y)
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(220)
    dd:SetPoint("LEFT", g.box, "TOPLEFT", CONTROL_X, y)
    local function Preview(key)
        if FM.PreviewSound then FM.PreviewSound(key, def.default, def.channelKey and FM.GetSettings()[def.channelKey]) end
    end
    if dd.SetupMenu and FM.SoundList then
        local hoverTimer
        local function CancelHover()
            if hoverTimer then
                hoverTimer:Cancel()
                hoverTimer = nil
            end
        end
        local function IsSelected(key) return FM.SoundKit(FM.GetSettings()[def.key], def.default) == key end
        local function SetSelected(key)
            CancelHover()
            FM.GetSettings()[def.key] = key
            Preview(key)
            if dd.OverrideText then dd:OverrideText(FM.SoundName(key)) end
        end
        local function OnEnter(_, description)
            CancelHover()
            local key = description:GetData()
            if C_Timer and C_Timer.NewTimer then
                hoverTimer = C_Timer.NewTimer(HOVER_PREVIEW_DELAY, function()
                    hoverTimer = nil
                    Preview(key)
                end)
            end
        end
        dd:SetupMenu(function(_, root)
            for _, sound in ipairs(FM.SoundList()) do
                local radio = root:CreateRadio(sound.name, IsSelected, SetSelected, sound.key)
                radio:SetOnEnter(OnEnter)
                radio:SetOnLeave(CancelHover)
            end
            root:SetScrollMode(SOUND_MENU_HEIGHT)
        end)
    end
    -- the play button: the spellbook's next page arrow, as Camp Features' and the sniper's resume button
    local play = CreateFrame("Button", nil, g.box)
    play:SetSize(24, 24)
    play:SetPoint("LEFT", dd, "RIGHT", 6, 0)
    play:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    play:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
    play:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    play:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    play:SetScript("OnClick", function() Preview(FM.GetSettings()[def.key]) end)
    play:SetScript("OnEnter", function(self) ShowTip(self, nil, "Play the sound") end)
    play:SetScript("OnLeave", HideTip)
    dependents[#dependents + 1] = { controls = { dd, play }, part = def.part, parent = def.parent }
    soundPickers[#soundPickers + 1] = { dd = dd, key = def.key, default = def.default }
    Keep(g, def.key)
    return dd
end

-- The sniper's offer or purchase sound (FRV-560, Settings > Sniper > Purchases): "Enable <kind> sound", and indented
-- under it Sound (the picker), Sound channel and Time between sounds for the same item, greyed while it is off
local function SniperSoundRows(g, kind, label, tip, default)
    local prefix = "snipe" .. kind
    Check(g, { key = prefix .. "Sound", part = "sniper", label = label, tip = tip })
    local soundLabel = RowLabel(g, "Sound", CHILD_INDENT)
    dependents[#dependents + 1] = { controls = {}, label = soundLabel, part = "sniper", parent = prefix .. "Sound" }
    SoundPicker(g, { key = prefix .. "SoundKit", default = default, channelKey = prefix .. "Channel", part = "sniper",
        parent = prefix .. "Sound" }, g.y - VALUE_ROW / 2)
    g.y = g.y - VALUE_ROW
    local on = function() return FM.GetSettings()[prefix .. "Sound"] == true end
    DropdownRow(g, { key = prefix .. "Channel", kind = "channel", label = "Sound channel", indent = CHILD_INDENT,
        part = "sniper", needs = on, tip = CHANNEL_TIP })
    BoxRow(g, { key = prefix .. "Gap", label = "Time between sounds for the same item", suffix = "seconds",
        indent = CHILD_INDENT, part = "sniper", needs = on })
end

-- A pair of Min. Craft profit / Min. Flip profit (FRV-559, Settings > Marketplace > Rows): its heading, "[x] [10] % of
-- what one item costs", "[ ] [g] [s] [c] per item" and "When both are checked:", each input greyed while its box is
-- unchecked, the dropdown while not both are (FM.SettingPairLive)
local function MinProfitRows(g, prefix, heading, what)
    local caption = Text(g, heading, "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "market" }
    local function Live(control) return function() return FM.SettingPairLive(FM.GetSettings(), prefix, control) end end
    PairRow(g, { key = prefix .. "PctOn", valueKey = prefix .. "Pct", label = "", suffix = "% of what one item costs",
        title = what .. ": % of what one item costs", indent = CHILD_INDENT, part = "market", inputNeeds = Live("pct"),
        tip = "Checked: the % of what one item costs is a minimum. With neither box checked there is no minimum." })
    PairRow(g, { key = prefix .. "AmountOn", valueKey = prefix .. "Amount", money = true, label = "", suffix = "per item",
        title = what .. ": amount per item", indent = CHILD_INDENT, part = "market", inputNeeds = Live("amount"),
        tip = "Checked: the amount per item is a minimum. With neither box checked there is no minimum." })
    DropdownRow(g, { key = prefix .. "Logic", kind = "pair", verb = "Min.", label = "When both are checked:",
        title = what, indent = CHILD_INDENT, part = "market", needs = Live("logic"), tip = MIN_TIP })
end

-- One section of Price thresholds (FRV-558, Settings > Sniper): its name, "Use global threshold settings" (all but
-- Global), "Use dynamic snipe thresholds" (Picks), "[ ] Add [1] % to snipes", "[ ] Add [g] [s] [c] to snipes" and "When
-- both are checked:", greyed as FM.SnipeThrLive says
local function ThresholdRows(g, section)
    local id, prefix = section.id, "snipeThr" .. section.id
    local name = Text(g, THR_NAMES[id] or id, "GameFontNormal")
    dependents[#dependents + 1] = { controls = {}, texts = { name }, part = "sniper" }
    local function Live(control) return function() return FM.SnipeThrLive and FM.SnipeThrLive(id, control) end end
    if section.global then
        Check(g, { key = prefix .. "Global", part = "sniper", label = "Use global threshold settings",
            indent = CHILD_INDENT, needs = Live("global"), tip = THR_GLOBAL_TIP })
    end
    if section.dynamic then
        Check(g, { key = prefix .. "Dynamic", part = "sniper", label = "Use dynamic snipe thresholds",
            indent = CHILD_INDENT, needs = Live("dynamic"), tip = THR_DYNAMIC_TIP })
    end
    local title = (THR_NAMES[id] or id) .. ": "
    PairRow(g, { key = prefix .. "PctOn", valueKey = prefix .. "Pct", decimals = true, label = "Add", suffix = "% to snipes",
        title = title .. "% added to snipes", indent = CHILD_INDENT, part = "sniper", checkNeeds = Live("pctOn"),
        inputNeeds = Live("pct"), tip = THR_PCT_TIP })
    PairRow(g, { key = prefix .. "AmountOn", valueKey = prefix .. "Amount", money = true, label = "Add",
        suffix = "to snipes", title = title .. "amount added to snipes", indent = CHILD_INDENT, part = "sniper",
        checkNeeds = Live("amountOn"), inputNeeds = Live("amount"), tip = THR_AMOUNT_TIP })
    DropdownRow(g, { key = prefix .. "Logic", kind = "pair", verb = "Add", label = "When both are checked:",
        title = title .. "both checked", indent = CHILD_INDENT, part = "sniper", needs = Live("logic"), tip = THR_TIP })
end

---------------------------------------------------------------- the tabs

-- Every tab with its groups: first what the AddOn does, then how it looks (Tabs, Tooltips), About last (FRV-587; the
-- tabs are FRV-255's). Watchlist is a tab of its own (nine controls that would make the Marketplace tab scroll); Tabs
-- (FRV-330) shows or hides the marketplace's tabs, Tooltips (FRV-546) chooses what their row tooltips show (eight tabs
-- fit the strip, a ninth would not). Inner numbers of a rule stand in the tab's last group, Advanced
local TAB_NAMES = { "General", "Marketplace", "Picks", "Sniper", "Watchlist", "Tabs", "Tooltips", "About" }

-- "key: U" right of a button of the page: the key bound to it now; Refresh fills it
local function KeyText(g, button, binding)
    local text = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetPoint("LEFT", button, "RIGHT", 8, 0)
    keyTexts[#keyTexts + 1] = { text = text, binding = binding }
end

local BUILD = {}

-- Keybinds (FRV-710): which click does what on a row of the marketplace and on an item anywhere (core/Clicks.lua). A button shows its action's
-- click; clicked, it listens, and the next mouse click on it, with the modifiers held, is the new one. One listens at a
-- time; Esc, a click elsewhere or leaving the page keeps what it was. A right-click on a button that does not listen
-- leaves the action without a click. Keyboard keys are Options > Keybindings' job
-- The button holds the longest click ("Ctrl+Alt+Shift+MMB", 116 px in the game's font, FRV-764), the name the longest
-- name ("Add pick to craft queue", 133 px)
local BIND_NAME_W, BIND_BUTTON_W = 142, 146
local ITEM_NAME_W = 200 -- the Inventory actions' names; right of their buttons the orange notes
local BIND_HOW = "Click, then click here again with the mouse button and the modifiers you want.\nRight-click: not bound.\nLMB, RMB, MMB: the left, right and middle mouse button."

-- The button stops listening. Its other mouse buttons are no clicks then, as on any button
local function StopListening()
    local row = listening
    if not row then return end
    listening = nil
    row.button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if row.button.UnlockHighlight then row.button:UnlockHighlight() end
    bindKeys:Hide()
    ShowBindings()
end

local function StartListening(row)
    StopListening()
    listening = row
    bindMessage:SetText("")
    row.button:RegisterForClicks("AnyUp")
    if row.button.LockHighlight then row.button:LockHighlight() end
    if not InCombatLockdown() then -- (restricted in combat: without it the frame would keep every key)
        bindKeys:SetPropagateKeyboardInput(true)
        bindKeys:Show()
    end
    ShowBindings()
end

-- A click for an action, and what the line under the group says of it
local function Bind(row, binding)
    local ok, result = FM.SetClickBinding(row.id, binding)
    local text = ""
    if not ok then
        text = FM.COLOR.RED .. FM.ClickBindingText(binding) .. " cannot be used: " .. result .. ".|r"
    elseif result[1] then
        local names = {}
        for _, action in ipairs(result) do names[#names + 1] = action.name end
        local last = table.remove(names)
        text = FM.ClickBindingText(binding) .. " was " .. (names[1] and (table.concat(names, "'s, ") .. "'s and ") or "") .. last
            .. "'s, which " .. (names[1] and "are" or "is") .. " not bound now."
    end
    bindMessage:SetText(text)
    Refresh() -- an action without a click greys its options (FRV-711)
    if FM.RefreshTable and ok then FM.RefreshTable() end -- a completed pick's line names its click
end

-- A button's tooltip: what the action does, how the button works, and who shares its click
local function BindTip(row)
    local action = FM.ClickAction(row.id)
    local text = action.tip .. "\n\n" .. BIND_HOW
    for _, other in ipairs(FM.ClickSharedWith(row.id)) do
        local first = action.tabs and action or other -- the tab's own goes first on its tab
        text = text .. "\n\n" .. (action.tabs and ("Elsewhere this click " .. other.does .. ".")
            or ("On " .. first.on .. " this click " .. first.does .. " instead."))
    end
    return text
end

-- One action's row: its name and its button, in the column given (2: right of the one before it). nameW: an Inventory
-- action's, in one column with room for its note; part: what greys it (nil: the marketplace; false: nothing)
local function BindRow(g, action, col, nameW, part)
    if col ~= 2 then
        g.lastY = g.y
        g.y = g.y - CHECK_ROW
    end
    local x = col == 2 and COL2_X or 14
    local name = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    name:SetPoint("TOPLEFT", g.box, "TOPLEFT", x, g.lastY - 6)
    name:SetWidth(nameW or BIND_NAME_W)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    name:SetText(action.name)
    local button = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    button:SetSize(BIND_BUTTON_W, 22)
    button:SetPoint("TOPLEFT", g.box, "TOPLEFT", x + (nameW or BIND_NAME_W) + 4, g.lastY - 1)
    local row = { button = button, id = action.id }
    button.bindId = action.id -- (the tests find it by this)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(_, mouseButton)
        if listening == row then
            local binding = FM.ClickOf(mouseButton, IsAltKeyDown(), IsControlKeyDown(), IsShiftKeyDown()) -- guide: settings.bind
            StopListening()
            if binding then Bind(row, binding) end
        elseif mouseButton == "RightButton" then -- guide: settings.bind
            StopListening()
            Bind(row, FM.CLICK_NONE)
        else
            StartListening(row)
        end
    end)
    button:SetScript("OnEnter", function(self) ShowTip(self, nil, action.name, BindTip(row)) end)
    button:SetScript("OnLeave", HideTip)
    if nameW then
        row.note = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.note:SetPoint("LEFT", button, "RIGHT", 8, 0)
        row.note:SetPoint("RIGHT", g.box, "RIGHT", -8, 0)
        row.note:SetJustifyH("LEFT")
    end
    bindRows[#bindRows + 1] = row
    if part == false then return end
    dependents[#dependents + 1] = { controls = { button }, label = name, texts = { row.note }, part = part or "market" }
end

-- A sub-heading in a group's box
local function SubHead(g, text)
    local head = g.box:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    head:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14, g.y - 2)
    head:SetText(text)
    g.y = g.y - 18
end

-- The actions of a group (FM.CLICK_ACTIONS) in their order, two columns
local function BindRows(g, groupId)
    local col = 1
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        if action.group == groupId then
            BindRow(g, action, col)
            col = col == 1 and 2 or 1
        end
    end
end

local function Bound(id)
    return function() return FM.ClickBinding(id) ~= FM.CLICK_NONE end
end

-- The Inventory actions (FRV-711, FRV-712): a row each, an action's options under it, greyed while it has no click. The
-- price history's window opens with the marketplace off too, as from a chat link
local function InventoryRows(g)
    SubHead(g, "Inventory actions")
    local function Row(id, part) BindRow(g, FM.ClickAction(id), 1, ITEM_NAME_W, part) end
    Row("item.find", "market")
    Check(g, { key = "clickFindGear", label = "Also apply for gear items", part = "market", indent = CHILD_INDENT,
        needs = Bound("item.find"),
        tip = "Matters while the click above is the game's Dressing Room click (Ctrl+LMB). On (the default): on gear too the marketplace opens, and the Dressing Room the click opened closes again (in combat it stays open). Off: on gear the click only opens the Dressing Room." })
    Row("item.snipe", "sniper")
    Check(g, { key = "clickSnipeMaterials", label = "Add craft materials to sniper instead", part = "sniper",
        indent = CHILD_INDENT, needs = Bound("item.snipe"),
        tip = "On (the default): for an item with a recipe, Snipe materials... opens: how many to craft, and the materials you miss go to the sniper. Any other item opens in the sniper window's add row. Off: every item does." })
    Check(g, { key = "clickSnipeCraftable", label = "Only switch to materials if craftable", part = "sniper",
        parent = "clickSnipeMaterials", indent = 2 * CHILD_INDENT, needs = Bound("item.snipe"),
        tip = "On (the default): the materials only when this character knows the recipe and, for one made at a crafting station, has the station or the skill to place a bought one. Off: also for a recipe not learned yet or known by another character." })
    Row("item.history", false)
    Row("item.watch", "market")
end

-- The button that listens now, its action's id (the tests)
function FM.SettingsBindListening()
    return listening and listening.id or nil
end

local function Keybinds(tab)
    local g = Group(tab, "Keybinds")
    pageKeys.clicks = tab.name .. " > " .. g.title -- Defaults clears what you changed
    SubHead(g, "Marketplace actions")
    BindRows(g, "market")
    g.y = g.y - 6
    InventoryRows(g)
    bindMessage = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    bindMessage:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14, g.y - 4)
    bindMessage:SetWidth(CONTENT_W - 2 * GROUP_X - 28)
    bindMessage:SetJustifyH("LEFT")
    bindMessage:SetText("")
    g.y = g.y - 20
    EndGroup(g)
    -- shown only while a button listens, so it takes the keyboard only then: Esc keeps the old click and goes no
    -- further (the settings stay open), every other key is the game's
    bindKeys = CreateFrame("Frame", nil, g.box)
    bindKeys:Hide()
    bindKeys:EnableKeyboard(true)
    bindKeys:SetScript("OnKeyDown", function(self, key) -- guide: settings.bind
        if key ~= "ESCAPE" then return end
        -- (restricted in combat: there Esc goes on and closes the settings too)
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(false) end
        StopListening()
    end)
    -- a click elsewhere, the tab or the page left
    g.box:SetScript("OnHide", StopListening)
    bindKeys:RegisterEvent("GLOBAL_MOUSE_DOWN")
    bindKeys:SetScript("OnEvent", function()
        if listening and not listening.button:IsMouseOver() then StopListening() end
    end)
end

-- "Action key at the AH" (FRV-505): its button shows the key; clicked, it takes the next key pressed, with the modifiers
-- held. Esc, a click elsewhere, a fight or leaving the page keeps the old one, a right-click leaves none
local AH_KEY_TIP = "Presses the main button of the tab of Forever Free Market shown in the Auction House window, once per press: Buy on Buying, Post on Selling, Cancel undercut on Cancelling. A second press answers where a click asks for a second click.\n\n"
    .. "While one of these three tabs is open the key does nothing else: with Space you do not jump. In a fight and everywhere else it keeps its own action, and in a text box it types.\n\n"
    .. "Click, then press the key, with Alt, Ctrl or Shift held if you want.\nRight-click: none, the key is off."

function ahKey.Show()
    ahKey.button:SetText(ahKey.listening and "Press a key..." or FM.AHKeyText() or "None")
end

function ahKey.Stop()
    if not ahKey.listening then return end
    ahKey.listening = nil
    if ahKey.button.UnlockHighlight then ahKey.button:UnlockHighlight() end
    ahKey.catch:Hide()
    ahKey.Show()
end

function ahKey.Set(key)
    ahKey.Stop()
    FM.SetAHKey(key)
    Refresh()
end

function ahKey.Start()
    if InCombatLockdown() then -- (restricted in combat: the frame could not keep the key from the game)
        ahKey.note:SetText(FM.COLOR.RED .. "Not in combat.|r")
        return
    end
    ahKey.note:SetText("")
    ahKey.listening = true
    if ahKey.button.LockHighlight then ahKey.button:LockHighlight() end
    ahKey.catch:SetPropagateKeyboardInput(true)
    ahKey.catch:Show()
    ahKey.Show()
end

local function AHKeyRow(g)
    local label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14, g.y - 6)
    label:SetText("Action key at the AH")
    local button = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    button:SetSize(BIND_BUTTON_W, 22)
    button:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14 + BIND_NAME_W + 4, g.y - 1)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then -- guide: settings.ahKey
            ahKey.Set(nil)
        elseif ahKey.listening then
            ahKey.Stop()
        else
            ahKey.Start()
        end
    end)
    button:SetScript("OnEnter", function(self) ShowTip(self, nil, "Action key at the AH", AH_KEY_TIP) end)
    button:SetScript("OnLeave", HideTip)
    local note = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("LEFT", button, "RIGHT", 8, 0)
    ahKey.button, ahKey.note = button, note
    -- shown only while the button listens, so it takes the keyboard only then
    local catch = CreateFrame("Frame", nil, g.box)
    ahKey.catch = catch
    catch:Hide()
    catch:EnableKeyboard(true)
    catch:SetScript("OnKeyDown", function(self, key) -- guide: settings.ahKey
        if InCombatLockdown() then return ahKey.Stop() end
        local binding = FM.AHKeyOf(key, IsAltKeyDown(), IsControlKeyDown(), IsShiftKeyDown()) -- guide: settings.ahKey
        if not binding then return end -- a modifier alone: the key comes with it
        self:SetPropagateKeyboardInput(false) -- this press is the setting's, not the game's
        if key == "ESCAPE" then return ahKey.Stop() end
        ahKey.Set(binding)
    end)
    catch:RegisterEvent("GLOBAL_MOUSE_DOWN")
    catch:RegisterEvent("PLAYER_REGEN_DISABLED")
    catch:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" or not button:IsMouseOver() then ahKey.Stop() end
    end)
    catch:SetScript("OnHide", ahKey.Stop) -- the tab or the page left
    g.y = g.y - CHECK_ROW
    dependents[#dependents + 1] = { controls = { button }, label = label, texts = { note }, part = "market" }
    Keep(g, "ahKey")
end

function BUILD.General(tab)
    local g = Group(tab, "Marketplace and sniper")
    Check(g, { part = "market", label = "Enable marketplace", tip = PART_TIPS.market })
    Check(g, { part = "sniper", label = "Enable sniper", tip = PART_TIPS.sniper }, 2)
    KeyText(g, Button(g, "Open marketplace", 160, function() FM.OpenTable() end, nil, "market"), "FOREVERMARKET_TABLE")
    KeyText(g, Button(g, "Open sniper", 130, function() FM.ShowSnipe() end, COL2_X + 4, "sniper"), "FOREVERMARKET_SNIPE")
    g.y = g.y - 32
    Text(g, "Change the keys in Options > Keybindings > Jim's Forever AddOns.", "GameFontDisableSmall")
    EndGroup(g)

    -- what happens by itself at the AH (FRV-596: all but the two scans)
    g = Group(tab, "At the Auction House")
    Check(g, { key = "autoDeepScan", label = "Deep scan when the AH opens", tip = AutoScanTip })
    -- scan/DeepScan.lua scans again only while both are on (FRV-251)
    Check(g, { key = "rescanWhileOpen", parent = "autoDeepScan", label = "Repeat every 15 min while it stays open",
        tip = "Deep scan again every 15 minutes while the Auction House stays open. Works only with Deep scan when the AH opens: greyed while it is off, its own choice kept." })
    Check(g, { key = "undercutOnOpen", label = "Undercut scan when the AH opens",
        tip = "On (the default): each time you open the Auction House, every item you have auctions of is searched once, so Cancelling knows who undercut you; its cancel buttons stay grey until that is through. Off: only the Undercut scan button of Cancelling does it." })
    Check(g, { key = "flipCheck", part = "market", label = "Check the plan's flips at the AH",
        tip = "On (the default): while the marketplace is open at the Auction House, the first 6 flips of your plan are searched every 2 minutes, so a flip that is gone leaves the plan. Off: they are judged by the last scan and the searches you make." })
    Check(g, { key = "ahButtons", label = "Show the FFM: buttons on the Auction House window",
        tip = "FFM: table, FFM: scan and FFM: snipe in the title bar of the Auction House window (default on). The marketplace or the sniper switched off has no button either way." })
    Check(g, { key = "openWithAH", part = "market", label = "Open the marketplace when the AH opens",
        tip = "Off (the default): the marketplace opens only when you open it. On: it opens by itself once each time you open the Auction House; close it and it stays closed until the next time." })
    Check(g, { key = "closeWithAH", part = "market", parent = "openWithAH", label = "Close it with the AH",
        tip = "On: the marketplace closes with the Auction House when it had opened by itself; one you opened stays. Off (the default): it stays open. Greyed while Open the marketplace when the AH opens is off, its own choice kept." })
    DropdownRow(g, { key = "ahOpensOn", choices = AH_OPEN_CHOICES, label = "Open the Auction House on", tip = AHOpenTip,
        part = "market", needs = function() return not FM.UseAuctionatorTabs() end, blocked = AHOpenBlocked })
    EndGroup(g)

    -- what computes by itself (FRV-721; on the Picks tab until 1.198, FRV-765): Auto-refresh, the title bar's checkbox once
    -- more, and its triggers for every tab, greyed while it is off (FM.AUTO_TRIGGERS)
    local HOLDS_TIP = "\nThe plan shown on Picks stays; its steps, its gold and what it brings are read again from what you have now. A new plan comes when a pick can't keep its number, the gold no longer fits or has room for another pick, or something new is worth selling or making."
    -- why it can look as if closing the Auction House computed (FRV-950)
    local SETTLE_TIP = string_format("\nComputing starts about %d seconds after the last change of any kind, at the latest 2 minutes after the first: after a visit to the Auction House or the mailbox it can start when you have just left.", FM.SETTLE_SECONDS)
    g = Group(tab, "Auto-refresh triggers")
    Check(g, { key = "tablePicksLock", inverted = true, part = "market", label = "Auto-refresh",
        tip = "The checkbox above Refresh in the marketplace, for all of its tabs. Off (the default): only the Refresh button makes a new Picks plan and computes the tabs, nothing else does. On: what you tick below does it too; everything else waits for Refresh, which glows." })
    for i, trigger in ipairs(FM.AUTO_TRIGGERS) do
        Check(g, { key = trigger.key, part = "market", needs = FM.AutoRefresh, indent = CHILD_INDENT, label = trigger.label,
            tip = trigger.tip .. (trigger.settles and SETTLE_TIP or "") .. (trigger.holds and HOLDS_TIP or "") .. (FM.DEFAULTS[trigger.key] and "\nTicked by default." or "") },
            i % 2 == 0 and 2 or nil)
    end
    EndGroup(g)

    Keybinds(tab)

    g = Group(tab, "Windows")
    ScaleBox(g, DropdownRow(g, { key = "windowMarket", kind = "priority", label = "Marketplace window priority", part = "market" }),
        { key = "scaleMarket", title = "Marketplace window scale", part = "market" })
    ScaleBox(g, DropdownRow(g, { key = "windowSniper", kind = "priority", label = "Sniper window priority", part = "sniper" }),
        { key = "scaleSniper", title = "Sniper window scale", part = "sniper" })
    Text(g, PRIORITY_NOTE, "GameFontDisableSmall", CONTROL_X)
    Button(g, "Reset window positions", 180, function() FM.WindowPlacesReset() end, nil, nil, RESET_PLACES_TIP)
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "Display")
    DropdownRow(g, { key = "dateFormat", choices = DATE_CHOICES, label = "Date format", tip = DATE_TIP })
    EndGroup(g)

    g = Group(tab, "Chat")
    Check(g, { key = "chatSummary", label = "Chat lines for automatic scans", tip = AutoChatTip })
    Check(g, { key = "chatLogin", label = "Chat line at login with the keys",
        tip = "The line at every login and /reload that names the keys of the marketplace and the sniper (default on). Off: no line, but a key this AddOn takes from another action is always named." })
    -- /ffm perf on and off set the same (FRV-637)
    Check(g, { key = "timingChat", label = "Chat line after each computing",
        tip = "One line with how long the marketplace's computing took after each pass, and one after each gear scoring of Upgrades: for reports of a slow window (default off; the same as " .. FM.SLASH_COMMAND .. " perf on). " .. FM.SLASH_COMMAND .. " perf prints the last ones step by step." })
    EndGroup(g)

    g = Group(tab, "Integrations")
    -- the label of FRV-251; the old one is the tooltip
    Check(g, { key = "feedAuctionator", label = "Feed Auctionator from Forever Free Market", tip = AuctionatorTip,
        needs = FM.AuctionatorInstalled })
    EndGroup(g)
end

function BUILD.Marketplace(tab)
    local g = Group(tab, "Table")
    Check(g, { key = "tableNoOutliers", part = "market", label = "Hide outlier rows (Craft, Flip)",
        tip = "Hides rows whose PPG (profit per 1g invested) is far off the rest of their tab, and vendor items listed at 10 times their price or more (default on)." })
    DropdownRow(g, { key = "tableSellLength", choices = SELL_LENGTH_CHOICES, label = "Selling tab length", tip = SELL_LENGTH_TIP,
        part = "market" })
    Check(g, { key = "tableSellBid", part = "market", label = "Starting bid on the Selling tab", tip = SELL_BID_TIP })
    Check(g, { key = "recipeLine", part = "market", label = "Show cost and profit in the profession window",
        tip = "On (the default): for the recipe selected in your profession window, what its materials cost, what to list it at and its profit per craft, as on the Craft tab, with a Shop materials button for the Auction House." })
    AHKeyRow(g)
    EndGroup(g)

    -- FRV-559 (one amount for both, Min. profit per item, until 1.154): each tab's minimum profit per item
    g = Group(tab, "Rows")
    MinProfitRows(g, "tableMinCraft", "Min. Craft profit when \"Profitable\" is checked", "Min. Craft profit")
    MinProfitRows(g, "tableMinFlip", "Min. Flip profit", "Min. Flip profit")
    EndGroup(g)

    g = Group(tab, "Farm")
    Check(g, { key = "farmDropTables", part = "market", label = "Use Forever Drop Tables Data", tip = DropTablesTip,
        needs = FM.FarmPlayersInstalled })
    EndGroup(g)

    -- FRV-11: what your other characters hold, in the tooltips ("Also on") and in Picks; FRV-12: their professions on
    -- Craft, Learn and Picks; never greyed (the item tooltip shows it with the marketplace off too)
    g = Group(tab, "Characters")
    Check(g, { key = "stockOtherChars", replan = true, label = "Count my other characters",
        tip = "On (the default): what your other characters of this realm and faction hold shows as \"Also on\" in the tooltips, and their professions count on Craft, Learn and Picks. Off: only the character you are logged in with." })
    EndGroup(g)

    -- these two feed the item tooltips' cost too: never greyed
    g = Group(tab, "Advanced")
    SliderRow(g, { key = "tableMatRefHours", label = "Material price: average of the last", suffix = "hours", x = 250 })
    SliderRow(g, { key = "tableTimePct", label = "Buy a material you could craft: up to", suffix = "% dearer per second saved",
        x = 250 })
    EndGroup(g)
end

-- One group per group of tabs (ui/table/Tabs.lua, FRV-329; Auction House: the tabs of its window), its header in the group's color: a checkbox
-- for the whole group, its tabs side by side under it; every tab on by default. The saved table is tableTabs (the
-- Settings scope covers it); Defaults turns every tab on again. Under them Tab buttons: the tabs' size and font
-- (FRV-332, the Settings scope covers them too; Defaults: Medium and Medium)
function BUILD.Tabs(tab)
    pageKeys.tableTabs = tab.name
    for _, group in ipairs(FM.TableTabGroups and FM.TableGroupTabs and FM.TableTabGroups(true) or {}) do
        local g = Group(tab, group.name)
        local c = group.color
        if c and g.header.SetTextColor then g.header:SetTextColor(c[1], c[2], c[3]) end
        local list = FM.TableGroupTabs(group.id)
        local names, ah = {}, false
        for _, t in ipairs(list) do
            names[#names + 1] = t.label
            ah = ah or t.ahPage == true
        end
        TabCheck(g, { group = group.id, label = "All " .. group.name .. " tabs", ah = ah,
            tip = "Shows or hides every tab of the " .. group.name .. " group: " .. table.concat(names, ", ") .. "." })
        for i, t in ipairs(list) do
            TabCheck(g, { tab = t.id, label = t.label, tip = FM.GUIDE.tabs[t.id] and FM.GUIDE.tabs[t.id].text or ("The " .. t.label .. " tab."), ah = t.ahPage }, i)
        end
        g.y = g.y - CHECK_ROW
        -- Auctionator's tabs in the Auction House window in place of this group's (FRV-807)
        if ah then
            Check(g, { key = "useAuctionatorTabs", label = "Use Auctionator tabs on the auction house", tip = AuctionatorTabsTip,
                needs = FM.AuctionatorInstalled })
        end
        EndGroup(g)
    end

    local g = Group(tab, "Tab buttons")
    TabSizeRow(g, { key = "tableTabSize", label = "Tab size", tip = TAB_SIZE_TIP })
    TabSizeRow(g, { key = "tableTabFont", label = "Font size", tip = TAB_FONT_TIP })
    EndGroup(g)
end

-- Tooltips (FRV-546): the row tooltips' sections, columns of the tab's own
local TIP_NAME_X = 10 + CHILD_INDENT -- a tab's name, indented under "Enable row tooltips"
local TIP_SECTION_X = 110            -- its sections' first column
local TIP_SECTION_W = 160            -- three columns of sections
local TIP_GROUP_NAMES = { market = "Market", ah = "Auction House", character = "Character", overview = "Overview" }

-- A section's checkbox (FRV-546): checked as the section shows on its tab (your choice, else its default); a click saves
-- it at once and the open row tooltips and sticky windows follow; greyed while "Enable row tooltips" is off, keeping
-- its choice
local function SectionCheck(g, t, s, x, y)
    local checkbox = CreateFrame("CheckButton", "ForeverMarketSettings_Tip_" .. t.id .. "_" .. s.id, g.box, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", x, y)
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(s.label)
    checkbox.tipTab, checkbox.tipSection = t.id, s.id
    checkbox:SetScript("OnClick", function(self)
        FM.SetRowTipSection(self.tipTab, self.tipSection, self:GetChecked() and true or false)
        FM.ViewChanged()
        if FM.RefreshTable then FM.RefreshTable() end -- the sticky windows follow
        Refresh()
    end)
    CheckTip(checkbox, t.label .. ": " .. s.label, s.tip)
    dependents[#dependents + 1] = { controls = { checkbox }, part = "market", parent = "rowTips", checkbox = true }
    sectionChecks[#sectionChecks + 1] = checkbox
    return checkbox
end

-- Tooltips (FRV-546): "Enable row tooltips" with its three options under it and "Show full tooltip while holding
-- Shift" (FRV-553); one group per group of the marketplace's tab strip, its header in the group's color (as Tabs), a
-- row per tab: its name and its sections side by side in three columns, in the tooltip's order (ui/RowTips.lua FM.ROW_TIP_TABS); a tab without sections says why. Under them the two
-- tooltip options that were on General and Marketplace until 1.150, with their keys. The sections are rowTipSections
-- (only what you changed); Defaults clears it
function BUILD.Tooltips(tab)
    local g = Group(tab, "Row tooltips")
    Check(g, { key = "rowTips", part = "market", label = "Enable row tooltips",
        tip = "On (the default): a row of the marketplace shows its tooltip on hover, with the sections ticked below. Off: no row tooltip on any tab; the click Make tooltip sticky (General > Keybinds) still opens one as a window. The choices below are kept." })
    Check(g, { key = "rowTipMaterialNotes", part = "market", parent = "rowTips", label = "Extended Materials tooltip",
        tip = "On (the default): the grey notes under a material line (its 8h average price, how much dearer the other way is, a vendor's price, on Picks the three nearest vendors). Off: only the red notes, the ones that explain why the dearer way is taken and the nearest vendor." })
    Check(g, { key = "rowTipResultMore", part = "market", parent = "rowTips", label = "Extended Result tooltip",
        tip = "Off (the default): Result per craft shows the cost, what it brings after the AH's 5% cut and the profit. On: also the PPG, the craft time, the PPH, the Max mat buy, the Min. price and today's break-even." }, 2)
    Check(g, { key = "rowTipHints", part = "market", parent = "rowTips", label = "Click hints",
        tip = "On (the default): the blue lines at the bottom of a row tooltip that name what each click does. Off: none." })
    -- FRV-553: not under the master (with it off, Shift is the only way to a row tooltip); clickable only while a switch
    -- above shortens a row tooltip (FM.RowTipShortened), else greyed with its choice kept
    Check(g, { key = "rowTipShiftFull", part = "market", label = "Show full tooltip while holding Shift",
        needs = function() return FM.RowTipShortened == nil or FM.RowTipShortened() end,
        tip = "On (the default): while you hold Shift on a row, its tooltip shows every section, both Extended parts and the click hints. Greyed while nothing here shortens a row tooltip. Make full tooltip sticky (General > Keybinds) opens it as a window either way." })
    local note = Text(g, "A tab with every section unticked shows no tooltip.", "GameFontHighlightSmall", TIP_NAME_X + 6)
    dependents[#dependents + 1] = { controls = {}, texts = { note }, part = "market", parent = "rowTips" }
    EndGroup(g)

    pageKeys.rowTipSections = tab.name
    local groups = {}
    for _, group in ipairs(FM.TableTabGroups and FM.TableTabGroups(true) or {}) do groups[group.id] = group end
    local last, box
    for _, t in ipairs(FM.ROW_TIP_TABS or {}) do
        if t.group ~= last then
            if box then EndGroup(box) end
            last = t.group
            local group = groups[t.group]
            box = Group(tab, group and group.name or TIP_GROUP_NAMES[t.group] or t.group)
            local c = group and group.color
            if c and box.header.SetTextColor then box.header:SetTextColor(c[1], c[2], c[3]) end
        end
        local name = box.box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        name:SetPoint("TOPLEFT", box.box, "TOPLEFT", TIP_NAME_X, box.y - 6)
        name:SetText(t.label)
        local texts = { name }
        if t.sections then
            for i, s in ipairs(t.sections) do
                SectionCheck(box, t, s, TIP_SECTION_X + ((i - 1) % 3) * TIP_SECTION_W, box.y - math_floor((i - 1) / 3) * CHECK_ROW)
            end
            box.y = box.y - math_floor((#t.sections + 2) / 3) * CHECK_ROW
        else
            local note = box.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            note:SetPoint("TOPLEFT", box.box, "TOPLEFT", TIP_SECTION_X + 4, box.y - 7)
            note:SetWidth(CONTENT_W - 2 * GROUP_X - TIP_SECTION_X - 18)
            note:SetJustifyH("LEFT")
            note:SetText(t.note or "")
            texts[2] = note
            box.y = box.y - CHECK_ROW
        end
        dependents[#dependents + 1] = { controls = {}, texts = texts, part = "market", parent = "rowTips" }
        -- the lists of Items, under the last tab of the Overview group
        if t.id == "watch" and FM.ROW_TIP_LISTS_NOTE then
            local lists = Text(box, FM.ROW_TIP_LISTS_NOTE, "GameFontHighlightSmall", TIP_NAME_X + 6)
            dependents[#dependents + 1] = { controls = {}, texts = { lists }, part = "market", parent = "rowTips" }
        end
    end
    if box then EndGroup(box) end

    g = Group(tab, "Other tooltips")
    Check(g, { key = "tooltip", label = "Show Forever Free Market's lines on item tooltips",
        tip = "The AH price, what the item cost you, what to sell it for, \"Also on\" and a herb seed's best use on item tooltips (default on)." })
    -- FRV-155, FRV-186, FRV-937: on (the default) = the tooltips of the table's buttons, tabs, inputs, dropdowns and
    -- checkboxes only while Shift is held (rows, headers and the texts with numbers show theirs on hover either way);
    -- off = all of them on plain hover (a saved choice stays)
    Check(g, { key = "tableShiftTips", part = "market", label = "Tooltips only while Shift is held",
        tip = "On (the default): the buttons, tabs, inputs, dropdowns and checkboxes of the marketplace and of its tabs in the Auction House show their tooltips only while Shift is held; rows and column headers show theirs on hover either way. Off: all of them on hover." })
    EndGroup(g)
end

function BUILD.Picks(tab)
    local g = Group(tab, "Budget")
    -- Picks (FRV-95, FRV-250): the budget row's % up to 999 and any amount set by hand, the plan sized as if you had that
    -- gold; off, the % stays 1 to 100 and an amount over your gold is capped there
    Check(g, { key = "tablePicksOverGold", part = "market", replan = true, label = "Allow a budget over your gold (up to 999%)",
        tip = "Off (the default): Invest's % in the Picks row is 1 to 100 and an amount over your gold is capped there. On: up to 999% and any amount, the plan sized as if you had that gold." })
    local caption = Text(g, "When % and amount are both checked in the Picks row:", "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "market" }
    DropdownRow(g, { key = "tableInvestLogic", kind = "logic", label = "Invest", indent = CHILD_INDENT, part = "market" })
    DropdownRow(g, { key = "tableProfitLogic", kind = "logic", label = "Profit", indent = CHILD_INDENT, part = "market" })
    EndGroup(g)

    g = Group(tab, "Plan size")
    -- Picks (FRV-268): each new plan chooses how many picks it has; off, the Picks row's [N] sets it as before
    Check(g, { key = "tablePicksDynamic", part = "market", replan = true, label = "Let the plan choose the number of picks",
        tip = "On (the default): each new plan chooses how many picks it has, from the budget, the Profit and what the AH offers; the Picks row shows the number, greyed. Gold left once it is reached can still buy one more: an item too dear for one pick's share, for at most half the budget. Off: you set it in the Picks row; your last number is kept." })
    EndGroup(g)

    -- what leaves the list: completed picks (FRV-626), and how long "Hide plan from Picks" keeps one away (FRV-627)
    g = Group(tab, "Completed and hidden picks")
    Check(g, { key = "tablePicksHideDone", part = "market", label = "Hide completed plans automatically",
        tip = "On (the default): a completed pick (green, \"10/10\") leaves at the next new plan (Refresh, or a trigger of Auto-refresh). Off: it stays until you hide it (the click Add plan to sniper) or choose Mark as completed in its menu; until then the plan has no other pick of its item (a recipe you learned: none of its crafts)." })
    DropdownRow(g, { key = "tablePicksHideMinutes", kind = "hide", label = "Hide plan for", part = "market",
        tip = "How long Hide plan from Picks (a pick's right-click menu) keeps it out of the picks (default 2 hours). Its gold goes to other picks with the next plan (Refresh, or a trigger of Auto-refresh), and after that time so does the item come back." })
    EndGroup(g)

    g = Group(tab, "Advanced")
    SliderRow(g, { key = "tableCircPct", label = "A pick sells at most",
        suffix = "% of the item's sales in 24 hours (C/24h)", x = 150, part = "market" })
    SliderRow(g, { key = "tableFirstPct", label = "First pick of an item you never sold:",
        suffix = "% of its C/24h", x = 250, part = "market" })
    EndGroup(g)
end

function BUILD.Sniper(tab)
    -- where the budget is set (FRV-597): it is in the sniper window, not on this page
    local g = Group(tab, "Budget")
    local budget = Text(g, "The budget is set in the sniper window.", "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = budget, part = "sniper" }
    Button(g, "Open sniper", 130, function() FM.ShowSnipe() end, nil, "sniper",
        "Opens the sniper window. The bottom of it sets how much all sniped items may spend together.")
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "Purchases")
    -- the sniper: its offer and purchase sounds (FRV-560; one switch for both until 1.154, FRV-45), and a second wheel
    -- step (or Confirm click) for every purchase, which the game may also switch on by itself when it blocks the
    -- automatic confirm
    SniperSoundRows(g, "Offer", "Enable offer sound",
        "A sound when the sniper finds a new offer of an item at your price (default off; a map ping).", "MAP_PING")
    SniperSoundRows(g, "Purchase", "Enable purchase sound",
        "A sound when the sniper bought (default off; a coin).", "LOOT_WINDOW_COIN_SOUND")
    -- FRV-599
    Check(g, { key = "snipeOfferFlash", part = "sniper", label = "Flash the taskbar icon on an offer",
        tip = "The game's icon in the taskbar flashes when the sniper finds a new offer while the game is in the background, with the offer sound or without it (default off)." })
    Check(g, { key = "snipeConfirmClick", part = "sniper", label = "Confirm every purchase with a second wheel step",
        tip = "Off (the default): a wheel step buys at once. On: the first step asks the server for the price, a second one (or Confirm) buys. The game may switch it on when it blocks the automatic confirm; a chat line then says so." })
    -- FRV-595
    Check(g, { key = "snipeChat", part = "sniper", label = "Chat lines for purchases and plan changes",
        tip = "One line per purchase, and one when a new plan changes how many units the sniper still buys (default on). Off: neither; the sniper's banner still names each purchase. Errors, stops and why a purchase failed always print." })
    EndGroup(g)

    g = Group(tab, "Sniper window")
    Check(g, { key = "snipeReopen", part = "sniper", label = "Reopen it with the Auction House",
        tip = "The sniper window closes with the Auction House. On (the default): it opens again at your next visit, unless you closed it yourself. Off: it stays closed until you open it." })
    EndGroup(g)

    -- FRV-506: no item snipes without its max units unless you allow it, and what an item without a plan does
    g = Group(tab, "Max units")
    Check(g, { key = "snipeRequireUnits", part = "sniper", label = "Every sniped item needs max units", tip = REQUIRE_UNITS_TIP })
    NoPlanRow(g, { key = "snipeNoPlan", part = "sniper", label = "After adding an item without a plan to the sniper" })
    local note = Text(g, NO_PLAN_NOTE)
    dependents[#dependents + 1] = { controls = {}, texts = { note }, part = "sniper" }
    EndGroup(g)

    -- FRV-558 (trade/SnipePrice.lua): what a snipe from the marketplace's table adds to the table's price, per tab
    g = Group(tab, "Price thresholds")
    local intro = Text(g, "Added to the table's price when you snipe from a tab of the marketplace (a click, the row menu). Prices you type yourself are sent as they are: a price watch's Snipe at, the menu's dialogs, the sniper window.")
    dependents[#dependents + 1] = { controls = {}, texts = { intro }, part = "sniper" }
    for _, section in ipairs(FM.SNIPE_THR_SECTIONS) do ThresholdRows(g, section) end
    EndGroup(g)
end

function BUILD.Watchlist(tab)
    local g = Group(tab, "Notifications")
    -- how a met watch says so (FRV-147): the chat line of FRV-145, the text on the screen, the sound with its list and
    -- play button, the taskbar flash; each applies at once
    Check(g, { key = "watchChat", part = "market", label = "Chat line when a watch is met",
        tip = "One chat line when a check (" .. FM.IfFeed("a deep scan, a feed import, a search of the item", "a deep scan or a search of the item") .. ") finds watches met, with their prices; a click opens the history. Off: Items > Watchlist still shows them (default on)." })
    Check(g, { key = "watchText", part = "market", label = "Text on the screen",
        tip = "The chat line's summary in a box in the middle of the screen for about 6 seconds, under Camp Features' alerts; it takes no clicks (default on)." }, 2)
    local soundY = g.y
    Check(g, { key = "watchSound", part = "market", label = "Sound",
        tip = "One sound per check, however many watches it finds met; pick it in the list, the play button plays it. The default is the game clock's alarm, so it never sounds like the sniper's ping or coin (default on)." })
    SoundPicker(g, { key = "watchSoundKit", default = FM.DEFAULTS.watchSoundKit, part = "market", parent = "watchSound" },
        soundY - CHECK_ROW / 2)
    Check(g, { key = "watchFlash", part = "market", label = "Flash the taskbar icon",
        tip = "The game's icon in the taskbar flashes when a watch is met while the game is in the background, for a deep scan you left running at the AH (default off)." })
    BoxRow(g, { key = "watchQuietMin", label = "Quiet time per watch", suffix = "minutes", part = "market" })
    -- Test (FRV-147): a sample notification with the settings as they are, at once
    local test = Button(g, "Test", 90, function() if FM.WatchTest then FM.WatchTest() end end, nil, "market",
        "Shows a sample notification of a met price watch with the settings above: the chat line, the text on the screen, the sound and the flash, each where it is on.")
    local note = g.box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("LEFT", test, "RIGHT", 12, 0)
    note:SetText(WATCH_CHANNELS_NOTE)
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "New watches")
    BoxRow(g, { key = "watchMinUnits", label = "Min. units", part = "market" })
    BoxRow(g, { key = "watchChangePct", label = "Changes by", suffix = "%", part = "market" })
    EndGroup(g)

    -- FRV-151: watched items join the sniper's search round
    g = Group(tab, "Live checks")
    Check(g, { key = "watchLiveCheck", part = "market", part2 = "sniper", label = "Check watched items while the sniper window is open",
        tip = "Your watched items are searched too, after the sniped ones, so a met watch is reported within about a minute instead of at the next deep scan. Needs the marketplace and the sniper on (default on)." })
    EndGroup(g)
end

function BUILD.About(tab)
    local g = Group(tab, "Forever Free Market [Core]")
    -- four lines (the author first, FRV-331), Refresh fills them
    infoText = Text(g, AUTHOR_LINE .. "\nVersion ?\nRealm: ?\nItems tracked: ?", "GameFontHighlight")
    EndGroup(g)

    -- the help page (FRV-449, ui/Help.lua): with either part off too, so the button belongs to neither
    g = Group(tab, "Help")
    Text(g, "The help page: the first steps, every tab, click, key and command, the sniper's rules and the words. Also the ? in the marketplace's title bar and " .. FM.SLASH_COMMAND .. " help.")
    Button(g, "Open help", 130, function() if FM.HelpFromSettings then FM.HelpFromSettings() end end, nil, nil,
        "Opens the help page above these settings, or closes it.")
    -- the guided tour (FRV-161, ui/Tour.lua): "Stop the tour" while it runs, Refresh keeps the label
    tourButton = Button(g, FM.TourButtonLabel and FM.TourButtonLabel() or "Start the tour", 130, function()
        if FM.TourSettingsClick then FM.TourSettingsClick() end
    end, 152, nil, "Starts the guided tour from its beginning: bubbles that point at the parts of the marketplace and the sniper, a few minutes, closed at any time. While it runs, stops it. Also " .. FM.SLASH_COMMAND .. " tour.")
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "Commands")
    local lines = {}
    for _, line in ipairs(FM.HELP_LINES or {}) do
        local command = line[1] ~= "" and (FM.SLASH_COMMAND .. " " .. line[1]) or FM.SLASH_COMMAND
        lines[#lines + 1] = FM.COLOR.ORANGE .. command .. "|r  " .. line[2]
    end
    for _, line in ipairs(lines) do Text(g, line) end
    EndGroup(g)

    g = Group(tab, "Bugs and ideas")
    Text(g, "Report a bug or an idea on GitHub: the issue forms ask for the AddOn and its version. Click the link, then Ctrl+C copies it.")
    -- the link in a box you can copy from (the game opens no links)
    local link = CreateFrame("EditBox", nil, g.box, "InputBoxTemplate")
    link:SetSize(360, 20)
    link:SetPoint("TOPLEFT", g.box, "TOPLEFT", 22, g.y - 4)
    link:SetAutoFocus(false)
    link:SetText(REPORT_URL)
    link:SetCursorPosition(0)
    link:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(REPORT_URL)
            self:HighlightText()
        end
    end)
    link:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    link:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    link:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    g.y = g.y - 30
    EndGroup(g)
end

-- The tab shown: its scroll frame, its button selected (PanelTemplates_SetTab); its inputs filled once more a frame
-- later (FRV-251: a box filled while hidden may show nothing)
local function ShowTab(index)
    if not tabs[index] then index = 1 end
    current = index
    for i, tab in ipairs(tabs) do tab.scroll:SetShown(i == index) end
    if PanelTemplates_SetTab then PanelTemplates_SetTab(page, index) end
    RefreshInputsLater()
end
FM.SettingsShowTab = ShowTab -- for the tests

-- The tab shown now, by name (the tests)
function FM.SettingsTab()
    return tabs[current] and tabs[current].name
end

-- Every setting of the page with its place ("Picks > Plan size"): what Defaults resets
function FM.SettingsPageKeys()
    return pageKeys
end

-- An input of the page by its setting ({ boxes, slider, Show }) and the page itself (the tests)
function FM.SettingsInputOf(settingKey)
    for _, input in ipairs(inputs) do
        if input.settingKey == settingKey then return input end
    end
    return nil
end

function FM.SettingsPage()
    return page
end

-- "Settings scope [All characters]" at the header's top right, in place of the grey note of FRV-228 (FRV-254)
local function ScopeDropdown()
    local dd = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
    dd:SetWidth(130)
    dd:SetPoint("TOPRIGHT", page, "TOPRIGHT", -16, -12)
    local label = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("RIGHT", dd, "LEFT", -10, 0)
    label:SetText("Settings scope")
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return (FM.SettingsScope and FM.SettingsScope() or "all") == value end
            local function SetSelected(value)
                if FM.SetSettingsScope and FM.SetSettingsScope(value) then
                    -- every view of those values shows the other scope's at once, the plan with the next pass
                    if FM.RefreshTable then FM.RefreshTable() end
                    Refresh()
                end
            end
            for _, choice in ipairs(SCOPE_CHOICES) do root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value) end
        end)
    end
    HookTip(dd, "Settings scope", SCOPE_TIP, SCOPE_KEPT, "ANCHOR_LEFT")
    dropdowns[#dropdowns + 1] = dd
    return label
end

function FM.RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    page = CreateFrame("Frame", "ForeverMarketSettingsPanel")

    -- the header of every tab: the title with the version, the description, Defaults and Settings scope at the right
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText("|cFFFF8000Forever|r Free Market |cFF0070DD[Core]|r")
    local version = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. (FM.GetVersion and FM.GetVersion() or "?"))
    local description = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("TOPLEFT", page, "TOPLEFT", 18, -40)
    description:SetText(CHILD_DESCRIPTION)
    local scopeLabel = ScopeDropdown()
    -- canvas pages get no Blizzard "Defaults" button, so the page has its own (addons/AGENTS.md)
    local defaults = CreateFrame("Button", "ForeverMarketSettingsDefaults", page, "UIPanelButtonTemplate")
    defaults:SetSize(90, 22)
    defaults:SetPoint("RIGHT", scopeLabel, "LEFT", -16, 0)
    defaults:SetText("Defaults")
    defaults:SetScript("OnClick", function() FM.AskSettingsDefaults(page, FM.SettingsTab()) end) -- ui/SettingsDefaults.lua
    defaults:SetScript("OnEnter", function(self)
        ShowTip(self, nil, "Defaults", "Asks what goes back to its default: the settings of this tab or of every tab, and if you like what is set in the windows. Enable marketplace, Enable sniper and the Settings scope stay; a chat line offers Undo.")
    end)
    defaults:SetScript("OnLeave", HideTip)

    -- Blizzard's top tabs (PanelTopTabButtonTemplate, the macro window's) under the header, 3 px apart
    -- (PanelTemplates_AnchorTabs); the template puts each into page.Tabs (parentArray "Tabs")
    for i, name in ipairs(TAB_NAMES) do
        local button = CreateFrame("Button", "ForeverMarketSettingsTab" .. i, page, "PanelTopTabButtonTemplate")
        if type(page.Tabs) ~= "table" then page.Tabs = {} end
        if page.Tabs[#page.Tabs] ~= button then page.Tabs[#page.Tabs + 1] = button end -- a client without the parentArray
        button:SetID(i)
        button:SetText(name)
        button.tabIndex = i
        button:SetScript("OnClick", function(self)
            if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            ShowTab(self.tabIndex)
        end)
        if i == 1 then button:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -58) end
        -- each tab scrolls on its own (FRV-145: the page outgrew the settings area of about 600 px; FRV-255 one per tab)
        local scroll = CreateFrame("ScrollFrame", "ForeverMarketSettingsScroll" .. i, page, "ScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, CONTENT_TOP)
        scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 4)
        local bar = scroll.ScrollBar
        if type(bar) == "table" and bar.SetHideIfUnscrollable then bar:SetHideIfUnscrollable(true) end
        local content = CreateFrame("Frame", "ForeverMarketSettingsContent" .. i, scroll)
        content:SetSize(CONTENT_W, 1)
        scroll:SetScrollChild(content)
        scroll:SetScript("OnSizeChanged", function(_, width)
            if type(width) == "number" and width > 0 then content:SetWidth(width) end
        end)
        tabs[i] = { name = name, button = button, scroll = scroll, content = content, y = FIRST_HEAD_Y }
    end
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(page, #TAB_NAMES) end
    -- a thin line under the tabs, where the selected one joins the page
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", page, "TOPLEFT", 12, CONTENT_TOP + LINE_ABOVE + 1)
    line:SetPoint("TOPRIGHT", page, "TOPRIGHT", -12, CONTENT_TOP + LINE_ABOVE + 1)

    for _, tab in ipairs(tabs) do
        BUILD[tab.name](tab)
        tab.content:SetHeight(math_floor(-tab.y + 8))
    end
    ShowTab(current)

    page:SetScript("OnShow", function()
        Refresh()
        RefreshInputsLater()
    end)
    -- Settings' own callbacks: its "Restore All Defaults" (asked there already: every tab, nothing of the windows, with
    -- the same Undo, FRV-601) and a refresh when the page is shown
    page.OnDefault = function() FM.ResetSettings(nil, false) end
    page.OnRefresh = Refresh

    local parentPanel = EnsureForeverAddOnsCategory()
    FM.settingsCategory = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, FM.settingsCategory)
    Refresh()
end

-- The page on a tab by its name, else on the one used last (the market table's gear, FRV-249, and /ffm options)
function FM.OpenSettings(tabName)
    if not FM.settingsCategory then return end
    for i, name in ipairs(TAB_NAMES) do
        if name == tabName and tabs[i] then ShowTab(i) end
    end
    OpenCategory(FM.settingsCategory)
end

-- The gear of a window's title bar, left of its X: it opens the page (on tabName, nil: the tab used last). which =
-- "market" or "sniper", the window's priority. The same size and height as the X, over the frame's edge like it, 2 px
-- apart; a gold gear (the quest log's settings gear, questlog-icon-setting) on Blizzard's grey square button
-- (SquareIconButtonTemplate's UI-SquareButton textures), pushed and highlighted like that template. Its tooltip is the
-- window's
function FM.SettingsGear(f, which, tabName)
    local close = f.CloseButton
    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(close and close:GetWidth() or 24, close and close:GetHeight() or 24)
    if close then
        gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
        gear:SetFrameLevel(close:GetFrameLevel())
    else
        gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, 2)
    end
    gear:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
    gear:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetAtlas("questlog-icon-setting")
    gear.icon:SetSize(16, 16)
    gear.icon:SetPoint("CENTER", 0, 0)
    gear:SetScript("OnMouseDown", function(self) self.icon:SetPoint("CENTER", -1, -1) end)
    gear:SetScript("OnMouseUp", function(self) self.icon:SetPoint("CENTER", 0, 0) end)
    gear:SetScript("OnClick", function()
        -- Settings opens only from a click and never in combat (OpenCategory says so in the chat); with "Above all
        -- windows" the window would cover the settings (their HIGH strata, Blizzard_SettingsPanel.xml), so it closes
        if not InCombatLockdown() and FM.WindowPriority and FM.WindowPriority(which) == "anything" then f:Hide() end
        FM.OpenSettings(tabName)
    end)
    return gear
end
