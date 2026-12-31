local _, FM = ...

-- What became of the units that left your bags for the AH (FRV-1010): the item tooltip's "You have" (FM.CostInfo,
-- trade/Cost.lua) and its line "Sold in the last 30 days", which the Selling row's tooltip shows too. The out book
-- (trade/Pool.lua, FM.PoolPosted) holds them until the mail of a sale is read or they are back in the bags, so by itself it
-- calls a unit "on the AH" that was sold hours ago. Here its units are told apart, for the logged-in character:
--   * ah: in an auction that runs now. The last list of your auctions and the posts since, without what the AH said
--     sold or expired (R.events nsold / nexpired), what you cancelled, what ran out and what a sale's mail tells
--   * sold: the AH said so (nsold, or a sold row of a list) and its mail was not read yet, so the unit is yours no more
--     from that moment on. An auction merely gone from a list before it could run out counts as sold until its
--     units are seen in the mailbox, or a complete look finds no sale mail when that had to be there (cancelled while Forever
--     Free Market did not run: 3 units of the maintainer's on 2026-12-25). Of a stack the AH's word tells no amount: the next list or the mail does
--   * mail: on its way back or in the mailbox: cancelled or expired since the last complete look into the mailbox, or in it
--     at that look
--   * ended: its time ran out, and nothing tells yet whether it sold: your next look into the mailbox does
-- What is left of the out book after a complete look into the mailbox is none of these: it is not shown as yours.
-- The sum never goes over the out book.
--
-- Sold in the last 30 days: the units of the sale mails (R.invoices) sent in that time plus the sold units above. A unit
-- counts once, however often it was listed. A sale's mail carries the minute of the sale or comes up to 2 hours after it
-- (880 sales of the maintainer's log), which is how a sale and its mail are matched.

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local table_concat = table.concat
local table_insert = table.insert
local table_sort = table.sort

local Dec = FM.Dec

local DAYS = 30
local MONTH = DAYS * 86400
local HOURS = { ["1"] = 2, ["2"] = 8, ["3"] = 24 } -- Blizzard's duration menu on Forever (scan/Ledger.lua)
local MINUTE = 60            -- the logs' stamps are minutes: a line of the same minute as a reading may be after it
local POST_IN_LIST = 120     -- a list holds a post when it was asked for this long after the post's minute (FRV-470)
local SLACK = 15 * 60        -- the clocks of mail stamps and list reads against each other
local MAIL_LATE = 130 * 60   -- a sale's mail is sent at most this long after the sale
local ROW_LIFE = 60 * 60     -- a sold row stays listed until its mail goes out, at most an hour
local SAME_MAIL = 2 * 60     -- a sold row logged twice: its two mail times are this close (scan/worth/)

---------------------------------------------------------------- the logs, by item

-- An index of a log, made again when the log changed. The logs are walked once per change, not once per hover
local kept = {}
local function Index(name, list, char, make)
    local k, n = kept[name], #list
    if not (k and k.realm == FM.realm and k.char == char and k.n == n and k.first == list[1] and k.last == list[n]
        and k.posts == FM.postsVersion and k.listings == FM.listingsVersion and k.data == FM.dataVersion) then
        k = { realm = FM.realm, char = char, n = n, first = list[1], last = list[n], posts = FM.postsVersion,
            listings = FM.listingsVersion, data = FM.dataVersion, made = make(list, char) }
        kept[name] = k
    end
    return k.made
end

local function Under(index, key)
    local e = index[key]
    if not e then
        e = {}
        index[key] = e
    end
    return e
end

-- The key an AH mail or the AH's word names (FM.MailKey), each name looked up once
local function KeyReader(r)
    local names, found
    return function(name)
        if type(name) ~= "string" or name == "" then return nil end
        names, found = names or (FM.KeptNameKeys or FM.NameKeys)(r), found or {}
        if found[name] == nil then found[name] = FM.MailKey(names, name) or false end
        return found[name] or nil
    end
end

-- The character's posts of the last 30 days: byAid[auction ID] and byKey[key] = { { aid, key, t, n, kind, ends }, ... }
local function ReadPosts(list, char)
    local out, since = { byAid = {}, byKey = {} }, FM.Now() - MONTH
    for i = #list, 1, -1 do
        local f = FM.Split(list[i], ",")
        local t = FM.Unstamp(f[1])
        if t and t < since then break end
        if t and f[2] == char and f[3] and f[3] ~= "" then
            local p = { aid = f[8] ~= "" and f[8] or nil, key = f[3], t = t, n = Dec(f[4]) or 1, kind = f[7],
                hours = HOURS[f[6]] or 24 }
            p.ends = t + p.hours * 3600
            if p.aid then out.byAid[p.aid] = p end
            local of = Under(out.byKey, p.key)
            of[#of + 1] = p
        end
    end
    return out
end

-- The character's sale mails: key -> { { t = when it was sent, n = units }, ... }, oldest first
local function ReadSales(list, char)
    local out, KeyOf = {}, KeyReader(FM.R())
    for _, line in ipairs(list) do
        if line:find(",seller,", 1, true) then
            local f = FM.Split(line, ",")
            local t = f[2] == char and f[3] == "seller" and FM.Unstamp(f[1])
            local key = t and KeyOf(f[4])
            if key then
                local of = Under(out, key)
                of[#of + 1] = { t = t, n = Dec(f[6]) or 1 }
            end
        end
    end
    for _, of in pairs(out) do table_sort(of, function(a, b) return a.t < b.t end) end
    return out
end

-- What the events tell of the character's auctions, by item: key -> { lines = the lists' and the cancels' lines, words =
-- [auction ID] = { kind = "nsold" or "nexpired", t } }
local LINES = { osold = true, opart = true, ogone = true, oexpire = true, ocancel = true }
local function EventReader(posts)
    return function(list, char)
        local out, KeyOf = {}, KeyReader(FM.R())
        local function Of(key)
            local e = Under(out, key)
            if not e.lines then e.lines, e.words = {}, {} end
            return e
        end
        for _, line in ipairs(list) do
            local kind = line:match("^[^,]*,[^,]*,([^,]*)")
            local word = kind == "nsold" or kind == "nexpired"
            if word or LINES[kind] then
                local f = FM.Split(line, ",")
                local t = f[2] == char and FM.Unstamp(f[1])
                if t and word and f[5] and f[5] ~= "" then
                    local post = posts.byAid[f[5]]
                    local key = post and post.key or KeyOf(f[4])
                    if key then Of(key).words[f[5]] = { kind = kind, t = t } end
                elseif t and not word and f[4] then
                    local lines = Of(f[4]).lines
                    lines[#lines + 1] = { kind = kind, t = t, n = Dec(f[5]) or 1, price = f[6],
                        aid = f[7] ~= "" and f[7] or nil, prev = FM.Unstamp(f[8]) or t, shown = f[9] == "s", nth = f[10],
                        mail = FM.Unstamp(f[11]) }
                end
            end
        end
        return out
    end
end

-- The rows of a list of your auctions (aid:key:qty:buyout:status:left, read from the end), by item, and every ID in it
local function ReadRows(text)
    local out = { byKey = {}, running = {}, listed = {} }
    for entry in text:gmatch("[^,]+") do
        local f = FM.Split(entry, ":")
        local n = #f
        if n >= 6 then
            local row = { aid = f[1], n = Dec(f[n - 3]) or 1, sold = f[n - 1] == "s", left = Dec(f[n]) or 0 }
            out.listed[row.aid] = true
            if not row.sold then
                out.running[row.aid] = row
                local of = Under(out.byKey, table_concat(f, ":", 2, n - 4))
                of[#of + 1] = row
            end
        end
    end
    return out
end

---------------------------------------------------------------- one item's units

local NONE = { lines = {}, words = {} }
local NO_ROWS = { byKey = {}, listed = {}, running = {} }

-- How many units of each of an item's posts the logs tell of by an auction ID (FRV-471's rule, scan/worth/): a post of n
-- item auctions holds the first one's ID alone, the others go to the newest post whose first ID is not above theirs, made
-- before they were seen; without a fit by ID to the newest that has room. auctions = { [ID] = when it was seen }
local function TakenOf(posts, auctions, byAid)
    local taken, rest = {}, {}
    for aid, seen in pairs(auctions) do
        local post = byAid[aid]
        if post then taken[post] = (taken[post] or 0) + 1 else rest[#rest + 1] = { id = Dec(aid) or 0, seen = seen } end
    end
    table_sort(rest, function(a, b) return a.id < b.id end)
    for _, a in ipairs(rest) do
        local pick, newest
        for _, p in ipairs(posts) do -- newest first
            if p.t <= a.seen + MINUTE and (taken[p] or 0) < (p.kind == "c" and 1 or p.n) then
                newest = newest or p
                if p.aid and (Dec(p.aid) or 0) <= a.id then
                    pick = p
                    break
                end
            end
        end
        pick = pick or newest
        if pick then taken[pick] = (taken[pick] or 0) + 1 end
    end
    return taken
end

-- Adds what one ledger (your faction's Auction House or a neutral one) tells of an item to sum:
--   out    the auctions that run or ran out without a word: { { n, t = when they were known to run, ends }, ... }
--   back   the units cancelled or expired since the last complete look into the mailbox (looked)
--   sales  { { n, from, to = when its mail can have been sent, t, weak = only gone from a list }, ... }
local function Collect(ledger, i, key, char, now, looked, sum)
    local posts = Index("posts" .. i, type(ledger.posts) == "table" and ledger.posts or {}, char, ReadPosts)
    local events = Index("events" .. i, type(ledger.events) == "table" and ledger.events or {}, char, EventReader(posts))[key] or NONE
    local snap = type(ledger.owned) == "table" and ledger.owned[char]
    local readT = type(snap) == "table" and type(snap.t) == "number" and snap.t or nil
    local rows = readT and FM.KeptOf("unitRows" .. i, char, type(snap.list) == "string" and snap.list or "", ReadRows) or NO_ROWS
    -- the list tells of the posts it was asked for after (FRV-470); one taken incomplete tells of none
    local partial = readT and snap.full == 0
    local asked = readT and (partial and 0 or type(snap.q) == "number" and snap.q or readT)
    local slack = readT and type(snap.q) == "number" and POST_IN_LIST or MINUTE
    local words, byAid, mine = events.words, posts.byAid, posts.byKey[key] or {}
    local auctions = {} -- every auction of the item that something tells of -> when it was seen
    local function Seen(aid, t)
        if aid then auctions[aid] = math_max(auctions[aid] or 0, t) end
    end
    local function Since(t) return not looked or t + MINUTE > looked end
    local function Out(n, t, ends)
        if n > 0 then sum.out[#sum.out + 1] = { n = n, t = t, ends = ends } end
    end
    local function Sale(n, from, to, t, weak)
        sum.sales[#sum.sales + 1] = { n = n, from = from, to = to, t = t, weak = weak or false }
    end
    -- an auction ends once: of its lines "gone" and "cancelled" only the newest tells it (one before it was an incomplete
    -- list's), and none when a part of it sold after the line (the auction ran on) or a sold row shows
    -- its one unit
    local many, ending, sold = {}, {}, {}
    local function Many(aid, n)
        if aid and n > 1 then many[aid] = math_max(many[aid] or 0, n) end
    end
    for _, row in ipairs(rows.byKey[key] or {}) do Many(row.aid, row.n) end
    for _, e in ipairs(events.lines) do
        Many(e.aid, e.n)
        if e.aid and (e.shown or e.kind == "opart") then
            sold[e.aid] = sold[e.aid] or e.shown
            -- a sold row can be logged again long after its sale: its mail, due an hour after the sale, tells when that was
            local over = ending[e.aid]
            if over and e.prev > over.t and (not e.shown or e.mail and e.mail - ROW_LIFE > over.t + SAME_MAIL) then
                ending[e.aid] = nil
            end
        elseif e.aid then
            ending[e.aid] = e
        end
    end
    -- the units of a stack (one auction of several units, of which the AH's word "sold" tells no amount), nil for a single
    -- one. A stack posted as the AH closed has no auction ID in its line: a word at time t no other post explains is its
    local function StackOf(aid, t)
        local post = byAid[aid]
        if post then return post.kind == "c" and post.n > 1 and post.n or nil end
        if many[aid] then return many[aid] end
        for _, p in ipairs(mine) do
            if p.kind == "c" and not p.aid and p.n > 1 and p.t <= t + MINUTE and t <= p.ends + MINUTE then return p.n end
        end
    end
    -- the AH's word on an auction of n units, as far as it tells all of them: that it expired, or that a single unit sold
    local function Word(aid, n)
        local word = aid and words[aid]
        if word and (word.kind == "nexpired" or n == 1 and not StackOf(aid, word.t)) then return word end
    end
    local function Ended(e)
        return not e.aid or ending[e.aid] == e and not rows.running[e.aid] and not (sold[e.aid] and not StackOf(e.aid, e.t))
    end

    -- the last list's running rows
    for _, row in ipairs(rows.byKey[key] or {}) do
        local post = byAid[row.aid]
        Seen(row.aid, readT)
        local word = Word(row.aid, row.n)
        if word then
            word.n = row.n
        else
            Out(row.n, readT, FM.OwnedRowEnds(readT, row.left, post and post.t, post and post.hours))
        end
    end

    -- what the lists saw change, and your cancels
    local told, logged = {}, {}
    for _, e in ipairs(events.lines) do
        Seen(e.aid, e.shown and e.t or e.prev)
        local word = Word(e.aid, e.n)
        if e.kind == "ocancel" then
            -- (the AH says no word on a cancelled auction: one it says sold or expired was none, an incomplete list lacked it)
            if word then word.n = e.n elseif Ended(e) and Since(e.t) then sum.back = sum.back + e.n end
        elseif e.kind == "osold" and e.shown then
            -- a row logged twice counts once (a list that lacked it came in between)
            local id = table_concat({ e.aid or "", e.n, e.price or "", e.nth or "" }, ":")
            local twice = false
            for _, was in ipairs(Under(logged, id)) do
                if e.mail and was.mail then
                    twice = twice or math_abs(e.mail - was.mail) <= SAME_MAIL
                else
                    twice = twice or e.t - was.t <= ROW_LIFE
                end
            end
            if not twice then
                table_insert(logged[id], e)
                Sale(e.n, e.prev - SLACK, (e.mail or e.t + ROW_LIFE) + SLACK, e.t)
            end
            if word and e.aid then told[e.aid] = true end
        elseif e.kind == "opart" then
            Sale(e.n, e.prev - SLACK, e.t + SLACK, e.t, true)
        elseif Ended(e) then
            -- gone from a list; the AH's word tells it below, by its own time (the line can be an older, incomplete list's)
            local post = e.aid and byAid[e.aid]
            if word then
                word.n = e.n
            elseif e.kind == "osold" and not (partial and math_abs(readT - e.t) <= MINUTE) then
                Sale(e.n, e.prev - SLACK, e.t + MAIL_LATE, e.t, true)
            else
                -- it may have run out; one an incomplete list lacks runs on
                Out(e.n, e.prev, e.kind == "osold" and (post and post.ends or e.prev + 86400) or e.t)
            end
        end
    end

    -- the AH's words nothing else told
    for aid, word in pairs(words) do
        local stack = StackOf(aid, word.t)
        if word.kind == "nexpired" then
            Seen(aid, word.t)
            if Since(word.t) then sum.back = sum.back + (word.n or stack or 1) end
        elseif not stack then
            Seen(aid, word.t)
            if not told[aid] then Sale(1, word.t - SLACK, word.t + MAIL_LATE, word.t) end
        end
    end

    -- the posts' auctions that nothing above told of: they run while the list does not tell of the post, else they were over
    -- when it was asked for (no list ever held them: posted as the AH closed)
    local taken = TakenOf(mine, auctions, byAid)
    for _, p in ipairs(mine) do
        sum.posted = true
        local got = taken[p] or 0
        local ends = (not asked or p.t + slack >= asked) and p.ends or math_min(p.ends, asked)
        Out(p.kind == "c" and (got > 0 and 0 or p.n) or math_max(0, p.n - got), p.t, ends)
    end
end

-- The units of an item the logged-in character has out (the kinds above) and what it sold: { ah, mail, ended, sold =
-- sold with the mail not read yet, sales = units sold in the last 30 days, those included, posted = whether it was
-- posted in that time }
function FM.UnitsOut(key)
    local r, char, now = FM.R(), FM.PlayerName(), FM.Now()
    local looked, held
    if FM.PoolMailed then looked, held = FM.PoolMailed(key) end
    local sum = { out = {}, back = held or 0, sales = {}, posted = false }
    for i, ledger in ipairs(FM.Ledgers(r)) do Collect(ledger, i, key, char, now, looked, sum) end

    -- each mail takes the units of the sales it can be of, the sure ones first and of them the one whose mail is due first;
    -- then those of an auction nothing told a sale of (it sold while you were offline, or it is a stack's part), the one that
    -- ended first first
    table_sort(sum.sales, function(a, b)
        if a.weak ~= b.weak then return not a.weak end
        if a.to ~= b.to then return a.to < b.to end
        return a.from < b.from
    end)
    table_sort(sum.out, function(a, b)
        if a.ends ~= b.ends then return a.ends < b.ends end
        return a.t < b.t
    end)
    local sales = 0
    for _, mail in ipairs(Index("sales", type(r.invoices) == "table" and r.invoices or {}, char, ReadSales)[key] or {}) do
        local left = mail.n
        if mail.t >= now - MONTH then sales = sales + left end
        local function Take(from, to, of)
            if from <= mail.t and mail.t <= to then
                local take = math_min(left, of.n)
                of.n, left = of.n - take, left - take
            end
        end
        for _, s in ipairs(sum.sales) do Take(s.from, s.to, s) end
        for _, o in ipairs(sum.out) do Take(o.t - MINUTE, o.ends + MAIL_LATE, o) end
    end

    -- the units left, within the out book: running, sold by a word or a sold row, back, gone from a list, ended
    local running, open, surely, maybe = 0, 0, 0, 0
    for _, o in ipairs(sum.out) do
        if o.ends > now then
            running = running + o.n
        elseif not looked or o.ends + MINUTE > looked then
            open = open + o.n
        end
    end
    for _, s in ipairs(sum.sales) do
        if not s.weak then
            if s.t >= now - MONTH then surely = surely + s.n end
        elseif not looked or looked < s.t + MAIL_LATE then
            maybe = maybe + s.n
        end
    end
    local book = FM.PoolPosted and FM.PoolPosted(key)
    local rest = book and math_floor(book.n + 0.5) or 0
    local function Of(n)
        n = math_min(rest, n)
        rest = rest - n
        return n
    end
    local ah, sold, mail = Of(running), Of(surely), Of(sum.back)
    sold = sold + Of(maybe)
    return { ah = ah, mail = mail, ended = looked and Of(open) or rest, sold = sold, sales = sales + sold, posted = sum.posted }
end

-- "Sold in the last 30 days", "9 of 12 (75%)": the units the logged-in character sold, of those and the ones it still has
-- for sale (info = FM.CostInfo's answer, asked when not given). Units used, worn or mailed to another character are in
-- neither number. nil for an item it neither sold nor posted in that time
function FM.SoldLine(key, info)
    info = info or FM.CostInfo and FM.CostInfo(key)
    local out = info and info.out
    if not out or out.sales <= 0 and not (out.posted and info.n > 0) then return nil end
    local all = out.sales + info.n
    return "Sold in the last " .. DAYS .. " days", ("%s of %s (%d%%)"):format(FM.FormatCount(out.sales), FM.FormatCount(all),
        math_floor(100 * out.sales / all + 0.5))
end
