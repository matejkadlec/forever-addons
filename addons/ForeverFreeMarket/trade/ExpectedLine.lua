local _, FM = ...

-- The Expected line of the Profit tab from your logs (FRV-1128): a day gets the result of the goods put up for sale by
-- then, whenever they sell. Until 1.272 a dot was the Realized result plus that day's own guess of what was for sale
-- (FM.ExpectedAt), so a reading that missed goods, or a guess that did not come true, made it fall although nothing was
-- lost. Now every dot but the last is worked out anew from what is known today:
--   * sold: the AH's money by then and what the logs say you held (trade/Basis.lua), so money and goods move in the
--     same moment, less what left you without a sale
--   * later: what was put up by then and sold after it, with what it really brought: the sale after the cut, less its
--     cost, less the deposits its auctions lost after that moment
--   * still: what was put up by then and is for sale now, with today's estimate (FM.ExpectedItems)
-- A unit's day is that of its first post: one that came back unsold and is posted again within WAIT_DAYS keeps it, and
-- the deposits it lost on the way count there too. The last dot stays what you have right now, the Realized result plus
-- the estimate (FM.ExpectedNow).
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
local table_sort = table.sort
local table_remove = table.remove

local TINY = 1e-6
local DAY = 86400
local GONE_AFTER = DAY -- units are gone once every reading of this long missed them
local FRESH_POST = 3 * DAY -- the first record: units of an item posted this lately may be sold with their mail not read yet
local MAIL_LATE = 2 * 3600 -- a sale's mail goes out up to this long after its auction's end (trade/Basis.lua)
local MAIL_KEPT = 33 * DAY -- the longest a sale's mail waits for you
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

