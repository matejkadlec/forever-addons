-- ForeverFreeMarket scan/ItemList.lua with the Buying tab, the search queue and the flip check, end to end (FRV-1123): the
-- client sells an auction only from its last item search. The whole AddOn at the test Auction House (tests/lib/test_ah.lua),
-- which takes a PlaceBid only for an auction of the item searched last, else does nothing at all, as the live client did.
-- Rules:
--   * while an item sold per auction is selected no flip check, Undercut scan or Check all goes out and the sniper rests,
--     until 60 s after the last click on the tab, the tab hidden or a stackable item selected; your own click on Check all goes
--   * another item searched by anyone: Buy and Bid go off, the row is searched again without a click and the next click buys;
--     after the 60 s the button reads "Check" and one click brings Buy back
--   * a click the game ignored although it knows the auction (FRV-1265): Buy stays on, no search, no lock; the bar asks for one
--     more click and from the fifth in a row on shows "Open in the AH" beside Buy
--   * an auction the game does not know is not clicked: the item is searched again, and the bar says that nothing was bought
--     because the list had just changed (FRV-1310), until the next click; no word of a failure
--   * a client that does not say what it knows: the item is searched again after such a click, then the bar asks for the next one;
--     after two in a row the button is "Open in the AH" until Refresh, a click on the row or another item
--   * Buy waits for an item the client has not loaded, 3 s at most, and asks for it twice a second at most
--   * the bar says while the deep scan's list still loads
--   * a listing whose link has no name yet (FRV-1268): never "[]" but the row's name; the client's list is read again once the item
--     is loaded, without a search; while its "of the ..." is not known Buy leaves it out, on a variant's row it takes no click;
--     the answer of a variant's own key is that variant's
--   * Need 1 never buys two single auctions, also when the answer to such a click comes late after all; nor two of one row where
--     the client does not say what it knows. (Where it does, a second click takes the row's next one: in the live client's log
--     none of 21 calls without a throttle event was answered later or cost gold, FRV-1264)
--   * several auctions in a row: one click each, none waits for a search
--   * R.buyLog has what the client's list was at the click
-- Whether the live client works like the test AH is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("test_ah")
local Window = require("ah_window")

