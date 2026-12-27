-- ForeverFreeMarket trade/Purchase.lua: a purchase by your own click on the Buy tab (FRV-496), with a stubbed C_AuctionHouse.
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

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/AHTraffic.lua", "scan/Search.lua",
    "scan/SearchQueue.lua", "scan/sniper/", "trade/Crafts.lua", "trade/Cost.lua", "trade/Purchase.lua" }
local LEATHER, SWORD = 2318, 2488 -- a commodity and an item sold per auction

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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
        if ah.block == "start" then env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.StartCommoditiesPurchase()") end
    end
    ah.ConfirmCommoditiesPurchase = function(id, qty) ah.confirmed[#ah.confirmed + 1] = { id, qty } end
    ah.CancelCommoditiesPurchase = function() ah.cancelled = ah.cancelled + 1 end
    ah.GetQuoteDurationRemaining = function() return ah.left end
    ah.PlaceBid = function(id, amount)
        ah.bids[#ah.bids + 1] = { id, amount }
        if ah.block == "bid" then env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.PlaceBid()") end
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
    H.eq(FM.PurchaseHeld(), "the price of a cancelled purchase may still come, at most 30 s more", "its late quote would be taken for the next one's")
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
    H.same({ FM.PurchaseHeld(), FM.PurchaseAnswers() }, { "the answer to an earlier purchase is late, at most 30 s more", true }, "the next one waits")
    env.Wait(10)
    H.eq(FM.PurchaseHeld(), "the answer to an earlier purchase is late, at most 20 s more", "the line counts down")
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended[2], FM.PurchaseHeld() }, { "bought", nil }, "it came: bought after all")
    H.eq(#FM.R().buys, 1, "logged once")
end)

-- FRV-1041: a hold ends when the outcome shows
H.test("purchase: a confirm without an answer holds the next one until your gold or a newer list tells what it did", function()
    local function Late()
        local w = Load()
        w.info = Info({ { 100, 50 } })
        w.Commodity(8, 800, 120)
        w.Quote(800, 8)
        w.env.Wait(15)
        H.same({ w.ended, w.FM.PurchaseHeld() ~= nil }, { { "noanswer" }, true }, "no answer: the next one waits")
        return w, w.FM, w.env
    end
    -- the item's list, asked for after the confirm, and your gold is all there
    local w, FM, env = Late()
    FM.PurchaseSearched("2318", nil, env.GetTime() - 15)
    H.eq(FM.PurchaseHeld() ~= nil, true, "a list asked for with the confirm tells nothing")
    FM.PurchaseSearched("1", nil)
    H.eq(FM.PurchaseHeld() ~= nil, true, "nor does another item's")
    FM.PurchaseSearched("2318", nil)
    H.same({ w.ended, FM.PurchaseHeld() }, { { "noanswer", "lost" }, nil }, "not bought: Buy is free")
    -- gold less by exactly the quote
    w, FM, env = Late()
    env.money = env.GetMoney() - 800
    env.FireEvent("PLAYER_MONEY")
    H.same({ w.ended, FM.PurchaseHeld() }, { { "noanswer", "bought" }, nil }, "bought")
    -- other gold that left: nobody can tell any more
    w, FM, env = Late()
    env.money = env.GetMoney() - 5
    env.FireEvent("PLAYER_MONEY")
    FM.PurchaseSearched("2318", nil)
    H.same({ w.ended, FM.PurchaseHeld() ~= nil }, { { "noanswer" }, true }, "it waits its time")
    env.Wait(30)
    H.eq(FM.PurchaseHeld(), nil, "no longer than the line said")
    -- the gold leaves while the confirm still waits: its own answer has 2 s more
    w = Load()
    FM, env = w.FM, w.env
    w.info = Info({ { 100, 50 } })
    w.Commodity(8, 800, 120)
    w.Quote(800, 8)
    env.money = env.GetMoney() - 800
    env.FireEvent("PLAYER_MONEY")
    env.Wait(1.9)
    H.same(w.ended, {}, "its answer may come")
    env.Wait(0.2)
    H.same({ w.ended, FM.PurchaseHeld() }, { { "bought" }, nil }, "paid for")
end)

