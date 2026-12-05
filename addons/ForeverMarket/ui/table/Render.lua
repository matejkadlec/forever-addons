local _, FM = ...

-- Drawing the window (Render), the Profit graph in place of a table, and the functions the other files and the
-- tests call to draw again, select a tab or find an item
local T = FM.TableUI

local type = type
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_max = math.max
local math_min = math.min
local string_format = string.format

local W, ROW_H, ROWS, TOP, FILTER_Y, LINE_Y, SUMMARY_Y = T.W, T.ROW_H, T.ROWS, T.TOP, T.FILTER_Y, T.LINE_Y, T.SUMMARY_Y
local H, GREY, RED, view, Icon, Name = T.H, T.GREY, T.RED, T.view, T.Icon, T.Name
local TAB_STRIP, TAB_BY_ID = T.TAB_STRIP, T.TAB_BY_ID
local Settings, CurrentTab, BuildRows = T.Settings, T.CurrentTab, T.BuildRows
local HEAD, RowLines, RowId = T.HEAD, T.RowLines, T.RowId
local LayoutFilters = T.LayoutFilters
local ColumnX, ListShift, FlipStaleText, ShownCount = T.ColumnX, T.ListShift, T.FlipStaleText, T.ShownCount
local VisibleRows, LayoutColumns, StatusText, FooterText = T.VisibleRows, T.LayoutColumns, T.StatusText, T.FooterText
local PickSummary, StepsText, SECTION_TEXT, AmountShow = T.PickSummary, T.StepsText, T.SECTION_TEXT, T.AmountShow

-- Where the Profit graph sits: from under the filter row to above the footer
local GRAPH_GEO = { x = 14, y = FILTER_Y - 30, w = W - 28, h = H + FILTER_Y - 30 - 34, filterY = FILTER_Y }

-- The Profit tab: no table, no filters, the graph panel instead
local function RenderGraph(tab)
    for _, header in ipairs(T.frame.headers) do header:Hide() end
    for _, button in ipairs(T.frame.rows) do button:Hide() end
    for _, w in ipairs({ T.frame.filtersButton, T.frame.rarities, T.frame.prof,
        T.frame.budget, T.frame.summaryZone, T.frame.empty, T.frame.summary, T.frame.autoRefresh, T.frame.autoRefresh.label, T.frame.keepEdits,
        T.frame.keepEdits.label, T.frame.searchAll,
        T.frame.continent, T.frame.zone, T.frame.hiddenPicks }) do
        w:Hide()
    end
    if FM.UpgradesShowFilters then FM.UpgradesShowFilters(T.frame, false) end
    if FM.UpgradesShowOverlay then FM.UpgradesShowOverlay(T.frame, false) end -- the scoring overlay (FRV-293)
    if FM.DatabaseShowFilters then FM.DatabaseShowFilters(T.frame, false) end
    if FM.SellShowBar then FM.SellShowBar(T.frame, false) end
    if FM.AuctionsShowBar then FM.AuctionsShowBar(T.frame, false) end
    if FM.TableViewShow then FM.TableViewShow(T.frame, nil) end
    if FM.FiltersDialogSync then FM.FiltersDialogSync(nil) end
    if FM.FilterRowLayout then FM.FilterRowLayout(T.frame, nil) end -- the row filters (FRV-326) hidden
    TAB_STRIP.Select(T.frame)
    FM.PerfShow(T.frame, true, GRAPH_GEO)
    T.frame.status:SetText(StatusText())
    T.frame.footer:SetText(FM.PerfFooter())
end

-- Picks (or Learn, whose green arrows come from the plan) shown without a plan: a locked plan is never made by an
-- automatic pass, so the first view plans once. Not while a pass runs (it plans when it started with the tab shown)
-- and not after one failed
local function EnsurePlan(tab)
    local trade = FM.trade
    if not ((tab.picks or tab.learn) and trade) or trade.empty or trade.busy or trade.err or trade.picks then return false end
    if FM.TradeBusy and FM.TradeBusy() then return false end
    FM.PlanPicks()
    return true
end

local Render

