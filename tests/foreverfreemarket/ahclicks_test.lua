-- ForeverFreeMarket's Buying, Selling and Cancelling (FRV-1041): a click on a button that looks enabled sends its call, or the
-- tab says why, on the test Auction House (tests/lib/test_ah.lua) with the whole AddOn loaded.
-- Rules:
--   * Post alone follows the AH's throttle: it goes grey in the frame the throttle gets busy, and a click that still lands on it
--     says so. Buy and the ban icons send at once, busy or not; the client keeps one such message, so a click while it keeps one
--     sends nothing and says so
--   * a call the client did not take is said at once and can be made again
--   * a button that changed its meaning ("Post at X?", Confirm, the next row's Post) takes no click for half a second
--   * while Selling shows, your auctions are not asked for until you left it or did not click for 30 s
--   * background searches leave the AH free at least half of the time
--   * a hold names its reason and its seconds, and ends when the outcome shows
--   * a browse search without an answer says so after 10 s, or at the AH's word that it failed
-- The stories q2s4, q2s5, q2b6 and q2q are the reproductions of the analysis FRV-1035. The purchase's holds: purchase_test.lua.

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")

local LEATHER, GLADIUS, SACK = 2318, 2488, 4499
local BUSY_WORD = "The AH was busy this instant: click again."
local LAST_WORD = "The AH is sending your last click: again in a moment."
local NOT_TAKEN = "The AH did not take the click: click again."

-- Selling with these items in the bags ({ item, n }), the first one selected and Post on
local function Selling(seed, bags)
    local w = AH.New({ seed = seed, settings = { undercutOnOpen = false } })
    for _, b in ipairs(bags) do
        w.OtherPosts(b[1], AH.ITEMS[b[1]].stack > 1 and 205 or 80000, AH.ITEMS[b[1]].stack > 1 and 100 or 1)
        w.Give(b[1], b[2])
    end
    w.Open("sell")
    w.Run(4)
    w.FM.SellSelect(tostring(bags[1][1]))
    assert(w.Until(function() return Sc.Sell(w).enabled end, 15), "Post is on: " .. Sc.Sell(w).note)
    function w.PostCalls() return #w.Calls("PostCommodity") + #w.Calls("PostItem") end
    function w.Post() return w.Click(Sc.Sell(w).post, "Post") end
    return w
end

-- Cancelling with n running auctions of yours, all red
local function Cancelling(seed, n)
    local w = AH.New({ seed = seed, settings = { undercutOnOpen = false } })
    for i = 1, n do w.MyAuction(9100 + i, 50000 + i * 100, 1) end
    w.Open("auctions")
    w.Run(4)
    H.eq(#Sc.Running(w), n, "your auctions are listed")
    return w
end

local function Clean(w) H.same({ #w.errors, #w.outside }, { 0, 0 }, "no Lua error, no call outside a click") end

-- Another sender's request keeps the throttle busy
local function OtherSender(w) w.env.C_AuctionHouse.QueryOwnedAuctions() end

---------------------------------------------------------------- Selling

H.test("ah clicks, q2s4_lost_click: Post is grey in the frame the throttle gets busy; a click that still lands on it says so", function()
    local w = Selling(1, { { LEATHER, 40 } })
    OtherSender(w)
    H.same({ Sc.Sell(w).enabled, Sc.Sell(w).note }, { false, "The AH is busy (its throttle): a moment." }, "grey at once, with its reason")
    assert(w.Until(function() return Sc.Sell(w).enabled end, 5), "on again: " .. Sc.Sell(w).note)
    -- the throttle is busy and no event said so yet: the button still looks enabled
    local ready = w.env.C_AuctionHouse.IsThrottledMessageSystemReady
    w.env.C_AuctionHouse.IsThrottledMessageSystemReady = function() return false end
    H.eq(Sc.Sell(w).enabled, true, "it looks enabled")
    w.Post()
    H.same({ w.PostCalls(), Sc.Sell(w).note }, { 0, BUSY_WORD }, "nothing sent, and said")
    w.env.C_AuctionHouse.IsThrottledMessageSystemReady = ready
    w.Run(0.6)
    w.Post()
    H.eq(w.PostCalls(), 1, "the next click posts")
    Clean(w)
end)

H.test("ah clicks, q2s5_double_click: a double click on Post answers no question of the button", function()
    -- "Post at X?": the price is far under the cheapest
    local w = Selling(2, { { SACK, 1 } })
    w.FM.sellState.form.price, w.FM.sellState.form.priceSet = 2400, true
    w.FM.SellUpdateBar()
    w.Post()
    H.eq(Sc.Sell(w).text:find("^Post at ") ~= nil, true, "the button asks: " .. Sc.Sell(w).text)
    w.Run(0.15)
    w.Post()
    H.eq(w.PostCalls(), 0, "the double click's second one posts nothing")
    w.Run(0.5)
    w.Post()
    H.eq(w.PostCalls(), 1, "a click after half a second does")
    Clean(w)
    -- Confirm: the AH asks before the second click
    w = Selling(3, { { SACK, 1 } })
    w.env.CONFIRM_AUCTION_POSTING_TEXT = "This is far under the market."
    w.postNeedsConfirm = true
    w.Post()
    w.Run(0.15)
    H.eq(Sc.Sell(w).text, "Confirm", "the AH asks")
    H.eq(Sc.Sell(w).note:find("This is far under the market.", 1, true) ~= nil, true, "its text is shown: " .. Sc.Sell(w).note)
    w.Post()
    H.same({ #w.Calls("ConfirmPostItem"), #w.server.posted }, { 0, 0 }, "the double click confirms nothing")
    w.Run(0.5)
    w.postNeedsConfirm = nil
    w.Post()
    w.Run(2)
    H.same({ #w.Calls("ConfirmPostItem"), #w.server.posted }, { 1, 1 }, "a click after half a second does")
    Clean(w)
    -- the next row's Post
    w = Selling(4, { { LEATHER, 20 }, { SACK, 1 } })
    w.Post()
    w.Run(0.15)
    w.Post()
    H.eq(w.PostCalls(), 1, "nor does it post the next row")
    Clean(w)
end)

H.test("ah clicks: a post the client did not take is said at once, its row stays and posts at the next click", function()
    local w = Selling(5, { { LEATHER, 20 }, { SACK, 1 } })
    w.nextMute.post = true
    w.Post()
    w.Run(0.1)
    H.same({ Sc.Sell(w).note, w.FM.sellState.selected, #w.server.posted }, { NOT_TAKEN, tostring(LEATHER), 0 }, "said, the row is still the bar's")
    H.eq(w.Until(function() return Sc.Sell(w).enabled end, 1), true, "no wait is kept for it: " .. Sc.Sell(w).note)
    w.Post()
    w.Run(2)
    H.same({ w.PostCalls(), #w.server.posted }, { 2, 1 }, "posted")
    Clean(w)
end)

H.test("ah clicks: Post waits for a post of several auctions with the seconds left, and no longer than the outcome takes", function()
    -- the AH answers the first of two and never the second
    local w = Selling(41, { { SACK, 2 }, { LEATHER, 20 } })
    w.Post()
    assert(w.Until(function() return #w.server.posted == 1 end, 5), "the first of the two is posted")
    w.nextLost.post = true
    w.Run(1)
    local left = tonumber(Sc.Sell(w).note:match("at most (%d+) s"))
    H.eq(left ~= nil and left <= 10, true, "the reason and the seconds: " .. Sc.Sell(w).note)
    w.Run(2)
    H.eq(tonumber(Sc.Sell(w).note:match("at most (%d+) s")), left - 2, "they count down")
    H.eq(w.Until(function() return Sc.Sell(w).enabled end, left), true, "over when it said: " .. Sc.Sell(w).note)
    H.eq(w.FM.PostingSeveral(), nil, "for the sniper too")
    Clean(w)
    -- both are posted: over as soon as the bags show it
    w = Selling(42, { { SACK, 2 }, { LEATHER, 20 } })
    w.Post()
    assert(w.Until(function() return #w.server.posted == 2 end, 5), "both are posted")
    H.eq(w.Until(function() return Sc.Sell(w).enabled end, 2), true, "no seconds are waited out: " .. Sc.Sell(w).note)
    Clean(w)
end)

H.test("ah clicks: while Selling shows, your auctions are asked for only once it was left or not clicked for 30 s", function()
    local w = AH.New({ seed = 6, settings = { undercutOnOpen = false } })
    for _, id in ipairs({ LEATHER, SACK }) do
        w.OtherPosts(id, 80000, 1)
        w.Give(id, 1)
    end
    local function Asked() return #w.Calls("QueryOwnedAuctions") end
    w.Open("sell")
    w.Run(1)
    H.eq(w.FM.AHPageShown(), "sell", "Selling shows")
    w.Run(19)
    H.eq(Asked(), 0, "not at the AH's opening")
    w.FM.SellSelect(tostring(SACK))
    w.Run(28)
    H.eq(Asked(), 0, "28 s after a click")
    w.Run(4)
    H.eq(Asked(), 1, "32 s after it")
    assert(w.Until(function() return Sc.Sell(w).enabled end, 15), "Post is on: " .. Sc.Sell(w).note)
    w.Click(Sc.Sell(w).post, "Post")
    w.Run(12)
    H.eq(Asked(), 1, "nor 12 s after a post")
    w.Page("auctions")
    w.Run(2)
    H.eq(Asked(), 2, "left: asked for at once")
    Clean(w)
end)

---------------------------------------------------------------- Cancelling

H.test("ah clicks: five clicks on five ban icons in a second drop nothing, each sends or says why, all five are cancelled", function()
    local w = Cancelling(7, 5)
    local dropped = 0
    w.FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function() dropped = dropped + 1 end)
    local clicks, waits = 0, 0
    local function Click(icon)
        local said = #w.env.printed
        local _, click = w.Click(icon, "ban icon")
        clicks = clicks + 1
        if click.sent == 0 then
            waits = waits + 1
            H.eq(w.Plain(w.env.printed[said + 1] or ""):find(LAST_WORD, 1, true) ~= nil, true, "it says why: " .. tostring(w.env.printed[said + 1]))
        end
    end
    local aimed = {}
    for _ = 1, 5 do
        for _, icon in ipairs(Sc.Icons(w)) do
            if icon.state == "on" and not aimed[icon.row.aid] then
                aimed[icon.row.aid] = true
                Click(icon)
                break
            end
        end
        w.Run(0.2)
    end
    H.eq(clicks == 5 and waits > 0, true, "five clicks, " .. waits .. " told to wait")
    -- the player clicks again what is still red
    for _ = 1, 20 do
        for _, icon in ipairs(Sc.Icons(w)) do
            if icon.state == "on" then
                Click(icon)
                break
            end
        end
        w.Run(0.5)
    end
    w.Run(3)
    H.same({ #w.server.cancelled, dropped, #w.Calls("CancelAuction") }, { 5, 0, 5 }, "all five, one call each, none dropped")
    Clean(w)
end)

H.test("ah clicks: a cancel the client did not take is said at once; its icon cancels at the next click", function()
    local w = Cancelling(8, 2)
    local icon = Sc.Icons(w)[1]
    w.nextMute.cancel = true
    w.Click(icon, "ban icon")
    w.Run(0.1)
    H.eq(w.Plain(w.env.printed[#w.env.printed]):find(NOT_TAKEN, 1, true) ~= nil, true, "said: " .. w.env.printed[#w.env.printed])
    H.eq(icon.state, "on", "red again")
    w.Click(icon, "ban icon")
    w.Run(3)
    H.eq(#w.server.cancelled, 1, "cancelled")
    Clean(w)
end)

---------------------------------------------------------------- Buying

-- Buying with a row of a sword sold one per auction, Buy on
local function Buying(seed)
    local w = AH.New({ seed = seed, settings = { undercutOnOpen = false } })
    w.OtherPosts(GLADIUS, 50000, 1, "Seller1")
    w.OtherPosts(GLADIUS, 52000, 1, "Seller2")
    w.Open("buy")
    w.FM.BuyShowSelection("One", { { key = tostring(GLADIUS), need = 2, upTo = 60000 } })
    assert(w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text == "Buy 1" end, 15), "Buy is on: " .. Sc.Buy(w).line)
    return w
end

H.test("ah clicks, q2b6_click_lost: a click on Buy that something holds back since the last draw says what", function()
    local w = Buying(9)
    w.FM.SnipeBusyReason = function() return "the sniper's purchase waits for its answer" end
    H.eq(Sc.Buy(w).enabled, true, "it looks enabled")
    Sc.PressBuy(w)
    H.eq(#w.Calls("PlaceBid"), 0, "nothing sent")
    H.eq(Sc.Buy(w).line:find("Buy waits", 1, true) ~= nil, true, "the line says why: " .. Sc.Buy(w).line)
    Clean(w)
end)

H.test("ah clicks: Buy sends on a busy throttle, but drops no earlier click the client still keeps", function()
    local w = Buying(10)
    OtherSender(w)
    Sc.PressBuy(w)
    H.eq(#w.Calls("PlaceBid"), 1, "sent while the AH is busy")
    w.Run(3)
    H.eq(Sc.Bought(w, GLADIUS), 1, "bought")
    -- a cancel of yours waits in the client
    w = Buying(11)
    local mine = w.MyAuction(SACK, 80000, 1)
    w.env.C_AuctionHouse.QueryOwnedAuctions()
    assert(w.Until(function() return w.env.C_AuctionHouse.CanCancelAuction(mine.id) and w.env.C_AuctionHouse.IsThrottledMessageSystemReady() end, 5), "your auction is listed")
    OtherSender(w)
    w.env.C_AuctionHouse.CancelAuction(mine.id)
    H.eq(w.FM.AHClickWaits(), true, "the client keeps it")
    Sc.PressBuy(w)
    H.same({ #w.Calls("PlaceBid"), Sc.Buy(w).line }, { 0, LAST_WORD }, "the click waits")
    w.Until(function() return not w.FM.AHClickWaits() end, 5)
    w.Run(0.5)
    if not Sc.Buy(w).enabled then w.Until(function() return Sc.Buy(w).enabled end, 5) end
    Sc.PressBuy(w)
    w.Run(3)
    H.same({ #w.server.cancelled, Sc.Bought(w, GLADIUS) }, { 1, 1 }, "both went through")
end)

H.test("ah clicks: a browse search the AH does not answer says so after 10 s, or when it failed", function()
    local w = AH.New({ seed = 12, settings = { undercutOnOpen = false } })
    w.OtherPosts(GLADIUS, 50000, 1)
    w.Open("buy")
    w.Run(4)
    local FM = w.FM
    local f = FM.AHPageView("buy").frame
    f.search:SetText("zzz")
    FM.AHPageView("buy").search.buy = "zzz"
    FM.GetSettings().buyList = "search"
    w.nextLost.browse = true
    H.eq(FM.BuyBrowse("zzz"), true, "asked")
    H.eq(FM.BuyEmptyText(), "The Auction House is asked...", "on its way")
    w.Run(9.8)
    H.eq(FM.BuyBrowseState("zzz"), "asked", "9.8 s")
    w.Run(0.4)
    H.eq(FM.BuyEmptyText(), "The AH did not answer: press Search again.", "10 s")
    assert(w.Until(function() return FM.BuyBrowseHeld() == nil end, 5), "the AH is free")
    H.eq(FM.BuyBrowse("zzz"), true, "Search again")
    H.eq(FM.BuyBrowseState("zzz"), "asked", "a new one")
    w.Fire("AUCTION_HOUSE_BROWSE_FAILURE")
    H.eq(FM.BuyEmptyText(), "The AH did not answer: press Search again.", "it failed")
    w.Run(2)
    H.eq(FM.BuyBrowseState("zzz"), "all", "its answer came after all: it counts")
end)

---------------------------------------------------------------- background searches

H.test("ah clicks, q2q_background_busy: a row of background checks leaves the AH free at least half of the time", function()
    local w = AH.New({ seed = 13, settings = { undercutOnOpen = false } })
    for i = 1, 8 do w.OtherPosts(9100 + i, 50000, 1) end
    w.Open("buy")
    w.Run(4)
    local busy, frames, counting = 0, 0, true
    w.OnFrame(function()
        if not counting then return end
        frames = frames + 1
        if not w.env.C_AuctionHouse.IsThrottledMessageSystemReady() then busy = busy + 1 end
    end)
    local searches = #w.Calls("SendSearchQuery")
    for i = 1, 8 do w.FM.SearchRequest(tostring(9100 + i), "i", "undercut") end
    assert(w.Until(function()
        for i = 1, 8 do
            if w.FM.SearchRequestState(tostring(9100 + i), "undercut") then return false end
        end
        return true
    end, 60), "all eight are answered")
    counting = false
    H.eq(#w.Calls("SendSearchQuery") - searches >= 8, true, "eight searches")
    H.eq(busy / frames <= 0.55, true, string.format("busy %.0f %% of the time", 100 * busy / frames)) -- (a frame's rounding each)
    -- a check somebody waits for does not wait for that rest
    w.Run(2)
    w.FM.SearchRequest("9101", "i", "undercut")
    assert(w.Until(function() return w.FM.searchQueue.restTill ~= nil end, 5), "a background search is over")
    w.FM.SearchRequest("9102", "i", "undercut")
    local _, why = w.FM.SearchRequestState("9102", "undercut")
    H.eq(why, "rest", "the next background one waits")
    w.FM.SearchRequest("9103", "i", "buy", true)
    w.Run(0.3)
    H.eq(w.FM.SearchRequestState("9103", "buy") ~= "queued", true, "yours went out")
end)
