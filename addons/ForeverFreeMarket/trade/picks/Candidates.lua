local _, FM = ...

-- The shopping list of a pick and the steps that buy its materials, and waiting for a better price (WaitInfo)
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local AH_CUT, DIP, FRESH, FRESH_MINUTES, TARGET = PP.AH_CUT, PP.DIP, PP.FRESH, PP.FRESH_MINUTES, PP.TARGET
local MIN_GAIN, MISS_LOSS, CHEAP_MATERIALS, MISS_PRICE = PP.MIN_GAIN, PP.MISS_LOSS, PP.CHEAP_MATERIALS, PP.MISS_PRICE
local WAIT_TABLE, FLOOD, EMPTY, M, Signed, Name = PP.WAIT_TABLE, PP.FLOOD, PP.EMPTY, PP.M, PP.Signed, PP.Name
local Count, DayOf, GREY = PP.Count, PP.DayOf, PP.GREY
local Earns, Ladder, OthersListed, NearMin, StockOf = PP.Earns, PP.Ladder, PP.OthersListed, PP.NearMin, PP.StockOf
local StockWhere = PP.StockWhere

---------------------------------------------------------------- candidates

local function ShortWhere(where)
    return where and (where:match("^([^,]+)") or where) or "a vendor"
end

-- What a pick's plan does with each material, the data of its tooltip's Materials section (FRV-68, ui/RowTips.lua
-- formats it: "your 20", "from the mailbox 90", "buy 112 up to 2s 29c", "buy 84 at 45c", "craft 28"), by key, for the
-- row's materials and the materials of the ones it crafts: { stock = your units outside the mail, where = "bags" /
-- "bank" / "bags and bank", mail = your units in the mailbox (FRV-309), chars = the units on your other characters and
-- charNames = theirs, "Bankalt and Miner" (FRV-11), own = all you hold, taken = { { rank, n } } the earlier picks of the
-- plan that use your units (FRV-98), ah = units bought on the AH, top = the dearest AH price (your max price for a pick
-- you added, FRV-381), short = the units of ah not on the AH at or under your max price now,
-- vendor = units bought at a vendor, vendorUnit, barterPct = your Bartering's discount on it (FRV-477), craft = units
-- crafted, craftWhy = { at, vs } (FRV-69), and for a row material it buys: buyWhy = { at, vs, secs }, { missing = key } or
-- { cooldown = why } (FRV-520), noCraft (trade/calc/, FRV-78) }. crafter: another character's recipe (FRV-12): its
-- own units first, as its steps take them, named from your side (FRV-354)
local function MaterialPlan(row, trial, crafter)
    local plan = {}
    -- (a part the trial wrote nothing into is missing, FRV-1220)
    local stock, fromMade, used, top = trial.stock or EMPTY, trial.fromMade or EMPTY, trial.used or EMPTY, trial.top or EMPTY
    local short, vendor, crafted = trial.short or EMPTY, trial.vendor or EMPTY, trial.crafted or EMPTY
    local craftWhy, buyWhy = trial.craftWhy or EMPTY, trial.buyWhy or EMPTY
    local function describe(key)
        local e = plan[key]
        if e then return e end
        e = {}
        plan[key] = e
        local fromStock = (stock[key] or 0) - (fromMade[key] or 0)
        if fromStock > 0 then
            -- what waits in your mail on its own (FRV-309) and what is on your other characters, by their names (FRV-11)
            -- (after the units the picks before it use, FRV-337)
            local _, mail, _, onChars, chars, _, outside = StockWhere(fromStock, key, nil, true, crafter, true)
            local rest = fromStock - mail - onChars
            if rest > 0 then e.stock, e.where = rest, outside ~= "" and outside or "bags and bank" end
            if mail > 0 then e.mail = mail end
            if onChars > 0 then e.chars, e.charNames = onChars, chars end
        end
        local taken = PP.P.taken[FM.PicksStockKey(key)]
        if taken and taken[1] then
            e.taken = {}
            for i, t in ipairs(taken) do e.taken[i] = { rank = t.rank, n = t.n } end
        end
        e.own = StockOf(key)
        if (used[key] or 0) > 0 then e.ah, e.top = used[key], top[key] end
        if (short[key] or 0) > 0 then e.short = short[key] end
        if (vendor[key] or 0) > 0 then
            -- barterPct: your Bartering's discount on the vendor's price, in percent (FRV-477)
            local unit, offer = FM.VendorUnit(key, false)
            e.vendor, e.vendorUnit, e.barterPct = vendor[key], unit, FM.BarterPct and FM.BarterPct(offer) or nil
        end
        if (crafted[key] or 0) > 0 then e.craft, e.craftWhy = crafted[key], craftWhy[key] or nil end
        return e
    end
    for _, part in ipairs(row.parts) do
        local e = describe(part.key)
        -- why the plan buys one it could craft: what crafting would have cost, what ran out, why it cannot be crafted
        if (e.ah or 0) + (e.vendor or 0) > 0 then e.buyWhy, e.noCraft = buyWhy[part.key], part.noCraft end
        local craft = part.src == "craft" and part or part.craftAlt
        if (e.craft or 0) > 0 and craft and craft.parts then
            for _, sub in ipairs(craft.parts) do describe(sub.key) end
        end
    end
    return plan
