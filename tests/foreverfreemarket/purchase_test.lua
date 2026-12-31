-- ForeverFreeMarket trade/Purchase.lua: a purchase by your own click on the Buy tab (FRV-496), at the test Auction House
-- (tests/lib/test_ah.lua).
-- Rules:
--   * a commodity: one start per click; a quote at or under the total shown is confirmed at once; a dearer one whose
--     units can all be at or under Up to waits for the second click; units above Up to, more than your gold, another
--     purchase's quote, no quote, none available or a failure buy nothing, and the purchase is given back (Cancel) while
--     the server still holds it
--   * a quote that waits for the click ends when it runs out, at a fight, when another row is chosen; a click counts only
--     once its total showed for half a second, again after the total changed
--   * an item sold per auction: PlaceBid once per click; bought: the next of its row or the next auction is the one a
--     click buys; never yours, none above Up to, only the row's variant
--   * no answer or an error (FRV-1034): nothing else of the item is bought until its own answer, your gold or an answer to a
--     search sent after it tells; still listed there, a click buys it again; not found twice, the others are offered first;
--     no mark lasts; a call the client drops frees Buy at once
--   * a commodity's success is the tab's for its confirm's 15 s and 60 s more, and not once another caller confirmed one, or
--     started one in these 60 s (FRV-1039); an auction still listed after a purchase without a clear answer is the next one
--     for 60 s from its click, before a cheaper one (FRV-1178)
--   * a call the client does not take (FRV-1123) was not asked: any answer to a search sent since frees the auction when it
--     lists it, one sent a second after the click also tells that it is gone; two in a row for an item: PurchaseDeaf, until
--     one is taken or the item is asked for again
--   * one purchase at a time: none while the sniper's or Blizzard's waits or the answer to an earlier one is late, and the
--     sniper starts none and searches nothing while the tab's waits; the tab's answer is never taken for the sniper's
--   * a blocked call ends buying until /reload and does not stop the sniper
--   * what was bought leaves the prices shown until a newer answer; the purchase log has every purchase
-- What the live client does with these calls is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local Sn = require("ah_sniper")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/AHTraffic.lua", "scan/Auctionator.lua",
    "scan/Search.lua", "scan/SearchQueue.lua", "scan/sniper/", "trade/Crafts.lua", "trade/Cost.lua", "trade/Purchase.lua" }
local LEATHER, SWORD = 2318, 2488 -- a commodity and an item sold per auction
local CLOTH, SNIPED, GLOVES = 2589, 4304, 9401 -- another commodity, the one the sniper buys, another item sold per auction
local NOT_FOUND, HIGHER_BID, DATABASE = 4, 1, 10 -- the AH's errors

