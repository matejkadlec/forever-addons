local _, FM = ...

-- Numbers of the market table (/ffm). After every deep scan, and on the first open after a reload:
--   crafts  profit per 1g invested, max price of the main material, min sell price, listed, sold ~12h
--   past    the same craft numbers averaged over the scans of the last 3 days
--   vendor  items a vendor sells for clearly less than they go for on the AH (with buyers)
--   flips   the flip rule (FM.FlipRule, FRV-135, FRV-279): cheap listings to relist now under the cheapest listing that
--           stays (Underpriced), a dip whose cheap units can all be bought and listed now (Buy-out), or a dip to buy
--           into and list once the price is back (Dip)
--   learn   every recipe still to learn, now or at a higher skill
-- Prices come from the exact ladders of the latest deep scan (r.last.fp, your own auctions left out).
-- One compact line of craft numbers per deep scan is kept for 72h in r.track.h; "Past 3 days"
-- averages them. Scans from before this version are filled in once from the stored records
-- (estimated ladders where no full ladder was kept, marked "~").
--
-- r.track.h entries: "<minutes36>|<flag>|<key>:<cost>:<sell>:<maxMat>:<onAH>:<rawSell>;..." (cost per craft,
-- sell per item after the usual-price cap, rawSell = before the cap)
--   flag "" = from a deep scan, "~" = estimated from records; numbers base36, "-" prefix when negative

