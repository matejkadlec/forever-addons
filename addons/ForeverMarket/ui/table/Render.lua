local _, FM = ...

-- Drawing the window (Render), the Profit graph in place of a table, and the functions the other files and the
-- tests call to draw again, select a tab or find an item
local T = FM.TableUI

local type = type
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local next = next
local string_format = string.format

local W, FILTER_Y, LINE_Y, SUMMARY_Y = T.W, T.FILTER_Y, T.LINE_Y, T.SUMMARY_Y
local H, GREY, view, Name = T.H, T.GREY, T.view, T.Name
local TAB_STRIP, TAB_BY_ID = T.TAB_STRIP, T.TAB_BY_ID
local Settings, CurrentTab, BuildRows, SortBy = T.Settings, T.CurrentTab, T.BuildRows, T.SortBy
local RowLines, RowId = T.RowLines, T.RowId
local LayoutFilters = T.LayoutFilters
local FlipStaleText = T.FlipStaleText
local LayoutColumns, StatusText, FooterText = T.LayoutColumns, T.StatusText, T.FooterText
local PickSummary, MinutesText = T.PickSummary, T.MinutesText
local ListUpdate, ListShow, ListForget, ListShowKey = T.ListUpdate, T.ListShow, T.ListForget, T.ListShowKey
local ShowBusy, BusyDue = T.ShowBusy, T.BusyDue

-- Where the Profit graph sits: from under the filter row to above the footer
local GRAPH_GEO = { x = 14, y = FILTER_Y - 30, w = W - 28, h = H + FILTER_Y - 30 - 34, filterY = FILTER_Y }

-- The window's controls and the tabs that show each of them, one place for every tab (FRV-639): every draw sets every
-- one, on the Profit graph too, so a tab leaves nothing of itself on the next one. Until 1.169 the Profit tab hid a list
-- of its own, which had missed the Picks formula (FRV-369) and Items' list (FRV-328): both stayed over the graph, and
-- could be clicked. A new control of the window is an entry here (its field on the window), or is shown by its file's
-- function in ShowControls. A check's text (label) goes with it
local CONTROLS = {
    search = function(tab) return not tab.graph end,
    headerLine = function(tab) return not tab.graph end,
    refresh = function(tab) return not tab.graph end, -- it reads recipes and vendors again: nothing for the graph
    -- above the header: the plan's summary on Picks, the age of the prices on Flip once they are old, what Farm misses, Level up's route
    -- in sum (FRV-539)
    summary = function(tab) return tab.picks or view.stale or tab.levelUp end,
    summaryZone = function(tab) return tab.picks end,
    budget = function(tab) return tab.picks end, -- the budget row (FRV-95)
    autoRefresh = function(tab) return FM.TableComputes(tab) end, -- in the title bar, over Refresh (FRV-673)
    -- Picks: the picks you hid (FRV-193, FRV-627)
    hiddenPicks = function(tab) return tab.picks and #FM.TableHiddenPicks() > 0 end,
    -- the filters dialog of Picks, Craft, Learn (FRV-89) and Farm (FRV-298): each tab its own ("Filters"; FRV-277); Flip
    -- has its filters in the row only (FRV-326), so no button
    filtersButton = function(tab) return FM.FiltersInDialog and FM.FiltersInDialog(tab.id) end,
    -- Rarities of Picks, Craft, Flip, Learn and Items (FRV-278, FRV-290): each tab its own selection
    rarities = function(tab) return FM.RARITY_TABS[tab.id] end,
    searchAll = function(tab) return tab.favs and not tab.ignored end, -- "Search all at the AH"
}
-- The dropdowns among them, whose text is the saved choice, read again by every draw that shows them
local CONTROL_MENUS = {
    -- the profession and the character (FRV-622): recipes only
    prof = function(tab) return tab.crafts or tab.picks or tab.learn or tab.levelUp end,
    char = function(tab) return tab.crafts or tab.picks or tab.learn or tab.levelUp end,
    formula = function(tab) return tab.picks end, -- the Picks formula (FRV-369)
    itemsList = function(tab) return tab.database or tab.listOf == "database" end, -- Items' list (FRV-328), with every list's count
}

