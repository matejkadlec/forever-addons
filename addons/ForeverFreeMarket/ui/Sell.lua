local _, FM = ...

-- "Selling", the Sell tab in the Auction House window (FRV-50, Epic FRV-46; until 1.217 a tab of the marketplace, FRV-808; its
-- page: ui/ah/SellPage.lua): what you hold in your bags that can go to the AH, with the
-- price to list at, posted from the table. Its columns, rows, row tooltip, texts and the post bar are FM fields here
-- (the marketplace's files in ui/table/ have only the branches that call them). Loaded before them.
--   * Rows: one per item in your bags that is not soulbound and can go to the AH (FM.NeverSellable: no bind on pickup,
--     no quest item), of gear with "of the ..." variants one per variant you hold, named as the bag's link names it
--     (FRV-504, FRV-744: row.id = key, or key .. "/" .. bonus IDs; trade/Variants.lua); ignored items show in Items >
--     Ignored only (ui/table/Rows.lua). Units in the bank are named in the
--     row tooltip: they can't be posted from there
--   * List at: the table's one rule (FM.SellListAt, trade/calc/SellShare.lua) on the newest search of the item (FM.live, when
--     it is newer than the latest snapshot), else on the latest snapshot; your own cheapest auction is never
--     undercut. Over the item's last 7 days it is half way back to them (FM.RisenListPrice, FRV-783; the tooltip says why).
--     Orange: the cheapest listing is under 80% of the usual price (the market is low today). A variant's:
--     the same rule on the listings of that variant alone (FM.VariantPrice); with none, its usual price, else an
--     estimate from the other variants (orange, the tooltip says so): never empty
--   * Length: that of the item's pick on the Picks tab (FM.PickHours, FRV-830), else 2h or 8h, the one that brings more
--     for the row's units at List at (FM.ListingLength, FRV-828; the row tooltip says why), or the one length of Settings > Marketplace > "Selling tab length" (FM.SellLength, FRV-599). The
--     bar's follows the row's (a check of the price can move it) until you choose one; Deposit: the AH's calculator at the AH,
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
--     (its Accept confirms only Blizzard's own pending post) is hidden at once. AUCTION_HOUSE_AUCTION_CREATED (several
--     single items: AUCTION_MULTISELL_UPDATE until all are created) ends the post and selects the next row; an error
--     event or no answer in POST_WAIT seconds keeps the row and says why
--   * Guards, each stops the post and says why: a single item under 1s, a price that nets less than a vendor pays, a
--     price under half the fresh cheapest listing (a second click on "Post at <price>?"), not enough gold for the
--     deposit, the AH's throttle not ready. The post is logged by scan/Ledger.lua's hooks like one of Blizzard's window
--   * The listings panel right of the table (FRV-734, ui/Listings.lua, as the Buy tab's): the selected row's listings, a
--     click on one setting the bar's price, and under them where the bar's price stands among them
--   * A bag item given to the AH's Sell page (a right-click on it) selects its row here (FRV-733)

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

local GREY = "|cFF9D9D9D"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local CUT = 0.05          -- the AH's cut of a sale (FM.TRADE.AH_CUT)
local POST_WAIT = 15      -- seconds a post waits for its answer
local ARM_WAIT = 10       -- seconds "Post at <price>?" waits for its second click
local LOW_SHARE = 0.5     -- a typed price under this share of the fresh cheapest listing needs a second click
local MARKET_LOW = 0.8    -- List at in orange: the cheapest listing under this share of the usual price
local SINGLE_FLOOR = 100  -- 1s: the least an auction of an item that does not stack may ask (seen in game)
local HOURS = { [1] = 2, [2] = 8, [3] = 24 } -- Blizzard's duration index on Forever (docs/forever-api-notes.md)
local LENGTHS = { 2, 3, 1 } -- the length menu: 8h, 24h, 2h
local PAGE_WAIT = 3       -- seconds Blizzard's Sell page has for its answer before the tab checks the price itself (FRV-733)
local MOVED_WAIT = 0.5    -- seconds Post takes no click after a late answer changed its price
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
-- priceSet = the price was typed, estimate = why the price is an estimate, fixed = price and length no longer follow the row, at = the check they come from }); check =
-- the price check of the selected row that has no answer yet ({ id, key, bonus, at = GetTime(), t = FM.Now() of its start, old,
-- oldAt = the answer before it, page = Blizzard's Sell page asks, late = that gave no answer while another page showed, over
-- = Post waits no longer }); post = the post on its way; confirm = a post the server wants confirmed; armed =
-- a "Post at <price>?" waiting for its second click; note = the bar's message ({ text, color, at }); bar = its frames;
-- asked = this tab's last search ({ key, t, page = it is Blizzard's Sell page's }); await = a bag item selected, whose price
-- that page is asking for ({ id }); shown = what the bar last offered to post ({ id, price, duration }); movedAt = an
-- answer changed that price or that length (moved: which); panel = the listings panel
local S = { selected = nil, form = nil, post = nil, confirm = nil, armed = nil, note = nil, bar = nil, holdings = nil }
FM.sellState = S -- for the tests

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
local function Held(id)
    return id and Holdings()[id] or nil
end

-- The item location of the first stack of a row, nil when your bags have none
local function Location(id)
    local h = Held(id)
    local s = h and h.slots[1]
    if not (s and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
    local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, s.bag, s.slot)
    return ok and loc or nil
end

-- The kind a post goes out as, by the one rule of every asker (FM.SearchKind, scan/SearchQueue.lua): "c" a commodity, "i"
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
-- seconds: its age, else nil
local function FreshAge(id)
    local h = Held(id)
    if not h then return nil end
    local live, at = FM.LiveAnswer(h.key, h.variants and h.bonus or nil, AskedSince(h.key))
    if not live then return nil end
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

-- What one of these units cost you, as ProfitOf counts it (the average of those whose cost is known); nil when none is
local function UnitCost(key, units)
    local goldN, gold, freeN = FM.PaidBasis(key, units)
    if goldN + freeN <= 0.0005 then return nil end
    return gold / (goldN + freeN)
end

-- One row: what you hold of an item (or of one variant of it) and what listing it pays. listings: your auctions per item
-- (FM.OwnListings), asked only for a variant
local function Row(h, listings)
    local key = h.key
    local p, at, listAt, src, usual, floor, usualDays, why, ownMin, listed
    if h.variants then
        local price = FM.VariantPrice(key, h.bonus, AskedSince(key))
        p, at, listAt, src, usual, floor = price, price.at, price.listAt, price.src, price.usual, price.floor
        usualDays, why, ownMin = price.days, price.why, price.ownMin
        -- the Length's rule counts the buyers of the item, all its variants together, and so your listed units: from your
        -- auctions, as Picks counts them (a check of one variant tells nothing of the others, nor the item's last answer
        -- or snapshot of what you posted or cancelled since)
        local yours = listings()[key]
        listed = yours and yours.n
    else
        p, at = PriceOf(key)
        listed = p and p.own
        -- what you posted since the search that prices it (FRV-755)
        local own = FM.OwnCheapest(key, nil, at)
        listAt, src, usual, floor, usualDays, why = FM.SellListAt(key, p, own)
        ownMin = p and p.ownMin
        if own and not (IsNumber(ownMin) and ownMin <= own) then ownMin = own end
    end
    local kind = FM.SearchKind(key)
    local units = h.units
    local duration, rate, lengthWhy = FM.SellLength(key, { n = units, price = listAt, cost = UnitCost(key, units),
        listed = listed, commodity = kind == "c", kind = kind, usual = usual })
    local row = { id = h.id, key = key, sell = true, units = units, slots = h.slots, p = p, at = at, listAt = listAt, src = src,
        usual = usual, usualDays = usualDays, why = why, floor = floor, duration = duration, rate = rate, kind = kind, variants = h.variants, bonus = h.bonus,
        name = h.name, link = h.slots[1] and h.slots[1].link or nil }
    row.ownMin, row.lengthWhy = ownMin, lengthWhy
    local _, sellable, sellableBags = FM.Owned(key)
    row.bank = math_max(0, (sellable or 0) - (sellableBags or 0))
    local cheapest = p and p.ladder and p.ladder[1] and p.ladder[1][1]
    row.cheapest = cheapest
    row.low = (IsNumber(cheapest) and IsNumber(usual) and cheapest < MARKET_LOW * usual) or false
    row.estimate = src == "est" or nil
    row.deposit = Deposit(key, units, duration, kind, nil)
    if listAt then row.youGet = math_floor(listAt * units * (1 - CUT)) end
    row.profit, row.knownN, row.paid = ProfitOf(key, units, row.youGet)
    return row
