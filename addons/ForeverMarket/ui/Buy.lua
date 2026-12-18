local _, FM = ...

-- The Buy tab of the marketplace (FRV-97, the analysis FRV-493): lists and searches with live prices that stay while you
-- buy. Nothing of Auctionator's code is used. Its columns, rows, row tooltip, texts, filter-row controls, the listings
-- panel and the bar are FM fields here (the marketplace's files in ui/table/ have only the branches that call them); the
-- lists and the numbers are trade/Buy.lua's. Loaded before ui/table/.
--   * Layout: left the list (BUY_LIST_W wide), right the selected item's listings with Refresh, under both the bar:
--     Units, Up to, Total (avg each) and Buy (FRV-496)
--   * Buy (FM.BuyClick, the steps in trade/Purchase.lua): a commodity's units at one click when the server's price is at
--     most the total shown, at a second one ("Confirm <new total>", only for the row you see, Units and Up to locked
--     meanwhile) when it is above; an item sold per auction one auction per click, the cheapest at or under Up to or the
--     one clicked in the panel. Never yours, never above Up to or your gold, never from listings older than
--     FM.PRICE_FRESH seconds, never in combat, never while another purchase waits.
--     After a purchase Need, Cheapest and Listed follow at once; at Need 0 the next row with something to buy is selected
--     and the button stays where it is. A call the game blocked: Buy off until /reload, the button opens the item on
--     Blizzard's own Buy page instead
--   * A click on a row of another tab at the AH leads here (FRV-503, ui/table/Actions.lua): FM.BuyShowPlan a pick's group
--     of Plan, FM.BuyShowSelection a row's shopping list, FM.BuyShowList a whole list
--   * The filter row: the search box (typing shows the Search list; Enter also asks the AH, one browse query, and keeps
--     the text in the history), Recent (the last 30 texts searched), List (Plan, Flips, Favorites, Watchlist,
--     Selection, Search) and "Only what is left to buy" (hides the rows whose Need is 0)
--   * Rows: Item, Need, Up to, Cheapest (of others: green at or under Up to, orange above it; "~" before it while the
--     price is the latest snapshot's, not checked live yet), Listed; each column sorts, a group stays together
--   * Live prices: while the tab shows at the AH the search queue (scan/SearchQueue.lua) checks the selected row first,
--     then the list's rows in their order, QUEUE_KEEP of them waiting at a time and none again within a minute unless
--     Refresh; the answers (scan/Search.lua FM.live) price the rows and the listings at once. Every check ends on screen
--     (FRV-726): a price, "none listed", or the bar's line that the AH did not answer. Only an answer counts as checked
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
local SELECTED_AGAIN = 40 -- the selected row is checked again this often, so Buy never meets listings a minute old
local BOUGHT_AGAIN = 1.5 -- seconds after a purchase before its item is checked again (a click buys the next one at once)
local SAID_KEEP = 12     -- the bar names the last purchase this long
local CLICK_PAUSE = 0.5  -- after a stackable item was bought or the selection moved on by itself Buy takes no click this long:
                         -- a double click buys once
local ADVANCE_KEEP = 10  -- a purchase moves the selection on when its Need reaches 0 within this many seconds
local UPTO_NAME = "ForeverMarketBuyUpTo" -- MoneyInputFrameTemplate names its boxes after its frame

-- selected / selKey = the selected row's id and key; form = the bar's values for it ({ id, units, upTo, unitsSet,
-- upToSet }); askedT[key] = FM.Now() of the tab's last request of it; rows = the item rows shown, in their order (the
-- queue's order); keys = their keys as a set; variants = the keys of rows that are one "of the ..." of an item; auction =
-- the auction clicked in the panel (its ID); offer = what a click on Buy buys (Offer below); again[key] = when an item is
-- checked again after a purchase; said = { text, t } of the last purchase; advance = { pos, t } of a purchase of the
-- selected row; pausedAt = since when Buy takes no click (CLICK_PAUSE); want = the group whose first row a click on
-- another tab asked for
local U = { selected = nil, selKey = nil, form = nil, askedT = {}, rows = {}, keys = {}, variants = {}, shown = false,
    again = {} }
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

-- The item's name in its quality color (FRV-275, core/Store.lua); name: an Upgrades row's own, with its "of the ..."
local function QualityName(key, name)
    name = name or Name(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if IsNumber(quality) and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. name .. "|r" end
    end
    return WHITE .. name .. "|r"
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

local UpdateBar = function() end -- set below (the panel and the bar update together)

local function Shown()
    return FM.TableTabShown ~= nil and FM.TableTabShown() == "buy"
end

---------------------------------------------------------------- prices

-- The newest search answer of the item: a full one (FM.live) or the first batch of the tab's own search, sorted by price
-- (FM.livePartial), and its time; nil without any. bonus: what tells that variant's listings (FRV-727)
local function Searched(key, bonus)
    return FM.LiveAnswer(key, bonus, U.askedT[key])
end

-- The price info of an item: the newest search answer when it is newer than the latest snapshot (second value its
-- time), else the latest snapshot's view, else what a browse answer newer than the snapshot said ({ browse, min, qty }:
-- its cheapest listing, yours included, and its units). A search answer comes without what you bought of it since and
-- with the auctions that are gone marked (FM.PurchaseView); third value the answer as it came. bonus: of a row of one
-- "of the ..." variant
local function PriceOf(key, bonus)
    local r = FM.R()
    local live, liveT = Searched(key, bonus)
    local snapT = r.last and r.last.t or 0
    if live and liveT >= snapT then return FM.PurchaseView(key, live), liveT, live end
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

-- The last live check of an item that was answered, as a GetTime(), nil when never
local function Checked(key, bonus)
    local live, liveT = Searched(key, bonus)
    return live and GetTime() - math_max(0, FM.Now() - liveT) or nil
end

-- When an item was tried last, for the pace of the tab's checks: now while a check of it runs, else its last answer or the
-- end of a check that failed, so a failed one is not asked over and over (Refresh and a click on the row ask at once).
-- Another asker's check whose answer the tab cannot use (only a first batch) does not count: the tab asks itself then
local function Tried(key)
    if FM.SearchRequestState and FM.SearchRequestState(key, "buy") then return GetTime() end
    local at = Checked(key)
    local ended = FM.SearchRequestFailed and FM.SearchRequestFailed(key, "buy") and FM.SearchRequestEnded(key, "buy")
    return ended and (not at or ended.at > at) and ended.at or at
end

-- That the last check of an item failed (no answer, or refused, twice), nil when it did not
local function FailedText(key)
    if not (FM.SearchRequestFailed and FM.SearchRequestFailed(key, "buy")) then return nil end
    return "The AH did not answer the check of this item. Refresh tries again."
end

-- What the running check of an item waits for, else FailedText
local function CheckText(key)
    return FM.SearchRequestText and FM.SearchRequestText(key, "buy") or FailedText(key)
end

---------------------------------------------------------------- rows

-- The ladder of others of a price info (a browse answer has none); bonus: of one variant only, which the snapshot's view
-- does not tell apart
local function Ladder(p, bonus)
    if type(p) ~= "table" then return nil end
    if bonus then return p.list and (type(p.bonus) == "table" and p.bonus[bonus] or {}) or nil end
    return type(p.ladder) == "table" and p.ladder or nil
end

-- One row of a group's item
local function Row(group, item)
    local key, bonus = item.key, item.bonus
    local p, at = PriceOf(key, bonus)
    local row = { key = key, buy = true, id = group.id .. "|" .. key .. (bonus and ":" .. bonus or ""), group = group.id,
        groupTitle = group.title, need = item.need, upTo = item.upTo, at = at, live = at ~= nil, p = p, bonus = bonus,
        name = item.name }
    if bonus then
        -- one variant of an item ("of the ...", an Upgrades row): its own listings, before a search its scanned price
        local ladder = Ladder(p, bonus)
        row.cheapest = item.price
        if ladder then
            row.cheapest, row.listed = ladder[1] and ladder[1][1] or nil, 0
            for _, level in ipairs(ladder) do row.listed = row.listed + level[2] end
        end
    elseif p and p.browse then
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

-- Buy takes no click for a moment: one that comes now was meant for what was just bought
local function PauseClicks()
    U.pausedAt = GetTime()
    C_Timer.After(CLICK_PAUSE + 0.05, function() UpdateBar() end) -- the button comes on
end

local function ClicksPaused()
    return U.pausedAt ~= nil and GetTime() - U.pausedAt < CLICK_PAUSE
end

-- Another row (nil: none) is the bar's and the panel's: a price that waits for your second click was the last one's
local function Select(row)
    if row and row.id == U.selected then return end
    FM.PurchaseStop()
    U.selected, U.selKey = row and row.id or nil, row and row.key or nil
    U.form, U.auction, U.advance = nil, nil, nil
end

-- Whether a click could buy something of a row: units to buy, and listings of others at or under its Up to; unseen: units
-- to buy of an item without any price yet, which its check tells
local function HasBuy(row, unseen)
    if row.need and row.need <= 0 then return false end
    if unseen then return row.cheapest == nil and not row.live end
    return IsNumber(row.cheapest) and (row.upTo == nil or row.cheapest <= row.upTo)
end

-- The selection after the list was made again: the row a click on another tab asked for; after a purchase that brought
-- Need to 0 the next row with something to buy (from its place on, then from the top), else the next one without a price
-- yet; nothing once the row is gone, unless its purchase waits for the server's answer (the plan may count it a moment
-- before); a price that waits for your click is given up with its row
local function KeepSelected(rows)
    local index
    for i, row in ipairs(rows) do
        if row.id == U.selected then index = i end
    end
    if U.want then
        local want, first = U.want, nil
        U.want = nil
        for _, row in ipairs(rows) do
            if row.group == want then
                if IsNumber(row.need) and row.need > 0 then return Select(row) end
                first = first or row
            end
        end
        return Select(first)
    end
    local after = U.advance
    if after and GetTime() - after.t > ADVANCE_KEEP then after = nil end
    if after and not (index and (rows[index].need == nil or rows[index].need > 0)) then
        local from = index and index + 1 or after.pos
        for _, unseen in ipairs({ false, true }) do
            for step = 0, #rows - 1 do
                local i = (from - 1 + step) % #rows + 1
                if i ~= index and HasBuy(rows[i], unseen) then
                    PauseClicks()
                    return Select(rows[i])
                end
            end
        end
    end
    local pending = FM.PurchasePending()
    if not index and not (pending and pending.id_row == U.selected and pending.stage ~= "click") then Select(nil) end
end

-- The tab's rows (ui/table/Rows.lua returns them as they are): every group of the list shown, each sorted on its own
-- under its heading (a list of more than one group, and Plan); "Only what is left to buy" leaves out Need 0. lookup: the
-- rows alone, without headings and without changing what the tab shows (a sticky window, FM.TableTabRows)
function FM.BuyTabRows(levels, columns, lookup)
    if not lookup then FollowSearch() end
    local listId = ListId()
    local groups = FM.BuyGroups(listId, SearchText())
    local leftOnly = Settings().buyLeftOnly ~= false
    local out, items, keys, variants, pos = {}, {}, {}, {}, 0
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
                if row.bonus then variants[row.key] = true end
            end
        end
    end
    if not lookup then
        U.rows, U.keys, U.variants, U.groups = items, keys, variants, #groups
        KeepSelected(items)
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
        text = function(r) return QualityName(r.key, r.name) .. (FM.WatchMark and FM.WatchMark(r.key) or "") end,
        sort = function(r) return r.name or Name(r.key) end },
    { title = "Need", tip = "Need: the units still to buy; a purchase counts at once. Plan: what the pick's plan buys at the AH less what you bought for it since; Flips: the flip's units. \"-\": a list without a number (Favorites, Watchlist, Search).",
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
-- now); a value typed keeps until another row is selected (typed units less what a purchase bought of them)
local function Form(row)
    local form = U.form
    if not (form and form.id == row.id) then
        form = { id = row.id, key = row.key }
        U.form = form
    end
    -- a purchase of the row on its way: the bar keeps what it was asked for, also when a new plan changes the row
    local pending = FM.PurchasePending()
    if form.units and pending and pending.id_row == row.id then return form end
    -- not typed: they follow the purchases and the live answers
    if not form.unitsSet then form.units = IsNumber(row.need) and row.need or 1 end
    if not form.upToSet then form.upTo = row.upTo or row.cheapest end
    return form
