local _, FM = ...

-- What a craft's materials and tools cost and where they come from (all picks share the supply), and a pick's confidence
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local AH_CUT, FIRST_ITEM, FEW_AT_PRICE, STOCK_DAYS = PP.AH_CUT, PP.FIRST_ITEM, PP.FEW_AT_PRICE, PP.STOCK_DAYS
local EMPTY, M, Name, ORANGE = PP.EMPTY, PP.M, PP.Name, PP.ORANGE
local ItemCount, Ladder, NearMin, Yours, OwnedOf = PP.ItemCount, PP.Ladder, PP.NearMin, PP.Yours, PP.OwnedOf
local StockOf = PP.StockOf

---------------------------------------------------------------- material supply (shared by all picks)
-- A trial records what a plan would take: used[key] = units of others' auctions, stock[key] = your units,
-- made[key] = spare intermediates, madeAt[key] = their unit cost, fromMade[key] = of stock[key] the spare ones,
-- vendor[key], top[key] = highest AH price paid, crafted[key] = units of an intermediate the plan makes; for one it
-- buys, why (buyWhy[key], the newest bought run, the dearest: both ladders only climb): { at = what crafting its
-- units would have cost each, vs = what buying them cost each, secs = the seconds of crafting one unit it saves }
-- or { missing = the material that ran out for crafting them } or { cooldown = why its recipe's cooldown gives no
-- cast, FRV-520 } or { station = why it is crafted at no camp station now, gone, FRV-1003, FM.CampMats }; for one it
-- crafts, craftWhy[key] of the newest crafted run: { at, vs } (FRV-69, the line says how much dearer buying was). Trials
-- chain to a parent.

local function NewTrial(parent)
    -- short: the units of used that no listing at or under your max price holds now (FRV-381, Buy)
    -- cd: the recipe cooldowns it casts (FRV-520, FM.PicksCooldownWhy)
    -- ahCost: what its units of used were counted at, in sum by key (Buy: a unit at least at the material's reference
    -- price, FRV-196), for the sniper's dynamic price (FRV-558, FM.PickAHCounted)
    -- raised: the part of ahCost the units of the crafts before count more, by key (FRV-1143, Buy)
    -- secs: the seconds of crafting at each camp station, by its name (FRV-1004)
    return { parent = parent, used = {}, stock = {}, made = {}, madeAt = {}, fromMade = {}, vendor = {}, top = {},
        crafted = {}, buyWhy = {}, craftWhy = {}, short = {}, cd = {}, ahCost = {}, raised = {}, secs = {} }
end

local function Sum(trial, field, key)
    local n = 0
    while trial do
        n = n + (trial[field][key] or 0)
        trial = trial.parent
    end
    return n
end

local function Merge(dst, src)
    for _, field in ipairs({ "used", "stock", "made", "fromMade", "vendor", "crafted", "short", "ahCost", "raised", "secs" }) do
        for key, n in pairs(src[field]) do dst[field][key] = (dst[field][key] or 0) + n end
    end
    for key, u in pairs(src.top) do
        if not dst.top[key] or u > dst.top[key] then dst.top[key] = u end
    end
    -- src is always the newer trial: its reasons and its runs' unit cost replace the older ones
    for key, why in pairs(src.buyWhy) do dst.buyWhy[key] = why end
    for key, why in pairs(src.craftWhy) do dst.craftWhy[key] = why end
    for key, u in pairs(src.madeAt) do dst.madeAt[key] = u end
    for owner, recipe in pairs(src.cd or EMPTY) do
        if dst.cd and not dst.cd[owner] then dst.cd[owner] = recipe end
    end
end

-- Recipe cooldowns in a plan (FRV-520, trade/Cooldowns.lua): a recipe with a cooldown is crafted once while it is
-- ready, and one cast of a cooldown (a group's, shared by its recipes: the transmutes) serves one pick of the plan.
-- trial.cd[owner] = the recipe a trial casts it for (owner: FM.CooldownOwner, the character and the cooldown);
-- P.cooldownUsed[owner] = { key = the pick's item, recipe, set = your set or frozen pick's } once a pick has it

-- Why a craft of a recipe gets no cast in this plan, nil when one is free (or the recipe has no cooldown). trial: the
-- trial being planned (its chain counts), key: the pick's own item (its cast is no other pick's)
function FM.PicksCooldownWhy(craft, trial, key)
    if not FM.CraftCooldown then return nil end
    local secs, _, left = FM.CraftCooldown(craft, PP.P.now)
    if not secs then return nil end
    if PP.P.asked then PP.P.asked.clock = true end
    if left > 0 then return FM.CooldownReadyText(left) end
    local owner = FM.CooldownOwner(craft)
    local used = PP.P.cooldownUsed and PP.P.cooldownUsed[owner]
    if used and used.key ~= key then
        return string_format(used.set and "its cooldown is kept for your pick of %s (%s)"
            or "its cooldown is used by the plan's pick of %s (%s)", Name(used.key), tostring(used.recipe))
    end
    while trial do
        local by = trial.cd and trial.cd[owner]
        if by then return string_format("its cooldown is used by %s in this pick", tostring(by)) end
        trial = trial.parent
    end
    return nil
