local _, ns = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Camp Features (FRV-581): the header of the shared
-- settings code (JimsForeverSettings.lua) and under it one scrolling column of titled cards. The page shows and changes
-- the set picked in "Settings for"; what each setting is and what its tooltip says stands in SettingsList.lua. Move,
-- Reset position and Test act on the alerts at once, so they go by the settings this character uses.

local L = ns.L

local CreateFrame = CreateFrame
local ipairs = ipairs
local math_floor = math.floor
local string_format = string.format

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local NAME = "ForeverCampFeaturesSettings" -- the start of the controls' frame names

-- The page's geometry, as on the other pages with cards
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local INDENT = 24          -- an option of the one above it
local VALUE_ROW = 38       -- the row of a label and its slider, dropdown or button
local VALUE_X = 140        -- where they start
local SLIDER_WIDTH = 220
local COLOR_ROW = 30
local SWATCH = 24
local SHARING_NOTE = 46    -- the room of the note on sharing, three small lines
local NOTE_HEIGHT = 48
-- The feature list: a profession's name, then up to three features per row, and a line between the professions
local OBJECT_COLUMNS = { 136, 296, 456 }
local OBJECT_ROW = 22
local OBJECT_CHECK = 22
local GROUP_X = 14
local GROUP_PADDING = 4
local DIVIDER_HEIGHT = 2
local PROFESSION_WIDTH = 116
-- How far a feature that does not match the search fades
local SEARCH_DIM_ALPHA = 0.35
-- The sound and font menus scroll past this height
local MENU_HEIGHT = 400
-- Wait this long on a sound in the menu before its preview plays, so moving the mouse down the list stays quiet
local HOVER_PREVIEW_DELAY = 0.35
-- One size up from the game's usual 12 px: normal, title, greyed; and the features' smaller ones
local FONT, FONT_TITLE, FONT_OFF = "GameFontHighlightMed2", "GameFontNormalMed2", "GameFontDisableMed2"
local FONT_SMALL, FONT_SMALL_OFF = "GameFontHighlightSmall", "GameFontDisableSmall"
-- A card's background: the tooltip's thin border on a dark, see-through ground
local CARD_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 }
}
-- The warning sign before "You have TomTom arrows disabled": the dialogs' alert icon (the fonts have no emoji),
-- written as CreateSimpleTextureMarkup writes a texture into a text (height, width, x and y offset)
local WARNING_ICON = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:16:16:0:0|t"

-- The shared settings object: there once the saved settings are loaded
local settings
local panel
local category
-- Every control: { Show(), Enable(isOn), Why(): why it does not count now, nil while it does }
local controls = {}
-- The feature list's groups: { button, objects = { { object, checkbox } } }
local groups = {}
local searchBox
-- What the feature search holds (it only fades the features it does not match, it is no setting)
local searchText = ""
-- True while the saved values are put into the controls
local refreshing = false

-- Return the numeric ID of a settings category
local function GetCategoryID(settingsCategory)
    if not settingsCategory then
        return nil
    end
    return (settingsCategory.GetID and settingsCategory:GetID()) or settingsCategory.ID
end

-- True while this AddOn's settings page is on the screen (the alerts then draw above the settings window)
function ns.IsSettingsShown()
    return panel ~= nil and panel:IsVisible() == true
end

-- Open a settings category (not possible in combat)
local function OpenCategory(settingsCategory)
    if InCombatLockdown() then
        ns.PrintError(L.OPTIONS_IN_COMBAT)
        return
    end
    if Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(GetCategoryID(settingsCategory))
    end
end

-- Open this AddOn's panel (/fcf options)
function ns.OpenSettings()
    OpenCategory(category)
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
    button:SetText(L.PANEL_NAME)
    button:SetScript("OnClick", function()
        OpenCategory(settingsCategory)
    end)

    local description = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("LEFT", button, "RIGHT", 12, 0)
    description:SetText(L.PANEL_DESCRIPTION)

    parentPanel.foreverEntries[index] = { name = L.PANEL_NAME, button = button }
