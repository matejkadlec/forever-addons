-- ForeverFreeMarket trade/VendorSnipe.lua with the real sniper, the click on a pick and the plan's steps (FRV-1319, FRV-1320).
-- Rules:
--   * "Add vendor items to sniper": a click on a pick also sends the units its plan still buys at a vendor, at the vendor's price
--     and the addition at most: the %, the amount, or both by "When both are checked", rounded up to a whole copper; with neither
--     box checked the vendor's price itself. The price thresholds of the tabs are not added
--   * never sent: an item whose vendor price is not known, one sold per auction, the item of a Vendor flip, and with "Only snipe
--     selected vendor items" one that is not on the list; the chat line names what was not sent
--   * the units count once: bought by the sniper the vendor step counts them and is done with all of them, bought at the vendor
--     the sniper buys that many fewer; two picks that need the same item get their own units
--   * an item the plan buys partly at the AH keeps its AH price for those units: neither price raises the other
--   * the setting off: the click, its chat line and the hint are as before
-- "Snipe materials..." and a click on Craft: craftsnipe_test.lua. The lists and their dialog: itemlists_test.lua.

local H = require("harness")
local AH = require("test_ah")
local Sn = require("ah_sniper")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Vendor.lua", "trade/Cost.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE,
    "scan/SearchQueue.lua", "scan/sniper/", "trade/SnipePrice.lua" }
local THREAD, FINE, HIDE, SWORD = "14341", "2321", "15407", "2488"
local HARNESS, PANTS = "15064", "15087"

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Has(text, part) return Plain(text):find(part, 1, true) ~= nil end

