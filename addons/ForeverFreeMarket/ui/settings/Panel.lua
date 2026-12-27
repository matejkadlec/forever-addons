local _, FM = ...

-- The settings page itself: its place in the game's options, the header, the tab row and the scroll frames, and the gear that
-- opens it (FM.SettingsGear)
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local CreateFrame = CreateFrame
local math_floor = math.floor
local type = type
local ipairs = ipairs

local SP = FM.SettingsParts
local CONTENT_W, CONTENT_TOP, LINE_ABOVE, FIRST_HEAD_Y = SP.CONTENT_W, SP.CONTENT_TOP, SP.LINE_ABOVE, SP.FIRST_HEAD_Y
local inputs, dropdowns, pageKeys, SCOPE_CHOICES = SP.inputs, SP.dropdowns, SP.pageKeys, SP.SCOPE_CHOICES
local SCOPE_TIP, SCOPE_KEPT = SP.SCOPE_TIP, SP.SCOPE_KEPT
local Refresh, RefreshInputsLater, ShowTip, HideTip = SP.Refresh, SP.RefreshInputsLater, SP.ShowTip, SP.HideTip
local HookTip = SP.HookTip
local TAB_NAMES, BUILD = SP.TAB_NAMES, SP.BUILD

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Free Market"
local CHILD_DESCRIPTION = "Auction House logger, marketplace and sniper"
local tabs = {} -- per tab: { name, button, scroll, content, y }
local current = 1 -- the tab shown: the one used last, for the session (FRV-255)

local function GetCategoryID(category)
    if not category then return nil end
    return (category.GetID and category:GetID()) or category.ID
end

local function OpenCategory(category)
    if InCombatLockdown() then
        FM.PrintError("Failed to open the settings: they cannot be opened in combat.")
        return
    end
    if Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(GetCategoryID(category))
    end
end

-- Same shared parent page as ForeverMapTweaks (created by whichever Forever AddOn loads first)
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


-- The tab shown: its scroll frame, its button selected (PanelTemplates_SetTab); its inputs filled once more a frame
-- later (FRV-251: a box filled while hidden may show nothing)
local function ShowTab(index)
    if not tabs[index] then index = 1 end
    current = index
    for i, tab in ipairs(tabs) do tab.scroll:SetShown(i == index) end
    if PanelTemplates_SetTab then PanelTemplates_SetTab(SP.page, index) end
    RefreshInputsLater()
end
FM.SettingsShowTab = ShowTab -- for the tests

-- The tab shown now, by name (the tests)
function FM.SettingsTab()
    return tabs[current] and tabs[current].name
end

-- Every setting of the page with its place ("Picks > Plan size"): what Defaults resets
function FM.SettingsPageKeys()
    return pageKeys
end

-- An input of the page by its setting ({ boxes, slider, Show }) and the page itself (the tests)
function FM.SettingsInputOf(settingKey)
    for _, input in ipairs(inputs) do
        if input.settingKey == settingKey then return input end
    end
    return nil
end

function FM.SettingsPage()
    return SP.page
end

