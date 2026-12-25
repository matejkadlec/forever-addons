local _, ns = ...

-- The settings page's cards and their rows (SettingsPanel.lua builds the page with them; FRV-1077, one file with it until
-- 2.28.0): which settings the page shows, a card, a row of each kind (checkbox, number, choice, color, button), and the
-- groups of a card with texts of its own. What the page takes from here stands in ns.SettingsCards, at the end

local CreateFrame = CreateFrame
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local math_floor = math.floor
local math_max = math.max
local string_format = string.format

local NAME = "ForeverSpellTimersSettings"

-- The geometry of a tab's cards
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local VALUE_ROW = 38       -- the row of a label and what sets its value
local LINE_ROW = 24        -- a card's line of text
local INDENT = 24          -- a setting that belongs to the one above it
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

-- Every control: { Show(), Enable(on), why(db): why it does not count now, nil while it does (WhyOff without one) }
local controls = {}
-- What the page shares with this file. refreshing: true while the saved values are put into the controls
local Cards = { refreshing = false }
ns.SettingsCards = Cards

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
            if not Cards.refreshing and value ~= def.Get() then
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

-- What the page takes from here (SettingsPanel.lua)
Cards.NAME = NAME
Cards.FONT = FONT
Cards.FONT_OFF = FONT_OFF
Cards.CARD_GAP = CARD_GAP
Cards.CHECK_ROW = CHECK_ROW
Cards.CHECK_SIZE = CHECK_SIZE
Cards.VALUE_ROW = VALUE_ROW
Cards.LINE_ROW = LINE_ROW
Cards.INDENT = INDENT
Cards.controls = controls
Cards.Shown = Shown
Cards.WhyOff = WhyOff
Cards.Card = Card
Cards.EndCard = EndCard
Cards.AddControl = AddControl
Cards.RowLabel = RowLabel
Cards.Check = Check
Cards.NumberRow = NumberRow
Cards.DropdownRow = DropdownRow
Cards.ColorRow = ColorRow
Cards.RowButton = RowButton
Cards.Ask = Ask
Cards.BuildTextGroup = BuildTextGroup
Cards.BuildConditions = BuildConditions
Cards.PurposeLine = PurposeLine
Cards.UnlearnedLine = UnlearnedLine
