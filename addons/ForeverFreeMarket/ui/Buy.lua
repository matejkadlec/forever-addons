local _, FM = ...

-- The "Buying" tab of the Auction House window (FRV-97, the analysis FRV-493; a tab of the marketplace until 1.216,
-- FRV-806): lists and searches with live prices that stay while you buy. It is a view of the marketplace's table on a page
-- of its own (U.page, ui/ah/BuyPage.lua makes it). Nothing of Auctionator's code is used. Its columns, rows, row tooltip, texts, filter-row controls, the listings
-- panel and the bar are FM fields here (the marketplace's files in ui/table/ have only the branches that call them); the
-- lists and the numbers are trade/Buy.lua's. Loaded before ui/table/.
--   * Layout: the filter row (the search box right of the window's portrait), under it the search's line (FRV-732), then left the list (BUY_LIST_W wide), right the
--     selected item's listings with Refresh, under both the bar:
--     Units, Up to, Total (avg each) and Buy (FRV-496)
--   * Buy (FM.BuyClick, the steps in trade/Purchase.lua): a commodity's units at one click when the server's price is at
--     most the total shown, at a second one ("Confirm <new total>", only for the row you see, Units and Up to locked
--     meanwhile) when it is above; an item sold per auction one auction per click, the cheapest at or under Up to or the
--     one clicked in the panel. Never yours, never above Up to or your gold, never in combat, never while another
--     purchase waits
--   * An auction whose purchase ended without a clear answer (an error, or none; FRV-1034, FM.PurchaseUndecided): its line is
--     grey, nothing else of the item is bought and the item is checked, again and again while it is selected (Recheck),
--     until the AH's list or your gold tells what happened. Still listed: a click tries it again. The bar's line says what
--     happened until your next click
--   * One price check per selected row (FRV-934): Buy is grey until its answer comes, at most FM.CHECK_WAIT seconds when the
--     item has an older price (FirstCheck). From then on it stays on, however old the listings get: the server names the
--     price of a commodity and a dearer one asks for a second click, an auction is bought by its ID at its own buyout.
--     After a purchase Need, Cheapest and Listed follow at once; at Need 0 the next row with something to buy is selected
--     and the button stays where it is. A call the game blocked: Buy off until /reload, the button opens the item on
--     Blizzard's own Buy page instead
--   * Bid (FM.BuyBidClick, FRV-735), beside Buy with a money box while an auction that takes bids is clicked in the panel: one
--     bid per click, at least its lowest (the box's default), under its buyout, at most your gold, by the same rules as Buy.
--     A bid is no purchase: Need stays, nothing is booked
--   * A click on a row of another tab at the AH leads here (FRV-503, ui/table/Actions.lua): FM.BuyShowPlan a pick's group
--     of Plan, FM.BuyShowSelection a row's shopping list, FM.BuyShowList a whole list
--   * The search's line: the category (Blizzard's AuctionCategories as they are, read only), the level range, Filter (usable
--     only, qualities) and Search, for this session (trade/Buy.lua B.filter); nothing is asked before Enter or Search. A
--     long answer goes on while the list is at its end (Drive), one batch at a time
--   * The filter row: the search box (typing shows All items; Enter also asks the AH, one browse query, and keeps
--     the search in the history), Recent (the last 30 searches), List (Plan, Flips, Favorites, Watchlist,
--     Selection, Search, then your named lists with New, Import, Rename, Export and Delete, FRV-500, ui/BuyLists.lua),
--     "Only what is left to buy" (hides the rows whose Need is 0) and Check all
--   * Rows: Item, Need, Up to, Cheapest (of others: green at or under Up to, orange above it; "~" before it while the
--     price is the latest snapshot's or a browse search's, not checked live yet), Listed; each column sorts, a group
--     stays together
--   * Live prices: an item is searched (the search queue, scan/SearchQueue.lua) only when you ask (FRV-729), nothing by
--     time: a row selected by a click, sent by another tab or moved on to after a purchase, unless its live price is younger
--     than a minute (once more when a newer snapshot takes its live price away); Refresh; Check all (every row of the list once, in the background, QUEUE_KEEP waiting at a time); and once the
--     item a purchase bought or failed to buy. The answers (scan/Search.lua FM.live) price the rows and the listings at
--     once. Every check ends on screen (FRV-726): a price, "none listed", or the bar's line that the AH did not answer
--   * The listings panel: the selected row's listings cheapest first, a running total of units and gold, where they are
--     from and Refresh; the listings the bar's units take up to its price are marked. An item sold per auction lists each
--     auction with its name ("of the ..."), its buyout and its time left; of a variant's row only its variant's. Every
--     line reacts to a click or tells in its tooltip why it does not (line.state, FM.BuyListingLines; FRV-730): an
--     auction selects it (FRV-756), a price level sets Units and Up to down to it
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
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local BUY_LIST_W = 460   -- the list's width, from the window's inset (its columns: 180 + 55 + 85 + 85 + 55)
FM.BUY_LIST_W = BUY_LIST_W
local QUEUE_KEEP = 2     -- Check all's requests waiting in the search queue at a time
local BOUGHT_AGAIN = 1.5 -- seconds after a purchase before its item is checked again (a click buys the next one at once)
local SAID_KEEP = 12     -- the bar's word on the last purchase stands alone this long, then why Buy is off beside it
local RECHECK = 10       -- seconds between two checks of an item whose last purchase is undecided
local CLICK_PAUSE = 0.5  -- after a stackable item was bought, the selection moved on by itself, Up to rose or the auction you
                         -- selected went, Buy takes no click this long: a double click buys once
local ADVANCE_KEEP = 10  -- a purchase moves the selection on when its Need reaches 0 within this many seconds
local UPTO_NAME = "ForeverMarketBuyUpTo" -- MoneyInputFrameTemplate names its boxes after its frame
local BID_NAME = "ForeverMarketBuyBid"

-- selected / selKey / selBonus = the selected row's id, key and variant; form = the bar's values for it ({ id, units, upTo, unitsSet,
-- upToSet, held = the checked price Up to stays at, at = the time of its row's price, follow = that time when you asked
-- for a new one }); askedT[ask] = FM.Now() of the tab's last request of it (ask: AskId below, the key or one variant of it); rows = the item rows shown, in their order (the
-- order of Check all); keys = their keys as a set; asks[ask] = { key, bonus } of each;
-- picked, pickedTo = the auctions selected in the panel and the max price typed since (FRV-756, below), lines = the panel's lines as drawn; form.cleared = every price
-- level was unselected; offer = what a click on Buy buys (Offer
-- below); bid = the bid box's auction and amount ({ id, copper, typed }), bidOffer = what a click on Bid bids (BidOffer
-- below); first = the check of the row just selected ({ id, at = the time of the price it had, since }, FirstCheck below),
-- tried = the last row that was checked and the snapshot then ({ id, of }), resume = the tab was hidden before that check's
-- answer; again[ask] = { key, bonus, at }: when an item is checked again after a purchase; said = { text, t } of the last purchase; advance = { pos, t } of a purchase of the selected
-- row; pausedAt = since when Buy takes no click (CLICK_PAUSE); want = the group whose first row a click on another tab
-- asked for; sent = the selected row is to be checked (Drive); all = Check all on its way ({ keys, at, t, list, waits }),
-- allSent = another tab's button asked for it
local U = { selected = nil, selKey = nil, form = nil, askedT = {}, rows = {}, keys = {}, asks = {}, shown = false,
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

-- The list shown (settings.buyList, account-wide), Plan when none or one that is gone is saved
local function ListId()
    local id = Settings().buyList
    return FM.BuyListName(id) and id or "plan"
end

-- The search box's text (the page's view keeps it, ui/table/)
local function SearchText()
    local text = U.page and U.page.search.buy
    return type(text) == "string" and text or ""
end
local function SetSearchText(text)
    if U.page then U.page.search.buy = text end
end

local UpdateBar = function() end -- set below (the panel and the bar update together)

local function Shown()
    return U.page ~= nil and U.page.frame:IsVisible() == true
end

-- Draws the page again with new rows
local function Refresh()
    if U.page then FM.RefreshTable(U.page) end
end

-- What a check asks for: an item, or one "of the ..." variant of it (FRV-759), as one word
local function AskId(key, bonus)
    return bonus and bonus ~= "" and key .. "|" .. bonus or key
end

---------------------------------------------------------------- prices

-- The newest search answer of the item: a full one (FM.live) or the first batch of the tab's own search, sorted by price
-- (FM.livePartial), and its time; nil without any. bonus: what tells that variant's listings (FRV-727)
local function Searched(key, bonus)
    return FM.LiveAnswer(key, bonus, U.askedT[AskId(key, bonus)], true)
end

-- The price info of an item: the newest search answer when it is newer than the latest snapshot (second value its
-- time), else the latest snapshot's view, else what a browse answer newer than the snapshot said ({ browse, min, qty }:
-- its cheapest listing, yours included, and its units; on All items that goes before the snapshot when it is newer:
-- the search just told it). A search answer comes without what you bought of it since and
-- with the auctions the server does not find marked (FM.PurchaseView); third value the answer as it came. bonus: of a row of one
-- "of the ..." variant
local function PriceOf(key, bonus)
    local r = FM.HouseR()
    local live, liveT = Searched(key, bonus)
    local snapT = r.last and r.last.t or 0
    if live and liveT >= snapT then return FM.PurchaseView(key, live), liveT, live end
    local seen, seenT = nil, nil
    if FM.BuyBrowseOf then seen, seenT = FM.BuyBrowseOf(key, bonus) end
    seen = seen and IsNumber(seen.min) and { browse = true, min = seen.min, qty = seen.qty } or nil
    if seen and seenT >= snapT and ListId() == "search" then return seen, nil end
    if r.last and FM.FpView then
        if U.viewOf ~= r.last then U.view, U.viewOf = FM.FpView(r.last), r.last end
        local p = U.view.Get(key)
        if p then return p, nil end
    end
    if seen then return seen, nil end
    local min = FM.liveMin and FM.liveMin[key]
    if type(min) == "table" and IsNumber(min.t) and min.t >= snapT and IsNumber(min.min) then
        return { browse = true, min = min.min, qty = min.qty }, nil
    end
    return nil, nil
end
FM.BuyPriceOf = PriceOf -- for the tests

-- That the last check of an item failed (no answer, or refused, twice), nil when it did not
local function FailedText(key, bonus)
    if not (FM.SearchRequestFailed and FM.SearchRequestFailed(key, "buy", bonus)) then return nil end
    return "The AH did not answer the check of this item. Refresh tries again."
end

-- What the running check of an item waits for, else FailedText
local function CheckText(key, bonus)
    return FM.SearchRequestText and FM.SearchRequestText(key, "buy", bonus) or FailedText(key, bonus)
end

---------------------------------------------------------------- rows

-- The ladder of others of a price info (a browse answer has none); bonus: of one variant only, which the snapshot's view
-- does not tell apart
local function Ladder(p, bonus)
    if type(p) ~= "table" then return nil end
    if bonus then return p.list and (type(p.bonus) == "table" and p.bonus[bonus] or {}) or nil end
    return type(p.ladder) == "table" and p.ladder or nil
end

local function RowId(group, item)
    return group.id .. "|" .. item.key .. (item.bonus and ":" .. item.bonus or "")
end

-- An item's "Drops to" price of its watch, nil without one
local function DropsTo(key)
    local w = FM.WatchOf and FM.WatchOf(key)
    return type(w) == "table" and IsNumber(w.d) and w.d or nil
end

-- Whether more of the item can be listed at or under upTo (nil: at any price) than a search's answer shows: the first batch
-- of a longer one has every listing under p.upTo (nil: not sorted by price) and tells nothing from there up (FRV-899)
local function MoreListed(p, upTo)
    return type(p) == "table" and p.partial == true and not (upTo and IsNumber(p.upTo) and p.upTo > upTo)
end

-- One row of a group's item
local function Row(group, item)
    local key, bonus = item.key, item.bonus
    local p, at = PriceOf(key, bonus)
    local row = { key = key, buy = true, id = RowId(group, item), group = group.id,
        groupTitle = group.title, need = item.need, upTo = item.upTo, at = at, live = at ~= nil, p = p, bonus = bonus,
        name = item.name, saved = item.saved }
    if bonus then
        -- one variant of an item ("of the ...", an Upgrades row): its own listings, before a search its scanned price or
        -- what the browse search said of it
        local ladder = Ladder(p, bonus)
        row.cheapest = item.price
        if p and p.browse then row.cheapest, row.listed = p.min, p.qty end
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
    if at then row.bidOnly = #FM.PurchaseBids(p, bonus) end -- auctions without a buyout (FRV-735): in no price
    row.more = at and MoreListed(p) or nil -- Listed is only what the answer's first batch has ("60+")
    return row