-- "Settings scope [All characters]" at the header's top right, in place of the grey note of FRV-228 (FRV-254)
local function ScopeDropdown()
    local dd = CreateFrame("DropdownButton", nil, SP.page, "WowStyle1DropdownTemplate")
    dd:SetWidth(130)
    dd:SetPoint("TOPRIGHT", SP.page, "TOPRIGHT", -16, -12)
    local label = SP.page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("RIGHT", dd, "LEFT", -10, 0)
    label:SetText("Settings scope")
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return (FM.SettingsScope and FM.SettingsScope() or "all") == value end
            local function SetSelected(value)
                if FM.SetSettingsScope and FM.SetSettingsScope(value) then
                    -- every view of those values shows the other scope's at once, the plan with the next pass
                    if FM.RefreshTable then FM.RefreshTable() end
                    Refresh()
                end
            end
            for _, choice in ipairs(SCOPE_CHOICES) do root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value) end
        end)
    end
    HookTip(dd, "Settings scope", SCOPE_TIP, SCOPE_KEPT, "ANCHOR_LEFT")
    dropdowns[#dropdowns + 1] = dd
    return label
end

function FM.RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    SP.page = CreateFrame("Frame", "ForeverMarketSettingsPanel")
    if FM.LayerGuest then FM.LayerGuest(SP.page) end

    -- the header of every tab: the title with the version, the description, Defaults and Settings scope at the right
    local title = SP.page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", SP.page, "TOPLEFT", 16, -16)
    title:SetText("|cFFFF8000Forever|r Free Market |cFF0070DD[Core]|r")
    local version = SP.page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. (FM.GetVersion and FM.GetVersion() or "?"))
    local description = SP.page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("TOPLEFT", SP.page, "TOPLEFT", 18, -40)
    description:SetText(CHILD_DESCRIPTION)
    local scopeLabel = ScopeDropdown()
    -- canvas pages get no Blizzard "Defaults" button, so the page has its own (addons/AGENTS.md)
    local defaults = CreateFrame("Button", "ForeverMarketSettingsDefaults", SP.page, "UIPanelButtonTemplate")
    defaults:SetSize(90, 22)
    defaults:SetPoint("RIGHT", scopeLabel, "LEFT", -16, 0)
    defaults:SetText("Defaults")
    defaults:SetScript("OnClick", function() FM.AskSettingsDefaults(SP.page, FM.SettingsTab()) end) -- ui/SettingsDefaults.lua
    defaults:SetScript("OnEnter", function(self)
        ShowTip(self, nil, "Defaults", "Asks what goes back to its default: the settings of this tab or of every tab, and if you like what is set in the windows. Enable marketplace, Enable sniper, Share market data and the Settings scope stay; a chat line offers Undo.")
    end)
    defaults:SetScript("OnLeave", HideTip)

    -- Blizzard's top tabs (PanelTopTabButtonTemplate, the macro window's) under the header, 3 px apart
    -- (PanelTemplates_AnchorTabs); the template puts each into page.Tabs (parentArray "Tabs")
    for i, name in ipairs(TAB_NAMES) do
        local button = CreateFrame("Button", "ForeverMarketSettingsTab" .. i, SP.page, "PanelTopTabButtonTemplate")
        if type(SP.page.Tabs) ~= "table" then SP.page.Tabs = {} end
        if SP.page.Tabs[#SP.page.Tabs] ~= button then SP.page.Tabs[#SP.page.Tabs + 1] = button end -- a client without the parentArray
        button:SetID(i)
        button:SetText(name)
        button.tabIndex = i
        button:SetScript("OnClick", function(self)
            if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            ShowTab(self.tabIndex)
        end)
        if i == 1 then button:SetPoint("TOPLEFT", SP.page, "TOPLEFT", 14, -58) end
        -- each tab scrolls on its own (FRV-145: the page outgrew the settings area of about 600 px; FRV-255 one per tab)
        local scroll = CreateFrame("ScrollFrame", "ForeverMarketSettingsScroll" .. i, SP.page, "ScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", SP.page, "TOPLEFT", 0, CONTENT_TOP)
        scroll:SetPoint("BOTTOMRIGHT", SP.page, "BOTTOMRIGHT", -16, 4)
        local bar = scroll.ScrollBar
        if type(bar) == "table" and bar.SetHideIfUnscrollable then bar:SetHideIfUnscrollable(true) end
        local content = CreateFrame("Frame", "ForeverMarketSettingsContent" .. i, scroll)
        content:SetSize(CONTENT_W, 1)
        scroll:SetScrollChild(content)
        scroll:SetScript("OnSizeChanged", function(_, width)
            if type(width) == "number" and width > 0 then content:SetWidth(width) end
        end)
        tabs[i] = { name = name, button = button, scroll = scroll, content = content, y = FIRST_HEAD_Y }
    end
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(SP.page, #TAB_NAMES) end
    -- a thin line under the tabs, where the selected one joins the page
    local line = SP.page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", SP.page, "TOPLEFT", 12, CONTENT_TOP + LINE_ABOVE + 1)
    line:SetPoint("TOPRIGHT", SP.page, "TOPRIGHT", -12, CONTENT_TOP + LINE_ABOVE + 1)

    for _, tab in ipairs(tabs) do
        BUILD[tab.name](tab)
        tab.content:SetHeight(math_floor(-tab.y + 8))
    end
    ShowTab(current)

    SP.page:SetScript("OnShow", function()
        Refresh()
        RefreshInputsLater()
    end)
    -- Settings' own callbacks: its "Restore All Defaults" (asked there already: every tab, nothing of the windows, with
    -- the same Undo, FRV-601) and a refresh when the page is shown
    SP.page.OnDefault = function() FM.ResetSettings(nil, false) end
    SP.page.OnRefresh = Refresh

    local parentPanel = EnsureForeverAddOnsCategory()
    FM.settingsCategory = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, SP.page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, FM.settingsCategory)
    Refresh()
end

-- The page on a tab by its name, else on the one used last (the market table's gear, FRV-249, and /ffm options)
function FM.OpenSettings(tabName)
    if not FM.settingsCategory then return end
    for i, name in ipairs(TAB_NAMES) do
        if name == tabName and tabs[i] then ShowTab(i) end
    end
    OpenCategory(FM.settingsCategory)
end

-- The gear of a window's title bar, left of its X: it opens the page (on tabName, nil: the tab used last). which =
-- "market" or "sniper", the window's priority. The same size and height as the X, over the frame's edge like it, 2 px
-- apart; a gold gear (the quest log's settings gear, questlog-icon-setting) on Blizzard's grey square button
-- (SquareIconButtonTemplate's UI-SquareButton textures), pushed and highlighted like that template. Its tooltip is the
-- window's
function FM.SettingsGear(f, which, tabName)
    local close = f.CloseButton
    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(close and close:GetWidth() or 24, close and close:GetHeight() or 24)
    if close then
        gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
        gear:SetFrameLevel(close:GetFrameLevel())
    else
        gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, 2)
    end
    gear:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
    gear:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetAtlas("questlog-icon-setting")
    gear.icon:SetSize(16, 16)
    gear.icon:SetPoint("CENTER", 0, 0)
    gear:SetScript("OnMouseDown", function(self) self.icon:SetPoint("CENTER", -1, -1) end)
    gear:SetScript("OnMouseUp", function(self) self.icon:SetPoint("CENTER", 0, 0) end)
    gear:SetScript("OnClick", function()
        -- Settings opens only from a click and never in combat (OpenCategory says so in the chat); with "Above all
        -- windows" the window would cover the settings (their HIGH strata, Blizzard_SettingsPanel.xml), so it closes
        if not InCombatLockdown() and FM.WindowPriority and FM.WindowPriority(which) == "anything" then f:Hide() end
        FM.OpenSettings(tabName)
    end)
    return gear
end
