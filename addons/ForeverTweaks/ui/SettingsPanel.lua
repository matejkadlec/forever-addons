local _, FTW = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Tweaks. Built like Forever PvP Gearing's page: the
-- header of the shared settings code (JimsForeverSettings.lua) and under it one scrolling column of titled cards, whose
-- settings explain themselves in their tooltips. The page shows and changes the set picked in "Settings for"; only the
-- anonymous mode is one for all characters.

local CreateFrame = CreateFrame
local ipairs = ipairs
local math_floor = math.floor

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Tweaks"
local CHILD_DESCRIPTION = "Minimap zone text, chat input, history and copying, player arrows and anonymous mode"
local NAME = "ForeverTweaksSettings" -- the start of the controls' frame names

-- The page's geometry
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local RADIO_ROW = 24
local VALUE_ROW = 38       -- the row of a label and its slider
local INDENT = 24          -- a setting that belongs to the one above it
local VALUE_X = 220        -- where a slider starts
local SLIDER_WIDTH = 220
-- One size up from the game's usual 12 px: normal, title, greyed
local FONT, FONT_TITLE, FONT_OFF = "GameFontHighlightMed2", "GameFontNormalMed2", "GameFontDisableMed2"
-- A card's background: the tooltip's thin border on a dark, see-through ground
local CARD_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 }
}

local settings = FTW.settings
local panel
-- Every control: { Show(), Enable(isOn), Why(): why it does not count now, nil while it does }
local controls = {}
-- True while the saved values are put into the controls
local refreshing = false

-- Return the numeric ID of a settings category
local function GetCategoryID(category)
    if not category then
        return nil
    end
    return (category.GetID and category:GetID()) or category.ID
end

-- Open a settings category (not possible in combat)
local function OpenCategory(category)
    if InCombatLockdown() then
        FTW.PrintError("open settings. Not available in combat")
        return
    end
    if Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(GetCategoryID(category))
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

--------------------------------------------------------------------------------
-- Why a setting does not count now
--------------------------------------------------------------------------------

local function Needs(label)
    return "Needs \"" .. label .. "\"."
end

-- Why every declared setting but the first switch is greyed
local function WhyOff()
    return not settings:Get("enabled") and Needs(settings:GetEntry("enabled").label) or nil
end

-- The same for a setting that belongs to a switch
local function WhyWithout(path)
    return function()
        return WhyOff() or not settings:Get(path) and Needs(settings:GetEntry(path).label) or nil
    end
end

-- The same for a font size, which counts only with "Custom font size"
local function WhyNotCustom(path)
    return function()
        return WhyOff() or settings:Get(path) ~= "size" and Needs(settings:Describe(path, "size")) or nil
    end
end

-- The anonymous mode is on or off with the settings the playing character uses, whatever set the page shows
local function WhyNotAnonymous()
    return not FTW.IsAddonEnabled() and "Forever Tweaks is disabled for the character you play." or nil
end

local function Never()
    return nil
end

--------------------------------------------------------------------------------
-- Cards and their rows
--------------------------------------------------------------------------------

-- A titled box with a background under the column's last one, as high as its rows (EndCard); card.y is where the next
-- row starts
local function Card(column, title)
    local header = column.content:CreateFontString(nil, "ARTWORK", FONT_TITLE)
    header:SetPoint("TOPLEFT", column.content, "TOPLEFT", CARD_X + 4, column.y)
    header:SetText(title)
    local box = CreateFrame("Frame", nil, column.content, "BackdropTemplate")
    box:SetPoint("TOPLEFT", column.content, "TOPLEFT", CARD_X, column.y - CARD_HEAD)
    box:SetPoint("TOPRIGHT", column.content, "TOPRIGHT", -CARD_X, column.y - CARD_HEAD)
    if box.SetBackdrop then
        box:SetBackdrop(CARD_BACKDROP)
        box:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4)
    end
    return { column = column, box = box, y = -PAD }
end

local function EndCard(card)
    local column, height = card.column, PAD - card.y
    card.box:SetHeight(height)
    column.y = column.y - CARD_HEAD - height - CARD_GAP
    column.content:SetHeight(-column.y - CARD_GAP + PAD)
end

-- The tooltip of a row on one of its controls, also while that is greyed
local function AddTip(frame, def)
    settings:AddTip(frame, { path = def.path, title = def.label, text = def.tip, GetReason = def.Why })
end

