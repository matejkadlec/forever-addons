local _, FM = ...

-- The Profit tab's Expected result (FRV-473, FRV-474; the rule measured in FRV-466): what the items you have for sale
-- should still bring, on top of the Realized result (trade/Performance.lua). The line's past is worked out in
-- trade/ExpectedLine.lua (FRV-1128); this file gives its last dot, the estimate of what is for sale now. A unit for sale is one held from the AH
-- (it has a cost in your lots, trade/Basis.lua) that is
--   * running: in one of your auctions, at its price and with its post's deposit, or
--   * waiting: held (bags, bank, mailbox, coming back by mail) of an item your characters posted within WAIT_DAYS:
--     it goes up again at PRICE_STEP of the newest post's unit price, with the deposit of one listing of the length the
--     rule gives it at that price (FM.ListingLength, FRV-828)
-- Each listing sells with q, the share of one listing that sells (FM.SellShare: n = the item's units for sale, its
-- buyers a day, its usual price), at its price after the AH cut less the unit's cost; else it loses its deposit and
-- is posted again with AGAIN at PRICE_STEP of the price, LISTINGS listings in all (a waiting unit has used its first
-- one already). A gain can be negative (a unit listed under its cost). Units without a cost (looted, gathered, from a
-- vendor), materials you never post and items no character posted for WAIT_DAYS have no part.
-- "Ignore non-profit purchases" (FRV-467): a waiting unit of a consumable, ammo or recipe kept past the window is your
-- own use (FM.OwnUse): that share of the item's waiting units leaves its gain.
--
-- R.expected[char] = { "stamp,own,all,ownIgnore,allIgnore[,b]", ... } one line per local day, oldest first: the day's
-- last counted reading (scan/worth/ FM.RecordWorth calls FM.ExpectedRecord; a reading left out, "x", writes
-- nothing), own = this character's units, all = every character's, then the two with your own use left out (signed
-- base36 copper). b = estimated by the one-time fill from your posts (FM.FillExpected, R.expectedFill): the market of
-- that day is not saved, so its share is the rule's share without buyers. The line reads only the newest of them, for a
-- character you are not logged in with; the days measure how well the estimate came true (FRV-475).

local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local math_abs = math.abs
local table_sort = table.sort
local table_concat = table.concat
local table_remove = table.remove

local Enc, Dec = FM.Enc, FM.Dec

FM.EXPECTED = {
    LISTINGS = 3,      -- a unit's listings in all: the one running and two more
    AGAIN = 0.85,      -- the chance that an unsold unit goes up again
    PRICE_STEP = 0.95, -- each listing again at 95% of the price before it
    WAIT_DAYS = 7,     -- a held unit waits for a post while its item was posted within these days
}

local AH_CUT = 0.05
local DAY = 86400
local LINES_MAX = 800 -- days kept per character
local TOP = 5 -- items of the live part the tooltip names
local KEEP = 10 -- seconds a live answer is kept for a reading of the same data
local FILL = 1 -- the one-time fill's mark (R.expectedFill)
local DURATION_INDEX = { [2] = 1, [8] = 2, [24] = 3 } -- hours of a listing -> the post's duration index

---------------------------------------------------------------- the rule

-- What one unit for sale should still bring: q = the share of one listing that sells, price = its list price per unit,
-- cost = what the unit cost you, deposit = the deposit of one listing of one unit, listings = how many listings it
-- has left. A listing sells with q at its price after the AH cut, less the cost; else its deposit is lost and it goes
-- up again with AGAIN at PRICE_STEP of the price
function FM.ExpectedGain(q, price, cost, deposit, listings)
    local E = FM.EXPECTED
    local gain, reach = 0, 1
    for _ = 1, listings do
        gain = gain + reach * (q * (price * (1 - AH_CUT) - cost) - (1 - q) * deposit)
        reach = reach * (1 - q) * E.AGAIN
        price = price * E.PRICE_STEP
    end
    return gain
end

