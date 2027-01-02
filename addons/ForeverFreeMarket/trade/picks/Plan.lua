local _, FM = ...

-- The plan itself: FM.PlanPass, one function (over the size limit, tests/fixtures/size_limits.txt)
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local MIN_SCORE, MAX_PICKS, COUNT, MAX_SHOWN = PP.MIN_SCORE, PP.MAX_PICKS, PP.COUNT, PP.MAX_SHOWN
local MAX_LEVEL, EMPTY, M, GREY, ORANGE = PP.MAX_LEVEL, PP.EMPTY, PP.M, PP.GREY, PP.ORANGE
local DepositShares = PP.DepositShares
local Clock = PP.Clock
local Candidates, DEPOSIT_SHORT, IsGoldShort = PP.Candidates, PP.DEPOSIT_SHORT, PP.IsGoldShort
local ShareRefused, GoldFree, Evaluate = PP.ShareRefused, PP.GoldFree, FM.PicksTried
local Rate, LogPlan, Commit, Finish, Totals = PP.Rate, PP.LogPlan, PP.Commit, PP.Finish, PP.Totals
local OutsideNote, ShortReason = PP.OutsideNote, PP.ShortReason
local ShowSet = PP.ShowSet
local StartPass = PP.StartPass

-- The work of a plan (FM.ComputePicks runs it, as a coroutine).
-- ctx = { view, sources, now, nowMinutes, carry (FRV-104), set = FM.SetPickList() (FRV-188), soldBack = the pickSoldBack of
-- the plan before (FRV-792), and for a plan made again
-- after an edit asOf, owned, funds, removed; light: a plan that is held is read again (FRV-768, FM.PlanPin) }. A plan that fills fewer places than Y with gold left is planned again
-- (FRV-240): this function once more, as a step of its own, with ctx.again = { pass, places (the places it filled), keep
-- (its picks that could not use more), short (why the first pass had fewer picks than Y), camp (FRV-952) }; out has the last
-- pass's picks. A plan none of whose picks came to need the station chosen for a character is made anew with the next one
-- (FRV-952): ctx.root = the ctx it began with, ctx.campTried, ctx.campSkip = what is out of the choice, ctx.passes = the
-- passes before
function FM.PlanPass(out, ctx)
    local Break, light = FM.PlanBreak, ctx.light
    FM.VendorsNewPass() -- its steps name the vendors nearest to where you are now (FRV-650)
    -- FRV-282: the plan picks of the plan shown (FM.trade) before this plan is made, for out.pickLeft; read once, in the
    -- first pass (a later pass's ctx inherits it), and copied: a plan made again after an edit writes into FM.trade
    -- itself (review round 1 of PR 112)
    if ctx.beforePicks == nil then
        local shown = type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or nil
        local list = {}
        for _, p in ipairs(shown or EMPTY) do
            -- (a completed pick that leaves is no pick dropped, FRV-626)
            if type(p) == "table" and not p.extra and type(p.key) == "string" and not FM.PickDone(p) then list[#list + 1] = p.key end
        end
        ctx.beforePicks = shown and list or false
    end
    -- the plan's frames belong to the run of the pass that makes it (ctx.timing: core/Timing.lua, /ffm perf, FRV-564)
    if not light then FM.TimingCount(ctx.timing, "plans") end
    -- the next step in the same frame while it has time left (FRV-567)
    local function NextStep(fn)
        Break(true)
        return fn()
    end
    -- your listings' record and deposits are read from the logs: each a piece of its own, kept by the plan's later passes
    if not ctx.book then
        ctx.deposits = DepositShares()
        Break()
        ctx.book = FM.ListingsRecord(ctx.nowMinutes)
        Break()
    end
    local funds, gold = StartPass(ctx)
    Break()
    FM.HideTimer() -- a hidden pick's time ends: the plan is made again with it (FRV-627)
    out.pickGold = gold
    out.pickFunds = funds -- the summary line and its tooltip: which budget, whose gold
    out.pickProfit = PP.P.profit -- and the minimum profit it planned with (FRV-126)
    -- what a plan made again after an edit starts from (FRV-188): this plan's moment, what it carried over, what you
    -- removed from it
    out.pickNow, out.pickCarry, out.pickRemoved = PP.P.asOf or PP.P.now, ctx.carry, PP.P.removed
    out.pickListed = { listings = PP.P.listings, info = PP.P.listInfo, yours = PP.P.yours } -- your listings as this plan read them
    -- the set picks this pass could not plan at all: their numbers end (trade/calc/ drops them and says why)
    out.pickSetDropped = {}
    if light then PP.P.light, PP.P.places = true, light.places or PP.P.places end

    local why = {}
    -- a plan that is held judges its picks out of scope again only where what they read changed (FRV-770)
    local Judged = light and FM.PicksJudge or Evaluate
    local candidates, fresh = nil, {}
    if light then
        -- (FRV-769) those of the rows outside the plan whose units changed wait for the last look (SomethingNew)
        local asks = {}
        for _, keys in ipairs({ light.only, light.changed }) do
            for key in pairs(keys) do asks[key] = true end
        end
        candidates = {}
        for _, c in ipairs(Candidates(out, why, Break, asks)) do
            local list = light.only[c.row.key] and candidates or fresh
            list[#list + 1] = c
        end
    else
        candidates = Candidates(out, why, Break)
    end
    local cache, first = {}, {}
    local chosen, levels = {}, {}
    local taken = {}
    local judged = false -- the first readings are taken: each candidate on its own, with one pick's share of the gold
    local chosenKey = {} -- the items of this pass's picks so far
    local doneIn = {} -- your completed picks (FRV-626), by their places: shown between the plan's, part of none of it
    -- The number the plan's i-th pick shows: the completed picks before it count too
    local function ShownRank(i)
        local at, d = 0, 1
        for _ = 1, i do
            while doneIn[d] and doneIn[d].frozenPos <= at + 1 do at, d = at + 1, d + 1 end
            at = at + 1
        end
        return at
    end

    -- Crafting diversity (FRV-364, P.diversity): a pick that crafts (Craft and sell, Craft and wait, a recipe to learn)
    -- an item that is neither among your listed crafted items nor a new craft of the plan so far takes a place. Stock
    -- picks (they list what you hold), vendor resells and flips never do
    local function NewCraft(pick)
        local d = PP.P.diversity
        if not (d and pick) then return false end
        if pick.kind ~= "craft" and pick.kind ~= "wait" and pick.kind ~= "learn" then return false end
        return not d.counted[pick.key] and not d.new[pick.key]
    end
    -- The places left for the plan's own new craft items: the limit less your listed crafted items, the places your set
    -- picks keep and the plan's own new ones so far
    local function FreePlaces()
        local d = PP.P.diversity
        return d.limit - d.n - d.reserved - d.used
    end
    -- Why a pick of the plan's own is kept out by the limit (it would take a place, none is free), nil when it is not
    local function DiversityOut(pick)
        local d = PP.P.diversity
        if not NewCraft(pick) or FreePlaces() > 0 then return nil end
        local new = d.reserved + d.used
        if new <= 0 then
            return string_format("you list %d crafted item%s already (Crafting diversity %d)", d.n, d.n == 1 and "" or "s", d.limit)
        end
        return string_format("you list %d crafted item%s and the plan crafts %d new one%s (Crafting diversity %d)", d.n,
            d.n == 1 and "" or "s", new, new == 1 and "" or "s", d.limit)
    end
    -- A craft of what you hold (FRV-453): a craft (Craft and sell, Craft and wait) that buys nothing, your bags, bank and
    -- mail covering its materials after the plan's picks so far took theirs (no double counting), is not kept out by
    -- Crafting diversity. Returns the pick itself when it buys nothing, else its candidate judged again crafting only
    -- what your materials cover (P.heldOnly: Buy buys nothing), nil when that is no pick. A recipe to learn never, nor
    -- anything with Exclude stock for crafting (your stock counts for no craft then)
    local function HeldCraft(c, pick)
        if c.campOut then -- (FRV-952) no craft of it now, only the units held
            local s, was = FM.CampStock(c), PP.P.tried
            local ok, stock = true, nil
            if s then
                Break()
                ok, stock = pcall(Judged, s)
            end
            if not ok and geterrorhandler then geterrorhandler()(stock) end
            PP.P.tried = was
            c.campHeld = ok and stock and true or nil
            return ok and stock or nil
        end
        if not pick or c.kind ~= "craft" or c.stockOnly or PP.P.noStock then return nil end
        local held = pick.fromHeld and pick
        local tried = PP.P.tried
        if not held then
            Break()
            PP.P.heldOnly = true
            local ok, again = pcall(Judged, c)
            PP.P.heldOnly = nil
            if not ok then
                if geterrorhandler then geterrorhandler()(again) end
                again = nil
            end
            PP.P.tried = tried
            held = again and again.fromHeld and again or nil
        end
        -- its tooltip says why the limit let it in
        if held and type(held.reasons) == "table" then
            table.insert(held.reasons, 1, { "n", "Crafting diversity does not limit it: your bags, bank and mail hold its "
                .. "materials, it buys nothing.", GREY })
        end
        return held
    end
    -- Why a pick is none of the plan's own: the station its character would place (FRV-952), or Crafting diversity
    local function KeptOut(pick)
        return pick and FM.CampCrafts(pick.kind) and pick.cand and pick.cand.campOut or DiversityOut(pick)
    end
    -- A pick of the plan's own joined it: the station it brings keeps those out that need another (FRV-952)
    local function Joined(pick)
        if FM.CampJoin(pick) then FM.CampMark(candidates) end
    end
    -- A pick joins the plan: a new craft item takes its place (a set pick's was kept for it)
    local function TakePlace(pick)
        local d = PP.P.diversity
        if not NewCraft(pick) then return end
        d.new[pick.key] = true
        if not d.set[pick.key] then d.used = d.used + 1 end
    end
    -- A set pick's kept place given back: it gives no pick, or one that crafts nothing new
    local function FreeSetPlace(key)
        local d = PP.P.diversity
        if d and d.set[key] then
            d.set[key] = nil
            d.reserved = d.reserved - 1
        end
    end

    -- The next pick's share (P.perPick): the gold left, less what your set picks to come keep (gold, ahead: Ahead), over
    -- the places still open. A plan planned again (FRV-240) also keeps for each pick of the pass before that could not
    -- use more (P.keep) what it invested, until its place comes: the others share the rest, so what it leaves goes to
    -- them wherever it ranks. The order's floor (P.rateShare) counts the places of Y, as the first pass does
    local function Shares(gold, ahead)
        local open = PP.P.places - #chosen - ahead
        local kept, keptN = 0, 0
        for key, invest in pairs(PP.P.keep) do
            if not chosenKey[key] then kept, keptN = kept + invest, keptN + 1 end
        end
        if open > keptN then
            PP.P.perPick = math_max(0, PP.P.budgetLeft - gold - kept) / (open - keptN)
        else
            PP.P.perPick = math_max(0, PP.P.budgetLeft - gold) / math_max(1, open)
        end
        PP.P.rateShare = math_max(0, PP.P.budgetLeft - gold) / math_max(1, PP.P.slots - #chosen - ahead)
    end

    -- Whether a pick the plan chose could use more gold than its share (FRV-240): judged again with all the gold left as
    -- its share. One that cannot (its batch, the room, the units listed, what you hold, its minimum profit) keeps its size
    -- when the plan is planned again
    local function CanUseMore(c, pick)
        if c.campOut then return false end -- (only the units held are listed)
        Break()
        local share, tried = PP.P.perPick, PP.P.tried
        PP.P.perPick = PP.P.budgetLeft
        local ok, more = pcall(Evaluate, c)
        PP.P.perPick, PP.P.tried = share, tried
        return ok and more ~= nil and (more.invest or 0) > (pick.invest or 0) + 1
    end
    -- FRV-407: the plan's state a pick changes (Apply, Commit, TakePlace), copied and put back: a group of picks that
    -- share a crafting station is judged one pick after another as the plan would take them, then undone
    local function Snap()
        local function Copy(t)
            local c = {}
            for k, v in pairs(t) do c[k] = v end
            return c
        end
        local counts = {}
        for k, list in pairs(PP.P.taken) do counts[k] = #list end
        local d = PP.P.diversity
        return { used = Copy(PP.P.used), stock = Copy(PP.P.stockLeft), tools = Copy(PP.P.toolsBought), buyer = Copy(PP.P.stationBuyer),
            cd = Copy(PP.P.cooldownUsed), secs = Copy(PP.P.camp.secs), counts = counts, budget = PP.P.budgetLeft, gold = PP.P.goldLeft,
            new = d and Copy(d.new), dused = d and d.used }
    end
    local function Back(snap)
        local function Refill(t, from)
            for k in pairs(t) do t[k] = nil end
            for k, v in pairs(from) do t[k] = v end
        end
        Refill(PP.P.used, snap.used)
        Refill(PP.P.stockLeft, snap.stock)
        Refill(PP.P.toolsBought, snap.tools)
        Refill(PP.P.stationBuyer, snap.buyer)
        Refill(PP.P.cooldownUsed, snap.cd)
        Refill(PP.P.camp.secs, snap.secs)
        for k, list in pairs(PP.P.taken) do
            local n = snap.counts[k]
            if n then
                for j = #list, n + 1, -1 do list[j] = nil end
            else
                PP.P.taken[k] = nil
            end
        end
        PP.P.budgetLeft, PP.P.goldLeft = snap.budget, snap.gold
        if snap.new then
            Refill(PP.P.diversity.new, snap.new)
            PP.P.diversity.used = snap.dused
        end
    end
    -- Picks that need the same crafting station you lack, one on the AH (FRV-407): together they buy it once. For each
    -- such station the candidates left that need it are judged with it bought (each on its own, the best of an item),
    -- best rate first; the group is the first of them, as many as give the best rate after the station's price once (2
    -- at least, `places` at most) while your minimum profit is passed, as one pick must. Its picks are then judged one
    -- after another as the plan would take them, each paying the part of the price its score is of the group's, none at
    -- a loss (P.stationGroup.share, Tools; the first buys it: the first
    -- that pays for it alone, else the group's first), and undone. A pick that pays for the station alone needs no other; one that
    -- does not is tied to the one that does, else to all the others (stationWith: "Only do with Pick #2."). The group is
    -- planned all or nothing, its rate (Rate of its whole profit, gold and time) its order in every Picks formula.
    -- The time a camp station stands (FRV-1004) is shared too: a pick counts with the crafts that fit after those before it.
    -- When not all fit, they are also taken in the order of what they earn a second at the station and in all, each time also
    -- without those that earn least a second, and the best group stands; one that gives no pick for want of time leaves it,
    -- the others go on without it.
    -- alone: the first look's, on their own, also those a station keeps out of the plan (FRV-952; not one listed as the
    -- units held of it).
    -- Returns the groups, { picks (in their order), rate }
    local function Groups(places, alone)
        local found = {}
        if not places or places < 2 then return found end
        local need, names = {}, {}
        for i, c in ipairs(candidates) do
            local s = c.buyStation
            if s and not taken[i] and c.kind ~= "level" and (not c.keptOut and not c.campOut or alone and c.campOut and not c.campHeld)
                and not PP.P.toolsBought[s.name]
                and not PP.P.want[c.row.key] then
                if not need[s.name] then
                    need[s.name] = {}
                    names[#names + 1] = s.name
                end
                table.insert(need[s.name], i)
            end
        end
        local tried = PP.P.tried
        for _, name in ipairs(names) do
            -- the dearest of what it costs each of them (FRV-740: a character with its recipe learned crafts it for less)
            local price
            for _, i in ipairs(need[name]) do
                local own = FM.PicksStationPrice(candidates[i].buyStation, candidates[i].row.craft)
                if own and (not price or own > price) then price = own end
            end
            -- each on its own with the station bought: the best candidate of each item
            local members, at = {}, {}
            PP.P.toolsBought[name] = true
            for _, i in ipairs(need[name]) do
                Break()
                local ok, pick = pcall(Judged, candidates[i])
                if not ok and geterrorhandler then geterrorhandler()(pick) end
                -- (only a pick that makes it: a Stock pick lists what you hold and needs no station, review round 1)
                if ok and pick and pick.kind ~= "stock" then
                    local m = { i = i, pick = pick, rate = Rate(pick) }
                    if not at[pick.key] then
                        members[#members + 1] = m
                        at[pick.key] = #members
                    elseif m.rate > members[at[pick.key]].rate then
                        members[at[pick.key]] = m
                    end
                end
            end
            PP.P.toolsBought[name] = nil
            table_sort(members, function(a, b) return a.rate > b.rate end)
            for _, m in ipairs(members) do
                m.time, m.score = FM.CampTime(candidates[m.i].row.craft, m.pick, name), m.pick.score
                m.perSec = m.time and m.score / (m.time.each * m.time.runs) or math.huge
            end
            -- the part of its crafts, whole ones, that fits after those before it (left = { [station] = seconds })
            local function Part(m, left)
                local t = m.time
                if not t then return 1 end
                left[t.id] = left[t.id] or t.left
                local n = math_min(t.runs, math_floor(left[t.id] / t.each + 1e-9))
                left[t.id] = left[t.id] - n * t.each
                return n / t.runs
            end
            -- the first of a list that together give the best rate after the station's price once, { list, rate }; and when the
            -- station's time left out crafts of one: which of those looked at earns least a second there
            local function First(list)
                local group, left, cut, slow, size, best = {}, {}, false, nil, nil, nil
                local score, brings, gold, secs = 0, 0, price, 0 -- (brings: in gold, the score counts the Confidence again)
                for _, m in ipairs(list) do
                    if #group >= places then break end
                    local part = Part(m, left)
                    cut = cut or part < 1
                    if not slow or m.perSec < slow.perSec then slow = m end
                    if part > 0 then
                        group[#group + 1] = m
                        score, brings, gold = score + m.pick.score * part, brings + m.pick.brings * part, gold + (m.pick.invest or 0) * part
                        secs = secs + (m.pick.secs or 0) * part
                        if #group >= 2 and brings - price >= PP.P.minScore then
                            local rate = Rate({ score = score * (1 - price / brings), invest = gold, secs = secs })
                            if not best or rate > best then size, best = #group, rate end
                        end
                    end
                end
                for k = #group, (size or 0) + 1, -1 do group[k] = nil end
                return size and { list = group, rate = best } or nil, cut and slow or nil
            end
            local function Without(list, one)
                local rest = {}
                for _, m in ipairs(list) do if m ~= one then rest[#rest + 1] = m end end
                return rest
            end
            while price and #members >= 2 do
                -- the best rate; with too little time for all also in the order of what they earn a second there and in all,
                -- and each time without the ones that earn least a second (of a few: whose loss leaves the best, FM.CampWorst)
                local best, short
                for _, by in ipairs({ "rate", "perSec", "score" }) do
                    local list = Without(members, nil)
                    if short then table_sort(list, function(a, b) return a[by] > b[by] end) end
                    while #list >= 2 do
                        local group, slow = First(list)
                        if group and (not best or group.rate > best.rate) then best = group end
                        if not slow then break end
                        list, short = Without(list, FM.CampWorst(list, slow, First, Without)), true
                    end
                    if not short then break end
                end
                if not best then break end
                -- the first buys it: the first that pays for it alone, else the group's first. One whose crafts do not
                -- all fit after those before it is no such one: moved to the front it would take the time of the others
                local order, buyer, time = {}, nil, {}
                for _, m in ipairs(best.list) do
                    m.cut = Part(m, time) < 1
                    m.alone = not m.cut and m.pick.brings - price >= PP.P.minScore
                    if m.alone and not buyer then buyer = m end
                end
                buyer = buyer or best.list[1]
                order[1] = buyer
                for _, m in ipairs(best.list) do if m ~= buyer then order[#order + 1] = m end end
                -- each pays as much of the price as it brings of the group's profit (Tools); brings: by order
                local function Shares(brings)
                    local share, sum = {}, 0
                    for j in ipairs(order) do sum = sum + brings[j] end
                    for j, m in ipairs(order) do share[candidates[m.i].row.craft] = price * brings[j] / sum end
                    return share
                end
                -- judged one after another as the plan would take them, then undone; each must pay its part. Returns the
                -- picks, nil when one gives none, and the last one the others left too little time (with nil: that one)
                local function Try(share)
                    local snap = Snap()
                    PP.P.stationGroup = { name = name, price = price, n = #order, share = share }
                    local picks, late = {}, nil
                    for j, m in ipairs(order) do
                        Break()
                        local t = FM.CampTime(candidates[m.i].row.craft, m.pick, name)
                        local short = t and t.left < t.each * t.runs - 1e-6
                        if short then late = m end
                        local ok, pick = pcall(function()
                            local pick = Evaluate(candidates[m.i])
                            if not pick or not pick.stationCost or DiversityOut(pick) then return nil end
                            Commit(pick, ShownRank(#chosen + j))
                            TakePlace(pick)
                            return pick
                        end)
                        if not ok and geterrorhandler then geterrorhandler()(pick) end
                        if not (ok and pick) then
                            picks, late = nil, short and m or nil
                            break
                        end
                        picks[j] = pick
                    end
                    PP.P.stationGroup = nil
                    Back(snap)
                    return picks, late
                end
                local left, brings = {}, {}
                for j, m in ipairs(order) do brings[j] = m.pick.brings * Part(m, left) end
                local picks, late = Try(Shares(brings))
                -- one that brings less than it was counted with would show a loss: again with what each brought
                local loss = false
                for j, pick in ipairs(picks or EMPTY) do
                    brings[j] = pick.brings + pick.stationCost
                    loss = loss or pick.brings < 0
                end
                if loss then picks, late = Try(Shares(brings)) end
                local total, score, invest, time = 0, 0, 0, 0
                for _, pick in ipairs(picks or EMPTY) do
                    total, score, invest, time = total + pick.brings, score + pick.score, invest + (pick.invest or 0), time + (pick.secs or 0)
                end
                if picks and total >= PP.P.minScore then
                    local rate = Rate({ score = score, invest = invest, secs = time })
                    -- (a cut one pays alone when the crafts it got do; the others need only the first that pays, FRV-1049)
                    local alone, pays = {}, nil
                    for j, pick in ipairs(picks) do
                        alone[j] = order[j].alone or order[j].cut and pick.brings + pick.stationCost - price >= PP.P.minScore
                        pays = pays or alone[j] and pick or nil
                    end
                    for j, pick in ipairs(picks) do
                        local keys = {}
                        for _, other in ipairs(pays and { pays } or picks) do if other ~= pick then keys[#keys + 1] = other.key end end
                        pick.rate, pick.stationWith = rate, not alone[j] and keys or nil
                    end
                    found[#found + 1] = { picks = picks, rate = rate }
                    break
                end
                -- without the one that had too little time: the others may pay for it all the same
                if not late then break end
                members = Without(members, late)
            end
        end
        PP.P.tried = tried
        return found
    end
    -- the best group of the last look that beats its best pick (Step takes it), and the groups of the first look (the
    -- picks out of scope)
    local group, firstGroups = nil, {}

    -- the items you hid (Hide plan from Picks, FRV-627): none of them until their time is over
    for i, c in ipairs(candidates) do
        local hidden = PP.P.hidden[c.row.key]
        if hidden then
            taken[i] = true
            why[c.row.key] = "hidden from Picks by you until " .. Clock(hidden.till)
        end
    end
    -- your frozen picks (FRV-404, FM.FrozenPassPick): each as you froze it, in its place; their items are no choice of
    -- the plan's, and a number you set on one waits until you unfreeze it
    -- (a completed one, FRV-626: shown in its place, but it takes no gold and no place; one you hid waits)
    local frozenIn, frozenItem, frozenNext = {}, {}, 1
    for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
        local p = not frozenItem[e.key] and not PP.P.hidden[e.key] and FM.FrozenPassPick(e, candidates)
        if p then
            frozenItem[p.key] = true
            local list = p.done and doneIn or frozenIn
            list[#list + 1] = p
        end
    end
    FM.FrozenNeeds(frozenIn)
    -- the set picks (FRV-188): candidates of their own, your number in P.want; their items are no choice of the plan
    -- (one pick per item), whatever the tab's filters say. One the numbers now have no row for ends here (shown nowhere,
    -- it could be neither emptied nor removed): the plan may pick the item by its own numbers
    local setIn, setOut, setItem = {}, {}, {}
    for _, e in ipairs(type(ctx.set) == "table" and ctx.set or EMPTY) do
        -- (a flip as of a new plan's start too, FRV-608: what it bought since comes off in ShowSet)
        local c, left, doneSince, unitsSince = FM.SetPickFor(out, e, PP.P.asOf or (e.from == "flip" and PP.P.now or nil))
        if left >= 1 and not setItem[e.key] and not PP.P.removed[e.key] and not PP.P.hidden[e.key] and not frozenItem[e.key] then
            if not c then out.pickSetDropped[e.key] = "the numbers now have no such pick of it" end
            if c then
                setItem[e.key] = true
                c.set, c.left = e, left
                if e.pin and e.was.soldBack then c.heldOnly, c.heldLook = true, "you hold none of its materials" end -- (FRV-782)
                PP.P.want[e.key] = left
                -- a craft's crafts since you set it count toward your number (FRV-104's carry: listed with it); what it
                -- carried before is kept for the plan's own pick of it, should your number give none (a recipe to learn
                -- first the same, FRV-381)
                if e.from == "craft" or e.from == "learn" then
                    PP.P.carry = PP.P.carry or {}
                    c.carryWas = PP.P.carry[e.key]
                    PP.P.carry[e.key] = { target = e.n, since = e.since, held = e.held, done = doneSince, units = unitsSince, char = e.char }
                end
                local list = e.extra and setOut or setIn
                list[#list + 1] = c
            end
        end
    end
    -- the Stock picks of a plan that is held (FRV-768)
    local keptIn, keptNext, keptOf = light and light.stock or EMPTY, 1, {}
    for _, e in ipairs(keptIn) do keptOf[e.key] = false end
    for i, c in ipairs(candidates) do
        if setItem[c.row.key] or frozenItem[c.row.key] then taken[i] = true end
        if keptOf[c.row.key] ~= nil then taken[i], keptOf[c.row.key] = true, keptOf[c.row.key] or c end
    end
    -- recipe cooldowns (FRV-520): your set picks in the plan and your frozen picks keep the casts of theirs, no pick of
    -- the plan's own casts them (two of yours in one cooldown: the first keeps it, the other's number ends)
    for _, c in ipairs(setIn) do
        local owner = (c.kind == "craft" or c.kind == "learn") and FM.CooldownOwner and FM.CooldownOwner(c.row.craft)
        if owner and not PP.P.cooldownUsed[owner] then
            PP.P.cooldownUsed[owner] = { key = c.row.key, recipe = c.row.craft.recipe, set = true }
        end
    end
    for _, p in ipairs(frozenIn) do
        local craft = (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and p.row and p.row.craft
        local owner = craft and FM.CooldownOwner and FM.CooldownOwner(craft)
        if owner and not PP.P.cooldownUsed[owner] then PP.P.cooldownUsed[owner] = { key = p.key, recipe = craft.recipe, set = true } end
    end
    -- the station of each character's picks (FRV-952): yours that need another one wait and leave these lists (FRV-1215)
    FM.CampFix(frozenIn, setIn, ctx.campSkip, light and true)
    local wait = PP.P.wait
    FM.CampMark(candidates)
    FM.CampMark(fresh)
    FM.CampWanted(candidates, taken)
    -- a plan that can try another station keeps its looks for its other passes and those tries (FRV-1296, FM.PicksTried)
    if not (light or ctx.looks) and (ctx.campTried or ctx.campSkip or FM.CampContest(candidates, taken)[1]) then (ctx.root or ctx).looks = {} end
    PP.P.looks = ctx.looks
    -- Crafting diversity (FRV-364): your set picks in the plan that craft an item new keep their places first (your
    -- edit wins: they stay also beyond the limit, and then no other new craft item gets in)
    if PP.P.diversity then
        for _, c in ipairs(setIn) do
            local key = c.row.key
            if ((c.kind == "craft" and not c.stockOnly) or c.kind == "learn") and not PP.P.diversity.counted[key]
                and not PP.P.diversity.set[key] then
                PP.P.diversity.set[key] = true
                PP.P.diversity.reserved = PP.P.diversity.reserved + 1
            end
        end
        -- and your frozen picks (FRV-404) the same
        for _, p in ipairs(frozenIn) do
            if (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and not PP.P.diversity.counted[p.key]
                and not PP.P.diversity.set[p.key] then
                PP.P.diversity.set[p.key] = true
                PP.P.diversity.reserved = PP.P.diversity.reserved + 1
            end
        end
    end

    -- One look at every candidate left, in the plan's state now; returns the index of the best. The first look takes
    -- the readings (each on its own: the picks "Also good, but out of scope", why one is none, the recipes to level for);
    -- a later one keeps the step a good candidate dropped out at (FRV-133). Asks: only the candidates it says so of (a
    -- light pass, FRV-768)
    local function Look(open, Asks)
        local reading = not judged
        if reading then PP.P.readShare = PP.P.perPick end -- the share the picks out of scope are judged with
        local best
        -- every candidate judged first: of the recipes that share a cooldown only the best stays (FRV-521,
        -- FM.PicksCooldownChoice); tried: what each one's materials would cost (P.tried, FRV-133)
        local picks, reasons, tried, keptOut = {}, {}, {}, {}
        for i, c in ipairs(candidates) do
            if not taken[i] and (not Asks or Asks(c)) then
                Break()
                -- (each on its own: a light pass asks for it again, FRV-770)
                local ok, pick, reason = true, nil, nil
                if reading or not c.campOut then ok, pick, reason = pcall(reading and FM.PicksJudge or Judged, c) end
                if not ok then
                    if geterrorhandler then geterrorhandler()(pick) end
                    pick, reason = nil, nil
                end
                -- Crafting diversity (FRV-364): a new craft item with no place free is no pick of the plan; judged on its
                -- own it is still good ("Also good, but out of scope", its note says why). FRV-453: one your materials
                -- cover is a pick still, crafting what they cover. Judged before the cooldown choice: a pick it keeps
                -- out leaves a shared cooldown to the others
                -- FRV-952: the same of one whose station its character cannot place now
                c.keptOut = c.kind ~= "level" and (KeptOut(pick) or not reading and c.campOut) or nil
                if c.keptOut then
                    local held = HeldCraft(c, pick)
                    if held then pick, c.keptOut = held, nil end
                end
                picks[i], reasons[i], tried[i], keptOut[i] = pick, reason, PP.P.tried, c.keptOut and true or nil
            end
        end
        FM.PicksCooldownChoice(candidates, picks, reasons, keptOut)
        for i, c in ipairs(candidates) do
            if not taken[i] and (not Asks or Asks(c)) then
                local pick, reason = picks[i], reasons[i]
                PP.P.tried = tried[i]
                if c.keptOut then
                    if reading then
                        pick.rate = Rate(pick) -- the order of the picks out of scope
                        first[i] = pick
                        c.valid = true
                    end
                    -- its note names the limit alone: the picks before it took no place it could have had otherwise
                    if c.valid then c.drop = { why = c.keptOut, after = 0, tried = PP.P.tried, gold = false } end
                    pick, reason = nil, c.keptOut
                end
                cache[i] = pick
                if reading then
                    if not c.keptOut then
                        first[i] = pick -- judged on its own, with one pick's share of the plan's gold
                        if pick then c.valid = true elseif reason then why[c.row.key] = reason end
                        c.shareShort = not pick and ShareRefused(reason) or nil -- Finished: what really stops it
                    end
                elseif c.valid and c.kind ~= "level" then
                    -- a good candidate that is no pick after the plan's picks so far (FRV-133): the step it dropped
                    -- out at (the last time it did), why, and what it would buy then
                    if pick then
                        c.drop = nil
                    elseif not c.drop then
                        c.drop = { why = reason, after = #chosen, tried = PP.P.tried, gold = IsGoldShort(reason) }
                    end
                end
                if pick then pick.rate = Rate(pick) end
                if pick and c.kind ~= "level" and (not best or pick.rate > cache[best].rate) then best = i end
            end
        end
        if reading then
            judged = true
            -- info only: recipes worth leveling for (not in the gold plan)
            for i, c in ipairs(candidates) do
                -- (a recipe whose station is not on the AH, FRV-407, is no recipe to level for)
                if c.kind == "level" and first[i] and not c.none then levels[#levels + 1] = first[i] end
            end
            table_sort(levels, function(a, b) return a.score > b.score end)
            for i = #levels, MAX_LEVEL + 1, -1 do levels[i] = nil end
            -- out of scope too: picks that share a crafting station (FRV-407), those under the plan's minimum (FRV-1141)
            firstGroups = FM.PicksOutLook(candidates, first, Groups, KeptOut, Break)
        end
        best = FM.PicksFirst(best, cache, candidates, taken)
        -- the best group that fits the places still open and beats the best single pick (FRV-407)
        group = nil
        if light then return nil end -- (nothing is chosen)
        for _, g in ipairs(Groups(open)) do
            if (not best or g.rate > cache[best].rate) and (not group or g.rate > group.rate) then group = g end
        end
        return best
    end

    -- A set pick that gives no pick ends (out.pickSetDropped: trade/calc/ drops your number and says why): its
    -- number and carry undone, its item's candidates back for the plan
    local function SetFailed(c, reason)
        out.pickSetDropped[c.set.key] = reason or "it is no pick now"
        FreeSetPlace(c.set.key)
        -- the recipe cooldown it kept (FRV-520) is the plan's again
        for owner, used in pairs(PP.P.cooldownUsed) do
            if used.set and used.key == c.set.key then PP.P.cooldownUsed[owner] = nil end
        end
        PP.P.want[c.set.key] = nil
        if c.set.from == "craft" or c.set.from == "learn" then PP.P.carry[c.set.key] = c.carryWas end
        for i, d in ipairs(candidates) do
            if d.row.key == c.set.key and not PP.P.removed[d.row.key] and not PP.P.hidden[d.row.key] then taken[i] = nil end
        end
    end

    -- A set pick for your number: nil and why when it is none (or only lists what you hold: nothing to set)
    local function SetPick(c)
        Break()
        -- a pick of a plan that is held pays its share of a station it buys with others, as its plan had it (FRV-768)
        for _, s in ipairs(c.set.pin and c.row.craft and c.set.was.stations or EMPTY) do
            if s.shared and s.part then
                PP.P.stationGroup = { name = s.name, price = s.price, n = s.shared, share = { [c.row.craft] = s.part } }
            end
        end
        local ok, pick, reason = pcall(Evaluate, c)
        PP.P.stationGroup = nil
        if not ok then
            if geterrorhandler then geterrorhandler()(pick) end
            return nil, "an error stopped it"
        end
        if not pick then return nil, reason or "it is no pick for that amount" end
        if not pick.amountEdit then return nil, "nothing more of it can be made or bought now" end
        pick.rate = Rate(pick)
        return pick
    end

    -- your set picks: the readings first (each candidate on its own, before your numbers take anything), those out of
    -- scope judged on their own, and what each one in the plan needs after the picks so far (reserved: the gold the plan keeps
    -- for it until its place comes, so a number you raise takes budget from every other pick, one you lower gives it back)
    local setChosen, setExtra, reserved, setNext = {}, {}, {}, 1
    local reservedGold = {} -- the same with its listing's deposit: the gold the plan's own picks leave it (FRV-250)
    local setSecs = {} -- and its crafting at a camp station, as last judged (FRV-1004)
    -- The crafting of your set picks still to come, which the plan's own picks leave them their time for; frozen: of your
    -- frozen picks too, before they took theirs (Begin)
    local function SecsAhead(frozen)
        local ahead = {}
        local function Add(secs)
            for id, n in pairs(secs or EMPTY) do ahead[id] = (ahead[id] or 0) + n end
        end
        for i = setNext, #setIn do Add(setSecs[i]) end
        for _, p in ipairs(frozen and frozenIn or EMPTY) do Add(p.campSecs) end
        PP.P.camp.ahead = ahead
    end
    -- What the set picks still to come need, with and without their deposits, by their places in setIn (FRV-889): each judged
    -- after the ones before it, and after the picks in before (some the plan would take now), then all undone. Judged on its own
    -- each counted the same cheap units of a material they share, and the plan needed more than its budget
    local function SetsNeed(before)
        local need, needGold = {}, {}
        local share, rateShare, ahead, tried, snap = PP.P.perPick, PP.P.rateShare, PP.P.goldAhead, PP.P.tried, Snap()
        for _, pick in ipairs(before or EMPTY) do Commit(pick, #chosen + 1) end
        Shares(0, 0)
        PP.P.goldAhead = 0 -- your number is not held to the gold (GoldFree)
        for i = setNext, #setIn do
            local pick = SetPick(setIn[i])
            need[i] = pick and math_max(0, pick.invest or 0) or 0
            needGold[i] = pick and math_max(0, (pick.invest or 0) + (pick.deposit or 0)) or 0
            setSecs[i] = pick and pick.campSecs or nil
            if pick then Commit(pick, #chosen + 1) end
        end
        Back(snap)
        PP.P.perPick, PP.P.rateShare, PP.P.goldAhead, PP.P.tried = share, rateShare, ahead, tried
        return need, needGold
    end
    local function Reserve()
        if not (setIn[1] or setOut[1] or light) then return end
        Shares(0, 0)
        if light then PP.P.perPick = light.share or PP.P.perPick end
        Look()
        for _, c in ipairs(setOut) do
            local pick, reason = SetPick(c)
            if pick then
                setExtra[#setExtra + 1] = pick
            else
                SetFailed(c, reason)
            end
        end
        if not light then reserved, reservedGold = SetsNeed() end
        for i, c in ipairs(light and setIn or EMPTY) do -- (of a plan that is held: as it was shown)
            local was = c.set.was or EMPTY
            reserved[i] = math_max(0, was.invest or 0)
            reservedGold[i] = math_max(0, (was.invest or 0) + (was.deposit or 0))
            setSecs[i] = FM.CampCrafts(was.kind) and FM.CampShown(was) or nil
        end
    end

    -- FRV-952: the station each character places when its candidates need different ones (FM.CampContest): the one whose
    -- picks together bring the most, never the one with the single best pick. Every candidate is judged on its own with the
    -- gold your own picks leave (own; the caller's state), one that needs a station as if it was there. Then for each
    -- station the plan is read as the count reads it (FM.PicksCount, COUNT.Simulate) from its candidates and those that
    -- need none: what its picks bring there, less what one station costs, decides; on a tie what all its picks would. A
    -- candidate that needs one for a material only (FRV-1003) brings what crafting it earns more than buying it, and the
    -- picks of a station count as far as their crafts fit into its time (FRV-1004).
    -- fixed: the places of your own picks; free: Crafting diversity's
    local function ChooseStations(own, fixed, free)
        local contest = FM.CampContest(candidates, taken, ctx.campTried)
        if not contest[1] then return end
        local camp, stationOf, matsOf = PP.P.camp, {}, {}
        for _, w in ipairs(contest) do
            for _, name in ipairs(w.names) do
                for _, i in ipairs(w.of[name]) do stationOf[i] = { who = w.who, name = name } end
                for _, i in ipairs(w.mats[name]) do
                    matsOf[i] = matsOf[i] or { who = w.who, names = {} }
                    table.insert(matsOf[i].names, name)
                end
            end
        end
        local tried, picks, readings, with = PP.P.tried, {}, {}, {}
        -- A candidate on its own, with a station there (name); its pick and reading, nil for none
        local function Read(c, name)
            Break()
            local was = name and PP.P.toolsBought[name]
            if name then PP.P.toolsBought[name] = true end
            local ok, pick = pcall(Evaluate, c)
            if name then PP.P.toolsBought[name] = was end
            if not ok and geterrorhandler then geterrorhandler()(pick) end
            local place = ok and pick and NewCraft(pick)
            if not (ok and pick) or place and free <= 0 and not pick.fromHeld then return nil end
            local r = COUNT.Reading(c, pick)
            r.place, r.held = place or nil, place and pick.fromHeld and true or nil
            return pick, r
        end
        for i, c in ipairs(candidates) do
            local s, m = stationOf[i], matsOf[i]
            if not taken[i] and c.kind ~= "level" and not c.campOut then
                if m then
                    PP.P.campNo = {} -- without any of them: the material bought
                    for _, name in ipairs(m.names) do PP.P.campNo[name] = "" end
                    picks[i], readings[i] = Read(c)
                    PP.P.campNo = nil
                    for _, name in ipairs(m.names) do
                        camp.at[m.who] = name
                        local pick, r = Read(c, name)
                        camp.at[m.who] = nil
                        local gain = r and pick.campSecs and pick.campSecs[m.who .. "@" .. name]
                            and r.brings - (readings[i] and readings[i].brings or 0) or 0
                        if gain > 0.5 then
                            r.gain, with[name] = gain, with[name] or {}
                            with[name][i] = { pick = pick, r = r }
                        end
                    end
                else
                    picks[i], readings[i] = Read(c, s and s.name)
                    if readings[i] then readings[i].station = s and FM.CampCrafts(picks[i].kind) or nil end
                end
            end
        end
        PP.P.tried = tried
        for _, w in ipairs(contest) do
            local best
            local options = {}
            for _, name in ipairs(w.names) do
                Break()
                -- this station's candidates, those of the stations chosen so far and those that need none: one of an item
                local live, list, at, sum, read = {}, {}, {}, 0, {}
                for i in ipairs(candidates) do
                    local s, m = stationOf[i], matsOf[i]
                    if not s or s.who == w.who and s.name == name or camp.at[s.who] == s.name then
                        live[i], read[i] = picks[i], readings[i]
                    end
                    local e = m and with[m.who == w.who and name or camp.at[m.who]]
                    if e and e[i] then live[i], read[i] = e[i].pick, e[i].r end
                end
                FM.PicksCooldownChoice(candidates, live, {})
                local mine = {}
                for i, c in ipairs(candidates) do
                    local r = live[i] and read[i]
                    if r then
                        local n = at[c.row.key]
                        if not n then
                            n = #list + 1
                            at[c.row.key] = n
                        end
                        if not list[n] or r.score > list[n].score then list[n] = r end
                    end
                    if r and (r.station and stationOf[i].who == w.who or r.gain and matsOf[i].who == w.who) then
                        mine[r] = live[i].campSecs and live[i].campSecs[w.who .. "@" .. name] or 0
                    end
                end
                if next(mine) then
                    options[#options + 1] = name
                    local craft, id = w.craft[name], w.who .. "@" .. name
                    local price = FM.CampCharge(craft, name)
                    local room = (FM.StationSeconds and FM.StationSeconds(FM.CampStationOf(craft, name), craft.other) or math.huge)
                        - (camp.ahead[id] or 0)
                    local budget = math_max(0, own - price)
                    local n = math_max(1, PP.P.slots - fixed)
                    if PP.P.dynamic and not ctx.slots then n = FM.PicksCount(budget, list, MAX_PICKS - fixed, PP.P.theta, free) end
                    local brings, plan = 0, {}
                    COUNT.Simulate(budget, list, n, PP.P.theta, free, plan)
                    for _, p in ipairs(plan) do
                        if mine[p.r] then
                            local part = p.r.gold > 0 and p.take / p.r.gold or 1
                            local secs = mine[p.r] * part
                            if secs > room then part = part * math_max(0, room) / secs end
                            room = room - secs
                            brings = brings + (p.r.gain or p.r.brings) * part
                        end
                    end
                    for _, r in ipairs(list) do sum = sum + (mine[r] and (r.gain or r.brings) or 0) end
                    local value = brings - price
                    if not best or value > best.value + 0.5 or value > best.value - 0.5 and sum - price > best.sum then
                        best = { name = name, value = value, sum = sum - price }
                    end
                end
            end
            if best then camp.at[w.who], camp.chosen[w.who], camp.options[w.who] = best.name, best.name, options end
        end
        FM.CampMark(candidates)
    end
    -- The picks that have taken what they need so far: the completed and frozen ones, which do at the start, and those chosen
    local function Taking()
        local list = {}
        for _, p in ipairs(doneIn) do list[#list + 1] = p end
        for _, p in ipairs(wait.frozen) do list[#list + 1] = p end
        for _, picks in ipairs({ wait.picks, chosen }) do
            for _, p in ipairs(picks) do
                if not p.frozen then list[#list + 1] = p end
            end
        end
        return list
    end
    -- your numbers that wait for their station: judged as every set pick
    local function LateSets(trial)
        return FM.CampLateSets(trial, function(c)
            Shares(0, 0)
            PP.P.goldAhead = 0
            return SetPick(c)
        end, SetFailed, Commit)
    end
    -- What your set and frozen picks need of the budget, and the same with their deposits
    local function OwnGold()
        local kept, keptGold = 0, 0
        PP.P.perPick = PP.P.budget
        local taking = Taking()
        local links = FM.PickLinks(taking, PP.P.noStock, PP.P.ownStock ~= true)
        -- the set picks as Reserve will read them (FRV-889): after your frozen picks took what they still need, with the
        -- listings they buy again and the units other picks give them (FRV-1019), as Begin takes them
        if setIn[1] or wait.set[1] then
            local snap = Snap()
            for _, p in ipairs(wait.frozen) do FM.FrozenTake(setmetatable({}, { __index = p })) end
            FM.ReserveLinks(links, wait.frozen)
            kept, keptGold = LateSets(true)
            local need, needGold = SetsNeed()
            Back(snap)
            for i = 1, #setIn do kept, keptGold = kept + need[i], keptGold + needGold[i] end
        end
        -- your frozen picks (FRV-404): the gold they still need
        for _, p in ipairs(wait.frozen) do
            kept = kept + (p.frozenNeed or 0)
            keptGold = keptGold + (p.frozenNeed or 0) + math_max(0, p.deposit or 0)
        end
        -- with what the links save them and what they buy again (FRV-958), as Settle counts it once they took theirs
        local gold, deposits = FM.LinkSaved(links, taking)
        SecsAhead(true)
        return kept - gold, keptGold - gold - deposits
    end
    -- The stations of a plan whose number of picks is given (FRV-952; ChooseCount chooses them with a dynamic one). A later
    -- pass keeps them, and a plan that is held has its picks' own. Returns whether it read
    local function StationsAlone()
        if light or ctx.again or PP.P.dynamic and not ctx.slots then return false end
        if not FM.CampContest(candidates, taken, ctx.campTried)[1] then return false end
        local perPick = PP.P.perPick
        local kept, keptGold = OwnGold()
        local own = math_max(0, PP.P.budget - kept)
        PP.P.perPick, PP.P.budgetLeft, PP.P.goldAhead = own, own, keptGold
        ChooseStations(own, #setIn + #frozenIn, PP.P.diversity and FreePlaces() or nil)
        PP.P.perPick, PP.P.budgetLeft, PP.P.goldAhead, PP.P.tried, PP.P.camp.ahead = perPick, PP.P.budget, 0, nil, {}
        return true
    end
    -- "Let the plan choose the number of picks" (FRV-268), the first pass of a new plan only: every candidate of the plan's own judged once
    -- on its own with the whole budget your set picks leave (nothing committed), then FM.PicksCount chooses the count of
    -- the plan's own picks for it; each set pick in the plan is one place more. A later pass and a plan made again after
    -- an edit keep the count (ctx.slots). Returns whether it read (the first look then waits a frame)
    local function ChooseCount()
        if not PP.P.dynamic or ctx.slots then return false end
        local kept, keptGold = OwnGold()
        local own = math_max(0, PP.P.budget - kept)
        PP.P.perPick, PP.P.budgetLeft, PP.P.goldAhead = own, own, keptGold
        PP.P.minScore = math_max(MIN_SCORE, 0.01 * own / MAX_PICKS) -- the lowest any count gives
        -- one reading per item (the plan has one pick per item): its candidate with the best score. Crafting diversity
        -- (FRV-364): a new craft item takes a place (r.place); with none free it gives no reading, so the count follows
        -- the limit (FM.PicksCount fills at most `free` places with them)
        local free = PP.P.diversity and FreePlaces() or nil
        ChooseStations(own, #setIn + #frozenIn, free)
        local limited, stationless = false, false
        local readings, byKey = {}, {}
        -- judged first: of the recipes that share a cooldown only the best is a pick (FRV-521), of those the limit
        -- leaves in
        local picks, places, helds = {}, {}, {}
        for i, c in ipairs(candidates) do
            if not taken[i] and c.kind ~= "level" then
                Break()
                local ok, pick = pcall(Evaluate, c)
                if not ok and geterrorhandler then geterrorhandler()(pick) end
                pick = ok and pick or nil
                if c.campOut and pick and FM.CampCrafts(pick.kind) then -- (FRV-952)
                    pick, stationless = HeldCraft(c, pick), true
                end
                local place = NewCraft(pick)
                -- FRV-453: a craft of what you hold is no pick the limit keeps out (r.held: Simulate lets it take a place
                -- past the free ones)
                local held = place and pick.fromHeld
                if place and free <= 0 and not held then
                    held = HeldCraft(c, pick)
                    pick = held
                    if not held then limited = true end
                end
                picks[i], places[i], helds[i] = pick, place, held
            end
        end
        FM.PicksCooldownChoice(candidates, picks, {})
        for i, c in ipairs(candidates) do
            if not taken[i] and c.kind ~= "level" then
                local pick, place, held = picks[i], places[i], helds[i]
                if pick then
                    local r = COUNT.Reading(c, pick)
                    r.place = place or nil
                    r.held = held and true or nil
                    local at = byKey[c.row.key]
                    if not at then
                        readings[#readings + 1] = r
                        byKey[c.row.key] = #readings
                    elseif r.score > readings[at].score then
                        readings[at] = r
                    end
                end
            end
        end
        -- picks that share a crafting station they buy (FRV-407): each with its share of the station's price
        for _, g in ipairs(Groups(MAX_PICKS - #setIn - #frozenIn)) do
            for _, pick in ipairs(g.picks) do
                local place = NewCraft(pick)
                if place and free <= 0 then
                    limited = true
                else
                    local r = COUNT.Reading(pick.cand, pick)
                    r.place = place or nil
                    local at = byKey[pick.key]
                    if not at then
                        readings[#readings + 1] = r
                        byKey[pick.key] = #readings
                    elseif r.score > readings[at].score then
                        readings[at] = r
                    end
                end
            end
        end
        PP.P.tried, PP.P.budgetLeft, PP.P.goldAhead, PP.P.camp.ahead = nil, PP.P.budget, 0, {}
        if free and free > 0 then
            local places = 0
            for _, r in ipairs(readings) do
                if r.place then places = places + 1 end
            end
            limited = limited or places > free
        end
        local fixed = #setIn + #frozenIn -- your set and frozen picks: one place each
        local n, why, floorN = FM.PicksCount(own, readings, MAX_PICKS - fixed, PP.P.theta, free)
        -- every candidate it could take is in (or none is left), but the limit kept some out: the summary names the limit
        if limited and (why == "all" or why == "empty") then why = "diversity" end
        if stationless and (why == "all" or why == "empty") then why = "station" end -- (FRV-952)
        PP.P.slots = math_max(1, math_min(MAX_PICKS, fixed + n))
        PP.P.places = PP.P.slots
        PP.P.perPick = PP.P.budget / PP.P.places
        PP.P.rateShare = PP.P.budget / PP.P.slots
        -- the minimum score over the places the count was judged with (FRV-282: more than its picks when none filled
        -- every place), kept by the plan's later passes and edits
        PP.P.minSlots = math_max(PP.P.slots, math_min(MAX_PICKS, fixed + (floorN or n)))
        PP.P.minScore = math_max(MIN_SCORE, 0.01 * PP.P.budget / PP.P.minSlots)
        PP.P.countWhy = why
        return true
    end
    -- the gold your set picks still to come keep, and how many they are with your frozen picks still to come (FRV-404:
    -- their gold is taken already, FM.FrozenTake)
    local function Ahead()
        local gold = 0
        for i = setNext, #setIn do gold = gold + reserved[i] end
        return gold, #setIn - setNext + 1 + #frozenIn - frozenNext + 1 + #keptIn - keptNext + 1
    end
    -- the gold they need with their deposits, which the plan's own picks before them leave (FRV-250)
    local function AheadGold()
        local gold = 0
        for i = setNext, #setIn do gold = gold + (reservedGold[i] or 0) end
        return gold
    end
    -- Whether the set picks still to come keep their gold when these picks of the plan's own take theirs first (FRV-889): they
    -- buy from the same listings and use the same units of yours, so your numbers can cost more after them. Returns it, what
    -- they need then (SetsNeed) and its two sums
    local function LeavesSets(picks)
        local need, needGold = SetsNeed(picks)
        local gold, all, invest, deposit = 0, 0, 0, 0
        for i = setNext, #setIn do gold, all = gold + need[i], all + needGold[i] end
        for _, pick in ipairs(picks) do invest, deposit = invest + (pick.invest or 0), deposit + (pick.deposit or 0) end
        -- (as much as before: the share the picks got left it already)
        return (gold <= Ahead() + 0.5 or invest + gold <= PP.P.budgetLeft + 0.5)
            and (all <= AheadGold() + 0.5 or invest + deposit + all <= PP.P.goldLeft + 0.5), need, needGold, gold, all
    end
    -- The best pick of a look that leaves your set picks still to come their gold (FRV-889): one that does not is judged again
    -- with the gold they leave it, and stays the best only if it still is; one that is none then waits until they have
    -- their places. What they need after it is reserved. Returns its index, nil for none
    local function BestBeside(best)
        local need, needGold, tries = {}, {}, {}
        while best and not need[best] do
            local c, pick = candidates[best], cache[best]
            local fits, after, afterGold, gold, all = LeavesSets({ pick })
            if fits or GoldFree(c, pick) then
                need[best], needGold[best] = after, afterGold
            else
                local again
                tries[best] = (tries[best] or 0) + 1
                if (pick.invest or 0) > 0 and tries[best] <= 3 then
                    Break()
                    local share, ahead, ok = PP.P.perPick, PP.P.goldAhead, nil
                    PP.P.perPick, PP.P.goldAhead = math_max(0, math_min(pick.invest - 1, PP.P.budgetLeft - gold)), all
                    ok, again = pcall(Evaluate, c)
                    PP.P.perPick, PP.P.goldAhead = share, ahead
                    if not ok and geterrorhandler then geterrorhandler()(again) end
                    again = ok and again and not KeptOut(again) and again or nil
                    if again then again.rate, again.wideShare = Rate(again), pick.wideShare end
                end
                cache[best] = again
            end
            best = nil
            for i, c in ipairs(candidates) do
                if cache[i] and not taken[i] and c.kind ~= "level" and (not best or cache[i].rate > cache[best].rate) then best = i end
            end
            best = FM.PicksFirst(best, cache, candidates, taken)
        end
        if best then reserved, reservedGold = need[best], needGold[best] end
        return best
    end
    -- the next set pick in its place, after the picks before it: they keep the materials they take in the plan (FRV-154's
    -- rule; one may have crafted with them since), your number takes what is left of them
    local function PlaceSet()
        local c = setIn[setNext]
        setNext = setNext + 1
        -- a pick of the plan's own that needs another station than yours, or one while the cooldown runs, stands no more
        -- (FRV-952): the plan that is held ends in a new one
        local gone = c.set.pin and FM.CampOut(c)
        if gone then return SetFailed(c, gone) end
        Shares(0, 0)
        PP.P.goldAhead = 0 -- your number is not held to the gold (GoldFree)
        local pick, reason = SetPick(c)
        local lost = pick and c.set.pin and FM.CampLost(pick, c.set.was)
        if lost then pick, reason = nil, lost end
        local waits = pick and FM.CampJudged(c, pick)
        if waits then
            FreeSetPlace(pick.key)
            FM.CampLate(pick, waits, Commit)
        elseif pick then
            Commit(pick, ShownRank(#chosen + 1))
            -- its kept place (FRV-364): taken when it crafts the item new, given back when it does not
            if NewCraft(pick) then TakePlace(pick) else FreeSetPlace(pick.key) end
            Joined(pick) -- (the station of a material it crafts, FRV-1003)
            chosen[#chosen + 1] = pick
            chosenKey[pick.key] = true
            setChosen[#setChosen + 1] = pick
        else
            -- your number gives no pick: the plan may pick the item by its own numbers
            SetFailed(c, reason)
        end
    end
    -- the next frozen pick in its place (FRV-404): as you froze it; what it needs it took first (Begin), what it took
    -- of your units is named with this place. It counts with your set picks (setChosen: not the plan's own)
    local function PlaceFrozen()
        local p = frozenIn[frozenNext]
        frozenNext = frozenNext + 1
        local rank = #chosen + 1
        for _, t in ipairs(p.frozenTaken or EMPTY) do t.rank = ShownRank(rank) end
        p.frozenTaken = nil
        TakePlace(p)
        chosen[rank] = p
        chosenKey[p.key] = true
        setChosen[#setChosen + 1] = p
    end
    -- the plan picks no more: the next of your set and frozen picks by their places (a frozen one first at one place)
    local function PlaceNext()
        local c, f = setIn[setNext], frozenIn[frozenNext]
        if f and (not c or f.frozenPos <= c.set.pos) then PlaceFrozen() else PlaceSet() end
    end
    -- the next Stock pick of a plan that is held (FRV-768): judged again while that gives its number, else as it was
    local function PlaceKept()
        local e = keptIn[keptNext]
        local c, rank = keptOf[e.key], ShownRank(#chosen + 1)
        keptNext = keptNext + 1
        Break()
        local ok, pick = true, nil
        if c then
            c.hours = e.was.listHours -- (its listing's length stays, FRV-830)
            if c.orStock then c.orStock.hours = c.hours end -- (also of units whose recipe is still to learn, EvaluateKind)
            ok, pick = pcall(Evaluate, c.campOut and FM.CampStock(c) or c)
        end
        if not ok and geterrorhandler then geterrorhandler()(pick) end
        if ok and pick and pick.kind == "stock" and pick.listUnits == e.was.listUnits and (pick.wait ~= nil) == (e.was.wait ~= nil) then
            pick.rate, pick.listPos = Rate(pick), e.was.listPos
            Commit(pick, rank)
        else
            pick = FM.PinStock(e.was, rank)
        end
        if not pick then
            out.pickSetDropped[e.key] = "you hold fewer units of it than it lists"
            return
        end
        chosen[#chosen + 1] = pick
        chosenKey[pick.key] = true
    end

    -- FRV-243: no candidate is a pick with one share while places are empty and gold is left. A candidate refused for its
    -- share (one craft, or a flip that must buy whole price levels, costs more) is judged again with the gold of all the
    -- empty places; the best score per gold takes the next place as before, but only over the plan's own picks that
    -- could still use that gold (FRV-240 plans again to give it to them when they earn more per gold). pickWide: what got
    -- its place this way, and what is no pick even with that gold (the summary says so). gold: the most gold the empty
    -- places had, look: the largest share a place was looked for with (FRV-786), an earlier pass's too (FRV-747, Finished)
    local before = ctx.again and ctx.again.wide
    -- refused, share: the candidates the first pass refused for its share, and that share (FRV-751, MorePicks)
    local wide = { got = {}, no = {}, gold = before and before.gold or 0, look = before and before.look or 0,
        refused = before and before.refused, share = before and before.share }
    local function WideLook(gold)
        local share = PP.P.perPick
        local all = math_max(0, PP.P.budgetLeft - gold)
        wide.gold = math_max(wide.gold, all)
        if all <= share + 0.5 then return nil end -- one place left: no larger share
        -- which were refused for their share, read with the share they were refused with (NoGold names it)
        local again, refused = {}, {}
        for i, c in ipairs(candidates) do
            local reason = why[c.row.key] or (c.drop and c.drop.why)
            -- one Crafting diversity keeps out (FRV-364) gets no place with more gold either
            if not taken[i] and c.kind ~= "level" and not cache[i] and not c.keptOut and not c.campOut then
                refused[i] = ShareRefused(reason)
                if c.valid or refused[i] then again[#again + 1] = i end
            end
        end
        -- the best score per gold of the plan's own picks that could use more (P.limited: those that could not)
        local isSet, bar = {}, 0
        for _, p in ipairs(setChosen) do isSet[p] = true end
        for _, p in ipairs(chosen) do
            if not isSet[p] and PP.P.limited[p.key] == nil and (p.rate or 0) > bar then bar = p.rate end
        end
        PP.P.perPick = all
        local best
        -- judged first: of the recipes that share a cooldown only the best stays (FRV-521)
        local picks, oks, tried, keptOut = {}, {}, {}, {}
        for _, i in ipairs(again) do
            local c = candidates[i]
            Break()
            local ok, pick = pcall(Evaluate, c)
            if not ok and geterrorhandler then geterrorhandler()(pick) end
            pick = ok and pick or nil
            -- with more gold it may craft an item new (FRV-364): no place free, it is no candidate here (FRV-453: unless
            -- your materials cover it, crafting what they cover); judged before the cooldown choice
            local kept = pick and KeptOut(pick)
            if kept then
                local held = HeldCraft(c, pick)
                if held then pick, kept = held, nil end
            end
            oks[i], picks[i], tried[i], keptOut[i] = ok, pick, PP.P.tried, kept or nil
        end
        local lost = {}
        FM.PicksCooldownChoice(candidates, picks, lost, keptOut)
        for _, i in ipairs(again) do
            local c = candidates[i]
            local ok, pick, kept = oks[i], picks[i], keptOut[i]
            PP.P.tried = tried[i]
            if kept then
                c.keptOut = kept
                if c.valid then c.drop = { why = kept, after = 0, tried = PP.P.tried, gold = false } end
            elseif ok and pick then
                pick.rate = Rate(pick)
                if pick.rate > bar then
                    pick.wideShare = share
                    cache[i] = pick
                    if not best or pick.rate > cache[best].rate then best = i end
                end
            elseif refused[i] and not lost[i] and not wide.no[c.row.key] then
                wide.no[c.row.key] = all
            end
        end
        PP.P.perPick = share
        return best
    end

    -- what the links of the picks so far save goes back to the gold left (FRV-722), what they buy again comes off it
    local function Settle() return FM.SettleLinks(Taking()) end

    -- A candidate in every pass of the plan (each pass makes its own list)
    local function CandId(c)
        return c.kind .. ":" .. c.row.key .. ":" .. tostring(c.row.craft and c.row.craft.recipe)
    end

    -- FRV-751: whether a candidate was refused for its share: in the first look of this pass (c.shareShort) or at a later
    -- step of it, or by the first pass (RefusedFirst)
    local function Refused(c)
        return c.shareShort or ShareRefused(c.drop and c.drop.why)
            or wide.refused ~= nil and wide.refused[CandId(c)] == true
    end

    -- What one piece of a candidate costs whatever the gold (FRV-751): its craft with its pattern and the station it
    -- needs, or one unit of it, judged as a pick of your number 1; nil when it is none
    local function PieceCost(c)
        if c.stockOnly then return nil end
        Break()
        local key, perPick, left, goldLeft, tried = c.row.key, PP.P.perPick, PP.P.budgetLeft, PP.P.goldLeft, PP.P.tried
        local want = PP.P.want[key]
        PP.P.want[key], PP.P.perPick, PP.P.budgetLeft, PP.P.goldLeft = 1, math.huge, math.huge, math.huge
        local ok, pick = pcall(Evaluate, c)
        PP.P.want[key], PP.P.perPick, PP.P.budgetLeft, PP.P.goldLeft, PP.P.tried = want, perPick, left, goldLeft, tried
        if not ok and geterrorhandler then geterrorhandler()(pick) end
        return ok and pick and pick.invest or nil
    end

    -- The first pass, before the plan is planned again: the candidates whose single piece is dearer than its share. The
    -- next pass gives all the gold its held picks leave to one place, so its first look may well pay for one of them,
    -- which then ranks behind the count's picks and would be forgotten. One the share only bought too few of had its say
    local function RefusedFirst()
        if wide.refused then return end
        wide.refused, wide.share = {}, PP.P.readShare or PP.P.perPick
        for _, c in ipairs(PP.P.dynamic and candidates or EMPTY) do
            if c.kind ~= "level" and Refused(c) and (PieceCost(c) or 0) > wide.share then wide.refused[CandId(c)] = true end
        end
    end

    -- FRV-751: the plan has the picks its dynamic count chose and gold is left. A candidate refused for its share (Refused)
    -- is judged with that gold, at most COUNT.MORE_SHARE of the budget, by every rule a pick has; the best by the Picks
    -- formula (Rate, its floor one share of the count's places) takes one more place after the others, again while one
    -- passes, up to MAX_PICKS in all. It runs after the plan's last pass (FRV-240), so the picks before it keep their
    -- places and their gold. A count set by hand stays your number.
    -- Returns how many places it added, and whether it judged any candidate with that gold
    local function MorePicks()
        if not PP.P.dynamic or #chosen < PP.P.places then return 0, false end
        local share, rateShare, added, looked = PP.P.perPick, PP.P.rateShare, 0, false
        local first = wide.share or PP.P.readShare or share -- the share they were refused for
        wide.gold = math_max(wide.gold, PP.P.budgetLeft) -- why one is none is judged with the gold before these picks (FRV-747)
        local again = {}
        for i, c in ipairs(candidates) do
            if not taken[i] and c.kind ~= "level" and not c.campOut and Refused(c) then again[#again + 1] = i end
        end
        PP.P.goldAhead, PP.P.rateShare = 0, PP.P.budget / PP.P.slots
        while again[1] and #chosen < MAX_PICKS do
            PP.P.perPick = math_min(PP.P.budgetLeft, COUNT.MORE_SHARE * PP.P.budget)
            if PP.P.perPick <= first + 0.5 then break end -- no more than the share that did not pay for it
            looked = true
            local picks, lost, left, best = {}, {}, {}, nil
            for _, i in ipairs(again) do
                if not taken[i] then
                    Break()
                    local ok, pick = pcall(Evaluate, candidates[i])
                    if not ok and geterrorhandler then geterrorhandler()(pick) end
                    -- no pick with this gold is none with less, and Crafting diversity once full stays full (FRV-364)
                    if ok and pick and not KeptOut(pick) then
                        picks[i] = pick
                        left[#left + 1] = i
                    end
                end
            end
            FM.PicksCooldownChoice(candidates, picks, lost) -- of the recipes that share a cooldown only the best (FRV-521)
            for _, i in ipairs(left) do
                local pick = picks[i]
                if pick then
                    pick.rate = Rate(pick)
                    if pick.rate > 0 and (not best or pick.rate > picks[best].rate) then best = i end
                end
            end
            if not best then break end
            local pick = picks[best]
            for i, d in ipairs(candidates) do
                if d.row.key == pick.key then taken[i] = true end -- one pick per item
            end
            why[pick.key] = nil
            pick.wideShare, pick.moreGold = first, true -- the summary names it and the gold it got
            Commit(pick, ShownRank(#chosen + 1))
            TakePlace(pick)
            Joined(pick)
            chosen[#chosen + 1] = pick
            chosenKey[pick.key] = true
            added = added + 1
            Settle()
            again = left
        end
        PP.P.perPick, PP.P.rateShare = share, rateShare
        return added, looked
    end

    local Finished
    local function Step()
        -- how far the plan is, its places filled, for the loader over the tables (FRV-406, trade/calc/): each planning
        -- pass in its own slice of the plan step, so the plan planned again (FRV-240) does not move the bar back (FRV-479)
        if ctx.onStep then ctx.onStep(FM.PlanPassShare((ctx.passes or 0) + PP.P.pass, #chosen / math_max(1, tonumber(PP.P.places) or 1))) end
        -- a frozen pick whose place it is takes it (FRV-404), then a set pick whose place it is
        while frozenIn[frozenNext] and frozenIn[frozenNext].frozenPos <= #chosen + 1 do PlaceFrozen() end
        local c = setIn[setNext]
        if c and c.set.pos <= #chosen + 1 then
            PlaceSet()
            Settle()
            return NextStep(Step)
        end
        -- the next pick's share: the gold left, less what your set picks to come keep, over the places still open for
        -- the plan's own picks (the first pass: one pick's share of all)
        local gold, ahead = Ahead()
        Shares(gold, ahead)
        PP.P.goldAhead = AheadGold()
        SecsAhead()
        -- a later place's share can be larger than the first look's: gold the plan had for one pick (FRV-786, Finished)
        if #chosen + ahead < PP.P.places then wide.look = math_max(wide.look, PP.P.perPick) end
        local best = Look(PP.P.places - #chosen - ahead)
        -- picks that share a crafting station take their places together (FRV-407)
        local g = group
        if g and setIn[setNext] and #chosen + ahead + #g.picks <= PP.P.places and PP.P.budgetLeft - gold > 0 then
            local fits, need, needGold = LeavesSets(g.picks)
            if fits then reserved, reservedGold = need, needGold else g = nil end -- (FRV-889)
        end
        if g and #chosen + ahead + #g.picks <= PP.P.places and PP.P.budgetLeft - gold > 0 then
            for _, pick in ipairs(g.picks) do
                for i, d in ipairs(candidates) do
                    if d.row.key == pick.key then taken[i] = true end
                end
                why[pick.key] = nil
                -- its size is the group's: it keeps it if the plan is planned again (FRV-240)
                PP.P.limited[pick.key] = pick.invest or 0
                Commit(pick, ShownRank(#chosen + 1))
                TakePlace(pick)
                Joined(pick)
                chosen[#chosen + 1] = pick
                chosenKey[pick.key] = true
            end
            Settle()
            if #chosen < PP.P.places and PP.P.budgetLeft > 0 or setIn[setNext] or frozenIn[frozenNext] then
                return NextStep(Step)
            end
            Finished()
            return
        end
        if not best and #chosen + ahead < PP.P.places and PP.P.budgetLeft - gold > 0 then best = WideLook(gold) end
        if best and setIn[setNext] and #chosen + ahead < PP.P.places and PP.P.budgetLeft - gold > 0 then best = BestBeside(best) end
        if best and #chosen + ahead < PP.P.places and PP.P.budgetLeft - gold > 0 then
            -- one pick per item
            for i, d in ipairs(candidates) do
                if d.row.key == candidates[best].row.key then taken[i] = true end
            end
            local pick = cache[best]
            -- one that got the empty places' gold (FRV-243): the summary names it (its tooltip's note went with FRV-547)
            if pick.wideShare then
                wide.got[pick.key], wide.no[pick.key] = pick.wideShare, nil
                why[pick.key] = nil
            end
            -- one that could not use more keeps its size if the plan is planned again (FRV-240)
            if not CanUseMore(candidates[best], pick) then PP.P.limited[pick.key] = pick.invest or 0 end
            Commit(pick, ShownRank(#chosen + 1))
            TakePlace(pick) -- a new craft item takes a place of Crafting diversity (FRV-364)
            Joined(pick)
            chosen[#chosen + 1] = pick
            chosenKey[pick.key] = true
            Settle()
            if #chosen < PP.P.places and PP.P.budgetLeft > 0 or setIn[setNext] or frozenIn[frozenNext] then
                return NextStep(Step)
            end
        elseif setIn[setNext] or frozenIn[frozenNext] then
            -- the plan picks no more here: your next set or frozen pick takes the next place
            PlaceNext()
            Settle()
            return NextStep(Step)
        end
        Finished()
    end

    -- The last look of a light pass (FRV-769): the rows outside the plan with units that came or left since the last pass, those
    -- shown out of scope too, each judged on its own after the plan's picks took theirs, with the gold they leave. One that
    -- is a pick goes into light.new when a place is free, or when it beats (by light.beats) the weakest pick of the plan's own
    -- choice: accepted and frozen picks and the numbers you set stay in every plan. Then a new plan is made
    local function SomethingNew()
        for i, c in ipairs(candidates) do
            if light.changed[c.row.key] and not taken[i] then fresh[#fresh + 1] = c end
        end
        if not fresh[1] then return end
        local share, rateShare, goldAhead, tried = PP.P.perPick, PP.P.rateShare, PP.P.goldAhead, PP.P.tried
        Shares(0, 0)
        PP.P.goldAhead = 0
        PP.P.rateShare = PP.P.budget / PP.P.slots -- (the order's floor of the first pick: the same for all of them)
        local weakest
        for _, p in ipairs(chosen) do
            local set = p.cand and p.cand.set
            if not p.frozen and (not set or set.pin) then weakest = math_min(weakest or math.huge, Rate(p)) end
        end
        local free = #chosen < PP.P.slots
        for _, c in ipairs(fresh) do
            local key = c.row.key
            if c.kind ~= "level" and not (PP.P.hidden[key] or PP.P.removed[key] or PP.P.want[key]) and (free or weakest) then
                Break()
                local ok, pick = pcall(Judged, c)
                if not ok then
                    if geterrorhandler then geterrorhandler()(pick) end
                    pick = nil
                end
                if KeptOut(pick) then pick = HeldCraft(c, pick) end
                if pick and (free or Rate(pick) > light.beats * weakest) then
                    light.new = key
                    break
                end
            end
        end
        PP.P.perPick, PP.P.rateShare, PP.P.goldAhead, PP.P.tried = share, rateShare, goldAhead, tried
    end

    -- The steps of a light pass (FRV-768): the picks of the plan in their order, and nothing is chosen. A pick out of scope is
    -- judged again after the pick its plan dropped it at, those that drop there no more after the last one (with a place and
    -- gold left; a full plan ends before it looks)
    local function LightStep()
        local c, f, k = setIn[setNext], frozenIn[frozenNext], keptIn[keptNext]
        if c or f or k then
            if k and not (c and c.set.pos < k.pos) and not (f and f.frozenPos < k.pos) then PlaceKept() else PlaceNext() end
            Settle()
            local gold, ahead = Ahead()
            Shares(gold, ahead)
            PP.P.goldAhead = AheadGold()
            SecsAhead()
            Look(0, function(d) return d.valid and not d.drop and light.after[d.row.key] == #chosen end)
            return NextStep(LightStep)
        end
        if #chosen < PP.P.places and PP.P.budgetLeft > 0 then
            Shares(0, 0)
            PP.P.goldAhead = 0
            Look(0, function(d) return d.valid and not d.drop end)
        end
        if not next(out.pickSetDropped) then SomethingNew() end
        Finished()
    end

    -- picks a and b merged: b's picks (your set picks out of scope, in their order) in their places pos, a's in the
    -- places between
    local function Placed(a, b)
        local list, ai, bi = {}, 1, 1
        while a[ai] or b[bi] do
            local s = b[bi]
            if s and (s.cand.set.pos <= #list + 1 or not a[ai]) then
                list[#list + 1] = s
                bi = bi + 1
            else
                list[#list + 1] = a[ai]
                ai = ai + 1
            end
        end
        return list
    end

    -- FRV-952: a character's station that none of the plan's picks came to need while candidates wait for another: the plan is
    -- made anew without it (the one chosen: the next best, or none when it only kept a material from being crafted, FRV-1003;
    -- your own pick's whose number ended: the choice is open again).
    -- Returns the context of that plan, nil when each had its say
    local function OtherStation()
        local used, tried, skip = {}, nil, nil
        for _, p in ipairs(chosen) do
            local who, names = FM.CampNeeds(FM.CampCraftOf(p))
            if names[1] then used[who] = true end
        end
        for who, name in pairs(PP.P.camp.at) do
            local waits, by = false, PP.P.camp.by[who]
            for i, c in ipairs(candidates) do
                if not taken[i] and c.campOther and FM.CampNeeds(c.row.craft) == who then waits = true end
            end
            local refused = not used[who] and FM.CampRefused(candidates, who) -- (a material, FRV-1003)
            waits = waits or refused
            -- (one of yours waits for a pick whose number ended: the choice is yours' again, FRV-1215)
            local yours = false
            for _, p in ipairs(by and out.pickSetDropped[by] and wait.picks or EMPTY) do yours = yours or p.waits.char == who end
            if not yours and (used[who] or not waits) then
                -- it serves the plan, or keeps nothing out
            elseif by then
                if out.pickSetDropped[by] then
                    skip = skip or setmetatable({}, { __index = ctx.campSkip })
                    skip[by] = true
                end
            else
                local was = ctx.campTried and ctx.campTried[who] or EMPTY
                local anew = refused and not was[name]
                for _, other in ipairs(PP.P.camp.options[who] or EMPTY) do anew = anew or other ~= name and not was[other] end
                if anew then
                    tried = tried or setmetatable({}, { __index = ctx.campTried })
                    tried[who] = setmetatable({ [name] = true }, { __index = was })
                end
            end
        end
        if not (tried or skip) then
            -- (kept out by a station the plan has no use for: it was no pick beside the others in its own try either)
            for i, c in ipairs(candidates) do
                if c.campOther and not taken[i] and not used[(FM.CampNeeds(c.row.craft))] then
                    c.campOut, c.campOther, c.keptOut = nil, nil, nil
                    c.drop = { why = "it is no pick once the plan's picks have what they need", after = 0, gold = false }
                end
            end
            return nil
        end
        return setmetatable({ funds = funds, owned = PP.P.owned, counted = PP.P.counted, listed = out.pickListed,
            campTried = tried or ctx.campTried, campSkip = skip or ctx.campSkip, passes = (ctx.passes or 0) + PP.P.pass },
            { __index = ctx.root or ctx })
    end

    Finished = function()
        -- FRV-240: a pass that left places empty with gold unplanned is planned again with the places it filled, while one
        -- of its own picks could use more; its picks that could not keep their size (P.keep of the next pass). A later
        -- pass plans again when places stayed empty or another pick reached what it can use, at most 4 passes in all
        -- (each in frames of its own: done() follows the last one). Your set picks keep their numbers and places
        local isSet = {}
        for _, p in ipairs(setChosen) do isSet[p] = true end
        local own, more = 0, false
        for _, p in ipairs(chosen) do
            if not isSet[p] then
                own = own + 1
                if PP.P.limited[p.key] == nil then more = true end
            end
        end
        local changed = #chosen < PP.P.places
        if not changed and PP.P.pass > 1 then
            for key in pairs(PP.P.limited) do
                if PP.P.keep[key] == nil then changed = true end
            end
        end
        -- while the count is dynamic (FRV-268) gold also flows back when every place is filled: one of its own picks
        -- could not use more (its gold stays its own) while another could; with the count set by hand it stays as it is
        if not changed and PP.P.dynamic and PP.P.pass == 1 and next(PP.P.limited) ~= nil then changed = true end
        if not light and PP.P.pass < 4 and own > 0 and more and changed and PP.P.budgetLeft > 0 and PP.P.budgetLeft >= 0.01 * PP.P.budget then
            RefusedFirst()
            local short = ctx.again and ctx.again.short or ShortReason(candidates, taken, chosen, why)
            local again = setmetatable({ funds = funds, owned = PP.P.owned, counted = PP.P.counted, listed = out.pickListed,
                dynamic = PP.P.dynamic == true, slots = PP.P.slots, countWhy = PP.P.countWhy, minSlots = PP.P.minSlots, formula = PP.P.formula,
                again = { pass = PP.P.pass + 1, places = #chosen, keep = PP.P.limited, short = short, wide = wide, camp = PP.P.camp },
                root = ctx.root or ctx }, { __index = ctx })
            PP.P = nil
            return NextStep(function() return FM.PlanPass(out, again) end)
        end
        -- the gold its picks leave goes to dearer ones, one more place each (FRV-751)
        local more, looked = 0, false
        if not light then
            more, looked = MorePicks()
            local other = OtherStation()
            if other then
                PP.P = nil
                return NextStep(function() return FM.PlanPass(out, other) end)
            end
        end
        -- what a station keeps out says so, whenever it came into the plan (FRV-952); units held that are none for another
        -- reason keep theirs
        for i, c in ipairs(candidates) do
            if c.campOut and not taken[i] and not (first[i] and not FM.CampCrafts(first[i].kind)) then
                c.keptOut = c.campOut
                c.drop = { why = c.campOut, after = 0, tried = c.drop and c.drop.tried, gold = false }
            end
        end
        -- done: the plan (your set picks in their places), then further good picks outside it (each on its own);
        -- recipes to level for are kept apart (out.pickLevels), they are nothing to do now
        local plan = chosen
        for i, p in ipairs(plan) do p.rank = ShownRank(i) end
        FM.CampRanks(#plan + #doneIn)
        local shown = {}
        for _, p in ipairs(plan) do shown[p.key] = true end
        for _, p in ipairs(wait.picks) do shown[p.key] = true end
        for _, p in ipairs(doneIn) do shown[p.key] = true end
        for _, p in ipairs(setExtra) do shown[p.key] = true end
        -- FRV-453: a craft your materials covered on its own that the plan's picks left without them is kept out by
        -- Crafting diversity now, not by the places: its note names the picks that took them and the limit
        for i, c in ipairs(candidates) do
            local p = first[i]
            if p and p.fromHeld and not c.drop and not shown[p.key] then
                Break()
                local ok, now = pcall(Judged, c)
                local kept = ok and now and DiversityOut(now)
                if kept and not HeldCraft(c, now) then c.drop = { why = kept, after = #chosen, tried = PP.P.tried, gold = false } end
            end
        end
        -- (picks that share a crafting station, FRV-407: one entry, all of them or none, none already shown)
        local extra = {}
        for i, c in ipairs(candidates) do
            local p = first[i]
            if p and c.kind ~= "level" and not shown[p.key] then extra[#extra + 1] = { rate = p.rate, picks = { p } } end
        end
        for _, g in ipairs(firstGroups) do extra[#extra + 1] = { rate = g.rate, picks = g.picks } end
        table_sort(extra, function(a, b) return a.rate > b.rate end)
        local outside = {}
        for _, e in ipairs(extra) do
            if #plan + #outside + #setExtra >= MAX_SHOWN then break end
            local fits = #plan + #outside + #setExtra + #e.picks <= MAX_SHOWN
            for _, p in ipairs(e.picks) do
                if shown[p.key] then fits = false end
            end
            for _, p in ipairs(fits and e.picks or EMPTY) do
                shown[p.key] = true
                why[p.key] = nil
                p.extra = true
                outside[#outside + 1] = p
                -- why it is not in the plan, and its use step marking your units the plan's picks take (FRV-133)
                local drop = p.cand and (p.cand.of or p.cand).drop
                local ok, note = pcall(OutsideNote, p, drop, chosen)
                p.outAfter = drop and drop.after or nil -- (a light pass looks there again, FRV-768)
                if not ok and geterrorhandler then geterrorhandler()(note) end
                -- (what out of scope means is the tooltip of the heading row "Also good, but out of scope", FRV-547)
                -- (one its station keeps out says from when it can be crafted, FRV-1215)
                p.campLater = drop and FM.CampCrafts(p.kind) and drop.why == p.cand.campOut and p.cand.campLater or nil
                p.outNotes = ok and note and FM.CampOutNote(p, note) or 0
                FM.PickRemark(p)
            end
        end
        -- your set picks out of scope keep their places there (FRV-188): they take nothing of the plan
        for _, p in ipairs(setExtra) do
            p.extra = true
            p.campLater = FM.CampCrafts(p.kind) and select(3, FM.CampWhy(p.cand.row.craft)) or nil
            FM.PickAmountOut(p)
            FM.PickRemark(p)
        end
        -- the completed picks (FRV-626) in their places between the plan's
        local picks, nextDone = {}, 1
        for i = 1, #plan + 1 do
            while doneIn[nextDone] and (doneIn[nextDone].frozenPos <= #picks + 1 or i > #plan) do
                picks[#picks + 1] = doneIn[nextDone]
                nextDone = nextDone + 1
            end
            picks[#picks + 1] = plan[i]
        end
        for _, p in ipairs(wait.picks) do picks[#picks + 1] = p end
        FM.CampRanks(#plan + #doneIn, picks)
        for _, p in ipairs(Placed(outside, setExtra)) do picks[#picks + 1] = p end
        -- a set pick shows your number (FRV-188, ShowSet)
        for _, p in ipairs(picks) do
            local set = p.cand and p.cand.set
            if set then ShowSet(p, p.cand) end
            if set and set.was and FM.PinShown(p, set) then out.pickSetDropped[p.key] = "fewer units of it than the plan gave it" end
        end
        -- why the plan has fewer picks than Y: as its first pass found it (FRV-240: a pass planned again with the places
        -- the first one filled fills them, the reason stays)
        out.pickShort = ctx.again and ctx.again.short or ShortReason(candidates, taken, chosen, why)
        -- FRV-747: a candidate refused for its share in the first look names the rule that really stops it, where a
        -- bigger budget would not help: it is judged again after the plan's picks with all the gold left. Kept out by
        -- Crafting diversity: that (also while even that gold does not pay for it); refused for another reason: that one,
        -- with the gold it was judged with. All the gold left is also what the empty places had (wide.gold) when a later
        -- pick, or the plan made again, took it, and, where that is still too little, the largest share of a later place
        -- (wide.look, FRV-786: every place filled, so none was ever empty): judged in the finished plan, so what its picks
        -- took counts too (the limit's places, a cooldown, materials). The share stays the reason of one that would be a pick with that gold
        -- (one candidate of the item is enough), or that needs more than that; with the gold left offered to it (FRV-751),
        -- one whose single piece costs more than half of the budget, the most such a pick takes, says that
        local half = looked and COUNT.MORE_SHARE * PP.P.budget or nil
        local function TooDear(c)
            local cost = half and PieceCost(c)
            return cost and cost > half and string_format("one piece costs %s: more than half your budget", M(cost)) or nil
        end
        local share, triedWas, left, goldLeft, real = PP.P.perPick, PP.P.tried, PP.P.budgetLeft, PP.P.goldLeft, {}
        local golds = { math_max(0, left, wide.gold) }
        if wide.look > golds[1] then golds[2] = wide.look end
        for i, c in ipairs(candidates) do
            local key = c.row.key
            if c.shareShort and not taken[i] and not shown[key] and real[key] ~= false and ShareRefused(why[key]) then
                local pick, reason = nil, why[key]
                for _, gold in ipairs(golds) do
                    if pick or not ShareRefused(reason) then break end
                    PP.P.perPick, PP.P.budgetLeft, PP.P.goldLeft = gold, gold, goldLeft + gold - left
                    -- with no more gold left than its share it would only be refused for that again
                    if gold > (PP.P.readShare or 0) + 0.5 then
                        Break()
                        local ok, now, whyNot = pcall(Judged, c)
                        if ok then
                            pick, reason = now, whyNot
                        elseif geterrorhandler then
                            geterrorhandler()(now)
                        end
                    end
                end
                -- the limit is about what the plan would craft new, never about units you hold whose deposit is too dear
                local kept
                if pick then
                    kept = KeptOut(pick)
                    if kept and HeldCraft(c, pick) then kept = nil end
                elseif ShareRefused(reason) and not c.stockOnly and string_sub(reason, 1, #DEPOSIT_SHORT) ~= DEPOSIT_SHORT then
                    kept = DiversityOut({ key = key, kind = c.kind })
                end
                if kept then
                    real[key] = kept
                elseif pick then
                    real[key] = TooDear(c) or false
                elseif reason and not ShareRefused(reason) then
                    real[key] = real[key] or string_format("with all %s left: %s", M(PP.P.perPick), reason)
                elseif reason then
                    real[key] = real[key] or TooDear(c)
                end
            end
        end
        PP.P.perPick, PP.P.tried, PP.P.budgetLeft, PP.P.goldLeft = share, triedWas, left, goldLeft
        for key, reason in pairs(real) do why[key] = reason or why[key] end
        FM.PicksUnderWhy(candidates, why, shown)
        local levelTop = {}
        for _, p in ipairs(levels) do levelTop[p.key] = true end
        for _, c in ipairs(candidates) do
            if c.valid and not why[c.row.key] and not shown[c.row.key] then
                if c.kind == "level" then
                    -- what it needs that you do not have yet: the skill, your character level, or both (another
                    -- character's recipe: that character's, FRV-12)
                    local needs = {}
                    local who = FM.CraftOtherChar(c.row.craft)
                    if c.req and c.skill and c.req > c.skill then
                        needs[#needs + 1] = string_format("skill %d%s (%s %d)", c.req, c.rank and " and " .. c.rank or "", who and (who .. " has") or "you have", c.skill)
                    end
                    if c.charLevel and (c.level or 0) > c.charLevel then
                        needs[#needs + 1] = string_format("level %d (%s %d)", c.level, who and (who .. " is") or "you are", c.charLevel)
                    end
                    -- a crafting station over your skill (FRV-362): "Leatherworking 300 for a Sewing Machine (you have 297)"
                    local s = c.station
                    if s and s.req then
                        needs[#needs + 1] = string_format("%s %d for %s (%s %d)", s.prof or "?", s.req, FM.StationName(s.name),
                            who and (who .. " has") or "you have", s.skill or 0)
                    end
                    -- a station you lack with none on the AH (FRV-407): "a Sewing Machine: none on the AH now"
                    if c.none then needs[#needs + 1] = FM.StationName(c.none.name) .. ": none on the AH now" end
                    why[c.row.key] = "needs " .. table_concat(needs, " and ")
                        .. (levelTop[c.row.key] and ", one of the best recipes to level for" or "")
                else
                    -- one Crafting diversity kept out says so (FRV-364)
                    why[c.row.key] = c.keptOut or "a good candidate, but others earn more"
                end
            end
        end
        if not light then FM.PicksKeepLooks(picks) end
        for i, p in ipairs(picks) do
            p.rank = i
            Finish(p)
        end
        FM.CampRemark(picks)
        FM.PicksOnlyWith(picks)
        for _, p in ipairs(levels) do Finish(p) end
        out.picks = picks
        out.pickSoldBack = FM.PicksSoldBack(picks)
        -- your bags and bank as this plan read them, for the plan made again after an edit (FRV-154, FRV-188)
        out.pickOwned = PP.P.owned
        -- and what its frozen picks took of them and of the listings (FM.FrozenTake, FRV-1033)
        for _, e in pairs(PP.P.frozenTook or EMPTY) do e.wants = nil end
        for _, p in ipairs(doneIn) do -- (completed before the plan: nothing)
            PP.P.frozenTook = PP.P.frozenTook or {}
            PP.P.frozenTook[p.key] = { used = {}, stock = {}, done = true }
        end
        out.pickFrozenTook = PP.P.frozenTook
        Totals(out) -- the plan's totals for the summary line: its picks, the gold it needs, the sum of its Expected
        out.pickLevels = levels
        out.pickBudget = PP.P.budget
        out.pickSlots = PP.P.slots
        out.pickMinSlots = PP.P.minSlots ~= PP.P.slots and PP.P.minSlots or nil
        -- a dynamic count (FRV-268): why the plan has this many picks; fewer than the count chose = why the plan itself
        -- found fewer (each reading was on its own: FRV-133's reasons)
        out.pickDynamic = PP.P.dynamic or nil
        -- (the count's own picks: without those of the gold left, FRV-751)
        out.pickCountWhy = PP.P.dynamic and (#plan - more < PP.P.slots and out.pickShort or PP.P.countWhy) or nil
        -- the Picks formula it was made with (FRV-368): a plan made again after an edit keeps it
        out.pickFormula = PP.P.formula
        -- the places the last pass shared the budget over and the share the picks out of scope were judged with (FRV-240:
        -- a pick out of scope made again on its own, FM.RemakePick, takes the same)
        out.pickPlaces, out.pickShare = PP.P.places, PP.P.readShare
        out.pickWhy = why
        -- FRV-282: the plan picks of the plan shown before (ctx.beforePicks, read at the first pass) that this plan no
        -- longer has, each with why (the summary says so: a plan made again, by Auto-refresh or an edit, never drops
        -- picks silently)
        local gone = {}
        if ctx.beforePicks then
            local inPlan, outScope, kept = {}, {}, {}
            for _, p in ipairs(picks) do
                if p.extra then outScope[p.key] = true else inPlan[p.key] = true end
            end
            for _, c in ipairs(candidates) do
                if c.keptOut then kept[c.row.key] = c.keptOut end
            end
            for _, key in ipairs(ctx.beforePicks) do
                if not inPlan[key] then
                    gone[#gone + 1] = { key = key, why = why[key] or kept[key]
                        or (outScope[key] and "out of scope now: other picks earn "
                            .. (COUNT.EARN[PP.P.formula] or COUNT.EARN.ppg))
                        or "no candidate of the plan now (not on the Craft, Vendor or Flip tab)" }
                end
            end
        end
        out.pickLeft = gone[1] and gone or nil
        -- FRV-243: the picks that took the empty places' gold (by key: the share that did not pay for them), and the
        -- candidates refused for their share that are no pick with it either (the gold of the empty places); a later
        -- pass carries the first pass's on
        -- got: the plan's picks that took their place so in this pass (their tooltip says so); no: never a plan pick
        -- (review round 1 of PR 109: one judged so in an earlier pass can be an ordinary pick of this one)
        -- more: of those got the gold left once the count's places were filled (FRV-751), with the gold each got
        local got, no, moreGot = {}, {}, {}
        for key, g in pairs(wide.no) do no[key] = g end
        local carried = ctx.again and ctx.again.wide
        for key, g in pairs(carried and carried.no or EMPTY) do if not no[key] then no[key] = g end end
        for _, p in ipairs(plan) do
            no[p.key] = nil
            if p.wideShare then got[p.key] = p.wideShare end
            if p.moreGold then moreGot[p.key] = p.invest or 0 end
        end
        out.pickWide = (next(got) or next(no)) and { got = got, no = no, more = next(moreGot) and moreGot or nil } or nil
        out.pickRank, out.pickExtra = {}, {}
        for _, p in ipairs(picks) do
            out.pickRank[p.key] = p.rank
            if p.extra or p.waits then out.pickExtra[p.key] = true end
        end
        local remembered, rememberErr = light and true or pcall(FM.RememberDips, plan) -- (FRV-248, trade/picks/Flip.lua)
        if not remembered and geterrorhandler then geterrorhandler()(rememberErr) end
        -- the plan log marks the picks planned around your set picks, your removals or an edit (FRV-188): a plan made
        -- again after one (P.asOf) is no choice of the formula's own
        -- (a plan read again, FRV-768, is the one logged)
        local ok, err = light and true or pcall(LogPlan, picks, PP.P.asOf ~= nil or setChosen[1] ~= nil or wait.set[1] ~= nil or next(PP.P.removed) ~= nil)
        if not ok and geterrorhandler then geterrorhandler()(err) end
        PP.P = nil
    end
    local function Begin()
        -- your frozen picks take what they still need first (FRV-404)
        for _, p in ipairs(wait.frozen) do p.frozenTaken = FM.FrozenTake(p) end
        FM.ReserveLinks(Settle(), wait.frozen)
        LateSets()
        Reserve()
        if light then return LightStep() end
        Step()
    end
    if ChooseCount() or StationsAlone() then return NextStep(Begin) end
    Begin()
end
