local _, FM = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Marketplace
-- Shares the "Jim's Forever AddOns" parent category with the other Forever AddOns.

local CreateFrame = CreateFrame
local string_format = string.format
local math_floor = math.floor
local tostring = tostring
local tonumber = tonumber
local ipairs = ipairs

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Marketplace"
local CHILD_DESCRIPTION = "Auction House logger, marketplace and sniper"

local panel -- the page's content: the scroll child of the canvas Settings shows (FRV-145: the page scrolls)
local checkboxes = {}
local inputs = {}
local infoText
-- the controls that belong to a part (FRV-253: greyed while it is off) or to a checkbox above them (FRV-251:
-- "Deep scan again" while "Deep scan automatically" is off): { controls, part, parent, label, texts, fade, checkbox }
local dependents = {}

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

-- The checkboxes' rows are 26 px apart, their own height (30 until 1.46, FRV-155 review round 1: with the tenth one the
-- rows under them ran past the settings canvas, about 600 px, Blizzard_SettingsPanel.xml; 27 until 1.59: the note under
-- the window priority dropdowns needs the 10 px, FRV-219). part: the part of the AddOn an option belongs to (greyed
-- while it is off, FRV-253); parent: the checkbox it depends on (indented under it, greyed while it is off, FRV-251);
-- tip: its tooltip; beside: on the row of the option before it, right of its text (FRV-268: the page had no free row
-- for "Dynamic picks count", so the two short display options share one; the canvas is about 601 x 665 px)
local CHECK_PITCH = 26
local CHILD_INDENT = 20
local OPTIONS = {
    { key = "autoDeepScan", label = "Deep scan automatically when the Auction House opens (every 15 min at most)" },
    -- scan/DeepScan.lua scans again only while both are on (FRV-251)
    { key = "rescanWhileOpen", label = "Deep scan again every 15 min while the Auction House stays open", parent = "autoDeepScan",
        tip = "Works only with Deep scan automatically when the Auction House opens: greyed while it is off, its own choice kept." },
    -- the labels of FRV-251; the old ones are the tooltips
    { key = "feedAuctionator", label = "Feed Auctionator from Forever Marketplace",
        tip = "Keeps Auctionator's prices fed from our data, so Auctionator needs no full scan of its own." },
    { key = "tooltip", label = "Show auction house pricing on item tooltips",
        tip = "The AH price, your cost and the sell prices on item tooltips." },
    { key = "chatSummary", label = "One chat line after each saved scan", beside = true },
    { key = "tableNoOutliers", part = "market", label = "Marketplace: hide outliers (PPG far off the rest of a tab, vendor items listed at 10x+)" },
    -- FRV-155, FRV-186: on = the tooltips of the table's inputs, dropdowns and checkboxes only while Shift is held (rows,
    -- headers, tabs and buttons show theirs on hover either way); off = all of them on plain hover, as until 1.46
    { key = "tableShiftTips", part = "market", label = "Marketplace: tooltips of inputs, dropdowns and checkboxes only while Shift is held" },
    -- the Database tab (FRV-77): Ctrl+Alt+click on an item in the bags, the bank, a chat link, the profession window, ...
    { key = "databaseClick", part = "market", label = "Ctrl+Alt+click an item: find it in the Database tab",
        tip = "On (the default): Ctrl+Alt+click on an item in your bags, the bank, a chat link, the character window, loot, the Auction House's lists or the profession window (the product and its reagents) opens the marketplace on its Database tab with that item found. Off: those clicks do only what the game and your other AddOns do." },
    -- Picks (FRV-95, FRV-250): the budget row's % up to 999 and any amount set by hand, the plan sized as if you had that
    -- gold; off, the % stays 1 to 100 and an amount over your gold is capped there (1 to 90 and 90% of it until 1.75)
    { key = "tablePicksOverGold", part = "market", label = "Allow picks budget over current gold (% over 100 up to 999, any amount set)", replan = true,
        tip = "Off (the default): the Picks row's Invest % is 1 to 100 and an amount set by hand is capped at your gold. On: up to 999% and any amount, the plan sized as if you had that gold. Turning it off brings a % over 100 back to 100." },
    -- Picks (FRV-268): each new plan chooses how many picks it has; off, the Picks row's [N] sets it as before
    { key = "tablePicksDynamic", part = "market", label = "Dynamic picks count", replan = true,
        tip = "On (the default): each new plan chooses how many picks it has from the budget, the Profit and the candidates on the AH, and gold a pick cannot use goes to the picks that can. The Picks row's input shows that number and is greyed. Off: you set the number in the Picks row, as before; the last number you set is kept." },
    -- the sniper (FRV-45): its two sounds, and a second wheel step (or Confirm click) for every purchase, which the game
    -- may also switch on by itself when it blocks the automatic confirm
    { key = "snipeSound", part = "sniper", label = "Sniper: sounds for an offer and a purchase" },
    { key = "snipeConfirmClick", part = "sniper", label = "Sniper: confirm every purchase with a second wheel step" }
}

