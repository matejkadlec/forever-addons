local _, ns = ...

local L = ns.L

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Enhanced Mailbox. Built like Forever
-- Marketplace's page (its ui/SettingsPanel.lua, FRV-255; FRV-659): a header with the title, the version and Defaults,
-- the tabs General, Inbox and Send Mail, and on each tab titled cards whose settings explain themselves in their
-- tooltips. A setting that only matters while another one is on stands indented under it and is greyed while it is off.

local CreateFrame = CreateFrame
local ipairs = ipairs
local type = type
local tostring = tostring
local math_floor = math.floor
local math_ceil = math.ceil
local string_upper = string.upper

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local NAME = "ForeverEnhancedMailboxSettings"

-- The page's geometry: the canvas is about 665 x 600 px (Blizzard_SettingsPanel.xml)
local CONTENT_WIDTH = 649  -- a tab's content: the canvas less the scroll bar, until the scroll frame has its size
local CONTENT_TOP = -92    -- where the tabs' scroll frames start
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local VALUE_ROW = 38       -- the row of a label, a slider and its number box
local LINE_ROW = 24        -- a card's line of text
local CHILD_INDENT = 26    -- a setting under the one it depends on
local COLUMN_X = 310       -- the second column of checkboxes
local SLIDER_X = 300       -- where a row's slider starts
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

local page
local category
-- Per tab: { button, scroll, content, y }; the tab shown, for the session
local tabs = {}
local currentTab = 1
-- Every control: { key, parent (the setting it depends on), Show(), Enable(on) }
local controls = {}
-- True while the saved values are put into the controls
local refreshing = false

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

-- Open this AddOn's page (/fem options, the menu's Settings)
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
-- Tooltips
--------------------------------------------------------------------------------

local function ShowTip(owner, title, text)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    GameTooltip:AddLine(text, 1, 1, 1, true)
    GameTooltip:Show()
end

local function HideTip()
    GameTooltip:Hide()
end

-- A setting's tooltip on one of its controls, also while that is greyed (hooked: some templates have scripts of
-- their own)
local function AddTip(frame, title, text)
    frame:HookScript("OnEnter", function(self)
        ShowTip(self, title, text)
    end)
    frame:HookScript("OnLeave", HideTip)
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

-- A card's one line of text
local function TextLine(card, text)
    local line = card.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    line:SetPoint("TOPLEFT", card.box, "TOPLEFT", 16, card.y - 2)
    line:SetText(text)
    card.y = card.y - LINE_ROW
end

-- A checkbox. def: name (its frame's), label, tip, Get(), Set(value), parent (the key of the setting it depends on,
-- it stands indented under it), column (1 or 2: side by side, the second one ends the row)
local function Check(card, def)
    local checkbox = CreateFrame("CheckButton", NAME .. def.name, card.box, "UICheckButtonTemplate")
    checkbox:SetSize(CHECK_SIZE, CHECK_SIZE)
    local x = def.column == 2 and COLUMN_X or 10 + (def.parent and CHILD_INDENT or 0)
    checkbox:SetPoint("TOPLEFT", card.box, "TOPLEFT", x, card.y)
    if def.column ~= 1 then
        card.y = card.y - CHECK_ROW
    end
    checkbox.Text:SetFontObject(FONT)
    checkbox.Text:SetText(def.label)
    -- the label belongs to the box: a click on it switches it, the mouse over it shows the tooltip
    checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
    checkbox:SetScript("OnClick", function(self)
        def.Set(self:GetChecked() and true or false)
    end)
    AddTip(checkbox, def.label, def.tip)
    controls[#controls + 1] = {
        key = def.key, parent = def.parent,
        Show = function()
            checkbox:SetChecked(def.Get())
        end,
        Enable = function(on)
            checkbox:SetEnabled(on)
            checkbox.Text:SetFontObject(on and FONT or FONT_OFF)
        end
    }
end

-- A checkbox of a boolean setting
local function OptionCheck(card, key, name, label, tip, parent)
    Check(card, {
        key = key, name = name, label = label, tip = tip, parent = parent,
        Get = function() return ns.GetDB()[key] end,
        Set = function(value) ns.SetOption(key, value) end
    })
end

