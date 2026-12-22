local _, FM = ...

-- Where the headers, columns and rows sit, the title bar's status text and the footer line
local T = FM.TableUI

local ipairs = ipairs
local tostring = tostring
local math_min = math.min
local string_format = string.format

local ROW_H, FLIP_STALE, GREY, YELLOW = T.ROW_H, T.FLIP_STALE, T.GREY, T.YELLOW
local ORANGE, WHITE, RED, view, ViewOf = T.ORANGE, T.WHITE, T.RED, T.view, T.ViewOf
local Age = T.Age
local TAB_BY_ID = T.TAB_BY_ID
local TipsOnHover, CurrentTab, SortState, ProfFilter = T.TipsOnHover, T.CurrentTab, T.SortState, T.ProfFilter

-- Where a column starts; with its tab (tab), the widths as shown: a fill column also has the width of the columns
-- hidden after it (ShownWidth)
local ShownWidth
local function ColumnX(columns, index, tab)
    local x = 14
    for i = 1, index - 1 do x = x + (tab and ShownWidth(tab, i) or columns[i].width) end
    return x
end

-- Picks: its budget row (FRV-95) and its summary line take the header's place, the header and the list move down two
-- rows (Flip and Upgrades: their age line when the listings are old, v.stale: one row; Auctions: the bar of
-- Undercut scan and Cancel undercut, one row, FRV-51; Level up: its route's summary line, one row, FRV-539; Farm: its
-- line while its numbers are not yours yet, FRV-701; Buy: its search line, FRV-732)
local function ListShift(v, tab)
    if tab.picks then return 2 * ROW_H end
    if tab.auctions or tab.levelUp or tab.buy then return ROW_H end -- Level up: its route's summary line (FRV-539)
    return ((tab.id == "flips" or tab.upgrades or tab.farm) and v.stale) and ROW_H or 0
end

-- Flip: how old the prices are once that matters (nil while they are fresh): cheap listings go within minutes.
-- Upgrades: the same from an hour on, in its own words (ui/Upgrades.lua). Farm (FRV-701): without Questie what its list
-- can hold, else that the areas are estimates until your farm log has a pace of yours (30 minutes of kills)
local function FlipStaleText(tab)
    if tab.upgrades then return FM.UpgradesStaleText and FM.UpgradesStaleText() or nil end
    if tab.farm then
        local f = FM.farm
        if not (f and f.rows and f.rows[1]) then return nil end
        if f.questie == false then return GREY .. FM.FARM_NO_MAP .. "|r" end
        for _, row in ipairs(f.kphOwn and {} or f.rows) do
            if row.area then
                return GREY .. "These are estimates. Kill and loot, and the rows learn your pace and your drops.|r"
            end
        end
        return nil
    end
    if tab.id ~= "flips" then return nil end
    local r = FM.R()
    -- the scan the rows are of: with Auto-refresh off a newer one waits for Refresh (FRV-673)
    local last = type(FM.trade) == "table" and FM.trade.t or r and r.last and r.last.t
    if not last then return nil end
    local age = FM.Now() - last
    if age < FLIP_STALE then return nil end
    -- FRV-135: Underpriced and Buy-out rows are old after 15 minutes, Dip rows after an hour (FM.FlipStale)
    return ORANGE .. "Prices are " .. Age(age) .. " old (from " .. date("%H:%M", last) .. "): "
        .. (age < FM.FLIP.STALE.dip and "Underpriced and Buy-out rows grey, their cheap listings are probably gone|r"
        or "every row grey, the cheap listings are probably gone|r")
end

-- Columns shown: the last ones a tab hides now are left out: Learn's Profession while a profession is chosen in the
-- dropdown
local function Hidden(col)
    return col.hideWithProf and ProfFilter() ~= nil or false
end

local function ShownCount(tab)
    local n = #tab.columns
    while n > 0 and Hidden(tab.columns[n]) do n = n - 1 end
    return n
end