-- Whether a tab's numbers are computed, so Auto-refresh and what waits for Refresh are its (FRV-673): every tab but
-- Buy, Sell, Auctions and Profit, which are drawn from data no pass computes
function FM.TableComputes(tab)
    return not (tab.graph or tab.buy or tab.sell or tab.auctions)
end

-- What waits for Refresh on a tab as its texts say it: "Waiting for Refresh: filters changed." (nil: nothing)
local function WaitsText(tab)
    local waits = FM.TabWaits and FM.TabWaits(tab)
    return waits and ("Waiting for " .. FM.NextPlanText() .. ": " .. waits .. ".") or nil
end
T.WaitsText = WaitsText

-- Shows the controls of a tab and hides every other one, then lays the filter row out
local function ShowControls(tab)
    local f = T.frame
    for controls, menu in pairs({ [CONTROLS] = false, [CONTROL_MENUS] = true }) do
        for name, shows in pairs(controls) do
            local w = f[name]
            if w then
                local on = shows(tab) and true or false
                w:SetShown(on)
                if type(w.label) == "table" then w.label:SetShown(on) end
                if menu and on and w.GenerateMenu then w:GenerateMenu() end
            end
        end
    end
    view.waits = FM.TabWaits and FM.TabWaits(tab) or nil -- the window's tick draws again when it changes
    if FM.TableRefreshGlow then FM.TableRefreshGlow(view.waits ~= nil) end
    -- the filters dialog follows its button
    if FM.FiltersDialogSync then FM.FiltersDialogSync(CONTROLS.filtersButton(tab) and tab.id or nil) end
    -- Upgrades: Level, Rarities, Slots, Spec, Upgrade, BIS, BCS and Set (ui/Upgrades.lua), only on that tab
    if FM.UpgradesShowFilters then FM.UpgradesShowFilters(f, (tab.upgrades and not tab.gearView) and true or false) end
    -- Items: its Level boxes right of Rarities (FRV-77, ui/Database.lua)
    if FM.DatabaseShowFilters then FM.DatabaseShowFilters(f, tab.database and true or false) end
    -- Learn: its list dropdown; Level up: the route's mode, Target skill and Vendor only (FRV-539, FRV-629, ui/LevelUp.lua)
    if FM.LevelUpShow then FM.LevelUpShow(f, tab) end
    -- Sell: the post bar under its list and the listings panel (FRV-50, FRV-734, ui/Sell.lua)
    if FM.SellShowBar then FM.SellShowBar(f, tab.sell) end
    -- Buy: its filter-row controls, the listings panel and the bar (FRV-97, ui/Buy.lua)
    if FM.BuyShow then FM.BuyShow(f, tab.buy) end
    -- Auctions: Undercut scan and Cancel undercut above its header (FRV-51, ui/AuctionsCancel.lua)
    if FM.AuctionsShowBar then FM.AuctionsShowBar(f, tab.auctions) end
    -- Favorites and Ignored: the Marketplace / Gear dropdown left of Refresh (FRV-207)
    if FM.TableViewShow then FM.TableViewShow(f, tab) end
    -- the row: the tab's own row filters (FRV-326, ui/Filters.lua) shown, every other tab's hidden
    LayoutFilters(f, tab)
end

-- The Profit tab: no table, the graph panel instead
local function RenderGraph(tab)
    for _, header in ipairs(T.frame.headers) do header:Hide() end
    ListShow(false) -- the rows (ui/table/List.lua)
    T.frame.empty:Hide()
    ShowBusy(T.frame, nil) -- no loader over the graph (FRV-406)
    view.stale = nil
    ShowControls(tab)
    TAB_STRIP.Select(T.frame)
    FM.PerfShow(T.frame, true, GRAPH_GEO)
    T.frame.status:SetText(StatusText())
    T.frame.footer:SetText(FM.PerfFooter())
end

-- Favorites holds no item at all (not: none that the search or the view leaves)
local function NoFavorites()
    local favorites = Settings().favorites
    return not (type(favorites) == "table" and next(favorites) ~= nil)
end

local IGNORED_EMPTY = "No items on your Ignored list yet: right-click a row in any tab > Ignore this item."
local FAVS_EMPTY = "No items in your Favorites yet: right-click a row in any tab > Add to Favorites."
-- Farm without Questie (FRV-421, FRV-701): the empty list's text, and the line above the rows it still has. A mob's level
-- comes only from Questie, so of your kills only those it saw with Questie on are listed
FM.FARM_NO_MAP = "Farm areas need Questie's map of where mobs stand. Without the Questie AddOn the tab lists only what it knows from your own kills, skins and gathers."