-- A checkbox. def: name, label, tip, Why, indent, Get(), Set(isOn); path: a declared setting, which brings most of them
local function Check(card, def)
    if def.path then
        def.name, def.label, def.Why = def.path, settings:GetEntry(def.path).label, def.Why or WhyOff
        def.Get = function() return settings:Get(def.path) end
        def.Set = function(isOn) FTW.SetOption(def.path, isOn, settings:GetShownKey()) end
    end
    local checkbox = CreateFrame("CheckButton", NAME .. def.name, card.box, "UICheckButtonTemplate")
    checkbox:SetSize(CHECK_SIZE, CHECK_SIZE)
    checkbox:SetPoint("TOPLEFT", card.box, "TOPLEFT", 10 + (def.indent or 0), card.y)
    card.y = card.y - CHECK_ROW
    checkbox.Text:SetFontObject(FONT)
    checkbox.Text:SetText(def.label)
    -- the label belongs to the box: a click on it switches it, the mouse over it shows the tooltip
    checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
    checkbox:SetScript("OnClick", function(self)
        def.Set(self:GetChecked() and true or false)
    end)
    AddTip(checkbox, def)
    controls[#controls + 1] = {
        Why = def.Why,
        Show = function() checkbox:SetChecked(def.Get()) end,
        Enable = function(isOn)
            checkbox:SetEnabled(isOn)
            checkbox.Text:SetFontObject(isOn and FONT or FONT_OFF)
        end
    }
end

-- One radio button per choice of a setting. tips: [value] = what the choice does
local function Radios(card, path, tips)
    for _, choice in ipairs(settings:GetEntry(path).choices) do
        local radio = CreateFrame("CheckButton", NAME .. path .. choice.value, card.box, "UIRadioButtonTemplate")
        radio:SetPoint("TOPLEFT", card.box, "TOPLEFT", 16, card.y - 4)
        card.y = card.y - RADIO_ROW
        radio.text:SetFontObject(FONT)
        radio.text:SetText(choice.name)
        radio:SetHitRectInsets(0, -radio.text:GetStringWidth() - 6, 0, 0)
        radio:SetScript("OnClick", function()
            FTW.SetOption(path, choice.value, settings:GetShownKey())
        end)
        AddTip(radio, { path = path, label = choice.name, tip = tips[choice.value], Why = WhyOff })
        controls[#controls + 1] = {
            Why = WhyOff,
            Show = function() radio:SetChecked(settings:Get(path) == choice.value) end,
            Enable = function(isOn)
                radio:SetEnabled(isOn)
                radio.text:SetFontObject(isOn and FONT or FONT_OFF)
            end
        }
    end
end

-- A number under the setting it belongs to: a slider with arrows (Blizzard's of the Settings window), its value beside it
local function SliderRow(card, def)
    local path, entry = def.path, settings:GetEntry(def.path)
    def.label = entry.label
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16 + INDENT, middle)
    label:SetText(entry.label)
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, def)
    local slider = CreateFrame("Frame", NAME .. path, card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    AddTip(slider.Slider, def)
    local text = card.box:CreateFontString(nil, "ARTWORK", FONT)
    text:SetPoint("LEFT", slider, "RIGHT", 14, 0)

    slider:Init(settings:Get(path), entry.min, entry.max, math_floor((entry.max - entry.min) / entry.step + 0.5))
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        value = settings:Check(path, value)
        if not refreshing and value ~= settings:Get(path) then
            FTW.SetOption(path, value, settings:GetShownKey())
        end
    end, slider)
    controls[#controls + 1] = {
        Why = def.Why,
        Show = function()
            slider:SetValue(settings:Get(path))
            text:SetText(settings:Describe(path, settings:Get(path)))
        end,
        Enable = function(isOn)
            slider:SetEnabled(isOn)
            label:SetFontObject(isOn and FONT or FONT_OFF)
            text:SetFontObject(isOn and FONT or FONT_OFF)
        end
    }
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

