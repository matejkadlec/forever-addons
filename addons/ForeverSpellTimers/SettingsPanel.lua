local _, ns = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spell Timers. Built like Forever Marketplace's
-- page (FRV-834): a header with the title, the version and Defaults, the tab General and one per class of Spells.lua,
-- and on each tab titled cards whose settings explain themselves in their tooltips. A class's tab can be set on every
-- character, but the Unsealed Wrath card is greyed where the talent is missing.

local CreateFrame = CreateFrame
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local string_format = string.format

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Spell Timers"
local CHILD_DESCRIPTION = "Countdown bars for your class's timed spells (Paladin seals, Summon Hawk)"
local NAME = "ForeverSpellTimersSettings"

-- The page's geometry: the canvas is about 665 x 600 px (Blizzard_SettingsPanel.xml)
local CONTENT_WIDTH = 649  -- a tab's content: the canvas less the scroll bar, until the scroll frame has its size
local TABS_TOP = -58       -- where the tabs' buttons start
local CONTENT_TOP = -92    -- where the tabs' scroll frames start
local HEADER_LINE = 18     -- how much lower both are under one more line in the header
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
-- HEADER_LINE on a class without tracked spells, whose header has one more line
local headerExtra = 0
-- Per tab: { button, scroll, content, y }; the tab shown, for the session
local tabs = {}
local currentTab = 1
-- Every control: { Show(), Enable(on), needs(db): whether it counts now (nil: while the AddOn is on) }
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
-- Tooltips
--------------------------------------------------------------------------------

-- A setting's tooltip on one of its controls, also while that is greyed (hooked: some templates have scripts of
-- their own); why(db): the reason it is greyed for, a grey line under the text, nil while it counts
local function AddTip(frame, title, text, why)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        local reason = why and why(ns.GetDB())
        if reason then
            GameTooltip:AddLine(reason, 0.5, 0.5, 0.5, true)
        end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    if frame.SetMotionScriptsWhileDisabled then
        frame:SetMotionScriptsWhileDisabled(true)
    end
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

-- Whether a setting counts now, for its control: def.needs(db), or no reason of def.why(db) to grey it
local function NeedsOf(def)
    return def.needs or def.why and function(db) return def.why(db) == nil end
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
    AddTip(hover, def.label, def.tip, def.why)
    return label, middle
end

