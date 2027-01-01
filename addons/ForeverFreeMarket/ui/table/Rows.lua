local _, FM = ...

-- The rows of the tab shown: the settings, the current tab, the sort, the outlier fences, the kept lists (Favorites,
-- Ignored) and BuildRows
local T = FM.TableUI

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_floor = math.floor
local math_max = math.max
local string_lower = string.lower
local string_find = string.find
local table_sort = table.sort

local view, Name = T.view, T.Name
local TABS, TAB_BY_ID = T.TABS, T.TAB_BY_ID

local function Settings()
    return FM.GetSettings()
end

-- Tooltips on hover or only while Shift is held (FRV-155, FRV-186): every tooltip of this window is set with
-- FM.TableTip / FM.TableTipHook (ui/Filters.lua, which holds the rule) and its kind ("hover": rows, headers, the texts
-- with numbers; "shift": buttons, tabs, inputs, dropdowns, checkboxes, FRV-937), never with an OnEnter script of its own. True while
-- the setting is off and all of them show on plain hover
local function TipsOnHover()
    return FM.TableTipsOnHover ~= nil and FM.TableTipsOnHover()
end

-- The tab a view shows (the marketplace's when nil)
local function CurrentTab(v)
    local tab = TAB_BY_ID[(v or view).tab] or TABS[1]
    -- Items with a list (FRV-328): the list's own table, Watchlist, Favorites or Ignored
    if tab.database and FM.TableItemsList then
        local list = TAB_BY_ID[FM.TableItemsList()]
        if list and list.listOf == "database" then tab = list end
    end
    -- Learn with its Level up list (FRV-539, ui/LevelUp.lua)
    if tab.learn and FM.TableLearnList and FM.TableLearnList() == "levelup" then return TAB_BY_ID.levelup end
    -- Favorites or Ignored in their Gear view (FRV-207)
    if tab.favs and FM.TableViewOf and FM.TableViewOf(tab.id) == "gear" then return TAB_BY_ID[tab.id .. "Gear"] end
    return tab
end

-- Sort levels of a tab: { list = { { col, desc }, ... } }, the first level decides first. Click a header to
-- sort by it alone, Shift-click to add it as the next level (or flip it when it is one already).
local function DefaultDesc(col)
    if col.asc then return false end
    return col.align ~= "LEFT" -- names A-Z, numbers big first
end

-- The columns a saved sort was made for: when a tab's columns change, its saved sort goes back to the default
-- (a column without a header label by its tooltip's title: Picks' status, FRV-188, review round 2 of PR 90; an empty
-- part would shift the titles after it in the parse below)
local function ColumnSig(tab)
    local titles = {}
    for i, col in ipairs(tab.columns) do titles[i] = col.tipTitle or col.title end
    return table.concat(titles, "|")
end

local function SortState(tab)
    local s = Settings()
    if type(s.tableSort) ~= "table" then s.tableSort = {} end
    local state = s.tableSort[tab.id]
    if type(state) == "table" and state.col and not state.list then
        state = { list = { { col = state.col, desc = state.desc } } } -- saved before 1.11
    end
    -- a tab whose default sort changed drops a sort saved before (the Auctions tab's Time left, longest first, FRV-51):
    -- once, the sort saved after carries the tab's sortVersion
    if type(state) == "table" and tab.sortVersion and state.v ~= tab.sortVersion then state = nil end
    local sig = ColumnSig(tab)
    -- the same columns in another order (Picks' Conf. moved last, FRV-100) or with new ones between them (Picks' Amount,
    -- FRV-154): the saved sort follows its columns, as long as every column it was saved with is still there, one with a
    -- new title by the title it had (col.was: PPH, now PPD, FRV-1144)
    if type(state) == "table" and type(state.list) == "table" and type(state.sig) == "string" and state.sig ~= sig then
        local old, at, same = {}, {}, true
        for title in string.gmatch(state.sig, "[^|]+") do old[#old + 1] = title end
        for i, col in ipairs(tab.columns) do
            if col.was then at[col.was] = i end
            at[col.tipTitle or col.title] = i
        end
        for _, title in ipairs(old) do
            if not at[title] then same = false end
        end
        if same then
            for _, level in ipairs(state.list) do
                if type(level) == "table" and old[level.col] then level.col = at[old[level.col]] end
            end
            state.sig = sig
        end
    end
    local valid = type(state) == "table" and type(state.list) == "table" and #state.list > 0
        and (state.sig == nil or state.sig == sig) and not (tab.id == "latest" and state.sig == nil)
    if valid then
        for _, level in ipairs(state.list) do
            if type(level) ~= "table" or not tab.columns[level.col] then valid = false end
        end
    end
    if not valid then
        state = { list = {} }
        for _, d in ipairs(tab.defaultSort or {}) do state.list[#state.list + 1] = { col = d[1], desc = d[2] } end
        if #state.list == 0 then
            for i, col in ipairs(tab.columns) do
                if col.default then state.list[1] = { col = i, desc = true } end
            end
        end
        if #state.list == 0 then state.list[1] = { col = 1, desc = DefaultDesc(tab.columns[1]) } end
    end
    state.sig = sig
    state.v = tab.sortVersion
    s.tableSort[tab.id] = state
    return state
end

-- Header click: one level, or with Shift a further level
-- The sort of a tab by its id, for the tests (the columns a saved sort follows)
function FM.TableSortOf(tabId)
    local tab = TAB_BY_ID[tabId]
    return tab and SortState(tab) or nil
end

local function SortBy(tab, i, addLevel)
    local state = SortState(tab)
    local list = state.list
    local at
    for k, level in ipairs(list) do
        if level.col == i then at = k end
    end
    if addLevel then
        if at then
            list[at].desc = not list[at].desc
        else
            list[#list + 1] = { col = i, desc = DefaultDesc(tab.columns[i]) }
        end
    elseif at and #list == 1 then
        list[1].desc = not list[1].desc
    else
        state.list = { { col = i, desc = DefaultDesc(tab.columns[i]) } }
    end
end

---------------------------------------------------------------- rows

-- nil = any profession, else a profession's short name ("LW", FM.CraftInProf)
local function ProfFilter()
    return FM.TableProf(Settings())
end

-- Profit of one item (a craft that makes 2 counts per item; a flip per unit bought)
local function ProfitPerItem(row)
    if type(row.profit) ~= "number" then return nil end
    if row.units then return row.profit / math_max(row.units, 1) end
    return row.profit / FM.CraftYield(row.craft) -- what one craft makes on average (FRV-412)
end

-- The minimum profit per item of a Craft or Flip row (FRV-559): section "Craft" or "Flip" of the settings page's Rows
-- group, against what one item costs (a craft's cost over what it makes, a flip's over its units). 0 = no minimum
function FM.TableMinProfit(section, row, s)
    local rule = FM.SettingRule(s or Settings(), "tableMin" .. section)
    local cost = type(row) == "table" and tonumber(row.cost)
    if cost then
        if row.units then cost = cost / math_max(row.units, 1) else cost = cost / FM.CraftYield(row.craft) end
    end
    return FM.PicksMinUnit(rule, cost or 0)
end

-- Outliers: Tukey fences (3x the interquartile range) on profit per 1g within the tab, and vendor items
-- listed at over 10x the vendor price (anyone can buy them cheaply, such listings hardly sell)
local VENDOR_MARKUP_MAX = 10

-- kind: nil = every row; on Flip "vendor" its Vendor flips, "ah" its AH flips, each fenced apart (FRV-327, review
-- round 1 of PR 127: their profit per 1g differs by far, and the Vendor tab fenced its own rows until 1.88)
local function Fences(rows, kind)
    local values = {}
    for _, r in ipairs(rows) do
        if type(r.p1g) == "number" and (kind == nil or (r.kind == "vendor") == (kind == "vendor")) then
            values[#values + 1] = r.p1g
        end
    end
    if #values < 8 then return nil end
    table_sort(values)
    local q1 = values[math_floor(#values * 0.25) + 1]
    local q3 = values[math_floor(#values * 0.75) + 1]
    local spread = q3 - q1
    return q1 - 3 * spread, q3 + 3 * spread
end

local function IsOutlier(row, tab, lo, hi)
    -- a Vendor flip (FRV-327; the Vendor tab's rule until 1.88) listed at over 10x the vendor price
    if row.kind == "vendor" and row.vendorUnit and row.sell and row.sell > VENDOR_MARKUP_MAX * row.vendorUnit then return true end
    if lo and type(row.p1g) == "number" and (row.p1g < lo or row.p1g > hi) then return true end
    return false
end

local FAV_TABS = { "latest", "flips", "learn" }

-- Favorites and Ignored: one row per item of the set (settings.favorites, settings.excluded), its best use among the
-- tabs (Flip with its Vendor flips at any vendor, FRV-327)
local function KeptRows(trade, set)
    local out = {}
    if type(set) ~= "table" then return out end
    local hits = {}
    for _, id in ipairs(FAV_TABS) do
        local rows = id == "flips" and FM.FlipTabRows(trade) or (trade and trade[TAB_BY_ID[id].data])
        for _, row in ipairs(rows or {}) do
            if set[row.key] then
                hits[row.key] = hits[row.key] or {}
                local list = hits[row.key]
                list[#list + 1] = { id = id, row = row }
            end
        end
    end
    for key in pairs(set) do
        local fav = { key = key, fav = true, tabs = {} }
        local seenTab = {}
        for _, hit in ipairs(hits[key] or {}) do
            local row = hit.row
            if not seenTab[hit.id] then
                seenTab[hit.id] = true
                fav.tabs[#fav.tabs + 1] = hit.id
            end
            if type(row.p1g) == "number" and (not fav.p1g or row.p1g > fav.p1g) then
                fav.use, fav.src, fav.p1g = hit.id, row, row.p1g
            end
            -- an AH flip's sell is its relist price; a Vendor flip's is the item's List at; a craft's in a risen market
            -- (FRV-783) is what it counts at, its List at row.listAt
            if (hit.id ~= "flips" or row.kind == "vendor") and not fav.sell then fav.sell = row.listAt or row.sell end
            if not fav.qty then fav.qty, fav.own = row.qty, row.own end
            if not fav.sold12 then fav.sold12, fav.soldWide = row.sold12, row.soldWide end
        end
        if not fav.use and hits[key] then fav.use, fav.src = hits[key][1].id, hits[key][1].row end
        if not fav.sell or not fav.qty then
            -- in no tab right now: the latest record
            local f = FM.LatestRecord(key)
            if f then
                fav.sell = fav.sell or FM.Dec(f[2])
                fav.qty = fav.qty or FM.Dec(f[3])
            end
        end
        out[#out + 1] = fav
    end
    return out
end

-- An Items row's best use (KeptRows' entry of the item). It looks through all rows of the tabs, and one row tooltip asks for
-- it many times (its text, each click hint): within a function made by OneHover(fn) an item is looked up once (FRV-1226)
local found -- the entries of the hover going on, by item; nil outside of one
local function BestUse(key)
    local best = found and found[key]
    if best then return best end
    best = KeptRows(FM.trade, { [key] = true })[1]
    if found then found[key] = best end
    return best
end
local function OneHover(fn)
    return function(...)
        found = {}
        local ok, err = pcall(fn, ...)
        found = nil -- (also after an error: a click later looks at the rows of its own time)
        if not ok then error(err, 0) end
    end
end

-- The craft of an item for "Add item to sniper" (FRV-712): from as FM.AddPickFrom names it ("craft", "learn") and the
-- recipe, out of the rows KeptRows finds an Items row's craft use in; nil without one. No rows yet in this session: the
-- recipes those rows are made of (FM.BuildSources)
function FM.TableCraftUse(key)
    local trade = FM.trade
    if type(trade) == "table" and not trade.empty and not trade.rowless then
        for _, id in ipairs({ "latest", "learn" }) do
            for _, row in ipairs(trade[TAB_BY_ID[id].data] or {}) do
                if row.key == key then
                    local from = FM.AddPickFrom(TAB_BY_ID[id], row)
                    if from then return from, row.craft end
                end
            end
        end
        return nil
    end
    local sources = FM.sources or FM.BuildSources()
    local craft = sources and sources.byKey and sources.byKey[key]
    if not craft then return nil end
    return craft.learned and "craft" or "learn", craft
end

-- The rows of a tab (the view's when nil) as a view shows them (v; the marketplace's when nil).
-- lookup: the rows a sticky window looks its
-- row up in (FRV-80): the tab's filters, not the name search, unsorted, picks without sections
-- BuildRows records for the table's empty text (FRV-27, ui/table/Render.lua EmptyText) what left out rows of the tab it
-- built: v.dropped = { tab, search = rows the search left out, filters = the names of the filters that left out
-- rows, in the order met }
local function BuildRows(tab, lookup, v)
    v = v or view
    tab = tab or CurrentTab(v)
    local dropped = { tab = tab.id, search = 0, filters = {}, seen = {}, hidden = {}, hiddenOf = {} }
    if not lookup then v.dropped = dropped end
    -- a filter that left out a row, by its name
    local needle -- the search, in lower case
    -- Whether the search finds a row by its name. Upgrades: the name with its suffix ("... of the Monkey"), not the item
    -- ID's base name; a crafting station's recipe (FRV-454) also by its Blueprint's name ("Blueprint: Sewing Machine")
    local function Found(row)
        -- (Sell, Auctions: a variant's own name too, FRV-744)
        local hay = tab.upgrades and (row.name or "") or (tab.sell or tab.auctions) and row.name or Name(row.key)
        if row.craft and row.craft.camping then hay = hay .. " Blueprint: " .. tostring(row.craft.recipe or "") end
        -- one made by using an item also by that item's name, as its name shows it (FRV-544)
        local use = not tab.upgrades and FM.TableUseCraft and FM.TableUseCraft(row)
        if use then hay = hay .. " " .. tostring(use.useName or "") end
        return string_find(string_lower(hay), needle, 1, true) ~= nil
    end
    -- row: the one it left out; one the search finds is named with its filter when nothing else is found (FRV-1335)
    local function Drop(name, row)
        if lookup then return end
        if row and needle and not dropped.hiddenOf[row] and Found(row) then
            dropped.hiddenOf[row] = true
            dropped.hidden[#dropped.hidden + 1] = { key = row.key, name = row.name, why = name }
        end
        if dropped.seen[name] then return end
        dropped.seen[name] = true
        dropped.filters[#dropped.filters + 1] = name
    end
    -- Database (FRV-77, ui/Database.lua): every item with prices; its Rarities, Level, search and sort are applied
    -- there, on rows made once per data change (ignored items are listed too)
    if tab.database then
        local typed = not lookup and (v.search.database or "") or ""
        -- the item a click outside found (ui/ItemClicks.lua) is listed whatever Rarities and Level say (review round 1 of PR 119)
        return FM.DatabaseTabRows(typed ~= "" and string_lower(typed) or nil, SortState(tab).list, tab.columns, lookup,
            not lookup and v.found or nil)
    end
    -- Level up (FRV-539, ui/LevelUp.lua): the route's stretches, its search (a recipe's name) and sort applied there
    if tab.levelUp then
        local typed = not lookup and (v.search.levelup or "") or ""
        return FM.LevelUpTabRows and FM.LevelUpTabRows(typed ~= "" and string_lower(typed) or nil, SortState(tab).list,
            tab.columns, lookup) or {}
    end
    -- Buy (FRV-97, ui/buy/Rows.lua): its list's groups, each sorted on its own under its heading; its own search
    if tab.buy then
        return FM.BuyTabRows and FM.BuyTabRows(SortState(tab).list, tab.columns, lookup) or {}
    end
    -- Picks with every kind of pick excluded in its filters (FRV-209): no rows and no sections (also not the plan shown
    -- while the new one is made), Render says why
    if tab.picks and FM.PicksAllExcluded() then return {} end
    local trade = FM.trade
    local s = Settings()
    local text = not lookup and (v.search[tab.gearOf or tab.id] or "") or "" -- a Gear view searches as its tab
    needle = text ~= "" and string_lower(text) or nil
    local source
    if tab.farm then
        source = FM.farm and FM.farm.rows or {}
    elseif tab.gearView then
        -- the gear among the favorites or ignored items with the Upgrades tab's numbers (FRV-207, ui/Upgrades.lua)
        source = FM.GearViewRows and FM.GearViewRows(tab.ignored and s.excluded or s.favorites) or {}
    elseif tab.ignored then
        -- the items you ignored and the picks you hid whose time runs (FRV-218, FRV-627: "(hidden)", right-click > Show
        -- this pick again); an item both is ignored
        local hidden = FM.HiddenPicks and FM.HiddenPicks() or {}
        local set = {}
        for key in pairs(type(s.excluded) == "table" and s.excluded or {}) do set[key] = true end
        for key in pairs(hidden) do set[key] = true end
        source = KeptRows(trade, set)
        for _, row in ipairs(source) do
            if hidden[row.key] and not FM.IsExcluded(row.key) then row.hiddenPick = hidden[row.key] end
        end
    elseif tab.favs then
        source = KeptRows(trade, s.favorites)
    elseif tab.watch then
        -- every price watch with its best use, as Favorites builds them, and its state (FRV-146, ui/Watch.lua)
        source = FM.WatchTabRows(KeptRows(trade, FM.WatchSet()))
    elseif tab.upgrades then
        -- the scored upgrades and set bundles (FRV-289) with their Cost-Benefit, the slots, the search and BIS or BCS
        -- applied (ui/Upgrades.lua)
        source = FM.UpgradesTabRows and FM.UpgradesTabRows(needle) or {}
    elseif tab.sell then
        -- what your bags hold that can go to the AH, with its price to list at (FRV-50, ui/sell/Rows.lua)
        source = FM.SellTabRows and FM.SellTabRows() or {}
    elseif tab.auctions then
        -- your auctions, one row each (FRV-136, ui/Auctions.lua)
        source = FM.AuctionsTabRows and FM.AuctionsTabRows() or {}
    elseif tab.id == "flips" then
        -- the AH flips and the Vendor flips (FRV-327), each kind left out by its Exclude filter
        local f = FM.TableFilters("flips")
        source = FM.FlipTabRows(trade, { noVendor = f.noVendor == true, noFlip = f.noFlip == true })
        -- the kinds they leave out never reach the loop below: named while they are set
        if f.noFlip == true then Drop("Exclude AH flips") end
        if f.noVendor == true then Drop("Exclude vendor flips") end
    else
        source = trade and trade[tab.data] or {}
    end
    local out = {}
    -- Craft and Learn (FRV-622, trade/Crafters.lua): one row per product, of the characters that count (the character
    -- dropdown) and the profession chosen the first one that passes the tab's filters (FRV-89: how far above its skill
    -- and character level a recipe may go, at its own ones); when none passes, the filter that left it out
    -- (crafterWhy). Picks applies its filters in its plan (trade/picks/)
    local filters, crafterWhy = nil, {}
    if tab.crafts or tab.learn then
        filters = FM.TableFilters(tab.id)
        local prof, char = ProfFilter(), FM.TableChar(s)
        local rows = {}
        for _, base in ipairs(FM.CrafterSource(trade, tab.id, char)) do
            local row, why = FM.CrafterRow(base, tab.id, filters, char, prof)
            if row then
                rows[#rows + 1] = row
                crafterWhy[row] = why
                -- a recipe over the cap of its rank that the filters leave out moves no fence of Hide outlier rows
                if why and why ~= FM.EXCLUDE_BOP and tab.crafts and row.craft.later then
                    rows[#rows] = nil
                    Drop(why, row)
                end
            elseif why then
                Drop(why, base)
            end
        end
        source = rows
    end
    local hideOutliers = s.tableNoOutliers and not tab.picks and not tab.farm and not tab.favs and not tab.learn
        and not tab.upgrades and not tab.sell and not tab.watch and not tab.auctions -- an upgrade has no profit per 1g, the Sell tab lists all you hold, Auctions all you list
    local lo, hi, vlo, vhi
    if hideOutliers and tab.id == "flips" then
        lo, hi = Fences(source, "ah")
        vlo, vhi = Fences(source, "vendor")
    elseif hideOutliers then
        lo, hi = Fences(source)
    end
    if not lookup then v.outliers, v.bopHidden, v.sellHidden = 0, 0, 0 end
    -- Flip: Exclude dip flips of its filters (FRV-259, on by default)
    local noDip = tab.id == "flips" and FM.TableFilters("flips").noDip == true
    -- Farm (FRV-701): the zone chosen, only the rows with a measured pace (FRV-702), and one line per zone; a sticky window
    -- finds its row with every choice of them
    local farmSet = tab.farm and not lookup and FM.TableFilters("farm") or nil
    local zoneOnly = farmSet and farmSet.farmZone ~= "" and farmSet.farmZone or nil
    for _, row in ipairs(source) do
        local keep = true
        local rlo, rhi = lo, hi
        if row.kind == "vendor" and tab.id == "flips" then rlo, rhi = vlo, vhi end -- a Vendor flip: its own kind's fences
        if hideOutliers and IsOutlier(row, tab, rlo, rhi) then
            keep = false
            Drop("Hide outlier rows", row)
            if not lookup then v.outliers = v.outliers + 1 end
        end
        if tab.farm then
            -- its Zone (FRV-701); an area is found by its place, its zone and every mob in it
            if zoneOnly and row.zone ~= zoneOnly then
                keep = false
                Drop("Zone")
            elseif farmSet and farmSet.farmMeasured and not FM.FarmMeasured(row) then
                keep = false
                Drop("Only what I measured")
            elseif needle and not string_find(string_lower(FM.FarmRowText(row)), needle, 1, true) then
                keep = false
                dropped.search = dropped.search + 1
            end
        else
            -- none of its characters passes the filters of Craft or Learn; "Exclude BoP" comes after all the others (below)
            local bop = crafterWhy[row] == FM.EXCLUDE_BOP
            if crafterWhy[row] and not bop then
                keep = false
                Drop(crafterWhy[row], row)
            end
            if noDip and row.kind == "dip" then
                keep = false
                Drop("Exclude dip flips", row)
            end
            -- Learn's Profitable (FRV-290, unchecked by default): only recipes whose craft earns, a PPG of at least 1c, by
            -- the numbers the row shows (its week where it has one, in profit on 80% of the weighted days; FRV-749)
            if keep and tab.learn and filters.learnProfitable and not FM.LearnPays(row) then
                keep = false
                Drop("Profitable", row)
            end
            -- the settings page's Min. Craft profit and Min. Flip profit (FRV-559, Settings > Marketplace > Rows): a % of
            -- what one item costs and / or an amount per item (FM.SettingRule, FM.PicksMinUnit); neither checked: no
            -- minimum. Craft's applies while its Profitable is checked, Flip's always (its Vendor flips too)
            if keep and tab.crafts then
                -- Craft's Profitable (FRV-291, checked by default): a craft earns (at least 1c per item) and at least
                -- its minimum; unchecked, every craft, losing ones and those without a known profit too
                local per = filters.profitable ~= false and ProfitPerItem(row)
                if per == nil or (per and per < 0.5) then
                    keep = false
                    Drop("Profitable", row)
                elseif per and per < FM.TableMinProfit("Craft", row) then
                    keep = false
                    Drop("Min. Craft profit (Settings)", row)
                end
            elseif keep and tab.id == "flips" then
                local min = FM.TableMinProfit("Flip", row)
                local per = min > 0 and ProfitPerItem(row)
                if min > 0 and (not per or per < min) then
                    keep = false
                    Drop("Min. Flip profit (Settings)", row)
                end
            end
            -- ignored items show only in Items' Ignored list (FRV-83, FRV-328), a favorite too; the Watchlist lists every
            -- watch (FRV-146)
            -- your own auctions (FRV-136) and what you hold (FRV-1342) are listed whether the item is ignored or not
            if keep and not tab.ignored and not tab.watch and not tab.auctions and not tab.sell and FM.IsExcluded(row.key) then
                keep = false
                Drop("your Ignored list", row)
            end
            -- Selling has a list of its own; an item on it shows while you opened it by hand (ui/sell/Clicks.lua)
            if keep and tab.sell and FM.SellRemoved(row.key) and not FM.SellOpened(row) then
                keep = false
                Drop("removed from Selling, \"Show ignored\" lists it", row)
                if not lookup then v.sellHidden = v.sellHidden + 1 end
            end
            -- Rarities of Craft, Flip and Learn (FRV-278, FRV-290): the crafted or resold item's quality; Picks
            -- applies its own in its plan (a pick you set stays)
            if keep and not tab.picks and FM.TableRarityHidden(tab.id, row.key) then
                keep = false
                Drop("Rarities", row)
            end
            -- a pick hidden just now (FRV-193, FRV-627): gone at once, the next plan is made without it
            if keep and tab.picks and row.hiddenNow then keep = false end
            if keep and needle and not Found(row) then
                keep = false
                dropped.search = dropped.search + 1
            end
            -- Learn's Exclude BoP (FRV-1282): the rows it alone leaves out, counted for the footer
            if keep and bop then
                keep = false
                Drop(FM.EXCLUDE_BOP, row)
                if not lookup then v.bopHidden = v.bopHidden + 1 end
            end
        end
        if keep then out[#out + 1] = row end
    end
    if lookup then
        if tab.farm then
            for _, row in ipairs(FM.FarmZoneRows(out)) do out[#out + 1] = row end
        end
        return out
    end
    -- By zone (FRV-701) is about areas: without Questie's map there are none, and the list stays as it is
    if farmSet and farmSet.farmByZone and FM.farm and FM.farm.questie ~= false then
        for _, row in ipairs(out) do
            if not row.area then Drop("By zone") break end
        end
        out = FM.FarmZoneRows(out)
    end
    -- sort by every level in turn; empty values last, the name breaks ties
    local levels = SortState(tab).list
    local values = {}
    for _, row in ipairs(out) do
        local v = {}
        for k, level in ipairs(levels) do v[k] = tab.columns[level.col].sort(row) end
        values[row] = v
    end
    table_sort(out, function(a, b)
        -- Watchlist: the met watches first, whatever the columns sort by (FRV-146)
        if tab.watch and a.met ~= b.met then return a.met and true or false end
        local va, vb = values[a], values[b]
        for k, level in ipairs(levels) do
            local x, y = va[k], vb[k]
            if x ~= nil or y ~= nil then
                if x == nil then return false end
                if y == nil then return true end
                if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
                if x ~= y then
                    if level.desc then return x > y end
                    return x < y
                end
            end
        end
        -- Farm: dungeon rows (FRV-303), which have no Gold/h and come last by it, the most per kill first among themselves
        if tab.farm and a.noRate and b.noRate and a.perKill ~= b.perKill then return (a.perKill or 0) > (b.perKill or 0) end
        -- Upgrades: two suffixes of one item keep their order from render to render
        -- Auctions (FRV-136): two auctions of one item too
        -- Sell: two variants of one item you hold (FRV-504)
        if (tab.upgrades or tab.auctions or tab.sell) and a.id ~= b.id and Name(a.key) == Name(b.key) then return tostring(a.id) < tostring(b.id) end
        -- Farm: by what its first columns show, many rows share their best item (FRV-701)
        if a.zoneRow and b.zoneRow then return FM.FarmZoneBefore(a, b) end
        if tab.farm then return FM.FarmRowText(a) < FM.FarmRowText(b) end
        return Name(a.key) < Name(b.key)
    end)
    if tab.picks then
        -- two sections, each sorted on its own: the plan, then good picks outside it; every pick takes two
        -- lines: its numbers, then its steps (listPos = its place in the shown list, for the footer). Yours that wait for
        -- their crafting station are the first ones outside (FRV-1215)
        local plan, extra, waiting = {}, {}, 0
        for _, pick in ipairs(out) do
            local list = (pick.extra or pick.waits) and extra or plan
            if pick.waits and not pick.extra then waiting = waiting + 1 end
            table.insert(list, pick.waits and not pick.extra and waiting or #list + 1, pick)
        end
        local lines, pos = {}, 0
        for _, section in ipairs({ { id = "plan", list = plan }, { id = "extra", list = extra } }) do
            if section.list[1] then
                local over = section.id == "plan" and FM.PlanOverBudget and FM.PlanOverBudget(trade)
                lines[#lines + 1] = { section = section.id, sectionText = over and T.SECTION_TEXT.over or nil }
                for _, pick in ipairs(section.list) do
                    pos = pos + 1
                    pick.listPos = pos
                    lines[#lines + 1] = pick
                    lines[#lines + 1] = { key = pick.key, stepsOf = pick }
                end
            end
            -- the plan's end: it needs more than the budget, or than all your gold (FRV-627, FRV-1245)
            if section.id == "plan" and section.list[1] and FM.PlanEndLine then
                local id, text = FM.PlanEndLine(trade)
                if id then lines[#lines + 1] = { section = id, sectionText = text } end
            end
        end
        return lines
    end
    return out
end

-- Handed on to the files after this one
T.Settings, T.TipsOnHover, T.CurrentTab, T.SortState, T.SortBy = Settings, TipsOnHover, CurrentTab, SortState, SortBy
T.ProfFilter, T.BestUse, T.OneHover, T.BuildRows = ProfFilter, BestUse, OneHover, BuildRows
