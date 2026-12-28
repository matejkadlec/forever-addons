local _, FM = ...

-- "Cancelling", the Auctions tab in the Auction House window (FRV-136; until 1.217 a tab of the marketplace, FRV-808; its page:
-- ui/ah/AuctionsPage.lua): your auctions, one row per auction of the character you play, from
-- the data ForeverFreeMarket keeps already, no second ledger: the last read of your auctions at the AH (R.owned, scan/
-- Ledger.lua), your posts (R.posts), the events those reads logged (R.events osold / ogone / ocancel / opart), the AH's
-- notifications that an auction sold or expired (R.events nsold / nexpired), your last visit to a mailbox (R.mailVisit)
-- and the full views of the AH (the latest snapshot r.last of a deep scan or the Battle.net feed, a full search of the
-- item, FM.live). Like ui/sell/Rows.lua its columns, rows, tooltip and texts are FM fields here (the marketplace's files in
-- ui/table/ have only the branches that call them). Loaded before ui/table/.
-- Three states, each only when it is known (the maintainer's in-game test of FRV-51, 2026-12-04: no "Sold?" or
-- "Expired?"; Blizzard's own Auctions tab is the reference):
--   * Running (its time left): an auction the last read lists as active, or one posted after that read, while its time
--     lasts. Time left counts down from the read's seconds left (a post: its time + its length, 2/8/24h). One whose time
--     ran out with no word of how it ended is not listed: away from the AH and the mailbox only the AH's notification
--     tells (it comes while you are online; the next read at the AH tells the rest)
--   * Sold (the row tinted green): the read lists it sold (its money not sent yet), a later read found it gone before it
--     could run out (osold; a cancel is logged as ocancel), a part of a running stack bought (opart), or the AH's
--     notification said so (nsold, by the auction's ID). Listed while its money is on its way, as Blizzard's list shows
--     it, and after that while its mail came after your last visit to a mailbox: once you opened your mailbox since,
--     its money is in your hands (a row of the read: until the mail time the read gave; from a notification: an hour
--     after it). A sale a read found gone (or a part bought) had its money sent between that read and the one before:
--     listed only while you opened no mailbox since the read before (a visit in between may have taken it)
--   * A notification turns a running row of the read only when it came after that read (to the second, 1.88.2): at the
--     AH the read a moment after a sale lists what is left of the auction running and the sale as a sold row
--   * Expired (red): the AH's notification said so (nexpired). Listed until you open your mailbox after it
--   * An auction a read found gone after it could have run out (ogone), or gone from a list that lacked it (a newer read
--     showed a sale of it), is Sold or Expired only by a notification of it; without one it is not listed. A cancelled
--     auction is not listed
--   * A line a read logged twice (a list that lacked the row came between two that had it, scan/Ledger.lua) counts
--     once, as scan/Worth.lua counts it: a sold row's line by its auction, units, price, nth and a mail time within 2
--     minutes (the first one counts); a gone line only when no newer gone, cancel or opart line of its auction came
--     and the newest read does not list it running (the auction was back in a later read), less the units newer sold
--     lines of the auction show. A post before the read whose auction no read lists running and no line names (the read
--     before it had no row of it) is Sold when it could not have run out by that complete read, else gone as above
--   * A notification is matched by its auction ID; one without an ID by the item's name (a suffix after it): of the
--     auctions of the item that ran when it came, an expiry the one ending then, a sale the cheapest
--   * Undercut / Ahead / Lowest: from the newest full view of the item, the latest snapshot or a search of it newer than
--     that (a full answer, or the first batch of a longer one sorted by price: it holds the cheapest listings). Ahead =
--     the units of others that sell before yours: those listed under your price and, at exactly your price, those the AH
--     sells first (with their auctions where the view tells them); Lowest = others' cheapest unit. Your own auctions never
--     count, and each of several at one price has its own Ahead. Undercut (FRV-1142) = Yes when any unit is known to sell
--     before yours, under your price or at it; No only when the view tells that none does; else "?", with Ahead and Lowest
--   * The order at one price (FRV-1005): the AH sells the newest auction first. Its lists of an item sold per auction
--     come in that order, and so do the auction IDs (a later auction has a higher one; docs/forever-api-notes.md), so in a
--     search's answer the others at your price with a higher ID than yours are ahead, those with a lower one behind. A
--     snapshot (no IDs), a stackable good's answer (one row per price) and a row that holds yours and others' do not tell
--     it: then Ahead counts what is known with a "+" ("0+", never a plain 0) and the tooltip names the units in question. So
--     does a first batch that ends before your auction's place
--   * What a view may say of an auction (FRV-1016): an item search's answer only when it lists the auction, by its ID. A
--     view without IDs (and a first batch that ends before the auction's place) only from the minute after the post on, for
--     posts are stamped with their minute; a stackable good's answer of the post's own minute when it holds as many units of
--     yours at the price as you have running there. Else "?". A view that knows nobody before yours is good for FRESH_NO, then
--     Undercut, Ahead, Lowest and Sells in say "?" and the tooltip what it was; a Yes stays, pale with its age (OLD_VIEW)
--   * An item whose "of the ..." variants share its listings (FM.HasVariants, or gear
--     not checked for them) is judged on the listings of your auction's variant only (its bonus key from the read's
--     link): a search keeps each variant's listings (scan/Search.lua), the snapshot the cheapest of each variant with
--     its count (r.last.gear: more of it may lie above, "1+"); the Battle.net feed's holds yours too, which are taken
--     out (FRV-911, WithoutOwn): under your price only your own cheaper one is told, others of the variant may lie
--     behind it ("?"); listings whose variant the link did not tell under your
--     price leave Undercut unknown ("?"). A Yes of a view older than 5 minutes is drawn grey with its age; the tooltip names its source
--     and age
--   * Total = your running units of the item; Profit = what the auction brings after the AH's 5% cut less what its
--     units cost you: what they left your bags with when you posted them (trade/Pool.lua's out book, FM.PoolPosted),
--     else what the units you hold cost (FM.PaidBasis, as the Sell tab); looted units cost nothing (FRV-395), so a
--     looted-only auction's Profit is all it brings; "-" without a known cost
--   * A row's id comes from its auction (its ID, else its post or event), so a sticky window keeps its row across
--     redraws (ui/table/Tooltips.lua RowId)
--   * Sells in (FRV-51): how long Ahead plus the auction's units take to sell at the rate the item sold lately (the
--     units per 12h behind C/24h, FM.SellDuration), against its time left: in time or not, unknown without a rate,
--     a view or a time left. Cancelling (the ban icons of the Cancel column, Undercut scan, Cancel undercut) is
--     ui/AuctionsCancel.lua; a cancelled auction leaves the read at once (scan/Ledger.lua AUCTION_CANCELED; a sold or
--     expired one, which fires that event too, stays and turns Sold or Expired by the AH's word, FRV-826)

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_abs = math.abs
local math_max = math.max
local math_min = math.min
local math_huge = math.huge
local string_format = string.format
local string_match = string.match
local string_sub = string.sub
local string_gmatch = string.gmatch
local table_concat = table.concat
local table_sort = table.sort

local GREY = "|cFF9D9D9D"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local CUT = 0.05              -- the AH's cut of a sale (FM.TRADE.AH_CUT)
local HOURS = { ["1"] = 2, ["2"] = 8, ["3"] = 24 } -- Blizzard's duration index on Forever (scan/Ledger.lua)
local LONGEST = 86400         -- a read row without its seconds left runs at most this long (scan/Ledger.lua EndsAt)
local KEEP = 3 * 86400        -- a sold or expired auction is listed at most this long after its money or items came
local SAME_MINUTE = 60        -- post, read and event stamps have minute precision
local EXPIRY_SLACK = 25 * 60  -- an expiry comes this close to the auction's end (trade/Listings.lua)
local MAIL_DELAY = 3600       -- a sale's mail goes out at most an hour after the sale (docs/forever-api-notes.md)
local SAME_MAIL = 2 * 60      -- two sold lines whose mail times are this close are one row logged twice (scan/Worth.lua)
local OLD_VIEW = 300          -- an Undercut of a view older than this is drawn grey, and Cancel undercut leaves it alone (FRV-1040)
local FRESH_NO = 300          -- a view that knows nobody before yours tells so for this long: others go on posting (FRV-1016)
local TICK = 30               -- seconds between redraws of Time left while the tab shows

-- the order of the states in Time left's sort, under the running rows when it sorts longest first (the default); the
-- row tint of a sold row (Auctionator's green)
local STATE_ORDER = { sold = 1, exp = 2 }
local STATE_TEXT = { sold = GREEN .. "Sold|r", exp = RED .. "Expired|r" }
local SOLD_TINT = { 0.2, 0.9, 0.35, 0.16 }

local S = { ticking = false, refreshing = false }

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

-- The item's name in its quality color (as ui/sell/Rows.lua); name: an auction's own, with its "of the ..."
local function QualityName(key, name)
    name = name or Name(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if IsNumber(quality) and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. name .. "|r" end
    end
    return WHITE .. name .. "|r"
end

-- An item name as scan/Ledger.lua writes it into a line (no separators)
local function CleanName(name)
    return (tostring(name or ""):gsub("[,;|]", " "))
end

-- "23h 59m", "45m", "<1m"
local function Left(seconds)
    if seconds < 60 then return "<1m" end
    local minutes = math_floor(seconds / 60)
    if minutes < 60 then return minutes .. "m" end
    return string_format("%dh %dm", math_floor(minutes / 60), minutes % 60)
end

---------------------------------------------------------------- the views

-- A variant's levels of the feed's snapshot ({ cheapest, 1, 1, auctions } per context of the variant) without your own
-- auctions, which it counts too (own: FM.OwnInFeed; FRV-911). Its cheapest yours and no other auction left: the level goes.
-- Others left: their price is not told, only that it is not under yours (level.mine). A cheapest at the price of one of
-- your auctions that ended since (ended: its second value) can be that one, of this variant or not: level.mine = "ended"
local function WithoutOwn(levels, own, ended)
    local prices = {}
    for price in pairs(own) do prices[#prices + 1] = price end
    table_sort(prices)
    local dearer = {}
    for _, price in ipairs(prices) do
        local n = own[price]
        for _, level in ipairs(levels) do
            if level[1] == price and n > 0 then
                local take = math_min(n, level[4])
                level[4], level.mine, n = level[4] - take, true, n - take
            end
        end
        if n > 0 then dearer[#dearer + 1] = { price, n } end
    end
    -- your auctions above a cheapest are in its count alone; a cheapest that is not yours keeps its one auction
    for _, e in ipairs(dearer) do
        for _, level in ipairs(levels) do
            if level[1] < e[1] then
                local take = math_max(0, math_min(e[2], level[4] - (level.mine and 0 or 1)))
                level[4], e[2] = level[4] - take, e[2] - take
            end
        end
    end
    local out = {}
    for _, level in ipairs(levels) do
        if ended[level[1]] then level.mine = level.mine or "ended" end
        if level[4] > 0 then out[#out + 1] = level end
    end
    return out
end

-- Whether a first batch came sorted by something else than price (Blizzard's Buy page can: Buyout falling, Bid), so cheaper
-- listings may be in the batches after it. One of a single price does not tell its order: taken as sorted, as every search
-- of this AddOn is
local function Unsorted(answer)
    local list = answer.partial and answer.upTo == nil and answer.list or nil
    return list ~= nil and list[1] ~= nil and list[1].unit ~= list[#list].unit
end

-- The newest full view of the listings of others that compete with a running row: { t, source ("scan", "feed",
-- "other" for another AddOn's full scan, "search"), levels = { { unit, units, auctions (nil: not told), count (a
-- snapshot's variant: its auctions, of which the level is the cheapest), mine (WithoutOwn) }, ... } cheapest first, partial (a first
-- batch: the cheapest listings only, all of them up to the price upTo where it is told), unread (the listings whose variant
-- is not known, { unit, units } each, cheapest first), variant (judged on the row's variant only), answer (a search's: the
-- live entry, its kind and its listings one by one) }, nil with none. cache keeps the snapshot's parsed fingerprints per key
local function ViewOf(row, r, cache)
    local key, last = row.key, FM.OwnLast(r) -- (the Market Data's prices cannot tell yours from others', FRV-817)
    local snapT = last and IsNumber(last.t) and last.t or nil
    -- the newer of the last full search answer and the first batch of a longer one; of a row's variant also one of it alone
    -- (a first batch not sorted by price is no view: the last full answer, else the snapshot)
    local bonus = row.variants and row.bonus or nil
    local search, searchT = FM.LiveAnswer(key, bonus, 0)
    if search and Unsorted(search) then search, searchT = FM.LiveAnswer(key, bonus) end
    if search and snapT and searchT < snapT then search = nil end
    local source = last and (last.source == "api" and "feed" or (last.source == "rep" and "other" or "scan")) or "scan"
    if row.variants then
        -- an item whose "of the ..." variants share its listings: the listings of the row's variant only
        if row.bonus == nil then return nil end
        if search and search.bonus then
            local levels = {}
            for _, level in ipairs(search.bonus[row.bonus] or {}) do levels[#levels + 1] = { level[1], level[2], level[2] } end
            return { t = searchT, source = "search", levels = levels, partial = search.partial, upTo = search.upTo,
                unread = search.unread or {}, variant = true, answer = search }
        end
        if not (snapT and FM.GearListings) then return nil end
        local hasGear = type(last.gear) == "table" and type(last.gear[key]) == "string"
        local levels, unread = {}, {}
        for _, g in ipairs(FM.HouseListings(key, last) or {}) do
            if IsNumber(g.buyout) then
                -- no variant read for it (or the snapshot read none of the item): not known whose variant it is
                if not hasGear or g.variant == "" then
                    unread[#unread + 1] = { g.buyout, g.n or 1 }
                elseif g.bonus == row.bonus then
                    levels[#levels + 1] = { g.buyout, 1, 1, g.n or 1 }
                end
            end
        end
        table_sort(levels, function(a, b) return a[1] < b[1] end)
        table_sort(unread, function(a, b) return a[1] < b[1] end)
        if source == "feed" and hasGear then levels = WithoutOwn(levels, FM.OwnInFeed(key, row.bonus)) end
        return { t = snapT, source = source, levels = levels, unread = unread, variant = true }
    end
    if search then
        local levels = {}
        for _, level in ipairs(type(search.ladder) == "table" and search.ladder or {}) do
            -- an item sold per auction: one unit per auction (the ladder sums units, not auctions)
            levels[#levels + 1] = { level[1], level[2], search.kind == "i" and level[2] or nil }
        end
        return { t = searchT, source = "search", levels = levels, partial = search.partial, upTo = search.upTo, answer = search }
    end
    if not snapT then return nil end
    local cached = cache[key]
    if cached ~= nil then return cached or nil end
    local byUnit, order = {}, {}
    local fps = type(last.fp) == "table" and last.fp[key]
    for tag, c, b in string_gmatch(type(fps) == "string" and fps or "", "([^:,]*):([^:,]*):([^:,]*):%d*") do
        local count, buyout = FM.Dec(c) or 1, FM.Dec(b) or 0
        if tag ~= "@" and count > 0 then
            local unit = FM.UnitPrice(count, buyout)
            local level = byUnit[unit]
            if not level then
                level = { unit, 0, 0 }
                byUnit[unit] = level
                order[#order + 1] = level
            end
            level[2] = level[2] + count
            level[3] = level[3] + 1
        end
    end
    table_sort(order, function(a, b) return a[1] < b[1] end)
    local view = { t = snapT, source = source, levels = order }
    cache[key] = view
    return view
end

-- The AH's number of a row's auction, nil while it is not known: the auctions of one post carry the first one's until a read
-- lists them
local function OwnID(row)
    if not row.aid or (not row.read and row.post and row.post.kind ~= "c" and row.post.qty > 1) then return nil end
    local id = FM.Dec(row.aid)
    return IsNumber(id) and id or nil
end

-- What a search's answer tells of a running auction: whether it lists it (true; false: not; nil: it cannot tell), and
-- others' units at exactly its price: those the AH sells before it, those behind it, those whose order it does not tell.
-- running: your running units of the item at that price
local function InAnswer(row, view, running)
    local answer, unit = view.answer, row.unit
    if answer.kind ~= "i" then
        -- a stackable good: one row per price, with how many of its units are yours
        local mine, others = 0, 0
        for _, e in ipairs(answer.list or {}) do
            if e.unit == unit then
                if e.own then mine = mine + e.qty else others = others + e.qty end
            end
        end
        return (mine >= running and view.t >= row.posted) or nil, 0, 0, others
    end
    local id = OwnID(row)
    local listed, blurred, before, behind, unknown = false, id == nil, 0, 0, 0
    for _, e in ipairs(answer.list or {}) do
        if e.own then
            if id and e.ownID == id then
                listed = true
            elseif e.unit == unit and (e.qty > 1 or not e.ownID) then
                blurred = true -- a row of several auctions names one of them at most
            end
        elseif e.unit == unit and (not view.variant or e.bonus == row.bonus) then
            if not (id and e.auctionID) then
                unknown = unknown + e.qty
            elseif e.auctionID > id then
                before = before + e.qty
            else
                behind = behind + e.qty
            end
        end
    end
    for _, e in ipairs(answer.bids or {}) do
        if e.own and id and e.ownID == id then listed = true end -- yours without a buyout
    end
    if not listed and blurred then listed = nil end
    return listed, before, behind, unknown
end

-- Whether the Undercut scan can tell which of the units at a row's price sell first (FRV-1142): not of a stackable good (one
-- row per price), nor when a search left it open already
local function ScanTells(row)
    local kind = row.post and row.post.kind or FM.SearchKind and FM.SearchKind(row.key, nil, row.variants)
    return row.view.source ~= "search" and kind ~= "c"
end

-- Undercut, Ahead, what lies at its price and Lowest of a running row from the view; nothing when the view cannot tell them
-- of this auction (row.notIn: why, "older", "minute" or "unlisted"), nor once a view that knows nobody before it is over
-- FRESH_NO old (row.wasNot: its age then, row.wasTied: the units at its price whose order it left open, row.wasOpen). No
-- Undercut alone: others may sell first (row.untold: the Undercut scan cannot tell). running: your running units at its price
local function Market(row, view, now, running)
    row.view = view
    if not view then return end
    local cheaper, auctions, tied, plus, top = 0, 0, 0, false, nil
    local lowest, hidden, ended
    for _, level in ipairs(view.levels) do
        top = level[1]
        local mine = level.mine and level[1] < row.unit
        if not mine then lowest = lowest or level[1] end
        if mine then
            -- your own cheaper one: the others' prices are somewhere above it
            if not hidden then hidden, ended = level[1], level.mine == "ended" end
            plus = true
        elseif level[1] < row.unit then
            cheaper = cheaper + level[2]
            if auctions and level[3] then auctions = auctions + level[3] else auctions = nil end
            -- a snapshot keeps only the cheapest of a variant: more of it may lie under your price too
            if (level[4] or 1) > 1 then plus = true end
        elseif level[1] == row.unit then
            tied = tied + level[2]
        end
    end
    local listed, before, behind, unknown = nil, 0, 0, tied
    if view.answer and view.answer.list then listed, before, behind, unknown = InAnswer(row, view, running) end
    -- the first batch of a longer answer that ends before the auction's place: more may follow. All of it under your price
    -- (firstBatch): Undercut scan's result names the item (ui/AuctionsCancel.lua, FRV-315)
    if view.upTo and (top == nil or view.upTo > top) then top = view.upTo end
    local short = view.partial and not listed and (top == nil or top <= row.unit)
    if short and (top == nil or top < row.unit) then
        row.firstBatch, plus = true, true
    elseif short and view.answer.kind == "i" then
        plus = true -- (of a stackable good a price is one row, never cut in two)
    end
    -- whether the view may speak of this auction (FRV-1016)
    if not listed then
        local since = row.posted + (row.post and SAME_MINUTE or 0) -- a post's stamp is the start of its minute
        if listed == false and not short then
            row.notIn = "unlisted"
        elseif view.t < since then
            row.notIn = view.t < row.posted and "older" or "minute"
        end
        if row.notIn then return end
    end
    for _, level in ipairs(view.unread or {}) do
        if level[1] == row.unit then unknown = unknown + level[2] end -- may be of its variant
    end
    if view.unread and view.unread[1] and view.unread[1][1] < row.unit then
        -- listings whose variant is not known are under your price: whether one of its variant sells first cannot be told
        if cheaper + before == 0 then
            row.unknownUnder = view.unread[1][1]
            return
        end
        plus = true
    end
    if hidden and cheaper == 0 then
        row.hiddenUnder, row.hiddenEnded = hidden, ended or nil
        return
    end
    local age = now - view.t
    plus = plus or unknown > 0
    local first = cheaper + before
    -- (nobody known before it and a plus: units at its price whose order is not told, or a batch that ends before it)
    if first == 0 and age > FRESH_NO then
        row.wasNot, row.wasTied, row.wasOpen = age, unknown, plus
        return
    end
    row.cheaper, row.tiedBefore, row.tiedBehind, row.tiedUnknown = cheaper, before, behind, unknown
    row.tied = before + behind + unknown
    row.ahead, row.aheadPlus = first, plus or nil
    row.aheadAuctions = auctions and auctions + before -- (an item sold per auction: a unit is an auction)
    if first > 0 or not plus then row.undercut = first > 0 else row.untold = not ScanTells(row) end
    row.lowest = lowest
    row.old = age > OLD_VIEW and age or nil
end

-- Sells in (FRV-51): the seconds Ahead plus the auction's units take at the units the item sold per 12h lately (the
-- rate behind C/24h, FM.SellDuration; none sold: never), and whether that is within its time left (inTime: true,
-- false, nil when the rate, the view or the time left is not known; a read without seconds left runs at most until
-- row.latest). rates caches each item's rate (false: not measured)
local function SellsIn(row, now, rates)
    if row.ahead == nil or not FM.SellDuration then return end
    local rate = rates[row.key]
    if rate == nil then
        local ok, _, value = pcall(FM.SellDuration, row.key)
        rate = (ok and IsNumber(value) and value >= 0) and value or false
        rates[row.key] = rate
    end
    if not rate then return end
    row.rate = rate
    row.sellsIn = rate > 0 and (row.ahead + row.units) / rate * 12 * 3600 or math_huge
    if row.ends then
        row.inTime = row.sellsIn <= row.ends - now
        -- units at its price whose order is not known may sell first: in time only with them ahead too
        if row.inTime and row.sellsIn + row.tiedUnknown / rate * 12 * 3600 > row.ends - now then row.inTime = nil end
    elseif row.sellsIn > row.latest - now then
        row.inTime = false
    end
end

-- What Cancel undercut takes (FRV-51, ui/AuctionsCancel.lua): a running auction of the last read (its ID is the AH's),
-- undercut by a view of the last 5 minutes
function FM.AuctionsUndercut(row)
    return row.state == "run" and row.read == true and row.aid ~= nil and row.undercut == true and not row.old
end

---------------------------------------------------------------- the rows

-- Your auctions now, the rows of the tab (unfiltered, unsorted) and a summary: { running, units, value, sold, soldMoney,
-- mailMoney = the part of soldMoney that waits in your mailbox already, expired, undercut, readT = the last read of your auctions, viewT = the latest
-- snapshot's time }. now: seconds (FM.Now() by default)
function FM.AuctionsRows(now)
    local r = FM.HouseR() -- at the open Auction House (FRV-896)
    now = now or FM.Now()
    local char = FM.PlayerName()
    local since = now - KEEP - LONGEST
    local Dec = FM.Dec
    local rows, ids = {}, {}
    -- a row's id from its auction (base), so a sticky window keeps its row across redraws (ui/table/Tooltips.lua RowId)
    local function add(row, base)
        ids[base] = (ids[base] or 0) + 1
        row.id = "auc:" .. base .. ":" .. ids[base]
        rows[#rows + 1] = row
        return row
    end

    -- your posts of the window, newest first
    local posts, postOf = {}, {}
    local list = type(r.posts) == "table" and r.posts or {}
    for i = #list, 1, -1 do
        local f = FM.Split(list[i], ",")
        local t = FM.Unstamp(f[1])
        if not t or t < since then break end
        if f[2] == char and f[3] and f[3] ~= "" and (f[7] == "c" or f[7] == "i" or f[7] == "b") then
            local hours = HOURS[f[6]] or 24
            local p = { i = i, t = t, key = f[3], qty = Dec(f[4]) or 1, unit = Dec(f[5]) or 0, duration = tonumber(f[6]),
                hours = hours, kind = f[7], aid = (f[8] and f[8] ~= "") and f[8] or nil, paid = Dec(f[9]), calc = Dec(f[10]) }
            p.ends = t + hours * 3600
            posts[#posts + 1] = p
            if p.aid then postOf[p.aid] = p end
        end
    end
    -- the post an auction came from: by its auction ID, else the newest post of the item at its price before the read
    -- (an item post of several auctions keeps one ID)
    local function PostFor(aid, key, unit, before)
        if aid and postOf[aid] then return postOf[aid] end
        for _, p in ipairs(posts) do
            if p.key == key and p.unit == unit and p.t <= before + SAME_MINUTE and p.ends > before - SAME_MINUTE then return p end
        end
        return nil
    end

    -- the last read of your auctions: running rows and sold ones
    local snap = type(r.owned) == "table" and r.owned[char] or nil
    local readT = type(snap) == "table" and IsNumber(snap.t) and snap.t or nil
    local inRead, inReadRun, readSold = {}, {}, {} -- inReadRun: the auctions the read lists running
    local bonusOf = {} -- the "of the ..." of each auction of the read whose link was loaded
    local startOf = {} -- the starting bid of each auction of the read that has one (FRV-810)
    if readT then
        for aid, bid in string_gmatch(type(snap.starts) == "string" and snap.starts or "", "([^,=]+)=([^,]*)") do
            startOf[aid] = Dec(bid)
        end
        for aid, bonus in string_gmatch(type(snap.bonus) == "string" and snap.bonus or "", "([^,=]+)=([^,]*)") do
            bonusOf[aid] = bonus
        end
        for _, entry in ipairs(FM.Split(type(snap.list) == "string" and snap.list or "", ",")) do
            local f = FM.Split(entry, ":")
            local n = #f
            if n >= 6 and f[1] ~= "" then
                -- aid:key:qty:buyout:status:left, read from the end (scan/OwnedList.lua ParseOwned)
                local aid, key = f[1], table_concat(f, ":", 2, n - 4)
                local qty, buyout, left = Dec(f[n - 3]) or 1, Dec(f[n - 2]) or 0, Dec(f[n]) or 0
                inRead[aid] = true
                if f[n - 1] == "s" then
                    -- a list before 1.38 holds a sold row's total
                    if snap.v ~= 2 and qty > 1 then buyout = math_floor(buyout / qty + 0.5) end
                    local id = aid .. ":" .. qty .. ":" .. buyout
                    readSold[id] = (readSold[id] or 0) + 1
                    -- its money goes out by mail when its seconds left run out (as Blizzard's list counts down)
                    add({ key = key, aid = aid, units = qty, unit = buyout, state = "sold", from = readT, to = readT,
                        moneyAt = readT + left, posted = readT, bonus = bonusOf[aid] }, aid .. ":s:" .. qty .. ":" .. buyout)
                else
                    inReadRun[aid] = true
                    local post = PostFor(aid, key, buyout, readT)
                    -- buyout: a commodity's unit price, an item's total (one unit)
                    local unit = (post and post.kind == "i" and qty > 1) and FM.UnitPrice(qty, buyout) or buyout
                    add({ key = key, aid = aid, units = qty, unit = unit, state = "run", read = true, readT = readT,
                        ends = left > 0 and readT + left or nil, latest = readT + (left > 0 and left or LONGEST),
                        post = post, posted = post and post.t or readT, bid = post and post.kind == "b",
                        startBid = startOf[aid], bonus = bonusOf[aid] }, aid .. ":r")
                end
            end
        end
    end

    -- the events of your reads (sold, gone, cancelled, a part bought) and the AH's notifications; events of these kinds
    -- are logged in time order (the mail lines in between carry their sent time: they do not end the walk)
    local lines, notes = {}, {}
    local events = type(r.events) == "table" and r.events or {}
    for i = #events, 1, -1 do
        local f = FM.Split(events[i], ",")
        local t = FM.Unstamp(f[1])
        local kind = f[3]
        local mail = kind == "mexpired" or kind == "mcancelled"
        if t and t < since and not mail then break end
        if t and t >= since and f[2] == char then
            if kind == "nsold" or kind == "nexpired" then
                -- to the second when the line says (1.88.2), else the start of its minute
                local second = Dec(f[6])
                notes[#notes + 1] = { t = t + (IsNumber(second) and second < 60 and second or 0),
                    kind = kind == "nsold" and "sold" or "exp", name = f[4] or "", aid = (f[5] and f[5] ~= "") and f[5] or nil }
            elseif (kind == "osold" or kind == "ogone" or kind == "ocancel" or kind == "oexpire" or kind == "opart")
                and f[4] then
                lines[#lines + 1] = { f = f, t = t, kind = kind, aid = (f[7] and f[7] ~= "") and f[7] or nil,
                    qty = Dec(f[5]) or 1, buyout = Dec(f[6]) or 0, prev = FM.Unstamp(f[8]) or t,
                    shown = kind == "osold" and f[9] == "s", mail = FM.Unstamp(f[11]) }
            end
        end
    end
    -- the same sold row logged again after a list that lacked it (scan/Ledger.lua): the same auction, units, price and
    -- nth with a mail time within SAME_MAIL (without mail times: within the hour after); the first line counts, as in
    -- scan/Worth.lua's Repeats (lines holds the newest first)
    local soldLines = {}
    for i = #lines, 1, -1 do
        local e = lines[i]
        if e.shown then
            local id = (e.aid or "") .. ":" .. e.qty .. ":" .. e.buyout .. ":" .. (e.f[10] or "")
            for _, seen in ipairs(soldLines[id] or {}) do
                if (e.mail and seen.mail and math_abs(seen.mail - e.mail) <= SAME_MAIL)
                    or (not (e.mail and seen.mail) and e.t - seen.t <= MAIL_DELAY) then
                    e.twice = true
                    break
                end
            end
            if not e.twice then
                soldLines[id] = soldLines[id] or {}
                soldLines[id][#soldLines[id] + 1] = { t = e.t, mail = e.mail }
            end
        end
    end
    -- newest first. A gone line followed by a newer gone or cancel line of its auction, or by an opart line (it ran in
    -- two later lists), is one of a list that lacked the auction, which was back in a later read; so is one of an
    -- auction the newest read lists running. The sales a newer read showed of it are not gone: a list that lacked the
    -- auction logs all its units gone, the next list only its sold rows (as scan/Ledger.lua takes a running row's new
    -- sold rows off its gone units)
    local ended, soldAfter, goneAfter, back = {}, {}, {}, {}
    for _, e in ipairs(lines) do
        local f, aid, qty, buyout = e.f, e.aid, e.qty, e.buyout
        if aid then ended[aid] = true end
        if e.shown or e.kind == "opart" then
            if not e.twice then
                if aid and e.shown then soldAfter[aid] = (soldAfter[aid] or 0) + qty end
                if aid and not e.shown then back[aid] = true end
                -- a sale the read showed: the newest read lists it still, else its mail went out (when the line says,
                -- else within the hour after that read); opart: a part of a running stack bought, its sold row gone
                -- before the read (its mail went out before it)
                local id = (aid or "") .. ":" .. qty .. ":" .. buyout
                if e.shown and (readSold[id] or 0) > 0 then
                    readSold[id] = readSold[id] - 1
                else
                    -- its money came at the line's mail time; without one between the read and the hour after it, an
                    -- opart's between the two reads (moneyLo: the earliest it can have come)
                    add({ key = f[4], aid = aid, units = qty, unit = buyout, state = "sold", from = e.prev, to = e.t,
                        moneyAt = e.shown and (e.mail or (e.t + MAIL_DELAY)) or e.t,
                        moneyLo = e.shown and (e.mail or e.t) or e.prev, posted = e.prev },
                        (aid or ("e" .. f[1])) .. (e.shown and ":s:" or ":p:") .. qty .. ":" .. buyout)
                end
            end
        else
            local later = aid and (goneAfter[aid] or back[aid])
            if aid then goneAfter[aid] = true end
            local units = qty - (aid and soldAfter[aid] or 0)
            if e.kind ~= "ocancel" and not later and units > 0 and not (aid and inReadRun[aid]) then
                local post = PostFor(aid, f[4], buyout, e.prev)
                local row = { key = f[4], aid = aid, units = units, unit = buyout, from = e.prev, to = e.t,
                    ends = post and post.ends or nil, post = post, posted = post and post.t or e.prev }
                -- a newer read showed a sale of it: the list that logged this line lacked the auction (it would have
                -- listed that sale's row), so when its rest ended is not known
                local lacked = aid ~= nil and (soldAfter[aid] or 0) > 0
                if e.kind == "osold" and not lacked then
                    -- gone from a read while you were away, before it could run out: sold (a cancel is logged as
                    -- ocancel); its sold row had left that read, so its mail went out before it, after the read before
                    row.state, row.moneyAt, row.moneyLo = "sold", e.t, e.prev
                else
                    -- it could have run out: sold or expired, only a notification of it tells (after that list
                    -- when it lacked the auction, else between the two lists)
                    row.state, row.open = "gone", lacked or nil
                end
                add(row, (aid or ("e" .. f[1] .. ":" .. f[4])) .. ":g")
            end
        end
    end

    -- the posts no read listed: running since the read, or gone before a read could list them (only a post with its
    -- auction ID can be told apart; an item post of several auctions keeps one). A post the read lists only sold rows
    -- of and no gone line names (the read before it had no row of it) is gone with the units no sale shows: Sold when
    -- it could not have run out by that read (a complete one), else as a gone line
    local soldUnits = {}
    for _, row in ipairs(rows) do
        if row.state == "sold" and row.aid then soldUnits[row.aid] = (soldUnits[row.aid] or 0) + row.units end
    end
    for _, p in ipairs(posts) do
        local after = not readT or p.t >= readT - SAME_MINUTE
        if p.aid and (inRead[p.aid] or ended[p.aid]) then after = false end
        if after then
            local n, units = 1, p.qty
            if p.kind ~= "c" then n, units = p.qty, 1 end -- single auctions: one per unit
            for _ = 1, n do
                add({ key = p.key, aid = p.aid, units = units, unit = p.unit, state = "run", ends = p.ends, latest = p.ends,
                    post = p, posted = p.t, bid = p.kind == "b" }, (p.aid or ("p" .. p.t .. ":" .. p.key)) .. ":r")
            end
        elseif readT and snap.full ~= 0 and p.aid and not inReadRun[p.aid] and not goneAfter[p.aid] and not back[p.aid]
            and p.t < readT and (p.kind == "c" or p.qty == 1) then
            local units = p.qty - (soldUnits[p.aid] or 0)
            if units > 0 then
                local sold = p.ends > readT
                add({ key = p.key, aid = p.aid, units = units, unit = p.unit, state = sold and "sold" or "gone",
                    moneyAt = sold and readT or nil, moneyLo = sold and p.t or nil, from = p.t, to = readT, ends = p.ends,
                    post = p, posted = p.t }, p.aid .. ":g")
            end
        end
    end

    -- the AH's notifications: a sale or an expiry of a running auction (after its read or post) or of a gone one
    -- (between its two reads), by the auction's ID; one without an ID by the item's name
    local byAid, keyOf, longest = {}, {}, {}
    for _, row in ipairs(rows) do
        if row.aid and (row.state == "run" or row.state == "gone") then
            byAid[row.aid] = byAid[row.aid] or {}
            table.insert(byAid[row.aid], row)
        end
        local name = CleanName(Name(row.key))
        if not keyOf[name] then
            keyOf[name] = row.key
            longest[#longest + 1] = name
        end
    end
    table_sort(longest, function(a, b) return #a > #b end)
    -- a notification names the item, never its key: by name, a suffix after it ("... of the Owl")
    local function KeyOfName(name)
        if keyOf[name] then return keyOf[name] end
        for _, n in ipairs(longest) do
            if string_sub(name, 1, #n + 1) == n .. " " then return keyOf[n] end
        end
        return nil
    end
    local function Fits(row, n)
        if row.noted then return false end
        -- a running row of the read: only a notification after that read (a read at the AH a moment after a sale lists
        -- what is left of the auction running, and the sale as a sold row); a post's: one after the post
        if row.state == "run" then
            if row.read then return n.t > row.readT end
            return n.t >= row.posted - SAME_MINUTE
        end
        return row.state == "gone" and n.t >= row.from - SAME_MINUTE and (row.open or n.t <= row.to + SAME_MINUTE)
    end
    local function Apply(row, n)
        row.noted = n
        -- the AH names the variant it sold or ended ("... of the Owl"), also of an auction no read told it of (FRV-744)
        if not row.bonus and n.name ~= "" and #n.name > #CleanName(Name(row.key)) then row.name = n.name end
        if n.kind == "sold" then
            row.state, row.soldAt, row.moneyAt = "sold", n.t, n.t + MAIL_DELAY
            -- a commodity auction of several units sells in parts: the next read at the AH tells how many
            row.maybePart = row.units > 1
        else
            row.state, row.expiredAt = "exp", n.t
        end
    end
    for i = #notes, 1, -1 do -- oldest first
        local n = notes[i]
        if n.aid then
            for _, row in ipairs(byAid[n.aid] or {}) do
                if Fits(row, n) then
                    Apply(row, n)
                    break
                end
            end
        else
            local key = KeyOfName(CleanName(n.name))
            local best
            for _, row in ipairs(rows) do
                if row.key == key and Fits(row, n) then
                    local endsNear = row.ends and math_abs(row.ends - n.t) <= EXPIRY_SLACK
                    if n.kind == "exp" then
                        -- the one ending then
                        if endsNear and (not best or math_abs(row.ends - n.t) < math_abs(best.ends - n.t)) then best = row end
                    elseif not best or row.unit < best.unit then
                        best = row -- the cheapest sells first
                    end
                end
            end
            if best then Apply(best, n) end
        end
    end

    -- the rows listed now: a running one while its time lasts, a sold one while its money is on its way or came after
    -- your last visit to a mailbox, an expired one until that visit; a gone one no notification told about is not
    local out = {}
    local cache, rates = {}, {}
    local runAt = {} -- your running units per item and price
    for _, row in ipairs(rows) do
        if row.state == "run" and now < (row.ends or row.latest) then
            local at = row.key .. "@" .. row.unit
            runAt[at] = (runAt[at] or 0) + row.units
        end
    end
    local visit = type(r.mailVisit) == "table" and IsNumber(r.mailVisit[char]) and r.mailVisit[char] or nil
    for _, row in ipairs(rows) do
        local keep = false
        if row.state == "run" then
            keep = now < (row.ends or row.latest)
        elseif row.state == "sold" then
            -- after its money came: only while no visit came since the earliest it can have come (a visit between the
            -- two reads that bound it may have taken it: not listed, as Blizzard's list does not list it)
            local at = row.moneyAt or now
            local lo = row.moneyLo or at
            keep = now - at < KEEP and (at > now or (visit ~= nil and visit < lo))
        elseif row.state == "exp" then
            keep = now - row.expiredAt < KEEP and not (visit and visit >= row.expiredAt)
        end
        if keep then
            if row.state == "run" then
                row.variants = (FM.HasVariants and FM.HasVariants(row.key)) or (FM.SuffixUnknown and FM.SuffixUnknown(row.key))
                    or nil
                Market(row, ViewOf(row, r, cache), now, runAt[row.key .. "@" .. row.unit])
                SellsIn(row, now, rates)
            end
            if row.state == "sold" then row.tint = SOLD_TINT end
            row.name = FM.VariantName(row.key, row.bonus) or row.name -- its "of the ..." (FRV-744)
            out[#out + 1] = row
        end
    end

    -- Total: your running units of each item; the summary
    local total = {}
    local last = FM.OwnLast(r)
    local info = { running = 0, units = 0, value = 0, sold = 0, soldMoney = 0, mailMoney = 0, expired = 0, undercut = 0,
        readT = readT, part = readT and snap.part, viewT = last and IsNumber(last.t) and last.t or nil, viewSource = last and last.source or nil }
    for _, row in ipairs(out) do
        if row.state == "run" then
            total[row.key] = (total[row.key] or 0) + row.units
            info.running = info.running + 1
            info.units = info.units + row.units
            info.value = info.value + row.units * row.unit
            if row.undercut then info.undercut = info.undercut + 1 end
        elseif row.state == "sold" then
            info.sold = info.sold + 1
            local money = math_floor(row.units * row.unit * (1 - CUT))
            info.soldMoney = info.soldMoney + money
            if (row.moneyAt or now) <= now then info.mailMoney = info.mailMoney + money end
        else
            info.expired = info.expired + 1
        end
    end
    -- what the units cost you, per item (the Sell tab's basis)
    local basis = {}
    for _, row in ipairs(out) do
        row.total = total[row.key] or 0
        local b = basis[row.key]
        if not b then
            -- what the units on the AH left your bags with (trade/Pool.lua), else what the units you hold cost
            local posted = FM.PoolPosted and FM.PoolPosted(row.key)
            if posted then
                b = { per = posted.unit }
            else
                local n = math_max(row.total, row.units)
                local goldN, gold, freeN = 0, 0, 0
                if FM.PaidBasis then goldN, gold, freeN = FM.PaidBasis(row.key, n) end
                local known = (goldN or 0) + (freeN or 0)
                b = { per = known > 0.0005 and gold / known or nil }
            end
            basis[row.key] = b
        end
        row.youGet = math_floor(row.units * row.unit * (1 - CUT))
        if b.per and not row.bid then
            row.cost = b.per
            row.profit = math_floor(row.youGet - b.per * row.units + 0.5)
        end
    end
    return out, info
end

-- Whether Cancelling' page shows
local function Shows()
    return FM.AHPageShown ~= nil and FM.AHPageShown() == "auctions"
end

-- The rows of the tab (ui/table/Rows.lua filters, searches and sorts them); keeps Time left counting while the tab shows
function FM.AuctionsTabRows()
    local rows, info = FM.AuctionsRows()
    S.info = info
    S.keys = {}
    for _, row in ipairs(rows) do
        if row.state == "run" then S.keys[row.key] = true end
    end
    if not S.ticking and C_Timer and C_Timer.After then
        S.ticking = true
        C_Timer.After(TICK, function()
            S.ticking = false
            if Shows() and FM.RefreshTable then FM.RefreshTable(FM.AHPageView("auctions")) end
        end)
    end
    return rows
end

-- The summary of the rows drawn last (FM.AuctionsRows' second value), nil before the tab was drawn
function FM.AuctionsSummary()
    return S.info
end

-- Your auctions changed (a read at the AH, a post, a cancel), or a full search of an item came (key: only when one of your
-- running auctions is of it): the tab, when it shows, at once (several changes of one moment draw it once)
function FM.AuctionsChanged(key)
    if S.refreshing or not Shows() then return end
    if key and not (S.keys and S.keys[key]) then return end
    if not (C_Timer and C_Timer.After) then
        if FM.RefreshTable then FM.RefreshTable(FM.AHPageView("auctions")) end
        return
    end
    S.refreshing = true
    C_Timer.After(0.2, function()
        S.refreshing = false
        if Shows() and FM.RefreshTable then FM.RefreshTable(FM.AHPageView("auctions")) end
    end)
end

---------------------------------------------------------------- columns

-- Seconds left of a running row (nil: the read gave none)
local function SecondsLeft(row)
    if not row.ends then return nil end
    return math_max(0, row.ends - FM.Now())
end

-- A market value of a running row: grey when its view is old, "?" while no view may speak of it (Market above; value: the
-- one shown, nil while it is not known); empty on a sold or expired row
local function MarketText(row, value, text)
    if row.state ~= "run" then return "" end
    if value == nil then return GREY .. "?|r" end
    if row.old then return GREY .. tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r" end
    return text
end

FM.AUCTIONS_COLUMNS = {
    { title = "Item", width = 198, align = "LEFT", text = function(r) return QualityName(r.key, r.name) end,
        sort = function(r) return r.name or Name(r.key) end },
    { title = "Time left", tip = "Time left: of a running auction, counted down from the last read of your auctions at the AH (an auction posted since: its post's length, 2/8/24h). Sold (green): the AH sold it; listed while its money is on its way and until you open your mailbox after it came. Expired (red): the AH said it expired; listed until you open your mailbox. Only what the AH told: an auction whose time ran out with no word of how it ended is not listed (your next visit to the AH reads it).",
        width = 70, asc = true, text = function(r)
            if r.state ~= "run" then return STATE_TEXT[r.state] or "?" end
            local left = SecondsLeft(r)
            return left and Left(left) or (GREY .. "?|r")
        end, sort = function(r)
            if r.state ~= "run" then return STATE_ORDER[r.state] - 10 end
            return SecondsLeft(r) or LONGEST
        end },
    { title = "Price", tip = "Price: per unit (an item sold per auction: the auction's buyout; a bid only auction: its bid).",
        width = 90, text = function(r) return Money(r.unit) .. (r.bid and (GREY .. " bid|r") or "") end,
        sort = function(r) return r.unit end },
    { title = "Units", tip = "Units: of this auction (a running one: what is left of it). All your running units of the item are in the row tooltip.", width = 45,
        text = function(r) return FM.FormatCount(r.units) end, sort = function(r) return r.units end },
    { title = "Undercut", tip = FM.GuideWordTip("undercut", FM.IfFeed("An item with \"of the ...\" variants is judged on your auction's variant only; \"?\" also while the only ones that may sell before yours are listings under your price whose variant is not known, or the Battle.net feed names only your own cheaper auction (or one at the price of yours that ended since) and others may be behind it.", "An item with \"of the ...\" variants is judged on your auction's variant only; \"?\" also while the only ones that may sell before yours are listings under your price whose variant is not known.") .. " A grey Yes with an age: the view is over 5 minutes old, and Cancel undercut leaves that auction alone until an Undercut scan."), -- Undercut and Ahead start with their words of the help page (core/Guide.lua, FRV-449)
        width = 65, text = function(r)
            return MarketText(r, r.undercut, r.undercut and (RED .. "Yes|r" .. (r.old and " " .. FM.FormatAge(r.old) or "")) or (GREEN .. "No|r"))
        end, sort = function(r)
            if r.state ~= "run" then return nil end
            if r.undercut == nil then return 1 end
            return r.undercut and 2 or 0
        end },
    { title = "Ahead", tip = FM.GuideWordTip("ahead", "The row's tooltip tells them apart, with those at your price that sell after yours. Your own auctions never count."),
        width = 60, text = function(r)
            if r.ahead == nil then return MarketText(r) end
            return MarketText(r, r.ahead, FM.FormatCount(r.ahead) .. (r.aheadPlus and "+" or "") .. ((r.aheadAuctions and r.ahead > 0)
                and (GREY .. " (" .. FM.FormatCount(r.aheadAuctions) .. (r.aheadPlus and "+" or "") .. ")|r") or ""))
        end, sort = function(r) return r.ahead end },
    { title = "Lowest", tip = "Lowest: the cheapest unit price of others in the same view, \"-\" when nobody else lists it.",
        width = 90, text = function(r)
            return MarketText(r, r.ahead, Money(r.lowest))
        end, sort = function(r) return r.lowest end },
    { title = "Profit", tip = "Profit: what the auction brings after the AH's 5% cut, less what its units cost you (what they left your bags with when you posted them, else as the item tooltip's Cost section). Red: a loss. \"-\": no cost is known.",
        width = 90, text = function(r)
            if not r.profit then return GREY .. "-|r" end
            return Money(r.profit, r.profit < 0 and RED or GREEN)
        end, sort = function(r) return r.profit end },
    -- a running row's ban icon sits in this column (FRV-51, ui/AuctionsCancel.lua); its sort puts what Cancel undercut
    -- takes first
    { title = "Cancel", tip = "Cancel: the ban icon cancels this auction at the AH, one per click, also while the AH is busy: dots until it is done, then the row says Cancelled. A bid on it asks once more (the icon turns orange: click it again). Only at the AH, never in combat, and only an auction of the last read of your auctions (one posted since: a moment later). The deposit is not returned. Sorted by it: first the auctions Cancel undercut takes.",
        width = 54, asc = true, text = function() return "" end, sort = function(r)
            if r.state ~= "run" then return nil end
            if FM.AuctionsUndercut(r) then return 0 end
            return r.undercut and 1 or 2
        end }
}

---------------------------------------------------------------- tooltip

local function Line(tip, label, value)
    tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Header(tip, text)
    tip:AddLine(" ")
    tip:AddLine(HEAD .. text .. "|r")
end

local VIEW_NAME = { scan = "your deep scan", feed = "the Battle.net feed's snapshot", other = "another AddOn's full scan",
    search = "your search of the item at the AH" }

-- The deposit of the auction: its post's share (what left your gold, else the calculator's), else the estimate
local function DepositOf(row)
    local p = row.post
    if not p then return nil end
    local dep = p.paid or p.calc
    if dep then return math_floor(dep * row.units / math_max(1, p.qty) + 0.5) end
    if FM.Deposit and p.duration then
        local ok, value = pcall(FM.Deposit, row.key, row.units, p.duration, p.kind, p.t)
        if ok and IsNumber(value) then return value end
    end
    return nil
end

-- The price a repost of an undercut auction would list at: the Sell tab's List at on the same view (your own cheapest
-- auction left out: it is the one to replace)
local function RepostAt(row)
    if not (FM.SellListAt and row.view) then return nil end
    local ladder, qty = {}, 0
    for _, level in ipairs(row.view.levels) do
        ladder[#ladder + 1] = { level[1], level[2] }
        qty = qty + level[2]
    end
    local ok, price = pcall(FM.SellListAt, row.key, { ladder = ladder, qty = qty })
    return ok and IsNumber(price) and price or nil
end

-- "just now", "12 min ago", "3h ago"
local function Since(seconds)
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return math_floor(seconds / 60) .. " min ago" end
    return FM.FormatAge(seconds) .. " ago"
end

-- Why a running row says "?" although a view came, where the view itself is the reason (FRV-1016)
local function NotToldText(row, now)
    local view = row.view
    if not view then return "No full view of the AH yet." end
    local name = VIEW_NAME[view.source]
    if row.wasNot then
        return (row.wasOpen and "Nobody cheaper " or "Not undercut ") .. Since(row.wasNot) .. " (" .. name .. ")" .. (row.wasTied > 0
            and ", " .. FM.FormatCount(row.wasTied) .. " at your price whose order was not known" or "")
            .. ": others may have posted since. That is good for " .. FRESH_NO / 60 .. " minutes."
    end
    local when = " (" .. name .. ", " .. FM.FormatAge(now - view.t) .. " ago)"
    if row.notIn == "unlisted" then
        return "The newest answer of the AH" .. when .. " does not list this auction: it was posted later, or has sold or ended since "
            .. "your auctions were read."
    elseif row.notIn == "minute" then
        return "The newest full view" .. when .. " is of the minute this auction was posted in: whether it came after it is not known."
    end
    return "The newest full view" .. when .. " is older than this auction."
end

-- Others' units at your price: which of them the AH sells first (FRV-1005)
local function AtPriceText(row)
    local parts = {}
    if row.tiedBefore > 0 then
        parts[1] = ORANGE .. FM.FormatCount(row.tiedBefore) .. "|r" .. (row.tiedBefore == 1 and " was listed after yours and sells first"
            or " were listed after yours and sell first")
    end
    if row.tiedBehind > 0 then parts[#parts + 1] = FM.FormatCount(row.tiedBehind) .. (row.tiedBehind == 1 and " sells" or " sell") .. " after yours" end
    if row.tiedUnknown > 0 then
        parts[#parts + 1] = FM.FormatCount(row.tiedUnknown) .. " whose order is not known" .. GREY ..
            (ScanTells(row) and " (the Undercut scan at the AH tells)" or " (the AH does not tell it)") .. "|r"
    end
    return table_concat(parts, ", ")
end

-- Sells in (FRV-51): "about 6h  for 14 units at 40 per 12h  not in time"; "never" when none sold lately
local function SellsInText(row)
    local when
    local hours = row.sellsIn / 3600
    if row.rate <= 0 then
        when = "never"
    elseif hours < 1 then
        when = "under an hour"
    elseif hours < 48 then
        when = string_format("about %dh", math_floor(hours + 0.5))
    elseif hours < 24 * 7 then
        when = string_format("about %d days", math_floor(hours / 24 + 0.5))
    else
        when = "more than a week"
    end
    when = when .. GREY .. string_format("  for %s units at %s per 12h|r", FM.FormatCount(row.ahead + row.units) ..
        (row.aheadPlus and "+" or ""), FM.FormatCount(math_floor(row.rate + 0.5)))
    if row.inTime == false then return when .. RED .. "  not in time|r" end
    if row.inTime then return when .. GREEN .. "  in time|r" end
    return when
end

-- The row tooltip's lines (also a sticky window's); its sections Market, Money and If you cancel follow Settings >
-- Tooltips (FRV-546, FM.TipSection: tip is then the writer of ui/RowTips.lua)
-- (above: under the item's own tooltip, which has its name)
function FM.AuctionsTooltipLines(tip, row, above)
    tip:AddLine(above and " " or QualityName(row.key, row.name))
    local now = FM.Now()
    if row.state == "run" then
        local left = SecondsLeft(row)
        Line(tip, "Time left", left and (Left(left) .. GREY .. (row.read and "  from the read of your auctions " ..
            FM.FormatAge(now - row.readT) .. " ago|r" or "  by its post's length|r")) or (GREY .. "not told by the AH|r"))
    elseif row.state == "sold" then
        Line(tip, "State", STATE_TEXT.sold)
        local how = row.noted and ("The AH told you it sold, " .. FM.FormatAge(now - row.soldAt) .. " ago.") or "The AH sold it."
        -- a notification of a commodity auction of several units may be of a part of it
        if row.maybePart then how = how .. " All of it or a part: the list of your auctions tells at your next visit to the AH." end
        tip:AddLine(GREY .. how .. "|r", 1, 1, 1, true)
        if row.moneyAt > now then
            Line(tip, "Money", "comes by mail in " .. Left(row.moneyAt - now))
        else
            Line(tip, "Money", "in your mailbox" .. GREY .. "  sent " .. FM.FormatAge(now - row.moneyAt) ..
                " ago at the latest; the row goes when you open your mailbox|r")
        end
    else
        Line(tip, "State", STATE_TEXT.exp)
        tip:AddLine(GREY .. "The AH told you it expired, " .. FM.FormatAge(now - row.expiredAt) ..
            " ago: the items wait in your mailbox; the row goes when you open it.|r", 1, 1, 1, true)
    end
    -- its price, units, Undercut, Ahead, Lowest and Profit are its columns' (FRV-551); the item's other auctions are not
    Line(tip, "Running", FM.FormatCount(row.total) .. " of the item")
    if row.post then
        Line(tip, "Posted", FM.FormatAge(now - row.post.t) .. " ago" .. GREY .. "  for " .. row.post.hours .. "h|r")
    end
    if row.state == "run" and row.startBid then
        Line(tip, "Starting bid", Money(row.startBid) .. GREY .. "  no bids when your auctions were read|r")
    end
    if row.state == "run" then
        if FM.TipSection then FM.TipSection(tip, "market") end
        Header(tip, "Market")
        local view = row.view
        if row.variants and row.bonus == nil then
            -- an item whose variants share its listings: judged on its own variant, read with your auctions at the AH
            tip:AddLine(GREY .. "The AH lists its \"of the ...\" variants as one item: it is judged on its own variant, which "
                .. "the list of your auctions tells at your next visit to the AH (an auction posted since: the read after it).|r",
                1, 1, 1, true)
        elseif row.unknownUnder then
            tip:AddLine(GREY .. "Listings whose \"of the ...\" is not known yet are under your price (from " ..
                FM.FormatMoney(row.unknownUnder) .. ", " .. VIEW_NAME[view.source] .. " " .. FM.FormatAge(now - view.t) ..
                " ago): whether they are of your variant cannot be told. The Undercut scan at the AH tells.|r", 1, 1, 1, true)
        elseif row.hiddenEnded then
            tip:AddLine(GREY .. "The cheapest of this \"of the ...\" in " .. VIEW_NAME[view.source] .. " " .. FM.FormatAge(now - view.t) ..
                " ago costs " .. FM.FormatMoney(row.hiddenUnder) .. ", as an auction of yours that has ended since: whether it was yours, "
                .. "and whether others are under this one, is not known. The Undercut scan at the AH tells.|r", 1, 1, 1, true)
        elseif row.hiddenUnder then
            tip:AddLine(GREY .. "Your own auction at " .. FM.FormatMoney(row.hiddenUnder) .. " is the cheapest of this \"of the ...\" in " ..
                VIEW_NAME[view.source] .. " " .. FM.FormatAge(now - view.t) .. " ago, which tells no other price of it: whether others are "
                .. "under this one is not known. The Undercut scan at the AH tells.|r", 1, 1, 1, true)
        elseif row.ahead == nil then
            tip:AddLine(GREY .. NotToldText(row, now) .. (row.wasOpen and " The Undercut scan at the AH tells whether somebody is cheaper now.|r"
                or " A deep scan or the Undercut scan at the AH tells.|r"), 1, 1, 1, true)
        else
            -- what Ahead is made of, and what it leaves out (FRV-1005)
            if row.cheaper > 0 and row.tied > 0 then
                Line(tip, "Under your price", FM.FormatCount(row.cheaper) .. (row.cheaper == 1 and " unit" or " units") .. " of others")
            end
            if row.tied > 0 then Line(tip, "At your price", AtPriceText(row)) end
            if row.undercut == nil and row.tiedUnknown == 0 then
                tip:AddLine(GREY .. "Only the first part of the AH's answer came, it ends before this auction: others may sell first.|r", 1, 1, 1, true)
            end
            if view.variant then
                tip:AddLine(GREY .. "Of the listings of this auction's \"of the ...\" only" .. (view.source ~= "search" and
                    " (a snapshot keeps the cheapest of each variant and its count)" or "") .. ".|r", 1, 1, 1, true)
            end
            -- a repost's price and the sales rate are the item's, which mix its variants
            if row.undercut and not row.variants then
                local repost = RepostAt(row)
                if repost and row.cost and repost * (1 - CUT) < row.cost then
                    Line(tip, "Repost at", Money(repost) .. ORANGE .. "  under what the units cost you: hold|r")
                elseif repost then
                    Line(tip, "Repost at", Money(repost) .. GREY .. "  Selling's List at|r")
                end
            end
            -- Ahead and your units at the rate the item sold lately, against the time left (FRV-51)
            if not row.variants then
                Line(tip, "Sells in", row.sellsIn and SellsInText(row) or (GREY .. "not measured yet: too few scans of its sales|r"))
            end
            tip:AddLine((row.old and ORANGE or GREY) .. "From " .. VIEW_NAME[view.source] .. " " .. FM.FormatAge(now - view.t) ..
                " ago.|r", 1, 1, 1, true)
        end
    end
    if FM.TipSection then FM.TipSection(tip, "money") end
    Header(tip, "Money")
    Line(tip, row.state == "sold" and "You get" or "If it sells", Money(row.youGet) .. GREY .. "  after the AH's 5% cut|r")
    if row.cost then
        Line(tip, "Cost", Money(math_floor(row.cost + 0.5)) .. GREY .. "  per unit|r")
    end
    if row.state == "run" then
        -- what a cancel costs (FRV-51): the deposit stays with the AH, a bid on it costs the AH's charge on top
        if FM.TipSection then FM.TipSection(tip, "cancel") end
        Header(tip, "If you cancel")
        local deposit = DepositOf(row)
        Line(tip, "Deposit", (deposit and Money(deposit) or (GREY .. "not known|r")) .. GREY ..
            "  not returned (nor when it expires); a new listing pays a new one|r")
        local cost = row.aid and FM.AuctionsCancelCost and FM.AuctionsCancelCost(row.aid)
        if cost and cost > 0 then
            Line(tip, "Bid on it", "the AH charges " .. Money(cost) .. " to cancel it" .. GREY .. "  (the ban icon asks once more)|r")
        end
        if not row.read then
            tip:AddLine(GREY .. "Posted since the last read of your auctions: it can be cancelled once the AH lists it, a moment later at the AH.|r", 1, 1, 1, true)
        end
    elseif row.state == "exp" then
        local deposit = DepositOf(row)
        if deposit then Line(tip, "Deposit", Money(deposit) .. GREY .. "  not returned|r") end
    end
end

-- The hints at the bottom of the hover tooltip, each from the help source (FM.GuideHint, FRV-450)
function FM.AuctionsHints(tip, row, tab)
    local r, g, b = 0.4, 0.75, 1
    FM.HintLine(tip, FM.GuideHint("row.search", nil, row, tab), r, g, b)
    if row.state == "run" then FM.HintLine(tip, FM.GuideHint("auctions.cancel"), r, g, b) end
    FM.HintLine(tip, FM.GuideHint("row.link", nil, row, tab), r, g, b)
    FM.RowCommonHints(tip, row, r, g, b, tab)
    FM.HintLine(tip, FM.GuideHint("row.menu", "menu", nil, tab), r, g, b)
end

-- The footer's note: what runs, what is undercut, sold and expired, and how old the data is (never cut short, FRV-27). Their
-- gold is the text above Cancel undercut (FRV-1127, ui/AuctionsCancel.lua)
function FM.AuctionsFooterNote()
    local info = S.info
    if not info then return "" end
    local now = FM.Now()
    local parts = {}
    parts[#parts + 1] = string_format("%d running (%s units)", info.running, FM.FormatCount(info.units))
    if info.undercut > 0 then parts[#parts + 1] = info.undercut .. " undercut" end
    if info.sold > 0 then parts[#parts + 1] = info.sold .. " sold" end
    if info.expired > 0 then parts[#parts + 1] = info.expired .. " expired" end
    if info.readT then parts[#parts + 1] = "read " .. FM.FormatAge(now - info.readT) .. " ago" .. (info.part and " (the AH has not sent all of the newer list)" or "") end
    if info.viewT then parts[#parts + 1] = (VIEW_NAME[info.viewSource == "api" and "feed" or
        (info.viewSource == "rep" and "other" or "scan")] or "scan") .. " " .. FM.FormatAge(now - info.viewT) .. " ago" end
    return "  ·  " .. table_concat(parts, ", ")
end

function FM.AuctionsEmptyText()
    if not (S.info and S.info.readT) then
        return "No auctions of this character known yet: they are read each time you open the Auction House."
    end
    return "No auctions of this character: nothing running, nothing sold or expired whose mail waits for you."
end

-- The tab's own tooltip
function FM.AuctionsTabTip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Cancelling")
    GameTooltip:AddLine("Your auctions of this character: running ones with how much time they have left and whether someone sells before you, sold ones (green) until you open your mailbox after their money came, expired ones (red) until you open it. Read each time you open the Auction House, with your posts since and what the AH tells you while you are online.", 1, 1, 1, true)
    GameTooltip:Show()
end
