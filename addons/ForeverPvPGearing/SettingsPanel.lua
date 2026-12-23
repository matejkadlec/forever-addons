local _, ns = ...

local L = ns.L

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing (FRV-688). Built like Forever Spell
-- Timers' page: the header of the shared settings code (JimsForeverSettings.lua), tabs, and on each tab titled cards
-- whose settings explain themselves in their tooltips. The page shows and changes the set picked in "Settings for"; what
-- each setting is stands in SettingsList.lua. The weights, the pinned and skipped items and the recorded battlegrounds
-- are the playing character's own: their rows are greyed while the page shows a set it does not use.

local CreateFrame = CreateFrame
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local string_format = string.format

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local NAME = "ForeverPvPGearingSettings"
local BINDING = "FOREVERPVPGEARING_TOGGLE"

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
local ITEM_ROW = 28        -- a pinned or skipped item
local INDENT = 24          -- a setting that belongs to the one above it
local VALUE_X = 300        -- where a row's slider, dropdown or button starts
local CONTROL_WIDTH = 220
local MENU_HEIGHT = 300    -- a longer menu scrolls
local HOVER_PREVIEW_DELAY = 0.4 -- the mouse rests this long on a sound before it is played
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
-- True while a pinned or skipped item's name is still to come from the game
local namesMissing = false

-- Open a settings category (not possible in combat)
local function OpenCategory(id, scrollTo)
    if InCombatLockdown() then
        ns.PrintError(L.ERROR_SETTINGS_COMBAT)
        return
    end
    if id and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(id, scrollTo)
    end
end

-- Open this AddOn's page (the window's gear, /fpg options)
function ns.OpenSettings()
    OpenCategory(category and ((category.GetID and category:GetID()) or category.ID))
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
    subtitle:SetText(L.SETTINGS_INSTALLED)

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

--------------------------------------------------------------------------------
-- Why a setting does not count now
--------------------------------------------------------------------------------

local function Needs(key)
    return string_format(L.NEEDS, L.OPTION_NAMES[key])
end

-- Why every setting but the first switch is greyed
local function WhyOff(db)
    return not db.enabled and Needs("enabled") or nil
end

-- The same for a setting that belongs to others: greyed while one of them is off
local function WhyWithout(...)
    local keys = { ... }
    return function(db)
        for _, key in ipairs(keys) do
            if not db[key] then
                return WhyOff(db) or Needs(key)
            end
        end
        return WhyOff(db)
    end
end

-- The same for what the playing character has of its own, whatever set the page shows
local function WhyNotMine(db)
    if not ns.settings:IsUsedShown() then
        return L.NOT_SHOWN
    end
    return WhyOff(db)
end

local function Always()
    return nil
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
    return { tab = tab, box = box, y = -PAD, top = tab.y }
end

-- As high as its rows, the next card below it; again when the last card of a tab got other rows
local function EndCard(card)
    local height = PAD - card.y
    card.box:SetHeight(height)
    card.tab.y = card.top - CARD_HEAD - height - CARD_GAP
    -- up to the last card: the gap under it would bring a scroll bar that is not needed
    card.tab.content:SetHeight(math_ceil(-card.tab.y - CARD_GAP))
end

-- Add a control to those that Refresh brings in step
local function AddControl(control)
    controls[#controls + 1] = control
end

-- A row from its setting's declaration and texts (SettingsList.lua, Locale.lua). def.path: the setting; def.why(db): why
-- it is greyed; def.indent
local function Declared(def)
    def.entry = ns.settings:GetEntry(def.path)
    def.name, def.label, def.tip = def.path, def.entry.label, L.OPTION_TIPS[def.path]
    def.Get = function()
        return ns.settings:Get(def.path)
    end
    -- key: the set, nil for the shown one
    def.Set = function(value, key)
        ns.SetOption(def.path, value, key or ns.settings:GetShownKey())
    end
    return def
end

-- The tooltip of a row on one of its controls, also while that is greyed
local function AddTip(frame, def)
    ns.settings:AddTip(frame, {
        path = def.path, title = def.label, text = def.tip,
        GetReason = function()
            return (def.why or WhyOff)(ns.settings:Shown())
        end
    })
end

-- A text at the left of a card's row
local function RowLabel(card, text, middle, indent)
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16 + (indent or 0), middle)
    label:SetText(text)
    return label
