-- ForeverFreeMarket scan/sniper/: the budget and "buy at most N units" (FRV-42, FRV-43), and a pick's purchases
-- from the market table (FRV-44).
-- Rules:
--   * one budget for all items: snipeUniversalPct % of your gold when sniping first started today; an item's old
--     own % and a switched-off universal threshold change nothing
--   * an item with a number N buys N units at most: a hit takes no more than N - bought, also when one offer holds
--     more; at N it is done (no hit, not searched); units count at the confirm, come back when the server says the
--     purchase failed, stay counted when no answer comes
--   * FRV-128: a new number or price keeps the count (190 of 200 bought, 300 set: 190 of 300), so does removing the
--     number; only a reset (the window's Refresh, FRV-153) or adding the item to the list (again) starts it at 0;
--     the count runs without a number too; the day's units are never touched by either; an item without a number
--     buys what the budget allows, as before
--   * FRV-128, the market table (the maintainer's rule after review round 2): Shift+click adds a pick's units to the
--     item's limit and keeps the count (picks needing one material sum up; an item without a limit gets its Bought
--     now plus the units, review round 3), Shift+right-click sets the limit to the units and starts the count at 0;
--     a material listed twice in one plan sums up in both
--   * a pick sends every AH purchase with its units; items sold per auction are skipped and named in one chat line
--   * FRV-94: a refresh starts the budget again from your gold now (or the manual amount) and keeps what the sniper
--     spent and bought today; only the daily reset zeroes that; not while a purchase waits for the server's answer
--   * FRV-40: a row's Buy buys that row's hit through the same checks; a blocked call from it turns the buttons off and
--     sniping goes on; a hit lives until its item's next result, at most 30 s; the banner names a purchase for 3 s;
--     "Try again" after a stop starts sniping again
--   * FRV-45: the sounds follow their setting
--   * FRV-101: a paused item is not searched, has no hit and is not bought (a purchase waiting for its quote is
--     cancelled); its price and number stay, the pause is saved, a new price keeps it, an item added again starts
--     unpaused; "Sniping N items" ("Watching" until FRV-144) leaves it out; a done item stays done
--   * FRV-153: Refresh (a reset with the number the add row shows) starts the count at 0 and keeps the limit: 180
--     of 12 becomes 0 of 12, the item is active again and buys up to 12 more; Update (no reset) keeps 180 of 12, done,
--     and nothing is bought; neither touches the day's units; the banner for done items names Refresh
--   * FRV-171: the window's Clear (FM.SnipeClear) takes every item out of the list, paused ones too, as the row's x
--     does: their buyouts and numbers stay saved, the day's gold and units stay, a purchase waiting for its quote is
--     cancelled; an item added again brings its buyout and number back and starts its count at 0
--   * FRV-306: a watched item's price watch hears of every change of its snipe (FM.WatchChanged): set or changed (the
--     add row, the table, a pick's buys), and each purchase answer, so its state reads "sniped" / "done" at once
--   * FRV-612: a quote is confirmed at its own total when that is at most the cap: what the units cost at the dearest
--     offers at or under your price that the search showed (units those lack at their dearest price), so any mix of them
--     and any cheaper quote goes through at once; above the cap FRV-620 decides. A hit is sized so that its cap fits the
--     budget, and the budget and the number are never passed. Only the purchase's own quote is confirmed: its unit is
--     its total divided by the units asked, rounded down; a purchase another caller starts while the sniper's waits ends
--     the sniper's without a confirm or a cancel, and nothing starts until that one is answered, at most 5 s
--   * FRV-620: above the cap a quote is confirmed when all its units cost one price at or under yours (its total is a
--     whole multiple of the units); one at mixed prices is refused. The number and the budget hold there too
--   * FRV-373: a failure prints once per item, reason and offer (a purchase forgets it). Every failure and the AH's errors
--     while sniping are lines of R.snipe.log, the last 100
--   * FRV-611: every purchase attempt, one that bought too, is a line of R.snipe.times with the time of each of its steps,
--     the AH's throttle events and every caller's requests meanwhile; the AH's errors too, with the request before them;
--     the last 6000 lines. The answers after a purchase, what went on between two attempts and the search pace:
--     sniperpace_test.lua
--   * FRV-613: for 10 s after a purchase the units it took come off an answer that still shows its prices with the units
--     they had before it; a price with another number, or none, is taken as it is. Only the hit: the cheapest price and
--     the units at your price stay as the AH shows them. A new price, a pause and a removal forget what was bought
--   * FRV-614: a quote that got dearer than your price tells how many of the units asked are there
--     (tests/foreverfreemarket/snipequote_test.lua has the sums): the next wheel step buys those without a search, then the
--     ones that only may be there; the rest stays out of the item's hits for 20 s (an answer with more units grows the
--     hit by the new ones, one with fewer takes the missing ones off first), twice as long, at most 10 min, when a quote
--     proves it again soon after; a new price, a pause and a removal forget it. A hit made without a search lives 10 s.
--     The chat says how many are there; nothing there = no purchase until an answer shows more
--   * FRV-616: no offer is left out for longer than that: the ghost listings of FRV-482 (an offer refused twice, left out
--     for 48 hours) are gone, their saved data is dropped at the first read, the rest of the sniper's data stays
--   * FRV-482, FRV-373: nothing pauses an item by itself; the pauses the sniper set itself (1.102 to 1.138, pauseWhy) are
--     lifted at the first read, yours stay; data of a newer build is left alone
--   * FRV-615: after a purchase the units left in the item's last answer are a hit at once (purchases_test.lua). An item
--     with a hit, a purchase or a refused quote in the last 10 s gets every second search, several of them in turn, and
--     the first one after its purchase ends unless a hit of it is ready; the other snipes share the rest, one of them goes
--     at least every 30 s. A hit that appeared less than 0.6 s ago (0.3 s until 1.199, FRV-715) holds the search while
--     the wheel moved within the last second. The banner's round time counts until every item was searched
--   * FRV-374: with Shift held neither the catcher nor the bindings' button starts or confirms a purchase (a row's
--     Buy button still buys); the catcher hides while Shift is held, only while sniping, also by the tick when the
--     event was missed; Shift + wheel without a keybinding of its own gets the plain wheel's action, a keybinding of
--     his own stays, nothing is set or cleared in combat until it ends
-- The AH is the shared test AH (lib/test_ah.lua) with the sniper's driver (lib/ah_sniper.lua): its answers take their time.
-- Whether the live client sends them like this is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local Sn = require("ah_sniper")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/SearchQueue.lua", "scan/sniper/" }
local LEATHER, THICK, SWORD = 2318, 4304, 2488 -- two commodities and an item sold per auction
local HEAVY, HIDE = 4234, 4235 -- two more commodities
local GOLD = 1000000 -- 100g, so the default budget (50%) is 50g
local LATER = 11 -- seconds after a purchase when an answer may show its units again: they are newly listed (FRV-613)

