local _, FM = ...

-- Where the headers, columns and rows sit, the title bar's status text and the footer line
local T = FM.TableUI

local ipairs = ipairs
local tostring = tostring
local math_min = math.min
local string_format = string.format

local ROW_H, ROWS, TOP, FLIP_STALE, GREY, YELLOW = T.ROW_H, T.ROWS, T.TOP, T.FLIP_STALE, T.GREY, T.YELLOW
local ORANGE, WHITE, view = T.ORANGE, T.WHITE, T.view
local Age = T.Age
local TAB_BY_ID = T.TAB_BY_ID
local TipsOnHover, CurrentTab, SortState, ProfFilter = T.TipsOnHover, T.CurrentTab, T.SortState, T.ProfFilter

local function ColumnX(columns, index)
    local x = 14
    for i = 1, index - 1 do x = x + columns[i].width end
    return x
end

-- Picks: its budget row (FRV-95) and its summary line take the header's place, the header and the list move down two
-- rows (Flip and Upgrades: their age line when the listings are old, view.stale: one row; Auctions: the bar of
-- Undercut scan and Cancel undercut, one row, FRV-51)
local function ListShift(tab)
    if tab.picks then return 2 * ROW_H end
    if tab.auctions then return ROW_H end
    return ((tab.id == "flips" or tab.upgrades) and view.stale) and ROW_H or 0
end

-- Flip: how old the prices are once that matters (nil while they are fresh): cheap listings go within minutes.
-- Upgrades: the same from an hour on, in its own words (ui/Upgrades.lua)
local function FlipStaleText(tab)
    if tab.upgrades then return FM.UpgradesStaleText and FM.UpgradesStaleText() or nil end
    if tab.id ~= "flips" then return nil end
    local r = FM.R()
    local last = r and r.last and r.last.t
    if not last then return nil end
    local age = FM.Now() - last
    if age < FLIP_STALE then return nil end
    -- FRV-135: Underpriced and Buy-out rows are old after 15 minutes, Dip rows after an hour (FM.FlipStale)
    return ORANGE .. "Prices are " .. Age(age) .. " old (from " .. date("%H:%M", last) .. "): "
        .. (age < FM.FLIP.STALE.dip and "Underpriced and Buy-out rows grey, their cheap listings are probably gone|r"
        or "every row grey, the cheap listings are probably gone|r")
end

-- Columns shown: Learn hides its last one (Profession) while a profession is chosen in the dropdown
local function ShownCount(tab)
    local n = #tab.columns
    if tab.profColumn and ProfFilter() then n = n - 1 end
    return n
end

-- A column's width; a "fill" column also takes the width of a hidden column after it
local function ShownWidth(tab, i)
    local width = tab.columns[i].width
    local hidden = #tab.columns - ShownCount(tab)
    if tab.columns[i].fill and hidden > 0 then
        for k = #tab.columns - hidden + 1, #tab.columns do width = width + tab.columns[k].width end
    end
    return width
end

-- the Sell tab's post bar takes the last two rows (FRV-50)
local function VisibleRows(tab)
    return ROWS - ListShift(tab) / ROW_H - (tab.sell and 2 or 0)
end

