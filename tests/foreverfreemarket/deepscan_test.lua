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
-- The server's answers are faked here: what the live client sends is in-game QA.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/DeepScan.lua",
    "core/SlashCommands.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = 1795100000
    -- tickers run when the test says so (env.Tick), each until it is cancelled
    local tickers = {}
    env.C_Timer.NewTicker = function(_, fn)
        local t = { fn = fn }
        function t:Cancel() self.cancelled = true end
        tickers[#tickers + 1] = t
        return t
    end
    function env.Tick()
        local due = {}
        for _, t in ipairs(tickers) do
            if not t.cancelled then due[#due + 1] = t end
        end
        for _, t in ipairs(due) do
            if not t.cancelled then t.fn() end
        end
    end
    -- the AH: how often the full scan was asked for, the list it holds, the throttle
    local ah = { asked = 0, n = 0, list = {}, ready = true }
    ah.ReplicateItems = function() ah.asked = ah.asked + 1 end
    ah.GetNumReplicateItems = function() return ah.n end
    ah.GetReplicateItemInfo = function(index)
        local e = ah.list[index + 1]
        if not e then return nil end
        return e.name, nil, e.count, nil, nil, nil, nil, nil, nil, e.buyout, nil, nil, nil, nil, nil, nil, e.id
    end
    ah.IsThrottledMessageSystemReady = function() return ah.ready end
    ah.SendSearchQuery = function() end
    ah.RefreshCommoditySearchResults = function() end
    ah.RequestOwnedAuctionBidderInfo = function() return "" end
    ah.QueryOwnedAuctions = function() end
    ah.PostCommodity = function() end
    env.C_AuctionHouse = ah
    FM.UpdateAHButton = function() end -- the button itself is ui/AHButton.lua
    -- the snapshot is scan/Snapshot.lua's: here only what the deep scan hands it
    FM.saved = {}
    FM.NewSnapshot = function(source) return { source = source, n = 0 } end
    FM.SnapshotAdd = function(snap) snap.n = snap.n + 1 end
    FM.FeedAuctionator = function(_, done) done(0) end
    FM.FinalizeSnapshot = function(snap, done)
        FM.saved[#FM.saved + 1] = snap
        done()
    end
    return FM, env, ah
end

local function Has(text, part)
    return type(text) == "string" and text:find(part, 1, true) ~= nil
end

local function Printed(env, part)
    for _, line in ipairs(env.printed) do
        if Has(line, part) then return true end
    end
    return false
end

-- The server's list: n auctions (unreadable = the first ones have no item ID), in two updates
local function Arrive(env, ah, n, unreadable)
    ah.n = n
    for i = 1, n do
        ah.list[i] = { id = 1000 + i, count = 1, buyout = 100, name = "Item" }
        if i <= (unreadable or 0) then ah.list[i].id = nil end
    end
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
end

-- The list stays quiet: the walk starts and the snapshot is saved
local function Settle(env)
    for _ = 1, 2 do
        env.clock = env.clock + 2
        env.Tick()
    end
    env.FlushTimers()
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
    local FM, env, ah = Load()
    FM.ahOpen = false
    H.eq(Has(FM.DeepScanRefusal(), "Open the Auction House first."), true, "closed AH")
    H.eq(FM.StartDeepScan(true), false, "nothing starts")
    H.eq(ah.asked, 0, "nothing asked")
    H.eq(Has(env.printed[#env.printed], "Open the Auction House first."), true, "the chat says the same")

    FM.ahOpen = true
    H.eq(FM.DeepScanRefusal(), nil, "open AH, nothing running, never scanned: it may start")
    H.eq(FM.StartDeepScan(true), true, "a click starts it")
    H.eq(ah.asked, 1, "the AH is free: the server is asked at once")
    H.eq(Has(FM.DeepScanRefusal(), "already running: waiting for the server's list"), true, "while it waits")
    H.eq(FM.StartDeepScan(true), false, "a second click starts nothing")
    H.eq(ah.asked, 1, "still asked once")

    local requested = env.clock
    Arrive(env, ah, 3)
    H.eq(FM.R().lastReplicateT, requested, "the answer starts the 15 minutes at the request")
    Settle(env)
    H.eq(#FM.saved, 1, "the list is saved")
    H.eq(FM.saved[1].source, "fm", "as a deep scan")
    H.eq(FM.saved[1].n, 3, "every auction")
    H.eq(FM.deep.state, "idle", "done")
    H.eq(Has(FM.DeepScanRefusal(), "every 15 minutes, next one in 14:56"), true, "the server's 15 minutes: " .. tostring(FM.DeepScanRefusal()))
    env.clock = requested + 15 * 60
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
    local FM, env, ah = Load()
    FM.ahOpen = true
    ah.ready = false
    H.eq(FM.StartDeepScan(true), true, "queued")
    H.eq(ah.asked, 0, "not asked while the throttle is busy")
    H.eq(Printed(env, "Deep scan waits for the Auction House to be free:"), true, "a click says why it waits")
    H.eq(Has(FM.DeepScanRefusal(), "waits for the Auction House to be free: the AH's message throttle is busy"), true,
        "the button says why")
    H.eq(FM.DeepScanWantsAH(), true, "the sniper and the owned-auctions query hold back")

    ah.ready = true
    ah.SendSearchQuery() -- a search (Blizzard's, another AddOn's, the sniper's last one)
    env.Tick()
    H.eq(ah.asked, 0, "not while the search waits for its answer")
    H.eq(Has(FM.DeepScanRefusal(), "waiting for the answer to an item search"), true, tostring(FM.DeepScanRefusal()))
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
    env.Tick()
    H.eq(ah.asked, 0, "not in the second after a request")
    env.clock = env.clock + 1
    env.Tick()
    H.eq(ah.asked, 1, "then it goes")
    local a = LastAttempt(FM)
    H.eq(a.how, "manual", "logged as the click's")
    H.eq(a.q, 1, "queued for a second")
    H.eq(Has(a.busy, "the AH's message throttle is busy"), true, "what held it: " .. tostring(a.busy))
    H.eq(Has(a.busy, "waiting for the answer to an item search"), true, "and the search")
    H.eq(a.thr, "ready", "the throttle at the request")
    H.eq(Has(a.before, "search 1.0s"), true, "the search a second before: " .. tostring(a.before))
end)

H.test("deep scan: the owned-auctions query, a post and a post of several auctions hold it too; a lost answer not forever (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    FM.HookAHTraffic()
    ah.QueryOwnedAuctions({})
    FM.StartDeepScan(false)
    H.eq(ah.asked, 0, "not while the owned-auctions query waits")
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    local loading = true
    FM.OwnedListLoading = function() return loading end -- scan/OwnedList.lua reads the list until it is complete
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 0, "not while the list still loads")
    H.eq(Has(FM.DeepScanRefusal(), "the list of your auctions is still loading"), true, tostring(FM.DeepScanRefusal()))
    loading = false
    ah.PostCommodity()
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 0, "not while a post waits for its auction")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 77)
    env.FireEvent("AUCTION_MULTISELL_START", 3)
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 0, "not while several auctions are created")
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 3, 3)
    ah.SendSearchQuery() -- its answer never comes
    env.clock = env.clock + 4
    env.Tick()
    H.eq(ah.asked, 0, "a search without its answer holds it for a while")
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 1, "but not longer than 5 s")
end)

H.test("deep scan: Blizzard's search refresh after a purchase and a bidder's name hold it too (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    FM.HookAHTraffic()
    ah.RefreshCommoditySearchResults(2589) -- the buy dialog closes after a purchase: Blizzard refreshes the list
    FM.StartDeepScan(false)
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 0, "not while the refresh waits for its results")
    H.eq(Has(FM.DeepScanRefusal(), "waiting for the answer to an item search"), true, tostring(FM.DeepScanRefusal()))
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
    ah.RequestOwnedAuctionBidderInfo(77) -- the Auctions tab asks for a bidder's name
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 0, "not while a bidder's name is asked for")
    env.FireEvent("OWNED_AUCTION_BIDDER_INFO_RECEIVED", 77, "Someone")
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 1, "then it goes")
end)

