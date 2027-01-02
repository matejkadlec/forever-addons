local _, FM = ...

-- Your record with an item sold per auction (FRV-1359): what became of your units in the end, over all their listings. The
-- Confidence (trade/Confidence.lua) is the chance of one listing; a unit that comes back costs its deposit and goes up again,
-- so whether Picks makes more of an item you sold before is asked of this record (FM.RecordListing).
-- FM.EndRecord follows each unit over its relists: the units that came back are the first ones of that character's next post of
-- the item within CHAIN. It counts your units first listed in the last DAYS days whose outcome is known:
--   * a sold one sold
--   * one that came back (its time was over, or you cancelled it) did not, as long as it has not sold since, listed again or not
--   * one whose first listing still runs is not known, nor one that came back by the clock alone: a sale's mail can wait in a
--     mailbox nobody looked into since
-- A listing cancelled within QUICK minutes, a fight for the cheapest price, costs its deposit and is no listing. Newer units
-- weigh more, half after HALF days by their first listing. Under LEAST units it is no record.
-- Nothing is scanned or saved: it reads the record of your listings (trade/Listings.lua). tools/fm_analyze.py has the same rules
-- (end_record; "confidence" measures what the record said before each batch against what the batch brought: 2 January 2027, 56
-- batches of 2 days and more: one listing said 53%, the record 88%, 99% sold)

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

-- (tools/fm_analyze.py reads these lines)
local DAYS = 14              -- units first listed in the last so many days
local HALF = 5               -- days after which a unit weighs half
local LEAST = 4              -- units with a known outcome that make a record
local PRIOR = 4              -- units the Confidence of one listing counts as beside them
local CHAIN = 7 * 1440       -- minutes in which a unit that came back is listed again
local SAME = 2               -- minutes a post may come before the end of the one whose units it lists again (two clocks)
local QUICK = 30             -- minutes after a post in which a cancel is part of a fight (as scan/AnsweredLog.lua)

local LEAD = 3 * 1440        -- read before those days: whose units the first posts in them were
local SETTLED = 72 * 60      -- minutes after which a listing of the longest time is long over and told
local OLDER_AGE = 23 * 60    -- the older listings are read again after this: until then FM.ListingsRecord knows what came since
local LISTING_HOURS = 8
local AH_CUT = FM.TRADE and FM.TRADE.AH_CUT or 0.05

FM.END_RECORD = { LEAST = LEAST, PRIOR = PRIOR, DAYS = DAYS }

---------------------------------------------------------------- your listings of the last weeks

-- The minute of a character's last complete look into the mailbox (R.mailboxFull)
local function MailRead(r, char)
    local t = type(r.mailboxFull) == "table" and r.mailboxFull[char]
    return type(t) == "number" and (t - FM.EPOCH) / 60 or -math.huge
end

-- The first minute the logs tell the whole story from: a full log of events lost the cancels of the posts before its first line
local function ToldFrom(r, from)
    local events = type(r.events) == "table" and r.events or {}
    if #events < FM.LIMITS.eventsMax then return from end
    for _, line in ipairs(events) do
        local stamp, kind = line:match("^([^,]*),[^,]*,([^,]*)")
        local t = stamp and kind ~= "mexpired" and kind ~= "mcancelled" and Dec(stamp) -- (a mail's line has the mail's time)
        if t then return math_max(from, t) end
    end
    return from
end

