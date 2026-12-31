-- ForeverFreeMarket's logs of clicks and searches (FRV-1266): what the client had loaded at each, the whole AddOn at the test
-- Auction House (tests/lib/test_ah.lua). The deep scan's own fields: deepscan_test.lua.
-- Rules:
--   * R.buyLog: each purchase and bid ends with cached, keyinfo, named, updates, asked, read right before the call
--   * R.searchLog: each search ends with cached, keyinfo, updates, read as it went out, also one without an answer
--   * R.clickLog: a post (p), a cancel (x) and a PlaceBid another window made (o), the last 100
--   * "updates" are those of the deep scan's list in the last second, "asked" the items asked for in the last 10 s
--   * lines of before have none of these fields and stay as they are; the logs keep their sizes

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")

local SWORD, CLOTH, LEATHER = 2488, 2589, 2318

local function World(options)
    local o = { seed = 1266, frame = 0.1, itemData = 1, settings = { undercutOnOpen = false } }
    for k, v in pairs(options or {}) do o[k] = v end
    local w = AH.New(o)
    w.env.IsShiftKeyDown = function() return false end
    w.List(SWORD, { { 500, 1, id = 11, bid = 400 }, { 520, 1, id = 12 } })
    w.List(CLOTH, { { 90, 40 } })
    function w.Last(log)
        local lines = w.FM.R()[log]
        return lines and lines[#lines]
    end
    -- the last n fields of the newest line
    function w.Ends(log, n)
        local f = w.FM.Split(w.Last(log), ",")
        return table.concat(f, ",", #f - n + 1), #f
    end
    function w.Show(item)
        H.eq(w.FM.BuyShowSelection("List", { { key = tostring(item), need = item == CLOTH and 5 or 1, upTo = 600 } }), true, "(shown)")
        w.Run(2)
        w.FM.BuyUpdateBar()
    end
    function w.Answered() H.eq(w.Until(function() return w.FM.PurchasePending() == nil end, 5), true, "(answered)") end
    return w
end

H.test("buy log: a purchase, a bid and a commodity end with what the client had loaded right before the call", function()
    local w = World()
    w.Open("buy")
    w.Run(12) -- (what the login asked for is over)
    w.Show(SWORD)
    w.Run(11) -- (what the search asked for is over too)
    local bar = w.FM.AHPageView("buy").frame.buyBar
    w.FM.BuyLineClick(w.FM.buyState.lines[1])
    w.Run(0.6)
    w.Click(bar.bid, "Bid")
    w.Answered()
    local ends, n = w.Ends("buyLog", 5)
    H.same({ ends, n, w.FM.Split(w.Last("buyLog"), ",")[2] }, { "1,1,1,0,0", 19, "b" }, w.Last("buyLog"))
    w.Run(1)
    -- the list's updates of the last second and the items asked for in the last ten
    w.FullAgain(3, 0.2)
    w.FM.LoadItemData(LEATHER)
    w.FM.LoadItemData(CLOTH)
    w.Run(0.7)
    w.Click(bar.buy, "Buy")
    w.Answered()
    ends, n = w.Ends("buyLog", 5)
    H.same({ ends, n }, { "1,1,1,3,2", 18 }, w.Last("buyLog"))
    -- a commodity
    w = World()
    w.Open("buy")
    w.Run(12)
    w.Show(CLOTH)
    w.Click(w.FM.AHPageView("buy").frame.buyBar.buy, "Buy")
    w.Answered()
    ends, n = w.Ends("buyLog", 5)
    H.same({ ends:match("^1,1,,0,"), n, w.FM.Split(w.Last("buyLog"), ",")[2] }, { "1,1,,0,", 16, "c" }, w.Last("buyLog"))
end)

H.test("buy log: an item the client has not loaded; one it does not tell leaves the fields empty", function()
    local w = World()
    w.Open("buy")
    w.Show(SWORD)
    w.notLoaded[SWORD] = "never"
    w.Run(4) -- (Buy waited its 3 s)
    w.Click(w.FM.AHPageView("buy").frame.buyBar.buy, "Buy")
    w.Answered()
    H.eq(w.Ends("buyLog", 5):sub(1, 1), "0", w.Last("buyLog"))
    H.eq(w.FM.ItemReadings(nil, nil, nil):match("^,"), ",", "no item: nothing told")
end)

H.test("the counters: updates over a second, items asked for over ten", function()
    local w = World()
    w.Open("buy")
    w.Run(12)
    local function Now()
        local f = w.FM.Split(w.FM.ItemReadings(SWORD), ",")
        return tonumber(f[4]), tonumber(f[5])
    end
    H.same({ Now() }, { 0, 0 }, "quiet")
    w.FullAgain(4, 0.1)
    for _ = 1, 3 do w.FM.LoadItemData(CLOTH) end
    w.Run(0.5)
    H.same({ Now() }, { 4, 3 }, "counted")
    w.Run(1.2)
    H.same({ Now() }, { 0, 3 }, "a second later the updates are over")
    w.Run(9)
    H.same({ Now() }, { 0, 0 }, "after ten seconds the items too")
end)

H.test("search log: each search has what was loaded as it went out, also one without an answer", function()
    local w = World()
    w.Open("buy")
    w.Run(2)
    w.Show(SWORD)
    local ends, n = w.Ends("searchLog", 3)
    H.same({ ends, n }, { "1,1,0", 15 }, w.Last("searchLog"))
    w.notLoaded[SWORD] = "never"
    w.nextMute.search = true
    w.FM.SearchRequest(tostring(SWORD), "i", "buy", true)
    local lines = #w.FM.R().searchLog
    H.eq(w.Until(function() return #w.FM.R().searchLog > lines end, 15), true, "(it is over)")
    ends, n = w.Ends("searchLog", 3)
    H.same({ ends:sub(1, 1), n }, { "0", 15 }, "as it went out: " .. w.Last("searchLog"))
end)

H.test("click log: a post and a cancel, taken or not", function()
    local w = World()
    w.OtherPosts(LEATHER, 205, 100)
    w.Give(LEATHER, 40)
    w.MyAuction(9101, 50000, 1)
    w.Open("sell")
    w.Run(4)
    w.FM.SellSelect(tostring(LEATHER))
    H.eq(w.Until(function() return Sc.Sell(w).enabled end, 15), true, "(Post is on)")
    H.eq(w.FM.R().clickLog, nil, "it starts empty, without a migration")
    w.nextMute.post = true
    w.Click(Sc.Sell(w).post, "Post")
    w.Run(0.6)
    local f = w.FM.Split(w.Last("clickLog"), ",")
    H.same({ f[2], f[3], f[4], f[5], #f }, { "p", tostring(LEATHER), "", "0", 10 }, "not taken: " .. w.Last("clickLog"))
    H.eq(w.Until(function() return Sc.Sell(w).enabled end, 5), true, "(on again)")
    w.Click(Sc.Sell(w).post, "Post")
    H.eq(w.FM.Split(w.Last("clickLog"), ",")[5], "1", "taken: " .. w.Last("clickLog"))
    w.Run(3)
end)

H.test("click log: a PlaceBid of another window is there, ours is not; 100 lines are kept", function()
    local w = World()
    w.Open("buy")
    w.Show(SWORD)
    w.Click(w.FM.AHPageView("buy").frame.buyBar.buy, "Buy")
    w.Answered()
    H.eq(w.FM.R().clickLog, nil, "ours is in the buy log")
    w.Run(2)
    w.env.C_AuctionHouse.PlaceBid(12, 520)
    local f = w.FM.Split(w.Last("clickLog"), ",")
    H.same({ f[2], f[3], f[4], f[5], f[6], f[7], f[8], #f }, { "o", tostring(SWORD), "12", "1", "1", "1", "1", 10 }, w.Last("clickLog"))
    w.Run(2)
    for i = 1, 130 do w.FM.LogClick("x", "1", i, true, "1,1,1,0,0") end
    H.same({ #w.FM.R().clickLog, w.FM.Split(w.Last("clickLog"), ",")[4] }, { 100, "130" }, "the last 100")
end)

H.test("lines of before stay beside the new ones, and the logs keep their sizes", function()
    local w = World()
    local r = w.FM.R()
    r.buyLog, r.searchLog = {}, {}
    for i = 1, 100 do r.buyLog[i] = i .. ",i,2488,11,500,1,bought,,300,1.0,2488,90.0,1" end
    for i = 1, 200 do r.searchLog[i] = i .. ",2488,buy,i,,key,rows,300,,,1,1" end
    local searches = #r.searchLog
    w.Open("buy")
    w.Show(SWORD)
    w.Click(w.FM.AHPageView("buy").frame.buyBar.buy, "Buy")
    w.Answered()
    H.eq(#r.buyLog, 100, "the last 100 purchases")
    H.eq(r.buyLog[1]:find("^%d+,i,2488,11,500,1,bought,,300,1.0,2488,90.0,1$") ~= nil, true, "an old one untouched: " .. r.buyLog[1])
    H.eq(#r.searchLog <= searches + 50, true, "the search log keeps its size: " .. #r.searchLog)
end)
