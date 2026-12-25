local _, ns = ...

local L = ns.L

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Gamepad Rebind (FRV-584): the header of the shared
-- settings code (JimsForeverSettings.lua) and, under it, titled cards. The page shows and changes the set picked in
-- "Settings for"; what each setting is stands in SettingsList.lua. The table itself is no part of the page (the Settings
-- panel takes the game's input): its button and the overview page's button open the table's window, and so does this
-- AddOn's entry in the Jim's Forever AddOns menu (it clicks the overview page's button)

local CreateFrame = CreateFrame
local ipairs = ipairs

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local NAME = "ForeverGamepadRebindSettings"

-- The page's geometry, as on the other pages with cards (Forever Craft Queue, Forever PvP Gearing)
local CARD_X = 12      -- a card from the content's edges
local CARD_HEAD = 20   -- a card's title above its box
local CARD_GAP = 16    -- between a card and the next one's title
local PAD = 12         -- inside a card, above its first row and under its last
local CHECK_ROW = 32
local CHECK_SIZE = 28
local BUTTON_ROW = 32
local LABEL_WIDTH = 130 -- a dropdown's label, before it
local DROPDOWN_WIDTH = 140
local NOTE_HEIGHT = 60
-- One size up from the game's usual 12 px: normal, title, greyed
local FONT, FONT_TITLE, FONT_OFF = "GameFontHighlightMed2", "GameFontNormalMed2", "GameFontDisableMed2"
-- A card's background: the tooltip's thin border on a dark, see-through ground
local CARD_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 }
}

local panel
-- The scrolling body of the page once it is built
local content
local category
-- Per control: a function that shows its value and greys it while it does not count
local controls = {}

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

-- Open this AddOn's page (/fgr options)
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

-- Add this AddOn's button to the shared overview page: it opens the table's window (FRV-227: the table opens from
-- the Jim's Forever AddOns menu, whose entries click these buttons); the page itself is in the category's list
local function AddOverviewEntry(parentPanel)
    local index = #parentPanel.foreverEntries + 1
    local y = -64 - (index - 1) * 30

    local button = CreateFrame("Button", nil, parentPanel, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 16, y)
    button:SetText(L.SETTINGS_NAME)
    button:SetScript("OnClick", function()
        if ns.ShowWindow then
            ns.ShowWindow()
        end
    end)

    local description = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("LEFT", button, "RIGHT", 12, 0)
    description:SetText(L.SETTINGS_OVERVIEW)

    parentPanel.foreverEntries[index] = { name = L.SETTINGS_NAME, button = button }
end

--------------------------------------------------------------------------------
-- Cards and their controls
--------------------------------------------------------------------------------

-- Why a setting is greyed: the shown set has the AddOn off (nil: it counts)
local function WhySetOff()
    return not ns.settings:Get("enabled") and string.format(L.SETTINGS_NEEDS, L.SETTINGS_ENABLE) or nil
end

-- A card: its title and a box with a background under it, as high as its rows (EndCard); card.y: where the next row starts
local function Card(top, title)
    local header = content:CreateFontString(nil, "ARTWORK", FONT_TITLE)
    header:SetPoint("TOPLEFT", content, "TOPLEFT", CARD_X + 4, top)
    header:SetText(title)
    local box = CreateFrame("Frame", nil, content, "BackdropTemplate")
    box:SetPoint("TOPLEFT", content, "TOPLEFT", CARD_X, top - CARD_HEAD)
    box:SetPoint("TOPRIGHT", content, "TOPRIGHT", -CARD_X, top - CARD_HEAD)
    if box.SetBackdrop then
        box:SetBackdrop(CARD_BACKDROP)
        box:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4)
    end
    return { box = box, y = -PAD, top = top }
end

-- As high as its rows; returns where the next card starts
local function EndCard(card)
    local height = PAD - card.y
    card.box:SetHeight(height)
    return card.top - CARD_HEAD - height - CARD_GAP
end

