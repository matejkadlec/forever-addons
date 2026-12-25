-- ForeverFreeMarket scan/Sniper.lua with ui/table/Tooltips.lua (the click) and trade/Cost.lua (the purchase log): a material
-- that picks of several prices share in the sniper (FRV-927).
-- Rules:
--   * each pick's units are bought up to the price the pick was sent with, whichever was clicked last: an offer above one
--     pick's price is bought for the picks that pay it only, one at or under the lowest price for all of them
--   * a purchase never mixes the two: first what is at the lowest price, then, when nothing of that is left to buy (also
--     when the server says so), the next price
--   * what was bought at the higher price stays the dearer pick's: a new plan, a purchase by hand or a refusal hands the units
--     out in the plan's order, but none of them is bought dearer for it; a click on the pick says so and does
--   * a pick's dynamic price (FRV-558) is for its own units
--   * a refusal gives each pick back the units it had, whatever came while the purchase waited
--   * an item removed and added again in the window has no picks: every unit at the price typed
--   * your own part of the limit has the item's price: what you typed, or units sent without a pick. A price typed in the
--     window, or sent without units, is every unit's; the price the window shows is no new one
--   * one pick alone, and an item sniped by hand, as before; an entry saved without a price has the item's
--   * the chat line and the window say how many units each price is for

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE, "scan/SearchQueue.lua",
    "scan/SniperQuote.lua", "scan/Sniper.lua" }
local THREAD, CLOAK, BELT = "14341", "15087", "15066"

-- (the text without its colors)
local function Has(text, part)
    return type(text) == "string" and text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find(part, 1, true) ~= nil
end

local function Craft(key, units, top, dyn)
    return { key = key, kind = "craft", planAt = 0, mainKey = THREAD, snipeDyn = dyn,
        buys = { { key = THREAD, ah = units, top = top } }, purchases = { { key = THREAD, ah = units, top = top } } }
end

