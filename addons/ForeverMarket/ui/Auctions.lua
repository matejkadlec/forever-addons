local _, FM = ...

-- The Auctions tab of the marketplace (FRV-136): your auctions, one row per auction of the character you play, from
-- the data ForeverMarket keeps already, no second ledger: the last read of your auctions at the AH (R.owned, scan/
-- Ledger.lua), your posts (R.posts), the events those reads logged (R.events osold / ogone / ocancel), your AH mail
-- (R.invoices, the mexpired lines of R.events, R.mailSeen) and the full views of the AH (the latest snapshot r.last of
-- a deep scan or the Battle.net feed, a full search of the item, FM.live). Like ui/Sell.lua its columns, rows, tooltip
-- and texts are FM fields here (ui/Table.lua's main chunk is at Lua 5.1's 200 locals; it has only the branches that
-- call them). Loaded before ui/Table.lua.
--   * Running: an auction the last read lists as active, or one posted after that read, while its time lasts. Time
--     left counts down from the read's seconds left (a post: its time + its length, 2/8/24h). A sale mail of it that
--     came since leaves the rest running ("N sold since")
--   * Sold (the row tinted green): the read lists it sold (its mail not sent yet), or its sale mail came; a part of a
--     running stack that sold while you were away, its sold row gone before the next read (opart), is a Sold row too.
--     Sold?: a later
--     read found it gone while you were away (osold without "s", or ogone while it could still run): its mail tells.
--     Expired?: its time ran out (by the clock, or gone from a read after its end) and no mail told yet. Expired: its
--     expiry mail came. A sale mail turns a row Sold, an expiry mail Expired
--   * An ended row stays until its mail is taken from the mailbox (its entry of R.mailSeen is gone, FM.MailInInbox);
--     one whose mail did not come yet stays 3 days after its end. A cancelled auction is not listed
--   * A line a read logged twice (a list that lacked the row came between two that had it, scan/Ledger.lua) counts
--     once, as scan/Worth.lua counts it: a sold row's line by its auction, units, price, nth and a mail time within 2
--     minutes (the first one counts); a gone line only when no newer gone, cancel or opart line of its auction came
--     and the newest read does not list it running (the auction was back in a later read), less the units newer sold
--     lines of the auction show (a list that lacked it logs all its units gone, the next one its sold rows). A post
--     whose auction no read lists running and no gone line names (the read before it had no row of it, so only its
--     sold rows were logged) is gone with the units its sold rows do not show
--   * Mail is matched as trade/Listings.lua does: by item name (a random suffix after it, a count in brackets), sent
--     in the auction's time (a sold row's mail at the time the read gave it), a sale by its units and total, each mail
--     once; the rows whose mail time is known first, then the gone ones, then the running ones
--   * Undercut / Ahead / Lowest: from the newest full view of the item, the latest snapshot or a full search of it
--     newer than that. Ahead = the units of others listed under your price (with their auctions where the view tells
--     them: a snapshot, an item sold per auction), Undercut = Yes when there are any, Lowest = others' cheapest unit.
--     Others at exactly your price are named in the tooltip ("tied"): Auctionator counts what the AH lists before your
--     auction, and the AH's order within one price is kept by no snapshot. Your own auctions never count (a snapshot
--     marks them "@", a search tells them by owner). "?" while no full view came after the auction was posted; a view
--     older than an hour is drawn grey, the tooltip names its source and age. An item whose "of the ..." variants
--     share its listings (FM.HasVariants, or gear not checked for them) has none: their prices mix, as the Sell tab
--     gives it no List at
--   * Total = your running units of the item; Profit = what the auction brings after the AH's 5% cut less what its
--     units cost you: what they left your bags with when you posted them (trade/Pool.lua's out book, FM.PoolPosted),
--     else what the units you hold cost (FM.PaidBasis, as the Sell tab); "-" without a known cost
--   * A row's id comes from its auction (its ID, else its post or event), so a sticky window keeps its row across
--     redraws (ui/Table.lua RowId)
--   * Sells in (FRV-51): how long Ahead plus the auction's units take to sell at the rate the item sold lately (the
--     units per 12h behind C/24h, FM.SellDuration), against its time left: in time or not, unknown without a rate,
--     a view or a time left. Cancelling (the Cancel column's buttons, Check now, Cancel next undercut) is
--     ui/AuctionsCancel.lua; a cancelled auction leaves the read at once (scan/Ledger.lua AUCTION_CANCELED)

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_abs = math.abs
local math_max = math.max
local math_huge = math.huge
local string_format = string.format
local string_match = string.match
local string_sub = string.sub
local string_gmatch = string.gmatch
local table_concat = table.concat
local table_sort = table.sort

local GREY = "|cFF9D9D9D"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local YELLOW = "|cFFFFFF00"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local CUT = 0.05              -- the AH's cut of a sale (FM.TRADE.AH_CUT)
local HOURS = { ["1"] = 2, ["2"] = 8, ["3"] = 24 } -- Blizzard's duration index on Forever (scan/Ledger.lua)
local LONGEST = 86400         -- a read row without its seconds left runs at most this long (scan/Ledger.lua EndsAt)
local KEEP = 3 * 86400        -- an ended auction whose mail did not come is listed this long after its end
local SAME_MINUTE = 60        -- post and read stamps have minute precision
local SLACK = 15 * 60         -- the clocks of mail stamps, reads and posts against each other (trade/Listings.lua)
local EXPIRY_SLACK = 25 * 60  -- an expiry mail goes out this close to the auction's end (trade/Listings.lua)
local MAIL_DELAY = 3600       -- a sale's mail goes out at most an hour after the sale (docs/forever-api-notes.md)
local SAME_MAIL = 2 * 60      -- two sold lines whose mail times are this close are one row logged twice (scan/Worth.lua)
local OLD_VIEW = 3600         -- Undercut / Ahead from a view older than this are drawn grey
local TICK = 30               -- seconds between redraws of Time left while the tab shows

-- the order of the states in Time left's sort, ended rows first; the row tint of a sold row (Auctionator's green)
local STATE_ORDER = { sold = 1, ["sold?"] = 2, ["exp?"] = 3, exp = 4 }
local STATE_TEXT = { sold = GREEN .. "Sold|r", ["sold?"] = YELLOW .. "Sold?|r", ["exp?"] = ORANGE .. "Expired?|r",
    exp = RED .. "Expired|r" }
