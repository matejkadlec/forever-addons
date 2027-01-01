local _, FM = ...

-- Frozen plans, saved with the pick as it was shown, and the linked picks of the plan being made
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_huge = math.huge
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local table_sort = table.sort

local EMPTY = PP.EMPTY
local Ladder, StockOf = PP.Ladder, PP.StockOf
local LiveNote = PP.LiveNote
local Apply = PP.Apply

---------------------------------------------------------------- frozen plans (FRV-404)
-- "Freeze this plan" (a Picks row's menu, trade/PickState.lua FM.FreezePick): one pick of the plan stays exactly as it was shown
-- (its amount, Invest, Expected, steps and tooltip) while the other picks follow Auto-refresh and Refresh. It is saved
-- per character (r.frozenPicks[character][key] = { pick = the pick as shown, FM.FrozenCopy; pos = its place in the plan;
-- at = when you froze it }), so it stays across new plans and /reload, with "Keep edits" on or off. Every plan
-- (FM.ComputePicks) puts a copy of it in its place, and it takes what it still needs first (FM.FrozenNeeds,
-- FM.FrozenTake): the gold (its Invest less what was bought for it, at its prices, and less what its crafts made no
-- longer need), the AH units it still buys and your units its crafts still use, so the plan's other picks are chosen
-- for what is left; its item is no choice of the plan's, and it counts in "Picks N" like a set pick. Its progress
-- (crafts, purchases) counts from its own plan as before: what its plan had given it of the purchases when you froze it
-- stays its own (frozenBought), and the purchases since are its own first, before the plan's other picks get any
-- (FM.FrozenBoughtFor). A flip counts what you bought of its item since the scan it came from (as its live check
-- does); a vendor resell has no progress, as in the plan: it keeps its whole Invest. When the AH lists fewer units at
-- its "up to" price than it still buys (frozenShort) it stays frozen with a red note: you decide, Unfreeze plans it
-- anew. It ends by "Unfreeze this plan" (FM.UnfreezePick: the plan chooses the item by its own numbers again, a number
-- you set on it applies again), by Ignore, once it is completed (FRV-626) and by Mark as completed; Hide plan from Picks
-- keeps it away for a time. Since 1.167 its Amount can be set (FM.SetFrozenAmount: your new target, its progress kept);
-- Edit pick... and Remove from Picks wait until you unfreeze it

-- This character's frozen picks { [key] = entry }; create: make the tables when there are none
function FM.FrozenPicksOf(create)
    local r = FM.R()
    if not r then return nil end
    if type(r.frozenPicks) ~= "table" then
        if not create then return nil end
        r.frozenPicks = {}
    end
    local char = FM.PlayerName()
    local mine = r.frozenPicks[char]
    if type(mine) ~= "table" then
        if not create then return nil end
        mine = {}
        r.frozenPicks[char] = mine
    end
    return mine, r, char
end

-- The one-time repair of the frozen picks' targets (FRV-890, R.targetsRepair; a bucket at this number or above is left
-- alone): until 1.225.16 an automatic plan that could make only a part of a carried pick showed the plan's old number, and
-- a pick frozen or accepted from it kept it: "make 54" with the materials of 19, and 54 for the craft queue. Its target
-- becomes what its plan makes and what was crafted before; one whose plan makes none (a Stock pick) loses its make step.
-- A number you set stays. Returns how many changed
local TARGETS_REPAIR = 1
FM.TARGETS_REPAIR = TARGETS_REPAIR -- the test of FRV-437 marks a bucket one above it

function FM.RepairFrozenTargets(r)
    if type(r) ~= "table" or (type(r.targetsRepair) == "number" and r.targetsRepair >= TARGETS_REPAIR) then return 0 end
    r.targetsRepair = TARGETS_REPAIR
    local fixed = 0
    for _, mine in pairs(type(r.frozenPicks) == "table" and r.frozenPicks or EMPTY) do
        for _, e in pairs(type(mine) == "table" and mine or EMPTY) do
            local p = type(e) == "table" and type(e.pick) == "table" and e.pick or EMPTY
            if not p.amountSet and type(p.target) == "number" and type(p.made) == "number" then
                local can = p.made + (tonumber(p.base) or 0)
                if can >= 1 and p.target > can then
                    p.target, fixed = can, fixed + 1
                elseif can < 1 and p.kind == "stock" and p.makeStep == 1 and type(p.steps) == "table" then
                    table.remove(p.steps, 1)
                    for i, line in ipairs(type(p.reasons) == "table" and p.reasons or EMPTY) do
                        if type(line) == "table" and line[1] == "p" and line[2] == "Make" then
                            table.remove(p.reasons, i)
                            break
                        end
                    end
                    p.target, p.since, p.base, p.makeStep, fixed = nil, nil, nil, nil, fixed + 1
                end
            end
        end
    end
    return fixed
end

-- Your frozen pick of an item as saved (nil: none)
function FM.FrozenPickEntry(key)
    local mine = FM.FrozenPicksOf(false)
    local e = mine and mine[key]
    return type(e) == "table" and type(e.pick) == "table" and e or nil
end

-- Saves your frozen pick of an item (e = its entry), or drops it (e nil); the tables go once empty
function FM.SaveFrozenPick(key, e)
    if type(key) ~= "string" then return end
    local mine, r, char = FM.FrozenPicksOf(e ~= nil)
    if not mine then return end
    mine[key] = e
    if next(mine) == nil then r.frozenPicks[char] = nil end
    if next(r.frozenPicks) == nil then r.frozenPicks = nil end
end