-- Split by responsibility into trade/calc/*.lua (FRV-1070; one trade/Calc.lua until 1.229.3), loaded in the .toc's order:
-- Prices (this file: market views, prices, a material's reference price), CraftRows, Usual, FlipRule, Reading, SellShare,
-- Steps, Learn, FlipTab, Triggers, Pass, Light; the head of each says what it holds. The files share their top-level
-- locals as fields of FM.TradeCalc (TC): each file takes what it needs from the files before it at its top and hands on
-- what the files after it use at its end. What functions of several files assign to is a field, never a local:
--   * TC.reader: the pass that runs, for its one parse per item (Reading.lua); nil between passes
--   * TC.running: whether a pass runs; TC.planRequested, TC.planAuto: what makes it make a plan (Steps.lua)
--   * TC.passCrafts, TC.passByChar: the recipes of the pass (below); TC.storedNow: the history lines it stored
--     (CraftRows.lua); TC.judgeNow: the time it judges prices at (Steps.lua)
-- and so is what a file calls of a later one: TC.Reading (Reading.lua), TC.ComputeTrade, TC.StartAgain (Pass.lua)

FM.TradeCalc = {} -- the files of trade/calc/ share their top-level locals here
local TC = FM.TradeCalc

local Dec = FM.Dec
local type = type
local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_byte = string.byte
local string_gmatch = string.gmatch
local table_sort = table.sort

local AH_CUT = 0.05
local MARGIN = 1.10      -- max mat buy still leaves 10% profit
local BATCH = 5          -- material costs are priced for this many crafts, a row's for as many of them as the budget pays (CraftRows.lua)
local HISTORY_MIN = 72 * 60
local WINDOW_12H = 12 * 60
local CLEAN_GAP = 480    -- only scan intervals up to 8h tell sales apart from expiries
local MIN_COVER = 120    -- a sales rate needs at least 2h of such intervals
local VENDOR_MIN_PROFIT = 10
local FLIP_SLICE = 60    -- items per frame of the flip pass without the client's clock (FRV-567): each parses its records (FM.FlipSignals)

FM.TRADE = { AH_CUT = AH_CUT, MARGIN = MARGIN, BATCH = BATCH }

local function DecS(s)
    if s == nil or s == "" then return nil end
    if string_byte(s, 1) == 45 then -- "-"
        local n = Dec(string_sub(s, 2))
        return n and -n or nil
    end
    return Dec(s)
end

local function Minutes(seconds)
    return math_floor((seconds - FM.EPOCH) / 60)
end

---------------------------------------------------------------- market views
-- A view answers Get(key) -> { ladder = sorted {{unit, qty}} of others' auctions, qty = all listed,
-- own = your qty, ownMin, approx } or nil when nothing is listed. The latest scan's view also has ownLevels =
-- { [unit price] = units } of the auctions marked as yours.

local function ParseFps(s)
    if type(s) ~= "string" or s == "" then return nil end
    local levels, qty, own, ownMin, stacked = {}, 0, 0, nil, false
    local ownLevels = {}
    for tag, c, b in string_gmatch(s, "([^:,]*):([^:,]*):([^:,]*):%d") do
        local count = Dec(c) or 1
        local buyout = Dec(b) or 0
        if count > 1 then stacked = true end
        if count > 0 then
            qty = qty + count
            local unit = math_floor(buyout / count + 0.5)
            if tag == "@" then
                own = own + count
                ownLevels[unit] = (ownLevels[unit] or 0) + count
                if not ownMin or unit < ownMin then ownMin = unit end
            else
                levels[unit] = (levels[unit] or 0) + count
            end
        end
    end
    if qty == 0 then return nil end
    return { ladder = FM.SortedLevels(levels), qty = qty, own = own, ownMin = ownMin, stacked = stacked, ownLevels = ownLevels }
end
FM.ParseFps = ParseFps

local function FpView(last)
    local fp = type(last) == "table" and type(last.fp) == "table" and last.fp or {}
    local cache = {}
    local view = { t = last and last.t, source = type(last) == "table" and last.source or nil }
    -- the Market Data's prices (scan/MarketData.lua, FRV-817): each ladder is an estimate, whose units say nothing of stacks
    view.pack = view.source == "pack" or nil
    function view.Get(key)
        local c = cache[key]
        if c == nil then
            c = ParseFps(fp[key]) or false
            if c and view.pack then c.approx, c.stacked = true, nil end
            cache[key] = c
        end
        return c or nil
    end
    return view
end
FM.FpView = FpView

-- The same for a plan on the rows shown, kept with what it parsed until the next snapshot (FRV-770)
local function PlanView(last)
    local kept = FM.kept.view
    if not (kept and kept.last == last and kept.t == last.t and kept.fp == last.fp) then
        kept = { last = last, t = last.t, fp = last.fp, view = FpView(last) }
        FM.kept.view = kept
    end
    return kept.view
end

local function ParseLadderField(s)
    local out = {}
    for u, q in string_gmatch(s, "([^:/]+):([^:/]+)") do
        local unit, qty = Dec(u), Dec(q)
        if unit and qty and qty > 0 then out[#out + 1] = { unit, qty } end
    end
    return out
end

-- Ladder estimate from the record stats (min, qty within +5%/+20%, median), like the analyzer does
local function ApproxLadder(minPrice, qty, q5, q20, median)
    q5, q20, median = q5 or 0, q20 or 0, median or minPrice
    local pts = {
        { minPrice, math_max(1, math_floor(q5 / 2)) },
        { math_floor(minPrice * 1.05), math_max(0, q5 - math_floor(q5 / 2)) },
        { math_floor(minPrice * 1.2), math_max(0, q20 - q5) }
    }
    local rest = math_max(0, qty - q20)
    if rest > 0 then
        pts[#pts + 1] = { math_max(math_floor(minPrice * 1.2) + 1, median), math_floor(rest / 2) }
        pts[#pts + 1] = { math_max(math_floor(minPrice * 1.2) + 2, math_floor(median * 1.3)), rest - math_floor(rest / 2) }
    end
    local out = {}
    for _, p in ipairs(pts) do
        if p[2] > 0 then out[#out + 1] = p end
    end
    return out
end

-- Market of one item at an older scan, from its stored deep record
local function FromRecord(f)
    local qty = Dec(f[3]) or 0
    local minPrice = Dec(f[2])
    if qty <= 0 or not minPrice then return nil end
    local own = Dec(f[8]) or 0
    local ladder, approx
    if f[17] and f[17] ~= "" then
        ladder = ParseLadderField(f[17])
    else
        ladder = ApproxLadder(minPrice, qty, Dec(f[5]), Dec(f[6]), Dec(f[7]))
        approx = true
    end
    if own > 0 then
        -- the record only knows how much is yours and your cheapest price: take it out from there up
        local minOther = Dec(f[21])
        local ownMin = Dec(f[20]) or minPrice
        local left = own
        local kept = {}
        for _, level in ipairs(ladder) do
            local u, q = level[1], level[2]
            if not minOther or u < minOther then
                left = left - q
                q = 0
            elseif left > 0 and u >= ownMin then
                local take = math_min(q, left)
                left = left - take
                q = q - take
            end
            if q > 0 then kept[#kept + 1] = { u, q } end
        end
        ladder = kept
    end
    return { ladder = ladder, qty = qty, own = own, ownMin = Dec(f[20]), approx = approx }
end

-- View of the scan with record stamp "r<minutes36>", from the items' stored records: an older scan a merged record
-- holds (FRV-436) reads that record's state
local function RecordView(stamp, recordsOf)
    local view = { t = FM.Unstamp(string_sub(stamp, 2)), estimated = true }
    function view.Get(key)
        local idx = recordsOf(key)
        local f = idx[stamp] or idx.held[stamp]
        return f and FromRecord(f) or nil
    end
    return view
end

-- Stored deep records of an item indexed by stamp ("r..." -> expanded fields), and the older scans its merged records
-- hold (held: stamp -> the merged record, FM.HeldScans from the scan log), all of them in order (list), cached per pass
local function RecordIndex()
    local cache, own = {}, nil
    return function(key)
        local idx = cache[key]
        if idx then return idx end
        idx = { held = {}, list = FM.DetailRecords(FM.R().items[key]) }
        for _, f in ipairs(idx.list) do
            if string_byte(f[1], 1) == 114 then -- "r"
                idx[f[1]] = f
                local scans = FM.RecordScans(f)
                if scans > 1 then
                    own = own or FM.OwnScans(FM.R())
                    for _, stamp in ipairs(FM.HeldScans(own, f[1], scans, Dec(f[9]))) do idx.held[stamp] = f end
                end
            end
        end
        cache[key] = idx
        return idx
    end
end
FM.RecordView, FM.RecordIndex = RecordView, RecordIndex -- the view of an older scan, as "Past 3 days" builds it

---------------------------------------------------------------- prices

-- Average unit price of buying n from the cheapest levels; short = the ladder had fewer than n
local function BatchUnit(ladder, n)
    local need, total, last = n, 0, nil
    for _, level in ipairs(ladder) do
        local take = math_min(level[2], need)
        total = total + take * level[1]
        need = need - take
        last = level[1]
        if need <= 0 then return total / n, false end
    end
    if not last then return nil end
    return (total + need * last) / n, true
end

FM.BatchUnit = BatchUnit

-- The units of the ladder's levels under a price, at most n
local function UnitsUnder(ladder, price, n)
    local units = 0
    for _, level in ipairs(ladder) do
        if level[1] >= price or units >= n then break end
        units = units + level[2]
    end
    return math_min(units, n)
end

-- The price of the nth cheapest unit of a ladder; nil when it holds fewer
local function UnitAt(ladder, n)
    for _, level in ipairs(ladder) do
        n = n - level[2]
        if n <= 0 then return level[1] end
    end
    return nil
end

---------------------------------------------------------------- the reference price of a material (FRV-196)

local REF_MIN_PRICES = 3      -- prices of others the window needs, else it reaches further back
local REF_MAX_HOURS = 24      -- ... at most this far
local REF_STEP_MAX = 4 * 3600 -- a record's price stands until the next record, at most 4 hours (the feed writes an
                              -- unchanged item every 4 hours)
-- One far dearer snapshot is no price of the material (FRV-885: a single listing left at 10g of what costs 1s): a price
-- counts at most REF_DEAR times the window's middle price (half of the time it was at or under that) and REF_DEAR_USUAL
-- times the usual price, which holds an odd price that stood half of the window
local REF_DEAR, REF_DEAR_USUAL = 1.5, 3

-- The cheapest prices of others in an item's records (FM.DetailRecords) up to endT, oldest first: { t, price, index }
-- (price nil: no auction of others listed); a record that cannot tell (FM.OthersMin's nil, nil) is left out, the price before it
-- stands on
local function OthersSteps(key, endT, records)
    local steps = {}
    for i, f in ipairs(records) do
        local t = FM.Unstamp(string_sub(f[1] or "", 2))
        if t and t <= endT then
            local p, known = FM.OthersMin(f, key)
            if known ~= nil then steps[#steps + 1] = { t, p, i } end
        end
    end
    table_sort(steps, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[3] < b[3]) end)
    return steps
end

-- A reference price where your records are too few for one: the Market Data's average of its last 8 hours, as RefOf's pair
-- (FRV-817), held to the usual price like it; nil when it is over REF_MAX_HOURS from endT
local PACK_REF_HOURS = 8
local function PackRef(key, endT, usual)
    local item = FM.PackRecent and FM.PackRecent(key, endT, REF_MAX_HOURS)
    if not (item and item.ref) then return nil end
    return { usual and math_min(item.ref, REF_DEAR_USUAL * usual) or item.ref, PACK_REF_HOURS }
end

-- The average of the steps' prices from the window's start to endT, each weighted by the time until the next record
-- (an hour of 15-minute scans weighs as much as one hourly feed snapshot) and held under REF_DEAR: { average, the
-- window's hours }, or PackRef's with fewer than 3 prices in 24 hours. A window of `hours` holding fewer than 3 reaches back to
-- the third newest. usual: the item's usual price at endT, nil when none is known
local function RefOf(key, endT, hours, records, usual)
    local steps = OthersSteps(key, endT, records)
    local third
    local priced = 0
    for i = #steps, 1, -1 do
        if steps[i][2] then
            priced = priced + 1
            if priced == REF_MIN_PRICES then
                third = steps[i][1]
                break
            end
        end
    end
    if not third or third < endT - REF_MAX_HOURS * 3600 then return PackRef(key, endT, usual) end
    local since = math_min(endT - hours * 3600, third)
    local prices, weight = {}, 0 -- { price, the seconds it stood }
    for i, step in ipairs(steps) do
        if step[1] >= since and step[2] then
            local nextT = steps[i + 1] and steps[i + 1][1] or endT
            local w = math_min(nextT - step[1], REF_STEP_MAX)
            if w > 0 then prices[#prices + 1], weight = { step[2], w }, weight + w end
        end
    end
    if weight <= 0 then return nil end
    -- the most a price counts at: of the middle price by time, and of the usual one
    table_sort(prices, function(a, b) return a[1] < b[1] end)
    local most, stood = nil, 0
    for _, e in ipairs(prices) do
        stood = stood + e[2]
        if stood > weight / 2 then
            most = REF_DEAR * e[1]
            break
        end
    end
    if usual then most = math_min(most, REF_DEAR_USUAL * usual) end
    local sum = 0
    for _, e in ipairs(prices) do sum = sum + math_min(e[1], most) * e[2] end
    return { sum / weight, (endT - since) / 3600 }
end

-- A material's reference price (FRV-196): the time-weighted average of its cheapest price of others over the last
-- tableMatRefHours hours of records before endT (the latest snapshot's time), one far dearer price held (RefOf); second
-- value the hours it covers. nil when the setting is 0 or the records are too few. What a batch counts at is FM.BatchRef's
-- to say. Cached until the data, the setting or the snapshot changes
local refCache, refSig = {}, nil
function FM.MaterialRef(key, endT)
    local hours = tonumber(FM.GetSettings().tableMatRefHours) or 0
    if hours <= 0 or type(endT) ~= "number" or type(key) ~= "string" then return nil end
    local sig = FM.RowsVersion() .. "|" .. hours .. "|" .. endT
    if refSig ~= sig then refCache, refSig = {}, sig end
    local c = refCache[key]
    if c == nil then
        local e = TC.Reading(key, endT, hours)
        if e then
            c = e.ref
        else
            local records = FM.DetailRecords(FM.R().items[key])
            c = RefOf(key, endT, hours, records, (FM.UsualPrice(key, endT, records))) or false
        end
        refCache[key] = c
    end
    if not c then return nil end
    return c[1], c[2]
end

-- The least a unit of a material counts at when n of it are bought on the AH together (FRV-1143): its reference price, but
-- never more than the unit at REF_BATCHES times the batch costs in the listings now (ladder). The average is there for a few
-- cheap units with dear ones behind them; where that many are listed for less, the price has fallen and that price counts.
-- With fewer listed the reference price stands. Second value: the hours of the average; third: the place of the unit whose
-- price it is, nil for the average itself. nil as FM.MaterialRef. All that prices a material goes by it: MaterialUnit,
-- Picks' Buy (trade/picks/Supply.lua) and FM.PickRebuy (trade/PickLinks.lua)
local REF_BATCHES = 3
function FM.BatchRef(key, endT, ladder, n)
    local ref, hours = FM.MaterialRef(key, endT)
    if not ref then return nil end
    local place = REF_BATCHES * math_max(1, n)
    local there = UnitAt(ladder, place)
    if there and there < ref then return there, hours, math_ceil(place) end
    return ref, hours
end

-- The listings of an item in the latest snapshot, cheapest first (none: an empty list)
function FM.LadderNow(key)
    local last = FM.R().last
    local p = type(last) == "table" and PlanView(last).Get(key)
    return p and p.ladder or {}
end

-- The cheapest price of one record or rollup: others' when it knows them, else its minimum (only yours, or a record
-- that cannot tell yours apart); nil without any
local function RecordPrice(f, key)
    local others = FM.OthersMin(f, key)
    if others then return others end
    local p = Dec(f[2])
    return (p and p > 0) and p or nil
end

local function RollupPrice(f)
    local n, lowest = FM.RollupOthers(f)
    if n > 0 and lowest and lowest > 0 then return lowest end
    local p = Dec(f[4]) -- minMin: yours among them
    return (p and p > 0) and p or nil
end

-- The last price ForeverFreeMarket saw of an item (FRV-48, Auctionator's last price before): the cheapest price of its
-- newest record that has one, the per-scan records of 72 hours first, then the daily rollups (30 days) or a later day of
-- the Market Data (FRV-817), then the monthly ones (the month's average, FRV-882); nil when nothing in about 60 days had a
-- price (a month with a day in them counts whole). Cached until the data changes (FM.RowsVersion)
local LAST_DAYS = FM.LIMITS.lastSeenDays
local lastCache, lastVersion = {}, nil
-- The newest price of the records (FM.DetailRecords), nil when none has one
local function NewestPrice(records, key)
    for i = #records, 1, -1 do
        local price = RecordPrice(records[i], key)
        if price then return price end
    end
    return nil
end
function FM.LastPrice(key)
    if lastVersion ~= FM.RowsVersion() then lastCache, lastVersion = {}, FM.RowsVersion() end
    local cached = lastCache[key]
    if cached ~= nil then return cached or nil end
    local item = FM.R().items[key]
    local price
    -- the newest record first (FM.LatestRecord is cheap), then the older ones only when it has no price
    local latest = FM.LatestRecord(key)
    price = latest and RecordPrice(latest, key)
    if not price and latest then
        local e = TC.Reading(key)
        if e then
            price = e.last or nil
        else
            price = NewestPrice(FM.DetailRecords(item), key)
        end
    end
    if not price then
        local today = math_floor((FM.Now() - FM.EPOCH) / 86400)
        local newest
        for roll in string_gmatch(item and item.r or "", "[^;]+") do
            local f = FM.Split(roll, ",")
            local day = Dec(string_sub(f[1], 2))
            local p = day and day >= today - LAST_DAYS and RollupPrice(f)
            if p and (not newest or day > newest) then newest, price = day, p end
        end
        if not price then newest, price = FM.MonthSeen(item, today, true) end
        if FM.PackLast then
            local p, day = FM.PackLast(key)
            if p and (not newest or day > newest) then price = p end
        end
    end
    lastCache[key] = price or false
    return price
end

-- Price to list at: just under the cheapest auction of others (never under the lowest price an auction
-- can have: 1s for single items, the 4th return says the market sits at that floor); with none, your own
-- price or the last seen (an estimate, counted as today's)
local function SellPrice(key, view)
    local p = view.Get(key)
    if p and p.ladder[1] then
        local floor = FM.MinListPrice(key, p)
        local undercut = p.ladder[1][1] - 1
        return math_max(floor, undercut), "ah", p, undercut < floor
    end
    if p and p.ownMin then return p.ownMin, "own", p end
    if view.estimated then return nil, nil, p end
    local last = FM.LastPrice(key)
    if last then return last, "last", p end
    return nil, nil, p
end

-- Recipes of this pass (set by ComputeTrade): a material you can craft yourself is priced at the
-- cheaper of buying it and making it (Cured Light Hide from Light Hide + Salt, ...); the logged-in character's own
-- recipes (FRV-12: another character's craft uses that character's, CraftRow)
TC.passCrafts = {}
TC.passByChar = {} -- each character's own recipes of this pass (FRV-12, sources.byChar)
local MAX_DEPTH = 2

-- Buying a material you can craft saves the crafting time (FRV-69): it may cost this much more, as a share of the
-- craft price: its seconds of crafting per unit x the setting tableTimePct (% per second, default 2: a 3 s craft
-- allows 6%). 0 when the rate is 0 or the cast time is not known (the cheaper route then)
function FM.BuyAllowance(secondsPerUnit)
    local rate = FM.GetSettings().tableTimePct
    if type(secondsPerUnit) ~= "number" or type(rate) ~= "number" or rate <= 0 or secondsPerUnit <= 0 then return 0 end
    return secondsPerUnit * rate / 100
end

-- The one rule of buy or craft, for the table (MaterialUnit) and the plan (trade/picks/Supply.lua, per craft run, FRV-78):
-- buy when (buying - crafting) / crafting <= the allowance, else craft. Costs per unit (or both for the same units)
function FM.CraftBeatsBuying(craftCost, buyCost, secondsPerUnit)
    return buyCost > craftCost * (1 + FM.BuyAllowance(secondsPerUnit))
end

-- "3s", "1.5s": the seconds of crafting one unit
local function Seconds(s)
    if s >= 10 then return string.format("%.0fs", s) end
    return (string.format("%.1f", s):gsub("%.0$", "")) .. "s"
end

-- Why a material line buys or crafts a craftable material (FRV-69): "buying 4% dearer, saves 3s per unit" for one
-- it buys, "buying 17% dearer" for one it crafts; nil when buying is not dearer than crafting
function FM.BuyPremiumText(craftUnit, buyUnit, secondsPerUnit, bought)
    if type(craftUnit) ~= "number" or type(buyUnit) ~= "number" or craftUnit <= 0 or buyUnit <= craftUnit then return nil end
    local pct = (buyUnit - craftUnit) / craftUnit * 100
    local text = pct < 0.5 and "buying under 1% dearer" or string.format("buying %d%% dearer", math_floor(pct + 0.5))
    if bought and type(secondsPerUnit) == "number" and secondsPerUnit > 0 then
        text = text .. ", saves " .. Seconds(secondsPerUnit) .. " per unit"
    end
    return text
end

-- Seconds of crafting per unit of a priced material: its recipe's cast time per unit and its own crafted materials',
-- 0 for one bought or from a vendor; nil while a cast time of it is not known
local function MaterialSeconds(m)
    if m.src ~= "craft" then return 0 end
    if not m.secs then return nil end
    local total = m.secs
    for _, sub in ipairs(m.parts or {}) do
        local s = MaterialSeconds(sub)
        if s then total = total + s * (sub.n or 1) end
    end
    return total / (m.makes or 1)
end

-- Seconds one craft of a row takes (PPD, time per 1g): its own cast time plus crafting the materials it crafts
-- (FRV-69: none for a bought material); nil while its own cast time is not known, or ownDefault in its place when given
-- (a pick's time, FRV-368). Second value: the materials' part
function FM.CraftRowSeconds(row, ownDefault)
    local own = row.craft and FM.CraftSeconds and FM.CraftSeconds(row.craft) or ownDefault
    if not own then return nil end
    local mats = 0
    for _, m in ipairs(row.parts or {}) do
        local s = MaterialSeconds(m)
        if s then mats = mats + s * (m.n or 1) end
    end
    return own + mats, mats
end

-- Cost of one unit of a material: vendor (unlimited stock), the AH ladder for a batch of crafts,
-- or crafting it yourself from its own materials (learned recipes, up to 2 levels deep).
-- One a vendor sells is bought on the AH only as far as that is cheaper, the rest of the batch at the vendor (FRV-887):
-- src "ah" with atVendor = the units of the batch from the vendor, of = the batch, vendorUnit = their price; never short
-- One bought on the AH counts at least at FM.BatchRef: now = what the ladder asks then, refHours = the average's hours,
-- refAt = the place of the unit whose price it is (nil: the average itself)
-- A material priced as bought keeps its craft as craftAlt (the plan crafts the units the AH sells dearer), or
-- noCraft = why it cannot be crafted ("recipe not learned", { missing = key }) for the pick's tooltip.
-- crafts: the recipes by product (this pass's when nil); the item tooltip passes its own (trade/Cost.lua)
local function MaterialUnit(key, need, view, depth, crafts)
    depth = depth or 0
    crafts = crafts or TC.passCrafts
    local best
    local refUsed = false -- a reference price raised this material or one of its own (refUsed on the result)
    local vendorUnit, offer = FM.VendorUnit(key, false)
    if vendorUnit then best = { unit = vendorUnit, src = "vendor", where = offer and offer.where } end
    local p = view.Get(key)
    if p and p.ladder[1] then
        local onAH = vendorUnit and UnitsUnder(p.ladder, vendorUnit, need) or need
        local ahUnit, short = nil, nil
        if onAH > 0 then ahUnit, short = BatchUnit(p.ladder, onAH) end
        if ahUnit then
            -- one scan's few cheap units do not price the batch (FRV-196). The latest scan only (an older scan's view is
            -- estimated)
            local unit, now, ref, refHours, refAt = ahUnit, nil, nil, nil, nil
            if not view.estimated and not view.noRef then
                local last = FM.R().last
                ref, refHours, refAt = FM.BatchRef(key, view.t or (last and last.t), p.ladder, need)
            end
            if ref and ref > ahUnit then
                unit, now, refUsed = ref, ahUnit, true
            end
            if not best or unit < best.unit then
                local rest = need - onAH
                if rest > 0 then
                    unit = (onAH * unit + rest * vendorUnit) / need
                    now = now and (onAH * now + rest * vendorUnit) / need
                end
                best = { unit = unit, src = "ah", short = short, approx = p.approx, listed = p.qty - (p.own or 0),
                    now = now, refHours = now and refHours or nil, refAt = now and refAt or nil, atVendor = rest > 0 and rest or nil,
                    of = rest > 0 and need or nil, vendorUnit = rest > 0 and vendorUnit or nil }
            end
        end
    end
    local craft = depth < MAX_DEPTH and crafts[key]
    -- one made by using an item (FRV-544) is never a material's: one use in days does not supply a batch, so a Refined
    -- Deeprock Salt costs what the AH asks for it
    if craft and craft.useItem then craft = nil end
    local alt, noCraft
    if craft and craft.learned then
        -- makes: what one craft makes on average (a Legacy perk's extra results, FRV-412: FM.CraftYield), so the unit
        -- price, the seconds per unit and the crafts the need takes are averages too
        local makes = FM.CraftYield(craft)
        local runs = FM.CraftRunsFor(craft, need)
        local cost, parts, approx = 0, {}, false
        for i, g in ipairs(craft.reagents) do
            if g.key == key then cost = nil break end
            local m = MaterialUnit(g.key, g.n * runs, view, depth + 1, crafts)
            if not m then
                cost = nil
                noCraft = { missing = g.key }
                break
            end
            m.key, m.n = g.key, g.n
            parts[i] = m
            cost = cost + m.unit * g.n
            if m.approx or m.short then approx = true end
            if m.refUsed then refUsed = true end
        end
        if cost then
            local unit = cost / makes
            -- secs: one craft's seconds (cast time + the gap), nil while not known (FRV-69's allowance needs it)
            local secs = FM.CraftSeconds and FM.CraftSeconds(craft) or nil
            -- sure: what one craft makes for sure, the units a Picks plan crafts it for (FRV-477)
            -- spell and char: its recipe's cooldown for the plan (FRV-520, FM.CraftCooldown); stations, other: where it is
            -- crafted, for the plan's one camp station (FRV-1003, FM.CampPart in trade/picks/Camp.lua)
            alt = { unit = unit, src = "craft", parts = parts, recipe = craft.recipe, makes = makes, sure = craft.makes or 1,
                approx = approx, secs = secs, spell = craft.spell, char = craft.char, stations = craft.stations, other = craft.other }
            if not best or best.short or FM.CraftBeatsBuying(unit, best.unit, secs and secs / makes) then
                alt.buy = best
                best, alt = alt, nil
            end
        end
    elseif craft then
        noCraft = "recipe not learned"
    end
    if best then
        best.craftAlt, best.noCraft = alt, noCraft
        best.refUsed = refUsed or nil
        return best
    end
    if not view.estimated then
        local last = FM.LastPrice(key)
        if last then return { unit = last, src = "last", approx = true } end
    end
    return nil
end
FM.MaterialUnit = MaterialUnit

-- Whether a vendor supplies a priced material (MaterialUnit's) without limit: all of it, or the rest of the batch after the
-- few units the AH has cheaper (FRV-887)
function FM.FromVendor(m)
    return m.src == "vendor" or m.atVendor ~= nil
end

-- Handed on to the files after this one
TC.AH_CUT, TC.MARGIN, TC.BATCH, TC.HISTORY_MIN, TC.WINDOW_12H = AH_CUT, MARGIN, BATCH, HISTORY_MIN, WINDOW_12H
TC.CLEAN_GAP, TC.MIN_COVER, TC.VENDOR_MIN_PROFIT, TC.FLIP_SLICE = CLEAN_GAP, MIN_COVER, VENDOR_MIN_PROFIT, FLIP_SLICE
TC.DecS, TC.Minutes, TC.FpView, TC.PlanView, TC.RecordView = DecS, Minutes, FpView, PlanView, RecordView
TC.RecordIndex, TC.RefOf, TC.NewestPrice, TC.SellPrice = RecordIndex, RefOf, NewestPrice, SellPrice
TC.MAX_DEPTH, TC.MaterialUnit, TC.ApproxLadder = MAX_DEPTH, MaterialUnit, ApproxLadder
