local _, FM = ...

-- The market table (/fm, the key U, the "FM: table" button at the AH, or the settings panel).
-- Blizzard's tabs at the window's bottom edge (FRV-25), in four colored groups with a wider gap between them (FRV-329):
-- Market (Picks, Craft, Flip with its Vendor flips, FRV-327) | Auction House (Sell, ui/Sell.lua, FRV-50; Auctions,
-- ui/Auctions.lua, FRV-136; shown only while the AH is open) | Character (Learn, Farm, Upgrades; Upgrades' columns,
-- filters and texts in ui/Upgrades.lua) | Overview (Profit, a graph of your Realized result, ui/Performance.lua; Items, every
-- item with prices, FRV-77: ui/Database.lua, trade/Database.lua, whose dropdown shows the Watchlist (ui/Watch.lua),
-- Favorites or Ignored instead, FRV-328). Settings > Tabs hides any tab (FRV-330).
-- Split by responsibility into ui/table/*.lua (FRV-338; one ui/Table.lua until 1.96.3), loaded in the .toc's order:
-- Base (this file: constants, colors, shared state, formatting), Columns, Tabs, Rows, Tooltips, Actions, FilterRow,
-- Layout, PicksRow, List (the rows: Blizzard's scroll list, FRV-27), Busy (the loader over a table that computes,
-- FRV-406), Render, Frame. The files share their top-level locals as fields of FM.TableUI (T): each file
-- takes what it needs from the files before it at its top and hands on what the files after it use at its end;
-- What exists once per list is a view (NewView below, FRV-805): its frame, the tab it shows, the rows, their place, the
-- list and its size. The marketplace window is one (T.view); T.CreateView (ui/table/Frame.lua) makes another one on another
-- parent frame, so two lists can show at once. No function reads a "current" view: one that only the table calls takes
-- it first, one other files call takes it last and means the marketplace's without it, a row's button knows its own
-- (T.ViewOf).
-- Numbers come from trade/Calc.lua and refresh by themselves after every deep scan.
-- Row tooltip = how a number was worked out. Click (at the AH) = its shopping list on the FM Buy tab of the Auction House
-- window (FRV-503, FRV-806; that tab hidden: searched in Blizzard's own list or by Auctionator, FRV-738, FRV-807;
-- only what you would buy at the AH: a craft's AH materials, a pick's AH purchases, a flip's item); the
-- other clicks are core/Clicks.lua's actions (FRV-709: Shift+Click snipes or links it in chat, Ctrl+Alt+Click makes the
-- tooltip a sticky window, ui/StickyTooltip.lua, ...); right-click = menu in groups (ui/table/Actions.lua, FRV-383): Add item to Picks... and Snipe
-- materials... (ui/AddPick.lua; on Picks Add plan to sniper), Watch item price... (FRV-145, ui/Watch.lua), Add to Favorites,
-- Ignore, Track <NPC> (TomTom arrow to its vendor or teacher, only where there is one), Show price history
-- (ui/PriceGraph.lua: the item's price over time and your posts, sales and purchases of it, FRV-52). Column headers sort. The hints at the bottom of a row tooltip say so, one per line.

FM.TableUI = {} -- the files of the window share their top-level locals here (ui/table/*.lua)
local T = FM.TableUI

local type = type
local tonumber = tonumber
local math_floor = math.floor
local math_abs = math.abs
local string_format = string.format

local FRAME_NAME = "ForeverMarketTable"
-- 22 rows since FRV-25: the band of the tab buttons under the title bar went to two more rows (the same window height)
local W, ROW_H, ROWS = 960, 22, 22
local TOP = -90 -- first row
-- search box, checkboxes and filter buttons; the "Filter by name" label above the box is gone (FRV-26), the row and
-- everything under it moved up by its height (14 px), and by the tab buttons' band (44 px) when they went to the
-- bottom edge (FRV-25)
local FILTER_Y = -30
local LINE_Y = TOP + 24 - ROW_H / 2 -- the line above the header: Picks' budget row (FRV-95), Flip's age line
local SUMMARY_Y = LINE_Y - ROW_H -- Picks: the plan's summary, under its budget row
local MAX_COLUMNS = 12 -- per tab, in W - 28 = 932 px (Picks 12 since FRV-622, Items 10 since FRV-486 (12 from FRV-77), the others up to 8)
local H = -TOP + ROWS * ROW_H + 44
local FLIP_STALE = 15 * 60 -- Flip: from this age of the latest snapshot on a line above the rows warns (FM.FLIP.STALE)

local GREY = "|cFF9D9D9D"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
local YELLOW = "|cFFFFD100"
local BLUE = "|cFF66CCFF"
local ORANGE = "|cFFFF9933"
local LEVEL_ICON = "|A:bags-greenarrow:14:14|a" -- Learn: a recipe the picks would take once you have the skill
local LEVEL_MARK = " " .. LEVEL_ICON
local INFO_COLOR = CreateColor and CreateColor(0.4, 0.75, 1) -- the light blue of the right-click hint
local WHITE = "|cFFFFFFFF"

-- A view (FRV-805), what the table keeps once per list:
--   frame      what it is drawn on; the marketplace's window: CreateTable (ui/table/Frame.lua) makes it when it first opens
--   tab        the id of the tab it shows (CurrentTab in ui/table/Rows.lua: that tab, or its list)
--   search     the search box's text per tab (FRV-26: a search typed on Craft no longer filters Farm)
--   scroll     each tab's place in its list (FRV-27, ui/table/List.lua)
--   rowsCache  the filtered and sorted rows of its tab, nil: made again by the next draw
--   list       the scroll list with its bar and what it holds (ui/table/List.lua)
--   w, rows    its width and its number of rows; top, lineY, summaryY: its first row, the line above the header and the one
--              above that, from the frame's top
--   listW      the width of its list, false: as wide as the view; nil: as its tab has it in the marketplace (T.ListWidth)
--   footerX    where its footer starts (nil: 16)
-- and what its draws remember: found, stale, waits, dropped, outliers, cols, iconRoom, layoutGen, filtersOpen, firstScanDue
local function NewView(tab, geo)
    local top = geo.top or TOP
    local lineY = geo.lineY or (top + 24 - ROW_H / 2)
    return { tab = tab, search = {}, scroll = {}, list = { elements = {} }, w = geo.w or W, rows = geo.rows or ROWS, top = top,
        lineY = lineY, summaryY = geo.summaryY or (lineY - ROW_H), listW = geo.listW, footerX = geo.footerX }
end
local view = NewView("picks", {}) -- the marketplace's
T.views = { view } -- every view made

-- The view a row's button belongs to (List.lua sets it when the button is made)
function T.ViewOf(button)
    return button.tableView or view
end

---------------------------------------------------------------- formatting

-- 12345 -> "1g 23s" (no copper from 1g up), "2s 05c", "45c"; colored coin letters; digits: a color for the numbers
-- (a loss in red, FRV-291: the coin letters reset any color around them)
local function Money(copper, color, digits)
    if type(copper) ~= "number" then return GREY .. "-|r" end
    copper = math_floor(copper + 0.5)
    local negative = copper < 0
    copper = math_abs(copper)
    local g, s, c = math_floor(copper / 10000), math_floor((copper % 10000) / 100), copper % 100
    local G, S, C = "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r"
    local open, close = digits or "", digits and "|r" or ""
    local text
    if g > 0 then
        text = string_format("%s%d%s%s %s%02d%s%s", open, g, close, G, open, s, close, S)
    elseif s > 0 then
        text = string_format("%s%d%s%s %s%02d%s%s", open, s, close, S, open, c, close, C)
    else
        text = string_format("%s%d%s%s", open, c, close, C)
    end
    if negative then text = RED .. "-|r" .. text end
    return (color or "") .. text .. (color and "|r" or "")
end
FM.MoneyShort = Money

-- Profit per 1g: green when it pays, red when it loses (the whole number since 1.80, FRV-291: Craft can list losing
-- crafts)
local function P1g(value, approx)
    if type(value) ~= "number" then return GREY .. "-|r" end
    if math_abs(value) < 0.5 then value = 0 end -- rounds to 0c: no sign
    local text = Money(value)
    if value < 0 then
        text = RED .. "-|r" .. Money(-value, nil, RED)
    elseif value > 0 then
        text = GREEN .. "+|r" .. text
    end
    return text .. (approx and (GREY .. "*|r") or "") -- * = some material prices are estimates
end
FM.P1gText = P1g -- for the tests

local function Count(n)
    if type(n) ~= "number" then return GREY .. "-|r" end
    if n > 0 and n < 1 then return "<1" end
    return FM.FormatCount(math_floor(n + 0.5))
end

-- the columns' tooltips that are a word of the help page start with its sentence (core/Guide.lua, FM.GUIDE.words, FRV-449)
local PPG_TIP = FM.GuideWordTip("ppg")
local PPH_TIP = FM.GuideWordTip("pph", "Picks weighs your gold against your time by its Picks formula (the dropdown on the Picks tab): Maximize PPG does not count time, Optimized profit and Maximize PPH do.")
local MIN_TIP = FM.GuideWordTip("minPrice")
local ON_AH_TIP = FM.GuideWordTip("onAH")
-- Picks: the row tooltip's "you list" (Room on the AH) also counts your posts since the snapshot (FRV-67)
local PICK_ON_AH_TIP = ON_AH_TIP .. " The row tooltip's \"you list\" (Room on the AH) also counts your posts since the snapshot, so the two can differ."
local C8_TIP = FM.GuideWordTip("c8", "From the measured circulation rate, so it says whether an 8h listing sells. Grey = from the 3 day window.")
local C24_TIP = FM.GuideWordTip("c24", "Grey = from the 3 day window.")
local LIST_TIP = FM.GuideWordTip("listAt", "The row tooltip says how it was worked out.")

-- Units circulating over `hours`, from the measured ~12h rate (sold12): "?" without enough coverage,
-- grey when the rate had to come from the 3 day window
local function Sold(n, wide, hours)
    if type(n) ~= "number" then return GREY .. "?|r" end
    local v = n * hours / 12
    local text = (v > 0 and v < 1) and "<1" or FM.FormatCount(math_floor(v + 0.5))
    return wide and (GREY .. text .. "|r") or text
end

local function ItemID(key)
    return tonumber(key)
end

local function Icon(key)
    local id = ItemID(key)
    if not id then return nil end
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, value = pcall(C_Item.GetItemIconByID, id)
        if ok then icon = value end
    end
    if not icon and GetItemIcon then
        local ok, value = pcall(GetItemIcon, id)
        if ok then icon = value end
    end
    return icon
end
FM.TableItemIcon = Icon -- the material lines of the row tooltips (ui/RowTips.lua)

local function IconText(key)
    local icon = Icon(key)
    return icon and ("|T" .. icon .. ":16:16|t ") or ""
end

-- The color of an item's name: its quality from the client, else the one saved when it was last known (FRV-275,
-- core/Store.lua FM.ItemQuality), else white until the client has loaded it (the rows are drawn again then)
local function QualityColor(key)
    local quality = type(key) == "string" and FM.ItemQuality and FM.ItemQuality(key)
    if type(quality) ~= "number" then return WHITE end
    if C_Item and C_Item.GetItemQualityColor then
        local ok2, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok2 and type(hex) == "string" then return "|c" .. hex end
    end
    local colors = _G.ITEM_QUALITY_COLORS
    local c = type(colors) == "table" and colors[quality]
    if type(c) == "table" and type(c.hex) == "string" then return c.hex end
    return WHITE
end

local function ItemLink(key)
    local id = ItemID(key)
    if not id then return nil end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return nil end
    local ok, _, link = pcall(getInfo, id)
    if ok and type(link) == "string" then return link end
    return nil
end

local function Name(key)
    return FM.GetName(key)
end

-- The item's icon and its name in its quality color (the price graph's title)
function FM.ItemTitle(key)
    return IconText(key) .. QualityColor(key) .. Name(key) .. "|r"
end

-- Units in your bags and bank (not what you wear), and how many of them can go to the AH
function FM.OwnedCount(key)
    if not FM.Owned then return nil end
    local all, sellable = FM.Owned(key)
    return all, sellable
end

-- The width of a tab's list where a listings panel takes the right of the window: Buy (FRV-97) and Sell (FRV-734); nil:
-- the list fills it
function T.ListWidth(tab, v)
    local own = (v or view).listW
    if own ~= nil then return own or nil end
    return tab.buy and FM.BUY_LIST_W or tab.sell and FM.SELL_LIST_W or nil
end

-- Handed on to the files after this one
T.FRAME_NAME, T.W, T.ROW_H, T.ROWS, T.TOP, T.FILTER_Y, T.LINE_Y = FRAME_NAME, W, ROW_H, ROWS, TOP, FILTER_Y, LINE_Y
T.SUMMARY_Y, T.MAX_COLUMNS, T.H, T.FLIP_STALE, T.GREY, T.GREEN = SUMMARY_Y, MAX_COLUMNS, H, FLIP_STALE, GREY, GREEN
T.RED, T.YELLOW, T.BLUE, T.ORANGE, T.LEVEL_ICON, T.LEVEL_MARK = RED, YELLOW, BLUE, ORANGE, LEVEL_ICON, LEVEL_MARK
T.INFO_COLOR, T.WHITE, T.view, T.Money, T.P1g, T.Count, T.PPG_TIP = INFO_COLOR, WHITE, view, Money, P1g, Count, PPG_TIP
T.PPH_TIP, T.MIN_TIP, T.ON_AH_TIP, T.PICK_ON_AH_TIP, T.C8_TIP = PPH_TIP, MIN_TIP, ON_AH_TIP, PICK_ON_AH_TIP, C8_TIP
T.C24_TIP, T.LIST_TIP, T.Sold, T.Icon, T.IconText = C24_TIP, LIST_TIP, Sold, Icon, IconText
T.QualityColor, T.ItemLink, T.Name, T.NewView = QualityColor, ItemLink, Name, NewView
