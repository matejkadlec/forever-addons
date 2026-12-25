-- ForeverFreeMarket scan/Sniper.lua: Every sniped item needs max units (FRV-506).
-- Rules:
--   * "Every sniped item needs max units" is on by default: no way of adding an item leaves it without max units (Buy at
--     most). An item sent without a plan (no units, no number of its own) goes by "After adding an item without a plan
--     to the sniper": "dialog" (the default) asks for its number in the Amount dialog and adds nothing now; "focus" adds
--     it and opens the sniper window with its max units focused, and it buys nothing until a number is there; "none"
--     adds it as it is, only with the requirement off (while it is on it reads as "dialog")
--   * FM.SnipeSet (the window, /ffm) refuses an item that would be left without a number; a new price for an item with
--     a number keeps it
--   * a pick's purchases have units and are added as before; one without units is not added and the chat line says so
--   * an item saved without a number (before FRV-506) stays in the list, not paused and not removed, but is not
--     searched, gets no hit and is not bought; one chat line names such items at the first start of a session; its state
--     says it needs units
--   * the requirement switched off, such an item snipes again at once; switched on, it loses its hit, and "none" turns
--     into "dialog"
--   * a watch's "Snipe at" for an item without max units asks in the dialog too; the dialog's number resumes a pause
--   * an item that is not in the list has no number, also when it was sniped before (FRV-608): a row bought in full,
--     cleared (Clear done, the X) and sent again without units is asked for its amount, or goes by the other two
--     choices; it never comes back with its old number and a count of 0, which bought it a second time. A pick's units
--     are its number as before
local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua", "scan/Sniper.lua" }
local LEATHER, THICK, MEDIUM = 2318, 4304, 2319
local GOLD = 1000000

