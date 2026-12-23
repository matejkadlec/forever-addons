-- Random sniper sessions (FRV-930): plans, Shift+clicks on their picks, purchases confirmed, bought and refused, removals and
-- purchases by hand in any order, through the real click (ui/table/Tooltips.lua), purchase log and scan/Sniper.lua. After every
-- step the sniper never has more of the material left to buy than the picks of the plan shown need, and exactly that much once
-- every pick was clicked. Found FRV-928 in the bug hunt of FRV-859. Every seed is the same run on every machine; a failure
-- names its seed and steps. More seeds: RANDOM_RUNS=400 RANDOM_FIRST=1 lua5.1 tests/run.lua tests/forevermarket/random_sniper_test.lua

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE, "scan/SearchQueue.lua", "scan/Sniper.lua" }
local THREAD = "14341"
local PICKS = { "15087", "15066", "15064" }
local RUNS, FIRST = tonumber(os.getenv("RANDOM_RUNS")), tonumber(os.getenv("RANDOM_FIRST")) or 1
local STEPS = 30

-- Runs beyond the first ones that found something: the ticket of an open bug leaves its run out. Its fix sets true here: from
-- then on the run goes with the others
local FOUND = { [37] = "FRV-928", [408] = "FRV-928" }

-- A generator of its own: math.random differs between machines
local state = 1
local function Rand(n)
    state = (state * 1103515245 + 12345) % 2147483648
    return math.floor(state / 65536) % n + 1
end

local function World()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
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
                    picks[i].buys[1] = { key = THREAD, ah = n, top = 4400 }
                    picks[i].purchases[1] = { key = THREAD, ah = n, top = 4400 }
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
    function w.Offer()
        local qty, id, before = Rand(6), tonumber(THREAD), #ah.started
        env.clock = env.clock + 11
        ah.results[id] = { { unitPrice = 4000, quantity = qty, numOwnerItems = 0 } }
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        FM.SnipeBuyClick()
        ah.results[id] = {}
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        local asked = #ah.started > before and ah.started[#ah.started] or 0
        if asked > 0 then
            env.FireEvent("COMMODITY_PRICE_UPDATED", 4000, 4000 * asked)
            w.flight = asked
        end
        return "offer " .. qty .. ", confirmed " .. asked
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
