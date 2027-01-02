local _, FM = ...

-- The settings page itself: its place in the game's options, the header, the tab row and the scroll frames, and the gear that
-- opens it (FM.SettingsGear)
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local CreateFrame = CreateFrame
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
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
local tabs = {} -- per tab: { index, name, button, scroll, content, y }
local current = 1 -- the tab shown: the one used last, for the session (FRV-255)

---------------------------------------------------------------- the row of tabs (FRV-1341)
-- The tabs sit in a scroll frame of their own. Where they are wider than the page, an arrow at each end and the mouse wheel
-- over the row move it by one tab, and the one chosen is scrolled into view; where all fit, no arrow and no scrolling

local STRIP_X, STRIP_Y = 10, -58  -- from the page's top left corner
local TAB_START = 4               -- the first tab in the row: its art starts 3 px left of it
local TAB_END = 9                 -- past the last one: the selected tab's art ends 8 px right of it
local TAB_GAP = 3                 -- PanelTemplates_AnchorTabs'
local ARROW = 22
local PEEK = 16                   -- what shows of the next tab beside one that was scrolled to: there are more
local strip = { offset = 0 }      -- frame, row, left, right (the arrows), offset (px scrolled), most, room, places

local function Width(frame)
    local w = frame:GetWidth()
    return type(w) == "number" and w or 0
end

-- Where each tab stands in the row ({ left, right }), and the row's whole width
local function TabPlaces()
    local places, x = {}, TAB_START
    for i, tab in ipairs(tabs) do
        places[i] = { x, x + Width(tab.button) }
        x = places[i][2] + TAB_GAP
    end
    return places, x - TAB_GAP + TAB_END
end

local function ScrollTabs(offset)
    strip.offset = math_max(0, math_min(strip.most, offset))
    strip.frame:SetHorizontalScroll(strip.offset)
    strip.left:SetEnabled(strip.offset > 0.5)
    strip.right:SetEnabled(strip.offset < strip.most - 0.5)
end

-- One tab further: -1 to the left, 1 to the right
local function StepTabs(by)
    if strip.most <= 0 then return end
    local target = by > 0 and strip.most or 0
    for i = 1, #strip.places do
        local at = math_max(0, strip.places[i][1] - PEEK)
        if by > 0 and at > strip.offset + 0.5 then
            target = at
            break
        elseif by < 0 and at < strip.offset - 0.5 then
            target = at
        end
    end
    ScrollTabs(target)
end

-- The row at the page's width now: the arrows while the tabs do not fit, the one shown in view
local function LayoutTabs()
    if not strip.frame then return end
    local page, whole = Width(SP.page), nil
    strip.places, whole = TabPlaces()
    local room = page - 2 * STRIP_X
    local scrolls = page > 0 and whole > room
    local side = scrolls and ARROW + 2 or 0
    strip.room = room - 2 * side
    strip.most = scrolls and whole - strip.room or 0
    strip.frame:ClearAllPoints()
    strip.frame:SetPoint("TOPLEFT", SP.page, "TOPLEFT", STRIP_X + side, STRIP_Y)
    strip.frame:SetPoint("BOTTOMRIGHT", SP.page, "TOPRIGHT", -STRIP_X - side, CONTENT_TOP)
    strip.row:SetSize(math_max(whole, 1), STRIP_Y - CONTENT_TOP)
    strip.left:SetShown(scrolls)
    strip.right:SetShown(scrolls)
    local place, offset = strip.places[current], strip.offset
    if place then
        offset = math_max(offset, place[2] + PEEK - strip.room)
        offset = math_min(offset, place[1] - PEEK)
    end
    ScrollTabs(offset)
end

local function Arrow(side, by)
    local arrow = CreateFrame("Button", nil, SP.page)
    arrow:SetSize(ARROW, ARROW)
    arrow:SetPoint("TOP" .. side, SP.page, "TOP" .. side, side == "LEFT" and STRIP_X - 2 or 2 - STRIP_X, STRIP_Y - 7)
    local art = "Interface\\Buttons\\UI-SpellbookIcon-" .. (by < 0 and "PrevPage" or "NextPage")
    arrow:SetNormalTexture(art .. "-Up")
    arrow:SetPushedTexture(art .. "-Down")
    arrow:SetDisabledTexture(art .. "-Disabled")
    arrow:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    arrow:SetScript("OnClick", function()
        if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
        StepTabs(by)
    end)
    arrow:Hide()
    return arrow
end

-- The row's frames; the tabs' buttons are made in strip.row
local function CreateStrip()
    strip.frame = CreateFrame("ScrollFrame", "ForeverMarketSettingsTabRow", SP.page)
    strip.row = CreateFrame("Frame", nil, strip.frame)
    strip.frame:SetScrollChild(strip.row)
    strip.frame:SetPoint("TOPLEFT", SP.page, "TOPLEFT", STRIP_X, STRIP_Y)
    strip.frame:EnableMouseWheel(true)
    strip.frame:SetScript("OnMouseWheel", function(_, delta) StepTabs(delta > 0 and -1 or 1) end) -- guide: settings.tabs
    strip.left, strip.right = Arrow("LEFT", -1), Arrow("RIGHT", 1)
end
FM.SettingsTabRow = strip -- for the tests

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
    if index == nil then index = current end -- the one shown before the search's results
    if not tabs[index] then index = 1 end
    SP.ResultsHide()
    current = index
    for i, tab in ipairs(tabs) do tab.scroll:SetShown(i == index) end
    if PanelTemplates_SetTab then PanelTemplates_SetTab(SP.page, index) end
    LayoutTabs()
    RefreshInputsLater()
    SP.ShowSavedSize()
end
FM.SettingsShowTab = ShowTab -- for the tests
SP.ShowTab, SP.tabs = ShowTab, tabs -- (the search, Search.lua)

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
                    if FM.ItemListShown then FM.ItemListShown() end -- (a list of items open in its dialog)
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
    CreateStrip()
    for i, name in ipairs(TAB_NAMES) do
        local button = CreateFrame("Button", "ForeverMarketSettingsTab" .. i, strip.row, "PanelTopTabButtonTemplate")
        if type(SP.page.Tabs) ~= "table" then SP.page.Tabs = {} end
        if SP.page.Tabs[#SP.page.Tabs] ~= button then SP.page.Tabs[#SP.page.Tabs + 1] = button end -- a client without the parentArray
        button:SetID(i)
        button:SetText(name)
        button.tabIndex = i
        button:SetScript("OnClick", function(self)
            if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            ShowTab(self.tabIndex)
        end)
        if i == 1 then button:SetPoint("TOPLEFT", strip.row, "TOPLEFT", TAB_START, 0) end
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
        tabs[i] = { index = i, name = name, button = button, scroll = scroll, content = content, y = FIRST_HEAD_Y }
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
        -- down to its last group's box: with the gap under it Picks had a scroll bar over nothing (FRV-1087)
        tab.content:SetHeight(math_floor(-tab.y - SP.GROUP_GAP + 0.5))
    end
    SP.CreateSearch()
    ShowTab(current)

    SP.page:SetScript("OnShow", function()
        Refresh()
        RefreshInputsLater()
        -- the tabs have their width once they have shown (their template sizes them to their text then)
        LayoutTabs()
        C_Timer.After(0, LayoutTabs)
    end)
    SP.page:HookScript("OnSizeChanged", LayoutTabs)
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
