local _, ns = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spell Timers. Built like Forever Marketplace's
-- page (FRV-834): the header of the shared settings code (JimsForeverSettings.lua, FRV-575), the tab General and one
-- per class with bars or reminders, and on each tab titled cards whose settings explain themselves in their tooltips. The page
-- shows and changes the set picked in "Settings for"; what each setting is stands in SettingsList.lua. A class's tab
-- can be set on every character, but the Unsealed Wrath card is greyed where the talent of the player is missing.

local CreateFrame = CreateFrame
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_concat = table.concat

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Spell Timers"
local CHILD_DESCRIPTION = "Countdown bars for your class's timed spells (Paladin seals, Summon Hawk, Weakened Soul) "
    .. "and reminders"
local NAME = "ForeverSpellTimersSettings"

-- The page's geometry: the canvas is about 665 x 600 px (Blizzard_SettingsPanel.xml)
local TABS_TOP = 6         -- the tabs' buttons under the header
local CONTENT_TOP = 40     -- the tabs' scroll frames under the header
-- A tab's least width. By itself the template takes that of its two side textures, about 72, and ten tabs would not fit
-- into the page's 665
local MIN_TAB_WIDTH = 58
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local VALUE_ROW = 38       -- the row of a label and what sets its value
local LINE_ROW = 24        -- a card's line of text
local INDENT = 24          -- a setting that belongs to the one above it
local UNLEARNED_X = 160    -- a spell card's line on a spell not learned yet, right of its checkbox
local UNLEARNED_GAP = 8    -- a reminder's, from the end of its checkbox's label
local SAMPLE_ROW = 50      -- the row that shows a text as it looks in play
local VALUE_X = 300        -- where a row's slider, dropdown or colors start
local SLIDER_WIDTH = 220
local SWATCH, SWATCH_GAP = 20, 4
local MENU_HEIGHT = 300    -- a longer menu scrolls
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
-- Every control: { Show(), Enable(on), why(db): why it does not count now, nil while it does (WhyOff without one) }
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

-- Open this AddOn's page (/fst options)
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
-- What the page shows
--------------------------------------------------------------------------------

-- The settings the page shows and changes: those of the character picked in "Settings for", else those in use
local function Shown()
    return ns.settings:Shown()
end

-- Why every setting but the first switch is greyed
local function WhyOff(db)
    return not db.enabled and "Needs \"Enable Forever Spell Timers\"." or nil
end

-- A row's settings from its declaration (SettingsList.lua). def.path: the setting; def.why(db): why it is greyed.
-- Fills in label, limit, choices, unit, Get() and Set(value) where the row does not give its own
local function Declared(def)
    local entry = ns.settings:GetEntry(def.path)
    def.label = def.label or entry.label
    def.entry = entry
    def.Get = def.Get or function()
        return ns.settings:Get(def.path)
    end
    -- key: the set, nil for the shown one
    def.Set = function(value, key)
        ns.SetOption(def.path, value, key)
    end
    return def
end

-- The tooltip of a row on one of its controls, also while that is greyed; title, text: others than the row's.
-- def.GetNote(): a last line while the row counts, asked for when the tooltip shows
local function AddTip(frame, def, title, text)
    ns.settings:AddTip(frame, {
        path = def.path, title = title or def.label, text = text or def.tip,
        GetReason = function()
            return (def.why or WhyOff)(Shown()) or def.GetNote and def.GetNote()
        end
    })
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

-- Add a control to those that Refresh brings in step
local function AddControl(control)
    controls[#controls + 1] = control
end

-- A text at the left of a card's row; font: its look while it counts; indent: farther to the right
local function RowLabel(card, text, middle, font, indent)
    local label = card.box:CreateFontString(nil, "ARTWORK", font or FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16 + (indent or 0), middle)
    label:SetText(text)
    return label
end

-- The label of a value with the setting's tooltip; returns the label and the middle of its row
local function ValueLabel(card, def)
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = RowLabel(card, def.label, middle, nil, def.indent)
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, def)
    return label, middle
end

