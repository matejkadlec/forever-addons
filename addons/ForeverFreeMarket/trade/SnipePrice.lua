local _, FM = ...

-- The sniper's price thresholds (FRV-558): a snipe sent from the marketplace's table goes in a little over the table's
-- price, so the offers the price has moved by a few copper since are still bought.
--   * Settings > Sniper > Price thresholds has one section per tab the click comes from (FM.SNIPE_THR_SECTIONS in
--     core/Defaults.lua): Global, Picks, Craft, Learn (its Level up list too), Flip, Items (All items, Watchlist,
--     Favorites, Ignored). A section is a % of the price and / or an amount, both checked combined by its dropdown (the
--     higher, the lower or their sum: FM.PicksMinUnit); neither checked adds nothing. "Use global threshold settings"
--     uses the Global section instead
--   * the price sent = the table's price + the addition, rounded up to a whole copper (FM.SnipeThrPrice)
--   * Picks' "Use dynamic snipe thresholds" (the default): each AH purchase of a pick at the highest price at which the
--     pick still earns the plan's Profit minimum with every AH unit it buys at that price (FM.PickSnipePrices), never
--     under the plan's "up to"; a pick added with your max prices (FRV-381) keeps them, without any threshold
--   * applied once, where ui/table/Tooltips.lua builds the table's targets (FM.SnipeThrTargets in SnipeTargets): the
--     Amount dialog (FRV-506) carries the raised price back into FM.SnipeFromTable as it is; for a craft's row, whose number
--     of items that dialog asks for, on its materials then (trade/AddPick.lua FM.SnipeNeedsOf, FRV-1233). A watch's Snipe at, the
--     "Add item to Picks..." and "Snipe materials..." dialogs and the sniper window's own form send your prices
-- Pure: settings and numbers in, prices out; no client call.

local type = type
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min

-- A price's rounding to whole copper: the float error of a % never adds a copper (1000 x 1.1% is 11, not 11.0000001)
local EPSILON = 1e-6
-- The most a pick's dynamic snipe price goes over its plan's "up to" (FRV-607, decided by the maintainer: at most 1.5
-- times it), so a mispriced listing of a cheap material is never bought at many times its price when the material is a
-- small share of the pick's cost
FM.SNIPE_DYN_MAX_UPLIFT = 0.5

-- The section of the price thresholds a click of a tab uses (by the tab's id: CurrentTab of ui/table/), nil for a tab
-- that snipes nothing
local SECTION_OF_TAB = { picks = "Picks", latest = "Craft", learn = "Learn", levelup = "Learn", flips = "Flip",
    database = "Items", watch = "Items", favs = "Items", ignored = "Items" }

function FM.SnipeThrSection(tabId)
    return SECTION_OF_TAB[tabId]
end

-- The rule a section's snipes use: { pct, amount, logic } (FM.SettingRule), the Global section's while its "Use global
-- threshold settings" is checked, or "dynamic" for Picks' "Use dynamic snipe thresholds" (only while it does not use
-- the Global section)
function FM.SnipeThrRule(section, s)
    s = s or FM.GetSettings()
    if section ~= "Global" and s["snipeThr" .. section .. "Global"] == true then section = "Global" end
    if section == "Picks" and s.snipeThrPicksDynamic == true then return "dynamic" end
    return FM.SettingRule(s, "snipeThr" .. section)
end

-- Whether a control of a section of Price thresholds is live on the settings page (not greyed; it keeps its value either
-- way): "global" (Use global threshold settings) always; while that is checked nothing else of the section; "dynamic"
-- (Picks' Use dynamic snipe thresholds) otherwise; while that is checked none of the pair ("pctOn", "pct", "amountOn",
-- "amount", "logic"); else the pair's own rules (FM.SettingPairLive: an input while its box is checked, the dropdown
-- while both are)
function FM.SnipeThrLive(section, control, s)
    s = s or FM.GetSettings()
    local prefix = "snipeThr" .. section
    if control == "global" then return true end
    if section ~= "Global" and s[prefix .. "Global"] == true then return false end
    if control == "dynamic" then return true end
    if section == "Picks" and s.snipeThrPicksDynamic == true then return false end
    return FM.SettingPairLive(s, prefix, control)
end

-- A price with a rule's addition, rounded up to a whole copper; a rule that adds nothing: the price
function FM.SnipeThrPrice(price, rule)
    if type(price) ~= "number" or type(rule) ~= "table" then return price end
    local add = FM.PicksMinUnit(rule, price)
    if not (add > 0) then return price end
    return math_ceil(price + add - EPSILON)
end

