local _, ns = ...

local L = ns.L

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing: enable, the settings of the plan
-- (the PvP trinket first, the picks not bought with Honor, what values the items), where to buy an item on its tooltip,
-- the alerts, the enchant advice, the tracker, the plan's line on tooltips and the queue in the statistics. The whole
-- page is FRV-688

local ipairs = ipairs
local CreateFrame = CreateFrame

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"

local panel
local category
local enabledBox, trinketBox, picksBox, soldByBox, weightsLabel, weightsDropdown
-- [an alert's setting] = its checkbox
local alertBoxes = {}
-- The options of ns.SetOption, top to bottom, of = the one it goes with, y = its own height beside the plan's settings
-- (nil: below the one before it); [setting] = its checkbox or slider
local OPTIONS = {
    { key = "enchantAdvice", y = -106 },
    { key = "onlyMyEnchants", of = "enchantAdvice", y = -134 },
    { key = "showTracker" },
    { key = "lockTracker", of = "showTracker" },
    { key = "hideTrackerInCombat", of = "showTracker" },
    { key = "trackerScale", of = "showTracker" },
    { key = "trackerOpacity", of = "showTracker" },
    { key = "planTooltip" },
    { key = "queueTime" }
}
local optionControls = {}
-- True while the saved values are written into the sliders, which is no change by the player
local refreshing = false

-- Open this AddOn's page (not possible in combat)
function ns.OpenSettings()
    if InCombatLockdown() then
        ns.PrintError(L.ERROR_SETTINGS_COMBAT)
        return
    end
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory((category.GetID and category:GetID()) or category.ID)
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

-- Add this AddOn's button to the shared overview page (the minimap button's menu clicks it too): it opens the window,
-- whose gear opens this page
local function AddOverviewEntry(parentPanel)
    local index = #parentPanel.foreverEntries + 1
    local button = CreateFrame("Button", nil, parentPanel, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 16, -64 - (index - 1) * 30)
    button:SetText(L.SETTINGS_NAME)
    button:SetScript("OnClick", function()
        ns.ShowWindow()
    end)

    local description = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("LEFT", button, "RIGHT", 12, 0)
    description:SetText(L.SETTINGS_DESCRIPTION)

    parentPanel.foreverEntries[index] = { name = L.SETTINGS_NAME, button = button }
end

-- Create a checkbox with its text
local function CreateCheckbox(name, x, y, text, onClick)
    local checkbox = CreateFrame("CheckButton", name, panel, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    checkbox:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(text)
    checkbox:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
    end)
    return checkbox
end

-- Create a slider for a setting of ns.LIMITS, its name and value above it
local function CreateSlider(name, x, y, key)
    local limit = ns.LIMITS[key]
    local slider = CreateFrame("Slider", name, panel, "UISliderTemplateWithLabels")
    slider:SetSize(190, 17)
    slider:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    slider:SetMinMaxValues(limit.min, limit.max)
    slider:SetValueStep(limit.step)
    slider:SetObeyStepOnDrag(true)
    slider.Low:SetText(limit.min .. "%")
    slider.High:SetText(limit.max .. "%")
    slider:SetScript("OnValueChanged", function(_, value)
        if not refreshing then
            ns.SetOption(key, value)
        end
    end)
    return slider
end

local function RefreshOptions(enabled)
    local db = ns.GetDB()
    refreshing = true
    for _, option in ipairs(OPTIONS) do
        local control = optionControls[option.key]
        local usable = enabled and (not option.of or db[option.of])
        if ns.LIMITS[option.key] then
            control:SetValue(db[option.key])
            -- the saved number: one typed in the chat may lie between two of the slider's steps
            control.Text:SetText(string.format(L.SETTINGS_PERCENT, L.OPTION_NAMES[option.key], db[option.key]))
        else
            control:SetChecked(db[option.key])
        end
        control:SetEnabled(usable)
        control.Text:SetFontObject(usable and "GameFontHighlight" or "GameFontDisable")
    end
    refreshing = false
end

-- Sync every control with the saved settings
local function RefreshSettingsPanel()
    local enabled = ns.GetDB().enabled
    local font = enabled and "GameFontHighlight" or "GameFontDisable"
    enabledBox:SetChecked(enabled)
    trinketBox:SetChecked(ns.GetDB().trinketFirst)
    trinketBox:SetEnabled(enabled)
    trinketBox.Text:SetFontObject(font)
    picksBox:SetChecked(ns.GetDB().includePicks)
    picksBox:SetEnabled(enabled)
    picksBox.Text:SetFontObject(font)
    soldByBox:SetChecked(ns.GetDB().soldByTooltip)
    soldByBox:SetEnabled(enabled)
    soldByBox.Text:SetFontObject(font)
    weightsLabel:SetFontObject(font)
    weightsDropdown:SetEnabled(enabled)
    local weights = ns.CurrentWeights()
    -- the saved choice; the dropdown never works it out itself
    weightsDropdown:OverrideText(weights and weights.text or "")
    for _, alert in ipairs(ns.ALERTS) do
        local box = alertBoxes[alert.key]
        local usable = enabled and (not alert.of or ns.GetDB()[alert.of])
        box:SetChecked(ns.GetDB()[alert.key])
        box:SetEnabled(usable)
        box.Text:SetFontObject(usable and "GameFontHighlight" or "GameFontDisable")
    end
    RefreshOptions(enabled)