H.test("deep scan: no answer means again 90 s later, three times, then the 15 minutes from the last request (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    H.eq(FM.StartDeepScan(false), true, "the automatic scan")
    H.eq(ah.asked, 1, "asked")
    H.eq(FM.R().lastReplicateT, 0, "a request alone starts no 15 minutes")
    env.clock = env.clock + 61
    env.Tick()
    H.eq(FM.deep.state, "idle", "no answer in 60 s")
    H.eq(Printed(env, "no answer from the Auction House in 60 s"), true, "the chat says what happened")
    H.eq(Printed(env, "(try 2 of 4)"), true, "and which try comes")
    H.eq(Has(FM.DeepScanRefusal(), "tries again in 1:30 (try 2 of 4)"), true, tostring(FM.DeepScanRefusal()))
    H.eq(LastAttempt(FM).out, "none", "logged")
    H.eq(LastAttempt(FM).next, env.clock + 90, "with its next try")
    FM.MaybeAutoDeepScan()
    H.eq(ah.asked, 1, "the rescan waits for the retry")
    for try = 2, 4 do
        env.clock = env.clock + 90
        env.FlushTimers()
        H.eq(ah.asked, try, "try " .. try)
        H.eq(LastAttempt(FM).how, "retry", "a retry")
        H.eq(LastAttempt(FM).try, try, "its number")
        env.clock = env.clock + 61
        env.Tick()
    end
    local lastRequest = env.clock - 61
    H.eq(LastAttempt(FM).out, "gave", "the last try")
    H.eq(Printed(env, "no answer from the Auction House after 4 tries"), true, "the chat says it")
    H.eq(FM.R().lastReplicateT, lastRequest, "the 15 minutes count from the last request")
    H.eq(Has(FM.DeepScanRefusal(), "next one in 13:59"), true, tostring(FM.DeepScanRefusal()))
    env.FlushTimers()
    H.eq(ah.asked, 4, "no fifth try")
end)