-- The two parts' switches at the top of the page (FRV-253), both on by default
local PARTS = {
    { part = "market", label = "Enable marketplace",
        tip = "Off: the market table does not open (U, the AH's FM: table button, " .. FM.SLASH_COMMAND .. ") and plans nothing; its options here are greyed. The scans, the feed, your logs, the item tooltips and Auctionator's prices go on, so it finds everything current when you turn it on again." },
    { part = "sniper", label = "Enable sniper",
        tip = "Off: the sniper window does not open (Y, the AH's FM: snipe button, " .. FM.SLASH_COMMAND .. " snipe), nothing goes on the mouse wheel at the AH and the market table's Shift+click does not snipe. Its items and budgets are kept." },
}

-- Settings scope (FRV-254): which values the marketplace's filters, the Picks row and this page's plan and row
-- settings use on the logged-in character
local SCOPE_CHOICES = { { value = "all", text = "All characters" }, { value = "char", text = "This character" } }
local SCOPE_TIP = "All characters (default): this character uses the values every character on All characters shares. This character: its own values. It covers the filters, the Picks row, the tabs' own filters and this page's minimum profit, Picks, material and logic settings; the rest of the page is the same on every character."
local SCOPE_KEPT = "The other scope's values are kept: switching back brings them back."

-- The number inputs (FRV-86); the ranges are FM.SETTING_RANGE in core/Core.lua
local COIN = { "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r" }
local COIN_COPPER = { 10000, 100, 1 }
local INPUT_TIPS = {
    -- Market table: rows earning less per item are hidden (cheap cooking with a big profit per 1g but a few copper); Picks
    -- has its own Profit in its row since FRV-126
    tableMinProfit = "Rows of the Craft, Vendor and Flip tabs that earn less per item are hidden, crafts without a known profit too (on Craft while its filter Is profitable is checked: unchecked, it lists every craft). Picks has its own minimum: Profit in its row. 0g 0s 0c: no minimum. Whole numbers, silver and copper 0 to 99 (default 0g 0s 1c).",
    -- Picks: a pick plans at most this share of what circulates of the item in 24h (C/24h), your listings included
    tableCircPct = "The most of an item's C/24h one pick may add to the AH, your listings on all characters included. Whole numbers 1 to 100 (default 25).",
    -- Picks: a commodity without sales of yours plans a first batch of at most this share of its C/24h (FRV-71)
    tableFirstPct = "A commodity you have no sales of plans a first batch of at most this share of its C/24h. Whole numbers 1 to 10 (default 2).",
    -- Craft materials: one bought on the AH costs at least its average cheapest price of these hours (FRV-196)
    tableMatRefHours = "A material bought on the AH costs at least the average of its cheapest price over these hours of scans and feed snapshots, each counted for the time until the next one, so the cheap listings of one scan no longer make a craft look good: they are often bought within minutes. A price that rose counts at what the AH asks now. With fewer than 3 prices in that time it looks further back, up to 24 hours; still fewer: the latest scan alone. Craft, Learn, Picks and the item tooltips follow it; Picks' buy steps still name what the AH asks now, and the sniper keeps its prices. 0: the latest scan alone. Whole numbers 0 to 24 (default 8).",
    -- Craft materials: buying a material you can craft saves its crafting time, so it may cost a little more (FRV-69)
    -- the Watchlist section (FRV-145, trade/Watch.lua)
    watchMinUnits = "A new price watch's Min. units: the price that counts is that of the Nth cheapest unit of others, so a single cheap unit does not trip Drops to. Each watch keeps its own, set in its dialog. Whole numbers 1 to 999 (default 1).",
    watchChangePct = "A new price watch's Changes by, in percent. Each watch keeps its own, set in its dialog. Whole numbers 1 to 999 (default 10).",
    watchQuietMin = "At most one notification per price watch in this many minutes, also after it was met and re-armed; it holds for every watch. 0: no quiet time. Whole numbers 0 to 999 (default 60).",
    tableTimePct = "A material you can craft yourself is bought instead when buying it costs at most this many percent more than crafting it, per second of crafting one unit that buying saves (its cast time plus 0.5 s between crafts): at 2, a 3 s craft allows 6%. Craft, Picks and the item tooltips follow it. 0: always the cheaper route. A material whose cast time is not known yet (its recipe not read in the profession window) takes the cheaper route. Whole numbers 0 to 20 (default 2).",
}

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

