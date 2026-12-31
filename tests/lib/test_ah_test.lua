-- The test Auction House itself (tests/lib/test_ah.lua, FRV-1038), without a tab: the calls go straight to its C_AuctionHouse.
-- Rules:
--   * the clock: a timer, a ticker and a visible frame's OnUpdate run at their time; a hidden frame's does not
--   * an answer comes after its delay; the throttle is busy from the call until a while after the answer, and says so
--   * no READY fires, and the throttle does not read as ready, while a message waits (FRV-617)
--   * a late message is handled late: a late search lists what is there then, a late confirm never sells units that are gone
--   * a sale of yours: the AH's word and AUCTION_CANCELED, also for a part of a stack; the AddOn books no cancel (FRV-826)
--   * the error codes are the client's
--   * AH.BUSY: a call on a busy throttle waits, a newer one drops the one that waits; options.busy: dropped, or lost without
--     an event; each kind has its source written down
--   * w.nextLate, w.nextLost, w.nextMute, w.nextRefuse, w.nextDrop count once
--   * a post takes its units out of the bags and its deposit when the server took it; a refused one, or one that never
--     arrived, leaves both; several single auctions leave them one by one, in both models of such a post
--   * a PlaceBid for an auction of an item that was not searched last does nothing (FRV-1123)
--   * lag and ghost: a search's list is behind the server
--   * AH.With: only the files named are loaded, with the AH there; an error in one of their handlers is the test's (FRV-1043)
--   * w.List is everything others list of an item, w.Costs exactly what the server charges, w.Search waits for the answer
--   * w.nextBlocked: the client does not allow one call, its event comes while the call runs and nothing is sent;
--     confirmKeepsQuote: a confirm that has left buys at its own quote, whatever is started meanwhile
--   * a bid under the buyout: taken with its gold and told as options.bidAnswer says, refused when it is too low or your
--     bid is the highest already; another player's higher bid ends it. An auction without a buyout takes bids only
--   * an "of the ..." variant is found by its own key alone and has its row in a browse, its name and its link
--   * options.batch: an answer brings so many rows, the list is not whole until the rest was asked for
--   * w.raises: the client refuses a call with a Lua error, once or until it is nil; bidNeedsList = "key": a PlaceBid for
--     another variant than the one searched last does nothing; w.nextMute of a number: silent, and answered all the same
--   * your auctions as a test names them (ID, time left, sold, variant), one that runs out, a list that is not whole yet, what a
--     cancel costs; w.nextUnheard: done and never told; w.Hold: a throttle that stays busy
--   * bags with variants and bound units: a post takes its own variant; deposits of the test's own
--   * options.replicates: the full scan's list, at most every 15 minutes, in parts; one nobody asked for, updates of an old one
--   * the minutes after a full scan (FRV-1270), each by itself: options.forgets, the client has an item's data for a while and
--     loads it again when asked; options.needsItem, a call for an item it does not have is ignored without an event;
--     options.listUpdates, the list is told of for minutes and pushes other items out
--   * w.Click gives a hidden or disabled button no OnClick; a restricted call outside a click is recorded

local H = require("harness")
local AH = require("test_ah")

local GLADIUS, SACK, HERB = 2488, 4499, 9001

local function World(options)
    local w = AH.New(options)
    w.Open()
    w.Run(4) -- (what the AddOn asks by itself when the AH opens)
    w.api = w.env.C_AuctionHouse
    assert(w.Until(function() return w.client.ready end, 10), "the AH gets quiet")
    return w
end

-- How often an event fired while fn ran
local function Count(w, event, fn)
    local before = w.fired[event] or 0
    fn()
    return (w.fired[event] or 0) - before
end

-- Your auctions 9101 to 9105, one of each, and their IDs
local function Five(w)
    local ids = {}
    for i = 1, 5 do ids[i] = w.MyAuction(9100 + i, 5000, 1).id end
    return ids
end

local function InBags(w, id) return w.env.C_Item.GetItemCount(id) end
local function Post(w, call, slot, units, price)
    local loc = w.env.ItemLocation:CreateFromBagAndSlot(0, slot)
    if call == "PostItem" then return w.api.PostItem(loc, 2, units, nil, price) end
    return w.api.PostCommodity(loc, 2, units, price)
end

