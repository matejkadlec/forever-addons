local _, FM = ...

-- Settings page: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Free Market
-- Shares the "Jim's Forever AddOns" parent category with the other Forever AddOns.
--
-- One page with tabs (FRV-255; until then one long column of options): a header on every tab (the title with the
-- version, the one-line description, Defaults and Settings scope at the top right), Blizzard's top tabs under it
-- (General, Marketplace, Picks, Learn and Upgrades (FRV-1341), Sniper, Watchlist, Tabs (FRV-330: which tabs the marketplace shows), Tooltips (FRV-546:
-- what each tab's row tooltip shows), About; the row scrolls where they do not fit, FRV-1341; the tab used last comes back
-- for the session), and on each tab
-- groups in thin bordered boxes with a gold header (Tabs and Tooltips: each in its tab group's color). Labels are short, the explanations are the tooltips; an option
-- that depends on another is indented under it and greyed while it is off, a part that is off (FRV-253) greys its
-- controls. Percentages and hours are sliders with a value box, money is gold, silver and copper boxes; every control
-- shows its value. A tab taller than the page scrolls (each tab its own ScrollFrameTemplate).
--
-- The files of ui/settings/ (FRV-1073; one ui/SettingsPanel.lua until 1.229.12), in the .toc's order: Texts.lua (this one:
-- the page's geometry, the lists of its controls, its texts and tooltips), Index.lua (what the page's search finds and how,
-- FRV-1354; without frames), Widgets.lua (values, tooltips, groups and rows), Keybinds.lua (the Keybinds group, the action key's row), Tabs.lua (what each tab holds), Panel.lua (the page, its
-- place in the game's options, the gear), Search.lua (the search's box and its results). A file takes from FM.SettingsParts what it needs at its top and hands on what
-- the files after it use at its end. What a function sets and another file reads is a field, never a local:
--   * SP.page: the canvas Settings shows (the header, the tab row and a scroll frame per tab), nil until it is registered
--   * SP.infoText: the About card's lines; SP.packText and SP.sizeText: those of the Market Data card (FRV-817) and of the
--     Saved data card (FRV-1174) below it
--   * SP.tourButton, SP.tourGo: "Begin tutorial", or "Start over" and "Continue tutorial" (FRV-1283; ui/Tour.lua fills them)
--   * SP.listening: the binding button that listens for its new click (a row of bindRows below)
--   * SP.greyed: by control, whether it is greyed now (Widgets.lua sets it, the search's results show it)

local CreateFrame = CreateFrame
local tostring = tostring
local tonumber = tonumber
local ipairs = ipairs
local pairs = pairs
local type = type

FM.SettingsParts = {} -- the files of ui/settings/ share their top-level locals here
local SP = FM.SettingsParts
SP.greyed = {}

local REPORT_URL = "https://github.com/matejkadlec/forever-addons/issues"
SP.PACK_SOURCE = "Prices and days of the Market Data AddOn come from Blizzard's Battle.net API." -- (FRV-817)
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

local checkboxes = {}
local inputs = {}
local dropdowns = {}
local keyTexts = {} -- "key: U" right of Open marketplace and Open sniper (FRV-587): { text, binding }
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
-- the binding buttons of the Keybinds group (FRV-710): { button, id = an action of core/Clicks.lua }
local bindRows = {}
local ahKey = {} -- the row "Action key at the AH" (FRV-505): { button, note, catch = the frame that takes its key, listening }
-- the section checkboxes of the Tooltips tab (FRV-546): each with tipTab and tipSection (ui/RowTips.lua FM.ROW_TIP_TABS)
local sectionChecks = {}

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
local SCOPE_TIP = "All characters (default): this character uses the values every character on All characters shares. This character: its own values. It covers the Picks row, the tabs shown and their size (Tabs) and this page's Min. Craft profit and Min. Flip profit, Picks, material and logic settings, Count my other characters and the sniper's sounds, taskbar flash, price thresholds and vendor items, and the items removed from Selling; the rest of the page is the same on every character. The tabs' filters are always each character's own."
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
    tableMatRefHours = "A material bought on the AH costs at least the average of its cheapest price over these hours, so the few cheap units of one scan do not make a craft look good. When 3 times the units you need are listed for less, the price has fallen: it then costs what the last of those units costs. 0: the latest scan alone. 0 to 24 (default 8).",
    -- Craft materials: buying a material you can craft saves its crafting time, so it may cost a little more (FRV-69)
    tableTimePct = "How much dearer buying a material you could craft may be, for each second of crafting that buying saves. At 2, a craft of 3 seconds allows 6%. 0: always the cheaper way. 0 to 20 (default 2).",
    -- the Watchlist tab (FRV-145, trade/Watch.lua)
    levelUpMin = "Level up crafts one item at least this many times before the next one. Fewer only where the route ends, or for the last points before the next recipe can be learned. 1: any length, the cheapest recipe at every skill, however often it changes. 1 to 100 (default 15).",
    levelUpUsual = "After this many crafts of one item Level up compares every recipe again and starts a new span; the same recipe goes on where it is still the best. 1 to 300 (default 30).",
    levelUpUsualLow = "The same while the skill is under 75, where crafts are quick and cheap. 1 to 300 (default 50).",
    levelUpOptions = "How many recipes Level up lists for each span, the best first: tick the ones you want to craft. 1: only the best one. 1 to 5 (default 3).",
    watchMinUnits = "The price that counts is that of the Nth cheapest unit of others, so a single cheap unit does not trip Drops to. For new watches: each keeps its own, set in its dialog. 1 to 999 (default 1).",
    watchChangePct = "A new price watch's Changes by, in percent. Each watch keeps its own, set in its dialog. Whole numbers 1 to 999 (default 10).",
    watchQuietMin = "At most one notification per price watch in this many minutes, also after it was met and re-armed; it holds for every watch. 0: no quiet time. Whole numbers 0 to 999 (default 60).",
}

-- How the % and the amount of the Picks row's Invest and Profit combine with both boxes checked (FRV-126): one dropdown
-- each, its choices named by their outcome (FRV-585; "Either must apply" / "Both must apply" until 1.163)
local LOGIC_CHOICES = {
    tableInvestLogic = { { value = "either", text = "The larger budget" }, { value = "both", text = "The smaller budget" } },
    tableProfitLogic = { { value = "either", text = "One is enough" }, { value = "both", text = "Both are needed" } },
    tableListedLogic = { { value = "all", text = "All must apply" }, { value = "any", text = "At least one must apply" } }, -- FRV-1087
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
local THR_PCT_TIP = "Adds this % of the row's price to the price sent to the sniper, rounded up to a whole copper. 0.1 to 999, one decimal."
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

-- Vendor items (FRV-1319, FRV-1320): the tooltips of its controls
local VENDOR_TIP = "Checked (the default): a click that sends a pick or a craft to the sniper also sends the materials a vendor sells, at the vendor's price and the addition below at most. The plan still counts and names the vendor, and units you buy there come off the sniper. Not sent: an item whose vendor price is not known yet and one sold per auction. Unchecked: they are only named."
local VENDOR_PCT_TIP = "The sniper pays up to this % more than the vendor, rounded up to a whole copper. 0.1 to 999, one decimal (default 10, unchecked)."
local VENDOR_AMOUNT_TIP = "The sniper pays up to this much more than the vendor for each unit. Silver and copper 0 to 99 (default 1s, checked). With both boxes unchecked it pays the vendor's price at most."
local VENDOR_LOGIC_TIP = "With both boxes checked: Add higher value (default) adds the larger of the two to the vendor's price, Add lower value the smaller, Add sum of values both."
local VENDOR_ONLY_TIP = "Checked: only the items on the list go to the sniper, the other vendor items are named as before. Unchecked (the default): every vendor item goes; the list is kept. A change counts from the next click: what the sniper already has stays."
INPUT_TIPS.snipeVendorPct, INPUT_TIPS.snipeVendorAmount = VENDOR_PCT_TIP, VENDOR_AMOUNT_TIP

local LOGIC_TIPS = {
    tableInvestLogic = "With both boxes of Invest checked in the Picks row. The smaller budget (default): the plan stays within the % of your gold and within the amount. The larger budget: within at least one of the two.",
    tableProfitLogic = "With both boxes of Profit checked in the Picks row. One is enough (default): a pick passes when it earns the % per item or the amount per pick. Both are needed: it must earn both. The % of a craft sold per auction is what each unit is expected to bring, the unsold ones and their deposits counted.",
    tableListedLogic = "With several thresholds of Exclude already listed items ticked in the Picks filters. All must apply (default): an item you list is left out once your auctions of it reach every ticked one. At least one must apply: one reached is enough. A ticked \"at least 1 units\" or \"worth at least 1c\" then leaves out everything you list; the first of them is ticked by default, so raise its number or untick it.",
}
-- Which layer the Marketplace and the Sniper window show in (FRV-219, ui/Layers.lua): one dropdown each
local PRIORITY_TIPS = {
    windowMarket = "Where the Marketplace window sits among the others. Its own windows (item history, sticky tooltips, filters) stay above it.",
    windowSniper = "Where the Sniper window sits among the other windows.",
}
local PRIORITY_CHOICES_TIP = "Standard (default): like the game's own windows, the one you click comes to the front. Above the game's windows: always above them. Above all windows: above everything but menus and tooltips."
local PRIORITY_NOTE = "Same priority: the window you clicked last is on top."
local RESET_PLACES_TIP = "Every window of Forever Free Market opens where it does on a new install, the sniper at the Auction House's edge; the open ones move there now. Sizes and settings stay."

-- What the Sell tab's Length starts at (FRV-599, FM.SellListing)
local SELL_LENGTH_CHOICES = { { value = "auto", text = "Automatic" }, { value = "2", text = "2 hours" },
    { value = "8", text = "8 hours" }, { value = "24", text = "24 hours" } }
local SELL_LENGTH_TIP = "The auction length Selling starts every post with; the post bar can still change it for one post. Automatic (default): the longest of 2, 8 and 24 hours that is not expected to bring less than a shorter one; the lost deposit of an unsold listing counts. Another choice lists every item for that long, at the price that fits it. The picks, Min. price and the Expected result do not follow this setting."

local SELL_BID_TIP = "On: the post bar of Selling has a Bid box for an item sold per auction (gear, recipes, anything that does not stack). The price stays its buyout, and buyers can also bid from this amount up. Empty, the auction has a buyout only. Off (the default): no box, every post has a buyout only."

-- "Check price before selling at a loss" (FRV-1232)
local SELL_CHECK_TIP = "On (the default): when the price Selling filled in is less than the item cost you, its button reads Check price and a click posts nothing; an item without a known cost is checked when the price is under half of its usual price. Change the price, or right-click the button to sell at it anyway. A price you type yourself is never asked about. Off: the button always posts."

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

-- "Right-click an item while the AH is open" (FRV-1239): its choices (greyed as those above) and its tooltip
local AH_RIGHT_CHOICES = { { value = "sell", text = "Puts it into Selling" }, { value = "blizzard", text = "Puts it into Blizzard's Sell" } }
local function AHRightTip()
    local text = "Where an item you right-click in your bags goes at the Auction House. Puts it into Selling (the default): Selling shows with the item selected and its price checked. Puts it into Blizzard's Sell: the game's own Sell page shows with the item in its slot, whatever page was open. An item you drag onto Blizzard's Sell page stays there with either choice."
        .. "\n\nBlizzard's page fills in 1.5 times the vendor price until the listings have loaded, or when nobody else sells the item: check the price before you post."
    if FM.UseAuctionatorTabs() then
        return text .. "\n\nGreyed while Auctionator's tabs are used: there is no Selling then."
    end
    if FM.GetSettings().ahRightClick == "sell" and AHOpenBlocked("sell") then
        return text .. "\n\nSelling is off in Settings > Tabs: the item goes into Blizzard's Sell until it is on again."
    end
    return text
end

-- The order of every date (FRV-600, FM.FormatDate)
local DATE_CHOICES = { { value = "auto", text = "Automatic" }, { value = "mdy", text = "MM/DD/YYYY" },
    { value = "dmy", text = "DD.MM.YYYY" }, { value = "ymd", text = "YYYY-MM-DD" } }
local DATE_TIP = "How Forever Free Market writes a date in its windows, tooltips and chat lines. Automatic (default): the game's own order, month first, or day first on a British English client. Times and month names stay."

-- The color of the item tooltip's Disenchant line (FRV-1299; the numbers are LOSS of trade/Disenchant.lua)
local DISENCHANT_CHOICES = { { value = "optimized", text = "Optimized" }, { value = "profit", text = "Maximize profit" },
    { value = "leveling", text = "Maximize leveling" } }
local DISENCHANT_TIP = "The color of the Disenchant line. Green: it brings as much as selling the piece, or more. White: a little less, about even. Red: less than that. Selling is the AH after its cut, or a vendor when that is more; for a soulbound piece always a vendor. White is a loss of up to the higher of:"
    .. "\nOptimized (default): 3s, or 10% of the first gold and 5% of the rest; from Enchanting 60 as Maximize profit"
    .. "\nMaximize profit: 1s, or 5%"
    .. "\nMaximize leveling: 10s, or 20% of the first gold and 10% of the rest"
    .. "\nDisenchanting gives skill points only up to 60. The value is an estimate (~): Classic's chances at what the materials sell for."

-- The sniper's max units (FRV-506): the requirement's tooltip, "After adding an item without a plan to the sniper" with
-- its choices (the third greyed while the requirement is on, with why) and the footnote under it
local REQUIRE_UNITS_TIP = "On (the default): an item without max units is not searched or bought, its row says \"set max units\". So no item spends the whole budget by mistake. Off: an item without them buys whatever the budget allows."
local NO_PLAN_CHOICES = {
    { value = "dialog", text = "Ask for its max units" },
    { value = "focus", text = "Add it and put the cursor in its max units box" },
    { value = "none", text = "Add it without max units*" },
}
local NO_PLAN_TIP = "For an item sent to the sniper without a number of units, such as from a price watch's Snipe at. A craft's row always asks how many items to make instead, and sends all their materials. Ask for its max units (default): a small window asks, Enter adds it, Esc adds nothing."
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
    if string.find(settingKey, "^levelUp") and FM.TableFromTop then FM.TableFromTop("levelup") end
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

-- Handed on to the files after this one
SP.REPORT_URL, SP.AUTHOR_LINE, SP.CONTENT_W, SP.CONTENT_TOP = REPORT_URL, AUTHOR_LINE, CONTENT_W, CONTENT_TOP
SP.LINE_ABOVE, SP.GROUP_X, SP.GROUP_HEAD, SP.FIRST_HEAD_Y = LINE_ABOVE, GROUP_X, GROUP_HEAD, FIRST_HEAD_Y
SP.GROUP_GAP, SP.PAD, SP.CHECK_ROW, SP.VALUE_ROW, SP.CHILD_INDENT = GROUP_GAP, PAD, CHECK_ROW, VALUE_ROW, CHILD_INDENT
SP.COL2_X, SP.CONTROL_X, SP.SLIDER_W, SP.SLIDER_SAVE_DELAY = COL2_X, CONTROL_X, SLIDER_W, SLIDER_SAVE_DELAY
SP.GROUP_BACKDROP, SP.checkboxes, SP.inputs, SP.dropdowns = GROUP_BACKDROP, checkboxes, inputs, dropdowns
SP.keyTexts, SP.soundPickers, SP.dependents, SP.pageKeys = keyTexts, soundPickers, dependents, pageKeys
SP.tabChecks, SP.bindRows, SP.ahKey, SP.sectionChecks = tabChecks, bindRows, ahKey, sectionChecks
SP.PART_TIPS, SP.AuctionatorTip, SP.DropTablesTip = PART_TIPS, AuctionatorTip, DropTablesTip
SP.AutoScanTip, SP.AutoChatTip, SP.SCOPE_CHOICES, SP.SCOPE_TIP = AutoScanTip, AutoChatTip, SCOPE_CHOICES, SCOPE_TIP
SP.SCOPE_KEPT, SP.COIN, SP.COIN_COPPER, SP.INPUT_TIPS = SCOPE_KEPT, COIN, COIN_COPPER, INPUT_TIPS
SP.LOGIC_CHOICES, SP.PairChoices, SP.MIN_TIP, SP.THR_TIP = LOGIC_CHOICES, PairChoices, MIN_TIP, THR_TIP
SP.THR_GLOBAL_TIP, SP.THR_DYNAMIC_TIP, SP.THR_PCT_TIP = THR_GLOBAL_TIP, THR_DYNAMIC_TIP, THR_PCT_TIP
SP.VENDOR_TIP, SP.VENDOR_PCT_TIP, SP.VENDOR_AMOUNT_TIP = VENDOR_TIP, VENDOR_PCT_TIP, VENDOR_AMOUNT_TIP
SP.VENDOR_LOGIC_TIP, SP.VENDOR_ONLY_TIP = VENDOR_LOGIC_TIP, VENDOR_ONLY_TIP
SP.THR_AMOUNT_TIP, SP.THR_NAMES, SP.CHANNEL_TIP, SP.LOGIC_TIPS = THR_AMOUNT_TIP, THR_NAMES, CHANNEL_TIP, LOGIC_TIPS
SP.PRIORITY_TIPS, SP.PRIORITY_CHOICES_TIP, SP.PRIORITY_NOTE = PRIORITY_TIPS, PRIORITY_CHOICES_TIP, PRIORITY_NOTE
SP.RESET_PLACES_TIP, SP.SELL_LENGTH_CHOICES = RESET_PLACES_TIP, SELL_LENGTH_CHOICES
SP.SELL_LENGTH_TIP, SP.SELL_BID_TIP, SP.SELL_CHECK_TIP, SP.AH_OPEN_CHOICES = SELL_LENGTH_TIP, SELL_BID_TIP, SELL_CHECK_TIP, AH_OPEN_CHOICES
SP.AH_RIGHT_CHOICES, SP.AHRightTip = AH_RIGHT_CHOICES, AHRightTip
SP.DISENCHANT_CHOICES, SP.DISENCHANT_TIP = DISENCHANT_CHOICES, DISENCHANT_TIP
SP.AHOpenBlocked, SP.AHOpenTip, SP.DATE_CHOICES, SP.DATE_TIP = AHOpenBlocked, AHOpenTip, DATE_CHOICES, DATE_TIP
SP.REQUIRE_UNITS_TIP, SP.NO_PLAN_CHOICES, SP.NO_PLAN_TIP = REQUIRE_UNITS_TIP, NO_PLAN_CHOICES, NO_PLAN_TIP
SP.NO_PLAN_LOCKED, SP.NO_PLAN_KEPT, SP.NoPlanKept = NO_PLAN_LOCKED, NO_PLAN_KEPT, NoPlanKept
SP.NO_PLAN_NOTE, SP.WATCH_KEY, SP.WATCH_CHANNELS_NOTE = NO_PLAN_NOTE, WATCH_KEY, WATCH_CHANNELS_NOTE
SP.ListFilterChanged, SP.TAB_PAGE_NOTE, SP.GROUP_PAGE_NOTE = ListFilterChanged, TAB_PAGE_NOTE, GROUP_PAGE_NOTE
SP.TAB_AUCTIONATOR_NOTE, SP.AuctionatorTabsTip = TAB_AUCTIONATOR_NOTE, AuctionatorTabsTip
SP.TAB_LAST_NOTE, SP.GROUP_LAST_NOTE, SP.TAB_COL_W = TAB_LAST_NOTE, GROUP_LAST_NOTE, TAB_COL_W
SP.TAB_SIZE_TIP, SP.TAB_FONT_TIP, SP.SOUND_MENU_HEIGHT = TAB_SIZE_TIP, TAB_FONT_TIP, SOUND_MENU_HEIGHT
SP.HOVER_PREVIEW_DELAY = HOVER_PREVIEW_DELAY
