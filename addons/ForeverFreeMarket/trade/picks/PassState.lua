local _, FM = ...

-- What a pass reads, once each: your units, listings, sales and deposits, an item's market and buyers, the room on
-- the AH, the batch and its length, and which of your units the plan's picks took
local PP = FM.PicksPlan

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local AH_CUT, ITEM_LIMIT, COMMODITY_LIMIT, GROW, HOLD = PP.AH_CUT, PP.ITEM_LIMIT, PP.COMMODITY_LIMIT, PP.GROW, PP.HOLD
local FIRST_ITEM, FIRST_COMMODITY_SHARE, ECO_HALF = PP.FIRST_ITEM, PP.FIRST_COMMODITY_SHARE, PP.ECO_HALF
local ECO_TWICE, ECO_DEPOSITS, LISTING_HOURS = PP.ECO_TWICE, PP.ECO_DEPOSITS, PP.LISTING_HOURS
local LONGEST_LISTING, DEPOSIT_SHARE, LIST_HOURS, EMPTY = PP.LONGEST_LISTING, PP.DEPOSIT_SHARE, PP.LIST_HOURS, PP.EMPTY
local M, Name, Count, Median, GREY, ORANGE, WHITE = PP.M, PP.Name, PP.Count, PP.Median, PP.GREY, PP.ORANGE, PP.WHITE

---------------------------------------------------------------- pass state


-- Whether a pick earns the Profit of the Picks row (FRV-126, FRV-635), and why it does not (FM.PickEarns,
-- FM.PickUnderText)
local function Earns(unit, unitCost, units, total)
    return (FM.PickEarns(PP.P.profit, unit, unitCost, units, total))
end

local function UnderProfit(unit, unitCost, units, total, verb)
    return FM.PickUnderText(PP.P.profit, unit, unitCost, units, total, verb)
end

-- Behind the reason of a pick under the amount whose gold stopped it (FRV-635): a larger share can make it one
-- (ShareRefused, IsGoldShort). With no amount checked a larger buy does not change the profit per item: nothing
function FM.PickShareNote(limited)
    if not (limited and PP.P.profit.amount) then return "" end
    return PP.P.places > 1 and string_format(" (one pick's share, %s, buys no more)", M(PP.P.perPick))
        or string_format(" (the plan's gold, %s, buys no more)", M(PP.P.budgetLeft))
end

-- Units you own (bags, bank and what waits in your mail, FRV-309; not what you wear): usable for crafting. Read once per
-- pass, as OwnedOf's: a plan takes several frames (FRV-570)
local function ItemCount(key)
    local counted = PP.P.counted
    if PP.P.asked then PP.P.asked[key] = true end
    if not counted[key] then counted[key] = (FM.Owned(key) or 0) + (FM.InMail and FM.InMail(key) or 0) end
    return counted[key]
end

local function Ladder(key)
    local p = PP.P.view.Get(key)
    return p and p.ladder or EMPTY
end

local function OthersListed(key)
    local n = 0
    for _, level in ipairs(Ladder(key)) do n = n + level[2] end
    return n
end

-- Units of others within 5% of the cheapest: the queue in front of a new listing
local function NearMin(key)
    local ladder = Ladder(key)
    if not ladder[1] then return 0 end
    local limit = ladder[1][1] * 1.05
    local n = 0
    for _, level in ipairs(ladder) do
        if level[1] > limit then break end
        n = n + level[2]
    end
    return n
end

-- Your own record of an item (trade/Listings.lua, FRV-103): { proven, ranOut, at, sold72, pace }
local function OwnRecord(key)
    if PP.P.asked then PP.P.asked[key] = true end
    return PP.P.book.Proven(key)
end

-- What became of your units of an item over all their listings (trade/picks/EndRecord.lua, FRV-1359), nil without a record
function PP.Record(key)
    if PP.P.asked then PP.P.asked[key] = true end
    return FM.EndRecord(key, PP.P.nowMinutes, PP.P.book)
end

