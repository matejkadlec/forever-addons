-- ForeverFreeMarket scan/DeepScan.lua and scan/AHTraffic.lua: when a deep scan may start and how it asks (FRV-84, FRV-130).
-- Rules:
--   * the "FFM: scan" button at the AH and /ffm scan start the same deep scan as the automatic one; one may start only
--     with the AH open, nothing of it running, no Auctionator full scan running and the server's 15 minutes over.
--     FM.DeepScanRefusal says why not (the button is disabled with it in its tooltip), FM.StartDeepScan(true) prints
--     the same words and starts nothing then (FRV-84)
--   * its request (ReplicateItems) goes out only when the AH is free: the throttle ready, no item search, browse
--     search, owned-auctions query, post or purchase waiting for its answer (5 to 10 s at most), no post of several
--     auctions running, nothing sent in the last second; until then it is queued and says why. The automatic scan is
--     queued as the AH opens and waits 4 s (FRV-130)
--   * the server's 15 minutes start with a request it answered; no answer in 60 s: the same request 90 s later, 3 times,
--     then the 15 minutes count from the last request
--   * a list that comes within 5 minutes after a request without an answer is that request's: saved as ours, the 15
--     minutes from that request, no retry
--   * another AddOn's full scan (its ReplicateItems call, or a list nobody here asked for) starts the 15 minutes and is
--     saved like ours ("rep") when it could be read completely; inside the 15 minutes no new list can come
--   * an update with the count of the list the client holds is that list's, also after the 15 minutes: no list nobody
--     asked for and no late answer, logged once as such; a waiting request passes it over while that list's updates
--     keep coming (FRV-484)
--   * every attempt goes into r.scanLog (the last 50), /ffm scanlog prints the last ones
--   * the first automatic scan without a saved snapshot says in chat that it runs by itself, its repeat and where to
--     change it; a scan stopped by closing the AH names the server's wait and, before the first snapshot, that nothing
--     was saved (FRV-416)
-- The Auction House is the shared test one (lib/test_ah.lua): its list comes seconds after the request and in parts, its
-- throttle is busy while a message is on its way. What the live client sends is in-game QA.

local H = require("harness")
local AH = require("test_ah")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/DeepScan.lua",
    "core/SlashCommands.lua" }
local HERB, SACK = 9001, 9101 -- a stackable good and one sold per auction

