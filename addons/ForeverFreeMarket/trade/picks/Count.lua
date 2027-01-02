local _, FM = ...

-- How many picks a plan has (FM.PicksCount), the state of a pass (StartPass) and the plan's work over the frames
-- (FM.ComputePicks)
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local PICK_SLOTS, MIN_SCORE, MAX_PICKS, COUNT = PP.PICK_SLOTS, PP.MIN_SCORE, PP.MAX_PICKS, PP.COUNT
local RATE_FLOOR, CIRC_PCT, FIRST_PCT, SNAPSHOT_LAG = PP.RATE_FLOOR, PP.CIRC_PCT, PP.FIRST_PCT, PP.SNAPSHOT_LAG
local FEED_LAG, EMPTY, DayOf = PP.FEED_LAG, PP.EMPTY, PP.DayOf
local ItemCount, DepositShares, Yours, OwnedOf = PP.ItemCount, PP.DepositShares, PP.Yours, PP.OwnedOf
local SellableOf = PP.SellableOf

---------------------------------------------------------------- how many picks (FRV-268)

-- The plan with n places as the readings tell it (each candidate judged on its own with the whole budget: gold, what
-- it invests; score; brings, that before the Confidence counts again, in gold (nil: the score); min, the least gold it is a
-- pick with): total score, places filled, gold left, the largest pick's
-- gold and the plan's seconds (FRV-368: its picks' at the gold they end with). Places are filled as the plan fills
-- them (the share is the gold left over the places still open, the best rate of the Picks formula with the
-- quarter-share floor: score per gold for theta 0 or nil, score / (gold^(1 - theta) x seconds^theta) else), then the
-- gold left goes in equal parts to the picks that can use more. slow: as a pick's, the first one is FM.PicksFirst's. into: a table that gets the picks, { r, take } each
-- (FRV-952)
function COUNT.Simulate(budget, readings, n, theta, free, into)
    local USED_UP = COUNT.USED_UP
    theta = tonumber(theta) or 0
    local left, taken, picks = budget, {}, {}
    local minScore = math_max(MIN_SCORE, 0.01 * budget / n)
    local placed = 0 -- Crafting diversity (FRV-364): readings with place taken, at most free (nil: no limit)
    for place = 1, n do
        local share = left / (n - place + 1)
        local best, bestRate, bestTake, first, firstRate, firstTake
        for i, r in ipairs(readings) do
            if not taken[i] and share + 0.5 >= r.min and not (r.place and not r.held and free and placed >= free) then
                local take = math_min(r.gold, share)
                local score = r.gold > 0 and r.score * take / r.gold or r.score
                local brings = r.brings and (r.gold > 0 and r.brings * take / r.gold or r.brings) or score
                if brings >= minScore then
                    local rate
                    if theta > 0 then
                        rate = score / (math_max(take, RATE_FLOOR * share, 1) ^ (1 - theta)
                            * math_max(1, COUNT.Seconds(r, take)) ^ theta)
                    else
                        rate = score / math_max(take, RATE_FLOOR * share, 1)
                    end
                    if not best or rate > bestRate then best, bestRate, bestTake = i, rate, take end
                    rate = rate * (r.slow or 1)
                    if not first or rate > firstRate then first, firstRate, firstTake = i, rate, take end
                end
            end
        end
        if not best then break end
        if first ~= best and bestTake + firstTake > left + 0.5 then best, bestTake = first, firstTake end
        taken[best] = true
        if readings[best].place then placed = placed + 1 end
        left = left - bestTake
        picks[#picks + 1] = { r = readings[best], take = bestTake }
    end
    -- the gold left goes to the picks that can use more, in equal parts (the passes of FRV-240 with the flow back of FRV-268)
    for _ = 1, 4 do
        local open = 0
        for _, p in ipairs(picks) do
            if p.r.gold - p.take > 0.5 then open = open + 1 end
        end
        if open == 0 or left < USED_UP * budget then break end
        local part = left / open
        for _, p in ipairs(picks) do
            local more = math_min(part, p.r.gold - p.take)
            if more > 0.5 then p.take, left = p.take + more, left - more end
        end
    end
    local total, largest, secs = 0, 0, 0
    for _, p in ipairs(picks) do
        total = total + (p.r.gold > 0 and p.r.score * p.take / p.r.gold or p.r.score)
        if p.take > largest then largest = p.take end
        secs = secs + COUNT.Seconds(p.r, p.take)
    end
    if into then
        for i, p in ipairs(picks) do into[i] = p end
    end
    return total, #picks, left, largest, secs
end

-- A reading's seconds at a take of its gold (FRV-368): the fixed ones and the growing ones for that share of its size
function COUNT.Seconds(r, take)
    local grow = tonumber(r.grow) or 0
    return (tonumber(r.fixed) or 0) + (r.gold > 0 and grow * take / r.gold or grow)
end

-- The number of picks for a budget: n (1 to most) and why ("empty", "all", "gold", "small", "spread", "most", "time").
-- readings = { { gold, score, min, fixed, grow, place } } in copper and seconds; free (Crafting diversity, FRV-364): at
-- most this many readings with place in a plan (nil: no limit). Only an n whose plan fills all n places
-- counts. theta (the Picks formula, FRV-368) 0 or nil (Maximize PPG): the fewest places that keep COUNT_KEEP of the best
-- total; over 0 (Optimized profit, Maximize PPH): the count with the highest total / (SESSION + its seconds)^theta, the
-- fewest places on a tie. Then for every theta up to SPREAD_MOST places while the plan keeps SPREAD_KEEP of the best
-- total and its largest pick takes SPREAD_STEP of the budget less. "time": one more place would have been filled, but
-- the formula did not take it (theta over 0 only; "gold" and "small" are Maximize PPG's)
function FM.PicksCount(budget, readings, most, theta, free)
    local COUNT_KEEP, SPREAD_MOST, SPREAD_KEEP, SPREAD_STEP, USED_UP = COUNT.KEEP, COUNT.SPREAD_MOST, COUNT.SPREAD_KEEP,
        COUNT.SPREAD_STEP, COUNT.USED_UP
    most = math_max(1, math_min(MAX_PICKS, most or MAX_PICKS))
    readings = type(readings) == "table" and readings or EMPTY
    theta = tonumber(theta) or 0
    local T, F, L, G, S, best = {}, {}, {}, {}, {}, 0
    for n = 1, most + 1 do
        T[n], F[n], L[n], G[n], S[n] = COUNT.Simulate(budget, readings, n, theta, free)
        if n <= most and F[n] == n and T[n] > best then best = T[n] end
    end
    if budget <= 0 or not readings[1] then return 1, "empty" end
    -- FRV-282: candidates, but no count whose plan fills every place (a few small picks: each place's minimum score, 1%
    -- of the budget over the places, is more than they earn at few places, and more places stay empty). The count is
    -- the most places any count fills, and the minimum score that of the fewest places that fill them (the third value:
    -- the places it is counted over; the readings' own floor, most, when none fills one), so the plan keeps every
    -- candidate that is a pick at that floor (his plan with Auto-refresh after five of its flips were bought was empty)
    if best <= 0 then
        local fill, floorN = 0, most
        for n = 1, most do
            if F[n] > fill then fill, floorN = F[n], n end
        end
        return math_max(1, fill), "all", floorN
    end
    local n
    if theta > 0 then
        -- the Picks formula (FRV-368): the plan's profit against its time, the session's included
        local bestJ
        for i = 1, most do
            if F[i] == i then
                local j = T[i] / (COUNT.TIME.SESSION + S[i]) ^ theta
                if not bestJ or j > bestJ then n, bestJ = i, j end
            end
        end
    else
        for i = 1, most do
            if F[i] == i and T[i] >= COUNT_KEEP * best then n = i; break end
        end
    end
    local few = n
    for i = few + 1, math_min(SPREAD_MOST, most) do
        if F[i] == i and T[i] >= SPREAD_KEEP * best and G[i] <= G[n] - SPREAD_STEP * budget then n = i end
    end
    if n > few then return n, "spread" end
    if n >= most then return n, "most" end
    if F[n + 1] <= n then return n, "all" end
    if theta > 0 then return n, "time" end
    if L[n] < USED_UP * budget then return n, "gold" end
    return n, "small"
end

-- One candidate's reading for the count (FRV-268): what it invests, its score and the least gold it is a pick with
-- (nothing for a pick that invests nothing; all of it for an Underpriced flip or a Buy-out, which buy whole price
-- levels, and for a recipe to learn, whose price comes first; else one craft's or one unit's gold), and its seconds
-- (FRV-368, FM.PickSeconds: fixed, and grow with its size)
function COUNT.Reading(c, pick)
    local gold = math_max(0, pick.invest or 0)
    local least = 0
    if gold > 0 then
        if (pick.kind == "flip" and pick.flipKind ~= "dip") or c.kind == "learn" then
            least = gold
        elseif pick.kind == "craft" or pick.kind == "wait" then
            least = gold / math_max(1, pick.runs or 1)
        elseif pick.kind == "vendor" or pick.kind == "flip" then
            least = gold / math_max(1, pick.amount or 1)
        end
    end
    -- the amount of the Profit is of the whole pick (FRV-635): the gold that earns it, unless the % is enough for it
    local rule, new = PP.P and PP.P.profit, tonumber(pick.profitNew)
    if gold > 0 and rule and rule.amount and new and new > 0
        and not (rule.pct and rule.logic ~= "both" and FM.PickEarns({ pct = rule.pct }, pick.unitProfit, pick.unitCost)) then
        least = math_max(least, gold * math_max(0, math_min(1, (rule.amount - (pick.profitAll - new)) / new)))
    end
    local fixed, grow = pick.secsFixed, pick.secsGrow
    if not (fixed and grow) then fixed, grow = FM.PickSeconds(pick, c) end
    return { gold = gold, score = math_max(0, pick.score or 0), brings = math_max(0, pick.brings or pick.score or 0), min = least,
        fixed = fixed, grow = grow, slow = pick.slow }
end

-- R.dipWaits entries of 1.76.0 to 1.76.3 (FRV-248), keyed by the item alone without k: moved to their key@character
-- (review round 3 of PR 109: builds that wrote them were synced into the game); one already there wins
function FM.MendDipWaits(dips)
    if type(dips) ~= "table" then return end
    local old = {}
    for id, e in pairs(dips) do
        if type(id) == "string" and type(e) == "table" and e.k == nil and type(e.c) == "string" then old[#old + 1] = id end
    end
    for _, id in ipairs(old) do
        local e = dips[id]
        dips[id] = nil
        if not id:find("@", 1, true) and dips[id .. "@" .. e.c] == nil then
            e.k = id
            dips[id .. "@" .. e.c] = e
        end
    end
end

-- The state of one pass (P) from its context: the view, the sources, your listings, the Picks filters and the budget
-- over the picks the plan has at most. Returns the budget (funds, with whose gold) and the gold. A pick made again after
-- an edit (FRV-188, FM.ReplanPicks) is made as of the plan's own moment: ctx.asOf (its time: purchases and crafts since
-- are progress), ctx.owned (your bags and bank as it read them, out.pickOwned) and ctx.funds (its budget and gold)
local function StartPass(ctx)
    PP.nameToKey = nil
    FM.SyncPauses() -- a frozen pick another character hid or showed again (FRV-627)
    local s = FM.GetSettings()
    -- your auctions seen before the latest snapshot are checked against it (Yours); the Market Data's knows none as yours
    local lag = ctx.view.source == "api" and FEED_LAG or SNAPSHOT_LAG
    local listings, listInfo = FM.OwnListings(ctx.view.t and not ctx.view.pack and ctx.view.t - lag or nil)
    -- a plan made again after an edit (FRV-188, review round 1 of PR 90): your listings as the plan read them (a pick
    -- whose crafts you posted since must not lose its batch to its own listing)
    local listed = type(ctx.listed) == "table" and type(ctx.listed.listings) == "table" and ctx.listed or nil
    if listed then listings, listInfo = listed.listings, listed.info end
    -- the Picks filters (and its Rarities, FRV-278) are inputs of the plan: the next one uses a change (FM.PlanWaits)
    local filters = FM.TableFilters("picks")
    PP.P = { view = ctx.view, sources = ctx.sources, now = ctx.now, nowMinutes = ctx.nowMinutes, today = DayOf(ctx.now),
        demand = {}, owned = {}, stockLeft = {}, taken = {}, used = {}, toolsBought = {}, listings = listings,
        counted = type(ctx.counted) == "table" and ctx.counted or {}, -- the tools you hold (ItemCount)
        stationBuyer = {}, -- the item of the pick that buys each crafting station of the plan (FRV-407, Tools)
        cooldownUsed = {}, -- the recipe cooldowns the plan's picks cast (FRV-520, FM.PicksCooldownWhy)
        -- the camp station each character places (FRV-952) and the crafting there (FRV-1004)
        camp = { at = {}, by = {}, left = {}, chosen = {}, options = {}, secs = {}, ahead = {}, wanted = {} },
        listInfo = listInfo, yours = listed and type(listed.yours) == "table" and listed.yours or {},
        book = ctx.book or FM.ListingsRecord(ctx.nowMinutes), usual = {}, deposits = ctx.deposits or DepositShares(),
        filters = filters, noStock = filters.noStock and true or false, level = FM.PlayerLevel(), prof = FM.TableProf(s),
        -- the character whose recipes count (FRV-622): FM.CHAR_ALL or a character's key; me: the logged-in one
        char = FM.TableChar(s), me = FM.PlayerName(),
        -- a pick uses only its crafter's stock (FM.PicksHolder) unless "Stock of all characters" is checked; that box is
        -- off while "Exclude stock for crafting" is checked
        ownStock = filters.allStock ~= true or filters.noStock == true,
        profit = FM.PicksProfit(s), -- the minimum profit: the Picks row's Profit (FRV-126, FRV-635)
        paid = {}, -- what your units of an item cost you, by key and units (HeldUnit, FRV-134)
        hidden = FM.HiddenPicks(ctx.now), -- the picks you hid for a time (FRV-193, FRV-627, trade/PickState.lua)
        least = {}, -- the item tooltip's cost info of an item you hold (SellAtLeastNote, FRV-134)
        want = {}, -- what each set pick still makes or buys of your number, by key (FRV-188)
        removed = {}, -- the items you removed from this plan (FRV-188, Remove from Picks)
        soldBack = type(ctx.soldBack) == "table" and ctx.soldBack or {}, -- FM.PicksSoldBack of the plan before (FRV-792)
        answers = {}, -- what your items answer, by stock key (FRV-770)
        timing = ctx.timing } -- the run its evaluations are counted in (/ffm perf, FRV-564)
    for key in pairs(type(ctx.removed) == "table" and ctx.removed or EMPTY) do PP.P.removed[key] = true end
    -- a plan made again as of its own moment (FRV-188): its reads of your bags and bank (an item it never read is read
    -- now, less what was bought of it since, OwnedOf)
    if type(ctx.owned) == "table" then PP.P.owned = ctx.owned end
    PP.P.asOf = type(ctx.asOf) == "number" and ctx.asOf or nil
    PP.P.planTook = PP.P.asOf and type(ctx.frozenTook) == "table" and ctx.frozenTook or nil -- (FM.ApplyShown)
    -- the craft picks an automatic plan carries over (FRV-104, FM.PickCarry), with what you crafted of each since (as of
    -- the plan's moment for a plan made again: the crafts after it are its progress)
    if type(ctx.carry) == "table" then
        PP.P.carry = {}
        for key, c in pairs(ctx.carry) do
            -- done: its progress (at the sure yield for a craft that makes more on average, c.sure, FRV-477); units: what
            -- its crafts made, the extra units included (the ones of them you hold are listed with it)
            local sure = tonumber(c.sure)
            local done = FM.CraftedSince and FM.CraftedSince(key, c.since, sure, true, c.char) or 0
            local units = sure and FM.CraftedSince and FM.CraftedSince(key, c.since, nil, true, c.char) or done
            if PP.P.asOf and FM.CraftedSince then
                local later = math_max(c.since, PP.P.asOf)
                done = math_max(0, done - FM.CraftedSince(key, later, sure, true, c.char))
                if sure then units = math_max(0, units - FM.CraftedSince(key, later, nil, true, c.char)) else units = done end
            end
            PP.P.carry[key] = { target = c.target, since = c.since, held = c.held or 0, done = done, units = units, keep = c.keep, char = c.char }
        end
    end
    -- the budget (FM.PlanFunds as of the pass's start, or the one its first look had) over Y = the picks the plan has at
    -- most; Step gives each pick its share of what is left
    local funds, gold = ctx.funds, nil
    if type(funds) == "table" and type(funds.budget) == "number" then
        gold = tonumber(funds.gold) or (FM.PicksGold(filters.allGold))
    else
        funds, gold = FM.PlanFunds(PP.P.now, s)
    end
    PP.P.budget = funds.budget
    PP.P.budgetLeft = PP.P.budget
    -- the gold the plan's purchases and its listings' deposits fit in (FRV-250): your gold (all your characters' with
    -- Gold of all characters), or no limit with "Allow a budget over your gold" (the plan is sized as if you
    -- had the budget)
    PP.P.goldLeft = funds.over and math.huge or math_max(0, tonumber(funds.gold) or tonumber(gold) or 0)
    PP.P.goldAhead = 0 -- what your set picks still to come need with their deposits (Step sets it, review round 2 of PR 108)
    -- "Let the plan choose the number of picks" (FRV-268): a later pass of the plan and a plan made again after an edit keep the plan's
    -- way and count (ctx.dynamic, ctx.slots, ctx.countWhy); a new plan reads the setting, and while it is on Y is
    -- provisional until FM.ComputePicks has chosen the count
    if ctx.dynamic ~= nil then PP.P.dynamic = ctx.dynamic == true else PP.P.dynamic = FM.PicksDynamic and FM.PicksDynamic() or false end
    PP.P.countWhy = PP.P.dynamic and type(ctx.countWhy) == "string" and ctx.countWhy or nil
    -- the Picks formula (FRV-368): theta, how much a pick's time counts in the order (Rate) and the count; a later pass
    -- and a plan made again after an edit keep the plan's (ctx.formula), as they keep its count
    PP.P.formula = COUNT.THETA[ctx.formula] and ctx.formula or (FM.PicksFormula and FM.PicksFormula()) or "optimized"
    PP.P.theta = COUNT.THETA[PP.P.formula] or 0
    local slots = tonumber(ctx.slots) or tonumber(s.tableInvestPicks)
    PP.P.slots = slots and math_max(1, math_min(MAX_PICKS, math_floor(slots))) or PICK_SLOTS
    -- the places this pass shares the budget over (FRV-240): Y, or for a plan planned again the places the pass before
    -- filled; keep = its picks that could not use more, by key, with what they invested (they keep their size)
    local again = type(ctx.again) == "table" and ctx.again or nil
    PP.P.pass = again and again.pass or 1
    PP.P.places = again and math_max(1, math_min(PP.P.slots, again.places or PP.P.slots)) or PP.P.slots
    PP.P.keep = again and type(again.keep) == "table" and again.keep or {}
    if again and again.camp then PP.P.camp.chosen, PP.P.camp.options = again.camp.chosen, again.camp.options end
    PP.P.limited = {} -- this pass's own picks that could not use more gold (CanUseMore)
    PP.P.perPick = PP.P.budget / PP.P.places
    PP.P.rateShare = PP.P.budget / PP.P.slots -- the order's floor (Rate) stays one share of Y in every pass
    -- the smallest score stays 1% of one share of Y: a plan planned again keeps the picks it found. A dynamic count
    -- may count it over more places than its picks (FRV-282, ctx.minSlots: FM.PicksCount's third value)
    PP.P.minSlots = math_max(PP.P.slots, math_min(MAX_PICKS, math_floor(tonumber(ctx.minSlots) or PP.P.slots)))
    PP.P.minScore = math_max(MIN_SCORE, 0.01 * PP.P.budget / PP.P.minSlots)
    -- "share of C/24h" (settings panel): the most of an item's daily circulation one pick may add to the AH
    local circPct = tonumber(s.tableCircPct)
    PP.P.circShare = (circPct and math_max(1, math_min(100, circPct)) or CIRC_PCT) / 100
    -- "first batch" (settings panel, FRV-71): the most of a commodity's C/24h a pick plans without sales of yours
    local firstPct = tonumber(s.tableFirstPct)
    PP.P.firstShare = (firstPct and math_max(1, math_min(100, firstPct)) or FIRST_PCT) / 100
    -- the thresholds of "Exclude already listed items" in use (FRV-389, ListedOut): read once per plan
    PP.P.listedOn = { count = s.tableListedCountOn ~= false, value = s.tableListedValueOn == true,
        share8 = s.tableListedShare8On ~= false, share24 = s.tableListedShare24On == true,
        any = s.tableListedLogic == "any" } -- one reached is enough (FRV-1087)
    -- Crafting diversity (FRV-364): your listed crafted items (FM.PostedCrafted), counted once per pass; nil while there
    -- is no limit (0) or the plan crafts nothing (Exclude crafting). new = the plan's own new craft items so far (used of
    -- them), set = the items your set picks craft new (reserved places: your edit wins), FM.ComputePicks keeps them
    local limit = tonumber(filters.craftDiversity) or 0
    if limit > 0 and not filters.noCraft then
        local counted, n, crafted = {}, 0, FM.CraftedKeys and FM.CraftedKeys() or EMPTY
        for key in pairs(type(PP.P.listings) == "table" and PP.P.listings or EMPTY) do
            if type(key) == "string" and Yours(key) > 0 and FM.PostedCrafted and FM.PostedCrafted(key, crafted) then
                counted[key] = true
                n = n + 1
            end
        end
        PP.P.diversity = { limit = limit, counted = counted, n = n, new = {}, used = 0, set = {}, reserved = 0 }
    end
    return funds, gold
end

-- The share of the plan step a planning pass reports for the loader over the tables (FRV-479): pass (1 to 4, FRV-240)
-- fills its own slice of the step with fill (its places filled, 0 to 1). The first pass 0 to 0.7, each later one half
-- of what is left (0.7 to 0.85, 0.85 to 0.925, ...): a plan planned again goes on from where the pass before ended
function FM.PlanPassShare(pass, fill)
    pass = math_max(1, math_floor(tonumber(pass) or 1))
    fill = math_max(0, math_min(1, tonumber(fill) or 0))
    local from = pass == 1 and 0 or 1 - 0.3 * 0.5 ^ (pass - 2)
    local to = 1 - 0.3 * 0.5 ^ (pass - 1)
    return from + (to - from) * fill
end

-- A plan judges every candidate several times over (a few hundred evaluations, about 1 ms each in the game), so it is
-- spread over frames, candidate by candidate (FRV-570; until 1.178 a frame held a whole look at them, up to 0.4 s). Its
-- work (FM.PlanPass) is one coroutine: it stops between two candidates when the frame's time is up (FM.PlanBreak) and
-- goes on there in the next one. Lua 5.1 cannot leave a pcall like this, so an evaluation is never cut. What it reads,
-- it reads as of its start; where its frames end changes nothing of the plan:
--   * its state P is only there while it works: between its frames it waits here, untouched by what else judges a pick
--     meanwhile (an edit, FM.ReplanPicks; a tooltip)
--   * the gold, your listings and deposits are read at its start, the units you hold once per item (OwnedOf, ItemCount).
--     When your bags, bank or mail changed between two frames, those units are read again: one that came or left (not
--     bought since, a purchase is the picks' progress, OwnedOf) starts the plan again, at most FM.PLAN_RESTARTS times
--   * given up (ctx.alive says no, FRV-568; asked by FM.NextFrame) its coroutine is dropped. It writes into out alone,
--     which nothing shows before done(), and what it saves (R.dipWaits, the plan log) it saves in the piece that ends
--     with done()
FM.PLAN_RESTARTS = 3

-- Between two pieces of a plan's work: the rest waits for the next frame once this one's time is up. step: between two of
-- its steps, where it waits also without the client's clock (FM.FrameTimeLeft: nil), one step a frame
function FM.PlanBreak(step)
    local left = FM.FrameTimeLeft()
    if left == false or (step and not left) then coroutine.yield() end
end

-- Whether units the waiting plan (its state) has read are others now
function FM.PlanUnitsMoved(state)
    local outer, owned, counted, holder = PP.P, state.owned, state.counted, state.holder
    PP.P = state
    PP.P.owned, PP.P.counted, PP.P.holder = {}, {}, nil
    local moved = false
    for key, was in pairs(owned) do
        -- (another character's own units, FM.PicksStockKey, do not change while you play this one)
        local now = not key:find("@", 1, true) and OwnedOf(key)
        for i = 1, now and 8 or 0 do moved = moved or now[i] ~= was[i] end
    end
    for key, was in pairs(counted) do moved = moved or ItemCount(key) ~= was end
    PP.P.owned, PP.P.counted, PP.P.holder = owned, counted, holder
    PP.P = outer
    return moved
end

-- Makes the plan into out, then done(): within the call when the frame has the time for it, else over the next frames.
-- An error in its first piece is the caller's; one in a later frame is reported and ends it with done(error). ctx as
-- FM.PlanPass takes it, with alive (whether the plan is still wanted), timing (its run, /ffm perf) and onStep
function FM.ComputePicks(out, ctx, done)
    local work, state, starts, own
    local bags, bank, mail -- the tables your units were read from (FM.StockTables: a change makes new ones)
    local function Tables()
        if FM.StockTables then return FM.StockTables() end
    end
    local function Start()
        work, state, starts = coroutine.create(FM.PlanPass), nil, (starts or 0) + 1
        own = setmetatable({}, { __index = ctx }) -- what it has read for its passes: another start reads it anew
        bags, bank, mail = Tables()
    end
    local function Moved()
        local nowBags, nowBank, nowMail = Tables()
        if nowBags == bags and nowBank == bank and nowMail == mail then return false end
        bags, bank, mail = nowBags, nowBank, nowMail
        return FM.PlanUnitsMoved(state)
    end
    local function Piece()
        local outer = PP.P
        PP.P = state
        local ok, err = coroutine.resume(work, out, own)
        state, PP.P = PP.P, outer
        if not ok then return err or "the plan stopped" end
        if coroutine.status(work) == "dead" then return nil, true end
    end
    local function Later()
        -- (between two planning passes there is no state: the next one looks)
        if state and starts <= FM.PLAN_RESTARTS and Moved() then Start() end
        local err, over = Piece()
        if err then
            if geterrorhandler then geterrorhandler()(err) end
            return done(err)
        end
        if over then return done() end
        FM.NextFrame(Later, ctx.timing, ctx.alive)
    end
    Start()
    local err, over = Piece()
    if err then error(err, 0) end
    if over then return done() end
    FM.NextFrame(Later, ctx.timing, ctx.alive)
end

-- The crafts whose finished units a later plan still lists (FRV-792, out.pickSoldBack, passed on as ctx.soldBack): { [key] =
-- { cost = what the materials of one unit brought sold back, units = of its whole pick, char = its crafter } } of the
-- picks made from held materials alone (one out of scope too: you may craft it all the same), and those of the plan
-- before while you hold or list units of them
function FM.PicksSoldBack(picks)
    local out = {}
    for key, e in pairs(PP.P.soldBack) do
        FM.PicksHolder(e.char)
        if SellableOf(key) > 0 or Yours(key) > 0 then out[key] = e end
    end
    FM.PicksHolder(nil)
    for _, p in ipairs(picks) do
        if p.soldBack and p.unitCost then
            out[p.key] = { cost = p.unitCost, units = p.profitUnits or p.target or 0, char = p.char }
        end
    end
    return out
end

-- Handed on to the files after this one
PP.StartPass = StartPass