-- Deposit as a share of the sale, from your invoices of the item (deposit / sale total); kept until a sale mail comes
-- (FRV-770)
local function DepositShares()
    local list = FM.R().invoices or EMPTY
    local kept = FM.kept.deposits
    if kept and kept.list == list and kept.n == #list and kept.first == list[1] and kept.last == list[#list] then
        return kept.shares
    end
    local sums = {}
    for _, inv in ipairs(list) do
        local f = FM.Split(inv, ",")
        local bid, deposit = Dec(f[7]), Dec(f[9])
        if f[3] == "seller" and f[4] and bid and bid > 0 and deposit then
            local s = sums[f[4]] or { 0, 0 }
            sums[f[4]] = s
            s[1], s[2] = s[1] + deposit / bid, s[2] + 1
        end
    end
    local out = {}
    for name, s in pairs(sums) do out[name] = s[1] / s[2] end
    FM.kept.deposits = { list = list, n = #list, first = list[1], last = list[#list], shares = out }
    return out
end

-- Your listings of an item, all characters: the auction lists with the posts since (FM.OwnListings). Units
-- last seen before the latest snapshot count only as far as they can still be in it: the units it holds at
-- exactly your unit prices, up to what you listed at each. Its "yours" marks are not asked: the mark is a guess by
-- item, quantity and unit price (a best fit since FRV-58), so it can still land on another seller at your price.
-- The rest sold or ended. The snapshot alone adds nothing: it knows your auctions from the same lists and posts.
-- Units listed in the last minutes before the snapshot count in full: whether it has them is not known, and
-- counting too many shows in the reason, too few would plan against your own auctions.
local function Yours(key)
    if PP.P.asked then PP.P.asked[key] = true end
    local e = PP.P.listings[key]
    if not e then return 0 end
    if e.old == 0 then return e.n end
    local known = PP.P.yours[key]
    if known then return known end
    local p = PP.P.view.Get(key)
    local there = 0
    if p then
        local unmarked = {}
        for _, level in ipairs(p.ladder) do
            if e.units[level[1]] then unmarked[level[1]] = level[2] end
        end
        for price, mine in pairs(e.units) do
            local held = (unmarked[price] or 0) + (p.ownLevels and p.ownLevels[price] or 0)
            there = there + math_min(mine, held)
        end
    end
    known = e.n - e.old + math_min(e.old, there)
    PP.P.yours[key] = known
    return known
end

-- How fresh "you list" is, for the reasons: the snapshot took units off, or when the listings were last seen
local function ListingSeen(key, listed)
    local e = PP.P.listings[key]
    if not e then return "none known" end
    if listed < e.n then return string_format("%s of %s can still be in the latest snapshot", Count(listed), Count(e.n)) end
    if PP.P.asked then PP.P.asked.clock = true end
    return string_format("last seen %s ago", FM.FormatAge(PP.P.now - e.t))
end

-- Room for new units of an item on the AH: a share of what circulates of it in 24h (the table's C/24h =
-- sold12 x 2; the share is the settings panel's "share of C/24h"): the upper limit of every batch (Batch, where what
-- you list already comes off). firstCap: the settings panel's first batch share of C/24h, the upper limit of a
-- commodity's first batch (FRV-71). need = one craft's units, or 1.
-- An item whose scans tell no circulation yet (a new one, under 2 hours of scan intervals) that you sold yourself has
-- your own pace instead (FRV-638: Winter Boots sold within minutes and were "not known yet"); own = true then.
-- Returns { circ, cap, pct, firstCap, firstPct, own }, or nil and why the item is no pick. any: an amount you set
-- (FRV-188, review round 3 of PR 90): the room as it is, also none (your number does not end because the item
-- circulates little)
local function Room(row, need, any)
    local pace = type(row.sold12) ~= "number" and OwnRecord(row.key).pace or nil
    if type(row.sold12) ~= "number" and not pace and not any then return nil, "circulation not known yet (C/24h)" end
    local circ = pace or (tonumber(row.sold12) or 0) * 2
    local pct = math_floor(PP.P.circShare * 100 + 0.5)
    local share = circ * PP.P.circShare
    -- the share itself must reach one craft or one unit: half a unit a day is not rounded up to a pick
    if share < need and not any then
        -- not rounded: "is 5, one craft makes 5" would contradict itself
        local shown = share < 1 and "<1" or (string_format("%.1f", math_floor(share * 10) / 10):gsub("%.0$", ""))
        return nil, string_format("too little circulation: C/24h %s%s, your share (%d%%) is %s%s", Count(circ),
            pace and " by your own sales" or "", pct, shown,
            need > 1 and string_format(", one craft makes %d", need) or "")
    end
    return { circ = circ, cap = math_floor(share + 0.5), pct = pct, firstCap = circ * PP.P.firstShare,
        firstPct = math_floor(PP.P.firstShare * 100 + 0.5), own = pace and true or nil }
end

-- How "you list" is known, never a silent 0: the auction lists (as old as the last look at the AH's Auctions
-- tab) and the posts since, checked against the latest snapshot. Returns the note and its color.
local function ListingNote(key, listed)
    local e = PP.P.listings[key]
    local known = e and e.n or 0
    local info = PP.P.listInfo
    if listed < known then
        return string_format("Your listings: %s of the %s you listed can still be in the latest snapshot (%s old: what it "
            .. "holds at your prices), the rest sold or ended.", Count(listed), Count(known), FM.FormatAge(PP.P.now - (PP.P.view.t or PP.P.now))), GREY
    end
    if known > 0 then
        local bits = {}
        if e.list > 0 then bits[#bits + 1] = string_format("%s in your auction lists", Count(e.list)) end
        if e.posts > 0 then bits[#bits + 1] = string_format("%s posted since", Count(e.posts)) end
        return string_format("Your listings: %s; last seen %s ago, what sold since counts until the AH says so.", table_concat(bits, ", "),
            FM.FormatAge(PP.P.now - e.t)), GREY
    end
    if info.lists == 0 then
        return "Your auctions were never read: open the Auction House once. Until then only what you posted "
            .. "in the last 24h counts.", ORANGE
    end
    local age = PP.P.now - info.newest
    if age > LONGEST_LISTING then
        return string_format("Your auctions were last read %s ago (opening the Auction House reads them): only what you "
            .. "posted since counts.", FM.FormatAge(age)), ORANGE
    end
    return string_format("Your listings: none known (auctions last read %s ago, posts since counted).", FM.FormatAge(age)), GREY
end

local function DepositPerItem(key, price)
    local share = PP.P.deposits[Name(key)] or DEPOSIT_SHARE
    return share * price
end

-- The 8h deposit of one unit (FRV-103): what an unsold unit of one listing costs (FM.Deposit: the deposits you paid,
-- else the vendor price; without either the share of the price your invoices show, for 8 of 24 hours)
local function Deposit8(key, price)
    local d = FM.Deposit and FM.Deposit(key, 1, 2)
    if type(d) == "number" then return d end
    return DepositPerItem(key, price) * LISTING_HOURS / LIST_HOURS
end

-- One listing of n units at margin m per unit sold: the share q that sells (its Confidence, FRV-1022) earns m, the rest
-- loses its deposit dep. Returns the profit and the units that sell
local function ListingExpected(n, m, dep, q)
    local sold = q * n
    return sold * m - (n - sold) * dep, sold
end

-- Buyers of an item from the deep scan records of the last 3 days (FM.Buyers in trade/calc/FlipRule.lua: one copy for Picks
-- and the flip rule, FRV-135), the units listed on average, today's scans' minimums
local function Demand(key)
    local d = PP.P.demand[key]
    if d then return d end
    local seen = FM.ItemDemand(key, PP.P.nowMinutes) -- one parse of its records per pass (FRV-566)
    local b = seen.buyers
    d = { intervals = b.intervals, auctions = b.auctions, day = seen.day }
    PP.P.demand[key] = d
    if b.perDay then
        d.perDay = b.perDay
        d.trusted = FM.BuyersProven(b)
        d.source = b.oldStyle and "estimated" or "bought"
    end
    d.avgQty = seen.qty
    d.todayMedian = Median(seen.mins)
    d.todayMins = seen.mins -- each of today's scans' minimum, for a flip's falling price (FM.FlipFalling, FRV-239)
    -- a commodity (FRV-71: it stacks) sells from one auction per post; Forever hides sellers, so every cancel and relist
    -- of its cheapest stacks looks like a purchase: its buyers run far above anyone's sales
    d.commodity = (FM.ItemStacks and FM.ItemStacks(key, PP.P.view.Get(key))) and true or false
    return d
end

-- A number of units of a batch as the reasons show it: whole units, never rounded up ("<1" under one)
local function Units(n)
    if n > 0 and n < 1 then return "<1" end
    return Count(math_floor(n + 1e-9))
end

-- A factor as the reasons show it: 1.25, 0.75, 2
local function Factor(x)
    local text = string_format("%.2f", x):gsub("0+$", ""):gsub("%.$", "")
    return text
end

-- The listing of n units of row's item that cost `cost` each (FRV-1022): its length, its price and its Confidence, the chance
-- that a unit of it sells in that time. listed = your units of it on the AH already. o:
--   hours   its length, 2 or 8; nil: the one that brings more, 8 when both bring the same
--   at      its price, for one that is no price of the rule: a wait's target
--   later   it goes up later, so nobody's auctions of now count
--   ladder  the auctions of others it will stand among (a flip's: those that stay after its buy); nil: the ones known now
-- The price is the price rule's for that length (FM.ConfidencePrices, trade/Confidence.lua: never under what a unit cost). The
-- rule has none: L.why = "fair" (no price has a chance of 15%), "pays" (the market stands under the cost, or the deposits
-- eat the profit) or "mark" (others answer yours within minutes, without that there is one); the price is then the one that
-- came closest.
-- Returns L = { hours, price, q (the Confidence), dep (the deposit of one unit for those hours), dep8, line (the rule's, for
-- FM.ConfidenceReason), why }. The 2h deposit is a quarter of the 8h one where nothing tells it. What the rule finds is kept
-- for the plan (P.listed)
function FM.PickLength(row, n, listed, cost, o)
    local key, at = row.key, o.at
    local dep8 = Deposit8(key, at or row.clear or row.sell) -- (a flip row's clear: the price its rule judged that by, FRV-1025)
    local id = not o.ladder and table_concat({ key, n, listed, math_floor(cost * 100 + 0.5), at or "-", o.later and "later" or "" }, " ")
    PP.P.listed, PP.P.markets = PP.P.listed or {}, PP.P.markets or {}
    if PP.P.asked then PP.P.asked["market " .. key] = true end -- (what a kept look of its candidate goes by, FRV-770)
    local lines = id and PP.P.listed[id]
    if not lines then
        local market = PP.P.markets[key] or FM.ConfidenceMarket(key, PP.P.now)
        PP.P.markets[key] = market
        -- (what the plan's row knows of its usual price, where the item's records tell none)
        if market.commodity then market.median = market.median or row.usual else market.usual = market.usual or row.usual end
        local short = FM.Deposit and FM.Deposit(key, n, 1)
        local deposits = { [2] = type(short) == "number" and short / n or dep8 / 4, [8] = dep8 }
        local opts = { market = market, listed = listed, cost = cost, floor = cost / (1 - AH_CUT), deposits = deposits, ladder = o.ladder }
        if o.later then opts.ladder = false end
        lines = not at and FM.ConfidencePrices(key, n, opts, 8)
        if not lines then
            lines, at = {}, at or row.listAt or row.sell
            for hours, dep in pairs(deposits) do
                local q, parts, i = FM.Confidence(key, at, n, hours, opts)
                lines[hours] = { hours = hours, price = at, chance = q, parts = parts, i = i,
                    gain = (ListingExpected(n, at * (1 - AH_CUT) - cost, dep, q)) }
            end
        end
        lines.deposits = deposits
        if id then PP.P.listed[id] = lines end
    end
    local two, eight = lines[2], lines[8]
    local line = o.hours == 2 and two or eight
    if o.hours and not line.price then line = line == two and eight or two end
    if not o.hours and two.price and (not eight.price or two.gain > eight.gain) then line = two end
    if not line.price then line = o.hours == 2 and two or eight end
    return { hours = line.hours, price = line.price or line.i.price, q = line.chance, dep = lines.deposits[line.hours], dep8 = dep8,
        line = line, why = line.why }
end

-- The listing of a pick that is no flip, FM.PickLength's for its n units (b = Batch's) that cost `cost` each on average, what
-- you hold at what it cost you. c: its candidate; at: a wait's target. A pick
-- that is kept keeps its length: one of a plan that is held (set.was, c.hours a Stock pick's) or with a number of yours
-- (set.hours, "Keep edits"). A batch that is whole because it goes up for 2h (b.halved: what half of it would be) goes up
-- for 2h, unless the pick has no more units than half of it, or its units earn the 8h deposit together: Batch asks what one
-- more unit earns, their average counts what you hold too, and cheap ones lift it over that deposit.
-- They go up for 8h then, but a new one still does not earn that (new: what one the pick makes or buys costs; nil or false:
-- it makes none, or its number stands): L.half = b.halved, and the pick is judged again with new ones only up to that many
-- units in all (b.toHalf, FRV-873)
-- An item sold before (FRV-1359, FM.EndRecord): what its units did in the end, over all their listings, is asked in place of this
-- one's chance and deposit (FM.RecordListing); where the rule has no price it lists at what they sold for
-- your: your own number is a pick at any chance, so where the rule has no price it lists at the row's (FRV-188). So does a
-- pick the market does not pay for (L.why stays "pays"): why it is none is then said of that price
function FM.PickListing(c, row, b, n, cost, new, at, your)
    local set = c.set or EMPTY
    local keep = c.hours or set.hours or set.was and set.was.listHours
    local L = FM.PickLength(row, n, b.listed, cost, { hours = keep, at = at, later = at ~= nil })
    if c.kind == "craft" then L = FM.RecordListing(L, row, n, b.listed, cost, PP.Record(row.key), { hours = keep, at = at }) end
    if L.why == "pays" or L.why and your then
        local why = not your and L.why or nil
        L = FM.PickLength(row, n, b.listed, cost, { hours = keep, at = row.listAt or row.sell })
        L.why = why
    end
    local net = L.price * (1 - AH_CUT)
    if not (keep or L.why or L.rec) and L.hours ~= 2 and b.halved and n > b.halved then
        if net - cost < b.dep8 then
            local short = FM.PickLength(row, n, b.listed, cost, { hours = 2, at = at, later = at ~= nil })
            if short.hours == 2 and not short.why then L = short end
        elseif new and net - new < b.dep8 and not b.toHalf then
            L.half = b.halved
        end
    end
    -- the deposit its Room lines hold the margin against: of its length, or the 8h one where only that is over the margin
    if b.eco == ECO_HALF then b.dep = b.m < L.dep and L.dep or b.dep8 end
    b.hours = L.hours
    return L
end

-- How many units one listing of a pick has (FRV-103: of 8h, and a 2h one takes the same, FRV-830), what you hold included (the
-- pick makes or buys only the
-- rest), what you list already off. m = the margin of a unit that sells (after the cut), dep = its 8h deposit
-- (Deposit8), room = Room's. Returns b = { batch (floor(cap - listed)), cap, base, source ("proven" | "first"), eco
-- (0.5 | 1 | 2), limit (what set the cap: "base" | "room" | "first" | "most"), most, listed, own (OwnRecord), b8 (the
-- buyers of 8h), firstBy (an item's first batch: which bound set it, "most" | "buyers" | "one" | "flip", FRV-956), faster (a proven
-- item's that ran out, when more than x GROW: "twice" | "half" of its buyers of 8h, FRV-956), m, dep,
-- dep8, commodity, key }, or nil and why the item is no pick. any: an amount you set (FRV-188, review round 3 of PR 90):
-- without sales known a batch of none (source "none"), so your number does not end there. cost, at: what a unit costs and a
-- wait's target (FRV-830; none for a flip, which lists for 8h): dep is then the deposit of the length the whole batch would go
-- up for (FM.PickLength),
-- and halved the batch half of it would be, when only the 2h deposit is under the margin. flip: units of a flip, sized as
-- the flip rule sizes its one listing (FLIP.BATCH: half an item's buyers of 8h), not as a first batch, a test of the item
local function Batch(row, d, m, dep, room, any, cost, at, flip)
    local own = OwnRecord(row.key)
    local B = (d.perDay and d.trusted) and d.perDay or nil
    local b = { own = own, b8 = B and B * LISTING_HOURS / 24, m = m, dep = dep, dep8 = dep, commodity = d.commodity, key = row.key }
    if own.proven > 0 then
        b.source = "proven"
        b.base = own.proven * (own.ranOut and GROW or HOLD)
        if own.ranOut and b.b8 and not d.commodity then
            -- an item still far under its buyers: twice what sold, at most half the buyers of 8h (FRV-956)
            local twice, half = own.proven * FIRST_ITEM.TWICE, FIRST_ITEM.SHARE * b.b8
            local faster = math_min(twice, half)
            if faster > b.base then b.base, b.faster = faster, twice <= half and "twice" or "half" end
        end
    elseif b.b8 and d.commodity then
        b.source = "first"
        b.base = FIRST_COMMODITY_SHARE * b.b8
    elseif b.b8 then
        -- an item: its buyers of 8h, at most 10 and at least 1 (FRV-956)
        b.source = "first"
        local listing = flip and FM.FLIP.BATCH.item * b.b8 or 0
        if listing > FIRST_ITEM.MOST then
            b.base, b.firstBy = listing, "flip"
        elseif b.b8 >= FIRST_ITEM.MOST then
            b.base, b.firstBy = FIRST_ITEM.MOST, "most"
        elseif b.b8 >= 1 then
            b.base, b.firstBy = b.b8, "buyers"
        else
            b.base, b.firstBy = 1, "one"
        end
    elseif any then
        b.source, b.base, b.b8 = "none", 0, 0
    else
        return nil, "too few scans with sales of it yet (needs 3 intervals with buys)"
    end
    b.most = d.commodity and COMMODITY_LIMIT or ITEM_LIMIT
    b.listed = Yours(row.key)
    -- the batch with that factor, its cap and what set it
    local function Units(eco)
        local cap, limit = b.base * eco, "base"
        if room.cap < cap then cap, limit = room.cap, "room" end
        if b.source == "first" and d.commodity and room.firstCap < cap then cap, limit = room.firstCap, "first" end
        if b.most < cap then cap, limit = b.most, "most" end
        return math_max(0, math_floor(cap - b.listed + 1e-9)), cap, limit
    end
    if cost then b.dep = FM.PickLength(row, math_max(1, (Units(1))), b.listed, cost, { at = at, later = at ~= nil }).dep end
    b.eco = 1
    if m < b.dep then
        b.eco = ECO_HALF
    elseif m < dep then
        b.halved = not any and Units(ECO_HALF) or nil
    elseif d.commodity and m >= ECO_DEPOSITS * dep then
        b.eco = ECO_TWICE
    end
    b.batch, b.cap, b.limit = Units(b.eco)
    return b
end

-- That a craft lists fewer units than its batch, for the Profit's % (b.fewer, FRV-957): "24 of the 91 units: more are expected to
-- bring under your minimum profit per item (10% = 3s 36c a unit), the unsold ones and their deposits counted"
local function FewerText(fewer)
    return string_format("%s of the %s units: more are expected to bring under your minimum profit per item (%d%% = %s a unit), "
        .. "the unsold ones and their deposits counted", Count(fewer.units), Count(fewer.whole), fewer.pct, M(fewer.needs))
end

-- What set a batch's cap, in words: "one listing sells 55 (1.25 x the 44 you sold within 8h)", "a first batch is 3
-- (6% of the 50 buyers of 8h)", "the cap is 11 (25% of C/24h 43)"; fewer crafts than that for the Profit's % (b.fewer,
-- FRV-957): FewerText
local function CapText(b, room)
    if b.fewer then
        return FewerText(b.fewer)
    elseif b.limit == "room" then
        return string_format("the cap is %s (%d%% of C/24h %s%s)", Units(b.cap), room.pct, Count(room.circ),
            room.own and " by your own sales" or "")
    elseif b.limit == "first" then
        return string_format("a first batch is %s (%d%% of C/24h %s)", Units(b.cap), room.firstPct, Count(room.circ))
    elseif b.limit == "most" then
        return string_format("one pick lists at most %d", b.most)
    end
    local eco = (b.eco == ECO_HALF and ", half: the margin is under the deposit")
        or (b.eco == ECO_TWICE and ", twice: the margin is 4 deposits or more") or ""
    if b.source == "none" then return "no sales of it known: none (your number decides)" end
    if b.faster == "half" then
        -- FRV-956: more than x 1.25, less than twice what sold
        return string_format("one listing sells %s (half of the %s buyers of 8h, you sold %s within 8h%s)", Units(b.cap),
            Count(b.b8), Units(b.own.proven), eco)
    elseif b.source == "proven" then
        return string_format("one listing sells %s (%s x the %s you sold within 8h%s)", Units(b.cap),
            Factor(b.faster and FIRST_ITEM.TWICE or b.own.ranOut and GROW or HOLD), Units(b.own.proven), eco)
    elseif b.commodity then
        return string_format("a first batch is %s (6%% of the %s buyers of 8h%s)", Units(b.cap), Count(b.b8), eco)
    elseif b.firstBy == "flip" then
        return string_format("one listing of a flip is %s (half of the %s buyers of 8h%s)", Units(b.cap), Count(b.b8), eco)
    elseif b.firstBy == "buyers" then
        return string_format("a first batch is %s (the buyers of 8h%s)", Units(b.cap), eco)
    elseif b.firstBy == "one" then
        return string_format("a first batch is %s (at least 1: the buyers of 8h are fewer%s)", Units(b.cap), eco)
    end
    return string_format("a first batch is %s (at most %d until you sold some%s)", Units(b.cap), FIRST_ITEM.MOST, eco)
end

-- Why a batch is no pick: under one craft or one unit, by itself or after what you list ("you list 70 already: one
-- listing sells 55 (1.25 x the 44 you sold within 8h)"); need = one craft's units, or 1
local function BatchShort(b, room, need)
    local craft = need > 1 and string_format(", one craft makes %d", need) or ""
    if b.listed > 0 and b.cap >= need then
        return string_format("you list %s already (%s): %s%s", Count(b.listed), ListingSeen(b.key, b.listed),
            CapText(b, room), craft)
    end
    return CapText(b, room) .. craft
end

-- The tooltip's account of the batch and the room on the AH (FRV-103): where the batch comes from (your proven
-- listing or a first batch), the margin against the deposit, then "C/24h 43, cap 11 (25%), you list 0 -> make 11"
-- and how "you list" is known
local function RoomLines(list, row, room, b, verb, n)
    list[#list + 1] = { "h", "Room on the AH", "room" } -- its id in Settings > Tooltips (FRV-546)
    local own = b.own
    if b.source == "none" then
        -- an amount you set on an item without sales known (FRV-188): the formula has no batch, your number is the batch
        list[#list + 1] = { "n", "No sales of it known yet: the formula has no batch, the number you set is the listing.", WHITE }
    elseif b.source == "proven" then
        -- why it grew by more than x 1.25 (FRV-956)
        local by = "x " .. Factor(b.faster and FIRST_ITEM.TWICE or own.ranOut and GROW or HOLD)
        if b.faster == "twice" then
            by = string_format("%s: still under half of the %s buyers of 8h", by, Count(b.b8))
        elseif b.faster == "half" then
            by = string_format("half of the %s buyers of 8h", Count(b.b8))
        end
        list[#list + 1] = { "n", string_format("Proven: %s sold within 8h (%s), %s: one listing %s (%s)", Units(own.proven),
            own.at and (FM.FormatDate(FM.EPOCH + own.at * 60, true) .. date(" %H:%M", FM.EPOCH + own.at * 60)) or "?",
            own.ranOut and "your units ran out" or "units were left", Units(b.base), by), WHITE }
    elseif b.commodity then
        list[#list + 1] = { "n", string_format("No sales of your own yet: a first batch, 6%% of the %s buyers of 8h = %s",
            Count(b.b8), Units(b.base)), WHITE }
    elseif b.firstBy == "flip" then
        list[#list + 1] = { "n", string_format("No sales of your own yet: one listing of a flip, half of the %s buyers of 8h = %s",
            Count(b.b8), Units(b.base)), WHITE }
    elseif b.firstBy == "buyers" then
        list[#list + 1] = { "n", string_format("No sales of your own yet: a first batch, the buyers of 8h = %s; more once it ran out",
            Units(b.base)), WHITE }
    elseif b.firstBy == "one" then
        list[#list + 1] = { "n", "No sales of your own yet: a first batch of 1 (the buyers of 8h are under one)", WHITE }
    else
        list[#list + 1] = { "n", string_format("No sales of your own yet: at most %d for a first batch (%s buyers of 8h); more once it ran out",
            FIRST_ITEM.MOST, Count(b.b8)), WHITE }
    end
    if b.eco == ECO_HALF then
        list[#list + 1] = { "n", string_format("Margin %s under the %sdeposit %s: half, %s", M(b.m),
            b.hours == 2 and b.dep == b.dep8 and "8h " or "", M(b.dep), Units(b.base * b.eco)), WHITE }
    elseif b.eco == ECO_TWICE then
        list[#list + 1] = { "n", string_format("Margin %s is %s %sdeposits (%s): twice, %s", M(b.m),
            Count(b.dep8 > 0 and b.m / b.dep8 or 0), b.hours == 2 and "8h " or "", M(b.dep8), Units(b.base * b.eco)), WHITE }
    elseif b.toHalf then
        list[#list + 1] = { "n", string_format("Margin %s of a new one under the 8h deposit %s: new ones only up to half, %s", M(b.m),
            M(b.dep8), Count(b.toHalf)), WHITE }
    end
    if b.fewer then list[#list + 1] = { "n", string_format("%s; these bring %s", FewerText(b.fewer), M(b.fewer.brings)), WHITE } end
    local limit = ""
    if b.limit == "first" then
        limit = string_format(", a first batch at most %d%% of C/24h (%s)", room.firstPct, Units(room.firstCap))
    elseif b.limit == "most" then
        limit = string_format(", at most %d per pick", b.most)
    end
    list[#list + 1] = { "n", string_format("C/24h %s%s, cap %s (%d%%)%s, you list %s -> %s %s", Count(room.circ),
        room.own and " (your own sales: the AH's are not known yet)" or row.soldWide and " (3 day rate)" or "",
        Count(room.cap), room.pct, limit, Count(b.listed), verb, Count(n)), WHITE }
    local note, color = ListingNote(row.key, b.listed)
    list[#list + 1] = { "n", note, color, seen = b.listed } -- (seen: it names an age, written anew for a pick that is kept)
end

-- Buyers per day of an item for the stock check: the market's, or your own pace without them (over the time you had
-- it listed, FRV-638: until 1.169 over 3 days, so 65 boots of others were 97 days of stock an hour after you sold two)
local function BuyersPerDay(d, b)
    return d.perDay or b.own.pace or 0
