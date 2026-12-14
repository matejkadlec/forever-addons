local _, FM = ...

-- Settings page: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Marketplace
-- Shares the "Jim's Forever AddOns" parent category with the other Forever AddOns.
--
-- One page with tabs (FRV-255; until then one long column of options): a header on every tab (the title with the
-- version, the one-line description, Defaults and Settings scope at the top right), Blizzard's top tabs under it
-- (General, Marketplace, Tabs (FRV-330: which tabs the marketplace shows), Tooltips (FRV-546: what each tab's row
-- tooltip shows), Picks, Sniper, Watchlist, About; the tab used last comes back for the session), and on each tab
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
local CHILD_CATEGORY_NAME = "Marketplace"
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

-- The two parts' switches (FRV-253), both on by default. The marketplace's names the feed and Auctionator's prices only
-- where they are installed (FRV-432), read when the tooltip shows
local PART_TIPS = {
    market = function()
        local goOn = { "the scans" }
        if FM.FeedInstalled() then goOn[#goOn + 1] = "the feed" end
        goOn[#goOn + 1] = "your logs"
        goOn[#goOn + 1] = "the item tooltips"
        if FM.AuctionatorInstalled and FM.AuctionatorInstalled() then goOn[#goOn + 1] = "Auctionator's prices" end
        local list = table.concat(goOn, ", ", 1, #goOn - 1) .. " and " .. goOn[#goOn]
        return "Off: the marketplace does not open (U, the AH's FM: table button, " .. FM.SLASH_COMMAND .. ") and plans nothing; its options here are greyed. "
            .. list:sub(1, 1):upper() .. list:sub(2) .. " go on, so it finds everything current when you turn it on again."
    end,
    sniper = "Off: the sniper window does not open (Y, the AH's FM: snipe button, " .. FM.SLASH_COMMAND .. " snipe), nothing goes on the mouse wheel at the AH and the marketplace's Shift+click does not snipe. Its items and budgets are kept.",
}

-- The setting that writes our prices into Auctionator's price database (FRV-434: on by default, the maintainer's
-- decision, so the tooltip says what it does and how to stop it; FRV-432: greyed without Auctionator, and why)
local function AuctionatorTip()
    local text = "Writes " .. FM.DISPLAY_NAME .. "'s prices into Auctionator's price database: after every "
        .. FM.IfFeed("deep scan, feed import and search", "deep scan and search") .. " of an item, its lowest price and the units listed, the way Auctionator's own full scan stores them, so Auctionator's tooltip line, selling tab and price history stay current without a full scan of its own. On by default; untick it (or "
        .. FM.SLASH_COMMAND .. " auctionator off) to stop it."
    if not FM.AuctionatorInstalled or FM.AuctionatorInstalled() then return text end
    return FM.AUCTIONATOR_MISSING .. "\n\n" .. text
end

-- Settings scope (FRV-254): which values the marketplace's filters, the Picks row and this page's plan and row
-- settings use on the logged-in character
local SCOPE_CHOICES = { { value = "all", text = "All characters" }, { value = "char", text = "This character" } }
local SCOPE_TIP = "All characters (default): this character uses the values every character on All characters shares. This character: its own values. It covers the filters, the Picks row, the tabs' own filters, the tabs shown and their size (Tabs) and this page's Min. Craft profit and Min. Flip profit, Picks, material and logic settings, Count my other characters and the sniper's sounds and price thresholds; the rest of the page is the same on every character."
local SCOPE_KEPT = "The other scope's values are kept: switching back brings them back."

-- The long explanations of the inputs and sliders (their labels are short, FRV-255); the ranges are FM.SETTING_RANGE in
-- core/Core.lua
local COIN = { "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r" }
local COIN_COPPER = { 10000, 100, 1 }
local INPUT_TIPS = {
    -- Market table (FRV-559): Craft's and Flip's minimum profit per item, a % of what one item costs and / or an amount;
    -- Picks has its own Profit in its row since FRV-126
    tableMinCraftPct = "Craft lists only the crafts that earn at least this % of what one item costs them, per item after the AH cut, while its filter Is profitable is checked (unchecked, it lists every craft). 0 to 999 (default 10, checked).",
    tableMinCraftAmount = "Craft lists only the crafts that earn at least this much per item after the AH cut, while its filter Is profitable is checked. Silver and copper 0 to 99 (default 0, unchecked).",
    tableMinFlipPct = "Flip lists only the flips that earn at least this % of what one item costs, per item after the AH cut, its Vendor flips too. Every flip the Flip tab finds already earns its own floor: an AH flip at least 1s in all, a Vendor flip 10c per item. 0 to 999 (default 10, checked).",
    tableMinFlipAmount = "Flip lists only the flips that earn at least this much per item after the AH cut, its Vendor flips too. Silver and copper 0 to 99 (default 0, unchecked).",
    -- the sniper's offer and purchase sounds (FRV-560)
    snipeOfferGap = "At most one offer sound per item in this many seconds: an item whose offers come and go does not ping at every search. 0: no limit. Whole numbers 0 to 60 (default 1).",
    snipePurchaseGap = "At most one purchase sound per item in this many seconds: a purchase in several steps sounds once. Counted apart from the offer sound. 0: no limit. Whole numbers 0 to 60 (default 1).",
    -- Picks: a pick plans at most this share of what circulates of the item in 24h (C/24h), your listings included
    tableCircPct = "The most of an item's C/24h one pick may add to the AH, your listings on all characters included. 1 to 100 (default 25).",
    -- Picks: a commodity without sales of yours plans a first batch of at most this share of its C/24h (FRV-71)
    tableFirstPct = "A commodity you have no sales of plans a first batch of at most this share of its C/24h. 1 to 10 (default 2).",
    -- Craft materials: one bought on the AH costs at least its average cheapest price of these hours (FRV-196)
    tableMatRefHours = "A material bought on the AH costs at least the average of its cheapest price over these hours of " .. FM.IfFeed("scans and feed snapshots", "scans") .. ", each counted for the time until the next one, so the cheap listings of one scan no longer make a craft look good: they are often bought within minutes. A price that rose counts at what the AH asks now. With fewer than 3 prices in that time it looks further back, up to 24 hours; still fewer: the latest scan alone. Craft, Learn, Picks and the item tooltips follow it; Picks' buy steps still name what the AH asks now, and the sniper keeps its prices. 0: the latest scan alone. 0 to 24 (default 8).",
    -- Craft materials: buying a material you can craft saves its crafting time, so it may cost a little more (FRV-69)
    tableTimePct = "A material you can craft yourself is bought instead when buying it costs at most this many percent more than crafting it, per second of crafting one unit that buying saves (its cast time plus 0.5 s between crafts): at 2, a 3 s craft allows 6%. Craft, Picks and the item tooltips follow it. 0: always the cheaper route. A material whose cast time is not known yet (its recipe not read in the profession window) takes the cheaper route. 0 to 20 (default 2).",
    -- the Watchlist tab (FRV-145, trade/Watch.lua)
    watchMinUnits = "A new price watch's Min. units: the price that counts is that of the Nth cheapest unit of others, so a single cheap unit does not trip Drops to. Each watch keeps its own, set in its dialog. Whole numbers 1 to 999 (default 1).",
    watchChangePct = "A new price watch's Changes by, in percent. Each watch keeps its own, set in its dialog. Whole numbers 1 to 999 (default 10).",
    watchQuietMin = "At most one notification per price watch in this many minutes, also after it was met and re-armed; it holds for every watch. 0: no quiet time. Whole numbers 0 to 999 (default 60).",
}

-- How the % and the amount of the Picks row's Invest and Profit combine with both boxes checked (FRV-126): one dropdown
-- each, "Either must apply" / "Both must apply"
local LOGIC_CHOICES = { { value = "either", text = "Either must apply" }, { value = "both", text = "Both must apply" } }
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
local THR_DYNAMIC_TIP = "Checked (the default): each AH purchase of a pick goes to the sniper at the highest price at which the pick still earns your Profit minimum (the Picks row) when every unit it buys costs that much, never under the plan's \"up to\" and at most 1.5 times it. A craft pick raises all its AH materials by the same share, a flip pick prices on its Expected. A pick you added with your own max prices keeps them. Unchecked: the % and the amount below."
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
    tableInvestLogic = "With both boxes of Invest checked in the Picks row (the % of your gold and the amount set). Both must apply (default): the plan stays within both budgets, so the smaller one is the budget. Either must apply: within at least one of them, so the larger one. Allow a budget over your gold still applies to each.",
    tableProfitLogic = "With both boxes of Profit checked in the Picks row (the % of a unit's cost and the amount). Either must apply (default): a pick passes when it earns the % or the amount per item, so the lower of the two is the minimum. Both must apply: it must earn both, so the higher one.",
}
-- Which layer the Marketplace and the Sniper window show in (FRV-219, ui/Layers.lua): one dropdown each
local PRIORITY_TIPS = {
    windowMarket = "Where the Marketplace window sits among the other windows. Its own windows (item history, sticky tooltips, filters) follow it and stay above it.",
    windowSniper = "Where the Sniper window sits among the other windows.",
}
local PRIORITY_CHOICES_TIP = "Standard (default): like the game's own windows, the one you click comes to the front, so a click on the Auction House puts this window behind it. Above vanilla: always above the game's windows. Above anything: above everything but menus and tooltips; only a window with the same setting can be above it."
local PRIORITY_NOTE = "Same priority: the window you clicked last is on top."

-- The sniper's max units (FRV-506): the requirement's tooltip, "After adding an item without a plan to the sniper" with
-- its choices (the third greyed while the requirement is on, with why) and the footnote under it
local REQUIRE_UNITS_TIP = "On (the default): every sniped item needs its max units (Buy at most). An item without them is not searched or bought, its row says \"set max units\", and no way of adding an item leaves it without them. Off: an item without max units buys whatever the budget allows."
local NO_PLAN_CHOICES = {
    { value = "dialog", text = "Show \"Amount\" dialog" },
    { value = "focus", text = "Add it and focus \"max units\"" },
    { value = "none", text = "Add it without \"max units\"*" },
}
local NO_PLAN_TIP = "An item without a plan: one sent to the sniper without units and without max units of its own, from a marketplace row that buys no set number (Craft, Learn, Items), a pick without AH purchases or a price watch's Snipe at.\n\nShow \"Amount\" dialog (default): a small window asks for its max units; Enter adds it, Esc adds nothing.\nAdd it and focus \"max units\": it is added and the sniper window opens with its max units box focused; while max units are required it buys nothing until you type them.\nAdd it without \"max units\": it is added as it is and buys whatever the budget allows; only with Require max units in sniper off."
local NO_PLAN_LOCKED = "Turn off Require max units in sniper first."
local NO_PLAN_NOTE = "*Highly not recommended. A single item can waste your entire budget unintentionally. Only select if you know what you are doing."

-- The settings of the Watchlist tab (FRV-145, FRV-147, FRV-151): no input of the picks plan
local WATCH_KEY = { watchChat = true, watchText = true, watchSound = true, watchSoundKit = true, watchFlash = true,
    watchMinUnits = true, watchChangePct = true, watchQuietMin = true, watchLiveCheck = true }
local WATCH_CHANNELS_NOTE = "Once per check; held back in combat and after a loading screen."

-- The filters of the Craft and Flip lists set here (Hide outliers, Min. Craft profit and Min. Flip profit, FRV-559): a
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
local TAB_AH_NOTE = "Shown only while the Auction House is open."
local TAB_LAST_NOTE = "One tab outside the Auction House group always stays on, and this is the last one: turn another tab on first."
local GROUP_LAST_NOTE = "One tab outside the Auction House group always stays on, and the last ones on are in this group: turn a tab of another group on first."
local TAB_COL_W = 130 -- the tabs of a group side by side under its checkbox
-- Tab buttons (FRV-332): the tooltips of Tab size and Font size
local TAB_SIZE_TIP = "How large the marketplace window's tab buttons are: their height and padding. Medium (the default) is their size until 1.90. A size whose row of tabs would not fit the window with the tabs on above is greyed; turning more tabs on steps a size too wide down to the largest that fits."
local TAB_FONT_TIP = "How large the labels of the tab buttons are. Medium (the default) is their font until 1.90. A font too large for the tab size is greyed; a smaller tab size steps the font down to the largest it holds, a larger one does not raise it again."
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

-- After a change of the settings the plan or the windows read: the item tooltips (FM.dataVersion), the picks (an input
-- of the plan: plans again when there are numbers already) or the price watches, and the market table
local function Changed(settingKey)
    FM.dataVersion = (FM.dataVersion or 0) + 1 -- the item tooltips' material cost follows the buy or craft rate too
    if WATCH_KEY[settingKey] then
        if FM.WatchChanged then FM.WatchChanged() end
        if settingKey == "watchLiveCheck" and FM.RefreshSnipe then FM.RefreshSnipe() end -- the sniper's banner
        return
    end
    ListFilterChanged(settingKey)
    -- no input of the plan: the sniper's settings (its sounds and price thresholds, FRV-558, FRV-560: read when they
    -- apply) and Craft's and Flip's minimum profit (FRV-559: their lists only)
    if FM.trade and FM.PlanPicks and not (settingKey:find("^snipe") or LIST_FILTER_KEY[settingKey]) then FM.PlanPicks() end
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
-- holds the last tabs) on outside the Auction House group, and while the marketplace is off
local function ShowTabCheck(c)
    local checked, locked
    if c.tab then
        checked, locked = FM.TableTabChecked(c.tab), FM.TableTabLocked(c.tab)
    else
        checked, locked = FM.TableGroupChecked(c.group), FM.TableGroupLocked(c.group)
    end
    local on = FM.PartEnabled("market") and not locked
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

local function Refresh()
    if not page then return end
    local settings = FM.GetSettings()
    for _, checkbox in ipairs(checkboxes) do
        if checkbox.settingKey then checkbox:SetChecked(settings[checkbox.settingKey] and true or false) end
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
    for _, c in ipairs(tabChecks) do ShowTabCheck(c) end
    for _, c in ipairs(sectionChecks) do c:SetChecked(FM.RowTipSectionOn(c.tipTab, c.tipSection)) end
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

-- Defaults (the button at the top right, and Settings' "Restore All Defaults" through OnDefault): every setting of the
-- page back to its default, the two parts on again; the Settings scope stays as it is
local function ResetToDefaults()
    local settings = FM.GetSettings()
    for key in pairs(pageKeys) do
        if FM.PART_KEYS.market ~= key and FM.PART_KEYS.sniper ~= key then
            local value = FM.DEFAULTS[key]
            if type(value) == "table" then -- a copy (Tabs' tableTabs): the saved table is changed in place later
                local copy = {}
                for k, v in pairs(value) do copy[k] = v end
                value = copy
            end
            settings[key] = value
        end
    end
    -- the budget option off again: the Picks row's % back within 1 to 100 (FRV-250)
    local most = FM.PicksPctMax and FM.PicksPctMax(settings)
    if most and (tonumber(settings.tableInvestPct) or 0) > most then settings.tableInvestPct = most end
    for part in pairs(FM.PART_KEYS) do FM.SetPartEnabled(part, true) end
    if FM.LayersApply then FM.LayersApply() end
    FM.dataVersion = (FM.dataVersion or 0) + 1
    if FM.trade and FM.PlanPicks then FM.PlanPicks() end
    if FM.RefreshTable then FM.RefreshTable() end
    if FM.WatchChanged then FM.WatchChanged() end
    if FM.SnipeUnitsRuleChanged then FM.SnipeUnitsRuleChanged() end -- max units required again (FRV-506)
    Refresh()
    FM.Print("Marketplace settings restored to their defaults.")
end
FM.SettingsPageReset = ResetToDefaults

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
        checkbox.replan = def.replan
        checkbox:SetScript("OnClick", function(self)
            local key = self.settingKey
            local settings = FM.GetSettings()
            settings[key] = self:GetChecked() and true or false
            FM.dataVersion = (FM.dataVersion or 0) + 1 -- refresh tooltip lines
            -- your other characters' recipes come or go with Count my other characters (FRV-12): read again
            if key == "stockOtherChars" then FM.sources = nil end
            if self.replan then
                -- an input of the picks plan: off again, the % goes back within 1 to 100 (FRV-95, FRV-250), and the plan follows
                local most = FM.PicksPctMax and FM.PicksPctMax(settings)
                if most and (tonumber(settings.tableInvestPct) or 0) > most then settings.tableInvestPct = most end
                if FM.trade and FM.PlanPicks then FM.PlanPicks() end
            end
            if WATCH_KEY[key] then
                if FM.WatchChanged then FM.WatchChanged() end
                if key == "watchLiveCheck" and FM.RefreshSnipe then FM.RefreshSnipe() end -- the sniper's banner
            end
            ListFilterChanged(key)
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
        if def.ah then text = text .. " " .. TAB_AH_NOTE end
        ShowTip(self, nil, def.label, text, locked and (self.tabId and TAB_LAST_NOTE or GROUP_LAST_NOTE) or nil)
    end)
    checkbox:SetScript("OnLeave", HideTip)
    if checkbox.SetMotionScriptsWhileDisabled then checkbox:SetMotionScriptsWhileDisabled(true) end
    tabChecks[#tabChecks + 1] = { checkbox = checkbox, tab = def.tab, group = def.group }
    return checkbox
end

-- The label of a value row; the row's control sits at CONTROL_X on its middle
local function RowLabel(g, text, indent)
    local label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", g.box, "TOPLEFT", 16 + (indent or 0), g.y - VALUE_ROW / 2)
    label:SetText(text)
    return label
end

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

-- A percentage or hours (FRV-255): Blizzard's slider with steppers (MinimalSliderWithSteppersTemplate, the one of the
-- Settings window's own sliders) and a box with the value after it, which you can type into; each follows the other.
-- A value from the slider is saved once it rests (SLIDER_SAVE_DELAY), so a drag plans the picks once
local function SliderRow(g, def)
    local label = RowLabel(g, def.label)
    local range = FM.SETTING_RANGE[def.key]
    local slider = CreateFrame("Frame", nil, g.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_W, 20)
    AtControl(g, slider)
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

-- Blizzard's dropdown (WowStyle1DropdownTemplate, as the market table's) at CONTROL_X. kind "logic": "Either must
-- apply" / "Both must apply", saved and the picks planned again (FRV-126); kind "priority": a window's layer, applied
-- at once (FRV-219, FM.LayersApply); kind "pair": a pair's "When both are checked:" (FRV-558, FRV-559) with def.verb
-- ("Add", "Min."); kind "channel": a sound's channel (FRV-560, FM.SOUND_CHANNELS). def.tip: the tooltip of a "pair" or
-- "channel"; def.needs: greyed while it returns false
local function DropdownRow(g, def)
    local label = RowLabel(g, def.label, def.indent)
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(150)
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
            local choices = LOGIC_CHOICES
            if def.kind == "priority" then
                choices = FM.WINDOW_PRIORITIES or {}
            elseif def.kind == "pair" then
                choices = PairChoices(def.verb)
            elseif def.kind == "channel" then
                choices = FM.SOUND_CHANNELS
            end
            for _, choice in ipairs(choices) do root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value) end
        end)
    end
    if def.kind == "priority" then
        HookTip(dd, def.label, PRIORITY_TIPS[def.key] .. "\n\n" .. PRIORITY_CHOICES_TIP, PRIORITY_NOTE)
    else
        HookTip(dd, def.title or def.label, def.tip or LOGIC_TIPS[def.key])
    end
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
-- choice greyed then with its reason as its tooltip; a pick saves at once. Its long label takes two lines left of it
local function NoPlanRow(g, def)
    local label = RowLabel(g, def.label)
    label:SetWidth(CONTROL_X - 16 - 8)
    label:SetJustifyH("LEFT")
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(230)
    AtControl(g, dd)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.SnipeNoPlanMode() == value end
            local function SetSelected(value) FM.GetSettings()[def.key] = value end
            for _, choice in ipairs(NO_PLAN_CHOICES) do
                local radio = root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value)
                if choice.value == "none" and FM.SnipeUnitsRequired() and radio then
                    if radio.SetEnabled then radio:SetEnabled(false) end
                    if radio.SetTooltip then
                        radio:SetTooltip(function(tooltip) GameTooltip_SetTitle(tooltip, NO_PLAN_LOCKED) end)
                    end
                end
            end
        end)
    end
    HookTip(dd, def.label, NO_PLAN_TIP)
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

