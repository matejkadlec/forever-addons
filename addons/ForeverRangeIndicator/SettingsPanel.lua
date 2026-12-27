local _, ns = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Range Indicator. Built like Forever Map Tweaks'
-- page: the header of the shared settings code (JimsForeverSettings.lua) and under it one scrolling column of titled cards,
-- whose settings explain themselves in their tooltips. The page shows and changes the set picked in "Settings for".

local CreateFrame = CreateFrame
local ipairs = ipairs
local math_floor = math.floor

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Range Indicator"
local CHILD_DESCRIPTION = "Range marker at your target's nameplate (Hunters)"
local PANEL_NAME = "ForeverRangeIndicatorSettingsPanel"
local NAME = "ForeverRangeIndicatorSettings" -- the start of the controls' frame names

-- The page's geometry
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local RADIO_ROW = 28       -- the row of the shapes
local SHAPE_WIDTH = 116    -- a shape's column in it
local POSITION_WIDTH = 94  -- a position's column, right of the label
local VALUE_ROW = 38       -- the row of a label and its slider
local VALUE_X = 140        -- where a slider starts
local SLIDER_WIDTH = 220
local COLOR_ROW = 30
local SWATCH = 24
local NOTE_HEIGHT = 48     -- the room of the note's three lines
-- One size up from the game's usual 12 px: normal, title, greyed
local FONT, FONT_TITLE, FONT_OFF = "GameFontHighlightMed2", "GameFontNormalMed2", "GameFontDisableMed2"
-- A card's background: the tooltip's thin border on a dark, see-through ground
local CARD_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 }
}

local settings = ns.settings
local settingsCategory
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
        print(ns.FormatErrorMessage(ns.ADDON_PREFIX, "open settings. Not available in combat"))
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
-- Cards and their rows
--------------------------------------------------------------------------------

-- Why every setting but the first switch is greyed, nil while it counts
local function WhyOff()
    return not settings:Get("enabled") and "Needs \"" .. settings:GetEntry("enabled").label .. "\"." or nil
end

local function Never()
    return nil
end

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
end

-- The grey note under the cards: what belongs to the whole page
local function Note(column, text)
    local note = column.content:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    note:SetPoint("TOPLEFT", column.content, "TOPLEFT", CARD_X + 4, column.y)
    note:SetPoint("TOPRIGHT", column.content, "TOPRIGHT", -CARD_X, column.y)
    note:SetJustifyH("LEFT")
    note:SetText(text)
    column.content:SetHeight(NOTE_HEIGHT - column.y)
end

-- The tooltip of a row on one of its controls, also while that is greyed
local function AddTip(frame, def)
    settings:AddTip(frame, { path = def.path, title = def.title, text = def.tip, GetReason = def.Why })
end

-- A checkbox. def: path, tip, Why
local function Check(card, def)
    def.Why = def.Why or WhyOff
    local checkbox = CreateFrame("CheckButton", NAME .. def.path, card.box, "UICheckButtonTemplate")
    checkbox:SetSize(CHECK_SIZE, CHECK_SIZE)
    checkbox:SetPoint("TOPLEFT", card.box, "TOPLEFT", 10, card.y)
    card.y = card.y - CHECK_ROW
    checkbox.Text:SetFontObject(FONT)
    checkbox.Text:SetText(settings:GetEntry(def.path).label)
    -- the label belongs to the box: a click on it switches it, the mouse over it shows the tooltip
    checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
    checkbox:SetScript("OnClick", function(self)
        ns.SetOption(def.path, self:GetChecked() and true or false, settings:GetShownKey())
    end)
    AddTip(checkbox, def)
    controls[#controls + 1] = {
        Why = def.Why,
        Show = function() checkbox:SetChecked(settings:Get(def.path)) end,
        Enable = function(isOn)
            checkbox:SetEnabled(isOn)
            checkbox.Text:SetFontObject(isOn and FONT or FONT_OFF)
        end
    }
end

-- Show the marker as it is set, in a color of its own
local function ShowMarker(texture, shape, color)
    texture:SetTexture(ns.GetShapeTexture(shape, settings:Get("outline")))
    texture:SetVertexColor(color.r, color.g, color.b)
end