-- Show a number in a box; the cursor back at the start keeps the text from being scrolled out of sight when it is set
-- while the page is being shown (the same fix as Blizzard's auction house quantity box)
local function SetBoxNumber(box, value)
    box:SetText(tostring(value))
    box:SetCursorPosition(0)
end

-- A number: a slider with arrows (Blizzard's of the Settings window) and a box to type it in, each following the other.
-- def: key, name, label, tip, low, high, Set(value), parent, unit (a word after the box). A typed number outside the
-- range becomes the nearest end
local function NumberRow(card, def)
    local middle = card.y - VALUE_ROW / 2
    local label = card.box:CreateFontString(nil, "ARTWORK", FONT)
    label:SetPoint("LEFT", card.box, "TOPLEFT", 16 + (def.parent and CHILD_INDENT or 0), middle)
    label:SetText(def.label)
    local hover = CreateFrame("Frame", nil, card.box)
    hover:SetAllPoints(label)
    hover:EnableMouse(true)
    AddTip(hover, def.label, def.tip)

    local slider = CreateFrame("Frame", NAME .. def.name .. "Slider", card.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_WIDTH, 20)
    slider:SetPoint("LEFT", card.box, "TOPLEFT", SLIDER_X, middle)

    local box = CreateFrame("EditBox", NAME .. def.name .. "Input", card.box, "InputBoxTemplate")
    box:SetSize(38, 24)
    box:SetPoint("LEFT", slider, "RIGHT", 14, 0)
    box:SetFontObject(FONT)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetJustifyH("CENTER")

    local unit
    if def.unit then
        unit = card.box:CreateFontString(nil, "ARTWORK", FONT)
        unit:SetPoint("LEFT", box, "RIGHT", 6, 0)
        unit:SetText(def.unit)
    end
    AddTip(box, def.label, def.tip)
    if slider.Slider then
        AddTip(slider.Slider, def.label, def.tip)
    end

    local function Show()
        local value = ns.GetDB()[def.key]
        if slider.SetValue then
            slider:SetValue(value)
        end
        if not box:HasFocus() then
            SetBoxNumber(box, value)
        end
    end

    if slider.Init then
        slider:Init(ns.GetDB()[def.key], def.low, def.high, def.high - def.low)
        slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
            value = math_floor(value + 0.5)
            if not refreshing and value ~= ns.GetDB()[def.key] then
                def.Set(value)
            end
        end, slider)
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
        local value = not restore and ns.ClampNumber(self:GetText(), def.low, def.high)
        restore = false
        if value then
            def.Set(value)
        end
        SetBoxNumber(self, ns.GetDB()[def.key])
    end)

    card.y = card.y - VALUE_ROW
    controls[#controls + 1] = {
        key = def.key, parent = def.parent, Show = Show,
        Enable = function(on)
            if slider.SetEnabled then
                slider:SetEnabled(on)
            end
            box:SetEnabled(on)
            label:SetFontObject(on and FONT or FONT_OFF)
            slider:SetAlpha(on and 1 or 0.45)
            box:SetAlpha(on and 1 or 0.45)
            if unit then
                unit:SetFontObject(on and FONT or FONT_OFF)
            end
        end
    }
end

--------------------------------------------------------------------------------
-- The tabs
--------------------------------------------------------------------------------

local function BuildGeneral(tab)
    local addon = Card(tab, L.SETTINGS_CARD_ADDON)
    Check(addon, {
        key = "enabled", name = "Enabled", label = L.SETTINGS_ENABLE, tip = L.SETTINGS_ENABLE_TIP,
        Get = function() return ns.GetDB().enabled end, Set = ns.SetAddonEnabled
    })
    EndCard(addon)

    local collecting = Card(tab, L.SETTINGS_CARD_COLLECTING)
    NumberRow(collecting, { key = "keepFree", name = "Keep", label = L.SETTINGS_KEEP, tip = L.SETTINGS_KEEP_TIP,
        low = ns.KEEP_MIN, high = ns.KEEP_MAX, Set = ns.SetKeep })
    OptionCheck(collecting, "stacks", "Stacks", L.SETTINGS_STACKS, L.SETTINGS_STACKS_TIP)
    OptionCheck(collecting, "refresh", "Refresh", L.SETTINGS_REFRESH, L.SETTINGS_REFRESH_TIP)
    OptionCheck(collecting, "autoItems", "AutoItems", L.SETTINGS_AUTO_ITEMS, L.SETTINGS_AUTO_ITEMS_TIP)
    OptionCheck(collecting, "autoGold", "AutoGold", L.SETTINGS_AUTO_GOLD, L.SETTINGS_AUTO_GOLD_TIP)
    EndCard(collecting)

    -- the mail types in two columns (FRV-348)
    local types = Card(tab, L.SETTINGS_CARD_TYPES)
    TextLine(types, L.SETTINGS_TYPES_LINE)
    for index, kind in ipairs(ns.KINDS) do
        Check(types, {
            name = "Type" .. index, label = ns.KindLabel(kind), tip = L["SETTINGS_TYPE_TIP_" .. string_upper(kind)],
            column = (index - 1) % 2 + 1,
            Get = function() return ns.IsKindOn(kind) end,
            Set = function(value) ns.SetKind(kind, value) end
        })
    end
    EndCard(types)
end

