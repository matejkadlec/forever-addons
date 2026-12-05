local _, FM = ...

-- The market table (/fm, the key U, the "FM: table" button at the AH, or the settings panel).
-- Blizzard's tabs at the window's bottom edge (FRV-25), in four colored groups with a wider gap between them (FRV-329):
-- Market (Picks, Craft, Flip with its Vendor flips, FRV-327) | Auction House (Sell, ui/Sell.lua, FRV-50; Auctions,
-- ui/Auctions.lua, FRV-136; shown only while the AH is open) | Character (Learn, Farm, Upgrades; Upgrades' columns,
-- filters and texts in ui/Upgrades.lua) | Overview (Profit, a graph of your AH result, ui/Performance.lua; Items, every
-- item with prices, FRV-77: ui/Database.lua, trade/Database.lua, whose dropdown shows the Watchlist (ui/Watch.lua),
-- Favorites or Ignored instead, FRV-328). Settings > Tabs hides any tab (FRV-330).
-- This file's main chunk is at Lua 5.1's 200 locals, so it gets no new top-level local (FRV-203).
-- Numbers come from trade/Calc.lua and refresh by themselves after every deep scan.
-- Row tooltip = how a number was worked out. Click = search its shopping list at the AH, in Auctionator's Shopping
-- tab when Auctionator is loaded, else in Blizzard's Buy list (only what you would buy there: a craft's AH
-- materials, a pick's AH purchases, a flip's item), Shift+click =
-- link it in chat (or snipe at the AH: a pick all its AH purchases), Alt+click = the tooltip as a sticky window
-- (ui/StickyTooltip.lua), right-click = menu: Favorize, Ignore, Snipe (where Shift+click snipes, also away from the
-- AH), Watch item price... (FRV-145, ui/Watch.lua), Track <NPC> (TomTom arrow to its vendor or teacher, only where there is one), Show history
-- (ui/PriceGraph.lua: the item's price over time and your posts, sales and purchases of it, FRV-52). Column headers sort. The hints at the bottom of a row tooltip say so, one per line.

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local string_format = string.format
local string_lower = string.lower
local string_find = string.find
local table_sort = table.sort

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
local MAX_COLUMNS = 12 -- per tab, in W - 28 = 932 px (Database has 12 since FRV-77, Picks 11 since FRV-188, the others up to 8)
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

local frame
-- search = the search box's text per tab (FRV-26: a search typed on Craft no longer filters Farm)
local view = { tab = "picks", offset = 0, search = {} }
local rowsCache = nil -- filtered and sorted rows of the current tab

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

local PPG_TIP = "PPG: profit per 1g invested (materials, or what you buy to resell)."
local PPH_TIP = "PPH: profit per hour of crafting = profit per craft / craft time (cast time + 0.5s between crafts). Gold is the limited input, crafting time isn't."
local MIN_TIP = "Min. price: the lowest price per unit that still pays, after the 5% AH cut and one lost deposit for a stack (8h when 100+ circulate in 24h, else 24h)."
local ON_AH_TIP = "On AH: units listed in the latest snapshot or deep scan (yours in brackets)."
-- Picks: the row tooltip's "you list" (Room on the AH) also counts your posts since the snapshot (FRV-67)
local PICK_ON_AH_TIP = ON_AH_TIP .. " The row tooltip's \"you list\" (Room on the AH) also counts your posts since the snapshot, so the two can differ."
local C8_TIP = "C/8h: units that leave the AH in about 8 hours, bought or taken down (Forever hides sellers). From the measured circulation rate, so it says whether an 8h listing sells. Grey = from the 3 day window."
local C24_TIP = "C/24h: the same over about 24 hours, so it says whether a 24h listing sells. Grey = from the 3 day window."
local LIST_TIP = "List at: the price per unit to list at now. The row tooltip says how it was worked out."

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

---------------------------------------------------------------- columns

-- Favorite, price watch (an eye, FRV-145) and ignored marks behind a name; the Ignored list's row of a flip pick you hid
-- "(hidden)" (FRV-218)
local function Marks(row)
    local text = ""
    if FM.IsFavorite(row.key) then text = text .. " |A:auctionhouse-icon-favorite:13:13|a" end
    if FM.WatchMark then text = text .. FM.WatchMark(row.key) end
    if FM.IsExcluded and FM.IsExcluded(row.key) then
        text = text .. GREY .. " (ignored)|r"
    elseif row.hiddenFlip then
        text = text .. GREY .. " (hidden)|r"
    end
    return text
end
FM.TableNameMarks = Marks -- for the tests

-- What learning a recipe costs (row.learnCost, the cheapest route); a recipe sold only as a pattern that is not on
-- the AH now: its last seen price, true as the second value (shown grey, as the tooltip's LearnLines does)
local function LearnCost(row)
    if row.learnCost then return row.learnCost, false end
    local route = row.route
    if route and route.kind == "ah" then
        local f = FM.LatestRecord(route.key)
        local price = f and FM.Dec(f[2])
        if type(price) == "number" then return price, true end
    end
    return nil, false
end

-- A learn cost for a cell: grey when it is a last seen price
local function LearnCostText(row)
    local cost, seen = LearnCost(row)
    if not cost then return nil end
    return Money(cost, seen and GREY or nil)
end

-- The Leatherworking specialization a recipe needs while you have none (FRV-110), of a recipe row or a favorite's
-- best use: nil else
local function SpecNeed(row)
    local craft = row.craft or (row.src and row.src.craft)
    return craft and craft.specNeed or nil
end

-- " Tribal" in grey after the name of such a recipe, so it shows without hovering
local function SpecMark(row)
    local spec = SpecNeed(row)
    return spec and (" " .. GREY .. spec .. "|r") or ""
end

-- A recipe still to learn (Craft): grey name, a blue "learn" and what learning it costs
local function NameCell(row)
    local text = QualityColor(row.key) .. Name(row.key) .. "|r"
    if row.learned == false then
        local cost = LearnCostText(row)
        text = GREY .. Name(row.key) .. "|r " .. BLUE .. "learn|r" .. (cost and (" " .. cost) or "")
    end
    return text .. SpecMark(row) .. Marks(row)
end
FM.TableNameCell = NameCell -- the Watchlist's Item column (ui/Watch.lua; no local: the main chunk's 200)

-- The recipes the picks would take once you have the skill (FM.trade.pickLevels, up to 3)
local function LevelFor(key)
    for _, p in ipairs(FM.trade and FM.trade.pickLevels or {}) do
        if p.key == key then return p end
    end
    return nil
end

-- Learn: every row is a recipe to learn, so its quality color and no "learn"; a green arrow on the ones worth leveling for
local function LearnNameCell(row)
    return QualityColor(row.key) .. Name(row.key) .. "|r" .. (LevelFor(row.key) and LEVEL_MARK or "") .. SpecMark(row) .. Marks(row)
end

local function MaxMatCell(row)
    if not row.maxMat then
        if row.craft and row.cost and not row.mainKey then return GREY .. "vendor|r" end
        return GREY .. "-|r"
    end
    if row.maxMat <= 0 then return IconText(row.mainKey) .. RED .. "none|r" end
    return IconText(row.mainKey) .. Money(row.maxMat)
end

local function OnAH(row)
    local text = Count(row.qty)
    if (row.own or 0) > 0 then text = text .. GREY .. " (" .. FM.FormatCount(row.own) .. ")|r" end
    return text
end
FM.TableOnAH = OnAH -- the Watchlist's On AH column (ui/Watch.lua)

-- Crafting time for 1g of materials (cast time + a short gap per craft, and crafting the materials it crafts)
local function TimePer1g(r)
    local seconds = FM.CraftRowSeconds(r)
    if not (seconds and r.cost and r.cost > 0) then return nil end
    return 10000 / r.cost * seconds
end

-- Profit of an hour of crafting = profit per 1g / time per 1g (1g per 1g in 30 min = 2g/h, 50s per 1g in
-- 10 min = 3g/h): gold is the limited input, time isn't, so this ranks crafts. A material it crafts adds its
-- crafting time, a bought one none (FRV-69)
local function ProfitPerHour(r)
    local seconds = FM.CraftRowSeconds(r)
    if not (seconds and seconds > 0 and r.profit) then return nil end
    return r.profit / seconds * 3600
end

local function Duration(seconds)
    if not seconds then return GREY .. "?|r" end
    if seconds < 60 then return string_format("%.0fs", seconds) end
    if seconds < 3600 then return string_format("%dm %02ds", math_floor(seconds / 60), math_floor(seconds % 60)) end
    return string_format("%dh %02dm", math_floor(seconds / 3600), math_floor(seconds % 3600 / 60))
end

-- "5m", "1h", "1h 25m"
local function Age(seconds)
    local minutes = math_floor(math_max(0, seconds) / 60)
    if minutes < 60 then return minutes .. "m" end
    local hours, rest = math_floor(minutes / 60), minutes % 60
    if rest == 0 then return hours .. "h" end
    return string_format("%dh %dm", hours, rest)
end

-- An NPC's place without its coordinates (the tooltip has them): "Drac Roughcut, Loch Modan"
local function NoCoords(where)
    return ((where or "?"):gsub("%s*%([%d%.]+, [%d%.]+%)$", ""))
end

local CRAFT_COLUMNS = {
    { title = "Item", width = 326, align = "LEFT", text = NameCell, sort = function(r) return Name(r.key) end },
    { title = "PPH", tip = PPH_TIP, width = 100, text = function(r)
        local v = ProfitPerHour(r)
        return v and P1g(v, r.approx or (r.avg and r.avg.est > 0)) or (GREY .. "?|r")
    end, sort = ProfitPerHour },
    { title = "PPG", tip = PPG_TIP, width = 96, text = function(r) return P1g(r.p1g, r.approx or (r.avg and r.avg.est > 0)) end,
        sort = function(r) return r.p1g end },
    -- a recipe still to learn shows its cost in the name cell (NameCell); sorting by it is on the Learn tab
    { title = "Max mat buy", tip = "Max mat buy: the highest price for the main AH material that still leaves 10% profit (its icon shows which material).", width = 120, text = MaxMatCell, sort = function(r) return r.maxMat end },
    { title = "Min. price", tip = MIN_TIP, width = 96, text = function(r) return Money(r.minSell) end, sort = function(r) return r.minSell end },
    { title = "On AH", tip = ON_AH_TIP, width = 84, text = OnAH, sort = function(r) return r.qty end },
    { title = "C/8h", tip = C8_TIP, width = 55, text = function(r) return Sold(r.sold12, r.soldWide, 8) end, sort = function(r) return r.sold12 end },
    { title = "C/24h", tip = C24_TIP, width = 55, text = function(r) return Sold(r.sold12, r.soldWide, 24) end, sort = function(r) return r.sold12 end }
}

-- Flip (FRV-135, FRV-279): one row per flip the rule finds (FM.FlipRule), the action in plain words. A row whose prices
-- are old for its strategy (FM.FlipStale: 15 minutes Underpriced and Buy-out, an hour a Dip) is grey with "prices from
-- 18:52" (Render). Since 1.89 (FRV-327) the Vendor tab's rows are Flip rows too, "Vendor flip" (FM.VendorFlipRow): bought
-- at a vendor ("5 at 27c"), listed now; the vendor stays in the row tooltip (no Vendor column)
local FLIP_COLUMNS = {
    { title = "Item", width = 214, align = "LEFT", text = function(r)
        local stale, _, at = FM.FlipStale(r)
        return NameCell(r) .. (stale and at and (GREY .. "  prices from " .. date("%H:%M", at) .. "|r") or "")
    end, sort = function(r) return Name(r.key) end },
    { title = "Strategy", tip = "Strategy: Underpriced = cheap listings under the price that stays, bought and listed again now; Buy-out = the whole market is under its usual price and every unit under your list price fits two listings: buy them all, list now; Dip = the whole market is under its usual price: buy one listing's worth now, list once the price is back. The three the backtests kept (FRV-137, FRV-274). Vendor flip = an item a vendor sells, bought from the vendor and listed now (the vendor is in the row's tooltip).",
        width = 86, align = "LEFT", text = function(r) return r.strategy or "?" end, sort = function(r) return r.strategy or "" end },
    { title = "Buy", tip = "Buy: the units to buy and the price to buy up to (every listing of others up to it); a Vendor flip, the units to buy from the vendor at its price (never more than a limited stock).", width = 150,
        text = function(r)
            return Count(r.units) .. GREY .. (r.kind == "vendor" and " at|r " or " up to|r ") .. Money(r.top)
        end, sort = function(r) return r.cost end },
    { title = "List at", tip = "List at: the price to list them at, now for 8h (Underpriced and Buy-out: just under the cheapest listing that stays; a Vendor flip: its usual list price) or once the price is back (Dip, the hours estimated from the units of others under it).",
        width = 144, text = function(r)
            return Money(r.sell) .. GREY .. (r.kind == "dip" and string_format("  wait ~%dh", r.hours or 0) or "  now, 8h") .. "|r"
        end, sort = function(r) return r.sell end },
    { title = "Sells", tip = "Sells: the chance it sells in that time: a listing sells about 75% of an item's units in 8h (40% of a commodity's), a Buy-out over one listing that share of one listing; a Dip, how often the price was back within a day in the backtest.",
        width = 110, text = function(r)
            if r.kind == "dip" then return string_format("%d%% back in a day", math_floor((r.p24 or 0) * 100 + 0.5)) end
            -- a buy over one listing (FRV-279): the rest counts at half the list price
            if r.batch and r.units > r.batch then
                return string_format("%d%% of one listing (%s) in 8h", math_floor((r.chance or 0) * 100 + 0.5), Count(r.batch))
            end
            return string_format("%d%% in 8h", math_floor((r.chance or 0) * 100 + 0.5))
        end, sort = function(r) return r.kind == "dip" and r.p24 or r.chance end },
    -- the expected profit; the sort counts a Dip's wait (FM.FlipRule's score: expected x 8 / (8 + the hours))
    { title = "Profit", tip = "Profit: the expected profit of the whole flip after the 5% AH cut: what sells in the listing's time, the rest listed again at 85% with its deposit lost. A Dip: its chance that the price comes back, and what such a listing then brought in the backtest. Sorted by profit per 8 hours: a Dip's wait counts.",
        width = 76, text = function(r) return P1g(r.expected) end, sort = function(r) return r.score end, default = true },
    { title = "Worst", tip = "Worst: nothing sells in time (Underpriced, Buy-out, Vendor flip) or the price does not come back (Dip): sold later at 85%, the deposit lost.",
        width = 76, text = function(r) return P1g(r.worst) end, sort = function(r) return r.worst end },
    { title = "Gold", tip = "Gold: what the buy costs.", width = 76, text = function(r) return Money(r.cost) end,
        sort = function(r) return r.cost end },
}

local function FarmLevel(r)
    if r.minL == r.maxL then return tostring(r.minL) end
    return string_format("%d-%d", r.minL or 0, r.maxL or 0)
end

-- Kills/h and Sure since 1.86 (FRV-299; Sure takes the place of the "*" after Gold/h that marked your average), "elite"
-- after an elite's level (FRV-298); a dungeon row (FRV-303) leaves Gold/h and Kills/h empty: it has no rate
local FARM_COLUMNS = {
    { title = "Mob", width = 200, align = "LEFT", text = function(r)
        return WHITE .. (r.mobName or "?") .. "|r" .. ((r.kills or 0) > 0 and (GREY .. string_format(" (%d killed)", r.kills) .. "|r") or "")
    end, sort = function(r) return r.mobName or "" end },
    { title = "Zone", width = 150, align = "LEFT", text = function(r) return GREY .. (r.zone or "?") .. "|r" end,
        sort = function(r) return r.zone or "" end },
    { title = "Level", width = 80, text = function(r) return FarmLevel(r) .. (r.elite and (GREY .. " elite|r") or "") end,
        sort = function(r) return r.minL end },
    { title = "Gold/h", width = 112, text = function(r) return r.noRate and "" or Money(r.gph, GREEN) end,
        sort = function(r) return r.gph end, default = true },
    { title = "Per kill", width = 96, text = function(r) return Money(r.perKill) end, sort = function(r) return r.perKill end },
    { title = "Kills/h", tip = "Kills/h: the kills per hour the row counts: yours over 30+ minutes of your farm log, else 60; an elite's yours over 30+ minutes of your elite kills, else 25; at most 12 per spawn point of the mob. The row's tooltip says which.",
        width = 56, text = function(r) return r.noRate and "" or string_format("%.0f", r.kph or 0) end, sort = function(r) return r.kph end },
    { title = "Best drop", width = 182, align = "LEFT", text = function(r)
        local p = r.parts and r.parts[1]
        -- skins count too: the skin when it is worth more per kill than the best drop
        if r.skinKey and (r.skinPer or 0) > (p and p.per or 0) then
            return IconText(r.skinKey) .. Name(r.skinKey) .. GREY .. " skin|r"
        end
        if not p then return GREY .. ((r.loot or 0) > (r.coins or 0) and "other loot" or (r.coins or 0) > 0 and "coins" or "-") .. "|r" end
        return IconText(p.key) .. Name(p.key) .. GREY .. string_format(" %.0f%%", p.rate * 100) .. "|r"
    end, sort = function(r) return math_max(r.parts and r.parts[1] and r.parts[1].per or 0, r.skinPer or 0) end },
    { title = "Sure", tip = "Sure: how much of the row is measured. yours: drops and coins from 20+ of your own kills of this mob. rates: Wowhead's drop rates from Questie, coins and other loot from your average at that level. guess: any part is an estimate (no average of your loot at that level, the default kills per hour, a drop without a buyers figure or one the market's depth cuts, the leather a beast is known for until 5 skins of yours, a dungeon's row without a rate per hour). The row's tooltip says why.",
        width = 56, text = function(r)
            if r.sure == "yours" then return GREEN .. "yours|r" end
            if r.sure == "rates" then return WHITE .. "rates|r" end
            return GREY .. "guess|r"
        end, sort = function(r) return r.sure == "yours" and 3 or r.sure == "rates" and 2 or 1 end },
}

-- A pick's Type by FM.PickKind (trade/Picks.lua): craft = Craft and sell, wait = Craft and wait (FRV-103: make now, list
-- once the price is back), stock = what you hold covers the pick (FRV-89), swait = Stock, wait
local KIND_LABEL = {
    craft = GREEN .. "Craft and sell|r", wait = GREEN .. "Craft and wait|r", learn = BLUE .. "Learn|r",
    level = GREY .. "Level for|r", vendor = YELLOW .. "Vendor|r", flip = YELLOW .. "Flip|r", stock = WHITE .. "Stock|r",
    swait = WHITE .. "Stock, wait|r"
}
local KIND_NAME = { craft = "Craft and sell", wait = "Craft and wait", learn = "Learn", level = "Level for", vendor = "Vendor",
    flip = "Flip", stock = "Stock", swait = "Stock, wait" }

local function PickKind(p)
    return FM.PickKind and FM.PickKind(p) or p.kind
end

local RANK_TIP = "#: the pick's place in the plan, by its expected profit per gold it needs (a pick needing less than a quarter of one pick's share counts as needing that quarter)."
local INVEST_TIP = "Invest: the gold the pick needs now: what you buy on the AH and at vendors, plus a recipe or tool it still needs. The deposit of its listing comes on top (its tooltip)."
local EXPECTED_TIP = "Expected: the profit of one 8h listing of the pick's units at its confidence: about 75% of an item's listing sells (40% of a commodity's), what doesn't sell loses its deposit. A Craft and wait or Stock, wait pick lists later, once the price is back."
local AMOUNT_TIP = "Amount: what the pick makes (a craft's \"make N\") or buys (a vendor resell, a flip). Click the number, type yours and press Enter: the pick takes it by the plan's rules (its steps, Invest and Expected follow) and keeps its place, and the rest of the plan is made again around it with what is left of the budget. It may be more than the room on the AH, the pick's share of the gold or what earns your minimum profit (the icon after Expected says so). Set on a pick out of scope, it stays there and changes nothing. Empty it and press Enter for the plan's own number; with Keep edits on, new plans keep your numbers. A Stock pick shows the units you list, a recipe to learn none."
local CONF_TIP = "Conf.: how far the numbers can be trusted: buyer counts estimated from older records, little price history, listings far above the usual price, days of stock listed by others, estimated prices, few units of a material at its price. The row tooltip says what lowered it."

-- A pick's icon and name in its quality color; the favorite mark as everywhere
local function PickName(p)
    local text = IconText(p.key) .. QualityColor(p.key) .. Name(p.key) .. "|r"
    if FM.IsFavorite(p.key) then text = text .. " |A:auctionhouse-icon-favorite:13:13|a" end
    if FM.WatchMark then text = text .. FM.WatchMark(p.key) end -- a price watch (FRV-145)
    return text
end

-- Expected: the better listing of the two (pick.expected) with its length grey behind it; with the red cross of a loss
-- as of now (FRV-188, the status column) what it reads at the price now, its minus red
local function ExpectedCell(p)
    if type(p.expected) ~= "number" then return GREY .. "-|r" end
    local kind, now = FM.TablePickStatus(p)
    return P1g(kind == "loss" and now or p.expected) .. GREY .. string_format(" %dh", p.listHours or 8) .. "|r"
end

-- A pick's item in the pass shown (FRV-67): a locked plan keeps its pick objects through later passes, but On AH, C/8h
-- and C/24h are the latest snapshot's as on Craft and Flip. Any row of the item has the same numbers (its
-- listings and circulation); an item no tab holds now keeps the numbers the pick was made with (trade/Picks.lua)
local marketTrade, marketRows
local function MarketRow(p)
    local trade = FM.trade
    if trade ~= marketTrade then
        marketTrade, marketRows = trade, {}
        for _, list in ipairs({ trade and trade.crafts, trade and trade.learn, trade and trade.vendor, trade and trade.flips }) do
            for _, row in ipairs(list or {}) do
                if marketRows[row.key] == nil and row.qty ~= nil then marketRows[row.key] = row end
            end
        end
    end
    return marketRows[p.key] or p
end

-- A pick's status as of now (FRV-188, the column after Expected): FM.PickStatus (trade/Picks.lua) with the price of its
-- item in the pass shown when that pass is newer than the plan (a plan held with Auto-refresh off after a scan)
function FM.TablePickStatus(p)
    local trade = FM.trade
    if not (FM.PickStatus and type(p) == "table") then return nil end
    local newer = trade and trade.t and trade.pickT and trade.t ~= trade.pickT
    local row = newer and MarketRow(p) or nil
    return FM.PickStatus(p, row and row ~= p and row.sell or nil, trade and trade.pickProfit)
end