-- The shapes side by side, each with a preview after its name
local function ShapeRow(card)
    for index, shape in ipairs(ns.SHAPES) do
        local radio = CreateFrame("CheckButton", NAME .. "shape" .. shape.value, card.box, "UIRadioButtonTemplate")
        radio:SetPoint("TOPLEFT", card.box, "TOPLEFT", 16 + (index - 1) * SHAPE_WIDTH, card.y - 4)
        radio.text:SetFontObject(FONT)
        radio.text:SetText(shape.name)
        local icon = card.box:CreateTexture(nil, "ARTWORK")
        icon:SetSize(14, 14)
        icon:SetPoint("LEFT", radio.text, "RIGHT", 5, 0)
        radio:SetHitRectInsets(0, -radio.text:GetStringWidth() - 25, 0, 0)
        radio:SetScript("OnClick", function()
            ns.SetOption("shape", shape.value, settings:GetShownKey())
        end)
        AddTip(radio, { path = "shape", title = shape.name, tip = "The marker's shape.", Why = WhyOff })
        controls[#controls + 1] = {
            Why = WhyOff,
            Show = function()
                radio:SetChecked(settings:Get("shape") == shape.value)
                ShowMarker(icon, shape.value, settings:Get("colors.inRange"))
            end,
            Enable = function(isOn)
                radio:SetEnabled(isOn)
                radio.text:SetFontObject(isOn and FONT or FONT_OFF)
                icon:SetAlpha(isOn and 1 or 0.4)
            end
        }
    end
    card.y = card.y - RADIO_ROW
end

-- The marker's positions side by side, right of their label
local function PositionRow(card, path, tip)
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16, middle)
    label:SetText(settings:GetEntry(path).label)
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, { path = path, tip = tip, Why = WhyOff })
    controls[#controls + 1] = {
        Why = WhyOff,
        Show = function() end,
        Enable = function(isOn) label:SetFontObject(isOn and FONT or FONT_OFF) end
    }
    for index, position in ipairs(settings:GetEntry(path).choices) do
        local radio = CreateFrame("CheckButton", NAME .. path .. position.value, card.box, "UIRadioButtonTemplate")
        radio:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X + (index - 1) * POSITION_WIDTH, middle)
        radio.text:SetFontObject(FONT)
        radio.text:SetText(position.name)
        radio:SetHitRectInsets(0, -radio.text:GetStringWidth() - 6, 0, 0)
        radio:SetScript("OnClick", function()
            ns.SetOption(path, position.value, settings:GetShownKey())
        end)
        AddTip(radio, { path = path, title = position.name, tip = tip, Why = WhyOff })
        controls[#controls + 1] = {
            Why = WhyOff,
            Show = function() radio:SetChecked(settings:Get(path) == position.value) end,
            Enable = function(isOn)
                radio:SetEnabled(isOn)
                radio.text:SetFontObject(isOn and FONT or FONT_OFF)
            end
        }
    end
end