-- Every tab with its groups. The grouping is FRV-255's; Watchlist is a tab of its own (FRV-145, FRV-147 and FRV-151
-- came after the ticket: nine controls that would make the Marketplace tab scroll); Tabs (FRV-330) shows or hides the
-- marketplace's tabs, Tooltips (FRV-546) chooses what their row tooltips show (eight tabs fit the strip, a ninth would not)
local TAB_NAMES = { "General", "Marketplace", "Tabs", "Tooltips", "Picks", "Sniper", "Watchlist", "About" }

local BUILD = {}

function BUILD.General(tab)
    local g = Group(tab, "Parts")
    Check(g, { part = "market", label = "Enable marketplace", tip = PART_TIPS.market })
    Check(g, { part = "sniper", label = "Enable sniper", tip = PART_TIPS.sniper }, 2)
    EndGroup(g)

    g = Group(tab, "Scanning")
    Check(g, { key = "autoDeepScan", label = "Deep scan when the AH opens",
        tip = "A deep scan of the whole Auction House each time you open it, every 15 minutes at most (the AH allows one per 15 minutes). Off: only when you start one (FM: scan at the AH, " .. FM.SLASH_COMMAND .. " scan)." })
    -- scan/DeepScan.lua scans again only while both are on (FRV-251)
    Check(g, { key = "rescanWhileOpen", parent = "autoDeepScan", label = "Repeat every 15 min while it stays open",
        tip = "Deep scan again every 15 minutes while the Auction House stays open. Works only with Deep scan when the AH opens: greyed while it is off, its own choice kept." })
    EndGroup(g)

    g = Group(tab, "Integration and display")
    -- the labels of FRV-251; the old ones are the tooltips
    Check(g, { key = "feedAuctionator", label = "Feed Auctionator from Forever Marketplace", tip = AuctionatorTip,
        needs = FM.AuctionatorInstalled })
    Check(g, { key = "chatSummary", label = "Chat line after each saved scan",
        tip = "One chat line after each " .. FM.IfFeed("deep scan or feed import", "deep scan") .. " is saved: how many items, what changed." })
    EndGroup(g)

    g = Group(tab, "Windows")
    DropdownRow(g, { key = "windowMarket", kind = "priority", label = "Marketplace window priority", part = "market" })
    DropdownRow(g, { key = "windowSniper", kind = "priority", label = "Sniper window priority", part = "sniper" })
    Text(g, PRIORITY_NOTE, "GameFontDisableSmall", CONTROL_X)
    local open = Button(g, "Open marketplace", 160, function() FM.OpenTable() end, nil, "market")
    Button(g, "Open sniper", 130, function() FM.ShowSnipe() end, 14 + 160 + 10, "sniper")
    g.y = g.y - 30
    EndGroup(g)
    return open
