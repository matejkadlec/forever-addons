-- ForeverMarket scan/SearchQueue.lua: the one search queue of the sniper, the Sell tab and the Buy tab (FRV-50, FRV-97,
-- FRV-726).
-- Rules:
--   * one search at a time: the next waits for the answer (its result event), at most 3 seconds, and goes at least
--     0.65 seconds after the last one of anyone
--   * a request goes out at once while the sniper does not snipe; requests wait in a short first-in first-out list,
--     never an item twice; a lead request (the Sell tab's row, the Buy tab's selected row) goes first and replaces its
--     asker's older lead request (FRV-97; until 1.147 the newest request replaced any older one)
--   * while the sniper snipes its searches come first: the request goes in the sniper's slot once the sniper has
--     nothing to search, or after waiting 2 seconds; the sniper's own tick holds back while the request's search is on
--     its way or went out less than 0.65 seconds ago
--   * nothing goes out while the AH is closed, in combat, while a deep scan wants the AH, while Blizzard shows a page
--     whose list a search would replace, or while the AH's throttle is not ready
--   * an item sold per auction is searched with SendSellSearchQuery (your auctions apart), a commodity with
--     SendSearchQuery; an item search also waits while Blizzard shows an item's Buy or Sell page
--   * a Sell tab request also waits while Blizzard shows any commodity Buy page, a sniped item's too (the sniper's own
--     pause lets that page be; review round 1 of PR 100), in the queue's tick and in the sniper's slot
--   * which search fits an item: one rule for every asker (FM.SearchKind, FRV-726), the sources in their order
--   * every request ends: a search without an answer, or one the client refuses, goes out once more, then the request
--     failed; an answer that comes late is taken all the same; R.searchLog keeps the last 100 searches of the requests
-- The whole path of a check, with the Buy tab and the capture of the answers: buycheck_test.lua.
-- Whether the client takes these calls as the sniper's is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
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
    H.eq(FM.SearchRequestEnded("2318").how, "answered", "its end")
    -- an answer that never comes is given up after 3 seconds, searched once more, then given up for good
    FM.SearchRequest("2589", "c")
    Tick(env, 2.9)
    H.eq(#env.sent, 2, "still waiting")
    Tick(env, 0.2)
    H.same(env.sent[3], { "search", 4234, false }, "after 3 s once more")
    Tick(env, 3.1)
    H.same(env.sent[4], { "search", 2589, false }, "after 3 s more the next goes")
    H.same({ FM.SearchRequestEnded("4234").how, FM.SearchRequestFailed("4234") }, { "silent", true }, "the first one failed")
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
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestState("2488") }, { "sent", "queued" }, "the second waits its turn")
    Answer(FM, env, 2318)
    Tick(env, 0.7)
    H.same(env.sent[2], { "sell", 2488, true }, "then the item, as a sell search with your auctions apart")
    H.eq(FM.SearchRequestWaiting(), false, "the list is empty")
end)

