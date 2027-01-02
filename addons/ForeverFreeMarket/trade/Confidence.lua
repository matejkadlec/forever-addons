local _, FM = ...

-- The Confidence (FRV-1020): the real chance that a unit of yours, listed at a price for 2, 8 or 24 hours, sells. Measured
-- in FRV-1015 on every closed listing of the maintainer's data; the constants below are its fit.
--   FM.Confidence(key, price, units, hours, opts)  the chance (0.01 to 0.99), its parts and what it was made of
--   FM.ConfidenceMarket(key, now)                  what the records, your listings and the newest view tell of the item: asked
--                                                  once for many prices (opts.market)
--   FM.ConfidenceOf(i, hours)                      the calculation alone, plain numbers in, no game call
--   FM.ConfidencePrices(key, units, opts)          the price to list at for 2, 8 and 24 hours with its Confidence (FRV-1021)
--   FM.ConfidencePrice(key, units, hours, opts)    the same for one length
--   FM.ConfidenceRefuses(key, price, units, hours, opts)  whether the mark or a low chance speaks against a price (FRV-1313)
--   FM.ConfidenceReason(line)                      what lowers a price's Confidence the most, in words
--   FM.ConfidenceWhy(line, chance)                 that reason where a text under a Confidence says it
--   FM.ConfidenceMark(key, now)                    what it reads besides the item's records, to tell whether it changed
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
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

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
local NEAR = 1.02           -- others up to 2% above their cheapest price follow yours on a marked item (FRV-1023)
local FLOW_DAYS = 7         -- buyers and answers a day are counted over this many days

-- The price rule (FRV-1021): its candidates and what makes one a price
local PRICE = {
    STEP = 1.025,  -- a price every 2.5% above "Sell at least" ...
    STEPS = 80,    -- ... at most so many (they reach 7 times the floor)
    MOST = 1.5,    -- none above this much of the dearer of the usual price and the cheapest of others
    LEAST = 0.15,  -- a price under this Confidence is none: of his units first listed under it 4 of 5 were listed for a loss
    SURE = 0.5,    -- a Confidence under it says why (FM.ConfidenceWhy)
    PULL = -0.1,   -- a part of the sum (Sum) is a reason from here down: two points at 50%
}
FM.CONFIDENCE_PRICE = PRICE
FM.LISTING_LENGTHS = { 2, 8, 24 } -- hours, by the client's duration index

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