end

function BUILD.Marketplace(tab)
    local g = Group(tab, "Table")
    Check(g, { key = "tableNoOutliers", part = "market", label = "Hide outliers",
        tip = "Hides rows whose PPG is far off the rest of their tab, and vendor items listed at 10 times their price or more." })
    -- the Items tab (FRV-77, "Database" until 1.88, FRV-328): Ctrl+Alt+click on an item in the bags, the bank, a chat
    -- link, the profession window, ...
    Check(g, { key = "databaseClick", part = "market", label = "Ctrl+Alt+click an item: find it in the Items tab",
        tip = "On (the default): Ctrl+Alt+click on an item in your bags, the bank, a chat link, the character window, loot, the Auction House's lists or the profession window (the product and its reagents) opens the marketplace on its Items tab (All items) with that item found. Off: those clicks do only what the game and your other AddOns do." })
    EndGroup(g)

    -- FRV-559 (one amount for both, Min. profit per item, until 1.154): each tab's minimum profit per item
    g = Group(tab, "Rows")
    MinProfitRows(g, "tableMinCraft", "Min. Craft profit when \"Is profitable\" is checked", "Min. Craft profit")
    MinProfitRows(g, "tableMinFlip", "Min. Flip profit", "Min. Flip profit")
    EndGroup(g)

    -- these two feed the item tooltips' cost too: never greyed
    g = Group(tab, "Materials")
    SliderRow(g, { key = "tableMatRefHours", label = "Material price: average of the last", suffix = "hours" })
    SliderRow(g, { key = "tableTimePct", label = "Buy a craftable material up to", suffix = "% / s saved" })
    EndGroup(g)

    -- FRV-11: what your other characters hold, in the tooltips ("Also on") and in Picks; FRV-12: their professions on
    -- Craft, Learn and Picks; never greyed (the item tooltip shows it with the marketplace off too)
    g = Group(tab, "Characters")
    Check(g, { key = "stockOtherChars", replan = true, label = "Count my other characters",
        tip = "On (the default): what your other characters of this realm and faction hold (their bags, bank and mailbox as last seen on them) shows in the item tooltip and the marketplace's row tooltips as \"Also on\", and Picks uses it: their materials after your own and before anything is bought, their units for sale with yours. Their professions count too (read from ForeverArtisan): Craft, Learn and Picks list their recipes with a Character column, and the profession dropdown has their professions. Off: only the character you are logged in with counts." })
    EndGroup(g)
