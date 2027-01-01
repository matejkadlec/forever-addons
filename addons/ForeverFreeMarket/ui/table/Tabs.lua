local _, FM = ...

-- The tabs at the window's bottom edge: TABS and TAB_BY_ID, the strip's groups and colors (TAB_STRIP), which tabs
-- show (Settings > Tabs, FRV-330) and their size and font (FRV-332)
local T = FM.TableUI

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_max = math.max
local math_min = math.min
local string_format = string.format

local W, view = T.W, T.view
local CRAFT_COLUMNS, FLIP_COLUMNS, FARM_COLUMNS = T.CRAFT_COLUMNS, T.FLIP_COLUMNS, T.FARM_COLUMNS
local PICK_COLUMNS, FAV_COLUMNS, LEARN_COLUMNS = T.PICK_COLUMNS, T.FAV_COLUMNS, T.LEARN_COLUMNS

-- The tabs in their order at the bottom edge (FRV-25), in three groups with a color each (FRV-329, TAB_STRIP.groups):
-- Market (Picks, Craft, Flip), Character (Learn, Farm, Upgrades), Overview (Profit, Items). The group Auction House (Buy, Sell,
-- Auctions) has no button here: ahPage, tabs of the Auction House window (FRV-806, FRV-808, ui/ah/). A new tab is one entry here with its group (the planned Invest tab,
-- FRV-322, goes into Market); Settings > Tabs hides any of them (FRV-330). Until 1.88 fourteen tabs in six groups: the
-- Vendor tab's rows are Flip's Vendor flips (FRV-327), Favorites, Watchlist and Ignored are lists of Items (FRV-328)
local TABS = {}
if FM.PICKS_READY then
    -- the icon is part of the Pick cell (after the rank), the default sort is the rank
    TABS[#TABS + 1] = { id = "picks", label = "Picks", columns = PICK_COLUMNS, data = "picks", picks = true, group = "market",
        inlineIcon = true, defaultSort = { { 1, false } } }
end
TABS[#TABS + 1] = { id = "latest", label = "Craft", columns = CRAFT_COLUMNS, data = "crafts", crafts = true, group = "market",
    defaultSort = { { 3, true } } } -- PPD, profit per day (FRV-1144)