end

local function MainPurchase(trial)
    local bestKey, bestSpent
    local top = trial.top or EMPTY
    for key, n in pairs(trial.used or EMPTY) do
        local spent = n * (top[key] or 0)
        if not bestSpent or spent > bestSpent then bestKey, bestSpent = key, spent end
    end
    return bestKey
end

-- What a plan buys per item, the biggest spend first: { key, ah = units, top = highest AH price, vendor = units, cost =
-- what its AH units count at in its Invest, in sum (FRV-722: what a unit it gets from another pick saves it) }
local function Purchases(trial)
    local byKey, list = {}, {}
    local function Entry(key)
        local e = byKey[key]
        if not e then
            e = { key = key, ah = 0, vendor = 0, spent = 0 }
            byKey[key] = e
            list[#list + 1] = e
        end
        return e
    end
    local top, ahCost = trial.top or EMPTY, trial.ahCost or EMPTY
    for key, n in pairs(trial.used or EMPTY) do
        if n > 0 then
            local e = Entry(key)
            e.ah, e.top, e.cost = n, top[key], ahCost[key]
            e.spent = e.spent + n * (top[key] or 0)
        end
    end
    for key, n in pairs(trial.vendor or EMPTY) do
        if n > 0 then
            local e = Entry(key)
            e.vendor = n
            e.spent = e.spent + n * (FM.VendorUnit(key, false) or 0)
        end
    end
    table_sort(list, function(a, b)
        if a.spent ~= b.spent then return a.spent > b.spent end
        return a.key < b.key
    end)
    return list
end

-- What a trial's AH units were counted at in the plan's cost, in sum (FRV-558: the rest of a craft pick's cost is what
-- its dynamic snipe price keeps as the plan counts it)
function FM.PickAHCounted(trial)
    local n = 0
    for _, cost in pairs(type(trial) == "table" and trial.ahCost or EMPTY) do n = n + cost end
    return n
end

-- What the sniper gets from a pick (FRV-44, Shift-click and the row menu of the market table): its AH purchases,
-- { key, ah = units, top = highest AH price }, the biggest spend first; purchases at a vendor stay out
local function AHBuys(trial)
    local list = {}
    for _, e in ipairs(Purchases(trial)) do
        if e.ah > 0 and e.top then list[#list + 1] = { key = e.key, ah = e.ah, top = e.top } end
    end
    return list
end

-- What a pick's AH purchases cost at their "up to" prices, every unit at its top (FRV-558: the spend of the sniper's
-- dynamic price, recorded with pick.buys before a set flip's units bought since its plan come off them, ShowSet)
function FM.PickAHSpend(buys)
    local n = 0
    for _, b in ipairs(type(buys) == "table" and buys or EMPTY) do
        if type(b.ah) == "number" and type(b.top) == "number" and b.ah > 0 then n = n + b.ah * b.top end
    end
    return n
end

---------------------------------------------------------------- shopping list (FRV-79)
-- What a row click of the market table lists on the Buy tab: only what you would buy at the AH (FRV-503,
-- ui/table/Actions.lua).

-- The AH materials of a craft: an intermediate you make replaced by its materials (two levels deep, as the table
-- prices them), vendor materials never; "last" = an AH material none of which is listed right now
local function CraftMaterials(parts, add)
    for _, m in ipairs(parts or EMPTY) do
        if m.src == "craft" and m.parts then
            CraftMaterials(m.parts, add)
        elseif m.src ~= "vendor" then
            add(m.key)
        end
    end
end

-- kind "pick": a pick's row (pick.shopping, the AH purchases of its plan); "craft": a craft or recipe row of the
-- Craft and Learn tabs (the pattern of a recipe to learn while the AH sells it, FRV-1333, or the items its vendor is paid
-- in, then its AH materials, never the item);
-- anything else (Flip, vendor resells, an item without a craft): the item itself. Item keys, each once; list.pattern = the
-- recipe's pattern among them: { key, craft, cheaper = who sells or teaches it for less (FM.PatternCheaper) }
function FM.ShoppingList(kind, row)
    local list, seen = {}, {}
    local function add(key)
        if type(key) == "string" and not seen[key] then
            seen[key] = true
            list[#list + 1] = key
        end
    end
    local function addPattern(key, of)
        if not key then return end
        add(key)
        list.pattern = { key = key, craft = of.craft, cheaper = FM.PatternCheaper(of) }
    end
    if kind == "pick" and row.shopping then
        local key, of = FM.PickPattern(row)
        addPattern(key, of)
        -- (one its character has by now is not bought again)
        local held = of and FM.PatternHeld(of.craft)
        for _, k in ipairs(row.shopping) do
            if k ~= held then add(k) end
        end
    elseif kind == "craft" and row.parts then
        addPattern(FM.RowPattern(row), row)
        -- or the items its vendor is paid in (FRV-533: 15 Carved Centaur Totem)
        for _, c in ipairs(row.learned == false and row.learnItems or EMPTY) do add(c.key) end
        CraftMaterials(row.parts, add)
        -- a material without any price stops the pricing: it and the reagents after it, unless a vendor sells them
        if row.missing and row.craft then
            local priced = {}
            for _, m in ipairs(row.parts) do priced[m.key] = true end
            for _, g in ipairs(row.craft.reagents or EMPTY) do
                if not priced[g.key] and not FM.VendorUnit(g.key, false) then add(g.key) end
            end
        end
    else
        add(row.key)
    end
    return list
end

-- FM.AtVendor (trade/Places.lua) for a pick's step. Which vendor is the nearest changes with where you are: noted, so a pick
-- kept from an earlier plan names the one of now (FRV-770)
function FM.PicksAtVendor(...)
    if PP.P and PP.P.asked then PP.P.asked[{ ... }] = true end
    return FM.AtVendor(...)
end

-- FM.LearnWays (trade/Places.lua) for a plan: whose trainer or vendor is the nearest is noted the same way (FRV-1321)
function FM.PicksLearnWays(craft, open)
    if PP.P and PP.P.asked then PP.P.asked[{ learn = craft }] = true end
    return FM.LearnWays(craft, open)
end

-- One purchase as a step: "buy 144 Heavy Leather up to 2s 75c", "buy 20 Salt at Tamar (Trade District, 5c each)": the
-- vendor nearest to the character that buys (char; nil: the logged-in one), "at vendor (5c each)" when none is known
-- (FRV-649, FRV-650: FM.AtVendor, trade/Places.lua). shared: what it says of the other picks that buy it there, behind the
-- item's name (FRV-1212; nil: nothing)
local function BuyText(e, char, shared)
    local text = string_format("buy %s %s%s", Count(e.ah + e.vendor), Name(e.key), e.vendor > 0 and shared or "")
    if e.vendor <= 0 then return text .. (e.top and " up to " .. M(e.top) or "") end
    local unit, offer = FM.VendorUnit(e.key, false)
    local atVendor = FM.PicksAtVendor(e.key, unit, offer, char)
    if e.ah > 0 then
        return text .. string_format(": %s up to %s, %s %s", Count(e.ah), M(e.top), Count(e.vendor), atVendor)
    end
    return text .. " " .. atVendor
end

-- The buy step of a craft: the main purchase, the rest counted ("(+3 more)"; the tooltip lists them)
local function BuyStep(trial, tools, char)
    local buys = Purchases(trial)
    if not buys[1] then
        return tools[1] and ("buy " .. table_concat(tools, ", ")) or nil
    end
    local more = #buys - 1 + #tools
    return BuyText(buys[1], char) .. (more > 0 and string_format(" (+%d more)", more) or "")
end

-- Learning a recipe as a step: at a trainer or vendor, or its pattern bought on the AH; a vendor's price with your
-- Bartering names the discount (FRV-477: "learn at Drac Roughcut (90s, -10%)"), one paid in items names them (FRV-533:
-- "learn at Muuran (15 Carved Centaur Totem, 44s)"), a price seen at another vendor has a "~" (FRV-1321)
local function LearnStep(c)
    if c.ah then return string_format("buy the recipe on the AH (%s), learn it", M(c.learnCost)) end
    local cost = (c.route and c.route.approx and "~" or "") .. M(c.learnCost)
    if c.paidIn then return string_format("learn at %s (%s, %s)", ShortWhere(c.where), c.paidIn, cost) end
    return string_format("learn at %s (%s%s)", ShortWhere(c.where), cost,
        FM.BarterSuffix and FM.BarterSuffix(c) or "")
end
FM.PicksLearnStep = LearnStep -- trade/picks/Ahead.lua

-- Why a candidate got no gold in its first reading: one pick's share of the plan does not pay for one unit of it
-- (the reasons are kept from the first pass, where nothing is spent yet; a plan planned again with the places it filled,
-- FRV-240, names its larger share)
local function NoGold()
    if PP.P.places > 1 then
        -- with a dynamic count (FRV-268) you do not set the count
        if PP.P.dynamic then
            return string_format("one pick's share (%s) does not pay for it: a bigger budget in the Picks row", M(PP.P.perPick))
        end
        return string_format("one pick's share (%s) does not pay for it: fewer picks or a bigger budget in the Picks row", M(PP.P.perPick))
    end
    return string_format("the plan's gold (%s) does not pay for it", M(PP.P.budgetLeft))
end

---------------------------------------------------------------- waiting (FRV-103)

-- What the materials of one unit usually cost: each material of the recipe at the smaller of its usual price (median
-- daily low, last week) and its vendor price, one without a usual price at its price now
local function CostUsual(row)
    local total = 0
    for _, part in ipairs(row.parts or EMPTY) do
        local usual = PP.P.usual[part.key]
        if usual == nil then
            usual = FM.UsualNow and FM.UsualNow(part.key, PP.P.now) or false
            PP.P.usual[part.key] = usual
        end
        local unit = usual or nil
        local vendor = FM.VendorUnit(part.key, false)
        if vendor and (not unit or vendor < unit) then unit = vendor end
        total = total + part.n * (unit or part.unit or 0)
    end
    return total / FM.CraftYield(row.craft) -- per unit, at the average yield (FRV-412)
end

-- Whether waiting for the price beats listing now (FRV-103). The cheapest price of others p is at most 85% of the
-- usual price U (row.usual), a record of the last 24h saw it at 95% of U or more ("fresh": waiting holds until 24h
-- after that record, freshUntil), and the wait table gives the chance P48 that it is back within 2 days and the hours
-- that takes, by the share of the listed units at the dip price (dipShare) and a flood of listings, an item of 10g and
-- more by how far it fell (WAIT_TABLE.DEAR, FRV-748). gain = what listing later at T (95% of U) earns over listing now,
-- less the risk that the price does not come back.
-- alone (FRV-748): the cost per unit now of a craft or a recipe to learn that earns too little now, so there is no
-- listing now to weigh the wait against. With a weighted week (of the listings,
-- FM.ListedWeek, FRV-1291: p and U are listings too) it may wait from 95% of U down, while p is at least 70% of
-- the week's price, the week is in profit on 80% and its price earns your minimum at that cost; a miss then sells at p
-- (miss 1, w.alone), and EvaluateCraft asks the minimum of the two outcomes. Without a week a learned craft keeps the
-- rule above, a recipe to learn never waits
-- Returns { pays, U, p, T, P48, hours, gain, dipShare, flood, freshUntil, stale, miss, alone, week, why (why a wait alone
-- is none), also (the same, behind the reason that it earns too little now) }, or nil (no usual price from all 7 days, FRV-781;
-- nothing listed)
local function WaitInfo(row, d, alone)
    local U = row.usual
    local ladder = Ladder(row.key)
    if not U or U <= 0 or not FM.UsualFullWeek(row) or not ladder[1] then return nil end
    local p = ladder[1][1]
    local w = { U = U, p = p, T = math_floor(TARGET * U), miss = MISS_PRICE }
    local week = alone and FM.ListedWeek and FM.ListedWeek(row) or nil
    if alone and not week and not row.learned then return w end
    if p > (week and WAIT_TABLE.SHALLOW or DIP) * U then return w end
    if week and p < WAIT_TABLE.FLOOR * week.sell then
        w.why = string_format("the price fell to %d%% of its week: no dip, a new level", math_floor(p / week.sell * 100))
        return w
    end
    local freshAt = FM.SeenAt(d.day, FRESH * U)
    if not freshAt then
        w.stale = true
        return w
    end
    w.freshUntil = FM.EPOCH + (freshAt + FRESH_MINUTES) * 60
    local listed = OthersListed(row.key)
    w.dipShare = listed > 0 and NearMin(row.key) / listed or 0
    w.flood = (d.avgQty and listed >= FLOOD * d.avgQty) and true or false
    local band = w.dipShare < 0.05 and 0 or (w.dipShare < 0.25 and 1 or 2)
    local cell = WAIT_TABLE[d.commodity and "commodity" or "item"][band * 2 + (w.flood and 2 or 1)]
    local fell = p > DIP * U and (p >= WAIT_TABLE.HIGH_FROM * U - 1e-6 and WAIT_TABLE.HIGH or WAIT_TABLE.MID) or WAIT_TABLE.DEEP
    local class = fell[U >= WAIT_TABLE.DEAR and "dear" or "cheap"]
    if class and (fell ~= WAIT_TABLE.DEEP or class[1] < cell[1]) then cell = class end
    w.P48, w.hours = cell[1], cell[2]
    if week then
        w.alone, w.miss, w.week = true, 1, week
        w.also = FM.WeekShort(week) or not Earns(week.sell * (1 - AH_CUT) - alone, alone)
            and "its price of the last week earns too little too" or nil
        w.pays = not w.also
        return w
    end
    w.gain = w.P48 * (w.T / p - 1) - (1 - w.P48) * MISS_LOSS
    w.pays = w.gain >= MIN_GAIN
    return w
end

local function Pct(x)
    return math_floor(x * 100 + 0.5)
end

-- "estimated 12h, 81% within 2 days"
local function WaitChance(w)
    return string_format("estimated %dh, %d%% within 2 days", w.hours, Pct(w.P48))
end

-- When waiting ends at the latest: "06:52 today", "06:52 tomorrow", "06:52 on 11/25"
local function WhenText(t)
    if PP.P.asked then PP.P.asked.clock = true end
    local days = DayOf(t) - PP.P.today
    local clock = date("%H:%M", t)
    if days == 0 then return clock .. " today" end
    if days == 1 then return clock .. " tomorrow" end
    if days == -1 then return clock .. " yesterday" end -- a past time (FRV-248: the plan of a Dip pick)
    return clock .. " on " .. FM.FormatDate(t, true)
end

-- The wait step: "wait until the price is 17s 52c (estimated 12h, 81% within 2 days; waits until 06:52 tomorrow at
-- the latest)"
local function WaitStep(w)
    return string_format("wait until the price is %s (%s; waits until %s at the latest)", M(w.T), WaitChance(w),
        WhenText(w.freshUntil))
end

-- Why a craft in a dip is no pick: "wait, craft later: the price is 24% under usual and comes back in about 10h (about
-- 84% within 2 days, measured on the author's realm); the materials cost more than 15% over their usual cost now"
local function WaitLater(w, cheap)
    return string_format("wait, craft later: the price is %d%% under usual and comes back in about %dh (about %d%% "
        .. "within 2 days, measured on the author's realm); %s", Pct(1 - w.p / w.U), w.hours, Pct(w.P48),
        cheap and string_format("crafting now would not pay at %s", M(w.T))
            or string_format("the materials cost more than %d%% over their usual cost now", Pct(CHEAP_MATERIALS - 1)))
end

-- The tooltip section "Why wait": the price now against the usual one, the units at the low price, the chance, the
-- materials now against their usual cost, what listing now would earn (sellNow, at sellAt), and when the wait ends
local function WaitLines(list, row, w, costNow, costUsual, sellNow, sellAt)
    list[#list + 1] = { "h", "Why wait", "wait" }
    -- the price now and the usual one in one line (FRV-547): "Price now: 9s 10c, usual 14s (35% under)"
    list[#list + 1] = { "l", "Price now", string_format("%s, usual %s (%d%% under)", M(w.p), M(w.U), Pct(1 - w.p / w.U)) }
    list[#list + 1] = { "l", "At the low price", string_format("%s of %s listed%s", Count(NearMin(row.key)),
        Count(OthersListed(row.key)), w.flood and ", more listed than usual" or "") }
    -- the chance is FM.FLIP.WAIT's or WAIT_TABLE's, measured on the author's realm: an estimate on another (FRV-428;
    -- the help says so, FRV-547 left the grey tail out)
    list[#list + 1] = { "l", "Back at " .. M(w.T), string_format("estimated %dh, about %d%% within 2 days", w.hours,
        Pct(w.P48)) }
    if costNow and costUsual and costUsual > 0 then
        list[#list + 1] = { "l", "Materials", string_format("%s now, %s usually (%d%%)", M(costNow), M(costUsual),
            Pct(costNow / costUsual)) }
    end
    if sellNow then list[#list + 1] = { "l", "Listing now", Signed(sellNow) .. GREY .. "  at " .. M(sellAt or row.sell) .. "|r" } end
    -- the units of a Dip (FRV-135): the flip rule's wait
    if w.dip then
        list[#list + 1] = { "n", "A Dip: judged again by each plan until the price is back.", GREY }
        return
    end
    -- when the wait ends (the price was last back at 95% of usual a day before; then the pick is judged again at that
    -- moment's price, as Craft and sell or a held stock)
    list[#list + 1] = { "n", string_format("Waits until %s at the latest, then it is judged again.", WhenText(w.freshUntil)),
        GREY }
end

-- Handed on to the files after this one
PP.ShortWhere, PP.MaterialPlan, PP.MainPurchase, PP.Purchases = ShortWhere, MaterialPlan, MainPurchase, Purchases
PP.AHBuys, PP.BuyText, PP.BuyStep, PP.LearnStep, PP.NoGold = AHBuys, BuyText, BuyStep, LearnStep, NoGold
PP.CostUsual, PP.WaitInfo, PP.Pct, PP.WhenText, PP.WaitStep = CostUsual, WaitInfo, Pct, WhenText, WaitStep
PP.WaitLater, PP.WaitLines = WaitLater, WaitLines
