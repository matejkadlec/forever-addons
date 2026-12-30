local _, FM = ...

-- Your own listings and what each of them sold (FRV-103): the record the Picks batch takes "proven" from
-- (trade/picks/). One listing = one line of R.posts (kind i: n single auctions at one buyout; kind c: one auction
-- of n units), its outcome from your sale mails (R.invoices), your auctions' events (osold / opart / ocancel / ogone,
-- FRV-109) and the expiry mails (mexpired). The rules are the analysis' behind the formula (FRV-111, FRV-115: what
-- each post sold, measured on the saved data; the formula's page, named in trade/picks/Base.lua):
--   * item post: sold = the larger of its sale mails (1 unit at the post's unit price, sent within 15 minutes of
--     its life, each mail once, posts in time order) and the distinct auctions with an osold of the item at that
--     buyout whose (prev, t] overlaps its life. A sale's moment is its mail's, else the middle of (prev, t]. An ogone
--     is a sale only through its mail. An ocancel takes its piece out of it; the others run on (FRV-1170: until 1.241.1 the
--     whole post ended at the last cancel). It ends early once no unit is left; what is left after its end expired
--   * commodity post (its events by auction ID), in this order: an ocancel (sold = n - its units, the listing ends
--     then), an expiry mail sent within 25 minutes of its end (each mail once: sold = n - count; whose it is: ExpiryMails,
--     FRV-915), an ogone (sold = n - its units); none of them and the post is over: sold out; still running: the larger of the
--     sales its lists saw (its opart units and its sold rows, osold marked "s", each row once, FRV-826) and its purchase
--     entries, and sold out once those are all its units. Over = its character's auction list was read after its end (the last look
--     at your auctions, as the analysis counts "now" of your own data): before that read a commodity post that ended
--     while you were away is still taken as running, never as sold out (purchase entry: an osold without "s" of 1 unit, or
--     whose buyout is not the unit price: the purchase's total; one of more units at the unit price is the list's mark
--     of a running auction, no sale). What the lists saw and purchase entries happened in the middle of (prev, t]
--   * units sold without a known moment spread evenly over the listing's life
--   * the AH's word that an auction sold (R.events nsold, FRV-51; FRV-638) is its sale from that moment on, without
--     waiting for the next look at your auctions: of an auction the newest list still shows running with one unit, or
--     the first auction of an item posted since that list. A commodity auction with more units tells no amount: the list
--     or the mail has to
--   * an auction merely gone from a list before it could run out (an osold without "s" the AH said nothing of) sold, or you
--     cancelled it while Forever Free Market did not run (FRV-1157): its sale mail decides (GoneEarly). With it: sold.
--     Without it once a complete look into that character's mailbox (R.mailboxFull) came MAIL_LATE after the line: it came
--     back, a cancel in the middle of (prev, t] (of a commodity's units, those no mail tells of). Until then it counts as
--     sold, and its batch waits (R.batches, below)
-- An ocancel is a cancel of yours since FRV-826: until 1.215.0 every sale and expiry while you were online was logged as
-- one as well, so most posts counted as cancelled; FM.RepairCancels (scan/Ledger.lua) mended those lines
-- The rules stay as they are after FRV-108 and FRV-109: they cost nothing when the lines are right. As the Profit tab
-- and Picks' pace before 1.40 (FRV-109): an osold line without "s" (an auction that was merely gone from a list) of an
-- auction that is in its character's newest list after all, with more units than were posted, is no sale (a list
-- that came back incomplete)
-- All times are minutes since FM.EPOCH

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local table_sort = table.sort

local DURATION_HOURS = { ["1"] = 2, ["2"] = 8, ["3"] = 24 } -- Blizzard's duration menu on Forever (scan/Ledger.lua)
local WINDOW = 72 * 60       -- the record: your posts of the last 72 hours
local LONGEST = 24 * 60      -- a 24h listing: posts this much before the window still run inside it
local SLACK = 15             -- the clocks of mail stamps and list reads against the post's own
local EXPIRY_SLACK = 25      -- an expiry mail of a commodity post goes out this close to the post's end
local PROVEN_HOURS = 8 * 60  -- "proven": what your listings sold within 8 hours of a post of yours
local GAP = 15               -- nothing of yours listed for this long inside that time: your units ran out
local SAME_MAIL = 2          -- a sold row's line written again: its mail goes out this close to the first one's (scan/Worth.lua)
local ROW_LIFE = 60          -- without its mail time: a sold row stays listed this long at most
local MAIL_LATE = 130        -- a sale's mail is sent at most this long after the sale (trade/Units.lua, FRV-1010)
local PACE_COVER = 120       -- your own pace counts at least these listed minutes, as a market's rate (trade/calc/)

FM.LISTINGS_WINDOW = WINDOW

-- "Cured Thick Hide (23)" -> "Cured Thick Hide", 23; "Insignia Cap" -> "Insignia Cap", nil
local function SplitCount(name)
    local base, count = name:match("^(.-) %((%d+)%)$")
    if base then return base, tonumber(count) end
    return name, nil
end

local function Mid(e)
    return ((e.prev or e.t) + e.t) / 2
end

-- The pieces of an item post that were cancelled by minute t (FRV-1170)
local function CancelledBefore(L, t)
    local n = 0
    for _, m in ipairs(L.cancels or {}) do
        if m <= t then n = n + 1 end
    end
    return n
end

-- Units of a listing sold by minute t: the known moments, the rest spread evenly over its life
local function SoldBefore(L, t)
    if t <= L.t then return 0 end
    if t >= L.finish then return L.sold end
    local known, done = 0, 0
    for _, m in ipairs(L.times) do
        known = known + m[2]
        if m[1] <= t then done = done + m[2] end
    end
    local rest = L.sold - known
    if rest > 0 then done = done + rest * (t - L.t) / math_max(1, L.finish - L.t) end
    return done
end

-- A commodity auction's purchase entry: one purchase, its buyout the purchase's total
local function RealSale(e, unit)
    return e.kind == "osold" and not e.shown and (e.qty == 1 or e.buyout ~= unit)
end