-- The highest cost per item c at which value (what one item brings, as the Profit check counts it) still earns the
-- minimum of rule: value - c >= FM.PicksMinUnit(rule, c). The % alone: c <= value / (1 + %); the amount alone: c <=
-- value - amount; both: the lower minimum passes when either holds (the larger c), the higher one when both hold (the
-- smaller c), their sum: c <= (value - amount) / (1 + %)
function FM.MaxCostFor(rule, value)
    local p = rule.pct and rule.pct / 100
    local byPct = p and value / (1 + p)
    local byAmount = rule.amount and value - rule.amount
    if byPct and byAmount then
        if rule.logic == "sum" then return (value - rule.amount) / (1 + p) end
        if rule.logic == "both" or rule.logic == "higher" then return math_min(byPct, byAmount) end
        return math_max(byPct, byAmount)
    end
    return byPct or byAmount or value
end

-- A pick's AH purchases at its dynamic snipe price: { [key] = price } and the uplift k, or nil when there is no room
-- (k <= 0: the plan's prices stand) or the pick carries no numbers for it (pick.snipeDyn, trade/picks/: its value per
-- item v, other = what the plan counted for all but its AH units, div = the items its cost is spread over, spend = its
-- AH purchases at their "up to" prices as the plan made them, FM.PickAHSpend). Every AH purchase of its plan (pick.buys:
-- its "up to", top) goes up by the same factor 1 + k, all its units at that price (the worst case): the cost per item
-- (other + spend x (1 + k)) / div stays at most FM.MaxCostFor(rule, v). spend and div are the plan's own units: a set
-- flip's purchases since its plan come off pick.buys later (ShowSet), never off them (review round 1 of PR 220: the
-- price rose by its units over the units left). k is at most FM.SNIPE_DYN_MAX_UPLIFT (FRV-607): a lower k only lowers
-- the cost, so the pick still earns its minimum (its amount on all its units together, FRV-635). A price is rounded down to a whole copper and never under its "up to"
function FM.PickSnipePrices(pick, rule)
    local d = type(pick) == "table" and pick.snipeDyn
    if type(d) ~= "table" or type(pick.buys) ~= "table" or type(rule) ~= "table" then return nil end
    local v, other, div, spend = tonumber(d.v), tonumber(d.other) or 0, tonumber(d.div), tonumber(d.spend)
    if not (v and div and div > 0 and spend and spend > 0) then return nil end
    -- the amount of the plan's Profit is of the whole pick (FRV-635): what its other units do not earn of it, spread
    -- over the units it is bought for (d.units; a flip's: all it lists)
    if rule.amount then
        local units = tonumber(d.units) or tonumber(pick.profitUnits) or tonumber(pick.listUnits) or 1
        rule = { pct = rule.pct, logic = rule.logic,
            amount = math_max(0, rule.amount - (tonumber(d.earned) or 0)) / math_max(1, units) }
    end
    local k = (FM.MaxCostFor(rule, v) * div - other) / spend - 1
    if not (k > 0) or k == math.huge then return nil end
    k = math_min(k, FM.SNIPE_DYN_MAX_UPLIFT)
    local prices = {}
    for _, b in ipairs(pick.buys) do
        if type(b.key) == "string" and type(b.top) == "number" then
            prices[b.key] = math_max(b.top, math_floor(b.top * (1 + k) + EPSILON))
        end
    end
    return prices, k
end

-- The plan's Profit minimum: the rule the plan shown was made with, else the Picks row's now
local function PlanProfit()
    local rule = FM.trade and FM.trade.pickProfit
    if type(rule) == "table" then return rule end
    return FM.PicksProfit and FM.PicksProfit() or {}
end

-- The table's targets ({ key, price, units } each, SnipeTargets) at the prices sent, changed in place: tabId = the tab
-- the click came from (its section), pick = the pick they are for (Picks), nil elsewhere; not those of a vendor share (shop,
-- trade/VendorSnipe.lua). Returns the targets
function FM.SnipeThrTargets(targets, tabId, pick)
    local section = FM.SnipeThrSection(tabId)
    if type(targets) ~= "table" or not section then return targets end
    -- a pick you added with your max prices (FRV-381): those, as they are
    if pick and pick.ownPrices then return targets end
    local rule = FM.SnipeThrRule(section)
    if rule == "dynamic" then
        local prices = pick and FM.PickSnipePrices(pick, PlanProfit())
        for _, t in ipairs(prices and targets or {}) do
            if prices[t.key] and prices[t.key] > t.price and not t.shop then t.price = prices[t.key] end
        end
        return targets
    end
    for _, t in ipairs(targets) do
        -- (a vendor share has an addition of its own, FRV-1319)
        t.price = t.shop and t.price or FM.SnipeThrPrice(t.price, rule)
        -- (the materials of a crafting station: together no more than one at the AH, FRV-1064)
        if t.cap then t.price = math_min(t.price, t.cap) end
    end
    return targets
end