end

-- Your auctions at the open Auction House (FRV-896)
local function HouseOwn()
    return FM.InHouse(FM.openHouse, FM.OwnListings)
end

-- The rows of the tab (ui/table/Rows.lua filters, searches and sorts them)
function FM.SellTabRows()
    local rows, byKey = {}, nil
    local function Listings() -- read once, when the first variant asks
        byKey = byKey or HouseOwn()
        return byKey
    end
    for _, h in pairs(Holdings()) do rows[#rows + 1] = Row(h, Listings) end
    return rows
end

---------------------------------------------------------------- columns

local function Hours(duration)
    return (HOURS[duration] or "?") .. "h"
end

-- Why the row's Length is what it is
local function LengthWhy(row)
    return row.lengthWhy and FM.LengthWhy(row.duration, row.lengthWhy) or "Settings > Marketplace > Selling tab length"
end

-- The columns' width: the listings panel takes the rest of the window (FRV-734, ui/table/)
FM.SELL_LIST_W = 515 -- (its columns together)

FM.SELL_COLUMNS = {
    -- the eye of a price watch after the name (FRV-145)
    { title = "Item", width = 170, align = "LEFT",
        text = function(r) return QualityName(r.key, r.name) .. (FM.WatchMark and FM.WatchMark(r.key) or "") end,
        sort = function(r) return r.name or Name(r.key) end },
    { title = "Units", tip = "Units: what you hold of it in your bags (the bank's in the row tooltip: they can't be posted from there).",
        width = 45, text = function(r) return FM.FormatCount(r.units) end, sort = function(r) return r.units end },
    { title = "List at", tip = "List at: the price per unit to list at, the marketplace's rule in every tab: 1c under the cheapest auction of others (never under 1s for an item that does not stack), never under your own cheapest auction. In a risen market, with the cheapest auction over the item's average of the last 7 days: half way between the two, never over 150% of that average. An \"of the ...\" variant: the same on its own listings. Orange: the cheapest listing is under 80% of the usual price, the market is low today, or an estimate from the other variants (the row tooltip tells which). Selecting a row at the AH checks its price.",
        width = 85, text = function(r)
            return Money(r.listAt, (r.low or r.estimate) and ORANGE or nil)
        end, sort = function(r) return r.listAt end },
    { title = "Length", tip = "Length: 2h or 8h, the one that leaves more: 2h when the margin is small against the deposit an unsold listing loses (the row tooltip says why); an item on the Picks tab starts with its pick's. Or the one length of Settings > Marketplace > Selling tab length. 24h only when you choose it. The bar below can change it for one post.", width = 50,
        text = function(r) return Hours(r.duration) end, sort = function(r) return HOURS[r.duration] end },
    { title = "You get", tip = "You get: all units at List at, after the AH's 5% cut.", width = 85, default = true,
        text = function(r) return Money(r.youGet) end, sort = function(r) return r.youGet end },
    { title = "Profit", tip = "Profit: You get less the gold these units cost (your purchases, the materials of your crafts, a vendor's price; looted or gathered units and units held before Forever Free Market count at no cost), as the item tooltip shows. Red: listing at this price loses money. \"-\": what they cost is not known yet.",
        width = 80, text = function(r)
            if not r.profit then return GREY .. "-|r" end
            return Money(r.profit, r.profit < 0 and RED or GREEN)
        end, sort = function(r) return r.profit end }
}

---------------------------------------------------------------- tooltip

local function Line(tip, label, value)
    tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Header(tip, text)
    tip:AddLine(" ")
    tip:AddLine(HEAD .. text .. "|r")
end

-- (a "blend" has its own text, row.why: FM.RisenText)
local SRC_TEXT = { ah = "1c under the cheapest auction of others",
    own = "your own cheapest auction (never undercut)",
    history = "its usual price (no listing of it seen now)", est = "an estimate from the other \"of the ...\" variants", last = "the last price seen (nothing listed now)" }

-- "about 6h at 40 per 12h", "more than a week", nil while not measured
local function SellTime(units, rate)
    if not (IsNumber(rate) and rate > 0) then return nil end
    local hours = units / (rate / 12)
    local when
    if hours < 1 then
        when = "under an hour"
    elseif hours < 48 then
        when = string_format("about %dh", math_floor(hours + 0.5))
    elseif hours < 24 * 7 then
        when = string_format("about %d days", math_floor(hours / 24 + 0.5))
    else
        when = "more than a week"
    end
    return when .. string_format(" at %s per 12h", FM.FormatCount(math_floor(rate + 0.5)))
end

-- Why a variant's price is an estimate: what is known of its listings, no more
local function EstimateWhy(row)
    if not row.bonus then return "Its \"of the ...\" is not loaded yet" end
    if row.p and row.p.short then return "The AH sent only the cheapest part of a long list, without this variant" end
    if row.p and (row.p.unread or 0) > 0 then return "No listing is known to be of this variant" end
    return "Nobody lists this variant"
end

-- The row tooltip's lines (also a sticky window's); its sections Market and Listing follow Settings > Tooltips (FRV-546,
-- FM.TipSection: tip is then the writer of ui/RowTips.lua)
-- (above: under the item's own tooltip, which has its name)
function FM.SellTooltipLines(tip, row, above)
    if not above then tip:AddLine(QualityName(row.key, row.name)) end
    -- your units in your bags and what you get are the Units and You get columns' (FRV-551); the bank's are not
    if (row.bank or 0) > 0 then
        if above then tip:AddLine(" ") end
        tip:AddLine(GREY .. "+" .. FM.FormatCount(row.bank) .. " in the bank" .. (row.variants and " (of every \"of the ...\")" or "") .. ": they can't be posted from there|r", 1, 1, 1, true)
    end
    if FM.TipSection then FM.TipSection(tip, "market") end
    Header(tip, "Market")
    local ladder = row.p and row.p.ladder or {}
    if ladder[1] then
        local parts = {}
        for i = 1, math_min(4, #ladder) do
            parts[#parts + 1] = Money(ladder[i][1]) .. " x" .. FM.FormatCount(ladder[i][2])
        end
        Line(tip, "Others now", table.concat(parts, ", ") .. (#ladder > 4 and (GREY .. " ...|r") or ""))
    else
        Line(tip, "Others now", GREY .. (row.p and row.p.short and "none in the part the AH sent|r" or "none listed|r"))
    end
    Line(tip, "Usual price", Money(row.usual) .. GREY .. FM.UsualDaysText(row.usualDays) .. "|r")
    -- a variant: what the others of the item ask, and the listings that count for none
    local sisters = row.variants and row.p.sisters
    if sisters then
        tip:AddLine(GREY .. (sisters.n > 1 and string_format("%d other variants list from %s to %s.", sisters.n,
            FM.FormatMoney(sisters.low), FM.FormatMoney(sisters.high)) or ("One other variant lists from " .. FM.FormatMoney(sisters.low) .. "."))
            .. "|r", 1, 1, 1, true)
    end
    if row.variants and (row.p.unread or 0) > 0 then
        tip:AddLine(GREY .. FM.FormatCount(row.p.unread) .. (row.p.unread == 1 and " listing" or " listings")
            .. " left out: the AH did not tell their variant.|r", 1, 1, 1, true)
    end
    if IsNumber(row.ownMin) then Line(tip, "Your cheapest", Money(row.ownMin)) end
    if row.listAt then
        local atYours = 0
        for _, level in ipairs(ladder) do
            if level[1] <= row.listAt then atYours = atYours + level[2] end
        end
        Line(tip, "Others at your price", FM.FormatCount(atYours) .. GREY .. " units at or under it|r")
    end
    tip:AddLine(GREY .. (row.at and ("Prices of a search " .. FM.FormatAge(FM.Now() - row.at) .. " ago.")
        or "Prices of the latest snapshot; selecting the row at the AH checks them.") .. "|r", 1, 1, 1, true)
    if FM.TipSection then FM.TipSection(tip, "listing") end
    Header(tip, "Listing")
    Line(tip, "List at", Money(row.listAt, (row.low or row.estimate) and ORANGE or nil) .. (row.src and (GREY .. "  " .. (row.why or SRC_TEXT[row.src]) .. "|r") or ""))
    if row.low then tip:AddLine(ORANGE .. "The cheapest listing is under 80% of the usual price: the market is low today.|r", 1, 1, 1, true) end
    if row.estimate then
        tip:AddLine(ORANGE .. EstimateWhy(row) .. ": the price is an estimate from the other variants, look at it before you post.|r", 1, 1, 1, true)
    end
    Line(tip, "Length", Hours(row.duration) .. GREY .. "  " .. LengthWhy(row) .. "|r")
    for d = 1, 3 do
        Line(tip, "Deposit " .. Hours(d), Money(Deposit(row.key, row.units, d, row.kind, nil)))
    end
    Line(tip, "Sells in", (SellTime(row.units, row.rate) or (GREY .. "not measured yet|r"))
        .. (row.variants and row.rate and (GREY .. " (all variants)|r") or ""))
    -- what your last listings of it sold (FRV-442): "Your last 6 listings: 41 of 60 sold (68%)"
    local batchesLabel, batchesValue
    if FM.OwnBatchesLine then batchesLabel, batchesValue = FM.OwnBatchesLine(row.key) end
    if batchesLabel then Line(tip, batchesLabel, batchesValue) end
    if row.profit then
        local of = row.knownN < row.units - 0.0005 and (GREY .. string_format("  for the %s of %s units with a known cost (%s)",
            FM.FormatCount(math_floor(row.knownN + 0.5)), FM.FormatCount(row.units), FM.FormatMoney(row.paid)) .. "|r")
            or (GREY .. (row.paid >= 0.5 and ("  they cost you " .. FM.FormatMoney(row.paid)) or "  they cost you nothing") .. "|r")
        Line(tip, "Profit", Money(row.profit, row.profit < 0 and RED or GREEN) .. of)
    end
end

-- The hints at the bottom of the hover tooltip, each from the help source (FM.GuideHint, FRV-450)
function FM.SellHints(tip, row, tab)
    local r, g, b = 0.4, 0.75, 1
    FM.HintLine(tip, FM.ahOpen and FM.GuideHint("sell.select", "select it for the post bar (its price is checked)", row, tab)
        or FM.GuideHint("sell.select", nil, row, tab), r, g, b)
    FM.HintLine(tip, FM.GuideHint("row.link", nil, row, tab), r, g, b)
    FM.RowCommonHints(tip, row, r, g, b, tab)
    FM.HintLine(tip, FM.GuideHint("row.menu", "menu", nil, tab), r, g, b)
end

-- The text of an empty list (what the tab is: its tab button's tooltip, ui/table/Tabs.lua)
function FM.SellEmptyText()
    return "Nothing in your bags can go to the AH (soulbound, quest and bind on pickup items never can)."
end

---------------------------------------------------------------- the post bar

local function RowOf(id)
    local h = Held(id)
    return h and Row(h, HouseOwn) or nil
end

-- Whether a bag location still holds the item of key, with at least units at the AH (review round 4 of PR 100: an
-- ItemLocation is only a bag and a slot, so a bag sorted or a stack moved while Confirm waits must not post another
-- item): C_Item.DoesItemExist, C_Item.GetItemID, GetAvailablePostCount
-- The link of the item in a bag slot now (C_Container.GetContainerItemInfo, as the bags are read), nil without one
local function SlotLink(bag, slot)
    if not (C_Container and C_Container.GetContainerItemInfo and bag and slot) then return nil end
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    local link = ok and type(info) == "table" and info.hyperlink or nil
    if type(link) ~= "string" or FM.IsSecret(link) then return nil end
    return link
end

-- Two links of one variant: the same "of the ..." (FM.LinkBonus), else (a name not loaded) the same link
local function SameVariant(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local va, vb = FM.LinkBonus(a), FM.LinkBonus(b)
    if va and vb then return va == vb end
    return a == b
end

-- link, bag, slot: for an item with variants the stack its price was typed for, which the slot must still hold (review
-- round 6 of PR 100: another variant of the same item in the slot must not go at that price)
local function Holds(loc, key, units, link, bag, slot)
    if not (loc and C_Item and C_Item.DoesItemExist and C_Item.GetItemID) then return false end
    local okExists, exists = pcall(C_Item.DoesItemExist, loc)
    if not (okExists and exists == true) then return false end
    local okID, id = pcall(C_Item.GetItemID, loc)
    if not (okID and IsNumber(id) and id == FM.ItemIDFromKey(key)) then return false end
    if link and not SameVariant(SlotLink(bag, slot), link) then return false end
    local ah = C_AuctionHouse
    if units and ah and ah.GetAvailablePostCount then
        local okCount, count = pcall(ah.GetAvailablePostCount, loc)
        if okCount and IsNumber(count) and count < units then return false end
    end
    return true
end

-- The units the post may take: the AH's count for the item at the AH (GetAvailablePostCount), else your bags'
local function MaxUnits(id, loc)
    local h = Held(id)
    local n = h and h.units or 0
    local ah = C_AuctionHouse
    if FM.ahOpen and loc and ah and ah.GetAvailablePostCount then
        local ok, count = pcall(ah.GetAvailablePostCount, loc)
        if ok and IsNumber(count) and count > 0 then n = count end
    end
    return n
end

-- Whether the bar has a Bid box for an item of this kind ("i": sold per auction; FRV-810, Settings > Marketplace)
local function TakesBid(kind)
    return kind == "i" and FM.GetSettings().tableSellBid == true
end

-- The check of the selected row's price that has no answer yet, nil without one (FRV-933). over: it failed or took too long,
-- Post waits no longer; a late answer still sets the price
local function OpenCheck()
    local c = S.check
    local h = c and c.id == S.selected and Held(c.id)
    if not h then
        S.check = nil
        return nil
    end
    local live, at = FM.LiveAnswer(c.key, h.variants and h.bonus or nil, AskedSince(c.key))
    local ended = not c.page and FM.SearchRequestEnded and FM.SearchRequestEnded(c.key, "sell", c.bonus)
    if live and at >= c.t and (live ~= c.old or at ~= c.oldAt) or ended and (ended.how == "answered" or ended.how == "empty") then
        S.check = nil
        return nil
    end
    if InCombatLockdown and InCombatLockdown() then c.at = GetTime() end -- (the search goes out after the fight)
    c.over = GetTime() - c.at >= FM.CHECK_WAIT
        or not c.page and FM.SearchRequestFailed ~= nil and FM.SearchRequestFailed(c.key, "sell", c.bonus) or false
    return c
end

-- A check of a row starts now; page: Blizzard's Sell page asks for it
local function StartCheck(id, key, bonus, page)
    local old, oldAt = FM.LiveAnswer(key, bonus, AskedSince(key))
    S.check = { id = id, key = key, bonus = bonus, page = page, at = GetTime(), t = FM.Now(), old = old, oldAt = oldAt }
    if S.form and S.form.id == id then S.form.fixed = nil end
end

-- The form of the selected row: all units, List at, its length; a price typed (priceSet), a length chosen (lengthSet) and a
-- starting bid typed (bid, nil: none) keep until another row. The price and the length follow the row until its check is
-- answered, then they stay (FRV-933)
local function FillForm(row)
    local form = S.form
    local length = FM.GetSettings().tableSellLength
    if not (form and form.id == row.id) then
        -- all units by default, at the AH as many as the first stack's post can take
        form = { id = row.id, key = row.key, units = math_min(row.units, MaxUnits(row.id, Location(row.id))), duration = row.duration }
        S.form = form
    elseif form.length ~= length then
        form.duration, form.lengthSet, S.armed = row.duration, nil, nil -- "Selling tab length" changed since (FRV-599): the new one
        if S.shown then S.shown.duration = row.duration end -- your own change: Post does not wait for a look at it
    elseif not form.lengthSet and not form.fixed and form.duration ~= row.duration then
        form.duration, S.armed = row.duration, nil -- the row's moved, with its price (FRV-828)
    end
    form.length = length
    -- a post waiting for its Confirm or the AH's answer: the bar shows exactly that post (review round 2 of PR 100: a
    -- new price or a change of the bags must not move it)
    local pending = S.confirm or S.post
    if pending and pending.id == row.id then
        form.units, form.price, form.duration, form.bid = pending.units, pending.price, pending.duration, pending.bid
        return form
    end
    -- a variant whose name is not loaded: the price belongs to the stack it was typed for; another one first (bags sorted,
    -- the stack posted) starts the form again (review round 6 of PR 100)
    local first = row.variants and row.slots[1] or nil
    if first and not (form.link and SameVariant(first.link, form.link)) then
        form.link, form.price, form.priceSet, form.bid, form.fixed = first.link, nil, nil, nil, nil
        form.units = math_min(row.units, MaxUnits(row.id, Location(row.id)))
        S.armed = nil
    end
    form.units = math_min(form.units or row.units, row.units)
    if not form.fixed then
        if not form.priceSet then form.price = row.listAt end
        form.estimate = row.estimate and EstimateWhy(row) or nil -- (of this price, whatever the row's becomes)
        form.at = row.at
        form.fixed = OpenCheck() == nil
    end
    return form
end

-- How old the bar's price is, of a check or of the latest snapshot; nil without either
local function PriceAge(form)
    local last = FM.HouseR().last
    local at = form.at or last and last.t
    if not IsNumber(at) then return nil end
    local age = math_max(0, FM.Now() - at)
    return age < 60 and string_format("%ds", math_floor(age)) or FM.FormatAge(age)
end

local function Note(text, color)
    S.note = text and { text = text, color = color or WHITE, at = GetTime() } or nil
end

-- A Confirm whose stack is no longer where it was is dropped; the bar says so and Post starts over
local function ConfirmStillHolds()
    local c = S.confirm
    if not c or Holds(c.args[1], c.key, c.units, c.link, c.bag, c.slot) then return true end
    S.confirm = nil
    Note("Your bags changed while Confirm waited: nothing was posted, post it again.", ORANGE)
    return false
end

-- What the button does now and why: kind = "post", "confirm", "armed" (the second click of a low price), "off"; text = its
-- label; why = the line under it, nil: how old the price is; color = that line's, grey without one
local function PostState()
    Holdings() -- (the selected row's id follows a new reading of the bags)
    local id = S.selected
    local row = RowOf(id)
    if not row then return "off", "Post", "Select a row to post it." end
    local key = row.key
    if S.post then return "off", "Posting...", "Posting " .. (row.name or Name(key)) .. "..." end
    if not FM.ahOpen then return "off", "Post", "Open the Auction House to post." end
    local fighting = InCombatLockdown and InCombatLockdown()
    if not fighting and S.confirm and S.confirm.id == id then return "confirm", "Confirm", "The AH asks to confirm this post: click Confirm." end
    local form = FillForm(row)
    local check = OpenCheck()
    -- a late answer changed the price or the length the button offered: a click meant for the old one posts nothing
    local shown = S.shown
    local moved = shown and shown.id == id and (shown.price ~= form.price and not form.priceSet and "price"
        or shown.duration ~= form.duration and not form.lengthSet and "length")
    if moved then
        S.shown, S.movedAt, S.moved = nil, GetTime(), moved
        if C_Timer and C_Timer.After then C_Timer.After(MOVED_WAIT, function() FM.SellUpdateBar() end) end
    end
    -- the one check of this row's price
    if check and not check.over then
        return "off", "Post", not check.page and FM.SearchRequestText and FM.SearchRequestText(key, "sell", check.bonus)
            or "Checking the price at the AH..."
    end
    if fighting then return "off", "Post", "Not in combat: posting waits for its end." end
    local ah = C_AuctionHouse
    if ah and ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then
        return "off", "Post", "The AH is busy (its throttle): a moment."
    end
    if S.movedAt and GetTime() - S.movedAt < MOVED_WAIT then return "off", "Post", "The " .. S.moved .. " just changed: look at it." end
    local units, price, duration = form.units or 0, form.price or 0, form.duration
    local loc = Location(id)
    local kind = Kind(key, loc)
    if not kind then return "off", "Post", "The item's data is not loaded yet: a moment." end
    local max = MaxUnits(id, loc)
    if units < 1 or units > max then return "off", "Post", string_format("Units: 1 to %s.", FM.FormatCount(max)) end
    if price < 1 then
        return "off", "Post", check and "The AH did not answer: type a price." or "Type a price."
    end
    if kind == "i" and price < SINGLE_FLOOR then
        return "off", "Post", "An item that does not stack needs at least 1s: the AH drops a cheaper post."
    end
    local bid = TakesBid(kind) and form.bid or nil
    if bid and bid < 1 then return "off", "Post", "Bid: at least 1c, or empty." end
    if bid and bid >= price then return "off", "Post", "Bid: less than the price." end
    local vendor = VendorPays(key)
    if vendor and price * (1 - CUT) < vendor then
        return "off", "Post", "A vendor pays more: " .. FM.FormatMoney(vendor) .. " per unit after the 5% cut."
    end
    local deposit = Deposit(key, units, duration, kind, loc)
    local gold = Gold()
    if deposit and gold and deposit > gold then return "off", "Post", "Not enough gold for the deposit (" .. FM.FormatMoney(deposit) .. ")." end
    local cheapest = row.cheapest
    local armed = S.armed
    armed = armed and armed.id == id and armed.price == price and armed.units == units and armed.duration == duration and armed.bid == bid
        and GetTime() - armed.at < ARM_WAIT
    if IsNumber(cheapest) and price < LOW_SHARE * cheapest then
        if armed then
            return "post", "Post at " .. FM.FormatMoney(price) .. "?", "Under half the cheapest listing (" .. FM.FormatMoney(cheapest) .. "): click again to post."
        end
        return "armed", "Post", "Under half the cheapest listing (" .. FM.FormatMoney(cheapest) .. "): Post asks once more."
    end
    if form.estimate and not form.priceSet then
        -- a guess is not posted by one click (review round 1 of PR 279); a price you typed is yours
        if armed then return "post", "Post at " .. FM.FormatMoney(price) .. "?", "An estimate from the other variants: click again to post." end
        return "armed", "Post", form.estimate .. ": an estimate, Post asks once more."
    end
    if check then
        local old = PriceAge(form)
        return "post", "Post", "The AH did not answer" .. (old and ": this price is " .. old .. " old." or "."), ORANGE
    end
    return "post", "Post", nil
end
FM.SellPostState = PostState -- for the tests

-- What the bar's Deposit, You get and Profit show for a form (FRV-731): the values of the units, price and length in it, by
-- the columns' own rules, so the defaults give the row's numbers
local function BarNumbers(form, kind, loc)
    local units, price = form.units or 0, form.price
    if units < 1 then return nil, nil, nil end
    local get = IsNumber(price) and price > 0 and math_floor(price * units * (1 - CUT)) or nil
    local profit = ProfitOf(form.key, units, get)
    return Deposit(form.key, units, form.duration, kind, loc), get, profit
end
FM.SellBarNumbers = BarNumbers -- for the tests

---------------------------------------------------------------- the listings panel (FRV-734)

-- The lines a click sets the bar's price from: 1c under another's, yours at its own price (line.state, FM.BuyListingLines)
local SETS_PRICE = { buy = true, level = true, old = true, own = true }

-- What a click on a line makes the price: 1c under it, never under what one unit may ask; nil for a line that takes none
local function PriceUnder(row, line)
    if not SETS_PRICE[line.state] then return nil end
    if line.state == "own" then return line.unit end
    return math_max((Kind(row.key, Location(row.id)) or row.kind) == "i" and SINGLE_FLOOR or 1, line.unit - 1)
end

-- The listings of a row, cheapest first (FM.BuyListingLines; your cheapest marked best), with what the panel says of them:
-- second value { at = the search's time (nil: the snapshot's), p = what they were read from, seen = a variant's snapshot
-- prices }
function FM.SellListings(row)
    local from = { at = row.at, p = row.p }
    local bonus
    if row.variants then
        -- the listings of that variant alone, as its price is made of them (FM.VariantPrice)
        bonus = row.bonus or "?"
        from.p = row.at and FM.LiveAnswer(row.key, row.bonus, AskedSince(row.key)) or nil
        if not row.at then
            from.seen = {}
            for _, unit in ipairs(FM.BuySnapshotPrices(row)) do
                -- (one under the part a search sent is gone, FM.VariantPrice)
                if row.cheapest and unit >= row.cheapest then from.seen[#from.seen + 1] = unit end
            end
        end
    end
    if row.at then from.p = FM.PurchaseView(row.key, from.p) end
    local lines = FM.BuyListingLines(from.p, nil, bonus, row.at ~= nil, from.seen)
    for _, line in ipairs(lines) do
        if line.state == "own" then
            line.best = true
            break
        end
    end
    return lines, from
end

-- Where a price stands among those lines: the line under the list, "" while nothing is known or no price is set
function FM.SellStanding(row, lines, from, price)
    if not (IsNumber(price) and price > 0) or not (from.p or from.seen) then return "" end
    if not from.at and not lines[1] then return "" end -- (the panel: not seen on the AH yet)
    local cheaper, same, counted, mine = 0, 0, true, false
    for _, line in ipairs(lines) do
        if line.state == "own" then
            mine = mine or line.unit < price
        elseif not line.ghost and line.state ~= "others" and line.unit <= price then
            if line.qty < 1 then counted = false end -- (a variant's snapshot prices come without a count)
            local n = math_max(1, line.qty)
            if line.unit < price then cheaper = cheaper + n else same = same + n end
        end
    end
    -- the first batch of a long list tells what is listed up to its last price only
    local upTo = from.at and from.p and from.p.partial and (from.p.upTo or 0) or nil
    local open = upTo ~= nil and price > upTo
    local what = row.kind == "i" and "auction" or "unit"
    local function Units(n) return FM.FormatCount(n) .. " " .. what .. (n == 1 and "" or "s") .. " of others" end
    if cheaper > 0 then
        if not counted then return "Others list cheaper than your price" end
        return (open and "At least " or "") .. Units(cheaper) .. (cheaper == 1 and " is" or " are") .. " cheaper than your price"
    end
    if open then return "The AH sent only the cheapest part of its list" end
    if same > 0 then return counted and ("None cheaper, " .. Units(same) .. " at your price") or "None cheaper, others at your price" end
    if row.variants and IsNumber(row.p.unread) and row.p.unread > 0 then return "The cheapest of those whose variant is known" end
    if mine then return "Only your own auctions are cheaper" end
    return "Yours would be the cheapest"
end

local function UpdatePanel(row, form)
    local panel = S.panel
    if not (panel and panel:IsShown()) then return end
    if not row then
        panel.foot:SetText("")
        FM.ListingsShow(panel, { heads = { "Price", "Units", "Total units" }, lines = {}, sig = "none",
            empty = "Select a row: its listings show here, cheapest first. A click on one sets your price." })
        return
    end
    local lines, from = FM.SellListings(row)
    local item, listed, yours = false, 0, 0
    for _, line in ipairs(lines) do
        if type(line.link) == "string" then item = true end
        if line.state == "own" then yours = yours + line.qty end
        if not line.ghost and line.state ~= "others" then listed = listed + line.qty end
    end
    local info, empty
    if from.at then
        info = "Checked " .. FM.FormatAge(FM.Now() - from.at) .. " ago  ·  " .. FM.FormatCount(listed)
            .. (from.p and from.p.partial and "+" or "") .. " listed" .. (yours > 0 and (", " .. FM.FormatCount(yours) .. " yours") or "")
        empty = row.p.short and "The AH sent only the cheapest part of a long list, without this variant." or "None listed."
    else
        local last = FM.HouseR().last
        info = lines[1] and last and last.t and ("Snapshot of " .. FM.FormatAge(FM.Now() - last.t) .. " ago  ·  not checked live")
            or "Not seen on the AH yet"
        empty = "No listings seen yet."
    end
    if lines[1] then empty = nil end
    FM.ListingsShow(panel, { key = row.key, name = QualityName(row.key, row.name), info = info, lines = lines, empty = empty,
        heads = item and { "Auction", "Buyout", "Time left" } or { "Price", "Units", "Total units" },
        sig = table.concat({ row.id, tostring(from.at), tostring(from.p), #lines, table.concat(from.seen or {}, ",") }, ":") })
    local standing = FM.SellStanding(row, lines, from, form.price)
    panel.foot:SetText(standing == "Yours would be the cheapest" and (GREEN .. standing .. "|r") or (GREY .. standing .. "|r"))
end

local function UpdateBar()
    local bar = S.bar
    if not (bar and bar:IsVisible()) then return end
    Holdings() -- (the selected row's id follows a new reading of the bags)
    local id = S.selected
    local row = RowOf(id)
    local form = row and FillForm(row) or nil
    bar.title:SetText(row and QualityName(row.key, row.name) or (GREY .. "No row selected|r"))
    local deposit, get, profit
    local takesBid = false
    if form then
        -- (a box with the cursor keeps what you type only while the form holds it: another row or a stack that shrank shows
        -- the units Post would take)
        if not (bar.units:HasFocus() and (tonumber(bar.units:GetText()) or 0) == form.units) then
            bar.units:SetText(tostring(form.units or ""))
        end
        local money = FM.MoneyInput
        -- (a box with the cursor keeps what you type; the default price shows there too, it is what Post would ask)
        if money and not (form.priceSet and money.Focused(bar.price)) and money.Read(bar.price) ~= (form.price or 0) then
            money.Write(bar.price, form.price or 0)
        end
        local loc = Location(id)
        local itemKind = Kind(row.key, loc) or row.kind
        deposit, get, profit = BarNumbers(form, itemKind, loc)
        takesBid = TakesBid(itemKind) and money ~= nil
        -- (what you type is the form's at once; an empty box is no bid, a typed 0 one that is refused)
        if takesBid and (money.Read(bar.bid) ~= (form.bid or 0) or not form.bid and not money.Empty(bar.bid)) then
            money.Write(bar.bid, form.bid or 0)
        end
    else
        bar.units:SetText("")
    end
    bar.deposit:SetText(Money(deposit))
    bar.get:SetText(Money(get))
    bar.profit:SetText(Money(profit, profit and (profit < 0 and RED or GREEN) or nil))
    -- locked while a post is on its way or waits for its Confirm: Confirm posts exactly what was shown (review round 1).
    -- A locked box has no cursor and is grey: it looks locked (FRV-963)
    local open = form ~= nil and not S.post and not S.confirm
    if not open then
        bar.units:ClearFocus()
        for _, money in ipairs({ bar.price, bar.bid }) do
            for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(money) or {}) do box:ClearFocus() end
        end
    end
    for _, w in ipairs({ bar.units, bar.max, bar.length }) do w:SetEnabled(open) end
    bar.units:SetAlpha(open and 1 or 0.45)
    if FM.MoneyInput then FM.MoneyInput.Enabled(bar.price, open) end
    bar.bidLabel:SetShown(takesBid)
    bar.bid:SetShown(takesBid)
    if takesBid then FM.MoneyInput.Enabled(bar.bid, open) end
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", takesBid and BID_LINE_X or 4, -33) -- (right of the Bid box)
    if bar.length.GenerateMenu then bar.length:GenerateMenu() end
    local kind, label, why, color = PostState()
    S.shown = form and (kind == "post" or kind == "armed") and { id = id, price = form.price, duration = form.duration } or nil
    UpdatePanel(row, form)
    bar.post:SetText(label)
    bar.post:SetEnabled(kind ~= "off")
    -- a message of the last post or check stays 8 seconds, else why the button is as it is; with the boxes locked by a post
    -- that one, never what became of the post before it
    local note = S.note
    if note and GetTime() - note.at < 8 and not S.post and not S.confirm then
        bar.line:SetText(note.color .. note.text .. "|r")
    else
        S.note = nil
        local old = form and not why and PriceAge(form)
        why = why or old and (form.at and "Price checked " or "Price of the last scan, ") .. old .. " ago."
        bar.line:SetText((color or GREY) .. (why or "") .. "|r")
    end
end
FM.SellUpdateBar = UpdateBar

-- Asks the AH for the listings of a row's item now (through the queue the sniper shares); anew: a new search, also when the
-- price is fresh (Refresh)
local function Check(id, anew)
    local h = Held(id)
    if not (h and FM.ahOpen and FM.SearchRequest) then return end
    local key, loc = h.key, Location(id)
    -- (the first batch the row is priced from stays until the new answer comes)
    local since, part = AskedSince(key), FM.livePartial and FM.livePartial[key]
    local keep = anew and since and part and part.t >= since and FreshAge(id) ~= nil
    -- the AH's own key of the bag item, which its search asks for (FRV-744); a variant's is the only one the AH answers
    -- (FRV-759)
    local bonus = h.variants and h.bonus or nil
    S.asked, S.await = { key = key, t = keep and part.t or FM.Now() }, nil
    StartCheck(id, key, bonus)
    local kind, told = FM.SearchKind(key, loc)
    local ah = C_AuctionHouse
    if loc and ah and ah.GetItemKeyFromItem and FM.LearnItemKey then
        local ok, itemKey = pcall(ah.GetItemKeyFromItem, loc)
        if ok then FM.LearnItemKey(itemKey, h.bonus) end
    end
    FM.SearchRequest(key, kind, "sell", true, told, anew and not FM.SearchRequestState(key, "sell", bonus), bonus) -- the row looked at goes first (FRV-97)
end

-- Another row is the bar's: its form, and what waited for the old one, start again
local function Choose(id)
    if S.selected == id then return end
    S.selected = id
    S.form, S.armed, S.confirm, S.await, S.shown, S.movedAt, S.check = nil, nil, nil, nil, nil, nil, nil
    Note(nil)
end

-- A row was clicked (its id): it is the post bar's row; at the AH its price is checked (a search) unless it is fresh. With
-- Refresh and the next row after a post the only ways a check of the tab starts (FRV-729)
function FM.SellSelect(id)
    if S.post then return end
    Choose(id)
    if not FreshAge(id) then Check(id) end
    if FM.RefreshTable then FM.RefreshTable(Page()) else UpdateBar() end
end

-- Whether the list has the row of an id now
local function Listed(id)
    for _, row in ipairs(FM.TableRowsOf("sell", nil, Page()) or {}) do
        if row.id == id then return true end
    end
    return false
end

-- An item of your bags was given to the AH's Sell page (FRV-733): its row is the bar's, as after a click on it, whether the
-- tab shows or not; nothing opens or switches. Blizzard's page searches the item itself, so its answer prices the row; when
-- none came in PAGE_WAIT seconds the tab checks it, as long as it shows. An item without a row in the table (it can't be
-- sold, or is filtered out) selects nothing. back: one of our tabs showed until that click (FRV-808), so Selling comes back in
-- place of Blizzard's page, with the item's row also when its search hid it
function FM.SellSelectLink(link, back)
    local key = FM.KeyFromLink(link)
    if not key or not (FM.MarketEnabled() and FM.TableRowsOf) then return false end
    if S.post then -- a post waits for its answer: its row stays the selected one, in front of you
        if back then FM.AHTabSelect("sell") end
        return false
    end
    local id = IdOf(key, link)
    if not Listed(id) then
        -- the search typed on Selling hides it: the item asked for wins over it
        local page = back and Page()
        if not (page and page.search.sell) then return false end
        local typed = page.search.sell
        page.search.sell = nil
        if not Listed(id) then
            page.search.sell = typed
            return false
        end
    end
    Choose(id)
    if not FreshAge(id) then
        local await = { id = id }
        S.asked, S.await = { key = key, t = FM.Now(), page = true }, await
        local h = Held(id)
        StartCheck(id, key, h and h.variants and h.bonus or nil, true)
        C_Timer.After(PAGE_WAIT, function()
            if S.await ~= await then return end
            S.await = nil
            if not FreshAge(id) then
                -- (away from the page: the check waits until it shows, FM.SellShowBar)
                if Shows() then Check(id) elseif S.check then S.check.late = true end
            end
            UpdateBar()
        end)
    end
    if back then FM.AHTabSelect("sell") end
    if Shows() then
        FM.RefreshTable(Page())
        FM.TableShowRow(id, Page())
    end
    return true
end

-- A click on a line of the listings panel: the bar's price, as if typed. Not while a post is on its way or waits for its
-- Confirm
function FM.SellLineClick(line)
    local form, row = S.form, RowOf(S.selected)
    if not (line and form and row and form.id == row.id) or S.post or S.confirm then return false end
    local price = PriceUnder(row, line)
    if not price then return false end
    form.price, form.priceSet, S.armed = price, true, nil
    -- a box being typed into would keep its old number
    for _, box in ipairs(FM.MoneyInput and S.bar and FM.MoneyInput.Boxes(S.bar.price) or {}) do box:ClearFocus() end
    UpdateBar()
    return true
end

-- What a click on a line of the panel does, or why it does nothing; short: without what a click does (Shift is not held)
function FM.SellLineTip(line, short)
    local row = RowOf(S.selected)
    if line.ghost then return "The AH lists it but did not find it at your clicks on Buying: no price goes by it." end
    local price = row and PriceUnder(row, line)
    if not price then return "Other \"of the ...\" variants of this item: not what this row sells." end
    if short then return nil end
    if line.state == "own" then return FM.GuideHint("sell.listing", "list at your own price") end
    return FM.GuideHint("sell.listing", price == line.unit and "list at this price" or nil)
end

function FM.SellIsSelected(row)
    return row ~= nil and row.id ~= nil and row.id == S.selected
end

-- The ids of the rows after and before one in the list as shown (its search and sort), read when its post is sent:
-- the posted units may have left the bags by the time the AH answers (review round 1 of PR 100)
local function Neighbours(id)
    local list = FM.TableRowsOf and FM.TableRowsOf("sell", nil, Page()) or {}
    for i, row in ipairs(list) do
        if row.id == id then return list[i + 1] and list[i + 1].id, list[i - 1] and list[i - 1].id end
    end
    return nil, nil
end

-- After a post: the row after the posted one, else the one before, else the posted item when some is left, else the
-- first row; it is searched at once
local function SelectNext(p)
    local held = Holdings()
    local nextID
    for _, id in ipairs({ p.after or false, p.before or false, p.id }) do
        if id and held[id] then
            nextID = id
            break
        end
    end
    if not nextID then
        local list = FM.TableRowsOf and FM.TableRowsOf("sell", nil, Page()) or {}
        nextID = list[1] and list[1].id or nil
    end
    S.selected, S.form, S.armed, S.await, S.shown, S.movedAt, S.check = nextID, nil, nil, nil, nil, nil, nil
    if S.selected and not FreshAge(S.selected) then Check(S.selected) end
end

-- The post ended: done (created) or failed (why)
local function PostEnded(ok, why)
    local p = S.post
    S.post, S.confirm = nil, nil
    if not p then return end
    -- List at never goes under what was just posted, also before the AH tells of it (FRV-755); a post of several items may
    -- have failed after its first ones
    if ok or (p.created or 0) > 0 then FM.OwnPosted(p.key, p.bonus, p.price) end
    if ok then
        Note(string_format("Posted %s %s at %s%s for %s.", FM.FormatCount(p.units), p.name, FM.FormatMoney(p.price),
            p.bid and (", bids from " .. FM.FormatMoney(p.bid)) or "", Hours(p.duration)), GREEN)
        S.holdings = nil
        SelectNext(p)
    else
        Note("Failed to post " .. p.name .. ": " .. tostring(why), RED)
    end
    if FM.RefreshTable then FM.RefreshTable() end
    UpdateBar()
end

-- Blizzard's popup for a post warning: its Accept would confirm only Blizzard's own pending post, so ours never shows it
local function HideBlizzardWarning()
    if StaticPopup_Hide then pcall(StaticPopup_Hide, "AUCTION_HOUSE_POST_WARNING") end
    local ahFrame = _G.AuctionHouseFrame
    if type(ahFrame) == "table" and type(ahFrame.SetDialogOverlayShown) == "function" then
        pcall(ahFrame.SetDialogOverlayShown, ahFrame, false)
    end
end

-- The button's click (a hardware event: PostCommodity / PostItem and their confirms are HasRestrictions)
local function PostClicked()
    local kind = PostState()
    local id = S.selected
    local held = Held(id)
    if kind == "armed" then
        local form = S.form
        S.armed = { id = id, price = form.price, units = form.units, duration = form.duration,
            bid = TakesBid(Kind(form.key, Location(id))) and form.bid or nil, at = GetTime() }
        UpdateBar()
        return
    end
    local ah = C_AuctionHouse
    if kind == "confirm" then
        -- the stack the post was made for, still in its slot with its units (the bags may have changed)
        if not ConfirmStillHolds() then
            UpdateBar()
            return
        end
        local c = S.confirm
        local fn = c.kind == "c" and ah.ConfirmPostCommodity or ah.ConfirmPostItem
        S.posting = true
        local ok, err = pcall(fn, unpack(c.args, 1, c.n))
        S.posting = nil
        if not ok then
            S.confirm = nil
            Note("Failed to confirm the post: " .. tostring(err), RED)
            UpdateBar()
            return
        end
        S.post = c
        S.post.at = GetTime()
        S.confirm = nil
        HideBlizzardWarning()
        UpdateBar()
        return
    end
    if kind ~= "post" then return end
    local form = S.form
    local key, loc = held.key, Location(id)
    local name = held.name or Name(key)
    if not loc then
        Note("Failed to post " .. name .. ": it is no longer in your bags.", RED)
        UpdateBar()
        return
    end
    local okValid, valid = pcall(ah.IsSellItemValid, loc, false)
    if not (okValid and valid) then
        Note("Failed to post " .. name .. ": the AH does not take it.", RED)
        UpdateBar()
        return
    end
    -- the slot read before the bags last changed may hold another item now (review round 4)
    local stack = held.slots[1]
    local variantLink = held.variants and form.link or nil
    if not (stack and Holds(loc, key, nil, variantLink, stack.bag, stack.slot)) then
        S.holdings = nil
        Note("Your bags changed: click Post again.", ORANGE)
        UpdateBar()
        return
    end
    local itemKind = Kind(key, loc)
    local units = math_min(form.units, MaxUnits(id, loc))
    local bid = TakesBid(itemKind) and form.bid or nil
    local args, n, fn
    if itemKind == "c" then
        args, n, fn = { loc, form.duration, units, form.price }, 4, ah.PostCommodity
    else
        args, n, fn = { loc, form.duration, units, bid, form.price }, 5, ah.PostItem
    end
    S.armed = nil
    S.posting = true -- the warning event may come during the call itself
    local ok, needs = pcall(fn, unpack(args, 1, n))
    S.posting = nil
    if not ok then
        Note("Failed to post " .. name .. ": " .. tostring(needs), RED)
        UpdateBar()
        return
    end
    local after, before = Neighbours(id)
    local post = { id = id, key = key, bonus = held.variants and held.bonus or nil, name = name, after = after, before = before, link = variantLink, bag = stack.bag, slot = stack.slot,
        kind = itemKind, args = args, n = n, units = units, price = form.price, duration = form.duration, bid = bid,
        at = GetTime(), created = 0, total = itemKind == "i" and units or 1 }
    if needs then
        S.confirm = post -- the next click confirms it; Blizzard's popup for it is hidden when it comes
        HideBlizzardWarning()
    else
        S.post = post
    end
    UpdateBar()
end
FM.SellPostClicked = PostClicked -- for the tests

-- The Post button, nil before the page is made (the action key presses it, ui/ah/ActionKey.lua)
function FM.SellPostButton()
    return S.bar and S.bar.post
end

-- The game blocked the call of the post on its way: no answer comes, Post works again at once
function FM.SellPostBlocked()
    if S.post then PostEnded(false, "the game blocked the call.") end
end

---------------------------------------------------------------- the bar's frames

local function Text(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- The bar under the list (geo: x, y of its top left in the table frame, w): line 1 the item, Units with its box and Max,
-- Price, Length and the button, line 2 what the button does or the last post's message, right of it Deposit, You get and
-- Profit of what line 1 holds (FRV-731). Its parts fill the 762 px of Selling's page (FRV-808). With the starting bid on
-- (FRV-810) line 2 of an item sold per auction starts with the Bid box, the message right of it
function FM.SellCreateBar(f, geo)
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
    bar.title:SetWidth(166)

    local unitsLabel = Text(bar, "GameFontNormalSmall")
    unitsLabel:SetText("Units")
    unitsLabel:SetPoint("LEFT", bar, "TOPLEFT", 176, -12)
    local units = FM.NumberBox(bar, 5)
    units:SetSize(58, 20) -- (5 digits)
    units:SetJustifyH("RIGHT")
    units:SetTextInsets(0, 4, 0, 0)
    FM.AHInput(units)
    units:SetPoint("LEFT", unitsLabel, "RIGHT", 8, 0)
    units:HookScript("OnTextChanged", function(self, userInput)
        if not (userInput and S.form) then return end
        S.form.units = tonumber(self:GetText()) or 0
        S.armed = nil
        UpdateBar()
    end)
    bar.units = units
    -- all units again: as many as the bags hold and one post takes
    local max = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    max:SetSize(44, 20)
    max:SetPoint("LEFT", units, "RIGHT", 4, 0)
    max:SetText("Max")
    max:SetScript("OnClick", function()
        local form = S.form
        if not form or S.post or S.confirm then return end
        form.units = MaxUnits(form.id, Location(form.id))
        S.armed = nil
        units:ClearFocus()
        UpdateBar()
    end)
    max:SetMotionScriptsWhileDisabled(true)
    bar.max = max

    local priceLabel = Text(bar, "GameFontNormalSmall")
    priceLabel:SetText("Price")
    priceLabel:SetPoint("LEFT", bar, "TOPLEFT", 326, -12)
    local price = CreateFrame("Frame", PRICE_NAME, bar, "MoneyInputFrameTemplate")
    price:SetPoint("LEFT", priceLabel, "RIGHT", 10, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(price, function()
            if not S.form or not FM.MoneyInput then return end
            -- also called for what UpdateBar writes into the boxes, after the write: that is no typed price
            local value = FM.MoneyInput.Read(price)
            if value == (S.form.price or 0) then return end
            S.form.price = value
            S.form.priceSet = true
            S.armed = nil
            UpdateBar()
        end)
    end
    bar.price = price

    local bidLabel = Text(bar, "GameFontNormalSmall")
    bidLabel:SetText("Bid")
    bidLabel:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.bidLabel = bidLabel
    local bid = CreateFrame("Frame", BID_NAME, bar, "MoneyInputFrameTemplate")
    bid:SetPoint("LEFT", bidLabel, "RIGHT", 10, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(bid, function()
            if not S.form or not FM.MoneyInput or not bid:IsShown() then return end
            -- (also called for what UpdateBar writes: the form holds that already)
            local value = nil
            if not FM.MoneyInput.Empty(bid) then value = FM.MoneyInput.Read(bid) end
            if value == S.form.bid then return end
            S.form.bid, S.armed = value, nil
            UpdateBar()
        end)
    end
    bidLabel:Hide()
    bid:Hide()
    bar.bid = bid

    local length = CreateFrame("DropdownButton", nil, bar, "WowStyle1DropdownTemplate")
    length:SetWidth(96)
    length:SetPoint("LEFT", bar, "TOPLEFT", 550, -12)
    if length.SetupMenu then
        length:SetupMenu(function(_, root)
            local function IsSelected(d) return S.form ~= nil and S.form.duration == d end
            local function SetSelected(d)
                if not S.form then return end
                S.form.duration, S.form.lengthSet = d, true
                S.armed = nil
                UpdateBar()
            end
            for _, d in ipairs(LENGTHS) do root:CreateRadio(HOURS[d] .. " hours", IsSelected, SetSelected, d) end
        end)
        length:SetSelectionText(function() return S.form and (HOURS[S.form.duration] .. " hours") or "Length" end)
    end
    bar.length = length

    -- a label and its value in a frame of their own (for the tooltip), at x, w wide
    local function Value(x, w, label)
        local cell = CreateFrame("Frame", nil, bar)
        cell:SetPoint("LEFT", bar, "TOPLEFT", x, -33)
        cell:SetSize(w, 18)
        cell:EnableMouse(true)
        local name = Text(cell, "GameFontNormalSmall")
        name:SetText(label)
        name:SetPoint("LEFT", cell, "LEFT", 0, 0)
        local value = Text(cell, "GameFontHighlight")
        value:SetPoint("LEFT", name, "RIGHT", 6, 0)
        value:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
        return value, cell
    end
    local depositCell, getCell, profitCell
    bar.deposit, depositCell = Value(352, 128, "Deposit")
    bar.get, getCell = Value(486, 134, "You get")
    bar.profit, profitCell = Value(626, 134, "Profit")

    local post = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    post:SetSize(108, 22)
    post:SetPoint("RIGHT", bar, "TOPRIGHT", -2, -12)
    post:SetScript("OnClick", PostClicked) -- guide: sell.post
    post:SetMotionScriptsWhileDisabled(true)
    bar.post = post

    bar.line = Text(bar)
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.line:SetPoint("RIGHT", depositCell, "LEFT", -8, 0)
    FM.FitTip(bar.title)
    FM.FitTip(bar.line)

    -- tooltips: all with Shift (FRV-186, the buttons since FRV-937)
    local function Tip(widget, title, text, kind, hint)
        FM.TableTipHook(widget, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(type(text) == "function" and text() or text, 1, 1, 1, true)
            if hint then FM.HintLine(GameTooltip, hint(), 0.6, 0.6, 0.6) end
            GameTooltip:Show()
        end, kind)
    end
    Tip(units, "Units", "How many units to post: all you hold in your bags by default.", "shift")
    Tip(max, "Max", function()
        local form = S.form
        if not form then return "All units in your bags." end
        local held = Held(form.id)
        local n, all = MaxUnits(form.id, Location(form.id)), held and held.units or 0
        if n < all then return string_format("%s of the %s in your bags: one post takes no more.", FM.FormatCount(n), FM.FormatCount(all)) end
        return "All " .. FM.FormatCount(n) .. " in your bags."
    end, "shift")
    Tip(depositCell, "Deposit", "What listing these units for this length costs, back when they sell.", "shift")
    Tip(getCell, "You get", "These units at this price, after the AH's 5% cut.", "shift")
    Tip(profitCell, "Profit", "You get less the gold these units cost you; \"-\" while that is not known.", "shift")
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(price) or {}) do
        FM.AHInput(box)
        Tip(box, "Price", "The price per unit: List at by default, from the check of the price when you select the row, until you type one.", "shift")
    end
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(bid) or {}) do
        FM.AHInput(box)
        Tip(box, "Bid", "The starting bid per item, under the price: the price stays the buyout. Empty: no bids, a buyout only.", "shift")
    end
    Tip(length, "Length", function()
        local row = S.form and RowOf(S.form.id)
        return "How long the auction runs: the row's Length until you choose one here. A longer one costs a higher deposit."
            .. (row and ("\n" .. Hours(row.duration) .. ": " .. LengthWhy(row)) or "")
    end, "shift")
    Tip(post, "Post", "Posts the selected row at the AH with these units, price and length. Its price is checked once when you select it, the line under the bar says how long ago; Refresh over the listings checks it again. Never in combat. A price under half the cheapest listing, or an estimate you did not change, asks once more; a single item under 1s and a price under what a vendor pays are refused.", "shift",
        function() return FM.AHKeyHint and FM.AHKeyHint() end)
    bar:Hide()
    S.bar = bar
    return bar
end

-- Refresh: the selected row's price is checked again, also a fresh one
function FM.SellCheckAgain()
    if not S.selected then return end
    Check(S.selected, true)
    UpdateBar()
end

-- The listings panel right of the table (geo: x, top, bottom, w in the table frame; ui/Listings.lua)
function FM.SellCreatePanel(f, geo)
    S.panel = FM.ListingsPanel(f, geo, { cols = { 4, 96, 160 }, othersW = 205, takes = SETS_PRICE, foot = 18,
        Click = FM.SellLineClick, Tip = FM.SellLineTip, refreshTip = "Checks the selected item's price at the Auction House again now.",
        Item = function() return FM.AHRowItem(RowOf(S.selected)) end, Refresh = FM.SellCheckAgain })
    return S.panel
end

-- The page was drawn (ui/table/Render.lua): the bar and the panel with it
function FM.SellShowBar()
    if not S.bar then return end
    S.bar:Show()
    if S.panel then S.panel:Show() end
    -- selected while another page showed, and Blizzard's Sell page got no answer for it: checked now, once
    if S.check and S.check.late and S.check.id == S.selected and Shows() then Check(S.selected) end
    UpdateBar()
end

---------------------------------------------------------------- events

-- The answer of a search of an item you hold (scan/Search.lua): its row is priced from it
function FM.SellSearched(key)
    -- (the answer may have told that the item has variants: the rows are made again)
    if not S.post then S.holdings = nil end
    if not Shows() then return end
    for _, h in pairs(Holdings()) do
        if h.key == key then
            if FM.RefreshTable then FM.RefreshTable(Page()) end
            return
        end
    end
end

-- A read of your auctions came in (scan/Ledger.lua): List at follows it
function FM.SellOwnedRead()
    if not S.post and Shows() and FM.RefreshTable then FM.RefreshTable(Page()) end
end

local function Refresh()
    if Shows() and FM.RefreshTable then FM.RefreshTable(Page()) else UpdateBar() end
end

FM.On("BAG_UPDATE_DELAYED", function()
    S.holdings = nil
    ConfirmStillHolds() -- a Confirm whose stack moved or shrank is dropped (review round 4)
    if not S.post then Refresh() end
end)

FM.On("AUCTION_HOUSE_POST_WARNING", function()
    -- the warning of our own post: the button confirms it, Blizzard's popup goes (it shows after this handler: also on
    -- the next frame)
    if not (S.confirm or S.post or S.posting) then return end
    HideBlizzardWarning()
    if C_Timer and C_Timer.After then C_Timer.After(0, HideBlizzardWarning) end
end)

FM.On("AUCTION_HOUSE_AUCTION_CREATED", function()
    local p = S.post
    if not p then return end
    p.at = GetTime() -- the 15 s count time without progress (review round 1: a post of many items takes longer)
    -- once the multisell count came, it alone counts (review round 2: both events for one auction counted it twice)
    if p.multi then return end
    p.created = p.created + 1
    if p.created >= p.total then PostEnded(true) end
end)

FM.On("AUCTION_MULTISELL_UPDATE", function(created, total)
    local p = S.post
    if not (p and IsNumber(created) and IsNumber(total)) then return end
    p.at = GetTime()
    p.multi = true
    p.created, p.total = created, total
    if created >= total then PostEnded(true) end
end)

FM.On("AUCTION_MULTISELL_FAILURE", function()
    local p = S.post
    if p then PostEnded(false, string_format("the AH stopped after %d of %d auctions.", p.created, p.total)) end
end)

FM.On("AUCTION_HOUSE_POST_ERROR", function()
    if S.post or S.confirm then
        if not S.post then S.post = S.confirm end
        PostEnded(false, "the AH refused it.")
    end
end)

FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    if not S.post then return end
    local text
    if AuctionHouseUtil and AuctionHouseUtil.GetErrorText then
        local ok, value = pcall(AuctionHouseUtil.GetErrorText, err)
        if ok and type(value) == "string" and not FM.IsSecret(value) then text = value end
    end
    PostEnded(false, text or "the AH said no.")
end)

-- Each visit starts without a selected row, as Blizzard's Sell page starts empty: its price would be the last visit's, and
-- nothing is searched by itself when the AH opens (FRV-729)
local function Unselect()
    S.selected, S.form, S.confirm, S.armed, S.await, S.shown, S.movedAt, S.check = nil, nil, nil, nil, nil, nil, nil, nil
    UpdateBar()
end

FM.On("AUCTION_HOUSE_CLOSED", function()
    if S.post then PostEnded(false, "the Auction House closed before it answered.") end
    Unselect()
end)

FM.On("AUCTION_HOUSE_SHOW", Unselect)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "PLAYER_MONEY" }) do
    FM.On(event, UpdateBar)
end

-- No answer in POST_WAIT seconds ends a post; the bar follows a check that gets none and the age of its price (once a second
-- while it shows)
local function Tick()
    if S.post and GetTime() - S.post.at > POST_WAIT then PostEnded(false, "no answer from the AH in 15 seconds.") end
    if S.bar and S.bar:IsVisible() then UpdateBar() end
end
FM.SellTick = Tick -- for the tests

local elapsed = 0
local clock = CreateFrame("Frame")
clock:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 1 then return end
    elapsed = 0
    Tick()
end)

---------------------------------------------------------------- the AH's Sell page

-- A bag item right-clicked at the AH (or dropped on its Sell page) goes to AuctionHouseFrame:SetPostItem: its row is
-- selected here too (FRV-733). Blizzard's page came to the front with it; when one of our tabs showed until then, Selling comes
-- back in its place (FRV-808). Blizzard's Sell page keeps the item in its slot (and locked in your bags) until another one is
-- right-clicked or the AH closes: it can be posted from here all the same. Hooked once, after Blizzard's own code; nothing of
-- its frames is changed
local pageHooked = false
local function HookSellPage()
    local ah = _G.AuctionHouseFrame
    if pageHooked or not (type(ah) == "table" and ah.SetPostItem) then return end
    pageHooked = true
    hooksecurefunc(ah, "SetPostItem", function(_, loc) -- guide: sell.bag
        if type(loc) ~= "table" or not FM.MarketEnabled() then return end
        local okValid, valid = pcall(loc.IsValid, loc)
        if not (okValid and valid == true) then return end
        local ok, link = pcall(C_Item.GetItemLink, loc)
        if ok and type(link) == "string" and not FM.IsSecret(link) then
            FM.SellSelectLink(link, FM.AHPageLeft ~= nil and FM.AHPageLeft() ~= nil)
        end
    end)
end
FM.On("PLAYER_LOGIN", HookSellPage)
FM.On("ADDON_LOADED", function(name)
    if name == "Blizzard_AuctionHouseUI" then HookSellPage() end
end)