local function BuildInbox(tab)
    local colors = Card(tab, L.SETTINGS_CARD_COLORS)
    OptionCheck(colors, "rowColors", "RowColors", L.SETTINGS_ROW_COLORS, L.SETTINGS_ROW_COLORS_TIP)
    OptionCheck(colors, "rowColorsExpiring", "Expiring", L.SETTINGS_EXPIRING, L.SETTINGS_EXPIRING_TIP, "rowColors")
    NumberRow(colors, { key = "expireDays", name = "ExpireDays", label = L.SETTINGS_EXPIRE_DAYS,
        tip = L.SETTINGS_EXPIRE_DAYS_TIP, low = ns.EXPIRE_MIN, high = ns.EXPIRE_MAX, parent = "rowColors",
        unit = L.SETTINGS_DAYS, Set = function(value) ns.SetNumber("expireDays", value) end })
    EndCard(colors)

    local tooltips = Card(tab, L.SETTINGS_CARD_TOOLTIPS)
    OptionCheck(tooltips, "hint", "Hint", L.SETTINGS_HINT, L.SETTINGS_HINT_TIP)
    EndCard(tooltips)
end

local function BuildSendMail(tab)
    local recipients = Card(tab, L.SETTINGS_CARD_RECIPIENTS)
    OptionCheck(recipients, "recipients", "Recipients", L.SETTINGS_RECIPIENTS, L.SETTINGS_RECIPIENTS_TIP)
    OptionCheck(recipients, "recipientsAlts", "Alts", L.SETTINGS_ALTS, L.SETTINGS_ALTS_TIP, "recipients")
    NumberRow(recipients, { key = "recentCount", name = "Recent", label = L.SETTINGS_RECENT,
        tip = L.SETTINGS_RECENT_TIP, low = ns.RECIPIENTS_MIN, high = ns.RECIPIENTS_MAX, parent = "recipients",
        Set = function(value) ns.SetNumber("recentCount", value) end })
    EndCard(recipients)

    local subject = Card(tab, L.SETTINGS_CARD_SUBJECT)
    OptionCheck(subject, "goldSubject", "GoldSubject", L.SETTINGS_GOLD_SUBJECT, L.SETTINGS_GOLD_SUBJECT_TIP)
    EndCard(subject)
end

local TABS = {
    { name = L.SETTINGS_TAB_GENERAL, build = BuildGeneral },
    { name = L.SETTINGS_TAB_INBOX, build = BuildInbox },
    { name = L.SETTINGS_TAB_SEND, build = BuildSendMail }
}

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

-- Put the saved settings into every control and grey those that do not count now: everything but Enable while the
-- AddOn is off, and a setting whose parent is off
local function Refresh()
    if not page then
        return
    end
    local db = ns.GetDB()
    refreshing = true
    for _, control in ipairs(controls) do
        control.Show()
        control.Enable(control.key == "enabled" or (db.enabled and (not control.parent or db[control.parent])) or false)
    end
    refreshing = false
end

-- Once more a frame after the page or a tab shows: a box filled before it has its size may show nothing
local function RefreshLater()
    Refresh()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, Refresh)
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

-- The title with the version, a line on what the AddOn is, and Defaults (canvas pages get no Blizzard button for it)
local function CreateHeader()
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(L.SETTINGS_TITLE)
    local version = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. ns.GetVersion())
    local intro = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", page, "TOPLEFT", 17, -38)
    intro:SetText(L.SETTINGS_INTRO)

    local defaults = CreateFrame("Button", NAME .. "Defaults", page, "UIPanelButtonTemplate")
    defaults:SetSize(110, 24)
    defaults:SetPoint("TOPRIGHT", page, "TOPRIGHT", -16, -14)
    defaults:SetText(L.SETTINGS_DEFAULTS)
    defaults:SetScript("OnClick", ns.ResetToDefaults)
    AddTip(defaults, L.SETTINGS_DEFAULTS, L.SETTINGS_DEFAULTS_TIP)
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
    tabs[index] = { button = button, scroll = scroll, content = content, y = -12 }
end

-- Build the page and register it under "Jim's Forever AddOns"
local function RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    page = CreateFrame("Frame", NAME .. "Panel")
    CreateHeader()
    for index, def in ipairs(TABS) do
        CreateTab(index, def)
    end
    if PanelTemplates_SetNumTabs then
        PanelTemplates_SetNumTabs(page, #TABS)
    end
    -- a thin line under the tabs, where the selected one joins the page
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", page, "TOPLEFT", 12, CONTENT_TOP + 2)
    line:SetPoint("TOPRIGHT", page, "TOPRIGHT", -12, CONTENT_TOP + 2)

    for index, def in ipairs(TABS) do
        local tab = tabs[index]
        def.build(tab)
        -- up to the last card: the gap under it would bring a scroll bar the General tab does not need
        tab.content:SetHeight(math_ceil(-tab.y - CARD_GAP))
    end
    ShowTab(currentTab)

    -- optional Settings callbacks: refresh when shown, "Restore All Defaults"
    page.OnRefresh = Refresh
    page.OnDefault = ns.ResetToDefaults
    page:SetScript("OnShow", RefreshLater)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, L.SETTINGS_NAME)
    AddOverviewEntry(parentPanel, category)
    ns.RefreshSettingsPanel = Refresh
end

RegisterSettingsPanel()
