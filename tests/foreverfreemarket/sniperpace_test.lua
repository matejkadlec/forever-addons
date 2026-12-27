-- ForeverFreeMarket scan/sniper/ and scan/AHTraffic.lua: the pace of the sniper's searches (FRV-715) and what its timing
-- log R.snipe.times tells of the time between two purchase attempts (FRV-716).
-- Rules:
--   * FRV-715: the next search leaves as soon as the AH is ready again after the last answer, at the earliest 0.3 s after
--     the last search (until 1.199 0.65 s); while the AH is not ready none leaves. A dropped message or the AH's error
--     IsBusy while sniping brings the 0.65 s back until the AH closes, said once in the chat; the next visit starts fresh
--   * FRV-715: never more than 100 searches in any minute (the limit in Blizzard's documentation), every caller's counted:
--     4 saved up may follow each other at the AH's pace, then one every 0.63 s, without a longer pause
--   * FRV-715: "t,p,searches,gapMs,answerMs,dropped,busy,slow" when sniping stops and after every 200 searches (as the next
--     one leaves), no line when there is nothing to tell
--   * FRV-716: "t,l,key,what,ms,prices,listed,before,bought,shadow,note,own" for every answer of an item within 60 s of the
--     sniper's purchase of it or the server's refusal, whichever came later
--   * FRV-716: an attempt's last field, "requests;events" from the end of the attempt before to its start, empty when none
--     ended in the 10 s before
--   * FRV-716: CancelCommoditiesPurchase is a request of its own kind, cancelBuy: it never counts as waiting for an answer
--     and never keeps the AH busy
-- The purchase attempts' own lines: sniper_test.lua.

local H = require("harness")
local AH = require("test_ah")
local Sn = require("ah_sniper")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/SearchQueue.lua",
    "scan/SniperQuote.lua", "scan/sniper/" }
local A, B = 2318, 4304 -- two commodities
local MORE = AH.Goods({ [B] = "Thick Leather" })
local READY, ANSWER = "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "COMMODITY_SEARCH_RESULTS_UPDATED"
local QUOTE, BOUGHT = "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED"
-- Every answer takes 0.125 s and the AH is ready 0.3125 s after it, so 0.4375 s after a message. With 16 frames a second
-- all times are exact binary fractions: the milliseconds in the log's lines are the same on every machine
local FRAME = 1 / 16
local function Always(seconds) return { seconds, seconds, seconds } end

