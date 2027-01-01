local _, FM = ...

-- The "Buying" tab of the Auction House window (FRV-97, the analysis FRV-493; a tab of the marketplace until 1.216,
-- FRV-806): lists and searches with live prices that stay while you buy. It is a view of the marketplace's table on a page
-- of its own (U.page, ui/ah/BuyPage.lua makes it). Nothing of Auctionator's code is used. Its columns, rows, row tooltip, texts, filter-row controls, the listings
-- panel and the bar are FM fields here (the marketplace's files in ui/table/ have only the branches that call them); the
-- lists and the numbers are trade/Buy.lua's. Loaded before ui/table/.
-- The files of ui/buy/ (FRV-1073; one ui/Buy.lua until 1.229.12), in the .toc's order: Rows.lua (this one: the prices and
-- rows of the list, the selection), Bar.lua (the columns, the bar's numbers, the listings' lines, the row tooltip),
-- Queue.lua (the price checks), Buying.lua (what a click on Buy or Bid does), Frames.lua (the frames and the events). A
-- file takes from FM.BuyParts what it needs at its top and hands on what the files after it use at its end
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
--   * The client sells an auction only from its last item search (FRV-1123, scan/ItemList.lua). While an item sold per
--     auction is selected the tab keeps that list: no background search goes out and the sniper rests until a minute after
--     your last click here (Check all lets go: you asked for it). Another item searched since, by whomever: Buy and Bid wait
--     while the row is searched again at once (KeepList); after that minute the button reads "Check" and your click starts
--     it
--   * That is not enough while a deep scan's list still loads, for minutes after it came: the game then ignores clicks on an
--     auction it knows (FRV-1265). So the item is kept loaded while Buy or Bid is offered (Loading, ui/buy/Buying.lua): asked
--     for again when the client dropped it, and Buy waits for it, LOAD_WAIT seconds at most. A click ignored all the same needs
--     one more and nothing else; after IGNORED_MANY in a row "Open in the AH" stands beside Buy. An auction the game does not
--     know is not clicked: the row is searched again. Only when that did not help twice in a row, Buy itself opens the item in
--     the AH's own window until you ask for the row again (FM.PurchaseDeaf). The bar says while the scan's list is loading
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
--     the search in the history), Recent (the last 30 searches), List (Plan, Flips, Disenchant, Favorites, Watchlist,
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
local table_sort = table.sort

FM.BuyParts = {} -- the files of ui/buy/ share their top-level locals here
local BP = FM.BuyParts

local GREY = "|cFF9D9D9D"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local BUY_LIST_W = 460   -- the list's width, from the window's inset (its columns: 180 + 55 + 85 + 85 + 55)
FM.BUY_LIST_W = BUY_LIST_W
local QUEUE_KEEP = 2     -- Check all's requests waiting in the search queue at a time
local BOUGHT_AGAIN = 1.5 -- seconds after an auction bought before its item is checked again (a click buys the next one at once)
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
-- picked, pickedTo = the auctions selected in the panel and the max price typed since (FRV-756, below), lines = the panel's lines as drawn; known = { p, ids }: the
-- auctions the row's lists showed, ended = the empty U.picked of a selection whose rest was not found (FollowPicked); form.cleared = every price
-- level was unselected; offer = what a click on Buy buys (Offer
-- below); bid = the bid box's auction and amount ({ id, copper, typed }), bidOffer = what a click on Bid bids (BidOffer
-- below); first = the check of the row just selected ({ id, at = the time of the price it had, since }, FirstCheck below),
-- tried = the last row that was checked and the snapshot then ({ id, of }), resume = the tab was hidden before that check's
-- answer; again[ask] = { key, bonus, at }: when an item is checked again after a purchase; said = { text, t } of the last purchase; advance = { pos, t } of a purchase of the selected
-- row; pausedAt = since when Buy takes no click (CLICK_PAUSE); want = the group whose first row a click on another tab
-- asked for; sent = the selected row is to be checked (Drive); all = Check all on its way ({ keys, at, t, list, waits }),
-- allSent = another tab's button asked for it; lost = { key, bonus } of the auction Buy or Bid is for while the client's list
-- is another item's, listAt = when the tab searched for that reason last; word = { text, till }: why your last click did nothing;
-- load[auction ID, or a commodity's row] = { since, seen }: Buy or Bid is for it and the client has not loaded its item,
-- loadAsked = { key, at } of the last request to load one, loadPast = the row whose item was waited for in vain
local U = { selected = nil, selKey = nil, form = nil, askedT = {}, rows = {}, keys = {}, asks = {}, shown = false,
    again = {}, load = {} }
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

-- An auction's link; while its name is not loaded (it would read "[]") or without one the row's name, as the list shows it
-- (FRV-1268)
local function LinkName(link, key, name)
    if type(link) == "string" and not FM.LinkNameless(link) then return link end
    return link and QualityName(key, name) or Name(key)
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

BP.DrawBar = function() end -- set in ui/buy/Frames.lua (the panel and the bar update together)
local UpdateBar = function() BP.DrawBar() end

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
        name = item.name, saved = item.saved, pattern = item.pattern, cheaper = item.cheaper, gain = item.gain }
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
    row.old = at and FM.ListingsOld(key, bonus, p) or nil -- from before what you bought, posted or cancelled (FRV-1040)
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