-- FRV-1041: the next purchase can start while the log still waits for the answer of one that ended without it
H.test("purchase: after a confirm that ended without its answer the log has the next purchase's own item, units and price", function()
    local CLOTH = 2589
    local function Lines(FM)
        local out = {}
        for i, line in ipairs(FM.R().buys or {}) do out[i] = line:match("^%d+,([^,]+,%d+,%d+)") end
        return out
    end
    -- 8 leather for 800, to its confirm
    local function Leather()
        local w = Load()
        w.info = Info({ { 100, 50 } })
        w.Commodity(8, 800, 120)
        w.Quote(800, 8)
        return w, w.FM, w.env
    end
    -- then 20 cloth for 1000, answered
    local function Cloth(w)
        H.eq(w.Commodity(20, 1000, 60, { key = tostring(CLOTH), itemID = CLOTH, cap = 1200 }), true, "the next purchase starts")
        w.Quote(1000, 20)
        w.env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        H.eq(w.ended[#w.ended], "bought", "and is bought")
    end
    local OWN, FIRST = CLOTH .. ",20,1000", LEATHER .. ",8,800"
    -- the list told that it was not bought
    local w, FM, env = Leather()
    env.Wait(16)
    FM.PurchaseSearched(tostring(LEATHER), nil)
    H.eq(w.ended[2], "lost", "not bought")
    Cloth(w)
    H.same(Lines(FM), { OWN }, "after lost")
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(Lines(FM), { OWN, FIRST }, "the first one's answer after all is logged as its own")
    -- its time ran out: nobody looks meanwhile
    w, FM, env = Leather()
    env.Wait(46)
    Cloth(w)
    H.same(Lines(FM), { OWN }, "after its time")
    -- the client dropped it
    w, FM, env = Leather()
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    H.eq(w.ended[1], "dropped", "never asked")
    Cloth(w)
    H.same(Lines(FM), { OWN }, "after a dropped one")
    -- your gold told that it was bought: late, and while it waits
    for _, wait in ipairs({ 16, 1 }) do
        w, FM, env = Leather()
        env.Wait(wait)
        env.money = env.money - 800
        env.FireEvent("PLAYER_MONEY")
        env.Wait(2.1)
        H.same({ w.ended[#w.ended], Lines(FM) }, { "bought", { FIRST } }, "logged by its gold")
        Cloth(w)
        H.same(Lines(FM), { FIRST, OWN }, "then the next one")
        env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        H.same(Lines(FM), { FIRST, OWN }, "its own answer after that logs nothing twice")
    end
end)

H.test("purchase: a \"bought\" after the list said no is heard until another purchase is started", function()
    local function Lost()
        local w = Load()
        w.info = Info({ { 100, 50 } })
        w.Commodity(8, 800, 120)
        w.Quote(800, 8)
        w.env.Wait(16)
        w.FM.PurchaseSearched(tostring(LEATHER), nil)
        H.same({ w.ended, w.FM.PurchaseHeld() }, { { "noanswer", "lost" }, nil }, "Buy is free")
        return w, w.FM, w.env
    end
    local w, FM, env = Lost()
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended[3], #FM.R().buys }, { "bought", 1 }, "bought after all, logged once")
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.eq(#w.ended, 3, "told once")
    -- somebody else's purchase since: the answer may be that one's
    w, FM, env = Lost()
    w.ah.StartCommoditiesPurchase(4306, 5)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(w.ended, { "noanswer", "lost" }, "not taken for it")
end)

H.test("purchase: a commodity's call the client drops was never asked, nothing waits for it", function()
    local w = Load()
    local FM, env, ah = w.FM, w.env, w.ah
    w.info = Info({ { 100, 50 } })
    w.Commodity(8, 800, 120)
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    H.same({ w.ended, FM.PurchaseHeld() }, { { "dropped" }, nil }, "the start: no price can come")
    w.Commodity(8, 800, 120)
    w.Quote(800, 8)
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    H.same({ w.ended, FM.PurchaseHeld(), ah.cancelled }, { { "dropped", "dropped" }, nil, 1 }, "the confirm: its price is given back")
    -- one that was sent has its answer coming: that event is another request's
    w.Commodity(8, 800, 120)
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    H.eq(FM.PurchasePending() ~= nil, true, "it goes on")
end)

H.test("purchase: a success is the tab's only while its confirm waits and nobody else's purchase came since (FRV-1039)", function()
    -- a confirm without an answer
    local function Late()
        local w = Load()
        w.info = Info({ { 100, 50 } })
        w.Commodity(10, 1000, 200)
        w.Quote(1000, 10)
        w.env.Wait(15)
        H.same(w.ended, { "noanswer" }, "no answer")
        return w, w.FM, w.env
    end
    -- ten minutes later, at another visit, a purchase in Blizzard's own window (q2b3 of FRV-1035)
    local w, FM, env = Late()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    env.Wait(600)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(w.ended, { "noanswer" }, "not the tab's")
    -- a minute later at the same visit
    w, FM, env = Late()
    env.Wait(61)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same({ w.ended, FM.PurchaseAnswers(), FM.PurchaseHeld() }, { { "noanswer" }, false, nil }, "its time is over by itself")
    -- another caller's meanwhile
    w, FM, env = Late()
    w.ah.StartCommoditiesPurchase(4306, 5)
    H.same({ FM.PurchaseAnswers(), FM.PurchaseHeld() }, { false, "the answer to an earlier purchase is late, at most 30 s more" }, "the next answer may be that one's")
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(w.ended, { "noanswer" }, "nobody knows whose it is")
    env.Wait(61)
    H.eq(FM.PurchaseHeld(), nil, "and Buy is free after its time")
    -- while the confirm waits: one only started cannot be answered as bought, a confirmed one can
    for _, confirmed in ipairs({ false, true }) do
        w = Load()
        w.info = Info({ { 100, 50 } })
        w.Commodity(10, 1000, 200)
        w.Quote(1000, 10)
        w.ah.StartCommoditiesPurchase(4306, 5)
        if confirmed then w.ah.ConfirmCommoditiesPurchase(4306, 5) end
        w.env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        H.same(w.ended, not confirmed and { "bought" } or {}, confirmed and "another one confirmed" or "another one started")
    end
end)

H.test("purchase: what was bought leaves the prices shown until an answer asked for after it (FRV-1040)", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(LEATHER)
    local info = Info({ { 100, 5 }, { 110, 10 }, { 150, 20 } })
    info.sent = env.clock - 2
    w.info = info
    H.eq(FM.PurchaseView(key, info), info, "nothing bought: the answer itself")
    w.Commodity(8, 830, 120)
    w.Quote(830, 8)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    local view = FM.PurchaseView(key, info)
    H.same({ view.ladder, view.qty }, { { { 110, 7 }, { 150, 20 } }, 27 }, "the 8 cheapest are yours now")
    H.same(info.ladder, { { 100, 5 }, { 110, 10 }, { 150, 20 } }, "the answer is left as it came")
    env.clock = env.clock + 1
    local between = env.clock
    env.clock = env.clock + 1
    w.Commodity(7, 770, 120)
    w.Quote(770, 7)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    H.same(FM.PurchaseView(key, info).ladder, { { 150, 20 } }, "a second purchase on the same answer too")
    local late = Info({ { 100, 5 }, { 110, 10 }, { 150, 20 } })
    late.sent = info.sent + 1
    H.same(FM.PurchaseView(key, late).ladder, { { 150, 20 } }, "read after them, asked for before: it knows of neither")
    local one = Info({ { 110, 7 }, { 150, 20 } })
    one.sent = between
    H.same(FM.PurchaseView(key, one).ladder, { { 150, 20 } }, "asked for between the two: only the second one's units are taken off")
    local newer = Info({ { 110, 7 } })
    newer.sent = env.clock
    H.eq(FM.PurchaseView(key, newer), newer, "one asked for after them counts as it is")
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

---------------------------------------------------------------- a PlaceBid that ended without its answer (FRV-1034)

-- The auctions the item's next answer lists, its search sent `ago` seconds ago (nil: now); w.info is what the tab shows
local function Listed(w, ago, ...)
    local key = tostring(SWORD)
    w.info = Auctions(...)
    w.info.t = w.env.clock
    w.FM.live[key] = w.info
    w.FM.PurchaseListed(key)
    w.FM.PurchaseSearched(key, nil, w.env.clock - (ago or 0))
end

local function NextOf(w)
    local e = w.FM.PurchaseNext(w.FM.PurchaseView(tostring(SWORD), w.info), 700)
    return e and e.auctionID
end

local A, B, C = { 11, 500, 1 }, { 12, 520, 1 }, { 13, 540, 1 }

H.test("purchase: no answer: nothing of the item is bought until a newer search tells; still listed, the same auction can be bought", function()
    local w = Load()
    local FM, env, ah = w.FM, w.env, w.ah
    local key = tostring(SWORD)
    Listed(w, 0, A, B, C)
    w.Auction(11, 500)
    env.Wait(9.9)
    H.eq(#w.ended, 0, "it waits")
    env.Wait(0.2)
    H.same({ w.ended[1], FM.PurchasePending(), FM.PurchaseUndecided(key).how, (FM.AuctionTried(11)) }, { "noanswer", nil, "noanswer", "noanswer" }, "no answer is not gone")
    H.same({ w.Auction(12, 520), w.Auction(11, 500), #ah.bids }, { false, false, 1 }, "no other auction and not the same one: it may be yours already")
    H.eq(w.Auction(12, 520, 1, { owner = "upgrade" }), false, "from no window")
    H.eq(w.Auction(99, 300, 1, { key = "7542" }), true, "another item can be bought")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 99)
    Listed(w, 5, A, B, C)
    H.eq(FM.PurchaseUndecided(key) ~= nil, true, "an answer to a search older than the end of the wait tells nothing")
    Listed(w, 0, A, B, C)
    H.same({ w.ended[#w.ended], w.p.first, FM.PurchaseUndecided(key), (FM.AuctionTried(11)), NextOf(w) }, { "again", "noanswer", nil, "again", 11 },
        "a newer one still lists it: not bought, and offered again")
    H.eq(w.Auction(11, 500), true, "a click buys it, without /reload")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.same({ w.ended[#w.ended], (FM.AuctionTried(11)), FM.ItemBoughtSince(key, 0), NextOf(w) }, { "bought", nil, 1, 12 }, "bought once")
end)

H.test("purchase: while a late answer can still come the same auction goes before a cheaper one that came meanwhile (FRV-1178)", function()
    local key = tostring(SWORD)
    local NEW = { 14, 450, 1 }
    local w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(10.1)
    Listed(w, 0, NEW, A, B)
    H.same({ NextOf(w), w.FM.PurchaseAgain(11), w.FM.PurchaseAgain(14) }, { 11, true, false }, "not the cheaper one")
    H.eq(w.Auction(11, 500), true, "tried again")
    w.env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.same({ w.ended[#w.ended], w.FM.ItemBoughtSince(key, 0), NextOf(w) }, { "bought", 1, 14 }, "one bought, then the cheapest")
    -- the AH closed and opened meanwhile
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(10.1)
    Listed(w, 0, NEW, A, B)
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    w.env.FireEvent("AUCTION_HOUSE_SHOW")
    H.eq(NextOf(w), 11, "a new visit changes nothing")
    -- a minute after the click no answer is heard any more
    w.env.Wait(50)
    H.eq(NextOf(w), 14, "the cheapest again")
    -- above Up to, and no longer listed
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(10.1)
    Listed(w, 0, NEW, A, B)
    H.eq(w.FM.PurchaseNext(w.info, 480).auctionID, 14, "never above Up to")
    Listed(w, 0, NEW, B)
    H.eq(NextOf(w), 14, "sold: another one can be bought")
    -- a click the client did not take asked for nothing
    w = Load()
    Listed(w, 0, A, B)
    w.env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    w.Auction(11, 500)
    w.env.Wait(0.1)
    H.eq(w.ended[1], "nottaken", "(not taken)")
    Listed(w, 0, NEW, A, B)
    H.eq(NextOf(w), 14, "nothing can come of it")
end)

H.test("purchase: no answer, then bought late: by its own answer, by your gold, or gone from the list", function()
    local key = tostring(SWORD)
    -- its own answer, however late, while it is not decided
    local w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(130)
    w.env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.same({ w.ended, w.FM.PurchaseUndecided(key), w.FM.ItemBoughtSince(key, 0), NextOf(w) }, { { "noanswer", "bought" }, nil, 1, 12 }, "its late answer")
    -- your gold: less by exactly its price
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(11)
    w.env.money = w.env.money - 30
    w.env.FireEvent("PLAYER_MONEY")
    H.eq(w.FM.PurchaseUndecided(key) ~= nil, true, "another amount is something else")
    w.env.money = w.env.money - 500
    w.env.FireEvent("PLAYER_MONEY")
    H.same({ w.ended, w.FM.PurchaseUndecided(key), w.FM.ItemBoughtSince(key, 0) }, { { "noanswer", "bought" }, nil, 1 }, "its price left your gold")
    w.env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.same({ #w.ended, w.FM.ItemBoughtSince(key, 0) }, { 2, 1 }, "its own answer after that counts no second one")
    -- during the wait: 2 s for the own answer, then the gold is taken for it; an error meanwhile is another action's
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.money = w.env.money - 500
    w.env.FireEvent("PLAYER_MONEY")
    w.env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    H.eq(#w.ended, 0, "paid: no error is its answer")
    w.env.Wait(2)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "bought" }, 1 }, "paid, no answer: bought")
    -- gold that left with another purchase tells nothing of this one
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(11)
    w.Auction(99, 500, 1, { key = "7542" })
    w.env.money = w.env.money - 500
    w.env.FireEvent("PLAYER_MONEY")
    w.env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 99)
    H.eq(w.FM.PurchaseUndecided(key) ~= nil, true, "the other purchase's gold")
    Listed(w, 0, B)
    H.same({ w.ended[#w.ended], w.p.sure, NextOf(w) }, { "lost", false, 12 }, "not listed any more: gone, nobody knows to whom")
    -- not listed and the gold still there: someone else has it
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(10)
    Listed(w, 0, B)
    H.same({ w.ended, w.p.sure, w.FM.ItemBoughtSince(key, 0), NextOf(w) }, { { "noanswer", "lost" }, true, 0, 12 }, "not listed, not paid: the next one")
end)

H.test("purchase: gold that could be another purchase's, or left away from the AH, books nothing and proves nothing", function()
    local key = tostring(SWORD)
    local function Pay(w, amount)
        w.env.money = w.env.money - amount
        w.env.FireEvent("PLAYER_MONEY")
    end
    local function Result(w) return { w.ended[#w.ended], w.p.sure, w.FM.ItemBoughtSince(key, 0) } end
    -- the same amount paid to a trainer after the AH closed
    local w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(11)
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    w.FM.ahOpen = false
    Pay(w, 500)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "noanswer" }, 0 }, "away from the AH: not taken for it")
    w.FM.ahOpen = true
    Listed(w, 0, B)
    H.same(Result(w), { "lost", false, 0 }, "nor is your gold said to be still there")
    -- at the AH, but long after the click
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    w.env.Wait(61)
    Pay(w, 500)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "noanswer" }, 0 }, "a minute later: not taken for it")
    -- two of one price: the first bought late while the second waits
    local D = { 14, 500, 1 }
    w = Load()
    Listed(w, 0, A, D)
    w.Auction(11, 500)
    w.env.Wait(10)
    Listed(w, 0, D)
    H.eq(w.ended[2], "lost", "(the first is not listed)")
    w.Auction(14, 500)
    Pay(w, 500)
    w.env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    w.env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    w.env.Wait(3)
    H.same({ w.ended[3], w.ended[4], w.ended[5], w.FM.ItemBoughtSince(key, 0) }, { "gone", "bought", nil, 1 }, "one paid, one booked")
    Listed(w, 0)
    H.same(Result(w), { "lost", false, 1 }, "the second is not booked by the first one's gold")
    -- its own answer first, its gold after the next click
    w = Load()
    Listed(w, 0, A, D)
    w.Auction(11, 500)
    w.env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    w.Auction(14, 500)
    Pay(w, 500)
    w.env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    w.env.Wait(3)
    H.same({ w.ended, w.FM.ItemBoughtSince(key, 0) }, { { "bought", "gone" }, 1 }, "the first one's gold")
    Listed(w, 0)
    H.same(Result(w), { "lost", true, 1 }, "and none left for the second")
    Listed(w, 0, B)
    w.Auction(12, 520)
    Pay(w, 520)
    w.env.Wait(2)
    H.same({ w.ended[4], w.FM.ItemBoughtSince(key, 0) }, { "bought", 2 }, "(the next one's own gold counts)")
    -- a purchase asked elsewhere just before the click
    for _, before in ipairs({ 1, 11 }) do
        w = Load()
        Listed(w, 0, A, B)
        w.ah.PlaceBid(99, 500) -- on Blizzard's own page, its gold not gone yet
        w.env.Wait(before)
        H.eq(w.Auction(11, 500), true, "(the click goes out)")
        Pay(w, 500)
        w.env.Wait(3)
        H.same(w.ended, before == 11 and { "bought" } or {}, before .. " s before it")
    end
    -- more left in one go than its price
    w = Load()
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    Pay(w, 530)
    w.env.Wait(10)
    Listed(w, 0, B)
    H.same(Result(w), { "lost", false, 0 }, "its price may be in it")
end)

H.test("purchase: the answer of one variant decides nothing about an auction of another, whose rows are from before", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    -- the item's entry after a search of one variant: its rows new, the other's as they were (scan/Search.lua WithVariant)
    local function Told(bonus, ...)
        w.info = Auctions(...)
        w.info.t = env.clock
        FM.live[key] = w.info
        FM.PurchaseSearched(key, bonus, env.clock)
    end
    local function Row(id, unit, bonus) return { id, unit, 1, nil, bonus } end
    Listed(w, 0, Row(11, 500, "a"), Row(12, 520, "b"))
    w.Auction(11, 500, 1, { variant = "a" })
    env.Wait(10)
    Told("b", Row(11, 500, "a"), Row(12, 520, "b"))
    H.same({ w.ended, (FM.AuctionTried(11)) }, { { "noanswer" }, "noanswer" }, "still not decided: that row is the old one")
    Told("a", Row(12, 520, "b"))
    H.same({ w.ended[2], NextOf(w) }, { "lost", 12 }, "its own variant's answer tells")
    -- a bid of yours stays the highest until its own variant's rows are new
    w = Load()
    FM, env = w.FM, w.env
    Listed(w, 0, Row(11, 500, "a"), Row(12, 520, "b"))
    FM.PurchaseBid({ key = key, auctionID = 11, bid = 100, minBid = 100, buyout = 500, variant = "a", owner = "buy", on = w.on })
    env.FireEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 0, "Gladius", 11)
    H.eq(FM.BidState(11), "placed", "taken")
    env.Wait(2)
    Told("b", Row(11, 500, "a"), Row(12, 520, "b"))
    H.eq(FM.BidState(11), "placed", "the other variant's answer")
    Told("a", Row(11, 500, "a"), Row(12, 520, "b"))
    H.eq(FM.BidState(11), nil, "its own")
end)

H.test("purchase: a first batch that ends before the auction's price does not tell that it is gone; twice, your gold does", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    local function Part(upTo, ...)
        w.info = Auctions(...)
        w.info.t, w.info.partial, w.info.upTo = env.clock, true, upTo
        FM.live[key], FM.livePartial[key] = nil, w.info
        FM.PurchaseSearched(key, nil, env.clock)
    end
    Listed(w, 0, A, B, C)
    w.Auction(13, 540)
    env.Wait(10)
    Part(520, A, B)
    H.eq(FM.PurchaseUndecided(key) ~= nil, true, "the batch ends at 520: nothing is known of one at 540")
    Part(520, A, B)
    H.same({ w.ended[2], w.p.unseen, (FM.AuctionTried(13)) }, { "again", true, "again" }, "the next one ends there too: not paid, not bought")
    w.Auction(11, 500)
    env.Wait(10)
    Part(520, B)
    H.same({ w.ended[4], w.p.unseen }, { "lost", nil }, "a batch that goes past its price tells")
end)

H.test("purchase: ItemNotFound greys it until the next answer; one the server does not find twice blocks no other", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    Listed(w, 0, A, B, C)
    w.Auction(11, 500)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 10)
    H.eq(#w.ended, 0, "DatabaseError also answers the sniper's cancelled purchases: not this one's (FRV-617)")
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    H.same({ w.ended[1], (FM.AuctionTried(11)), w.Auction(12, 520) }, { "gone", "gone", false }, "not decided: the error names no auction")
    Listed(w, 0, A, B, C)
    H.eq(FM.PurchaseUndecided(key) ~= nil, true, "a search of the same second may be older than the purchase")
    env.Wait(1)
    Listed(w, 0, A, B, C)
    H.same({ w.ended[2], w.p.first, NextOf(w) }, { "again", "gone", 11 }, "still listed: it can be clicked again")
    w.Auction(11, 500)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    env.Wait(1)
    Listed(w, 0, A, B, C)
    local view = FM.PurchaseView(key, w.info)
    H.same({ w.ended[4], select(2, FM.AuctionTried(11)), NextOf(w), view.list[1].ghost, view.ladder[1][1], view.qty },
        { "again", true, 12, true, 520, 2 }, "not found twice: the next one is offered, it is in no price")
    local ids = {}
    for i, e in ipairs(FM.PurchaseAuctions(view)) do ids[i] = e.auctionID end
    H.same(ids, { 11, 12, 13 }, "it can still be chosen by hand")
    H.eq(w.Auction(11, 500), true, "and tried again")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.same({ w.ended[5], (FM.AuctionTried(11)) }, { "bought", nil }, "it was there after all")
    -- the list drops it: nothing is kept of it
    Listed(w, 0, B, C)
    w.Auction(12, 520)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
    H.same({ w.ended[6], w.p.detail }, { "refused", 1 }, "another error names itself")
    env.Wait(1)
    Listed(w, 0, B, C)
    H.eq((FM.AuctionTried(12)), "again", "still listed")
    Listed(w, 0, C)
    H.eq((FM.AuctionTried(12)), nil, "forgotten with the listing")
end)

H.test("purchase: an error of another action marks no auction; the own answer counts after it", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local key = tostring(SWORD)
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4) -- another action's
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.same({ w.ended, (FM.AuctionTried(11)), FM.PurchaseUndecided(key), NextOf(w) }, { { "gone", "bought" }, nil, nil, 12 }, "bought after all")
    w.Auction(12, 520)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
    env.Wait(2)
    Listed(w, 0, B)
    H.eq(w.ended[4], "again", "decided")
    env.Wait(61)
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 12)
    H.eq(w.ended[5], nil, "a minute after the click it is another purchase's")
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq((FM.AuctionTried(12)), nil, "no mark outlives the visit")
end)

H.test("purchase: a call the client drops frees Buy at once, one it does not take needs a new list, one it queues is waited for", function()
    local w = Load()
    local FM, env, ah = w.FM, w.env, w.ah
    local key = tostring(SWORD)
    local PlaceBid = ah.PlaceBid
    local during = {}
    ah.PlaceBid = function(...)
        PlaceBid(...)
        for _, event in ipairs(during) do env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_" .. event) end
    end
    FM.HookAHTraffic()
    Listed(w, 0, A, B)
    -- a client that never told of a request yet: nothing is concluded from its silence
    w.Auction(11, 500)
    env.Wait(1)
    H.eq(#w.ended, 0, "no word from the client at all: it waits")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT") -- (a search)
    Listed(w, 0, A, B)
    -- the client takes the call and does nothing
    w.Auction(11, 500)
    env.Wait(0.1)
    H.same({ w.ended[2], FM.PurchasePending(), FM.PurchaseUndecided(key), (FM.AuctionTried(11)) }, { "nottaken", nil, FM.purchase.tried[11], "nottaken" }, "said in the next frame, undecided")
    H.same({ w.Auction(11, 500), w.Auction(12, 520), FM.PurchaseDeaf(key) }, { false, false, false }, "nothing of the item before a new list")
    FM.PurchaseSearched(key, nil, env.clock - 1)
    H.eq(#w.ended, 2, "an older search tells nothing")
    Listed(w, 0, B)
    H.eq(#w.ended, 2, "not listed in one sent at once: its answer may be on its way")
    Listed(w, 0, A, B)
    H.same({ w.ended[3], w.p.first, (FM.AuctionTried(11)) }, { "again", "nottaken", "again" }, "listed: it can be clicked again")
    w.Auction(11, 500)
    env.Wait(0.1)
    H.same({ w.ended[4], FM.PurchaseDeaf(key), FM.PurchaseDeaf("1") }, { "nottaken", true, false }, "the second in a row")
    FM.PurchaseHear(key)
    H.eq(FM.PurchaseDeaf(key), false, "asked for again")
    env.Wait(1)
    Listed(w, 0, B)
    H.eq(w.ended[5], "lost", "a second later its absence counts")
    Listed(w, 0, A, B)
    -- dropped during the call
    during = { "DROPPED" }
    w.Auction(11, 500)
    H.same({ w.ended[6], FM.PurchasePending(), (FM.AuctionTried(11)) }, { "dropped", nil, nil }, "dropped: free at once")
    -- an older request makes room for it: its own QUEUED follows, then it is sent and answered
    during = { "DROPPED", "QUEUED" }
    w.Auction(11, 500)
    env.Wait(1)
    H.eq(#w.ended, 6, "queued: it waits")
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    env.Wait(1)
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
    H.eq(w.ended[7], "bought", "queued, sent, bought")
    -- queued, then dropped
    during = { "QUEUED" }
    w.Auction(12, 520)
    env.Wait(1)
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    H.same({ w.ended[8], FM.PurchaseUndecided(key) }, { "dropped", nil }, "dropped later")
    -- sent, and another request asked since is dropped: not this one's
    during = { "SENT" }
    w.Auction(12, 520)
    ah.StartCommoditiesPurchase(1, 1)
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    H.eq(#w.ended, 8, "the other one's")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 12)
    H.eq(w.ended[9], "bought", "its answer")
end)

H.test("purchase: the log has each attempt, what decided it, and the IDs the next answer lists", function()
    local w = Load()
    local FM, env = w.FM, w.env
    Listed(w, 0, A, B)
    w.Auction(11, 500)
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    env.Wait(1)
    Listed(w, 0, A, B)
    w.FM.PurchaseListed(tostring(SWORD))
    local log = FM.R().buyLog
    H.same(log, { env.clock - 1 .. ",i,2488,11,500,1,gone,4,0", env.clock .. ",l,2488,11:500:1/12:520:1", env.clock .. ",i,2488,11,500,1,again,4,1000" },
        "the attempt, the list once, the verdict")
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