-- The files at an open AH, the sniper off. 16 frames a second, so whole seconds are met exactly
local function Load(options)
    local o = { start = false, frame = 1 / 16, items = AH.Goods({ [SNIPED] = "Thick Leather" }) }
    for k, v in pairs(options or {}) do o[k] = v end
    local w = Sn.World(FILES, o)
    local FM, env = w.FM, w.env
    FM.snipeWindowShown = nil
    w.Fire("PLAYER_LOGIN") -- the purchase log's hooks
    w.Fire("AUCTION_HOUSE_SHOW") -- the PlaceBid hook
    -- the Buying tab's part of an answer that was read (ui/buy/Frames.lua)
    FM.BuySearched = function(key, variant, sent)
        if not variant then FM.PurchaseListed(key) end
        FM.PurchaseSearched(key, variant, sent)
    end
    w.ended, w.stages = {}, {}
    function w.on(p)
        if p.result then w.ended[#w.ended + 1] = p.result else w.stages[#w.stages + 1] = p.stage end
        w.p = p
    end
    local function Click(fn, p)
        w.inClick = true
        local out = fn(p)
        w.inClick = nil
        return out
    end
    -- a click on Buy: units of leather at the total shown
    function w.Commodity(units, shown, upTo, more)
        local ladder = w.info and w.info.ladder
        local p = { key = tostring(LEATHER), itemID = LEATHER, units = units, shown = shown, upTo = upTo, owner = "buy", on = w.on,
            cap = FM.PurchaseCap(ladder, units, upTo), info = w.info }
        for k, v in pairs(more or {}) do p[k] = v end
        return Click(FM.PurchaseCommodity, p)
    end
    -- the server's price for what was started arrives: total for all units (nil: what is listed)
    function w.Quote(total, units, item)
        if total then w.Costs(item or LEATHER, units, total) end
        w.Till("COMMODITY_PRICE_UPDATED")
    end
    function w.Auction(id, buyout, listed, more)
        local p = { key = tostring(SWORD), auctionID = id, buyout = buyout, listed = listed or 1, owner = "buy", on = w.on }
        for k, v in pairs(more or {}) do p[k] = v end
        return Click(FM.PurchaseAuction, p)
    end
    -- the world runs until the event comes
    function w.Till(event, seconds)
        local before = w.fired[event] or 0
        H.eq(w.Until(function() return (w.fired[event] or 0) > before end, seconds or 10), true, "(" .. event .. " comes)")
    end
    function w.Cancelled() return #w.Calls("CancelCommoditiesPurchase") end
    -- others list swords at these prices, one auction each; their IDs
    function w.Swords(...)
        local ids = {}
        for i, unit in ipairs({ ... }) do ids[i] = w.OtherPosts(SWORD, unit).id end
        return unpack(ids)
    end
    -- the item is searched now and its answer read (scan/Search.lua); w.info is what the tab shows
    function w.Look(item)
        H.eq(w.Search(item or SWORD), true, "(the search is answered)")
        w.Run(0.625)
        w.info = FM.live[tostring(item or SWORD)]
    end
    -- n searches of swords by somebody else, at once: with a busy throttle one waits, and the next one takes its place
    function w.Others(n)
        for _ = 1, n do env.C_AuctionHouse.SendSearchQuery(env.C_AuctionHouse.MakeItemKey(SWORD, 22)) end
    end
    -- a commodity bought in Blizzard's own window
    function w.Blizzard(item, units)
        local ah = env.C_AuctionHouse
        w.OtherPosts(item, 30, units)
        ah.StartCommoditiesPurchase(item, units)
        w.Till("COMMODITY_PRICE_UPDATED")
        ah.ConfirmCommoditiesPurchase(item, units)
        w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    end
    -- gold that leaves by itself: the test AH takes it and answers in one moment, the client may tell them apart
    function w.Pay(amount)
        w.money = w.money - amount
        w.Fire("PLAYER_MONEY")
    end
    function w.CloseAH()
        w.open, FM.ahOpen = false, false
        w.Fire("AUCTION_HOUSE_CLOSED")
    end
    function w.OpenAH()
        w.open, FM.ahOpen = true, true
        w.Fire("AUCTION_HOUSE_SHOW")
    end
    return w
end

local function Info(ladder)
    local qty = 0
    for _, level in ipairs(ladder) do qty = qty + level[2] end
    return { t = 0, kind = "c", ladder = ladder, qty = qty, own = 0 }
end

-- An item's search answer: auctions { id, unit, qty, own, bonus }
local function Auctions(...)
    local list, ladder, qty, byBonus, aids = {}, {}, 0, {}, {}
    for _, a in ipairs({ ... }) do
        list[#list + 1] = { unit = a[2], qty = a[3], own = a[4] or nil, auctionID = not a[4] and a[1] or nil, bonus = a[5], link = "|Hitem|h" }
        if not a[4] then
            ladder[#ladder + 1] = { a[2], a[3] }
            qty = qty + a[3]
            aids[a[1]] = a[3]
            if a[5] then
                byBonus[a[5]] = byBonus[a[5]] or {}
                table.insert(byBonus[a[5]], { a[2], a[3] })
            end
        end
    end
    return { t = 0, kind = "i", list = list, ladder = ladder, qty = qty, own = 0, bonus = byBonus, aids = aids }
end

H.test("purchase: a quote is judged by the total shown, Up to and your gold", function()
    local w = Load()
    local FM = w.FM
    -- 5 at 100, 10 at 110, 20 at 150: 8 units shown for 830, up to 120
    local ladder = { { 100, 5 }, { 110, 10 }, { 150, 20 } }
    local cap = FM.PurchaseCap(ladder, 8, 120)
    H.eq(cap, 8 * 110, "8 units cost at most 8 of the dearest offers at or under 120")
    local p = { units = 8, shown = 830, cap = cap, upTo = 120 }
    local function Judge(total, gold, unit) return FM.PurchaseJudge(p, unit or math.floor(total / 8), total, gold or 100000) end
    H.same({ Judge(830) }, { "confirm" }, "the total shown")
    H.same({ Judge(800) }, { "confirm" }, "cheaper")
    H.same({ Judge(831) }, { "click" }, "1c more: your second click")
    H.same({ Judge(880) }, { "click" }, "all of them at 110")
    H.same({ Judge(881) }, { nil, "dearer" }, "a mix that may hold units at 150")
    H.same({ Judge(960) }, { "click" }, "all at 120, one price at Up to: new listings the search did not show")
    H.same({ Judge(968) }, { nil, "dearer" }, "one price above Up to")
    H.same({ Judge(850, 849) }, { nil, "gold" }, "more than your gold")
    H.same({ Judge(830, nil, 99) }, { nil, "stray" }, "another purchase's quote: its unit is not this total's")
    H.same({ FM.PurchaseJudge(p, nil, nil, 1) }, { nil, "noquote" }, "nothing readable")
    H.same({ FM.PurchaseJudge({ units = 8, shown = 830 }, 1000, 8000, 100000) }, { "click" }, "no Up to: your second click decides")
end)

H.test("purchase: a commodity at one click, at a second one when the price moved up, none above Up to", function()
    local w = Load()
    local FM, env = w.FM, w.env
    w.info = Info({ { 100, 5 }, { 110, 10 }, { 150, 20 } })
    H.eq(w.Commodity(8, 830, 120), true, "the click starts it")
    H.same(w.Started(), { { LEATHER, 8 } }, "once, by item ID and units")
    H.eq(w.Commodity(8, 830, 120), false, "a second click before the answer starts nothing")
    H.eq(FM.SearchHeld(), "purchase", "the searches wait: the confirm goes first")
    w.Quote(830, 8)
    H.same(w.Confirmed(), { { LEATHER, 8 } }, "confirmed in the quote's event")
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(w.ended, { "bought" }, "bought")
    H.same({ #w.Started(), #w.Confirmed(), w.Cancelled(), #w.bought }, { 1, 1, 0, 1 }, "one start, one confirm, no cancel")
    local buys = FM.R().buys
    H.eq(buys[#buys], string.format("%d,%d,8,830,Tester", env.clock, LEATHER), "in the purchase log")
    -- dearer, within Up to: the second click
    w.info = Info({ { 100, 5 }, { 110, 10 } })
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    H.eq(#w.Confirmed(), 1, "not confirmed by itself")
    H.same({ FM.PurchasePending().stage, FM.PurchasePending().quote }, { "click", 870 }, "it waits for your click at the new total")
    H.eq(FM.SearchHeld() ~= "purchase", true, "the searches go on meanwhile")
    -- (the test AH sends one price per start: another one while it waits is told by hand)
    local function Again(total) w.Fire("COMMODITY_PRICE_UPDATED", math.floor(total / 8), total) end
    Again(800)
    H.same({ #w.Confirmed(), FM.PurchasePending().quote }, { 1, 800 }, "a new quote while it waits never confirms itself")
    H.same({ FM.PurchaseReady(), FM.PurchaseConfirm() }, { false, false }, "a double click does not take a total it could not read")
    w.Run(0.4)
    H.eq(FM.PurchaseReady(), false, "not before half a second")
    Again(800)
    w.Run(0.2)
    H.eq(FM.PurchaseReady(), true, "the same total again does not start it over")
    Again(840)
    H.eq(FM.PurchaseConfirm(), false, "another total does")
    local stages = #w.stages
    w.Run(0.6)
    H.eq(#w.stages, stages + 1, "the tab hears that the click counts now")
    H.eq(FM.PurchaseConfirm(), true, "the second click")
    H.eq(#w.Confirmed(), 2, "confirms")
    w.List(LEATHER, {}) -- somebody was faster
    w.Till("COMMODITY_PURCHASE_FAILED")
    H.eq(w.ended[2], "failed", "the server refused it")
    H.eq(FM.PurchaseConfirm(), false, "nothing waits any more")
    -- above Up to: nothing
    w.Commodity(8, 830, 120)
    w.Quote(1200, 8)
    H.same({ w.ended[3], #w.Confirmed(), w.Cancelled(), FM.PurchasePending() }, { "dearer", 2, 1, nil }, "refused and given back")
    H.eq(FM.PurchaseHeld(), nil, "the next one may start")
    -- more than your gold
    w.money = 850
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    H.same({ w.ended[4], #w.Confirmed() }, { "gold", 2 }, "your gold")
end)

H.test("purchase: no quote, none available, a quote that runs out, a fight, another row chosen", function()
    local w = Load()
    local FM = w.FM
    w.info = Info({ { 100, 5 }, { 110, 10 } })
    w.Commodity(8, 830, 120) -- (nobody lists any now)
    w.Till("COMMODITY_PRICE_UNAVAILABLE")
    H.same({ w.ended[1], w.Cancelled() }, { "unavailable", 1 }, "the units are gone")
    w.Settle()
    w.nextLate.quote = 8
    w.Commodity(8, 830, 120)
    w.Run(5)
    H.same({ w.ended[2], w.Cancelled() }, { "noquote", 2 }, "no price within 5 s")
    H.eq(FM.PurchaseHeld(), "the price of a cancelled purchase may still come, at most 30 s more", "its late quote would be taken for the next one's")
    H.eq(w.Commodity(8, 830, 120), false, "so none starts")
    w.Quote(830, 8)
    H.same({ FM.PurchaseHeld(), #w.Confirmed() }, { nil, 0 }, "it came and bought nothing")
    -- the quote runs out before the second click
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    w.Run(59)
    H.eq(FM.PurchasePending().stage, "click", "it lasts as long as the client says")
    w.Run(1.5)
    H.eq(w.ended[3], "expired", "run out")
    -- a fight
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    w.combat = true
    w.Fire("PLAYER_REGEN_DISABLED")
    H.eq(w.ended[4], "combat", "a fight gives it up")
    H.eq(w.Commodity(8, 830, 120), false, "none starts in combat")
    H.eq(w.Auction(1, 500), false, "no auction either")
    w.combat = false
    -- another row
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    FM.PurchaseStop()
    H.same({ w.ended[5], #w.Confirmed() }, { "stopped", 0 }, "nothing of all this bought anything")
    -- the AH closed
    w.Commodity(8, 830, 120)
    w.CloseAH()
    H.eq(w.ended[6], "closed", "the AH closed")
end)

H.test("purchase: a confirm without an answer keeps the next one waiting; its late answer is still yours", function()
    local w = Load()
    local FM = w.FM
    w.info = Info({ { 100, 50 } })
    w.nextLate.confirm = 26
    w.Commodity(8, 800, 120)
    w.Quote(800, 8)
    w.Run(15)
    H.eq(w.ended[1], "noanswer", "15 s without an answer")
    H.same({ FM.PurchaseHeld(), FM.PurchaseAnswers() }, { "the answer to an earlier purchase is late, at most 30 s more", true }, "the next one waits")
    w.Run(10)
    H.eq(FM.PurchaseHeld(), "the answer to an earlier purchase is late, at most 20 s more", "the line counts down")
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended, FM.PurchaseHeld() }, { { "noanswer", "bought" }, nil }, "it came: bought after all")
    H.eq(#FM.R().buys, 1, "logged once")
end)

-- FRV-1041: a hold ends when the outcome shows
H.test("purchase: a confirm without an answer holds the next one until your gold or a newer list tells what it did", function()
    local function Lost()
        local w = Load()
        w.info = Info({ { 100, 50 } })
        w.nextLost.confirm = true
        w.Commodity(8, 800, 120)
        w.Quote(800, 8)
        return w, w.FM, w.env
    end
    local function Late()
        local w, FM, env = Lost()
        w.Run(15)
        H.same({ w.ended, FM.PurchaseHeld() ~= nil }, { { "noanswer" }, true }, "no answer: the next one waits")
        return w, FM, env
    end
    -- the item's list, asked for after the confirm, and your gold is all there
    local w, FM, env = Late()
    FM.PurchaseSearched("2318", nil, env.GetTime() - 15)
    H.eq(FM.PurchaseHeld() ~= nil, true, "a list asked for with the confirm tells nothing")
    w.OtherPosts(CLOTH, 50, 20)
    w.Look(CLOTH)
    H.eq(FM.PurchaseHeld() ~= nil, true, "nor does another item's")
    w.Look(LEATHER)
    H.same({ w.ended, FM.PurchaseHeld() }, { { "noanswer", "lost" }, nil }, "not bought: Buy is free")
    -- gold less by exactly the quote
    w, FM = Late()
    w.Pay(800)
    H.same({ w.ended, FM.PurchaseHeld() }, { { "noanswer", "bought" }, nil }, "bought")
    -- other gold that left: nobody can tell any more
    w, FM = Late()
    w.Pay(5)
    w.Look(LEATHER)
    H.same({ w.ended, FM.PurchaseHeld() ~= nil }, { { "noanswer" }, true }, "it waits its time")
    w.Run(30)
    H.eq(FM.PurchaseHeld(), nil, "no longer than the line said")
    -- the gold leaves while the confirm still waits: its own answer has 2 s more
    w, FM = Lost()
    w.Pay(800)
    w.Run(1.9)
    H.same(w.ended, {}, "its answer may come")
    w.Run(0.2)
    H.same({ w.ended, FM.PurchaseHeld() }, { { "bought" }, nil }, "paid for")
    -- it leaves in the last 2 s of the wait: bought when the wait is over (FRV-1194)
    w, FM = Lost()
    w.Run(14)
    w.Pay(800)
    w.Run(0.9)
    H.same(w.ended, {}, "its answer may still come")
    w.Run(0.2)
    H.same({ w.ended, FM.PurchaseHeld() }, { { "bought" }, nil }, "not \"no answer\"")
    w.Run(5)
    H.same(w.ended, { "bought" }, "ended once")
end)

-- FRV-1041: the next purchase can start while the log still waits for the answer of one that ended without it
H.test("purchase: after a confirm that ended without its answer the log has the next purchase's own item, units and price", function()
    local function Lines(FM)
        local out = {}
        for i, line in ipairs(FM.R().buys or {}) do out[i] = line:match("^%d+,([^,]+,%d+,%d+)") end
        return out
    end
    -- 8 leather for 800, to its confirm, whose answer takes `late` seconds (nil: it never comes)
    local function Leather(late)
        local w = Load({ confirmKeepsQuote = true })
        w.info = Info({ { 100, 50 } })
        w.nextLate.confirm, w.nextLost.confirm = late, not late or nil
        w.Commodity(8, 800, 120)
        w.Quote(800, 8)
        return w, w.FM
    end
    -- then 20 cloth for 1000, answered
    local function Cloth(w)
        H.eq(w.Commodity(20, 1000, 60, { key = tostring(CLOTH), itemID = CLOTH, cap = 1200 }), true, "the next purchase starts")
        w.Quote(1000, 20, CLOTH)
        w.Till("COMMODITY_PURCHASE_SUCCEEDED")
        H.eq(w.ended[#w.ended], "bought", "and is bought")
    end
    local OWN, FIRST = CLOTH .. ",20,1000", LEATHER .. ",8,800"
    -- the list told that it was not bought
    local w, FM = Leather(25)
    w.Run(16)
    w.Look(LEATHER)
    H.eq(w.ended[2], "lost", "not bought")
    Cloth(w)
    H.same(Lines(FM), { OWN }, "after lost")
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(Lines(FM), { OWN, FIRST }, "the first one's answer after all is logged as its own")
    -- its time ran out: nobody looks meanwhile
    w, FM = Leather()
    w.Run(46)
    Cloth(w)
    H.same(Lines(FM), { OWN }, "after its time")
    -- the client dropped it: it waited for the throttle and a newer call took its place
    w, FM = Leather()
    w.nextLost.confirm = nil
    w.Others(1)
    H.eq(w.ended[1], "dropped", "never asked")
    Cloth(w)
    H.same(Lines(FM), { OWN }, "after a dropped one")
    -- your gold told that it was bought: late, while it waits, and in the last 2 s of the wait (FRV-1194)
    for _, wait in ipairs({ 16, 1, 14 }) do
        w, FM = Leather()
        w.Run(wait)
        w.Pay(800)
        w.Run(2.1)
        H.same({ w.ended[#w.ended], Lines(FM) }, { "bought", { FIRST } }, "logged by its gold")
        Cloth(w)
        H.same(Lines(FM), { FIRST, OWN }, "then the next one")
        w.Fire("COMMODITY_PURCHASE_SUCCEEDED") -- (by hand: the test AH has no answer apart from its gold)
        H.same(Lines(FM), { FIRST, OWN }, "its own answer after that logs nothing twice")
    end
end)

H.test("purchase: a \"bought\" after the list said no is heard until another purchase is started", function()
    local function Lost()
        local w = Load({ confirmKeepsQuote = true })
        w.info = Info({ { 100, 50 } })
        w.nextLate.confirm = 25
        w.Commodity(8, 800, 120)
        w.Quote(800, 8)
        w.Run(16)
        w.Look(LEATHER)
        H.same({ w.ended, w.FM.PurchaseHeld() }, { { "noanswer", "lost" }, nil }, "Buy is free")
        return w, w.FM, w.env
    end
    local w, FM, env = Lost()
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended[3], #FM.R().buys }, { "bought", 1 }, "bought after all, logged once")
    w.Fire("COMMODITY_PURCHASE_SUCCEEDED") -- (one that belongs to nothing)
    H.eq(#w.ended, 3, "told once")
    -- somebody else's purchase since: the answer may be that one's
    w, FM, env = Lost()
    env.C_AuctionHouse.StartCommoditiesPurchase(CLOTH, 5)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(w.ended, { "noanswer", "lost" }, "not taken for it")
end)

H.test("purchase: a commodity's call the client drops was never asked, nothing waits for it", function()
    local w = Load()
    local FM = w.FM
    w.info = Info({ { 100, 50 } })
    w.Others(1)
    w.Commodity(8, 800, 120) -- it waits for the throttle, and a newer call takes its place
    w.Others(1)
    H.same({ w.ended, FM.PurchaseHeld() }, { { "dropped" }, nil }, "the start: no price can come")
    w.Settle()
    w.Commodity(8, 800, 120)
    w.Quote(800, 8)
    w.Others(1)
    H.same({ w.ended, FM.PurchaseHeld(), w.Cancelled() }, { { "dropped", "dropped" }, nil, 1 }, "the confirm: its price is given back")
    H.eq(#w.bought, 0, "neither bought anything")
    -- the confirm dropped while its call runs: the price's own answer still holds the throttle
    w.Settle()
    w.Commodity(8, 800, 120)
    w.nextDrop = true
    w.Quote(800, 8)
    H.same({ #w.Confirmed(), w.ended[3], FM.PurchasePending(), FM.PurchaseHeld(), w.Cancelled() }, { 2, "dropped", nil, nil, 2 },
        "during the confirm's call: free at once, its price given back")
    -- one that was sent has its answer coming: that event is another request's
    w.Settle()
    w.Commodity(8, 800, 120)
    local dropped = w.fired.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED
    w.Others(2)
    H.eq(w.fired.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED, dropped + 1, "(one of the two others is dropped)")
    H.eq(FM.PurchasePending() ~= nil, true, "it goes on")
end)

H.test("purchase: a success is the tab's only while its confirm waits and nobody else's purchase came since (FRV-1039)", function()
    -- 10 for 1000, to its confirm
    local function Asked(options)
        local w = Load(options)
        w.info = Info({ { 100, 50 } })
        w.Commodity(10, 1000, 200)
        return w, w.FM, w.env
    end
    -- a confirm without an answer
    local function Late()
        local w, FM, env = Asked()
        w.nextLost.confirm = true
        w.Quote(1000, 10)
        w.Run(15)
        H.same(w.ended, { "noanswer" }, "no answer")
        return w, FM, env
    end
    -- ten minutes later, at another visit, a purchase in Blizzard's own window (q2b3 of FRV-1035)
    local w, FM, env = Late()
    w.CloseAH()
    w.Run(600)
    w.OpenAH()
    w.Blizzard(CLOTH, 5)
    H.same(w.ended, { "noanswer" }, "not the tab's")
    -- a minute later at the same visit
    w, FM, env = Late()
    w.Run(61)
    w.Fire("COMMODITY_PURCHASE_SUCCEEDED") -- (by hand: one whose start nobody saw)
    H.same({ w.ended, FM.PurchaseAnswers(), FM.PurchaseHeld() }, { { "noanswer" }, false, nil }, "its time is over by itself")
    -- another caller's meanwhile
    w, FM, env = Late()
    w.OtherPosts(CLOTH, 30, 5)
    env.C_AuctionHouse.StartCommoditiesPurchase(CLOTH, 5)
    H.same({ FM.PurchaseAnswers(), FM.PurchaseHeld() }, { false, "the answer to an earlier purchase is late, at most 30 s more" }, "the next answer may be that one's")
    w.Till("COMMODITY_PRICE_UPDATED")
    env.C_AuctionHouse.ConfirmCommoditiesPurchase(CLOTH, 5)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(w.ended, { "noanswer" }, "nobody knows whose it is")
    w.Run(61)
    H.eq(FM.PurchaseHeld(), nil, "and Buy is free after its time")
    -- while the confirm waits: one only started cannot be answered as bought, a confirmed one can
    for _, confirmed in ipairs({ false, true }) do
        w, FM, env = Asked({ confirmKeepsQuote = true })
        w.nextLate.confirm = 8 -- (the AH takes the other one's calls after 5 s)
        w.Quote(1000, 10)
        w.Run(1)
        w.OtherPosts(CLOTH, 30, 5)
        env.C_AuctionHouse.StartCommoditiesPurchase(CLOTH, 5)
        w.Till("COMMODITY_PRICE_UPDATED")
        if confirmed then env.C_AuctionHouse.ConfirmCommoditiesPurchase(CLOTH, 5) end
        w.Till("COMMODITY_PURCHASE_SUCCEEDED")
        H.eq(w.bought[1].item, confirmed and CLOTH or LEATHER, "(whose success it is)")
        H.same(w.ended, not confirmed and { "bought" } or {}, confirmed and "another one confirmed" or "another one started")
    end
end)

H.test("purchase: what was bought leaves the prices shown until an answer asked for after it (FRV-1040)", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(LEATHER)
    w.List(LEATHER, { { 100, 5 }, { 110, 10 }, { 150, 20 } })
    w.Look(LEATHER)
    local info = w.info
    H.eq(FM.PurchaseView(key, info), info, "nothing bought: the answer itself")
    w.Commodity(8, 830, 120)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    local view = FM.PurchaseView(key, info)
    H.same({ view.ladder, view.qty }, { { { 110, 7 }, { 150, 20 } }, 27 }, "the 8 cheapest are yours now")
    H.same(info.ladder, { { 100, 5 }, { 110, 10 }, { 150, 20 } }, "the answer is left as it came")
    w.Run(1)
    local between = env.clock
    w.Run(1)
    w.Commodity(7, 770, 120)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(FM.PurchaseView(key, info).ladder, { { 150, 20 } }, "a second purchase on the same answer too")
    local late = Info({ { 100, 5 }, { 110, 10 }, { 150, 20 } })
    late.sent = info.sent + 0.5
    H.same(FM.PurchaseView(key, late).ladder, { { 150, 20 } }, "read after them, asked for before: it knows of neither")
    local one = Info({ { 110, 7 }, { 150, 20 } })
    one.sent = between
    H.same(FM.PurchaseView(key, one).ladder, { { 150, 20 } }, "asked for between the two: only the second one's units are taken off")
    w.Look(LEATHER)
    H.same(w.info.ladder, { { 150, 20 } }, "(what the AH has left)")
    H.eq(FM.PurchaseView(key, w.info), w.info, "one asked for after them counts as it is")
end)

H.test("purchase: one auction per click, the cheapest under Up to first, never yours, never another variant", function()
    local w = Load()
    local FM = w.FM
    local key = tostring(SWORD)
    local mine = w.MyAuction(SWORD, 400).id
    local a, b, c, d = w.Swords(500, 520, 600, 900)
    w.Look()
    -- (the variants and a row of two are made by hand: the test AH lists each auction by itself and knows no "of the ...")
    local info = Auctions({ mine, 400, 1, true }, { a, 500, 2, false, "b1" }, { b, 520, 1, false, "b2" }, { c, 600, 1, false, "b1" },
        { d, 900, 1, false, "b1" })
    FM.live[key] = info
    local function Next(upTo, bonus)
        local e = FM.PurchaseNext(FM.PurchaseView(key, info), upTo, bonus)
        return e and (e.auctionID .. "x" .. e.qty) or nil
    end
    H.same({ Next(700), Next(700, "b2"), Next(450) }, { a .. "x2", b .. "x1", nil }, "the cheapest; of a variant; yours at 400 is none")
    local ids = {}
    for i, e in ipairs(FM.PurchaseAuctions(FM.PurchaseView(key, info), "b1")) do ids[i] = e.auctionID end
    H.same(ids, { a, c, d }, "every auction of a variant that can be bought")
    H.eq(w.Auction(a, 500, 2), true, "the click")
    H.same({ #w.Calls("PlaceBid"), w.Calls("PlaceBid")[1].args }, { 1, { a, 500 } }, "PlaceBid with its ID and its buyout, once")
    H.eq(w.Auction(a, 500, 2), false, "a second click before the answer does nothing")
    w.Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 99) -- (it belongs to nothing asked here)
    H.eq(#w.ended, 0, "another auction's answer")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.same({ w.ended[1], Next(700), FM.ItemBoughtSince(key, 0) }, { "bought", a .. "x1", 1 }, "one of the two bought, and counted")
    -- the row's second one, answered by hand: at the test AH its ID is gone with the first
    w.nextLost.bid = true
    w.Auction(a, 500, 2)
    w.Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", a)
    H.eq(Next(700), b .. "x1", "the row is empty: the next one")
    H.eq(FM.PurchaseView(key, info).ladder[1][1], 520, "and the cheapest price")
    -- a new answer shows the row with what is left of it
    info = Auctions({ a, 500, 1, false, "b1" }, { b, 520, 1, false, "b2" })
    H.eq(Next(700), a .. "x1", "its quantity changed: what the AH says counts")
end)

---------------------------------------------------------------- a PlaceBid that ended without its answer (FRV-1034)

local function NextOf(w)
    local e = w.FM.PurchaseNext(w.FM.PurchaseView(tostring(SWORD), w.info), 700)
    return e and e.auctionID
end

H.test("purchase: no answer: nothing of the item is bought until a newer search tells; still listed, the same auction can be bought", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    local a, b = w.Swords(500, 520, 540)
    local gloves = w.OtherPosts(GLOVES, 300).id
    w.Look()
    w.nextLost.bid = true
    w.Auction(a, 500)
    w.Run(9.9)
    H.eq(#w.ended, 0, "it waits")
    w.Run(0.2)
    H.same({ w.ended[1], FM.PurchasePending(), FM.PurchaseUndecided(key).how, (FM.AuctionTried(a)) }, { "noanswer", nil, "noanswer", "noanswer" }, "no answer is not gone")
    H.same({ w.Auction(b, 520), w.Auction(a, 500), #w.Calls("PlaceBid") }, { false, false, 1 }, "no other auction and not the same one: it may be yours already")
    H.eq(w.Auction(b, 520, 1, { owner = "upgrade" }), false, "from no window")
    w.Search(GLOVES)
    H.eq(w.Auction(gloves, 300, 1, { key = tostring(GLOVES) }), true, "another item can be bought")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    FM.PurchaseSearched(key, nil, env.clock - 5)
    H.eq(FM.PurchaseUndecided(key) ~= nil, true, "an answer to a search older than the end of the wait tells nothing")
    w.Look()
    H.same({ w.ended[#w.ended], w.p.first, FM.PurchaseUndecided(key), (FM.AuctionTried(a)), NextOf(w) }, { "again", "noanswer", nil, "again", a },
        "a newer one still lists it: not bought, and offered again")
    H.eq(w.Auction(a, 500), true, "a click buys it, without /reload")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.same({ w.ended[#w.ended], (FM.AuctionTried(a)), FM.ItemBoughtSince(key, 0), NextOf(w) }, { "bought", nil, 1, b }, "bought once")
end)

H.test("purchase: while a late answer can still come the same auction goes before a cheaper one that came meanwhile (FRV-1178)", function()
    local key = tostring(SWORD)
    -- a click on the first of two that gets no answer, then a cheaper one is listed; the time of the click
    local function Undecided()
        local w = Load()
        local a, b = w.Swords(500, 520)
        w.Look()
        local at = w.env.clock
        w.nextLost.bid = true
        w.Auction(a, 500)
        w.Run(10.1)
        local new = w.Swords(450)
        w.Look()
        return w, a, b, new, at
    end
    local w, a, b, new, at = Undecided()
    H.same({ NextOf(w), w.FM.PurchaseAgain(a), w.FM.PurchaseAgain(new) }, { a, true, false }, "not the cheaper one")
    H.eq(w.Auction(a, 500), true, "tried again")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.same({ w.ended[#w.ended], w.FM.ItemBoughtSince(key, 0), NextOf(w) }, { "bought", 1, new }, "one bought, then the cheapest")
    -- the AH closed and opened meanwhile
    w, a, b, new, at = Undecided()
    w.CloseAH()
    w.OpenAH()
    H.eq(NextOf(w), a, "a new visit changes nothing")
    -- a minute after the click no answer is heard any more
    w.Run(at + 59.5 - w.env.clock)
    H.eq(NextOf(w), a, "not yet a minute")
    w.Run(1)
    H.eq(NextOf(w), new, "the cheapest again")
    -- above Up to, and no longer listed
    w, a, b, new = Undecided()
    H.eq(w.FM.PurchaseNext(w.info, 480).auctionID, new, "never above Up to")
    w.OtherBuys(a)
    w.Look()
    H.eq(NextOf(w), new, "sold: another one can be bought")
    -- a click the client did not take asked for nothing
    w = Load()
    a, b = w.Swords(500, 520)
    w.Look()
    w.nextMute.bid = true
    w.Auction(a, 500)
    w.Run(0.1)
    H.eq(w.ended[1], "nottaken", "(not taken)")
    new = w.Swords(450)
    w.Look()
    H.eq(NextOf(w), new, "nothing can come of it")
end)

-- Two swords, a click on the first one at a server that never answers it
local function Unanswered(first, second)
    local w = Load()
    local a, b = w.Swords(first or 500, second or 520)
    w.Look()
    w.nextLost.bid = true
    w.Auction(a, 500)
    return w, a, b
end

H.test("purchase: no answer, then bought late: by its own answer, by your gold, or gone from the list", function()
    local key = tostring(SWORD)
    -- its own answer, however late, while it is not decided
    local w = Load()
    local a, b = w.Swords(500, 520)
    w.Look()
    w.nextLate.bid = 130
    w.Auction(a, 500)
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED", 131)
    H.same({ w.ended, w.FM.PurchaseUndecided(key), w.FM.ItemBoughtSince(key, 0), NextOf(w) }, { { "noanswer", "bought" }, nil, 1, b }, "its late answer")
    -- your gold: less by exactly its price
    w, a = Unanswered()
    w.Run(11)
    w.Pay(30)
    H.eq(w.FM.PurchaseUndecided(key) ~= nil, true, "another amount is something else")
    w.Pay(500)
    H.same({ w.ended, w.FM.PurchaseUndecided(key), w.FM.ItemBoughtSince(key, 0) }, { { "noanswer", "bought" }, nil, 1 }, "its price left your gold")
    w.Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", a) -- (by hand, as its gold)
    H.same({ #w.ended, w.FM.ItemBoughtSince(key, 0) }, { 2, 1 }, "its own answer after that counts no second one")
    -- during the wait: 2 s for the own answer, then the gold is taken for it; an error meanwhile is another action's
    w = Unanswered()
    w.Pay(500)
    w.ForeignError(NOT_FOUND)
    H.eq(#w.ended, 0, "paid: no error is its answer")
    w.Run(2)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "bought" }, 1 }, "paid, no answer: bought")
    -- gold that left with another purchase tells nothing of this one
    w, a, b = Unanswered()
    w.Run(11)
    local gloves = w.OtherPosts(GLOVES, 500).id
    w.Search(GLOVES)
    w.Auction(gloves, 500, 1, { key = tostring(GLOVES) })
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.FM.PurchaseUndecided(key) ~= nil, true, "the other purchase's gold")
    w.OtherBuys(a)
    w.Look()
    H.same({ w.ended[#w.ended], w.p.sure, NextOf(w) }, { "lost", false, b }, "not listed any more: gone, nobody knows to whom")
    -- not listed and the gold still there: someone else has it
    w, a, b = Unanswered()
    w.Run(10)
    w.OtherBuys(a)
    w.Look()
    H.same({ w.ended, w.p.sure, w.FM.ItemBoughtSince(key, 0), NextOf(w) }, { { "noanswer", "lost" }, true, 0, b }, "not listed, not paid: the next one")
end)

H.test("purchase: gold that could be another purchase's, or left away from the AH, books nothing and proves nothing", function()
    local key = tostring(SWORD)
    local function Result(w) return { w.ended[#w.ended], w.p.sure, w.FM.ItemBoughtSince(key, 0) } end
    -- the same amount paid to a trainer after the AH closed
    local w, a, b = Unanswered()
    w.Run(11)
    w.CloseAH()
    w.Pay(500)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "noanswer" }, 0 }, "away from the AH: not taken for it")
    w.OpenAH()
    w.OtherBuys(a)
    w.Look()
    H.same(Result(w), { "lost", false, 0 }, "nor is your gold said to be still there")
    -- at the AH, but long after the click
    w = Unanswered()
    w.Run(61)
    w.Pay(500)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "noanswer" }, 0 }, "a minute later: not taken for it")
    -- two of one price: the first bought late while the second waits (its auction has left, its gold and its answer are by hand)
    local d
    w, a, d = Unanswered(500, 500)
    w.Run(10)
    w.OtherBuys(a)
    w.Look()
    H.eq(w.ended[2], "lost", "(the first is not listed)")
    w.nextRefuse.bid = NOT_FOUND
    w.Auction(d, 500)
    w.Pay(500)
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    w.Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", a)
    w.Run(3)
    H.same({ w.ended[3], w.ended[4], w.ended[5], w.FM.ItemBoughtSince(key, 0) }, { "gone", "bought", nil, 1 }, "one paid, one booked")
    w.OtherBuys(d)
    w.Swords(900) -- (a list without any auction counts only after a browse search of the item, scan/Search.lua)
    w.Look()
    H.same(Result(w), { "lost", false, 1 }, "the second is not booked by the first one's gold")
    -- its own answer first, its gold after the next click (both by hand)
    w, a, d = Unanswered(500, 500)
    w.OtherBuys(a)
    w.Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", a)
    w.nextRefuse.bid = NOT_FOUND
    w.Auction(d, 500)
    w.Pay(500)
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    w.Run(3)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "bought", "gone" }, 1 }, "the first one's gold")
    w.OtherBuys(d)
    w.Swords(900) -- (a list without any auction counts only after a browse search of the item, scan/Search.lua)
    w.Look()
    H.same(Result(w), { "lost", true, 1 }, "and none left for the second")
    b = w.Swords(520)
    w.Look()
    w.nextLost.bid = true
    w.Auction(b, 520)
    w.Pay(520)
    w.Run(2)
    H.same({ w.ended[4], w.FM.ItemBoughtSince(key, 0) }, { "bought", 2 }, "(the next one's own gold counts)")
    -- a purchase asked elsewhere just before the click
    for _, before in ipairs({ 1, 11 }) do
        w = Load()
        a = w.Swords(500, 520)
        w.Look()
        w.nextLost.bid = true
        w.env.C_AuctionHouse.PlaceBid(99, 500) -- on Blizzard's own page, its gold not gone yet
        w.Run(before)
        w.nextLost.bid = true
        H.eq(w.Auction(a, 500), true, "(the click goes out)")
        w.Pay(500)
        w.Run(3)
        H.same(w.ended, before == 11 and { "bought" } or {}, before .. " s before it")
    end
    -- more left in one go than its price
    w, a = Unanswered()
    w.Pay(530)
    w.Run(10)
    w.OtherBuys(a)
    w.Look()
    H.same(Result(w), { "lost", false, 0 }, "its price may be in it")
end)

H.test("purchase: the answer of one variant decides nothing about an auction of another, whose rows are from before", function()
    local w, FM, env, a, b
    local key = tostring(SWORD)
    -- the item's entry after a search of one variant: its rows new, the other's as they were (scan/Search.lua WithVariant), by
    -- hand: the test AH knows no "of the ..."
    local function Told(bonus, ...)
        w.info = Auctions(...)
        w.info.t = env.clock
        FM.live[key] = w.info
        FM.PurchaseSearched(key, bonus, env.clock)
    end
    local function Row(id, unit, bonus) return { id, unit, 1, nil, bonus } end
    local function Both()
        w = Load()
        FM, env = w.FM, w.env
        a, b = w.Swords(500, 520)
        w.Look()
        Told(nil, Row(a, 500, "a"), Row(b, 520, "b"))
        w.nextLost.bid = true
    end
    Both()
    w.Auction(a, 500, 1, { variant = "a" })
    w.Run(10)
    Told("b", Row(a, 500, "a"), Row(b, 520, "b"))
    H.same({ w.ended, (FM.AuctionTried(a)) }, { { "noanswer" }, "noanswer" }, "still not decided: that row is the old one")
    Told("a", Row(b, 520, "b"))
    H.same({ w.ended[2], NextOf(w) }, { "lost", b }, "its own variant's answer tells")
    -- a bid of yours stays the highest until its own variant's rows are new
    Both()
    w.inClick = true
    FM.PurchaseBid({ key = key, auctionID = a, bid = 100, minBid = 100, buyout = 500, variant = "a", owner = "buy", on = w.on })
    w.inClick = nil
    w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 0, "Gladius", a) -- (by hand: the test AH takes no bid under the buyout)
    H.eq(FM.BidState(a), "placed", "taken")
    w.Run(2)
    Told("b", Row(a, 500, "a"), Row(b, 520, "b"))
    H.eq(FM.BidState(a), "placed", "the other variant's answer")
    Told("a", Row(a, 500, "a"), Row(b, 520, "b"))
    H.eq(FM.BidState(a), nil, "its own")
end)

H.test("purchase: a first batch that ends before the auction's price does not tell that it is gone; twice, your gold does", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    -- (by hand: the test AH answers with the whole list)
    local function Part(upTo, ...)
        w.info = Auctions(...)
        w.info.t, w.info.partial, w.info.upTo = env.clock, true, upTo
        FM.live[key], FM.livePartial[key] = nil, w.info
        FM.PurchaseSearched(key, nil, env.clock)
    end
    local a, b, c = w.Swords(500, 520, 540)
    local A, B = { a, 500, 1 }, { b, 520, 1 }
    w.Look()
    w.nextLost.bid = true
    w.Auction(c, 540)
    w.Run(10)
    Part(520, A, B)
    H.eq(FM.PurchaseUndecided(key) ~= nil, true, "the batch ends at 520: nothing is known of one at 540")
    Part(520, A, B)
    H.same({ w.ended[2], w.p.unseen, (FM.AuctionTried(c)) }, { "again", true, "again" }, "the next one ends there too: not paid, not bought")
    w.nextLost.bid = true
    w.Auction(a, 500)
    w.Run(10)
    Part(520, B)
    H.same({ w.ended[4], w.p.unseen }, { "lost", nil }, "a batch that goes past its price tells")
end)

H.test("purchase: ItemNotFound greys it until the next answer; one the server does not find twice blocks no other", function()
    local w = Load()
    local FM = w.FM
    local key = tostring(SWORD)
    local a, b, c = w.Swords(500, 520, 540)
    w.Look()
    w.nextRefuse.bid, w.nextLate.bid = NOT_FOUND, 0.25
    w.Auction(a, 500)
    w.ForeignError(DATABASE)
    H.eq(#w.ended, 0, "DatabaseError also answers the sniper's cancelled purchases: not this one's (FRV-617)")
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    H.same({ w.ended[1], (FM.AuctionTried(a)), w.Auction(b, 520) }, { "gone", "gone", false }, "not decided: the error names no auction")
    w.Look()
    H.eq(FM.PurchaseUndecided(key) ~= nil, true, "a search of the same second may be older than the purchase")
    w.Look()
    H.same({ w.ended[2], w.p.first, NextOf(w) }, { "again", "gone", a }, "still listed: it can be clicked again")
    w.nextRefuse.bid = NOT_FOUND
    w.Auction(a, 500)
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    w.Run(1)
    w.Look()
    local view = FM.PurchaseView(key, w.info)
    H.same({ w.ended[4], select(2, FM.AuctionTried(a)), NextOf(w), view.list[1].ghost, view.ladder[1][1], view.qty },
        { "again", true, b, true, 520, 2 }, "not found twice: the next one is offered, it is in no price")
    local ids = {}
    for i, e in ipairs(FM.PurchaseAuctions(view)) do ids[i] = e.auctionID end
    H.same(ids, { a, b, c }, "it can still be chosen by hand")
    H.eq(w.Auction(a, 500), true, "and tried again")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.same({ w.ended[5], (FM.AuctionTried(a)) }, { "bought", nil }, "it was there after all")
    -- the list drops it: nothing is kept of it
    w.Look()
    w.nextRefuse.bid = HIGHER_BID
    w.Auction(b, 520)
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    H.same({ w.ended[6], w.p.detail }, { "refused", 1 }, "another error names itself")
    w.Run(1)
    w.Look()
    H.eq((FM.AuctionTried(b)), "again", "still listed")
    w.OtherBuys(b)
    w.Look()
    H.eq((FM.AuctionTried(b)), nil, "forgotten with the listing")
end)

H.test("purchase: an error of another action marks no auction; the own answer counts after it", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    local a, b = w.Swords(500, 520)
    w.Look()
    w.Auction(a, 500)
    w.ForeignError(NOT_FOUND) -- another action's
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.same({ w.ended, (FM.AuctionTried(a)), FM.PurchaseUndecided(key), NextOf(w) }, { { "gone", "bought" }, nil, nil, b }, "bought after all")
    w.nextRefuse.bid = HIGHER_BID
    w.Auction(b, 520)
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    w.Run(1)
    w.Look()
    H.eq(w.ended[4], "again", "decided")
    w.Run(61)
    env.C_AuctionHouse.PlaceBid(b, 520) -- on Blizzard's own page
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.ended[5], nil, "a minute after the click it is another purchase's")
    H.eq((FM.AuctionTried(b)), "again", "(its mark is still there)")
    w.CloseAH()
    H.eq((FM.AuctionTried(b)), nil, "no mark outlives the visit")
end)

H.test("purchase: a call the client drops frees Buy at once, one it does not take needs a new list, one it queues is waited for", function()
    local key = tostring(SWORD)
    -- a client that never told of a request yet: nothing is concluded from its silence
    local w = Load()
    local a = w.Swords(500)
    w.nextMute.bid = true
    w.Auction(a, 500)
    w.Run(1)
    H.eq(#w.ended, 0, "no word from the client at all: it waits")
    -- the client takes the call and does nothing
    w = Load()
    local FM, env = w.FM, w.env
    local b = w.Swords(520)
    w.Run(5)
    a = w.Swords(500)
    w.Look()
    w.nextMute.bid = true
    w.Auction(a, 500)
    w.Run(0.1)
    H.same({ w.ended[1], FM.PurchasePending(), FM.PurchaseUndecided(key), (FM.AuctionTried(a)) }, { "nottaken", nil, FM.purchase.tried[a], "nottaken" }, "said in the next frame, undecided")
    H.same({ w.Auction(a, 500), w.Auction(b, 520), FM.PurchaseDeaf(key) }, { false, false, false }, "nothing of the item before a new list")
    FM.PurchaseSearched(key, nil, env.clock - 1)
    H.eq(#w.ended, 1, "an older search tells nothing")
    w.o.lag = 4 -- (a list from before the auction was there)
    w.Look()
    H.same({ #w.info.list, #w.ended }, { 1, 1 }, "not listed in one sent at once: its answer may be on its way")
    w.o.lag = 0
    w.Look()
    H.same({ w.ended[2], w.p.first, (FM.AuctionTried(a)) }, { "again", "nottaken", "again" }, "listed: it can be clicked again")
    w.nextMute.bid = true
    w.Auction(a, 500)
    w.Run(0.1)
    H.same({ w.ended[3], FM.PurchaseDeaf(key), FM.PurchaseDeaf("1") }, { "nottaken", true, false }, "the second in a row")
    FM.PurchaseHear(key)
    H.eq(FM.PurchaseDeaf(key), false, "asked for again")
    w.Run(1)
    w.OtherBuys(a)
    w.Look()
    H.eq(w.ended[4], "lost", "a second later its absence counts")
    a = w.Swords(500)
    w.Look()
    -- dropped during the call
    w.Others(1)
    w.nextDrop = true
    w.Auction(a, 500)
    H.same({ w.ended[5], FM.PurchasePending(), (FM.AuctionTried(a)) }, { "dropped", nil, nil }, "dropped: free at once")
    -- an older request makes room for it: its own QUEUED follows, then it is sent and answered
    w.Settle()
    w.Others(2)
    local dropped = w.fired.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED
    w.Auction(a, 500)
    H.eq(w.fired.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED, dropped + 1, "(the older one is dropped)")
    w.Run(0.1)
    H.eq(#w.ended, 5, "queued: it waits")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.ended[6], "bought", "queued, sent, bought")
    -- queued, then dropped
    w.Settle()
    w.Others(1)
    w.Auction(b, 520)
    w.Run(0.1)
    w.Others(1)
    H.same({ w.ended[7], FM.PurchaseUndecided(key) }, { "dropped", nil }, "dropped later")
    -- sent, and another request asked since is dropped: not this one's
    w.Settle()
    w.Auction(b, 520)
    dropped = w.fired.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED
    w.Others(2)
    H.same({ w.fired.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED, #w.ended }, { dropped + 1, 7 }, "the other one's")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.ended[8], "bought", "its answer")
end)

H.test("purchase: the log has each attempt, what decided it, and the IDs the next answer lists", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local a, b = w.Swords(500, 520)
    w.Look()
    local clicked = env.clock
    w.nextRefuse.bid = NOT_FOUND
    w.Auction(a, 500)
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    local refused = env.clock
    w.Run(1)
    local told
    local on = w.p.on
    w.p.on = function(p) told = env.clock return on(p) end
    w.Look()
    FM.PurchaseListed(tostring(SWORD))
    local function Ms(at) return math.floor((at - clicked) * 1000 + 0.5) end
    H.same(FM.R().buyLog, { math.floor(refused) .. ",i,2488," .. a .. ",500,1,gone,4," .. Ms(refused),
        math.floor(told) .. ",l,2488," .. a .. ":500:1/" .. b .. ":520:1", math.floor(told) .. ",i,2488," .. a .. ",500,1,again,4," .. Ms(told) },
        "the attempt, the list once, the verdict")
end)

H.test("purchase: one at a time with the sniper and Blizzard's buy window, both ways", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local sniped = tostring(SNIPED)
    w.info = Info({ { 100, 50 } })
    FM.snipeWindowShown = true
    FM.SnipeStart()
    FM.SnipeSet(sniped, 100, 20)
    w.Offer(SNIPED, 90, 10)
    local budget = FM.SnipeBudgetLeft()
    -- the tab's purchase on its way: the sniper's wheel starts nothing
    H.eq(w.Commodity(8, 800, 120), true, "the tab's")
    H.eq(FM.PurchaseHeld(), "another purchase waits for its answer", "the tab says why it starts no other one")
    w.Step()
    H.eq(#w.Started(), 1, "the sniper starts none")
    w.Quote(800, 8)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended[1], FM.SnipeItemState(sniped).got or 0 }, { "bought", 0 }, "the answer is the tab's, the sniper counts nothing")
    H.eq(FM.SnipeBudgetLeft(), budget, "nor spends its budget")
    -- the sniper's on its way: the tab starts none
    w.Offer(SNIPED, 90, 10)
    w.Step()
    H.same(w.Started()[2], { SNIPED, 10 }, "the sniper's")
    H.eq(FM.PurchaseHeld(), "the sniper's purchase waits for its answer", "the tab says why it waits")
    H.same({ w.Commodity(8, 800, 120), w.Auction(11, 500) }, { false, false }, "neither kind starts")
    H.eq(w.Quoted(), true, "(confirmed)")
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ FM.SnipeItemState(sniped).got, #w.ended, FM.PurchaseHeld() }, { 10, 1, nil }, "the sniper's answer; then the tab may again")
    -- an auction of the tab on its way holds the sniper too, one of the Upgrades window does not (as before)
    local a, b = w.Swords(500, 500)
    w.Look()
    w.info = Info({ { 100, 50 } })
    w.Auction(a, 500)
    H.eq(FM.PurchaseHoldsSniper(), "a purchase of the Buying tab waits for its answer", "an auction too")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Auction(b, 500, 1, { owner = "upgrade" })
    H.eq(FM.PurchaseHoldsSniper(), nil, "the Upgrades window's leaves the sniper alone")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    -- Blizzard's buy window: none starts; opened meanwhile, ours is let go without a cancel, which would end its own
    local dialog = { shown = true, IsShown = function(self) return self.shown end }
    env.AuctionHouseFrame = { BuyDialog = dialog }
    H.eq(w.Commodity(8, 800, 120), false, "Blizzard's buy window is open")
    dialog.shown = false
    w.Costs(LEATHER, 8, 800)
    w.List(SNIPED, { { 100, 3 } })
    w.Settle()
    w.Commodity(8, 800, 120)
    local cancelled = w.Cancelled()
    env.C_AuctionHouse.StartCommoditiesPurchase(SNIPED, 3) -- another caller's
    H.same({ w.ended[#w.ended], w.Cancelled() }, { "other", cancelled }, "another purchase took its place: no cancel")
    w.Till("COMMODITY_PRICE_UPDATED") -- ours
    w.Till("COMMODITY_PRICE_UPDATED")
    H.eq(#w.Confirmed(), 2, "and its quote is not confirmed")
end)

H.test("purchase: Blizzard's buy window open when the price arrives: ours is let go, no confirm and no cancel", function()
    local w = Load()
    w.info = Info({ { 100, 50 } })
    w.Commodity(8, 800, 120)
    w.env.AuctionHouseFrame = { BuyDialog = { IsShown = function() return true end } }
    w.Quote(800, 8)
    H.same({ w.ended, w.FM.PurchasePending(), #w.Confirmed(), w.Cancelled() }, { { "other" }, nil, 0, 0 }, "let go")
    w.Run(20)
    H.same({ w.ended, #w.bought }, { { "other" }, 0 }, "nothing is bought later")
end)

H.test("purchase: the sniper searches nothing while the Buy tab's waits for the server, and goes on after it", function()
    local w = Load({ searches = true })
    local FM = w.FM
    w.info = Info({ { 100, 50 } })
    local a = w.Swords(500)
    FM.snipeWindowShown = true
    FM.SnipeStart()
    FM.SnipeSet(tostring(SNIPED), 100, 20)
    local function Searches() return #w.Calls("SendSearchQuery") end
    H.eq(w.Until(function() return Searches() > 2 end, 10), true, "it searches its item")
    H.eq(w.Calls("SendSearchQuery")[1].args[1].itemID, SNIPED, "(that one)")
    local function During(waits) -- three seconds of the purchase's own time
        local from = Searches()
        w.Run(3)
        H.eq(Searches() > from, not waits, waits and "waits" or "goes on")
    end
    w.nextLate.quote = 4
    w.Commodity(8, 800, 120)
    H.eq(FM.PurchaseWaits(), true, "the price is on its way")
    During(true)
    w.Quote(840, 8)
    During(false) -- waits for your click, not for the server
    w.nextLate.confirm = 4
    H.eq(FM.PurchaseConfirm(), true, "(the second click)")
    During(true)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    During(false)
    w.Auction(a, 500, 1, { owner = "upgrade" })
    H.eq(FM.PurchaseWaits(), false, "the Upgrades window's holds no search, as before")
end)

H.test("purchase: a blocked call ends buying from here until /reload, the sniper goes on", function()
    local LATER = "bid, told after the call"
    for _, kind in ipairs({ "start", "bid", LATER }) do
        local w = Load()
        local FM = w.FM
        local a = w.Swords(500)
        w.Look()
        w.info = Info({ { 100, 50 } })
        FM.snipeWindowShown = true
        FM.SnipeStart()
        local out
        if kind == "start" then
            w.nextBlocked.StartCommoditiesPurchase = "BLOCKED"
            out = w.Commodity(8, 800, 120)
        elseif kind == "bid" then
            w.nextBlocked.PlaceBid = "BLOCKED"
            out = w.Auction(a, 500)
        else
            w.blockBids = true
            out = w.Auction(a, 500)
            w.Run(0.1)
        end
        H.same({ out, w.ended[1], FM.PurchaseBlocked() }, { kind == LATER, "blocked", true }, kind .. ": blocked")
        w.blockBids = nil
        H.same({ w.Commodity(8, 800, 120), w.Auction(a, 500), FM.PurchaseHeld() },
            { false, false, "the game blocked a purchase of this AddOn" }, kind .. ": no more calls")
        H.eq(FM.SnipeHalted() and true or false, false, kind .. ": the sniper still runs")
    end
    local w = Load()
    w.Fire("ADDON_ACTION_BLOCKED", "SomeAddOn", "C_AuctionHouse.PlaceBid()") -- (it belongs to nothing here)
    H.eq(w.FM.PurchaseBlocked(), false, "another AddOn's blocked call is not ours")
end)
