local _, FM = ...

-- The window itself: CreateTable builds it (title bar, filter row, budget row; the headers, rows and footer with
-- CreateParts, which every view has); opening, closing and toggling it; T.CreateView, a list on another frame (FRV-805)
local T = FM.TableUI

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local FRAME_NAME, W, ROW_H, ROWS, TOP, FILTER_Y = T.FRAME_NAME, T.W, T.ROW_H, T.ROWS, T.TOP, T.FILTER_Y
local LINE_Y, SUMMARY_Y, MAX_COLUMNS, H, GREY, view = T.LINE_Y, T.SUMMARY_Y, T.MAX_COLUMNS, T.H, T.GREY, T.view
local Money, P1g, Count, Name = T.Money, T.P1g, T.Count, T.Name
local TAB_STRIP, TAB_BY_ID = T.TAB_STRIP, T.TAB_BY_ID
local Settings, CurrentTab = T.Settings, T.CurrentTab
local HINT_R, HINT_G, HINT_B, TabTip = T.HINT_R, T.HINT_G, T.HINT_B, T.TabTip
local SearchFavorites = T.SearchFavorites
local Text, Button, FormulaDropdown = T.Text, T.Button, T.FormulaDropdown
local FlipStaleText = T.FlipStaleText
local SHORT_TEXT, SHORT_TIP, ProfitTooltip, BudgetTooltip = T.SHORT_TEXT, T.SHORT_TIP, T.ProfitTooltip, T.BudgetTooltip
local SincePlan = T.SincePlan
local Render, SelectTab, Scroll = T.Render, T.SelectTab, T.Scroll
local CreateList, ListForget, NewView = T.CreateList, T.ListForget, T.NewView

-- "Open the marketplace when the AH opens" (FRV-596, OpenWithAH below): whether this visit had its one try, and whether
-- the window shown is the one it opened
local visited, openedByAH = false, false

-- What every view draws on its frame: the headers and the line under them, the line above them, the rows (Blizzard's scroll
-- list), the text of an empty list and the footer. Where they sit follows from the view's sizes
local function CreateParts(v)
    local f = v.frame
    -- header
    f.headers = {}
    for i = 1, MAX_COLUMNS do
        local header = CreateFrame("Button", nil, f)
        header.text = Text(header, "GameFontNormal", "RIGHT", -2, 0)
        header.arrow = header:CreateTexture(nil, "OVERLAY")
        header.arrow:SetSize(12, 12)
        -- sorted from the first row (FRV-360, ui/table/Render.lua)
        header:SetScript("OnClick", function()
            FM.TableSortClick(i, IsShiftKeyDown and IsShiftKeyDown(), v) -- guide: header.sort, header.sortNext
        end)
        FM.TableTip(header, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local col = CurrentTab(v).columns[i]
            if col and col.tip then
                GameTooltip:AddLine(col.tipTitle or col.title)
                GameTooltip:AddLine(col.tip, 1, 1, 1, true)
                GameTooltip:AddLine(" ")
            end
            GameTooltip:AddLine(FM.GuideHint("header.sort")) -- the sort hints from the help source (FRV-450)
            GameTooltip:AddLine(FM.GuideHint("header.sortNext"), 1, 1, 1, true)
            GameTooltip:Show()
        end, "hover")
        f.headers[i] = header
    end
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", f, "TOPLEFT", 14, v.top + 1)
    line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, v.top + 1)
    line:SetHeight(1)
    f.headerLine = line
    -- the line above the header (Render: which tabs have one; the header and the list move down there)
    f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.summary:SetPoint("LEFT", f, "TOPLEFT", 18, v.lineY)
    f.summary:SetJustifyH("LEFT")
    f.summary:SetWordWrap(false)
    f.summary:Hide()
    -- the rows: Blizzard's scroll list with its bar (FRV-27, ui/table/List.lua); the wheel anywhere over the frame
    -- scrolls it
    CreateList(v)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) Scroll(v, delta) end) -- guide: table.wheel

    f.empty = Text(f, "GameFontHighlight", "TOP", 0, v.top - 60)
    f.empty:SetWidth(v.w - 160) -- Upgrades' texts about Pawn wrap inside the window
    f.empty:SetWordWrap(true)
    f.footer = Text(f, "GameFontHighlightSmall", "BOTTOMLEFT", 16, 14)
    f.footer:SetJustifyH("LEFT")
    FM.FitTip(f.footer) -- cut at the frame's edge (T.ShowFooter): the whole text in its tooltip (FRV-793)
end

