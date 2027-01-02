local _, FM = ...

-- What a pass reads of an item, in one parse of its records, and what is made of it: the flip row, judged on the AH
-- searches since the snapshot too, and a row's lost deposit
local TC = FM.TradeCalc

local type = type
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_format = string.format

local AH_CUT, Minutes, RefOf, NewestPrice = TC.AH_CUT, TC.Minutes, TC.RefOf, TC.NewestPrice
local AddLostDeposit, SoldLatest = TC.AddLostDeposit, TC.SoldLatest
local DayOf, DayLows, DayAverages, UsualOf, UsualPrice = TC.DayOf, TC.DayLows, TC.DayAverages, TC.UsualOf, TC.UsualPrice
local HistoryOf = TC.HistoryOf
local FLIP, DemandOf, FlipItem = TC.FLIP, TC.DemandOf, TC.FlipItem

-- The pass that runs, for its one parse per item (Reading): { now, nowMinutes, view, hours (tableMatRefHours), items =
-- [key] = its numbers, key / d / records = the item the flips parsed last }; nil between passes
TC.reader = nil

---------------------------------------------------------------- what the Items tab's pass needs of the same records (FRV-869)
-- The Items pass runs after the trade pass and asks the same records for its usual price, its sales rate, when the item was
-- last seen and what confirms its price. So whoever parses an item's records in a trade pass notes these few numbers, and
-- FM.NotedNumbers hands them out as long as they are what a parse now would give. It is the place for any later reader of
-- an item's records between passes. Kept: 14 values an item (about 2 MB for 7,500), until the Items pass is through
-- (FM.DropNotes) or another snapshot, realm or Market Data comes; nothing while the Items tab has its numbers already
local notes = { items = {} } -- r, t, pack: the realm's data, its snapshot and the Market Data they are of

-- The first local day a record of these counts on in a usual price, nil without records
local function FirstDay(records, foldDay)
    local minutes = records[1] and FM.Dec(string_sub(records[1][1], 2))
    if not minutes then return nil end
    local day, foldsTo = TC.ScanDay(minutes, foldDay)
    return foldsTo and math_min(day, foldsTo) or day
end

-- When the newest record with a price saw the item, nil without one
function FM.RecordsSeen(records)
    for i = #records, 1, -1 do
        local price = FM.Dec(records[i][2])
        if price and price > 0 then return FM.Unstamp(string_sub(records[i][1], 2)) end
    end
    return nil
end

-- Notes an item's numbers of the pass that runs; e: Reading's, when it has the usual price and the sales rate
local function Note(key, item, records, e)
    local pr = TC.reader
    if not (pr and pr.notes and item) then return end
    local r, t = FM.R(), pr.view.t
    if notes.r ~= r or notes.t ~= t or notes.pack ~= FM.pack then notes = { r = r, t = t, pack = FM.pack, items = {} } end
    local usual, usualDays, sold12, soldWide, changes
    if e then
        usual, usualDays, sold12, soldWide, changes = e.usual, e.usualDays, e.sold12, e.soldWide, e.soldUntil
    else
        local _
        usual, _, _, usualDays = UsualPrice(key, pr.now, records)
        sold12, soldWide, _, changes = SoldLatest(key, pr.nowMinutes, records)
    end
    local min, minT = FM.ConfirmingMin(records, t)
    local foldDay = TC.FoldDay()
    notes.items[key] = { item.d or false, item.r or false, DayOf(pr.now), foldDay, pr.nowMinutes, changes, usual or false,
        usualDays or false, sold12 or false, soldWide, FM.RecordsSeen(records) or false, FirstDay(records, foldDay) or false,
        min or false, minT or false }
end

