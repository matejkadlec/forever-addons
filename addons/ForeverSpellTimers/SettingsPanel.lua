local _, ns = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spell Timers. Built like Forever Marketplace's
-- page (FRV-834): a header with the title, the version and Defaults, the tab General and one per class of Spells.lua,
-- and on each tab titled cards whose settings explain themselves in their tooltips. A class's tab can be set on every
-- character, but the Unsealed Wrath card is greyed where the talent is missing.

local CreateFrame = CreateFrame
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local string_lower = string.lower

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Spell Timers"
local CHILD_DESCRIPTION = "Countdown bars for your class's timed spells (Paladin seals, Summon Hawk)"
local NAME = "ForeverSpellTimersSettings"

-- The page's geometry: the canvas is about 665 x 600 px (Blizzard_SettingsPanel.xml)
local CONTENT_WIDTH = 649  -- a tab's content: the canvas less the scroll bar, until the scroll frame has its size
local CONTENT_TOP = -92    -- where the tabs' scroll frames start
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local VALUE_ROW = 38       -- the row of a label and what sets its value
local LINE_ROW = 24        -- a card's line of text
local VALUE_X = 300        -- where a row's slider or color starts
local SLIDER_WIDTH = 220
local SWATCH = 20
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
-- their own)
local function AddTip(frame, title, text)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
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

-- A text at the left of a card's row; font: its look while it counts
local function RowLabel(card, text, middle, font)
    local label = card.box:CreateFontString(nil, "ARTWORK", font or FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16, middle)
    label:SetText(text)
    return label
end

-- The label of a value with the setting's tooltip; returns the label and the middle of its row
local function ValueLabel(card, def)
    local middle = card.y - VALUE_ROW / 2
    card.y = card.y - VALUE_ROW
    local label = RowLabel(card, def.label, middle)
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, def.label, def.tip)
    return label, middle
end

-- A checkbox. def: name (its frame's), label, tip, Get(), Set(value), needs
local function Check(card, def)
    local checkbox = CreateFrame("CheckButton", NAME .. def.name, card.box, "UICheckButtonTemplate")
    checkbox:SetSize(CHECK_SIZE, CHECK_SIZE)
    checkbox:SetPoint("TOPLEFT", card.box, "TOPLEFT", 10, card.y)
    card.y = card.y - CHECK_ROW
    checkbox.Text:SetFontObject(FONT)
    checkbox.Text:SetText(def.label)
    -- the label belongs to the box: a click on it switches it, the mouse over it shows the tooltip
    checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
    checkbox:SetScript("OnClick", function(self)
        def.Set(self:GetChecked() and true or false)
    end)
    AddTip(checkbox, def.label, def.tip)
    AddControl({
        needs = def.needs,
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
    AddTip(box, def.label, def.tip)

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
-- def: name, label, tip, limit (min, max), Get(), Set(value), needs
local function NumberRow(card, def)
    local label, middle = ValueLabel(card, def)
    local slider = CreateFrame("Frame", NAME .. def.name .. "Slider", card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    if slider.Slider then
        AddTip(slider.Slider, def.label, def.tip)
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
        needs = def.needs,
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

-- A color: a square that shows it and opens the color picker. def: label, tip, Get(), Set(color), needs
local function ColorRow(card, def)
    local label, middle = ValueLabel(card, def)
    local swatch = CreateFrame("Button", nil, card.box)
    swatch:SetSize(SWATCH, SWATCH)
    swatch:SetPoint("LEFT", card.box, "TOPLEFT", VALUE_X, middle)
    local edge = swatch:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0.1, 0.1, 0.1, 0.9)
    local preview = swatch:CreateTexture(nil, "ARTWORK")
    preview:SetPoint("CENTER")
    preview:SetSize(SWATCH - 4, SWATCH - 4)
    local highlight = swatch:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.2)
    swatch:SetScript("OnClick", function()
        OpenColorPicker(def.Get(), def.Set)
    end)
    AddTip(swatch, def.label, def.tip .. " A click opens the color picker.")
    local hint = card.box:CreateFontString(nil, "ARTWORK", FONT)
    hint:SetPoint("LEFT", swatch, "RIGHT", 6, 0)
    hint:SetText("Change")
    AddControl({
        needs = def.needs,
        Show = function()
            local color = def.Get()
            preview:SetColorTexture(color.r, color.g, color.b, 1)
        end,
        Enable = function(on)
            swatch:SetEnabled(on)
            swatch:SetAlpha(on and 1 or 0.35)
            label:SetFontObject(on and FONT or FONT_OFF)
            hint:SetFontObject(on and FONT or FONT_OFF)
        end
    })
end

-- A button at x of the current row. def: name, label, tip, width, OnClick, needs
local function RowButton(card, x, def)
    local button = CreateFrame("Button", NAME .. def.name, card.box, "UIPanelButtonTemplate")
    button:SetSize(def.width, 24)
    button:SetPoint("LEFT", card.box, "TOPLEFT", x, card.y - VALUE_ROW / 2)
    button:SetText(def.label)
    button:SetScript("OnClick", function()
        def.OnClick()
    end)
    AddTip(button, def.label, def.tip)
    AddControl({
        needs = def.needs,
        Show = function() end,
        Enable = function(on)
            button:SetEnabled(on)
        end
    })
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
        name = "ResetPosition", label = "Reset Position", width = 130, OnClick = ns.ResetPosition,
        tip = "Moves the bars back to their first place, below the middle of the screen."
    })
    RowButton(position, 156, {
        name = "Test", label = "Test Bars", width = 130, OnClick = ns.StartTest,
        tip = "Shows sample bars of your class's spells, like /fst test.",
        needs = function(db) return db.enabled and HasBar(db) end
    })
    position.y = position.y - VALUE_ROW
    EndCard(position)
