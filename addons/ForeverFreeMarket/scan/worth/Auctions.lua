local _, FM = ...

-- Your auctions as what you hold: which still run, which sold with their money on its way, which come back by mail
local WP = FM.WorthParts

local Dec = FM.Dec
local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local math_max = math.max
local math_min = math.min
local string_find = string.find
local table_concat = table.concat
local table_sort = table.sort

local PostDeposit = WP.PostDeposit

local AH_CUT = 0.05
local POST_HOURS = { [1] = 2, [2] = 8, [3] = 24 } -- posts store the duration index
local POSTS_BACK = 3 * 86400 -- posts older than this have ended and come back long ago
local MAIL_LATE = 2 * 3600 -- a sale's mail may go out this long after a list showed the sale
local SOLD_ROW_LIFE = 61 * 60 -- a sold row is listed until its mail goes out, at most an hour after the sale
local SAME_MAIL = 2 * 60 -- two lines of a sold row whose mail times are this close are the same row (FRV-118)
local POST_IN_LIST = 120 -- a list holds a post when it was asked for this long after the post's minute (FRV-470)

-- Whether a line of your auctions' events repeats one logged before (refs: the earlier lines of the same kind,
-- auction, units, price and nth, { t, mail }, oldest first). A sold row's line comes again only while its row is
-- listed: with its mail time (1.38.8) it is the line of the same row only when an earlier line's mail time lies
-- within SAME_MAIL of its own (FRV-118: a new sale whose row took the place of a gone one of the same units and
-- price has that row's nth, and its own mail time), an earlier line without one counts within the hour after it;
-- without a mail time the newest earlier line rules, until its mail time (+ 1 minute) or within the hour after it.
-- Any other line (gone, cancelled, an osold without "s") is the same again whenever it comes
local function Repeats(refs, t, shown, mail)
    if not refs then return false end
    if shown and mail then
        for _, ref in ipairs(refs) do
            if ref.mail then
                if math.abs(ref.mail - mail) <= SAME_MAIL then return true end
            elseif t <= ref.t + SOLD_ROW_LIFE then
                return true
            end
        end
        return false
    end
    local ref = refs[#refs]
    return not (shown and t > (ref.mail and ref.mail + 60 or ref.t + SOLD_ROW_LIFE))
end

-- Your auctions, from the last list of them plus what you posted that it does not tell of, by what happened since:
--   running: their units (add) and their deposit (it comes back with a sale)
--   sold, its mail not read: the money after the cut and the deposit, on their way by mail
--   ended or cancelled after the last look into the mailbox: their units, on their way back by mail
-- Without any mailbox reading, "the last look" is login (opening it would have made one); look = the last look of
-- a character that is not logged in (FRV-37).
-- Each auction of the list and of the changes below has its post (FRV-471): the one whose line holds its ID, else the
-- newest post of the item at its price made before the list that had it and with an auction no other one took (an
-- item post of n units is n auctions of one unit, its line holds only the first one's ID); its deposit is its share of
-- that post's. A post the list does not tell of (asked for before it, FRV-470: R.owned's q) runs with the units no
-- auction of the list or of a change took until its duration is over; a list asked for later ended what it lacks.
-- What the lists saw change (osold, also still shown sold, opart, ocancel, ogone) is matched to the mails you read
-- of the item: a matched mail is that change's; an unmatched one is still on its way while its mail can't have
-- been in the mailbox at the last look (a sale's mail goes out up to MAIL_LATE after the list saw it). Other
-- sales, expiries and cancels read from your mail since an auction's list or post take their units off the running
-- ones, oldest first. Returns the deposits and money counted. add gets the place of the units as its third value
-- ("auctions" running, "mail" on their way back); notes (optional, FM.HeldBreakdown) collects the money's parts:
-- notes.deposits = the running auctions' deposits, notes.sold = { { key, qty, money }, ... } the sold ones on their
-- way, notes.list = { t, full, q, rows, zero } of the list (when it was read, complete or not, when it was asked for,
-- its running rows and how many of them came without their seconds left), notes.running = { { key, qty, unit,
-- deposit = per unit, commodity, post }, ... } the auctions still running with their price (FRV-473: trade/Expected.lua;
-- post = when the auction was posted, nil for one of a list without its post)
local function Auctions(r, char, now, mailT, add, look, notes)
    local lookT = look or mailT or FM.loginAt or now
    local owned = type(r.owned) == "table" and r.owned[char]
    local listT = type(owned) == "table" and owned.t or nil
    -- until when the list tells which of your posts still run (FRV-470): it was asked for then (a post holds when the
    -- list was asked for POST_IN_LIST after its minute), or, saved before 1.132, when it was read (as before: a post
    -- of up to a minute before). One that followed no query this session (q 0) or was taken incomplete (full 0) tells
    -- of none
    local asked, slack
    if listT then
        asked = (owned.full == 0 and 0) or (type(owned.q) == "number" and owned.q) or listT
        slack = type(owned.q) == "number" and POST_IN_LIST or 60
    end
    local running, inList = {}, {}
    local rows = {} -- the list's rows: { aid, key, qty, unit, status, left }
    local soldRows = {} -- the sales the list shows (their mail hasn't gone out yet), one row per sale
    local soldAid, runningAid = {}, {} -- auction ID -> the units of its sold rows, and of its running row
    local total = 0
    -- posts of the last days: their duration and deposit, by auction ID
    local posts, byAid = {}, {}
    for i = #(r.posts or {}), 1, -1 do
        local f = FM.Split(r.posts[i], ",")
        local t = FM.Unstamp(f[1])
        if not t or now - t > POSTS_BACK then break end
        if f[2] == char and f[3] then
            local post = { t = t, key = f[3], qty = Dec(f[4]) or 1, unit = Dec(f[5]), duration = tonumber(f[6]),
                kind = f[7], aid = f[8], known = FM.PostDepositKnown and FM.PostDepositKnown(r, i) or nil, taken = 0 }
            -- its auctions: an item post's units each, a commodity post's one
            post.auctions = (post.kind == "i" or post.kind == "b") and post.qty or 1
            posts[#posts + 1] = post
            if post.aid and post.aid ~= "" and not byAid[post.aid] then byAid[post.aid] = post end
        end
    end
    -- a post's deposit, worked out once and only for a post an auction needs (an unknown one asks for the item's data)
    local function DepositOf(post)
        if not post.deposit then
            post.deposit = PostDeposit(post.key, post.qty, post.duration, post.kind, post.known, post.t)
        end
        return post.deposit
    end
    if listT and type(owned.list) == "string" then
        for entry in owned.list:gmatch("[^,]+") do
            local f = FM.Split(entry, ":")
            local n = #f
            if n >= 6 then
                -- aid:key:qty:buyout:status:left (read from the end)
                local aid, key = f[1], table_concat(f, ":", 2, n - 4)
                local qty, buyout, status, left = Dec(f[n - 3]) or 1, Dec(f[n - 2]) or 0, f[n - 1], Dec(f[n]) or 0
                inList[aid] = true
                -- a sold row holds the sale's total: lists since 1.38 (v = 2) store its price per unit, older ones the
                -- total itself (FRV-106: counted as the unit price it made a stack's money many times over); a stack
                -- sold in parts has a row per part, all with the auction's ID
                local unit = buyout
                if status == "s" and owned.v ~= 2 and qty > 1 then unit = buyout / qty end
                rows[#rows + 1] = { aid = aid, key = key, qty = qty, unit = unit, status = status, left = left }
                if status == "s" then
                    soldAid[aid] = (soldAid[aid] or 0) + qty
                else
                    runningAid[aid] = (runningAid[aid] or 0) + qty
                end
            end
        end
    end
    -- the auctions to tie to their posts: the list's (by its time), then those of the change lines whose auction is
    -- not in it (by the list before the line, its prev, or, for a sold row a list showed (an osold marked "s"), by
    -- that line's own list), each once
    local auctions, seenAid = {}, {}
    local function Auction(aid, key, price, seen)
        if not aid or aid == "" or seenAid[aid] then return end
        seenAid[aid] = true
        auctions[#auctions + 1] = { aid = aid, key = key, price = price, seen = seen }
    end
    for _, row in ipairs(rows) do Auction(row.aid, row.key, row.unit, listT) end
    -- the mails you read of each item, oldest first: sales (invoices) and returns (expired, cancelled)
    local nameKeys = FM.NameKeys(r)
    local mails = {} -- key -> { { t = sent, qty, sale, used }, ... }
    local function Mail(name, qty, t, sale)
        local key = FM.MailKey(nameKeys, name)
        if key and t then
            mails[key] = mails[key] or {}
            local list = mails[key]
            list[#list + 1] = { t = t, qty = qty, sale = sale, used = 0 }
        end
    end
    -- the logs hold every character's lines: only the ones that name this one are taken apart
    local named = "," .. char .. ","
    for _, line in ipairs(r.invoices or {}) do
        local f = string_find(line, named, 1, true) and FM.Split(line, ",")
        if f and f[2] == char and f[3] == "seller" and f[4] then Mail(f[4], Dec(f[6]) or 1, FM.Unstamp(f[1]), true) end
    end
    -- what the lists saw change since shortly before the last mailbox look or the list; a change's mail went out
    -- after the list before it (prev, 1.15.14 on; before: up to MAIL_LATE earlier) and by the list that saw it, a
    -- sale's up to MAIL_LATE later (the list shows it sold until then)
    local changes, logged = {}, {}
    local oldest = math_min(lookT, listT or now) - MAIL_LATE -- a sale stays on its way until MAIL_LATE after the list
    for _, line in ipairs(r.events or {}) do
        local f = string_find(line, named, 1, true) and FM.Split(line, ",") or {}
        local kind, t = f[3], FM.Unstamp(f[1])
        if f[2] == char and f[4] and t then
            -- an auction of the last days that the list no longer has: its post's auction is accounted for. It ran in
            -- the list before the line's (prev), unless it is a sold row the line's own list showed first: that list
            -- saw it (a post made after the list before can be sold before the next one)
            if (kind == "osold" or kind == "opart" or kind == "ocancel" or kind == "ogone") and now - t <= POSTS_BACK
                and f[7] and not inList[f[7]] then
                Auction(f[7], f[4], Dec(f[6]) or 0, (kind == "osold" and f[9] == "s") and t or FM.Unstamp(f[8]) or t)
            end
            if kind == "mexpired" or kind == "mcancelled" then
                local name, count = f[4]:match("^(.-) %((%d+)%)$")
                Mail(name or f[4], tonumber(count) or 1, t)
            elseif (kind == "osold" or kind == "opart" or kind == "ocancel" or kind == "ogone") and t >= oldest then
                local prev = FM.Unstamp(f[8])
                local aid = f[7]
                local qty, unit = Dec(f[5]) or 1, Dec(f[6]) or 0
                local post = aid and byAid[aid]
                local stack = post and post.kind == "c" and post.unit and post.unit > 0
                -- an osold line is a sale a list showed (its sold row: marked "s" since 1.38; a line of before holds
                -- the row's total in the price's place, for a stack its post's unit price times the units), or an
                -- auction that was gone from a list and could not have run out: that one may be sold, or the list was
                -- a broken one (taken as the AH closed it was empty: 95 running auctions "sold" on 2026-11-22)
                local shown = kind == "osold" and (f[9] == "s" or (stack and qty > 1 and unit == post.unit * qty)) or false
                -- a commodity sells at its post's unit price
                if stack then unit = post.unit end
                -- left out: an auction that is in the list after all, running or shown sold (its units there and the
                -- line's are more than were posted, or no post tells), and the same line written twice by two lists
                -- around a broken one (a count that fell, opart, is never written twice: the same line again is
                -- another sale; since 1.38.5 a sold row's line carries which of the auction's rows of these units
                -- and price it is, so a second part of the same size and price is a sale of its own, FRV-109)
                local id = table_concat({ kind, aid or "", qty, unit, f[10] or "" }, ":")
                local runs = (kind == "osold" or kind == "ogone") and aid and runningAid[aid]
                -- for a line of an auction that was merely gone, the sales the list shows of it count as there too:
                -- its sold rows are those units
                if kind == "ogone" or (kind == "osold" and not shown) then
                    local rows = aid and soldAid[aid]
                    if rows then runs = (runs or 0) + rows end
                end
                local again = runs and (not post or qty + runs > post.qty)
                -- a sold row's line comes again only while its row is listed (Repeats): the same line of another row
                -- is another sale of the same size and price
                local refs = kind ~= "opart" and aid and aid ~= "" and logged[id]
                local mail = FM.Unstamp(f[11])
                local twice = Repeats(refs, t, shown, mail)
                if not twice then
                    logged[id] = logged[id] or {}
                    table.insert(logged[id], { t = t, mail = mail })
                end
                if not again and not twice then
                    -- money on its way only for a sale that was seen: a row shown sold, or a count that fell. A
                    -- vanished auction counts with its units, like an ended one, until the mail tells which it was
                    local sale = kind == "opart" or shown
                    local maybe = kind == "osold" and not shown
                    -- an auction that was gone although it could not have run out: until when it can still be
                    -- running (its post, else the newest post of the item before the line)
                    local ends
                    if maybe then
                        local of = post
                        if not of then
                            for _, p in ipairs(posts) do
                                if p.key == f[4] and p.t <= t then
                                    of = p
                                    break
                                end
                            end
                        end
                        ends = of and of.t + (POST_HOURS[of.duration or 3] or 24) * 3600 or nil
                    end
                    changes[#changes + 1] = { t = t, kind = kind, key = f[4], qty = qty, unit = unit,
                        aid = aid, sale = sale, any = kind == "ogone" or maybe, from = prev and prev - 60 or t - MAIL_LATE,
                        to = t + ((sale or maybe) and MAIL_LATE or 60), ends = ends }
                end
            end
        end
    end
    -- the sold rows of an auction are its newest sales: the lines logged of the same sales (an osold from a row, an
    -- opart from the count that fell) give way to them, the newest first; what is left of the lines are parts sold
    -- before, whose rows are gone
    for aid, units in pairs(soldAid) do
        local left = units
        for i = #changes, 1, -1 do
            if left <= 0 then break end
            local c = changes[i]
            if c.aid == aid and c.sale then
                local n = math_min(c.qty, left)
                c.qty, left = c.qty - n, left - n
            end
        end
    end
    -- each auction's post (FRV-471): the one whose line holds its ID first, then a post of the item at its price made
    -- before the list that had the auction, while it has an auction no other one took (a bid-only post's price can
    -- only have risen by a bid): auction IDs grow, so the newest whose first ID is not above the auction's own made
    -- it; the newest of all when no ID tells (an order of IDs not verified in game: without a fit by it, the newest)
    local postOf = {} -- aid -> its post
    for _, a in ipairs(auctions) do
        local post = byAid[a.aid]
        if post then
            postOf[a.aid], a.done = post, true
            post.taken = post.taken + 1
        end
    end
    for _, a in ipairs(auctions) do
        if not a.done then
            local id = Dec(a.aid)
            local pick, newest
            for _, p in ipairs(posts) do -- newest first
                if p.key == a.key and p.t <= a.seen and p.taken < p.auctions and p.unit
                    and (p.unit == a.price or (p.kind == "b" and a.price >= p.unit)) then
                    local first = p.aid and p.aid ~= "" and Dec(p.aid) or nil
                    newest = newest or p
                    if id and first and first <= id then
                        pick = p
                        break
                    end
                end
            end
            pick = pick or newest
            if pick then
                postOf[a.aid] = pick
                pick.taken = pick.taken + 1
            end
        end
    end
    local zero = 0 -- running rows that came without their seconds left
    for _, row in ipairs(rows) do
        local post = postOf[row.aid]
        if row.status == "s" then
            soldRows[#soldRows + 1] = { key = row.key, qty = row.qty, unit = row.unit, aid = row.aid, post = post }
        else
            if row.left <= 0 then zero = zero + 1 end
            -- its share of its post's deposit; one without its seconds left runs for its post's duration (FRV-470)
            local hours = post and (POST_HOURS[post.duration or 3] or 24)
            running[#running + 1] = { t = listT, key = row.key, qty = row.qty,
                deposit = post and DepositOf(post) * row.qty / math_max(post.qty, 1) or 0,
                ends = FM.OwnedRowEnds(listT, row.left, post and post.t, hours),
                unit = row.unit, post = post }
        end
    end
    if notes and listT then
        notes.list = { t = listT, full = owned.full, q = owned.q, rows = #running, zero = zero }
    end
    for _, c in ipairs(changes) do
        if c.aid then c.post = postOf[c.aid] end
    end
    -- the sales the list shows: each row is one sale, sold by the list (its mail goes out after it)
    for _, e in ipairs(soldRows) do
        changes[#changes + 1] = { t = listT, kind = "osold", key = e.key, qty = e.qty, unit = e.unit, aid = e.aid,
            sale = true, from = listT - 60, to = listT + MAIL_LATE, post = e.post }
    end
    for _, list in pairs(mails) do table_sort(list, function(a, b) return a.t < b.t end) end
    table_sort(changes, function(a, b) return a.t < b.t end)
    -- each change takes the oldest fitting mails of its item (ogone: a sale or a return)
    for _, c in ipairs(changes) do
        local need = c.qty
        for _, m in ipairs(mails[c.key] or {}) do
            if need <= 0 then break end
            if m.used < m.qty and m.t >= c.from and m.t <= c.to and (c.any or (not m.sale) == (not c.sale)) then
                local n = math_min(need, m.qty - m.used)
                m.used, need = m.used + n, need - n
            end
        end
        c.open = need
    end
    for _, post in ipairs(posts) do
        -- a post the list does not tell of (none, or asked for before the post's minute was over, FRV-470): its units
        -- that no auction of the list or of a change took still run (a commodity post's one auction takes all)
        if not asked or post.t + slack >= asked then
            local left = post.auctions > 1 and post.qty - post.taken or (post.taken > 0 and 0 or post.qty)
            if left > 0 then
                running[#running + 1] = { t = post.t, key = post.key, qty = left,
                    deposit = DepositOf(post) * left / math_max(post.qty, 1),
                    ends = post.t + (POST_HOURS[post.duration or 3] or 24) * 3600, unit = post.unit, post = post }
            end
        end
    end
    table_sort(running, function(a, b) return a.t < b.t end)
    -- what the other mails took off them since, and after them off the auctions that were gone from a list but can
    -- still be running (below): a sale's or a return's mail of the item sent after an auction's list or post (each
    -- from its own time: a post the list did not tell of can be older than it) is theirs, the oldest first
    local function Take(key, from, want)
        local got = 0
        for _, m in ipairs(mails[key] or {}) do
            if got >= want then break end
            if m.t >= from and m.used < m.qty then
                local n = math_min(want - got, m.qty - m.used)
                m.used, got = m.used + n, got + n
            end
        end
        return got
    end
    for _, a in ipairs(running) do
        local off = Take(a.key, a.t - 60, a.qty)
        if off > 0 then
            a.deposit = a.deposit * (a.qty - off) / a.qty
            a.qty = a.qty - off
        end
    end
    local since = listT or (running[1] and running[1].t)
    if since then
        for _, c in ipairs(changes) do
            if c.ends and c.open > 0 then c.open = c.open - Take(c.key, since - 60, c.open) end
        end
    end
    -- changes whose mail you haven't read and that weren't in the mailbox at the last look: on their way by mail (a
    -- return's mail goes out at once, a sale's up to MAIL_LATE after the list saw it). An auction that was gone from
    -- a list although it could not have run out keeps its units for as long as it can still be running: the list may
    -- have been a broken one, and a look into the mailbox that brings nothing of it back says nothing
    for _, c in ipairs(changes) do
        local running = c.ends and c.ends > now
        if c.open > 0 and (c.sale and lookT < c.t + MAIL_LATE or c.t > lookT or running) then
            if c.sale then
                -- the unit price (commodities) or the auction's buyout (one item), and a sold auction's deposit: its
                -- share of its post's (FRV-471)
                local post = c.kind == "osold" and c.post
                local deposit = post and DepositOf(post) * c.open / math_max(post.qty, 1) or 0
                local money = c.unit * c.open * (1 - AH_CUT) + deposit
                total = total + money
                if notes then notes.sold[#notes.sold + 1] = { key = c.key, qty = c.open, money = money } end
            else
                -- cancelled or gone (most likely expired): the units, the deposit is gone
                add(c.key, c.open, running and "auctions" or "mail")
                -- one that can still be running is for sale at its price (FRV-473)
                if running and notes and notes.running then
                    local post = c.post
                    notes.running[#notes.running + 1] = { key = c.key, qty = c.open, unit = c.unit,
                        deposit = post and DepositOf(post) / math_max(post.qty, 1) or nil,
                        commodity = post and post.kind == "c" or nil, post = post and post.t or nil }
                end
            end
        end
    end
    for _, a in ipairs(running) do
        if a.qty > 0 then
            if a.ends > now then
                add(a.key, a.qty, "auctions")
                total = total + a.deposit
                if notes then notes.deposits = notes.deposits + a.deposit end
                if notes and notes.running then
                    notes.running[#notes.running + 1] = { key = a.key, qty = a.qty, unit = a.unit,
                        deposit = a.post and a.deposit / a.qty or nil,
                        commodity = a.post and a.post.kind == "c" or nil, post = a.post and a.post.t or nil }
                end
            elseif a.ends >= lookT then
                add(a.key, a.qty, "mail") -- expired: coming back by mail, the deposit is gone
            end
        end
    end
    return total
end

-- Handed on to the files after this one
WP.Auctions = Auctions