-- The numbers noted of an item, when a parse of its records at now would give the same: { usual, usualDays, sold12,
-- soldWide (SoldLatest), seen (FM.RecordsSeen), firstDay (the first local day its records count on, nil without any), known
-- (for FM.FreshUnitPrice) }; nil when they are of another snapshot, day or data, or the sales rate's window has moved on
-- past a record since
function FM.NotedNumbers(key, now)
    local e, r = notes.items[key], FM.R()
    if not e or notes.r ~= r or notes.t ~= (r.last and r.last.t) or notes.pack ~= FM.pack then return nil end
    local item, minutes = r.items[key], Minutes(now)
    if not item or e[1] ~= (item.d or false) or e[2] ~= (item.r or false) then return nil end
    if e[3] ~= DayOf(now) or e[4] ~= TC.FoldDay() or minutes < e[5] or minutes >= e[6] then return nil end
    return { usual = e[7] or nil, usualDays = e[8] or nil, sold12 = e[9] or nil, soldWide = e[10], seen = e[11] or nil,
        firstDay = e[12] or nil, known = { at = notes.t, min = e[13] or nil, t = e[14] or nil } }
end

-- The Items pass has read every item: nobody needs them any more
function FM.DropNotes()
    notes = { items = {} }
end

-- The signals of the items of one snapshot (review round 1 of PR 102): the trade pass runs again after a post, a bag
-- change or an AH search, and an item's records change only with a scan or a feed import. So its signals are kept while
-- the snapshot and its record and rollup strings are the same, and they are those of the snapshot's moment (as
-- FRV-137's backtest read them), not of the pass's
local flipSignals = { t = nil, pack = nil, items = {} } -- (pack: the Market Data in use, FRV-817)
local function FlipSignalsOf(key, t, p, records)
    if flipSignals.t ~= t or flipSignals.pack ~= FM.pack then flipSignals.t, flipSignals.pack, flipSignals.items = t, FM.pack, {} end
    local item = FM.R().items[key]
    local d, rolls = item and item.d, item and item.r
    local e = flipSignals.items[key]
    if e and e.d == d and e.r == rolls then return e.st end
    records = records or FM.DetailRecords(item)
    if TC.reader then
        TC.reader.key, TC.reader.d, TC.reader.records = key, d, records -- a row of it reads them again (Reading)
        if not TC.reader.items[key] then Note(key, item, records) end
    end
    local st = FM.FlipSignals(key, t, p, records)
    flipSignals.items[key] = { d = d, r = rolls, st = st }
    return st
end

---------------------------------------------------------------- one parse per item and pass (FRV-566)
-- Most of a pass's work was parsing the same records again: an item's reference price, its last and its usual price, its
-- two sales rates, its buyers and its flip signals each read them on their own. Now the first step that needs one of
-- them parses the records and works out all of them; the steps after it find the numbers. Only the numbers are kept, and
-- only while the pass runs (the records of 7,800 items as tables would be hundreds of MB), besides the records of the
-- one item the flips parsed last, whose row asks for the rest