local SOLD_TINT = { 0.2, 0.9, 0.35, 0.16 }

local S = { ticking = false, refreshing = false }

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Money(copper, color)
    if not IsNumber(copper) then return GREY .. "-|r" end
    return (color or "") .. FM.FormatMoney(copper) .. (color and "|r" or "")
end

local function Name(key)
    return FM.GetName(key)
end

-- The item's name in its quality color (as ui/Sell.lua)
local function QualityName(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if IsNumber(quality) and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. Name(key) .. "|r" end
    end
    return WHITE .. Name(key) .. "|r"
end

-- An item name as scan/Ledger.lua writes it into a line (no separators)
local function CleanName(name)
    return (tostring(name or ""):gsub("[,;|]", " "))
end

-- "Cured Thick Hide (23)" -> "Cured Thick Hide", 23; "Insignia Cap" -> "Insignia Cap", nil
local function SplitCount(name)
    local base, count = string_match(name, "^(.-) %((%d+)%)$")
    if base then return base, tonumber(count) end
    return name, nil
end

-- "23h 59m", "45m", "<1m"
local function Left(seconds)
    if seconds < 60 then return "<1m" end
    local minutes = math_floor(seconds / 60)
    if minutes < 60 then return minutes .. "m" end
    return string_format("%dh %dm", math_floor(minutes / 60), minutes % 60)
end

---------------------------------------------------------------- the rows

-- The newest full view of the item's auctions: { t, source ("scan", "feed", "other" for another AddOn's full scan,
-- "search"), levels = { { unit, units, auctions (nil: not told) }, ... } of others, cheapest first }, nil with none
local function ViewOf(key, r, snapView)
    local live = FM.live and FM.live[key]
    local snapT = type(r.last) == "table" and IsNumber(r.last.t) and r.last.t or nil
    if type(live) == "table" and IsNumber(live.t) and not live.partial and (not snapT or live.t >= snapT) then
        local levels = {}
        for _, level in ipairs(type(live.ladder) == "table" and live.ladder or {}) do
            -- an item sold per auction: one unit per auction (the ladder sums units, not auctions)
            levels[#levels + 1] = { level[1], level[2], live.kind == "i" and level[2] or nil }
        end
        return { t = live.t, source = "search", levels = levels }
    end
    if not snapT then return nil end
    local cached = snapView[key]
    if cached ~= nil then return cached or nil end
    local byUnit, order = {}, {}
    local fps = type(r.last.fp) == "table" and r.last.fp[key]
    for tag, c, b in string_gmatch(type(fps) == "string" and fps or "", "([^:,]*):([^:,]*):([^:,]*):%d*") do
        local count, buyout = FM.Dec(c) or 1, FM.Dec(b) or 0
        if tag ~= "@" and count > 0 then
            local unit = FM.UnitPrice(count, buyout)
            local level = byUnit[unit]
            if not level then
                level = { unit, 0, 0 }
                byUnit[unit] = level
                order[#order + 1] = level
            end
            level[2] = level[2] + count
            level[3] = level[3] + 1
        end
    end
    table_sort(order, function(a, b) return a[1] < b[1] end)
    local source = r.last.source == "api" and "feed" or (r.last.source == "rep" and "other" or "scan")
    local view = { t = snapT, source = source, levels = order }
    snapView[key] = view
    return view
end

-- Undercut, Ahead, tied and Lowest of a running row from the view (nothing while the view is older than its post)
local function Market(row, view)
    row.view = view
    -- an item whose "of the ..." variants share its listings (or gear not checked for them): their prices mix, so it
    -- has no Undercut or Ahead (the Sell tab gives it no List at)
    if (FM.HasVariants and FM.HasVariants(row.key)) or (FM.SuffixUnknown and FM.SuffixUnknown(row.key)) then
        row.variants = true
        return
    end
    if not view or view.t < row.posted then return end
    local ahead, auctions, tied = 0, 0, 0
    for _, level in ipairs(view.levels) do
        if level[1] < row.unit then
            ahead = ahead + level[2]
            if auctions and level[3] then auctions = auctions + level[3] else auctions = nil end
        elseif level[1] == row.unit then
            tied = tied + level[2]
        end
    end
    row.ahead, row.aheadAuctions, row.tied = ahead, auctions, tied
    row.undercut = ahead > 0
    row.lowest = view.levels[1] and view.levels[1][1] or nil
    row.old = FM.Now() - view.t > OLD_VIEW
end

-- Sells in (FRV-51): the seconds Ahead plus the auction's units take at the units the item sold per 12h lately (the
-- rate behind C/24h, FM.SellDuration; none sold: never), and whether that is within its time left (inTime: true,
-- false, nil when the rate, the view or the time left is not known; a read without seconds left runs at most until
-- row.latest). rates caches each item's rate (false: not measured)
local function SellsIn(row, now, rates)
    if row.ahead == nil or not FM.SellDuration then return end
    local rate = rates[row.key]
    if rate == nil then
        local ok, _, value = pcall(FM.SellDuration, row.key)
        rate = (ok and IsNumber(value) and value >= 0) and value or false
        rates[row.key] = rate
    end
    if not rate then return end
    row.rate = rate
    row.sellsIn = rate > 0 and (row.ahead + row.units) / rate * 12 * 3600 or math_huge
    if row.ends then
        row.inTime = row.sellsIn <= row.ends - now
    elseif row.sellsIn > row.latest - now then
        row.inTime = false
    end
end

-- What Cancel next undercut takes (FRV-51, ui/AuctionsCancel.lua): a running auction of the last read (its ID is the
-- AH's), undercut by a view younger than an hour, that does not sell in its time
function FM.AuctionsSlow(row)
    return row.state == "run" and row.read == true and row.aid ~= nil and row.undercut == true and not row.old
        and row.inTime == false
end

-- Your auctions now, the rows of the tab (unfiltered, unsorted) and a summary: { running, units, value, sold, soldMoney,
-- pending, undercut, readT = the last read of your auctions, viewT = the latest snapshot's time }. now: seconds
-- (FM.Now() by default)
function FM.AuctionsRows(now)
    local r = FM.R()
    now = now or FM.Now()
    local char = FM.PlayerName()
    local since = now - KEEP - LONGEST
    local Dec = FM.Dec
    local rows, ids = {}, {}
    -- a row's id from its auction (base), so a sticky window keeps its row across redraws (ui/Table.lua RowId)
    local function add(row, base)
        ids[base] = (ids[base] or 0) + 1
        row.id = "auc:" .. base .. ":" .. ids[base]
        rows[#rows + 1] = row
        return row
    end

    -- your posts of the window, newest first
    local posts, postOf = {}, {}
    local list = type(r.posts) == "table" and r.posts or {}
    for i = #list, 1, -1 do
        local f = FM.Split(list[i], ",")
        local t = FM.Unstamp(f[1])
        if not t or t < since then break end
        if f[2] == char and f[3] and f[3] ~= "" and (f[7] == "c" or f[7] == "i" or f[7] == "b") then
            local hours = HOURS[f[6]] or 24
            local p = { i = i, t = t, key = f[3], qty = Dec(f[4]) or 1, unit = Dec(f[5]) or 0, duration = tonumber(f[6]),
                hours = hours, kind = f[7], aid = (f[8] and f[8] ~= "") and f[8] or nil, paid = Dec(f[9]), calc = Dec(f[10]) }
            p.ends = t + hours * 3600
            posts[#posts + 1] = p
            if p.aid then postOf[p.aid] = p end
        end
    end
    -- the post an auction came from: by its auction ID, else the newest post of the item at its price before the read
    -- (an item post of several auctions keeps one ID)
    local function PostFor(aid, key, unit, before)
        if aid and postOf[aid] then return postOf[aid] end
        for _, p in ipairs(posts) do
            if p.key == key and p.unit == unit and p.t <= before + SAME_MINUTE and p.ends > before - SAME_MINUTE then return p end
        end
        return nil
    end

    -- the last read of your auctions: running rows and sold ones
    local snap = type(r.owned) == "table" and r.owned[char] or nil
    local readT = type(snap) == "table" and IsNumber(snap.t) and snap.t or nil
    local inRead, inReadRun, readSold = {}, {}, {} -- inReadRun: the auctions the read lists running
    if readT then
        for _, entry in ipairs(FM.Split(type(snap.list) == "string" and snap.list or "", ",")) do
            local f = FM.Split(entry, ":")
            local n = #f
            if n >= 6 and f[1] ~= "" then
                -- aid:key:qty:buyout:status:left, read from the end (scan/Ledger.lua ParseOwned)
                local aid, key = f[1], table_concat(f, ":", 2, n - 4)
                local qty, buyout, left = Dec(f[n - 3]) or 1, Dec(f[n - 2]) or 0, Dec(f[n]) or 0
                inRead[aid] = true
                if f[n - 1] == "s" then
                    -- a list before 1.38 holds a sold row's total
                    if snap.v ~= 2 and qty > 1 then buyout = math_floor(buyout / qty + 0.5) end
                    local id = aid .. ":" .. qty .. ":" .. buyout
                    readSold[id] = (readSold[id] or 0) + 1
                    add({ key = key, aid = aid, units = qty, unit = buyout, state = "sold", from = readT, to = readT,
                        mailAt = left > 0 and readT + left or nil, posted = readT }, aid .. ":s:" .. qty .. ":" .. buyout)
                else
                    inReadRun[aid] = true
                    local post = PostFor(aid, key, buyout, readT)
                    -- buyout: a commodity's unit price, an item's total (one unit)
                    local unit = (post and post.kind == "i" and qty > 1) and FM.UnitPrice(qty, buyout) or buyout
                    add({ key = key, aid = aid, units = qty, unit = unit, state = "run", read = true, readT = readT,
                        ends = left > 0 and readT + left or nil, latest = readT + (left > 0 and left or LONGEST),
                        post = post, posted = post and post.t or readT, bid = post and post.kind == "b" }, aid .. ":r")
                end
            end
        end
    end

    -- the events of your reads (sold, gone, cancelled) and your expiry mails; events of the owned kinds are logged in
    -- time order, the mail lines with their sent time when they are read
    local expiries, ended, lines = {}, {}, {}
    local events = type(r.events) == "table" and r.events or {}
    for i = #events, 1, -1 do
        local f = FM.Split(events[i], ",")
        local t = FM.Unstamp(f[1])
        local kind = f[3]
        local mail = kind == "mexpired" or kind == "mcancelled"
        if t and t < since and not mail then break end
        if t and t >= since and f[2] == char then
            if kind == "mexpired" and f[4] then
                local name, count = SplitCount(f[4])
                expiries[#expiries + 1] = { t = t, name = name, units = count or 1, line = events[i] }
            elseif (kind == "osold" or kind == "ogone" or kind == "ocancel" or kind == "oexpire" or kind == "opart")
                and f[4] then
                lines[#lines + 1] = { f = f, t = t, kind = kind, aid = (f[7] and f[7] ~= "") and f[7] or nil,
                    qty = Dec(f[5]) or 1, buyout = Dec(f[6]) or 0, prev = FM.Unstamp(f[8]) or t,
                    shown = kind == "osold" and f[9] == "s", mail = FM.Unstamp(f[11]) }
            end
        end
    end
    -- the same sold row logged again after a list that lacked it (scan/Ledger.lua): the same auction, units, price and
    -- nth with a mail time within SAME_MAIL (without mail times: within the hour after); the first line counts, as in
    -- scan/Worth.lua's Repeats (lines holds the newest first)
    local soldLines = {}
    for i = #lines, 1, -1 do
        local e = lines[i]
        if e.shown then
            local id = (e.aid or "") .. ":" .. e.qty .. ":" .. e.buyout .. ":" .. (e.f[10] or "")
            for _, seen in ipairs(soldLines[id] or {}) do
                if (e.mail and seen.mail and math_abs(seen.mail - e.mail) <= SAME_MAIL)
                    or (not (e.mail and seen.mail) and e.t - seen.t <= MAIL_DELAY) then
                    e.twice = true
                    break
                end
            end
            if not e.twice then
                soldLines[id] = soldLines[id] or {}
                soldLines[id][#soldLines[id] + 1] = { t = e.t, mail = e.mail }
            end
        end
    end
    -- newest first. A gone line followed by a newer gone or cancel line of its auction, or by an opart line (it ran in
    -- two later lists), is one of a list that lacked the auction, which was back in a later read; so is one of an
    -- auction the newest read lists running. The sales a newer read showed of it are not gone: a list that lacked the
    -- auction logs all its units gone, the next list only its sold rows (as scan/Ledger.lua takes a running row's new
    -- sold rows off its gone units)
    local soldAfter, goneAfter, back = {}, {}, {}
    for _, e in ipairs(lines) do
        local f, aid, qty, buyout = e.f, e.aid, e.qty, e.buyout
        if aid then ended[aid] = true end
        if e.shown or e.kind == "opart" then
            if not e.twice then
                if aid and e.shown then soldAfter[aid] = (soldAfter[aid] or 0) + qty end
                if aid and not e.shown then back[aid] = true end
                -- a sale the read showed: the newest read lists it still, else its mail went out; opart: a part of a
                -- running stack bought, its sold row gone before the read (its mail went out)
                local id = (aid or "") .. ":" .. qty .. ":" .. buyout
                if e.shown and (readSold[id] or 0) > 0 then
                    readSold[id] = readSold[id] - 1
                else
                    add({ key = f[4], aid = aid, units = qty, unit = buyout, state = "sold", from = e.prev, to = e.t,
                        mailAt = e.mail, posted = e.prev },
                        (aid or ("e" .. f[1])) .. (e.shown and ":s:" or ":p:") .. qty .. ":" .. buyout)
                end
            end
        else
            local later = aid and (goneAfter[aid] or back[aid])
            if aid then goneAfter[aid] = true end
            local units = qty - (aid and soldAfter[aid] or 0)
            if e.kind ~= "ocancel" and not later and units > 0 and not (aid and inReadRun[aid]) then
                -- gone from a read while you were away (an auction the newest read lists after all was not sold:
                -- that read came back incomplete before); ogone after its end ran out
                local post = PostFor(aid, f[4], buyout, e.prev)
                local state = "sold?"
                if e.kind ~= "osold" and post and post.ends <= e.t then state = "exp?" end
                add({ key = f[4], aid = aid, units = units, unit = buyout, state = state, from = e.prev, to = e.t,
                    ends = post and post.ends or nil, post = post, posted = post and post.t or e.prev, vanished = true },
                    (aid or ("e" .. f[1] .. ":" .. f[4])) .. ":g")
            end
        end
    end

    -- the posts no read listed: running since the read, or gone before a read could list them (only a post with its
    -- auction ID can be told apart; an item post of several auctions keeps one). A post the read lists only sold rows
    -- of and no gone line names (the read before it had no row of it) is gone with the units no sale shows
    local soldUnits = {}
    for _, row in ipairs(rows) do
        if row.state == "sold" and row.aid then soldUnits[row.aid] = (soldUnits[row.aid] or 0) + row.units end
    end
    for _, p in ipairs(posts) do
        local after = not readT or p.t >= readT - SAME_MINUTE
        if p.aid and (inRead[p.aid] or ended[p.aid]) then after = false end
        if after then
            local n, units = 1, p.qty
            if p.kind ~= "c" then n, units = p.qty, 1 end -- single auctions: one per unit
            for _ = 1, n do
                add({ key = p.key, aid = p.aid, units = units, unit = p.unit, state = "run", ends = p.ends, latest = p.ends,
                    post = p, posted = p.t, bid = p.kind == "b" }, (p.aid or ("p" .. p.t .. ":" .. p.key)) .. ":r")
            end
        elseif readT and p.aid and not inReadRun[p.aid] and not goneAfter[p.aid] and not back[p.aid] and p.t < readT
            and (p.kind == "c" or p.qty == 1) then
            local units = p.qty - (soldUnits[p.aid] or 0)
            if units > 0 then
                add({ key = p.key, aid = p.aid, units = units, unit = p.unit, state = p.ends <= readT and "exp?" or "sold?",
                    from = p.t, to = readT, ends = p.ends, post = p, posted = p.t, vanished = true }, p.aid .. ":g")
            end
        end
    end

    -- the AH mail of the rows' items, by name (a mail names the item, never its key; trade/Listings.lua KeyOfName)
    local keyOf, longest = {}, {}
    for _, row in ipairs(rows) do
        local name = CleanName(Name(row.key))
        if not keyOf[name] then
            keyOf[name] = row.key
            longest[#longest + 1] = name
        end
    end
    table_sort(longest, function(a, b) return #a > #b end)
    local function KeyOfName(name)
        if keyOf[name] then return keyOf[name] end
        for _, n in ipairs(longest) do
            if string_sub(name, 1, #n + 1) == n .. " " then return keyOf[n] end
        end
        return nil
    end
    local sales = {}
    local invoices = type(r.invoices) == "table" and r.invoices or {}
    for i = #invoices, 1, -1 do
        local f = FM.Split(invoices[i], ",")
        local t = FM.Unstamp(f[1])
        -- logged when read: the read stamp (or the sent one of lines without it) is in order
        local logged = FM.Unstamp(f[11]) or t
        if not logged or logged < since then break end
        if t and f[2] == char and f[3] == "seller" and f[4] then
            local key = KeyOfName(SplitCount(f[4]))
            if key then
                sales[key] = sales[key] or {}
                table.insert(sales[key], { t = t, units = Dec(f[6]) or 1, total = Dec(f[7]) or 0, line = invoices[i] })
            end
        end
    end
    local expiriesOf = {}
    for _, m in ipairs(expiries) do
        local key = KeyOfName(m.name)
        if key then
            expiriesOf[key] = expiriesOf[key] or {}
            table.insert(expiriesOf[key], m)
        end
    end
    for _, of in pairs(sales) do table_sort(of, function(a, b) return a.t < b.t end) end
    for _, of in pairs(expiriesOf) do table_sort(of, function(a, b) return a.t < b.t end) end

    -- the sale mails of a row: within its window, by units and total (a commodity auction sells in parts)
    local function TakeSales(row, a, b)
        local left = row.units - (row.soldUnits or 0)
        for _, m in ipairs(sales[row.key] or {}) do
            if left <= 0 then break end
            if not m.used and m.t >= a and m.t <= b and m.units <= left
                and math_abs(m.total - row.unit * m.units) <= math_max(1, m.units) then
                m.used = true
                left = left - m.units
                row.soldUnits = (row.soldUnits or 0) + m.units
                row.mails = row.mails or {}
                row.mails[#row.mails + 1] = { line = m.line, invoice = true, t = m.t }
            end
        end
    end
    -- the expiry mail of a row: sent at its end
    local function TakeExpiry(row, a, b)
        local left = row.units - (row.soldUnits or 0)
        local best, gap
        for _, m in ipairs(expiriesOf[row.key] or {}) do
            if not m.used and m.t >= a and m.t <= b and m.units <= left then
                local d = row.ends and math_abs(m.t - row.ends) or 0
                if not gap or d < gap then best, gap = m, d end
            end
        end
        if best then
            best.used = true
            row.expiredUnits = best.units
            row.mails = row.mails or {}
            row.mails[#row.mails + 1] = { line = best.line, t = best.t }
        end
    end
    -- the rows whose mail time is known first, then the gone ones, then the running ones; the oldest first in each
    local function Rank(row)
        if row.state == "sold" then return row.mailAt and 1 or 2 end
        if row.vanished then return 3 end
        return 4
    end
    local order = {}
    for i, row in ipairs(rows) do order[i] = row end
    table_sort(order, function(x, y)
        local rx, ry = Rank(x), Rank(y)
        if rx ~= ry then return rx < ry end
        local tx, ty = x.posted or 0, y.posted or 0
        if tx ~= ty then return tx < ty end
        return x.id < y.id
    end)
    for _, row in ipairs(order) do
        if row.state == "sold" then
            if row.mailAt then
                TakeSales(row, row.mailAt - SLACK, row.mailAt + SLACK)
            else
                TakeSales(row, row.from - SAME_MINUTE, row.to + MAIL_DELAY + SLACK)
            end
        elseif row.vanished then
            TakeSales(row, row.from - SAME_MINUTE, row.to + MAIL_DELAY + SLACK)
            if (row.soldUnits or 0) < row.units then
                if row.ends then
                    TakeExpiry(row, row.ends - EXPIRY_SLACK, row.ends + EXPIRY_SLACK)
                else
                    TakeExpiry(row, row.from - SAME_MINUTE, row.to + EXPIRY_SLACK)
                end
            end
        else
            -- running at the read or since its post: a sale after that, an expiry at its end
            local start = row.read and row.readT or row.posted
            TakeSales(row, start - SAME_MINUTE, row.latest + MAIL_DELAY + SLACK)
            if (row.soldUnits or 0) < row.units then
                local a = row.ends and (row.ends - EXPIRY_SLACK) or start
                TakeExpiry(row, a, row.latest + EXPIRY_SLACK)
            end
        end
    end

    -- the states now, and the rows that leave: an ended one once its mail is taken, or 3 days after its end
    local out = {}
    local snapView, rates = {}, {}
    local function MailGone(row)
        if not row.mails then return false end
        for _, m in ipairs(row.mails) do
            local inbox = FM.MailInInbox and FM.MailInInbox(m.line, m.invoice)
            if inbox ~= false then return false end -- still in the mailbox, or the mailbox log cannot tell
        end
        return true
    end
    for _, row in ipairs(rows) do
        local sold = row.soldUnits or 0
        if row.expiredUnits then
            row.state = "exp"
        elseif row.state ~= "sold" and sold >= row.units then
            row.state = "sold"
        elseif row.state == "run" then
            if sold > 0 then
                row.soldSince = sold -- a part sold since the read: the rest runs
                row.units = row.units - sold
            end
            if now >= row.latest then row.state = "exp?" end
        end
        local endT = row.to or row.ends or row.latest or now
        local keep
        if row.state == "run" then
            keep = true
        elseif row.mails and (row.state == "sold" or row.state == "exp") then
            keep = not MailGone(row) and now - endT < KEEP + LONGEST
        else
            keep = now - endT < KEEP
        end
        if keep then
            if row.state == "run" then
                Market(row, ViewOf(row.key, r, snapView))
                SellsIn(row, now, rates)
            end
            if row.state == "sold" then row.tint = SOLD_TINT end
            out[#out + 1] = row
        end
    end

    -- Total: your running units of each item; the summary
    local total = {}
    -- slow: the undercut auctions of the read that do not sell in their time by a view younger than an hour, what
    -- Cancel next undercut takes (ui/AuctionsCancel.lua)
    local info = { running = 0, units = 0, value = 0, sold = 0, soldMoney = 0, pending = 0, undercut = 0, slow = 0, readT = readT,
        viewT = type(r.last) == "table" and IsNumber(r.last.t) and r.last.t or nil,
        viewSource = type(r.last) == "table" and r.last.source or nil }
    for _, row in ipairs(out) do
        if row.state == "run" then
            total[row.key] = (total[row.key] or 0) + row.units
            info.running = info.running + 1
            info.units = info.units + row.units
            info.value = info.value + row.units * row.unit
            if row.undercut then info.undercut = info.undercut + 1 end
            if FM.AuctionsSlow(row) then info.slow = info.slow + 1 end
        elseif row.state == "sold" then
            info.sold = info.sold + 1
            info.soldMoney = info.soldMoney + math_floor(row.units * row.unit * (1 - CUT))
        else
            info.pending = info.pending + 1
        end
    end
    -- what the units cost you, per item (the Sell tab's basis)
    local basis = {}
    for _, row in ipairs(out) do
        row.total = total[row.key] or 0
        local b = basis[row.key]
        if not b then
            -- what the units on the AH left your bags with (trade/Pool.lua), else what the units you hold cost
            local posted = FM.PoolPosted and FM.PoolPosted(row.key)
            if posted then
                b = { per = posted.unit }
            else
                local n = math_max(row.total, row.units)
                local paidN, paid = 0, 0
                if FM.PaidBasis then paidN, paid = FM.PaidBasis(row.key, n) end
                b = { per = (paidN or 0) > 0 and paid / paidN or nil }
            end
            basis[row.key] = b
        end
        row.youGet = math_floor(row.units * row.unit * (1 - CUT))
        if b.per and not row.bid then
            row.cost = b.per
            row.profit = math_floor(row.youGet - b.per * row.units + 0.5)
        end
    end
    return out, info
end

-- The rows of the tab (ui/Table.lua filters, searches and sorts them); keeps Time left counting while the tab shows
function FM.AuctionsTabRows()
    local rows, info = FM.AuctionsRows()
    S.info = info
    S.keys = {}
    for _, row in ipairs(rows) do
        if row.state == "run" then S.keys[row.key] = true end
    end
    if not S.ticking and C_Timer and C_Timer.After then
        S.ticking = true
        C_Timer.After(TICK, function()
            S.ticking = false
            if FM.TableTabShown and FM.TableTabShown() == "auctions" and FM.RefreshTable then FM.RefreshTable() end
        end)
    end
    return rows
end

-- The summary of the rows drawn last (FM.AuctionsRows' second value), nil before the tab was drawn
function FM.AuctionsSummary()
    return S.info
end

-- Your auctions changed (a read at the AH, a post, a cancel), or a full search of an item came (key: only when one of your
-- running auctions is of it): the tab, when it shows, at once (several changes of one moment draw it once)
function FM.AuctionsChanged(key)
    if S.refreshing or not (FM.TableTabShown and FM.TableTabShown() == "auctions") then return end
    if key and not (S.keys and S.keys[key]) then return end
    if not (C_Timer and C_Timer.After) then
        if FM.RefreshTable then FM.RefreshTable() end
        return
    end
    S.refreshing = true
    C_Timer.After(0.2, function()
        S.refreshing = false
        if FM.TableTabShown and FM.TableTabShown() == "auctions" and FM.RefreshTable then FM.RefreshTable() end
    end)
end

---------------------------------------------------------------- columns

-- Seconds left of a running row (nil: the read gave none)
local function SecondsLeft(row)
    if not row.ends then return nil end
    return math_max(0, row.ends - FM.Now())
end

-- A market value of a running row: grey when its view is old, "?" while no view came after its post, "-" when ended
local function MarketText(row, text)
    if row.state ~= "run" then return GREY .. "-|r" end
    if row.undercut == nil then return GREY .. "?|r" end
    if row.old then return GREY .. tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r" end
    return text
end

FM.AUCTIONS_COLUMNS = {
    { title = "Item", width = 230, align = "LEFT", text = function(r) return QualityName(r.key) end,
        sort = function(r) return Name(r.key) end },
    { title = "Time left", tip = "Time left: of a running auction, counted down from the last read of your auctions at the AH (an auction posted since: its post's length, 2/8/24h). Ended ones: Sold (green: the AH said so, or its sale mail came), Sold? (gone from a read while you were away, its mail tells), Expired? (its time ran out, no mail yet), Expired (its expiry mail came). An ended auction stays until you take its mail.",
        width = 80, asc = true, text = function(r)
            if r.state ~= "run" then return STATE_TEXT[r.state] or "?" end
            local left = SecondsLeft(r)
            return left and Left(left) or (GREY .. "?|r")
        end, sort = function(r)
            if r.state ~= "run" then return STATE_ORDER[r.state] - 10 end
            return SecondsLeft(r) or LONGEST
        end },
    { title = "Price", tip = "Price: per unit (an item sold per auction: the auction's buyout; a bid only auction: its bid).",
        width = 95, text = function(r) return Money(r.unit) .. (r.bid and (GREY .. " bid|r") or "") end,
        sort = function(r) return r.unit end },
    { title = "Units", tip = "Units: of this auction (a running one: what is left of it).", width = 50,
        text = function(r) return FM.FormatCount(r.units) end, sort = function(r) return r.units end },
    { title = "Total", tip = "Total: your running units of this item, all its auctions together.", width = 55,
        text = function(r) return FM.FormatCount(r.total) end, sort = function(r) return r.total end },
    { title = "Undercut", tip = "Undercut: Yes when someone else lists the item under your price, from the newest full view of the item: a deep scan, the Battle.net feed's snapshot or a search of the item at the AH. \"?\": no full view since you posted it, or an item whose \"of the ...\" variants share its listings (their prices mix). Grey: the view is over an hour old (the tooltip says how old).",
        width = 70, text = function(r)
            return MarketText(r, r.undercut and (RED .. "Yes|r") or (GREEN .. "No|r"))
        end, sort = function(r)
            if r.state ~= "run" then return nil end
            if r.undercut == nil then return 1 end
            return r.undercut and 2 or 0
        end },
    { title = "Ahead", tip = "Ahead: units of others listed under your price, which buyers take before yours (in brackets their auctions, where the view tells them). Others at exactly your price are in the tooltip: the AH's order among them is not known. Your own auctions never count.",
        width = 75, text = function(r)
            if r.ahead == nil then return MarketText(r, "") end
            return MarketText(r, FM.FormatCount(r.ahead) .. ((r.aheadAuctions and r.ahead > 0)
                and (GREY .. " (" .. FM.FormatCount(r.aheadAuctions) .. ")|r") or ""))
        end, sort = function(r) return r.ahead end },
    { title = "Lowest", tip = "Lowest: the cheapest unit price of others in the same view, \"-\" when nobody else lists it.",
        width = 95, text = function(r)
            if r.ahead == nil then return MarketText(r, "") end
            return MarketText(r, Money(r.lowest))
        end, sort = function(r) return r.lowest end },
    { title = "Profit", tip = "Profit: what the auction brings after the AH's 5% cut, less what its units cost you (what they left your bags with when you posted them, else as the item tooltip's Cost section). Red: a loss. \"-\": no cost is known.",
        width = 110, text = function(r)
            if not r.profit then return GREY .. "-|r" end
            return Money(r.profit, r.profit < 0 and RED or GREEN)
        end, sort = function(r) return r.profit end },
    -- a running row's Cancel button sits in this column (FRV-51, ui/AuctionsCancel.lua); its sort puts what Cancel
    -- next undercut takes first, then the other undercut auctions
    { title = "Cancel", tip = "Cancel: the button cancels this auction at the AH, one per click; a bid on it asks once more (Confirm). Only at the AH, never in combat, and only an auction of the last read of your auctions (one posted since: a moment later). The deposit is not returned. Sorted by it: first the auctions Cancel next undercut takes (undercut and too slow to sell in their time), then the other undercut ones.",
        width = 70, asc = true, text = function() return "" end, sort = function(r)
            if r.state ~= "run" then return nil end
            if FM.AuctionsSlow(r) then return 0 end
            return r.undercut and 1 or 2
        end }
}

---------------------------------------------------------------- tooltip

local function Line(tip, label, value)
    tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Header(tip, text)
    tip:AddLine(" ")
    tip:AddLine(HEAD .. text .. "|r")
end

local VIEW_NAME = { scan = "your deep scan", feed = "the Battle.net feed's snapshot", other = "another AddOn's full scan",
    search = "your search of the item at the AH" }

local STATE_NOTE = {
    sold = "The AH sold it; the money comes by mail.",
    ["sold?"] = "It was gone from a read of your auctions while you were away and could still run: most likely sold. Its mail tells.",
    ["exp?"] = "Its time ran out and no mail told yet: expired, unless it sold just before its end.",
    exp = "Its expiry mail came: the items wait in your mailbox."
}

-- The deposit of the auction: its post's share (what left your gold, else the calculator's), else the estimate
local function DepositOf(row)
    local p = row.post
    if not p then return nil end
    local dep = p.paid or p.calc
    if dep then return math_floor(dep * row.units / math_max(1, p.qty) + 0.5) end
    if FM.Deposit and p.duration then
        local ok, value = pcall(FM.Deposit, row.key, row.units, p.duration, p.kind, p.t)
        if ok and IsNumber(value) then return value end
    end
    return nil
end

-- The price a repost of an undercut auction would list at: the Sell tab's List at on the same view (your own cheapest
-- auction left out: it is the one to replace)
local function RepostAt(row)
    if not (FM.SellListAt and row.view) then return nil end
    local ladder, qty = {}, 0
    for _, level in ipairs(row.view.levels) do
        ladder[#ladder + 1] = { level[1], level[2] }
        qty = qty + level[2]
    end
    local ok, price = pcall(FM.SellListAt, row.key, { ladder = ladder, qty = qty })
    return ok and IsNumber(price) and price or nil
end

-- Sells in (FRV-51): "about 6h  for 14 units at 40 per 12h  not in time"; "never" when none sold lately
local function SellsInText(row)
    local when
    local hours = row.sellsIn / 3600
    if row.rate <= 0 then
        when = "never"
    elseif hours < 1 then
        when = "under an hour"
    elseif hours < 48 then
        when = string_format("about %dh", math_floor(hours + 0.5))
    elseif hours < 24 * 7 then
        when = string_format("about %d days", math_floor(hours / 24 + 0.5))
    else
        when = "more than a week"
    end
    when = when .. GREY .. string_format("  for %s units at %s per 12h|r", FM.FormatCount(row.ahead + row.units),
        FM.FormatCount(math_floor(row.rate + 0.5)))
    if row.inTime == false then return when .. RED .. "  not in time|r" end
    if row.inTime then return when .. GREEN .. "  in time|r" end
    return when
end

-- The row tooltip's lines (also a sticky window's)
function FM.AuctionsTooltipLines(tip, row)
    tip:AddLine(QualityName(row.key))
    local now = FM.Now()
    if row.state == "run" then
        local left = SecondsLeft(row)
        Line(tip, "Time left", left and (Left(left) .. GREY .. (row.read and "  from the read of your auctions " ..
            FM.FormatAge(now - row.readT) .. " ago|r" or "  by its post's length|r")) or (GREY .. "not told by the AH|r"))
        if row.soldSince then
            Line(tip, "Sold since", FM.FormatCount(row.soldSince) .. GREY .. " units, by their mail; the rest still runs|r")
        end
    else
        Line(tip, "State", STATE_TEXT[row.state])
        tip:AddLine(GREY .. STATE_NOTE[row.state] .. "|r", 1, 1, 1, true)
        if row.state == "sold" and row.mailAt and row.mailAt > now and not row.mails then
            Line(tip, "Mail", "goes out in " .. Left(row.mailAt - now))
        elseif row.mails then
            Line(tip, "Mail", "in your mailbox" .. GREY .. "  (the row goes when you take it)|r")
        end
    end
    Line(tip, "Price", Money(row.unit) .. GREY .. (row.bid and "  bid, no buyout|r" or "  per unit|r"))
    Line(tip, "Units", FM.FormatCount(row.units) .. GREY .. "  of " .. FM.FormatCount(row.total) .. " running of the item|r")
    if row.post then
        Line(tip, "Posted", FM.FormatAge(now - row.post.t) .. " ago" .. GREY .. "  for " .. row.post.hours .. "h|r")
    end
    if row.state == "run" then
        Header(tip, "Market")
        local view = row.view
        if row.variants then
            tip:AddLine(GREY .. "The AH lists its \"of the ...\" variants as one item, at prices of different worth (or it is gear "
                .. "not checked for them yet): Undercut, Ahead and Lowest cannot be told, as the Sell tab gives it no List at.|r",
                1, 1, 1, true)
        elseif row.undercut == nil then
            local why = view and ("The newest full view (" .. VIEW_NAME[view.source] .. ", " .. FM.FormatAge(now - view.t)
                .. " ago) is older than this auction.") or "No full view of the AH yet."
            tip:AddLine(GREY .. why .. " A deep scan or a search of the item tells.|r", 1, 1, 1, true)
        else
            Line(tip, "Undercut", row.undercut and (RED .. "Yes|r") or (GREEN .. "No|r"))
            Line(tip, "Ahead", FM.FormatCount(row.ahead) .. " units" .. (row.aheadAuctions and string_format(" in %s auctions",
                FM.FormatCount(row.aheadAuctions)) or "") .. GREY .. "  of others under your price|r")
            if (row.tied or 0) > 0 then
                Line(tip, "Tied", FM.FormatCount(row.tied) .. " units" .. GREY .. "  of others at exactly your price (the AH's order among them is not known)|r")
            end
            Line(tip, "Lowest", row.lowest and Money(row.lowest) or (GREY .. "nobody else lists it|r"))
            if row.undercut then
                local repost = RepostAt(row)
                if repost and row.cost and repost * (1 - CUT) < row.cost then
                    Line(tip, "Repost at", Money(repost) .. ORANGE .. "  under what the units cost you: hold|r")
                elseif repost then
                    Line(tip, "Repost at", Money(repost) .. GREY .. "  the Sell tab's List at|r")
                end
            end
            -- Ahead and your units at the rate the item sold lately, against the time left (FRV-51)
            Line(tip, "Sells in", row.sellsIn and SellsInText(row) or (GREY .. "not measured yet: too few scans of its sales|r"))
            tip:AddLine((row.old and ORANGE or GREY) .. "From " .. VIEW_NAME[view.source] .. " " .. FM.FormatAge(now - view.t) ..
                " ago.|r", 1, 1, 1, true)
        end
    end
    Header(tip, "Money")
    Line(tip, row.state == "sold" and "You get" or "If it sells", Money(row.youGet) .. GREY .. "  after the AH's 5% cut|r")
    if row.cost then
        Line(tip, "Cost", Money(math_floor(row.cost + 0.5)) .. GREY .. "  per unit|r")
        Line(tip, "Profit", Money(row.profit, row.profit < 0 and RED or GREEN))
    end
    if row.state == "run" then
        -- what a cancel costs (FRV-51): the deposit stays with the AH, a bid on it costs the AH's charge on top
        Header(tip, "If you cancel")
        local deposit = DepositOf(row)
        Line(tip, "Deposit", (deposit and Money(deposit) or (GREY .. "not known|r")) .. GREY ..
            "  not returned (nor when it expires); a new listing pays a new one|r")
        local cost = row.aid and FM.AuctionsCancelCost and FM.AuctionsCancelCost(row.aid)
        if cost and cost > 0 then
            Line(tip, "Bid on it", "the AH charges " .. Money(cost) .. " to cancel it" .. GREY .. "  (Cancel asks once more)|r")
        end
        if not row.read then
            tip:AddLine(GREY .. "Posted since the last read of your auctions: it can be cancelled once the AH lists it, a moment later at the AH.|r", 1, 1, 1, true)
        end
    elseif row.state ~= "sold" then
        local deposit = DepositOf(row)
        if deposit then Line(tip, "Deposit", Money(deposit) .. GREY .. "  lost if it expires or you cancel it|r") end
    end
end

-- The hints at the bottom of the hover tooltip
function FM.AuctionsHints(tip, row)
    local r, g, b = 0.4, 0.75, 1
    tip:AddLine("Click: search at the AH", r, g, b, true)
    if row.state == "run" then tip:AddLine("Cancel (its button): cancel it at the AH", r, g, b, true) end
    tip:AddLine("Shift+click: link to chat", r, g, b, true)
    tip:AddLine("Alt+click: make this tooltip sticky", r, g, b, true)
    tip:AddLine("Right-click: menu", r, g, b, true)
end

-- The footer's note: what runs, what is undercut, sold and pending, and how old the data is
function FM.AuctionsFooterNote(short)
    local info = S.info
    if not info then return "" end
    local now = FM.Now()
    local parts = {}
    parts[#parts + 1] = string_format("%d running", info.running) ..
        (short and "" or string_format(" (%s units, %s)", FM.FormatCount(info.units), FM.FormatMoney(info.value)))
    if info.undercut > 0 then
        -- of them the ones Cancel next undercut takes (FRV-51)
        parts[#parts + 1] = info.undercut .. " undercut" .. ((info.slow > 0 and not short)
            and string_format(" (%d too slow to sell in time)", info.slow) or "")
    end
    if info.sold > 0 then
        parts[#parts + 1] = info.sold .. " sold" .. (short and "" or (", " .. FM.FormatMoney(info.soldMoney) .. " on its way"))
    end
    if info.pending > 0 and not short then parts[#parts + 1] = info.pending .. " to be told by mail" end
    if info.readT then parts[#parts + 1] = "read " .. FM.FormatAge(now - info.readT) .. " ago" end
    if info.viewT and not short then parts[#parts + 1] = (VIEW_NAME[info.viewSource == "api" and "feed" or
        (info.viewSource == "rep" and "other" or "scan")] or "scan") .. " " .. FM.FormatAge(now - info.viewT) .. " ago" end
    return "  ·  " .. table_concat(parts, ", ")
end

function FM.AuctionsEmptyText()
    if not (S.info and S.info.readT) then
        return "No auctions of this character known yet: they are read each time you open the Auction House."
    end
    return "No auctions of this character: nothing running, nothing ended whose mail waits."
end

-- The tab's own tooltip
function FM.AuctionsTabTip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Auctions")
    GameTooltip:AddLine("Your auctions of this character: running ones with how much time they have left and whether someone lists under you, sold ones (green) and those whose mail will tell. Read each time you open the Auction House, with your posts since.", 1, 1, 1, true)
    GameTooltip:Show()
end
