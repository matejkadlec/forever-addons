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
-- The whole path of a check, with the Buy tab and the capture of the answers: buycheck_test.lua.
-- Whether the client takes these calls as the sniper's is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = 1000
    env.sent = {}
    env.C_Timer.NewTicker = function(_, fn)
        env.tick = fn
        return { Cancel = function() env.tick = nil end }
    end
    env.C_AuctionHouse = {
        MakeItemKey = function(id) return { itemID = id } end,
        SendSearchQuery = function(itemKey, _, separate) env.sent[#env.sent + 1] = { "search", itemKey.itemID, separate } end,
        SendSellSearchQuery = function(itemKey, _, separate) env.sent[#env.sent + 1] = { "sell", itemKey.itemID, separate } end,
        IsThrottledMessageSystemReady = function() return env.throttle ~= false end
    }
    FM.ahOpen = true
    FM.SnipeIsActive = function() return env.sniping == true end
    FM.SnipePageInTheWay = function() return env.page end
    return FM, env
end

local function Tick(env, seconds)
    env.clock = env.clock + (seconds or 0)
    if env.tick then env.tick() end
end

-- The client's result event, then the capture's word of what the answer held (scan/Search.lua, 0.6 s later)
local function Answer(FM, env, id, rows)
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    FM.SearchRead(id, rows or 1, true, true)
end

H.test("search queue: a Sell request goes at once, one search at a time, 0.65 s apart", function()
    local FM, env = Load()
    FM.SearchRequest("2318", "c")
    H.same(env.sent, { { "search", 2318, false } }, "a commodity: SendSearchQuery, at once")
    H.eq(FM.SearchRequestState("2318"), "sent", "on its way")
    FM.SearchRequest("4234", "c")
    Tick(env, 1)
    H.eq(#env.sent, 1, "the next waits for the answer")
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2318)
    H.eq(FM.SearchRequestState("2318"), "reading", "answered, its rows are read next")
    Tick(env, 0)
    H.same(env.sent[2], { "search", 4234, false }, "the next does not wait for that")
    FM.SearchRead(2318, 3, true, true)
    H.eq(FM.SearchRequestState("2318"), nil, "read")
    H.eq(FM.SearchRequestEnded("2318", "sell").how, "answered", "its end")
    -- an answer that never comes is given up after 3 seconds, searched once more, then given up for good
    FM.SearchRequest("2589", "c")
    Tick(env, 2.9)
    H.eq(#env.sent, 2, "still waiting")
    Tick(env, 0.2)
    H.same(env.sent[3], { "search", 4234, false }, "after 3 s once more")
    Tick(env, 3.1)
    H.same(env.sent[4], { "search", 2589, false }, "after 3 s more the next goes")
    H.same({ FM.SearchRequestEnded("4234", "sell").how, FM.SearchRequestFailed("4234", "sell") }, { "silent", true }, "the first one failed")
    -- 0.65 s after the last one of anyone
    Answer(FM, env, 2589)
    FM.SearchRequest("2592", "c")
    H.eq(#env.sent, 4, "too soon after the last")
    Tick(env, 0.7)
    H.eq(#env.sent, 5, "0.65 s later it goes")
end)

H.test("search queue: requests go first in, first out, never an item twice; an item uses SendSellSearchQuery", function()
    local FM, env = Load()
    env.throttle = false
    FM.SearchRequest("2318", "c")
    FM.SearchRequest("2488", "i", "buy")
    FM.SearchRequest("2318", "c")
    H.eq(#env.sent, 0, "the throttle is not ready")
    H.same({ FM.SearchRequestCount("sell"), FM.SearchRequestCount("buy") }, { 1, 1 }, "the same item asked twice waits once")
    env.throttle = true
    Tick(env, 0.2)
    H.same(env.sent, { { "search", 2318, false } }, "the first asked goes first")
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestState("2488") }, { "sent", "queued", "answer" }, "the second waits its turn")
    Answer(FM, env, 2318)
    Tick(env, 0.7)
    H.same(env.sent[2], { "sell", 2488, false }, "then the item, as Blizzard's Sell page searches it")
    H.eq(FM.SearchRequestWaiting(), false, "the list is empty")
end)

H.test("search queue: an asked request goes first and replaces its asker's older one; a full list refuses more background", function()
    local FM, env = Load()
    env.throttle = false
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
    local FM, env = Load()
    env.sniping = true
    FM.SearchRequest("2318", "c")
    Tick(env, 0.5)
    H.eq(#env.sent, 0, "the queue's own tick leaves the AH to the sniper")
    H.eq(FM.SearchRequestState("2318"), "queued", "it waits")
    H.eq(FM.SearchRequestTurn(false), false, "the sniper has items to search: its slot")
    env.clock = env.clock + 1.6
    H.eq(FM.SearchRequestTurn(false), true, "after 2 s the request takes the sniper's slot")
    H.same(env.sent, { { "search", 2318, false } }, "sent")
    H.eq(FM.SearchBusy("sniper"), true, "the sniper holds back while it is on its way")
    Answer(FM, env, 2318)
    H.eq(FM.SearchBusy("sniper"), true, "and for 0.65 s after it went out")
    env.clock = env.clock + 0.7
    H.eq(FM.SearchBusy("sniper"), false, "then the sniper searches again")
    -- the sniper has nothing to search: the request goes in its next slot at once
    FM.SearchRequest("4234", "c")
    H.eq(FM.SearchRequestTurn(true), true, "an idle sniper gives its slot at once")
    H.eq(#env.sent, 2, "sent")
end)

H.test("search queue: while the sniper snipes, the list and the sniper take turns (FRV-97)", function()
    local FM, env = Load()
    env.sniping = true
    FM.SearchRequest("1", "c", "buy")
    FM.SearchRequest("2", "c", "buy")
    env.clock = env.clock + 2.1
    H.eq(FM.SearchRequestTurn(false), true, "the first waited 2 s: it takes the sniper's slot")
    Answer(FM, env, 1)
    env.clock = env.clock + 0.7
    H.eq(FM.SearchRequestTurn(false), false, "the second waited as long, but the last request just went: the sniper's turn")
    env.clock = env.clock + 1.4
    H.eq(FM.SearchRequestTurn(false), true, "2 s after the last request: the list's turn again")
    H.same(env.sent, { { "search", 1, false }, { "search", 2, false } }, "in their order")
end)

H.test("search queue: never with the AH closed, in combat, for a deep scan, and a background one not over Blizzard's pages", function()
    local FM, env = Load()
    env.InCombatLockdown = function() return env.combat == true end
    env.combat = true
    FM.SearchRequest("2318", "c")
    Tick(env, 1)
    H.eq(#env.sent, 0, "in combat")
    env.combat = false
    env.page = "sell"
    Tick(env, 1)
    H.eq(#env.sent, 0, "Blizzard's Sell page of a commodity")
    env.page = nil
    FM.DeepScanWantsAH = function() return true end
    Tick(env, 1)
    H.eq(#env.sent, 0, "a deep scan wants the AH")
    FM.DeepScanWantsAH = nil
    Tick(env, 1)
    H.eq(#env.sent, 1, "then it goes")
    -- an item search waits for Blizzard's item pages too
    Answer(FM, env, 2318)
    env.AuctionHouseFrame = { ItemSellFrame = { IsShown = function() return true end } }
    FM.SearchRequest("2488", "i")
    Tick(env, 1)
    H.eq(#env.sent, 1, "Blizzard's item Sell page is shown")
    env.AuctionHouseFrame = nil
    Tick(env, 1)
    H.same(env.sent[2], { "sell", 2488, false }, "then the item search")
    -- the AH closes: a waiting request is dropped, nothing goes while it is closed
    FM.SearchRequest("4234", "c")
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    FM.ahOpen = false
    H.eq(FM.SearchRequest("4234", "c"), false, "no request while the AH is closed")
    Tick(env, 5)
    H.eq(#env.sent, 2, "nothing went out")
end)

H.test("search queue: a background request waits over any commodity Buy page, a sniped item's too (review round 1)", function()
    local FM, env = Load()
    env.page = nil -- the sniper's own check lets the Buy page of a sniped item be
    env.AuctionHouseFrame = { CommoditiesBuyFrame = { IsShown = function() return true end } }
    FM.SearchRequest("2318", "c")
    Tick(env, 1)
    H.eq(#env.sent, 0, "the queue's tick holds it")
    env.sniping = true
    env.clock = env.clock + 3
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
    local FM, env = Load()
    env.throttle = false
    FM.SearchRequest("1", "c", "undercut")
    FM.SearchRequest("2", "c", "flips")
    FM.SearchRequest("3", nil, "sell", true) -- its data is not loaded yet
    env.throttle = true
    Tick(env, 0.2)
    H.eq(#env.sent, 0, "the asked one waits for its data: the background waits too")
    FM.ItemStacks = function() return true end
    for _, id in ipairs({ 3, 1, 2 }) do
        Tick(env, 0.7)
        H.eq(env.sent[#env.sent][2], id, "in its turn")
        Answer(FM, env, id)
    end
    -- two items looked at: the newest first, each asker keeps its own
    env.throttle = false
    FM.SearchRequest("4", "c", "sell", true)
    FM.SearchRequest("5", "c", "buy", true)
    env.throttle = true
    Tick(env, 0.7)
    H.eq(env.sent[4][2], 5, "the newest")
end)

H.test("search queue: state and end are the asker's own; two askers of one item share its search (FRV-728)", function()
    local FM, env = Load()
    FM.SearchRequest("1", "c", "undercut")
    H.same({ (FM.SearchRequestState("1", "undercut")), FM.SearchRequestState("1", "buy"), FM.SearchRequestText("1", "sell") },
        { "sent", nil, nil }, "Undercut scan's search is no bar's")
    H.eq(FM.SearchOnlyFor("1", "undercut"), true, "its alone")
    -- the row of that item is clicked on Buy
    FM.SearchRequest("1", "c", "buy", true)
    H.same({ #env.sent, (FM.SearchRequestState("1", "buy")), FM.SearchRequestText("1", "buy") },
        { 1, "sent", "Checking the price at the AH..." }, "the search on its way is Buy's too")
    H.eq(FM.SearchOnlyFor("1", "undercut"), false, "not alone")
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.same({ FM.SearchRequestFailed("1", "buy"), FM.SearchRequestFailed("1", "undercut"), FM.SearchRequestFailed("1", "sell") },
        { true, true, false }, "failed for both, not for Sell")
    -- one that waits for two: one asker leaves, the other's stays, in its class
    env.throttle = false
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
    local FM, env = Load()
    FM.SearchRequest("1", "c", "buy", true)
    FM.SearchRequest("2", "c", "buy", true)
    Tick(env, 3.1)
    H.eq(env.sent[2][2], 2, "the row looked at now goes before the second search of the old one")
    Answer(FM, env, 2)
    Tick(env, 0.7)
    H.eq(env.sent[3][2], 1, "which follows")
    -- Sell's row that Undercut scan waits for too: Sell leaves, the scan's second search waits for the rows looked at
    FM, env = Load()
    FM.SearchRequest("1", "c", "sell", true)
    FM.SearchRequest("1", "c", "undercut")
    FM.SearchRequestDrop("sell")
    env.throttle = false
    Tick(env, 3.1)
    local r = FM.searchQueue.requests[1]
    H.same({ r.key, r.asked, r.who, r.tries }, { "1", false, "undercut", 1 }, "background, the scan's")
end)

H.test("search queue: background work steps aside for a cancel, the sniper's slot too, and goes on after it (FRV-1007)", function()
    local FM, env = Load()
    FM.AuctionsCancelling = function() return env.cancelling == true end
    env.cancelling = true
    FM.SearchRequest("1", "c", "undercut")
    Tick(env, 1)
    Tick(env, 5)
    H.eq(#env.sent, 0, "Undercut scan's search waits")
    H.same({ FM.SearchRequestState("1", "undercut") }, { "queued", "cancel" }, "and says what for")
    H.eq(FM.SearchRequestText("1", "undercut"), "A cancel is on its way: the check follows it.", "in words")
    FM.SearchRequest("2", "c", "sell", true)
    H.eq(env.sent[1][2], 2, "a row you look at goes")
    Answer(FM, env, 2)
    Tick(env, 5)
    H.eq(#env.sent, 1, "the background still waits")
    env.cancelling = false
    Tick(env, 0.2)
    H.eq(env.sent[2][2], 1, "the cancel answered: it goes on, nothing lost")
end)

H.test("search queue: a request that waits says what for, in words for the bars (FRV-728)", function()
    local FM, env = Load()
    env.throttle = false
    FM.SearchRequest("1", "c", "buy", true)
    local function Why(text, what)
        H.same({ FM.SearchRequestState("1", "buy") }, { "queued", what }, what)
        H.eq(FM.SearchRequestText("1", "buy"), text, what)
    end
    Why("The AH is busy: a moment.", "throttle")
    env.sniping = true
    Why("The sniper has the AH: the check goes out in its turn.", "sniper")
    env.InCombatLockdown = function() return env.combat == true end
    env.combat = true
    Why("In combat: the check waits.", "combat")
    env.combat = false
    FM.DeepScanWantsAH = function() return true end
    Why("A deep scan is reading the AH: the check follows it.", "scan")
    FM.DeepScanWantsAH = nil
    for _, name in ipairs({ "PurchaseWaits", "SnipeBuying", "BlizzardBuying" }) do
        FM[name] = function() return true end
        Why("A purchase is on its way: the check follows it.", "purchase")
        env.page = "sell"
        env.throttle = true
        Tick(env, 1)
        H.eq(#env.sent, 0, name .. ": also not over a page of Blizzard's")
        env.page, env.throttle, FM[name] = nil, false, nil
    end
    env.sniping, env.throttle = false, true
    FM.SearchRequest("2", "c", "sell", true)
    H.eq(env.sent[1][2], 2, "(the newest first)")
    Why("Checking the price at the AH...", "answer")
end)

H.test("search queue: a row looked at is searched over Blizzard's pages, background work waits for them (FRV-728)", function()
    for _, case in ipairs({ { "CommoditiesSellFrame", "sell" }, { "CommoditiesBuyFrame", "buy" }, { "ItemBuyFrame", nil }, { "ItemSellFrame", nil } }) do
        local FM, env = Load()
        env.page = case[2]
        Page(env, case[1], {})
        FM.SearchRequest("1", "i", "undercut")
        Tick(env, 1)
        H.same({ #env.sent, (select(2, FM.SearchRequestState("1", "undercut"))) }, { 0, "page" }, case[1] .. ": the background waits")
        FM.SearchRequest("2", "i", "sell", true)
        H.same(env.sent, { { "sell", 2, false } }, case[1] .. ": the row looked at goes")
    end
    -- sniping: the sniper rests while a page is in its way, so the row goes from the queue's own tick
    local FM, env = Load()
    env.sniping, env.page = true, "sell"
    FM.SearchRequest("2", "c", "buy", true)
    H.eq(#env.sent, 1, "at once")
    Answer(FM, env, 2)
    -- the Buy page of a sniped item: the sniper searches on, the row takes its slot
    env.page = nil
    Page(env, "CommoditiesBuyFrame", {})
    FM.SearchRequest("3", "c", "buy", true)
    Tick(env, 2.1)
    H.eq(#env.sent, 1, "the sniper has the AH")
    H.eq(FM.SearchRequestTurn(false), true, "its slot after 2 s")
end)

H.test("search queue: the page's own item: a fresh answer counts as the check, an older one is searched (FRV-728)", function()
    local bag = { bag = 0, slot = 1 }
    for _, case in ipairs({ { "CommoditiesBuyFrame", { GetItemID = function() return 1 end } }, { "ItemBuyFrame", { itemKey = { itemID = 1 } } },
        { "CommoditiesBuyFrame", { GetItemID = function() return nil end, ItemList = { itemID = 1 } } },
        { "CommoditiesSellFrame", { GetItem = function() return bag end } }, { "ItemSellFrame", { GetItem = function() return bag end } } }) do
        local FM, env = Load()
        env.C_Item = { DoesItemExist = function(loc) return loc == bag end, GetItemID = function() return 1 end }
        Page(env, case[1], case[2])
        FM.live = { ["1"] = { t = env.clock - 59, ladder = {} }, ["2"] = { t = env.clock - 59, ladder = {} } }
        FM.SearchRequest("1", "c", "sell", true)
        H.same({ #env.sent, FM.SearchRequestState("1", "sell"), FM.SearchRequestEnded("1", "sell").how }, { 0, nil, "answered" }, case[1] .. ": nothing sent, answered")
        FM.SearchRequest("2", "c", "sell", true)
        H.eq(#env.sent, 1, "another item is searched")
        Answer(FM, env, 2)
        FM.SearchRequest("1", "c", "sell", true, nil, true)
        Tick(env, 1)
        H.eq(#env.sent, 2, "asked anew: what that answer listed could not be bought")
        Answer(FM, env, 1)
        FM.SearchRequest("1", "c", "sell", true)
        Tick(env, 1)
        H.eq(#env.sent, 3, "over a minute old")
        Answer(FM, env, 1)
        FM.live["1"].t = env.clock
        FM.R().last = { t = env.clock + 1 }
        FM.SearchRequest("1", "c", "sell", true)
        Tick(env, 1)
        H.eq(#env.sent, 4, "a snapshot came after it")
    end
    -- Undercut scan waits for the same item: it wants an answer of its own
    local FM, env = Load()
    FM.SearchRequest("9", "c", "sell", true)
    Page(env, "CommoditiesBuyFrame", { GetItemID = function() return 1 end })
    FM.SearchRequest("1", "c", "undercut")
    FM.live = { ["1"] = { t = env.clock, ladder = {} } }
    FM.SearchRequest("1", "c", "buy", true)
    H.same({ FM.SearchRequestEnded("1", "buy").how, FM.SearchRequestState("1", "buy"), (FM.SearchRequestState("1", "undercut")) },
        { "answered", nil, "queued" }, "answered for the row, the scan's waits on")
end)

---------------------------------------------------------------- FRV-726

H.test("FM.SearchKind: the bag item at the open AH, the stack size, gear, the saved search, the AH's item key, else unknown", function()
    local FM, env = Load()
    local status, stacks, gear, info = 2, nil, false, nil
    env.C_AuctionHouse.GetItemCommodityStatus = function() return status end
    env.C_AuctionHouse.GetItemKeyInfo = function(itemKey) return itemKey.itemID == 2318 and info or nil end
    FM.ItemStacks = function() return stacks end
    FM.IsGear = function() return gear end
    local loc = {}
    local function Kind(...)
        local kind, told, waits = FM.SearchKind(...)
        return tostring(kind) .. " " .. tostring(told) .. (waits and " waits" or "")
    end
    H.eq(Kind("2318"), "nil nil", "nothing tells")
    -- the sources from the last to the first, each one over the ones after it
    info = { isCommodity = true }
    H.eq(Kind("2318"), "c key", "the AH's info of the item key")
    info = { isCommodity = false }
    H.eq(Kind("2318"), "i key", "and for an item sold per auction")
    FM.R().items["2318"] = { s = "sabc,i,1,3,a:1,,,,,;sabd,c,1,3,a:1,,,,," }
    H.eq(Kind("2318"), "c saved", "the newest saved search record")
    FM.R().items["2318"].s = "sabd,c,1,3,a:1,,,,,;sabe,i,1,3,a:1,,,,,"
    H.eq(Kind("2318"), "i saved", "the newest one, not the first")
    FM.R().items["2318"].s = "sabd,c,1,3,a:1,,,,,"
    gear = true
    H.eq(Kind("2318"), "i gear", "weapons and armor")
    gear = false
    H.eq(Kind("2318", nil, true), "i gear", "a row of one \"of the ...\"")
    FM.R().items["2318"].v = 1
    H.eq(Kind("2318"), "i gear", "an item with variants")
    stacks = true
    H.eq(Kind("2318"), "c stack", "the stack size")
    stacks = false
    H.eq(Kind("2318", loc), "c ah", "the AH's word for the bag item")
    status = 1
    stacks = true
    H.eq(Kind("2318", loc), "i ah", "and for one sold per auction")
    status = 0
    H.eq(Kind("2318", loc), "i ah", "its data not loaded: what the AH told of it before (FRV-933)")
    H.eq(Kind("2319", loc), "c stack waits", "an item it never told: the next source, and the AH has not told")
    status = 1
    FM.ahOpen = false
    H.eq(Kind("2318", loc), "c stack", "the AH closed: not asked")
end)

H.test("search queue: a client that refuses the call: once more, then failed; a new check starts over", function()
    local FM, env = Load()
    local tries = 0
    env.C_AuctionHouse.SendSearchQuery = function() tries = tries + 1 error("refused") end
    FM.SearchRequest("2318", "c", "buy", true)
    H.same({ tries, FM.SearchRequestState("2318") }, { 1, "queued", "answer" }, "refused: it waits to go once more")
    Tick(env, 0.7)
    H.same({ tries, (FM.SearchRequestState("2318")), FM.SearchRequestEnded("2318", "buy").how }, { 2, nil, "refused" }, "the second one too")
    H.eq(FM.SearchRequestFailed("2318", "buy"), true, "failed")
    Tick(env, 5)
    H.eq(tries, 2, "no third one by itself")
    FM.SearchRequest("2318", "c", "buy", true)
    H.eq(FM.SearchRequestFailed("2318", "buy"), false, "asked anew: the old end counts no more")
end)

H.test("search queue: an answer that comes late is taken, before and after the request ended", function()
    local FM, env = Load()
    FM.SearchRequest("2318", "c", "buy", true)
    env.throttle = false
    Tick(env, 3.1)
    H.eq(FM.SearchRequestState("2318"), "queued", "3 s without an answer: once more, when the throttle lets it")
    Answer(FM, env, 2318)
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestEnded("2318", "buy").how, #env.sent }, { nil, "answered", 1 },
        "the late answer ends it, no second search")
    env.throttle = true
    Tick(env, 1)
    FM.SearchRequest("2318", "c", "buy", true)
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.eq(FM.SearchRequestFailed("2318", "buy"), true, "two searches without an answer")
    env.clock = env.clock + 1
    FM.live = { ["2318"] = { t = env.clock, sent = env.clock - 10, ladder = {} } }
    H.eq(FM.SearchRequestFailed("2318", "buy"), true, "read since, but asked for before the request")
    FM.live = { ["2318"] = { t = env.clock, sent = env.clock, ladder = {} } }
    H.eq(FM.SearchRequestFailed("2318", "buy"), false, "any answer asked for since: not failed any more")
end)

H.test("search queue: an asker that dropped its requests gets no second search and no end", function()
    local FM, env = Load()
    FM.SearchRequest("2318", "c", "buy", true)
    FM.SearchRequest("4234", "c", "buy")
    FM.SearchRequestDrop("buy")
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestState("4234") }, { "sent", nil }, "the one on its way stays")
    H.eq(FM.SearchRequestState("2318", "buy"), nil, "not its asker's any more")
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.same({ #env.sent, FM.SearchRequestState("2318"), FM.SearchRequestEnded("2318", "buy") }, { 1, nil, nil }, "nothing more")
end)

H.test("search queue: a second search goes after the rows looked at meanwhile, before the rest of the list", function()
    local FM, env = Load()
    FM.SearchRequest("2318", "c", "undercut")
    FM.SearchRequest("2589", "c", "undercut")
    FM.SearchRequest("4234", "c", "sell", true)
    for _ = 1, 4 do Tick(env, 3.1) end
    local order = {}
    for i, sent in ipairs(env.sent) do order[i] = sent[2] end
    H.same(order, { 2318, 4234, 4234, 2318, 2589 }, "the Sell tab's row first, its second search too")
end)

H.test("search queue: R.searchLog keeps a line per search of the requests, the last 100, none of the sniper's", function()
    local FM, env = Load()
    env.clock = FM.EPOCH + 60 * 36 -- minute 36: "10"
    FM.ItemStacks = function(key) return key ~= "2488" end
    FM.SearchRequest("2318", "c", "sell", true, "ah")
    env.clock = env.clock + 0.25
    Answer(FM, env, 2318, 12)
    Tick(env, 0.7)
    FM.SearchRequest("2488", "i", "undercut", nil, "gear")
    env.clock = env.clock + 0.5
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2488 })
    FM.SearchRead(2488, 50, false, true)
    Tick(env, 0.7)
    FM.SearchRequest("2589", nil, "buy") -- its data comes in time: the queue asks the rule itself
    env.clock = env.clock + 0.4
    Answer(FM, env, 2589, 0)
    Tick(env, 0.7)
    FM.SearchRequest("4234", "c", "buy", nil, "saved")
    Tick(env, 3.1)
    H.same(FM.R().searchLog, { "10,2318,sell,c,ah,plain,rows,12,250,", "10,2488,undercut,i,gear,item,rows,50+,500,",
        "10,2589,buy,c,stack,plain,empty,0,400,", "10,4234,buy,c,saved,plain,no answer,,," }, "minute, item, asker, kind, what told it, call, end, rows, ms")
    Answer(FM, env, 4234)
    Tick(env, 1)
    H.eq(FM.SearchSend("2318", "sniper") ~= nil, true, "the sniper's own search")
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2318)
    H.eq(#FM.R().searchLog, 5, "is not in it")
    for i = 1, 120 do
        Tick(env, 1)
        FM.SearchRequest(tostring(5000 + i), "c", "buy")
        Answer(FM, env, 5000 + i)
    end
    local log = FM.R().searchLog
    H.same({ #log, log[1]:match("^%w+,(%d+)"), log[100]:match("^%w+,(%d+)") }, { 100, "5021", "5120" }, "the last 100")
end)

H.test("search queue: an item search goes out as Blizzard's pages send theirs: sorts, call and key per kind of item (FRV-744)", function()
    local FM, env = Load()
    env.Enum = env.Enum or {}
    env.Enum.AuctionHouseSortOrder = { Price = 0, Name = 1, Bid = 3, Buyout = 4 }
    local calls = {}
    local ah = env.C_AuctionHouse
    local function Take(name) return function(itemKey, sorts, separate)
        local orders = {}
        for i, s in ipairs(sorts) do orders[i] = s.sortOrder end
        calls[#calls + 1] = { name, itemKey.itemID, itemKey.itemLevel or 0, table.concat(orders, " "), separate }
    end end
    ah.SendSearchQuery, ah.SendSellSearchQuery = Take("search"), Take("sell")
    ah.GetItemKeyInfo = function(itemKey) return { isEquipment = itemKey.itemID == 2488 } end
    FM.SearchRequest("2488", "i", "sell", true) -- gear
    Tick(env, 3.1)
    H.same(calls, { { "sell", 2488, 0, "4 3", false }, { "sell", 2488, 0, "4 3", false } }, "gear: the Sell page's search, twice")
    Tick(env, 3.1)
    calls = {}
    FM.LearnItemKey({ itemID = 8846, itemLevel = 25, itemSuffix = 0 })
    FM.LearnItemKey({ itemID = 8846, itemLevel = 30, itemSuffix = 7 }) -- a variant's key is not the item's
    FM.SearchRequest("8846", "i", "sell", true) -- a recipe or the like
    Tick(env, 3.1)
    H.same(calls, { { "search", 8846, 25, "4 3", true }, { "sell", 8846, 0, "4 3", false } }, "no gear: its own key, then the sell search")
    Tick(env, 3.1)
    calls = {}
    FM.SearchRequest("2318", "c", "sell", true)
    H.same(calls, { { "search", 2318, 0, "0", false } }, "a commodity as before")
    local log = FM.R().searchLog
    H.same({ FM.Split(log[1], ",")[6], FM.Split(log[3], ",")[6], FM.Split(log[4], ",")[6] }, { "item", "key", "item" }, "the log names the form")
end)

-- The searches sent, as "call item level"
local function Calls(env)
    local calls = {}
    local function Take(name) return function(itemKey) calls[#calls + 1] = name .. " " .. itemKey.itemID .. " " .. (itemKey.itemLevel or 0) end end
    env.C_AuctionHouse.SendSearchQuery, env.C_AuctionHouse.SendSellSearchQuery = Take("search"), Take("sell")
    env.C_AuctionHouse.MakeItemKey = function(id, level) return { itemID = id, itemLevel = level or 0, itemSuffix = 0 } end
    return calls
end

local function AnswerItem(FM, env, id, level, rows, stored)
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id, itemLevel = level, itemSuffix = 0 })
    FM.SearchRead(id, rows, true, stored ~= false)
end

H.test("search queue: gear is asked for by the key the AH showed, then by its bare item ID (FRV-758)", function()
    local FM, env = Load()
    local calls = Calls(env)
    FM.LearnItemKey({ itemID = 19043, itemLevel = 61, itemSuffix = 0 })
    FM.LearnItemKey({ itemID = 19043, itemLevel = 0, itemSuffix = 0 }) -- tells less than the one known
    FM.SearchRequest("19043", "i", "undercut")
    Tick(env, 3.1)
    H.same(calls, { "search 19043 61", "sell 19043 0" }, "its own key first")
    Tick(env, 3.1)
    H.eq(FM.SearchRequestEnded("19043", "undercut").how, "silent", "two searches, then it ends")
    -- one the AH showed at two item levels has no one key
    FM.LearnItemKey({ itemID = 19044, itemLevel = 60, itemSuffix = 0 })
    FM.LearnItemKey({ itemID = 19044, itemLevel = 65, itemSuffix = 0 })
    FM.HasVariants = function(key) return key == "9779" end
    FM.LearnItemKey({ itemID = 9779, itemLevel = 24, itemSuffix = 0 })
    FM.SearchRequest("19044", "i", "undercut")
    Tick(env, 3.1)
    Tick(env, 3.1)
    FM.SearchRequest("9779", "i", "undercut") -- "of the ..." variants: neither
    H.same({ calls[3], calls[4], calls[5] }, { "sell 19044 0", "sell 19044 0", "sell 9779 0" }, "the search that lists all of them")
end)

H.test("search queue: without a key from the AH gear is asked for at its own item level; the form that works goes first (FRV-758)", function()
    local FM, env = Load()
    local calls = Calls(env)
    env.C_Item = env.C_Item or {}
    env.C_Item.GetDetailedItemLevelInfo = function(id) return id ~= 4 and 20 + id or nil end
    FM.SearchRequest("1", "i", "undercut")
    AnswerItem(FM, env, 1, 21, 0, false) -- an empty answer to a guessed key proves nothing
    Tick(env, 0.7)
    H.same(calls, { "search 1 21", "sell 1 0" }, "its item level, then the bare item ID")
    AnswerItem(FM, env, 1, 0, 5)
    Tick(env, 0.7)
    FM.SearchRequest("2", "i", "undercut")
    Tick(env, 3.1)
    H.same({ calls[3], calls[4] }, { "sell 2 0", "search 2 22" }, "the bare item ID brought listings: it goes first now")
    AnswerItem(FM, env, 2, 22, 3)
    Tick(env, 0.7)
    FM.SearchRequest("3", "i", "undercut")
    H.eq(calls[5], "search 3 23", "and the other way round")
    AnswerItem(FM, env, 3, 23, 3)
    Tick(env, 0.7)
    FM.SearchRequest("4", "i", "undercut") -- the client tells no item level: it is asked for the item's data
    H.eq(#calls, 5, "which the search waits for")
    Tick(env, 2.1)
    H.eq(calls[6], "sell 4 0", "2 s at most")
end)

H.test("search queue: gear the client has not loaded waits for its data, the second try looks again (FRV-758, review round 1)", function()
    local FM, env = Load()
    local calls, levels, loaded = Calls(env), {}, {}
    env.C_Item = env.C_Item or {}
    env.C_Item.GetDetailedItemLevelInfo = function(id) return levels[id] end
    env.C_Item.RequestLoadItemDataByID = function(id) loaded[#loaded + 1] = id end
    FM.SearchRequest("7", "i", "buy")
    FM.SearchRequest("2318", "c", "buy")
    H.same({ #loaded, loaded[1], calls[1] }, { 1, 7, "search 2318 0" }, "its data is asked for once, the others go on")
    H.eq(FM.SearchRequestState("7", "buy"), "loading", "the bar says so")
    Answer(FM, env, 2318)
    levels[7] = 40
    Tick(env, 0.7)
    H.eq(calls[2], "search 7 40", "loaded: by its item level")
    AnswerItem(FM, env, 7, 40, 2)
    Tick(env, 0.7)
    FM.SearchRequest("8", "i", "buy")
    Tick(env, 2.1)
    levels[8] = 41
    Tick(env, 3.1)
    H.same({ calls[3], calls[4] }, { "sell 8 0", "search 8 41" }, "loaded too late for the first search: the second one uses it")
end)

H.test("search queue: gear that waits behind another search has its data asked for at once (FRV-758, review round 2)", function()
    local FM, env = Load()
    local calls, levels, loaded = Calls(env), {}, {}
    env.C_Item = env.C_Item or {}
    env.C_Item.GetDetailedItemLevelInfo = function(id) return levels[id] end
    env.C_Item.RequestLoadItemDataByID = function(id) loaded[#loaded + 1] = id end
    FM.SearchRequest("2318", "c", "buy") -- no answer: 3 s and 3 s
    FM.SearchRequest("9", "i", "buy")
    H.same(loaded, { 9 }, "asked for while the other search is on its way")
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.same({ #calls, calls[3], #loaded }, { 3, "sell 9 0", 1 }, "its 2 s passed in the list: it goes at once, the data did not come")
    AnswerItem(FM, env, 9, 0, 1)
    Tick(env, 0.7)
    FM.searchQueue.worked = nil
    FM.SearchRequest("2318", "c", "buy")
    FM.SearchRequest("10", "i", "buy")
    levels[10] = 44 -- loaded meanwhile
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.same({ loaded[2], calls[6] }, { 10, "search 10 44" }, "by its item level at its turn")
end)

H.test("search queue: no gear is asked for by its bare key, then at its item level (FRV-758)", function()
    local FM, env = Load()
    local calls = Calls(env)
    env.C_AuctionHouse.GetItemKeyInfo = function() return { isEquipment = false } end
    env.C_Item = env.C_Item or {}
    env.C_Item.GetDetailedItemLevelInfo = function() return 35 end
    FM.SearchRequest("4347", "i", "buy")
    Tick(env, 3.1)
    H.same(calls, { "search 4347 0", "search 4347 35" })
end)

H.test("search queue: an answer to somebody else's search counts, but not for a form of ours (FRV-758, review round 1)", function()
    local FM, env = Load()
    local calls = Calls(env)
    FM.SearchRequest("19043", "i", "undercut") -- no item level known: the sell search
    AnswerItem(FM, env, 19043, 61, 4)
    local log = FM.R().searchLog
    H.same({ FM.Split(log[1], ",")[6], FM.Split(log[1], ",")[7] }, { "other", "rows" }, "Blizzard's Buy page searched it by its key")
    H.eq(FM.searchQueue.worked, nil, "no form of ours worked")
    H.eq(FM.SearchRequestEnded("19043", "undercut").how, "answered", "the listings count")
    Tick(env, 0.7)
    FM.SearchRequest("19044", "i", "undercut")
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.eq(#calls, 3)
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 19044, itemLevel = 60, itemSuffix = 0 })
    H.eq(#log, 3, "not a late answer of ours")
end)

H.test("search queue: a late answer is credited to the search it answers, one after the end is logged (FRV-758)", function()
    local FM, env = Load()
    Calls(env)
    env.clock = FM.EPOCH + 60 * 36
    FM.AHTrafficMark = function() return {} end
    FM.AHTrafficRequests, FM.AHTrafficEvents = function() return "search:1" end, function() return "s10/r90" end
    FM.LearnItemKey({ itemID = 19043, itemLevel = 61, itemSuffix = 0 })
    FM.SearchRequest("19043", "i", "undercut")
    Tick(env, 3.1) -- the second search is on its way
    AnswerItem(FM, env, 19043, 61, 4)
    local log = FM.R().searchLog
    H.eq(log[1], "10,19043,undercut,i,,key,no answer,,,search:1 s10/r90", "what else went on at the AH")
    H.eq(FM.Split(log[2], ",")[6], "key", "the answer is the first search's")
    Tick(env, 0.7)
    FM.SearchRequest("19043", "i", "undercut")
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.eq(#log, 4, "ended")
    Tick(env, 2)
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 19043, itemLevel = 61, itemSuffix = 0 })
    H.same({ FM.Split(log[5], ",")[6], FM.Split(log[5], ",")[7] }, { "key", "late" }, "8 s after it went out")
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 19043, itemLevel = 61, itemSuffix = 0 })
    H.eq(#log, 5, "once")
end)

H.test("search queue: an empty answer under a guessed key is no word that nothing is listed, whatever went out before (FRV-758)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Search.lua", "scan/SearchQueue.lua" })
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 60 * 5000
    local ah = {
        MakeItemKey = function(id, level) return { itemID = id, itemLevel = level or 0, itemSuffix = 0 } end,
        SendSearchQuery = function() end, SendSellSearchQuery = function() end,
        GetNumItemSearchResults = function() return 0 end, HasFullItemSearchResults = function() return true end
    }
    env.C_AuctionHouse = ah
    env.hooksecurefunc = function(t, name, fn)
        local was = t[name]
        t[name] = function(...) was(...) fn(...) end
    end
    FM.SearchHook()
    ah.SendSellSearchQuery(ah.MakeItemKey(19043), {}, false)
    env.clock = env.clock + 3
    FM.SearchEmptyItem(ah.MakeItemKey(19043, 61))
    H.eq(FM.live["19043"], nil, "the sell search went out 3 s ago, but this answer is another's")
    FM.SearchEmptyItem(ah.MakeItemKey(19043))
    H.eq(FM.live["19043"] and #FM.live["19043"].ladder, 0, "its own answer tells")
    -- a key the AH showed finds the item
    FM.SearchKeyKnown(ah.MakeItemKey(19044, 60))
    ah.SendSearchQuery(ah.MakeItemKey(19044, 60), {}, true)
    FM.SearchEmptyItem(ah.MakeItemKey(19044, 60))
    H.eq(FM.live["19044"] and #FM.live["19044"].ladder, 0, "none listed")
end)