local SWORD, BELT, CLOTH, FLIP = 2488, 4500, 2589, 4499

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The AH open, with four swords, two belts, a sack and cloth; w.ah = the test AH's world
local function World(options)
    local o = { seed = 1123, frame = 0.1, items = AH.Goods({ [BELT] = "Traveler's Belt" }, 1) }
    for k, v in pairs(options or {}) do o[k] = v end
    local ah = AH.New(o)
    local FM, env, api = ah.FM, ah.env, ah.env.C_AuctionHouse
    local w = { FM = FM, env = env, ah = ah, lines = {} }
    env.IsShiftKeyDown = function() return false end
    -- others have exactly these auctions of the item: { id, buyout, units (nil: 1), the lowest bid (nil: it takes none) }
    function w.List(item, auctions)
        local rows = {}
        for i, a in ipairs(auctions) do rows[i] = { a[2], a[3] or 1, id = a[1], bid = a[4] or false, together = true } end
        ah.List(item, rows)
    end
    w.List(SWORD, options and options.swords or { { 11, 500 }, { 12, 520 }, { 13, 540 }, { 14, 560 } })
    w.List(BELT, { { 21, 300 }, { 22, 320 } })
    w.List(FLIP, { { 31, 700 } })
    ah.List(CLOTH, { { 90, 40 } })
    ah.Open("buy")
    -- the auctions of the PlaceBids that went out, and those the server sold
    function w.Bids()
        local ids = {}
        for i, call in ipairs(ah.Calls("PlaceBid")) do ids[i] = call.args[1] end
        return ids
    end
    function w.Bought()
        local ids = {}
        for i, b in ipairs(ah.server.bought) do ids[i] = b.id end
        return ids
    end
    -- the purchase on its way is answered
    function w.Answered()
        H.eq(ah.Until(function() return FM.PurchasePending() == nil end, 2), true, "(answered)")
        w.Wait(0)
    end
    -- the items searched, in order
    function w.Sent()
        local ids = {}
        for _, call in ipairs(ah.calls) do
            if call.name == "SendSearchQuery" or call.name == "SendSellSearchQuery" then ids[#ids + 1] = call.args[1].itemID end
        end
        return ids
    end

    -- w.lines = every text the bar's line had
    ah.OnFrame(function()
        local line = w.Line()
        if w.lines[#w.lines] ~= line then w.lines[#w.lines + 1] = line end
    end)
    function w.Wait(seconds)
        ah.Run(seconds)
        FM.RefreshTable()
        FM.BuyUpdateBar()
        if ah.errors[1] then error(ah.errors[1].what .. ": " .. ah.errors[1].err, 0) end
    end
    function w.Show(...)
        H.eq(FM.BuyShowSelection("List", { ... }), true, "the tab shows")
        w.Wait(2)
    end
    function w.Bar() return FM.AHPageView("buy").frame.buyBar end
    function w.Line() return Plain(w.Bar().line:GetText()) end
    function w.Button() return Plain(w.Bar().buy:GetText()) .. (w.Bar().buy.enabled == true and "" or " (off)") end
    -- a click counts only on a button that is on
    function w.Press() ah.Click(w.Bar().buy, "Buy") end
    function w.Row(key)
        for _, row in ipairs(FM.TableRowsOf("buy")) do
            if row.key == key then return row end
        end
    end
    function w.Said(text)
        local n = 0
        for _, line in ipairs(w.lines) do
            if line:find(text, 1, true) then n = n + 1 end
        end
        return n
    end
    function w.Count(item)
        local n = 0
        for _, id in ipairs(w.Sent()) do
            if id == item then n = n + 1 end
        end
        return n
    end
    -- somebody else searches an item
    function w.Other(item) api.SendSearchQuery(api.MakeItemKey(item)) end
    -- the plan has a flip the marketplace checks at the AH
    function w.Flips()
        FM.trade = { picks = { { kind = "flip", key = tostring(FLIP), seenAt = 0 } } }
        FM.TableShown = function() return true end
        FM.GetSettings().flipCheck = true
        FM.TradeBusy = function() return false end
        env.C_Timer.NewTicker(1, FM.FlipCheckTick)
    end
    return w
end

local function Sword(need) return { key = tostring(SWORD), need = need or 1, upTo = 600 } end

H.test("buying an auction with flip checks on: the first click buys, no other item is searched meanwhile (FRV-1123)", function()
    local w = World()
    w.Flips()
    w.Show(Sword())
    w.Wait(10)
    H.same({ w.Button(), w.Count(FLIP), w.FM.ListHeldBy() }, { "Buy 1", 0, "buy" }, "the list is kept")
    w.Press()
    w.Answered()
    H.same({ w.Bids(), w.Bought() }, { { 11 }, { 11 } }, "one click, bought")
end)

H.test("the hold: over a minute after the last click, with the tab hidden or a stackable item selected; then \"Check\"", function()
    local w = World()
    local FM = w.FM
    w.Flips()
    w.Show(Sword(), { key = tostring(CLOTH), need = 5, upTo = 100 })
    H.same({ FM.SnipePageInTheWay(), w.Count(FLIP) }, { "buying", 0 }, "the sniper rests")
    w.Wait(62)
    H.same({ FM.SnipePageInTheWay(), w.Count(FLIP), w.Button() }, { nil, 1, "Check" }, "a minute later the flip is checked")
    H.eq(w.Line(), "Another item was searched at the AH since: Check looks this one up again, then Buy is on.", "the bar says why")
    local searched = w.Count(SWORD)
    w.Wait(20)
    H.eq(w.Count(SWORD), searched, "the row is not searched by itself any more")
    w.Press()
    H.same({ #w.Bids(), FM.ListHeldBy() }, { 0, "buy" }, "the click only checks")
    w.Wait(1.5)
    H.eq(w.Button(), "Buy 1", "checked")
    w.Press()
    w.Answered()
    H.same(w.Bought(), { 11 }, "bought")
    -- a stackable item
    w = World()
    w.Show(Sword(), { key = tostring(CLOTH), need = 5, upTo = 100 })
    w.FM.BuySelect(w.Row(tostring(CLOTH)))
    w.Wait(2)
    H.same({ w.FM.ListHeldBy(), w.Button() }, { nil, "Buy 5" }, "a stackable item needs no list")
    w.Other(FLIP)
    w.Wait(1)
    H.eq(w.Button(), "Buy 5", "whatever is searched")
    w.FM.BuySelect(w.Row(tostring(SWORD)))
    w.Wait(2)
    H.same({ w.FM.ListHeldBy(), w.Button() }, { "buy", "Buy 1" }, "the item sold per auction again, searched anew")
    Window.Leave(w.env)
    H.eq(w.FM.ListHeldBy(), nil, "the tab hidden")
end)

H.test("Check all is your own click: it goes out, a click on a row stops the rest for a while", function()
    local w = World()
    w.Show(Sword(), { key = tostring(BELT), need = 1, upTo = 600 }, { key = tostring(FLIP), need = 1, upTo = 800 })
    w.FM.BuyCheckAll()
    w.Wait(6)
    H.same({ w.Count(BELT), w.Count(FLIP) }, { 1, 1 }, "every row searched")
    w.FM.BuyCheckAll()
    w.Wait(0.2)
    w.FM.BuySelect(w.Row(tostring(SWORD)))
    w.Wait(2)
    local n = #w.Sent()
    w.Wait(20)
    H.same({ #w.Sent() - n, w.Button() }, { 0, "Buy 1" }, "the row clicked has the list")
    H.eq(w.FM.BuyFooterNote():find("you buy an auction: the check waits", 1, true) ~= nil, true, w.FM.BuyFooterNote())
    w.Wait(45)
    H.eq(#w.Sent() > n, true, "a minute later the rest follows")
end)

H.test("another item searched by anyone: Buy and Bid go off, the row is searched again without a click, the next click counts", function()
    local w = World({ swords = { { 11, 500, 1, 400 }, { 12, 520 } } }) -- the first one takes bids
    w.Show(Sword())
    H.eq(w.Button(), "Buy 1", "(on)")
    local n = w.Count(SWORD)
    w.Other(BELT)
    w.Wait(0.1)
    H.eq(w.Button(), "Buy (off)", "off at once")
    UI.Fire(w.Bar().buy, "OnClick")
    H.eq(#w.Bids(), 0, "not even a click that was on its way")
    w.Wait(2)
    H.same({ w.Count(SWORD) - n, w.Button() }, { 1, "Buy 1" }, "searched once, by itself")
    -- Bid
    H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[1]), true, "(the auction selected)")
    w.Wait(0.6)
    H.eq(w.Bar().bid.enabled, true, "Bid is on")
    w.Other(BELT)
    w.Wait(0.1)
    H.eq(w.Bar().bid.enabled, false, "off")
    w.Wait(2)
    H.eq(w.Bar().bid.enabled, true, "on again")
    w.ah.Click(w.Bar().bid, "Bid")
    w.Answered()
    H.same({ w.Bids(), w.Bought() }, { { 11 }, {} }, "the bid is taken")
    w.Other(BELT)
    w.Wait(4)
    w.Press()
    w.Answered()
    H.same(w.Bought(), { 11 }, "and Buy buys")
end)

-- A client that does not say whether it knows an auction
local function Silent(options)
    local w = World(options)
    w.ah.Lacks("GetAuctionInfoByID")
    return w
end

H.test("a click not taken by a client that does not say what it knows: the item is searched again without a click, the second one buys", function()
    local w = Silent()
    w.Show(Sword())
    w.ah.nextMute.bid = true
    w.ah.nextLate.search = 0.4
    local n = w.Count(SWORD)
    w.Press()
    w.Wait(0.2)
    H.same({ w.Line(), w.Button(), w.Count(SWORD) - n }, { "The AH did not take the click. Checking the listing...", "Buy (off)", 1 }, "checked at once")
    w.Wait(2)
    H.same({ w.Line():find("Checked again: click Buy.", 1, true), w.Button() }, { 1, "Buy 1" }, w.Line())
    w.Press()
    w.Answered()
    H.same({ w.Bids(), w.Bought() }, { { 11, 11 }, { 11 } }, "the second click")
    H.eq(w.Said("click again"), 0, "it never asks for the same click")
end)

H.test("such a client that takes no click: after two the button opens the item in the AH; Refresh or another item brings Buy back", function()
    local w = Silent()
    w.Show(Sword(), { key = tostring(BELT), need = 1, upTo = 600 })
    w.ah.o.mute.bid = 1
    for _ = 1, 2 do
        H.eq(w.Button(), "Buy 1", "a click can try it")
        w.Press()
        w.Wait(3)
    end
    H.same({ w.Button(), (w.Line():find("The AH did not take two clicks in a row for this item", 1, true)) }, { "Open in the AH", 1 }, w.Line())
    H.same({ w.Said("Checked again: click Buy."), w.Said("click again") }, { 1, 0 }, "asked for once")
    H.eq(w.FM.ListHeldBy(), nil, "the other searches go on")
    w.Press()
    local opened = w.ah.Calls("SearchForItemKeys")
    H.same({ #opened, opened[1].args[1].itemID, #w.Bids() }, { 1, SWORD, 2 }, "the AH's own window")
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "Refresh: Buy again")
    for _ = 1, 2 do
        w.Press()
        w.Wait(3)
    end
    H.eq(w.Button(), "Open in the AH", "(twice again)")
    w.FM.BuySelect(w.Row(tostring(SWORD)))
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "a click on the row searches it: Buy again")
    for _ = 1, 2 do
        w.Press()
        w.Wait(3)
    end
    w.FM.BuySelect(w.Row(tostring(BELT)))
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "another item")
    -- one that was taken in between: the count starts anew
    w = Silent()
    w.Show(Sword(3))
    for _, ignored in ipairs({ true, false, true }) do
        w.ah.nextMute.bid = ignored
        w.Press()
        w.Wait(3)
    end
    H.same({ w.Button(), w.Bought() }, { "Buy 1", { 11 } }, "never two in a row")
end)

H.test("Need 1 buys one, also when a click the client seemed not to take is answered late", function()
    for _, late in ipairs({ 0.2, 0.5, 0.9, 1.5, 3 }) do
        for _, auctions in ipairs({ { { 11, 500 }, { 12, 520 } }, { { 11, 500, 2 }, { 12, 520 } } }) do
            local w = (auctions[1][3] and Silent or World)({ swords = auctions })
            w.Show(Sword())
            w.ah.nextMute.bid = late
            w.Press()
            -- a click every 0.1 s, as soon as the button takes one. (A row of two auctions of one price bought from after
            -- the second it takes to answer, a click later than that could take its other one: nothing tells the two apart)
            for _ = 1, 60 do
                w.Wait(0.1)
                if late < 1 or not auctions[1][3] then w.Press() end
            end
            H.eq(#w.Bought(), 1, "late " .. late .. ", " .. (auctions[1][3] and "a row of two" or "single auctions"))
        end
    end
end)

H.test("several auctions in a row: one click each, no wait for a search", function()
    local w = World()
    w.Flips()
    w.Show(Sword(4))
    local searched = #w.Sent()
    for i = 1, 4 do
        H.eq(w.Button(), "Buy 1", "click " .. i)
        w.Press()
        w.Answered()
    end
    H.eq(#w.Sent(), searched, "a click right after each answer, no search between them")
    w.Wait(2)
    H.same(w.Bought(), { 11, 12, 13, 14 }, "4 clicks")
end)

H.test("the log: what the client's list was at the click", function()
    local w = World()
    w.Show(Sword())
    w.FM.deep.listAt = w.env.clock - 90
    w.Wait(3)
    w.Press()
    w.Answered()
    local line = w.FM.R().buyLog[1]
    local f = w.FM.Split(line, ",")
    H.same({ f[2], f[4], f[7], f[11], f[12], f[13] }, { "i", "11", "bought", tostring(SWORD), "93.0", "1" }, line)
    H.eq(tonumber(f[10]) >= 3 and tonumber(f[10]) < 6, true, "seconds since its own search: " .. line)
end)

H.test("the list by variant: another \"of the ...\" of the item is another list, so is the item without a suffix", function()
    local variants = { [60] = { name = "Gladius of the Gorilla", bonus = 6660 }, [61] = { name = "Gladius of the Boar", bonus = 6661 } }
    local w = World({ sellSearchOfGear = true, items = { [BELT] = { name = "Traveler's Belt", stack = 1, vendor = 10, class = 4 },
        [SWORD] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22, variants = variants } } })
    local FM, api = w.FM, w.env.C_AuctionHouse
    local function Key(suffix) return api.MakeItemKey(SWORD, 22, suffix) end
    FM.LearnVariantKey(Key(60), "6660")
    FM.LearnVariantKey(Key(61), "6661")
    H.eq(FM.ListShows(tostring(SWORD), "6660"), true, "no search seen yet: nothing against it")
    api.SendSearchQuery(Key(60))
    H.eq(FM.ListShows(tostring(SWORD), "6660"), false, "not answered yet")
    w.ah.Settle()
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), "6661"), FM.ListShows(tostring(SWORD), nil), FM.ListShows(tostring(BELT)) },
        { true, false, true, false }, "its own variant's")
    api.SendSearchQuery(Key(61))
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), "6661") }, { false, false }, "the other one's before its answer: neither")
    api.SendSearchQuery(Key(60))
    w.ah.Settle()
    H.eq(FM.ListShows(tostring(SWORD), "6660"), true, "(answered)")
    api.SendSellSearchQuery(Key(0))
    w.ah.Settle()
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), "6661"), FM.ListShows(tostring(SWORD), "") }, { true, true, true },
        "the Sell page's search of the bare item ID, answered: every one's")
    api.SendSearchQuery(Key(0))
    H.eq(FM.ListShows(tostring(SWORD), "6660"), false, "the key without a suffix")
    w.ah.Settle()
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), ""), FM.ListShows(tostring(SWORD), "6699") }, { false, true, true },
        "its own auctions, and those nobody told a key of")
    H.same({ FM.ListBonus(tostring(SWORD), ""), FM.ListBonus(tostring(SWORD), "6660") }, { nil, "6660" }, "no key of it shown: the item as a whole")
    FM.VariantSeen(Key(0), 500, 1)
    api.SendSearchQuery(Key(61))
    w.ah.Settle()
    H.same({ FM.ListShows(tostring(SWORD), ""), FM.ListBonus(tostring(SWORD), "") }, { false, "s0" }, "shown: a request of it alone")