H.test("deep scan: a list after the request gave up waiting is its late answer: saved, no retry (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    FM.StartDeepScan(false)
    local requested = env.clock
    env.clock = env.clock + 61
    env.Tick()
    H.eq(LastAttempt(FM).out, "none", "no answer in time")
    env.clock = env.clock + 20
    Arrive(env, ah, 4)
    Settle(env)
    H.eq(#FM.saved, 1, "the late list is saved")
    H.eq(FM.saved[1].source, "fm", "as our deep scan")
    H.eq(FM.R().lastReplicateT, requested, "the 15 minutes from its request")
    H.eq(LastAttempt(FM).how, "late", "logged as a late answer")
    H.eq(LastAttempt(FM).req, requested, "to that request")
    env.clock = env.clock + 90
    env.FlushTimers()
    H.eq(ah.asked, 1, "the retry is off")
end)

H.test("deep scan: another AddOn's full scan starts the 15 minutes and is saved; ours does not ask inside them (FRV-130)", function()
    local FM, env, ah = Load()
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    env.FireEvent("AUCTION_HOUSE_SHOW") -- the hooks
    local called = env.clock
    ah.ReplicateItems() -- another AddOn
    H.eq(Has(FM.DeepScanRefusal(), "Another AddOn asked for the full list"), true, tostring(FM.DeepScanRefusal()))
    H.eq(FM.R().lastReplicateT, 0, "its request alone starts nothing yet")
    Arrive(env, ah, 5)
    H.eq(FM.R().lastReplicateT, called, "its list starts the 15 minutes at its call")
    Settle(env)
    H.eq(#FM.saved, 1, "its list is saved")
    H.eq(FM.saved[1].source, "rep", "as another AddOn's full scan")
    H.eq(LastAttempt(FM).how, "addon", "logged")
    H.eq(LastAttempt(FM).out, "ok", "saved")
    H.eq(Has(FM.DeepScanRefusal(), "Another AddOn's full scan used the server's 15 minutes"), true, tostring(FM.DeepScanRefusal()))
    FM.GetSettings().autoDeepScan = true
    FM.MaybeAutoDeepScan()
    H.eq(ah.asked, 1, "ours does not ask inside its 15 minutes")

    ah.ReplicateItems() -- once more inside them
    H.eq(LastAttempt(FM).out, "inwin", "noted, no list expected")
    H.eq(FM.deep.state, "idle", "nothing waits for it")
end)

H.test("deep scan: another AddOn's call takes the place of our queued request; without a list nothing is held (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    env.FireEvent("AUCTION_HOUSE_SHOW") -- the automatic scan queued, 4 s before it may go
    H.eq(FM.deep.state, "queued", "queued as the AH opens")
    H.eq(Has(FM.DeepScanRefusal(), "the Auction House just opened"), true, tostring(FM.DeepScanRefusal()))
    H.eq(FM.DeepScanWantsAH(), false, "the first seconds belong to the others")
    ah.ReplicateItems() -- another AddOn is quicker
    H.eq(FM.deep.state, "waiting", "ours gives way and reads theirs")
    env.clock = env.clock + 61
    env.Tick()
    H.eq(LastAttempt(FM).out, "nolist", "its request got no list")
    H.eq(FM.R().lastReplicateT, 0, "the 15 minutes did not start")
    H.eq(FM.DeepScanRefusal(), nil, "ours may go")
    H.eq(Printed(env, "Failed to deep scan"), false, "another AddOn's request is not ours to report")
end)

H.test("deep scan: the automatic scan waits 4 s after the AH opens, then goes (FRV-130)", function()
    local FM, env, ah = Load()
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 0, "not in the first seconds")
    env.clock = env.clock + 2
    env.Tick()
    H.eq(ah.asked, 1, "then it goes")
    H.eq(FM.DeepScanWantsAH(), true, "and holds the AH while it waits for the server")
end)

H.test("deep scan: a list nobody here asked for is saved when it arrives in steps, never inside the 15 minutes (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    ah.n = 4
    for i = 1, 4 do ah.list[i] = { id = 1000 + i, count = 1, buyout = 100, name = "Item" } end
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE") -- one update only: perhaps the list read already
    Settle(env)
    H.eq(#FM.saved, 0, "one update is not taken for a full scan")
    H.eq(LastAttempt(FM).out, "one", "noted")
    H.eq(FM.R().lastReplicateT, 0, "no 15 minutes from it")

    local arrived = env.clock
    Arrive(env, ah, 6)
    Settle(env)
    H.eq(#FM.saved, 1, "a list that arrives in steps is saved")
    H.eq(FM.saved[1].source, "rep", "as another AddOn's")
    H.eq(LastAttempt(FM).how, "list", "logged")
    H.eq(FM.R().lastReplicateT, arrived, "the 15 minutes from its arrival")

    local logged = #FM.R().scanLog
    Arrive(env, ah, 7) -- the list read already, its count still changing (a walk cut off while it changed)
    Settle(env)
    H.eq(#FM.saved, 1, "inside the 15 minutes an update belongs to the list read already")
    H.eq(#FM.R().scanLog, logged, "and makes no attempt")
    -- after them an update with the count it had last is still that list's (FRV-484)
    env.clock = arrived + 15 * 60
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    Settle(env)
    H.eq(#FM.saved, 1, "not read again")
    H.eq(LastAttempt(FM).how, "old", "logged as the list read already")
    H.eq(LastAttempt(FM).n, 7, "with the count it had last")
    H.eq(FM.R().lastReplicateT, arrived, "no new 15 minutes")
end)

-- FRV-484: the client keeps firing REPLICATE_ITEM_LIST_UPDATE for the list read already, also after the server's 15
-- minutes (the maintainer's scan log of 2026-12-10: a "list nobody here asked for" right as they ended, with exactly
-- the auctions of the list read 15 minutes before, blocked the next deep scan for 15 minutes and saved nothing)
H.test("deep scan: an update of the list read already, after the 15 minutes, is no new full scan (FRV-484)", function()
    local FM, env, ah = Load()
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    local requested = env.clock
    FM.StartDeepScan(true)
    Arrive(env, ah, 5)
    Settle(env)
    H.eq(#FM.saved, 1, "our deep scan is saved")
    local logged = #FM.R().scanLog
    -- its updates keep coming every few seconds, up to the end of the 15 minutes and after it
    while env.clock < requested + 15 * 60 + 30 do
        env.clock = env.clock + 5
        env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
        env.Tick()
    end
    env.FlushTimers()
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
    H.eq(a.of ~= nil and a.of <= requested + 4, true, "the list it belongs to: " .. tostring(a.of))
    local line = Plain(FM.DescribeScanAttempt(a))
    H.eq(Has(line, "an update of the list read already: the same 5 auctions as the list of"), true, line)
    H.eq(Has(line, "no new full scan: the 15 minutes did not start"), true, line)
    H.eq(Has(line, "its previous update 5 s before"), true, line)
    H.eq(Has(line, "nobody here asked"), false, line)

    -- our next request: the old list's updates that keep coming are no answer, the new list is
    local again = env.clock
    FM.StartDeepScan(true)
    H.eq(ah.asked, 2, "asked")
    env.clock = env.clock + 1
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    env.Tick()
    H.eq(FM.deep.state, "waiting", "it still waits for its list")
    H.eq(FM.R().lastReplicateT, requested, "no answer yet: the 15 minutes did not start")
    Arrive(env, ah, 7)
    H.eq(FM.R().lastReplicateT, again, "the new list starts them at the request")
    Settle(env)
    H.eq(#FM.saved, 2, "and is saved")
    H.eq(FM.saved[2].n, 7, "with every auction of it")
    a = LastAttempt(FM)
    H.eq(a.old, 2, "the updates passed over are logged")
    H.eq(Has(Plain(FM.DescribeScanAttempt(a)), "2 updates of the list before passed over"), true,
        Plain(FM.DescribeScanAttempt(a)))
end)

H.test("deep scan: after a /reload the scan log names the list the client holds (FRV-484)", function()
    local FM, env, ah = Load()
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    -- the session before the /reload read a list of 5 auctions; its 15 minutes ended a minute ago
    local read = env.clock - 16 * 60
    FM.R().scanLog = { { t = read, how = "manual", out = "ok", n = 5 } }
    FM.R().lastReplicateT, FM.R().lastReplicateBy = read, "fm"
    ah.n = 5
    for i = 1, 5 do ah.list[i] = { id = 1000 + i, count = 1, buyout = 100, name = "Item" } end
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    Settle(env)
    H.eq(#FM.saved, 0, "not read as a new list")
    H.eq(FM.R().lastReplicateT, read, "no new 15 minutes")
    H.eq(LastAttempt(FM).how, "old", "logged as the list read already")
    H.eq(LastAttempt(FM).of, read, "the list of the log's line")
    H.eq(FM.DeepScanRefusal(), nil, "a deep scan may start")

    -- a list with another count is still a new one
    Arrive(env, ah, 6)
    Settle(env)
    H.eq(#FM.saved, 1, "saved")
    H.eq(LastAttempt(FM).how, "list", "as a list nobody here asked for")
end)

H.test("deep scan: once the old list's updates stopped, a request's answer with its count is taken (FRV-484)", function()
    local FM, env, ah = Load()
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    FM.StartDeepScan(true)
    Arrive(env, ah, 5)
    Settle(env)
    -- a quiet AH: the next list has the same auctions, and the old list's updates ended long ago
    env.clock = env.clock + 15 * 60
    local again = env.clock
    FM.StartDeepScan(true)
    Arrive(env, ah, 5)
    H.eq(FM.R().lastReplicateT, again, "taken for the answer")
    Settle(env)
    H.eq(#FM.saved, 2, "and saved")
end)

H.test("deep scan: after the 15 minutes another AddOn's new list or call is still read and saved (FRV-484, FRV-130)", function()
    local FM, env, ah = Load()
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    FM.StartDeepScan(true)
    Arrive(env, ah, 5)
    Settle(env)
    env.clock = env.clock + 15 * 60
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE") -- the old list's, right after the 15 minutes
    H.eq(LastAttempt(FM).how, "old", "taken for the list read already")

    -- a list with another count that nobody here asked for: a new full scan
    env.clock = env.clock + 1
    local arrived = env.clock
    Arrive(env, ah, 6)
    Settle(env)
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
    env.clock = env.clock + 15 * 60
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    local called = env.clock
    ah.ReplicateItems()
    H.eq(FM.deep.state, "waiting", "its list is awaited")
    env.clock = env.clock + 2
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    H.eq(FM.R().lastReplicateT, arrived, "an update of the old list is not its answer")
    Arrive(env, ah, 8)
    H.eq(FM.R().lastReplicateT, called, "its list starts the 15 minutes at its call")
    Settle(env)
    H.eq(#FM.saved, 3, "and is saved")
    H.eq(LastAttempt(FM).how, "addon", "as another AddOn's call")
    H.eq(LastAttempt(FM).old, 1, "with the update passed over")
end)

H.test("deep scan: an update of the list read already is no late answer; the late list still is (FRV-484, FRV-130)", function()
    local FM, env, ah = Load()
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    FM.StartDeepScan(true)
    Arrive(env, ah, 5)
    Settle(env)
    env.clock = env.clock + 15 * 60
    local requested = env.clock
    FM.StartDeepScan(true)
    env.clock = env.clock + 61
    env.Tick()
    H.eq(LastAttempt(FM).out, "none", "no answer in time")
    env.clock = env.clock + 10
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE") -- the old list's
    env.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
    for _ = 1, 2 do
        env.clock = env.clock + 2
        env.Tick()
    end
    H.eq(FM.deep.state, "idle", "not taken for the late answer")
    H.eq(#FM.saved, 1, "nothing saved")
    H.eq(LastAttempt(FM).how, "old", "logged as the list read already")

    Arrive(env, ah, 6)
    Settle(env)
    H.eq(#FM.saved, 2, "the late list is saved")
    H.eq(FM.saved[2].source, "fm", "as our deep scan")
    H.eq(LastAttempt(FM).how, "late", "logged as the late answer")
    H.eq(LastAttempt(FM).req, requested, "to that request")
    H.eq(FM.R().lastReplicateT, requested, "the 15 minutes from it")
end)

H.test("deep scan: another AddOn's list is saved only when it could be read completely, ours always (FRV-130)", function()
    local FM, env, ah = Load()
    FM.GetSettings().autoDeepScan = false
    FM.ahOpen = true
    env.FireEvent("AUCTION_HOUSE_SHOW")
    ah.ReplicateItems()
    Arrive(env, ah, 100, 2)
    Settle(env)
    H.eq(#FM.saved, 0, "98 of 100 readable: not saved")
    H.eq(LastAttempt(FM).out, "part", "logged")
    H.eq(LastAttempt(FM).read, 98, "with what was read")

    env.clock = env.clock + 15 * 60
    FM.StartDeepScan(true)
    Arrive(env, ah, 100, 2)
    Settle(env)
    H.eq(#FM.saved, 1, "ours is saved all the same")
    H.eq(FM.saved[1].n, 98, "with the auctions it could read")
end)

H.test("deep scan: closing the AH ends a queued or waiting request and the retries (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    ah.ready = false
    FM.StartDeepScan(false)
    env.clock = env.clock + 3
    env.Tick()
    FM.ahOpen = false
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(FM.deep.state, "idle", "the queue ends")
    H.eq(LastAttempt(FM).out, "qclosed", "logged: the AH was never free")
    H.eq(Has(LastAttempt(FM).busy, "throttle is busy"), true, "with why")

    ah.ready = true
    FM.ahOpen = true
    FM.StartDeepScan(false)
    env.clock = env.clock + 61
    env.Tick()
    H.eq(FM.deep.retries, 1, "a retry waits")
    FM.ahOpen = false
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    FM.ahOpen = true
    H.eq(FM.DeepScanRefusal(), nil, "a new visit starts afresh")
    env.FlushTimers()
    H.eq(ah.asked, 1, "the old retry does not fire")

    FM.StartDeepScan(false)
    FM.ahOpen = false
    env.FireEvent("AUCTION_HOUSE_CLOSED")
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

-- A scan started by hand or by itself, with the switch on or off; saved, or cut off by closing the AH
local function OneScan(manual, switch, closed)
    local FM, env, ah = Load()
    FM.GetSettings().chatSummary = switch
    if manual then
        FM.ahOpen = true
        FM.StartDeepScan(true)
    else
        env.FireEvent("AUCTION_HOUSE_SHOW")
        env.clock = env.clock + 4
        env.Tick()
    end
    H.eq(ah.asked, 1, "the scan goes")
    Arrive(env, ah, 3)
    if closed then
        env.clock = env.clock + 20
        env.FireEvent("AUCTION_HOUSE_CLOSED")
    else
        Settle(env)
    end
    return FM, env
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
        local FM, env, ah = Load()
        FM.GetSettings().chatSummary = false
        if manual then
            FM.ahOpen = true
            FM.StartDeepScan(true)
        else
            env.FireEvent("AUCTION_HOUSE_SHOW")
            env.clock = env.clock + 4
            env.Tick()
        end
        -- no answer: the retries, until one is answered
        env.clock = env.clock + 61
        env.Tick()
        H.eq(#Lines(env, RED) > 0, true, what .. "no answer is an error line")
        local before = #Lines(env, "Deep scan started")
        env.clock = env.clock + 15 * 60 + 60
        env.FlushTimers()
        env.Tick()
        H.eq(ah.asked, 2, what .. "asked again")
        H.eq(#Lines(env, "Deep scan started"), manual and before + 1 or 0, what .. "its started line")
        Arrive(env, ah, 3)
        Settle(env)
        H.eq(FM.saved[1] and FM.saved[1].byPlayer, manual or nil, what .. "the snapshot's owner")
    end
end)

H.test("deep scan: a later automatic scan is no first one, its stop does not say that nothing was saved (FRV-416)", function()
    local FM, env, ah = OneScan(true, true)
    FM.R().last = { t = FM.Now(), fp = {} } -- scan/Snapshot.lua saves it (stubbed here)
    env.clock = env.clock + 15 * 60
    FM.ahOpen = true
    FM.MaybeAutoDeepScan()
    ah = env.C_AuctionHouse
    H.eq(ah.asked, 2, "the automatic scan")
    Arrive(env, ah, 3)
    Settle(env)
    H.same({ FM.saved[2].byPlayer, FM.saved[2].firstAuto }, {}, "neither yours nor the first")
    env.clock = env.clock + 15 * 60
    FM.MaybeAutoDeepScan()
    Arrive(env, ah, 3)
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    local line = env.printed[#env.printed]
    H.eq(Has(line, "Deep scan stopped: the Auction House was closed. The server allows the next one in 15:00."), true, line)
    H.eq(Has(line, "Nothing was saved"), false, "a snapshot is saved")
    H.eq(FM.DeepScanNextIn(), "15:00", "the time the marketplace names away from the AH")
    FM.ahOpen = true
    H.same({ Has(FM.DeepScanRefusal(), "next one in 15:00"), (select(2, FM.DeepScanRefusal())) }, { true, "window" },
        "the AH's button names the same")
end)

H.test("deep scan: /ffm scanlog prints the last attempts with their state and outcome; 50 are kept (FRV-130)", function()
    local FM, env, ah = Load()
    FM.ahOpen = true
    FM.HookAHTraffic()
    ah.SendSearchQuery()
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
    env.clock = env.clock + 1
    FM.StartDeepScan(false)
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    ah.SendSearchQuery() -- someone searches while it waits
    env.clock = env.clock + 61
    env.Tick()
    env.clock = env.clock + 90
    env.FlushTimers()
    Arrive(env, ah, 3)
    Settle(env)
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

    for _ = 1, 60 do
        env.clock = env.clock + 15 * 60
        FM.StartDeepScan(false)
        Arrive(env, ah, 1)
        Settle(env)
    end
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
