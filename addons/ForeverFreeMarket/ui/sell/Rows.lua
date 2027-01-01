local _, FM = ...

-- "Selling", the Sell tab in the Auction House window (FRV-50, Epic FRV-46; until 1.217 a tab of the marketplace, FRV-808; its
-- page: ui/ah/SellPage.lua): what you hold in your bags that can go to the AH, with the
-- price to list at, posted from the table. Its columns, rows, row tooltip, texts and the post bar are FM fields here
-- (the marketplace's files in ui/table/ have only the branches that call them). Loaded before them.
--   * Rows: one per item in your bags that is not soulbound and can go to the AH (FM.NeverSellable: no bind on pickup,
--     no quest item), of gear with "of the ..." variants one per variant you hold, named as the bag's link names it
--     (FRV-504, FRV-744: row.id = key, or key .. "/" .. bonus IDs; trade/Variants.lua); an item removed
--     from Selling has no row (FRV-1342, FM.SellRemoved), an ignored one has. Units in the bank are named in the
--     row tooltip: they can't be posted from there
--   * List at and Length (FRV-1024): the price rule's (FM.SellListing, trade/calc/SellShare.lua, over FM.ConfidencePrices) for
--     the row's units, what they cost you and their "Sell at least", on the newest search of the item (FM.live, when it is
--     newer than the latest snapshot), else on the latest snapshot: a price for 2, 8 and 24 hours with its Confidence, the
--     longest one that earns its deposit, or the one length of Settings > Marketplace > "Selling tab length". Your own
--     cheapest auction is never undercut (FRV-912). A variant's: the same on the listings of that variant alone
--     (FM.VariantPrice) and its usual price; without either an estimate from the other variants (orange, the tooltip says
--     so). Orange too: the cheapest listing is under 80% of the usual price (the market is low today)
--   * A row the rule has no price for (row.why) lists at a stand-in: 1c under the cheapest of others (FM.StandInPrice,
--     FRV-1313), orange, with the true reason in its tooltip and under the bar (SP.WhyLine). No post selects it as the next
--     row (SelectNext); selected by hand it goes out as any other, one under what it cost you by Check price only
--   * The bar's price and length follow the row's (a check of the price can move them) until you choose one, and its price the
--     length you choose; Deposit: the AH's calculator at the AH,
--     trade/Cost.lua's estimate away from it; You get: all units after the 5% cut; Profit: You get less the gold the
--     units cost (FM.PaidBasis: your pool of the item, trade/Pool.lua; looted units cost nothing, FRV-395; red = a
--     loss), for the share of units whose cost is known; "-" without one
--   * The post bar under the list, for the selected row (a click selects it): units (all by default, Max sets them
--     again), price (List at by default), length, one button, and Deposit, You get and Profit of what the bar holds
--     (FRV-731; the columns' own rules)
--   * One price check per selected row, as Blizzard's Sell page makes one (FRV-933): the item is searched (through the queue
--     the sniper shares, scan/SearchQueue.lua) by a click on its row unless its price is younger than FM.PRICE_FRESH seconds,
--     once as the next row after a post, and by Refresh; never by time and not when the AH opens (FRV-729). Post is grey
--     until its answer comes, at most FM.CHECK_WAIT seconds; without one the last price known counts, and the bar says how
--     old it is. From then on the bar keeps its price and length, however old they get and whatever else is searched, until
--     another row, Refresh or your own typing. While the page shows, the sniper and the background searches rest
--     (FM.SnipePageInTheWay): each would keep the AH busy, and Post grey, for half a second
--   * Post calls C_AuctionHouse.PostCommodity / PostItem (HasRestrictions) from the button's click only, never from a
--     timer or an event and never in combat. needsConfirmation: the button reads "Confirm" and its next click calls
--     ConfirmPostCommodity / ConfirmPostItem with the same arguments; Blizzard's own AUCTION_HOUSE_POST_WARNING popup
--     (its Accept confirms only Blizzard's own pending post) is hidden at once. Once the call went out nothing waits for
--     its answer (FRV-1039): the next row is the bar's at once, and your bags tell what became of it (ui/sell/Sent.lua)
--   * A click on Post posts or the bar says why, in the same frame (FRV-1041). Post is the one button that follows the AH's
--     throttle, as Blizzard's own does: a post is never sent into a busy one, whose client keeps one message only. The bar is
--     drawn again on each of the throttle's events, so Post is grey while it is busy and red the moment it is free. A button
--     that changed its meaning (Post -> "Post at X?" or Confirm, the next row's Post) or its price takes no click for
--     MOVED_WAIT seconds: a double click never answers what the first one asked
--   * Guards, each stops the post and says why: a single item under 1s, a price that nets less than a vendor pays, a
--     price under half the fresh cheapest listing (a second click on "Post at <price>?"), not enough gold for the
--     deposit, the AH's throttle not ready. The post is logged by scan/Ledger.lua's hooks like one of Blizzard's window
--   * The listings panel right of the table (FRV-734, ui/Listings.lua, as the Buy tab's): the selected row's listings, a
--     click on one setting the bar's price, and under them where the bar's price stands among them
--   * A bag item right-clicked at the AH opens this page with its row selected, whatever page showed (FRV-733, FRV-1231)
--   * Check price (FRV-1232): a price nobody typed that is under what the units cost you, or, without a known cost, under
--     half of the item's usual price, is posted only after a right-click and a window's Confirm (ui/sell/Ask.lua), by that click or, when
--     the game blocks it, by the next one on the button, which reads "Post at <price>" then (FRV-1326)

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local GREY = "|cFF9D9D9D"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local CUT = 0.05          -- the AH's cut of a sale (FM.TRADE.AH_CUT)
local ARM_WAIT = 10       -- seconds "Post at <price>?" waits for its second click
local LOW_SHARE = 0.5     -- a typed price under this share of the fresh cheapest listing needs a second click
local MARKET_LOW = 0.8    -- List at in orange: the cheapest listing under this share of the usual price
local SINGLE_FLOOR = 100  -- 1s: the least an auction of an item that does not stack may ask (seen in game)
local HOURS = { [1] = 2, [2] = 8, [3] = 24 } -- Blizzard's duration index on Forever (docs/forever-api-notes.md)
local LENGTHS = { 2, 3, 1 } -- the length menu: 8h, 24h, 2h
local PAGE_WAIT = 3       -- seconds Blizzard's Sell page has for its answer before the tab checks the price itself (FRV-733)
local MOVED_WAIT = FM.SELL_SENT_WAIT -- seconds the button takes no click after it changed its meaning or its price: the one rule
local PRICE_NAME = "ForeverMarketSellPrice" -- MoneyInputFrameTemplate names its boxes after its frame
local BID_NAME = "ForeverMarketSellBid"
local BID_LINE_X = 226 -- the message's left edge right of the Bid box (label, 10 px and the boxes, 186 px)

-- Selling's page: its view (nil before the first Auction House), and whether it shows
local function Page()
    return FM.AHPageView and FM.AHPageView("sell") or nil
end
local function Shows()
    return FM.AHPageShown ~= nil and FM.AHPageShown() == "sell"
end

-- selected = the id of the selected row; form = the post bar's values for it ({ id, key, units, price, duration,
-- priceSet = the price was typed (typed too) or is a clicked listing's, estimate = why the price is an estimate, fixed = price and length no longer follow the row, at = the check they come from }); check =
-- the price check of the selected row that has no answer yet ({ id, key, bonus, at = GetTime(), t = FM.Now() of its start, old,
-- oldAt = the answer before it, page = Blizzard's Sell page asks, late = that gave no answer while another page showed, over
-- = Post waits no longer }); sentAt = the last post's click; confirm = a post the server wants confirmed; armed =
-- a "Post at <price>?" waiting for its second click; note = the bar's message (FM.SellNote); bar = its frames;
-- asked = this tab's last search ({ key, t, page = it is Blizzard's Sell page's }); await = a bag item selected, whose price
-- that page is asking for ({ id }); shown = what the bar last offered to post ({ id, price, duration }); movedAt = an
-- answer changed that price or that length (moved: which), or your click made the button ask something else (moved nil); doubt = the texts of Check price while
-- the button reads it (Post.lua, Doubt); word =
-- what the last click on a control that took none was told ({ text, at }); yes = what you said yes to in Check price's window and
-- the button posts at your next click ({ an Offer of Post.lua, ask, blocked = the game blocked the window's own call }); askBlocked =
-- it did this session; posting = the name of the item whose post call runs; blocked = the game blocked that call; panel = the listings panel
local S = { selected = nil, form = nil, sentAt = nil, confirm = nil, armed = nil, note = nil, bar = nil, holdings = nil }
FM.sellState = S -- for the tests

-- What the files of ui/sell/ hand on to the ones after them: this is the first (Sent.lua alone stands before it)
local SP = {}
FM.SellParts = SP

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Money(copper, color)
    if not IsNumber(copper) then return GREY .. "-|r" end
    return (color or "") .. FM.FormatMoney(copper) .. (color and "|r" or "")
end

local function Name(key)
    return FM.GetName(key)
end

-- An item's name in its quality color: the client's quality, else the saved one (FRV-275, core/Store.lua); name: a
-- variant's own, with its "of the ..."
local function QualityName(key, name)
    name = name or Name(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if IsNumber(quality) and C_Item and C_Item.GetItemQualityColor then
        local ok2, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok2 and type(hex) == "string" then return "|c" .. hex .. name .. "|r" end
    end
    return WHITE .. name .. "|r"
end

-- What a vendor pays for one unit (the client's sell price), nil while not known
local function VendorPays(key)
    local id = FM.ItemIDFromKey(key)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not (id and getInfo) then return nil end
    local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(getInfo, id)
    return (ok and IsNumber(sell)) and sell or nil
end

local function Gold()
    local money = GetMoney and GetMoney()
    return IsNumber(money) and money or nil
end

---------------------------------------------------------------- what you hold

local NAME_TRIES = 10 -- the bags are read again this many times, a second apart, for links whose name is not loaded

-- The row's id of an item by its bag link, with whether the item has variants and the link's own: the item key, of a
-- variant "<key>/<bonus IDs>" ("?": not told yet)
local function IdOf(key, link)
    local variants = FM.IsVariant(key, link)
    local bonus = variants and FM.LinkBonus(link) or nil
    return variants and (key .. "/" .. (bonus or "?")) or key, variants, bonus
end

-- [id] = { id, key, bonus, variants, name, units, slots = { { bag, slot, count, link } } } of the sellable items in your
-- bags (not bound, not bind on pickup, no quest item), read again after every change of the bags. id = the item key, of a
-- variant the key and its bonus IDs; name = the variant's own from the bag's link; bonus nil: no variant, or not told yet
-- (its link's name is not loaded: the bags are read again a second later)
local function Holdings()
    if S.holdings then return S.holdings end
    local out, unnamed = {}, false
    for _, s in ipairs(FM.BagSlots and FM.BagSlots() or {}) do
        local key = tostring(s.id)
        if not s.bound and not FM.NeverSellable(key) then
            local id, variants, bonus = IdOf(key, s.link)
            if type(s.link) == "string" and FM.LinkNameless(s.link) then
                unnamed = true
                if FM.SearchLoadItem then FM.SearchLoadItem(key) end
            end
            local h = out[id]
            if not h then
                h = { id = id, key = key, bonus = bonus, variants = variants, name = variants and FM.LinkName(s.link) or nil,
                    units = 0, slots = {} }
                out[id] = h
            end
            h.units = h.units + (s.count or 1)
            h.slots[#h.slots + 1] = { bag = s.bag, slot = s.slot, count = s.count or 1, link = s.link }
        end
    end
    S.holdings = out
    -- the selected item turned out to have variants (a search or a scan just told), or the other way round: its row is
    -- another one now
    local selected = S.selected
    if selected and not out[selected] then
        local key = selected:match("^[^/]+")
        if selected:find("/", 1, true) and not selected:find("/?", 1, true) then
            if out[key] then S.selected = key end
        else
            local first
            for id, h in pairs(out) do
                if h.key == key and (not first or id < first) then first = id end
            end
            S.selected = first or selected
        end
        if S.check and S.check.id == selected then S.check.id = S.selected end -- (its check is that row's now)
    end
    if not unnamed then
        S.nameTries = 0
    elseif not S.nameWait and (S.nameTries or 0) < NAME_TRIES and C_Timer and C_Timer.After then
        S.nameWait, S.nameTries = true, (S.nameTries or 0) + 1
        C_Timer.After(1, function()
            S.nameWait, S.holdings = nil, nil
            if Shows() and FM.RefreshTable then FM.RefreshTable(Page()) end
        end)
    end
    return out
end

-- What you hold of a row's id, nil when it left your bags
local function Held(id) return id and Holdings()[id] or nil end
FM.SellHeld = Held

-- The first stack of a row a post can take: those before it are on their way (ui/sell/Sent.lua)
local function Stack(h)
    local sent = FM.SellOnWay(h.id)
    for _, s in ipairs(h.slots) do
        if s.count > sent then return s end
        sent = sent - s.count
    end
    return h.slots[1]
end

-- The item location of that stack, nil when your bags have none
local function Location(id)
    local h = Held(id)
    local s = h and Stack(h)
    if not (s and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
    local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, s.bag, s.slot)
    return ok and loc or nil
end

-- The kind a post goes out as, by the one rule of every asker (FM.SearchKind, scan/SearchForms.lua): "c" a commodity, "i"
-- sold per auction. At the AH its own word for the bag item decides alone: nil while it has not told (its data is not
-- loaded yet)
local function Kind(key, loc)
    local kind, _, waits = FM.SearchKind(key, loc)
    if waits then return nil end
    return kind
end

---------------------------------------------------------------- prices

-- The time from which the first batch of a longer answer counts: this tab's own search of the item, which is sorted by
-- price, so it holds the cheapest listings (review round 1 of PR 100; another search's batch may be sorted otherwise)
local function AskedSince(key)
    local asked = S.asked
    if not (asked and asked.key == key) then return nil end
    -- Blizzard's page sorts as it likes: its first batch counts only when it proved to be the cheapest part (upTo)
    local first = asked.page and FM.livePartial and FM.livePartial[key]
    if first and not first.upTo then return nil end
    return asked.t
end

-- The price info an item without variants is priced from: its newest search (FM.LiveAnswer) when it is newer than the
-- latest snapshot, else the latest snapshot; second value the search's time (nil: the snapshot)
local function PriceOf(key)
    local r = FM.HouseR()
    local live = FM.LiveAnswer(key, nil, AskedSince(key))
    local snapT = r.last and r.last.t or 0
    if live and live.t >= snapT then return live, live.t end
    if not (r.last and FM.FpView) then return nil, nil end
    if S.viewOf ~= r.last then S.view, S.viewOf = FM.FpView(r.last), r.last end
    return S.view.Get(key), nil
end

-- A search that tells the row's listings (a variant's: of the item or of that variant alone) younger than FM.PRICE_FRESH
-- seconds and not from before what you did to the item (old: also one from before it): its age, else nil
local function FreshAge(id, old)
    local h = Held(id)
    if not h then return nil end
    local live, at = FM.LiveAnswer(h.key, h.variants and h.bonus or nil, AskedSince(h.key))
    if not live or not old and FM.ListingsOld(h.key, h.variants and h.bonus or nil, live) then return nil end
    local age = FM.Now() - at
    return age < FM.PRICE_FRESH and age or nil
end

-- The deposit of units for a duration: the AH's calculator at the AH (an item sold per auction pays per auction:
-- one auction's answer times the units, FRV-234), else the estimate of trade/Cost.lua
local function Deposit(key, units, duration, kind, loc)
    local ah = C_AuctionHouse
    if FM.ahOpen and ah and units >= 1 then
        local ok, value
        if kind == "c" and ah.CalculateCommodityDeposit then
            ok, value = pcall(ah.CalculateCommodityDeposit, FM.ItemIDFromKey(key), duration, units)
        elseif kind == "i" and loc and ah.CalculateItemDeposit then
            ok, value = pcall(ah.CalculateItemDeposit, loc, duration, 1)
            if ok and IsNumber(value) then value = value * units end
        end
        if ok and IsNumber(value) and value >= 0 then return math_floor(value + 0.5) end
    end
    if units < 1 or not FM.Deposit then return nil end
    return FM.Deposit(key, units, duration, kind)
end

-- What units of an item make at this take (You get): the take less the gold the units cost, for the share of them whose
-- cost is known; nil when none is. Second value that share's units, third their copper: those that cost gold, and those
-- counted at no cost (looted, or held before the pool started). The Profit column's and the post bar's one rule
local function ProfitOf(key, units, get)
    local goldN, gold, freeN = FM.PaidBasis(key, units)
    local known = math_min(units, goldN + freeN)
    if not get or known <= 0.0005 then return nil, known, gold end
    local share = known >= units - 0.0005 and 1 or known / units
    return math_floor(get * share - gold), known, gold
end

-- One row: what you hold of an item (or of one variant of it) and what listing it pays. listings: your auctions per item at the
-- open Auction House (HouseOwn); a variant counts those of all its item's variants, whose buyers are the same
local function Row(h, listings)
    local key, units, kind = h.key, h.units, FM.SearchKind(h.key)
    local p, at, usual, usualDays, own, upTo, last
    local yours = listings()[key]
    local o = { kind = kind, listed = yours and yours.n or 0 }
    if h.variants then
        p = FM.VariantPrice(key, h.bonus, AskedSince(key))
        at, usual, usualDays, own, upTo = p.at, p.usual, p.days, p.ownMin, p.upTo
        o.usual, o.guess = usual or false, p.guess
        last = FM.HouseGear(key)
    else
        p, at = PriceOf(key)
        usual, usualDays = FM.UsualNow(key, FM.Now())
        -- also what you posted since the search that prices it (FRV-755)
        own = FM.OwnCheapest(key, nil, at)
        if p and IsNumber(p.ownMin) and not (own and own <= p.ownMin) then own = p.ownMin end
        upTo = p and p.partial and p.upTo or nil
        last = FM.HouseR().last
    end
    -- (the Market Data's prices are an estimate, no view)
    o.view = { ladder = p and p.ladder or {}, upTo = upTo, t = at or last and last.source ~= "pack" and last.t or nil }
    o.own = own
    local L = FM.SellListing(key, units, o)
    local row = { id = h.id, key = key, sell = true, units = units, slots = h.slots, p = p, at = at, listing = L, lines = L.lines,
        listAt = L.listAt, src = L.src, why = L.why, duration = L.duration, usual = usual, usualDays = usualDays, kind = kind,
        ownMin = own, variants = h.variants, bonus = h.bonus, name = h.name, link = h.slots[1] and h.slots[1].link or nil }
    local _, sellable, sellableBags = FM.Owned(key)
    row.bank = math_max(0, (sellable or 0) - (sellableBags or 0))
    local cheapest = p and p.ladder and p.ladder[1] and p.ladder[1][1]
    row.cheapest = cheapest
    row.low = (IsNumber(cheapest) and IsNumber(usual) and cheapest < MARKET_LOW * usual) or false
    row.estimate = L.src == "est" or nil
    row.deposit = Deposit(key, units, L.duration, kind, nil)
    if L.listAt then row.youGet = math_floor(L.listAt * units * (1 - CUT)) end
    row.profit, row.knownN, row.paid = ProfitOf(key, units, row.youGet)
    return row
end

-- Your auctions at the open Auction House (FRV-896), with what you posted since they were read last
local function HouseOwn()
    return FM.InHouse(FM.openHouse, FM.OwnListings)
end

-- The rows of the tab (ui/table/Rows.lua filters, searches and sorts them)
function FM.SellTabRows()
    local rows, byKey = {}, nil
    local function Listings() -- (read once)
        byKey = byKey or HouseOwn()
        return byKey
    end
    for _, h in pairs(Holdings()) do rows[#rows + 1] = Row(h, Listings) end
    return rows
end

-- Handed on to the files after this one
SP.GREY, SP.RED, SP.ORANGE, SP.GREEN, SP.LABEL, SP.HEAD, SP.HOURS = GREY, RED, ORANGE, GREEN, LABEL, HEAD, HOURS
SP.IsNumber, SP.Money, SP.Name, SP.QualityName, SP.Deposit, SP.CUT, SP.ARM_WAIT = IsNumber, Money, Name, QualityName, Deposit, CUT, ARM_WAIT
SP.LOW_SHARE, SP.SINGLE_FLOOR, SP.MOVED_WAIT, SP.S, SP.VendorPays, SP.Gold, SP.Holdings = LOW_SHARE, SINGLE_FLOOR, MOVED_WAIT, S, VendorPays, Gold, Holdings
SP.Held, SP.Stack, SP.Location, SP.Kind, SP.AskedSince, SP.ProfitOf, SP.Row = Held, Stack, Location, Kind, AskedSince, ProfitOf, Row
SP.HouseOwn, SP.BID_LINE_X, SP.PAGE_WAIT, SP.Page, SP.Shows, SP.IdOf, SP.FreshAge = HouseOwn, BID_LINE_X, PAGE_WAIT, Page, Shows, IdOf, FreshAge
SP.LENGTHS, SP.PRICE_NAME, SP.BID_NAME, SP.WHITE = LENGTHS, PRICE_NAME, BID_NAME, WHITE
