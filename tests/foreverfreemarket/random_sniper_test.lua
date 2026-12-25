-- Random sniper sessions (FRV-930): plans, Shift+clicks on their picks, purchases confirmed, bought and refused, removals and
-- purchases by hand in any order, through the real click (ui/table/Tooltips.lua), purchase log and scan/Sniper.lua. After every
-- step the sniper never has more of the material left to buy than the picks of the plan shown need, and exactly that much once
-- every pick was clicked. Found FRV-928 in the bug hunt of FRV-859. Every seed is the same run on every machine; a failure
-- names its seed and steps. More seeds: RANDOM_RUNS=400 RANDOM_FIRST=1 lua5.1 tests/run.lua tests/foreverfreemarket/random_sniper_test.lua
-- The same with a price of its own for each pick (FRV-927): whatever plans, clicks, purchases and refusals come in between, no
-- more units are bought above a pick's price than clicks asked for at higher ones

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE, "scan/SearchQueue.lua", "scan/Sniper.lua" }
local THREAD = "14341"
local PICKS = { "15087", "15066", "15064" }
local RUNS, FIRST = tonumber(os.getenv("RANDOM_RUNS")), tonumber(os.getenv("RANDOM_FIRST")) or 1
local STEPS = 30

-- Runs beyond the first ones that found something: the ticket of an open bug leaves its run out. Its fix sets true here: from
-- then on the run goes with the others
local FOUND = { [37] = true, [408] = true } -- (both FRV-928)

-- A generator of its own: math.random differs between machines
local state = 1
local function Rand(n)
    state = (state * 1103515245 + 12345) % 2147483648
    return math.floor(state / 65536) % n + 1
end

