-- ForeverFreeMarket's bids on the Buy tab (FRV-735), end to end: the capture of auctions without a buyout (scan/Search.lua), the
-- listings panel and the bar's Bid (ui/buy/, ui/Listings.lua), the bid's step (trade/Purchase.lua). The whole AddOn at the
-- test Auction House (tests/lib/test_ah.lua), with money boxes that tell of a change after the write.
-- Rules:
--   * an auction without a buyout is listed with its bid; the ladder, Cheapest, Listed and the saved record hold buyouts only
--   * the Bid button and its box show for the auction clicked in the panel; the box starts at its lowest bid. Off with the
--     reason under the lowest bid, at or above the buyout, over your gold, with your bid the highest, in combat, until
--     the row's one price check is answered (FRV-934); Buy never buys another auction than the one clicked
--   * one click: one PlaceBid with the auction's ID and the amount in the box
--   * a bid is no purchase, whatever the AH answers: nothing booked, Need unchanged; the row is checked once after it
--   * until a newer answer lists it, the auction reads "your bid" (taken), or Bid and Buy wait (refused, no answer), the bar
--     saying which until the next click; gold that left with the bid's amount is a bid taken; an answer to a search sent
--     before the click ended tells nothing (FRV-1034)
-- Which event the live client answers a bid with, and the mail of an auction won, are the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("test_ah")

local SWORD, CLOTH, ME = 2488, 2589, AH.ME
local K = tostring(SWORD)

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local PLAIN = AH.Link(SWORD)
-- the sword with two "of the ..." variants, for options.items
local GORILLA, BOAR = 60, 61
local VARIANTS = { [SWORD] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22, variants = {
    [GORILLA] = { name = "Gladius of the Gorilla", bonus = 6660 }, [BOAR] = { name = "Gladius of the Boar", bonus = 6661 } } } }