end)

---------------------------------------------------------------- a click the game ignores (FRV-1265)

local IGNORED = "The game ignored the click: click Buy again."

H.test("a click the game ignored on an auction it knows: Buy stays on, no search, no lock; one more click is all", function()
    local w = World()
    w.Show(Sword())
    w.ah.o.mute.bid = 1
    local searched = w.Count(SWORD)
    for i = 1, 7 do
        w.Press()
        w.Wait(0.2)
        H.same({ #w.Bids(), w.Button(), w.Count(SWORD) - searched, (w.Line():find(IGNORED, 1, true)) }, { i, "Buy 1", 0, 1 }, "click " .. i .. ": " .. w.Line())
        H.same({ w.Bar().openAH:IsShown(), w.Line():find("\"Open in the AH\" lists it on the Auction House's own Buy page.", 1, true) ~= nil }, { i >= 5, i >= 5 },
            "click " .. i .. ": the AH's own window from the fifth on")
        H.eq(w.FM.buyState.lines[1].state, "buy", "its line stays as it was")
    end
    H.eq(w.Said("Checking the listing"), 0, "nothing is checked")
    w.ah.Click(w.Bar().openAH, "Open in the AH")
    H.eq(w.ah.Calls("SearchForItemKeys")[1].args[1].itemID, SWORD, "the button beside Buy opens it")
    -- the game takes them again
    w = World()
    w.Show(Sword(2))
    w.ah.o.mute.bid = 1
    for _ = 1, 5 do
        w.Press()
        w.Wait(0.2)
    end
    w.ah.o.mute.bid = nil
    w.Press()
    w.Answered()
    H.same({ w.Bought(), w.Bar().openAH:IsShown(), w.Button() }, { { 11 }, false, "Buy 1" }, "bought: the count is over")
    w.ah.nextMute.bid = true
    w.Press()
    w.Wait(0.2)
    H.eq(w.Bar().openAH:IsShown(), false, "it starts anew")
end)

H.test("a bid the game ignored: the bar asks for Bid again, no search", function()
    local w = World({ swords = { { 11, 500, 1, 400 }, { 12, 520 } } })
    w.Show(Sword())
    H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[1]), true, "(the auction selected)")
    w.Wait(0.6)
    local searched = w.Count(SWORD)
    w.ah.nextMute.bid = true
    w.ah.Click(w.Bar().bid, "Bid")
    w.Wait(0.2)
    H.same({ w.Line():find("The game ignored the click: click Bid again.", 1, true), w.Bar().bid.enabled, w.Count(SWORD) - searched }, { 1, true, 0 }, w.Line())
    w.ah.Click(w.Bar().bid, "Bid")
    w.Answered()
    H.eq(#w.ah.server.bids, 1, "the next one is taken")
end)

H.test("auctions of one price: two clicks within a second buy two, nothing wrong is said", function()
    local w = World({ swords = { { 10, 500 }, { 11, 500 }, { 12, 520 } } })
    w.Show(Sword(2))
    local at = w.env.clock
    w.Press()
    w.Answered()
    w.Press()
    H.eq(w.env.clock - at <= 1, true, "(within a second)")
    w.Answered()
    w.Wait(3)
    H.same(w.Bought(), { 11, 10 }, "both of that price")
    H.same({ w.Said("ignored"), w.Said("did not"), w.Said("not listed"), w.Said("still listed") }, { 0, 0, 0, 0 }, "no word of a failure")
end)

local CHANGED = "Nothing bought: the list had just changed, it was checked again."

H.test("a row whose rest gets another auction ID: no PlaceBid on one the game does not know, the item is searched, the next click buys", function()
    local w = World({ swords = { { 11, 500, 3 }, { 12, 520 } } })
    w.Show(Sword(3))
    for n = 1, 3 do
        H.eq(w.Button(), "Buy 1", "click " .. n)
        w.Press()
        w.Answered()
        H.eq(#w.Bought(), n, "bought")
        if n < 3 then
            local calls, searched = #w.Bids(), w.Count(SWORD)
            w.Press()
            H.same({ #w.Bids(), w.Button(), w.Line():find("Buy waits: the list is checked.", 1, true) ~= nil }, { calls, "Buy (off)", true }, "not clicked: " .. w.Line())
            H.eq(w.ah.Until(function() return w.Bar().buy.enabled end, 2), true, "Buy is back: " .. w.Line())
            H.eq(w.Count(SWORD) - searched >= 1, true, "searched")
            H.eq(w.Line():find(CHANGED .. "  ·  Next: ", 1, true), 1, "what the click did: " .. w.Line())
            w.Wait(0.6)
        end
    end
    for _, b in ipairs(w.ah.server.bought) do H.eq(b.paid, 500, "each of the row") end
    H.same({ w.Said("ignored"), w.Said("did not"), w.Said("not listed"), w.Said("still listed") }, { 0, 0, 0, 0 }, "no word of a failure")
    local log = {}
    for _, line in ipairs(w.FM.R().buyLog) do
        local f = w.FM.Split(line, ",")
        if f[2] == "i" then log[#log + 1] = f[7] .. " " .. f[13] end
    end
    H.same({ log[1], log[2] }, { "bought 1", "unknown 0" }, "the log has it")
end)

H.test("a click just before the new list is there: the bar says what it did, and keeps saying it (FRV-1310)", function()
    local w = World({ swords = { { 11, 500, 3 }, { 12, 520 } } })
    w.Show(Sword(3))
    w.Press()
    w.Answered()
    local searched, calls = w.Count(SWORD), #w.Bids()
    H.eq(w.ah.Until(function() return w.Count(SWORD) > searched end, 4), true, "(the tab searches the item again)")
    H.eq(w.Button(), "Buy 1", "(on, for the row as it was)")
    w.Press()
    H.eq(w.ah.Until(function() return w.Bar().buy.enabled end, 2), true, "Buy is back")
    H.same({ #w.Bids() - calls, (w.Line():find(CHANGED .. "  ·  Next: ", 1, true)) }, { 0, 1 }, w.Line())
    -- another answer does not make it a listing that is gone
    w.Other(SWORD)
    w.Wait(3)
    H.eq(w.Line():find(CHANGED, 1, true), 1, "until your next click: " .. w.Line())
    w.Press()
    w.Answered()
    H.same({ #w.Bought(), w.Said("not listed") }, { 2, 0 }, "the next click buys")
    -- the row's rest is gone too: nothing else at or under Up to
    w = World({ swords = { { 11, 500, 2 }, { 12, 900 } } })
    w.Show(Sword(3))
    w.Press()
    w.Answered()
    for _, a in ipairs(w.ah.server.Truth(SWORD)) do
        if a.unit == 500 then w.ah.OtherCancels(a.id) end
    end
    w.Press()
    w.Wait(16) -- (it stands alone for 12 s)
    H.same({ #w.Bought(), w.Button(), w.Line() }, { 1, "Buy (off)", CHANGED .. "  ·  Nothing of others at or under Up to." }, "said beside why Buy is off")
end)

H.test("a click on Bid for an auction the game does not know: the bar says that no bid was placed (FRV-1310)", function()
    local w = World({ swords = { { 11, 500 }, { 12, 520, 1, 400 } } })
    w.Show(Sword())
    H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[2]), true, "(the one that takes bids)")
    H.eq(w.ah.Until(function() return w.Bar().bid.enabled end, 5), true, "(Bid is on)")
    w.ah.unknown[12] = true
    w.ah.Click(w.Bar().bid, "Bid")
    w.ah.unknown[12] = nil
    w.Wait(3)
    H.same({ #w.Bids(), (w.Line():find("No bid placed: the list had just changed, it was checked again.", 1, true)) }, { 0, 1 }, w.Line())
end)

H.test("an auction the game never knows: after two searches in vain Buy opens the AH's own window", function()
    local w = World()
    w.Show(Sword())
    w.ah.unknown[11] = true
    for _ = 1, 2 do
        H.eq(w.Button(), "Buy 1", "a click can try it")
        w.Press()
        w.Wait(3)
    end
    H.same({ #w.Bids(), w.Button() }, { 0, "Open in the AH" }, w.Line())
end)

---------------------------------------------------------------- an item the client has not loaded (FRV-1265)

local LOADING = "Loading the item..."

H.test("Buy waits for an item the client dropped, asks for it, and is on once it is there", function()
    local w = World({ itemData = 1.2 })
    w.Show(Sword())
    H.eq(w.Button(), "Buy 1", "(loaded)")
    w.ah.notLoaded[SWORD] = true
    w.ah.Run(0.6) -- (its own look every half second)
    H.same({ w.Button(), w.Line() }, { "Buy (off)", LOADING }, "off, and why")
    w.Press()
    H.eq(#w.Bids(), 0, "no click")
    w.ah.Run(1.8)
    H.eq(w.Button(), "Buy 1", "back")
    H.eq(#w.ah.Calls("RequestLoadItemDataByID") <= 4, true, "asked for at most twice a second")
    w.Press()
    w.Answered()
    H.same(w.Bought(), { 11 }, "bought")
    -- the mouse on Buy looks at once
    w = World({ itemData = 1.2 })
    w.Show(Sword())
    w.ah.notLoaded[SWORD] = true
    local n = #w.ah.Calls("RequestLoadItemDataByID")
    UI.Fire(w.Bar().buy, "OnEnter")
    H.same({ #w.ah.Calls("RequestLoadItemDataByID") - n, w.Button() }, { 1, "Buy (off)" }, "as the mouse comes")
end)

H.test("an item that does not load: Buy is on after 3 s all the same, and stays on", function()
    local w = World({ itemData = 1 })
    w.Show(Sword())
    w.ah.notLoaded[SWORD] = "never"
    local from = w.env.clock
    H.eq(w.ah.Until(function() return not w.Bar().buy.enabled end, 1), true, "off")
    H.eq(w.ah.Until(function() return w.Bar().buy.enabled end, 5), true, "on")
    H.eq(w.env.clock - from <= 4.2, true, "after 3 s: " .. w.env.clock - from)
    w.ah.o.mute.bid = 1
    w.Press()
    w.Wait(0.2)
    H.same({ w.Button(), (w.Line():find(IGNORED, 1, true)) }, { "Buy 1", 1 }, "an ignored click: on at once")
    w.ah.o.mute.bid = nil
    w.Press()
    w.Answered()
    H.same(w.Bought(), { 11 }, "bought")
end)

H.test("Buy and Bid for two auctions wait for the item each by itself", function()
    local w = World({ swords = { { 11, 500 }, { 12, 520, 1, 400 } } })
    w.Show(Sword())
    H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[2]), true, "(the second one selected)")
    w.Wait(0.6)
    -- only the second one's link has no name, and none comes
    local Ready = w.FM.AuctionReady
    w.FM.AuctionReady = function(key, id, bonus) return id ~= 12 and Ready(key, id, bonus) end
    w.Wait(0.6)
    H.eq(w.Bar().bid.enabled, false, "Bid waits")
    w.Wait(3)
    H.eq(w.Bar().bid.enabled, true, "3 s at most")
end)

H.test("while the deep scan's list still loads the bar says that a click may need a second try, and Buy is not held", function()
    local w = World()
    w.Show(Sword())
    local text = "The game is still loading the scan's list (3 to 6 minutes after a scan): a click on Buy may need a second try."
    H.eq(w.Line():find("^Next: ") ~= nil, true, "(quiet)")
    w.ah.Fire("REPLICATE_ITEM_LIST_UPDATE")
    w.Wait(0.2)
    H.same({ w.Line(), w.Button() }, { text, "Buy 1" }, "said")
    w.Wait(3)
    H.eq(w.Line(), text, "for 5 s after the last update")
    w.Wait(3)
    H.eq(w.Line():find("^Next: ") ~= nil, true, "then gone")
    -- it stays while the scan waits for its list, reads and saves it
    for _, state in ipairs({ "waiting", "walking", "saving", "idle" }) do
        for _ = 1, 8 do
            w.FM.deep.state = state
            w.ah.Fire("REPLICATE_ITEM_LIST_UPDATE")
            w.Wait(1)
            H.eq(w.Line(), text, state)
        end
    end
end)

H.test("a stackable item while the scan's list loads: what the bar warns of stays beside the line", function()
    local w = World()
    w.Show({ key = tostring(CLOTH), need = 60, upTo = 100 })
    H.eq(w.Line():find("Only 40 at or under Up to", 1, true), 1, "(short) " .. w.Line())
    w.ah.Fire("REPLICATE_ITEM_LIST_UPDATE")
    w.FM.BuyUpdateBar()
    H.same({ w.Line():find("Only 40 at or under Up to", 1, true) ~= nil, w.Line():find("still loading the scan's list", 1, true) ~= nil }, { true, true }, w.Line())
end)

H.test("several auctions of an item that does not load: Buy waits 3 s once, not for each", function()
    local w = World({ itemData = 1 })
    w.Show(Sword(3))
    w.ah.notLoaded[SWORD] = "never"
    w.Wait(4)
    for n = 1, 3 do
        H.eq(w.Button(), "Buy 1", "click " .. n)
        w.Press()
        w.Answered()
        w.Wait(0.1)
    end
    H.same(w.Bought(), { 11, 12, 13 }, "one after another")
end)

---------------------------------------------------------------- listings without a name (FRV-1268)

local VARIANTS = { [60] = { name = "Gladius of the Gorilla", bonus = 6660 }, [61] = { name = "Gladius of the Boar", bonus = 6661 } }

-- World with swords that can be "of the ...", whose links have no name while the client has not loaded the sword (ah.notLoaded)
local function Nameless(options)
    local o = { itemData = 1.2, sellSearchOfGear = true, swords = {}, items = { [BELT] = { name = "Traveler's Belt", stack = 1, vendor = 10, class = 4 },
        [SWORD] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22, variants = VARIANTS } } }
    for k, v in pairs(options or {}) do o[k] = v end
    local w = World(o)
    local api = w.env.C_AuctionHouse
    function w.Key(suffix) return api.MakeItemKey(SWORD, 22, suffix) end
    -- the swords others have: { id, buyout, suffix }
    function w.Swords(auctions)
        local rows = {}
        for i, a in ipairs(auctions) do rows[i] = { a[2], 1, id = a[1], bid = false, together = true, variant = a[3] } end
        w.ah.List(SWORD, rows)
    end
    -- the Sell page's search of the bare item ID (Blizzard's or another AddOn's): one answer with every variant
    function w.All()
        api.SendSellSearchQuery(api.MakeItemKey(SWORD))
        w.ah.Settle()
        w.Wait(1)
    end
    -- the panel's lines: { auction, state, "loads" while its name is loading, name as drawn }
    function w.Lines()
        local out = {}
        for i, l in ipairs(w.FM.buyState.lines) do
            out[i] = l.state == "others" and { "others", l.n } or { l.auctionID, l.state, l.loading and "loads" or "" }
        end
        return out
    end
    -- the texts of the lines' first cells
    function w.Drawn()
        local texts, box = {}, w.FM.AHPageView("buy").frame.buyPanel.box
        box:ForEachFrame(function(frame) texts[#texts + 1] = Plain(frame.cells[1]:GetText()) end)
        return texts
    end
    function w.NoBrackets(what)
        for _, line in ipairs(w.lines) do H.eq(line:find("[]", 1, true), nil, what .. ": " .. line) end
    end
    return w
end

H.test("a whole item's listings without a name: Buy leaves them out until the client's list tells what they are, with no search", function()
    local w = Nameless()
    w.Swords({ { 11, 500, 60 }, { 12, 520, 61 } })
    w.Show(Sword())
    w.Wait(6) -- (the tab's own check is over)
    H.same(w.Lines(), { { 11, "buy", "" }, { 12, "buy", "" } }, "(checked)")
    w.ah.notLoaded[SWORD] = "never"
    w.All()
    H.same(w.Lines(), { { 11, "buy", "loads" }, { 12, "buy", "loads" } }, "both are loading")
    H.same({ w.Button(), w.Line() }, { "Buy (off)", "The names of these auctions are still loading: Buy goes on once it is known what they are." }, "Buy waits")
    w.Wait(5)
    H.eq(w.Button(), "Buy (off)", "also after 3 s: which one it is is still not known")
    w.Press()
    H.eq(#w.Bids(), 0, "nothing bought")
    local searched = #w.Sent()
    w.ah.notLoaded[SWORD] = nil
    w.ah.Run(1)
    H.same(w.Lines(), { { 11, "buy", "" }, { 12, "buy", "" } }, "read again within a second")
    H.eq(w.FM.buyState.lines[1].link:find("[Gladius of the Gorilla]", 1, true) ~= nil, true, "with its full name")
    H.same({ w.Button(), #w.Sent() - searched }, { "Buy 1", 0 }, "Buy is on, no search")
    H.eq(w.Line():find("^Next: .*%[Gladius of the Gorilla%]") ~= nil, true, w.Line())
    w.NoBrackets("the bar")
end)

H.test("every listing's name still loading and another item searched: the row is looked up again, after a minute by \"Check\" (FRV-1303)", function()
    for _, variant in ipairs({ false, true }) do
        local w = Nameless()
        w.FM.LearnVariantKey(w.Key(60), "6660")
        w.FM.LearnVariantKey(w.Key(61), "6661")
        w.Swords({ { 11, 500, 60 }, { 12, 520, 61 } })
        w.ah.notLoaded[SWORD] = "never"
        w.Show(variant and { key = tostring(SWORD), bonus = "6660", name = "Gladius of the Gorilla", need = 1, upTo = 600 } or Sword())
        w.All()
        w.Wait(62)
        w.All()
        H.eq(w.Line():find("^The names of these auctions are still loading") ~= nil, true, "(they load) " .. w.Line())
        w.Other(BELT)
        w.Wait(2)
        H.same({ w.Button(), w.Line() }, { "Check", "Another item was searched at the AH since: Check looks this one up again, then Buy is on." },
            "over a minute after your last click")
        local searched = w.Count(SWORD)
        w.ah.notLoaded[SWORD] = nil
        w.Press()
        w.Wait(6)
        H.same({ w.Count(SWORD) > searched, w.Button(), #w.Bids() }, { true, "Buy 1", 0 }, "the click only looks it up, then Buy is on")
        -- while the tab keeps the list, without a click
        w.ah.notLoaded[SWORD] = "never"
        w.All()
        searched = w.Count(SWORD)
        w.Other(BELT)
        w.Wait(4)
        H.eq(w.Count(SWORD) > searched, true, "searched again by itself")
        H.eq(#w.Bids(), 0, "nothing bought")
    end
end)

H.test("the rest of a selected row waits for its name and another item is searched: the row is looked up again (FRV-1315)", function()
    for _, case in ipairs({ "by itself", "Check", "Check, gone" }) do
        local w = Nameless()
        local function List(...) w.ah.List(SWORD, { { 500, 1, id = 11, bid = false, variant = 60 }, ... }) end
        List({ 520, 5, id = 12, bid = false, together = true, variant = 61 })
        w.Show(Sword(3))
        w.Wait(6) -- (the tab's own check is over)
        H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[2]), true, "(the row of five)")
        H.eq(w.ah.Until(function() return w.Bar().buy.enabled end, 8), true, "(its variant's list is looked up)")
        w.Press()
        w.Answered()
        H.same(w.Bought(), { 12 }, "(one of them bought)")
        w.ah.notLoaded[SWORD] = "never"
        w.All()
        w.Wait(3)
        if case ~= "by itself" then w.FM.ListRelease("buy") end -- (as a minute after your last click)
        H.eq(w.Line():find("The names of these auctions are still loading", 1, true) ~= nil, true, case .. ": (its rest has no name yet) " .. w.Line())
        local rest
        for _, a in ipairs(w.ah.server.Truth(SWORD)) do rest = a.unit == 520 and a.id or rest end
        if case == "Check, gone" then w.ah.OtherCancels(rest) end
        local searched = w.Count(SWORD)
        w.Other(BELT)
        if case == "by itself" then
            w.Wait(4)
            H.eq(w.Count(SWORD) > searched, true, "searched again while the tab keeps the list")
            w.ah.notLoaded[SWORD] = nil
        else
            w.Wait(2)
            H.eq(w.Button(), "Check", case .. ": the tab does not keep the list any more")
            H.eq(w.Line():find("Another item was searched at the AH since", 1, true) ~= nil, true, w.Line())
            -- (gone: its name does not load, or it would be read from the old list and be selected before the new one comes)
            if case == "Check" then w.ah.notLoaded[SWORD] = nil end
            w.Press()
        end
        w.Wait(6)
        H.same(w.Bought(), { 12 }, case .. ": the lookup buys nothing")
        if case == "Check, gone" then
            H.same({ w.Button(), w.Line():find("Selection ended", 1, true) ~= nil }, { "Buy (off)", true }, case .. ": " .. w.Line())
        else
            H.same({ w.Button(), w.FM.buyState.picked[rest] ~= nil }, { "Buy 1", true }, case .. ": the rest is selected")
            w.Press()
            w.Answered()
            H.same(w.Bought(), { 12, rest }, case .. ": and bought, not the cheaper one")
        end
    end
end)

H.test("a click on a listing whose name is loading buys it, under the row's name", function()
    local w = Nameless()
    w.Swords({ { 11, 500, 60 }, { 12, 520, 61 } })
    w.ah.notLoaded[SWORD] = "never"
    w.Show(Sword())
    w.All()
    H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[2]), true, "(selected)")
    w.Wait(3.6)
    H.same({ w.Button(), w.Line() }, { "Buy 1", "Next: Gladius for 5s 20c" }, "its item waited for 3 s, then Buy is on")
    w.Press()
    w.Answered()
    H.same(w.Bought(), { 12 }, "that one")
    H.eq(w.Said("Bought Gladius for"), 1, "named")
    w.NoBrackets("the bar")
end)

H.test("a variant's row: a listing without a name shows as loading, takes no click and is never bought; another variant it was", function()
    local w = Nameless()
    w.FM.LearnVariantKey(w.Key(60), "6660")
    w.FM.LearnVariantKey(w.Key(61), "6661")
    w.Swords({ { 11, 500, 61 }, { 12, 520, 60 } })
    w.ah.notLoaded[SWORD] = "never"
    w.Show({ key = tostring(SWORD), bonus = "6660", name = "Gladius of the Gorilla", need = 1, upTo = 600 })
    w.Wait(4)
    -- the answer of the variant's own key: that variant's, although its link has no name
    H.same(w.Lines(), { { 12, "buy", "" } }, "its own key's answer")
    for _, text in ipairs(w.Drawn()) do H.eq(text, "Gladius of the Gorilla", "drawn with the row's name") end
    -- an answer that names no variant
    w.All()
    H.same(w.Lines(), { { 11, "loading", "loads" }, { 12, "loading", "loads" } }, "which is which is not known")
    H.eq(w.Button(), "Buy (off)", "nothing to buy")
    H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[1]), false, "no click")
    w.Wait(4)
    w.Press()
    H.eq(#w.Bids(), 0, "nothing bought")
    local searched = #w.Sent()
    w.ah.notLoaded[SWORD] = nil
    w.ah.Run(1)
    H.same({ w.Lines(), #w.Sent() - searched }, { { { 12, "buy", "" }, { "others", 1 } }, 0 }, "read again: the row's own and another variant's")
    w.Wait(3)
    w.Press()
    w.Answered()
    H.same(w.Bought(), { 12 }, "the row's variant, not the cheaper other one")
    w.NoBrackets("the bar")
end)

H.test("an item that has no variants is bought although its links have no name, under the row's name", function()
    local w = Nameless()
    w.FM.Item(tostring(SWORD)).v = 0 -- (checked: none)
    w.Swords({ { 11, 500 } })
    w.ah.notLoaded[SWORD] = "never"
    w.Show(Sword())
    w.Wait(5)
    H.same({ w.Lines(), w.Button(), w.Line() }, { { { 11, "buy", "" } }, "Buy 1", "Next: Gladius for 5s 0c" }, "nothing to tell apart")
    w.Press()
    w.Answered()
    H.same(w.Bought(), { 11 }, "bought")
    w.NoBrackets("the bar")
end)
