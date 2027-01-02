local _, FM = ...

-- The flip rule: an item's buyers and signals, and the flip they allow (FM.FlipRule, FM.FlipOf)
local TC = FM.TradeCalc

local Dec = FM.Dec
local type = type
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_byte = string.byte
local string_gmatch = string.gmatch
local string_format = string.format
local table_sort = table.sort

local AH_CUT, HISTORY_MIN, CLEAN_GAP, MIN_COVER = TC.AH_CUT, TC.HISTORY_MIN, TC.CLEAN_GAP, TC.MIN_COVER
local Minutes = TC.Minutes
local SoldPer12h = TC.SoldPer12h
local USUAL_DAYS, USUAL_MIN_DAYS, DayOf, RollupDay = TC.USUAL_DAYS, TC.USUAL_MIN_DAYS, TC.DayOf, TC.RollupDay
local FoldDay, ScanDay = TC.FoldDay, TC.ScanDay
local PackFill, PackPer12h = TC.PackFill, TC.PackPer12h

---------------------------------------------------------------- the flip rule (FRV-135)
-- Three strategies, measured on the saved data and backtested in FRV-137 and FRV-274: the page "ForeverFreeMarket Flip: the
-- strategies and the rule (Underpriced, Buy-out, Dip), with the backtest" (internal; every constant with its reason).
-- tools/fm_analyze.py flips measures them again on later data (FRV-139); its port of FM.FlipRule is
-- held to this one by tests/fixtures/flip_cases.txt.
--   Underpriced  cheap units of others under a wall (the first price above them where 3 units or 10% of the listed wait,
--                at least 85% of the usual price): buy them, the k cheapest price levels in full, when they fit one
--                listing's buyers, and list now just under the cheapest listing that stays (FRV-172: never above a
--                listing of others that stays after the buy), at most 110% of the usual price. Until 1.72 the cap
--                followed today's price and the last 2 days' when they were higher (FRV-214): on the saved data of
--                FRV-137 the rows that lifted made the Underpriced flips lose (-6% on 85 rows; without them +21%).
--   Buy-out      (FRV-279) the whole market at most 75% of the usual price, above that within the last day, no flood, a
--                price that holds (the Dip's gates), and the units under the list price fit two listings: buy them all,
--                the k cheapest levels in full, and list now under the cheapest listing that stays (at most 110% of
--                usual under a wall of the real market, else at most the Dip's target; nothing stays: the target). A flip
--                never leaves cheap units of others under its list price when buying them all is affordable and pays.
--                Its price may swing more than a Dip's: an item's up to 80% (FRV-1286).
--                A thin market (FRV-336, measured in FRV-313): an item with 3 to under 10 buyers a day gets this
--                strategy, of units at most 40% of usual and 5g in all, at any swing (FRV-1286); never Underpriced
--   Dip          the same gates, an item's swing under 60%, no Buy-out, an item from 7 buyers a day (FRV-1288): buy one
--                batch of the cheapest units with the margin and list them once the price is back at 95% of the usual price; only behind at most 24 hours of buyers (the units of others
--                still under the target), its chances and hours from that depth, a commodity's also from a slide before
--                it (FLIP.WAIT, FRV-852). A commodity's clean Dip (FRV-853: no slide before it, at most 8 hours of
--                buyers left under the target) buys two batches where the second adds to its Expected (FRV-1235). A dear item (usual price
--                over 5g, never a commodity; FRV-310, FRV-311, measured in FRV-308: its Dips lost 35% by the strict
--                count): only at 70% of usual or under, and not after a slide (the median robust price of the 24
--                hours before the newest record under 95% of usual: the usual price follows a lower price days late).
--                A commodity also in a shallow dip (FRV-319, 1.92): the robust price over 75% and at most 87% of usual,
--                no Buy-out: one batch of the units up to 84% of usual, when that lot costs 10g at most. Since 1.136
--                (FRV-376, measured in FRV-357 by the fixed count on 21.8 days) also after a slide and with a lot of 5
--                to 10g: those rows earned +14% and +13%, as the others did (+13%); until then not after a slide and
--                5g at most
-- Rising prices and buying out a thin market above the usual price lost money in every variant: not built.
-- Every unit of others under the prices above is bought. Since 1.262 (FRV-1025) an Underpriced flip and a Buy-out are listed at
-- the price rule's price among the listings that stay, as every pick (FRV-1022) and as Selling lists the units then, and earn by
-- its Confidence (FM.FlipLister); until then at those prices, counted at a fixed share sold in 8h for each strategy. On 45.8
-- days (1,338 rows on the full ladders) the price rule's prices brought 342g by the strict count, the others 319g; the whole
-- rule brought as much as before (736g and 738g). An item's Expected promises more than its rows brought (Underpriced +25% of
-- the gold and +16%), a commodity's as much
local FLIP = {
    MARGIN = 0.20,     -- the list price after the cut is 20% over the dearest unit bought
    CAP = 1.10,        -- an Underpriced flip lists at most at 110% of the usual price
    WALL_MIN = 0.85,   -- the wall is a real price: at least 85% of usual
    WALL_UNITS = 3, WALL_SHARE = 0.10, -- the wall: where max(3, 10% of the listed) units of others wait
    DIP = 0.75,        -- a dip: the robust price now at most 75% of usual (leaves the margin at the target)
    DEAR = 50000,      -- a dear item: its usual price over 5g; its Dip (never a commodity's, not its Buy-out) has two gates
    DIP_DEAR = 0.70,   -- a dear item's Dip: the robust price now at most 70% of usual (FRV-311: from 70 to 76% they lost)
    SLIDE = 0.95,      -- and none after a slide: st.med24, the 24h before the newest record, under 95% of usual (FRV-310)
    SHALLOW = 0.87,    -- a commodity's shallow dip (FRV-319): the robust price over DIP and at most 87% of usual (after
                       -- a slide too since 1.136, FRV-376: those rows earned +14%, the others +13%)
    SHALLOW_BUY = 0.84,     -- its units bought up to 84% of usual (the margin at the target would ask for 75%); 82% until
                            -- 1.264 (FRV-1284: the units from 82 to 84% earned +7%, from 84 to 86% only +4 to +5%)
    SHALLOW_COST = 100000,  -- and only when one batch of them costs 10g at most (FRV-376: a lot of 5 to 10g earned +13%
                            -- as the others did; over 10g 2 rows, their halves apart; 5g until 1.135)
    TARGET = 0.95,     -- a dip is listed later at 95% of usual
    FLOOD = 1.5,       -- a dip with 1.5 times the usual units listed is a flood
    STOCK_DAYS = 2,    -- others list at most 2 days of buyers
    SWING = 0.60,      -- an item's dip only where the 72h robust prices' p90 - p10 is under 60% of their median. A commodity's
                       -- at any swing that is known (FRV-1285, measured in FRV-377: those from 60% earned +11 to +18%, the
                       -- others +6%); until 1.264 the gate held for both
    BUYOUT_SWING = 0.80, -- an item's Buy-out: under 80% (FRV-1286: on 46.2 days those from 60 to 80% earned +16%, +5% by the
                       -- lower bound, those from 80 to 100% lost 8% by it); a thin market's at any swing, also one not known
                       -- (+176% from 60%). Until 1.267 both had the Dip's 60%
    -- buyers a day: an item under 10 lost by the strict count; a commodity's 50 to 100 earned as the others (FRV-1287: +9%
    -- on the full ladders, +16% on the hourly records; 100 until 1.264)
    MIN_BUYERS = { item = 10, commodity = 50 },
    -- a thin market (FRV-336, measured in FRV-313: 20 rows on the full ladders, +219% by the strict count, every one
    -- with a gain): an item with 3 to under MIN_BUYERS.item buyers a day gets a Buy-out of units at most 40% of usual and
    -- 5g in all, never an Underpriced flip
    THIN_BUYERS = 3,   -- under 3 buyers a day it lost, or the halves of the days disagreed
    THIN_TOP = 0.40,   -- the band from 40 to 50% of usual earned 12% on the ladders and lost by the lower bound
    THIN_GOLD = 50000, -- without a cap the dear thin items lost it all (-28% on 229g)
    DIP_BUYERS = 7,    -- and from 7 buyers a day the Dip of an item with 10, where that gives none (FRV-1288: +19% on the
                       -- full ladders, +26% hourly); from 5 to 7 the ladders' first half lost
    BATCH = { item = 0.5, commodity = 0.06 },     -- one listing: this share of the buyers of 8h (a commodity's: Picks' first batch)
    MISS = 0.85,      -- the worst case: nothing sells in time, every unit goes later at 85%, its deposit lost
    LEAST = 0.15,      -- under this Confidence none is a flip (the price rule's CONFIDENCE_PRICE.LEAST, as for a pick)
    MIN_USUAL = 20, MIN_PROFIT = 100,
    DEPOSIT_SHARE = 0.07, -- the 8h deposit where none is known: 7% of the price (the median of your sale mails)
    BUYOUT = 2,        -- a Buy-out holds at most 2 batches (two listings' worth): 1 or 2 earned the same, 3 to 6 lost
                       -- (again in FRV-1025: with 1 the whole rule brought 723g, with 2 736g)
    HALF = 0.5,        -- a Dip's unit beyond its batches (one you hold) counts at half the list price
    -- a commodity's clean Dip (FRV-853, measured in FRV-832 on 373 Dips with up to 8h of buyers and no slide before them,
    -- by the strict count): the first batch gained 17%, the second 13%, the third 8%. Two batches in one listing earned 49g
    -- more than one over those Dips; the second counts at 0.96 of the first's yield (1.13 / 1.17). After a slide, behind
    -- more buyers and for an item it stays one batch
    DIP_BATCHES = 2, SECOND = 0.96,
    -- a Dip's listing once the price is back (FRV-341): a unit brings yield x the target after the cut, less deposits
    -- x its 8h deposit. Measured in FRV-357 by the fixed count (the strict count on the hours the records cover,
    -- FRV-355) on 21.8 days, 60 full ladders: an item's Dip brought 0.96 and 0.78 (its halves 0.93 / 0.99 and 0.83 /
    -- 0.74; up to 5g 0.94 and 0.88), a commodity's shallow Dip 1.01 and 0.26, its deep Dip 0.97 and 0.36. An item's
    -- pair is the highest that promises no more than its rows brought in either half (Expected +14% of the gold against
    -- +20% brought), the shallow Dip's +8% against +13%, the deep Dip keeps its pair (+14% against +19%; FRV-375).
    -- FRV-339 had fitted 0.90 and 1.1 for an item and 0.98 and 0.4 for both commodity Dips to the count that found no
    -- buyer in the hours without records
    BACK = { item = { yield = 0.94, deposits = 0.9 }, commodity = { yield = 0.98, deposits = 0.4 },
        shallow = { yield = 1.00, deposits = 0.3 } }, -- a commodity's shallow Dip (FRV-319): its own pair (FRV-375)
    DEPTH_NEAR = 8,    -- hours of buyers under a Dip's target: up to 8 an item's near cell of WAIT, up to 24 its far one
                       -- (and a commodity's second batch only up to 8, FRV-853)...
    DEPTH_MAX = 24,    -- ...more: no Dip (it lost 25% by the strict count)
    DEAR_COMMODITY = 10000, -- a dear commodity: its usual price over 1g; its Dip has cells of its own (WAIT.dear, FRV-852)
    -- the chance the price is back at the target within 8h / 24h / 48h and the median hours (FM.FlipWait).
    -- Items (FRV-274, 128 dips of the full ladders): up to 8h of buyers 82% / 91% / 100%, 4h; 8 to 24h 41% / 86% / 97%,
    -- 10h; the median does not grow with the depth within a cell (FRV-831).
    -- Commodities (FRV-852, measured in FRV-832: 1,055 Dips on 112 full ladders from 22 Nov to 22 Dec 2026, Kaplan-Meier,
    -- so a Dip whose records end early counts up to there): seven cells by the hours of buyers (upTo, inclusive), without
    -- and after a slide (FM.FlipSlid). dear: a commodity over 1g comes back later at any depth; it rests on 56 Dips
    -- only, so it counts only where it promises less than the cell of the depth. The cells make the chances and hours
    -- true, not the gold more: the best 5 Dips of each ladder by Score brought 225g with them against 208g with the two
    -- cells before, the best one 90g against 144g; a handful of Dips of 40 to 140g each decide such sums
    WAIT = {
        item = { near = { p8 = 0.70, p24 = 0.85, p48 = 0.95, hours = 4 },
            far = { p8 = 0.40, p24 = 0.85, p48 = 0.95, hours = 10 } },
        commodity = {
            steady = {
                { upTo = 2, p8 = 0.84, p24 = 0.94, p48 = 0.97, hours = 2 },
                { upTo = 4, p8 = 0.72, p24 = 0.91, p48 = 0.97, hours = 4 },
                { upTo = 6, p8 = 0.62, p24 = 0.88, p48 = 0.97, hours = 5 },
                { upTo = 8, p8 = 0.48, p24 = 0.73, p48 = 0.89, hours = 9 },
                { upTo = 12, p8 = 0.44, p24 = 0.70, p48 = 0.81, hours = 11 },
                { upTo = 16, p8 = 0.26, p24 = 0.63, p48 = 0.81, hours = 13 },
                { upTo = 24, p8 = 0.17, p24 = 0.50, p48 = 0.69, hours = 24 },
            },
            slid = {
                { upTo = 2, p8 = 0.68, p24 = 0.88, p48 = 0.92, hours = 4 },
                { upTo = 4, p8 = 0.45, p24 = 0.75, p48 = 0.91, hours = 10 },
                { upTo = 6, p8 = 0.40, p24 = 0.75, p48 = 0.85, hours = 10 },
                { upTo = 8, p8 = 0.31, p24 = 0.60, p48 = 0.78, hours = 15 },
                { upTo = 12, p8 = 0.30, p24 = 0.55, p48 = 0.78, hours = 20 },
                { upTo = 16, p8 = 0.20, p24 = 0.54, p48 = 0.72, hours = 24 },
                { upTo = 24, p8 = 0.12, p24 = 0.45, p48 = 0.63, hours = 27 },
            },
            dear = { steady = { p8 = 0.48, p24 = 0.62, p48 = 0.81, hours = 11 },
                slid = { p8 = 0.20, p24 = 0.34, p48 = 0.57, hours = 41 } },
        },
    },
    MIN_RECORDS = 24,  -- an item needs 24 records for a usual price
    USUAL_DAYS = USUAL_DAYS, USUAL_MIN_DAYS = USUAL_MIN_DAYS, -- the 7 days' price: on 3 of the 7 days before today
    -- a row's prices from then on are old: grey, not handed to Picks (a Buy-out lists now, as Underpriced)
    STALE = { under = 15 * 60, buyout = 15 * 60, dip = 60 * 60 },
    -- the backtest of each strategy and kind, every line from one run (FRV-1286, FRV-1288): the strategies table
    -- of tools/fm_analyze.py flips of 1.268.0 on 46.2 days to 2026-12-31 05:15, 148 full ladders, the strict count on the
    -- hours the records cover; FRV-1284's on 46.1 days 1.265 to 1.267, FRV-1025's on 45.8 days 1.262 to 1.264, FRV-487's
    -- on 25.8 days 1.140 to 1.261, FRV-376's on 21.8 days 1.136 to 1.139, FRV-355's on 20.8 days 1.101 to 1.135,
    -- FRV-340's by the clock 1.97 to 1.100, FRV-274's until 1.96. The rows with a gain, gold (the simulator), and the strict count's two
    BACKTEST = {
        under = { item = { 86, 21, 79, 16 }, commodity = { 94, 32, 92, 30 } },
        buyout = { item = { 89, 28, 77, 17 }, commodity = { 92, 38, 87, 36 } },
        -- a commodity's ordinary Dip without the shallow ones (the tool's "not shallow" line: 1560 rows, 1515 counted)
        dip = { item = { 90, 25, 76, 10 }, commodity = { 82, 10, 78, 7 } },
        -- a commodity's shallow Dip (FRV-319, its bounds FRV-376), the tool's "shallow" line (2239 rows, 2134 counted)
        shallow = { commodity = { 80, 10, 78, 8 } },
        -- a thin market's Buy-out (FRV-336), by the strict count alone: rows, the gain on the gold, the rows with a gain
        thin = { item = { 150, 186, 84 } },
    },
    NAME = { under = "Underpriced", buyout = "Buy-out", dip = "Dip", vendor = "Vendor flip" }, -- vendor: FRV-327
}
FM.FLIP = FLIP