TABS[#TABS + 1] = { id = "flips", label = "Flip", columns = FLIP_COLUMNS, data = "flips", group = "market" }
-- lists and searches with live prices that stay while you buy (FRV-97, ui/buy/; the listings panel right of its
-- list, the bar under both); its rows sort within their groups. No tab of this window: ahPage, the page "Buying" of the
-- Auction House window (FRV-806, ui/ah/)
TABS[#TABS + 1] = { id = "buy", label = "Buying", columns = FM.BUY_COLUMNS, buy = true, group = "ah", ahPage = true,
    defaultSort = { { 1, false } } }
-- what you hold with a price to list at, posted from the table (FRV-50, ui/sell/; the post bar under its list)
TABS[#TABS + 1] = { id = "sell", label = "Selling", columns = FM.SELL_COLUMNS, sell = true, group = "ah", ahPage = true,
    defaultSort = { { 5, true } } } -- You get, largest first
-- your auctions of this character: running, sold and ended ones with Undercut and Ahead (FRV-136, ui/Auctions.lua)
TABS[#TABS + 1] = { id = "auctions", label = "Cancelling", columns = FM.AUCTIONS_COLUMNS, auctions = true, group = "ah",
    ahPage = true, defaultSort = { { 2, true } }, sortVersion = 2 } -- Time left: running ones first, the longest first, then the ended ones
-- sorted by PPD, the most profit per day first, then the lowest skill (FRV-1144; PPH until 1.230, FRV-361; PPG until 1.99.5,
-- sortVersion 1 drops a sort saved before once)
TABS[#TABS + 1] = { id = "learn", label = "Learn", columns = LEARN_COLUMNS, data = "learn", learn = true, group = "character",
    defaultSort = { { 6, true }, { 3, false } }, sortVersion = 1 }
TABS[#TABS + 1] = { id = "farm", label = "Farm", columns = FARM_COLUMNS, farm = true, group = "character" }
-- gear on the AH that beats what you wear, scored by Pawn (FRV-203)
TABS[#TABS + 1] = { id = "upgrades", label = "Upgrades", columns = FM.UPGRADE_COLUMNS, upgrades = true, group = "character" }
TABS[#TABS + 1] = { id = "perf", label = "Profit", columns = {}, graph = true, group = "overview" } -- no table: a graph
-- every item with prices, to look one up by name (FRV-77, ui/Database.lua: "Database" until 1.88), sorted by name by
-- default; its dropdown shows your Watchlist, Favorites or Ignored items instead (FRV-328, its id stays "database")
TABS[#TABS + 1] = { id = "database", label = "Items", columns = FM.DATABASE_COLUMNS, database = true, group = "overview" }
-- The tab strip under the window (FRV-25): Blizzard's PanelTabButtonTemplate as under the Auction House and the
-- battleground scoreboard (Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml / .lua on forever), the first tab at
-- x 11, 2 px up into the window's bottom edge (the character frame's tabs). A group's tabs are one piece (FRV-333: no
-- gap between them, no tab edge where they meet, a thin line there, Join); between two groups gap (the 3 px of
-- PanelTemplates_AnchorTabs) plus groupGap. Layout measures every tab shown with its text; while the row is wider than the window
-- it first narrows the group gaps (down to minGap), then every tab's padding (down to minPadding): never a second row
-- or a shorter label. hang = how far the tabs reach below the window, for the clamp to the screen. groups: their order,
-- the name Settings > Tabs shows and the color of their tabs (FRV-329: gold, green, purple; never orange or red,
-- which this window uses for warnings), a label in it and its art tinted toward it (Paint)
local TAB_STRIP = { x = 11, y = 2, gap = 3, groupGap = 14, minGap = 4, minPadding = -8, hang = 32,
    groups = {
        { id = "market", name = "Market", color = { 1, 0.82, 0 } },
        { id = "character", name = "Character", color = { 0.40, 0.90, 0.40 } },
        { id = "overview", name = "Overview", color = { 0.80, 0.55, 1 } },
    },
    -- Tab size and Font size (FRV-332, Settings > Tabs > Tab buttons): five steps of one table. A tab size is the
    -- template's tab at its scale (SetScale: its height 32, its side padding 20, its art and its label's offset grow
    -- together); a font size is the label's size in pixels on the screen (the font file of the template's
    -- GameFontNormalSmall). Medium is the look until 1.90 (scale 1, the template's 10 px)
    sizes = {
        { id = "tiny", name = "Tiny", scale = 0.75, font = 8 },
        { id = "small", name = "Small", scale = 0.85, font = 9 },
        { id = "medium", name = "Medium", scale = 1, font = 10 },
        { id = "large", name = "Large", scale = 1.15, font = 12 },
        { id = "giant", name = "Giant", scale = 1.3, font = 16 },
    },
    defaultSize = 3,
    -- The room a Medium tab has for its label, measured from the art (uiframe-tab-left, _uiframe-tab-center: 36 px high,
    -- the body down to its bottom border at 25 px): its top 2 px are under the window's edge and the label is centered
    -- 14 px down, so it may reach 10 px below its center and as far above: 20 px, times a tab size's scale. A font fits
    -- when it leaves fontMargin above and below (Medium holds Giant, Small holds up to Large, Tiny up to Large)
    labelRoom = 20, fontMargin = 1,
    -- the narrowest a tab gets (PanelTemplates_TabResize's minimum: uiframe-tab-left 35 + uiframe-tab-right 37 px) and
    -- the template's own side padding (TAB_SIDES_PADDING), both at a tab size's scale
    side = 72, sidePadding = 20 }
-- Every group of tabs, the Auction House window's too, as Settings > Tabs and > Tooltips and the help page list them
local GROUPS = { TAB_STRIP.groups[1], { id = "ah", name = "Auction House", color = { 0.40, 0.72, 1 } }, TAB_STRIP.groups[2],
    TAB_STRIP.groups[3] }
local TAB_BY_ID = {}
for _, t in ipairs(TABS) do TAB_BY_ID[t.id] = t end
-- Items' lists (FRV-328): Watchlist (FRV-146, ui/Watch.lua), Favorites and Ignored (FRV-83), each the tab it was until
-- 1.88 (its columns, rows, sort, search text, tooltips and right-click actions); no tab button of their own, CurrentTab
-- shows one while Items' dropdown names it (listOf: the tab that holds it)
TAB_BY_ID.watch = { id = "watch", label = "Watchlist", columns = FM.WATCH_COLUMNS, watch = true, listOf = "database",
    group = "overview" }
TAB_BY_ID.favs = { id = "favs", label = "Favorites", columns = FAV_COLUMNS, favs = true, listOf = "database", group = "overview" }
-- every ignored item, a table one to one like Favorites (until 1.30 a button that switched every tab to its ignored rows)
TAB_BY_ID.ignored = { id = "ignored", label = "Ignored", columns = FAV_COLUMNS, favs = true, ignored = true,
    listOf = "database", group = "overview" }
-- the Gear view of Favorites and Ignored (FRV-207, ui/Upgrades.lua): their gear with the Upgrades tab's columns, rows,
-- tooltips and clicks; no tab button of its own (CurrentTab shows it while the list's dropdown says Gear), a sort of its
-- own, the search of its list (gearOf)
TAB_BY_ID.favsGear = { id = "favsGear", gearOf = "favs", label = "Favorites", columns = FM.UPGRADE_COLUMNS, favs = true,
    upgrades = true, gearView = true, listOf = "database", group = "overview" }
TAB_BY_ID.ignoredGear = { id = "ignoredGear", gearOf = "ignored", label = "Ignored", columns = FM.UPGRADE_COLUMNS,
    favs = true, ignored = true, upgrades = true, gearView = true, listOf = "database", group = "overview" }
-- Learn's Level up list (FRV-539, ui/LevelUp.lua): the route to a skill, shown while Learn's dropdown names it; in the
-- route's order by default
TAB_BY_ID.levelup = { id = "levelup", label = "Level up", columns = FM.LEVEL_COLUMNS or {}, levelUp = true, listOf = "learn",
    group = "character", defaultSort = { { 1, false } } }

-- The tabs that have a button in the strip: every one but the pages of the Auction House window (FRV-806)
T.STRIP_TABS = {}
for _, t in ipairs(TABS) do
    if not t.ahPage then T.STRIP_TABS[#T.STRIP_TABS + 1] = t end
end

---------------------------------------------------------------- which tabs show (Settings > Tabs, FRV-330)
-- settings.tableTabs[id] = false hides a tab: every tab is on by default, the Settings scope covers it (FM.CHAR_SETTINGS).
-- At least one tab outside the Auction House group stays on: its last one cannot be turned off, and saved data with none
-- of them on (an older build, an edit by hand) reads Picks as on, Craft when Picks is not there. The AH group's tabs
-- are those of the Auction House window (FM.AHTabOn, core/Enable.lua).

-- The saved choices, a table (never nil)
function TAB_STRIP.Saved()
    local saved = FM.GetSettings().tableTabs
    return type(saved) == "table" and saved or {}
end

-- The tab that stands in when no tab outside the AH group is on in the saved data, else nil
function TAB_STRIP.Fallback(saved)
    for _, t in ipairs(TABS) do
        if not t.ahPage and saved[t.id] ~= false then return nil end
    end
    return TAB_BY_ID.picks and "picks" or "latest"
end

-- A tab of the strip (not a list of Items or a Gear view) by its id
function TAB_STRIP.Own(id)
    local tab = TAB_BY_ID[id]
    return (tab and not tab.listOf and not tab.gearView) and tab or nil
end

-- Checked in Settings > Tabs
function FM.TableTabChecked(id)
    if not TAB_STRIP.Own(id) then return false end
    local saved = TAB_STRIP.Saved()
    return saved[id] ~= false or TAB_STRIP.Fallback(saved) == id
end

-- Shown in the strip: checked; a tab of the Auction House window never
function FM.TableTabVisible(id)
    local tab = TAB_STRIP.Own(id)
    return tab ~= nil and not tab.ahPage and FM.TableTabChecked(id)
end

-- The last tab on outside the AH group: its checkbox stays checked (greyed, its tip says why)
function FM.TableTabLocked(id)
    local tab = TAB_STRIP.Own(id)
    if not tab or tab.ahPage or not FM.TableTabChecked(id) then return false end
    for _, t in ipairs(TABS) do
        if t.id ~= id and not t.ahPage and FM.TableTabChecked(t.id) then return false end
    end
    return true
end

-- Turns a tab on or off; the last one on outside the AH group is never turned off. True when something changed
function FM.SetTableTabChecked(id, on)
    on = on and true or false
    if not TAB_STRIP.Own(id) or FM.TableTabChecked(id) == on then return false end
    if not on and FM.TableTabLocked(id) then return false end
    local s = FM.GetSettings()
    if type(s.tableTabs) ~= "table" then s.tableTabs = {} end
    local saved = s.tableTabs
    -- saved data with none on outside the AH group: the tab that stood in for them is on for real from now on
    local fallback = TAB_STRIP.Fallback(saved)
    if fallback then saved[fallback] = nil end
    if on then saved[id] = nil else saved[id] = false end -- on is the default: nothing saved
    -- a tab more may make the chosen tab size too wide: it steps down to the largest that fits (FRV-332)
    if on then TAB_STRIP.Settle() end
    return true
end

-- The strip's groups in their order ({ id, name, color }); all: every group, the Auction House window's too. And a group's
-- tabs, for Settings > Tabs
function FM.TableTabGroups(all)
    return all and GROUPS or TAB_STRIP.groups
end
function FM.TableGroupTabs(groupId)
    local list = {}
    for _, t in ipairs(TABS) do
        if t.group == groupId then list[#list + 1] = t end
    end
    return list
end

-- A group's checkbox: checked while every tab of it is on
function FM.TableGroupChecked(groupId)
    local any = false
    for _, t in ipairs(FM.TableGroupTabs(groupId)) do
        if not FM.TableTabChecked(t.id) then return false end
        any = true
    end
    return any
end

-- Greyed while unchecking it would turn off the last tabs on outside the AH group (they are all in it)
function FM.TableGroupLocked(groupId)
    if not FM.TableGroupChecked(groupId) then return false end
    for _, t in ipairs(TABS) do
        if not t.ahPage and t.group ~= groupId and FM.TableTabChecked(t.id) then return false end
    end
    for _, t in ipairs(FM.TableGroupTabs(groupId)) do
        if not t.ahPage then return true end
    end
    return false
end

-- Turns every tab of a group on or off (never past the last tab on outside the AH group). True when something changed
function FM.SetTableGroupChecked(groupId, on)
    if not on and FM.TableGroupLocked(groupId) then return false end
    local changed = false
    for _, t in ipairs(FM.TableGroupTabs(groupId)) do
        if FM.SetTableTabChecked(t.id, on) then changed = true end
    end
    return changed
end

-- The first tab shown, the one a hidden tab gives way to
function TAB_STRIP.First()
    for _, t in ipairs(TABS) do
        if FM.TableTabVisible(t.id) then return t.id end
    end
    return TAB_BY_ID.picks and "picks" or "latest"
end

-- Every tab shown sized to its text with the padding that fits (PanelTemplates_TabResize; the template's own OnShow
-- and a display size change use f.tabPadding too) and anchored left to right, a hidden one (b.hidden, TAB_STRIP.Refresh)
-- left out: a group with no tab shown has no gap either (FRV-330). Every tab first takes the tab size and font in use
-- (FRV-332, TAB_STRIP.Apply): a tab's own width and its anchors' offsets are at its scale, the row's width and the gaps
-- on the window's. Returns the row's width, the group gap and the padding it took (the tests). Called when the window
-- is made and whenever the tabs shown, their size or their font change
function TAB_STRIP.Layout(f)
    local tabs = {}
    for _, b in ipairs(f.Tabs or {}) do
        if not b.hidden then tabs[#tabs + 1] = b end
    end
    if not PanelTemplates_TabResize or #tabs == 0 then return 0 end
    local scale = TAB_STRIP.Apply(f)
    local room = W - 2 * TAB_STRIP.x
    local breaks = 0
    for i = 2, #tabs do
        if tabs[i].group ~= tabs[i - 1].group then breaks = breaks + 1 end
    end
    local gap, padding, width = TAB_STRIP.groupGap, 0, 0
    for _ = 1, 32 do -- each pass narrows one step; bounded
        width = breaks * (TAB_STRIP.gap + gap) -- a group's tabs touch (FRV-333)
        for _, b in ipairs(tabs) do
            PanelTemplates_TabResize(b, padding)
            local w = b:GetWidth()
            width = width + ((type(w) == "number" and not FM.IsSecret(w)) and w * scale or 0)
        end
        if width <= room then break end
        if gap > TAB_STRIP.minGap and breaks > 0 then
            gap = math_max(TAB_STRIP.minGap, gap - math.ceil((width - room) / breaks))
        elseif padding > TAB_STRIP.minPadding then
            padding = math_max(TAB_STRIP.minPadding, padding - math.ceil((width - room) / #tabs))
        else
            break -- as narrow as it goes: the row may reach past the window's right edge
        end
    end
    f.tabPadding = padding
    for i, b in ipairs(tabs) do
        b:ClearAllPoints()
        local first = i == 1 or b.group ~= tabs[i - 1].group
        if i == 1 then
            b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", TAB_STRIP.x / scale, TAB_STRIP.y / scale)
        else
            -- the next tab of its group right against it, the first of a group after the gap
            b:SetPoint("TOPLEFT", tabs[i - 1], "TOPRIGHT", first and (TAB_STRIP.gap + gap) / scale or 0, 0)
        end
        TAB_STRIP.Join(b, first, i == #tabs or tabs[i + 1].group ~= b.group)
    end
    -- the row of tabs shown, for the guided tour's tabs step (ui/table/Frame.lua's f.tabZone, FRV-163)
    if f.tabZone then
        f.tabZone:ClearAllPoints()
        f.tabZone:SetPoint("TOPLEFT", tabs[1], "TOPLEFT")
        f.tabZone:SetPoint("BOTTOMRIGHT", tabs[#tabs], "BOTTOMRIGHT")
    end
    return width, gap, padding
end

-- A group's color ({ r, g, b }), nil for an unknown group
function TAB_STRIP.Color(groupId)
    for _, g in ipairs(TAB_STRIP.groups) do
        if g.id == groupId then return g.color end
    end
    return nil
end

-- One piece per group (FRV-333): a tab keeps its outer edge only at the group's ends (first: its left one, last: its
-- right one, each at the template's own alpha, kept at the first touch: the Highlight pieces are 0.4, review round 2
-- of PR 127); an inner edge (Left / Right with their Active and Highlight pieces) is set to alpha 0, which stays since
-- PanelTemplates_SelectTab / DeselectTab only show and hide them, and the tiled middle (Middle, MiddleActive) runs to
-- the button's edge there, so two tabs of a group meet without a gap. A thin line in the group's color (b.joinLine,
-- inside the tab, at its left edge) marks where it meets the tab before it. Called by Layout for every tab shown, so a
-- hidden tab's neighbors take the ends
function TAB_STRIP.Join(b, first, last)
    local function Edge(keys, on)
        for _, key in ipairs(keys) do
            local t = b[key]
            if t and t.SetAlpha then
                if t.joinAlpha == nil then
                    local a = t.GetAlpha and t:GetAlpha()
                    t.joinAlpha = (type(a) == "number" and not FM.IsSecret(a)) and a or 1
                end
                t:SetAlpha(on and t.joinAlpha or 0)
            end
        end
    end
    Edge({ "Left", "LeftActive", "LeftHighlight" }, first)
    Edge({ "Right", "RightActive", "RightHighlight" }, last)
    for _, set in ipairs({ { "Middle", "Left", "Right" }, { "MiddleActive", "LeftActive", "RightActive" } }) do
        local mid, left, right = b[set[1]], b[set[2]], b[set[3]]
        if mid and mid.ClearAllPoints and left and right then
            mid:ClearAllPoints()
            -- the template's anchors at an outer edge, the button's edge at an inner one
            if first then mid:SetPoint("TOPLEFT", left, "TOPRIGHT") else mid:SetPoint("TOPLEFT", b, "TOPLEFT") end
            if last then mid:SetPoint("TOPRIGHT", right, "TOPLEFT") else mid:SetPoint("TOPRIGHT", b, "TOPRIGHT") end
        end
    end
    if not b.joinLine and not first and b.CreateTexture then
        b.joinLine = b:CreateTexture(nil, "OVERLAY")
        b.joinLine:SetSize(1, 14)
        b.joinLine:SetPoint("LEFT", b, "LEFT", 0, 2) -- on the label's line (the template's text sits 2 px up)
    end
    if b.joinLine then
        local c = TAB_STRIP.Color(b.group) or { 1, 1, 1 }
        if b.joinLine.SetWidth then b.joinLine:SetWidth(1 / (TAB_STRIP.scale or 1)) end -- at the tab size's scale (FRV-332)
        b.joinLine:SetColorTexture(c[1], c[2], c[3], 0.6)
        b.joinLine:SetShown(not first)
    end
end

-- The tab shown is the selected one (PanelTemplates_SetTab), lit and as high as its group (Flat); Items also with a list
-- and in a Gear view (view.tab stays "database")
function TAB_STRIP.Select(f)
    local b = f.tabs[view.tab]
    local id = b and b:GetID()
    if id and PanelTemplates_SetTab then PanelTemplates_SetTab(f, id) end
    for _, tab in ipairs(f.Tabs or {}) do TAB_STRIP.Flat(tab, tab == b) end
end

-- The selected tab stays inside its group (FRV-334): PanelTemplates_SelectTab swaps in the taller active art
-- (LeftActive, MiddleActive, RightActive) and drops the label 3 px, so it stuck out of the joined group. Here it keeps
-- the normal pieces (their tint, Paint, and their edges, Join) with the active ones hidden, and the template's own
-- hover highlight (its Highlight pieces) drawn all the time in its group's color: moved from the HIGHLIGHT layer, which
-- shows only under the mouse, to ARTWORK. An unselected tab's highlight goes back to HIGHLIGHT in white. Its label stays
-- on the others' line: b.selectedTextY, set when the tab is made
function TAB_STRIP.Flat(b, selected)
    if selected then
        for _, key in ipairs({ "LeftActive", "MiddleActive", "RightActive" }) do
            if b[key] and b[key].Hide then b[key]:Hide() end
        end
        for _, key in ipairs({ "Left", "Middle", "Right" }) do
            if b[key] and b[key].Show then b[key]:Show() end
        end
        -- PanelTemplates_SelectTab gives it GameFontHighlightSmall each time: its label at the font size in use (FRV-332)
        local white = TAB_STRIP.fonts and TAB_STRIP.fonts.highlight
        if white and b.SetDisabledFontObject then b:SetDisabledFontObject(white) end
    end
    local c = (selected and TAB_STRIP.Color(b.group)) or { 1, 1, 1 }
    for _, key in ipairs({ "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
        local t = b[key]
        if t and t.SetDrawLayer then t:SetDrawLayer(selected and "ARTWORK" or "HIGHLIGHT") end
        if t and t.SetVertexColor then t:SetVertexColor(c[1], c[2], c[3]) end
    end
end

-- Shows the tabs FM.TableTabVisible names and hides the others; lays the strip out again when the tabs shown, a label,
-- the tab size or the font size in use changed (Settings > Tabs, the Settings scope; FRV-330, FRV-332). True when it did
function TAB_STRIP.Refresh(f)
    local size, font = TAB_STRIP.InUse()
    local shown = { size .. "/" .. font }
    for _, b in ipairs(f.Tabs or {}) do
        local on = FM.TableTabVisible(b.tabId)
        b.hidden = not on
        if b.SetShown then b:SetShown(on) end
        if on then shown[#shown + 1] = b.tabId .. "=" .. tostring(b.GetText and b:GetText() or b.text) end
    end
    local sig = table.concat(shown, ",")
    if sig == f.tabSig then return false end
    f.tabSig = sig
    TAB_STRIP.Layout(f)
    return true
end

-- The group's color on a tab (FRV-329): its label in that color while not selected (the selected tab's label is the
-- template's white, GameFontHighlightSmall, as the hover's), its art (Left, Middle, Right, which the selected tab keeps
-- too, Flat) tinted toward it; one font object per group, copied from the template's GameFontNormalSmall
function TAB_STRIP.Paint(b, groupId)
    local color = TAB_STRIP.Color(groupId)
    if not color then return end
    TAB_STRIP.fonts = TAB_STRIP.fonts or {}
    local font = TAB_STRIP.fonts[groupId]
    if not font and CreateFont and GameFontNormalSmall then
        font = CreateFont("ForeverMarketTabFont_" .. groupId)
        font:CopyFontObject(GameFontNormalSmall)
        font:SetTextColor(color[1], color[2], color[3])
        TAB_STRIP.fonts[groupId] = font
    end
    if font and b.SetNormalFontObject then b:SetNormalFontObject(font) end
    local r, g, bl = 0.55 + 0.45 * color[1], 0.55 + 0.45 * color[2], 0.55 + 0.45 * color[3]
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        if b[key] and b[key].SetVertexColor then b[key]:SetVertexColor(r, g, bl) end
    end
end

---------------------------------------------------------------- Tab size and Font size (Settings > Tabs, FRV-332)
-- The rules: a font size fits a tab size when its label stays inside the tab's room (FontFits); a tab size fits when the
-- row of the tabs on in Settings > Tabs, at their narrowest (Layout's narrowed gaps and padding) and with the largest
-- font that size holds, is no wider than the window (SizeFits). What does not fit is greyed in the dropdowns with its reason; a smaller tab size
-- steps the font down to the largest it holds, a larger one never raises it; a tab more on in Settings > Tabs steps a
-- tab size too wide down (Settle). At draw time InUse applies the same rules to the saved values, whatever they say

-- A size's index by its saved id; nil for an unknown one
function TAB_STRIP.SizeIndex(id)
    for i, size in ipairs(TAB_STRIP.sizes) do
        if size.id == id then return i end
    end
    return nil
end

-- Whether font size f fits tab size t (indexes)
function TAB_STRIP.FontFits(t, f)
    local tab, font = TAB_STRIP.sizes[t], TAB_STRIP.sizes[f]
    if not (tab and font) then return false end
    return font.font <= TAB_STRIP.labelRoom * tab.scale - 2 * TAB_STRIP.fontMargin
end

-- The largest font size tab size t holds (Tiny at the least)
function TAB_STRIP.MaxFont(t)
    for f = #TAB_STRIP.sizes, 2, -1 do
        if TAB_STRIP.FontFits(t, f) then return f end
    end
    return 1
end

-- A label's width on the screen at px pixels (the template's font file), measured once per text and size with a font
-- string of its own; 0 while the client cannot tell (the tests, a secret)
function TAB_STRIP.Measure(text, px)
    TAB_STRIP.widths = TAB_STRIP.widths or {}
    local key = tostring(text) .. "|" .. px
    local known = TAB_STRIP.widths[key]
    if known then return known end
    local file, _, flags
    if GameFontNormalSmall and GameFontNormalSmall.GetFont then file, _, flags = GameFontNormalSmall:GetFont() end
    if type(file) ~= "string" or not (UIParent and UIParent.CreateFontString) then return 0 end
    local ruler = TAB_STRIP.ruler
    if not ruler then
        ruler = UIParent:CreateFontString(nil, "ARTWORK")
        ruler:Hide()
        TAB_STRIP.ruler = ruler
    end
    ruler:SetFont(file, px, flags or "")
    ruler:SetText(text)
    local w = ruler.GetUnboundedStringWidth and ruler:GetUnboundedStringWidth() or ruler:GetStringWidth()
    if type(w) ~= "number" or FM.IsSecret(w) then return 0 end
    TAB_STRIP.widths[key] = w
    return w
end

-- The row's width at tab size t and font size f, at its narrowest: labels = { { text, group } } in their order,
-- Measure(text, px) a label's width on the screen (TAB_STRIP.Measure); each tab at least side wide at its scale
function TAB_STRIP.RowWidth(t, f, labels, Measure)
    local tab, font = TAB_STRIP.sizes[t], TAB_STRIP.sizes[f]
    Measure = Measure or TAB_STRIP.Measure
    local width = 0
    for i, label in ipairs(labels) do
        if i > 1 and label.group ~= labels[i - 1].group then width = width + TAB_STRIP.gap + TAB_STRIP.minGap end
        local text = tonumber(Measure(label.text, font.font)) or 0
        width = width + math_max(TAB_STRIP.side * tab.scale,
            text + (TAB_STRIP.sidePadding + TAB_STRIP.minPadding) * tab.scale)
    end
    return width
end

-- The strip's tabs on in Settings > Tabs ({ text, group } in their order)
function TAB_STRIP.CheckedLabels()
    local labels = {}
    for _, t in ipairs(TABS) do
        if not t.ahPage and FM.TableTabChecked(t.id) then labels[#labels + 1] = { text = t.label, group = t.group } end
    end
    return labels
end

-- Whether tab size t fits the window with those tabs (labels: TAB_STRIP.CheckedLabels())
function TAB_STRIP.SizeFits(t, labels, Measure)
    return TAB_STRIP.RowWidth(t, TAB_STRIP.MaxFont(t), labels or TAB_STRIP.CheckedLabels(), Measure)
        <= W - 2 * TAB_STRIP.x
end

-- The tab size and font size in use (indexes): the saved ones, an unknown one read as Medium, a tab size too wide
-- stepped down to the largest that fits (Tiny at the least), a font too large for it stepped down to the largest it holds
function TAB_STRIP.InUse(Measure)
    local s = FM.GetSettings()
    local t = TAB_STRIP.SizeIndex(s.tableTabSize) or TAB_STRIP.defaultSize
    local f = TAB_STRIP.SizeIndex(s.tableTabFont) or TAB_STRIP.defaultSize
    local labels = TAB_STRIP.CheckedLabels()
    while t > 1 and not TAB_STRIP.SizeFits(t, labels, Measure) do t = t - 1 end
    return t, math_min(f, TAB_STRIP.MaxFont(t))
end

-- After a tab was turned on in Settings > Tabs: the saved tab size and font become the ones in use (a size too wide
-- stepped down, the font with it). True when one changed
function TAB_STRIP.Settle(Measure)
    local s = FM.GetSettings()
    local t, f = TAB_STRIP.InUse(Measure)
    local size, font = TAB_STRIP.sizes[t].id, TAB_STRIP.sizes[f].id
    if s.tableTabSize == size and s.tableTabFont == font then return false end
    s.tableTabSize, s.tableTabFont = size, font
    return true
end

-- The fonts of the tabs' labels at px in a tab's own units (the font size's pixels over the tab size's scale): each
-- group's (Paint) and the white one of the selected and the hovered tab (the template's GameFontHighlightSmall)
function TAB_STRIP.SizeFonts(px)
    TAB_STRIP.fonts = TAB_STRIP.fonts or {}
    if not TAB_STRIP.fonts.highlight and CreateFont and GameFontHighlightSmall then
        local white = CreateFont("ForeverMarketTabFont_highlight")
        white:CopyFontObject(GameFontHighlightSmall)
        TAB_STRIP.fonts.highlight = white
    end
    local file, _, flags
    if GameFontNormalSmall and GameFontNormalSmall.GetFont then file, _, flags = GameFontNormalSmall:GetFont() end
    if type(file) ~= "string" then return end
    for _, font in pairs(TAB_STRIP.fonts) do
        if font.SetFont then font:SetFont(file, px, flags or "") end
    end
end

-- The window's size, unscaled, and how far its tabs hang under it, also before it was made (FM.WindowScale in
-- ui/Layers.lua, FRV-720): as deep as TAB_STRIP.Apply clamps it
function FM.TableSize()
    return W, T.H, math.ceil(TAB_STRIP.hang * TAB_STRIP.sizes[TAB_STRIP.InUse()].scale)
end

-- The tab size and font in use on every tab of f: its scale, its labels' fonts (TAB_STRIP.SizeFonts), the label's
-- region as high as its font (the template's is 10 px), the join line 1 px wide on the screen, and the window's clamp
-- to the screen as deep as the tabs reach. Returns the scale
function TAB_STRIP.Apply(f)
    local t, fi = TAB_STRIP.InUse()
    local scale, px = TAB_STRIP.sizes[t].scale, TAB_STRIP.sizes[fi].font
    for _, b in ipairs(f.Tabs or {}) do TAB_STRIP.Paint(b, b.group) end -- each group's font made first
    TAB_STRIP.SizeFonts(px / scale)
    local white = TAB_STRIP.fonts and TAB_STRIP.fonts.highlight
    for _, b in ipairs(f.Tabs or {}) do
        if b.SetScale then b:SetScale(scale) end
        if b.Text and b.Text.SetHeight then b.Text:SetHeight(math.ceil(px / scale)) end
        if white and b.SetHighlightFontObject then b:SetHighlightFontObject(white) end
    end
    TAB_STRIP.scale = scale -- Join keeps the join line 1 px wide on the screen
    if f.SetClampRectInsets then f:SetClampRectInsets(0, 0, 0, -math.ceil(TAB_STRIP.hang * scale)) end
    if FM.WindowScalesApply then FM.WindowScalesApply() end -- a scale over 100% fits the screen with these tabs (FRV-597)
    return scale
end

-- For Settings > Tabs > Tab buttons: the five steps ({ id, name, scale, font }), the ones in use, why a step cannot be
-- picked now (nil when it can), and the picks
function FM.TableTabSizes()
    return TAB_STRIP.sizes
end

function FM.TableTabSize()
    local t = TAB_STRIP.InUse()
    return TAB_STRIP.sizes[t].id
end

function FM.TableTabFont()
    local _, f = TAB_STRIP.InUse()
    return TAB_STRIP.sizes[f].id
end

function FM.TableTabSizeBlocked(id)
    local t = TAB_STRIP.SizeIndex(id)
    if not t then return "Unknown size." end
    local labels = TAB_STRIP.CheckedLabels()
    if TAB_STRIP.SizeFits(t, labels) then return nil end
    return string_format("Too wide for the window with the %d tabs on above. Turn tabs off to use it.", #labels)
end

function FM.TableTabFontBlocked(id)
    local f = TAB_STRIP.SizeIndex(id)
    if not f then return "Unknown size." end
    local t = TAB_STRIP.InUse()
    if TAB_STRIP.FontFits(t, f) then return nil end
    return "Too large for " .. TAB_STRIP.sizes[t].name .. " tabs"
end

-- A tab size picked: saved when it fits; the font in use stays unless the new size cannot hold it, then the largest it
-- holds (never raised). True when something changed
function FM.SetTableTabSize(id)
    local t = TAB_STRIP.SizeIndex(id)
    if not t or FM.TableTabSizeBlocked(id) then return false end
    local s = FM.GetSettings()
    local _, f = TAB_STRIP.InUse()
    local font = TAB_STRIP.sizes[math_min(f, TAB_STRIP.MaxFont(t))].id
    if s.tableTabSize == id and s.tableTabFont == font then return false end
    s.tableTabSize, s.tableTabFont = id, font
    return true
end

-- A font size picked: saved when the tab size in use holds it. True when it changed
function FM.SetTableTabFont(id)
    local f = TAB_STRIP.SizeIndex(id)
    if not f or FM.TableTabFontBlocked(id) then return false end
    local s = FM.GetSettings()
    local t = TAB_STRIP.InUse()
    local size = TAB_STRIP.sizes[t].id
    if s.tableTabFont == id and s.tableTabSize == size then return false end
    s.tableTabSize, s.tableTabFont = size, id
    return true
end
FM.TableTabStrip, FM.TableTabs = TAB_STRIP, TABS -- for the tests (the stubs cannot build the window)

-- What each tab is and how its numbers are worked out, on hover over its tab button (FRV-27: these sentences were the
-- footer's until 1.97, which now says only what it shows). Items and Auctions have their own (ui/Database.lua
-- FM.DatabaseTabTip with the list it shows, ui/Auctions.lua FM.AuctionsTabTip)
local TAB_TIPS = {
    picks = function()
        return { "What to do now: the picks your gold and budget buy, one listing each (for 2h or 8h, the one that earns more; a flip 8h), ranked by your Picks formula (the profit they expect against the gold and, unless Maximize PPG, the time they need); under them the good ones out of the plan's scope.",
            "# = a day's profit, Expected = one listing of all of it. Hover a pick for why it is one and what it takes." }
    end,
    latest = function()
        return { "Every recipe of your professions (read from ForeverArtisan) with what its craft earns.",
            string_format("Materials priced for as many crafts as the Picks budget pays for, at most %d; 5%% AH cut; Max mat buy keeps 10%% profit. Sorted by PPD: the profit of what you sell of it in a day, less the longer that takes to craft.", FM.TRADE and FM.TRADE.BATCH or 5),
            -- FRV-559: the minimum Profitable keeps
            "Profitable lists the crafts that earn at least 1c per item and Min. Craft profit (Settings > Marketplace, Rows: a % of what one item costs and / or an amount).",
            -- FRV-424: a new player has no vendor seen yet
            "Vendor materials are priced from the vendors you opened once (ForeverArtisan and Forever Free Market remember them): one that no AH lists and no opened vendor sells has no price yet." }
    end,
    flips = function()
        local lines = { "Items to buy and list again for more.",
            "Underpriced, Buy-out: bought and listed again now, at the price that brings the most for its Confidence, the chance that it sells in 8h. Dip: bought in a dip, listed once the price is back.",
            "Vendor flips: bought from a vendor and listed now the same way, only items that circulated in the last 3 days.",
            -- FRV-559
            "Min. Flip profit (Settings > Marketplace, Rows) hides the flips that earn less per item than a % of what one costs and / or an amount." }
        -- what a flip waits for (FRV-419), from the rule's constants (trade/calc/)
        local F = FM.FLIP
        if F and FM.LIMITS then
            lines[#lines + 1] = string_format("They need data first: an AH flip the item's usual price from %d scans of it within %d hours and its buyers; a Vendor flip prices on %d of the %d days before today and a vendor you opened once.",
                F.MIN_RECORDS, FM.LIMITS.detailHours, F.USUAL_MIN_DAYS, F.USUAL_DAYS)
        end
        return lines
    end,
    buy = function()
        return { "What to buy, with live prices that stay while you buy: the plan's AH purchases, the Flip tab's AH flips, gear to disenchant, your Favorites and Watchlist, what a row of another tab buys (click it at the Auction House) or a search.",
            "The selected row's listings show on the right, the bar under them adds up what its units cost up to its price. Select a row to check its price at the AH, or use Check all." }
    end,
    sell = function()
        return { "What your bags hold that can go to the AH, with its price to list at: the one that brings the most for its Confidence, the chance that it sells, never under your own while nobody is cheaper.",
            "Select a row to post it with the bar under the list." }
    end,
    learn = function()
        local lines = { "Every recipe you can still learn, with what it costs, after how many crafts it pays back and where to get it; a green arrow marks those the picks would take once you can learn them.",
            "Sorted by PPD, the most profit per day first: what you would sell of it in a day, less the longer that takes to craft. Profitable lists only the recipes whose craft earns.",
            "Pays back, PPD and PPG count the average of the last 7 days (the last 3 count double), not this hour's price; the row's tooltip has both.",
            -- FRV-539: the dropdown right of the search box
            "The dropdown right of the search box shows Level up instead: a route from your skill in the profession chosen to Target skill, stretch by stretch, as profitable, cheap, balanced or fast as its dropdown says.",
            -- FRV-424: what a new player has not seen yet; FRV-534: a trainer's recipes are listed before, without a price
            "A trainer's or vendor's recipes show their price after you opened that trainer or vendor once (ForeverArtisan remembers them; before that a trainer's are listed with their skill estimated); patterns on the AH after a scan." }
        return lines
    end,
    farm = function()
        return { "Farm lists farming areas, the best first. Gold/h is an ordinary hour. Luck is what rare drops add on average. Conf. says whose numbers they are.",
            "An area is a place where many mobs worth killing stand together; a row's tooltip lists them, with those to skip. A click sets a TomTom arrow there, or prints the place in the chat without TomTom. By zone shows one line per zone.",
            "Needs the Questie AddOn: it brings the map of where the mobs stand, their levels and drops.",
            "A herb node shows after 20 of your gathers of it in one zone, an ore vein after 20 veins, with your nodes per hour there." }
    end,
    upgrades = function()
        return { "Gear on the AH that beats what you wear, scored by Pawn for your spec, at its cheapest listing of the latest deep scan.",
            "Upgrade unchecked lists the gear that is no upgrade too." }
    end,
    perf = function()
        return { "A graph of your Realized result at the AH: sales after the cut, less what the sold units cost you and lost deposits.",
            "Expected counts goods from the day you first put them up, with what they brought or should still bring (an estimate)." }
    end,
}

-- A tab button's tooltip (on hover, FRV-186): its name and what it is; id: the tab's, where the button does not hold it
-- (the tabs of the Auction House window, ui/ah/Host.lua)
local function TabTip(owner, id)
    id = id or owner and owner.tabId
    if id == "database" and FM.DatabaseTabTip then return FM.DatabaseTabTip(owner) end
    if id == "auctions" and FM.AuctionsTabTip then return FM.AuctionsTabTip(owner) end
    local lines = TAB_TIPS[id] and TAB_TIPS[id]()
    if not lines then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(TAB_BY_ID[id] and TAB_BY_ID[id].label or tostring(id))
    for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
end
FM.TableTabTipLines = function(id) return TAB_TIPS[id] and TAB_TIPS[id]() or nil end -- for the tests

-- Handed on to the files after this one
T.TABS, T.TAB_STRIP, T.TAB_BY_ID, T.TabTip = TABS, TAB_STRIP, TAB_BY_ID, TabTip