end

--------------------------------------------------------------------------------
-- Why a control is greyed (nil: it counts)
--------------------------------------------------------------------------------

local function Never()
    return nil
end

local function Label(path)
    return settings:GetEntry(path).label
end

-- The first of these switches that is off in a set, as the reason; the Enable switch always comes first
local function WhyIn(set, path)
    if not set.enabled then
        return string_format(L.PANEL_NEEDS, Label("enabled"))
    end
    return path and not set[path] and string_format(L.PANEL_NEEDS, Label(path)) or nil
end

local function WhyOff()
    return WhyIn(settings:Shown())
end

local function WhyText()
    return WhyIn(settings:Shown(), "alertText")
end

local function WhySound()
    return WhyIn(settings:Shown(), "alertSound")
end

local function WhyWaypoint()
    return WhyOff() or not ns.HasTomTom() and L.PANEL_NEEDS_TOMTOM or nil
end

local function WhyArrow()
    return WhyWaypoint() or WhyIn(settings:Shown(), "waypoint")
end

local function WhyShowShared()
    return WhyIn(settings:Shown(), "showShared")
end

-- One of two switches is enough
local function WhyEither(first, second)
    local set = settings:Shown()
    return WhyOff() or not (set[first] or set[second])
        and string_format(L.PANEL_NEEDS_EITHER, Label(first), Label(second)) or nil
end

local function WhyHold()
    return WhyEither("alertText", "alertSound")
end

local function WhyShareWith()
    return WhyEither("share", "showShared")
end

-- What acts on the alerts at once goes by the set this character uses, whatever set the page shows
local function WhyTest()
    return WhyIn(settings:Used())
end

local function WhyMove()
    return WhyIn(settings:Used(), "alertText")
end

local function WhyReset()
    return WhyMove() or not ns.AlertPosition() and L.PANEL_AT_DEFAULT_PLACE or nil
end

--------------------------------------------------------------------------------
-- Cards and their rows
--------------------------------------------------------------------------------

-- Change a setting of the shown set
local function Change(path, value)
    ns.SetOption(path, value, settings:GetShownKey())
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

-- A grey note across a frame
local function Note(parent, x, y, font, text)
    local note = parent:CreateFontString(nil, "ARTWORK", font)
    note:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    note:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -x, y)
    note:SetJustifyH("LEFT")
    note:SetText(text)
end

-- The tooltip of a declared setting on one of its controls, also while that is greyed
local function AddTip(frame, path, Why, title)
    settings:AddTip(frame, { path = path, title = title, text = settings:GetEntry(path).tip, GetReason = Why })
end

-- A setting's checkbox at x, y of a frame; returns it and its control
local function Checkbox(parent, x, y, size, path, Why, font, fontOff)
    local checkbox = CreateFrame("CheckButton", NAME .. path, parent, "UICheckButtonTemplate")
    checkbox:SetSize(size, size)
    checkbox:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    checkbox.Text:SetFontObject(font)
    checkbox:SetScript("OnClick", function(self)
        Change(path, self:GetChecked() and true or false)
    end)
    controls[#controls + 1] = {
        Why = Why,
        Show = function() checkbox:SetChecked(settings:Get(path)) end,
        Enable = function(isOn)
            checkbox:SetEnabled(isOn)
            checkbox.Text:SetFontObject(isOn and font or fontOff)
        end
    }
    return checkbox
end

-- The label belongs to its box: a click on it switches it, the mouse over it shows the tooltip
local function SetCheckLabel(checkbox, text)
    checkbox.Text:SetText(text)
    checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
end

-- The next checkbox of a card; indent: an option of the one above it
local function CheckRow(card, path, Why, indent)
    local checkbox = Checkbox(card.box, 10 + (indent or 0), card.y, CHECK_SIZE, path, Why, FONT, FONT_OFF)
    SetCheckLabel(checkbox, Label(path))
    AddTip(checkbox, path, Why)
    card.y = card.y - CHECK_ROW
    return checkbox