H.test("search queue: a lead request goes first and replaces its asker's older lead; a full list refuses more", function()
    local FM, env = Load()
    env.throttle = false
    for _, key in ipairs({ "1", "2", "3" }) do FM.SearchRequest(key, "c", "buy") end
    FM.SearchRequest("10", "c", "sell", true)
    FM.SearchRequest("20", "c", "buy", true)
    FM.SearchRequest("21", "c", "buy", true)
    FM.SearchRequest("2", "c", "buy", true)
    local keys = {}
    for i, r in ipairs(FM.searchQueue.requests) do keys[i] = r.key end
    H.eq(table.concat(keys, " "), "2 10 1 3", "the newest lead first, the older leads of buy gone, the Sell row's kept")
    FM.SearchRequestDrop("buy")
    keys = {}
    for i, r in ipairs(FM.searchQueue.requests) do keys[i] = r.key end
    H.eq(table.concat(keys, " "), "10", "Drop takes only that asker's requests")
    for i = 1, 7 do H.eq(FM.SearchRequest(tostring(100 + i), "c", "buy"), true, "room for " .. i) end
    H.eq(FM.SearchRequest("200", "c", "buy"), false, "eight wait: a plain request is refused")
    H.eq(FM.SearchRequest("300", "c", "sell", true), true, "a lead request still goes in")
    H.eq(#FM.searchQueue.requests, 8, "the last one dropped for it")
    H.eq(FM.searchQueue.requests[1].key, "300", "first")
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

H.test("search queue: never with the AH closed, in combat, for a deep scan or over Blizzard's pages", function()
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
    H.same(env.sent[2], { "sell", 2488, true }, "then the item search")
    -- the AH closes: a waiting request is dropped, nothing goes while it is closed
    FM.SearchRequest("4234", "c")
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    FM.ahOpen = false
    H.eq(FM.SearchRequest("4234", "c"), false, "no request while the AH is closed")
    Tick(env, 5)
    H.eq(#env.sent, 2, "nothing went out")
end)

H.test("search queue: a Sell request waits over any commodity Buy page, a sniped item's too (review round 1)", function()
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
    H.eq(Kind("2318", loc), "c stack waits", "its data not loaded: the next source, and the AH has not told")
    status = 1
    FM.ahOpen = false
    H.eq(Kind("2318", loc), "c stack", "the AH closed: not asked")
end)

H.test("search queue: a client that refuses the call: once more, then failed; a new check starts over", function()
    local FM, env = Load()
    local tries = 0
    env.C_AuctionHouse.SendSearchQuery = function() tries = tries + 1 error("refused") end
    FM.SearchRequest("2318", "c", "buy", true)
    H.same({ tries, FM.SearchRequestState("2318") }, { 1, "queued" }, "refused: it waits to go once more")
    Tick(env, 0.7)
    H.same({ tries, FM.SearchRequestState("2318"), FM.SearchRequestEnded("2318").how }, { 2, nil, "refused" }, "the second one too")
    H.eq(FM.SearchRequestFailed("2318"), true, "failed")
    Tick(env, 5)
    H.eq(tries, 2, "no third one by itself")
    FM.SearchRequest("2318", "c", "buy", true)
    H.eq(FM.SearchRequestFailed("2318"), false, "asked anew: the old end counts no more")
end)

H.test("search queue: an answer that comes late is taken, before and after the request ended", function()
    local FM, env = Load()
    FM.SearchRequest("2318", "c", "buy", true)
    env.throttle = false
    Tick(env, 3.1)
    H.eq(FM.SearchRequestState("2318"), "queued", "3 s without an answer: once more, when the throttle lets it")
    Answer(FM, env, 2318)
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestEnded("2318").how, #env.sent }, { nil, "answered", 1 },
        "the late answer ends it, no second search")
    env.throttle = true
    Tick(env, 1)
    FM.SearchRequest("2318", "c", "buy", true)
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.eq(FM.SearchRequestFailed("2318"), true, "two searches without an answer")
    env.clock = env.clock + 1
    FM.live = { ["2318"] = { t = env.clock, ladder = {} } }
    H.eq(FM.SearchRequestFailed("2318"), false, "any answer since: not failed any more")
end)

H.test("search queue: an asker that dropped its requests gets no second search and no end", function()
    local FM, env = Load()
    FM.SearchRequest("2318", "c", "buy", true)
    FM.SearchRequest("4234", "c", "buy")
    FM.SearchRequestDrop("buy")
    H.same({ FM.SearchRequestState("2318"), FM.SearchRequestState("4234") }, { "sent", nil }, "the one on its way stays")
    Tick(env, 3.1)
    Tick(env, 3.1)
    H.same({ #env.sent, FM.SearchRequestState("2318"), FM.SearchRequestEnded("2318") }, { 1, nil, nil }, "nothing more")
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
    H.same(FM.R().searchLog, { "10,2318,sell,c,ah,plain,rows,12,250", "10,2488,undercut,i,gear,item,rows,50+,500",
        "10,2589,buy,c,stack,plain,empty,0,400", "10,4234,buy,c,saved,plain,no answer,," }, "minute, item, asker, kind, what told it, call, end, rows, ms")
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
