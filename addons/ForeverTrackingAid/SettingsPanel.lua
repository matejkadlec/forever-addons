local _, ns = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Tracking Aid. Built like Forever Map Tweaks' page:
-- the header of the shared settings code (JimsForeverSettings.lua) and under it one scrolling column of titled cards, whose
-- settings explain themselves in their tooltips. The page shows and changes the set picked in "Settings for".

local CreateFrame = CreateFrame
local ipairs = ipairs

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Tracking Aid"
local CHILD_DESCRIPTION = "Hunter tracking switching by target creature type"
local PANEL_NAME = "ForeverTrackingAidSettingsPanel"
local NAME = "ForeverTrackingAidSettings" -- the start of the controls' frame names

-- The page's geometry
local CARD_X = 12          -- a card from the content's edges
local CARD_HEAD = 20       -- a card's title above its box
local CARD_GAP = 16        -- between a card and the next one's title
local PAD = 12             -- inside a card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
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

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

local function BuildCards(column)
    local general = Card(column, "General")
    Check(general, { path = "enabled", Why = Never, tip = "Switches your tracking to the creature type of the target you pick. "
        .. "In a fight the game can hide that type from AddOns, then nothing is switched." })
    Check(general, { path = "keepOther", tip = "While a tracking that is none of the seven below is active, your targets do "
        .. "not change it. Off: the first fitting target takes Find Herbs or Find Minerals away." })
    EndCard(general)

    local switchFor = Card(column, "Switch for")
    for _, kind in ipairs(ns.KINDS) do
        Check(switchFor, { path = "switchFor." .. kind.key, tip = "Switches to " .. kind.spell .. " when you pick such a "
            .. "target. Off: these targets leave your tracking alone." })
    end
    EndCard(switchFor)

    local chat = Card(column, "Chat")
    Check(chat, { path = "chatLines", tip = "Says what is tracked now, and how long to wait when you pick targets faster than "
        .. "the game lets the tracking change. Off: it switches without a word." })
    EndCard(chat)

    Note(column, "Only active on Hunter characters. It switches for neutral and hostile Beasts, Demons, Dragonkin, "
        .. "Elementals, Giants, Humanoids and Undead whose tracking spell you know.")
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