-- extra: files loaded after FILES (the sounds' test: ui/WatchAlert.lua, FRV-560); options: the test AH's
local function Load(extra, options)
    local files = FILES
    if extra then
        files = {}
        for _, f in ipairs(FILES) do files[#files + 1] = f end
        for _, f in ipairs(extra) do files[#files + 1] = f end
    end
    local o = { money = GOLD, items = AH.Goods({ [THICK] = "Thick Leather", [HEAVY] = "Heavy Leather", [HIDE] = "Heavy Hide" }) }
    for k, v in pairs(options or {}) do o[k] = v end
    local w = Sn.World(files, o)
    return w.FM, w.env, w
end

-- The world runs until the clock says t
local function RunTo(w, t) w.Run(t - w.env.clock) end

-- A long time in which nothing happens: in steps of a second or more, not in frames
local function Wait(w, seconds)
    local frame = w.o.frame
    w.o.frame = math.max(1, seconds / 1000)
    w.Run(seconds)
    w.o.frame = frame
end

-- The client has fired this event n more times
local function Until(w, event, n)
    local want = (w.fired[event] or 0) + (n or 1)
    H.eq(w.Until(function() return (w.fired[event] or 0) >= want end, 20), true, event)
end

-- A row's Buy (or Confirm) button, and a wheel step on the catcher: the units they start to buy
local function Row(w, id) return w.Step(tostring(id), w.FM.SnipeBuyRow) end
local function Wheel(w)
    local catcher = w.env.ForeverMarketSnipeWheelCatcher
    return w.Step(nil, function() catcher.scripts.OnMouseWheel(catcher, -1) end)
end

-- One wheel step and the server's price for what it asked, a total for all units (nil: what the AH lists): the units asked
local function Quote(w, total)
    local qty = w.Step()
    w.Quoted(total)
    return qty
end

-- The offer is gone when the server looks for the units just asked: it has no price for them
local function Gone(w)
    w.List(LEATHER, {})
    H.eq(w.Quoted(), false, "no price")
end

-- The purchases the sniper cancelled
local function Cancelled(w) return #w.Calls("CancelCommoditiesPurchase") end

-- The sniper's next search of its own, on its way: its item and when it left. rows: what others list by then, by item
local function OwnSearch(w, rows)
    for _, key in ipairs(w.FM.SnipeList()) do w.List(tonumber(key), rows and rows[tonumber(key)] or {}) end
    local n = #w.Calls("SendSearchQuery")
    w.Searches(true)
    w.Until(function() return #w.Calls("SendSearchQuery") > n end, 5)
    w.Searches(false)
    local call = w.Calls("SendSearchQuery")[n + 1]
    H.eq(call ~= nil, true, "a search of the sniper")
    return call.args[1].itemID, call.at
end

-- Sniping starts again and searches when the test says so. Returns Tick(rows by item, seconds): its next search, `seconds`
-- (1) after the one before at the earliest, answered with the item's rows; the items it searched so far
local function Searches(w)
    local asked, last = {}, nil
    w.FM.SnipeStop()
    w.FM.SnipeStart()
    return function(rows, seconds)
        if last then RunTo(w, last + (seconds or 1)) end
        local id
        id, last = OwnSearch(w, rows)
        asked[#asked + 1] = id
        Until(w, "COMMODITY_SEARCH_RESULTS_UPDATED")
        w.Settle()
        return id
    end, asked
end

-- What the client tells from now on, in order: { { event, at }, ... }
local THROTTLE = { AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = "q", AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = "s",
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = "d", AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = "r",
    AUCTION_HOUSE_THROTTLED_SYSTEM_READY = "y" }
local function Heard(w)
    local heard, frame = {}, w.env.CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, event) heard[#heard + 1] = { event = event, at = w.env.clock } end)
    for event in pairs(THROTTLE) do frame:RegisterEvent(event) end
    for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED",
        "COMMODITY_PURCHASE_FAILED" }) do frame:RegisterEvent(event) end
    -- When an event came last
    function heard.Last(event)
        for i = #heard, 1, -1 do
            if heard[i].event == event then return heard[i].at end
        end
    end
    return heard
end

local function Hit(FM, id)
    local state = FM.SnipeItemState(tostring(id))
    return state.hit and state.hit.qty or 0, state
end

H.test("sniper: an item with a number buys exactly that many, also from one offer that holds more", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100, 144)
    w.Offer(LEATHER, 90, 100)
    H.eq(Hit(FM, LEATHER), 100, "the first hit takes the whole offer")
    H.eq(w.Buy(), 100, "the purchase asks for 100")
    local _, state = Hit(FM, LEATHER)
    H.eq(state.got, 100, "100 bought")
    w.Offer(LEATHER, 90, 500)
    H.eq(Hit(FM, LEATHER), 44, "the next hit takes only what is left")
    H.eq(w.Buy(), 44, "the last purchase stops at exactly 144")
    _, state = Hit(FM, LEATHER)
    H.eq(state.got, 144, "144 bought")
    H.eq(state.done, true, "done")
    H.eq(FM.SnipeSaved(tostring(LEATHER)).paid, 144 * 90, "what they cost")
end)

H.test("sniper: a done item gets no hit, is not bought and the status says why", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100, 10)
    w.Offer(LEATHER, 90, 10)
    w.Buy()
    w.Offer(LEATHER, 50, 1000)
    H.eq(Hit(FM, LEATHER), 0, "no hit")
    local started = #w.Started()
    w.Step()
    H.eq(#w.Started(), started, "nothing bought")
    H.eq((FM.SnipeStatus()):find("Bought 10", 1, true) ~= nil, true, "the banner names the purchase first (FRV-40)")
    w.Run(4)
    H.eq((FM.SnipeStatus()):find("Every item is done", 1, true) ~= nil, true, "then the status names it")
end)

H.test("sniper: a purchase that fails gives its units back, one without an answer keeps them", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100, 50)
    w.Offer(LEATHER, 90, 20)
    w.Step()
    w.Quoted()
    H.eq((select(2, Hit(FM, LEATHER))).got, 20, "counted at the confirm")
    w.Answered(false)
    H.eq((select(2, Hit(FM, LEATHER))).got, 0, "given back on the failure")
    H.eq(FM.SnipeBudgetInfo().total, 0, "and its gold")
    w.Offer(LEATHER, 90, 20)
    w.Step()
    w.nextLost.confirm = true
    w.Quoted()
    w.Run(16) -- the answer never comes: the confirm times out
    H.same({ #w.Confirmed(), #w.bought, FM.SnipeItemState(tostring(LEATHER)).buying }, { 2, 0, false }, "given up, nothing was bought")
    H.eq((select(2, Hit(FM, LEATHER))).got, 20, "kept without an answer")
    H.eq(FM.SnipeBudgetInfo().total, 20 * 90, "like its gold")
end)

-- FRV-595: "Chat lines for purchases and plan changes" (Settings > Sniper > Purchases): off, a purchase says nothing in
-- the chat (the banner still names it); why one failed is said either way
H.test("sniper: a purchase's chat line only with its switch on, a failed purchase always says why (FRV-595)", function()
    for _, switch in ipairs({ true, false }) do
        local what = "the switch " .. (switch and "on" or "off") .. ": "
        local FM, env, w = Load()
        FM.GetSettings().snipeChat = switch
        FM.SnipeSet(tostring(LEATHER), 100, 50)
        w.Offer(LEATHER, 90, 20)
        w.Step()
        w.Quoted()
        env.printed = {}
        w.Answered(true)
        H.eq(#env.printed, switch and 1 or 0, what .. "the purchase")
        if switch then H.eq(env.printed[1]:find("Bought 20x", 1, true) ~= nil, true, env.printed[1]) end
        H.eq((FM.SnipeStatus()):find("Bought 20", 1, true) ~= nil, true, what .. "the banner names it")
        w.Run(LATER)
        w.Offer(LEATHER, 90, 20)
        w.Step()
        w.Quoted()
        env.printed = {}
        w.Answered(false)
        H.eq(#env.printed, 1, what .. "a failed purchase says why")
        H.eq(env.printed[1]:find("failed: ", 1, true) ~= nil, true, env.printed[1])
    end
end)

H.test("sniper: a new number or price keeps the count, a reset starts it again, the day's units stay (FRV-128)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100, 200)
    w.Offer(LEATHER, 90, 190)
    w.Buy()
    FM.SnipeSet(key, 120, nil)
    H.eq(FM.SnipeSaved(key).got, 190, "a new price keeps the count")
    H.eq(FM.SnipeSaved(key).n, 200, "and the number")
    FM.SnipeSet(key, 120, 300)
    local _, state = Hit(FM, LEATHER)
    H.same({ state.got, state.n, state.left }, { 190, 300, 110 }, "190 of 200, 300 set: 190 of 300")
    FM.SnipeSet(key, 120, false)
    H.eq(FM.SnipeSaved(key).n, nil, "false removes the number")
    H.eq((select(2, Hit(FM, LEATHER))).got, 190, "and the count stays: Bought now 190")
    FM.SnipeSet(key, 120, false, true)
    _, state = Hit(FM, LEATHER)
    H.same({ state.got, state.n }, { 0, nil }, "a reset: no limit and the count at 0")
    H.eq(state.paid, 0, "what it paid starts again too")
    H.eq(state.units, 190, "Bought today is not touched")
end)

H.test("sniper: Refresh starts a done item's count again with its limit kept, Update keeps it done (FRV-153)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    -- Turtle Scale at 180/12: done, with 180 bought today
    FM.SnipeSet(key, 100, 200)
    w.Offer(LEATHER, 90, 180)
    H.eq(w.Buy(), 180, "180 bought")
    FM.SnipeSet(key, 100, 12)
    local state = FM.SnipeItemState(key)
    H.same({ state.got, state.n, state.done }, { 180, 12, true }, "180 of 12, done")
    w.Run(4) -- the banner no longer names the purchase
    H.eq((FM.SnipeStatus()):find("Refresh a done item to buy its number again", 1, true) ~= nil, true, "the banner names Refresh")
    -- Update: the same price and number, no reset
    FM.SnipeSet(key, 100, 12)
    w.Offer(LEATHER, 90, 500)
    state = FM.SnipeItemState(key)
    H.same({ state.got, state.n, state.done }, { 180, 12, true }, "Update: still 180 of 12, done")
    H.eq(Hit(FM, LEATHER), 0, "and no offer is taken")
    H.eq(state.units, 180, "Bought today unchanged by Update")
    -- Refresh: the same save with the count started again
    FM.SnipeSet(key, 100, 12, true)
    state = FM.SnipeItemState(key)
    H.same({ state.got, state.n, state.done, state.paid }, { 0, 12, false, 0 }, "Refresh: 0 of 12, no longer done")
    H.eq(state.units, 180, "Bought today unchanged by Refresh")
    H.eq(Hit(FM, LEATHER), 12, "the offers the client holds are evaluated at once: 12 to buy")
    H.eq(w.Buy(), 12, "it buys up to 12 more")
    state = FM.SnipeItemState(key)
    H.same({ state.got, state.n, state.done }, { 12, 12, true }, "12 of 12, done again")
    H.eq(state.units, 192, "the day's units count the 12 on top of the 180")
    -- Refresh with another number, and with none
    FM.SnipeSet(key, 100, 20, true)
    H.same({ FM.SnipeItemState(key).got, FM.SnipeItemState(key).n }, { 0, 20 }, "max units 20: 0 of 20")
    FM.SnipeSaved(key).got = 5
    FM.SnipeSet(key, 100, false, true)
    H.same({ FM.SnipeItemState(key).got, FM.SnipeItemState(key).n }, { 0, nil }, "no number: no limit, Bought now 0")
end)

H.test("sniper: Clear stops sniping every item, their buyouts, numbers and the day's units stay (FRV-171)", function()
    local FM, env, w = Load()
    local leather, thick = tostring(LEATHER), tostring(THICK)
    FM.SnipeSet(leather, 100, 50)
    FM.SnipeSet(thick, 400)
    FM.SnipeSetPaused(thick, true)
    w.Offer(LEATHER, 90, 20)
    w.Buy()
    local spent = FM.SnipeBudgetInfo().day
    H.eq(FM.SnipeClear(), 2, "two items stopped, the paused one too")
    H.same(FM.SnipeList(), {}, "the list is empty")
    H.eq(FM.IsSniped(leather), false, "no longer sniped")
    H.same({ FM.SnipeSaved(leather).p, FM.SnipeSaved(leather).n, FM.SnipeSaved(thick).p }, { 100, 50, 400 },
        "their buyouts and numbers are remembered")
    local budget = FM.SnipeBudgetInfo()
    H.same({ budget.units[leather], budget.day }, { 20, spent }, "Bought today and the day's gold unchanged")
    w.Offer(LEATHER, 90, 20)
    H.eq(Hit(FM, LEATHER), 0, "an offer of a cleared item is no hit")
    H.eq(FM.SnipeClear(), 0, "an empty list: nothing to stop")
    -- added again with its remembered buyout and number: the count starts at 0, the pause is gone
    FM.SnipeSet(leather, FM.SnipeSaved(leather).p, FM.SnipeSaved(leather).n)
    local state = FM.SnipeItemState(leather)
    H.same({ state.got, state.n }, { 0, 50 }, "0 of 50")
    FM.SnipeSet(thick, FM.SnipeSaved(thick).p)
    H.eq(FM.SnipePaused(thick), false, "an item added again starts unpaused")
end)

H.test("sniper: Clear cancels a purchase that waits for its quote (FRV-171)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100, 50)
    w.Offer(LEATHER, 90, 20)
    w.Step() -- started, no quote yet
    H.eq(FM.SnipeItemState(key).buying, true, "a purchase waits for its quote")
    FM.SnipeClear()
    H.eq(Cancelled(w), 1, "cancelled")
    H.eq(FM.SnipeItemState(key).buying, false, "nothing is being bought")
    Until(w, "COMMODITY_PRICE_UPDATED") -- its quote comes all the same
    H.eq(#w.Confirmed(), 0, "and nothing was confirmed")
end)

H.test("sniper: the count runs without a number, and an item added to the list again starts at 0 (FRV-128)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100)
    w.Offer(LEATHER, 90, 20)
    w.Buy()
    local _, state = Hit(FM, LEATHER)
    H.same({ state.got, state.paid, state.n }, { 20, 20 * 90, nil }, "20 bought without a number, and what they cost")
    FM.SnipeSet(key, 100, 50)
    _, state = Hit(FM, LEATHER)
    H.same({ state.got, state.left }, { 20, 30 }, "a number set later counts them")
    FM.SnipeRemove(key) -- the x of its row
    FM.SnipeSet(key, 100) -- added again from the add row, its number from before still shown
    _, state = Hit(FM, LEATHER)
    H.same({ state.got, state.n }, { 0, 50 }, "added again: the count starts at 0, the number stays")
    H.eq(state.units, 20, "Bought today stays")
end)

-- FRV-128, the maintainer's rule after review round 2: Shift+click (mode "add", also the menu's Snipe) adds a pick's
-- units to the item's limit and keeps what was bought, so two picks needing one material sum up; Shift+right-click
-- (mode "restart") sets the limit to the pick's units and starts the count at 0
H.test("sniper: the market table's Shift+click adds a pick's units to the item's limit and keeps the count", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeFromTable(key, 275, 60, "add") -- the first pick needs 60
    H.same({ FM.SnipeSaved(key).got, FM.SnipeSaved(key).n }, { 0, 60 }, "a new item: its units, from 0")
    w.Offer(LEATHER, 250, 20)
    w.Buy()
    env.printed = {}
    FM.SnipeFromTable(key, 275, 40, "add") -- a second pick needs 40 of the same material
    H.same({ FM.SnipeSaved(key).got, FM.SnipeSaved(key).n }, { 20, 100 }, "60 + 40: 20/100")
    H.eq(env.printed[1]:find("20 / 100 bought, 40 added", 1, true) ~= nil, true, "the chat line says what was added")
    FM.SnipeFromTable(key, 275, 40) -- without a mode: the same
    H.eq(FM.SnipeSaved(key).n, 140, "the default mode adds")
end)

H.test("sniper: the market table's Shift+right-click sets the limit to the pick's units and starts the count at 0", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeFromTable(key, 275, 144, "add")
    w.Offer(LEATHER, 250, 100)
    w.Buy()
    env.printed = {}
    FM.SnipeFromTable(key, 275, 44, "restart") -- a new plan after the 100 reached the bags
    local _, state = Hit(FM, LEATHER)
    H.same({ state.got, state.n, state.left }, { 0, 44, 44 }, "0/44: it buys the 44 the plan still needs")
    H.eq(state.units, 100, "Bought today stays")
    H.eq(env.printed[1]:find("count started again", 1, true) ~= nil, true, "the chat line says so")
end)

H.test("sniper: Shift+click caps an item without a limit at its Bought now plus the pick, a material listed twice sums up", function()
    local FM, env, w = Load()
    local key, thick = tostring(LEATHER), tostring(THICK)
    FM.SnipeSet(key, 100) -- sniped in the window without a limit
    w.Offer(LEATHER, 90, 20)
    w.Buy()
    FM.SnipeFromTable(key, 275, 40, "add")
    local _, state = Hit(FM, LEATHER)
    H.same({ state.got, state.n, state.left }, { 20, 60, 40 }, "20 bought + the pick's 40: 20/60, it buys the pick's 40")
    w.Offer(LEATHER, 250, 500)
    H.eq(Hit(FM, LEATHER), 40, "a large offer at the pick's price: only the 40")
    FM.SnipeFromPlan("Belt", { { key = thick, price = 500, units = 10 }, { key = thick, price = 500, units = 5 },
        { key = key, price = 275, units = 3 } }, thick, "restart")
    H.eq(FM.SnipeSaved(thick).n, 15, "restart: 10 and 5 of the same plan sum up")
    FM.SnipeFromPlan("Belt", { { key = thick, price = 500, units = 10 }, { key = thick, price = 500, units = 5 },
        { key = key, price = 275, units = 3 } }, thick, "add")
    H.eq(FM.SnipeSaved(thick).n, 30, "add: the plan's 15 more")
end)

H.test("sniper: a done item removed from the list starts again when the table adds it with the same number", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeFromTable(key, 275, 20)
    w.Offer(LEATHER, 250, 20)
    w.Buy()
    H.eq((select(2, Hit(FM, LEATHER))).done, true, "done")
    FM.SnipeRemove(key) -- the X: its price and number stay saved
    FM.SnipeFromTable(key, 275, 20) -- a later plan asks for 20 again
    H.eq(FM.SnipeSaved(key).got, 0, "the count starts again")
    w.Offer(LEATHER, 250, 50)
    H.eq(Hit(FM, LEATHER), 20, "and it buys 20 again")
end)

H.test("sniper: without a number a hit takes what the one budget allows, whatever an item's old % says", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100)
    FM.SnipeSaved(key).pct = 1                -- saved before 1.25 with its own 1 %
    FM.GetSettings().snipeUniversal = false   -- and the universal threshold off
    w.Offer(LEATHER, 90, 100000)
    H.eq(Hit(FM, LEATHER), math.floor(GOLD * 0.5 / 90), "50% of 100g at 90c a unit")
    local info = FM.SnipeBudgetInfo()
    H.eq(info.cap, GOLD * 0.5, "the cap")
    H.eq(info.floor, GOLD * 0.5, "what it keeps")
end)

H.test("sniper: the budget still stops an item before its number", function()
    local FM, env, w = Load()
    FM.GetSettings().snipeUniversalPct = 1    -- 1g
    FM.SnipeSet(tostring(LEATHER), 1000, 500)
    w.Offer(LEATHER, 1000, 500)
    H.eq(Hit(FM, LEATHER), 10, "10 units of 10s fit into 1g")
end)

H.test("sniper: a pick sends every AH purchase with its units, an item sold per auction is skipped and named", function()
    local FM, env = Load()
    env.printed = {}
    local ok = FM.SnipeFromPlan("Hat", {
        { key = tostring(LEATHER), price = 275, units = 144 },
        { key = tostring(SWORD), price = 5000, units = 1 },
        { key = tostring(THICK), price = 500, units = 20 }
    }, tostring(LEATHER))
    H.eq(ok, true, "sniped")
    H.eq(FM.SnipeSaved(tostring(LEATHER)).n, 144, "the main purchase with its units")
    H.eq(FM.SnipeSaved(tostring(THICK)).n, 20, "the other one too")
    H.eq(FM.SnipeSaved(tostring(THICK)).p, 500, "at its own price")
    H.eq(FM.IsSniped(tostring(SWORD)), false, "the item sold per auction is not")
    H.eq(#env.printed, 1, "one chat line")
    H.eq(env.printed[1]:find("Sniping 2 items for Hat", 1, true) ~= nil, true, "it counts them")
    H.eq(env.printed[1]:find("sold per auction", 1, true) ~= nil, true, "and names the skipped one")
end)

-- FRV-54: COMMODITY_PURCHASED and ITEM_PURCHASED never fired in game, so the probe that logged the purchase events
-- is gone: a purchase logs no event line, and the probe's saved list goes when the realm data loads
H.test("sniper: the FRV-54 probe is gone, its saved list is dropped at load", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100, 5)
    w.Offer(LEATHER, 90, 5)
    w.Step()
    w.Quoted()
    w.Fire("COMMODITY_PURCHASED", LEATHER, 5) -- by hand: the AH never sends it
    w.Answered(true)
    local r = FM.R()
    H.eq(r.ahev, nil, "no probe list")
    H.eq(#r.events, 0, "nothing in events")
    H.eq(FM.SnipeSaved(tostring(LEATHER)).got, 5, "the purchase is booked as before")
    r.ahev = { "9zgp,Tester,COMMODITY_PRICE_UPDATED,1497 59887,340352188" } -- saved by 1.25 to 1.29
    FM.realm = nil -- the next session loads the realm data again
    local again = FM.R()
    H.eq(again, r, "the same realm data")
    H.eq(again.ahev, nil, "the probe's list is gone")
    H.eq(FM.SnipeSaved(tostring(LEATHER)).got, 5, "the rest stays")
end)

-- FRV-82: while sniping, an invisible full-screen frame above every window takes the wheel, so a step over any window
-- buys and nothing scrolls; it shows only while sniping runs
H.test("sniper: a wheel step on the catcher buys, the catcher shows only while sniping runs", function()
    local FM, env, w = Load()
    local catcher = env.ForeverMarketSnipeWheelCatcher
    H.eq(catcher:IsShown(), true, "shown while sniping")
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    Wheel(w)
    H.same(w.Started(), { { LEATHER, 5 } }, "the wheel step started the purchase of the hit")
    FM.SnipeStop()
    H.eq(catcher:IsShown(), false, "hidden once sniping stops (the window or the AH closed)")
    FM.SnipeStart()
    H.eq(catcher:IsShown(), true, "back when sniping starts again")
end)

-- FRV-82: when the game does not take a wheel step on the catcher as a hardware event, the blocked purchase sent
-- nothing; the catcher goes until /reload and the bindings (a click on the hidden button) buy, sniping goes on
H.test("sniper: a purchase the game blocks from the catcher turns it off, the bindings buy again", function()
    local FM, env, w = Load()
    local catcher = env.ForeverMarketSnipeWheelCatcher
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    w.nextBlocked.StartCommoditiesPurchase = "BLOCKED"
    Wheel(w)
    H.eq(catcher:IsShown(), false, "the catcher is off")
    H.eq(FM.SnipeIsActive(), true, "sniping goes on")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).buying, false, "no purchase waits for a quote")
    H.eq(env.printed[#env.printed]:find("Failed to buy with a wheel step over a window", 1, true) ~= nil, true, "the chat says so")
    w.Offer(LEATHER, 90, 5)
    w.Step() -- the binding's click on the hidden button
    H.same(w.Started(), { { LEATHER, 5 } }, "the binding buys")
    FM.SnipeStop()
    FM.SnipeStart()
    H.eq(catcher:IsShown(), false, "it stays off until /reload")
end)

-- FRV-82: in click-confirm mode a wheel step on the catcher confirms the waiting quote; when the game blocks that
-- confirm, the server got nothing: its gold and units are not counted, the quote waits for the next wheel step, and
-- that step (the binding now) confirms it once
H.test("sniper: a click confirm the game blocks from the catcher counts nothing, the binding confirms it once", function()
    local FM, env, w = Load()
    local catcher = env.ForeverMarketSnipeWheelCatcher
    FM.GetSettings().snipeConfirmClick = true
    FM.SnipeSet(tostring(LEATHER), 100, 20)
    w.Offer(LEATHER, 90, 5)
    Wheel(w)
    w.Quoted(450)
    H.eq(FM.SnipeItemState(tostring(LEATHER)).buying, true, "the quote waits for a wheel step")
    w.nextBlocked.ConfirmCommoditiesPurchase = "BLOCKED"
    Wheel(w)
    H.eq(catcher:IsShown(), false, "the catcher is off")
    H.eq(FM.SnipeBudgetInfo().total, 0, "no gold counted")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).got, 0, "no units counted")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).buying, true, "the quote still waits")
    H.eq(FM.SnipeIsActive(), true, "sniping goes on")
    w.Step() -- the binding's click on the hidden button
    H.same(w.Confirmed(), { { LEATHER, 5 } }, "the binding confirms it")
    H.eq(FM.SnipeBudgetInfo().total, 450, "its gold counted once")
    w.Answered(true)
    H.eq(FM.SnipeItemState(tostring(LEATHER)).got, 5, "its units counted once")
end)

-- FRV-94: "Spent today" counts every sniper purchase of the day; a refresh (the window's button, or every opening
-- with "Automatically refresh budget") starts the budget again from your gold now and keeps the day's gold and units
H.test("sniper: a refresh starts the budget from your gold now and keeps what the sniper spent and bought today", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100)
    w.Offer(LEATHER, 90, 10)
    w.Buy()
    H.eq(w.money, GOLD - 900, "the purchase took its gold")
    local info = FM.SnipeBudgetInfo()
    H.eq(info.total, 900, "spent since the budget started")
    H.eq(info.day, 900, "spent by the sniper today")
    w.Run(60)
    H.eq(FM.SnipeRefreshBudget(), true, "refreshed")
    info = FM.SnipeBudgetInfo()
    H.eq(info.base, GOLD - 900, "the base is your gold now")
    H.eq(info.total, 0, "nothing spent of the new budget")
    H.eq(info.remaining, math.floor((GOLD - 900) / 2), "the whole new budget is left")
    H.eq(info.day, 900, "the day's spending stays")
    H.eq(info.since, env.clock, "since the refresh")
    local state = FM.SnipeItemState(key)
    H.eq(state.units, 10, "the day's units of the item stay")
    H.eq(state.spent, 900, "and its gold")
end)