-- The median of a list as Python's statistics.median (the mean of the two middle values of an even count), so the
-- signals match tools/fm_analyze.py's. Sorts the list
local function FlipMedian(list)
    local n = #list
    if n == 0 then return nil end
    table_sort(list)
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- The robust price of a deep record (expanded fields, FM.DetailRecords): a price one cheap unit cannot move. need =
-- max(2, 2% of the units listed); enough of them within 5% of the cheapest: the cheapest; within 20%: 1.1 x it; else
-- 1.2 x it plus 0.3 of how far the median is above that. A record with your auctions in it never under the cheapest of
-- others (field 21). nil without a price
function FM.FlipRobust(f)
    local m = Dec(f[2])
    if not m or m <= 0 then return nil end
    local need = math_max(2, 0.02 * (Dec(f[3]) or 0))
    local rp
    if (Dec(f[5]) or 0) >= need then
        rp = m
    elseif (Dec(f[6]) or 0) >= need then
        rp = 1.1 * m
    else
        rp = 1.2 * m + 0.3 * math_max(0, (Dec(f[7]) or m) - 1.2 * m)
    end
    local others = Dec(f[21])
    if others and rp < others then rp = others end
    return rp
end

-- The robust price of a ladder now: the price at which max(2, 2% of the units listed) are reached
local function RobustNow(ladder, listed)
    local need, cum = math_max(2, 0.02 * listed), 0
    for _, level in ipairs(ladder) do
        cum = cum + level[2]
        if cum >= need then return level[1] end
    end
    return ladder[#ladder][1]
end

-- Whether a price swings too much for a flip: an item's swing at `most` or more (nil: a Dip's, FLIP.SWING); one not known
-- always, a commodity's only then (FRV-1285)
local SWINGS = "the price swings too much for a usual price"
function FM.FlipSwings(st, most)
    return not st.swing or not st.commodity and st.swing >= (most or FLIP.SWING)