H.test("test AH: timers, tickers and OnUpdate run by the clock", function()
    local w = AH.New({ seed = 1 })
    local env, log = w.env, {}
    env.C_Timer.After(1, function() log[#log + 1] = "after" end)
    local timer = env.C_Timer.NewTimer(0.5, function() log[#log + 1] = "cancelled" end)
    timer:Cancel()
    local ticks = 0
    env.C_Timer.NewTicker(0.5, function() ticks = ticks + 1 end, 3)
    local shown, hidden, seconds = env.CreateFrame("Frame"), env.CreateFrame("Frame"), 0
    shown:SetScript("OnUpdate", function(_, dt) seconds = seconds + dt end)
    hidden:SetScript("OnUpdate", function() log[#log + 1] = "hidden" end)
    hidden:Hide()
    w.Run(0.9)
    H.same(log, {}, "before its time")
    H.eq(ticks, 1, "ticks after 0.9 s")
    w.Run(2)
    H.same(log, { "after" }, "after its time")
    H.eq(ticks, 3, "ticks of a ticker of three")
    H.eq(math.floor(seconds * 100 + 0.5), 290, "hundredths of a second in OnUpdate")
end)

H.test("test AH: an answer comes after its delay and the throttle is busy until after it", function()
    local w = World({ seed = 2 })
    w.OtherPosts(GLADIUS, 5000, 1)
    local key = w.api.MakeItemKey(GLADIUS, 22)
    w.nextLate.search = 1
    H.eq(Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function() w.api.SendSearchQuery(key) end), 1, "sent in the frame of the call")
    H.eq(w.api.IsThrottledMessageSystemReady(), false, "ready while it waits")
    w.Run(0.9)
    H.eq(w.api.GetNumItemSearchResults(key), 0, "results before the answer")
    H.eq(Count(w, "ITEM_SEARCH_RESULTS_UPDATED", function() w.Run(0.2) end), 1, "answers")
    H.eq(w.api.GetNumItemSearchResults(key), 1, "results after it")
    H.eq(w.api.IsThrottledMessageSystemReady(), false, "ready right after the answer")
    H.eq(Count(w, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() w.Run(0.6) end), 1, "ready events")
end)

H.test("test AH: of five cancels in one frame one is sent and the newest waits (measured)", function()
    local w = World({ seed = 3 })
    local ids = Five(w)
    H.eq(Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
        for _, id in ipairs(ids) do w.api.CancelAuction(id) end
    end), 3, "dropped")
    w.Run(5)
    local gone = {}
    for i, id in ipairs(ids) do gone[i] = w.server.auctions[id].why or "listed" end
    H.same(gone, { "cancel", "listed", "listed", "listed", "cancel" }, "auctions")
end)

H.test("test AH: the throttle is never ready while a message waits", function()
    local w = World({ seed = 12 })
    local ids = Five(w)
    w.api.CancelAuction(ids[1])
    w.api.CancelAuction(ids[2])
    local early = 0
    w.env.CreateFrame("Frame"):SetScript("OnUpdate", function()
        if w.api.IsThrottledMessageSystemReady() and w.server.auctions[ids[2]].died == nil then early = early + 1 end
    end)
    H.eq(Count(w, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
        w.Until(function() return w.server.auctions[ids[2]].died ~= nil end, 10)
    end), 0, "READY before the second cancel's answer")
    H.eq(early, 0, "frames in which it read as ready")
    H.eq(Count(w, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() w.Run(1) end), 1, "READY after it")
end)

H.test("test AH: a late message is handled late", function()
    local w = World({ seed = 13 })
    local key = w.api.MakeItemKey(SACK)
    local gone = w.OtherPosts(SACK, 9000, 1)
    w.nextLate.search = 4
    w.api.SendSearchQuery(key)
    w.Run(2)
    w.OtherBuys(gone.id)
    local new = w.OtherPosts(SACK, 9500, 1)
    w.Run(3)
    H.eq(w.api.GetNumItemSearchResults(key), 1, "auctions listed")
    H.eq(w.api.GetItemSearchResultInfo(key, 1).auctionID, new.id, "the one of the end")
    -- a confirm on its way while somebody else buys the units
    local units = w.OtherPosts(HERB, 100, 10)
    w.Run(1)
    w.api.StartCommoditiesPurchase(HERB, 10)
    w.Run(2)
    w.nextLate.confirm = 3
    w.api.ConfirmCommoditiesPurchase(HERB, 10)
    w.Run(1)
    w.OtherBuys(units.id)
    local gold = w.money
    H.eq(Count(w, "COMMODITY_PURCHASE_FAILED", function() w.Run(3) end), 1, "failed")
    H.same({ #w.server.bought, w.money == gold, w.server.auctions[units.id].why }, { 0, true, "sold" }, "bought, gold untouched, whose they are")
end)

H.test("test AH: a sale of yours brings the AH's word with AUCTION_CANCELED, and the AddOn books no cancel", function()
    local w = World({ seed = 14 })
    local a = w.MyAuction(HERB, 100, 20)
    w.api.QueryOwnedAuctions()
    w.Run(2)
    local words, cancels = 0, 0
    local function Sell(qty)
        cancels = cancels + Count(w, "AUCTION_CANCELED", function()
            words = words + Count(w, "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", function()
                w.OtherBuys(a.id, qty)
                w.Run(4)
            end)
        end)
    end
    Sell(5)
    Sell()
    H.same({ words, cancels }, { 2, 2 }, "words, events")
    local logged = { ocancel = 0, nsold = 0 }
    for _, line in ipairs(w.FM.R().events) do
        local kind = w.FM.Split(line, ",")[3]
        if logged[kind] then logged[kind] = logged[kind] + 1 end
    end
    H.same(logged, { ocancel = 0, nsold = 2 }, "what the AddOn logged")
end)

H.test("test AH: the error codes are the client's", function()
    H.same(AH.ERR, { NotEnoughMoney = 0, HigherBid = 1, BidOwn = 3, NotFound = 4, IsBusy = 7, Database = 10, DoubleBid = 23 }, "Enum.AuctionHouseError")
    local w = World({ seed = 15 })
    local sack, codes = w.OtherPosts(SACK, 9000, 1), {}
    w.api.SendSearchQuery(w.api.MakeItemKey(SACK))
    w.Run(2)
    local frame = w.env.CreateFrame("Frame")
    frame:RegisterEvent("AUCTION_HOUSE_SHOW_ERROR")
    frame:SetScript("OnEvent", function(_, _, code) codes[#codes + 1] = code end)
    w.api.PlaceBid(sack.id, 8000)
    w.Run(2)
    w.money = 100
    w.api.PlaceBid(sack.id, 9000)
    w.Run(2)
    H.same(codes, { 1, 0 }, "a bid under the price, a bid without the gold")
end)

H.test("test AH: options.busy says what a call of a kind does on a busy throttle", function()
    for _, case in ipairs({ { "waits", 1, 0, 1 }, { "dropped", 0, 1, 0 }, { "lost", 0, 0, 0 } }) do
        local w = World({ seed = 4, busy = { post = case[1] } })
        w.Give(HERB, 5)
        w.api.QueryOwnedAuctions()
        local dropped
        local queued = Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", function()
            dropped = Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function() Post(w, "PostCommodity", 1, 5, 100) end)
        end)
        w.Run(4)
        H.same({ queued, dropped, #w.server.posted }, { case[2], case[3], case[4] }, case[1] .. ": queued, dropped, posted")
        H.eq(InBags(w, HERB), 5 - 5 * case[4], case[1] .. ": units in the bags")
    end
end)

H.test("test AH: every kind of call has its rule and its source, and every knob a line in the README", function()
    for kind in pairs(AH.DEFAULTS.delay) do
        local rule = AH.BUSY[kind]
        H.eq(rule ~= nil and (rule.source:find("measured", 1, true) or rule.source:find("assumed", 1, true)) ~= nil, true, kind)
    end
    local file = assert(io.open("tests/README.md", "r"))
    local text = file:read("*a")
    file:close()
    for knob in pairs(AH.DEFAULTS) do
        H.eq(text:find("| `" .. knob .. "`", 1, true) ~= nil, true, "tests/README.md, The test Auction House: a line for " .. knob)
    end
end)

H.test("test AH: a one-shot fault counts once", function()
    local w = World({ seed = 5 })
    local ids = Five(w)
    local function Cancel(i)
        w.api.CancelAuction(ids[i])
        w.Run(7)
        return w.server.auctions[ids[i]].why == "cancel"
    end
    w.nextLost.cancel = true
    H.eq(Cancel(1), false, "a lost message does nothing")
    H.eq(Cancel(1), true, "the next one goes through")
    w.nextMute.cancel = true
    H.eq(Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function() H.eq(Cancel(2), false, "a call the client does nothing with") end), 0, "sent")
    H.eq(Cancel(2), true, "the next one goes through")
    w.nextRefuse.cancel = AH.ERR.Database
    H.eq(Count(w, "AUCTION_HOUSE_SHOW_ERROR", function() H.eq(Cancel(3), false, "a refused message") end), 1, "errors")
    H.eq(Cancel(3), true, "the next one goes through")
    w.nextLate.cancel = 4
    w.api.CancelAuction(ids[4])
    w.Run(3.9)
    H.eq(w.server.auctions[ids[4]].why, nil, "a late one before its time")
    w.Run(0.2)
    H.eq(w.server.auctions[ids[4]].why, "cancel", "and after it")
    w.Run(1)
    w.api.QueryOwnedAuctions()
    w.nextDrop = true
    H.eq(Cancel(5), false, "a dropped call")
    H.eq(Cancel(5), true, "the next one goes through")
end)

H.test("test AH: a post takes its units and its deposit when the server took it, a refused one leaves both", function()
    local w = World({ seed = 6 })
    w.Give(HERB, 20)
    local gold = w.money
    w.nextLate.post = 2
    Post(w, "PostCommodity", 1, 8, 100)
    w.Run(1.9)
    H.same({ InBags(w, HERB), w.money == gold }, { 20, true }, "on its way: units, gold untouched")
    w.Run(1)
    H.same({ InBags(w, HERB), w.money < gold, #w.server.posted }, { 12, true, 1 }, "taken: units, deposit paid, posts")
    gold = w.money
    w.nextRefuse.post = AH.ERR.IsBusy
    Post(w, "PostCommodity", 1, 8, 100)
    w.Run(2)
    w.nextLost.post = true
    Post(w, "PostCommodity", 1, 8, 100)
    w.Run(7)
    H.same({ InBags(w, HERB), w.money == gold, #w.server.posted }, { 12, true, 1 }, "refused or lost: units, gold untouched, posts")
end)

H.test("test AH: a post of several single auctions leaves the bags one by one", function()
    for _, model in ipairs({ "messages", "server" }) do
        local w = World({ seed = 7, multisell = model })
        w.Give(SACK, 3)
        Post(w, "PostItem", 1, 3, 9000)
        w.Until(function() return #w.server.posted == 1 end, 5)
        H.eq(InBags(w, SACK), 2, model .. ": units after the first")
        H.eq(Count(w, "AUCTION_MULTISELL_UPDATE", function() w.Run(6) end), 2, model .. ": the others")
        H.same({ InBags(w, SACK), #w.server.posted }, { 0, 3 }, model .. ": units, auctions")
    end
    local w = World({ seed = 8 })
    w.Give(SACK, 2)
    w.nextRefuse.post = AH.ERR.IsBusy
    H.eq(Count(w, "AUCTION_MULTISELL_FAILURE", function()
        Post(w, "PostItem", 1, 2, 9000)
        w.Run(4)
    end), 1, "a refused one fails")
    H.same({ InBags(w, SACK), #w.server.posted }, { 2, 0 }, "refused: units, auctions")
end)

H.test("test AH: a PlaceBid counts only for the item searched last", function()
    local w = World({ seed = 9 })
    local sword, sack = w.OtherPosts(GLADIUS, 5000, 1), w.OtherPosts(SACK, 9000, 1)
    local function Search(id, level)
        w.api.SendSearchQuery(w.api.MakeItemKey(id, level))
        w.Run(2)
    end
    Search(GLADIUS, 22)
    Search(SACK)
    H.eq(Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function() w.api.PlaceBid(sword.id, 5000) end), 0, "sent for the other item")
    w.Run(2)
    H.eq(#w.server.bought, 0, "bought")
    w.api.PlaceBid(sack.id, 9000)
    w.Run(2)
    H.eq(#w.server.bought, 1, "bought of the item searched last")
end)

H.test("test AH: a list can be behind the server and show auctions that left", function()
    local w = World({ seed = 10, lag = 3 })
    local key = w.api.MakeItemKey(SACK)
    local function Listed()
        w.api.SendSearchQuery(key)
        w.Run(1.5)
        return w.api.GetNumItemSearchResults(key)
    end
    local a = w.OtherPosts(SACK, 9000, 1)
    H.eq(Listed(), 0, "posted a moment ago")
    w.Run(3)
    H.eq(Listed(), 1, "three seconds later")
    w.o.lag, w.o.ghost = 0, 1
    w.OtherBuys(a.id)
    H.same({ Listed(), #w.server.Truth(SACK) }, { 1, 0 }, "a ghost: listed, on the server")
end)

H.test("test AH: a hidden or disabled button gets no click, and a restricted call outside one is recorded", function()
    local w = World({ seed = 11 })
    local ids = Five(w)
    local button = w.env.CreateFrame("Button", nil, w.env.UIParent)
    button:SetScript("OnClick", function() w.api.CancelAuction(ids[1]) end)
    button:SetEnabled(false)
    H.eq((w.Click(button, "off")), "disabled", "disabled")
    button:SetEnabled(true)
    button:Hide()
    H.eq((w.Click(button, "hidden")), "hidden", "hidden")
    button:Show()
    H.eq(#w.Calls("CancelAuction"), 0, "calls so far")
    local how, click = w.Click(button, "on")
    H.same({ how, click.sent, #w.outside }, { "clicked", 1, 0 }, "clicked, calls sent, calls outside a click")
    w.api.CancelAuction(ids[2])
    H.eq(#w.outside, 1, "calls outside a click")
end)

H.test("test AH: AH.With loads only the files named, at an AH that answers", function()
    local w = AH.With({ "core/Core.lua" }, { seed = 16, clock = 1000, items = AH.Goods({ [2319] = "Medium Leather" }) })
    H.same({ w.env.clock, w.FM.EPOCH ~= nil, w.FM.SnipeStart }, { 1000, true }, "clock, Core there, the sniper not")
    local key, api = w.env.C_AuctionHouse.MakeItemKey(2319), w.env.C_AuctionHouse
    w.List(2319, { { 90, 5 }, { 100, 10 } })
    H.same({ w.Search(2319), w.Ready(), api.GetNumCommoditySearchResults(2319) }, { true, true, 2 }, "answered, ready, rows")
    w.nextLost.search = true
    H.eq(w.Search(2319, 10), false, "a lost search is not answered")
    w.List(2319, {})
    w.Search(2319)
    H.eq(api.GetNumCommoditySearchResults(2319), 0, "rows once nothing is listed")
    H.eq(key.itemID, 2319, "its key")
    H.eq(pcall(w.Search, 777), false, "an item the world does not know is an error")
end)

H.test("test AH: w.Costs is what the server charges for so many units, to the copper", function()
    for _, total in ipairs({ 4040, 4041, 16007 }) do
        local w = AH.With({ "core/Core.lua" }, { seed = 17, items = AH.Goods({ [2319] = "Medium Leather" }) })
        w.OtherPosts(2319, 1, 500)
        w.Costs(2319, 40, total)
        local quoted
        local frame = w.env.CreateFrame("Frame")
        frame:RegisterEvent("COMMODITY_PRICE_UPDATED")
        frame:SetScript("OnEvent", function(_, _, _, all) quoted = all end)
        w.inClick = true
        w.env.C_AuctionHouse.StartCommoditiesPurchase(2319, 40)
        w.inClick = nil
        w.Until(function() return quoted end, 10)
        H.eq(quoted, total, "the quote for 40")
    end
end)

H.test("test AH: an error in a handler of a small world is the test's, not one more line of a log", function()
    local w = AH.With({ "core/Core.lua" }, { seed = 18 })
    local frame = w.env.CreateFrame("Frame")
    frame:RegisterEvent("BAG_UPDATE")
    frame:SetScript("OnEvent", function() error("broken") end)
    local ok, why = pcall(w.Fire, "BAG_UPDATE")
    H.same({ ok, tostring(why):find("broken", 1, true) ~= nil }, { false, true }, "the error reaches the test")
end)

H.test("test AH: a call the client does not allow is told while it runs, once, and sends nothing", function()
    local w = AH.With({ "core/Core.lua" }, { seed = 19, items = AH.Goods({ [2319] = "Medium Leather" }) })
    w.List(2319, { { 100, 10 } })
    local api, during = w.env.C_AuctionHouse, 0
    local frame = w.env.CreateFrame("Frame")
    frame:RegisterEvent("ADDON_ACTION_BLOCKED")
    frame:SetScript("OnEvent", function() during = during + 1 end)
    w.inClick = true
    w.nextBlocked.StartCommoditiesPurchase = "BLOCKED"
    api.StartCommoditiesPurchase(2319, 5)
    H.same({ during, #w.Calls("StartCommoditiesPurchase"), w.Ready() }, { 1, 0, true }, "told, calls that went out, nothing on its way")
    api.StartCommoditiesPurchase(2319, 5)
    H.same({ during, #w.Calls("StartCommoditiesPurchase") }, { 1, 1 }, "the next one goes out")
end)

H.test("test AH: confirmKeepsQuote says whether a purchase started after a confirm takes its quote away", function()
    for _, keeps in ipairs({ true, false }) do
        local w = AH.With({ "core/Core.lua" }, { seed = 20, confirmKeepsQuote = keeps, items = AH.Goods({ [2319] = "Medium Leather", [2318] = "Light Leather" }) })
        w.List(2319, { { 100, 10 } })
        w.List(2318, { { 50, 10 } })
        local api = w.env.C_AuctionHouse
        w.inClick = true
        api.StartCommoditiesPurchase(2319, 5)
        w.Until(function() return (w.fired.COMMODITY_PRICE_UPDATED or 0) > 0 end, 10)
        w.Settle()
        w.nextLate.confirm = 2
        api.ConfirmCommoditiesPurchase(2319, 5)
        api.StartCommoditiesPurchase(2318, 5)
        w.inClick = nil
        w.Run(10)
        H.eq(#w.server.bought, keeps and 1 or 0, "purchases with confirmKeepsQuote " .. tostring(keeps))
    end
end)

-- A small world with a Gladius of two variants, and calls straight to its AH
local BOAR, GORILLA = 61, 60
local function Gear(options)
    options.items = { [GLADIUS] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22, variants = {
        [GORILLA] = { name = "Gladius of the Gorilla", bonus = 6660 }, [BOAR] = { name = "Gladius of the Boar", bonus = 6661 } } } }
    local w = AH.With({ "core/Core.lua" }, options)
    w.api = w.env.C_AuctionHouse
    return w
end
-- One bid from a click, answered; the errors the AH showed meanwhile
local function PlaceBid(w, id, amount)
    if not w.codes then
        w.codes = {}
        local frame = w.env.CreateFrame("Frame")
        frame:RegisterEvent("AUCTION_HOUSE_SHOW_ERROR")
        frame:SetScript("OnEvent", function(_, _, code) w.codes[#w.codes + 1] = code end)
    end
    local before = #w.codes
    w.inClick = true
    w.api.PlaceBid(id, amount)
    w.inClick = nil
    w.Settle()
    return w.codes[before + 1]
end

H.test("test AH: a bid under the buyout is taken with its gold, or refused as the client's error says", function()
    local w = Gear({ seed = 21, money = 10000 })
    local a = w.OtherPosts(GLADIUS, 5000, 1, "Seller", { bid = 1000 })
    w.OtherPosts(GLADIUS, nil, 1, "Seller", { bid = 700 })
    local mine = w.MyAuction(GLADIUS, 6000)
    local key = w.api.MakeItemKey(GLADIUS, 22)
    local function Row(i)
        w.Search(GLADIUS)
        local row = w.api.GetItemSearchResultInfo(key, i)
        return { row.minBid, row.bidAmount or 0, row.bidder or "", row.buyoutAmount or 0 }
    end
    H.same(Row(1), { 1000, 0, "", 5000 }, "before a bid: lowest, highest, bidder, buyout")
    H.same(Row(3), { 700, 0, "", 0 }, "without a buyout, the last of the list")
    H.eq(PlaceBid(w, a.id, 999), 1, "under the lowest bid")
    H.eq(PlaceBid(w, mine.id, 6000), 3, "your own auction")
    H.eq(PlaceBid(w, a.id, 1000), nil, "the lowest bid")
    H.same({ w.money, #w.server.bids, #w.server.bought, w.api.GetNumBids() }, { 9000, 1, 0, 1 }, "gold, bids, bought, your bids")
    H.same(Row(1), { 1050, 1000, AH.ME, 5000 }, "after it: 5% more is the next lowest")
    H.eq(PlaceBid(w, a.id, 1050), 23, "your bid is the highest")
    w.OtherBids(a.id, 1500)
    H.eq(PlaceBid(w, a.id, 1574), 1, "under another player's higher bid and 5%")
    H.eq(PlaceBid(w, a.id, 5000), nil, "the buyout")
    H.same({ w.money, #w.server.bids, #w.server.bought }, { 4000, 1, 1 }, "gold, bids, bought")
end)

H.test("test AH: options.bidAnswer says which event tells of a bid taken", function()
    local EVENTS = { notification = "AUCTION_HOUSE_SHOW_NOTIFICATION", formatted = "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",
        list = "BIDS_UPDATED", completed = "AUCTION_HOUSE_PURCHASE_COMPLETED", none = "" }
    for answer in pairs(EVENTS) do
        local w = Gear({ seed = 22, bidAnswer = answer, bidTellsMoney = answer ~= "none" })
        local a = w.OtherPosts(GLADIUS, 5000, 1, "Seller", { bid = 1000 })
        w.Search(GLADIUS)
        PlaceBid(w, a.id, 1000)
        for _, event in pairs(EVENTS) do H.eq(w.fired[event] or 0, event == EVENTS[answer] and event ~= "" and 1 or 0, answer .. ": " .. event) end
        H.same({ #w.server.bids, w.fired.PLAYER_MONEY or 0 }, { 1, answer == "none" and 0 or 1 }, answer .. ": bids, PLAYER_MONEY")
    end
end)

H.test("test AH: a variant is found by its own key and has its own row in a browse", function()
    local w = Gear({ seed = 23 })
    w.List(GLADIUS, { { 5100, 1, variant = BOAR }, { 5200, 2, variant = GORILLA }, { 4000, 1 } })
    local function Found(variant)
        local key, rows = w.api.MakeItemKey(GLADIUS, 22, variant), {}
        w.Search(GLADIUS, 10, variant)
        for i = 1, w.api.GetNumItemSearchResults(key) do rows[i] = w.api.GetItemSearchResultInfo(key, i).buyoutAmount end
        return rows
    end
    H.same({ Found(), Found(BOAR), Found(GORILLA) }, { { 4000 }, { 5100 }, { 5200, 5200 } }, "bare key, Boar, Gorilla")
    H.eq(w.api.GetItemSearchResultInfo(w.api.MakeItemKey(GLADIUS, 22, BOAR), 1).itemLink:find(":1:6661|h[Gladius of the Boar]", 1, true) ~= nil,
        true, "the link names the variant")
    H.eq(w.env.C_Item.GetItemInfo("item:2488::::::::22::::1:6660"), "Gladius of the Gorilla", "the client's name of an item string")
    w.api.SendBrowseQuery({ searchString = "gladius" })
    w.Settle()
    local rows = {}
    for i, row in ipairs(w.api.GetBrowseResults()) do
        rows[i] = w.api.GetItemKeyInfo(row.itemKey).itemName .. " " .. row.minPrice .. " x" .. row.totalQuantity
    end
    H.same(rows, { "Gladius 4000 x1", "Gladius of the Boar 5100 x1", "Gladius of the Gorilla 5200 x2" }, "the browse's rows")
    w.unnamed = true
    H.eq(w.api.GetItemKeyInfo(w.api.MakeItemKey(GLADIUS, 22)), nil, "names not loaded yet")
end)

H.test("test AH: options.batch brings a list in parts, and units under one auction ID are sold one by one", function()
    local w = Gear({ seed = 24, batch = { item = 2, browse = 1 } })
    w.List(GLADIUS, { { 100, 3, together = true }, { 110, 2 }, { 90, 1, variant = BOAR } })
    local key = w.api.MakeItemKey(GLADIUS, 22)
    w.Search(GLADIUS)
    H.same({ w.api.GetNumItemSearchResults(key), w.api.HasFullItemSearchResults(key) }, { 2, false }, "rows, whole")
    local first = w.api.GetItemSearchResultInfo(key, 1)
    H.same({ first.buyoutAmount, first.quantity }, { 100, 3 }, "one row of three units")
    H.eq(w.api.RequestMoreItemSearchResults(key), false, "asked for the rest: whole already")
    w.Settle()
    H.same({ w.api.GetNumItemSearchResults(key), w.api.HasFullItemSearchResults(key), w.fired.ITEM_SEARCH_RESULTS_ADDED }, { 3, true, 1 },
        "rows, whole, told")
    PlaceBid(w, first.auctionID, 100)
    local rest = w.server.Truth(GLADIUS)[2] -- (the Boar at 90 is the cheapest)
    H.same({ #w.server.bought, rest.unit, rest.qty }, { 1, 100, 2 }, "bought, the units left of that row")
    w.api.SendBrowseQuery({ searchString = "gladius" })
    w.Settle()
    H.same({ #w.api.GetBrowseResults(), w.api.HasFullBrowseResults() }, { 1, false }, "browse rows, whole")
    w.api.RequestMoreBrowseResults()
    w.Settle()
    H.same({ #w.api.GetBrowseResults(), w.api.HasFullBrowseResults(), w.fired.AUCTION_HOUSE_BROWSE_RESULTS_ADDED }, { 2, true, 1 },
        "browse rows, whole, told")
end)

H.test("test AH: a call refused with a Lua error, once or every time, sends nothing", function()
    local w = Gear({ seed = 25 })
    local key = w.api.MakeItemKey(GLADIUS, 22)
    w.raises.SendSearchQuery = "once"
    H.same({ (pcall(w.api.SendSearchQuery, key)), (pcall(w.api.SendSearchQuery, key)) }, { false, true }, "once")
    w.Settle()
    w.raises.SendSearchQuery = true
    H.same({ (pcall(w.api.SendSearchQuery, key)), (pcall(w.api.SendSearchQuery, key)) }, { false, false }, "every time")
    H.same({ #w.Calls("SendSearchQuery"), w.fired.AUCTION_HOUSE_THROTTLED_MESSAGE_SENT }, { 4, 1 }, "calls, sent")
end)

H.test("test AH: a bid can need the list of the auction's own key, and a silent one can be answered late", function()
    for _, case in ipairs({ { true, 1 }, { "key", 0 } }) do
        local w = Gear({ seed = 26, bidNeedsList = case[1], restID = false }) -- (what bidNeedsList does alone: its auction is in no list yet)
        local a = w.OtherPosts(GLADIUS, 5000, 1, "Seller", { variant = BOAR })
        w.Search(GLADIUS, 10, GORILLA)
        PlaceBid(w, a.id, 5000)
        H.eq(#w.server.bought, case[2], tostring(case[1]) .. ": bought with the other variant's list")
        w.Search(GLADIUS, 10, BOAR)
        w.nextMute.bid = 3
        w.List(GLADIUS, { { 5000, 1, variant = BOAR, id = 77 } })
        local sent = Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function() PlaceBid(w, 77, 5000) end)
        H.same({ sent, #w.server.bought }, { 0, case[2] }, "silent")
        w.Run(3.1)
        H.eq(#w.server.bought, case[2] + 1, "bought all the same")
    end
end)

H.test("test AH: what a row can say besides its price: no bids, units of yours in it, a link of another variant", function()
    local w = Gear({ seed = 27 })
    w.List(GLADIUS, { { 100, 1, id = 11, bid = false }, { 110, 3, id = 12, together = true, mine = true, seller = "Other" },
        { 120, 1, id = 13, variant = BOAR, shows = GORILLA } })
    local function Row(variant, i) return w.api.GetItemSearchResultInfo(w.api.MakeItemKey(GLADIUS, 22, variant), i) end
    w.Search(GLADIUS)
    H.same({ Row(0, 1).auctionID, Row(0, 1).minBid == nil, PlaceBid(w, 11, 50) }, { 11, true, 1 }, "takes no bid")
    H.same({ Row(0, 2).containsOwnerItem, Row(0, 2).owners }, { true, { "player", "Other" } }, "yours and another's")
    w.Search(GLADIUS, 10, BOAR)
    H.eq(Row(BOAR, 1).itemLink:find("of the Gorilla", 1, true) ~= nil, true, "its link")
    H.eq(pcall(w.OtherPosts, GLADIUS, 100, 1, "Other", { id = 11 }), false, "an ID the server had")
end)

H.test("test AH: your auctions: a named ID, the time left, a sold part, a variant, one that runs out, a list not whole yet", function()
    local w = Gear({ seed = 28 })
    w.MyAuction(HERB, 90, 15, 8, { id = 701, left = 80000 })
    w.MyAuction(HERB, 90, 5, 8, { id = 701, left = 1800, sold = true })
    w.MyAuction(GLADIUS, 5000, 1, 8, { id = 702, variant = BOAR })
    H.eq(pcall(w.MyAuction, HERB, 90, 1, 8, { id = 701 }), false, "an ID the server had")
    w.api.QueryOwnedAuctions({ { sortOrder = 1, reverseSort = false } })
    H.same(w.Calls("QueryOwnedAuctions")[#w.Calls("QueryOwnedAuctions")].args[1], { { sortOrder = 1, reverseSort = false } }, "the sorts asked with")
    w.Settle()
    local function Rows()
        local rows = {}
        for i = 1, w.api.GetNumOwnedAuctions() do
            local row = w.api.GetOwnedAuctionInfo(i)
            rows[i] = row.auctionID .. ":" .. row.quantity .. ":" .. row.status .. ":" .. row.buyoutAmount
        end
        return rows
    end
    H.same(Rows(), { "701:15:0:90", "702:1:0:5000", "701:5:1:450" }, "running, running, sold")
    H.eq(math.abs(w.api.GetOwnedAuctionInfo(1).timeLeftSeconds - 80000) < 2, true, "time left")
    H.eq(w.api.GetOwnedAuctionInfo(2).itemLink, w.Link(GLADIUS, BOAR), "the variant's link")
    w.o.ownedPart = 1
    H.same({ #Rows(), w.api.GetOwnedAuctionInfo(2) == nil, w.api.HasFullOwnedAuctionResults() }, { 1, true, false }, "not whole yet")
    w.o.ownedPart = false
    H.same({ #Rows(), w.api.HasFullOwnedAuctionResults() }, { 3, true }, "whole")
    w.open, w.fired.AUCTION_CANCELED = true, nil
    H.eq(w.MyExpires(702), true, "it runs out")
    w.Run(0.2)
    H.same({ w.fired.AUCTION_CANCELED, w.fired.AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION }, { 1, 1 }, "the AH's word and the event of a cancel")
    H.eq(w.Owned(10), true, "the list is asked for again")
    H.same({ #Rows(), w.mail[#w.mail].why }, { 2, "expired" }, "rows, mail")
    w.MyAuction(GLADIUS, nil, 1, 8, { id = 703, sold = true, bid = 4200 })
    w.Owned(10)
    local won = w.api.GetOwnedAuctionInfo(w.api.GetNumOwnedAuctions())
    H.same({ won.auctionID, won.status, won.buyoutAmount == nil, won.bidAmount }, { 703, 1, true, 4200 }, "one without a buyout, sold for a bid")
end)

H.test("test AH: a cancel can cost gold, be forbidden, or happen without a word; the throttle can stay busy", function()
    local w = World({ seed = 29 })
    local a, b, c = w.MyAuction(HERB, 90, 5), w.MyAuction(HERB, 91, 5), w.MyAuction(HERB, 92, 5)
    w.Owned(10)
    w.cancelCosts[a.id], w.cannotCancel[c.id] = 250, true
    H.same({ w.api.GetCancelCost(a.id), w.api.GetCancelCost(b.id) }, { 250, 0 }, "what it costs")
    H.same({ w.api.CanCancelAuction(a.id), w.api.CanCancelAuction(c.id) }, { true, false }, "whether it can")
    local money = w.money
    w.api.CancelAuction(a.id)
    w.Settle(10)
    H.same({ money - w.money, #w.server.cancelled }, { 250, 1 }, "gold, cancelled")
    w.nextUnheard.cancel = true
    H.eq(Count(w, "AUCTION_CANCELED", function() w.api.CancelAuction(b.id) w.Run(1) end), 0, "no word")
    H.same({ #w.server.cancelled, w.api.CanCancelAuction(b.id) }, { 2, true }, "cancelled, and the client still lists it")
    w.Settle(10)
    w.Hold(true)
    H.eq(w.api.IsThrottledMessageSystemReady(), false, "busy")
    w.api.CancelAuction(c.id)
    w.Run(20)
    H.eq(#w.server.cancelled, 2, "it waits")
    w.Hold(false)
    w.Settle(10)
    H.eq(#w.server.cancelled, 3, "and goes out")
    w.Hold(true)
    w.Hold(false)
    H.eq(w.api.IsThrottledMessageSystemReady(), true, "free again")
end)

H.test("test AH: a post takes the units of its own variant, never bound ones; the deposit can be the test's own", function()
    local w = Gear({ seed = 30, deposit = function(_, duration, n) return 100 * duration * n end, depositTaken = function() return 7 end })
    w.Give(GLADIUS, 2, { variant = BOAR })
    w.Give(GLADIUS, 1, { variant = GORILLA })
    w.Give(GLADIUS, 1, { variant = BOAR, bound = true })
    local function Loc(slot) return w.env.ItemLocation:CreateFromBagAndSlot(0, slot) end
    H.same({ w.api.GetAvailablePostCount(Loc(1)), w.api.GetAvailablePostCount(Loc(3)) }, { 2, 1 }, "units of the slot's variant")
    H.same({ w.api.IsSellItemValid(Loc(1)), w.api.IsSellItemValid(Loc(4)), w.api.GetItemKeyFromItem(Loc(3)).itemSuffix }, { true, false, GORILLA }, "slots")
    w.notLoaded[GLADIUS] = true
    H.eq(w.api.GetItemCommodityStatus(Loc(1)), 0, "unknown")
    w.notLoaded[GLADIUS] = nil
    H.same({ w.api.GetItemCommodityStatus(Loc(1)), w.api.CalculateItemDeposit(Loc(1), 3, 2) }, { 1, 600 }, "an item, and its deposit")
    local money = w.money
    Post(w, "PostItem", 3, 1, 9000)
    w.Settle(10)
    H.same(w.Calls("PostItem")[1].post, { slot = 3, variant = GORILLA }, "the slot and the variant it named")
    H.same({ money - w.money, w.server.posted[1].variant, InBags(w, GLADIUS) }, { 7, GORILLA, 3 }, "gold, posted, left")
    w.Lacks("CalculateItemDeposit")
    H.eq(w.api.CalculateItemDeposit, nil, "a client without the calculator")
end)

H.test("test AH: the full scan's list, once in 15 minutes", function()
    local w = Gear({ seed = 31, replicates = true })
    w.OtherPosts(HERB, 90, 20)
    w.OtherPosts(GLADIUS, 5000, 2, "Other", { together = true, variant = BOAR })
    w.OtherPosts(SACK, 700, 1, "Other", { listed = { name = "" } })
    w.MyAuction(SACK, 600, 1)
    w.api.ReplicateItems()
    w.api.ReplicateItems()
    w.Run(15)
    H.eq(w.fired.REPLICATE_ITEM_LIST_UPDATE, 3, "two requests, one answer in three parts")
    local rows, you = {}, w.env.UnitName("player")
    for i = 0, w.api.GetNumReplicateItems() - 1 do
        local name, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, id = w.api.GetReplicateItemInfo(i)
        rows[#rows + 1] = table.concat({ name, count, buyout, owner == you and "you" or tostring(owner), id }, "|")
    end
    H.same(rows, { "Test Herb 1|20|1800|nil|9001", "Gladius of the Boar|1|5000|nil|2488", "Gladius of the Boar|1|5000|nil|2488", "|1|700|nil|4499",
        "Huge Brown Sack|1|600|you|4499" }, "its rows")
    H.same({ w.api.GetReplicateItemLink(1), w.api.GetReplicateItemTimeLeft(1), w.api.GetReplicateItemInfo(9) }, { w.Link(GLADIUS, BOAR), 2 }, "link, time")
    w.unnamed = true
    H.same({ (w.api.GetReplicateItemInfo(0)), w.api.GetReplicateItemLink(0):match("%[.-%]") }, { "", "[]" }, "not loaded yet")
end)

H.test("test AH: the full scan's list grows, is told of again, and can come unasked", function()
    local w = Gear({ seed = 32, replicates = true })
    w.OtherPosts(HERB, 90, 20)
    for i = 1, 6 do w.OtherPosts(HERB, 100 + i, 1, "Other", i == 6 and { listed = { noItem = true } } or nil) end
    local seen, update = {}, w.env.CreateFrame("Frame")
    update:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
    update:SetScript("OnEvent", function() seen[#seen + 1] = w.api.GetNumReplicateItems() end)
    w.api.ReplicateItems()
    w.Run(15)
    H.same(seen, { 3, 5, 7 }, "three parts of seven")
    H.same({ (select(17, w.api.GetReplicateItemInfo(5))), (select(17, w.api.GetReplicateItemInfo(6))) == nil }, { HERB, true }, "a row without its item")
    w.FullAgain(2)
    w.Run(2)
    H.same(seen, { 3, 5, 7, 7, 7 }, "the list the client holds, told of twice more")
    w.OtherPosts(HERB, 200, 1)
    w.o.fullSteps = 1
    w.FullComes()
    w.Run(2)
    H.same(seen, { 3, 5, 7, 7, 7, 8 }, "another program's list, in one part")
    w.api.ReplicateItems()
    w.Run(15)
    H.eq(#seen, 6, "the 15 minutes count from it")
end)

H.test("test AH: a lost request for the full scan starts no 15 minutes; an item's data comes after it was asked for", function()
    local w = Gear({ seed = 33, replicates = true, itemData = 3 })
    w.OtherPosts(GLADIUS, 5000, 1, "Other", { variant = BOAR })
    w.OtherPosts(SACK, 700, 1, "Other", { listed = { noLink = true } })
    w.notLoaded[GLADIUS], w.notLoaded[SACK] = true, "never"
    w.nextLost.replicate = true
    w.api.ReplicateItems()
    w.Run(20)
    H.eq(w.fired.REPLICATE_ITEM_LIST_UPDATE, nil, "lost")
    w.api.ReplicateItems()
    w.Run(20)
    H.eq(w.api.GetNumReplicateItems(), 2, "the next one is answered")
    local item = w.env.C_Item
    H.same({ (w.api.GetReplicateItemInfo(0)), w.api.GetReplicateItemLink(0):match("%[.-%]"), item.IsItemDataCachedByID(GLADIUS) }, { "", "[]", false },
        "no name yet, nor in its link")
    H.eq(w.api.GetReplicateItemLink(1), nil, "no link at all")
    item.RequestLoadItemDataByID(GLADIUS)
    item.RequestLoadItemDataByID(SACK)
    w.Run(2)
    H.eq(w.fired.ITEM_DATA_LOAD_RESULT, nil, "not yet")
    w.Run(2)
    H.eq(w.fired.ITEM_DATA_LOAD_RESULT, 1, "one answer, the other item's never comes")
    H.same({ (w.api.GetReplicateItemInfo(0)), w.api.GetReplicateItemLink(0), item.IsItemDataCachedByID(SACK) },
        { "Gladius of the Boar", w.Link(GLADIUS, BOAR), false }, "its name and link")
end)

H.test("test AH: the rest of a row one was bought from has another ID, known after the next search (options.restID)", function()
    local w = Gear({ seed = 34 })
    local id = w.OtherPosts(SACK, 900, 2, "Someone", { together = true }).id
    w.Run(5)
    w.Search(SACK)
    H.eq(w.api.GetAuctionInfoByID(id) ~= nil, true, "listed: known")
    w.api.PlaceBid(id, 900)
    w.Run(3)
    H.eq(#w.server.bought, 1, "one bought")
    H.eq(w.api.GetAuctionInfoByID(id), nil, "its ID is gone")
    w.api.PlaceBid(id, 900)
    w.Run(3)
    H.eq(#w.server.bought, 1, "a PlaceBid on it does nothing")
    w.Search(SACK)
    local rest
    for _, a in ipairs(w.server.Truth(SACK)) do rest = a.id end
    H.same({ rest ~= id, w.api.GetAuctionInfoByID(rest) ~= nil }, { true, true }, "the rest after a search")
    w.api.PlaceBid(rest, 900)
    w.Run(3)
    H.eq(#w.server.bought, 2, "and it can be bought")
end)

H.test("test AH: options.forgets: an item's data is there for a while, or until others push it out, and comes again when asked for", function()
    local w = Gear({ seed = 35, replicates = true, forgets = { holds = 3, seconds = 20, load = { 0.4, 0.6 } } })
    local item, key = w.env.C_Item, w.api.MakeItemKey(SACK)
    w.OtherPosts(SACK, 700, 1)
    w.Search(SACK)
    w.Run(25)
    local id = w.api.GetItemSearchResultInfo(key, 1).auctionID
    local function Names() -- of the search's row, of the auction by its ID
        return w.api.GetItemSearchResultInfo(key, 1).itemLink:match("%[.-%]") .. w.api.GetAuctionInfoByID(id).itemLink:match("%[.-%]")
    end
    H.same({ w.Held(SACK), item.IsItemDataCachedByID(SACK), Names() }, { false, false, "[][]" }, "not there")
    local events = Count(w, "ITEM_DATA_LOAD_RESULT", function()
        item.RequestLoadItemDataByID(SACK)
        item.RequestLoadItemDataByID(SACK)
        w.Run(0.3)
        H.eq(w.Held(SACK), false, "not yet")
        w.Run(0.5)
    end)
    H.same({ events, item.IsItemDataCachedByID(SACK), Names() }, { 1, true, "[Huge Brown Sack][Huge Brown Sack]" }, "one answer, its names")
    w.Run(18)
    H.eq(w.Held(SACK), true, "18 s later")
    w.Run(3)
    H.eq(w.Held(SACK), false, "dropped after 20 s")
    local told = Count(w, "ITEM_KEY_ITEM_INFO_RECEIVED", function()
        H.eq(w.api.GetItemKeyInfo(key), nil, "what the AH shows of its key neither")
        w.Run(1)
    end)
    H.same({ told, w.api.GetItemKeyInfo(key).itemName }, { 1, "Huge Brown Sack" }, "asking for it loads it")
    for i = 1, 3 do
        H.eq(w.Held(SACK), true, "with " .. (i - 1) .. " others")
        item.RequestLoadItemDataByID(9100 + i)
        w.Run(1)
    end
    H.eq(w.Held(SACK), false, "a third other one pushed it out")
    w.Give(HERB, 5)
    H.eq(w.Held(HERB), true, "what is in the bags stays")
    w.api.ReplicateItems()
    w.Run(15)
    H.same({ (w.api.GetReplicateItemInfo(0)), w.api.GetReplicateItemLink(0):match("%[.-%]") }, { "", "[]" }, "the full scan's list")
    item.RequestLoadItemDataByID(SACK)
    w.Run(1)
    H.same({ (w.api.GetReplicateItemInfo(0)), w.api.GetReplicateItemLink(0):match("%[.-%]") }, { "Huge Brown Sack", "[Huge Brown Sack]" }, "loaded")
    w.o.forgets = false
    H.eq(Count(w, "ITEM_DATA_LOAD_RESULT", function()
        item.RequestLoadItemDataByID(SACK)
        w.Run(1)
    end), 1, "a client that forgets no more still answers")
end)

H.test("test AH: options.needsItem: a search or a bid for an item the client does not have is ignored, without an event", function()
    for _, case in ipairs({ { nil, 0 }, { { search = true, bid = true }, 1 } }) do
        local w = Gear({ seed = 36, needsItem = case[1] })
        local what = case[2] == 1 and "on: " or "off: "
        local id = w.OtherPosts(SACK, 700, 1).id
        w.Search(SACK)
        w.notLoaded[SACK] = true
        local sent = 0
        for _, call in ipairs({ function() w.api.SendSearchQuery(w.api.MakeItemKey(SACK)) end, function() PlaceBid(w, id, 700) end }) do
            sent = sent + Count(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function()
                call()
                w.Settle()
            end)
        end
        H.same({ #w.ignored, sent, #w.server.bought }, { 2 * case[2], 2 - 2 * case[2], 1 - case[2] }, what .. "ignored, sent, bought")
        if case[1] then
            H.same({ w.ignored[1].call, w.ignored[2].call, w.ignored[2].item }, { "SendSearchQuery", "PlaceBid", SACK }, what .. "which")
            H.eq(w.client.ready, true, what .. "the throttle stays free")
            w.notLoaded[SACK] = nil
            PlaceBid(w, id, 700)
            w.Settle()
            H.eq(#w.server.bought, 1, what .. "bought once it is there")
        end
    end
end)

H.test("test AH: options.listUpdates: the full scan's list is told of without a pause for its time, and pushes the items out", function()
    local w = Gear({ seed = 37, replicates = true, listUpdates = { seconds = { 100, 120 }, every = 0.25, flood = 5 },
        forgets = { holds = 20, seconds = 60, load = { 0.1, 0.1 } } })
    w.OtherPosts(SACK, 700, 1)
    local first, last, pause = nil, nil, 0
    local update = w.env.CreateFrame("Frame")
    update:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
    update:SetScript("OnEvent", function()
        local now = w.env.clock
        first, pause, last = first or now, math.max(pause, last and now - last or 0), now
    end)
    local asked = w.env.clock
    w.api.ReplicateItems()
    w.Until(function() return first ~= nil end, 15)
    w.Run(5)
    w.env.C_Item.RequestLoadItemDataByID(SACK)
    w.Run(0.3)
    H.eq(w.Held(SACK), true, "loaded")
    w.Run(1.5)
    H.eq(w.Held(SACK), false, "pushed out within 2 s, long before its 60 s")
    w.Run(150)
    H.same({ last - asked >= 99 and last - asked <= 120.5, pause <= 0.61 }, { true, true }, "how long, no pause: " .. (last - asked) .. ", " .. pause)
    w.env.C_Item.RequestLoadItemDataByID(SACK)
    w.Run(30)
    H.eq(w.Held(SACK), true, "the stream is over: it stays")
end)