-- Another list next to the marketplace's (FRV-805): a view of its own on a frame made in parent, which the caller places
-- and shows. tab: the id of the tab it shows (a table: not Profit's graph); geo: its sizes (ui/table/Base.lua NewView: w,
-- rows, top, lineY, summaryY, listW), the marketplace's where one is left out. Controls (search, refresh, ...) are fields
-- the caller puts on its frame, named as the marketplace's (CONTROLS in ui/table/Render.lua)
function T.CreateView(parent, tab, geo)
    local v = NewView(tab, geo or {})
    local f = CreateFrame("Frame", nil, parent)
    v.frame = f
    f:SetSize(v.w, -v.top + v.rows * ROW_H + 44)
    CreateParts(v)
    f:SetScript("OnShow", function() FM.RefreshTable(v) end)
    T.views[#T.views + 1] = v
    return v
end

-- A view's search box at x, y of its frame: Blizzard's (FRV-26: magnifier, "Search" until you type, its clear button; its own
-- scripts stay, ours are hooked). Its text belongs to the tab it was typed on (v.search; Render shows the tab's own)
function T.CreateSearch(v, x, y)
    local f = v.frame
    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(140, 22)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        local shown = CurrentTab(v)
        local key = shown.gearOf or shown.id -- a list of Items (FRV-328) and a Gear view keep their own text
        if text == (v.search[key] or "") then return end -- Render showing the tab's own text
        v.search[key] = text ~= "" and text or nil
        if key == "database" then v.found = nil end -- typed: the item a click outside found is no longer lit
        ListForget(v, shown.id) -- the tab's rows from their top (FRV-27)
        FM.RefreshTable(v)
    end)
    FM.TableTipHook(search, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Search")
        GameTooltip:AddLine(CurrentTab(v).farm and "Shows the areas where a mob, the place or the zone has this text. Each tab keeps its own search."
            or "Shows the items whose name has this text. Each tab keeps its own search.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- an input
    f.search = search
    return search
end

-- The budget row's texts (FRV-1354: noted for the settings page's search), and Rarities'
local INVEST_BOTH = " With both boxes checked the settings (Picks tab) choose: the smaller budget (default) or the larger."
local PROFIT_BOTH = " With both boxes checked the settings (Picks tab) choose: one is enough (default) or both are needed."
local function BudgetRow(label, tip)
    return FM.RowChoice({ tabs = { "picks" }, place = "the budget row", label = label, tip = tip })
end
local SLOTS = BudgetRow("Picks", string_format("The plan has up to this many picks (default 3, 1 to %d). Each pick gets a fair share of the budget that is left; what one does not use goes to the later ones. 1 = everything into the best pick. The picks out of scope are sized with one pick's share. Enter or click elsewhere to apply.", FM.PICKS_MAX or 12))
local INVEST_PCT = BudgetRow("Budget: % of your gold",
    "The budget is this share of your gold: 1 to 100 (default 90), up to 999 with Allow a budget over your gold (settings, Picks tab)." .. INVEST_BOTH .. " Enter or click elsewhere to apply.")
local INVEST_AMOUNT = BudgetRow("Budget: set manually",
    "The budget is this amount. Over your gold it is capped there (orange), unless Allow a budget over your gold is on (settings, Picks tab)." .. INVEST_BOTH .. " Enter or click elsewhere to apply, Esc keeps the saved amount.")
local PROFIT_PCT = BudgetRow("Profit: % of a unit's cost",
    "A pick must earn at least this much on each unit it sells (after the AH cut): this % of what the unit costs you, 0 to 999 (default 10, checked). A craft sold per auction makes only as many units as are each expected to bring it, the unsold ones and their deposits counted." .. PROFIT_BOTH .. " Enter or click elsewhere to apply.")
local PROFIT_AMOUNT = BudgetRow("Profit: amount per pick",
    "A pick must earn at least this much in total, all its units together, after the AH cut (default 1g, unchecked)." .. PROFIT_BOTH .. " Enter or click elsewhere to apply, Esc keeps the saved amount.")
local RARITIES = FM.RowChoice({ tabs = { "picks", "latest", "flips", "learn" }, label = "Rarities", tip = function()
    return "Which item qualities this tab lists: the crafted, resold or listed item, not its materials. " .. FM.FILTER_OWN
end })

local function CreateTable()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 1)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    view.frame = f
    f:SetSize(W, H)
    -- its layer comes from "Marketplace window priority" (FM.LayerRegister at the end, ui/Layers.lua; HIGH until 1.59)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end) -- guide: window.drag
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Settings().tablePos = FM.WindowPoint(self)
    end)
    local function Place(self) FM.WindowRestore(self, Settings().tablePos, 0, 40) end
    Place(f)
    tinsert(UISpecialFrames, FRAME_NAME) -- guide: window.esc

    local title = Text(f, "GameFontNormal", "TOP", 0, -6)
    FM.FitText(title, "|cFFFF8000Forever|r Free Market", 160)
    if type(f.TitleText) == "table" and f.TitleText.SetText then f.TitleText:SetText("") end
    local version = Text(f, "GameFontDisableSmall", "TOPLEFT", 12, -9)
    FM.FitText(version, "v" .. FM.GetVersion(), 120)

    -- title bar, right: the gear left of the X (FRV-249) opens the Free Market settings (ui/settings/Panel.lua)
    local gear = FM.SettingsGear(f, "market")
    FM.TableTip(gear, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Settings")
        GameTooltip:AddLine("Open the Free Market settings (" .. FM.SLASH_COMMAND .. " options).", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "shift")
    f.gear = gear

    -- the ? left of the gear (FRV-449): the help page (ui/Help.lua), on the same grey square button and of its size, a
    -- gold ? as the sniper window's
    local help = CreateFrame("Button", nil, f)
    help:SetSize(gear:GetWidth(), gear:GetHeight())
    help:SetPoint("RIGHT", gear, "LEFT", -2, 0)
    help:SetFrameLevel(gear:GetFrameLevel())
    help:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
    help:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
    help:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    help.mark = help:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    help.mark:SetPoint("CENTER", 0, 0)
    help.mark:SetText("?")
    help:SetScript("OnMouseDown", function(self) self.mark:SetPoint("CENTER", -1, -1) end)
    help:SetScript("OnMouseUp", function(self) self.mark:SetPoint("CENTER", 0, 0) end)
    help:SetScript("OnClick", function() FM.HelpToggle() end) -- guide: table.help
    FM.TableTip(help, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Help")
        GameTooltip:AddLine("Every tab, click, key and command.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "shift")
    f.help = help
    FM.TourAnchor("table.help", help) -- the tour's last step points at it (core/Tour.lua)

    -- Auto-refresh (FRV-673): right above Refresh on every tab that computes (FM.TableComputes), its text first as
    -- every checkbox of the window. One switch for the whole marketplace; until 1.174 Picks' own, at the right end of
    -- its budget row (FRV-63, FRV-221). The saved setting is still tablePicksLock (FM.AutoRefresh, core/Enable.lua). What
    -- makes a new plan while it is on: Settings > General > Auto-refresh triggers (FRV-721, FRV-765)
    f.autoRefresh = FM.TextCheck(f, "Auto-refresh", "GameFontHighlightSmall")
    f.autoRefresh:SetSize(20, 20)
    f.autoRefresh:SetFrameLevel(gear:GetFrameLevel())
    f.autoRefresh.label:SetPoint("RIGHT", help, "LEFT", -24, 0)
    f.autoRefresh:SetScript("OnClick", function(self) -- guide: table.autoRefresh
        Settings().tablePicksLock = not self:GetChecked() -- starts no pass itself: what changed before waits for Refresh
        FM.RefreshTable()
        if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end -- its triggers on an open settings page
    end)
    FM.TableTip(f.autoRefresh, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine("Auto-refresh")
        GameTooltip:AddLine("Checked (default): the triggers you ticked make a new Picks plan, as Refresh does, now: " .. FM.AutoTriggersText() .. ". Choose them in Settings > General > Auto-refresh triggers.", 1, 1, 1, true)
        GameTooltip:AddLine("Unchecked: only Refresh makes one. No scan, Auction House visit, mail, login, /reload, filter or setting does; what changed waits.", 1, 1, 1, true)
        GameTooltip:AddLine("Your mail, bags, purchases and crafts, once you tick them, keep the plan and read its steps and gold again, while it still works out. Until then \"buy 20\" becomes \"use 20 from your bags\" with the next plan.", 1, 1, 1, true)
        GameTooltip:AddLine("Craft, Flip, Learn and Items are computed together with the plan. Farm and Upgrades follow: " .. FM.AutoTriggersText(true) .. ".", 1, 1, 1, true)
        GameTooltip:AddLine("With its trigger ticked a purchase, a craft, a post, mail or a change in your bags is computed about " .. FM.SETTLE_SECONDS .. " seconds after the last one, so also when you have just closed the Auction House. The loader says what started it.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- a checkbox
    f.autoRefresh:Hide()
    f.autoRefresh.label:Hide()

    -- how old the market data is, left of Auto-refresh or of the ? (ShowStatus, ui/table/Render.lua): its age white, yellow
    -- from 2 hours, red from 8 (FRV-27, ui/table/Layout.lua StatusText); on hover why the colors
    f.status = Text(f, "GameFontDisableSmall", "TOPRIGHT", -32, -9)
    f.status:SetJustifyH("RIGHT")
    local statusZone = CreateFrame("Frame", nil, f)
    statusZone:SetPoint("TOPLEFT", f.status, "TOPLEFT", -2, 3)
    statusZone:SetPoint("BOTTOMRIGHT", f.status, "BOTTOMRIGHT", 2, -3)
    statusZone:EnableMouse(true)
    FM.TourAnchor("table.status", statusZone) -- the guided tour's table-intro step (core/Tour.lua, FRV-163)
    FM.TableTip(statusZone, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if CurrentTab().watch then
            GameTooltip:AddLine("Watchlist")
            GameTooltip:AddLine("When the watches were last checked against the prices, and from where: "
                .. FM.IfFeed("a deep scan, the feed (/reload reads it again) or a search.", "a deep scan or a search."), 1, 1, 1, true) -- FRV-432
        else
            local word = FM.GuideWord("snapshot") -- the help source's Words (core/Guide.lua, FRV-449)
            GameTooltip:AddLine(word.word)
            GameTooltip:AddLine(FM.GuideWordText(word), 1, 1, 1, true)
            GameTooltip:AddLine(string_format("Yellow from %d hours: cheap listings go within minutes, so some of what the tabs count on is sold by now.", FM.SNAPSHOT_OLD / 3600), 1, 0.82, 0, true)
            GameTooltip:AddLine(string_format("Red from %d hours: even the shortest listings (8 hours) may have run out since, so the prices are a guess. A deep scan brings fresh ones.", FM.SNAPSHOT_STALE / 3600), 1, 0.33, 0.33, true)
        end
        FM.AddCutText(GameTooltip, f.status)
        GameTooltip:Show()
    end, "hover") -- a text: on hover (FRV-186)

    -- Blizzard's tabs at the bottom edge (FRV-25; until 1.71 tinted panel buttons in a row under the title bar, the
    -- tab shown greyed out like a disabled button): the tab shown lit all the time in its group's color, as high as the
    -- others (FRV-334, TAB_STRIP.Flat), the others lit on hover; each as wide as its text. The template puts each into
    -- f.Tabs (parentArray "Tabs")
    f.tabs = {}
    for i, t in ipairs(T.STRIP_TABS) do
        local b = CreateFrame("Button", nil, f, "PanelTabButtonTemplate")
        if not (f.Tabs and f.Tabs[#f.Tabs] == b) then -- a client without the template's parentArray
            f.Tabs = f.Tabs or {}
            f.Tabs[#f.Tabs + 1] = b
        end
        b:SetID(i)
        b:SetText(t.label)
        b.group, b.tabId = t.group, t.id
        -- selected, its label on the unselected line (PanelTemplates_SelectTab's own offset, -3, fits only the taller
        -- active art, which TAB_STRIP.Flat hides; DeselectTab's is 2)
        b.selectedTextY = 2
        TAB_STRIP.Paint(b, t.group) -- its group's color (FRV-329)
        b:SetScript("OnClick", function()
            if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            SelectTab(t.id)
        end)
        -- what the tab is and how its numbers are worked out (FRV-27: the footer's sentences until 1.97; Items with the
        -- list it shows, FRV-77, FRV-328; Auctions, FRV-136), also over the selected (disabled) tab (the template keeps
        -- motion scripts on)
        FM.TableTip(b, TabTip, "shift")
        f.tabs[t.id] = b
    end
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(f, #f.Tabs) end
    -- the row of tabs shown, from the first to the last (TAB_STRIP.Layout anchors it): the guided tour's tabs step
    -- outlines it (core/Tour.lua, FRV-163)
    f.tabZone = CreateFrame("Frame", nil, f)
    FM.TourAnchor("table.tabs", f.tabZone)
    -- only the tabs Settings > Tabs and the AH leave shown (FRV-330), at the tab size and font in use (FRV-332); its
    -- layout also sets the window's clamp to the screen, which holds the tabs too (TAB_STRIP.Apply: hang at the scale)
    TAB_STRIP.Refresh(f)

    -- filter row: the search box
    T.CreateSearch(view, 22, FILTER_Y)
    -- Items: All items or one of your lists, right of the search box (FRV-328, ui/Database.lua)
    if FM.ItemsListCreate then FM.ItemsListCreate(f) end
    if FM.LevelUpCreate then FM.LevelUpCreate(f) end -- Learn's list dropdown, the route's mode, Target skill (FRV-539, FRV-629)

    -- the filters of Picks, Craft, Flip (FRV-259) and Learn (FRV-89): each tab its own (FRV-277); the button opens the
    -- one dialog (ui/Filters.lua) on the tab's set, a click again closes it
    local function FilterTip(button, title, text, kind)
        FM.TableTip(button, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(text, 1, 1, 1, true)
            GameTooltip:Show()
        end, kind)
    end
    f.filtersButton = Button(f, "Filters", 70, function() -- guide: filters.open
        view.filtersOpen = not (view.filtersOpen and FM.FiltersDialogShown and FM.FiltersDialogShown())
        Render()
    end)
    FilterTip(f.filtersButton, "Filters", "This tab's own filters: recipes to learn and how far above your skill and level, on Picks what the plan leaves out, on Farm the mobs' levels and elites, on Level up where its recipes may come from. They change only this tab; the main ones sit in this row (Profitable, Skill up on Craft).", "shift")
    -- Rarities of Picks, Craft, Flip and Learn (FRV-278, FRV-290): the Upgrades tab's dropdown (ui/Upgrades.lua),
    -- each tab its own selection; a change applies at once, on Picks with the next plan
    f.rarities = FM.RaritiesDropdown(f, function(q) return FM.TableRarityOn(view.tab, q) end, function(q)
        if FM.SetTableRarity(view.tab, q, not FM.TableRarityOn(view.tab, q)) then FM.TableFiltersChanged(view.tab) end
    end, RARITIES.tip)
    -- the tab's main filters in this row (FRV-326, ui/RowFilters.lua), right of Rarities
    if FM.FilterRowCreate then FM.FilterRowCreate(f) end
    -- Favorites: "Search all at the AH" (FRV-47), the Buying tab on its Favorites list (FRV-503), with that tab hidden
    -- the AH's own search or Auctionator's (FRV-738, FRV-807)
    f.searchAll = Button(f, "Search all at the AH", 150, SearchFavorites)
    FM.TableTip(f.searchAll, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Search all at the AH")
        GameTooltip:AddLine((FM.BuyTabOn() and "Opens the Buying tab on your favorites (the Auction House must be open): their prices are checked one after another and the list stays while you buy."
            or FM.UseAuctionatorTabs() and "Searches your favorites on Auctionator's Shopping tab (the Auction House must be open)."
            or "Searches your favorites in the Auction House's own window (it must be open).") .. " Or snipe them, a row at a time (its right-click menu has it).", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    -- Picks' budget row (FRV-95, FRV-126), on the line above the summary: "Picks [Y] Invest [X] % [x] | [g] [s] [c] [ ]
    -- Profit [P] % [x] | [g] [s] [c] [ ]"; Y = the picks the plan has at most, the budget X % of your gold and / or the
    -- amount set, the minimum profit P % of a unit's cost and / or the amount of a pick set. The two checkboxes of a pair:
    -- one or both checked (the last checked one stays, FM.PicksToggle; with both, the settings panel's logic combines
    -- them), an unchecked one's boxes greyed out. Every box applies on Enter or a lost focus, Esc shows the saved value
    -- again; the next plan uses a change (FRV-673)
    local budget = CreateFrame("Frame", nil, f)
    budget:SetPoint("LEFT", f, "TOPLEFT", 14, LINE_Y)
    budget:SetPoint("RIGHT", f, "TOPRIGHT", -14, LINE_Y)
    budget:SetHeight(ROW_H)
    budget:Hide()
    f.budget = budget
    -- a widget's tooltip: its title and text, then what the plan shown (or a plan now) uses
    -- Extra: lines of the widget's state after its text (FRV-250: a value snapped to the most)
    local function RowTip(widget, title, text, Details, Extra, kind)
        local function Show(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            -- the Picks input while the count is dynamic (FRV-268, kind "hover"): its three lines and nothing else
            if kind and kind() == "hover" then
                for i, line in ipairs(FM.PICKS_COUNT_UI.slotsTip) do
                    if i == 1 then GameTooltip:AddLine(line) else GameTooltip:AddLine(line, 1, 1, 1) end
                end
                GameTooltip:Show()
                return
            end
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(text, 1, 1, 1, true)
            if Extra then Extra() end
            GameTooltip:AddLine(" ")
            Details()
            GameTooltip:Show()
        end
        FM.TableTip(widget, Show, kind or "shift") -- the budget row holds only inputs and checkboxes
        if widget.SetMotionScriptsWhileDisabled then widget:SetMotionScriptsWhileDisabled(true) end
        if kind then f.slotsShow = Show end
    end
    local function BudgetTip(widget, title, text, Extra, kind)
        RowTip(widget, title, text, function()
            BudgetTooltip(FM.trade and FM.trade.pickFunds or nil, FM.trade and FM.trade.pickFunds and "The plan shown" or "A plan now")
        end, Extra, kind)
    end
    local function ProfitTip(widget, title, text)
        RowTip(widget, title, text, function()
            local shown = FM.trade and FM.trade.pickProfit
            GameTooltip:AddLine(shown and "The plan shown" or "A plan now")
            ProfitTooltip(shown or (FM.PicksProfit and FM.PicksProfit(Settings())))
        end)
    end
    -- an input of the plan changed: it waits for the next one, Refresh glows (FRV-646, FRV-673)
    local function Replan()
        FM.RefreshTable()
    end
    local slotsMax = FM.PICKS_MAX or 12
    local slotsLabel = Text(budget, "GameFontHighlight", "LEFT", 4, 0)
    slotsLabel:SetText("Picks")
    local slots = FM.NumberBox(budget, 2)
    slots:SetPoint("LEFT", slotsLabel, "RIGHT", 10, 0)
    slots:HookScript("OnEditFocusLost", function(self)
        if self.restore then
            self.restore = nil
            self:SetText(tostring(Settings().tableInvestPicks or 3))
            return
        end
        local n = math_floor(tonumber(self:GetText() or "") or Settings().tableInvestPicks or 3)
        n = math_max(1, math_min(slotsMax, n))
        self:SetText(tostring(n))
        if n == Settings().tableInvestPicks then return end
        Settings().tableInvestPicks = n
        Replan()
    end)
    slots:SetScript("OnEscapePressed", function(self)
        self.restore = true
        self:ClearFocus()
    end)
    BudgetTip(slots, SLOTS.label, SLOTS.tip, nil, FM.PICKS_COUNT_UI.Kind)
    f.slots = slots
    -- while the count is dynamic (FRV-268) a cover over the greyed box takes the mouse and shows its three lines on
    -- hover (no Shift); hidden, the box is yours with its own tooltip
    f.slotsCover = CreateFrame("Frame", nil, budget)
    f.slotsCover:SetAllPoints(slots)
    f.slotsCover:SetFrameLevel(slots:GetFrameLevel() + 3)
    f.slotsCover:EnableMouse(true)
    FM.TableTip(f.slotsCover, f.slotsShow, FM.PICKS_COUNT_UI.Kind)
    f.slotsCover:Hide()
    -- one pair: "Label [X] % [x] | [g] [s] [c] [ ]" right of `after` (the maintainer's layout, 2026-11-22: the % right
    -- after the label, the money boxes behind the one separator). The money boxes are the sniper's (MoneyInputFrameTemplate,
    -- FM.MoneyInput in ui/sniper/Base.lua), narrower (the template's 70 / 48 / 48 px fit 7 digits of gold and leave
    -- silver and copper half empty): gold up to spec.goldDigits digits (FM.SETTING_RANGE; at most 4, 9999g, which its
    -- box is just wide enough for, FRV-221), silver and copper 2 each, every box with its coin icon
    local money = FM.MoneyInput
    -- the boxes' widths (FRV-221): gold just wide enough for 4 digits, silver and copper for 2, each with its coin
    -- icon (13 px and its margins); 60 and 34 until 1.58
    local MONEY_GOLD_W, MONEY_COIN_W = 46, 31
    local function Pair(spec)
        local w = { pair = spec.pair, pctKey = spec.pctKey, pctDefault = spec.pctDefault, amountKey = spec.amountKey,
            snaps = spec.snaps }
        -- the Invest pair (FRV-250): a % typed above the most or an amount above your gold snaps to it and shows in orange
        -- until the next change, its tooltip says how to allow more
        local function SnapLine(which)
            return function()
                if FM.TableBudgetSnapped(w, which) then GameTooltip:AddLine(FM.TABLE_SNAP_LINE, 1, 0.6, 0.2, true) end
            end
        end
        local label = Text(budget, "GameFontHighlight", "LEFT", 16, 0, spec.after, "RIGHT")
        label:SetText(spec.label)
        local pct = FM.NumberBox(budget, 3)
        pct:SetPoint("LEFT", label, "RIGHT", 10, 0)
        pct:HookScript("OnEditFocusLost", function(self)
            local saved = tonumber(Settings()[spec.pctKey]) or spec.pctDefault
            if self.restore then
                self.restore = nil
                self:SetText(tostring(saved))
                return
            end
            local typed = math_floor(tonumber(self:GetText() or "") or saved)
            local n = math_max(spec.pctMin, math_min(spec.PctMax(), typed))
            self:SetText(tostring(n))
            w.pctSnapped = (spec.snaps and typed > n) and n or nil
            Render() -- the orange of a snapped value, or its end
            if n == Settings()[spec.pctKey] then return end
            Settings()[spec.pctKey] = n
            Replan()
        end)
        pct:SetScript("OnEscapePressed", function(self)
            self.restore = true
            self:ClearFocus()
        end)
        spec.Tip(pct, spec.pctTitle, spec.pctTip, spec.snaps and SnapLine("pct") or nil)
        w.pct = pct
        local sign = Text(budget, "GameFontHighlight", "LEFT", 4, 0, pct, "RIGHT")
        sign:SetText("%")
        w.sign = sign
        local pctCheck = CreateFrame("CheckButton", nil, budget, "UICheckButtonTemplate")
        pctCheck:SetSize(22, 22)
        pctCheck:SetPoint("LEFT", sign, "RIGHT", 2, 0)
        spec.Tip(pctCheck, spec.pctTitle, spec.pctTip)
        w.pctCheck = pctCheck
        local sep = Text(budget, "GameFontDisable", "LEFT", 12, 0, pctCheck, "RIGHT")
        sep:SetText("|")
        local manual = CreateFrame("Frame", spec.moneyName, budget, "MoneyInputFrameTemplate")
        manual:SetPoint("LEFT", sep, "RIGHT", 16, 0)
        if manual.gold and manual.silver and manual.copper then
            manual.gold:SetWidth(MONEY_GOLD_W)
            manual.gold:SetMaxLetters(spec.goldDigits)
            manual.silver:SetWidth(MONEY_COIN_W)
            manual.copper:SetWidth(MONEY_COIN_W)
            manual:SetWidth(MONEY_GOLD_W + 10 + MONEY_COIN_W + 10 + MONEY_COIN_W)
        end
        for _, box in ipairs(money and money.Boxes(manual) or {}) do
            box:HookScript("OnEditFocusLost", function()
                if manual.restore then
                    manual.restore = nil
                elseif not money.Empty(manual) then
                    local value = FM.SettingClamp(spec.amountKey, money.Read(manual))
                    -- without Allow a budget over your gold an amount over your gold is your gold (FRV-250)
                    local most = value and spec.snaps and FM.TableBudgetGold()
                    w.amountSnapped = nil
                    if most and value > most then value, w.amountSnapped = most, most end
                    if value and value ~= Settings()[spec.amountKey] then
                        Settings()[spec.amountKey] = value
                        -- it counts only while its box is checked
                        if Settings()[FM.PICK_PAIRS[spec.pair].manual] then Replan() end
                    end
                end
                local amount = tonumber(Settings()[spec.amountKey]) or 0
                if not money.Focused(manual) and money.Read(manual) ~= amount then money.Write(manual, amount) end
            end)
            box:SetScript("OnEscapePressed", function(self)
                manual.restore = true
                self:ClearFocus()
            end)
            spec.Tip(box, spec.manualTitle, spec.manualTip, spec.snaps and SnapLine("amount") or nil)
        end
        w.manual = manual
        local manualCheck = CreateFrame("CheckButton", nil, budget, "UICheckButtonTemplate")
        manualCheck:SetSize(22, 22)
        manualCheck:SetPoint("LEFT", manual.copper or manual, "RIGHT", 6, 0)
        spec.Tip(manualCheck, spec.manualTitle, spec.manualTip)
        w.manualCheck = manualCheck
        -- a click checks or unchecks its box; unchecking the last checked box of the pair is refused (Render shows it
        -- checked again)
        local function Toggle(side)
            if FM.PicksToggle(Settings(), spec.pair, side) then Replan() else Render() end
        end
        pctCheck:SetScript("OnClick", function() Toggle("pct") end)
        manualCheck:SetScript("OnClick", function() Toggle("manual") end)
        return w
    end
    f.investPair = Pair({ label = "Invest", after = slots, pair = "invest", pctKey = "tableInvestPct", pctDefault = 90, pctMin = 1,
        PctMax = function() return FM.PicksPctMax and FM.PicksPctMax() or 100 end, amountKey = "tableInvestAmount",
        moneyName = "ForeverMarketPicksInvest", goldDigits = 4, Tip = BudgetTip, snaps = true,
        pctTitle = INVEST_PCT.label,
        pctTip = INVEST_PCT.tip,
        manualTitle = INVEST_AMOUNT.label,
        manualTip = INVEST_AMOUNT.tip })
    f.profitPair = Pair({ label = "Profit", after = f.investPair.manualCheck, pair = "profit", pctKey = "tableProfitPct", pctDefault = 10,
        pctMin = 0, PctMax = function() return 999 end, amountKey = "tableProfitAmount", moneyName = "ForeverMarketPicksProfit",
        goldDigits = 3, Tip = ProfitTip,
        pctTitle = PROFIT_PCT.label,
        pctTip = PROFIT_PCT.tip,
        manualTitle = PROFIT_AMOUNT.label,
        manualTip = PROFIT_AMOUNT.tip })
    -- the budget row's inputs, from Picks to Profit's last checkbox: the guided tour's picks-budget step outlines them
    -- (core/Tour.lua, FRV-163); shown and hidden with the row
    local budgetZone = CreateFrame("Frame", nil, budget)
    budgetZone:SetPoint("TOPLEFT", budget, "TOPLEFT")
    budgetZone:SetPoint("BOTTOMRIGHT", f.profitPair.manualCheck, "BOTTOMRIGHT")
    FM.TourAnchor("table.budget", budgetZone)
    -- the profession and the character of the recipe tabs (FRV-622, ui/table/FilterRow.lua)
    f.prof, f.char = T.ProfDropdown(f), T.CharDropdown(f)
    -- Picks: the Picks formula left of the profession (FRV-369, ui/table/FilterRow.lua)
    f.formula = FormulaDropdown(f)
    -- recompute: Blizzard's round arrow button (the AH has the same one)
    local refresh = CreateFrame("Button", nil, f, "RefreshButtonTemplate")
    refresh:SetSize(26, 26)
    refresh:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, FILTER_Y + 2)
    refresh:SetScript("OnClick", function() FM.TableRefresh() end) -- guide: table.refresh
    f.refresh = refresh -- the shown buttons line up from it to the left (LayoutFilters)
    -- the button itself glows and pulses while something waits for it on the tab shown (FRV-646, FRV-673, FRV-763:
    -- FM.TabWaits, FM.TableRefreshGlow): its own art and a soft gold light inside it, added onto it and faded up and down by
    -- one animation, 1.3 s a cycle; nothing is drawn around it (the ring until 1.198)
    local glow = CreateFrame("Frame", nil, refresh)
    glow:SetAllPoints(refresh)
    glow:Hide()
    local function Light(layer, file, over)
        local light = glow:CreateTexture(nil, layer)
        light:SetTexture(file)
        light:SetBlendMode("ADD")
        light:SetAllPoints(over)
        return light
    end
    Light("BACKGROUND", "Interface\\Buttons\\UI-SquareButton-Up", refresh)
    local gold = Light("BORDER", "Interface\\Buttons\\UI-Common-MouseHilight", refresh)
    gold:SetDesaturated(true) -- (the art is blue)
    gold:SetVertexColor(1, 0.75, 0.2)
    Light("ARTWORK", "Interface\\Buttons\\UI-RefreshButton", refresh.Icon or refresh) -- the arrow, also while it is pressed
    refresh.waitGlow = glow
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.1)
    fade:SetToAlpha(1)
    fade:SetDuration(0.65)
    fade:SetSmoothing("IN_OUT")
    refresh.waitPulse = pulse
    FM.TourAnchor("table.refresh", refresh) -- the guided tour's picks-refresh step (core/Tour.lua, FRV-163)
    -- Upgrades: Level, Rarities, Slots, Spec, Upgrade, BIS, BCS and Set (FRV-203, FRV-205, FRV-289, FRV-605; ui/Upgrades.lua)
    if FM.UpgradesCreateFilters then FM.UpgradesCreateFilters(f) end
    -- Database: Level (FRV-77; ui/Database.lua)
    if FM.DatabaseCreateFilters then FM.DatabaseCreateFilters(f) end
    -- Favorites and Ignored: Marketplace / Gear left of Refresh (FRV-207; ui/Upgrades.lua)
    if FM.TableViewCreate then FM.TableViewCreate(f) end
    FM.TableTipHook(refresh, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Refresh")
        local tab = CurrentTab()
        GameTooltip:AddLine(tab.farm and "Computes Farm again from the data and its filters now."
            or tab.upgrades and "Reads the listings and your gear again and scores what is not scored yet."
            or tab.database and "Works out every item's prices again."
            or "Reads your recipes and vendors again and computes Picks (a new plan), Craft, Flip and Learn from the data, filters and settings now.", 1, 1, 1, true)
        if FM.TableComputes(tab) then
            local own = tab.farm or tab.upgrades
            GameTooltip:AddLine(not FM.AutoRefresh() and "Auto-refresh is off: nothing computes a new " .. (own and "list" or "plan") .. " until you press this."
                or "Auto-refresh is on. What does it by itself: " .. FM.AutoTriggersText(own and true) .. " (Settings > General). Everything else waits for this button.", 1, 1, 1, true)
            local waits = FM.TabWaits(tab)
            if waits then GameTooltip:AddLine(FM.CancelText(tab, waits) or "Waiting: " .. waits .. ".", 1, 0.82, 0, true) end
        end
        local since = tab.picks and SincePlan()
        if since then GameTooltip:AddLine(since .. " since the plan.", 1, 0.82, 0, true) end
        GameTooltip:Show()
    end, "shift")

    -- the headers, the rows and the footer; the summary line is Picks' plan's under its budget row, Flip's age line
    CreateParts(view)
    -- hovering Picks' summary shows the budget and whose gold (FRV-36, FRV-95)
    local summaryZone = CreateFrame("Frame", nil, f)
    summaryZone:SetPoint("LEFT", f, "TOPLEFT", 14, SUMMARY_Y)
    summaryZone:SetPoint("RIGHT", f, "TOPRIGHT", -14, SUMMARY_Y)
    summaryZone:SetHeight(ROW_H)
    summaryZone:EnableMouse(true)
    FM.TableTip(summaryZone, function(self)
        local funds = FM.trade and FM.trade.pickFunds
        if not funds then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        BudgetTooltip(funds, "The plan's budget")
        ProfitTooltip(FM.trade.pickProfit)
        -- the plan's totals too: with both boxes of a pair checked and a short plan the line can be longer than the window
        -- and lose its end (FRV-126, FRV-133)
        if (FM.trade.pickPlan or 0) > 0 then
            GameTooltip:AddDoubleLine("Needs", Money(FM.trade.pickNeed), 1, 0.82, 0, 1, 1, 1)
            -- the deposits of its listings, paid from your gold too (FRV-250)
            if (FM.trade.pickDeposits or 0) > 0 then
                GameTooltip:AddDoubleLine("Deposits", Money(FM.trade.pickDeposits), 1, 0.82, 0, 1, 1, 1)
            end
            FM.PlanBudgetTip(GameTooltip, FM.trade)
            GameTooltip:AddDoubleLine("Expected", P1g(FM.trade.pickExpected), 1, 0.82, 0, 1, 1, 1)
        end
        -- fewer picks than "Picks [Y]" (FRV-133): why; a dynamic count (FRV-268): why it chose that many
        local short = FM.trade.pickShort
        local n = FM.trade.pickPlan or 0
        if FM.trade.pickDynamic then
            local why = FM.trade.pickCountWhy
            if n > 0 and FM.PICKS_COUNT_UI.Text(why, n) and FM.PICKS_COUNT_UI.Tip(why) then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(string_format("%d pick%s, chosen dynamically: %s", n, n == 1 and "" or "s", FM.PICKS_COUNT_UI.Text(why, n)))
                GameTooltip:AddLine(FM.PICKS_COUNT_UI.Tip(why), 1, 1, 1, true)
            end
        elseif short and SHORT_TIP[short] and n > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string_format("%d of %d picks: %s", FM.trade.pickPlan, FM.trade.pickSlots or 0, SHORT_TEXT[short]))
            GameTooltip:AddLine(SHORT_TIP[short], 1, 1, 1, true)
        end
        -- no pick at all (FRV-417, FRV-402): the reason that applies (no recipes, too few scans, the budget, Crafting
        -- diversity), as the empty list says it
        local empty = n == 0 and FM.PICKS_COUNT_UI.Empty(FM.trade)
        if empty and empty.tip then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(empty.head)
            GameTooltip:AddLine(empty.tip, 1, 1, 1, true)
        end
        -- FRV-282: the picks the plan before had that this one dropped, and why
        local nLeft, leftLine = FM.PICKS_COUNT_UI.Left(FM.trade)
        if leftLine then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(leftLine, 1, 0.6, 0.2, true)
            for i, e in ipairs(nLeft > 1 and FM.trade.pickLeft or {}) do
                if i > 6 then break end -- a few are enough to say why
                GameTooltip:AddLine(string_format("%s: %s", FM.GetName(e.key) or e.key, tostring(e.why)), 1, 1, 1, true)
            end
        end
        -- FRV-243: a candidate refused for its share judged again with the gold of the empty places, and the result
        local wide = type(FM.trade.pickWide) == "table" and FM.trade.pickWide or nil
        if wide then
            for key, share in pairs(wide.got or {}) do
                GameTooltip:AddLine(FM.PICKS_COUNT_UI.WideText(wide, key, share), 1, 1, 1, true)
            end
            local shown = 0
            for key, gold in pairs(wide.no or {}) do
                shown = shown + 1
                if shown > 3 then break end -- a few are enough to say why
                GameTooltip:AddLine(string_format("%s is no pick even with the gold of the empty places (%s).",
                    FM.GetName(key) or key, Money(gold)), 0.6, 0.6, 0.6, true)
            end
        end
        if FM.trade.pickAt then
            GameTooltip:AddLine(string_format("Planned at %s: the plan keeps this gold and budget until %s.",
                date("%H:%M", FM.trade.pickAt), FM.NextPlanText()), 0.6, 0.6, 0.6, true)
        end
        FM.AddCutText(GameTooltip, f.summary) -- (the line itself, whole)
        GameTooltip:Show()
    end, "hover")
    summaryZone:Hide()
    f.summaryZone = summaryZone
    f.summaryTip = FM.FitTip(f.summary) -- Flip's, Upgrades' and Level up's line where it is cut
    FM.TourAnchor("table.summary", summaryZone) -- the guided tour's picks-plan step (core/Tour.lua, FRV-163)
    -- Picks: "  ·  2 hidden" after the footer's line (FRV-193, FRV-627): the picks you hid; a click ends their time (they
    -- come back with the next plan), its tooltip lists them
    local hiddenPicks = CreateFrame("Button", nil, f)
    hiddenPicks:SetHeight(14)
    hiddenPicks:SetPoint("LEFT", f.footer, "RIGHT", 0, 0)
    hiddenPicks.text = Text(hiddenPicks, "GameFontHighlightSmall", "LEFT", 0, 0)
    FM.FitText(hiddenPicks.text, "", 1)
    hiddenPicks.text:SetTextColor(HINT_R, HINT_G, HINT_B) -- the light blue of the click hints: it can be clicked
    hiddenPicks:SetScript("OnClick", function()
        local n = FM.ShowHiddenPicks()
        FM.Print(n == 1 and "1 pick no longer hidden, the next plan counts with it."
            or string_format("%d picks no longer hidden, the next plan counts with them.", n))
        FM.RefreshTable()
    end)
    FM.TableTip(hiddenPicks, function(self)
        local list = FM.TableHiddenPicks()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(#list == 1 and "1 pick hidden" or string_format("%d picks hidden", #list))
        for _, h in ipairs(list) do
            GameTooltip:AddDoubleLine(Name(h.key), "until " .. date("%H:%M", h.e.till), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddLine("After that the next plan looks at it again (Settings > Picks: Hide plan for sets how long).", 0.6, 0.6, 0.6, true)
        GameTooltip:AddLine(FM.GuideHint("hidden.show"), HINT_R, HINT_G, HINT_B, true)
        GameTooltip:Show()
    end, "hover") -- a text that can be clicked: the picks it counts, on hover (FRV-186)
    hiddenPicks:Hide()
    f.hiddenPicks = hiddenPicks

    -- "x min ago" stays fresh, and the numbers follow a newer snapshot while the table stays open
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 15 then
            elapsed = 0
            -- a ticked trigger of Auto-refresh that is due (returns at once when none is)
            FM.TableEnsure(true)
            T.ShowStatus()
            -- Flip and Upgrades: the age line comes, goes and counts up with the latest snapshot; every tab: what waits
            -- for Refresh (its glow, the text of an empty list) also when no event draws the table (FRV-673: your kills
            -- and your level on Farm)
            local tab = CurrentTab()
            if (tab.id == "flips" or tab.upgrades) and FlipStaleText(tab) ~= view.stale
                or (FM.TabWaits and FM.TabWaits(tab) or nil) ~= view.waits then Render() end
        end
    end)
    -- closing the table closes the filters dialog; opening it again opens only the table (not on Alt+Z: the table is
    -- still shown then)
    f:SetScript("OnHide", function(self)
        if self:IsShown() then return end
        openedByAH = false
        view.filtersOpen = false
        if FM.FiltersDialogSync then FM.FiltersDialogSync(nil) end
    end)
    f:SetScript("OnShow", function()
        FM.TableEnsure()
        view.rowsCache = nil
        view.opened = true -- (FM.OpenTable)
        Render()
        if FM.FlipCheckFollow then FM.FlipCheckFollow() end -- the live check of the plan's flips (scan/FlipCheck.lua)
    end)
    f:Hide()
    -- after its own OnShow / OnHide: the layer of "Marketplace window priority", raised when clicked (FRV-219)
    if FM.LayerRegister then FM.LayerRegister(f, "market", true, Place) end
end

function FM.OpenTable(tab)
    -- the marketplace off (FRV-253): every way in (U, the AH's button, /ffm, /ffm upgrades, the settings page) says so
    if FM.MarketEnabled and not FM.MarketEnabled() then
        FM.PrintPartOff("market")
        return
    end
    -- a tab asked for by its id, also an id of before 1.89 (FRV-327, FRV-328: "vendor", "favs", "watch", "ignored");
    -- a tab hidden in Settings > Tabs opens nothing and says so in one chat line (FRV-330)
    local id, list
    if tab then
        id, list = FM.TableTabOf(tab)
        local own = id and TAB_BY_ID[id]
        if own and (not FM.TableTabChecked(id) or own.ahPage and FM.UseAuctionatorTabs()) then
            FM.TableHiddenLine(id)
            return
        end
        -- a page of the Auction House window (FRV-806, FRV-808): its tab there, the marketplace stays as it is
        if own and own.ahPage then
            if not FM.ahOpen then
                FM.Print("Open the Auction House: " .. own.label .. " is a tab of its window.")
            elseif not (FM.AHTabSelect and FM.AHTabSelect(id)) then
                FM.PrintError("Failed to open the " .. own.label .. " tab.")
            end
            return
        end
    end
    if not FM.realm then FM.R() end
    if not view.frame then
        local ok, err = pcall(CreateTable)
        if not ok then
            FM.PrintError("Failed to create the marketplace window: " .. tostring(err))
            return
        end
        FM.TourAnchor("table.window", view.frame) -- what the tour's steps cover and bring to the front (ui/TourCover.lua)
    end
    if id then view.tab = id end
    -- a list of Items, or Learn's Level up (FRV-539)
    if list and id == "learn" then
        if FM.SetTableLearnList then FM.SetTableLearnList(list) end
    elseif list and FM.SetTableItemsList then
        FM.SetTableItemsList(list)
    end
    -- a window already open gets the tab's own pass here (FRV-908), one that opens by its OnShow, which draws it too: once per
    -- opening (FRV-1218). With the whole UI hidden (Alt+Z) no OnShow comes yet
    view.opened = nil
    if view.frame:IsShown() then FM.TableEnsure() else view.frame:Show() end
    if view.opened then return end
    view.rowsCache = nil
    Render()
end

-- A tab opened by its id from the settings page (a result of its search, FRV-1354), above the options, with its Filters window
-- when filters is true. "learn" and "database" are their first lists, whatever list they showed last (FM.OpenTable keeps it)
function FM.OpenTableAt(id, filters)
    if id == "learn" and FM.SetTableLearnList then FM.SetTableLearnList("learn") end
    if id == "database" and FM.SetTableItemsList then FM.SetTableItemsList("all") end
    FM.OpenTable(id)
    if not FM.TableShown() or CurrentTab().id ~= id then return end -- (off, hidden or a tab of the Auction House: the chat says so)
    if filters then
        view.filtersOpen = true
        Render()
    end
    if FM.LayerLift then FM.LayerLift(view.frame) end
end

-- The options closed: the marketplace is back in its own layer
function FM.TableDrop()
    if view.frame and FM.LayerDrop then FM.LayerDrop(view.frame) end
end

-- "<Tab> is hidden: Settings > Tabs" (FRV-330), for whatever would open a hidden tab
function FM.TableHiddenLine(id)
    local tab = TAB_BY_ID[id]
    FM.Print((tab and tab.label or tostring(id)) .. " is hidden: Settings > Tabs"
        .. (tab and tab.ahPage and FM.UseAuctionatorTabs() and " (Use Auctionator tabs on the auction house)" or ""))
end

-- The tab saved last, before the first open of a session (an id of before 1.89 as the strip has it now: FM.TableTabOf);
-- one hidden since, or a tab of the AH's window (FRV-808), gives way to the first tab shown (Render)
local function LoadSavedTab()
    if view.frame then return end
    local id = FM.TableTabOf(Settings().tableTab)
    if id then view.tab = id end
end

-- "Open the marketplace when the AH opens" (FRV-596, off by default): once per visit, so a window you close stays
-- closed until the next one (the AH's open event can come again within a visit). "Close it with the AH" closes only a
-- window this opened: closed and opened again by you, it is yours (the window's OnHide)
local function OpenWithAH()
    if visited then return end
    visited = true
    if not Settings().openWithAH or not FM.MarketEnabled() then return end
    -- a moment later, once Blizzard has shown its AH window
    C_Timer.After(0, function()
        if not (FM.ahOpen and FM.MarketEnabled()) or FM.TableShown() then return end
        LoadSavedTab()
        FM.OpenTable()
        openedByAH = FM.TableShown()
    end)
end

local function CloseWithAH()
    visited = false
    local opened = openedByAH
    openedByAH = false
    if opened and Settings().openWithAH and Settings().closeWithAH then FM.CloseTable() end
end

-- What the window says and its clicks do differ at the AH (the text before the first scan, a row's search): drawn again at once
-- (FM.ahOpen is set by scan/DeepScan.lua's handlers, registered before these)
FM.On("AUCTION_HOUSE_SHOW", function()
    Render()
    OpenWithAH()
end)
FM.On("AUCTION_HOUSE_CLOSED", function()
    CloseWithAH()
    Render()
end)

-- The marketplace turned off (FRV-253): its window closes (its filters dialog with it)
function FM.CloseTable()
    if FM.TableShown() then view.frame:Hide() end
end

function FM.ToggleTable()
    if FM.TableShown() then
        view.frame:Hide()
    else
        LoadSavedTab()
        FM.OpenTable()
    end
end