H.test("sniper: only the daily reset zeroes what the sniper spent today", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 10)
    w.Buy()
    Wait(w, 2 * 86400) -- past the daily reset
    H.eq(FM.SnipeBudgetInfo(), nil, "yesterday's budget is gone")
    FM.SnipeRefreshBudget()
    local info = FM.SnipeBudgetInfo()
    H.eq(info.day, 0, "nothing spent today")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).units, 0, "nothing bought today")
end)

H.test("sniper: no refresh while a purchase waits for the server's answer", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 10)
    w.Step()
    w.Quoted() -- confirmed, no answer yet
    env.printed = {}
    H.eq(FM.SnipeRefreshBudget(), false, "refused")
    H.eq(FM.SnipeBudgetInfo().total, 900, "its gold stays in the budget it was confirmed in")
    H.eq(env.printed[1]:find("Failed to refresh the budget", 1, true) ~= nil, true, "the chat says why")
    env.printed = {}
    H.eq(FM.SnipeRefreshBudget(true), false, "the window's automatic refresh is refused too")
    H.eq(#env.printed, 0, "quietly")
end)

H.test("sniper: a budget saved before 1.34 counts its spending as the day's", function()
    local FM = Load()
    local s = FM.SnipeData()
    s.budget.Tester = { base = GOLD, since = 1795100000, reset = 1795100000 + 3600, total = 1234, spent = { ["2318"] = 1234 } }
    local info = FM.SnipeBudgetInfo()
    H.eq(info.day, 1234, "the day's spending")
    H.eq(info.total, 1234, "and the budget's")
    H.eq(FM.SnipeItemState("2318").units, 0, "no units known")
end)

-- FRV-94: "Set budget manually": the budget is the amount typed in, a refresh starts it again from that amount
H.test("sniper: a manual budget is the amount typed in, a refresh starts it again", function()
    local FM, env, w = Load()
    local settings = FM.GetSettings()
    settings.snipeManual = true
    settings.snipeManualAmount = 5000 -- 50s
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 100, 1000)
    H.eq(Hit(FM, LEATHER), 50, "50 units of 1s fit into 50s")
    local info = FM.SnipeBudgetInfo()
    H.eq(info.cap, 5000, "the cap is the amount")
    H.eq(info.manual, true, "set manually")
    H.eq(info.pct, nil, "no %")
    w.Buy()
    H.eq(FM.SnipeBudgetInfo().remaining, 0, "spent")
    FM.SnipeRefreshBudget()
    H.eq(FM.SnipeBudgetInfo().remaining, 5000, "a refresh starts it again from the amount")
    H.eq(FM.SnipeBudgetInfo().day, 5000, "the day's spending stays")
    settings.snipeManual = false
    H.eq(FM.SnipeBudgetInfo().cap, (GOLD - 5000) * 0.5, "unchecked: the % again, of the gold the refresh found")
end)

-- FRV-40: a row's Buy buys that row's hit, the wheel the newest one
H.test("sniper: Buy in a row buys that row's hit, the wheel still buys the newest", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(THICK), 500)
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(THICK, 400, 3)
    w.Run(1)
    w.Offer(LEATHER, 90, 5) -- the newest hit
    Row(w, THICK)
    H.same(w.Started(), { { THICK, 3 } }, "the row's hit")
    w.Quoted(1200)
    w.Answered(true)
    w.Step() -- a wheel step
    H.same(w.Started()[2], { LEATHER, 5 }, "the wheel buys the newest hit")
    w.Quoted(450)
    w.Answered(true)
    Row(w, LEATHER)
    H.eq(#w.Started(), 2, "a row without a hit buys nothing")
end)