end

-- The dip test (FRV-135, FRV-279's gates): the market itself under the usual price U, its robust price now at most
-- depth x U, and (unless any: an amount you set) a fresh dip, no flood and an item's steady price (a commodity's swing only
-- has to be known, FRV-1285). Returns the robust price, or nil and why it is no dip (nil when the price is not under depth x U); the robust price is the third value either
-- way. One test for the Flip tab (depth FLIP.DIP) and the price watch's "N % under its usual price" (FRV-150). most: the
-- swing an item's price stays under (nil: a Dip's, as the watch asks; false: any, FRV-1286)
function FM.FlipDip(ladder, st, U, depth, any, most)
    if type(ladder) ~= "table" or not ladder[1] or not U then return nil end
    local listed = 0
    for _, level in ipairs(ladder) do listed = listed + level[2] end
    local rp = RobustNow(ladder, listed)
    if rp > depth * U then return nil, nil, rp end
    if not any then
        if not st.fresh then return nil, "under usual for over a day: a new price, not a dip", rp end
        if listed >= FLIP.FLOOD * (st.listed72 or listed) then return nil, "a flood: 1.5 times the usual units listed", rp end
        if most ~= false and FM.FlipSwings(st, most) then return nil, SWINGS, rp end
    end
    return rp, nil, rp
end

-- Whether a rate of FM.Buyers (b, below) comes from enough sales for Picks to plan with
function FM.BuyersProven(b)
    return b.intervals >= 3 and b.auctions >= 5
end

-- Buyers of an item from its deep records of the last 72 hours (Picks' Demand, FRV-103; one copy for Picks and the
-- flip rule): the units each record's buyers took (FM.BoughtUnits, core/Store.lua: soldLow, field 22, a relist burst
-- capped; one copy for this and the merge of records, FRV-436) over the minutes of scan intervals up to 8h. records =
-- FM.DetailRecords. Returns { perDay (nil under 2h of such intervals), intervals (scans with a buy: a merged record's
-- field 24), auctions (their auctions), oldStyle (units without soldLow counted), last8 (the units bought in the
-- scans of the last 8 hours: who buys at the price now, the guard of FM.JudgedPrice) }. key: while your scans of the item
-- cover less than a day and prove no rate (FM.BuyersProven), the Market Data's full days tell it, as an estimate
-- (oldStyle): intervals = its days on which some left, auctions = the units that did (FRV-817)
local BUYERS_WINDOW = 72 * 60
local OWN_COVER = 24 * 60
local BUYERS_NOW = 8 * 60
function FM.Buyers(records, nowMinutes, key)
    local since = nowMinutes - BUYERS_WINDOW
    local bought, cover, prevQty, oldStyle = 0, 0, nil, false
    local out = { intervals = 0, auctions = 0, last8 = 0 }
    for _, f in ipairs(records) do
        local isDeep = string_byte(f[1], 1) == 114 -- "r"
        local minutes = Dec(string_sub(f[1], 2))
        local qty = Dec(f[3]) or 0
        if isDeep and minutes and minutes > since and minutes <= nowMinutes then
            local gap = Dec(f[9])
            if gap and gap > 0 and gap <= CLEAN_GAP then
                cover = cover + gap
                if not f.unchanged then
                    local units, old = FM.BoughtUnits(f, prevQty)
                    if old then oldStyle = true end
                    if units > 0 then
                        bought = bought + units
                        if minutes > nowMinutes - BUYERS_NOW then out.last8 = out.last8 + units end
                        out.intervals = out.intervals + (FM.RecordScans(f) > 1 and (Dec(f[24]) or 1) or 1)
                        out.auctions = out.auctions + (Dec(f[11]) or 0)
                    end
                end
            end
        end
        if isDeep then prevQty = qty end
    end
    if cover >= MIN_COVER then
        out.perDay = bought / cover * 1440
        out.oldStyle = oldStyle
    end
    if key and FM.PackPerDay and cover < OWN_COVER and not (out.perDay and FM.BuyersProven(out)) then
        local _, perDay, days, left = FM.PackPerDay(key)
        if perDay and (days > 0 or not out.perDay) then
            out.perDay, out.oldStyle, out.intervals, out.auctions = perDay, true, days, left
        end
    end
    return out
end