-- The cancels of your auctions: who -> key -> { { t, qty }, ... } oldest first
local function Cancels(r, char, cover)
    local out = {}
    for _, ledger in ipairs(FM.Ledgers(r)) do
        for line in FM.AllEvents(ledger) do
            if line:find(",ocancel,", 1, true) then
                local f = FM.Split(line, ",")
                local mine = f[3] == "ocancel" and (char == nil and FM.LedgerHas(ledger, f[2]) or f[2] == char)
                local t, qty = mine and FM.Unstamp(f[1]), mine and FM.Dec(f[5] or "")
                if t and t >= cover and f[4] and qty and qty > 0 then
                    out[f[2]] = out[f[2]] or {}
                    local list = out[f[2]][f[4]] or {}
                    out[f[2]][f[4]] = list
                    list[#list + 1] = { t = t, qty = qty }
                end
            end
        end
    end
    for _, byKey in pairs(out) do
        for _, list in pairs(byKey) do table_sort(list, function(a, b) return a.t < b.t end) end
    end
    return out
end

-- Whether a sale was at a post's price
local function AtPrice(post, inv)
    return post.unit and math_abs(post.unit - inv.money / math_max(inv.qty, 1)) < 1
end

-- The sales the logs give no post, as post -> { { inv, n }, ... }: a commodity's mail has the minute you read it, so a sale
-- read long after its auction's end finds none that still ran (trade/Basis.lua). It is the newest post's that had ended by
-- then with units no sale took, at the sale's price
local function LateSales(intake)
    local taken, free, late = {}, {}, {}
    for _, byKey in pairs(intake.posts) do
        for _, posts in pairs(byKey) do
            for _, post in ipairs(posts) do
                free[post] = post.qty
                for _, take in ipairs(post.takes or {}) do
                    taken[take.inv] = (taken[take.inv] or 0) + take.n
                    free[post] = free[post] - take.n
                end
            end
        end
    end
    for _, inv in ipairs(intake.invoices) do
        local need = inv.kind == "seller" and inv.key and inv.qty - (taken[inv] or 0) or 0
        local posts = need > TINY and intake.posts[inv.who] and intake.posts[inv.who][inv.key]
        local sent = inv.sent or inv.t
        while posts and need > TINY do
            local best
            for _, post in ipairs(posts) do
                if post.kind == "c" and free[post] > TINY and post.ends + MAIL_LATE < sent and sent - post.ends <= MAIL_KEPT
                    and AtPrice(post, inv) and (not best or post.t > best.t) then best = post end
            end
            if not best then break end
            local n = math_min(free[best], need)
            free[best], need = free[best] - n, need - n
            late[best] = late[best] or {}
            late[best][#late[best] + 1] = { inv = inv, n = n }
        end
    end
    return late
end

-- One character's posts of one item in time order: which units each of them listed, what those brought and which are left.
-- Add(first, settled, copper, lost): units first put up at first, whose sale or lost deposit the logs book at settled; lost:
-- it is lost already, the logs only hold a cancelled auction's deposit until its end.
-- Left(first, units, ends, deposit): units no sale took, on the AH until ends (deposit: a unit's, still out) or, without
-- them, back unsold for WAIT_DAYS at most.
-- The logs give a sale to the oldest post that could still run, also to one you had cancelled by then (trade/Basis.lua): such
-- units go on with the moment they were sold (sent), so the posts that really listed them know their first day
local function Chain(posts, cancels, late, book, now, Add, Left)
    local wait = FM.EXPECTED.WAIT_DAYS * DAY
    local back = {} -- units that came back unsold: { n, first, t, sent, inv }
    -- posts that may still run, oldest first: { post, t, ends, deposit = a unit's while the end is ahead, segs, sold = units a
    -- sale took, with sent and the sale's mail inv (paid: the sale settled this post's deposit) }
    local out = {}
    local nextCancel = 1
    -- The units back since then, without those whose sale's mail came before the post made at t: no later one listed them
    local function Waiting(list, since, t)
        local keep = {}
        for _, s in ipairs(list) do
            if s.t >= since and not (t and s.sent and s.sent < t) then keep[#keep + 1] = s end
        end
        table_sort(keep, function(a, b)
            if a.first ~= b.first then return a.first < b.first end
            return a.t < b.t
        end)
        return keep
    end
    -- Whether a sale whose mail came after an auction's end was a later post's. An item's mail goes out within MAIL_LATE of
    -- the end; before that, and for a commodity, whose mail has the minute you read it, the prices tell: a post made
    -- before the mail has the sale's price (and this one, for an item, does not)
    local function OfLater(post, s, over)
        local here, there = AtPrice(post, s.inv), false
        for _, other in ipairs(posts) do
            there = there or other.t > post.t and other.t <= s.sent and AtPrice(other, s.inv)
        end
        if post.kind == "c" then return there or not here end
        return s.sent > over + MAIL_LATE or there and not here
    end
    -- n units of a post are back at t: its unsold ones, then those sold only later. An auction that ran out (over) keeps the
    -- sales that were its own
    local function Return(post, n, t, over)
        local function Back(first, u, s)
            back[#back + 1] = { n = u, first = first, t = t, sent = s.sent, inv = s.inv }
            if post.deposit and not s.paid then Add(first, post.ends, -post.deposit * u, true) end
        end
        local later, rest = {}, {}
        for _, s in ipairs(post.sold) do
            local on = s.sent > t + MINUTE and (not over or OfLater(post.post, s, t))
            local list = on and later or rest
            list[#list + 1] = s
        end
        n = TakeSegments(later, TakeSegments(post.segs, n, Back), Back)
        for _, s in ipairs(later) do rest[#rest + 1] = s end
        post.sold = rest
        return n
    end
    -- what came back by t: a cancel's units (of the oldest auctions: you cancel what was undercut), then auctions over
    local function Until(t)
        local c = cancels and cancels[nextCancel]
        while c and c.t <= t do
            local left = c.qty
            for _, p in ipairs(out) do
                if p.t <= c.t + MINUTE and p.ends > c.t then left = Return(p, left, c.t) end
            end
            nextCancel = nextCancel + 1
            c = cancels[nextCancel]
        end
        local running = {}
        for _, p in ipairs(out) do
            if p.ends <= t then Return(p, math_huge, p.ends, true) else running[#running + 1] = p end
        end
        out = running
    end
    for _, post in ipairs(posts) do
        Until(post.t + MINUTE)
        -- its units: those that came back before it, the first put up first, the rest is put up for the first time
        back = Waiting(back, post.t - wait, post.t)
        local segs, sold = {}, {}
        local fresh = TakeSegments(back, post.qty, function(first, u, s)
            local list = s.sent and sold or segs
            list[#list + 1] = { n = u, first = first, sent = s.sent, inv = s.inv }
        end)
        if fresh > TINY then segs[#segs + 1] = { n = fresh, first = post.t } end
        local deposit = (post.deposit or 0) / math_max(post.qty, 1)
        local taken = {}
        -- held: a unit's deposit the logs still held when the mail was read; ended: they had taken it off at that moment
        local function Sales(takes, held, ended)
            for _, take in ipairs(takes or {}) do
                local inv = take.inv
                local cost = (book.cost[inv] or 0) + (book.vendorCost and book.vendorCost[inv] or 0)
                local each = (inv.money - inv.cut + inv.deposit - cost) / math_max(inv.qty, 1) - held
                local function Sold(first, u)
                    Add(first, inv.t, u * each)
                    -- the logs took the deposit off at the auction's end, the mail brings it back
                    if ended then Add(first, post.ends, -deposit * u) end
                    taken[#taken + 1] = { n = u, first = first, sent = ended or inv.sent or inv.t, inv = inv, paid = true }
                end
                TakeSegments(sold, TakeSegments(segs, take.n, Sold), Sold)
            end
        end
        Sales(post.takes, deposit) -- (the logs held the post's deposit until the sale's mail brought the mail's back)
        Sales(late[post], 0, post.ends)
        local open = post.ends > now -- its deposits are settled below, or when a cancel returns the units
        for _, list in ipairs(open and {} or { segs, sold }) do
            for _, s in ipairs(list) do Add(s.first, post.ends, -deposit * s.n) end
        end
        for _, s in ipairs(taken) do sold[#sold + 1] = s end
        out[#out + 1] = { post = post, t = post.t, ends = post.ends, deposit = open and deposit or nil, segs = segs,
            sold = sold }
    end
    Until(now)
    for _, p in ipairs(out) do
        for _, s in ipairs(p.segs) do
            Add(s.first, p.ends, -p.deposit * s.n)
            Left(s.first, s.n, p.ends, p.deposit)
        end
        for _, s in ipairs(p.sold) do
            if not s.paid then Add(s.first, p.ends, -p.deposit * s.n, true) end
        end
    end
    for _, s in ipairs(Waiting(back, now - wait)) do
        if not s.sent then Left(s.first, s.n, nil) end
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
--   at[t] = { what the AH's money and the goods held come to, what was put up before t and settled after it }, for the
--   start of the range and the end of every period but the last
--   later = { { first, settled, copper }, ... }: the deposits of auctions still running, lost once they end unsold
--   left[key] = { { n, first, ends, deposit }, ... }: units no sale took, those on the AH first (deposit: a unit's, out
--   until ends), of each kind the first put up first
--   lots[key] = { { qty, unit, t, next = when the next lot of the item came }, ... }: what the logs say you hold
--   held = the goods held now, ownHeld[key] = the units of your own use among them (FM.OwnUse)
function FM.ExpectedRead(r, char, series, intake, book, owned, now)
    local results = {}
    local line = { at = {}, later = {}, left = {}, lots = {}, ownHeld = {}, held = book.HeldAt(now + 1) }
    local function Add(first, settled, copper, lost)
        local list = (lost or settled <= now) and results or line.later
        list[#list + 1] = { first, settled, copper }
    end
    local cancels, late = Cancels(r, char, intake.cover), LateSales(intake)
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
            Chain(order, cancels[who] and cancels[who][key], late, book, now, Add, function(first, n, ends, deposit)
                list[#list + 1] = { n = n, first = first, ends = ends, deposit = deposit }
            end)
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
        local after = 0
        for _, e in ipairs(results) do
            if e[1] < t and e[2] >= t then after = after + e[3] end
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
