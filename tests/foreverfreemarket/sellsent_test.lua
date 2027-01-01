-- ForeverFreeMarket ui/sell/Sent.lua: what becomes of a post Selling sent (FRV-1039), on the test Auction House
-- (tests/lib/test_ah.lua), where the units leave the bags when the server has taken them.
-- Rules:
--   * the click sends the post: the bar says "Sent: ...", the next row is selected, the boxes are free, another row can be
--     selected at once; Post takes no click for half a second
--   * only the bags say "Posted ...": the units left them, however late, whatever error, "created" or window closing came first
--   * 5 s after the click with the units still in the bags: "... still in your bags: the AH did not take it", with the AH's
--     last error; of several auctions how many. Until then no click posts these units again, then one can
--   * an error of the AH is shown as its own words and ends neither a post nor a Confirm that waits
--   * the bar's message stays until it was seen for 8 s, also when another page showed meanwhile; one of a post that did not go
--     is not covered by the next one's
-- The first four tests are those of FRV-1035 (q2s-1, q2s-2, q2s-3, q2s-6).

local H = require("harness")
local AH = require("test_ah")
local UI = require("ui_stubs")
local Sc = require("ah_scene")

local LEATHER, LINEN, SACK, GLOVES = 2318, 2589, 4499, 9401

