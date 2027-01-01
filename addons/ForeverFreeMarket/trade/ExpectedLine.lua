local _, FM = ...

-- The Expected line of the Profit tab from your logs (FRV-1128): a day gets the result of the goods put up for sale by
-- then, whenever they sell. Until 1.273 a dot was the Realized result plus that day's own guess of what was for sale
-- (FM.ExpectedAt), so a reading that missed goods, or a guess that did not come true, made it fall although nothing was
-- lost. Now every dot but the last is worked out anew from what is known today:
--   * sold: the AH's money by then and what the logs say you held (trade/Basis.lua), so money and goods move in the
--     same moment, less what left you without a sale
--   * later: what was put up by then and sold after it, with what it really brought: the sale after the cut, less its
--     cost, less the deposits its auctions lost after that moment
--   * still: what was put up by then and is for sale now, with today's estimate (FM.ExpectedItems)
-- A unit's day is that of its first post: one that came back unsold and is posted again within WAIT_DAYS keeps it, and
-- the deposits it lost on the way count there too. Which post a sale was of, its price tells first (Match). The last
-- dot stays what you have right now, the Realized result plus the estimate (FM.ExpectedNow).
--
-- What left you without a sale (used up, lost) is lost once, between its arrival and the moment it was found gone:
-- evenly, a recipe, a bag or gear at once (as FM.OwnUse places your own use). Units count as gone only when every reading of
-- GONE_AFTER missed them (FM.MissingRecord), so one bad reading moves no dot of the past:
--   R.missing[id] = "t|key=units@found.units@found:least:since;..." (id: a character, "*" all of them together; numbers as
--   FM.Enc, times as FM.Stamp, "" for none): the units of the item's lots counted as gone, each batch with the moment it was
--   found gone, oldest first; least = the fewest units more that every reading since then (since) missed

local type = type
local ipairs = ipairs
local pairs = pairs
local math_abs = math.abs
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local math_huge = math.huge
local table_concat = table.concat
local table_insert = table.insert
local table_sort = table.sort
local table_remove = table.remove

local TINY = 1e-6
local DAY = 86400
local GONE_AFTER = DAY -- units are gone once every reading of this long missed them
local FRESH_POST = 3 * DAY -- the first record: units of an item posted this lately may be sold with their mail not read yet
local MAIL_LATE = 2 * 3600 -- a sale's mail goes out up to this long after its auction's end (trade/Basis.lua)
local MAIL_KEPT = 33 * DAY -- the longest a sale's mail waits for you
local MAIL_EARLY = 600 -- an expired mail's time, worked out from the days it has left, can be this much before the end
local MINUTE = 59 -- a post's and a cancel's time is their minute (FM.Stamp): what its seconds held came before its end

---------------------------------------------------------------- what is missing