-- Why Farm has no area while it has the map (FRV-701); nil while it has one, or without the map
local function NoAreasText()
    local f = FM.farm
    if not (f and f.rows) or f.questie == false then return nil end
    for _, row in ipairs(f.rows) do
        if row.area then return nil end
    end
    if f.early then return "Questie is still reading its data after your login. The areas show here in a moment." end
    return "No area for these levels. Widen Mob level" .. (f.elites and "" or " or switch on Elites") .. " in Filters."
end

-- Learn while no trainer was ever seen (FRV-424): a trainer's or vendor's recipes show only after you opened them once,
-- ForeverArtisan's Trade Contacts remember them (without that module nothing is remembered); nil once a trainer was seen
local function LearnVisitsText()
    local visits = FM.VisitsKnown and FM.VisitsKnown()
    if not visits or visits.trainers then return nil end
    return "Nothing to learn yet: a trainer's recipes show here after you opened that trainer once, a vendor's patterns after you opened that vendor"
        .. (visits.contacts and " (ForeverArtisan remembers both)" or " (ForeverArtisan_Contacts remembers both: install or enable it)")
        .. ", and patterns on the AH after a scan."
end

-- Why Flip has no row while no search or filter explains it (FRV-419): what a flip waits for against what the realm's
-- data has. An AH flip needs the item's usual price from FLIP.MIN_RECORDS records within the records' 72 hours
-- (FM.LIMITS.detailHours: one record per scan that lists it; FM.ScanCover counts the scans of the same 72 hours) and
-- its buyers from the sales between scans (FM.ScanCover's 2 hours); a Vendor flip a usual price on FLIP.USUAL_MIN_DAYS
-- of the FLIP.USUAL_DAYS days before today (FM.ScanDays) and a vendor seen (FM.VisitsKnown). nil while the data is
-- enough and a vendor was seen: "Nothing here right now." then
local function FlipEmptyText()
    local F = FM.FLIP
    if not (F and FM.ScanCover and FM.ScanDays and MinutesText) then return nil end
    local n, cover, need = FM.ScanCover()
    local days = FM.ScanDays()
    local visits = FM.VisitsKnown and FM.VisitsKnown()
    local noVendor = visits ~= nil and not visits.vendors
    local ahShort = n < F.MIN_RECORDS or cover < need
    if not ahShort and days >= F.USUAL_MIN_DAYS then
        if not noVendor then return nil end
        return "No flip right now. Vendor flips need vendors you opened once: Forever Marketplace and ForeverArtisan remember what each vendor you open sells."
    end
    local hours = FM.LIMITS.detailHours
    local have
    if n == 0 then
        have = string_format("no scan in the last %d hours", hours)
    else
        have = string_format("%d scan%s in the last %d hours", n, n == 1 and "" or "s", hours)
            .. (cover > 0 and (", covering " .. MinutesText(cover)) or "")
    end
    have = have .. (days == 0 and string_format("; no scan on the %d days before today", F.USUAL_DAYS)
        or string_format("; scans on %d of the %d days before today", days, F.USUAL_DAYS))
    local head = ahShort and "Flips wait for more scans." or "No AH flip right now, and Vendor flips wait for more days of scans."
    return string_format("%s So far: %s.\n\nAn AH flip needs the item's usual price, from %d scans of it within %d hours, and its buyers, from the sales seen over at least %s of scans. A Vendor flip needs prices on %d of the %d days before today and a vendor you opened once%s. Flips fill in as more scans come in.",
        head, have, F.MIN_RECORDS, hours, MinutesText(need), F.USUAL_MIN_DAYS, F.USUAL_DAYS, noVendor and " (none yet)" or "")
end

-- What a tab says before the first snapshot (FRV-415): the first deep scan it needs (T.FirstScanText: how it comes, at
-- the AH its state), then the tab's own text that needs no snapshot: how to add the first item to an empty Watchlist,
-- Favorites or Ignored list, Craft's and Learn's "No recipes" (Learn's trainers and vendors to open, FRV-424), Farm
-- without Questie
local function FirstScanEmptyText(tab)
    local own
    if tab.watch then
        own = FM.WatchCount and FM.WatchCount() == 0 and FM.WatchEmptyText and FM.WatchEmptyText() or nil
    elseif tab.ignored then
        own = FM.IgnoredTabCount() == 0 and IGNORED_EMPTY or nil
    elseif tab.favs then
        own = NoFavorites() and FAVS_EMPTY or nil
    elseif (tab.crafts or tab.learn) and FM.RecipesMissing then
        local why = FM.RecipesMissing()
        own = why and FM.RECIPES_MISSING_TEXT[why] or nil
        if not own and tab.learn then own = LearnVisitsText() end -- FRV-424
    elseif tab.farm and FM.farm and FM.farm.questie == false then
        own = FM.FARM_NO_MAP
    end
    local text = T.FirstScanText(false)
    return own and (text .. "\n\n" .. own) or text
end

-- Why a tab shows no rows (FRV-27), one place for every tab, the lists of Items too; nil while it has rows. Before the
-- first deep scan the first scan's text (FRV-415), except where a tab has its own words then: Upgrades, Auctions, Sell
-- (what you hold needs no snapshot) and Items while it has prices from another source (its search, its filters).
-- Else in this order: Picks with every kind excluded (FRV-209); Upgrades' own
-- reason (Pawn, its scale, no gear data, its scoring); "Computing..." while a pass runs (nothing once the loader over the
-- list says it, FRV-406; on Picks only while it makes a plan); Picks without a plan (FRV-721: what makes one); the own words of a Gear view,
-- Sell, Auctions and Items' list of every item; an empty Watchlist, Favorites or Ignored list (how to add the first);
-- a search that matched nothing; filters that hid every row, named (BuildRows: view.dropped); no recipe known on Craft
-- and Learn (FM.RecipesMissing: ForeverArtisan's profession modules missing, none of the seven professions it reads, or
-- no profession window opened on this character, FRV-420); Learn while no trainer was seen (FRV-424); Flip while the
-- data is short of what a flip needs, or no vendor was seen (FRV-419); Farm without an area in its levels (before its
-- filters, FRV-701) or without Questie; on Picks the reason its
-- plan has no pick (FM.PICKS_COUNT_UI.Empty, FRV-417)
local function EmptyReason(tab, total)
    local trade = FM.trade
    if trade and trade.empty and not (tab.upgrades or tab.auctions or tab.sell or tab.buy)
        and not (tab.database and FM.DatabaseRows and #FM.DatabaseRows() > 0) then
        return FirstScanEmptyText(tab)
    end
    if tab.picks and FM.PicksAllExcluded() then
        return "You've excluded all kinds of profits. Include them again in filter settings to see picks."
    end
    -- Upgrades says why its list is empty also before the first deep scan and while Pawn scores (no Pawn, no scale, ...)
    if tab.upgrades and not tab.gearView and FM.UpgradesEmptyText then return FM.UpgradesEmptyText() end
    local passes = (trade and trade.busy) or (FM.TradeBusy and FM.TradeBusy())
    if tab.picks then passes = FM.PlanPending ~= nil and FM.PlanPending() end -- only a new plan is Picks' own (FRV-721)
    if passes or (tab.farm and FM.FarmBusy and FM.FarmBusy()) then
        if BusyDue(tab) then return nil end
        return "Computing..."
    end
    if tab.picks and trade and not trade.picks and not trade.err and FM.NoPlanText then return FM.NoPlanText() end
    if tab.gearView and FM.GearViewEmptyText then return FM.GearViewEmptyText(tab.gearOf) end -- FRV-207
    if tab.sell and FM.SellEmptyText then return FM.SellEmptyText() end
    if tab.buy and FM.BuyEmptyText then return FM.BuyEmptyText() end -- FRV-97: why its list shown is empty
    if tab.auctions and FM.AuctionsEmptyText then return FM.AuctionsEmptyText() end -- FRV-136
    if tab.database and FM.DatabaseEmptyText then return FM.DatabaseEmptyText(view.search.database, view.found) end
    -- Level up (FRV-539): no profession chosen, the route worked out, at Target skill already, a search
    if tab.levelUp and FM.LevelUpEmptyText then return FM.LevelUpEmptyText(view.search.levelup) end
    -- an empty list of Items (FRV-328): how to add its first item
    if tab.watch and FM.WatchCount and FM.WatchCount() == 0 and FM.WatchEmptyText then return FM.WatchEmptyText() end
    if tab.ignored and FM.IgnoredTabCount() == 0 then return IGNORED_EMPTY end
    if tab.favs and not tab.ignored and NoFavorites() then return FAVS_EMPTY end
    local search = view.search[tab.gearOf or tab.id]
    local dropped = view.dropped
    dropped = (type(dropped) == "table" and dropped.tab == tab.id) and dropped or nil
    if search and (not dropped or dropped.search > 0 or not dropped.filters[1]) then
        return string_format("No match for \"%s\".", search)
    end
    local noAreas = tab.farm and NoAreasText()
    if noAreas then return noAreas end
    if dropped and dropped.filters[1] then
        return "Everything here is hidden by your filters: " .. table.concat(dropped.filters, ", ") .. "."
    end
    if (tab.crafts or tab.learn) and FM.RecipesMissing then
        local why = FM.RecipesMissing()
        if why and FM.RECIPES_MISSING_TEXT[why] then return FM.RECIPES_MISSING_TEXT[why] end
    end
    if tab.learn then
        local own = LearnVisitsText()
        if own then return own end
    end
    if tab.id == "flips" then
        local waits = FlipEmptyText()
        if waits then return waits end
    end
    if tab.farm and FM.farm and FM.farm.questie == false then return FM.FARM_NO_MAP end
    -- Picks: the reason a plan has no pick (FRV-417, FRV-402: no recipes, too few scans, the budget, Crafting diversity);
    -- it points at the summary line above only when the line's tooltip has more to say
    if tab.picks and trade and trade.picks then return FM.PICKS_COUNT_UI.Empty(trade).text end
    return "Nothing here right now."
end
-- The reason, and that Refresh may change it while something waits for it (FRV-673)
local function EmptyText(tab, total)
    if total > 0 then return nil end
    local reason = EmptyReason(tab, total)
    local waits = reason and reason ~= "" and not (tab.picks and FM.trade and not FM.trade.picks) and WaitsText(tab)
    return waits and (reason .. "\n\n" .. waits) or reason
end
FM.TableEmptyText = function(tabId, total) return EmptyText(TAB_BY_ID[tabId], total or 0) end -- for the tests

-- Before the first snapshot the list's text and the footer name the scan's state and the server's wait (FRV-415): only
-- they are drawn again, each second while either can change (the AH open, or the wait running). The first snapshot
-- draws the whole window (FM.RefreshTable after its pass)
local firstScanDue = false
local FirstScanSchedule
local function FirstScanTick()
    firstScanDue = false
    if not (T.frame and T.frame:IsShown() and FM.trade and FM.trade.empty) then return end
    local tab = CurrentTab()
    if tab.graph then return end
    local total = T.rowsCache and #T.rowsCache or 0
    local empty = EmptyText(tab, total)
    T.frame.empty:SetText(empty and (GREY .. empty .. "|r") or "")
    T.frame.empty:SetShown(empty ~= nil)
    T.frame.footer:SetText(FooterText(total))
    FirstScanSchedule()
end
FirstScanSchedule = function()
    if firstScanDue or not (FM.trade and FM.trade.empty) then return end
    if not (FM.ahOpen or (FM.DeepScanCooldown and FM.DeepScanCooldown() > 0)) then return end
    firstScanDue = true
    C_Timer.After(1, FirstScanTick)
end

local Render

Render = function()
    if not T.frame or not T.frame:IsShown() then return end
    -- the tabs Settings > Tabs and the AH leave shown (FRV-330); the tab shown hidden gives way to the first tab shown,
    -- its filters dialog closes with it
    TAB_STRIP.Refresh(T.frame)
    if not FM.TableTabVisible(view.tab) then
        view.tab = TAB_STRIP.First()
        view.filtersOpen, T.rowsCache = false, nil
        FM.TableEnsure()
    end
    local tab = CurrentTab()
    if FM.FollowInputs then FM.FollowInputs() end -- one that waits for this window to open (FRV-721)
    if FM.FollowTabInputs then FM.FollowTabInputs(tab) end -- what you set on the tab shown (FRV-765)
    local graph = (tab.graph and FM.PerfShow) and true or false
    -- the tab's own search text (FRV-26); not while you type in it
    if not T.frame.search:HasFocus() and (T.frame.search:GetText() or "") ~= (view.search[tab.gearOf or tab.id] or "") then
        T.frame.search:SetText(view.search[tab.gearOf or tab.id] or "")
    end
    if graph then return RenderGraph(tab) end
    if FM.PerfShow then FM.PerfShow(T.frame, false) end
    ListShow(true)
    if not T.rowsCache then T.rowsCache = BuildRows() end
    view.stale = FlipStaleText(tab) -- before the layout: the line moves the header and the list down
    local total = #T.rowsCache
    LayoutColumns()
    -- the rows: Blizzard's scroll list, at the tab's place (ui/table/List.lua, FRV-27)
    ListUpdate(tab)
    TAB_STRIP.Select(T.frame)
    -- what the tab shows above and under its table, everything of the other tabs hidden (FRV-639); after the rows: the
    -- Auctions bar sets their icons
    ShowControls(tab)
    -- the line above the header, on the tabs that have one (CONTROLS)
    T.frame.summary:ClearAllPoints()
    T.frame.summary:SetPoint("LEFT", T.frame, "TOPLEFT", 18, tab.picks and SUMMARY_Y or LINE_Y)
    -- never past the edge; Picks' summary has its whole line (FRV-221: both checkboxes sit in the budget row)
    T.frame.summary:SetPoint("RIGHT", T.frame, "TOPRIGHT", -18, tab.picks and SUMMARY_Y or LINE_Y)
    if tab.picks then
        if FM.LinksFollow then FM.LinksFollow() end -- a unit one pick makes for another came or went (FRV-722)
        T.frame.summary:SetText(PickSummary())
        -- a line too long for the window is cut off at its end ("expected ..."): the budget in its short form then
        -- (the width is documented SecretWhenAnchoringSecret: guarded, though nothing here is anchored to a secret)
        local width = T.frame.summary.GetUnboundedStringWidth and T.frame.summary:GetUnboundedStringWidth()
        if width and not FM.IsSecret(width) and type(width) == "number" and width > W - 36 then
            T.frame.summary:SetText(PickSummary(true))
        end
    elseif tab.levelUp then
        T.frame.summary:SetText(FM.LevelUpSummary and FM.LevelUpSummary() or "")
        local width = T.frame.summary.GetUnboundedStringWidth and T.frame.summary:GetUnboundedStringWidth()
        if width and not FM.IsSecret(width) and type(width) == "number" and width > W - 36 then
            T.frame.summary:SetText(FM.LevelUpSummary(true)) -- too long for the window: without the sums of its columns
        end
    elseif view.stale then
        T.frame.summary:SetText(view.stale)
    end
    T.frame.autoRefresh:SetChecked(FM.AutoRefresh())
    -- the budget row (FRV-95, FRV-126): the saved values (not in a box you type in), the checked boxes' inputs on, an
    -- unchecked one's greyed out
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
    T.frame.status:SetText(StatusText())
    T.frame.footer:SetText(FooterText(total)) -- never cut short (FRV-27): the hint is its end
    -- Picks: the picks you hid (FRV-193, FRV-627), "  ·  2 hidden" right after the line; a click shows them again
    local hidden = T.frame.hiddenPicks
    if tab.picks and #FM.TableHiddenPicks() > 0 then
        hidden.text:SetText(string_format("  ·  %d hidden", #FM.TableHiddenPicks()))
        hidden:SetWidth(hidden.text.GetUnboundedStringWidth and hidden.text:GetUnboundedStringWidth() or 60)
    end
    local empty = EmptyText(tab, total)
    T.frame.empty:SetText(empty and (GREY .. empty .. "|r") or "")
    T.frame.empty:SetShown(empty ~= nil)
    -- Buy and Sell: the text over the list, left of the listings panel (FRV-97)
    T.frame.empty:ClearAllPoints()
    local width = T.ListWidth(tab)
    if width then
        T.frame.empty:SetPoint("TOP", T.frame, "TOPLEFT", 14 + width / 2, T.TOP - 60)
        T.frame.empty:SetWidth(width - 40)
    else
        T.frame.empty:SetPoint("TOP", T.frame, "TOP", 0, T.TOP - 60)
        T.frame.empty:SetWidth(W - 160)
    end
    FirstScanSchedule() -- before the first snapshot: the scan's state, each second (FRV-415)
    -- the list dimmed under a progress bar while its numbers are computed (FRV-406, ui/table/Busy.lua; Upgrades' Pawn
    -- scoring since FRV-293)
    ShowBusy(T.frame, tab)
end

function FM.RefreshTable()
    if FM.FollowInputs then FM.FollowInputs() end -- a changed input of the plan, also with the window closed (FRV-721)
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

-- Favorites or Ignored switched between Marketplace and Gear (FRV-207): the other view, at its own place (FRV-27)
function FM.TableViewChanged()
    FM.RefreshTable()
end

-- A sort or a filter change (FRV-360): the tabs it changes start at their first row again, the bar at its top (their
-- places forgotten, ui/table/List.lua). Until 1.99.5 only a search did: a sort or a filter kept the row that was first
-- in view and the list scrolled to wherever the new order put it (row 1 of Learn by Recipe was row 129 by Cost)
function FM.TableFromTop(...)
    for i = 1, select("#", ...) do
        local id = select(i, ...)
        if id then ListForget(id) end
    end
end

-- A header clicked (Shift: a further sort level, ui/table/Rows.lua SortBy): the tab sorted by it, from its first row
function FM.TableSortClick(col, addLevel)
    local tab = CurrentTab()
    SortBy(tab, col, addLevel)
    FM.TableFromTop(tab.id)
    T.rowsCache = nil
    if T.frame and T.frame:IsShown() then Render() end
end

-- A filter of a tab changed (its filters dialog, FRV-89; its Rarities, FRV-278; the filter row, FRV-326; the Upgrades
-- and Items filters): the table shows the current tab again from its first row (FRV-360; the tab of the set and the tab
-- shown: a list of Items has its own place). A filter that hides and shows rows that are there applies at once. It starts
-- no computing itself (FRV-673): an input of the Picks plan, of Farm's pass or of Pawn's scoring waits for the next one
-- and Refresh glows (FM.TabWaits), or the trigger "Filters changed" starts it (FRV-765: FM.FollowInputs,
-- FM.FollowTabInputs)
function FM.TableFiltersChanged(setName)
    FM.TableFromTop(setName, CurrentTab().id)
    FM.RefreshTable()
end

-- The tab shown gets the rows it has none of yet, with Auto-refresh on also what a ticked trigger makes new (FRV-673,
-- FRV-721); Picks gets no plan from it. settled: as FM.EnsureTrade
function FM.TableEnsure(settled)
    FM.EnsureTrade(settled)
    local tab = CurrentTab()
    if tab.farm and FM.EnsureFarm then FM.EnsureFarm() end
    if tab.upgrades and FM.UpgradesCatchUp then FM.UpgradesCatchUp() end
end

-- The filters dialog was closed by its X or Esc: the buttons open it again
function FM.FiltersDialogClosed()
    view.filtersOpen = false
end

-- Whether the filters dialog should be open (the table shows it on Picks, Craft, Flip, Learn and Farm)
function FM.FiltersWanted()
    return view.filtersOpen and true or false
end

-- Whether the window shows this tab now
function FM.TableShows(tab)
    return FM.TableShown() and CurrentTab() == tab
end

-- A changed filter of the tab shown computes it (the trigger "Filters changed", FM.FollowTabInputs): Farm, Upgrades and
-- Items by themselves, Level up's route from the numbers there are; a tab whose numbers are older than the data gets
-- them with the pass it shares, which makes a plan as each trigger does
function FM.TableFollow(tab)
    if tab.farm then
        FM.ComputeFarm()
    elseif tab.upgrades then
        FM.RefreshUpgrades()
    elseif tab.database then
        FM.DatabaseRefresh()
    else
        if tab.levelUp then FM.LevelRelease() end
        if FM.TabWaits(tab) then FM.RequestPass("inputs") end
    end
    FM.RefreshTable()
end

-- The refresh button of the table and of every sticky window (tabId: its row's tab; the tab shown when nil): what the tab
-- shows is computed again from the data, the filters and the settings now. Farm, Upgrades (with the Gear views) and
-- Items have their own computing; every other tab shares one, which reads recipes and vendors again and makes a new
-- Picks plan
function FM.TableRefresh(tabId)
    local tab = tabId and TAB_BY_ID[tabId] or CurrentTab()
    if tab.farm then
        FM.ComputeFarm()
    elseif tab.upgrades then
        FM.RefreshUpgrades()
    elseif tab.database then
        FM.DatabaseRefresh()
    else
        FM.sources = nil
        FM.RequestPass("refresh")
    end
    FM.RefreshTable()
end

-- A sticky window's lines from the data now: its row looked up again in its tab (nil: the row is gone, no longer a
-- pick or filtered out); full: the window's All (FRV-553), the full tooltip
function FM.StickyContent(tabId, id, full)
    local tab = TAB_BY_ID[tabId]
    if not tab then return nil end
    for _, row in ipairs(BuildRows(tab, true)) do
        if RowId(tab, row) == id then return RowLines(tab, row, full) end
    end
    return nil
end

-- Refresh glows and pulses while something waits for it on the tab shown (FRV-646, FRV-673, FRV-763): drawn with the table
function FM.TableRefreshGlow(on)
    local refresh = T.frame and T.frame.refresh
    local glow = refresh and refresh.waitGlow
    if not glow or glow:IsShown() == on then return end
    glow:SetShown(on)
    if on then refresh.waitPulse:Play() else refresh.waitPulse:Stop() end
end

-- The table is open (trade/Sources.lua: a change of your bags, bank or mail shows the plan's progress while it shows)
function FM.TableShown()
    return T.frame ~= nil and T.frame:IsShown() and true or false
end

-- Another tab: its rows at the place it had (FRV-27, ui/table/List.lua)
local function SelectTab(id)
    view.tab = id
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

-- Items shows another list (its dropdown, FRV-328): with that list's own place (FRV-27), search text and sort
function FM.TableItemsListChanged()
    T.rowsCache = nil
    Render()
end
-- Learn's Recipes or Level up (FRV-539) the same way
FM.TableLearnListChanged = FM.TableItemsListChanged

-- The id of the tab shown, nil while the window is closed (ui/Upgrades.lua: its gold and Pawn follow it); a list of
-- Items and a Gear view by their list's id ("favs", "watch", "ignored"; FRV-328)
function FM.TableTabShown()
    if not (T.frame ~= nil and T.frame:IsShown()) then return nil end
    local tab = CurrentTab()
    return tab.gearOf or tab.id
end

-- "Open item in Forever Marketplace" on an item anywhere (FRV-77, FRV-711, ui/ItemClicks.lua): the marketplace on its Items tab
-- with the item found:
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
    view.found = key
    ListForget("database")
    Settings().tableTab = "database"
    -- found among all items, whatever list Items showed (FRV-328)
    if FM.SetTableItemsList then FM.SetTableItemsList("all") end
    FM.OpenTable("database")
    if not (T.frame and T.frame:IsShown()) then return false, "closed" end
    -- its row at the top of the list, as near as the list allows (ui/table/List.lua)
    ListShowKey(key)
    return true
end

-- The item a click outside found and the Items tab's search, for the tests
function FM.TableFound()
    return view.found, view.search.database
end

-- The rows of a tab with its filters, without its search box, its sort or the footer's counts (BuildRows' lookup): the
-- Buy tab's Flips list is the Flip tab's AH flips as that tab lists them (FRV-97, trade/Buy.lua)
function FM.TableTabRows(tabId)
    local tab = TAB_BY_ID[tabId]
    if not tab then return nil end
    return BuildRows(tab, true)
end

-- The rows of a tab as the table shows them (its search, filters and sort), for the tests; search: a text as if typed
-- into the tab's search box ("" empties it)
function FM.TableRowsOf(tabId, search)
    local tab = TAB_BY_ID[tabId]
    if not tab then return nil end
    if search ~= nil then view.search[tab.gearOf or tabId] = search ~= "" and search or nil end
    return BuildRows(tab)
end

-- Handed on to the files after this one
T.Render, T.SelectTab = Render, SelectTab