-- 11 columns in 932 px (FRV-67, FRV-154, FRV-188): the steps line under a pick spans the whole row, so the Pick column gave up
-- its width to On AH, C/8h and C/24h, the numbers of the pick's item (MarketRow); Conf. last (FRV-100); Type for
-- "Craft and sell" and "Craft and wait" (FRV-103); Amount between Type and Invest (FRV-154: 70 px, 6 of them from
-- Pick, the rest from the number columns, which had room to spare). Its `edit` makes the cell an input on a pick whose
-- amount can be set (pick.amountEdit: a craft, a vendor resell, a flip); the other picks show their text
local PICK_COLUMNS = {
    { title = "#", tip = RANK_TIP, width = 34, asc = true, text = function(p) return GREY .. (p.rank or "?") .. "|r" end,
        sort = function(p) return p.rank end },
    { title = "Pick", width = 242, align = "LEFT", text = PickName, sort = function(p) return Name(p.key) end },
    { title = "Type", width = 104, align = "LEFT", text = function(p) return KIND_LABEL[PickKind(p)] or p.kind end,
        sort = function(p) return KIND_NAME[PickKind(p)] or p.kind end },
    { title = "Amount", tip = AMOUNT_TIP, width = 70, edit = true, text = function(p)
        return type(p.amount) == "number" and Count(p.amount) or (GREY .. "-|r")
    end, sort = function(p) return p.amount end },
    { title = "Invest", tip = INVEST_TIP, width = 96, text = function(p) return Money(p.invest) end, sort = function(p) return p.invest end },
    { title = "Expected", tip = EXPECTED_TIP, width = 126, text = ExpectedCell, sort = function(p) return p.expected end },
    -- the pick's status (FRV-188): no header label, an icon (b.status, placed by LayoutColumns) right of Expected's
    -- numbers, which stay where they are; its 18 px came from On AH, C/8h and C/24h
    { title = "", tipTitle = "Status", status = true, width = 18, text = function() return "" end,
        tip = "A warning sign: a unit of the pick earns less than your minimum profit (the Profit of the budget row). A red cross: the pick loses money as of now (its Expected under 0). Empty: it earns what it should. A number you set in Amount can do either, and so can a plan held with Auto-refresh off once a scan moved the price. Hover the icon for its words.",
        sort = function(p)
            local kind = FM.TablePickStatus(p)
            return kind == "loss" and 2 or (kind == "warn" and 1 or 0)
        end },
    { title = "On AH", tip = PICK_ON_AH_TIP, width = 74, text = function(p) return OnAH(MarketRow(p)) end,
        sort = function(p) return MarketRow(p).qty end },
    { title = "C/8h", tip = C8_TIP, width = 54, text = function(p)
        local r = MarketRow(p)
        return Sold(r.sold12, r.soldWide, 8)
    end, sort = function(p) return MarketRow(p).sold12 end },
    { title = "C/24h", tip = C24_TIP, width = 54, text = function(p)
        local r = MarketRow(p)
        return Sold(r.sold12, r.soldWide, 24)
    end, sort = function(p) return MarketRow(p).sold12 end },
    { title = "Conf.", tip = CONF_TIP, width = 60, text = function(p)
        return type(p.conf) == "number" and string_format("%d%%", math_floor(p.conf * 100 + 0.5)) or (GREY .. "-|r")
    end, sort = function(p) return p.conf end }
}

-- Favorites: one row per item, its best use among the tabs (highest PPG), the market numbers of that row
-- (Vendor went into Flip in 1.89, FRV-327: a vendor resell is a Flip row, "Vendor flip")
local USE_LABEL = { latest = GREEN .. "Craft|r", flips = YELLOW .. "Flip|r", learn = BLUE .. "Learn|r" }
local USE_SHORT = { latest = "Craft", flips = "Flip", learn = "Learn" }

