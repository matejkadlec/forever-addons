local _, ns = ...

local L = ns.L

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Enhanced Mailbox. Built like Forever PvP Gearing's
-- page: the header of the shared settings code (JimsForeverSettings.lua, FRV-583), the tabs General, Inbox and Send
-- Mail, and on each tab titled cards whose settings explain themselves in their tooltips. The page shows and changes the
-- set picked in "Settings for"; what each setting is stands in SettingsList.lua. A setting that only matters while
-- another one is on stands indented under it and is greyed while it is off.

local CreateFrame = CreateFrame
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local string_format = string.format

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local NAME = "ForeverEnhancedMailboxSettings"

-- The page's geometry: the canvas is about 665 x 600 px (Blizzard_SettingsPanel.xml)
local TABS_TOP = 6         -- the tabs' buttons under the header
local CONTENT_TOP = 40     -- the tabs' scroll frames under the header
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local VALUE_ROW = 38       -- the row of a label and what sets its value
local LINE_ROW = 24        -- a card's line of text
local INDENT = 26          -- a setting under the one it depends on
local COLUMN_X = 310       -- the second column of checkboxes
local VALUE_X = 300        -- where a row's slider or dropdown starts
local CONTROL_WIDTH = 220
-- One size up from the game's usual 12 px: normal, title, greyed
local FONT, FONT_TITLE, FONT_OFF = "GameFontHighlightMed2", "GameFontNormalMed2", "GameFontDisableMed2"
-- A card's background: the tooltip's thin border on a dark, see-through ground
local CARD_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 }
}

local page
local category
-- Per tab: { button, scroll, content, y }; the tab shown, for the session
local tabs = {}
local currentTab = 1
-- Every control: { Show(), Enable(on), needs (the setting it depends on) }
local controls = {}
-- True while the saved values are put into the controls
local refreshing = false

-- Return the numeric ID of a settings category
local function GetCategoryID(settingsCategory)
    if not settingsCategory then
        return nil
    end
    return (settingsCategory.GetID and settingsCategory:GetID()) or settingsCategory.ID
end

-- Open a settings category (not possible in combat)
local function OpenCategory(settingsCategory)
    if InCombatLockdown() then
        ns.PrintError(L.ERROR_SETTINGS_COMBAT)
        return
    end
    if Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(GetCategoryID(settingsCategory))
    end
end

-- Open this AddOn's page (/fem options, the menu's Settings)
function ns.OpenSettings()
    if category then
        OpenCategory(category)
    end
end

-- Create (once, shared by all of Jim's Forever AddOns) the "Jim's Forever AddOns" parent category
-- with an overview page that lists a button for every installed Forever AddOn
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

-- Add this AddOn's button to the shared overview page
local function AddOverviewEntry(parentPanel, settingsCategory)
    local index = #parentPanel.foreverEntries + 1
    local y = -64 - (index - 1) * 30

    local button = CreateFrame("Button", nil, parentPanel, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 16, y)
    button:SetText(L.SETTINGS_NAME)
    button:SetScript("OnClick", function()
        OpenCategory(settingsCategory)
    end)

    local description = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("LEFT", button, "RIGHT", 12, 0)
    description:SetText(L.SETTINGS_DESCRIPTION)

    parentPanel.foreverEntries[index] = { name = L.SETTINGS_NAME, button = button }
end

--------------------------------------------------------------------------------
-- Why a setting does not count now
--------------------------------------------------------------------------------

-- Everything but the first switch while the AddOn is off, and a setting under another one while that one is off
-- (needs: its path); nil while the setting counts
local function WhyNot(path, needs)
    local db = ns.settings:Shown()
    if path == "enabled" then
        return nil
    elseif not db.enabled then
        needs = "enabled"
    elseif not needs or db[needs] then
        return nil
    end
    return string_format(L.SETTINGS_NEEDS, ns.settings:GetEntry(needs).label)
end

--------------------------------------------------------------------------------
-- Cards and their rows
--------------------------------------------------------------------------------

-- A card of a tab: its title and a box with a background under it, as high as its rows (EndCard); card.y is where the
-- next row starts
local function Card(tab, title)
    local header = tab.content:CreateFontString(nil, "ARTWORK", FONT_TITLE)
    header:SetPoint("TOPLEFT", tab.content, "TOPLEFT", CARD_X + 4, tab.y)
    header:SetText(title)
    local box = CreateFrame("Frame", nil, tab.content, "BackdropTemplate")
    box:SetPoint("TOPLEFT", tab.content, "TOPLEFT", CARD_X, tab.y - CARD_HEAD)
    box:SetPoint("TOPRIGHT", tab.content, "TOPRIGHT", -CARD_X, tab.y - CARD_HEAD)
    if box.SetBackdrop then
        box:SetBackdrop(CARD_BACKDROP)
        box:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4)
    end
    return { tab = tab, box = box, y = -PAD }
