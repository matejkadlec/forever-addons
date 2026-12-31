-- ForeverFreeMarket scan/SearchTaken.lua: a search of the queue the client ignores, and one whose item it has not loaded
-- (FRV-1267), at the test Auction House (tests/lib/test_ah.lua). The whole AddOn; a watched item: buycheck_test.lua.
-- Rules:
--   * a search the client ignores (no throttle event in the frame of its call: w.nextMute, w.o.mute) goes out again 0.3 s later,
--     in its place in the list, up to three times in all; it is no try of its request, takes no place in the AddOn's count of
--     searches a minute, and waits for no answer. After the third the request ends as "ignored", which the tabs treat as no answer
--   * a search waits for its item's data and key info, at most 1 s, and goes as soon as they came; others go meanwhile
--   * R.searchLog: a line per ignored search, "again" while it goes out once more, "ignored" for the last one
--   * also when the client ignores everything, or a part, fewer than 100 calls a minute go out

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")

local SWORD, CLOTH, LEATHER, SILK = 2488, 2589, 2318, 4306
local NOT_ANSWERED = "The AH did not answer the check of this item. Refresh tries again."

-- At the AH, quiet: nothing of the AddOn's own asks. items: more goods; options: the test AH's
local function World(options, items)
    local o = { seed = 1267, frame = 0.05, itemData = 1, settings = { undercutOnOpen = false }, items = {} }
    for k, v in pairs(options or {}) do o[k] = v end
    o.items[SILK] = AH.Goods({ [1] = "Silk Cloth" })[1]
    local w = AH.New(o)
    w.env.IsShiftKeyDown = function() return false end
    w.List(SWORD, { { 500, 1 }, { 520, 1 } })
    w.List(CLOTH, { { 90, 40 } })
    w.List(LEATHER, { { 205, 100 } })
    w.List(SILK, { { 300, 10 } })
    function w.Start(page)
        w.Open(page)
        w.Run(4)
        w.Settle()
        w.from, w.log = #w.calls, #(w.FM.R().searchLog or {})
    end
    -- The searches since then: { at = when, item }, and the ends of their lines in R.searchLog
    function w.Sent()
        local out = {}
        for i = w.from + 1, #w.calls do
            local call = w.calls[i]
            if call.name == "SendSearchQuery" or call.name == "SendSellSearchQuery" then
                out[#out + 1] = { at = call.at, item = call.args[1].itemID }
            end
        end
        return out
    end
    function w.Ends()
        local out, log = {}, w.FM.R().searchLog or {}
        for i = w.log + 1, #log do out[#out + 1] = w.FM.Split(log[i], ",")[7] end
        return table.concat(out, ", ")
    end
    function w.Ended(item, who)
        local e = w.FM.SearchRequestEnded(tostring(item), who)
        return e and e.how
    end
    return w
end

-- Seconds between the searches a and b, to a frame
local function Between(sent, a, b) return sent[b].at - sent[a].at end

H.test("an ignored search is sent again within a second and its answer shown, whoever asked", function()
    for _, who in ipairs({ "buy", "sell", "undercut", "flips", "upgrade" }) do
        for item, kind in pairs({ [CLOTH] = "c", [SWORD] = "i" }) do
            local w = World()
            w.Start()
            local FM, what = w.FM, who .. " " .. item
            w.nextMute.search = true
            FM.SearchRequest(tostring(item), kind, who, who == "buy" or who == "sell" or who == "upgrade")
            H.eq(#w.Sent(), 1, what .. ": out at once")
            H.eq(FM.SearchRequestState(tostring(item), who), "queued", what .. ": nothing is on its way")
            H.eq(w.Until(function() return w.Ended(item, who) ~= nil end, 1.5), true, what .. ": over")
            local sent = w.Sent()
            H.same({ #sent, w.Ended(item, who), w.Ends() }, { 2, "answered", "again, rows" }, what)
            H.eq(Between(sent, 1, 2) < 0.41 and Between(sent, 1, 2) > 0.29, true, what .. ": 0.3 s later, " .. Between(sent, 1, 2))
            H.eq(FM.LiveAnswer(tostring(item), nil, 0) ~= nil, true, what .. ": live")
        end
    end
end)

H.test("three ignored in a row end the request as ignored, at once; the next check starts anew", function()
    local w = World()
    w.Start()
    local FM, key = w.FM, tostring(CLOTH)
    w.o.mute.search = 1
    FM.SearchRequest(key, "c", "buy", true)
    w.Run(0.8)
    H.same({ #w.Sent(), w.Ended(CLOTH, "buy"), w.Ends() }, { 3, "ignored", "again, again, ignored" }, "over in 0.8 s")
    H.eq(FM.SearchRequestFailed(key, "buy"), true, "no answer, for the tabs")
    w.Run(10)
    H.eq(#w.Sent(), 3, "and no more of it")
    w.o.mute.search = 0
    FM.SearchRequest(key, "c", "buy", true)
    w.Run(2)
    H.same({ #w.Sent(), w.Ended(CLOTH, "buy"), FM.SearchRequestFailed(key, "buy") }, { 4, "answered", false }, "asked again: answered")
    -- one that is ignored is none of the two searches a request without an answer has
    w = World()
    w.Start()
    w.nextLost.search = true
    w.FM.SearchRequest(key, "c", "buy", true)
    w.Run(1)
    w.nextMute.search = true
    w.Run(8)
    H.same({ w.Ends(), w.Ended(CLOTH, "buy") }, { "no answer, again, rows", "answered" }, "lost, ignored, answered")
end)

H.test("an ignored search takes no place in the count of searches a minute, and keeps its place in the list", function()
    local w = World()
    w.Start()
    local FM, Q = w.FM, w.FM.searchQueue
    w.Run(5)
    w.nextMute.search = true
    local credit, at = Q.credit, Q.creditAt
    FM.SearchRequest(tostring(CLOTH), "c", "buy")
    FM.SearchRequest(tostring(LEATHER), "c", "buy")
    H.same({ #w.Sent(), Q.credit, Q.creditAt, Q.waiting }, { 1, credit, at, nil }, "as if it had not gone out")
    w.Until(function() return #w.Sent() >= 3 end, 5)
    local sent = w.Sent()
    H.same({ sent[1].item, sent[2].item, sent[3].item }, { CLOTH, CLOTH, LEATHER }, "the other one waits for it")
    H.eq(Q.creditAt > at, true, "those the client took count")
    -- its answer's time: a purchase after an ignored search and before the next one is in the answer
    H.eq(FM.SearchSentAt({ itemID = CLOTH }), sent[2].at, "the answer is the second one's")
end)

H.test("a search waits for its item, at most a second", function()
    for item, kind in pairs({ [CLOTH] = "c", [SWORD] = "i" }) do
        -- it comes 0.4 s after it was asked for: the search goes with it
        local w = World({ itemData = 0.4 })
        w.Start()
        local FM, key = w.FM, tostring(item)
        w.notLoaded[item] = true
        local from = w.env.clock
        FM.SearchRequest(key, kind, "buy", true)
        H.eq(#w.Sent(), 0, key .. ": it waits")
        H.same({ FM.SearchRequestState(key, "buy"), FM.SearchRequestText(key, "buy") }, { "loading", "Loading the item's data..." }, key .. ": and says so")
        w.Run(2)
        local at = w.Sent()[1].at - from
        H.same({ #w.Sent(), w.Ends() }, { 1, "rows" }, key .. ": answered")
        H.eq(at > 0.39 and at < 0.51, true, key .. ": with the item, after " .. at .. " s")
        -- it never comes: out after a second, others before it
        w = World()
        w.Start()
        FM = w.FM
        w.notLoaded[item] = "never"
        from = w.env.clock
        FM.SearchRequest(key, kind, "buy")
        FM.SearchRequest(tostring(LEATHER), "c", "buy")
        w.Run(0.9)
        H.same({ #w.Sent(), w.Sent()[1].item }, { 1, LEATHER }, key .. ": the other one goes meanwhile")
        w.Until(function() return #w.Sent() == 2 end, 3)
        at = w.Sent()[2].at - from
        H.eq(at > 0.99 and at < 2, true, key .. ": it goes all the same, after " .. at .. " s")
        w = World()
        w.Start()
        w.notLoaded[item] = "never"
        from = w.env.clock
        w.FM.SearchRequest(key, kind, "buy", true)
        w.Until(function() return #w.Sent() == 1 end, 3)
        at = w.Sent()[1].at - from
        H.eq(at > 0.99 and at < 1.16, true, key .. ": alone after one second: " .. at)
    end
end)

H.test("the client's events of other items start nothing", function()
    local w = World()
    w.Start()
    w.notLoaded[CLOTH] = "never"
    w.FM.SearchRequest(tostring(CLOTH), "c", "buy", true)
    local ticks, held = 0, w.FM.SearchHeld
    w.FM.SearchHeld = function(...)
        ticks = ticks + 1
        return held(...)
    end
    for i = 1, 690 do w.Fire("GET_ITEM_INFO_RECEIVED", 100000 + i, true) end
    H.eq(ticks, 0, "a frame of a deep scan's items")
    w.Fire("GET_ITEM_INFO_RECEIVED", CLOTH, true)
    H.eq(ticks, 0, "never inside the event")
    w.Run(0.05)
    H.eq(ticks, 1, "its own item is looked at right after it")
end)

H.test("the client loads the item in the very call that asks for it: one search at a time, and every request ends", function()
    for _, noKey in ipairs({ false, true }) do -- (noKey: what the AH shows of the item does not come with its data)
        local w = World()
        w.Start()
        local FM, items = w.FM, { CLOTH, SWORD, SILK }
        w.env.C_Item.RequestLoadItemDataByID = function(id)
            w.notLoaded[id] = nil
            w.Fire("ITEM_DATA_LOAD_RESULT", id, true)
        end
        FM.SearchRequest(tostring(LEATHER), "c", "buy")
        w.unnamed = noKey
        for _, id in ipairs(items) do
            w.notLoaded[id] = true
            FM.SearchRequest(tostring(id), id == SWORD and "i" or "c", "buy")
        end
        w.Run(20)
        local sent = w.Sent()
        for i = 2, #sent do H.eq(Between(sent, i - 1, i) > 0.1, true, "one at a time: " .. i) end
        H.eq(#sent, 4, "each searched once")
        for _, id in ipairs(items) do H.eq(w.Ended(id, "buy"), "answered", id .. ": over") end
    end
end)

H.test("an item that came while its request stood in the list and is gone again at its turn is waited for", function()
    local w = World({ itemData = 0.4 })
    w.Start()
    w.nextLost.search = true
    w.FM.SearchRequest(tostring(LEATHER), "c", "buy", true) -- (no answer: 3 s)
    w.notLoaded[CLOTH] = true
    w.FM.SearchRequest(tostring(CLOTH), nil, "buy")
    w.Run(1.5)
    H.eq(w.notLoaded[CLOTH], nil, "(it came)")
    w.notLoaded[CLOTH] = true
    H.eq(w.Until(function() local sent = w.Sent() return sent[#sent].item == CLOTH end, 12), true, "searched")
    H.eq(w.notLoaded[CLOTH], nil, "with the item")
end)

H.test("the tabs: Buying and Selling show the answer of the second search, and say what they say without an answer after three", function()
    local w = World()
    w.Start("buy")
    local FM = w.FM
    local function Buy(item)
        H.eq(FM.BuyShowSelection("List", { { key = tostring(item), need = 1, upTo = 600 } }), true, "(shown)")
    end
    w.nextMute.search = true
    Buy(CLOTH)
    w.Run(2)
    FM.BuyUpdateBar()
    H.same({ #w.Sent(), Sc.Buy(w).enabled }, { 2, true }, "Buying: Buy is on")
    w.o.mute.search = 1
    Buy(LEATHER)
    w.Run(2)
    FM.BuyUpdateBar()
    H.eq(w.Plain(FM.AHPageView("buy").frame.buyBar.line:GetText()), NOT_ANSWERED, "Buying: no answer")
    w = World()
    w.Give(LEATHER, 40)
    w.Start("sell")
    w.Search(CLOTH) -- (the AH's throttle was heard of: before that nothing can be told of a call, FM.AHCallTaken)
    w.Settle()
    w.from = #w.calls
    w.nextMute.search = true
    w.FM.SellSelect(tostring(LEATHER))
    w.Run(1.5)
    H.same({ #w.Sent(), Sc.Sell(w).enabled }, { 2, true }, "Selling: Post is on")
end)

H.test("Cancelling: an Undercut scan whose searches are ignored goes on through its list", function()
    local w = World()
    for i, item in ipairs({ SWORD, CLOTH, LEATHER }) do w.MyAuction(9100 + i, item == SWORD and 50000 or 900, 1, item) end
    w.Start("auctions")
    w.nextMute.search = true
    w.Click(Sc.ScanButton(w), "Undercut scan")
    H.eq(w.Until(function() return w.Ends():match("^again, rows") ~= nil end, 5), true, "the first one went out again: " .. w.Ends())
end)

-- The most calls of the search functions in any minute, and the most of those the client took
local function MostAMinute(w)
    local sent, most = w.Sent(), 0
    for i = 1, #sent do
        local n = 0
        for j = i, #sent do
            if sent[j].at - sent[i].at < 60 then n = n + 1 end
        end
        most = math.max(most, n)
    end
    return most
end

H.test("fewer than 100 searches a minute, also from a client that ignores all or many of them", function()
    for _, chance in ipairs({ 1, 0.7, 0.4 }) do
        local items = {}
        for i = 1, 9 do items[8000 + i] = AH.Goods({ [1] = "Good " .. i })[1] end
        local w = World({ items = items })
        for id in pairs(items) do w.List(id, { { 90, 40 } }) end
        w.Start()
        w.o.mute.search = chance
        for _ = 1, 260 do -- (130 s: the list is always full)
            for id in pairs(items) do
                if not w.FM.SearchRequestState(tostring(id), "buy") then w.FM.SearchRequest(tostring(id), "c", "buy") end
            end
            w.Run(0.5)
        end
        local most = MostAMinute(w)
        H.eq(most < 100 and most > 20, true, "ignored " .. chance .. ": " .. most .. " calls in a minute")
    end
end)