end

-- A line of text across the card; Text(): what it says, asked at each refresh
local function LineRow(card, Text, why)
    local line = RowLabel(card, "", card.y - LINE_ROW / 2)
    card.y = card.y - LINE_ROW
    AddControl({
        why = why,
        Show = function() line:SetText(Text()) end,
        Enable = function(on) line:SetFontObject(on and FONT or FONT_OFF) end
    })
    return line
end

-- The label of a value with the row's tooltip; returns the label and the middle of its row
local function ValueLabel(card, def)
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = RowLabel(card, def.label, middle, def.indent)
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, def)
    return label, middle
end

-- A checkbox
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

-- A number: a slider with arrows (Blizzard's of the Settings window) and a box to type it in, each following the other
local function NumberRow(card, def)
    local limit = Declared(def).entry
    local label, middle = ValueLabel(card, def)
    local slider = CreateFrame("Frame", NAME .. def.name .. "Slider", card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(CONTROL_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    if slider.Slider then
        AddTip(slider.Slider, def)
    end
    local box = NumberBox(card, def)
    box:SetPoint("LEFT", slider, "RIGHT", 14, 0)
    local unit = card.box:CreateFontString(nil, "ARTWORK", FONT)
    unit:SetPoint("LEFT", box, "RIGHT", 4, 0)
    unit:SetText(limit.unit or "")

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

-- A dropdown. def: name, label, tip, why, Text() (what it shows), Fill(root) (its menu)
local function DropdownRow(card, def)
    local label, middle = ValueLabel(card, def)
    local dropdown = CreateFrame("DropdownButton", NAME .. def.name, card.box, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    dropdown:SetWidth(CONTROL_WIDTH)
    dropdown:SetupMenu(function(_, root)
        def.Fill(root)
        root:SetScrollMode(MENU_HEIGHT)
    end)
    AddTip(dropdown, def)
    AddControl({
        why = def.why,
        Show = function()
            dropdown:OverrideText(def.Text())
        end,
        Enable = function(on)
            dropdown:SetEnabled(on)
            label:SetFontObject(on and FONT or FONT_OFF)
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

-- Ask before something is taken away that no Undo brings back
local function Ask(text, acceptText, callback)
    if StaticPopup_ShowCustomGenericConfirmation then
        StaticPopup_ShowCustomGenericConfirmation({
            text = text,
            callback = callback,
            acceptText = acceptText,
            cancelText = L.CANCEL,
            referenceKey = NAME
        })
    end
end

--------------------------------------------------------------------------------
-- The tab General
--------------------------------------------------------------------------------

-- The keys of the window's key binding, as the Keybindings page shows them
local function KeyText()
    local keys = {}
    for _, key in ipairs({ GetBindingKey(BINDING) }) do
        keys[#keys + 1] = GetBindingText and GetBindingText(key) or key
    end
    return #keys > 0 and table.concat(keys, ", ") or L.NO_KEY
end

local function BuildGeneral(tab)
    local addon = Card(tab, L.WINDOW_TITLE)
    Check(addon, { path = "enabled", why = Always })
    EndCard(addon)

    local window = Card(tab, L.CARD_WINDOW)
    RowButton(window, VALUE_X, {
        name = "Bindings", label = L.BINDINGS, tip = L.BINDINGS_TIP, width = 150, why = Always,
        OnClick = function()
            OpenCategory(Settings.KEYBINDINGS_CATEGORY_ID, PARENT_CATEGORY_NAME)
        end
    })
    window.y = window.y - (VALUE_ROW - LINE_ROW) / 2
    LineRow(window, function() return string_format(L.WINDOW_KEY, KeyText()) end, Always)
    window.y = window.y - (VALUE_ROW - LINE_ROW) / 2
    EndCard(window)

    local help = Card(tab, L.CARD_PROBLEM)
    LineRow(help, function() return L.DEBUG_LINES[1] end, Always)
    LineRow(help, function() return L.DEBUG_LINES[2] end, Always)
    EndCard(help)
end

--------------------------------------------------------------------------------
-- The tab Plan
--------------------------------------------------------------------------------

local function WeightsText(weights)
    return string_format(weights.scale and L.WEIGHTS_PAWN or L.WEIGHTS_BUILT_IN, weights.text)
end

-- Pawn's visible scales and the built-in weights, and on top the AddOn's own choice
local function FillWeightsMenu(root)
    root:CreateRadio(L.WEIGHTS_AUTO, function()
        local chosen, missing = ns.ChosenWeights()
        return not (chosen or missing)
    end, function()
        ns.SetWeights(nil)
    end)
    for _, weights in ipairs(ns.WeightsList()) do
        root:CreateRadio(WeightsText(weights), function()
            local chosen = ns.ChosenWeights()
            return chosen ~= nil and chosen.scale == weights.scale and chosen.profile == weights.profile
        end, function()
            ns.SetWeights(weights)
        end)
    end
end

-- What values the items now; in red when the chosen weights are not there
local function WeightsLine()
    local now = ns.CurrentWeights()
    local _, missing = ns.ChosenWeights()
    if not now then
        return ""
    elseif missing then
        return "|cFFFF4040" .. string_format(L.WEIGHTS_MISSING, missing, WeightsText(now)) .. "|r"
    end
    return string_format(L.WEIGHTS_NOW, WeightsText(now))
end

-- One pinned or skipped item: its name, what it is, and Remove
local function CreateItemRow(card, index)
    local row = CreateFrame("Frame", NAME .. "Item" .. index, card.box)
    row:SetSize(VALUE_X + CONTROL_WIDTH + 60, ITEM_ROW)
    row:EnableMouse(true)
    row.name = row:CreateFontString(nil, "ARTWORK", FONT)
    row.name:SetPoint("LEFT", row, "LEFT", 16, 0)
    row.kind = row:CreateFontString(nil, "ARTWORK", FONT)
    row.kind:SetPoint("LEFT", row, "LEFT", VALUE_X, 0)
    row.remove = CreateFrame("Button", NAME .. "Remove" .. index, row, "UIPanelButtonTemplate")
    row.remove:SetSize(90, 22)
    row.remove:SetPoint("LEFT", row, "LEFT", VALUE_X + 110, 0)
    row.remove:SetText(L.REMOVE)
    row.remove:SetScript("OnClick", function()
        if row.item.pinned then
            ns.SetPin(nil)
        else
            ns.SetSkipped(row.item.id, false)
        end
    end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.item.id)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return row
end

-- The pinned and skipped items, the last card of its tab: as high as the list is long
local function BuildItems(tab)
    local card = Card(tab, L.CARD_ITEMS)
    local empty = LineRow(card, function() return #ns.PinsAndSkips() == 0 and L.ITEMS_NONE or L.ITEMS_HINT end, WhyNotMine)
    empty:SetWordWrap(false)
    local first, rows = card.y, {}
    local resetAll = CreateFrame("Button", NAME .. "ResetItems", card.box, "UIPanelButtonTemplate")
    resetAll:SetSize(130, 24)
    resetAll:SetText(L.ITEMS_RESET)
    resetAll:SetScript("OnClick", function()
        Ask(L.ITEMS_CONFIRM, L.ITEMS_RESET, ns.ClearPinsAndSkips)
    end)
    AddTip(resetAll, { label = L.ITEMS_RESET, tip = L.ITEMS_RESET_TIP, why = WhyNotMine })
    AddControl({
        why = WhyNotMine,
        Show = function()
            local list = ns.PinsAndSkips()
            namesMissing = false
            card.y = first
            for index = 1, math_max(#list, #rows) do
                local item = list[index]
                rows[index] = rows[index] or CreateItemRow(card, index)
                local row = rows[index]
                row:SetShown(item ~= nil)
                if item then
                    row.item = item
                    row:SetPoint("TOPLEFT", card.box, "TOPLEFT", 0, card.y)
                    row.name:SetText(ns.ItemName(item.id))
                    row.kind:SetText(item.pinned and L.ITEM_PINNED or L.ITEM_SKIPPED)
                    namesMissing = namesMissing or ns.ItemName(item.id) == string_format(L.ITEM_UNNAMED, item.id)
                    card.y = card.y - ITEM_ROW
                end
            end
            resetAll:SetShown(#list > 0)
            if #list > 0 then
                resetAll:SetPoint("TOPLEFT", card.box, "TOPLEFT", 16, card.y - 8)
                card.y = card.y - 8 - 24
            end
            EndCard(card)
        end,
        Enable = function(on)
            for _, row in ipairs(rows) do
                row.remove:SetEnabled(on)
                row.kind:SetFontObject(on and FONT or FONT_OFF)
            end
            resetAll:SetEnabled(on)
        end
    })
end

local function BuildPlan(tab)
    local plan = Card(tab, L.CARD_PLAN)
    Check(plan, { path = "trinketFirst" })
    Check(plan, { path = "aimEpics" })
    Check(plan, { path = "includePicks" })
    Check(plan, { path = "countBank" })
    EndCard(plan)

    local weights = Card(tab, L.CARD_WEIGHTS)
    DropdownRow(weights, {
        name = "Weights", label = L.SETTINGS_WEIGHTS, tip = L.WEIGHTS_TIP, why = WhyNotMine, Fill = FillWeightsMenu,
        Text = function()
            local chosen, missing = ns.ChosenWeights()
            return chosen and WeightsText(chosen) or missing or L.WEIGHTS_AUTO
        end
    })
    LineRow(weights, WeightsLine, WhyNotMine)
    EndCard(weights)

    BuildItems(tab)
end

--------------------------------------------------------------------------------
-- The tab Alerts
--------------------------------------------------------------------------------

-- The sound menu: every sound of the game A-Z; picking one plays it, resting the mouse on one plays it after a moment
-- (one at a time)
local function FillSoundMenu(root)
    local hoverTimer
    local function CancelHover()
        if hoverTimer then
            hoverTimer:Cancel()
            hoverTimer = nil
        end
    end
    local function IsSelected(key)
        return ns.settings:Get("alertSoundKit") == key
    end
    local function SetSelected(key)
        CancelHover()
        ns.SetOption("alertSoundKit", key, ns.settings:GetShownKey())
        ns.TrySound(key)
    end
    for _, sound in ipairs(ns.SoundList(SOUNDKIT)) do
        local radio = root:CreateRadio(sound.name, IsSelected, SetSelected, sound.key)
        radio:SetOnEnter(function()
            CancelHover()
            if C_Timer.NewTimer then
                hoverTimer = C_Timer.NewTimer(HOVER_PREVIEW_DELAY, function()
                    hoverTimer = nil
                    ns.TrySound(sound.key)
                end)
            end
        end)
        radio:SetOnLeave(CancelHover)
    end
end

local function BuildAlerts(tab)
    local aim = Card(tab, L.CARD_AIM)
    Check(aim, { path = "alertAim" })
    Check(aim, { path = "alertText", why = WhyWithout("alertAim"), indent = INDENT })
    Check(aim, { path = "alertSound", why = WhyWithout("alertAim"), indent = INDENT })
    local sound = Declared({ path = "alertSoundKit", why = WhyWithout("alertAim", "alertSound"), indent = INDENT })
    sound.Fill = FillSoundMenu
    sound.Text = function() return ns.SoundName(sound.Get()) end
    DropdownRow(aim, sound)
    RowButton(aim, VALUE_X, {
        name = "Test", label = L.TEST, tip = L.TEST_TIP, width = 130,
        OnClick = function() ns.TestAlert(ns.settings:Shown()) end,
        why = function(db)
            return WhyOff(db) or not db.alertAim and Needs("alertAim")
                or not (db.alertText or db.alertSound) and L.TEST_NOTHING or nil
        end
    })
    aim.y = aim.y - VALUE_ROW
    Check(aim, { path = "highlightAim" })
    EndCard(aim)

    local full = Card(tab, L.CARD_FULL)
    Check(full, { path = "alertHonor" })
    NumberRow(full, { path = "honorWarning", why = WhyWithout("alertHonor"), indent = INDENT })
    Check(full, { path = "alertMarks" })
    NumberRow(full, { path = "marksWarning", why = WhyWithout("alertMarks"), indent = INDENT })
    Check(full, { path = "alertRank" })
    EndCard(full)

    local game = Card(tab, L.CARD_AFTER)
    Check(game, { path = "alertGame", why = WhyWithout("recordGames") })
    EndCard(game)

    local login = Card(tab, L.CARD_LOGIN)
    Check(login, { path = "alertWeekly" })
    EndCard(login)
end

--------------------------------------------------------------------------------
-- The tabs Tracker, Battlegrounds and Enchants
--------------------------------------------------------------------------------

local function BuildTracker(tab)
    local tracker = Card(tab, L.TAB_TRACKER)
    local why = WhyWithout("showTracker")
    Check(tracker, { path = "showTracker" })
    Check(tracker, { path = "lockTracker", why = why, indent = INDENT })
    Check(tracker, { path = "hideTrackerInCombat", why = why, indent = INDENT })
    NumberRow(tracker, { path = "trackerScale", why = why, indent = INDENT })
    NumberRow(tracker, { path = "trackerOpacity", why = why, indent = INDENT })
    EndCard(tracker)

    local tooltips = Card(tab, L.CARD_TOOLTIPS)
    Check(tooltips, { path = "planTooltip" })
    Check(tooltips, { path = "soldByTooltip" })
    EndCard(tooltips)
end

-- The battlegrounds recorded for the playing character
local function CountGames()
    local char = ns.GetCharacter()
    return char and type(char.games) == "table" and #char.games or 0
end

local function BuildStats(tab)
    local record = Card(tab, L.CARD_RECORD)
    Check(record, { path = "recordGames" })
    LineRow(record, function() return string_format(L.GAMES_RECORDED, CountGames()) end, WhyNotMine)
    RowButton(record, 16, {
        name = "ResetStats", label = L.STATS_RESET, tip = L.STATS_RESET_TIP, width = 150,
        OnClick = function()
            Ask(string_format(L.STATS_CONFIRM, CountGames()), L.STATS_DELETE, ns.ForgetGames)
        end,
        why = function(db)
            return WhyNotMine(db) or CountGames() == 0 and L.STATS_NOTHING or nil
        end
    })
    record.y = record.y - VALUE_ROW
    EndCard(record)

    local averages = Card(tab, L.CARD_AVERAGES)
    Check(averages, { path = "queueTime" })
    Check(averages, { path = "leaveCapped" })
    EndCard(averages)
end

local function BuildEnchants(tab)
    local enchants = Card(tab, L.TAB_ENCHANTS)
    Check(enchants, { path = "enchantAdvice" })
    Check(enchants, { path = "onlyMyEnchants", why = WhyWithout("enchantAdvice"), indent = INDENT })
    EndCard(enchants)
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

local TABS = {
    { name = L.TAB_GENERAL, build = BuildGeneral },
    { name = L.TAB_PLAN, build = BuildPlan },
    { name = L.TAB_ALERTS, build = BuildAlerts },
    { name = L.TAB_TRACKER, build = BuildTracker },
    { name = L.TAB_BATTLEGROUNDS, build = BuildStats },
    { name = L.TAB_ENCHANTS, build = BuildEnchants }
}

-- Put the shown settings into every control and grey those that do not count now
function ns.RefreshSettingsPanel()
    if refreshing or #controls == 0 then
        return
    end
    local db = ns.settings:Shown()
    refreshing = true
    for _, control in ipairs(controls) do
        control.Show()
        control.Enable((control.why or WhyOff)(db) == nil)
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
    tabs[index] = { button = button, scroll = scroll, content = content, y = -12 }
    def.build(tabs[index])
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

    page = CreateFrame("Frame", "ForeverPvPGearingSettingsPanel")

    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    page.OnRefresh = ns.RefreshSettingsPanel
    page.OnDefault = function() ns.settings:OnGameDefaults() end
    page:SetScript("OnShow", RefreshLater)
    -- the window's key was changed, an item's name has come
    page:RegisterEvent("UPDATE_BINDINGS")
    page:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    page:SetScript("OnEvent", function(_, event)
        if page:IsVisible() and (event == "UPDATE_BINDINGS" or namesMissing) then
            ns.RefreshSettingsPanel()
        end
    end)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, L.SETTINGS_NAME)
    AddOverviewEntry(parentPanel)
end

RegisterSettingsPanel()
