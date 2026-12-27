-- ForeverFreeMarket scan/Ledger.lua: asking the AH for the list of your auctions (FRV-57).
-- Rule: once per AH visit, a moment after it opens, and once after a row of posts settles; never while the deep
-- scan waits for the server, an Auctionator scan runs or the AH's message throttle is busy (then again a few
-- seconds later, until the AH closes), never while Blizzard's Auctions tab is shown (it asks itself), never after the AH closed; with
-- the sorts of Blizzard's Auctions tab, name and price without them.
-- The list comes from the test Auction House (lib/test_ah.lua). Its words on a sale or an end stay away here (w.open is not
-- set): what the lists alone tell is the rule of these tests.

local H = require("harness")
local AH = require("test_ah")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua" }
local SILK, GLADIUS = 4306, 2488

-- onTimer(n), when a test sets it, runs before the n-th of the AddOn's timers; w.timers counts them
local function Load()
    local w = AH.With(FILES, { wholeSeconds = true, frame = 0.1, items = AH.Goods({ [SILK] = "Silk Cloth" }) })
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    FM.deep = { state = "idle" }
    w.timers = 0
    local after = env.C_Timer.After
    env.C_Timer.After = function(seconds, fn)
        after(seconds, function()
            w.timers = w.timers + 1
            if w.onTimer then w.onTimer(w.timers) end
            fn()
        end)
    end
    return FM, env, w
end

local function OpenAH(w)
    w.FM.ahOpen = true
    w.Fire("AUCTION_HOUSE_SHOW")
end

local function Queries(w) return #w.Calls("QueryOwnedAuctions") end

-- The AH opens and the AddOn asks: its timers until then, nil when it did not ask within `seconds`
local function Asked(w, seconds)
    local before = Queries(w)
    w.timers = 0
    OpenAH(w)
    return w.Until(function() return Queries(w) > before end, seconds) and w.timers or nil
end

H.test("owned query: once per visit after the AH opens, with name and price like Blizzard's default", function()
    local _, _, w = Load()
    OpenAH(w)
    w.Run(60)
    H.eq(Queries(w), 1, "one query")
    H.same(w.Calls("QueryOwnedAuctions")[1].args[1], { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = false } }, "the sorts")
end)

H.test("owned query: with the sorts of Blizzard's Auctions tab when it has some", function()
    local _, env, w = Load()
    env.AuctionHouseSearchContext = { AllAuctions = 17 }
    env.g_auctionHouseSortsBySearchContext = { [17] = { { sortOrder = 5, reverseSort = true } } }
    OpenAH(w)
    w.Run(5)
    H.same(w.Calls("QueryOwnedAuctions")[1].args[1], { { sortOrder = 5, reverseSort = true } }, "the tab's sorts, copied")
end)

H.test("owned query: waits while the AH is busy, then asks", function()
    local FM, _, w = Load()
    w.Hold(true)
    FM.deep.state = "waiting"
    w.onTimer = function(n)
        if n == 3 then FM.deep.state = "idle" end -- the deep scan got its answer
        if n == 5 then w.Hold(false) end          -- the throttle is free again
    end
    H.eq(Asked(w, 60), 5, "asked once the AH was free, after waiting")
    w.Run(60)
    H.eq(Queries(w), 1, "once")
end)

H.test("owned query: waits while the deep scan's request is queued for a free AH, then asks (FRV-130)", function()
    local FM, _, w = Load()
    FM.deep.state = "queued" -- the automatic deep scan is queued as the AH opens: it goes first
    w.onTimer = function(n)
        if n == 2 then FM.deep.state = "waiting" end -- its request went out
        if n == 4 then FM.deep.state = "walking" end -- the server answered, the list is read
    end
    H.eq(Asked(w, 60), 4, "asked once the deep scan had its answer, after waiting")
    w.Run(60)
    H.eq(Queries(w), 1, "once")
end)

