local _, FM = ...

-- What became of the units that left your bags for the AH (FRV-1010): the item tooltip's "You have" (FM.CostInfo,
-- trade/Cost.lua) and its line "Sold in the last 30 days", which the Selling row's tooltip shows too. The out book
-- (trade/Pool.lua, FM.PoolPosted) holds them until the mail of a sale is read or they are back in the bags, so by itself it
-- calls a unit "on the AH" that was sold hours ago. Here its units are told apart, for the logged-in character:
--   * ah: in an auction that runs now. The last list of your auctions and the posts since, without what the AH said
--     sold or expired (R.events nsold / nexpired), what you cancelled and what ran out. A post without its auction ID may
--     be one the AH refused: it counts only as far as the out book holds its units
--   * sold: the AH said so (nsold, or a sold row of a list) and its mail was not read yet, so the unit is yours no more
--     from that moment on. An auction merely gone from a list before it could run out counts as sold until your mailbox was
--     read completely after it: without a sale mail there it was none (cancelled while Forever Free Market did not run: 3
--     units of the maintainer's on 2026-12-25). Of a stack the AH's word tells no amount: the next list or the mail does
--   * mail: on its way back or in the mailbox: cancelled or expired since the last complete look into the mailbox, or in it
--     at that look
--   * ended: its time ran out, and nothing tells yet whether it sold: your next look into the mailbox does
-- What is left of the out book after a complete look into the mailbox is none of these: it is not shown as yours.
-- The sum never goes over the out book, but for auctions known to run whose units it never held (posted before the pool
-- started).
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
local SLACK = 15 * 60        -- the clocks of mail stamps and list reads against each other
local MAIL_LATE = 130 * 60   -- a sale's mail is sent at most this long after the sale
local ROW_LIFE = 60 * 60     -- a sold row stays listed until its mail goes out, at most an hour
local SAME_MAIL = 2 * 60     -- a sold row logged twice: its two mail times are this close (scan/Worth.lua)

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
        names, found = names or FM.NameKeys(r), found or {}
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
local NO_ROWS = { byKey = {}, running = {}, listed = {} }

-- Adds what one ledger (your faction's Auction House or a neutral one) tells of an item to sum: ah, sure (of those the
-- ones an auction ID or a list proves), back and open (came back, ended without a word, both since the last complete look
-- into the mailbox, looked), sales = { { n, from, to = when its mail can have been sent, t, weak }, ... }
local function Collect(ledger, i, key, char, now, looked, sum)
    local posts = Index("posts" .. i, type(ledger.posts) == "table" and ledger.posts or {}, char, ReadPosts)
    local events = Index("events" .. i, type(ledger.events) == "table" and ledger.events or {}, char, EventReader(posts))[key] or NONE
    local snap = type(ledger.owned) == "table" and ledger.owned[char]
    local readT = type(snap) == "table" and type(snap.t) == "number" and snap.t or nil
    local rows = readT and FM.KeptOf("unitRows" .. i, char, type(snap.list) == "string" and snap.list or "", ReadRows) or NO_ROWS
    local words = events.words
    local function Since(t) return not looked or t + MINUTE > looked end
    local function Ended(n, t)
        if n > 0 and Since(t) then sum.open = sum.open + n end
    end

    -- the last list's running rows
    for _, row in ipairs(rows.byKey[key] or {}) do
        local word, post = words[row.aid], posts.byAid[row.aid]
        local ends = FM.OwnedRowEnds(readT, row.left, post and post.t, post and post.hours)
        -- (the AH's word of the list's own minute counts too; of a stack that sold it tells no amount)
        if word and word.t >= readT - MINUTE and (word.kind == "nexpired" or row.n == 1) then
            word.n = row.n
        elseif ends <= now then
            Ended(row.n, ends)
        else
            sum.ah, sum.sure = sum.ah + row.n, sum.sure + row.n
        end
    end

    -- what a list held once: its line says so, and the auctions posted with it were in that list too
    local cancelled, seen = {}, {}
    for _, e in ipairs(events.lines) do
        if e.aid then seen[e.aid] = true end
        if e.kind == "ocancel" and e.aid then cancelled[e.aid] = true end
    end
    -- single auctions of a post of several have IDs of their own, which its line does not hold: the words on such ones
    local others = {}
    for aid, word in pairs(words) do
        if not rows.listed[aid] and not posts.byAid[aid] then others[#others + 1] = word end
    end
    -- the posts no list holds yet, the oldest last (a post of the list's own minute is told apart by its auction ID)
    for _, p in ipairs(posts.byKey[key] or {}) do
        local word = p.aid and words[p.aid]
        if word and p.kind ~= "i" then word.n = word.n or p.n end
        if (not readT or p.t >= readT - MINUTE) and not (p.aid and (rows.listed[p.aid] or seen[p.aid])) then
            local left, single = p.n, p.kind == "i"
            if word and (word.kind == "nexpired" or single or p.n == 1) then
                left = single and left - 1 or 0
            end
            local sure = p.aid and (single and left - (p.n - 1) or left) or 0
            for _, other in ipairs(others) do
                if single and left > sure and not other.taken and other.t >= p.t - MINUTE then
                    other.taken, left = true, left - 1
                end
            end
            if p.ends <= now then
                Ended(left, p.ends)
            else
                sum.ah, sum.sure = sum.ah + left, sum.sure + math_min(sure, left)
            end
        end
    end
    for _, word in ipairs(others) do word.taken = nil end

    -- the events: sales, and what came back
    local function Sale(n, from, to, t, weak)
        sum.sales[#sum.sales + 1] = { n = n, from = from, to = to, t = t, weak = weak }
    end
    local told, logged = {}, {}
    for _, e in ipairs(events.lines) do
        local word = e.aid and words[e.aid]
        if e.kind == "ocancel" then
            if Since(e.t) then sum.back = sum.back + e.n end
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
            if e.aid then told[e.aid] = true end
        elseif not (e.aid and rows.running[e.aid]) or e.kind == "opart" then
            -- gone from a list, or a part of a stack whose sold row no list showed
            if e.kind == "osold" or e.kind == "opart" or word and word.kind == "nsold" then
                Sale(e.n, e.prev - SLACK, e.t + SLACK, e.t, not (word and word.kind == "nsold"))
                if e.aid then told[e.aid] = true end
            elseif not word then
                Ended(e.n, e.t)
            end
        end
    end
    for aid, word in pairs(words) do
        local post = posts.byAid[aid]
        if word.kind == "nexpired" then
            if Since(word.t) then sum.back = sum.back + (word.n or 1) end
        elseif not told[aid] and not cancelled[aid] and (word.n or 1) == 1 and not (rows.running[aid] and rows.running[aid].n > 1)
            and not (post and post.kind == "c" and post.n > 1) then
            Sale(1, word.t - SLACK, word.t + MAIL_LATE, word.t)
        end
    end
end

-- The units of an item the logged-in character has out (the kinds above) and what it sold: { ah, mail, ended, sold =
-- sold with the mail not read yet, sales = units sold in the last 30 days, those included, posted = whether it was
-- posted in that time }
function FM.UnitsOut(key)
    local r, char, now = FM.R(), FM.PlayerName(), FM.Now()
    local looked, held
    if FM.PoolMailed then looked, held = FM.PoolMailed(key) end
    local sum = { ah = 0, sure = 0, back = held or 0, open = 0, sales = {} }
    local posted = false
    for i, ledger in ipairs(FM.Ledgers(r)) do
        Collect(ledger, i, key, char, now, looked, sum)
        for _, p in ipairs(Index("posts" .. i, type(ledger.posts) == "table" and ledger.posts or {}, char, ReadPosts).byKey[key] or {}) do
            posted = posted or p.t >= now - MONTH
        end
    end

    -- each mail takes the units of the sales it can be of, the oldest first; the units left are sold with their mail to come
    local mails = Index("sales", type(r.invoices) == "table" and r.invoices or {}, char, ReadSales)[key] or {}
    table_sort(sum.sales, function(a, b) return a.from < b.from end)
    local sales = 0
    for _, mail in ipairs(mails) do
        local left = mail.n
        if mail.t >= now - MONTH then sales = sales + left end
        for _, s in ipairs(sum.sales) do
            if left <= 0 or s.from > mail.t then break end
            if s.n > 0 and mail.t <= s.to then
                local take = math_min(left, s.n)
                s.n, left = s.n - take, left - take
            end
        end
    end
    local sold = 0
    for _, s in ipairs(sum.sales) do
        if s.t >= now - MONTH and not (s.weak and looked and looked >= s.t + MINUTE) then sold = sold + s.n end
    end

    local book = FM.PoolPosted and FM.PoolPosted(key)
    local out = book and math_floor(book.n + 0.5) or 0
    local ah = math_min(sum.ah, math_max(out, sum.sure))
    sold = math_min(sold, math_max(0, out - ah))
    local rest = math_max(0, out - ah - sold)
    local mail = math_min(rest, sum.back)
    rest = rest - mail
    return { ah = ah, mail = mail, ended = looked and math_min(rest, sum.open) or rest, sold = sold, sales = sales + sold,
        posted = posted }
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