Render = function()
    if not T.frame or not T.frame:IsShown() then return end
    -- the tabs Settings > Tabs and the AH leave shown (FRV-330); the tab shown hidden gives way to the first tab shown,
    -- its filters dialog closes with it
    TAB_STRIP.Refresh(T.frame)
    if not FM.TableTabVisible(view.tab) then
        view.tab = TAB_STRIP.First()
        view.offset, view.filtersOpen, T.rowsCache = 0, false, nil
        if TAB_BY_ID[view.tab].farm and FM.EnsureFarm then FM.EnsureFarm() end
    end
    local tab = CurrentTab()
    -- the plan's pass shows "Computing..." and renders itself
    if EnsurePlan(tab) then return end
    local graph = (tab.graph and FM.PerfShow) and true or false
    T.frame.search:SetShown(not graph)
    -- the tab's own search text (FRV-26); not while you type in it
    if not T.frame.search:HasFocus() and (T.frame.search:GetText() or "") ~= (view.search[tab.gearOf or tab.id] or "") then
        T.frame.search:SetText(view.search[tab.gearOf or tab.id] or "")
    end
    T.frame.headerLine:SetShown(not graph)
    T.frame.refresh:SetShown(not graph) -- it reads recipes and vendors again: nothing for the graph
    if graph then return RenderGraph(tab) end
    if FM.PerfShow then FM.PerfShow(T.frame, false) end
    if not T.rowsCache then T.rowsCache = BuildRows() end
    view.stale = FlipStaleText(tab) -- before the layout: the line moves the header and the list down
    local total = #T.rowsCache
    local visible = VisibleRows(tab)
    local shown = ShownCount(tab)
    view.offset = math_max(0, math_min(view.offset, math_max(0, total - visible)))
    if tab.picks then
        -- a pick's steps never open the list: show the pick above them (at the end: the next line instead)
        local first = T.rowsCache[view.offset + 1]
        if first and first.stepsOf then
            view.offset = view.offset + ((view.offset + visible >= total) and 1 or -1)
        end
    end
    LayoutColumns()
    -- above the header: the budget row and the plan's summary on Picks, the age of the prices on Flip once they are old
    T.frame.summary:SetShown((tab.picks or view.stale) and true or false)
    T.frame.summary:ClearAllPoints()
    T.frame.summary:SetPoint("LEFT", T.frame, "TOPLEFT", 18, tab.picks and SUMMARY_Y or LINE_Y)
    -- never past the edge; Picks' summary has its whole line (FRV-221: both checkboxes sit in the budget row)
    T.frame.summary:SetPoint("RIGHT", T.frame, "TOPRIGHT", -18, tab.picks and SUMMARY_Y or LINE_Y)
    T.frame.summaryZone:SetShown(tab.picks and true or false)
    if tab.picks then
        T.frame.summary:SetText(PickSummary())
        -- a line too long for the window is cut off at its end ("expected ..."): the budget in its short form then
        -- (the width is documented SecretWhenAnchoringSecret: guarded, though nothing here is anchored to a secret)
        local width = T.frame.summary.GetUnboundedStringWidth and T.frame.summary:GetUnboundedStringWidth()
        if width and not FM.IsSecret(width) and type(width) == "number" and width > W - 36 then
            T.frame.summary:SetText(PickSummary(true))
        end
    elseif view.stale then
        T.frame.summary:SetText(view.stale)
    end
    -- the steps line under a pick starts where the pick's name does (after its icon)
    local stepsX = tab.picks and (ColumnX(tab.columns, 2) - 14 + 22) or 24
    for i, button in ipairs(T.frame.rows) do
        local row = i <= visible and T.rowsCache[view.offset + i] or nil
        local amountRow -- the pick whose amount this line's input sets, when it has one
        local statusKind -- the status icon of this line's pick (FRV-188): "warn", "loss" or nil
        -- a section line is no row: no tooltip, no click, no highlight
        button.row = row and not row.section and (row.stepsOf or row) or nil
        local highlight = button:GetHighlightTexture()
        if highlight then highlight:SetAlpha((row and row.section) and 0 or 1) end
        -- the Sell tab's selected row stays lit (FRV-50: the post bar's row), so does the Database row of the item a
        -- Ctrl+Alt+click found (FRV-77), whose numbers are worked out now when they are older than the data
        if tab.database and row and FM.DatabaseFresh then FM.DatabaseFresh(row) end
        if (tab.sell and row and FM.SellIsSelected and FM.SellIsSelected(row)) or (tab.database and row and view.found == row.key) then
            button:LockHighlight()
        else
            button:UnlockHighlight()
        end
        button.wide:Hide()
        -- a row's own tint (FRV-136: a sold auction green, as Auctionator's Auctions tab)
        if row and row.tint then button.tint:SetColorTexture(row.tint[1], row.tint[2], row.tint[3], row.tint[4]) end
        button.tint:SetShown((row and not row.section and row.tint) and true or false)
        if row and (row.section or row.stepsOf) then
            button.icon:Hide()
            for _, cell in ipairs(button.cells) do cell:Hide() end
            button.wide:ClearAllPoints()
            button.wide:SetPoint("LEFT", button, "LEFT", row.section and 4 or stepsX, 0)
            button.wide:SetPoint("RIGHT", button, "RIGHT", -4, 0)
            button.wide:SetText(row.section and (HEAD .. SECTION_TEXT[row.section] .. "|r") or StepsText(row.stepsOf))
            button.wide:Show()
            button:Show()
        elseif row then
            for c, cell in ipairs(button.cells) do cell:SetShown(c <= shown and tab.columns[c] ~= nil) end
            local icon = Icon(row.key)
            button.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            button.icon:SetShown(not tab.inlineIcon)
            for c, cell in ipairs(button.cells) do
                local col = c <= shown and tab.columns[c] or nil
                if col and col.status then
                    local ok, kind = pcall(FM.TablePickStatus, row)
                    statusKind = ok and kind or nil
                end
                if col then
                    local ok, text = pcall(col.text, row)
                    -- a flip pick found gone (FRV-214), a Flip row with old prices (FRV-135): its numbers grey
                    if ok and (row.gone or (tab.id == "flips" and FM.FlipStale(row))) then text = GREY .. tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r" end
                    cell:SetText(ok and text or (RED .. "err|r"))
                    -- an amount that can be set is an input in place of the text (FRV-154)
                    if col.edit and row.amountEdit then
                        cell:Hide()
                        amountRow = row
                    end
                end
            end
            button:Show()
        else
            button:Hide()
        end
        AmountShow(button.amount, amountRow)
        -- a running auction's ban icon (FRV-51, ui/AuctionsCancel.lua), on the Auctions tab only
        if FM.AuctionsShowRowButton then FM.AuctionsShowRowButton(button, tab.auctions and button.row or nil) end
        local status = button.status
        status.kind = statusKind
        status.warn:SetShown(statusKind == "warn")
        status.loss:SetShown(statusKind == "loss")
        status:SetShown(statusKind ~= nil)
    end
    TAB_STRIP.Select(T.frame)
    -- the filters dialog of Picks, Craft, Learn (FRV-89) and Farm (FRV-298): each tab its own ("Filters"; FRV-277); Flip
    -- has its filters in the row only (FRV-326), so no button
    local filterTab = FM.FiltersInDialog and FM.FiltersInDialog(tab.id) or false
    T.frame.filtersButton:SetShown(filterTab)
    if FM.FiltersDialogSync then FM.FiltersDialogSync(filterTab and tab.id or nil) end
    -- Rarities of Picks, Craft, Flip, Learn and Items (FRV-278, FRV-290): each tab its own selection
    T.frame.rarities:SetShown(FM.RARITY_TABS[tab.id] and true or false)
    T.frame.prof:SetShown((tab.crafts or tab.picks or tab.learn) and true or false) -- the profession: recipes only
    -- the place filter (FRV-99): on Flip (the Vendor tab's until 1.88, FRV-327) and Picks, only while their vendor flips
    -- are on (greyed out, not hidden)
    local placeTab = FM.PLACE_TABS[tab.id] and true or false
    local placeOff = placeTab and FM.TableFilters(tab.id).noVendor and true or false
    for _, dd in ipairs({ T.frame.continent, T.frame.zone }) do
        dd:SetShown(placeTab)
        dd:SetEnabled(placeTab and not placeOff)
        dd:SetAlpha(placeOff and 0.5 or 1)
        if placeTab and dd.GenerateMenu then dd:GenerateMenu() end -- the saved place's names
    end
    T.frame.searchAll:SetShown((tab.favs and not tab.ignored) and true or false)
    -- Items: its list's dropdown (FRV-328), with every list's count now
    if T.frame.itemsList then
        local items = (tab.database or tab.listOf == "database") and true or false
        T.frame.itemsList:SetShown(items)
        if items and T.frame.itemsList.GenerateMenu then T.frame.itemsList:GenerateMenu() end
    end
    -- Auto-refresh is checked while the plan is not held (FM.PicksLocked, FRV-221)
    T.frame.autoRefresh:SetShown(tab.picks and true or false)
    T.frame.autoRefresh.label:SetShown(tab.picks and true or false)
    T.frame.autoRefresh:SetChecked(not FM.PicksLocked())
    T.frame.keepEdits:SetShown(tab.picks and true or false)
    T.frame.keepEdits.label:SetShown(tab.picks and true or false)
    T.frame.keepEdits:SetChecked(FM.PicksLockManual())
    -- the budget row (FRV-95, FRV-126): the saved values (not in a box you type in), the checked boxes' inputs on, an
    -- unchecked one's greyed out
    T.frame.budget:SetShown(tab.picks and true or false)
    if tab.picks then
        local s = Settings()
        FM.PICKS_COUNT_UI.Refresh(T.frame, s) -- greyed with the plan's count while it is dynamic (FRV-268)
        for _, w in ipairs({ T.frame.investPair, T.frame.profitPair }) do
            local pair = FM.PICK_PAIRS[w.pair]
            local manualOn = s[pair.manual] == true
            local pctOn = s[pair.pct] ~= false or not manualOn
            if not w.pct:HasFocus() then w.pct:SetText(tostring(s[w.pctKey] or w.pctDefault)) end
            local money = FM.MoneyInput
            local amount = tonumber(s[w.amountKey]) or 0
            if money and not money.Focused(w.manual) and money.Read(w.manual) ~= amount then money.Write(w.manual, amount) end
            -- a value snapped to the most in orange, until the next change (FRV-250)
            w.pct:SetTextColor(FM.TableBudgetColor(w, "pct"))
            for _, box in ipairs(money and money.Boxes(w.manual) or {}) do box:SetTextColor(FM.TableBudgetColor(w, "amount")) end
            w.pctCheck:SetChecked(pctOn)
            w.manualCheck:SetChecked(manualOn)
            w.pct:SetEnabled(pctOn)
            w.pct:SetAlpha(pctOn and 1 or 0.45)
            w.sign:SetAlpha(pctOn and 1 or 0.45)
            if money then money.Enabled(w.manual, manualOn) end
        end
    end
    if T.frame.prof.GenerateMenu then T.frame.prof:GenerateMenu() end -- the selected profession's name
    -- Upgrades: Level, Rarities, Slots, Spec and Best per slot (ui/Upgrades.lua), only on that tab
    if FM.UpgradesShowFilters then FM.UpgradesShowFilters(T.frame, (tab.upgrades and not tab.gearView) and true or false) end
    -- the list dimmed with a progress bar while Pawn scores (FRV-293): over the header and the rows, from the header's
    -- top to the last row's bottom
    if FM.UpgradesShowOverlay then
        FM.UpgradesShowOverlay(T.frame, (tab.upgrades and not tab.gearView) and true or false, 14, TOP + 24 - ListShift(tab),
            W - 14, TOP - ROWS * ROW_H)
    end
    -- Database: its Level boxes right of Rarities (FRV-77, ui/Database.lua)
    if FM.DatabaseShowFilters then FM.DatabaseShowFilters(T.frame, tab.database and true or false) end
    -- Sell: the post bar under its list (FRV-50, ui/Sell.lua)
    if FM.SellShowBar then FM.SellShowBar(T.frame, tab.sell) end
    -- Auctions: Undercut scan and Cancel undercut above its header (FRV-51, ui/AuctionsCancel.lua)
    if FM.AuctionsShowBar then FM.AuctionsShowBar(T.frame, tab.auctions) end
    -- Favorites and Ignored: the Marketplace / Gear dropdown left of Refresh (FRV-207)
    if FM.TableViewShow then FM.TableViewShow(T.frame, tab) end
    LayoutFilters(T.frame, tab)
    T.frame.status:SetText(StatusText())
    T.frame.footer:SetText(FooterText(total))
    -- Picks: the flip picks you hid (FRV-193), "  ·  2 hidden" right after the line; a click shows them again
    local hidden = T.frame.hiddenPicks
    local hiddenN = tab.picks and #FM.TableHiddenFlips() or 0
    local hiddenW = 0
    if hiddenN > 0 then
        hidden.text:SetText(string_format("  ·  %d hidden", hiddenN))
        hiddenW = hidden.text.GetUnboundedStringWidth and hidden.text:GetUnboundedStringWidth() or 60
        hidden:SetWidth(hiddenW)
        hidden:Show()
    else
        hidden:Hide()
    end
    -- a line too long for the window takes the shorter form of its note, so the Shift hint at its end is never cut
    local footerWidth = T.frame.footer.GetUnboundedStringWidth and T.frame.footer:GetUnboundedStringWidth()
    if type(footerWidth) == "number" and footerWidth + hiddenW > W - 32 then T.frame.footer:SetText(FooterText(total, true)) end
    -- Upgrades says why its list is empty also before the first deep scan (no Pawn, no scale, no gear data, ...)
    if total == 0 and (tab.upgrades or tab.auctions or not (FM.trade and FM.trade.empty)) then
        local busy = FM.trade and FM.trade.busy or (FM.TradeBusy and FM.TradeBusy()) or (tab.farm and FM.FarmBusy and FM.FarmBusy())
        local text = busy and "Computing..." or "Nothing here right now."
        if tab.upgrades and FM.UpgradesEmptyText then text = FM.UpgradesEmptyText() end
        if tab.watch and FM.WatchEmptyText then text = FM.WatchEmptyText() end -- how to add the first watch (FRV-146)
        if tab.sell and FM.SellEmptyText then text = FM.SellEmptyText() end
        if tab.auctions and FM.AuctionsEmptyText then text = FM.AuctionsEmptyText() end -- FRV-136
        if tab.database and FM.DatabaseEmptyText then text = FM.DatabaseEmptyText(view.search.database, view.found) end
        if tab.gearView and FM.GearViewEmptyText then
            text = FM.GearViewEmptyText(tab.gearOf) -- the Gear view (FRV-207): its own words, Pawn's from the Upgrades tab
        elseif tab.ignored and not busy and FM.IgnoredTabCount() == 0 then
            text = "No ignored items: right-click a row in any tab > Ignore this item."
        elseif tab.favs and not tab.ignored and not busy then
            text = "No favorites yet: right-click a row in any tab > Favorize this item."
        end
        if tab.farm and not busy and FM.farm and FM.farm.questie == false then
            text = "No Questie mob data: the tab fills from your own kills as you farm."
        end
        -- Picks with every kind of pick excluded (FRV-209): this, also while a pass runs
        if tab.picks and FM.PicksAllExcluded() then
            text = "You've excluded all kinds of profits. Include them again in filter settings to see picks."
        end
        T.frame.empty:SetText(GREY .. text .. "|r")
        T.frame.empty:Show()
    else
        T.frame.empty:Hide()
    end
end

function FM.RefreshTable()
    -- after a click on a ban icon the Auctions tab keeps its rows under the pointer; it draws when the pointer leaves
    -- the list (FRV-51, ui/AuctionsCancel.lua)
    if FM.AuctionsHold and FM.AuctionsHold() then return end
    T.rowsCache = nil
    if T.frame and T.frame:IsShown() then Render() end
    -- new data or a new Min. price: the price graph follows (it draws again only when something changed)
    if FM.PriceGraphRefresh then FM.PriceGraphRefresh() end
    -- and the sticky row tooltips, as "Auto-refresh" says (ui/StickyTooltip.lua)
    if FM.StickyRefresh then FM.StickyRefresh() end
end

-- The quality of an item drawn white arrived (FRV-275, core/Store.lua FM.ItemQuality): the shown rows are drawn again
-- from the rows they have (no new plan, no new rows), at most four times a second
function FM.QualityArrived()
    if view.qualityRedraw or not (T.frame and T.frame:IsShown()) then return end
    view.qualityRedraw = true
    C_Timer.After(0.25, function()
        view.qualityRedraw = false
        if T.frame and T.frame:IsShown() and T.rowsCache then Render() end
    end)
end

-- Favorites or Ignored switched between Marketplace and Gear (FRV-207): the list from its top, in the other view
function FM.TableViewChanged()
    view.offset = 0
    FM.RefreshTable()
end

-- A filter of a tab changed (its filters dialog, FRV-89; its Rarities, FRV-278): Picks plans again, also while its plan
-- is held, Farm computes again (its level range and elites, FRV-298), the table shows the current tab again
function FM.TableFiltersChanged(setName)
    view.offset = 0
    if setName == "picks" then FM.PlanPicks() end
    if setName == "farm" and FM.FarmFiltersChanged then FM.FarmFiltersChanged() end
    FM.RefreshTable()
end

-- The filters dialog was closed by its X or Esc: the buttons open it again
function FM.FiltersDialogClosed()
    view.filtersOpen = false
end

-- Whether the filters dialog should be open (the table shows it on Picks, Craft, Flip, Learn and Farm)
function FM.FiltersWanted()
    return view.filtersOpen and true or false
end

-- The refresh button of the table and of every sticky window: recipes and vendors read again, a new Picks plan
function FM.TableRefresh()
    FM.sources = nil
    FM.PlanPicks()
    FM.RefreshTable()
end

-- A sticky window's lines from the data now: its row looked up again in its tab (nil: the row is gone, no longer a
-- pick or filtered out)
function FM.StickyContent(tabId, id)
    local tab = TAB_BY_ID[tabId]
    if not tab then return nil end
    for _, row in ipairs(BuildRows(tab, true)) do
        if RowId(tab, row) == id then return RowLines(tab, row) end
    end
    return nil