local function World()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = 1795100000
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.InCombatLockdown = function() return false end
    env.SetOverrideBindingClick, env.ClearOverrideBindings = function() end, function() end
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    env.GetMoney = function() return 1000000000 end
    env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.IsShiftKeyDown = function() return false end
    FM.ShowPriceGraph, FM.IsFavorite, FM.IsExcluded, FM.TrackTarget = function() end, function() return false end,
        function() return false end, function() return nil end
    FM.R().names[THREAD], FM.R().names[CLOAK], FM.R().names[BELT] = "Rune Thread", "Cloak", "Belt"
    local id = tonumber(THREAD)
    local ah = { rows = {}, started = 0 }
    ah.GetNumCommoditySearchResults = function(item) return item == id and #ah.rows or 0 end
    ah.GetCommoditySearchResultInfo = function(_, i) return ah.rows[i] end
    ah.StartCommoditiesPurchase = function(_, qty) ah.started, ah.qty = ah.started + 1, qty end
    ah.ConfirmCommoditiesPurchase, ah.CancelCommoditiesPurchase = function() ah.confirmed = ah.qty end, function() end
    env.C_AuctionHouse = ah
    FM.ahOpen, FM.snipeWindowShown = true, true
    FM.SnipeStart()
    local w = { FM = FM, env = env, ah = ah }
    -- a new plan of these picks (made again: planned now), which the sniper follows
    function w.Plan(...)
        env.clock = env.clock + 60
        w.picks = { ... }
        for _, p in ipairs(w.picks) do p.planAt = env.clock end
        FM.trade = { picks = w.picks, pickAt = env.clock, pickProfit = { pct = 10 } }
        FM.SnipeFollowPlan(w.picks, env.clock)
    end
    function w.Click(pick)
        env.IsShiftKeyDown = function() return true end
        env.printed = {}
        FM.TableRowClick({ row = pick }, "LeftButton")
        env.IsShiftKeyDown = function() return false end
        return env.printed[#env.printed]
    end
    -- the AH lists { price, units, price, units, ... }
    function w.List(...)
        env.clock = env.clock + (w.wait or 11) -- 11 s: past the units a purchase before took (FRV-613)
        ah.rows = {}
        local t = { ... }
        for i = 1, #t, 2 do ah.rows[#ah.rows + 1] = { unitPrice = t[i], quantity = t[i + 1], numOwnerItems = 0 } end
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    end
    -- one wheel step: the units it starts to buy, whose quote is unit each (nil: what the hit says) and confirmed or not;
    -- answer: true bought, false refused, nil none yet
    function w.Step(unit, answer)
        local hit = FM.SnipeItemState(THREAD).hit
        local before = ah.started
        ah.confirmed = nil
        FM.SnipeBuyClick()
        if ah.started == before then return 0 end
        local total = unit and unit * ah.qty or hit.total
        env.FireEvent("COMMODITY_PRICE_UPDATED", math.floor(total / ah.qty), total)
        if not ah.confirmed then return "refused quote", ah.qty end
        if answer ~= nil then env.FireEvent(answer and "COMMODITY_PURCHASE_SUCCEEDED" or "COMMODITY_PURCHASE_FAILED") end
        return ah.qty
    end
    -- the units bought of an offer, with as many wheel steps as it takes
    function w.Buy(...)
        w.List(...)
        local n = 0
        for _ = 1, 5 do
            local got = w.Step(nil, true)
            if got == 0 then break end
            n = n + got
        end
        return n
    end
    -- what is still to buy: "5@4400 3@6000"
    function w.Prices()
        local parts = {}
        for i, e in ipairs(FM.SnipePrices(THREAD) or {}) do parts[i] = tostring(e.n) .. "@" .. e.p end
        return table.concat(parts, " ")
    end
    -- the same per pick
    function w.For(pick)
        for _, t in ipairs(FM.SnipeTrace(THREAD) or {}) do
            if t.pick == pick.key then return t.left .. "@" .. t.price end
        end
        return nil
    end
    return w
end

-- the plan's first pick buys the cheaper units: 5 up to 44s, the second one the next 3 up to 60s
local function Two(dearFirst)
    local w = World()
    local cloak, belt = Craft(CLOAK, 5, 4400), Craft(BELT, 3, 6000)
    w.Plan(cloak, belt)
    local first, second = cloak, belt
    if dearFirst then first, second = belt, cloak end
    w.Click(first)
    w.said = w.Click(second)
    return w, cloak, belt
end

H.test("shared price: an offer between two picks' prices is bought for the dearer one's units, in either click order", function()
    for _, dearFirst in ipairs({ false, true }) do
        local w, cloak, belt = Two(dearFirst)
        H.eq(w.Prices(), "5@4400 3@6000", "each pick at its price")
        H.eq(w.Buy(5900, 8), 3, "8 at 59s: the belt's 3")
        H.same({ w.For(cloak), w.For(belt) }, { "5@4400", "0@6000" }, "they are the belt's")
        H.eq(w.Buy(5900, 8), 0, "no more of them")
        H.eq(w.Buy(4400, 8), 5, "at 44s the cloak's 5")
        H.eq(w.FM.SnipeItemState(THREAD).done, true, "all 8 bought")
    end
end)

H.test("shared price: one pick alone is bought at its price, as an item sniped by hand", function()
    local w = World()
    local cloak = Craft(CLOAK, 5, 4400)
    w.Plan(cloak)
    H.eq(Has(w.Click(cloak), "5 Rune Thread up to 44s 0c for Cloak"), true, "the chat's line has one price")
    H.eq(w.Buy(4500, 8), 0, "above it: nothing")
    H.eq(w.Buy(4400, 2), 2, "at it")
    H.eq(w.Buy(4000, 8), 3, "under it: the rest")
    w = World()
    w.FM.SnipeSet(THREAD, 4400, 6)
    H.eq(w.Buy(4500, 8), 0, "by hand: above it nothing")
    H.eq(w.Buy(4300, 8), 6, "and at most its number")
end)

H.test("shared price: cheap units are for both picks, and one purchase never mixes the prices", function()
    local w, cloak, belt = Two()
    w.List(4000, 3, 5900, 8)
    H.eq(w.FM.SnipeItemState(THREAD).hit.qty, 3, "first the 3 at 40s")
    H.eq(w.Step(nil, true), 3, "bought")
    H.same({ w.For(cloak), w.For(belt) }, { "2@4400", "3@6000" }, "for the pick that finds such units less often")
    H.eq(w.Step(nil, true), 3, "the next wheel step, without a search: 3 of the 59s for the belt")
    H.eq(w.Step(nil, true), 0, "nothing more")
    H.eq(w.Prices(), "2@4400", "2 left, up to 44s")
    -- all 8 at a low price: bought at once
    w = Two()
    H.eq(w.Buy(4100, 10), 8, "at 41s all 8")
end)

H.test("shared price: units of the lower price that are gone do not keep the next price waiting", function()
    local w = Two()
    w.List(4000, 3, 5900, 8)
    -- the server has none of the 3: it asks the price of the next ones
    local what, qty = w.Step(5900)
    H.same({ what, qty }, { "refused quote", 3 }, "59s each for the 3 is above 44s: not bought")
    H.eq(w.Step(5900, true), 3, "the next wheel step buys at 59s, the belt's 3")
    H.eq(w.Prices(), "5@4400", "the cloak's wait")
    w.wait = 5 -- within the 20 s the refused quote is remembered (FRV-614)
    w.List(4000, 3, 5900, 5)
    H.eq(w.Step(nil, true), 0, "the AH still shows the 3 that are gone: not asked for again, and nothing at 59s")
    w.List(4000, 5, 5900, 5)
    H.eq(w.Step(nil, true), 2, "2 new ones at 40s: bought")
end)

H.test("shared price: a new plan hands the dear units to the other pick, the sniper buys none dearer for it", function()
    local w, cloak, belt = Two()
    H.eq(w.Buy(5900, 8), 3, "the belt's 3 at 59s")
    -- the next plan holds the 3 and gives them to its first pick: the cloak needs 2 more, the belt its 3
    local cloak2, belt2 = Craft(CLOAK, 2, 4400), Craft(BELT, 3, 6000)
    w.Plan(cloak2, belt2)
    H.eq(w.Prices(), "5@4400", "5 to buy as before, all up to 44s")
    H.eq(w.Buy(5900, 8), 0, "8 more at 59s: none")
    -- a purchase by hand, one of the plan's: the same
    w.FM.LogPurchase(THREAD, 1, 4000)
    w.FM.SnipeFollowShown(THREAD)
    H.eq(w.Prices(), "4@4400", "one less")
    -- the belt clicked: its 3 at its own price, as the plan shown says
    w.Click(belt2)
    H.same({ w.For(cloak2), w.For(belt2) }, { "1@4400", "3@6000" }, "the click is for the belt's price")
    H.eq(w.FM.SnipeItemState(THREAD).left, 4, "no unit more")
    H.eq(w.Buy(5900, 8), 3, "bought at 59s")
end)

H.test("shared price: a refused purchase gives its units back at their price, also after a new plan", function()
    for _, plan in ipairs({ false, true }) do
        local w, cloak, belt = Two()
        w.List(5900, 8)
        H.eq(w.Step(), 3, "confirmed for the belt")
        H.eq(w.Prices(), "5@4400", "counted")
        if plan then
            w.env.clock = w.env.clock + 1
            w.FM.trade = { picks = w.picks, pickAt = w.env.clock }
            w.FM.SnipeFollowPlan(w.picks, w.env.clock)
            H.eq(w.Prices(), "5@4400", "the plan counts them too")
        end
        w.env.FireEvent("COMMODITY_PURCHASE_FAILED")
        H.eq(w.Prices(), "5@4400 3@6000", "refused: back, the belt's at 60s")
        H.same({ w.For(cloak), w.For(belt) }, { "5@4400", "3@6000" }, "each pick its own")
        H.eq(w.Buy(5900, 8), 3, "and bought again")
        H.eq(w.Buy(5900, 8), 0, "once")
    end
end)

H.test("shared price: a refused purchase for picks of several prices goes back to each, also after a new plan", function()
    for _, plan in ipairs({ false, "plan", "hand" }) do
        for _, offer in ipairs({ 8, 6 }) do -- all of both picks' units, or the cloak's 5 and one of the belt's
            local w, cloak, belt = Two()
            w.List(4100, offer)
            H.eq(w.Step(), offer, "confirmed for both at 41s")
            H.eq(w.For(cloak), "0@4400", "the cloak's 5 among them")
            if plan == "plan" then
                w.env.clock = w.env.clock + 1
                w.FM.trade = { picks = w.picks, pickAt = w.env.clock }
                w.FM.SnipeFollowPlan(w.picks, w.env.clock)
            elseif plan == "hand" then
                w.FM.SnipeFollowShown(THREAD) -- (as after a purchase by hand)
            end
            w.env.FireEvent("COMMODITY_PURCHASE_FAILED")
            local what = offer .. " refused, " .. tostring(plan)
            H.eq(w.Prices(), "5@4400 3@6000", what)
            H.same({ w.For(cloak), w.For(belt) }, { "5@4400", "3@6000" }, what .. ": each pick its own")
            H.eq(w.Buy(5900, 8), 3, what .. ": the belt's are bought at 59s")
        end
    end
end)

H.test("shared price: an item removed and added again in the window has the price typed", function()
    for _, dearFirst in ipairs({ false, true }) do
        local w = Two(dearFirst)
        if not dearFirst then H.eq(w.Buy(5900, 8), 3, "the belt's 3 at 59s") end
        local shown, n = w.FM.SnipePrice(THREAD), 8
        w.FM.SnipeRemove(THREAD)
        H.eq(w.FM.SnipePrice(THREAD), shown, "the add row still offers the price it had")
        w.FM.SnipeSet(THREAD, shown, n)
        H.eq(w.Prices(), "8@" .. shown, "all 8 at the price in the box")
        H.eq(w.FM.SnipeTrace(THREAD), nil, "yours alone")
    end
end)

H.test("shared price: a pick's dynamic price is for its own units", function()
    local w = World()
    -- both up to 44s; the cloak earns just the plan's 10% there, the belt has room for the most, 1.5 times its "up to"
    local cloak = Craft(CLOAK, 5, 4400, { v = 5 * 4400 * 1.1, other = 0, div = 1, spend = 5 * 4400 })
    local belt = Craft(BELT, 3, 4400, { v = 100000, other = 0, div = 1, spend = 3 * 4400 })
    w.Plan(cloak, belt)
    w.Click(cloak)
    w.Click(belt)
    H.eq(w.Prices(), "5@4400 3@6600", "44s for the cloak's, 66s for the belt's")
    H.eq(w.Buy(6500, 8), 3, "at 65s the belt's")
end)

H.test("shared price: your part has the item's price, a price typed for the item is every unit's", function()
    local w = World()
    local cloak, belt = Craft(CLOAK, 5, 4400), Craft(BELT, 3, 6000)
    w.Plan(cloak, belt)
    w.FM.SnipeSet(THREAD, 3000, 10)
    w.Click(cloak)
    H.eq(w.Prices(), "10@3000 5@4400", "10 of yours up to 30s, the cloak's 5 up to 44s")
    H.eq(w.Buy(4400, 20), 5, "at 44s the cloak's")
    H.eq(w.Buy(3000, 20), 10, "at 30s yours")
    -- units without a pick (Add item to Picks..., Snipe materials...): yours at the price typed there
    w = Two()
    w.FM.SnipeFromPlan("Robe", { { key = THREAD, price = 5000, units = 4 } }, THREAD, "add", nil)
    H.eq(w.Prices(), "5@4400 4@5000 3@6000", "4 more up to 50s, the picks keep their prices")
    -- a price typed in the window, the number as it is: every unit's; the one shown is no new one
    H.eq(w.FM.SnipePrice(THREAD), 6000, "the window shows the highest")
    w.FM.SnipeSet(THREAD, 6000, 12)
    H.eq(w.Prices(), "5@4400 4@5000 3@6000", "Update without a change: as it was")
    w.FM.SnipeSet(THREAD, 5500, 12)
    H.eq(w.Prices(), "12@5500", "55s typed: for all 12")
    w.FM.SnipeSet(THREAD, 5500, 20)
    H.same({ w.Prices(), w.FM.SnipeTrace(THREAD) }, { "20@5500" }, "a new number is yours, the picks are forgotten")
    -- a price without units, as a watch's "Snipe at": every unit's too
    w = Two()
    w.FM.SnipeFromTable(THREAD, 4800, nil, nil, nil, true)
    H.eq(w.Prices(), "8@4800", "48s for all 8")
    -- a click on a pick after that: its price for its units
    H.eq(Has(w.Click(w.picks[2]), "no units added"), true, "only the price is new")
    H.eq(w.Prices(), "5@4800 3@6000", "the belt's again")
end)

H.test("shared price: one more pick looks at the offers held with its price, and the offer sounds once", function()
    for _, top in ipairs({ 6000, 4400 }) do
        local w = World()
        local cloak, belt = Craft(CLOAK, 5, 4400), Craft(BELT, 3, top)
        w.Plan(cloak, belt)
        w.Click(cloak)
        w.List(top == 6000 and 5900 or 4400, 20)
        H.eq((w.FM.SnipeItemState(THREAD).hit or {}).qty, top == 4400 and 5 or nil, "the cloak's 5 at 44s, none at 59s")
        w.FM.GetSettings().snipeOfferSound = true
        w.FM.GetSettings().snipeOfferGap = 0
        local sounds = 0
        w.FM.PlaySoundKey = function() sounds = sounds + 1 end
        w.Click(belt)
        H.eq(w.FM.SnipeItemState(THREAD).hit.qty, top == 6000 and 3 or 8, "found without a search")
        H.eq(sounds, 1, "one sound")
    end
end)

H.test("shared price: an entry saved without a price has the item's", function()
    local w = Two()
    local saved = w.FM.SnipeSaved(THREAD)
    for _, t in pairs(saved.picks) do t.p = nil end
    saved.asked = nil -- as an older version saved it
    H.eq(w.Prices(), "8@6000", "all at the item's price, as that version bought them")
    w.Click(w.picks[1])
    H.eq(w.Prices(), "5@4400 3@6000", "a click sets a pick's own, the other keeps the item's")
end)

H.test("shared price: the chat line and the window's state say how many units each price is for", function()
    local w = Two()
    H.eq(Has(w.said, "8 Rune Thread up to 44s 0c for 5 and 60s 0c for 3 (3 added) for Belt"), true, "the click's chat line: " .. tostring(w.said))
    local state = w.FM.SnipeItemState(THREAD)
    H.eq(state.price, 6000, "the most a unit may cost")
    H.same(state.prices, { { p = 4400, n = 5 }, { p = 6000, n = 3 } }, "the prices with their units")
    w.Buy(5900, 8)
    H.same(w.FM.SnipeItemState(THREAD).prices, { { p = 4400, n = 5 } }, "the belt's bought: one price again")
end)
