local _, FM = ...

-- The Buy tab of the marketplace (FRV-97, the analysis FRV-493): lists and searches with live prices that stay while you
-- buy. Nothing of Auctionator's code is used. Its columns, rows, row tooltip, texts, filter-row controls, the listings
-- panel and the bar are FM fields here (the marketplace's files in ui/table/ have only the branches that call them); the
-- lists and the numbers are trade/Buy.lua's. Loaded before ui/table/.
--   * Layout: left the list (BUY_LIST_W wide), right the selected item's listings with Refresh, under both the bar:
--     Units, Up to, Total (avg each) and "Open in the AH" (FM.SearchAH: Auctionator's Shopping tab when it is loaded,
--     else Blizzard's Buy list)
--   * The filter row: the search box (typing shows the Search list; Enter also asks the AH, one browse query, and keeps
--     the text in the history), Recent (the last 30 texts searched), List (Plan, Flips, Favorites, Watchlist,
--     Selection, Search) and "Only what is left to buy" (hides the rows whose Need is 0)
--   * Rows: Item, Need, Up to, Cheapest (of others: green at or under Up to, orange above it; "~" before it while the
--     price is the latest snapshot's, not checked live yet), Listed; each column sorts, a group stays together
--   * Live prices: while the tab shows at the AH the search queue (scan/SearchQueue.lua) checks the selected row first,
--     then the list's rows in their order, QUEUE_KEEP of them waiting at a time and none again within a minute unless
--     Refresh; the answers (scan/Search.lua FM.live) price the rows and the listings at once
--   * The listings panel: the selected item's listings cheapest first (yours marked), a running total of units and
--     gold, the answer's age and Refresh; the listings the bar's units take up to its price are marked. An item sold
--     per auction lists each auction with its name ("of the ..."), its buyout and its time left
--   * No call into AuctionHouseFrame: only C_AuctionHouse functions and events (the search queue's and trade/Buy.lua's)

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort

local GREY = "|cFF9D9D9D"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local BLUE = "|cFF66CCFF"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local BUY_LIST_W = 540   -- the list's width, from the window's inset (its columns: 220 + 70 + 95 + 95 + 60)
FM.BUY_LIST_W = BUY_LIST_W
local QUEUE_KEEP = 2     -- the tab's requests waiting in the search queue at a time
local LINE_H = 18        -- a listing line of the panel
local UPTO_NAME = "ForeverMarketBuyUpTo" -- MoneyInputFrameTemplate names its boxes after its frame

-- selected / selKey = the selected row's id and key; form = the bar's values for it ({ id, units, upTo, unitsSet,
-- upToSet }); asked[key] = GetTime() and askedT[key] = FM.Now() of the tab's last request of it; rows = the item rows
-- shown, in their order (the queue's order); keys = their keys as a set; force = Refresh asked for the selected one
local U = { selected = nil, selKey = nil, form = nil, asked = {}, askedT = {}, rows = {}, keys = {}, shown = false }
FM.buyState = U -- for the tests

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Money(copper, color)
    if not IsNumber(copper) then return GREY .. "-|r" end
    return (color or "") .. FM.FormatMoney(math_floor(copper + 0.5)) .. (color and "|r" or "")
end

local function Count(n)
    return FM.FormatCount(n)
end

local function Name(key)
    return FM.GetName(key)
end

-- The item's name in its quality color (FRV-275, core/Store.lua)
local function QualityName(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if IsNumber(quality) and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. Name(key) .. "|r" end
    end
    return WHITE .. Name(key) .. "|r"
end

local function Settings()
    return FM.GetSettings()
end

-- The list shown (settings.buyList, account-wide), Plan when none or an unknown one is saved
local function ListId()
    local id = Settings().buyList
    return FM.BUY_LIST_NAMES[id] and id or "plan"
end

-- The search box's text of the tab (the table's own: FM.TableUI.view.search.buy)
local function SearchText()
    local T = FM.TableUI
    local view = T and T.view
    local text = view and view.search and view.search.buy
    return type(text) == "string" and text or ""
end

local function Shown()
    return FM.TableTabShown ~= nil and FM.TableTabShown() == "buy"
end

-- "i" an item sold per auction, else "c" (the flip check's rule: an item whose kind is not known yet as a commodity)
local function Kind(key)
    return (FM.ItemStacks and FM.ItemStacks(key) == false) and "i" or "c"
end

---------------------------------------------------------------- prices

-- The newest search answer of the item: a full one (FM.live) or the first batch of the tab's own search, sorted by price
-- (FM.livePartial); nil without any
local function Searched(key)
    local live, part = FM.live and FM.live[key], FM.livePartial and FM.livePartial[key]
    if type(live) ~= "table" or not IsNumber(live.t) then live = nil end
    local askedT = U.askedT[key]
    if type(part) ~= "table" or not IsNumber(part.t) or not (askedT and part.t >= askedT) then part = nil end
    if live and part then return part.t > live.t and part or live end
    return live or part
end

-- The price info of an item: the newest search answer when it is newer than the latest snapshot (second value its
-- time), else the latest snapshot's view, else what a browse answer newer than the snapshot said ({ browse, min, qty }:
-- its cheapest listing, yours included, and its units)
local function PriceOf(key)
    local r = FM.R()
    local live = Searched(key)
    local snapT = r.last and r.last.t or 0
    if live and live.t >= snapT then return live, live.t end
    if r.last and FM.FpView then
        if U.viewOf ~= r.last then U.view, U.viewOf = FM.FpView(r.last), r.last end
        local p = U.view.Get(key)
        if p then return p, nil end
    end
    local seen = FM.BuyBrowseOf and FM.BuyBrowseOf(key)
    if seen and IsNumber(seen.min) then return { browse = true, min = seen.min, qty = seen.qty }, nil end
    local min = FM.liveMin and FM.liveMin[key]
    if type(min) == "table" and IsNumber(min.t) and min.t >= snapT and IsNumber(min.min) then
        return { browse = true, min = min.min, qty = min.qty }, nil
    end
    return nil, nil
end
FM.BuyPriceOf = PriceOf -- for the tests

-- The tab's last live check of an item, as a GetTime() (its newest search answer or the tab's request of it), nil when
-- never
local function Checked(key)
    local at = U.asked[key]
    local live = Searched(key)
    if live then
        local t = GetTime() - math_max(0, FM.Now() - live.t)
        if not at or t > at then at = t end
    end
    return at
end

---------------------------------------------------------------- rows

-- One row of a group's item
local function Row(group, item)
    local key = item.key
    local p, at = PriceOf(key)
    local row = { key = key, buy = true, id = group.id .. "|" .. key, group = group.id, groupTitle = group.title,
        need = item.need, upTo = item.upTo, at = at, live = at ~= nil, p = p }
    if p and p.browse then
        -- a browse answer does not tell yours apart
        row.cheapest, row.listed = p.min, p.qty
    elseif p then
        row.cheapest = p.ladder and p.ladder[1] and p.ladder[1][1] or nil
        -- the units of others: a search's qty is theirs already, the snapshot's holds yours too
        row.listed = math_max(0, (p.qty or 0) - (at and 0 or (p.own or 0)))
    end
    return row
end

-- A group's rows sorted by the sort levels (empty values last, the name breaks ties), as the table sorts its tabs
local function SortRows(rows, levels, columns)
    local values = {}
    for _, row in ipairs(rows) do
        local v = {}
        for k, level in ipairs(levels or {}) do
            local col = columns and columns[level.col]
            v[k] = col and col.sort and col.sort(row) or nil
        end
        values[row] = v
    end
    table_sort(rows, function(a, b)
        local va, vb = values[a], values[b]
        for k, level in ipairs(levels or {}) do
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
        local na, nb = Name(a.key), Name(b.key)
        if na ~= nb then return na < nb end
        return a.id < b.id
    end)
end

-- Typing into the search box shows the Search list
local function FollowSearch()
    if SearchText() ~= "" and ListId() ~= "search" then Settings().buyList = "search" end
end

-- The tab's rows (ui/table/Rows.lua returns them as they are): every group of the list shown, each sorted on its own
-- under its heading (a list of more than one group, and Plan); "Only what is left to buy" leaves out Need 0. lookup: the
-- rows alone, without headings and without changing what the tab shows (a sticky window, FM.TableTabRows)
function FM.BuyTabRows(levels, columns, lookup)
    if not lookup then FollowSearch() end
    local listId = ListId()
    local groups = FM.BuyGroups(listId, SearchText())
    local leftOnly = Settings().buyLeftOnly ~= false
    local out, items, keys, pos = {}, {}, {}, 0
    for _, group in ipairs(groups) do
        local rows = {}
        for _, item in ipairs(group.items or {}) do
            if not (leftOnly and IsNumber(item.need) and item.need <= 0) then rows[#rows + 1] = Row(group, item) end
        end
        SortRows(rows, levels, columns)
        if rows[1] then
            if not lookup and (#groups > 1 or listId == "plan") then
                out[#out + 1] = { section = "buy:" .. group.id, sectionText = group.title }
            end
            for _, row in ipairs(rows) do
                pos = pos + 1
                row.listPos = pos
                out[#out + 1] = row
                items[#items + 1] = row
                keys[row.key] = true
            end
        end
    end
    if not lookup then
        U.rows, U.keys, U.groups = items, keys, #groups
        -- the selected row gone (bought, another list): nothing selected
        local still = false
        for _, row in ipairs(items) do
            if row.id == U.selected then still = true end
        end
        if not still then U.selected, U.selKey, U.form = nil, nil, nil end
    end
    return out
end

---------------------------------------------------------------- columns

local function CheapestText(r)
    if not IsNumber(r.cheapest) then
        return GREY .. ((r.live and "none listed") or "-") .. "|r"
    end
    local color
    if IsNumber(r.upTo) then color = r.cheapest <= r.upTo and GREEN or ORANGE end
    return (r.live and "" or (GREY .. "~ |r")) .. Money(r.cheapest, color)
end

FM.BUY_COLUMNS = {
    -- the eye of a price watch after the name (FRV-145)
    { title = "Item", width = 220, align = "LEFT",
        text = function(r) return QualityName(r.key) .. (FM.WatchMark and FM.WatchMark(r.key) or "") end,
        sort = function(r) return Name(r.key) end },
    { title = "Need", tip = "Need: the units still to buy. Plan: what the pick's plan buys at the AH less what you bought for it since; Flips: the flip's units. \"-\": a list without a number (Favorites, Watchlist, Search).",
        width = 70, text = function(r) return IsNumber(r.need) and Count(r.need) or (GREY .. "-|r") end,
        sort = function(r) return r.need end },
    { title = "Up to", tip = "Up to: the most to pay per unit. Plan: the plan's max price; Flips: the price the flip buys up to; else the \"Drops to\" price of the item's price watch.",
        width = 95, text = function(r) return Money(r.upTo) end, sort = function(r) return r.upTo end },
    { title = "Cheapest", tip = "Cheapest: the cheapest unit of others now. Green: at or under Up to; orange: above it. \"~\": the latest snapshot's price, not checked live yet: at the AH the tab checks every row in turn, the selected one first.",
        width = 95, text = CheapestText, sort = function(r) return r.cheapest end },
    { title = "Listed", tip = "Listed: the units of others on the AH (yours are named in the row tooltip).", width = 60,
        text = function(r) return IsNumber(r.listed) and Count(r.listed) or (GREY .. "-|r") end,
        sort = function(r) return r.listed end },
}

---------------------------------------------------------------- the bar's numbers and the listings

-- The bar's form of the selected row: Need units (1 for a row without a number), its Up to (else the cheapest price
-- now); a value typed keeps until another row is selected
local function Form(row)
    local form = U.form
    if not (form and form.id == row.id) then
        local units = IsNumber(row.need) and row.need or 1
        form = { id = row.id, key = row.key, units = units, upTo = row.upTo }
        U.form = form
    end
    -- not typed: the row's Up to, else the cheapest price now (it follows the live answers)
    if not form.upToSet then form.upTo = row.upTo or row.cheapest end
    return form
end
FM.BuyForm = Form -- for the tests

-- The listings of a price info cheapest first, each { unit, qty, own, left, link, sum (units of others up to it),
-- cost (their gold), mark (units of it the take reaches) }: a search's every listing (an item's auctions with their
-- links), the snapshot's levels of others and yours. take: FM.BuyTake's answer for the bar's units
function FM.BuyListingLines(p, take)
    local lines = {}
    if type(p) ~= "table" then return lines end
    if type(p.list) == "table" then
        for _, e in ipairs(p.list) do
            lines[#lines + 1] = { unit = e.unit, qty = e.qty, own = e.own, left = e.left, link = e.link }
        end
    elseif type(p.ladder) == "table" then
        for _, level in ipairs(p.ladder) do lines[#lines + 1] = { unit = level[1], qty = level[2] } end
        for unit, n in pairs(type(p.ownLevels) == "table" and p.ownLevels or {}) do
            lines[#lines + 1] = { unit = unit, qty = n, own = true }
        end
        table_sort(lines, function(a, b)
            if a.unit ~= b.unit then return a.unit < b.unit end
            return (a.own and 1 or 0) < (b.own and 1 or 0)
        end)
    end
    local units, cost = 0, 0
    local takes = take and take.units or 0
    for _, line in ipairs(lines) do
        if not line.own then
            local before = units
            units = units + line.qty
            cost = cost + line.qty * line.unit
            if before < takes then line.mark = math_min(line.qty, takes - before) end
        end
        line.sum, line.cost = units, cost
    end
    return lines
end

-- The ladder of others of a price info (a browse answer has none)
local function Ladder(p)
    return type(p) == "table" and type(p.ladder) == "table" and p.ladder or nil
end

local function SelectedRow()
    if not U.selected then return nil end
    for _, row in ipairs(U.rows) do
        if row.id == U.selected then return row end
    end
    return nil
end

---------------------------------------------------------------- tooltip

local function Line(tip, label, value)
    tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

-- The row tooltip's lines (also a sticky window's)
function FM.BuyTooltipLines(tip, row)
    tip:AddLine(QualityName(row.key))
    if row.groupTitle and row.group ~= "favs" and row.group ~= "watch" and row.group ~= "search" then
        tip:AddLine(GREY .. row.groupTitle .. "|r", 1, 1, 1, true)
    end
    if IsNumber(row.need) then Line(tip, "Need", Count(row.need)) end
    if IsNumber(row.upTo) then Line(tip, "Up to", Money(row.upTo)) end
    tip:AddLine(" ")
    tip:AddLine(HEAD .. "Market|r")
    local p = row.p
    local ladder = Ladder(p)
    if ladder and ladder[1] then
        local parts = {}
        for i = 1, math_min(4, #ladder) do parts[#parts + 1] = Money(ladder[i][1]) .. " x" .. Count(ladder[i][2]) end
        Line(tip, "Others now", table.concat(parts, ", ") .. (#ladder > 4 and (GREY .. " ...|r") or ""))
    elseif p and p.browse then
        Line(tip, "Cheapest", Money(p.min) .. GREY .. "  (a browse search's, yours included)|r")
    else
        Line(tip, "Others now", GREY .. (row.live and "none listed" or "not seen") .. "|r")
    end
    if IsNumber(row.listed) then Line(tip, "Listed", Count(row.listed)) end
    if p and IsNumber(p.own) and p.own > 0 then Line(tip, "Yours", Count(p.own)) end
    if ladder and IsNumber(row.upTo) then
        local under = 0
        for _, level in ipairs(ladder) do
            if level[1] <= row.upTo then under = under + level[2] end
        end
        Line(tip, "At or under Up to", Count(under) .. GREY .. " units of others|r")
    end
    tip:AddLine(GREY .. (row.at and ("Prices of a search " .. FM.FormatAge(FM.Now() - row.at) .. " ago.")
        or "Prices of the latest snapshot, not checked live yet; at the AH the tab checks every row in turn.") .. "|r", 1, 1, 1, true)
end

-- The hints at the bottom of the hover tooltip, each from the help source (FM.GuideHint)
function FM.BuyHints(tip, row)
    local r, g, b = 0.4, 0.75, 1
    tip:AddLine(FM.GuideHint("buy.select"), r, g, b, true)
    tip:AddLine(FM.GuideHint("row.link"), r, g, b, true)
    tip:AddLine(FM.GuideHint("row.sticky"), r, g, b, true)
    tip:AddLine(FM.GuideHint("row.menu", "menu"), r, g, b, true)
end

-- The text of an empty list: why the list shown has no row
function FM.BuyEmptyText()
    local id = ListId()
    local leftOnly = Settings().buyLeftOnly ~= false
    local groups = FM.BuyGroups(id, SearchText())
    if groups[1] and leftOnly then
        return "Everything this list buys is bought: uncheck \"Only what is left to buy\" to see it."
    end
    if id == "plan" then return "The plan buys nothing at the AH: its picks need vendor materials, your bags, or there is no pick yet (Picks)." end
    if id == "flips" then return "No AH flip on the Flip tab right now." end
    if id == "favs" then return "No favorites yet: right-click a row in any tab > Add to Favorites." end
    if id == "watch" then return "No price watches yet: right-click a row in any tab > Watch item price..." end
    if id == "selection" then return "Nothing sent here yet: right-click a row in any tab > Show on Buy tab." end
    local text = SearchText()
    if text == "" then
        return "Type an item's name in the search box: the items Forever Marketplace knows show at once; Enter also asks the Auction House."
    end
    return string_format("No item named like \"%s\" yet.", text)
        .. (FM.ahOpen and " Press Enter in the search box to ask the Auction House." or "")
end

-- "  ·  12 of 20 checked live" at the AH (the footer, ui/table/Layout.lua)
function FM.BuyFooterNote()
    if not FM.ahOpen then return "  ·  prices from the latest snapshot until the AH opens" end
    local live = 0
    for _, row in ipairs(U.rows) do
        if row.live then live = live + 1 end
    end
    return string_format("  ·  %d of %d checked live", live, #U.rows)
end

---------------------------------------------------------------- the queue

-- Asks the search queue for an item for the tab (lead: the selected row, first in the list)
local function Ask(key, lead)
    if not (type(key) == "string" and FM.ahOpen and FM.SearchRequest) then return false end
    if not lead and FM.SearchRequestState and FM.SearchRequestState(key) then return false end
    if not FM.SearchRequest(key, Kind(key), "buy", lead) then return false end
    U.asked[key], U.askedT[key] = GetTime(), FM.Now()
    return true
end

-- The tab's requests that have not gone out leave the search queue; their items count as never asked (not as checked
-- within the minute), unless an answer came since or the search is on its way
local function DropRequests()
    if FM.SearchRequestDrop then FM.SearchRequestDrop("buy") end
    for key, t in pairs(U.askedT) do
        local live = Searched(key)
        if not (live and live.t >= t) and not (FM.SearchRequestState and FM.SearchRequestState(key)) then
            U.asked[key], U.askedT[key] = nil, nil
        end
    end
end

-- While the tab shows at the AH: the list's rows into the search queue in their order, QUEUE_KEEP of them waiting at a
-- time; hidden, its requests that have not gone out leave the queue
local function Drive()
    local shown = FM.ahOpen and Shown()
    if not shown then
        if U.shown then DropRequests() end
        U.shown = false
        return
    end
    U.shown = true
    if not (FM.SearchRequestCount and FM.BuyQueueOrder) then return end
    local free = QUEUE_KEEP - FM.SearchRequestCount("buy")
    if free <= 0 then return end
    for _, key in ipairs(FM.BuyQueueOrder(U.rows, nil, GetTime(), Checked, false, free)) do Ask(key, false) end
end
FM.BuyDrive = Drive -- for the tests

-- A list chosen, a search or a selection sent: the tab's waiting requests go, it starts from its first row
local function ListChanged()
    DropRequests()
    U.selected, U.selKey, U.form = nil, nil, nil
    if FM.TableFromTop then FM.TableFromTop("buy") end
    if FM.RefreshTable then FM.RefreshTable() end
end

local function SetList(id)
    if not FM.BUY_LIST_NAMES[id] then return end
    Settings().buyList = id
    -- another list than Search: the search box empties (its text would show Search again)
    local T = FM.TableUI
    if id ~= "search" and T and T.view and T.view.search then T.view.search.buy = nil end
    ListChanged()
end
FM.BuySetList = SetList -- for the tests

-- A row was clicked: it is the bar's and the panel's row; at the AH it is checked first unless it was within a minute
function FM.BuySelect(row)
    if not (row and row.key) then return end
    if U.selected ~= row.id then
        U.selected, U.selKey, U.form = row.id, row.key, nil
    end
    local now = GetTime()
    local at = Checked(row.key)
    if not (IsNumber(at) and now - at < FM.BUY_RECHECK) then Ask(row.key, true) end
    if FM.RefreshTable then FM.RefreshTable() end
end

function FM.BuyIsSelected(row)
    return row ~= nil and row.id ~= nil and row.id == U.selected
end

-- "Show on Buy tab" (a row's menu): the row's shopping list as the Selection list, the tab shown. Returns false and why
-- when it cannot show
function FM.BuyShowSelection(title, keys, pick)
    if FM.TableTabChecked and not FM.TableTabChecked("buy") then return false, "hidden" end
    if not FM.ahOpen then return false, "closed" end
    FM.BuySetSelection(title, keys, pick)
    Settings().buyList = "selection"
    local T = FM.TableUI
    if T and T.view and T.view.search then T.view.search.buy = nil end
    U.selected, U.selKey, U.form = nil, nil, nil
    DropRequests()
    if FM.TableFromTop then FM.TableFromTop("buy") end
    FM.OpenTable("buy")
    return true
end

---------------------------------------------------------------- the frames

local function Text(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Tip(widget, title, text, kind)
    FM.TableTipHook(widget, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end, kind)
end

-- The search box's text searched: kept in the history and asked of the AH (one browse query)
local function Submit(text)
    if type(text) ~= "string" then return end
    text = strtrim(text)
    if text == "" then return end
    FM.BuyRemember(text)
    if FM.ahOpen then
        local ok, why = FM.BuyBrowse(text)
        if not ok and why ~= "no text" then FM.Print("The Auction House was not asked: " .. tostring(why) .. ".") end
    end
    if FM.RefreshTable then FM.RefreshTable() end
end

-- A text of Recent picked: in the search box (the Search list shows it) and asked of the AH
local function PickRecent(f, text)
    local T = FM.TableUI
    if T and T.view and T.view.search then T.view.search.buy = text end
    Settings().buyList = "search"
    if f.search then f.search:SetText(text) end
    if FM.TableFromTop then FM.TableFromTop("buy") end
    Submit(text)
end

-- The filter row's controls: Recent, List and "Only what is left to buy"
local function CreateControls(f)
    local c = {}
    local recent = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    recent:SetWidth(84)
    if recent.SetupMenu then
        recent:SetupMenu(function(_, root)
            local list = FM.BuyHistory()
            if not list[1] then root:CreateTitle("No searches yet") end
            for _, text in ipairs(list) do
                root:CreateButton(text, function() PickRecent(f, text) end)
            end
            if list[1] then
                if root.CreateDivider then root:CreateDivider() end
                root:CreateButton(GREY .. "Clear the history|r", function()
                    for i = #list, 1, -1 do list[i] = nil end
                end)
            end
            if root.SetScrollMode then root:SetScrollMode(400) end
        end)
        if recent.SetSelectionText then recent:SetSelectionText(function() return "Recent" end) end
    end
    Tip(recent, "Recent", "The last 30 texts you searched on this tab (Enter in the search box), for every character of the account. A click searches it again.", "shift")
    recent:Hide()
    c.recent = recent

    local list = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    list:SetWidth(120)
    if list.SetupMenu then
        list:SetupMenu(function(_, root)
            local function IsSelected(id) return ListId() == id end
            local function SetSelected(id) if ListId() ~= id then SetList(id) end end
            for _, id in ipairs(FM.BUY_LISTS) do root:CreateRadio(FM.BUY_LIST_NAMES[id], IsSelected, SetSelected, id) end
        end)
        if list.SetSelectionText then list:SetSelectionText(function() return FM.BUY_LIST_NAMES[ListId()] end) end
    end
    Tip(list, "List", "What the tab lists. Plan: what the plan's picks buy at the AH, one group per pick, with what is still to buy and the plan's max price. Flips: the Flip tab's AH flips. Favorites and Watchlist: your lists (a watch's Drops to as Up to). Selection: what a row's menu sent with Show on Buy tab. Search: what the search box found.", "shift")
    list:Hide()
    c.list = list

    local leftOnly = FM.TextCheck(f, "Only what is left to buy")
    leftOnly:SetScript("OnClick", function(self)
        Settings().buyLeftOnly = self:GetChecked() and true or false
        if FM.TableFromTop then FM.TableFromTop("buy") end
        if FM.RefreshTable then FM.RefreshTable() end
    end)
    Tip(leftOnly, "Only what is left to buy", "Hides the rows whose Need is 0: what the plan or a flip buys and you have bought already.", "shift")
    leftOnly:Hide()
    leftOnly.label:Hide()
    c.leftOnly = leftOnly

    -- Enter in the search box on this tab: the text into the history and one browse query of the AH
    f.search:HookScript("OnEnterPressed", function(self) -- guide: buy.search
        if Shown() then Submit(self:GetText()) end
    end)
    f.buyControls = c
end

-- The panel's listing line frames (the list's initializer)
local function FillLine(frame, line)
    if not frame.cells then
        frame.tint = frame:CreateTexture(nil, "BACKGROUND")
        frame.tint:SetAllPoints()
        frame.tint:SetColorTexture(0.2, 0.9, 0.4, 0.14)
        frame.cells = {}
        for i, x in ipairs({ 4, 150, 230, 290 }) do
            local fs = Text(frame)
            fs:SetPoint("LEFT", frame, "LEFT", x, 0)
            frame.cells[i] = fs
        end
        frame.cells[1]:SetWidth(140)
        FM.TableTip(frame, function(self)
            local l = self.line
            if not (l and type(l.link) == "string") then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, l.link)
            if ok then GameTooltip:Show() end
        end, "hover")
    end
    frame.line = line
    frame.tint:SetShown(line.mark ~= nil)
    local own = line.own and (BLUE .. "yours|r ") or ""
    if type(line.link) == "string" then
        -- an item's auction: its name with "of the ...", its buyout, its time left, the running units
        frame.cells[1]:SetText(own .. line.link .. (line.qty > 1 and (GREY .. " x" .. Count(line.qty) .. "|r") or ""))
        frame.cells[2]:SetText(Money(line.unit))
        frame.cells[3]:SetText(GREY .. (IsNumber(line.left) and line.left > 0 and FM.FormatAge(line.left) or "-") .. "|r")
        frame.cells[4]:SetText(line.own and "" or (GREY .. Count(line.sum) .. "|r"))
    else
        frame.cells[1]:SetText(own .. Money(line.unit))
        frame.cells[2]:SetText("x" .. Count(line.qty))
        frame.cells[3]:SetText(line.own and "" or (GREY .. Count(line.sum) .. "|r"))
        frame.cells[4]:SetText(line.own and "" or (GREY .. Money(line.cost) .. "|r"))
    end
end

-- The listings panel right of the list (geo: x, top, bottom, w in the table frame)
local function CreatePanel(f, geo)
    local panel = CreateFrame("Frame", nil, f)
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", geo.x, geo.top)
    panel:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", geo.x + geo.w, geo.bottom)
    local edge = panel:CreateTexture(nil, "ARTWORK")
    edge:SetColorTexture(1, 1, 1, 0.15)
    edge:SetPoint("TOPLEFT", panel, "TOPLEFT", -8, 0)
    edge:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", -8, 0)
    edge:SetWidth(1)

    panel.icon = panel:CreateTexture(nil, "ARTWORK")
    panel.icon:SetSize(18, 18)
    panel.icon:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -2)
    panel.title = Text(panel, "GameFontHighlight")
    panel.title:SetPoint("LEFT", panel.icon, "RIGHT", 6, 0)
    panel.title:SetPoint("RIGHT", panel, "TOPRIGHT", -84, -11)

    local refresh = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    refresh:SetSize(76, 20)
    refresh:SetText("Refresh")
    refresh:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -1)
    refresh:SetScript("OnClick", function() -- guide: buy.refresh
        if U.selKey and Ask(U.selKey, true) then FM.RefreshTable() end
    end)
    refresh:SetMotionScriptsWhileDisabled(true)
    Tip(refresh, "Refresh", "Checks the selected item's listings at the AH again now (the tab checks a row again by itself after a minute at the earliest).", "hover")
    panel.refresh = refresh

    panel.info = Text(panel)
    panel.info:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -28)
    panel.info:SetPoint("RIGHT", panel, "TOPRIGHT", -2, -34)

    panel.heads = {}
    for i, x in ipairs({ 4, 150, 230, 290 }) do
        local fs = Text(panel, "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -48)
        panel.heads[i] = fs
    end
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -62)
    line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -62)
    line:SetHeight(1)

    local box = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -64)
    box:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 2)
    local bar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
    bar:SetHideIfUnscrollable(true)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(LINE_H)
    view:SetElementInitializer("Button", FillLine)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    panel.box = box

    panel.empty = Text(panel)
    panel.empty:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -72)
    panel.empty:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
    panel.empty:SetWordWrap(true)
    panel:Hide()
    return panel
end

local function UpdateBar() end -- set below (the panel and the bar update together)

-- The bar under the list and the panel (geo: x, y of its top left, w)
local function CreateBar(f, geo)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", geo.x, geo.y)
    bar:SetSize(geo.w, 44)
    local line = bar:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    line:SetHeight(1)

    bar.title = Text(bar, "GameFontHighlight")
    bar.title:SetPoint("LEFT", bar, "TOPLEFT", 4, -12)
    bar.title:SetWidth(170)

    local unitsLabel = Text(bar, "GameFontNormalSmall")
    unitsLabel:SetText("Units")
    unitsLabel:SetPoint("LEFT", bar, "TOPLEFT", 182, -12)
    local units = FM.NumberBox(bar, 6)
    units:SetSize(60, 20)
    units:SetJustifyH("RIGHT")
    units:SetPoint("LEFT", unitsLabel, "RIGHT", 8, 0)
    units:HookScript("OnTextChanged", function(self, userInput)
        if not (userInput and U.form) then return end
        U.form.units = tonumber(self:GetText()) or 0
        U.form.unitsSet = true
        UpdateBar()
    end)
    bar.units = units

    local upToLabel = Text(bar, "GameFontNormalSmall")
    upToLabel:SetText("Up to")
    upToLabel:SetPoint("LEFT", bar, "TOPLEFT", 300, -12)
    local upTo = CreateFrame("Frame", UPTO_NAME, bar, "MoneyInputFrameTemplate")
    upTo:SetPoint("LEFT", upToLabel, "RIGHT", 10, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(upTo, function()
            if U.writing or not U.form or not FM.MoneyInput then return end
            local value = FM.MoneyInput.Read(upTo)
            U.form.upTo = (value and value > 0) and value or nil
            U.form.upToSet = true
            UpdateBar()
        end)
    end
    bar.upTo = upTo

    bar.total = Text(bar)
    bar.total:SetPoint("LEFT", bar, "TOPLEFT", 540, -12)
    bar.total:SetPoint("RIGHT", bar, "TOPRIGHT", -150, -12)

    local open = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    open:SetSize(140, 24)
    open:SetText("Open in the AH")
    open:SetPoint("RIGHT", bar, "TOPRIGHT", -2, -22)
    open:SetScript("OnClick", function() -- guide: buy.open
        local key = U.selKey
        if not (key and FM.ahOpen) then return end
        local n, err = FM.SearchAH({ key })
        if not n then FM.PrintError("Failed to search the AH: " .. tostring(err)) end
    end)
    open:SetMotionScriptsWhileDisabled(true)
    bar.open = open

    bar.line = Text(bar)
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.line:SetPoint("RIGHT", open, "LEFT", -12, -11)

    Tip(units, "Units", "How many units to buy: the row's Need by default (1 without one). The listings they take up to Up to are marked on the right.", "shift")
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(upTo) or {}) do
        Tip(box, "Up to", "The most to pay per unit: the row's Up to by default, else the cheapest price now; empty, any price.", "shift")
    end
    Tip(open, "Open in the AH", "Searches the selected item at the Auction House: in Auctionator's Shopping tab when it is loaded, else in Blizzard's Buy list, where you buy it.", "hover")
    bar:Hide()
    return bar
end

-- The panel and the bar of the selected row, from the prices now
UpdateBar = function()
    local f = U.frame
    local bar, panel = f and f.buyBar, f and f.buyPanel
    if not (bar and bar:IsShown()) then return end
    local row = SelectedRow()
    local key = row and row.key
    local form = row and Form(row) or nil
    local p, at
    if key then p, at = PriceOf(key) end
    local take = form and FM.BuyTake(Ladder(p), form.units, form.upTo) or nil
    -- the bar
    bar.title:SetText(row and QualityName(key) or (GREY .. "No row selected|r"))
    if form then
        if not bar.units:HasFocus() then bar.units:SetText(tostring(form.units or "")) end
        local money = FM.MoneyInput
        if money and not money.Focused(bar.upTo) and money.Read(bar.upTo) ~= (form.upTo or 0) then
            U.writing = true
            money.Write(bar.upTo, form.upTo or 0)
            U.writing = false
        end
    else
        bar.units:SetText("")
    end
    bar.units:SetEnabled(form ~= nil)
    if FM.MoneyInput then FM.MoneyInput.Enabled(bar.upTo, form ~= nil) end
    if take and take.units > 0 then
        bar.total:SetText(LABEL .. "Total|r  " .. Money(take.total) .. GREY .. "  (" .. FM.FormatMoney(math_floor(take.avg + 0.5)) .. " each)|r"
            .. (take.short > 0 and (ORANGE .. "  only " .. Count(take.units) .. (form.upTo and " at or under Up to" or " listed") .. "|r") or ""))
    elseif form and (form.units or 0) > 0 and Ladder(p) then
        bar.total:SetText(LABEL .. "Total|r  " .. ORANGE .. (form.upTo and "none at or under Up to" or "none listed") .. "|r")
    else
        bar.total:SetText(LABEL .. "Total|r  " .. Money(nil))
    end
    bar.open:SetEnabled(key ~= nil and FM.ahOpen == true)
    local state = key and FM.SearchRequestState and FM.SearchRequestState(key)
    local why
    if not key then
        why = "Select a row: its listings show on the right."
    elseif not FM.ahOpen then
        why = "Open the Auction House: the prices then update live."
    elseif state then
        why = "Checking the price at the AH..."
    elseif at then
        why = "Checked " .. FM.FormatAge(FM.Now() - at) .. " ago."
    else
        why = "Prices of the latest snapshot: not checked live yet."
    end
    bar.line:SetText(GREY .. why .. "|r")
    -- the panel
    if not (panel and panel:IsShown()) then return end
    panel.icon:SetShown(key ~= nil)
    if key then
        panel.icon:SetTexture(FM.TableItemIcon and FM.TableItemIcon(key) or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    panel.title:SetText(row and QualityName(key) or (GREY .. "Listings|r"))
    panel.refresh:SetEnabled(key ~= nil and FM.ahOpen == true and not state)
    local lines = FM.BuyListingLines(p, take)
    local item = false
    for _, l in ipairs(lines) do
        if type(l.link) == "string" then item = true end
    end
    local heads = item and { "Auction", "Buyout", "Time left", "Units" } or { "Price", "Units", "Total units", "Total gold" }
    for i, fs in ipairs(panel.heads) do fs:SetText(heads[i]) end
    local info
    if not key then
        info = ""
    elseif at then
        local p2 = p or {}
        info = "Checked " .. FM.FormatAge(FM.Now() - at) .. " ago  ·  " .. Count((p2.qty or 0) + (p2.own or 0)) .. " listed"
            .. ((p2.own or 0) > 0 and (", " .. Count(p2.own) .. " yours") or "")
    elseif p and p.browse then
        info = "A browse search's cheapest only: select it at the AH for its listings."
    else
        local r = FM.R()
        local t = r.last and r.last.t
        info = t and ("Latest snapshot, " .. FM.FormatAge(FM.Now() - t) .. " ago: not checked live yet") or "Not seen on the AH yet"
    end
    panel.info:SetText(GREY .. info .. "|r")
    local sig = tostring(key) .. ":" .. tostring(at) .. ":" .. tostring(p) .. ":" .. tostring(take and take.units) .. ":" .. #lines
    if panel.sig ~= sig then
        panel.sig = sig
        if CreateDataProvider then panel.box:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition) end
    end
    local empty
    if not key then
        empty = "Select a row: its listings show here, cheapest first."
    elseif not lines[1] then
        empty = (p and p.browse) and "Select it at the AH: the tab checks its listings." or (at and "None listed." or "No listings seen yet.")
    end
    panel.empty:SetText(empty and (GREY .. empty .. "|r") or "")
    panel.empty:SetShown(empty ~= nil)
end
FM.BuyUpdateBar = function() UpdateBar() end

-- The tab's parts in the table window (ui/table/Frame.lua): the filter row's controls, the panel, the bar. geo: listW
-- (the list's width), top (the header row's top), barY (the bar's top), w (the inset's width)
function FM.BuyCreate(f, geo)
    U.frame = f
    CreateControls(f)
    local x = 14 + geo.listW + 18
    f.buyPanel = CreatePanel(f, { x = x, top = geo.top, bottom = geo.barY - 4, w = 14 + geo.w - x })
    f.buyBar = CreateBar(f, { x = 14, y = geo.barY, w = geo.w })
end

-- The filter row's controls right of the search box (ui/table/FilterRow.lua LayoutFilters)
function FM.BuyLayoutFilters(f)
    local c = f.buyControls
    if not c then return end
    c.recent:ClearAllPoints()
    c.recent:SetPoint("LEFT", f.search, "RIGHT", 8, 0)
    c.list:ClearAllPoints()
    c.list:SetPoint("LEFT", c.recent, "RIGHT", 8, 0)
    c.leftOnly.label:ClearAllPoints()
    c.leftOnly.label:SetPoint("LEFT", c.list, "RIGHT", 14, 0)
end

-- The tab's parts shown on the Buy tab only (ui/table/Render.lua)
function FM.BuyShow(f, on)
    on = on and true or false
    local c = f and f.buyControls
    if c then
        for _, w in ipairs({ c.recent, c.list, c.leftOnly, c.leftOnly.label }) do w:SetShown(on) end
        if on then
            c.leftOnly:SetChecked(Settings().buyLeftOnly ~= false)
            if c.leftOnly.Fit then c.leftOnly.Fit() end
            if c.list.GenerateMenu then c.list:GenerateMenu() end
        end
    end
    if f and f.buyPanel then f.buyPanel:SetShown(on) end
    if f and f.buyBar then f.buyBar:SetShown(on) end
    if on then UpdateBar() end
end

---------------------------------------------------------------- events

-- Draws the tab again soon (answers come one by one: at most four times a second)
local function Redraw()
    if U.redrawDue or not Shown() then return end
    U.redrawDue = true
    C_Timer.After(0.25, function()
        U.redrawDue = false
        if Shown() and FM.RefreshTable then FM.RefreshTable() end
    end)
end

-- The answer of a search (scan/Search.lua): the rows of the item and the panel follow
function FM.BuySearched(key)
    if U.keys[key] or key == U.selKey then Redraw() end
end

-- The browse query's answer (trade/Buy.lua): the Search list follows
function FM.BuyBrowsed()
    if ListId() == "search" then Redraw() end
end

FM.On("AUCTION_HOUSE_SHOW", function() U.shown = false end)
FM.On("AUCTION_HOUSE_CLOSED", function() U.shown = false end)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
    FM.On(event, function() UpdateBar() end)
end

-- Every half second: the queue fed while the tab shows at the AH; every second the bar's and the panel's ages
local elapsed, second = 0, 0
local clock = CreateFrame("Frame")
clock:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.5 then return end
    second = second + elapsed
    elapsed = 0
    local ok, err = pcall(Drive)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    if second >= 1 then
        second = 0
        UpdateBar()
    end
end)
