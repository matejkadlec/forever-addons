-- ForeverMarket trade/Purchase.lua: a purchase by your own click on the Buy tab (FRV-496), with a stubbed C_AuctionHouse.
-- Rules:
--   * a commodity: one start per click; a quote at or under the total shown is confirmed at once; a dearer one whose
--     units can all be at or under Up to waits for the second click; units above Up to, more than your gold, another
--     purchase's quote, no quote, none available or a failure buy nothing, and the purchase is given back (Cancel) while
--     the server still holds it
--   * a quote that waits for the click ends when it runs out, at a fight, when another row is chosen; a click counts only
--     once its total showed for half a second, again after the total changed
--   * an item sold per auction: PlaceBid once per click; bought: the next of its row or the next auction is the one a
--     click buys; ItemNotFound: that ID is gone, also while the AH still lists it, and is never offered again; another
--     error names itself; no answer keeps it out too; its own late answer counts after any of them; never yours, none
--     above Up to, only the row's variant
--   * one purchase at a time: none while the sniper's or Blizzard's waits or the answer to an earlier one is late, and the
--     sniper starts none and searches nothing while the tab's waits; the tab's answer is never taken for the sniper's
--   * a blocked call ends buying until /reload and does not stop the sniper
--   * what was bought leaves the prices shown until a newer answer; the purchase log has every purchase
-- What the live client does with these calls is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/AHTraffic.lua", "scan/Search.lua",
    "scan/SearchQueue.lua", "scan/Sniper.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Purchase.lua" }