end

-- Everything back to its default: "Defaults" and the Settings panel's "Restore All Defaults"
local function RestoreDefaults()
    if ns.GetDB().enabled ~= ns.DEFAULTS.enabled then
        ns.SetAddonEnabled(ns.DEFAULTS.enabled)
    end
    ns.SetTrinketFirst(ns.DEFAULTS.trinketFirst)
    ns.SetIncludePicks(ns.DEFAULTS.includePicks)
    ns.SetSoldByTooltip(ns.DEFAULTS.soldByTooltip)
    for _, alert in ipairs(ns.ALERTS) do
        ns.SetAlert(alert.key, ns.DEFAULTS[alert.key])
    end
    for _, option in ipairs(OPTIONS) do
        ns.SetOption(option.key, ns.DEFAULTS[option.key])
    end
    ns.SetWeights(nil)
end

-- The menu of what can value the items: Pawn's visible scales and the built-in weights
local function SetupWeightsMenu()
    local function IsSelected(weights)
        local now = ns.CurrentWeights()
        return now ~= nil and now.scale == weights.scale and now.profile == weights.profile
    end
    weightsDropdown:SetupMenu(function(_, root)
        for _, weights in ipairs(ns.WeightsList()) do
            root:CreateRadio(string.format(weights.scale and L.WEIGHTS_PAWN or L.WEIGHTS_BUILT_IN, weights.text),
                IsSelected, ns.SetWeights, weights)
        end
    end)
end

-- Build the panel and register it under "Jim's Forever AddOns"
local function RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    panel = CreateFrame("Frame", "ForeverPvPGearingSettingsPanel")

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText(L.SETTINGS_TITLE)

    local version = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. ns.GetVersion())

    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3")
    header:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, -52)
    header:SetText(L.SETTINGS_USER)

    -- canvas pages get no Blizzard "Defaults" button, so the panel has its own
    local defaults = CreateFrame("Button", "ForeverPvPGearingSettingsDefaults", panel, "UIPanelButtonTemplate")
    defaults:SetSize(110, 22)
    defaults:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -16)
    defaults:SetText(L.SETTINGS_DEFAULTS)
    defaults:SetScript("OnClick", RestoreDefaults)

    enabledBox = CreateCheckbox("ForeverPvPGearingSettingsEnabled", 14, -76, L.SETTINGS_ENABLE, ns.SetAddonEnabled)
    trinketBox = CreateCheckbox("ForeverPvPGearingSettingsTrinketFirst", 32, -106, L.SETTINGS_TRINKET, ns.SetTrinketFirst)
    picksBox = CreateCheckbox("ForeverPvPGearingSettingsPicks", 32, -134, L.SETTINGS_PICKS, ns.SetIncludePicks)
    soldByBox = CreateCheckbox("ForeverPvPGearingSettingsSoldBy", 32, -162, L.SETTINGS_SOLD_BY, ns.SetSoldByTooltip)

    weightsLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    weightsLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 38, -202)
    weightsLabel:SetText(L.SETTINGS_WEIGHTS)
    weightsDropdown = CreateFrame("DropdownButton", "ForeverPvPGearingSettingsWeights", panel, "WowStyle1DropdownTemplate")
    weightsDropdown:SetPoint("LEFT", weightsLabel, "RIGHT", 10, 0)
    weightsDropdown:SetWidth(220)
    SetupWeightsMenu()

    local alerts = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3")
    alerts:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, -242)
    alerts:SetText(L.SETTINGS_ALERTS)
    for i, alert in ipairs(ns.ALERTS) do
        alertBoxes[alert.key] = CreateCheckbox("ForeverPvPGearingSettings" .. alert.key, alert.of and 50 or 32,
            -238 - i * 28, L.ALERT_NAMES[alert.name], function(on)
                ns.SetAlert(alert.key, on)
            end)
    end

    -- the second column, beside the alerts
    local display, y = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalMed3"), -266
    display:SetPoint("TOPLEFT", panel, "TOPLEFT", 322, -242)
    display:SetText(L.SETTINGS_DISPLAY)
    for _, option in ipairs(OPTIONS) do
        local name, x = "ForeverPvPGearingSettings" .. option.key, option.of and 350 or 332
        if ns.LIMITS[option.key] then
            optionControls[option.key] = CreateSlider(name, x + 6, y - 20, option.key)
            y = y - 56
        else
            optionControls[option.key] = CreateCheckbox(name, x, option.y or y, L.OPTION_NAMES[option.key], function(on)
                ns.SetOption(option.key, on)
            end)
            y = option.y and y or y - 28
        end
    end

    -- optional Settings callbacks: refresh when shown, "Restore All Defaults"
    panel.OnRefresh = RefreshSettingsPanel
    panel.OnDefault = RestoreDefaults
    panel:SetScript("OnShow", RefreshSettingsPanel)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, panel, L.SETTINGS_NAME)
    AddOverviewEntry(parentPanel)
    ns.RefreshSettingsPanel = RefreshSettingsPanel
end

RegisterSettingsPanel()