end

-- The table is open (trade/Sources.lua: a change of your bags or bank plans again while it shows, FRV-98)
function FM.TableShown()
    return T.frame ~= nil and T.frame:IsShown() and true or false
end

-- The table is open on Picks or Learn: a pass without a plan yet plans then (trade/Calc.lua)
function FM.PicksShown()
    local tab = T.frame ~= nil and T.frame:IsShown() and CurrentTab()
    return tab and (tab.picks or tab.learn) and true or false
end

local function SelectTab(id)
    view.tab = id
    view.offset = 0
    if TAB_BY_ID[id] and TAB_BY_ID[id].farm and FM.EnsureFarm then FM.EnsureFarm() end
    Settings().tableTab = id
    T.rowsCache = nil
    Render()
end
FM.TableSelectTab = SelectTab -- for the tests (the stubs cannot build the window)

-- A tab's id as saved or asked for, as the strip has it now (FRV-327, FRV-328): the Vendor tab's is Flip's, Favorites',
-- Watchlist's and Ignored's are Items with that list. Returns the tab's id and the list, or nil for an unknown id
function FM.TableTabOf(id)
    if id == "vendor" then return "flips" end
    local tab = TAB_BY_ID[id]
    if tab and tab.listOf then return tab.listOf, tab.gearOf or tab.id end
    if TAB_STRIP.Own(id) then return id end
    return nil