end

-- One group per group of the marketplace's tab strip (ui/table/Tabs.lua, FRV-329), its header in the group's color: a checkbox
-- for the whole group, its tabs side by side under it; every tab on by default. The saved table is tableTabs (the
-- Settings scope covers it); Defaults turns every tab on again. Under them Tab buttons: the tabs' size and font
-- (FRV-332, the Settings scope covers them too; Defaults: Medium and Medium)
function BUILD.Tabs(tab)
    pageKeys.tableTabs = tab.name
    for _, group in ipairs(FM.TableTabGroups and FM.TableGroupTabs and FM.TableTabGroups() or {}) do
        local g = Group(tab, group.name)
        local c = group.color
        if c and g.header.SetTextColor then g.header:SetTextColor(c[1], c[2], c[3]) end
        local list = FM.TableGroupTabs(group.id)
        local names, ah = {}, false
        for _, t in ipairs(list) do
            names[#names + 1] = t.label
            ah = ah or t.ahOnly == true
        end
        TabCheck(g, { group = group.id, label = "All " .. group.name .. " tabs", ah = ah,
            tip = "Shows or hides every tab of the " .. group.name .. " group: " .. table.concat(names, ", ") .. "." })
        for i, t in ipairs(list) do
            TabCheck(g, { tab = t.id, label = t.label, tip = FM.GUIDE.tabs[t.id] and FM.GUIDE.tabs[t.id].text or ("The " .. t.label .. " tab."), ah = t.ahOnly }, i)
        end
        g.y = g.y - CHECK_ROW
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
        FM.dataVersion = (FM.dataVersion or 0) + 1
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
        tip = "On (the default): a row of the marketplace shows its tooltip on hover, with the sections ticked below. Off: no row tooltip on any tab; Alt+click still opens a row's sticky window. The choices below are kept." })
    Check(g, { key = "rowTipMaterialNotes", part = "market", parent = "rowTips", label = "Extended Materials tooltip",
        tip = "On (the default): the grey notes under a material line (its 8h average price, how much dearer the other way is, a vendor's price). Off: only the red notes and the ones that explain why the dearer way is taken." })
    Check(g, { key = "rowTipResultMore", part = "market", parent = "rowTips", label = "Extended Result tooltip",
        tip = "Off (the default): Result per craft shows the cost, what it brings after the AH's 5% cut and the profit. On: also the PPG, the craft time, the PPH, the most its main material may cost, the minimum price and today's break-even." }, 2)
    Check(g, { key = "rowTipHints", part = "market", parent = "rowTips", label = "Click hints",
        tip = "On (the default): the blue lines at the bottom of a row tooltip that name what each click does. Off: none." })
    -- FRV-553: not under the master (with it off, Shift is the only way to a row tooltip); clickable only while a switch
    -- above shortens a row tooltip (FM.RowTipShortened), else greyed with its choice kept
    Check(g, { key = "rowTipShiftFull", part = "market", label = "Show full tooltip while holding Shift",
        needs = function() return FM.RowTipShortened == nil or FM.RowTipShortened() end,
        tip = "On (the default): while you hold Shift on a row, its tooltip is the full one: every section, also those unticked below, both Extended parts and the click hints. With Enable row tooltips off, a row shows its tooltip only while Shift is held. Greyed while nothing here shortens a row tooltip. Off: Shift changes nothing on a row. Shift+Alt+click opens the full tooltip as a window either way." })
    local note = Text(g, "A tab with every section unticked shows no tooltip.", "GameFontHighlightSmall", TIP_NAME_X + 6)
    dependents[#dependents + 1] = { controls = {}, texts = { note }, part = "market", parent = "rowTips" }
    EndGroup(g)

    pageKeys.rowTipSections = tab.name
    local groups = {}
    for _, group in ipairs(FM.TableTabGroups and FM.TableTabGroups() or {}) do groups[group.id] = group end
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
    Check(g, { key = "tooltip", label = "Show auction house pricing on item tooltips",
        tip = "The AH price, your cost and the sell prices on item tooltips." })
    -- FRV-155, FRV-186: on = the tooltips of the table's inputs, dropdowns and checkboxes only while Shift is held (rows,
    -- headers, tabs and buttons show theirs on hover either way); off = all of them on plain hover, as until 1.46
    Check(g, { key = "tableShiftTips", part = "market", label = "Input tooltips only while Shift is held",
        tip = "On (the default): the tooltips of the marketplace's inputs, dropdowns and checkboxes show only while Shift is held; rows, headers, tabs and buttons show theirs on hover either way. Off: all of them on hover." })
    EndGroup(g)