-- The sniper at the AH with item A at 100 (and B when both). It searches by itself with `searches`, else only in w.Own.
-- w.last[event] = when it came last; frame: seconds per frame
local function World(both, searches, frame)
    local w = Sn.World(FILES, { items = MORE, searches = searches, frame = frame or FRAME, throttleWait = Always(0.3125),
        delay = { search = Always(0.125), owned = Always(0.125), quote = Always(0.125), confirm = Always(0.125) } })
    local FM, env = w.FM, w.env
    FM.SnipeSet(tostring(A), 100)
    if both then FM.SnipeSet(tostring(B), 100) end
    w.last = {}
    for _, event in ipairs({ READY, ANSWER, QUOTE, BOUGHT }) do
        FM.On(event, function() w.last[event] = env.clock end)
    end
    -- How many searches went out, by anyone, and when the nth did
    function w.Asked() return #w.Calls("SendSearchQuery") end
    function w.AskedAt(n) return w.Calls("SendSearchQuery")[n].at end
    -- Until the nth search went out, and until its answer is there
    function w.UntilAsked(n) H.eq(w.Until(function() return w.Asked() >= n end, 200), true, "search " .. n .. " leaves") end
    function w.UntilAnswered(n)
        w.UntilAsked(n)
        H.eq(w.Until(function() return (w.fired[ANSWER] or 0) >= n end, 10), true, "search " .. n .. " is answered")
    end
    -- The seconds between two searches in a row of the sniper after a rest, so that no saved up search is missing
    function w.Gap()
        w.Searches(false)
        w.Run(3)
        w.Searches(true)
        local n = w.Asked()
        w.UntilAsked(n + 2)
        return w.AskedAt(n + 2) - w.AskedAt(n + 1)
    end
    -- One search of the sniper itself with these rows listed, until its answer is there
    function w.Own(id, rows)
        w.List(id, rows)
        local n = w.Asked()
        w.Searches(true)
        w.UntilAsked(n + 1)
        w.Searches(false)
        w.UntilAnswered(n + 1)
        H.eq(w.Calls("SendSearchQuery")[n + 1].args[1].itemID, id, "the sniper searches it")
    end
    -- The clock goes on until so many seconds after the event came last
    function w.RunTo(event, seconds) w.Run(w.last[event] + seconds - env.clock) end
    -- The milliseconds from the event to the last answer, as the log writes them
    function w.Ms(event) return math.floor((w.last[ANSWER] - w.last[event]) * 1000 + 0.5) end
    -- The AH drops a message of another AddOn that came while it was busy
    function w.Drop()
        if w.Ready() then env.C_AuctionHouse.QueryOwnedAuctions() end
        w.nextDrop = true
        env.C_AuctionHouse.QueryOwnedAuctions()
    end
    -- The visit ends, and the next one begins
    function w.CloseAH()
        FM.ahOpen, w.open = false, false
        w.Fire("AUCTION_HOUSE_CLOSED")
    end
    function w.OpenAH()
        FM.ahOpen, w.open = true, true
        w.Fire("AUCTION_HOUSE_SHOW")
    end
    -- The log's lines of a kind ("a", "l", "p"), each without its time
    function w.Lines(kind)
        local out = {}
        for _, line in ipairs(FM.SnipeData().times or {}) do
            local rest = line:match("^%d+,(.*)$")
            if rest:sub(1, 2) == kind .. "," then out[#out + 1] = rest end
        end
        return out
    end
    -- The last field of the newest attempt's line
    function w.Between()
        local lines = w.Lines("a")
        return (lines[#lines]:match("([^,]*)$"))
    end
    function w.Count(text)
        local n = 0
        for _, line in ipairs(env.printed) do
            if line:find(text, 1, true) then n = n + 1 end
        end
        return n
    end
    return w
end

H.test("sniper pace: the next search leaves when the AH is ready again, not 0.65 s after the last one (FRV-715)", function()
    local w = World(false, true)
    w.UntilAnswered(1)
    w.Run(0.25)
    H.same({ w.Asked(), w.Ready() }, { 1, false }, "0.375 s after a search the AH is not ready: none")
    w.UntilAsked(2)
    H.eq(w.AskedAt(2) - w.AskedAt(1), 0.4375, "0.4375 s after it the AH is ready: the next one")
    H.eq(w.AskedAt(2), w.last[READY], "in that frame")
    w.o.throttleWait = Always(2.5)
    w.UntilAnswered(2)
    w.Run(2)
    H.eq(w.Asked(), 2, "not ready 2 s later: none, however long that is")
    -- an AH that is ready sooner than the sniper's shortest gap: the tick sends it
    w.o.delay.search, w.o.throttleWait = Always(0.0625), Always(0.0625)
    w.UntilAsked(4)
    H.eq(w.last[READY] - w.AskedAt(3), 0.125, "ready 0.125 s after a search")
    local gap = w.AskedAt(4) - w.AskedAt(3)
    H.eq(gap >= 0.3 and gap <= 0.4375, true, "none before 0.3 s, ready or not, then one: " .. gap)
    -- the AH takes messages again, but the answer does not come
    w.nextLost.search, w.o.silentFree = true, 0.5
    w.UntilAsked(5)
    w.Run(1)
    H.same({ w.Asked(), w.Ready() }, { 5, true }, "no answer yet: none")
end)

-- The searches of 5 minutes at an AH that is ready 0.4375 s after each; others: another AddOn searches every 3 s. The
-- times of every search and how many of them are another AddOn's
local function FastHours(others)
    local w = World(false, true, FRAME / 4) -- (what the frames add to a wait stays small)
    local n = 0
    for _ = 1, 100 do
        w.Run(3)
        if others then
            w.env.C_AuctionHouse.SendSearchQuery(w.env.C_AuctionHouse.MakeItemKey(B))
            n = n + 1
        end
    end
    local times = {}
    for i, call in ipairs(w.Calls("SendSearchQuery")) do times[i] = call.at end
    return times, n
end

-- The most of them in any 60 s, and the longest wait between two
local function Busiest(times)
    local most, wait, first = 0, 0, 1
    for i, t in ipairs(times) do
        while t - times[first] >= 60 do first = first + 1 end
        most = math.max(most, i - first + 1)
        if i > 1 then wait = math.max(wait, t - times[i - 1]) end
    end
    return most, wait
end

H.test("sniper pace: at most 100 searches in any minute, without a long pause (FRV-715)", function()
    local times = FastHours()
    local most, wait = Busiest(times)
    H.eq(most <= 100 and most >= 95, true, "the busiest minute: " .. most)
    H.eq(wait < 0.75, true, "the longest wait between two: " .. wait)
    H.eq(times[4] - times[1] < 1.6, true, "the first ones at the AH's pace: " .. times[4] - times[1])
    -- another AddOn searches every 3 s: its searches count too
    local all, others = FastHours(true)
    most = Busiest(all)
    H.eq(others, 100, "the other AddOn's")
    H.eq(most <= 100 and most >= 95, true, "the busiest minute with them: " .. most)
end)

H.test("sniper pace: a hit that just appeared while you scroll holds the search for 0.6 s (FRV-715)", function()
    for _, scrolls in ipairs({ true, false }) do
        local w = World(true, true)
        w.UntilAsked(3) -- A, B, A
        local catcher = w.env.ForeverMarketSnipeWheelCatcher
        if scrolls then catcher.scripts.OnMouseWheel(catcher, -1) end -- nothing to buy yet
        H.eq(#w.Started(), 0, "nothing to buy yet")
        w.List(A, { { 90, 10 } })
        w.UntilAnswered(3)
        H.eq(w.FM.SnipeItemState(tostring(A)).hit.qty, 10, "a hit")
        w.Run(0.4375)
        H.eq(w.Asked(), scrolls and 3 or 4, "0.4375 s after the hit, scrolling " .. tostring(scrolls))
        if scrolls then
            w.Run(0.125)
            H.eq(w.Asked(), 3, "0.5625 s after it: still none")
            w.Run(0.1875)
            H.eq(w.Asked(), 4, "0.75 s after it: the search")
        end
    end
end)

H.test("sniper pace: a dropped message or IsBusy brings 0.65 s back until the AH closes, said once (FRV-715)", function()
    for _, what in ipairs({ "dropped", "IsBusy" }) do
        local w = World(false, true)
        local text = "could not keep up with the sniper's searches"
        local function Object() if what == "dropped" then w.Drop() else w.ForeignError(7) end end
        local function Slow(name)
            local gap = w.Gap()
            H.eq(gap >= 0.65 and gap <= 0.8, true, what .. ", " .. name .. ": " .. gap)
        end
        w.ForeignError(3)
        H.eq(w.Gap(), 0.4375, "another error of the AH changes nothing")
        Object()
        H.eq(w.Count(text), 1, what .. ": said")
        Slow("the next search 0.65 s after the last one")
        Object()
        H.eq(w.Count(text), 1, "said once")
        -- the window closed and opened at the same visit
        w.FM.SnipeStop()
        w.FM.SnipeStart()
        Slow("the same visit: still 0.65 s")
        w.CloseAH()
        w.Drop()
        w.Run(3)
        w.OpenAH()
        H.eq(w.Gap(), 0.4375, "the AH opened again: its own pace")
        H.eq(w.Count(text), 1, "a message dropped while nothing is sniped says nothing")
        Object()
        H.eq(w.Count(text), 2, "a new visit says it again")
    end
end)

H.test("sniper pace: a line of the searches' pace when sniping stops and after 200 of them (FRV-715)", function()
    local w = World(false, true)
    w.FM.SnipeStop()
    H.same(w.Lines("p"), {}, "no search: no line")
    w.FM.SnipeStart()
    -- four searches 0.5, 0.75 and 1.25 s apart, answered after 125, 250, 375 and 250 ms
    for i, answer in ipairs({ 0.125, 0.25, 0.375, 0.25 }) do
        w.o.delay.search = Always(answer)
        w.UntilAsked(i)
        w.o.throttleWait = Always(({ 0.375, 0.5, 0.875, 0.3125 })[i])
        w.UntilAnswered(i)
    end
    w.Searches(false)
    w.ForeignError(7)
    w.Drop()
    w.Drop()
    w.Run(1)
    H.same(w.Lines("p"), {}, "nothing written while it snipes")
    w.FM.SnipeStop()
    H.same(w.Lines("p"), { "p,4,750,250,2,1,1" }, "4 searches, the medians, 2 dropped, 1 busy, the slow pace on")
    w.FM.SnipeStop()
    H.eq(#w.Lines("p"), 1, "stopped already: no second line")
    w.CloseAH()
    w.Searches(true)
    w.o.delay.search, w.o.throttleWait = Always(0.125), Always(0.5625)
    w.OpenAH()
    w.UntilAnswered(204)
    H.eq(#w.Lines("p"), 1, "200 searches: the line waits for the last answer")
    w.UntilAsked(205)
    H.eq(w.Lines("p")[2], "p,200,688,125,0,0,0", "written as the next one leaves, counted anew after the close")
    w.UntilAsked(206) -- not answered
    w.CloseAH()
    H.eq(w.Lines("p")[3], "p,2,688,125,0,0,0", "the AH closes: the rest")
end)

H.test("sniper log: the answers after a purchase tell what the AH still lists, for 60 s (FRV-716)", function()
    local w = World()
    local key = tostring(A)
    w.Own(A, { { 90, 10 }, { 95, 5 }, { 120, 7 } })
    H.same(w.Lines("l"), {}, "no purchase yet: no line")
    H.eq(w.Buy(), 15, "bought")
    -- the AH's list is behind what its server sold (seen, FRV-482)
    w.o.lag = 0.5
    local n = w.Asked()
    w.Searches(true)
    w.UntilAnswered(n + 1)
    w.Searches(false)
    w.o.lag = 0
    H.eq(w.Lines("l")[1], "l," .. key .. ",bought," .. w.Ms(BOUGHT) .. ",90/95,10/5,10/5,15,10/5,0,1",
        "all of them still listed, all taken off")
    w.Own(A, { { 95, 8 }, { 120, 7 } })
    H.eq(w.Lines("l")[2], "l," .. key .. ",bought," .. w.Ms(BOUGHT) .. ",90/95,0/8,10/5,15,0/0,0,1", "one price gone, the other new")
    w.Offer(A, 120, 7)
    H.eq(w.Lines("l")[3], "l," .. key .. ",bought," .. w.Ms(BOUGHT) .. ",90/95,0/0,10/5,15,0/0,0,0", "another caller's search")
    w.RunTo(BOUGHT, 59.5)
    w.Own(A, {})
    H.eq(w.Ms(BOUGHT) <= 60000, true, "within 60 s")
    H.eq(#w.Lines("l"), 4, w.Ms(BOUGHT) .. " ms after it")
    w.Own(A, {})
    H.eq(w.Ms(BOUGHT) > 60000, true, "later")
    H.eq(#w.Lines("l"), 4, "over 60 s: none")
end)

H.test("sniper log: the answers after a refused quote, with its note; another item's answer has none (FRV-716)", function()
    local w = World(true)
    local key = tostring(A)
    w.Offers(A, { { 90, 10 }, { 120, 50 } })
    H.eq(w.Step(), 10, "10 asked")
    w.List(A, { { 90, 4 }, { 120, 50 } }) -- 4 of the 10 are there
    H.eq(w.Quoted(), false, "their quote is not confirmed")
    H.eq(#w.Calls("CancelCommoditiesPurchase"), 1, "refused")
    w.Offers(B, {})
    H.same(w.Lines("l"), {}, "an item without a purchase or a refusal: no line")
    w.Offers(A, { { 90, 10 }, { 120, 50 } })
    H.eq(w.Lines("l")[1], "l," .. key .. ",dearer," .. w.Ms(QUOTE) .. ",90,10,10,,0,1,0", "refused a moment ago, all still listed, the note holds")
    w.RunTo(QUOTE, 21)
    w.Offers(A, { { 90, 10 }, { 120, 50 } })
    H.eq(w.Lines("l")[2], "l," .. key .. ",dearer," .. w.Ms(QUOTE) .. ",90,10,10,,0,0,0", "21 s: the note is over")
    w.FM.SnipeRemove(key)
    w.Offer(A, 90, 10)
    H.eq(#w.Lines("l"), 2, "no longer sniped: none")
    w.FM.SnipeSet(key, 100)
    w.RunTo(QUOTE, 60)
    w.Offer(A, 90, 10)
    H.eq(#w.Lines("l"), 2, "over 60 s: none")
end)

H.test("sniper log: an attempt names what went on since the one before, for 10 s (FRV-716)", function()
    local w = World(true)
    -- one wheel step for an item's hit, until the server sold it: nothing goes on after that
    local function Bought(id)
        H.eq(w.Step(tostring(id)) > 0 and w.Quoted(), true, "confirmed")
        local n = #w.bought
        H.eq(w.Until(function() return #w.bought > n end, 10), true, "bought")
        return #w.Started()
    end
    w.Offers(A, { { 90, 10 }, { 120, 50 } })
    w.Step()
    w.List(A, { { 90, 4 }, { 120, 50 } })
    H.eq(w.Quoted(), false, "refused: cancelled")
    H.eq(w.Between(), "", "the first attempt: none before it")
    H.eq(w.Lines("a")[1]:find(",buy:1,,$") ~= nil, true, "its own requests end before its cancel: " .. w.Lines("a")[1])
    w.Run(0.5)
    w.Offer(B, 91, 20) -- another AddOn's search
    H.eq(Bought(A), 2, "the second")
    H.eq(w.Between(), "search:1/cancelBuy:1;r0/y313/s500/r625/y938", "the cancel, what the AH said, another AddOn's search")
    H.eq(Bought(B), 3, "the third")
    H.eq(w.Between(), ";r0", "right after it: nothing went on but the end of the purchase's own answer")
    w.Offer(A, 92, 20)
    w.RunTo(BOUGHT, 9.875)
    H.eq(Bought(A), 4, "the fourth")
    H.eq(w.Between(), "search:1;r0/y313/s313/r438/y750", "9.875 s after it: named")
    w.Offer(B, 93, 20)
    w.RunTo(BOUGHT, 10.125)
    H.eq(Bought(B), 5, "the fifth")
    H.eq(w.Between(), "", "over 10 s: empty, whatever went on")
end)

H.test("AH traffic: a purchase's cancel is a request of its own kind and never keeps the AH busy (FRV-716)", function()
    local w = World()
    local FM, ah = w.FM, w.env.C_AuctionHouse
    H.eq(FM.AHBusyReason(), nil, "free")
    local mark = FM.AHTrafficMark()
    ah.CancelCommoditiesPurchase()
    H.same({ FM.AHTrafficCount("cancelBuy"), FM.AHTrafficCount("cancel"), FM.AHTrafficRequests(mark) }, { 1, 0, "cancelBuy:1" },
        "counted, not as an auction's cancel")
    H.eq(FM.AHTrafficLast(), "cancelBuy", "the last request")
    H.eq(FM.AHBusyReason(), nil, "in the same frame the AH is free: nothing is waited for")
    w.Run(0.5)
    H.eq(FM.AHBusyReason(), nil, "and 0.5 s later")
    H.eq(FM.AHTrafficRecent(), "cancelBuy 0.5s", "no answer is missed in the deep scan's log")
    -- it hides no other request's second
    w.Search(A)
    ah.CancelCommoditiesPurchase()
    H.eq(FM.AHBusyReason(), "a request went out a moment ago", "a search's quiet second as before")
    local to = FM.AHTrafficMark()
    ah.SendSearchQuery(ah.MakeItemKey(A))
    H.eq(FM.AHTrafficRequests(mark, to), "search:1/cancelBuy:2", "the requests between two marks")
end)
