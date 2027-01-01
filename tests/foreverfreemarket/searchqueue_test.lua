-- ForeverFreeMarket scan/SearchQueue.lua: the one search queue of the sniper, the Sell tab and the Buy tab (FRV-50, FRV-97,
-- FRV-726).
-- Rules:
--   * one search at a time: the next waits for the answer (its result event), at most 3 seconds, and goes at least
--     0.65 seconds after the last one of anyone
--   * a request goes out at once while the sniper does not snipe; requests wait in a short list, never an item twice, in
--     two classes (FRV-728): asked (the rows looked at) first, the newest of them first, each replacing its asker's older
--     one; background (a Buy list's rows, Undercut scan, the flip check) first in first out, only while no asked one waits
--   * state and end are the asker's own; a request that waits says what for; two askers of one item share its search
--   * while the sniper snipes its searches come first: the request goes in the sniper's slot once the sniper has
--     nothing to search, or after waiting 2 seconds; the sniper's own tick holds back while the request's search is on
--     its way or went out less than 0.65 seconds ago
--   * nothing goes out while the AH is closed, in combat, while a deep scan wants the AH, during a purchase, or while the
--     AH's throttle is not ready
--   * a background request waits while Blizzard shows a page whose list a search would replace; an asked one goes out,
--     and one of the page's own item is answered by its fresh entry, without a search (FRV-728)
--   * an item sold per auction is searched as Blizzard's pages search one (FRV-744): sorted by Buyout and Bid, with
--     SendSearchQuery of the AH's own key of it (gear without one: of a key with its item level) or SendSellSearchQuery of
--     its item ID, the second try with the other, the form that worked last first (FRV-758); a commodity with SendSearchQuery sorted by Price; a background item search also waits while Blizzard shows an item's Buy or Sell page
--   * a background request also waits while a cancel of yours is on its way and a moment after a click on Cancelling
--     (FM.AuctionsCancelling, FRV-1007), asked ones do not
--   * a background request also waits while Blizzard shows any commodity Buy page, a sniped item's too (the sniper's own
--     pause lets that page be; review round 1 of PR 100), in the queue's tick and in the sniper's slot
--   * which search fits an item: one rule for every asker (FM.SearchKind, FRV-726), the sources in their order
--   * every request ends: a search without an answer, or one the client refuses, goes out once more, then the request
--     failed; an answer that comes late is taken all the same; R.searchLog keeps the last 100 searches of the requests
-- The whole path of a check, with the Buy tab: buycheck_test.lua. The searches go to the test Auction House
-- (tests/lib/test_ah.lua) and scan/Search.lua reads the answers, as in the game; the sniper's state is given by hand.
-- After a background search the queue leaves the AH free for as long as that one took (FRV-1041, ahclicks_test.lua): the
-- next background search waits for that too.
-- Whether the client takes these calls as the sniper's is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/AHTraffic.lua", "scan/AHClicks.lua",
    "scan/ItemList.lua", "scan/Search.lua", "scan/SearchQueue.lua" }
local NAMES = { [4234] = "Heavy Leather", [2592] = "Wool Cloth" }
for i = 1, 9 do NAMES[i] = "Good " .. i end

-- A piece of gear (level: the item level of its AH key, nil: none), an item sold per auction that is no gear
local function Gear(level) return { name = "Gear", stack = 1, vendor = 100, class = 4, gear = true, level = level } end
local function Single(level) return { name = "Single", stack = 1, vendor = 100, class = 9, level = level } end