end

-- Items shows another list (its dropdown, FRV-328): from its first row, with that list's own search text and sort
function FM.TableItemsListChanged()
    view.offset = 0
    T.rowsCache = nil
    Render()
end

-- The id of the tab shown, nil while the window is closed (ui/Upgrades.lua: its gold and Pawn follow it); a list of
-- Items and a Gear view by their list's id ("favs", "watch", "ignored"; FRV-328)
function FM.TableTabShown()
    if not (T.frame ~= nil and T.frame:IsShown()) then return nil end
    local tab = CurrentTab()
    return tab.gearOf or tab.id
end

-- Ctrl+Alt+click on an item anywhere (FRV-77, ui/Database.lua): the marketplace on its Items tab with the item found:
-- its name in the search box, its row lit and scrolled into view (an item without prices: the empty list says so).
-- Returns true, or false with why (the marketplace is off: it says so in the chat)
function FM.TableFind(key)
    if FM.MarketEnabled and not FM.MarketEnabled() then
        FM.PrintPartOff("market")
        return false, "off"
    end
    -- Items hidden in Settings > Tabs (FRV-330): one chat line, nothing opens
    if not FM.TableTabChecked("database") then
        FM.TableHiddenLine("database")
        return false, "hidden"
    end
    local row = FM.DatabaseRow and FM.DatabaseRow(key)
    view.search.database = row and row.name or Name(key)
    view.found, view.offset = key, 0
    Settings().tableTab = "database"
    -- found among all items, whatever list Items showed (FRV-328)
    if FM.SetTableItemsList then FM.SetTableItemsList("all") end
    FM.OpenTable("database")
    if not (T.frame and T.frame:IsShown()) then return false, "closed" end
    -- its place in the list shown, as near the top as the list allows (Render keeps the last page full)
    for i, r in ipairs(T.rowsCache or {}) do
        if r.key == key then
            view.offset = i - 1
            Render()
            break
        end
    end
    return true
end

-- The item a Ctrl+Alt+click found and the Items tab's search, for the tests
function FM.TableFound()
    return view.found, view.search.database
end

-- The rows of a tab as the table shows them (its search, filters and sort), for the tests; search: a text as if typed
-- into the tab's search box ("" empties it)
function FM.TableRowsOf(tabId, search)
    local tab = TAB_BY_ID[tabId]
    if not tab then return nil end
    if search ~= nil then view.search[tab.gearOf or tabId] = search ~= "" and search or nil end
    return BuildRows(tab)
end

local function Scroll(delta)
    view.offset = view.offset - delta * (CurrentTab().picks and 4 or 3)
    Render()
end

-- Handed on to the files after this one
T.Render, T.SelectTab, T.Scroll = Render, SelectTab, Scroll