end

function BUILD.Picks(tab)
    local g = Group(tab, "Budget")
    -- Picks (FRV-95, FRV-250): the budget row's % up to 999 and any amount set by hand, the plan sized as if you had that
    -- gold; off, the % stays 1 to 100 and an amount over your gold is capped there
    Check(g, { key = "tablePicksOverGold", part = "market", replan = true, label = "Allow a budget over your gold (up to 999%)",
        tip = "Off (the default): the Picks row's Invest % is 1 to 100 and an amount set by hand is capped at your gold. On: up to 999% and any amount, the plan sized as if you had that gold. Turning it off brings a % over 100 back to 100." })
    local caption = Text(g, "When % and amount are both checked in the Picks row:", "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "market" }
    DropdownRow(g, { key = "tableInvestLogic", kind = "logic", label = "Invest", indent = CHILD_INDENT, part = "market" })
    DropdownRow(g, { key = "tableProfitLogic", kind = "logic", label = "Profit", indent = CHILD_INDENT, part = "market" })
    EndGroup(g)

    -- Picks (FRV-389): which thresholds "Exclude already listed items" uses; one unchecked is not used and has no row in
    -- the Filters dialog (FM.FilterRowPresent). One column, no second one: the tab has little room
    g = Group(tab, "Thresholds")
    caption = Text(g, "For \"Exclude already listed items\" in the Picks filters:", "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "market" }
    local THRESHOLD_TIP = "Checked: \"Exclude already listed items\" uses this threshold, and the Picks filters show it. Unchecked: it is off, not used and not in the Filters dialog."
    for _, t in ipairs({ { "tableListedCountOn", "Listed items count threshold", "checked" },
        { "tableListedValueOn", "Listed items value threshold", "unchecked" },
        { "tableListedShare8On", "Listed share threshold C/8h", "checked" },
        { "tableListedShare24On", "Listed share threshold C/24h", "unchecked" } }) do
        Check(g, { key = t[1], part = "market", replan = true, label = t[2],
            tip = THRESHOLD_TIP .. " Default " .. t[3] .. "." })
    end
    EndGroup(g)

    g = Group(tab, "Plan size")
    -- Picks (FRV-268): each new plan chooses how many picks it has; off, the Picks row's [N] sets it as before
    Check(g, { key = "tablePicksDynamic", part = "market", replan = true, label = "Dynamic picks count",
        tip = "On (the default): each new plan chooses how many picks it has from the budget, the Profit and the candidates on the AH, and gold a pick cannot use goes to the picks that can. The Picks row's input shows that number and is greyed. Off: you set the number in the Picks row, as before; the last number you set is kept." })
    SliderRow(g, { key = "tableCircPct", label = "Share of an item's C/24h per pick", part = "market" })
    SliderRow(g, { key = "tableFirstPct", label = "First batch without your sales", suffix = "% of C/24h", part = "market" })
    EndGroup(g)
end

function BUILD.Sniper(tab)
    local g = Group(tab, "Purchases")
    -- the sniper: its offer and purchase sounds (FRV-560; one switch for both until 1.154, FRV-45), and a second wheel
    -- step (or Confirm click) for every purchase, which the game may also switch on by itself when it blocks the
    -- automatic confirm
    SniperSoundRows(g, "Offer", "Enable offer sound",
        "A sound when the sniper finds a new offer of an item at your price (default off; a map ping).", "MAP_PING")
    SniperSoundRows(g, "Purchase", "Enable purchase sound",
        "A sound when the sniper bought (default off; a coin).", "LOOT_WINDOW_COIN_SOUND")
    Check(g, { key = "snipeConfirmClick", part = "sniper", label = "Confirm every purchase with a second wheel step",
        tip = "Off (the default): a wheel step buys at once. On: the first step asks the server for the price, a second step (or Confirm) buys. The game may switch it on by itself when it blocks the automatic confirm; the chat line then names this option." })
    EndGroup(g)

    -- FRV-506: no item snipes without its max units unless you allow it, and what an item without a plan does
    g = Group(tab, "Max units")
    Check(g, { key = "snipeRequireUnits", part = "sniper", label = "Require max units in sniper", tip = REQUIRE_UNITS_TIP })
    NoPlanRow(g, { key = "snipeNoPlan", part = "sniper", label = "After adding an item without a plan to the sniper" })
    local note = Text(g, NO_PLAN_NOTE)
    dependents[#dependents + 1] = { controls = {}, texts = { note }, part = "sniper" }
    EndGroup(g)

    -- FRV-558 (trade/SnipePrice.lua): what a snipe from the marketplace's table adds to the table's price, per tab
    g = Group(tab, "Price thresholds")
    local intro = Text(g, "Added to the table's price when you snipe from a tab of the marketplace (Shift+click, the row menu), rounded up to a whole copper. A price watch's Snipe at, the \"Add item to Picks...\" and \"Snipe materials...\" dialogs and the sniper window send your prices as they are.")
    dependents[#dependents + 1] = { controls = {}, texts = { intro }, part = "sniper" }
    for _, section in ipairs(FM.SNIPE_THR_SECTIONS) do ThresholdRows(g, section) end
    EndGroup(g)
end

function BUILD.Watchlist(tab)
    local g = Group(tab, "Notifications")
    -- how a met watch says so (FRV-147): the chat line of FRV-145, the text on the screen, the sound with its list and
    -- play button, the taskbar flash; each applies at once
    Check(g, { key = "watchChat", part = "market", label = "Chat line when a watch is met",
        tip = "One chat line when a check (" .. FM.IfFeed("a deep scan, a feed import, a search of the item", "a deep scan or a search of the item") .. ") finds price watches met: the items, their prices (a click opens the history), their conditions and where the prices come from. Off: no line, Items > Watchlist still shows them met (default on)." })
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
        tip = "On (the default): while the sniper window is open at the Auction House, the watched items are searched too: one per round after the sniped items (a round takes one search longer), with nothing to snipe one about every 2 seconds. A met watch is reported within about a minute instead of at the next deep scan. About 30 watched items are checked within a minute beside the snipes, more of them more slowly; the deep scan covers all of them every 15 minutes anyway. They wait while a hit waits for the wheel, in combat, during a deep scan and on Blizzard's Buy and Sell pages. Needs the marketplace and the sniper on." })
    EndGroup(g)
end

function BUILD.About(tab)
    local g = Group(tab, "Forever Marketplace [Core]")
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
                    -- every view of those values shows the other scope's at once
                    if FM.trade and FM.PlanPicks then FM.PlanPicks() end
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
    title:SetText("|cFFFF8000Forever|r Marketplace |cFF0070DD[Core]|r")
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
    defaults:SetScript("OnClick", ResetToDefaults)
    defaults:SetScript("OnEnter", function(self)
        ShowTip(self, nil, "Defaults", "Every setting of every tab back to its default, the marketplace and the sniper on. The Settings scope stays.")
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
    -- Settings' own callbacks: its "Restore All Defaults" and a refresh when the page is shown
    page.OnDefault = ResetToDefaults
    page.OnRefresh = Refresh

    local parentPanel = EnsureForeverAddOnsCategory()
    FM.settingsCategory = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, FM.settingsCategory)
    Refresh()
end

-- The page on the tab used last (the market table's gear, FRV-249, and /fm options)
function FM.OpenSettings()
    if FM.settingsCategory then OpenCategory(FM.settingsCategory) end
end