-- Selling with these bags ({ { item, units }, ... }), others' listings of each, the first item selected and Post on
local function World(bags, options)
    options = options or {}
    options.seed = options.seed or 7
    local w = AH.New(options)
    w.env.AuctionHouseUtil = { GetErrorText = function(code) return "Error " .. code .. "." end } -- (Blizzard's texts)
    for _, b in ipairs(bags) do
        w.OtherPosts(b[1], AH.ITEMS[b[1]].stack > 1 and 205 or 80000, AH.ITEMS[b[1]].stack > 1 and 100 or 1)
        w.Give(b[1], b[2])
    end
    w.Open("sell")
    w.Run(4)
    function w.Select(id)
        w.FM.SellSelect(tostring(id))
        assert(w.Until(function() return Sc.Sell(w).enabled end, 15), "Post is on: " .. Sc.Sell(w).note)
    end
    function w.Post() w.Click(Sc.Sell(w).post, "Post") end
    function w.Note() return Sc.Sell(w).note end
    function w.Selected() return w.FM.sellState.selected end
    function w.Units(n)
        w.FM.sellState.form.units = n
        w.FM.SellUpdateBar()
    end
    function w.PostCalls() return #w.Calls("PostCommodity") + #w.Calls("PostItem") end
    w.Select(bags[1][1])
    return w
end

local function Clean(w) H.same({ #w.errors, #w.outside }, { 0, 0 }, "no Lua error, no call outside a click") end

H.test("selling, sent posts: an error of another request does not end the post, the bags do (q2s-1)", function()
    local w = World({ { LEATHER, 40 }, { SACK, 1 } })
    w.Units(20)
    w.nextLate.post = 0.4
    w.Post()
    w.Run(0.1)
    H.eq(w.Note(), "Sent: 20 Light Leather at 2s 4c for 24h.", "sent")
    w.ForeignError(10)
    H.eq(w.Note(), "The AH says: Error 10.", "the AH's own words")
    w.Run(0.6)
    H.eq(w.Note(), "Posted 20 Light Leather at 2s 4c for 24h.", "the units left the bags")
    w.Run(6)
    H.eq(w.Note():find("still in your bags", 1, true), nil, "and nothing takes it back")
    H.eq(w.PostCalls(), 1, "one post")
    Clean(w)
end)

H.test("selling, sent posts: a post the AH answers after 17 s is posted when its units leave (q2s-2)", function()
    local w = World({ { LEATHER, 40 }, { SACK, 1 } })
    w.Units(20)
    w.nextLate.post = 17
    w.Post()
    w.Run(4)
    H.eq(w.Note(), "Sent: 20 Light Leather at 2s 4c for 24h.", "no word before the time is over")
    w.Run(2.5)
    H.eq(w.Note(), "Light Leather is still in your bags: the AH did not take it.", "what the bags show after 5 s")
    w.Run(11.5)
    H.eq(w.Note(), "Posted 20 Light Leather at 2s 4c for 24h.", "what they show then")
    Clean(w)
end)

H.test("selling, sent posts: the \"created\" of another post is not this one's (q2s-3)", function()
    local w = World({ { LEATHER, 25 }, { SACK, 1 } })
    w.nextLost.post = true
    w.Post()
    w.Run(0.2)
    w.Fire("AUCTION_HOUSE_AUCTION_CREATED", 555)
    H.eq(w.Note(), "Sent: 25 Light Leather at 2s 4c for 24h.", "nothing posted yet")
    w.Run(0.3)
    w.Fire("AUCTION_HOUSE_POST_ERROR")
    H.eq(w.Note():find("^The AH says: ") ~= nil, true, "the event that names no error: " .. w.Note())
    w.ForeignError(12)
    w.Run(6)
    H.eq(w.Note(), "Light Leather is still in your bags: the AH did not take it (Error 12).", "with the AH's last error")
    Clean(w)
end)

H.test("selling, sent posts: a click on another row while a post of several auctions runs selects it (q2s-6)", function()
    local w = World({ { SACK, 3 }, { LEATHER, 20 }, { LINEN, 20 } }, { delay = { post = { 2, 2, 2 } } })
    w.Post()
    H.eq(w.Selected() ~= tostring(SACK), true, "the next row is the bar's at once")
    w.Run(2.5)
    for _, id in ipairs({ LINEN, LEATHER }) do
        w.FM.SellSelect(tostring(id))
        w.Run(0.1)
        H.eq(w.Selected(), tostring(id), "the row clicked")
        H.eq(Sc.Sell(w).bar.units.enabled ~= false, true, "its boxes are open")
    end
    w.Run(8)
    H.eq(#w.server.posted, 3, "all three were made")
    H.eq(w.Note(), "Posted 3 Huge Brown Sack at 7g 99s 99c for 24h.", "and said")
    Clean(w)
end)

H.test("selling, sent posts: Post waits while several auctions are made one by one, as Blizzard's page (multisellInProgress)", function()
    local w = World({ { SACK, 3 }, { LEATHER, 20 } }, { delay = { post = { 2, 2, 2 } } })
    w.Post()
    H.eq(w.Selected(), tostring(LEATHER), "the next row is the bar's")
    local off = 0
    while #w.server.posted < 3 do
        w.Run(0.1)
        if #w.server.posted < 3 then
            H.eq(Sc.Sell(w).enabled, false, "Post is off after " .. #w.server.posted .. " of 3")
            w.Post()
            off = off + 1
        end
    end
    H.eq(off > 20, true, "clicked all the while")
    H.eq(#w.Calls("PostCommodity"), 0, "no post in the middle of the other")
    H.eq(w.Until(function() return Sc.Sell(w).enabled end, 3), true, "on again after the last: " .. Sc.Sell(w).note)
    w.Post()
    w.Run(4)
    H.eq(#w.server.posted, 4, "and it posts")
    Clean(w)
end)

H.test("selling, sent posts: several auctions that fall silent do not keep Post off for good", function()
    local w = World({ { SACK, 3 }, { LEATHER, 20 } })
    w.Post()
    H.eq(w.Until(function() return #w.server.posted == 1 end, 3), true, "the first")
    w.nextLost.post = true
    w.Run(4)
    H.eq(Sc.Sell(w).enabled, false, "the others may still come")
    w.Run(9)
    H.eq(Sc.Sell(w).enabled, true, "10 s without a step: Post is on")
    Clean(w)
end)

H.test("selling, sent posts: units on their way are not posted a second time, the rest can be, and after 5 s they can again", function()
    local w = World({ { LEATHER, 40 } })
    w.Units(30)
    w.nextLost.post = true
    w.Post()
    w.Run(0.2)
    H.same({ w.Selected(), Sc.Sell(w).enabled }, { tostring(LEATHER), false }, "its own row: ten are left; no click in the same moment")
    w.Until(function() return Sc.Sell(w).enabled end, 4)
    H.eq(w.FM.sellState.form.units, 10, "only the ten")
    w.Click(Sc.Sell(w).bar.max, "Max")
    H.eq(w.FM.sellState.form.units, 10, "also by Max")
    w.Run(6)
    w.Click(Sc.Sell(w).bar.max, "Max")
    H.eq(w.FM.sellState.form.units, 40, "the AH did not take them: all again")
    -- all of a row's units on their way
    w.nextLost.post = true
    w.Post()
    w.FM.SellSelect(tostring(LEATHER))
    w.Run(1)
    H.same({ (w.FM.SellPostState()) }, { "off" }, "nothing left to post")
    w.Post()
    H.eq(w.PostCalls(), 2, "a click posts nothing")
    Clean(w)
end)

H.test("selling, sent posts: of several auctions the bar says how many stayed, and what was made counts for List at", function()
    local w = World({ { SACK, 3 } })
    w.Post()
    H.eq(w.Until(function() return #w.server.posted == 1 end, 3), true, "the first")
    w.nextLost.post = true
    w.Run(9)
    H.eq(#w.server.posted, 1, "the AH fell silent after it")
    H.eq(w.Note(), "2 of 3 Huge Brown Sack are still in your bags: the AH did not take them.", "two stayed")
    H.eq(w.FM.OwnCheapest(tostring(SACK)), 79999, "never under one just posted")
    Clean(w)
end)

H.test("selling, sent posts: an error while Confirm waits is shown and Confirm goes on waiting", function()
    local w = World({ { LEATHER, 20 }, { SACK, 1 } })
    w.postNeedsConfirm = true
    w.Post()
    w.Run(0.3)
    H.eq(Sc.Sell(w).text, "Confirm", "it waits")
    w.Fire("AUCTION_HOUSE_POST_ERROR")
    w.ForeignError(7)
    H.same({ Sc.Sell(w).text, w.Note():find("^The AH says: ") ~= nil }, { "Confirm", true }, "the error is no answer to it")
    w.Run(9)
    H.eq(w.Note(), "The AH asks to confirm this post: click Confirm.", "then the question again")
    w.Post()
    w.Run(2)
    H.eq(w.Note(), "Posted 20 Light Leather at 2s 4c for 24h.", "confirmed")
    Clean(w)
end)

H.test("selling, sent posts: what a post did while another page showed is there when you come back", function()
    local w = World({ { LEATHER, 20 }, { SACK, 1 } })
    w.nextLate.post = 12
    w.Post()
    w.Run(0.2)
    w.Page("auctions")
    w.Run(30)
    w.Page("sell")
    w.Run(0.2)
    H.eq(w.Note(), "Posted 20 Light Leather at 2s 4c for 24h.", "posted 18 s ago, not seen until now")
    w.Run(9)
    H.eq(w.Note():find("Posted", 1, true), nil, "seen for 8 s: gone")
    Clean(w)
end)

H.test("selling, sent posts: the window closing ends nothing, the next visit shows what the bags did", function()
    local w = World({ { LEATHER, 20 }, { SACK, 1 } })
    w.nextLate.post = 2
    w.Post()
    w.Run(0.2)
    w.Close()
    w.Run(4)
    w.Open("sell")
    w.Run(1)
    H.eq(w.Note(), "Posted 20 Light Leather at 2s 4c for 24h.", "it went through after the AH closed")
    Clean(w)
end)

H.test("selling, sent posts: one that did not go is said its whole time, then what the next one did", function()
    local w = World({ { LEATHER, 20 }, { SACK, 1 }, { GLOVES, 1 } })
    w.nextLost.post = true
    w.Post()
    w.Run(0.2)
    local second = w.Selected()
    assert(w.Until(function() return Sc.Sell(w).enabled end, 20), "Post is on for the next row: " .. w.Note())
    w.Run(0.5)
    w.nextLate.post = 3
    w.Until(function() return w.Note():find("Light Leather is still", 1, true) ~= nil end, 6)
    w.Post()
    H.eq(w.PostCalls(), 2, "the next one went (" .. tostring(second) .. ")")
    w.Run(4)
    H.eq(w.Note(), "Light Leather is still in your bags: the AH did not take it.", "the one that stayed comes first")
    w.Run(6)
    H.eq(w.Note():find("^Posted 1 ") ~= nil, true, "then the other: " .. w.Note())
    Clean(w)
end)

H.test("selling, sent posts: a call the game blocked gives the row back at once", function()
    local w = World({ { LEATHER, 20 }, { SACK, 1 } })
    w.nextMute.post = true
    w.Post()
    w.FM.SellPostBlocked()
    H.same({ w.Selected(), w.Note() }, { tostring(LEATHER), "Failed to post Light Leather: the game blocked the click." }, "blocked: that is known")
    w.Until(function() return Sc.Sell(w).enabled end, 5) -- (the next row's search is under way)
    w.Post()
    w.Run(2)
    H.same({ #w.server.posted, w.Note() }, { 1, "Posted 20 Light Leather at 2s 4c for 24h." }, "the next click posts")
    Clean(w)
end)

H.test("selling, sent posts: a post the game blocks from Post or the action key leaves the one before it on its way (FRV-1326)", function()
    for _, by in ipairs({ "click", "key" }) do
        local w = World({ { LEATHER, 20 }, { SACK, 1 } })
        w.Select(SACK) -- (both prices are fresh: the second post follows while the first is on its way)
        w.Select(LEATHER)
        w.nextLate.post = 25
        w.Post()
        assert(w.Until(function() return Sc.Sell(w).enabled end, 20), "Post is on for the next row: " .. w.Note())
        H.same({ w.Selected(), w.FM.SellOnWay(tostring(LEATHER)) }, { tostring(SACK), 20 }, "(the first is on its way)")
        w.nextBlocked.PostItem = "BLOCKED"
        if by == "click" then
            w.Post()
        else
            w.inClick = true -- (a key press is a hardware event, as a click is)
            UI.Fire(w.env.ForeverMarketActionKeyButton, "OnClick", "LeftButton", true)
            w.inClick = nil
        end
        H.same({ w.nextBlocked.PostItem, w.Selected(), w.FM.SellOnWay(tostring(LEATHER)), w.FM.SellOnWay(tostring(SACK)) },
            { nil, tostring(SACK), 20, 0 }, by .. ": only the blocked one did not go")
        H.eq(w.Note():find(": the game blocked the click.", 1, true) ~= nil, true, by .. ": " .. w.Note())
        w.Until(function() return #w.server.posted == 1 end, 30)
        H.eq(#w.server.posted, 1, by .. ": the first is posted")
        w.Run(1)
        local posts = w.FM.R().posts
        H.eq(#posts, 1, by .. ": the log has the first alone")
        H.same({ (posts[1]:match("^[^,]*,[^,]*,([^,]*)")), w.FM.Dec((posts[1]:match("^" .. ("[^,]*,"):rep(7) .. "(%w+)"))) },
            { tostring(LEATHER), w.server.posted[1].id }, by .. ": with its own auction ID")
        Clean(w)
    end
end)

H.test("selling, sent posts: part of a stack the client did not take keeps its units for the next click (FRV-1326)", function()
    local w = World({ { LEATHER, 20 }, { SACK, 1 } })
    w.Units(15)
    w.nextMute.post = true
    w.Post()
    w.Run(0.1)
    H.eq(w.FM.sellState.form.units, 15, "not the 5 that would be left")
    Clean(w)
end)

-- FRV-1221: Selling's clock stops with the AH, but not before the last post on its way is known
H.test("sell: a post sent right before the AH closes is still followed, then the clock stops", function()
    local w = require("test_ah").New({ strict = true, money = 1000000 })
    local FM = w.FM
    local ticks, Tick = 0, FM.SellSentTick
    FM.SellSentTick = function(...)
        ticks = ticks + 1
        return Tick(...)
    end
    local function Ticks(seconds)
        ticks = 0
        w.Run(seconds)
        return ticks
    end
    H.eq(Ticks(5), 0, "the AH never opened: no clock")
    w.Give(2589, 20)
    w.Open("sell")
    H.eq(Ticks(5) >= 4, true, "once a second at the AH")
    FM.SellSent({ id = "2589", key = "2589", name = "Linen Cloth", units = 20, kind = "c", price = 50, hours = "8h" })
    w.Close()
    w.Run(6.5)
    H.eq(FM.sellSent.sent[1] ~= nil and FM.sellSent.sent[1].still, true, "the units stayed: found out after the close")
    w.Run(62)
    H.eq(FM.sellSent.sent[1], nil, "forgotten after its time")
    w.Run(2)
    H.eq(Ticks(5), 0, "and the clock stands")
end)
