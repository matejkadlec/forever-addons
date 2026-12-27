local _, ns = ...

local L = ns.L

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Craft Queue (FRV-582): the header of the shared
-- settings code (JimsForeverSettings.lua) and, under it, titled cards. The page shows and changes the set picked in
-- "Settings for"; what each setting is stands in SettingsList.lua, what it does in its tooltip.

local CreateFrame = CreateFrame
local ipairs = ipairs

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local NAME = "ForeverCraftQueueSettings"

-- The page's geometry, as on the other pages with cards (Forever PvP Gearing, Forever Spell Timers)
local CARD_X = 12      -- a card from the content's edges
local CARD_HEAD = 20   -- a card's title above its box
local CARD_GAP = 16    -- between a card and the next one's title
local PAD = 12         -- inside a card, above its first row and under its last
local CHECK_ROW = 32
local CHECK_SIZE = 28
local BUTTON_ROW = 38
local NOTE_HEIGHT = 40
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

-- Open this AddOn's page (/fcq options)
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
-- Cards and their controls
--------------------------------------------------------------------------------

-- Why a setting is greyed: the shown set has the AddOn off (nil: it counts)
local function WhySetOff()
    return not ns.settings:Get("enabled") and string.format(L.SETTINGS_NEEDS, L.SETTINGS_ENABLE) or nil
end

-- The same for what acts on the queue panel at once, whatever set the page shows
local function WhyOff()
    return not ns.IsEnabled() and string.format(L.SETTINGS_NEEDS, L.SETTINGS_ENABLE) or nil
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

-- The next checkbox of a card
local function CheckRow(card, path)
    Check(card.box, 10, card.y, path, WhySetOff)
    card.y = card.y - CHECK_ROW
end

-- A button on the current row of a card
local function CardButton(card, name, x, width, label, tip, OnClick)
    local button = CreateFrame("Button", NAME .. name, card.box, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetPoint("LEFT", card.box, "TOPLEFT", x, card.y - BUTTON_ROW / 2)
    button:SetText(label)
    button:SetScript("OnClick", OnClick)
    ns.settings:AddTip(button, { title = label, text = tip, GetReason = WhyOff })
    controls[#controls + 1] = function()
        button:SetEnabled(WhyOff() == nil)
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
    local _
    _, content = ns.settings:CreateBody(panel, NAME .. "Scroll")

    Check(content, CARD_X, -8, "enabled")

    local queue = Card(-50, L.SETTINGS_PANEL)
    CheckRow(queue, "dock")
    CheckRow(queue, "autoOpen")
    CheckRow(queue, "openOnAdd")
    CheckRow(queue, "confirmClear")
    CardButton(queue, "Show", 14, 180, L.SETTINGS_OPEN_PANEL, L.SETTINGS_OPEN_PANEL_TIP, function()
        ns.ShowPanelAbove()
    end)
    CardButton(queue, "ResetPosition", 204, 130, L.SETTINGS_RESET_POSITION, L.SETTINGS_RESET_POSITION_TIP, function()
        ns.SetPanelPosition(nil)
        ns.ApplySettings()
    end)
    queue.y = queue.y - BUTTON_ROW

    local run = Card(EndCard(queue), L.SETTINGS_RUN)
    CheckRow(run, "wheel")
    CheckRow(run, "doneSound")
    CheckRow(run, "alertSound")
    CheckRow(run, "stepChat")
    CheckRow(run, "flash")
    local bottom = EndCard(run)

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

    panel = CreateFrame("Frame", "ForeverCraftQueueSettingsPanel")
    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    panel.OnRefresh = ns.RefreshSettingsPanel
    panel.OnDefault = function() ns.settings:OnGameDefaults() end
    panel:SetScript("OnShow", ns.RefreshSettingsPanel)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, panel, L.SETTINGS_NAME)
    AddOverviewEntry(parentPanel, category)
end

RegisterSettingsPanel()