H.test("owned query: keeps asking while the AH stays busy for minutes, stops when it closes", function()
    local FM, _, w = Load()
    w.Hold(true)
    w.onTimer = function(n)
        if n == 60 then w.Hold(false) end -- three minutes of an Auctionator scan and a deep scan
    end
    H.eq(Asked(w, 300), 60, "asked once the AH was free")
    w.onTimer = nil
    w.Run(10)
    w.Hold(true)
    w.timers = 0
    w.onTimer = function(n)
        if n == 10 then FM.ahOpen = false end -- you leave the AH
    end
    OpenAH(w)
    w.Run(60)
    w.Hold(false)
    w.Run(60)
    H.eq(Queries(w), 1, "no query after the AH closed")
    H.eq(w.timers >= 10 and w.timers <= 11, true, "and no more tries")
end)

H.test("owned query: not while Blizzard's Auctions tab is shown, not after the AH closed", function()
    local FM, env, w = Load()
    env.AuctionHouseFrame = { AuctionsFrame = { IsShown = function() return true end } }
    OpenAH(w)
    w.Run(30)
    H.eq(Queries(w), 0, "the tab asks itself")
    env.AuctionHouseFrame = nil
    OpenAH(w)
    FM.ahOpen = false
    w.Run(30)
    H.eq(Queries(w), 0, "closed before the moment came")
end)