end
FM.BuyForm = Form -- for the tests

-- The listings of a price info cheapest first, each { unit, qty, own, left, link, sum (units of others up to it),
-- cost (their gold), mark (units of it the take reaches), auctionID, gone (the server no longer has it), other (another
-- variant than bonus: not this row's) }: a search's every listing (an item's auctions with their links), the snapshot's
-- levels of others and yours. take: FM.BuyTake's answer for the bar's units
function FM.BuyListingLines(p, take, bonus)
    local lines = {}
    if type(p) ~= "table" then return lines end
    if type(p.list) == "table" then
        for _, e in ipairs(p.list) do
            lines[#lines + 1] = { unit = e.unit, qty = e.qty, own = e.own, left = e.left, link = e.link, auctionID = e.auctionID,
                gone = e.gone, other = bonus ~= nil and not e.own and e.bonus ~= bonus or nil }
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
        if not (line.own or line.gone or line.other) then
            local before = units
            units = units + line.qty
            cost = cost + line.qty * line.unit
            if before < takes then line.mark = math_min(line.qty, takes - before) end
        end
        line.sum, line.cost = units, cost
    end
    return lines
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
    tip:AddLine(QualityName(row.key, row.name))
    if row.groupTitle and row.group ~= "favs" and row.group ~= "watch" and row.group ~= "search" then
        tip:AddLine(GREY .. row.groupTitle .. "|r", 1, 1, 1, true)
    end
    -- Need, Up to and Listed are the columns' (FRV-551): the tooltip holds what no column shows
    tip:AddLine(" ")
    tip:AddLine(HEAD .. "Market|r")
    local p = row.p
    local ladder = Ladder(p, row.bonus)
    if ladder and ladder[1] then
        local parts = {}
        for i = 1, math_min(4, #ladder) do parts[#parts + 1] = Money(ladder[i][1]) .. " x" .. Count(ladder[i][2]) end
        Line(tip, "Others now", table.concat(parts, ", ") .. (#ladder > 4 and (GREY .. " ...|r") or ""))
    elseif p and p.browse then
        Line(tip, "Cheapest", Money(p.min) .. GREY .. "  (a browse search's, yours included)|r")
    else
        Line(tip, "Others now", GREY .. (row.live and "none listed" or "not seen") .. "|r")
    end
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
    FM.HintLine(tip, FM.GuideHint("buy.select", nil, row), r, g, b)
    FM.HintLine(tip, FM.GuideHint("row.link", nil, row), r, g, b)
    FM.RowCommonHints(tip, row, r, g, b)
    FM.HintLine(tip, FM.GuideHint("row.menu", "menu"), r, g, b)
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
    if id == "selection" then return "Nothing sent here yet: click a row in any tab, or right-click it > Show on Buy tab." end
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

-- Asks the search queue for an item for the tab (selected: the selected row, which somebody waits for; else one of the
-- list's rows, in the background). anew: what the last answer listed could not be bought
local function Ask(key, selected, anew)
    if not (type(key) == "string" and FM.ahOpen and FM.SearchRequest) then return false end
    if not selected and FM.SearchRequestState(key, "buy") then return false end
    local kind, told = FM.SearchKind(key, nil, U.variants[key])
    if not FM.SearchRequest(key, kind, "buy", selected, told, anew) then return false end
    U.askedT[key] = FM.Now()
    return true
end

-- The tab's requests leave the search queue; their items count as never asked, unless an answer came since
local function DropRequests()
    if FM.SearchRequestDrop then FM.SearchRequestDrop("buy") end
    for key, t in pairs(U.askedT) do
        local live = Searched(key)
        if not (live and live.t >= t) then
            U.askedT[key] = nil
        end
    end
end

-- An item is checked at the AH again, unless a check of it waits or is on its way already. renew: before its price gets
-- old, so the answer the tab has does not count as the check
local function Again(key, selected, renew)
    if FM.SearchRequestState(key, "buy") then return end
    local anew = renew or U.again[key] ~= nil
    U.again[key] = nil
    Ask(key, selected, anew)
end

-- While the tab shows at the AH: the selected row again every SELECTED_AGAIN seconds and an item just bought, then the
-- list's rows into the search queue in their order, QUEUE_KEEP of them waiting at a time; hidden, its requests that have
-- not gone out leave the queue, and a price that waits for your second click is given up
local function Drive()
    local shown = FM.ahOpen and Shown()
    if not shown then
        if U.shown then
            DropRequests()
            FM.PurchaseStop()
        end
        U.shown = false
        return
    end
    U.shown = true
    if not (FM.SearchRequestCount and FM.BuyQueueOrder) then return end
    if U.selKey then
        if FM.SearchRequestState(U.selKey, "buy") and not FM.SearchRequestAsked(U.selKey, "buy") then
            Ask(U.selKey, true) -- it waited as one of the list's rows when it became the selected one (FRV-728)
        end
        local at = Tried(U.selKey)
        if not at or GetTime() - at >= SELECTED_AGAIN then Again(U.selKey, true, at ~= nil) end
    end
    for key, at in pairs(U.again) do
        if GetTime() >= at then Again(key, key == U.selKey) end
    end
    local free = QUEUE_KEEP - FM.SearchRequestCount("buy")
    if free <= 0 then return end
    for _, key in ipairs(FM.BuyQueueOrder(U.rows, nil, GetTime(), Tried, false, free)) do Ask(key, false) end
end
FM.BuyDrive = Drive -- for the tests

-- A list chosen, a search or a selection sent: the tab's waiting requests go, it starts from its first row
local function ListChanged()
    DropRequests()
    Select(nil)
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
    Select(row)
    U.said, U.pausedAt = nil, nil
    local now = GetTime()
    local at = Checked(row.key, row.bonus)
    if not (IsNumber(at) and now - at < FM.PRICE_FRESH) then Ask(row.key, true) end
    if FM.RefreshTable then FM.RefreshTable() end
end

function FM.BuyIsSelected(row)
    return row ~= nil and row.id ~= nil and row.id == U.selected
end

-- Why the tab cannot show now: "hidden" (Settings > Tabs) or "closed" (the AH), nil when it can
local function CannotShow()
    if FM.TableTabChecked and not FM.TableTabChecked("buy") then return "hidden" end
    if not FM.ahOpen then return "closed" end
    return nil
end

-- The tab opened on one of its lists from its first row, the search box empty
local function ShowOn(listId)
    Settings().buyList = listId
    local T = FM.TableUI
    if T and T.view and T.view.search then T.view.search.buy = nil end
    Select(nil)
    U.said = nil
    DropRequests()
    if FM.TableFromTop then FM.TableFromTop("buy") end
    FM.OpenTable("buy")
end

-- A row's shopping list as the Selection list, the tab shown (a click on the row, its menu's "Show on Buy tab"). Returns
-- false and why ("hidden", "closed") when it cannot show
function FM.BuyShowSelection(title, keys, pick)
    local why = CannotShow()
    if why then return false, why end
    FM.BuySetSelection(title, keys, pick)
    U.want = "selection"
    ShowOn("selection")
    return true
end

-- A pick's group of the Plan list, its first row with something to buy selected (a click on the pick, FRV-503). Returns
-- false and why ("hidden", "closed", "none": the plan shown has no AH purchase of it, as one out of its scope)
function FM.BuyShowPlan(key)
    local why = CannotShow()
    if why then return false, why end
    local id = "pick:" .. tostring(key)
    for _, group in ipairs(FM.BuyGroups("plan")) do
        if group.id == id then
            U.want = id
            ShowOn("plan")
            return true
        end
    end
    return false, "none"
end

-- One of the tab's lists as it is (Favorites' "Search all at the AH")
function FM.BuyShowList(id)
    local why = CannotShow()
    if why then return false, why end
    ShowOn(id)
    return true
end

---------------------------------------------------------------- buying (FRV-496, trade/Purchase.lua)

local function InCombat()
    local yes = InCombatLockdown and InCombatLockdown()
    return yes and not FM.IsSecret(yes) and true or false
end

-- What a click on Buy buys of the selected row, from the prices the bar shows (p: the price info, at: its time, raw: the
-- answer as it came): { kind "c", units, shown (their total), take } or { kind "i", auction (its listing), units (how many
-- clicks are left) }; nil and why when it buys nothing
local function Offer(row, form, p, at, raw)
    if not row then return nil, "Select a row: its listings show on the right." end
    if not FM.ahOpen then return nil, "Open the Auction House: the prices then update live." end
    if FM.PurchaseBlocked() then
        return nil, "The game did not let the AddOn buy. Buy works again after /reload; until then \"Open in the AH\" lists the item on the Auction House's own Buy page."
    end
    if InCombat() then return nil, "Not in combat: buy once the fight is over." end
    local held = FM.PurchaseHeld()
    if held then return nil, "Buy waits: " .. held .. "." end
    if not at then return nil, CheckText(row.key) or "Prices of the latest snapshot: not checked live yet." end
    if FM.Now() - at >= FM.PRICE_FRESH then
        return nil, CheckText(row.key) or "These prices are over a minute old: they are checked again first."
    end
    local units, upTo, gold = form.units or 0, form.upTo, FM.PlayerGold()
    if units < 1 then
        return nil, IsNumber(row.need) and row.need <= 0 and "Nothing left to buy of it." or "Type how many units to buy."
    end
    local none = upTo and "Nothing of others at or under Up to." or "Nothing of others listed."
    if p.kind == "i" then
        local auction = FM.PurchaseNext(p, upTo, row.bonus, U.auction)
        if not auction then return nil, none end
        if gold and auction.unit > gold then return nil, "Your gold does not pay this auction." end
        return { kind = "i", id = row.id, key = row.key, bonus = row.bonus, auction = auction, units = units }
    end
    local ladder = Ladder(p, row.bonus)
    local take = FM.BuyTake(ladder, units, upTo, gold)
    if take.units < 1 then return nil, take.poor and "Your gold does not pay one unit." or none end
    return { kind = "c", id = row.id, key = row.key, units = take.units, shown = take.total, upTo = upTo, take = take,
        cap = FM.PurchaseCap(ladder, take.units, upTo), info = raw }
end
FM.BuyOffer = Offer -- for the tests

-- "20 Linen Cloth", an auction's link
local function What(p)
    return p.kind == "i" and (p.link or Name(p.key)) or (Count(p.units) .. " " .. Name(p.key))
end

local function Each(total, units)
    return Money(total) .. " (" .. Money(total / units) .. " each)"
end

-- The bar's words for a purchase that ended, nil when it has none (you chose something else, the AH closed)
local RESULT_TEXT = {
    bought = function(p)
        return GREEN .. "Bought " .. What(p) .. " for|r " .. Money(p.kind == "i" and p.buyout or p.quote or p.shown) .. GREEN .. ".|r"
    end,
    dearer = function(p)
        return "Nothing bought: the AH asks " .. Each(p.quote, p.units)
            .. (p.quote > p.upTo * p.units and ", above your Up to." or ", some of it maybe above your Up to.")
    end,
    gold = function(p) return "Nothing bought: the AH asks " .. Each(p.quote, p.units) .. ", more than your gold." end,
    noquote = function() return "Nothing bought: the AH sent no price." end,
    stray = function() return "Nothing bought: the price that came was not this purchase's." end,
    unavailable = function() return "Nothing bought: the AH no longer sells these units." end,
    expired = function(p) return "Nothing bought: the price of " .. Money(p.quote) .. " ran out before the second click." end,
    failed = function() return "Nothing bought: the AH refused it, someone was faster." end,
    other = function() return "Nothing bought: another window started a purchase." end,
    left = function(p) return "Nothing bought: the AH asked " .. Each(p.quote, p.units) .. ", more than the total shown." end,
    gone = function() return "Nothing bought: that auction is gone, the AH only still lists it." end,
    refused = function(p)
        local util = _G.AuctionHouseUtil
        local ok, text = pcall(function() return util.GetErrorText(p.detail) end)
        return "Nothing bought: " .. (ok and type(text) == "string" and text ~= "" and text or "the AH refused it.")
    end,
    noanswer = function() return "No answer from the AH: check your mail before you buy it again." end,
    combat = function() return "Nothing bought: a fight started." end,
    error = function() return "Nothing bought: the client refused the call." end,
}
-- after these the listings shown are not the AH's any more: the item is checked again at once
local CHECK_AGAIN = { dearer = true, gold = true, noquote = true, stray = true, unavailable = true, expired = true,
    left = true, failed = true, gone = true, refused = true, noanswer = true, error = true }

-- Whether the purchase's row is the one the bar shows: selected and still in the list (KeepSelected keeps the selection a
-- moment longer than the row)
local function Seen(p)
    local row = SelectedRow()
    return row ~= nil and row.id == p.id_row
end

-- A purchase of the tab moved on (p.result nil: its stage) or ended
local function OnPurchase(p)
    if not p.result then
        -- a dearer total asks for a click on the row you see: another one chosen, the row gone from the list (a search typed)
        -- or the tab hidden meanwhile, it is given up
        if p.stage == "click" and not (Seen(p) and FM.ahOpen and Shown()) then return FM.PurchaseStop("left") end
        return UpdateBar()
    end
    if p.result == "stopped" then return end -- you chose something else: the tab is being drawn for that
    local text = RESULT_TEXT[p.result]
    local of = p.result ~= "bought" and not Seen(p) and (What(p) .. ": ") or "" -- not the row you see
    U.said = text and { text = of .. text(p), t = GetTime() } or nil
    if p.result == "bought" then
        FM.BuyBought(p.key, p.units, p.bonus)
        local form = U.form
        if form and form.id == p.id_row and form.unitsSet then
            form.units = (form.units or 0) - p.units
            if form.units < 1 then form.unitsSet = nil end -- bought what you typed: Need again
        end
        if p.kind == "c" then PauseClicks() end -- auctions are bought one per click, as fast as you click
        if U.selected == p.id_row then U.advance = { pos = p.pos, t = GetTime() } end
        U.again[p.key] = GetTime() + BOUGHT_AGAIN
    elseif CHECK_AGAIN[p.result] then
        U.again[p.key] = GetTime()
    end
    if p.kind == "i" and U.auction == p.auctionID then U.auction = nil end
    if Shown() and FM.RefreshTable then FM.RefreshTable() end
    UpdateBar()
end

-- A click on Buy: the second click of a price that waits for it, else what the bar offers, exactly as it was drawn (what
-- the server asks is checked against it). true when a purchase call went out
function FM.BuyClick()
    local pending = FM.PurchasePending()
    if pending then
        if pending.owner ~= "buy" or not Seen(pending) then return false end
        return FM.PurchaseConfirm() -- only at stage "click", once the new total could be read
    end
    local offer = U.offer
    if not (offer and offer.id == U.selected) or ClicksPaused() then return false end
    -- the prices may have got old since the bar was drawn
    if FM.Now() - offer.at >= FM.PRICE_FRESH then
        UpdateBar()
        return false
    end
    U.said = nil
    local p = { owner = "buy", on = OnPurchase, key = offer.key, bonus = offer.bonus, id_row = offer.id, pos = 1 }
    for i, row in ipairs(U.rows) do
        if row.id == offer.id then p.pos = i end -- its place, for the row after it
    end
    if offer.kind == "i" then
        local a = offer.auction
        p.units, p.auctionID, p.buyout, p.listed, p.link = 1, a.auctionID, a.unit, a.listed or a.qty, a.link
        return FM.PurchaseAuction(p)
    end
    p.itemID = FM.ItemIDFromKey(offer.key)
    p.units, p.shown, p.cap, p.upTo, p.info = offer.units, offer.shown, offer.cap, offer.upTo, offer.info
    return FM.PurchaseCommodity(p)
end

-- The bar's second line: the purchase on its way, what the last one did, what the next click buys or why there is none
local function StatusText(offer, why, at)
    local pending = FM.PurchasePending()
    if pending and pending.owner == "buy" then
        if pending.stage == "click" then
            return ORANGE .. "The AH asks " .. "|r" .. Each(pending.quote, pending.units) .. ORANGE .. " now, not|r "
                .. Money(pending.shown) .. ORANGE .. ": Confirm buys at it.|r"
        end
        return GREY .. "Buying " .. What(pending) .. GREY .. "...|r"
    end
    local parts = {}
    if U.said and GetTime() - U.said.t < SAID_KEEP then parts[1] = U.said.text end
    if why then
        -- what the last purchase did says more than that the next price is being checked
        if not (parts[1] and FM.ahOpen) or FM.PurchaseBlocked() then parts[#parts + 1] = GREY .. why .. "|r" end
    elseif offer.kind == "i" then
        parts[#parts + 1] = GREY .. "Next: |r" .. (offer.auction.link or Name(offer.key)) .. GREY .. " for |r" .. Money(offer.auction.unit)
            .. (offer.units > 1 and (GREY .. ", one per click, " .. Count(offer.units) .. " to go|r") or "")
    else
        local take = offer.take
        if take.short > 0 then
            parts[#parts + 1] = ORANGE .. (take.poor and "Your gold pays " or "Only ") .. Count(take.units)
                .. (take.poor and "" or (offer.upTo and " at or under Up to" or " listed")) .. "|r"
        end
        parts[#parts + 1] = GREY .. "Checked " .. FM.FormatAge(FM.Now() - at) .. " ago|r"
    end
    return table.concat(parts, GREY .. "  ·  |r")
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
    FM.TourAnchor("table.buyList", list)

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
        -- an item's auction: the one the next click on Buy buys
        frame:SetScript("OnClick", function(self) FM.BuyChooseAuction(self.line) end) -- guide: buy.auction
    end
    frame.line = line
    frame.tint:SetShown(line.mark ~= nil or line.next == true)
    frame.tint:SetColorTexture(0.2, 0.9, 0.4, line.next and 0.32 or 0.14)
    frame:SetAlpha((line.gone or line.other) and 0.4 or 1)
    local own = line.own and (BLUE .. "yours|r ") or line.gone and (GREY .. "gone|r ") or ""
    local counted = not (line.own or line.gone or line.other)
    if type(line.link) == "string" then
        -- an item's auction: its name with "of the ...", its buyout, its time left, the running units
        frame.cells[1]:SetText(own .. line.link .. (line.qty > 1 and (GREY .. " x" .. Count(line.qty) .. "|r") or ""))
        frame.cells[2]:SetText(Money(line.unit))
        frame.cells[3]:SetText(GREY .. (IsNumber(line.left) and line.left > 0 and FM.FormatAge(line.left) or "-") .. "|r")
        frame.cells[4]:SetText(counted and (GREY .. Count(line.sum) .. "|r") or "")
    else
        frame.cells[1]:SetText(own .. Money(line.unit))
        frame.cells[2]:SetText("x" .. Count(line.qty))
        frame.cells[3]:SetText(counted and (GREY .. Count(line.sum) .. "|r") or "")
        frame.cells[4]:SetText(counted and (GREY .. Money(line.cost) .. "|r") or "")
    end
end

-- A click on an auction's line of the panel: the next click on Buy buys it (not yours, not one that is gone, not another
-- variant than the row's); clicked again, the cheapest one again
function FM.BuyChooseAuction(line)
    if not (line and line.auctionID) or line.own or line.gone or line.other then return false end
    U.auction = U.auction ~= line.auctionID and line.auctionID or nil
    UpdateBar()
    return true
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
        if not U.selKey then return end
        Ask(U.selKey, true)
        UpdateBar() -- what the check waits for shows at once
        FM.RefreshTable()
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
    FM.TourAnchor("table.buyPanel", panel)
    return panel
end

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
    bar.total:SetPoint("RIGHT", bar, "TOPRIGHT", -180, -12)

    -- Buy starts the purchase in its own OnClick (a click, as HasRestrictions asks)
    local buy = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    buy:SetSize(170, 30)
    buy:SetText("Buy")
    buy:SetPoint("RIGHT", bar, "TOPRIGHT", -2, -22)
    buy:SetScript("OnClick", function() -- guide: buy.buy
        if not FM.PurchaseBlocked() then
            FM.BuyClick()
        elseif U.selKey then
            if FM.BuyOpenInAH(U.selKey) then
                FM.Print("Searched it at the Auction House: its Buy tab lists it.")
            else
                FM.PrintError("Failed to search the Auction House.")
            end
        end
    end)
    buy:SetMotionScriptsWhileDisabled(true)
    bar.buy = buy

    bar.line = Text(bar)
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.line:SetPoint("RIGHT", buy, "LEFT", -12, -11)

    Tip(units, "Units", "How many units to buy: the row's Need by default (1 without one). The listings they take up to Up to are marked on the right.", "shift")
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(upTo) or {}) do
        Tip(box, "Up to", "The most to pay per unit: the row's Up to by default, else the cheapest price now; empty, any price.", "shift")
    end
    FM.TableTipHook(buy, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if FM.PurchaseBlocked() then
            GameTooltip:AddLine("Open in the AH")
            GameTooltip:AddLine("Searches the item at the Auction House: its own Buy tab lists it, where you buy it.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Buy")
            GameTooltip:AddLine("Stackable items: one click buys the units at the total shown. When the Auction House asks more, the button names the new total and a second click confirms it.", 1, 1, 1, true)
            GameTooltip:AddLine("Items sold per auction: one auction per click, the cheapest first or the one you clicked on the right.", 1, 1, 1, true)
            GameTooltip:AddLine("Never above Up to, never your own auctions. What you buy arrives by mail.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end, "hover")
    bar:Hide()
    return bar
end

-- The panel and the bar of the selected row, from the prices now
UpdateBar = function()
    local f = U.frame
    local bar, panel = f and f.buyBar, f and f.buyPanel
    if not (bar and bar:IsShown()) then return end
    local row = SelectedRow()
    local key, bonus = row and row.key, row and row.bonus
    local form = row and Form(row) or nil
    local p, at, raw
    if key then p, at, raw = PriceOf(key, bonus) end
    local ladder = Ladder(p, bonus)
    local take = form and FM.BuyTake(ladder, form.units, form.upTo, FM.PlayerGold()) or nil
    local pending = FM.PurchasePending()
    if pending and pending.owner ~= "buy" then pending = nil end
    local offer, why
    if not pending then offer, why = Offer(row, form, p, at, raw) end
    if offer then offer.at = at end
    U.offer = offer
    -- the bar
    bar.title:SetText(row and QualityName(key, row.name) or (GREY .. "No row selected|r"))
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
    -- locked while a purchase is on its way: "Confirm" buys what was asked for, not what is typed meanwhile
    local open = form ~= nil and not pending
    bar.units:SetEnabled(open)
    if FM.MoneyInput then FM.MoneyInput.Enabled(bar.upTo, open) end
    if take and take.units > 0 then
        bar.total:SetText(LABEL .. "Total|r  " .. Money(take.total) .. GREY .. "  (" .. FM.FormatMoney(math_floor(take.avg + 0.5)) .. " each)|r")
    elseif form and (form.units or 0) > 0 and ladder then
        bar.total:SetText(LABEL .. "Total|r  " .. ORANGE .. (form.upTo and "none at or under Up to" or "none listed") .. "|r")
    else
        bar.total:SetText(LABEL .. "Total|r  " .. Money(nil))
    end
    local confirm = pending and pending.stage == "click" and Seen(pending)
    if FM.PurchaseBlocked() then
        bar.buy:SetText("Open in the AH")
        bar.buy:SetEnabled(key ~= nil and FM.ahOpen == true)
    else
        bar.buy:SetText(confirm and ("Confirm " .. FM.FormatMoney(pending.quote)) or pending and "Buying..."
            or offer and ("Buy " .. Count(offer.kind == "i" and 1 or offer.units)) or "Buy")
        bar.buy:SetEnabled(confirm and FM.PurchaseReady() or offer ~= nil and not ClicksPaused())
    end
    bar.line:SetText(StatusText(offer, why, at))
    -- the panel
    if not (panel and panel:IsShown()) then return end
    panel.icon:SetShown(key ~= nil)
    if key then
        panel.icon:SetTexture(FM.TableItemIcon and FM.TableItemIcon(key) or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    panel.title:SetText(row and QualityName(key, row.name) or (GREY .. "Listings|r"))
    panel.refresh:SetEnabled(key ~= nil and FM.ahOpen == true) -- also while a check waits (FRV-728)
    local lines = FM.BuyListingLines(p, take, bonus)
    local item = false
    -- the auction the next click buys (or the one being bought) stands out
    local nextID = pending and pending.auctionID or offer and offer.kind == "i" and offer.auction.auctionID
    for _, l in ipairs(lines) do
        if type(l.link) == "string" then item = true end
        l.next = nextID and l.auctionID == nextID and not l.own or nil
    end
    local heads = item and { "Auction", "Buyout", "Time left", "Units" } or { "Price", "Units", "Total units", "Total gold" }
    for i, fs in ipairs(panel.heads) do fs:SetText(heads[i]) end
    local info
    if not key then
        info = ""
    elseif at then
        local p2 = p or {}
        -- a variant's row: its own listings, as the row counts them (yours are not told apart by variant; FRV-727)
        local yours = not bonus and p2.own or 0
        info = "Checked " .. FM.FormatAge(FM.Now() - at) .. " ago  ·  "
            .. Count((bonus and row.listed or p2.qty or 0) + yours) .. " listed" .. (yours > 0 and (", " .. Count(yours) .. " yours") or "")
    elseif p and p.browse then
        info = "A browse search's cheapest only: select it at the AH for its listings."
    else
        local r = FM.R()
        local t = r.last and r.last.t
        info = t and ("Latest snapshot, " .. FM.FormatAge(FM.Now() - t) .. " ago: not checked live yet") or "Not seen on the AH yet"
    end
    panel.info:SetText(GREY .. info .. "|r")
    local sig = table.concat({ tostring(row and row.id), tostring(at), tostring(p), tostring(take and take.units), #lines, tostring(nextID) }, ":")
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

-- The answer of a search (scan/Search.lua): the rows of the item and the panel follow. variant: it told that variant alone
function FM.BuySearched(key, variant)
    if not variant then FM.PurchaseListed(key) end -- the auction IDs after a PlaceBid, for the log
    if U.keys[key] or key == U.selKey then Redraw() end
end

-- A check of the item ended (scan/SearchQueue.lua): the bar names one that failed
function FM.BuyCheckEnded(key)
    if U.keys[key] or key == U.selKey then Redraw() end
end

-- The browse query's answer (trade/Buy.lua): the Search list follows
function FM.BuyBrowsed()
    if ListId() == "search" then Redraw() end
end

FM.On("AUCTION_HOUSE_SHOW", function() U.shown = false end)
FM.On("AUCTION_HOUSE_CLOSED", function() U.shown = false end)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_MONEY", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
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
