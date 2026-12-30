local _, FM = ...

-- The Confidence (FRV-1020): the real chance that a unit of yours, listed at a price for 2, 8 or 24 hours, sells. Measured
-- in FRV-1015 on every closed listing of the maintainer's data; the constants below are its fit. Nothing shows it yet: Picks'
-- "Sells" and "Conf." and the plan still go by FM.SellShare and the pick's own rule.
--   FM.Confidence(key, price, units, hours, opts)  the chance (0.01 to 0.99), its parts and what it was made of
--   FM.ConfidenceMarket(key, now)                  what the records, your listings and the newest view tell of the item: asked
--                                                  once for many prices (opts.market)
--   FM.ConfidenceOf(i, hours)                      the calculation alone, plain numbers in, no game call
-- The chance of 8 hours is a sum on the logit scale, ln(p / (1 - p)); 2 and 24 hours are made of it. A term whose input is
-- not known counts nothing
local TC = FM.TradeCalc

local type = type
local ipairs = ipairs
local pairs = pairs
local math_exp = math.exp
local math_log = math.log
local math_max = math.max
local math_min = math.min
local math_floor = math.floor
local string_sub = string.sub
local string_byte = string.byte
local table_sort = table.sort

local Dec = FM.Dec
local AH_CUT, CLEAN_GAP, MIN_COVER, Minutes = TC.AH_CUT, TC.CLEAN_GAP, TC.MIN_COVER, TC.Minutes

local GOLD = 10000

