local _, FM = ...

-- The search of the settings page (FRV-1354): the box in the header and the list of results in the place of the tab's content.
-- What is found and in which order: Index.lua. Blizzard's own box above the options knows only settings registered with the
-- client, none of a canvas page
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local CreateFrame = CreateFrame
local math_max = math.max
local math_min = math.min
local type = type
local ipairs = ipairs

local SP = FM.SettingsParts

local LEAST = 2        -- letters from which on it searches
local ROW_H = 24       -- a result
local LINE_H = 40      -- with the line under it
local HEAD_H = 30      -- "In the marketplace"
local LIT = 2          -- seconds a setting's row stays lit after a click on its result
local box, list, light -- the box, the list's frame, the light on a row
local results = {}     -- what the list shows: { entry, line }, { head } or { none }
local words = {}       -- what it was searched for
local searched         -- the text of these results
local litCount = 0

local function Size(value)
    return type(value) == "number" and value or 0
end

---------------------------------------------------------------- a click on a result

-- The row of an entry lit for a moment
local function LightUp(e)
    if not light then
        light = CreateFrame("Frame", nil, SP.page)
        light.art = light:CreateTexture(nil, "BACKGROUND")
        light.art:SetAllPoints(light)
        light.art:SetColorTexture(1, 0.82, 0, 0.3)
    end
    light:SetParent(e.box)
    light:ClearAllPoints()
    light:SetPoint("TOPLEFT", e.box, "TOPLEFT", e.x or 5, e.y)
    if e.wide then
        light:SetWidth(e.wide)
    else
        light:SetPoint("TOPRIGHT", e.box, "TOPRIGHT", -5, e.y)
    end
    light:SetHeight(e.high)
    light:Show()
    litCount = litCount + 1
    local mine = litCount
    C_Timer.After(LIT, function() if mine == litCount then light:Hide() end end)
end

-- The entry's row in the middle of its tab, or as near as the tab scrolls
local function ScrollTo(e)
    local scroll, content = e.tab.scroll, e.tab.content
    local room = Size(scroll:GetHeight())
    local most = math_max(0, Size(content:GetHeight()) - room)
    scroll:SetVerticalScroll(math_max(0, math_min(most, -e.top - (room - e.high) / 2)))
end

local function Open(e)
    GameTooltip:Hide()
    if e.market then
        FM.OpenTableAt(e.market, e.filters)
        return
    end
    SP.ShowTab(e.tab.index)
    ScrollTo(e)
    C_Timer.After(0, function() if not SP.ResultsShown() then ScrollTo(e) end end) -- a tab first shown now has its size then
    LightUp(e)
end
FM.SettingsResultOpen = Open -- for the tests

---------------------------------------------------------------- the list

-- Greyed as on its tab
local function Greyed(e)
    if e.market then return not FM.PartEnabled("market") end
    return SP.greyed[e.controls[1]] == true
end

local function MakeRow(row)
    row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.label:SetWordWrap(false)
    row.path = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.path:SetPoint("TOPLEFT", row.label, "TOPRIGHT", 10, -2)
    row.path:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -8)
    row.path:SetJustifyH("LEFT")
    row.path:SetWordWrap(false)
    row.line = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.line:SetPoint("TOPLEFT", row, "TOPLEFT", 20, -23)
    row.line:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -23)
    row.line:SetJustifyH("LEFT")
    row.line:SetWordWrap(false)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:SetScript("OnClick", function(self) -- guide: settings.search
        if self.entry then Open(self.entry) end
    end)
    row:SetScript("OnEnter", function(self)
        local e = self.entry
        if e then SP.ShowTip(self, nil, e.title or e.label, e.tip, e.note) end
    end)
    row:SetScript("OnLeave", SP.HideTip)
end

local function FillRow(row, result)
    if not row.label then MakeRow(row) end
    local e = result.entry
    row.entry = e
    row:EnableMouse(e ~= nil)
    row.label:ClearAllPoints()
    row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 8, e and -6 or -12)
    row.label:SetFontObject(result.head and "GameFontNormal" or (result.none or Greyed(e)) and "GameFontDisable" or "GameFontHighlight")
    row.label:SetText(e and SP.Highlight(e.shown[1], words) or result.head or result.none)
    row.path:SetText(e and SP.Highlight(e.path, words) or "")
    row.line:SetText(result.line and SP.Highlight(result.line, words) or "")