-- The settings of the Watchlist section (FRV-145, FRV-147): no input of the picks plan; its Defaults button resets them
local WATCH_KEYS = { "watchChat", "watchText", "watchSound", "watchSoundKit", "watchFlash", "watchMinUnits",
    "watchChangePct", "watchQuietMin" }
-- How a met watch says so (FRV-147, ui/WatchAlert.lua): one checkbox each, the sound with its dropdown and play button
local WATCH_CHANNELS = {
    { key = "watchChat", name = "WatchChat", label = "Chat line when a watch is met",
        tip = "One chat line when a check (a deep scan, a feed import, a search of the item) finds price watches met: the items, their prices (a click opens the history), their conditions and where the prices come from. Off: no line, the Watchlist tab still shows them met (default on)." },
    { key = "watchText", name = "WatchText", label = "Text on the screen",
        tip = "The chat line's summary in a box in the middle of the screen for about 6 seconds, under Camp Features' alerts; it takes no clicks (default on)." },
    { key = "watchSound", name = "WatchSound", label = "Sound", sound = true,
        tip = "One sound per check, however many watches it finds met; pick it in the list, the play button plays it. The default is the game clock's alarm, so it never sounds like the sniper's ping or coin (default on)." },
    { key = "watchFlash", name = "WatchFlash", label = "Flash the taskbar icon",
        tip = "The game's icon in the taskbar flashes when a watch is met while the game is in the background, for a deep scan you left running at the AH (default off)." },
}
local WATCH_CHANNELS_NOTE = "Once per check; held back in combat and after a loading screen."
local SOUND_MENU_HEIGHT = 400 -- the sound list scrolls (the game has about 900 sounds)
local HOVER_PREVIEW_DELAY = 0.35 -- resting the mouse on a sound plays it after this long
local WATCH_KEY = {}
for _, key in ipairs(WATCH_KEYS) do WATCH_KEY[key] = true end

-- A changed value of an input: an input of the picks plan, so it plans again (only when there are numbers already);
-- a price watch setting only shows again where it is shown
local function SaveSetting(settingKey, value)
    local settings = FM.GetSettings()
    if settings[settingKey] == value then return end
    settings[settingKey] = value
    FM.dataVersion = (FM.dataVersion or 0) + 1 -- the item tooltips' material cost follows the buy or craft rate too
    if WATCH_KEY[settingKey] then
        if FM.WatchChanged then FM.WatchChanged() end
        return
    end
    if FM.trade and FM.PlanPicks then FM.PlanPicks() end
    if FM.RefreshTable then FM.RefreshTable() end
end

