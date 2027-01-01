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
local math_min = math.min

local W, FILTER_Y = T.W, T.FILTER_Y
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
    summary = function(tab, v) return tab.picks or v.stale or tab.levelUp end,
    summaryZone = function(tab) return tab.picks end,
    summaryTip = function(tab, v) return not tab.picks and (v.stale or tab.levelUp) end, -- its whole text where it is cut (FRV-793)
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

-- What waits for Refresh on a tab as its texts say it: "Waiting for Refresh: filters changed.", or that you cancelled its
-- computing (FRV-1208); nil: nothing
local function WaitsText(tab)
    local waits = FM.TabWaits and FM.TabWaits(tab)
    return waits and (FM.CancelText(tab, waits) or "Waiting for " .. FM.NextPlanText() .. ": " .. waits .. ".") or nil
end
T.WaitsText = WaitsText

-- Shows the controls of a tab a view's frame has and hides every other one, then lays its filter row out. The parts of a
-- tab's own file that exist once (the filters dialog, Refresh's glow) are the marketplace window's
local function ShowControls(v, tab)
    local f = v.frame
    for controls, menu in pairs({ [CONTROLS] = false, [CONTROL_MENUS] = true }) do
        for name, shows in pairs(controls) do
            local w = f[name]
            if w then
                local on = shows(tab, v) and true or false
                w:SetShown(on)
                if type(w.label) == "table" then w.label:SetShown(on) end
                if menu and on then FM.MenuFollow(w) end
            end
        end
    end
    v.waits = FM.TabWaits and FM.TabWaits(tab) or nil -- the window's tick draws again when it changes
    -- Upgrades: Level, Rarities, Slots, Spec, Upgrade, BIS, BCS and Set (ui/Upgrades.lua), only on that tab
    if FM.UpgradesShowFilters then FM.UpgradesShowFilters(f, (tab.upgrades and not tab.gearView) and true or false) end
    -- Items: its Level boxes right of Rarities (FRV-77, ui/Database.lua)
    if FM.DatabaseShowFilters then FM.DatabaseShowFilters(f, tab.database and true or false) end
    -- Learn: its list dropdown; Level up: the route's mode and Target skill (FRV-539, FRV-629, ui/LevelUp.lua)
    if FM.LevelUpShow then FM.LevelUpShow(f, tab) end
    -- Buy: its filter-row controls, the listings panel and the bar (FRV-97, ui/buy/Frames.lua)
    if FM.BuyShow then FM.BuyShow(f, tab.buy) end
    -- Favorites and Ignored: the Marketplace / Gear dropdown left of Refresh (FRV-207)
    if FM.TableViewShow then FM.TableViewShow(f, tab) end
    if v == view then
        if FM.TableRefreshGlow then FM.TableRefreshGlow(v.waits ~= nil) end
        -- the filters dialog follows its button
        if FM.FiltersDialogSync then FM.FiltersDialogSync(CONTROLS.filtersButton(tab) and tab.id or nil) end
    end
    -- Sell: the post bar under its list and the listings panel (FRV-50, FRV-734, ui/sell/); Auctions: Undercut scan and
    -- Cancel undercut above its header (FRV-51, ui/AuctionsCancel.lua); each on its own page alone (FRV-808)
    if tab.sell and FM.SellShowBar then FM.SellShowBar() end
    if tab.auctions and FM.AuctionsShowBar then FM.AuctionsShowBar() end
    -- the row: the tab's own row filters (FRV-326, ui/RowFilters.lua) shown, every other tab's hidden
    LayoutFilters(v, tab)
end

-- The age of the data in the title bar, left of the first control there (FRV-794): Auto-refresh where the tab shows it,
-- else the ?; it ends before the window's title (FRV-793)
local STATUS_GAP = 12
local STATUS_W, STATUS_W_ALONE = 236, 320
local function ShowStatus()
    local f = view.frame
    local auto = f.autoRefresh:IsShown()
    f.status:ClearAllPoints()
    f.status:SetPoint("RIGHT", auto and f.autoRefresh.label or f.help, "LEFT", -STATUS_GAP, 0)
    FM.FitText(f.status, StatusText(), auto and STATUS_W or STATUS_W_ALONE)
end
T.ShowStatus = ShowStatus