local function LayoutColumns()
    local tab = CurrentTab()
    local columns = tab.columns
    local levels = SortState(tab).list
    local shift = ListShift(tab)
    local shown = ShownCount(tab)
    local iconRoom = tab.inlineIcon and 0 or 22 -- room for the row icon left of the first column
    T.frame.headerLine:ClearAllPoints()
    T.frame.headerLine:SetPoint("TOPLEFT", T.frame, "TOPLEFT", 14, TOP + 1 - shift)
    T.frame.headerLine:SetPoint("TOPRIGHT", T.frame, "TOPRIGHT", -14, TOP + 1 - shift)
    for i, header in ipairs(T.frame.headers) do
        local col = i <= shown and columns[i] or nil
        if col then
            local width = ShownWidth(tab, i)
            local level, order
            for k, l in ipairs(levels) do
                if l.col == i then level, order = l, k end
            end
            local x = ColumnX(columns, i)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", T.frame, "TOPLEFT", x, TOP + 24 - shift)
            header:SetSize(width - 4, 22)
            header.text:ClearAllPoints()
            local align = col.align or "RIGHT"
            header.text:SetPoint(align, header, align, align == "LEFT" and 2 or -2, 0)
            header.text:SetJustifyH(align)
            local sorted = level ~= nil
            -- with more sort levels, each sorted header shows its place
            header.text:SetText((sorted and WHITE or YELLOW) .. col.title .. "|r"
                .. ((sorted and #levels > 1) and (GREY .. " " .. order .. "|r") or ""))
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
    for r, button in ipairs(T.frame.rows) do
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", T.frame, "TOPLEFT", 14, TOP - shift - (r - 1) * ROW_H)
        for i, cell in ipairs(button.cells) do
            local col = i <= shown and columns[i] or nil
            if col then
                local x = ColumnX(columns, i) - 14
                local width = ShownWidth(tab, i)
                cell:ClearAllPoints()
                local align = col.align or "RIGHT"
                cell:SetWidth(width - 6 - (i == 1 and iconRoom + 2 or 0))
                if align == "LEFT" then
                    cell:SetPoint("LEFT", button, "LEFT", x + 2 + (i == 1 and iconRoom or 0), 0)
                else
                    cell:SetPoint("RIGHT", button, "LEFT", x + width - 4, 0)
                end
                cell:SetJustifyH(align)
                cell:Show()
                -- the status icon (Picks, FRV-188) in the middle of its column, right of Expected's numbers
                if col.status then
                    button.status:ClearAllPoints()
                    button.status:SetPoint("CENTER", button, "LEFT", x + width / 2 - 1, 0)
                end
                -- the column's input (Picks' Amount, FRV-154) ends where its numbers do
                if col.edit then
                    button.amount:ClearAllPoints()
                    button.amount:SetPoint("RIGHT", button, "LEFT", x + width - 4, 0)
                end
            else
                cell:Hide()
            end
        end
    end
end

-- Title bar, right: how old the market data is (a deep scan or a Battle.net snapshot, whichever is newer)
local function StatusText()
    -- the Watchlist: when its prices were checked and from where (FRV-146, ui/Watch.lua)
    if CurrentTab().watch and FM.WatchStatusText then return FM.WatchStatusText() end
    local trade = FM.trade
    local r = FM.R()
    local last = r.last and r.last.t
    local parts = {}
    if last then
        parts[#parts + 1] = "Latest snapshot " .. Age(FM.Now() - last) .. " ago"
    else
        parts[#parts + 1] = "No snapshot yet"
    end
    -- Pawn scoring gear for the Upgrades tab (FRV-203) counts too
    if FM.TradeBusy and FM.TradeBusy() or (trade and trade.busy) or (FM.FarmBusy and FM.FarmBusy())
        or (FM.UpgradesBusy and FM.UpgradesBusy()) then
        parts[#parts + 1] = YELLOW .. "computing...|r"
    end
    return GREY .. table.concat(parts, "  ·  ") .. "|r"
end

-- What of a tab waits for Shift (FRV-186): the elements of the "shift" kind it shows (the search box on every tab,
-- Picks' budget row, Amount inputs and checkboxes, the Rarities dropdown of Picks, Craft, Flip and Learn (FRV-278,
-- FRV-290), the row filters of Craft, Learn and Flip (FRV-326), the place dropdowns of Flip and Picks)
local function ShiftHint(tab)
    -- Upgrades: the search box and the Level boxes, Rarities, Slots and Spec, Upgrade, BIS and Owned (FRV-203, FRV-244)
    -- Items' lists (FRV-328): the search box and the list's dropdown; Favorites and Ignored also the Marketplace / Gear
    -- dropdown (FRV-207), in both views
    if tab.favs then return "  ·  hold Shift over the search box and the dropdowns for their tips" end
    if tab.watch then return "  ·  hold Shift over the search box and the dropdown for their tips" end
    if tab.picks or tab.upgrades then return "  ·  hold Shift over inputs, dropdowns and checkboxes for their tips" end
    if tab.sell then return "  ·  hold Shift over inputs and the dropdown for their tips" end -- the post bar (FRV-50)
    -- Craft and Learn: the search box, Rarities (FRV-278; Learn's since 1.80, FRV-290) and their row filters (FRV-326)
    if tab.crafts then return "  ·  hold Shift over the search box, Rarities, Is profitable and Skill up for their tips" end
    if tab.learn then return "  ·  hold Shift over the search box, Rarities and Is profitable for their tips" end
    -- Flip: the search box, Rarities, its three checkboxes (FRV-326), Continent and Zone (FRV-327)
    if tab.id == "flips" then return "  ·  hold Shift over inputs, dropdowns and checkboxes for their tips" end
    if tab.database then return "  ·  hold Shift over inputs and dropdowns for their tips" end
    return "  ·  hold Shift over the search box for its tip"
end

-- The line at the bottom: what is shown, a tab's own note, and last the hint how tooltips show (FRV-155, FRV-186:
-- "hold Shift over ... for their tips", always the end of the line; Picks says "hover for why" before it, and only that
-- with the setting off). short: the shorter form of a tab's note, for a line that would not fit the window (Render
-- measures it); the hint stays whole. tab: the tab shown unless another is given (the tests)
local function FooterText(total, short, tab)
    tab = tab or CurrentTab()
    local hover = TipsOnHover()
    local hint = hover and "" or ShiftHint(tab)
    local trade = FM.trade
    local first = total > 0 and view.offset + 1 or 0
    local last = math_min(total, view.offset + VisibleRows(tab))
    local text = string_format("%d-%d of %d", first, last, total)
    if tab.picks then
        -- count picks, not lines (section and step lines)
        local firstPos, lastPos, count = nil, nil, 0
        local visible = VisibleRows(tab)
        for i, row in ipairs(T.rowsCache or {}) do
            if row.listPos and not row.stepsOf then
                count = count + 1
                if i > view.offset and i <= view.offset + visible then
                    firstPos = firstPos or row.listPos
                    lastPos = row.listPos
                end
            end
        end
        text = string_format("%d-%d of %d", firstPos or 0, lastPos or 0, count)
    end
    if trade and trade.empty then
        return "No deep scan yet: open the Auction House and click \"FM: scan\"."
    end
    if (view.outliers or 0) > 0 then
        text = text .. string_format("  ·  %d outliers hidden", view.outliers)
    end
    if tab.farm then
        -- the Mob level range in use and elites (its filters, FRV-298), the kills per hour
        local f = FM.farm or {}
        return GREY .. text .. string_format("  ·  your level %s%s, mobs %s%s  ·  %s kills/h%s%s", tostring(f.level or "?"),
            (f.skinSkill or 0) > 0 and (", skinning " .. f.skinSkill) or "", f.lo and string_format("%d-%d", f.lo, f.hi) or "?",
            f.elites and " and elites" or "", f.kph and string_format("%.0f", f.kph) or "?",
            short and "" or (" (" .. (f.kphOwn and "yours" or "default until 30 min of your farming") .. ")"),
            (f.elites and f.eliteKph) and string_format(", elites %.0f", f.eliteKph) or "") .. hint .. "|r"
    end
    if tab.picks then
        -- the shorter form drops the note on the columns, never the hints
        if not short then text = text .. "  ·  # = a day's profit, Expected = one listing of all of it" end
        hint = "  ·  hover for why" .. hint
    elseif tab.gearView then
        -- "1-4 of 4  ·  3 gear items  ·  scored with Pawn's scale ..." (FRV-207)
        text = text .. (FM.GearViewFooter and FM.GearViewFooter(T.rowsCache, short) or "")
    elseif tab.ignored then
        text = text .. (short and "  ·  right-click a row > Stop ignoring / Show this pick again brings it back"
            or "  ·  hidden from the other tabs and the picks; right-click a row > Stop ignoring this item (a hidden flip pick: Show this pick again) brings it back")
    elseif tab.watch then
        -- "5 watched  ·  2 met  ·  right-click any row on any tab > Watch item price..." (FRV-146, ui/Watch.lua)
        text = FM.WatchFooterText(first, last, total, short)
    elseif tab.favs then
        text = text .. (short and "  ·  right-click any row > Favorize this item adds it here"
            or "  ·  right-click any row > Favorize this item adds it here; best use = highest PPG of its tabs")
    elseif tab.crafts then
        -- Is profitable unchecked (FRV-291): the losing crafts are listed too
        if FM.TableFilters("latest").profitable == false then text = text .. "  ·  losing crafts too" end
        text = text .. (short and "  ·  5% AH cut, max mat buy keeps 10% profit"
            or string_format("  ·  materials for %d crafts, 5%% AH cut, max mat buy keeps 10%% profit, PPH = profit per craft / (cast time + 0.5s)", FM.TRADE.BATCH))
    elseif tab.id == "flips" then
        -- the kinds its filters leave (FRV-259, FRV-327): the AH flips (Underpriced, Buy-out, the Dip unless Exclude dip
        -- flips) and the Vendor flips with the place filter (FRV-99, "in Darnassus") and the Vendor tab's rule until 1.88
        local f = FM.TableFilters("flips")
        if f.noFlip == true then
            text = text .. "  ·  AH flips hidden"
        elseif f.noDip == true then
            text = text .. (short and "  ·  dip flips hidden"
                or "  ·  Underpriced, Buy-out: bought and relisted now under what stays; flips that wait for the price hidden (Exclude dip flips)")
        elseif not short then
            text = text .. "  ·  Underpriced, Buy-out: bought and relisted now under what stays; Dip: bought in a dip, listed once the price is back"
        end
        if f.noVendor == true then
            text = text .. "  ·  vendor flips hidden"
        else
            local where = FM.PlaceText(FM.PlaceResolve(FM.PlaceOf("flips")))
            text = text .. (short and (where and ("  ·  vendors " .. where) or "")
                or ("  ·  Vendor flips" .. (where and (" " .. where) or "") .. ": only items that circulated in the last 3 days, sold at most at the usual price"))
        end
    elseif tab.learn then
        -- Is profitable (FRV-290): checked, only the recipes whose craft earns
        text = text .. (FM.TableFilters("learn").learnProfitable and "  ·  every recipe you can still learn whose craft earns"
            or "  ·  every recipe you can still learn, losing ones too") .. "  ·  7 days = usual prices"
    elseif tab.sell then
        -- "1-20 of 34 items  ·  your bags; ..." (FRV-50)
        text = text .. (total == 1 and " item" or " items") .. (FM.SellFooterNote and FM.SellFooterNote(short) or "")
    elseif tab.auctions then
        -- "1-20 of 34 auctions  ·  30 running (...), 4 undercut, ..." (FRV-136, ui/Auctions.lua)
        text = text .. (total == 1 and " auction" or " auctions") .. (FM.AuctionsFooterNote and FM.AuctionsFooterNote(short) or "")
    elseif tab.database then
        -- "1-22 of 7,674 items  ·  every item with prices  ·  Ctrl+Alt+click ..." (FRV-77, ui/Database.lua)
        text = text .. (total == 1 and " item" or " items") .. (FM.DatabaseFooterNote and FM.DatabaseFooterNote(short) or "")
    elseif tab.upgrades then
        -- "1-20 of 214 upgrades  ·  scored with Pawn's scale Hunter: Marksmanship" (FRV-203); "items" while Upgrade is
        -- unchecked: the gear that is no upgrade is listed too (FRV-244)
        local items = FM.UpgradesOnlyOn and not FM.UpgradesOnlyOn()
        text = text .. (items and (total == 1 and " item" or " items") or (total == 1 and " upgrade" or " upgrades"))
            .. (FM.UpgradesFooterNote and FM.UpgradesFooterNote(short) or "")
    end
    -- Skill up of Picks and Craft (FRV-291): "  ·  skill up Yellow and up"
    local skillUp = (tab.picks or tab.crafts) and FM.TableFilters(tab.id).skillUp or 0
    if skillUp > 0 and FM.SKILL_UP_NAMES then text = text .. "  ·  skill up " .. FM.SKILL_UP_NAMES[skillUp] .. (skillUp < 3 and " and up" or "") end
    -- the qualities Rarities hides on Picks, Craft, Flip and Learn (FRV-278, FRV-290): "  ·  Common hidden",
    -- before the hint
    return GREY .. text .. FM.TableRaritiesNote(tab.id) .. hint .. "|r"
end
-- the footer of the tab shown, or of the tab with that id
function FM.TableFooterText(total, short, tabId)
    return FooterText(total, short, tabId and TAB_BY_ID[tabId] or nil)
end

-- Handed on to the files after this one
T.ColumnX, T.ListShift, T.FlipStaleText, T.ShownCount = ColumnX, ListShift, FlipStaleText, ShownCount
T.VisibleRows, T.LayoutColumns, T.StatusText, T.FooterText = VisibleRows, LayoutColumns, StatusText, FooterText