-- The numbers of an item in the pass that runs: { ref (RefOf, false: none), last (NewestPrice, false), usual
-- (UsualPrice, false), usualDays (the days it comes from), days (DayAverages), sales (DayLows'), history (HistoryOf), sold12, soldWide
-- (SoldLatest), demand (DemandOf), flow (an item's sold one by one: its buyers and answers of 7 days, for its Confidence,
-- trade/Confidence.lua) }, its flip signals kept with FlipSignalsOf; nil between passes. endT, hours: the snapshot's time and the window of the reference price asked for, nil too when they
-- are not the pass's. An item whose records change while the pass runs is read again. "Past 3 days" after scans the pass
-- never saw (Backfill) reads whole records once more
local function Reading(key, endT, hours)
    local pr = TC.reader
    if not pr or (endT and endT ~= pr.view.t) or (hours and hours ~= pr.hours) then return nil end
    local item = FM.R().items[key]
    local d, rolls = item and item.d, item and item.r
    local e = pr.items[key]
    if e and e.d == d and e.r == rolls then return e end
    local records = pr.key == key and pr.d == d and pr.records or FM.DetailRecords(item)
    e = { d = d, r = rolls }
    e.last = NewestPrice(records, key) or false
    local lows = DayLows(key, pr.now, records)
    local usual, _, _, usualDays = UsualOf(lows)
    e.ref = false
    if pr.hours > 0 then
        -- bounded by the usual price of the snapshot's day, as FM.MaterialRef reads it between passes
        local then_ = usual
        if DayOf(pr.view.t) ~= lows.today then then_ = UsualPrice(key, pr.view.t, records) end
        e.ref = RefOf(key, pr.view.t, pr.hours, records, then_) or false
    end
    e.usual, e.usualDays = usual or false, usualDays
    e.days, e.sales = DayAverages(lows), lows.sales
    e.history = HistoryOf(e.days, usual, lows.today)
    local _
    e.sold12, e.soldWide, _, e.soldUntil = SoldLatest(key, pr.nowMinutes, records)
    e.demand = DemandOf(records, pr.nowMinutes, key)
    if TC.FlowOf and not (FM.ItemStacks and FM.ItemStacks(key)) then e.flow = { TC.FlowOf(key, records, pr.nowMinutes) } end
    pr.items[key] = e
    Note(key, item, records, e)
    local p = pr.view.Get(key)
    if FlipItem(key, p) then FlipSignalsOf(key, pr.view.t, p, records) end
    return e
end

-- What the buyers of an item took and how it was listed (DemandOf): the pass's when one at this minute runs, else read
-- now (Picks' Demand, Learn's days to pay back)
function FM.ItemDemand(key, nowMinutes)
    local e = TC.reader and TC.reader.nowMinutes == nowMinutes and Reading(key)
    return e and e.demand or DemandOf(FM.DetailRecords(FM.R().items[key]), nowMinutes, key)
end

-- The usual price of an item at now and the days it comes from (UsualPrice's first and 4th value): the pass's when that
-- is the one running
local function UsualNow(key, now)
    local e = TC.reader and TC.reader.now == now and Reading(key)
    if e then return e.usual or nil, e.usualDays end
    local usual, _, _, days = FM.UsualPrice(key, now)
    return usual, days
end
FM.UsualNow = UsualNow

-- What the price of an item at now is judged by (FM.JudgedPrice): its usual price, the days that comes from, its history
-- and the units bought in the last 8 hours; the pass's numbers when that is the one running
local function JudgedBy(key, now)
    local e = TC.reader and TC.reader.now == now and Reading(key)
    if e then return e.usual or nil, e.usualDays, e.history, e.demand.buyers.last8 end
    local records = FM.DetailRecords(FM.R().items[key])
    local lows = DayLows(key, now, records)
    local usual, _, _, days = UsualOf(lows)
    return usual, days, HistoryOf(DayAverages(lows), usual, lows.today), FM.Buyers(records, Minutes(now)).last8
end

-- An item's average cheapest price on each of the 7 days before today that has one (DayAverages) at now, { [FM.UsualDay]
-- = copper }: the pass's when that is the one running
function FM.DayPrices(key, now)
    local e = TC.reader and TC.reader.now == now and Reading(key)
    if e then return e.days end
    return DayAverages(DayLows(key, now))
end

-- What buyers paid for an item on those days (DayLows' sales, FRV-1291: the weighted week of a recipe), nil without a sale
function FM.DaySales(key, now)
    local e = TC.reader and TC.reader.now == now and Reading(key)
    if e then return e.sales end
    return DayLows(key, now).sales
end

-- How a flip of an item is listed (FRV-1025), for the flip rule (st.list of FM.FlipRule): as Picks lists it (FM.PickLength) and
-- Selling the units once they are yours, at the price rule's price for 8h (FM.ConfidencePrices, trade/Confidence.lua: never under
-- what a unit cost) among the listings of others that stay after the buy, with its Confidence. st = its signals. o: listed = your
-- units on the AH (nil: those known), markets = { [key] = FM.ConfidenceMarket's } to look in and to keep it in.
-- Returns the function (units, the cost of one, the listings that stay, the rule's own price, any) -> the price, its Confidence,
-- why the rule has none ("fair", "pays" or "mark": the price is then the one that came closest; with any, an amount you set, the flip
-- rule's own) and its line
function FM.FlipLister(key, now, st, o)
    local markets = o and o.markets or {}
    return function(units, cost, stay, own, any)
        local market = markets[key] or FM.ConfidenceMarket(key, now)
        markets[key] = market
        -- (what the signals know of its usual price, where the item's days tell none)
        local usual = FM.FlipUsual(st)
        if market.commodity then market.median = market.median or usual else market.usual = market.usual or usual end
        local eight = FM.Deposit and FM.Deposit(key, 1, 2)
        eight = type(eight) == "number" and eight or FLIP.DEPOSIT_SHARE * own
        local two = FM.Deposit and FM.Deposit(key, units, 1)
        local opts = { market = market, listed = o and o.listed, cost = cost, floor = cost / (1 - AH_CUT), ladder = stay,
            deposits = { [2] = type(two) == "number" and two / units or eight / 4, [8] = eight } }
        local lines = FM.ConfidencePrices(key, units, opts, 8)
        local line = lines and lines[8]
        if line and line.price then return line.price, line.chance, nil, line end
        if line and not any then return line.i.price, line.chance, line.why, line end
        local chance, parts, i = FM.Confidence(key, own, units, 8, opts)
        return own, chance, nil, { hours = 8, price = own, chance = chance, parts = parts, i = i }
    end
end

-- A row of the Flip tab: the flip rule on the item's whole ladder (FM.FlipOf: FM.FlipRule, and never an item vendors
-- sell, FRV-233), with the signals of its records. t = the snapshot's time (how old the prices are). any: a flip whose
-- amount you set (FRV-188, review round 2 of PR 90): its row also where the market's gates (usual price under 20c, few
-- buyers, stock, the batch, a fresh dip) leave none, which only the tab leaves out. ladder, live: the listings it is
-- judged on and the AH search they came from (FM.FlipLadder, FRV-390; nil: the snapshot's): its prices are of that
-- search's time (row.t; row.live), the signals stay the snapshot's.
-- The second value: why vendors took the flip (FM.FlipOf), for the "Not in the picks" reason; the third: why its listing
-- makes it none (no fair chance to sell, no expected profit; FRV-1025), for the same
local function FlipRow(key, p, now, t, any, ladder, live)
    local st = FlipSignalsOf(key, t or now, p)
    st.floor, st.list = FM.MinListPrice(key, p), FM.FlipLister(key, now, st)
    local f, vendorWhy, under, why, unfair = FM.FlipOf(key, ladder or p.ladder, st, any and { any = true } or nil)
    st.list = nil -- (the signals are kept, what the item's market was read into is not)
    if not f then return nil, vendorWhy, unfair and why or nil end
    f.key, f.st, f.t = key, st, live and live.t or t
    f.live = live and live.t or nil
    f.strategy = FLIP.NAME[f.kind]
    f.usual, f.u72, f.u7d, f.today = f.U, st.u72, st.u7d, st.today
    f.usualDays = f.U == st.u7d and st.u7dDays or nil -- (for its tooltip; the 72h median counts no days)
    f.weekDays = st.u7dDays -- (for Picks' wait with units you hold, FM.UsualFullWeek: also when the 72h median is lower)
    f.buyers, f.qty, f.own, f.under = st.buyers, p.qty, p.own, under
    -- On AH from the search: its units of others and yours
    if live and not live.partial then
        f.qty, f.own = (tonumber(live.qty) or 0) + (tonumber(live.own) or 0), tonumber(live.own) or 0
    end
    f.cheapQty = f.units
    f.profit = f.expected -- the Profit column and the tabs' minimum profit: the expected profit of the flip
    f.p1g = f.cost > 0 and f.expected / f.cost * 10000 or 0
    f.minSell = math_floor(f.cost / f.units / (1 - AH_CUT) + 0.99)
    return f
end

---------------------------------------------------------------- what the AH searches since a snapshot leave of a flip
-- FRV-390, FRV-391: one judgement for the Flip tab (its rows in the pass, FlipRowNow, and after every search,
-- FM.FlipFollowSearch) and for Picks (EvaluateFlip in trade/picks/Flip.lua), so the two cannot disagree. A flip is judged on
-- the listings of the newest full AH search of its item that is newer than its snapshot (scan/Search.lua FM.live, an
-- empty one too: an item or commodity search that found none, an exact browse search without the item), else on the
-- snapshot's. A browse search shows only an item's cheapest listing (FM.liveMin): it never confirms a flip, it only ends
-- one whose cheapest listing, yours included, is above the flip's "up to" price.

-- The live listings of others of an item newer than `since` (a snapshot's time), or nil (FRV-214)
function FM.FlipLive(key, since)
    local e = (FM.HomeLive("live") or {})[key]
    if type(e) == "table" and type(e.t) == "number" and e.t > (since or 0) then return e end
    return nil
end

-- The first batch of a longer answer newer than `since` and than the newest full one, when it is sorted by price
-- (entry.upTo, scan/Search.lua): every listing under upTo is in it, at upTo there can be more (FRV-625); else nil
function FM.FlipPartial(key, since)
    local e = (FM.HomeLive("livePartial") or {})[key]
    if type(e) ~= "table" or type(e.t) ~= "number" or type(e.upTo) ~= "number" or e.t <= (since or 0) then return nil end
    local live = FM.FlipLive(key, since)
    if live and live.t > e.t then return nil end
    return e
end

-- The listings a flip of an item is judged on: those of the newest full search newer than the snapshot (and that
-- search), else the snapshot's ladder (and nil). A newer partial answer (FM.FlipPartial) counts as a search: its own
-- listings under its dearest price, above it the listings known before
function FM.FlipLadder(key, since, ladder)
    local live = FM.FlipLive(key, since)
    if live then ladder = type(live.ladder) == "table" and live.ladder or {} end
    local part = FM.FlipPartial(key, since)
    if not part then return ladder, live end
    local out, at = {}, 0
    for _, level in ipairs(part.ladder or {}) do
        if level[1] < part.upTo then out[#out + 1] = level else at = level[2] end
    end
    local above = {}
    for _, level in ipairs(ladder or {}) do
        if level[1] == part.upTo then at = math_max(at, level[2]) elseif level[1] > part.upTo then above[#above + 1] = level end
    end
    if at > 0 then out[#out + 1] = { part.upTo, at } end
    for _, level in ipairs(above) do out[#out + 1] = level end
    return out, { t = part.t, ladder = out, partial = true, upTo = part.upTo }
end

-- A browse search newer than the snapshot, and than the newest full search, whose cheapest listing of the item (yours
-- included) is above top, the flip's "up to" price: none of the units it buys is listed any more. Returns that answer
-- ({ t, min, qty }), else nil
function FM.FlipBrowseGone(key, since, top)
    local b = (FM.HomeLive("liveMin") or {})[key]
    if type(b) ~= "table" or type(b.t) ~= "number" or type(b.min) ~= "number" or type(top) ~= "number" then return nil end
    if b.t <= (since or 0) then return nil end
    local live = FM.FlipLive(key, since)
    if live and live.t >= b.t then return nil end -- a full search since knows its whole ladder
    local part = FM.FlipPartial(key, since)
    if part and part.t >= b.t then return nil end -- and a partial one its cheapest listings
    return b.min > top and b or nil
end

-- Why the AH searches since a snapshot (since) leave no flip of an item: the units you bought yourself since then
-- (FRV-214: your own purchase is no "gone"), else the search that shows it gone: a full one (FM.live; an empty one: none
-- listed) or a browse search's cheapest listing (FM.liveMin, above top, the flip's "up to" price)
function FM.FlipGoneWhy(key, since, search, top)
    local mine = (FM.BoughtSince and FM.BoughtSince(key, since or 0) or 0)
        + (FM.ItemBoughtSince and FM.ItemBoughtSince(key, since or 0) or 0)
        + (FM.SnipedVendorSince and FM.SnipedVendorSince(key, since or 0) or 0)
    if mine > 0 then
        return string_format("you bought %s since the scan: list them once they are in your bags", FM.FormatCount(mine))
    end
    search = type(search) == "table" and search or {}
    local at = date("%H:%M", search.t or FM.Now())
    if search.min then
        return string_format("its cheap listings are gone: the AH search at %s shows none at or under %s", at,
            FM.FormatMoney(top or 0))
    end
    if type(search.ladder) == "table" and not search.ladder[1] then
        return string_format("its listings are gone: the AH search at %s shows %s", at,
            (tonumber(search.own) or 0) > 0 and "only yours listed" or "none listed")
    end
    return string_format("its cheap listings are gone: the AH search at %s shows none that earn the margin", at)
end

-- A row of the Flip tab judged as Picks judges it (FRV-390): on the newest AH search of the item since the snapshot t
-- when there is one (FM.FlipLadder; the row's prices are of its time), else on the snapshot. No row when that search
-- leaves no flip of the snapshot's, or a newer browse search shows its buy gone (FRV-391): the third value then says
-- why, for Picks' "Not in the picks" (only for an item the snapshot made a flip of), as it does where its listing makes it
-- none. The second value as FlipRow's
local function FlipRowNow(key, p, now, t, any)
    local ladder, live = FM.FlipLadder(key, t, p.ladder)
    local row, why, unfair = FlipRow(key, p, now, t, any, ladder, live)
    if row then
        local b = FM.FlipBrowseGone(key, t, row.top)
        if not b then return row, why end
        return nil, nil, FM.FlipGoneWhy(key, t, b, row.top)
    end
    if not live or why or unfair then return nil, why, unfair end
    -- the snapshot's own flip, which the search shows gone
    if not FlipRow(key, p, now, t, any) then return nil end
    return nil, nil, FM.FlipGoneWhy(key, t, live)
end

-- Whether a flip row's prices are old (FRV-135): the newer of its snapshot (row.t) and an AH search of its item since
-- (FRV-214, FM.FlipLive) that still shows its buy (the row's units of others at or under its "up to" price; review
-- round 3 of PR 102: a search without them made a gone buy look fresh) is FLIP.STALE ago or more, 15 minutes for
-- Underpriced (its cheap units were gone within the hour in 86% of the backtest's rows) and a Buy-out (listed now as
-- well), 60 for a Dip (its buy was still there in 52%). Such a row is grey on the Flip tab ("prices from 18:52") and no Flip pick. Returns stale, the
-- age in seconds, the time of the prices
function FM.FlipStale(row, now)
    local t = type(row) == "table" and row.t or nil
    if type(t) ~= "number" then return false, 0, nil end
    local _, live = FM.FlipLadder(row.key, t, {})
    if live and type(live.ladder) == "table" and row.top and row.units then
        local have = 0
        for _, level in ipairs(live.ladder) do
            if level[1] > row.top then break end
            have = have + level[2]
        end
        if have >= row.units then t = live.t end
    end
    local age = (now or FM.Now()) - t
    return age >= (FLIP.STALE[row.kind] or FLIP.STALE.under), age, t
end

-- One lost deposit per unit, listed a stack at a time, added to the min item sell (and today's break-even): of the
-- length one listing of a stack runs at the row's List at (FM.ListingLength, FRV-828; 8h without a price or buyers).
-- The unit's cost is the one the min item sell covers
local function AddDeposit(row)
    if row.depUnit or not row.minSell or not FM.Deposit then return end
    local id = FM.ItemIDFromKey(row.key)
    local stack = id and C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
    if type(stack) ~= "number" or FM.IsSecret(stack) or stack < 1 then stack = 1 end
    local now = TC.reader and TC.reader.now or FM.Now()
    local demand = FM.ItemDemand(row.key, TC.reader and TC.reader.nowMinutes or Minutes(now))
    local duration, why = FM.ListingLength(row.key, { n = stack, price = row.listAt or row.sell,
        cost = (row.breakEven or row.minSell) * (1 - AH_CUT), commodity = stack > 1, perDay = demand.buyers.perDay,
        usual = (UsualNow(row.key, now)) })
    local deposit = FM.Deposit(row.key, stack, duration)
    if not deposit then return end
    row.depUnit, row.depHours, row.depWhy = deposit / stack, duration == 1 and 2 or 8, why
    AddLostDeposit(row)
end

-- Handed on to the files after this one
TC.Reading, TC.UsualNow, TC.JudgedBy, TC.FlipRow, TC.FlipRowNow = Reading, UsualNow, JudgedBy, FlipRow, FlipRowNow
TC.AddDeposit, TC.FlipSignalsOf = AddDeposit, FlipSignalsOf