-- The AH open; w.ah = the test AH's world, w.List puts auctions of the sword there
local function World(options)
    -- (no Undercut scan of your own auctions when the AH opens: that is Cancelling's)
    local o = { seed = 735, frame = 0.1, money = 10000000, settings = { undercutOnOpen = false } }
    for k, v in pairs(options or {}) do o[k] = v end
    local ah = AH.New(o)
    local FM, env = ah.FM, ah.env
    local w = { FM = FM, env = env, ah = ah }
    env.IsShiftKeyDown = function() return false end
    local SetCopper = env.MoneyInputFrame_SetCopper
    env.MoneyInputFrame_SetOnValueChangedFunc = function(m, fn) m.changed = fn end
    env.MoneyInputFrame_SetCopper = function(m, copper)
        SetCopper(m, copper)
        if m.changed then env.C_Timer.After(0, m.changed) end
    end
    -- { id = its auction ID, minBid (nil: it takes no bids), buyout (nil: none), own (the AH names its ID), variant }, listed an
    -- hour ago
    function w.Post(a)
        local one = a.own and ah.MyAuction(SWORD, a.buyout)
            or ah.OtherPosts(SWORD, a.buyout, 1, "Someone", { id = a.id, bid = a.minBid or false, variant = a.variant })
        one.bid, one.born = a.own and a.minBid or one.bid, one.born - 3600
        return one
    end
    function w.List(auctions)
        for _, a in ipairs(auctions) do w.Post(a) end
    end
    -- the PlaceBids that went out, "<auction ID>:<amount>" each
    function w.Placed()
        local out = {}
        for i, call in ipairs(ah.Calls("PlaceBid")) do out[i] = call.args[1] .. ":" .. call.args[2] end
        return out
    end
    function w.Sent() return #ah.Calls("SendSearchQuery") + #ah.Calls("SendSellSearchQuery") end
    ah.List(CLOTH, { { 90, 40 } })
    ah.Open("buy")
    -- the bid or purchase on its way is answered
    function w.Answered(seconds)
        H.eq(ah.Until(function() return FM.PurchasePending() == nil end, seconds or 2), true, "(answered)")
        w.Wait(0)
    end
    function w.Wait(seconds)
        ah.Run(seconds)
        FM.RefreshTable()
        FM.BuyUpdateBar()
        ah.Run(0)
        if ah.errors[1] then error(ah.errors[1].what .. ": " .. ah.errors[1].err, 0) end
    end
    function w.Open(...)
        H.eq(FM.BuyShowSelection("List", { ... }), true, "the Buy tab shows them")
        w.Wait(3)
    end
    function w.Bar() return FM.AHPageView("buy").frame.buyBar end
    function w.Rows()
        local out = {}
        for _, row in ipairs(FM.TableRowsOf("buy")) do if row.key then out[#out + 1] = row end end
        return out
    end
    function w.Lines() -- "<state> <bid>/<buyout>" of each line of the panel, "!" the one that stands out, "*" your bid
        local out = {}
        for i, frame in ipairs(FM.AHPageView("buy").frame.buyPanel.box.rows or {}) do
            local l = frame.line
            out[i] = l.state .. " " .. (l.n or ((l.minBid or "-") .. "/" .. (l.unit or "-"))) .. (l.myBid and "*" or "") .. (l.next and "!" or "")
        end
        return table.concat(out, ", ")
    end
    function w.Cells(i)
        local out = {}
        for k, cell in ipairs(FM.AHPageView("buy").frame.buyPanel.box.rows[i].cells) do out[k] = Plain(cell:GetText() or "") end
        return out
    end
    function w.Info() return Plain(FM.AHPageView("buy").frame.buyPanel.info:GetText()):match("·  (.*)$") end
    function w.Click(id, button)
        for _, frame in ipairs(FM.AHPageView("buy").frame.buyPanel.box.rows or {}) do
            if frame.line.auctionID == id then
                UI.Fire(frame, "OnClick", button or "LeftButton")
                ah.Run(0)
                return true
            end
        end
        return false
    end
    function w.Line() return Plain(w.Bar().line:GetText()) end
    function w.Buy() return Plain(w.Bar().buy:GetText()) .. (w.Bar().buy.enabled and "" or " (off)") end
    function w.Bid() -- the box and the button: "500", "500 (off)", "-" hidden
        if not w.Bar().bid:IsShown() then return "-" end
        return FM.MoneyInput.Read(w.Bar().bidBox) .. (w.Bar().bid.enabled and "" or " (off)")
    end
    function w.Press(which)
        ah.Click(w.Bar()[which], which)
        ah.Run(0)
    end
    function w.Type(copper)
        local m = w.Bar().bidBox
        m.copper:SetFocus()
        SetCopper(m, copper)
        m.changed()
        ah.Run(0)
    end
    function w.Booked() return #FM.ItemBuyouts(K, 0) end
    return w
end

local function Sword(need) return { key = K, need = need or 2 } end

local function Auctions()
    return { { id = 1, minBid = 500, buyout = 5000 }, { id = 2, minBid = 300 }, { id = 3, minBid = 200 },
        { id = 4, buyout = 6000 }, { id = 5, minBid = 400, buyout = 7000, own = true }, { id = 6, minBid = 100, own = true } }
end

H.test("bid: auctions without a buyout are listed with their bid, no price of the item reads them", function()
    local w = World()
    w.List(Auctions())
    w.Open(Sword())
    H.eq(w.Lines(), "buy 500/5000!, buy -/6000, own 400/7000, own 100/-, bid 200/-, bid 300/-", "the priced ones, then by bid")
    H.same({ w.Cells(1), w.Cells(5) }, { { Plain(PLAIN), "5s 0c", "50s 0c", "2h" },
        { Plain(PLAIN), "2s 0c", "-", "2h" } }, "Auction, Bid, Buyout, Time left")
    H.eq(w.Info(), "3 listed, 1 yours, 2 without a buyout", "counted apart")
    local live, row = w.FM.live[K], w.Rows()[1]
    H.same({ live.ladder, live.qty, live.own, #live.list, #live.bids }, { { { 5000, 1 }, { 6000, 1 } }, 2, 1, 3, 3 }, "the ladder holds buyouts only")
    H.same({ row.cheapest, row.listed, w.Buy() }, { 5000, 2, "Buy 1" }, "the row too")
    H.eq(w.Bid(), "-", "no bid box before an auction is clicked")
end)

H.test("bid: an item with bids only has no price; the clicked auction takes a bid, Buy buys nothing", function()
    local w = World()
    w.List({ { id = 2, minBid = 300 }, { id = 3, minBid = 200 } })
    w.Open(Sword())
    H.same({ Plain(w.FM.BUY_COLUMNS[4].text(w.Rows()[1])), w.Rows()[1].cheapest, #w.FM.live[K].ladder, w.Buy() }, { "only bids", nil, 0, "Buy (off)" }, "no price")
    H.eq(w.Line(), "Only auctions without a buyout: click one on the right to bid on it.", "what to do")
    H.eq(w.Bar().line:GetText():sub(1, 10), "|cFFFFD100", "in yellow: you can do something about it (FRV-1257)")
    H.eq(w.Click(2), true, "clicked")
    H.same({ w.Lines(), w.Bid(), w.Buy() }, { "bid 200/-, bid 300/-!", "300", "Buy (off)" }, "its lowest bid in the box")
    H.eq(w.Line(), "No buyout: this auction only takes bids.", "why Buy is off")
    w.Press("buy")
    w.Press("bid")
    H.same(w.Placed(), { "2:300" }, "one call: the bid")
end)

H.test("bid: several auctions selected: no bid box; Buy takes those with a buyout, then the one left can be bid on (FRV-756)", function()
    local w = World()
    w.List(Auctions())
    w.Open(Sword())
    local shift = false
    w.env.IsShiftKeyDown = function() return shift end
    w.Click(1)
    H.same({ w.Bid(), w.Buy() }, { "500", "Buy 1" }, "one that takes both")
    shift = true
    w.Click(3) -- the first without a buyout, below the two priced ones
    shift = false
    H.same({ w.Bid(), w.Buy(), w.Line() }, { "-", "Buy 1", "Next: " .. Plain(w.FM.buyState.offer.auction.link) .. " for 50s 0c, one per click, 2 to go" }, "three: no bid box")
    w.Click(1, "RightButton")
    w.Click(4, "RightButton")
    H.same({ w.Bid(), w.Buy() }, { "200", "Buy (off)" }, "the one left")
    shift = true
    w.Click(2)
    shift = false
    w.Click(1, "RightButton")
    w.Click(4, "RightButton")
    H.same({ w.Bid(), w.Buy(), w.Line() }, { "-", "Buy (off)", "No buyout: select one of these auctions to bid on it." }, "two without a buyout")
    w.Press("bid")
    H.same(w.Placed(), {}, "nothing placed")
end)

H.test("bid: the button's reasons: under the lowest bid, at the buyout, over your gold, combat, old prices", function()
    local w = World()
    w.List(Auctions())
    w.Open(Sword())
    w.Click(4)
    H.eq(w.Bid(), "-", "an auction that takes no bids")
    w.Click(1)
    H.same({ w.Bid(), w.Buy() }, { "500", "Buy 1" }, "the clicked one, beside Buy")
    local function Says(amount, why)
        w.Type(amount)
        H.same({ w.Bid(), w.Line() }, { amount .. " (off)", why }, "at " .. amount)
        w.Press("bid")
    end
    Says(499, "The lowest bid on this auction is 5s 0c.")
    Says(0, "The lowest bid on this auction is 5s 0c.")
    Says(5000, "Use Buy: the bid reaches the buyout.")
    Says(9000, "Use Buy: the bid reaches the buyout.")
    -- an emptied box
    for _, box in ipairs(w.FM.MoneyInput.Boxes(w.Bar().bidBox)) do box:SetText("") end
    w.Bar().bidBox.changed()
    H.same({ w.Bid(), w.Line() }, { "0 (off)", "The lowest bid on this auction is 5s 0c." }, "an empty box")
    H.eq(w.Bar().line:GetText(), w.FM.InColor("|cFFFFD100", "The lowest bid on this auction is " .. w.FM.FormatMoney(500) .. "."), "in yellow (FRV-1257)")
    w.ah.money = 800
    Says(900, "Your gold does not pay this bid.")
    w.Type(800)
    H.eq(w.Bid(), "800", "all your gold")
    w.ah.combat = true
    w.env.FireEvent("PLAYER_REGEN_DISABLED")
    H.same({ w.Bid(), w.Line() }, { "800 (off)", "Not in combat: buy once the fight is over." }, "in combat")
    H.eq(w.Bar().line:GetText():sub(1, 10), "|cFFFFFFFF", "in white: a moment")
    w.Press("bid")
    w.FM.BuyBidClick()
    w.ah.combat = false
    w.env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(w.Bid(), "800", "after it")
    w.Wait(61)
    H.same(w.Placed(), {}, "no call in any of them")
    H.same({ w.Bid(), w.Buy() }, { "800", "Buy (off)" }, "prices over a minute old: Bid stays on (your gold does not pay the buyout)")
    w.FM.BuySelect(w.Rows()[1])
    H.eq(w.Bid(), "800 (off)", "the row clicked again: it is checked first")
    w.Press("bid")
    w.FM.BuyBidClick()
    H.same(w.Placed(), {}, "no call meanwhile")
    w.Wait(2)
    H.eq(w.Bid(), "800", "checked: your typed bid stays")
end)

H.test("bid: one click one call, whatever the client answers; no purchase is booked, the row is checked once", function()
    for _, answer in ipairs({ "notification", "formatted", "list", "completed" }) do
        local w = World({ bidAnswer = answer })
        w.List(Auctions())
        w.Open(Sword())
        w.Click(1)
        w.Type(650)
        local searches = w.Sent()
        w.Press("bid")
        H.same({ w.Bid(), w.Buy(), w.Line():sub(1, 10) }, { "650 (off)", "Bidding... (off)", "Bidding on" }, answer .. ": on its way")
        H.eq(w.Bar().line:GetText():sub(1, 10), "|cFFFFFFFF", answer .. ": in white")
        w.Press("bid")
        w.FM.BuyBidClick()
        w.Answered()
        H.same({ w.Placed(), w.Bid() }, { { "1:650" }, "650 (off)" }, answer .. ": one call")
        H.eq(w.Line():find("^Bid 6s 50c on ") ~= nil, true, answer .. ": " .. w.Line())
        H.eq(w.Lines():match("^[^,]+"), "buy 500/5000*!", answer .. ": your bid at once")
        H.eq(w.Cells(1)[1]:sub(1, 8), "your bid", answer .. ": the line says so")
        H.same({ w.Booked(), w.Rows()[1].need, (tostring(w.FM.AHBusyReason()):find("purchase", 1, true)) }, { 0, 2 }, answer .. ": no purchase")
        w.Wait(4)
        H.same({ w.Sent() - searches, w.Lines():match("^[^,]+"), w.Bid() }, { 1, "buy 682/5000*!", "682 (off)" }, answer .. ": checked once, the next bid")
        w.Wait(13)
        H.eq(w.Line():match("·  (.*)$"), "Your bid is the highest on this auction.", answer .. ": why Bid is off, beside your bid")
        local log = w.FM.R().buyLog
        local f = w.FM.Split(log[1], ",")
        H.same({ f[2], f[3], f[4], f[5], f[6], f[7], f[8] }, { "b", K, "1", "650", "500", "5000", "placed" }, answer .. ": the log")
        -- buying it out is still a purchase
        w.Press("buy")
        w.Wait(1)
        H.same({ w.Placed()[2], w.Booked(), w.Rows()[1].need }, { "1:5000", 1, 1 }, answer .. ": its buyout books one")
    end
end)

H.test("bid: refused, gone and unanswered: no bid counted, Bid waits for the next answer", function()
    local w = World()
    w.List(Auctions())
    w.Open(Sword())
    w.env.AuctionHouseUtil = { GetErrorText = function(err) return "error " .. err end }
    w.Click(2)
    w.ah.OtherBids(2, 858) -- (the next bid has to be 900)
    w.Press("bid")
    w.Answered()
    H.same({ w.Line(), w.Bid() }, { "The AH says: error 1. The list is checked before anything else is bought.", "300 (off)" }, "someone bid more: refused")
    w.Wait(3.5)
    H.same({ w.Bid(), #w.Placed() }, { "900", 1 }, "its new lowest bid")
    H.eq(w.Line(), "No bid placed: error 1. It is still listed: Bid tries it again.", "why")
    w.ah.OtherCancels(2)
    w.Press("bid")
    w.Answered()
    H.same({ w.Line(), w.Bid():match("off") }, { "The AH did not find that auction. The list is checked before anything else is bought.", "off" }, "not found")
    w.Wait(3.5)
    H.eq(w.Lines():find("300", 1, true), nil, "not listed any more")
    H.eq(w.Line():find("No bid placed: it is not listed any more, and your gold is still there.", 1, true), 1, w.Line())
    -- no word from the AH, but the bid's amount left your gold
    w.ah.o.bidAnswer = "none"
    w.Click(3)
    w.Press("bid")
    w.Wait(1)
    H.eq(w.Buy(), "Bidding... (off)", "it waits")
    w.Wait(6)
    H.same({ w.Lines():match("bid [^,]+"), w.Bid(), #w.Placed() }, { "bid 210/-*!", "210 (off)", 3 }, "your gold tells: it was taken")
    H.same({ w.Booked(), w.Rows()[1].need }, { 0, 2 }, "nothing bought")
    -- nothing tells at first; the list does
    w.Wait(3)
    w.ah.o.bidTellsMoney = false -- (no event of the gold either)
    w.Click(1)
    w.Press("bid")
    w.ah.o.lag = 12
    w.Wait(9)
    H.eq(w.Buy(), "Bidding... (off)", "it waits")
    w.ah.o.lag = 0
    w.Wait(3)
    H.same({ w.Lines():match("^[^,]+"), w.Line():sub(1, 4), #w.Placed() }, { "buy 525/5000*!", "Bid ", 4 }, "the list shows your bid: it was taken")
    -- the answer comes after the wait
    w.ah.OtherBids(1, 550) -- (you are outbid: the next bid has to be 577)
    w.Wait(1)
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    w.Wait(3)
    w.ah.o.bidAnswer, w.ah.nextLate.bid = "formatted", 10.3
    w.Press("bid")
    w.Wait(10.2)
    H.same({ w.Bid(), w.Line():sub(1, 21) }, { "577 (off)", "No answer from the AH" }, "the wait is over")
    w.Wait(0.2)
    H.same({ w.Lines():match("^[^,]+"), w.Bid(), w.Line():sub(1, 4) }, { "buy 577/5000*!", "577 (off)", "Bid " }, "a late answer counts")
end)

H.test("buy: a list the AH made before the click ended decides nothing, the next search does (FRV-1034)", function()
    local w = World()
    w.List({ { id = 1, buyout = 5000 }, { id = 2, buyout = 6000 } })
    w.Open(Sword())
    -- the server sells the auction, and its answer never comes: not even your gold tells (the test AH does nothing with a
    -- message it never answers, so both are done here)
    w.ah.nextLost.bid = true
    w.Press("buy")
    w.ah.OtherBuys(1)
    w.ah.money = w.ah.money - 5000
    w.Wait(9.8)
    H.eq(w.Buy(), "Buying... (off)", "it waits")
    -- somebody's search goes out before the wait ends, and its answer comes after it, with the list of before
    w.ah.o.lag, w.ah.nextLate.search = 12, 0.4
    local before = w.ah.fired.ITEM_SEARCH_RESULTS_UPDATED
    w.env.C_AuctionHouse.SendSearchQuery(w.env.C_AuctionHouse.MakeItemKey(SWORD, 22))
    local sent = w.Sent()
    w.Wait(0.3)
    H.eq(w.FM.PurchaseUndecided(K) ~= nil, true, "no answer")
    H.eq(w.ah.Until(function() return w.Sent() > sent end, 3), true, "(searched again)")
    H.eq(w.ah.fired.ITEM_SEARCH_RESULTS_UPDATED, before + 1, "(after the old list came)")
    w.ah.o.lag = 0 -- (the next search asks for the list as it is now)
    w.Wait(0)
    H.same({ w.Sent(), w.FM.PurchaseUndecided(K) ~= nil, w.Buy() }, { sent + 1, true, "Buy (off)" }, "the old list still showed it: that tells nothing")
    w.Press("buy")
    H.same(w.Placed(), { "1:5000" }, "nothing is bought")
    w.Wait(3)
    H.eq(w.FM.PurchaseUndecided(K), nil, "the next search tells")
    H.eq(w.Lines():find("5000", 1, true), nil, "it is not listed any more")
end)

H.test("bid: a notification that names no auction is the waiting bid's, never an earlier one's", function()
    for _, case in ipairs({ "refused", "noanswer" }) do
        local w = World()
        w.List(Auctions())
        w.Post({ id = 7, minBid = 250 })
        w.Open(Sword())
        w.Click(2)
        if case == "refused" then w.ah.OtherBids(2, 858) else w.ah.nextLost.bid = true end
        w.Press("bid")
        w.Wait(case == "refused" and 4 or 13)
        local function Placed()
            local ids = {}
            for _, line in ipairs(w.FM.R().buyLog or {}) do
                local f = w.FM.Split(line, ",")
                if f[2] == "b" and f[8] == "placed" then ids[#ids + 1] = f[4] end
            end
            return table.concat(ids, ",")
        end
        -- a bid on another auction, from Blizzard's own page
        w.ah.Settle()
        w.env.C_AuctionHouse.PlaceBid(7, 250)
        w.ah.Settle()
        H.same({ #w.ah.server.bids, w.ah.fired.AUCTION_HOUSE_SHOW_NOTIFICATION }, { 1, 1 }, case .. ": (taken, told without the auction)")
        H.same({ Placed(), w.Lines():find("*", 1, true) }, { "", nil }, case .. ": not the earlier bid's")
        -- the next bid's answer, told twice (the test AH tells it once: the second time by hand)
        w.ah.o.bidAnswer = "list"
        w.Click(3)
        w.Press("bid")
        w.Answered()
        w.env.FireEvent("AUCTION_HOUSE_SHOW_NOTIFICATION", 0)
        w.env.FireEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 0, "Gladius")
        H.same({ Placed(), w.Line():sub(1, 10) }, { "3", "Bid 2s 0c " }, case .. ": only the one that was taken")
    end
end)

H.test("bid: a call the client refuses or the game blocks", function()
    local w = World()
    w.List(Auctions())
    w.Open(Sword())
    w.Click(3)
    w.ah.raises.PlaceBid = "once"
    w.Press("bid")
    H.same({ w.Line(), #w.Placed() }, { "No bid placed: the client refused the call.", 1 }, "an error from the call")
    w.Wait(3)
    w.ah.nextBlocked.PlaceBid = "BLOCKED"
    w.Press("bid")
    w.Wait(1)
    H.same({ w.Bid(), w.Buy(), w.FM.PurchaseBlocked(), w.ah.nextBlocked.PlaceBid }, { "200 (off)", "Open in the AH", true, nil }, "blocked: off until /reload")
    w.Press("bid")
    H.eq(#w.Placed(), 1, "no further call")
end)

H.test("bid: a new answer, another row or auction, an amount the bar does not know: no bid at another number", function()
    local w = World()
    w.List(Auctions())
    w.Open(Sword(), { key = tostring(CLOTH), need = 5 })
    w.Click(2)
    -- someone bids: the untyped bid follows, and takes no click for a moment
    w.ah.OtherBids(2, 315) -- (the next bid has to be 330)
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    for _ = 1, 30 do
        w.Wait(0.1)
        if w.Bid():find("^330") then break end
    end
    H.eq(w.Bid(), "330 (off)", "the click meant for 300 counts for nothing")
    w.Wait(0.6)
    H.eq(w.Bid(), "330", "then it does")
    -- a typed one stays, with the reason once it is too low
    w.Type(340)
    w.ah.OtherBids(2, 381) -- (400)
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    w.Wait(2)
    H.same({ w.Bid(), w.Line() }, { "340 (off)", "The lowest bid on this auction is 4s 0c." }, "typed")
    w.Click(3)
    H.same({ w.Bid(), w.Bar().bidBox.copper:HasFocus() }, { "200", false }, "another auction: its own lowest bid")
    -- the box changed and the client has not told yet
    local box = w.Bar().bidBox
    local changed = box.changed
    box.changed = nil
    w.env.MoneyInputFrame_SetCopper(box, 250)
    w.Press("bid")
    H.same(w.Placed(), {}, "not at a number the bar did not take")
    box.changed = changed
    w.Wait(0.1)
    w.Click(3, "RightButton") -- unselected: none chosen
    H.same({ w.Bid(), w.Buy() }, { "-", "Buy (off)" }, "unchosen")
    w.Click(3)
    for _, row in ipairs(w.Rows()) do if row.key == tostring(CLOTH) then w.FM.BuySelect(row) end end
    w.Wait(2)
    H.same({ w.Bid(), w.Buy(), w.FM.BuyBidClick() }, { "-", "Buy 5", false }, "a stackable item takes none")
end)

H.test("bid: a variant's row lists and bids on its own auctions; the saved record and the Sell tab know no bids", function()
    local w = World({ items = VARIANTS })
    w.List({ { id = 1, minBid = 500, buyout = 5000, variant = GORILLA }, { id = 2, minBid = 300, variant = GORILLA }, { id = 3, minBid = 200, variant = BOAR } })
    local bonus = w.FM.GearBonusKey(w.FM.GearVariant(w.ah.Link(SWORD, GORILLA)))
    local row = { key = K, name = "Gladius of the Gorilla", need = 1, price = 5200, bonus = bonus }
    w.Open(row)
    w.Wait(3)
    H.eq(w.Lines(), "buy 500/5000!, bid 300/-", "the variant's own list")
    w.Open(Sword())
    w.Wait(3)
    H.eq(w.Lines(), "buy 500/5000!, bid 200/-, bid 300/-", "(the whole item checked)")
    w.Open(row)
    H.eq(w.Lines(), "buy 500/5000!, bid 300/-, others 1", "the Boar's only counted")
    H.eq(w.Info(), "1 listed, 1 without a buyout", "its own")
    w.Click(2)
    w.Press("bid")
    w.Wait(4)
    H.same({ w.Placed(), w.Lines() }, { { "2:300" }, "buy 500/5000, bid 315/-*!, others 1" }, "its bid")
    local record = w.FM.R().items[K]
    H.eq(tostring(record and record.q):find("315", 1, true), nil, "(not saved)")
    local lines = w.FM.SellListings({ key = K, at = w.env.clock, p = w.FM.live[K] })
    H.same({ #lines, lines[1].unit }, { 1, 5000 }, "Sell's panel: the priced one only")
end)

H.test("bid: whatever is clicked, typed and answered: one call per click, at the number shown, no bid booked (random)", function()
    local seed = tonumber(os.getenv("SEED") or "") or 735
    local runs = tonumber(os.getenv("RUNS") or "") or 12
    local bids = 0
    for run = 1, runs do
        math.randomseed(seed + run)
        local R = math.random
        local w = World({ seed = seed + run })
        local ah, nextID = w.ah, 1
        local function Add()
            local minBid, buyout = R(5) > 1 and R(50, 4000) or nil, nil
            if not minBid or R(2) == 1 then buyout = (minBid or 2000) + R(0, 3000) end
            w.Post({ id = nextID, minBid = minBid, buyout = buyout, own = R(6) == 1 or nil })
            nextID = nextID + 1
        end
        for _ = 1, 6 do Add() end
        local function Bought() -- the swords the server sold you
            local n = 0
            for _, b in ipairs(ah.server.bought) do if b.item == SWORD then n = n + 1 end end
            return n
        end
        ah.money = R(2000, 60000)
        w.Open(Sword(50), { key = tostring(CLOTH), need = 5 })
        local done = {}
        for step = 1, 90 do
            local what = R(16)
            done[#done + 1] = what
            local where = "seed " .. seed + run .. ", step " .. step .. " of " .. table.concat(done, " ")
            local rows = w.FM.AHPageView("buy").frame.buyPanel.box.rows or {}
            if what == 1 then
                Add()
            elseif what == 2 and #ah.server.Truth(SWORD) > 0 then
                local list = ah.server.Truth(SWORD)
                local a = list[R(#list)]
                local was = ah.server.BidAt(a.id)
                if a.owner == "me" then
                    if a.unit then ah.OtherBuys(a.id) end
                elseif R(3) == 1 then
                    ah.OtherCancels(a.id)
                elseif a.bid then
                    local amount = (was and was.least or a.bid) + R(1, 300)
                    if a.unit and amount >= a.unit then
                        ah.OtherBuys(a.id)
                    else
                        ah.OtherBids(a.id, amount)
                        if was and was.bidder == ME then ah.money = ah.money + was.amount end -- outbid: the mail is taken at once
                    end
                end
            elseif what == 3 or what == 4 then
                local frame = rows[R(math.max(1, #rows))]
                if frame and frame.line.auctionID then w.Click(frame.line.auctionID) end
            elseif what == 5 and w.Bar().bid:IsShown() and not w.FM.PurchasePending() then
                w.Type(R(1, 6000))
            elseif what == 6 then
                UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
            elseif what == 7 then
                w.Wait(R(1, 40) / 10)
            elseif what == 8 then
                ah.o.bidAnswer = ({ "notification", "formatted", "list", "completed", "none" })[R(5)]
                ah.o.lost.search = R(8) == 1 and 1 or nil
            elseif what == 9 and R(4) == 1 then
                w.Wait(R(50, 70))
            elseif what == 10 then
                local list = w.Rows()
                w.FM.BuySelect(list[R(#list)])
                w.Wait(0)
            else
                local which = R(5) == 1 and "buy" or "bid"
                local before, shown, off = #w.Placed(), w.Bid(), not w.Bar()[which].enabled
                local chosen
                for _, frame in ipairs(rows) do if frame.line.next then chosen = frame.line end end
                w.Press(which)
                local call = w.Placed()[before + 1]
                H.eq(#w.Placed() - before <= 1, true, "one call: " .. where)
                if call then
                    local id, amount = call:match("^(%d+):(%d+)$")
                    amount = tonumber(amount)
                    H.eq(off, false, "from a button that was on: " .. where)
                    H.eq(chosen and tostring(chosen.auctionID), id, "the auction that stood out: " .. where)
                    H.eq(chosen.state ~= "own" and amount <= ah.money, true, "never yours, within your gold: " .. where)
                    if which == "bid" then
                        bids = bids + 1
                        H.eq(tostring(amount), shown, "the number shown: " .. where)
                        H.eq(amount >= chosen.minBid and (not chosen.unit or amount < chosen.unit) and not chosen.myBid, true, "a bid: " .. where)
                        H.eq(w.FM.BuyBidClick(), false, "a double click: " .. where)
                    else
                        H.eq(amount, chosen.unit, "Buy takes the buyout: " .. where)
                    end
                end
            end
            for _, level in ipairs(w.FM.live[K] and w.FM.live[K].ladder or {}) do
                H.eq(type(level[1]) == "number" and level[1] > 0, true, "the ladder: " .. where)
            end
            -- purchases booked: the buyouts the server sold, never a bid (one on its way is not told yet)
            if not w.FM.PurchasePending() then H.eq(w.Booked() <= Bought(), true, "no bid booked: " .. where) end
        end
        w.Wait(12)
        H.eq(w.Booked(), Bought(), "every buyout, no bid: seed " .. seed + run)
    end
    H.eq(bids * 2 >= runs, true, "(the runs bid: " .. bids .. ")")
end)