-- A craft pick: needs = { { material, units at the AH, units from a vendor }, ... }, the AH's up to 44s
local function Craft(key, needs)
    local pick = { key = key, kind = "craft", buys = {}, purchases = {}, mainKey = needs[1][1] }
    for _, n in ipairs(needs) do
        if n[2] > 0 then pick.buys[#pick.buys + 1] = { key = n[1], ah = n[2], top = 4400 } end
        pick.purchases[#pick.purchases + 1] = { key = n[1], ah = n[2], top = 4400, vendor = n[3] }
    end
    return pick
end

local function World()
    local ah = Sn.World(FILES, { units = true, money = 1000000000, wholeSeconds = true, frame = 0.1,
        items = AH.Goods({ [14341] = "Rune Thread", [2321] = "Fine Thread", [15407] = "Cured Rugged Hide" }) })
    local FM, env = ah.FM, ah.env
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.IsControlKeyDown, env.IsAltKeyDown = function() return false end, function() return false end
    FM.ShowPriceGraph, FM.IsFavorite, FM.IsExcluded, FM.TrackTarget = function() end, function() return false end,
        function() return false end, function() return nil end
    for key, name in pairs({ [THREAD] = "Rune Thread", [FINE] = "Fine Thread", [HIDE] = "Cured Rugged Hide", [SWORD] = "Gladius",
        [PANTS] = "Wicked Leather Pants", [HARNESS] = "Warbear Harness" }) do FM.R().names[key] = name end
    local w = { FM = FM, env = env, ah = ah, s = FM.GetSettings(), units = { [THREAD] = 4500, [FINE] = 100, [SWORD] = 300 } }
    FM.VendorUnit = function(key) if w.units[key] then return w.units[key], { where = "Saenorion, Ashenvale" } end return nil end
    FM.StockKnown = function() return false end
    w.s.snipeThrGlobalPctOn = false
    function w.Plan(picks)
        ah.Run(60)
        for _, p in ipairs(picks) do p.planAt = env.time() end
        FM.trade = { picks = picks, pickAt = env.time() }
        FM.SnipeFollowPlan(picks, env.time())
        return picks[1], picks[2]
    end
    function w.Click(pick)
        env.IsShiftKeyDown = function() return true end
        env.printed = {}
        FM.TableRowClick({ row = pick }, "LeftButton")
        return Plain(env.printed[1] or "")
    end
    -- { price, still to buy } of a sniped item, nil when it is not in the list
    function w.State(key)
        if not FM.IsSniped(key) then return nil end
        return { FM.SnipeSaved(key).p, FM.SnipeItemState(key).left }
    end
    -- others list these units at a price; the wheel buys what it may: the units bought
    function w.Buy(key, unit, qty)
        ah.Run(11)
        ah.Offer(tonumber(key), unit, qty)
        local n = ah.Step()
        if n > 0 then
            H.eq(ah.Quoted(), true, "the quote is confirmed")
            H.eq(ah.Answered(true), true, "bought")
        end
        ah.Offers(tonumber(key), {})
        return n
    end
    -- a vendor sold you n, as scan/Vendor.lua tells it
    function w.Vendor(key, n)
        ah.Run(2)
        local mark = FM.VendorMark(key)
        local r = FM.R()
        r.vendor = r.vendor or {}
        r.vendor[#r.vendor + 1] = string.format("%d,b,%s,%d,%d,%s", env.time(), key, n, n * w.units[key], FM.PlayerName())
        FM.PickVendorBought(key)
        FM.SnipeVendorBought(key, n, mark)
        ah.Run(0.1)
    end
    -- what a pick still needs of an item from a vendor
    function w.Needs(pick, key) return FM.VendorNeeds(pick).units[key] or 0 end
    return w, FM
end

H.test("vendor snipe: a vendor's 45s, sniped up to 46s: 2 Rune Thread added, bought at 45s 52c, the vendor's units are there", function()
    local w, FM = World()
    local pick = w.Plan({ Craft(HARNESS, { { THREAD, 0, 2 } }) })
    local line = w.Click(pick)
    H.same(w.State(THREAD), { 4600, 2 }, "2 at 46s: " .. line)
    H.eq(Has(line, "from a vendor"), false, "nothing left to name: " .. line)
    H.eq(FM.VendorSniped(pick, THREAD), "buys", "the step says the sniper buys them")
    H.eq(Has(FM.VendorSnipeText(THREAD), "A vendor sells it for"), true, "the sniper's tooltip")
    H.eq(w.Buy(THREAD, 4601, 5), 0, "46s 1c: nothing")
    H.eq(w.Needs(pick, THREAD), 2, "the pick still buys them at the vendor")
    H.eq(w.Buy(THREAD, 4552, 5), 2, "45s 52c: both")
    H.eq(w.Needs(pick, THREAD), 0, "nothing left to buy at the vendor")
    H.same(w.State(THREAD), { 4600, 0 }, "nor for the sniper")
    H.eq(#(FM.R().vendor or {}), 0, "no vendor's sale was logged")
end)

H.test("vendor snipe: what you buy at the vendor meanwhile the sniper does not buy", function()
    local w = World()
    local pick = w.Plan({ Craft(HARNESS, { { THREAD, 0, 2 } }) })
    w.Click(pick)
    w.Vendor(THREAD, 1)
    H.same({ w.Needs(pick, THREAD), w.State(THREAD)[2] }, { 1, 1 }, "1 more, not 2")
    H.eq(w.Buy(THREAD, 4500, 5), 1, "the sniper buys 1")
    H.eq(w.Needs(pick, THREAD), 0, "all there")
    pick = w.Plan({ Craft(HARNESS, { { THREAD, 0, 3 } }) })
    w.Click(pick)
    w.Vendor(THREAD, 3)
    local state = w.State(THREAD)
    H.eq(state == nil or state[2] == 0, true, "all from the vendor: nothing left to snipe")
end)

H.test("vendor snipe: each addition, both with each choice and neither, rounded up to a whole copper", function()
    local w, FM = World()
    local s = w.s
    local function Price(pctOn, pct, amountOn, amount, logic, unit)
        s.snipeVendorPctOn, s.snipeVendorPct, s.snipeVendorAmountOn, s.snipeVendorAmount, s.snipeVendorLogic = pctOn, pct, amountOn, amount, logic
        w.units[THREAD] = unit
        return (FM.VendorSnipePrice(THREAD))
    end
    for _, case in ipairs({
        { "the default", false, 10, true, 100, "higher", 4500, 4600 },
        { "the % alone", true, 10, false, 100, "higher", 4500, 4950 },
        { "neither", false, 10, false, 100, "higher", 4500, 4500 },
        { "both, the higher", true, 10, true, 100, "higher", 4500, 4950 },
        { "both, the lower", true, 10, true, 100, "lower", 4500, 4600 },
        { "both, the sum", true, 10, true, 100, "sum", 4500, 5050 },
        { "a % with a fraction", true, 1.5, false, 0, "higher", 33, 34 },
        { "a stack's price per unit", false, 0, false, 0, "higher", 12.5, 13 },
    }) do
        H.eq(Price(case[2], case[3], case[4], case[5], case[6], case[7]), case[8], case[1])
    end
    s.snipeThrGlobalPctOn, s.snipeThrGlobalPct = true, 50
    H.eq(Price(false, 10, true, 100, "higher", 4500), 4600, "a tab's threshold is not added")
end)

H.test("vendor snipe: never an unknown price, one sold per auction, a Vendor flip's item; the line names what was not sent", function()
    local w, FM = World()
    w.units[FINE] = nil
    FM.SnipeKind = function(key) return key == SWORD and "item" or nil end
    local pick = w.Plan({ Craft(HARNESS, { { THREAD, 0, 2 }, { FINE, 0, 3 }, { SWORD, 0, 1 } }) })
    local line = w.Click(pick)
    H.same({ w.State(THREAD)[2], w.State(FINE), w.State(SWORD) }, { 2, nil, nil }, "the thread alone")
    H.eq(Has(line, "from a vendor: 3 Fine Thread, 1 Gladius"), true, line)
    local flip = { key = THREAD, kind = "vendor", buys = {}, purchases = { { key = THREAD, ah = 0, vendor = 20 } } }
    H.same(FM.VendorNeeds(flip).keys, {}, "a Vendor flip's item")
end)

H.test("vendor snipe: an item bought partly at the AH keeps its AH price for those units", function()
    local w = World()
    local pick = w.Plan({ Craft(HARNESS, { { THREAD, 3, 2 } }) })
    w.Click(pick)
    H.eq(w.State(THREAD)[2], 5, "3 for the AH share, 2 for the vendor's")
    H.eq(w.Buy(THREAD, 4552, 10), 2, "at 45s 52c only the 2 of the vendor's share (the plan pays 44s for the others)")
    H.eq(w.Buy(THREAD, 4400, 10), 3, "at 44s the 3 others")
    H.eq(w.Needs(pick, THREAD), 0, "nothing left at the vendor")
end)

H.test("vendor snipe: two picks that need the same item get their own units", function()
    local w = World()
    local one, two = w.Plan({ Craft(HARNESS, { { THREAD, 0, 2 } }), Craft(PANTS, { { THREAD, 0, 3 } }) })
    w.Click(one)
    w.Click(two)
    H.same(w.State(THREAD), { 4600, 5 }, "2 and 3")
    H.eq(w.Buy(THREAD, 4500, 2), 2, "2 bought")
    H.eq(w.Needs(one, THREAD) + w.Needs(two, THREAD), 3, "3 still needed together")
    w.Vendor(THREAD, 1)
    H.same({ w.Needs(one, THREAD) + w.Needs(two, THREAD), w.State(THREAD)[2] }, { 2, 2 }, "1 from the vendor: 2 left for both")
end)

H.test("vendor snipe: switched off the click, its line and the hint are as before", function()
    local w, FM = World()
    w.s.snipeVendor = false
    local pick = w.Plan({ Craft(HARNESS, { { HIDE, 4, 0 }, { THREAD, 0, 2 } }) })
    local line = w.Click(pick)
    H.same({ w.State(HIDE), w.State(THREAD) }, { { 4400, 4 }, nil }, "the AH purchase alone")
    H.eq(Has(line, "vendor"), false, line)
    H.eq(FM.VendorLeftText(pick), "", "no vendor named, as before")
end)

H.test("vendor snipe: only the items on the list, an empty list sends nothing, a change counts from the next click (FRV-1320)", function()
    local w, FM = World()
    local needs = { { THREAD, 0, 2 }, { FINE, 0, 3 } }
    w.s.snipeVendorOnly = true
    local pick = w.Plan({ Craft(HARNESS, needs) })
    w.Click(pick)
    H.same({ w.State(THREAD), w.State(FINE) }, { nil, nil }, "an empty list")
    FM.ItemListAdd("vendor", THREAD)
    local line = w.Click(pick)
    H.same({ w.State(THREAD)[2], w.State(FINE) }, { 2, nil }, "Rune Thread alone")
    H.eq(Has(line, "from a vendor: 3 Fine Thread"), true, line)
    FM.ItemListRemove("vendor", THREAD)
    H.eq(w.State(THREAD)[2], 2, "off the list again: what the sniper has stays")
    FM.ItemListAdd("vendor", THREAD)
    w.s.snipeVendorOnly = false
    w.Click(pick)
    H.same({ w.State(THREAD)[2], w.State(FINE)[2], FM.ItemListHas("vendor", THREAD) }, { 2, 3, true }, "unchecked: all, the list kept")
end)