-- A pick copied for keeping (the saved one, and each plan's own copy of it): strings, booleans, finite numbers and
-- tables of them; its row and the pass's tables (cand, trial) and anything else stay out
function FM.FrozenCopy(v, depth, seen)
    local t = type(v)
    if t == "string" or t == "boolean" then return v end
    if t == "number" then return (v == v and v ~= math.huge and v ~= -math.huge) and v or nil end
    if t ~= "table" then return nil end
    depth, seen = depth or 0, seen or {}
    if depth > 8 or seen[v] then return nil end
    seen[v] = true
    local out = {}
    for k, x in pairs(v) do
        local kt = type(k)
        if (kt == "string" and k ~= "row" and k ~= "cand" and k ~= "trial") or (kt == "number" and k == k) then
            out[k] = FM.FrozenCopy(x, depth + 1, seen)
        end
    end
    seen[v] = nil
    return out
end

-- Your frozen picks as a plan takes them, the well formed ones by their places: { key, pick, pos, at }
function FM.FrozenPickList()
    local list = {}
    for key, e in pairs(FM.FrozenPicksOf(false) or EMPTY) do
        if type(key) == "string" and type(e) == "table" and type(e.pick) == "table" and e.pick.key == key then
            list[#list + 1] = { key = key, pick = e.pick, pos = math_max(1, math_floor(tonumber(e.pos) or 1)), at = tonumber(e.at) or 0 }
        end
    end
    table_sort(list, function(a, b)
        if a.pos ~= b.pos then return a.pos < b.pos end
        return a.key < b.key
    end)
    return list
end

-- The frozen picks a new plan keeps: one of an item you ignore ends (as a set pick's does), a malformed one goes, and
-- with "Hide completed plans automatically" (FRV-626, on by default) a completed one leaves with its number. Returns
-- them and the items of the completed ones that left ({ key, ... }, the sniper follows: they buy nothing more).
-- Third: what those that left had bought since the new plan's moment (FM.PlanMoment), its trade.pickSpent (nil: nothing)
function FM.KeptFrozenPicks()
    local mine = FM.FrozenPicksOf(false)
    if not mine then return nil, {} end
    local keep, done = {}, {}
    local hide = FM.GetSettings().tablePicksHideDone ~= false
    for _, e in ipairs(FM.FrozenPickList()) do
        if not FM.IsExcluded(e.key) then
            local finished = FM.PickDone(e.pick)
            if finished then e.pick.doneAt = e.pick.doneAt or FM.Now() end
            if hide and finished then done[#done + 1] = e.key else keep[e.key] = true end
        end
    end
    local drop = {}
    for key in pairs(mine) do
        if not keep[key] then drop[#drop + 1] = key end
    end
    if drop[1] then FM.KeepShares() end
    local spent, moment = {}, FM.PlanMoment()
    local shown = type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY
    for _, key in ipairs(drop) do
        local entry = FM.FrozenPickEntry(key)
        if entry then
            -- the plan shown until this one is made: it has the pick still, or had it hidden
            local there = false
            for _, p in ipairs(shown) do there = there or type(p) == "table" and p.frozen and p.key == key end
            if not there and shown ~= EMPTY then FM.SpendShare(entry.pick) end
            local spans = type(entry.pick.boughtIn) == "table" and entry.pick.boughtIn or EMPTY
            local last, since = spans[#spans], 0
            for _, n in pairs(last and moment and last.at >= moment and last.n or EMPTY) do since = since + n end
            if since > 0 then spent[#spent + 1] = FM.SpentPick(entry.pick) end
        end
        FM.SaveFrozenPick(key, nil)
    end
    for _, key in ipairs(done) do FM.SaveSetPick(key, nil) end
    return FM.FrozenPickList(), done, spent[1] and spent or nil
end

-- The picks the purchases of an item are shared over (FRV-626): those given, your frozen picks that are not among them
-- (one you hid, a completed one: what was bought for it stays its own) and those that left the plan shown
-- (trade.pickSpent, FM.SpendShare)
function FM.SharingPicks(picks)
    local list, has = {}, {}
    for _, p in ipairs(picks) do
        list[#list + 1] = p
        if type(p) == "table" and p.key then has[p.key] = true end
    end
    for _, e in ipairs(FM.FrozenPickList()) do
        if not has[e.key] then list[#list + 1] = e.pick end
    end
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.pickSpent) == "table" and FM.trade.pickSpent or EMPTY) do
        list[#list + 1] = p
    end
    return list
end

-- The number of a pick that is frozen now, or whose count starts again now: after all the others of this character (the
-- order they take the purchases in, FM.FrozenBoughtFor)
function FM.NextFrozenNo()
    local no = 0
    for _, e in ipairs(FM.FrozenPickList()) do no = math_max(no, tonumber(e.pick.frozenNo) or 0) end
    return no + 1
end

-- Whenever the picks that share the purchases change (one is accepted or frozen, leaves, starts its count again, is
-- unfrozen or hidden; FRV-626), each frozen pick keeps what was bought for it until now (frozenBought) and takes
-- purchases from now on (boughtAt). Else the purchases of one that goes, used up by its crafts, fell to the next: it
-- showed its materials as bought and the sniper stopped buying them. All of them at once, that one too (FM.SpendShare
-- keeps its count): the share of one counted from now beside one that still counts from earlier mixes their units
function FM.KeepShares()
    if not FM.BoughtSince then return end
    local now, list, kept = FM.Now(), {}, {}
    for _, e in ipairs(FM.FrozenPickList()) do list[#list + 1] = e.pick end
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        -- the others of the plan shown: one you unfroze shares with them, and a completed one that the plan being made
        -- left out already still has its own
        if type(p) == "table" and not (p.frozen and FM.FrozenPickEntry(p.key)) then list[#list + 1] = p end
    end
    for _, p in ipairs(list) do
        -- (a flip frozen before 1.167 has no share, FM.FrozenFlipBought)
        if not p.frozen and p.boughtAt or p.frozen and type(p.frozenAt) == "number" and (p.planAt or p.goalBase) then
            local got, spans = FM.ShareNow(p, list, now)
            kept[p.key] = { got = got, at = math_max(now, tonumber(p.boughtAt) or 0), spans = spans } -- (a hidden one is paused: later)
        end
    end
    for key, k in pairs(kept) do FM.SetShare(key, k.at, k.got, k.spans) end
end

-- What was bought for a pick until now, by item ({ [key] = units }; a frozen one's share among the frozen picks of list,
-- any other's as its plan counts it), and in which times (boughtIn: { at, to, n = { [key] = units }, skip } each, the
-- oldest first): since the plan shown, and since the moment of a plan being made (FM.PlanMoment: a pass takes seconds,
-- and you buy meanwhile). Their other picks count the purchases from there, and the units of before it are none of them.
-- With skip (FM.ShareSkip) and done (it was completed)
function FM.ShareNow(p, list, now)
    local trade = type(FM.trade) == "table" and FM.trade or EMPTY
    local shown = tonumber(trade.pickNow) or tonumber(trade.pickAt) or now
    local moment = FM.PlanMoment()
    local got, spans = {}, { { at = shown, n = {} }, skip = FM.ShareSkip(p, now), done = p.doneAt and true or nil }
    if moment and moment > shown and moment < now then
        spans[1].to, spans[2] = moment, { at = moment, n = {} }
    end
    local function Got(b, upTo)
        if p.kind == "vendor" then return FM.VendorFlipBought(p, upTo, list) end
        if not p.frozen and not p.boughtAt then return math_min(b.ah or 0, FM.UnitsBought(p, b.key, true, upTo)) end
        if type(p.planAt) == "number" then
            return FM.FrozenBoughtFor(p, b.key, p.planAt, FM.BoughtSince(b.key, p.planAt) or 0, list, upTo)
        end
        return FM.FrozenFlipBought(p, b.key, upTo, list)
    end
    for _, b in ipairs(FM.SharedBuys(p)) do
        got[b.key] = Got(b)
        for _, s in ipairs(spans) do
            s.n[b.key] = math_max(0, (s.to and Got(b, s.to) or got[b.key]) - Got(b, s.at))
        end
    end
    spans[#spans].to, spans[#spans].skip = now, spans.skip.n
    return got, spans
end

-- The units of a pick's purchases logged this very second until now: shared out already, none of those it takes from now
-- on (the log counts in seconds)
function FM.ShareSkip(p, now)
    local n = {}
    for _, b in ipairs(FM.BoughtSince and FM.SharedBuys(p) or EMPTY) do n[b.key] = FM.BoughtSince(b.key, now) end
    return { at = now, n = n }
end

-- A frozen pick takes purchases from `at` on and has got of those before (FM.ShareNow's got and spans; nil: what it had,
-- with skip): its saved copy and the one shown
function FM.SetShare(key, at, got, spans, skip)
    local entry = FM.FrozenPickEntry(key)
    local list = { entry and entry.pick or nil }
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if type(p) == "table" and p.key == key and (p.frozen or p.boughtAt) then list[#list + 1] = p end
    end
    for _, p in ipairs(list) do
        p.boughtAt = at
        if got then p.frozenBought, p.boughtIn = FM.FrozenCopy(got), FM.FrozenCopy(spans) end
        if skip then
            p.boughtIn = type(p.boughtIn) == "table" and p.boughtIn or {}
            p.boughtIn.skip = FM.FrozenCopy(skip)
        end
    end
end

-- A frozen pick you hid (FRV-627) keeps what was bought for it and takes no purchases until it is back: until then they
-- are the plan's (boughtAt = the end of its time). One shown again before that takes them from now on. Called when you
-- hide or show one, before each plan (StartPass) and each purchase (FM.PickMark): the hidden picks are the realm's, a
-- frozen pick is one character's, and another character may have hidden the item or shown it again
function FM.SyncPauses()
    if not FM.BoughtSince then return end
    local hidden, now, pause = FM.HiddenPicks(), FM.Now(), {}
    for _, e in ipairs(FM.FrozenPickList()) do
        local p, h = e.pick, hidden[e.key]
        local at = tonumber(p.boughtAt) or 0
        if not p.doneAt and type(p.frozenAt) == "number" and (p.planAt or p.goalBase) then
            if h and at ~= h.till then
                pause[#pause + 1] = { key = e.key, till = h.till }
            elseif not h and at > now then
                FM.SetShare(e.key, now, nil, nil, FM.ShareSkip(p, now))
            end
        end
    end
    if pause[1] then FM.KeepShares() end
    for _, e in ipairs(pause) do FM.SetShare(e.key, e.till) end
end

-- A frozen pick leaves the plan shown, or starts its count again (FRV-626, after FM.KeepShares): what was bought for it
-- until now stays its own for the plan's other picks, which count the purchases since the plan. The next new plan counts
-- from its own moment and needs only what was bought since (FM.KeptFrozenPicks). moved: units of it that go over to its
-- new target instead ({ [key] = units }, FM.SetFrozenAmount). Returns what trade.pickSpent was (to put it back)
function FM.SpendShare(pick, moved)
    local trade = FM.trade
    local before = trade.pickSpent
    if type(pick) ~= "table" or not (pick.frozen or pick.boughtAt) then return before end
    local list = {}
    for i, p in ipairs(type(before) == "table" and before or EMPTY) do list[i] = p end
    list[#list + 1] = FM.SpentPick(pick, moved)
    trade.pickSpent = list
    return before
end

-- What trade.pickSpent has of a pick (FM.SpendShare): the fields of its share, with the units counted until now
function FM.SpentPick(pick, moved)
    local spent = { spent = true }
    for _, field in ipairs({ "key", "kind", "frozen", "frozenAt", "frozenNo", "boughtAt", "boughtIn", "boughtOut", "frozenBought", "planAt", "purchases", "buys",
        "goalBase", "goalStart", "goalFrom", "amount", "listUnits", "held", "doneAt" }) do
        spent[field] = FM.FrozenCopy(pick[field])
    end
    -- it takes nothing any more (FM.KeepShares counted until now)
    spent.doneAt = spent.doneAt or FM.Now()
    if type(spent.boughtIn) == "table" then spent.boughtIn.done = true end
    for key, n in pairs(moved or EMPTY) do
        local spans = type(spent.boughtIn) == "table" and spent.boughtIn or EMPTY
        for _, had in ipairs({ spent.frozenBought or EMPTY, spans[#spans] and spans[#spans].n or EMPTY }) do
            if had[key] then had[key] = math_max(0, had[key] - n) end
        end
    end
    return spent
end

-- The AH purchases of an item shared over the picks of a plan with a frozen pick in it (FRV-404; BoughtFor), or with
-- picks of different plan times (one you unfroze in a plan held: review round 1 of PR 164, it and the newer picks
-- counted the same purchases): a frozen pick keeps what its plan had given it when you froze it (frozenBought, of the
-- purchases from its plan to the freeze) and takes the purchases since then first (you committed to it), the one frozen
-- first before the others; then the other picks, the plan's before those out of scope, the crafts before a flip you
-- unfroze, the oldest plan time first and within one in the plan's order, each from the purchases since its own
-- plan, the oldest first, up to what it buys (at one plan time and without a frozen pick that is BoughtFor's
-- sharing). A frozen pick of a plan being made counts as its copy in the plan shown (the same item, frozen); one
-- frozen before 1.111.1 has no frozenBought and takes the purchases since its plan first. A frozen AH flip takes its
-- share in the same order (FRV-626: a flip you acted on and a craft of the same item counted the same purchases);
-- one frozen before 1.167 has no goalBase and stays out of it (FM.FrozenFlipBought). total: the purchases since
-- planAt; upTo: a plan made again as of its moment (P.asOf) counts only the purchases before it; flight: units just
-- bought that the purchase log does not have yet (FRV-608, BoughtFor), the newest purchase. frozenBought is as of
-- the freeze, or as of boughtAt (since 1.167: when the picks that share last changed, FM.KeepShares, FRV-626;
-- boughtIn: in which times they were bought, FM.ShareNow). One you unfroze in a plan held keeps those three: what
-- was bought for it, and no unit of a pick that left before. A key of FM.VendorKey shares what a vendor sold you of the
-- item the same way (FRV-634); a vendor flip of the item has its part in that (FM.VendorFlipBought)
function FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, flight)
    local Since = FM.BoughtSince
    if not Since then return total end
    local item = FM.VendorItem(key)
    picks = FM.SharingPicks(picks)
    -- a moment: its second, and as a fraction how many units of the item were logged in that second before it
    -- (FM.ShareSkip)
    local function Moment(t, skip)
        return t + (type(skip) == "table" and math_min(65535, tonumber(skip[key]) or 0) or 0) / 65536
    end
    local function At(p)
        local t = tonumber(p.boughtAt) or p.frozenAt
        local skip = type(p.boughtIn) == "table" and p.boughtIn.skip
        return type(skip) == "table" and skip.at == t and Moment(t, skip.n) or t
    end
    local order, times, seen = {}, {}, {}
    local function Time(t)
        if type(t) == "number" and not seen[t] then
            seen[t] = true
            times[#times + 1] = t
        end
    end
    -- the end of what a pick takes: the second it was completed or left the plan shown (FRV-626); completed when its count
    -- was fixed, it takes nothing more
    local function End(p)
        if type(p.doneAt) ~= "number" then return nil end
        return type(p.boughtIn) == "table" and p.boughtIn.done and At(p) or p.doneAt + 1
    end
    for i, p in ipairs(picks) do
        if type(p) == "table" then
            Time(End(p))
            for _, s in ipairs(type(p.boughtIn) == "table" and p.boughtIn or EMPTY) do
                Time(s.at)
                Time(Moment(s.to, s.skip))
            end
        end
        if type(p) == "table" and type(p.planAt) == "number" and type(p.purchases) == "table" then
            order[#order + 1] = { p = p, i = i, planAt = p.planAt, buys = p.purchases }
            Time(p.planAt)
            Time(At(p))
        elseif item and type(p) == "table" and p.kind == "vendor" and p.key == item
            and (p.frozen or p.boughtAt or not p.extra or p == pick) then
            -- a purchase accepts it, so the plan's own has them before its crafts do. One whose share was never
            -- counted with the others (frozen before 1.171) counts from its plan, wherever its boughtAt is
            local from = tonumber(p.goalFrom) or tonumber(p.frozenAt) or tonumber(p.boughtAt)
            if from then
                order[#order + 1] = { p = p, i = i, planAt = from, buys = { { key = item, vendor = FM.SharedBuys(p)[1].ah } }, vendor = true,
                    old = not (p.boughtAt and type(p.frozenBought) == "table" and p.frozenBought[key]) }
                Time(from)
                Time(At(p))
            end
        elseif type(p) == "table" and p.kind == "flip" and type(p.buys) == "table"
            and (p.boughtAt or p.frozen and p.goalBase and type(p.frozenAt) == "number") then
            local from = math_min(tonumber(p.goalStart) or At(p), tonumber(p.frozenAt) or At(p))
            order[#order + 1] = { p = p, i = i, planAt = from, buys = p.buys, flip = true }
            Time(from)
            Time(At(p))
        elseif type(p) == "table" and p.kind == "flip" and type(p.buys) == "table" and type(p.buysAt) == "number"
            and not (p.frozen or p.extra) and pick.extra then
            -- the plan's own flip goes before a pick out of scope (its own count is FM.FlipBoughtFor)
            order[#order + 1] = { p = p, i = i, planAt = p.buysAt, buys = p.buys, flip = true, off = p.buysOff or 0 }
            Time(p.buysAt)
        end
    end
    Time(planAt)
    Time(upTo)
    table_sort(times)
    table_sort(order, function(a, b)
        local fa, fb = a.p.frozen and true or false, b.p.frozen and true or false
        if fa ~= fb then return fa end
        if fa then
            -- (frozenNo tells those of one second apart; one frozen before 1.167 has none and is older)
            local ta, tb = tonumber(a.p.frozenNo) or 0, tonumber(b.p.frozenNo) or 0
            if ta == tb then ta, tb = tonumber(a.p.frozenAt) or 0, tonumber(b.p.frozenAt) or 0 end
            if ta ~= tb then return ta < tb end
        end
        -- the plan's picks before those out of scope (as in FM.FlipBoughtFor)
        local xa, xb = a.p.extra and true or false, b.p.extra and true or false
        if xa ~= xb then return xb end
        if a.vendor ~= b.vendor then return a.vendor == true end
        if a.flip ~= b.flip then return b.flip == true end
        if a.planAt ~= b.planAt then return a.planAt < b.planAt end
        return a.i < b.i
    end)
    -- the purchases from a time on, and between one time and the next (one on its way is bought now: none of a hidden
    -- pick's time, which starts later)
    local soon = FM.Now() + 1
    local function From(t)
        local second = math_floor(t)
        return math_max(0, (Since(key, second) or 0) - (t - second) * 65536) + (t <= soon and flight or 0)
    end
    local bucket = {}
    for j, t in ipairs(times) do
        local after = times[j + 1]
        bucket[j] = math_max(0, From(t) - (after and From(after) or 0))
    end
    -- up to n of the purchases from `from` on (before `till`), the oldest first
    local function Take(n, from, till)
        local got = 0
        for j, t in ipairs(times) do
            if got >= n then break end
            if t >= from and (not till or t < till) then
                local take = math_min(n - got, bucket[j])
                bucket[j] = bucket[j] - take
                got = got + take
            end
        end
        return got
    end
    -- what each pick buys of the item (parts), and the units a frozen one had when its count was fixed (base), each a claim
    -- on the purchases of the time it got them in
    local parts, claims = {}, {}
    local function Claim(part, n, from, till)
        if n > 0 then claims[#claims + 1] = { part = part, n = n, from = from, till = till } end
    end
    for _, o in ipairs(order) do
        local p = o.p
        for _, e in ipairs(o.buys) do
            local units = FM.PurchaseUnits(e, key, item)
            if units > 0 or o.flip and e.key == key or o.vendor then
                local part = { p = p, ah = units + (o.off or 0), planAt = o.planAt, later = 0 }
                local saved = type(p.frozenBought) == "table" and (tonumber(p.frozenBought[key]) or 0) or nil
                if o.old then
                    saved = nil
                elseif o.flip and not o.off then
                    -- (as it was counted then: the buyouts of an item sold per auction are in no log)
                    part.base = math_max(0, saved or 0)
                elseif saved and (p.boughtAt or p.frozen and type(p.frozenAt) == "number") then
                    part.base = math_min(part.ah, math_max(0, math_floor(saved)))
                end
                if part.base then
                    local spans, rest = type(p.boughtIn) == "table" and p.boughtIn or EMPTY, part.base
                    for s = #spans, 1, -1 do
                        local span = spans[s]
                        local n = math_min(rest, tonumber(type(span.n) == "table" and span.n[key]) or 0)
                        Claim(part, n, math_max(span.at, o.planAt), Moment(span.to, span.skip))
                        rest = rest - n
                    end
                    Claim(part, rest, o.planAt, spans[1] and spans[1].at or At(p))
                end
                parts[#parts + 1] = part
            end
        end
    end
    -- those units are given already, so they go first: each purchase to the claim on it that ends first, else a pick with a
    -- long time took the units of one with a short time and its own were left over for the next pick
    for j, t in ipairs(times) do
        while bucket[j] > 0 do
            local first
            for _, c in ipairs(claims) do
                if c.n > 0 and t >= c.from and t < c.till and (not first or c.till < first.till) then first = c end
            end
            if not first then break end
            local take = math_min(first.n, bucket[j])
            first.n, bucket[j] = first.n - take, bucket[j] - take
            if upTo and t >= upTo then first.part.later = first.part.later + take end
        end
        if upTo and t >= upTo then bucket[j] = 0 end -- (as of upTo: not bought yet)
    end
    for _, part in ipairs(parts) do
        local p = part.p
        local got
        if part.base then
            -- its auctions bought out since upTo, in no log (FM.PickBought)
            for _, e in ipairs(upTo and type(p.boughtOut) == "table" and p.boughtOut or EMPTY) do
                if e.key == key and e.t >= upTo then part.later = math_min(part.base, part.later + e.n) end
            end
            -- what it had (as of upTo: less those of it bought later), then the purchases since (a completed pick none
            -- after it was done, FRV-626)
            got = part.base - part.later + Take(math_max(0, part.ah - part.base), At(p), End(p))
        else
            got = Take(part.ah, part.planAt)
        end
        if p == pick or (pick.frozen and p.frozen and p.key == pick.key and not p.spent and not pick.spent) then return got end
    end
    if pick.none then return Take(math_huge, planAt) end -- (FM.BoughtForNone)
    return total
end

-- What was bought of an item since a time, at the AH or from a vendor, that none of these picks has a share in: more than they
-- buy (FRV-1085)
function FM.BoughtForNone(key, since, picks)
    local n = 0
    for _, k in ipairs(FM.BoughtSince and { key, FM.VendorKey(key) } or EMPTY) do
        local flight = FM.InFlightOf and FM.InFlightOf(k) or 0
        if flight + (FM.BoughtSince(k, since) or 0) > 0 then
            n = n + FM.FrozenBoughtFor({ none = true }, k, since, 0, picks, nil, flight)
        end
    end
    return n
end

-- What a pick takes from its plan (pick.took). One judged out of scope took nothing from it, so it has none: then what it
-- counts with (FRV-888), as Commit would have noted it: your units its materials use, what it buys at the AH, your units of
-- its own item it lists and the tools it buys. Else, frozen or accepted there, its units went to the other picks too
function FM.TookOf(p)
    if type(p.took) == "table" then return p.took end
    local mats = type(p.mats) == "table" and p.mats or EMPTY
    local took = { used = {}, stock = {}, made = {}, invest = tonumber(p.invest) or 0, deposit = tonumber(p.deposit) or 0,
        held = not (PP.P and PP.P.noStock) and math_max(0, tonumber(p.held) or 0) or 0,
        tools = (tonumber(p.toolCost) or 0) > 0 and FM.PickBrings(p, p.tools) or nil }
    for key, m in pairs(mats) do
        local n = type(m) == "table" and (tonumber(m.stock) or 0) + (tonumber(m.mail) or 0) + (tonumber(m.chars) or 0) or 0
        if n > 0 then took.stock[key] = n end
    end
    for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
        local m = type(mats[b.key]) == "table" and mats[b.key] or EMPTY
        took.used[b.key] = math_max(0, (tonumber(b.ah) or 0) - (tonumber(m.short) or 0))
    end
    return took
end

-- A frozen pick in a plan being made (FM.ComputePicks): a copy of the one you froze (the saved one stays as it is) with
-- its place (frozenPos), what it takes (FM.TookOf), the row of its item in this pass for the market numbers its tooltip shares
-- with the row's tab and a flip's newest search (FM.FlipLiveState: gone or confirmed; its buy stays as frozen, a Dip's wait is counted again
-- on it, FM.FlipRecount). candidates: the pass's
function FM.FrozenPassPick(e, candidates)
    local p = FM.FrozenCopy(e.pick)
    if type(p) ~= "table" or p.key ~= e.key then return nil end
    p.frozen, p.frozenPos, p.took = true, e.pos, FM.TookOf(p)
    p.rank, p.extra, p.gone, p.liveState, p.hiddenNow, p.row, p.frozenShort = nil, nil, nil, nil, nil, nil, nil
    p.more, p.noFlip, p.waits, p.limit = nil, nil, nil, nil -- (judged again on the plan shown, FM.FlipsJudged; FM.CampFix; FM.CutSoon)
    p.done = FM.PickDone(p) or nil -- completed (FRV-626): it takes nothing of the plan
    for _, c in ipairs(candidates or EMPTY) do
        if c.row and c.row.key == p.key and (not p.row or c.kind == p.from) then p.row = c.row end
    end
    if p.kind == "flip" then
        local ok, state, live, have, need = pcall(FM.FlipLiveState, p)
        if ok and state then
            p.liveState = state
            p.gone = state == "gone" and live.t or nil
            for i, line in ipairs(type(p.reasons) == "table" and p.reasons or EMPTY) do
                if type(line) == "table" and line.live then p.reasons[i] = LiveNote(p, state, live, have, need) end
            end
            if state == "confirmed" then FM.FlipRecount(p, live, have, need) end
        end
    end
    return p
end

-- What the frozen picks of a plan being made still buy, hold back and need (list: all of them, FM.ComputePicks's). What
-- was bought for each since its plan: the purchases shared among them alone (they take them before the plan's other
-- picks, FM.FrozenBoughtFor), a flip's since the scan it came from (FM.PickBuysLeft); only those before the plan's moment
-- (P.asOf of one made again after an edit, else its pass's start, FRV-608: its read of your units is as of then, OwnedOf,
-- what came after is progress). A craft's
-- crafts since its plan used its materials, as the craft log says (trade/PickLinks.lua, FRV-737; of another character's
-- pick by the share of its crafts made): it buys and holds back only what this plan's crafts left to make still need, the
-- units it crafted for itself too (review round 1 of PR 164: its units used up by its crafts were held back
-- from the other picks, which bought them again). frozenLeft = per AH purchase { key, ah = units still to buy, now = the
-- same as of now (its red note), top, keep = your units it holds back }, frozenKeep = your units it holds back of
-- materials it buys none of at the AH and of its station's (FRV-1064), frozenNeed = its Invest less the purchases it needs no more (bought for it, or
-- for crafts made) at their prices, its crafting station too (FRV-740), those at a vendor too (FRV-634: what a vendor sold you for it is bought and held back),
-- frozenSpent = { [item] = units of its AH purchases not bought for it that its crafts need no more } (FRV-722: they used
-- what your other picks made, trade/PickLinks.lua; those another pick needs it buys again, their gold with the links too,
-- FRV-958). Units of its own that are not there any more it holds back none of: it
-- buys them again (FRV-739: in ah and now, their gold is counted with the links, FM.SettleLinks)
function FM.FrozenNeeds(list)
    local asOf = PP.P and PP.P.asOf or nil
    local boughtTo = PP.P and (PP.P.asOf or PP.P.now) or nil
    FM.LinksStale()
    local links = list[1] and FM.PickLinks(list, PP.P and PP.P.noStock, PP.P and PP.P.ownStock ~= true)
    for _, p in ipairs(list) do
        -- the share of this plan's crafts still to make (1: none made, or no craft): a carried or set craft counts its
        -- target and progress from its first plan, but its purchases and your units cover only what this plan makes
        -- (made, after the base crafts done before it; review round 2 of PR 164)
        local share = 1
        local crafted = FM.PickProgress(p)
        local made = tonumber(p.made) or 0
        if crafted and made > 0 then
            if asOf and FM.CraftedSince then crafted = crafted - FM.CraftedSince(p.key, math_max(p.since, asOf), p.sure, true, FM.PickMaker(p)) end
            share = math_max(0, math_min(1, 1 - (crafted - math_max(0, tonumber(p.base) or 0)) / made))
        end
        local took = type(p.took) == "table" and p.took or EMPTY
        local stock = type(took.stock) == "table" and took.stock or EMPTY
        -- of an item: the units its crafts left to make need of all they take (buys: those its plan buys), those of them it
        -- still crafts itself, the units its crafts so far took that were not its own, and its own: those of yours its plan
        -- set aside and those it crafted of it for itself
        local function Uses(key, buys)
            local own, all, used, mine, others
            if made > 0 and links.Uses then own, all, used, mine, others = links.Uses(p, key, boughtTo) end
            if own then
                local m = type(p.mats) == "table" and type(p.mats[key]) == "table" and p.mats[key] or EMPTY
                return math_max(0, all - used), math_max(0, math_floor(tonumber(m.craft) or 0) - mine), others, own + mine
            end
            own = math_max(0, math_floor(tonumber(stock[key]) or 0))
            return math_ceil(share * (own + buys) - 0.001), 0, 0, own
        end
        -- (of these the units that are not there any more; as of an earlier moment nobody knows)
        local function Gone(key)
            local m = not asOf and links.missing[p] and links.missing[p][key]
            return m and m.gone or 0
        end
        -- The units of an item it holds back: of its own (own: with those bought for it) what its crafts left need (still) and
        -- its plan neither buys nor crafts yet (coming). For each unit its crafts took that was not its own (others) one of its
        -- own is left over, and what is gone is off those too (FRV-1017: off the rest, the plan's own picks used units that
        -- its crafts need)
        local function Held(key, still, coming, others, own)
            return math_max(0, math_min(own, still, still - coming + others) - Gone(key))
        end
        -- the crafting it still needs at a camp station (FRV-1004); a material: what it still crafts of it for itself. Marks
        -- the stations it needs no more, whose price is off its need below
        p.campSecs = FM.CampLeft(p, share, function(key, planned)
            local own, craft
            if made > 0 and links.Uses then own = links.Uses(p, key, boughtTo) end
            if own then _, craft = Uses(key, 0) end
            return craft or share * planned
        end, true)
        -- (its station: bought, there, or needed no more, FRV-740, FRV-1003)
        local need = (tonumber(p.invest) or 0) - FM.StationsPaid(p, boughtTo)
        local left, seen, keep, spent = {}, {}, {}, {}
        -- what it buys of each item at a vendor, and what of it is bought
        local sold = {}
        for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
            if (e.vendor or 0) > 0 then
                local key, bought = FM.VendorKey(e.key), 0
                if type(p.planAt) == "number" and FM.BoughtSince then
                    bought = FM.FrozenBoughtFor(p, key, p.planAt, FM.BoughtSince(key, p.planAt) or 0, list, boughtTo)
                end
                sold[e.key] = { n = e.vendor, bought = math_max(0, math_min(e.vendor, bought)) }
            end
        end
        -- of still units its crafts left need, those it still buys at the vendor: their gold is off the rest's. Returns what
        -- its plan still buys there and what it bought there
        local function AtVendor(key, still)
            local v = sold[key]
            if not v then return 0, 0 end
            local n = math_max(0, math_min(v.n - v.bought, still))
            local unit = FM.VendorUnit and FM.VendorUnit(key, false) or 0
            need = need - (v.n - n) * unit
            return v.n - v.bought, v.bought
        end
        for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
            local function Bought(upTo)
                if type(p.planAt) == "number" and FM.BoughtSince then
                    return FM.FrozenBoughtFor(p, b.key, p.planAt, FM.BoughtSince(b.key, p.planAt) or 0, list, upTo)
                elseif p.kind == "flip" then
                    return FM.FrozenFlipBought(p, b.key, upTo, list)
                end
                return 0
            end
            local planned = math_max(0, math_floor(tonumber(b.ah) or 0))
            local bought = math_max(0, math_min(planned, Bought(boughtTo)))
            local boughtNow = boughtTo and math_max(0, math_min(planned, Bought(nil))) or bought
            local still, craft, others, own = Uses(b.key, planned + (sold[b.key] and sold[b.key].n or 0))
            local ah = math_min(planned - bought, still)
            need = need - (planned - ah) * (tonumber(b.top) or 0)
            spent[b.key] = math_max(0, planned - boughtNow - still)
            local vendor, fromVendor = AtVendor(b.key, still - ah)
            left[#left + 1] = { key = b.key, ah = ah, now = math_min(planned - boughtNow, still), top = b.top,
                keep = Held(b.key, still, planned - bought + vendor + craft, others, own + bought + fromVendor) }
            seen[b.key] = left[#left]
        end
        for k, v in pairs(sold) do
            if not seen[k] then
                local still, craft, others, own = Uses(k, v.n)
                local vendor, fromVendor = AtVendor(k, still)
                keep[k] = Held(k, still, vendor + craft, others, own + fromVendor)
                seen[k] = true
            end
        end
        local function Keep(k)
            if type(k) ~= "string" or seen[k] then return end
            seen[k] = true
            local still, craft, others, own = Uses(k, 0)
            keep[k] = Held(k, still, craft, others, own)
        end
        for k in pairs(stock) do Keep(k) end
        for k, m in pairs(type(p.mats) == "table" and p.mats or EMPTY) do -- what it crafts of one for itself (FRV-737)
            if type(m) == "table" and (tonumber(m.craft) or 0) > 0 then Keep(k) end
        end
        -- what is there of the materials of the station it crafts (FRV-1064): paid as FM.StationsPaid has it, so no other pick's
        for _, s in ipairs(type(p.stations) == "table" and p.stations or EMPTY) do
            for _, m in ipairs(FM.StationMats(p, s, false, boughtTo) or EMPTY) do
                if m.have > 0 then keep[m.key] = (keep[m.key] or 0) + m.have end
            end
        end
        -- the units it buys again at the AH
        for _, e in ipairs(not asOf and not p.done and FM.PickLost(p, links) or EMPTY) do
            if not e.vendor then
                local b = type(seen[e.key]) == "table" and seen[e.key]
                if not b then
                    b = { key = e.key, ah = 0, now = 0, top = e.top, keep = 0 }
                    left[#left + 1] = b
                end
                b.ah, b.now = b.ah + e.n, b.now + e.n
            end
        end
        p.frozenLeft, p.frozenKeep, p.frozenNeed = left, keep, math_max(0, math_floor(need + 0.5))
        p.frozenSpent = spent
    end
end

-- The stations a pick gets that is in the pass already (FRV-407, FRV-740): the picks after it that need one ride on it.
-- None it used up (FM.PickBrings left it out of P.toolsBought)
function FM.StationFrom(p)
    for _, list in ipairs({ p.toolsToBuy or EMPTY, p.stationsMade or EMPTY }) do
        for _, name in ipairs(list) do
            if PP.P.toolsBought[name] then PP.P.stationBuyer[name] = PP.P.stationBuyer[name] or p.key end
        end
    end
end

-- A pick of the plan shown that stays as it is takes what it was planned with from the pass, at its place (rank), without
-- a station it used up since. take: what of it is other than its plan's (used, stock, made, held; FM.ApplyShown)
function FM.KeepTaken(p, rank, take)
    if type(p.took) == "table" then
        take = take or {}
        take.tools = FM.PickBrings(p, p.took.tools)
        Apply(setmetatable(take, { __index = p.took }), p.key, rank, p.char)
    end
    FM.StationFrom(p)
    FM.CampAdd(FM.CampShown(p))
end

-- The units of an item listed at or under a price (nil: at any) that the picks so far leave; for a frozen flip (p) of the item
-- those of the newest AH search since the snapshot, which its number can come from (FRV-1124)
function FM.FrozenListed(key, top, p)
    local listed, ladder = 0, Ladder(key)
    if p and p.kind == "flip" and p.key == key then ladder = FM.FlipLadder(key, PP.P.view.t, ladder) end
    for _, level in ipairs(ladder) do
        if top and level[1] > top then break end
        listed = listed + level[2]
    end
    return math_max(0, listed - (PP.P.used[key] or 0))
end

-- The units of a ladder at or under a price (nil: at any)
local function UnitsTo(ladder, top)
    local n = 0
    for _, level in ipairs(type(ladder) == "table" and ladder or EMPTY) do
        if top and level[1] > top then break end
        n = n + level[2]
    end
    return n
end

-- The units you took off an item's listings since a time: your purchases, for whichever pick, one that waits for the server's
-- answer too. search: the AH search of that time (an entry of FM.live), which knows a purchase of its own second when it went
-- out after it
local function TakenSince(key, at, search)
    if search and search.sent and FM.ListingsOld and not FM.ListingsOld(key, nil, search) then at = at + 1 end
    return (FM.BoughtSince and FM.BoughtSince(key, at) or 0) + (FM.ItemBoughtSince and FM.ItemBoughtSince(key, at) or 0)
        + (FM.SnipeInFlight and FM.SnipeInFlight(key) or 0) + (FM.SnipedVendorSince and FM.SnipedVendorSince(key, at) or 0)
end

FM.TakenSince = TakenSince -- (for trade/PickCut.lua)

-- What the AH lists now for an entry of a pick's frozenShort (FRV-1210): by the newest AH search of the item since the plan's
-- snapshot, else by the snapshot, less what you bought since. The first part of a longer answer tells all only under its
-- dearest price; above that it lists at least so many. An entry without a time (t): its number as it is
local function ShortListed(s)
    local listed = tonumber(s.listed) or 0
    if not s.t then return listed end
    local live, part = FM.FlipLive(s.key, s.t), FM.FlipPartial(s.key, s.t)
    if live then
        listed = UnitsTo(live.ladder, s.top) - TakenSince(s.key, live.t, live)
    else
        listed = listed - TakenSince(s.key, s.t)
    end
    if part then
        local n = UnitsTo(part.ladder, s.top) - TakenSince(s.key, part.t, part)
        listed = s.top and s.top < part.upTo and n or math_max(listed, n)
    end
    return math_max(0, listed)
end

-- What a frozen pick can no longer buy now (FRV-1210): { { key, left = the units it still buys, the number Buying shows
-- (FM.PickBuysOf), listed = those the AH has for it (ShortListed, less what the frozen picks before it still buy), top }, ... }
-- of the purchases its last plan found short (pick.frozenShort); nil when the AH has the rest, or nothing is left to buy
function FM.FrozenShortNow(pick)
    local short = type(pick) == "table" and pick.liveState ~= "confirmed" and pick.frozenShort
    if type(short) ~= "table" then return nil end
    local list = {}
    for _, s in ipairs(short) do
        local left = FM.PickBuysOf(pick, s.key)
        if left > 0 then
            local others = 0
            for _, p in ipairs((s.others or 0) > 0 and FM.trade and FM.trade.picks or EMPTY) do
                if p.key == pick.key then break end
                if p.frozen and not p.extra and not p.hiddenNow then others = others + FM.PickBuysOf(p, s.key) end
            end
            local listed = math_max(0, ShortListed(s) - math_min(others, s.others or 0))
            if left > listed then list[#list + 1] = { key = s.key, left = left, listed = listed, top = s.top } end
        end
    end
    return list[1] and list or nil
end

-- A frozen pick takes what it still needs from the pass first (FM.ComputePicks, before the plan's own picks): its gold
-- (frozenNeed) and its listing's deposit, the AH units it still buys (the plan's other picks buy from the listings
-- after them; none dearer than its "up to" price, which it never buys: these are the others', FRV-1030), your units its
-- crafts left to make use and those bought for it (they wait in your bags or mail for it) as far as you hold them
-- (FM.FrozenNeeds), the units of its item it lists and the tools it buys. frozenShort: its AH purchases with fewer units
-- listed at its "up to" price than it still buys, { key, left, listed = the snapshot's units at that price, t = its time, others =
-- those of them the frozen picks before it take (nil: none), top }; what is short now: FM.FrozenShortNow. Returns the entries of P.taken it added (their
-- rank is set to its place when it takes it).
-- P.frozenTook[its item] = { used, stock = the listings and units of yours it takes, wants = its AH purchases, { key, n, top }
-- each }: FM.ReserveLinks puts them right with the links, and the plan keeps them for an amount edited later.
-- An edit (FM.ApplyShown): was = such an entry of its plan, taken as it is; stock: only the units of yours it takes instead
function FM.FrozenTake(p, was, stock)
    local took = type(p.took) == "table" and p.took or EMPTY
    local apply = { used = {}, stock = {}, made = {}, invest = p.frozenNeed or 0, deposit = math_max(0, tonumber(p.deposit) or 0),
        held = math_max(0, math_floor(tonumber(took.held) or 0)),
        tools = FM.PickBrings(p, took.tools) } -- (a station it used up serves no other pick, FRV-740)
    local short
    local wants = {}
    for _, b in ipairs(not was and p.frozenLeft or EMPTY) do
        local left = math_max(0, math_floor(tonumber(b.ah) or 0))
        local now = math_max(0, math_floor(tonumber(b.now) or left))
        if (b.keep or 0) > 0 then apply.stock[b.key] = (apply.stock[b.key] or 0) + b.keep end
        local listed = FM.FrozenListed(b.key, b.top, p) -- after what the frozen picks before it buy
        local others = PP.P.used[b.key] or 0
        local s = { key = b.key, left = now, listed = UnitsTo(Ladder(b.key), b.top), t = PP.P.view.t, others = others > 0 and others or nil, top = b.top }
        if ShortListed(s) - others < now then
            short = short or {}
            short[#short + 1] = s
        end
        local had = apply.used[b.key] or 0
        apply.used[b.key] = had + math_min(left, math_max(0, listed - had))
        wants[#wants + 1] = { key = b.key, n = left, top = b.top }
    end
    for k, n in pairs(not was and p.frozenKeep or EMPTY) do apply.stock[k] = (apply.stock[k] or 0) + n end
    for k, n in pairs(was and was.used or EMPTY) do apply.used[k] = n end
    if was or stock then apply.stock = FM.FrozenCopy(stock or was.stock) or {} end
    FM.PicksHolder(p.char)
    for k, n in pairs(apply.stock) do
        local sk = FM.PicksStockKey(k)
        apply.stock[k] = math_max(0, math_min(math_floor(n), PP.P.stockLeft[sk] or StockOf(k)))
    end
    p.frozenShort, p.frozenLeft, p.frozenKeep = short, nil, nil
    PP.P.frozenTook = PP.P.frozenTook or {}
    PP.P.frozenTook[p.key] = { used = apply.used, stock = apply.stock, wants = wants }
    local before = {}
    for k, list in pairs(PP.P.taken) do before[k] = #list end
    Apply(apply, p.key, p.frozenPos or 1, p.char)
    FM.StationFrom(p)
    FM.CampAdd(p.campSecs)
    local entries = {}
    for k, list in pairs(PP.P.taken) do
        for j = (before[k] or 0) + 1, #list do entries[#entries + 1] = list[j] end
    end
    return entries
end

---------------------------------------------------------------- linked picks in the plan being made (FRV-722)

-- The gold the links between the picks so far save (trade/PickLinks.lua: a unit one of them makes is not bought by the
-- other), given back to the plan for its next picks. list: the picks that have taken what they need, completed ones too.
-- Each pick is still judged as if it bought all its materials and listed all it makes, so the order of the picks and what
-- each may invest stay as they were. Returns the links
function FM.SettleLinks(list)
    local links = FM.PickLinks(list, PP.P.noStock, PP.P.ownStock ~= true)
    local gold, deposits = FM.LinkSaved(links, list)
    local was = PP.P.linkSaved or { 0, 0 }
    PP.P.budgetLeft = PP.P.budgetLeft + gold - was[1]
    PP.P.goldLeft = PP.P.goldLeft + gold - was[1] + deposits - was[2]
    PP.P.linkSaved = { gold, deposits }
    return links
end

-- What the links change of what the frozen picks of a new plan took (list: all of them, after FM.FrozenTake):
--   * your units they take from a completed pick, from what a frozen one crafted since or from what was bought for one beyond
--     its need (FRV-1017) are theirs before the plan's own picks see your stock. What they take joins their entries of P.taken
--   * the listings their crafts make them buy again are theirs too (FRV-958; their gold: FM.SettleLinks), those of units given
--     to them are the others' (FRV-1017: these were priced at the listings after them), one after the other as they stand
-- P.frozenTook then has what each of them took: an amount edited later takes exactly that (FM.ApplyShown, FRV-1033)
function FM.ReserveLinks(links, list)
    for _, p in ipairs(list) do
        local took = PP.P.frozenTook[p.key]
        for key, n in pairs(took.used) do PP.P.used[key] = PP.P.used[key] - n end
        took.used = {}
    end
    for _, p in ipairs(list) do
        local took = PP.P.frozenTook[p.key]
        for _, b in ipairs(took.wants) do
            local n = math_min(math_max(0, b.n + FM.BuysAgain(p, b.key, links)), FM.FrozenListed(b.key, b.top, p))
            took.used[b.key] = (took.used[b.key] or 0) + n
            PP.P.used[b.key] = (PP.P.used[b.key] or 0) + n
        end
    end
    for _, l in ipairs(links.list) do
        if l.to.frozen and not l.stock and l.free > 0 and PP.P.frozenTook[l.to.key] then
            FM.PicksHolder(l.to.char)
            local sk = FM.PicksStockKey(l.key)
            local n = math_min(l.free, PP.P.stockLeft[sk] or StockOf(l.key))
            if n > 0 then
                local stock, before = PP.P.frozenTook[l.to.key].stock, #(PP.P.taken[sk] or EMPTY)
                stock[l.key] = (stock[l.key] or 0) + n
                Apply({ used = {}, stock = { [l.key] = n }, made = {}, invest = 0, deposit = 0, held = 0 }, l.to.key,
                    l.to.frozenPos or 1, l.to.char)
                l.to.frozenTaken = l.to.frozenTaken or {}
                for i = before + 1, #(PP.P.taken[sk] or EMPTY) do table.insert(l.to.frozenTaken, PP.P.taken[sk][i]) end
            end
        end
    end
end