-- Your item listings that are long over (posted SETTLED before the reading), by item: { cut = the minute of the newest, byKey }.
-- 14 days of logs take about 30 ms, so they are read once a day; anew when a mailbox is looked into that had not been since
-- they ended
local function Older(nowMinutes)
    local r, k = FM.R(), FM.kept.ends
    if k and k.r == r and math.abs(nowMinutes - k.now) <= OLDER_AGE then
        local same = true
        for char, t in pairs(k.mail) do same = same and (t >= k.cut + 1440 or t == MailRead(r, char)) end
        if same then return k end
    end
    local from = ToldFrom(r, nowMinutes - DAYS * 1440 - LEAD)
    k = { r = r, now = nowMinutes, from = from, cut = nowMinutes - SETTLED, byKey = {}, mail = {}, got = {}, usual = {} }
    local book = FM.ListingsRecord(nowMinutes, { r = r, from = from, noBatches = true })
    for key, list in pairs(book.byKey) do
        local own = {}
        for _, L in ipairs(list) do
            if L.kind == "i" and L.t <= k.cut then
                own[#own + 1] = L
                k.mail[L.char] = MailRead(r, L.char)
            end
        end
        k.byKey[key] = own[1] and own or nil
    end
    FM.kept.ends = k
    return k
end

-- Reads them ahead of the plan, in a frame of its own (trade/calc/Pass.lua); an error leaves only the records unknown
function FM.EndRecordRead(nowMinutes)
    local ok, err = pcall(Older, nowMinutes)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

---------------------------------------------------------------- what became of each unit

-- The units of an item's listings (oldest first), each { n, t (its first listing), lost (8h deposits), lists, sold, and of a sold
-- one unit (its price) and days (from its first listing to the sale) }, those whose outcome is not known left out
local function Follow(list, r)
    local pools, ended = {}, {}
    local function ByFree(a, b) return a.free < b.free end
    local function With(p, n, lost, lists, more)
        more.n, more.t, more.lost, more.lists = n, p.t, lost, lists
        return more
    end
    for _, L in ipairs(list) do
        local pool, parts, need = pools[L.char] or {}, {}, L.n
        pools[L.char] = pool
        table_sort(pool, ByFree)
        for _, p in ipairs(pool) do
            local take = p.free >= L.t - CHAIN and p.free <= L.t + SAME and math_min(need, p.n) or 0
            if take > 0 then
                parts[#parts + 1] = With(p, take, p.lost, p.lists, {})
                p.n, need = p.n - take, need - take
            end
        end
        if need > 0 then parts[#parts + 1] = { n = need, t = L.t, lost = 0, lists = 0 } end
        local cancels, quick, last = L.cancels or {}, 0, L.finish
        for i, t in ipairs(cancels) do
            if t - L.t < QUICK then quick = quick + 1 end
            last = i == 1 and t or math_max(last, t)
        end
        local moments, known = 0, 0
        for _, m in ipairs(L.times) do moments, known = moments + m[1] * m[2], known + m[2] end
        local sale = known > 0 and moments / known or L.finish
        local up = math_max(0, L.n - L.sold - #cancels - L.expired)
        local told = L.finish <= MailRead(r, L.char)
        for _, p in ipairs(parts) do
            local part, lost, lists = p.n / L.n, p.lost + L.hours / LISTING_HOURS, p.lists + 1
            if L.sold > 0 then
                ended[#ended + 1] = With(p, part * L.sold, p.lost, lists, { sold = true, unit = L.unit, days = (sale - p.t) / 1440 })
            end
            if quick > 0 then pool[#pool + 1] = With(p, part * quick, lost, p.lists, { free = last, told = true }) end
            if #cancels > quick then pool[#pool + 1] = With(p, part * (#cancels - quick), lost, lists, { free = last, told = true }) end
            if L.expired > 0 then
                pool[#pool + 1] = With(p, part * L.expired, lost, lists, { free = L.finish, told = told or p.lists > 0 })
            end
            if up > 0 and p.lists > 0 then ended[#ended + 1] = With(p, part * up, p.lost, p.lists, {}) end
        end
    end
    for _, pool in pairs(pools) do
        for _, p in ipairs(pool) do
            if p.told and p.lists > 0 then ended[#ended + 1] = p end
        end
    end
    return ended
end

-- A number as the record keeps it: rounded, so that an hour more of age alone seldom changes what Picks judged by it
local function Round(x, by) return math_floor(x * by + 0.5) / by end

-- The usual price of an item when a unit went up first, kept by its day: it reads the 7 days before it
local function UsualAt(k, key, minutes)
    local now = FM.EPOCH + minutes * 60
    local id = key .. " " .. (FM.UsualDay and FM.UsualDay(now) or math_floor(minutes / 1440))
    if k.usual[id] == nil then k.usual[id] = FM.UsualPrice and FM.UsualPrice(key, now) or false end
    return k.usual[id] or nil
end

-- Your record with an item at a minute, nil without one (a commodity has none): { n (units whose outcome is known), sold (of
-- them), share (that sold, the newer ones counting more), price (what they sold at, as a share of the usual price when they
-- went up first; nil: none sold, or no usual price), lost (8h deposits a unit lost), lists, days (of those that sold: listings
-- and days to the sale; nil: none) }. book: the record of your listings when the caller has it
function FM.EndRecord(key, nowMinutes, book)
    book = book or FM.ListingsRecord(nowMinutes)
    local k = Older(nowMinutes)
    if k.book ~= book then k.book, k.got = book, {} end
    local got = k.got[key]
    if got ~= nil then return got or nil end
    k.got[key] = false
    local list = {}
    for _, L in ipairs(k.byKey[key] or {}) do list[#list + 1] = L end
    for _, L in ipairs(book.byKey[key] or {}) do
        if L.kind == "i" and L.t > k.cut and L.t >= k.from then list[#list + 1] = L end
    end
    if not list[1] then return nil end
    local n, sold, all, soldAll, price, priced, lost, lists, days = 0, 0, 0, 0, 0, 0, 0, 0, 0
    for _, p in ipairs(Follow(list, k.r)) do
        if p.n > 1e-9 and p.t >= nowMinutes - DAYS * 1440 then
            local w = p.n * 0.5 ^ (math_floor((nowMinutes - p.t) / 60) / 24 / HALF)
            n, all, lost = n + p.n, all + w, lost + w * p.lost
            if p.sold then
                sold, soldAll, lists, days = sold + p.n, soldAll + w, lists + w * p.lists, days + w * p.days
                local usual = UsualAt(k, key, p.t)
                if usual and usual > 0 then price, priced = price + w * p.unit / usual, priced + w end
            end
        end
    end
    if n < LEAST - 1e-6 then return nil end
    got = { n = Round(n, 100), sold = Round(sold, 100), share = Round(soldAll / all, 100), lost = Round(lost / all, 100),
        price = priced > 0 and Round(price / priced, 100) or nil, lists = soldAll > 0 and Round(lists / soldAll, 10) or nil,
        days = soldAll > 0 and Round(days / soldAll, 10) or nil }
    k.got[key] = got
    return got
end

-- The record in one text: while it is the same, so is all Picks makes of it (trade/picks/Kept.lua)
function FM.EndRecordMark(key, nowMinutes, book)
    local rec = FM.EndRecord(key, nowMinutes, book)
    return rec and table_concat({ "ends", rec.n, rec.sold, rec.share, rec.lost, rec.price or "-", rec.days or "-" }, ":") or ""
end

---------------------------------------------------------------- what Picks makes of it

-- The chance that a unit sells in the end: the record's share, drawn toward the Confidence q of one listing while it is small
function FM.RecordChance(rec, q)
    return (rec.n * rec.share + PRIOR * q) / (rec.n + PRIOR)
end

-- What a unit sells for by the record, in copper: its share of the usual price now; nil when either is not known
function FM.RecordSale(rec, usual)
    return rec.price and type(usual) == "number" and usual > 0 and math_floor(rec.price * usual + 0.5) or nil
end

-- The price it lists at where the price rule has none (L.why): what it sells for by the record, never under what a unit cost
-- after the cut
function FM.RecordPrice(worth, cost) return math_max(worth, math_ceil(cost / (1 - AH_CUT) - 0.001)) end

-- A pick's listing (L, FM.PickLength's for n units of row's item that cost `cost` each, `listed` of yours up already) of an item
-- with a record: L.q = the chance that they sell in the end, L.one = the one of that listing, L.sale = what a unit brings then
-- (at most its list price), L.lost = the deposits a unit loses on the way, L.rec = the record. The price stays the price rule's
-- o: hours = the length it keeps, at = a wait's target. Without a record L is as it was
function FM.RecordListing(L, row, n, listed, cost, rec, o)
    if not rec or L.rec then return L end
    local worth = FM.RecordSale(rec, row.usual)
    if L.why and worth and not o.at then
        L = FM.PickLength(row, n, listed, cost, { hours = o.hours or LISTING_HOURS, at = FM.RecordPrice(worth, cost) })
    end
    L.rec, L.one, L.why = rec, L.q, nil
    L.q = FM.RecordChance(rec, L.one)
    L.sale, L.lost = worth and math_min(worth, L.price) or L.price, rec.lost * L.dep8
    return L
end

-- What n units of a listing are expected to bring at a profit of m for one that sells: in the end by the record, else in
-- that one listing
function FM.ListingBrings(L, n, m)
    if L.rec then return n * (L.q * m - L.lost) end
    local sold = L.q * n
    return sold * m - (n - sold) * L.dep
end

-- How much of a pick's score counts while its gold is wanted by another pick: one listing's hours over the hours its units
-- take to sell by the record, as a wait's. nil for one that sells within a listing. While the budget pays for both it costs
-- nothing (FM.PicksFirst)
function FM.RecordSlow(rec)
    local hours = rec and rec.days and rec.days * 24 or 0
    return hours > LISTING_HOURS and LISTING_HOURS / hours or nil
end

-- One unit of a craft's row that costs `cost` as RecordListing has it, for a tooltip outside a plan (now = time()): its 8h
-- listing at the price rule's price, else the record's. nil without a record, or while no price of the item is known
function FM.RecordPreview(row, cost, now)
    local key, nowMinutes = row.key, math_floor((now - FM.EPOCH) / 60)
    local rec = FM.EndRecord(key, nowMinutes)
    if not rec then return nil end
    local deposits = FM.ListingDeposits(key, 1)
    local opts = { market = FM.ConfidenceMarket(key, now), cost = cost, floor = cost / (1 - AH_CUT), deposits = deposits }
    local lines, worth = FM.ConfidencePrices(key, 1, opts, LISTING_HOURS), FM.RecordSale(rec, row.usual)
    local line = lines and lines[LISTING_HOURS]
    local price, sale = line and line.price, worth or row.listAt or row.sell
    if not (price or sale) then return nil end
    price = price or FM.RecordPrice(sale, cost)
    local L = { hours = LISTING_HOURS, price = price, q = FM.Confidence(key, price, 1, LISTING_HOURS, opts), dep8 = deposits[LISTING_HOURS] or 0 }
    L.q = L.q or 0
    return FM.RecordListing(L, row, 1, 0, cost, rec, {})
end

-- "16 of your last 16 sold, after 4 listings and 2 days on average", "none of your last 33 sold"
local function Times(n, one, many)
    local whole = math_max(1, math_floor(n + 0.5))
    return string_format("%d %s", whole, whole == 1 and one or many)
end
function FM.RecordText(rec)
    local n, sold = math_floor(rec.n + 0.5), math_floor(rec.sold + 0.5)
    if sold < 1 then return string_format("none of your last %d sold", n) end
    local hours = rec.days * 24
    return string_format("%d of your last %d sold, after %s and %s on average", sold, n, Times(rec.lists, "listing", "listings"),
        hours < 1 and "under 1 hour" or hours < 36 and Times(hours, "hour", "hours") or Times(rec.days, "day", "days"))
end

-- What a tooltip says of a listing with a record: "88%: 16 of your last 16 sold, after 4 listings and 2 days on average", "One
-- 8h listing at 44g 60s: 38%", "Expected: about 2g each (they sold at 87% of the usual price)"; each = what a unit is expected
-- to bring, Money = how the tooltip writes copper
function FM.RecordLines(L, each, Money)
    local function Percent(x) return math_floor(x * 100 + 0.5) end
    return string_format("%d%%: %s", Percent(L.q), FM.RecordText(L.rec)),
        string_format("One %dh listing at %s: %d%%", L.hours, Money(L.price), Percent(L.one)),
        "Expected: " .. FM.RecordExpected(L.rec, each, Money)
end

-- "about 2g each (they sold at 87% of the usual price)"
function FM.RecordExpected(rec, each, Money)
    return (math.abs(each) < 1 and "next to nothing" or "about " .. Money(each) .. " each")
        .. (rec.price and string_format(" (they sold at %d%% of the usual price)", math_floor(rec.price * 100 + 0.5)) or "")
end