local FAV_COLUMNS = {
    { title = "Item", width = 262, align = "LEFT", text = NameCell, sort = function(r) return Name(r.key) end },
    { title = "Best use", width = 90, text = function(r) return r.use and USE_LABEL[r.use] or (GREY .. "-|r") end,
        sort = function(r) return r.use or "" end },
    { title = "PPG", tip = PPG_TIP, width = 100, text = function(r) return P1g(r.p1g) end, sort = function(r) return r.p1g end, default = true },
    { title = "List at", tip = LIST_TIP, width = 100, text = function(r) return Money(r.sell) end, sort = function(r) return r.sell end },
    { title = "On AH", tip = ON_AH_TIP, width = 90, text = OnAH, sort = function(r) return r.qty end },
    { title = "C/8h", tip = C8_TIP, width = 62, text = function(r) return Sold(r.sold12, r.soldWide, 8) end, sort = function(r) return r.sold12 end },
    { title = "C/24h", tip = C24_TIP, width = 62, text = function(r) return Sold(r.sold12, r.soldWide, 24) end, sort = function(r) return r.sold12 end },
    { title = "In tabs", width = 140, align = "LEFT", text = function(r)
        local names = {}
        for _, id in ipairs(r.tabs or {}) do names[#names + 1] = USE_SHORT[id] end
        return GREY .. (#names > 0 and table.concat(names, ", ") or "none right now") .. "|r"
    end, sort = function(r) return #(r.tabs or {}) end }
}

-- Learn: every recipe you can still learn; skill red when it is above your skill now
local function SkillCell(r)
    if not r.minSkill then return GREY .. "?|r" end
    return (((r.skillNow or 0) >= r.minSkill) and WHITE or RED) .. r.minSkill .. "|r"
end

-- Where to get it: a place without its coordinates (the tooltip has them), or a pattern on the AH (its price is Cost)
local function WhereCell(r)
    local route = r.route
    if not route then return GREY .. "-|r" end
    -- the standing this way asks for while you lack it, in red (FRV-325): "needs Honored with Timbermaw Hold (you are
    -- Friendly)"
    local locked = FM.RouteRepLocked and r.craft and FM.RouteRepLocked(r.craft, route)
    local lockText = locked and (GREY .. ", |r" .. RED .. "needs " .. FM.RepNeedText(locked) .. "|r") or ""
    if route.kind == "ah" then return GREY .. "Pattern on the AH|r" .. lockText end
    -- a vendor QuestieDB names that you have not opened yet (FRV-199): its price comes with your visit
    return GREY .. NoCoords(route.where) .. (route.unvisited and ", not visited yet" or "") .. "|r" .. lockText
end
FM.TableWhereCell = WhereCell -- for the tests

-- Crafts until the recipe has paid for itself at the profit per craft now (row.payback; from the last seen price of a
-- pattern not on the AH now)
local function Payback(r)
    local cost = LearnCost(r)
    if not cost or type(r.profit) ~= "number" or r.profit <= 0 then return nil end
    return cost / r.profit
end

local function PaybackCell(r)
    local cost, seen = LearnCost(r)
    if not cost then return GREY .. "?|r" end
    if cost <= 0 then return GREY .. "-|r" end -- nothing to pay back
    if type(r.profit) ~= "number" then return GREY .. "?|r" end
    local payback = Payback(r)
    if not payback then return GREY .. "never|r" end -- no profit per craft now
    local n = math_max(1, math.ceil(payback))
    return (seen and GREY or "") .. string_format("%s craft%s", FM.FormatCount(n), n == 1 and "" or "s") .. (seen and "|r" or "")
end

-- Profession last: it is shown only while the dropdown says "All professions" (ShownCount), so the other columns
-- and a saved sort keep their places; Where to get takes its width then (fill)
local LEARN_COLUMNS = {
    { title = "Recipe", width = 222, align = "LEFT", text = LearnNameCell, sort = function(r) return Name(r.key) end },
    { title = "Skill", tip = "Skill: the lowest any trainer, vendor or pattern asks for (white: you have it, red: not yet).", width = 50,
        text = SkillCell, sort = function(r) return r.minSkill end, asc = true },
    { title = "Cost", tip = "Cost: what learning the recipe costs, the cheapest trainer, vendor or pattern on the AH. Grey: a pattern not on the AH now, its last seen price.",
        width = 86, text = function(r) return LearnCostText(r) or (GREY .. "?|r") end, sort = function(r) return (LearnCost(r)) end, asc = true },
    { title = "Pays back", tip = "Pays back: crafts until the recipe has paid for itself, at the profit per craft now (\"never\" without a profit; grey: from a last seen price).",
        width = 84, text = PaybackCell, sort = Payback, asc = true },
    { title = "PPG", tip = PPG_TIP .. " At the prices now.", width = 94, text = function(r) return P1g(r.p1g) end, sort = function(r) return r.p1g end },
    { title = "PPG 7d", tip = "PPG at the usual prices of the last 7 days (median daily low of the product and every AH material).", width = 94,
        text = function(r) return P1g(r.p1g7) end, sort = function(r) return r.p1g7 end },
    { title = "Where to get", width = 192, align = "LEFT", text = WhereCell, fill = true,
        sort = function(r) return r.route and (r.route.where or r.route.kind) or "" end },
    { title = "Profession", width = 110, align = "LEFT", text = function(r) return r.craft.profName or r.craft.prof or "?" end,
        sort = function(r) return r.craft.profName or r.craft.prof or "" end }
}

-- The tabs in their order at the bottom edge (FRV-25), in four groups with a color each (FRV-329, TAB_STRIP.groups):
-- Market (Picks, Craft, Flip), Auction House (Sell, Auctions: shown only while the AH is open, ahOnly), Character
-- (Learn, Farm, Upgrades), Overview (Profit, Items). A new tab is one entry here with its group (the planned Invest tab,
-- FRV-322, goes into Market); Settings > Tabs hides any of them (FRV-330). Until 1.88 fourteen tabs in six groups: the
-- Vendor tab's rows are Flip's Vendor flips (FRV-327), Favorites, Watchlist and Ignored are lists of Items (FRV-328)
local TABS = {}
if FM.PICKS_READY then
    -- the icon is part of the Pick cell (after the rank), the default sort is the rank
    TABS[#TABS + 1] = { id = "picks", label = "Picks", columns = PICK_COLUMNS, data = "picks", picks = true, group = "market",
        inlineIcon = true, defaultSort = { { 1, false } } }
end
TABS[#TABS + 1] = { id = "latest", label = "Craft", columns = CRAFT_COLUMNS, data = "crafts", crafts = true, group = "market",
    defaultSort = { { 2, true } } } -- profit per hour of crafting
TABS[#TABS + 1] = { id = "flips", label = "Flip", columns = FLIP_COLUMNS, data = "flips", group = "market" }
-- what you hold with a price to list at, posted from the table (FRV-50, ui/Sell.lua; the post bar under its list)
TABS[#TABS + 1] = { id = "sell", label = "Sell", columns = FM.SELL_COLUMNS, sell = true, group = "ah", ahOnly = true,
    defaultSort = { { 6, true } } } -- You get, largest first
-- your auctions of this character: running, sold and ended ones with Undercut and Ahead (FRV-136, ui/Auctions.lua)
TABS[#TABS + 1] = { id = "auctions", label = "Auctions", columns = FM.AUCTIONS_COLUMNS, auctions = true, group = "ah",
    ahOnly = true, defaultSort = { { 2, true } }, sortVersion = 2 } -- Time left: running ones first, the longest first, then the ended ones
TABS[#TABS + 1] = { id = "learn", label = "Learn", columns = LEARN_COLUMNS, data = "learn", learn = true, group = "character",
    profColumn = true, defaultSort = { { 5, true }, { 2, false } } } -- profit now, then the lowest skill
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
-- the name Settings > Tabs shows and the color of their tabs (FRV-329: gold, blue, green, purple; never orange or red,
-- which this window uses for warnings), a label in it and its art tinted toward it (Paint)
local TAB_STRIP = { x = 11, y = 2, gap = 3, groupGap = 14, minGap = 4, minPadding = -8, hang = 32,
    groups = {
        { id = "market", name = "Market", color = { 1, 0.82, 0 } },
        { id = "ah", name = "Auction House", color = { 0.40, 0.72, 1 } },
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

---------------------------------------------------------------- which tabs show (Settings > Tabs, FRV-330)
-- settings.tableTabs[id] = false hides a tab: every tab is on by default, the Settings scope covers it (FM.CHAR_SETTINGS).
-- At least one tab outside the Auction House group stays on: its last one cannot be turned off, and saved data with none
-- of them on (an older build, an edit by hand) reads Picks as on, Craft when Picks is not there. The AH group's tabs
-- show only while the AH is open, also when checked. Functions on FM and TAB_STRIP: ui/Table.lua's main chunk is at Lua's
-- 200 locals

-- The saved choices, a table (never nil)
function TAB_STRIP.Saved()
    local saved = FM.GetSettings().tableTabs
    return type(saved) == "table" and saved or {}
end

-- The tab that stands in when no tab outside the AH group is on in the saved data, else nil
function TAB_STRIP.Fallback(saved)
    for _, t in ipairs(TABS) do
        if not t.ahOnly and saved[t.id] ~= false then return nil end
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

-- Shown in the strip now: checked, and an AH group's tab only while the AH is open (FM.ahOpen, scan/DeepScan.lua)
function FM.TableTabVisible(id)
    local tab = TAB_STRIP.Own(id)
    return tab ~= nil and FM.TableTabChecked(id) and (not tab.ahOnly or FM.ahOpen == true)
end

-- The last tab on outside the AH group: its checkbox stays checked (greyed, its tip says why)
function FM.TableTabLocked(id)
    local tab = TAB_STRIP.Own(id)
    if not tab or tab.ahOnly or not FM.TableTabChecked(id) then return false end
    for _, t in ipairs(TABS) do
        if t.id ~= id and not t.ahOnly and FM.TableTabChecked(t.id) then return false end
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

-- The groups in their order ({ id, name, color }) and a group's tabs, for Settings > Tabs
function FM.TableTabGroups()
    return TAB_STRIP.groups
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
        if not t.ahOnly and t.group ~= groupId and FM.TableTabChecked(t.id) then return false end
    end
    for _, t in ipairs(FM.TableGroupTabs(groupId)) do
        if not t.ahOnly then return true end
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
-- the tab size or the font size in use changed (Settings > Tabs, the Settings scope, the AH opening or closing; FRV-330,
-- FRV-332). True when it did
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
-- font that size holds, is no wider than the window (SizeFits; the Auction House tabs count, as they show at the AH,
-- so opening it never changes a size). What does not fit is greyed in the dropdowns with its reason; a smaller tab size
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

-- The tabs on in Settings > Tabs ({ text, group } in their order), the Auction House ones included
function TAB_STRIP.CheckedLabels()
    local labels = {}
    for _, t in ipairs(TABS) do
        if FM.TableTabChecked(t.id) then labels[#labels + 1] = { text = t.label, group = t.group } end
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
    return string_format("Too wide for the window with the %d tabs on above (Sell and Auctions count: they show at the "
        .. "Auction House). Turn tabs off to use it.", #labels)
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

local function Settings()
    return FM.GetSettings()
end

-- Tooltips on hover or only while Shift is held (FRV-155, FRV-186): every tooltip of this window is set with
-- FM.TableTip / FM.TableTipHook (ui/Filters.lua, which holds the rule) and its kind ("hover": rows, headers, tabs,
-- buttons, the summary; "shift": inputs, dropdowns, checkboxes), never with an OnEnter script of its own. True while
-- the setting is off and all of them show on plain hover
local function TipsOnHover()
    return FM.TableTipsOnHover ~= nil and FM.TableTipsOnHover()
end

local function CurrentTab()
    local tab = TAB_BY_ID[view.tab] or TABS[1]
    -- Items with a list (FRV-328): the list's own table, Watchlist, Favorites or Ignored
    if tab.database and FM.TableItemsList then
        local list = TAB_BY_ID[FM.TableItemsList()]
        if list and list.listOf == "database" then tab = list end
    end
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
    -- FRV-154): the saved sort follows its columns, as long as every column it was saved with is still there
    if type(state) == "table" and type(state.list) == "table" and type(state.sig) == "string" and state.sig ~= sig then
        local old, at, same = {}, {}, true
        for title in string.gmatch(state.sig, "[^|]+") do old[#old + 1] = title end
        for i, col in ipairs(tab.columns) do at[col.tipTitle or col.title] = i end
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

local function ProfFilter()
    return Settings().tableProf -- nil = all professions
end

-- Profit of one item (a craft that makes 2 counts per item; a flip per unit bought)
local function ProfitPerItem(row)
    if type(row.profit) ~= "number" then return nil end
    if row.units then return row.profit / math_max(row.units, 1) end
    local makes = row.craft and row.craft.makes or 1
    return row.profit / makes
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
            -- an AH flip's sell is its relist price; a Vendor flip's is the item's List at
            if (hit.id ~= "flips" or row.kind == "vendor") and not fav.sell then fav.sell = row.sell end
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

-- The rows of a tab (the current one when nil) as the table shows them. lookup: the rows a sticky window looks its
-- row up in (FRV-80): the tab's filters, not the name search, unsorted, picks without sections
local function BuildRows(tab, lookup)
    tab = tab or CurrentTab()
    -- Database (FRV-77, ui/Database.lua): every item with prices; its Rarities, Level, search and sort are applied
    -- there, on rows made once per data change (ignored items are listed too)
    if tab.database then
        local typed = not lookup and (view.search.database or "") or ""
        -- the item a Ctrl+Alt+click found is listed whatever Rarities and Level say (review round 1 of PR 119)
        return FM.DatabaseTabRows(typed ~= "" and string_lower(typed) or nil, SortState(tab).list, tab.columns, lookup,
            not lookup and view.found or nil)
    end
    -- Picks with every kind of pick excluded in its filters (FRV-209): no rows and no sections (also not the plan shown
    -- while the new one is made), Render says why
    if tab.picks and FM.PicksAllExcluded() then return {} end
    local trade = FM.trade
    local s = Settings()
    local text = not lookup and (view.search[tab.gearOf or tab.id] or "") or "" -- a Gear view searches as its tab
    local needle = text ~= "" and string_lower(text) or nil
    local source
    if tab.farm then
        source = FM.farm and FM.farm.rows or {}
    elseif tab.gearView then
        -- the gear among the favorites or ignored items with the Upgrades tab's numbers (FRV-207, ui/Upgrades.lua)
        source = FM.GearViewRows and FM.GearViewRows(tab.ignored and s.excluded or s.favorites) or {}
    elseif tab.ignored then
        -- the items you ignored and the flip picks you hid that still count (FRV-218: "(hidden)", right-click > Show this
        -- pick again); an item both is ignored
        local hidden = FM.HiddenFlips and FM.HiddenFlips() or {}
        local set = {}
        for key in pairs(type(s.excluded) == "table" and s.excluded or {}) do set[key] = true end
        for key in pairs(hidden) do set[key] = true end
        source = KeptRows(trade, set)
        for _, row in ipairs(source) do
            if hidden[row.key] and not FM.IsExcluded(row.key) then row.hiddenFlip = hidden[row.key] end
        end
    elseif tab.favs then
        source = KeptRows(trade, s.favorites)
    elseif tab.watch then
        -- every price watch with its best use, as Favorites builds them, and its state (FRV-146, ui/Watch.lua)
        source = FM.WatchTabRows(KeptRows(trade, FM.WatchSet()))
    elseif tab.upgrades then
        -- the scored upgrades with their Cost-Benefit, the slots, the search and Best per slot applied (ui/Upgrades.lua)
        source = FM.UpgradesTabRows and FM.UpgradesTabRows(needle) or {}
    elseif tab.sell then
        -- what your bags hold that can go to the AH, with its price to list at (FRV-50, ui/Sell.lua)
        source = FM.SellTabRows and FM.SellTabRows() or {}
    elseif tab.auctions then
        -- your auctions, one row each (FRV-136, ui/Auctions.lua)
        source = FM.AuctionsTabRows and FM.AuctionsTabRows() or {}
    elseif tab.id == "flips" then
        -- the AH flips and the Vendor flips (FRV-327), each kind left out by its Exclude filter; the place filter (FRV-99,
        -- the Vendor tab's until 1.88) keeps the Vendor flips one of whose vendors is there, at the cheapest one there
        local f = FM.TableFilters("flips")
        source = FM.FlipTabRows(trade, { noVendor = f.noVendor == true, noFlip = f.noFlip == true,
            place = f.noVendor ~= true and FM.PlaceResolve(FM.PlaceOf("flips")) or nil })
    else
        source = trade and trade[tab.data] or {}
    end
    local prof = ProfFilter()
    local out = {}
    local hideOutliers = s.tableNoOutliers and not tab.picks and not tab.farm and not tab.favs and not tab.learn
        and not tab.upgrades and not tab.sell and not tab.watch and not tab.auctions -- an upgrade has no profit per 1g, the Sell tab lists all you hold, Auctions all you list
    local lo, hi, vlo, vhi
    if hideOutliers and tab.id == "flips" then
        lo, hi = Fences(source, "ah")
        vlo, vhi = Fences(source, "vendor")
    elseif hideOutliers then
        lo, hi = Fences(source)
    end
    if not lookup then view.outliers = 0 end
    -- recipes still to learn: the tab's filters (FRV-89) set how far above your skill and your character level they
    -- may go (FRV-91); Picks applies its filters in its plan (trade/Picks.lua)
    local filters, maxLevel = nil, math.huge
    if tab.crafts or tab.learn then
        filters = FM.TableFilters(tab.id)
        maxLevel = select(2, FM.RecipeLimits(filters, 0, FM.PlayerLevel()))
    end
    -- Flip: Exclude dip flips of its filters (FRV-259, on by default)
    local noDip = tab.id == "flips" and FM.TableFilters("flips").noDip == true
    for _, row in ipairs(source) do
        local keep = true
        local rlo, rhi = lo, hi
        if row.kind == "vendor" and tab.id == "flips" then rlo, rhi = vlo, vhi end -- a Vendor flip: its own kind's fences
        if hideOutliers and IsOutlier(row, tab, rlo, rhi) then
            keep = false
            if not lookup then view.outliers = view.outliers + 1 end
        end
        if tab.farm then
            if needle and not string_find(string_lower((row.mobName or "") .. " " .. (row.zone or "")), needle, 1, true) then keep = false end
        else
            if tab.learn and prof and row.craft.prof ~= prof then keep = false end
            if noDip and row.kind == "dip" then keep = false end
            if tab.crafts then
                -- Include not learned recipes (Craft only: Learn holds nothing else)
                if row.learned == false and not filters.learn then keep = false end
                if keep and prof and row.craft.prof ~= prof then keep = false end
                -- Skill up (FRV-291): at least the color chosen at your skill now (Gray: every recipe)
                if keep and (filters.skillUp or 0) > 0 and not FM.SkillUpPasses(row.craft, filters.skillUp) then keep = false end
            end
            -- Learn's Is profitable (FRV-290, unchecked by default): only recipes whose craft earns, a PPG of at least 1c
            if keep and tab.learn and filters.learnProfitable and not (type(row.p1g) == "number" and row.p1g >= 0.5) then
                keep = false
            end
            -- a recipe still to learn: one way to learn it within "Over skill level" and "Over character level"
            if keep and filters and row.learned == false and row.craft then
                local maxSkill = FM.RecipeLimits(filters, row.skillNow or row.craft.skillNow, nil)
                if not FM.RecipeFits(row.craft, maxSkill, maxLevel) then keep = false end
                -- "Over reputation level" (FRV-325): a recipe whose every way asks for a standing you lack; Craft lists it
                -- only while checked (default off), Learn while its own one is checked (default on)
                local overRep
                if tab.learn then overRep = filters.learnOverRep else overRep = filters.overRep end
                if keep and not overRep and FM.RepLocked and FM.RepLocked(row.craft) then keep = false end
            end
            -- only crafts can lose money: vendor and AH resell rows are profitable by design
            -- the settings panel's minimum profit per item; 0g 0s 0c is no minimum (FRV-86, the old "Any")
            local minProfit = s.tableMinProfit
            if keep and tab.crafts then
                -- Craft's Is profitable (FRV-291, checked by default): a craft earns (at least 1c per item) and at least
                -- the minimum; unchecked, every craft, losing ones and those without a known profit too
                local per = filters.profitable ~= false and ProfitPerItem(row)
                if per == nil or (per and (per < 0.5 or (type(minProfit) == "number" and per < minProfit))) then
                    keep = false
                end
            elseif keep and type(minProfit) == "number" and minProfit > 0 and not tab.favs and not tab.learn and not tab.picks
                and not tab.upgrades and not tab.sell and not tab.watch and not tab.auctions then
                local per = ProfitPerItem(row)
                if not per or per < minProfit then keep = false end
            end
            -- ignored items show only in Items' Ignored list (FRV-83, FRV-328), a favorite too; the Watchlist lists every
            -- watch (FRV-146)
            -- your own auctions (FRV-136) are listed whether the item is ignored or not
            if keep and not tab.ignored and not tab.watch and not tab.auctions and FM.IsExcluded(row.key) then keep = false end
            -- Rarities of Craft, Flip and Learn (FRV-278, FRV-290): the crafted or resold item's quality; Picks
            -- applies its own in its plan (a pick you set stays)
            if keep and not tab.picks and FM.TableRarityHidden(tab.id, row.key) then keep = false end
            -- a flip pick hidden just now (FRV-193): gone at once, before the plan made again without it is shown
            if keep and tab.picks and row.hiddenNow then keep = false end
            -- Upgrades: the name with its suffix ("... of the Monkey"), not the item ID's base name
            if keep and needle and not string_find(string_lower(tab.upgrades and (row.name or "") or Name(row.key)), needle, 1, true) then
                keep = false
            end
        end
        if keep then out[#out + 1] = row end
    end
    if lookup then return out end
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
        if (tab.upgrades or tab.auctions) and a.id ~= b.id and Name(a.key) == Name(b.key) then return tostring(a.id) < tostring(b.id) end
        return Name(a.key) < Name(b.key)
    end)
    if tab.picks then
        -- two sections, each sorted on its own: the plan, then good picks outside it; every pick takes two
        -- lines: its numbers, then its steps (listPos = its place in the shown list, for the footer)
        local plan, extra = {}, {}
        for _, pick in ipairs(out) do
            local list = pick.extra and extra or plan
            list[#list + 1] = pick
        end
        local lines, pos = {}, 0
        for _, section in ipairs({ { id = "plan", list = plan }, { id = "extra", list = extra } }) do
            if section.list[1] then
                lines[#lines + 1] = { section = section.id }
                for _, pick in ipairs(section.list) do
                    pos = pos + 1
                    pick.listPos = pos
                    lines[#lines + 1] = pick
                    lines[#lines + 1] = { key = pick.key, stepsOf = pick }
                end
            end
        end
        return lines
    end
    return out
end

---------------------------------------------------------------- tooltips
-- Sections with a gold heading and a blank line before, "label: value" lines and material lines that wrap (one string
-- each: double lines are not used, wrapped ones overlap on this client), grey notes that wrap. A row tooltip is about
-- FM.ROW_TIP_WIDTH wide in every tab (FRV-195, the maintainer's "max-width" after a tooltip as wide as half the
-- screen): its lines wrap at that width (FM.RowTipWidth), a sticky window uses the same width.

FM.ROW_TIP_WIDTH = 340 -- about a third of the 1.48 tooltip of the maintainer's screenshot (no local: Lua 5.1's 200)

-- The hover tooltip's width (FRV-195): the client has no maximum width, so its minimum is set to FM.ROW_TIP_WIDTH and
-- every line of a row tooltip wraps at it; set back to 0 when the tooltip hides, so tooltips that share GameTooltip
-- (the bags, Blizzard's own) keep their width. A hook on OnHide, no field on the tooltip (docs/forever-api-notes.md)
function FM.RowTipWidth(tip)
    if not (tip and tip.SetMinimumWidth) then return end
    if not FM.rowTipHooked and tip.HookScript then
        FM.rowTipHooked = true
        tip:HookScript("OnHide", function(self)
            if FM.rowTipWide then
                FM.rowTipWide = nil
                self:SetMinimumWidth(0)
            end
        end)
    end
    FM.rowTipWide = true
    tip:SetMinimumWidth(FM.ROW_TIP_WIDTH)
end

local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"
local HINT_R, HINT_G, HINT_B = 0.4, 0.75, 1 -- the light blue of the click hints

-- Where the builders below write: GameTooltip on hover, a recorder for a sticky window (FRV-80, RowLines)
local TT = GameTooltip

local function Header(text)
    TT:AddLine(" ")
    TT:AddLine(HEAD .. text .. "|r")
end

local function Line(label, value)
    TT:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Note(text, color)
    TT:AddLine((color or GREY) .. text .. "|r", 1, 1, 1, true)
end

local function Item(indent, key, n, value, note)
    TT:AddLine(string_format("%s%s%s%dx %s|r  %s%s", indent, IconText(key), WHITE, n, Name(key), value or "",
        note and (" " .. GREY .. note .. "|r") or ""), 1, 1, 1, true)
end

local SRC_LABEL = { vendor = "vendor", ah = "AH", last = "last seen" }

-- A material priced at its reference (FRV-196): " (8h average of the cheapest; now 78c)", else ""
function FM.RefNote(m)
    if not (m and m.now and m.refHours) then return "" end
    return string_format(" (%dh average of the cheapest; now %s%s)", math.ceil(m.refHours - 0.01), Money(m.now), GREY)
end

local function SellText(row)
    if not row.sell then return RED .. "no price yet|r" .. GREY .. " (nobody lists it)|r" end
    if row.sellSrc == "own" then return Money(row.sell) .. GREY .. "  only yours are listed|r" end
    if row.sellSrc == "last" then return Money(row.sell) .. GREY .. "  last seen, none listed now|r" end
    if row.sellSrc == "usual" then
        return Money(row.sell) .. GREY .. "  usual price (cheapest now " .. Money(row.capped) .. GREY .. ")|r"
    end
    if row.atFloor then
        return Money(row.sell) .. ORANGE .. "  lowest allowed price (1s for single items): no undercut, you queue behind the others at it|r"
    end
    return Money(row.sell) .. GREY .. "  cheapest of others - 1c|r"
end

-- ", level 45" after a way to learn a recipe that asks for a character level (FRV-91), red above yours
local function RouteLevel(route)
    local need = route.level or 0
    if need <= 0 then return "" end
    local level = FM.PlayerLevel()
    return GREY .. ", |r" .. ((level and need > level) and RED or GREY) .. string_format("level %d", need) .. "|r"
end

local function LearnLines(craft)
    -- the reputation line under the name says which faction and standing (FRV-246): no ", needs reputation" then
    local repShown = FM.RepLine(craft) ~= nil
    for i, route in ipairs(craft.learnAll or craft.learn or {}) do
        if i > 4 then break end
        -- a way that asks for a standing you do not have names it in red (FRV-325): "needs Honored with Timbermaw Hold
        -- (you are Friendly)"
        local locked = FM.RouteRepLocked and FM.RouteRepLocked(craft, route)
        local lockText = locked and (GREY .. ", |r" .. RED .. "needs " .. FM.RepNeedText(locked) .. "|r") or ""
        if route.kind == "ah" then
            local f = FM.LatestRecord(route.key)
            local price = f and FM.Dec(f[2])
            Line("Pattern on the AH", (price and ("from " .. Money(price)) or "?") ..
                (route.req and (GREY .. string_format("  skill %d%s", route.req, route.est and " (estimated)" or "") .. "|r") or "")
                .. RouteLevel(route) .. lockText)
        else
            local high = (route.req or 0) > (craft.skillNow or 0)
            -- a vendor not visited yet (FRV-199): no price until you open it, its skill maybe estimated
            local text = (route.price and Money(route.price) or (GREY .. "price not known yet|r"))
                .. GREY .. string_format("  %s, ", route.where or "?") .. "|r"
                .. (high and RED or GREY) .. string_format("skill %d%s", route.req or 0, route.est and " (estimated)" or "") .. "|r"
                .. RouteLevel(route) .. GREY
            if route.unvisited then text = text .. ", not visited yet (QuestieDB)" end
            if route.limited then text = text .. ", limited stock" end
            if route.rep and not repShown and not locked then text = text .. ", needs reputation" end
            Line(route.kind == "trainer" and "Trainer" or "Vendor", text .. "|r" .. lockText)
        end
    end
end

local function MarketLines(row)
    Line("On AH", OnAH(row) .. ((row.own or 0) > 0 and (GREY .. "  (yours in brackets)|r") or ""))
    if row.sold12 then
        local from3d = row.soldWide and (GREY .. "  from 3 days|r") or ""
        Line("C/8h", Count(row.sold12 * 8 / 12) .. from3d)
        Line("C/24h", Count(row.sold12 * 2) .. from3d)
    else
        Line("C/8h, C/24h", GREY .. "not enough scans yet|r")
    end
    if row.sold3d and not row.soldWide then Line("C/24h over 3 days", Count(row.sold3d * 2)) end
    Note("Circulating = units that left the AH before their time ran out: bought, or taken down by the seller (Forever hides sellers, so both look the same).")
end

-- The lost deposit inside a min item sell, and why that length (trade/Calc.lua AddDeposit)
local function DepNote(row)
    if not row.depUnit then return "" end
    local hours = row.depHours or 8
    -- 24h also when the circulation is not known yet (too few scans)
    local why = hours == 8 and "100+ circulate in 24h"
        or (type(row.sold12) == "number" and "under 100 circulate in 24h" or "circulation not known yet")
    return GREY .. string_format(", incl. a lost %dh deposit (", hours) .. "|r" .. Money(row.depUnit)
        .. GREY .. " per unit; " .. why .. ")|r"
end

-- The reputation a recipe still to learn asks for and where you stand (FRV-246): the client's own line ("Requires
-- Timbermaw Hold - Exalted", ITEM_REQ_REPUTATION) with "(you have Honored)", red while you are below it; nil for none
-- or not known yet (the pattern item not loaded: the next hover reads it)
function FM.RepLine(craft)
    -- a recipe over the reputation level names the requirement the filter does (FM.RepLocked, FRV-325)
    local rep = (FM.RepLocked and FM.RepLocked(craft)) or (FM.CraftRep and FM.CraftRep(craft))
    if not rep then return nil end
    local fmt = ITEM_REQ_REPUTATION
    if type(fmt) ~= "string" or FM.IsSecret(fmt) or select(2, fmt:gsub("%%s", "")) ~= 2 or fmt:find("%%%d") then
        fmt = "Requires %s - %s"
    end
    -- met: one rule with "Over reputation level" (FM.RepMet, FRV-325)
    local met, have, hidden = FM.RepMet(rep)
    local you
    if have then
        you = "you have " .. FM.StandingName(have)
    elseif hidden then
        you = "your standing is not known: expand every header of your Reputation window"
    else
        you = "you have no standing yet"
    end
    return string_format(fmt, rep.faction, FM.StandingName(rep.standing)) .. " (" .. you .. ")", met
end

local function CraftTooltip(row, past)
    local craft = row.craft
    if craft.specNeed then
        -- right under the recipe's name: you can't learn it before you choose this specialization (FRV-110)
        Note(string_format("Requires %s specialization", craft.specNeed), RED)
    end
    -- the reputation its pattern asks for, there too (FRV-246): red while unmet
    local repLine, repMet = FM.RepLine(craft)
    if repLine then Note(repLine, not repMet and RED or nil) end
    Note(string_format("%s, %s%s", craft.recipe or "?", craft.profName or craft.prof or "?",
        (craft.makes or 1) > 1 and string_format(", makes %d", craft.makes) or ""), LABEL)
    -- its skill-up color at your skill now (FRV-291): "Skill up: Yellow (your skill 230; green at 245, gray at 265)"
    local skillUp = FM.SkillUpText and FM.SkillUpText(craft)
    if skillUp then Note(skillUp, LABEL) end
    if row.learned == false then
        Header("Learn it")
        LearnLines(craft)
        if row.learnCost and not past then
            Line("Cheapest", Money(row.learnCost) ..
                (row.payback and (GREY .. string_format("  pays back after %d crafts", math.ceil(row.payback)) .. "|r") or ""))
        end
    end
    if past then
        local a = row.avg
        Header("Last 3 days")
        if not a then
            Note("Not listed in the scans of the last 3 days.")
        else
            Line("Scans", a.n .. (a.est > 0 and (GREY .. string_format("  %d estimated from older records", a.est) .. "|r") or ""))
            Line("PPG", P1g(a.p1g))
            Line("Cost per craft", Money(a.cost))
            Line("Sell price", Money(a.sell))
            Line("Max mat buy", Money(a.maxMat))
            if row.breakEven and row.minSell and row.minSell > row.breakEven + 0.5 then
                Line("Min. price", Money(row.minSell) .. GREY .. "  covers materials bought at up to the max price|r")
                Line("Break-even", Money(row.breakEven) .. GREY .. "  at the average material prices|r")
            else
                Line("Min. price", Money(row.minSell) .. GREY .. "  break-even|r")
            end
            Line("On AH (average)", Count(a.qty))
            Line("C/24h", row.sold12 and Count(row.sold12 * 2) or (GREY .. "?|r"))
        end
        local latest
        for _, r in ipairs(FM.trade and FM.trade.crafts or {}) do
            if r.key == row.key then latest = r break end
        end
        if latest then
            Header("Now")
            Line("PPG", P1g(latest.p1g, latest.approx))
        end
        return
    end
    Header("Sell")
    Line("List at", SellText(row))
    if row.sellMin and row.sellMax and (row.avgN or 0) > 1 then
        Line("Last 3 days", Money(row.sellMin) .. " - " .. Money(row.sellMax) .. GREY .. string_format("  %d scans", row.avgN) .. "|r")
    end
    Header(string_format("Materials (priced for %d crafts)", FM.TRADE.BATCH))
    for _, m in ipairs(row.parts or {}) do
        local note = SRC_LABEL[m.src] or m.src
        if m.src == "ah" and m.approx then note = note .. " *" end
        note = note .. FM.RefNote(m)
        if m.src == "craft" then
            -- why it is crafted (FRV-69): how much dearer buying is, or too few on the AH for the batch
            local why = m.buy and (m.buy.short and "too few on the AH" or FM.BuyPremiumText(m.unit, m.buy.unit))
            note = "craft it" .. (m.buy and (", buying costs " .. Money(m.buy.unit)) or "") .. (why and (" (" .. why .. ")") or "")
        elseif m.craftAlt then
            -- a material you could craft, bought: its craft price, and when buying is dearer, by how much and the
            -- crafting time it saves (within the allowance, FM.CraftBeatsBuying)
            local alt = m.craftAlt
            local why = FM.BuyPremiumText(alt.unit, m.unit, alt.secs and alt.secs / (alt.makes or 1), true)
            note = note .. " (craft price " .. Money(alt.unit) .. (why and (": " .. why) or "") .. ")"
        end
        Item("  ", m.key, m.n, Money(m.unit), note)
        if m.src == "ah" and m.short then Note("    too few listed for a batch", RED) end
        if m.src == "craft" then
            for _, sub in ipairs(m.parts or {}) do
                Item("        ", sub.key, sub.n, Money(sub.unit), (SRC_LABEL[sub.src] or sub.src) .. FM.RefNote(sub))
            end
        end
    end
    if row.missing then
        Note("No price for " .. Name(row.missing) .. " (not listed, no vendor).", RED)
        return
    end
    Header("Result per craft")
    if row.cost then Line("Cost", Money(row.cost)) end
    if row.net then
        Line("After the 5% AH cut", Money(row.net))
        Line("Profit", P1g(row.profit))
        Line("PPG", P1g(row.p1g, row.approx))
    end
    local seconds, matSeconds = FM.CraftRowSeconds(row)
    if seconds then
        local per1g = TimePer1g(row)
        -- the materials it crafts add their crafting time, bought ones none (FRV-69)
        local incl = (matSeconds or 0) > 0 and string_format("  incl. 0.5s between crafts and %.1fs crafting its materials", matSeconds)
            or "  incl. 0.5s between crafts"
        Line("Craft time", string_format("%.1fs", seconds) .. GREY .. incl .. "|r"
            .. (per1g and (GREY .. "  ·  |r" .. Duration(per1g) .. GREY .. " per 1g of materials|r") or ""))
        local perHour = ProfitPerHour(row)
        if perHour then Line("PPH", P1g(perHour, row.approx) .. GREY .. "  of crafting|r") end
    else
        Line("PPH", GREY .. "? (craft time unknown until the recipe is read in the profession window)|r")
    end
    if row.mainKey and row.maxMat then
        Line("Max " .. Name(row.mainKey), (row.maxMat > 0 and Money(row.maxMat) or (RED .. "none|r")) .. GREY .. "  keeps 10% profit|r")
    end
    if row.minSell then
        if row.breakEven and row.minSell > row.breakEven + 0.5 then
            Line("Min. price", Money(row.minSell) .. GREY .. "  covers materials bought at up to the max price|r" .. DepNote(row))
            Line("Break-even today", Money(row.breakEven) .. GREY .. "  with today's material prices|r")
        else
            Line("Min. price", Money(row.minSell) .. GREY .. "  break-even|r" .. DepNote(row))
        end
    end
    Header("Market")
    MarketLines(row)
    if row.approx then Note("* some material prices are estimates (short or stored ladders).") end
end

-- A Vendor flip's row tooltip (FRV-327; the Vendor tab's rows until 1.88): what to buy where, the vendor (its limited
-- stock, the cheapest one of the place filter), the sale, why that many units, the market
local function VendorTooltip(row)
    local o = row.offer
    local pct = math_floor((row.chance or 0) * 100 + 0.5)
    Header(row.strategy or "Vendor flip")
    Line("Buy", string_format("%s at %s", Count(row.units or 0), Money(row.top or row.vendorUnit)) .. GREY .. "  from the vendor|r")
    Line("Gold needed", Money(row.cost))
    Line("Where", WHITE .. (o and o.where or "?") .. "|r")
    Line("Vendor price", Money(o and o.price) .. ((o and o.stack or 1) > 1 and string_format(GREY .. "  per %d|r", o.stack) or ""))
    if o and o.limited then Note("Limited stock: " .. o.limited .. " at a time; the buy is never more.", ORANGE) end
    if row.placeText then
        -- the place filter (FRV-99): the cheapest vendor there, its numbers below
        Note(string_format("The cheapest of its vendors %s (%d of %d vendors that sell it are there).", row.placeText,
            row.placeVendors or 1, row.offers and #row.offers or 1))
    elseif row.offers and #row.offers > 1 then
        Note(string_format("%d vendors sell it", #row.offers))
    end
    Line("List at", SellText(row) .. GREY .. "  now, 8h|r")
    if row.usual then Line("Usual price", Money(row.usual) .. GREY .. "  median daily low, last week|r") end
    Line("Sells", string_format("about %d%% in 8h", pct))
    Line("Expected profit", P1g(row.expected))
    Line("Worst case", P1g(row.worst) .. GREY .. "  nothing sells in 8h: listed again at 85%|r")
    Line("Profit per unit", P1g(row.unitProfit))
    Line("Min. price", Money(row.minSell) .. GREY .. "  break-even|r" .. DepNote(row))
    Header("Why")
    Note("As many units as a Vendor pick would buy: one 8h listing of its buyers less what you list, within your share "
        .. "of C/24h (settings), at most 20% of the units others list, none with over 7 days of stock listed by others.")
    Header("Market")
    MarketLines(row)
end

-- The Flip tab's row tooltip (FRV-135, FRV-279): what to do, then why (the usual price and its two parts, the price now,
-- the ladder's cheap levels and the wall, what stays under the list price, the buyers and the batch, the units listed),
-- the backtest's line of its strategy and kind, the market
local function FlipTooltip(row)
    if row.kind == "vendor" then return VendorTooltip(row) end -- a Vendor flip (FRV-327)
    local dip = row.kind == "dip"
    local pct = function(x) return math_floor((x or 0) * 100 + 0.5) end
    local kind = row.st and row.st.commodity and "commodity" or "item"
    Header(row.strategy or "Flip")
    Line("Buy", string_format("%s up to %s", Count(row.units), Money(row.top)))
    Line("Gold needed", Money(row.cost))
    if dip then
        Line("List at", Money(row.sell) .. GREY .. string_format("  once the price is back (95%% of usual), estimated %dh|r", row.hours or 0))
        Line("Back at it", string_format("%d%% within 8h, %d%% within a day, %d%% within 2 days", pct(row.p8), pct(row.p24), pct(row.p48)))
    else
        -- the cheapest listing of others that stays after the buy (FRV-172: the list price is just under it)
        Line("List at", Money(row.sell) .. GREY .. "  now, 8h;  " .. FM.FlipNextText(row) .. "|r")
        -- why it lists under the cheapest listing that stays: the cap (a Buy-out: or the Dip's target)
        local capText = FM.FlipCapText and FM.FlipCapText(row)
        if capText then Note(capText) end
        -- a buy over one listing (a Buy-out, FRV-279): the share of one listing, the rest at half the list price
        if row.batch and row.units > row.batch then
            Line("Sells", string_format("about %d%% of one listing (%s) in 8h; the rest counts at half the list price",
                pct(row.chance), Count(row.batch)))
        else
            Line("Sells", string_format("about %d%% in 8h", pct(row.chance)))
        end
    end
    Line("Expected profit", P1g(row.expected))
    Line("Worst case", P1g(row.worst) .. GREY .. (dip and "  the price does not come back: sold near today's"
        or "  nothing sells in 8h: listed again at 85%") .. "|r")
    Line("Min. price", Money(row.minSell) .. GREY .. "  break-even of your buy|r" .. DepNote(row))
    Header("Why")
    Line("Usual price", Money(row.usual) .. GREY .. "  the lower of 72h " .. Money(row.u72) .. GREY .. " and 8 days "
        .. (row.u8d and Money(row.u8d) or "?") .. "|r")
    local inDip = row.kind ~= "under" -- a Buy-out and a Dip: the whole market under its usual price
    local now = inDip and row.rp or row.top
    if now and row.usual and row.usual > 0 then
        Line(inDip and "Price now" or "Cheap units", Money(now) .. GREY .. string_format("  %d%% under usual%s|r",
            pct(1 - now / row.usual), inDip and "" or string_format(", the wall at %s", FM.FormatMoney(row.wall or 0))))
    end
    -- a commodity's shallow Dip (FRV-319): what makes it one
    if row.shallow then
        Note("A shallow dip: a commodity over 75% of its usual price. Its units up to 82% of usual are bought, only after a day at the usual price and for 5g at most.")
    end
    -- what stays of others under the list price (FRV-279): none for a Buy-out, a Dip's depth with its hours of buyers
    if row.kind == "buyout" then
        Line("Under your price", string_format("none of others: all %s are bought", Count(row.units)))
    elseif dip then
        Line("Under your price", string_format("%s of others (about %dh of buyers)", Count(row.depth or 0),
            math_floor((row.depthHours or 0) + 0.5)))
    end
    Line("Buyers", string_format("%s a day; one listing sells %s", Count(row.buyers or 0), Count(row.batch or 0)))
    Line("Listed", string_format("%s by others; 2 days of buyers are %s", Count(row.listed or 0), Count(2 * (row.buyers or 0))))
    local bt = FM.FLIP.BACKTEST[row.kind] and FM.FLIP.BACKTEST[row.kind][kind]
    if row.shallow then bt = FM.FLIP.BACKTEST.shallow[kind] end -- a shallow Dip's own line (FRV-319)
    if bt then
        Header("Backtest")
        Line(string_format("%s, %s", row.shallow and "Dip over 75% of usual" or row.strategy,
            kind == "commodity" and "commodities" or "items"), string_format(
            "%d%% of the rows gained, %+d%% on the gold; strict count %d%%, %+d%%", bt[1], bt[2], bt[3], bt[4]))
    end
    Header("Market")
    MarketLines(row)
    if row.today then Line("Today", Money(row.today)) end
    local stale, _, at = FM.FlipStale(row)
    if stale and at then
        Note(string_format("Prices from %s: %s. A click searches the AH; a new scan brings the row back.", date("%H:%M", at),
            dip and "a dip's buy was still there an hour on in half the backtest's rows"
            or "the cheap units of a flip listed now were gone within the hour in 86% of the backtest's rows"), ORANGE)
    else
        Note("Cheap listings go fast: the deep scan saw them minutes ago. A click searches the AH; a Flip pick waits for such a search to confirm it.", ORANGE)
    end
end

-- pick.reasons: { "h", text } heading, { "l", label, value } line, { "n", text, color } note, { "p", label } the Make
-- line of a craft pick, written now from what you crafted since its plan (FRV-104: "20 / 51")
local function PickTooltip(pick)
    Note((KIND_LABEL[PickKind(pick)] or pick.kind) .. GREY .. string_format("  pick #%d", pick.rank or 0) .. "|r", WHITE)
    for _, r in ipairs(pick.reasons or {}) do
        if r[1] == "h" then
            Header(r[2])
        elseif r[1] == "l" then
            Line(r[2], r[3])
        elseif r[1] == "p" then
            Line(r[2], FM.PickMakeText and FM.PickMakeText(pick) or "?")
        elseif r[1] == "i" then
            Item("  ", r[2], r[3], r[4], r[5])
        else
            Note(r[2], r[3])
        end
    end
end

-- A Farm row (1.86): how sure it is (FRV-299), one line per part of a kill with its source, which add up to Per kill
-- (each drop as rate x value; a drop the market's depth cuts, FRV-297, says so under it and counts what sells), then
-- per kill x kills per hour = gold per hour, why that pace (FRV-298) and the value without the depth ("On paper"); a
-- dungeon row (FRV-303) has a grey line in place of the rate
local function FarmTooltip(r)
    TT:AddLine(r.mobName or "?", 1, 0.82, 0)
    Note(string_format("Level %s%s, %s%s", FarmLevel(r), r.elite and " elite" or "", r.zone or "?",
        r.x and string_format(" (%.1f, %.1f)", r.x, r.y) or r.dungeon and " (dungeon)" or ""), LABEL)
    -- how sure, and for a guess every part that is an estimate
    if r.sure == "yours" then
        Line("Sure", GREEN .. "yours|r" .. GREY .. "  drops and coins from 20+ of your own kills|r")
    elseif r.sure == "rates" then
        Line("Sure", WHITE .. "rates|r" .. GREY .. "  Wowhead's drop rates (Questie), coins and other loot from your average at this level|r")
    else
        local why = {}
        if r.dropSource ~= "your kills" and r.dropSource ~= "Questie" then why[#why + 1] = "no drop rates" end
        if r.dropSource ~= "your kills" and not r.lootKills then why[#why + 1] = "no average of your loot at this level" end
        if r.noRate then
            why[#why + 1] = "a dungeon's mob, no rate per hour"
        elseif not r.paceOwn then
            why[#why + 1] = "the default kills per hour"
        end
        if r.skinSource == "known skin" then why[#why + 1] = "the leather it is known for, until 5 skins of yours" end
        if (r.noBuyers or 0) > 0 then why[#why + 1] = string_format("%d without a buyers figure", r.noBuyers) end
        if (r.cutParts or 0) > 0 then why[#why + 1] = string_format("%d cut by the market's depth", r.cutParts) end
        Line("Sure", GREY .. "guess  " .. table.concat(why, ", ") .. "|r")
    end
    -- under a part the depth cut: what the AH buys a day and what one session brings
    local function DepthNote(p)
        if p.cut then
            Note(string_format("      the AH buys about %s a day, %d hours of farming bring %s", Count(p.perDay),
                FM.FARM_SESSION_HOURS or 2, Count(p.units)))
        end
    end
    Header("Per kill (values after the 5% cut)")
    if (r.coins or 0) > 0 or r.coinsSource then
        Line("Coins", Money(r.coins) .. GREY .. "  " .. (r.coinsSource == "your kills" and string_format("your %d kills", r.kills or 0)
            or string_format("your average at this level, %d corpses", r.lootKills or 0)) .. "|r")
    end
    if r.lootKills then
        Line("Other loot", Money(r.loot) .. GREY .. "  your average at this level, every item but the drops Questie rates|r")
        if (r.lootCut or 0) > 0 then
            -- the market's depth cut some of its items (FRV-297): what the AH would pay for all of them
            Note(string_format("      %d of its items bring more than the AH buys, the rest at the vendor's price; on paper ",
                r.lootCut) .. Money(r.lootPaper) .. GREY)
        end
    end
    local rest, restN = 0, 0
    for i, p in ipairs(r.parts or {}) do
        if i > 10 then
            rest, restN = rest + p.per, restN + 1
        else
            TT:AddLine(string_format("  %s%s%s|r  %s%.1f%% x |r%s%s = |r%s", IconText(p.key), WHITE, Name(p.key), GREY, p.rate * 100,
                Money(p.value), GREY, Money(p.per)), 1, 1, 1, true)
            DepthNote(p)
        end
    end
    if restN > 0 then TT:AddLine(string_format("  %s%d more drops = |r%s", GREY, restN, Money(rest)), 1, 1, 1, true) end
    if (r.skin or 0) > 0 then
        -- FRV-300: a beast known for its leather counts one unit of it a skin until 5 skins of yours
        local source = r.skinSource == "known skin" and "known for it, one unit a skin" or (r.skinSource or "")
        Line("Skin", Money(r.skin) .. GREY .. "  " .. (r.skinKey and (Name(r.skinKey) .. ", ") or "") .. source .. "|r")
        for _, p in ipairs(r.skinParts or {}) do DepthNote(p) end
    end
    Line("Per kill", Money(r.perKill))
    if r.noRate then
        -- a dungeon row (FRV-303): no kills per hour, so no gold per hour
        TT:AddLine(" ")
        Note("A dungeon row has no rate per hour: what you can kill alone and how a group shares the loot is yours to judge.")
        TT:AddLine(" ")
        Note("Drop rates: Questie (Wowhead data), replaced by your own after 20 kills. Prices: the last deep scan.")
        return
    end
    Header("Per hour")
    Line("Gold per hour", Money(r.perKill) .. GREY .. string_format(" x %.0f kills = |r", r.kph or 0) .. Money(r.gph, GREEN))
    local pace
    if r.elite then
        pace = r.paceOwn and "your pace on elites" or "an elite's, until 30 minutes of your elite kills"
    else
        pace = r.paceOwn and "your pace" or "default, until 30 minutes of your farming"
    end
    if r.spawnCapped then pace = pace .. string_format(", limited by %d spawn points", r.spawns or 0) end
    Line("Kills per hour", string_format("%.0f", r.kph or 0) .. GREY .. "  " .. pace .. "|r")
    -- the market's depth cut a part: the row's value without it
    if r.paperGph and r.paperGph - (r.gph or 0) >= 0.5 then
        Line("On paper", Money(r.paperGph) .. GREY .. " per hour, every unit at the AH price|r")
    end
    TT:AddLine(" ")
    Note("Drop rates: Questie (Wowhead data), replaced by your own after 20 kills. Prices: the last deep scan; an AH good counts at its price for a quarter of its buyers a day, the rest of what 2 hours bring at the vendor's price.")
end

-- Why a row is (not) in the Picks tab
local function PickStatus(row)
    local trade = FM.trade
    if not (trade and trade.pickRank) then return end
    local rank = trade.pickRank[row.key]
    local reason = trade.pickWhy and trade.pickWhy[row.key]
    if not rank and not reason then return end
    Header("Picks")
    if row.craft and LevelFor(row.key) then
        -- the green arrow on Learn, on the recipe's own row only (a Flip row of the same item keeps its rank): the
        -- reason without its own "one of the best ..." ending
        local need = reason and reason:gsub(", one of the best recipes to level for$", "")
        Note(LEVEL_ICON .. " One of the best recipes to level for: the picks would take it once you can learn it"
            .. (need and (" (" .. need .. ")") or "") .. ".", GREEN)
    elseif rank then
        Note(string_format("In the picks (#%d, %s)", rank, trade.pickExtra and trade.pickExtra[row.key] and "also good, but out of scope"
            or "in the plan"), GREEN)
    else
        Note("Not in the picks: " .. reason, ORANGE)
    end
end

-- The tab a row's numbers come from and that row: a favorite stands for its best use (tab: the row's tab, the
-- current one when nil)
local function RowSource(row, tab)
    tab = tab or CurrentTab()
    if tab.favs or tab.watch then -- a watch's row too (FRV-146): Favorites' rows
        if row.src and row.use then return TAB_BY_ID[row.use], row.src end
        return nil, row
    end
    -- a Database row (FRV-77): the item's best use among Craft, Flip and Learn as Favorites finds it, so Snipe
    -- and Ctrl+click (its recipe) work as there; an item in none of them has neither
    if tab.database then
        local best = type(row.key) == "string" and KeptRows(FM.trade, { [row.key] = true })[1]
        if best and best.src and best.use then return TAB_BY_ID[best.use], best.src end
        return nil, row
    end
    return tab, row
end

-- What the plan shown still gives a pick of one item (FM.PickBuysLeft; a material listed twice summed up)
local function LeftOf(pick, key)
    local n = 0
    for _, b in ipairs(FM.PickBuysLeft and FM.PickBuysLeft(pick) or {}) do
        if b.key == key then n = n + (b.ah or 0) end
    end
    return n
end

-- An item the sniper already buys for other picks of the plan shown (review round 1 of PR 73): its count holds the
-- sniper's purchases for them, and FM.PickBuysLeft hands every purchase since the plan out over the plan's picks in
-- their order, not to the pick the sniper bought it for. So a pick added to such an item gets back what the plan gave
-- it of the sniper's purchases for the traced picks: the least of what the plan gave it (bought: its plan's units
-- less FM.PickBuysLeft), what the sniper bought for the traced picks of this plan (FM.SnipeTrace's sent less left)
-- and what the plan still gives those picks beyond what the sniper holds for them, in sum (LeftOf less left of each,
-- review round 3: a traced pick that holds more than it needs, one that got units back by an earlier click or whose
-- material was bought by hand, lowers the sum, else a third pick got the same units back again). Picks 1 and 2 of 11
-- each, pick 2 sent first and 8 bought by the sniper: the plan gives pick 1 the 8 (3 left), pick 2 its 11; pick 1
-- adds 3 + min(8, 8, 11 - 3) = 11, 14 left to buy for the two, as their steps lines say. Review round 2: never below
-- the pick's own units (a traced pick that holds more than it needs keeps it; a purchase by hand follows at once since
-- FRV-189, FM.SnipeFollowShown), and
-- a trace kept under its plan's units by purchases still in the mail (Capped) gives nothing, since the sniper bought
-- nothing for it under this plan. 0 for an item without a traced pick of this plan of this character, and when this pick is traced
-- already (the sniper's own rules then: nothing added, or its units replaced)
local function TracedBought(pick, key, at, bought)
    if bought <= 0 or not (at and FM.SnipeTrace and FM.IsSniped and FM.IsSniped(key)) then return 0 end
    local trace = FM.SnipeTrace(key)
    if not trace then return 0 end
    for _, e in ipairs(trace) do
        if e.mine and e.pick == pick.key then return 0 end
    end
    local byKey = {}
    for _, p in ipairs(FM.trade and FM.trade.picks or {}) do
        if type(p) == "table" and p.key and not byKey[p.key] then byKey[p.key] = p end
    end
    local sniper, beyond = 0, 0
    for _, e in ipairs(trace) do
        local q = e.mine and e.at == at and byKey[e.pick]
        if q then
            local left = tonumber(e.left) or 0
            sniper = sniper + math_max(0, (tonumber(e.sent) or left) - left)
            beyond = beyond + LeftOf(q, key) - left
        end
    end
    return math_max(0, math_min(bought, sniper, beyond))
end

-- What Shift-click and the menu's Snipe entry send to the sniper (FRV-44): a pick every AH purchase of its plan,
-- each at its "up to" price with what is still to buy of it (FRV-185, FM.PickBuysLeft: its plan's units less what was
-- bought for the pick since the plan, by hand or by the sniper, shared with the other picks in plan order as the buy
-- step counts it; a purchase bought in full is left out; vendor purchases stay out), a craft's or recipe's main
-- material at its max buy price, a flip its units at its buy-up-to price. Returns { { key, price, units }, ... } (the
-- biggest spend first), the row it is for, for a pick its trace { pick, at } (FRV-143: the sniper remembers the pick
-- and its plan), and "left" when a pick sends less than its plan's units; nil where there is nothing to snipe, with
-- the row and "bought" for a pick whose AH purchases were all bought since the plan, with the row and "auction" when
-- all it would snipe is sold per auction (FRV-192: the sniper takes stackable items only, so such an item is never
-- offered; a pick with both kinds sends its stackable ones). mode: "add" (the default; an item
-- already sniped for other picks of the plan: TracedBought) or "restart" (Shift+right-click: the item's count starts
-- again with this pick alone, so only its own units count)
local function SnipeTargets(row, mode)
    row = row.stepsOf or row -- a pick's second line (its steps) belongs to the pick above
    local tab
    tab, row = RowSource(row)
    -- an Upgrades row is one gear listing: never the commodity sniper (FRV-203; its own buy window, FRV-204); a Sell
    -- row is what you hold (FRV-50), an Auctions row what you list (FRV-136)
    if not tab or tab.upgrades or tab.sell or tab.auctions then return nil end
    local list, status, perAuction = {}, nil, false
    -- an item sold per auction (stack size 1); one the client has not loaded yet ("unknown", its data asked for) stays
    -- in, the sniper still refuses it safely
    local function auctioned(key)
        return type(key) == "string" and FM.SnipeKind ~= nil and FM.SnipeKind(key) == "item"
    end
    local function add(key, price, units)
        if type(key) ~= "string" or type(price) ~= "number" or price < 1 then return end
        if auctioned(key) then
            perAuction = true
            return
        end
        list[#list + 1] = { key = key, price = math_floor(price), units = type(units) == "number" and units >= 1 and units or nil }
    end
    if tab.picks then
        if row.buys then
            local at = FM.trade and FM.trade.pickAt
            local buysLeft = FM.PickBuysLeft and FM.PickBuysLeft(row) or row.buys
            -- what the plan gave this pick of the purchases since the plan, per item (a material listed twice summed)
            local boughtOf = {}
            for i, b in ipairs(buysLeft) do
                local planned = row.buys[i] and row.buys[i].ah or b.ah or 0
                boughtOf[b.key] = (boughtOf[b.key] or 0) + math_max(0, planned - (b.ah or 0))
            end
            local adjusted = {}
            -- never a purchase with nothing left: without units the sniper would buy it without a limit; never more
            -- than the plan's units of an item (TracedBought gives back at most what the plan took off it)
            for i, b in ipairs(buysLeft) do
                local planned = row.buys[i] and row.buys[i].ah or b.ah or 0
                local units = b.ah or 0
                if mode ~= "restart" and not adjusted[b.key] then
                    adjusted[b.key] = true
                    units = units + TracedBought(row, b.key, at, boughtOf[b.key] or 0)
                end
                if auctioned(b.key) then
                    -- never sent (FRV-192): it counts neither as still to buy nor as bought
                    if units >= 1 then perAuction = true end
                else
                    if units < planned then status = "left" end
                    if units >= 1 then add(b.key, b.top, units) end
                end
            end
            if perAuction and not list[1] then return nil, row, nil, "auction" end
            if row.buys[1] and not list[1] then return nil, row, nil, "bought" end
        else
            add(row.mainKey, row.mainTop)
        end
    elseif tab.crafts or tab.learn then
        add(row.mainKey, row.maxMat)
    elseif tab.id == "flips" and row.kind ~= "vendor" then
        -- an AH flip; a Vendor flip (FRV-327) is bought from its vendor, never sniped on the AH
        add(row.key, row.top, row.units)
    end
    if not list[1] then
        if perAuction then return nil, row, nil, "auction" end
        return nil
    end
    local trace = tab.picks and FM.trade and FM.trade.pickAt and { pick = row.key, at = FM.trade.pickAt } or nil
    return list, row, trace, status
end

-- Whether every purchase of a pick is already sniped for it with the plan shown (FRV-143): a Shift+click adds nothing;
-- the second value: some of them are sniped at another price than this plan's, which the click sets (review round 4)
local function SnipedForPlan(targets, trace)
    if not (trace and FM.SnipeTrace) then return false end
    local repriced = false
    for _, t in ipairs(targets) do
        if not t.units then return false end
        local found = false
        for _, e in ipairs(FM.SnipeTrace(t.key) or {}) do
            -- only this character's entry of the pick (FRV-169): another character's is a pick of its own
            if e.mine and e.pick == trace.pick and e.at == trace.at then found = true end
        end
        if not found or not FM.IsSniped(t.key) then return false end
        local saved = FM.SnipeSaved(t.key)
        if saved and tonumber(saved.p) ~= t.price then repriced = true end
    end
    return true, repriced
end

-- A pick's tooltip, the sniper part (FRV-143): what of its AH purchases the sniper buys for it, still to buy; the same
-- pick sent by another character is its own line with that character's name (FRV-169)
local function PickSnipeLines(pick)
    if not (FM.SnipeTrace and pick.buys) then return end
    local at = FM.trade and FM.trade.pickAt
    local lines = {}
    for _, b in ipairs(pick.buys) do
        for _, e in ipairs(FM.IsSniped(b.key) and FM.SnipeTrace(b.key) or {}) do
            if e.pick == pick.key then
                lines[#lines + 1] = { b.key, e.left, e.mine and e.at ~= at, not e.mine and e.char or nil }
            end
        end
    end
    if not lines[1] then return end
    Header("Sniped for this pick")
    for _, l in ipairs(lines) do
        Line(Name(l[1]), (l[2] > 0 and (FM.FormatCount(l[2]) .. " still to buy") or "all bought")
            .. (l[3] and (GREY .. "  for an older plan|r") or "") .. (l[4] and (GREY .. "  sent by " .. l[4] .. "|r") or ""))
    end
end

-- "its 3 AH purchases", "144 Heavy Leather up to 2s 75c"; long (the row tooltip's hint, FRV-185): with the units of
-- each, "its 3 AH purchases: 31 Heavy Leather, 12 Thick Leather and 5 Salt"
local function SnipeLabel(targets, long)
    if #targets > 1 then
        local label = string_format("its %d AH purchases", #targets)
        if not long then return label end
        local parts = {}
        for i, t in ipairs(targets) do parts[i] = (t.units and (FM.FormatCount(t.units) .. " ") or "") .. Name(t.key) end
        return label .. ": " .. table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
    end
    local t = targets[1]
    return (t.units and (FM.FormatCount(t.units) .. " ") or "") .. Name(t.key) .. " up to " .. FM.FormatMoney(t.price)
end

-- A pick whose AH purchases were all bought since the plan (FRV-185): the click adds nothing and says so
local function NothingLeft(row)
    FM.Print("Nothing left to buy at the AH for " .. Name(row.key) .. ": its plan's AH purchases were bought since the plan, nothing added.")
end
FM.TableSnipeTargets, FM.TableSnipeLabel = SnipeTargets, SnipeLabel -- for the tests

-- mode (FRV-128): "add" (Shift+click, the menu's Snipe) adds the units to what each item already snipes and keeps
-- what was bought; "restart" (Shift+right-click) sets the limits to the units and starts the counts at 0. trace: a
-- pick and its plan (FRV-143): the sniper remembers it, the same pick of the same plan adds nothing
local function SnipeRow(targets, row, mode, trace)
    if #targets > 1 or trace then
        FM.SnipeFromPlan(Name(row.key), targets, row.mainKey, mode, trace)
    else
        FM.SnipeFromTable(targets[1].key, targets[1].price, targets[1].units, mode)
    end
end

-- A row's tooltip lines, the same for the hover tooltip and a sticky window (FRV-80): written into tip (GameTooltip
-- or a recorder); tab = the tab the row is from
local function RowTooltipLines(tip, tab, row)
    TT = tip
    if tab.farm then
        FarmTooltip(row)
        TT = GameTooltip
        return
    end
    if tab.upgrades then
        -- the tab's own lines (ui/Upgrades.lua); a sticky window gets the name first, the hover tooltip the item's own
        -- tooltip above them (ShowRowTooltip)
        FM.UpgradeTooltipLines(tip, row, tip ~= GameTooltip)
        TT = GameTooltip
        return
    end
    if tab.sell then
        FM.SellTooltipLines(tip, row) -- the Sell tab's own lines (FRV-50, ui/Sell.lua)
        TT = GameTooltip
        return
    end
    if tab.auctions then
        FM.AuctionsTooltipLines(tip, row) -- the Auctions tab's own lines (FRV-136, ui/Auctions.lua)
        TT = GameTooltip
        return
    end
    if tab.database then
        FM.DatabaseTooltipLines(tip, row) -- the Items tab's own lines (FRV-77, ui/Database.lua)
        TT = GameTooltip
        return
    end
    TT:AddLine(IconText(row.key) .. QualityColor(row.key) .. Name(row.key) .. "|r")
    local use, src = RowSource(row, tab)
    -- the Watchlist: the watch first (FRV-146, ui/Watch.lua), then the row as on Favorites
    if tab.watch and FM.WatchTooltipLines then FM.WatchTooltipLines(row, Header, Line) end
    if tab.favs or tab.watch then
        Note(row.use and ("Best use: " .. USE_SHORT[row.use] .. GREY .. "  (highest PPG of its tabs)|r") or
            "In no tab right now (no profitable craft or flip).", LABEL)
    end
    if not use then
        Header("Market")
        Line("Cheapest now", Money(row.sell))
        Line("On AH", OnAH(row))
    elseif use.id == "picks" then
        PickTooltip(src)
        PickSnipeLines(src)
    elseif use.id == "latest" then
        CraftTooltip(src, false)
    elseif use.id == "learn" then
        CraftTooltip(src, false)
        Header("Last 7 days")
        if src.p1g7 then
            Line("Sells for", Money(src.sell7) .. GREY .. "  usual price (median daily low)|r")
            Line("Materials", Money(src.cost7) .. GREY .. "  usual prices, vendor ones at the vendor|r")
            Line("PPG", P1g(src.p1g7))
        else
            Note("Not enough price history yet (3 days of the product and every AH material).")
        end
    elseif use.id == "flips" then
        FlipTooltip(src) -- a Vendor flip's too (FRV-327)
    end
    if use and (use.id == "latest" or use.id == "flips" or use.id == "learn") then PickStatus(src) end
    local have, sellable = FM.OwnedCount(row.key)
    -- what your other characters hold (FRV-11), under it: the item tooltip's "Also on" row
    local also = not tab.picks and FM.OtherCharsStock and FM.AlsoOnText and FM.AlsoOnText((FM.OtherCharsStock(row.key)))
    if (have and have > 0 or also) and not tab.picks then TT:AddLine(" ") end
    if have and have > 0 and not tab.picks then
        Line("You have", FM.FormatCount(have) .. GREY .. "  bags and bank" ..
            ((sellable or have) < have and string_format(", %s soulbound", FM.FormatCount(have - sellable)) or "") .. "|r")
    end
    if also then Line("Also on", also) end
    TT = GameTooltip
end

-- The click hints at the bottom of the hover tooltip, one per line (FRV-81); a sticky window shows none
local function RowHints(tab, row)
    GameTooltip:AddLine(" ")
    if tab.farm then
        GameTooltip:AddLine(row.dungeon and "Click: TomTom arrow to the dungeon's entrance" or "Click: TomTom arrow to the spawns",
            HINT_R, HINT_G, HINT_B, true)
        GameTooltip:AddLine("Shift+click: link the best drop to chat", HINT_R, HINT_G, HINT_B, true)
        GameTooltip:AddLine("Alt+click: make this tooltip sticky", HINT_R, HINT_G, HINT_B, true)
        return
    end
    if tab.upgrades then
        FM.UpgradeHints(GameTooltip, row) -- no snipe (FRV-203): buy at the AH (FRV-204), try it on (FRV-205)
        return
    end
    if tab.sell then
        FM.SellHints(GameTooltip, row) -- a click selects the row for the post bar (FRV-50)
        return
    end
    if tab.auctions then
        FM.AuctionsHints(GameTooltip, row) -- a click searches the item, no snipe (FRV-136)
        return
    end
    GameTooltip:AddLine("Click: search at the AH", HINT_R, HINT_G, HINT_B, true)
    -- at the AH, Shift+click snipes what the row buys there (a pick: every AH purchase of its plan)
    local targets, _, trace, status
    if FM.ahOpen then targets, _, trace, status = SnipeTargets(row) end
    local sniped, repriced
    if targets then sniped, repriced = SnipedForPlan(targets, trace) end
    if status == "bought" then
        GameTooltip:AddLine("Shift+click: nothing left to buy at the AH for this pick, adds nothing", HINT_R, HINT_G, HINT_B, true)
    elseif status == "auction" then
        -- all it buys at the AH is sold per auction (FRV-192): the click says so in the chat, grey as a hint that does nothing
        GameTooltip:AddLine("Shift+click: cannot snipe, sold per auction", 0.62, 0.62, 0.62, true)
    elseif sniped then
        GameTooltip:AddLine(repriced and "Shift+click: sniped for this plan, sets this plan's prices (adds no units)"
            or "Shift+click: already sniped for this plan, adds nothing", HINT_R, HINT_G, HINT_B, true)
        GameTooltip:AddLine("Shift+right-click: snipe it with Bought now from 0", HINT_R, HINT_G, HINT_B, true)
    elseif targets then
        -- the units it sends (FRV-185): a pick what is still to buy
        GameTooltip:AddLine("Shift+click: snipe " .. (status == "left" and "what is still to buy, " or "") .. SnipeLabel(targets, true)
            .. " (adds to what it already snipes)", HINT_R, HINT_G, HINT_B, true)
        GameTooltip:AddLine("Shift+right-click: snipe it with Bought now from 0", HINT_R, HINT_G, HINT_B, true)
    else
        GameTooltip:AddLine("Shift+click: link to chat", HINT_R, HINT_G, HINT_B, true)
    end
    -- a row whose recipe you know: Ctrl+click opens its profession window on it (FRV-132)
    local craftHint = FM.CraftHint and FM.CraftHint(RowSource(row.stepsOf or row, tab))
    if craftHint then GameTooltip:AddLine(craftHint, HINT_R, HINT_G, HINT_B, true) end
    GameTooltip:AddLine("Alt+click: make this tooltip sticky", HINT_R, HINT_G, HINT_B, true)
    GameTooltip:AddLine("Right-click for more options", HINT_R, HINT_G, HINT_B, true)
end
FM.TableRowHints = function(row) RowHints(CurrentTab(), row) end -- for the tests (FRV-192)

-- The flip picks you hid that the plan shown holds back (FRV-193, review round 1 of PR 79): the saved entries that still
-- count of the items its pass left out for them (FM.trade.pickHidden) or hidden since it was shown (a pick's hiddenNow);
-- an entry whose flip is a pick again (it buys at another price) is none. { { key, e = entry }, ... } by when hidden.
-- An FM field, not a local: the main chunk is at Lua 5.1's 200 locals
FM.TableHiddenFlips = function()
    local trade = FM.trade or {}
    local since = {}
    for _, p in ipairs(trade.picks or {}) do
        if type(p) == "table" and p.hiddenNow then since[p.key] = true end
    end
    local list = {}
    for key, e in pairs(FM.HiddenFlips and FM.HiddenFlips() or {}) do
        if (type(trade.pickHidden) == "table" and trade.pickHidden[key]) or since[key] then list[#list + 1] = { key = key, e = e } end
    end
    table_sort(list, function(a, b) return a.e.t < b.e.t end)
    return list
end

-- The Ignored list's rows (FRV-218): the items you ignored and the flip picks you hid that are not ignored too. An FM
-- field, not a local (the main chunk's 200 locals)
FM.IgnoredTabCount = function()
    local n = FM.ExcludedCount()
    for key in pairs(FM.HiddenFlips and FM.HiddenFlips() or {}) do
        if not FM.IsExcluded(key) then n = n + 1 end
    end
    return n
end

local function ShowRowTooltip(button)
    local row = button.row
    if not row then return end
    local tab = CurrentTab()
    if tab.upgrades then
        -- the item's own tooltip (Pawn's lines in it), the tab's lines, the hints; the worn item beside it with Shift
        FM.UpgradeRowTooltip(button, row, function() RowHints(tab, row) end)
        return
    end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    FM.RowTipWidth(GameTooltip) -- about a third of what it was (FRV-195)
    RowTooltipLines(GameTooltip, tab, row)
    RowHints(tab, row)
    GameTooltip:Show()
end

---------------------------------------------------------------- sticky row tooltips (FRV-80, ui/StickyTooltip.lua)

-- Records the lines the builders add, for a sticky window's own font strings (nil color: GameTooltip's default)
local Recorder = {}
Recorder.__index = Recorder

function Recorder:AddLine(text, r, g, b, wrap)
    self.lines[#self.lines + 1] = { text = text or "", r = r or 1, g = g or 0.82, b = b or 0, wrap = wrap and true or false }
end

function Recorder:ClearLines()
    self.lines = {}
end

local function RowLines(tab, row)
    local rec = setmetatable({ lines = {} }, Recorder)
    local ok, err = pcall(RowTooltipLines, rec, tab, row)
    TT = GameTooltip
    if not ok then rec:AddLine(RED .. "Error: " .. tostring(err) .. "|r", 1, 1, 1, true) end
    return rec.lines
end

-- One sticky window per item (a mob on Farm)
local function RowId(tab, row)
    if tab.farm then return "farm:" .. tostring(row.npc or row.mobName) end
    if tab.upgrades or tab.auctions then return row.id end -- one per item and suffix; one per auction (FRV-136)
    return row.key
end

---------------------------------------------------------------- actions

-- What a click searches at the AH: only what you would buy there (FRV-79, trade/Picks.lua FM.ShoppingList): a
-- pick its plan's AH purchases, a craft or recipe its AH materials (never the item), a flip, a vendor resell or
-- an item without a craft the item itself; an Upgrades or gear row (one variant of its item) with the name it shows,
-- its random suffix too ("Engraved Pauldrons of Power"), so Auctionator's exact search finds it (FRV-271)
local function ShoppingList(row)
    if CurrentTab().upgrades and type(row.key) == "string" then return { { key = row.key, name = row.name } } end
    -- a Database row (FRV-77): the item itself, whatever its best use
    if CurrentTab().database then return FM.ShoppingList("item", row) end
    local tab, src = RowSource(row.stepsOf or row)
    if tab and tab.picks then return FM.ShoppingList("pick", src) end
    if tab and (tab.crafts or tab.learn) and src.craft then return FM.ShoppingList("craft", src) end
    return FM.ShoppingList("item", src)
end

-- Searches the keys at the AH (FRV-47, FM.SearchAH in ui/AHButton.lua): Auctionator's shopping list when Auctionator is
-- loaded, else Blizzard's Buy list; away from the AH it says to open it. Returns how many items it searched
local function SearchKeys(keys)
    if not FM.ahOpen then
        FM.Print("Open the Auction House to search it.")
        return nil
    end
    local n, err = FM.SearchAH(keys)
    if not n then FM.PrintError("Failed to search the AH: " .. tostring(err)) end
    return n
end

local function SearchAtAH(row)
    local keys = ShoppingList(row)
    if FM.ahOpen and not keys[1] then
        FM.Print("Nothing to buy on the AH for " .. Name(row.key) .. ": what it needs comes from a vendor or your bags.")
        return
    end
    SearchKeys(keys)
end

-- Favorites' "Search all at the AH" (FRV-47): one search for every favorite, the items themselves (ignored ones are
-- not searched; the name filter does not narrow it)
local function SearchFavorites()
    local keys = {}
    for key, on in pairs(type(Settings().favorites) == "table" and Settings().favorites or {}) do
        if on and not FM.IsExcluded(key) then keys[#keys + 1] = key end
    end
    table_sort(keys)
    if FM.ahOpen and not keys[1] then
        FM.Print("No favorites yet: right-click a row in any tab > Favorize this item.")
        return
    end
    local n = SearchKeys(keys)
    if n then FM.Print("Searching your favorites at the AH:", FM.FormatCount(n)) end
end

-- Right-click menu of a row: plain actions; Snipe where Shift-click snipes (also away from the AH: the items wait
-- in the sniper), "Snipe at <price>" for an item with a Drops to watch (FRV-149); Track only where there is an NPC to
-- go to (a vendor that sells it, a trainer or vendor that teaches it), disabled without TomTom; on a pick with an
-- Amount input Reset amount (FRV-194, disabled while it has the plan's number); last, Show history (its own window:
-- FRV-76's price graph, FRV-52's history)
local function ShowRowMenu(button, row)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local key = row.key
    local targets, of, trace, status = SnipeTargets(row)
    local gear = CurrentTab().upgrades and true or false -- an Upgrades row: one gear listing (FRV-203)
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(gear and (row.name or Name(key)) or Name(key))
        -- at the AH: the buy window looks the listing up and buys it on your click (FRV-204); gear you own has none
        if gear and not row.owned and not row.notListed and FM.ahOpen and FM.UpgradeBuyOpen then
            root:CreateButton("Buy this listing", function() FM.UpgradeBuyOpen(row) end)
        end
        -- the Ignored list's row of a flip pick you hid (FRV-218): first, its hidden entry goes and Picks plans again
        if row.hiddenFlip and FM.UnhideFlipPick then
            root:CreateButton("Show this pick again", function()
                local shown = FM.UnhideFlipPick(key)
                FM.Print(Name(key) .. (shown and ": flip pick shown again, Picks plans with it." or ": it was not hidden any more."))
                FM.PlanPicks()
                FM.RefreshTable()
            end)
        end
        -- a pick whose amount you set, also from its steps line (FRV-188): first, out of the plan shown and the rest
        -- planned again; a later plan may choose it again by itself (Ignore keeps it out)
        local setPick = CurrentTab().picks and (row.stepsOf or row) or nil
        if setPick and setPick.amountSet and FM.RemoveSetPick then
            root:CreateButton("Remove from Picks", function()
                local ok, why = FM.RemoveSetPick(setPick.key)
                if not ok then FM.PrintError("Failed to remove " .. Name(setPick.key) .. " from Picks: " .. tostring(why) .. ".") end
            end)
        end
        -- an AH flip pick, also from its steps line (FRV-193): next, for a flip someone else bought first; it hides
        -- this flip only (trade/Picks.lua FM.HideFlipPick), the item is not ignored
        local flip = CurrentTab().picks and (row.stepsOf or row) or nil
        if flip and flip.kind == "flip" and FM.HideFlipPick then
            root:CreateButton("Hide this pick", function()
                local ok, why = FM.HideFlipPick(flip)
                if not ok then
                    FM.PrintError("Failed to hide the pick of " .. Name(flip.key) .. ": " .. tostring(why) .. ".")
                    return
                end
                FM.Print(Name(flip.key) .. ": flip pick hidden until its listings change.")
                flip.hiddenNow = true -- BuildRows leaves it out until the new plan is shown
                FM.PlanPicks() -- its gold goes to the next pick, as after Ignore
                FM.RefreshTable()
            end)
        end
        local favorite = FM.IsFavorite(key)
        root:CreateButton(favorite and "Unfavorize this item" or "Favorize this item", function()
            FM.SetFavorite(key, not favorite)
            FM.Print(Name(key) .. (favorite and " removed from the favorites." or " added to the favorites."))
            FM.RefreshTable()
        end)
        local ignored = FM.IsExcluded(key)
        root:CreateButton(ignored and "Stop ignoring this item" or "Ignore this item", function()
            FM.SetExcluded(key, not ignored)
            FM.Print(ignored and (Name(key) .. " is back in the marketplace.")
                or (Name(key) .. " ignored: hidden from the other tabs and the picks. Items > Ignored lists it."))
            FM.PlanPicks() -- picks plan the gold again without it
            FM.RefreshTable()
        end)
        if targets and FM.SnipeFromTable then
            root:CreateButton("Snipe " .. SnipeLabel(targets), function() SnipeRow(targets, of, "add", trace) end)
        elseif status == "bought" and FM.SnipeFromTable then
            -- a pick with everything bought (FRV-185): nothing to send
            local entry = root:CreateButton("Snipe: nothing left to buy", function() end)
            if entry.SetEnabled then entry:SetEnabled(false) end
        elseif status == "auction" and FM.SnipeFromTable then
            -- all it buys at the AH is sold per auction (FRV-192): the sniper would refuse it
            local entry = root:CreateButton("Snipe: sold per auction", function() end)
            if entry.SetEnabled then entry:SetEnabled(false) end
            if entry.SetTooltip then
                entry:SetTooltip(function(tooltip)
                    GameTooltip_SetTitle(tooltip, "Only stackable items (commodities) can be sniped. This one is sold per auction.")
                end)
            end
        end
        -- "Snipe at <price>" of an item with a Drops to watch, next to Snipe (FRV-149, trade/Watch.lua): that price as
        -- the sniper's buyout; only for an item the sniper takes
        local watchSnipe = FM.WatchSnipePrice and FM.WatchSnipePrice(key)
        if watchSnipe then
            root:CreateButton("Snipe at " .. FM.WatchMoney(watchSnipe), function() FM.WatchSnipe(key, watchSnipe) end)
        end
        -- a price watch of the item, after Snipe on every tab (FRV-145, ui/Watch.lua): its dialog
        if FM.WatchOpen and type(key) == "string" then
            root:CreateButton(FM.Watched(key) and "Edit price watch..." or "Watch item price...", function() FM.WatchOpen(key) end)
        end
        -- a Vendor flip or a vendor pick goes to its own vendor; in a place (FRV-99) only to a vendor there
        local own = row.offer
        local place, why
        if gear then
            -- gear from the AH: no vendor or trainer to walk to
        elseif row.placeOf then
            own = row.trackOffer
            if own then place, why = own, "buy" end
        else
            place, why = FM.TrackTarget(key, own)
        end
        if place then
            local who = place.npc or (why == "learn" and "the trainer" or "the vendor")
            local track = root:CreateButton("Track " .. who .. (why == "learn" and " (learn)" or ""), function() FM.TrackVendor(key, own) end)
            local tomtom = _G.TomTom
            if not (tomtom and tomtom.AddWaypoint) then
                track:SetEnabled(false)
                if track.SetTooltip then
                    track:SetTooltip(function(tooltip)
                        GameTooltip_SetTitle(tooltip, "Install TomTom to enable NPC tracking")
                    end)
                end
            end
        elseif not gear and FM.RecipeOnAH and FM.RecipeOnAH(key) then
            -- a pattern on the AH has no NPC to walk to: say where the recipe comes from instead
            root:CreateTitle("Recipe on AH", INFO_COLOR)
        end
        -- a pick whose amount can be set, also from its steps line (FRV-194): the plan's number back, as emptying the
        -- Amount input and pressing Enter does (ui/Table.lua is at Lua 5.1's 200 locals: no top-level helper)
        local pick = CurrentTab().picks and (row.stepsOf or row) or nil
        if pick and pick.amountEdit and FM.SetPickAmount then
            local reset = root:CreateButton("Reset amount", function()
                local ok, why = FM.SetPickAmount(pick.key, nil)
                if not ok then FM.PrintError("Failed to reset the amount of " .. Name(pick.key) .. ": " .. tostring(why) .. ".") end
            end)
            if not pick.amountSet then
                if reset.SetEnabled then reset:SetEnabled(false) end
                if reset.SetTooltip then
                    reset:SetTooltip(function(tooltip)
                        GameTooltip_SetTitle(tooltip, "It has the plan's number already")
                    end)
                end
            end
        end
        if FM.ShowPriceGraph then
            root:CreateButton("Show history", function() FM.ShowPriceGraph(key) end)
        end
    end)
end

local function OnRowClick(button, mouseButton)
    local row = button.row
    if not row then return end
    -- Alt+click: the row's tooltip as a window of its own (FRV-80), on every tab
    if mouseButton ~= "RightButton" and IsAltKeyDown and IsAltKeyDown() then
        local tab = CurrentTab()
        if FM.StickyOpen then
            GameTooltip:Hide()
            FM.StickyOpen(RowId(tab, row), tab.id, tab.label, RowLines(tab, row))
        end
        return
    end
    -- Sell (FRV-50): a click selects the row for the post bar (at the AH its price is checked), Shift+click links it,
    -- right-click the menu; no search, no snipe, no recipe. Auctions (FRV-136): the same, a click searches the item
    if CurrentTab().sell or CurrentTab().auctions then
        if mouseButton == "RightButton" then
            GameTooltip:Hide()
            ShowRowMenu(button, row)
        elseif IsShiftKeyDown and IsShiftKeyDown() then
            local link = ItemLink(row.key)
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        elseif CurrentTab().auctions then
            SearchAtAH(row)
        elseif FM.SellSelect then
            FM.SellSelect(row.key)
        end
        return
    end
    -- Ctrl+click: the row's recipe in its profession window, a pick's crafts in the count box (FRV-132, ui/OpenRecipe.lua);
    -- a row without a craft you know says why
    if mouseButton ~= "RightButton" and IsControlKeyDown and IsControlKeyDown() then
        -- Upgrades: the item in the Dressing Room (FRV-205), no chat line
        if CurrentTab().upgrades then
            if FM.UpgradeTryOn then FM.UpgradeTryOn(row) end
            return
        end
        if FM.CraftTarget then
            local target, why = FM.CraftTarget(RowSource(row.stepsOf or row))
            if target then
                FM.OpenRecipe(target)
            else
                local key = (row.stepsOf or row).key
                local name = not CurrentTab().farm and type(key) == "string" and Name(key) or nil
                FM.PrintError("Failed to open a recipe" .. (name and (" for " .. name) or "") .. ": " .. tostring(why) .. ".")
            end
        end
        return
    end
    if CurrentTab().farm then
        if IsShiftKeyDown and IsShiftKeyDown() then
            local link = ItemLink(row.key)
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        elseif mouseButton ~= "RightButton" then
            FM.FarmWaypoint(row)
        end
        return
    end
    if CurrentTab().upgrades then
        -- a gear listing (FRV-203): never the sniper; at the AH Shift+click finds it and offers it to buy (FRV-204),
        -- away from it links the item with its suffix in the chat
        if mouseButton == "RightButton" then
            GameTooltip:Hide()
            ShowRowMenu(button, row)
        elseif IsShiftKeyDown and IsShiftKeyDown() then
            -- an item of the Gear view not listed (FRV-207): nothing to buy, the link goes to the chat
            if FM.ahOpen and FM.UpgradeBuyOpen and not row.notListed then
                GameTooltip:Hide()
                FM.UpgradeBuyOpen(row)
            elseif type(row.link) == "string" and ChatEdit_InsertLink then
                ChatEdit_InsertLink(row.link)
            end
        else
            SearchAtAH(row)
        end
        return
    end
    local shift = IsShiftKeyDown and IsShiftKeyDown()
    -- AH open: Shift+click snipes what the row buys at the AH at the table's prices (a pick: all its AH purchases),
    -- adding to what each item already snipes; Shift+right-click the same with the counts from 0 (FRV-128)
    local targets, of, trace, status
    if shift and FM.ahOpen and FM.SnipeFromTable then
        targets, of, trace, status = SnipeTargets(row, mouseButton == "RightButton" and "restart" or "add")
    end
    -- a pick with everything bought since the plan (FRV-185): both clicks add nothing and say so
    if status == "bought" then
        NothingLeft(of)
        return
    end
    -- all it buys at the AH is sold per auction (FRV-192): both clicks add nothing and say why
    if status == "auction" then
        FM.Print("Nothing to snipe for " .. Name(of.key) .. ": what it buys at the AH is sold per auction, only stackable"
            .. " items (commodities) can be sniped. Nothing added.")
        return
    end
    if mouseButton == "RightButton" then
        GameTooltip:Hide()
        if targets then
            SnipeRow(targets, of, "restart", trace)
        else
            ShowRowMenu(button, row)
        end
        return
    end
    if shift then
        if targets then
            SnipeRow(targets, of, "add", trace)
            return
        end
        local link = ItemLink(row.key)
        if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        return
    end
    SearchAtAH(row)
end
FM.TableRowClick = OnRowClick -- for the tests

---------------------------------------------------------------- frame

local function Text(parent, font, point, x, y, relative, relPoint)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint(point, relative or parent, relPoint or point, x or 0, y or 0)
    return fs
end

local function Button(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(label)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- A checkbox with its text first, like the boxes ("Invest [95]", FRV-89): the label, then the box right of it; a
-- click on the text toggles it too. Place it by its label (c.label:SetPoint), the box follows
function FM.TextCheck(parent, label, font)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(22, 22)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetText(label)
    c.label = fs
    c:SetPoint("LEFT", fs, "RIGHT", 2, 0)
    local function Fit()
        local width = fs:GetStringWidth()
        if type(width) ~= "number" or width <= 0 then width = #(fs:GetText() or "") * 7 end
        c:SetHitRectInsets(-math.ceil(width) - 2, 0, 0, 0)
    end
    Fit()
    c.Fit = Fit
    -- greyed out with its text while disabled
    hooksecurefunc(c, "SetEnabled", function(self, on)
        local v = on and 1 or 0.5
        fs:SetTextColor(v, v, v)
    end)
    return c
end

-- Filter row of Picks, Craft, Learn and Farm (FRV-298): "Filters" right of the search box (FRV-89) where the tab has
-- filters for the dialog, Rarities right of it on Picks, Craft, Flip and Learn (FRV-278, FRV-290; on Flip right of the
-- search box), then the tab's own row filters (FRV-326, ui/Filters.lua: Craft's Is profitable and Skill up, Learn's Is
-- profitable, Flip's Exclude dip / vendor / AH flips), then Continent and Zone on Picks and Flip; the profession
-- dropdown and the other buttons line up from Refresh to the left, so nothing floats in the middle
local function LayoutFilters(f, tab)
    f.filtersButton:ClearAllPoints()
    f.filtersButton:SetPoint("LEFT", f.search, "RIGHT", 12, 0)
    -- Items: its list's dropdown right of the search box (FRV-328), the rest of the row right of it
    local left = f.search
    if f.itemsList then
        f.itemsList:ClearAllPoints()
        f.itemsList:SetPoint("LEFT", f.search, "RIGHT", 12, 0)
        if f.itemsList:IsShown() then left = f.itemsList end
    end
    -- Favorites has no filters: its search button takes their place
    f.searchAll:ClearAllPoints()
    f.searchAll:SetPoint("LEFT", left, "RIGHT", 12, 0)
    f.rarities:ClearAllPoints()
    if f.filtersButton:IsShown() then
        f.rarities:SetPoint("LEFT", f.filtersButton, "RIGHT", 8, 0)
    else
        f.rarities:SetPoint("LEFT", left, "RIGHT", 14, 0)
    end
    -- the tab's row filters right of Rarities (FRV-326)
    local last = FM.FilterRowLayout and FM.FilterRowLayout(f, tab and tab.id, f.rarities:IsShown() and f.rarities or nil)
    -- Continent and Zone (FRV-99): right of the row filters, else of Rarities, on Picks and Flip
    f.continent:ClearAllPoints()
    if last or f.rarities:IsShown() then
        f.continent:SetPoint("LEFT", last or f.rarities, "RIGHT", 12, 0)
    else
        f.continent:SetPoint("LEFT", f.search, "RIGHT", 14, 0)
    end
    f.zone:ClearAllPoints()
    f.zone:SetPoint("LEFT", f.continent, "RIGHT", 6, 0)
    -- Flip: they share what its three checkboxes leave of the row up to Refresh, narrower than on Picks when they must
    local cw, zw = 120, 130
    local right, left = last and f.continent:IsShown() and last:GetRight(), f.refresh:GetLeft()
    if type(right) == "number" and type(left) == "number" and not FM.IsSecret(right) and not FM.IsSecret(left) then
        local room = math_floor(left - right - 12 - 6 - 10)
        if room < cw + zw then
            cw = math_max(80, math_floor(room * 120 / 250))
            zw = math_max(80, room - cw)
        end
    end
    f.continent:SetWidth(cw)
    f.zone:SetWidth(zw)
    if f.prof:IsShown() then
        f.prof:ClearAllPoints()
        f.prof:SetPoint("RIGHT", f.refresh, "LEFT", -10, 0)
    end
    -- Upgrades: Level, Rarities, Slots, Spec, Upgrade, BIS, Owned right of the search box (ui/Upgrades.lua)
    if FM.UpgradesLayoutFilters then FM.UpgradesLayoutFilters(f) end
    -- Database: Level right of Rarities (FRV-77, ui/Database.lua)
    if FM.DatabaseLayoutFilters then FM.DatabaseLayoutFilters(f) end
end

local Render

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
    frame.headerLine:ClearAllPoints()
    frame.headerLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, TOP + 1 - shift)
    frame.headerLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, TOP + 1 - shift)
    for i, header in ipairs(frame.headers) do
        local col = i <= shown and columns[i] or nil
        if col then
            local width = ShownWidth(tab, i)
            local level, order
            for k, l in ipairs(levels) do
                if l.col == i then level, order = l, k end
            end
            local x = ColumnX(columns, i)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", frame, "TOPLEFT", x, TOP + 24 - shift)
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
    for r, button in ipairs(frame.rows) do
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, TOP - shift - (r - 1) * ROW_H)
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
        for i, row in ipairs(rowsCache or {}) do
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
        text = text .. (FM.GearViewFooter and FM.GearViewFooter(rowsCache, short) or "")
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

-- The plan's budget (FRV-95): "75% of your gold = 12g 40s", "20g (set manually)", "16g 53s (20g set manually, capped
-- at your gold)"; short (the summary line): "16g 53s (capped at your gold)" (at 90% of it until 1.75, FRV-250). Both checked (FRV-126):
-- "12g 40s: 75% of your gold = 12g 40s and 20g set manually, the smaller one"; short "12g 40s (75% and 20g, the smaller)"
local function BudgetText(funds, short)
    if funds.mode == "both" then
        local larger = funds.logic == "either"
        local join, which = larger and "or" or "and", larger and "larger" or "smaller"
        if short then
            return string_format("%s (%d%% %s %s, the %s)", Money(funds.budget), funds.pct or 0, join, Money(funds.amount), which)
        end
        return string_format("%s: %d%% of your gold = %s %s %s set manually%s, the %s one", Money(funds.budget), funds.pct or 0,
            Money(funds.pctBudget), join, Money(funds.amount),
            (funds.manualBudget or 0) < (funds.amount or 0) and (" (capped at " .. Money(funds.manualBudget) .. ")") or "", which)
    end
    if funds.mode == "manual" then
        if funds.capped then
            if short then return Money(funds.budget) .. " (capped at your gold)" end
            return Money(funds.budget) .. " (" .. Money(funds.amount) .. " set manually, capped at your gold)"
        end
        return Money(funds.budget) .. " (set manually)"
    end
    return string_format("%d%% of your gold = %s", funds.pct or 0, Money(funds.budget))
end

-- Whose gold the plan counts (FRV-36): "16g 53s", "412g (3 characters)"
local function GoldText(funds)
    local n = funds.chars and #funds.chars or 1
    return Money(funds.gold) .. ((funds.all and n > 1) and string_format(" (%d characters)", n) or "")
end

-- Why the plan has fewer picks than "Picks [Y]" (FRV-133, trade.pickShort from trade/Picks.lua)
local SHORT_TEXT = { earn = "nothing else earns enough after these", budget = "the budget ends here",
    none = "no other candidate" }
local SHORT_TIP = {
    earn = "The plan is greedy: each next pick is judged after the picks before it took their materials (your stock, the cheaper AH units) and gold. Every good candidate left is no pick then; its row under \"Also good, but out of scope\" says why.",
    budget = "The plan's gold is used up, or every good candidate left needs more than the share it would get.",
    none = "No other candidate is a pick with these parameters.",
}

-- A dynamic count (FRV-268, trade.pickDynamic): why the plan has this many picks (trade.pickCountWhy from
-- FM.PicksCount, or FRV-133's codes when the plan itself found fewer than the count), the line's text and its tooltip;
-- the Picks input's tooltip while it is greyed. On FM: this file's main chunk and the window's function are at Lua's
-- limit of 200 locals
FM.PICKS_COUNT_UI = {
    text = { all = "every good candidate is in", gold = "they use the budget", small = "one more would add under 5%",
        spread = "spread, not all into one pick", most = "the most a plan has" },
    tip = {
        all = "Every candidate that is a pick with these parameters is in the plan.",
        gold = "These picks take the plan's gold. One more pick would only take gold from them: the plan would not earn more.",
        small = "Gold is left, but the next candidate would add under 5% of the plan's expected profit: too small for a place. It is listed under \"Also good, but out of scope\".",
        spread = "One pick could take most of the budget. The gold is spread over up to 3 picks while the others earn about half as much per gold or more: no single item decides the plan.",
        most = "A plan has at most 12 picks.",
    },
    slotsTip = { "Picks count is currently set dynamically.", "Disable dynamic picks count in settings (Picks tab)",
        "to be able to set it manually." },
}
-- The line's and the tooltip's text for a reason code (nil: none to name)
function FM.PICKS_COUNT_UI.Text(why, n)
    if why == "gold" and n == 1 then return "it uses the budget" end
    return FM.PICKS_COUNT_UI.text[why] or SHORT_TEXT[why]
end
function FM.PICKS_COUNT_UI.Tip(why)
    return FM.PICKS_COUNT_UI.tip[why] or SHORT_TIP[why]
end
-- The Picks input's tooltip kind (FM.TableTip): "hover" while the count is dynamic (its three lines, no Shift: it is
-- greyed), else "shift" with its own tooltip
function FM.PICKS_COUNT_UI.Kind()
    return FM.PicksDynamic and FM.PicksDynamic() and "hover" or "shift"
end
FM.TablePicksTipKind = FM.PICKS_COUNT_UI.Kind -- for the tests
-- FRV-282: the picks of the plan before that this plan dropped (trade.pickLeft): how many, and why in one line for the
-- summary's tooltip: "1 pick left the plan: Scroll: Sthenic Lunate, its cheap listings are gone: ...", "3 picks left
-- the plan: <their reason>", or "each for its own reason" (the lines under it name them)
function FM.PICKS_COUNT_UI.Left(trade)
    local left = type(trade) == "table" and type(trade.pickLeft) == "table" and trade.pickLeft or nil
    if not (left and left[1]) then return 0, nil end
    local n, same = #left, left[1].why
    for _, e in ipairs(left) do
        if e.why ~= same then same = nil break end
    end
    local head = string_format("%d pick%s left the plan", n, n == 1 and "" or "s")
    if n == 1 then return n, string_format("%s: %s, %s", head, FM.GetName(left[1].key) or left[1].key, tostring(left[1].why)) end
    return n, head .. ": " .. (same or "each for its own reason")
end
-- The plan's picks that took the gold of its empty places (FRV-243, trade.pickWide.got): how many, for the line
function FM.PICKS_COUNT_UI.Wide(trade)
    local n = 0
    for _ in pairs(type(trade.pickWide) == "table" and trade.pickWide.got or {}) do n = n + 1 end
    return n
end
-- The Picks input as the setting wants it: greyed with the plan's number of picks (empty without a plan) while the
-- count is dynamic, its cover over it carrying the tooltip (a disabled edit box may get no OnEnter); else yours
function FM.PICKS_COUNT_UI.Refresh(frame, s)
    local box, cover = frame.slots, frame.slotsCover
    if FM.PicksDynamic and FM.PicksDynamic() then
        if box:HasFocus() then box:ClearFocus() end
        local trade = FM.trade
        box:SetText(trade and trade.picks and tostring(trade.pickPlan or 0) or "")
        box:SetEnabled(false)
        box:SetAlpha(0.45)
        if cover then cover:Show() end
    else
        box:SetEnabled(true)
        box:SetAlpha(1)
        if cover then cover:Hide() end
        if not box:HasFocus() then box:SetText(tostring(s.tableInvestPicks or 3)) end
    end
end

-- Picks, above the header: "Gold: 16g 53s  ·  Budget: 75% of your gold = 12g 40s  ·  Profit: 10%:   3 of 5 picks
-- (nothing else earns enough after these)  ·  needs 9g 80s  ·  expected +1g 64s" (a plan made before 1.35 has no
-- budget: "Plan for your 10g 22s"; one before FRV-126 no Profit; a plan that fills its slots: "5 picks"). The line
-- has the window's width to itself (FRV-221); when a plan was made is in its tooltip, no longer in the line.
-- short = for a line that is still too long: the budget as "Budget: 12g 40s (75%)"
local function PickSummary(short)
    local trade = FM.trade
    if not (trade and trade.picks and trade.pickGold) then return "" end
    local n = trade.pickPlan or 0
    local sep = GREY .. "  ·  |r"
    local funds = trade.pickFunds
    local profit = (trade.pickProfit and FM.PicksProfitText) and (sep .. "Profit: " .. FM.PicksProfitText(trade.pickProfit, nil, "short")) or ""
    -- your set picks together can need more than the budget (FRV-188, your choice): said in orange right after it, where
    -- a line too long for the window does not cut it off
    local over = (trade.pickNeed or 0) > (trade.pickBudget or math.huge) + 0.5 and (ORANGE .. " over budget|r") or ""
    local budget = funds and ((short and funds.mode ~= "manual" and funds.mode ~= "both")
        and string_format("%s (%d%%)", Money(funds.budget), funds.pct or 0) or BudgetText(funds, true))
    local text = (funds and ("Gold: " .. GoldText(funds) .. sep .. "Budget: " .. budget .. over)
        or ("Plan for your " .. Money(trade.pickGold) .. over)) .. profit .. ":   "
    -- FRV-282: picks the plan before had and this one dropped, never silently (why: the tooltip)
    local nLeft = FM.PICKS_COUNT_UI.Left(trade)
    local leftText = nLeft > 0 and (sep .. ORANGE .. string_format("%d left the plan", nLeft) .. "|r") or ""
    if n == 0 then return text .. GREY .. "no pick fits these parameters now|r" .. leftText end
    local count = string_format("%d pick%s", n, n == 1 and "" or "s")
    -- FRV-243: picks that took the gold of the empty places, named in the tooltip
    local wide = FM.PICKS_COUNT_UI.Wide(trade)
    wide = wide > 0 and string_format("; %d with the empty places' gold", wide) or ""
    if trade.pickDynamic then
        -- a dynamic count (FRV-268): "N picks (why)", never "n of Y"
        local why = FM.PICKS_COUNT_UI.Text(trade.pickCountWhy, n)
        if why then count = count .. GREY .. " (" .. why .. wide .. ")|r" end
    elseif trade.pickShort and trade.pickSlots and n < trade.pickSlots then
        count = string_format("%d of %d picks", n, trade.pickSlots) .. GREY .. " (" .. (SHORT_TEXT[trade.pickShort] or trade.pickShort) .. wide .. ")|r"
    end
    return text .. count .. sep .. "needs " .. Money(trade.pickNeed) .. sep .. "expected " .. P1g(trade.pickExpected) .. leftText
end
FM.TablePickSummary = PickSummary -- for the tests

-- The minimum profit per item in a tooltip (FRV-126): "Minimum profit: at least 10% or 25c per item, the lower one"
local function ProfitTooltip(rule)
    if not (rule and FM.PicksProfitText) then return end
    GameTooltip:AddDoubleLine("Minimum profit", FM.PicksProfitText(rule, nil, "line"), 1, 0.82, 0, 1, 1, 1)
end

-- The Invest pair's values snapped to the most (FRV-250): a % typed above 100 (999 with Allow picks budget over current
-- gold) is the most, an amount typed above your gold is your gold; each shows in orange until the next change of its
-- box, an amount also while it is above your gold now (the plan caps it). FM fields: the file is at Lua's 200 locals
FM.TABLE_SNAP_LINE = "At most 100% of your gold: tick 'Allow a budget over your gold' on the settings' Picks tab (" .. FM.SLASH_COMMAND .. " options) for more."

-- The most an amount set by hand may be: your gold as the plan counts it, nil with Allow a budget over your gold
function FM.TableBudgetGold()
    if not FM.PicksGold or Settings().tablePicksOverGold == true then return nil end
    return math_floor(tonumber((FM.PicksGold(FM.TableFilters("picks").allGold))) or 0)
end

-- Whether a pair's % ("pct") or amount ("amount") shows snapped
function FM.TableBudgetSnapped(w, which)
    if not (w and w.snaps) then return false end
    local s = Settings()
    if which == "pct" then
        return w.pctSnapped ~= nil and tonumber(s[w.pctKey]) == w.pctSnapped and FM.PicksPctMax and FM.PicksPctMax() == w.pctSnapped
    end
    local amount = tonumber(s[w.amountKey]) or 0
    if w.amountSnapped ~= nil and amount == w.amountSnapped and s.tablePicksOverGold ~= true then return true end
    local gold = FM.TableBudgetGold()
    return gold ~= nil and s.tableInvestManual == true and amount > gold
end

-- A budget box's text color: orange while snapped (the AddOns' warning color, ORANGE), else white
function FM.TableBudgetColor(w, which)
    if FM.TableBudgetSnapped(w, which) then return 1, 0.6, 0.2 end
    return 1, 1, 1
end

-- The budget in a tooltip (the summary line and the budget row): which budget, whose gold, each character's with
-- the age of its reading (FRV-36, FRV-95). funds: the plan's (nil: what a plan would use now)
local function BudgetTooltip(funds, title)
    if not funds and FM.PicksGold and FM.PicksBudget then
        local gold, chars = FM.PicksGold(FM.TableFilters("picks").allGold)
        funds = FM.PicksBudget(gold, Settings())
        funds.chars, funds.all = chars, FM.TableFilters("picks").allGold and true or false
    end
    if title then GameTooltip:AddLine(title) end
    if not funds then return end
    GameTooltip:AddDoubleLine("Budget", BudgetText(funds), 1, 0.82, 0, 1, 1, 1)
    if funds.mode == "both" then
        -- both boxes checked (FRV-126): the settings' Invest logic (tableInvestLogic) combined them
        GameTooltip:AddLine(funds.logic == "either" and "Both checked, Either must apply (settings, Picks tab): the plan stays within one of the two budgets, the larger one."
            or "Both checked, Both must apply (settings, Picks tab): the plan stays within both budgets, the smaller one.", 0.6, 0.6, 0.6, true)
    end
    if funds.capped then
        GameTooltip:AddLine("The amount set is more than your gold: the plan uses your gold. Allow a budget over your gold (settings, Picks tab) lifts the cap.", 1, 0.6, 0.2, true)
    elseif funds.over and funds.budget > funds.cap then
        GameTooltip:AddLine("Allow a budget over your gold is on: the plan is sized as if you had this gold.", 1, 0.6, 0.2, true)
    end
    GameTooltip:AddDoubleLine(funds.all and "Gold of all characters" or "Your gold", Money(funds.gold), 1, 0.82, 0, 1, 1, 1)
    if funds.all then
        for _, c in ipairs(funds.chars or {}) do
            local when = c.current and "now" or (FM.ReadingAge and FM.ReadingAge(c.t) or "?")
            local name = FM.CharacterLabel and FM.CharacterLabel(c) or c.name or c.key
            GameTooltip:AddDoubleLine("  " .. name .. GREY .. "  " .. when .. "|r", Money(c.copper), 1, 1, 1, 1, 1, 1)
        end
        if #(funds.chars or {}) > 1 then
            GameTooltip:AddLine("Gold of another character has to be mailed to this one before you can spend it.", 0.6, 0.6, 0.6, true)
        end
    end
end

-- What came after the plan, for Refresh's tooltip: "A newer snapshot and 2 posts", nil when nothing did
local function SincePlan()
    local trade = FM.trade
    if not (trade and trade.pickAt) then return nil end
    local r = FM.R()
    local bits = {}
    if r.last and r.last.t and trade.pickT and r.last.t > trade.pickT then bits[#bits + 1] = "a newer snapshot" end
    local posts = 0
    for i = #r.posts, 1, -1 do
        local t = FM.Unstamp(FM.Split(r.posts[i], ",")[1])
        if not t or t < trade.pickAt then break end
        posts = posts + 1
    end
    if posts > 0 then bits[#bits + 1] = string_format("%d post%s", posts, posts == 1 and "" or "s") end
    for _, snap in pairs(r.owned) do
        if type(snap) == "table" and snap.t and snap.t > trade.pickAt then
            bits[#bits + 1] = "your auctions read again"
            break
        end
    end
    -- your bags, bank or mail changed since (FRV-98, FRV-309, FM.stockVersion in trade/Sources.lua): Refresh plans with them
    if trade.pickStock and (FM.stockVersion or 0) ~= trade.pickStock then bits[#bits + 1] = "a change in your bags, bank or mail" end
    -- a recipe learned since (FRV-208, FM.recipesVersion in trade/Sources.lua)
    if trade.pickRecipes and (FM.recipesVersion or 0) ~= trade.pickRecipes then bits[#bits + 1] = "a recipe you learned" end
    if #bits == 0 then return nil end
    local text = #bits == 1 and bits[1] or (table.concat(bits, ", ", 1, #bits - 1) .. " and " .. bits[#bits])
    return string.upper(text:sub(1, 1)) .. text:sub(2)
end

-- A pick's steps in one line: "Buy 144 Heavy Leather up to 2s 75c (+3 more)  >  make 12  >  list at 1g 09s for 24h";
-- the make step follows your crafts (FRV-104: "make 31 more"), and once the target is made ("made 51") it and the
-- steps before it are grey: the listing is next
local function StepsText(p)
    -- a flip pick whose cheap listings an AH search found gone (FRV-214, a locked plan keeps it until Refresh)
    if p.gone then
        return GREY .. "Gone: an AH search at " .. date("%H:%M", p.gone) .. " no longer shows its cheap listings. Refresh plans without it.|r"
    end
    local steps = p.steps or {}
    local parts = {}
    local makeText, made, buyText, bought
    if p.makeStep and FM.PickMakeStep then makeText, made = FM.PickMakeStep(p) end
    -- the buy step follows your AH purchases since the plan (review round 1: "buy 31 more ...")
    if p.buyStep and FM.PickBuyStep then buyText, bought = FM.PickBuyStep(p) end
    for i, step in ipairs(steps) do
        if i == p.makeStep and makeText then step = makeText end
        if i == p.buyStep and buyText then step = buyText end
        -- fewer than the amount you set (FRV-154): what is short, in red behind the step it is about (FRV-187: the
        -- market cannot give it; your minimum profit no longer cuts it, FRV-188: the status icon warns instead)
        if i == p.amountStep and p.amountNote then
            step = step .. RED .. " (" .. p.amountNote .. ")|r"
        end
        -- a flip's buy: "(not confirmed yet)" until an AH search confirms it, "(confirmed 18:52)" (FRV-214)
        if i == 1 and p.kind == "flip" and FM.FlipBuyNote then step = step .. GREY .. FM.FlipBuyNote(p) .. "|r" end
        step = i == 1 and (string.upper(step:sub(1, 1)) .. step:sub(2)) or step
        local done = (made and i <= p.makeStep) or (bought and i == p.buyStep)
        parts[i] = done and (GREY .. step .. "|r") or step
    end
    return table.concat(parts, GREY .. "  >  |r")
end
FM.PickStepsText = StepsText -- for the tests

local SECTION_TEXT = { plan = "Plan, fitting parameters", extra = "Also good, but out of scope" }

---------------------------------------------------------------- the Amount input of a pick (FRV-154)

-- What a pick's Amount input shows (FRV-187) and how: the plan's number ("plan", white), a number you set that the
-- pick makes or buys ("set", light blue), or a number you set that the market cannot give ("unmet", red: your number,
-- while Invest, Expected, the steps, Ctrl+click and the sniper go by what it really makes or buys, pick.amount; a set
-- pick's amount counts what it did since you set it, FRV-188)
function FM.AmountShown(pick)
    if type(pick) ~= "table" or type(pick.amount) ~= "number" then return nil end
    if pick.amountSet and pick.amountNote and type(pick.amountWant) == "number" then
        return pick.amountWant, "unmet"
    end
    return pick.amount, pick.amountSet and "set" or "plan"
end

-- What a text left in a pick's Amount input asks for: "set" and the whole number (1 or more, another than the input
-- shows), "plan" (emptied on a pick whose amount you set: the plan's number back), or nil: the number shown stays
function FM.AmountAsked(pick, text)
    if type(pick) ~= "table" or not pick.amountEdit then return nil end
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    if text == "" then return pick.amountSet and "plan" or nil end
    local n = tonumber(text)
    if not n or n ~= n or n < 1 or n ~= math_floor(n) then return nil end
    if n == FM.AmountShown(pick) then return nil end
    return "set", n
end

local AMOUNT_COLOR = { plan = { 1, 1, 1 }, set = { 0.4, 0.75, 1 }, unmet = { 1, 0.33, 0.33 } } -- RED's color for unmet

-- The input shows its pick's amount (not while you type in it): the plan's number in white, one you set in light blue,
-- one you set that cannot be met in red (FM.AmountShown)
local function AmountText(box)
    local n, how = FM.AmountShown(box.pick)
    box:SetText(n and tostring(n) or "")
    box:SetCursorPosition(0)
    local color = AMOUNT_COLOR[how or "plan"]
    box:SetTextColor(color[1], color[2], color[3])
end

-- A line's input for the pick it shows now (nil: none on this line). An input you are typing in keeps its text while
-- its pick stays; when another pick moves under it (scrolling, a new plan) what was typed is dropped. box.editing is
-- its own mark of being typed in, set and cleared by its focus scripts: the client's HasFocus() is not asked, since the
-- table is drawn again from inside those scripts (an applied number, a click from one input into the next), where
-- what it answers depends on the client's order of events
local function AmountShow(box, pick)
    if box.editing and not (pick and box.key == pick.key) then
        box.restore = true
        box:ClearFocus()
    end
    box.pick = pick
    box:SetShown(pick ~= nil)
    if pick and not box.editing then AmountText(box) end
end

-- Enter or a click elsewhere: the pick is made again for the number typed (FM.SetPickAmount draws the table again),
-- an emptied input brings the plan's number back, Escape or anything else the number it had
local function AmountApply(box)
    local pick, restore = box.pick, box.restore
    local key = box.key
    box.restore, box.key = nil, nil
    if restore or not (pick and key == pick.key) then return AmountText(box) end
    local what, n = FM.AmountAsked(pick, box:GetText())
    if not what then return AmountText(box) end
    local ok, why = FM.SetPickAmount(key, what == "set" and n or nil)
    if not ok then
        FM.PrintError("Failed to set the amount of " .. Name(key) .. ": " .. tostring(why) .. ".")
        AmountText(box)
    end
end

-- Where the Profit graph sits: from under the filter row to above the footer
local GRAPH_GEO = { x = 14, y = FILTER_Y - 30, w = W - 28, h = H + FILTER_Y - 30 - 34, filterY = FILTER_Y }

-- The Profit tab: no table, no filters, the graph panel instead
local function RenderGraph(tab)
    for _, header in ipairs(frame.headers) do header:Hide() end
    for _, button in ipairs(frame.rows) do button:Hide() end
    for _, w in ipairs({ frame.filtersButton, frame.rarities, frame.prof,
        frame.budget, frame.summaryZone, frame.empty, frame.summary, frame.autoRefresh, frame.autoRefresh.label, frame.keepEdits,
        frame.keepEdits.label, frame.searchAll,
        frame.continent, frame.zone, frame.hiddenPicks }) do
        w:Hide()
    end
    if FM.UpgradesShowFilters then FM.UpgradesShowFilters(frame, false) end
    if FM.UpgradesShowOverlay then FM.UpgradesShowOverlay(frame, false) end -- the scoring overlay (FRV-293)
    if FM.DatabaseShowFilters then FM.DatabaseShowFilters(frame, false) end
    if FM.SellShowBar then FM.SellShowBar(frame, false) end
    if FM.AuctionsShowBar then FM.AuctionsShowBar(frame, false) end
    if FM.TableViewShow then FM.TableViewShow(frame, nil) end
    if FM.FiltersDialogSync then FM.FiltersDialogSync(nil) end
    if FM.FilterRowLayout then FM.FilterRowLayout(frame, nil) end -- the row filters (FRV-326) hidden
    TAB_STRIP.Select(frame)
    FM.PerfShow(frame, true, GRAPH_GEO)
    frame.status:SetText(StatusText())
    frame.footer:SetText(FM.PerfFooter())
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

Render = function()
    if not frame or not frame:IsShown() then return end
    -- the tabs Settings > Tabs and the AH leave shown (FRV-330); the tab shown hidden gives way to the first tab shown,
    -- its filters dialog closes with it
    TAB_STRIP.Refresh(frame)
    if not FM.TableTabVisible(view.tab) then
        view.tab = TAB_STRIP.First()
        view.offset, view.filtersOpen, rowsCache = 0, false, nil
        if TAB_BY_ID[view.tab].farm and FM.EnsureFarm then FM.EnsureFarm() end
    end
    local tab = CurrentTab()
    -- the plan's pass shows "Computing..." and renders itself
    if EnsurePlan(tab) then return end
    local graph = (tab.graph and FM.PerfShow) and true or false
    frame.search:SetShown(not graph)
    -- the tab's own search text (FRV-26); not while you type in it
    if not frame.search:HasFocus() and (frame.search:GetText() or "") ~= (view.search[tab.gearOf or tab.id] or "") then
        frame.search:SetText(view.search[tab.gearOf or tab.id] or "")
    end
    frame.headerLine:SetShown(not graph)
    frame.refresh:SetShown(not graph) -- it reads recipes and vendors again: nothing for the graph
    if graph then return RenderGraph(tab) end
    if FM.PerfShow then FM.PerfShow(frame, false) end
    if not rowsCache then rowsCache = BuildRows() end
    view.stale = FlipStaleText(tab) -- before the layout: the line moves the header and the list down
    local total = #rowsCache
    local visible = VisibleRows(tab)
    local shown = ShownCount(tab)
    view.offset = math_max(0, math_min(view.offset, math_max(0, total - visible)))
    if tab.picks then
        -- a pick's steps never open the list: show the pick above them (at the end: the next line instead)
        local first = rowsCache[view.offset + 1]
        if first and first.stepsOf then
            view.offset = view.offset + ((view.offset + visible >= total) and 1 or -1)
        end
    end
    LayoutColumns()
    -- above the header: the budget row and the plan's summary on Picks, the age of the prices on Flip once they are old
    frame.summary:SetShown((tab.picks or view.stale) and true or false)
    frame.summary:ClearAllPoints()
    frame.summary:SetPoint("LEFT", frame, "TOPLEFT", 18, tab.picks and SUMMARY_Y or LINE_Y)
    -- never past the edge; Picks' summary has its whole line (FRV-221: both checkboxes sit in the budget row)
    frame.summary:SetPoint("RIGHT", frame, "TOPRIGHT", -18, tab.picks and SUMMARY_Y or LINE_Y)
    frame.summaryZone:SetShown(tab.picks and true or false)
    if tab.picks then
        frame.summary:SetText(PickSummary())
        -- a line too long for the window is cut off at its end ("expected ..."): the budget in its short form then
        -- (the width is documented SecretWhenAnchoringSecret: guarded, though nothing here is anchored to a secret)
        local width = frame.summary.GetUnboundedStringWidth and frame.summary:GetUnboundedStringWidth()
        if width and not FM.IsSecret(width) and type(width) == "number" and width > W - 36 then
            frame.summary:SetText(PickSummary(true))
        end
    elseif view.stale then
        frame.summary:SetText(view.stale)
    end
    -- the steps line under a pick starts where the pick's name does (after its icon)
    local stepsX = tab.picks and (ColumnX(tab.columns, 2) - 14 + 22) or 24
    for i, button in ipairs(frame.rows) do
        local row = i <= visible and rowsCache[view.offset + i] or nil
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
    TAB_STRIP.Select(frame)
    -- the filters dialog of Picks, Craft, Learn (FRV-89) and Farm (FRV-298): each tab its own ("Filters"; FRV-277); Flip
    -- has its filters in the row only (FRV-326), so no button
    local filterTab = FM.FiltersInDialog and FM.FiltersInDialog(tab.id) or false
    frame.filtersButton:SetShown(filterTab)
    if FM.FiltersDialogSync then FM.FiltersDialogSync(filterTab and tab.id or nil) end
    -- Rarities of Picks, Craft, Flip, Learn and Items (FRV-278, FRV-290): each tab its own selection
    frame.rarities:SetShown(FM.RARITY_TABS[tab.id] and true or false)
    frame.prof:SetShown((tab.crafts or tab.picks or tab.learn) and true or false) -- the profession: recipes only
    -- the place filter (FRV-99): on Flip (the Vendor tab's until 1.88, FRV-327) and Picks, only while their vendor flips
    -- are on (greyed out, not hidden)
    local placeTab = FM.PLACE_TABS[tab.id] and true or false
    local placeOff = placeTab and FM.TableFilters(tab.id).noVendor and true or false
    for _, dd in ipairs({ frame.continent, frame.zone }) do
        dd:SetShown(placeTab)
        dd:SetEnabled(placeTab and not placeOff)
        dd:SetAlpha(placeOff and 0.5 or 1)
        if placeTab and dd.GenerateMenu then dd:GenerateMenu() end -- the saved place's names
    end
    frame.searchAll:SetShown((tab.favs and not tab.ignored) and true or false)
    -- Items: its list's dropdown (FRV-328), with every list's count now
    if frame.itemsList then
        local items = (tab.database or tab.listOf == "database") and true or false
        frame.itemsList:SetShown(items)
        if items and frame.itemsList.GenerateMenu then frame.itemsList:GenerateMenu() end
    end
    -- Auto-refresh is checked while the plan is not held (FM.PicksLocked, FRV-221)
    frame.autoRefresh:SetShown(tab.picks and true or false)
    frame.autoRefresh.label:SetShown(tab.picks and true or false)
    frame.autoRefresh:SetChecked(not FM.PicksLocked())
    frame.keepEdits:SetShown(tab.picks and true or false)
    frame.keepEdits.label:SetShown(tab.picks and true or false)
    frame.keepEdits:SetChecked(FM.PicksLockManual())
    -- the budget row (FRV-95, FRV-126): the saved values (not in a box you type in), the checked boxes' inputs on, an
    -- unchecked one's greyed out
    frame.budget:SetShown(tab.picks and true or false)
    if tab.picks then
        local s = Settings()
        FM.PICKS_COUNT_UI.Refresh(frame, s) -- greyed with the plan's count while it is dynamic (FRV-268)
        for _, w in ipairs({ frame.investPair, frame.profitPair }) do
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
    if frame.prof.GenerateMenu then frame.prof:GenerateMenu() end -- the selected profession's name
    -- Upgrades: Level, Rarities, Slots, Spec and Best per slot (ui/Upgrades.lua), only on that tab
    if FM.UpgradesShowFilters then FM.UpgradesShowFilters(frame, (tab.upgrades and not tab.gearView) and true or false) end
    -- the list dimmed with a progress bar while Pawn scores (FRV-293): over the header and the rows, from the header's
    -- top to the last row's bottom
    if FM.UpgradesShowOverlay then
        FM.UpgradesShowOverlay(frame, (tab.upgrades and not tab.gearView) and true or false, 14, TOP + 24 - ListShift(tab),
            W - 14, TOP - ROWS * ROW_H)
    end
    -- Database: its Level boxes right of Rarities (FRV-77, ui/Database.lua)
    if FM.DatabaseShowFilters then FM.DatabaseShowFilters(frame, tab.database and true or false) end
    -- Sell: the post bar under its list (FRV-50, ui/Sell.lua)
    if FM.SellShowBar then FM.SellShowBar(frame, tab.sell) end
    -- Auctions: Undercut scan and Cancel undercut above its header (FRV-51, ui/AuctionsCancel.lua)
    if FM.AuctionsShowBar then FM.AuctionsShowBar(frame, tab.auctions) end
    -- Favorites and Ignored: the Marketplace / Gear dropdown left of Refresh (FRV-207)
    if FM.TableViewShow then FM.TableViewShow(frame, tab) end
    LayoutFilters(frame, tab)
    frame.status:SetText(StatusText())
    frame.footer:SetText(FooterText(total))
    -- Picks: the flip picks you hid (FRV-193), "  ·  2 hidden" right after the line; a click shows them again
    local hidden = frame.hiddenPicks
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
    local footerWidth = frame.footer.GetUnboundedStringWidth and frame.footer:GetUnboundedStringWidth()
    if type(footerWidth) == "number" and footerWidth + hiddenW > W - 32 then frame.footer:SetText(FooterText(total, true)) end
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
        frame.empty:SetText(GREY .. text .. "|r")
        frame.empty:Show()
    else
        frame.empty:Hide()
    end
end

function FM.RefreshTable()
    -- after a click on a ban icon the Auctions tab keeps its rows under the pointer; it draws when the pointer leaves
    -- the list (FRV-51, ui/AuctionsCancel.lua)
    if FM.AuctionsHold and FM.AuctionsHold() then return end
    rowsCache = nil
    if frame and frame:IsShown() then Render() end
    -- new data or a new Min. price: the price graph follows (it draws again only when something changed)
    if FM.PriceGraphRefresh then FM.PriceGraphRefresh() end
    -- and the sticky row tooltips, as "Auto-refresh" says (ui/StickyTooltip.lua)
    if FM.StickyRefresh then FM.StickyRefresh() end
end

-- The quality of an item drawn white arrived (FRV-275, core/Store.lua FM.ItemQuality): the shown rows are drawn again
-- from the rows they have (no new plan, no new rows), at most four times a second (no locals: the file is at Lua's
-- 200 locals of a chunk)
function FM.QualityArrived()
    if view.qualityRedraw or not (frame and frame:IsShown()) then return end
    view.qualityRedraw = true
    C_Timer.After(0.25, function()
        view.qualityRedraw = false
        if frame and frame:IsShown() and rowsCache then Render() end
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
    return frame ~= nil and frame:IsShown() and true or false
end

-- The table is open on Picks or Learn: a pass without a plan yet plans then (trade/Calc.lua)
function FM.PicksShown()
    local tab = frame ~= nil and frame:IsShown() and CurrentTab()
    return tab and (tab.picks or tab.learn) and true or false
end

local function SelectTab(id)
    view.tab = id
    view.offset = 0
    if TAB_BY_ID[id] and TAB_BY_ID[id].farm and FM.EnsureFarm then FM.EnsureFarm() end
    Settings().tableTab = id
    rowsCache = nil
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
    rowsCache = nil
    Render()
end

-- The id of the tab shown, nil while the window is closed (ui/Upgrades.lua: its gold and Pawn follow it); a list of
-- Items and a Gear view by their list's id ("favs", "watch", "ignored"; FRV-328)
function FM.TableTabShown()
    if not (frame ~= nil and frame:IsShown()) then return nil end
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
    if not (frame and frame:IsShown()) then return false, "closed" end
    -- its place in the list shown, as near the top as the list allows (Render keeps the last page full)
    for i, r in ipairs(rowsCache or {}) do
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

-- The place filter of Vendor and Picks (FRV-99): two of Blizzard's dropdowns, Continent and Zone, on the tab shown.
-- Their entries are the continents and zones of the vendor resells' vendors (FM.PlaceOptions), a zone's own maps
-- indented under it; Zone starts with "Where I am". A zone sets the continent to its own; another continent resets
-- a zone that is not on it, "Any" continent both. A change on Picks plans again (a Picks input, also when locked)
local PLACE_INDENT = "    "

local function PlaceChange(c, z)
    local tabId = view.tab
    local now = FM.PlaceOf(tabId)
    if now.c == c and now.z == z then return end -- the entry already chosen: nothing changed, a locked plan stays
    FM.SetPlace(tabId, c, z)
    view.offset = 0
    if tabId == "picks" then FM.PlanPicks() end
    FM.RefreshTable()
end

-- The continent a tab's place is on (a zone's own, Where I am's where you are), or nil for "Any"
local function PlaceContinent(p)
    if p.z == FM.PLACE_HERE then
        local zone = FM.PlayerZoneMap()
        return zone and FM.MapContinent(zone) or nil
    end
    if p.z then return FM.MapContinent(p.z) or p.c end
    return p.c
end

local function PlaceDropdowns(f)
    local function Options()
        return FM.PlaceOptions(FM.PlaceOffers(FM.trade and FM.trade.vendor))
    end
    local function Tip(dd, title, text)
        FM.TableTipHook(dd, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(text, 1, 1, 1, true)
            if not self:IsEnabled() then
                GameTooltip:AddLine("Off while vendor flips are excluded (Exclude vendor flips on this tab): there is no vendor flip to place.", 1, 0.82, 0, true)
            end
            GameTooltip:Show()
        end, "shift") -- a dropdown
        if dd.SetMotionScriptsWhileDisabled then dd:SetMotionScriptsWhileDisabled(true) end
    end
    local continent = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    continent:SetWidth(120)
    local zone = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    zone:SetWidth(130)
    if continent.SetupMenu then
        continent:SetupMenu(function(_, root)
            local p = FM.PlaceOf(view.tab)
            local shown = PlaceContinent(p)
            local function IsSelected(id) return (shown or false) == id end
            local function SetSelected(id)
                if (shown or false) == id then return end -- the continent shown already: nothing changes
                if not id then return PlaceChange(nil, nil) end -- Any continent: anywhere
                local z = p.z
                if z == FM.PLACE_HERE then
                    local here = FM.PlayerZoneMap()
                    if not (here and FM.MapContinent(here) == id) then z = nil end
                elseif z and FM.MapContinent(z) ~= id then
                    z = nil -- a zone not on it goes back to Any
                end
                PlaceChange(id, z)
            end
            root:CreateRadio("Any continent", IsSelected, SetSelected, false)
            for _, c in ipairs(Options()) do root:CreateRadio(c.name, IsSelected, SetSelected, c.id) end
        end)
        continent:SetSelectionText(function()
            local id = PlaceContinent(FM.PlaceOf(view.tab))
            return id and (FM.MapName(id) or tostring(id)) or "Any continent"
        end)
    end
    if zone.SetupMenu then
        zone:SetupMenu(function(_, root)
            local p = FM.PlaceOf(view.tab)
            local function IsSelected(id) return (p.z or false) == id end
            local function SetSelected(id)
                if not id then return PlaceChange(PlaceContinent(p), nil) end -- Any zone of the continent
                if id == FM.PLACE_HERE then return PlaceChange(nil, FM.PLACE_HERE) end
                PlaceChange(FM.MapContinent(id), id)
            end
            local here = FM.PlayerZoneMap()
            root:CreateRadio("Where I am" .. (here and (" (" .. (FM.MapName(here) or "?") .. ")") or ""), IsSelected, SetSelected,
                FM.PLACE_HERE)
            root:CreateRadio("Any zone", IsSelected, SetSelected, false)
            local shown = PlaceContinent(p) -- the zones of the continent shown, every continent's with "Any"
            local options = Options()
            for _, c in ipairs(options) do
                if not shown or c.id == shown then
                    -- with Continent "Any" every zone, grouped by continent
                    if not shown then root:CreateTitle(c.name) end
                    for _, z in ipairs(c.zones) do
                        root:CreateRadio(string.rep(PLACE_INDENT, z.depth) .. z.name, IsSelected, SetSelected, z.id)
                    end
                end
            end
            if root.SetScrollMode then root:SetScrollMode(400) end
        end)
        zone:SetSelectionText(function()
            local p = FM.PlaceOf(view.tab)
            if p.z == FM.PLACE_HERE then return "Where I am" end
            return p.z and (FM.MapName(p.z) or tostring(p.z)) or "Any zone"
        end)
    end
    Tip(continent, "Continent", "Only what vendors on this continent sell, for the Vendor flips only: on Flip the Vendor flip rows buy at the cheapest vendor there, on Picks the vendor flips buy only there; crafts and AH flips stay as they are. Saved per tab.")
    Tip(zone, "Zone", "Only what vendors in this zone sell, for the Vendor flips only; a zone holds the maps inside it (Teldrassil holds Dolanaar, and Darnassus when the game's map puts it there). Where I am follows you as you travel. On Flip: the Vendor flip rows buy at the cheapest vendor there, the AH flips stay. On Picks: vendor flips buy only there, and with Auto-refresh off the plan keeps its vendors until Refresh. Saved per tab.")
    continent:Hide()
    zone:Hide()
    return continent, zone
end

local function CreateTable()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.88)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    frame = f
    f:SetSize(W, H)
    -- its layer comes from "Marketplace window priority" (FM.LayerRegister at the end, ui/Layers.lua; HIGH until 1.59)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        Settings().tablePos = { point, relPoint, x, y }
    end)
    local pos = Settings().tablePos
    f:ClearAllPoints()
    if type(pos) == "table" and pos[1] then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
    tinsert(UISpecialFrames, FRAME_NAME)

    local title = Text(f, "GameFontNormal", "TOP", 0, -6)
    title:SetText("|cFFFF8000Forever|r Marketplace")
    if type(f.TitleText) == "table" and f.TitleText.SetText then f.TitleText:SetText("") end
    local version = Text(f, "GameFontDisableSmall", "TOPLEFT", 12, -9)
    version:SetText("v" .. FM.GetVersion())

    -- title bar, right: the gear left of the X (FRV-249) opens the Marketplace settings. The same size and height as
    -- the X, over the frame's edge like it, 2 px apart as the sniper window's "?" sits by its X; a gold gear (the quest
    -- log's settings gear, questlog-icon-setting) on Blizzard's grey square button (SquareIconButtonTemplate's
    -- UI-SquareButton textures), pushed and highlighted like that template
    local close = f.CloseButton
    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(close and close:GetWidth() or 24, close and close:GetHeight() or 24)
    if close then
        gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
        gear:SetFrameLevel(close:GetFrameLevel())
    else
        gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, 2)
    end
    gear:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
    gear:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetAtlas("questlog-icon-setting")
    gear.icon:SetSize(16, 16)
    gear.icon:SetPoint("CENTER", 0, 0)
    gear:SetScript("OnMouseDown", function(self) self.icon:SetPoint("CENTER", -1, -1) end)
    gear:SetScript("OnMouseUp", function(self) self.icon:SetPoint("CENTER", 0, 0) end)
    gear:SetScript("OnClick", function()
        -- Settings opens only from a click and never in combat (FM.OpenSettings says so in the chat); with "Above
        -- anything" the window would cover the settings (their HIGH strata, Blizzard_SettingsPanel.xml), so it closes
        if InCombatLockdown() then
            FM.OpenSettings()
            return
        end
        if FM.WindowPriority and FM.WindowPriority("market") == "anything" then f:Hide() end
        FM.OpenSettings()
    end)
    -- buttons show their tooltip on hover, without Shift (FRV-186)
    FM.TableTip(gear, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Settings")
        GameTooltip:AddLine("Open the Marketplace settings (" .. FM.SLASH_COMMAND .. " options).", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "hover")
    f.gear = gear

    -- how old the market data is, left of the gear
    f.status = Text(f, "GameFontDisableSmall", "TOPRIGHT", -32, -9)
    f.status:ClearAllPoints()
    f.status:SetPoint("RIGHT", gear, "LEFT", -4, 0)
    f.status:SetJustifyH("RIGHT")

    -- Blizzard's tabs at the bottom edge (FRV-25; until 1.71 tinted panel buttons in a row under the title bar, the
    -- tab shown greyed out like a disabled button): the tab shown lit all the time in its group's color, as high as the
    -- others (FRV-334, TAB_STRIP.Flat), the others lit on hover; each as wide as its text. The template puts each into
    -- f.Tabs (parentArray "Tabs")
    f.tabs = {}
    for i, t in ipairs(TABS) do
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
        f.tabs[t.id] = b
    end
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(f, #f.Tabs) end
    -- only the tabs Settings > Tabs and the AH leave shown (FRV-330), at the tab size and font in use (FRV-332); its
    -- layout also sets the window's clamp to the screen, which holds the tabs too (TAB_STRIP.Apply: hang at the scale)
    TAB_STRIP.Refresh(f)
    -- what Items is (FRV-77, FRV-328) and what Auctions lists (FRV-136), also over the selected (disabled) tab (the
    -- template keeps motion scripts on)
    if FM.DatabaseTabTip then FM.TableTip(f.tabs.database, FM.DatabaseTabTip, "hover") end
    if FM.AuctionsTabTip then FM.TableTip(f.tabs.auctions, FM.AuctionsTabTip, "hover") end

    -- filter row: Blizzard's search box (FRV-26: magnifier, "Search" until you type, its clear button; its own scripts
    -- stay, ours are hooked). Its text belongs to the tab it was typed on (view.search; Render shows the tab's own)
    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(140, 22)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 22, FILTER_Y)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        local shown = CurrentTab()
        local key = shown.gearOf or shown.id -- a list of Items (FRV-328) and a Gear view keep their own text
        if text == (view.search[key] or "") then return end -- Render showing the tab's own text
        view.search[key] = text ~= "" and text or nil
        if key == "database" then view.found = nil end -- typed: the item a Ctrl+Alt+click found is no longer lit
        view.offset = 0
        FM.RefreshTable()
    end)
    FM.TableTipHook(search, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Search")
        GameTooltip:AddLine(CurrentTab().farm and "Shows the mobs whose name or zone has this text. Each tab keeps its own search."
            or "Shows the items whose name has this text. Each tab keeps its own search.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- an input
    f.search = search
    -- Items: All items or one of your lists, right of the search box (FRV-328, ui/Database.lua)
    if FM.ItemsListCreate then FM.ItemsListCreate(f) end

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
    f.filtersButton = Button(f, "Filters", 70, function()
        view.filtersOpen = not (view.filtersOpen and FM.FiltersDialogShown and FM.FiltersDialogShown())
        Render()
    end)
    FilterTip(f.filtersButton, "Filters", "This tab's own filters: recipes to learn and how far above your skill and level, on Picks what the plan leaves out, on Farm the mobs' levels and elites. They change only this tab; the main ones sit in this row (Is profitable, Skill up on Craft).", "hover")
    -- Rarities of Picks, Craft, Flip and Learn (FRV-278, FRV-290): the Upgrades tab's dropdown (ui/Upgrades.lua),
    -- each tab its own selection; a change applies at once (Picks plans again)
    f.rarities = FM.RaritiesDropdown(f, function(q) return FM.TableRarityOn(view.tab, q) end, function(q)
        if FM.SetTableRarity(view.tab, q, not FM.TableRarityOn(view.tab, q)) then FM.TableFiltersChanged(view.tab) end
    end, function()
        return "Which item qualities this tab lists: the crafted, resold or listed item, not its materials. " .. FM.SavedForText()
    end)
    -- the tab's main filters in this row (FRV-326, ui/Filters.lua), right of Rarities
    if FM.FilterRowCreate then FM.FilterRowCreate(f) end
    -- Flip and Picks: where the vendors are (FRV-99, trade/Places.lua): Continent and Zone, each tab its own, saved
    f.continent, f.zone = PlaceDropdowns(f)
    -- Favorites: "Search all at the AH" (FRV-47), every favorite in one search (Auctionator's shopping list, else
    -- Blizzard's Buy list)
    f.searchAll = Button(f, "Search all at the AH", 150, SearchFavorites)
    FM.TableTip(f.searchAll, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Search all at the AH")
        GameTooltip:AddLine("Searches every favorite at once (the Auction House must be open): with Auctionator in its Shopping tab, where the list stays while you buy, else in Blizzard's Buy list, where a click on one opens its Buy page. Or snipe them (Shift+click a row here).", 1, 1, 1, true)
        GameTooltip:Show()
    end, "hover")
    -- Picks' budget row (FRV-95, FRV-126), on the line above the summary: "Picks [Y] Invest [X] % [x] | [g] [s] [c] [ ]
    -- Profit [P] % [x] | [g] [s] [c] [ ]"; Y = the picks the plan has at most, the budget X % of your gold and / or the
    -- amount set, the minimum profit per item P % of a unit's cost and / or the amount set. The two checkboxes of a pair:
    -- one or both checked (the last checked one stays, FM.PicksToggle; with both, the settings panel's logic combines
    -- them), an unchecked one's boxes greyed out. Every box applies on Enter or a lost focus, Esc shows the saved value
    -- again, a change plans again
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
    local function Replan()
        view.offset = 0
        FM.PlanPicks() -- the picks plan again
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
    BudgetTip(slots, "Picks", string_format("The plan has up to this many picks (default 3, 1 to %d). Each pick gets a fair share of the budget that is left; what one does not use goes to the later ones. 1 = everything into the best pick. The picks out of scope are sized with one pick's share. Enter or click elsewhere to apply.", slotsMax),
        nil, FM.PICKS_COUNT_UI.Kind)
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
    -- FM.MoneyInput in ui/SniperPanel.lua), narrower (the template's 70 / 48 / 48 px fit 7 digits of gold and leave
    -- silver and copper half empty): gold up to spec.goldDigits digits (FM.SETTING_RANGE; at most 4, 9999g, which its
    -- box is just wide enough for, FRV-221), silver and copper 2 each, every box with its coin icon
    local money = FM.MoneyInput
    -- the boxes' widths (FRV-221): gold just wide enough for 4 digits, silver and copper for 2, each with its coin
    -- icon (13 px and its margins); 60 and 34 until 1.58. Here and not at the top: the file is at Lua's 200 locals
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
    local INVEST_BOTH = " Both boxes checked: Invest under \"When % and amount are both checked\" (settings, Picks tab) combines them (default Both must apply: the plan stays within both, the smaller budget; Either must apply: the larger)."
    f.investPair = Pair({ label = "Invest", after = slots, pair = "invest", pctKey = "tableInvestPct", pctDefault = 90, pctMin = 1,
        PctMax = function() return FM.PicksPctMax and FM.PicksPctMax() or 100 end, amountKey = "tableInvestAmount",
        moneyName = "ForeverMarketPicksInvest", goldDigits = 4, Tip = BudgetTip, snaps = true,
        pctTitle = "Budget: % of your gold",
        pctTip = "The budget is this share of your gold (checked, the default): 1 to 100 (default 90), 1 to 999 with Allow a budget over your gold (settings, Picks tab). The deposits of the plan's listings are paid from your gold too, so a plan of 100% never needs more than you have. With Gold of all characters (Filters) your gold is that of all your characters." .. INVEST_BOTH .. " Enter or click elsewhere to apply.",
        manualTitle = "Budget: set manually",
        manualTip = "The budget is this amount (checked): the plan is sized for it whatever your gold. Without Allow a budget over your gold (settings, Picks tab) an amount over your gold is capped there (orange), and this tooltip says so." .. INVEST_BOTH .. " Enter or click elsewhere to apply, Esc keeps the saved amount." })
    local PROFIT_WHAT = "Minimum profit per item: a pick must earn at least this much on each unit it sells (after the AH cut). %: of what one unit costs you."
    local PROFIT_BOTH = " Both boxes checked: Profit under \"When % and amount are both checked\" (settings, Picks tab) combines them (default Either must apply: a pick meeting one of them passes, the lower minimum; Both must apply: the higher)."
    f.profitPair = Pair({ label = "Profit", after = f.investPair.manualCheck, pair = "profit", pctKey = "tableProfitPct", pctDefault = 10,
        pctMin = 0, PctMax = function() return 999 end, amountKey = "tableProfitAmount", moneyName = "ForeverMarketPicksProfit",
        goldDigits = 3, Tip = ProfitTip,
        pctTitle = "Profit: % of a unit's cost",
        pctTip = PROFIT_WHAT .. " This % (checked, the default): 0 to 999, default 10." .. PROFIT_BOTH .. " Enter or click elsewhere to apply.",
        manualTitle = "Profit: amount per item",
        manualTip = PROFIT_WHAT .. " This amount (checked; default 10c, unchecked)." .. PROFIT_BOTH .. " Enter or click elsewhere to apply, Esc keeps the saved amount." })
    -- profession filter: Blizzard's dropdown with every profession of this character
    local prof = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    prof:SetWidth(130)
    if prof.SetupMenu then
        prof:SetupMenu(function(_, root)
            local function IsSelected(short) return (ProfFilter() or false) == short end
            local function SetSelected(short)
                if (ProfFilter() or false) == (short or false) then return end
                Settings().tableProf = short or nil
                view.offset = 0
                FM.PlanPicks() -- the picks plan again: crafts and recipes of that profession only
                FM.RefreshTable()
            end
            root:CreateRadio("All professions", IsSelected, SetSelected, false)
            for _, p in ipairs(FM.Sources().profs or {}) do
                root:CreateRadio(p.name or p.short, IsSelected, SetSelected, p.short)
            end
        end)
    end
    f.prof = prof
    -- recompute: Blizzard's round arrow button (the AH has the same one)
    local refresh = CreateFrame("Button", nil, f, "RefreshButtonTemplate")
    refresh:SetSize(26, 26)
    refresh:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, FILTER_Y + 2)
    refresh:SetScript("OnClick", FM.TableRefresh)
    f.refresh = refresh -- the shown buttons line up from it to the left (LayoutFilters)
    -- Upgrades: Level, Rarities, Slots, Spec and Best per slot (FRV-203, FRV-205; ui/Upgrades.lua)
    if FM.UpgradesCreateFilters then FM.UpgradesCreateFilters(f) end
    -- Database: Level (FRV-77; ui/Database.lua)
    if FM.DatabaseCreateFilters then FM.DatabaseCreateFilters(f) end
    -- Favorites and Ignored: Marketplace / Gear left of Refresh (FRV-207; ui/Upgrades.lua)
    if FM.TableViewCreate then FM.TableViewCreate(f) end
    -- Sell: the post bar in the last two rows of the list (FRV-50, ui/Sell.lua)
    if FM.SellCreateBar then FM.SellCreateBar(f, { x = 14, y = TOP - (ROWS - 2) * ROW_H - 2, w = W - 28 }) end
    -- Auctions: Undercut scan and Cancel undercut in the line above its header (FRV-51, ui/AuctionsCancel.lua)
    if FM.AuctionsCreateBar then FM.AuctionsCreateBar(f, { x = 14, y = LINE_Y, w = W - 28 }) end
    FM.TableTipHook(refresh, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Refresh")
        GameTooltip:AddLine("Reads your recipes and vendors again (after learning a recipe) and plans Picks again from the data now.", 1, 1, 1, true)
        if FM.PicksLocked() then
            GameTooltip:AddLine("The other tabs refresh by themselves after every deep scan; Picks keeps its plan until you refresh it (Auto-refresh is off).", 1, 1, 1, true)
            local since = SincePlan()
            if since then GameTooltip:AddLine(since .. " since the plan.", 1, 0.82, 0, true) end
        else
            GameTooltip:AddLine("The numbers, Picks too, also refresh by themselves after every deep scan, post, read of your auctions and change of your bags or bank.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end, "hover")

    -- header
    f.headers = {}
    for i = 1, MAX_COLUMNS do
        local header = CreateFrame("Button", nil, f)
        header.text = Text(header, "GameFontNormal", "RIGHT", -2, 0)
        header.arrow = header:CreateTexture(nil, "OVERLAY")
        header.arrow:SetSize(12, 12)
        header:SetScript("OnClick", function()
            SortBy(CurrentTab(), i, IsShiftKeyDown and IsShiftKeyDown())
            rowsCache = nil
            Render()
        end)
        FM.TableTip(header, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local col = CurrentTab().columns[i]
            if col and col.tip then
                GameTooltip:AddLine(col.tipTitle or col.title)
                GameTooltip:AddLine(col.tip, 1, 1, 1, true)
                GameTooltip:AddLine(" ")
            end
            GameTooltip:AddLine("Click: sort by this column")
            GameTooltip:AddLine("Shift+click: sort by it next (after the columns already sorted); again to flip it", 1, 1, 1, true)
            GameTooltip:Show()
        end, "hover")
        f.headers[i] = header
    end
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", f, "TOPLEFT", 14, TOP + 1)
    line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, TOP + 1)
    line:SetHeight(1)
    f.headerLine = line
    -- Picks: the plan's summary under its budget row, Flip: its age line (the header and the list move down there);
    -- hovering Picks' summary shows the budget and whose gold (FRV-36, FRV-95)
    f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.summary:SetPoint("LEFT", f, "TOPLEFT", 18, LINE_Y)
    f.summary:SetJustifyH("LEFT")
    f.summary:SetWordWrap(false)
    f.summary:Hide()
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
        -- the plan's totals too: with both boxes of a pair checked and a short plan the line can run past the window's
        -- width and lose its end (FRV-126, FRV-133)
        if (FM.trade.pickPlan or 0) > 0 then
            GameTooltip:AddDoubleLine("Needs", Money(FM.trade.pickNeed), 1, 0.82, 0, 1, 1, 1)
            -- the deposits of its listings, paid from your gold too (FRV-250)
            if (FM.trade.pickDeposits or 0) > 0 then
                GameTooltip:AddDoubleLine("Deposits", Money(FM.trade.pickDeposits), 1, 0.82, 0, 1, 1, 1)
            end
            -- over budget with your set picks (FRV-188)
            if (FM.trade.pickNeed or 0) > (FM.trade.pickBudget or math.huge) + 0.5 then
                GameTooltip:AddLine("Over budget: the amounts you set need more than the budget (your choice).", 1, 0.6, 0.2, true)
            end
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
                GameTooltip:AddLine(string_format("%s took the gold of the empty places: one pick's share (%s) did not pay for it.",
                    FM.GetName(key) or key, Money(share)), 1, 1, 1, true)
            end
            local shown = 0
            for key, gold in pairs(wide.no or {}) do
                shown = shown + 1
                if shown > 3 then break end -- a few are enough to say why
                GameTooltip:AddLine(string_format("%s is no pick even with the gold of the empty places (%s).",
                    FM.GetName(key) or key, Money(gold)), 0.6, 0.6, 0.6, true)
            end
        end
        if FM.PicksLocked() and FM.trade.pickAt then
            GameTooltip:AddLine(string_format("Planned at %s: with Auto-refresh off the plan keeps this gold and budget until you refresh it.", date("%H:%M", FM.trade.pickAt)), 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end, "hover")
    summaryZone:Hide()
    f.summaryZone = summaryZone
    -- Picks: "Auto-refresh" and "Keep edits" side by side at the right end of the budget row (FRV-221), each with its
    -- text first (FRV-89). Until 1.58 they were "Lock plan after refresh" there and "Lock manual plan changes" at the
    -- end of the summary line, where it covered the line's end
    -- Keep edits (FRV-188, "Lock manual plan changes" until 1.58; tablePicksLockManual, on by default)
    f.keepEdits = FM.TextCheck(f, "Keep edits")
    f.keepEdits.label:SetPoint("RIGHT", f, "TOPRIGHT", -14 - 22 - 2, LINE_Y)
    f.keepEdits:SetScript("OnClick", function(self)
        Settings().tablePicksLockManual = self:GetChecked() and true or false
        FM.RefreshTable()
    end)
    FM.TableTip(f.keepEdits, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Keep edits")
        GameTooltip:AddLine("Checked (default): the amounts you typed into picks stay when the plan is made again, each pick with your number and in its place, until you empty the amount, the pick is done or you remove it (right-click > Remove from Picks).", 1, 1, 1, true)
        GameTooltip:AddLine("Unchecked: the next new plan starts from its own numbers and drops yours.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- a checkbox
    f.keepEdits:Hide()
    f.keepEdits.label:Hide()
    -- Auto-refresh (FRV-63, "Lock plan after refresh" until 1.58 with the meaning turned around: checked = the plan is
    -- not held). The saved setting is still tablePicksLock (true or nil = held), so a saved choice keeps its behaviour
    -- and the default stays held: Auto-refresh unchecked
    f.autoRefresh = FM.TextCheck(f, "Auto-refresh")
    f.autoRefresh.label:SetPoint("RIGHT", f.keepEdits.label, "LEFT", -14 - 22 - 2, 0)
    f.autoRefresh:SetScript("OnClick", function(self)
        Settings().tablePicksLock = not self:GetChecked()
        -- checked: Picks plans by itself again, from now on, keeping what you crafted of its picks (FRV-104);
        -- unchecked: the plan shown now is held
        if not Settings().tablePicksLock then FM.PlanPicks(true) end
        FM.RefreshTable()
    end)
    FM.TableTip(f.autoRefresh, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Auto-refresh")
        GameTooltip:AddLine("Unchecked (default): the plan stays as it is while you buy, craft and post it, until you press Refresh or change a Picks setting; Refresh's tooltip says what came since. The other tabs keep refreshing.", 1, 1, 1, true)
        GameTooltip:AddLine("Checked: Picks makes a new plan by itself after every deep scan, post, read of your auctions and change of your bags or bank.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- a checkbox
    f.autoRefresh:Hide()
    f.autoRefresh.label:Hide()

    -- rows
    f.rows = {}
    for i = 1, ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(W - 28, ROW_H)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 14, TOP - (i - 1) * ROW_H)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        if i % 2 == 0 then
            local stripe = b:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            stripe:SetColorTexture(1, 1, 1, 0.03)
        end
        -- a row's tint over the stripe (FRV-136), shown by Render for a row that has one
        b.tint = b:CreateTexture(nil, "BACKGROUND", nil, 1)
        b.tint:SetAllPoints()
        b.tint:Hide()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(18, 18)
        b.icon:SetPoint("LEFT", b, "LEFT", 1, 0)
        b.wide = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.wide:SetPoint("LEFT", b, "LEFT", 24, 0)
        b.wide:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b.wide:SetJustifyH("LEFT")
        b.wide:SetWordWrap(false)
        b.wide:Hide()
        b.cells = {}
        for c = 1, MAX_COLUMNS do
            local cell = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            cell:SetWordWrap(false)
            b.cells[c] = cell
        end
        FM.TableTip(b, ShowRowTooltip, "hover") -- a row: on hover (FRV-186), its Amount input below only with Shift
        b:SetScript("OnClick", OnRowClick)
        -- a running auction's ban icon (FRV-51, ui/AuctionsCancel.lua), shown by Render on the Auctions tab
        if FM.AuctionsCreateRowButton then FM.AuctionsCreateRowButton(b) end
        b:EnableMouseWheel(true)
        b:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)
        -- the Amount input of a pick (FRV-154): the budget row's number box, right-aligned, shown by Render on the
        -- picks whose amount can be set. It takes its own clicks (the row's click, Shift+click and Ctrl+click stay
        -- with the rest of the row); the wheel over it still scrolls the list
        local amount = FM.NumberBox(b, 5)
        amount:SetSize(52, 18)
        amount:SetJustifyH("RIGHT")
        amount:SetTextInsets(0, 4, 0, 0)
        amount:SetPoint("RIGHT", b, "LEFT", 0, 0)
        amount:Hide()
        amount:HookScript("OnEditFocusGained", function(self)
            self.editing = true
            self.key = self.pick and self.pick.key
            self:HighlightText()
        end)
        amount:HookScript("OnEditFocusLost", function(self)
            self.editing = nil
            self:HighlightText(0, 0)
            AmountApply(self)
        end)
        amount:SetScript("OnEscapePressed", function(self)
            self.restore = true
            self:ClearFocus()
        end)
        amount:EnableMouseWheel(true)
        amount:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)
        FM.TableTip(amount, function(self)
            local pick = self.pick
            if not pick then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Amount")
            local shown, how = FM.AmountShown(pick)
            if pick.amountSet and pick.amountNote then
                -- fewer than your number (FRV-187): the full reason, in red like the number
                GameTooltip:AddLine(string_format("Set by you: %s. %s.", Count(pick.amountWant or shown), pick.amountWhy
                    or ("Only " .. Count(pick.amount) .. " now: " .. tostring(pick.amountNote))), 1, 0.33, 0.33, true)
            end
            if how == "set" or (pick.amountSet and pick.amountNote) then
                -- a set pick (FRV-188): the plan was made around it, new plans keep it while Keep edits is on
                GameTooltip:AddLine("Set by you: the rest of the plan was made again around it"
                    .. (FM.PicksLockManual() and ", and new plans keep it (Keep edits)." or ".")
                    .. " Empty it and press Enter for the plan's own number, or right-click > Remove from Picks.", 0.4, 0.75, 1, true)
            else
                GameTooltip:AddLine("The plan's number. Type yours and press Enter: the pick takes it and the rest of the plan is made again around it.", 1, 1, 1, true)
            end
            GameTooltip:AddLine("Enter or click elsewhere to apply, Escape puts the old number back.", 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end, "shift") -- an input: hovering it shows nothing, so the row's tooltip does not open over it (FRV-186)
        b.amount = amount
        -- the status of a pick (FRV-188): a warning sign or a red cross in the column after Expected, its words on
        -- hover (an icon, no input: FRV-186). The game's own textures: the dialogs' alert, the ready check's cross (its
        -- atlas; the loot roll's Pass where the client has none)
        local status = CreateFrame("Frame", nil, b)
        status:SetSize(16, 16)
        status:EnableMouse(true)
        status.warn = status:CreateTexture(nil, "OVERLAY")
        status.warn:SetAllPoints()
        status.warn:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
        status.loss = status:CreateTexture(nil, "OVERLAY")
        status.loss:SetAllPoints()
        if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("UI-LFG-DeclineMark") then
            status.loss:SetAtlas("UI-LFG-DeclineMark")
        else
            status.loss:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
        end
        status:Hide()
        -- its clicks and the wheel are the row's: the icon only adds its words on hover (SetPropagateMouseClicks is
        -- protected on this client)
        status:SetScript("OnMouseUp", function(_, mouseButton) OnRowClick(b, mouseButton) end)
        status:EnableMouseWheel(true)
        status:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)
        FM.TableTip(status, function(self)
            if not self.kind then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.kind == "loss" then
                GameTooltip:AddLine("Is not profitable as of now.", 1, 0.33, 0.33, true)
            else
                GameTooltip:AddLine("Below your min. profit setting.", 1, 0.82, 0, true)
            end
            GameTooltip:Show()
        end, "hover")
        b.status = status
        f.rows[i] = b
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)

    f.empty = Text(f, "GameFontHighlight", "TOP", 0, TOP - 60)
    f.empty:SetWidth(W - 160) -- Upgrades' texts about Pawn wrap inside the window
    f.empty:SetWordWrap(true)
    f.footer = Text(f, "GameFontHighlightSmall", "BOTTOMLEFT", 16, 14)
    f.footer:SetJustifyH("LEFT")
    -- Picks: "  ·  2 hidden" after the footer's line (FRV-193): the flip picks you hid; a click shows them all again
    -- and plans again, its tooltip lists them
    local hiddenPicks = CreateFrame("Button", nil, f)
    hiddenPicks:SetHeight(14)
    hiddenPicks:SetPoint("LEFT", f.footer, "RIGHT", 0, 0)
    hiddenPicks.text = Text(hiddenPicks, "GameFontHighlightSmall", "LEFT", 0, 0)
    hiddenPicks.text:SetTextColor(HINT_R, HINT_G, HINT_B) -- the light blue of the click hints: it can be clicked
    hiddenPicks:SetScript("OnClick", function()
        local n = #FM.TableHiddenFlips()
        FM.ShowHiddenFlips()
        FM.Print(n == 1 and "1 hidden flip pick shown again." or string_format("%d hidden flip picks shown again.", n))
        FM.PlanPicks()
        FM.RefreshTable()
    end)
    FM.TableTip(hiddenPicks, function(self)
        local list = FM.TableHiddenFlips()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(#list == 1 and "1 flip pick hidden" or string_format("%d flip picks hidden", #list))
        for _, h in ipairs(list) do
            GameTooltip:AddDoubleLine(Name(h.key), "up to " .. Money(h.e.top or h.e.levels[#h.e.levels]) .. GREY .. "  hidden " .. date("%H:%M", h.e.t) .. "|r",
                1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddLine("Each comes back by itself once its flip buys at another price (a new cheaper listing), or 24 hours after you hid it.", 0.6, 0.6, 0.6, true)
        GameTooltip:AddLine("Click: show them all again", HINT_R, HINT_G, HINT_B, true)
        GameTooltip:Show()
    end, "hover") -- a button, as Refresh: its tooltip on plain hover (FRV-186)
    hiddenPicks:Hide()
    f.hiddenPicks = hiddenPicks

    -- "x min ago" stays fresh, and the picks plan again while the table stays open
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 15 then
            elapsed = 0
            -- a post or a newly read auction list since the plan: plan again (returns at once when nothing changed)
            FM.EnsureTrade()
            f.status:SetText(StatusText())
            -- Flip and Upgrades: the age line comes, goes and counts up with the latest snapshot
            local tab = CurrentTab()
            if (tab.id == "flips" or tab.upgrades) and FlipStaleText(tab) ~= view.stale then Render() end
        end
    end)
    -- closing the table closes the filters dialog; opening it again opens only the table (not on Alt+Z: the table is
    -- still shown then)
    f:SetScript("OnHide", function(self)
        if self:IsShown() then return end
        view.filtersOpen = false
        if FM.FiltersDialogSync then FM.FiltersDialogSync(nil) end
    end)
    f:SetScript("OnShow", function()
        FM.EnsureTrade()
        if CurrentTab().farm and FM.EnsureFarm then FM.EnsureFarm() end
        rowsCache = nil
        Render()
    end)
    f:Hide()
    -- after its own OnShow / OnHide: the layer of "Marketplace window priority", raised when clicked (FRV-219)
    if FM.LayerRegister then FM.LayerRegister(f, "market", true) end
end

function FM.OpenTable(tab)
    -- the marketplace off (FRV-253): every way in (U, the AH's button, /fm, /fm upgrades, the settings page) says so
    if FM.MarketEnabled and not FM.MarketEnabled() then
        FM.PrintPartOff("market")
        return
    end
    -- a tab asked for by its id, also an id of before 1.89 (FRV-327, FRV-328: "vendor", "favs", "watch", "ignored");
    -- a tab hidden in Settings > Tabs opens nothing and says so in one chat line (FRV-330)
    local id, list
    if tab then
        id, list = FM.TableTabOf(tab)
        if id and not FM.TableTabChecked(id) then
            FM.TableHiddenLine(id)
            return
        end
    end
    if not FM.realm then FM.R() end
    if not frame then
        local ok, err = pcall(CreateTable)
        if not ok then
            FM.PrintError("Failed to create the marketplace window: " .. tostring(err))
            return
        end
    end
    if id then view.tab = id end
    if list and FM.SetTableItemsList then FM.SetTableItemsList(list) end
    frame:Show()
    rowsCache = nil
    Render()
end

-- "<Tab> is hidden: Settings > Tabs" (FRV-330), for whatever would open a hidden tab
function FM.TableHiddenLine(id)
    local tab = TAB_BY_ID[id]
    FM.Print((tab and tab.label or tostring(id)) .. " is hidden: Settings > Tabs")
end

-- The Auction House group shows only while the AH is open (FRV-330): the strip follows at once (FM.ahOpen is set by
-- scan/DeepScan.lua's handlers, registered before these)
FM.On("AUCTION_HOUSE_SHOW", function() if frame and frame:IsShown() then Render() end end)
FM.On("AUCTION_HOUSE_CLOSED", function() if frame and frame:IsShown() then Render() end end)

-- The marketplace turned off (FRV-253): its window closes (its filters dialog with it)
function FM.CloseTable()
    if frame and frame:IsShown() then frame:Hide() end
end

function FM.ToggleTable()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        if not frame then
            -- the tab saved last (an id of before 1.89 as the strip has it now: FM.TableTabOf); one hidden since, or an
            -- AH tab while the AH is closed, gives way to the first tab shown (Render)
            local id = FM.TableTabOf(Settings().tableTab)
            if id then view.tab = id end
        end
        FM.OpenTable()
    end
end