end

--------------------------------------------------------------------------------
-- The Unsealed Wrath card
--------------------------------------------------------------------------------

local function BuildSealHelper(tab)
    local card = Card(tab, "Unsealed Wrath")
    -- what the card is for, or why it does nothing here
    local line = RowLabel(card, "", card.y - LINE_ROW / 2, "GameFontHighlight")
    card.y = card.y - LINE_ROW - 2
    AddControl({
        Show = function()
            local problem = ns.GetSealHelperProblem()
            line:SetText(problem or "Your next step in the seal cycle, right above the seal bar.")
            line:SetTextColor(1, problem and 0.5 or 1, problem and 0.25 or 1)
        end,
        Enable = function() end
    })
    Check(card, {
        name = "UnsealedWrath", label = "Enable Unsealed Wrath swing timer",
        tip = "Which seal to cast and when to keep hitting. The two seals follow your weapon's speed.",
        needs = function(db) return db.enabled and ns.GetSealHelperProblem() == nil end,
        Get = function() return ns.GetDB().unsealedWrath end, Set = ns.SetUnsealedWrath
    })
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
    local list, seen = { { name = "General", build = BuildGeneral } }, {}
    for _, entry in ipairs(ns.SPELLS) do
        local class = entry.class
        if not seen[class] then
            seen[class] = true
            list[#list + 1] = {
                name = class:sub(1, 1) .. string_lower(class:sub(2)),
                build = function(tab) BuildClass(tab, class) end
            }
        end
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

-- The title with the version, a line on what the AddOn is, and Defaults (canvas pages get no Blizzard button for it)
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
        button:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -58)
    end

    local scroll = CreateFrame("ScrollFrame", NAME .. "Scroll" .. index, page, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, CONTENT_TOP)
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
    line:SetPoint("TOPLEFT", page, "TOPLEFT", 12, CONTENT_TOP + 2)
    line:SetPoint("TOPRIGHT", page, "TOPRIGHT", -12, CONTENT_TOP + 2)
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

    local parentPanel = EnsureForeverAddOnsCategory()
    local category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, category)

    ns.RefreshSettingsPanel = Refresh
end

RegisterSettingsPanel()