end

-- FRV-521: of the ready recipes of one cooldown group whose candidates gave a pick (a craft or wait of the plan's own,
-- not your set pick), only the one with the most profit per hour of its effective cooldown stays (FM.CooldownChoice:
-- profit = its Craft row's profit per craft); the others give none (picks[i] = nil) and reasons[i] names the winner.
-- out[i]: a pick Crafting diversity keeps out (FRV-364), no pick of the plan: it takes no part, so it leaves the cooldown
-- to the best of the others
function FM.PicksCooldownChoice(candidates, picks, reasons, out)
    if not FM.CooldownChoice then return end
    local entries, index = {}, {}
    for i, c in ipairs(candidates) do
        local pick = picks[i]
        if pick and not (out and out[i]) and c.kind == "craft" and not c.set and not c.stockOnly and (pick.kind == "craft" or pick.kind == "wait")
            and type(c.row.profit) == "number" and FM.CooldownOwner(c.row.craft) then
            entries[#entries + 1] = { craft = c.row.craft, profit = c.row.profit }
            index[#entries] = i
        end
    end
    if #entries < 2 then return end
    for j, lost in pairs(FM.CooldownChoice(entries, PP.P.now)) do
        local i = index[j]
        picks[i] = nil
        reasons[i] = FM.CooldownLostText(entries[lost.by].craft, lost.rate, lost.best)
    end
end

-- The unit cost of the plan's own spare units of a material: the newest run that made some
local function MadeAt(trial, key)
    while trial do
        if trial.madeAt[key] then return trial.madeAt[key] end
        trial = trial.parent
    end
    return nil
end

-- What one of your own units is worth: what it would sell for, never more than buying it
local function StockValue(key, buyUnit)
    local ladder = Ladder(key)
    local sellNet = ladder[1] and (ladder[1][1] - 1) * (1 - AH_CUT)
    if sellNet then return math_min(sellNet, buyUnit) end
    return buyUnit
end

-- Buy n units of a material: the AH ladder unit by unit while it is cheaper than the vendor, the rest at the
-- vendor. A unit under the material's reference price counts at the reference (FRV-196, FM.BatchRef), at most at
-- the vendor's price (the vendor is there when the cheap units are gone): the plan buys one scan's cheap units but
-- does not count on them; top keeps what the ladder asks (the buy step's "up to").
-- The reference is that of all this pick buys of the material so far (FRV-1143), in all that is listed, as its Craft row is
-- priced: the picks before it take the cheap units, which this one's ladder price tells, not their share of the 3 batches (a
-- pick would count at another price after each edit of another). A plan adds craft after craft, so a bigger batch can raise
-- what the units before count at: that goes into trial.ahCost and trial.raised, not into the cost returned, which is of
-- these n units (PlanCraft adds it to the plan)
-- A pick you added with your max prices (FRV-381, P.caps by material): no unit over its max price; what the AH does not
-- hold at or under it now counts at it (short: bought as it comes, the sniper's target) unless a vendor sells the
-- material, and the buy step's "up to" is your max price.
-- Returns what it costs, or nil when the AH runs out and no vendor sells it; nil too while a craft is judged on what you
-- hold alone (P.heldOnly, FRV-453: HeldCraft in FM.ComputePicks)
local function Buy(key, n, trial)
    if PP.P.heldOnly then return nil end
    local cost = 0
    local vendorUnit = FM.VendorUnit(key, false)
    local cap = PP.P.caps and PP.P.caps[key]
    -- never buy what you are selling yourself
    local ladder = Yours(key) > 0 and EMPTY or Ladder(key)
    -- the units of the picks before it, then those of this pick's crafts before
    local skip, short = PP.P.used[key] or 0, Sum(trial, "short", key)
    local before = Sum(trial, "used", key) - short
    local counted0 = Sum(trial, "ahCost", key) - short * (cap or 0)
    local ref = FM.BatchRef and FM.BatchRef(key, PP.P.view.t, ladder, before + n)
    local bought, again = 0, 0 -- again: what the crafts before count at in this batch
    for _, level in ipairs(ladder) do
        if n <= 0 or (cap and level[1] > cap) then break end
        local over = math_min(skip, level[2])
        local q = level[2] - over
        skip = skip - over
        if q > 0 then
            if vendorUnit and vendorUnit <= level[1] then break end
            local counted = (ref and ref > level[1]) and ref or level[1]
            if vendorUnit and counted > vendorUnit then counted = vendorUnit end
            local old = math_min(before, q)
            before, q, again = before - old, q - old, again + old * counted
            local take = math_min(q, n)
            if take > 0 then
                cost = cost + take * counted
                trial.used[key] = (trial.used[key] or 0) + take
                trial.ahCost[key] = (trial.ahCost[key] or 0) + take * counted
                if not trial.top[key] or level[1] > trial.top[key] then trial.top[key] = level[1] end
                n = n - take
                bought = bought + take
            end
        end
    end
    if again > counted0 + 1e-6 then
        trial.ahCost[key] = (trial.ahCost[key] or 0) + again - counted0
        trial.raised[key] = (trial.raised[key] or 0) + again - counted0
    end
    if n > 0 and cap and not vendorUnit then
        cost = cost + n * cap
        trial.used[key] = (trial.used[key] or 0) + n
        trial.ahCost[key] = (trial.ahCost[key] or 0) + n * cap
        trial.short[key] = (trial.short[key] or 0) + n
        bought, n = bought + n, 0
    end
    if cap and bought > 0 and (not trial.top[key] or cap > trial.top[key]) then trial.top[key] = cap end
    if n > 0 then
        if not vendorUnit then return nil end
        cost = cost + n * vendorUnit
        trial.vendor[key] = (trial.vendor[key] or 0) + n
    end
    return cost
end

-- Take n units of a material for a plan: your stock, then for a material you can craft, run by run crafting one run
-- (its materials from what is left of their ladders) or buying the same units next, by FM.CraftBeatsBuying (FRV-78:
-- the table chose one route for a batch of 5 crafts; a bigger plan reaches dearer units of either; FRV-69: buying
-- may cost more by the allowance of the crafting time it saves), else the cheaper of vendor and the AH ladder unit
-- by unit. Returns value, capital or nil.
local function Take(key, n, part, trial, depth)
    local value, capital = 0, 0
    local spare = Sum(trial, "made", key) - Sum(trial, "fromMade", key)
    local sk = FM.PicksStockKey(key)
    if PP.P.asked then PP.P.asked[sk] = true end -- (what the plan's picks left of it too, which StockOf is not asked for)
    if PP.P.edited then FM.EditedStock(key, sk) end
    local have = (PP.P.stockLeft[sk] or StockOf(key)) - Sum(trial, "stock", key) + Sum(trial, "made", key)
    if have > 0 then
        local take = math_min(have, n)
        trial.stock[key] = (trial.stock[key] or 0) + take
        -- the spare units of the plan's own crafts first, at what crafting them cost (the run that made them counted
        -- only its own units); the material line counts only the rest as yours
        local fromMade = math_min(take, math_max(0, spare))
        if fromMade > 0 then trial.fromMade[key] = (trial.fromMade[key] or 0) + fromMade end
        local own = StockValue(key, part.unit)
        value = value + (take - fromMade) * own + fromMade * (fromMade > 0 and MadeAt(trial, key) or own)
        n = n - take
    end
    if n <= 0 then return value, capital end
    local craft = depth < 1 and (part.src == "craft" and part or part.craftAlt)
    if craft and craft.parts then
        -- the units a run makes for sure (FRV-477: a Cooking intermediate with Master Chef buys for its sure yield)
        local makes = craft.sure or craft.makes or 1
        -- a recipe with a cooldown (FRV-520: a transmute's bar): one run while its cooldown is ready and no other pick
        -- or run of this one casts it, the rest bought
        local owner = FM.CooldownOwner and FM.CooldownOwner(craft)
        -- a recipe crafted at a camp station (FRV-1003, FM.CampMats): where the plan may craft it, or why it buys it
        local camp = PP.P.campMats or EMPTY
        local station, noStation = camp.of and camp.of[key], camp.no and camp.no[key]
        while n > 0 do
            local units = math_min(n, makes)
            -- one run crafted, against buying the units still needed, per unit: a run's spare units stay as made for
            -- the next crafts (a recipe that makes 3, a product that needs 1)
            local run = NewTrial(trial)
            local runValue, runCapital = 0, 0
            local missing
            local cooldown = owner and FM.PicksCooldownWhy(craft, trial)
            -- no station for it, or no time left there (FRV-1004); your own pick still crafts what nobody sells
            local refused = noStation
            if station and camp.room and Sum(trial, "secs", station.name) + station.cast > camp.room[station.name] then
                refused = { station = camp.full[station.name] .. ": no more crafts fit", full = camp.full[station.name] }
            end
            local none = cooldown or refused and not camp.soft
            if none then runValue = nil end
            for _, sub in ipairs(not none and craft.parts or EMPTY) do
                local v, c = Take(sub.key, sub.n, sub, run, depth + 1)
                if not v then
                    runValue, missing = nil, sub.key
                    break
                end
                runValue, runCapital = runValue + v, runCapital + c
            end
            local bought = NewTrial(trial)
            local cost = Buy(key, units, bought)
            local secs = craft.secs and craft.secs / makes -- seconds of crafting per unit (nil: not known)
            if runValue and (not cost or not refused and FM.CraftBeatsBuying(runValue / makes, cost / units, secs)) then
                run.parent = nil
                Merge(trial, run)
                -- false: nothing left to buy them (no reason in the line, the older run's no longer holds)
                trial.craftWhy[key] = cost and { at = runValue / makes, vs = cost / units } or false
                trial.crafted[key] = (trial.crafted[key] or 0) + makes
                if owner then trial.cd[owner] = craft.recipe or Name(key) end
                if station then trial.secs[station.name] = (trial.secs[station.name] or 0) + station.cast end
                if makes > units then
                    trial.made[key] = (trial.made[key] or 0) + makes - units
                    trial.madeAt[key] = runValue / makes
                end
                -- the units used now at their share of the run; the gold for the whole run goes out now
                value, capital = value + runValue * units / makes, capital + runCapital
            elseif cost then
                bought.parent = nil
                Merge(trial, bought)
                -- why the plan buys: what crafting these units would have cost against buying them, or what ran out
                -- (or its recipe's cooldown, FRV-520)
                trial.buyWhy[key] = cooldown and { cooldown = cooldown } or refused
                    or runValue and { at = runValue / makes, vs = cost / units, secs = secs } or { missing = missing }
                value, capital = value + cost, capital + cost
            else
                if refused and not cooldown then PP.P.campShort = { key = key, why = refused.station, full = refused.full } end
                PP.P.shortKey = missing or key -- (what nobody sells enough of, FRV-1211)
                return nil
            end
            n = n - units
        end
        return value, capital
    end
    local cost = Buy(key, n, trial)
    if not cost then
        PP.P.shortKey = key
        return nil
    end
    return value + cost, capital + cost
end

-- Craft one by one until the margin, the gold or the batch run out; sellAt = the price the units list at (row.sell,
-- or a wait's target price); anyMargin: an amount you set (FRV-188), which your minimum profit no longer cuts.
-- A craft that makes more on average than for sure (a Legacy perk's extra results, FRV-412, FM.CraftYieldAverage):
-- unitsCap counts the units its crafts make for sure, so the crafts and their materials are the ones of a sure yield
-- (FRV-477: an amount of 200 at 1 a craft buys the materials of 200 crafts); each run's profit is at the average, and
-- plan.bonus is the whole units the extra results add on average (0 for a sure yield)
-- The Profit of the Picks row: the % holds for each craft. Its amount is of the whole pick (FRV-635), which no craft alone
-- has to earn: one goes on while a craft earns more than its deposit (dep per unit), and EvaluateCraft checks the total.
-- With both checked and one enough, a plan whose next craft is under the % goes on for the amount only while the crafts
-- left can still reach it (extra: the units the pick has besides), P.pastPct then says so; P.byPct: planned by the %
-- alone, once the amount was not reached (EvaluateKind)
-- camp: the camp stations it crafts at (FM.CampMats, nil: not looked at). Its crafts there, its materials' too, fit into the
-- time the station has left (FRV-1004): the next one that does not ends the plan (stop "station", stopText); of your own
-- pick (soft) all are made, and its materials get what they leave
local function PlanCraft(row, cap, unitsCap, sellAt, anyMargin, dep, extra, camp)
    local makes = FM.CraftYield(row.craft) -- on average
    local sure = row.craft.makes or 1
    local sellNet = (sellAt or row.sell) * (1 - AH_CUT)
    local trial = NewTrial()
    -- its recipe's cooldown (FRV-520): this pick casts it, no material run of it again
    local owner = FM.CooldownOwner and FM.CooldownOwner(row.craft)
    if owner then trial.cd[owner] = row.craft.recipe or Name(row.key) end
    local plan = { runs = 0, value = 0, capital = 0, profit = 0, trial = trial }
    local maxRuns = math_floor(unitsCap / sure + 1e-9)
    PP.P.campMats = camp
    local at = camp and camp.room and camp.own
    local cast = at and FM.CampCast(row.craft) or 0
    if at and camp.soft then trial.secs[at] = maxRuns * cast end
    while plan.runs < maxRuns do
        local run = NewTrial(trial)
        if at and not camp.soft then
            if (trial.secs[at] or 0) + cast > camp.room[at] then
                plan.stop = "station"
                plan.stopText = camp.full[at] .. (plan.runs > 0 and ": no more crafts fit" or camp.others[at]
                    and ": the plan's other crafts there leave no time for it" or ": not one craft fits")
                break
            end
            run.secs[at] = cast
        end
        PP.P.campShort = nil
        local value, capital, ok = 0, 0, true
        for _, part in ipairs(row.parts) do
            local v, c = Take(part.key, part.n, part, run, 0)
            if not v then
                ok = false
                break
            end
            value, capital = value + v, capital + c
        end
        if not ok then
            local short = PP.P.campShort -- what its material's station says when nobody sells it either
            plan.stop = short and short.full and "station" or "materials"
            plan.short = not short and PP.P.shortKey or nil
            plan.stopText = short and (short.full and string_format("%s: no more %s can be crafted there, and none is for sale",
                short.full, Name(short.key)) or Name(short.key) .. " " .. short.why)
            break
        end
        local runProfit = sellNet * makes - value
        local stop = false
        if not anyMargin then
            local rule, unit = PP.P.profit, runProfit / makes
            local _, byPct = FM.PickEarns(rule, unit, value / makes)
            if not rule.amount or (PP.P.byPct and rule.pct) then
                stop = not byPct
            elseif rule.logic == "both" then
                stop = not byPct or unit <= dep
            elseif not (rule.pct and byPct) then
                stop = unit <= dep
                if rule.pct and not stop then
                    stop = plan.profit + (maxRuns - plan.runs) * runProfit + extra * unit < rule.amount
                    if not stop then PP.P.pastPct = true end
                end
            end
        end
        if stop then
            plan.stop = "margin"
            plan.tried = run -- the run that no longer earns it: what its materials would cost (FRV-133)
            break
        end
        -- what the crafts before it count more for in the bigger batch (Buy). It never turns this craft down: at that price
        -- it earns, so they do
        local raised = 0
        for _, more in pairs(run.raised) do raised = raised + more end
        if plan.capital + capital + raised > cap then
            plan.stop = "gold"
            break
        end
        run.parent = nil
        Merge(trial, run)
        plan.runs = plan.runs + 1
        plan.value = plan.value + value + raised
        plan.capital = plan.capital + capital + raised
        plan.profit = plan.profit + runProfit - raised
    end
    plan.items = plan.runs * sure
    plan.bonus = math_max(0, math_floor(plan.runs * (makes - sure) + 1e-9))
    return plan
end

---------------------------------------------------------------- tools

local function KeyOfName(name)
    if not PP.nameToKey then
        PP.nameToKey = {}
        for key, n in pairs(FM.R().names) do PP.nameToKey[n] = key end
    end
    return PP.nameToKey[name]
end

-- Tools a recipe needs (Tanning Rack, Sewing Machine): bought into the plan when you have none. A crafting station
-- (FRV-362, FM.CraftStations in trade/sources/CraftStations.lua) is yours when you learned its Blueprint or hold one at the skill it
-- asks for to be placed; one you hold without that skill is not bought again, its line is red (the color of FRV-246's
-- reputation line) and names the skill it misses. One the plan buys is an extra purchase (FRV-407): its line is orange,
-- like a tool that could not be checked. Candidates has already left out a recipe whose stations the Picks filters do
-- not let count. FRV-407: a station's price comes out of the pick's profit (st.cost); picks that need the same one
-- share it (P.stationGroup = { name, price, n, share }: the plan buys it once, each of the n picks pays share[craft],
-- the part of the price its score is of the group's, so none pays more than it brings; the first buys it), and a pick
-- whose station an earlier pick of the plan buys (P.stationBuyer) rides on it (st.ride: that pick's item and the
-- station's price). FRV-454: with "Include not learned crafting stations" checked a station
-- you lack can come from its Blueprint (FM.PicksBlueprintOf): when none is on the AH, or when the Blueprint over
-- LEARN_DAYS and one station's materials cost the pick less than one on the AH (never for a group's shared one, nor for
-- c, a recipe to level for); st.blueprint then, its cost (that charge) out of the profit, the Blueprint and the
-- materials in the gold it needs. FRV-522, FRV-532: a tool the client's data names by its items (trade/RequirementData.lua
-- FM.CRAFT_TOOL; the tool they belong to is the one trade/sources/CraftStations.lua FM.CraftRequirements named, craft.toolItems) is
-- checked by those items, not by its name among the items on the AH: any of them you hold (a Mithril Blacksmith Hammer
-- is a Blacksmith Hammer), no line. None: one that can never be bought (crafted: a Philosopher's Stone, bound on
-- pickup, made by a recipe) gets a red line "Needs a Philosopher's Stone: craft it once." and the confidence of a
-- station you lack with none on the AH; another is bought into the plan at the cheapest vendor price of its items
-- (FM.VendorUnit: ForeverArtisan's contacts, a merchant seen; else a vendor QuestieDB names at the client's buy price,
-- FM.CRAFT_TOOL_PRICE), else at the AH's lowest. A spell focus that stands in one place (craft.focusPlaces: the Black
-- Anvil) gets the orange line "Only at the Black Anvil (Blackrock Depths)." and that confidence; nothing is bought.
-- FRV-740: a station is used up when it is placed, so a learned Blueprint alone gives none: without one of yours (held, or
-- placed and still standing) the plan gets one, from the AH or crafted by its learned recipe, whichever is cheaper
-- (FM.PicksStationPrice), paid as above. Each station is an entry of st.list (trade/Stations.lua: pick.stations), and its
-- line among the reasons, { "t", its number }, is written when the tooltip shows it.
-- FRV-1003: the camp stations the materials it crafts itself need (camp.list, FM.CampMats) come after its own, each entry
-- with mat; one it gets costs the pick as its own does, and st.try = { [name] = why not } has it judged without it too
-- (EvaluateKind). A station another pick gets serves the material as well, without tying the picks together (st.matRide).
-- Returns their cost, a confidence factor, the names of the tools the plan buys and st = { cost, ride, price, name,
-- blueprint, list, tools = the bought ones that are no station, made = the stations it crafts, mats = the names of those
-- for its materials that it buys or crafts }
local function Tools(craft, reasons, c, camp)
    local cost, conf, bought, st = 0, 1, {}, { cost = 0, list = {}, tools = {}, made = {} }
    local stations = {}
    for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft, PP.P.toolsBought, not PP.P.ownStock) or EMPTY) do stations[s.name] = s end
    -- another character's recipe (FRV-892) uses the tools that character holds, yours only while everyone's stock counts;
    -- a tool an earlier pick buys the same (a station, once placed, serves whoever is near)
    local char = craft.other and craft.char or nil
    local function Has(key)
        if not char then return ItemCount(key) > 0 end
        local was = PP.P.holder
        PP.P.holder = char
        local n = OwnedOf(key)[1]
        PP.P.holder = was
        return n > 0 or not PP.P.ownStock and ItemCount(key) > 0
    end
    local function ToolBought(name) return PP.P.toolsBought[name .. "@" .. (PP.P.ownStock and char or "")] end
    local group = PP.P.stationGroup
    -- the station from its Blueprint (FRV-454): one your skill can place, for a pick that plans gold; none while the
    -- pick is judged again buying the one on the AH (P.noBlueprint, EvaluateKind)
    local function Blueprint(s)
        if PP.P.noBlueprint or not (c and c.kind ~= "level" and FM.PicksBlueprintOf) or (s.gap or 0) > 0 then return nil end
        return FM.PicksBlueprintOf(s, craft)
    end
    -- a station's entry and its line (FRV-740, trade/Stations.lua)
    local function Station(s, how, e)
        e = e or {}
        e.key, e.name, e.how = s.key, s.name, how
        local short = FM.StationShortText(s)
        if short ~= "" and not s.learned then e.short, e.gap = short, s.gap end
        st.list[#st.list + 1] = e
        reasons[#reasons + 1] = { "t", #st.list }
    end
    -- what one the pick crafts takes (FRV-1064), nil for one it buys
    local function Parts(s, how, of, ahPrice)
        return how == "craft" and FM.StationParts(FM.PicksCampRow(s, of), ahPrice, Ladder) or nil
    end
    local function UseBlueprint(s, bp, ahPrice)
        -- it beat one on the AH: when the pick fails with it, EvaluateKind judges it again buying that one
        if ahPrice then PP.P.blueprintOverAH = true end
        cost = cost + bp.price + bp.mats
        st.cost = st.cost + bp.cost
        st.price, st.name, st.blueprint = bp.cost, bp.name, bp
        st.made[#st.made + 1] = bp.name
        Station(s, "blueprint", { price = bp.mats, learn = bp.price, ah = ahPrice, parts = FM.StationParts(bp.row, ahPrice, Ladder) })
    end
    for _, name in ipairs(craft.tools or EMPTY) do
        local s = stations[name]
        local key = not s and KeyOfName(name) or nil
        local text = FM.StationName and FM.StationName(name) or ("a " .. name)
        local top = key and Ladder(key)[1]
        -- the share of a station its group pays (FRV-407)
        local shared = s and group and group.name == name
        -- its part: as much of the price as of the group's profit it brings (review round 1: never a pick at a loss)
        local part = shared and (group.share and group.share[craft] or group.price / group.n)
        -- a tool by its items (FRV-522, FRV-532), as FM.BuildSources named them for this tool; a focus in one place
        local items = not s and type(craft.toolItems) == "table" and craft.toolItems[name] or nil
        local place = not s and type(craft.focusPlaces) == "table" and craft.focusPlaces[name] or nil
        local held = false
        for _, id in ipairs(items or EMPTY) do held = held or Has(tostring(id)) end
        -- the cheapest of its items at a vendor (the contacts' price, else the client's buy price of one a vendor
        -- QuestieDB names sells), else on the AH: price, at a vendor
        local buyAt, atVendor
        if items and not items.crafted and not held then
            for _, id in ipairs(items) do
                local k = tostring(id)
                local unit = FM.VendorUnit and FM.VendorUnit(k)
                if not unit and FM.CRAFT_TOOL_PRICE and FM.CRAFT_TOOL_PRICE[id] and FM.QuestieSells and FM.QuestieSells(k) then
                    unit = FM.CRAFT_TOOL_PRICE[id]
                end
                if unit and (not atVendor or unit < buyAt) then buyAt, atVendor = unit, true end
            end
            for _, id in ipairs(atVendor and EMPTY or items) do
                local level = Ladder(tostring(id))[1]
                if level and (not buyAt or level[1] < buyAt) then buyAt = level[1] end
            end
        end
        if place then
            conf = conf * 0.8
            reasons[#reasons + 1] = { "n", place ~= "" and string_format("Only at the %s (%s).", name, place)
                or string_format("Only at %s.", text), ORANGE }
        elseif items and items.crafted then
            if not held then
                conf = conf * 0.8
                reasons[#reasons + 1] = { "n", string_format("Needs %s: craft it once.", text), "|cFFFF5555" }
            end
        elseif items and (held or ToolBought(name)) then
            -- you have one, or an earlier pick of the plan buys one
        elseif items and buyAt then
            cost = cost + buyAt
            bought[#bought + 1], st.tools[#st.tools + 1] = name, name
            reasons[#reasons + 1] = { "n", string_format("Needs %s: you have none, one is in the plan (%s%s).", text,
                M(buyAt), atVendor and " at a vendor" or ""), ORANGE }
        elseif items then
            conf = conf * 0.8
            reasons[#reasons + 1] = { "n", string_format("Needs %s: you have none, and none is on the AH or at a vendor now.",
                text), "|cFFFF5555" }
        elseif s and s.have and (s.own > 0 or s.placed) then
            Station(s, s.own > 0 and "held" or "placed") -- yours
        elseif s and s.own > 0 then
            Station(s, "short") -- you miss the skill to place it: another one would not help
        elseif s and PP.P.toolsBought[name] then
            -- one an earlier pick of the plan gets (FRV-407): this one rides on it (its group's: a share of its price)
            local buyer = PP.P.stationBuyer[name]
            -- (what it would pay itself: the cheapest of the AH's, its learned recipe's and its Blueprint's charge, FRV-454)
            local own, price = (Blueprint(s) or EMPTY).cost, FM.PicksStationPrice(s, craft)
            price = shared and group.price or (price and own and math_min(price, own)) or price or own
            if shared then
                st.cost = st.cost + part
            elseif buyer then
                st.ride, st.price, st.name = buyer, price or 0, name
            end
            Station(s, "ride", { price = price, from = buyer or nil, shared = shared and group.n or nil, part = part or nil })
        elseif s then
            local price, how, ahPrice = FM.PicksStationPrice(s, craft)
            local bp = not shared and Blueprint(s)
            if bp and not (price and price <= bp.cost) then
                UseBlueprint(s, bp, price)
            elseif price then
                cost = cost + price
                local names = how == "buy" and bought or st.made
                names[#names + 1] = name
                -- a station's price comes out of the profit (FRV-407): all of it, or its group's share
                st.cost = st.cost + (shared and part or price)
                st.price, st.name = price, name
                Station(s, how, { price = price, ah = how == "craft" and ahPrice or nil, shared = shared and group.n or nil,
                    part = part or nil, parts = Parts(s, how, craft, ahPrice) })
            elseif s.learned then
                Station(s, "make")
            else
                conf = conf * 0.8
                Station(s, "none")
            end
        elseif ToolBought(name) or (key and Has(key)) then
            -- you have one
        elseif top then
            cost = cost + top[1]
            bought[#bought + 1], st.tools[#st.tools + 1] = name, name
            reasons[#reasons + 1] = { "n", string_format("Needs %s: you have none, one is in the plan (%s).", text, M(top[1])), ORANGE }
        else
            conf = conf * 0.8
            reasons[#reasons + 1] = { "n", "Needs " .. name .. " (could not check if you have one).", ORANGE }
        end
    end
    for _, m in ipairs(camp and camp.list or EMPTY) do
        local s, e = m.s, { mat = m.key, mats = m.more }
        if s.own > 0 and s.gap > 0 and not s.learned then
            Station(s, "short", e) -- (your own pick, P.campYes)
        elseif s.own > 0 or s.placed then
            Station(s, s.own > 0 and "held" or "placed", e)
        elseif PP.P.toolsBought[s.name] then
            e.price, e.from, st.matRide = FM.PicksStationPrice(s, m.craft), PP.P.stationBuyer[s.name] or nil, true
            Station(s, "ride", e)
        else
            local price, how, ahPrice = FM.PicksStationPrice(s, m.craft)
            if price then
                cost, st.cost = cost + price, st.cost + price
                st.price, st.name = st.price or price, st.name or s.name
                local names = how == "buy" and bought or st.made
                names[#names + 1] = s.name
                st.mats = st.mats or {}
                st.mats[#st.mats + 1] = s.name
                st.try = st.try or {}
                st.try[s.name] = FM.CampCostText(s.name, price)
                e.price, e.ah, e.paid = price, how == "craft" and ahPrice or nil, true
                e.parts = Parts(s, how, m.craft, ahPrice)
            end
            if not price and not s.learned then conf = conf * 0.8 end
            Station(s, price and how or s.learned and "make" or "none", e)
        end
    end
    return cost, conf, bought, st
end

---------------------------------------------------------------- confidence

-- How far a pick's numbers can be trusted (FRV-103): an item's first batch x 0.9 (FRV-956), buyers estimated from older
-- records behind a first batch x 0.6, little price history x 0.7, listings over 125% of usual ("maybe cornered") x 0.6, estimated prices x 0.8, stock
-- listed by others over 4 days of buyers x 0.85, a material of the plan with under 10 units within 5% of its
-- cheapest price x 0.9 (trial: the plan's purchases), a learned craft it makes (trial) in profit on under 80% of its
-- weighted week x 0.85 (FRV-750; without a week nothing). A price swing over 30% is a note, no factor: the share that
-- sells in Expected and the batch carry what your own record says. sell: what its units count at
local function Confidence(row, d, b, saturation, notes, trial, sell)
    local c = 1
    if b.source == "first" and not d.commodity then
        c = c * FIRST_ITEM.CONF
        notes[#notes + 1] = "not sold by you yet"
    end
    if b.source == "first" and d.source == "estimated" then
        c = c * 0.6
        notes[#notes + 1] = "buyers estimated from older records"
    end
    local base = row.usual or row.sell
    if (row.avgN or 0) >= 3 and row.rawMin and row.rawMax and base and base > 0 then
        local vol = (row.rawMax - row.rawMin) / base
        if vol > 0.3 then notes[#notes + 1] = string_format("price swung %d%% in 3 days", math_floor(vol * 100 + 0.5)) end
    else
        c = c * 0.7
        notes[#notes + 1] = "little price history"
    end
    if row.capped and row.usual and row.capped > FM.WEEK.CORNERED * row.usual then
        c = c * 0.6
        notes[#notes + 1] = string_format("listings now at %s+, usual %s: maybe cornered, counted at %s", M(row.capped),
            M(row.usual), M(sell or row.sell))
    end
    if saturation > STOCK_DAYS then
        c = c * 0.85
        notes[#notes + 1] = string_format("%.0f days of stock listed", saturation)
    end
    if row.approx then
        c = c * 0.8
        notes[#notes + 1] = "some prices estimated"
    end
    if trial then
        local few = {}
        for key, n in pairs(trial.used) do
            if n > 0 and NearMin(key) < FEW_AT_PRICE then few[#few + 1] = Name(key) end
        end
        if few[1] then
            table_sort(few)
            c = c * 0.9
            notes[#notes + 1] = string_format("few %s at this price", table_concat(few, ", "))
        end
        local short = row.learned and FM.RecipeWeek and FM.WeekShort(FM.RecipeWeek(row))
        if short then
            c = c * FM.WEEK.CONF
            notes[#notes + 1] = short
        end
    end
    return c
end

-- Handed on to the files after this one
PP.NewTrial, PP.PlanCraft, PP.KeyOfName, PP.Tools, PP.Confidence = NewTrial, PlanCraft, KeyOfName, Tools, Confidence