H.test("owned query: a row of posts asks once when it settles", function()
    local _, env, w = Load()
    OpenAH(w)
    w.Run(10)
    w.Give(SILK, 3)
    for _ = 1, 3 do
        env.C_AuctionHouse.PostCommodity(env.ItemLocation:CreateFromBagAndSlot(0, 1), 2, 1, 100)
        w.Settle()
    end
    H.same({ #w.server.posted, Queries(w) }, { 3, 1 }, "three posts, a moment apart")
    w.Run(30)
    H.eq(Queries(w), 2, "the visit's query and one after the posts")
end)

-- An auction of yours is gone and nobody tells: cancelled, the client never hears of it
local function CancelUnheard(w, id)
    w.nextUnheard.cancel = true
    w.env.C_AuctionHouse.CancelAuction(id)
    w.Run(0.1)
    H.eq(w.server.auctions[id].why, "cancel", "(cancelled)")
end

-- Rule (scan/OwnedList.lua, SnapshotOwned): an auction missing from the second list of one AH visit was cancelled,
-- unless it could have run out between the two lists (its time left then was at most the gap and 2 minutes)
H.test("owned query: a second list in one visit logs a run-out auction as gone, the others as cancelled", function()
    local FM, _, w = Load()
    w.MyAuction(SILK, 1000, 1, 8, { id = 1, left = 100 })
    w.MyAuction(SILK, 1000, 1, 8, { id = 2, left = 80000 })
    OpenAH(w)
    w.Run(103)
    w.MyExpires(1)
    w.Run(200) -- five minutes of posting later
    CancelUnheard(w, 2)
    w.Owned()
    w.Run(1)
    local kinds = {}
    for _, e in ipairs(FM.R().events) do
        local f = FM.Split(e, ",")
        kinds[FM.Dec(f[7])] = f[3]
    end
    H.eq(kinds[1], "ogone", "100 s left five minutes ago: it ran out")
    H.eq(kinds[2], "ocancel", "22 h left: you cancelled it")
end)

H.test("owned list: the running auctions without a buyout are noted, their row holds the bid (FRV-755)", function()
    local FM, _, w = Load()
    w.MyAuction(SILK, 1000, 1, 8, { id = 1, bid = 500, left = 80000 })
    w.MyAuction(SILK, nil, 1, 8, { id = 2, bid = 600, left = 80000 })
    w.MyAuction(SILK, nil, 1, 8, { id = 3, bid = 700, left = 3000, sold = true })
    local read = 0
    FM.SellOwnedRead = function() read = read + 1 end
    OpenAH(w)
    w.Run(3)
    local snap = FM.R().owned[FM.PlayerName()]
    H.same({ snap.bids, FM.Dec(snap.list:match(FM.Enc(2) .. ":4306:[^:]*:([^:]*)")), read }, { FM.Enc(2), 600, 1 }, "the second one; the Sell tab told")
    w.MyExpires(2)
    w.Run(3000) -- the sold one's mail goes out
    w.Owned()
    w.Run(1)
    snap = FM.R().owned[FM.PlayerName()]
    H.same({ snap.bids, #FM.Split(snap.list, ",") }, { nil, 1 }, "none, no field")
end)

H.test("owned list: the starting bid of a running auction with a buyout is kept, the highest bid of one with a bidder is not (FRV-810)", function()
    local FM, _, w = Load()
    local function Auction(id, buyout, bid, sold)
        w.MyAuction(GLADIUS, buyout, 1, 8, { id = id, bid = bid, sold = sold })
    end
    Auction(1, 1000, 500)
    Auction(2, 1000, 400)
    w.OtherBids(2, 600)
    Auction(3, nil, 700)
    Auction(4, 1000)
    Auction(5, 1000, 1000)
    Auction(6, 1000, 500, true)
    Auction(7, 1000, 650)
    w.OtherBids(7, 700)
    w.server.auctions[7].bids[1].bidder = "" -- a bidder whose name the client has not loaded
    OpenAH(w)
    w.Run(3)
    local snap = FM.R().owned[FM.PlayerName()]
    H.same({ snap.starts, snap.bids }, { FM.Enc(1) .. "=" .. FM.Enc(500), FM.Enc(3) }, "the first one alone")
    H.eq(FM.Dec(snap.list:match(FM.Enc(1) .. ":2488:[^:]*:([^:]*)")), 1000, "its row holds the buyout, as before")
    for _, id in ipairs({ 1, 2, 3, 5, 7 }) do w.MyExpires(id) end
    w.Owned()
    w.Run(1)
    snap = FM.R().owned[FM.PlayerName()]
    H.same({ snap.starts, #FM.Split(snap.list, ",") }, { nil, 2 }, "none, no field")
end)

-- For the tests below: your auctions of Silk Cloth, a commodity at 1s a unit
local function Mine(w, id, qty) w.MyAuction(SILK, 100, qty, 8, { id = id, left = 80000 }) end

-- Units of one are bought; the sale's mail goes out in `left` seconds (an hour when not given). When that is, as a stamp
local function Sold(w, id, qty, left)
    H.eq(w.OtherBuys(id, qty), true, "(bought)")
    local sale = w.server.sales[#w.server.sales]
    if left then sale.at = w.env.clock - 3600 + left end
    return w.FM.Stamp(sale.at + 3600)
end

-- Five minutes later `change` happens and the client gets the list: read once it is whole, and an incomplete one looked at
-- for as long as the AddOn does (part: the rows the client has of it, w.o.ownedPart; nil: all). w.timers: its looks at it
local function Read(w, change, part)
    w.Run(300)
    if change then change() end
    w.o.ownedPart = part or false
    w.timers = 0
    w.Owned()
    w.Run(part and 90 or 2)
end
-- The seconds from the client's last list to the one that was saved from it, without the frames' and time()'s rounding
local function Waited(w) return math.floor(w.FM.R().owned.Tester.t - w.client.owned.at + 0.5) end
local NOT_WHOLE = 99 -- (as a part: every row there is, and the client says that it is not all)

-- The owned lines logged: { kind, qty, aid, shown, nth }, in the order of their lists, then by auction and nth (the
-- lines of one list come in no set order)
local function OwnedLines(FM)
    local out = {}
    for _, e in ipairs(FM.R().events) do
        local f = FM.Split(e, ",")
        out[#out + 1] = { f[3], FM.Dec(f[5]), FM.Dec(f[7]), f[9] == "s", f[10] and FM.Dec(f[10]) or nil, t = FM.Dec(f[1]) }
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if a[3] ~= b[3] then return a[3] < b[3] end
        return (a[5] or 0) < (b[5] or 0)
    end)
    for _, line in ipairs(out) do line.t = nil end
    return out
end

-- Rule (FRV-109): a list still loading lacks running auctions. While HasFullOwnedAuctionResults says no the list is
-- read again a moment later, so the auctions the complete list holds are not logged as gone or sold; a client that
-- never says yes books nothing (FRV-1040): the last complete list stays, marked, and only where there is none yet the
-- incomplete one is taken as it is. What it said is kept with the list
H.test("owned list: a list still loading is read again once complete; one that never is books nothing (FRV-1040)", function()
    local FM, _, w = Load()
    Mine(w, 1, 80)
    Mine(w, 2, 88)
    Mine(w, 3, 102)
    OpenAH(w)
    w.Run(3)
    H.eq(FM.R().owned.Tester.full, 1, "complete")
    -- the next list comes in parts: only the first auction at first, the rest by the third look
    w.onTimer = function(n)
        if n == 3 then w.o.ownedPart = false end
    end
    Read(w, nil, 1)
    H.same(OwnedLines(FM), {}, "nothing logged of the auctions the complete list holds")
    H.same({ w.timers, Waited(w) <= 2 }, { 3, true }, "asked until it said yes, and taken at once then")
    -- it never says yes: the last complete list stays
    w.onTimer = nil
    local before = FM.R().owned.Tester
    Read(w, nil, 1)
    H.eq(w.timers, 23, "asked every half second for 5 s, then every 5 s for a minute")
    H.same(OwnedLines(FM), {}, "the auctions it lacks are neither sold nor cancelled")
    H.same({ FM.R().owned.Tester == before, before.full }, { true, 1 }, "the complete list stays, marked")
    local waited = before.part - w.client.owned.at
    H.eq(waited > 4 and waited < 7, true, "when the wait for the rest was over")
    -- the rest comes a while later without an event: one auction is really gone, and is booked once
    w.onTimer = function(n)
        if n == 13 then w.o.ownedPart = false end
    end
    Read(w, function() CancelUnheard(w, 2) end, 1)
    H.same(OwnedLines(FM), { { "ocancel", 88, 2, false } }, "told against the last complete list")
    H.same({ FM.R().owned.Tester.full, FM.R().owned.Tester.part }, { 1 }, "the new one is whole")
end)

-- Rule: a client that has never said yes this session and let a wait run out may not tell at all: its later lists
-- are taken at once, as before 1.38.5, so a short AH visit still gets its list; once it says yes it is waited for again
H.test("owned list: once a wait ran out on a client that never said yes, later lists are taken at once", function()
    local FM, _, w = Load()
    Mine(w, 1, 80)
    Mine(w, 2, 88)
    w.o.ownedPart = NOT_WHOLE
    H.eq(Asked(w, 10), 1, "(the AddOn asks)")
    w.timers = 0
    w.Run(90)
    H.eq(w.timers, 23, "the first list waited 5 s, and was looked at for a minute")
    H.eq(FM.R().owned.Tester.full, 0, "with no complete one before it, it is the list")
    Read(w, nil, 1)
    H.eq(w.timers, 13, "the next one is taken at once")
    H.same({ FM.R().owned.Tester.list:find(FM.Enc(2) .. ":", 1, true) ~= nil, #OwnedLines(FM) }, { true, 0 },
        "the auction it lacks stays, and nothing is booked (FRV-1040)")
    -- the client says yes after all: it tells, so a list still loading is waited for again
    Read(w, function() CancelUnheard(w, 2) end)
    H.same(OwnedLines(FM), { { "ocancel", 88, 2, false } }, "the complete list tells of it")
    w.onTimer = function(n)
        if n == 2 then w.o.ownedPart = false end
    end
    Read(w, nil, 0)
    H.same({ w.timers, Waited(w) <= 1 }, { 2, true }, "waited until it said yes, half a second later")
    H.eq(#OwnedLines(FM), 1, "nothing logged of the auction the loading list lacked")
end)

-- Rule (FRV-1040): with no complete list yet (or one stored incomplete by 1.241), a later incomplete list takes the first one's
-- place only when it is that list loaded further; once something is missing, sold or posted the first one stays as it is, as
-- old as it is, and the complete list tells the sale and the end, once each
H.test("owned list: incomplete lists one after the other lose nothing, the complete one tells the sale and the end (FRV-1040)", function()
    local FM, env, w = Load()
    local function Held()
        local snap, ids = FM.R().owned.Tester, {}
        for _, entry in ipairs(FM.Split(snap.list, ",")) do
            local f = FM.Split(entry, ":")
            ids[#ids + 1] = FM.Dec(f[1]) .. f[#f - 1]
        end
        return { table.concat(ids, " "), snap.t, snap.part or false }
    end
    Mine(w, 1, 80)
    w.MyAuction(SILK, 100, 5, 8, { id = 4, sold = true })
    w.o.ownedPart = NOT_WHOLE
    OpenAH(w)
    w.Run(90)
    local t = env.clock
    H.same(Held(), { "1a 4s", FM.R().owned.Tester.t, false }, "the first one is the list")
    Read(w, function() Mine(w, 2, 88) end, NOT_WHOLE) -- (it was there all the time, the client had not loaded it)
    local first = FM.R().owned.Tester.t
    H.same({ Held()[1], first > t }, { "1a 2a 4s", true }, "loaded further: it takes its place")
    local steps = {
        -- lacks a sale: it would be told twice
        { nil, 2, "1a 2a" },
        -- shows a new one
        { function() w.MyAuction(SILK, 100, 5, 8, { id = 3, sold = true, left = 250 }) end, NOT_WHOLE, "1a 2a 4s 3s" },
        -- lacks one, one sold, one is new
        { function() CancelUnheard(w, 1); Sold(w, 2, 88); Mine(w, 3, 102) end, NOT_WHOLE, "3a 4s 2s" } }
    for step, s in ipairs(steps) do
        Read(w, s[1], s[2])
        local seen = {}
        for i = 1, env.C_AuctionHouse.GetNumOwnedAuctions() do
            local info = env.C_AuctionHouse.GetOwnedAuctionInfo(i)
            seen[i] = info.auctionID .. (info.status == 1 and "s" or "a")
        end
        H.eq(table.concat(seen, " "), s[3], "(what the client has at step " .. step .. ")")
        H.same({ Held()[1], Held()[2], Held()[3] ~= false, #OwnedLines(FM) }, { "1a 2a 4s", first, true, 0 },
            "step " .. step .. ": the first one stays, nothing booked")
    end
    Read(w)
    H.same(OwnedLines(FM), { { "ocancel", 80, 1, false }, { "osold", 88, 2, true, 1 } }, "the sale and the end, once each")
    H.eq(FM.R().owned.Tester.part, nil, "a whole list")
end)

H.test("owned list: after a post an incomplete list does not take the first one's place: the post would be lost (FRV-1040)", function()
    local FM, _, w = Load()
    Mine(w, 1, 80)
    w.o.ownedPart = NOT_WHOLE
    OpenAH(w)
    w.Run(90)
    local first = FM.R().owned.Tester.t
    w.Run(600)
    local posts = FM.R().posts
    posts[#posts + 1] = table.concat({ FM.Stamp(FM.Now()), "Tester", "4306", FM.Enc(5), FM.Enc(1000), "2", "c", FM.Enc(9) }, ",")
    Read(w, function() Mine(w, 2, 88) end, NOT_WHOLE)
    H.eq(FM.R().owned.Tester.t, first, "as old as it was")
    H.eq(FM.OwnListings()["4306"].posts, 5, "the post still counts")
end)

-- Rule (FRV-1040): what does not age is taken from an incomplete list too: the variant of an auction whose link had no name yet
H.test("owned list: an incomplete list brings the \"of the ...\" of an auction the kept one could not name (FRV-1040)", function()
    local FM, _, w = Load()
    FM.GearVariant = function(link) return link end
    FM.GearBonusKey = function() return "77" end
    local named = false
    FM.LinkNameless = function() return not named end
    Mine(w, 1, 80)
    Mine(w, 2, 88)
    OpenAH(w)
    w.Run(3)
    H.eq(FM.R().owned.Tester.bonus, "", "no link is loaded")
    named = true
    Read(w, function() w.MyExpires(2); Mine(w, 3, 102) end, NOT_WHOLE)
    H.eq(FM.R().owned.Tester.bonus, FM.Enc(1) .. "=77", "the auction both have")
    Read(w, nil, 1)
    H.eq(FM.R().owned.Tester.bonus, FM.Enc(1) .. "=77", "once")
end)

-- Rule (FRV-109): every sold row the list before did not have is one sale, by auction, units and price: a stack sold
-- in parts writes an osold line per part with its units (two parts of the same size and price: nth 1 and 2); the
-- running rest's fall beyond those rows is an opart, and a rest that sold out is its row's sale, nothing more
H.test("owned list: a stack sold in parts writes an osold line per part, the running rest keeps its opart", function()
    local FM, _, w = Load()
    Mine(w, 7, 11)
    Mine(w, 8, 10)
    OpenAH(w)
    w.Run(3)
    local mail
    Read(w, function() mail = Sold(w, 7, 6, 800) end)            -- 6 of 7 sold
    -- the line also says when the row's mail goes out: the list's time plus the row's seconds left
    H.eq(FM.Split(FM.R().events[1], ",")[11], mail, "the sold row's mail time")
    Read(w, function() Sold(w, 7, 2, 0) end)                     -- 2 more bought, their row already gone
    Read(w, function() Sold(w, 7, 3); Sold(w, 8, 5) end)         -- 7 sold out, 5 of 8 sold
    Read(w, function() Sold(w, 8, 5) end)                        -- 8 sold out in a part of the same size and price
    H.same(OwnedLines(FM), {
        { "osold", 6, 7, true, 1 },
        { "opart", 2, 7, false },
        { "osold", 3, 7, true, 1 },
        { "osold", 5, 8, true, 1 },
        { "osold", 5, 8, true, 2 },
    }, "each part once with its own units: 6 + 2 + 3 of auction 7, 5 + 5 of auction 8")
end)

-- Rule (FRV-118): of the list before only the sold rows it can still show count, a row is listed until its mail goes
-- out (its seconds left): a row whose mail went out between the two lists is gone, and a row of the same units and
-- price in its place is a new sale (its line has the nth the gone row had and a mail time of its own). The ticket's
-- reproduction: an auction of 10; a list shows its running 5 and a sold row of 5 (sale A, its mail 4 minutes away);
-- the other 5 sell to one buyer (sale B) and A's mail goes out; the next list shows only B's row
H.test("owned list: a sale whose row takes the place of a gone row of the same size and price is logged", function()
    local FM, _, w = Load()
    Mine(w, 9, 10)
    OpenAH(w)
    w.Run(3)
    local mailA, mailB
    Read(w, function() mailA = Sold(w, 9, 5, 240) end)
    Read(w, function() mailB = Sold(w, 9, 5, 3300) end) -- 5 minutes later
    H.same(OwnedLines(FM), { { "osold", 5, 9, true, 1 }, { "osold", 5, 9, true, 1 } },
        "A's line and B's, no cancel of the rest: B's row holds it")
    H.same({ FM.Split(FM.R().events[1], ",")[11], FM.Split(FM.R().events[2], ",")[11] }, { mailA, mailB },
        "each with its own mail time")
    -- a list that lacks B's row (taken while loading), then one that shows it again: its line again, the same mail time
    local sales, sale = w.server.sales, nil
    Read(w, function() sale = table.remove(sales) end) -- (by hand: a list the client calls whole lacks nothing at the test AH)
    Read(w, function() sales[#sales + 1] = sale end)
    H.eq(#FM.R().events, 3, "the line written again")
    H.eq(FM.Split(FM.R().events[3], ",")[11], mailB, "with B's mail time: the readers take it for B's")
    -- a row the list before can still show is that row, as before: no line
    Read(w)
    H.eq(#FM.R().events, 3, "B's row again, nothing new")
end)

-- Rule (FRV-118, review round 1): with several sold rows of one units and price, each line takes its own row's mail
-- time: the older sales leave the list first, so the sale of nth k is the row with the k-th soonest mail, whatever
-- order the client lists them in
H.test("owned list: each sold row of one size and price logs its own mail time", function()
    local FM, _, w = Load()
    Mine(w, 9, 15)
    OpenAH(w)
    w.Run(3)
    local mailA, mailB, mailC
    Read(w, function() mailB, mailA = Sold(w, 9, 5, 1800), Sold(w, 9, 5, 240) end) -- sales A (mail in 4 min) and B, B listed first
    Read(w, function() mailC = Sold(w, 9, 5, 3300) end)                            -- A's mail went out, B listed, sale C
    local mails, nths = {}, {}
    for i, e in ipairs(FM.R().events) do
        local f = FM.Split(e, ",")
        mails[i], nths[i] = f[11], FM.Dec(f[10])
    end
    H.same(nths, { 1, 2, 2 }, "A nth 1, B nth 2, C takes the place of a gone row: nth 2 again")
    H.same(mails, { mailA, mailB, mailC }, "A's and B's mail times, and C's own, not B's (listed before it)")
    H.same(OwnedLines(FM), { { "osold", 5, 9, true, 1 }, { "osold", 5, 9, true, 2 }, { "osold", 5, 9, true, 2 } },
        "no cancel: C sold the rest")
end)