local function InputTip(box, label, settingKey)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(label)
        GameTooltip:AddLine(INPUT_TIPS[settingKey], 1, 1, 1, true)
        GameTooltip:AddLine("Enter or click elsewhere to apply, Esc keeps the saved value.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- An input's boxes apply on Enter or when they lose focus (out of range clamped, nothing typed keeps the saved
-- value); Esc shows the saved value again
local function WireInput(input, Parse)
    for _, box in ipairs(input.boxes) do
        box:HookScript("OnEditFocusLost", function()
            if input.restore then
                input.restore = nil
            else
                local value = Parse()
                if value then SaveSetting(input.settingKey, value) end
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

-- Gold, silver and copper boxes after the label, like the AH's price inputs: one value in copper
local function MoneyInput(label, text, settingKey)
    local input = { settingKey = settingKey, boxes = {} }
    local prev
    for i = 1, 3 do
        local box = FM.NumberBox(panel, i == 1 and 3 or 2)
        box:SetPoint("LEFT", prev and prev.coin or label, "RIGHT", prev and 10 or 12, 0)
        box.coin = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        box.coin:SetPoint("LEFT", box, "RIGHT", 2, 0)
        box.coin:SetText(COIN[i])
        InputTip(box, text, settingKey)
        input.boxes[i] = box
        prev = box
    end
    function input.Show()
        local value = ValueOf(settingKey)
        ShowText(input.boxes[1], tostring(math_floor(value / 10000)))
        ShowText(input.boxes[2], tostring(math_floor(value / 100) % 100))
        ShowText(input.boxes[3], tostring(value % 100))
    end
    input.coins = {}
    for i, box in ipairs(input.boxes) do input.coins[i] = box.coin end
    -- an empty box counts 0; all three empty is no value
    return WireInput(input, function()
        local total, any = 0, false
        for i, box in ipairs(input.boxes) do
            local n = tonumber(box:GetText() or "")
            if n then
                any = true
                total = total + n * COIN_COPPER[i]
            end
        end
        return any and FM.SettingClamp(settingKey, total) or nil
    end)
end

-- How the % and the amount of the Picks row's Invest and Profit combine with both boxes checked (FRV-126): one dropdown
-- each, "Either must apply" / "Both must apply"
local LOGIC_CHOICES = { { value = "either", text = "Either must apply" }, { value = "both", text = "Both must apply" } }
local LOGIC_TIPS = {
    tableInvestLogic = "With both boxes of Invest checked in the Picks row (the % of your gold and the amount set). Both must apply (default): the plan stays within both budgets, so the smaller one is the budget. Either must apply: within at least one of them, so the larger one. Allow picks budget over current gold still applies to each.",
    tableProfitLogic = "With both boxes of Profit checked in the Picks row (the % of a unit's cost and the amount). Either must apply (default): a pick passes when it earns the % or the amount per item, so the lower of the two is the minimum. Both must apply: it must earn both, so the higher one.",
}
-- Which layer the Marketplace and the Sniper window show in (FRV-219, ui/Layers.lua): one dropdown each
local PRIORITY_TIPS = {
    windowMarket = "Where the Marketplace window sits among the other windows. Its own windows (item history, sticky tooltips, filters) follow it and stay above it.",
    windowSniper = "Where the Sniper window sits among the other windows.",
}
local PRIORITY_CHOICES_TIP = "Standard (default): like the game's own windows, the one you click comes to the front, so a click on the Auction House puts this window behind it. Above vanilla: always above the game's windows. Above anything: above everything but menus and tooltips; only a window with the same setting can be above it."
local PRIORITY_NOTE = "Same priority: the window you clicked last is on top."
local dropdowns = {}
local soundDropdown -- the sound of a met price watch (FRV-147): its text is set by Refresh, not by the menu

-- Blizzard's dropdown (WowStyle1DropdownTemplate, as the market table's) right of the label; a choice is saved and
-- plans the picks again at once
local function LogicDropdown(label, text, settingKey)
    local dd = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dd:SetWidth(150) -- 170 until 1.59: the window priority dropdowns share its rows (FRV-219)
    dd:SetPoint("LEFT", label, "RIGHT", 12, 0)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.GetSettings()[settingKey] == value end
            local function SetSelected(value) SaveSetting(settingKey, value) end
            for _, choice in ipairs(LOGIC_CHOICES) do root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value) end
        end)
    end
    -- the template has its own OnEnter / OnLeave (Blizzard_Menu/Mainline/MenuTemplates.xml): hooked, not replaced
    dd:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(text)
        GameTooltip:AddLine(LOGIC_TIPS[settingKey], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    dd:HookScript("OnLeave", function() GameTooltip:Hide() end)
    dd.settingKey = settingKey
    dropdowns[#dropdowns + 1] = dd
    return dd
end

-- A window priority dropdown at the panel's right edge, its label left of it (FRV-219): on the rows of the two logic
-- dropdowns, since the page has no room for rows of its own. A choice applies at once (FM.LayersApply). part: its
-- window's part, greyed while it is off (FRV-253)
local function PriorityDropdown(text, settingKey, y, part)
    local dd = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dd:SetWidth(126)
    dd:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, y) -- -16 of the canvas: the scroll bar takes 16 (FRV-145)
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("RIGHT", dd, "LEFT", -10, 0)
    label:SetText(text)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.GetSettings()[settingKey] == value end
            local function SetSelected(value)
                FM.GetSettings()[settingKey] = value
                if FM.LayersApply then FM.LayersApply() end
            end
            for _, choice in ipairs(FM.WINDOW_PRIORITIES or {}) do root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value) end
        end)
    end
    -- the template has its own OnEnter / OnLeave: hooked, not replaced
    dd:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(text)
        GameTooltip:AddLine(PRIORITY_TIPS[settingKey], 1, 1, 1, true)
        GameTooltip:AddLine(PRIORITY_CHOICES_TIP, 1, 1, 1, true)
        GameTooltip:AddLine(PRIORITY_NOTE, 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    dd:HookScript("OnLeave", function() GameTooltip:Hide() end)
    dd.settingKey = settingKey
    dropdowns[#dropdowns + 1] = dd
    if part then dependents[#dependents + 1] = { controls = { dd }, label = label, part = part } end
    return dd
end

-- One box with "%" after it (or the rest of the sentence: suffix)
local function PercentInput(label, text, settingKey, suffix)
    local box = FM.NumberBox(panel, 3)
    box:SetPoint("LEFT", label, "RIGHT", 12, 0)
    local percent = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    percent:SetPoint("LEFT", box, "RIGHT", 2, 0)
    percent:SetText(suffix or "%")
    InputTip(box, text, settingKey)
    local input = { settingKey = settingKey, boxes = { box } }
    function input.Show()
        ShowText(box, tostring(ValueOf(settingKey)))
    end
    input.coins = { percent }
    return WireInput(input, function() return FM.SettingClamp(settingKey, box:GetText()) end)
end

-- A control greyed or not: its part of the AddOn on (FRV-253) and the checkbox it depends on checked (FRV-251). Only a
-- checkbox's label gets the grey font (UICheckButtonTemplate has no disabled font); a button and a dropdown grey their
-- own text when disabled (UIPanelButtonTemplate's disabled font, WowStyle1DropdownTemplate's OnDisable)
local function ShowEnabled(d, settings)
    local on = (not d.part or FM.PartEnabled(d.part)) and (not d.parent or settings[d.parent] == true)
    local font = on and "GameFontHighlight" or "GameFontDisable"
    for _, control in ipairs(d.controls) do
        if control.SetEnabled then control:SetEnabled(on) end
        if d.checkbox and control.Text and control.Text.SetFontObject then control.Text:SetFontObject(font) end
        if d.fade then control:SetAlpha(on and 1 or 0.45) end
    end
    if d.label then d.label:SetFontObject(font) end
    for _, text in ipairs(d.texts or {}) do text:SetAlpha(on and 1 or 0.45) end
end

local function Refresh()
    if not panel then return end
    local settings = FM.GetSettings()
    for _, checkbox in ipairs(checkboxes) do
        if checkbox.settingKey then checkbox:SetChecked(settings[checkbox.settingKey] and true or false) end
        if checkbox.part then checkbox:SetChecked(FM.PartEnabled(checkbox.part)) end
    end
    -- the saved values, except in an input you are typing in
    for _, input in ipairs(inputs) do
        local typing = false
        for _, box in ipairs(input.boxes) do typing = typing or box:HasFocus() end
        if not typing then input.Show() end
    end
    -- the dropdowns show the saved choice's text
    for _, dd in ipairs(dropdowns) do
        if dd.GenerateMenu then dd:GenerateMenu() end
    end
    -- the sound list shows the saved choice (FRV-147; not generated again: it holds every sound of the game)
    if soundDropdown and soundDropdown.OverrideText and FM.WatchSoundName then
        soundDropdown:OverrideText(FM.WatchSoundName(FM.WatchSoundKit(settings.watchSoundKit)))
    end
    for _, d in ipairs(dependents) do ShowEnabled(d, settings) end
    if infoText and FM.realm then
        local r = FM.realm
        local items = 0
        for _ in pairs(r.items) do items = items + 1 end
        local last = r.last and r.last.t and (FM.FormatAge(FM.Now() - r.last.t) .. " ago") or "never"
        infoText:SetText(string_format("Realm: %s\nItems tracked: %s  ·  Last deep scan: %s",
            FM.realmKey or "?", FM.FormatCount(items), last))
    end
end
FM.RefreshSettingsPanel = Refresh

-- The inputs once more a frame after the page is shown, now that it has its size (FRV-251: the fallback of
-- docs/forever-api-notes.md for a box that still shows nothing)
local function RefreshInputsLater()
    C_Timer.After(0, function()
        if not (panel and panel:IsVisible()) then return end
        for _, input in ipairs(inputs) do
            local typing = false
            for _, box in ipairs(input.boxes) do typing = typing or box:HasFocus() end
            if not typing then input.Show() end
        end
    end)
end

-- A tooltip on a checkbox: its label and its text (also while it is greyed, so it can say why)
local function CheckTip(checkbox, label, tip)
    if not tip then return end
    checkbox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(label)
        GameTooltip:AddLine(tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    checkbox:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if checkbox.SetMotionScriptsWhileDisabled then checkbox:SetMotionScriptsWhileDisabled(true) end
end

-- After a change of the Settings scope (FRV-254): every view of those values shows the other scope's at once
local function ScopeChanged()
    if FM.trade and FM.PlanPicks then FM.PlanPicks() end
    if FM.RefreshTable then FM.RefreshTable() end
    Refresh()
end

-- "Settings scope [All characters]" at the page's top right, in place of the grey note of FRV-228 (FRV-254)
local function ScopeDropdown()
    local dd = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dd:SetWidth(130)
    dd:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -12)
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("RIGHT", dd, "LEFT", -10, 0)
    label:SetText("Settings scope")
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return (FM.SettingsScope and FM.SettingsScope() or "all") == value end
            local function SetSelected(value)
                if FM.SetSettingsScope and FM.SetSettingsScope(value) then ScopeChanged() end
            end
            for _, choice in ipairs(SCOPE_CHOICES) do root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value) end
        end)
    end
    -- the template has its own OnEnter / OnLeave: hooked, not replaced
    dd:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Settings scope")
        GameTooltip:AddLine(SCOPE_TIP, 1, 1, 1, true)
        GameTooltip:AddLine(SCOPE_KEPT, 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    dd:HookScript("OnLeave", function() GameTooltip:Hide() end)
    dropdowns[#dropdowns + 1] = dd
    return dd
end

-- The sound of a met price watch (FRV-147): Blizzard's dropdown of every SOUNDKIT sound A-Z (ui/WatchAlert.lua
-- FM.WatchSoundList, as ForeverCampFeatures' list), scrolling; picking one saves and plays it, resting the mouse on one
-- plays it after a moment; the play button plays the one chosen. Greyed while Sound is off. Its text is the saved
-- choice (a key the client no longer has shows and plays the default)
local function WatchSoundControls(check)
    local dd = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dd:SetWidth(220)
    dd:SetPoint("LEFT", check.Text, "RIGHT", 12, 0)
    if dd.SetupMenu and FM.WatchSoundList then
        local hoverTimer
        local function CancelHover()
            if hoverTimer then
                hoverTimer:Cancel()
                hoverTimer = nil
            end
        end
        local function IsSelected(key) return FM.WatchSoundKit(FM.GetSettings().watchSoundKit) == key end
        local function SetSelected(key)
            CancelHover()
            FM.GetSettings().watchSoundKit = key
            FM.WatchPreviewSound(key)
            if dd.OverrideText then dd:OverrideText(FM.WatchSoundName(key)) end
        end
        local function OnEnter(_, description)
            CancelHover()
            local key = description:GetData()
            if C_Timer and C_Timer.NewTimer then
                hoverTimer = C_Timer.NewTimer(HOVER_PREVIEW_DELAY, function()
                    hoverTimer = nil
                    FM.WatchPreviewSound(key)
                end)
            end
        end
        dd:SetupMenu(function(_, root)
            for _, sound in ipairs(FM.WatchSoundList()) do
                local radio = root:CreateRadio(sound.name, IsSelected, SetSelected, sound.key)
                radio:SetOnEnter(OnEnter)
                radio:SetOnLeave(CancelHover)
            end
            root:SetScrollMode(SOUND_MENU_HEIGHT)
        end)
    end
    -- the play button: the spellbook's next page arrow, as Camp Features' and the sniper's resume button
    local play = CreateFrame("Button", nil, panel)
    play:SetSize(24, 24)
    play:SetPoint("LEFT", dd, "RIGHT", 6, 0)
    play:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    play:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
    play:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    play:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    play:SetScript("OnClick", function()
        if FM.WatchPreviewSound then FM.WatchPreviewSound(FM.GetSettings().watchSoundKit) end
    end)
    play:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Play the sound")
        GameTooltip:Show()
    end)
    play:SetScript("OnLeave", function() GameTooltip:Hide() end)
    dependents[#dependents + 1] = { controls = { dd, play }, part = "market", parent = "watchSound" }
    soundDropdown = dd
end

function FM.RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    -- the page scrolls (FRV-145: with the Watchlist section it is taller than the settings area, about 600 px high,
    -- docs/forever-api-notes.md): the canvas holds a ScrollFrameTemplate with Blizzard's scroll bar in the 16 px at its
    -- right, everything else sits on its scroll child, as wide as the scroll frame
    local page = CreateFrame("Frame", "ForeverMarketSettingsPanel")
    local scroll = CreateFrame("ScrollFrame", "ForeverMarketSettingsScroll", page, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 4)
    panel = CreateFrame("Frame", "ForeverMarketSettingsContent", scroll)
    panel:SetSize(649, 1) -- the canvas (665 px, Blizzard_SettingsPanel.xml) less the scroll bar's 16 until it has its size
    scroll:SetScrollChild(panel)
    scroll:SetScript("OnSizeChanged", function(_, width)
        if type(width) == "number" and width > 0 then panel:SetWidth(width) end
    end)

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText("|cFFFF8000Forever|r Marketplace |cFF0070DD[Core]|r")

    -- the two parts' switches first, on the row of the subtitle (FRV-253: the page has no free row; the sentence on
    -- what the AddOn does is on the overview page), the commands after them
    local prev
    for _, def in ipairs(PARTS) do
        local checkbox = CreateFrame("CheckButton", "ForeverMarketEnable" .. def.part, panel, "UICheckButtonTemplate")
        checkbox:SetSize(26, 26)
        if prev then
            checkbox:SetPoint("LEFT", prev.Text, "RIGHT", 24, 0)
        else
            checkbox:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -38)
        end
        checkbox.Text:SetFontObject("GameFontHighlight")
        checkbox.Text:SetText(def.label)
        checkbox.part = def.part
        checkbox:SetScript("OnClick", function(self)
            FM.SetPartEnabled(self.part, self:GetChecked())
            Refresh()
        end)
        CheckTip(checkbox, def.label, def.tip)
        checkboxes[#checkboxes + 1] = checkbox
        prev = checkbox
    end
    local commands = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    commands:SetPoint("LEFT", prev.Text, "RIGHT", 24, 0)
    commands:SetText("Marketplace: " .. FM.SLASH_COMMAND .. "  ·  commands: " .. FM.SLASH_COMMAND .. " help")

    local rows, before = 0, nil
    for index, option in ipairs(OPTIONS) do
        local checkbox = CreateFrame("CheckButton", "ForeverMarketOption" .. index, panel, "UICheckButtonTemplate")
        checkbox:SetSize(26, 26)
        if option.beside and before then
            checkbox:SetPoint("LEFT", before.Text, "RIGHT", 24, 0)
        else
            rows = rows + 1
            checkbox:SetPoint("TOPLEFT", panel, "TOPLEFT", 16 + (option.parent and CHILD_INDENT or 0), -66 - (rows - 1) * CHECK_PITCH)
        end
        before = checkbox
        checkbox.Text:SetFontObject("GameFontHighlight")
        checkbox.Text:SetText(option.label)
        checkbox.settingKey = option.key
        checkbox.replan = option.replan
        checkbox:SetScript("OnClick", function(self)
            local settings = FM.GetSettings()
            settings[self.settingKey] = self:GetChecked() and true or false
            FM.dataVersion = (FM.dataVersion or 0) + 1 -- refresh tooltip lines
            if self.replan then
                -- an input of the picks plan: off again, the % goes back within 1 to 100 (FRV-95, FRV-250), and the plan follows
                local most = FM.PicksPctMax and FM.PicksPctMax(settings)
                if most and (tonumber(settings.tableInvestPct) or 0) > most then settings.tableInvestPct = most end
                if FM.trade and FM.PlanPicks then FM.PlanPicks() end
            end
            if FM.RefreshTable then FM.RefreshTable() end
            Refresh() -- an option that depends on this one follows (FRV-251)
        end)
        CheckTip(checkbox, option.label, option.tip)
        checkboxes[#checkboxes + 1] = checkbox
        if option.part or option.parent then
            dependents[#dependents + 1] = { controls = { checkbox }, part = option.part, parent = option.parent, checkbox = true }
        end
    end

    local y = -66 - rows * CHECK_PITCH - 6
    -- a label at y and its input after it (suffix: the text after the input); the next row 32 lower (34 until 1.49: with
    -- the seventh row, FRV-196, the buttons under them ran past the settings canvas, about 601 px tall). part: greyed
    -- while that part is off (FRV-253)
    local function InputRow(text, Make, settingKey, suffix, part)
        local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("TOPLEFT", panel, "TOPLEFT", 22, y - 6)
        label:SetText(text)
        local made = Make(label, text .. (suffix and (" [N]" .. suffix) or ""), settingKey, suffix)
        if part then
            local controls = made.boxes or { made }
            dependents[#dependents + 1] = { controls = controls, label = label, texts = made.coins, part = part, fade = made.boxes ~= nil }
        end
        y = y - 32
    end
    InputRow("Craft, Vendor and Flip tabs: minimum profit per item", MoneyInput, "tableMinProfit", nil, "market")
    InputRow("Picks: share of an item's C/24h one pick may plan", PercentInput, "tableCircPct", nil, "market")
    InputRow("Picks: first batch of a commodity without your sales, share of C/24h", PercentInput, "tableFirstPct", nil, "market")
    -- these two feed the item tooltips' cost too: never greyed
    InputRow("Buy a craftable material when it costs at most", PercentInput, "tableTimePct",
        "% more per second of crafting it saves")
    InputRow("Material prices: average cheapest price of the last", PercentInput, "tableMatRefHours", " hours")
    -- the Picks row's pairs with both boxes checked (FRV-126), and right of them, at the panel's right edge, the two
    -- window priorities with their note under them (FRV-219)
    PriorityDropdown("Marketplace window priority", "windowMarket", y - 1, "market")
    InputRow("% + manual invest logic", LogicDropdown, "tableInvestLogic", nil, "market")
    PriorityDropdown("Sniper window priority", "windowSniper", y - 1, "sniper")
    InputRow("% + manual profit logic", LogicDropdown, "tableProfitLogic", nil, "market")
    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, y + 2)
    note:SetText(PRIORITY_NOTE)
    y = y - 6

    local tableButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    tableButton:SetSize(180, 24)
    tableButton:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y)
    tableButton:SetText("Open marketplace")
    tableButton:SetScript("OnClick", function() FM.OpenTable() end)
    dependents[#dependents + 1] = { controls = { tableButton }, part = "market" }

    local snipeButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    snipeButton:SetSize(140, 24)
    snipeButton:SetPoint("LEFT", tableButton, "RIGHT", 12, 0)
    snipeButton:SetText("Open sniper")
    snipeButton:SetScript("OnClick", function() FM.ShowSnipe() end)
    dependents[#dependents + 1] = { controls = { snipeButton }, part = "sniper" }

    -- the realm lines right of the buttons (FRV-126: under them they ran past the settings canvas, about 600 px tall
    -- in Blizzard_SettingsPanel.xml, once the two logic dropdowns came)
    -- two lines under the window priorities' note (three lines level with the buttons' top until 1.59)
    infoText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    infoText:SetPoint("TOPLEFT", snipeButton, "TOPRIGHT", 20, -8)
    infoText:SetJustifyH("LEFT")

    -- the Watchlist section (FRV-145, trade/Watch.lua): the chat line of a met watch, what a new watch starts with and
    -- the quiet time, with a Defaults button of its own; under the buttons, where the page scrolls to
    y = y - 24 - 22
    local watchHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    watchHeader:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y)
    watchHeader:SetText("Watchlist")
    local watchDefaults = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    watchDefaults:SetSize(90, 22)
    watchDefaults:SetPoint("LEFT", watchHeader, "RIGHT", 16, 0)
    watchDefaults:SetText("Defaults")
    watchDefaults:SetScript("OnClick", function()
        local settings = FM.GetSettings()
        for _, key in ipairs(WATCH_KEYS) do settings[key] = FM.DEFAULTS[key] end
        Refresh()
        if FM.WatchChanged then FM.WatchChanged() end
    end)
    dependents[#dependents + 1] = { controls = { watchDefaults }, label = watchHeader, part = "market" }
    -- Test (FRV-147): a sample notification with the settings as they are, at once
    local watchTest = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    watchTest:SetSize(90, 22)
    watchTest:SetPoint("LEFT", watchDefaults, "RIGHT", 8, 0)
    watchTest:SetText("Test")
    watchTest:SetScript("OnClick", function() if FM.WatchTest then FM.WatchTest() end end)
    watchTest:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Test")
        GameTooltip:AddLine("Shows a sample notification of a met price watch with the settings below: the chat line, the text on the screen, the sound and the flash, each where it is on.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    watchTest:SetScript("OnLeave", function() GameTooltip:Hide() end)
    dependents[#dependents + 1] = { controls = { watchTest }, part = "market" }
    local channelsNote = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    channelsNote:SetPoint("LEFT", watchTest, "RIGHT", 12, 0)
    channelsNote:SetText(WATCH_CHANNELS_NOTE)
    y = y - 22
    -- the channels (FRV-147): the chat line of FRV-145, the text on the screen, the sound with its list and play
    -- button, the taskbar flash; each applies at once
    for _, def in ipairs(WATCH_CHANNELS) do
        local check = CreateFrame("CheckButton", "ForeverMarketOption" .. def.name, panel, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
        check.Text:SetFontObject("GameFontHighlight")
        check.Text:SetText(def.label)
        check.settingKey = def.key
        check:SetScript("OnClick", function(self)
            FM.GetSettings()[self.settingKey] = self:GetChecked() and true or false
            Refresh() -- the sound's list and play button follow its checkbox
        end)
        CheckTip(check, def.label, def.tip)
        checkboxes[#checkboxes + 1] = check
        dependents[#dependents + 1] = { controls = { check }, part = "market", checkbox = true }
        if def.sound then WatchSoundControls(check) end
        y = y - CHECK_PITCH
    end
    y = y - 4
    InputRow("A new watch: min. units", PercentInput, "watchMinUnits", "", "market")
    InputRow("A new watch: changes by", PercentInput, "watchChangePct", nil, "market")
    InputRow("Quiet time: at most one notification per watch in", PercentInput, "watchQuietMin", " minutes", "market")
    panel:SetHeight(math_floor(-y + 12))

    -- Settings scope at the top right (FRV-254); made last, so the other dropdowns keep their order in the list
    ScopeDropdown()

    panel:SetScript("OnShow", function()
        Refresh()
        RefreshInputsLater()
    end)

    local parentPanel = EnsureForeverAddOnsCategory()
    FM.settingsCategory = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, FM.settingsCategory)
    Refresh()
end

function FM.OpenSettings()
    if FM.settingsCategory then OpenCategory(FM.settingsCategory) end
end
