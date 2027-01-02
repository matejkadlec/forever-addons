local _, FM = ...

-- Your listings of items sold per auction whose price was answered within minutes (FRV-1020): R.answered, oldest first,
-- "t,key,unit,units,minutes,others,sign[,sold,end]":
--   t        the minute it was noticed (since FM.EPOCH); minutes = how long after the post, at most QUICK
--   unit     your price, units = the units you posted
--   others   the units of others at that price or cheaper then, empty when no view tells
--   sign     "o" a view of the item shows more units of others at a price up to yours than the view before it did, while
--            yours still stands; "c" you cancelled it
--   sold,end added once the listing is over and your auctions and mail were read: the units that sold and "s" all of them,
--            "c" you cancelled the rest, "e" the rest came back
-- One line a listing, its first sign (posts of one minute at one price are one). The feed's records, 30 to 60 minutes apart,
-- cannot see such a fight, your own listings do. It is read from what happens anyway, your posts, your cancels and the
-- answers of searches (yours, the Selling tab's after a post, the Undercut scan of Cancelling): it never searches or scans
-- itself. It names no seller. At most FM.LIMITS.answeredMax lines of the last FM.LIMITS.answeredDays days
-- A key whose auctions differ by their "of the ..." is told only by your cancels: others' units may be of another one. Not
-- at a neutral Auction House, whose market no price of the marketplace goes by
-- The same signs mark the item for 3 days (FRV-1023): R.answeredMarks[key] = "t,n[,from[,part]]", the minute of the sign it
-- goes by (the last one, until the log tells more) and how many count; from = the minute of its first sign, so that none from
-- before a "Forget" comes back (a mark of a version before 1.287 has none); part = the % of that sign's listing that did not
-- sell, where some of it did. While it stands the Confidence and the price rule (trade/Confidence.lua) count others near their
-- cheapest price as standing under yours; it leaves at its end or by "Forget: answered within minutes" in a row's menu
-- A sign whose listing sold out is none (FRV-1358): others came, and buyers took yours all the same. Rejudge

local Enc, Dec = FM.Enc, FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove

local QUICK = 30             -- minutes after a post in which a sign counts (FRV-1015)
local BEFORE = 30 * 60       -- a view older than this at the post tells nothing of what came after it (seconds)
local VIEW_AGE = 90 * 60     -- the units of others at a cancel: from a view of at most this age (seconds)
local SETTLE = 5 * 1440      -- the record of your listings holds none older than this (minutes)
local MARK_FULL = 24         -- hours after the last sign in which an item's mark counts whole ...
local MARK_GONE = 72         -- ... from there evenly less, until it is gone

local function Minute(seconds) return math_floor((seconds - FM.EPOCH) / 60) end

-- The post of the last QUICK minutes that made an auction of yours (its item, unit price and number), its fields and its
-- minute; nil when an older one did. A line has the number of the post's first auction, and numbers rise with time: of the
-- posts of the item at that price it is the newest one whose number is not above the auction's, one of a single auction only
-- with that very number. One whose number the AH never told is nobody's. aid nil: not known, the newest of them
local function PostOf(r, nowMinutes, char, key, unit, aid)
    local posts = type(r.posts) == "table" and r.posts or {}
    for i = #posts, 1, -1 do
        local f = FM.Split(posts[i], ",")
        local t = Dec(f[1])
        if t and nowMinutes - t > QUICK then return nil end
        if t and t <= nowMinutes and f[7] == "i" and f[2] == char and f[3] == key and Dec(f[5]) == unit then
            local first = Dec(f[8])
            if not aid or first and (first == aid or first < aid and (Dec(f[4]) or 1) > 1) then return f, t end
        end
    end
end

-- Units of others at a price or cheaper in a view
local function UpTo(ladder, price)
    local n = 0
    for _, level in ipairs(ladder) do
        if level[1] <= price then n = n + level[2] end
    end
    return n
end

-- Whether a view holds more units of others at a price up to this one than the view before it: by the level, not by auction
-- ID, since a row of several auctions changes its ID when one of them sells
local function Arrived(was, now, price)
    local had = {}
    for _, level in ipairs(was) do had[level[1]] = level[2] end
    for _, level in ipairs(now) do
        if level[1] <= price and level[2] > (had[level[1]] or 0) then return true end
    end
    return false
end

-- Whether a listing (its key, unit price as written and the minute of its post) has its line already
local function Known(log, key, unit, posted)
    for i = #log, 1, -1 do
        local f = FM.Split(log[i], ",")
        local t = Dec(f[1]) or 0
        if t < posted then return false end
        if f[2] == key and f[3] == unit and t - (Dec(f[5]) or 0) == posted then return true end
    end
    return false
end

-- Drops the lines over the limit and those too old
local function Prune(log, nowMinutes)
    local n = #log
    local first, oldest = math_max(1, n - FM.LIMITS.answeredMax + 1), nowMinutes - FM.LIMITS.answeredDays * 1440
    while first <= n and (Dec(log[first]:match("^[^,]*")) or 0) < oldest do first = first + 1 end
    if first == 1 then return end
    for i = 1, n do log[i] = log[i + first - 1] end
end

-- Writes the line of a post (its fields, its minute); returns it, nil when the listing has one
local function Note(r, f, posted, nowMinutes, others, sign)
    if type(r.answered) ~= "table" then r.answered = {} end
    local log = r.answered
    if Known(log, f[3], f[5], posted) then return nil end
    local line = table_concat({ Enc(nowMinutes), f[3], f[5], f[4], Enc(nowMinutes - posted), others and Enc(others) or "",
        sign }, ",")
    log[#log + 1] = line
    Prune(log, nowMinutes)
    return line
end

---------------------------------------------------------------- the mark of an item (FRV-1023)

-- The minute of the sign a mark goes by, how many count, the whole hours since, the minute of its first one (nil: not known)
-- and the part of the sign's listing that did not sell (1: all of it); nil without one or once it is over
local function MarkOf(r, key, nowMinutes)
    local marks = r.answeredMarks
    local mark = type(marks) == "table" and marks[key]
    if type(mark) ~= "string" then return nil end
    local f = FM.Split(mark, ",")
    local t = Dec(f[1])
    local hours = t and math_max(0, math_floor((nowMinutes - t) / 60))
    if not t or hours >= MARK_GONE then return nil end
    local part = f[4] and Dec(f[4])
    return t, Dec(f[2]) or 1, hours, f[3] and Dec(f[3]), part and part / 100 or 1
end

-- The marks that are over go
local function PruneMarks(r, nowMinutes)
    if type(r.answeredMarks) ~= "table" then return end
    for key in pairs(r.answeredMarks) do
        if not MarkOf(r, key, nowMinutes) then r.answeredMarks[key] = nil end
    end
end

-- How much a sign of so many whole hours ago counts
local function Fresh(hours) return math_min(1, (MARK_GONE - hours) / (MARK_GONE - MARK_FULL)) end

-- A sign: the mark starts, or its time starts again. Returns what stood before (nil: none) and what stands now
local function Mark(r, key, nowMinutes)
    PruneMarks(r, nowMinutes)
    if type(r.answeredMarks) ~= "table" then r.answeredMarks = {} end
    local _, signs, _, from = MarkOf(r, key, nowMinutes)
    local was = r.answeredMarks[key]
    if not was then from = nowMinutes end
    local now = Enc(nowMinutes) .. "," .. Enc((signs or 0) + 1) .. (from and "," .. Enc(from) or "")
    r.answeredMarks[key] = now
    return was, now
end

-- The marks by how the listings of their signs ended (FRV-1358): a sign counts by the part of its listing that did not sell, so
-- one whose listing sold out is none, and the mark goes by the one that weighs the most now: its time, its part, the number
-- of those that count. None counts: the mark ends. A running listing counts whole, as one whose end is not known. The log
-- tells it all anew each time, so the marks an older version saved are judged with the first record of your listings; a mark
-- none of whose listings sold anything stays as it is
local function Rejudge(r, nowMinutes)
    local marks, signs = r.answeredMarks, {}
    if type(marks) ~= "table" or not next(marks) then return end
    for i = #r.answered, 1, -1 do -- (the newest first)
        local f = FM.Split(r.answered[i], ",")
        local t = Dec(f[1]) or 0
        if nowMinutes - t >= MARK_GONE * 60 then break end
        if marks[f[2]] then
            local units, list = math_max(1, Dec(f[4]) or 1), signs[f[2]] or {}
            signs[f[2]] = list
            list[#list + 1] = { t = t, posted = t - (Dec(f[5]) or 0), part = math_max(0, 1 - (f[8] and Dec(f[8]) or 0) / units) }
        end
    end
    for key, list in pairs(signs) do
        local last, count, _, from, was = MarkOf(r, key, nowMinutes)
        local best, weight, n, sold, renewed = nil, 0, 0, was and was < 1, false
        for i, sign in ipairs(last and list or {}) do
            -- (a mark without its first sign's minute: as many of the newest as it had)
            if from and sign.t < from or not from and i > count then break end
            sold = sold or sign.part < 1
            local t = sign.t
            -- (a sign renewed while its listing had its line already: the mark alone has the later minute)
            if not renewed and last >= sign.posted and last <= sign.posted + QUICK then t, renewed = math_max(t, last), true end
            if sign.part > 0 then
                n = n + 1
                local w = sign.part * Fresh(math_max(0, math_floor((nowMinutes - t) / 60)))
                if w > weight then best, weight = { t = t, part = sign.part }, w end
            end
            sign.first = sign.t
        end
        if sold then
            local first = from
            for i = #list, 1, -1 do first = first or list[i].first end
            local part = best and best.part < 1 and math_max(1, math_floor(best.part * 100 + 0.5))
            marks[key] = best and table_concat({ Enc(best.t), Enc(n), Enc(first), part and Enc(part) or nil }, ",") or nil
        end
    end
end

-- What an item's mark says at now (time()): { t (the sign it goes by, time()), hours (whole ones since), signs, part (of that
-- sign's listing, which did not sell), weight (1, from 24 hours on evenly less, none at 72; x the part), till (its end, time()) };
-- nil without one
function FM.AnsweredMark(key, now)
    local t, signs, hours, _, part = MarkOf(FM.R(), key, Minute(now))
    if not t then return nil end
    return { t = FM.EPOCH + t * 60, hours = hours, signs = signs, part = part, weight = part * Fresh(hours),
        till = FM.EPOCH + (t + MARK_GONE * 60) * 60 }
end

-- "others answer your price within minutes, seen 2h ago"; where the mark alone leaves no price, the line under it says how to
-- drop it
FM.ANSWERED_SEEN = "others answer your price within minutes"
FM.ANSWERED_DROP = "\"Forget: answered within minutes\" in the row's menu drops this."
function FM.AnsweredSeen(mark)
    return string_format("%s, seen %s ago", FM.ANSWERED_SEEN,
        mark.hours < 1 and "under 1h" or FM.FormatAge(mark.hours * 3600))
end

-- The same with how long it counts: "... seen 2h ago (counted until 12/26 14:00)"
function FM.AnsweredText(mark)
    return string_format("%s (counted until %s %s)", FM.AnsweredSeen(mark), FM.FormatDate(mark.till, true), date("%H:%M", mark.till))
end

-- A complete answer of an item came (the live entries of scan/Search.lua): was = the one before it, nil without one
local function View(key, was, entry)
    if FM.openHouse or not was or entry.kind ~= "i" or was.kind ~= "i" or FM.HasVariants(key) then return end
    local r, nowMinutes, char, seen = FM.R(), Minute(entry.t), FM.PlayerName(), false
    for _, e in ipairs(entry.list) do
        if e.own then
            -- (a row you share with others has no number, scan/Search.lua)
            local f, posted = PostOf(r, nowMinutes, char, key, e.unit, e.ownID)
            if f and was.t >= FM.EPOCH + posted * 60 - BEFORE and Arrived(was.ladder, entry.ladder, e.unit) then
                Note(r, f, posted, nowMinutes, UpTo(entry.ladder, e.unit), "o")
                seen = true
            end
        end
    end
    if seen then Mark(r, key, nowMinutes) end -- (also one of a listing that has its line: each sign renews it)
end

-- An error here leaves the rest of the search's answer going
function FM.AnsweredView(key, was, entry)
    local ok, err = pcall(View, key, was, entry)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- [auction ID] = what its cancel wrote this session, since the AH's word can still make it a sale: the line, and { key, was,
-- now } of the item's mark
local cancelLines, cancelMarks = {}, {}

-- The mark without the sign of a cancel that was none: as it stood before, or one sign less when others came since
local function Unmark(r, c)
    local marks = r.answeredMarks
    local mark = type(marks) == "table" and marks[c.key]
    if not mark then return end
    if mark == c.now then
        marks[c.key] = c.was
        return
    end
    local f = FM.Split(mark, ",")
    local signs = (Dec(f[2]) or 1) - 1
    f[2] = Enc(signs)
    marks[c.key] = signs > 0 and table_concat(f, ",") or nil
end

-- "Forget: answered within minutes" of a row's menu: the item counts as any other until the next sign
function FM.AnsweredForget(key)
    local marks = FM.R().answeredMarks
    if type(marks) == "table" then marks[key] = nil end
    for aid, c in pairs(cancelMarks) do
        if c.key == key then cancelMarks[aid] = nil end
    end
    FM.listingsVersion = (FM.listingsVersion or 0) + 1 -- what your listings tell changed (an input of the picks and the tooltips)
end

-- AUCTION_CANCELED of an auction (scan/OpenCancels.lua, FM.CancelHeard; r: its house's data): your cancel, whose line the
-- ledger just wrote (R.events), or (cancel false) a sale or an expiry
function FM.AnsweredCancel(r, aid, cancel)
    if not cancel then
        local line, log = cancelLines[aid], r.answered
        if cancelMarks[aid] then Unmark(r, cancelMarks[aid]) end
        cancelLines[aid], cancelMarks[aid] = nil, nil
        for i = line and type(log) == "table" and #log or 0, 1, -1 do
            if log[i] == line then
                table_remove(log, i)
                break
            end
        end
        return
    end
    local event = type(r.events) == "table" and FM.Split(r.events[#r.events], ",") or {}
    if r ~= FM.R() or event[3] ~= "ocancel" or event[7] ~= aid then return end
    local key, unit, now = event[4], Dec(event[6]), FM.Now()
    local f, posted = PostOf(r, Minute(now), event[2], key, unit, Dec(aid) or 0)
    if not f then return end
    local live = not FM.HasVariants(key) and (FM.HomeLive("live") or {})[key]
    local others = live and now - live.t <= VIEW_AGE and UpTo(live.ladder, unit) or nil
    cancelLines[aid] = Note(r, f, posted, Minute(now), others, "c")
    local was, mark = Mark(r, key, Minute(now))
    cancelMarks[aid] = { key = key, was = was, now = mark }
end

-- How the listings of the lines ended, from the record of your listings (trade/Listings.lua, whenever it is built), and the
-- marks by it
local function Settle(log, book)
    for i = #log, 1, -1 do
        local f = FM.Split(log[i], ",")
        local t = Dec(f[1]) or 0
        if t < book.now - SETTLE then return end
        local posted = t - (Dec(f[5]) or 0)
        for _, L in ipairs(not f[8] and book.byKey[f[2]] or {}) do
            if L.kind == "i" and L.t == posted and Enc(L.unit) == f[3] then
                local out = L.sold >= L.n -- (sold out ends it, however long it had left)
                if not L.waits and (out or not L.open and (book.looked[L.char] or 0) >= L.finish) then
                    local how = out and "s" or L.cancelled > 0 and "c" or "e"
                    log[i] = log[i] .. "," .. Enc(L.sold) .. "," .. how
                end
                break
            end
        end
    end
end
function FM.AnsweredSettle(book, r)
    local log = r.answered
    if type(log) == "table" and log[1] then
        Prune(log, book.now)
        Settle(log, book)
        Rejudge(r, book.now)
    end
    PruneMarks(r, book.now)
end