local function Load(seed)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    if seed then seed(FM) end
    env.clock = 1795100000
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.InCombatLockdown = function() return false end
    env.SetOverrideBindingClick = function() end
    env.ClearOverrideBindings = function() end
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    env.GetMoney = function() return GOLD end
    env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
    local ah = { results = {}, started = {}, confirmed = {} }
    ah.GetNumCommoditySearchResults = function(id) return #(ah.results[id] or {}) end
    ah.GetCommoditySearchResultInfo = function(id, i) return ah.results[id][i] end
    ah.StartCommoditiesPurchase = function(id, qty) ah.started[#ah.started + 1] = { id, qty } end
    ah.ConfirmCommoditiesPurchase = function(id, qty) ah.confirmed[#ah.confirmed + 1] = { id, qty } end
    ah.CancelCommoditiesPurchase = function() end
    env.C_AuctionHouse = ah
    -- the window and the dialog: what the sniper asked of them
    local asked, shown = {}, {}
    FM.SnipeAskAmount = function(key, price, mode, resume)
        asked[#asked + 1] = { key = key, price = price, mode = mode, resume = resume }
    end
    FM.ShowSnipe = function(key, focus) shown[#shown + 1] = { key = key, focus = focus } end
    FM.ahOpen = true
    FM.snipeWindowShown = true
    FM.SnipeStart()
    return FM, env, ah, asked, shown
end

local function Offer(env, ah, id, unit, qty)
    ah.results[id] = { { unitPrice = unit, quantity = qty, numOwnerItems = 0 } }
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
end

local function Hit(FM, id)
    local state = FM.SnipeItemState(tostring(id))
    return state.hit and state.hit.qty or 0, state
end

local function Printed(env, text)
    local n = 0
    for _, line in ipairs(env.printed) do
        if line:find(text, 1, true) then n = n + 1 end
    end
    return n
end

H.test("max units: required by default, the Amount dialog the default choice, \"none\" reads as the dialog then", function()
    local FM = Load()
    H.same({ FM.GetSettings().snipeRequireUnits, FM.GetSettings().snipeNoPlan }, { true, "dialog" }, "the defaults")
    H.same({ FM.SnipeUnitsRequired(), FM.SnipeNoPlanMode() }, { true, "dialog" }, "in use")
    FM.GetSettings().snipeNoPlan = "focus"
    H.eq(FM.SnipeNoPlanMode(), "focus", "focus")
    FM.GetSettings().snipeNoPlan = "none"
    H.eq(FM.SnipeNoPlanMode(), "dialog", "without max units is no choice while they are required")
    FM.GetSettings().snipeRequireUnits = false
    H.eq(FM.SnipeNoPlanMode(), "none", "the requirement off: as chosen")
    FM.GetSettings().snipeNoPlan = "nonsense"
    H.eq(FM.SnipeNoPlanMode(), "dialog", "an unknown choice: the dialog")
end)

H.test("max units: an item without a plan from the marketplace asks in the dialog and adds nothing yet", function()
    local FM, env, ah, asked = Load()
    local key = tostring(LEATHER)
    local ok, why = FM.SnipeFromTable(key, 7000, nil, "add")
    H.same({ ok, why }, { false, "ask" }, "the dialog asks")
    H.same(asked, { { key = key, price = 7000, mode = "add", resume = nil } }, "for this item at the row's price")
    H.eq(FM.IsSniped(key), false, "nothing added")
    -- Enter 2 in the dialog: the same call with the number
    H.eq(FM.SnipeFromTable(key, 7000, 2, "add"), true, "added with 2")
    local _, state = Hit(FM, LEATHER)
    H.same({ state.n, state.got }, { 2, 0 }, "0/2")
    Offer(env, ah, LEATHER, 7000, 10)
    H.eq(Hit(FM, LEATHER), 2, "the sniper stops at 2 of the 10 listed")
    -- an item with a number of its own is no item without a plan: a new price keeps the number
    H.eq(FM.SnipeFromTable(key, 6500, nil, "add"), true, "a new price for it")
    H.same({ FM.SnipeSaved(key).p, FM.SnipeSaved(key).n, #asked }, { 6500, 2, 1 }, "its number kept, no second dialog")
end)

H.test("max units: \"Add it and focus max units\" adds it, opens the window focused, buys nothing until a number", function()
    local FM, env, ah, asked, shown = Load()
    FM.GetSettings().snipeNoPlan = "focus"
    local key = tostring(LEATHER)
    H.eq(FM.SnipeFromTable(key, 7000, nil, "add"), true, "added")
    H.same({ #asked, shown[#shown].key, shown[#shown].focus }, { 0, key, "units" }, "no dialog, the window with max units focused")
    H.same({ FM.IsSniped(key), FM.SnipeSaved(key).n, FM.SnipePaused(key) }, { true, nil, false }, "in the list, no number, not paused")
    H.eq(FM.SnipeItemState(key).needsUnits, true, "it waits for its number")
    H.eq(Printed(env, "no max units yet: it buys nothing until you set them in the sniper window"), 1, "the chat line says so")
    Offer(env, ah, LEATHER, 6000, 10)
    H.eq(Hit(FM, LEATHER), 0, "no hit")
    FM.SnipeBuyClick()
    H.eq(#ah.started, 0, "the wheel buys nothing")
    H.eq((FM.SnipeStatus()):find("without max units", 1, true) ~= nil, true, "the banner says why: " .. FM.SnipeStatus())
    -- the number typed into the window (Update): it snipes
    H.eq(FM.SnipeSet(key, 7000, 3), true, "3 set")
    H.eq(FM.SnipeItemState(key).needsUnits, false, "no longer waits")
    Offer(env, ah, LEATHER, 6000, 10)
    H.eq(Hit(FM, LEATHER), 3, "a hit of 3")
end)

H.test("max units: \"Add it without max units\" only with the requirement off, as before FRV-506", function()
    local FM, env, ah, asked = Load()
    FM.GetSettings().snipeNoPlan = "none"
    local key = tostring(LEATHER)
    H.same({ FM.SnipeFromTable(key, 7000, nil, "add") }, { false, "ask" }, "required: the dialog after all")
    H.eq(#asked, 1, "asked")
    FM.GetSettings().snipeRequireUnits = false
    FM.SnipeUnitsRuleChanged()
    H.eq(FM.SnipeFromTable(key, 7000, nil, "add"), true, "the requirement off: added")
    H.same({ #asked, FM.SnipeSaved(key).n }, { 1, nil }, "no dialog, no number")
    Offer(env, ah, LEATHER, 6000, 10)
    H.eq(Hit(FM, LEATHER), 10, "it takes what the budget allows")
    -- switched on again: "none" is no choice, the item waits for its number
    FM.GetSettings().snipeRequireUnits = true
    FM.SnipeUnitsRuleChanged()
    H.same({ FM.GetSettings().snipeNoPlan, FM.SnipeNoPlanMode() }, { "none", "dialog" },
        "the choice is kept (FRV-586), the dialog in use while the requirement is on")
    H.eq(Hit(FM, LEATHER), 0, "its hit is gone")
end)

H.test("max units: the window and /ffm never leave an item without a number while they are required", function()
    local FM = Load()
    local key = tostring(LEATHER)
    H.same({ FM.SnipeSet(key, 100) }, { false, "units" }, "a new item without a number")
    H.same({ FM.SnipeSet(key, 100, 0) }, { false, "units" }, "or with 0")
    H.eq(FM.IsSniped(key), false, "not added")
    H.eq(FM.SnipeSet(key, 100, 50), true, "with a number")
    H.eq(FM.SnipeSet(key, 120), true, "a new price keeps the number")
    H.eq(FM.SnipeSaved(key).n, 50, "50 kept")
    H.same({ FM.SnipeSet(key, 120, false) }, { false, "units" }, "the number taken away")
    H.eq(FM.SnipeSaved(key).n, 50, "still 50")
    FM.GetSettings().snipeRequireUnits = false
    H.eq(FM.SnipeSet(key, 120, false), true, "the requirement off: the number can go")
    H.eq(FM.SnipeSaved(key).n, nil, "no number")
end)

H.test("max units: a pick's purchases keep their units; one without units is not added and the line says so", function()
    local FM, env, _, asked = Load()
    local ok = FM.SnipeFromPlan("Rugged Armor Kit", {
        { key = tostring(LEATHER), price = 100, units = 40 },
        { key = tostring(THICK), price = 300, units = 6 },
    }, tostring(LEATHER), "add")
    H.eq(ok, true, "added")
    H.same({ FM.SnipeSaved(tostring(LEATHER)).n, FM.SnipeSaved(tostring(THICK)).n }, { 40, 6 }, "each with its units")
    -- a pick of one material sent with units: as before, no dialog
    FM.SnipeRemove(tostring(THICK))
    FM.SnipeFromPlan("Thick Leather", { { key = tostring(THICK), price = 300, units = 5 } }, tostring(THICK), "add")
    H.same({ FM.SnipeSaved(tostring(THICK)).n, #asked }, { 5, 0 }, "5, no dialog")
    -- a purchase without units next to one with: the first goes, the second (never sniped, no number saved) is named
    FM.SnipeClear()
    FM.SnipeFromPlan("Odd pick", { { key = tostring(LEATHER), price = 100, units = 8 }, { key = tostring(MEDIUM), price = 300 } },
        tostring(LEATHER), "add")
    H.same({ FM.IsSniped(tostring(LEATHER)), FM.IsSniped(tostring(MEDIUM)) }, { true, false }, "only the one with units")
    H.eq(Printed(env, "no max units, not added: "), 1, "the chat line names it")
end)

H.test("max units: an item saved without a number stays, is not searched or bought, and one line names it", function()
    local FM, env, ah = Load(function(FM)
        FM.R().names[tostring(LEATHER)] = "Light Leather"
        FM.R().snipe = { list = { tostring(LEATHER), tostring(THICK) }, saved = {
            [tostring(LEATHER)] = { p = 100 }, [tostring(THICK)] = { p = 500, n = 20 } } }
    end)
    H.eq(Printed(env, "1 sniped item without max units buys nothing until you set it (click its row in the sniper window)"),
        1, "named once at the start")
    H.eq(Printed(env, "Light Leather"), 1, "by its name")
    local key = tostring(LEATHER)
    H.same({ FM.IsSniped(key), FM.SnipePaused(key), FM.SnipeSaved(key).p }, { true, false, 100 }, "kept, not paused")
    H.eq(FM.SnipeItemState(key).needsUnits, true, "its state says why")
    Offer(env, ah, LEATHER, 90, 10)
    H.eq(Hit(FM, LEATHER), 0, "no hit")
    FM.SnipeBuyClick()
    H.eq(#ah.started, 0, "nothing bought")
    Offer(env, ah, THICK, 400, 5)
    H.eq(Hit(FM, THICK), 5, "the item with a number snipes")
    -- not searched: only the item with a number goes into the round
    local searched = {}
    ah.MakeItemKey = function(id) return { itemID = id } end
    ah.SendSearchQuery = function(itemKey) searched[#searched + 1] = itemKey.itemID end
    local tick
    env.C_Timer.NewTicker = function(_, fn)
        tick = fn
        return { Cancel = function() end }
    end
    FM.SnipeStop()
    FM.SnipeStart()
    for _ = 1, 3 do
        env.clock = env.clock + 1
        tick()
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", searched[#searched])
    end
    for _, id in ipairs(searched) do H.eq(id, THICK, "only the item with a number is searched") end
    H.eq(#searched > 0, true, "searched")
    H.eq(Printed(env, "without max units buys nothing"), 1, "a second start says nothing again")
    -- the requirement off: it snipes again at once
    FM.GetSettings().snipeRequireUnits = false
    FM.SnipeUnitsRuleChanged()
    H.eq(FM.SnipeItemState(key).needsUnits, false, "no longer waits")
    Offer(env, ah, LEATHER, 90, 10)
    H.eq(Hit(FM, LEATHER), 10, "a hit without a limit")
end)

H.test("max units: on the Buy page of an item without max units the banner says it buys nothing (review round 1 of PR 203)", function()
    local FM, env = Load(function(FM)
        FM.R().names[tostring(LEATHER)] = "Light Leather"
        FM.R().snipe = { list = { tostring(LEATHER), tostring(THICK) }, saved = {
            [tostring(LEATHER)] = { p = 100 }, [tostring(THICK)] = { p = 500, n = 20 } } }
    end)
    env.AuctionHouseFrame = { CommoditiesBuyFrame = { IsShown = function() return true end,
        GetItemID = function() return LEATHER end } }
    local text, kind = FM.SnipeStatus()
    H.eq(text, "No max units: Light Leather buys nothing until you set them in its row, or go back to the item list for the others.",
        "the banner says why")
    H.eq(kind, "paused", "held, like a paused item")
    env.AuctionHouseFrame.CommoditiesBuyFrame.GetItemID = function() return THICK end
    H.eq((FM.SnipeStatus()):find("Sniping ", 1, true) == 1, true, "the item with a number is sniped on its page")
end)

H.test("max units: an item saved without a number and a waiting purchase: switched on, the purchase stops", function()
    local FM, env, ah = Load()
    FM.GetSettings().snipeRequireUnits = false
    FM.SnipeUnitsRuleChanged()
    FM.SnipeSet(tostring(LEATHER), 100)
    Offer(env, ah, LEATHER, 90, 5)
    FM.SnipeBuyClick()
    H.eq(#ah.started, 1, "a purchase started")
    local cancelled = 0
    ah.CancelCommoditiesPurchase = function() cancelled = cancelled + 1 end
    FM.GetSettings().snipeRequireUnits = true
    FM.SnipeUnitsRuleChanged()
    H.eq(cancelled, 1, "cancelled")
    env.FireEvent("COMMODITY_PRICE_UPDATED", 90, 450)
    H.eq(#ah.confirmed, 0, "its quote is not confirmed")
end)

H.test("max units: none of these paths asks while the sniper is off", function()
    local FM, env, _, asked = Load()
    FM.GetSettings().sniperEnabled = false
    H.eq(FM.SnipeFromTable(tostring(LEATHER), 100, nil, "add"), false, "refused")
    H.eq(#asked, 0, "no dialog")
    H.eq(Printed(env, "The sniper is disabled"), 1, "the usual line")
end)

H.test("max units: a watch's Snipe at for an item without max units asks; its number resumes a pause", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/SearchQueue.lua", "scan/Search.lua", "scan/Sniper.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Watch.lua" })
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
    local key = tostring(LEATHER)
    FM.R().names[key] = "Light Leather"
    local asked = {}
    FM.SnipeAskAmount = function(k, price, mode, resume) asked[#asked + 1] = { k, price, mode, resume } end
    FM.WatchSave(key, { d = 250 }, env.clock)
    H.eq(FM.WatchSnipe(key), false, "nothing sniped yet")
    H.same(asked, { { key, 250, nil, true } }, "the dialog asks at the watch's price, to resume a pause")
    H.eq(FM.IsSniped(key), false, "not added")
    -- an item saved without a number and paused: the dialog too, its number resumes it
    FM.R().snipe = { list = { key }, saved = { [key] = { p = 300, paused = true } } }
    H.eq(FM.WatchSnipe(key), false, "asks again")
    H.eq(#asked, 2, "a second dialog")
    H.eq(FM.SnipePaused(key), true, "Esc (nothing more) keeps the pause")
    H.eq(FM.SnipeFromTable(key, 250, 12, nil, nil, true), true, "Enter 12")
    local saved = FM.SnipeSaved(key)
    H.same({ saved.p, saved.n, FM.SnipePaused(key) }, { 250, 12, false }, "its buyout, its number, resumed")
    -- with its number now: Snipe at only sets the buyout, no dialog
    FM.WatchSave(key, { d = 240 }, env.clock)
    H.eq(FM.WatchSnipe(key), true, "sniped")
    H.same({ FM.SnipeSaved(key).p, FM.SnipeSaved(key).n, #asked }, { 240, 12, 2 }, "the buyout, the number kept")
end)

-- FRV-608: an item bought in full, cleared from the list and sent again from a row that has no units
local function Cleared(all)
    local FM, env, ah, asked, shown = Load()
    local key = tostring(LEATHER)
    FM.SnipeFromTable(key, 7000, 4, "add")
    Offer(env, ah, LEATHER, 7000, 4)
    FM.SnipeBuyClick()
    env.FireEvent("COMMODITY_PRICE_UPDATED", 7000, 28000)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    local state = FM.SnipeItemState(key)
    H.same({ state.got, state.n, state.done }, { 4, 4, true }, "4 / 4, done")
    if all then FM.SnipeRemove(key) else FM.SnipeClear("done") end
    H.eq(FM.IsSniped(key), false, "cleared")
    return FM, env, ah, asked, shown, key
end

H.test("max units: an item cleared as done and sent again without units is asked for its amount, not bought again", function()
    for _, all in ipairs({ false, true }) do
        local FM, env, ah, asked, _, key = Cleared(all)
        H.same({ FM.SnipeFromTable(key, 7000, nil, "add") }, { false, "ask" }, "the dialog asks")
        H.same({ #asked, FM.IsSniped(key) }, { 1, false }, "nothing is added yet")
        Offer(env, ah, LEATHER, 7000, 10)
        FM.SnipeBuyClick()
        H.eq(#ah.started, 1, "nothing more is bought")
        H.eq(FM.SnipeFromTable(key, 7000, 3, "add"), true, "Enter 3")
        local state = FM.SnipeItemState(key)
        H.same({ state.got, state.n }, { 0, 3 }, "0 / 3: the number you typed, not its old 4")
    end
end)

H.test("max units: a cleared item goes by the other two choices too, without its old number", function()
    local FM, env, ah, asked, shown, key = Cleared()
    FM.GetSettings().snipeNoPlan = "focus"
    H.eq(FM.SnipeFromTable(key, 7000, nil, "add"), true, "added, the window open on its max units")
    H.same({ #asked, shown[#shown].focus, FM.SnipeItemState(key).needsUnits }, { 0, "units", true }, "it waits for its number")
    Offer(env, ah, LEATHER, 7000, 10)
    H.eq(Hit(FM, LEATHER), 0, "and buys nothing")
    FM, env, ah, _, _, key = Cleared()
    FM.GetSettings().snipeRequireUnits, FM.GetSettings().snipeNoPlan = false, "none"
    FM.SnipeUnitsRuleChanged()
    H.eq(FM.SnipeFromTable(key, 7000, nil, "add"), true, "the requirement off: added as it is")
    H.eq(FM.SnipeSaved(key).n, nil, "without max units, not with its old 4")
end)

H.test("max units: a watch's Snipe at for a cleared item asks, a pick's purchase has its units", function()
    local FM, _, _, asked, _, key = Cleared()
    H.eq(FM.SnipeFromPlan("Pick", { { key = key, price = 7000, units = 9 } }, key, "add", { pick = "100", at = 1000 }), true, "a pick")
    H.same({ FM.SnipeSaved(key).n, FM.SnipeSaved(key).got or 0, #asked }, { 9, 0, 0 }, "0 / 9, no dialog")
    -- a watch (trade/Watch.lua) sends no units
    FM.SnipeClear()
    H.same({ FM.SnipeFromTable(key, 6500, nil, nil, nil, true) }, { false, "ask" }, "Snipe at: asked for its amount")
    H.same({ asked[1].price, asked[1].resume }, { 6500, true }, "at the watch's price")
end)