-- The checkbox of a declared setting at x, y of a frame. why(): the reason it is greyed for, nil: never
local function Check(parent, x, y, path, why)
    local entry = ns.settings:GetEntry(path)
    local checkbox = CreateFrame("CheckButton", NAME .. path, parent, "UICheckButtonTemplate")
    checkbox:SetSize(CHECK_SIZE, CHECK_SIZE)
    checkbox:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    checkbox.Text:SetFontObject(FONT)
    checkbox.Text:SetText(entry.label)
    -- the label belongs to the box: a click on it switches it, the mouse over it shows the tooltip
    checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
    checkbox:SetScript("OnClick", function(self)
        ns.SetOption(path, self:GetChecked() and true or false, ns.settings:GetShownKey())
    end)
    ns.settings:AddTip(checkbox, { path = path, text = entry.tip, GetReason = why })
    controls[#controls + 1] = function()
        local on = not (why and why())
        checkbox:SetChecked(ns.settings:Get(path))
        checkbox:SetEnabled(on)
        checkbox.Text:SetFontObject(on and FONT or FONT_OFF)
    end
end

-- The label and the dropdown of a declared choice, in a row whose middle is at y of a frame
local function ChoiceDropdown(parent, x, y, path)
    local entry = ns.settings:GetEntry(path)
    local label = parent:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", parent, "TOPLEFT", x, y)
    label:SetText(entry.label)
    local dropdown = CreateFrame("DropdownButton", NAME .. path, parent, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("LEFT", parent, "TOPLEFT", x + LABEL_WIDTH, y)
    dropdown:SetWidth(DROPDOWN_WIDTH)
    dropdown:SetupMenu(function(_, root)
        for _, choice in ipairs(entry.choices) do
            root:CreateRadio(choice.name, function(value)
                return ns.settings:Get(path) == value
            end, function(value)
                ns.SetOption(path, value, ns.settings:GetShownKey())
            end, choice.value)
        end
    end)
    ns.settings:AddTip(dropdown, { path = path, text = entry.tip })
    controls[#controls + 1] = function()
        dropdown:OverrideText(ns.settings:Describe(path, ns.settings:Get(path)))
    end
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

-- Put the shown settings into every control and grey those that do not count now
function ns.RefreshSettingsPanel()
    for _, Refresh in ipairs(controls) do
        Refresh()
    end
end

-- Fill the page; called at login, when the saved settings are loaded
function ns.BuildSettingsPanel()
    if not panel or content then
        return
    end
    ns.settings:BuildHeader(panel, NAME)
    -- Defaults leaves the table: its question and its tooltip say so
    local defaults = ns.settings.header.defaults
    defaults:SetScript("OnClick", ns.AskDefaults)
    defaults:HookScript("OnEnter", function()
        GameTooltip:AddLine(L.DEFAULTS_TIP, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    local _
    _, content = ns.settings:CreateBody(panel, NAME .. "Scroll", 4)

    Check(content, CARD_X, -8, "enabled")

    local bindings = Card(-50, L.SETTINGS_TABLE_CARD)
    local open = CreateFrame("Button", NAME .. "Open", bindings.box, "UIPanelButtonTemplate")
    open:SetSize(200, 24)
    open:SetPoint("LEFT", bindings.box, "TOPLEFT", 14, bindings.y - BUTTON_ROW / 2)
    open:SetText(L.SETTINGS_OPEN)
    open:SetScript("OnClick", function()
        ns.ShowWindow()
    end)
    ns.settings:AddTip(open, { title = L.SETTINGS_OPEN, text = L.SETTINGS_OPEN_TIP })
    bindings.y = bindings.y - BUTTON_ROW
    ChoiceDropdown(bindings.box, 14, bindings.y - BUTTON_ROW / 2, "buttonNames")
    bindings.y = bindings.y - BUTTON_ROW

    local trouble = Card(EndCard(bindings), L.SETTINGS_TROUBLE)
    Check(trouble.box, 10, trouble.y, "override", WhySetOff)
    trouble.y = trouble.y - CHECK_ROW
    local bottom = EndCard(trouble)

    local note = content:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    note:SetPoint("TOPLEFT", content, "TOPLEFT", CARD_X + 4, bottom)
    note:SetWidth(600)
    note:SetJustifyH("LEFT")
    note:SetText(L.SETTINGS_NOTE)
    content:SetHeight(NOTE_HEIGHT - bottom)

    ns.RefreshSettingsPanel()
end

-- Create the page and register it under "Jim's Forever AddOns"
local function RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    panel = CreateFrame("Frame", "ForeverGamepadRebindSettingsPanel")
    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    panel.OnRefresh = ns.RefreshSettingsPanel
    panel.OnDefault = function() ns.OnGameDefaults() end
    panel:SetScript("OnShow", ns.RefreshSettingsPanel)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, panel, L.SETTINGS_NAME)
    AddOverviewEntry(parentPanel)
end

RegisterSettingsPanel()