-- A checkbox, which it returns. def: name (its frame's), path, tip, why, GetNote, indent
local function Check(card, def)
    Declared(def)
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
    AddControl({
        why = def.why,
        Show = function()
            checkbox:SetChecked(def.Get())
        end,
        Enable = function(on)
            checkbox:SetEnabled(on)
            checkbox.Text:SetFontObject(on and FONT or FONT_OFF)
        end
    })
    return checkbox
end

-- A box to type a number into; Set gets what was typed and keeps it in the setting's range
local function NumberBox(card, def)
    local box = CreateFrame("EditBox", NAME .. def.name .. "Input", card.box, "InputBoxTemplate")
    -- a number of four digits needs more room
    local digits = math_max(3, #tostring(def.entry.max))
    box:SetSize(digits > 3 and 46 or 38, 24)
    box:SetFontObject(FONT)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(digits)
    box:SetJustifyH("CENTER")
    AddTip(box, def)

    -- the cursor back at the start keeps the text from being scrolled out of sight when it is set while the page is
    -- being shown (the same fix as Blizzard's auction house quantity box)
    local function ShowNumber()
        box:SetText(tostring(def.Get()))
        box:SetCursorPosition(0)
    end
    -- a typed number applies with Enter or a click elsewhere, Esc brings the saved one back
    local restore = false
    -- the set the number was typed for: another one can be picked while the cursor is still in the box
    local key = nil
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
            def.Set(value, key)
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

-- A number: a slider with arrows (Blizzard's of the Settings window) and a box to type it in, each following the other.
-- def: name, path, tip, why, indent
local function NumberRow(card, def)
    local limit = Declared(def).entry
    local label, middle = ValueLabel(card, def)
    local slider = CreateFrame("Frame", NAME .. def.name .. "Slider", card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    if slider.Slider then
        AddTip(slider.Slider, def)
    end
    local box = NumberBox(card, def)
    box:SetPoint("LEFT", slider, "RIGHT", 14, 0)
    local unit = card.box:CreateFontString(nil, "ARTWORK", FONT)
    unit:SetPoint("LEFT", box, "RIGHT", 4, 0)
    unit:SetText(strtrim(limit.unit or ""))

    if slider.Init then
        slider:Init(def.Get(), limit.min, limit.max, limit.max - limit.min)
        slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
            value = math_floor(value + 0.5)
            if not refreshing and value ~= def.Get() then
                def.Set(value)
            end
        end, slider)
    end
    AddControl({
        why = def.why,
        Show = function()
            if slider.SetValue then
                slider:SetValue(def.Get())
            end
            box.Refill()
        end,
        Enable = function(on)
            if slider.SetEnabled then
                slider:SetEnabled(on)
            end
            box:SetEnabled(on)
            label:SetFontObject(on and FONT or FONT_OFF)
            unit:SetFontObject(on and FONT or FONT_OFF)
            slider:SetAlpha(on and 1 or 0.45)
            box:SetAlpha(on and 1 or 0.45)
        end
    })
end

-- A choice. def: name, path, tip, why; Choices() (a list of { value, name }) where the declaration has none or not every
-- one counts, Get() where the saved one is not what counts; returns the dropdown
local function DropdownRow(card, def)
    local choices = Declared(def).entry.choices
    local label, middle = ValueLabel(card, def)
    local dropdown = CreateFrame("DropdownButton", NAME .. def.name, card.box, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    dropdown:SetWidth(SLIDER_WIDTH)
    dropdown:SetupMenu(function(_, root)
        for _, choice in ipairs(def.Choices and def.Choices() or choices) do
            root:CreateRadio(choice.name, function(value)
                return def.Get() == value
            end, function(value)
                def.Set(value)
            end, choice.value)
        end
        root:SetScrollMode(MENU_HEIGHT)
    end)
    AddTip(dropdown, def)
    AddControl({
        why = def.why,
        Show = function()
            dropdown:OverrideText(ns.settings:Describe(def.path, def.Get()))
        end,
        Enable = function(on)
            dropdown:SetEnabled(on)
            label:SetFontObject(on and FONT or FONT_OFF)
        end
    })
    return dropdown
end

-- Open Blizzard's color picker on a color; every change shows at once, Cancel brings the old one back. It stays open
-- while another set is picked, so it keeps to the one it was opened for. opacityPath: the setting of the color's opacity
-- in percent, nil for a color without one
local function OpenColorPicker(color, Set, opacityPath)
    if not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then
        return
    end
    local previous = { r = color.r, g = color.g, b = color.b }
    local previousOpacity = opacityPath and ns.settings:Get(opacityPath)
    local key = ns.settings:GetShownKey()
    -- while it opens, the picker can report the new color with the opacity of the color it showed before
    local isOpen = false
    local function Apply()
        if not isOpen then
            return
        end
        local r, g, b = ColorPickerFrame:GetColorRGB()
        Set({ r = r, g = g, b = b }, key)
        if opacityPath then
            ns.SetOption(opacityPath, ColorPickerFrame:GetColorAlpha() * 100, key)
        end
    end
    ColorPickerFrame:SetupColorPickerAndShow({
        r = color.r,
        g = color.g,
        b = color.b,
        hasOpacity = opacityPath ~= nil,
        opacity = previousOpacity and previousOpacity / 100,
        swatchFunc = Apply,
        opacityFunc = opacityPath and Apply or nil,
        cancelFunc = function()
            Set(previous, key)
            if opacityPath then
                ns.SetOption(opacityPath, previousOpacity, key)
            end
        end
    })
    isOpen = true
end

-- A square that shows a color; its edge is gold while it is the chosen one. name: its frame's, nil for none
local function Swatch(card, x, middle, name)
    local swatch = CreateFrame("Button", name and NAME .. name, card.box)
    swatch:SetSize(SWATCH, SWATCH)
    swatch:SetPoint("LEFT", card.box, "TOPLEFT", x, middle)
    local edge = swatch:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    local preview = swatch:CreateTexture(nil, "ARTWORK")
    preview:SetPoint("CENTER")
    preview:SetSize(SWATCH - 4, SWATCH - 4)
    local highlight = swatch:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.2)
    function swatch.ShowColor(color, isChosen)
        preview:SetColorTexture(color.r, color.g, color.b, 1)
        if isChosen then
            edge:SetColorTexture(1, 0.82, 0, 1)
        else
            edge:SetColorTexture(0.1, 0.1, 0.1, 0.9)
        end
    end
    return swatch
end

-- True for the same color, as the color picker rounds it
local function IsSameColor(a, b)
    for _, channel in ipairs({ "r", "g", "b" }) do
        if math_floor(a[channel] * 255 + 0.5) ~= math_floor(b[channel] * 255 + 0.5) then
            return false
        end
    end
    return true
end

-- A color: presets to click (def.presets, a list of { name, r, g, b }, nil for none) and a last square that opens the
-- color picker. def: path, tip, why; name (that square's), opacityPath (the setting of the color's opacity) or nil
local function ColorRow(card, def)
    Declared(def)
    local label, middle = ValueLabel(card, def)
    local swatches = {}
    local presets = def.presets or {}
    for index, preset in ipairs(presets) do
        local swatch = Swatch(card, VALUE_X + (index - 1) * (SWATCH + SWATCH_GAP), middle)
        swatch:SetScript("OnClick", function()
            def.Set(preset)
        end)
        AddTip(swatch, def, preset.name)
        swatches[index] = swatch
    end
    local custom = Swatch(card, VALUE_X + #presets * (SWATCH + SWATCH_GAP) + (#presets > 0 and 10 or 0), middle, def.name)
    custom:SetScript("OnClick", function()
        OpenColorPicker(def.Get(), def.Set, def.opacityPath)
    end)
    AddTip(custom, def, "Any color", "Opens the color picker. " .. def.tip)
    local customLabel = card.box:CreateFontString(nil, "ARTWORK", FONT)
    customLabel:SetPoint("LEFT", custom, "RIGHT", 6, 0)
    customLabel:SetText(#presets > 0 and "Custom" or "Change")
    AddControl({
        why = def.why,
        Show = function()
            local color, isPreset = def.Get(), false
            for index, preset in ipairs(presets) do
                local isChosen = IsSameColor(preset, color)
                isPreset = isPreset or isChosen
                swatches[index].ShowColor(preset, isChosen)
            end
            custom.ShowColor(color, #presets > 0 and not isPreset)
            if def.opacityPath then
                local opacity = ns.settings:Get(def.opacityPath)
                customLabel:SetText(opacity < 100 and string_format("Change (%d%%)", opacity) or "Change")
            end
        end,
        Enable = function(on)
            for _, swatch in ipairs(swatches) do
                swatch:SetEnabled(on)
                swatch:SetAlpha(on and 1 or 0.35)
            end
            custom:SetEnabled(on)
            custom:SetAlpha(on and 1 or 0.35)
            label:SetFontObject(on and FONT or FONT_OFF)
            customLabel:SetFontObject(on and FONT or FONT_OFF)
        end
    })
end

-- A button at x of the current row. def: name, label, tip, width, OnClick, why
local function RowButton(card, x, def)
    local button = CreateFrame("Button", NAME .. def.name, card.box, "UIPanelButtonTemplate")
    button:SetSize(def.width, 24)
    button:SetPoint("LEFT", card.box, "TOPLEFT", x, card.y - VALUE_ROW / 2)
    button:SetText(def.label)
    button:SetScript("OnClick", function()
        def.OnClick()
    end)
    AddTip(button, def)
    AddControl({
        why = def.why,
        Show = function() end,
        Enable = function(on)
            button:SetEnabled(on)
        end
    })
end

-- Ask before a place goes back to its default (the settings: JimsForeverSettings.lua asks)
local function Ask(text, callback)
    if StaticPopup_ShowCustomGenericConfirmation then
        StaticPopup_ShowCustomGenericConfirmation({
            text = text,
            callback = callback,
            acceptText = "Confirm",
            cancelText = "Cancel",
            referenceKey = NAME
        })
    end
end

--------------------------------------------------------------------------------
-- The groups of a card with texts of their own: the Unsealed Wrath card and the Reminders card
--------------------------------------------------------------------------------

-- What a group needs to know about its card, a "part" of the settings:
--   path         in front of its settings ("wrathHelper.")
--   names        in front of its controls' names, "" for the first card
--   Get          (db) -> its table of settings
--   Why          (db) -> why its settings are greyed, nil while they count
--   Sample       (db, kind) -> what a sample of a kind of text says and its icon, nil without one (CreateStyledText)
--   sizeTip      what the tooltip of "Font size" adds about the icon
--   conditions   [key] = the tooltip of a condition's row; a condition without one has no row
--   noCondition  the grey line while no condition is checked

-- A thin line across the card, over a group of settings or under it
local function Line(card)
    local line = card.box:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.6)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", card.box, "TOPLEFT", 12, card.y - 6)
    line:SetPoint("TOPRIGHT", card.box, "TOPRIGHT", -12, card.y - 6)
    card.y = card.y - 12
end

-- A line and the name of the group of settings under it
local function GroupTitle(card, part, title)
    Line(card)
    local header = RowLabel(card, title, card.y - LINE_ROW / 2, FONT_TITLE)
    card.y = card.y - LINE_ROW
    AddControl({
        why = part.Why, Show = function() end,
        Enable = function(on)
            header:SetFontObject(on and FONT_TITLE or FONT_OFF)
        end
    })
end

-- A row that shows a text as it looks in play; a click plays its effect again
local function SampleRow(card, part, kind)
    local frame = CreateFrame("Frame", nil, card.box)
    frame:SetPoint("TOPLEFT", card.box, "TOPLEFT", 16, card.y)
    frame:SetPoint("TOPRIGHT", card.box, "TOPRIGHT", -16, card.y)
    frame:SetHeight(SAMPLE_ROW)
    frame:SetClipsChildren(true)
    frame:EnableMouse(true)
    card.y = card.y - SAMPLE_ROW
    -- on a frame of its own, so the row cuts off a text that is too big for it
    local inner = CreateFrame("Frame", nil, frame)
    inner:SetAllPoints()
    local text = ns.CreateStyledText(inner)
    local shown = nil -- the look that is shown, so another setting's change does not start the effect again

    local function Show()
        if not frame:IsVisible() then
            return
        end
        local db = Shown()
        local style = part.Get(db)[kind]
        local sample, icon = part.Sample(db, kind)
        local look = string_format("%s %s %d %.3f %.3f %.3f %s %s %d %s %d", sample, style.font, style.size, style.color.r,
            style.color.g, style.color.b, style.effect, style.repeatMode, style.repeatCount, style.speed,
            icon and icon.size or 0)
        if look ~= shown then
            shown = look
            text:Show(sample, style, icon)
        end
    end
    frame:SetScript("OnShow", Show)
    frame:SetScript("OnHide", function()
        text:Stop()
        shown = nil
    end)
    frame:SetScript("OnMouseUp", function()
        shown = nil
        Show()
    end)
    AddTip(frame, { label = "Sample", tip = "How the text looks in a fight. Click it to play its effect again.",
        why = part.Why })
    AddControl({
        why = part.Why, Show = Show,
        Enable = function(on)
            frame:SetAlpha(on and 1 or 0.35)
        end
    })
end

-- The settings of one kind of text
local function BuildTextGroup(card, part, kind, title)
    GroupTitle(card, part, title)
    SampleRow(card, part, kind)

    local function WhyNoEffect(db)
        return part.Why(db) or part.Get(db)[kind].effect == "none" and "Not used while \"Effect\" is None." or nil
    end
    -- the row of one setting of this text
    local function Option(key, tip, why)
        return { name = part.names .. kind .. key, path = part.path .. kind .. "." .. key, tip = tip, why = why or part.Why }
    end

    local font = Option("font", "The text's font. With LibSharedMedia the fonts of your other AddOns are in the list too.")
    font.Choices = function()
        local list = {}
        for index, choice in ipairs(ns.FontChoices()) do
            list[index] = { value = choice.path, name = choice.name }
        end
        return list
    end
    DropdownRow(card, font)
    NumberRow(card, Option("size", "The height of the text in pixels. " .. part.sizeTip))
    local color = Option("color", "The color of the text.")
    color.presets = ns.TEXT_COLORS
    ColorRow(card, color)
    DropdownRow(card, Option("effect", "How the text moves when it comes up."))
    local dropdown = DropdownRow(card, Option("repeatMode", "How often the effect plays for each new text: on and on, "
        .. "once, or as often as you set (1 to 99).", WhyNoEffect))
    local count = Declared(Option("repeatCount", "How often the effect plays: 1 to 99.", WhyNoEffect))
    local box = NumberBox(card, count)
    box:SetPoint("LEFT", dropdown, "RIGHT", 14, 0)
    AddControl({
        why = WhyNoEffect,
        Show = function()
            box:SetShown(part.Get(Shown())[kind].repeatMode == "custom")
            box.Refill()
        end,
        Enable = function(on)
            box:SetEnabled(on)
            box:SetAlpha(on and 1 or 0.45)
        end
    })
    DropdownRow(card, Option("speed", "How fast the effect plays.", WhyNoEffect))
end

-- "Enable conditions": when a card's texts show (Conditions.lua, FRV-875)
local function BuildConditions(card, part)
    local function WhyNotUsed(db)
        return part.Why(db) or part.Get(db).conditions.always and "Not used while \"Always\" is checked." or nil
    end
    -- why a row that extends another one is greyed; parentWhy: why the other one is
    local function Needs(parent, parentWhy)
        return function(db)
            return WhyNotUsed(db) or (parentWhy(db) or not part.Get(db).conditions[parent])
                and string_format("Needs \"%s\".", ns.CONDITION_NAMES[parent]) or nil
        end
    end
    -- the row of one condition, for a card that has it; name: its control's
    local function Condition(Row, key, name, why, indent)
        if part.conditions[key] then
            Row(card, { name = part.names .. name, path = part.path .. "conditions." .. key, tip = part.conditions[key],
                why = why, indent = indent })
        end
    end
    local whyNoAfterCombat = Needs("inCombat", WhyNotUsed)
    GroupTitle(card, part, "Enable conditions")
    Condition(Check, "always", "Always", part.Why)
    Condition(Check, "inCombat", "InCombat", WhyNotUsed)
    Condition(Check, "afterCombat", "AfterCombat", whyNoAfterCombat, INDENT)
    Condition(NumberRow, "afterCombatSeconds", "AfterCombatSeconds", Needs("afterCombat", whyNoAfterCombat), 2 * INDENT)
    Condition(Check, "stacksLeft", "StacksLeft", WhyNotUsed)
    Condition(Check, "inGroup", "InGroup", WhyNotUsed)
    Condition(NumberRow, "inGroupSeconds", "InGroupSeconds", Needs("inGroup", WhyNotUsed), INDENT)
    Condition(Check, "inDungeon", "InDungeon", WhyNotUsed)
    Condition(Check, "inBattleground", "InBattleground", WhyNotUsed)
    Condition(Check, "enemyTargeted", "EnemyTargeted", WhyNotUsed)
    if part.conditions.hideMounted then
        -- the two below work the other way round
        Line(card)
    end
    Condition(Check, "hideMounted", "HideMounted", WhyNotUsed)
    Condition(Check, "hideResting", "HideResting", WhyNotUsed)
    local note = RowLabel(card, "", card.y - LINE_ROW / 2, FONT_OFF)
    card.y = card.y - LINE_ROW
    AddControl({
        Show = function()
            note:SetText(ns.HasCondition(part.Get(Shown()).conditions) and "" or part.noCondition)
        end,
        Enable = function() end
    })
    -- the card's other settings go on below
    Line(card)
end

-- The line at the top of a card: what the card is for, or why it does nothing here
local function PurposeLine(card, purpose, GetProblem)
    local line = RowLabel(card, "", card.y - LINE_ROW / 2, "GameFontHighlight")
    card.y = card.y - LINE_ROW - 2
    AddControl({
        Show = function()
            local problem = GetProblem()
            line:SetText(problem or purpose)
            line:SetTextColor(1, problem and 0.5 or 1, problem and 0.25 or 1)
        end,
        Enable = function() end
    })
end

-- The orange line right of a checkbox whose spell the character has not learned yet, cut off at the card's edge;
-- GetLine(): what it says, nil for nothing (asked only for the settings the character uses)
local function UnlearnedLine(card, x, middle, GetLine)
    local line = RowLabel(card, "", middle, "GameFontHighlight", x)
    line:SetPoint("RIGHT", card.box, "TOPRIGHT", -PAD, middle)
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    line:SetTextColor(1, 0.5, 0.25)
    AddControl({
        Show = function()
            line:SetText(ns.settings:IsUsedShown() and GetLine() or "")
        end,
        Enable = function() end
    })
end

--------------------------------------------------------------------------------
-- The Reminders cards
--------------------------------------------------------------------------------

-- Why the player's class has no reminders; for other characters' settings nobody knows
local function GetReminderProblem()
    return ns.settings:IsUsedShown() and ns.GetReminderProblem() or nil
end

-- Why the switch of the reminders is greyed, nil where it does something
local function WhyRemindersCardOff(db)
    return WhyOff(db) or GetReminderProblem()
end

-- Why the reminders' settings are greyed, nil while they count
local function WhyRemindersOff(db)
    return WhyRemindersCardOff(db) or not db.reminders.enabled and "Needs \"Enable reminders\"." or nil
end

local REMINDERS = {
    path = "reminders.", names = "Reminders", Why = WhyRemindersOff,
    Get = function(db) return db.reminders end,
    Sample = function(db, kind)
        local line = ns.GetSampleLine((select(2, UnitClass("player"))), kind)
        return ns.DescribeReminder(line, ns.GetSpellName), db.reminders.showIcon
            and { texture = ns.GetSpellIcon(line.spellID), size = ns.ReminderIconSize(db.reminders[kind].size) } or nil
    end,
    sizeTip = "The spell's icon is a little higher than the text.",
    conditions = {
        always = "The reminders show all the time, in and out of combat. The conditions below are not used then.",
        inCombat = "The reminders show while you are in combat.",
        afterCombat = "The reminders stay for some seconds after combat ends, so they do not come and go while you move "
            .. "from one enemy to the next.",
        afterCombatSeconds = "How long the reminders stay after combat ends: 5 to 120 seconds.",
        inDungeon = "The reminders show inside a dungeon or raid, also between pulls.",
        inBattleground = "The reminders show inside a battleground, also out of combat."
    },
    noCondition = "No condition is checked: the reminders never show."
}

-- The settings that all reminders share
local function BuildReminders(tab)
    local card = Card(tab, "Reminders")
    PurposeLine(card, "A line under the bars for a buff that is missing, wrong or about to run out.", GetReminderProblem)
    Check(card, {
        name = "RemindersEnabled", path = "reminders.enabled", why = WhyRemindersCardOff,
        tip = "Switches all reminders on or off, like /fst reminders. Which ones your class has is on its tab."
    })
    BuildConditions(card, REMINDERS)
    NumberRow(card, {
        name = "RemindersWarnBefore", path = "reminders.warnBefore", why = WhyRemindersOff,
        tip = "How long before its end a buff gets a line: 10 to 600 seconds. For a short buff never earlier than a tenth of "
            .. "its length: 18 seconds for one of 3 minutes."
    })
    Check(card, {
        name = "RemindersShowIcon", path = "reminders.showIcon", why = WhyRemindersOff,
        tip = "The icon of the spell at the left of each line."
    })
    Check(card, {
        name = "RemindersWithBars", path = "reminders.withBars", why = WhyRemindersOff,
        tip = "The lines stand under the timer bars and move with them in Edit Mode. Switched off, they have a place and "
            .. "a highlight of their own there."
    })
    RowButton(card, 16, {
        name = "ResetRemindersPosition", label = "Reset position", width = 130,
        OnClick = function()
            Ask("Move the reminders back under the timer bars?", ns.ResetRemindersPosition)
        end,
        why = function(db)
            return WhyRemindersOff(db)
                or db.reminders.withBars and "Not used while \"Move with the timer bars\" is checked." or nil
        end,
        tip = "Moves the reminders back under the timer bars, after you confirm it. For lines that do not move with the "
            .. "bars. The place is one for all characters."
    })
    card.y = card.y - VALUE_ROW
    for _, kind in ipairs(ns.REMINDER_KINDS) do
        BuildTextGroup(card, REMINDERS, kind.key, kind.name)
    end
    RowButton(card, 16, {
        name = "ResetReminders", label = "Reset to default", width = 150, why = WhyRemindersCardOff,
        OnClick = function()
            ns.settings:AskReset(ns.REMINDERS_PART)
        end,
        tip = "Resets the settings of this card only, after you confirm it."
    })
    card.y = card.y - VALUE_ROW
    EndCard(card)
end

-- The control of each kind of option
local OPTION_ROWS = { boolean = Check, choice = DropdownRow, number = NumberRow }

-- Which reminders of a class show, each with its options under it and those they share above them, for a class that has
-- some
local function BuildClassReminders(tab, class)
    local entries = ns.RemindersOfClass(class)
    if #entries == 0 then
        return
    end
    local card = Card(tab, "Reminders")
    local function WhyNoReminders(db)
        return WhyOff(db) or not db.reminders.enabled and "Needs \"Enable reminders\" on the General tab." or nil
    end
    local function OptionRow(option, indent, Why)
        OPTION_ROWS[option.kind](card, {
            name = "ReminderOption" .. option.key, path = "reminders.options." .. option.key, tip = option.note,
            indent = indent, why = Why
        })
    end
    -- the options several of the reminders go by
    for _, option in ipairs(ns.ClassReminderOptions(class)) do
        OptionRow(option, nil, function(db)
            local names = {}
            for _, entry in ipairs(entries) do
                if ns.UsesReminderOption(entry, option.key) then
                    if db.reminders.show[entry.key] then
                        return WhyNoReminders(db)
                    end
                    names[#names + 1] = "\"" .. entry.name .. "\""
                end
            end
            return WhyNoReminders(db)
                or (#names > 1 and "Needs one of these: " or "Needs ") .. table_concat(names, ", ") .. "."
        end)
    end
    for _, entry in ipairs(entries) do
        local middle = card.y - CHECK_SIZE / 2
        -- a spell not learned yet greys nothing: the tab is for the other characters of the class too
        local checkbox = Check(card, {
            name = "Reminder" .. entry.key, path = "reminders.show." .. entry.key, tip = entry.note,
            why = function(db)
                return WhyNoReminders(db) or ns.WhyReminderUnused(entry, db.reminders.options)
            end,
            GetNote = function()
                return ns.settings:IsUsedShown() and ns.GetUnlearnedReminder(entry) or nil
            end
        })
        UnlearnedLine(card, CHECK_SIZE + checkbox.Text:GetStringWidth() + UNLEARNED_GAP, middle, function()
            return ns.GetUnlearnedReminder(entry)
        end)
        for _, option in ipairs(entry.options or {}) do
            OptionRow(option, INDENT, function(db)
                return WhyNoReminders(db)
                    or not db.reminders.show[entry.key] and string_format("Needs \"%s\".", entry.name)
                    or option.WhyUnused and option.WhyUnused(db.reminders.options) or nil
            end)
        end
    end
    EndCard(card)
end

--------------------------------------------------------------------------------
-- The tab General
--------------------------------------------------------------------------------

-- True if a spell of the player's class has its bar on
local function HasBar(db)
    for _, entry in ipairs(ns.classSpells) do
        if db.spells[entry.key].enabled then
            return true
        end
    end
    return false
end

local function BuildGeneral(tab)
    local bars = Card(tab, "Bars")
    Check(bars, {
        name = "Enabled", path = "enabled", tip = "Switches the whole AddOn on or off, like /fst on and /fst off.",
        why = function() return nil end
    })
    NumberRow(bars, { name = "Width", path = "width", tip = "The width of a bar in pixels." })
    NumberRow(bars, { name = "Height", path = "height", tip = "The height of a bar in pixels. A low bar has no texts." })
    Check(bars, { name = "ShowIcon", path = "showIcon", tip = "The spell's icon at the left end of its bar." })
    NumberRow(bars, { name = "WarnUnder", path = "warnUnder", tip = "A bar with less time left than this shows in the "
        .. "warning color, on every class: 1 to 30 seconds, 0 for never." })
    ColorRow(bars, {
        name = "WarnColor", path = "warnColor", opacityPath = "warnOpacity",
        tip = "The color of a bar that is about to end, and its opacity: at 0% only its texts and icon are left.",
        why = function(db)
            return WhyOff(db) or db.warnUnder == 0 and "Not used while \"Warning color under\" is 0." or nil
        end
    })
    EndCard(bars)

    local position = Card(tab, "Position")
    local line = RowLabel(position, "Open Edit Mode (Esc -> Edit Mode) and drag the highlighted bars.",
        position.y - LINE_ROW / 2)
    AddControl({ Show = function() end, Enable = function(on) line:SetFontObject(on and FONT or FONT_OFF) end })
    position.y = position.y - LINE_ROW
    RowButton(position, 16, {
        name = "ResetPosition", label = "Reset position", width = 130,
        OnClick = function()
            Ask("Move the bars back to their first place?", ns.ResetPosition)
        end,
        tip = "Moves the bars back to their first place, below the middle of the screen, after you confirm it. The "
            .. "Unsealed Wrath text and the reminders go with them while they move with the bars. The place is one for "
            .. "all characters."
    })
    RowButton(position, 156, {
        name = "Test", label = "Test", width = 130, OnClick = ns.StartTest,
        tip = "Shows sample bars of your class's spells and a sample line of each kind of reminder, like /fst test.",
        why = function(db)
            return ns.GetUntrackedClassLine()
                or not ns.settings:IsUsedShown() and "Only for the settings your character uses now."
                or WhyOff(db) or not HasBar(db) and not ns.AreRemindersOn(db)
                    and "Every bar and reminder of your class is switched off." or nil
        end
    })
    position.y = position.y - VALUE_ROW
    EndCard(position)
    BuildReminders(tab)
end

--------------------------------------------------------------------------------
-- The Unsealed Wrath card
--------------------------------------------------------------------------------

-- The text of a sample with this many swings left; target: how many stacks the helper collects
local function SampleSwing(target, swings, secondsLeft)
    local stacks = math_max(0, target - swings)
    local text, _, timeLeft = ns.DescribeSealStep({ action = "stack", stacks = stacks, target = target, swings = swings,
        secondsLeft = stacks > 0 and secondsLeft or nil })
    return text .. timeLeft
end

-- What the samples of the three kinds of text say, and the seal of their icon
local SAMPLES = {
    cast = { Text = function() return "Cast Seal of Command" end, seal = "command" },
    swing = { Text = function(target) return SampleSwing(target, 2, 12) end, seal = "righteousness" },
    last = { Text = function(target) return SampleSwing(target, 1, 9) end, seal = "righteousness" }
}

-- Why the player's character cannot use the helper; for other characters' settings nobody knows
local function GetProblem()
    return ns.settings:IsUsedShown() and ns.GetSealHelperProblem() or nil
end

-- Why the card's switch is greyed, nil where the card does something
local function WhyCardOff(db)
    return WhyOff(db) or GetProblem()
end

-- Why the card's settings are greyed, nil while the helper is on
local function WhyHelperOff(db)
    return WhyCardOff(db) or not db.unsealedWrath and "Needs \"Enable Unsealed Wrath swing timer\"." or nil
end

local HELPER = {
    path = "wrathHelper.", names = "", Why = WhyHelperOff,
    Get = function(db) return db.wrathHelper end,
    Sample = function(db, kind)
        local seal = ns.CYCLE_SEALS[SAMPLES[kind].seal]
        return SAMPLES[kind].Text(ns.SwitchAt(db.wrathHelper)), db.wrathHelper.showIcon
            and { texture = ns.GetSpellIcon(seal.spellIDs[1], seal), isCast = kind == "cast",
                size = ns.SealIconSize(db.height, db.wrathHelper[kind].size) } or nil
    end,
    sizeTip = "The seal's icon is never smaller than the text.",
    conditions = {
        always = "The text shows all the time, in and out of combat. The conditions below are not used then.",
        inCombat = "The text shows while you are in combat.",
        afterCombat = "The text stays for some seconds after combat ends, so it does not come and go while you move from "
            .. "one enemy to the next.",
        afterCombatSeconds = "How long the text stays after combat ends: 5 to 120 seconds.",
        stacksLeft = "After a fight, while Echo stacks are left: the next step for them and how long they still last, "
            .. "until they run out.",
        inGroup = "The text shows while you are in a party or raid, also out of combat. A battleground's team does not "
            .. "count.",
        inGroupSeconds = "A group counts only after you have been in it this long, so a layer swap or another group of a "
            .. "few seconds does not switch the text on. 0: at once.",
        inDungeon = "The text shows inside a dungeon or raid, also between pulls.",
        inBattleground = "The text shows inside a battleground, also out of combat.",
        enemyTargeted = "The text shows while your target is a living enemy you can attack, also out of combat.",
        hideMounted = "Out of combat the text is hidden while you are mounted.",
        hideResting = "Out of combat the text is hidden while you rest in a city or an inn."
    },
    noCondition = "No condition is checked: the text never shows."
}

-- Why a setting of the fixed mode is greyed; used: what the dynamic mode does in its place
local function WhyFixedOff(db, used)
    return WhyHelperOff(db) or db.wrathHelper.dynamic
        and "Not used while \"Enable dynamic seal switching\" is checked: " .. used or nil
end

-- Why "Prefer Seal of Wisdom when out of mana" is greyed; for other characters' settings nobody knows
local function WhyWisdomOff(db)
    return WhyHelperOff(db) or ns.settings:IsUsedShown() and ns.GetSealOfWisdomProblem() or nil
end

-- Why its two limits are
local function WhyManaOff(db)
    return WhyWisdomOff(db)
        or not db.wrathHelper.wisdom and "Needs \"Prefer Seal of Wisdom when out of mana\"." or nil
end

-- What a limit is in the player's own mana
local function ManaNote(isBack)
    return function()
        return ns.settings:IsUsedShown() and ns.DescribeManaLimit(isBack) or nil
    end
end

local function BuildSealHelper(tab)
    local card = Card(tab, "Unsealed Wrath")
    PurposeLine(card, "Your next step in the seal cycle, above the place of the seal bar.", GetProblem)
    Check(card, {
        name = "UnsealedWrath", path = "unsealedWrath", why = WhyCardOff,
        tip = "In a fight: which seal to cast, and when to keep hitting. It uses only seals you have learned. Which two is "
            .. "up to \"Enable dynamic seal switching\" below."
    })
    Check(card, {
        name = "Dynamic", path = "wrathHelper.dynamic", why = WhyHelperOff,
        tip = "Checked: of Seal of Righteousness and Seal of Command you stack the one that did more damage with your "
            .. "weapon, always to 3 stacks, and release with the other. The seal meter compares them in the fights you "
            .. "fight alone, so \"Seal meter\" has to be checked. Until it has seen enough hits of both, your weapon's speed "
            .. "chooses. The chat tells you when the choice changes.\n\nUnchecked: your weapon's speed always chooses, and "
            .. "the two settings below count."
    })
    DropdownRow(card, {
        name = "SwitchAt", path = "wrathHelper.switchAt",
        why = function(db)
            return WhyFixedOff(db, "it always collects 3 stacks.")
        end,
        tip = "How many Echo stacks to collect before the text tells you to cast the other seal, with every weapon."
    })
    DropdownRow(card, {
        name = "WrongSeal", path = "wrathHelper.wrongSeal",
        tip = "When you have Echo stacks and another seal than the one you stack is up. Release: the text says \"Hit to "
            .. "release\", and your next hit uses the stacks. Cast the stacking seal again: the text sends you back to "
            .. "stacking; the stacks are kept only if the cast comes before your next hit.",
        why = function(db)
            return WhyFixedOff(db, "with another seal up, your next hit releases from 1 stack on.")
                or db.wrathHelper.switchAt == 1
                and "Not used with \"Switch seals at\" on 1 stack: every landed hit is a release there." or nil
        end,
        Get = function() return ns.WrongSealChoice(Shown().wrathHelper) end,
        Choices = function() return ns.WrongSealChoices(Shown().wrathHelper.switchAt) end
    })
    Check(card, {
        name = "Wisdom", path = "wrathHelper.wisdom", why = WhyWisdomOff,
        tip = "In a fight, while your mana is low: where the text would name the next damage seal it says \"Cast Seal of "
            .. "Wisdom\", and while that is up \"Keep hitting for mana\". A seal you have already cast is finished first, "
            .. "and stacks that are left are released. Without enough mana for Seal of Wisdom the text goes on as usual."
    })
    NumberRow(card, {
        name = "WisdomUnder", path = "wrathHelper.wisdomUnder", why = WhyManaOff, GetNote = ManaNote(false), indent = 20,
        tip = "Your mana is low below this part of your maximum. It counts a little earlier where your mana would not be "
            .. "enough for one more damage seal and Seal of Wisdom after it."
    })
    NumberRow(card, {
        name = "WisdomBack", path = "wrathHelper.wisdomBack", why = WhyManaOff, GetNote = ManaNote(true), indent = 20,
        tip = "Once your mana was low, the text names damage seals again from this part of your maximum on. It is always "
            .. "above \"Below this much mana\", so the text does not jump back and forth.",
        Get = function() return ns.ManaBack(Shown().wrathHelper) end
    })
    BuildConditions(card, HELPER)
    Check(card, {
        name = "SealIcon", path = "wrathHelper.showIcon", why = WhyHelperOff,
        tip = "The icon of the seal at the left of the text. Its edge is green when it is time to cast."
    })
    Check(card, {
        name = "WithBar", path = "wrathHelper.withBar", why = WhyHelperOff,
        tip = "The text stands above the seal bar and moves with it in Edit Mode. Switched off, it has a place and a "
            .. "highlight of its own there."
    })
    RowButton(card, 16, {
        name = "ResetTextPosition", label = "Reset position", width = 130,
        OnClick = function()
            Ask("Move the Unsealed Wrath text back above the seal bar?", ns.ResetSealHelperPosition)
        end,
        why = function(db)
            return WhyHelperOff(db)
                or db.wrathHelper.withBar and "Not used while \"Move with the seal bar\" is checked." or nil
        end,
        tip = "Moves the text back above the seal bar, after you confirm it. For a text that does not move with the bar. "
            .. "The place is one for all characters."
    })
    card.y = card.y - VALUE_ROW
    Check(card, {
        name = "SealMeter", path = "wrathHelper.meter", why = WhyHelperOff,
        tip = "Records each fight on this character: your swings with each seal, the copies they released, and after the "
            .. "fight the game's damage total of each spell. /fst seals prints what each seal does with your weapon. "
            .. "Dynamic seal switching needs it."
    })
    for _, kind in ipairs(ns.TEXT_KINDS) do
        BuildTextGroup(card, HELPER, kind.key, kind.name)
    end
    RowButton(card, 16, {
        name = "ResetUnsealedWrath", label = "Reset to default", width = 150, why = WhyCardOff,
        OnClick = function()
            ns.settings:AskReset(ns.SEAL_HELPER_PART)
        end,
        tip = "Resets the settings of this card only, after you confirm it."
    })
    card.y = card.y - VALUE_ROW
    EndCard(card)
end

--------------------------------------------------------------------------------
-- The classes' tabs
--------------------------------------------------------------------------------

-- What the Shaman's four totem bars share, under their cards
local function BuildTotems(tab)
    local card = Card(tab, "Totems")
    Check(card, {
        name = "ShortTotems", path = "shortTotems",
        tip = "Only Searing, Magma, Earthbind, Stoneclaw, Mana Tide and Grounding Totem have a bar. Switched off, every "
            .. "totem has one, also those that stand for 5 minutes.",
        why = function(db)
            if WhyOff(db) then
                return WhyOff(db)
            end
            for _, entry in ipairs(ns.SPELLS) do
                if entry.track == "totem" and db.spells[entry.key].enabled then
                    return nil
                end
            end
            return "Needs the bar of a totem."
        end
    })
    EndCard(card)
end

-- The card between a class's bars and its reminders, for what several of its bars share
local BAR_CARDS = { SHAMAN = BuildTotems }
-- The card under a class's bars and reminders
local CLASS_CARDS = { PALADIN = BuildSealHelper }

-- A class: a card per spell of Spells.lua, what they share, its reminders, then the class's own card
local function BuildClass(tab, class)
    for _, entry in ipairs(ns.SpellsOfClass(ns.SPELLS, class)) do
        local path = "spells." .. entry.key
        local card = Card(tab, entry.name)
        -- right of the checkbox, so a character that knows the spell sees no empty row
        UnlearnedLine(card, UNLEARNED_X, card.y - CHECK_ROW / 2, function()
            return ns.GetUnlearnedLine(entry)
        end)
        Check(card, { name = entry.key, path = path .. ".enabled", tip = entry.note })
        ColorRow(card, {
            name = entry.key .. "Color", path = path .. ".color", opacityPath = path .. ".opacity",
            tip = "The color of the bar and its opacity: at 0% only its texts and icon are left.",
            why = function(db)
                return WhyOff(db) or not db.spells[entry.key].enabled
                    and string_format("Needs \"%s\".", ns.settings:GetEntry(path .. ".enabled").label) or nil
            end
        })
        EndCard(card)
    end
    if BAR_CARDS[class] then
        BAR_CARDS[class](tab)
    end
    BuildClassReminders(tab, class)
    if CLASS_CARDS[class] then
        CLASS_CARDS[class](tab)
    end
end

-- The tabs: General, then every class of Spells.lua in its order, then those that have only reminders
local function ListTabs()
    local list = { { name = "General", build = BuildGeneral } }
    for _, class in ipairs(ns.TrackedClasses(ns.SPELLS, ns.REMINDERS)) do
        list[#list + 1] = {
            name = ns.ClassLabel(class),
            build = function(tab) BuildClass(tab, class) end
        }
    end
    return list
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

-- Put the shown settings into every control and grey those that do not count now
local function Refresh()
    if refreshing then
        return
    end
    local db = Shown()
    refreshing = true
    for _, control in ipairs(controls) do
        control.Show()
        control.Enable((control.why or WhyOff)(db) == nil)
    end
    refreshing = false
end

-- Once more a frame after the page or a tab shows: a box filled before it has its size may show nothing
local function RefreshLater()
    Refresh()
    C_Timer.After(0, Refresh)
end

-- A spell learned or lost while the page is open, read again once the client's answer has settled
local function OnSpellsChanged()
    if page:IsVisible() then
        Refresh()
        C_Timer.After(ns.SPELLS_AGAIN, Refresh)
    end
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
    end

    local scroll, content = ns.settings:CreateBody(page, NAME .. "Scroll" .. index, CONTENT_TOP)
    local tab = { button = button, scroll = scroll, content = content, y = -12 }
    tabs[index] = tab
    def.build(tab)
    -- up to the last card: the gap under it would bring a scroll bar that is not needed
    content:SetHeight(math_ceil(-tab.y - CARD_GAP))
end

-- Fill the page; called at login, when the saved settings are loaded and the player's class is known
function ns.BuildSettingsPanel()
    if not page or #tabs > 0 then
        return
    end
    -- the controls get their values while they are made, which must not change settings
    refreshing = true
    local header = ns.settings:BuildHeader(page, NAME)
    local list = ListTabs()
    for index, def in ipairs(list) do
        CreateTab(header, index, def)
    end
    if PanelTemplates_SetNumTabs then
        PanelTemplates_SetNumTabs(page, #list)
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

    page = CreateFrame("Frame", "ForeverSpellTimersSettingsPanel")
    -- read by the tabs' template (PanelTabButtonMixin:OnShow)
    page.minTabWidth = MIN_TAB_WIDTH

    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    page.OnRefresh = Refresh
    page.OnDefault = function() ns.settings:OnGameDefaults() end
    page:SetScript("OnShow", RefreshLater)
    page:RegisterEvent("SPELLS_CHANGED")
    page:SetScript("OnEvent", OnSpellsChanged)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, category)

    ns.RefreshSettingsPanel = Refresh
end

RegisterSettingsPanel()