-- The files at an open AH, the marketplace shown; others list 40 units each of the stackable goods 1 to 9, 2318, 2589, 2592
-- and 4234. items: more items of the AH, or others in place of those, nothing listed of them
local function Load(items)
    local all = AH.Goods(NAMES)
    for id, item in pairs(items or {}) do all[id] = item end
    local w = AH.With(FILES, { frame = 0.1, items = all })
    local FM, env = w.FM, w.env
    env.clock = FM.EPOCH + 60 * 36 -- minute 36: "10" in the search log
    FM.InitializeSavedData()
    FM.dataVersion = 0 -- scan/Snapshot.lua starts it in the game
    FM.FeedAuctionatorItem = function() end
    FM.TableShown = function() return true end
    FM.SnipeIsActive = function() return env.sniping == true end
    FM.SnipePageInTheWay = function() return env.page end
    for _, id in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 2318, 2589, 2592, 4234 }) do
        if not (items and items[id]) then w.List(id, { { 90, 40 } }) end
    end
    w.open, FM.ahOpen = true, true
    w.Fire("AUCTION_HOUSE_SHOW")
    local Q = FM.searchQueue

    -- The searches the client was asked for (since w.from = #w.calls), whoever asked. w.Sent(): { "search" or "sell", item ID,
    -- yours apart } each; w.Keys(): "search 19043 61", with the item level of the key
    local WORDS = { SendSearchQuery = "search", SendSellSearchQuery = "sell" }
    function w.Each(fn)
        local out = {}
        for i = (w.from or 0) + 1, #w.calls do
            local call = w.calls[i]
            if WORDS[call.name] then out[#out + 1] = fn(WORDS[call.name], call.args[1], call) end
        end
        return out
    end
    function w.Sent() return w.Each(function(word, key, call) return { word, key.itemID, call.search and call.search.separate } end) end
    function w.Keys() return w.Each(function(word, key) return word .. " " .. key.itemID .. " " .. key.itemLevel end) end
    function w.SentAt() return w.Each(function(_, _, call) return call.at end) end
    -- Until the n-th search went out, or so many seconds after it
    function w.UntilSent(n, seconds) H.eq(w.Until(function() return #w.Sent() >= n end, seconds or 5), true, "search " .. n .. " goes out") end
    function w.After(n, seconds) w.Run(w.SentAt()[n] + seconds - env.clock) end
    -- Until every answer is read, the next message may go and the AH had its rest after a background search
    function w.Quiet()
        H.eq(w.Until(function()
            return not Q.waiting and next(Q.reading) == nil and w.Ready() and (Q.restTill or 0) <= env.clock
        end, 10), true, "(the queue is done)")
    end
    -- No search is answered from now on (on), or every one again; the throttle stays free
    function w.Silent(on) w.o.silent.search = on and 1 or 0 end
    return FM, env, w
end

-- The AH showed the item at two item levels: no one key finds all of it, so only the Sell page's search is left for it
local function TwoLevels(FM, id)
    FM.LearnItemKey({ itemID = id, itemLevel = 60, itemSuffix = 0 })
    FM.LearnItemKey({ itemID = id, itemLevel = 65, itemSuffix = 0 })
end

H.test("search queue: a Sell request goes at once, one search at a time, 0.65 s apart", function()
    local FM, env, w = Load()
    w.o.frame, w.o.throttleWait = 0.05, { 0.32, 0.32 } -- (the next message may go well before the rows are read)
    w.Lacks("HasFullCommoditySearchResults") -- (they are read 0.6 s after the answer: it may not be complete)
    w.nextLate.search = 1.1
    FM.SearchRequest("2318", "c")
    H.same(w.Sent(), { { "search", 2318, false } }, "a commodity: SendSearchQuery, at once")
    H.eq(FM.SearchRequestState("2318"), "sent", "on its way")
    FM.SearchRequest("4234", "c", "buy", true)
    w.Run(1)
    H.eq(#w.Sent(), 1, "the next waits for the answer")
    w.Silent(true)
    H.eq(w.Until(function() return FM.SearchRequestState("2318") ~= "sent" end, 1), true, "(answered)")
    H.eq(FM.SearchRequestState("2318"), "reading", "answered, its rows are read next")
    w.UntilSent(2, 1)
    H.same(w.Sent()[2], { "search", 4234, false }, "the next goes")
    H.eq(FM.SearchRequestState("2318"), "reading", "and does not wait for that")
    w.Run(0.6)
    H.eq(FM.SearchRequestState("2318"), nil, "read")
    H.eq(FM.SearchRequestEnded("2318", "sell").how, "answered", "its end")
    -- an answer that never comes is given up after 3 seconds, searched once more, then given up for good
    FM.SearchRequest("2589", "c")
    w.After(2, 2.9)
    H.eq(#w.Sent(), 2, "still waiting")
    w.After(2, 3.3)
    H.same(w.Sent()[3], { "search", 4234, false }, "after 3 s once more")
    w.After(3, 2.9)
    H.eq(#w.Sent(), 3, "still waiting")
    w.Silent(false)
    w.nextLate.search = 0.1
    w.After(3, 3.3)
    H.same(w.Sent()[4], { "search", 2589, false }, "after 3 s more the next goes")
    H.same({ FM.SearchRequestEnded("4234", "buy").how, FM.SearchRequestFailed("4234", "buy") }, { "silent", true }, "the first one failed")
    -- 0.65 s after the last one of anyone
    H.eq(w.Until(function() return FM.SearchRequestState("2589") ~= "sent" and w.Ready() end, 0.6), true, "(answered, the throttle is free)")
    FM.SearchRequest("2592", "c", "buy", true)
    H.eq(#w.Sent(), 4, "too soon after the last")
    w.UntilSent(5, 1)
    local at = w.SentAt()
    H.eq(at[5] - at[4] > 0.649 and at[5] - at[4] < 0.95, true, "0.65 s later it goes: " .. at[5] - at[4])
end)

H.test("search queue: requests go first in, first out, never an item twice; an item uses SendSellSearchQuery", function()
    local FM, _, w = Load()
    TwoLevels(FM, 2488)
    w.Hold(true)
    FM.SearchRequest("2318", "c")
    FM.SearchRequest("2488", "i", "buy")
    FM.SearchRequest("2318", "c")
    H.eq(#w.Sent(), 0, "the throttle is not ready")
    H.same({ FM.SearchRequestCount("sell"), FM.SearchRequestCount("buy") }, { 1, 1 }, "the same item asked twice waits once")
    w.Hold(false)
    w.UntilSent(1, 0.3)
    H.same(w.Sent(), { { "search", 2318, false } }, "the first asked goes first")
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestState("2488") }, { "sent", "queued", "answer" }, "the second waits its turn")
    w.UntilSent(2)
    H.same(w.Sent()[2], { "sell", 2488, false }, "then the item, as Blizzard's Sell page searches it")
    H.eq(FM.SearchRequestWaiting(), false, "the list is empty")
end)

H.test("search queue: an asked request goes first and replaces its asker's older one; a full list refuses more background", function()
    local FM, _, w = Load()
    w.Hold(true)
    for _, key in ipairs({ "1", "2", "3" }) do FM.SearchRequest(key, "c", "buy") end
    FM.SearchRequest("10", "c", "sell", true)
    FM.SearchRequest("20", "c", "buy", true)
    FM.SearchRequest("21", "c", "buy", true)
    FM.SearchRequest("2", "c", "buy", true)
    local keys = {}
    for i, r in ipairs(FM.searchQueue.requests) do keys[i] = r.key end
    H.eq(table.concat(keys, " "), "2 10 1 3", "the newest asked first, the older ones of buy gone, the Sell row's kept")
    FM.SearchRequestDrop("buy")
    keys = {}
    for i, r in ipairs(FM.searchQueue.requests) do keys[i] = r.key end
    H.eq(table.concat(keys, " "), "10", "Drop takes only that asker's requests")
    for i = 1, 7 do H.eq(FM.SearchRequest(tostring(100 + i), "c", "buy"), true, "room for " .. i) end
    H.eq(FM.SearchRequest("200", "c", "buy"), false, "eight wait: a background request is refused")
    H.eq(FM.SearchRequest("300", "c", "sell", true), true, "an asked one still goes in")
    H.eq(FM.SearchRequest("101", "c", "undercut"), true, "and one that waits already, for another asker too")
    H.eq(#FM.searchQueue.requests, 8, "in place of the Sell row before it, nothing else dropped")
    H.eq(FM.searchQueue.requests[1].key, "300", "first")
    -- only the background ones (Check all stopped): the selected row's stays, so do other askers' (FRV-729)
    FM.SearchRequest("400", "c", "buy", true)
    FM.SearchRequestDrop("buy", true)
    keys = {}
    for i, r in ipairs(FM.searchQueue.requests) do keys[i] = r.key end
    H.eq(table.concat(keys, " "), "400 300 101", "what you asked for, Sell's and Undercut scan's")
end)

H.test("search queue: while the sniper snipes, the request waits for its turn in the sniper's slot", function()
    local FM, env, w = Load()
    env.sniping = true
    FM.SearchRequest("2318", "c")
    w.Run(0.5)
    H.eq(#w.Sent(), 0, "the queue's own tick leaves the AH to the sniper")
    H.eq(FM.SearchRequestState("2318"), "queued", "it waits")
    H.eq(FM.SearchRequestTurn(false), false, "the sniper has items to search: its slot")
    w.Run(1.6)
    w.nextLate.search = 0.1
    H.eq(FM.SearchRequestTurn(false), true, "after 2 s the request takes the sniper's slot")
    H.same(w.Sent(), { { "search", 2318, false } }, "sent")
    H.eq(FM.SearchBusy("sniper"), true, "the sniper holds back while it is on its way")
    w.After(1, 0.55)
    H.eq(FM.SearchRequestState("2318"), nil, "(answered and read)")
    H.eq(FM.SearchBusy("sniper"), true, "and for 0.65 s after it went out")
    w.After(1, 0.75)
    H.eq(FM.SearchBusy("sniper"), false, "then the sniper searches again")
    -- the sniper has nothing to search: the request goes in its next slot at once
    w.Quiet()
    FM.SearchRequest("4234", "c")
    H.eq(FM.SearchRequestTurn(true), true, "an idle sniper gives its slot at once")
    H.eq(#w.Sent(), 2, "sent")
end)

H.test("search queue: while the sniper snipes, the list and the sniper take turns (FRV-97)", function()
    local FM, env, w = Load()
    env.sniping = true
    FM.SearchRequest("1", "c", "buy")
    FM.SearchRequest("2", "c", "buy")
    w.Run(2.1)
    w.nextLate.search = 0.1
    H.eq(FM.SearchRequestTurn(false), true, "the first waited 2 s: it takes the sniper's slot")
    w.Quiet()
    H.same({ FM.SearchRequestState("2") }, { "queued", "sniper" }, "(nothing but the sniper holds the second)")
    H.eq(FM.SearchRequestTurn(false), false, "the second waited as long, but the last request just went: the sniper's turn")
    w.After(1, 1.9)
    H.eq(FM.SearchRequestTurn(false), false, "still")
    w.After(1, 2.1)
    H.eq(FM.SearchRequestTurn(false), true, "2 s after the last request: the list's turn again")
    H.same(w.Sent(), { { "search", 1, false }, { "search", 2, false } }, "in their order")
end)

H.test("search queue: never with the AH closed, in combat, for a deep scan, and a background one not over Blizzard's pages", function()
    local FM, env, w = Load()
    TwoLevels(FM, 2488)
    w.combat = true
    FM.SearchRequest("2318", "c")
    w.Run(1)
    H.eq(#w.Sent(), 0, "in combat")
    w.combat = false
    env.page = "sell"
    w.Run(1)
    H.eq(#w.Sent(), 0, "Blizzard's Sell page of a commodity")
    env.page = nil
    FM.DeepScanWantsAH = function() return true end
    w.Run(1)
    H.eq(#w.Sent(), 0, "a deep scan wants the AH")
    FM.DeepScanWantsAH = nil
    w.Run(1)
    H.eq(#w.Sent(), 1, "then it goes")
    -- an item search waits for Blizzard's item pages too
    w.Quiet()
    env.AuctionHouseFrame = { ItemSellFrame = { IsShown = function() return true end } }
    FM.SearchRequest("2488", "i")
    w.Run(1)
    H.eq(#w.Sent(), 1, "Blizzard's item Sell page is shown")
    env.AuctionHouseFrame = nil
    w.Run(1)
    H.same(w.Sent()[2], { "sell", 2488, false }, "then the item search")
    -- the AH closes: a waiting request is dropped, nothing goes while it is closed
    FM.SearchRequest("4234", "c")
    w.open, FM.ahOpen = false, false
    w.Fire("AUCTION_HOUSE_CLOSED")
    H.eq(FM.SearchRequest("4234", "c"), false, "no request while the AH is closed")
    w.Run(5)
    H.eq(#w.Sent(), 2, "nothing went out")
end)

H.test("search queue: a background request waits over any commodity Buy page, a sniped item's too (review round 1)", function()
    local FM, env, w = Load()
    env.page = nil -- the sniper's own check lets the Buy page of a sniped item be
    env.AuctionHouseFrame = { CommoditiesBuyFrame = { IsShown = function() return true end } }
    FM.SearchRequest("2318", "c")
    w.Run(1)
    H.eq(#w.Sent(), 0, "the queue's tick holds it")
    env.sniping = true
    w.Run(3)
    H.eq(FM.SearchRequestTurn(true), false, "the sniper's slot too")
    env.AuctionHouseFrame = nil
    H.eq(FM.SearchRequestTurn(true), true, "the page closed: it goes")
end)

---------------------------------------------------------------- FRV-728

-- A page of Blizzard's AH window that is shown: its frame's name, how it tells its item
local function Page(env, name, fields)
    fields.IsShown = function() return true end
    env.AuctionHouseFrame = { [name] = fields }
end

H.test("search queue: background work goes only while no row looked at waits (FRV-728)", function()
    local FM, _, w = Load()
    w.Hold(true)
    FM.SearchRequest("1", "c", "undercut")
    FM.SearchRequest("2", "c", "flips")
    w.unnamed = true
    FM.SearchRequest("3", nil, "sell", true) -- its data is not loaded yet
    w.Hold(false)
    w.Run(1)
    H.eq(#w.Sent(), 0, "the asked one waits for its data: the background waits too")
    w.unnamed = nil
    for i, id in ipairs({ 3, 1, 2 }) do
        w.UntilSent(i)
        H.eq(w.Sent()[i][2], id, "in its turn")
    end
    -- two items looked at: the newest first, each asker keeps its own
    w.Quiet()
    w.Hold(true)
    FM.SearchRequest("4", "c", "sell", true)
    FM.SearchRequest("5", "c", "buy", true)
    w.Hold(false)
    w.UntilSent(4)
    H.eq(w.Sent()[4][2], 5, "the newest")
end)

H.test("search queue: state and end are the asker's own; two askers of one item share its search (FRV-728)", function()
    local FM, _, w = Load()
    w.Silent(true)
    FM.SearchRequest("1", "c", "undercut")
    H.same({ (FM.SearchRequestState("1", "undercut")), FM.SearchRequestState("1", "buy"), FM.SearchRequestText("1", "sell") },
        { "sent", nil, nil }, "Undercut scan's search is no bar's")
    H.eq(FM.SearchOnlyFor("1", "undercut"), true, "its alone")
    -- the row of that item is clicked on Buy
    FM.SearchRequest("1", "c", "buy", true)
    H.same({ #w.Sent(), (FM.SearchRequestState("1", "buy")), FM.SearchRequestText("1", "buy") },
        { 1, "sent", "Checking the price at the AH..." }, "the search on its way is Buy's too")
    H.eq(FM.SearchOnlyFor("1", "undercut"), false, "not alone")
    w.UntilSent(2)
    w.After(2, 3.3)
    H.same({ FM.SearchRequestFailed("1", "buy"), FM.SearchRequestFailed("1", "undercut"), FM.SearchRequestFailed("1", "sell") },
        { true, true, false }, "failed for both, not for Sell")
    -- one that waits for two: one asker leaves, the other's stays, in its class
    w.Hold(true)
    FM.SearchRequest("2", "c", "undercut")
    FM.SearchRequest("2", "c", "buy", true)
    FM.SearchRequest("3", "c", "buy", true)
    local requests = FM.searchQueue.requests
    H.same({ #requests, requests[1].key, requests[2].key, requests[2].asked, requests[2].who }, { 2, "3", "2", false, "undercut" },
        "Buy looks at another row: the scan still wants the first, in the background")
    FM.SearchRequestDrop("undercut")
    H.same({ #requests, requests[1].key }, { 1, "3" }, "and goes with the scan")
end)

H.test("search queue: a second search has the class of those who still want it (FRV-728)", function()
    -- the row was clicked and left while its search was on its way
    local FM, _, w = Load()
    w.nextSilent.search = true
    FM.SearchRequest("1", "c", "buy", true)
    FM.SearchRequest("2", "c", "buy", true)
    w.UntilSent(2)
    H.eq(w.Sent()[2][2], 2, "the row looked at now goes before the second search of the old one")
    w.UntilSent(3)
    H.eq(w.Sent()[3][2], 1, "which follows")
    -- Sell's row that Undercut scan waits for too: Sell leaves, the scan's second search waits for the rows looked at
    FM, _, w = Load()
    w.nextSilent.search = true
    FM.SearchRequest("1", "c", "sell", true)
    FM.SearchRequest("1", "c", "undercut")
    FM.SearchRequestDrop("sell")
    w.Hold(true)
    w.Run(3.3)
    local r = FM.searchQueue.requests[1]
    H.same({ r.key, r.asked, r.who, r.tries }, { "1", false, "undercut", 1 }, "background, the scan's")
end)

H.test("search queue: background work steps aside for a cancel, the sniper's slot too, and goes on after it (FRV-1007)", function()
    local FM, env, w = Load()
    FM.AuctionsCancelling = function() return env.cancelling == true end
    env.cancelling = true
    FM.SearchRequest("1", "c", "undercut")
    w.Run(6)
    H.eq(#w.Sent(), 0, "Undercut scan's search waits")
    H.same({ FM.SearchRequestState("1", "undercut") }, { "queued", "cancel" }, "and says what for")
    H.eq(FM.SearchRequestText("1", "undercut"), "A cancel is on its way: the check follows it.", "in words")
    FM.SearchRequest("2", "c", "sell", true)
    H.eq(w.Sent()[1][2], 2, "a row you look at goes")
    w.Quiet()
    w.Run(5)
    H.eq(#w.Sent(), 1, "the background still waits")
    env.cancelling = false
    w.Run(0.3)
    H.eq(w.Sent()[2][2], 1, "the cancel answered: it goes on, nothing lost")
end)

H.test("search queue: a request that waits says what for, in words for the bars (FRV-728)", function()
    local FM, env, w = Load()
    w.Hold(true)
    FM.SearchRequest("1", "c", "buy", true)
    local function Why(text, what)
        H.same({ FM.SearchRequestState("1", "buy") }, { "queued", what }, what)
        H.eq(FM.SearchRequestText("1", "buy"), text, what)
    end
    Why("The AH is busy: a moment.", "throttle")
    env.sniping = true
    Why("The sniper has the AH: the check goes out in its turn.", "sniper")
    w.combat = true
    Why("In combat: the check waits.", "combat")
    w.combat = false
    FM.DeepScanWantsAH = function() return true end
    Why("A deep scan is reading the AH: the check follows it.", "scan")
    FM.DeepScanWantsAH = nil
    for _, name in ipairs({ "PurchaseWaits", "SnipeBuying", "BlizzardBuying" }) do
        FM[name] = function() return true end
        Why("A purchase is on its way: the check follows it.", "purchase")
        env.page = "sell"
        w.Hold(false)
        w.Run(1)
        H.eq(#w.Sent(), 0, name .. ": also not over a page of Blizzard's")
        w.Hold(true)
        env.page, FM[name] = nil, nil
    end
    env.sniping = false
    w.Hold(false)
    FM.SearchRequest("2", "c", "sell", true)
    H.eq(w.Sent()[1][2], 2, "(the newest first)")
    Why("Checking the price at the AH...", "answer")
end)

H.test("search queue: a row looked at is searched over Blizzard's pages, background work waits for them (FRV-728)", function()
    for _, case in ipairs({ { "CommoditiesSellFrame", "sell" }, { "CommoditiesBuyFrame", "buy" }, { "ItemBuyFrame", nil }, { "ItemSellFrame", nil } }) do
        local FM, env, w = Load({ [1] = Single(), [2] = Single() })
        TwoLevels(FM, 2)
        env.page = case[2]
        Page(env, case[1], {})
        FM.SearchRequest("1", "i", "undercut")
        w.Run(1)
        H.same({ #w.Sent(), (select(2, FM.SearchRequestState("1", "undercut"))) }, { 0, "page" }, case[1] .. ": the background waits")
        FM.SearchRequest("2", "i", "sell", true)
        H.same(w.Sent(), { { "sell", 2, false } }, case[1] .. ": the row looked at goes")
    end
    -- sniping: the sniper rests while a page is in its way, so the row goes from the queue's own tick
    local FM, env, w = Load()
    env.sniping, env.page = true, "sell"
    FM.SearchRequest("2", "c", "buy", true)
    H.eq(#w.Sent(), 1, "at once")
    w.Quiet()
    -- the Buy page of a sniped item: the sniper searches on, the row takes its slot
    env.page = nil
    Page(env, "CommoditiesBuyFrame", {})
    FM.SearchRequest("3", "c", "buy", true)
    w.Run(2.1)
    H.eq(#w.Sent(), 1, "the sniper has the AH")
    H.eq(FM.SearchRequestTurn(false), true, "its slot after 2 s")
end)

H.test("search queue: the page's own item: a fresh answer counts as the check, an older one is searched (FRV-728)", function()
    local bag = { bag = 0, slot = 1 } -- a unit of item 1
    for _, case in ipairs({ { "CommoditiesBuyFrame", { GetItemID = function() return 1 end } }, { "ItemBuyFrame", { itemKey = { itemID = 1 } } },
        { "CommoditiesBuyFrame", { GetItemID = function() return nil end, ItemList = { itemID = 1 } } },
        { "CommoditiesSellFrame", { GetItem = function() return bag end } }, { "ItemSellFrame", { GetItem = function() return bag end } } }) do
        local FM, env, w = Load()
        w.Give(1, 1)
        Page(env, case[1], case[2])
        w.Search(1)
        w.Search(2)
        w.After(1, 59)
        w.from = #w.calls
        FM.SearchRequest("1", "c", "sell", true)
        H.same({ #w.Sent(), FM.SearchRequestState("1", "sell"), FM.SearchRequestEnded("1", "sell").how }, { 0, nil, "answered" }, case[1] .. ": nothing sent, answered")
        w.nextLate.search = 0.1
        FM.SearchRequest("2", "c", "sell", true)
        H.eq(#w.Sent(), 1, "another item is searched")
        w.Quiet()
        H.eq(FM.FreshAnswer("1") ~= nil, true, "(still fresh)")
        FM.SearchRequest("1", "c", "sell", true, nil, true)
        w.Run(1)
        H.eq(#w.Sent(), 2, "asked anew: what that answer listed could not be bought")
        w.After(2, 60.1)
        FM.SearchRequest("1", "c", "sell", true)
        w.Run(1)
        H.eq(#w.Sent(), 3, "over a minute old")
        w.Quiet()
        FM.R().last = { t = FM.Now() }
        FM.SearchRequest("1", "c", "sell", true)
        w.Run(1)
        H.eq(#w.Sent(), 4, "a snapshot came after it")
    end
    -- Undercut scan waits for the same item: it wants an answer of its own
    local FM, env, w = Load()
    w.Search(1)
    w.Run(0.7) -- (its rows are read)
    w.nextLate.search = 1
    FM.SearchRequest("9", "c", "sell", true)
    Page(env, "CommoditiesBuyFrame", { GetItemID = function() return 1 end })
    FM.SearchRequest("1", "c", "undercut")
    H.eq(FM.SearchRequestState("1", "undercut"), "queued", "(a fresh answer is there)")
    FM.SearchRequest("1", "c", "buy", true)
    H.same({ FM.SearchRequestEnded("1", "buy").how, FM.SearchRequestState("1", "buy"), (FM.SearchRequestState("1", "undercut")) },
        { "answered", nil, "queued" }, "answered for the row, the scan's waits on")
end)

---------------------------------------------------------------- FRV-726

H.test("FM.SearchKind: the bag item at the open AH, the stack size, gear, the saved search, the AH's item key, else unknown", function()
    local FM, _, w = Load()
    local stacks, gear = nil, false
    FM.ItemStacks = function() return stacks end
    FM.IsGear = function() return gear end
    -- a stackable good and an item sold per auction, one of each in the bags; a second good the AH never told of
    for _, id in ipairs({ 2318, 4499, 2589 }) do w.Give(id, 1) end
    local LEATHER, SACK, LINEN = { bag = 0, slot = 1 }, { bag = 0, slot = 2 }, { bag = 0, slot = 3 }
    local function Kind(...)
        local kind, told, waits = FM.SearchKind(...)
        return tostring(kind) .. " " .. tostring(told) .. (waits and " waits" or "")
    end
    w.unnamed = true
    H.eq(Kind("2318"), "nil nil", "nothing tells")
    -- the sources from the last to the first, each one over the ones after it
    w.unnamed = nil
    H.eq(Kind("2318"), "c key", "the AH's info of the item key")
    H.eq(Kind("4499"), "i key", "and for an item sold per auction")
    local items = FM.R().items
    items["4499"] = { s = "sabc,i,1,3,a:1,,,,,;sabd,c,1,3,a:1,,,,," }
    H.eq(Kind("4499"), "c saved", "the newest saved search record")
    items["2318"] = { s = "sabd,c,1,3,a:1,,,,,;sabe,i,1,3,a:1,,,,," }
    H.eq(Kind("2318"), "i saved", "the newest one, not the first")
    items["2318"].s = "sabd,c,1,3,a:1,,,,,"
    gear = true
    H.eq(Kind("2318"), "i gear", "weapons and armor")
    gear = false
    H.eq(Kind("2318", nil, true), "i gear", "a row of one \"of the ...\"")
    items["2318"].v = 1
    H.eq(Kind("2318"), "i gear", "an item with variants")
    stacks = true
    H.eq(Kind("2318"), "c stack", "the stack size")
    stacks = false
    H.eq(Kind("2318", LEATHER), "c ah", "the AH's word for the bag item")
    stacks = true
    H.eq(Kind("4499", SACK), "i ah", "and for one sold per auction")
    w.notLoaded[4499], w.notLoaded[2589] = true, true
    H.eq(Kind("4499", SACK), "i ah", "its data not loaded: what the AH told of it before (FRV-933)")
    H.eq(Kind("2589", LINEN), "c stack waits", "an item it never told: the next source, and the AH has not told")
    w.notLoaded[4499] = nil
    FM.ahOpen = false
    H.eq(Kind("4499", SACK), "c stack", "the AH closed: not asked")
end)

H.test("search queue: a client that refuses the call: once more, then failed; a new check starts over", function()
    local FM, _, w = Load()
    w.raises.SendSearchQuery = true
    FM.SearchRequest("2318", "c", "buy", true)
    H.same({ #w.Sent(), FM.SearchRequestState("2318") }, { 1, "queued", "answer" }, "refused: it waits to go once more")
    w.Run(1)
    H.same({ #w.Sent(), (FM.SearchRequestState("2318")), FM.SearchRequestEnded("2318", "buy").how }, { 2, nil, "refused" }, "the second one too")
    H.eq(FM.SearchRequestFailed("2318", "buy"), true, "failed")
    w.Run(5)
    H.eq(#w.Sent(), 2, "no third one by itself")
    FM.SearchRequest("2318", "c", "buy", true)
    H.eq(FM.SearchRequestFailed("2318", "buy"), false, "asked anew: the old end counts no more")
end)

H.test("search queue: an answer that comes late is taken, before and after the request ended", function()
    local FM, _, w = Load()
    w.nextLate.search = 4 -- the throttle stays busy until then
    FM.SearchRequest("2318", "c", "buy", true)
    w.Run(3.3)
    H.eq(FM.SearchRequestState("2318"), "queued", "3 s without an answer: once more, when the throttle lets it")
    w.Run(1.4)
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestEnded("2318", "buy").how, #w.Sent() }, { nil, "answered", 1 },
        "the late answer ends it, no second search")
    w.Quiet()
    -- somebody else's search, answered after 9 s; its throttle is free again after 1 s, and the client does nothing with ours
    w.o.silentFree, w.nextLate.search = 1, 9
    w.env.C_AuctionHouse.SendSearchQuery(w.env.C_AuctionHouse.MakeItemKey(2318), {}, false)
    w.Run(1.2)
    w.Silent(true)
    FM.SearchRequest("2318", "c", "buy", true)
    w.UntilSent(4)
    w.After(4, 3.3)
    H.eq(FM.SearchRequestFailed("2318", "buy"), true, "two searches without an answer")
    local was = FM.live["2318"]
    w.After(2, 9.8)
    H.eq(FM.live["2318"] ~= was, true, "(the old search's answer is read)")
    H.eq(FM.SearchRequestFailed("2318", "buy"), true, "read since, but asked for before the request")
    w.Silent(false)
    w.Search(2318)
    w.Run(0.7)
    H.eq(FM.SearchRequestFailed("2318", "buy"), false, "any answer asked for since: not failed any more")
end)

H.test("search queue: an asker that dropped its requests gets no second search and no end", function()
    local FM, _, w = Load()
    w.Silent(true)
    FM.SearchRequest("2318", "c", "buy", true)
    FM.SearchRequest("4234", "c", "buy")
    FM.SearchRequestDrop("buy")
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestState("4234") }, { "sent", nil }, "the one on its way stays")
    H.eq(FM.SearchRequestState("2318", "buy"), nil, "not its asker's any more")
    w.Run(6.6)
    H.same({ #w.Sent(), FM.SearchRequestState("2318"), FM.SearchRequestEnded("2318", "buy") }, { 1, nil, nil }, "nothing more")
end)

H.test("search queue: a second search goes after the rows looked at meanwhile, before the rest of the list", function()
    local FM, _, w = Load()
    w.Silent(true)
    FM.SearchRequest("2318", "c", "undercut")
    FM.SearchRequest("2589", "c", "undercut")
    FM.SearchRequest("4234", "c", "sell", true)
    w.UntilSent(5, 14)
    local order = {}
    for i, sent in ipairs(w.Sent()) do order[i] = sent[2] end
    H.same(order, { 2318, 4234, 4234, 2318, 2589 }, "the Sell tab's row first, its second search too")
end)

H.test("search queue: R.searchLog keeps a line per search of the requests, the last 100, none of the sniper's", function()
    local more = { [2488] = Gear() }
    for i = 1, 120 do more[5000 + i] = AH.Goods({ [1] = "Good " .. 5000 + i })[1] end
    local FM, _, w = Load(more)
    TwoLevels(FM, 2488)
    FM.ItemStacks = function(key) return key ~= "2488" end
    local function Listed(n)
        local rows = {}
        for i = 1, n do rows[i] = { 100 + i, 1 } end
        return rows
    end
    -- twelve prices; more swords than the first batch of an answer holds; no linen
    w.List(2318, Listed(12))
    w.List(2488, Listed(60))
    w.List(2589, {})
    w.o.batch.item, w.o.sellSearchOfGear = 50, true
    w.nextLate.search = 0.25
    FM.SearchRequest("2318", "c", "sell", true, "ah")
    w.Quiet()
    w.nextLate.search = 0.5
    FM.SearchRequest("2488", "i", "undercut", nil, "gear")
    w.Quiet()
    w.nextLate.search = 0.4
    FM.SearchRequest("2589", nil, "buy") -- its data comes in time: the queue asks the rule itself
    w.Quiet()
    w.nextSilent.search = true
    FM.SearchRequest("4234", "c", "buy", nil, "saved")
    w.UntilSent(5)
    -- an answer comes in the frame after its time; the last field: what went on at the AH since (scan/AHTraffic.lua)
    local log, lines, late = FM.R().searchLog, {}, { 250, 500, 400 }
    for i, line in ipairs(log) do
        local f = FM.Split(line, ",")
        local ms = tonumber(f[9])
        if late[i] then H.eq(ms >= late[i] and ms <= late[i] + 101, true, "line " .. i .. ": answered after " .. f[9] .. " ms") end
        H.eq(f[10]:match("^search:1 (s?)"), "s", "line " .. i .. ": its search was sent")
        H.same({ f[11], f[12] }, late[i] and { "1", i == 2 and "0" or "1" } or { "", "" }, "line " .. i .. ": one results event, whole but for the swords")
        lines[i] = table.concat(f, ",", 1, 8)
    end
    H.same(lines, { "10,2318,sell,c,ah,plain,rows,12", "10,2488,undercut,i,gear,item,rows,50+",
        "10,2589,buy,c,stack,plain,empty,0", "10,4234,buy,c,saved,plain,no answer," }, "minute, item, asker, kind, what told it, call, end, rows")
    H.eq(FM.Split(log[4], ",")[9], "", "no answer, no time")
    w.Quiet()
    H.eq(#log, 5, "(its second search is answered)")
    H.eq(FM.SearchSend("2318", "sniper") ~= nil, true, "the sniper's own search")
    w.Quiet()
    H.eq(#log, 5, "is not in it")
    for i = 1, 120 do
        FM.SearchRequest(tostring(5000 + i), "c", "buy")
        w.Until(function() return not FM.SearchRequestState(tostring(5000 + i)) end, 5)
    end
    H.same({ #log, log[1]:match("^%w+,(%d+)"), log[100]:match("^%w+,(%d+)") }, { 100, "5021", "5120" }, "the last 100")
end)

H.test("search queue: an item search goes out as Blizzard's pages send theirs: sorts, call and key per kind of item (FRV-744)", function()
    local FM, _, w = Load({ [8846] = Single() })
    w.Silent(true)
    local function Calls()
        return w.Each(function(word, key, call)
            local orders = {}
            for i, sort in ipairs(call.search.sorts) do orders[i] = sort.sortOrder end
            return { word, key.itemID, key.itemLevel, table.concat(orders, " "), call.search.separate }
        end)
    end
    TwoLevels(FM, 2488)
    FM.SearchRequest("2488", "i", "sell", true) -- gear
    w.UntilSent(2)
    H.same(Calls(), { { "sell", 2488, 0, "4 3", false }, { "sell", 2488, 0, "4 3", false } }, "gear: the Sell page's search, twice")
    w.After(2, 3.3)
    w.from = #w.calls
    FM.LearnItemKey({ itemID = 8846, itemLevel = 25, itemSuffix = 0 })
    FM.LearnItemKey({ itemID = 8846, itemLevel = 30, itemSuffix = 7 }) -- a variant's key is not the item's
    FM.SearchRequest("8846", "i", "undercut") -- a recipe or the like
    w.UntilSent(2)
    H.same(Calls(), { { "search", 8846, 25, "4 3", true }, { "sell", 8846, 0, "4 3", false } }, "no gear: its own key, then the sell search")
    w.After(2, 3.3)
    w.from = #w.calls
    FM.SearchRequest("2318", "c", "sell", true)
    H.same(Calls(), { { "search", 2318, 0, "0", false } }, "a commodity as before")
    local log = FM.R().searchLog
    H.same({ FM.Split(log[1], ",")[6], FM.Split(log[3], ",")[6], FM.Split(log[4], ",")[6] }, { "item", "key", "item" }, "the log names the form")
end)

H.test("search queue: gear is asked for by the key the AH showed, then by its bare item ID (FRV-758)", function()
    local FM, _, w = Load({ [19043] = Gear(61), [19044] = Gear(60), [9779] = Gear(24) })
    w.Silent(true)
    FM.LearnItemKey({ itemID = 19043, itemLevel = 61, itemSuffix = 0 })
    FM.LearnItemKey({ itemID = 19043, itemLevel = 0, itemSuffix = 0 }) -- tells less than the one known
    FM.SearchRequest("19043", "i", "undercut")
    w.UntilSent(2)
    H.same(w.Keys(), { "search 19043 61", "sell 19043 0" }, "its own key first")
    w.After(2, 3.3)
    H.eq(FM.SearchRequestEnded("19043", "undercut").how, "silent", "two searches, then it ends")
    -- one the AH showed at two item levels has no one key
    TwoLevels(FM, 19044)
    FM.MarkVariants("9779")
    FM.LearnItemKey({ itemID = 9779, itemLevel = 24, itemSuffix = 0 })
    FM.SearchRequest("19044", "i", "undercut")
    w.UntilSent(4)
    w.After(4, 3.3)
    FM.SearchRequest("9779", "i", "undercut") -- "of the ..." variants: neither
    local calls = w.Keys()
    H.same({ calls[3], calls[4], calls[5] }, { "sell 19044 0", "sell 19044 0", "sell 9779 0" }, "the search that lists all of them")
end)

H.test("search queue: without a key from the AH gear is asked for at its own item level; the form that works goes first (FRV-758)", function()
    -- the AH has item 1 under another key than its item level; the sell search is answered for gear here
    local FM, env, w = Load({ [1] = Gear(), [2] = Gear(22), [3] = Gear(23), [4] = Gear() })
    w.o.sellSearchOfGear = true
    env.C_Item.GetDetailedItemLevelInfo = function(id) return id ~= 4 and 20 + id or nil end
    for id, n in pairs({ 5, 3, 3 }) do w.List(id, { { 900, n } }) end
    FM.SearchRequest("1", "i", "undercut") -- an empty answer to a guessed key proves nothing
    w.UntilSent(2)
    H.same(w.Keys(), { "search 1 21", "sell 1 0" }, "its item level, then the bare item ID")
    H.eq(FM.Split(FM.R().searchLog[1], ",")[7], "empty", "(the first was answered)")
    w.Quiet()
    w.nextSilent.search = true
    FM.SearchRequest("2", "i", "undercut")
    w.UntilSent(4)
    local calls = w.Keys()
    H.same({ calls[3], calls[4] }, { "sell 2 0", "search 2 22" }, "the bare item ID brought listings: it goes first now")
    w.Quiet()
    FM.SearchRequest("3", "i", "undercut")
    H.eq(w.Keys()[5], "search 3 23", "and the other way round")
    w.Quiet()
    FM.SearchRequest("4", "i", "undercut") -- the client tells no item level: it is asked for the item's data
    w.Run(1.8)
    H.eq(#w.Keys(), 5, "which the search waits for")
    w.Run(0.5)
    H.eq(w.Keys()[6], "sell 4 0", "2 s at most")
end)

-- The client's item levels ({ [item ID] = level }, none told at first) and the items it was asked to load
local function ItemData(env)
    local levels, loaded = {}, {}
    env.C_Item.GetDetailedItemLevelInfo = function(id) return levels[id] end
    env.C_Item.RequestLoadItemDataByID = function(id) loaded[#loaded + 1] = id end
    return levels, loaded
end

H.test("search queue: gear the client has not loaded waits for its data, the second try looks again (FRV-758, review round 1)", function()
    local FM, env, w = Load({ [7] = Gear(40), [8] = Gear(41) })
    local levels, loaded = ItemData(env)
    w.List(7, { { 900, 2 } })
    FM.SearchRequest("7", "i", "undercut")
    FM.SearchRequest("2318", "c", "buy")
    H.same({ #loaded, loaded[1], w.Keys()[1] }, { 1, 7, "search 2318 0" }, "its data is asked for once, the others go on")
    H.eq(FM.SearchRequestState("7", "undercut"), "loading", "the bar says so")
    levels[7] = 40
    w.UntilSent(2, 1.9)
    H.eq(w.Keys()[2], "search 7 40", "loaded: by its item level")
    w.Quiet()
    FM.SearchRequest("8", "i", "undercut") -- (the AH does not answer the sell search of gear)
    w.UntilSent(3, 2.3)
    levels[8] = 41
    w.UntilSent(4)
    local calls = w.Keys()
    H.same({ calls[3], calls[4] }, { "sell 8 0", "search 8 41" }, "loaded too late for the first search: the second one uses it")
end)

H.test("search queue: gear that waits behind another search has its data asked for at once (FRV-758, review round 2)", function()
    local FM, env, w = Load({ [9] = Gear(), [10] = Gear(44) })
    local levels, loaded = ItemData(env)
    w.o.sellSearchOfGear = true
    w.List(9, { { 900, 1 } })
    w.Silent(true)
    FM.SearchRequest("2318", "c", "buy") -- no answer: 3 s and 3 s
    FM.SearchRequest("9", "i", "undercut")
    H.same(loaded, { 9 }, "asked for while the other search is on its way")
    w.UntilSent(2)
    w.Silent(false)
    w.After(2, 3.3)
    H.same({ #w.Keys(), w.Keys()[3], #loaded }, { 3, "sell 9 0", 1 }, "its 2 s passed in the list: it goes at once, the data did not come")
    w.Quiet()
    H.eq(FM.SearchRequestEnded("9", "undercut").how, "answered", "(answered)")
    FM.searchQueue.worked = nil
    w.Silent(true)
    FM.SearchRequest("2318", "c", "buy")
    FM.SearchRequest("10", "i", "undercut")
    levels[10] = 44 -- loaded meanwhile
    w.UntilSent(6, 7)
    H.same({ loaded[2], w.Keys()[6] }, { 10, "search 10 44" }, "by its item level at its turn")
end)

H.test("search queue: no gear is asked for by its bare key, then at its item level (FRV-758)", function()
    local FM, _, w = Load({ [4347] = Single(35) })
    w.Silent(true)
    FM.SearchRequest("4347", "i", "buy")
    w.UntilSent(2)
    H.same(w.Keys(), { "search 4347 0", "search 4347 35" })
end)

H.test("search queue: an answer to somebody else's search counts, but not for a form of ours (FRV-758, review round 1)", function()
    local FM, env, w = Load({ [19043] = Gear(61), [19044] = Gear(60) })
    ItemData(env)
    w.List(19043, { { 900, 4 } })
    w.List(19044, { { 900, 4 } })
    FM.SearchRequest("19043", "i", "undercut") -- no item level known: the sell search, which the AH does not answer
    w.UntilSent(1, 2.3)
    H.eq(w.Search(19043, 2), true, "(Blizzard's Buy page searches it by its key)")
    w.Quiet()
    local log = FM.R().searchLog
    H.same({ FM.Split(log[1], ",")[6], FM.Split(log[1], ",")[7] }, { "other", "rows" }, "Blizzard's Buy page searched it by its key")
    H.eq(FM.searchQueue.worked, nil, "no form of ours worked")
    H.eq(FM.SearchRequestEnded("19043", "undercut").how, "answered", "the listings count")
    w.from = #w.calls
    FM.SearchRequest("19044", "i", "undercut")
    w.UntilSent(2, 6)
    w.After(2, 3.3)
    H.same(w.Keys(), { "sell 19044 0", "sell 19044 0" })
    w.Search(19044)
    H.eq(#log, 3, "not a late answer of ours")
end)

H.test("search queue: a late answer is credited to the search it answers, one after the end is logged (FRV-758)", function()
    local FM, _, w = Load({ [19043] = Gear(61) })
    w.List(19043, { { 900, 4 } })
    FM.LearnItemKey({ itemID = 19043, itemLevel = 61, itemSuffix = 0 })
    w.nextLate.search = 6 -- (the throttle is free again after 5 s)
    FM.SearchRequest("19043", "i", "sell", true)
    w.UntilSent(2, 5.5) -- the second search is on its way
    H.eq(FM.SearchRequestState("19043"), "sent", "(before the answer)")
    w.After(1, 7)
    local log = FM.R().searchLog
    H.eq(log[1], "10,19043,sell,i,,key,no answer,,,search:1 s0,,,,1,0", "what else went on at the AH")
    H.eq(w.Keys()[2], "sell 19043 0", "(another form)")
    H.same({ FM.Split(log[2], ",")[6], FM.Split(log[2], ",")[7] }, { "key", "rows" }, "the answer is the first search's")
    w.Quiet()
    w.from = #w.calls
    w.nextLate.search = 20
    FM.SearchRequest("19043", "i", "sell", true)
    w.After(1, 8.8)
    H.same({ #log, FM.SearchRequestEnded("19043", "sell").how }, { 4, "silent" }, "ended")
    w.After(1, 20.2)
    H.same({ FM.Split(log[5], ",")[6], FM.Split(log[5], ",")[7] }, { "key", "late" }, "20 s after it went out")
    H.eq(w.Search(19043), true, "(another answer under that key)")
    H.eq(#log, 5, "once")
end)

H.test("search queue: an empty answer under a guessed key is no word that nothing is listed, whatever went out before (FRV-758)", function()
    local FM, env, w = Load({ [19043] = Gear(), [19044] = Gear(60) })
    local ah = env.C_AuctionHouse
    ah.SendSellSearchQuery(ah.MakeItemKey(19043), {}, false) -- (the AH does not answer it)
    w.Run(3)
    ah.SendSearchQuery(ah.MakeItemKey(19043, 61), {}, true)
    w.Run(2)
    H.eq(w.fired.ITEM_SEARCH_RESULTS_UPDATED, 1, "(answered)")
    H.eq(FM.live["19043"], nil, "the sell search went out 3 s ago, but this answer is another's")
    w.o.sellSearchOfGear = true
    ah.SendSellSearchQuery(ah.MakeItemKey(19043), {}, false)
    w.Run(2)
    H.eq(FM.live["19043"] and #FM.live["19043"].ladder, 0, "its own answer tells")
    -- a key the AH showed finds the item
    FM.LearnItemKey(ah.MakeItemKey(19044, 60))
    FM.SearchRequest("19044", "i", "undercut")
    w.Quiet()
    H.same(w.Keys()[4], "search 19044 60", "(by that key)")
    H.eq(FM.live["19044"] and #FM.live["19044"].ladder, 0, "none listed")
end)

---------------------------------------------------------------- FRV-1202

H.test("a background search the client did nothing with does not hold the next ones back", function()
    local w = AH.New({ strict = true, items = AH.Goods({ [1] = "Good 1", [2] = "Good 2", [3] = "Good 3" }) })
    local FM = w.FM
    w.Open()
    w.Run(5)
    w.o.mute.search = 1
    FM.SearchRequest("1", "c", "undercut")
    w.Run(7) -- both searches without an answer
    w.o.mute.search = 0
    w.Run(300)
    FM.SearchRequest("2", "c", "sell", true) -- a row looked at: its READY starts no rest
    w.Run(2)
    FM.SearchRequest("3", "c", "undercut")
    local from = w.env.clock
    w.Until(function() return FM.SearchRequestEnded("3", "undercut") ~= nil end, 1000)
    H.eq(w.env.clock - from < 5, true, "goes out within 5 s")
end)

H.test("search queue: nor does one whose asker left before it ended (FRV-1202)", function()
    local FM, _, w = Load()
    w.nextSilent.search = true
    FM.SearchRequest("1", "c", "undercut")
    FM.SearchRequestDrop("undercut")
    w.Run(60)
    FM.SearchRequest("2", "c", "sell", true)
    w.Run(2)
    FM.SearchRequest("3", "c", "undercut")
    H.same({ #w.Sent(), w.Sent()[3][2] }, { 3, 3 }, "at once")
end)

H.test("search queue: a slow answer, after the 3 s of its search, still gives the AH its rest (FRV-1041, FRV-1202)", function()
    local FM, _, w = Load()
    w.nextLate.search = 4 -- the throttle stays busy until then
    FM.SearchRequest("1", "c", "undercut")
    FM.SearchRequest("2", "c", "undercut")
    w.Run(5)
    H.same({ #w.Sent(), FM.SearchRequestEnded("1", "undercut").how, w.Ready() }, { 1, "answered", true }, "(answered after 4 s, the throttle is free)")
    H.same({ FM.SearchRequestState("2", "undercut") }, { "queued", "rest" }, "the next one waits")
    w.UntilSent(2, 10)
    local at = w.SentAt()
    H.eq(at[2] - at[1] >= 8, true, "as long as the slow one took: " .. at[2] - at[1])
end)

---------------------------------------------------------------- when an answer is read (scan/Search.lua, FRV-1223)

-- Load, with what the capture does counted: w.saved (search records written), w.drawn (the tabs told of the item's list), and
-- the results events as they came: w.events, their times. w.Answer(key): our search of the item and its first results event
local function Reads(again)
    local FM, env, w = Load()
    w.o.frame, w.o.again = 0.05, again or {}
    w.saved, w.drawn, w.events = 0, 0, {}
    local Append = FM.AppendSearch
    FM.AppendSearch = function(...)
        w.saved = w.saved + 1
        return Append(...)
    end
    FM.BuySearched = function() w.drawn = w.drawn + 1 end
    FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(id)
        w.events[#w.events + 1] = env.clock
        w.inEvent = FM.live[tostring(id)] ~= nil
    end)
    function w.Answer(key)
        local n = #w.events
        FM.SearchRequest(key, "c", "buy", true)
        H.eq(w.Until(function() return #w.events > n end, 5), true, "(the first results event)")
    end
    function w.Line() -- the last line of the log: its end, rows, events and whether it was whole at the first
        local f = FM.Split(FM.R().searchLog[#FM.R().searchLog], ",")
        return { f[7], f[8], f[11], f[12] }
    end
    return FM, env, w
end

-- The prices and units of the item's list
local function Prices(FM, key)
    local out = {}
    for i, level in ipairs(FM.live[key] and FM.live[key].ladder or {}) do out[i] = level[1] .. "x" .. level[2] end
    return table.concat(out, " ")
end

H.test("reading an answer: a complete one in the next frame, its rows those of 0.6 s later (FRV-1223)", function()
    local FM, env, w = Reads()
    w.List(2318, { { 90, 40 }, { 95, 10 }, { 120, 5 } })
    w.Answer("2318")
    H.eq(w.inEvent, false, "not in the event itself: the queue hears of it after the reader")
    w.Run(0.05)
    H.eq(Prices(FM, "2318"), "90x40 95x10 120x5", "the next frame: the whole list")
    H.eq(FM.SearchRequestState("2318", "buy"), nil, "and the request has ended")
    H.same({ w.saved, w.drawn, w.Line() }, { 1, 1, { "rows", "3", "1", "1" } }, "saved and drawn once")
    -- a client that does not say whether a list is complete: 0.6 s, the same rows
    local other, _, v = Reads()
    v.List(2318, { { 90, 40 }, { 95, 10 }, { 120, 5 } })
    v.Lacks("HasFullCommoditySearchResults")
    v.Answer("2318")
    v.Run(0.5)
    H.eq(v.drawn, 0, "0.5 s after its event: not read")
    v.Run(0.15)
    H.eq(v.drawn, 1, "after 0.6 s it is")
    H.same(other.livePartial["2318"].ladder, FM.live["2318"].ladder, "the same rows")
    H.same(v.Line(), { "rows", "3+", "1", "" }, "the log: not told")
    H.eq(#w.events, 1, "(one event)")
end)

H.test("reading an answer: one in two batches, the first is not read as the list (FRV-1223)", function()
    local FM, env, w = Reads()
    w.List(2318, { { 90, 40 }, { 95, 10 } })
    w.o.batch.commodity, w.o.throttleWait, w.o.again = 1, { 0.05, 0.05 }, { 0.5 }
    w.Answer("2318")
    w.Run(0.3)
    H.same({ FM.live["2318"], FM.livePartial["2318"], w.saved, w.drawn }, { nil, nil, 0, 0 }, "the first batch: nothing read")
    w.nextLate.search = 0.1
    env.C_AuctionHouse.RequestMoreCommoditySearchResults(2318) -- (somebody asks for the rest)
    w.o.batch.commodity = nil
    H.eq(w.Until(function() return env.C_AuctionHouse.HasFullCommoditySearchResults(2318) end, 0.15), true, "(it comes in time)")
    H.eq(w.Until(function() return #w.events == 2 end, 0.2), true, "(the next results event)")
    w.Run(0.05)
    H.eq(Prices(FM, "2318"), "90x40 95x10", "complete: read in the next frame")
    H.same({ FM.livePartial["2318"], w.saved, w.drawn, w.Line() }, { nil, 1, 1, { "rows", "2", "2", "0" } }, "once, as a whole list")
    w.Run(1)
    H.same({ w.saved, w.drawn }, { 1, 1 }, "and not again when the first batch's time is up")
    -- the rest never comes: the first batch, as one, after its 0.6 s
    w.o.batch.commodity, w.o.again = 1, {}
    w.Quiet()
    w.List(2589, { { 50, 4 }, { 60, 4 } })
    w.Answer("2589")
    w.Run(0.5)
    H.eq(FM.livePartial["2589"], nil, "after 0.5 s: nothing")
    w.Run(0.15)
    H.same({ FM.live["2589"], FM.livePartial["2589"] ~= nil, w.Line() }, { nil, true, { "rows", "1+", "1", "0" } }, "after 0.6 s: known as a part")
end)

H.test("reading an answer: three results events of one search with the same rows are saved and drawn once (FRV-1223)", function()
    local FM, _, w = Reads({ 0.3, 0.9 })
    w.Answer("2318")
    w.Run(0.05)
    local entry = FM.live["2318"]
    H.same({ entry ~= nil, w.saved, w.drawn }, { true, 1, 1 }, "the first: read")
    w.Run(2)
    H.same({ #w.events, w.saved, w.drawn, FM.live["2318"] == entry }, { 3, 1, 1, true }, "the two later ones change nothing")
    H.same(w.Line(), { "rows", "1", "3", "1" }, "the log counts them")
    -- another search with the same rows is news: its list is a younger one
    w.Answer("2318")
    w.Run(0.05)
    H.same({ w.drawn, FM.live["2318"].sent > entry.sent }, { 2, true }, "the next search's answer counts, the same rows or not")
end)

H.test("reading an answer: a later results event with other rows is saved and drawn (FRV-1223)", function()
    for _, case in ipairs({ { "a price", { { 80, 40 } }, "80x40" }, { "units", { { 90, 30 } }, "90x30" } }) do
        local FM, _, w = Reads({ 0.3, 0.9 })
        w.o.againNew = true
        w.Answer("2318")
        w.Run(0.1)
        H.eq(Prices(FM, "2318"), "90x40", "(the first)")
        w.List(2318, case[2])
        w.Run(0.3)
        H.same({ Prices(FM, "2318"), w.saved, w.drawn }, { case[3], 2, 2 }, case[1] .. " changed: the second event's list")
        w.Run(2)
        H.same({ #w.events, w.saved, w.drawn }, { 3, 2, 2 }, case[1] .. ": the third, the same again")
    end
    -- yours or not, at the same price and units
    local FM, _, w = Reads({ 0.3 })
    w.o.againNew = true
    w.Answer("2318")
    w.Run(0.1)
    w.List(2318, {})
    w.MyAuction(2318, 90, 40)
    w.Run(0.4)
    H.same({ Prices(FM, "2318"), w.drawn }, { "", 2 }, "now they are yours: none of others")
end)

H.test("reading an answer: a later event of the search before never passes for the new search's answer (FRV-1223)", function()
    local FM, env, w = Reads({ 0.9 })
    w.Answer("2318")
    w.Run(0.05)
    local entry, first = FM.live["2318"], w.events[1]
    w.List(2318, { { 300, 1 } })
    w.Run(0.65)
    w.o.again, w.nextLate.search = {}, 0.6
    FM.SearchRequest("2318", "c", "buy", true)
    H.eq(w.Until(function() return #w.events == 2 end, 0.5), true, "(the first search's later event, the second one on its way)")
    H.eq(w.events[2] - first < 1, true, "(it is that one)")
    w.Run(0.1)
    H.eq(FM.live["2318"] == entry, true, "the old list is not read as the new one")
    H.eq(w.Until(function() return #w.events == 3 end, 0.45), true, "(the second search's answer)")
    w.Run(0.05)
    H.eq(Prices(FM, "2318"), "300x1", "it is read in the next frame")
    H.eq(env.clock - w.events[3] < 0.11, true, "(at once)")
end)

H.test("reading an answer: an empty one waits its 0.6 s, a list that comes meanwhile is read (FRV-1223)", function()
    local FM, _, w = Reads()
    w.List(2318, {})
    w.Answer("2318")
    w.Run(0.5)
    H.eq(FM.live["2318"], nil, "nothing listed is not believed at once")
    w.Run(0.15)
    H.same({ FM.live["2318"].ladder, w.Line() }, { {}, { "empty", "0", "1", "1" } }, "after 0.6 s it is")
    w.Quiet()
    w.o.again, w.o.againNew = { 0.3 }, true
    w.List(2589, {})
    w.Answer("2589")
    w.List(2589, { { 70, 3 } })
    w.Run(0.4)
    H.eq(Prices(FM, "2589"), "70x3", "the rows of the next event")
end)

H.test("reading an answer: an item sold per auction, its bids and yours in the comparison (FRV-1223)", function()
    local FM, _, w = Load({ [8846] = Single() })
    w.o.frame, w.o.again, w.o.againNew = 0.05, { 0.3, 0.9 }, true
    w.List(8846, { { 500, 1 }, { 510, 1 } })
    local drawn, events = 0, 0
    FM.BuySearched = function() drawn = drawn + 1 end
    FM.On("ITEM_SEARCH_RESULTS_UPDATED", function() events = events + 1 end)
    FM.SearchRequest("8846", "i", "buy", true)
    H.eq(w.Until(function() return events == 1 end, 5), true, "(answered)")
    w.Run(0.05)
    H.same({ Prices(FM, "8846"), drawn }, { "500x1 510x1", 1 }, "read in the next frame")
    w.Run(0.35)
    H.same({ events, drawn }, { 2, 1 }, "the same rows again: nothing")
    w.OtherPosts(8846, 490, 1, "Someone")
    w.Run(1)
    H.same({ events, Prices(FM, "8846"), drawn }, { 3, "490x1 500x1 510x1", 2 }, "a cheaper auction: read")
end)

-- FRV-1221: the queue's ticker runs only while a request waits, is on its way or is read
H.test("search queue: with an empty list nothing ticks; a request that comes then goes as one that comes while it ticks", function()
    local function Play(running)
        local FM, env, w = Load()
        local Q = FM.searchQueue
        H.eq(Q.ticker, nil, "no ticker before the first request")
        FM.SearchRequest("2318", "c")
        H.eq(Q.ticker ~= nil, true, "it ticks")
        if running then FM.SearchRequest("4234", "c", "buy", true) end
        H.eq(w.Until(function() return FM.SearchRequestState("2318") ~= "sent" end, 5), true, "(answered)")
        w.Silent(true)
        H.eq(w.Until(function() return FM.SearchRequestEnded("2318", "sell") ~= nil end, 5), true, "(read)")
        if not running then
            w.Run(1)
            H.eq(Q.ticker, nil, "over: it stopped")
            FM.SearchRequest("4234", "c", "buy", true)
        end
        H.eq(Q.ticker ~= nil, true, "it ticks for the second")
        w.UntilSent(2, 5)
        w.UntilSent(3, 5) -- (no answer: once more)
        H.eq(Q.ticker ~= nil, true, "while an answer may come")
        H.eq(w.Until(function() return FM.SearchRequestEnded("4234", "buy") ~= nil end, 5), true, "(given up)")
        w.Run(1)
        H.eq(Q.ticker, nil, "then nothing ticks")
        local at = w.SentAt()
        return w.Sent(), FM.SearchRequestEnded("4234", "buy").how, at[3] - at[2]
    end
    local sent, how, gap = Play(false)
    local sentB, howB, gapB = Play(true)
    H.same(sent, { { "search", 2318, false }, { "search", 4234, false }, { "search", 4234, false } }, "each once, the silent one once more")
    H.same({ sent, how }, { sentB, howB }, "the same searches and the same end")
    H.eq(math.abs(gap - gapB) < 0.25, true, "at the same pace: " .. gap .. " and " .. gapB)
end)