-- What an item's records (FM.DetailRecords) tell of its buyers and listings, for Picks' Demand and its wait: { buyers =
-- FM.Buyers, sold = the units sold per 12h over the last 3 days (SoldPer12h), qty = the units listed on average over
-- their scans, mins = today's scans' minimums, day = the prices of the last 24 hours that no later one reached, newest
-- first: { minutes, price, minutes, price, ... }, so the newest record at a price or more is the first there
-- (FM.SeenAt) }. key: the item's, for what the Market Data tells where these records say nothing (FRV-817)
local FRESH_MINUTES = 24 * 60 -- as trade/picks/Base.lua's
local function DemandOf(records, nowMinutes, key)
    local out = { buyers = FM.Buyers(records, nowMinutes, key), mins = {}, day = {} }
    out.sold = SoldPer12h(nil, nowMinutes, HISTORY_MIN, records) or key and PackPer12h(key) or nil
    local today = DayOf(FM.EPOCH + nowMinutes * 60)
    local sum, n, seen = 0, 0, {}
    for _, f in ipairs(records) do
        local minutes, price = Dec(string_sub(f[1], 2)), Dec(f[2])
        if minutes and minutes <= nowMinutes then
            if string_byte(f[1], 1) == 114 and minutes > nowMinutes - HISTORY_MIN then -- "r"
                sum, n = sum + (Dec(f[3]) or 0), n + 1
                if price and DayOf(FM.EPOCH + minutes * 60) == today then out.mins[#out.mins + 1] = price end
            end
            if price and minutes > nowMinutes - FRESH_MINUTES then seen[#seen + 1] = { minutes, price } end
        end
    end
    out.qty = n > 0 and sum / n or nil
    local item, pack = nil, nil
    if key and FM.PackItem and not (out.qty and seen[1]) then item, pack = FM.PackItem(key) end
    if item then
        out.qty = out.qty or item.listed
        local minutes = Minutes(pack.t)
        if item.min and not seen[1] and minutes <= nowMinutes and minutes > nowMinutes - FRESH_MINUTES then
            seen[1] = { minutes, item.min }
        end
    end
    table_sort(seen, function(a, b) return a[1] > b[1] or (a[1] == b[1] and a[2] > b[2]) end)
    local top = -math.huge
    for _, e in ipairs(seen) do
        if e[2] > top then
            top = e[2]
            out.day[#out.day + 1], out.day[#out.day + 2] = e[1], top
        end
    end
    return out
end

-- The minutes of the newest record of the last 24 hours at this price or more (day: DemandOf's), nil without one
function FM.SeenAt(day, price)
    for i = 1, #day, 2 do
        if day[i + 1] >= price then return day[i] end
    end
    return nil
end

-- The usual price of the flip rule: the lower of the 72h median robust price and the 7 days' (u72, u7d), nil without
-- u72. One rule for the Flip tab and the price watch's "N % under its usual price" (FRV-150, trade/Watch.lua)
function FM.FlipUsual(st)
    if type(st) ~= "table" or not st.u72 then return nil end
    return st.u7d and math_min(st.u72, st.u7d) or st.u72
end

-- The flip rule's 72 hours from the Market Data for an item of which your records hold under FLIP.MIN_RECORDS scans (FRV-817):
-- its usual price, units listed and swing, from as many snapshots at least and not older than PACK_AGE. Returns its numbers
-- when its last 8 hours lie within the last 24, for what the rule asks of those; nil without
local PACK_AGE, PACK_DAY = 48, 16
local function PackSignals(st, key, now)
    if st.u72 or not FM.PackRecent then return nil end
    local item = FM.PackRecent(key, now, PACK_AGE)
    if not (item and item.usual and item.scans >= FLIP.MIN_RECORDS) then return nil end
    st.u72, st.listed72 = item.usual, item.listed or st.listed72
    st.swing = item.p10 and item.p90 and (item.p90 - item.p10) / item.usual or nil
    return FM.PackRecent(key, now, PACK_DAY)
end

-- The signals of the flip rule for one item (FRV-135, as FRV-137 measured them), all from what the AddOn stores: its
-- per-scan records (72h) and daily rollups. now = the moment (the pass's time), p = the latest scan's listings of it
-- (FpView: whether it stacks while its item info loads). Returns st = { commodity, u72 (median robust price of the
-- records of the last 72h; nil under 24 scans of it: a merged record counts each scan it holds, FRV-436), u7d
-- (median over the 7 days before today of the day's price: the median robust price of its records for yesterday and the
-- day before, the average cheapest of others over all its scans, folded or not, for the older ones, FRV-886; nil under 3
-- days), buyers (a day, FM.Buyers), listed72 (median units listed in the 72h
-- records), swing ((p90 - p10) / median of the 72h robust prices, nil under 8), fresh (a record of the last 24h above
-- 75% of the usual price), med24 (the median robust price of the records of the last 24h before the newest one, which
-- is the dip itself; nil without one: the slide guard of a dear item's Dip, FRV-310), today (today's median robust
-- price, the row tooltip's Today), records (the scans its records hold), deposit (per unit of an 8h listing) }. Where your
-- records are too few, the Market Data's numbers of its 72 hours and its days, worked out by the same rule (FRV-817)
function FM.FlipSignals(key, now, p, records)
    local nowMinutes = Minutes(now)
    local today = DayOf(now)
    local item = FM.R().items[key]
    records = records or FM.DetailRecords(item)
    local st = { commodity = FM.ItemStacks and FM.ItemStacks(key, p) and true or false }
    local rp72, qty72, rp24, todays, days = {}, {}, {}, {}, {}
    -- sums: { [day] = { sum, count } } of others' cheapest over all scans of a day, the rollup's and the records' alike;
    -- folded: { [day] = true } where that average is the day's price (DayLows reads its days the same way)
    local foldDay, sums, folded = FoldDay(), {}, {}
    local function Add(day, sum, count, folds)
        if count <= 0 or day < today - USUAL_DAYS or day >= today then return end
        local e = sums[day] or { 0, 0 }
        sums[day] = e
        e[1], e[2] = e[1] + sum, e[2] + count
        if folds then folded[day] = true end
    end
    local n = 0
    local newest -- where the newest record's price stands in rp24 (the records are oldest first)
    for _, f in ipairs(records) do
        local minutes = Dec(string_sub(f[1], 2))
        if minutes and minutes > nowMinutes then minutes = nil end
        local day, foldsTo
        if minutes then
            day, foldsTo = ScanDay(minutes, foldDay)
            -- the rollup takes every record of the day, those of an Auctionator browse scan too
            local others = day < today and FM.OthersMin(f, key)
            if others then Add(foldsTo or day, others * FM.RecordScans(f), FM.RecordScans(f), foldsTo) end
        end
        if minutes and string_byte(f[1], 1) == 114 then
            -- a merged record counts each scan it holds, its state standing for each of them (FRV-436)
            local scans = FM.RecordScans(f)
            n = n + scans
            newest = nil
            local rp = FM.FlipRobust(f)
            for _ = 1, scans do
                if minutes > nowMinutes - 72 * 60 then
                    local qty = Dec(f[3]) or 0
                    if qty > 0 then qty72[#qty72 + 1] = qty end
                    if rp then rp72[#rp72 + 1] = rp end
                end
                if rp then
                    if minutes > nowMinutes - 24 * 60 then
                        rp24[#rp24 + 1] = rp
                        newest = #rp24
                    end
                    if day == today then
                        todays[#todays + 1] = rp
                    elseif not foldsTo and day >= today - USUAL_DAYS and day < today then
                        local list = days[day] or {}
                        days[day] = list
                        list[#list + 1] = rp
                    end
                end
            end
        end
    end
    st.records = n
    local swing
    if #rp72 >= 8 then
        table_sort(rp72)
        local lo, hi = rp72[math_floor(0.1 * (#rp72 - 1)) + 1], rp72[math_floor(0.9 * (#rp72 - 1)) + 1]
        local mid = FlipMedian(rp72)
        swing = mid and mid > 0 and (hi - lo) / mid or nil
    end
    st.swing = swing
    if n >= FLIP.MIN_RECORDS and #rp72 >= 4 then st.u72 = FlipMedian(rp72) end
    st.listed72 = FlipMedian(qty72)
    local pack = PackSignals(st, key, now)
    -- the days before today: one whose scans are all in the records by their robust prices, an older one at its average
    local values = {}
    for roll in string_gmatch(TC.RollupsFrom(item and item.r or "", today - USUAL_DAYS), "[^;]+") do
        local f = FM.Split(roll, ",")
        local utcDay = Dec(string_sub(f[1], 2))
        local count, _, sum = FM.RollupOthers(f)
        if utcDay and sum then Add(RollupDay(utcDay), sum, count, true) end
    end
    local have = {}
    for day in pairs(sums) do have[day] = true end
    for day in pairs(days) do have[day] = true end
    PackFill(key, today, have, function(day, average) Add(day, average, 1, true) end)
    for day = today - USUAL_DAYS, today - 1 do
        local v
        if folded[day] then v = sums[day][1] / sums[day][2] elseif days[day] then v = FlipMedian(days[day]) end
        if v then values[#values + 1] = v end
    end
    if #values >= USUAL_MIN_DAYS then st.u7d, st.u7dDays = FlipMedian(values), #values end
    st.today = FlipMedian(todays)
    local U = FM.FlipUsual(st)
    if U then
        for _, rp in ipairs(rp24) do
            if rp > FLIP.DIP * U then st.fresh = true break end
        end
        if pack and pack.ref and pack.ref > FLIP.DIP * U then st.fresh = true end
    end
    -- the day before the newest scan: that one is the dip itself, not its own slide (as FRV-308 measured the guard)
    if newest then table.remove(rp24, newest) end
    st.med24 = FlipMedian(rp24) or pack and pack.ref or nil
    local b = FM.Buyers(records, nowMinutes, key)
    st.buyers = b.perDay
    st.buyersEstimated = b.oldStyle or nil
    -- the 8h deposit of one unit of a listing of `units` (FM.Deposit: what you paid, else the vendor price); nil unknown
    st.deposit = function(units, price)
        local d = FM.Deposit and FM.Deposit(key, units, 2)
        if type(d) == "number" and units > 0 then return d / units end
        return nil
    end
    return st
end

-- The wall above the k cheapest price levels: the price where `need` units of others wait, and the units of others
-- listed above those k levels up to it (the level right above them first)
local function WallAbove(ladder, k, need)
    local acc = 0
    for j = k + 1, #ladder do
        acc = acc + ladder[j][2]
        if acc >= need then return ladder[j][1], acc end
    end
    return nil
end

-- Whether a commodity's Dip comes after a slide (FRV-852): the median robust price of the 24 hours before the newest record
-- under 95% of the usual price U. No price of those hours known counts as after one: the lower chances
function FM.FlipSlid(st, U)
    return not st.med24 or st.med24 < FLIP.SLIDE * U
end

-- How long a Dip waits (FRV-831), one for the rule, for Picks' waits and for a pick an AH search counts again
-- (FM.FlipRecount): depth = the units of others under its target, buyers = those of a day; a commodity's also by slid
-- (FM.FlipSlid's answer; nil, a pick frozen before FRV-852: as after a slide) and by U, its usual price. Returns the cell
-- of FLIP.WAIT (its chances), the hours shown and counted by the score, and the depth in hours of buyers. The hours are
-- the cell's median and never under the depth itself: the buyers need that long for the units listed before yours. Whole
-- hours, rounded up
function FM.FlipWait(commodity, depth, buyers, slid, U)
    local cells = FLIP.WAIT[commodity and "commodity" or "item"]
    local depthHours = (buyers or 0) > 0 and depth / (buyers / 24) or 0
    local cell
    if commodity then
        local row = slid == false and "steady" or "slid"
        local bands = cells[row]
        cell = bands[#bands] -- (over 24 hours of buyers too: a number you set)
        for _, band in ipairs(bands) do
            if depthHours <= band.upTo then cell = band break end
        end
        local dear = cells.dear[row]
        if (U or 0) > FLIP.DEAR_COMMODITY and dear.p48 < cell.p48 then cell = dear end
    else
        cell = depthHours <= FLIP.DEPTH_NEAR and cells.near or cells.far
    end
    return cell, math.ceil(math_max(cell.hours, depthHours) - 1e-9), depthHours
end

-- What a flip earns. One listed now (Underpriced, a Buy-out, a Vendor flip; FRV-1025), as a pick (FRV-1022): the share of its units
-- its Confidence says (r.chance, at the list price r.sell for 8h) earns the price after the cut less what they cost, the
-- rest loses its deposit; its worst case: nothing sells in time, all of it goes later at 85%. A Dip with the chance P48 of its
-- cell (r.wait) that the price is back within 2 days, else sold near the price now (85% of the robust price rp); once the price
-- is back a unit of its one listing brings what such listings brought in the backtest (FLIP.BACK, FRV-341; a commodity's
-- shallow Dip its own pair, FRV-375); a clean Dip's second batch (r.batches 2, FRV-853) goes up in the
-- same listing and brings SECOND of that yield, every unit beyond those half the list price (HALF) less its deposit. r = the
-- rule's row (kind, sell, chance; a Dip batch: nil = all units one batch, rp, wait (always its cell), hours (nil: the cell's),
-- batches (nil: one) and shallow), units and cost those of the buy (with units you hold, Picks' own), dep = the 8h deposit of one
-- unit (nil: 7% of the list price). Returns expected, worst, the chance, the hours of the wait and the wait's cell
function FM.FlipOutcome(r, commodity, dep, units, cost)
    local cut = 1 - AH_CUT
    local z = r.sell
    dep = dep or FLIP.DEPOSIT_SHARE * z
    if r.kind ~= "dip" then
        local q = r.chance
        return q * (units * z * cut - cost) - (1 - q) * units * dep, units * (FLIP.MISS * z * cut - dep) - cost, q, 0, nil
    end
    -- a Dip: its listing by what such listings brought once the price was back
    local half = FLIP.HALF * z * cut - dep
    local first = math_min(units, r.batch or units)
    local extra = units - first
    local b = (commodity and r.shallow and FLIP.BACK.shallow) or FLIP.BACK[commodity and "commodity" or "item"]
    local second = math_min(extra, ((r.batches or 1) - 1) * (r.batch or 0))
    local back = first * (b.yield * z * cut - b.deposits * dep)
        + second * (FLIP.SECOND * b.yield * z * cut - b.deposits * dep) + (extra - second) * half - cost
    local w = r.wait
    local miss = units * (FLIP.MISS * r.rp * cut - dep) - cost
    return w.p48 * back + (1 - w.p48) * miss, miss, w.p48, r.hours or w.hours, w
end

local function Round(x)
    return math_floor(x + 0.5)
end

-- The cheapest units of a ladder a Dip buys: those up to ymax (and under a vendor's price: under), the last level in part,
-- `most` of them at most and for maxCost at most (nil: any gold). Returns the units, their cost and the dearest one's price
local function TakeCheapest(ladder, ymax, under, most, maxCost)
    local units, cost, top = 0, 0, nil
    for _, l in ipairs(ladder) do
        if l[1] > ymax or units >= most or (under and l[1] >= under) then break end
        local take = math_min(l[2], most - units)
        if maxCost then take = math_min(take, math_floor((maxCost - cost) / l[1])) end
        if take < 1 then break end
        units, cost, top = units + take, cost + take * l[1], l[1]
    end
    return units, cost, top
end

-- The flip rule (FRV-135, FRV-279), one for the Flip tab (FlipRow in trade/calc/Reading.lua) and for Flip picks
-- (EvaluateFlip in trade/picks/Flip.lua). Pure: no game API, the tests and tools/fm_analyze.py call it as it is. ladder = the levels of others
-- now, cheapest first ({ unit, units }; your own auctions left out), st = FM.FlipSignals (plus floor: the lowest list
-- price the AH allows, FM.MinListPrice; under: a vendor's price with limited stock, only cheaper levels are bought,
-- FRV-233; dep8: the deposit of one unit when no st.deposit tells; list: how a flip listed now is listed, FM.FlipLister, conf: its
-- Confidence at the rule's own price when no st.list tells). lim = what a pick may buy: { maxUnits, maxCost,
-- any } (any: an amount you set, FRV-188: the market's gates do not stop it, the price rule holds; a cheap lot it is too small
-- for ends the rule only where the market's own flip is that lot, FRV-1347: else the next strategy is asked); nil = the market's
-- flip. The Dip of an item whose usual price is over FLIP.DEAR has two more gates (FRV-310, FRV-311): the robust price
-- at most FLIP.DIP_DEAR of usual, and st.med24 not under FLIP.SLIDE of usual; its Buy-out and Underpriced flip do not.
-- A commodity over the dip line and at most FLIP.SHALLOW of usual is a shallow dip (FRV-319): a Dip only, units up to
-- FLIP.SHALLOW_BUY of usual, one batch of them FLIP.SHALLOW_COST at most; a slide does not stop it (FRV-376).
-- A commodity's Dip buys up to FLIP.DIP_BATCHES batches when it is clean (FRV-853): no slide before it (FM.FlipSlid) and at
-- most FLIP.DEPTH_NEAR hours of buyers under the target once the market's two batches are bought; lim cuts them as one, and
-- lim.held, the units you hold, fill them first: a Dip bought in part stays the one it was, never a third batch. Where the
-- Expected of the market's two batches is not above that of its one, it buys one (FRV-1235; an amount you set keeps both), and
-- with lim.one too (why: a pick that two would make none of, EvaluateFlip).
-- An item with FLIP.THIN_BUYERS to under FLIP.MIN_BUYERS buyers a day (a thin market, FRV-336; not with lim.any) gets
-- the Buy-out of units at most FLIP.THIN_TOP of usual and FLIP.THIN_GOLD in all, and with FLIP.DIP_BUYERS or more, where
-- that gives none, an ordinary Dip (FRV-1288). An item's Buy-out has a swing gate of its own (FRV-1286): FLIP.BUYOUT_SWING, a
-- thin market's none; its Dip keeps FLIP.SWING.
-- Returns the row { kind ("under" | "buyout" | "dip"), units, cost, top (the dearest unit bought), clear (the rule's own price:
-- every unit of others under it is bought; a Dip's its target), sell (the list price: a Dip's clear), U (the usual price),
-- batch, listed, promised (all sold at clear), expected, worst, chance (one listed now: its Confidence, line: the price rule's
-- line of it), p8, p24, p48, hours (of the
-- wait, a Dip's by FM.FlipWait; 0 = list now), score (expected x 8 / (8 + hours)), dep (per unit); Underpriced and Buy-out next / nextQty (the
-- cheapest listing that stays; a Buy-out with nothing left: no next, nextQty 0), wall, support (units from next up to
-- the wall), a Buy-out's thin (true in a thin market);
-- a Buy-out and a Dip rp (the robust price now); a Dip depth (the units of others still under its target),
-- depthHours (their hours of buyers), wait (its cell of FLIP.WAIT), shallow (true for a shallow dip), batches (how many its
-- market allows: 2 for a clean one, else 1), a commodity's slid (true after a slide), a clean one's single (why it buys one batch
-- all the same: "expected", or lim.one) }, or nil and why.
-- Within lim the third value is the market's Underpriced flip or Buy-out the limits left no buy of (Picks words its
-- reason). One listed now that has no fair chance (under 15% Confidence) or no expected profit is none, as no pick (FRV-1025; not
-- with lim.any): the fourth value is true
function FM.FlipRule(ladder, st, lim)
    if type(ladder) ~= "table" or not ladder[1] then return nil, "nothing listed" end
    if type(st) ~= "table" or not st.u72 then return nil, "no usual price yet" end
    lim = lim or {}
    local any = lim.any
    local kind = st.commodity and "commodity" or "item"
    local U = FM.FlipUsual(st)
    if U < FLIP.MIN_USUAL and not any then return nil, "usual price under 20c" end
    local buyers = st.buyers or 0
    -- a thin market (FRV-336): an item with THIN_BUYERS to under MIN_BUYERS buyers a day gets a Buy-out of units at most
    -- THIN_TOP of usual, THIN_GOLD in all, and from DIP_BUYERS on a Dip (FRV-1288); an amount you set passes the buyers gate
    -- and keeps every strategy
    local thin = kind == "item" and not any and buyers >= FLIP.THIN_BUYERS and buyers < FLIP.MIN_BUYERS.item
    local thinDip = thin and buyers >= FLIP.DIP_BUYERS
    if buyers < FLIP.MIN_BUYERS[kind] and not any and not thin then return nil, "too few buyers" end
    local listed = 0
    for _, level in ipairs(ladder) do listed = listed + level[2] end
    if listed > FLIP.STOCK_DAYS * buyers and not any then return nil, "more than 2 days of stock listed" end
    local batch = math_max(1, math_floor(FLIP.BATCH[kind] * buyers * 8 / 24))
    local cut = 1 - AH_CUT
    local floor, under = st.floor or 1, st.under
    local function Dep(units, sell)
        return st.deposit and st.deposit(units, sell) or st.dep8
    end
    -- Lists a flip of the k cheapest levels (FRV-1025): its price and Confidence among the listings that stay. Returns why it is none
    -- (yours: an amount you set is one at any chance; nil: as the market judges it)
    local function List(c, k, yours)
        c.sell, c.chance = c.clear, st.conf
        local none
        if st.list then
            local stay = {}
            for j = k + 1, #ladder do stay[#stay + 1] = ladder[j] end
            c.sell, c.chance, none, c.line = st.list(c.units, c.cost / c.units, stay, c.clear, yours)
        end
        c.value = FM.FlipOutcome(c, st.commodity, Dep(c.units, c.sell), c.units, c.cost)
        if yours then return nil end
        if none == "mark" then return FM.AnsweredSeen(c.line.i.mark) end
        if none == "fair" or c.chance < FLIP.LEAST then
            return string_format("no fair chance to sell: %d%% in 8h", math_floor(c.chance * 100))
        end
        if none or c.value <= 0 then return "no profit left after the cut and deposits" end
    end
    local function finish(r)
        r.U, r.batch, r.listed, r.value, r.k = U, batch, listed, nil, nil
        local dep = Dep(r.units, r.sell)
        r.dep = dep or FLIP.DEPOSIT_SHARE * r.sell
        local expected, worst, chance, hours, w = FM.FlipOutcome(r, st.commodity, dep, r.units, r.cost)
        r.expected, r.worst, r.chance, r.hours = Round(expected), Round(worst), chance, hours
        if w then r.p8, r.p24, r.p48 = w.p8, w.p24, w.p48 end
        r.score = Round(expected * 8 / (8 + hours))
        r.promised = Round(r.promised)
        return r
    end
    local function Fits(units, cost)
        return (not lim.maxUnits or units <= lim.maxUnits) and (not lim.maxCost or cost <= lim.maxCost)
    end
    -- Underpriced: every k cheapest levels under a wall, the k that promises the most; the market's (full) against the
    -- batch, the one within the pick's limits (best) bought. None in a thin market
    local need = math_max(FLIP.WALL_UNITS, FLIP.WALL_SHARE * listed)
    local cap = math_floor(FLIP.CAP * U)
    local full, best
    local units, cost = 0, 0
    for k = 1, thin and 0 or #ladder - 1 do
        if under and ladder[k][1] >= under then break end
        units = units + ladder[k][2]
        cost = cost + ladder[k][2] * ladder[k][1]
        local wall, support = WallAbove(ladder, k, need)
        if not wall then break end
        if wall >= FLIP.WALL_MIN * U then
            local nextPrice = ladder[k + 1][1]
            -- never above the cheapest listing that stays (FRV-172), never above the cap
            local clear = math_min(cap, nextPrice - 1)
            if clear >= floor and ladder[k][1] <= clear * cut / (1 + FLIP.MARGIN) then
                local c = { kind = "under", units = units, cost = cost, top = ladder[k][1], clear = clear, next = nextPrice,
                    nextQty = ladder[k + 1][2], wall = wall, support = support, promised = units * clear * cut - cost, k = k }
                if not full or c.promised > full.promised then full = c end
                if Fits(units, cost) and (not best or c.promised > best.promised) then best = c end
            end
        end
    end
    local why = thinDip and "a thin market: a Buy-out or a Dip only, of a market at 75% of its usual price or under"
        or thin and "a thin market: a Buy-out only, of a market at 75% of its usual price or under"
        or "no cheap units under a wall"
    if full and full.units > batch and not any then
        -- more cheap units than one listing sells: they are the market, not a flip (a Buy-out or a Dip may still take
        -- them)
        why, full, best = "the cheap units are more than one listing sells", nil, nil
    elseif full and full.promised < FLIP.MIN_PROFIT then
        why, full, best = "profit under 1s", nil, nil
    end
    local none -- why the flip it would be is none: its listing
    if best and best.promised >= FLIP.MIN_PROFIT then
        none = List(best, best.k, any)
        if not none then return finish(best) end
        full = nil -- (a Buy-out or a Dip may still take them)
    end
    if full then
        why = "the limits leave no buy that earns the margin under the listing that stays"
        -- an amount you set is too small for them (FRV-1347): where they are no flip of the market's either, a Buy-out or a Dip may
        -- still take them, as it does without your number
        if not any or full.units <= batch and not List(full, full.k) then return nil, why, full end
    end
    -- the Dip's gates (FM.FlipDip, the price watch's dip too): the market itself is under the usual price. Here with the
    -- swing of an item's Buy-out, a thin market's any (FRV-1286); the Dip's own comes after the Buy-out
    local rp, notDip, now = FM.FlipDip(ladder, st, U, FLIP.DIP, any, not thin and FLIP.BUYOUT_SWING)
    -- a commodity's shallow dip (FRV-319): over the dip line and at most FLIP.SHALLOW of usual, the same gates (a record
    -- over the dip line is always "fresh"). After a slide too since 1.136 (FRV-376: those rows earned as the others),
    -- so it reads no price of the day before
    local shallow = not rp and not notDip and kind == "commodity" and now and now <= FLIP.SHALLOW * U or false
    if shallow then rp, notDip = FM.FlipDip(ladder, st, U, FLIP.SHALLOW, any) end
    if not rp then return nil, none or notDip or why, nil, none ~= nil end
    local target = FLIP.TARGET * U
    local z = math_floor(target)
    if z < floor then return nil, "the target price is under the lowest price the AH allows" end
    -- Buy-out (FRV-279): every unit under the list price bought, the k cheapest levels in full, listed now; at most two
    -- batches, every unit with the margin, the k of the highest Expected. None in a shallow dip (FRV-319 measured its
    -- Dip alone). A thin market's (FRV-336) takes a level only while its unit is at most THIN_TOP of usual and the
    -- whole buy THIN_GOLD at most, the market's limits on top of a pick's
    local most = FLIP.BUYOUT * batch
    -- (an amount you set lifts a thin market's two limits, but a Buy-out over them is not the market's own: its Dip is, FRV-1347)
    local few = any and kind == "item" and buyers >= FLIP.DIP_BUYERS and buyers < FLIP.MIN_BUYERS.item
    full, best = nil, nil
    units, cost = 0, 0
    local thinWhy = "a thin market: no Buy-out of its cheap units earns the margin and 1s"
    for k = 1, shallow and 0 or #ladder do
        if under and ladder[k][1] >= under then break end
        if thin and ladder[k][1] > FLIP.THIN_TOP * U then
            if k == 1 then thinWhy = "a thin market: no unit at 40% of the usual price or under" end
            break
        end
        units = units + ladder[k][2]
        cost = cost + ladder[k][2] * ladder[k][1]
        if units > most and not any then
            if thin and k == 1 then thinWhy = "a thin market: more cheap units than two listings sell" end
            break
        end
        if thin and cost > FLIP.THIN_GOLD then
            if k == 1 then thinWhy = "a thin market: a buy over 5g" end
            break
        end
        local nextLevel = ladder[k + 1]
        local nextPrice = nextLevel and nextLevel[1] or nil
        local wall, support = WallAbove(ladder, k, need)
        local clear
        if not nextPrice then
            clear = z -- nothing of others stays: the Dip's target
        elseif wall and wall >= FLIP.WALL_MIN * U then
            clear = math_min(cap, nextPrice - 1) -- a wall of the real market stays above
        else
            clear = math_min(z, nextPrice - 1) -- thin or low listings stay: under them, at most the target
        end
        if clear >= floor and ladder[k][1] <= clear * cut / (1 + FLIP.MARGIN) then
            local c = { kind = "buyout", units = units, cost = cost, top = ladder[k][1], clear = clear, next = nextPrice,
                nextQty = nextLevel and nextLevel[2] or 0, wall = wall, support = support,
                promised = units * clear * cut - cost, rp = rp, thin = thin or nil }
            if c.promised >= FLIP.MIN_PROFIT then
                -- (one over two listings or without a fair chance, which only an amount you set reaches, is not the market's own)
                local own = units <= most and not (few and (ladder[k][1] > FLIP.THIN_TOP * U or cost > FLIP.THIN_GOLD))
                    and not (any and List(c, k))
                local no = List(c, k, any)
                if no then
                    none = none or no
                else
                    if own and (not full or c.value > full.value) then full = c end
                    if Fits(units, cost) and (not best or c.value > best.value) then best = c end
                end
            end
        end
    end
    if best then return finish(best) end
    -- the market has a Buy-out this pick's limits cannot pay for: no part of it and no wait behind the rest
    if full then return nil, "the limits leave no buy-out of the units under the list price", full end
    -- a thin market under DIP_BUYERS buyers a day has no Dip (FRV-336, FRV-1288)
    if thin and not thinDip then return nil, none or thinWhy, nil, none ~= nil end
    -- an item's Dip asks for a steadier price than its Buy-out (FRV-1286)
    if not any and FM.FlipSwings(st) then return nil, none or SWINGS, nil, none ~= nil end
    -- a dear item's Dip (FRV-310, FRV-311): only a deeper dip, and none after a slide. The Buy-out above and the price
    -- watch's dip (FM.FlipDip) keep the general line; an amount you set passes, as it passes the market's other gates
    if kind == "item" and U > FLIP.DEAR and not any then
        if rp > FLIP.DIP_DEAR * U then return nil, "an item over 5g: a Dip only at 70% of the usual price or under" end
        if st.med24 and st.med24 < FLIP.SLIDE * U then return nil, "under usual for a day: a slide, not a dip" end
    end
    -- Dip: one batch of the cheapest units with the margin (a shallow dip's: up to FLIP.SHALLOW_BUY of usual), listed
    -- once the price is back; two in a commodity's clean Dip (FRV-853)
    local ymax = shallow and FLIP.SHALLOW_BUY * U or target * cut / (1 + FLIP.MARGIN)
    local below = 0 -- the units of others under the target
    for _, l in ipairs(ladder) do
        if l[1] < z then below = below + l[2] end
    end
    local slid, batches, single = nil, 1, nil
    if kind == "commodity" then
        slid = FM.FlipSlid(st, U)
        -- the market's own two batches decide (what you hold of them and the rest), not the part a pick's limits leave
        local held = lim.held or 0
        local rest = slid and 0 or TakeCheapest(ladder, ymax, under, FLIP.DIP_BATCHES * batch - held)
        if not slid and held + rest > batch and buyers > 0 and (below - rest) / (buyers / 24) <= FLIP.DEPTH_NEAR then
            -- What the first k of those batches are expected to earn. What you hold counts as bought at the cheapest price now:
            -- the first batch costs the same on both sides, so only units over it are an estimate
            local function Expected(k)
                local n = math_min(k * batch, held + rest)
                local _, paid = TakeCheapest(ladder, ymax, under, n - held)
                paid = paid + math_min(n, held) * ladder[1][1]
                return (FM.FlipOutcome({ kind = "dip", sell = z, rp = rp, batch = batch, batches = k, shallow = shallow,
                    wait = FM.FlipWait(true, below + held - n, buyers, slid, U) }, true, Dep(n, z), n, paid))
            end
            if not lim.one and (any or Expected(FLIP.DIP_BATCHES) > Expected(1)) then
                batches = FLIP.DIP_BATCHES
            else
                single = lim.one or "expected"
            end
        end
    end
    most = batches * batch
    if lim.maxUnits then most = any and lim.maxUnits or math_min(most, lim.maxUnits) end
    local top
    units, cost, top = TakeCheapest(ladder, ymax, under, most, lim.maxCost)
    if units < 1 then
        if ladder[1][1] <= ymax and not (under and ladder[1][1] >= under) then
            return nil, "the limits leave no buy"
        end
        return nil, shallow and "a shallow dip: no unit at 84% of the usual price or under"
            or "the dip is not deep enough for the margin"
    end
    local promised = units * z * cut - cost
    if promised < FLIP.MIN_PROFIT then return nil, "profit under 1s" end
    if shallow and not any then
        -- the market's lot decides (one batch of those units, also where two are bought: FRV-832 measured them so), not the
        -- part of it a pick's limits leave
        local _, lot = TakeCheapest(ladder, ymax, under, batch)
        if lot > FLIP.SHALLOW_COST then return nil, "a shallow dip: a buy over 10g" end
    end
    -- the units of others still under the target after its buy: how many hours of buyers the Dip waits behind
    local depth = below - units
    local wait, hours, depthHours = FM.FlipWait(st.commodity, depth, buyers, slid, U)
    if depthHours > FLIP.DEPTH_MAX and not any then
        return nil, string_format("%d units of others under the target: about %dh of buyers (a Dip waits behind 24h at most)",
            depth, math_floor(depthHours))
    end
    return finish({ kind = "dip", units = units, cost = cost, top = top, clear = z, sell = z, promised = promised, rp = rp,
        depth = depth, depthHours = depthHours, wait = wait, hours = hours, shallow = shallow or nil, batches = batches,
        slid = slid, single = single })
end

-- "next: 4 at 9g 29s" when the cheapest listing that stays is the wall's level, else "next: 1 at 1g 05s 09c, 2 more up
-- to 1g 30s 99c": what waits right above a flip listed now (Underpriced, Buy-out) at its list price (the Flip tab's and
-- a Flip pick's "List at"); a Buy-out with nothing left above: "nothing of others stays", with thin levels and no wall
-- above them: "next: 2 at 18s"; over a listing that stays (FRV-1025: buyers come for more than that one): "above 1 at 80s that
-- stays". price: a pick's own list price (nil: the row's)
function FM.FlipNextText(f, price)
    if not f or f.kind == "dip" then return "" end
    if f.kind == "buyout" and not f.next then return "nothing of others stays" end
    if not f.next then return "" end
    if (price or f.sell) > f.next then
        return string_format("above %s at %s that %s", FM.FormatCount(f.nextQty or 0), FM.FormatMoney(f.next), f.nextQty == 1 and "stays" or "stay")
    end
    if not f.wall then
        return string_format("next: %s at %s", FM.FormatCount(f.nextQty or 0), FM.FormatMoney(f.next))
    end
    if f.next >= f.wall or (f.support or 0) <= (f.nextQty or 0) then
        return string_format("next: %s at %s", FM.FormatCount(f.support or f.nextQty or 0), FM.FormatMoney(f.wall))
    end
    return string_format("next: %s at %s, %s more up to %s", FM.FormatCount(f.nextQty), FM.FormatMoney(f.next),
        FM.FormatCount(f.support - f.nextQty), FM.FormatMoney(f.wall))
end

-- An item vendors sell is never an AH flip (FRV-233): a vendor supplies it, which is the Vendor flips' and the vendor
-- picks' business, and the vendor's price caps what buyers pay on the AH. FM.VendorSold says what is known:
--   * a vendor sells it without a stock limit (or QuestieDB names a vendor nobody opened yet): no flip
--   * every vendor offer known has limited stock: a flip only of the levels cheaper than the cheapest such offer
-- "Exclude vendor flips" does not bring such an item back: the rule does not read the filters.
-- Returns the flip (FM.FlipRule, nil for none), why the vendors took a flip there would be otherwise (nil when they
-- took none), the limited vendor's price the flip stayed under (st.under, kept on the row), the rule's own reason
-- where it found none, and whether that is its listing (FM.FlipRule's fourth value); lim as FM.FlipRule. st.under is false
-- where no vendor limits it (not nil: st can be a copy over the item's kept signals)
local VENDOR_SOLD = "sold by vendors: a vendor flip, not an AH flip"
function FM.FlipOf(key, ladder, st, lim)
    local sold, unit = nil, nil
    if FM.VendorSold then sold, unit = FM.VendorSold(key) end
    st.under = false
    if not sold then
        local f, why, _, unfair = FM.FlipRule(ladder, st, lim)
        return f, nil, nil, why, unfair
    end
    local under = sold == "limited" and unit or nil
    if under then
        st.under = under
        local f, why, _, unfair = FM.FlipRule(ladder, st, lim)
        if f then return f, nil, under end
        st.under = false
        -- no flip under the vendor's price: the vendors' reason only where the AH alone would make one
        if not FM.FlipRule(ladder, st, lim) then
            st.under = under
            return nil, nil, under, why, unfair
        end
        st.under = under
        return nil, string_format("a vendor sells it for %s (limited stock): an AH flip only under that price",
            FM.FormatMoney(under)), under
    end
    local f, why, _, unfair = FM.FlipRule(ladder, st, lim)
    if not f then return nil, nil, nil, why, unfair end
    return nil, VENDOR_SOLD
end

-- Whether an item can be a flip: listed by others, and no gear whose random suffixes mix variants of different value
-- (gear never checked counts as such); p = FpView's. An estimate of the listings (the Market Data's, hours old, FRV-817) is
-- none to buy from
local function FlipItem(key, p)
    return p and p.ladder[1] and not p.approx and not FM.HasVariants(key) and not FM.SuffixUnknown(key) and true or false
end

-- Handed on to the files after this one
TC.FLIP, TC.BUYERS_NOW, TC.FRESH_MINUTES, TC.DemandOf, TC.FlipItem = FLIP, BUYERS_NOW, FRESH_MINUTES, DemandOf, FlipItem