-- A column's width; a "fill" column also takes the width of the hidden columns after it
function ShownWidth(tab, i)
    local width = tab.columns[i].width
    local hidden = #tab.columns - ShownCount(tab)
    if tab.columns[i].fill and hidden > 0 then
        for k = #tab.columns - hidden + 1, #tab.columns do width = width + tab.columns[k].width end
    end
    return width
end

-- the Sell tab's post bar takes the last two rows (FRV-50), so does the Buy tab's bar (FRV-97)
local function VisibleRows(v, tab)
    return v.rows - ListShift(v, tab) / ROW_H - ((tab.sell or tab.buy) and 2 or 0)
end

local function LayoutColumns(v)
    local f, top = v.frame, v.top
    local tab = CurrentTab(v)
    local columns = tab.columns
    local levels = SortState(tab).list
    local shift = ListShift(v, tab)
    local shown = ShownCount(tab)
    local iconRoom = tab.inlineIcon and 0 or 22 -- room for the row icon left of the first column
    f.headerLine:ClearAllPoints()
    f.headerLine:SetPoint("TOPLEFT", f, "TOPLEFT", 14, top + 1 - shift)
    local width = T.ListWidth(tab, v)
    if width then
        -- Buy and Sell: the listings panel takes the right of the window (FRV-97, FRV-734, ui/Listings.lua)
        f.headerLine:SetPoint("TOPRIGHT", f, "TOPLEFT", 14 + width, top + 1 - shift)
    else
        f.headerLine:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, top + 1 - shift)
    end
    for i, header in ipairs(f.headers) do
        local col = i <= shown and columns[i] or nil
        if col then
            local width = ShownWidth(tab, i)
            local level, order
            for k, l in ipairs(levels) do
                if l.col == i then level, order = l, k end
            end
            local x = ColumnX(columns, i, tab)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", f, "TOPLEFT", x, top + 24 - shift)
            header:SetSize(width - 4, 22)
            header.text:ClearAllPoints()
            local align = col.align or "RIGHT"
            header.text:SetPoint(align, header, align, align == "LEFT" and 2 or -2, 0)
            header.text:SetJustifyH(align)
            local sorted = level ~= nil
            -- with more sort levels, each sorted header shows its place
            -- a little over its column rather than cut (its neighbor's text ends at the other side), inside the window
            local room = math_min(width + 10, align == "LEFT" and v.w - 16 - x or x + width - 14)
            FM.FitText(header.text, (sorted and WHITE or YELLOW) .. col.title .. "|r"
                .. ((sorted and #levels > 1) and (GREY .. " " .. order .. "|r") or ""), room)
            header.arrow:ClearAllPoints()
            if align == "LEFT" then
                header.arrow:SetPoint("LEFT", header.text, "RIGHT", 2, 0)
            else
                header.arrow:SetPoint("RIGHT", header.text, "LEFT", -2, 0)
            end
            header.arrow:SetTexture((level and level.desc) and "Interface\\Buttons\\Arrow-Down-Up" or "Interface\\Buttons\\Arrow-Up-Up")
            header.arrow:SetShown(sorted)
            header:Show()
        else
            header:Hide()
        end
    end
    -- where each shown column's cell sits in a row (x from the row's left edge); the row frames of the list
    -- (ui/table/List.lua) take it in LayoutRow when they are filled
    local cols = {}
    for i = 1, #f.headers do
        local col = i <= shown and columns[i] or nil
        cols[i] = col and { x = ColumnX(columns, i, tab) - 14, width = ShownWidth(tab, i), align = col.align or "RIGHT",
            status = col.status, edit = col.edit } or false
    end
    v.cols, v.iconRoom = cols, iconRoom
    v.layoutGen = (v.layoutGen or 0) + 1
end

-- A row frame's cells at the columns of its view's tab (LayoutColumns), once per layout: each on the row's first line
-- (ROW_H / 2 below its top: a pick is two lines high, FRV-27), left-aligned ones after the row's icon in the first column
local function LayoutRow(button)
    local v = ViewOf(button)
    if button.layoutGen == v.layoutGen or not v.cols then return end
    button.layoutGen = v.layoutGen
    local mid = -ROW_H / 2
    local iconRoom = v.iconRoom or 22
    button.icon:ClearAllPoints()
    button.icon:SetPoint("LEFT", button, "TOPLEFT", 1, mid)
    for i, cell in ipairs(button.cells) do
        local c = v.cols[i]
        if c then
            cell:ClearAllPoints()
            cell:SetWidth(c.width - 6 - (i == 1 and iconRoom + 2 or 0))
            if c.align == "LEFT" then
                cell:SetPoint("LEFT", button, "TOPLEFT", c.x + 2 + (i == 1 and iconRoom or 0), mid)
            else
                cell:SetPoint("RIGHT", button, "TOPLEFT", c.x + c.width - 4, mid)
            end
            cell:SetJustifyH(c.align)
            -- the status icon (Picks, FRV-188) in the middle of its column, right of Expected's numbers
            if c.status then
                button.status:ClearAllPoints()
                button.status:SetPoint("CENTER", button, "TOPLEFT", c.x + c.width / 2 - 1, mid)
            end
            -- the column's input and its number's click area (Picks' Amount, FRV-154, FRV-626) end where its numbers do
            if c.edit then
                for _, part in ipairs({ button.amount, button.amountHit }) do
                    part:ClearAllPoints()
                    part:SetPoint("RIGHT", button, "TOPLEFT", c.x + c.width - 4, mid)
                end
            end
        end
    end
end

-- The latest snapshot's age in the title bar (FRV-27): white while it is fresh, yellow from SNAPSHOT_OLD, red from
-- SNAPSHOT_STALE (seconds). Its tooltip says why (ui/table/Frame.lua)
local SNAPSHOT_OLD = 2 * 3600
local SNAPSHOT_STALE = 8 * 3600
FM.SNAPSHOT_OLD, FM.SNAPSHOT_STALE = SNAPSHOT_OLD, SNAPSHOT_STALE

-- The color of a snapshot that old: WHITE, YELLOW or RED
local function SnapshotColor(age)
    if age >= SNAPSHOT_STALE then return RED end
    if age >= SNAPSHOT_OLD then return YELLOW end
    return WHITE
end
FM.TableSnapshotColor = SnapshotColor -- for the tests

-- Title bar, right: how old the market data is (a deep scan or a Battle.net snapshot, whichever is newer)
local function StatusText()
    -- the Watchlist: when its prices were checked and from where (FRV-146, ui/Watch.lua)
    if CurrentTab().watch and FM.WatchStatusText then return FM.WatchStatusText() end
    local trade = FM.trade
    local r = FM.R()
    local last = r.last and r.last.t
    local parts = {}
    if last then
        local age = FM.Now() - last
        parts[#parts + 1] = GREY .. "Latest snapshot |r" .. SnapshotColor(age) .. Age(age) .. "|r" .. GREY .. " ago|r"
    else
        parts[#parts + 1] = GREY .. "No snapshot yet|r"
    end
    -- Pawn scoring gear for the Upgrades tab (FRV-203) counts too; on Picks only a new plan (FRV-721)
    local busy = FM.TradeBusy and FM.TradeBusy() or (trade and trade.busy)
    if CurrentTab().picks and FM.PlanPending then busy = FM.PlanPending() end
    if busy or (FM.FarmBusy and FM.FarmBusy())
        or (FM.UpgradesBusy and FM.UpgradesBusy()) then
        parts[#parts + 1] = YELLOW .. "computing...|r"
    end
    return table.concat(parts, GREY .. "  ·  |r")
end
FM.TableStatusText = StatusText -- for the tests

-- What of a tab waits for Shift (FRV-186): the elements of the "shift" kind it shows (the search box on every tab,
-- Picks' budget row, Amount inputs and checkboxes, the Rarities dropdown of Picks, Craft, Flip and Learn (FRV-278,
-- FRV-290), the row filters of Craft, Learn and Flip (FRV-326), the character and profession dropdowns (FRV-622))
local function ShiftHint(tab)
    -- Upgrades: the search box and the Level boxes, Rarities, Slots and Spec, Upgrade, BIS, BCS and Set (FRV-203, FRV-244, FRV-289, FRV-605)
    -- Items' lists (FRV-328): the search box and the list's dropdown; Favorites and Ignored also the Marketplace / Gear
    -- dropdown (FRV-207), in both views
    if tab.favs then return "  ·  hold Shift over the search box and the dropdowns for their tips" end
    if tab.watch then return "  ·  hold Shift over the search box and the dropdown for their tips" end
    if tab.picks or tab.upgrades then return "  ·  hold Shift over inputs, dropdowns and checkboxes for their tips" end
    if tab.sell then return "  ·  hold Shift over inputs and the dropdown for their tips" end -- the post bar (FRV-50)
    -- Buy: the search box, Recent, List, Only what is left to buy and the bar's inputs (FRV-97)
    if tab.buy then return "  ·  hold Shift over inputs, dropdowns and the checkbox for their tips" end
    -- Craft and Learn: the search box, Rarities (FRV-278; Learn's since 1.80, FRV-290), their row filters (FRV-326), the
    -- profession and the character (FRV-622)
    if tab.crafts or tab.learn then return "  ·  hold Shift over inputs, dropdowns and checkboxes for their tips" end
    -- Level up: the search box, its list dropdown, Target skill, Vendor only, the mode (FRV-629), the profession and the
    -- character (FRV-539)
    if tab.levelUp then return "  ·  hold Shift over inputs, dropdowns and the checkbox for their tips" end
    -- Flip: the search box, Rarities, its three checkboxes (FRV-326)
    if tab.id == "flips" then return "  ·  hold Shift over inputs, dropdowns and checkboxes for their tips" end
    -- Farm: the search box, Zone, By zone and Only what I measured (FRV-701, FRV-702)
    if tab.farm then return "  ·  hold Shift over inputs, the dropdown and the checkboxes for their tips" end
    if tab.database then return "  ·  hold Shift over inputs and dropdowns for their tips" end
    return "  ·  hold Shift over the search box for its tip"
end

-- The rows a tab shows, for the footer: first, last and how many there are. The list's own (ui/table/List.lua: the rows
-- more than half in view) while it holds this tab's rows; else from the top (the tests: the stubs cannot build it).
-- Picks counts picks, not its section lines; so does Buy its items, not its group headings (FRV-97)
local function ShownRange(v, tab, total)
    local first, last, count = nil, nil, nil
    if T.ListRange then first, last, count = T.ListRange(tab, v) end
    if first then return first, last, count end
    local visible = VisibleRows(v, tab)
    if tab.picks or tab.buy then
        local firstPos, lastPos
        count = 0
        for i, row in ipairs(v.rowsCache or {}) do
            if row.listPos and not row.stepsOf then
                count = count + 1
                if i <= visible then
                    firstPos = firstPos or row.listPos
                    lastPos = row.listPos
                end
            end
        end
        return firstPos or 0, lastPos or 0, count
    end
    return total > 0 and 1 or 0, math_min(total, visible), total
end

-- The Auction House tabs the strip shows only while the AH is open (Sell, Auctions; those Settings > Tabs leaves
-- checked, none while Auctionator's tabs are used), named once in the text before the first snapshot (FRV-415); nil when all are unchecked
local function AHTabsNote()
    local names = {}
    for _, id in ipairs({ "sell", "auctions" }) do
        local tab = TAB_BY_ID[id]
        if tab and FM.AHTabOn(id) then names[#names + 1] = tab.label end
    end
    if not names[1] then return nil end
    local text = names[1]
    for i = 2, #names do text = text .. (i == #names and " and " or ", ") .. names[i] end
    return text .. (names[2] and " show" or " shows") .. " only while the Auction House is open."
end

local SCAN_TAKES = "It takes a few seconds: keep the Auction House open until it is saved."

-- Before the first snapshot (FRV-415): the marketplace needs one deep scan of the Auction House, and how it comes. Away
-- from the AH: by itself when you open it ("Deep scan when the AH opens", on by default; never "click" then), else
-- "FM: scan" or /fm scan there, after the server's 15 minutes when they still run (a scan stopped by closing the AH,
-- FM.DeepScanNextIn), and which tabs show only at the AH. At the AH: the scan's state or why it waits, in
-- FM.DeepScanRefusal's words. With the "FM:" buttons hidden (FRV-596) only /fm scan is named. short: the footer's one line
local function FirstScanText(short)
    local s = FM.GetSettings()
    local button = FM.AHButtonShown("scan")
    local click = button and "click \"FM: scan\" or type /fm scan" or "type /fm scan"
    local auto = s.autoDeepScan and true or false
    local rescan = auto and s.rescanWhileOpen and true or false
    local nextIn = FM.DeepScanNextIn and FM.DeepScanNextIn()
    local head = FM.DISPLAY_NAME .. " needs one deep scan of the Auction House first."
    if FM.ahOpen then
        local refusal, kind
        if FM.DeepScanRefusal then refusal, kind = FM.DeepScanRefusal() end
        if kind == "queued" or kind == "running" then
            if short then return "Deep scan running: keep the Auction House open until it is saved." end
            return head .. " " .. refusal .. " Keep the Auction House open until it is saved."
        end
        if kind == "window" then
            -- the rescan starts it when the 15 minutes are over while the AH stays open (scan/DeepScan.lua)
            if short then
                return "No deep scan yet: the next one in " .. (nextIn or "a moment")
                    .. (rescan and ", it starts by itself then." or (button and ", then click \"FM: scan\"." or ", then type /fm scan."))
            end
            return head .. " " .. refusal .. (rescan and " It starts by itself then while the Auction House stays open."
                or " Then " .. click .. ".")
        end
        if refusal then
            if short then return "No deep scan yet: " .. refusal end
            return head .. " " .. refusal
        end
        if short then return "No deep scan yet: " .. click .. "." end
        return head .. " " .. click:sub(1, 1):upper() .. click:sub(2) .. ". " .. SCAN_TAKES
    end
    local text
    if nextIn then
        if short then return "No deep scan yet: the server allows the next one in " .. nextIn .. "." end
        text = head .. " The server allows the next one in " .. nextIn .. (auto
            and ", then it starts by itself when you open the Auction House."
            or (button and "; then click \"FM: scan\" at the Auction House or type /fm scan there."
                or "; then type /fm scan at the Auction House."))
    elseif auto then
        if short then return "No deep scan yet: it starts by itself when you open the Auction House." end
        text = head .. " It starts by itself when you open the Auction House"
            .. (rescan and " and again every 15 minutes while it stays open." or ".")
    else
        if short then return "No deep scan yet: at the Auction House, " .. click .. "." end
        text = head .. " At the Auction House, " .. click .. "."
    end
    text = text .. " " .. SCAN_TAKES
    local note = AHTabsNote()
    return note and (text .. " " .. note) or text
end
FM.TableFirstScanText = FirstScanText -- for the tests

-- Min. Craft profit or Min. Flip profit in the footer (FRV-559, Settings > Marketplace > Rows): "  ·  min. profit per
-- item 10%", "  ·  min. profit per item 10% or 25c, the lower"; "" while neither of its boxes is checked
local function MinProfitNote(prefix)
    local rule = FM.SettingRule(FM.GetSettings(), prefix)
    if not (rule.pct or rule.amount) or not FM.PicksProfitText then return "" end
    return "  ·  min. profit per item " .. FM.PicksProfitText(rule, nil, "short")
end

-- Learn's recipes of trainers you have not opened yet (FRV-534), per profession A to Z, among its rows: "72 Blacksmithing
-- recipes are taught by trainers you have not opened yet"; nil without one
local function LearnUnseenText(rows)
    local counts, names = {}, {}
    for _, row in ipairs(rows or {}) do
        local route, craft = row.route, row.craft
        if route and route.unvisited and route.kind == "trainer" and craft and craft.profName then
            if not counts[craft.profName] then names[#names + 1] = craft.profName end
            counts[craft.profName] = (counts[craft.profName] or 0) + 1
        end
    end
    if not names[1] then return nil end
    table.sort(names)
    local parts, total = {}, 0
    for i, name in ipairs(names) do
        parts[i] = counts[name] .. " " .. name
        total = total + counts[name]
    end
    local list = #parts == 1 and parts[1] or (table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts])
    return list .. (total == 1 and " recipe is taught by a trainer you have not opened yet"
        or " recipes are taught by trainers you have not opened yet")
end
FM.TableLearnUnseenText = LearnUnseenText -- for the tests

-- The line at the bottom (FRV-27: state only, never cut short): the rows shown, what is hidden (outliers, the tab's
-- filters), Farm's level and kills/h, and last the hint how tooltips show (FRV-155, FRV-186: "hold Shift over ... for
-- their tips", only with the setting on). What each tab is and how its numbers are worked out is its tab button's
-- tooltip (ui/table/Tabs.lua TabTip). Before the first snapshot: the first-scan text in short (FRV-415). tab: the tab
-- v shows (the marketplace's when nil) unless another is given (the tests)
local function FooterText(total, tab, v)
    v = v or view
    tab = tab or CurrentTab(v)
    local hint = TipsOnHover() and "" or ShiftHint(tab)
    local trade = FM.trade
    if trade and trade.empty then return FirstScanText(true) end
    local first, last, count = ShownRange(v, tab, total)
    local text = string_format("%d-%d of %d", first, last, count)
    if (v.outliers or 0) > 0 then
        text = text .. string_format("  ·  %d outliers hidden", v.outliers)
    end
    if tab.farm then
        -- your skinning, herbalism and mining (FRV-525, FRV-538: the nodes' and veins' gates), the Mob level range in
        -- use and elites (its filters, FRV-298), the kills per hour on mobs of your level (FRV-698): yours, or the default
        -- until you have killed for 30 minutes (the tab's tooltip says so); that the areas need Questie is the line above
        -- the list (FRV-701)
        local f = FM.farm or {}
        return GREY .. text .. string_format("  ·  your level %s%s, mobs %s%s  ·  %s kills/h at your level (%s)%s", tostring(f.level or "?"),
            ((f.skinSkill or 0) > 0 and (", skinning " .. f.skinSkill) or "")
                .. ((f.herbSkill or 0) > 0 and (", herbalism " .. f.herbSkill) or "")
                .. ((f.mineSkill or 0) > 0 and (", mining " .. f.mineSkill) or ""), f.lo and string_format("%d-%d", f.lo, f.hi) or "?",
            f.elites and " and elites" or "", f.kph and string_format("%.0f", f.kph) or "?", f.kphOwn and "yours" or "default",
            (f.elites and f.eliteKph) and string_format(", elites %.0f", f.eliteKph) or "") .. hint .. "|r"
    end
    if tab.gearView then
        -- "1-4 of 4  ·  3 gear items  ·  scored with Pawn's scale ..." (FRV-207)
        text = text .. (FM.GearViewFooter and FM.GearViewFooter(v.rowsCache) or "")
    elseif tab.watch then
        -- "5 watched  ·  2 met" (FRV-146, ui/Watch.lua), with the range first when not all rows show
        text = FM.WatchFooterText(first, last, count)
    elseif tab.crafts then
        -- Profitable unchecked (FRV-291): the losing crafts are listed too; checked, the minimum it keeps (FRV-559)
        if FM.TableFilters("latest").profitable == false then
            text = text .. "  ·  losing crafts too"
        else
            text = text .. MinProfitNote("tableMinCraft")
        end
    elseif tab.id == "flips" then
        -- the kinds its filters leave out (FRV-259, FRV-327); the minimum profit it keeps (FRV-559)
        text = text .. MinProfitNote("tableMinFlip")
        local f = FM.TableFilters("flips")
        if f.noFlip == true then
            text = text .. "  ·  AH flips hidden"
        elseif f.noDip == true then
            text = text .. "  ·  dip flips hidden"
        end
        if f.noVendor == true then text = text .. "  ·  vendor flips hidden" end
    elseif tab.learn then
        -- Profitable unchecked (FRV-290, the default): the losing recipes are listed too
        if not FM.TableFilters("learn").learnProfitable then text = text .. "  ·  losing ones too" end
        -- the recipes of trainers you have not opened yet among its rows (FRV-534)
        local unseen = LearnUnseenText(v.rowsCache)
        if unseen then text = text .. "  ·  " .. unseen end
    elseif tab.levelUp then
        -- "1-9 of 9 stretches  ·  chance with Working Overtime 3/5 (estimate)" (FRV-539, ui/LevelUp.lua)
        text = text .. (count == 1 and " stretch" or " stretches") .. (FM.LevelUpFooterNote and FM.LevelUpFooterNote() or "")
    elseif tab.sell then
        text = text .. (count == 1 and " item" or " items") -- "1-20 of 34 items" (FRV-50)
    elseif tab.buy then
        -- "1-20 of 34 items  ·  12 of 34 checked live" (FRV-97, ui/Buy.lua)
        -- a search of the AH (FRV-732): "120 items, more on scrolling", "All 342 items"
        text = FM.BuyFooterCount and FM.BuyFooterCount(count) or text .. (count == 1 and " item" or " items")
        text = text .. (FM.BuyFooterNote and FM.BuyFooterNote() or "")
    elseif tab.auctions then
        -- "1-20 of 34 auctions  ·  30 running (...), 4 undercut, ..." (FRV-136, ui/Auctions.lua)
        text = text .. (count == 1 and " auction" or " auctions") .. (FM.AuctionsFooterNote and FM.AuctionsFooterNote() or "")
    elseif tab.database then
        -- "1-22 of 7,674 items", how far the pass is while it runs (FRV-77, ui/Database.lua)
        text = text .. (count == 1 and " item" or " items") .. (FM.DatabaseFooterNote and FM.DatabaseFooterNote() or "")
    elseif tab.upgrades then
        -- "1-20 of 214 upgrades  ·  scored with Pawn's scale Hunter: Marksmanship" (FRV-203); "items" while Upgrade is
        -- unchecked: the gear that is no upgrade is listed too (FRV-244)
        local items = FM.UpgradesOnlyOn and not FM.UpgradesOnlyOn()
        text = text .. (items and (count == 1 and " item" or " items") or (count == 1 and " upgrade" or " upgrades"))
            .. (FM.UpgradesFooterNote and FM.UpgradesFooterNote() or "")
    end
    -- Skill up of Picks and Craft (FRV-291): "  ·  skill up Yellow and up"
    local skillUp = (tab.picks or tab.crafts) and FM.TableFilters(tab.id).skillUp or 0
    if skillUp > 0 and FM.SKILL_UP_NAMES then text = text .. "  ·  skill up " .. FM.SKILL_UP_NAMES[skillUp] .. (skillUp < 3 and " and up" or "") end
    -- the qualities Rarities hides on Picks, Craft, Flip and Learn (FRV-278, FRV-290): "  ·  Common hidden",
    -- before the hint
    return GREY .. text .. FM.TableRaritiesNote(tab.id) .. hint .. "|r"
end

-- A view's footer (FRV-793): one line that ends inside its frame, before Picks' "2 hidden" while that shows; a longer
-- one is cut, its whole text in its tooltip. It starts at v.footerX where the frame has something left of it
local function ShowFooter(v, text)
    local f = v.frame
    local hidden = f.hiddenPicks
    FM.FitText(f.footer, text, v.w - 16 - (v.footerX or 16) - (hidden and hidden:IsShown() and hidden.fitWidth or 0))
end
T.ShowFooter = ShowFooter

-- the footer of the tab shown, or of the tab with that id
function FM.TableFooterText(total, tabId)
    return FooterText(total, tabId and TAB_BY_ID[tabId] or nil)
end

-- Handed on to the files after this one
T.ColumnX, T.ListShift, T.FlipStaleText, T.ShownCount = ColumnX, ListShift, FlipStaleText, ShownCount
T.VisibleRows, T.LayoutColumns, T.StatusText, T.FooterText = VisibleRows, LayoutColumns, StatusText, FooterText
T.LayoutRow = LayoutRow
T.FirstScanText = FirstScanText