end

local function EndCard(card)
    local height = PAD - card.y
    card.box:SetHeight(height)
    card.tab.y = card.tab.y - CARD_HEAD - height - CARD_GAP
end

-- A card's one line of text
local function TextLine(card, text)
    local line = card.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    line:SetPoint("TOPLEFT", card.box, "TOPLEFT", 16, card.y - 2)
    line:SetText(text)
    card.y = card.y - LINE_ROW
end

-- The rows below take path (the setting, declared in SettingsList.lua) and needs (the one it depends on, under which it
-- stands indented)

local function Get(path)
    return ns.settings:Get(path)
end

-- Change a setting of the shown set (or of another one, key)
local function Set(path, value, key)
    ns.SetOption(path, value, key or ns.settings:GetShownKey())
end

-- A row's tooltip on one of its controls, also while that is greyed: then with the reason
local function AddTip(frame, path, needs)
    ns.settings:AddTip(frame, {
        path = path, text = ns.settings:GetEntry(path).tip,
        GetReason = function() return WhyNot(path, needs) end
    })
end

local function AddControl(path, needs, Show, Enable)
    controls[#controls + 1] = { path = path, needs = needs, Show = Show, Enable = Enable }
end

-- A checkbox; column 1 or 2: side by side, the second one ends the row
local function Check(card, path, needs, column)
    local label = ns.settings:GetEntry(path).label
    local checkbox = CreateFrame("CheckButton", NAME .. path, card.box, "UICheckButtonTemplate")
    checkbox:SetSize(CHECK_SIZE, CHECK_SIZE)
    checkbox:SetPoint("TOPLEFT", card.box, "TOPLEFT", column == 2 and COLUMN_X or 10 + (needs and INDENT or 0), card.y)
    if column ~= 1 then
        card.y = card.y - CHECK_ROW
    end
    checkbox.Text:SetFontObject(FONT)
    checkbox.Text:SetText(label)
    -- the label belongs to the box: a click on it switches it, the mouse over it shows the tooltip
    checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
    checkbox:SetScript("OnClick", function(self)
        Set(path, self:GetChecked() and true or false)
    end)
    AddTip(checkbox, path, needs)
    AddControl(path, needs, function()
        checkbox:SetChecked(Get(path))
    end, function(on)
        checkbox:SetEnabled(on)
        checkbox.Text:SetFontObject(on and FONT or FONT_OFF)
    end)
end

-- The label of a value, with the row's tooltip; returns the label and the middle of its row
local function ValueLabel(card, path, needs)
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16 + (needs and INDENT or 0), middle)
    label:SetText(ns.settings:GetEntry(path).label)
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, path, needs)
    return label, middle
end

