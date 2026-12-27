-- The sniper at the test Auction House (tests/lib/test_ah.lua), for the tests that load the sniper's files alone (FRV-1043).
--
--   local w = Sn.World(files, options)    the files at an open AH with the sniper running; options: AH.With's, and
--                                         start = false: the test starts it itself, units = true: "Require max units in
--                                         sniper" stays on, before(w): after the saved data is there, before the sniper starts
--   w.Offer(id, unit, qty)                others list exactly these units, somebody searches the item and the list arrives;
--   w.Offers(id, { { unit, qty }, ... })  the same with several prices
--   w.Step(key)                           one wheel step (or the row's Buy button): the units it starts to buy, 0 for none;
--                                         w.Step(key, click): the click is this function's, FM.SnipeBuyRow for example
--   w.Quoted(total)                       ... the server's price for them arrives: total copper for all (nil: what the AH
--                                         lists); whether the sniper confirmed it
--   w.Answered(ok)                        ... and the end of a confirmed purchase: true they are yours, false they were gone
--   w.Buy(total)                          the three together: the units bought
--   w.Started(), w.Confirmed()            { { id, qty }, ... } of every StartCommoditiesPurchase / ConfirmCommoditiesPurchase
--   w.bought                              = w.server.bought, what the server sold you
--   w.Searches(on)                        the sniper searches by itself, as in the game; off until then (options.searches):
--                                         the 100 searches of the minute are used up, so the test decides what it sees

local AH = require("test_ah")

local Sn = {}

function Sn.World(files, options)
    local o = {}
    for k, v in pairs({ money = 1000000 }) do o[k] = v end
    for k, v in pairs(options or {}) do o[k] = v end
    local w = AH.With(files, o)
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    -- the rules before FRV-506 (an item without a number buys what the budget allows) hold with "Require max units in
    -- sniper" off; the requirement's own tests keep it on
    if not o.units then FM.GetSettings().snipeRequireUnits = false end
    -- a fixed time to the daily reset: without it the budget ends at the machine's own midnight (FRV-619)
    env.C_DateAndTime = { GetSecondsUntilDailyReset = function() return 12 * 3600 end }
    env.SetOverrideBindingClick, env.ClearOverrideBindings = function() end, function() end
    env.IsShiftKeyDown = function() return false end
    local Allowed = FM.SearchAllowed
    function w.Searches(on) FM.SearchAllowed = on and Allowed or function() return false end end
    w.Searches(o.searches)
    if o.before then o.before(w) end
    if FM.HookAHTraffic then FM.HookAHTraffic() end
    w.open = true
    FM.ahOpen, FM.snipeWindowShown = true, true
    if o.start ~= false then FM.SnipeStart() end

    local function Pairs(name)
        local out = {}
        for i, call in ipairs(w.Calls(name)) do out[i] = { call.args[1], call.args[2] } end
        return out
    end
    function w.Started() return Pairs("StartCommoditiesPurchase") end
    function w.Confirmed() return Pairs("ConfirmCommoditiesPurchase") end
    w.bought = w.server.bought

    function w.Offers(id, rows)
        w.List(id, rows)
        return w.Search(id)
    end
    function w.Offer(id, unit, qty) return w.Offers(id, { { unit, qty } }) end

    -- The call of the click on its way: { id, qty }, nil without one
    local asked
    function w.Step(key, click)
        local before = #w.Calls("StartCommoditiesPurchase")
        w.inClick = true
        local Click = click or FM.SnipeBuyClick
        Click(key)
        w.inClick = nil
        local calls = w.Calls("StartCommoditiesPurchase")
        asked = #calls > before and { calls[#calls].args[1], calls[#calls].args[2] } or nil
        return asked and asked[2] or 0
    end
    function w.Quoted(total)
        local before = #w.Calls("ConfirmCommoditiesPurchase")
        if total then w.Costs(asked[1], asked[2], total) end
        local quotes = (w.fired.COMMODITY_PRICE_UPDATED or 0) + (w.fired.COMMODITY_PRICE_UNAVAILABLE or 0)
        w.Until(function() return (w.fired.COMMODITY_PRICE_UPDATED or 0) + (w.fired.COMMODITY_PRICE_UNAVAILABLE or 0) > quotes end, 10)
        return #w.Calls("ConfirmCommoditiesPurchase") > before
    end
    function w.Answered(ok)
        if not ok then w.List(asked[1], {}) end -- (somebody was faster)
        local event = ok and "COMMODITY_PURCHASE_SUCCEEDED" or "COMMODITY_PURCHASE_FAILED"
        local before = w.fired[event] or 0
        local came = w.Until(function() return (w.fired[event] or 0) > before end, 10)
        w.Settle()
        return came
    end
    function w.Buy(total)
        local qty = w.Step()
        if qty == 0 or not w.Quoted(total) or not w.Answered(true) then return 0 end
        return qty
    end
    return w
end

return Sn
