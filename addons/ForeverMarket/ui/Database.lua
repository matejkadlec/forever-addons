local _, FM = ...

-- The Items tab of the marketplace ("Database" until 1.88; FRV-77, FRV-328): every item ForeverMarket has prices for,
-- to look any of them up by name, whatever its profit. Its dropdown right of the search box shows one of your lists
-- instead (Watchlist, Favorites, Ignored: the tabs they were until 1.88; "Items' list" below). Its rows and numbers come from trade/Database.lua; ui/table/ has only tab.database
-- branches, the columns, filters, texts and tooltip are here.
--   * the search box, Rarities (the tab's own selection, FM.TableRarityOn("database", q)) and a Level range (the
--     required level, 1 to 60 by default, this session only); an item whose level the client has not told yet stays
--     listed. Ignored items are listed too, marked "(ignored)": it is a database
--   * columns (FRV-486): Item, Type / Slot, Price, 7d Avg (the usual price), 7d Diff (its move over 7 days), On AH,
--     C/8h, C/24h, Bags (this character's bags and bank), Last seen; the required level and the vendor price are in the
--     row tooltip. A sort saved by a column that is gone (Lvl, Vendor) starts by Item (ui/table/Rows.lua SortState)
--   * sorting: the rows filtered and sorted are kept until something they depend on changes (the rows or names, the
--     levels, the numbers, your bags for Bags); typing in the search box filters that sorted list, it sorts
--     nothing again
--   * the list is never covered by the loader (FRV-485): its prices pass runs in the background (trade/Database.lua),
--     the rows on screen are worked out when they are drawn, the footer says how far the pass is while it runs
--   * Ctrl+Alt+click on an item anywhere (bags, bank, chat links, the character window, loot, the AH's lists, the
--     profession window's product and reagents) opens the marketplace on this tab with the item found: its name in the
--     search box, its row lit and scrolled into view. Hooks only (hooksecurefunc, HookScript): the game's own clicks
--     and other AddOns' stay as they are. Setting databaseClick (on by default)

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_floor = math.floor
local math_abs = math.abs
local string_format = string.format
local string_find = string.find
local table_sort = table.sort

local GREY = "|cFF9D9D9D"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local LEVEL_MIN, LEVEL_MAX = 1, 60
local level = { min = LEVEL_MIN, max = LEVEL_MAX } -- the Level range, this session

---------------------------------------------------------------- cells

local function Money(copper)
    if type(copper) ~= "number" then return GREY .. "-|r" end
    return FM.MoneyShort(copper)
end

local function Count(n)
    if type(n) ~= "number" then return GREY .. "-|r" end
    if n > 0 and n < 1 then return "<1" end
    return FM.FormatCount(math_floor(n + 0.5))
end

-- Units leaving the AH over hours, from the ~12h rate; grey when it came from the 3 day window, "?" without one
local function Sold(row, hours)
    if type(row.sold12) ~= "number" then return GREY .. "?|r" end
    local v = row.sold12 * hours / 12
    local text = (v > 0 and v < 1) and "<1" or FM.FormatCount(math_floor(v + 0.5))
    return row.soldWide and (GREY .. text .. "|r") or text
end

-- "+5%" green, "-3%" red, "0%" white; "-" without both usual prices
function FM.DatabaseTrendText(trend)
    if type(trend) ~= "number" then return GREY .. "-|r" end
    local rounded = math_floor(math_abs(trend) + 0.5)
    if rounded == 0 then return WHITE .. "0%|r" end
    return (trend > 0 and (GREEN .. "+") or (RED .. "-")) .. rounded .. "%|r"
end

-- "3h", "2d" since it was seen; "-" when not in the last 60 days
local function SeenText(row)
    if type(row.seen) ~= "number" then return GREY .. "-|r" end
    return FM.FormatAge(math.max(0, FM.Now() - row.seen))
end

local function QualityHex(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if type(quality) == "number" and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex end
    end
    return WHITE
end

-- You have: bags and bank of this character
local function Have(row)
    local all = FM.OwnedCount and FM.OwnedCount(row.key)
    return type(all) == "number" and all or 0
end

local TIPS = {
    type = "Type / Slot: where gear goes, a weapon's kind, else the kind of item. The row tooltip has it in full.",
    price = "Price: the cheapest unit price of others now, from your latest scan or your last search of the item at the AH (one far cheaper unit alone is left out until a later scan shows it too). \"-\": none listed.",
    -- the usual price under the maintainer's header (FRV-486), in the words of the help page (core/Guide.lua, FRV-449),
    -- which name the window trade/Calc.lua uses
    usual = "7d Avg: " .. FM.GuideWordText(FM.GuideWord("usual")),
    trend = "7d Diff: how much the usual price (7d Avg) moved over the last 7 days: green up, red down.",
    onAH = FM.GuideWordTip("onAH"),
    c8 = "C/8h: units that leave the AH in about 8 hours, bought or taken down. Grey = from the 3 day window.",
    c24 = "C/24h: the same over about 24 hours. Grey = from the 3 day window.",
    have = "Bags: units in this character's bags and bank.",
    seen = "Last seen: how long ago it was last listed on the AH. \"-\": not in the last 60 days.",
}

-- The columns (FRV-486: no Lvl and no Vendor, both in the row tooltip; the Level filter stays). The window is 960 px
-- wide and cannot be resized, so the columns fill its 932 px at every size. Every header fits its column with the sort
-- arrow: a right-aligned header's text (GameFontNormal, Friz Quadrata at 12 px) measured from the font file and 20%
-- more for the client's rounding, plus the arrow and its gap (14 px), the header's inset (2 px) and the button's (4 px)
-- (tests/forevermarket/database_test.lua checks it with the font's advances); the Item column takes what is left.
-- dep: what a sort by the column depends on (DatabaseTabRows sorts again when it changed): "name" the rows and their
-- names, "numbers" the prices, "have" your bags
FM.DATABASE_COLUMNS = {
    { title = "Item", width = 258, align = "LEFT", dep = "name",
        text = function(row) return QualityHex(row.key) .. (row.name or FM.GetName(row.key)) .. "|r" .. FM.TableNameMarks(row) end,
        sort = function(row) return row.lname end },
    { title = "Type / Slot", tip = TIPS.type, width = 104, align = "LEFT", dep = "name",
        text = function(row) return row.typeText or (GREY .. "-|r") end, sort = function(row) return row.typeText end },
    { title = "Price", tip = TIPS.price, width = 88, dep = "numbers", text = function(row) return Money(row.price) end,
        sort = function(row) return row.price end },
    { title = "7d Avg", tip = TIPS.usual, width = 88, dep = "numbers", text = function(row) return Money(row.usual) end,
        sort = function(row) return row.usual end },
    { title = "7d Diff", tip = TIPS.trend, width = 68, dep = "numbers",
        text = function(row) return FM.DatabaseTrendText(row.trend) end, sort = function(row) return row.trend end },
    { title = "On AH", tip = TIPS.onAH, width = 70, dep = "numbers", text = function(row) return FM.TableOnAH(row) end,
        sort = function(row) return row.qty end },
    { title = "C/8h", tip = TIPS.c8, width = 54, dep = "numbers", text = function(row) return Sold(row, 8) end,
        sort = function(row) return row.sold12 end },
    { title = "C/24h", tip = TIPS.c24, width = 64, dep = "numbers", text = function(row) return Sold(row, 24) end,
        sort = function(row) return row.sold12 end },
    { title = "Bags", tip = TIPS.have, width = 54, dep = "have",
        text = function(row)
            local n = Have(row)
            return n > 0 and FM.FormatCount(n) or (GREY .. "-|r")
        end, sort = Have },
    { title = "Last seen", tip = TIPS.seen, width = 84, dep = "numbers", text = SeenText, sort = function(row) return row.seen end },
}

---------------------------------------------------------------- the rows as the tab shows them

-- The Level range of this session: 1 to 60 until you type another
function FM.DatabaseLevelRange()
    return level.min, level.max
end

-- Sets the range from two typed values (text or numbers; empty = the end of the range), clamped to 1 to 60, the two
-- swapped when the first is above the second; returns the range
function FM.DatabaseSetLevelRange(min, max)
    local lo, hi = tonumber(min) or LEVEL_MIN, tonumber(max) or LEVEL_MAX
    lo = math.max(LEVEL_MIN, math.min(LEVEL_MAX, math_floor(lo)))
    hi = math.max(LEVEL_MIN, math.min(LEVEL_MAX, math_floor(hi)))
    if lo > hi then lo, hi = hi, lo end
    level.min, level.max = lo, hi
    return lo, hi
end

-- The range typed, { min, max }; nil while it is the whole one (the settings' Defaults, ui/SettingsDefaults.lua)
function FM.DatabaseTypedRange()
    if level.min == LEVEL_MIN and level.max == LEVEL_MAX then return nil end
    return { level.min, level.max }
end

local haveVersion = 0 -- your bags or bank changed: a sort by Bags is made again
FM.On("BAG_UPDATE_DELAYED", function() haveVersion = haveVersion + 1 end)
FM.On("PLAYERBANKSLOTS_CHANGED", function() haveVersion = haveVersion + 1 end)

local cache = {} -- the filtered and sorted rows: { sig, list }

-- What the kept list depends on: the filters, the item a Ctrl+Alt+click found, the sort levels and the versions of
-- what they read
local function Signature(levels, columns, found)
    local version, nameVersion, infoVersion = FM.DatabaseVersion()
    local parts = { tostring(level.min), tostring(level.max), tostring(nameVersion), tostring(infoVersion), tostring(found) }
    for q = 0, 5 do parts[#parts + 1] = FM.TableRarityOn("database", q) and "1" or "0" end
    for _, l in ipairs(levels) do
        local col = columns[l.col]
        parts[#parts + 1] = tostring(l.col) .. (l.desc and "d" or "a")
        if col and col.dep == "numbers" then parts[#parts + 1] = "n" .. tostring(version) end
        if col and col.dep == "have" then parts[#parts + 1] = "h" .. tostring(haveVersion) end
    end
    return table.concat(parts, "|")
end

-- Whether a row passes Rarities and Level (an item whose quality or level is not known yet passes); the item a
-- Ctrl+Alt+click found always does: you asked for it (review round 1 of PR 119: hidden, it read as "no prices")
local function Passes(row, found)
    if row.key == found then return true end
    if FM.TableRarityHidden("database", row.key) then return false end
    if type(row.level) == "number" and (row.level < level.min or row.level > level.max) then return false end
    return true
end

-- Sorted by the levels in turn, empty values last, the name, then the key break ties
local function Sorted(list, levels, columns)
    local values = {}
    for _, row in ipairs(list) do
        local v = {}
        for k, l in ipairs(levels) do v[k] = columns[l.col].sort(row) end
        values[row] = v
    end
    table_sort(list, function(a, b)
        local va, vb = values[a], values[b]
        for k, l in ipairs(levels) do
            local x, y = va[k], vb[k]
            if x ~= nil or y ~= nil then
                if x == nil then return false end
                if y == nil then return true end
                if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
                if x ~= y then
                    if l.desc then return x > y end
                    return x < y
                end
            end
        end
        if a.lname ~= b.lname then return (a.lname or "") < (b.lname or "") end
        return a.key < b.key
    end)
    return list
end

-- The tab's rows (ui/table/Rows.lua BuildRows): every item with data through Rarities and Level, sorted by levels (the
-- tab's sort), then those whose name holds needle (lower case, nil = all). lookup (a sticky window, FRV-80): the
-- filters without the search, the order does not matter. found: the key a Ctrl+Alt+click found, listed whatever
-- Rarities and Level say
function FM.DatabaseTabRows(needle, levels, columns, lookup, found)
    local rows = FM.DatabaseRows()
    levels = levels or {}
    columns = columns or FM.DATABASE_COLUMNS
    local sig = Signature(levels, columns, found)
    if cache.sig ~= sig or cache.rows ~= rows then
        local list = {}
        for _, row in ipairs(rows) do
            if Passes(row, found) then list[#list + 1] = row end
        end
        cache.sig, cache.rows, cache.list = sig, rows, Sorted(list, levels, columns)
    end
    if lookup or not needle then
        if lookup then return cache.list end
        local copy = {}
        for i, row in ipairs(cache.list) do copy[i] = row end
        return copy
    end
    local out = {}
    for _, row in ipairs(cache.list) do
        if row.lname and string_find(row.lname, needle, 1, true) then out[#out + 1] = row end
    end
    return out
end

---------------------------------------------------------------- tooltip

-- The row tooltip's lines (the hover tooltip and a sticky window): the item, the market, what you have; tip =
-- GameTooltip, a recorder or the writer of ui/RowTips.lua, which drops a section Settings > Tooltips has off (FRV-546)
function FM.DatabaseTooltipLines(tip, row)
    if FM.DatabaseFresh then FM.DatabaseFresh(row) end
    local function Header(text)
        tip:AddLine(" ")
        tip:AddLine(HEAD .. text .. "|r")
    end
    local function Line(label, value)
        tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
    end
    local function Note(text)
        tip:AddLine(GREY .. text .. "|r", 1, 1, 1, true)
    end
    local icon
    if C_Item and C_Item.GetItemIconByID and row.id then
        local ok, value = pcall(C_Item.GetItemIconByID, row.id)
        if ok and (type(value) == "number" or type(value) == "string") then icon = value end
    end
    tip:AddLine((icon and ("|T" .. icon .. ":16:16|t ") or "") .. QualityHex(row.key) .. (row.name or FM.GetName(row.key)) .. "|r")
    if FM.TipSection then FM.TipSection(tip, "item") end
    Header("Item")
    Line("Required level", type(row.level) == "number" and tostring(row.level) or (GREY .. "not known yet|r"))
    -- its type is the Type column's (FRV-551)
    Line("Vendor", type(row.vendor) == "number" and Money(row.vendor) or (GREY .. "not known yet|r")) -- what a vendor pays (FRV-486)
    if FM.TipSection then FM.TipSection(tip, "market") end
    Header("Market")
    Line("Cheapest now", type(row.price) == "number" and Money(row.price) or (GREY .. "none listed|r"))
    if type(row.usual) == "number" then
        Line("Usual price", Money(row.usual) .. GREY .. "  median daily low of 7 days|r")
    else
        Line("Usual price", GREY .. "not enough days yet (3 of the last 7)|r")
    end
    if type(row.trend) == "number" then
        Line("Trend 7d", FM.DatabaseTrendText(row.trend) .. GREY .. "  usual 7 days ago: |r" .. Money(row.usualThen))
    end
    Line("On AH", FM.TableOnAH(row))
    Line("C/8h", Sold(row, 8) .. "   " .. LABEL .. "C/24h:|r  " .. Sold(row, 24))
    if type(row.seen) == "number" then
        Line("Last seen", FM.FormatAge(math.max(0, FM.Now() - row.seen)) .. " ago" .. GREY .. "  (" .. FM.FormatDate(row.seen, true) .. date(" %H:%M", row.seen) .. ")|r")
    else
        Note("Not seen listed in the last 60 days.")
    end
    if FM.TipSection then FM.TipSection(tip, nil) end -- what you have: under every tooltip of the tab
    -- both values: inside "and" a call gives only its first one
    local have, sellable
    if FM.OwnedCount then have, sellable = FM.OwnedCount(row.key) end
    -- your other characters' units under it (FRV-11, as the other tabs' row tooltips)
    local also = FM.OtherCharsStock and FM.AlsoOnText and FM.AlsoOnText((FM.OtherCharsStock(row.key)))
    local mine = type(have) == "number" and have > 0
    if mine or also then tip:AddLine(" ") end
    if mine then
        Line("You have", FM.FormatCount(have) .. GREY .. "  bags and bank" ..
            ((sellable or have) < have and string_format(", %s soulbound", FM.FormatCount(have - sellable)) or "") .. "|r")
    end
    if also then Line("Also on", also) end
end

-- What the list Items shows is, under the tab's own words (FRV-27)
local LIST_TIPS = {
    watch = "Watchlist: your price watches. Right-click any row on any tab > Watch item price... adds one.",
    favs = "Favorites: right-click any row > Add to Favorites adds it here; best use = the highest PPG of its tabs.",
    ignored = "Ignored: hidden from the other tabs and the picks. Right-click a row > Stop ignoring this item (a hidden flip pick: Show this pick again) brings it back.",
}

-- What the tab is, on its tab button
function FM.DatabaseTabTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Items")
    GameTooltip:AddLine("Every item " .. FM.DISPLAY_NAME .. " has prices for, to look any of them up by name, whatever its profit. Ctrl+Alt+click an item anywhere (bags, bank, a chat link, the profession window) to find it here.", 1, 1, 1, true)
    GameTooltip:AddLine("The dropdown right of the search box shows your Watchlist, Favorites or Ignored items instead.", 1, 1, 1, true)
    -- the list shown (FRV-27: these were its footer's sentences until 1.97)
    local list = FM.TableItemsList and FM.TableItemsList()
    local note = LIST_TIPS[list]
    if note then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
    GameTooltip:Show()
end

---------------------------------------------------------------- Items' list (FRV-328)
-- "All items" (the rows above) or one of your lists, each the tab it was until 1.88 with its columns, rows, sort,
-- search text, tooltips and right-click actions (ui/table/Tabs.lua shows its table: TAB_BY_ID.watch, .favs, .ignored).
-- Saved account-wide like the tab shown (settings.tableItemsList, "all" by default)

local LISTS = { "all", "watch", "favs", "ignored" }
local LIST_OK = { all = true, watch = true, favs = true, ignored = true }

-- The list Items shows: "all", "watch", "favs" or "ignored"
function FM.TableItemsList()
    local list = FM.GetSettings().tableItemsList
    return LIST_OK[list] and list or "all"
end

-- Shows a list on Items; true when it changed
function FM.SetTableItemsList(list)
    if not LIST_OK[list] or FM.TableItemsList() == list then return false end
    FM.GetSettings().tableItemsList = list
    return true
end

-- Your favorites that are not ignored (an ignored item is listed only under Ignored)
local function FavoritesCount()
    local n = 0
    local favs = FM.GetSettings().favorites
    for key in pairs(type(favs) == "table" and favs or {}) do
        if not (FM.IsExcluded and FM.IsExcluded(key)) then n = n + 1 end
    end
    return n
end

-- An entry's label: "All items", "Watchlist (5)" / "Watchlist (5, 2 met)", "Favorites (12)", "Ignored (3)"
function FM.ItemsListLabel(list)
    if list == "watch" then
        local n, met = 0, 0
        if FM.WatchCount then n, met = FM.WatchCount() end
        return met > 0 and string_format("Watchlist (%d, %d met)", n, met) or string_format("Watchlist (%d)", n)
    elseif list == "favs" then
        return string_format("Favorites (%d)", FavoritesCount())
    elseif list == "ignored" then
        return string_format("Ignored (%d)", FM.IgnoredTabCount and FM.IgnoredTabCount() or 0)
    end
    return "All items"
end

-- An entry's tooltip (the tabs' own tooltips until 1.88)
local LIST_TIP = {
    all = { "All items", "Every item " .. FM.DISPLAY_NAME .. " has prices for, to look any of them up by name, whatever its profit. Ctrl+Alt+click an item anywhere (bags, bank, a chat link, the profession window) to find it here." },
    watch = { "Watchlist", "Your price watches, one row each; met ones first, in green. Right-click a row in any tab > Watch item price... adds one; here, Edit price watch... changes, pauses or removes it. They are checked after every " .. FM.IfFeed("deep scan, feed import and search", "deep scan and search") .. " of the item, and a met one says so in one chat line." },
    favs = { "Favorites", "Your favorite items, one row each with its best use among Craft, Flip and Learn (the highest PPG). Right-click a row in any tab > Add to Favorites adds one; here, Remove from Favorites takes it out. Search all at the AH searches every favorite at once; the dropdown left of Refresh shows their gear with the Upgrades tab's numbers." },
    ignored = { "Ignored", "Every item you ignored, a table like Favorites. Ignored items show in no other tab and never become picks. Right-click a row in any tab > Ignore this item adds it here; here, Stop ignoring this item brings it back. Also /fm exclude, /fm include, /fm excluded. The picks you hid (Hide plan from Picks) are listed here too, \"(hidden)\", until their time is over (Settings > Picks: Hide plan for); right-click > Show this pick again brings one back." },
}
function FM.ItemsListTip(tooltip, list)
    local tip = LIST_TIP[list] or LIST_TIP.all
    tooltip:AddLine(tip[1])
    tooltip:AddLine(tip[2], 1, 1, 1, true)
end

-- The dropdown (ui/table/Frame.lua CreateTable calls it once): a radio per list with its count and tooltip; a choice shows
-- that list (FM.TableItemsListChanged: from its first row, its own search text and sort)
function FM.ItemsListCreate(f)
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    dd:SetWidth(170)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(list) return FM.TableItemsList() == list end
            local function SetSelected(list)
                if FM.SetTableItemsList(list) and FM.TableItemsListChanged then FM.TableItemsListChanged() end
            end
            for _, list in ipairs(LISTS) do
                local radio = root:CreateRadio(FM.ItemsListLabel(list), IsSelected, SetSelected, list)
                if radio and radio.SetTooltip then
                    radio:SetTooltip(function(tooltip) FM.ItemsListTip(tooltip, list) end)
                end
            end
        end)
        dd:SetSelectionText(function() return FM.ItemsListLabel(FM.TableItemsList()) end)
    end
    FM.TableTipHook(dd, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("List")
        GameTooltip:AddLine("What Items lists: All items, or your Watchlist, Favorites or Ignored items. Each keeps its own search text and sort; hover an entry for what it holds.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- a dropdown
    dd:Hide()
    f.itemsList = dd
    return dd
end

-- The footer's note after "1-20 of 7,674 items": how far the pass is while it runs, else "" (what the tab is and how
-- to find an item: its tab button's tooltip, FM.DatabaseTabTip; FRV-27)
function FM.DatabaseFooterNote()
    if not (FM.DatabaseBusy and FM.DatabaseBusy()) then return "" end
    local done, total = FM.DatabaseProgress()
    return string_format("  ·  prices of %s of %s items worked out...", FM.FormatCount(done), FM.FormatCount(total))
end

-- Why the list is empty: an item a Ctrl+Alt+click found has no row only when Forever Marketplace has no data of it
function FM.DatabaseEmptyText(needle, found)
    if found and not (FM.DatabaseRow and FM.DatabaseRow(found)) then
        return FM.DISPLAY_NAME .. " has no prices for " .. FM.GetName(found) .. " yet: it was never seen on the Auction House."
    end
    if needle then return "No item with prices has that in its name." end
    if FM.DatabaseRows and #FM.DatabaseRows() > 0 then
        return "Every item is hidden by Rarities or Level."
    end
    return "No prices yet: open the Auction House for a deep scan."
end

---------------------------------------------------------------- filter widgets (right of Rarities)

local LEVEL_TIP = "The level the items require, from the first box to the second (1 to 60). An item whose level the game has not told yet stays listed. Enter or click elsewhere to apply; for this session."

-- The Level boxes (ui/table/Frame.lua CreateTable calls it once); Rarities is the table's own dropdown
function FM.DatabaseCreateFilters(f)
    local w = {}
    w.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.label:SetText("Level")
    w.dash = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.dash:SetText("-")
    local function Apply(box)
        if box.restore then
            box.restore = nil
        else
            local oldMin, oldMax = FM.DatabaseLevelRange()
            local min, max = FM.DatabaseSetLevelRange(w.min:GetText(), w.max:GetText())
            if (min ~= oldMin or max ~= oldMax) and FM.TableFiltersChanged then FM.TableFiltersChanged("database") end
        end
        local min, max = FM.DatabaseLevelRange()
        w.min:SetText(tostring(min))
        w.max:SetText(tostring(max))
    end
    for _, id in ipairs({ "min", "max" }) do
        local box = FM.NumberBox(f, 2)
        box:HookScript("OnEditFocusLost", Apply)
        box:SetScript("OnEscapePressed", function(self)
            self.restore = true
            self:ClearFocus()
        end)
        FM.TableTipHook(box, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Level")
            GameTooltip:AddLine(LEVEL_TIP, 1, 1, 1, true)
            GameTooltip:Show()
        end, "shift")
        w[id] = box
    end
    f.databaseFilters = w
    FM.DatabaseShowFilters(f, false)
end

-- Places them right of Rarities (ui/table/FilterRow.lua LayoutFilters)
function FM.DatabaseLayoutFilters(f)
    local w = f.databaseFilters
    if not w then return end
    w.label:ClearAllPoints()
    w.label:SetPoint("LEFT", f.rarities, "RIGHT", 14, 0)
    w.min:ClearAllPoints()
    w.min:SetPoint("LEFT", w.label, "RIGHT", 10, 0)
    w.dash:ClearAllPoints()
    w.dash:SetPoint("LEFT", w.min, "RIGHT", 4, 0)
    w.max:ClearAllPoints()
    w.max:SetPoint("LEFT", w.dash, "RIGHT", 8, 0)
end

-- Shown on the Items tab only, with the range now (not in a box you type in)
function FM.DatabaseShowFilters(f, on)
    local w = f and f.databaseFilters
    if not w then return end
    for _, widget in ipairs({ w.label, w.dash, w.min, w.max }) do widget:SetShown(on) end
    if not on then return end
    local min, max = FM.DatabaseLevelRange()
    if not w.min:HasFocus() then w.min:SetText(tostring(min)) end
    if not w.max:HasFocus() then w.max:SetText(tostring(max)) end
end

---------------------------------------------------------------- Ctrl+Alt+click: find an item

-- Only Ctrl and Alt held (Shift free: Shift+click links), and the setting on
local function FindClick()
    if FM.GetSettings().databaseClick == false then return false end
    return IsControlKeyDown and IsControlKeyDown() and IsAltKeyDown and IsAltKeyDown() -- guide: item.find
        and not (IsShiftKeyDown and IsShiftKeyDown()) and true or false -- guide: item.find
end
FM.DatabaseFindClick = FindClick -- for the tests

-- The item ID of a link ("|Hitem:2592:..."), an item string, an item ID or a key
local function KeyOf(item)
    if type(item) == "number" then return tostring(math_floor(item)) end
    if type(item) ~= "string" or FM.IsSecret(item) then return nil end
    local id = item:match("|Hitem:(%d+)") or item:match("^item:(%d+)") or item:match("^(%d+)$")
    return id
end
FM.DatabaseKeyOf = KeyOf -- for the tests

-- One find per click: two hooks seeing the same click (a bag AddOn's button and the game's) find once
local lastFind = { key = nil, at = nil }

-- Opens the marketplace on the Items tab (All items) with the item found; false (with why) when nothing was opened
function FM.DatabaseFind(item)
    local key = KeyOf(item)
    if not key then return false, "noitem" end
    local now = GetTime and GetTime() or 0
    if lastFind.key == key and lastFind.at == now then return true end
    lastFind.key, lastFind.at = key, now
    if not FM.TableFind then return false, "notable" end
    return FM.TableFind(key)
end

-- The game's modified item click (bags, bank, chat links, the character window, loot, the profession window's
-- product; bag AddOns whose buttons use it): after the game's own handling, with Ctrl+Alt only
local function OnModifiedItemClick(link)
    if not FindClick() then return end
    -- a right-click with Ctrl+Alt is no find (GetMouseButtonClicked: the button of the click being handled)
    if GetMouseButtonClicked then
        local ok, button = pcall(GetMouseButtonClicked)
        if ok and button == "RightButton" then return end -- guide: item.find
    end
    FM.DatabaseFind(link)
end

-- The AH's own lists: its browse list (the item's row) and the item shown at the top of a Buy page
local ahHooked = false
local function HookAH()
    local ah = _G.AuctionHouseFrame
    if ahHooked or not ah then return end
    ahHooked = true
    local browse = ah.BrowseResultsFrame
    if browse and browse.OnBrowseResultSelected then
        hooksecurefunc(browse, "OnBrowseResultSelected", function(_, result)
            if FindClick() and type(result) == "table" and type(result.itemKey) == "table" then
                FM.DatabaseFind(result.itemKey.itemID)
            end
        end)
    end
    local displays = {
        ah.ItemBuyFrame and ah.ItemBuyFrame.ItemDisplay,
        ah.CommoditiesBuyFrame and ah.CommoditiesBuyFrame.BuyDisplay and ah.CommoditiesBuyFrame.BuyDisplay.ItemDisplay,
    }
    for _, display in pairs(displays) do
        if display and display.HookScript then
            local function Find(_, button)
                if button ~= "LeftButton" or not FindClick() then return end
                local ok, itemKey = pcall(display.GetItemKey, display)
                if ok and type(itemKey) == "table" then FM.DatabaseFind(itemKey.itemID) end
            end
            display:HookScript("OnClick", Find)
            -- its icon passes a click on as a method call (AuctionHouseItemDisplayItemButtonMixin:OnClick), which runs
            -- no script of the display: hooked too (review round 2 of PR 119); one find per click either way
            if display.ItemButton and display.ItemButton.HookScript then display.ItemButton:HookScript("OnClick", Find) end
        end
    end
end

-- The profession window's reagents: their buttons link only on Shift (Professions.HandleFixedReagentLink), so each
-- gets its own hook once, on the mouse button's release (the form sets their OnClick again for every recipe)
local reagentHooked = setmetatable({}, { __mode = "k" })
local function HookReagent(button)
    if not button or reagentHooked[button] or not button.HookScript then return end
    reagentHooked[button] = true
    button:HookScript("OnMouseUp", function(self, mouseButton)
        if mouseButton ~= "LeftButton" or not FindClick() then return end
        local ok, reagent = pcall(self.GetReagent, self)
        if ok and type(reagent) == "table" and reagent.itemID then FM.DatabaseFind(reagent.itemID) end
    end)
end

local professionsHooked = false
local function HookProfessions()
    local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
    local form = page and page.SchematicForm
    if professionsHooked or not (form and form.Init and form.GetSlots) then return end
    professionsHooked = true
    hooksecurefunc(form, "Init", function(self)
        local ok, slots = pcall(self.GetSlots, self)
        if not ok or type(slots) ~= "table" then return end
        for _, slot in ipairs(slots) do HookReagent(slot.Button) end
    end)
end

-- the game's function exists before any AddOn loads: hooked at once, so an AddOn that keeps it in a local later
-- calls the hooked one
if type(_G.HandleModifiedItemClick) == "function" then hooksecurefunc("HandleModifiedItemClick", OnModifiedItemClick) end -- guide: item.find
FM.On("PLAYER_LOGIN", function()
    HookAH()
    HookProfessions()
end)
FM.On("ADDON_LOADED", function(name)
    if name == "Blizzard_AuctionHouseUI" then HookAH() end
    if name == "Blizzard_Professions" then HookProfessions() end
end)