local function Load(options)
    local o = { replicates = true, wholeSeconds = true, frame = 0.25 } -- (a quarter: the clock adds it up exactly)
    for k, v in pairs(options or {}) do o[k] = v end
    local w = AH.With(FILES, o)
    local FM = w.FM
    FM.InitializeSavedData()
    FM.UpdateAHButton = function() end -- the button itself is ui/AHButton.lua
    FM.IsGear = function() return false end -- trade/sources/ reads the client
    -- the snapshot is scan/Snapshot.lua's: here only what the deep scan hands it
    FM.saved = {}
    FM.NewSnapshot = function(source) return { source = source, n = 0 } end
    FM.SnapshotAdd = function(snap) snap.n = snap.n + 1 end
    FM.FeedAuctionator = function(_, done) done(0) end
    FM.FinalizeSnapshot = function(snap, done)
        FM.saved[#FM.saved + 1] = snap
        done()
    end
    return FM, w.env, w
end

-- How often the full scan was asked for, by anyone
local function Asked(w) return #w.Calls("ReplicateItems") end

local function Has(text, part)
    return type(text) == "string" and text:find(part, 1, true) ~= nil
end

local function Printed(env, part)
    for _, line in ipairs(env.printed) do
        if Has(line, part) then return true end
    end
    return false
end

-- The Auction House has n auctions from now on (unreadable = the list has no item ID of the first ones)
local function Auctions(w, n, unreadable)
    local rows = {}
    for i = 1, n do rows[i] = { 100, 1, listed = i <= (unreadable or 0) and { noItem = true } or nil } end
    w.List(HERB, rows)
end

-- Until the next update of the list comes, the first of a new list's
local function Arrive(w)
    local before = w.fired.REPLICATE_ITEM_LIST_UPDATE or 0
    local came = w.Until(function() return (w.fired.REPLICATE_ITEM_LIST_UPDATE or 0) > before end, 90)
    H.eq(came, true, "(an update of the list comes)")
end

-- Its other parts come, the list stays quiet: the walk starts and the snapshot is saved
local function Settle(w)
    w.Run(3)
    H.eq(w.Until(function() return w.FM.deep.state == "idle" end, 30), true, "(the list is read)")
end

-- No answer comes: until the request gives up waiting
local function GivesUp(w)
    H.eq(w.Until(function() return w.FM.deep.state ~= "waiting" end, 70), true, "(it gives up)")
end

local function LastAttempt(FM)
    local log = FM.R().scanLog
    return log and log[#log]
end

-- A /ffm scanlog line without its colors
local function Plain(line)
    return (line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("deep scan: it starts only with the AH open, and then once until the 15 minutes are over", function()
    local FM, env, w = Load()
    Auctions(w, 3)
    FM.ahOpen = false
    H.eq(Has(FM.DeepScanRefusal(), "Open the Auction House first."), true, "closed AH")
    H.eq(FM.StartDeepScan(true), false, "nothing starts")
    H.eq(Asked(w), 0, "nothing asked")
    H.eq(Has(env.printed[#env.printed], "Open the Auction House first."), true, "the chat says the same")

    FM.ahOpen = true
    H.eq(FM.DeepScanRefusal(), nil, "open AH, nothing running, never scanned: it may start")
    H.eq(FM.StartDeepScan(true), true, "a click starts it")
    H.eq(Asked(w), 1, "the AH is free: the server is asked at once")
    H.eq(Has(FM.DeepScanRefusal(), "already running: waiting for the server's list"), true, "while it waits")
    H.eq(FM.StartDeepScan(true), false, "a second click starts nothing")
    H.eq(Asked(w), 1, "still asked once")

    local requested = env.clock
    Arrive(w)
    H.eq(env.clock > requested, true, "(the list comes later)")
    H.eq(FM.R().lastReplicateT, requested, "the answer starts the 15 minutes at the request")
    Settle(w)
    H.eq(#FM.saved, 1, "the list is saved")
    H.eq(FM.saved[1].source, "fm", "as a deep scan")
    H.eq(FM.saved[1].n, 3, "every auction")
    H.eq(FM.deep.state, "idle", "done")
    w.Run(requested + 30 - env.clock)
    H.eq(Has(FM.DeepScanRefusal(), "every 15 minutes, next one in 14:30"), true, "the server's 15 minutes: " .. tostring(FM.DeepScanRefusal()))
    w.Run(requested + 15 * 60 - env.clock)
    H.eq(FM.DeepScanRefusal(), nil, "after 15 minutes it may start again")
end)

H.test("deep scan: not while it reads or saves, nor while Auctionator runs its own full scan", function()
    local FM = Load()
    FM.ahOpen = true
    FM.deep.state, FM.deep.progress = "walking", 0.42
    H.eq(Has(FM.DeepScanRefusal(), "reading the list, 42%"), true, "the progress")
    FM.deep.state = "saving"
    H.eq(Has(FM.DeepScanRefusal(), "already running: saving it"), true, "while it saves")
    FM.deep.state = "idle"
    FM.aucReplicateRunning = true
    H.eq(Has(FM.DeepScanRefusal(), "Auctionator is running its own full scan"), true, "Auctionator's own")
    FM.aucReplicateRunning = false
    H.eq(FM.DeepScanRefusal(), nil, "then it may start")
end)

H.test("deep scan: the request waits until the throttle is ready and a search has its answer (FRV-130)", function()
    local FM, env, w = Load()
    FM.ahOpen = true
    w.Hold(true)
    H.eq(FM.StartDeepScan(true), true, "queued")
    H.eq(Asked(w), 0, "not asked while the throttle is busy")
    H.eq(Printed(env, "Deep scan waits for the Auction House to be free:"), true, "a click says why it waits")
    H.eq(Has(FM.DeepScanRefusal(), "waits for the Auction House to be free: the AH's message throttle is busy"), true,
        "the button says why")
    H.eq(FM.DeepScanWantsAH(), true, "the sniper and the owned-auctions query hold back")

    w.Hold(false)
    -- a search (Blizzard's, another AddOn's, the sniper's last one) that leaves the throttle ready while it waits
    local queued = env.clock
    w.nextMute.search = 0.5
    env.C_AuctionHouse.SendSearchQuery(env.C_AuctionHouse.MakeItemKey(HERB))
    w.Run(0.25)
    H.eq(FM.AHThrottleState(), "ready", "(the throttle is ready)")
    H.eq(Asked(w), 0, "not while the search waits for its answer")
    H.eq(Has(FM.DeepScanRefusal(), "waiting for the answer to an item search"), true, tostring(FM.DeepScanRefusal()))
    w.Run(0.5)
    H.eq(w.fired.COMMODITY_SEARCH_RESULTS_UPDATED, 1, "(the search has its answer)")
    H.eq(Asked(w), 0, "not in the second after a request")
    w.Run(0.25)
    H.eq(Asked(w), 1, "then it goes")
    H.eq(w.Calls("ReplicateItems")[1].at, queued + 1, "a second after the search")
    local a = LastAttempt(FM)
    H.eq(a.how, "manual", "logged as the click's")
    H.eq(a.q, 1, "queued for a second")
    H.eq(Has(a.busy, "the AH's message throttle is busy"), true, "what held it: " .. tostring(a.busy))
    H.eq(Has(a.busy, "waiting for the answer to an item search"), true, "and the search")
    H.eq(a.thr, "ready", "the throttle at the request")
    H.eq(Has(a.before, "search 1.0s"), true, "the search a second before: " .. tostring(a.before))
end)

H.test("deep scan: the owned-auctions query, a post and a post of several auctions hold it too; a lost answer not forever (FRV-130)", function()
    -- (every message here leaves the throttle ready while it waits, so its own rule is what holds the request)
    local FM, env, w = Load({ multisell = "server" })
    local ah = env.C_AuctionHouse
    local function Slot(n) return env.ItemLocation:CreateFromBagAndSlot(0, n) end
    w.Give(HERB, 1)
    w.Give(SACK, 10)
    FM.ahOpen = true
    FM.HookAHTraffic()
    w.nextMute.owned = 1.5
    ah.QueryOwnedAuctions({})
    FM.StartDeepScan(false)
    H.eq(Asked(w), 0, "not while the owned-auctions query waits")
    local loading = true
    FM.OwnedListLoading = function() return loading end -- scan/OwnedList.lua reads the list until it is complete
    w.Run(1.25)
    H.eq(Has(FM.DeepScanRefusal(), "waiting for the answer to the list of your auctions"), true, tostring(FM.DeepScanRefusal()))
    w.Run(2)
    H.eq(w.fired.OWNED_AUCTIONS_UPDATED, 1, "(the query has its answer)")
    H.eq(Asked(w), 0, "not while the list still loads")
    H.eq(Has(FM.DeepScanRefusal(), "the list of your auctions is still loading"), true, tostring(FM.DeepScanRefusal()))
    loading = false
    w.nextMute.post = 4
    ah.PostCommodity(Slot(1), 2, 1, 100)
    w.Run(2)
    H.eq(Asked(w), 0, "not while a post waits for its auction")
    H.eq(Has(FM.DeepScanRefusal(), "waiting for the answer to a post"), true, tostring(FM.DeepScanRefusal()))
    ah.PostItem(Slot(2), 2, 10, 900, 1000) -- ten auctions, created one by one
    H.eq(w.Until(function() return #w.server.posted >= 8 end, 30), true, "(the first post and seven of the ten)")
    H.eq(FM.AHThrottleState(), "ready", "(the throttle is ready)")
    H.eq(Asked(w), 0, "not while several auctions are created")
    H.eq(Has(FM.DeepScanRefusal(), "posting several auctions"), true, tostring(FM.DeepScanRefusal()))
    w.nextMute.search = true -- its answer never comes
    ah.SendSearchQuery(ah.MakeItemKey(HERB))
    local searched = env.clock
    w.Run(4)
    H.eq(#w.server.posted, 11, "(every auction is there)")
    H.eq(Asked(w), 0, "a search without its answer holds it for a while")
    w.Run(2)
    H.eq(Asked(w), 1, "but not longer than 5 s")
    local after = w.Calls("ReplicateItems")[1].at - searched
    H.eq(after >= 5 and after <= 5.25, true, "after 5 s, with the queue's next look: " .. after)
end)

H.test("deep scan: Blizzard's search refresh after a purchase and a bidder's name hold it too (FRV-130)", function()
    local FM, env, w = Load()
    w.MyAuction(HERB, 200, 1, 8, { id = 77, bid = 100 })
    w.OtherBids(77, 100)
    FM.ahOpen = true
    FM.HookAHTraffic()
    w.nextMute.search = 3 -- (the throttle stays ready while it waits, as with the bidder's name below)
    -- the buy dialog closes after a purchase: Blizzard refreshes the list
    env.C_AuctionHouse.RefreshCommoditySearchResults(HERB)
    FM.StartDeepScan(false)
    w.Run(2)
    H.eq(Asked(w), 0, "not while the refresh waits for its results")
    H.eq(Has(FM.DeepScanRefusal(), "waiting for the answer to an item search"), true, tostring(FM.DeepScanRefusal()))
    w.nextMute.owned = 3
    env.C_AuctionHouse.RequestOwnedAuctionBidderInfo(77) -- the Auctions tab asks for a bidder's name
    w.Run(2)
    H.eq(w.fired.COMMODITY_SEARCH_RESULTS_UPDATED, 1, "(the refresh has its results)")
    H.eq(Asked(w), 0, "not while a bidder's name is asked for")
    H.eq(Has(FM.DeepScanRefusal(), "waiting for the answer to a bidder's name"), true, tostring(FM.DeepScanRefusal()))
    w.Run(2)
    H.eq(w.fired.OWNED_AUCTION_BIDDER_INFO_RECEIVED, 1, "(the name is there)")
    H.eq(Asked(w), 1, "then it goes")
end)

H.test("deep scan: no answer means again 90 s later, three times, then the 15 minutes from the last request (FRV-130)", function()
    local FM, env, w = Load()
    FM.ahOpen = true
    w.nextLost.replicate = true
    H.eq(FM.StartDeepScan(false), true, "the automatic scan")
    H.eq(Asked(w), 1, "asked")
    H.eq(FM.R().lastReplicateT, 0, "a request alone starts no 15 minutes")
    w.Run(60)
    H.eq(FM.deep.state, "waiting", "60 s it waits")
    GivesUp(w)
    H.eq(env.clock - w.Calls("ReplicateItems")[1].at <= 61, true, "not longer")
    H.eq(FM.deep.state, "idle", "no answer in 60 s")
    H.eq(Printed(env, "no answer from the Auction House in 60 s"), true, "the chat says what happened")
    H.eq(Printed(env, "(try 2 of 4)"), true, "and which try comes")
    H.eq(Has(FM.DeepScanRefusal(), "tries again in 1:30 (try 2 of 4)"), true, tostring(FM.DeepScanRefusal()))
    H.eq(LastAttempt(FM).out, "none", "logged")
    H.eq(LastAttempt(FM).next, FM.Now() + 90, "with its next try")
    FM.MaybeAutoDeepScan()
    H.eq(Asked(w), 1, "the rescan waits for the retry")
    for try = 2, 4 do
        w.nextLost.replicate = true
        w.Run(89)
        H.eq(Asked(w), try - 1, "not before its 90 s")
        w.Run(1)
        H.eq(Asked(w), try, "try " .. try)
        H.eq(LastAttempt(FM).how, "retry", "a retry")
        H.eq(LastAttempt(FM).try, try, "its number")
        GivesUp(w)
    end
    local lastRequest = math.floor(w.Calls("ReplicateItems")[4].at)
    H.eq(LastAttempt(FM).out, "gave", "the last try")
    H.eq(Printed(env, "no answer from the Auction House after 4 tries"), true, "the chat says it")
    H.eq(FM.R().lastReplicateT, lastRequest, "the 15 minutes count from the last request")
    w.Run(lastRequest + 70 - env.clock)
    H.eq(Has(FM.DeepScanRefusal(), "next one in 13:50"), true, tostring(FM.DeepScanRefusal()))
    w.Run(120)
    H.eq(Asked(w), 4, "no fifth try")
end)

H.test("deep scan: a list after the request gave up waiting is its late answer: saved, no retry (FRV-130)", function()
    local FM, env, w = Load()
    Auctions(w, 4)
    FM.ahOpen = true
    w.nextLate.replicate = 80
    FM.StartDeepScan(false)
    local requested = env.clock
    GivesUp(w)
    H.eq(LastAttempt(FM).out, "none", "no answer in time")
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 1, "the late list is saved")
    H.eq(FM.saved[1].source, "fm", "as our deep scan")
    H.eq(FM.R().lastReplicateT, requested, "the 15 minutes from its request")
    H.eq(LastAttempt(FM).how, "late", "logged as a late answer")
    H.eq(LastAttempt(FM).req, requested, "to that request")
    w.Run(90) -- past the retry's time
    H.eq(Asked(w), 1, "the retry is off")
end)

H.test("deep scan: another AddOn's full scan starts the 15 minutes and is saved; ours does not ask inside them (FRV-130)", function()
    local FM, env, w = Load()
    Auctions(w, 5)
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    w.Fire("AUCTION_HOUSE_SHOW") -- the hooks
    local called = env.clock
    env.C_AuctionHouse.ReplicateItems() -- another AddOn
    H.eq(Has(FM.DeepScanRefusal(), "Another AddOn asked for the full list"), true, tostring(FM.DeepScanRefusal()))
    H.eq(FM.R().lastReplicateT, 0, "its request alone starts nothing yet")
    Arrive(w)
    H.eq(FM.R().lastReplicateT, called, "its list starts the 15 minutes at its call")
    Settle(w)
    H.eq(#FM.saved, 1, "its list is saved")
    H.eq(FM.saved[1].source, "rep", "as another AddOn's full scan")
    H.eq(LastAttempt(FM).how, "addon", "logged")
    H.eq(LastAttempt(FM).out, "ok", "saved")
    H.eq(Has(FM.DeepScanRefusal(), "Another AddOn's full scan used the server's 15 minutes"), true, tostring(FM.DeepScanRefusal()))
    FM.GetSettings().autoDeepScan = true
    FM.MaybeAutoDeepScan()
    H.eq(Asked(w), 1, "ours does not ask inside its 15 minutes")

    env.C_AuctionHouse.ReplicateItems() -- once more inside them
    H.eq(LastAttempt(FM).out, "inwin", "noted, no list expected")
    H.eq(FM.deep.state, "idle", "nothing waits for it")
end)

H.test("deep scan: another AddOn's call takes the place of our queued request; without a list nothing is held (FRV-130)", function()
    local FM, env, w = Load()
    FM.ahOpen = true
    w.Fire("AUCTION_HOUSE_SHOW") -- the automatic scan queued, 4 s before it may go
    H.eq(FM.deep.state, "queued", "queued as the AH opens")
    H.eq(Has(FM.DeepScanRefusal(), "the Auction House just opened"), true, tostring(FM.DeepScanRefusal()))
    H.eq(FM.DeepScanWantsAH(), false, "the first seconds belong to the others")
    w.nextLost.replicate = true
    env.C_AuctionHouse.ReplicateItems() -- another AddOn is quicker
    H.eq(FM.deep.state, "waiting", "ours gives way and reads theirs")
    GivesUp(w)
    H.eq(LastAttempt(FM).out, "nolist", "its request got no list")
    H.eq(FM.R().lastReplicateT, 0, "the 15 minutes did not start")
    H.eq(FM.DeepScanRefusal(), nil, "ours may go")
    H.eq(Printed(env, "Failed to deep scan"), false, "another AddOn's request is not ours to report")
end)

H.test("deep scan: the automatic scan waits 4 s after the AH opens, then goes (FRV-130)", function()
    local FM, _, w = Load()
    w.Fire("AUCTION_HOUSE_SHOW")
    w.Run(3.875)
    H.eq(Asked(w), 0, "not in the first seconds")
    w.Run(0.125)
    H.eq(Asked(w), 1, "then it goes")
    H.eq(FM.DeepScanWantsAH(), true, "and holds the AH while it waits for the server")
end)

H.test("deep scan: a list nobody here asked for is saved when it arrives in steps, never inside the 15 minutes (FRV-130)", function()
    local FM, env, w = Load()
    Auctions(w, 4)
    FM.ahOpen = true
    w.o.fullSteps = 1
    w.FullComes() -- one update only: perhaps the list read already
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 0, "one update is not taken for a full scan")
    H.eq(LastAttempt(FM).out, "one", "noted")
    H.eq(FM.R().lastReplicateT, 0, "no 15 minutes from it")

    Auctions(w, 6)
    w.o.fullSteps = 3
    w.FullComes()
    Arrive(w)
    local arrived = FM.Now()
    Settle(w)
    H.eq(#FM.saved, 1, "a list that arrives in steps is saved")
    H.eq(FM.saved[1].source, "rep", "as another AddOn's")
    H.eq(LastAttempt(FM).how, "list", "logged")
    H.eq(FM.R().lastReplicateT, arrived, "the 15 minutes from its arrival")

    local logged = #FM.R().scanLog
    Auctions(w, 7)
    w.FullComes() -- the list read already, its count still changing (a walk cut off while it changed)
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 1, "inside the 15 minutes an update belongs to the list read already")
    H.eq(#FM.R().scanLog, logged, "and makes no attempt")
    -- after them an update with the count it had last is still that list's (FRV-484)
    w.Run(arrived + 15 * 60 + 1 - env.clock)
    w.FullAgain(2)
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 1, "not read again")
    H.eq(LastAttempt(FM).how, "old", "logged as the list read already")
    H.eq(LastAttempt(FM).n, 7, "with the count it had last")
    H.eq(FM.R().lastReplicateT, arrived, "no new 15 minutes")
end)

-- FRV-484: the client keeps firing REPLICATE_ITEM_LIST_UPDATE for the list read already, also after the server's 15
-- minutes (the maintainer's scan log of 2026-12-10: a "list nobody here asked for" right as they ended, with exactly
-- the auctions of the list read 15 minutes before, blocked the next deep scan for 15 minutes and saved nothing)
H.test("deep scan: an update of the list read already, after the 15 minutes, is no new full scan (FRV-484)", function()
    local FM, env, w = Load()
    Auctions(w, 5)
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    local requested = env.clock
    FM.StartDeepScan(true)
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 1, "our deep scan is saved")
    local read = FM.Now()
    local logged = #FM.R().scanLog
    -- its updates keep coming every few seconds, up to the end of the 15 minutes and after it
    local left = requested + 15 * 60 + 30 - env.clock
    w.FullAgain(math.floor(left / 5), 5)
    w.Run(left)
    H.eq(#FM.saved, 1, "nothing read or saved again")
    H.eq(FM.deep.state, "idle", "nothing waits for a list")
    H.eq(FM.R().lastReplicateT, requested, "the 15 minutes did not start again")
    H.eq(FM.R().lastReplicateBy, "fm", "they stay our deep scan's")
    H.eq(FM.DeepScanRefusal(), nil, "a deep scan may start")
    H.eq(#FM.R().scanLog, logged + 1, "one line in the log, not one per update")
    local a = LastAttempt(FM)
    H.eq(a.how, "old", "an update of the list read already")
    H.eq(a.out, "old", "taken for no new full scan")
    H.eq(a.n, 5, "with its auctions")
    H.eq(a.gap, 5, "and the seconds since its previous update")
    H.eq(a.of ~= nil and a.of >= requested and a.of <= read, true, "the list it belongs to: " .. tostring(a.of))
    local line = Plain(FM.DescribeScanAttempt(a))
    H.eq(Has(line, "an update of the list read already: the same 5 auctions as the list of"), true, line)
    H.eq(Has(line, "no new full scan: the 15 minutes did not start"), true, line)
    H.eq(Has(line, "its previous update 5 s before"), true, line)
    H.eq(Has(line, "nobody here asked"), false, line)

    -- our next request: the old list's updates that keep coming are no answer, the new list is
    Auctions(w, 7)
    w.nextLate.replicate = 3
    local again = FM.Now()
    FM.StartDeepScan(true)
    H.eq(Asked(w), 2, "asked")
    w.FullAgain(2, 1)
    w.Run(2.5)
    H.eq(FM.deep.state, "waiting", "it still waits for its list")
    H.eq(FM.R().lastReplicateT, requested, "no answer yet: the 15 minutes did not start")
    Arrive(w)
    H.eq(FM.R().lastReplicateT, again, "the new list starts them at the request")
    Settle(w)
    H.eq(#FM.saved, 2, "and is saved")
    H.eq(FM.saved[2].n, 7, "with every auction of it")
    a = LastAttempt(FM)
    H.eq(a.old, 2, "the updates passed over are logged")
    H.eq(Has(Plain(FM.DescribeScanAttempt(a)), "2 updates of the list before passed over"), true,
        Plain(FM.DescribeScanAttempt(a)))
end)

H.test("deep scan: after a /reload the scan log names the list the client holds (FRV-484)", function()
    local FM, env, w = Load()
    Auctions(w, 5)
    FM.GetSettings().autoDeepScan = false
    -- the session before the /reload read a list of 5 auctions, which the client still holds; its 15 minutes ended a minute ago
    -- (with the AH closed this session's AddOn hears nothing of that list)
    local read = env.clock
    w.FullComes()
    w.Run(16 * 60)
    H.eq(env.C_AuctionHouse.GetNumReplicateItems(), 5, "(the client holds it)")
    H.eq(FM.R().scanLog, nil, "(and this session saw none of it)")
    FM.R().scanLog = { { t = read, how = "manual", out = "ok", n = 5 } }
    FM.R().lastReplicateT, FM.R().lastReplicateBy = read, "fm"
    FM.ahOpen = true
    w.FullAgain(2)
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 0, "not read as a new list")
    H.eq(FM.R().lastReplicateT, read, "no new 15 minutes")
    H.eq(LastAttempt(FM).how, "old", "logged as the list read already")
    H.eq(LastAttempt(FM).of, read, "the list of the log's line")
    H.eq(FM.DeepScanRefusal(), nil, "a deep scan may start")

    -- a list with another count is still a new one
    Auctions(w, 6)
    w.FullComes()
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 1, "saved")
    H.eq(LastAttempt(FM).how, "list", "as a list nobody here asked for")
end)

H.test("deep scan: once the old list's updates stopped, a request's answer with its count is taken (FRV-484)", function()
    local FM, _, w = Load()
    Auctions(w, 5)
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    FM.StartDeepScan(true)
    Arrive(w)
    Settle(w)
    -- a quiet AH: the next list has the same auctions, at its first update already, and the old list's updates ended long ago
    w.Run(15 * 60)
    w.o.fullSteps = 1
    local again = FM.Now()
    FM.StartDeepScan(true)
    Arrive(w)
    H.eq(FM.R().lastReplicateT, again, "taken for the answer")
    Settle(w)
    H.eq(#FM.saved, 2, "and saved")
end)

H.test("deep scan: after the 15 minutes another AddOn's new list or call is still read and saved (FRV-484, FRV-130)", function()
    local FM, env, w = Load()
    Auctions(w, 5)
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    FM.StartDeepScan(true)
    Arrive(w)
    Settle(w)
    w.Run(15 * 60)
    w.FullAgain() -- the old list's, right after the 15 minutes
    Arrive(w)
    H.eq(LastAttempt(FM).how, "old", "taken for the list read already")

    -- a list with another count that nobody here asked for: a new full scan
    Auctions(w, 6)
    w.Run(0.875)
    w.FullComes()
    Arrive(w)
    local arrived = FM.Now()
    Settle(w)
    H.eq(#FM.saved, 2, "saved")
    H.eq(FM.saved[2].source, "rep", "as another AddOn's")
    local a = LastAttempt(FM)
    H.eq(a.how, "list", "logged as a list nobody here asked for")
    H.eq(a.was, 5, "with the list the client held before")
    H.eq(a.gap, 1, "and that list's last update")
    H.eq(Has(Plain(FM.DescribeScanAttempt(a)), "the list before had 5 auctions; its previous update 1 s before"), true,
        Plain(FM.DescribeScanAttempt(a)))
    H.eq(FM.R().lastReplicateT, arrived, "its 15 minutes")
    H.eq(FM.R().lastReplicateBy, "rep", "another AddOn's")

    -- another AddOn's call after them: the old list's updates are passed over until its list comes
    w.Run(15 * 60)
    w.FullAgain()
    Arrive(w)
    Auctions(w, 8)
    w.nextLate.replicate = 4
    local called = FM.Now()
    env.C_AuctionHouse.ReplicateItems()
    H.eq(FM.deep.state, "waiting", "its list is awaited")
    w.FullAgain(1, 2)
    Arrive(w)
    H.eq(FM.R().lastReplicateT, arrived, "an update of the old list is not its answer")
    Arrive(w)
    H.eq(FM.R().lastReplicateT, called, "its list starts the 15 minutes at its call")
    Settle(w)
    H.eq(#FM.saved, 3, "and is saved")
    H.eq(LastAttempt(FM).how, "addon", "as another AddOn's call")
    H.eq(LastAttempt(FM).old, 1, "with the update passed over")
end)

H.test("deep scan: an update of the list read already is no late answer; the late list still is (FRV-484, FRV-130)", function()
    local FM, _, w = Load()
    Auctions(w, 5)
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    FM.StartDeepScan(true)
    Arrive(w)
    Settle(w)
    w.Run(15 * 60)
    Auctions(w, 6)
    local requested = FM.Now()
    w.nextLate.replicate = 80
    FM.StartDeepScan(true)
    GivesUp(w)
    H.eq(LastAttempt(FM).out, "none", "no answer in time")
    w.Run(10)
    w.FullAgain(2) -- the old list's
    Arrive(w)
    w.Run(4)
    H.eq(FM.deep.state, "idle", "not taken for the late answer")
    H.eq(#FM.saved, 1, "nothing saved")
    H.eq(LastAttempt(FM).how, "old", "logged as the list read already")

    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 2, "the late list is saved")
    H.eq(FM.saved[2].source, "fm", "as our deep scan")
    H.eq(LastAttempt(FM).how, "late", "logged as the late answer")
    H.eq(LastAttempt(FM).req, requested, "to that request")
    H.eq(FM.R().lastReplicateT, requested, "the 15 minutes from it")
end)

H.test("deep scan: another AddOn's list is saved only when it could be read completely, ours always (FRV-130)", function()
    local FM, env, w = Load()
    Auctions(w, 100, 2)
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    w.Fire("AUCTION_HOUSE_SHOW")
    env.C_AuctionHouse.ReplicateItems()
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 0, "98 of 100 readable: not saved")
    H.eq(LastAttempt(FM).out, "part", "logged")
    H.eq(LastAttempt(FM).read, 98, "with what was read")

    w.Run(15 * 60)
    FM.StartDeepScan(true)
    Arrive(w)
    Settle(w)
    H.eq(#FM.saved, 1, "ours is saved all the same")
    H.eq(FM.saved[1].n, 98, "with the auctions it could read")
end)

H.test("deep scan: closing the AH ends a queued or waiting request and the retries (FRV-130)", function()
    local FM, env, w = Load()
    FM.ahOpen = true
    w.Hold(true)
    FM.StartDeepScan(false)
    w.Run(3)
    FM.ahOpen = false
    w.Fire("AUCTION_HOUSE_CLOSED")
    H.eq(FM.deep.state, "idle", "the queue ends")
    H.eq(LastAttempt(FM).out, "qclosed", "logged: the AH was never free")
    H.eq(Has(LastAttempt(FM).busy, "throttle is busy"), true, "with why")

    w.Hold(false)
    FM.ahOpen = true
    w.nextLost.replicate = true
    FM.StartDeepScan(false)
    GivesUp(w)
    H.eq(FM.deep.retries, 1, "a retry waits")
    FM.ahOpen = false
    w.Fire("AUCTION_HOUSE_CLOSED")
    FM.ahOpen = true
    H.eq(FM.DeepScanRefusal(), nil, "a new visit starts afresh")
    w.Run(100)
    H.eq(Asked(w), 1, "the old retry does not fire")

    FM.StartDeepScan(false)
    FM.ahOpen = false
    w.Fire("AUCTION_HOUSE_CLOSED")
    H.eq(LastAttempt(FM).out, "closed", "a request waiting for its list ends")
    H.eq(Printed(env, "Deep scan stopped: the Auction House was closed"), true, "the chat says it")
end)

-- FRV-595: "Chat lines for automatic scans" (chatSummary). A scan you start says "started" and, cut off by closing the
-- AH, "stopped" in red, whatever the switch says. One that starts by itself says neither "started" nor anything red: its
-- "stopped" line is a plain one under the switch. Its one other line is the snapshot's (snapshot_test.lua), which hears
-- from the scan whether you started it and whether it is the first automatic one of this realm and faction (FRV-416)
local RED = "|cFFFF0000"

local function Lines(env, part)
    local list = {}
    for _, line in ipairs(env.printed) do
        if Has(line, part) then list[#list + 1] = line end
    end
    return list
end

-- A scan started by hand or by itself, with the switch on or off; saved, or cut off by closing the AH 20 s after its request
local function OneScan(manual, switch, closed)
    local FM, env, w = Load()
    Auctions(w, 3)
    FM.GetSettings().chatSummary = switch
    if manual then
        FM.ahOpen = true
        FM.StartDeepScan(true)
    else
        w.Fire("AUCTION_HOUSE_SHOW")
        w.Run(4)
    end
    H.eq(Asked(w), 1, "the scan goes")
    local requested = env.clock
    Arrive(w)
    if closed then
        w.FullAgain(20, 1) -- the list never stays quiet: it is not read yet
        w.Run(requested + 20 - env.clock)
        H.eq(FM.deep.state, "waiting", "(not read yet)")
        w.Fire("AUCTION_HOUSE_CLOSED")
    else
        Settle(w)
    end
    return FM, env, w
end

H.test("deep scan: a scan you start says started and stopped, with the chat lines for automatic scans on or off", function()
    for _, switch in ipairs({ true, false }) do
        local what = "the switch " .. (switch and "on" or "off") .. ": "
        local FM, env = OneScan(true, switch)
        H.eq(#Lines(env, "Deep scan started, it takes a few seconds."), 1, what .. "started")
        H.same({ FM.saved[1].byPlayer, FM.saved[1].firstAuto }, { true, nil }, what .. "its snapshot is yours")
        _, env = OneScan(true, switch, true)
        local stopped = Lines(env, "Deep scan stopped: the Auction House was closed. The server allows the next one in 14:40.")
        H.eq(#stopped, 1, what .. "stopped")
        H.eq(Has(stopped[1], RED), true, what .. "in red")
        H.eq(Has(stopped[1], "Nothing was saved yet: the marketplace stays empty until the next deep scan."), true, what .. "nothing saved")
    end
end)

H.test("deep scan: a scan that starts by itself says no started line; its stopped line is plain and under the switch", function()
    for _, switch in ipairs({ true, false }) do
        local what = "the switch " .. (switch and "on" or "off") .. ": "
        local FM, env = OneScan(false, switch)
        H.same(env.printed, {}, what .. "nothing until it is saved")
        H.same({ FM.saved[1].byPlayer, FM.saved[1].firstAuto }, { nil, true }, what .. "the first automatic one")
        _, env = OneScan(false, switch, true)
        H.eq(#env.printed, switch and 1 or 0, what .. "one line or none")
        if switch then
            H.eq(Has(env.printed[1], "Deep scan stopped: the Auction House was closed. The server allows the next one in 14:40."), true, env.printed[1])
            H.eq(Has(env.printed[1], RED), false, "not red")
        end
    end
end)

H.test("deep scan: a retry keeps who started the scan; a real failure is red whatever the switch says", function()
    for _, manual in ipairs({ true, false }) do
        local what = manual and "yours: " or "automatic: "
        local FM, env, w = Load()
        Auctions(w, 3)
        FM.GetSettings().chatSummary = false
        w.nextLost.replicate = true
        if manual then
            FM.ahOpen = true
            FM.StartDeepScan(true)
        else
            w.Fire("AUCTION_HOUSE_SHOW")
            w.Run(4)
        end
        -- no answer: the retries, until one is answered
        GivesUp(w)
        H.eq(#Lines(env, RED) > 0, true, what .. "no answer is an error line")
        local before = #Lines(env, "Deep scan started")
        w.Run(90)
        H.eq(Asked(w), 2, what .. "asked again")
        H.eq(#Lines(env, "Deep scan started"), manual and before + 1 or 0, what .. "its started line")
        Arrive(w)
        Settle(w)
        H.eq(FM.saved[1] and FM.saved[1].byPlayer, manual or nil, what .. "the snapshot's owner")
    end
end)

H.test("deep scan: a later automatic scan is no first one, its stop does not say that nothing was saved (FRV-416)", function()
    local FM, env, w = OneScan(true, true)
    FM.R().last = { t = FM.Now(), fp = {} } -- scan/Snapshot.lua saves it (stubbed here)
    w.Run(15 * 60)
    FM.ahOpen = true
    FM.MaybeAutoDeepScan()
    H.eq(Asked(w), 2, "the automatic scan")
    Arrive(w)
    Settle(w)
    H.same({ FM.saved[2].byPlayer, FM.saved[2].firstAuto }, {}, "neither yours nor the first")
    w.Run(15 * 60)
    w.nextLate.replicate = 5
    FM.MaybeAutoDeepScan()
    Arrive(w)
    w.Fire("AUCTION_HOUSE_CLOSED") -- 5 s after its request
    local line = env.printed[#env.printed]
    H.eq(Has(line, "Deep scan stopped: the Auction House was closed. The server allows the next one in 14:55."), true, line)
    H.eq(Has(line, "Nothing was saved"), false, "a snapshot is saved")
    H.eq(FM.DeepScanNextIn(), "14:55", "the time the marketplace names away from the AH")
    FM.ahOpen = true
    H.same({ Has(FM.DeepScanRefusal(), "next one in 14:55"), (select(2, FM.DeepScanRefusal())) }, { true, "window" },
        "the AH's button names the same")
end)

H.test("deep scan: /ffm scanlog prints the last attempts with their state and outcome; 50 are kept (FRV-130)", function()
    local FM, env, w = Load()
    local ah = env.C_AuctionHouse
    Auctions(w, 3)
    FM.ahOpen = true
    FM.HookAHTraffic()
    w.nextLate.search = 0.25
    ah.SendSearchQuery(ah.MakeItemKey(HERB))
    w.Run(1)
    w.nextLost.replicate = true
    FM.StartDeepScan(false)
    H.eq(Asked(w), 1, "(asked at once)")
    w.Run(10)
    ah.SendSearchQuery(ah.MakeItemKey(HERB)) -- someone searches while it waits
    GivesUp(w)
    w.Run(90)
    Arrive(w)
    Settle(w)
    env.printed = {}
    FM.PrintScanLog()
    local text = (table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    H.eq(Has(text, "The last 2 deep scan attempts"), true, text)
    H.eq(Has(text, "automatic: no answer in 60 s, next try"), true, "the first try")
    H.eq(Has(text, "throttle ready"), true, "the throttle at the request")
    H.eq(Has(text, "before: search 1.0s"), true, "the search before it")
    H.eq(Has(text, "while waiting: search x1"), true, "the search while it waited")
    H.eq(Has(text, "throttle events: sent 1"), true, "the throttle events")
    H.eq(Has(text, "retry, try 2: saved, 3 auctions"), true, "the retry's outcome")
    H.eq(Has(text, "Now:"), true, "and what it does now")

    Auctions(w, 1)
    w.o.frame = 5 -- (15 hours: seconds do not matter here)
    for _ = 1, 60 do
        w.Run(15 * 60)
        FM.StartDeepScan(false)
        Arrive(w)
        Settle(w)
    end
    H.eq(Asked(w), 62, "(60 more scans)")
    H.eq(#FM.R().scanLog, 50, "the last 50 attempts are kept")
end)

H.test("deep scan: /ffm scanlog prints the last 10, /ffm scanlog n the last n (FRV-130)", function()
    local FM, env = Load()
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
    local log = {}
    for i = 1, 12 do log[i] = { t = env.clock - (12 - i) * 900, how = "auto", out = "ok", n = i } end
    FM.R().scanLog = log
    local function Lines()
        local lines = {}
        for _, line in ipairs(env.printed) do
            if Has(line, "saved, ") then lines[#lines + 1] = line end
        end
        return lines
    end

    env.printed = {}
    slash("scanlog")
    H.eq(Printed(env, "The last 10 deep scan attempts"), true, "the header names 10")
    local lines = Lines()
    H.eq(#lines, 10, "ten lines")
    H.eq(Has(lines[1], "saved, 3 auctions"), true, "from the third of twelve: " .. tostring(lines[1]))
    H.eq(Has(lines[10], "saved, 12 auctions"), true, "to the newest")

    env.printed = {}
    slash("SCANLOG 2")
    H.eq(Printed(env, "The last 2 deep scan attempts"), true, "the header names 2")
    lines = Lines()
    H.eq(#lines, 2, "two lines")
    H.eq(Has(lines[1], "saved, 11 auctions"), true, "the two newest, oldest first")
    H.eq(Has(lines[2], "saved, 12 auctions"), true, "the newest last")
    H.eq(Printed(env, "the Auction House is closed"), true, "and what it does now")
end)

H.test("deep scan: the log has how long the list of an attempt went on loading, and when the AH closed (FRV-1266)", function()
    local FM, _, w = Load()
    Auctions(w, 40)
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    FM.StartDeepScan(true)
    Arrive(w)
    local asked = FM.deep.requestedAt
    Settle(w)
    local a = LastAttempt(FM)
    H.same({ a.out, a.quiet, a.shut }, { "ok", nil, nil }, "read; not settled yet")
    local first = tonumber(a.ups:match("^%d+"))
    H.eq(first >= 1, true, "the updates so far: " .. a.ups)
    -- 100 s of updates, one a second, then none
    local n = 0
    for _, count in ipairs(FM.Split(a.ups, "/")) do n = n + tonumber(count) end
    w.FullAgain(100, 1)
    w.Run(100)
    local last = w.env.clock - asked
    H.eq(a.quiet, nil, "it goes on")
    w.Run(8)
    H.eq(math.abs(a.quiet - last) <= 1, true, "quiet since " .. a.quiet .. " s, the last update " .. last)
    local sum, steps = 0, FM.Split(a.ups, "/")
    for _, count in ipairs(steps) do sum = sum + tonumber(count) end
    H.same({ sum - n, #steps }, { 100, math.floor(last / 30) + 1 }, "counted per 30 s: " .. a.ups)
    H.eq(tonumber(steps[2]), 30, "a whole step")
    -- the first silence counts; the AH closed
    local quiet = a.quiet
    w.FullAgain(1)
    w.Run(10)
    H.eq(a.quiet, quiet, "a later update does not move it")
    local at = w.env.clock
    w.Fire("AUCTION_HOUSE_CLOSED")
    H.eq(math.abs(a.shut - (at - asked)) <= 1, true, "closed after " .. tostring(a.shut) .. " s")
    H.eq(FM.deep.loading, nil, "counted no more")
    -- an entry of before has none of it, and /ffm scanlog prints both
    table.insert(FM.R().scanLog, 1, { t = w.env.clock - 9000, how = "manual", out = "ok", n = 5 })
    FM.RegisterSlashCommands()
    w.env.SlashCmdList.FOREVERFREEMARKET("scanlog")
    H.eq(Printed(w.env, "saved, "), true, "printed")
end)

-- FRV-1224: the list is read by the frame's time, at least 200 auctions a frame; without the client's clock 2,000
H.test("deep scan: the same snapshot whether a frame reads 200, some hundred or 2,000 auctions", function()
    -- ms: what a look at the clock costs (nil: no clock); updates: an update of the list every so many frames of the walk
    local function Scan(ms, updates)
        local FM, env, w = Load({ wholeSeconds = false })
        local at, added, most, inFrame = 0, {}, 0, {} -- inFrame: [GetTime()] = the auctions read then
        env.debugprofilestop = ms and function()
            at = at + ms
            return at
        end or nil
        FM.SnapshotAdd = function(snap, ...)
            snap.n = snap.n + 1
            local now = env.GetTime()
            inFrame[now] = (inFrame[now] or 0) + 1
            most = math.max(most, inFrame[now])
            added[#added + 1] = tostring((...)) .. ":" .. tostring(select(3, ...)) .. ":" .. tostring(select(4, ...))
        end
        local After = env.C_Timer.After
        env.C_Timer.After = function(delay, fn) After(math.max(delay, 0.25), fn) end -- (the next frame, not this one's end)
        local rows = {}
        for i = 1, 4700 do rows[i] = { 100 + i, 1 + i % 7 } end
        w.List(HERB, rows)
        FM.ahOpen = true
        H.eq(FM.StartDeepScan(true), true, "the scan starts")
        local frames = 0
        H.eq(w.Until(function()
            if FM.deep.state == "walking" then
                frames = frames + 1
                if updates and frames % updates == 0 then w.Fire("REPLICATE_ITEM_LIST_UPDATE") end
            end
            return FM.deep.state == "idle"
        end, 600), true, "the scan is over")
        H.eq(#FM.saved, 1, "saved once")
        return added, most, #w.Calls("ReplicateItems")
    end
    local want, most = Scan(nil)
    H.same({ #want, most }, { 4700, 2000 }, "2,000 a frame without the clock")
    local few, floor = Scan(1000)
    H.eq(floor, 200, "200 a frame when the time is up at once")
    H.same(few, want, "the same auctions in the same order")
    local some, share = Scan(1)
    H.eq(share > 200 and share < 2000, true, "what 8 ms hold (" .. share .. ")")
    H.same(some, want, "the same again")
    -- the list's updates while it is read over many frames (a quarter of a second each) ask for no other list
    local updated, _, asked = Scan(1000, 3)
    H.same(updated, want, "the same with updates of the list meanwhile")
    H.eq(asked, 1, "one request")
end)