local function BuildCards(column)
    local general = Card(column, "General")
    Check(general, { path = "enabled", Why = Never, tip = "All tweaks below. Off: everything looks and works as Blizzard made it." })
    EndCard(general)

    local zone = Card(column, "Minimap zone text")
    Radios(zone, "zoneMode", {
        size = "Shows the zone's name above the minimap in the size set below.",
        hide = "Hides the zone's name and its bar above the minimap.",
        default = "Leaves the zone's name as Blizzard shows it."
    })
    SliderRow(zone, { path = "zoneSize", Why = WhyNotCustom("zoneMode"), tip = "The size of the zone's name above the minimap." })
    EndCard(zone)

    local chat = Card(column, "Chat input")
    Radios(chat, "chatMode", {
        auto = "The line you type in has the font size of its chat window, also after you change that one.",
        size = "The line you type in has the size set below.",
        default = "Leaves the line you type in as Blizzard shows it."
    })
    SliderRow(chat, { path = "chatSize", Why = WhyNotCustom("chatMode"), tip = "The size of the text in the line you type in." })
    EndCard(chat)

    local history = Card(column, "Chat history")
    Check(history, { path = "chatHistoryArrows", tip = "While you type, Up and Down go through the messages you sent, as Alt + "
        .. "Up / Down does. In a fight the two keys move your character." })
    EndCard(history)

    local copy = Card(column, "Chat copy")
    Check(copy, { path = "chatCopy", tip = "Lines of the chat as plain text in a small window, for Ctrl+C. /ftw copy or a key "
        .. "(Options > Keybindings) opens it with every line of the chat window, also what AddOns printed. Off: the click "
        .. "below, the command and the key do nothing." })
    Check(copy, { path = "chatCopyClick", indent = INDENT, Why = WhyWithout("chatCopy"), tip = "A click into the text "
        .. "of a line puts it into the window, a click on another line adds it below. A click on a player's name, an item or "
        .. "another link does what it always did; only a channel's name, such as [2. Trade], copies its line too and no longer "
        .. "opens the chat input. Right-click and Shift+click stay the game's." })
    EndCard(copy)

    local arrows = Card(column, "Player arrows")
    Check(arrows, { path = "mapArrow", tip = "Your arrow on the world map in the size set below. Off: Blizzard's size (1.00x)." })
    SliderRow(arrows, { path = "arrowScale", Why = WhyWithout("mapArrow"),
        tip = "The size of your arrow on the world map; 1.00x is Blizzard's." })
    Check(arrows, { path = "minimapArrow", tip = "Draws a bigger arrow over your own on the minimap. The game does not let "
        .. "AddOns resize its arrow, so it can only get bigger." })
    SliderRow(arrows, { path = "minimapArrowScale", Why = WhyWithout("minimapArrow"),
        tip = "The size of the arrow drawn over your own on the minimap." })
    EndCard(arrows)

    local screenshots = Card(column, "Screenshots")
    local ANONYMOUS = "Anonymous mode (for screenshots)"
    Check(screenshots, {
        name = "anonMode", label = ANONYMOUS, Why = WhyNotAnonymous,
        tip = "Hides player, pet and guild names, friendly players' nameplates, player tooltips and the chat windows. Off: your "
            .. "name settings are back as they were. One switch for all characters; Defaults leaves it alone. Also /ftw anon "
            .. "or a key (Options > Keybindings). Names still hidden with it off: /ftw anon reset.",
        Get = function() return FTW.GetSaved().anonMode end,
        Set = FTW.SetAnonymousMode
    })
    Check(screenshots, {
        name = "anonHideChat", label = "Also hide the chat windows", indent = INDENT,
        tip = "Off: anonymous mode leaves the chat windows alone, so it can stay on while you play or record; the names in the "
            .. "chat can be read then. On by default, one switch for all characters.",
        Why = function()
            return WhyNotAnonymous() or not FTW.GetSaved().anonMode and Needs(ANONYMOUS) or nil
        end,
        Get = function() return FTW.GetSaved().anonHideChat end,
        Set = FTW.SetAnonymousHideChat
    })
    EndCard(screenshots)
end

-- Put the shown settings into every control and grey those that do not count now
local function RefreshSettingsPanel()
    if refreshing then
        return
    end
    refreshing = true
    for _, control in ipairs(controls) do
        control.Show()
        control.Enable(control.Why() == nil)
    end
    refreshing = false
end

-- Build the panel and register it under "Jim's Forever AddOns"
function FTW.RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    panel = CreateFrame("Frame", "ForeverTweaksSettingsPanel")
    -- building the sliders sets their values, which must not change settings
    refreshing = true
    settings:BuildHeader(panel, NAME)
    local _, content = settings:CreateBody(panel, NAME .. "Scroll", 4)
    BuildCards({ content = content, y = -8 })
    refreshing = false

    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    panel.OnRefresh = RefreshSettingsPanel
    panel.OnDefault = function() settings:OnGameDefaults() end
    panel:SetScript("OnShow", RefreshSettingsPanel)

    local parentPanel = EnsureForeverAddOnsCategory()
    FTW.settingsCategory = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, panel, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, FTW.settingsCategory)

    FTW.RefreshSettingsPanel = RefreshSettingsPanel
    RefreshSettingsPanel()
end

-- Open this AddOn's settings panel (/ftw options)
function FTW.OpenSettings()
    OpenCategory(FTW.settingsCategory)
end