end

-- The label of a row's setting, greyed with it; returns the middle of the row
local function RowLabel(card, path, Why)
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16, middle)
    label:SetText(Label(path))
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, path, Why)
    controls[#controls + 1] = {
        Why = Why,
        Show = function() end,
        Enable = function(isOn) label:SetFontObject(isOn and FONT or FONT_OFF) end
    }
    return middle
end

-- A number: a slider with arrows (Blizzard's of the Settings window), its value beside it
local function SliderRow(card, path, Why, x)
    local entry = settings:GetEntry(path)
    local middle = RowLabel(card, path, Why)
    local slider = CreateFrame("Frame", NAME .. path, card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", x or VALUE_X, middle)
    AddTip(slider.Slider, path, Why)
    local text = card.box:CreateFontString(nil, "ARTWORK", FONT)
    text:SetPoint("LEFT", slider, "RIGHT", 14, 0)
    slider:Init(settings:Get(path), entry.min, entry.max, math_floor((entry.max - entry.min) / entry.step + 0.5))
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        value = settings:Check(path, value)
        if not refreshing and value ~= settings:Get(path) then
            Change(path, value)
        end
    end, slider)
    controls[#controls + 1] = {
        Why = Why,
        Show = function()
            slider:SetValue(settings:Get(path))
            text:SetText(settings:Describe(path, settings:Get(path)))
        end,
        Enable = function(isOn)
            slider:SetEnabled(isOn)
            text:SetFontObject(isOn and FONT or FONT_OFF)
        end
    }
end

-- A dropdown of the game's menu style at x and the middle of a row; Fill(root, IsSelected, Pick) builds its menu
local function Dropdown(card, path, Why, x, middle, width, Fill)
    local dropdown = CreateFrame("DropdownButton", NAME .. path, card.box, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("LEFT", card.box, "TOPLEFT", x, middle)
    dropdown:SetWidth(width)
    AddTip(dropdown, path, Why)
    local function IsSelected(value)
        return settings:Get(path) == value
    end
    local function Pick(value)
        Change(path, value)
    end
    dropdown:SetupMenu(function(_, root)
        Fill(root, IsSelected, Pick)
    end)
    controls[#controls + 1] = {
        Why = Why,
        -- the saved choice; the dropdown never works it out itself
        Show = function() dropdown:OverrideText(settings:Describe(path, settings:Get(path))) end,
        Enable = function(isOn) dropdown:SetEnabled(isOn) end
    }
    return dropdown
end

-- A choice of a few: its label and a dropdown of them
local function ChoiceRow(card, path, Why, width)
    Dropdown(card, path, Why, VALUE_X, RowLabel(card, path, Why), width, function(root, IsSelected, Pick)
        for _, choice in ipairs(settings:GetEntry(path).choices) do
            root:CreateRadio(choice.name, IsSelected, Pick, choice.value)
        end
    end)
end

-- A button in the current row of a card; returns it
local function RowButton(card, name, x, width, text, tip, Why, OnClick)
    local button = CreateFrame("Button", NAME .. name, card.box, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetPoint("LEFT", card.box, "TOPLEFT", x, card.y - VALUE_ROW / 2)
    button:SetText(text)
    button:SetScript("OnClick", OnClick)
    settings:AddTip(button, { title = text, text = tip, GetReason = Why })
    controls[#controls + 1] = {
        Why = Why,
        Show = function() end,
        Enable = function(isOn) button:SetEnabled(isOn) end
    }
    return button
end

--------------------------------------------------------------------------------
-- Colors
--------------------------------------------------------------------------------

-- Open Blizzard's color picker on a color, with its opacity (opacityPath, in percent) when it has one; every change shows
-- at once, Cancel brings the old values back. It stays open while another set is picked, so it keeps to the one it was
-- opened for
local function OpenColorPicker(path, opacityPath)
    if not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then
        return
    end
    local color, key = settings:Get(path), settings:GetShownKey()
    local previous = { r = color.r, g = color.g, b = color.b }
    local previousOpacity = opacityPath and settings:Get(opacityPath)
    -- while it opens, the picker can report the new color with the opacity of the color it showed before
    local isOpen = false
    local function Apply()
        if isOpen then
            local r, g, b = ColorPickerFrame:GetColorRGB()
            ns.SetOption(path, { r = r, g = g, b = b }, key)
            if opacityPath then
                ns.SetOption(opacityPath, ColorPickerFrame:GetColorAlpha() * 100, key)
            end
        end
    end
    ColorPickerFrame:SetupColorPickerAndShow({
        r = color.r,
        g = color.g,
        b = color.b,
        hasOpacity = opacityPath ~= nil,
        opacity = opacityPath and previousOpacity / 100 or nil,
        swatchFunc = Apply,
        opacityFunc = opacityPath and Apply or nil,
        cancelFunc = function()
            ns.SetOption(path, previous, key)
            if opacityPath then
                ns.SetOption(opacityPath, previousOpacity, key)
            end
        end
    })
    isOpen = true
end

-- A color: a square in it, its name beside it and its opacity in percent
local function ColorRow(card, path, Why, opacityPath)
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
    AddTip(swatch, path, Why)
    controls[#controls + 1] = {
        Why = Why,
        Show = function()
            local color, opacity = settings:Get(path), opacityPath and settings:Get(opacityPath)
            preview:SetColorTexture(color.r, color.g, color.b, opacity and opacity / 100 or 1)
            label:SetText(Label(path) .. (opacity and " " .. settings:Describe(opacityPath, opacity) or ""))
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
-- The sound and the font
--------------------------------------------------------------------------------

-- The sound menu: every sound of the game A-Z, scrolling; picking one plays it, resting the mouse on one plays it
-- after a moment (one preview at a time)
local function SoundMenu()
    local hoverTimer
    local function CancelHover()
        if hoverTimer then
            hoverTimer:Cancel()
            hoverTimer = nil
        end
    end
    local function OnEnter(_, description)
        CancelHover()
        local key = description:GetData()
        if C_Timer and C_Timer.NewTimer then
            hoverTimer = C_Timer.NewTimer(HOVER_PREVIEW_DELAY, function()
                hoverTimer = nil
                ns.PreviewSound(key)
            end)
        end
    end
    return function(root, IsSelected, Pick)
        local function PickAndPlay(key)
            CancelHover()
            Pick(key)
            ns.PreviewSound(key)
        end
        for _, choice in ipairs(settings:GetEntry("alertSoundKit").choices) do
            local radio = root:CreateRadio(choice.name, IsSelected, PickAndPlay, choice.value)
            radio:SetOnEnter(OnEnter)
            radio:SetOnLeave(CancelHover)
        end
        root:SetScrollMode(MENU_HEIGHT)
    end
end

-- "Sound", its menu and the play button in one row
local function SoundRow(card)
    local middle = card.y - CHECK_ROW / 2 + 2
    CheckRow(card, "alertSound", WhyOff)
    local dropdown = Dropdown(card, "alertSoundKit", WhySound, VALUE_X, middle, SLIDER_WIDTH, SoundMenu())
    -- ▶: the spellbook's next page arrow
    local play = CreateFrame("Button", NAME .. "PlaySound", card.box)
    play:SetSize(24, 24)
    play:SetPoint("LEFT", dropdown, "RIGHT", 6, 0)
    play:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    play:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
    play:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    play:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    play:SetScript("OnClick", function()
        ns.PreviewSound(settings:Get("alertSoundKit"))
    end)
    settings:AddTip(play, { title = L.PANEL_PLAY_SOUND, text = L.PANEL_PLAY_SOUND_TIP, GetReason = WhySound })
    controls[#controls + 1] = {
        Why = WhySound,
        Show = function() end,
        Enable = function(isOn) play:SetEnabled(isOn) end
    }
end

-- The font menu: the client's own font, the game's fonts, then LibSharedMedia's when another AddOn loaded it
local function FillFontMenu(root, IsSelected, Pick)
    root:CreateRadio(L.FONT_DEFAULT, IsSelected, Pick, ns.FONT_DEFAULT)
    local sharedTitle = false
    for _, font in ipairs(ns.FontChoices()) do
        if font.shared and not sharedTitle then
            sharedTitle = true
            root:CreateDivider()
            root:CreateTitle(L.FONT_SHARED)
        end
        root:CreateRadio(font.name, IsSelected, Pick, font.path)
    end
    root:SetScrollMode(MENU_HEIGHT)
end

--------------------------------------------------------------------------------
-- The features
--------------------------------------------------------------------------------

-- Fade every feature the search does not match (by its name or its profession's), and a profession none of whose
-- features match. A faded checkbox still works: the search only helps to find one
local function ApplySearch()
    for _, group in ipairs(groups) do
        local anyMatch = false
        for _, item in ipairs(group.objects) do
            local matches = ns.MatchesSearch(searchText, ns.ObjectName(item.object), group.name)
            item.checkbox:SetAlpha(matches and 1 or SEARCH_DIM_ALPHA)
            anyMatch = anyMatch or matches
        end
        group.button:SetAlpha(anyMatch and 1 or SEARCH_DIM_ALPHA)
    end
end

-- Blizzard's search box (magnifier, "Search" until you type, its clear button; its own scripts stay, ours is hooked)
local function CreateSearchBox(card, x, middle)
    local search = CreateFrame("EditBox", NAME .. "Search", card.box, "SearchBoxTemplate")
    search:SetSize(180, 20)
    search:SetPoint("LEFT", card.box, "TOPLEFT", x, middle)
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)
    search:HookScript("OnTextChanged", function(self)
        searchText = self:GetText() or ""
        ApplySearch()
    end)
    settings:AddTip(search, { title = L.PANEL_SEARCH, text = L.PANEL_SEARCH_TIP })
    return search
end

-- Empty the feature search (the page closed): the next time the list is whole again
local function ClearSearch()
    searchText = ""
    searchBox:SetText("")
    searchBox:ClearFocus()
    ApplySearch()
end

-- A thin line across a card: the options' own divider (Blizzard_SettingsList.xml)
local function Divider(card)
    local line = card.box:CreateTexture(nil, "ARTWORK")
    line:SetAtlas("Options_HorizontalDivider")
    line:SetPoint("TOPLEFT", card.box, "TOPLEFT", GROUP_X, card.y)
    line:SetPoint("TOPRIGHT", card.box, "TOPRIGHT", -GROUP_X, card.y)
    line:SetHeight(DIVIDER_HEIGHT)
    card.y = card.y - DIVIDER_HEIGHT - GROUP_PADDING
end

-- A profession's name as a button: a click switches all of its features on, or off when all of them are on
local function ProfessionButton(card, profession, name)
    local button = CreateFrame("Button", NAME .. "Profession_" .. profession, card.box)
    button:SetSize(PROFESSION_WIDTH, OBJECT_ROW)
    button:SetPoint("TOPLEFT", card.box, "TOPLEFT", GROUP_X, card.y)
    -- gold like the titles, white under the mouse, grey while the AddOn is disabled
    local text = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    text:SetPoint("LEFT", button, "LEFT", 4, 0)
    text:SetJustifyH("LEFT")
    button:SetFontString(text)
    button:SetNormalFontObject("GameFontNormal")
    button:SetHighlightFontObject("GameFontHighlight")
    button:SetDisabledFontObject("GameFontDisable")
    button:SetText(name)
    button:SetScript("OnClick", function()
        if PlaySound and SOUNDKIT then
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
        ns.ToggleProfession(profession, settings:GetShownKey())
    end)
    settings:AddTip(button, { title = name, text = string_format(L.PANEL_PROFESSION_TIP, name), GetReason = WhyOff })
    controls[#controls + 1] = {
        Why = WhyOff,
        Show = function() end,
        Enable = function(isOn) button:SetEnabled(isOn) end
    }
    return button
end

-- One feature's checkbox; its tooltip and label name it as the client does, which can come after login
local function ObjectCheckbox(card, object, x)
    local path = "objects." .. object.key
    local checkbox = Checkbox(card.box, x, card.y, OBJECT_CHECK, path, WhyOff, FONT_SMALL, FONT_SMALL_OFF)
    local tip = { path = path, text = settings:GetEntry(path).tip, GetReason = WhyOff }
    settings:AddTip(checkbox, tip)
    controls[#controls + 1] = {
        Why = Never,
        Show = function()
            tip.title = ns.ObjectName(object)
            SetCheckLabel(checkbox, tip.title)
        end,
        Enable = function() end
    }
    return checkbox
end

-- One group per profession, in the order of ns.PROFESSIONS, under a line each
local function FeatureGroups(card)
    for _, profession in ipairs(ns.PROFESSIONS) do
        Divider(card)
        local group = { name = L["PROFESSION_" .. profession], objects = {} }
        group.button = ProfessionButton(card, profession, group.name)
        for _, object in ipairs(ns.OBJECTS) do
            if object.profession == profession then
                local column = #group.objects % #OBJECT_COLUMNS + 1
                if #group.objects > 0 and column == 1 then
                    card.y = card.y - OBJECT_ROW
                end
                group.objects[#group.objects + 1] = { object = object,
                    checkbox = ObjectCheckbox(card, object, OBJECT_COLUMNS[column]) }
            end
        end
        card.y = card.y - OBJECT_ROW - GROUP_PADDING
        groups[#groups + 1] = group
    end
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

-- In red right next to "Point TomTom's arrow at it", shown while TomTom's own arrow is switched off
local function ArrowWarning(card, checkbox)
    local warning = card.box:CreateFontString(NAME .. "ArrowWarning", "ARTWORK", "GameFontRedSmall")
    warning:SetPoint("LEFT", checkbox.Text, "RIGHT", 10, 0)
    warning:SetText(WARNING_ICON .. " " .. L.PANEL_ARROW_WARNING)
    controls[#controls + 1] = {
        Why = Never,
        -- read again each time: it is TomTom's setting
        Show = function()
            warning:SetShown(WhyArrow() == nil and settings:Get("waypointArrow") and ns.TomTomArrowEnabled() == false)
        end,
        Enable = function() end
    }
end

local function BuildCards(column)
    local general = Card(column, L.PANEL_GENERAL)
    CheckRow(general, "enabled", Never)
    RowButton(general, "Test", 14, 100, L.PANEL_TEST, L.PANEL_TEST_TIP, WhyTest, function() ns.ShowTestAlert() end)
    general.y = general.y - VALUE_ROW
    EndCard(general)

    local text = Card(column, L.PANEL_TEXT)
    CheckRow(text, "alertText", WhyOff)
    SliderRow(text, "alertSeconds", WhyText)
    Dropdown(text, "alertFont", WhyText, VALUE_X, RowLabel(text, "alertFont", WhyText), SLIDER_WIDTH, FillFontMenu)
    SliderRow(text, "alertFontSize", WhyText)
    ColorRow(text, "alertTextColor", WhyText)
    ColorRow(text, "alertBackground", WhyText, "alertBackgroundOpacity")
    local move = RowButton(text, "Move", 14, 100, L.PANEL_MOVE, L.PANEL_MOVE_TIP, WhyMove, function()
        ns.SetMoving(not ns.IsMoving())
    end)
    controls[#controls + 1] = {
        Why = Never,
        Show = function() move:SetText(ns.IsMoving() and L.PANEL_MOVE_DONE or L.PANEL_MOVE) end,
        Enable = function() end
    }
    RowButton(text, "ResetPosition", 124, 130, L.PANEL_RESET_POSITION, L.PANEL_RESET_POSITION_TIP, WhyReset, function()
        ns.SetAlertPosition(nil)
    end)
    text.y = text.y - VALUE_ROW
    EndCard(text)

    local sound = Card(column, L.PANEL_SOUND)
    SoundRow(sound)
    EndCard(sound)

    local waypoint = Card(column, L.PANEL_WAYPOINT)
    CheckRow(waypoint, "waypoint", WhyWaypoint)
    ArrowWarning(waypoint, CheckRow(waypoint, "waypointArrow", WhyArrow, INDENT))
    ChoiceRow(waypoint, "chatLine", WhyOff, SLIDER_WIDTH)
    EndCard(waypoint)

    local when = Card(column, L.PANEL_WHEN)
    CheckRow(when, "alertOnce", WhyOff)
    CheckRow(when, "alertOwn", WhyOff)
    CheckRow(when, "holdAlerts", WhyHold)
    EndCard(when)

    local sharing = Card(column, L.PANEL_SHARING)
    CheckRow(sharing, "share", WhyOff)
    CheckRow(sharing, "showShared", WhyOff)
    ChoiceRow(sharing, "shareWith", WhyShareWith, 260)
    SliderRow(sharing, "sharedDistance", WhyShowShared, 270)
    -- what sharing sends and who can see that you run the AddOn
    Note(sharing.box, 16, sharing.y - 4, "GameFontDisableSmall", L.PANEL_SHARING_NOTE)
    sharing.y = sharing.y - SHARING_NOTE
    EndCard(sharing)

    local features = Card(column, L.PANEL_OBJECTS)
    RowButton(features, "AllOn", 14, 90, L.PANEL_ALL_ON, L.PANEL_ALL_ON_TIP, WhyOff, function()
        ns.SetAllObjects(true, settings:GetShownKey())
    end)
    RowButton(features, "AllOff", 112, 90, L.PANEL_ALL_OFF, L.PANEL_ALL_OFF_TIP, WhyOff, function()
        ns.SetAllObjects(false, settings:GetShownKey())
    end)
    searchBox = CreateSearchBox(features, 226, features.y - VALUE_ROW / 2)
    features.y = features.y - VALUE_ROW - GROUP_PADDING
    FeatureGroups(features)
    EndCard(features)

    Note(column.content, CARD_X + 4, column.y, "GameFontDisable", L.PANEL_NOTE)
    column.content:SetHeight(NOTE_HEIGHT - column.y)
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
    -- the features' names may be new: the search follows them
    ApplySearch()
end

-- Build the panel and register it under "Jim's Forever AddOns"; the settings are loaded by then
function ns.RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end
    settings = ns.settings

    panel = CreateFrame("Frame", NAME .. "Panel")
    refreshing = true
    settings:BuildHeader(panel, NAME)
    local _, content = settings:CreateBody(panel, NAME .. "Scroll", 4)
    BuildCards({ content = content, y = -8 })
    refreshing = false

    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    panel.OnRefresh = RefreshSettingsPanel
    panel.OnDefault = function() settings:OnGameDefaults() end
    panel:SetScript("OnShow", RefreshSettingsPanel)
    -- alerts showing while the page opens or closes move above or back below the settings window
    panel:HookScript("OnShow", ns.UpdateAlertStrata)
    -- leaving the page ends Move (the preview cannot stay without its Done button) and empties the search
    panel:HookScript("OnHide", function()
        ns.SetMoving(false)
        ns.UpdateAlertStrata()
        ClearSearch()
    end)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, panel, L.PANEL_NAME)
    AddOverviewEntry(parentPanel, category)

    ns.RefreshSettingsPanel = RefreshSettingsPanel
    RefreshSettingsPanel()
end
