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

local Enc, Dec = FM.Enc, FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_byte = string.byte
local string_gmatch = string.gmatch
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

local AH_CUT = 0.05
local MARGIN = 1.10      -- max mat buy still leaves 10% profit
local BATCH = 5          -- material costs are priced for this many crafts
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
    function view.Get(key)
        local c = cache[key]
        if c == nil then
            c = ParseFps(fp[key]) or false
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

---------------------------------------------------------------- the reference price of a material (FRV-196)

local REF_MIN_PRICES = 3      -- prices of others the window needs, else it reaches further back
local REF_MAX_HOURS = 24      -- ... at most this far
local REF_STEP_MAX = 4 * 3600 -- a record's price stands until the next record, at most 4 hours (the feed writes an
                              -- unchanged item every 4 hours)
-- One far dearer snapshot is no price of the material (FRV-885: a single listing left at 10g of what costs 1s): a price
-- counts at most REF_DEAR times the window's middle price (half of the time it was at or under that) and REF_DEAR_USUAL
-- times the usual price, which holds an odd price that stood half of the window
local REF_DEAR, REF_DEAR_USUAL = 1.5, 3

local Reading -- what the running pass reads of an item's records, all at once (FRV-566, below)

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

-- The average of the steps' prices from the window's start to endT, each weighted by the time until the next record
-- (an hour of 15-minute scans weighs as much as one hourly feed snapshot) and held under REF_DEAR: { average, the
-- window's hours }, or nil with fewer than 3 prices in 24 hours. A window of `hours` holding fewer than 3 reaches back to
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
    if not third or third < endT - REF_MAX_HOURS * 3600 then return nil end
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
-- value the hours it covers. nil when the setting is 0 or the records are too few. A material bought on the AH costs at
-- least this much (MaterialUnit, Picks' Buy). Cached until the data, the setting or the snapshot changes
local refCache, refSig = {}, nil
function FM.MaterialRef(key, endT)
    local hours = tonumber(FM.GetSettings().tableMatRefHours) or 0
    if hours <= 0 or type(endT) ~= "number" or type(key) ~= "string" then return nil end
    local sig = FM.RowsVersion() .. "|" .. hours .. "|" .. endT
    if refSig ~= sig then refCache, refSig = {}, sig end
    local c = refCache[key]
    if c == nil then
        local e = Reading(key, endT, hours)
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
-- newest record that has one, the per-scan records of 72 hours first, then the daily rollups of 60 days; nil when
-- nothing in 60 days had a price. Cached until the data changes (FM.RowsVersion)
local LAST_DAYS = FM.LIMITS.rollupDays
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
        local e = Reading(key)
        if e then
            price = e.last or nil
        else
            price = NewestPrice(FM.DetailRecords(item), key)
        end
    end
    if not price and item and item.r then
        local today = math_floor((FM.Now() - FM.EPOCH) / 86400)
        local newest
        for roll in string_gmatch(item.r, "[^;]+") do
            local f = FM.Split(roll, ",")
            local day = Dec(string_sub(f[1], 2))
            local p = day and day >= today - LAST_DAYS and RollupPrice(f)
            if p and (not newest or day > newest) then newest, price = day, p end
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
local passCrafts = {}
local passByChar = {} -- each character's own recipes of this pass (FRV-12, sources.byChar)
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

-- Seconds one craft of a row takes (PPH, time per 1g): its own cast time plus crafting the materials it crafts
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
-- A material priced as bought keeps its craft as craftAlt (the plan crafts the units the AH sells dearer), or
-- noCraft = why it cannot be crafted ("recipe not learned", { missing = key }) for the pick's tooltip.
-- crafts: the recipes by product (this pass's when nil); the item tooltip passes its own (trade/Cost.lua)
local function MaterialUnit(key, need, view, depth, crafts)
    depth = depth or 0
    crafts = crafts or passCrafts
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
            -- never under its reference price (FRV-196): one scan's cheap units do not price the batch. The latest
            -- scan only (an older scan's view is estimated); now = what the ladder asks, refHours = the window
            local unit, now, ref, refHours = ahUnit, nil, nil, nil
            if not view.estimated and not view.noRef then
                local last = FM.R().last
                ref, refHours = FM.MaterialRef(key, view.t or (last and last.t))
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
                    now = now, refHours = now and refHours or nil, atVendor = rest > 0 and rest or nil,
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

local function CraftRow(craft, view)
    local row = { key = craft.key, craft = craft, learned = craft.learned }
    local sell, sellSrc, p, atFloor = SellPrice(craft.key, view)
    row.atFloor = atFloor
    row.floor = FM.MinListPrice(craft.key, p)
    row.qty = p and p.qty or 0
    row.own = p and p.own or 0
    row.sell, row.sellSrc = sell, sellSrc
    local cost = 0
    local parts = {}
    -- another character's craft crafts its materials from that character's own recipes (FRV-12)
    local own = craft.other and (passByChar[craft.char] or {}) or nil
    for i, g in ipairs(craft.reagents) do
        local m = MaterialUnit(g.key, g.n * BATCH, view, nil, own)
        if not m then
            row.missing = g.key
            row.parts = parts
            return row
        end
        m.key, m.n = g.key, g.n
        parts[i] = m
        cost = cost + m.unit * g.n
        if m.approx or m.short then row.approx = true end
        if m.refUsed then row.refUsed = true end
    end
    row.parts = parts
    row.cost = cost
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
local storedNow = {}

local function AddHistory(minutes, flag, rows)
    local h = Track().h
    local at = #h + 1
    for i, entry in ipairs(h) do
        if EntryMinutes(entry) == minutes then
            if not storedNow[minutes] then return end
            at = i
        end
    end
    h[at] = Enc(minutes) .. "|" .. (flag or "") .. "|" .. EncodeRows(rows)
    storedNow[minutes] = flag or ""
end

-- Averages of the stored craft numbers over the last 72h: key -> { cost, sell, maxMat, qty, sellMin, sellMax, n, est }
local function Averages(nowMinutes)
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
-- only intervals up to 8h count. Returns rate, covered minutes (nil rate below 2h of coverage).
-- records: the item's detail records as FM.DetailRecords expanded them, when the caller has them already (the Database
-- tab, FRV-77: one parse per item); an unchanged record's gap is its field 9 there and it sold nothing
local function SoldPer12h(key, nowMinutes, window, records)
    local since = nowMinutes - window
    local sold, cover = 0, 0
    for _, f in ipairs(records or FM.DetailRecords(FM.R().items[key])) do
        if string_byte(f[1], 1) == 114 then -- "r"
            local minutes = Dec(string_sub(f[1], 2))
            if minutes and minutes > since and minutes <= nowMinutes then
                local gap = Dec(f[9])
                if gap and gap > 0 and gap <= CLEAN_GAP then
                    cover = cover + gap
                    if not f.unchanged then
                        sold = sold + (Dec(f[10]) or 0) + 0.5 * (Dec(f[13]) or 0)
                    end
                end
            end
        end
    end
    if cover < MIN_COVER then return nil, cover end
    return sold * WINDOW_12H / cover, cover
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

-- Sold ~12h for the latest numbers: the last 12h, or the last 3 days when 12h has too little coverage
local function SoldLatest(key, nowMinutes, records)
    records = records or FM.DetailRecords(FM.R().items[key])
    local rate, cover = SoldPer12h(key, nowMinutes, WINDOW_12H, records)
    if rate then return rate, false, cover end
    rate, cover = SoldPer12h(key, nowMinutes, HISTORY_MIN, records)
    return rate, rate ~= nil, cover
end

---------------------------------------------------------------- usual price (flips)

local DAY0 = time({ year = 2020, month = 1, day = 1, hour = 0 }) -- local days, counted from 2020-01-01
-- The days a usual price reads (UsualPrice, FlipSignals' u7d): the 7 days before today, a price on 3 of them at least
-- (8 days until 1.139, FRV-487); in FM.FLIP too, for the Flip tab's empty text (FRV-419)
local USUAL_DAYS, USUAL_MIN_DAYS = 7, 3

local function DayOf(seconds)
    return math_floor((seconds - DAY0) / 86400)
end
-- The local day a daily rollup counts on: rollups are of UTC days
local function RollupDay(utcDay)
    return DayOf(FM.EPOCH + utcDay * 86400 + 43200)
end
-- The newest day whose scans leave the 72 hours of records before today is over (FM.PruneDetail): three days ago
local function FoldDay()
    return DayOf(FM.Now() - FM.LIMITS.detailHours * 3600)
end
-- The local day of a scan (minutes since FM.EPOCH) and, up to FoldDay, the day it counts on once folded, else nil. The
-- usual prices count such a scan there from the start, at its day's average, as its rollup will: so a price does not
-- move while a day's scans leave the records one by one (FRV-886)
local function ScanDay(minutes, foldDay)
    local day = DayOf(FM.EPOCH + minutes * 60)
    return day, day <= foldDay and RollupDay(math_floor(minutes / 1440)) or nil
end
-- the day the usual price's window moves on (the Items tab's pass follows it, FRV-77); the price watch's "Cheapest
-- of the last N days" counts the same days (FRV-150, trade/Watch.lua)
FM.UsualDay = DayOf

local function Median(list)
    if #list == 0 then return nil end
    table_sort(list)
    return list[math_floor(#list / 2) + 1]
end

-- What an item's records and rollups say of its cheapest price by local day: { today, ours = { [day] = our scans'
-- minimums, of the days whose scans are all in the records }, folded = { [day] = true: one with scans in its rollup or
-- that the fold reaches today }, todays = today's scans' minimums, sums, counts = { [day] = the sum of all its scans'
-- minimums and their number, of the rollup and the records alike } }, the days before today as far as the usual price
-- reads. The day the 72 hours of the records end in has both: folding takes a record out of them (FM.PruneDetail), so no
-- scan counts twice (FRV-786). records: FM.DetailRecords(item) when the caller has it already
local function DayLows(key, now, records)
    local today, foldDay = DayOf(now), FoldDay()
    local ours, folded = {}, {}
    local todays = {}
    local sums, counts = {}, {}
    local function Add(day, sum, count)
        sums[day], counts[day] = (sums[day] or 0) + sum, (counts[day] or 0) + count
    end
    local item = FM.R().items[key]
    for _, f in ipairs(records or FM.DetailRecords(item)) do
        local minutes = Dec(string_sub(f[1], 2))
        local minPrice = Dec(f[2])
        if minutes and minPrice then
            local day, foldsTo = ScanDay(minutes, foldDay)
            if day == today then todays[#todays + 1] = minPrice end
            local on = foldsTo or day
            if on >= today - USUAL_DAYS and on < today then
                -- a merged record counts once per scan it holds, as in the rollup (FRV-436)
                local scans = FM.RecordScans(f)
                Add(on, scans * minPrice, scans)
                if foldsTo then
                    folded[on] = true
                else
                    local list = ours[day] or {}
                    ours[day] = list
                    list[#list + 1] = minPrice
                end
            end
        end
    end
    for roll in string_gmatch(item and item.r or "", "[^;]+") do
        local f = FM.Split(roll, ",")
        local utcDay, nMin, sumMin = Dec(string_sub(f[1], 2)), Dec(f[3]), Dec(f[5])
        if utcDay and nMin and nMin > 0 and sumMin then
            local day = RollupDay(utcDay)
            if day >= today - USUAL_DAYS and day < today then
                Add(day, sumMin, nMin)
                folded[day] = true
            end
        end
    end
    return { today = today, ours = ours, folded = folded, todays = todays, sums = sums, counts = counts }
end

-- The average cheapest price of each of those days that has one over all its scans, folded into its rollup or not,
-- { [day] = copper } (FRV-746: the weighted week of a recipe, trade/Week.lua; FRV-786)
local function DayAverages(lows)
    local averages = {}
    for day, sum in pairs(lows.sums) do averages[day] = sum / lows.counts[day] end
    return averages
end

-- Median of the daily lowest prices of the last 7 days (today left out; of an even number of days the lower of the two
-- in the middle: an item's first days are its dear ones, FRV-781) and of the last 2 of them, and today's: the median of
-- today's scans' minimums so far (FRV-214, nil before today's first scan; it never counts for the usual). The 4th value:
-- on how many of the 7 days it has a price; nil for all four under 3 of them.
-- Per day: the median of our scans' minimums while all of them are in the records (yesterday and the day before), else
-- their average, folded into the daily rollup or not: the day three days ago is folded scan by scan while today runs, and
-- its median would follow what is left of it (FRV-886). No other source (FRV-48: Auctionator's daily lows filled the days
-- without either until 1.32)
local function UsualOf(lows)
    local today, ours, folded, todays = lows.today, lows.ours, lows.folded, lows.todays
    local values, recent = {}, {}
    for day = today - USUAL_DAYS, today - 1 do
        local v
        if folded[day] then
            v = lows.sums[day] / lows.counts[day]
        elseif ours[day] then
            v = Median(ours[day])
        end
        if v then
            values[#values + 1] = v
            if day >= today - 2 then recent[#recent + 1] = v end
        end
    end
    if #values < USUAL_MIN_DAYS then return nil end
    table_sort(values)
    return values[math_floor((#values + 1) / 2)], Median(recent), todays[1] and Median(todays) or nil, #values
end

-- The usual price of an item at now (UsualOf); records: its FM.DetailRecords when the caller has them already (the Items
-- tab, FRV-77)
local function UsualPrice(key, now, records)
    return UsualOf(DayLows(key, now, records))
end
FM.UsualPrice = UsualPrice

-- Whether a row's usual price comes from all 7 days. Only then is a price under it a dip that Picks may wait for
-- (FRV-781): from 3 to 6 days it is about a third too high at the median, so an ordinary price looks like a dip. A flip
-- row has the days of its 7 days' price apart (weekDays): its usual price may be the 72h median, which counts no days
function FM.UsualFullWeek(row)
    return (row.weekDays or row.usualDays or 0) >= USUAL_DAYS
end

-- " (from 4 days)" after a usual price that comes from fewer than 7 days, else ""
function FM.UsualDaysText(days)
    if not days or days < 1 or days >= USUAL_DAYS then return "" end
    return string_format(" (from %d day%s)", days, days == 1 and "" or "s")
end

-- An item's history at its daily averages (FM.WeighDays, trade/Week.lua), nil with too few days
local function HistoryOf(averages, usual, today)
    return FM.WeighDays and (FM.WeighDays(averages, usual, today)) or nil
end

-- On how many of the USUAL_DAYS days before today a deep scan or a feed import was saved (FRV-419: the Flip tab's
-- empty text; a usual price needs USUAL_MIN_DAYS of them). The answer is kept while the scan log and the day stay
local scanDaysMemo = {}
function FM.ScanDays(now)
    local today = DayOf(now or FM.Now())
    local scans = FM.R().scans
    local count = type(scans) == "table" and #scans or 0
    local last = type(scans) == "table" and scans[count] or nil
    local memo = scanDaysMemo
    if memo.scans == scans and memo.count == count and memo.last == last and memo.today == today then return memo.days end
    local seen, days = {}, 0
    for _, scan in ipairs(type(scans) == "table" and scans or {}) do
        local stamp = type(scan) == "string" and string_byte(scan, 1) == 114 and scan:match("^r([^,]+)") -- "r": a deep scan
        local minutes = stamp and Dec(stamp)
        local day = minutes and DayOf(FM.EPOCH + minutes * 60)
        if day and day >= today - USUAL_DAYS and day < today and not seen[day] then
            seen[day] = true
            days = days + 1
        end
    end
    scanDaysMemo = { scans = scans, count = count, last = last, today = today, days = days }
    return days
end

---------------------------------------------------------------- the flip rule (FRV-135)
-- Three strategies, measured on the saved data and backtested in FRV-137 and FRV-274: Confluence "ForeverFreeMarket Flip:
-- the strategies and the rule (Underpriced, Buy-out, Dip), with the backtest",
-- https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24641538 (every constant
-- with its reason). tools/fm_analyze.py flips measures them again on later data (FRV-139); its port of FM.FlipRule is
-- held to this one by tests/fixtures/flip_cases.txt.
--   Underpriced  cheap units of others under a wall (the first price above them where 3 units or 10% of the listed wait,
--                at least 85% of the usual price): buy them, the k cheapest price levels in full, when they fit one
--                listing's buyers, and list now just under the cheapest listing that stays (FRV-172: never above a
--                listing of others that stays after the buy), at most 110% of the usual price. Until 1.72 the cap
--                followed today's price and the last 2 days' when they were higher (FRV-214): on the saved data of
--                FRV-137 the rows that lifted made the Underpriced flips lose (-6% on 85 rows; without them +21%).
--                Its listing is counted at 55% sold in 8h, a commodity's at 80% (FRV-356, measured in FRV-342; every
--                other flip listed now keeps 75% / 40%)
--   Buy-out      (FRV-279) the whole market at most 75% of the usual price, above that within the last day, no flood, a
--                price that holds (the Dip's gates), and the units under the list price fit two listings: buy them all,
--                the k cheapest levels in full, and list now under the cheapest listing that stays (at most 110% of
--                usual under a wall of the real market, else at most the Dip's target; nothing stays: the target). A flip
--                never leaves cheap units of others under its list price when buying them all is affordable and pays.
--                A thin market (FRV-336, measured in FRV-313): an item with 3 to under 10 buyers a day gets this
--                strategy alone, of units at most 40% of usual and 5g in all, its listing counted at 60% sold in 8h
--   Dip          the same gates, no Buy-out: buy one batch of the cheapest units with the margin and list them once the
--                price is back at 95% of the usual price; only behind at most 24 hours of buyers (the units of others
--                still under the target), its chances and hours from that depth (FLIP.WAIT). A dear item (usual price
--                over 5g, never a commodity; FRV-310, FRV-311, measured in FRV-308: its Dips lost 35% by the strict
--                count): only at 70% of usual or under, and not after a slide (the median robust price of the 24
--                hours before the newest record under 95% of usual: the usual price follows a lower price days late).
--                A commodity also in a shallow dip (FRV-319, 1.92): the robust price over 75% and at most 87% of usual,
--                no Buy-out: one batch of the units up to 82% of usual, when that lot costs 10g at most. Since 1.136
--                (FRV-376, measured in FRV-357 by the fixed count on 21.8 days) also after a slide and with a lot of 5
--                to 10g: those rows earned +14% and +13%, as the others did (+13%); until then not after a slide and
--                5g at most
-- Rising prices and buying out a thin market above the usual price lost money in every variant: not built.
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
    SHALLOW_BUY = 0.82,     -- its units bought up to 82% of usual (the margin at the target would ask for 75%)
    SHALLOW_COST = 100000,  -- and only when one batch of them costs 10g at most (FRV-376: a lot of 5 to 10g earned +13%
                            -- as the others did; over 10g 2 rows, their halves apart; 5g until 1.135)
    TARGET = 0.95,     -- a dip is listed later at 95% of usual
    FLOOD = 1.5,       -- a dip with 1.5 times the usual units listed is a flood
    STOCK_DAYS = 2,    -- others list at most 2 days of buyers
    SWING = 0.60,      -- a dip only where the 72h robust prices' p90 - p10 is under 60% of their median
    MIN_BUYERS = { item = 10, commodity = 100 }, -- buyers a day: under these the strict count lost
    -- a thin market (FRV-336, measured in FRV-313: 20 rows on the full ladders, +219% by the strict count, every one
    -- with a gain): an item with 3 to under MIN_BUYERS.item buyers a day gets a Buy-out alone (no Underpriced, no Dip),
    -- of units at most 40% of usual and 5g in all; its listing sells 60% in 8h (57% of the units in the backtest)
    THIN_BUYERS = 3,   -- under 3 buyers a day it lost, or the halves of the days disagreed
    THIN_TOP = 0.40,   -- the band from 40 to 50% of usual earned 12% on the ladders and lost by the lower bound
    THIN_GOLD = 50000, -- without a cap the dear thin items lost it all (-28% on 229g)
    THIN_SELLS = 0.60, -- in place of SELLS.item for its Expected and the Sells cell
    BATCH = { item = 0.5, commodity = 0.06 },     -- one listing: this share of the buyers of 8h (a commodity's: Picks' first batch)
    -- the share of a flip's listing that sells: Buy-out, Vendor, a Buy-out or Dip pick (Picks' own flat share until
    -- 1.123; its other picks count FM.SellShare since, FRV-441)
    SELLS = { item = 0.75, commodity = 0.40 },
    -- an Underpriced flip's listing (FRV-356, measured in FRV-342 on the hours the records cover): an item's sold 53 to
    -- 64% in its first 8h, a commodity's 81 to 84% (its units are cheap against the wall: they go first)
    SELLS_UNDER = { item = 0.55, commodity = 0.80 },
    MISS = 0.85,      -- a unit the listing leaves sells later at 85% (Picks' MISS_PRICE), its deposit lost
    MIN_USUAL = 20, MIN_PROFIT = 100,
    DEPOSIT_SHARE = 0.07, -- the 8h deposit where none is known: 7% of the price (the median of your sale mails)
    BUYOUT = 2,        -- a Buy-out holds at most 2 batches (two listings' worth): 1 or 2 earned the same, 3 to 6 lost
    HALF = 0.5,        -- a unit beyond one batch counts at half the list price (a buy over one batch sold 40% in 24h)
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
    DEPTH_NEAR = 8,    -- hours of buyers under a Dip's target: up to 8 the near cell of WAIT, up to 24 the far one...
    DEPTH_MAX = 24,    -- ...more: no Dip (it lost 25% by the strict count)
    -- the chance the price is back at the target within 8h / 24h / 48h and the median hours (FRV-274, 128 dips of the
    -- full ladders): items up to 8h of buyers 82% / 91% / 100%, 4h; items 8 to 24h 41% / 86% / 97%, 10h; commodities
    -- 58% / 84% / 94%, 4h and 22% / 63% / 78%, 11h. perDepth (FRV-831, 477 dips on 26 full ladders of 37 days): in a
    -- commodity's near cell the median grows with the depth, 2.4h, 4.1h, 7.9h and 12h at 0 to 2, 2 to 4, 4 to 6 and 6
    -- to 8h of buyers: 1.5 times the depth over 4h (2.0 and 1.2 in the halves of the days). An item's does not (2 to
    -- 4h at every depth of the cell), nor a far cell's (FM.FlipWait)
    WAIT = {
        item = { near = { p8 = 0.70, p24 = 0.85, p48 = 0.95, hours = 4 },
            far = { p8 = 0.40, p24 = 0.85, p48 = 0.95, hours = 10 } },
        commodity = { near = { p8 = 0.60, p24 = 0.85, p48 = 0.93, hours = 4, perDepth = 1.5 },
            far = { p8 = 0.20, p24 = 0.65, p48 = 0.78, hours = 11 } },
    },
    MIN_RECORDS = 24,  -- an item needs 24 records for a usual price
    USUAL_DAYS = USUAL_DAYS, USUAL_MIN_DAYS = USUAL_MIN_DAYS, -- the 7 days' price: on 3 of the 7 days before today
    -- a row's prices from then on are old: grey, not handed to Picks (a Buy-out lists now, as Underpriced)
    STALE = { under = 15 * 60, buyout = 15 * 60, dip = 60 * 60 },
    -- the backtest of each strategy and kind, every line from one run (FRV-487): tools/fm_analyze.py flips of 1.140.0
    -- (the usual price over 7 days) on 25.8 days to 2026-12-10 18:24, 78 full ladders (its strategies table), the
    -- strict count on the hours the records cover; FRV-376's on 21.8 days 1.136 to 1.139, FRV-355's on 20.8 days
    -- 1.101 to 1.135, FRV-340's by the clock 1.97 to 1.100, FRV-274's until 1.96. The rows with a gain, gold (the
    -- simulator), and the strict count's two
    BACKTEST = {
        under = { item = { 89, 19, 83, 14 }, commodity = { 95, 31, 95, 31 } },
        buyout = { item = { 98, 52, 87, 49 }, commodity = { 100, 51, 92, 49 } },
        -- a commodity's ordinary Dip without the shallow ones (the tool's "not shallow" line: 240 rows, 195 counted)
        dip = { item = { 94, 23, 80, 18 }, commodity = { 88, 22, 88, 20 } },
        -- a commodity's shallow Dip (FRV-319, its bounds FRV-376), the tool's "shallow" line (402 rows, 348 counted)
        shallow = { commodity = { 83, 13, 81, 12 } },
        -- a thin market's Buy-out (FRV-336), by the strict count alone: rows, the gain on the gold, the rows with a gain
        thin = { item = { 25, 209, 100 } },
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

-- The dip test (FRV-135, FRV-279's gates): the market itself under the usual price U, its robust price now at most
-- depth x U, and (unless any: an amount you set) a fresh dip, no flood and a steady price. Returns the robust price,
-- or nil and why it is no dip (nil when the price is not under depth x U); the robust price is the third value either
-- way. One test for the Flip tab (depth FLIP.DIP) and the price watch's "N % under its usual price" (FRV-150)
function FM.FlipDip(ladder, st, U, depth, any)
    if type(ladder) ~= "table" or not ladder[1] or not U then return nil end
    local listed = 0
    for _, level in ipairs(ladder) do listed = listed + level[2] end
    local rp = RobustNow(ladder, listed)
    if rp > depth * U then return nil, nil, rp end
    if not any then
        if not st.fresh then return nil, "under usual for over a day: a new price, not a dip", rp end
        if listed >= FLIP.FLOOD * (st.listed72 or listed) then return nil, "a flood: 1.5 times the usual units listed", rp end
        if not st.swing or st.swing >= FLIP.SWING then return nil, "the price swings too much for a usual price", rp end
    end
    return rp, nil, rp
end

-- Buyers of an item from its deep records of the last 72 hours (Picks' Demand, FRV-103; one copy for Picks and the
-- flip rule): the units each record's buyers took (FM.BoughtUnits, core/Store.lua: soldLow, field 22, a relist burst
-- capped; one copy for this and the merge of records, FRV-436) over the minutes of scan intervals up to 8h. records =
-- FM.DetailRecords. Returns { perDay (nil under 2h of such intervals), intervals (scans with a buy: a merged record's
-- field 24), auctions (their auctions), oldStyle (a record without soldLow counted), last8 (the units bought in the
-- scans of the last 8 hours: who buys at the price now, the guard of FM.JudgedPrice) }
local BUYERS_WINDOW = 72 * 60
local BUYERS_NOW = 8 * 60
function FM.Buyers(records, nowMinutes)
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
    return out
end

-- What an item's records (FM.DetailRecords) tell of its buyers and listings, for Picks' Demand and its wait: { buyers =
-- FM.Buyers, sold = the units sold per 12h over the last 3 days (SoldPer12h), qty = the units listed on average over
-- their scans, mins = today's scans' minimums, day = the prices of the last 24 hours that no later one reached, newest
-- first: { minutes, price, minutes, price, ... }, so the newest record at a price or more is the first there
-- (FM.SeenAt) }
local FRESH_MINUTES = 24 * 60 -- as trade/picks/Base.lua's
local function DemandOf(records, nowMinutes)
    local out = { buyers = FM.Buyers(records, nowMinutes), mins = {}, day = {} }
    out.sold = SoldPer12h(nil, nowMinutes, HISTORY_MIN, records)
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

-- The share of one 8h listing that sells, for Picks' Expected (FRV-441; the flat 75% of an item's and 40% of a
-- commodity's until 1.123). Measured in FRV-371 on his own listings (15.11. to 7.12.2026: 755 item batches of 264 items,
-- 305 commodity batches of 112 items, a batch = his 8h posts of one item within 60 minutes): what a listing sells
-- depends on its load, its units and yours of the item already listed against the item's buyers of 8 hours, and on its
-- price against the item's usual price (FM.UsualPrice). Cross-validated by item the rule has 35% less squared error than
-- the flat 75% (0.1418 against 0.2191 per unit). Price class, origin (crafted, bought, held) and buyers a day alone added
-- nothing next to these; a curve for commodities over-predicted their larger lots (buyers inflated by relists), so they
-- keep a step. The Confluence page of the Picks formula (linked in trade/picks/Base.lua) has the tables
FM.SELL_SHARE = {
    ITEM = 0.90,          -- FRV-371: an item's share at no load at its usual price...
    LOAD_HALF = 2.5,      -- ...falls as 1 / (1 + load / 2.5): 80% sold up to a load of 0.25, 63% at 0.5 to 1, 53% at 2 to 3
    PRICE_POWER = 2,      -- FRV-371: times (usual / price)^2: 48% sold at 115% to 125% of usual, 20% at 150% to 200%...
    PRICE_MOST = 1.25,    -- ...and at most 1.25 under it (75% sold at 80% to 95% of usual)
    MOST = 0.95,          -- FRV-371: never more than 95% of a listing
    NO_BUYERS = 0.50,     -- FRV-371: an item whose buyers are not known (the maintainer's start, FRV-399)
    SMALL_LOT = 0.05,     -- FRV-371: a commodity's lot up to a load of 0.05...
    SMALL_LOT_SELLS = 0.90, -- ...sells 90% (92% of 2,517 units, 222 batches of 99 items)...
    COMMODITY = 0.40,     -- ...a larger one 40% (50% of 7,080 units; his 14 crafted commodity picks 18%), and one
                          -- whose buyers are not known
    HOURS = 8,            -- the load counts the buyers of one 8h listing: a day's / 3
    OWN_PRIOR = 8,        -- FRV-444 (FRV-399): an item's own miss is drawn to zero by 8 batches: sum / (n + 8)
    OWN_LEAST = 0.03,     -- FRV-444: the corrected share at least 3% (a rule's share under it is not raised)...
    OWN_SHOW = 2,         -- ...and the Sells line names the correction from 2 points on
}

-- The share of one 8h listing of n units that sells (FRV-441). listed = your units of the item already listed, perDay =
-- its buyers a day (Picks' Demand, trusted or not), price = the list price, usual = its usual price (nil: no price
-- factor; a commodity never has one), key = the item, for the correction by its own listings (FRV-444, an item only;
-- nil: the rule alone, as the share a batch records, trade/Listings.lua). Returns the share and how it came about:
-- { units (n + listed), listed, b8 (the buyers of 8h), load, over (price / usual - 1, an item with a usual price),
-- noBuyers, commodity, rule (the rule's share), own (the batches the correction read), ownDiff (what it moved) }
function FM.SellShare(n, listed, perDay, commodity, price, usual, key)
    local S = FM.SELL_SHARE
    listed = math_max(0, tonumber(listed) or 0)
    local info = { units = math_max(0, tonumber(n) or 0) + listed, listed = listed, commodity = commodity and true or false }
    local q
    if type(perDay) ~= "number" or perDay <= 0 then
        info.noBuyers = true
        q = commodity and S.COMMODITY or S.NO_BUYERS
    else
        info.b8 = perDay * S.HOURS / 24
        info.load = info.units / info.b8
        if commodity then return info.load <= S.SMALL_LOT + 1e-9 and S.SMALL_LOT_SELLS or S.COMMODITY, info end
        local factor = 1
        if type(usual) == "number" and usual > 0 and type(price) == "number" and price > 0 then
            factor = math_min(S.PRICE_MOST, (usual / price) ^ S.PRICE_POWER)
            info.over = price / usual - 1
        end
        q = math_min(S.MOST, S.ITEM / (1 + info.load / S.LOAD_HALF) * factor)
    end
    info.rule = q
    if commodity or key == nil or not FM.OwnShareCorrection then return q, info end
    -- FRV-444: the item's own listings move it by their mean miss, drawn to zero by 8 batches, within 3% and 95%
    local diff, batches = FM.OwnShareCorrection(key)
    if not diff then return q, info end
    local corrected = math_max(math_min(q, S.OWN_LEAST), math_min(S.MOST, q + diff))
    info.own, info.ownDiff = batches, corrected - q
    return corrected, info
end

-- How long a listing runs (FRV-828, measured in FRV-803 on the maintainer's posts): 2 or 8 hours, the one that brings
-- more per unit: E(L) = q(L) x m - (1 - q(L)) x d(L). q(8h) = FM.SellShare; q(2h) = the part of it that sells in the
-- first 2 hours; m = the price after the AH cut less the unit's cost; d(L) = the deposit of that length, lost when the
-- unit does not sell (FM.Deposit). 24 hours never come out: of what 24h posts sold, 83% sold within 8 hours, and each
-- further sale costs about 2.2 times the item's vendor price in lost deposits. They stay a choice by hand
FM.SELL_2H = {
    ITEM = 0.80,      -- FRV-803: 82% of an 8h item post's sales come within its first 2 hours
    COMMODITY = 0.75, -- FRV-803: 79% of a commodity's per post, 66% per unit
}

-- The share of a listing of that many hours that sells, from the share q of an 8h one: 2h the part above of it
function FM.LengthShare(q, hours, commodity)
    if hours ~= 2 then return q end
    return q * (commodity and FM.SELL_2H.COMMODITY or FM.SELL_2H.ITEM)
end

-- The length of one listing of an item: the duration index (1 = 2h, 2 = 8h) and why. o = { n = its units, price = the
-- list price, cost = what a unit cost (nil: not known, its vendor price counts), listed = your units already listed,
-- commodity, kind (the post's, "c" or "i", as FM.Deposit takes it; nil: a table's row), perDay = the item's buyers a
-- day, usual = its usual price; share, info: what FM.SellShare gives for them, where the caller has it already (FRV-830)
-- }. why = { margin (m), d8, d2 (the deposit per unit, 8h and 2h), factor (2h wins while the margin is
-- under factor x d8), share (q of 8h), vendor (the vendor price stands for the cost), same (2h costs no less than 8h: the
-- 1c least of an item of a few copper) }, or { missing = "price", "share" or "deposit" }: without one of them nothing is
-- measured, and 8h stands. As much from both: 8h
function FM.ListingLength(key, o)
    local n, price = o.n, o.price
    if type(price) ~= "number" or price <= 0 or type(n) ~= "number" or n <= 0 then return 2, { missing = "price" } end
    local q8, info = o.share, o.info
    if not q8 then q8, info = FM.SellShare(n, o.listed, o.perDay, o.commodity, price, o.usual, key) end
    if info.noBuyers and not info.own then return 2, { missing = "share" } end
    local d2 = FM.Deposit and FM.Deposit(key, n, 1, o.kind)
    local d8 = FM.Deposit and FM.Deposit(key, n, 2, o.kind)
    local cost = o.cost or FM.VendorPays and FM.VendorPays(key)
    if not (d2 and d8 and cost) then return 2, { missing = "deposit" } end
    d2, d8 = d2 / n, d8 / n
    local q2 = FM.LengthShare(q8, 2, o.commodity)
    local margin = price * (1 - AH_CUT) - cost
    -- E(2h) > E(8h), solved for the margin
    local limit = ((1 - q8) * d8 - (1 - q2) * d2) / (q8 - q2)
    return margin < limit - 1e-6 and 1 or 2,
        { margin = margin, d8 = d8, d2 = d2, factor = limit / d8, share = q8, vendor = o.cost == nil or nil, same = d2 >= d8 or nil }
end

-- Why a listing runs that long, for the tooltips (why = FM.ListingLength's): "the margin of 1s 20c is under 5.4 x the 8h
-- deposit of 40c"
function FM.LengthWhy(duration, why)
    if why.pick then return "as its pick on the Picks tab" end -- (FM.SellLength, FRV-830)
    if why.missing == "price" then return "no price to list at is known" end
    if why.missing == "share" then return "its buyers are not known yet" end
    if why.missing then return "its deposit is not known yet" end
    if duration == 1 and why.margin < 0 then return "a sale at this price loses " .. FM.FormatMoney(-why.margin) end
    if why.same then return "2h and 8h cost the same deposit" end
    if why.factor < 0.005 then
        return string_format("%d%% of a listing sells, a lost deposit is rare", math_floor(why.share * 100 + 0.5))
    end
    return string_format("the margin of %s%s is %s " .. (why.factor < 1 and "%.2f" or why.factor < 100 and "%.1f" or "%.0f")
        .. " x the 8h deposit of %s", FM.FormatMoney(why.margin), why.vendor and " over the vendor's price" or "",
        duration == 1 and "under" or "at least", why.factor, why.d8 < 0.95 and "under 1c" or FM.FormatMoney(why.d8))
end

-- A part of a whole in words, "4 of 5" for 0.8, "3 of 4" for 0.75; "82%" where no small numbers say it
local function PartOf(x)
    for of = 2, 6 do
        local n = math_floor(x * of + 0.5)
        if math.abs(n / of - x) < 0.005 then return string_format("%d of %d", n, of) end
    end
    return string_format("%d%%", math_floor(x * 100 + 0.5))
end

-- Why a pick's listing goes up for 2h (FRV-830): d2, d8 = the deposit of one unit for 2h and for 8h. "2h: an unsold unit
-- loses 10c in place of 40c, and 4 of 5 sales of a listing come in its first 2 hours"
function FM.ShortLengthText(d2, d8, commodity)
    local function Money(x) return x < 0.95 and "under 1c" or FM.FormatMoney(x) end
    local part = PartOf(FM.LengthShare(1, 2, commodity))
    return string_format("2h: an unsold unit loses %s in place of %s, and %s sales of a listing come in its first 2 hours",
        Money(d2), Money(d8), part:find("%", 1, true) and part .. " of the" or part)
end

-- The Sells line of a pick listed for 2h: "44% in 2h, 4 of 5 of what 8h would sell: 55% of one listing (...)", q8 and info
-- = FM.SellShare's of the 8h listing
function FM.ShortSellsText(q8, info, commodity)
    return string_format("%d%% in 2h, %s of what 8h would sell: %s", math_floor(FM.LengthShare(q8, 2, commodity) * 100 + 0.5),
        PartOf(FM.LengthShare(1, 2, commodity)), FM.SellShareText(q8, info))
end

-- The pick tooltip's Sells line (FRV-441): "58% of one listing (22 units for 30 buyers in 8h, listed 12% over its
-- usual price)", "... (17 units and your 5 already listed for 30 buyers in 8h)"; a part that does not apply is left
-- out; "50% of one listing (its buyers are not known yet)". The item's own listings, where they moved it by 2 points
-- or more (FRV-444): "63% of one listing (22 units ..., listed 12% over its usual price; your last 7 listings of it
-- sold better than that: +5%)"
function FM.SellShareText(q, info)
    local pct = math_floor((tonumber(q) or 0) * 100 + 0.5)
    if type(info) ~= "table" then return string_format("%d%% of one listing", pct) end
    -- the correction by the item's own listings, nil under 2 points
    local own
    local diff = info.own and math_floor(math.abs(info.ownDiff or 0) * 100 + 0.5) or 0
    if diff >= FM.SELL_SHARE.OWN_SHOW then
        own = string_format("%s of it sold %s than that: %s%d%%", info.own == 1 and "your last listing"
            or string_format("your last %d listings", info.own), info.ownDiff > 0 and "better" or "worse",
            info.ownDiff > 0 and "+" or "-", diff)
    end
    if info.noBuyers then
        return string_format("%d%% of one listing (its buyers are not known yet%s)", pct, own and "; " .. own or "")
    end
    local function Count(x)
        if x > 0 and x < 1 then return "<1" end
        return FM.FormatCount(math_floor(x + 0.5))
    end
    local n = math_floor(info.units - info.listed + 1e-9)
    local b8 = math_floor(info.b8 + 0.5)
    local buyers = info.b8 < 1 and "under 1 buyer" or string_format("%s buyer%s", Count(info.b8), b8 == 1 and "" or "s")
    local parts = { string_format("%s unit%s%s for %s in 8h", Count(n), n == 1 and "" or "s",
        info.listed >= 0.5 and string_format(" and your %s already listed", Count(info.listed)) or "", buyers) }
    if info.over then
        local over = math_floor(math.abs(info.over) * 100 + 0.5)
        parts[2] = over == 0 and "listed at its usual price"
            or string_format("listed %d%% %s its usual price", over, info.over > 0 and "over" or "under")
    end
    return string_format("%d%% of one listing (%s%s)", pct, table_concat(parts, ", "), own and "; " .. own or "")
end

-- The usual price of the flip rule: the lower of the 72h median robust price and the 7 days' (u72, u7d), nil without
-- u72. One rule for the Flip tab and the price watch's "N % under its usual price" (FRV-150, trade/Watch.lua)
function FM.FlipUsual(st)
    if type(st) ~= "table" or not st.u72 then return nil end
    return st.u7d and math_min(st.u72, st.u7d) or st.u72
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
-- price, the row tooltip's Today), records (the scans its records hold), deposit (per unit of an 8h listing) }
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
    -- the days before today: one whose scans are all in the records by their robust prices, an older one at its average
    local values = {}
    for roll in string_gmatch(item and item.r or "", "[^;]+") do
        local f = FM.Split(roll, ",")
        local utcDay = Dec(string_sub(f[1], 2))
        local count, _, sum = FM.RollupOthers(f)
        if utcDay and sum then Add(RollupDay(utcDay), sum, count, true) end
    end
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
    end
    -- the day before the newest scan: that one is the dip itself, not its own slide (as FRV-308 measured the guard)
    if newest then table.remove(rp24, newest) end
    st.med24 = FlipMedian(rp24)
    local b = FM.Buyers(records, nowMinutes)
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

-- How long a Dip waits (FRV-831), one for the rule, for Picks' waits and for a pick an AH search counts again
-- (FM.FlipRecount): depth = the units of others under its target, buyers = those of a day. Returns the cell of FLIP.WAIT
-- (its chances), the hours shown and counted by the score, and the depth in hours of buyers. The hours are the cell's
-- median, a commodity's near one grown with the depth (perDepth, at most to the far cell's), and never under the depth
-- itself: the buyers need that long for the units listed before yours. Whole hours, rounded up
function FM.FlipWait(commodity, depth, buyers)
    local cells = FLIP.WAIT[commodity and "commodity" or "item"]
    local depthHours = (buyers or 0) > 0 and depth / (buyers / 24) or 0
    local cell = depthHours <= FLIP.DEPTH_NEAR and cells.near or cells.far
    local hours = math_max(cell.hours, math_min(cells.far.hours, (cell.perDepth or 0) * depthHours), depthHours)
    return cell, math.ceil(hours - 1e-9), depthHours
end

-- What a flip earns (FRV-137, FRV-279): one batch is one listing: the share of it that sells (SELLS; an Underpriced
-- flip SELLS_UNDER, FRV-356) at its list price after the cut, the rest later at 85% of it less the lost deposit; every
-- unit beyond one batch at half the list price (HALF) less its deposit. A Dip with the chance P48 of its cell (r.wait)
-- that the price is back within 2 days, else sold near the price now (85% of the robust price rp); once the price is
-- back a unit of its one listing brings what such listings brought in the backtest (FLIP.BACK, FRV-341; a commodity's
-- shallow Dip its own pair, FRV-375), not the share SELLS. r = the rule's row (kind, sell,
-- batch: nil = all units one batch; a Dip rp, wait, hours (nil: the cell's) and shallow; thin: a thin market's Buy-out, whose listing sells
-- THIN_SELLS),
-- units and cost those of the buy (with units you hold, Picks' own), dep = the 8h deposit of one unit (nil: 7% of the
-- list price). Returns expected, worst, the chance, the hours of the wait and the wait's cell
function FM.FlipOutcome(r, commodity, dep, units, cost)
    local cut = 1 - AH_CUT
    local kind = commodity and "commodity" or "item"
    local s = (r.thin and FLIP.THIN_SELLS) or (r.kind == "under" and FLIP.SELLS_UNDER[kind]) or FLIP.SELLS[kind]
    local z = r.sell
    dep = dep or FLIP.DEPOSIT_SHARE * z
    local late = FLIP.MISS * z * cut - dep
    local half = FLIP.HALF * z * cut - dep
    local first = math_min(units, r.batch or units)
    local extra = units - first
    if r.kind ~= "dip" then
        local one = first * (s * z * cut + (1 - s) * late) + extra * half - cost
        return one, first * late + extra * half - cost, s, 0, nil
    end
    -- a Dip: its one listing by what such listings brought once the price was back, the rest as any flip's
    local b = (commodity and r.shallow and FLIP.BACK.shallow) or FLIP.BACK[kind]
    local back = first * (b.yield * z * cut - b.deposits * dep) + extra * half - cost
    local w = r.wait or FLIP.WAIT[kind].far
    local miss = units * (FLIP.MISS * r.rp * cut - dep) - cost
    return w.p48 * back + (1 - w.p48) * miss, miss, w.p48, r.hours or w.hours, w
end

local function Round(x)
    return math_floor(x + 0.5)
end

-- The flip rule (FRV-135, FRV-279), one for the Flip tab (FlipRow below) and for Flip picks (EvaluateFlip in
-- trade/picks/Flip.lua). Pure: no game API, the tests and tools/fm_analyze.py call it as it is. ladder = the levels of others
-- now, cheapest first ({ unit, units }; your own auctions left out), st = FM.FlipSignals (plus floor: the lowest list
-- price the AH allows, FM.MinListPrice; under: a vendor's price with limited stock, only cheaper levels are bought,
-- FRV-233; dep8: the deposit of one unit when no st.deposit tells). lim = what a pick may buy: { maxUnits, maxCost,
-- any } (any: an amount you set, FRV-188: the market's gates do not stop it, the price rule holds); nil = the market's
-- flip. The Dip of an item whose usual price is over FLIP.DEAR has two more gates (FRV-310, FRV-311): the robust price
-- at most FLIP.DIP_DEAR of usual, and st.med24 not under FLIP.SLIDE of usual; its Buy-out and Underpriced flip do not.
-- A commodity over the dip line and at most FLIP.SHALLOW of usual is a shallow dip (FRV-319): a Dip only, units up to
-- FLIP.SHALLOW_BUY of usual, one batch of them FLIP.SHALLOW_COST at most; a slide does not stop it (FRV-376).
-- An item with FLIP.THIN_BUYERS to under FLIP.MIN_BUYERS buyers a day (a thin market, FRV-336; not with lim.any) gets
-- the Buy-out alone, of units at most FLIP.THIN_TOP of usual and FLIP.THIN_GOLD in all, its Expected by THIN_SELLS.
-- Returns the row { kind ("under" | "buyout" | "dip"), units, cost, top (the dearest unit bought), sell (the list price
-- z), U (the usual price), batch, listed, promised (all sold at z), expected, worst, chance, p8, p24, p48, hours (of the
-- wait, a Dip's by FM.FlipWait; 0 = list now), score (expected x 8 / (8 + hours)), dep (per unit); Underpriced and Buy-out next / nextQty (the
-- cheapest listing that stays; a Buy-out with nothing left: no next, nextQty 0), wall, support (units from next up to
-- the wall), capped (the cap, not the listing that stays, set the price); a Buy-out atTarget (the Dip's target set it),
-- thin (true in a thin market);
-- a Buy-out and a Dip rp (the robust price now); a Dip depth (the units of others still under its target),
-- depthHours (their hours of buyers), wait (its cell of FLIP.WAIT), shallow (true for a shallow dip) }, or nil and why.
-- Within lim the third value is the market's Underpriced flip or Buy-out the limits left no buy of (Picks words its
-- reason)
function FM.FlipRule(ladder, st, lim)
    if type(ladder) ~= "table" or not ladder[1] then return nil, "nothing listed" end
    if type(st) ~= "table" or not st.u72 then return nil, "no usual price yet" end
    lim = lim or {}
    local any = lim.any
    local kind = st.commodity and "commodity" or "item"
    local U = FM.FlipUsual(st)
    if U < FLIP.MIN_USUAL and not any then return nil, "usual price under 20c" end
    local buyers = st.buyers or 0
    -- a thin market (FRV-336): an item with THIN_BUYERS to under MIN_BUYERS buyers a day gets a Buy-out alone, of units
    -- at most THIN_TOP of usual, THIN_GOLD in all; an amount you set passes the buyers gate and keeps every strategy
    local thin = kind == "item" and not any and buyers >= FLIP.THIN_BUYERS and buyers < FLIP.MIN_BUYERS.item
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
    local function finish(r)
        r.U, r.batch, r.listed = U, batch, listed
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
            local sell = math_min(cap, nextPrice - 1)
            if sell >= floor and ladder[k][1] <= sell * cut / (1 + FLIP.MARGIN) then
                local c = { kind = "under", units = units, cost = cost, top = ladder[k][1], sell = sell, next = nextPrice,
                    nextQty = ladder[k + 1][2], wall = wall, support = support, promised = units * sell * cut - cost,
                    capped = sell < nextPrice - 1 or nil }
                if not full or c.promised > full.promised then full = c end
                if Fits(units, cost) and (not best or c.promised > best.promised) then best = c end
            end
        end
    end
    local why = thin and "a thin market: a Buy-out only, of a market at 75% of its usual price or under"
        or "no cheap units under a wall"
    if full and full.units > batch and not any then
        -- more cheap units than one listing sells: they are the market, not a flip (a Buy-out or a Dip may still take
        -- them)
        why, full, best = "the cheap units are more than one listing sells", nil, nil
    elseif full and full.promised < FLIP.MIN_PROFIT then
        why, full, best = "profit under 1s", nil, nil
    end
    if best and best.promised >= FLIP.MIN_PROFIT then return finish(best) end
    if full then return nil, "the limits leave no buy that earns the margin under the listing that stays", full end
    -- the Dip's gates (FM.FlipDip, the price watch's dip too): the market itself is under the usual price
    local rp, notDip, now = FM.FlipDip(ladder, st, U, FLIP.DIP, any)
    -- a commodity's shallow dip (FRV-319): over the dip line and at most FLIP.SHALLOW of usual, the same gates (a record
    -- over the dip line is always "fresh"). After a slide too since 1.136 (FRV-376: those rows earned as the others),
    -- so it reads no price of the day before
    local shallow = not rp and not notDip and kind == "commodity" and now and now <= FLIP.SHALLOW * U or false
    if shallow then rp, notDip = FM.FlipDip(ladder, st, U, FLIP.SHALLOW, any) end
    if not rp then return nil, notDip or why end
    local target = FLIP.TARGET * U
    local z = math_floor(target)
    if z < floor then return nil, "the target price is under the lowest price the AH allows" end
    -- Buy-out (FRV-279): every unit under the list price bought, the k cheapest levels in full, listed now; at most two
    -- batches, every unit with the margin, the k of the highest Expected. None in a shallow dip (FRV-319 measured its
    -- Dip alone). A thin market's (FRV-336) takes a level only while its unit is at most THIN_TOP of usual and the
    -- whole buy THIN_GOLD at most, the market's limits on top of a pick's
    local most = FLIP.BUYOUT * batch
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
        local sell, capped, atTarget
        if not nextPrice then
            sell = z -- nothing of others stays: the Dip's target
        elseif wall and wall >= FLIP.WALL_MIN * U then
            sell = math_min(cap, nextPrice - 1) -- a wall of the real market stays above
            capped = sell < nextPrice - 1 or nil
        else
            sell = math_min(z, nextPrice - 1) -- thin or low listings stay: under them, at most the target
            atTarget = sell < nextPrice - 1 or nil
        end
        if sell >= floor and ladder[k][1] <= sell * cut / (1 + FLIP.MARGIN) then
            local c = { kind = "buyout", units = units, cost = cost, top = ladder[k][1], sell = sell, next = nextPrice,
                nextQty = nextLevel and nextLevel[2] or 0, wall = wall, support = support,
                promised = units * sell * cut - cost, rp = rp, batch = batch, capped = capped, atTarget = atTarget,
                thin = thin or nil }
            c.value = FM.FlipOutcome(c, st.commodity, Dep(units, sell), units, cost)
            if c.promised >= FLIP.MIN_PROFIT and c.value > 0 then
                if not full or c.value > full.value then full = c end
                if Fits(units, cost) and (not best or c.value > best.value) then best = c end
            end
        end
    end
    if best then
        best.value = nil
        return finish(best)
    end
    -- the market has a Buy-out this pick's limits cannot pay for: no part of it and no wait behind the rest
    if full then return nil, "the limits leave no buy-out of the units under the list price", full end
    -- a thin market has no Dip (FRV-336)
    if thin then return nil, thinWhy end
    -- a dear item's Dip (FRV-310, FRV-311): only a deeper dip, and none after a slide. The Buy-out above and the price
    -- watch's dip (FM.FlipDip) keep the general line; an amount you set passes, as it passes the market's other gates
    if kind == "item" and U > FLIP.DEAR and not any then
        if rp > FLIP.DIP_DEAR * U then return nil, "an item over 5g: a Dip only at 70% of the usual price or under" end
        if st.med24 and st.med24 < FLIP.SLIDE * U then return nil, "under usual for a day: a slide, not a dip" end
    end
    -- Dip: one batch of the cheapest units with the margin (a shallow dip's: up to FLIP.SHALLOW_BUY of usual), listed
    -- once the price is back
    local ymax = shallow and FLIP.SHALLOW_BUY * U or target * cut / (1 + FLIP.MARGIN)
    most = batch
    if lim.maxUnits then most = any and lim.maxUnits or math_min(batch, lim.maxUnits) end
    units, cost = 0, 0
    local top
    for _, l in ipairs(ladder) do
        if l[1] > ymax or units >= most or (under and l[1] >= under) then break end
        -- the last level in part: one batch at most
        local take = math_min(l[2], most - units)
        if lim.maxCost then take = math_min(take, math_floor((lim.maxCost - cost) / l[1])) end
        if take < 1 then break end
        units, cost, top = units + take, cost + take * l[1], l[1]
    end
    if units < 1 then
        if ladder[1][1] <= ymax and not (under and ladder[1][1] >= under) then
            return nil, "the limits leave no buy"
        end
        return nil, shallow and "a shallow dip: no unit at 82% of the usual price or under"
            or "the dip is not deep enough for the margin"
    end
    local promised = units * z * cut - cost
    if promised < FLIP.MIN_PROFIT then return nil, "profit under 1s" end
    if shallow and not any then
        -- the market's lot decides (one batch of those units), not the part of it a pick's limits leave
        local lotUnits, lot = 0, 0
        for _, l in ipairs(ladder) do
            if l[1] > ymax or lotUnits >= batch or (under and l[1] >= under) then break end
            local take = math_min(l[2], batch - lotUnits)
            lotUnits, lot = lotUnits + take, lot + take * l[1]
        end
        if lot > FLIP.SHALLOW_COST then return nil, "a shallow dip: a buy over 10g" end
    end
    -- the units of others still under the target after its buy: how many hours of buyers the Dip waits behind
    local depth = -units
    for _, l in ipairs(ladder) do
        if l[1] < z then depth = depth + l[2] end
    end
    local wait, hours, depthHours = FM.FlipWait(st.commodity, depth, buyers)
    if depthHours > FLIP.DEPTH_MAX and not any then
        return nil, string_format("%d units of others under the target: about %dh of buyers (a Dip waits behind 24h at most)",
            depth, math_floor(depthHours))
    end
    return finish({ kind = "dip", units = units, cost = cost, top = top, sell = z, promised = promised, rp = rp,
        depth = depth, depthHours = depthHours, wait = wait, hours = hours, shallow = shallow or nil })
end

-- "next: 4 at 9g 29s" when the cheapest listing that stays is the wall's level, else "next: 1 at 1g 05s 09c, 2 more up
-- to 1g 30s 99c": what waits right above a flip listed now (Underpriced, Buy-out) at its list price (the Flip tab's and
-- a Flip pick's "List at"); a Buy-out with nothing left above: "nothing of others stays", with thin levels and no wall
-- above them: "next: 2 at 18s"
function FM.FlipNextText(f)
    if not f or f.kind == "dip" then return "" end
    if f.kind == "buyout" and not f.next then return "nothing of others stays" end
    if not f.next then return "" end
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
-- took none), the limited vendor's price the flip stayed under (st.under, kept on the row), and the rule's own reason
-- where it found none; lim as FM.FlipRule
local VENDOR_SOLD = "sold by vendors: a vendor flip, not an AH flip"
function FM.FlipOf(key, ladder, st, lim)
    local sold, unit = nil, nil
    if FM.VendorSold then sold, unit = FM.VendorSold(key) end
    st.under = nil
    if not sold then
        local f, why = FM.FlipRule(ladder, st, lim)
        return f, nil, nil, why
    end
    local under = sold == "limited" and unit or nil
    if under then
        st.under = under
        local f, why = FM.FlipRule(ladder, st, lim)
        if f then return f, nil, under end
        st.under = nil
        -- no flip under the vendor's price: the vendors' reason only where the AH alone would make one
        if not FM.FlipRule(ladder, st, lim) then
            st.under = under
            return nil, nil, under, why
        end
        st.under = under
        return nil, string_format("a vendor sells it for %s (limited stock): an AH flip only under that price",
            FM.FormatMoney(under)), under
    end
    local f, why = FM.FlipRule(ladder, st, lim)
    if not f then return nil, nil, nil, why end
    return nil, VENDOR_SOLD
end

-- Whether an item can be a flip: listed by others, and no gear whose random suffixes mix variants of different value
-- (gear never checked counts as such); p = FpView's
local function FlipItem(key, p)
    return p and p.ladder[1] and not FM.HasVariants(key) and not FM.SuffixUnknown(key) and true or false
end

-- The pass that runs, for its one parse per item (Reading): { now, nowMinutes, view, hours (tableMatRefHours), items =
-- [key] = its numbers, key / d / records = the item the flips parsed last }; nil between passes
local reader

-- The signals of the items of one snapshot (review round 1 of PR 102): the trade pass runs again after a post, a bag
-- change or an AH search, and an item's records change only with a scan or a feed import. So its signals are kept while
-- the snapshot and its record and rollup strings are the same, and they are those of the snapshot's moment (as
-- FRV-137's backtest read them), not of the pass's
local flipSignals = { t = nil, items = {} }
local function FlipSignalsOf(key, t, p, records)
    if flipSignals.t ~= t then flipSignals.t, flipSignals.items = t, {} end
    local item = FM.R().items[key]
    local d, rolls = item and item.d, item and item.r
    local e = flipSignals.items[key]
    if e and e.d == d and e.r == rolls then return e.st end
    records = records or FM.DetailRecords(item)
    if reader then reader.key, reader.d, reader.records = key, d, records end -- a row of it reads them again (Reading)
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
-- (UsualPrice, false), usualDays (the days it comes from), days (DayAverages), history (HistoryOf), sold12, soldWide
-- (SoldLatest), demand (DemandOf) }, its flip signals kept with FlipSignalsOf; nil
-- between passes. endT, hours: the snapshot's time and the window of the reference price asked for, nil too when they
-- are not the pass's. An item whose records change while the pass runs is read again. "Past 3 days" after scans the pass
-- never saw (Backfill) reads whole records once more
Reading = function(key, endT, hours)
    local pr = reader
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
    e.days = DayAverages(lows)
    e.history = HistoryOf(e.days, usual, lows.today)
    e.sold12, e.soldWide = SoldLatest(key, pr.nowMinutes, records)
    e.demand = DemandOf(records, pr.nowMinutes)
    local p = pr.view.Get(key)
    if FlipItem(key, p) then FlipSignalsOf(key, pr.view.t, p, records) end
    pr.items[key] = e
    return e
end

-- What the buyers of an item took and how it was listed (DemandOf): the pass's when one at this minute runs, else read
-- now (Picks' Demand, Learn's days to pay back)
function FM.ItemDemand(key, nowMinutes)
    local e = reader and reader.nowMinutes == nowMinutes and Reading(key)
    return e and e.demand or DemandOf(FM.DetailRecords(FM.R().items[key]), nowMinutes)
end

-- The usual price of an item at now and the days it comes from (UsualPrice's first and 4th value): the pass's when that
-- is the one running
local function UsualNow(key, now)
    local e = reader and reader.now == now and Reading(key)
    if e then return e.usual or nil, e.usualDays end
    local usual, _, _, days = FM.UsualPrice(key, now)
    return usual, days
end
FM.UsualNow = UsualNow

-- What the price of an item at now is judged by (FM.JudgedPrice): its usual price, the days that comes from, its history
-- and the units bought in the last 8 hours; the pass's numbers when that is the one running
local function JudgedBy(key, now)
    local e = reader and reader.now == now and Reading(key)
    if e then return e.usual or nil, e.usualDays, e.history, e.demand.buyers.last8 end
    local records = FM.DetailRecords(FM.R().items[key])
    local lows = DayLows(key, now, records)
    local usual, _, _, days = UsualOf(lows)
    return usual, days, HistoryOf(DayAverages(lows), usual, lows.today), FM.Buyers(records, Minutes(now)).last8
end

-- An item's average cheapest price on each of the 7 days before today that has one (DayAverages) at now, { [FM.UsualDay]
-- = copper }: the pass's when that is the one running
function FM.DayPrices(key, now)
    local e = reader and reader.now == now and Reading(key)
    if e then return e.days end
    return DayAverages(DayLows(key, now))
end

-- A row of the Flip tab: the flip rule on the item's whole ladder (FM.FlipOf: FM.FlipRule, and never an item vendors
-- sell, FRV-233), with the signals of its records. t = the snapshot's time (how old the prices are). any: a flip whose
-- amount you set (FRV-188, review round 2 of PR 90): its row also where the market's gates (usual price under 20c, few
-- buyers, stock, the batch, a fresh dip) leave none, which only the tab leaves out. ladder, live: the listings it is
-- judged on and the AH search they came from (FM.FlipLadder, FRV-390; nil: the snapshot's): its prices are of that
-- search's time (row.t; row.live), the signals stay the snapshot's.
-- The second value: why vendors took the flip (FM.FlipOf), for the "Not in the picks" reason
local function FlipRow(key, p, now, t, any, ladder, live)
    local st = FlipSignalsOf(key, t or now, p)
    st.floor = FM.MinListPrice(key, p)
    local f, vendorWhy, under = FM.FlipOf(key, ladder or p.ladder, st, any and { any = true } or nil)
    if not f then return nil, vendorWhy end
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
-- why, for Picks' "Not in the picks" (only for an item the snapshot made a flip of). The second value as FlipRow's
local function FlipRowNow(key, p, now, t, any)
    local ladder, live = FM.FlipLadder(key, t, p.ladder)
    local row, why = FlipRow(key, p, now, t, any, ladder, live)
    if row then
        local b = FM.FlipBrowseGone(key, t, row.top)
        if not b then return row, why end
        return nil, nil, FM.FlipGoneWhy(key, t, b, row.top)
    end
    if not live or why then return nil, why end
    -- the snapshot's own flip, which the search shows gone
    if not FlipRow(key, p, now, t, any) then return nil end
    return nil, nil, FM.FlipGoneWhy(key, t, live)
end

-- Why a flip listed now lists under the cheapest listing of others that stays, nil when it lists just under it: "Under
-- the cheapest listing that stays (7g 00s): a flip lists at most 110% of the usual price 5g 40s, ..." (the tooltips); a
-- Buy-out under thin listings lists at most at the Dip's target
function FM.FlipCapText(f)
    if not (f and f.next and f.U) then return nil end
    if f.capped then
        return string_format("Under the cheapest listing that stays (%s): a flip lists at most 110%% of the usual price %s, an item listed far above it may not sell.",
            FM.FormatMoney(f.next), FM.FormatMoney(f.U))
    elseif f.atTarget then
        return string_format("Under the cheapest listing that stays (%s): a Buy-out lists at most at 95%% of the usual price %s, where a dip's price comes back to.",
            FM.FormatMoney(f.next), FM.FormatMoney(f.U))
    end
    return nil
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

---------------------------------------------------------------- the pass

local function Safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- How far the pass that runs is (FRV-406: the loader over the tables, ui/table/Busy.lua): the steps of its Chain, the
-- one it is in and the share of that one done (Sliced: its entries; the plan: its places, FM.ComputePicks's
-- ctx.onStep, each planning pass in its own slice, FM.PlanPassShare); since = GetTime() at its start, ended = GetTime()
-- at the end of the pass before, again = it follows that one in the same frame. Within one pass the share never goes
-- back (FRV-479): a step's share is held at the highest it reached. plan = the moment of the plan it makes
-- (FM.PlanMoment); alone = it makes only a plan (FM.TradeBusyDelay, FRV-565); timing = its run of core/Timing.lua
-- (FRV-564).
-- What a request that comes while it runs goes by (FRV-568, Join): start = begins its work at the first step; run = the
-- token of the work that counts: the slices of one
-- given up find another and end; first = the number of the Chain's first step; rowsOf = what its rows are made of (nil
-- until it reads anything); planning = its plan step has started, for a request (asked: planRequested
-- then); stale = a request came after its set picks' rows; everything = no row of the pass before stays; restarts = how
-- often it started again; due = it starts again once this scan's line is stored; completed = the completed picks that
-- left for its plan; dones = what runs after it; quiet = the session's first pass, which nobody asked for yet (FRV-569,
-- GoesOn); cause = what started it (words of FM.TIMING_WHY joined by "+"), kept until the next one
local pass = { since = 0, step = 0, steps = 1, first = 1, part = 0, ended = nil, again = false, plan = nil, alone = false,
    timing = nil, start = nil, run = nil, rowsOf = nil, planning = false, asked = false, stale = false,
    everything = false, restarts = 0, due = false, completed = {}, dones = {}, quiet = false }

-- A pass starts. One that follows the pass before in the same frame (queued) keeps that one's start, so the loader stays
-- up without a gap; its share starts from 0 again, and the loader says so
-- ("Computing again...", FRV-479)
local function PassStart()
    local now = GetTime and GetTime() or 0
    pass.again = pass.ended == now
    if not pass.again then pass.since = now end
    pass.step, pass.steps, pass.first, pass.part, pass.ended, pass.plan, pass.alone, pass.timing = 0, 1, 1, 0, nil, nil, false, nil
    pass.start, pass.run, pass.rowsOf, pass.planning, pass.stale, pass.everything = nil, nil, nil, false, false, false
    pass.restarts, pass.due, pass.completed, pass.dones, pass.quiet = 0, false, {}, {}, false
    storedNow = {}
end

-- Whether the pass's work `mine` (its token) goes on now, as FM.NextFrame asks it: false once it was given up (FRV-568);
-- a number, the seconds until it looks again, while the session's first pass waits for what it stays out of the way of
-- (FM.BackgroundHeld: combat, a deep scan, a feed import; FRV-569). Once you look at the marketplace nothing holds it
local HOLD_SECONDS = 0.5
local function GoesOn(mine)
    if pass.run ~= mine then return false end
    if pass.quiet and not FM.TableAnyShown() and FM.BackgroundHeld and FM.BackgroundHeld() then
        return HOLD_SECONDS
    end
    return true
end

-- The pass ended: the table draws its new numbers
local function PassEnd()
    pass.ended = GetTime and GetTime() or 0
end

-- The share of the step done, from the plan's places (FM.ComputePicks: ctx.onStep), held at the highest it reached: a
-- plan whose places fall (a dynamic count, a pick dropped for another) does not move the bar back (FRV-479)
local function PassPart(share)
    if type(share) == "number" then pass.part = math_max(pass.part, math_min(1, share)) end
end

-- FM.RunSliced inside the pass: how far it is goes into the step's share (the Chain starts each step at 0); a second
-- one in the same step (the vendor step's flip sizes) holds the share the first reached until it passes it (FRV-479)
local function Sliced(list, perFrame, fn, onDone)
    local total, mine = #list, pass.run
    FM.RunSliced(list, perFrame, function(entry, i)
        pass.part = math_max(pass.part, i / total)
        return fn(entry, i)
    end, onDone, pass.timing, function() return GoesOn(mine) end)
end

local RECORD_STEP = 3 -- the step that stores this scan's line of the craft numbers' history
local StartAgain      -- below, with the requests that come while a pass runs

-- Run steps one after another, each step(done, fail): the next one in the same frame while it has time left (FRV-567),
-- else in the next. first: the number of the first one among the pass's steps (FM.TIMING_STEPS; a plan on the rows kept
-- starts later). onDone runs once, outside the steps: an error of its own is not a step's; onDone(err) when a step ended
-- with one, in its call or in a later frame of its work (fail(err): it was reported already, FRV-570). A work given up
-- meanwhile (FRV-568) ends before its next step, without onDone
local function Chain(steps, onDone, first)
    local i = 0
    pass.steps, pass.first = #steps, first or 1
    local timing, mine = pass.timing, pass.run
    local function Alive() return GoesOn(mine) end
    local inside, ready = false, false -- a step's call runs now; it said done before it returned
    local run
    local function done()
        if inside then
            ready = true
        elseif FM.FrameTimeLeft() then
            return run()
        else
            FM.NextFrame(run, timing, Alive)
        end
    end
    local function fail(err)
        if pass.run == mine and onDone then onDone(err) end
    end
    run = function()
        repeat
            if pass.run ~= mine then return end
            i = i + 1
            if pass.due and pass.first + i - 1 > RECORD_STEP then return StartAgain() end
            pass.step, pass.part = i, 0
            if i > #steps then
                if onDone then onDone() end
                return
            end
            FM.TimingStep(timing, pass.first + i - 1)
            inside, ready = true, false
            local ok, err = pcall(steps[i], done, fail)
            inside = false
            if not ok then
                if geterrorhandler then geterrorhandler()(err) end
                return fail(err)
            end
        until not (ready and FM.FrameTimeLeft())
        if ready then FM.NextFrame(run, timing, Alive) end
    end
    run()
end

local JudgeSell

local function Backfill(sources, latestMinutes, nowMinutes, done)
    local r = FM.R()
    local h = Track().h
    local have = {}
    for _, entry in ipairs(h) do
        local minutes = EntryMinutes(entry)
        -- an estimate this pass stored itself is made again (FRV-568); a scan's own line stays, also when the pass stored
        -- it and started again with a newer snapshot: the scan is one of the past then
        have[minutes] = storedNow[minutes] ~= "~"
    end
    local stamps = {}
    for _, scan in ipairs(r.scans) do
        -- deep scans "r<stamp>,source,...", not the Battle.net feed's: its items only have a record when
        -- something changed, so a view of one of its stamps would miss most items
        if string_byte(scan, 1) == 114 and not scan:find("^r[^,]*,api,") then
            local stamp = scan:match("^(r[^,]*)")
            local minutes = stamp and Dec(string_sub(stamp, 2))
            if minutes and minutes >= nowMinutes - HISTORY_MIN and minutes ~= latestMinutes and not have[minutes] then
                stamps[#stamps + 1] = stamp
                have[minutes] = true
            end
        end
    end
    if #stamps == 0 then return done() end
    local recordsOf = RecordIndex()
    Sliced(stamps, 1, Safe(function(stamp)
        local view = RecordView(stamp, recordsOf)
        local rows, minutes = {}, Dec(string_sub(stamp, 2))
        local function BoughtThen(key) return FM.Buyers(recordsOf(key).list, minutes).last8 end
        for _, craft in ipairs(sources.crafts) do
            local row = CraftRow(craft, view)
            JudgeSell(row, BoughtThen)
            rows[#rows + 1] = row
        end
        AddHistory(minutes, "~", rows)
    end), done)
end

-- The price a craft row is judged at (FM.JudgedPrice, FRV-780; until 1.206 the price now up to 125% of the usual price,
-- the usual price over it): a price now over the item's last days counts as far as it finds buyers. The row keeps its
-- usual price with the days it comes from (row.usual, row.usualDays), its history (row.history) and, judged lower than the
-- price now, that price (row.capped), the units bought in the last 8 hours (row.buyers8), row.sellSrc = "blend" and the
-- price to list it at (row.listAt, FM.RisenListPrice, FRV-783: any other row lists at row.sell). Your own listing's price
-- stays. judgeNow: the pass's time. boughtThen(key): those units at an older scan (Backfill), whose row is judged against
-- the history of now, as the rows of the pass
local judgeNow = 0
JudgeSell = function(row, boughtThen)
    if not row.sell or row.sellSrc == "own" then return end
    local bought
    row.usual, row.usualDays, row.history, bought = JudgedBy(row.key, judgeNow)
    if not row.history or row.sell <= row.history then return end
    if boughtThen then bought = boughtThen(row.key) end
    local judged = FM.JudgedPrice(row.sell, row.history, bought, 1, row.floor)
    if judged < row.sell then
        row.unlisted = row.sellSrc == "last" or nil -- (for the tooltip: the price now is the last one seen)
        row.listAt = FM.RisenListPrice(row.sell, row.history, row.floor)
        row.capped, row.sell, row.sellSrc, row.buyers8 = row.sell, judged, "blend", bought
        row.profit, row.p1g, row.maxMat, row.mainKey, row.payback = nil, nil, nil, nil, nil
        FM.DeriveCraft(row)
    end
end

-- The limits of a tab's filters for recipes still to learn: the highest skill and the highest character level a way
-- to learn one may ask for ("Over skill level" / "Over character level" and their caps, FRV-89, FRV-91). level nil =
-- your level is not known: no level limit
function FM.RecipeLimits(filters, skillNow, level)
    local skill = (skillNow or 0) + (filters.overSkill and (filters.overSkillCap or 0) or 0)
    local maxLevel = level and (level + (filters.overLevel and (filters.overLevelCap or 0) or 0)) or math.huge
    return skill, maxLevel
end

-- A recipe still to learn passes a tab's limits when one way to learn it fits both the skill and the level (an
-- unknown skill or level counts as none). A recipe without any known way passes: nothing tells it apart
function FM.RecipeFits(craft, maxSkill, maxLevel)
    local routes = craft.learnAll or craft.learn or {}
    if not routes[1] then return true end
    for _, r in ipairs(routes) do
        if (r.req or 0) <= maxSkill and (r.level or 0) <= maxLevel then return true end
    end
    return false
end

-- What a way to learn a row's recipe costs at the pass's prices (row.learnPrices, CraftRow); a row without them (a
-- material without a price stops CraftRow before) has the way's own price
local function LearnRoutePrice(row, route)
    local prices = row.learnPrices
    if prices then return prices[route] end
    return route.price
end
FM.LearnRoutePrice = LearnRoutePrice -- trade/picks/, ui/RowTips.lua, ui/table/Columns.lua

-- Learn tab: the lowest skill and character level any known way teaches it at (minSkillEst: that skill is only an
-- estimate, FRV-359), where to learn it (cheapest place first), and what a piece sold for, cost and earned over the last
-- 7 days (row.week, the weighted week of FRV-746: FM.RecipeWeek, trade/Week.lua; nil with too few days)
local function LearnInfo(row)
    local craft = row.craft
    local minSkill, minEst, minLevel, route
    local routeLocked, routePriceless, routePrice
    for _, r in ipairs(craft.learnAll or craft.learn or {}) do
        -- a known skill beats an estimate of the same skill
        if r.req and (not minSkill or r.req < minSkill or (r.req == minSkill and not r.est)) then
            minSkill, minEst = r.req, r.est and true or false
        end
        if not minLevel or (r.level or 0) < minLevel then minLevel = r.level or 0 end
        -- a way your reputation allows beats one it does not (FRV-325); then one with a price now beats one without
        -- (FRV-533: a vendor paid in Merchant's Favor, a pattern not on the AH now); then a place you can walk to beats
        -- an AH pattern; among them the cheapest
        local locked = FM.RouteRepLocked and FM.RouteRepLocked(craft, r) and true or false
        local placed = r.kind ~= "ah"
        local price = LearnRoutePrice(row, r)
        local priceless = not price and (r.costs ~= nil or not placed)
        local better = not route
        if route and locked ~= routeLocked then
            better = routeLocked
        elseif route and priceless ~= routePriceless then
            better = routePriceless
        elseif route and placed ~= (route.kind ~= "ah") then
            better = placed
        elseif route then
            better = (price or 0) < (routePrice or 0)
        end
        if better then route, routeLocked, routePriceless, routePrice = r, locked, priceless, price end
    end
    row.minSkill, row.minSkillEst, row.minLevel, row.route = minSkill, minEst or nil, minLevel, route
    row.skillNow = craft.skillNow
    local week = FM.RecipeWeek and FM.RecipeWeek(row)
    row.week = week
    if not week or week.cost <= 0 then return end
    row.sell7, row.cost7, row.profit7 = week.sell, week.cost, week.profit
    row.p1g7 = week.profit / week.cost * 10000
end

---------------------------------------------------------------- Learn: the route to a standing and the days (FRV-510)
-- A recipe whose every way to learn it is locked by a reputation (FM.RepLocked) and whose character has a route to that
-- standing (FM.RepRoute, FRV-509: turn-ins bought on the AH) counts the route: Learn's Cost is the route plus the recipe
-- at the standing the route reaches (a vendor's 10% from Honored, FM.RoutePriceAt), Pays back the crafts until both are
-- back. row.learnCost keeps the recipe's own price: Picks' learn candidates and Craft's name cell are as before. Every
-- Learn row also gets the days its payback takes at the pace you sell (FRV-494): three listings a day of half the 8h
-- buyers, 75% of each sold, measured on the maintainer's own sales (5.6 and 5.5 units a day against 4.9 and 6.3 by
-- this rule). That is the pace of a seller who is always listed; FM.OwnPace says which part of it you reach (FRV-752)
FM.PAYBACK_PACE = 0.375

---------------------------------------------------------------- Learn: the week's numbers and your own pace
-- A recipe pays over days, so a Learn row shows its weighted week (row.week, FM.RecipeWeek, FRV-749) where it has one:
-- Profit, PPG, PPH, Pays back and "Adds per day"; a row without a week the price now. The row is the same table as
-- Craft's and Picks' (row.profit, row.p1g and row.payback stay the price now), so Learn asks these functions. hour =
-- true: the price now whatever the week says (Craft's tooltip)
-- UNDER: the price now this far under the week's sale price is named in the tooltip; FELL: this far, it may have
-- fallen for good (FRV-724: from 70% to 95% of the week it came back within 5 days in 72 to 79% of the cases, under
-- 70% in 34%)
FM.LEARN_PRICE = { UNDER = 0.05, FELL = 0.3 }

-- The profit per craft and per 1g a Learn row shows, and its week when they are the week's
function FM.LearnProfit(row, hour)
    local w = not hour and row.week
    if type(w) == "table" and type(w.profit) == "number" then
        local p1g = type(w.cost) == "number" and w.cost > 0 and w.profit / w.cost * 10000 or nil
        return w.profit * FM.CraftYield(row.craft), p1g, w
    end
    return row.profit, row.p1g, nil
end

-- Whether a week was in profit on too few of its weighted days (FM.WEEK.SHARE)
function FM.WeekTooFew(w)
    return type(w) == "table" and type(w.share) == "number" and w.share < FM.WEEK.SHARE - 1e-9
end

-- Learn's Profitable: a PPG of at least 1c, and a row with a week in profit on FM.WEEK.SHARE of its weighted days
function FM.LearnPays(row)
    local _, p1g, w = FM.LearnProfit(row)
    return type(p1g) == "number" and p1g >= 0.5 and not FM.WeekTooFew(w)
end

-- Crafts (not rounded) until the recipe, and the reputation route it needs, is back; nil without a profit or a cost
function FM.LearnPayback(row, hour)
    local profit, _, w = FM.LearnProfit(row, hour)
    if not w then return row.payback end
    local cost = row.repRoute and row.routeCost and row.routeRecipe and (row.routeCost + row.routeRecipe) or row.learnCost
    if type(cost) ~= "number" or profit <= 0 then return nil end
    return cost / profit
end

-- How far the price now is under the week's sale price, as a share of it (0.19: 19% under); nil when it is not
-- FM.LEARN_PRICE.UNDER under it, without a week or without a price now
function FM.LearnPriceUnder(row)
    local w = row.week
    if type(w) ~= "table" or type(w.sell) ~= "number" or w.sell <= 0 or type(row.sell) ~= "number" then return nil end
    local under = 1 - row.sell / w.sell
    return under >= FM.LEARN_PRICE.UNDER - 1e-9 and under or nil
end

-- Your own pace (FRV-752): which part of FM.PAYBACK_PACE you reach on the gear you craft, over the last DAYS days. The
-- pieces you sold of every item posted POSTS times or more in them, over the pieces the rule counts for the same items
-- from each one's first post in the window to now (an item you stopped listing counts on: you did not list it). Nothing
-- with fewer than ITEMS such items or SOLD pieces; MIN to MAX. Measured in FRV-724: 38% (32 items, 1,983 of 5,265)
FM.OWN_PACE = { DAYS = 14, POSTS = 3, ITEMS = 5, SOLD = 50, MIN = 0.1, MAX = 1 }

-- crafted[key] = true: the items you know a recipe for. Returns the factor (nil when not known) and what it was
-- measured on { items, sold, rule }. Reads the logs, writes nothing
function FM.OwnPace(crafted, nowMinutes)
    local P = FM.OWN_PACE
    local since = nowMinutes - P.DAYS * 1440
    local book = FM.ListingsRecord(nowMinutes, { r = FM.R(), from = since, noBatches = true })
    local seen = { items = 0, sold = 0, rule = 0 }
    for key, list in pairs(book.byKey) do
        -- single items only: a stacking product's buyers (potions, thousands a day) would drown the gear's, and no
        -- listing of yours could ever reach the rule there
        if crafted[key] and #list >= P.POSTS and list[1].kind == "i" then
            local perDay = FM.ItemDemand(key, nowMinutes).buyers.perDay
            if type(perDay) == "number" and perDay > 0 then
                local first = nowMinutes
                for _, L in ipairs(list) do first = math_min(first, L.t) end
                seen.items = seen.items + 1
                seen.sold = seen.sold + book.SoldIn(key, since, nowMinutes)
                seen.rule = seen.rule + FM.PAYBACK_PACE * perDay * (nowMinutes - first) / 1440
            end
        end
    end
    if seen.items < P.ITEMS or seen.sold < P.SOLD or seen.rule <= 0 then return nil, seen end
    return math_max(P.MIN, math_min(P.MAX, seen.sold / seen.rule)), seen
end

-- The pass's own pace (its Learn step): measured once per step of the rows' time (FM.RowsStep) while the same items are
-- crafted, as 14 days of logs take about 30 ms to read and one step hardly moves them; so rows kept have the pace a whole
-- pass would give them (FRV-767). Returns what FM.OwnPace does
local paceKept = {}
function FM.OwnPaceNow(crafted, nowMinutes)
    local r, step, n = FM.R(), FM.RowsStep(nowMinutes), 0
    for _ in pairs(crafted) do n = n + 1 end
    local k = paceKept
    if k.r ~= r or k.step ~= step or k.n ~= n then
        local ok, pace, seen = pcall(FM.OwnPace, crafted, nowMinutes)
        k = { r = r, step = step, n = n, pace = ok and pace or nil, seen = ok and seen or nil }
        paceKept = k
    end
    return k.pace, k.seen
end

-- The character a recipe's route counts for: another character's key (FRV-12), nil for the logged-in one
local function RouteChar(craft)
    return type(craft) == "table" and craft.other and craft.char or nil
end

-- The days n crafts of a row take to sell at FM.PAYBACK_PACE of its made item's buyers a day (row.buyersDay), times
-- your own pace where it is known (row.ownPace, FRV-752); nil when the buyers are not known
function FM.PaybackDays(crafts, row)
    local perDay = type(row) == "table" and row.buyersDay
    if type(crafts) ~= "number" or type(perDay) ~= "number" or perDay <= 0 then return nil end
    return crafts * FM.CraftYield(row.craft) / (FM.PAYBACK_PACE * perDay * (row.ownPace or 1))
end

-- What a row's way to learn (row.route, Learn's choice) costs at a standing with its vendor; a pattern on the AH and
-- a way without a price: the row's own learn cost
local function RecipeAt(row, standing)
    local route = row.route
    if type(route) == "table" and route.kind ~= "ah" and type(route.price) == "number" then
        return FM.RoutePriceAt(route, standing)
    end
    return row.learnCost
end

-- What a Learn row's recipe adds a day (FRV-752): at your own pace (row.ownPace; without one as the second), and if
-- always listed, FM.PAYBACK_PACE of its buyers a day; 0, 0 when it earns nothing or the buyers are not known
function FM.LearnPerDay(row, hour)
    local profit = FM.LearnProfit(row, hour)
    if type(profit) ~= "number" or profit <= 0 or type(row.buyersDay) ~= "number" then return 0, 0 end
    local always = profit * FM.PAYBACK_PACE * row.buyersDay / FM.CraftYield(row.craft)
    return always * (row.ownPace or 1), always
end

-- A Learn row's route and days (in the pass, after LearnInfo): row.repRoute, row.routeCost and row.routeRecipe (the
-- recipe at the standing reached) for a row with a route, row.payback counting them; row.buyersDay (FM.Buyers of the
-- made item) and row.paybackDays (of the payback Learn shows, FM.LearnPayback) for every row with one. view: the pass's
-- prices; nowMinutes: the pass's time
function FM.LearnRoute(row, view, nowMinutes)
    row.repRoute, row.routeCost, row.routeRecipe, row.paybackDays = nil, nil, nil, nil
    local craft = row.craft
    if nowMinutes then
        local ok, d = pcall(FM.ItemDemand, row.key, nowMinutes)
        row.buyersDay = ok and d.buyers.perDay or nil
    end
    local lock = row.learned == false and FM.RepLocked and FM.RepLocked(craft)
    local route = lock and FM.RepRoute and FM.RepRoute(lock, RouteChar(craft), view)
    local recipe = route and RecipeAt(row, route.standing)
    if route and type(recipe) == "number" then
        row.repRoute, row.routeCost, row.routeRecipe = route, route.cost, recipe
        row.payback = nil
        if type(row.profit) == "number" and row.profit > 0 then row.payback = (route.cost + recipe) / row.profit end
    end
    local payback = FM.LearnPayback(row)
    if type(payback) == "number" and payback > 0 then
        row.paybackDays = FM.PaybackDays(math_max(1, math.ceil(payback - 1e-9)), row)
    end
end

-- The other recipes a row's route also unlocks (the tooltip's "Also unlocks"): the Learn rows (rows: FM.trade.learn) of
-- the same character that the same faction locks at the route's standing or a lower one and that earn something; and
-- the days the route and all their recipes (this row's too, each at the standing reached) take to come back from their
-- profit a day together (hour: at the prices now). nil without a route or without such a row; days nil when no profit a
-- day is known
function FM.RouteAlsoUnlocks(row, rows, hour)
    local route = type(row) == "table" and row.repRoute
    if not route then return nil end
    local char = RouteChar(row.craft)
    local list = {}
    FM.EachCrafterRow(rows, function(other) -- (another character's rows among them, FRV-622)
        if other ~= row and other.learned == false and type(other.craft) == "table" and RouteChar(other.craft) == char
            and (FM.LearnProfit(other, hour) or 0) > 0 then
            local lock = FM.RepLocked and FM.RepLocked(other.craft)
            if lock and lock.standing <= route.standing and FM.RepFactionID(lock.faction) == route.faction then
                list[#list + 1] = other
            end
        end
    end)
    if not list[1] then return nil end
    local gold, perDay = route.cost + (row.routeRecipe or RecipeAt(row, route.standing) or 0), (FM.LearnPerDay(row, hour))
    for _, other in ipairs(list) do
        gold = gold + (RecipeAt(other, route.standing) or 0)
        perDay = perDay + (FM.LearnPerDay(other, hour))
    end
    return { rows = list, days = perDay > 0 and gold / perDay or nil }
end

-- One lost deposit per unit, listed a stack at a time, added to the min item sell (and today's break-even): of the
-- length one listing of a stack runs at the row's List at (FM.ListingLength, FRV-828; 8h without a price or buyers).
-- The unit's cost is the one the min item sell covers
local function AddDeposit(row)
    if row.depUnit or not row.minSell or not FM.Deposit then return end
    local id = FM.ItemIDFromKey(row.key)
    local stack = id and C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
    if type(stack) ~= "number" or FM.IsSecret(stack) or stack < 1 then stack = 1 end
    local now = reader and reader.now or FM.Now()
    local demand = FM.ItemDemand(row.key, reader and reader.nowMinutes or Minutes(now))
    local duration, why = FM.ListingLength(row.key, { n = stack, price = row.listAt or row.sell,
        cost = (row.breakEven or row.minSell) * (1 - AH_CUT), commodity = stack > 1, perDay = demand.buyers.perDay,
        usual = (UsualNow(row.key, now)) })
    local deposit = FM.Deposit(row.key, stack, duration)
    if not deposit then return end
    row.depUnit, row.depHours, row.depWhy = deposit / stack, duration == 1 and 2 or 8, why
    AddLostDeposit(row)
end

-- A Vendor flip of the Flip tab (FRV-327: the Vendor tab's rows since 1.89): a vendor row with the Flip columns' numbers. Buy = its units at the vendor's price
-- (row.flipMax: the demand rules of a vendor pick, FM.VendorFlipSizer in trade/picks/Remake.lua; never more than the vendor's
-- limited stock), listed now for 8h at the row's List at; Sells, Profit and Worst by FM.FlipOutcome as for the AH
-- flips (one listing of all of it: its units are one batch at most). Returns a copy (kind "vendor", vendorFlip, profit =
-- the expected profit as on the tab's other rows, unitProfit = the row's per unit), or nil when it buys or earns nothing
function FM.VendorFlipRow(row)
    if type(row) ~= "table" or type(row.flipMax) ~= "number" or type(row.sell) ~= "number" or type(row.vendorUnit) ~= "number" then
        return nil
    end
    local units = row.flipMax
    local limited = row.offer and row.offer.limited
    if type(limited) == "number" then units = math_min(units, limited) end
    units = math_floor(units)
    if units < 1 then return nil end
    local copy = {}
    for k, v in pairs(row) do copy[k] = v end
    copy.kind, copy.strategy, copy.vendorFlip = "vendor", FLIP.NAME.vendor, true
    copy.units, copy.top, copy.cost, copy.batch = units, row.vendorUnit, units * row.vendorUnit, units
    local expected, worst, chance = FM.FlipOutcome(copy, row.flipCommodity, row.flipDep, units, copy.cost)
    if expected <= 0 then return nil end
    copy.expected, copy.worst, copy.chance, copy.hours, copy.score = expected, worst, chance, 0, expected
    copy.unitProfit, copy.profit = row.profit, expected
    copy.p1g = copy.cost > 0 and expected / copy.cost * 10000 or 0
    return copy
end

-- The Flip tab's rows (FRV-327): the pass's AH flips (trade.flips) and its Vendor flips (FM.VendorFlipRow over
-- trade.vendor, each at the cheapest of its vendors). opts = { noVendor, noFlip (the tab's Exclude vendor flips / AH
-- flips) }. The Vendor flips are made once per pass (kept on the pass: trade.vendorFlips)
function FM.FlipTabRows(trade, opts)
    opts = opts or {}
    local out = {}
    if type(trade) ~= "table" then return out end
    if not opts.noFlip then
        for _, row in ipairs(trade.flips or {}) do out[#out + 1] = row end
    end
    if opts.noVendor then return out end
    local kept = trade.vendorFlips
    if not (type(kept) == "table" and kept.from == trade.vendor) then
        kept = { from = trade.vendor, rows = {} }
        for _, row in ipairs(trade.vendor or {}) do kept.rows[#kept.rows + 1] = FM.VendorFlipRow(row) end
        trade.vendorFlips = kept
    end
    for _, row in ipairs(kept.rows) do out[#out + 1] = row end
    return out
end

FM.trade = nil
local running = false
-- What was asked for while a pass ran: why (words of FM.TIMING_WHY joined by "+") and whether any of it needs everything
-- computed again, not only a new plan (FRV-565); nil while nothing was
local queued
-- What makes the pass that runs (or the next one) make a plan (FRV-721); none of the three: it makes the tabs' rows alone
local planRequested = false -- you asked for it: Refresh, or a changed input with its trigger ticked
local planAuto = nil        -- the ticked trigger of "Auto-refresh triggers" that does ("login" only while no other does)
local ComputeTrade          -- the pass (below); only FM.RequestPass starts one, and RunQueued the one it made wait
-- The causes that change only what you hold (your bags, mail and gold), not what the tabs' rows are made of (FRV-767):
-- those of the triggers with holds, { mail, stock, buy, craft = true }
local HOLDINGS = {}
for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
    for _, why in ipairs(trigger.holds and trigger.why or {}) do HOLDINGS[why] = true end
end

---------------------------------------------------------------- the Flip tab after an AH search (FRV-390, FRV-391)
-- A search answer (scan/Search.lua: a full or empty one, FM.live, or a browse search's cheapest listings, FM.liveMin)
-- judges the Flip tab's rows of its items again at once, as the pass judges them (FlipRowNow): a flip it shows gone
-- leaves the tab (its reason in trade.flipGoneWhy, Picks' "Not in the picks"), a smaller one shows its numbers, one
-- still there is fresh by the search's time. The plan's picks follow on their own (FM.FlipSearched, trade/picks/Flip.lua).
-- A search that comes while a pass runs is judged on its rows and its picks once it is done (followLater; FRV-625: the
-- picks were judged only on the plan before it, so a pick the new plan made from older listings stayed)
local followLater = {}

-- Judges the rows of these items again in trade (the pass's result); returns whether any changed
local function FollowRows(trade, keys)
    if type(trade) ~= "table" or trade.empty or type(trade.flips) ~= "table" then return false end
    local r = FM.R()
    -- a newer snapshot than the rows' is one no pass reads before Refresh (FRV-673; a ticked trigger's pass would run
    -- now), so the item alone is judged on that snapshot and the search
    local t = r.last and r.last.t
    if not (t and type(r.last.fp) == "table") then return false end
    local view = FpView(r.last)
    local now = FM.Now()
    local index = {}
    for _, row in ipairs(trade.flips) do index[row.key] = row end
    local new, added, changed = {}, {}, false
    for _, key in ipairs(keys) do
        local old = index[key]
        -- an item without a row gets one only from a full search (a browse search never makes a flip)
        local p = (old or FM.FlipLive(key, t) or FM.FlipPartial(key, t)) and not (FM.HasVariants(key) or FM.SuffixUnknown(key))
            and view.Get(key) or nil
        if not (p and p.ladder[1]) and old and t ~= trade.t and new[key] == nil then
            -- the newer snapshot lists none of it at all: gone once the search shows none at its price either
            local _, live = FM.FlipLadder(key, t, {})
            local browse = FM.FlipBrowseGone(key, t, old.top)
            local units, known = FM.FlipLiveUnits(live, old.top or 0)
            if browse or live and known and units == 0 then
                new[key], changed = false, true
                trade.flipGoneWhy = trade.flipGoneWhy or {}
                trade.flipGoneWhy[key] = FM.FlipGoneWhy(key, t, browse or live, old.top)
            end
        end
        if p and p.ladder[1] and new[key] == nil then
            local row, _, goneWhy = FlipRowNow(key, p, now, t)
            if row then
                -- what the pass adds to a row, which no search changes: its sales, then the lost deposit
                if old then
                    row.sold12, row.soldWide = old.sold12, old.soldWide
                else
                    row.sold12, row.soldWide = SoldLatest(key, trade.nowMinutes or Minutes(now))
                    added[#added + 1] = row
                end
                pcall(AddDeposit, row)
            end
            new[key] = row or false
            if goneWhy or old then
                trade.flipGoneWhy = trade.flipGoneWhy or {}
                trade.flipGoneWhy[key] = goneWhy
            end
            changed = changed or row ~= nil or old ~= nil
        end
    end
    if not changed then return false end
    local list = {}
    for _, row in ipairs(trade.flips) do
        local judged = new[row.key]
        if judged == nil then
            list[#list + 1] = row
        elseif judged then
            list[#list + 1] = judged
        end
    end
    for _, row in ipairs(added) do list[#list + 1] = row end
    trade.flips = list
    return true
end

-- A search answered for one item (key) or several (a list): the Flip tab follows (above)
function FM.FlipFollowSearch(keys)
    if type(keys) ~= "table" then keys = { keys } end
    if running then
        for _, key in ipairs(keys) do followLater[key] = true end
        return false
    end
    -- (a light pass can have read its picks' listings before: it looks at them again once it is done, FRV-768)
    for _, key in ipairs(FM.LightBusy() and keys or {}) do followLater[key] = true end
    local changed = FollowRows(FM.trade, keys)
    if changed and FM.RefreshTable then FM.RefreshTable() end
    return changed
end

-- The searches that came while a pass ran, judged on its result
local function FollowLater(trade)
    if not next(followLater) then return end
    local keys = {}
    for key in pairs(followLater) do keys[#keys + 1] = key end
    followLater = {}
    local ok, err = pcall(FollowRows, trade, keys)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    for _, key in ipairs(FM.FlipSearched and keys or {}) do
        local done, why = pcall(FM.FlipSearched, key)
        if not done and geterrorhandler then geterrorhandler()(why) end
    end
end

-- What one plan of the Picks tab is made of: a pass that makes no new plan keeps these. Every field
-- FM.ComputePicks writes belongs here (pickProfit and pickShort: the summary's Profit and why the plan has fewer picks,
-- FRV-126, FRV-133), then when and with what it was made
-- (pickNow, pickCarry, pickRemoved, pickListed: what the plan made again after an edit starts from; pickSetDropped: the
-- set picks it could not plan, nil once FM.DropFailedSetPicks has dropped them; FRV-188; pickPlaces, pickShare: the
-- places its last pass shared the budget over and the share its picks out of scope were judged with, FRV-240;
-- pickFrozenNeed: the gold its frozen and accepted picks need, FRV-627;
-- pickDynamic, pickCountWhy: a plan whose count the plan chose and why it chose that many, FRV-268; pickWide: the picks
-- that took the gold of the empty places, or what was left once all were filled (more, FRV-751), and the candidates no
-- pick even with it, FRV-243; pickMinSlots: the places a
-- dynamic count's minimum score is counted over when more than its picks, pickLeft: the picks of the plan before that
-- this one dropped and why, FRV-282; pickFormula: the Picks formula it was made with, FRV-368; pickMoved: the last change
-- of the data it read, FM.DataUnread, FRV-721; pickLinked: the links between its picks its totals count, FRV-722;
-- pickSoldBack: its crafts from held materials alone, whose finished units the next plans still list, FRV-792;
-- pickFrozenTook: what its frozen picks took of your units and the listings, for a pick made again after an edit, FRV-1033)
local PICK_FIELDS = { "picks", "pickLevels", "pickBudget", "pickSlots", "pickWhy", "pickRank", "pickExtra", "pickPlan",
    "pickNeed", "pickDeposits", "pickExpected", "pickGold", "pickFunds", "pickProfit", "pickShort", "pickAt", "pickT", "pickListings",
    "pickStock", "pickRecipes", "pickEdit", "pickOwned", "pickFrozenNeed", "pickNow", "pickCarry", "pickRemoved", "pickSetDropped", "pickListed",
    "pickSpent", "pickPlaces", "pickShare", "pickDynamic", "pickCountWhy", "pickWide", "pickMinSlots", "pickLeft", "pickFormula",
    "pickSettings", "pickInputs", "pickWait", "pickMoved", "pickLinked", "pickSoldBack", "pickFrozenTook" }
FM.PICK_FIELDS = PICK_FIELDS

-- The craft numbers "Past 3 days" averages stay the latest scan's alone (FRV-196): a row a material's reference
-- price raised is priced again without references for the history line (its sell price judged the same way)
local function LadderRows(rows, view)
    local ladderView
    local out = {}
    for i, row in ipairs(rows) do
        if row.refUsed and row.craft then
            ladderView = ladderView or setmetatable({ noRef = true }, { __index = view })
            local again = CraftRow(row.craft, ladderView)
            JudgeSell(again)
            out[i] = again
        else
            out[i] = row
        end
    end
    return out
end

-- The materials of this pass's recipes listed in the latest snapshot: their reference prices are read sliced
-- before the rows (each one parses the item's records)
local function ListedMaterials(sources, view)
    local keys, seen = {}, {}
    for _, list in ipairs({ sources.crafts or {}, sources.later or {} }) do
        for _, craft in ipairs(list) do
            for _, g in ipairs(craft.reagents or {}) do
                local p = not seen[g.key] and view.Get(g.key)
                if p and p.ladder[1] then keys[#keys + 1] = g.key end
                seen[g.key] = true
            end
        end
    end
    return keys
end

---------------------------------------------------------------- when the marketplace computes (FRV-673, FRV-721)
-- FM.RequestPass(cause) is the one way a pass starts (its engine, ComputeTrade, is local to this file; a test reads every
-- file for other ways), so each pass has a cause, which /ffm perf names with the time and Auto-refresh's state. "Auto-refresh",
-- in the title bar above Refresh (FM.AutoRefresh in core/Core.lua; Picks' own until 1.174, FRV-63, FRV-221), is one switch:
--   * off (the default): only Refresh makes a Picks plan. No scan, AH visit, mail, craft, purchase, setting, login,
--     /reload or timer does
--   * on: the causes ticked in Settings > General > "Auto-refresh triggers" (FM.AUTO_TRIGGERS; by default all but a login
--     and your auctions, FRV-771) make one too, which keeps what you crafted of the picks before, or, what changes only
--     what you hold, have the plan shown read again (FM.LightPass). "Filters changed" is the one gate of what you change on
--     every tab: the plan's inputs (FM.FollowInputs), and those of the tab shown that its numbers do not have yet
--     (FM.FollowTabInputs)
--   * what no trigger stands for waits for the next plan: Refresh glows (FM.TabWaits)
--   * a pass without a plan makes the rows of the tabs alone, a plan shown stays as it is: when the marketplace opens and the
--     session has no rows yet ("open"), and, with its trigger ticked, for item data the client loaded late ("late", FRV-950). Picks
--     never waits for such a pass: it shows the plan saved at logout at once (FM.ShowSavedPlan), without a loader
--   * a cause counts when its trigger is ticked as it comes and stays so until its pass: unticked meanwhile (or Auto-refresh
--     off) it waits for Refresh, also when ticked again (FM.DropUnticked, FRV-921)
--   * nothing asks for a pass when the Auction House or the mailbox closes: what computes just after a visit is a change
--     made in it, SETTLE seconds after the last one of any kind (FRV-950; the loader names it, FM.TradeCause)
do
    local SETTLE = FM.SETTLE_SECONDS -- seconds without another change before the pass: a burst (posts, crafts, mails) makes one
    local LONGEST = 120 -- seconds after the first change a pass is owed to it runs at the latest
    local n = 0         -- how many changes this session
    local real = 0      -- the number of the last one that is more than the game's own data coming in late
    local first         -- when the first one came a pass is owed to: its trigger was ticked, or only rows lack late data
    local last          -- when the last one came, whatever it was
    local due = {}      -- the causes whose trigger was ticked as they came, which no plan has read yet, in their order:
                        -- { cause, the number of its last change, true: it waits for Refresh, its trigger was unticked } each
    local lateOwed = false -- whether the trigger of late item data was ticked as the last of it came, and still is
    local INPUTS_SETTLE = 1.5 -- seconds after the last changed input before the plan, or the tab's computing
    local followed = {} -- what follows its inputs, by name: the plan ("plan"), a tab (its id). Each: left = the inputs as
                        -- they were when nothing was owed for them (their trigger did not count, or the numbers had them):
                        -- only a change from them is followed; waited = those its timer runs for

    local function Time()
        return GetTime and GetTime() or 0
    end

    local function AddDue(cause)
        if not FM.PassDue() then first = Time() end -- none was owed before it: the two minutes are its own
        for _, d in ipairs(due) do
            if d[1] == cause then
                d[2], d[3] = n, nil
                return
            end
        end
        due[#due + 1] = { cause, n }
    end

    -- A trigger that is no longer ticked (or Auto-refresh off) owes nothing from then on: what came for it waits for
    -- Refresh, as what comes without its trigger does, and ticked again it computes nothing for it (FRV-921). Read whenever
    -- a setting changed (FM.FollowInputs) and before what is owed is looked at
    function FM.DropUnticked()
        local owed, dropped = false, false
        for _, d in ipairs(due) do
            if not d[3] and not FM.AutoTrigger(d[1]) then d[3], dropped = true, true end
            owed = owed or not d[3]
        end
        if dropped and not owed then first, last = nil, nil end
        if lateOwed and not FM.AutoTrigger("late") then lateOwed = false end
    end

    -- What waits for Refresh since its trigger was unticked, for its glow and tooltip (FM.PlanWaits); nil: nothing. A
    -- changed filter and the login are no change of the data: the plan's settings and its snapshot tell those
    local DROPPED = { mail = "your mail changed", stock = "your bags, bank or gold changed", buy = "a purchase of yours",
        craft = "a craft of yours", post = "a post of yours", cancel = "an auction you cancelled",
        sale = "a sale or an ended auction of yours", scan = "newer AH data", feed = "newer AH data",
        recipes = "your recipes changed", skill = "your skill changed", spec = "your specialization changed",
        reputation = "your reputation changed", legacy = "your Legacy perks changed", forget = "a character is gone" }
    function FM.DataWaits()
        for _, d in ipairs(due) do
            if d[3] and DROPPED[d[1]] then return DROPPED[d[1]] end
        end
        return nil
    end

    -- The first cause a plan is owed to now, nil: none. settled: and the changes have settled, so it may start
    function FM.PassDue(settled)
        FM.DropUnticked()
        local cause
        for _, d in ipairs(due) do
            if not cause and not d[3] then cause = d[1] end
        end
        if cause and settled and last and Time() - last < SETTLE and Time() - (first or last) < LONGEST then return nil end
        return cause
    end

    -- A plan read the changes up to this number (trade.moved of its pass). light: the plan shown read again, which has only
    -- what you hold: what else waits for Refresh waits on
    function FM.DataPlanned(upTo, light)
        local left = {}
        for _, d in ipairs(due) do
            if d[2] > upTo or light and d[3] and not HOLDINGS[d[1]] then left[#left + 1] = d end
        end
        due = left
        if not FM.PassDue() then first, last = nil, nil end
    end

    -- A cause a light pass had read (FM.LightPass) is owed its plan again: that pass gave way before its end
    function FM.PassOwed(cause)
        if FM.AutoTrigger(cause) then AddDue(cause) end
    end

    -- Whether every cause a plan is owed to changes only what you hold (HOLDINGS)
    local function OnlyHoldings()
        for _, d in ipairs(due) do
            if not HOLDINGS[d[1]] and not d[3] then return false end
        end
        return true
    end

    -- Whether data that came late, with its trigger ticked, is all the numbers shown lack
    local function LateOnly()
        local trade = type(FM.trade) == "table" and FM.trade or nil
        return lateOwed and trade ~= nil and not trade.empty and not trade.rowless and (trade.moved or 0) ~= n
            and (trade.movedReal or 0) == real
    end

    -- The pass for what waits, SETTLE seconds from now unless another change comes (that one waits for its own)
    local function Later()
        local mine = n
        last = Time()
        if LateOnly() then first = first or last end
        if not (C_Timer and C_Timer.After) then return end
        C_Timer.After(SETTLE, function()
            if mine ~= n and not (first and Time() - first >= LONGEST) then return end
            if FM.PassDue() then
                -- a closed marketplace computes when it opens
                if FM.TableAnyShown() then FM.EnsureTrade() end
            elseif LateOnly() then
                FM.FollowLateData()
            end
        end)
    end

    -- Data the numbers are made of changed (why: a word of FM.TIMING_WHY). Its trigger ticked: the open marketplace plans
    -- once the changes settled, a closed one when it opens (FM.EnsureTrade); else it waits for the next plan.
    -- late: only the client's data of an item that came after the numbers were made (the trigger "late"); its pass keeps the
    -- plan
    function FM.DataMoved(why, late)
        n = n + 1
        if late then
            lateOwed = FM.AutoTrigger("late")
        else
            real = n
            if FM.AutoTrigger(why) then AddDue(why) end
        end
        Later()
    end

    -- The causes that came since a pass started: at its end they get their own
    function FM.DataAfterPass()
        if FM.PassDue() or LateOnly() then Later() end
    end

    -- The changes a pass that starts now reads (out.moved), and the last real one of them (out.movedReal). plan: it makes a
    -- plan, which is what the causes wait for (one that joins it later: its plan step, FM.DataPlanned); without one it reads
    -- the late data. light: it reads the plan shown again
    function FM.DataSeen(plan, light)
        if plan then FM.DataPlanned(n, light) elseif not FM.PassDue() then first = nil end
        return n, real
    end

    -- Whether a real change is not in the plan shown (none shown yet: since login): what the plan saved at logout says
    -- (trade/PickState.lua); item data that came late is none
    function FM.DataUnread()
        local trade = type(FM.trade) == "table" and FM.trade or nil
        return (trade and trade.picks and trade.pickMoved or 0) ~= real
    end

    -- A new pass, or the pass that runs takes it along; the only way one starts. cause (a word of FM.TIMING_WHY):
    --   * "refresh": every tab and a new plan
    --   * "open", "late": the rows of the tabs, no plan
    --   * any other: one of FM.AUTO_TRIGGERS, does nothing unless it is ticked and Auto-refresh on. What changes only what
    --     you hold (HOLDINGS) keeps the plan shown and reads it again (a light pass, FM.LightPass, FRV-768); where that
    --     cannot be, it makes a new plan on the rows shown while they stand (FM.RowsStand, FRV-767), as "inputs" does
    --     (FRV-565). Any other computes every tab and the plan
    -- onDone runs once, after the pass that serves it. newPlan: no light pass (one that ended in a new plan asks so).
    -- Returns whether one does
    function FM.RequestPass(cause, onDone, newPlan)
        local rows = cause == "open" or cause == "late"
        if not rows and cause ~= "refresh" and not FM.AutoTrigger(cause) then return false end
        -- the marketplace off (FRV-253): nothing of it runs, no plan in the background; a trigger plans once it is on and
        -- opens (the deep scans' records stay, so the tabs lose nothing)
        if FM.MarketEnabled and not FM.MarketEnabled() then
            if not rows and cause ~= "refresh" then AddDue(cause) end
            return false
        end
        if HOLDINGS[cause] and not newPlan and not running and OnlyHoldings() and FM.LightPass(cause, onDone) then return true end
        if cause == "refresh" or cause == "inputs" then
            planRequested = true
        elseif not rows and (not planAuto or planAuto == "login") then
            planAuto = cause
        end
        ComputeTrade(onDone, cause, cause == "inputs" or HOLDINGS[cause] == true)
        return true
    end

    -- Computes again what a changed input is of, with the trigger "Filters changed" ticked, once the changes stopped for a
    -- moment, while the marketplace is open (a closed one: when it opens). What changed before the trigger was ticked, or
    -- before this session, waits for the next computing as any other cause does. f: its entry of followed; Read: its inputs
    -- now as one value; Waits: whether the numbers shown were made with others; Busy: it is being computed (which reads
    -- them, or is followed by a draw); Run: computes it; again: looks once more
    local function Follow(f, Read, Waits, Busy, Run, again)
        local now = Read()
        if not FM.AutoTrigger("inputs") then
            f.left, f.waited = now, nil
            return
        end
        if now ~= f.left then f.left = nil end -- (changed since: also a value put back counts then)
        if f.left ~= nil or now == f.waited or Busy() or not (C_Timer and C_Timer.After) then return end
        if not Waits() then
            f.left, f.waited = now, nil
            return
        end
        f.waited = now
        C_Timer.After(INPUTS_SETTLE, function()
            if f.waited ~= now then return end -- a later change has its own
            f.waited = nil
            if Busy() or not (FM.TableShown and FM.TableShown()) then return end
            if Read() ~= now then return again() end
            if not Waits() then return end
            f.left = now -- taken: what it does not take waits for the next one, so nothing computes twice for one change
            Run()
        end)
    end

    -- The plan's inputs (FM.PlanSettings). Read after every change of a setting (FM.RefreshTable, open or not) and at every
    -- draw of the table. Picks without a plan (that of another version is not shown) gets its first one the same way
    followed.plan = {}
    function FM.FollowInputs()
        FM.DropUnticked()
        local f, missing = followed.plan, FM.PlanMissing()
        if missing and not f.missing then f.left, f.waited = FM.PlanSettings(), nil end -- its first look without one
        f.missing = missing
        Follow(f, FM.PlanSettings, function() return FM.PlanMissing() or FM.PlanInputsMoved() end, FM.PlanPending,
            function() FM.RequestPass("inputs") end, FM.FollowInputs)
    end

    -- The inputs of the tab shown that are none of the plan's (FRV-765): Farm's and Level up's choices, the gear a Level,
    -- a rarity or Set takes in on Upgrades. The filters of Craft, Flip, Learn and Items hide and show rows that are there,
    -- so one changes them at once; when the tab's numbers are older than the data (FM.TabWaits), it has them computed too.
    -- Read at every draw of the table; FM.TableFollow (ui/table/Render.lua) computes the tab
    function FM.FollowTabInputs(tab)
        if tab.picks or not FM.TableComputes(tab) then return end
        local f = followed[tab.id]
        if not f then
            f = { left = FM.TabInputs(tab) } -- its first look: nothing changed yet
            followed[tab.id] = f
        end
        Follow(f, function() return FM.TabInputs(tab) end, function() return FM.TabWaits(tab) ~= nil end,
            function() return FM.TabBusy(tab) or not FM.TableShows(tab) end, function() FM.TableFollow(tab) end,
            function() FM.FollowTabInputs(tab) end)
    end

    FM.On("PLAYER_LOGIN", function() followed.plan.left = FM.PlanSettings and FM.PlanSettings() end)
end

-- "Let the plan choose the number of picks" (settings panel, per character, default on, FRV-268): each new plan chooses how many picks it
-- has (FM.PicksCount in trade/picks/Count.lua); off, "Picks [Y]" (tableInvestPicks) decides as before
function FM.PicksDynamic()
    return FM.GetSettings().tablePicksDynamic ~= false
end

-- "Picks formula" (the Picks tab's dropdown, per character, FRV-368, FRV-369): how a plan weighs your gold against your
-- time (theta in trade/picks/Base.lua): "ppg" (Maximize PPG, the plan of 1.102: time does not count), "optimized" (Optimized
-- profit, the default) or "pph" (Maximize PPH); any other value reads as the default
FM.PICKS_FORMULAS = { ppg = true, optimized = true, pph = true }
function FM.PicksFormula()
    local formula = FM.GetSettings().tablePicksFormula
    return FM.PICKS_FORMULAS[formula] and formula or "optimized"
end

-- "Keep edits" (Picks tab, default on, FRV-188; "Lock manual plan changes" until 1.58): a new plan keeps the amounts
-- you set, in their places
function FM.PicksLockManual()
    return FM.GetSettings().tablePicksLockManual ~= false
end

-- The set picks a plan could not plan at all (FRV-188, out.pickSetDropped): their numbers end, the chat says why
function FM.DropFailedSetPicks(out)
    for key, why in pairs(type(out.pickSetDropped) == "table" and out.pickSetDropped or {}) do
        if FM.SaveSetPick then FM.SaveSetPick(key, nil) end
        FM.Print(tostring(FM.GetName(key)) .. ": the amount you set is no longer kept, " .. tostring(why) .. ".")
    end
    out.pickSetDropped = nil
end

-- The set picks a new plan keeps (FRV-188): the ones that did not end (done, ignored), or none with "Lock manual plan
-- changes" off (a new plan starts from its own numbers: your amounts are dropped)
function FM.KeptSetPicks()
    if not FM.SetPickList then return nil end
    if not FM.PicksLockManual() then
        FM.ClearSetPicks()
        return nil
    end
    FM.PruneSetPicks()
    if FM.SetPicksPlanned then FM.SetPicksPlanned() end -- what a vendor resell had as of this plan
    return FM.SetPickList()
end

---------------------------------------------------------------- a new plan on the rows shown (FRV-565)
-- A plan alone (a changed input with its trigger ticked, FM.RequestPass "inputs"; mail, bags, a purchase or a craft with
-- theirs, FRV-767) needs the rows it is made of, not new ones: the crafts, the recipes to learn, the vendor resells and
-- the flips (the pass's steps before your set picks' rows). So such a pass keeps the rows shown and makes only the rest,
-- while all those steps read is as it was at the start of the pass that made the rows (FM.RowsSignature). Refresh and new
-- data always compute everything
local PLAN_STEP = 12 -- the first step of a plan: your set picks' rows, then the deposits, the plan

-- The settings the steps before the plan read (REFERENCE.md, Marketplace). One more there needs its name here: a test
-- reads them all (tests/foreverfreemarket/planrows_test.lua)
FM.ROW_SETTINGS = { "stockOtherChars", "tableMatRefHours", "tableTimePct", "tableCircPct", "tableFirstPct" }

-- What a pass writes before its plan, and what tells whether that still holds
local ROW_FIELDS = { "crafts", "past", "pastScans", "pastEstimated", "pastSince", "learn", "vendor", "flips",
    "flipVendorWhy", "flipGoneWhy", "ownPace", "ownPaceOf", "rowsAt", "rowsOf" }

-- The step of the time the rows are made at (FRV-767). They count sales, buyers, prices and averages over the scans of the
-- last 8, 12, 24 and 72 hours and over whole days, each by the scan's minute. So the minutes that pass change nothing until
-- a scan leaves one of those windows or a day begins: with a data import an hour that is a few minutes of each hour. The
-- step names the newest scan that has left each window, the day, and how many scans are still to come (a clock set back)
local ROW_WINDOWS = { BUYERS_NOW, WINDOW_12H, FRESH_MINUTES, HISTORY_MIN, HISTORY_MIN + 1 } -- (+ 1: Averages counts 72h whole)
local rowsStep = {}
function FM.RowsStep(nowMinutes)
    local scans = FM.R().scans
    scans = type(scans) == "table" and scans or {}
    local memo = rowsStep
    if memo.scans == scans and memo.count == #scans and memo.last == scans[#scans] and memo.now == nowMinutes then
        return memo.step
    end
    local left, ahead = {}, 0
    for i = 1, #ROW_WINDOWS do left[i] = 0 end
    for _, scan in ipairs(scans) do
        local minutes = type(scan) == "string" and Dec(scan:match("^%a([^,]*)"))
        if minutes and minutes > nowMinutes then
            ahead = ahead + 1
        elseif minutes then
            for i, window in ipairs(ROW_WINDOWS) do
                if minutes <= nowMinutes - window and minutes > left[i] then left[i] = minutes end
            end
        end
    end
    local step = DayOf(FM.EPOCH + nowMinutes * 60) .. ":" .. ahead .. ":" .. table_concat(left, ":")
    rowsStep = { scans = scans, count = #scans, last = scans[#scans], now = nowMinutes, step = step }
    return step
end

-- What the steps before the plan read, by name: the realm's data and its newest snapshot, the character, the recipes and
-- vendors (FM.sources), the counters of what changes behind them, the step of the time (now, nil: this moment) and the
-- settings. held: what they asked of your stock, filled while they run (FM.AskHeld). The Flip rows follow the AH searches
-- since the snapshot on their own (FM.FlipFollowSearch)
function FM.RowsSignature(now)
    local r = FM.R()
    local sales = type(r.invoices) == "table" and r.invoices or {}
    local sig = { realm = r, last = r.last, t = r.last and r.last.t, char = FM.PlayerName(), sources = FM.sources,
        held = {}, step = FM.RowsStep(Minutes(now or FM.Now())),
        data = FM.RowsVersion(),            -- the items' records and everything else saved of the market
        listings = FM.listingsVersion or 0, -- your posts and auction lists
        posts = FM.postsVersion or 0,       -- what a post turned out to be (its auction ID, its deposit)
        sales = #sales .. "|" .. tostring(sales[#sales]), -- your sale mails
        recipes = FM.recipesVersion or 0,
        visits = FM.visitsVersion or 0,     -- vendors and trainers you opened (their prices, what they teach)
        reputation = FM.reputationVersion or 0,
        spec = FM.specVersion or 0,         -- the character's specializations (what it can learn)
        items = FM.itemsVersion or 0 }      -- what the client did not know of an item when the rows asked
    local settings = FM.GetSettings()
    for _, key in ipairs(FM.ROW_SETTINGS) do sig[key] = settings[key] end
    return sig
end

-- Of your auctions the rows read how fast your pieces sell (FM.OwnPaceNow, once per step) and how many units a vendor flip
-- still has room for (FM.VendorFlipSizer): numbers Learn and Flip show and no plan reads. So for a plan after your mail,
-- bags, a purchase or a craft they do not count (FRV-767), unless "Your auctions" is ticked: its changes compute everything
local YOURS = { listings = true, posts = true, sales = true }
local function YoursCount(why)
    return not HOLDINGS[why] or FM.AutoTrigger("sale")
end

-- Whether what rows are made of is as it was (an FM.RowsSignature) at a moment (now). but: a name that does not count;
-- yours: whether your auctions do
local function Unchanged(was, now, yours, but)
    local is = FM.RowsSignature(now)
    local function Counts(name)
        return name ~= "held" and name ~= but and (yours or not YOURS[name])
    end
    for name, value in pairs(is) do
        if was[name] ~= value and Counts(name) then return false end
    end
    for name in pairs(was) do
        if is[name] == nil and Counts(name) then return false end
    end
    return not FM.HeldAsAsked or FM.HeldAsAsked(was.held)
end

-- Whether the rows of a pass's result (trade) are what a pass at now would make again, for a plan asked for by why (nil:
-- you, or a changed input)
function FM.RowsStand(trade, now, why)
    if type(trade) ~= "table" or trade.empty or trade.err or type(trade.rowsOf) ~= "table" then return false end
    if now < (trade.rowsAt or 0) then return false end
    return Unchanged(trade.rowsOf, now, YoursCount(why))
end

---------------------------------------------------------------- a request while a pass runs (FRV-568)
-- It is handled by what it needs, so no second whole pass follows one whose rows are right:
--   * what the rows are made of (FM.RowsSignature) is as it was: the rows the pass makes are those the request needs. A
--     plan asked for before the plan step is made by that step, with the new input; one asked for later runs alone after
--     the pass, on its rows (Queue)
--   * something of it changed (the sources dropped, a new snapshot, ...): the rows would be thrown away, so the pass
--     gives up its work at the next slice and starts again at the first step (StartAgain). The table keeps the numbers
--     before meanwhile, a plan asked for and what runs after the pass are kept, and the scan's line of the history is
--     stored once: anew with the same snapshot, before the pass gives up with a newer one
--   * at most RESTARTS times: the pass then runs to its end, and everything is computed after it (a change every few
--     seconds never keeps the table from its numbers)
--   * the pass has read nothing yet (it waits for Questie's data, or starts again in the next frame): it reads it all
-- Several requests become one: the pass's own plan, its new start or the one that follows

local RESTARTS = 3

-- A request waits for the pass's end; several become one, which computes everything when one of them needs it
local function Queue(onDone, why, everything)
    queued = queued or { why = "", everything = false, dones = {} }
    queued.everything = queued.everything or everything
    if onDone then queued.dones[#queued.dones + 1] = onDone end
    if why and not ("+" .. queued.why .. "+"):find("+" .. why .. "+", 1, true) then
        queued.why = queued.why == "" and why or queued.why .. "+" .. why
    end
end

-- What runs after a pass, each of it
local function RunDones(dones)
    for _, fn in ipairs(dones) do
        local ok, err = pcall(fn)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- The pass that waited starts
local function RunQueued()
    local q = queued
    if not q then return end
    queued = nil
    ComputeTrade(q.dones[1] and function() RunDones(q.dones) end or nil, q.why, not q.everything, true)
end

-- The pass that runs gives up its work and starts again in the next frame
StartAgain = function()
    pass.run, pass.rowsOf, pass.due = nil, nil, false
    pass.step, pass.part, pass.again, pass.stale = 0, 0, true, false
    if pass.planning then -- the plan it was making is asked for still
        planRequested, planAuto = planRequested or pass.asked, planAuto or pass.auto
        pass.planning = false
    end
    reader = nil
    C_Timer.After(0, FM.TimingFrame(pass.timing, pass.start))
end

local function Join(onDone, why, planOnly)
    pass.quiet = false -- somebody waits for it now
    local reads = not pass.rowsOf or pass.due -- it reads everything still
    -- (items: what the client did not know of one when the pass asked arrives while it runs, in most first passes of a
    -- session. Its rows have what they have with or without this request; the next pass reads it)
    -- (the time counts as of its start: its rows are those of that moment)
    local changed = not reads and not Unchanged(pass.rowsOf, pass.plan, YoursCount(why), "items")
    if changed and pass.restarts >= RESTARTS then return Queue(onDone, why, true) end
    if not reads and not changed and pass.planning and (planRequested or planAuto) then return Queue(onDone, why, false) end
    if onDone then pass.dones[#pass.dones + 1] = onDone end
    FM.TimingNote(pass.timing, changed and "again" or "took", why)
    if reads then
        pass.everything = pass.everything or not planOnly
    elseif changed then
        pass.everything, pass.restarts = true, pass.restarts + 1
        if pass.rowsOf.last ~= FM.R().last and pass.first + pass.step - 1 <= RECORD_STEP then
            pass.due = true
        else
            StartAgain()
        end
    elseif pass.first + pass.step - 1 >= PLAN_STEP then
        pass.stale = true
    end
end

-- Whether a setting the tabs' rows are made with (FM.ROW_SETTINGS) changed since they were made: it waits for the next
-- pass (FM.TabWaits)
function FM.RowSettingsChanged()
    local was = type(FM.trade) == "table" and FM.trade.rowsOf
    if type(was) ~= "table" then return false end
    local settings = FM.GetSettings()
    for _, key in ipairs(FM.ROW_SETTINGS) do
        if was[key] ~= settings[key] then return true end
    end
    return false
end

-- Whether there is a snapshot to compute from; without one the tables say so (NoNumbers)
local function HasSnapshot()
    local last = FM.R().last
    return (last and last.t and type(last.fp) == "table") and true or false
end

local function NoNumbers()
    planRequested, planAuto = false, nil -- the first scan's numbers come without a plan nobody waits for any more
    FM.trade = { empty = true }
    if FM.RefreshTable then FM.RefreshTable() end
end

-- The pass, started by FM.RequestPass alone. why: what asked for it (FM.TIMING_WHY). planOnly: a new plan is all that is
-- asked for, the rows may stay (FRV-565). waited: it was asked for while another one ran, whose end it waited for (Join).
-- onDone runs once, after the pass that serves the request. Whether it makes a plan: planRequested, planAuto
ComputeTrade = function(onDone, why, planOnly, waited)
    if running then return Join(onDone, why, planOnly) end
    local dones = FM.StopLight() -- (a light pass gives way, FRV-768; what waits for it waits for this one)
    dones[#dones + 1] = onDone
    if not HasSnapshot() then
        NoNumbers()
        return RunDones(dones)
    end
    running = true
    PassStart() -- the loader over the tables follows it (FRV-406)
    pass.dones, pass.quiet, pass.cause = dones, why == "login" or why == "late", why
    local timing = FM.TimingStart("pass", why, (FM.TableShown and FM.TableShown() and "w" or "") .. (pass.again and "b" or "")
        .. (waited and "q" or "") .. (FM.AutoRefresh() and "a" or ""))
    pass.timing = timing
    FM.TimingStep(timing, #FM.TIMING_STEPS)
    FM.TimingIn(timing)
    pass.start = function() FM.StartTrade(planOnly) end
    -- the session's first pass waits for Questie's data, which its sources are made of (FRV-568): read while the pass ran,
    -- it made the pass start again, or until 1.169 run a second time. After login both are held like the pass's own work
    local function Alive() return GoesOn(pass.run) end
    if FM.QuestieWhenRead and FM.QuestieWhenRead(FM.TimingFrame(timing, pass.start), Alive) then
        if FM.RefreshTable then FM.RefreshTable() end -- the loader
    else
        pass.start()
    end
    FM.TimingOut(timing)
end

-- The work of the pass that runs, from its first step: ComputeTrade starts it, and starts it again when what its rows
-- are made of changed while it ran (StartAgain)
function FM.StartTrade(planOnly)
    local r = FM.R()
    -- the data was deleted while it waited or ran (/ffm wipe confirm): it ends without numbers, and leaves no record
    if not HasSnapshot() then
        running, reader = false, nil
        PassEnd()
        local dones = pass.dones
        NoNumbers()
        RunDones(dones)
        return RunQueued()
    end
    local held, now, timing = FM.trade, FM.Now(), pass.timing
    local auto = not planRequested and planAuto or nil
    local kept = planOnly and not pass.everything and (planRequested or HOLDINGS[auto]) and FM.ComputePicks
        and FM.RowsStand(held, now, auto) or false
    pass.run, pass.alone = {}, kept
    local mine = pass.run
    FM.TimingStep(timing, #FM.TIMING_STEPS) -- the table drawn with the numbers before
    local hasPlan = held and held.picks and true or false
    local plan -- whether it makes a new plan, decided by the plan step
    -- the moment of a plan it makes, also of one asked for while it runs: what it counts is read from now on
    pass.plan = now
    local nowMinutes = Minutes(now)
    local latestMinutes = Minutes(r.last.t)
    local view = FpView(r.last)
    -- keep showing the old numbers while the new ones are computed
    local shown = {}
    if FM.trade and not FM.trade.empty then
        for k, v in pairs(FM.trade) do shown[k] = v end
    end
    shown.busy = true
    FM.trade = shown
    if FM.RefreshTable then FM.RefreshTable() end
    -- listingsVersion: your posts and auction lists the picks were planned with, stockVersion: your bags and bank
    -- (FRV-98, trade/Sources.lua; FM.EnsureTrade), recipesVersion: the recipes you know (FRV-208, trade/Sources.lua);
    -- nowMinutes: the pass's time, for the buyers a row tooltip counts as Picks does (FM.TipDemand, FRV-68)
    -- moved: the changes of the data it reads (FM.DataMoved, FRV-673)
    local out = { t = r.last.t, listingsVersion = FM.listingsVersion or 0, stockVersion = FM.stockVersion or 0,
        recipesVersion = FM.recipesVersion or 0, nowMinutes = nowMinutes }
    out.moved, out.movedReal = FM.DataSeen(planRequested or planAuto ~= nil)
    local sources
    if kept then
        for _, field in ipairs(ROW_FIELDS) do out[field] = held[field] end
        sources = out.rowsOf.sources
    else
        out.rowsAt, out.rowsOf = now, FM.RowsSignature(now) -- (its sources once they are built)
        if FM.AskHeld then FM.AskHeld(out.rowsOf.held) end
    end
    pass.rowsOf = out.rowsOf
    reader = { now = now, nowMinutes = nowMinutes, view = view, items = {},
        hours = tonumber(FM.GetSettings().tableMatRefHours) or 0 }
    local function Sold(key, window)
        local e = Reading(key)
        if window == WINDOW_12H then return e.sold12, e.soldWide end
        return e.demand.sold
    end

    -- The rows of your set picks the vendor resells and the Flip tab left out (FRV-188, review round 2 of PR 90): a vendor
    -- resell under the tab's 10c profit or without buyers or a usual price, a flip the market's gates leave out
    -- (FM.FlipRule with lim.any, FRV-135: a usual price under 20c, few buyers, stock, the batch, a Dip's fresh /
    -- flood / swing), keeps your number (its status says how it does); trade/picks/Progress.lua's SetCandidate reads them
    -- (setFrom), no tab shows them.
    -- A flip with no flip left on the AH at all gets none: it ends (nothing could be bought)
    local function SetRows()
        local have, rows = {}, {}
        for _, row in ipairs(out.vendor) do have["vendor:" .. row.key] = true end
        for _, row in ipairs(out.flips) do have["flip:" .. row.key] = true end
        for _, e in ipairs(FM.SetPickList and FM.SetPickList() or {}) do
            local p = (e.from == "vendor" or e.from == "flip") and not have[e.from .. ":" .. e.key] and view.Get(e.key) or nil
            local row
            if p and p.ladder[1] and e.from == "vendor" then
                local v = sources.vendors[e.key]
                local offer = v and v.best
                if offer and not FM.SoldOut(offer) then -- (sold out at your visit: nothing to buy, FRV-714)
                    local floor = FM.MinListPrice(e.key, p)
                    row = { key = e.key, offer = offer, offers = v.offers, floor = floor, vendorUnit = offer.unit, qty = p.qty,
                        own = p.own, sell = math_max(floor, p.ladder[1][1] - 1), sellSrc = "ah", atFloor = p.ladder[1][1] - 1 < floor,
                        minSell = offer.unit / (1 - AH_CUT) }
                    row.usual, row.usualDays = UsualNow(e.key, now)
                    if row.usual and row.usual < row.sell then
                        -- the AH's price it is capped from, for the Sell line (FRV-343)
                        row.ahSell, row.sell, row.sellSrc = row.sell, math_max(floor, math_floor(row.usual)), "usual"
                    end
                    row.profit = row.sell * (1 - AH_CUT) - offer.unit
                    row.p1g = row.profit / offer.unit * 10000
                end
            elseif p and p.ladder[1] then
                row = FlipRow(e.key, p, now, view.t, true)
            end
            if row then
                row.setFrom = e.from
                row.sold12, row.soldWide = Sold(e.key, WINDOW_12H)
                row.sold3d = Sold(e.key, HISTORY_MIN)
                rows[#rows + 1] = row
            end
        end
        out.setRows = rows
    end

    -- Min item sell includes one lost deposit for a stack, of the length the listing runs (AddDeposit); measured or
    -- estimated by trade/Cost.lua
    local function Deposits()
        local seen = {}
        for _, list in ipairs({ out.crafts, out.vendor, out.flips, out.learn or {}, out.setRows }) do
            FM.EachCrafterRow(list, function(row)
                if not seen[row] then
                    seen[row] = true
                    local ok = pcall(AddDeposit, row)
                    if not ok then row.depUnit = nil end
                end
            end)
        end
    end

    local steps = {
        function(done)
            sources = FM.BuildSources()
            out.rowsOf.sources = sources
            passCrafts = sources.byChar and (sources.byChar[sources.me] or {}) or sources.byKey
            passByChar = sources.byChar or {}
            -- the materials' reference prices (FRV-196), cached for the rows, Picks and the item tooltips
            Sliced(ListedMaterials(sources, view), 40, Safe(function(key)
                FM.MaterialRef(key, view.t)
            end), done)
        end,
        function(done)
            local rows = {}
            for _, craft in ipairs(sources.crafts) do
                rows[#rows + 1] = CraftRow(craft, view)
            end
            out.crafts = rows
            done()
        end,
        function(done)
            -- a price now over the item's last days counts as far as it finds buyers
            judgeNow = now
            if FM.ResetWeeks then FM.ResetWeeks(now) end
            Sliced(out.crafts, 30, Safe(function(row) JudgeSell(row) end), function()
                AddHistory(latestMinutes, "", LadderRows(out.crafts, view))
                done()
            end)
        end,
        function(done)
            Backfill(sources, latestMinutes, nowMinutes, done)
        end,
        function(done)
            PruneHistory(Track().h, nowMinutes)
            local avg, scans, estimated, since = Averages(nowMinutes)
            out.pastScans, out.pastEstimated, out.pastSince = scans, estimated, since and (FM.EPOCH + since * 60)
            local past = {}
            for _, craft in ipairs(sources.crafts) do
                local a = avg[craft.key]
                local row = { key = craft.key, craft = craft, learned = craft.learned, avg = a, qty = a and a.qty or 0 }
                if a then
                    -- profit of the average prices (an average of ratios would let one cheap scan dominate), at what
                    -- one craft makes on average (FRV-412)
                    local makes = FM.CraftYield(craft)
                    row.sell, row.maxMat = a.sell, a.maxMat
                    if a.cost then
                        row.minSell = a.cost / (makes * (1 - AH_CUT))
                        row.breakEven = row.minSell
                        -- as a pair with max mat buy (see DeriveCraft)
                        if a.maxMat and a.sell then row.minSell = math_max(row.minSell, a.sell / MARGIN) end
                    end
                    if a.cost and a.sell and a.cost > 0 then
                        row.profit = a.sell * makes * (1 - AH_CUT) - a.cost
                        row.p1g = row.profit / a.cost * 10000
                    end
                    a.p1g, a.minSell = row.p1g, row.minSell
                end
                past[#past + 1] = row
            end
            out.past = past
            for _, row in ipairs(out.crafts) do
                local a = avg[row.key]
                if a then
                    row.sellMin, row.sellMax, row.avgN = a.sellMin, a.sellMax, a.n
                    row.rawMin, row.rawMax, row.avgQty = a.rawMin, a.rawMax, a.qty
                end
            end
            done()
        end,
        function(done)
            -- sales of products and materials (sliced: each one parses the item's records)
            local keys, seen = {}, {}
            for _, row in ipairs(out.crafts) do
                if not seen[row.key] then
                    seen[row.key] = true
                    keys[#keys + 1] = row.key
                end
            end
            Sliced(keys, 40, Safe(function(key) Reading(key) end), done)
        end,
        function(done)
            for _, row in ipairs(out.crafts) do
                row.sold12, row.soldWide = Sold(row.key, WINDOW_12H)
                row.sold3d = Sold(row.key, HISTORY_MIN)
            end
            for _, row in ipairs(out.past) do
                row.sold12 = Sold(row.key, HISTORY_MIN)
            end
            done()
        end,
        function(done)
            -- Learn tab: every recipe still to learn, now or at a higher skill (sliced: usual prices parse records)
            local rows = {}
            for _, row in ipairs(out.crafts) do
                if row.learned == false then rows[#rows + 1] = row end
            end
            for _, craft in ipairs(sources.later or {}) do
                local row = CraftRow(craft, view)
                JudgeSell(row)
                rows[#rows + 1] = row
            end
            -- your own pace on the gear any of your characters crafts (FRV-752)
            local crafted = {}
            for _, craft in ipairs(sources.crafts) do
                if craft.learned then crafted[craft.key] = true end
            end
            for key, crafts in pairs(sources.variants or {}) do
                for _, craft in ipairs(crafts) do
                    if craft.learned then crafted[key] = true end
                end
            end
            out.ownPace, out.ownPaceOf = FM.OwnPaceNow(crafted, nowMinutes)
            Sliced(rows, 20, Safe(function(row)
                LearnInfo(row)
                row.ownPace = out.ownPace
                -- a recipe behind a reputation counts the route that buys it; the days of every payback (FRV-510)
                FM.LearnRoute(row, view, nowMinutes)
                if not row.sold12 then row.sold12, row.soldWide = Sold(row.key, WINDOW_12H) end
            end), function()
                out.learn = rows
                done()
            end)
        end,
        function(done)
            -- every other character's own row of these products (FRV-622): priced from its own recipes, with the item's
            -- market numbers of the row above; row.variants = the product's rows in the characters' order, one list
            -- shared by all of them (trade/Crafters.lua chooses among them)
            local baseOf, jobs, bases = {}, {}, {}
            for _, list in ipairs({ out.crafts, out.learn }) do
                for _, row in ipairs(list) do baseOf[row.key] = baseOf[row.key] or row end
            end
            for key, crafts in pairs(sources.variants or {}) do
                local base = baseOf[key]
                if base then
                    local slots = {}
                    bases[#bases + 1] = { row = base, slots = slots, n = #crafts }
                    for i, craft in ipairs(crafts) do
                        if craft == base.craft then
                            slots[i] = base
                        else
                            jobs[#jobs + 1] = { base = base, craft = craft, slots = slots, i = i }
                        end
                    end
                end
            end
            Sliced(jobs, 20, Safe(function(job)
                local row, base = CraftRow(job.craft, view), job.base
                JudgeSell(row)
                for _, field in ipairs({ "sellMin", "sellMax", "avgN", "rawMin", "rawMax", "avgQty", "sold12", "soldWide", "sold3d" }) do
                    row[field] = base[field]
                end
                if row.learned == false then
                    LearnInfo(row)
                    row.ownPace = out.ownPace
                    FM.LearnRoute(row, view, nowMinutes)
                end
                job.slots[job.i] = row
            end), function()
                for _, b in ipairs(bases) do
                    local all = {}
                    for i = 1, b.n do
                        if b.slots[i] then all[#all + 1] = b.slots[i] end
                    end
                    for _, row in ipairs(all) do row.variants = all end
                end
                done()
            end)
        end,
        function(done)
            -- vendor resell: cheaper at a vendor than on the AH, with buyers in the last days
            local candidates = {}
            for key, v in pairs(sources.vendors) do
                local offer = v.best
                local p = view.Get(key)
                if offer and not FM.SoldOut(offer) and p and p.ladder[1] then
                    local floor = FM.MinListPrice(key, p)
                    local sell = math_max(floor, p.ladder[1][1] - 1)
                    local profit = sell * (1 - AH_CUT) - offer.unit
                    if profit >= VENDOR_MIN_PROFIT then
                        candidates[#candidates + 1] = { key = key, offer = offer, offers = v.offers, sell = sell, sellSrc = "ah",
                            floor = floor, atFloor = p.ladder[1][1] - 1 < floor,
                            profit = profit, p1g = profit / offer.unit * 10000, minSell = offer.unit / (1 - AH_CUT),
                            vendorUnit = offer.unit, qty = p.qty, own = p.own }
                    end
                end
            end
            local rows = {}
            Sliced(candidates, 40, Safe(function(row)
                row.sold3d = Sold(row.key, HISTORY_MIN)
                if not row.sold3d or row.sold3d < 0.5 then return end
                -- one odd listing far above the usual price is no market: list at most at the usual price,
                -- and only items with a price history of 3+ days
                local usual, usualDays = UsualNow(row.key, now)
                if not usual then return end
                row.usual, row.usualDays = usual, usualDays
                if usual < row.sell then
                    -- the AH's price it is capped from, for the Sell line (FRV-343; not row.capped, which Picks reads)
                    row.ahSell = row.sell
                    row.sell = math_max(row.floor, math_floor(usual))
                    row.sellSrc = "usual"
                    row.profit = row.sell * (1 - AH_CUT) - row.vendorUnit
                    row.p1g = row.profit / row.vendorUnit * 10000
                end
                if row.profit >= VENDOR_MIN_PROFIT then
                    row.sold12, row.soldWide = Sold(row.key, WINDOW_12H)
                    rows[#rows + 1] = row
                end
            end), function()
                out.vendor = rows
                -- their vendor flips (FRV-327): the units by a vendor pick's demand rules (FM.VendorFlipSizer), kept on
                -- the row (flipMax, flipDep, flipCommodity; flipWhy without), FM.VendorFlipRow makes the Flip tab's row
                if not (FM.VendorFlipSizer and rows[1]) then return done() end
                local ok, size = pcall(FM.VendorFlipSizer, { view = view, now = now, nowMinutes = nowMinutes })
                if not ok then
                    if geterrorhandler then geterrorhandler()(size) end
                    return done()
                end
                Sliced(rows, 40, Safe(function(row)
                    local f, why = size(row)
                    if f then
                        row.flipMax, row.flipDep, row.flipCommodity = f.max, f.dep, f.commodity
                    else
                        row.flipWhy = why
                    end
                end), done)
            end)
        end,
        function(done)
            -- AH flips over every item of the scan (sliced: each one parses the item's records, FM.FlipSignals)
            local keys = {}
            for key in pairs(r.last.fp) do keys[#keys + 1] = key end
            local flips = {}
            -- the items whose flip the vendors took (FRV-233), [key] = why: trade/picks/'s "Not in the picks" reason;
            -- those whose flip an AH search since the snapshot shows gone (FRV-390, FlipRowNow), the same
            local vendorWhy, goneWhy = {}, {}
            -- items a later step asks for without a row here: your set picks, the picks shown now, the Dips you hold
            local later = {}
            for _, e in ipairs(FM.SetPickList and FM.SetPickList() or {}) do later[e.key] = true end
            for _, e in ipairs(held and held.picks or {}) do later[e.key or 0] = true end
            for _, e in pairs(type(r.dipWaits) == "table" and r.dipWaits or {}) do
                if type(e) == "table" and e.k then later[e.k] = true end
            end
            Sliced(keys, FLIP_SLICE, Safe(function(key)
                local p = view.Get(key)
                if not FlipItem(key, p) then return end
                -- judged on the newest AH search since the snapshot, as Picks judges it (FRV-390)
                local row, why, gone = FlipRowNow(key, p, now, view.t)
                if row then
                    row.sold12, row.soldWide = Sold(key, WINDOW_12H)
                    flips[#flips + 1] = row
                elseif later[key] then
                    Reading(key)
                end
                if why then vendorWhy[key] = why end
                if gone then goneWhy[key] = gone end
            end), function()
                out.flips = flips
                out.flipVendorWhy = vendorWhy
                out.flipGoneWhy = goneWhy
                done()
            end)
        end,
        function(done)
            SetRows()
            done()
        end,
        function(done)
            Deposits()
            done()
        end,
        function(done, fail)
            -- A new plan only when one is asked for, also while this pass ran (FRV-568): by you (asked: Refresh, a changed
            -- input) or by a ticked trigger (auto), FRV-721. Every other pass keeps the plan shown (held), or shows the
            -- one saved at logout (FM.RestorePlan, FRV-633), which the trigger's plan starts from as well, so the progress
            -- of its picks stays. The login's trigger leaves a plan alone that nothing changed for
            local asked, auto = planRequested, planAuto
            planRequested, planAuto = false, nil
            pass.planning, pass.asked, pass.auto = true, asked, auto
            if not FM.ComputePicks then return done() end
            if not hasPlan and not asked and FM.RestorePlan then
                local ok, restored = pcall(FM.RestorePlan, out)
                if ok and restored then
                    held, hasPlan = {}, true
                    for _, field in ipairs(PICK_FIELDS) do held[field] = out[field] end
                elseif not ok and geterrorhandler then
                    geterrorhandler()(restored)
                end
                for _, field in ipairs(PICK_FIELDS) do out[field] = nil end
            end
            plan = asked or auto ~= nil and not (auto == "login" and hasPlan and FM.SavedPlanStands(out))
            if not plan then
                if hasPlan then
                    for _, field in ipairs(PICK_FIELDS) do out[field] = held[field] end
                    if held.rowless then FM.LinkPlanRows(out) end -- shown before its rows were there (FM.ShowSavedPlan)
                end
                return done()
            end
            FM.DataPlanned(out.moved)
            if pass.stale then -- asked for since its set picks' rows were made
                SetRows()
                Deposits()
            end
            -- an automatic plan (Auto-refresh on) carries the craft picks' targets and progress over (FRV-104); one you
            -- asked for starts them anew
            local carry = hasPlan and not asked and FM.PickCarry and FM.PickCarry(held.picks) or nil
            -- (the completed picks leave first, with the number you set on them, FRV-626)
            local settings = FM.PlanSettings and FM.PlanSettings() or nil -- what it is made with (FM.PlanWaits)
            local inputs = FM.PlanInputs and FM.PlanInputs() or nil
            local frozen, completed
            frozen, completed, out.pickSpent = FM.KeptFrozenPicks()
            for _, key in ipairs(completed or {}) do pass.completed[#pass.completed + 1] = key end
            local units = FM.UnitsHeld and FM.UnitsHeld() or nil -- yours as it begins (a light pass: what came since)
            FM.ComputePicks(out, { view = view, sources = sources, now = now, nowMinutes = nowMinutes, carry = carry,
                set = FM.KeptSetPicks(), frozen = frozen, soldBack = held and held.pickSoldBack, onStep = PassPart, timing = timing,
                alive = function() return GoesOn(mine) end }, function(err)
                if err then return fail(err) end
                -- when, and with which snapshot, listings and stock, this plan was made (the summary line, Refresh's
                -- tooltip); the snapshot of the pass's start, not one a deep scan saved while it ran
                -- pickAt also tells plans apart (the sniper's trace, FRV-143, review round 6): always later than the plan
                -- before, also for two plans of the same second
                local at = math_max(now, ((held and held.pickAt) or 0) + 1)
                out.pickAt, out.pickT, out.pickListings, out.pickStock = at, out.t, out.listingsVersion, out.stockVersion
                out.pickRecipes, out.pickMoved = out.recipesVersion, out.movedReal
                out.pickSettings, out.pickInputs, out.pickWait = settings, inputs, nil
                FM.DropFailedSetPicks(out)
                FM.PlanMade(out, units) -- (it is of these rows, FM.LightStands)
                done()
            end)
        end
    }
    if kept then -- only the plan's steps
        for i = PLAN_STEP, #steps do steps[i - PLAN_STEP + 1] = steps[i] end
        for i = #steps, #steps - PLAN_STEP + 2, -1 do steps[i] = nil end
    end
    Chain(steps, function(err)
        FM.TimingStep(timing, #FM.TIMING_STEPS)
        running, reader = false, nil
        if FM.AskHeld then FM.AskHeld(nil) end
        PassEnd()
        local dones, completed = pass.dones, pass.completed -- (a pass the table starts below has its own)
        if err then planRequested, planAuto = false, nil end -- no plan came of it, as for one that failed itself
        out.busy = false
        out.err = err
        out.at = FM.Now()
        FM.trade = out
        FollowLater(out) -- the AH searches that came while it ran (FRV-390)
        if out.picks and not err and FM.DropSavedPlan then FM.DropSavedPlan() end -- the session has its plan (FRV-633)
        -- a new plan: the sniped items traced for its picks follow it (FRV-143, scan/Sniper.lua)
        if plan and not err and out.pickAt and FM.SnipeFollowPlan then
            -- (a completed pick that left buys nothing more, unless the plan chose its item again)
            local list = {}
            for _, key in ipairs(completed) do
                if not (out.pickRank and out.pickRank[key]) then list[#list + 1] = { key = key, buys = {} } end
            end
            for _, p in ipairs(list[1] and out.picks or {}) do list[#list + 1] = p end
            local ok, e = pcall(FM.SnipeFollowPlan, list[1] and list or out.picks, out.pickAt)
            if not ok and geterrorhandler then geterrorhandler()(e) end
        end
        if FM.RefreshTable then FM.RefreshTable() end
        RunDones(dones)
        FM.TimingDone(timing, (kept and "k" or "") .. (plan and "p" or "") .. (err and "e" or ""))
        RunQueued()
        if FM.PicksSettle then FM.PicksSettle(true) end -- what came for the plan while it ran (FRV-625, FRV-626)
        FM.DataAfterPass()
    end, kept and PLAN_STEP or 1)
end

-- After every saved deep scan and feed import: the price watches first (FRV-145, trade/Watch.lua: one chat line for
-- all it trips), then, with its trigger ticked (FRV-721), the numbers and the plan, then the Items tab's prices in the
-- background (trade/Database.lua, FRV-485: its pass waits while this one runs). Else the numbers shown stay until
-- Refresh, which glows; an open marketplace without any yet computes its first rows. why: "scan" or "feed"
-- (FM.TIMING_WHY)
function FM.OnDeepScanSaved(why)
    why = why or "scan"
    if FM.WatchCheckSnapshot then
        local ok, err = pcall(FM.WatchCheckSnapshot)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
    if not FM.AutoTrigger(why) then
        if FM.TableAnyShown() then
            FM.EnsureTrade()
            if FM.RefreshTable then FM.RefreshTable() end
        end
        return
    end
    FM.RequestPass(why)
    if FM.DatabaseStartPass then
        local ok, err = pcall(FM.DatabaseStartPass, why)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- The table wants numbers (it opens, its tick, the changes settled): the rows when there are none yet in this session (or
-- the data was deleted), under the plan saved at logout, which shows at once; a new plan only for a ticked trigger that
-- is due (FM.PassDue), the login's too while its own pass is still to come. settled (the tick): a change only once its
-- burst is over. Returns whether a pass started
function FM.EnsureTrade(settled)
    if running then return false end
    local trade, last = FM.trade, FM.R().last
    local t = last and last.t
    if type(trade) ~= "table" or trade.rowless or (t ~= nil) == (trade.empty == true) then
        if FM.ShowSavedPlan and HasSnapshot() then FM.ShowSavedPlan() end
        return FM.RequestPass(FM.PassDue() or FM.FirstPassWaits() and FM.AutoTrigger("login") and "login" or "open")
    end
    local cause = not trade.empty and FM.PassDue(settled)
    return cause and FM.RequestPass(cause) or false
end

FM.TradeBusy = function() return running end

-- Why an edit of the plan is refused while a pass runs
function FM.BusyText()
    return FM.PlanPending() and "the table is computing, try again in a moment"
        or "the prices of this session are still being read, try again in a few seconds"
end

---------------------------------------------------------------- the first pass of a session (FRV-569)
-- The first numbers of a session take the first opening of the marketplace several seconds, the same at every /reload.
-- With Auto-refresh on and its trigger "Game reload or login" ticked (FRV-721; not by default) they are worked out in the
-- background, FM.BACKGROUND_DELAY seconds after login, so it opens with rows: at the small budget of a frame
-- (FM.FRAME_BUDGET.quiet) and out of the way of combat, a deep scan and a feed import (GoesOn), before the Items tab's own
-- pass (trade/Database.lua, FM.FirstPassWaits). It is a pass like any other:
--   * a feed import or a deep scan whose pass came first made the rows: none follows
--   * the marketplace opened meanwhile shows this pass and gets its rows, no second one starts (FM.EnsureTrade)
--   * the plan saved at logout stays while nothing it reads changed (FRV-633), else a new one starts from it
-- Item data the client loads late (the pass asks for it) is read again with its trigger ticked, while the marketplace is
-- closed at most LATE times, so its opening does not compute everything again; what changed besides waits as ever
do
    local LATE = 3
    local waits = false -- it is still to come
    local late = 0      -- how often late data was read while the marketplace was closed

    local function Start()
        local trade = FM.trade
        waits = not running and FM.AutoTrigger("login") and not (FM.MarketEnabled and not FM.MarketEnabled())
            and HasSnapshot() and (type(trade) ~= "table" or trade.t ~= FM.R().last.t)
        if not waits then return end
        if FM.BackgroundHeld and FM.BackgroundHeld() then return C_Timer.After(HOLD_SECONDS, Start) end
        waits = false
        FM.RequestPass("login")
    end

    FM.On("PLAYER_LOGIN", function()
        waits = true
        C_Timer.After(FM.BACKGROUND_DELAY or 5, Start)
    end)

    -- The client's data of items the rows asked for is there (FM.DataMoved, settled): the rows once more, the plan stays
    function FM.FollowLateData()
        if waits or running or not HasSnapshot() or not FM.AutoTrigger("late") then return end
        if not FM.TableAnyShown() then
            if late >= LATE then return end
            if FM.BackgroundHeld and FM.BackgroundHeld() then return C_Timer.After(HOLD_SECONDS, FM.FollowLateData) end
            late = late + 1
        end
        FM.RequestPass("late")
    end

    -- Whether it is still to come: work behind it in the background waits
    function FM.FirstPassWaits() return waits end
end

-- Whether the pass that runs makes a new plan: Picks shows that it computes only then (ui/table/Busy.lua), and nothing
-- waits for Refresh (trade/PickState.lua). A pass that makes the other tabs' rows leaves Picks as it is
function FM.PlanPending()
    return running and (planRequested or planAuto ~= nil or pass.planning and (pass.asked or pass.auto ~= nil)) and true or false
end

-- Whether the pass that runs still makes a plan from what you change now (trade/PickState.lua): its plan step is ahead
function FM.PlanAhead()
    return running and not pass.planning and (planRequested or planAuto ~= nil) and true or false
end

-- The moment of the plan the pass that runs makes: the start of its work (trade.pickNow once it is shown), its picks
-- count the purchases from there (FM.ShareNow, FRV-626). Also while none is asked for yet: a request before its plan step
-- gets one as of then (FRV-568). nil while none runs
function FM.PlanMoment()
    return running and pass.plan or nil
end

-- How far the pass that runs is, from 0 to 1, for the loader over the tables
-- (FRV-406, ui/table/Busy.lua): its steps done and the share of the step it is in, never lower than before within one
-- pass (FRV-479); nil while none runs. Second: whether this pass follows the one before in the same frame (queued) or
-- gave up its work and started again (FRV-568): from 0 again ("Computing again...")
function FM.TradeProgress()
    if not running then return nil end
    local share = (math_max(0, pass.step - 1) + pass.part) / math_max(1, pass.steps)
    return math_max(0, math_min(1, share)), pass.again == true
end

-- When the pass that runs started (GetTime()); nil while none runs. A pass queued behind the one before keeps its start
function FM.TradeBusySince()
    return running and pass.since or nil
end

-- What started the pass that runs, or the last one (words of FM.TIMING_WHY joined by "+"), for the loader; nil before the
-- first (FRV-950)
function FM.TradeCause()
    return pass.cause
end

-- How long the pass that runs may take before the loader shows, in seconds: a plan alone (on the rows kept, FRV-565) is
-- done within it, so the loader does not flash for it; nil: the loader's own delay
local PLAN_DELAY = 0.5
function FM.TradeBusyDelay()
    return running and pass.alone and PLAN_DELAY or nil
end

---------------------------------------------------------------- amounts you set (FRV-154, FRV-188)

-- The picks of the plan shown with what each still has to buy (FM.PickBuysLeft), and the items you removed from it with
-- nothing: what the sniper follows within the plan (FM.SnipeFollowPlan with changed = true)
local function ShownBuysLeft(trade)
    local list = {}
    for _, p in ipairs(trade.picks or {}) do
        list[#list + 1] = { key = p.key, buys = FM.PickBuysLeft and FM.PickBuysLeft(p) or {} }
    end
    for key in pairs(type(trade.pickRemoved) == "table" and trade.pickRemoved or {}) do
        list[#list + 1] = { key = key, buys = {} }
    end
    for key in pairs(FM.HiddenPicks and FM.HiddenPicks() or {}) do -- and those you hid for a time (FRV-627)
        list[#list + 1] = { key = key, buys = {} }
    end
    return list
end

-- What a pick made again after an edit starts from (FRV-188): the plan's own moment (its time, its reads of your bags,
-- bank and listings, its budget and gold, what it carried over: what you bought and crafted since stays progress), with
-- the latest scan's prices. A craft pick of the plan shown with progress since it (crafts, or purchases of its
-- materials) is carried with its target (keep: review round 1 of PR 90, a pick you started keeps what it bought and
-- crafted, its gold share no longer cuts it; dropped or cut, its purchases went to another pick of the same material)
local function ReplanContext(trade, r, view)
    local asOf = trade.pickNow
    if type(asOf) ~= "number" then -- a plan made before 1.57: the time of its picks (a frozen one's is older, FRV-404)
        for _, p in ipairs(trade.picks) do asOf = asOf or (not p.frozen and p.planAt or nil) end
        asOf = asOf or trade.pickAt
    end
    local carry = {}
    for key, c in pairs(type(trade.pickCarry) == "table" and trade.pickCarry or {}) do carry[key] = c end
    for _, p in ipairs(trade.picks) do
        if not p.amountSet and not p.extra and not p.frozen and type(p.target) == "number" and type(p.since) == "number" then
            local crafted = FM.PickProgress and FM.PickProgress(p) or 0
            local bought = false
            for _, b in ipairs(type(p.buys) == "table" and p.buys or {}) do
                if (b.ah or 0) > 0 and FM.UnitsBought and FM.UnitsBought(p, b.key) > 0 then bought = true end
            end
            if crafted > 0 or bought then
                carry[p.key] = { target = p.target, since = p.since, held = p.heldOwn or 0, keep = true, sure = p.sure, char = FM.PickMaker(p) }
            end
        end
    end
    local now = FM.Now()
    return { view = view or PlanView(r.last), sources = FM.sources or FM.BuildSources(), now = now, nowMinutes = Minutes(now),
        carry = next(carry) and carry or nil, set = FM.SetPickList and FM.SetPickList() or nil, owned = trade.pickOwned,
        frozen = FM.FrozenPickList and FM.FrozenPickList() or nil, -- your frozen picks keep their places (FRV-404)
        asOf = asOf, funds = trade.pickFunds, removed = trade.pickRemoved, listed = trade.pickListed, soldBack = trade.pickSoldBack,
        frozenTook = trade.pickFrozenTook, -- what its frozen picks took of your units and the listings (FRV-1033)
        -- an edit keeps the plan's count, like its budget and moment (FRV-268): only a new plan chooses it anew
        dynamic = trade.pickDynamic == true, slots = trade.pickSlots,
        countWhy = trade.pickDynamic == true and trade.pickCountWhy or nil,
        minSlots = trade.pickDynamic == true and trade.pickMinSlots or nil,
        -- and its Picks formula (FRV-368; a plan of before 1.103 was ordered by score per gold)
        formula = trade.pickFormula or "ppg" }
end

-- A pick out of the plan shown (FRV-188: a pick out of scope that is no pick now, one you removed): the ranks after it
-- move up
local function RemoveShown(trade, key)
    for i = #(trade.picks or {}), 1, -1 do
        if trade.picks[i].key == key then table.remove(trade.picks, i) end
    end
    FM.NumberPicks(trade) -- one in the plan (completed, FRV-626) leaves the plan's numbers too
end

-- The picks of the plan shown before those out of scope: their ranks start after it
local function PlanLast(trade)
    local n = 0
    for _, p in ipairs(trade.picks or {}) do
        if not p.extra then n = n + 1 end
    end
    return n
end

-- What came while a pass ran, put right in a plan that is held (FRV-646), no pick of it planned again: a pick you hid or
-- ignored leaves it, one whose frozen copy ended too, and one you froze or added that it does not have takes its place
local function SyncHeld(trade, r, view)
    local hidden = FM.HiddenPicks and FM.HiddenPicks() or {}
    local changed, shown = false, {}
    for i = #trade.picks, 1, -1 do
        local p = trade.picks[i]
        if hidden[p.key] or FM.IsExcluded(p.key) or p.frozen and not FM.FrozenPickEntry(p.key) then
            RemoveShown(trade, p.key)
            changed = true
        else
            shown[p.key] = p
        end
    end
    local function Wants(key) return not hidden[key] and not FM.IsExcluded(key) end
    for _, e in ipairs(FM.FrozenPickList and FM.FrozenPickList() or {}) do
        local p = shown[e.key]
        if Wants(e.key) and not (p and p.frozen and not p.extra) then
            changed = FM.PlaceFrozen(trade, ReplanContext(trade, r, view), e.key) ~= nil or changed
            shown[e.key] = true
        end
    end
    for _, e in ipairs(FM.SetPickList and FM.SetPickList() or {}) do
        if Wants(e.key) and not shown[e.key] and not (trade.pickRemoved and trade.pickRemoved[e.key]) then
            changed = FM.RemakePick(trade, ReplanContext(trade, r, view), e.key, e) ~= nil or changed
        end
    end
    if not changed then return end
    trade.pickEdit = (trade.pickEdit or 0) + 1
    if trade.pickAt and FM.SnipeFollowPlan then
        local ok, e = pcall(FM.SnipeFollowPlan, ShownBuysLeft(trade), trade.pickAt, true)
        if not ok and geterrorhandler then geterrorhandler()(e) end
    end
    if FM.RefreshTable then FM.RefreshTable() end
end

-- A pick of the plan shown made again after what you did to it (FRV-188, FRV-646): its row alone (FM.RemakePick, with
-- your number or, emptied, its own; a frozen one as its saved copy has it, FM.PlaceFrozen), as of the plan's own moment
-- (ReplanContext). The other picks stay as they are, with Auto-refresh on too (FRV-673: what you change starts no plan);
-- its time (pickAt) stays, the sniper's trace and the sticky tooltips go by it. It counts the edit (pickEdit), lets the
-- sniper follow the picks with what each still has to buy (FM.PickBuysLeft) and draws the table. A pick that is none
-- now by its own numbers leaves the list. edited: its key; nil: only what came while a pass ran is put right
-- (SyncHeld). view: the scan's (the latest, as for every pass; a test gives its own). extra: the pick is out of scope
-- (review round 1 of PR 90): the sniper follows it only. place: the number it gets ("Add item to Picks...": the first).
-- Returns true, or false and why
function FM.ReplanPicks(edited, view, extra, place)
    if running then return false, FM.BusyText() end
    local trade = FM.trade
    if not (trade and trade.picks and FM.ComputePicks) then return false, "there is no plan" end
    local r = FM.R()
    if not (r.last and r.last.t and type(r.last.fp) == "table") then return false, "there is no scan" end
    if FM.PruneSetPicks then FM.PruneSetPicks(true) end
    if not edited then
        SyncHeld(trade, r, view)
        return true
    end
    local ctx = ReplanContext(trade, r, view)
    local frozen, pick, why = FM.FrozenPickEntry and FM.FrozenPickEntry(edited), nil, nil
    if frozen then
        pick = FM.PlaceFrozen(trade, ctx, edited)
        if not pick then return false, "an error stopped it" end
    else
        local entry = FM.SetPickEntry(edited)
        ctx.place = place
        -- your number taken back on a pick with crafts of its own: they stay, of the plan's own total (FRV-652)
        if not entry then
            for _, p in ipairs(trade.picks) do
                if p.key == edited and p.amountSet and type(p.planAmount) == "number" and type(p.since) == "number"
                    and (FM.PickProgress(p) or 0) > 0 then
                    ctx.carry = ctx.carry or {}
                    ctx.carry[edited] = { target = p.planAmount, since = p.since, held = p.heldOwn or 0, keep = true, sure = p.sure, char = FM.PickMaker(p) }
                end
            end
        end
        pick, why = FM.RemakePick(trade, ctx, edited, entry)
        if not pick and entry then return false, why end
        if not pick then
            -- one of the plan never leaves silently: the summary names it and why (FRV-282)
            if not extra then
                for _, p in ipairs(trade.picks) do
                    if p.key == edited and not p.extra then
                        trade.pickLeft = trade.pickLeft or {}
                        table.insert(trade.pickLeft, { key = edited, why = why })
                    end
                end
            end
            if trade.pickWhy then trade.pickWhy[edited] = why end
            RemoveShown(trade, edited)
            if not extra and FM.PlanWait then FM.PlanWait("the gold of a pick that left is free") end
        end
    end
    -- one that joined the plan or grew past its budget: the others give up gold with the next plan
    if pick and not pick.extra and FM.PlanWait and (trade.pickNeed or 0) > (tonumber(trade.pickBudget) or math.huge) + 0.5 then
        FM.PlanWait("the picks need more than the budget")
    end
    -- one of yours that needs another crafting station than the rest: the next plan goes by yours (FRV-952)
    if pick and not pick.extra and FM.PlanWait and select(2, FM.CampTaken(trade.picks)) then
        FM.PlanWait("its picks need different crafting stations")
    end
    trade.pickEdit = (trade.pickEdit or 0) + 1
    if trade.pickAt and FM.SnipeFollowPlan then
        -- one of the plan shares its purchases with the others: the sniper follows them all
        local all = not extra or pick and not pick.extra
        local ok, e = pcall(FM.SnipeFollowPlan, all and ShownBuysLeft(trade)
            or { { key = edited, buys = pick and FM.PickBuysLeft(pick) or {} } }, trade.pickAt, all and true or edited)
        if not ok and geterrorhandler then geterrorhandler()(e) end
    end
    if FM.RefreshTable then FM.RefreshTable() end
    return true
end

---------------------------------------------------------------- the light pass (FRV-768)
-- Your mail, bags, a purchase or a craft (HOLDINGS) change what you hold, not what is worth doing. So the plan shown is held:
-- its picks, their order and numbers stay, and it is read again from what you hold now: where each pick's units come from
-- (use yours, in the mail, at another character, buy, craft the rest), its steps, Invest, Expected, price to list at, the
-- summary line, then the picks out of scope. The planner does it by its own rules (FM.PlanPass with ctx.light in
-- trade/picks/Plan.lua): each pick of the plan gets its own number as if you had set it, for this one time (nothing of it is
-- saved, no pick shows as edited), your frozen and accepted picks and your set picks are as in every plan.
-- It computes no row and is no pass for the table: no loader, nothing is refused meanwhile, the plan stays as shown until
-- it is done, the frames share the time as every sliced work (FM.FRAME_BUDGET).
--   * another such trigger, or a change of the plan shown (an amount, a pick frozen, hidden or added), while it runs: it
--     starts again
--   * a pass that starts meanwhile: it gives way, its cause is owed again until a plan reads it (FM.PassOwed)
--   * it ends in a new plan (FM.RequestPass with newPlan) by one of four rules (Breaks; /ffm perf keeps its letter, FRV-769):
--       c  a pick then has fewer units than the plan gave it, or is none any more without being completed
--       g  the plan's own picks need more than the budget
--       r  room for another pick: the budget the plan leaves unused grew by ROOM of a pick's share since the plan was made
--          (gold collected, a pick sold, materials that came for free; never by what you bought, Room)
--       n  something new: units of an item came or left since the last pass, and a row outside the plan that is of it or needs
--          it now is a pick with the gold the plan leaves, for a free place or better than the weakest pick (Changed, the
--          planner's last look in trade/picks/Plan.lua)
do
    -- (both sizes are a first guess, measured on the maintainer's data in FRV-766)
    local ROOM = 1  -- of one pick's share (the budget over the plan's number of picks, both as it was made)
    local BEATS = 1 -- times the rate of the weakest pick, by the Picks formula in use
    local STARTS = 3 -- how often a change of the plan shown starts it again; then a new plan is made, which nothing disturbs
    -- where a pick's own number can come from (pick.from); a Stock pick is held as it is
    local FROM = { craft = true, learn = true, vendor = true, flip = true }
    -- What it makes anew of trade.PICK_FIELDS; the others are the held plan's: what it was made from and with, why it has
    -- so many picks (and pickLevels: no recipe to level for is judged)
    local NEW = { "picks", "pickNow", "pickOwned", "pickListed", "pickFunds", "pickBudget", "pickGold", "pickProfit", "pickNeed",
        "pickDeposits", "pickExpected", "pickFrozenNeed", "pickLinked", "pickFrozenTook", "pickPlan", "pickRank",
        "pickExtra" }
    -- The one that runs: { cause, timing, dones, starts = how often it started since the last trigger, token = its work that
    -- counts }, nil: none
    local light

    function FM.LightBusy() return light ~= nil end

    -- A pass starts (ComputeTrade): the light pass that runs gives way. Returns what was to run after it
    function FM.StopLight()
        local run = light
        if not run then return {} end
        light = nil
        FM.PassOwed(run.cause)
        FM.TimingDone(run.timing, "lxo")
        return run.dones
    end

    -- What the plan shown rests on of all its rows were made of (FM.RowsSignature), besides the settings: the market's data,
    -- as this character. The rest would make other rows and is none of a held plan's, as a light pass computes no row: a vendor
    -- or trainer you visited, your standing and its turn-ins (Learn's), your skill, an item's late data, your auctions (the
    -- planner reads them itself), the step of the time. It stays in the signature: the next pass that makes a plan computes the
    -- rows anew for it
    local MARKET = { "realm", "last", "t", "char", "data" }

    local function SameMarket(trade)
        local was, is = trade.rowsOf, FM.RowsSignature()
        for _, names in ipairs({ MARKET, FM.ROW_SETTINGS }) do
            for _, name in ipairs(names) do
                if was[name] ~= is[name] then return false end
            end
        end
        return FM.Now() >= (trade.rowsAt or 0)
    end

    -- Whether a light pass can hold the plan shown: it was made on the rows shown, from the market's data of now, nothing
    -- waits for the next plan (FM.PlanWaits), and it has every pick you froze or set, as you did
    function FM.LightStands()
        local trade = FM.trade
        if running or type(trade) ~= "table" or trade.empty or trade.err or trade.rowless or type(trade.picks) ~= "table" then
            return false
        end
        if not trade.pickRows or trade.pickRows ~= trade.rowsOf or PlanLast(trade) < 1 then return false end
        if FM.PlanWaits(true) or not SameMarket(trade) then return false end
        local shown, hidden = {}, FM.HiddenPicks()
        for _, p in ipairs(trade.picks) do
            if p.hiddenNow or hidden[p.key] or p.frozen and not FM.FrozenPickEntry(p.key)
                or not p.frozen and p.kind ~= "stock" and not FROM[p.from] then
                return false
            end
            shown[p.key] = p
        end
        local function Out(key) return hidden[key] or FM.IsExcluded(key) or trade.pickRemoved and trade.pickRemoved[key] end
        for _, e in ipairs(FM.FrozenPickList()) do
            local p = shown[e.key]
            if not Out(e.key) and not (p and p.frozen and not p.extra) then return false end
        end
        for _, e in ipairs(FM.SetPickList()) do
            local p = shown[e.key]
            if not Out(e.key) and not (p and (p.frozen or p.amountSet)) then return false end
        end
        return true
    end

    -- The plan shown as its result depends on it, in one text: what is another one after an edit, a pick frozen, accepted,
    -- cut or hidden
    local function Stamp(trade)
        local list = { tostring(trade.picks), tostring(trade.pickEdit) }
        local function Add(...)
            for i = 1, select("#", ...) do list[#list + 1] = tostring((select(i, ...))) end
        end
        for _, p in ipairs(trade.picks) do Add(p, p.frozen, p.hiddenNow, p.gone, p.amount) end
        for _, e in ipairs(FM.FrozenPickList()) do Add(e.key, e.pos, e.pick.amount, e.pick.boughtAt, e.pick.doneAt) end
        for _, e in ipairs(FM.SetPickList()) do Add(e.key, e.pos, e.n, e.at) end
        return table_concat(list, " ")
    end

    -- What a plan leaves unused, for a later light pass (FM.PlanMade): its moment, your gold, what its picks need, the rest of
    -- its budget and one pick's share of it
    local function Unused(out)
        local budget = out.pickBudget or 0
        return { now = out.pickNow, gold = out.pickGold, need = out.pickNeed, left = math.max(0, budget - (out.pickNeed or 0)),
            share = budget / math.max(1, out.pickSlots or 1) }
    end

    -- A new plan is there (ComputeTrade), units: yours when it began. Both are no fields of the plan (PICK_FIELDS): like
    -- pickRows they are for the light passes on it, and one shown with other rows or after a login gets none
    function FM.PlanMade(out, units)
        out.pickRows, out.pickUnused, out.pickUnits = out.rowsOf, Unused(out), units
    end

    -- Whether the budget the plan leaves unused grew by ROOM since it was made. What you bought since is counted as still in
    -- your gold and still needed: a purchase for a pick takes all of its price off what the plan needs, but only the Invest
    -- part of it off the budget. AH purchases are in the log; at a vendor it is what your gold and the need both fell by
    local function Room(trade, out)
        local was = trade.pickUnused
        if not was then return false end
        local bought = FM.SpentSince(was.now) - FM.SpentSince(out.pickNow) -- (out.pickGold counts those since its own start)
        bought = math.max(0, bought, math.min(was.need - out.pickNeed, was.gold - out.pickGold))
        local left = FM.PicksBudget(out.pickGold + bought).budget - (out.pickNeed + bought)
        return left - was.left >= math.max(1, ROOM * was.share)
    end

    -- The items of the rows outside the plan that are of an item whose units changed since the last pass, or need it as a
    -- material: { [key] = true }
    local function Changed(trade, units)
        local was, moved, rows = trade.pickUnits, {}, {}
        if not (was and units) then return rows end
        for _, pair in ipairs({ { units, was }, { was, units } }) do
            for id, n in pairs(pair[1]) do
                if n ~= (pair[2][id] or 0) then moved[tostring(id)] = true end
            end
        end
        if not next(moved) then return rows end
        for _, list in ipairs({ trade.crafts or {}, trade.vendor or {}, trade.flips or {} }) do
            for _, row in ipairs(list) do
                local mine = moved[row.key]
                for _, g in ipairs(not mine and row.craft and row.craft.reagents or {}) do mine = mine or moved[g.key] end
                if mine then rows[row.key] = true end
            end
        end
        for _, p in ipairs(trade.picks) do
            if not p.extra then rows[p.key] = nil end
        end
        return rows
    end

    -- What the planner reads the plan again from (FM.PlanPass): its count, formula and share as the plan had them, your
    -- gold, bags, listings and prices of now; units: yours now
    local function Context(trade, now, units)
        local r, last, place = FM.R(), PlanLast(trade), {}
        local set, only, stock, after, own = {}, {}, {}, {}, {}
        for i, p in ipairs(trade.picks) do place[p.key] = i end
        for _, e in ipairs(FM.SetPickList()) do
            local i = place[e.key]
            local p = i and trade.picks[i]
            if p then
                e.was, e.extra, e.pos = p, p.extra, p.extra and i - last or i
                set[#set + 1] = e
                own[e.key] = true
            end
        end
        local frozen = FM.FrozenPickList()
        for _, e in ipairs(frozen) do
            e.pos = place[e.key] or e.pos
            only[e.key], own[e.key] = true, true
        end
        for i, p in ipairs(trade.picks) do
            if own[p.key] then
                -- yours: as in every plan
            elseif p.extra then
                only[p.key], after[p.key] = true, p.outAfter
            elseif p.kind == "stock" then
                only[p.key] = true
                stock[#stock + 1] = { key = p.key, pos = i, was = p }
            else
                set[#set + 1] = FM.PlanPin(p, i, trade.pickNow or trade.pickAt or now)
            end
        end
        table.sort(set, function(a, b)
            if (a.extra or false) ~= (b.extra or false) then return not a.extra end
            return a.pos < b.pos
        end)
        return { view = PlanView(r.last), sources = trade.rowsOf.sources, now = now, nowMinutes = Minutes(now), carry = trade.pickCarry,
            set = set, frozen = frozen, removed = trade.pickRemoved, beforePicks = false, soldBack = trade.pickSoldBack,
            dynamic = trade.pickDynamic == true, slots = trade.pickSlots, countWhy = trade.pickCountWhy,
            minSlots = trade.pickMinSlots, formula = trade.pickFormula,
            light = { only = only, stock = stock, after = after, share = trade.pickShare, places = trade.pickPlaces,
                changed = Changed(trade, units), beats = BEATS } }
    end

    -- Why the plan cannot be held as it was read again (out; light: the planner's last look), the letter of the rule; nil: it is
    local function Breaks(trade, out, light)
        if next(out.pickSetDropped) then return "c" end
        local has, over = {}, (out.pickNeed or 0) > (tonumber(out.pickBudget) or math.huge) + 0.5
        for _, p in ipairs(out.picks) do
            if not p.extra then has[p.key] = true end
            -- (more than the budget for your own picks alone is none of the plan's: a new one gives them the same)
            if over and not (p.extra or p.frozen or p.amountSet) and (p.invest or 0) > 0 then return "g" end
        end
        for _, p in ipairs(trade.picks) do
            if not p.extra and not has[p.key] then
                local done, target = FM.PickGoal(p)
                if not (done and target >= 1 and done >= target) then return "c" end
            end
        end
        if Room(trade, out) then return "r" end
        return light.new and "n" or nil
    end

    -- The plan read again is the one shown now: the same plan (its time, pickAt, stays; the sniper's trace goes by it)
    local function Show(trade, out, only)
        for _, field in ipairs(NEW) do trade[field] = out[field] end
        local why = {}
        for key, text in pairs(trade.pickWhy or {}) do why[key] = text end
        for key in pairs(only) do why[key] = out.pickWhy[key] end
        for key in pairs(out.pickRank) do why[key] = nil end
        trade.pickWhy = why
        trade.pickUnits = out.pickUnits
        trade.pickStock, trade.pickListings, trade.pickMoved = out.stockVersion, out.listingsVersion, out.movedReal
        for _, field in ipairs({ "stockVersion", "listingsVersion", "nowMinutes", "moved", "movedReal" }) do trade[field] = out[field] end
        trade.pickEdit = (trade.pickEdit or 0) + 1
        FM.LinksStale()
        FollowLater(trade)
        if trade.pickAt and FM.SnipeFollowPlan then
            local ok, err = pcall(FM.SnipeFollowPlan, ShownBuysLeft(trade), trade.pickAt, true, true)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end
        if FM.RefreshTable then FM.RefreshTable() end
    end

    -- A new plan in its place, for the same cause; why: the letter of the rule that asks for it (Breaks), nil: it could not
    -- be read again
    local function NewPlan(run, why)
        light = nil
        FM.TimingDone(run.timing, "lx" .. (why or ""))
        local dones = run.dones
        local function After() RunDones(dones) end
        if not FM.RequestPass(run.cause, After, true) then After() end
    end

    local function Start(run)
        if run.starts >= STARTS or not FM.LightStands() then return NewPlan(run) end
        local trade, now, token = FM.trade, FM.Now(), {}
        run.starts, run.token = run.starts + 1, token
        local function Alive() return light == run and run.token == token end
        if not FM.sources and FM.BuildSources then
            -- dropped since (a skill-up, a vendor's other reaction to you): the planner asks for them. A frame of their own
            FM.TimingStep(run.timing, 1)
            local built, why = pcall(FM.BuildSources)
            if not built then
                if geterrorhandler then geterrorhandler()(why) end
                return NewPlan(run)
            end
            return FM.NextFrame(function() Start(run) end, run.timing, Alive)
        end
        FM.TimingStep(run.timing, PLAN_STEP + 2)
        local out = { t = trade.t, listingsVersion = FM.listingsVersion or 0, stockVersion = FM.stockVersion or 0, nowMinutes = Minutes(now) }
        for _, field in ipairs(ROW_FIELDS) do out[field] = trade[field] end
        out.moved, out.movedReal = FM.DataSeen(true, true)
        out.pickUnits = FM.UnitsHeld()
        local stamp, ctx = Stamp(trade), Context(trade, now, out.pickUnits)
        ctx.timing, ctx.alive = run.timing, Alive
        local ok, err = pcall(FM.ComputePicks, out, ctx, function(failed)
            if not Alive() then return end
            if failed then return NewPlan(run) end
            if FM.trade ~= trade or Stamp(trade) ~= stamp or not FM.LightStands() then
                return FM.NextFrame(function() Start(run) end, run.timing, Alive)
            end
            local why = Breaks(trade, out, ctx.light)
            if why then return NewPlan(run, why) end
            light = nil
            FM.TimingStep(run.timing, #FM.TIMING_STEPS)
            Show(trade, out, ctx.light.only)
            RunDones(run.dones)
            FM.TimingDone(run.timing, "l")
            FM.DataAfterPass()
        end)
        if not ok then
            if geterrorhandler then geterrorhandler()(err) end
            if Alive() then NewPlan(run) end
        end
    end

    -- A light pass for a trigger of what you hold, or the one that runs starts again for it (FM.RequestPass asks). Returns
    -- whether there is one: the plan shown can be held
    function FM.LightPass(cause, onDone)
        if not FM.LightStands() then return false end
        local run = light
        if run then
            FM.TimingNote(run.timing, "again", cause)
        else
            run = { dones = {}, timing = FM.TimingStart("pass", cause, (FM.TableShown and FM.TableShown() and "w" or "")
                .. (FM.AutoRefresh() and "a" or "")) }
            light = run
        end
        run.cause, run.starts, run.dones[#run.dones + 1] = cause, 0, onDone
        local opened = FM.TimingIn(run.timing)
        Start(run)
        if opened then FM.TimingOut(run.timing) end
        return true
    end
end

-- The plan's own total of an item for a number you set (FRV-652): the one kept with your number before (old, the set
-- pick's entry), else the one its pick shown keeps (your number without an entry: Keep edits off, then unfrozen) or
-- has; nil for one the plan never had a number for, and never another kind's (a craft's 15 is not its flip's)
local function PlanAmount(old, pick, from)
    local function Same(e) return e and (e.from == "learn" and "craft" or e.from) == (from == "learn" and "craft" or from) end
    if Same(old) then return tonumber(old.planAmount) end
    if not Same(pick) then return nil end
    if pick.amountSet then return tonumber(pick.planAmount) end
    return tonumber(pick.target) or tonumber(pick.amount)
end

-- An amount you set in the Picks tab's Amount column (FRV-154, FRV-188): that pick becomes a set pick (your number,
-- saved for this character, FM.SaveSetPick in trade/picks/Progress.lua) and its row is made again (FM.ReplanPicks); amount nil
-- gives the item back to the plan (its own number). Returns true, or false and why
function FM.SetPickAmount(key, amount)
    if running then return false, FM.BusyText() end
    local trade = FM.trade
    if not (trade and trade.picks and FM.SaveSetPick) then return false, "there is no plan" end
    local pick
    for _, p in ipairs(trade.picks) do
        if p.key == key then pick = p end
    end
    if not pick then return false, "it is not in the plan shown" end
    -- a frozen or accepted pick (FRV-626): its target, its progress kept (trade/PickState.lua)
    if pick.frozen then return FM.SetFrozenAmount(key, amount) end
    local old = FM.SetPickEntry(key)
    if amount == nil then
        if not (old or pick.amountSet) then return false, "it has the plan's number" end
        FM.SaveSetPick(key, nil)
        local ok, why = FM.ReplanPicks(key, nil, pick.extra)
        if not ok then FM.SaveSetPick(key, old) end
        return ok, why
    end
    if not (pick.amountEdit and pick.from) then return false, "its amount cannot be set" end
    amount = tonumber(amount)
    if not amount or amount ~= amount or amount < 1 then return false, "the amount is a whole number from 1" end
    local now = FM.Now()
    FM.SaveSetPick(key, { n = math_floor(amount), from = pick.from, extra = pick.extra and true or nil,
        -- its place in its section: in the plan, or among the picks out of scope
        pos = pick.extra and math_max(1, (pick.rank or 1) - PlanLast(trade)) or (pick.rank or 1),
        -- a number set again keeps where it counts from (your number is all of it); a new one counts a craft's crafts
        -- from its plan, a flip's purchases and a vendor resell's units from now
        since = old and old.since or type(pick.since) == "number" and pick.since or pick.planAt or trade.pickNow or now, at = old and old.at or now,
        held = old and old.held or pick.heldOwn or 0,
        held0 = old and old.held0 or (FM.Owned and tonumber((FM.Owned(key))) or 0), got = old and old.got or 0,
        gotPlan = old and old.gotPlan or nil, -- what a vendor resell had when the plan kept it (review round 3 of PR 90)
        planAmount = PlanAmount(old, pick, pick.from),
        char = FM.PickMaker(pick), -- another character's recipe: its crafts count toward your number (FRV-892)
        -- a pick of "Add item to Picks..." keeps its max prices, its Edit pick... (review round 1 of PR 155) and when it
        -- was confirmed (FRV-386: a number typed is no Confirm)
        added = old and old.added or nil, prices = old and old.prices or nil, addedAt = old and old.addedAt or nil })
    local ok, why = FM.ReplanPicks(key, nil, pick.extra)
    if not ok then
        FM.SaveSetPick(key, old) -- nothing changed
        return false, why
    end
    return true
end

-- "Add item to Picks..." and "Snipe materials..." (FRV-381, FRV-382, ui/AddPick.lua): the pick an item would be with
-- your number (n nil: the plan's own), as of now: the latest scan's prices, your bags, bank and listings now, the budget
-- of the plan shown (FM.PreviewPick in trade/picks/Remake.lua). from: "craft", "learn", "flip" or "vendor"; prices: your max
-- prices by material. view: the scan's (a test gives its own). Returns FM.PreviewPick's result, or nil and why
function FM.PickPreview(key, from, n, prices, view)
    if running then return nil, FM.BusyText() end
    local trade = FM.trade
    if not (type(trade) == "table" and not trade.empty and FM.PreviewPick) then
        return nil, "the table has no numbers yet"
    end
    local ctx, why = FM.PicksNow(trade, view)
    if not ctx then return nil, why end
    return FM.PreviewPick(trade, ctx, key, from, n, prices)
end

-- What one pick judged as of now starts from (FM.PreviewPick, FM.RemakeFrozen): the latest scan's prices, your bags,
-- bank and listings now, the budget and the way of the plan shown; nil and why without a scan
function FM.PicksNow(trade, view)
    local r = FM.R()
    if not view and not (r.last and r.last.t and type(r.last.fp) == "table") then return nil, "there is no scan" end
    local now = FM.Now()
    return { view = view or FpView(r.last), sources = FM.sources or FM.BuildSources(), now = now, nowMinutes = Minutes(now),
        funds = trade.picks and trade.pickFunds or nil, dynamic = trade.pickDynamic == true,
        slots = trade.pickDynamic == true and trade.pickSlots or nil, formula = trade.pickFormula }
end

-- "Add item to Picks..." confirmed (FRV-381): your number of an item as a set pick (FRV-188) with your max prices
-- (prices by material, nil: none) and added = true ("Edit pick..." on Picks). It takes the first place, also a pick
-- the plan already shows: the dialog priced it as the plan's first pick, so it buys what the dialog showed (the
-- cheapest listings, all your units); the plan's other picks stay until the next plan (FM.ReplanPicks). held: the units
-- of yours a craft lists with it (the dialog's). With no plan shown yet it waits for the next one, which has it (FRV-721).
-- Returns true, or false and why
function FM.AddSetPick(key, from, n, prices, held)
    if running then return false, FM.BusyText() end
    if not (FM.SaveSetPick and FM.SetPickEntry) then return false, "there is no plan" end
    if type(key) ~= "string" or not (from == "craft" or from == "learn" or from == "flip" or from == "vendor") then
        return false, "it can be no pick"
    end
    n = tonumber(n)
    if not n or n ~= n or n < 1 or n >= math.huge then return false, "the amount is a whole number from 1" end
    -- a frozen plan of the item (FRV-404) stays until you unfreeze it
    if FM.FrozenPickEntry and FM.FrozenPickEntry(key) then return false, "its plan is frozen, unfreeze it first" end
    local trade = FM.trade
    local plan = type(trade) == "table" and trade.picks and true or false
    -- no plan shown yet: the new one keeps your number only with Keep edits on
    if not plan and not FM.PicksLockManual() then return false, "\"Keep edits\" is off on the Picks tab: a new plan would drop it" end
    local old = FM.SetPickEntry(key)
    local now = FM.Now()
    local caps
    for k, v in pairs(type(prices) == "table" and prices or {}) do
        v = tonumber(v)
        if type(k) == "string" and v and v == v and v >= 1 and v < math.huge then
            caps = caps or {}
            caps[k] = math_floor(v)
        end
    end
    local shown
    for _, p in ipairs(plan and trade.picks or {}) do
        if p.key == key then shown = p end
    end
    FM.SaveSetPick(key, { n = math_floor(n), from = from, added = true, prices = caps, planAmount = PlanAmount(old, shown, from),
        -- first: the dialog priced it as the plan's first pick, so it takes its gold and materials first
        pos = 1,
        -- a pick you edit keeps where it counts from; a new one counts from now
        since = old and old.since or now, at = old and old.at or now,
        -- every Confirm is now: among the added picks at one place the newest Confirm comes first (FRV-386), also an
        -- edit of an older one, whose at stays for counting its progress
        addedAt = now,
        held = math_max(0, math_floor(tonumber(held) or (old and old.held) or 0)),
        held0 = old and old.held0 or (FM.Owned and tonumber((FM.Owned(key))) or 0), got = old and old.got or 0,
        gotPlan = old and old.gotPlan or nil, char = old and old.char or nil })
    if not plan then
        FM.PicksSyncLater(key) -- a plan saved at logout does not have it: it joins that one once it shows
        if FM.RefreshTable then FM.RefreshTable() end
        return true
    end
    -- an item you removed from this plan (Remove from Picks) comes back (review round 1 of PR 155)
    local before = trade.pickRemoved
    if type(before) == "table" and before[key] then
        local removed = {}
        for k in pairs(before) do
            if k ~= key then removed[k] = true end
        end
        trade.pickRemoved = removed
    end
    local ok, why = FM.ReplanPicks(key, nil, nil, 1)
    if not ok then
        FM.SaveSetPick(key, old) -- nothing changed
        trade.pickRemoved = before
        return false, why
    end
    return true
end

-- "Remove from Picks" (the row menu of a set pick, FRV-188): your number goes and the pick leaves the plan shown, the
-- others stay; a later new plan may choose the item again by itself (Ignore keeps it out for good).
-- Returns true, or false and why
function FM.RemoveSetPick(key)
    if running then return false, FM.BusyText() end
    local trade = FM.trade
    if not (trade and trade.picks and FM.SaveSetPick) then return false, "there is no plan" end
    if FM.FrozenPickEntry and FM.FrozenPickEntry(key) then return false, "its plan is frozen, unfreeze it first" end -- FRV-404
    local old = FM.SetPickEntry(key)
    if not old then return false, "only a pick whose amount you set can be removed" end
    FM.SaveSetPick(key, nil)
    FM.TakeOutPick(key, not old.extra, "removed from Picks by you")
    return true
end

-- A pick out of the plan shown until a new plan (Remove from Picks, Mark as completed): it leaves the list, the other
-- picks stay; frees: it took gold of the plan, which waits for the next one; why: what took it out, for its tooltip
function FM.TakeOutPick(key, frees, why)
    local trade = FM.trade
    if frees then FM.PlanWait("the gold of a pick that left is free") end
    local removed = {}
    for k in pairs(type(trade.pickRemoved) == "table" and trade.pickRemoved or {}) do removed[k] = true end
    removed[key] = true
    trade.pickRemoved = removed
    if type(trade.pickWhy) == "table" then trade.pickWhy[key] = why .. ": a new plan may choose it again" end
    FM.DropShownPick(key)
end

-- A pick out of the list shown at once, the plan not made again: the sniper buys nothing more for it
function FM.DropShownPick(key)
    local trade = FM.trade
    RemoveShown(trade, key)
    trade.pickEdit = (trade.pickEdit or 0) + 1
    if trade.pickAt and FM.SnipeFollowPlan then
        local done, e = pcall(FM.SnipeFollowPlan, { { key = key, buys = {} } }, trade.pickAt, key)
        if not done and geterrorhandler then geterrorhandler()(e) end
    end
    if FM.RefreshTable then FM.RefreshTable() end
end

-- A purchase by hand at the AH (any window but the sniper's, trade/Cost.lua) of an item the sniper buys for picks
-- (FRV-189): the traced picks of the plan shown follow it at once, each with what its steps line still has to buy
-- (FM.PickBuysLeft: the plan's units less the purchases since the plan, shared over its picks in their order), not only
-- at the next new plan. The sniper's own purchases are in that count and in its own: the follow starts its trace count
-- again from there (FM.SnipeFollowPlan), so none is counted twice, and it never gives a pick more than you sent (Capped:
-- a click fills a short one, FRV-608). Your own number of the item (not a pick's) stays yours. clicked: the pick (its key)
-- you clicked, which gets its units at its own price also where one with a lower price had them (FRV-927)
function FM.SnipeFollowShown(key, clicked)
    local trade = FM.trade
    if not (trade and trade.picks and trade.pickAt and FM.SnipeFollowPlan and FM.PickBuysLeft) then return end
    if not (FM.IsSniped and FM.IsSniped(key) and FM.SnipeTrace and FM.SnipeTrace(key)) then return end
    FM.SnipeFollowPlan(ShownBuysLeft(trade), trade.pickAt, true, nil, clicked)
    if FM.RefreshTable then FM.RefreshTable() end
end

-- Your bags, bank or mail changed (trade/Sources.lua, the settled look; FRV-739): the traced picks of the plan shown buy
-- again what is gone of theirs, and no more of it once it is back. Nothing while something of yours may not be read
function FM.SnipeFollowStock()
    local trade = FM.trade
    if not (trade and trade.picks and trade.pickAt and FM.SnipeFollowPlan and FM.SnipeTracing and FM.SnipeTracing()) then return end
    if FM.StockKnown and not FM.StockKnown() then return end
    FM.LinksStale()
    FM.SnipeFollowPlan(ShownBuysLeft(trade), trade.pickAt, true)
end

---------------------------------------------------------------- the Sell tab (FRV-50, ui/Sell.lua)

-- The price to list at on the Sell tab, the table's one rule: SellPrice (1c under the cheapest auction of others,
-- never under the floor of an item that does not stack; with none listed your own price or the last seen); over the
-- item's last days half way back to them (FM.RisenListPrice, FRV-783), as a craft row's row.listAt. p = the price info of
-- a fresh search (FM.live) or of the latest snapshot (FM.FpView). Your own cheapest auction is never undercut: while no
-- other is cheaper, it is the price, also where the way back to the last days ends under it. own = your cheapest of a read
-- of your auctions newer than that search (FM.OwnCheapest, FRV-755), which p cannot have. Returns the price per unit (nil
-- without any), its source ("ah", "blend", "own", "last"), the usual price, the floor, the days the usual price comes from
-- and for "blend" why (FM.RisenText)
function FM.SellListAt(key, p, own)
    local sell, src = SellPrice(key, { Get = function() return p end })
    local usual, days, history, bought = JudgedBy(key, FM.Now())
    local floor = FM.MinListPrice(key, p)
    local under, why = sell, nil
    if sell and src ~= "own" then
        local list = FM.RisenListPrice(sell, history, floor)
        if list < sell then
            why = FM.RisenText(sell, history, bought, days, src == "last")
            sell, src = list, "blend"
        end
    end
    local mine = p and type(p.ownMin) == "number" and p.ownMin or nil
    if own and (not mine or own < mine) then mine = own end
    if mine then
        local alone = not (p and p.ladder and p.ladder[1]) -- nobody else lists it
        if not sell or alone or mine < sell or (src == "blend" and mine <= under) then sell, src, why = mine, "own", nil end
    end
    return sell, src, usual, floor, days, why
end

-- The length of a listing of an item by the rule (FM.ListingLength; o without perDay: the item's buyers a day as of
-- now; nil o: no listing, 8h), the units of it sold per 12h (nil while not measured; the rate behind C/24h, which the
-- Auctions tab reads here) and why that length
function FM.SellDuration(key, o)
    local minutes = Minutes(FM.Now())
    o = o or {}
    if o.price and o.perDay == nil then o.perDay = FM.ItemDemand(key, minutes).buyers.perDay end
    local duration, why = FM.ListingLength(key, o)
    return duration, SoldLatest(key, minutes), why
end

-- The hours the Picks tab lists an item for (FRV-830): those of the pick shown that lists it now, nil without one: a wait
-- and a Dip list later, a recipe to level for lists nothing, a hidden or completed pick is over
function FM.PickHours(key)
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or {}) do
        if p.key == key and p.listAt and p.kind ~= "level" and not (p.wait or p.flipKind == "dip" or p.hiddenNow or p.done)
            and not (FM.PickDone and FM.PickDone(p)) then
            return p.listHours
        end
    end
    return nil
end

-- The length the Sell tab starts an item's post with (FRV-599): Settings > Marketplace > "Selling tab length", on Automatic
-- the one of its pick on the Picks tab (FRV-830: its Expected and the plan's deposits count on it), without a pick
-- the rule above for o, the row's listing (FRV-828). Only the Sell tab reads it: the plan, Min. price and Expected do not
-- follow the setting. The same three values; no why where the setting chose, { pick = its hours } where the pick did
local SELL_LENGTH = { ["2"] = 1, ["8"] = 2, ["24"] = 3 }
function FM.SellLength(key, o)
    local duration, rate, why = FM.SellDuration(key, o)
    local set = SELL_LENGTH[FM.GetSettings().tableSellLength]
    if set then return set, rate end
    local hours = FM.PickHours(key)
    if hours == 2 or hours == 8 then return hours == 2 and 1 or 2, rate, { pick = hours } end
    return duration, rate, why
end