-- A checkbox. def: name (its frame's), label, tip, Get(), Set(value), needs or why, indent
local function Check(card, def)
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
    AddTip(checkbox, def.label, def.tip, def.why)
    AddControl({
        needs = NeedsOf(def),
        Show = function()
            checkbox:SetChecked(def.Get())
        end,
        Enable = function(on)
            checkbox:SetEnabled(on)
            checkbox.Text:SetFontObject(on and FONT or FONT_OFF)
        end
    })
end

-- A box to type a number into; Set gets what was typed and keeps it in the setting's range
local function NumberBox(card, def)
    local box = CreateFrame("EditBox", NAME .. def.name .. "Input", card.box, "InputBoxTemplate")
    box:SetSize(38, 24)
    box:SetFontObject(FONT)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetJustifyH("CENTER")
    AddTip(box, def.label, def.tip, def.why)

    -- the cursor back at the start keeps the text from being scrolled out of sight when it is set while the page is
    -- being shown (the same fix as Blizzard's auction house quantity box)
    local function ShowNumber()
        box:SetText(tostring(def.Get()))
        box:SetCursorPosition(0)
    end
    -- a typed number applies with Enter or a click elsewhere, Esc brings the saved one back
    local restore = false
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
            def.Set(value)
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
-- def: name, label, tip, limit (min, max), Get(), Set(value), needs or why, indent
local function NumberRow(card, def)
    local label, middle = ValueLabel(card, def)
    local slider = CreateFrame("Frame", NAME .. def.name .. "Slider", card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    if slider.Slider then
        AddTip(slider.Slider, def.label, def.tip, def.why)
    end
    local box = NumberBox(card, def)
    box:SetPoint("LEFT", slider, "RIGHT", 14, 0)

    if slider.Init then
        slider:Init(def.Get(), def.limit.min, def.limit.max, def.limit.max - def.limit.min)
        slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
            value = math_floor(value + 0.5)
            if not refreshing and value ~= def.Get() then
                def.Set(value)
            end
        end, slider)
    end
    AddControl({
        needs = NeedsOf(def),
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
            slider:SetAlpha(on and 1 or 0.45)
            box:SetAlpha(on and 1 or 0.45)
        end
    })
end

-- A choice. def: name, label, tip, Choices() (a list of { value, name }), Name() (of the saved one), Get(),
-- Set(value), needs or why; returns the dropdown
local function DropdownRow(card, def)
    local label, middle = ValueLabel(card, def)
    local dropdown = CreateFrame("DropdownButton", NAME .. def.name, card.box, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    dropdown:SetWidth(SLIDER_WIDTH)
    dropdown:SetupMenu(function(_, root)
        for _, choice in ipairs(def.Choices()) do
            root:CreateRadio(choice.name, function(value)
                return def.Get() == value
            end, def.Set, choice.value)
        end
        root:SetScrollMode(MENU_HEIGHT)
    end)
    AddTip(dropdown, def.label, def.tip, def.why)
    AddControl({
        needs = NeedsOf(def),
        Show = function()
            dropdown:OverrideText(def.Name())
        end,
        Enable = function(on)
            dropdown:SetEnabled(on)
            label:SetFontObject(on and FONT or FONT_OFF)
        end
    })
    return dropdown
end

-- Open Blizzard's color picker on a color; every change shows at once, Cancel brings the old one back
local function OpenColorPicker(color, Set)
    if not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then
        return
    end
    local previous = { r = color.r, g = color.g, b = color.b }
    ColorPickerFrame:SetupColorPickerAndShow({
        r = color.r,
        g = color.g,
        b = color.b,
        hasOpacity = false,
        swatchFunc = function()
            local r, g, b = ColorPickerFrame:GetColorRGB()
            Set({ r = r, g = g, b = b })
        end,
        cancelFunc = function()
            Set(previous)
        end
    })
end

-- A square that shows a color; its edge is gold while it is the chosen one
local function Swatch(card, x, middle)
    local swatch = CreateFrame("Button", nil, card.box)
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
-- color picker. def: label, tip, Get(), Set(color), needs
local function ColorRow(card, def)
    local label, middle = ValueLabel(card, def)
    local swatches = {}
    local presets = def.presets or {}
    for index, preset in ipairs(presets) do
        local swatch = Swatch(card, VALUE_X + (index - 1) * (SWATCH + SWATCH_GAP), middle)
        swatch:SetScript("OnClick", function()
            def.Set(preset)
        end)
        AddTip(swatch, preset.name, def.tip)
        swatches[index] = swatch
    end
    local custom = Swatch(card, VALUE_X + #presets * (SWATCH + SWATCH_GAP) + (#presets > 0 and 10 or 0), middle)
    custom:SetScript("OnClick", function()
        OpenColorPicker(def.Get(), def.Set)
    end)
    AddTip(custom, "Any color", "Opens the color picker. " .. def.tip)
    local customLabel = card.box:CreateFontString(nil, "ARTWORK", FONT)
    customLabel:SetPoint("LEFT", custom, "RIGHT", 6, 0)
    customLabel:SetText(#presets > 0 and "Custom" or "Change")
    AddControl({
        needs = def.needs,
        Show = function()
            local color, isPreset = def.Get(), false
            for index, preset in ipairs(presets) do
                local isChosen = IsSameColor(preset, color)
                isPreset = isPreset or isChosen
                swatches[index].ShowColor(preset, isChosen)
            end
            custom.ShowColor(color, #presets > 0 and not isPreset)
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

-- A button at x of the current row. def: name, label, tip, width, OnClick, needs, why (a grey line of its tooltip)
local function RowButton(card, x, def)
    local button = CreateFrame("Button", NAME .. def.name, card.box, "UIPanelButtonTemplate")
    button:SetSize(def.width, 24)
    button:SetPoint("LEFT", card.box, "TOPLEFT", x, card.y - VALUE_ROW / 2)
    button:SetText(def.label)
    button:SetScript("OnClick", function()
        def.OnClick()
    end)
    AddTip(button, def.label, def.tip, def.why)
    AddControl({
        needs = def.needs,
        Show = function() end,
        Enable = function(on)
            button:SetEnabled(on)
        end
    })
end

-- Ask before something goes back to its default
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
        name = "Enabled", label = "Enable the spell timers",
        tip = "Switches the whole AddOn on or off, like /fst on and /fst off.",
        Get = function() return ns.GetDB().enabled end, Set = ns.SetAddonEnabled,
        needs = function() return true end
    })
    for _, size in ipairs({ { "width", "Width", "The width of a bar in pixels." },
        { "height", "Height", "The height of a bar in pixels. A low bar has no texts." } }) do
        local key = size[1]
        NumberRow(bars, {
            name = size[2], label = size[2], tip = size[3], limit = ns.LIMITS[key],
            Get = function() return ns.GetDB()[key] end,
            Set = function(value) ns.SetNumber(key, value) end
        })
    end
    Check(bars, {
        name = "ShowIcon", label = "Show the spell's icon", tip = "The spell's icon at the left end of its bar.",
        Get = function() return ns.GetDB().showIcon end, Set = ns.SetShowIcon
    })
    EndCard(bars)

    local position = Card(tab, "Position")
    local line = RowLabel(position, "Open Edit Mode (Esc -> Edit Mode) and drag the highlighted bars.",
        position.y - LINE_ROW / 2)
    AddControl({ Show = function() end, Enable = function(on) line:SetFontObject(on and FONT or FONT_OFF) end })
    position.y = position.y - LINE_ROW
    RowButton(position, 16, {
        name = "ResetPosition", label = "Reset Position", width = 130,
        OnClick = function()
            Ask("Move the bars back to their first place?", ns.ResetPosition)
        end,
        tip = "Moves the bars back to their first place, below the middle of the screen, after you confirm it. The "
            .. "Unsealed Wrath text goes with them while it moves with the seal bar."
    })
    RowButton(position, 156, {
        name = "Test", label = "Test Bars", width = 130, OnClick = ns.StartTest,
        tip = "Shows sample bars of your class's spells, like /fst test.",
        needs = function(db) return db.enabled and HasBar(db) end,
        why = function() return ns.GetUntrackedClassLine() end
    })
    position.y = position.y - VALUE_ROW
    EndCard(position)
end

--------------------------------------------------------------------------------
-- The Unsealed Wrath card
--------------------------------------------------------------------------------

-- The text of a sample with this many swings left; target: the number of "Switch seals at"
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

-- True where the card does something
local function IsCardUsable(db)
    return db.enabled and ns.GetSealHelperProblem() == nil
end

local function IsHelperOn(db)
    return IsCardUsable(db) and db.unsealedWrath
end

-- Why the card's settings are greyed, nil while the helper is on
local function WhyHelperOff(db)
    if not db.enabled then
        return "The spell timers are switched off."
    end
    return ns.GetSealHelperProblem() or not db.unsealedWrath and "Needs \"Enable Unsealed Wrath swing timer\"." or nil
end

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
local function GroupTitle(card, title)
    Line(card)
    local header = RowLabel(card, title, card.y - LINE_ROW / 2, FONT_TITLE)
    card.y = card.y - LINE_ROW
    AddControl({
        needs = IsHelperOn, Show = function() end,
        Enable = function(on)
            header:SetFontObject(on and FONT_TITLE or FONT_OFF)
        end
    })
end

-- A row that shows a text as it looks in play; a click plays its effect again
local function SampleRow(card, kind)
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
        local db = ns.GetDB()
        local style = db.wrathHelper[kind]
        local size = db.wrathHelper.showIcon and ns.SealIconSize(db.height, style.size) or 0
        local sample = SAMPLES[kind].Text(db.wrathHelper.switchAt)
        local look = string_format("%s %s %d %.3f %.3f %.3f %s %s %d %s %d", sample, style.font, style.size, style.color.r,
            style.color.g, style.color.b, style.effect, style.repeatMode, style.repeatCount, style.speed, size)
        if look ~= shown then
            shown = look
            local seal = ns.CYCLE_SEALS[SAMPLES[kind].seal]
            text:Show(sample, style, size > 0
                and { texture = ns.GetSpellIcon(seal.spellIDs[1], seal), size = size, isCast = kind == "cast" } or nil)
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
    AddTip(frame, "Sample", "How the text looks in a fight. Click it to play its effect again.")
    AddControl({
        needs = IsHelperOn, Show = Show,
        Enable = function(on)
            frame:SetAlpha(on and 1 or 0.35)
        end
    })
end

-- The name of a value in a list of SealTexts.lua's choices
local function ChoiceName(list, value)
    for _, choice in ipairs(list) do
        if choice.value == value then
            return choice.name
        end
    end
end

-- The settings of one kind of text
local function BuildTextGroup(card, kind, title)
    GroupTitle(card, title)
    SampleRow(card, kind)

    local function Style()
        return ns.GetDB().wrathHelper[kind]
    end
    local function HasEffect(db)
        return IsHelperOn(db) and Style().effect ~= "none"
    end
    -- the row of one setting of this text; more: what the row needs besides
    local function Option(key, label, tip, more)
        local def = {
            name = kind .. key, label = label, tip = tip, needs = IsHelperOn,
            Get = function() return Style()[key] end,
            Set = function(value) ns.SetTextOption(kind, key, value) end
        }
        for field, value in pairs(more) do
            def[field] = value
        end
        return def
    end
    -- the choices of a list of SealTexts.lua
    local function Choices(key, list, needs)
        return {
            needs = needs,
            Choices = function() return list end,
            Name = function() return ChoiceName(list, Style()[key]) end
        }
    end

    DropdownRow(card, Option("font", "Font family", "The text's font. With LibSharedMedia the fonts of your other "
        .. "AddOns are in the list too.", {
        Choices = function()
            local list = {}
            for index, font in ipairs(ns.FontChoices()) do
                list[index] = { value = font.path, name = font.name }
            end
            return list
        end,
        Name = function() return ns.FontName(Style().font) end
    }))
    NumberRow(card, Option("size", "Font size", "The height of the text in pixels. The seal's icon is never "
        .. "smaller than the text.", { limit = ns.TEXT_SIZE }))
    ColorRow(card, Option("color", "Text color", "The color of the text.", { presets = ns.TEXT_COLORS }))
    DropdownRow(card, Option("effect", "Effect", "How the text moves when it comes up.",
        Choices("effect", ns.TEXT_EFFECTS)))
    local dropdown = DropdownRow(card, Option("repeatMode", "Repeat", "How often the effect plays for each new text: "
        .. "on and on, once, or as often as you set (1 to 99).", Choices("repeatMode", ns.TEXT_REPEATS, HasEffect)))
    local box = NumberBox(card, Option("repeatCount", "Custom", "How often the effect plays: 1 to 99.", {}))
    box:SetPoint("LEFT", dropdown, "RIGHT", 14, 0)
    AddControl({
        needs = HasEffect,
        Show = function()
            box:SetShown(Style().repeatMode == "custom")
            box.Refill()
        end,
        Enable = function(on)
            box:SetEnabled(on)
            box:SetAlpha(on and 1 or 0.45)
        end
    })
    DropdownRow(card, Option("speed", "Speed", "How fast the effect plays.",
        Choices("speed", ns.TEXT_SPEEDS, HasEffect)))
end

-- "Enable conditions": when the text shows (Conditions.lua, FRV-875)
local function BuildConditions(card)
    local function Settings()
        return ns.GetDB().wrathHelper.conditions
    end
    local function WhyNotUsed(db)
        return WhyHelperOff(db) or Settings().always and "Not used while \"Always\" is checked." or nil
    end
    local function WhyNoAfterCombat(db)
        return WhyNotUsed(db) or not Settings().inCombat and "Needs \"In combat\"." or nil
    end
    -- the row of one condition; name: its control's
    local function Condition(key, name, tip, why, indent)
        return {
            name = name, label = ns.CONDITION_NAMES[key], tip = tip, why = why, indent = indent,
            Get = function() return Settings()[key] end,
            Set = function(value) ns.SetSealCondition(key, value) end
        }
    end
    GroupTitle(card, "Enable conditions")
    Check(card, Condition("always", "Always",
        "The text shows all the time, in and out of combat. The conditions below are not used then.", WhyHelperOff))
    Check(card, Condition("inCombat", "InCombat", "The text shows while you are in combat.", WhyNotUsed))
    Check(card, Condition("afterCombat", "AfterCombat", "The text stays for some seconds after combat ends, so it does "
        .. "not come and go while you move from one enemy to the next.", WhyNoAfterCombat, INDENT))
    NumberRow(card, {
        name = "AfterCombatSeconds", label = "Seconds after combat", limit = ns.AFTER_COMBAT, indent = 2 * INDENT,
        tip = "How long the text stays after combat ends: 5 to 120 seconds.",
        why = function(db)
            return WhyNotUsed(db) or (WhyNoAfterCombat(db) or not Settings().afterCombat)
                and "Needs \"Keep showing after combat\"." or nil
        end,
        Get = function() return Settings().afterCombatSeconds end,
        Set = function(value) ns.SetSealCondition("afterCombatSeconds", value) end
    })
    Check(card, Condition("stacksLeft", "StacksLeft", "After a fight, while Echo stacks are left: the next step for them "
        .. "and how long they still last, until they run out.", WhyNotUsed))
    Check(card, Condition("inDungeon", "InDungeon", "The text shows inside a dungeon or raid, also between pulls.",
        WhyNotUsed))
    Check(card, Condition("inBattleground", "InBattleground",
        "The text shows inside a battleground, also out of combat.", WhyNotUsed))
    local note = RowLabel(card, "", card.y - LINE_ROW / 2, FONT_OFF)
    card.y = card.y - LINE_ROW
    AddControl({
        Show = function()
            note:SetText(ns.HasCondition(Settings()) and "" or "No condition is checked: the text never shows.")
        end,
        Enable = function() end
    })
    -- the card's other settings go on below
    Line(card)
end

local function BuildSealHelper(tab)
    local card = Card(tab, "Unsealed Wrath")
    -- what the card is for, or why it does nothing here
    local line = RowLabel(card, "", card.y - LINE_ROW / 2, "GameFontHighlight")
    card.y = card.y - LINE_ROW - 2
    AddControl({
        Show = function()
            local problem = ns.GetSealHelperProblem()
            line:SetText(problem or "Your next step in the seal cycle, above the place of the seal bar.")
            line:SetTextColor(1, problem and 0.5 or 1, problem and 0.25 or 1)
        end,
        Enable = function() end
    })
    Check(card, {
        name = "UnsealedWrath", label = "Enable Unsealed Wrath swing timer",
        tip = "In a fight: which seal to cast, and when to keep hitting. The two seals follow your "
            .. "weapon's speed and the seals you have learned.",
        needs = IsCardUsable, Get = function() return ns.GetDB().unsealedWrath end, Set = ns.SetUnsealedWrath
    })
    DropdownRow(card, {
        name = "SwitchAt", label = "Switch seals at",
        tip = "How many Echo stacks to collect before the text tells you to cast the other seal, with every weapon.",
        needs = IsHelperOn, Get = function() return ns.GetDB().wrathHelper.switchAt end, Set = ns.SetSwitchAt,
        Choices = function() return ns.SWITCH_STACKS end,
        Name = function() return ChoiceName(ns.SWITCH_STACKS, ns.GetDB().wrathHelper.switchAt) end
    })
    DropdownRow(card, {
        name = "WrongSeal", label = "With the wrong seal up",
        tip = "When you have Echo stacks and another seal than the one you stack is up. Release: the text says \"Hit to "
            .. "release\", and your next hit uses the stacks. Cast the stacking seal again: the text sends you back to "
            .. "stacking; the stacks are kept only if the cast comes before your next hit.",
        why = function(db)
            return WhyHelperOff(db) or db.wrathHelper.switchAt == 1
                and "Not used with \"Switch seals at\" on 1 stack: every landed hit is a release there." or nil
        end,
        Get = function() return ns.WrongSealChoice(ns.GetDB().wrathHelper) end, Set = ns.SetWrongSeal,
        Choices = function() return ns.WrongSealChoices(ns.GetDB().wrathHelper.switchAt) end,
        Name = function() return ChoiceName(ns.WRONG_SEAL, ns.WrongSealChoice(ns.GetDB().wrathHelper)) end
    })
    BuildConditions(card)
    Check(card, {
        name = "SealIcon", label = "Enable seal icon",
        tip = "The icon of the seal at the left of the text. Its edge is green when it is time to cast.",
        needs = IsHelperOn, Get = function() return ns.GetDB().wrathHelper.showIcon end, Set = ns.SetSealIcon
    })
    Check(card, {
        name = "WithBar", label = "Move with the seal bar",
        tip = "The text stands above the seal bar and moves with it in Edit Mode. Switched off, it has a place and a "
            .. "highlight of its own there.",
        needs = IsHelperOn, Get = function() return ns.GetDB().wrathHelper.withBar end, Set = ns.SetWithBar
    })
    RowButton(card, 16, {
        name = "ResetTextPosition", label = "Reset Position", width = 130,
        OnClick = function()
            Ask("Move the Unsealed Wrath text back above the seal bar?", ns.ResetSealHelperPosition)
        end,
        needs = function(db) return IsHelperOn(db) and not db.wrathHelper.withBar end,
        tip = "Moves the text back above the seal bar, after you confirm it. For a text that does not move with the bar."
    })
    card.y = card.y - VALUE_ROW
    Check(card, {
        name = "SealMeter", label = "Seal meter",
        tip = "Records each fight on this character: your swings with each seal, the copies they released, and after the "
            .. "fight the game's damage total of each spell. /fst seals prints what each seal does with your weapon.",
        needs = IsHelperOn, Get = function() return ns.GetDB().wrathHelper.meter end, Set = ns.SetSealMeter
    })
    for _, kind in ipairs(ns.TEXT_KINDS) do
        BuildTextGroup(card, kind.key, kind.name)
    end
    RowButton(card, 16, {
        name = "ResetUnsealedWrath", label = "Reset to default", width = 150, needs = IsCardUsable,
        OnClick = function()
            Ask("Reset every Unsealed Wrath setting to its default?", ns.ResetSealHelper)
        end,
        tip = "Resets the settings of this card only, after you confirm it."
    })
    card.y = card.y - VALUE_ROW
    EndCard(card)
end

--------------------------------------------------------------------------------
-- The classes' tabs
--------------------------------------------------------------------------------

-- The card under a class's bars
local CLASS_CARDS = { PALADIN = BuildSealHelper }

-- A class: a card per spell of Spells.lua, then the class's own card
local function BuildClass(tab, class)
    for _, entry in ipairs(ns.SpellsOfClass(ns.SPELLS, class)) do
        local key = entry.key
        local card = Card(tab, entry.name)
        -- right of the checkbox, so a character that knows the spell sees no empty row
        local unlearned = RowLabel(card, "", card.y - CHECK_ROW / 2, "GameFontHighlight", UNLEARNED_X)
        unlearned:SetTextColor(1, 0.5, 0.25)
        AddControl({
            Show = function() unlearned:SetText(ns.GetUnlearnedLine(entry) or "") end,
            Enable = function() end
        })
        Check(card, {
            name = key, label = entry.max > 1 and "Show the bars" or "Show the bar", tip = entry.note,
            Get = function() return ns.GetDB().spells[key].enabled end,
            Set = function(value) ns.SetSpellEnabled(key, value) end
        })
        ColorRow(card, {
            label = "Bar color", tip = "The color of the bar.",
            Get = function() return ns.GetDB().spells[key].color end,
            Set = function(color) ns.SetSpellColor(key, color.r, color.g, color.b) end,
            needs = function(db) return db.enabled and db.spells[key].enabled end
        })
        EndCard(card)
    end
    if CLASS_CARDS[class] then
        CLASS_CARDS[class](tab)
    end
end

-- The tabs: General, then every class of Spells.lua in its order
local function ListTabs()
    local list = { { name = "General", build = BuildGeneral } }
    for _, class in ipairs(ns.TrackedClasses(ns.SPELLS)) do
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

-- Put the saved settings into every control and grey those that do not count now
local function Refresh()
    if refreshing then
        return
    end
    local db = ns.GetDB()
    refreshing = true
    for _, control in ipairs(controls) do
        control.Show()
        local isOn = db.enabled
        if control.needs then
            isOn = control.needs(db) and true or false
        end
        control.Enable(isOn)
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

-- The title with the version, a line on what the AddOn is, on a class without tracked spells one that says so, and
-- Defaults (canvas pages get no Blizzard button for it)
local function CreateHeader()
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText("Forever Spell Timers")
    local version = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. ns.GetVersion())
    local intro = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", page, "TOPLEFT", 17, -38)
    intro:SetText("Countdown bars for your class's timed spells. Each class has its own tab.")
    local untracked = ns.GetUntrackedClassLine()
    if untracked then
        local line = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        line:SetPoint("TOPLEFT", page, "TOPLEFT", 17, -38 - HEADER_LINE)
        line:SetText(untracked)
        line:SetTextColor(1, 0.5, 0.25)
        headerExtra = HEADER_LINE
    end

    local defaults = CreateFrame("Button", NAME .. "Defaults", page, "UIPanelButtonTemplate")
    defaults:SetSize(110, 24)
    defaults:SetPoint("TOPRIGHT", page, "TOPRIGHT", -16, -14)
    defaults:SetText("Defaults")
    defaults:SetScript("OnClick", ns.ResetToDefaults)
    AddTip(defaults, "Defaults", "Resets every setting of every tab, the position included.")
end

-- A tab: its button (Blizzard's top tabs, the macro window's) and its own scroll frame, which shows a scroll bar only
-- when the content is higher than the page
local function CreateTab(index, def)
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
        button:SetPoint("TOPLEFT", page, "TOPLEFT", 14, TABS_TOP - headerExtra)
    end

    local scroll = CreateFrame("ScrollFrame", NAME .. "Scroll" .. index, page, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, CONTENT_TOP - headerExtra)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 4)
    if type(scroll.ScrollBar) == "table" and scroll.ScrollBar.SetHideIfUnscrollable then
        scroll.ScrollBar:SetHideIfUnscrollable(true)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_WIDTH, 1)
    scroll:SetScrollChild(content)
    scroll:HookScript("OnSizeChanged", function(_, width)
        if type(width) == "number" and width > 0 then
            content:SetWidth(width)
        end
    end)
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
    CreateHeader()
    local list = ListTabs()
    for index, def in ipairs(list) do
        CreateTab(index, def)
    end
    if PanelTemplates_SetNumTabs then
        PanelTemplates_SetNumTabs(page, #list)
    end
    -- a thin line under the tabs, where the selected one joins the page
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", page, "TOPLEFT", 12, CONTENT_TOP - headerExtra + 2)
    line:SetPoint("TOPRIGHT", page, "TOPRIGHT", -12, CONTENT_TOP - headerExtra + 2)
    refreshing = false
    ShowTab(currentTab)
end

-- Create the page and register it under "Jim's Forever AddOns"
local function RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    page = CreateFrame("Frame", "ForeverSpellTimersSettingsPanel")

    -- optional Settings callbacks: refresh when shown, "Restore All Defaults"
    page.OnRefresh = Refresh
    page.OnDefault = ns.ResetToDefaults
    page:SetScript("OnShow", RefreshLater)
    page:RegisterEvent("SPELLS_CHANGED")
    page:SetScript("OnEvent", OnSpellsChanged)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, category)

    ns.RefreshSettingsPanel = Refresh
end

RegisterSettingsPanel()