end

-- What a row is sorted by, kept on it: the values of the sort levels' columns and its name
local function ReadSort(row, levels, columns)
    local v = {}
    for k, level in ipairs(levels or {}) do
        local col = columns and columns[level.col]
        v[k] = col and col.sort and col.sort(row) or nil
    end
    row.sortValues, row.sortName = v, Name(row.key)
end

-- Whether row a stands before b (both read by ReadSort): empty values last, the name breaks ties, as the table sorts its tabs
local function Before(a, b, levels)
    local va, vb = a.sortValues, b.sortValues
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
    if a.sortName ~= b.sortName then return a.sortName < b.sortName end
    return a.id < b.id
end

-- A group's rows sorted by the sort levels
local function SortRows(rows, levels, columns)
    for _, row in ipairs(rows) do ReadSort(row, levels, columns) end
    table_sort(rows, function(a, b) return Before(a, b, levels) end)
end

---------------------------------------------------------------- every item of the snapshot (FRV-936)

local ALL = { id = "search", title = "All items" }
local ALL_NUMBERS = { "cheapest", "listed", "more", "upTo", "at", "live", "bidOnly" } -- what a redraw can change of a row

-- An item's row of the whole list: like Row's, from trade/BuyAll.lua's two numbers while only the snapshot tells of it (its
-- price info, p, is read when its tooltip or the panel asks)
local function AllRow(all, key)
    local min = FM.liveMin and FM.liveMin[key]
    if FM.live[key] or FM.livePartial and FM.livePartial[key] or min or FM.BuyBrowseOf and FM.BuyBrowseOf(key) then
        return Row(ALL, { key = key, upTo = DropsTo(key) })
    end
    return { key = key, buy = true, id = RowId(ALL, { key = key }), group = ALL.id, groupTitle = ALL.title, upTo = DropsTo(key),
        live = false, cheapest = all.min[key], listed = all.qty[key] }
end

-- The keys whose row of the whole list anything but the snapshot can change: those searched, browsed or watched
local function AllMoving()
    local out = {}
    local r = FM.HouseR()
    for _, of in ipairs({ FM.live or {}, FM.livePartial or {}, FM.liveMin or {}, type(r.watchlist) == "table" and r.watchlist or {},
        type(FM.buyData.browse) == "table" and FM.buyData.browse.keys or {} }) do
        for key in pairs(of) do out[key] = true end
    end
    return out
end