-- A number: a slider with arrows (Blizzard's of the Settings window), its value with the unit beside it
local function SliderRow(card, path, tip)
    local entry = settings:GetEntry(path)
    local def = { path = path, tip = tip, Why = WhyOff }
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16, middle)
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
            ns.SetOption(path, value, settings:GetShownKey())
        end
    end, slider)
    controls[#controls + 1] = {
        Why = WhyOff,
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

-- Open Blizzard's color picker on a color and its opacity; every change shows at once, Cancel brings the old ones back.
-- It stays open while another set is picked, so it keeps to the one it was opened for
local function OpenColorPicker(path, opacityPath)
    if not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then
        return
    end
    local color = settings:Get(path)
    local previous, previousOpacity = { r = color.r, g = color.g, b = color.b }, settings:Get(opacityPath)
    local key = settings:GetShownKey()
    -- while it opens, the picker can report the new color with the opacity of the color it showed before
    local isOpen = false
    local function Apply()
        if isOpen then
            local r, g, b = ColorPickerFrame:GetColorRGB()
            ns.SetOption(path, { r = r, g = g, b = b }, key)
            ns.SetOption(opacityPath, ColorPickerFrame:GetColorAlpha() * 100, key)
        end
    end
    ColorPickerFrame:SetupColorPickerAndShow({
        r = color.r,
        g = color.g,
        b = color.b,
        hasOpacity = true,
        opacity = previousOpacity / 100,
        swatchFunc = Apply,
        opacityFunc = Apply,
        cancelFunc = function()
            ns.SetOption(path, previous, key)
            ns.SetOption(opacityPath, previousOpacity, key)
        end
    })
    isOpen = true
end

-- A range state's color: the marker in it on a dark square, its name beside it, and its opacity where it is not solid
local function ColorRow(card, state, tip)
    local path, opacityPath = "colors." .. state, "opacity." .. state
    local swatch = CreateFrame("Button", NAME .. path, card.box)
    swatch:SetSize(SWATCH, SWATCH)
    swatch:SetPoint("LEFT", card.box, "TOPLEFT", 16, card.y - COLOR_ROW / 2)
    card.y = card.y - COLOR_ROW
    local background = swatch:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.1, 0.1, 0.1, 0.9)
    local preview = swatch:CreateTexture(nil, "ARTWORK")
    preview:SetPoint("CENTER")
    preview:SetSize(16, 16)
    local highlight = swatch:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.15)
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", swatch, "RIGHT", 10, 0)
    swatch:SetScript("OnClick", function()
        OpenColorPicker(path, opacityPath)
    end)
    AddTip(swatch, { path = path, tip = tip .. " Click to change the color and its opacity: at 0% the marker is hidden in "
        .. "this state.", Why = WhyOff })
    controls[#controls + 1] = {
        Why = WhyOff,
        Show = function()
            ShowMarker(preview, settings:Get("shape"), settings:Get(path))
            local name, opacity = settings:GetEntry(path).label, settings:Get(opacityPath)
            label:SetText(opacity == 0 and name .. " (hidden)" or opacity < 100 and name .. " (" .. opacity .. "%)" or name)
            -- the name belongs to the square: a click on it opens the color picker too
            swatch:SetHitRectInsets(0, -label:GetStringWidth() - 10, 0, 0)
        end,
        Enable = function(isOn)
            swatch:SetEnabled(isOn)
            preview:SetAlpha(isOn and 1 or 0.4)
            label:SetFontObject(isOn and FONT or FONT_OFF)
        end
    }
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

local function BuildCards(column)
    local general = Card(column, "General")
    Check(general, { path = "enabled", Why = Never, tip = "Shows the marker at your target's nameplate, Plater's or the "
        .. "game's." })
    EndCard(general)

    local marker = Card(column, "Marker")
    ShapeRow(marker)
    Check(marker, { path = "outline", tip = "A dark edge around the marker, so it stands out on a bright background." })
    EndCard(marker)

    local position = Card(column, "Size and position")
    SliderRow(position, "size", "The marker's width and height.")
    PositionRow(position, "position", "Where the marker sits at the nameplate's health bar. \"Offset X\" and \"Offset Y\" "
        .. "move it from there, for example above a name that stands over the bar.")
    SliderRow(position, "offsetX", "Moves the marker to the right of its position; below 0 to the left.")
    SliderRow(position, "offsetY", "Moves the marker up from its position; below 0 down.")
    EndCard(position)

    local colors = Card(column, "Colors")
    ColorRow(colors, "inRange", "The target is in Auto Shot range: 8 to 35 yards, more with Hawk Eye.")
    ColorRow(colors, "nearEdge", "Still in range, but close to the minimum or maximum range: about 8 to 10 yards, and "
        .. "the last 5 yards before the maximum range (6 to 9 with Hawk Eye). The game tells distances only in steps.")
    ColorRow(colors, "tooClose", "Below the minimum range.")
    ColorRow(colors, "tooFar", "Beyond the maximum range.")
    EndCard(colors)

    Note(column, "Only active on Hunter characters, and only while your target's nameplate is shown.")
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

-- Build the panel and register it under "Jim's Forever AddOns"; the settings are loaded by then
function ns.RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    local panel = CreateFrame("Frame", PANEL_NAME)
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
    settingsCategory = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, panel, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, settingsCategory)

    ns.RefreshSettingsPanel = RefreshSettingsPanel
    RefreshSettingsPanel()
end

-- Open this AddOn's settings panel (the options command)
function ns.OpenSettings()
    OpenCategory(settingsCategory)
end
