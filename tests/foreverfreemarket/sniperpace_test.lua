-- ForeverFreeMarket scan/Sniper.lua and scan/AHTraffic.lua: the pace of the sniper's searches (FRV-715) and what its timing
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

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/SearchQueue.lua",
    "scan/SniperQuote.lua", "scan/Sniper.lua" }
local A, B = 2318, 4304 -- two commodities
local DROPPED, READY = "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY"

-- The sniper at the AH with item A at 100 (and B when both), its ticker by hand. w.Tick(seconds): that much later one
-- tick; w.Answer(id, rows): the answer to a search, rows { unit, qty } of others; w.asked the items searched
local function World(both)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().snipeRequireUnits = false
    env.clock = 1795100000
    env.C_DateAndTime = { GetSecondsUntilDailyReset = function() return 12 * 3600 end }
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.InCombatLockdown = function() return false end
    env.SetOverrideBindingClick = function() end
    env.ClearOverrideBindings = function() end
    env.GetMoney = function() return 1000000 end
    env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
    local w = { FM = FM, env = env, asked = {}, results = {}, ready = true, started = {}, cancelled = 0 }
    env.C_Timer.NewTicker = function(_, fn)
        w.tick = fn
        return { Cancel = function() end }
    end
    env.C_AuctionHouse = {
        MakeItemKey = function(id) return { itemID = id } end,
        SendSearchQuery = function(itemKey) w.asked[#w.asked + 1] = itemKey.itemID end,
        IsThrottledMessageSystemReady = function() return w.ready end,
        GetNumCommoditySearchResults = function(id) return #(w.results[id] or {}) end,
        GetCommoditySearchResultInfo = function(id, i) return w.results[id][i] end,
        StartCommoditiesPurchase = function(id, qty) w.started[#w.started + 1] = { id, qty } end,
        ConfirmCommoditiesPurchase = function() end,
        CancelCommoditiesPurchase = function() w.cancelled = w.cancelled + 1 end,
    }
    FM.HookAHTraffic()
    FM.ahOpen = true
    FM.snipeWindowShown = true
    FM.SnipeStart()
    FM.SnipeSet(tostring(A), 100)
    if both then FM.SnipeSet(tostring(B), 100) end
    function w.Wait(seconds) env.clock = env.clock + seconds end
    function w.Tick(seconds)
        w.Wait(seconds or 0)
        w.tick()
        return #w.asked
    end
    function w.Answer(id, rows)
        local list = {}
        for i, row in ipairs(rows or {}) do list[i] = { unitPrice = row[1], quantity = row[2], numOwnerItems = 0 } end
        w.results[id] = list
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    end
    -- One search of the sniper and its answer, seconds after the last thing
    function w.Search(id, rows, seconds)
        local n = #w.asked
        w.Tick(seconds or 1)
        H.eq(#w.asked, n + 1, "a search leaves")
        w.Answer(id, rows)
    end
    -- One wheel step, the server's quote (total copper for what it asked) and, when it is confirmed, the purchase
    function w.Buy(total)
        FM.SnipeBuyClick()
        local qty = w.started[#w.started][2]
        env.FireEvent("COMMODITY_PRICE_UPDATED", math.floor(total / qty), total)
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
    function w.Said(text)
        local n = 0
        for _, line in ipairs(env.printed) do
            if line:find(text, 1, true) then n = n + 1 end
        end
        return n
    end
    return w
end

H.test("sniper pace: the next search leaves when the AH is ready again, not 0.65 s after the last one (FRV-715)", function()
    local w = World()
    H.eq(w.Tick(1), 1, "a search")
    w.ready = false
    w.Wait(0.15)
    w.Answer(A)
    H.eq(w.Tick(0.2), 1, "0.35 s after it the AH is not ready: none")
    w.Wait(0.1)
    w.ready = true
    w.env.FireEvent(READY)
    H.eq(#w.asked, 2, "0.45 s after it the AH is ready: the next one, in that frame")
    w.ready = false
    w.Wait(0.15)
    w.Answer(A)
    H.eq(w.Tick(2), 2, "not ready 2 s later: none, however long that is")
    w.ready = true
    H.eq(w.Tick(0.1), 3, "ready: the tick sends it too")
    w.Answer(A)
    H.eq(w.Tick(0.2), 3, "0.2 s after a search none goes, ready or not")
    H.eq(w.Tick(0.11), 4, "0.31 s after it one does")
    H.eq(w.Tick(1), 4, "no answer yet: none")
end)

-- The searches of 5 minutes at an AH that is ready 0.46 s after each of the sniper's; otherEvery: another AddOn's search
-- every so many ticks. The times of every search and how many of them are another AddOn's
local function FastHours(otherEvery)
    local w = World()
    local times, others, last = {}, 0, nil
    for i = 1, 3000 do
        local n = #w.asked
        w.Tick(0.1)
        if #w.asked > n then
            last = w.env.clock
            times[#times + 1] = last
            w.Answer(A)
        end
        if otherEvery and i % otherEvery == 0 then
            w.env.C_AuctionHouse.SendSearchQuery({ itemID = B })
            times[#times + 1], others = w.env.clock, others + 1
        end
        w.ready = not last or w.env.clock - last >= 0.36 -- at the next tick
    end
    return times, others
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
    local all, others = FastHours(30)
    most = Busiest(all)
    H.eq(others, 100, "the other AddOn's")
    H.eq(most <= 100 and most >= 95, true, "the busiest minute with them: " .. most)
end)

H.test("sniper pace: a hit that just appeared while you scroll holds the search for 0.6 s (FRV-715)", function()
    for _, scrolls in ipairs({ true, false }) do
        local w = World(true)
        w.Search(A, {})
        w.Search(B, {})
        local catcher = w.env.ForeverMarketSnipeWheelCatcher
        w.Wait(1)
        if scrolls then catcher.scripts.OnMouseWheel(catcher, -1) end -- nothing to buy yet
        w.Tick()
        w.Answer(A, { { 90, 10 } })
        local n = #w.asked
        H.eq(w.Tick(0.45) - n, scrolls and 0 or 1, "0.45 s after the hit, scrolling " .. tostring(scrolls))
        if scrolls then
            H.eq(w.Tick(0.1), n, "0.55 s after it: still none")
            H.eq(w.Tick(0.06), n + 1, "0.61 s after it: the search")
        end
    end
end)

H.test("sniper pace: a dropped message or IsBusy brings 0.65 s back until the AH closes, said once (FRV-715)", function()
    for _, event in ipairs({ { DROPPED }, { "AUCTION_HOUSE_SHOW_ERROR", 7 } }) do
        local w = World()
        local text = "could not keep up with the sniper's searches"
        w.env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 3)
        w.Search(A)
        H.eq(w.Tick(0.4), 2, "another error of the AH changes nothing")
        w.Answer(A)
        w.env.FireEvent(unpack(event))
        H.eq(w.Said(text), 1, event[1] .. ": said")
        H.eq(w.Tick(0.4), 2, "0.4 s after the search: none now")
        H.eq(w.Tick(0.27), 3, "0.67 s after it: the next")
        w.Answer(A)
        w.env.FireEvent(unpack(event))
        H.eq(w.Said(text), 1, "said once")
        -- the window closed and opened at the same visit
        w.FM.SnipeStop()
        w.FM.SnipeStart()
        w.Search(A)
        H.eq(w.Tick(0.4), 4, "the same visit: still 0.65 s")
        w.FM.ahOpen = false
        w.env.FireEvent("AUCTION_HOUSE_CLOSED")
        w.env.FireEvent(DROPPED)
        w.FM.ahOpen = true
        w.env.FireEvent("AUCTION_HOUSE_SHOW")
        w.Search(A)
        H.eq(w.Tick(0.4), 6, "the AH opened again: its own pace")
        H.eq(w.Said(text), 1, "a message dropped while nothing is sniped says nothing")
        w.env.FireEvent(unpack(event))
        H.eq(w.Said(text), 2, "a new visit says it again")
    end
end)

H.test("sniper pace: a line of the searches' pace when sniping stops and after 200 of them (FRV-715)", function()
    local w = World()
    w.FM.SnipeStop()
    H.same(w.Lines("p"), {}, "no search: no line")
    w.FM.SnipeStart()
    -- four searches 0.4, 0.5 and 1.2 s apart, answered after 100, 200, 300 and 150 ms
    for i, wait in ipairs({ 1, 0.3, 0.3, 0.9 }) do
        w.Tick(wait)
        w.Wait(({ 0.1, 0.2, 0.3, 0.15 })[i])
        w.Answer(A)
    end
    w.env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 7)
    w.env.FireEvent(DROPPED)
    w.env.FireEvent(DROPPED)
    H.same(w.Lines("p"), {}, "nothing written while it snipes")
    w.FM.SnipeStop()
    H.same(w.Lines("p"), { "p,4,500,175,2,1,1" }, "4 searches, the medians, 2 dropped, 1 busy, the slow pace on")
    w.FM.SnipeStop()
    H.eq(#w.Lines("p"), 1, "stopped already: no second line")
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    w.env.FireEvent("AUCTION_HOUSE_SHOW")
    for _ = 1, 200 do w.Search(A, nil, 0.64) end
    H.eq(#w.Lines("p"), 1, "200 searches: the line waits for the last answer")
    w.Search(A, nil, 0.64)
    H.eq(w.Lines("p")[2], "p,200,640,0,0,0,0", "written as the next one leaves, counted anew after the close")
    w.Tick(0.64) -- not answered
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(w.Lines("p")[3], "p,2,640,0,0,0,0", "the AH closes: the rest")
end)

H.test("sniper log: the answers after a purchase tell what the AH still lists, for 60 s (FRV-716)", function()
    local w = World()
    local key = tostring(A)
    w.Search(A, { { 90, 10 }, { 95, 5 }, { 120, 7 } })
    H.same(w.Lines("l"), {}, "no purchase yet: no line")
    w.Buy(10 * 90 + 5 * 95)
    w.env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    w.Search(A, { { 90, 10 }, { 95, 5 }, { 120, 7 } }, 0.5)
    H.eq(w.Lines("l")[1], "l," .. key .. ",bought,500,90/95,10/5,10/5,15,10/5,0,1", "all of them still listed, all taken off")
    w.Search(A, { { 95, 8 }, { 120, 7 } })
    H.eq(w.Lines("l")[2], "l," .. key .. ",bought,1500,90/95,0/8,10/5,15,0/0,0,1", "one price gone, the other new")
    w.Answer(A, { { 120, 7 } })
    H.eq(w.Lines("l")[3], "l," .. key .. ",bought,1500,90/95,0/0,10/5,15,0/0,0,0", "another caller's search")
    w.Search(A, {}, 58.4)
    H.eq(#w.Lines("l"), 4, "59.9 s after it")
    w.Search(A, {}, 0.4)
    H.eq(#w.Lines("l"), 4, "over 60 s: none")
end)

H.test("sniper log: the answers after a refused quote, with its note; another item's answer has none (FRV-716)", function()
    local w = World(true)
    local key = tostring(A)
    w.Search(A, { { 90, 10 }, { 120, 50 } })
    w.Search(B, {})
    w.Buy(4 * 90 + 6 * 120) -- 4 of the 10 are there
    H.eq(w.cancelled, 1, "refused")
    w.Wait(1)
    w.Answer(B, {})
    H.same(w.Lines("l"), {}, "an item without a purchase or a refusal: no line")
    w.Answer(A, { { 90, 10 }, { 120, 50 } })
    H.eq(w.Lines("l")[1], "l," .. key .. ",dearer,1000,90,10,10,,0,1,0", "refused 1 s ago, all still listed, the note holds")
    w.Wait(20)
    w.Answer(A, { { 90, 10 }, { 120, 50 } })
    H.eq(w.Lines("l")[2], "l," .. key .. ",dearer,21000,90,10,10,,0,0,0", "21 s: the note is over")
    w.FM.SnipeRemove(key)
    w.Answer(A, { { 90, 10 } })
    H.eq(#w.Lines("l"), 2, "no longer sniped: none")
    w.FM.SnipeSet(key, 100)
    w.Wait(40)
    w.Answer(A, { { 90, 10 } })
    H.eq(#w.Lines("l"), 2, "over 60 s: none")
end)

H.test("sniper log: an attempt names what went on since the one before, for 10 s (FRV-716)", function()
    local w = World()
    -- an answer with units at this price, more than the note of the refused quote leaves out, and their purchase
    local function Bought(unit)
        w.Answer(A, { { unit, 20 } })
        w.FM.SnipeBuyClick()
        w.env.FireEvent("COMMODITY_PRICE_UPDATED", unit, unit * w.started[#w.started][2])
        w.env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        return #w.started
    end
    w.Search(A, { { 90, 10 }, { 120, 50 } })
    w.Buy(4 * 90 + 6 * 120) -- refused: cancelled
    H.eq(w.Between(), "", "the first attempt: none before it")
    H.eq(w.Lines("a")[1]:find(",buy:1,,$") ~= nil, true, "its own requests end before its cancel: " .. w.Lines("a")[1])
    w.Wait(0.101)
    w.env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
    w.Wait(0.2)
    w.env.C_AuctionHouse.SendSearchQuery({ itemID = B }) -- another AddOn's
    w.Buy(4 * 90)
    w.env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.eq(w.Between(), "search:1/cancelBuy:1;r101", "the cancel, what it got, another AddOn's search")
    H.eq(Bought(91), 3, "the third")
    H.eq(w.Between(), ";", "right after it: nothing went on")
    w.Wait(9.9)
    H.eq(Bought(92), 4, "the fourth")
    H.eq(w.Between(), ";", "9.9 s after it: named")
    w.Wait(10.1)
    w.env.C_AuctionHouse.SendSearchQuery({ itemID = B })
    H.eq(Bought(93), 5, "the fifth")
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
    w.Wait(0.5)
    H.eq(FM.AHBusyReason(), nil, "and 0.5 s later")
    H.eq(FM.AHTrafficRecent(), "cancelBuy 0.5s", "no answer is missed in the deep scan's log")
    -- it hides no other request's second
    ah.SendSearchQuery({ itemID = A })
    w.Answer(A, {})
    ah.CancelCommoditiesPurchase()
    H.eq(FM.AHBusyReason(), "a request went out a moment ago", "a search's quiet second as before")
    local to = FM.AHTrafficMark()
    ah.SendSearchQuery({ itemID = A })
    H.eq(FM.AHTrafficRequests(mark, to), "search:1/cancelBuy:2", "the requests between two marks")
end)