-- tops = the price each pick buys the thread up to (nil: 44s for all three)
local function World(tops)
    tops = tops or { 4400, 4400, 4400 }
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = 1795100000
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.InCombatLockdown = function() return false end
    env.IsShiftKeyDown = function() return true end
    env.SetOverrideBindingClick, env.ClearOverrideBindings = function() end, function() end
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    env.GetMoney = function() return 1000000000 end
    env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    FM.ShowPriceGraph, FM.TrackTarget = function() end, function() return nil end
    FM.IsFavorite, FM.IsExcluded = function() return false end, function() return false end
    FM.R().names[THREAD] = "Rune Thread"
    for i, key in ipairs(PICKS) do FM.R().names[key] = "Pick " .. i end
    local ah = { results = {}, started = {} }
    ah.GetNumCommoditySearchResults = function(id) return #(ah.results[id] or {}) end
    ah.GetCommoditySearchResultInfo = function(id, i) return ah.results[id][i] end
    ah.StartCommoditiesPurchase = function(_, qty) ah.started[#ah.started + 1] = qty end
    ah.ConfirmCommoditiesPurchase, ah.CancelCommoditiesPurchase = function() end, function() end
    env.C_AuctionHouse = ah
    FM.ahOpen, FM.snipeWindowShown = true, true
    FM.SnipeStart()

    local w = { clicked = {} }
    -- a new plan whose three picks buy 0 to 8 units each; a pick you acted on is accepted (FRV-626) and stays as it was
    function w.Plan()
        env.clock = env.clock + 60
        local picks, text = {}, {}
        for i, key in ipairs(PICKS) do
            local n = Rand(9) - 1
            text[i] = n
            if w.picks and FM.FrozenPickEntry(key) then
                picks[i] = w.picks[i]
            else
                picks[i] = { key = key, kind = "craft", planAt = env.clock, buys = {}, purchases = {}, mainKey = n > 0 and THREAD or nil }
                if n > 0 then
                    picks[i].buys[1] = { key = THREAD, ah = n, top = tops[i] }
                    picks[i].purchases[1] = { key = THREAD, ah = n, top = tops[i] }
                end
            end
        end
        FM.trade = { picks = picks, pickAt = env.clock }
        FM.SnipeFollowPlan(picks, env.clock)
        w.picks, w.clicked = picks, {}
        return "plan " .. table.concat(text, ",")
    end
    function w.Click()
        local i = Rand(3)
        FM.TableRowClick({ row = w.picks[i] }, "LeftButton")
        w.clicked[i] = true
        return "click " .. i
    end
    -- units offered under the limit: the sniper's purchase of them, confirmed and waiting for the server's answer
    function w.Offer(unit)
        local qty, id, before = Rand(6), tonumber(THREAD), #ah.started
        unit = unit or 4000
        env.clock = env.clock + 11
        ah.results[id] = { { unitPrice = unit, quantity = qty, numOwnerItems = 0 } }
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        FM.SnipeBuyClick()
        ah.results[id] = {}
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        local asked = #ah.started > before and ah.started[#ah.started] or 0
        if asked > 0 then
            env.FireEvent("COMMODITY_PRICE_UPDATED", unit, unit * asked)
            w.flight = asked
        end
        return "offer " .. qty .. ", confirmed " .. asked
    end
    -- the units still to buy for a pick (i) or, with a price, for every pick that pays at least that
    function w.For(i, price)
        local n = 0
        for _, t in ipairs(FM.IsSniped(THREAD) and FM.SnipeTrace(THREAD) or {}) do
            if t.pick == PICKS[i] or price and t.price >= price then n = n + t.left end
        end
        return n
    end
    function w.Answer(ok)
        env.FireEvent(ok and "COMMODITY_PURCHASE_SUCCEEDED" or "COMMODITY_PURCHASE_FAILED")
        w.flight = nil
        return ok and "bought" or "refused"
    end
    -- bought by hand in another window: the purchase log, then the traced picks follow (trade/Cost.lua)
    function w.Hand()
        local qty = Rand(4)
        env.clock = env.clock + 7
        FM.LogPurchase(THREAD, qty, qty * 4000)
        FM.SnipeFollowShown(THREAD)
        return "by hand " .. qty
    end
    function w.Remove()
        FM.SnipeRemove(THREAD)
        w.clicked = {}
        return "remove"
    end
    function w.Left() return FM.IsSniped(THREAD) and (FM.SnipeItemState(THREAD).left or -1) or 0 end
    function w.Need()
        local n = 0
        for _, p in ipairs(w.picks) do
            for _, b in ipairs(FM.PickBuysLeft(p)) do
                if b.key == THREAD then n = n + (b.ah or 0) end
            end
        end
        return n
    end
    return w
end

H.test("random clicks and purchases: the sniper never has more left to buy than the plan's picks need", function()
    local problems, everyClicked, bought, refused, byHand = {}, 0, 0, 0, 0
    local last = FIRST + (RUNS or 20) - 1
    for seed = FIRST, RUNS and last or 408 do
        if RUNS or seed <= last or FOUND[seed] == true then
            state = seed * 7919
            local w = World()
            local log = { w.Plan() }
            for step = 1, STEPS do
                local kind, what = Rand(10), nil
                if w.flight then
                    -- the purchase gets its answer, or a click or a plan comes first
                    what = kind <= 4 and w.Answer(true) or kind <= 7 and w.Answer(false) or kind <= 9 and w.Click() or w.Plan()
                else
                    what = kind <= 4 and w.Click() or kind == 5 and w.Hand() or kind <= 7 and w.Offer() or kind <= 9 and w.Plan() or w.Remove()
                end
                if what == "bought" then bought = bought + 1 elseif what == "refused" then refused = refused + 1 end
                if what:find("^by hand") then byHand = byHand + 1 end
                local left, need = w.Left(), w.Need()
                log[#log + 1] = string.format("%s: left %d, need %d", what, left, need)
                local every = w.clicked[1] and w.clicked[2] and w.clicked[3]
                if every then everyClicked = everyClicked + 1 end
                if left > 0 and left > need or every and left ~= need and not (left <= 0 and need == 0) then
                    problems[#problems + 1] = string.format("seed %d, step %d: %s", seed, step, table.concat(log, " | "))
                    break
                end
            end
        end
    end
    H.eq(table.concat(problems, "\n"), "", "runs in which the sniper has not what the picks need")
    -- a sniper that never buys proves nothing
    if RUNS then return end
    H.eq(everyClicked > 0, true, "some runs clicked every pick")
    H.eq(bought > 0 and refused > 0 and byHand > 0, true, "purchases confirmed and bought, refused, by hand: " .. bought .. ", " .. refused .. ", " .. byHand)
end)

H.test("random clicks and purchases: with a price per pick no more is bought above one than clicks asked for there", function()
    local TOPS = { 4000, 6000, 5000 } -- the first pick of the plan, which gets what you bought first, pays the least
    local problems, bought, dear = {}, 0, 0
    local seeds = {}
    for seed = FIRST, FIRST + (RUNS or 20) - 1 do seeds[#seeds + 1] = seed end
    -- further ones: a follow that does not mind the prices, a price's units counted twice
    for _, seed in ipairs(RUNS and {} or { 33, 35, 49, 464 }) do seeds[#seeds + 1] = seed end
    for _, seed in ipairs(seeds) do
        state = seed * 7919
        local w = World(TOPS)
        local log = { w.Plan() }
        local asked = { 0, 0, 0 } -- [pick] = the units clicks asked for at its price, less those bought there
        local flight
        local function Take(units, unit) -- off the picks that pay the unit price, the lowest one first
            for _, i in ipairs({ 1, 3, 2 }) do
                local n = TOPS[i] >= unit and math.min(units, asked[i]) or 0
                asked[i], units = asked[i] - n, units - n
                if n > 0 then flight[#flight + 1] = { i, n } end
            end
            return units
        end
        for step = 1, STEPS do
            local kind, what = Rand(10), nil
            if w.flight and kind <= 7 then
                what = w.Answer(kind <= 4)
                if what == "refused" then
                    for _, f in ipairs(flight) do asked[f[1]] = asked[f[1]] + f[2] end
                end
            elseif kind <= 3 or w.flight and kind <= 8 then
                local had = { w.For(1), w.For(2), w.For(3) }
                what = w.Click()
                local i = tonumber(what:match("%d"))
                asked[i] = asked[i] + math.max(0, w.For(i) - had[i])
            elseif kind == 4 then
                what = w.Hand()
            elseif kind <= 7 then
                local unit = 900 + 1000 * (2 + Rand(3)) -- 39s, 49s or 59s
                what = w.Offer(unit)
                if w.flight then
                    flight, bought, dear = {}, bought + 1, dear + (unit > 4000 and 1 or 0)
                    if Take(w.flight, unit) > 0 then what = what .. " TOO MANY" end
                end
                what = what .. " at " .. unit
            elseif kind <= 9 then
                what = w.Plan()
            else
                what, asked = w.Remove(), { 0, 0, 0 }
            end
            local left, need = w.Left(), w.Need()
            log[#log + 1] = string.format("%s: left %d (%d %d %d), need %d, asked %d %d %d", what, left, w.For(1), w.For(2), w.For(3),
                need, asked[1], asked[2], asked[3])
            local fine = left <= need and not what:find("TOO MANY")
            for _, unit in ipairs({ 4001, 5001 }) do
                local n = 0
                for i = 1, 3 do n = n + (TOPS[i] >= unit and asked[i] or 0) end
                fine = fine and w.For(nil, unit) <= n
            end
            if not fine then
                problems[#problems + 1] = string.format("seed %d, step %d: %s", seed, step, table.concat(log, " | "))
                break
            end
        end
    end
    H.eq(table.concat(problems, "\n"), "", "runs in which it buys more at a price than was asked for")
    H.eq(bought > 0 and dear > 0, true, "purchases, above the lowest price: " .. bought .. ", " .. dear)
end)
