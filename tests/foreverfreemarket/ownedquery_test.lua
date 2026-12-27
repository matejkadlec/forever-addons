-- ForeverFreeMarket scan/Ledger.lua: asking the AH for the list of your auctions (FRV-57).
-- Rule: once per AH visit, a moment after it opens, and once after a row of posts settles; never while the deep
-- scan waits for the server, an Auctionator scan runs or the AH's message throttle is busy (then again a few
-- seconds later, until the AH closes), never while Blizzard's Auctions tab is shown (it asks itself), never after the AH closed; with
-- the sorts of Blizzard's Auctions tab, name and price without them.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = 1795100000
    env.Enum = { AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4, TimeRemaining = 5 } }
    local ah = { queries = {}, ready = true }
    ah.QueryOwnedAuctions = function(sorts) ah.queries[#ah.queries + 1] = sorts end
    ah.IsThrottledMessageSystemReady = function() return ah.ready end
    env.C_AuctionHouse = ah
    FM.deep = { state = "idle" }
    return FM, env, ah
end

local function OpenAH(FM, env)
    FM.ahOpen = true
    env.FireEvent("AUCTION_HOUSE_SHOW")
end

H.test("owned query: once per visit after the AH opens, with name and price like Blizzard's default", function()
    local FM, env, ah = Load()
    OpenAH(FM, env)
    env.FlushTimers()
    H.eq(#ah.queries, 1, "one query")
    H.same(ah.queries[1], { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = false } }, "the sorts")
end)

H.test("owned query: with the sorts of Blizzard's Auctions tab when it has some", function()
    local FM, env, ah = Load()
    env.AuctionHouseSearchContext = { AllAuctions = 17 }
    env.g_auctionHouseSortsBySearchContext = { [17] = { { sortOrder = 5, reverseSort = true } } }
    OpenAH(FM, env)
    env.FlushTimers()
    H.same(ah.queries[1], { { sortOrder = 5, reverseSort = true } }, "the tab's sorts, copied")
end)

H.test("owned query: waits while the AH is busy, then asks", function()
    local FM, env, ah = Load()
    ah.ready = false
    FM.deep.state = "waiting"
    local tries = 0
    local after = env.C_Timer.After
    env.C_Timer.After = function(seconds, fn)
        after(seconds, function()
            tries = tries + 1
            if tries == 3 then FM.deep.state = "idle" end -- the deep scan got its answer
            if tries == 5 then ah.ready = true end         -- the throttle is free again
            fn()
        end)
    end
    OpenAH(FM, env)
    env.FlushTimers()
    H.eq(#ah.queries, 1, "asked once the AH was free")
    H.eq(tries, 5, "after waiting")
end)

H.test("owned query: waits while the deep scan's request is queued for a free AH, then asks (FRV-130)", function()
    local FM, env, ah = Load()
    FM.deep.state = "queued" -- the automatic deep scan is queued as the AH opens: it goes first
    local tries = 0
    local after = env.C_Timer.After
    env.C_Timer.After = function(seconds, fn)
        after(seconds, function()
            tries = tries + 1
            if tries == 2 then FM.deep.state = "waiting" end -- its request went out
            if tries == 4 then FM.deep.state = "walking" end -- the server answered, the list is read
            fn()
        end)
    end
    OpenAH(FM, env)
    env.FlushTimers()
    H.eq(#ah.queries, 1, "asked once the deep scan had its answer")
    H.eq(tries, 4, "after waiting")
end)

H.test("owned query: keeps asking while the AH stays busy for minutes, stops when it closes", function()
    local FM, env, ah = Load()
    ah.ready = false
    local tries = 0
    local after = env.C_Timer.After
    env.C_Timer.After = function(seconds, fn)
        after(seconds, function()
            tries = tries + 1
            if tries == 60 then ah.ready = true end -- three minutes of an Auctionator scan and a deep scan
            fn()
        end)
    end
    OpenAH(FM, env)
    env.FlushTimers()
    H.eq(#ah.queries, 1, "asked once the AH was free")
    ah.ready, tries = false, 0
    OpenAH(FM, env)
    env.C_Timer.After = function(seconds, fn)
        after(seconds, function()
            tries = tries + 1
            if tries == 10 then FM.ahOpen = false end -- you leave the AH
            fn()
        end)
    end
    env.FlushTimers()
    H.eq(#ah.queries, 1, "no query after the AH closed")
    H.eq(tries <= 11, true, "and no more tries")
end)

H.test("owned query: not while Blizzard's Auctions tab is shown, not after the AH closed", function()
    local FM, env, ah = Load()
    env.AuctionHouseFrame = { AuctionsFrame = { IsShown = function() return true end } }
    OpenAH(FM, env)
    env.FlushTimers()
    H.eq(#ah.queries, 0, "the tab asks itself")
    env.AuctionHouseFrame = nil
    OpenAH(FM, env)
    FM.ahOpen = false
    env.FlushTimers()
    H.eq(#ah.queries, 0, "closed before the moment came")
end)

H.test("owned query: a row of posts asks once when it settles", function()
    local FM, env, ah = Load()
    OpenAH(FM, env)
    env.FlushTimers()
    for i = 1, 3 do env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 100 + i) end
    env.FlushTimers()
    H.eq(#ah.queries, 2, "the visit's query and one after the posts")
end)

-- Rule (scan/OwnedList.lua, SnapshotOwned): an auction missing from the second list of one AH visit was cancelled,
-- unless it could have run out between the two lists (its time left then was at most the gap and 2 minutes)
H.test("owned query: a second list in one visit logs a run-out auction as gone, the others as cancelled", function()
    local FM, env, ah = Load()
    local list = {}
    ah.GetNumOwnedAuctions = function() return #list end
    ah.GetOwnedAuctionInfo = function(i) return list[i] end
    local function Auction(id, left)
        return { auctionID = id, itemLink = "|cffffffff|Hitem:4306:0|h[Silk Cloth]|h|r", status = 0, quantity = 1,
            buyoutAmount = 1000, timeLeftSeconds = left }
    end
    OpenAH(FM, env)
    list = { Auction(1, 100), Auction(2, 80000) }
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
    env.clock = env.clock + 300 -- five minutes of posting later
    list = {}
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
    local kinds = {}
    for _, e in ipairs(FM.R().events) do
        local f = FM.Split(e, ",")
        kinds[FM.Dec(f[7])] = f[3]
    end
    H.eq(kinds[1], "ogone", "100 s left five minutes ago: it ran out")
    H.eq(kinds[2], "ocancel", "22 h left: you cancelled it")
end)

H.test("owned list: the running auctions without a buyout are noted, their row holds the bid (FRV-755)", function()
    local FM, env, ah = Load()
    local link = "|cffffffff|Hitem:4306:0|h[Silk Cloth]|h|r"
    local list = { { auctionID = 1, itemLink = link, status = 0, quantity = 1, buyoutAmount = 1000, bidAmount = 500, timeLeftSeconds = 80000 },
        { auctionID = 2, itemLink = link, status = 0, quantity = 1, bidAmount = 600, timeLeftSeconds = 80000 },
        { auctionID = 3, itemLink = link, status = 1, quantity = 1, bidAmount = 700, timeLeftSeconds = 3000 } }
    ah.GetNumOwnedAuctions = function() return #list end
    ah.GetOwnedAuctionInfo = function(i) return list[i] end
    local read = 0
    FM.SellOwnedRead = function() read = read + 1 end
    OpenAH(FM, env)
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
    local snap = FM.R().owned[FM.PlayerName()]
    H.same({ snap.bids, FM.Dec(snap.list:match(FM.Enc(2) .. ":4306:[^:]*:([^:]*)")), read }, { FM.Enc(2), 600, 1 }, "the second one; the Sell tab told")
    list[2] = nil
    list[3] = nil
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
    H.eq(FM.R().owned[FM.PlayerName()].bids, nil, "none, no field")
end)

H.test("owned list: the starting bid of a running auction with a buyout is kept, the highest bid of one with a bidder is not (FRV-810)", function()
    local FM, env, ah = Load()
    local link = "|cffffffff|Hitem:2488:0|h[Gladius]|h|r"
    local function Auction(id, status, buyout, bid, bidder)
        return { auctionID = id, itemLink = link, status = status, quantity = 1, buyoutAmount = buyout, bidAmount = bid, bidder = bidder, timeLeftSeconds = 80000 }
    end
    local list = { Auction(1, 0, 1000, 500), Auction(2, 0, 1000, 600, "Player-1-1"), Auction(3, 0, nil, 700), Auction(4, 0, 1000),
        Auction(5, 0, 1000, 1000), Auction(6, 1, 1000, 500),
        Auction(7, 0, 1000, 700, "") } -- (7: a bidder whose name the client has not loaded)
    ah.GetNumOwnedAuctions = function() return #list end
    ah.GetOwnedAuctionInfo = function(i) return list[i] end
    OpenAH(FM, env)
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
    local snap = FM.R().owned[FM.PlayerName()]
    H.same({ snap.starts, snap.bids }, { FM.Enc(1) .. "=" .. FM.Enc(500), FM.Enc(3) }, "the first one alone")
    H.eq(FM.Dec(snap.list:match(FM.Enc(1) .. ":2488:[^:]*:([^:]*)")), 1000, "its row holds the buyout, as before")
    list = { Auction(4, 0, 1000) }
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
    H.eq(FM.R().owned[FM.PlayerName()].starts, nil, "none, no field")
end)

-- The client's list of your auctions for the tests below (Silk Cloth, a commodity at 1s a unit): rows of
-- { id, qty, sold, left }; a sold row holds its sale's total, as the client gives it, and its mail goes out in left
-- seconds (3000 when not given). full = what HasFullOwnedAuctionResults answers, onAsk(n) runs before its n-th answer
local function OwnedList(FM, env, ah)
    local list = { rows = {}, full = true, asks = 0 }
    ah.GetNumOwnedAuctions = function() return #list.rows end
    ah.GetOwnedAuctionInfo = function(i)
        local row = list.rows[i]
        if not row then return nil end
        return { auctionID = row[1], itemLink = "|cffffffff|Hitem:4306:0|h[Silk Cloth]|h|r", status = row[3] and 1 or 0,
            quantity = row[2], buyoutAmount = row[3] and row[2] * 100 or 100,
            timeLeftSeconds = row[3] and (row[4] or 3000) or 80000 }
    end
    ah.HasFullOwnedAuctionResults = function()
        list.asks = list.asks + 1
        if list.onAsk then list.onAsk(list.asks) end
        return list.full
    end
    -- the client hands out the list: OWNED_AUCTIONS_UPDATED, a few minutes after the one before
    function list.Read(rows)
        env.clock = env.clock + 300
        list.rows = rows
        env.FireEvent("OWNED_AUCTIONS_UPDATED")
        env.FlushTimers()
    end
    return list
end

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
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    OpenAH(FM, env)
    env.FlushTimers()
    list.Read({ { 1, 80 }, { 2, 88 }, { 3, 102 } })
    H.eq(FM.R().owned.Tester.full, 1, "complete")
    -- the next list comes in parts: only the first auction at first, the rest by the third answer
    list.full = false
    list.onAsk = function(n)
        if n == 3 then list.rows, list.full = { { 1, 80 }, { 2, 88 }, { 3, 102 } }, true end
    end
    list.asks = 0
    list.Read({ { 1, 80 } })
    H.same(OwnedLines(FM), {}, "nothing logged of the auctions the complete list holds")
    H.eq(list.asks, 3, "asked until it said yes")
    -- it never says yes: the last complete list stays
    list.onAsk, list.asks, list.full = nil, 0, false
    local before = FM.R().owned.Tester
    list.Read({ { 1, 80 } })
    H.eq(list.asks, 23, "asked every half second for 5 s, then every 5 s for a minute")
    H.same(OwnedLines(FM), {}, "the auctions it lacks are neither sold nor cancelled")
    H.same({ FM.R().owned.Tester == before, before.full, before.part }, { true, 1, env.clock }, "the complete list stays, marked")
    -- the rest comes a while later without an event: one auction is really gone, and is booked once
    list.asks = 0
    list.onAsk = function(n)
        if n == 13 then list.rows, list.full = { { 1, 80 }, { 3, 102 } }, true end
    end
    list.Read({ { 1, 80 } })
    H.same(OwnedLines(FM), { { "ocancel", 88, 2, false } }, "told against the last complete list")
    H.same({ FM.R().owned.Tester.full, FM.R().owned.Tester.part }, { 1 }, "the new one is whole")
end)

-- Rule: a client that has never said yes this session and let a wait run out may not tell at all: its later lists
-- are taken at once, as before 1.38.5, so a short AH visit still gets its list; once it says yes it is waited for again
H.test("owned list: once a wait ran out on a client that never said yes, later lists are taken at once", function()
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    list.full = false
    OpenAH(FM, env)
    env.FlushTimers()
    list.Read({ { 1, 80 }, { 2, 88 } })
    H.eq(list.asks, 23, "the first list waited 5 s, and was looked at for a minute")
    H.eq(FM.R().owned.Tester.full, 0, "with no complete one before it, it is the list")
    list.asks = 0
    list.Read({ { 1, 80 } })
    H.eq(list.asks, 13, "the next one is taken at once")
    H.same({ FM.R().owned.Tester.list:find(FM.Enc(2) .. ":", 1, true) ~= nil, #OwnedLines(FM) }, { true, 0 }, "the auction it lacks stays, and nothing is booked (FRV-1040)")
    -- the client says yes after all: it tells, so a list still loading is waited for again
    list.full = true
    list.Read({ { 1, 80 } })
    H.same(OwnedLines(FM), { { "ocancel", 88, 2, false } }, "the complete list tells of it")
    list.full, list.asks = false, 0
    list.onAsk = function(n)
        if n == 2 then list.rows, list.full = { { 1, 80 } }, true end
    end
    list.Read({})
    H.eq(list.asks, 2, "waited until it said yes")
    H.eq(#OwnedLines(FM), 1, "nothing logged of the auction the loading list lacked")
end)

-- Rule (FRV-1040): with no complete list yet (or one stored incomplete by 1.241), a later incomplete list takes the first one's
-- place only when it is that list loaded further; once something is missing, sold or posted the first one stays as it is, as
-- old as it is, and the complete list tells the sale and the end, once each
H.test("owned list: incomplete lists one after the other lose nothing, the complete one tells the sale and the end (FRV-1040)", function()
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    list.full = false
    OpenAH(FM, env)
    env.FlushTimers()
    local function Held()
        local snap, ids = FM.R().owned.Tester, {}
        for _, entry in ipairs(FM.Split(snap.list, ",")) do
            local f = FM.Split(entry, ":")
            ids[#ids + 1] = FM.Dec(f[1]) .. f[#f - 1]
        end
        return { table.concat(ids, " "), snap.t, snap.part or false }
    end
    list.Read({ { 1, 80 }, { 4, 5, true, 3000 } })
    local t = env.clock
    H.same(Held(), { "1a 4s", FM.R().owned.Tester.t, false }, "the first one is the list")
    list.Read({ { 1, 80 }, { 2, 88 }, { 4, 5, true, 2700 } })
    local first = FM.R().owned.Tester.t
    H.same({ Held()[1], first > t }, { "1a 2a 4s", true }, "loaded further: it takes its place")
    for step, rows in ipairs({ { { 1, 80 }, { 2, 88 } },                                -- lacks a sale: it would be told twice
        { { 1, 80 }, { 2, 88 }, { 3, 5, true, 3000 }, { 4, 5, true, 1500 } },             -- shows a new one
        { { 2, 88, true, 3000 }, { 3, 102 }, { 4, 5, true, 1500 } } }) do                 -- lacks one, one sold, one is new
        list.Read(rows)
        H.same({ Held()[1], Held()[2], Held()[3] ~= false, #OwnedLines(FM) }, { "1a 2a 4s", first, true, 0 }, "step " .. step .. ": the first one stays, nothing booked")
    end
    list.full = true
    list.Read({ { 2, 88, true, 2700 }, { 3, 102 }, { 4, 5, true, 1200 } })
    H.same(OwnedLines(FM), { { "ocancel", 80, 1, false }, { "osold", 88, 2, true, 1 } }, "the sale and the end, once each")
    H.eq(FM.R().owned.Tester.part, nil, "a whole list")
end)

H.test("owned list: after a post an incomplete list does not take the first one's place: the post would be lost (FRV-1040)", function()
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    list.full = false
    OpenAH(FM, env)
    env.FlushTimers()
    list.Read({ { 1, 80 } })
    local first = FM.R().owned.Tester.t
    env.clock = env.clock + 600
    local posts = FM.R().posts
    posts[#posts + 1] = table.concat({ FM.Stamp(FM.Now()), "Tester", "4306", FM.Enc(5), FM.Enc(1000), "2", "c", FM.Enc(9) }, ",")
    list.Read({ { 1, 80 }, { 2, 88 } })
    H.eq(FM.R().owned.Tester.t, first, "as old as it was")
    H.eq(FM.OwnListings()["4306"].posts, 5, "the post still counts")
end)

-- Rule (FRV-1040): what does not age is taken from an incomplete list too: the variant of an auction whose link had no name yet
H.test("owned list: an incomplete list brings the \"of the ...\" of an auction the kept one could not name (FRV-1040)", function()
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    FM.GearVariant = function(link) return link end
    FM.GearBonusKey = function() return "77" end
    local named = false
    FM.LinkNameless = function() return not named end
    OpenAH(FM, env)
    env.FlushTimers()
    list.Read({ { 1, 80 }, { 2, 88 } })
    H.eq(FM.R().owned.Tester.bonus, "", "no link is loaded")
    list.full, named = false, true
    list.Read({ { 1, 80 }, { 3, 102 } })
    H.eq(FM.R().owned.Tester.bonus, FM.Enc(1) .. "=77", "the auction both have")
    list.Read({ { 1, 80 } })
    H.eq(FM.R().owned.Tester.bonus, FM.Enc(1) .. "=77", "once")
end)

-- Rule (FRV-109): every sold row the list before did not have is one sale, by auction, units and price: a stack sold
-- in parts writes an osold line per part with its units (two parts of the same size and price: nth 1 and 2); the
-- running rest's fall beyond those rows is an opart, and a rest that sold out is its row's sale, nothing more
H.test("owned list: a stack sold in parts writes an osold line per part, the running rest keeps its opart", function()
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    OpenAH(FM, env)
    env.FlushTimers()
    list.Read({ { 7, 11 }, { 8, 10 } })
    list.Read({ { 7, 5 }, { 7, 6, true }, { 8, 10 } })            -- 6 of 7 sold
    -- the line also says when the row's mail goes out: the list's time plus the row's 3000 seconds left
    H.eq(FM.Split(FM.R().events[1], ",")[11], FM.Stamp(env.clock + 3000), "the sold row's mail time")
    list.Read({ { 7, 6, true }, { 7, 3 }, { 8, 10 } })            -- 2 more bought, their row already gone
    list.Read({ { 7, 6, true }, { 7, 3, true }, { 8, 5 }, { 8, 5, true } }) -- 7 sold out, 5 of 8 sold
    list.Read({ { 8, 5, true }, { 7, 3, true }, { 8, 5, true } }) -- 8 sold out in a part of the same size and price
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
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    OpenAH(FM, env)
    env.FlushTimers()
    list.Read({ { 9, 10 } })
    list.Read({ { 9, 5 }, { 9, 5, true, 240 } })
    local mailA = FM.Stamp(env.clock + 240)
    list.Read({ { 9, 5, true, 3300 } }) -- 5 minutes later
    local mailB = FM.Stamp(env.clock + 3300)
    H.same(OwnedLines(FM), { { "osold", 5, 9, true, 1 }, { "osold", 5, 9, true, 1 } },
        "A's line and B's, no cancel of the rest: B's row holds it")
    H.same({ FM.Split(FM.R().events[1], ",")[11], FM.Split(FM.R().events[2], ",")[11] }, { mailA, mailB },
        "each with its own mail time")
    -- a list that lacks B's row (taken while loading), then one that shows it again: its line again, the same mail time
    list.Read({})
    list.Read({ { 9, 5, true, 2700 } })
    H.eq(#FM.R().events, 3, "the line written again")
    H.eq(FM.Split(FM.R().events[3], ",")[11], mailB, "with B's mail time: the readers take it for B's")
    -- a row the list before can still show is that row, as before: no line
    list.Read({ { 9, 5, true, 2400 } })
    H.eq(#FM.R().events, 3, "B's row again, nothing new")
end)

-- Rule (FRV-118, review round 1): with several sold rows of one units and price, each line takes its own row's mail
-- time: the older sales leave the list first, so the sale of nth k is the row with the k-th soonest mail, whatever
-- order the client lists them in
H.test("owned list: each sold row of one size and price logs its own mail time", function()
    local FM, env, ah = Load()
    local list = OwnedList(FM, env, ah)
    OpenAH(FM, env)
    env.FlushTimers()
    list.Read({ { 9, 15 } })
    list.Read({ { 9, 5 }, { 9, 5, true, 1800 }, { 9, 5, true, 240 } }) -- sales A (mail in 4 min) and B, B listed first
    local t2 = env.clock
    list.Read({ { 9, 5, true, 1500 }, { 9, 5, true, 3300 } })            -- A's mail went out, B listed, sale C
    local t3 = env.clock
    local mails, nths = {}, {}
    for i, e in ipairs(FM.R().events) do
        local f = FM.Split(e, ",")
        mails[i], nths[i] = f[11], FM.Dec(f[10])
    end
    H.same(nths, { 1, 2, 2 }, "A nth 1, B nth 2, C takes the place of a gone row: nth 2 again")
    H.same(mails, { FM.Stamp(t2 + 240), FM.Stamp(t2 + 1800), FM.Stamp(t3 + 3300) },
        "A's and B's mail times, and C's own, not B's (listed before it)")
    H.same(OwnedLines(FM), { { "osold", 5, 9, true, 1 }, { "osold", 5, 9, true, 2 }, { "osold", 5, 9, true, 2 } },
        "no cancel: C sold the rest")
end)
