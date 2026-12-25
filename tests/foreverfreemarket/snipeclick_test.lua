-- ForeverFreeMarket ui/table/Tooltips.lua (SnipeTargets, ClickUnits), trade/Picks.lua (FM.PickBuysLeft) and scan/Sniper.lua
-- together: what a Shift+click on a pick gives the sniper (FRV-608), with the real purchase log (trade/Cost.lua).
-- Rules:
--   * after a click on a pick the sniper still buys, for the picks of the plan it buys the item for, what those picks
--     still have to buy by the plan shown: what is short is added and the chat line says how many, whatever the sniper
--     held before (a done row of an older plan, an amount you raised, a click while a plan was being made)
--   * "Already sniping ..., nothing added", the hint "already sniped for this plan" and the menu's "Already added to the
--     sniper" only while nothing of the pick is short; the hint and the pick's tooltip name what is
--   * picks clicked one after another in one frame, also with purchases in between and in any order: every purchase is in
--     the list and what is bought in the end is exactly what the plan needs
--   * a purchase the sniper confirmed and the server has not answered counts as bought: a click does not add its units
--     again; when it fails they are back, also for picks the click changed meanwhile, and Bought now, Bought today and
--     the purchase log stay as before it
--   * a purchase that fails after a new plan ended while it waited gives its units back to its pick too (FRV-928): the plan
--     counted them as bought and asked nothing for the pick, which stays in the sniper at 0 until the answer; a pick the
--     plan shown needs none for gets none, and one whose purchase went through changes nothing
--   * a refused purchase leaves no hit until the next search answers: the results the client holds still list its units;
--     the other items' hits stay
--   * a smaller offer counts only its units; a purchase of another character or by hand never raises Bought now
--   * an amount you raise and a new plan never raise the sniper's units by themselves, the click does
--   * a click accepts the pick (FRV-626): it takes the purchases from then on first, in the order the picks were clicked;
--     a flip tops up like a craft and shares them the same way, a craft out of scope comes after the flip
--   * purchases bought in full since the plan are named in the pick's chat line, as the click leaves them out
--   * an item removed from the list gets a pick's units as a new one, not the number it had
-- The plans are made by hand here (pickamount_test.lua has the plan's own picks, snipetrace_test.lua the sniper alone).

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE, "scan/SearchQueue.lua", "scan/Sniper.lua" }
local THREAD, HIDE = "14341", "15407" -- Rune Thread, Cured Rugged Hide: materials
local PANTS, BREAST, HARNESS = "15087", "15066", "15064" -- the picks

local function Has(text, part)
    return type(text) == "string" and text:find(part, 1, true) ~= nil
end

-- A craft pick of the plan made at `at`: needs = { { material, units }, ... }, all from the AH up to 44s
local function Craft(key, at, needs)
    local pick = { key = key, kind = "craft", planAt = at, buys = {}, purchases = {}, mainKey = needs[1] and needs[1][1] }
    for i, n in ipairs(needs) do
        pick.buys[i] = { key = n[1], ah = n[2], top = 4400 }
        pick.purchases[i] = { key = n[1], ah = n[2], top = 4400 }
    end
    return pick
end