-- The rows of the whole list, sorted. Thousands of them: made and sorted once per snapshot and sort (U.whole), a redraw
-- makes the moving ones again and puts those that changed at their new place
local function AllRows(all, levels, columns)
    local sig = {}
    for i, level in ipairs(levels or {}) do sig[i] = tostring(level.col) .. (level.desc and "-" or "+") end
    sig = table.concat(sig, " ")
    local whole, moving = U.whole, AllMoving()
    if not (whole and whole.all == all and whole.sig == sig) then
        local rows, byKey = {}, {}
        for i, key in ipairs(all.keys) do
            rows[i] = AllRow(all, key)
            byKey[key] = rows[i]
        end
        SortRows(rows, levels, columns)
        for i, row in ipairs(rows) do row.listPos = i end
        U.whole = { all = all, sig = sig, rows = rows, byKey = byKey, moving = moving }
        return rows
    end
    local changed, gone, looked = {}, {}, {}
    for _, keys in ipairs({ moving, whole.moving }) do -- (one that moved before may be the snapshot's again)
        for key in pairs(keys) do
            local was = whole.byKey[key]
            if was and not looked[key] then
                looked[key] = true
                local row = AllRow(all, key)
                local same = true
                for _, field in ipairs(ALL_NUMBERS) do same = same and row[field] == was[field] end
                if same then
                    was.p = row.p
                else
                    ReadSort(row, levels, columns)
                    changed[#changed + 1], gone[was], whole.byKey[key] = row, true, row
                end
            end
        end
    end
    whole.moving = moving
    if not changed[1] then return whole.rows end
    table_sort(changed, function(a, b) return Before(a, b, levels) end)
    local rest, rows = {}, {}
    for _, row in ipairs(whole.rows) do
        if not gone[row] then rest[#rest + 1] = row end
    end
    local from = 1
    for _, row in ipairs(changed) do
        local low, high = from, #rest + 1 -- the first of rest that stands after it
        while low < high do
            local mid = math_floor((low + high) / 2)
            if Before(row, rest[mid], levels) then high = mid else low = mid + 1 end
        end
        for i = from, low - 1 do rows[#rows + 1] = rest[i] end
        rows[#rows + 1], from = row, low
    end
    for i = from, #rest do rows[#rows + 1] = rest[i] end
    for i, row in ipairs(rows) do row.listPos = i end
    whole.rows = rows
    return rows
end

-- Whether the list shown is every item of the snapshot
local function WholeShown()
    return ListId() == "search" and FM.BuyIsAll(SearchText())
end

-- Typing into the search box shows All items with what is found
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
    U.selected, U.selKey, U.selBonus = row and row.id or nil, row and row.key or nil, row and row.bonus or nil
    U.form, U.picked, U.pickedTo, U.advance, U.first = nil, nil, nil, nil, nil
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
        U.want, U.sent = nil, true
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
                    U.sent = true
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
    if WholeShown() then
        local all = FM.BuyAllItems(FM.BuyAllRead)
        local rows = all and AllRows(all, levels, columns) or {}
        if not lookup then
            U.rows, U.keys, U.asks, U.groups = rows, all and all.set or {}, {}, 1
            KeepSelected(rows)
        end
        return rows
    end
    U.whole = nil -- (its rows are thousands: kept only while they show)
    local listId = ListId()
    local groups = FM.BuyGroups(listId, SearchText())
    local leftOnly = Settings().buyLeftOnly ~= false
    local waits = U.picked and next(U.picked) and U.selected -- auctions you selected wait: their row stays also at Need 0
    local out, items, keys, asks, pos = {}, {}, {}, {}, 0
    for _, group in ipairs(groups) do
        local rows = {}
        for _, item in ipairs(group.items or {}) do
            if not (leftOnly and IsNumber(item.need) and item.need <= 0) or waits == RowId(group, item) then
                rows[#rows + 1] = Row(group, item)
            end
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
                asks[AskId(row.key, row.bonus)] = { key = row.key, bonus = row.bonus }
            end
        end
    end
    if not lookup then
        U.rows, U.keys, U.asks, U.groups = items, keys, asks, #groups
        KeepSelected(items)
    end
    return out
end

---------------------------------------------------------------- columns

local function CheapestText(r)
    if not IsNumber(r.cheapest) then
        return GREY .. ((r.live and (r.bidOnly > 0 and "only bids" or "none listed")) or "-") .. "|r"
    end
    local color
    if IsNumber(r.upTo) then color = r.cheapest <= r.upTo and GREEN or ORANGE end
    return (r.live and "" or (GREY .. "~ |r")) .. Money(r.cheapest, color)
end

FM.BUY_COLUMNS = {
    -- the eye of a price watch after the name (FRV-145)
    { title = "Item", width = 180, align = "LEFT",
        text = function(r) return QualityName(r.key, r.name) .. (FM.WatchMark and FM.WatchMark(r.key) or "") end,
        sort = function(r) return r.name or Name(r.key) end },
    { title = "Need", tip = "Need: the units still to buy; a purchase counts at once. Plan, and a pick shown on Selection: what the pick's plan buys at the AH less what you bought for it since; Flips: the flip's units; a list of yours: the number you typed below, less what you bought from it since you logged in. \"-\": a list without a number (Favorites, Watchlist, Search).",
        width = 55, text = function(r) return IsNumber(r.need) and Count(r.need) or (GREY .. "-|r") end,
        sort = function(r) return r.need end },
    { title = "Up to", tip = "Up to: the most to pay per unit. Plan: the plan's max price; Flips: the price the flip buys up to; a list of yours: the price you typed; else the \"Drops to\" price of the item's price watch.",
        width = 85, text = function(r) return Money(r.upTo) end, sort = function(r) return r.upTo end },
    { title = "Cheapest", tip = "Cheapest: the cheapest unit of others now. Green: at or under Up to; orange: above it. \"~\": not checked live, the latest snapshot's price or the search's. Select the row, or use Check all.",
        width = 85, text = CheapestText, sort = function(r) return r.cheapest end },
    { title = "Listed", tip = "Listed: the units of others on the AH (yours are named in the row tooltip). \"60+\": the AH sent only the cheapest part of a longer list.", width = 55,
        text = function(r) return IsNumber(r.listed) and Count(r.listed) .. (r.more and "+" or "") or (GREY .. "-|r") end,
        sort = function(r) return r.listed end },
}

---------------------------------------------------------------- the bar's numbers and the listings

local function InCombat()
    local yes = InCombatLockdown and InCombatLockdown()
    return yes and not FM.IsSecret(yes) and true or false
end

-- Whether Buy waits for the check of the row just selected (FRV-934), whose live price is of time at (nil: none): until an
-- answer changed that, or the check ended without one; at most FM.CHECK_WAIT seconds, a fight not counted
local function FirstCheck(row, at)
    if U.sent then return not (at and FM.Now() - at < FM.PRICE_FRESH) end -- (it goes out in a moment)
    local first = U.first
    if not (first and first.id == row.id) then return false end
    if at ~= first.at or not FM.SearchRequestAsked(row.key, "buy", row.bonus) then
        U.first = nil
        return false
    end
    if InCombat() then first.since = GetTime() end
    return GetTime() - first.since < FM.CHECK_WAIT
end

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
    if not form.upToSet then
        -- a row without a max price of its own: the cheapest price of its first live answer, which only falls by itself:
        -- it rises with the answer to a check you asked for (follow), never with the one after a purchase or another
        -- search's, so the next click buys no dearer listing the bar moved on to. Read from the answer the offer is made
        -- of, not from the row, which the list makes again a moment later: no offer comes without its held price
        local p, at = PriceOf(row.key, row.bonus)
        local ladder = at and Ladder(p, row.bonus)
        local cheapest = ladder and ladder[1] and ladder[1][1]
        local waits = FirstCheck(row, at)
        if U.first and U.first.id == row.id then form.follow = U.first.at or 0 end -- its answer tells the price anew
        if cheapest and not waits then
            if form.follow and at ~= form.follow then form.held, form.follow = nil, nil end
            form.held = math_min(form.held or cheapest, cheapest)
        end
        local upTo = row.upTo or form.held or cheapest or row.cheapest
        -- it rose: a click on its way was meant for what the bar showed before
        if form.upTo and upTo and upTo > form.upTo then PauseClicks() end
        form.upTo, form.at = upTo, at
    end
    return form
end
FM.BuyForm = Form -- for the tests

-- You asked for the selected row's price (Refresh): its default Up to follows the answer, also up
local function FollowAnswer()
    if U.form then U.form.follow = U.form.at or 0 end
end

-- The auctions selected in the panel (FRV-756): U.picked = { [auction ID] = { n = units of its line to buy (0: the units typed
-- do not reach it), unit = its buyout, nil without one } }. nil: none by hand, so Buy takes the cheapest at or under Up to;
-- empty: you unselected every one, so Buy takes none. U.pickedTo = the max price you typed since you selected: the dearer
-- ones wait unbought (they are green again once the price allows them: every digit typed is a price of its own)

-- The bar's max price: the form's, or the dearest auction selected when that is above it and you typed none since
local function UpTo(form)
    local upTo = form.upTo
    if U.picked and U.pickedTo then return upTo end
    for _, pick in pairs(form.upTo and U.picked or {}) do
        if pick.n > 0 and pick.unit and pick.unit > upTo then upTo = pick.unit end
    end
    return upTo
end

-- Units shared out over auctions ({ { n, left } } cheapest first): one of each while they last, the rest to the cheapest
local function Share(list, units)
    for _, pick in ipairs(list) do
        pick.n = math_min(1, units)
        units = units - pick.n
    end
    for _, pick in ipairs(list) do
        local more = math_min(units, pick.left - pick.n)
        pick.n, units = pick.n + more, units - more
    end
end

-- The listings of a price info cheapest first, each { state, unit, qty, left, link, auctionID, sum (units of others up to
-- it), cost (their gold), mark (units of it the take reaches), upto (units of others at or under its price), tried (how your
-- last click on it ended without it, FM.AuctionTried), ghost (the server does not find it: in no sum) }. state is
-- what a click on the line does, or why it does nothing (FRV-730):
--   "buy"     an auction you can buy: the next one to buy
--   "level"   a price level of a stackable good: the bar's units and max price down to it
--   "own"     yours
--   "unsure"  its purchase ended without a clear answer: a newer list tells (tried says how, FM.AuctionTried)
--   "bid"     an auction without a buyout (bidOnly, no unit; BidLines below): the next one to bid on
--   "old"     a snapshot's, not checked live
--   "others"  the last line of a variant's row: n = the auctions of the item's other variants, which are not listed
-- p: a search's every listing (an item's auctions with their links) or the snapshot's levels of others and yours; live: it
-- is a search's. take: FM.BuyTake's answer for the bar's units. bonus: of a row of one "of the ..." variant; seen: that
-- variant's snapshot prices (FM.BuySnapshotPrices), its lines until a search tells its listings (the snapshot's levels mix every
-- variant)
function FM.BuyListingLines(p, take, bonus, live, seen)
    local lines, others = {}, 0
    if type(p) == "table" and type(p.list) == "table" then
        for _, e in ipairs(p.list) do
            local of = e.bonus or FM.ListingBonus(e)
            if bonus ~= nil and of ~= bonus and not (e.own and of == nil) then
                if not e.ghost then others = others + e.qty end
            else
                local how = not e.own and FM.AuctionTried(e.auctionID) or nil
                lines[#lines + 1] = { unit = e.unit, qty = e.qty, left = e.left, link = e.link, auctionID = e.auctionID,
                    minBid = e.minBid, myBid = e.myBid, tried = how, ghost = e.ghost,
                    state = e.own and "own" or not live and "old" or p.kind ~= "i" and "level"
                        or e.auctionID and (how and how ~= "again" and "unsure" or "buy") or "old" }
            end
        end
    elseif bonus ~= nil then
        for i, unit in ipairs(not live and seen or {}) do lines[i] = { unit = unit, qty = 0, state = "old" } end
    elseif type(p) == "table" and type(p.ladder) == "table" then
        for _, level in ipairs(p.ladder) do
            lines[#lines + 1] = { unit = level[1], qty = level[2], state = live and p.kind ~= "i" and "level" or "old" }
        end
        for unit, n in pairs(type(p.ownLevels) == "table" and p.ownLevels or {}) do
            lines[#lines + 1] = { unit = unit, qty = n, state = "own" }
        end
        table_sort(lines, function(a, b)
            if a.unit ~= b.unit then return a.unit < b.unit end
            return (a.state == "own" and 1 or 0) < (b.state == "own" and 1 or 0)
        end)
    end
    local units, cost = 0, 0
    local takes = take and take.units or 0
    for _, line in ipairs(lines) do
        if line.state ~= "own" and not line.ghost then
            local before = units
            units = units + line.qty
            cost = cost + line.qty * line.unit
            if before < takes and line.qty > 0 and line.state ~= "unsure" then line.mark = math_min(line.qty, takes - before) end
        end
        line.sum, line.cost = units, cost
    end
    for i = #lines, 1, -1 do
        local after = lines[i + 1]
        lines[i].upto = after and after.unit == lines[i].unit and after.upto or lines[i].sum
    end
    if others > 0 then lines[#lines + 1] = { state = "others", n = others } end
    return lines
end

-- The auctions without a buyout of a search's answer (FRV-735) after the lines of the priced ones: no sum counts them, those
-- of other variants join the last line's number
local function BidLines(lines, p, key, bonus)
    local others = lines[#lines] and lines[#lines].state == "others" and table.remove(lines) or { state = "others", n = 0 }
    for _, e in ipairs(type(p) == "table" and type(p.bids) == "table" and p.bids or {}) do
        local of = e.bonus or FM.ListingBonus(e)
        if bonus ~= nil and of ~= bonus and not (e.own and of == nil) then
            others.n = others.n + e.qty
        else
            local how = not e.own and FM.AuctionTried(e.auctionID) or nil
            lines[#lines + 1] = { bidOnly = true, qty = e.qty, left = e.left, link = e.link, name = Name(key), auctionID = e.auctionID,
                minBid = e.minBid, myBid = e.myBid, tried = how, state = e.own and "own" or how and how ~= "again" and "unsure"
                    or e.auctionID and e.minBid and "bid" or "old" }
        end
    end
    if others.n > 0 then lines[#lines + 1] = others end
end

-- The snapshot's prices of a variant's row, cheapest first: what it saw of that variant, else the row's own price
function FM.BuySnapshotPrices(row)
    local prices = {}
    for _, g in ipairs(FM.HouseListings(row.key) or {}) do
        if g.bonus == row.bonus then prices[#prices + 1] = g.buyout end
    end
    if not prices[1] then prices[1] = row.cheapest end
    table_sort(prices)
    return prices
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
-- (above: under the item's own tooltip, which has its name)
function FM.BuyTooltipLines(tip, row, above)
    if not above then tip:AddLine(QualityName(row.key, row.name)) end
    if row.groupTitle and not row.saved and row.group ~= "favs" and row.group ~= "watch" and row.group ~= "search" then
        if above then tip:AddLine(" ") end
        tip:AddLine(GREY .. row.groupTitle .. "|r", 1, 1, 1, true)
    end
    -- Need, Up to and Listed are the columns' (FRV-551): the tooltip holds what no column shows
    tip:AddLine(" ")
    tip:AddLine(HEAD .. "Market|r")
    local p = row.p or PriceOf(row.key, row.bonus)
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
        Line(tip, "At or under Up to", Count(under) .. (MoreListed(p, row.upTo) and "+" or "") .. GREY .. " units of others|r")
    end
    tip:AddLine(GREY .. (row.at and ("Prices of a search " .. FM.FormatAge(FM.Now() - row.at) .. " ago.")
        or (p and p.browse and "Prices of a browse search" or "Prices of the latest snapshot")
            .. ", not checked live. Select the row, or use Check all.") .. "|r", 1, 1, 1, true)
end

-- The hints at the bottom of the hover tooltip, each from the help source (FM.GuideHint)
function FM.BuyHints(tip, row, tab)
    local r, g, b = 0.4, 0.75, 1
    FM.HintLine(tip, FM.GuideHint("buy.select", nil, row, tab), r, g, b)
    FM.HintLine(tip, FM.GuideHint("row.link", nil, row, tab), r, g, b)
    FM.RowCommonHints(tip, row, r, g, b, tab)
    FM.HintLine(tip, FM.GuideHint("row.menu", "menu", nil, tab), r, g, b)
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
    if id == "selection" then return "Nothing sent here yet: click a row in any tab, or right-click it > Show on Buying tab." end
    if id ~= "search" then return "Nothing on this list yet: right-click a row in any tab > Add to list." end
    local text = SearchText()
    if WholeShown() then
        local _, reads = FM.BuyAllItems()
        return reads and "Reading the prices of the latest scan..."
            or "No scan of the Auction House yet. Type an item's name in the search box or choose a category: Search or Enter asks the Auction House."
    end
    local state = FM.BuyBrowseState(text)
    if state == "asked" then return "The Auction House is asked. Nothing comes? Press Search again." end
    if state then return "Nothing on the Auction House matches this search." end
    local filter = FM.BuyFilter()
    if text == "" and not filter.path then
        return "Type an item's name in the search box, or choose a category, then Search: levels and Filter alone do not ask the Auction House."
    end
    if FM.BuyNarrow(filter) then return "Press Search to ask the Auction House." end
    return string_format("No item named like \"%s\" yet.", text) .. (FM.ahOpen and " Press Search to ask the Auction House." or "")
end

-- The footer's count on All items of an AH answer: "120 items, more on scrolling", and of a narrowed one that came
-- whole "All 342 items"; nil: as on every list
function FM.BuyFooterCount(count)
    if ListId() ~= "search" or WholeShown() then return nil end
    local state = FM.BuyBrowseState(SearchText())
    local items = Count(count) .. (count == 1 and " item" or " items")
    if state == "more" then return items .. ", more on scrolling" end
    if state == "all" and count > 1 and FM.BuyBrowseNarrow() then return "All " .. items end
    return nil
end

-- "  ·  12 of 20 checked live" at the AH (the footer, ui/table/Layout.lua), and what Check all waits for
function FM.BuyFooterNote()
    if not FM.ahOpen then return "  ·  prices from the latest snapshot until the AH opens" end
    local live = 0
    for _, row in ipairs(U.rows) do
        if row.live then live = live + 1 end
    end
    if WholeShown() then return "  ·  prices of the latest scan, " .. Count(live) .. " checked live" end
    return string_format("  ·  %d of %d checked live", live, #U.rows) .. (U.all and U.all.waits and "  ·  " .. U.all.waits or "")
end

---------------------------------------------------------------- the queue

-- Asks the search queue for an item for the tab (selected: the selected row, which somebody waits for; else in the
-- background). anew: the last answer does not count as the check; bonus: of a row of one variant
local function Ask(key, selected, anew, bonus)
    if not (type(key) == "string" and FM.ahOpen and FM.SearchRequest) then return false end
    if not selected and FM.SearchRequestState(key, "buy", bonus) then return false end
    local kind, told = FM.SearchKind(key, nil, bonus ~= nil)
    if not FM.SearchRequest(key, kind, "buy", selected, told, anew, bonus) then return false end
    U.askedT[AskId(key, bonus)] = FM.Now()
    return true
end

-- The tab's requests leave the search queue (background: Check all's only); their items count as never asked, unless an
-- answer came since
local function DropRequests(background)
    U.all, U.allSent = nil, nil
    if FM.SearchRequestDrop then FM.SearchRequestDrop("buy", background) end
    for id, t in pairs(U.askedT) do
        local key, bonus = id:match("^([^|]+)|?(.*)$")
        bonus = bonus ~= "" and bonus or nil
        local _, at = Searched(key, bonus)
        if not (at and at >= t) and not FM.SearchRequestState(key, "buy", bonus) then U.askedT[id] = nil end
    end
end

-- The selected row is checked, unless its live price is younger than a minute; always while it is not clear what the last
-- purchase of the item did (Recheck goes on then)
local function CheckSelected()
    local row = SelectedRow()
    if not row then return end
    local _, at = PriceOf(row.key, row.bonus)
    U.tried, U.first = { id = row.id, of = FM.HouseR().last }, nil
    local undecided = FM.PurchaseUndecided(row.key) ~= nil
    if at and FM.Now() - at < FM.PRICE_FRESH and not undecided then return end
    U.recheckAt = undecided and GetTime() + RECHECK or nil
    if Ask(row.key, true, undecided or nil, row.bonus) then U.first = { id = row.id, at = at, since = GetTime() } end
end

-- Whether the selected row lost its live price since its check: a newer snapshot came (a deep scan, the feed), so it is
-- checked once more. Never twice for one snapshot, also when the AH does not answer
local function PriceLost()
    local tried, last = U.tried, FM.HouseR().last
    if not tried or tried.id ~= U.selected or tried.of == last then return false end
    local row = SelectedRow()
    if not row then return false end
    tried.of = last
    local _, at = PriceOf(row.key, row.bonus)
    return at == nil
end

-- Where an item is in Check all (FM.BuyCheckAllNext): its check ended, or any search answered it, since the click; one that
-- waits tells what for
local function AllState(id)
    local all = U.all
    local key, bonus = all.asks[id].key, all.asks[id].bonus
    local state, why = FM.SearchRequestState(key, "buy", bonus)
    if state then
        if state == "queued" and why ~= "answer" and why ~= "throttle" then all.waits = all.waits or FM.SearchRequestText(key, "buy", bonus) end
        return "running"
    end
    local ended = FM.SearchRequestEnded(key, "buy", bonus)
    if ended and ended.at >= all.at then return "done" end
    local _, liveT = Searched(key, bonus)
    return liveT and liveT >= all.t and "done" or nil
end

-- Check all goes on: its next items into the search queue; over once every one had its check, or with another list
local function DriveAll()
    local all = U.all
    if all.list ~= ListId() then return DropRequests(true) end
    local waited = all.waits
    all.waits = nil
    local free = QUEUE_KEEP - FM.SearchRequestCount("buy")
    local ids, left = FM.BuyCheckAllNext(all.keys, U.asks, AllState, free)
    for _, id in ipairs(ids) do Ask(all.asks[id].key, false, nil, all.asks[id].bonus) end
    if left == 0 then U.all = nil end
    if left == 0 or all.waits ~= waited then Refresh() end
end

-- The selected row's item is checked until it is clear what its last purchase did (FM.PurchaseUndecided): from the moment a
-- list can tell, every RECHECK seconds. The variant that was clicked is asked for when the row is of another one
local function Recheck()
    local m = U.selKey and FM.PurchaseUndecided(U.selKey)
    local now = GetTime()
    if not m or now < m.at or (U.recheckAt and now < U.recheckAt) then return end
    local bonus = U.selBonus and m.bonus or nil
    if FM.SearchRequestState(U.selKey, "buy", bonus) then return end
    if Ask(U.selKey, true, true, bonus) then U.recheckAt = now + RECHECK end
end

-- Every half second while the tab shows at the AH: what you asked for goes into the search queue (the row another tab
-- sent, Check all) and the item of a purchase; hidden, its requests that have not gone out leave the queue, and a price
-- that waits for your second click is given up. Nothing starts by time (FRV-729)
local function Drive()
    local shown = FM.ahOpen and Shown()
    if not shown then
        if U.shown then
            U.resume = U.sent or U.first ~= nil
            DropRequests()
            FM.PurchaseStop()
        end
        U.shown, U.sent, U.first, U.again = false, nil, nil, {}
        return
    end
    U.shown = true
    if U.resume or PriceLost() then U.resume, U.sent = nil, true end
    if U.sent then
        U.sent = nil
        CheckSelected()
        UpdateBar()
    end
    for id, again in pairs(U.again) do
        -- (the answer the tab has does not count: it lists what was bought or could not be)
        if GetTime() >= again.at and not FM.SearchRequestState(again.key, "buy", again.bonus) then
            U.again[id] = nil
            Ask(again.key, again.key == U.selKey and again.bonus == U.selBonus, true, again.bonus)
        end
    end
    Recheck()
    if U.allSent then FM.BuyCheckAll() end
    if U.all then DriveAll() end
    -- a search's answer on All items is scrolled to its end, and the AH has more
    local T = FM.TableUI
    if ListId() == "search" and not WholeShown() and FM.BuyBrowseState(SearchText()) == "more" and T.ListAtEnd and T.ListAtEnd({ id = "buy" }, U.page) then
        FM.BuyBrowseMore()
    end
end
FM.BuyDrive = Drive -- for the tests

-- Check all (its button; Favorites' "Search all at the AH"): every row of the list shown once; while it runs: stops it
function FM.BuyCheckAll()
    U.allSent = nil
    if U.all then
        DropRequests(true)
    elseif not WholeShown() then -- (thousands of searches)
        local keys, seen = {}, {}
        for _, row in ipairs(U.rows) do
            local id = AskId(row.key, row.bonus)
            if not seen[id] then
                seen[id] = { key = row.key, bonus = row.bonus }
                keys[#keys + 1] = id
            end
        end
        if not (keys[1] and FM.ahOpen) then return end
        U.all = { keys = keys, asks = seen, at = GetTime(), t = FM.Now(), list = ListId() }
        DriveAll()
    end
    UpdateBar()
    Refresh()
end

-- A list chosen, a search or a selection sent: the tab's waiting requests go, it starts from its first row
local function ListChanged()
    DropRequests()
    Select(nil)
    if FM.TableFromTop then FM.TableFromTop("buy") end
    Refresh()
end

local function SetList(id)
    if not FM.BuyListName(id) then return end
    Settings().buyList = id
    -- another list than All items: the search box empties (its text would show All items again)
    if id ~= "search" then SetSearchText(nil) end
    ListChanged()
end
FM.BuySetList = SetList

-- What you type on the bar for a row of a named list is kept with the list (FRV-500): field "need" or "upTo"
local function KeepWithList(field, value)
    local row = SelectedRow()
    if not (row and row.saved) then return end
    FM.BuyListSet(row.saved, field, value)
    Refresh()
end

-- A row was clicked: it is the bar's and the panel's row; at the AH it is checked unless it was within a minute
function FM.BuySelect(row)
    if not (row and row.key) then return end
    Select(row)
    local form, pending = U.form, FM.PurchasePending()
    if form and not form.upToSet and not (pending and pending.id_row == row.id) then
        form.held, form.upTo = nil, nil -- clicked again: the cheapest price now (not in the middle of its purchase)
    end
    U.said, U.pausedAt, U.sent = nil, nil, nil
    CheckSelected()
    Refresh()
end

function FM.BuyIsSelected(row)
    return row ~= nil and row.id ~= nil and row.id == U.selected
end

-- Why the tab cannot show now: "hidden" (FM.BuyTabOn: Settings > Tabs) or "closed" (the AH), nil when it can
local function CannotShow()
    if not FM.BuyTabOn() then return "hidden" end
    if not FM.ahOpen then return "closed" end
    return nil
end

-- The tab opened on one of its lists from its first row, the search box empty
local function ShowOn(listId)
    Settings().buyList = listId
    SetSearchText(nil)
    Select(nil)
    U.said = nil
    DropRequests()
    if FM.TableFromTop then FM.TableFromTop("buy") end
    FM.OpenTable("buy") -- selects its tab in the Auction House window
end

-- A row's shopping list as the Selection list, the tab shown (a click on the row, its menu's "Show on Buying tab"). Returns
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

-- One of the tab's lists as it is; checkAll: with Check all (Favorites' "Search all at the AH")
function FM.BuyShowList(id, checkAll)
    local why = CannotShow()
    if why then return false, why end
    ShowOn(id)
    U.allSent = checkAll
    return true
end

---------------------------------------------------------------- buying (FRV-496, trade/Purchase.lua)

-- Why nothing can be bought or bid on now with prices of time at (nil: no live ones), nil when it can
local function NotNow(row, at)
    if not row then return "Select a row: its listings show on the right." end
    if not FM.ahOpen then return "Open the Auction House: the prices then update live." end
    if FM.PurchaseBlocked() then
        return "The game did not let the AddOn buy. Buy works again after /reload; until then \"Open in the AH\" lists the item on the Auction House's own Buy page."
    end
    if InCombat() then return "Not in combat: buy once the fight is over." end
    local held = FM.PurchaseHeld()
    if held then return "Buy waits: " .. held .. "." end
    if FM.PurchaseUndecided(row.key) then
        return FailedText(row.key, row.bonus) or "Buy waits: the list is checked for what the last click did."
    end
    if FirstCheck(row, at) then return CheckText(row.key, row.bonus) or "Checking the price at the AH..." end
    if not at then return CheckText(row.key, row.bonus) or "Not checked live yet: Refresh checks the price." end
    return nil
end

-- The auctions selected by hand, from the prices shown: those to buy, cheapest first, each { e (its listing), n (units to
-- buy), left, over (above the price you typed: n is 0), pick },
-- and those without a buyout; nil without a selection. One that is not there any more is in neither
local function Picked(p, bonus)
    if not U.picked then return nil end
    local buys, bids = {}, {}
    for i, e in ipairs(FM.PurchaseAuctions(p, bonus)) do
        local pick = U.picked[e.auctionID]
        if pick then
            local left = FM.AuctionLeft(e)
            local over = U.pickedTo ~= nil and e.unit > U.pickedTo
            buys[#buys + 1] = { e = e, n = over and 0 or math_min(pick.n, left), left = left, over = over, pick = pick, pos = i }
        end
    end
    table_sort(buys, function(a, b)
        if a.e.unit ~= b.e.unit then return a.e.unit < b.e.unit end
        return a.pos < b.pos
    end)
    for _, b in ipairs(FM.PurchaseBids(p, bonus)) do
        if U.picked[b.auctionID] then bids[#bids + 1] = b end
    end
    return buys, bids
end

-- The one auction selected, a listing that can be bought or, without a buyout, bid on: the bid box is its; nil with none
-- or several
local function Chosen(buys, bids)
    local one
    for _, b in ipairs(buys or {}) do
        if b.n > 0 then
            if one then return nil end
            one = b.e
        end
    end
    if bids and bids[1] then return not (one or bids[2]) and bids[1] or nil end
    return one
end

-- The selection follows the AH's answers: an auction that is not listed any more leaves it, one with fewer units left
-- counts those. With the last one gone the cheapest is next again, and a click on its way to one of them buys nothing.
-- live: p is a search's answer; a snapshot lists no auctions, so it takes none away. The first part of a longer list
-- (p.partial) tells only of the auctions under the price it reached (p.upTo, nil when it is not sorted by price)
local function FollowPicked(p, bonus, live)
    local buys, bids = Picked(p, bonus)
    if not (buys and live and next(U.picked)) then return buys, bids end
    local there, lost = {}, false
    for _, b in ipairs(buys) do
        there[b.e.auctionID] = true
        b.pick.n = math_min(b.pick.n, b.left)
    end
    for _, b in ipairs(bids) do there[b.auctionID] = true end
    for id, pick in pairs(U.picked) do
        local told = not p.partial or pick.unit and p.upTo and pick.unit < p.upTo
        if not there[id] and told then U.picked[id], lost = nil, true end
    end
    if lost then PauseClicks() end
    if not next(U.picked) then
        U.picked, U.pickedTo = nil, nil
        return nil
    end
    return buys, bids
end

-- Whether auctions you selected wait and none of them can be bought now: a newer snapshot or the first part of a long list
-- does not tell of them, or all are above the price you typed
local function PickedWait(buys)
    for _, b in ipairs(buys or {}) do
        if not b.over then return false end
    end
    for _, pick in pairs(buys and U.picked or {}) do
        if pick.unit then return true end
    end
    return false
end

-- What the selected auctions cost, as FM.BuyTake tells it: every one at its own price, whatever Up to says
local function PickedTake(buys)
    local ladder, units = {}, 0
    for _, b in ipairs(buys) do
        if b.n > 0 then ladder[#ladder + 1], units = { b.e.unit, b.n }, units + b.n end
    end
    return FM.BuyTake(ladder, units, nil, FM.PlayerGold())
end

-- A purchase of an auction ended: one unit less of it to buy, none of one that is not listed any more or that the server
-- does not find. Nothing left of the selection: the cheapest is next again, and not by a click meant for the selection. One
-- that can still be bought stays selected, also one not found before whose click the AH never got
local function PickedDone(p)
    local ghost = p.result == "again" and select(2, FM.AuctionTried(p.auctionID))
    if p.result == "lost" or ghost then PauseClicks() end -- (Buy goes on to another one)
    local pick = U.picked and U.picked[p.auctionID]
    if not pick or not (p.result == "bought" or p.result == "lost" or ghost) then return end
    if p.result == "bought" then pick.n = pick.n - 1 end
    if p.result == "lost" or ghost then pick.n = 0 end
    if pick.n < 1 or FM.AuctionLeft({ auctionID = p.auctionID, qty = p.listed }) < 1 then U.picked[p.auctionID] = nil end
    for _, other in pairs(U.picked) do
        if other.n > 0 and not (U.pickedTo and other.unit and other.unit > U.pickedTo) then return end
    end
    U.picked, U.pickedTo = nil, nil
    PauseClicks()
end

-- What a click on Buy buys of the selected row, from the prices the bar shows (p: the price info, at: its time, raw: the
-- answer as it came): { kind "c", units, shown (their total), take } or { kind "i", auction (its listing), units (how many
-- clicks are left) }; nil and why when it buys nothing
local function Offer(row, form, p, at, raw)
    local no = NotNow(row, at)
    if no then return nil, no end
    local units, upTo, gold = form.units or 0, UpTo(form), FM.PlayerGold()
    local buys, bids = Picked(p, row.bonus)
    if buys then
        local first, n = nil, 0
        for _, b in ipairs(buys) do
            if b.n > 0 then first, n = first or b.e, n + b.n end
        end
        if not first then
            return nil, bids[2] and "No buyout: select one of these auctions to bid on it."
                or bids[1] and "No buyout: this auction only takes bids."
                or buys[1] and (buys[1].over and "Nothing you selected is at or under Up to." or "Type how many units to buy.")
                or next(U.picked) and "The auctions you selected are not in the listings shown yet."
                or "Nothing selected: click an auction on the right."
        end
        if gold and first.unit > gold then return nil, "Your gold does not pay this auction." end
        return { kind = "i", id = row.id, key = row.key, bonus = row.bonus, auction = first, units = n }
    end
    if units < 1 then
        return nil, form.cleared and "Nothing selected: click a price on the right or type how many units to buy."
            or IsNumber(row.need) and row.need <= 0 and "Nothing left to buy of it." or "Type how many units to buy."
    end
    local none = upTo and "Nothing of others at or under Up to." or "Nothing of others listed."
    if row.bidOnly and row.bidOnly > 0 and not IsNumber(row.cheapest) then
        none = "Only auctions without a buyout: click one on the right to bid on it."
    end
    if p.kind == "i" then
        local auction = FM.PurchaseNext(p, upTo, row.bonus)
        if not auction then
            if FM.PurchaseAuctions(p, row.bonus, upTo)[1] then
                none = "The AH lists these auctions but does not find them: click one on the right to try it again."
            end
            return nil, none
        end
        if gold and auction.unit > gold then return nil, "Your gold does not pay this auction." end
        return { kind = "i", id = row.id, key = row.key, bonus = row.bonus, auction = auction, units = units }
    end
    local ladder = Ladder(p, row.bonus)
    local take = FM.BuyTake(ladder, units, upTo, gold)
    if take.units < 1 then return nil, take.poor and "Your gold does not pay one unit." or none end
    return { kind = "c", id = row.id, key = row.key, units = take.units, shown = take.total, upTo = upTo, take = take,
        cap = FM.PurchaseCap(ladder, take.units, upTo), info = raw, more = MoreListed(p, upTo) }
end
FM.BuyOffer = Offer -- for the tests

-- The bid box of the auction you clicked: its lowest bid until you type one. One that rises with a new answer takes no
-- click for a moment: that one was meant for the bid shown before. A bid of yours taken shows until the answer that lists it
local function BidForm(auction)
    if not (auction and IsNumber(auction.minBid)) then
        U.bid = nil
    elseif not (U.bid and U.bid.id == auction.auctionID) then
        U.bid = { id = auction.auctionID, copper = auction.minBid }
    elseif not U.bid.typed and U.bid.copper ~= auction.minBid and not FM.BidState(auction.auctionID) then
        U.bid.copper = auction.minBid
        PauseClicks()
    end
    return U.bid
end

-- What a click on Bid does: { id, key, auction, bid, at }; nil and why not
local function BidOffer(row, auction, at)
    local form = U.bid
    if not (row and auction and form) or NotNow(row, at) then return nil end -- (Buy's line says the rest)
    if FM.BidState(auction.auctionID) or auction.myBid then return nil, "Your bid is the highest on this auction." end
    if form.copper < auction.minBid then return nil, "The lowest bid on this auction is " .. FM.FormatMoney(auction.minBid) .. "." end
    if auction.unit and form.copper >= auction.unit then return nil, "Use Buy: the bid reaches the buyout." end
    local gold = FM.PlayerGold()
    if gold and form.copper > gold then return nil, "Your gold does not pay this bid." end
    return { id = row.id, key = row.key, bonus = row.bonus, auction = auction, bid = form.copper, at = at }
end

-- "20 Linen Cloth", an auction's link
local function What(p)
    return p.kind == "i" and (p.link or Name(p.key)) or (Count(p.units) .. " " .. Name(p.key))
end

local function Each(total, units)
    return Money(total) .. " (" .. Money(total / units) .. " each)"
end

-- The AH's own words for an error (p.detail: its number)
local function ErrorText(p)
    local util = _G.AuctionHouseUtil
    local ok, text = pcall(function() return util.GetErrorText(p.detail) end)
    return ok and type(text) == "string" and text ~= "" and (text:gsub("%.$", "")) or nil
end

-- A PlaceBid that ended without a clear answer (trade/Purchase.lua UNDECIDED), and what became of it. was = "Not bought" or
-- "No bid placed", retry = the button that tries it again
local CHECKED = ". The list is checked before anything else is bought."
local function Undecided(was, retry)
    return {
        noanswer = function() return "No answer from the AH yet" .. CHECKED end,
        gone = function() return "The AH did not find that auction" .. CHECKED end,
        refused = function(p) return "The AH says: " .. (ErrorText(p) or "refused") .. CHECKED end,
        again = function(p)
            local _, ghost = FM.AuctionTried(p.auctionID)
            if ghost then
                return was .. ": the AH lists it but does not find it. " .. retry .. " leaves it out until you click it on the right."
            end
            local why = p.first == "gone" and "the AH did not find it" or p.first == "refused" and (ErrorText(p) or "the AH refused it")
                or "no answer came"
            if p.unseen then return was .. ": " .. why .. ", and your gold is still there." end
            return was .. ": " .. why .. ". It is still listed: " .. retry .. " tries it again."
        end,
        over = function() return was .. ": it is not listed any more." end, -- (no result: "again", and a later list without it)
        lost = function(p)
            if p.sure then return was .. ": it is not listed any more, and your gold is still there." end
            return "The AH gave no answer and shows it no more: your mail tells whether you got it."
        end,
        dropped = function() return "The AH dropped it, click again." end,
        nottaken = function() return "The AH did not take the click: click again." end,
    }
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
    -- (a commodity's confirm: an auction's own texts below)
    noanswer = function() return "No answer from the AH: check your mail before you buy it again." end,
    combat = function() return "Nothing bought: a fight started." end,
    error = function() return "Nothing bought: the client refused the call." end,
}
-- The same for a bid
local BID_TEXT = {
    placed = function(p)
        return GREEN .. "Bid|r " .. Money(p.bid) .. GREEN .. " on " .. What(p) .. GREEN .. ": bound until you are outbid or win.|r"
    end,
    error = function() return "No bid placed: the client refused the call." end,
}
local AUCTION_TEXT = Undecided("Not bought", "Buy")
for result, text in pairs(Undecided("No bid placed", "Bid")) do BID_TEXT[result] = text end

local function ResultText(p)
    return p.bid and BID_TEXT[p.result] or p.kind == "i" and AUCTION_TEXT[p.result] or not p.bid and RESULT_TEXT[p.result] or nil
end

-- after these the listings shown are not the AH's any more: the item is checked again at once
local CHECK_AGAIN = { dearer = true, gold = true, noquote = true, stray = true, unavailable = true, expired = true,
    left = true, failed = true, noanswer = true, error = true }

-- Whether the purchase's row is the one the bar shows: selected and still in the list (KeepSelected keeps the selection a
-- moment longer than the row)
local function Seen(p)
    local row = SelectedRow()
    return row ~= nil and row.id == p.id_row
end

-- The item of a purchase is checked again in so many seconds
local function CheckAgain(p, wait)
    U.again[AskId(p.key, p.bonus)] = { key = p.key, bonus = p.bonus, at = GetTime() + wait }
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
    local text = ResultText(p)
    local of = p.result ~= "bought" and p.result ~= "placed" and not Seen(p) and (What(p) .. ": ") or "" -- not the row you see
    U.said = text and { text = of .. text(p), t = GetTime(), stays = true, again = p.result == "again" and p or nil, of = of } or nil
    local undecided = p.kind == "i" and FM.PurchaseUndecided(p.key)
    if undecided and undecided.p == p then -- (a late "bought" of another auction counts at once)
        -- the list tells what happened, from the moment its search can: at once on the row you see, else once
        U.recheckAt = nil
        if not Seen(p) then CheckAgain(p, math_max(0, undecided.at - GetTime())) end
    elseif p.result == "bought" then
        FM.BuyBought(p.key, p.units, p.bonus, type(p.id_row) == "string" and p.id_row:match("^[^|]+") or nil)
        local form = U.form
        if form and form.id == p.id_row and form.unitsSet then
            form.units = (form.units or 0) - p.units
            if form.units < 1 then form.unitsSet = nil end -- bought what you typed: Need again
        end
        if p.kind == "c" then PauseClicks() end -- auctions are bought one per click, as fast as you click
        if p.kind == "i" then PickedDone(p) end
        -- (not to the next row while auctions you selected wait)
        if U.selected == p.id_row and not U.picked then U.advance = { pos = p.pos, t = GetTime() } end
        CheckAgain(p, BOUGHT_AGAIN)
    elseif p.result == "placed" then
        if U.bid and U.bid.id == p.auctionID then U.bid.typed = nil end
        CheckAgain(p, BOUGHT_AGAIN)
    elseif CHECK_AGAIN[p.result] then
        CheckAgain(p, 0)
    end
    if p.kind == "i" and not p.bid and p.result ~= "bought" then PickedDone(p) end
    if Shown() then Refresh() end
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
    if ClicksPaused() or not (offer and offer.id == U.selected) then return false end
    U.said, U.first = nil, nil
    if U.form then U.form.follow = nil end -- an answer after this purchase is no reason to pay more
    local p = { owner = "buy", on = OnPurchase, key = offer.key, bonus = offer.bonus, id_row = offer.id, pos = 1 }
    for i, row in ipairs(U.rows) do
        if row.id == offer.id then p.pos = i end -- its place, for the row after it
    end
    if offer.kind == "i" then
        local a = offer.auction
        p.units, p.auctionID, p.buyout, p.listed, p.link, p.variant = 1, a.auctionID, a.unit, a.listed or a.qty, a.link, a.bonus
        return FM.PurchaseAuction(p)
    end
    p.itemID = FM.ItemIDFromKey(offer.key)
    p.units, p.shown, p.cap, p.upTo, p.info = offer.units, offer.shown, offer.cap, offer.upTo, offer.info
    return FM.PurchaseCommodity(p)
end

-- A click on Bid: one bid on the auction you clicked, exactly as it was drawn. true when the call went out
function FM.BuyBidClick()
    local offer, form = U.bidOffer, U.bid
    if not (offer and form) or FM.PurchasePending() or ClicksPaused() then return false end
    local money, bar = FM.MoneyInput, U.frame.buyBar
    -- another row or auction meanwhile, or an amount typed that the bar does not know yet
    if offer.id ~= U.selected or not (U.picked and U.picked[offer.auction.auctionID])
        or form.copper ~= offer.bid or money.Read(bar.bidBox) ~= offer.bid then
        UpdateBar()
        return false
    end
    U.said = nil
    local a = offer.auction
    return FM.PurchaseBid({ owner = "buy", on = OnPurchase, key = offer.key, id_row = offer.id, bonus = offer.bonus, units = 1, auctionID = a.auctionID,
        bid = offer.bid, minBid = a.minBid, buyout = a.unit, link = a.link, variant = a.bonus })
end

-- The bar's second line: the purchase on its way, what the last one did (until your next click), what the next click buys or
-- why there is none
-- waits: Units is locked for the auctions you selected (PickedWait)
local function StatusText(offer, why, at, bidWhy, waits)
    local pending = FM.PurchasePending()
    if pending and pending.owner == "buy" then
        if pending.stage == "click" then
            return ORANGE .. "The AH asks " .. "|r" .. Each(pending.quote, pending.units) .. ORANGE .. " now, not|r "
                .. Money(pending.shown) .. ORANGE .. ": Confirm buys at it.|r"
        end
        return GREY .. (pending.bid and "Bidding on " or "Buying ") .. What(pending) .. GREY .. "...|r"
    end
    local parts = {}
    local alone = U.said ~= nil and GetTime() - U.said.t < SAID_KEEP
    if U.said and (alone or U.said.stays) then parts[1] = U.said.text end
    if bidWhy then
        if not alone then parts[#parts + 1] = GREY .. bidWhy .. "|r" end -- why Bid is off, for the auction you clicked
    elseif why then
        -- what the last purchase did says more than that the next price is being checked
        if not (alone and FM.ahOpen) or FM.PurchaseBlocked() or waits then parts[#parts + 1] = GREY .. why .. "|r" end
    elseif FailedText(offer.key, offer.bonus) then
        parts[#parts + 1] = ORANGE .. "The AH did not answer: these prices are " .. FM.FormatAge(FM.Now() - at) .. " old.|r"
    elseif offer.kind == "i" then
        parts[#parts + 1] = GREY .. "Next: |r" .. (offer.auction.link or Name(offer.key)) .. GREY .. " for |r" .. Money(offer.auction.unit)
            .. (offer.units > 1 and (GREY .. ", one per click, " .. Count(offer.units) .. " to go|r") or "")
    else
        local take = offer.take
        if take.short > 0 then
            local more = offer.more and not take.poor -- a first batch: no word of "only"
            parts[#parts + 1] = ORANGE .. (take.poor and "Your gold pays " or more and "" or "Only ") .. Count(take.units)
                .. (take.poor and "" or (offer.upTo and " at or under Up to" or " listed"))
                .. (more and " in the part the AH sent" or "") .. "|r"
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

-- The levels typed into the filter (a range the wrong way round is turned, an empty box is no limit)
local function ReadLevels(c)
    local filter = FM.BuyFilter()
    local min, max = tonumber(c.min:GetText()) or 0, tonumber(c.max:GetText()) or 0
    if min > 0 and max > 0 and min > max then min, max = max, min end
    filter.min, filter.max = min > 0 and min or nil, max > 0 and max or nil
end

-- "Filter", with how many of its checkboxes differ from the default
local function FilterText()
    local filter = FM.BuyFilter()
    local n = filter.usable and 1 or 0
    for _ in pairs(filter.off or {}) do n = n + 1 end
    return n > 0 and "Filter (" .. n .. ")" or "Filter"
end

-- The search line as the filter is; a level box you type in keeps its text
local function ShowFilter(f)
    local c = f.buyControls
    if not c then return end
    local filter = FM.BuyFilter()
    for _, id in ipairs({ "min", "max" }) do
        if not c[id]:HasFocus() then c[id]:SetText(filter[id] and tostring(filter[id]) or "") end
    end
    local open = FM.ahOpen and FM.BuyCategories()[1] ~= nil
    -- the menus are made again only when their text changes (Recent, the AH opened), never while one is open: its submenus
    -- would close
    local shows = table.concat(filter.path or {}, "\n") .. "|" .. FilterText() .. "|" .. tostring(open)
    for _, dropdown in ipairs(c.menusShow ~= shows and { c.category, c.filter } or {}) do
        if dropdown.GenerateMenu and not (dropdown.IsMenuOpen and dropdown:IsMenuOpen()) then dropdown:GenerateMenu() end
    end
    c.menusShow = shows
    c.category:SetEnabled(open)
    c.searchButton:SetEnabled(FM.ahOpen and true or false)
end

-- The search box's text searched with the category, levels and filter of the line under it: kept in the history and asked
-- of the AH (one browse query), its answer on All items. quiet: Enter in an empty box says nothing
local function Submit(f, quiet)
    ReadLevels(f.buyControls)
    local text, filter = strtrim(f.search:GetText() or ""), FM.BuyFilter()
    if text == "" and not filter.path and quiet then return end
    FM.BuyRemember(text, filter)
    if FM.ahOpen then
        local ok, why = FM.BuyBrowse(text)
        if not ok then FM.Print("The Auction House was not asked: " .. tostring(why) .. ".") end
    end
    Settings().buyList = "search"
    if FM.TableFromTop then FM.TableFromTop("buy") end
    Refresh()
end

-- A search of Recent picked: its text in the search box, its category and filters in the line (none: all off), and asked
-- of the AH
local function PickRecent(f, search)
    local text = type(search) == "table" and search.text or search
    text = type(text) == "string" and text or ""
    for _, id in ipairs({ "min", "max" }) do f.buyControls[id]:ClearFocus() end -- (it reads the box into the filter)
    FM.BuySetFilter(search)
    local filter = FM.BuyFilter()
    f.buyControls.min:SetText(filter.min and tostring(filter.min) or "")
    f.buyControls.max:SetText(filter.max and tostring(filter.max) or "")
    SetSearchText(text ~= "" and text or nil)
    f.search:SetText(text)
    Submit(f)
end

-- A term sent to Auctionator's search as its text and units: a string, whose filters stand after its first ";", or a table with
-- searchString and quantity; nil for one without text
local function SentTerm(term)
    local text, units = term, nil
    if type(term) == "table" then text, units = term.searchString, term.quantity end
    if type(text) ~= "string" then return nil end
    text = strtrim(text:match("^[^;]*")):gsub('^"(.*)"$', "%1")
    return text ~= "" and text or nil, IsNumber(units) and units >= 1 and math_floor(units) or nil
end

-- What another AddOn sent to Auctionator's search while Auctionator's tabs are hidden (FRV-812, hooked in
-- scan/Auctionator.lua): the terms that are an item's exact name as the Selection list, named after the caller; a term that is
-- none is searched by its text when it is the only one, else left out, and the bar says how many. False when nothing shows;
-- with Buying hidden the chat says so
function FM.BuyShowSent(caller, terms)
    if not (FM.AHTheirsHidden and FM.AHTheirsHidden()) or not FM.ahOpen then return false end
    local sent, texts = {}, {}
    for _, term in ipairs(type(terms) == "table" and terms or {}) do
        local text, units = SentTerm(term)
        sent[#sent + 1] = { text = text, need = units }
        texts[#texts + 1] = text
    end
    if not texts[1] then return false end
    if CannotShow() then
        FM.TableHiddenLine("buy")
        return false
    end
    local items = FM.BuyNamedItems(texts)
    local keys, out = {}, 0
    for _, s in ipairs(sent) do
        local key = s.text and items[string.lower(s.text)]
        if key then keys[#keys + 1] = { key = key, need = s.need } else out = out + 1 end
    end
    if not keys[1] and not sent[2] then
        ShowOn("search")
        PickRecent(U.frame, texts[1])
        return true
    end
    FM.BuyShowSelection(type(caller) == "string" and caller or "Another AddOn", keys)
    if out > 0 then
        U.said = { t = GetTime(), text = ORANGE .. Count(out) .. " of " .. Count(#sent) .. " searches left out: "
            .. (out == 1 and "it names" or "they name") .. " no single item|r" }
        UpdateBar()
    end
    return true
end

-- The category menu: "All categories", then Blizzard's with their subcategories as submenus; each can be chosen itself
local function CategoryMenu(root)
    local function IsSelected(path)
        local chosen = FM.BuyFilter().path or {}
        return table.concat(chosen, "\n") == table.concat(path, "\n")
    end
    local function Choose(path) FM.BuyFilter().path = path[1] and path or nil end
    local function Add(menu, categories, above)
        for _, category in ipairs(categories) do
            local path = {}
            for i, name in ipairs(above) do path[i] = name end
            path[#path + 1] = category.name
            local entry = menu:CreateRadio(category.name, IsSelected, Choose, path)
            if entry and entry.CreateRadio then Add(entry, FM.BuyCategories(category), path) end
        end
    end
    root:CreateRadio("All categories", IsSelected, Choose, {})
    Add(root, FM.BuyCategories(), {})
end

-- The Filter menu: Usable only and the qualities (Epic with the better ones)
local function FilterMenu(root)
    root:CreateCheckbox("Usable only", function() return FM.BuyFilter().usable == true end, function()
        local filter = FM.BuyFilter()
        filter.usable = not filter.usable or nil
    end)
    if root.CreateDivider then root:CreateDivider() end
    for quality = 0, #FM.BUY_QUALITIES do
        root:CreateCheckbox(FM.BUY_QUALITIES[quality] .. (quality == #FM.BUY_QUALITIES and " and better" or ""), function()
            local off = FM.BuyFilter().off
            return not (off and off[quality])
        end, function()
            local filter = FM.BuyFilter()
            local off = filter.off or {}
            off[quality] = not off[quality] or nil
            filter.off = next(off) ~= nil and off or nil
        end)
    end
end

-- The search's line under the filter row (FRV-732): the category, the level range, Filter and Search
local function CreateSearchLine(f, c, y)
    local category = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    category:SetWidth(250)
    category:SetPoint("LEFT", f, "TOPLEFT", 14, y)
    if category.SetupMenu then
        category:SetupMenu(function(_, root) CategoryMenu(root) end)
        if category.SetSelectionText then
            category:SetSelectionText(function() return table.concat(FM.BuyFilter().path or { "All categories" }, " > ") end)
        end
    end
    if category.SetMotionScriptsWhileDisabled then category:SetMotionScriptsWhileDisabled(true) end
    FM.TableTipHook(category, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Category")
        GameTooltip:AddLine(self:IsEnabled() and "What Search asks the Auction House for. A category needs no text."
            or "Open the Auction House to choose a category.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    c.category = category

    c.levelLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.levelLabel:SetText("Level")
    c.levelLabel:SetPoint("LEFT", category, "RIGHT", 14, 0)
    c.dash = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.dash:SetText("-")
    for _, id in ipairs({ "min", "max" }) do
        local box = FM.NumberBox(f, 2)
        box:SetPoint("LEFT", id == "min" and c.levelLabel or c.dash, "RIGHT", id == "min" and 10 or 8, 0)
        box:HookScript("OnEditFocusLost", function()
            ReadLevels(c)
            ShowFilter(f)
        end)
        box:HookScript("OnEnterPressed", function() Submit(f, true) end) -- guide: buy.search
        FM.AHInput(box)
        Tip(box, "Level", "The level range Search asks for. Empty: no limit.", "shift")
        c[id] = box
    end
    c.dash:SetPoint("LEFT", c.min, "RIGHT", 4, 0)

    local filter = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    filter:SetWidth(110)
    filter:SetPoint("LEFT", c.max, "RIGHT", 14, 0)
    if filter.SetupMenu then
        filter:SetupMenu(function(_, root) FilterMenu(root) end)
        if filter.SetSelectionText then filter:SetSelectionText(FilterText) end
    end
    Tip(filter, "Filter", "What Search asks for: only what you can use, and the qualities.", "shift")
    c.filter = filter

    local button = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    button:SetSize(90, 22)
    button:SetPoint("LEFT", filter, "RIGHT", 12, 0)
    button:SetText("Search")
    button:SetScript("OnClick", function() Submit(f) end) -- guide: buy.search
    Tip(button, "Search", "Asks the Auction House for the text with this category, level and filter.", "shift")
    c.searchButton = button
    c.line = { category, c.levelLabel, c.min, c.dash, c.max, filter, button }
end

-- The filter row's controls: Recent, List and "Only what is left to buy", and the search's line under it
local function CreateControls(f, lineY)
    local c = {}
    local recent = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    recent:SetWidth(84)
    if recent.SetupMenu then
        recent:SetupMenu(function(_, root)
            local list = FM.BuyHistory()
            if not list[1] then root:CreateTitle("No searches yet") end
            for _, search in ipairs(list) do
                root:CreateButton(FM.BuySearchText(search), function() PickRecent(f, search) end)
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
    Tip(recent, "Recent", "Your last 30 searches on this tab, with their category and filters, for every character of the account. A click searches again.", "shift")
    recent:Hide()
    c.recent = recent

    local list = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    list:SetWidth(120)
    if list.SetupMenu then
        list:SetupMenu(function(_, root)
            local function IsSelected(id) return ListId() == id end
            local function SetSelected(id) if ListId() ~= id then SetList(id) end end
            for _, id in ipairs(FM.BUY_LISTS) do root:CreateRadio(FM.BUY_LIST_NAMES[id], IsSelected, SetSelected, id) end
            FM.BuyListMenu(root, IsSelected, SetSelected, ListId())
        end)
        if list.SetSelectionText then list:SetSelectionText(function() return FM.BuyListName(ListId()) end) end
    end
    Tip(list, "List", "What the tab lists. All items: every item of the latest scan, or what the search box finds. Plan: what the plan's picks buy at the AH, one group per pick, with what is still to buy and the plan's max price. Flips: the Flip tab's AH flips. Favorites and Watchlist: your lists (a watch's Drops to as Up to). Selection: what a row's menu sent with Show on Buying tab. Under them your own lists: New list... makes one, a row's menu > Add to list fills it.", "shift")
    list:Hide()
    c.list = list
    FM.TourAnchor("table.buyList", list)

    local leftOnly = FM.TextCheck(f, "Only what is left to buy")
    leftOnly:SetScript("OnClick", function(self)
        Settings().buyLeftOnly = self:GetChecked() and true or false
        if FM.TableFromTop then FM.TableFromTop("buy") end
        Refresh()
    end)
    Tip(leftOnly, "Only what is left to buy", "Hides the rows whose Need is 0: what the plan or a flip buys and you have bought already.", "shift")
    leftOnly:Hide()
    leftOnly.label:Hide()
    c.leftOnly = leftOnly

    local checkAll = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    checkAll:SetSize(90, 22)
    checkAll:SetText("Check all")
    checkAll:SetScript("OnClick", function() FM.BuyCheckAll() end) -- guide: buy.checkAll
    Tip(checkAll, "Check all", "Checks the price of every row of this list at the Auction House once, one after another; the footer counts them. A second click stops it. Not for All items with an empty search box: search for something first.", "shift")
    checkAll:Hide()
    c.checkAll = checkAll

    CreateSearchLine(f, c, lineY)
    for _, w in ipairs(c.line) do w:Hide() end
    f.buyControls = c
    -- Enter in the search box on this tab: the search into the history and one browse query of the AH
    f.search:HookScript("OnEnterPressed", function() -- guide: buy.search
        if Shown() then Submit(f, true) end
    end)
end

-- The hints of an auction's four clicks (FRV-756)
local function Hints(click)
    return table.concat({ click, FM.GuideHint("buy.auctionAll"), FM.GuideHint("buy.unselect"), FM.GuideHint("buy.unselectAll") }, "\n")
end

-- The tooltip of a panel line by its state, FM.BuyListingLines: what a click does (the help source's hints), or what it is
local LINE_CLICKS = {
    buy = function() return Hints(FM.GuideHint("buy.auction")) end,
    level = function()
        return FM.GuideHint("buy.level") .. "\n" .. FM.GuideHint("buy.unselect", "while it is green, unselect it and the dearer ones")
    end,
    bid = function() return Hints(FM.GuideHint("buy.auction", "bid on this auction (it has no buyout)")) end,
}
local LINE_NOTES = {
    own = "Your own auction.",
    old = "A snapshot's price. Refresh checks it live.",
    others = "Other \"of the ...\" variants of this item: not what this row buys.",
}
-- What your last click on an auction did when it did not end with it (FM.AuctionTried)
local TRIED_NOTES = {
    noanswer = "Your click got no answer from the AH: a new list tells whether it is still there.",
    gone = "The AH did not find it at your click: a new list tells whether it is still there.",
    refused = "The AH answered your click with an error: a new list tells whether it is still there.",
    again = "Your last click did not buy it, and the AH still lists it.",
    ghost = "The AH lists it but did not find it at your clicks: Buy leaves it out until you click it.",
}
-- short: without what a click does (Shift is not held); nil with nothing to say
function FM.BuyLineTip(line, short)
    local note = line.myBid and "Your bid is the highest on it." or TRIED_NOTES[line.ghost and "ghost" or line.tried] or LINE_NOTES[line.state]
    local click = not short and LINE_CLICKS[line.state] and LINE_CLICKS[line.state]() or nil
    return note and click and (note .. "\n" .. click) or note or click
end

-- The bar's boxes lose the cursor: one being typed into would keep its old number when a click sets another
local function LeaveBoxes()
    local bar = U.frame and U.frame.buyBar
    if not bar then return end
    bar.units:ClearFocus()
    for _, money in ipairs({ bar.upTo, bar.bidBox }) do
        for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(money) or {}) do box:ClearFocus() end
    end
end

-- A price level: the bar's units are all of others down to it, at most the row's Need unless Shift is held, its max price
-- this level's. Not while a purchase is on its way: the bar shows what that one asked for
local function ChooseLevel(line)
    local row = SelectedRow()
    if not row or FM.PurchasePending() then return false end
    local units = line.upto
    if IsNumber(row.need) and not IsShiftKeyDown() then units = math_min(units, row.need) end -- guide: buy.level
    local form = Form(row)
    form.units, form.unitsSet, form.upTo, form.upToSet, form.cleared = units, true, line.unit, true, nil
    LeaveBoxes()
    UpdateBar()
    return true
end

-- A green price level unselected: the bar's units and max price down to the level above it. The dearer ones below go with
-- it: the AH sells the cheapest units first, whatever is shown (a commodity purchase names only the item and the units)
local function DropLevel(line)
    local row = SelectedRow()
    if not row or FM.PurchasePending() then return false end
    local marked, units, upTo = false, 0, nil
    for _, l in ipairs(U.lines or {}) do
        if l.state == "level" and l.unit == line.unit and l.mark then marked = true end
        if l.state == "level" and l.unit < line.unit then units, upTo = units + (l.mark or 0), l.unit end
    end
    if not marked then return false end
    local form = Form(row)
    form.units, form.unitsSet, form.cleared = units, true, units < 1 or nil
    if upTo then form.upTo, form.upToSet = upTo, true end
    LeaveBoxes()
    UpdateBar()
    return true
end

-- The auctions of the panel that take a click, in its order, and the place of one among them
local function Auctions(auctionID)
    local out, pos = {}, nil
    for _, l in ipairs(U.lines or {}) do
        if l.state == "buy" or l.state == "bid" then
            out[#out + 1] = l
            if l.auctionID == auctionID then pos = #out end
        end
    end
    return out, pos
end

-- Selects auctions of the panel (its lines, cheapest first): one unit of each, and of a line that holds several as many more
-- as the row still needs. Another selection before is forgotten
local function PickAuctions(row, lines)
    local picked, list = {}, {}
    for _, l in ipairs(lines) do
        local pick = { n = 1, unit = l.unit, left = l.qty }
        picked[l.auctionID] = pick
        if l.state == "buy" then list[#list + 1] = pick end
    end
    Share(list, math_max(#list, IsNumber(row.need) and row.need or 1))
    U.picked, U.pickedTo, U.advance = picked, nil, nil
end

-- A green auction unselected, with below also every selected one under it; those that wait stay. What was green without a
-- click of yours (the cheapest ones Buy would take) is your selection from then on
local function DropAuctions(lines, pos, below)
    if not lines[pos].mark then return false end
    local picked, unit = U.picked, lines[pos].unit
    if picked then
        for i = pos, below and #lines or pos do picked[lines[i].auctionID] = nil end
        for id, pick in pairs(below and unit and picked or {}) do
            if pick.unit and pick.unit > unit then picked[id] = nil end -- (one the list does not show yet)
        end
        U.advance = nil
        return true
    end
    picked = {}
    for i, l in ipairs(lines) do
        if l.mark and i ~= pos and not (below and i > pos) then picked[l.auctionID] = { n = l.mark, unit = l.unit, left = l.qty } end
    end
    U.picked, U.pickedTo, U.advance = picked, nil, nil
    return true
end

-- A click on a line of the panel (FRV-756); false for a line that takes none, and for a right-click on one that is not green.
-- An auction: a click selects it alone, with Shift it and every one above it, a right-click unselects it, with Shift it and
-- every selected one below it. Buy then takes the selected ones, one per click, also above Up to (the bar shows the dearest
-- one's price there), and the single one selected that takes bids gets its bid box, also without a buyout (FRV-735).
-- A price level of a stackable item: down to it, or no longer (ChooseLevel, DropLevel)
function FM.BuyLineClick(line, button)
    if not line then return false end
    local right = button == "RightButton" -- guide: buy.unselect, buy.unselectAll
    if line.state == "level" then
        if right then return DropLevel(line) end
        return ChooseLevel(line)
    end
    local row = SelectedRow()
    if not row or line.state ~= "buy" and line.state ~= "bid" then return false end
    local lines, pos = Auctions(line.auctionID)
    if not pos then return false end -- an answer took it away under the pointer
    local shift = IsShiftKeyDown() -- guide: buy.auctionAll, buy.unselectAll
    if right then
        if not DropAuctions(lines, pos, shift) then return false end
    else
        local chosen = {}
        for i = shift and 1 or pos, pos do chosen[#chosen + 1] = lines[i] end
        PickAuctions(row, chosen)
    end
    LeaveBoxes()
    UpdateBar()
    return true
end

-- The listings panel right of the list (geo: x, top, bottom, w in the page; ui/Listings.lua)
local function CreatePanel(f, geo)
    local panel = FM.ListingsPanel(f, geo, { cols = { 4, 84, 122, 190 }, itemCols = { 4, 84, 150, 222 }, othersW = 262,
        takes = { buy = true, level = true, bid = true },
        Click = FM.BuyLineClick, rightClick = true, Tip = FM.BuyLineTip, Item = function() return FM.AHRowItem(SelectedRow()) end, refreshTip = "Checks the selected item's listings at the Auction House again now.",
        Refresh = function()
            if not U.selKey then return end
            Ask(U.selKey, true, not FM.SearchRequestState(U.selKey, "buy", U.selBonus), U.selBonus) -- a new search, also when the price is fresh
            FollowAnswer()
            UpdateBar() -- what the check waits for shows at once
            Refresh()
        end })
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

    local unitsLabel = Text(bar, "GameFontNormalSmall")
    unitsLabel:SetText("Units")
    unitsLabel:SetPoint("LEFT", bar, "TOPLEFT", 4, -12)
    local units = FM.NumberBox(bar, 6)
    units:SetSize(60, 20)
    units:SetJustifyH("RIGHT")
    units:SetTextInsets(0, 4, 0, 0)
    units:SetPoint("LEFT", unitsLabel, "RIGHT", 8, 0)
    units:HookScript("OnTextChanged", function(self, userInput)
        if not (userInput and U.form) then return end
        local typed, row = tonumber(self:GetText()) or 0, SelectedRow()
        local buys, open = row and Picked((PriceOf(row.key, row.bonus)), row.bonus), {}
        for _, b in ipairs(buys or {}) do
            if not b.over then open[#open + 1] = b end
        end
        if PickedWait(buys) then
            self:ClearFocus() -- no number for auctions that wait: the box shows theirs again, and is locked
        elseif open[1] then
            -- auctions are selected: the units are all there are, shared out over those that can be bought now
            Share(open, typed)
            for _, pick in pairs(U.picked) do pick.n = pick.unit and 0 or pick.n end
            for _, b in ipairs(open) do b.pick.n = b.n end
        else
            U.picked, U.pickedTo = nil, nil
            U.form.units, U.form.unitsSet, U.form.cleared = typed, true, nil
            KeepWithList("need", typed)
        end
        UpdateBar()
    end)
    bar.units = units

    local upToLabel = Text(bar, "GameFontNormalSmall")
    upToLabel:SetText("Up to")
    upToLabel:SetPoint("LEFT", bar, "TOPLEFT", 114, -12)
    local upTo = CreateFrame("Frame", UPTO_NAME, bar, "MoneyInputFrameTemplate")
    upTo:SetPoint("LEFT", upToLabel, "RIGHT", 10, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(upTo, function()
            if U.writing or not U.form or not FM.MoneyInput then return end
            local value = FM.MoneyInput.Read(upTo)
            value = (value and value > 0) and value or nil
            -- the client calls this after UpdateBar wrote the boxes, not while it does: what the bar shows was not typed
            if value == UpTo(U.form) then return end
            U.form.upTo, U.form.upToSet = value, true
            U.pickedTo = U.picked and value -- (none of the dearer ones you selected)
            if not U.picked then KeepWithList("upTo", value) end
            UpdateBar()
        end)
    end
    bar.upTo = upTo

    bar.total = Text(bar)
    bar.total:SetPoint("LEFT", bar, "TOPLEFT", 346, -12)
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
                FM.Print("Searched it at the Auction House: its own Buy tab lists it.")
            else
                FM.PrintError("Failed to search the Auction House.")
            end
        end
    end)
    buy:SetMotionScriptsWhileDisabled(true)
    bar.buy = buy

    -- Bid and its money box, left of Buy, while the auction clicked in the panel takes bids (FRV-735)
    local bid = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    bid:SetSize(60, 20)
    bid:SetText("Bid")
    bid:SetPoint("RIGHT", bar, "TOPRIGHT", -178, -33)
    bid:SetScript("OnClick", function() FM.BuyBidClick() end) -- guide: buy.bid
    bid:SetMotionScriptsWhileDisabled(true)
    bar.bid = bid
    local bidBox = CreateFrame("Frame", BID_NAME, bar, "MoneyInputFrameTemplate")
    bidBox:SetPoint("RIGHT", bid, "LEFT", -6, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(bidBox, function()
            if not U.bid or not FM.MoneyInput then return end
            -- also called for what UpdateBar writes into the boxes, after the write: that is no typed bid
            local value = FM.MoneyInput.Read(bidBox)
            if value == U.bid.copper then return end
            U.bid.copper, U.bid.typed, U.said = value, true, nil
            UpdateBar()
        end)
    end
    bar.bidBox = bidBox
    bidBox:Hide()
    bid:Hide()

    bar.line = Text(bar)
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.line:SetPoint("RIGHT", bar, "TOPRIGHT", -184, -33)
    for _, fs in ipairs({ bar.total, bar.line }) do FM.FitTip(fs) end

    FM.AHInput(units)
    Tip(units, "Units", "How many units to buy: the row's Need by default (1 without one). On a list of yours the number you type is kept with it. The listings they take up to Up to are marked on the right.", "shift")
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(upTo) or {}) do
        FM.AHInput(box)
        Tip(box, "Up to", "The most to pay per unit: the row's Up to by default, else the cheapest price as it was checked; empty, any price. On a list of yours the price you type is kept with it.", "shift")
    end
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(bidBox) or {}) do
        FM.AHInput(box)
        Tip(box, "Bid", "Your bid on the auction you selected on the right: at least its lowest bid, less than its buyout.", "shift")
    end
    FM.TableTipHook(bid, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Bid")
        GameTooltip:AddLine("Places this bid on the auction you selected on the right, one bid per click. The gold leaves at once: it comes back by mail when someone outbids you, else the item comes when the auction ends.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    FM.TableTipHook(buy, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if FM.PurchaseBlocked() then
            GameTooltip:AddLine("Open in the AH")
            GameTooltip:AddLine("Searches the item at the Auction House: its own Buy tab lists it, where you buy it.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Buy")
            GameTooltip:AddLine("Stackable items: one click buys the units at the total shown. When the Auction House asks more, the button names the new total and a second click confirms it.", 1, 1, 1, true)
            GameTooltip:AddLine("Items sold per auction: one auction per click, the cheapest first, or those you selected on the right.", 1, 1, 1, true)
            GameTooltip:AddLine("Never above Up to, never your own auctions. What you buy arrives by mail.", 0.6, 0.6, 0.6, true)
        end
        FM.HintLine(GameTooltip, FM.AHKeyHint and FM.AHKeyHint(), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end, "shift")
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
    -- an auction you selected is not listed any more: its price raises Up to for no other one, and a click on its way to
    -- it does not buy the next one
    local buys, bids = FollowPicked(p, bonus, at ~= nil)
    local chosen = Chosen(buys, bids)
    local upTo = form and UpTo(form)
    local ladder = Ladder(p, bonus)
    local take = form and (buys and PickedTake(buys) or FM.BuyTake(ladder, form.units, upTo, FM.PlayerGold())) or nil
    local units = form and form.units
    if buys then
        units = 0
        for _, b in ipairs(buys) do units = units + b.n end
        if not at then
            -- (they wait for a live check)
            for _, pick in pairs(U.picked) do
                if pick.unit and pick.unit <= (U.pickedTo or pick.unit) then units = units + pick.n end
            end
        end
    end
    local pending = FM.PurchasePending()
    if pending and pending.owner ~= "buy" then pending = nil end
    local offer, why
    if not pending then offer, why = Offer(row, form, p, at, raw) end
    if offer then offer.at = at end
    local bidForm, bidWhy = pending and pending.bid and U.bid or BidForm(chosen), nil
    U.bidOffer = nil
    if not pending then U.bidOffer, bidWhy = BidOffer(row, chosen, at) end
    U.offer = offer
    -- the bar
    if form then
        if not bar.units:HasFocus() then bar.units:SetText(tostring(units or "")) end
        local money = FM.MoneyInput
        if money and not money.Focused(bar.upTo) and money.Read(bar.upTo) ~= (upTo or 0) then
            U.writing = true
            money.Write(bar.upTo, upTo or 0)
            U.writing = false
        end
    else
        bar.units:SetText("")
    end
    -- locked while a purchase is on its way: "Confirm" buys what was asked for, not what is typed meanwhile
    -- (a locked box has no cursor and is grey: it looks locked, FRV-963)
    local open = form ~= nil and not pending
    local waits = open and PickedWait(buys)
    if not open then LeaveBoxes() elseif waits then bar.units:ClearFocus() end
    bar.units:SetEnabled(open and not waits)
    bar.units:SetAlpha(open and not waits and 1 or 0.45)
    if FM.MoneyInput then FM.MoneyInput.Enabled(bar.upTo, open) end
    bar.bid:SetShown(bidForm ~= nil)
    bar.bidBox:SetShown(bidForm ~= nil)
    bar.line:SetPoint("RIGHT", bar, "TOPRIGHT", bidForm and -436 or -184, -33)
    if bidForm and FM.MoneyInput then
        local money = FM.MoneyInput
        if not (bidForm.typed and money.Focused(bar.bidBox)) and money.Read(bar.bidBox) ~= bidForm.copper then
            money.Write(bar.bidBox, bidForm.copper)
        end
        money.Enabled(bar.bidBox, open)
    end
    bar.bid:SetEnabled(U.bidOffer ~= nil and not ClicksPaused())
    if take and take.units > 0 then
        bar.total:SetText(LABEL .. "Total|r  " .. Money(take.total) .. GREY .. "  (" .. FM.FormatMoney(math_floor(take.avg + 0.5)) .. " each)|r")
    elseif form and not buys and (units or 0) > 0 and ladder then
        bar.total:SetText(LABEL .. "Total|r  " .. ORANGE .. (upTo and "none at or under Up to" or "none listed") .. "|r")
    else
        bar.total:SetText(LABEL .. "Total|r  " .. Money(nil))
    end
    local confirm = pending and pending.stage == "click" and Seen(pending)
    if FM.PurchaseBlocked() then
        bar.buy:SetText("Open in the AH")
        bar.buy:SetEnabled(key ~= nil and FM.ahOpen == true)
    else
        bar.buy:SetText(confirm and ("Confirm " .. FM.FormatMoney(pending.quote)) or pending and (pending.bid and "Bidding..." or "Buying...")
            or offer and ("Buy " .. Count(offer.kind == "i" and 1 or offer.units)) or "Buy")
        bar.buy:SetEnabled(confirm and FM.PurchaseReady() or offer ~= nil and not ClicksPaused())
    end
    bar.line:SetText(StatusText(offer, why, at, bidWhy, waits))
    local checkAll = f.buyControls and f.buyControls.checkAll
    if checkAll then
        checkAll:SetText(U.all and "Stop" or "Check all")
        checkAll:SetEnabled(FM.ahOpen == true and (U.all ~= nil or U.rows[1] ~= nil and not WholeShown()))
    end
    -- the panel
    if not (panel and panel:IsShown()) then return end
    local seen = bonus and not at and FM.BuySnapshotPrices(row) or nil
    local lines = FM.BuyListingLines(p, not buys and take or nil, bonus, at ~= nil, seen)
    if at then BidLines(lines, p, key, bonus) end
    U.lines = lines -- what a click on a line goes by
    local item, yours, myBids, picks, green = false, 0, {}, {}, {}
    for _, b in ipairs(buys or {}) do green[b.e.auctionID] = b.n end
    for _, b in ipairs(bids or {}) do green[b.auctionID] = 1 end
    -- the auction the next click buys or bids on (or the one being bought) stands out
    local nextID = pending and pending.auctionID or offer and offer.kind == "i" and offer.auction.auctionID
        or chosen and chosen.auctionID
    for _, l in ipairs(lines) do
        if type(l.link) == "string" or l.bidOnly then item = true end
        if FM.BidState(l.auctionID) then l.myBid = true end
        if l.myBid then myBids[#myBids + 1] = tostring(l.auctionID) end
        local n = l.auctionID and (l.state == "buy" or l.state == "bid") and green[l.auctionID]
        if n and n > 0 then
            l.mark = n
            picks[#picks + 1] = l.auctionID .. "x" .. n
        end
        if l.state == "own" and not l.bidOnly then yours = yours + l.qty end
        l.next = nextID and l.auctionID == nextID and l.state ~= "own" or nil
    end
    local heads = item and { "Auction", "Bid", "Buyout", "Time left" } or { "Price", "Units", "Total units", "Total gold" }
    local info
    if not key then
        info = ""
    elseif at then
        -- a variant's row: its own listings, as the row counts them (FRV-727), and yours of it
        if not bonus then yours = p.own or 0 end
        info = "Checked " .. FM.FormatAge(FM.Now() - at) .. " ago  ·  "
            .. Count((bonus and row.listed or p.qty or 0) + yours) .. (row.more and "+" or "") .. " listed" .. (yours > 0 and (", " .. Count(yours) .. " yours") or "")
            .. (row.bidOnly and row.bidOnly > 0 and (", " .. Count(row.bidOnly) .. " without a buyout") or "")
    elseif p and p.browse then
        info = "A browse search's cheapest price  ·  not checked live"
    else
        local r = FM.HouseR()
        local t = r.last and r.last.t
        info = (bonus and seen[1] or not bonus and p) and t and ("Snapshot of " .. FM.FormatAge(FM.Now() - t) .. " ago  ·  not checked live") or "Not seen on the AH yet"
    end
    local empty
    if not key then
        empty = "Select a row: its listings show here, cheapest first."
    elseif not lines[1] then
        empty = (p and p.browse) and "Its listings show once Refresh has checked it." or (at and "None listed." or "No listings seen yet.")
    end
    FM.ListingsShow(panel, { key = key, name = row and QualityName(key, row.name), info = info, heads = heads, item = item, lines = lines, empty = empty,
        sig = table.concat({ tostring(row and row.id), tostring(at), tostring(p), tostring(take and take.units), #lines, tostring(nextID),
            buys and "picked" or "", table.concat(picks, ","), tostring(upTo),
            table.concat(seen or {}, ","), table.concat(myBids, ","), tostring(FM.purchase.version) }, ":") })
end
FM.BuyUpdateBar = function() UpdateBar() end

-- The tab's parts on its page (ui/ah/BuyPage.lua): the filter row's controls, the search's line, the panel, the bar. v: the
-- page's view; geo: listW (the list's width), lineY (the search line's center), top (the header row's top), barY (the bar's
-- top), w (the inset's width)
function FM.BuyCreate(v, geo)
    local f = v.frame
    U.page, U.frame = v, f
    CreateControls(f, geo.lineY)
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
    c.checkAll:ClearAllPoints()
    c.checkAll:SetPoint("LEFT", c.leftOnly, "RIGHT", 12, 0)
end

-- The tab's parts shown on the Buy tab only (ui/table/Render.lua)
function FM.BuyShow(f, on)
    on = on and true or false
    local c = f and f.buyControls
    if c then
        for _, w in ipairs({ c.recent, c.list, c.leftOnly, c.leftOnly.label, c.checkAll }) do w:SetShown(on) end
        for _, w in ipairs(c.line) do w:SetShown(on) end
        if on then
            c.leftOnly:SetChecked(Settings().buyLeftOnly ~= false)
            if c.leftOnly.Fit then c.leftOnly.Fit() end
            if c.list.GenerateMenu then c.list:GenerateMenu() end
            ShowFilter(f)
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
        if Shown() then Refresh() end
    end)
end

-- The answer of a search (scan/Search.lua): the rows of the item and the panel follow. variant: it told that variant alone;
-- sent: when the search went out (GetTime; nil: now), so an older one decides nothing about a click after it
function FM.BuySearched(key, variant, sent)
    if not variant then FM.PurchaseListed(key) end -- the auction IDs after a PlaceBid, for the log
    FM.PurchaseSearched(key, variant, sent) -- what a click without an answer did
    local again = U.said and U.said.again
    if again and again.key == key and not FM.AuctionTried(again.auctionID) then
        -- the bar said that Buy tries it again: it is another auction now
        U.said.text, U.said.again = U.said.of .. (again.bid and BID_TEXT or AUCTION_TEXT).over(), nil
        PauseClicks()
    end
    if U.keys[key] or key == U.selKey then Redraw() end
end

-- A check of the item ended (scan/SearchQueue.lua): the bar names one that failed
function FM.BuyCheckEnded(key)
    if U.keys[key] or key == U.selKey then Redraw() end
end

-- The browse query's answer (trade/Buy.lua): All items follows
function FM.BuyBrowsed()
    if ListId() == "search" then Redraw() end
end

-- Every item of a new snapshot is read (trade/BuyAll.lua)
function FM.BuyAllRead()
    if WholeShown() then Redraw() end
end

-- Another visit starts without a selected row: its price would be the last visit's, and nothing is searched by itself when
-- the AH opens (FRV-729)
local function NewVisit()
    Select(nil)
    U.shown, U.sent, U.again, U.all, U.allSent, U.resume, U.said, U.recheckAt = false, nil, {}, nil, nil, nil, nil, nil
end
FM.On("AUCTION_HOUSE_SHOW", NewVisit)
FM.On("AUCTION_HOUSE_CLOSED", NewVisit)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_MONEY", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
    FM.On(event, function() UpdateBar() end)
end

-- Every half second: what you asked for goes into the queue (Drive); every second the bar's and the panel's ages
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