-- Whether row a stands before b (both read by ReadSort): a recipe's pattern first (FRV-1333), empty values last, the name
-- breaks ties, as the table sorts its tabs
local function Before(a, b, levels)
    if a.pattern ~= b.pattern then return a.pattern == true end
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

-- The list Disenchant starts with the largest gain per piece (FRV-1327): while the tab is sorted as it starts, by Item, its
-- rows are in that order and no header has an arrow (ui/table/Layout.lua). Any other sort counts there too
local GAIN_LEVELS = { { col = 1, desc = true } }
local GAIN_COLUMNS = { { sort = function(row) return row.gain end } }
function FM.BuyOwnOrder(levels)
    return ListId() == "disenchant" and #levels == 1 and levels[1].col == 1 and not levels[1].desc
end

---------------------------------------------------------------- every item of the snapshot (FRV-936)

local ALL = { id = "search", title = "All items" }
local ALL_NUMBERS = { "cheapest", "listed", "more", "upTo", "at", "live", "bidOnly", "old" } -- what a redraw can change of a row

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

-- You clicked something on the tab: the client's list is kept for the selected item (scan/ItemList.lua)
local function Touch()
    FM.ListTouch("buy")
end

-- Another row (nil: none) is the bar's and the panel's: a price that waits for your second click was the last one's
local function Select(row)
    if row and row.id == U.selected then return end
    FM.PurchaseStop()
    FM.PurchaseHear()
    U.lost, U.listAt = nil, nil
    U.selected, U.selKey, U.selBonus = row and row.id or nil, row and row.key or nil, row and row.bonus or nil
    U.form, U.picked, U.pickedTo, U.advance, U.first, U.known = nil, nil, nil, nil, nil, nil
end

-- Whether a click could buy something of a row: units to buy, and listings of others at or under its Up to; unseen: units
-- to buy of an item without any price yet, which its check tells. Never a recipe's pattern: only your own click goes there
local function HasBuy(row, unseen)
    if row.pattern or row.need and row.need <= 0 then return false end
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
-- under its heading (a list of more than one group, Plan and Disenchant); "Only what is left to buy" leaves out Need 0. lookup: the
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
    -- auctions you selected wait, or the bar says that the selection ended: their row stays also at Need 0
    local waits = U.picked and (next(U.picked) or U.picked == U.ended) and U.selected
    local out, items, keys, asks, pos = {}, {}, {}, {}, 0
    for _, group in ipairs(groups) do
        local rows = {}
        for _, item in ipairs(group.items or {}) do
            if not (leftOnly and IsNumber(item.need) and item.need <= 0) or waits == RowId(group, item) then
                rows[#rows + 1] = Row(group, item)
            end
        end
        if group.byGain and FM.BuyOwnOrder(levels) then
            SortRows(rows, GAIN_LEVELS, GAIN_COLUMNS)
        else
            SortRows(rows, levels, columns)
        end
        if rows[1] then
            if not lookup and (#groups > 1 or listId == "plan" or group.heading) then
                out[#out + 1] = { section = "buy:" .. group.id, sectionText = group.heading or group.title }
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

-- Handed on to the files after this one
BP.GREY, BP.ORANGE, BP.GREEN, BP.LABEL, BP.HEAD, BP.WHITE, BP.QUEUE_KEEP = GREY, ORANGE, GREEN, LABEL, HEAD, WHITE, QUEUE_KEEP
BP.BOUGHT_AGAIN, BP.SAID_KEEP, BP.RECHECK, BP.UPTO_NAME = BOUGHT_AGAIN, SAID_KEEP, RECHECK, UPTO_NAME
BP.BID_NAME, BP.U, BP.IsNumber, BP.Money, BP.Count, BP.Name = BID_NAME, U, IsNumber, Money, Count, Name
BP.QualityName, BP.Settings, BP.ListId, BP.SearchText = QualityName, Settings, ListId, SearchText
BP.LinkName = LinkName
BP.SetSearchText, BP.UpdateBar, BP.Shown, BP.Refresh, BP.AskId = SetSearchText, UpdateBar, Shown, Refresh, AskId
BP.Searched, BP.PriceOf, BP.FailedText, BP.CheckText, BP.Ladder = Searched, PriceOf, FailedText, CheckText, Ladder
BP.MoreListed, BP.WholeShown, BP.PauseClicks, BP.ClicksPaused = MoreListed, WholeShown, PauseClicks, ClicksPaused
BP.Select, BP.Touch = Select, Touch