H.test("sniper: Buy in a row goes through the same checks: above your price is cancelled", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    Row(w, LEATHER)
    w.Quoted(750) -- the server's price is dearer
    H.eq(#w.Confirmed(), 0, "not confirmed")
    H.eq(FM.SnipeBudgetInfo().total, 0, "no gold counted")
end)

H.test("sniper: in click-confirm mode a row's Confirm confirms only its own waiting quote", function()
    local FM, env, w = Load()
    FM.GetSettings().snipeConfirmClick = true
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 500)
    w.Offer(LEATHER, 90, 5)
    Row(w, LEATHER)
    w.Quoted(450)
    H.eq(FM.SnipeItemState(tostring(LEATHER)).confirm, true, "its quote waits for a confirm")
    Row(w, THICK)
    H.eq(#w.Confirmed(), 0, "another row's button confirms nothing")
    Row(w, LEATHER)
    H.same(w.Confirmed(), { { LEATHER, 5 } }, "its own Confirm does")
end)

H.test("sniper: a purchase the game blocks from a Buy button turns the buttons off, sniping goes on", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    w.nextBlocked.StartCommoditiesPurchase = "BLOCKED"
    Row(w, LEATHER)
    H.eq(FM.SnipeButtonsOff(), true, "the buttons are off")
    H.eq(FM.SnipeIsActive(), true, "sniping goes on")
    H.eq(FM.SnipeHalted(), false, "not stopped")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).buying, false, "no purchase waits")
    H.eq(env.printed[#env.printed]:find("Failed to buy with the Buy button", 1, true) ~= nil, true, "the chat says so")
    w.Offer(LEATHER, 90, 5)
    Row(w, LEATHER)
    H.eq(#w.Started(), 0, "the button buys nothing any more")
    H.eq((FM.SnipeStatus()):find("Scroll to buy", 1, true) ~= nil, true, "the banner names only the wheel")
    w.Step()
    H.same(w.Started(), { { LEATHER, 5 } }, "the wheel buys")
end)

-- FRV-40: a hit lives until its item's next search result, at most 30 s (8 s before)
H.test("sniper: a hit stays buyable up to 30 s, the next result of its item replaces it", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    w.Run(20)
    H.eq(Hit(FM, LEATHER), 5, "still there after 20 s")
    w.Run(11)
    H.eq(Hit(FM, LEATHER), 0, "gone after 30 s")
    w.Offer(LEATHER, 90, 5)
    w.Offers(LEATHER, {}) -- the offer is gone
    H.eq(Hit(FM, LEATHER), 0, "the next result clears it")
end)

H.test("sniper: the banner shows a hit with its price per unit, then the purchase for 3 s", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 300)
    w.Offer(LEATHER, 210, 12)
    local text, kind = FM.SnipeStatus()
    H.eq(kind, "hit", "a hit")
    H.eq(text:find("Scroll or click Buy: 12 ", 1, true) ~= nil, true, "the units")
    H.eq(text:find("each)", 1, true) ~= nil, true, "the price per unit")
    w.Step()
    w.Quoted()
    H.eq(select(2, FM.SnipeStatus()), "buying", "buying")
    w.Answered(true)
    text, kind = FM.SnipeStatus()
    H.eq(kind, "bought", "bought")
    H.eq(text:find("Bought 12 ", 1, true) ~= nil, true, "names the purchase")
    w.Run(4)
    H.eq(select(2, FM.SnipeStatus()), "sniping", "then back to sniping (\"watching\" until FRV-144)")
end)

H.test("sniper: after a stop, Try again starts sniping again without closing the window", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    w.nextBlocked.StartCommoditiesPurchase = "FORBIDDEN"
    w.Step()
    H.eq(FM.SnipeHalted(), true, "stopped")
    H.eq(FM.SnipeIsActive(), false, "not sniping")
    H.eq(select(2, FM.SnipeStatus()), "stopped", "the banner is red")
    H.eq(env.printed[#env.printed]:find("close and open", 1, true), nil, "the chat no longer says to close the window")
    FM.SnipeStart() -- Try again
    H.eq(FM.SnipeHalted(), false, "no longer stopped")
    H.eq(FM.SnipeIsActive(), true, "sniping again")
end)

-- FRV-560 (one switch for both until 1.154, FRV-45): the offer and the purchase sound, each with its switch (off by
-- default), its sound (a key the client no longer has plays its default), its channel and its time between two sounds
-- of the same item, the offer's and the purchase's counted apart
H.test("sniper: the offer and purchase sounds, off by default, each its own switch, sound, channel and time per item", function()
    -- an AH that answers in a moment, so that an offer and its purchase come twice within a second
    local quick = { 0.05, 0.05, 0.05 }
    local FM, env, w = Load({ "ui/WatchAlert.lua" }, { throttleWait = { 0.05, 0.05 },
        delay = { search = quick, quote = quick, confirm = quick } })
    local played = {}
    env.SOUNDKIT = { MAP_PING = 1, LOOT_WINDOW_COIN_SOUND = 2, RAID_WARNING = 3, ALARM_CLOCK_WARNING_2 = 4 }
    env.PlaySound = function(kit, channel) played[#played + 1] = kit .. "@" .. tostring(channel) end
    local s = FM.GetSettings()
    FM.SnipeSet(tostring(LEATHER), 100)
    local listed = 4
    local function Round()
        listed = listed + 1 -- another offer each time: the one just bought would count as bought (FRV-613)
        w.Offer(LEATHER, 90, listed)
        w.Buy()
    end
    Round()
    H.same(played, {}, "off by default: none")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).units, 5, "the purchase is booked all the same")
    -- both on: a ping for the offer, coins for the purchase, on Sound Effects
    s.snipeOfferSound, s.snipePurchaseSound = true, true
    w.Run(10)
    Round()
    H.same(played, { "1@SFX", "2@SFX" }, "on: the defaults on Sound Effects")
    -- the same item again within its second: neither; the offer's time is its own, the purchase's its own
    played = {}
    Round()
    H.same(played, {}, "within 1 s of the last sound of each kind: none")
    w.Run(1)
    Round()
    H.same(played, { "1@SFX", "2@SFX" }, "1 s later: both again")
    -- 0: no limit; a sound and a channel of your own; a key the client no longer has plays the default
    played = {}
    s.snipeOfferGap, s.snipeOfferSoundKit, s.snipeOfferChannel = 0, "RAID_WARNING", "Master"
    s.snipePurchaseSoundKit, s.snipePurchaseGap = "GONE_SINCE_THE_PATCH", 60
    Round()
    H.same(played, { "3@Master" }, "the offer: no limit, its own sound and channel; the purchase: within its 60 s")
    w.Run(60)
    played = {}
    Round()
    H.same(played, { "3@Master", "2@SFX" }, "a purchase sound the client no longer has: its default")
    -- a channel the client refuses with an error: the default channel (FM.PlaySoundKey)
    played = {}
    env.PlaySound = function(kit, channel)
        if channel then error("bad channel") end
        played[#played + 1] = kit .. "@default"
    end
    s.snipePurchaseSound = false
    Round()
    H.same(played, { "3@default" }, "refused channel: the client's default; the purchase sound off: none")
end)

-- FRV-599: "Flash the taskbar icon on an offer"
H.test("sniper: the taskbar flash on a new offer, off by default, without the sound, an error of the client harmless", function()
    local FM, env, w = Load()
    local flashes = 0
    env.FlashClientIcon = function() flashes = flashes + 1 end
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    H.eq(flashes, 0, "off by default")
    w.Offer(LEATHER, 190, 5) -- too dear: the offer is gone
    FM.GetSettings().snipeOfferFlash = true
    w.Offer(LEATHER, 90, 6)
    H.eq(flashes, 1, "a new offer")
    w.Offer(LEATHER, 90, 6)
    H.eq(flashes, 1, "the same offer again: no")
    w.Offer(LEATHER, 190, 5)
    env.FlashClientIcon = function() error("no") end
    w.Offer(LEATHER, 90, 7)
    H.eq(FM.SnipeItemState(tostring(LEATHER)) ~= nil, true, "goes on")
end)

H.test("sounds: the shared helpers play a key or its default on a channel, a preview stops the one before", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "ui/WatchAlert.lua" })
    FM.InitializeSavedData()
    local played, stopped = {}, {}
    env.SOUNDKIT = { MAP_PING = 1, LOOT_WINDOW_COIN_SOUND = 2, ALARM_CLOCK_WARNING_2 = 4 }
    env.PlaySound = function(kit, channel)
        played[#played + 1] = { kit, channel }
        return true, #played
    end
    env.StopSound = function(handle) stopped[#stopped + 1] = handle end
    H.eq(FM.SoundKit("GONE", "MAP_PING"), "MAP_PING", "a missing key: the default given")
    H.eq(FM.SoundKit("GONE"), "ALARM_CLOCK_WARNING_2", "no default given: the Watchlist's")
    H.eq(FM.PlaySoundKey("LOOT_WINDOW_COIN_SOUND", "MAP_PING", "Dialog"), 1, "its handle")
    H.same(played[1], { 2, "Dialog" }, "on the channel")
    FM.PlaySoundKey("LOOT_WINDOW_COIN_SOUND")
    H.same(played[2], { 2 }, "no channel: the client's default")
    FM.PreviewSound("MAP_PING", nil, "SFX")
    FM.PreviewSound("MAP_PING", nil, "Music")
    H.same({ played[4][2], stopped }, { "Music", { 3 } }, "a preview on its channel stops the one still playing")
end)

-- FRV-101: a paused item stays in the list with its price and limits, but is not searched, has no hit and is not
-- bought; resumed, it snipes again; the pause is saved, the "Sniping N items" count leaves it out
H.test("sniper: a paused item is not searched, gets no hit and is not bought; resumed it snipes again (FRV-101)", function()
    local FM, env, w = Load()
    local Tick, searched = Searches(w)
    FM.SnipeSet(tostring(LEATHER), 100, 50)
    FM.SnipeSet(tostring(THICK), 300)
    w.Offer(LEATHER, 90, 20)
    H.eq(Hit(FM, LEATHER), 20, "a hit before the pause")
    H.eq(FM.SnipeSetPaused(tostring(LEATHER), true), true, "paused")
    H.eq(Hit(FM, LEATHER), 0, "the pause takes its hit")
    w.Step()
    H.eq(#w.Started(), 0, "the wheel buys nothing")
    w.Offer(LEATHER, 80, 30)
    H.eq(Hit(FM, LEATHER), 0, "a new result of it makes no hit")
    for _ = 1, 4 do Tick() end
    for _, id in ipairs(searched) do H.eq(id, THICK, "only the item not paused is searched") end
    H.eq(#searched, 4, "and it is searched every time")
    local text = FM.SnipeStatus()
    H.eq(text:find("Sniping 1 item", 1, true) ~= nil, true, "the count leaves the paused item out: " .. text)
    local state = FM.SnipeItemState(tostring(LEATHER))
    H.eq(state.paused, true, "the window sees it paused")
    H.eq(FM.SnipeSaved(tostring(LEATHER)).p, 100, "its price stays")
    H.eq(state.n, 50, "and its number")
    H.eq(FM.R().snipe.saved[tostring(LEATHER)].paused, true, "the pause is saved (a /reload keeps it)")
    FM.SnipeSetPaused(tostring(LEATHER), false)
    H.eq(FM.SnipeItemState(tostring(LEATHER)).paused, false, "resumed")
    w.Offer(LEATHER, 90, 20)
    H.eq(Hit(FM, LEATHER), 20, "a hit again at its price and limits")
    H.eq(w.Buy(), 20, "and it buys")
    H.eq(FM.R().snipe.saved[tostring(LEATHER)].paused, nil, "nothing saved for a resumed item")
end)

H.test("sniper: pausing stops a purchase of the item that waits for its quote (FRV-101)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    w.Step()
    H.eq(#w.Started(), 1, "a purchase started")
    FM.SnipeSetPaused(tostring(LEATHER), true)
    H.eq(Cancelled(w), 1, "the pause cancels it")
    Until(w, "COMMODITY_PRICE_UPDATED")
    H.eq(#w.Confirmed(), 0, "its quote is not confirmed")
end)

H.test("sniper: a paused item keeps its pause when its price changes, one added again starts unpaused (FRV-101)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSetPaused(tostring(LEATHER), true)
    FM.SnipeSet(tostring(LEATHER), 120)
    H.eq(FM.SnipePaused(tostring(LEATHER)), true, "a new price keeps the pause")
    FM.SnipeRemove(tostring(LEATHER))
    H.eq(FM.SnipeSetPaused(tostring(LEATHER), true), false, "an item not in the list is not paused")
    FM.SnipeSet(tostring(LEATHER), 120)
    H.eq(FM.SnipePaused(tostring(LEATHER)), false, "added again it snipes")
    FM.SnipeSetPaused(tostring(LEATHER), true)
    w.Run(4)
    H.eq((FM.SnipeStatus()):find("Every item is paused", 1, true) ~= nil, true, "the banner says why nothing runs")
end)

H.test("sniper: a done item that is paused still reads done (FRV-101)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100, 5)
    w.Offer(LEATHER, 90, 5)
    w.Buy()
    FM.SnipeSetPaused(tostring(LEATHER), true)
    local state = FM.SnipeItemState(tostring(LEATHER))
    H.eq(state.done, true, "done")
    H.eq(state.paused, true, "and paused")
    FM.SnipeSetPaused(tostring(LEATHER), false)
    w.Offer(LEATHER, 50, 100)
    H.eq(Hit(FM, LEATHER), 0, "resumed, a done item still gets no hit")
end)

-- FRV-130: while the deep scan's request waits for a free AH or for the server, the searches hold back
H.test("sniper: no search while the deep scan wants the AH, then searching goes on (FRV-130)", function()
    local FM, env, w = Load()
    local Tick, searched = Searches(w)
    FM.SnipeSet(tostring(THICK), 300)
    local wants = true
    FM.DeepScanWantsAH = function() return wants end -- scan/DeepScan.lua
    w.Searches(true)
    w.Run(6)
    w.Searches(false)
    H.eq(#w.Calls("SendSearchQuery"), 0, "no search while it wants the AH")
    H.eq((FM.SnipeStatus()):find("Paused while the deep scan runs", 1, true) ~= nil, true, "the banner says why")
    wants = false
    for _ = 1, 2 do Tick() end
    H.eq(#searched, 2, "searching goes on")
end)

H.test("sniper: a watched item's watch hears of its snipe set, changed, bought to its number and a failed purchase (FRV-306)", function()
    local FM, env, w = Load()
    local heard = 0
    FM.Watched = function(key) return key == tostring(LEATHER) end
    FM.WatchChanged = function() heard = heard + 1 end
    FM.SnipeSet(tostring(LEATHER), 100, 20)
    H.eq(heard, 1, "added in the add row")
    FM.SnipeSet(tostring(LEATHER), 110, 20)
    H.eq(heard, 2, "a new price")
    FM.SnipeSet(tostring(THICK), 100, 20)
    H.eq(heard, 2, "an item without a watch: nothing")
    w.Offer(LEATHER, 90, 20)
    w.Step()
    w.Quoted()
    local before = heard
    w.Answered(true)
    H.eq(heard, before + 1, "the purchase that reached its number")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).done, true, "done")
    FM.SnipeSet(tostring(LEATHER), 110, 40)
    w.Run(LATER)
    w.Offer(LEATHER, 90, 20)
    w.Step()
    w.Quoted()
    before = heard
    w.Answered(false)
    H.eq(heard, before + 1, "a failed purchase gives its units back")
end)

-- Lines of the chat that hold a text
local function Prints(env, text)
    local n = 0
    for _, line in ipairs(env.printed) do
        if line:find(text, 1, true) then n = n + 1 end
    end
    return n
end

H.test("sniper: the same cancel prints one line, another offer or reason prints again (FRV-373)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    for _ = 1, 2 do
        w.Run(60) -- what the last quote told is over (FRV-614)
        w.Offer(LEATHER, 90, 10)
        w.Step()
        w.Quoted(953) -- dearer, at mixed prices
    end
    H.same({ w.Started()[1], w.Started()[2], #w.Started() }, { { LEATHER, 10 }, { LEATHER, 10 }, 2 }, "two wheel steps, the same purchase")
    H.eq(Prints(env, "Snipe of"), 1, "one line")
    w.Run(60)
    w.Offer(LEATHER, 90, 12) -- another offer
    w.Step()
    w.Quoted(1143)
    H.eq(Prints(env, "Snipe of"), 2, "another offer: its line")
    w.Run(60)
    w.Offer(LEATHER, 90, 12)
    w.Step()
    Gone(w)
    H.eq(Prints(env, "Snipe of"), 3, "another reason: its line")
    H.eq(Prints(env, "the offer is gone"), 1, "naming it")
    -- a purchase that succeeds forgets the last line: the same refusal later is said again
    w.Offer(LEATHER, 90, 12)
    w.Buy()
    w.Run(LATER)
    w.Offer(LEATHER, 90, 12)
    w.Step()
    Gone(w)
    H.eq(Prints(env, "the offer is gone"), 2, "said again after a purchase")
end)

-- FRV-614: what a refused quote tells. Others' rows of the maintainer's log (2026-12-09, Murloc Eye)
local ABOVE = { { 162, 106 }, { 164, 11 }, { 170, 68 }, { 172, 1040 } }
local function With(rows)
    local all = {}
    for _, row in ipairs(rows) do all[#all + 1] = row end
    for _, row in ipairs(ABOVE) do all[#all + 1] = row end
    return all
end

H.test("sniper: a quote that got dearer says how many units are there, the next wheel step buys them without a search (FRV-614)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 161)
    w.Offers(LEATHER, With({ { 161, 83 } }))
    H.eq(Quote(w, 13433), 83, "83 asked")
    H.same({ #w.Confirmed(), Cancelled(w) }, { 0, 1 }, "13433: 70 of them at 1s 62c, cancelled")
    H.eq(Prints(env, "only 13 of the 83 units are still there at your price, the next wheel step buys them"), 1, "said")
    H.eq(Hit(FM, LEATHER), 13, "a hit of 13 ready")
    H.eq(Quote(w, 13 * 161), 13, "the next wheel step asks for 13, no answer came in between")
    H.same(w.Confirmed(), { { LEATHER, 13 } }, "confirmed")
    w.Answered(true)
    H.eq(Hit(FM, LEATHER), 0, "nothing of the other 70")
    -- the AH still shows the old 83, then 44 new ones more
    w.Run(1)
    w.Offers(LEATHER, With({ { 161, 83 } }))
    H.eq(Hit(FM, LEATHER), 0, "an answer that still shows the 83: nothing new in it")
    w.Offers(LEATHER, With({ { 161, 70 } }))
    H.eq(Hit(FM, LEATHER), 0, "the 13 gone from it: the other 70 are still not there")
    w.Offers(LEATHER, With({ { 161, 114 } }))
    H.eq(Hit(FM, LEATHER), 44, "44 more: those")
end)

H.test("sniper: the units surely there first, then the ones that may be, no search in between (FRV-614)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 1280, 160)
    w.Offers(LEATHER, { { 1240, 15 }, { 1243, 78 }, { 1260, 100 }, { 1290, 60 } })
    H.eq(w.Step(), 160, "160 asked")
    w.List(LEATHER, { { 1240, 15 }, { 1260, 100 }, { 1290, 60 } }) -- the 78 at 12s 43c are gone
    H.eq(w.Quoted(), false, "202650 for them: not confirmed")
    H.eq(Prints(env, "only 100 of the 160 units are surely still there at your price, the next wheel step buys them"), 1, "said")
    H.eq(Quote(w), 100, "100 sure")
    H.same(w.Confirmed(), { { LEATHER, 100 } }, "confirmed")
    w.Answered(true)
    H.eq(Hit(FM, LEATHER), 15, "the 15 possible ones ready")
    H.eq(Quote(w), 15, "asked")
    H.same(w.Confirmed()[2], { LEATHER, 15 }, "confirmed")
    w.Answered(true)
    H.eq(Hit(FM, LEATHER), 0, "nothing left")
    H.same({ FM.SnipeItemState(tostring(LEATHER)).got, FM.SnipeItemState(tostring(LEATHER)).paid }, { 115, 144600 }, "115 bought")
end)

-- An answer that comes between a purchase's start and its quote (a search that was already on its way): the quote is read
-- against that newer list, of which it took the cheapest units
H.test("sniper: a refused quote that fits a newer answer hides no unit of it (FRV-614)", function()
    local newer = { { 90, 3 }, { 97, 40 }, { 99, 30 }, { 120, 50 } }
    local function Asked(max)
        local FM, env, w = Load()
        FM.SnipeSet(tostring(LEATHER), 100, max)
        w.Offers(LEATHER, { { 90, 10 } })
        w.List(LEATHER, newer)
        env.C_AuctionHouse.SendSearchQuery(env.C_AuctionHouse.MakeItemKey(LEATHER)) -- another window's, on its way
        w.Step()
        H.same(w.Started(), { { LEATHER, 10 } }, "10 asked at 90")
        Until(w, "COMMODITY_SEARCH_RESULTS_UPDATED") -- the newer answer comes before the quote
        return FM, env, w
    end
    local FM, env, w = Asked(10)
    H.eq(w.Quoted(), false, "3 at 90 and 7 at 97")
    H.same({ #w.Confirmed(), Cancelled(w) }, { 0, 1 }, "above the cap at mixed prices: cancelled")
    H.eq(Prints(env, "the offers changed meanwhile, the next wheel step asks again"), 1, "said")
    H.eq(FM.SnipeNoteLives(tostring(LEATHER)), false, "no unit is proven gone: no note")
    H.eq(w.Buy(), 10, "the next wheel step asks for all 10 again")
    H.same(w.Confirmed(), { { LEATHER, 10 } }, "bought")
    H.eq(w.bought[1].paid, 3 * 90 + 7 * 97, "at the same price")
    -- without a max: every unit of the newer answer
    FM, env, w = Asked()
    H.eq(w.Quoted(), false, "the same quote")
    H.eq(Hit(FM, LEATHER), 73, "all 73 at your price")
    -- units from above your price still prove the rest gone
    FM, env, w = Asked()
    w.List(LEATHER, { { 90, 3 }, { 120, 50 } })
    H.eq(w.Quoted(), false, "3 at 90 and 7 at 120")
    H.eq(Prints(env, "only 3 of the 10 units are surely still there at your price, the next wheel step buys them"), 1, "said (4 fit too)")
    H.eq(Hit(FM, LEATHER), 3, "3 of the 73")
end)

H.test("sniper: nothing left at your price: no purchase until an answer shows more units, or 20 s later (FRV-614)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 161)
    w.Offers(LEATHER, With({ { 160, 13 }, { 161, 20 } }))
    Quote(w, 33 * 162)
    local quoted = env.clock
    H.eq(Prints(env, "the units at your price are gone"), 1, "said")
    local _, state = Hit(FM, LEATHER)
    H.eq(state.hit, nil, "no hit")
    for _ = 1, 3 do
        w.Run(2)
        w.Offers(LEATHER, With({ { 160, 13 }, { 161, 20 } }))
        w.Step()
    end
    H.eq(#w.Started(), 1, "the same 33 shown three times more: nothing is asked")
    _, state = Hit(FM, LEATHER)
    H.same({ state.seen.min, state.seen.units, state.seen.short }, { 160, 33, false }, "the row shows the AH's list, no word of the budget")
    w.Offers(LEATHER, With({ { 160, 13 }, { 161, 10 } }))
    H.eq(Hit(FM, LEATHER), 0, "10 fewer shown: those were not there")
    w.Offers(LEATHER, With({ { 160, 13 }, { 161, 30 } }))
    H.eq(Hit(FM, LEATHER), 20, "20 more listed: those")
    w.Offers(LEATHER, With({ { 161, 30 } }))
    H.eq(Hit(FM, LEATHER), 20, "13 fewer: the ones not there went first")
    H.eq(env.clock < quoted + 20, true, "all that within 20 s of the quote")
    RunTo(w, quoted + 20)
    w.Offers(LEATHER, With({ { 161, 30 } }))
    H.eq(Hit(FM, LEATHER), 30, "20 s later every unit shown is tried again")
end)

H.test("sniper: a quote no offers explain: half the units are tried, over several prices (FRV-614, FRV-616)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offers(LEATHER, { { 90, 4 }, { 95, 16 } })
    H.eq(Quote(w, 20 * 999), 20, "20 asked")
    H.eq(Prints(env, "at most 10 of the 20 units may still be there at your price, the next wheel step tries them"), 1, "said")
    local _, state = Hit(FM, LEATHER)
    H.same({ state.hit.qty, state.hit.rows }, { 10, { { 90, 4, 4 }, { 95, 6, 16 } } }, "10, from both prices")
    H.eq(Quote(w, 4 * 90 + 6 * 95), 10, "asked")
    H.same(w.Confirmed(), { { LEATHER, 10 } }, "and bought")
end)

H.test("sniper: what a quote told is kept 20 s, then twice as long each time it is proven again, at most 10 min (FRV-614)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 161)
    local quoted
    -- The AH shows the 33 units: whether they are a hit
    local function Asks()
        w.Offers(LEATHER, With({ { 161, 33 } }))
        return (Hit(FM, LEATHER)) > 0
    end
    -- They are not there
    local function Refused()
        H.eq(Quote(w, 33 * 162), 33, "33 asked")
        quoted = env.clock
    end
    for _, keep in ipairs({ 20, 40, 80, 160, 320, 600, 600 }) do
        H.eq(Asks(), true, keep .. ": asked")
        Refused()
        Wait(w, keep - 1)
        H.eq(Asks(), false, keep .. " s: not a second earlier")
        RunTo(w, quoted + keep)
    end
    -- asked again long after it ran out: 20 s again
    Wait(w, 601)
    H.eq(Asks(), true, "asked")
    Refused()
    RunTo(w, quoted + 20)
    H.eq(Asks(), true, "20 s again")
    -- and after a purchase went through
    H.eq(w.Buy(), 33, "bought")
    w.Run(LATER)
    H.eq(Asks(), true, "listed again")
    Refused()
    RunTo(w, quoted + 20)
    H.eq(Asks(), true, "20 s after a purchase too")
end)

H.test("sniper: a new price, a pause, a removal and a new start forget what a quote told (FRV-614)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    local function Case(change)
        Wait(w, 1000)
        FM.SnipeSet(key, 161)
        w.Offers(LEATHER, With({ { 161, 83 } }))
        Quote(w, 13433)
        change()
        w.Offers(LEATHER, With({ { 161, 83 } }))
        return (Hit(FM, LEATHER))
    end
    H.eq(Case(function() end), 13, "kept over an answer")
    H.eq(Case(function() FM.SnipeSet(key, 161) end), 13, "the same price set again keeps it")
    H.eq(Case(function() FM.SnipeSet(key, 161, 20) end), 13, "a number too")
    FM.SnipeSet(key, 161, false)
    H.eq(Case(function() FM.SnipeSet(key, 163) end), 189, "a new price: as the AH shows them")
    H.eq(Case(function() FM.SnipeSetPaused(key, true) FM.SnipeSetPaused(key, false) end), 83, "paused and resumed")
    H.eq(Case(function() FM.SnipeRemove(key) FM.SnipeSet(key, 161) end), 83, "removed and added again")
    H.eq(Case(function() FM.SnipeStop() FM.SnipeStart() end), 83, "sniping stopped and started")
end)

H.test("sniper: a hit made from a refused quote lives 10 s, and takes the number and the budget into account (FRV-614)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 161)
    w.Offers(LEATHER, With({ { 161, 83 } }))
    Quote(w, 13433)
    w.Run(10)
    FM.SnipeSaved(key).n = 5
    w.Step()
    H.same(w.Started()[2], { LEATHER, 5 }, "10 s later, 5 still to buy: 5 of the 13")
    H.eq(w.Quoted(), true, "confirmed")
    w.Answered(true)
    H.eq(Hit(FM, LEATHER), 0, "done: no hit")
    FM.SnipeSet(key, 161, false)
    w.Run(60)
    w.Offers(LEATHER, With({ { 161, 83 } }))
    Quote(w, 13433)
    w.Run(10.1)
    w.Step()
    H.eq(#w.Started(), 3, "10.1 s without an answer: not bought any more")
end)

H.test("sniper: a purchase that fails without a quote tells nothing of the units: the next answer decides (FRV-616)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    for i = 1, 3 do
        w.Offers(LEATHER, { { 90, 10 }, { 95, 5 } })
        w.Step()
        Gone(w)
        H.same({ #w.Started(), w.Started()[i][2], (Hit(FM, LEATHER)) }, { i, 15, 0 },
            "refused " .. i .. " times: all 15 asked, no hit until an answer")
    end
    H.eq(Prints(env, "the offer is gone"), 1, "said once")
end)

-- Murloc Eye, 2026-12-09: 96 asked and refused twice, then three purchases got 98 within the minute. The ghost
-- listings of FRV-482 kept its row out for hours after two refusals
H.test("sniper: a row refused twice is asked again, and bought when the units are there (FRV-616)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 161)
    w.Offers(LEATHER, With({ { 155, 2 }, { 161, 94 } }))
    H.eq(Quote(w, 15521), 96, "96 asked: 19 there")
    H.eq(Hit(FM, LEATHER), 19, "19 ready")
    w.Run(1)
    w.Offers(LEATHER, With({ { 155, 2 }, { 161, 107 } })) -- 13 more listed
    H.eq(Quote(w, 2 * 155 + 30 * 161), 32, "the 19 and the 13 new ones")
    w.Answered(true)
    H.eq(#w.Confirmed(), 1, "bought")
    w.Run(20)
    w.Offers(LEATHER, With({ { 161, 44 } }))
    H.eq(Quote(w, 7084), 44, "44")
    w.Answered(true)
    w.Run(1)
    w.Offers(LEATHER, With({ { 161, 41 } }))
    H.eq(Quote(w, 6601), 41, "41")
    w.Answered(true)
    H.eq(FM.SnipeItemState(tostring(LEATHER)).got, 32 + 44 + 41, "every unit there bought")
    H.eq(Prints(env, "ghost"), 0, "no word of a ghost listing")
end)

H.test("sniper: an item with an offer gets every second search, the others share the rest (FRV-615)", function()
    local FM, env, w = Load()
    local A, B, C, D = LEATHER, THICK, HEAVY, HIDE
    for _, id in ipairs({ A, B, C, D }) do FM.SnipeSet(tostring(id), 100) end
    local Tick, asked = Searches(w)
    for _ = 1, 4 do Tick() end
    H.same(asked, { A, B, C, D }, "no offer: one after the other")
    local rows = { [B] = { { 90, 10 } } }
    for _ = 1, 8 do Tick(rows) end
    H.same({ unpack(asked, 5) }, { A, B, C, B, D, B, A, B }, "an offer of the second: every second search is its own")
    -- two of them: in turn
    rows[C] = { { 90, 10 } }
    while asked[#asked] ~= C do Tick(rows) end
    local from = #asked + 1
    for _ = 1, 8 do Tick(rows) end
    local count = {}
    for i = from, #asked do count[asked[i]] = (count[asked[i]] or 0) + 1 end
    H.same(count, { [A] = 2, [B] = 2, [C] = 2, [D] = 2 }, "two of them share their half")
    -- the offers gone: 10 s later one after the other again
    for _ = 1, 12 do Tick() end
    from = #asked + 1
    for _ = 1, 4 do Tick() end
    local seen = {}
    for i = from, #asked do seen[asked[i]] = true end
    H.same(seen, { [A] = true, [B] = true, [C] = true, [D] = true }, "each once again")
end)

H.test("sniper: after a purchase the next search is the item's own, unless a hit of it is ready (FRV-615)", function()
    local FM, env, w = Load()
    local A, B, C = LEATHER, THICK, HEAVY
    for _, id in ipairs({ A, B, C }) do FM.SnipeSet(tostring(id), 100) end
    local Tick, asked = Searches(w)
    local rows = { [A] = { { 90, 10 } } }
    Tick(rows)
    H.eq(w.Buy(), 10, "all 10 bought")
    Tick({})
    H.eq(asked[#asked], A, "nothing left of it in the last answer: searched at once")
    Tick({})
    H.eq(asked[#asked], B, "then another one")
    -- a refused quote with nothing left: the same
    while asked[#asked] ~= A do Tick(rows) end
    w.Run(LATER)
    Tick({})
    while asked[#asked] ~= A do Tick(rows) end
    w.Offers(A, { { 95, 7 }, { 120, 50 } })
    H.eq(w.Step(), 7, "7 asked")
    w.List(A, { { 120, 50 } })
    H.eq(w.Quoted(), false, "7 at 120")
    Tick({})
    H.eq(asked[#asked], A, "refused, nothing there: searched at once")
    -- a hit of it is ready after its purchase: the round goes on, the wheel step needs no search
    w.Run(60)
    while asked[#asked] ~= A do Tick({}) end
    FM.SnipeSaved(tostring(A)).n = FM.SnipeItemState(tostring(A)).got + 12
    w.Offers(A, { { 95, 20 } })
    H.eq(Quote(w), 12, "12 bought")
    FM.SnipeSaved(tostring(A)).n = nil
    w.Answered(true)
    H.eq(Hit(FM, A), 8, "8 left, ready")
    local before = #asked
    Tick({ [A] = { { 95, 8 } } })
    H.same({ #asked, asked[#asked] ~= A }, { before + 1, true }, "another item's search")
end)

H.test("sniper: purchases without a break let the others have a search every 30 s (FRV-615)", function()
    local FM, env, w = Load()
    local A, B = LEATHER, THICK
    for _, id in ipairs({ A, B }) do FM.SnipeSet(tostring(id), 100) end
    local Tick, asked = Searches(w)
    local n, last, longest, turns, round = 5, env.clock, 0, 0, 0
    for _ = 1, 70 do
        n = n + 1
        local from = env.clock
        Tick({ [A] = { { 90, n } } }) -- every answer shows other units
        if asked[#asked] == B then
            longest = math.max(longest, env.clock - last)
            last, turns = env.clock, turns + 1
        end
        if Hit(FM, A) > 0 then H.eq(w.Buy() > 0, true, "bought") end
        round = math.max(round, env.clock - from)
    end
    H.eq(turns >= 3, true, "the other one had its turns: " .. turns)
    -- (three rounds more: the one with which the 30 s start, the one that runs when they are over, and its own search)
    H.eq(longest <= 30 + 3 * round, true, "it waits 30 s at most: " .. longest .. ", a purchase takes " .. round)
    H.eq(env.clock - last <= 30 + 3 * round, true, "to the end")
end)

H.test("sniper: a hit that just appeared while you scroll holds the search, so its purchase goes first (FRV-615)", function()
    local FM, env, w = Load()
    local A, B = LEATHER, THICK
    for _, id in ipairs({ A, B }) do FM.SnipeSet(tostring(id), 100) end
    local Tick, asked = Searches(w)
    local function Sent() return #w.Calls("SendSearchQuery") end
    -- The sniper searches by itself and the answer for A shows this many units: the moment of the hit and the searches
    -- until then. scroll: wheel steps all the time while that answer is on its way
    local function Appears(units, scroll)
        local id
        repeat id = OwnSearch(w, { [A] = { { 90, units } } })
            if id ~= A then w.Settle() end
        until id == A
        w.Searches(true)
        local answers = w.fired.COMMODITY_SEARCH_RESULTS_UPDATED or 0
        w.Until(function()
            if (w.fired.COMMODITY_SEARCH_RESULTS_UPDATED or 0) > answers then return true end
            if scroll then H.eq(Wheel(w), 0, "nothing to buy yet") end
        end, 5)
        H.eq(Hit(FM, A), units, "an offer")
        return env.clock, Sent()
    end
    -- The seconds from the hit to the sniper's next search
    local function Next(hit, n)
        w.Until(function() return Sent() > n end, 3)
        w.Searches(false)
        return env.clock - hit
    end
    local after = Next(Appears(10))
    H.eq(after < 0.6, true, "you do not scroll: the search goes on: " .. after)
    w.Settle()
    H.eq(Wheel(w), 10, "a wheel step: buys the offer")
    Gone(w)
    w.Settle()
    local hit, n = Appears(12, true) -- a new hit just after a step
    RunTo(w, hit + 0.2)
    H.eq(Sent(), n, "0.2 s after the hit: no search")
    RunTo(w, hit + 0.55)
    H.same({ Sent(), w.Ready() }, { n, true }, "0.55 s after it: none, the AH would take one")
    after = Next(hit, n)
    H.eq(after >= 0.59 and after <= 0.76, true, "0.6 s after it: the search: " .. after)
    w.Settle()
    w.Run(2)
    after = Next(Appears(14))
    H.eq(after < 0.6, true, "the last wheel step 2 s ago: no wait: " .. after)
    H.eq(#w.Started(), 1, "one purchase in all")
end)

H.test("sniper: the banner's round time runs until every item was searched (FRV-615)", function()
    local steady = { 0.15, 0.15, 0.15 } -- no slow answer, so that a search a second goes out
    local FM, env, w = Load(nil, { delay = { search = steady, quote = steady, confirm = steady } })
    local A, B, C = LEATHER, THICK, HEAVY
    for _, id in ipairs({ A, B, C }) do FM.SnipeSet(tostring(id), 100) end
    local Tick = Searches(w) -- a search a second
    for _ = 1, 7 do Tick() end
    H.eq((FM.SnipeStatus()), "Sniping 3 items  ·  a round takes about 3 s", "one search an item")
    local rows = { [A] = { { 90, 1 } } }
    for _ = 1, 12 do Tick(rows) end
    H.eq(math.floor(FM.snipeState.roundTime + 0.5), 4, "one of them searched every second time: the same three items take 4 s")
end)

H.test("sniper: nothing pauses an item by itself, however often its purchases fail (FRV-482)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100, 50)
    for i = 1, 10 do
        w.Offer(LEATHER, 90, 10 * i) -- every answer shows 10 more
        Quote(w, 999 * 10 * i)
    end
    w.Run(60)
    for _ = 1, 3 do
        w.Offer(LEATHER, 90, 10)
        w.Step()
        w.Quoted()
        w.Answered(false)
    end
    H.eq(#w.Started(), 13, "every wheel step tried")
    H.eq(#w.Confirmed(), 3, "the last three confirmed, and failed")
    H.same({ FM.SnipePaused(key), FM.SnipeSaved(key).paused }, { false, nil }, "never paused, nothing saved")
    H.eq(Prints(env, "is paused"), 0, "no pause line")
    w.Offer(LEATHER, 90, 10)
    H.eq(Hit(FM, LEATHER), 10, "the next offer is a hit")
    local state = FM.SnipeItemState(key)
    H.same({ state.got, state.paid, FM.SnipeBudgetInfo().total }, { 0, 0, 0 }, "the failed purchases' units and gold given back")
    H.eq(Prints(env, "over the budget"), 0, "nothing else said")
end)

H.test("sniper: the pauses the sniper set itself (1.102 to 1.138) are lifted at the first read, yours stay; saved ghost listings go (FRV-482, FRV-616)", function()
    local function Seeded(version)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
        if version then env.ForeverMarketDB = { version = version } end
        FM.InitializeSavedData()
        FM.R().snipe = { list = { tostring(LEATHER), tostring(THICK) }, saved = {
            [tostring(LEATHER)] = { p = 100, n = 20, got = 5, paused = true, pauseWhy = "it got dearer, someone was faster" },
            [tostring(THICK)] = { p = 500, paused = true } },
            ghosts = { [tostring(LEATHER)] = { [90] = { q = 10, t = env.clock } } }, log = { "1,g,2318,90,10" }, times = { "1,e,browse,," },
            budget = { Tester = { base = 100 } } }
        return FM
    end
    local FM = Seeded()
    local saved = FM.SnipeSaved(tostring(LEATHER))
    H.eq(FM.SnipePaused(tostring(LEATHER)), false, "the sniper's own pause lifted")
    H.same({ saved.paused, saved.pauseWhy }, { nil, nil }, "nothing of it saved")
    H.same({ saved.p, saved.n, saved.got }, { 100, 20, 5 }, "its price, number and count stay")
    H.eq(FM.SnipePaused(tostring(THICK)), true, "your own pause stays")
    H.eq(FM.R().snipe.ghosts, nil, "the ghost listings of 1.139 to 1.167 dropped")
    H.same({ FM.R().snipe.list, FM.R().snipe.log, FM.R().snipe.times, FM.R().snipe.budget },
        { { tostring(LEATHER), tostring(THICK) }, { "1,g,2318,90,10" }, { "1,e,browse,," }, { Tester = { base = 100 } } },
        "the list, the logs and the budget untouched")
    FM = Seeded(FM.DB_VERSION + 1)
    H.eq(FM.SnipePaused(tostring(LEATHER)), true, "data of a newer build is left alone")
    H.eq(FM.R().snipe.ghosts ~= nil, true, "its ghost listings too")
end)

H.test("sniper: your own state is said once, no price from the server keeps its own stop (FRV-373)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100)
    for _ = 1, 3 do
        w.Offer(LEATHER, 90, 10)
        w.Step()
        w.money = 500000 + 100 -- the budget's floor: over the budget
        w.Quoted(900)
        w.money = GOLD
    end
    H.eq(FM.SnipePaused(key), false, "three times over the budget: not paused")
    H.eq(Prints(env, "over the budget"), 1, "said once")
end)

H.test("sniper: every failure leaves a line in the log with the quote's numbers, the AH's errors too, 100 kept (FRV-373)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    local heard = Heard(w)
    FM.SnipeSet(key, 49, 38)
    w.Offers(LEATHER, { { 49, 371 }, { 50, 143 } })
    w.Run(1.5)
    local asked = env.clock
    H.eq(w.Step(), 38, "38 asked")
    w.List(LEATHER, { { 50, 143 } })
    H.eq(w.Quoted(), false, "38 at 50c")
    local log = FM.SnipeData().log
    H.eq(#log, 1, "one line")
    H.eq(Prints(env, "the units at your price are gone"), 1, "the chat says what the quote told: 38 at 50c (FRV-614)")
    local found = heard.Last("COMMODITY_SEARCH_RESULTS_UPDATED")
    H.eq(log[1], string.format("%d,f,%s,38,1862,49,50,1900,%d,%.1f,49:38,49:371/50:143,it got dearer than the offers at your price, someone was faster",
        math.floor(env.clock), key, math.floor((env.clock - asked) * 1000), env.clock - found),
        "time, item, units, the offers' total and cheapest unit, the quote, its delay, the search's age and rows, why")
    w.Settle()
    w.Fire("AUCTION_HOUSE_BROWSE_FAILURE") -- by hand: the test AH's browse searches do not fail
    w.ForeignError(3)
    H.same({ log[2], log[3] }, { string.format("%d,e,browse", math.floor(env.clock)), string.format("%d,e,error,3", math.floor(env.clock)) },
        "the AH's errors while sniping")
    FM.SnipeStop()
    w.Fire("AUCTION_HOUSE_BROWSE_FAILURE")
    H.eq(#log, 3, "none while sniping is off")
    FM.SnipeStart()
    FM.SnipeSet(key, 100, false)
    for i = 1, 120 do
        w.Offer(LEATHER, 90, 5 + i % 2) -- two offers in turn
        w.Step()
        Gone(w)
    end
    log = FM.SnipeData().log
    H.eq(#log, 100, "100 kept")
    H.eq(log[100]:find(",f," .. key .. ",5,450,90,,0,", 1, true) ~= nil, true, "the newest last: no quote, its total 0 as the offer went")
    H.eq(FM.SnipePaused(key), false, "not paused")
end)

H.test("sniper: a quote for any mix of the offers at your price is confirmed, one above their dearest units is not (FRV-612)", function()
    -- 15 at 12s 40c, 78 at 12s 43c and 100 at 12s 60c shown: the 160 cheapest cost 199974, the 160 dearest 200580
    local function Case(total)
        local FM, env, w = Load()
        FM.SnipeSet(tostring(LEATHER), 1280, 160)
        w.Offers(LEATHER, { { 1240, 15 }, { 1243, 78 }, { 1260, 100 }, { 1290, 500 } })
        local _, state = Hit(FM, LEATHER)
        H.same({ state.hit.qty, state.hit.total, state.hit.cap }, { 160, 199974, 200580 }, "160 asked: their cost and their cap")
        H.eq(Quote(w, total), 160, "160 asked")
        return FM, env, w
    end
    for _, total in ipairs({ 199974, 199975, 200580 }) do
        local FM, env, w = Case(total)
        H.same(w.Confirmed(), { { LEATHER, 160 } }, total .. ": confirmed at once")
        w.Answered(true)
        local state = FM.SnipeItemState(tostring(LEATHER))
        H.same({ state.got, state.paid, state.spent, FM.SnipeBudgetInfo().total }, { 160, total, total, total },
            total .. ": counted at the quote's total")
        H.eq(Prints(env, "Snipe of"), 0, "no refusal said")
    end
    local FM, env, w = Case(200581)
    H.same({ #w.Confirmed(), Cancelled(w) }, { 0, 1 }, "a copper above the cap: cancelled")
    H.eq(Prints(env, "units are surely still there at your price, the next wheel step buys them"), 1, "and said (FRV-614)")
    H.eq(FM.SnipeBudgetInfo().total, 0, "nothing counted")
end)

H.test("sniper: a unit above your price puts the quote over the cap, the next offers at your price do not (FRV-612)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 161)
    w.Offers(LEATHER, { { 161, 83 }, { 162, 106 } })
    H.eq(Quote(w, 82 * 161 + 162), 83, "83 at your price asked")
    H.same({ #w.Confirmed(), Cancelled(w) }, { 0, 1 }, "one of them at 1s 62c, its average still 1s 61c: cancelled")
    H.eq(Prints(env, "only 82 of the 83 units are still there at your price, the next wheel step buys them"), 1, "and said (FRV-614)")
    w.Run(1)
    -- other players took the 10 at 90c: the server gives the next ones, still at your price
    FM.SnipeSet(tostring(THICK), 100, 10)
    w.Offers(THICK, { { 90, 10 }, { 97, 4 }, { 99, 30 }, { 101, 30 } })
    Quote(w, 4 * 97 + 6 * 99)
    H.same(w.Confirmed(), { { THICK, 10 } }, "confirmed")
end)

H.test("sniper: a quote under the offers shown is confirmed at the first wheel step, at its total (FRV-373, FRV-612)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 49, 38)
    w.Offer(LEATHER, 49, 371)
    w.Step()
    w.Quoted(1482)
    H.same(w.Confirmed(), { { LEATHER, 38 } }, "under 38 x 49c: confirmed")
    w.Answered(true)
    local state = FM.SnipeItemState(key)
    H.same({ state.got, state.paid, state.spent, state.done }, { 38, 1482, 1482, true }, "bought at the quote's total")
    H.eq(FM.SnipeBudgetInfo().total, 1482, "the budget counts the quote's total")
    H.eq(Prints(env, "under the offers shown"), 0, "the line about it is gone")
end)

H.test("sniper: a quote that is not its purchase's is never confirmed, its own may still come (FRV-612)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100, 50)
    w.Offer(LEATHER, 90, 10)
    w.nextLate.quote = 8
    w.Step()
    w.Fire("COMMODITY_PRICE_UPDATED", 80, 400) -- by hand, a purchase nobody saw start: 5 units at 80c, not the 10 asked
    H.eq(#w.Confirmed(), 0, "its unit is not its total divided by the 10 asked: not confirmed")
    H.eq(Prints(env, "the server's price is not for these units"), 1, "and said")
    w.Offer(LEATHER, 90, 12) -- (searches go again once the AH gave up waiting for the quote)
    H.eq(Hit(FM, LEATHER), 12, "a hit")
    w.Step()
    H.eq(#w.Started(), 1, "nothing new starts while its own price may still come")
    Until(w, "COMMODITY_PRICE_UPDATED") -- its own, late
    w.Settle()
    H.eq(#w.Confirmed(), 0, "the late one buys nothing")
    H.eq(w.Buy(), 12, "then the next purchase starts")
    H.same(w.Confirmed(), { { LEATHER, 12 } }, "and goes through")
end)

H.test("sniper: a purchase another caller starts ends the sniper's without a confirm or a cancel, nothing starts until it is answered (FRV-612)", function()
    local FM, env, w = Load(nil, { confirmKeepsQuote = true })
    -- three hits, found before: with a purchase on its way the AH answers no search in between
    for _, offer in ipairs({ { HIDE, 5 }, { LEATHER, 4 }, { HEAVY, 3 } }) do
        FM.SnipeSet(tostring(offer[1]), 500)
        w.Offer(offer[1], 400, offer[2])
    end
    w.List(THICK, { { 400, 10 } })
    w.Step() -- the sniper's waits for its quote
    env.C_AuctionHouse.StartCommoditiesPurchase(THICK, 3) -- Auctionator's, at the same unit price
    H.eq(Prints(env, "another window started a purchase"), 1, "the sniper's is over, and said")
    Until(w, "COMMODITY_PRICE_UPDATED")
    H.same({ #w.Confirmed(), Cancelled(w) }, { 0, 0 }, "a quote that would fit the sniper's: no confirm, and no cancel of the other's")
    w.Step()
    H.eq(#w.Started(), 2, "one answer is still missing: nothing starts")
    Until(w, "COMMODITY_PRICE_UPDATED")
    H.same({ #w.Confirmed(), Cancelled(w) }, { 0, 0 }, "nor the other's own quote")
    w.Step()
    H.same(w.Started()[3], { LEATHER, 4 }, "both answered: the sniper goes on")
    w.Quoted()
    H.same(w.Confirmed(), { { LEATHER, 4 } }, "and buys")
    -- the other's start after the sniper's confirm: that purchase only waits for its answer
    Until(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    w.nextLost.quote = true -- (the server never answers the other's)
    local other = env.clock
    env.C_AuctionHouse.StartCommoditiesPurchase(THICK, 1)
    Until(w, "COMMODITY_PURCHASE_SUCCEEDED")
    H.eq(FM.SnipeItemState(tostring(LEATHER)).got, 4, "a confirmed purchase is booked")
    -- and nothing starts until the other's is answered, at most 5 s
    H.eq(Hit(FM, HIDE), 5, "another hit")
    w.Step()
    H.eq(#w.Started(), 4, "the other's start waits for its answer: nothing starts")
    RunTo(w, other + 4.9)
    w.Step()
    H.eq(#w.Started(), 4, "4.9 s later neither")
    RunTo(w, other + 5)
    w.Step()
    H.same(w.Started()[5], { HIDE, 5 }, "5 s without an answer: the sniper goes on")
end)

H.test("sniper: another caller's start also ends a quote that waits for its wheel step, an unavailable one answers it (FRV-612)", function()
    local FM, env, w = Load()
    FM.GetSettings().snipeConfirmClick = true
    FM.SnipeSet(tostring(HEAVY), 100)
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(HEAVY, 90, 6) -- a second hit, found before
    w.Offer(LEATHER, 90, 5)
    w.List(THICK, { { 400, 1 } })
    w.Step()
    w.Quoted()
    H.eq(FM.SnipeItemState(tostring(LEATHER)).confirm, true, "waits for the next wheel step")
    env.C_AuctionHouse.StartCommoditiesPurchase(THICK, 3)
    H.eq(FM.SnipeItemState(tostring(LEATHER)).confirm, false, "over")
    w.Step()
    H.same({ #w.Started(), #w.Confirmed(), Cancelled(w) }, { 2, 0, 0 }, "the wheel confirms nothing, starts nothing, cancels nothing")
    Until(w, "COMMODITY_PRICE_UNAVAILABLE") -- the other's: only 1 is listed
    w.Step()
    H.same(w.Started()[3], { HEAVY, 6 }, "answered: the sniper goes on")
end)

H.test("sniper: the cap counts the dearest units of the offers, units they lack at their dearest price (FRV-612)", function()
    local FM = Load()
    local rows = { { 1240, 15 }, { 1243, 78 }, { 1260, 100 } }
    H.eq(FM.SnipeCap(rows, 100), 126000, "100: all at the dearest")
    H.eq(FM.SnipeCap(rows, 160), 126000 + 60 * 1243, "160: the next dearest after them")
    H.eq(FM.SnipeCap(rows, 193), 126000 + 78 * 1243 + 15 * 1240, "all 193: what they cost")
    H.eq(FM.SnipeCap(rows, 200), 126000 + 78 * 1243 + 15 * 1240 + 7 * 1260, "7 more than shown: at 12s 60c each")
    H.eq(FM.SnipeCap({}, 5), 0, "nothing shown: no quote fits")
end)

H.test("sniper: a hit's units are those whose cap fits the budget, so no quote inside the cap passes it (FRV-612)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    w.money = 2000 -- the budget: 10s
    FM.SnipeRefreshBudget()
    FM.SnipeSet(key, 100)
    w.Offers(LEATHER, { { 90, 10 }, { 98, 10 } })
    local qty, state = Hit(FM, LEATHER)
    H.same({ qty, state.hit.total, state.hit.cap }, { 10, 900, 980 }, "10, not the 11 that fit at their cheapest")
    Quote(w, 980)
    H.same(w.Confirmed(), { { LEATHER, 10 } }, "the dearest quote inside the cap is confirmed")
    w.Answered(true)
    H.same({ FM.SnipeBudgetInfo().total, FM.SnipeBudgetInfo().remaining }, { 980, 20 }, "inside the budget")
    -- two hits found with the whole budget left: the second takes what the first one's purchase leaves
    w.Run(LATER)
    w.money = 2000 -- the same budget again
    FM.SnipeRefreshBudget()
    w.Offers(LEATHER, { { 90, 5 }, { 98, 4 } })
    FM.SnipeSet(tostring(THICK), 60)
    w.Offers(THICK, { { 50, 5 }, { 55, 10 } })
    Row(w, LEATHER)
    w.Quoted(842)
    w.Answered(true)
    Row(w, THICK)
    H.same(w.Started()[3], { THICK, 2 }, "1s 58c left: 2 at up to 55c, not the 3 at 50c")
    -- the number is never passed either
    FM.SnipeSaved(tostring(THICK)).n = 1
    w.Quoted(100)
    H.eq(#w.Confirmed(), 2, "a number set meanwhile: the purchase of 2 is not confirmed")
    H.eq(Prints(env, "more units than it still has to buy"), 1, "and said")
    -- room for the units at their cheapest, not at their cap: one unit less
    w.Run(LATER)
    w.money = 2000
    FM.SnipeRefreshBudget()
    w.Offers(LEATHER, { { 89, 5 }, { 90, 5 } })
    FM.SnipeSet(tostring(THICK), 60, 2)
    w.Offers(THICK, { { 50, 2 }, { 55, 2 } })
    _, state = Hit(FM, THICK)
    H.same({ state.hit.qty, state.hit.total, state.hit.cap }, { 2, 100, 110 }, "2 found with the whole budget left")
    Row(w, LEATHER)
    w.Quoted(895)
    w.Answered(true)
    Row(w, THICK)
    H.same(w.Started()[#w.Started()], { THICK, 1 }, "1s 05c left: 1")
end)

H.test("sniper: an offer the budget's room does not pay keeps no cheaper one from being bought (FRV-612)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    w.money = 2400 -- the budget: 12s
    FM.SnipeRefreshBudget()
    FM.SnipeSet(key, 1400)
    local function Sized(rows)
        w.Offers(LEATHER, rows)
        local _, state = Hit(FM, LEATHER)
        return { state.hit and state.hit.qty, state.hit and state.hit.total, state.hit and state.hit.cap, state.seen.short }
    end
    H.same(Sized({ { 1000, 1 }, { 1400, 1 } }), { 1, 1000, 1000, false }, "12s left: the one at 10s, the one at 14s is out of reach")
    H.same(Sized({ { 10, 100 }, { 1400, 1 } }), { 100, 1000, 1000, false }, "all 100 at 10c, not one at a time")
    H.same(Sized({ { 1300, 5 }, { 1400, 1 } }), { nil, nil, nil, true }, "none is payable: the budget is short")
    Sized({ { 1000, 1 }, { 1400, 1 } })
    Quote(w, 1400)
    H.eq(#w.Confirmed(), 0, "the server has only the one at 14s: not confirmed")
    Sized({ { 1000, 1 }, { 1400, 1 } })
    Quote(w, 1000)
    H.same(w.Confirmed(), { { LEATHER, 1 } }, "the one at 10s is bought")
end)

-- FRV-620: the AH's list can lag behind the server, which then has only units the search did not show
H.test("sniper: a quote above the cap is confirmed when all its units cost one price at or under yours (FRV-620)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 1280)
    w.Offer(LEATHER, 1048, 8)
    Quote(w, 8 * 1270)
    H.same(w.Confirmed(), { { LEATHER, 8 } }, "8 at 12s 70c each: confirmed")
    w.Answered(true)
    H.same({ FM.SnipeItemState(key).got, FM.SnipeBudgetInfo().total }, { 8, 8 * 1270 }, "booked at what it cost")
    -- which units it took is not known: the list's 8 at 10s 48c are still offered
    w.Run(0.8)
    w.Offer(LEATHER, 1048, 8)
    H.eq((Hit(FM, LEATHER)), 8, "no note of units just bought")
    Quote(w, 10214)
    H.eq(#w.Confirmed(), 1, "8 for 1g 2s 14c, 12s 76c on average: mixed prices, one may be above yours")
    H.eq(Prints(env, "at most 4 of the 8 units may still be there at your price"), 1, "and said (FRV-614)")
    w.Run(60) -- what that quote told is over
    w.Offer(LEATHER, 1048, 8)
    Quote(w, 8 * 1280)
    H.eq(#w.Confirmed(), 2, "all at exactly your price")
    w.Answered(true)
    w.Offer(LEATHER, 1048, 8)
    Quote(w, 8 * 1281)
    H.eq(#w.Confirmed(), 2, "all 1c above it: cancelled")
    local log = FM.SnipeData().log
    H.eq(#log, 2, "two refusals logged, the mixed one and the one above your price")
    H.eq(log[2]:find("it got dearer", 1, true) ~= nil, true, "the server's refusal of the offer shown, not \"above your price\"")
end)

H.test("sniper: one price above the cap still keeps to the buyout, the number and the budget (FRV-620)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    -- the row at your price and a dearer one behind it: a unit of that one is never bought
    FM.SnipeSet(key, 161)
    for _, total in ipairs({ 82 * 161 + 162, 13 * 161 + 70 * 162, 83 * 162 }) do
        w.Run(60) -- what the last quote told is over (FRV-614)
        w.Offers(LEATHER, { { 161, 83 }, { 162, 106 } })
        H.eq((Hit(FM, LEATHER)), 83, "the 83 at 1s 61c")
        Quote(w, total)
        H.eq(#w.Confirmed(), 0, total .. ": holds a unit at 1s 62c")
    end
    -- a number set meanwhile
    FM.SnipeSet(tostring(THICK), 100)
    w.Offer(THICK, 50, 10)
    Row(w, THICK)
    FM.SnipeSaved(tostring(THICK)).n = 5
    w.Quoted(900)
    H.eq(#w.Confirmed(), 0, "10 at 90c each, 5 to buy: cancelled")
    H.eq(Prints(env, "more units than it still has to buy"), 1, "and said")
    FM.SnipeSaved(tostring(THICK)).n = nil
    -- the budget, 6s: 10 at 50c fit, at 70c they do not. That tells nothing of the units there (FRV-614). The first item
    -- leaves the list, so that the sniper's own searches are the second one's
    FM.SnipeRemove(key)
    w.money = 1200
    FM.SnipeRefreshBudget()
    local Tick = Searches(w)
    local rows = { [THICK] = { { 50, 10 } } }
    for i = 1, 2 do
        H.eq(Tick(rows), THICK, i .. ": its own search")
        Row(w, THICK)
        H.same(w.Started()[#w.Started()], { THICK, 10 }, i .. ": 10 asked")
        w.Quoted(700)
        H.eq(#w.Confirmed(), 0, i .. ": 7s, over the budget")
    end
    H.eq(Prints(env, "over the budget"), 1, "said once")
    H.eq(Tick(rows), THICK, "searched once more")
    H.eq((Hit(FM, THICK)), 10, "all 10 offered again")
    -- nor is it the server's refusal: the other item's turn comes next, not the same one first (FRV-615)
    FM.SnipeSet(key, 40)
    Row(w, THICK)
    w.Quoted(700)
    H.eq(Tick(rows), LEATHER, "over the budget: not searched again first")
    H.eq(Tick(rows), THICK, "its own turn")
    Row(w, THICK)
    w.Quoted(600)
    H.same(w.Confirmed(), { { THICK, 10 } }, "6s, all of the budget: confirmed")
end)

H.test("sniper: a quote over the budget's room is refused also inside the cap (FRV-612)", function()
    local FM, env, w = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 10)
    w.Step()
    w.money = 500000 + 500 -- 5s above the floor (your 100g less the 50g budget)
    w.Quoted(800)
    H.eq(#w.Confirmed(), 0, "over the budget: refused")
    H.eq(Prints(env, "over the budget"), 1, "and said")
    H.eq(FM.SnipeBudgetInfo().total, 0, "nothing counted")
end)

-- FRV-613: an answer that came right after a purchase may still list the units it took
H.test("sniper: units just bought that an answer still lists are not bought again (FRV-613)", function()
    local FM, env, w = Load()
    local function Rows()
        local _, state = Hit(FM, LEATHER)
        return state.hit and state.hit.rows or {}, state
    end
    local function Bought(total)
        Quote(w, total)
        w.Answered(true)
        w.Run(0.8)
    end
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offers(LEATHER, { { 87, 12 } })
    Bought(12 * 87)
    w.Offers(LEATHER, { { 87, 12 }, { 88, 12 } }) -- the answer from before the purchase, and a new listing
    local rows, state = Rows()
    H.same(rows, { { 88, 12, 12 } }, "only the 12 at 88c")
    H.same({ state.seen.min, state.seen.units, state.hit.cap }, { 87, 24, 12 * 88 }, "the cheapest price and the units as the AH shows them")
    Bought(12 * 88)
    w.Offers(LEATHER, { { 87, 12 }, { 88, 12 } })
    H.same(Rows(), {}, "both bought, both still shown: nothing")
    H.eq(select(2, Rows()).seen.short, false, "and no word of a budget that is short")
    w.Offers(LEATHER, { { 88, 5 } })
    H.same(Rows(), { { 88, 5, 5 } }, "5 at 88c: another number, taken as it is")
    Bought(5 * 88)
    w.Offers(LEATHER, { { 87, 6 }, { 88, 5 } })
    _, state = Rows()
    H.same({ state.hit.qty, state.hit.cap }, { 6, 6 * 87 }, "the 6 new ones; the 5 bought are not in their cap either")
    -- all 13 at 1s 61c bought, 44 there now: other sellers' units
    FM.SnipeSet(tostring(THICK), 170)
    w.Offers(THICK, { { 161, 13 } })
    Bought(13 * 161)
    w.Offers(THICK, { { 161, 44 } })
    H.eq(Hit(FM, THICK), 44, "44")
end)

H.test("sniper: of a row it bought a part of, only that part is off, purchases from it add up, for 10 s (FRV-613)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100, 12)
    w.Offer(LEATHER, 90, 100)
    w.Buy()
    FM.SnipeSaved(key).n = 17
    w.Run(1)
    w.Offer(LEATHER, 90, 100)
    H.eq(w.Buy(), 5, "5 more from the 88 left")
    FM.SnipeSaved(key).n = nil
    w.Offer(LEATHER, 90, 100)
    H.eq(Hit(FM, LEATHER), 83, "100 still shown, 17 of them bought")
    local bought = w.bought[2].at
    RunTo(w, bought + 9)
    w.Offer(LEATHER, 90, 100) -- (its answer comes within the second)
    H.eq(Hit(FM, LEATHER), 83, "nearly 10 s after the purchase: still")
    RunTo(w, bought + 10)
    w.Offer(LEATHER, 90, 100)
    H.eq(Hit(FM, LEATHER), 100, "later the AH's answer is taken as it is")
end)

H.test("sniper: a new price, a pause and a removal forget what was just bought; a failed or mixed purchase notes nothing (FRV-613)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    local function Case(change, quote, fails)
        w.Run(60)
        FM.SnipeRemove(key)
        FM.SnipeSet(key, 100)
        w.Offers(LEATHER, { { 90, 10 }, { 95, 10 } })
        Quote(w, quote or 1850)
        w.Answered(not fails)
        if change then change() end
        w.Offers(LEATHER, { { 90, 10 }, { 95, 10 } })
        return (Hit(FM, LEATHER))
    end
    H.eq(Case(), 0, "both rows bought, both still shown: nothing")
    H.eq(Case(function() FM.SnipeSet(key, 99) end), 20, "a new price: as the AH shows them")
    H.eq(Case(function() FM.SnipeSet(key, 100) end), 0, "the same price set again keeps the note")
    H.eq(Case(function() FM.SnipeSetPaused(key, true) FM.SnipeSetPaused(key, false) end), 20, "paused and resumed")
    H.eq(Case(function() FM.SnipeRemove(key) FM.SnipeSet(key, 100) end), 20, "removed and added again")
    H.eq(Case(nil, nil, true), 20, "a failed purchase: every offer as the AH shows it (FRV-616)")
    H.eq(Case(nil, 1800), 20, "a quote that is not these rows' cost: which units it took is not known")
end)

-- FRV-611: R.snipe.times, "t,a,key,qty,price,expected,cap,unit,total,result,from,searchMs,hitMs,quoteMs,confirmMs,answerMs,
-- quoteEvents,answerEvents,requests,sinceBought,between" (between: sniperpace_test.lua)
H.test("sniper: every purchase attempt is a line of the timing log, with its steps, the AH's events and every request (FRV-611)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    local heard = Heard(w)
    local NAMES = { "t", "a", "key", "qty", "price", "expected", "cap", "unit", "total", "result", "from", "searchMs", "hitMs", "quoteMs",
        "confirmMs", "answerMs", "quoteEvents", "answerEvents", "requests", "sinceBought", "between" }
    -- The newest line as { [name] = field }, without the empty ones
    local function Line()
        local times, out, i = FM.SnipeData().times, {}, 0
        H.eq(times[#times]:find("^%d+,a,") ~= nil, true, "an attempt's line")
        for field in (times[#times] .. ","):gmatch("([^,]*),") do
            i = i + 1
            if field ~= "" then out[NAMES[i] or i] = field end
        end
        H.eq(i, #NAMES, "its fields")
        return out
    end
    local function Ms(from, to) return string.format("%d", math.floor((to - from) * 1000 + 0.5)) end
    -- What the client told before the moment t (since: the first ones heard, left out), as the log writes it: from the time `from`
    local function Events(since, before, from)
        local out = {}
        for i = since + 1, before do
            local code = THROTTLE[heard[i].event]
            if code then out[#out + 1] = code .. Ms(from, heard[i].at) end
        end
        return #out > 0 and table.concat(out, "/") or nil
    end
    -- How many were heard before the moment t (its own ones come after what the AddOn does at it)
    local function Before(t)
        local n = 0
        for _, e in ipairs(heard) do if e.at < t then n = n + 1 end end
        return n
    end
    -- A wheel step: when, what was heard until then, and how old the answer was
    local function Start(qty)
        local s = { at = env.clock, n = #heard, hit = Ms(heard.Last("COMMODITY_SEARCH_RESULTS_UPDATED"), env.clock) }
        H.eq(w.Step(), qty, "units asked")
        return s
    end
    local function Attempts()
        local n = 0
        for _, line in ipairs(FM.SnipeData().times or {}) do if line:find("^%d+,a,") then n = n + 1 end end
        return n
    end
    local function Seconds(at) return string.format("%d", math.floor(at)) end

    FM.SnipeSet(key, 100)
    local _, sent = OwnSearch(w, { [LEATHER] = { { 90, 10 }, { 95, 5 } } })
    Until(w, "COMMODITY_SEARCH_RESULTS_UPDATED")
    local answered = env.clock
    w.Run(0.2) -- (the AH takes no message yet: the start waits)
    local s = Start(15)
    H.eq(w.Quoted(), true, "confirmed")
    local quote = env.clock
    H.eq(FM.SnipeData().times, nil, "nothing written before the attempt ends")
    Until(w, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    env.C_AuctionHouse.SendSearchQuery(env.C_AuctionHouse.MakeItemKey(THICK)) -- another AddOn's
    Until(w, "COMMODITY_PURCHASE_SUCCEEDED")
    local bought = env.clock
    H.eq(#FM.SnipeData().times, 1, "one line")
    local line = Line()
    H.same(line, { t = Seconds(bought), a = "a", key = key, qty = "15", price = "100", expected = "1375", cap = "1375", unit = "91",
        total = "1375", result = "bought", from = "s", searchMs = Ms(sent, answered), hitMs = Ms(answered, s.at), quoteMs = Ms(s.at, quote),
        confirmMs = "0", answerMs = Ms(quote, bought), quoteEvents = Events(s.n, Before(quote), s.at),
        answerEvents = Events(Before(quote), Before(bought), quote), requests = "search:1/buy:2" }, "bought: every step's milliseconds")
    H.eq(line.quoteEvents:find("^q0/s%d+$") ~= nil, true, "the start waited, then it left: " .. line.quoteEvents)
    H.eq(line.answerEvents:find("^q0/r0/s%d+/q%d+$") ~= nil, true,
        "so did the confirm, then the other's search waits: " .. line.answerEvents)
    H.eq(FM.SnipeData().log, nil, "the failures' log has no line of it")
    -- a refused quote seconds later, from an answer to a search that was not the sniper's
    w.Settle()
    w.Offer(LEATHER, 92, 7)
    w.Run(1)
    s = Start(7)
    H.eq(w.Quoted(695), false, "refused")
    H.same(Line(), { t = Seconds(env.clock), a = "a", key = key, qty = "7", price = "100",
        expected = "644", cap = "644", unit = "99", total = "695",
        result = "dearer", from = "s", hitMs = s.hit, quoteMs = Ms(s.at, env.clock), quoteEvents = "s0", requests = "buy:1",
        sinceBought = string.format("%.1f", s.at - bought), between = "search:1;" .. Events(Before(bought), s.n, bought) },
        "refused: no confirm, the last purchase seconds before")
    H.eq(#FM.SnipeData().log, 1, "in the failures' log too")
    -- no quote in time
    w.Run(60)
    w.Offer(LEATHER, 92, 7)
    w.nextLate.quote = 8
    s = Start(7)
    local n = Attempts()
    w.Until(function() return Attempts() > n end, 7)
    local ended = { at = env.clock, n = #heard }
    H.same(Line(), { t = Seconds(ended.at), a = "a", key = key, qty = "7", price = "100",
        expected = "644", cap = "644", result = "noQuote", from = "s",
        hitMs = s.hit, quoteEvents = Events(s.n, ended.n, s.at), requests = "buy:1" },
        "no price from the server: the fields after the start empty")
    Until(w, "COMMODITY_PRICE_UPDATED") -- the late answer
    -- confirmed and not answered, confirmed and failed, ended by your change, by another caller
    w.Offer(LEATHER, 92, 7)
    s = Start(7)
    w.Quoted()
    quote = env.clock
    w.List(LEATHER, {})
    Until(w, "COMMODITY_PURCHASE_FAILED")
    local failed = env.clock
    H.same(Line(), { t = Seconds(failed), a = "a", key = key, qty = "7", price = "100",
        expected = "644", cap = "644", unit = "92", total = "644",
        result = "faster", from = "s", hitMs = s.hit, quoteMs = Ms(s.at, quote), confirmMs = "0", answerMs = Ms(quote, failed),
        quoteEvents = "s0", answerEvents = Events(Before(quote), Before(failed), quote), requests = "buy:2",
        between = "search:1/cancelBuy:1;" .. Events(ended.n, s.n, ended.at) }, "failed after the confirm")
    w.Settle()
    w.Offer(LEATHER, 92, 7)
    s = Start(7)
    FM.SnipeSet(key, 101)
    ended = { at = env.clock, n = #heard }
    H.same(Line(), { t = Seconds(ended.at), a = "a", key = key, qty = "7", price = "100",
        expected = "644", cap = "644", result = "stopped", from = "s",
        hitMs = s.hit, quoteEvents = "s0", requests = "buy:1", between = "search:1;" .. Events(Before(failed), s.n, failed) },
        "a new price stops it")
    Until(w, "COMMODITY_PRICE_UPDATED") -- its late quote
    w.List(THICK, { { 400, 5 } })
    w.Offer(LEATHER, 92, 7)
    s = Start(7)
    env.C_AuctionHouse.StartCommoditiesPurchase(THICK, 1)
    H.same(Line(), { t = Seconds(env.clock), a = "a", key = key, qty = "7", price = "101",
        expected = "644", cap = "644", result = "other", from = "s",
        hitMs = s.hit, quoteEvents = "s0/q0", requests = "buy:2", between = "search:1/cancelBuy:1;" .. Events(ended.n, s.n, ended.at) },
        "another caller's purchase")
    ended = { at = env.clock, n = #heard }
    Until(w, "COMMODITY_PRICE_UPDATED", 2)
    w.Settle()
    w.Offer(LEATHER, 92, 7)
    s = Start(7)
    w.nextLost.confirm = true
    w.Quoted()
    quote, n = env.clock, Attempts()
    w.Until(function() return Attempts() > n end, 20)
    H.same(Line(), { t = Seconds(env.clock), a = "a", key = key, qty = "7", price = "101",
        expected = "644", cap = "644", unit = "92", total = "644",
        result = "noAnswer", from = "s", hitMs = s.hit, quoteMs = Ms(s.at, quote), confirmMs = "0", quoteEvents = "s0",
        answerEvents = Events(Before(quote), #heard, quote), requests = "buy:2", between = "search:1;" .. Events(ended.n, s.n, ended.at) },
        "no answer to its confirm")
end)

H.test("sniper: the timing log has the AH's errors with the request before them, and keeps 6000 lines (FRV-611, FRV-716)", function()
    local FM, env, w = Load()
    local key = tostring(LEATHER)
    local function Now() return tostring(math.floor(env.clock)) end
    w.Fire("AUCTION_HOUSE_BROWSE_FAILURE") -- by hand: the test AH's browse searches do not fail
    H.same(FM.SnipeData().times, { Now() .. ",e,browse,," }, "no request before it")
    H.same(FM.SnipeData().log, { Now() .. ",e,browse" }, "the failures' log as before")
    FM.SnipeSet(key, 100)
    w.Offer(LEATHER, 90, 5)
    w.nextLate.quote = 1
    w.Step()
    w.Run(0.25)
    w.ForeignError(3)
    H.eq(FM.SnipeData().times[2], Now() .. ",e,error,3,buy,250", "250 ms after the sniper's start")
    H.eq(FM.SnipeData().log[2], Now() .. ",e,error,3", "the failures' log as before")
    Gone(w)
    -- the lines of an earlier evening: 10 are missing to the 6000
    local times = FM.SnipeData().times
    while #times < 5990 do times[#times + 1] = Now() .. ",e,browse,," end
    for i = 1, 10 do -- each an answer after a refusal (FRV-716) and an attempt
        w.Offer(LEATHER, 90, 5 + i % 2)
        w.Step()
        Gone(w)
        H.eq(#times, math.min(6000, 5990 + 2 * i), "lines after " .. i)
    end
    H.eq(#FM.SnipeData().times, 6000, "6000 kept")
    H.eq(times[6000]:find(",a," .. key .. ",5,100,450,450,,0,gone,", 1, true) ~= nil, true, "the newest last")
    FM.SnipeStop()
    w.Fire("AUCTION_HOUSE_BROWSE_FAILURE")
    H.eq(times[6000]:find(",a,", 1, true) ~= nil, true, "no error line while sniping is off")
end)

-- FRV-374: Shift + wheel scrolls the window under the cursor and never buys
H.test("sniper: with Shift held a wheel step on the catcher or the bindings starts and confirms nothing (FRV-374)", function()
    local FM, env, w = Load()
    local catcher, button = env.ForeverMarketSnipeWheelCatcher, env.ForeverMarketSnipeBuyButton
    local shift = true
    env.IsShiftKeyDown = function() return shift end
    FM.SnipeSet(tostring(LEATHER), 100)
    w.Offer(LEATHER, 90, 5)
    Wheel(w)
    button.scripts.OnClick(button, "LeftButton", true)
    H.same(w.Started(), {}, "nothing started")
    H.eq(FM.SnipeLastWheel(), nil, "the wheel light stays off")
    -- a quote waiting for its confirm step
    FM.GetSettings().snipeConfirmClick = true
    shift = false
    Wheel(w)
    w.Quoted(450)
    H.eq(FM.SnipeItemState(tostring(LEATHER)).confirm, true, "a quote waits for the next wheel step")
    shift = true
    Wheel(w)
    button.scripts.OnClick(button, "LeftButton", true)
    H.same(w.Confirmed(), {}, "Shift + wheel does not confirm it")
    shift = false
    Wheel(w)
    H.same(w.Confirmed(), { { LEATHER, 5 } }, "the plain wheel does")
    -- a row's Buy button is a click, not a wheel step: it buys with Shift held too
    w.Answered(true)
    FM.GetSettings().snipeConfirmClick = false
    shift = true
    w.Run(LATER)
    w.Offer(LEATHER, 90, 5)
    Row(w, LEATHER)
    H.eq(#w.Started(), 2, "the Buy button still buys")
end)

H.test("sniper: Shift hides the catcher while it is held, only while sniping, also when the client missed the event (FRV-374)", function()
    local FM, env, w = Load()
    local catcher = env.ForeverMarketSnipeWheelCatcher
    local shift = false
    env.IsShiftKeyDown = function() return shift end
    FM.SnipeStop()
    FM.SnipeStart()
    H.eq(catcher:IsShown(), true, "sniping: shown")
    shift = true
    env.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    H.eq(catcher:IsShown(), false, "Shift down: hidden, the window under the cursor gets the wheel")
    H.eq(FM.SnipeWheelBuys(), false, "the wheel does not buy")
    shift = false
    env.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
    H.eq(catcher:IsShown(), true, "released: back")
    H.eq(FM.SnipeWheelBuys(), true, "the wheel buys again")
    shift = true
    env.FireEvent("MODIFIER_STATE_CHANGED", "LCTRL", 1)
    H.eq(catcher:IsShown(), true, "another key's event changes nothing")
    w.Run(0.2)
    H.eq(catcher:IsShown(), false, "the next tick sees Shift held")
    shift = false
    w.Run(0.2)
    H.eq(catcher:IsShown(), true, "and its release")
    FM.SnipeStop()
    shift = true
    env.FireEvent("MODIFIER_STATE_CHANGED", "RSHIFT", 1)
    shift = false
    env.FireEvent("MODIFIER_STATE_CHANGED", "RSHIFT", 0)
    H.eq(catcher:IsShown(), false, "sniping off: it stays hidden")
    shift = true
    FM.SnipeStart()
    H.eq(catcher:IsShown(), false, "sniping starts with Shift held: hidden until it is released")
    shift = false
    env.FireEvent("MODIFIER_STATE_CHANGED", "RSHIFT", 0)
    H.eq(catcher:IsShown(), true, "released: shown")
end)

H.test("sniper: Shift + wheel without a keybinding of its own gets the plain wheel's action, never in combat (FRV-374)", function()
    local FM, env = Load()
    local set, cleared, combat = {}, 0, false
    env.SetOverrideBinding = function(_, priority, key, action) set[#set + 1] = { key, action, priority } end
    env.ClearOverrideBindings = function() cleared = cleared + 1 end
    env.InCombatLockdown = function() return combat end
    local bindings = { MOUSEWHEELUP = "CAMERAZOOMIN", MOUSEWHEELDOWN = "CAMERAZOOMOUT" }
    env.GetBindingAction = function(key) return bindings[key] or "" end
    local function Sorted()
        table.sort(set, function(a, b) return a[1] < b[1] end)
        return set
    end
    FM.SnipeStop()
    cleared = 0
    FM.SnipeStart()
    H.same(Sorted(), { { "SHIFT-MOUSEWHEELDOWN", "CAMERAZOOMOUT", true }, { "SHIFT-MOUSEWHEELUP", "CAMERAZOOMIN", true } },
        "without its own: the plain wheel's camera zoom, as priority overrides")
    FM.SnipeStop()
    H.eq(cleared, 1, "cleared with the plain ones")
    -- a Shift + wheel keybinding of his own is left alone
    set = {}
    bindings["SHIFT-MOUSEWHEELUP"] = "TOGGLEAUTORUN"
    FM.SnipeStart()
    H.same(Sorted(), { { "SHIFT-MOUSEWHEELDOWN", "CAMERAZOOMOUT", true } }, "his Shift + wheel up stays his")
    -- a plain wheel bound to nothing: nothing to give (the hidden button ignores Shift all the same)
    FM.SnipeStop()
    set = {}
    bindings = {}
    FM.SnipeStart()
    H.same(set, {}, "nothing set")
    -- in combat nothing is set or cleared until it ends
    FM.SnipeStop()
    set, cleared = {}, 0
    bindings = { MOUSEWHEELUP = "CAMERAZOOMIN", MOUSEWHEELDOWN = "CAMERAZOOMOUT" }
    combat = true
    FM.SnipeStart()
    H.eq(#set, 0, "nothing set in combat")
    combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(#set, 2, "set when combat ends")
    combat = true
    FM.SnipeStop()
    H.eq(cleared, 0, "nothing cleared in combat")
    combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(cleared, 1, "cleared when combat ends")
end)