end

-- What you own of an item, once per pass: { all (bags, bank and mail, your other characters' too), sellable (not
-- soulbound), sellable in bags, all in bags, all in your mail, sellable in your mail, all on your other characters,
-- sellable on them, the list of them (FM.OtherCharsStock: { char, all, free, ... }, the most first) }. What waits in
-- your mail is yours (FRV-309, FM.InMail): the mailbox as last seen and your AH purchases since, so a plan made after
-- you bought a pick's materials holds them and does not spend the gold they cost again. What your other characters
-- hold is yours too while "Count my other characters" is on (FRV-11): their materials are used after your own and
-- before anything is bought, their units for sale count with yours (their soulbound units never)
-- Whose stock a pick uses (FRV-622, "Stock of all characters" of Picks' filters): unchecked (P.ownStock) only the stock
-- of the character that crafts it (P.holder, nil: the logged-in one; set for each candidate and pick by
-- FM.PicksHolder); another character's units of an item are then an entry of their own in P.owned, P.stockLeft and
-- P.taken (FM.PicksStockKey). Checked: everyone's are one stock, the crafter's own first
function FM.PicksHolder(char)
    PP.P.holder = PP.P.ownStock and char ~= nil and char ~= PP.P.me and char or nil
end

-- What a candidate's pick has done since the plan before (P.carry, FRV-104): only for the character it was made by (FRV-892)
function FM.PicksCarry(c)
    local carry = PP.P.carry and PP.P.carry[c.row.key]
    return carry and carry.char == FM.CraftOtherChar(c.row.craft) and carry or nil
end

function FM.PicksStockKey(key)
    return PP.P.holder and (key .. "@" .. PP.P.holder) or key
end

local function OwnedOf(key)
    local sk = FM.PicksStockKey(key)
    if PP.P.asked then PP.P.asked[sk] = true end
    local o = PP.P.owned[sk]
    if not o and PP.P.holder then
        -- another character's units alone (no purchase of yours is in them)
        for _, c in ipairs(FM.OtherCharsStock and FM.OtherCharsStock(key) or EMPTY) do
            if c.char == PP.P.holder then o = { c.all or 0, c.free or 0, nil, nil, 0, 0, c.all or 0, c.free or 0, { c } } end
        end
        o = o or { 0, 0, nil, nil, 0, 0, 0, 0, EMPTY }
        PP.P.owned[sk] = o
    end
    if not o then
        local all, sellable, bagSellable, bagAll = FM.Owned(key)
        local mail, mailSellable = 0, 0
        if FM.InMail then mail, mailSellable = FM.InMail(key) end
        mail, mailSellable = mail or 0, mailSellable or 0
        local chars, charsAll, charsFree = EMPTY, 0, 0
        if FM.OtherCharsStock and not PP.P.ownStock then chars, charsAll, charsFree = FM.OtherCharsStock(key) end
        charsAll, charsFree = tonumber(charsAll) or 0, tonumber(charsFree) or 0
        o = { (all or 0) + mail + charsAll, (sellable or 0) + mailSellable + charsFree, bagSellable, bagAll, mail,
            mailSellable, charsAll, charsFree, chars or EMPTY }
        -- a plan made again after an edit (FM.ReplanPicks, P.asOf = its plan's time, FRV-188) reads an item its plan
        -- never asked about: as of the plan too, so without what was bought of it since (those purchases count as the
        -- picks' progress, review round 4 of PR 69); the read stays with the plan (P.owned is the plan's pickOwned then),
        -- the same at every later edit. A new plan the same, as of its pass's start (P.now, its picks' planAt): what the
        -- sniper bought while the pass ran was in this stock and came off the picks' purchases again (FRV-608). The units
        -- bought wait in the mail until taken out, then in your bags
        local asOf = PP.P.asOf or PP.P.now
        if asOf then
            -- (what the sniper bought in a vendor's place comes by mail too, FRV-1319)
            local sniped = FM.SnipedVendorSince and FM.SnipedVendorSince(key, asOf) or 0
            local bought = (FM.BoughtSince and FM.BoughtSince(key, asOf) or 0) + sniped
            if bought > 0 then
                local fromMail, fromMailSellable = math_min(bought, o[5]), math_min(bought, o[6])
                o[1], o[2] = math_max(0, o[1] - bought), math_max(0, o[2] - bought)
                o[5], o[6] = o[5] - fromMail, o[6] - fromMailSellable
                if o[3] then o[3] = math_max(0, o[3] - (bought - fromMailSellable)) end
                if o[4] then o[4] = math_max(0, o[4] - (bought - fromMail)) end
            end
            -- what a vendor sold you since is progress too (FRV-634): it went into your bags at once
            local sold = (FM.BoughtSince and FM.BoughtSince(FM.VendorKey(key), asOf) or 0) - sniped
            if sold > 0 then
                for i = 1, 4 do
                    if o[i] then o[i] = math_max(0, o[i] - sold) end
                end
            end
        end
        PP.P.owned[sk] = o
    end
    return o
end

-- Your materials: bags, bank and mail (FRV-309), used first; "Exclude stock for crafting" (FRV-90, default off) plans
-- as if all three were empty (tools you own still count)
local function StockOf(key)
    if PP.P.noStock then return 0 end
    return OwnedOf(key)[1]
end

-- Units of an item you hold that can go to the AH (soulbound ones never do): they always count (1.29, FRV-89)
local function SellableOf(key)
    return OwnedOf(key)[2]
end

-- Of those, the ones still yours to list: what earlier picks of the plan use of your stock as material is not
local function HeldOf(key)
    local held = SellableOf(key)
    if held <= 0 then return 0 end
    local left = PP.P.stockLeft[FM.PicksStockKey(key)]
    if left and not PP.P.noStock then held = held - math_max(0, StockOf(key) - left) end
    return math_max(0, held)
end

-- Where n of your units of an item are: "your bags", "your bank", "your bags and bank", "your mailbox", "your bags,
-- bank and mailbox", ... (FRV-309: what waits in your mail is named the mailbox, also a purchase still on its way);
-- units on your other characters by their names (FRV-11): "your bags and Bankalt", "Bankalt and Miner".
-- The units outside your mail count first (they need no trip to the mailbox), of those the bags' first, then your
-- mail, then your other characters, the one that holds the most first; sellable: of the units that can go to the AH.
-- Also how many of the n wait in your mail, true when all of them are a pickup (in your mail or on other characters),
-- how many are on other characters, those characters' names ("Bankalt and Miner"), where the pickup is ("the
-- mailbox", "Bankalt", "the mailbox and Bankalt") and the places of those outside your mail ("bags and bank").
-- after: the n units come after those the plan's picks take of your units (P.taken), each pick's own (FRV-337: 50
-- Heavy Leather in your bags and 90 in your mail, pick #1 uses the 50, pick #2 takes its 90 from the mailbox); true:
-- after every pick of the plan so far (a pick judged now), a number: after the picks before that rank.
-- crafter: another character's recipe (FRV-12, its key): that character's own units come first (FRV-354: it holds
-- 50, so a pick that needs 30 takes none of yours, and a later pick of yours uses your own), and the units are named
-- from its side, as its steps are done on it: its own units are "your bags" (its places as last read) and the rest,
-- the logged-in character's by its name too, are the pickup ("your bags and Miner", "take 20 Wool Cloth from
-- Miner"). yours: the crafter's units still first, named from the logged-in character's side (its tooltip)
local function StockWhere(n, key, sellable, after, crafter, yours)
    local o = OwnedOf(key)
    local all = (sellable and o[2] or o[1]) or 0
    local others = (sellable and o[8] or o[7]) or 0
    local own = math_max(0, all - others) -- yours: bags, bank and mail
    local bags = sellable and o[3] or o[4]
    local inMail = math_min(own, (sellable and o[6] or o[5]) or 0)
    local outside = own - inMail -- in your bags and bank
    -- the holders in order: your bags and bank, your mail, then your other characters, the one that holds the most first
    local holders = { { left = outside }, { left = inMail } }
    for _, c in ipairs(o[9] or EMPTY) do holders[#holders + 1] = { left = (sellable and c.free or c.all) or 0, c = c } end
    -- m units taken, those of the character who (a crafter) first, then in that order: { [holder] = units }
    local function Take(m, who)
        local got = {}
        for pass = 1, 2 do
            for i, h in ipairs(holders) do
                if m > 0 and h.left > 0 and (pass == 1) == (who ~= nil and h.c ~= nil and h.c.char == who) then
                    local x = math_min(m, h.left)
                    got[i], h.left, m = x, h.left - x, m - x
                end
            end
        end
        return got
    end
    -- the units the picks before take, each in its own order (a crafter's pick its crafter's first)
    if after then
        for _, t in ipairs(PP.P.taken[FM.PicksStockKey(key)] or EMPTY) do
            if after == true or t.rank < after then Take(t.n, t.char) end
        end
    end
    local outUsed = outside - holders[1].left -- the bags' units are the first of those outside your mail
    local got = Take(n, crafter)
    local mail = got[2] or 0
    local fromOthers = 0
    local names, onCrafter, crafterPlaces = {}, 0, nil
    for i = 3, #holders do
        local x, c = got[i] or 0, holders[i].c
        if x > 0 then
            fromOthers = fromOthers + x
            if crafter and not yours and c.char == crafter then
                onCrafter, crafterPlaces = x, c.places
            else
                names[#names + 1] = c.name or c.char
            end
        end
    end
    local rest = n - mail - fromOthers -- in your bags and bank (also units over what you hold)
    local places = {}
    if type(bags) ~= "number" then
        -- nothing tells the bags from the bank
        if rest > 0 then places[1], places[2] = "bags", "bank" end
    else
        local inBags = math_min(math_max(0, bags), outside)
        local fromBags = math_max(0, math_min(inBags, outUsed + (got[1] or 0)) - outUsed)
        if fromBags > 0 then places[#places + 1] = "bags" end
        if rest - fromBags > 0 then places[#places + 1] = "bank" end
    end
    local outsideText = table_concat(places, " and ")
    if mail > 0 then places[#places + 1] = "mailbox" end
    if not places[1] and fromOthers <= 0 then places[1], places[2] = "bags", "bank" end
    local ownPlaces = #places
    if fromOthers > 0 and not names[1] and onCrafter < fromOthers then names[1] = "your other characters" end
    if crafter and not yours then
        -- from the crafter's side: its places, then the logged-in character (its bags, bank and mail) and the others
        local holding, mine = {}, n - fromOthers
        if mine > 0 then holding[1] = FM.PlayerName() end
        for _, name in ipairs(names) do holding[#holding + 1] = name end
        local its = {}
        if onCrafter > 0 then
            for _, place in ipairs({ "bags", "bank", "mailbox" }) do
                if ((crafterPlaces or EMPTY)[place] or 0) > 0 then its[#its + 1] = place end
            end
            if not its[1] then its[1] = "bags" end
        end
        local list = {}
        for _, place in ipairs(its) do list[#list + 1] = place end
        for _, name in ipairs(holding) do list[#list + 1] = name end
        local text = list[#list] or "your bags"
        if #list > 1 then text = table_concat(list, ", ", 1, #list - 1) .. " and " .. text end
        if its[1] then text = "your " .. text end
        local away = n - onCrafter
        local who = #holding > 1 and (table_concat(holding, ", ", 1, #holding - 1) .. " and " .. holding[#holding]) or holding[1]
        return text, 0, away > 0 and onCrafter <= 0, away, who, who, outsideText
    end
    for _, name in ipairs(names) do places[#places + 1] = name end
    local text = places[#places]
    if #places > 1 then text = table_concat(places, ", ", 1, #places - 1) .. " and " .. text end
    if ownPlaces > 0 then text = "your " .. text end
    local function Join(list)
        if #list <= 1 then return list[1] end
        return table_concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
    end
    local pickup = {}
    if mail > 0 then pickup[1] = "the mailbox" end
    for _, name in ipairs(names) do pickup[#pickup + 1] = name end
    local pickupOnly = mail + fromOthers > 0 and mail + fromOthers >= n
    return text, mail, pickupOnly, fromOthers, Join(names), Join(pickup), outsideText
end

-- Your materials the plan uses, the most first: { key, n } (not the spare units of its own crafts)
local function FromStock(trial)
    local list, fromMade = {}, trial.fromMade or EMPTY
    for key, n in pairs(trial.stock or EMPTY) do
        local own = n - (fromMade[key] or 0)
        if own > 0 then list[#list + 1] = { key = key, n = own } end
    end
    table_sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    return list
end

-- The plan picks that take your units of an item (P.taken, FRV-98): "pick #2", "picks #1, #2"
local function TakenBy(key)
    local taken = PP.P.taken[FM.PicksStockKey(key)]
    if not taken or not taken[1] then return nil end
    local ranks = {}
    for i, t in ipairs(taken) do ranks[i] = "#" .. t.rank end
    return (#ranks > 1 and "picks " or "pick ") .. table_concat(ranks, ", ")
end

-- The use step: "use 9 Heavy Leather from your bags (+1 more)", "use 216 Rugged Leather from your bags, bank and
-- mailbox" (the tooltip's material lines name each). mode true: the pickup step instead (FRV-309), of the materials whose
-- units wait only in your mail (in the mailbox, or bought on the AH and on their way): "take 90 Warbear Leather from the
-- mailbox (+1 more)", where the plan would otherwise buy them again. mode "mail": the units your other characters hold
-- (FRV-11, with "Stock of all characters"), who mails them to whom (FRV-622): "mail 30 Thick Leather from Bankalt to
-- Miner". A plan pick's units come after those the picks before it use (FRV-337).
-- crafter: another character's recipe, named from its side (FRV-12, StockWhere).
-- marked: a pick out of scope, judged before the plan took your units (FRV-133): " (used by pick #2)" when the plan's
-- picks leave fewer of them than it uses
local function UseStep(trial, marked, mode, crafter)
    local list = {}
    for _, e in ipairs(FromStock(trial)) do
        local _, _, _, away, names = StockWhere(e.n, e.key, nil, not marked, crafter)
        if mode == "mail" then
            if away > 0 then list[#list + 1] = { key = e.key, n = away, where = names } end
        elseif e.n > away then
            -- the crafter's own units, which StockWhere takes first
            local where, _, pickupOnly, _, _, pickup = StockWhere(e.n - away, e.key, nil, not marked, crafter)
            if (not pickupOnly) == (not mode) then
                list[#list + 1] = { key = e.key, n = e.n - away, where = mode and pickup or where }
            end
        end
    end
    table_sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    local first = list[1]
    if not first then return nil end
    local by = marked and (PP.P.stockLeft[FM.PicksStockKey(first.key)] or StockOf(first.key)) < first.n and TakenBy(first.key)
    local text = string_format(mode == "mail" and "mail %s %s from %s" or mode and "take %s %s from %s" or "use %s %s from %s",
        Count(first.n), Name(first.key), first.where)
    if mode == "mail" then text = text .. " to " .. tostring(crafter or FM.PlayerName()) end
    return text
        .. (by and (" (used by " .. by .. ")") or "")
        .. (#list > 1 and string_format(" (+%d more)", #list - 1) or "")
end

-- The steps that name your units, written again for a pick out of scope (marked, UseStep); a function of FM, as the main
-- chunk was at Lua 5.1's 200 locals until FRV-1069
function FM.PickRemark(p)
    if not (p.trial and p.steps) then return end
    FM.PicksHolder(p.char)
    if p.useStep then p.steps[p.useStep] = UseStep(p.trial, true, nil, p.char) or p.steps[p.useStep] end
    if p.takeStep then p.steps[p.takeStep] = UseStep(p.trial, true, true, p.char) or p.steps[p.takeStep] end
    if p.mailStep then p.steps[p.mailStep] = UseStep(p.trial, true, "mail", p.char) or p.steps[p.mailStep] end
end

-- Handed on to the files after this one
PP.Earns, PP.UnderProfit, PP.ItemCount, PP.Ladder, PP.OthersListed = Earns, UnderProfit, ItemCount, Ladder, OthersListed
PP.NearMin, PP.DepositShares, PP.Yours, PP.Room, PP.ListingNote = NearMin, DepositShares, Yours, Room, ListingNote
PP.Deposit8, PP.ListingExpected, PP.Demand, PP.Units, PP.Batch = Deposit8, ListingExpected, Demand, Units, Batch
PP.BatchShort, PP.RoomLines, PP.BuyersPerDay, PP.OwnedOf = BatchShort, RoomLines, BuyersPerDay, OwnedOf
PP.StockOf, PP.SellableOf, PP.HeldOf, PP.StockWhere, PP.UseStep = StockOf, SellableOf, HeldOf, StockWhere, UseStep
