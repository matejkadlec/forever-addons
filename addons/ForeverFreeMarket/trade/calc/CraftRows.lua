local _, FM = ...

-- A craft's row (its cost, sell price, profit, max prices), the line of craft numbers kept per deep scan ("Past 3 days")
-- and what an item sold per 12h by the scans
local TC = FM.TradeCalc

local Enc = FM.Enc
local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_byte = string.byte
local string_gmatch = string.gmatch
local table_concat = table.concat
local table_sort = table.sort

local AH_CUT, MARGIN, BATCH, HISTORY_MIN, WINDOW_12H = TC.AH_CUT, TC.MARGIN, TC.BATCH, TC.HISTORY_MIN, TC.WINDOW_12H
local CLEAN_GAP, MIN_COVER, DecS, Minutes, SellPrice = TC.CLEAN_GAP, TC.MIN_COVER, TC.DecS, TC.Minutes, TC.SellPrice
local MAX_DEPTH, MaterialUnit = TC.MAX_DEPTH, TC.MaterialUnit

---------------------------------------------------------------- crafts

-- What a way to learn a recipe costs at a pass's prices: a pattern on the AH its cheapest listing, a trainer or a
-- vendor its price, a vendor's pattern paid in items (route.costs, FRV-533) its gold plus each item's price, bought in
-- that number as a material is (never crafted); nil for none, also when one of the costs cannot be bought now: it has no
-- price (Merchant's Favor), only a last seen one, or fewer are listed than the vendor asks for
local function RoutePrice(route, view)
    if route.kind == "ah" then
        local pattern = view.Get(route.key)
        return pattern and pattern.ladder[1] and pattern.ladder[1][1]
    end
    if not route.costs then return route.price end
    local sum = route.gold or 0
    for _, c in ipairs(route.costs) do
        local m = c.key and MaterialUnit(c.key, c.n, view, MAX_DEPTH)
        if not m or m.src == "last" or m.short then return nil end
        sum = sum + m.unit * c.n
    end
    return sum
end

-- The materials of a number of crafts on a row, per craft: parts, cost, approx, refUsed. False when one has no price
-- (row.missing; parts: the ones before it). byProduct: the recipes that craft the materials (nil: the pass's)
local function PriceParts(row, view, crafts, byProduct)
    local craft = row.craft
    local cost, parts = 0, {}
    row.parts, row.cost, row.approx, row.refUsed, row.missing = parts, nil, nil, nil, nil
    -- another character's craft crafts its materials from that character's own recipes (FRV-12)
    local own = byProduct or craft.other and (TC.passByChar[craft.char] or {}) or nil
    for i, g in ipairs(craft.reagents) do
        local m = MaterialUnit(g.key, g.n * crafts, view, nil, own)
        if not m then
            row.missing = g.key
            return false
        end
        m.key, m.n = g.key, g.n
        parts[i] = m
        cost = cost + m.unit * g.n
        if m.approx or m.short then row.approx = true end
        if m.refUsed then row.refUsed = true end
    end
    row.cost = cost
    return true
end

-- A row's materials for as many crafts as the budget pays for, at least 1 and at most BATCH (FRV-1143): with 100g to spend
-- you make one craft of 90g, so the dearer units five of them would reach do not count. row.batch = those crafts,
-- row.batchCost = what they cost, row.batchMore = what one more would (nil at BATCH): what BatchStands asks. No budget: BATCH
-- crafts, as the lines of the history are priced ("Past 3 days"), which compare scans, not budgets
local function PriceBatch(row, view, budget, byProduct)
    row.batch, row.batchCost, row.batchMore = nil, nil, nil
    if not PriceParts(row, view, BATCH, byProduct) then return false end
    local n, cost, more = BATCH, BATCH * row.cost, nil
    if budget and cost > budget then
        -- fewer cost no more each, so what the budget pays for at this price it pays for; then one more at a time
        n, more = math_max(1, math_min(BATCH - 1, math_floor(budget / row.cost))), cost
        while n + 1 < BATCH do
            PriceParts(row, view, n + 1, byProduct)
            if (n + 1) * row.cost > budget then
                more = (n + 1) * row.cost
                break
            end
            n = n + 1
        end
        PriceParts(row, view, n, byProduct)
        cost = n * row.cost
    end
    row.batch, row.batchCost, row.batchMore = n, cost, more
    return true
end

-- Whether a budget pays for the crafts a row is priced for and for no more
local function BatchStands(row, budget)
    if not row.batch then return true end -- a material without a price: no budget changes that
    return (row.batch == 1 or row.batchCost <= budget) and not (row.batchMore and row.batchMore <= budget)
end

-- budget: FM.PlanFunds' (nil: priced for BATCH crafts); byProduct: as PriceParts (a row made without a pass)
local function CraftRow(craft, view, budget, byProduct)
    local row = { key = craft.key, craft = craft, learned = craft.learned }
    local sell, sellSrc, p, atFloor = SellPrice(craft.key, view)
    row.atFloor = atFloor
    row.floor = FM.MinListPrice(craft.key, p)
    row.qty = p and p.qty or 0
    row.own = p and p.own or 0
    row.sell, row.sellSrc = sell, sellSrc
    if not PriceBatch(row, view, budget, byProduct) then return row end
    -- recipe still to learn: the cheapest way (trainer, vendor or the pattern on the AH)
    if not craft.learned then
        -- the routes open at your skill now; for a recipe above it, every route
        local routes = (craft.learn and #craft.learn > 0) and craft.learn or craft.learnAll or {}
        -- a way that needs a reputation you do not have counts only when every way does (FRV-325)
        local lockedOnly = true
        -- every way's price now, for Learn's choice and Picks' (FRV-533)
        row.learnPrices = {}
        for _, route in ipairs(craft.learnAll or routes) do row.learnPrices[route] = RoutePrice(route, view) end
        for _, route in ipairs(routes) do
            local price = row.learnPrices[route]
            local locked = price and FM.RouteRepLocked and FM.RouteRepLocked(craft, route) and true or false
            if price and lockedOnly and not locked then
                -- the first way you can use replaces a locked one
                row.learnCost, row.learnAH, row.learnItems, row.learnRoute, lockedOnly = nil, nil, nil, nil, false
            end
            if price and (lockedOnly or not locked) and (not row.learnCost or price < row.learnCost) then
                row.learnCost = price
                -- the cheapest way is the pattern on the AH: the shopping list holds it (FRV-79)
                row.learnAH = route.kind == "ah" and route.key or nil
                row.learnItems = route.costs -- or the items the vendor is paid in (FRV-533)
                row.learnRoute = route -- where it is (FRV-622: which character is nearest, trade/Crafters.lua)
            end
        end
    end
    return FM.DeriveCraft(row)
end

-- A row's lost deposit per unit (row.depUnit, AddDeposit) in its min item sell and today's break-even
local function AddLostDeposit(row)
    if not row.depUnit then return end
    local add = row.depUnit / (1 - AH_CUT)
    row.minSell = row.minSell + add
    if row.breakEven then row.breakEven = row.breakEven + add end
end

-- Everything that follows from the sell price (again after the sell price was capped)
function FM.DeriveCraft(row)
    local craft, sell, cost, parts = row.craft, row.sell, row.cost, row.parts
    if not sell or not cost then return row end
    -- per craft and per unit at what one craft makes on average (FRV-412: Master Chef's extra results)
    local makes = FM.CraftYield(craft)
    local net = sell * makes * (1 - AH_CUT)
    row.net = net
    row.profit = net - cost
    row.p1g = cost > 0 and row.profit / cost * 10000 or nil
    row.minSell = cost / (makes * (1 - AH_CUT))
    -- main material: the biggest share of the cost among the ones bought on the AH
    local main
    for _, m in ipairs(parts) do
        if not FM.FromVendor(m) and (not main or m.unit * m.n > main.unit * main.n) then main = m end
    end
    if main then
        row.mainKey = main.key
        row.maxMat = (net / MARGIN - (cost - main.unit * main.n)) / main.n
        -- min item sell and max mat buy work as a pair: materials bought at up to the max price still
        -- break even at the min sell price (= sell price / 1.1). Today's break-even stays in the tooltip.
        row.breakEven = row.minSell
        if row.maxMat > main.unit then row.minSell = math_max(row.minSell, sell / MARGIN) end
    end
    AddLostDeposit(row) -- (a row worked out again that has its deposit: a pick's Result per craft, FRV-784)
    -- recipe still to learn: after how many crafts it pays back
    if row.learnCost and row.profit > 0 then row.payback = row.learnCost / row.profit end
    return row
end

-- What DeriveCraft works out from a row's cost and sell price, and the deposit counted on it
local DERIVED = { "net", "profit", "p1g", "minSell", "mainKey", "maxMat", "breakEven", "payback", "depUnit", "depHours", "depWhy" }

-- The rows of a pass (out.crafts, out.learn and each row's variants) priced for a budget (FRV-1143): a plan alone keeps the
-- rows of the pass before (FM.RowsStand), and what you have to spend is none of what those stand on. One whose crafts it
-- changes is made anew, with all rows of its product (they share row.variants), as a whole pass would make it: the old
-- ones stay as they were for the numbers still shown and your frozen picks. Nothing changed: the lists stay the same tables
local function RefitRows(out, view, budget)
    local fresh, any = {}, false
    local function Fit(row, stands)
        local new = {}
        for k, v in pairs(row) do new[k] = v end
        if stands then return new end
        for _, field in ipairs(DERIVED) do new[field] = nil end
        PriceBatch(new, view, budget)
        FM.DeriveCraft(new)
        if new.learned == false and FM.LearnRoute then FM.LearnRoute(new, view) end -- the days until it is paid back
        return new
    end
    local function Group(row)
        if fresh[row] then return end
        local group = row.variants or { row }
        local stand = true
        for _, r in ipairs(group) do stand = stand and BatchStands(r, budget) end
        local all = {}
        for i, r in ipairs(group) do
            all[i] = stand and r or Fit(r, BatchStands(r, budget))
            fresh[r] = all[i]
            if not stand and r.variants then all[i].variants = all end
        end
        any = any or not stand
    end
    for _, name in ipairs({ "crafts", "learn" }) do
        for _, row in ipairs(out[name] or {}) do Group(row) end
    end
    if not any then return end
    for _, name in ipairs({ "crafts", "learn" }) do
        local rows = {}
        for i, row in ipairs(out[name] or {}) do rows[i] = fresh[row] or row end
        out[name] = out[name] and rows
    end
end

local function EncodeRows(rows)
    local parts = {}
    for _, row in ipairs(rows) do
        if row.cost or row.qty > 0 then
            parts[#parts + 1] = table_concat({ row.key, Enc(row.cost), Enc(row.sell), Enc(row.maxMat), Enc(row.qty),
                Enc(row.capped or row.sell) }, ":")
        end
    end
    return table_concat(parts, ";")
end

local function Track()
    local r = FM.R()
    if type(r.track) ~= "table" then r.track = {} end
    if type(r.track.h) ~= "table" then r.track.h = {} end
    return r.track
end

local function EntryMinutes(entry)
    return Dec(entry:match("^([^|]*)")) or 0
end

local function PruneHistory(h, nowMinutes)
    table_sort(h, function(a, b) return EntryMinutes(a) < EntryMinutes(b) end)
    local cutoff = nowMinutes - HISTORY_MIN
    local drop = 0
    while drop < #h and EntryMinutes(h[drop + 1]) < cutoff do drop = drop + 1 end
    if drop > 0 then
        for i = 1, #h - drop do h[i] = h[i + drop] end
        for i = #h, #h - drop + 1, -1 do h[i] = nil end
    end
end

-- The scans whose line the pass that runs has stored, by minutes, with the line's flag: one that starts again (FRV-568)
-- stores them anew from its new rows, so every scan keeps its one line
TC.storedNow = {}

local function AddHistory(minutes, flag, rows)
    local h = Track().h
    local at = #h + 1
    for i, entry in ipairs(h) do
        if EntryMinutes(entry) == minutes then
            if not TC.storedNow[minutes] then return end
            at = i
        end
    end
    h[at] = Enc(minutes) .. "|" .. (flag or "") .. "|" .. EncodeRows(rows)
    TC.storedNow[minutes] = flag or ""
end

-- Averages of the stored craft numbers over the last 72h: key -> { cost, sell, maxMat, qty, sellMin, sellMax, n, est }
-- pause: called after every scan, where the work may wait for the next frame (FRV-867)
local function Averages(nowMinutes, pause)
    local sums = {}
    local scans, estimated, since = 0, 0, nil
    for _, entry in ipairs(Track().h) do
        local stamp, flag, body = entry:match("^([^|]*)|([^|]*)|(.*)$")
        local minutes = Dec(stamp)
        if minutes and minutes >= nowMinutes - HISTORY_MIN and minutes <= nowMinutes then
            scans = scans + 1
            if flag == "~" then estimated = estimated + 1 end
            if not since or minutes < since then since = minutes end
            for row in string_gmatch(body, "[^;]+") do
                local f = FM.Split(row, ":")
                local s = sums[f[1]]
                if not s then
                    s = { n = 0, est = 0, sum = {}, cnt = {} }
                    sums[f[1]] = s
                end
                s.n = s.n + 1
                if flag == "~" then s.est = s.est + 1 end
                for i = 2, 5 do
                    local v = DecS(f[i])
                    if v then
                        s.sum[i] = (s.sum[i] or 0) + v
                        s.cnt[i] = (s.cnt[i] or 0) + 1
                    end
                end
                local sell = DecS(f[3])
                if sell then
                    if not s.sellMin or sell < s.sellMin then s.sellMin = sell end
                    if not s.sellMax or sell > s.sellMax then s.sellMax = sell end
                end
                local raw = DecS(f[6]) or sell
                if raw then
                    if not s.rawMin or raw < s.rawMin then s.rawMin = raw end
                    if not s.rawMax or raw > s.rawMax then s.rawMax = raw end
                end
            end
            if pause then pause() end
        end
    end
    local out = {}
    for key, s in pairs(sums) do
        local function avg(i) return s.cnt[i] and s.sum[i] / s.cnt[i] or nil end
        -- a scan without the item listed counts as 0 on the AH
        out[key] = { cost = avg(2), sell = avg(3), maxMat = avg(4), qty = (s.sum[5] or 0) / math_max(scans, 1),
            sellMin = s.sellMin, sellMax = s.sellMax, rawMin = s.rawMin, rawMax = s.rawMax, n = s.n, est = s.est }
    end
    return out, scans, estimated, since
end

---------------------------------------------------------------- sales

-- Units sold per 12h over a window, from the deep scan diffs (sold + half of "sold or expired");
-- only intervals up to 8h count. Returns rate, covered minutes (nil rate below 2h of coverage) and the minute from which
-- the same records give another rate: the oldest one counted leaves the window, or one stamped later than now comes in.
-- records: the item's detail records as FM.DetailRecords expanded them, when the caller has them already (the Database
-- tab, FRV-77: one parse per item); an unchanged record's gap is its field 9 there and it sold nothing
local function SoldPer12h(key, nowMinutes, window, records)
    local since = nowMinutes - window
    local sold, cover, oldest, later = 0, 0, math_huge, math_huge
    records = records or FM.DetailRecords(FM.R().items[key])
    for i = #records, 1, -1 do -- (the newest last: the window is over at the first record before it)
        local f = records[i]
        local minutes = Dec(string_sub(f[1], 2))
        if minutes and minutes <= since then break end
        if minutes and string_byte(f[1], 1) == 114 then -- "r"
            local gap = Dec(f[9])
            if minutes > nowMinutes then
                later = minutes
            elseif gap and gap > 0 and gap <= CLEAN_GAP then
                cover, oldest = cover + gap, minutes
                if not f.unchanged then
                    sold = sold + (Dec(f[10]) or 0) + 0.5 * (Dec(f[13]) or 0)
                end
            end
        end
    end
    local changes = math_min(oldest + window, later)
    if cover < MIN_COVER then return nil, cover, changes end
    return sold * WINDOW_12H / cover, cover, changes
end
FM.SoldPer12h = SoldPer12h

-- The scans a sales rate can count (FRV-417: why a plan has no pick yet): the deep scans and feed imports of the last
-- 3 days and the minutes of their intervals up to 8 hours, as SoldPer12h counts an item's. Returns the scans, the
-- covered minutes and the minutes a sales rate needs (2 hours). The summary line, its tooltip and the empty list ask on
-- each draw: the answer is kept while the scan log and the minute stay the same
local scanCoverMemo = {}
function FM.ScanCover(nowMinutes)
    nowMinutes = nowMinutes or Minutes(FM.Now())
    local scans = FM.R().scans
    local memo = scanCoverMemo
    if memo.scans == scans and memo.count == (type(scans) == "table" and #scans or 0) and memo.now == nowMinutes
        and memo.last == (type(scans) == "table" and scans[#scans] or nil) then
        return memo.n, memo.cover, MIN_COVER
    end
    local stamps = {}
    for _, scan in ipairs(type(scans) == "table" and scans or {}) do
        local stamp = type(scan) == "string" and string_byte(scan, 1) == 114 and scan:match("^r([^,]+)") -- "r": a deep scan
        local minutes = stamp and Dec(stamp)
        if minutes then stamps[#stamps + 1] = minutes end
    end
    table_sort(stamps)
    local n, cover = 0, 0
    for i, minutes in ipairs(stamps) do
        if minutes > nowMinutes - HISTORY_MIN and minutes <= nowMinutes then
            n = n + 1
            local gap = i > 1 and minutes - stamps[i - 1] or 0
            if gap > 0 and gap <= CLEAN_GAP then cover = cover + gap end
        end
    end
    scanCoverMemo = { scans = scans, count = type(scans) == "table" and #scans or 0, now = nowMinutes,
        last = type(scans) == "table" and scans[#scans] or nil, n = n, cover = cover }
    return n, cover, MIN_COVER
end

-- The same rate by the Market Data (FRV-817): what left the house on its average full day; nil without it
local function PackPer12h(key)
    local left = FM.PackPerDay and FM.PackPerDay(key)
    return left and left / 2 or nil
end

-- Sold ~12h for the latest numbers: the last 12h, or the last 3 days when 12h has too little coverage, or the Market
-- Data's days when your scans of 3 days have too little. The 4th value: until which minute it holds (SoldPer12h)
local function SoldLatest(key, nowMinutes, records)
    records = records or FM.DetailRecords(FM.R().items[key])
    local rate, cover, changes = SoldPer12h(key, nowMinutes, WINDOW_12H, records)
    if rate then return rate, false, cover, changes end
    rate, cover, changes = SoldPer12h(key, nowMinutes, HISTORY_MIN, records)
    rate = rate or PackPer12h(key)
    return rate, rate ~= nil, cover, changes
end

-- Handed on to the files after this one
TC.CraftRow, TC.AddLostDeposit, TC.Track, TC.EntryMinutes = CraftRow, AddLostDeposit, Track, EntryMinutes
TC.RefitRows, TC.PriceBatch = RefitRows, PriceBatch
TC.PruneHistory, TC.AddHistory, TC.Averages, TC.SoldPer12h = PruneHistory, AddHistory, Averages, SoldPer12h
TC.SoldLatest, TC.PackPer12h = SoldLatest, PackPer12h