-- The newest post of each item within WAIT_DAYS before now, of any character, at any Auction House (FRV-896):
-- { [key] = { t, unit, duration, kind } }
local function RecentPosts(r, now)
    local newest = {}
    local from = now - FM.EXPECTED.WAIT_DAYS * DAY
    for at, ledger in ipairs(FM.Ledgers(r)) do
        local posts = type(ledger.posts) == "table" and ledger.posts or {}
        for i = #posts, 1, -1 do
            local line = posts[i]
            local t = type(line) == "string" and FM.Unstamp(line:match("^(%w+),"))
            -- the log is in time order (a line a day early at most: a stray bucket's, sorted in)
            if t and t < from - DAY then break end
            if t and t >= from and t <= now then
                local f = FM.Split(line, ",")
                local have = f[3] and newest[f[3]]
                if f[3] and (not have or at > have.at and t > have.t) and FM.LedgerHas(ledger, f[2]) then
                    newest[f[3]] = { t = t, unit = Dec(f[5]), duration = tonumber(f[6]), kind = f[7], at = at }
                end
            end
        end
    end
    return newest
end

-- Whether units of the item sell as a commodity: the auction's post says, else the item's newest post, else whether
-- it stacks
local function Commodity(key, known, post)
    if known ~= nil then return known and true or false end
    if post and post.kind then return post.kind == "c" end
    return FM.ItemStacks and FM.ItemStacks(key) and true or false
end

-- The deposit of one listing of one unit of an item that waits for its post (or of a running one whose deposit nothing
-- tells): of the length the rule gives listing (FM.ListingLength's o), without asking the client for the item's data (a
-- reading does not wait for it); 0 while not known
local function WaitDeposit(key, now, listing)
    local duration = FM.ListingLength and FM.ListingLength(key, listing) or 2
    return FM.Deposit and FM.Deposit(key, 1, duration, nil, now) or 0
end

-- The item's buyers a day and usual price, as Picks reads them (FM.Buyers, FM.UsualPrice)
local function Market(r, now)
    local known = {}
    return function(key)
        local m = known[key]
        if not m then
            local item = type(r.items) == "table" and r.items[key]
            local records = item and FM.DetailRecords and FM.DetailRecords(item) or {}
            local buyers = FM.Buyers and FM.Buyers(records, math_floor((now - FM.EPOCH) / 60), key)
            m = { perDay = buyers and buyers.perDay, usual = FM.UsualPrice and FM.UsualPrice(key, now, records) }
            known[key] = m
        end
        return m.perDay, m.usual
    end
end

-- The gain of one scope's units for sale (part = FM.WorthNow's own or all part): { gain, items = { { key, units,
-- gain, share, run, wait, waitGain }, ... } }. share = the units' average share of one listing, run / wait = the units
-- running / waiting, waitGain = the waiting units' part of gain
local function ScopeGain(part, now, recent, market)
    local cost = {} -- key -> { units, value }: the units counted at cost (FM.LotsHeld)
    for _, item in ipairs(part.items or {}) do
        local c = cost[item.key]
        if not c then
            c = { units = 0, value = 0 }
            cost[item.key] = c
        end
        c.units, c.value = c.units + (item.units or 0), c.value + (item.value or 0)
    end
    local running = {} -- key -> { units, list }
    for _, e in ipairs(part.running or {}) do
        if e.key and type(e.qty) == "number" and e.qty > 0 then
            local g = running[e.key]
            if not g then
                g = { units = 0, list = {} }
                running[e.key] = g
            end
            g.units = g.units + e.qty
            g.list[#g.list + 1] = e
        end
    end
    local E = FM.EXPECTED
    local out = { gain = 0, items = {} }
    local keys = {}
    for key in pairs(cost) do keys[#keys + 1] = key end
    table_sort(keys)
    for _, key in ipairs(keys) do
        local c = cost[key]
        local held = type(part.units) == "table" and part.units[key] or c.units
        local run = running[key]
        local runUnits = run and run.units or 0
        -- the running units with a cost first, then the held ones of an item posted within WAIT_DAYS
        local rc = math_min(runUnits, c.units)
        local post = recent[key]
        local wc = (post and type(post.unit) == "number" and post.unit > 0)
            and math_max(0, math_min(c.units - rc, held - runUnits)) or 0
        local n = rc + wc
        if n > 1e-6 and c.units > 0 then
            local unitCost = c.value / c.units
            local perDay, usual = market(key)
            local gain, qSum, waitGain = 0, 0, 0
            local function Listing(price, commodity)
                return { n = n, price = price, cost = unitCost, commodity = commodity, perDay = perDay, usual = usual }
            end
            for _, e in ipairs(rc > 0 and run.list or {}) do
                local u = e.qty * rc / runUnits
                if type(e.unit) == "number" and e.unit > 0 then
                    local commodity = Commodity(key, e.commodity, post)
                    local q = FM.SellShare(n, 0, perDay, commodity, e.unit, usual, key)
                    local deposit = type(e.deposit) == "number" and e.deposit or WaitDeposit(key, now, Listing(e.unit, commodity))
                    gain = gain + u * FM.ExpectedGain(q, e.unit, unitCost, deposit, E.LISTINGS)
                    qSum = qSum + u * q
                end
            end
            if wc > 0 then
                local price = post.unit * E.PRICE_STEP
                local commodity = Commodity(key, nil, post)
                local q = FM.SellShare(n, 0, perDay, commodity, price, usual, key)
                waitGain = wc * E.AGAIN * FM.ExpectedGain(q, price, unitCost, WaitDeposit(key, now, Listing(price, commodity)),
                    E.LISTINGS - 1)
                qSum = qSum + wc * q
            end
            local item = { key = key, units = n, gain = gain + waitGain, share = qSum / n, run = rc, wait = wc,
                waitGain = waitGain }
            out.items[#out.items + 1] = item
            out.gain = out.gain + item.gain
        end
    end
    return out
end

-- Your own use among the waiting units (FRV-467, "Ignore non-profit purchases"): { [key] = share of the item's waiting
-- units } from FM.OwnUse, of the items of all your characters whose waiting units may be own use (a consumable, ammo,
-- recipe, mount or pet). FM.OwnUse reads every log: it runs only when such an item waits
local function OwnShares(r, now, parts, all)
    local want, any = {}, false
    for _, item in ipairs(all.items) do
        if item.wait > 0 then
            local kind = FM.OwnUseKind and FM.OwnUseKind(item.key)
            if kind == "use" or kind == "learn" then
                want[item.key] = item.wait
                any = true
            end
        end
    end
    local shares = {}
    if not (any and FM.OwnUse and FM.PerfOwnHeld) then return shares end
    local own = FM.OwnUse(r, now, FM.PerfOwnHeld(parts))
    local held = {}
    for _, e in ipairs(own and own.list or {}) do
        if want[e.key] and e.held > 0 then held[e.key] = (held[e.key] or 0) + e.held end
    end
    for key, wait in pairs(want) do
        if held[key] then shares[key] = math_min(1, held[key] / wait) end
    end
    return shares
end

-- The four numbers of a reading: { own = { gain, ignore, items }, all = { ... } } from FM.WorthNow's parts. ignore =
-- the gain with your own use left out; each item's ignore the same
local function Compute(r, parts, now)
    local recent = RecentPosts(r, now)
    local market = Market(r, now)
    local own = ScopeGain(parts.own, now, recent, market)
    local all = ScopeGain(parts.all, now, recent, market)
    local shares = OwnShares(r, now, parts, all)
    for _, scope in ipairs({ own, all }) do
        scope.ignore = 0
        for _, item in ipairs(scope.items) do
            item.ignore = item.gain - item.waitGain * (shares[item.key] or 0)
            scope.ignore = scope.ignore + item.ignore
        end
    end
    return { own = own, all = all }
end

-- The whole answer of a reading (tests, the FRV-473 check on saved data): { own, all }, each { gain, ignore, items = {
-- { key, units, gain, ignore, share, run, wait, waitGain }, ... } }
function FM.ExpectedBreakdown(parts, now)
    return Compute(FM.R(), parts, now or FM.Now())
end

---------------------------------------------------------------- live and saved

local live -- { r, parts, print, at, version, result }: the last answer

-- What a reading holds: per part its value at cost, each item's units and value, each running auction's units and price.
-- Two readings with the same print hold the same for sale (review round 2 of PR 190: a purchase, a craft or a vendor
-- trade changes what you hold without a new FM.dataVersion)
local function Print(parts)
    local out = {}
    for _, name in ipairs({ "own", "all" }) do
        local part = parts[name] or {}
        out[#out + 1] = tostring(part.total or 0)
        for _, e in ipairs(part.items or {}) do
            out[#out + 1] = tostring(e.key) .. ":" .. tostring(e.units or 0) .. ":" .. tostring(e.value or 0)
        end
        out[#out + 1] = "|"
        for _, e in ipairs(part.running or {}) do
            out[#out + 1] = tostring(e.key) .. ":" .. tostring(e.qty or 0) .. ":" .. tostring(e.unit or 0)
        end
        out[#out + 1] = "|"
    end
    return table_concat(out, ";")
end

local function Remember(r, parts, now, result)
    live = { r = r, parts = parts, print = Print(parts), at = now, version = FM.dataVersion, result = result }
end

-- The answer of right now: of the reading parts (FM.WorthNow's, a series' liveParts), else of a new reading; nil while
-- what you hold can't be read. A reading that holds the same as the last one, of the same data within KEEP seconds,
-- gets its answer again (the Profit tab redraws with a fresh reading each time: review round 1 of PR 190)
local function Live(parts)
    local r = FM.R()
    local now = FM.Now()
    local c = live
    -- (the same reading can be shown for long, FRV-868: what its items bring is judged again after KEEP all the same)
    if c and c.r == r and c.version == FM.dataVersion and now >= c.at and now - c.at < KEEP
        and (not parts or c.parts == parts or (parts.own and parts.all and c.print == Print(parts))) then
        return c.result
    end
    if not parts then
        if not FM.WorthNow then return nil end
        local reading = { FM.WorthNow(true) }
        if not reading[1] then return nil end
        parts = reading[6]
    end
    if not (parts and parts.own and parts.all) then return nil end
    local result = Compute(r, parts, now)
    Remember(r, parts, now, result)
    return result
end

-- The items of a scope's answer with the largest gain or loss, TOP of them: { { key, units, gain, share }, ... }
local function Top(scope, ignoreOwn)
    local list = {}
    for _, item in ipairs(scope.items) do
        local gain = ignoreOwn and item.ignore or item.gain
        if math_abs(gain) >= 0.5 then list[#list + 1] = { key = item.key, units = item.units, gain = gain, share = item.share } end
    end
    table_sort(list, function(a, b)
        if math_abs(a.gain) ~= math_abs(b.gain) then return math_abs(a.gain) > math_abs(b.gain) end
        return a.key < b.key
    end)
    for i = #list, TOP + 1, -1 do list[i] = nil end
    return list
end

-- What the items for sale should still bring right now (copper) and its items with the largest gain or loss (TOP:
-- { key, units, gain, share }). scope = "*" (or "all") all your characters, else the logged-in character ("char" or
-- its key); another character's is its last saved day (FM.ExpectedAt), without items. ignoreOwn: your own use left
-- out (default FM.PerfIgnoreOwn). parts (optional): the reading to read it from (a series' liveParts). nil while
-- nothing can be read
function FM.ExpectedNow(scope, ignoreOwn, parts)
    if ignoreOwn == nil then ignoreOwn = FM.PerfIgnoreOwn and FM.PerfIgnoreOwn() or false end
    local all = scope == nil or scope == "*" or scope == "all"
    local me = FM.PlayerName()
    if not all and scope ~= "char" and scope ~= me then
        return (FM.ExpectedAt(FM.Now(), scope, ignoreOwn)), {}
    end
    local result = Live(parts)
    if not result then return nil, {} end
    local s = all and result.all or result.own
    return ignoreOwn and s.ignore or s.gain, Top(s, ignoreOwn)
end

-- Every item of the answer FM.ExpectedNow gives for a series read right now: { { key, units, gain }, ... }; nil while
-- nothing can be read (trade/ExpectedLine.lua)
function FM.ExpectedItems(all, ignoreOwn, parts)
    local result = Live(parts)
    if not result then return nil end
    local list = {}
    for i, item in ipairs((all and result.all or result.own).items) do
        list[i] = { key = item.key, units = item.units, gain = ignoreOwn and item.ignore or item.gain }
    end
    return list
end

-- A day's key: its local date
local function Day(t)
    return date("%Y-%m-%d", t)
end

local function LineT(line)
    return type(line) == "string" and FM.Unstamp(line:match("^(%w+),")) or nil
end

-- An estimate has a sixth field "b" (a reading's line has five: its last number can itself read "b", 11 copper)
local function Estimated(line)
    return line:match("^[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,b$") ~= nil
end

-- A counted reading of the logged-in character (FM.RecordWorth): its day's line, written or replaced
function FM.ExpectedRecord(r, char, now, parts)
    if not (type(r) == "table" and char and parts and parts.own and parts.all) then return end
    local result = Compute(r, parts, now)
    Remember(r, parts, now, result)
    if type(r.expected) ~= "table" then r.expected = {} end
    if type(r.expected[char]) ~= "table" then r.expected[char] = {} end
    local list = r.expected[char]
    local line = table_concat({ FM.Stamp(now), Enc(result.own.gain), Enc(result.all.gain), Enc(result.own.ignore),
        Enc(result.all.ignore) }, ",")
    local last = list[#list]
    local lastT = LineT(last)
    -- the day's line is replaced through the day; an estimated one is never the reading's
    if lastT and not Estimated(last) and Day(lastT) == Day(now) and lastT <= now then
        list[#list] = line
    else
        list[#list + 1] = line
        while #list > LINES_MAX do table_remove(list, 1) end
    end
end

-- The newest line of a list at or before t (lines oldest first)
local function LineAt(list, t)
    local lo, hi, found = 1, #list, nil
    while lo <= hi do
        local mid = math_floor((lo + hi) / 2)
        local lt = LineT(list[mid])
        if lt and lt <= t then
            found = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return found and list[found], found and LineT(list[found])
end

-- Whether line a (read at at) tells of a moment better than line b (read at bt): a later day, on the same day a reading
-- over an estimate (a b line stands at the day's last minute), else the newer one
local function Better(a, at, b, bt)
    if not b then return true end
    local ad, bd = date("%Y-%m-%d", at), date("%Y-%m-%d", bt)
    if ad ~= bd then return at > bt end
    local ae, be = Estimated(a), Estimated(b)
    if ae ~= be then return not ae end
    return at > bt
end

-- The saved part of the newest day at or before t: copper, whether it is estimated (b), and when it was read; nil
-- before the first line. scope = "*" (or "all") all your characters (the newest line of any character; of one day a
-- reading before an estimate), else a character's key ("char": the logged-in one). ignoreOwn: your own use left out
-- (default FM.PerfIgnoreOwn)
function FM.ExpectedAt(t, scope, ignoreOwn)
    if ignoreOwn == nil then ignoreOwn = FM.PerfIgnoreOwn and FM.PerfIgnoreOwn() or false end
    local r = FM.R()
    local saved = type(r.expected) == "table" and r.expected or {}
    local all = scope == nil or scope == "*" or scope == "all"
    local field = all and (ignoreOwn and 5 or 3) or (ignoreOwn and 4 or 2)
    local lists = {}
    if all then
        for _, list in pairs(saved) do lists[#lists + 1] = list end
    else
        lists[1] = saved[scope == "char" and FM.PlayerName() or scope]
    end
    local best, bestT
    for _, list in ipairs(lists) do
        if type(list) == "table" then
            local line, lt = LineAt(list, t)
            if line and Better(line, lt, best, bestT) then best, bestT = line, lt end
        end
    end
    if not best then return nil end
    local f = FM.Split(best, ",")
    local v = f[field]
    local value = v and (v:sub(1, 1) == "-" and -(Dec(v:sub(2)) or 0) or Dec(v)) or nil
    return value or 0, Estimated(best), bestT
end

---------------------------------------------------------------- the Expected view (FRV-474)

-- The Expected view of a Profit series (FM.PerfSeries): each dot = the result of the goods put up for sale by the period's
-- end, whenever they sell (FM.ExpectedPast, trade/ExpectedLine.lua, FRV-1128); the last one = its Realized value plus what is
-- for sale now should still bring, live (FM.ExpectedNow) when the series is read right now, else the last saved day's.
-- who / ignoreOwn as the series'. Returns { values, changes, pcts, startGain (the line's value at the range's start, on
-- the base of the series' values), change (over the dots shown), items (the last dot's, live only) } and what the dots are
-- made of, with their changes: sold, soldChanges (since the start of tracking), later, laterChanges, gains, gainChanges
-- (still for sale); units[i] = the units first put up in the period that are still for sale
function FM.PerfExpectedValues(series, who, ignoreOwn, now)
    now = now or FM.Now()
    local periods = series.periods or {}
    local out = { values = {}, changes = {}, pcts = {}, sold = {}, soldChanges = {}, later = {}, laterChanges = {},
        gains = {}, gainChanges = {}, units = {}, items = {} }
    local before, first = series.before or 0, periods[1]
    local gain, items
    if series.live then gain, items = FM.ExpectedNow(who, ignoreOwn, series.liveParts) end
    gain = gain or FM.ExpectedAt(now, who, ignoreOwn) or 0
    out.items = items or {}
    local past = first and FM.ExpectedPast and FM.ExpectedPast(series, ignoreOwn, gain, now)
    local sold, later, still = before, 0, 0
    if past then sold, later, still = past.At(first.from) end
    out.startGain = sold + later + still - before
    local prevValue = out.startGain
    for i, p in ipairs(periods) do
        local s, l, g = before + (p.value or 0), 0, 0
        if i == #periods then
            g = gain
        elseif past then
            s, l, g = past.At(p.to)
        end
        local value = s + l + g - before
        out.sold[i], out.later[i], out.gains[i], out.values[i] = s, l, g, value
        out.soldChanges[i], out.laterChanges[i], out.gainChanges[i] = s - sold, l - later, g - still
        out.units[i] = past and past.Units(p.from, p.to) or 0
        out.changes[i] = value - prevValue
        out.pcts[i] = FM.PerfPercent(out.changes[i], before + prevValue)
        sold, later, still, prevValue = s, l, g, value
    end
    out.change = prevValue - out.startGain
    return out
end

-- The view the Profit tab shows (perfView, FM.CHAR_SETTINGS): "realized" (a fresh install) or "expected"
function FM.PerfView()
    return FM.GetSettings().perfView == "expected" and "expected" or "realized"
end

function FM.PerfSetView(view)
    FM.GetSettings().perfView = view == "expected" and "expected" or "realized"
end

---------------------------------------------------------------- the one-time fill

-- Local midnight at or before t
local function DayStart(t)
    local d = date("*t", t)
    d.hour, d.min, d.sec = 0, 0, 0
    return time(d)
end

-- The next local midnight after a midnight
local function NextDay(start)
    local d = date("*t", start)
    d.day, d.hour, d.min, d.sec = d.day + 1, 0, 0, 0
    return time(d)
end

-- One listing's deposit per unit: what the post or your sale mails say it was, else the rule's, without asking the
-- client for the item's data
local function ListingDeposit(r, L)
    local known = FM.PostDepositKnown and FM.PostDepositKnown(r, L.i)
    if type(known) == "number" then return known / math_max(L.n, 1) end
    local t = FM.EPOCH + L.t * 60
    local d = FM.Deposit and FM.Deposit(L.key, L.n, DURATION_INDEX[L.hours] or 3, nil, t)
    return (d or 0) / math_max(L.n, 1)
end

-- The days of the fill: from the first post's day to yesterday (the newest LINES_MAX of them), each { t = its last
-- minute, ends = midnight after it, m = that midnight in minutes }
local function FillDays(firstT, now)
    local days = {}
    local start, today = DayStart(math_max(firstT, now - (LINES_MAX + 1) * 86400)), DayStart(now)
    while start < today and #days < LINES_MAX do
        local ends = NextDay(start)
        days[#days + 1] = { t = ends - 60, ends = ends, m = (ends - FM.EPOCH) / 60 }
        start = ends
    end
    return days
end

-- What every character and all of them together had for sale at each day's end, from the listings (FM.ListingsRecord):
-- running units (posted, not sold or over by then) and waiting ones (units that came back unsold, cancelled or
-- expired, not posted again, of an item posted within WAIT_DAYS). Returns { [day index] = { [scope] = { [key] = {
-- run = { { n, unit, deposit, commodity }, ... }, runUnits, wait, post } } } }, scope = a character or "*"
local function ForSale(r, book, days)
    local listings = book.listings
    local out = {}
    for k = 1, #days do out[k] = {} end
    local function Entry(k, scope, key)
        local s = out[k][scope]
        if not s then
            s = {}
            out[k][scope] = s
        end
        local e = s[key]
        if not e then
            e = { run = {}, runUnits = 0, wait = 0 }
            s[key] = e
        end
        return e
    end
    -- the first day whose end is after minute m
    local function FirstAfter(m)
        local lo, hi, found = 1, #days, #days + 1
        while lo <= hi do
            local mid = math_floor((lo + hi) / 2)
            if days[mid].m > m then
                found = mid
                hi = mid - 1
            else
                lo = mid + 1
            end
        end
        return found
    end
    -- running: each listing at the ends of the days it ran over (a day at most: no listing runs over 24 hours)
    for _, L in ipairs(listings) do
        local k = FirstAfter(L.t)
        while days[k] and days[k].m < L.finish do
            local left = book.LeftAt(L, days[k].m)
            if left > 1e-6 then
                local piece = { n = left, unit = L.unit, deposit = ListingDeposit(r, L), commodity = L.kind == "c" }
                for _, scope in ipairs({ L.char, "*" }) do
                    local e = Entry(k, scope, L.key)
                    e.run[#e.run + 1] = piece
                    e.runUnits = e.runUnits + left
                end
            end
            k = k + 1
        end
    end
    -- waiting: the returns and the posts in time order, a post takes what came back of its item to its character
    local events = {}
    for _, L in ipairs(listings) do
        events[#events + 1] = { t = L.t, rank = 2, L = L }
        local back = (L.cancelled or 0) + (L.expired or 0)
        -- a piece of an item post you cancelled came back then, also while the others ran on (FRV-1170)
        for _, m in ipairs(L.cancels or {}) do
            events[#events + 1] = { t = math_min(m, L.finish), rank = 1, L = L, back = 1 }
            back = back - 1
        end
        if back > 0 then events[#events + 1] = { t = L.finish, rank = 1, L = L, back = back } end
    end
    table_sort(events, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.L.i < b.L.i
    end)
    local pool = {} -- char -> key -> units back and not posted again
    local chars = {} -- the characters of the pool, in a fixed order
    local newest = {} -- key -> the newest listing
    local nextEvent = 1
    for k, day in ipairs(days) do
        while events[nextEvent] and events[nextEvent].t < day.m do
            local e = events[nextEvent]
            local L = e.L
            if not pool[L.char] then
                pool[L.char] = {}
                chars[#chars + 1] = L.char
                table_sort(chars)
            end
            if e.back then
                pool[L.char][L.key] = (pool[L.char][L.key] or 0) + e.back
            else
                -- a post lists what came back to its character first, then what came back to another one (mailed)
                local need = L.n
                local function Take(char)
                    local have = pool[char][L.key] or 0
                    local n = math_min(have, need)
                    if n > 0 then pool[char][L.key], need = have - n, need - n end
                end
                Take(L.char)
                for _, char in ipairs(chars) do
                    if need <= 0 then break end
                    if char ~= L.char then Take(char) end
                end
                newest[L.key] = L
            end
            nextEvent = nextEvent + 1
        end
        local recent = day.m - FM.EXPECTED.WAIT_DAYS * 1440
        for char, keys in pairs(pool) do
            for key, units in pairs(keys) do
                local post = newest[key]
                if units > 1e-6 and post and post.t >= recent then
                    for _, scope in ipairs({ char, "*" }) do
                        local e = Entry(k, scope, key)
                        e.wait, e.post = e.wait + units, post
                    end
                end
            end
        end
    end
    return out
end

-- The gain of one scope at each day's end: its units for sale with their cost from the lots of that moment
-- (FM.LotsOverTime). Returns { [day index] = copper }
local function ScopeDays(r, scope, days, sale)
    local E = FM.EXPECTED
    local gains = {}
    local times = {}
    for k, day in ipairs(days) do
        times[k] = day.ends
        gains[k] = 0
    end
    local k = 0
    FM.LotsOverTime(r, scope ~= "*" and scope or nil, times, function(_, lots)
        k = k + 1
        for key, e in pairs(sale[k] and sale[k][scope] or {}) do
            local list = lots[key]
            local units = math_min(FM.LotUnits(list), e.runUnits + e.wait)
            if units > 1e-6 then
                local unitCost = FM.LotCost(list, units) / units
                local rc = math_min(e.runUnits, units)
                local wc = math_min(units - rc, e.wait)
                local n = rc + wc
                for _, piece in ipairs(e.run) do
                    if piece.unit > 0 then
                        local q = FM.SellShare(n, 0, nil, piece.commodity)
                        gains[k] = gains[k] + piece.n * rc / e.runUnits
                            * FM.ExpectedGain(q, piece.unit, unitCost, piece.deposit, E.LISTINGS)
                    end
                end
                if wc > 0 and e.post.unit > 0 then
                    local post = e.post
                    local q = FM.SellShare(n, 0, nil, post.kind == "c")
                    gains[k] = gains[k] + wc * E.AGAIN
                        * FM.ExpectedGain(q, post.unit * E.PRICE_STEP, unitCost, ListingDeposit(r, post), E.LISTINGS - 1)
                end
            end
        end
    end)
    return gains
end

-- The fill's lines into R.expected: each character with posts gets a line per day from its first post on, for the
-- days without one (b: estimated), in time order
local function WriteFill(r, days, gains, firstOf)
    if type(r.expected) ~= "table" then r.expected = {} end
    for char, first in pairs(firstOf) do
        if type(r.expected[char]) ~= "table" then r.expected[char] = {} end
        local list = r.expected[char]
        local have = {}
        for _, line in ipairs(list) do
            local t = LineT(line)
            if t then have[Day(t)] = true end
        end
        local own = gains[char] or {}
        local all = gains["*"] or {}
        for k, day in ipairs(days) do
            if day.ends > first and not have[Day(day.t)] then
                local o, a = own[k] or 0, all[k] or 0
                list[#list + 1] = table_concat({ FM.Stamp(day.t), Enc(o), Enc(a), Enc(o), Enc(a), "b" }, ",")
            end
        end
        table_sort(list, function(x, y) return (LineT(x) or 0) < (LineT(y) or 0) end)
        while #list > LINES_MAX do table_remove(list, 1) end
    end
end

local filling = false

-- The one-time fill of the days before this build (R.expectedFill): from your first post to yesterday, what each
-- character and all of them had for sale at each day's end, estimated from your posts (see the top). One character's
-- lots per frame (each a replay of your logs); sync = true does it at once (tests). A day that has a line keeps it
function FM.FillExpected(r, sync)
    if type(r) ~= "table" or (tonumber(r.expectedFill) or 0) >= FILL or filling then return end
    local now = FM.Now()
    local firstT
    local firstOf = {} -- char -> its first post
    for _, line in ipairs(type(r.posts) == "table" and r.posts or {}) do
        local f = type(line) == "string" and FM.Split(line, ",") or {}
        local t = FM.Unstamp(f[1])
        if t and f[2] and f[3] then
            if not firstT or t < firstT then firstT = t end
            if not firstOf[f[2]] or t < firstOf[f[2]] then firstOf[f[2]] = t end
        end
    end
    local days = firstT and FillDays(firstT, now) or {}
    if #days == 0 or not (FM.ListingsRecord and FM.LotsOverTime) then
        r.expectedFill = FILL
        return
    end
    filling = true
    local book = FM.ListingsRecord(math_floor((now - FM.EPOCH) / 60),
        { r = r, from = math_floor((firstT - FM.EPOCH) / 60) - 1, noBatches = true })
    local sale = ForSale(r, book, days)
    local scopes = { "*" }
    for char in pairs(firstOf) do scopes[#scopes + 1] = char end
    table_sort(scopes)
    local gains = {}
    local function One(scope) gains[scope] = ScopeDays(r, scope, days, sale) end
    local function Done()
        WriteFill(r, days, gains, firstOf)
        r.expectedFill = FILL
        filling = false
    end
    if sync or not FM.RunSliced then
        for _, scope in ipairs(scopes) do One(scope) end
        Done()
    else
        FM.RunSliced(scopes, 1, One, Done)
    end
end

-- The fill runs once, a while after login (the first readings and the AH's own work go first); never on data a newer
-- build saved (FM.SavedDataNewer)
FM.On("PLAYER_LOGIN", function()
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(50, function()
        if FM.SavedDataNewer and FM.SavedDataNewer() then return end
        local ok, r = pcall(FM.R)
        if ok and r then FM.FillExpected(r) end
    end)
end)