-- The chance of a length (2, 8 or 24 hours) from the 8 hours' logit and the constants it was made with (Sum)
local function ChanceOf(z, C, hours)
    local of = hours == 2 and C.h2 or hours == 24 and C.h24
    if of then z = of[1] + of[2] * z end
    return math_max(LEAST, math_min(MOST, 1 / (1 + math_exp(-z))))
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
    return ChanceOf(z, C, hours), parts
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
TC.FlowOf = FlowOf -- (for the pass's one parse, trade/calc/Reading.lua)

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

-- The auctions of others an item had since a time, { { unit price, units } } ({}: none listed): your last search of the
-- item, else the latest scan; nil without one. The Market Data's prices are an estimate, no view, unless estimate says that
-- one will do
local function LadderSince(key, since, estimate)
    local live = FM.FlipLive(key, since)
    if live then return live.ladder end
    local r = FM.R()
    local saved = SavedLadder(r.items[key], since)
    if saved then return saved end
    local last = r.last
    if type(last) ~= "table" or type(last.t) ~= "number" or last.t < since or last.source == "pack" and not estimate then return nil end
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
-- of the last days, FM.ListingsRecord), bought, answers, usual, median, ladder (the newest view, at most 90 minutes old as
-- FRV-1015 measured it; an item's alone counts in its Confidence), known (that view, else the prices last seen, however old: what
-- the price rule asks), mark (an item answered within minutes, FM.AnsweredMark) }. Its records are read once: in a pass its one parse per item (Reading, trade/calc/Reading.lua) has
-- told all of them (an item the client knew to stack only since then, an item's own once more)
-- view: the auctions of others the caller goes by, { ladder, t = when they were seen, upTo }, in place of the newest known
-- (Selling's, of the open Auction House; without t an estimate: its prices are known, but it is no view). upTo: it shows every
-- auction up to that price only (m.upTo), so the price rule asks no price over it
function FM.ConfidenceMarket(key, now, view)
    local nowMinutes = Minutes(now)
    local commodity = FM.ItemStacks and FM.ItemStacks(key) and true or false
    local item = FM.R().items[key]
    local book = FM.ListingsRecord(nowMinutes)
    local m = { key = key, now = now, commodity = commodity, listed = book.Listed(key, nowMinutes) }
    local pr = TC.reader
    local e = pr and pr.now == now and TC.Reading(key) or nil
    local records = not (e and (commodity or e.flow)) and FM.DetailRecords(item) or nil
    m.perDay = (e and e.demand.buyers or FM.Buyers(records, nowMinutes, key)).perDay
    if view then
        m.known, m.upTo = view.ladder, view.upTo
        m.ladder = (view.t or 0) >= now - VIEW_AGE and view.ladder or nil
    else
        m.ladder = LadderSince(key, now - VIEW_AGE)
        local last = FM.R().last
        m.known = m.ladder or LadderSince(key, type(last) == "table" and tonumber(last.t) or 0, true)
    end
    if commodity then
        m.median = Median(e and e.days or TC.DayAverages(TC.DayLows(key, now, records)))
        return m
    end
    local flow = e and e.flow or { FlowOf(key, records, nowMinutes) }
    m.bought, m.answers = flow[1], flow[2]
    if e then m.usual = e.usual or nil else m.usual = TC.UsualPrice(key, now, records) end
    m.listings = book.byKey[key] or {}
    m.mark = FM.AnsweredMark and FM.AnsweredMark(key, now)
    return m
end

-- What an item's market (FM.ConfidenceMarket) reads besides its records, in one text: which view of its auctions counts, your
-- listings of the last 3 days and its mark. While the text, the records and your units on the AH are the same, so is every Confidence
-- of it (Picks keeps what it judged by that)
function FM.ConfidenceMark(key, now)
    local r, since, nowMinutes = FM.R(), now - VIEW_AGE, Minutes(now)
    local scan = type(r.last) == "table" and tonumber(r.last.t) or 0
    local list = { scan >= since and "scan" or "old" }
    local live = FM.FlipLive(key, math_min(since, scan))
    if live then
        list[#list + 1] = "live " .. live.t .. (live.t > since and "" or " old")
        for _, level in ipairs(live.ladder or {}) do list[#list + 1] = level[1] .. "x" .. level[2] end
    end
    local item = r.items[key]
    local saved = item and type(item.a) == "string" and item.a or ""
    local t = FM.Unstamp(saved:match("^([^|]*)|1|") or "")
    if t and t >= math_min(since, scan) then list[#list + 1] = "saved " .. (t >= since and "" or "old ") .. saved end
    for _, L in ipairs(FM.ListingsRecord(nowMinutes).byKey[key] or {}) do
        local age = nowMinutes - L.t
        if age <= UNSOLD_DAYS then
            list[#list + 1] = L.unit .. ":" .. L.n .. ":" .. L.sold .. ":" .. L.cancelled .. (age >= STOOD and ":stood" or "")
        end
    end
    local mark = FM.AnsweredMark and FM.AnsweredMark(key, now)
    if mark then list[#list + 1] = "mark " .. mark.t .. " " .. mark.hours .. " " .. mark.part end
    return table_concat(list, " ")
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

-- Units of others cheaper than a price, and at it. mark: the item's, whose sellers go under your price within minutes
-- (FRV-1023): of the units up to 2% above their cheapest price that are not cheaper yet, so many as it weighs count as
-- cheaper
local function Ahead(ladder, price, mark)
    local under, at, near = 0, 0, 0
    if mark and ladder[1] then
        near = math.huge
        for _, level in ipairs(ladder) do near = math_min(near, level[1] * NEAR) end
    end
    for _, level in ipairs(ladder) do
        local units = level[2]
        if level[1] < price then
            under = under + units
        else
            if level[1] <= near then
                under = under + units * mark.weight
                units = units * (1 - mark.weight)
            end
            if level[1] == price then at = at + units end
        end
    end
    return under, at
end

-- The Confidence of a listing of `units` of an item at a unit price for 2, 8 or 24 hours. opts:
--   cost    what a unit cost you to craft, to buy or at a vendor, in copper; nil: not known, as of units looted or held before
--   now     the time (time()), else now
--   market  FM.ConfidenceMarket's, for a caller that asks for several prices or lengths of one item
--   listed  your units already on the AH, when the listing asked about is one of them
--   ladder  the auctions of others in place of the newest view's, { { unit price, units } } (one "of the ..." variant's);
--           false: none counts, for a listing that goes up later
-- Returns the chance, its parts (Sum) and the numbers they come from (FM.ConfidenceOf's i; its mark: the item's, while others list
-- it)
local function Inputs(m, price, units, opts)
    local listed = opts.listed or m.listed
    if m.commodity then
        return { commodity = m.commodity, price = price, units = units, listed = listed, perDay = m.perDay, median = m.median }
    end
    -- (a plan asks for hundreds of thousands: the nils make room for what is written below, so the table never grows, FRV-1220)
    local i = { commodity = m.commodity, price = price, units = units, listed = listed, perDay = m.perDay, bought = m.bought,
        answers = m.answers, usual = m.usual, cost = opts.cost, unsold = Unsold(m.listings, price, Minutes(m.now)),
        under = nil, at = nil, mark = nil }
    local ladder = opts.ladder
    if ladder == nil then ladder = m.ladder end
    if ladder then
        i.under, i.at = Ahead(ladder, price, m.mark)
        i.mark = ladder[1] and m.mark
    end
    return i
end
function FM.Confidence(key, price, units, hours, opts)
    opts = opts or {}
    local i = Inputs(opts.market or FM.ConfidenceMarket(key, opts.now or FM.Now()), price, units, opts)
    local chance, parts = FM.ConfidenceOf(i, hours)
    return chance, parts, i
end

---------------------------------------------------------------- the price rule (FRV-1021)

-- What an unsold unit costs, by the hours of its listing: { [2], [8], [24] = copper }; a length nothing tells is missing
function FM.ListingDeposits(key, units, kind)
    local out = {}
    for index, hours in ipairs(FM.LISTING_LENGTHS) do
        local deposit = FM.Deposit and FM.Deposit(key, units, index, kind)
        out[hours] = deposit and deposit / units
    end
    return out
end

-- One price the rule weighs, with room for what it finds of it (the nils, as in Inputs)
local function Candidate(price)
    return { price = price, floor = nil, i = nil, z = nil, parts = nil, C = nil, under = nil }
end

-- The prices the rule weighs, cheapest first: { { price, floor = true for "Sell at least" } }; nil when neither a listing of
-- others nor a usual price is known. One copper under a price is a candidate only for a price of others: your own auctions
-- are never undercut. bottom: the least it may be; floor: whether that is "Sell at least". own: your cheapest auction: while no
-- other is cheaper (one at the same price is not, FRV-912), it is the least too, whatever the usual price is
local function Candidates(m, others, bottom, floor, own)
    local cheapest
    for _, level in ipairs(others) do
        if not cheapest or level[1] < cheapest then cheapest = level[1] end
    end
    local usual = m.commodity and m.median or m.usual
    if not cheapest and not usual then return nil end
    local most = PRICE.MOST * math_max(usual or 0, cheapest or 0)
    -- its buyers not known: every price has the same Confidence, so the dearest would win. None above the market
    if not m.perDay or m.perDay <= 0 then most = cheapest and cheapest - 1 or usual end
    if m.upTo then most = math_min(most, m.upTo) end
    if own and (own <= bottom or cheapest and own > cheapest) then own = nil end
    -- others stand at the least an auction may ask (1s): beside them, nobody can go under it
    local beside = not floor and not own and cheapest and cheapest - 1 < bottom and cheapest >= bottom
    local list, seen = {}, {}
    if own then list[1], seen[own] = Candidate(own), true end
    local function Add(price)
        price = math_floor(price + 0.5)
        if price >= (own or bottom) and price <= most + 0.5 and not seen[price] then
            seen[price] = true
            list[#list + 1] = Candidate(price)
        end
    end
    if m.commodity then
        if cheapest then Add(cheapest - 1) end
        if usual and not (cheapest and usual >= cheapest - 1) then Add(usual) end
    else
        for _, level in ipairs(others) do Add(level[1] - 1) end
        if usual then Add(usual) end
        if floor then
            local price = bottom
            for _ = 2, PRICE.STEPS do
                price = price * PRICE.STEP
                if price > most then break end
                Add(price)
            end
        end
    end
    if beside and not seen[bottom] then list[#list + 1] = Candidate(bottom) end
    -- "Sell at least" itself, also where the whole market stands under it
    if floor and not own then
        if not seen[bottom] then list[#list + 1] = Candidate(bottom) end
        for _, row in ipairs(list) do row.floor = row.price == bottom or nil end
    end
    table_sort(list, function(a, b) return a.price < b.price end)
    return list
end

-- The price to list `units` of an item at, for 2, 8 and 24 hours, each with its Confidence. Of the candidates (Candidates) a
-- length leaves out a price with more units of others under it (on a marked item also those near their cheapest price, Ahead)
-- than buyers come in its hours (at least 1), one whose
-- Confidence is under what the shorter length's line shows, and one under 15% or without a gain; of the rest it takes the
-- one with the most gain x Confidence. The gain is what the listing is expected to bring:
--   units x (Confidence x (95% of the price - cost) - (1 - Confidence) x the deposit of its length)
-- opts: as FM.Confidence's (cost nil: not known, then the whole 95% of the price is the gain), and
--   floor     "Sell at least" of a unit (nil: none)
--   deposits  what an unsold unit costs, by hours (nil: FM.ListingDeposits')
--   ladder    the auctions of others in place of the newest known
--   own       your cheapest auction of the item (Candidates)
-- Returns { [2], [8], [24] = line }, nil when no price of the item is known. A line: { hours, price, chance, gain, parts, i (as
-- FM.Confidence's), little = true (its buyers are not known), late = true (it brings less than a shorter one: a longer listing
-- must earn its deposit) }; without a price { hours, why = "fair" (none reaches 15%), "pays" (only "Sell at least" is left,
-- or the lost deposits eat the gain) or "mark" (the item's mark alone: without it there is one, FRV-1358), chance, parts, i (of the
-- price that comes closest) }. last: no longer length is asked
local function Prices(m, key, units, opts, last)
    local others = opts.ladder or m.known or {}
    local least = FM.MinListPrice and FM.MinListPrice(key) or 1
    local bottom = opts.floor and math_max(least, math.ceil(opts.floor - 0.001)) or least
    local list = Candidates(m, others, bottom, opts.floor ~= nil, opts.own)
    if not list then return nil end
    for _, row in ipairs(list) do
        row.i = Inputs(m, row.price, units, opts)
        row.z, row.parts, row.C = Sum(row.i)
        row.under = Ahead(others, row.price, m.mark)
        row.i.mark = others[1] and m.mark -- (the auctions known may be older than the view a Confidence counts)
    end
    local deposits = opts.deposits or FM.ListingDeposits(key, units)
    local buyers = m.perDay or 0
    local lines, shorter, most = {}, 0, nil
    for _, hours in ipairs(FM.LISTING_LENGTHS) do
        local best, bestChance, bestGain, near, nearChance, above -- (best, near: rows)
        for _, row in ipairs(list) do
            local chance = ChanceOf(row.z, row.C, hours)
            local open = row.under <= math_max(1, buyers * hours / 24) and chance >= shorter
            if open or row.floor then
                local gain = units * (chance * ((1 - AH_CUT) * row.price - (opts.cost or 0)) - (1 - chance) * (deposits[hours] or 0))
                local paying = open and not row.floor
                -- the price that comes closest where none is one: the best chance above "Sell at least", else that
                if not near or paying and (not above or chance > nearChance) then near, nearChance = row, chance end
                above = above or paying
                if open and chance >= PRICE.LEAST and gain > 0 and (not best or gain * chance > bestGain * bestChance) then
                    best, bestChance, bestGain = row, chance, gain
                end
            end
        end
        -- only "Sell at least" left: the market stands under it
        if not above and opts.floor then best = nil end
        local line = { hours = hours }
        local of = best or near
        if of then line.chance, line.parts, line.i = best and bestChance or nearChance, of.parts, of.i end
        if best then
            line.price, line.gain, shorter = best.price, bestGain, bestChance
            line.late = most and bestGain < most or nil
            most = math_max(most or bestGain, bestGain)
            line.little = line.parts.unknown and true or nil
        else
            line.why = above and nearChance < PRICE.LEAST and "fair" or "pays"
        end
        lines[hours] = line
        if hours == last then break end
    end
    return lines
end
function FM.ConfidencePrices(key, units, opts, last)
    opts = opts or {}
    local m = opts.market or FM.ConfidenceMarket(key, opts.now or FM.Now())
    local lines = Prices(m, key, units, opts, last)
    local mark, without = m.mark, nil
    for _, line in pairs(mark and lines or {}) do
        if line.why and (not line.i or line.i.mark) then -- (without one: it leaves no price to look at)
            if not without then
                m.mark = nil
                without = Prices(m, key, units, opts, last)
                m.mark = mark
            end
            if without[line.hours].price then line.why = "mark" end
        end
    end
    return lines
end

-- The line of one length alone (2, 8 or 24)
function FM.ConfidencePrice(key, units, hours, opts)
    local lines = FM.ConfidencePrices(key, units, opts, hours)
    return lines and lines[hours]
end

-- What speaks against a price the rule did not name (Selling's stand-in, FRV-1313): "mark" = on an item answered within minutes
-- more units of others stand near the cheapest price than buyers come in the hours (Ahead), "fair" = under 15%, nil = neither
function FM.ConfidenceRefuses(key, price, units, hours, opts)
    local m = opts.market or FM.ConfidenceMarket(key, opts.now or FM.Now())
    if m.mark and Ahead(opts.ladder or m.known or {}, price, m.mark) > math_max(1, (m.perDay or 0) * hours / 24) then return "mark" end
    local z, _, C = Sum(Inputs(m, price, units, opts))
    return ChanceOf(z, C, hours) < PRICE.LEAST and "fair" or nil
end

-- A number a day as the reasons show it
local function ADay(x)
    return x < 1 and "under 1" or FM.FormatCount(math_floor(x + 0.5))
end

-- What each part (Sum) that lowers a Confidence says in words, from the numbers it came from
local REASON = {
    load = function(i)
        local units = i.units + (i.listed or 0)
        return string_format("few buyers: about %s a day for your %s %s", ADay(i.perDay), FM.FormatCount(units), units == 1 and "unit" or "units")
    end,
    race = function(i)
        return string_format("sellers answer faster than buyers come: %s answers and %s buyers a day", ADay(i.answers), ADay(i.bought))
    end,
    over = function(i)
        return string_format("above the usual price (%s)", (FM.MoneyShort or FM.FormatMoney)(i.commodity and i.median or i.usual))
    end,
    unsold = function(i)
        return string_format("%d of your listings at this price did not sell in the last 3 days", i.unsold)
    end,
    view = function(i)
        if i.under <= 0 then return "others list it at this price too" end
        return string_format(i.under == 1 and "%s unit of others is cheaper" or "%s units of others are cheaper", FM.FormatCount(i.under))
    end,
    gain = function(i)
        return string_format("a profit of %s a unit seldom lasts: others go under it",
            (FM.MoneyShort or FM.FormatMoney)((1 - AH_CUT) * i.price - i.cost))
    end,
    unknown = function() return "its buyers are not known yet" end,
}

-- What lowers the Confidence of a price the most, in plain words (line: FM.ConfidencePrices', or anything with its parts and
-- i); nil when nothing of the market does (PRICE.PULL). A view counts from what it is with nobody cheaper, and answers only where more of
-- them come than buyers. The mark of an item answered within minutes says so before anything else: you can drop it
function FM.ConfidenceReason(line)
    if line and line.i and line.i.mark then return FM.AnsweredText(line.i.mark) end
    local worst, name
    for part, term in pairs(line and line.parts or {}) do
        if part == "view" then term = term - ITEM.view end
        if part == "unknown" then term = -math.huge end
        if REASON[part] and term <= PRICE.PULL and (not worst or term < worst) and not (part == "race" and line.i.answers <= line.i.bought) then
            worst, name = term, part
        end
    end
    return name and REASON[name](line.i)
end

-- The reason a text under a Confidence gives (the item tooltip's, a pick's): where the chance (nil: the line's) is under 50%,
-- where there is no price, and while the item is marked: its price goes by that too
function FM.ConfidenceWhy(line, chance)
    chance = chance or line.chance
    if not (line.why or line.i and line.i.mark or chance and chance < PRICE.SURE) then return nil end
    return FM.ConfidenceReason(line)
end
