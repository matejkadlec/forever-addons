local _, FM = ...

-- The list of your auctions: when ForeverFreeMarket asks the Auction House for it (QueryOwned), how it is taken once the
-- client has it (TakeOwned) and what a new one tells against the one before: what sold, what ended (SnapshotOwned). It came
-- out of scan/Ledger.lua (FRV-1040); the two share FM.ledger. Its saved form:
-- R.owned[char] = { t = seconds, list = "aid:key:qty:buyout:status:secondsLeft,...", v = 2 }
--            status "s" = sold, its mail not sent yet (secondsLeft = until it is): the client gives such a row the
--            sale's units and its total, and a stack sold in parts one row per part, all with the auction's ID (seen
--            in the maintainer's lists of 2026-11-22). v = 2 (1.38, FRV-106): a sold row's buyout is stored per
--            unit like a running one's; lists without v hold the total there. full (1.38.5, FRV-109) = what
--            C_AuctionHouse.HasFullOwnedAuctionResults said of the list: 1 complete, 0 incomplete (below),
--            nil the client cannot tell. Every sold row the list before did not have (by auction ID, units and
--            price; of that list only the rows whose seconds left reach past the gap between the two, FRV-118) is one
--            osold line marked "s"; the running row's fall beyond the units of those rows is an opart. bonus (1.88.1,
--            FRV-51) = "aid=bonusKey,..." the "of the ..." of each auction whose link was loaded (FM.GearBonusKey of
--            FM.GearVariant, "" for none): the Auctions tab tells a gear variant's Undercut by it. q (1.132, FRV-470)
--            = when the last request for the list went out before this read (C_AuctionHouse.QueryOwnedAuctions, by
--            ForeverFreeMarket or Blizzard's Auctions tab; seconds, 0 when none went out this session): the list holds
--            what you posted before then, so a post made later that it lacks has not ended (scan/Worth.lua). A list
--            without q (before 1.132) counts as asked for when it was read. secondsLeft 0 = the client gave none
--            (timeLeftSeconds is nilable): FM.OwnedRowEnds says how long such a row runs. bids (1.210.5, FRV-755) =
--            "aid,..." the running auctions without a buyout, whose row holds the bid: no price of yours to list at
--            (FM.OwnCheapest); missing when there are none. starts (1.219, FRV-810) = "aid=bid,..." the starting bid of
--            each running auction that has a buyout too and no bidder yet; missing when there are none. open (1.240,
--            FRV-1039) = { [aid] = seconds } your cancels without an outcome yet (scan/OpenCancels.lua); nil without any
--            part (1.242, FRV-1040) = when the client last held a newer list that never came whole: this one, the last
--            complete one (without any: the first incomplete one), stays and
--            nothing is told from that one. nil since a complete list

local Enc, Dec = FM.Enc, FM.Dec
local math_floor = math.floor
local math_max = math.max
local table_concat = table.concat
local type = type
local pairs = pairs
local ipairs = ipairs

local L = FM.ledger -- (scan/Ledger.lua)
local LogEvent = L.LogEvent

---------------------------------------------------------------- your auctions

local OWNED_SOLD = (Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold) or 1

-- A saved list -> aid -> its running row, else its first sold row (one entry per auction, for the readers that only
-- ask whether an auction is listed and what still runs), and the sold rows one by one, each with its aid: a stack
-- sold in parts has a sold row per part, all with the auction's ID, next to its running rest (FRV-109; until 1.38.5
-- the last row of an auction replaced the others)
local function ParseOwned(list)
    local out, sold = {}, {}
    for _, entry in ipairs(FM.Split(list or "", ",")) do
        local f = FM.Split(entry, ":")
        if f[1] and f[1] ~= "" then
            -- aid:key:qty:buyout:status:left, read from the end (keys before 1.1.1 could contain ":")
            local n = #f
            local row = { aid = f[1], key = table_concat(f, ":", 2, n - 4), qty = f[n - 3], buyout = f[n - 2],
                status = f[n - 1], left = Dec(f[n]) or 0 }
            if row.status == "s" then sold[#sold + 1] = row end
            if not out[f[1]] or (out[f[1]].status == "s" and row.status ~= "s") then out[f[1]] = row end
        end
    end
    return out, sold
end

-- A row's seconds left for ordering: one the client did not give (or a secret value) sorts last
local function LeftOrder(row)
    local left = row.left
    if type(left) ~= "number" or FM.IsSecret(left) then return math.huge end
    return left
end

-- The rows of a list per auction: { run = its running row, sold = { ["qty:buyout"] = { n = rows, row = one, qty,
-- lefts = each row's seconds left, rows = the rows, the soonest mail first } } }. The older sales of one units and
-- price leave the list first, so the k-th row of that order is the sale of nth k and its line takes that row's mail
-- time (FRV-118, review round 1: every line took the first row's). oldFormat: a list from before 1.38 (no v = 2),
-- whose sold rows hold the sale's total in the price
local function OwnedRows(running, sold, oldFormat)
    local rows = {}
    local function Of(aid)
        rows[aid] = rows[aid] or { sold = {} }
        return rows[aid]
    end
    for aid, row in pairs(running) do
        if row.status ~= "s" then Of(aid).run = row end
    end
    for _, row in ipairs(sold) do
        local qty, buyout = Dec(row.qty) or 1, row.buyout
        if oldFormat and qty > 1 then buyout = Enc(math_floor((Dec(buyout) or 0) / qty + 0.5)) end
        local id = row.qty .. ":" .. buyout
        local of = Of(row.aid).sold
        of[id] = of[id] or { n = 0, row = row, qty = qty, lefts = {}, rows = {} }
        of[id].n = of[id].n + 1
        of[id].lefts[of[id].n] = row.left
        of[id].rows[of[id].n] = row
    end
    for _, r in pairs(rows) do
        for _, of in pairs(r.sold) do
            table.sort(of.rows, function(a, b) return LeftOrder(a) < LeftOrder(b) end)
        end
    end
    return rows
end

-- How many of an auction's sold rows of one units and price (OwnedRows' entry) a list taken gap seconds later can
-- still show: a row is listed until its mail goes out, its seconds left (FRV-118)
local function StillListed(of, gap)
    local n = 0
    for _, left in ipairs(of and of.lefts or {}) do
        if type(left) == "number" and left > gap then n = n + 1 end
    end
    return n
end

-- The cancels logged at once from an older list this session (FRV-315): aid -> { line = its fields, text = the line
-- as logged }. Units of a commodity auction bought between that list and the cancel were not cancelled: the first read
-- after it shows them as new sold rows and takes them off the line
L.cancelled = {}

-- The AH's words about a character's auctions since the time t (R.events nsold / nexpired): aid -> { nsold = true, ... }
local function WordsSince(events, char, t)
    local words = {}
    for i = #events, 1, -1 do
        local f = FM.Split(events[i], ",")
        local kind, at = f[3], FM.Unstamp(f[1])
        -- (a mail's line carries its sent time: it does not end the walk)
        if at and at < t - 60 and kind ~= "mexpired" and kind ~= "mcancelled" then break end
        if at and (kind == "nsold" or kind == "nexpired") and f[2] == char and f[5] and f[5] ~= ""
            and at + (Dec(f[6]) or 0) >= t then
            words[f[5]] = words[f[5]] or {}
            words[f[5]][kind] = true
        end
    end
    return words
end

-- Whether an auction of the client's list has a starting bid under its buyout that nobody has bid on (with a bidder
-- bidAmount is the highest bid; "" is a bidder whose name the client has not loaded)
local function StartingBid(info)
    local bid, buyout, bidder = info.bidAmount, info.buyoutAmount, info.bidder
    if FM.IsSecret(bid) or FM.IsSecret(buyout) or FM.IsSecret(bidder) then return false end
    return type(bid) == "number" and type(buyout) == "number" and bid >= 1 and bid < buyout and bidder == nil
end

-- Whether an incomplete list (running = its rows by auction, sold = its sold ones) is the incomplete list before it, only loaded
-- further: it has every auction and every sale of that one, and nothing sold, was cancelled or was posted in between. Then it
-- can take its place without losing anything the next complete list has to tell
local function LoadedOn(r, char, before, running, sold, now)
    local beforeRun, beforeSold = ParseOwned(before.list)
    local old, new = OwnedRows(beforeRun, beforeSold, before.v ~= 2), OwnedRows(running, sold, false)
    local gap = now - before.t
    for aid, was in pairs(old) do
        local is = new[aid]
        if was.run and not (is and is.run and is.run.qty == was.run.qty) then return false end
        for id, of in pairs(was.sold) do
            if StillListed(of, gap) > (is and is.sold[id] and is.sold[id].n or 0) then return false end
        end
    end
    for aid, is in pairs(new) do
        if L.cancelled[aid] then return false end
        for id, of in pairs(is.sold) do
            if of.n > StillListed(old[aid] and old[aid].sold[id], gap) then return false end
        end
    end
    for i = #r.posts, 1, -1 do
        local f = FM.Split(r.posts[i], ",")
        local t = FM.Unstamp(f[1])
        if not t or t < before.t - 60 then break end -- (a stamp has minute precision)
        if f[2] == char then return false end
    end
    return true
end

-- An incomplete list came and the one before it stays, marked (part) and as old as it is. Of the new one it takes only what does
-- not age: the "of the ..." of an auction whose link was not loaded then (names: aid -> its "aid=bonusKey"). A cancel whose
-- auction still runs in it has not gone through
local function KeepList(list, running, names, now)
    list.part = now
    local known, more = {}, {}
    for _, e in ipairs(FM.Split(list.bonus or "", ",")) do known[e:match("^[^=]*")] = true end
    for aid, row in pairs((ParseOwned(list.list))) do
        if row.status ~= "s" and names[aid] and not known[aid] then more[#more + 1] = names[aid] end
    end
    if more[1] then
        if list.bonus and list.bonus ~= "" then table.insert(more, 1, list.bonus) end
        list.bonus = table_concat(more, ",")
        FM.listingsVersion = (FM.listingsVersion or 0) + 1 -- your listings changed (an input of the picks)
        if FM.SellOwnedRead then FM.SellOwnedRead() end
    end
    FM.CancelsListed(list, running)
    if FM.AuctionsChanged then FM.AuctionsChanged() end
end

-- full: what the client said of the list (1 complete, 0 taken after waiting for it in vain, nil it cannot tell). An incomplete
-- one removes no auction and logs nothing (FRV-1040): the last complete list stays, marked (part), until the next complete
-- one tells what became of its auctions. Only where there is none yet, the incomplete one is the list, and stays the same way
-- unless a later incomplete one is that list loaded further (LoadedOn)
local function SnapshotOwned(full)
    local ah = C_AuctionHouse
    if not (ah and ah.GetNumOwnedAuctions and ah.GetOwnedAuctionInfo) then return end
    -- only while the AH is open: an update that arrives as it closes hands out an empty list (seen in the maintainer's
    -- saved variables of 2026-11-22 18:41, FRV-106: the list had no row and 95 running auctions were logged as sold)
    if not FM.ahOpen then return end
    local n = ah.GetNumOwnedAuctions()
    if type(n) ~= "number" or FM.IsSecret(n) then return end
    local r = FM.HouseR() -- the open Auction House's list (FRV-896)
    local char = FM.PlayerName()
    local now = FM.Now()
    local previous = r.owned[char]
    local stamp = FM.Stamp(now)
    local entries = {}
    local bonus = {} -- "aid=bonusKey" of each auction whose link is loaded (its "of the ...", FRV-51)
    local names = {} -- the same by auction
    local bids = {} -- the running auctions without a buyout: the list holds their bid as the price (FRV-755)
    local starts = {} -- "aid=bid" of the running auctions with a starting bid under their buyout (FRV-810)
    local current, currentSold = {}, {}
    for i = 1, n do
        local info = ah.GetOwnedAuctionInfo(i)
        if type(info) == "table" and info.auctionID then
            -- Undercut scan asks for it by this key (FRV-758, one variant's: FRV-759)
            if FM.LearnItemKey then FM.LearnItemKey(info.itemKey, FM.LinkBonus and FM.LinkBonus(info.itemLink)) end
            local key = FM.KeyFromLink(info.itemLink) or FM.KeyFromItemKey(info.itemKey)
            if key then
                local aid = Enc(info.auctionID)
                local status = (info.status == OWNED_SOLD) and "s" or "a"
                local quantity = info.quantity or 1
                local buyout = info.buyoutAmount or info.bidAmount or 0
                -- a sold row holds the sale's total: per unit, as a running row and the events have it (FRV-106)
                if status == "s" and type(quantity) == "number" and type(buyout) == "number"
                    and not FM.IsSecret(quantity) and not FM.IsSecret(buyout) and quantity > 1 then
                    buyout = math_floor(buyout / quantity + 0.5)
                end
                local entry = {
                    aid = aid,
                    key = key,
                    qty = Enc(quantity),
                    buyout = Enc(buyout),
                    status = status,
                    left = info.timeLeftSeconds or 0
                }
                if status == "s" then
                    currentSold[#currentSold + 1] = entry
                elseif info.buyoutAmount == nil then
                    bids[#bids + 1] = aid
                elseif StartingBid(info) then
                    starts[#starts + 1] = aid .. "=" .. Enc(info.bidAmount)
                end
                if not current[aid] or (current[aid].status == "s" and status ~= "s") then current[aid] = entry end
                entries[#entries + 1] = table_concat({ aid, key, entry.qty, entry.buyout, status, Enc(entry.left) }, ":")
                -- the auction's variant ("of the Owl"): a link whose name is empty (not loaded yet) tells nothing
                local link = info.itemLink
                if type(link) == "string" and not FM.IsSecret(link) and not FM.LinkNameless(link) then
                    bonus[#bonus + 1] = aid .. "=" .. FM.GearBonusKey(FM.GearVariant(link))
                    names[aid] = bonus[#bonus]
                end
            end
        end
    end
    if full == 0 and type(previous) == "table" and previous.t
        and (previous.full ~= 0 or not LoadedOn(r, char, previous, current, currentSold, now)) then
        return KeepList(previous, current, names, now)
    end

    local soldNow, kinds = {}, {} -- aid -> the units of its new sold rows; aid -> the word logged for one that left
    -- whether the read tells anything new (a sale, an end; the first one of all its auctions); a post and a cancel are
    -- told when you make them, and a read of the same auctions is no change (FRV-673)
    local moved = not (type(previous) == "table" and previous.t) and entries[1] ~= nil
    if full ~= 0 and type(previous) == "table" and previous.t then
        local beforeRun, beforeSold = ParseOwned(previous.list)
        local before = OwnedRows(beforeRun, beforeSold, previous.v ~= 2)
        local rows = OwnedRows(current, currentSold, false)
        local gap = now - previous.t
        -- the previous list was read during this AH visit: you were watching, so a vanished auction
        -- was cancelled (sold ones stay in the list with the sold status until their mail goes out)
        local watching = FM.ahOpen and FM.ahOpenedAt and previous.t >= FM.ahOpenedAt
        local function log(kind, aid, e, qty, shown, nth)
            -- prev: the list before this one, the change happened between the two; shown: the list shows the sale;
            -- nth: which of the auction's sold rows of these units and price it is, and when the row's mail goes out
            -- (its seconds left, 1.38.8): the row is listed until then, so the same line can only come again before
            local fields = { stamp, char, kind, e.key, qty or e.qty, e.buyout, aid, FM.Stamp(previous.t) }
            if shown then fields[9] = "s" end
            if nth then
                fields[10] = Enc(nth)
                local left = e.left
                if type(left) == "number" and not FM.IsSecret(left) and left > 0 then fields[11] = FM.Stamp(now + left) end
            end
            moved = true
            LogEvent(r, table_concat(fields, ","))
        end
        -- each sold row the list before did not have is one sale: rows of the same units and price are counted, so
        -- two parts of 5 at one price are two sales, the second one's line with nth 2 (FRV-109). Of the list before
        -- only the rows that can still be listed count (FRV-118): a row whose mail went out between the two lists is
        -- gone, and a row of the same units and price in its place is a new sale (its line gets the nth the gone one
        -- had; readers tell the two apart by their mail times)
        for aid, cur in pairs(rows) do
            local old = before[aid]
            local units = 0
            for id, s in pairs(cur.sold) do
                for nth = StillListed(old and old.sold[id], gap) + 1, s.n do
                    log("osold", aid, s.rows[nth] or s.row, nil, true, nth)
                    units = units + s.qty
                end
            end
            soldNow[aid] = units
            -- the running rest fell by more than its new rows sold: a part bought whose row is gone already
            if cur.run and old and old.run then
                local fell = (Dec(old.run.qty) or 0) - (Dec(cur.run.qty) or 0) - units
                if fell > 0 then log("opart", aid, cur.run, Enc(fell)) end
            end
        end
        local words -- what the AH said since the list before, looked up for the first auction that is gone
        for aid, old in pairs(before) do
            local cur = rows[aid]
            if old.run and not (cur and cur.run) then
                -- the running row went: what its new sold rows hold was sold, the rest is gone
                local units = Dec(old.run.qty) or 1
                local rest = units - (soldNow[aid] or 0)
                if rest > 0 then
                    words = words or WordsSince(r.events, char, previous.t)
                    kinds[aid] = FM.EndedKind(previous, aid, words[aid], units, old.run.left, gap, watching, full)
                    log(kinds[aid], aid, old.run, Enc(rest))
                end
            end
        end
    end
    -- the first read after a cancel logged from an older list (FRV-315): the units its new sold rows hold were bought
    -- before the cancel and come off its ocancel line, rewritten in place (the newest line of that text)
    -- (an incomplete list tells nothing of them: they wait for the next complete one)
    for aid, c in pairs(full ~= 0 and L.cancelled or {}) do
        local cur = current[aid]
        local sold = soldNow[aid] or 0
        if sold > 0 and not (cur and cur.status ~= "s") then
            local units = math.max(1, (Dec(c.line[5]) or 1) - sold)
            c.line[5] = Enc(units)
            local list = r.events
            for i = #list, 1, -1 do
                if list[i] == c.text then
                    list[i] = table_concat(c.line, ",")
                    break
                end
            end
        end
    end
    if full ~= 0 then L.cancelled = {} end
    -- when the list was last asked for (FRV-470): a read that follows no new query (a sale's notification, a cancel)
    -- keeps the time of the query before it, so a post made since is not taken for ended
    local asked = FM.AHTrafficSentAt and FM.AHTrafficSentAt("owned") or 0
    r.owned[char] = { t = now, list = table_concat(entries, ","), v = 2, full = full, bonus = table_concat(bonus, ","),
        q = math.min(asked, now), bids = bids[1] and table_concat(bids, ",") or nil,
        starts = starts[1] and table_concat(starts, ",") or nil }
    FM.CancelsRead(previous, r.owned[char], current, kinds)
    FM.listingsVersion = (FM.listingsVersion or 0) + 1 -- your listings changed (an input of the picks)
    if moved and FM.DataMoved then FM.DataMoved("sale") end
    if FM.AuctionsChanged then FM.AuctionsChanged() end -- and the Auctions tab shows the read (FRV-136)
    if FM.SellOwnedRead then FM.SellOwnedRead() end -- the Sell tab's List at knows it (FRV-755)
end

---------------------------------------------------------------- asking for your auctions (FRV-57)
-- Blizzard asks for the list only from its Auctions tab, so a visit that only bought or posted left it as old as
-- the last look at that tab. ForeverFreeMarket asks once per AH visit, a moment after it opens, and again once your
-- posts settle. Never while its deep scan waits for the AH to be free or for the server (the deep scan goes first,
-- FRV-130: the automatic one is queued as the AH opens), Auctionator scans, or the AH's message throttle is
-- busy (the sniper's searches and Auctionator's queue share it): then a few seconds later, for as long as the visit
-- lasts. While Selling shows, only once it was left or not clicked for SELLING_QUIET seconds. Not while Blizzard's
-- Auctions tab is shown (it asks itself), and with that tab's own sorts, so its list keeps its order.
-- C_AuctionHouse.QueryOwnedAuctions is verified against the source only (docs/forever-api-notes.md)
local OWNED_DELAY = 1.5   -- seconds after the AH opens
local POSTS_SETTLE = 3    -- seconds after the last auction created
local SELLING_QUIET = 30  -- seconds without a click on Selling, while it shows, until the list may be asked for: a request keeps the
                          -- AH busy, and Post grey, for a moment, and nobody asked for it there (FRV-1041)
local SELLING_LOOK = 1    -- seconds between two looks whether Selling was left
local OWNED_RETRY, retryFor = 3 -- seconds between tries while the AH is busy (until it closes), the visit whose next try is set
L.visit = 0

-- The sorts of Blizzard's Auctions tab (its saved g_auctionHouseSortsBySearchContext), copied; name and price
-- like Blizzard's default without them
local function OwnedSorts()
    local order = Enum and Enum.AuctionHouseSortOrder
    if not order then return nil end
    local sorts = {}
    local saved = _G.g_auctionHouseSortsBySearchContext
    local context = AuctionHouseSearchContext and AuctionHouseSearchContext.AllAuctions
    local list = type(saved) == "table" and context ~= nil and saved[context]
    if type(list) == "table" then
        for _, s in ipairs(list) do
            if type(s) == "table" and type(s.sortOrder) == "number" then
                sorts[#sorts + 1] = { sortOrder = s.sortOrder, reverseSort = s.reverseSort == true }
            end
        end
    end
    if #sorts == 0 then
        sorts = { { sortOrder = order.Name, reverseSort = false }, { sortOrder = order.Price, reverseSort = false } }
    end
    return sorts
end

local function AHBusy(ah)
    local deep = FM.deep
    -- ReplicateItems waits for the AH to be free (FRV-130) or for the server
    if deep and (deep.state == "queued" or deep.state == "waiting") then return true end
    if FM.aucScanRunning or FM.aucReplicateRunning then return true end
    if ah.IsThrottledMessageSystemReady then
        local ready = ah.IsThrottledMessageSystemReady()
        if FM.IsSecret(ready) or not ready then return true end
    end
    return false
end

-- Whether Selling shows and was clicked a moment ago (its opening counts as a click)
local sellingSince
local function SellingHolds()
    if not (FM.AHPageShown and FM.AHPageShown() == "sell") then
        sellingSince = nil
        return false
    end
    sellingSince = sellingSince or GetTime()
    return GetTime() - math_max(sellingSince, FM.SellClickedAt and FM.SellClickedAt() or 0) < SELLING_QUIET
end

local function QueryOwned(forVisit)
    if not FM.ahOpen or forVisit ~= L.visit then return end
    local ah = C_AuctionHouse
    if not (ah and ah.QueryOwnedAuctions) then return end
    local tab = _G.AuctionHouseFrame and _G.AuctionHouseFrame.AuctionsFrame
    if tab and tab.IsShown and tab:IsShown() then return end
    local selling = SellingHolds()
    if selling or AHBusy(ah) then
        -- an Auctionator scan and the deep scan after it can keep the AH busy for minutes: ask again until it closes
        if retryFor ~= forVisit then C_Timer.After(selling and SELLING_LOOK or OWNED_RETRY, function() retryFor = nil; QueryOwned(forVisit) end); retryFor = forVisit end
        return
    end
    local sorts = OwnedSorts()
    if not sorts then return end
    -- OWNED_AUCTIONS_UPDATED follows: SnapshotOwned writes R.owned
    local ok, err = pcall(ah.QueryOwnedAuctions, sorts)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- Your auctions are read again: a cancel got no answer (ui/AuctionsCancel.lua, FRV-1039)
function FM.AskOwned() QueryOwned(L.visit) end

FM.On("AUCTION_HOUSE_SHOW", function()
    FM.ahOpenedAt = FM.Now()
    L.visit = L.visit + 1
    local thisVisit = L.visit
    C_Timer.After(OWNED_DELAY, function() QueryOwned(thisVisit) end)
end)

local postsSettle = 0
FM.On("AUCTION_HOUSE_AUCTION_CREATED", function()
    postsSettle = postsSettle + 1
    local mine, thisVisit = postsSettle, L.visit
    C_Timer.After(POSTS_SETTLE, function()
        -- the last of a row of posts asks once
        if mine == postsSettle then QueryOwned(thisVisit) end
    end)
end)

-- A list still loading lacks running auctions, which would then be logged as gone or sold (seen on 2026-11-20 11:16,
-- FRV-109). C_AuctionHouse.HasFullOwnedAuctionResults tells (Blizzard's Auctions tab hands it to its list): while it
-- says no the list is read again every OWNED_FULL_STEP, after OWNED_FULL_WAIT it is taken as an incomplete one (SnapshotOwned),
-- and looked at again every OWNED_FULL_WAIT, OWNED_LOOKS times, until it is complete. Once a wait ran out
-- without the client ever having said yes this session, later lists are taken at once until it does say yes, so a
-- client that never says yes behaves as before 1.38.5 (a short AH visit still gets its list). Verified against the
-- forever branch only (docs/forever-api-notes.md); what it said is kept with the list (R.owned[char].full)
local OWNED_FULL_STEP = 0.5
local OWNED_FULL_WAIT = 5
local OWNED_LOOKS = 12
local ownedSaidFull = false  -- the client said a list was complete this session: it tells, so it is waited for
local ownedNeverFull = false -- a wait ran out and it had never said yes: it may not tell, until it says yes

-- true / false as the client says, nil when it cannot tell
local function OwnedListFull()
    local ah = C_AuctionHouse
    if not (ah and ah.HasFullOwnedAuctionResults) then return nil end
    local ok, full = pcall(ah.HasFullOwnedAuctionResults)
    if not ok or FM.IsSecret(full) or type(full) ~= "boolean" then return nil end
    return full
end

-- Whether the character's saved list was a complete one: the client tells
local function HadFull()
    local snap = FM.HouseR().owned[FM.PlayerName()]
    return type(snap) == "table" and snap.full == 1
end

local ownedPending = false
local Look -- below
local function TakeOwned(waited)
    local full = OwnedListFull()
    if full == true then ownedSaidFull, ownedNeverFull = true, false end
    if full == false and FM.ahOpen then
        if not ownedNeverFull and waited < OWNED_FULL_WAIT then
            C_Timer.After(OWNED_FULL_STEP, function() TakeOwned(waited + OWNED_FULL_STEP) end)
            return
        end
        if not ownedSaidFull and not HadFull() then ownedNeverFull = true end
        Look(L.visit, OWNED_LOOKS)
    end
    ownedPending = false
    local ok, err = pcall(SnapshotOwned, full == true and 1 or full == false and 0 or nil)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- After an incomplete list: the rest of it may come without an event
local looking
Look = function(forVisit, times)
    if times < 1 or looking == forVisit then return end
    looking = forVisit
    C_Timer.After(OWNED_FULL_WAIT, function()
        looking = nil
        if ownedPending or not FM.ahOpen or forVisit ~= L.visit then return end
        local snap = FM.HouseR().owned[FM.PlayerName()]
        if type(snap) ~= "table" or not (snap.part or snap.full == 0) then return end
        if OwnedListFull() then TakeOwned(0) else Look(forVisit, times - 1) end
    end)
end

FM.On("OWNED_AUCTIONS_UPDATED", function()
    if ownedPending then return end
    ownedPending = true
    C_Timer.After(0.5, function() TakeOwned(0) end)
end)

-- The list of your auctions is still arriving (read again until the client holds all of it): the deep scan's request
-- waits for it (FM.AHBusyReason, FRV-130)
function FM.OwnedListLoading()
    return ownedPending
end

-- Handed on to scan/Ledger.lua, whose functions read them when they run
L.ParseOwned, L.QueryOwned = ParseOwned, QueryOwned