-- The units of a part of a reading (FM.WorthNow's own or all) with those of its sold auctions, whose money is on its way
local function UnitsOf(part)
    local units = {}
    for key, n in pairs(part.units or {}) do units[key] = n end
    for _, sold in ipairs({ part.sold or {}, part.othersSold or {} }) do
        for _, e in ipairs(sold) do
            if e.key then units[e.key] = (units[e.key] or 0) + (e.qty or 0) end
        end
    end
    return units
end

-- The lot units a reading does not find: { [key] = units }
local function MissingNow(r, char, part)
    local book = FM.BasisBook(r, char)
    if not book then return {} end
    local _, _, gone = FM.LotsHeld(book.lots, book.Recipe, UnitsOf(part))
    return gone
end

-- The items posted within FRESH_POST before now: { [key] = true }
local function FreshPosts(r, now)
    local set = {}
    for _, ledger in ipairs(FM.Ledgers(r)) do
        local posts = type(ledger.posts) == "table" and ledger.posts or {}
        for i = #posts, 1, -1 do
            local stamp, key = tostring(posts[i]):match("^(%w+),[^,]*,([^,]+),")
            local t = stamp and FM.Unstamp(stamp)
            if t and t < now - FRESH_POST - DAY then break end -- in time order (a line a day early at most)
            if t and t >= now - FRESH_POST then set[key] = true end
        end
    end
    return set
end

-- The record of id as { [key] = { gone = { { n, found }, ... }, least, since } }, nil without one
local function ReadMissing(r, id)
    local text = type(r.missing) == "table" and r.missing[id]
    local list = type(text) == "string" and text:match("^%w+|(.*)$")
    if not list then return nil end
    local out = {}
    for key, batches, least, since in list:gmatch("([^=;]+)=([%w@%.]*):(%w*):(%w*)") do
        local e = { gone = {}, least = FM.Dec(least) or 0, since = FM.Unstamp(since) }
        for n, found in batches:gmatch("(%w+)@(%w+)") do
            n, found = FM.Dec(n), FM.Unstamp(found)
            if n and found then e.gone[#e.gone + 1] = { n = n, found = found } end
        end
        out[key] = e
    end
    return out
end

-- The first units of an item's batches of gone units, as a new list, and how many they are
local function Batches(gone, units)
    local out, n = {}, 0
    for _, b in ipairs(gone) do
        local u = math_min(b.n, units - n)
        if u > TINY then
            out[#out + 1] = { n = u, found = b.found }
            n = n + u
        end
    end
    return out, n
end

-- The record after a reading that misses the units gone ({ [key] = units }): of the units beyond those counted as gone the
-- fewest any reading missed, which are gone once GONE_AFTER has passed; units that are there again are gone no longer (the
-- ones found gone last). The first record (was = nil) takes what is missing as gone, but for the items posted lately (fresh)
local function NextMissing(was, gone, now, fresh)
    local out = {}
    for key, units in pairs(gone) do
        units = math_floor(units + 0.5)
        local e = was and was[key]
        local n = { least = 0 }
        local counted
        n.gone, counted = Batches(e and e.gone or {}, units)
        if not was and not fresh[key] and units > 0 then n.gone, counted = { { n = units, found = now } }, units end
        local more = units - counted
        if more > 0 then
            n.least, n.since = more, now
            if e and e.least > 0 and e.since then
                n.least, n.since = math_min(e.least, more), e.since
                if now - e.since >= GONE_AFTER then
                    n.gone[#n.gone + 1] = { n = n.least, found = e.since }
                    n.least, n.since = more - n.least, now
                end
            end
        end
        if n.gone[1] or n.least > 0 then out[key] = n end
    end
    return out
end

local function WriteMissing(now, missing)
    local out = {}
    for key, e in pairs(missing) do
        local batches = {}
        for i, b in ipairs(e.gone) do batches[i] = FM.Enc(b.n) .. "@" .. FM.Stamp(b.found) end
        out[#out + 1] = key .. "=" .. table_concat({ table_concat(batches, "."), FM.Enc(e.least),
            e.least > 0 and e.since and FM.Stamp(e.since) or "" }, ":")
    end
    table_sort(out)
    return FM.Stamp(now) .. "|" .. table_concat(out, ";")
end

-- A counted reading of the logged-in character (FM.RecordWorth): what it misses, of the character and of all of them
function FM.MissingRecord(r, char, now, parts)
    if not (FM.PerfIntake and parts and parts.own and parts.all) then return end
    if type(r.missing) ~= "table" then r.missing = {} end
    local fresh
    for _, scope in ipairs({ { char, char, parts.own }, { "*", nil, parts.all } }) do
        local was = ReadMissing(r, scope[1])
        if not was then fresh = fresh or FreshPosts(r, now) end
        r.missing[scope[1]] = WriteMissing(now, NextMissing(was, MissingNow(r, scope[2], scope[3]), now, fresh))
    end
end

---------------------------------------------------------------- first posts

-- Takes n units off the segments { n, first }, the list's first one first; each(first, units, segment) sees them. Returns
-- what is missing of n
local function TakeSegments(list, n, each)
    while n > TINY and list[1] do
        local s = list[1]
        local u = math_min(s.n, n)
        s.n, n = s.n - u, n - u
        each(s.first, u, s)
        if s.n <= TINY then table_remove(list, 1) end
    end
    return n
end

-- What came back unsold, by character and item, oldest first: the cancels of your auctions, who -> key -> { { t, qty, unit =
-- the price, aid }, ... }, and the mails of the expired ones, who -> key -> { { t, qty }, ... }
local function Returns(r, char, cover, nameKeys)
    local cancels, expired = {}, {}
    local function Put(out, who, key, entry)
        out[who] = out[who] or {}
        out[who][key] = out[who][key] or {}
        table_insert(out[who][key], entry)
    end
    for i, ledger in ipairs(FM.Ledgers(r)) do
        for line in FM.AllEvents(ledger) do
            local cancel = line:find(",ocancel,", 1, true)
            -- the mails of every house are in the first ledger
            if cancel or i == 1 and line:find(",mexpired,", 1, true) then
                local f = FM.Split(line, ",")
                local mine = char == nil and FM.LedgerHas(ledger, f[2]) or f[2] == char
                local t = mine and FM.Unstamp(f[1])
                if t and t >= cover and f[4] then
                    if cancel and f[3] == "ocancel" then
                        local qty = FM.Dec(f[5] or "")
                        if qty and qty > 0 then Put(cancels, f[2], f[4], { t = t, qty = qty, unit = FM.Dec(f[6] or ""), aid = f[7] }) end
                    elseif f[3] == "mexpired" then
                        -- the mail names a stack as "Light Leather (20)"
                        local name, count = f[4]:match("^(.-) %((%d+)%)$")
                        local key = FM.MailKey(nameKeys, name or f[4])
                        if key then Put(expired, f[2], key, { t = t, qty = tonumber(count) or 1 }) end
                    end
                end
            end
        end
    end
    for _, out in ipairs({ cancels, expired }) do
        for _, byKey in pairs(out) do
            for _, list in pairs(byKey) do table_sort(list, function(a, b) return a.t < b.t end) end
        end
    end
    return cancels, expired
end

-- Since when the logs have every expired mail you read: 0 while they never dropped a line, else the oldest line's time (until
-- 1.245.14 the expired mails went with the others, FM.CapEvents)
local function ExpiredSince(r)
    local kept, events = r.eventsKept, r.events
    if not (type(kept) == "table" and kept[1]) and #(type(events) == "table" and events or {}) < FM.LIMITS.eventsMax then return 0 end
    local line = FM.AllEvents(r)()
    return FM.Unstamp(tostring(line):match("^(%w+),") or "") or math_huge
end

-- The sales by character and item, the first sent first: who -> key -> invoices
local function SalesOf(intake)
    local out = {}
    for _, inv in ipairs(intake.invoices) do
        if inv.kind == "seller" and inv.key then
            out[inv.who] = out[inv.who] or {}
            local list = out[inv.who][inv.key] or {}
            out[inv.who][inv.key] = list
            list[#list + 1] = inv
        end
    end
    for _, byKey in pairs(out) do
        for _, list in pairs(byKey) do
            table_sort(list, function(a, b) return (a.sent or a.t) < (b.sent or b.t) end)
        end
    end
    return out
end

-- Which of one character's posts of an item (in time order) each cancel and each sale was of: post -> { { n, t }, ... } and
-- post -> { { n, inv }, ... }. The logs' own book gives a sale to the oldest post that could still run (trade/Basis.lua);
-- here the price tells first:
--   * a cancel: the post of its auction, else one that ran at its price, else any that ran
--   * an expired mail: its units came back from the post that ended nearest to it, no sale takes them. The mail names no
--     auction and its time is not exact: the mails that fit one post alone go first, and of several posts one that a sale at
--     its price needs comes after the others
--   * a sale: the oldest post at its price that could still run when the mail went out; else (a bid) the oldest that could
--     still run. A commodity's mail has the minute you read it, so first comes the newest post at its price that had ended and
--     whose goods did not come back; where the logs no longer tell what came back (ended before since, ExpiredSince) it comes
--     after the ones that could still run
local function Match(posts, sales, cancels, expired, since)
    local free, back, sold = {}, {}, {}
    for _, post in ipairs(posts) do free[post] = post.qty end
    for _, c in ipairs(cancels or {}) do
        local left = c.qty
        for pass = 1, 3 do
            for _, post in ipairs(posts) do
                if left > TINY and free[post] > TINY and post.t <= c.t + MINUTE and post.ends > c.t
                    and (pass == 3 or pass == 2 and post.unit == c.unit or pass == 1 and c.aid ~= "" and post.aid == c.aid) then
                    local n = math_min(free[post], left)
                    free[post], left = free[post] - n, left - n
                    back[post] = back[post] or {}
                    back[post][#back[post] + 1] = { n = n, t = c.t }
                end
            end
        end
    end
    -- The sales take their units off units ({ [post] = n }); each(post, n, inv) sees them. only = a price: just the sales at
    -- it, without the last pass. Returns the units of the sales that found no post and those they took of posts over by over
    local function Sell(units, each, only, over)
        local unmet, old = 0, 0
        for _, inv in ipairs(sales or {}) do
            local unit = inv.money / math_max(inv.qty, 1)
            local left, sent = (not only or math_abs(only - unit) < 1) and inv.qty or 0, inv.sent or inv.t
            for pass = 1, left > 0 and (only and 3 or 4) or 0 do
                local from, to, step = 1, #posts, 1
                if pass == 1 or pass == 3 then from, to, step = #posts, 1, -1 end
                for i = from, to, step do
                    local post = posts[i]
                    if left > TINY and units[post] > TINY and post.t <= sent then
                        local runs = post.ends + MAIL_LATE >= sent
                        local priced = post.unit and math_abs(post.unit - unit) < 1
                        local ended = priced and post.kind == "c" and post.ends < sent and sent - post.ends <= MAIL_KEPT
                        if pass == 1 and ended and post.ends >= since or pass == 2 and runs and priced or pass == 3 and ended
                            or pass == 4 and runs then
                            local n = math_min(units[post], left)
                            units[post], left = units[post] - n, left - n
                            if over and post.ends <= over then old = old + n end
                            if each then each(post, n, inv) end
                        end
                    end
                end
            end
            unmet = unmet + left
        end
        return unmet, old
    end
    -- How much the sales at the post's price need n units of it: 2 = without them one finds no goods, 1 = one has to go to an
    -- auction that ran on after the expired mail of t, 0 = not at all
    local function Need(post, n, t)
        if not post.unit then return 0 end
        local with, without = {}, {}
        for p, u in pairs(free) do with[p], without[p] = u, u end
        without[post] = without[post] - n
        local unmet, old = Sell(with, nil, post.unit, t + MAIL_EARLY)
        local unmet2, old2 = Sell(without, nil, post.unit, t + MAIL_EARLY)
        return unmet2 > unmet + TINY and 2 or old2 < old - TINY and 1 or 0
    end
    -- The units of an expired mail leave the post it fits best; alone: only when it fits no other. Returns the units left over
    local function ComeBack(x, left, alone)
        while left > TINY do
            local near = {}
            for _, post in ipairs(posts) do
                if free[post] > TINY and x.t >= post.ends - MAIL_EARLY and x.t <= post.ends + MAIL_LATE then near[#near + 1] = post end
            end
            if not near[1] or alone and near[2] then break end
            local best, bestGap = near[1], math_huge
            for _, post in ipairs(near[2] and near or {}) do
                -- a post with all the units comes first, then the one the sales need the least, then the nearest end
                local gap = math_abs(x.t - post.ends) + (free[post] < left and 8 * MAIL_LATE or 0)
                    + 2 * MAIL_LATE * Need(post, math_min(free[post], left), x.t)
                if gap < bestGap then best, bestGap = post, gap end
            end
            local n = math_min(free[best], left)
            free[best], left = free[best] - n, left - n
        end
        return left
    end
    local rest = {}
    for i, x in ipairs(expired or {}) do rest[i] = ComeBack(x, x.qty, true) end
    for i, x in ipairs(expired or {}) do ComeBack(x, rest[i]) end
    Sell(free, function(post, n, inv)
        sold[post] = sold[post] or {}
        sold[post][#sold[post] + 1] = { n = n, inv = inv }
    end)
    return back, sold
end

-- One character's posts of one item in time order: which units each of them listed, what those brought and which are left.
-- Result(first, copper, t): what units first put up at first brought or lost, at t for the deposit of an auction that still
-- runs (without t: it is so already).
-- Booked(t, copper): what the logs' own book (HeldAt, the AH's money) counts of it, at t. It takes a sale's deposit off the
-- post it gave the sale to, which can be another one than Match's: so the two are added up apart, never post by post.
-- Left(first, units, ends, deposit): units no sale took, on the AH until ends (deposit: a unit's, still out) or, without
-- them, back unsold for WAIT_DAYS at most.
local function Chain(posts, sales, cancels, expired, since, book, now, Result, Booked, Left)
    local wait = FM.EXPECTED.WAIT_DAYS * DAY
    local back, sold = Match(posts, sales, cancels, expired, since)
    local coming = {} -- units that come back unsold: { n, first, t = when, ends, deposit = of an auction that still runs }
    for _, post in ipairs(posts) do
        -- its units: those that came back before it, the first put up first, the rest is put up for the first time
        local ready, later = {}, {}
        for _, s in ipairs(coming) do
            if s.t > post.t + MINUTE then later[#later + 1] = s elseif s.t >= post.t - wait then ready[#ready + 1] = s end
        end
        if ready[2] then
            table_sort(ready, function(a, b)
                if a.first ~= b.first then return a.first < b.first end
                return a.t < b.t
            end)
        end
        local segs = {}
        local fresh = TakeSegments(ready, post.qty, function(first, u) segs[#segs + 1] = { n = u, first = first } end)
        if fresh > TINY then segs[#segs + 1] = { n = fresh, first = post.t } end
        for _, s in ipairs(ready) do later[#later + 1] = s end
        coming = later
        -- when the logs' book takes the post's deposits off: at the mails of the sales it gave to it, the rest at its end
        local deposit = (post.deposit or 0) / math_max(post.qty, 1)
        local rest = post.qty
        for _, take in ipairs(post.takes or {}) do
            Booked(take.inv.t, -deposit * take.n)
            rest = rest - take.n
        end
        Booked(post.ends, -deposit * rest)
        for _, sale in ipairs(sold[post] or {}) do
            local inv = sale.inv
            local cost = (book.cost[inv] or 0) + (book.vendorCost and book.vendorCost[inv] or 0)
            local each = (inv.money - inv.cut + inv.deposit - cost) / math_max(inv.qty, 1)
            TakeSegments(segs, sale.n, function(first, u)
                Result(first, u * (each - deposit))
                Booked(inv.t, u * each)
            end)
        end
        for _, c in ipairs(back[post] or {}) do
            TakeSegments(segs, c.n, function(first, u)
                Result(first, -deposit * u)
                coming[#coming + 1] = { n = u, first = first, t = c.t }
            end)
        end
        local runs = post.ends > now
        for _, s in ipairs(segs) do
            Result(s.first, -deposit * s.n, runs and post.ends or nil)
            coming[#coming + 1] = { n = s.n, first = s.first, t = post.ends, ends = runs and post.ends or nil,
                deposit = runs and deposit or nil }
        end
    end
    for _, s in ipairs(coming) do
        if s.t >= now - wait then Left(s.first, s.n, s.ends, s.deposit) end
    end
end

-- When lots of each item came, oldest first
local function Arrivals(r, char, intake)
    local out = {}
    local function Came(key, t)
        if not key then return end
        out[key] = out[key] or {}
        out[key][#out[key] + 1] = t
    end
    for _, b in ipairs(intake.buys) do Came(b.key, b.t) end
    for _, inv in ipairs(intake.invoices) do
        if inv.won then Came(inv.key, inv.t) end
    end
    for _, line in ipairs(type(r.crafts) == "table" and r.crafts or {}) do
        local c = FM.ParseCraft and FM.ParseCraft(line)
        if c and c.units > 0 and c.t >= intake.cover and (char == nil or c.char == char) then Came(c.key, c.t) end
    end
    for _, list in pairs(out) do table_sort(list) end
    return out
end

-- What the logs tell a series for its Expected line, once when it is made (trade/Performance.lua Build; intake, book and
-- owned are its own): sums only, since a series is kept and the logs' lists are large:
--   at[t] = { what the AH's money and the goods held come to, what was put up before t and is not in that yet }, for the
--   start of the range and the end of every period but the last
--   later = { { first, ends, copper }, ... }: the deposits of auctions still running, lost once they end unsold
--   left[key] = { { n, first, ends, deposit }, ... }: units no sale took, those on the AH first (deposit: a unit's, out
--   until ends), of each kind the first put up first
--   lots[key] = { { qty, unit, t, next = when the next lot of the item came }, ... }: what the logs say you hold
--   held = the goods held now, ownHeld[key] = the units of your own use among them (FM.OwnUse)
function FM.ExpectedRead(r, char, series, intake, book, owned, now)
    local results, booked = {}, {}
    local line = { at = {}, later = {}, left = {}, lots = {}, ownHeld = {}, held = book.HeldAt(now + 1) }
    local function Result(first, copper, t)
        if t then
            line.later[#line.later + 1] = { first, t, copper }
        else
            results[#results + 1] = { first, copper }
        end
    end
    local function Booked(t, copper) booked[#booked + 1] = { t, copper } end
    local cancels, expired = Returns(r, char, intake.cover, intake.nameKeys)
    local sales, since = SalesOf(intake), ExpiredSince(r)
    for who, byKey in pairs(intake.posts) do
        for key, posts in pairs(byKey) do
            local order = {}
            for i, post in ipairs(posts) do order[i] = { post = post, i = i } end
            -- a neutral Auction House's posts stand after your faction's (FM.PerfIntake)
            table_sort(order, function(a, b)
                if a.post.t ~= b.post.t then return a.post.t < b.post.t end
                return a.i < b.i
            end)
            for i, e in ipairs(order) do order[i] = e.post end
            local list = line.left[key] or {}
            local function Left(first, n, ends, deposit)
                list[#list + 1] = { n = n, first = first, ends = ends, deposit = deposit }
            end
            Chain(order, sales[who] and sales[who][key], cancels[who] and cancels[who][key], expired[who] and expired[who][key],
                since, book, now, Result, Booked, Left)
            if list[1] then line.left[key] = list end
        end
    end
    for _, list in pairs(line.left) do
        table_sort(list, function(a, b)
            if (a.ends ~= nil) ~= (b.ends ~= nil) then return a.ends ~= nil end
            return a.first < b.first
        end)
    end
    local arrivals = Arrivals(r, char, intake)
    for key, list in pairs(book.lots or {}) do
        local copy = {}
        for i, lot in ipairs(list) do
            copy[i] = { qty = lot.qty, unit = lot.unit, t = lot.t }
            for _, t in ipairs(arrivals[key] or {}) do
                if t > lot.t then
                    copy[i].next = t
                    break
                end
            end
        end
        line.lots[key] = copy
    end
    for _, o in ipairs(owned) do line.ownHeld[o.e.key] = (line.ownHeld[o.e.key] or 0) + o.e.held * o.share end
    local function At(t)
        -- all that was put up before t came to, less what the book counts of it by then
        local after = 0
        for _, e in ipairs(results) do
            if e[1] < t then after = after + e[2] end
        end
        for _, e in ipairs(booked) do
            if e[1] < t then after = after - e[2] end
        end
        line.at[t] = { FM.PerfFlowAt(series.flows, t) + book.HeldAt(t), after }
    end
    At(series.periods[1].from)
    for i = 1, #series.periods - 1 do At(series.periods[i].to) end
    return line
end

---------------------------------------------------------------- the line

-- The lots without the units that are gone, and those units' losses: { [key] = lots }, { { from, to, value }, ... }.
-- missing = { [key] = { { n, found }, ... } }, nil: none
local function Lost(r, char, line, missing, now)
    local lots, lost = {}, {}
    local baseT = FM.HeldBase and FM.HeldBase(r, char or "*") or 0
    for key, list in pairs(line.lots) do
        local copy = {}
        for i, lot in ipairs(list) do copy[i] = { qty = lot.qty, unit = lot.unit, t = lot.t, next = lot.next } end
        lots[key] = copy
        if missing and missing[key] then
            local kind = FM.OwnUseKind and FM.OwnUseKind(key)
            local once = kind == "learn" or kind == "wear"
            for _, batch in ipairs(missing[key]) do
                FM.LotTake(copy, batch.n, { piece = function(lot, q)
                    -- the first reading of what you held found them (it took those it did not find): they left after it
                    local from = math_max(lot.t, baseT)
                    local to = math_min(batch.found, lot.next or now)
                    lost[#lost + 1] = { from = from, to = once and from or math_max(from, to), value = q * lot.unit }
                end })
            end
        end
    end
    return lots, lost
end

-- The units of the series' lots that are gone: those of the record (without one yet, those the reading of right now
-- misses, as the first record takes them); nil when neither tells. Your own use (FM.OwnUse) left the series' lots already,
-- what you still hold of it with it
local function Missing(r, series, part, now)
    local char, line = series.char, series.line
    local record = ReadMissing(r, char or "*")
    if not record and part then record = NextMissing(nil, MissingNow(r, char, part), now, FreshPosts(r, now)) end
    local full = record and FM.BasisBook(r, char)
    if not full then return nil end
    local out = {}
    for key, e in pairs(record) do
        local units = FM.LotUnits(line.lots[key])
        local _, gone = Batches(e.gone, math_huge)
        if gone > 0 and units > 0 then
            local have = FM.LotUnits(full.lots[key]) - gone - (line.ownHeld[key] or 0)
            out[key] = Batches(e.gone, math_min(gone, units - math_max(0, have)))
        end
    end
    return out
end

-- What is for sale now with its estimate: { { key, units, gain }, ... }. A character you are not logged in with has only the sum
-- of its last saved day: it goes to its units on the AH and back from it by what they cost
local function ForSale(series, ignoreOwn, left, lots, gain)
    local items = series.live and FM.ExpectedItems(series.all, ignoreOwn, series.liveParts)
    if items then return items end
    local sum = 0
    items = {}
    for key, list in pairs(left) do
        local units = 0
        for _, s in ipairs(list) do units = units + s.n end
        units = math_min(units, FM.LotUnits(lots[key]))
        if units > TINY then
            local value = FM.LotCost(lots[key], units)
            items[#items + 1] = { key = key, units = units, value = value }
            sum = sum + value
        end
    end
    for _, item in ipairs(items) do item.gain = sum > 0 and gain * item.value / sum or 0 end
    return items
end

-- The past of the Expected line of a series (FM.PerfSeries): At(t) -> sold, later, still = the Realized result since the
-- start of tracking as the logs tell it at t (the range's start or a period's end), what was put up before t and sold
-- after it, and the estimate of what was put up before t and is still for sale; Units(from, to) = the units first put
-- up in that span that are for sale now. gain = what is for sale now should bring; nil for a series without its logs
function FM.ExpectedPast(series, ignoreOwn, gain, now)
    local line = series.line
    if not line then return nil end
    local r, char = FM.R(), series.char
    local parts = series.live and series.liveParts
    local part = parts and (series.all and parts.all or parts.own) or nil
    -- a character no reading counted yet: the Realized result goes by the logs, nothing is known to be gone
    local held = series.heldNow or line.held
    local missing = series.heldNow and Missing(r, series, part, now) or nil
    local lots, lost = Lost(r, char, line, missing, now)
    if not missing and line.held > held then
        -- no reading tells which units are gone: what the last one held less than the logs, evenly
        lost[1] = { from = series.since or now, to = now, value = line.held - held }
    end
    -- the units left, in lists of our own: the sold auctions whose mail is not read yet take theirs first, then the estimate
    local left = {}
    for key, list in pairs(line.left) do
        left[key] = {}
        for i, s in ipairs(list) do
            left[key][i] = { n = s.n, first = s.first, out = s.ends and s.ends > now and s.deposit or 0 }
        end
    end
    local later, still = {}, {}
    for _, sold in ipairs(part and { part.sold or {}, part.othersSold or {} } or {}) do
        for _, e in ipairs(sold) do
            if e.key and (e.qty or 0) > 0 then
                local each = ((e.money or 0) - (lots[e.key] and FM.LotTake(lots[e.key], e.qty) or 0)) / e.qty
                -- the money has the deposit in it, which the logs hold until the auction's end
                TakeSegments(left[e.key] or {}, e.qty, function(first, u, s)
                    later[#later + 1] = { first, u * (each - s.out) }
                end)
            end
        end
    end
    for _, item in ipairs(ForSale(series, ignoreOwn, left, lots, gain)) do
        TakeSegments(left[item.key] or {}, item.units, function(first, u)
            still[#still + 1] = { first, item.gain * u / item.units, u }
        end)
    end
    -- the Realized result counts no step between readings that saw different things: the line keeps that distance, so it
    -- ends where the Realized result does
    local realized = (series.before or 0) + (series.periods[#series.periods].value or 0)
    local off = realized - FM.PerfFlowAt(series.flows, now + 1) - held
    local out = {}
    function out.At(t)
        local sold, after, estimate = off + line.at[t][1], line.at[t][2], 0
        for _, l in ipairs(lost) do
            if l.from < t then
                sold = sold - l.value * (l.to > l.from and math_min(1, (t - l.from) / (l.to - l.from)) or 1)
            end
        end
        for _, e in ipairs(line.later) do
            if e[1] < t and e[2] >= t and e[2] <= now then after = after + e[3] end
        end
        for _, e in ipairs(later) do
            if e[1] < t then after = after + e[2] end
        end
        for _, e in ipairs(still) do
            if e[1] < t then estimate = estimate + e[2] end
        end
        return sold, after, estimate
    end
    function out.Units(from, to)
        local n = 0
        for _, e in ipairs(still) do
            if e[1] >= from and e[1] < to then n = n + e[3] end
        end
        return math_floor(n + 0.5)
    end
    return out
end