end
FM.SettingsResultFill = FillRow -- for the tests

-- keep: the same results once more, where the list stands
local function Draw(keep)
    if list.scrolls and CreateDataProvider then
        list.scrolls:SetDataProvider(CreateDataProvider(results), keep and ScrollBoxConstants.RetainScrollPosition or nil)
    end
end

local function CreateList()
    list = CreateFrame("Frame", nil, SP.page)
    list:SetPoint("TOPLEFT", SP.page, "TOPLEFT", SP.GROUP_X, SP.CONTENT_TOP - 4)
    list:SetPoint("BOTTOMRIGHT", SP.page, "BOTTOMRIGHT", -24, 6)
    list:Hide()
    if not (CreateScrollBoxListLinearView and ScrollUtil) then return end
    local scrolls = CreateFrame("Frame", nil, list, "WowScrollBoxList")
    scrolls:SetAllPoints(list)
    local bar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", scrolls, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", scrolls, "BOTTOMRIGHT", 4, 0)
    bar:SetHideIfUnscrollable(true)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtentCalculator(function(_, result)
        return result.line and LINE_H or result.entry and ROW_H or HEAD_H
    end)
    view:SetElementInitializer("Button", FillRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrolls, bar, view)
    list.scrolls = scrolls
end

function SP.ResultsShown()
    return list ~= nil and list:IsShown()
end

-- The list away; Panel.lua ShowTab then shows a tab
function SP.ResultsHide()
    if SP.ResultsShown() then
        GameTooltip:Hide()
        list:Hide()
    end
end

-- The results of a text in the place of the tab's content, no tab selected
local function ShowResults(text)
    local same = text == searched
    if not same then
        searched, words = text, SP.SearchWords(text)
        local page, market = SP.Search(words)
        results = page
        if market[1] then
            results[#results + 1] = { head = "In the marketplace" }
            for _, result in ipairs(market) do results[#results + 1] = result end
        end
        if not results[1] then results[1] = { none = "No setting found for \"" .. text .. "\"" } end
    end
    if light then light:Hide() end
    for _, tab in ipairs(SP.tabs) do tab.scroll:Hide() end
    if PanelTemplates_SetTab then PanelTemplates_SetTab(SP.page, 0) end
    list:Show()
    Draw(same)
end

-- Something on the page changed while the results show: what is greyed follows (Widgets.lua Refresh)
function SP.ResultsFollow()
    if SP.ResultsShown() then Draw(true) end
end

-- What the list shows now, nil while it is away (the tests)
function FM.SettingsResults()
    return SP.ResultsShown() and results or nil
end

---------------------------------------------------------------- the box

-- The text as it stands now: the results from two letters on, else the tab shown before
local function Follow()
    local text = (box:GetText() or ""):match("^%s*(.-)%s*$")
    if #text >= LEAST then
        ShowResults(text)
    elseif SP.ResultsShown() then
        SP.ShowTab()
    end
end

-- The page left: the box is empty when it is opened again, and the texts are read anew
local function Forget()
    box:SetText("")
    box:ClearFocus()
    if SP.ResultsShown() then SP.ShowTab() end
    searched = nil
    SP.IndexForget()
    if FM.TableDrop then FM.TableDrop() end -- (a result opened the marketplace above the options)
end

-- The box in the row of the description, under Defaults and Settings scope (Panel.lua calls it once)
function SP.CreateSearch()
    CreateList()
    box = CreateFrame("EditBox", "ForeverMarketSettingsSearch", SP.page, "SearchBoxTemplate")
    box:SetSize(200, 20)
    box:SetPoint("TOPRIGHT", SP.page, "TOPRIGHT", -16, -38)
    box:SetAutoFocus(false)
    if type(box.Instructions) == "table" then box.Instructions:SetText("Search settings") end
    box:HookScript("OnTextChanged", function()
        -- (the client tells of a text a frame later: one that Esc or the page's end emptied has been followed already)
        if (box:GetText() or "") ~= "" or SP.ResultsShown() then Follow() end
    end)
    -- the text stays after a click on a result: a click on the box brings its list back
    box:HookScript("OnMouseDown", function() if not SP.ResultsShown() then Follow() end end) -- guide: settings.search
    box:SetScript("OnEscapePressed", function(self) -- guide: settings.search
        self:SetText("")
        self:ClearFocus()
        Follow()
    end)
    SP.page:HookScript("OnHide", Forget)
end