-- A box to type a number into, which the shared settings code keeps in the setting's range
local function NumberBox(card, path, needs)
    local box = CreateFrame("EditBox", NAME .. path .. "Input", card.box, "InputBoxTemplate")
    box:SetSize(38, 24)
    box:SetFontObject(FONT)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetJustifyH("CENTER")
    AddTip(box, path, needs)

    -- the cursor back at the start keeps the text from being scrolled out of sight when it is set while the page is
    -- being shown (the same fix as Blizzard's auction house quantity box)
    local function ShowNumber()
        box:SetText(tostring(Get(path)))
        box:SetCursorPosition(0)
    end
    -- a typed number applies with Enter or a click elsewhere, Esc brings the saved one back
    local restore = false
    -- the set the number was typed for: another one can be picked while the cursor is still in the box
    local key
    box:HookScript("OnEditFocusGained", function()
        key = ns.settings:GetShownKey()
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        restore = true
        self:ClearFocus()
    end)
    box:HookScript("OnEditFocusLost", function(self)
        local value = not restore and tonumber(self:GetText())
        restore = false
        if value then
            Set(path, value, key)
        end
        ShowNumber()
    end)
    -- a box the player is typing into keeps its text
    function box.Refill()
        if not box:HasFocus() then
            ShowNumber()
        end
    end
    return box
end

-- A number: a slider with arrows (Blizzard's of the Settings window) and a box to type it in, each following the other
local function NumberRow(card, path, needs)
    local entry = ns.settings:GetEntry(path)
    local label, middle = ValueLabel(card, path, needs)
    local slider = CreateFrame("Frame", NAME .. path .. "Slider", card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(CONTROL_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    if slider.Slider then
        AddTip(slider.Slider, path, needs)
    end
    local box = NumberBox(card, path, needs)
    box:SetPoint("LEFT", slider, "RIGHT", 14, 0)
    local unit = card.box:CreateFontString(nil, "ARTWORK", FONT)
    unit:SetPoint("LEFT", box, "RIGHT", 4, 0)
    unit:SetText(entry.unit or "")

    if slider.Init then
        slider:Init(Get(path), entry.min, entry.max, entry.max - entry.min)
        slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
            value = math_floor(value + 0.5)
            if not refreshing and value ~= Get(path) then
                Set(path, value)
            end
        end, slider)
    end
    AddControl(path, needs, function()
        if slider.SetValue then
            slider:SetValue(Get(path))
        end
        box.Refill()
    end, function(on)
        if slider.SetEnabled then
            slider:SetEnabled(on)
        end
        box:SetEnabled(on)
        label:SetFontObject(on and FONT or FONT_OFF)
        unit:SetFontObject(on and FONT or FONT_OFF)
        slider:SetAlpha(on and 1 or 0.45)
        box:SetAlpha(on and 1 or 0.45)
    end)
end

-- A setting with a few named values: a dropdown
local function ChoiceRow(card, path, needs)
    local label, middle = ValueLabel(card, path, needs)
    local dropdown = CreateFrame("DropdownButton", NAME .. path, card.box, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    dropdown:SetWidth(CONTROL_WIDTH)
    dropdown:SetupMenu(function(_, root)
        for _, choice in ipairs(ns.settings:GetEntry(path).choices) do
            root:CreateRadio(choice.name, function(value)
                return Get(path) == value
            end, function(value)
                Set(path, value)
            end, choice.value)
        end
    end)
    AddTip(dropdown, path, needs)
    AddControl(path, needs, function()
        dropdown:OverrideText(ns.settings:Describe(path, Get(path)))
    end, function(on)
        dropdown:SetEnabled(on)
        label:SetFontObject(on and FONT or FONT_OFF)
    end)
end

--------------------------------------------------------------------------------
-- The tabs
--------------------------------------------------------------------------------

local function BuildGeneral(tab)
    local addon = Card(tab, L.SETTINGS_CARD_ADDON)
    Check(addon, "enabled")
    EndCard(addon)

    local collecting = Card(tab, L.SETTINGS_CARD_COLLECTING)
    NumberRow(collecting, "keepFree")
    Check(collecting, "stacks")
    Check(collecting, "refresh")
    Check(collecting, "autoItems")
    Check(collecting, "autoGold")
    Check(collecting, "deleteLetters")
    ChoiceRow(collecting, "rightClick")
    Check(collecting, "pickButton")
    Check(collecting, "endSound")
    EndCard(collecting)

    -- the mail types in two columns (FRV-348)
    local types = Card(tab, L.SETTINGS_CARD_TYPES)
    TextLine(types, L.SETTINGS_TYPES_LINE)
    for index, kind in ipairs(ns.KINDS) do
        Check(types, "kinds." .. kind, nil, (index - 1) % 2 + 1)
    end
    EndCard(types)
end

local function BuildInbox(tab)
    local selection = Card(tab, L.SETTINGS_CARD_SELECTION)
    Check(selection, "selectBoxes")
    EndCard(selection)

    local colors = Card(tab, L.SETTINGS_CARD_COLORS)
    Check(colors, "rowColors")
    Check(colors, "rowColorsExpiring", "rowColors")
    NumberRow(colors, "expireDays", "rowColors")
    EndCard(colors)

    local tooltips = Card(tab, L.SETTINGS_CARD_TOOLTIPS)
    Check(tooltips, "hint")
    EndCard(tooltips)
end

local function BuildSendMail(tab)
    local recipients = Card(tab, L.SETTINGS_CARD_RECIPIENTS)
    Check(recipients, "recipients")
    Check(recipients, "recipientsAlts", "recipients")
    NumberRow(recipients, "recentCount", "recipients")
    EndCard(recipients)

    local subject = Card(tab, L.SETTINGS_CARD_SUBJECT)
    Check(subject, "goldSubject")
    EndCard(subject)
end

local TABS = {
    { name = L.SETTINGS_TAB_GENERAL, build = BuildGeneral },
    { name = L.SETTINGS_TAB_INBOX, build = BuildInbox },
    { name = L.SETTINGS_TAB_SEND, build = BuildSendMail }
}

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

-- Put the shown settings into every control and grey those that do not count now
function ns.RefreshSettingsPanel()
    if refreshing or #controls == 0 then
        return
    end
    refreshing = true
    for _, control in ipairs(controls) do
        control.Show()
        control.Enable(WhyNot(control.path, control.needs) == nil)
    end
    refreshing = false
end

-- Once more a frame after the page or a tab shows: a box filled before it has its size may show nothing
local function RefreshLater()
    ns.RefreshSettingsPanel()
    C_Timer.After(0, ns.RefreshSettingsPanel)
end

local function ShowTab(index)
    currentTab = index
    for i, tab in ipairs(tabs) do
        tab.scroll:SetShown(i == index)
    end
    if PanelTemplates_SetTab then
        PanelTemplates_SetTab(page, index)
    end
    RefreshLater()
end

-- A tab: its button (Blizzard's top tabs, the macro window's) and its own scroll frame under the header
local function CreateTab(header, index, def)
    local button = CreateFrame("Button", NAME .. "Tab" .. index, page, "PanelTopTabButtonTemplate")
    -- the template puts the button into page.Tabs itself (parentArray)
    if type(page.Tabs) ~= "table" then
        page.Tabs = {}
    end
    if page.Tabs[#page.Tabs] ~= button then
        page.Tabs[#page.Tabs + 1] = button
    end
    button:SetID(index)
    button:SetText(def.name)
    button:SetScript("OnClick", function()
        if PlaySound and SOUNDKIT then
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
        end
        ShowTab(index)
    end)
    if index == 1 then
        button:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 14, -TABS_TOP)
    else
        button:SetPoint("LEFT", tabs[index - 1].button, "RIGHT", 0, 0)
    end

    local scroll, content = ns.settings:CreateBody(page, NAME .. "Scroll" .. index, CONTENT_TOP)
    local tab = { button = button, scroll = scroll, content = content, y = -12 }
    tabs[index] = tab
    def.build(tab)
    -- up to the last card: the gap under it would bring a scroll bar that is not needed
    content:SetHeight(math_ceil(-tab.y - CARD_GAP))
end

-- Fill the page; called at login, when the saved settings are loaded
function ns.BuildSettingsPanel()
    if not page or #tabs > 0 then
        return
    end
    -- the controls get their values while they are made, which must not change settings
    refreshing = true
    local header = ns.settings:BuildHeader(page, NAME)
    for index, def in ipairs(TABS) do
        CreateTab(header, index, def)
    end
    if PanelTemplates_SetNumTabs then
        PanelTemplates_SetNumTabs(page, #TABS)
    end
    -- a thin line under the tabs, where the selected one joins the page
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 12, 2 - CONTENT_TOP)
    line:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -12, 2 - CONTENT_TOP)
    refreshing = false
    ShowTab(currentTab)
end

-- Create the page and register it under "Jim's Forever AddOns"
local function RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    page = CreateFrame("Frame", NAME .. "Panel")

    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    page.OnRefresh = ns.RefreshSettingsPanel
    page.OnDefault = function() ns.settings:OnGameDefaults() end
    page:SetScript("OnShow", RefreshLater)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, L.SETTINGS_NAME)
    AddOverviewEntry(parentPanel, category)
end

RegisterSettingsPanel()