-- The Profit tab of the marketplace: no table, the graph panel instead
local function RenderGraph(tab)
    local f = view.frame
    for _, header in ipairs(f.headers) do header:Hide() end
    ListShow(view, false) -- the rows (ui/table/List.lua)
    f.empty:Hide()
    ShowBusy(f, nil, view) -- no loader over the graph (FRV-406)
    view.stale = nil
    ShowControls(view, tab)
    TAB_STRIP.Select(f)
    FM.PerfShow(f, true, GRAPH_GEO)
    ShowStatus()
    T.ShowFooter(view, FM.PerfFooter())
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
    if f.early and FM.QuestieUnread() then
        return "Questie's data could not be read, so Farm has no areas. Update Questie and Forever Free Market."
    end
    if f.early and not FM.LateDataOn() then -- its trigger is not ticked (FM.EnsureFarm)
        return "Questie was still reading its data when this list was made. Refresh shows the areas."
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
    local last = FM.R().last
    if type(last) == "table" and last.source == "pack" then
        return string_format("No flip on prices %s old: an AH flip needs the auctions of now. Open an Auction House, its deep scan finds them.",
            FM.FormatAge(FM.Now() - last.t))
    end
    local n, cover, need = FM.ScanCover()
    if FM.pack then n, cover = F.MIN_RECORDS, need end -- (the Market Data has the scans you do not have yet, FRV-817)
    local days = FM.ScanDays()
    local visits = FM.VisitsKnown and FM.VisitsKnown()
    local noVendor = visits ~= nil and not visits.vendors
    local ahShort = n < F.MIN_RECORDS or cover < need
    if not ahShort and days >= F.USUAL_MIN_DAYS then
        if not noVendor then return nil end
        return "No flip right now. Vendor flips need vendors you opened once: Forever Free Market and ForeverArtisan remember what each vendor you open sells."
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
-- list says it, FRV-406; on Picks only while it makes a plan); a first computing you cancelled (FRV-1208); Picks without a plan (FRV-721: what makes one); the own words of a Gear view,
-- Sell, Auctions and Items' list of every item; an empty Watchlist, Favorites or Ignored list (how to add the first);
-- a search that matched nothing; filters that hid every row, named (BuildRows: v.dropped); no recipe known on Craft
-- and Learn (FM.RecipesMissing: ForeverArtisan's profession modules missing, none of the seven professions it reads, or
-- no profession window opened on this character, FRV-420); Learn while no trainer was seen (FRV-424); Flip while the
-- data is short of what a flip needs, or no vendor was seen (FRV-419); Farm without an area in its levels (before its
-- filters, FRV-701) or without Questie; on Picks the reason its
-- plan has no pick (FM.PICKS_COUNT_UI.Empty, FRV-417)
-- What the search finds but a filter hides, each with its filter (FRV-1335, BuildRows' v.dropped.hidden): "Hidden by your
-- filters: Soul Pouch (Skill up)", the first three
local function HiddenText(hidden)
    local bits = {}
    for i = 1, math_min(3, #hidden) do
        local h = hidden[i]
        bits[i] = string_format("%s (%s)", h.name or Name(h.key), h.why)
    end
    return "Hidden by your filters: " .. table.concat(bits, ", ") .. (#hidden > 3 and string_format(" and %d more", #hidden - 3) or "") .. "."
end

local function EmptyReason(v, tab, total)
    local trade = FM.trade
    if trade and trade.empty and not (tab.upgrades or tab.auctions or tab.sell or tab.buy)
        and not (tab.database and FM.DatabaseRows and #FM.DatabaseRows() > 0) then
        return FirstScanEmptyText(tab)
    end
    if tab.picks and FM.PicksAllExcluded() then
        return "You've excluded all kinds of profits. Include them again in filter settings to see picks."
    end
    -- Upgrades says why its list is empty also before the first deep scan and while Pawn scores (no Pawn, no scale, ...)
    local never = FM.NotComputedText and FM.NotComputedText(tab)
    if tab.upgrades and not tab.gearView and FM.UpgradesEmptyText then return never or FM.UpgradesEmptyText() end
    local passes = (trade and trade.busy) or (FM.TradeBusy and FM.TradeBusy())
    if tab.picks then passes = FM.PlanPending ~= nil and FM.PlanPending() end -- only a new plan is Picks' own (FRV-721)
    if passes or (tab.farm and FM.FarmBusy and FM.FarmBusy()) then
        if BusyDue(tab) then return nil end
        return "Computing..."
    end
    if never and not (tab.watch or tab.favs) then return never end
    if tab.picks and trade and not trade.picks and not trade.err and FM.NoPlanText then return FM.NoPlanText() end
    if tab.gearView and FM.GearViewEmptyText then return FM.GearViewEmptyText(tab.gearOf) end -- FRV-207
    if tab.sell and FM.SellEmptyText then return FM.SellEmptyText() end
    if tab.buy and FM.BuyEmptyText then return FM.BuyEmptyText() end -- FRV-97: why its list shown is empty
    if tab.auctions and FM.AuctionsEmptyText then return FM.AuctionsEmptyText() end -- FRV-136
    if tab.database and FM.DatabaseEmptyText then return FM.DatabaseEmptyText(v.search.database, v.found) end
    -- Level up (FRV-539): no profession chosen, the route worked out, at Target skill already, a search
    if tab.levelUp and FM.LevelUpEmptyText then return FM.LevelUpEmptyText(v.search.levelup) end
    -- an empty list of Items (FRV-328): how to add its first item
    if tab.watch and FM.WatchCount and FM.WatchCount() == 0 and FM.WatchEmptyText then return FM.WatchEmptyText() end
    if tab.ignored and FM.IgnoredTabCount() == 0 then return IGNORED_EMPTY end
    if tab.favs and not tab.ignored and NoFavorites() then return FAVS_EMPTY end
    if never then return never end
    local search = v.search[tab.gearOf or tab.id]
    local dropped = v.dropped
    dropped = (type(dropped) == "table" and dropped.tab == tab.id) and dropped or nil
    if search and dropped and dropped.hidden[1] then return HiddenText(dropped.hidden) end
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
local function EmptyText(v, tab, total)
    if total > 0 then return nil end
    local reason = EmptyReason(v, tab, total)
    if reason and FM.NotComputedText and (reason == FM.NOT_COMPUTED or reason == FM.NotComputedText(tab)) then return reason end
    local waits = reason and reason ~= "" and not (tab.picks and FM.trade and not FM.trade.picks) and WaitsText(tab)
    return waits and (reason .. "\n\n" .. waits) or reason
end
FM.TableEmptyText = function(tabId, total) return EmptyText(view, TAB_BY_ID[tabId], total or 0) end -- for the tests

-- Before the first snapshot the list's text and the footer name the scan's state and the server's wait (FRV-415): only
-- they are drawn again, each second while either can change (the AH open, or the wait running). The first snapshot
-- draws the whole window (FM.RefreshTable after its pass)
local FirstScanSchedule
local function ShowEmpty(v, tab, total)
    local text = EmptyText(v, tab, total)
    v.frame.empty:SetText(text and (GREY .. text .. "|r") or "")
    v.frame.empty:SetShown(text ~= nil)
end
local function FirstScanTick(v)
    v.firstScanDue = false
    if not (v.frame and v.frame:IsShown() and FM.trade and FM.trade.empty) then return end
    local tab = CurrentTab(v)
    if tab.graph then return end
    local total = v.rowsCache and #v.rowsCache or 0
    ShowEmpty(v, tab, total)
    T.ShowFooter(v, FooterText(total, tab, v))
    FirstScanSchedule(v)
end
FirstScanSchedule = function(v)
    if v.firstScanDue or not (FM.trade and FM.trade.empty) then return end
    if not (FM.ahOpen or (FM.DeepScanCooldown and FM.DeepScanCooldown() > 0)) then return end
    v.firstScanDue = true
    C_Timer.After(1, function() FirstScanTick(v) end)
end

-- What only the marketplace's window has, before a draw: the tabs Settings > Tabs leaves shown (FRV-330); the
-- tab shown hidden gives way to the first tab shown, its filters dialog closes with it
local function FollowTabs(v)
    TAB_STRIP.Refresh(v.frame)
    if FM.TableTabVisible(v.tab) then return end
    v.tab = TAB_STRIP.First()
    v.filtersOpen, v.rowsCache = false, nil
    FM.TableEnsure()
end

-- Picks' budget row (FRV-95, FRV-126): the saved values (not in a box you type in), the checked boxes' inputs on, an
-- unchecked one's greyed out
local function ShowBudget(f)
    local s = Settings()
    FM.PICKS_COUNT_UI.Refresh(f, s) -- greyed with the plan's count while it is dynamic (FRV-268)
    for _, w in ipairs({ f.investPair, f.profitPair }) do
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

-- Draws a view (the marketplace's when nil): its rows, header, controls and texts
local function Render(v)
    v = v or view
    local f = v.frame
    if not f or not f:IsShown() then return end
    local market = v == view -- the window with the tab strip, the title bar, the budget row and the Profit graph
    if market then FollowTabs(v) end
    local tab = CurrentTab(v)
    if FM.FollowInputs then FM.FollowInputs() end -- one that waits for this window to open (FRV-721)
    if FM.FollowTabInputs then FM.FollowTabInputs(tab) end -- what you set on the tab shown (FRV-765)
    -- the tab's own search text (FRV-26); not while you type in it
    local typed = v.search[tab.gearOf or tab.id] or ""
    if f.search and not f.search:HasFocus() and (f.search:GetText() or "") ~= typed then f.search:SetText(typed) end
    if market and FM.PerfShow then
        if tab.graph then return RenderGraph(tab) end
        FM.PerfShow(f, false)
    end
    ListShow(v, true)
    local new = not v.rowsCache
    if new then v.rowsCache = BuildRows(tab, false, v) end
    v.stale = FlipStaleText(tab) -- before the layout: the line moves the header and the list down
    local total = #v.rowsCache
    LayoutColumns(v)
    -- the rows: Blizzard's scroll list, at the tab's place (ui/table/List.lua, FRV-27)
    ListUpdate(v, tab, new)
    if tab.upgrades then T.RowTipFollow() end -- the tooltip under the pointer says what its row says (FRV-961)
    if market then TAB_STRIP.Select(f) end
    -- what the tab shows above and under its table, everything of the other tabs hidden (FRV-639); after the rows: the
    -- Auctions bar sets their icons
    ShowControls(v, tab)
    -- the line above the header, on the tabs that have one (CONTROLS)
    f.summary:ClearAllPoints()
    -- never past the edge (FM.FitText); Picks' summary has its whole line (FRV-221: both checkboxes sit in the budget row)
    f.summary:SetPoint("LEFT", f, "TOPLEFT", 18, tab.picks and v.summaryY or v.lineY)
    if tab.picks then
        if FM.LinksFollow then FM.LinksFollow() end -- a unit one pick makes for another came or went (FRV-722)
        if FM.CampFollow then FM.CampFollow() end -- one of yours can have its crafting station now, or not any more (FRV-1215)
        -- a line too long for the window: the budget in its short form
        FM.FitText(f.summary, PickSummary(), v.w - 36, function() return PickSummary(true) end)
    elseif tab.levelUp then
        -- too long for the window: without the sums of its columns
        FM.FitText(f.summary, FM.LevelUpSummary and FM.LevelUpSummary() or "", v.w - 36,
            function() return FM.LevelUpSummary(true) end)
    elseif v.stale then
        FM.FitText(f.summary, v.stale, v.w - 36)
    end
    if market then
        f.autoRefresh:SetChecked(FM.AutoRefresh())
        if tab.picks then ShowBudget(f) end
        ShowStatus()
        -- Picks: the picks you hid (FRV-193, FRV-627), "  ·  2 hidden" right after the footer's line; a click shows them
        -- again
        local hidden = f.hiddenPicks
        if tab.picks and #FM.TableHiddenPicks() > 0 then
            hidden.fitWidth = FM.FitText(hidden.text, string_format("  ·  %d hidden", #FM.TableHiddenPicks()), 100)
            hidden:SetWidth(hidden.fitWidth)
        end
    end
    T.ShowFooter(v, FooterText(total, tab, v)) -- after them: it leaves them their room
    ShowEmpty(v, tab, total)
    -- Buy and Sell: the text over the list, left of the listings panel (FRV-97)
    f.empty:ClearAllPoints()
    local width = T.ListWidth(tab, v)
    if width then
        f.empty:SetPoint("TOP", f, "TOPLEFT", 14 + width / 2, v.top - 60)
        f.empty:SetWidth(width - 40)
    else
        f.empty:SetPoint("TOP", f, "TOP", 0, v.top - 60)
        f.empty:SetWidth(v.w - 160)
    end
    FirstScanSchedule(v) -- before the first snapshot: the scan's state, each second (FRV-415)
    -- the list dimmed under a progress bar while its numbers are computed (FRV-406, ui/table/Busy.lua; Upgrades' Pawn
    -- scoring since FRV-293)
    ShowBusy(f, tab, v)
end

-- A view with new rows. After a click on a ban icon Cancelling keeps its rows under the pointer; it draws when the pointer
-- leaves the list (FRV-51, ui/AuctionsCancel.lua)
local function Redraw(v)
    if CurrentTab(v).auctions and FM.AuctionsHold and FM.AuctionsHold() then return end
    v.rowsCache = nil
    Render(v)
end

-- Draws again with new rows: the marketplace and every other view the player sees (a page of the Auction House window,
-- ui/ah/), or only the view v
function FM.RefreshTable(v)
    local own = FM.TimingOwnIn() -- (/ffm perf: what is drawn beside a pass's work, FRV-866)
    if FM.FollowInputs then FM.FollowInputs() end -- a changed input of the plan, also with the window closed (FRV-721)
    if v then
        Redraw(v)
    else
        if FM.AHTabsFollow then FM.AHTabsFollow() end -- a setting of the Auction House window's tabs (FRV-806, FRV-807)
        for _, other in ipairs(T.views) do
            if other ~= view and other.frame:IsVisible() then Redraw(other) end
        end
        Redraw(view)
    end
    -- new data or a new Min. price: the price graph follows (it draws again only when something changed)
    if FM.PriceGraphRefresh then FM.PriceGraphRefresh() end
    if FM.RecipeLineUpdate then FM.RecipeLineUpdate() end -- the profession window's line (FRV-499)
    -- and the sticky row tooltips, as "Auto-refresh" says (ui/StickyTooltip.lua)
    if FM.StickyRefresh then FM.StickyRefresh() end
    if FM.FlipCheckFollow then FM.FlipCheckFollow() end -- the live check of the plan's flips (scan/FlipCheck.lua)
    FM.TimingOwnOut(own)
end

-- A pass was asked for (trade/calc/Pass.lua) or takes a request along: what says so, the loader, the status in the title bar,
-- the empty list's text, the footer and Refresh's glow, over the rows as they are drawn (FRV-867: no row changes at a
-- pass's start). A view that has no rows yet is drawn
function FM.TableBusy()
    local own = FM.TimingOwnIn()
    for _, v in ipairs(T.views) do
        local f = v.frame
        if f and f:IsVisible() then
            local tab = CurrentTab(v)
            if tab.graph then
                ShowStatus() -- the Profit graph is of no pass
            elseif not v.rowsCache then
                Redraw(v)
            else
                local total = #v.rowsCache
                v.waits = FM.TabWaits and FM.TabWaits(tab) or nil
                if v == view then
                    if FM.TableRefreshGlow then FM.TableRefreshGlow(v.waits ~= nil) end
                    ShowStatus()
                end
                T.ShowFooter(v, FooterText(total, tab, v))
                ShowEmpty(v, tab, total)
                ShowBusy(f, tab, v)
            end
        end
    end
    FM.TimingOwnOut(own)
end

-- The rows in view of a view (the marketplace's when nil) and its footer drawn again, no new rows and no new order (FRV-1219:
-- Items while its numbers are worked out, trade/Database.lua; Cancelling's time left, ui/AuctionsKept.lua)
function FM.RefreshTableRows(v)
    v = v or view
    local f = v.frame
    if not (f and f:IsShown() and v.rowsCache) then return end
    T.ListFill(v)
    T.ShowFooter(v, FooterText(#v.rowsCache, CurrentTab(v), v))
end

-- The quality of an item drawn white arrived (FRV-275, core/Store.lua FM.ItemQuality): the shown rows are drawn again
-- from the rows they have (no new plan, no new rows), at most four times a second
local qualityDue = false
function FM.QualityArrived()
    if qualityDue then return end
    local any = false
    for _, v in ipairs(T.views) do any = any or (v.frame ~= nil and v.frame:IsShown()) end
    if not any then return end
    qualityDue = true
    C_Timer.After(0.25, function()
        qualityDue = false
        local own = FM.TimingOwnIn()
        for _, v in ipairs(T.views) do
            if v.rowsCache then Render(v) end
        end
        FM.TimingOwnOut(own)
    end)
end

FM.RowsDrawAgain = FM.QualityArrived -- the same for the names of the NPCs in another zone (FRV-1321, trade/Places.lua)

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
        for _, v in ipairs(id and T.views or {}) do ListForget(v, id) end
    end
end

-- A header clicked (Shift: a further sort level, ui/table/Rows.lua SortBy): the tab sorted by it, from its first row
function FM.TableSortClick(col, addLevel, v)
    v = v or view
    local tab = CurrentTab(v)
    SortBy(tab, col, addLevel)
    ListForget(v, tab.id)
    v.rowsCache = nil
    Render(v)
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

-- Whether the filters dialog should be open (the table shows it on Picks, Craft, Learn, its Level up and Farm)
function FM.FiltersWanted()
    return view.filtersOpen and true or false
end

-- Whether a view (the marketplace's window when nil) shows this tab now
function FM.TableShows(tab, v)
    return FM.TableShown(v) and CurrentTab(v) == tab
end

-- A changed filter of the tab shown computes it (the trigger "Filters changed", FM.FollowTabInputs): Farm, Upgrades and
-- Items by themselves, Level up's route from the numbers there are; a tab whose numbers are older than the data gets
-- them with the pass it shares, which makes a plan as each trigger does
function FM.TableFollow(tab)
    if tab.farm then
        FM.ComputeFarm(nil, "inputs")
    elseif tab.upgrades then
        FM.RefreshUpgrades("inputs")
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
        FM.ForgetSources()
        if FM.RequestPass("refresh") then return FM.TableBusy() end -- (its end draws the rows)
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
    local refresh = view.frame and view.frame.refresh
    local glow = refresh and refresh.waitGlow
    if not glow or glow:IsShown() == on then return end
    glow:SetShown(on)
    if on then refresh.waitPulse:Play() else refresh.waitPulse:Stop() end
end

-- The table is open (trade/sources/: a change of your bags, bank or mail shows the plan's progress while it shows);
-- v: another view
function FM.TableShown(v)
    local f = (v or view).frame
    return f ~= nil and f:IsShown() and true or false
end

-- Another tab: its rows at the place it had (FRV-27, ui/table/List.lua)
local function SelectTab(id)
    view.tab = id
    if TAB_BY_ID[id] and TAB_BY_ID[id].farm and FM.EnsureFarm then FM.EnsureFarm() end
    Settings().tableTab = id
    view.rowsCache = nil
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
    view.rowsCache = nil
    Render()
end
-- Learn's Recipes or Level up (FRV-539) the same way
FM.TableLearnListChanged = FM.TableItemsListChanged

-- The id of the tab shown, nil while the window is closed (ui/Upgrades.lua: its gold and Pawn follow it); a list of
-- Items and a Gear view by their list's id ("favs", "watch", "ignored"; FRV-328); v: another view's
function FM.TableTabShown(v)
    if not FM.TableShown(v) then return nil end
    local tab = CurrentTab(v)
    return tab.gearOf or tab.id
end

-- "Open item in Forever Free Market" on an item anywhere (FRV-77, FRV-711, ui/ItemClicks.lua): the marketplace on its Items tab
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
    ListForget(view, "database")
    Settings().tableTab = "database"
    -- found among all items, whatever list Items showed (FRV-328)
    if FM.SetTableItemsList then FM.SetTableItemsList("all") end
    FM.OpenTable("database")
    if not FM.TableShown() then return false, "closed" end
    -- its row at the top of the list, as near as the list allows (ui/table/List.lua)
    ListShowKey(view, key)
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
-- into the tab's search box ("" empties it); v: as another view shows them
function FM.TableRowsOf(tabId, search, v)
    v = v or view
    local tab = TAB_BY_ID[tabId]
    if not tab then return nil end
    if search ~= nil then v.search[tab.gearOf or tabId] = search ~= "" and search or nil end
    return BuildRows(tab, false, v)
end

-- Handed on to the files after this one
T.Render, T.SelectTab = Render, SelectTab