-- Whether a sold row's line tells of a sale an earlier line of its auction told already: a list that lacked the row was
-- followed by one that has it (the same units, price and nth and a mail time within SAME_MAIL, as scan/Worth.lua's
-- Repeats); rows = the lines counted so far, by their units, price and nth
local function RowAgain(rows, e)
    local id = e.qty .. ":" .. e.buyout .. ":" .. (e.nth or "")
    rows[id] = rows[id] or {}
    for _, was in ipairs(rows[id]) do
        if was.mail and e.mail then
            if math.abs(was.mail - e.mail) <= SAME_MAIL then return true end
        elseif e.t <= was.t + ROW_LIFE then
            return true
        end
    end
    table.insert(rows[id], e)
    return false
end

-- Gives every sale its mails: a mail one took before moves on to another of that one's when this one has no other left, so
-- as many units as can be have a mail, those of the first sales first. sales = { { from, to, left }, ... } (when their mail
-- can have been sent, units without one), mails = { { t, left }, ... }
local function GiveMails(sales, mails)
    local function Find(sale, units, tried)
        for _, m in ipairs(mails) do
            if not tried[m] and sale.from <= m.t and m.t <= sale.to then
                tried[m] = true
                local got = math_min(units, m.left)
                if got > 0 then
                    m.left = m.left - got
                else
                    for _, had in ipairs(m.given) do
                        got = had.units > 0 and Find(had.sale, math_min(units, had.units), tried) or 0
                        if got > 0 then
                            had.units = had.units - got
                            break
                        end
                    end
                end
                if got > 0 then
                    table.insert(m.given, { sale = sale, units = got })
                    return got
                end
            end
        end
        return 0
    end
    for _, m in ipairs(mails) do m.given = {} end
    for _, sale in ipairs(sales) do
        while sale.left > 0 do
            local got = Find(sale, sale.left, {})
            if got == 0 then break end
            sale.left = sale.left - got
        end
    end
end

