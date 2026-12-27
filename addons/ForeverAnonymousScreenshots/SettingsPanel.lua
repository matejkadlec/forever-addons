local addonName, FAS = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Anonymous Screenshots. It looks like the pages of
-- the other Forever AddOns, a header and a titled card, but without "Settings for", Defaults, Import and Export: the
-- anonymous mode changes the account's own name settings, so both of its boxes are one for all characters.

local CreateFrame = CreateFrame
local ipairs = ipairs

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Anonymous Screenshots"
local CHILD_DESCRIPTION = "Hides names, player tooltips and the chat for a screenshot"
local NAME = "ForeverAnonymousScreenshotsSettings" -- the start of the controls' frame names

-- The page's geometry, as on the other AddOns' pages
local CARD_X = 12          -- the card from the page's edges
local CARD_Y = -64         -- its title under the header
local CARD_HEAD = 20       -- its title above its box
local PAD = 12             -- inside the card, above its first row and under its last
local CHECK_ROW = 32       -- a checkbox's row
local CHECK_SIZE = 28
local INDENT = 24          -- a setting that belongs to the one above it
-- One size up from the game's usual 12 px: normal, title, greyed
local FONT, FONT_TITLE, FONT_OFF = "GameFontHighlightMed2", "GameFontNormalMed2", "GameFontDisableMed2"
-- The card's background: the tooltip's thin border on a dark, see-through ground
local CARD_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 }
}

local ANONYMOUS = "Anonymous mode"

-- The page's checkboxes. Why(): why one does not count now, nil while it does
local CHECKS = {
    {
        name = "anonMode", label = ANONYMOUS, default = "Off",
        tip = "Hides player, pet and guild names, friendly players' nameplates, player tooltips and the chat windows. Off: your "
            .. "name settings are back as they were. One switch for all characters. Also /fas or a key (Options > "
            .. "Keybindings). Names still hidden with it off: /fas reset.",
        Why = function() return nil end,
        Get = function() return FAS.GetSaved().anonMode end,
        Set = function(isOn) FAS.SetAnonymousMode(isOn) end
    },
    {
        name = "anonHideChat", label = "Also hide the chat windows", default = "On", indent = INDENT,
        tip = "Off: anonymous mode leaves the chat windows alone, so it can stay on while you play or record; the names in the "
            .. "chat can be read then. One switch for all characters.",
        Why = function() return not FAS.GetSaved().anonMode and "Needs \"" .. ANONYMOUS .. "\"." or nil end,
        Get = function() return FAS.GetSaved().anonHideChat end,
        Set = function(isOn) FAS.SetAnonymousHideChat(isOn) end
    }
}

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
        FAS.PrintError("open settings. Not available in combat")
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

-- A checkbox's tooltip, also while it is greyed: its label, what it does, its default and why it does not count now
local function AddTip(checkbox, def)
    checkbox:HookScript("OnEnter", function(owner)
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(def.label)
        GameTooltip:AddLine(def.tip, 1, 1, 1, true)
        GameTooltip:AddLine("Default: " .. def.default, 1, 0.82, 0)
        local reason = def.Why()
        if reason then
            GameTooltip:AddLine(reason, 0.5, 0.5, 0.5, true)
        end
        GameTooltip:Show()
    end)
    checkbox:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    if checkbox.SetMotionScriptsWhileDisabled then
        checkbox:SetMotionScriptsWhileDisabled(true)
    end
end

local function BuildHeader(panel)
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText(FAS.ADDON_FULL_NAME)
    local version = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version") or "?"))
    local description = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    description:SetPoint("TOPLEFT", panel, "TOPLEFT", 17, -38)
    description:SetText(CHILD_DESCRIPTION)
end

-- The one card with both checkboxes
local function BuildCard(panel)
    local header = panel:CreateFontString(nil, "ARTWORK", FONT_TITLE)
    header:SetPoint("TOPLEFT", panel, "TOPLEFT", CARD_X + 4, CARD_Y)
    header:SetText("Screenshots")
    local box = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    box:SetPoint("TOPLEFT", panel, "TOPLEFT", CARD_X, CARD_Y - CARD_HEAD)
    box:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -CARD_X, CARD_Y - CARD_HEAD)
    box:SetHeight(2 * PAD + #CHECKS * CHECK_ROW)
    if box.SetBackdrop then
        box:SetBackdrop(CARD_BACKDROP)
        box:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4)
    end

    for index, def in ipairs(CHECKS) do
        local checkbox = CreateFrame("CheckButton", NAME .. def.name, box, "UICheckButtonTemplate")
        checkbox:SetSize(CHECK_SIZE, CHECK_SIZE)
        checkbox:SetPoint("TOPLEFT", box, "TOPLEFT", 10 + (def.indent or 0), -PAD - (index - 1) * CHECK_ROW)
        checkbox.Text:SetFontObject(FONT)
        checkbox.Text:SetText(def.label)
        -- the label belongs to the box: a click on it switches it, the mouse over it shows the tooltip
        checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - 6, 0, 0)
        checkbox:SetScript("OnClick", function(self)
            def.Set(self:GetChecked() and true or false)
        end)
        AddTip(checkbox, def)
        def.checkbox = checkbox
    end
end

-- Put the saved values into the checkboxes and grey the one that does not count now
local function RefreshSettingsPanel()
    for _, def in ipairs(CHECKS) do
        local isOn = def.Why() == nil
        def.checkbox:SetChecked(def.Get())
        def.checkbox:SetEnabled(isOn)
        def.checkbox.Text:SetFontObject(isOn and FONT or FONT_OFF)
    end
end

-- Build the panel and register it under "Jim's Forever AddOns"
function FAS.RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    local panel = CreateFrame("Frame", "ForeverAnonymousScreenshotsSettingsPanel")
    BuildHeader(panel)
    BuildCard(panel)

    -- optional Settings callbacks: refresh when shown; the game's own "Defaults" leaves the mode alone
    panel.OnRefresh = RefreshSettingsPanel
    panel.OnDefault = RefreshSettingsPanel
    panel:SetScript("OnShow", RefreshSettingsPanel)

    local parentPanel = EnsureForeverAddOnsCategory()
    FAS.settingsCategory = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, panel, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, FAS.settingsCategory)

    FAS.RefreshSettingsPanel = RefreshSettingsPanel
    RefreshSettingsPanel()
end

-- Open this AddOn's settings panel (/fas options)
function FAS.OpenSettings()
    OpenCategory(FAS.settingsCategory)
end