-- An item sold per auction, fitted on the closed 8h listings
local ITEM = {
    start = 1.438,
    load = -0.566,     -- x ln(your units / the buyers of 8 hours)
    race = 0.661,      -- x ln((buyers a day + 0.5) / (buyers + answers a day + 1)) over 7 days
    over = -3.092,     -- x ln(price / usual price) above the usual price ...
    overMax = 1.5,     -- ... at most this much of it
    unsold = -0.408,   -- x ln(1 + your listings at this price or cheaper that did not sell out in 3 days)
    gain = -1.159,     -- x ln(1 + the gold a unit earns over its cost)
    loss = -0.640,     -- the price after the cut is under the cost
    noCost = -0.555,   -- the cost is not known (looted, held before)
    view = 0.370,      -- a view of the item's auctions is at hand ...
    ahead = -0.296,    -- ... x ln(1 + units of others cheaper + half of those at the price)
    unknown = 0.46,    -- buyers not known: the chance of 8 hours, no term counts
    h2 = { -0.567, 0.945 }, -- 2 hours: the first + the second x the 8 hours' logit
    h24 = { 0.325, 1 },
}
-- A stackable good
local COMMODITY = {
    start = -0.709,
    load = -0.535,
    over = -2.013,     -- x the part of the price above the median of the last 7 days' prices
    unknown = 0.79,
    h2 = { -0.563, 0.891 },
    h24 = { 0.325, 1 }, -- (an item's: too few 24h posts of commodities to measure)
}
local LEAST, MOST = 0.01, 0.99
FM.CONFIDENCE = { item = ITEM, commodity = COMMODITY } -- (for tools and tests)

local VIEW_AGE = 90 * 60    -- a view of the item's auctions counts this long (seconds)
local UNSOLD_DAYS = 3 * 1440 -- your listings of this long that did not sell out
local STOOD = 30            -- minutes a listing has to stand to count as one, unless it was cancelled
local SAME_PRICE = 1.01     -- a listing up to 1% dearer than the price asked is one at that price
local FLOW_DAYS = 7         -- buyers and answers a day are counted over this many days

local function Logit(p) return math_log(p / (1 - p)) end

-- The chance of an 8h listing on the logit scale and its parts, { [name] = its term }: start, load, race, over, unsold, gain,
-- loss, noCost, view; or unknown alone. The lowest one lowers the chance the most
local function Sum(i)
    local C = i.commodity and COMMODITY or ITEM
    if not i.perDay or i.perDay <= 0 then
        local z = Logit(C.unknown)
        return z, { unknown = z }, C
    end
    local parts = { start = C.start }
    parts.load = C.load * math_log(math_max(1e-9, (i.units + (i.listed or 0)) / (i.perDay / 3 + 0.1)))
    if i.commodity then
        if i.median and i.median > 0 then parts.over = C.over * math_max(0, i.price / i.median - 1) end
    else
        if i.bought and i.answers then parts.race = C.race * math_log((i.bought + 0.5) / (i.bought + i.answers + 1)) end
        if i.usual and i.usual > 0 then
            parts.over = C.over * math_min(C.overMax, math_max(0, math_log(i.price / i.usual)))
        end
        if i.unsold then parts.unsold = C.unsold * math_log(1 + i.unsold) end
        if i.cost then
            local gain = (1 - AH_CUT) * i.price - i.cost
            parts.gain = C.gain * math_log(1 + math_max(0, gain) / GOLD)
            if gain < 0 then parts.loss = C.loss end
        else
            parts.noCost = C.noCost
        end
        if i.under then parts.view = C.view + C.ahead * math_log(1 + i.under + (i.at or 0) / 2) end
    end
    local z = 0
    for _, term in pairs(parts) do z = z + term end
    return z, parts, C
end

-- The chance that a unit of a listing sells within its hours (2, 8 or 24), and the parts of the 8 hours' logit (Sum). i:
--   commodity  a stackable good, else an item sold per auction
--   price      the unit price; units, listed = the units of the listing, your units of the item already on the AH
--   perDay     its buyers a day (Picks' Demand, 72 hours); nil or 0: not known
--   an item:      bought, answers = buyers and answers a day over 7 days; usual = its usual price; unsold = your listings of
--                 the last 3 days at this price or cheaper that did not sell out; cost = what a unit cost you to craft or buy
--                 (nil: not known); under, at = units of others cheaper and at the price in a view (nil: no view)
--   a commodity:  median = the median of its last 7 days' prices
function FM.ConfidenceOf(i, hours)
    local z, parts, C = Sum(i)
    local of = hours == 2 and C.h2 or hours == 24 and C.h24
    if of then z = of[1] + of[2] * z end
    return math_max(LEAST, math_min(MOST, 1 / (1 + math_exp(-z)))), parts
end

---------------------------------------------------------------- what the item's data tells

-- Buyers and answers of an item a day over the last 7 days, nil under 2 hours of scans: the records of the last 72 hours
-- (records, FM.DetailRecords) and before them the daily lines that hold both (core/Rollups.lua; a day folded by an older
-- version has neither and counts nothing, so the records alone tell them then)
local function FlowOf(key, records, nowMinutes)
    local bought, answers, cover = 0, 0, 0
    local before
    for _, f in ipairs(records) do
        local minutes = Dec(string_sub(f[1], 2))
        if minutes and minutes > nowMinutes then break end
        local gap = string_byte(f[1], 1) == 114 and Dec(f[9]) -- "r"
        if gap and gap > 0 and gap <= CLEAN_GAP then
            cover = cover + gap
            bought = bought + (Dec(f[22]) or 0)
            if before and FM.RecordAnswers(f, before, key) then answers = answers + 1 end
        end
        if (Dec(f[2]) or 0) > 0 then before = f end
    end
    local item = FM.R().items[key]
    local from = math_floor(nowMinutes / 1440) - FLOW_DAYS
    for _, line in ipairs(FM.Split(item and item.r or "", ";")) do
        local f = FM.Split(line, ",")
        local day, buyers, answered = Dec(string_sub(f[1], 2)), FM.RollupFlow(f)
        if day and day >= from and buyers then
            cover = cover + (Dec(f[10]) or 0)
            bought, answers = bought + buyers, answers + answered
        end
    end
    if cover < MIN_COVER then return nil end
    return bought / cover * 1440, answers / cover * 1440
end

-- The middle of a set of prices, the mean of the two middle ones of an even count; nil without any
local function Median(prices)
    local list = {}
    for _, price in pairs(prices) do list[#list + 1] = price end
    local n = #list
    if n == 0 then return nil end
    table_sort(list)
    return (list[math_floor((n + 1) / 2)] + list[math_floor(n / 2) + 1]) / 2
end

-- The auctions of others in the last search of an item as it was saved (item.a, scan/Search.lua), { { unit price, units } },
-- when it was complete and not older than `since`: a reload empties FM.live, the save has it
local function SavedLadder(item, since)
    local t, list = (item and type(item.a) == "string" and item.a or ""):match("^([^|]*)|1|(.*)$")
    t = t and FM.Unstamp(t)
    if not t or t < since then return nil end
    local ladder = {}
    for _, entry in ipairs(FM.Split(list, ",")) do
        local f = FM.Split(entry, ":")
        local qty, buyout = Dec(f[2]), Dec(f[3])
        if qty and buyout and qty > 0 and f[5] ~= "@" then ladder[#ladder + 1] = { FM.UnitPrice(qty, buyout), qty } end
    end
    return ladder
end

-- The newest view of the auctions of others at now, { { unit price, units } } ({}: none listed): your last search of the
-- item, else the latest scan, each at most 90 minutes old (as FRV-1015 measured it); nil without one. The Market Data's
-- prices are an estimate, no view
local function ViewOf(key, now)
    local since = now - VIEW_AGE
    local live = FM.FlipLive(key, since)
    if live then return live.ladder end
    local r = FM.R()
    local saved = SavedLadder(r.items[key], since)
    if saved then return saved end
    local last = r.last
    if type(last) ~= "table" or type(last.t) ~= "number" or last.t < since or last.source == "pack" then return nil end
    local pr = TC.reader
    local p
    if pr and pr.view and pr.view.t == last.t then
        p = pr.view.Get(key)
    else
        p = type(last.fp) == "table" and FM.ParseFps(last.fp[key]) or nil
    end
    return p and p.ladder or {}
end

-- What is known of an item at now (time()), the same for every price: { key, now, commodity, perDay, listed, listings (yours
-- of the last days, FM.ListingsRecord), bought, answers, usual, median, ladder }. Its records are read once. In a pass its
-- one parse per item (Reading, trade/calc/Reading.lua) has told all but the buyers and answers of 7 days: those read the
-- records of an item, unless they are at hand, once a pass and only for an item a Confidence is asked for
function FM.ConfidenceMarket(key, now)
    local nowMinutes = Minutes(now)
    local commodity = FM.ItemStacks(key) and true or false
    local item = FM.R().items[key]
    local book = FM.ListingsRecord(nowMinutes)
    local m = { key = key, now = now, commodity = commodity, listed = book.Listed(key, nowMinutes) }
    local pr = TC.reader
    local e = pr and pr.now == now and TC.Reading(key) or nil
    local records
    if not e then
        records = FM.DetailRecords(item)
    elseif not (commodity or e.flow) then
        records = pr.key == key and pr.d == e.d and pr.records or FM.DetailRecords(item)
    end
    m.perDay = (e and e.demand.buyers or FM.Buyers(records, nowMinutes, key)).perDay
    if commodity then
        m.median = Median(e and e.days or TC.DayAverages(TC.DayLows(key, now, records)))
        return m
    end
    local flow = e and e.flow
    if not flow then
        flow = { FlowOf(key, records, nowMinutes) }
        if e then e.flow = flow end
    end
    m.bought, m.answers = flow[1], flow[2]
    if e then m.usual = e.usual or nil else m.usual = TC.UsualPrice(key, now, records) end
    m.listings = book.byKey[key] or {}
    m.ladder = ViewOf(key, now)
    return m
end

---------------------------------------------------------------- the Confidence of a listing

-- How many of your listings (FM.ListingsRecord) of the last 3 days at a price or cheaper did not sell out: one with a
-- cancelled auction counts from its cancel, any other once it stood 30 minutes
local function Unsold(listings, price, nowMinutes)
    local n = 0
    for _, L in ipairs(listings) do
        local age = nowMinutes - L.t
        if age >= 0 and age <= UNSOLD_DAYS and L.unit <= price * SAME_PRICE and L.sold < L.n
            and (age >= STOOD or L.cancelled > 0) then
            n = n + 1
        end
    end
    return n
end

-- Units of others cheaper than a price, and at it
local function Ahead(ladder, price)
    local under, at = 0, 0
    for _, level in ipairs(ladder) do
        if level[1] < price then under = under + level[2] elseif level[1] == price then at = at + level[2] end
    end
    return under, at
end

-- The Confidence of a listing of `units` of an item at a unit price for 2, 8 or 24 hours. opts:
--   cost    what a unit cost you to craft, to buy or at a vendor, in copper; nil: not known, as of units looted or held before
--   now     the time (time()), else now
--   market  FM.ConfidenceMarket's, for a caller that asks for several prices or lengths of one item
--   listed  your units already on the AH, when the listing asked about is one of them
--   ladder  the auctions of others in place of the newest view's, { { unit price, units } } (one "of the ..." variant's)
-- Returns the chance, its parts (Sum) and the numbers they come from (FM.ConfidenceOf's i)
function FM.Confidence(key, price, units, hours, opts)
    opts = opts or {}
    local m = opts.market or FM.ConfidenceMarket(key, opts.now or FM.Now())
    local i = { commodity = m.commodity, price = price, units = units, listed = opts.listed or m.listed, perDay = m.perDay }
    if m.commodity then
        i.median = m.median
    else
        i.bought, i.answers, i.usual, i.cost = m.bought, m.answers, m.usual, opts.cost
        i.unsold = Unsold(m.listings, price, Minutes(m.now))
        local ladder = opts.ladder or m.ladder
        if ladder then i.under, i.at = Ahead(ladder, price) end
    end
    local chance, parts = FM.ConfidenceOf(i, hours)
    return chance, parts, i
end