-- The Picks tab at the AH with the real sniper; w has what the tests do with them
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
    FM.ShowPriceGraph, FM.IsFavorite, FM.IsExcluded, FM.TrackTarget = function() end, function() return false end,
        function() return false end, function() return nil end
    local names = { [THREAD] = "Rune Thread", [HIDE] = "Cured Rugged Hide", [PANTS] = "Wicked Leather Pants",
        [BREAST] = "Volcanic Breastplate", [HARNESS] = "Warbear Harness" }
    for key, name in pairs(names) do FM.R().names[key] = name end
    local ah = { results = {}, started = {} }
    ah.GetNumCommoditySearchResults = function(id) return #(ah.results[id] or {}) end
    ah.GetCommoditySearchResultInfo = function(id, i) return ah.results[id][i] end
    ah.StartCommoditiesPurchase = function(id, qty) ah.started[#ah.started + 1] = qty end
    ah.ConfirmCommoditiesPurchase = function() end
    ah.CancelCommoditiesPurchase = function() end
    env.C_AuctionHouse = ah
    FM.ahOpen, FM.snipeWindowShown = true, true
    FM.SnipeStart()
    local w = { FM = FM, env = env, ah = ah }
    -- A new plan: the sniper follows it, as after every plan
    function w.Plan(picks)
        env.clock = env.clock + 60
        for _, p in ipairs(picks) do
            if p.kind == "craft" then p.planAt = env.clock else p.buysAt = env.clock end
        end
        FM.trade = { picks = picks, pickAt = env.clock }
        FM.SnipeFollowPlan(picks, env.clock)
        return picks
    end
    -- Shift+click on a pick; returns its chat line
    function w.Click(pick)
        env.IsShiftKeyDown = function() return true end
        env.printed = {}
        FM.TableRowClick({ row = pick }, "LeftButton")
        H.eq(#env.printed, 1, "one chat line for a click")
        return env.printed[1]
    end
    -- One wheel step on an offer of qty units, its purchase confirmed and not answered; returns the units, 0 for none.
    -- keep: no search answered since, so the results the client holds still show the offer
    function w.Confirm(key, qty, keep)
        local id, before = tonumber(key), #ah.started
        env.clock = env.clock + 11 -- past the units the purchase before took (FRV-613): these are newly listed
        ah.results[id] = { { unitPrice = 4000, quantity = qty, numOwnerItems = 0 } }
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        FM.SnipeBuyClick()
        if not keep then
            ah.results[id] = {}
            env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        end
        if #ah.started == before then return 0 end
        local asked = ah.started[#ah.started]
        env.FireEvent("COMMODITY_PRICE_UPDATED", 4000, 4000 * asked)
        return asked
    end
    function w.Answer(ok)
        env.FireEvent(ok and "COMMODITY_PURCHASE_SUCCEEDED" or "COMMODITY_PURCHASE_FAILED")
    end
    function w.Buy(key, qty)
        local n = w.Confirm(key, qty)
        if n > 0 then w.Answer(true) end
        return n
    end
    -- { Bought now, max units, left to buy }, nil when the item is not in the list
    function w.State(key)
        if not FM.IsSniped(key) then return nil end
        local state = FM.SnipeItemState(key)
        return { state.got, state.n, state.left }
    end
    -- The row menu's "Add plan to sniper"
    function w.Menu(row)
        local entry
        env.MenuUtil = { CreateContextMenu = function(owner, generate)
            local root = { CreateTitle = function() end }
            function root:CreateButton(label, fn)
                local e = { fn = fn, enabled = true }
                function e:SetEnabled(on) self.enabled = on end
                function e:SetTooltip(text) self.tooltip = text end
                if Has(label, "Add plan to sniper") then entry = e end
                return e
            end
            generate(owner, root)
        end }
        env.IsShiftKeyDown = function() return false end
        FM.TableRowClick({ row = row }, "RightButton")
        return entry
    end
    -- The row's hint of a Shift+click
    function w.Hint(row)
        local hint
        env.GameTooltip = setmetatable({ AddLine = function(_, text)
            if Has(text, "Shift+LMB") and not hint then hint = text end
        end }, { __index = function() return function() end end })
        FM.TableRowHints(row)
        return hint
    end
    return w
end

H.test("snipe click: a done row of an older plan, the evening's three picks need 2, 2 and 5 more: 9 left, 4 / 13", function()
    local w = World()
    local morning = w.Plan({ Craft(HARNESS, 0, { { THREAD, 4 } }) })
    w.Click(morning[1])
    H.eq(w.Buy(THREAD, 10), 4, "the 4 bought in the morning")
    H.same(w.State(THREAD), { 4, 4, 0 }, "done")
    w.env.clock = w.env.clock + 36000
    local picks = w.Plan({ Craft(PANTS, 0, { { THREAD, 2 } }), Craft(BREAST, 0, { { THREAD, 2 } }), Craft(HARNESS, 0, { { THREAD, 5 } }) })
    H.same(w.State(THREAD), { 4, 4, 0 }, "the new plan alone buys nothing you did not click for")
    local lines = {}
    for i, p in ipairs(picks) do lines[i] = w.Click(p) end
    H.same(w.State(THREAD), { 4, 13, 9 }, "9 left to buy, 4 / 13")
    H.eq(Has(lines[3], "(4 / 13 bought, 5 added)"), true, "the third click's line: " .. lines[3])
    for i, line in ipairs(lines) do H.eq(Has(line, "Already sniping"), false, i .. ": " .. line) end
    -- again: nothing is short now
    for _, p in ipairs(picks) do H.eq(Has(w.Click(p), "nothing added"), true, "a second click adds nothing") end
    H.same(w.State(THREAD), { 4, 13, 9 }, "still 9 left")
end)

H.test("snipe click: \"already added\" in the hint, the menu and the chat only while nothing of the pick is short", function()
    local w = World()
    w.Click(w.Plan({ Craft(HARNESS, 0, { { THREAD, 4 }, { HIDE, 6 } }) })[1])
    w.Buy(THREAD, 10)
    local pick = w.Plan({ Craft(HARNESS, 0, { { THREAD, 5 }, { HIDE, 6 } }) })[1]
    -- the thread is done at 4 / 4 and short of 5, the hide is all there
    H.same({ w.State(THREAD), w.State(HIDE) }, { { 4, 4, 0 }, { 0, 6, 6 } }, "the follow leaves the thread short")
    H.eq(Has(w.Hint(pick), "add plan to sniper (adds 5 Rune Thread)"), true, "the hint names what is short: " .. tostring(w.Hint(pick)))
    local entry = w.Menu(pick)
    H.eq(entry.enabled, true, "the menu offers it")
    entry.fn()
    H.same({ w.State(THREAD), w.State(HIDE) }, { { 4, 9, 5 }, { 0, 6, 6 } }, "the entry added the 5 and no hide")
    H.eq(Has(w.Hint(pick), "already sniped for this plan"), true, "nothing short: " .. tostring(w.Hint(pick)))
    H.eq(w.Menu(pick).enabled, false, "the menu: already added")
    H.eq(Has(w.Click(pick), "Already sniping 2 items for Warbear Harness with this plan, nothing added"), true, "the chat line")
    -- a purchase of the pick taken out of the list (X) is short again, whatever the plan's time says
    w.FM.SnipeRemove(HIDE)
    H.eq(w.Menu(pick).enabled, true, "the menu offers it again")
    w.Click(pick)
    H.same({ w.State(THREAD), w.State(HIDE) }, { { 4, 9, 5 }, { 0, 6, 6 } }, "the hide is back with its 6, the thread as it was")
end)

H.test("snipe click: the menu's entry adds what is short when you click it, not when the menu opened", function()
    local w = World()
    local picks = w.Plan({ Craft(PANTS, 0, { { THREAD, 6 } }) })
    w.Click(picks[1])
    w.FM.SnipeClear()
    local entry = w.Menu(picks[1])
    w.FM.LogPurchase(THREAD, 4, 16000) -- bought by hand while the menu is open
    entry.fn()
    H.same(w.State(THREAD), { 0, 2, 2 }, "2 still to buy, not the 6 of the moment the menu opened")
    w.FM.SnipeClear()
    entry = w.Menu(picks[1])
    w.FM.LogPurchase(THREAD, 2, 8000)
    w.env.printed = {}
    entry.fn()
    H.eq(w.State(THREAD), nil, "all bought meanwhile: nothing added")
    H.eq(Has(w.env.printed[1], "Nothing left to buy at the AH for Wicked Leather Pants"), true, tostring(w.env.printed[1]))
end)

H.test("snipe click: an amount raised from 2 to 5 waits for the click, which adds 3", function()
    local w = World()
    local picks = w.Plan({ Craft(HARNESS, 0, { { THREAD, 2 } }) })
    w.Click(picks[1])
    -- the plan made again around the amount keeps its time (trade/Calc.lua): the sniper follows within it
    local raised = Craft(HARNESS, picks[1].planAt, { { THREAD, 5 } })
    w.FM.trade.picks = { raised }
    w.FM.SnipeFollowPlan({ { key = HARNESS, buys = w.FM.PickBuysLeft(raised) } }, w.FM.trade.pickAt, true)
    H.same(w.State(THREAD), { 0, 2, 2 }, "the follow leaves it at 2")
    H.eq(Has(w.Click(raised), "3 added"), true, "the click says 3")
    H.same(w.State(THREAD), { 0, 5, 5 }, "5 to buy")
end)

H.test("snipe click: a click while a plan is being made, then the new plan buys more, less or none of it", function()
    local function Case(units)
        local w = World()
        local old = w.Plan({ Craft(PANTS, 0, { { THREAD, 4 }, { HIDE, 3 } }) })
        w.Click(old[1]) -- the pass runs already, the table still shows the old plan
        local needs = { { HIDE, 3 } }
        if units then needs[2] = { THREAD, units } end
        local new = w.Plan({ Craft(PANTS, 0, needs) })
        local line = w.Click(new[1])
        H.same(w.State(HIDE), { 0, 3, 3 }, "the hide as the plan needs it")
        return w.State(THREAD), line
    end
    local state, line = Case(6)
    H.same(state, { 0, 6, 6 }, "more: the 2 it lacked are added")
    H.eq(Has(line, "2 added"), true, line)
    state, line = Case(1)
    H.same(state, { 0, 1, 1 }, "less: the new plan's 1")
    H.eq(Has(line, "nothing added"), true, line)
    state, line = Case(nil)
    H.eq(state, nil, "none: the follow took it out and the click does not bring it back")
    H.eq(Has(line, "nothing added"), true, line)
end)

H.test("snipe click: the second pick sent and bought first, then the first one: never more than both need", function()
    local w = World()
    local picks = w.Plan({ Craft(PANTS, 0, { { THREAD, 3 } }), Craft(BREAST, 0, { { THREAD, 4 } }) })
    w.Click(picks[2])
    H.eq(w.Buy(THREAD, 10), 4, "bought for the second pick, the one clicked (FRV-626)")
    H.same({ w.FM.PickBuysLeft(picks[1])[1].ah, w.FM.PickBuysLeft(picks[2])[1].ah }, { 3, 0 }, "the steps lines")
    w.Click(picks[1])
    H.same(w.State(THREAD), { 4, 7, 3 }, "3 left: 7 in all")
    w.Click(picks[2])
    w.Click(picks[1])
    H.same(w.State(THREAD), { 4, 7, 3 }, "nothing more from either")
    H.eq(w.Buy(THREAD, 10), 3, "the rest")
    H.eq(Has(w.Click(picks[1]), "Nothing left to buy at the AH"), true, "all bought")
    H.same(w.State(THREAD), { 7, 7, 0 }, "7 bought, what the two need")
end)

-- The same number on every machine (Lua's own generator is the C library's)
local function Random(seed)
    return function(n)
        seed = (seed * 16807) % 2147483647
        return seed % n + 1
    end
end

H.test("snipe click: picks clicked in any order with purchases in between buy exactly what the plan needs", function()
    for seed = 1, 60 do
        local R = Random(seed * 7919)
        local w = World()
        local need = { [THREAD] = 0, [HIDE] = 0 }
        local picks = {}
        for i = 1, 2 + R(3) do
            local needs = {}
            for _, key in ipairs({ THREAD, HIDE }) do
                if R(4) > 1 or not needs[1] and key == HIDE then
                    needs[#needs + 1] = { key, R(9) }
                    need[key] = need[key] + needs[#needs][2]
                end
            end
            picks[i] = Craft(tostring(100 + i), 0, needs)
        end
        w.Plan(picks)
        -- every pick clicked once in a random order and some twice, a purchase or a failed one between
        local order = {}
        for i = 1, #picks do table.insert(order, R(#order + 1), i) end
        for _ = 1, R(4) do order[#order + 1] = R(#picks) end
        for _, i in ipairs(order) do
            w.Click(picks[i])
            local key = R(2) == 1 and THREAD or HIDE
            if R(3) > 1 and w.FM.IsSniped(key) and w.Confirm(key, R(6)) > 0 then w.Answer(R(4) > 1) end
        end
        for key, units in pairs(need) do
            local bought = w.FM.BoughtSince(key, w.FM.trade.pickAt)
            if units > 0 then
                H.eq((w.State(key) or {})[3], units - bought, "plan " .. seed .. ": left to buy of " .. key)
                for _ = 1, 40 do
                    if w.Buy(key, R(6)) == 0 then break end
                end
            end
            H.eq(w.FM.BoughtSince(key, w.FM.trade.pickAt), units, "plan " .. seed .. ": bought in all of " .. key)
        end
    end
end)

H.test("snipe click: units of a purchase that waits for its answer are not added again, a failure gives them back", function()
    local w = World()
    local picks = w.Plan({ Craft(PANTS, 0, { { THREAD, 6 } }), Craft(BREAST, 0, { { THREAD, 5 } }) })
    w.Click(picks[1])
    H.eq(w.Confirm(THREAD, 6), 6, "confirmed, no answer yet")
    H.eq(w.FM.SnipeInFlight(THREAD), 6, "6 on their way")
    H.eq(Has(w.Click(picks[1]), "Nothing left to buy"), true, "the first pick has all it needs")
    H.same(w.State(THREAD), { 6, 6, 0 }, "6 / 6")
    w.Click(picks[2])
    H.same(w.State(THREAD), { 6, 11, 5 }, "the second pick's 5 are added")
    local today = w.FM.SnipeBudgetInfo().units
    H.eq(today[THREAD], 6, "Bought today counts it from its confirm")
    w.Answer(false)
    H.same(w.State(THREAD), { 0, 11, 11 }, "failed: Bought now 0 again, both picks' units to buy")
    H.eq(w.FM.SnipeBudgetInfo().units[THREAD] or 0, 0, "Bought today as before it")
    H.eq(w.FM.BoughtSince(THREAD, 0), 0, "nothing in the purchase log")
    H.eq(w.FM.SnipeInFlight(THREAD), 0, "nothing on its way")
    for _, p in ipairs(picks) do H.eq(Has(w.Click(p), "nothing added"), true, "each has its units") end
    -- the same once more, answered well: counted once
    H.eq(w.Buy(THREAD, 20), 11, "all 11")
    H.same({ w.State(THREAD), w.FM.BoughtSince(THREAD, 0) }, { { 11, 11, 0 }, 11 }, "11 / 11, 11 in the log")
end)

H.test("snipe click: after a refused purchase its old offer is no hit until the next search answers", function()
    for _, click in ipairs({ false, true }) do
        local w = World()
        local picks = w.Plan({ Craft(PANTS, 0, { { THREAD, 6 }, { HIDE, 3 } }), Craft(BREAST, 0, { { THREAD, 5 } }) })
        w.Click(picks[1])
        -- an offer of the hide found earlier, at its price
        w.ah.results[tonumber(HIDE)] = { { unitPrice = 3000, quantity = 3, numOwnerItems = 0 } }
        w.env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", tonumber(HIDE))
        local hide = w.FM.SnipeItemState(HIDE).hit
        H.eq(hide ~= nil, true, "the hide's offer")
        w.FM.SnipeSetPaused(HIDE, true)
        H.eq(w.Confirm(THREAD, 6, true), 6, "confirmed, the client still holds the offer")
        w.FM.SnipeSetPaused(HIDE, false)
        hide = w.FM.SnipeItemState(HIDE).hit
        if click then w.Click(picks[2]) end -- its units count the 6 as bought: the failure changes the item's number
        w.Answer(false)
        H.same(w.State(THREAD), click and { 0, 11, 11 } or { 0, 6, 6 }, "the units are back")
        H.eq(w.FM.SnipeItemState(THREAD).hit, nil, "no hit from the offer the server just refused")
        H.eq(w.FM.SnipeItemState(HIDE).hit, hide, "the other item's offer is the one it was")
        -- a wheel step now takes the hide, never the thread again
        w.FM.SnipeSetPaused(HIDE, true)
        local n = #w.ah.started
        w.FM.SnipeBuyClick()
        H.eq(#w.ah.started, n, "nothing to buy")
        if not click then w.Click(picks[2]) end -- nor does a click make one of it
        w.FM.SnipeBuyClick()
        H.eq(#w.ah.started, n, "still nothing")
        w.env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", tonumber(THREAD))
        H.eq(w.FM.SnipeItemState(THREAD).hit ~= nil, true, "the next answer still lists it: a hit again")
        w.FM.SnipeBuyClick()
        H.eq(#w.ah.started, n + 1, "and bought with the next step")
    end
end)

H.test("snipe click: a purchase that fails after its pick needs the item no more is not bought again", function()
    local w = World()
    w.Click(w.Plan({ Craft(PANTS, 0, { { THREAD, 6 } }) })[1])
    H.eq(w.Confirm(THREAD, 6), 6, "confirmed")
    w.Plan({ Craft(PANTS, 0, { { HIDE, 2 } }) }) -- a new plan without the thread while the answer is out
    w.Answer(false)
    H.eq(w.State(THREAD), nil, "no pick needs it: it leaves the list, as after a plan that buys none of it")
end)

H.test("snipe click: a purchase that fails after a new plan ended while it waited gives its units back (FRV-928)", function()
    -- the plan made while the 6 waited counts them as bought: nothing to buy for the pants, they hold it
    local function Case(answer, breast)
        local w = World()
        local pants = Craft(PANTS, 0, { { THREAD, 6 } })
        local picks = { pants, breast and Craft(BREAST, 0, { { THREAD, 5 } }) or nil }
        w.Plan(picks)
        for _, p in ipairs(picks) do w.Click(p) end
        H.eq(w.Confirm(THREAD, 6), 6, "confirmed")
        local at = pants.planAt
        w.env.clock = w.env.clock + 1
        w.FM.trade = { picks = picks, pickAt = w.env.clock }
        w.FM.SnipeFollowPlan(picks, w.env.clock) -- the clicked picks are held: as they were planned
        H.eq(pants.planAt, at, "the pick is the one it was")
        H.same(w.State(THREAD), breast and { 6, 11, 5 } or { 6, 6, 0 }, "while it waits: the 6 count as bought")
        if answer == "late" then
            for _, t in ipairs(w.FM.SnipeTrace(THREAD) or {}) do H.eq(t.left, 0, "still the pants' at 0") end
        end
        w.Answer(answer == true)
        return w, picks
    end
    local w, picks = Case(false)
    H.same(w.State(THREAD), { 0, 6, 6 }, "refused: in the list with the 6 the pants need")
    H.eq(w.FM.SnipeTrace(THREAD)[1].pick, PANTS, "for the pants")
    H.eq(Has(w.Click(picks[1]), "nothing added"), true, "nothing short")
    H.eq(w.Buy(THREAD, 9), 6, "and bought with the next offer")
    H.same(w.State(THREAD), { 6, 6, 0 }, "done")
    w = Case(false, true)
    H.same(w.State(THREAD), { 0, 11, 11 }, "with a second pick: both picks' units")
    w, picks = Case(true)
    H.same(w.State(THREAD), { 6, 6, 0 }, "bought: done, as without the plan")
    H.eq(Has(w.Click(picks[1]), "Nothing left to buy"), true, "the pants need none")
    -- the next plan drops the pick that was only kept for the answer
    w.Plan({ Craft(PANTS, 0, { { HIDE, 2 } }) })
    H.eq(w.FM.SnipeTrace(THREAD), nil, "no pick any more")
    H.same(w.State(THREAD), { 6, 6, 0 }, "its count stays")
end)

H.test("snipe click: a confirm without an answer keeps its pick at 0 through a new plan (FRV-928)", function()
    local w = World()
    local pants = w.Plan({ Craft(PANTS, 0, { { THREAD, 6 } }) })[1]
    local timers = {}
    w.env.C_Timer.After = function(secs, fn) timers[#timers + 1] = { secs, fn } end
    w.Click(pants)
    H.eq(w.Confirm(THREAD, 6), 6, "confirmed")
    for _, t in ipairs(timers) do
        w.env.clock = w.env.clock + 1
        t[2]()
    end
    H.eq(w.FM.SnipeInFlight(THREAD), 6, "no answer yet: its late one may still come")
    w.FM.trade = { picks = { pants }, pickAt = w.env.clock }
    w.FM.SnipeFollowPlan({ pants }, w.env.clock)
    H.same(w.State(THREAD), { 6, 6, 0 }, "counted as bought")
    H.eq(w.FM.SnipeTrace(THREAD)[1].left, 0, "the pants are still its pick")
    w.Answer(true)
    H.same(w.State(THREAD), { 6, 6, 0 }, "the late answer: bought, nothing changes")
end)

H.test("snipe click: a pick the plan shown needs none for gets none back from a refusal (FRV-928)", function()
    local w = World()
    local pants = w.Plan({ Craft(PANTS, 0, { { THREAD, 6 } }) })[1]
    w.Click(pants)
    H.eq(w.Confirm(THREAD, 6), 6, "confirmed")
    w.Plan({ Craft(PANTS, 0, { { HIDE, 2 } }) }) -- a new plan makes them without the thread
    H.same(w.State(THREAD), { 6, 6, 0 }, "while it waits")
    w.Answer(false)
    H.eq(w.State(THREAD), nil, "refused: nobody needs it, it leaves the list")
end)

H.test("snipe click: a smaller offer counts only its units, a purchase by hand or of another character never", function()
    local w = World()
    local pick = w.Plan({ Craft(PANTS, 0, { { THREAD, 9 } }) })[1]
    w.Click(pick)
    H.eq(w.Buy(THREAD, 2), 2, "an offer of 2")
    H.same(w.State(THREAD), { 2, 9, 7 }, "2 / 9")
    -- by hand, on Blizzard's buy page: in the log, the plan's 9 need 4 more
    w.FM.LogPurchase(THREAD, 3, 12000)
    w.FM.SnipeFollowShown(THREAD)
    H.same(w.State(THREAD), { 2, 6, 4 }, "Bought now stays 2, 4 left to buy")
    H.eq(Has(w.Click(pick), "nothing added"), true, "nothing short")
    -- another character's purchase is none of this plan's
    local me = w.FM.PlayerName
    w.FM.PlayerName = function() return "Banker" end
    w.FM.LogPurchase(THREAD, 4, 16000)
    w.FM.PlayerName = me
    w.FM.SnipeFollowShown(THREAD)
    H.same(w.State(THREAD), { 2, 6, 4 }, "untouched")
    H.eq(Has(w.Click(pick), "nothing added"), true, "still nothing short")
end)

H.test("snipe click: a flip tops up like a craft and counts what the sniper bought for it", function()
    local w = World()
    local flip = { key = HIDE, kind = "flip", buys = { { key = HIDE, ah = 8, top = 4400 } }, mainKey = HIDE }
    w.Plan({ flip })
    w.Click(flip)
    H.eq(w.Buy(HIDE, 3), 3, "3 of its 8")
    H.eq(Has(w.Click(flip), "nothing added"), true, "the 5 left are there")
    H.same(w.State(HIDE), { 3, 8, 5 }, "3 / 8")
    H.eq(w.Buy(HIDE, 9), 5, "the rest")
    H.eq(Has(w.Click(flip), "Nothing left to buy"), true, "all bought: not its 8 again")
    H.same(w.State(HIDE), { 8, 8, 0 }, "done")
    -- a craft of the same plan buying the hide too: the one clicked first is served first (FRV-626)
    local craft = Craft(PANTS, 0, { { HIDE, 4 } })
    local flip2 = { key = HIDE, kind = "flip", buys = { { key = HIDE, ah = 8, top = 4400 } }, mainKey = HIDE }
    w.FM.SnipeClear()
    w.Plan({ flip2, craft })
    w.Click(craft)
    w.env.clock = w.env.clock + 1
    w.Click(flip2)
    H.same(w.State(HIDE), { 0, 12, 12 }, "4 and 8")
    w.env.clock = w.env.clock + 1
    w.Buy(HIDE, 5)
    H.same({ w.FM.PickBuysLeft(craft)[1].ah, w.FM.PickBuysLeft(flip2)[1].ah }, { 0, 7 }, "the craft's 4, then 1 of the flip's")
    for _, p in ipairs({ flip2, craft }) do w.Click(p) end
    H.same(w.State(HIDE), { 5, 12, 7 }, "nothing more")
end)

H.test("snipe click: a flip and a craft out of scope buying the same item: each purchase is one pick's", function()
    local function Case(clicks)
        local w = World()
        local out = Craft(PANTS, 0, { { HIDE, 4 } })
        out.extra = true
        local picks = { flip = { key = HIDE, kind = "flip", buys = { { key = HIDE, ah = 8, top = 4400 } }, mainKey = HIDE },
            craft = Craft(BREAST, 0, { { HIDE, 2 } }), out = out }
        w.Plan({ picks.flip, picks.craft, picks.out })
        for _, name in ipairs(clicks) do
            w.Click(picks[name])
            w.env.clock = w.env.clock + 1
        end
        return w, picks, function()
            local left = {}
            for i, name in ipairs({ "craft", "flip", "out" }) do left[i] = w.FM.PickBuysLeft(picks[name])[1].ah end
            return left
        end
    end
    -- the flip alone: its 8 and no more, whatever the craft out of scope would use
    local w, picks, Left = Case({ "flip", "craft" })
    H.eq(w.Buy(HIDE, 5), 5, "5 of 10")
    H.same(Left(), { 2, 3, 4 }, "the flip clicked first, then the craft, the pick out of scope last")
    H.eq(Has(w.Click(picks.flip), "nothing added"), true, "nothing short")
    H.eq(w.Buy(HIDE, 20), 5, "the rest")
    H.same(Left(), { 0, 0, 4 }, "the plan's two have all")
    H.eq(Has(w.Click(picks.flip), "Nothing left to buy"), true, "no unit more")
    H.same(w.State(HIDE), { 10, 10, 0 }, "10 bought")
    H.eq(w.FM.PickBuyStep(picks.out), nil, "the steps line of the pick out of scope has none of them")
    -- that pick clicked too: all 14 and no more
    w, picks, Left = Case({ "flip", "out", "craft" })
    H.same(w.State(HIDE), { 0, 14, 14 }, "8, 4 and 2")
    for _, n in ipairs({ 3, 8, 2, 9 }) do
        w.Buy(HIDE, n)
        for _, p in pairs(picks) do w.Click(p) end
        local state, left = w.State(HIDE), Left()
        H.same({ state[2], state[3] }, { 14, left[1] + left[2] + left[3] }, "the sniper has what the three still need")
    end
    H.same(Left(), { 0, 0, 0 }, "all bought")
end)

H.test("snipe click: the chat line names the purchases that were bought in full since the plan", function()
    local w = World()
    local pick = w.Plan({ Craft(PANTS, 0, { { HIDE, 8 }, { THREAD, 4 } }) })[1]
    w.Click(pick)
    w.Buy(HIDE, 20)
    local line = w.Click(pick)
    H.eq(Has(line, "Already sniping"), true, line)
    H.eq(Has(line, "bought since the plan: 8 Cured Rugged Hide"), true, line)
    -- the list cleared: the thread goes in again, the line still says where the hide is
    w.FM.SnipeClear()
    line = w.Click(pick)
    H.eq(Has(line, "Sniping 4 Rune Thread"), true, line)
    H.eq(Has(line, "bought since the plan: 8 Cured Rugged Hide"), true, line)
    H.eq(w.State(HIDE), nil, "the hide is not bought again")
end)

H.test("snipe click: an item cleared from the list comes back with the pick's units, not its old number", function()
    local w = World()
    w.Click(w.Plan({ Craft(PANTS, 0, { { THREAD, 4 } }) })[1])
    w.Buy(THREAD, 4)
    w.FM.SnipeClear("done")
    H.eq(w.State(THREAD), nil, "cleared")
    local pick = w.Plan({ Craft(PANTS, 0, { { THREAD, 7 } }) })[1]
    H.eq(Has(w.Click(pick), "Sniping 7 Rune Thread"), true, "added as a new item")
    H.same(w.State(THREAD), { 0, 7, 7 }, "0 / 7")
end)