-- The auctions merely gone from a list before they could run out (FRV-1157), judged by their sale mails: marks the last
-- line of one that came back with back = its units without a mail, and of one that cannot be told yet with waits. The
-- mails go to the sales the lists and the AH's word are sure of as well, first to those whose mail had to be there
-- (postOf[aid] = its post; words[aid] = when the AH said it sold; up[aid] = the newest list shows it running; looked =
-- each character's last complete look into the mailbox; short = the minute of a newest list that came incomplete; named =
-- the keys whose name is known: no mail can be found for another one)
local function GoneEarly(byAid, sales, postOf, words, up, looked, short, named)
    local groups = {}
    local function Sale(e, units, from, to, weak)
        local id = e.char .. "," .. e.key .. "," .. e.buyout
        local look = looked[e.char]
        groups[id] = groups[id] or { char = e.char, key = e.key, unit = e.buyout }
        table.insert(groups[id], { e = e, i = e.i, left = units, from = from - SLACK, to = to, weak = weak,
            due = look ~= nil and look >= to })
    end
    for aid, list in pairs(byAid) do
        local post, word, rows, last = postOf[aid], words[aid], {}, nil
        local stack = post and post.n > 1 and post.kind == "c"
        for _, e in ipairs(list) do
            local prev = e.prev or e.t - MAIL_LATE
            if e.shown or e.kind == "opart" then
                last = nil
                if e.kind == "opart" then
                    Sale(e, e.qty, prev, e.t + MAIL_LATE)
                elseif not RowAgain(rows, e) then
                    Sale(e, e.qty, e.mail and math_max(prev, e.mail - ROW_LIFE) or prev, (e.mail or e.t + ROW_LIFE) + SLACK)
                end
            elseif e.kind ~= "osold" then
                last = nil -- cancelled or ended after all
            elseif stack and e.qty > 1 and e.buyout ~= post.unit then
                Sale(e, e.qty, prev, e.t + MAIL_LATE) -- a purchase's entry
            else
                last = e
            end
        end
        if last and not up[aid] then
            if word and not stack and last.qty == 1 then
                Sale(last, 1, word, word + MAIL_LATE)
            else
                Sale(last, last.qty, last.prev or last.t - MAIL_LATE, last.t + MAIL_LATE, true)
            end
        end
    end
    for _, group in pairs(groups) do
        local mails = {}
        for _, s in ipairs(sales[group.key] or {}) do
            if s.char == group.char and math.abs(s.total - s.qty * group.unit) <= 0.5 then
                mails[#mails + 1] = { t = s.t, left = s.qty }
            end
        end
        table_sort(group, function(a, b)
            if a.due ~= b.due then return a.due end
            if a.weak ~= b.weak then return not a.weak end
            if a.to ~= b.to then return a.to < b.to end
            return a.i < b.i
        end)
        GiveMails(group, mails)
        for _, sale in ipairs(group) do
            if sale.weak and sale.left > 0 then
                local cut = short[group.char]
                if sale.due and named[group.key] and not (cut and math.abs(cut - sale.e.t) <= 1) then
                    sale.e.back = sale.left
                else
                    sale.e.waits = true
                end
            end
        end
    end
end

-- The item posts: their sale mails first (posts in time order, each mail once), then sold auctions beyond them,
-- then cancels and what came back of those gone early (GoneEarly); what is left expired once the post is over
local function ItemOutcomes(posts, sales, events, now)
    local mailUsed = {}
    for _, L in ipairs(posts) do
        if L.kind == "i" then
            for j, s in ipairs(sales[L.key] or {}) do
                if L.sold >= L.n then break end
                if not mailUsed[s] and s.qty == 1 and math.abs(s.total - L.unit) <= 0.5
                    and s.t >= L.t - SLACK and s.t <= L.finish + SLACK then
                    mailUsed[s] = true
                    L.sold = L.sold + 1
                    L.times[#L.times + 1] = { s.t, 1 }
                end
            end
        end
    end
    local aidUsed, back, wait = {}, {}, {}
    for _, list in pairs(events) do
        for _, e in ipairs(list) do
            if e.back then back[e.aid] = true elseif e.waits then wait[e.aid] = true end
        end
    end
    for _, L in ipairs(posts) do
        if L.kind == "i" then
            local soldList, cancels, seen, waits = {}, {}, {}, false
            for _, e in ipairs(events[L.key] or {}) do
                if e.aid and not aidUsed[e.aid] and e.buyout == L.unit and e.t >= L.t - SLACK
                    and (e.prev or e.t) <= L.finish + SLACK then
                    if e.kind == "ocancel" or e.back then
                        cancels[#cancels + 1] = e
                    elseif e.kind == "osold" and not back[e.aid] and not seen[e.aid] and #soldList < L.n then
                        seen[e.aid] = true
                        soldList[#soldList + 1] = e
                        waits = waits or wait[e.aid]
                    end
                end
            end
            for _, e in ipairs(soldList) do aidUsed[e.aid] = true end
            local extra = #soldList - L.sold
            if extra > 0 then
                -- sold auctions whose mail was not read yet: the sale happened between the two list reads
                for i = #soldList - extra + 1, #soldList do L.times[#L.times + 1] = { Mid(soldList[i]), 1 } end
                L.sold = L.sold + extra
                L.waits = waits or nil
            end
            local rest = L.n - L.sold
            local cancelAids, last = {}, nil
            for _, e in ipairs(cancels) do
                if not cancelAids[e.aid] and rest > 0 then
                    cancelAids[e.aid] = true
                    aidUsed[e.aid] = true
                    L.cancelled = L.cancelled + 1
                    rest = rest - 1
                    local at = e.back and Mid(e) or e.t
                    L.cancels = L.cancels or {}
                    table.insert(L.cancels, at)
                    last = math_max(last or at, at)
                end
            end
            if last and rest <= 0 then
                -- the last unit was cancelled, came back or was sold then; with units left the post runs on (FRV-1170)
                for _, m in ipairs(L.times) do last = math_max(last, m[1]) end
                L.finish = math_min(L.finish, last)
            end
            if rest > 0 then
                if now < L.finish then L.open = true else L.expired = rest end
            end
        end
    end
end

-- What a commodity post's own lines tell: parts (what the lists saw sell) and buys (purchase entries) with their units, its
-- cancel, its gone line and the line of one that came back (GoneEarly)
local function OwnLines(L, evs)
    local own, rows = { parts = {}, buys = {}, partSum = 0, buySum = 0 }, {}
    for _, e in ipairs(evs) do
        if e.back then
            own.back = e
        elseif e.kind == "opart" or (e.kind == "osold" and e.shown and not RowAgain(rows, e)) then
            table.insert(own.parts, e)
            own.partSum = own.partSum + e.qty
        elseif RealSale(e, L.unit) then
            table.insert(own.buys, e)
            own.buySum = own.buySum + e.qty
        elseif e.kind == "ocancel" and not own.cancel then
            own.cancel = e
        end
        if e.waits then L.waits = true end
        if e.kind == "ogone" or e.kind == "oexpire" then own.gone = e end
    end
    return own
end

-- The expiry mail of each commodity post's end, { [post] = mail }, each mail once: it names the item and a count, never the
-- auction, so it goes only to a post of its character whose own lines leave that many units unsold, the nearest one within
-- EXPIRY_SLACK of the post's end. The posts whose own gone line has the same count choose first, then the others, each in
-- time order (FRV-915: until 1.245.17 the earliest post of the item took it, also a sold out one or another character's)
local function ExpiryMails(posts, lines, expiries)
    local mailOf, used = {}, {}
    for _, sameCount in ipairs({ true, false }) do
        for _, L in ipairs(posts) do
            local own = lines[L]
            if own and not (own.cancel or own.back or mailOf[L]) then
                local best, gap
                for _, m in ipairs(expiries[L.key] or {}) do
                    if not used[m] and m.char == L.char and m.qty <= L.n - own.partSum
                        and (not sameCount or own.gone and own.gone.qty == m.qty) then
                        local d = math.abs(m.t - L.finish)
                        if d <= EXPIRY_SLACK and (not gap or d < gap) then best, gap = m, d end
                    end
                end
                if best then mailOf[L], used[best] = best, true end
            end
        end
    end
    return mailOf
end

-- The commodity posts, each by its auction's events; looked[char] = the minute its auction list was last read
local function CommodityOutcomes(posts, byAid, expiries, looked)
    local lines = {}
    for _, L in ipairs(posts) do
        if L.kind == "c" then lines[L] = OwnLines(L, L.aid and byAid[L.aid] or {}) end
    end
    local mailOf = ExpiryMails(posts, lines, expiries)
    for _, L in ipairs(posts) do
        local own = lines[L]
        if own then
            local cancel, back, gone, partSum, buySum = own.cancel, own.back, own.gone, own.partSum, own.buySum
            local returned
            if cancel then
                returned = math_min(L.n, cancel.qty)
                L.cancelled = returned
                L.finish = cancel.t
            elseif back then
                -- gone early, and these units have no sale mail: they came back
                returned = math_min(L.n, back.back)
                L.cancelled = returned
                L.finish = math_min(L.finish, Mid(back))
            elseif mailOf[L] then
                returned = mailOf[L].qty -- the expiry mail of the post's end: its count is exact
                L.expired = returned
            elseif gone then
                returned = math_min(L.n, gone.qty)
                L.expired = returned
            end
            if returned then
                L.sold = L.n - returned
            elseif (looked[L.char] or -math.huge) < L.finish then
                -- running, or over by the clock while no list of yours was read since: what is known to have sold
                L.sold = math_min(L.n, math_max(partSum, buySum))
                if L.sold < L.n then L.open = true end
            else
                L.sold = L.n
            end
            local left = L.sold
            for _, e in ipairs(partSum >= buySum and own.parts or own.buys) do
                local q = math_min(e.qty, left)
                if q > 0 then
                    L.times[#L.times + 1] = { Mid(e), q }
                    left = left - q
                end
            end
        end
    end
end

local RecordBatches -- below: your batches per item (FRV-442)

-- An auction list's rows: aid:key:qty:buyout:status:left, read from the end (keys before 1.1.1 could contain ":")
local function ListRows(list)
    local rows = {}
    for entry in list:gmatch("[^,]+") do
        local f = FM.Split(entry, ":")
        if #f >= 6 then
            rows[#rows + 1] = { aid = f[1], key = table.concat(f, ":", 2, #f - 4), qty = Dec(f[#f - 3]) or 1,
                buyout = Dec(f[#f - 2]) or 0, sold = f[#f - 1] == "s" }
        end
    end
    return rows
end

-- What a record was made of besides the logs (FRV-770): your characters' auction lists, their last complete looks into the
-- mailbox (FRV-1157) and the names of your items, and whether they are still the same
local function ListsRead(r)
    local read, mail = {}, type(r.mailboxFull) == "table" and r.mailboxFull or {}
    for char, snap in pairs(type(r.owned) == "table" and r.owned or {}) do
        if type(snap) == "table" then read[char] = { t = snap.t, list = snap.list, mail = mail[char] } end
    end
    return read
end

local function SameLists(was, r)
    local is = ListsRead(r)
    for char, e in pairs(is) do
        local w = was[char]
        if not w or w.t ~= e.t or w.list ~= e.list or w.mail ~= e.mail then return false end
    end
    for char in pairs(was) do
        if not is[char] then return false end
    end
    return true
end

local function NamesRead(byKey)
    local read = {}
    for key in pairs(byKey) do read[key] = FM.GetName(key) or false end
    return read
end

local function SameNames(was)
    for key, name in pairs(was) do
        if (FM.GetName(key) or false) ~= name then return false end
    end
    return true
end

-- The record of your listings at minute now: { listings, byKey = { [key] = { listing, ... } } } and the questions
-- Picks asks of it (Proven, SoldIn). Each listing: t, finish, key, n, unit, hours, kind, aid, char, sold, times
-- ({ minute, units }), cancelled, cancels (of an item post: the minute of each cancelled piece, nil without one), expired,
-- open, waits (units of it count as sold only while their mail can still come, FRV-1157). Building it records your closed batches per item (R.batches, FRV-442). fill (FM.FillOwnBatches, FM.FillExpected): { r = the realm bucket, from = the minute the logs are read
-- from, again = the minute after which batches recorded before are read again } in place of the last 96 hours, its
-- batches without a counted share; fill.noBatches (FRV-473) records none.
-- The logs' lines are kept between the calls (FM.LogLines, FRV-770) and so is the record: the same one again at the same
-- minute while the logs, your auction lists and your items' names are as they were. Nobody writes into it
function FM.ListingsRecord(now, fill)
    local r = fill and fill.r or FM.R()
    local since = fill and fill.from or (now - WINDOW - LONGEST)
    local function Lines(name, from)
        if fill then return FM.ReadLog(r[name], from) end
        return FM.LogLines(r, name, from)
    end
    local postLines, saleLines, eventLines = Lines("posts", since), Lines("invoices", since - SLACK), Lines("events", since)
    local was = not fill and FM.kept.book or nil
    if was and was.now == now and was.posts == postLines and was.sales == saleLines and was.events == eventLines
        and SameLists(was.lists, r) and SameNames(was.names) then
        return was.book
    end
    local posts, byKey, names = {}, {}, {}
    for _, line in ipairs(postLines) do
        local i, t, f = line.i, line.t, line.f
        if t > since and t <= now and f[3] and (f[7] == "i" or f[7] == "c") then
            local hours = DURATION_HOURS[f[6]] or 24
            local L = { i = i, t = t, char = f[2], key = f[3], n = Dec(f[4]) or 1, unit = Dec(f[5]) or 0, hours = hours,
                kind = f[7], aid = (f[8] and f[8] ~= "") and f[8] or nil, finish = t + hours * 60, sold = 0, times = {},
                cancelled = 0, expired = 0 }
            posts[#posts + 1] = L
            byKey[L.key] = byKey[L.key] or {}
            table.insert(byKey[L.key], L)
            names[L.key] = names[L.key] or FM.GetName(L.key)
        end
    end
    -- in time order, a line logged earlier first within the same minute (a stable order: tools/fm_analyze.py's port
    -- reaches the same matches, FRV-125)
    local function ByTime(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.i < b.i
    end
    table_sort(posts, ByTime)
    -- the item names of your posts: a mail names the item (a random suffix "of the Falcon" after it), never its key
    local keyOf, longest = {}, {}
    for key, name in pairs(names) do
        keyOf[name] = key
        longest[#longest + 1] = name
    end
    table_sort(longest, function(a, b) return #a > #b end)
    local function KeyOfName(name)
        if type(name) ~= "string" then return nil end
        local key = keyOf[name]
        if key then return key end
        for _, n in ipairs(longest) do
            if name:sub(1, #n + 1) == n .. " " then return keyOf[n] end
        end
        return nil
    end
    local sales = {}
    for _, line in ipairs(saleLines) do
        local i, t, f = line.i, line.t, line.f
        if t > since - SLACK and f[3] == "seller" then
            local key = KeyOfName(f[4])
            if key then
                sales[key] = sales[key] or {}
                table.insert(sales[key], { i = i, t = t, char = f[2], qty = Dec(f[6]) or 1, total = Dec(f[7]) or 0 })
            end
        end
    end
    for _, list in pairs(sales) do table_sort(list, ByTime) end
    -- the units of each auction in its character's newest list, its running and its sold rows
    -- (aid:key:qty:buyout:status:left), and the units each auction was posted with
    -- (running: the one unit auctions a list shows as still up, for the AH's word that one sold, FRV-638; up: all of them;
    -- short: the minute of a list that came incomplete)
    local inList, posted, running, up, short = {}, {}, {}, {}, {}
    for char, snap in pairs(type(r.owned) == "table" and r.owned or {}) do
        if type(snap) == "table" and type(snap.list) == "string" then
            local read = type(snap.t) == "number" and math_floor((snap.t - FM.EPOCH) / 60) or 0
            if snap.full == 0 then short[char] = read end
            for _, e in ipairs(fill and ListRows(snap.list) or FM.KeptOf("lists", char, snap.list, ListRows)) do
                inList[e.aid] = (inList[e.aid] or 0) + e.qty
                if not e.sold then up[e.aid] = true end
                if e.qty == 1 and not e.sold then running[e.aid] = { key = e.key, buyout = e.buyout, read = read } end
            end
        end
    end
    local postOf = {}
    for _, L in ipairs(posts) do
        if L.aid then
            posted[L.aid], postOf[L.aid] = L.n, L
            if L.kind == "i" and not inList[L.aid] then running[L.aid] = { key = L.key, buyout = L.unit, read = L.t } end
        end
    end
    local events, byAid, expiries = {}, {}, {}
    local notices = {} -- the AH's word that an auction sold, by auction (FRV-638)
    for _, line in ipairs(eventLines) do
        local i, t, f = line.i, line.t, line.f
        local kind = f[3]
        if t > since then
            if kind == "osold" or kind == "opart" or kind == "ocancel" or kind == "ogone" or kind == "oexpire" then
                local e = { i = i, t = t, char = f[2], kind = kind, key = f[4], qty = Dec(f[5]) or 1, buyout = Dec(f[6]) or 0,
                    aid = (f[7] and f[7] ~= "") and f[7] or nil, prev = Dec(f[8]),
                    shown = kind == "osold" and f[9] == "s", nth = f[10], mail = Dec(f[11]) }
                -- an auction merely gone from a list that is in the newest one after all was not sold
                local there = kind == "osold" and f[9] ~= "s" and e.aid and inList[e.aid]
                if there and (not posted[e.aid] or e.qty + there > posted[e.aid]) then e.key = nil end
                if e.key and byKey[e.key] then
                    events[e.key] = events[e.key] or {}
                    table.insert(events[e.key], e)
                    if e.aid then
                        byAid[e.aid] = byAid[e.aid] or {}
                        table.insert(byAid[e.aid], e)
                    end
                end
            elseif kind == "mexpired" and f[4] then
                local name, count = SplitCount(f[4])
                local key = KeyOfName(name)
                if key then
                    expiries[key] = expiries[key] or {}
                    table.insert(expiries[key], { t = t, char = f[2], qty = count or 1 })
                end
            elseif kind == "nsold" and f[5] and f[5] ~= "" then
                notices[#notices + 1] = { i = i, t = t, char = f[2], aid = f[5] }
            end
        end
    end
    -- an auction the AH said sold that no line of a list read tells about yet: sold at that minute
    local words = {}
    for _, notice in ipairs(notices) do
        local row = running[notice.aid]
        words[notice.aid] = notice.t
        if row and byKey[row.key] and not byAid[notice.aid] and notice.t >= row.read then
            local e = { i = notice.i, t = notice.t, char = notice.char, kind = "osold", key = row.key, qty = 1, buyout = row.buyout,
                aid = notice.aid, prev = notice.t }
            events[row.key] = events[row.key] or {}
            table.insert(events[row.key], e)
            byAid[notice.aid] = { e }
        end
    end
    for _, list in pairs(events) do table_sort(list, ByTime) end
    for _, list in pairs(byAid) do table_sort(list, ByTime) end
    -- the last look at each character's auctions (R.owned[char].t, seconds)
    local looked = {}
    for char, snap in pairs(type(r.owned) == "table" and r.owned or {}) do
        if type(snap) == "table" and type(snap.t) == "number" then looked[char] = (snap.t - FM.EPOCH) / 60 end
    end
    -- and its last complete look into the mailbox (R.mailboxFull[char], seconds)
    local mailRead, named = {}, {}
    for char, t in pairs(type(r.mailboxFull) == "table" and r.mailboxFull or {}) do
        if type(t) == "number" then mailRead[char] = (t - FM.EPOCH) / 60 end
    end
    for key, name in pairs(names) do named[key] = name ~= "item:" .. key or type(r.names) == "table" and r.names[key] ~= nil end
    GoneEarly(byAid, sales, postOf, words, up, mailRead, short, named)
    ItemOutcomes(posts, sales, events, now)
    CommodityOutcomes(posts, byAid, expiries, looked)
    for _, L in ipairs(posts) do table_sort(L.times, function(a, b) return a[1] < b[1] end) end

    local book = { listings = posts, byKey = byKey, now = now, since = since, looked = looked }

    -- Units of yours of the key listed at minute t
    function book.Listed(key, t)
        local n = 0
        for _, L in ipairs(byKey[key] or {}) do
            if L.t < t and t < L.finish then n = n + L.n - SoldBefore(L, t) - CancelledBefore(L, t) end
        end
        return n
    end

    -- Minutes within (a, b] with at least one unit of yours of the key listed (a listing that sold out is listed
    -- until its last sale)
    function book.ListedMinutes(key, a, b)
        local spans = {}
        for _, L in ipairs(byKey[key] or {}) do
            local s, e = math_max(L.t, a), math_min(L.finish, b)
            if L.sold >= L.n and L.times[1] then e = math_min(e, L.times[#L.times][1]) end
            if e > s then spans[#spans + 1] = { s, e } end
        end
        table_sort(spans, function(x, y) return x[1] < y[1] end)
        local total, cur = 0, nil
        for _, span in ipairs(spans) do
            if cur and span[1] <= cur[2] then
                cur[2] = math_max(cur[2], span[2])
            else
                if cur then total = total + cur[2] - cur[1] end
                cur = { span[1], span[2] }
            end
        end
        if cur then total = total + cur[2] - cur[1] end
        return total
    end

    -- Units of a listing still listed at minute t (FRV-473): posted before t, not over (its end, or its cancel), less
    -- what it sold and what you cancelled of it by then
    function book.LeftAt(L, t)
        if L.t < t and t < L.finish then return math_max(0, L.n - SoldBefore(L, t) - CancelledBefore(L, t)) end
        return 0
    end

    -- Units of yours of the key sold within (a, b]
    function book.SoldIn(key, a, b)
        local n = 0
        for _, L in ipairs(byKey[key] or {}) do n = n + SoldBefore(L, b) - SoldBefore(L, a) end
        return n
    end

    -- proven: the most of your units of the key sold within (p.t, min(p.t + 8h, now)] over your posts p of the last
    -- 72h (the sales of all your listings of the key count); ranOut: in that window your units were gone (nothing of
    -- yours listed at its end, or nothing listed for 15+ minutes inside it); at: the post that window starts with;
    -- sold72: units sold in the last 72h; pace: those a day, over the minutes you had the item listed (at least
    -- PACE_COVER), nil without a sale: what is known of an item whose scans tell no sales rate yet, a new one above
    -- all (FRV-638). Returns { proven, ranOut, at, sold72, pace }
    local cache = {}
    function book.Proven(key)
        local got = cache[key]
        if got then return got end
        got = { proven = 0, ranOut = false, sold72 = 0 }
        cache[key] = got
        local list = byKey[key]
        if not list then return got end
        got.sold72 = book.SoldIn(key, now - WINDOW, now)
        if got.sold72 > 0 then
            got.pace = got.sold72 / math_max(PACE_COVER, book.ListedMinutes(key, now - WINDOW, now)) * 1440
        end
        for _, L in ipairs(list) do
            if L.t >= now - WINDOW and L.t < now then
                local a, b = L.t, math_min(L.t + PROVEN_HOURS, now)
                local s = book.SoldIn(key, a, b)
                if s > got.proven + 1e-9 then
                    got.proven, got.at = s, a
                    got.ranOut = book.Listed(key, b - 1) < 0.5 or book.ListedMinutes(key, a, b) < (b - a) - GAP
                end
            end
        end
        return got
    end

    if not (fill and fill.noBatches) then RecordBatches(book, r, fill) end
    if not fill then
        if FM.AnsweredSettle then FM.AnsweredSettle(book, r) end -- how those answered within minutes ended (FRV-1020)
        FM.kept.book = { now = now, posts = postLines, sales = saleLines, events = eventLines, lists = ListsRead(r),
            names = NamesRead(byKey), book = book }
    end
    return book
end

---------------------------------------------------------------- your batches per item (FRV-442)
-- R.batches[key] = "t,n,s,q[,h];...": the item's last BATCHES_KEEP closed batches, oldest first (FM.Enc numbers). A batch
-- = your posts of the item of one length, 8h or 2h (FRV-829), all characters, within 60 minutes of the first of them: an
-- hour with posts of both lengths gives two batches, each length with a mark and an order of its own (24h posts are left
-- out: too few to read); t = the minute of its first post, n = the units listed, s = the units sold,
-- q = the share of such an 8h listing Picks counted then in percent (FM.SellShare, FRV-441: the buyers and the usual price
-- as of t, your units listed before it; empty for a batch of the fill or one recorded over a day after t, when the
-- records of then may be pruned), also for a 2h batch: what counts for it is that share times the 2h factor
-- (FM.LengthShare), so the factor can be measured again; h = 2 for a 2h batch, no such field for an 8h one (as every
-- line before 1.220). A post cancelled within 2 hours of its post is left out with what it had sold (FRV-399:
-- such posts were listed again, mostly cheaper: no "did not sell"), also when only one of its pieces was and whatever the
-- others did (FRV-1170: left out only with the others sold, or only with them unsold, it would teach the other half);
-- one cancelled later counts with what it sold, the others' sales after the cancel too; a batch whose every post is left
-- out is no batch. Closed = every post of it over (not open) and its
-- character's auction list read after its end; one with units that count as sold only while their mail can still come
-- (FRV-1157) waits for the look into the mailbox that tells, at most SHARE_AGE: then it is recorded as sold, without a
-- counted share, and teaches Picks nothing. Written when the listings record is built (Picks' pass), each batch once:
-- the end of the newest recorded batch's hour is the mark of an item's length, and its batches are recorded in time order
-- up to the first one not closed yet. An item's record goes after 60 days without a new batch. The measurement and its reference:
-- FRV-371, FRV-399 (what each batch of posts sold, by the hours it was listed, on the saved data)
local BATCH_GAP = 60            -- the posts of a batch: within this many minutes of its first
local BATCH_HOURS = { 8, 2 }    -- the lengths of a batch's posts, each on its own; a line without its length is 8h
local EARLY_CANCEL = 120        -- a post cancelled this soon after its post, or one piece of it, is left out
local BATCHES_KEEP = 10         -- batches kept per item
local BATCHES_AGE = 60 * 1440   -- an item's record goes this long after its newest batch
local FIRST_DAY = 24 * 60        -- a second reading leaves the log's first day alone
local SHARE_AGE = 24 * 60       -- the counted share only for a batch recorded this soon after its post
-- the one-time fill's mark (R.batchesFill). 2 (FRV-826): the batches the logs still hold are recorded once more, from the
-- cancel lines FM.RepairCancels mended: most posts had counted as cancelled, left out within 2 hours of their post
-- 3 (FRV-1157): once more, for the auctions cancelled while Forever Free Market did not run, which counted as sold
local BATCHES_FILL = 3
FM.BATCHES_FILL = BATCHES_FILL  -- the test of FRV-437 marks a bucket one above it
FM.BATCHES_KEEP = BATCHES_KEEP

-- The minute of the newest batch in a record line, nil without one
local function NewestT(line)
    if type(line) ~= "string" then return nil end
    local last = line:match("([^;]+)$")
    return last and Dec(last:match("^([^,]*)")) or nil
end

-- The recorded batches of an item by their length: { [8] = lines, [2] = lines }, each oldest first
local function ByLength(line)
    local out = {}
    for _, hours in ipairs(BATCH_HOURS) do out[hours] = {} end
    for entry in (type(line) == "string" and line or ""):gmatch("[^;]+") do
        local list = out[Dec(entry:match("^[^,]*,[^,]*,[^,]*,[^,]*,([^,]+)") or "")] or out[8]
        list[#list + 1] = entry
    end
    return out
end

-- One recorded batch as a line: id = "t,n", share = its counted share as saved ("" without one)
local function BatchLine(id, sold, share, hours)
    return id .. "," .. FM.Enc(sold) .. "," .. share .. (hours ~= 8 and "," .. FM.Enc(hours) or "")
end

-- Whether a post, or one piece of it (L.cancels), was cancelled within EARLY_CANCEL of it. No sale is asked: its mail is
-- sent up to MAIL_LATE after it, so which came first, the sale or the cancel, is often not known
local function CancelledEarly(L)
    if L.cancels then return CancelledBefore(L, L.t + EARLY_CANCEL) > 0 end
    return L.cancelled > 0 and L.finish - L.t <= EARLY_CANCEL
end

-- The batches of one item's posts of one length from its listings of the record (oldest first): { t, n, sold, value
-- (units x price), commodity, closed }. One that waits for a mail is closed all the same SHARE_AGE before now; without now
-- it waits on
local function KeyBatches(list, looked, hours, now)
    local posts = {}
    for _, L in ipairs(list) do
        if L.hours == hours and not CancelledEarly(L) then posts[#posts + 1] = L end
    end
    table_sort(posts, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.i < b.i
    end)
    local out, cur = {}, nil
    for _, L in ipairs(posts) do
        if not cur or L.t > cur.t + BATCH_GAP then
            cur = { t = L.t, n = 0, sold = 0, value = 0, commodity = L.kind == "c", closed = true }
            out[#out + 1] = cur
        end
        cur.n, cur.sold, cur.value = cur.n + L.n, cur.sold + math_min(L.sold, L.n), cur.value + L.n * L.unit
        local waits = L.waits and not (now and now - cur.t > SHARE_AGE)
        if L.open or waits or (looked[L.char] or -math.huge) < L.finish then cur.closed = false end
    end
    return out
end

-- The share Picks counted for a batch at its first post (FM.SellShare: of an 8h listing, a 2h batch's too), in percent;
-- nil when it cannot be told. The
-- rule's share alone (no key: no correction by the item's own listings, FRV-444), so the misses it measures stay the rule's
local function CountedShare(r, key, b, book)
    if not (FM.SellShare and FM.Buyers and FM.DetailRecords) or b.n <= 0 then return nil end
    local item = type(r.items) == "table" and r.items[key] or nil
    local records = item and FM.DetailRecords(item) or {}
    local buyers = FM.Buyers(records, b.t)
    local usual = FM.UsualPrice and FM.UsualPrice(key, FM.EPOCH + b.t * 60, records) or nil
    local q = FM.SellShare(b.n, book.Listed(key, b.t), buyers.perDay, b.commodity, b.value / b.n, usual)
    return type(q) == "number" and math_floor(q * 100 + 0.5) or nil
end

-- (FRV-826) An item's recorded batches of one length of the time after minute from, read again from its batches of now
-- (KeyBatches) with the ones never recorded: one with the same first post and units keeps its counted share. A recorded batch goes only for
-- what was read in its place. One with a post not over yet, or whose character has not looked at its auctions since,
-- cannot be told: what was recorded of its hour stays (kept), and no batch starts within that hour, whose posts it holds.
-- A batch that starts by from is as little told (it may lack its earlier posts). New ones end at the first not closed,
-- as in a pass, and one of the last day is left to the next pass, which counts its share. known (FRV-1157): none is new,
-- only what was recorded is read again: without a share a new one would only push an older one with a share out of the
-- BATCHES_KEEP. Returns the entries, oldest first, and the start of the first batch that waits for its posts to be over
-- and looked at (nil: none)
local function ReadAgain(entries, list, batches, from, now, hours, known)
    local out, was, newest, posted = {}, {}, -math.huge, {}
    local till, waits = -math.huge, nil -- the end of the last kept batch's hour
    local function Keep(t, line) out[#out + 1] = { t = t, line = line } end
    for _, L in ipairs(list) do
        if L.hours == hours then posted[L.t] = true end
    end
    for _, line in ipairs(entries) do
        local id, share = line:match("^([^,]*,[^,]*),[^,]*,?([^,]*)")
        local t = id and Dec(id:match("^[^,]*"))
        if t then newest = math_max(newest, t) end
        if t and t > from then
            was[#was + 1] = { t = t, id = id, share = share, line = line }
        else
            Keep(t or -math.huge, line)
            if t then till = math_max(till, t + BATCH_GAP) end
        end
    end
    for _, b in ipairs(batches) do
        if b.t > newest and (not b.closed or now - b.t <= SHARE_AGE) then break end
        local told, q = b.closed and b.t > from and b.t > till, ""
        local add = not known
        local id = FM.Enc(b.t) .. "," .. FM.Enc(b.n)
        for _, w in ipairs(was) do
            if math.abs(w.t - b.t) <= BATCH_GAP then add = true end
            if w.t >= b.t and w.t <= b.t + BATCH_GAP then
                w.met = true
                if told then
                    if w.id == id then q = w.share end
                else
                    Keep(w.t, w.line)
                    till = w.t + BATCH_GAP
                    if not b.closed and b.t > from then waits = math_min(waits or b.t, b.t) end
                end
            elseif not told and not w.met and w.t < b.t and b.t <= w.t + BATCH_GAP then
                w.held = true -- its first post is left out now, the others cannot be told
                if not b.closed then waits = math_min(waits or w.t, w.t) end
            end
        end
        if told and add then Keep(b.t, BatchLine(id, b.sold, q, hours)) end
    end
    -- one in no batch of now: its first post was cancelled within 2 hours, as the mended lines tell: no batch any more.
    -- Without that post in the log nothing tells about it
    for _, w in ipairs(was) do
        if not w.met and (w.held or not posted[w.t]) then Keep(w.t, w.line) end
    end
    table_sort(out, function(x, y) return x.t < y.t end)
    local lines = {}
    for i, e in ipairs(out) do lines[i] = e.line end
    return lines, waits
end

-- Records the closed batches of the book not recorded yet (fill: without a counted share), keeps BATCHES_KEEP per item,
-- and drops the record of an item without a new batch for 60 days. fill.again = the minute after which recorded batches
-- are read again (ReadAgain; fill.known: none never recorded added); fill.waits is then the start of the first one that has to wait, of all items
RecordBatches = function(book, r, fill)
    if type(r) ~= "table" then return end
    if type(r.batches) ~= "table" then r.batches = {} end
    local saved = r.batches
    for key, list in pairs(book.byKey) do
        local lengths, changed, all = ByLength(saved[key]), fill and fill.again, {}
        for order, hours in ipairs(BATCH_HOURS) do
            -- a recorded batch keeps its share, so one read again waits for its mail however old it is (FRV-1157)
            local lines, batches = lengths[hours], KeyBatches(list, book.looked, hours, not (fill and fill.again) and book.now or nil)
            if fill and fill.again then
                local waits
                lines, waits = ReadAgain(lines, list, batches, fill.again, book.now, hours, fill.known)
                if waits then fill.waits = math_min(fill.waits or waits, waits) end
            else
                -- the hour of the newest recorded batch is told: none of its posts starts another one (FRV-826)
                local mark = (NewestT(lines[#lines]) or -math.huge) + BATCH_GAP
                for _, b in ipairs(batches) do
                    -- a batch whose first post is within 60 minutes of the record's start may lack earlier posts: never recorded
                    if b.t > mark and b.t > book.since + BATCH_GAP then
                        if not b.closed then break end
                        local q = not fill and book.now - b.t <= SHARE_AGE and CountedShare(r, key, b, book) or nil
                        lines[#lines + 1] = BatchLine(FM.Enc(b.t) .. "," .. FM.Enc(b.n), b.sold, q and FM.Enc(q) or "", hours)
                        changed = true
                    end
                end
            end
            for i, line in ipairs(lines) do all[#all + 1] = { t = NewestT(line) or -math.huge, order = order, i = i, line = line } end
        end
        if changed then
            -- both lengths by the time of their first post, the newest BATCHES_KEEP of them
            table_sort(all, function(x, y)
                if x.t ~= y.t then return x.t < y.t end
                if x.order ~= y.order then return x.order < y.order end
                return x.i < y.i
            end)
            local kept = {}
            for i = math_max(1, #all - BATCHES_KEEP + 1), #all do kept[#kept + 1] = all[i].line end
            saved[key] = kept[1] and table.concat(kept, ";") or nil
        end
    end
    for key, line in pairs(saved) do
        local t = NewestT(line)
        if not t or t < book.now - BATCHES_AGE then saved[key] = nil end
    end
end

-- The one-time fill of R.batches from the logs (FRV-442, marked R.batchesFill, run by FM.R after the log repairs): the
-- listings record from the oldest line of R.events on (about 10 days: the cancels and the commodity outcomes come from
-- there; R.invoices and R.posts reach further back), its batches without a counted share. Changes no other table
-- A bucket filled before (mark 1 before FRV-826, 2 before FRV-1157): its batches of the time the logs hold are read again
-- (ReadAgain), the older ones stay. While a recorded one has to wait (its posts not over, its character has not looked since,
-- or no look into the mailbox tells of one gone early yet) the mark stays and R.batchesFrom holds the minute its batch of
-- now starts: the next login reads again, at mark 2 from there on, at mark 1 (it may have waited for FRV-826's reading)
-- from the front, but never again the log's first day, whose batches can lack what came before; so a wait ends once the
-- log has moved on. At mark 2 only what is recorded is mended. A mail's line carries the time the mail was sent, which can
-- be weeks before the oldest other line: it says nothing of how far back the log reaches
function FM.FillOwnBatches(r)
    local mark = type(r) == "table" and type(r.batchesFill) == "number" and r.batchesFill or nil
    if type(r) ~= "table" or (mark and mark >= BATCHES_FILL) then return end
    local again, waited = mark and type(r.batches) == "table", tonumber(r.batchesFrom)
    r.batchesFill, r.batchesFrom = BATCHES_FILL, nil
    local oldest
    for _, line in ipairs(type(r.events) == "table" and r.events or {}) do
        local stamp, kind
        if type(line) == "string" then stamp, kind = line:match("^([^,]*),[^,]*,([^,]*)") end
        local t = stamp and kind ~= "mexpired" and kind ~= "mcancelled" and Dec(stamp) or nil
        if t and (not oldest or t < oldest) then oldest = t end
    end
    local now = math_floor((FM.Now() - FM.EPOCH) / 60)
    if not oldest or oldest >= now then return end
    local fill = { r = r, from = oldest }
    if again then
        if mark < BATCHES_FILL - 1 then
            fill.again = oldest + (waited and FIRST_DAY or BATCH_GAP)
        else
            fill.again, fill.known = math_max(oldest + FIRST_DAY, (waited or 0) - 1), true
        end
    end
    FM.ListingsRecord(now, fill)
    if fill.waits then r.batchesFill, r.batchesFrom = mark, fill.waits end
end

-- Your closed batches of an item (R.batches), oldest first, each { t, n, sold, hours (2 or 8), q (the share counted of an
-- 8h listing, nil when not known) }, and their sums { batches, listed, sold }, both lengths together
function FM.OwnBatches(key)
    local r = FM.realm
    local line = r and type(r.batches) == "table" and r.batches[key] or nil
    local list, sums = {}, { batches = 0, listed = 0, sold = 0 }
    if type(line) ~= "string" then return list, sums end
    for entry in line:gmatch("[^;]+") do
        local f = FM.Split(entry, ",")
        local t, n, sold, q = Dec(f[1]), Dec(f[2]), Dec(f[3]), Dec(f[4])
        if t and n and n > 0 and sold then
            sold = math_max(0, math_min(sold, n))
            list[#list + 1] = { t = t, n = n, sold = sold, hours = Dec(f[5]) == 2 and 2 or 8, q = q and q / 100 or nil }
            sums.batches, sums.listed, sums.sold = sums.batches + 1, sums.listed + n, sums.sold + sold
        end
    end
    return list, sums
end

-- What an item's own listings add to the share Picks counts for it (FRV-444, measured in FRV-399): over its last
-- BATCHES_KEEP closed batches that carry a counted share, the sum of (the share of the batch that sold - the share
-- counted at its post for its length) / (their number + 8), so few batches move it little. A 2h batch is held to the
-- counted share times the 2h factor (FM.LengthShare, FRV-829): one that sold what 2 hours should sell moves nothing, as
-- an 8h batch that sold its share. Returns the correction and the number of
-- batches it read; nil without such a batch. FM.SellShare adds it to an item's share (a commodity's is never corrected)
function FM.OwnShareCorrection(key)
    local list = FM.OwnBatches(key)
    local sum, count = 0, 0
    for i = math_max(1, #list - BATCHES_KEEP + 1), #list do
        local b = list[i]
        if b.q then sum, count = sum + (b.sold / b.n - FM.LengthShare(b.q, b.hours, false)), count + 1 end
    end
    if count == 0 then return nil end
    return sum / (count + FM.SELL_SHARE.OWN_PRIOR), count
end