local LEATHER, SWORD = 2318, 2488 -- a commodity and an item sold per auction

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().snipeRequireUnits = false
    env.clock = 1795100000
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.InCombatLockdown = function() return env.combat == true end
    env.SetOverrideBindingClick = function() end
    env.ClearOverrideBindings = function() end
    local tickers = {}
    env.C_Timer.NewTicker = function(_, fn)
        tickers[#tickers + 1] = fn
        return { Cancel = function() end }
    end
    function env.Tick() for _, fn in ipairs(tickers) do fn() end end
    env.money = 1000000
    env.GetMoney = function() return env.money end
    env.C_Item = { GetItemMaxStackSizeByID = function(id) return id == SWORD and 1 or 20 end }
    -- timers by the clock: env.Wait(seconds) runs what is due meanwhile
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (delay or 0), fn = fn } end
    function env.Wait(seconds)
        local goal = env.clock + seconds
        while true do
            local first
            for i, t in ipairs(queue) do
                if t.at <= goal and (not first or t.at < queue[first].at) then first = i end
            end
            if not first then break end
            local t = table.remove(queue, first)
            env.clock = math.max(env.clock, t.at)
            t.fn()
        end
        env.clock = goal
    end
    local ah = { results = {}, started = {}, confirmed = {}, cancelled = 0, bids = {}, left = 60 }
    ah.GetNumCommoditySearchResults = function(id) return #(ah.results[id] or {}) end
    ah.GetCommoditySearchResultInfo = function(id, i) return ah.results[id][i] end
    ah.StartCommoditiesPurchase = function(id, qty)
        ah.started[#ah.started + 1] = { id, qty }
        if ah.block == "start" then env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverMarket", "C_AuctionHouse.StartCommoditiesPurchase()") end
    end
    ah.ConfirmCommoditiesPurchase = function(id, qty) ah.confirmed[#ah.confirmed + 1] = { id, qty } end
    ah.CancelCommoditiesPurchase = function() ah.cancelled = ah.cancelled + 1 end
    ah.GetQuoteDurationRemaining = function() return ah.left end
    ah.PlaceBid = function(id, amount)
        ah.bids[#ah.bids + 1] = { id, amount }
        if ah.block == "bid" then env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverMarket", "C_AuctionHouse.PlaceBid()") end
    end
    env.C_AuctionHouse = ah
    FM.HookAHTraffic()
    env.FireEvent("PLAYER_LOGIN") -- the purchase log's hooks
    env.FireEvent("AUCTION_HOUSE_SHOW") -- the PlaceBid hook
    FM.ahOpen = true
    local w = { FM = FM, env = env, ah = ah, ended = {}, stages = {} }
    function w.on(p)
        if p.result then w.ended[#w.ended + 1] = p.result else w.stages[#w.stages + 1] = p.stage end
        w.p = p
    end
    -- a click on Buy: units of leather at the total shown
    function w.Commodity(units, shown, upTo, more)
        local ladder = w.info and w.info.ladder
        local p = { key = tostring(LEATHER), itemID = LEATHER, units = units, shown = shown, upTo = upTo, owner = "buy", on = w.on,
            cap = FM.PurchaseCap(ladder, units, upTo), info = w.info }
        for k, v in pairs(more or {}) do p[k] = v end
        return FM.PurchaseCommodity(p)
    end
    function w.Quote(total, units)
        env.FireEvent("COMMODITY_PRICE_UPDATED", math.floor(total / units), total)
    end
    function w.Auction(id, buyout, listed, more)
        local p = { key = tostring(SWORD), auctionID = id, buyout = buyout, listed = listed or 1, owner = "buy", on = w.on }
        for k, v in pairs(more or {}) do p[k] = v end
        return FM.PurchaseAuction(p)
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
    local FM, env, ah = w.FM, w.env, w.ah
    w.info = Info({ { 100, 5 }, { 110, 10 }, { 150, 20 } })
    H.eq(w.Commodity(8, 830, 120), true, "the click starts it")
    H.same(ah.started, { { LEATHER, 8 } }, "once, by item ID and units")
    H.eq(w.Commodity(8, 830, 120), false, "a second click before the answer starts nothing")
    H.eq(FM.SearchHeld(), "purchase", "the searches wait: the confirm goes first")
    w.Quote(830, 8)
    H.same(ah.confirmed, { { LEATHER, 8 } }, "confirmed in the quote's event")
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(w.ended, { "bought" }, "bought")
    H.same({ #ah.started, #ah.confirmed, ah.cancelled }, { 1, 1, 0 }, "one start, one confirm, no cancel")
    local buys = FM.R().buys
    H.eq(buys[#buys], string.format("%d,%d,8,830,Tester", env.clock, LEATHER), "in the purchase log")
    -- dearer, within Up to: the second click
    w.info = Info({ { 100, 5 }, { 110, 10 } })
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    H.eq(#ah.confirmed, 1, "not confirmed by itself")
    H.same({ FM.PurchasePending().stage, FM.PurchasePending().quote }, { "click", 870 }, "it waits for your click at the new total")
    H.eq(FM.SearchHeld() ~= "a purchase", true, "the searches go on meanwhile")
    w.Quote(800, 8)
    H.same({ #ah.confirmed, FM.PurchasePending().quote }, { 1, 800 }, "a new quote while it waits never confirms itself")
    H.same({ FM.PurchaseReady(), FM.PurchaseConfirm() }, { false, false }, "a double click does not take a total it could not read")
    env.Wait(0.4)
    w.Quote(800, 8)
    env.Wait(0.2)
    H.eq(FM.PurchaseReady(), true, "the same total again does not start it over")
    w.Quote(840, 8)
    H.eq(FM.PurchaseConfirm(), false, "another total does")
    local stages = #w.stages
    env.Wait(0.6)
    H.eq(#w.stages, stages + 1, "the tab hears that the click counts now")
    H.eq(FM.PurchaseConfirm(), true, "the second click")
    H.eq(#ah.confirmed, 2, "confirms")
    env.FireEvent("COMMODITY_PURCHASE_FAILED")
    H.eq(w.ended[2], "failed", "the server refused it")
    H.eq(FM.PurchaseConfirm(), false, "nothing waits any more")
    -- above Up to: nothing
    w.Commodity(8, 830, 120)
    w.Quote(1200, 8)
    H.same({ w.ended[3], #ah.confirmed, ah.cancelled, FM.PurchasePending() }, { "dearer", 2, 1, nil }, "refused and given back")
    H.eq(FM.PurchaseHeld(), nil, "the next one may start")
    -- more than your gold
    env.money = 850
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    H.same({ w.ended[4], #ah.confirmed }, { "gold", 2 }, "your gold")
end)

H.test("purchase: no quote, none available, a quote that runs out, a fight, another row chosen", function()
    local w = Load()
    local FM, env, ah = w.FM, w.env, w.ah
    w.info = Info({ { 100, 5 }, { 110, 10 } })
    w.Commodity(8, 830, 120)
    env.FireEvent("COMMODITY_PRICE_UNAVAILABLE")
    H.same({ w.ended[1], ah.cancelled }, { "unavailable", 1 }, "the units are gone")
    w.Commodity(8, 830, 120)
    env.Wait(5)
    H.same({ w.ended[2], ah.cancelled }, { "noquote", 2 }, "no price within 5 s")
    H.eq(FM.PurchaseHeld(), "the price of a cancelled purchase may still come", "its late quote would be taken for the next one's")
    H.eq(w.Commodity(8, 830, 120), false, "so none starts")
    w.Quote(830, 8)
    H.same({ FM.PurchaseHeld(), #ah.confirmed }, { nil, 0 }, "it came and bought nothing")
    -- the quote runs out before the second click
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    env.Wait(3)
    H.eq(FM.PurchasePending().stage, "click", "it lasts as long as the client says")
    ah.left = 0
    env.Wait(1)
    H.eq(w.ended[3], "expired", "run out")
    ah.left = 60
    -- a fight
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    env.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.eq(w.ended[4], "combat", "a fight gives it up")
    H.eq(w.Commodity(8, 830, 120), false, "none starts in combat")
    H.eq(w.Auction(1, 500), false, "no auction either")
    env.combat = false
    -- another row
    w.Commodity(8, 830, 120)
    w.Quote(870, 8)
    FM.PurchaseStop()
    H.same({ w.ended[5], #ah.confirmed }, { "stopped", 0 }, "nothing of all this bought anything")
    -- the AH closed
    w.Commodity(8, 830, 120)
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(w.ended[6], "closed", "the AH closed")
end)

H.test("purchase: a confirm without an answer keeps the next one waiting; its late answer is still yours", function()
    local w = Load()
    local FM, env = w.FM, w.env
    w.info = Info({ { 100, 50 } })
    w.Commodity(8, 800, 120)
    w.Quote(800, 8)
    env.Wait(15)
    H.eq(w.ended[1], "noanswer", "15 s without an answer")
    H.same({ FM.PurchaseHeld(), FM.PurchaseAnswers() }, { "the answer to an earlier purchase is late", true }, "the next one waits")
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended[2], FM.PurchaseHeld() }, { "bought", nil }, "it came: bought after all")
    H.eq(#FM.R().buys, 1, "logged once")
end)

H.test("purchase: what was bought leaves the prices shown until a newer answer", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(LEATHER)
    local info = Info({ { 100, 5 }, { 110, 10 }, { 150, 20 } })
    w.info = info
    H.eq(FM.PurchaseView(key, info), info, "nothing bought: the answer itself")
    w.Commodity(8, 830, 120)
    w.Quote(830, 8)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    local view = FM.PurchaseView(key, info)
    H.same({ view.ladder, view.qty }, { { { 110, 7 }, { 150, 20 } }, 27 }, "the 8 cheapest are yours now")
    H.same(info.ladder, { { 100, 5 }, { 110, 10 }, { 150, 20 } }, "the answer is left as it came")
    w.Commodity(7, 770, 120)
    w.Quote(770, 7)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(FM.PurchaseView(key, info).ladder, { { 150, 20 } }, "a second purchase on the same answer too")
    local newer = Info({ { 110, 7 } })
    H.eq(FM.PurchaseView(key, newer), newer, "a newer answer counts as it is")
end)

H.test("purchase: one auction per click, the cheapest under Up to first, never yours, never another variant", function()
    local w = Load()
    local FM, env, ah = w.FM, w.env, w.ah
    local key = tostring(SWORD)
    local info = Auctions({ 10, 400, 1, true }, { 11, 500, 2, false, "b1" }, { 12, 520, 1, false, "b2" }, { 13, 600, 1, false, "b1" },
        { 14, 900, 1, false, "b1" })
    FM.live[key] = info
    local function Next(upTo, bonus)
        local e = FM.PurchaseNext(FM.PurchaseView(key, info), upTo, bonus)
        return e and (e.auctionID .. "x" .. e.qty) or nil
    end
    H.same({ Next(700), Next(700, "b2"), Next(450) }, { "11x2", "12x1", nil }, "the cheapest; of a variant; yours at 400 is none")
    local ids = {}
    for i, e in ipairs(FM.PurchaseAuctions(FM.PurchaseView(key, info), "b1")) do ids[i] = e.auctionID end
    H.same(ids, { 11, 13, 14 }, "every auction of a variant that can be bought")
    H.eq(w.Auction(11, 500, 2), true, "the click")
    H.same(ah.bids, { { 11, 500 } }, "PlaceBid with its ID and its buyout, once")
    H.eq(w.Auction(11, 500, 2), false, "a second click before the answer does nothing")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 99)
    H.eq(#w.ended, 0, "another auction's answer")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.same({ w.ended[1], Next(700), FM.ItemBoughtSince(key, 0) }, { "bought", "11x1", 1 }, "one of the two bought, and counted")
    w.Auction(11, 500, 2)
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.eq(Next(700), "12x1", "the row is empty: the next one")
    H.eq(FM.PurchaseView(key, info).ladder[1][1], 520, "and the cheapest price")
    -- a new answer shows the row with what is left of it
    info = Auctions({ 11, 500, 1, false, "b1" }, { 12, 520, 1, false, "b2" })
    H.eq(Next(700), "11x1", "its quantity changed: what the AH says counts")
end)

H.test("purchase: an auction the server no longer has is remembered, also while the AH still lists it", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    local info = Auctions({ 11, 500, 1 }, { 12, 520, 1 }, { 13, 540, 1 }, { 14, 560, 1 })
    local function Next()
        local e = FM.PurchaseNext(FM.PurchaseView(key, info), 700)
        return e and e.auctionID
    end
    w.Auction(11, 500)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 10)
    H.eq(#w.ended, 0, "DatabaseError also answers the sniper's cancelled purchases: not this one's (FRV-617)")
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    H.same({ w.ended[1], FM.AuctionGone(11), Next() }, { "gone", true, 12 }, "ItemNotFound: gone, the next one is offered")
    info = Auctions({ 11, 500, 1 }, { 12, 520, 1 }, { 13, 540, 1 }, { 14, 560, 1 })
    local view = FM.PurchaseView(key, info)
    H.same({ Next(), view.list[1].gone, view.ladder[1][1], view.qty }, { 12, true, 520, 3 },
        "a later search still lists it: grey, in no price and never offered")
    w.Auction(12, 520)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
    H.same({ w.ended[2], w.p.detail, Next() }, { "refused", 1, 12 }, "another error names itself and keeps the auction")
    w.Auction(12, 520)
    env.Wait(10)
    H.same({ w.ended[3], Next() }, { "noanswer", 13 }, "no answer: it may be yours already, not offered again")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 12)
    H.same({ w.ended[4], FM.AuctionGone(12) }, { "bought", false }, "its late answer")
    H.eq(Next(), 13, "and it is yours")
    -- an error of another action was taken for the answer: its own one still counts, for a minute
    w.Auction(13, 540)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 13)
    H.same({ w.ended[5], w.ended[6], Next() }, { "refused", "bought", 14 }, "bought after all")
    w.Auction(14, 560)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
    env.Wait(61)
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 14)
    H.eq(w.ended[8], nil, "a minute later it is another purchase's")
    -- the log: the attempts and the IDs the next answer lists
    FM.live[key] = { t = env.clock, list = info.list }
    FM.PurchaseListed(key)
    FM.PurchaseListed(key)
    local log = FM.R().buyLog
    H.same({ #log, log[1], log[#log] }, { 8, env.clock - 71 .. ",i,2488,11,500,1,gone,4,0",
        env.clock .. ",l,2488,11:500:1/12:520:1/13:540:1/14:560:1" }, "each attempt, then the list once")
end)

H.test("purchase: one at a time with the sniper and Blizzard's buy window, both ways", function()
    local w = Load()
    local FM, env, ah = w.FM, w.env, w.ah
    w.info = Info({ { 100, 50 } })
    FM.snipeWindowShown = true
    FM.SnipeStart()
    FM.SnipeSet("4304", 100, 20)
    local function Offer()
        ah.results[4304] = { { unitPrice = 90, quantity = 10, numOwnerItems = 0 } }
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 4304)
    end
    Offer()
    local budget = FM.SnipeBudgetLeft()
    -- the tab's purchase on its way: the sniper's wheel starts nothing
    H.eq(w.Commodity(8, 800, 120), true, "the tab's")
    FM.SnipeBuyClick()
    H.eq(#ah.started, 1, "the sniper starts none")
    w.Quote(800, 8)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended[1], FM.SnipeItemState("4304").got or 0 }, { "bought", 0 }, "the answer is the tab's, the sniper counts nothing")
    H.eq(FM.SnipeBudgetLeft(), budget, "nor spends its budget")
    -- the sniper's on its way: the tab starts none
    Offer()
    FM.SnipeBuyClick()
    H.same(ah.started[2], { 4304, 10 }, "the sniper's")
    H.eq(FM.PurchaseHeld(), "the sniper's purchase waits for its answer", "the tab says why it waits")
    H.same({ w.Commodity(8, 800, 120), w.Auction(11, 500) }, { false, false }, "neither kind starts")
    env.FireEvent("COMMODITY_PRICE_UPDATED", 90, 900)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ FM.SnipeItemState("4304").got, #w.ended, FM.PurchaseHeld() }, { 10, 1, nil }, "the sniper's answer; then the tab may again")
    -- an auction of the tab on its way holds the sniper too, one of the Upgrades window does not (as before)
    w.Auction(11, 500)
    H.eq(FM.PurchaseHoldsSniper(), "a purchase of the Buying tab waits for its answer", "an auction too")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    w.Auction(12, 500, 1, { owner = "upgrade" })
    H.eq(FM.PurchaseHoldsSniper(), nil, "the Upgrades window's leaves the sniper alone")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 12)
    -- Blizzard's buy window: none starts; opened meanwhile, ours is let go without a cancel, which would end its own
    local dialog = { shown = true, IsShown = function(self) return self.shown end }
    env.AuctionHouseFrame = { BuyDialog = dialog }
    H.eq(w.Commodity(8, 800, 120), false, "Blizzard's buy window is open")
    dialog.shown = false
    w.Commodity(8, 800, 120)
    local cancelled = ah.cancelled
    ah.StartCommoditiesPurchase(4304, 3) -- another caller's
    H.same({ w.ended[#w.ended], ah.cancelled }, { "other", cancelled }, "another purchase took its place: no cancel")
    env.FireEvent("COMMODITY_PRICE_UPDATED", 100, 300)
    H.eq(#ah.confirmed, 2, "and its quote is not confirmed")
end)

H.test("purchase: the sniper searches nothing while the Buy tab's waits for the server, and goes on after it", function()
    local w = Load()
    local FM, env, ah = w.FM, w.env, w.ah
    local searched = {}
    ah.MakeItemKey = function(id) return { itemID = id } end
    ah.SendSearchQuery = function(itemKey) searched[#searched + 1] = itemKey.itemID end
    ah.IsThrottledMessageSystemReady = function() return true end
    w.info = Info({ { 100, 50 } })
    FM.snipeWindowShown = true
    FM.SnipeStart()
    FM.SnipeSet("4304", 100, 20)
    local function Ticks() -- the sniper's and the queue's next turn, its last search's answer long given up
        local from = #searched
        env.Wait(30)
        env.Tick()
        return #searched - from
    end
    H.eq(Ticks(), 1, "it searches its item")
    local function During(waits) -- turns within the purchase's own time
        env.clock = env.clock + 30
        local from = #searched
        env.Tick()
        H.eq(#searched - from, waits and 0 or 1, waits and "waits" or "goes on")
    end
    w.Commodity(8, 800, 120)
    H.eq(FM.PurchaseWaits(), true, "the price is on its way")
    During(true)
    w.Quote(840, 8)
    During(false) -- waits for your click, not for the server
    H.eq(FM.PurchaseConfirm(), true, "(the second click)")
    During(true)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    During(false)
    w.Auction(12, 500, 1, { owner = "upgrade" })
    H.eq(FM.PurchaseWaits(), false, "the Upgrades window's holds no search, as before")
end)

H.test("purchase: a blocked call ends buying from here until /reload, the sniper goes on", function()
    for _, kind in ipairs({ "start", "bid" }) do
        local w = Load()
        local FM, env, ah = w.FM, w.env, w.ah
        w.info = Info({ { 100, 50 } })
        FM.snipeWindowShown = true
        FM.SnipeStart()
        ah.block = kind
        local out
        if kind == "start" then out = w.Commodity(8, 800, 120) else out = w.Auction(11, 500) end
        H.same({ out, w.ended[1], FM.PurchaseBlocked() }, { false, "blocked", true }, kind .. ": blocked")
        ah.block = nil
        H.same({ w.Commodity(8, 800, 120), w.Auction(11, 500), FM.PurchaseHeld() },
            { false, false, "the game blocked a purchase of this AddOn" }, kind .. ": no more calls")
        H.eq(FM.SnipeHalted() and true or false, false, kind .. ": the sniper still runs")
        env.FireEvent("ADDON_ACTION_BLOCKED", "SomeAddOn", "C_AuctionHouse.PlaceBid()")
    end
    local w = Load()
    w.env.FireEvent("ADDON_ACTION_BLOCKED", "SomeAddOn", "C_AuctionHouse.PlaceBid()")
    H.eq(w.FM.PurchaseBlocked(), false, "another AddOn's blocked call is not ours")
end)
