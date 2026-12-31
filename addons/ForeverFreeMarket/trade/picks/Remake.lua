local _, FM = ...

-- One pick of the plan shown made again alone (FM.RemakePick), put in its place (FM.PlaceFrozen) or previewed, what is
-- still to buy of a pick (FM.PickBuysLeft), and the sizes of the vendor flips
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local table_sort = table.sort

local AH_CUT, CIRC_PCT, FIRST_PCT, SNAPSHOT_LAG = PP.AH_CUT, PP.CIRC_PCT, PP.FIRST_PCT, PP.SNAPSHOT_LAG
local FEED_LAG, VENDOR_LISTED_SHARE, EMPTY, DayOf = PP.FEED_LAG, PP.VENDOR_LISTED_SHARE, PP.EMPTY, PP.DayOf
local GREY = PP.GREY
local DepositShares, Room, Deposit8, Demand, Batch = PP.DepositShares, PP.Room, PP.Deposit8, PP.Demand, PP.Batch
local BatchShort, BuyersPerDay, StockOf = PP.BatchShort, PP.BuyersPerDay, PP.StockOf
local BoughtSince = PP.BoughtSince
local Candidates, ShareRefused, Evaluate = PP.Candidates, PP.ShareRefused, PP.Evaluate
local Rate, LogPlan, Apply, Commit, Finish = PP.Rate, PP.LogPlan, PP.Apply, PP.Commit, PP.Finish
local BoughtFor, SetCandidate, ShowSet = PP.BoughtFor, PP.SetCandidate, PP.ShowSet
local StartPass = PP.StartPass

-- The listings a pick is judged on again (view.left, trade/PickCut.lua's: by item, what the other picks leave of those there now):
-- what these buy is off them already, the pass takes nothing more
local function LeftOnly()
    for key in pairs(PP.P.view.left or EMPTY) do PP.P.used[key] = nil end
end

-- What was bought and crafted for a pick of the plan's own since it was planned is yours by now, but its own, like the units it
-- was planned with (FM.KeepTaken): a pick made again as of now takes none of it (FRV-1211)
local function KeepBought(p)
    FM.PicksHolder(p.char)
    for key, n in pairs(FM.PickGotSince and FM.PickGotSince(p) or EMPTY) do
        local sk = FM.PicksStockKey(key)
        PP.P.stockLeft[sk] = math_max(0, (PP.P.stockLeft[sk] or StockOf(key)) - n)
    end
end

-- What the other picks of the plan shown take of the pass that makes one pick again alone (FM.RemakePick): they stay as
-- they are, so their gold, materials, stations and recipe cooldowns are theirs. A frozen one takes what it still needs
-- (FM.FrozenNeeds), any other what it took when it was planned (pick.took). key: the pick made again; last: only the
-- picks up to this number take it (nil: all).
-- The units of yours and the listings are as of the plan's moment, whatever you bought, crafted or sold since (FRV-1033):
--   * their units, wherever they stand (FRV-1028; but after an added pick, ctx.place, which is priced as the plan's first)
--     and also once they are completed or unfrozen: of one that was frozen in the plan those it took there (P.planTook),
--     else those it was planned with; of one completed before the plan none
--   * of one with a new target since (moved: FM.PlaceFrozen) nobody knows which of the plan's units it has: FM.EditedAgain
--     leaves it its units. One that joined the plan since (out) has those it still needed then, which the plan gave others too
--   * the listings of one that was frozen in the plan come first, as there, any other's at its place
--   * the plan's own picks (not frozen since) after the one made again take theirs last, those they list too, and none that
--     this one was planned with: an added one was planned with units that those were planned with too
--   * spare units a pick crafts and uses itself are none of yours (FM.TookOwn)
function FM.ApplyShown(out, ctx, key, last)
    local frozen, own = {}, {}
    for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
        local p = not PP.P.hidden[e.key] and FM.FrozenPassPick(e, nil)
        if p and not p.done then
            frozen[#frozen + 1] = p
            own[p.key] = p
        end
    end
    FM.FrozenNeeds(frozen)
    local there, moved, edited = {}, {}, nil
    -- planned: the units of yours the pick made again was planned with; rest: the plan's own picks after it
    -- leaves: the spare units the other picks' crafts leave over ({ p, key, sk = FM.PicksStockKey, n, cap = no more of them than
    -- its units of yours, late = they are there only after the one made again }; FM.SparesLeft)
    local mine, planned, rest, leaves = PP.P.planTook and PP.P.planTook[key] or EMPTY, {}, {}, {}
    for i, p in ipairs(out.picks) do
        if p.key == key then
            edited = not p.extra and p or nil
            FM.PicksHolder(edited and edited.char)
            for k, n in pairs(not mine.moved and (mine.stock or edited and FM.TookOwn(edited)) or EMPTY) do
                planned[FM.PicksStockKey(k)] = n
            end
            if edited and not mine.moved and type(edited.took) == "table" then -- and those of its own item it lists
                local sk = FM.PicksStockKey(key)
                planned[sk] = (planned[sk] or 0) + (edited.took.held or 0)
            end
        elseif not p.extra and not p.hiddenNow then
            local f, was = own[p.key], PP.P.planTook and PP.P.planTook[p.key] or EMPTY
            if f then f.waits = p.waits end -- (it waits for its station as shown: the links give nothing it still makes, FRV-1215)
            local took = type(p.took) == "table" and p.took or EMPTY
            -- (one planned before this plan by an earlier version, without an entry: what it still needs now)
            local yours, spare = FM.TookOwn(p)
            local at = tonumber(p.planAt) or tonumber(p.goalFrom) or 0 -- (a Stock pick and a flip have no planAt)
            local stock = was.stock or at >= (PP.P.asOf or PP.P.now) and yours or nil
            local held = took.held or 0
            FM.PicksHolder(p.char)
            if not p.done then -- (a completed one's are in your bags)
                for k, n in pairs(spare) do
                    leaves[#leaves + 1] = { p = p, key = k, sk = FM.PicksStockKey(k), n = n, late = was.moved or not f and edited,
                        cap = (f or was.stock) and (yours[k] or 0) or nil }
                end
            end
            if f or was.stock then
                -- (a frozen pick takes fewer of yours for the spare units it will have: FM.FrozenNeeds, its entry too)
                for k, n in pairs(not was.stock and stock or EMPTY) do stock[k] = math_max(0, n - (spare[k] or 0)) end
                spare = EMPTY
            end
            if was.moved then
                stock = {}
                for k, n in pairs(yours) do
                    local sk = FM.PicksStockKey(k)
                    stock[k] = math_min(n, was.stock and was.stock[k] or 0)
                    moved[sk] = (moved[sk] or 0) + n - stock[k]
                end
            elseif edited and stock and not (ctx.place or was.stock or f or p.frozen or p.done) then
                -- (p.frozen: also one completed since the plan, whose crafts used its units)
                rest[#rest + 1] = { p = p, rank = i, stock = stock, held = held }
                stock, held, spare = {}, 0, EMPTY -- (what its crafts will leave over is there after this one's)
            end
            local behind = last and i > last and (ctx.place or not was.used)
            if not behind then there[#there + 1] = f or p end
            if behind and not p.done then
                if f then FM.CampAdd(f.campSecs) else FM.CampAdd(FM.CampShown(p)) end -- its time at the station too (FRV-1004)
            end
            if behind or p.done then
                -- (of a completed one its gold is spent, its station used)
                if not (ctx.place and behind or was.done) then
                    Apply({ used = not behind and not was.moved and (was.used or took.used) or EMPTY, stock = stock or EMPTY,
                        made = spare, held = held, invest = 0, deposit = 0 }, p.key, i, p.char)
                end
            elseif f then
                f.frozenPos = i
                FM.FrozenTake(f, not was.moved and was.used and was or nil, stock)
            else
                FM.KeepTaken(p, i, { used = was.used, stock = stock, made = stock and spare, held = held })
            end
            local craft = not p.done and (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and p.row and p.row.craft
            local owner = craft and FM.CooldownOwner and FM.CooldownOwner(craft)
            if owner and not PP.P.cooldownUsed[owner] then PP.P.cooldownUsed[owner] = { key = p.key, recipe = craft.recipe, set = true } end
        end
    end
    for _, r in ipairs(rest) do
        FM.PicksHolder(r.p.char)
        local function Share(k, n)
            local sk = FM.PicksStockKey(k)
            return math_min(n, math_max(0, (PP.P.stockLeft[sk] or StockOf(k)) - (planned[sk] or 0)))
        end
        local stock = {}
        for k, n in pairs(r.stock) do stock[k] = Share(k, n) end
        Apply({ used = EMPTY, stock = stock, made = EMPTY, held = Share(r.p.key, r.held), invest = 0, deposit = 0 }, r.p.key, r.rank, r.p.char)
    end
    for _, list in pairs(rest[1] and PP.P.taken or EMPTY) do -- (named in the plan's order)
        table_sort(list, function(x, y) return x.rank < y.rank end)
    end
    FM.SettleLinks(there) -- what their links save (FRV-722)
    if not ctx.place then
        PP.P.edited = { stock = planned, leaves = leaves, moved = moved, asked = {}, picks = out.picks }
    end
end

-- The spare units of an item that the crafts the other picks still make will leave (those crafted already are in your bags):
-- for the pick made again alone (leaves: P.edited), and those that are there only after it. all: nothing but what that pick
-- counts on is missing, so none of what they crafted for themselves is made again (links.remade)
function FM.SparesLeft(leaves, sk, links, all)
    local now, late = 0, 0
    for _, l in ipairs(leaves) do
        if l.sk == sk then
            local m = type(l.p.mats) == "table" and type(l.p.mats[l.key]) == "table" and l.p.mats[l.key] or EMPTY
            local made = links.Uses and select(4, links.Uses(l.p, l.key)) or 0
            if all and links.remade[l.p] then made = made + (links.remade[l.p][l.key] or 0) end
            local n = math_max(0, math_min(l.n, (tonumber(m.craft) or 0) - made))
            local use = l.late and 0 or math_min(n, l.cap or n)
            now, late = now + use, late + n - use
        end
    end
    return now, late
end

-- What was bought of an item since the plan for picks that got a new target after it: it is in the materials of their new
-- plans (FM.SetFrozenAmount, trade.pickSpent), also what these do not need, and counts as no pick's purchase any more. 0
-- while "Exclude stock for crafting" is on, or while another character's pick uses the item: whether these are for it is
-- not known
function FM.BoughtBeforeTarget(key, picks)
    if PP.P.noStock or not FM.BoughtSince then return 0 end
    local here = {}
    for _, q in ipairs(picks) do
        if (q.char or PP.P.me) == PP.P.me then
            here[q.key] = true
        elseif not q.extra and type(q.mats) == "table" and q.mats[key] then
            return 0
        end
    end
    local at, sum = PP.P.asOf or PP.P.now, 0
    for _, q in ipairs(type(FM.trade) == "table" and type(FM.trade.pickSpent) == "table" and FM.trade.pickSpent or EMPTY) do
        for _, e in ipairs(here[q.key] and type(q.purchases) == "table" and q.purchases or EMPTY) do
            for _, k in ipairs({ key, FM.VendorKey(key) }) do -- (at the AH, from a vendor)
                local units = FM.PurchaseUnits(e, k, FM.VendorItem(k))
                if units > 0 then
                    sum = sum + math_max(0, math_min(units, FM.UnitsBought(q, k, true)) - math_min(units, FM.UnitsBought(q, k, true, at)))
                end
            end
        end
    end
    return sum
end

-- The pick made again alone (FM.ApplyShown) finds the units of yours the plan left for it, of which others may be gone or
-- another pick's since. So it is made with those it was planned with, looked at beside the other picks as the table will show
-- it, and made again with what is there for it (FRV-1033, FM.EditedAgain): this notes an item it asks for, how many the plan
-- left and how many were bought since for a pick's earlier target (as the table was before the change). (Made with all of them
-- at once, a pick that lists the item would list fewer and one that is given units you crafted would get fewer, and nothing
-- would look missing.)
function FM.EditedStock(key, sk)
    local e = PP.P.edited
    if e.asked[sk] then return end
    local all = math_max(0, PP.P.stockLeft[sk] or StockOf(key))
    e.asked[sk] = { key = key, all = all, bought = FM.BoughtBeforeTarget(key, e.picks) }
    PP.P.stockLeft[sk] = e.whole and all or math_min(all, e.stock[sk] or 0)
end

-- That pick is made with all units the plan left, those it was planned with alone made none: whether these are more
function FM.EditedWhole()
    local e, more = PP.P.edited, false
    if not e or e.whole then return false end
    e.whole = true
    for sk, a in pairs(e.asked) do
        if PP.P.stockLeft[sk] < a.all then PP.P.stockLeft[sk], more = a.all, true end
    end
    return more
end

-- Whether that pick (p, just judged; list: the plan's picks with it in its place) is made again with other numbers of your
-- units (P.stockLeft): with what it counts on now and what is in your bags beyond every pick's claim (links.Free: fewer when
-- units are missing), and the spare units the others' crafts will leave (FM.SparesLeft; those that are there only after it make
-- up for missing ones alone). Never fewer than it was planned with (one of these that is gone is bought again, FM.PickLost),
-- never more than the plan left and what was bought for a pick before its new target (FM.BoughtBeforeTarget; what else reached
-- your bags waits for a new plan). While nobody knows what is there: those the plan left but for the units of the frozen picks
-- with a new target. own (FM.OwnPurchases): less those bought since that no pick buys, only where these are fewer
function FM.EditedAgain(p, list, own)
    local e, again = PP.P.edited, false
    local links = FM.PickLinks(list, PP.P.noStock, PP.P.ownStock ~= true)
    local yours, mine = FM.TookOwn(p), (p.char or PP.P.me) == PP.P.me
    for sk, a in pairs(e.asked) do
        local key, n = a.key, nil
        local has = yours[key] or 0
        -- (another character's pick has no claim on what is in your bags, nor on what you bought for it)
        local free, most = not PP.P.holder and links.Free(key, mine and has or -FM.UnitsBought(p, key)) or nil, a.all
        if free then
            for _, l in ipairs(mine and links.list or EMPTY) do -- (units of no pick the table gives it now)
                if l.to == p and not l.from and l.key == key then free = free + l.free end
            end
            if mine then most = most + a.bought end
            local now, late = FM.SparesLeft(e.leaves, sk, links, free >= 0)
            if own and free > 0 then free = math_max(0, free - FM.BoughtForNone(key, PP.P.asOf or PP.P.now, own)) end
            -- (its crafts used some it had no claim on: they were there as of the plan, and are not to buy again)
            local _, need, made, others
            if links.Uses then _, need, _, made, others = links.Uses(p, key) end
            n = (free > 0 and free or math_min(0, free + late)) + now + (others or 0)
            -- (what was crafted since covers all it lacks: nothing is left to craft, so it uses them as units of yours)
            if (made or 0) > 0 and need <= n + made then n = n + made end
        else
            n = a.all - (e.moved[sk] or 0)
        end
        -- (what an earlier change gave it beyond the plan, FM.BoughtBeforeTarget, was not planned)
        n = math_min(most, math_max(math_min(a.all, e.stock[sk] or 0), n))
        local left = PP.P.stockLeft[sk] or a.all
        -- (more a few times at most, fewer always: with more of them it buys or makes fewer, which can free units bought for it
        -- and change whose the units you crafted are)
        if own then
            if n < left then a.left, PP.P.stockLeft[sk], again = left, n, true end
        elseif n ~= left and (n < has or n > left and (a.more or 0) < 3) then
            if n > left then a.more = (a.more or 0) + 1 end
            PP.P.stockLeft[sk], again = n, true
        end
    end
    return again
end

-- What a pick (p, beside the plan's others: list) makes, crafts of its materials and what it and the others still buy
local function WorkLeft(p, list)
    local crafts, buys = {}, {}
    for key, m in pairs(p.mats or EMPTY) do crafts[key] = m.craft end
    for _, q in ipairs(list) do
        for _, e in ipairs(not q.extra and FM.PickPurchases(q) or EMPTY) do buys[e.key] = (buys[e.key] or 0) + e.ah + e.vendor end
    end
    return { made = p.made, lists = p.listUnits, crafts = crafts, buys = buys }
end

local function NoMore(now, was)
    for key, n in pairs(now) do
        if n > (was[key] or 0) then return false end
    end
    return true
end

-- With more units of yours the edited pick buys fewer, so units bought for it look free and FM.EditedAgain gives it those too:
-- its Invest leaves them out (FRV-1085). So it is made once more (Judge) without the units bought since the plan that no pick
-- buys, which it then buys at their price and has. That pick counts only when it makes as many and nothing more is to buy or
-- to craft: units nobody sells any more, that it would craft now, or that came from a vendor while it buys at the AH stay
-- units of yours. Beside(p, f): f(p, the plan's picks with p in its place). Returns the pick, p or the new one
function FM.OwnPurchases(p, Judge, Beside)
    p.took = FM.TrialTook(p) -- (not noted yet after the last round)
    local was
    local fewer = Beside(p, function(_, list)
        local buyers = {}
        for _, q in ipairs(list) do
            if not q.extra then buyers[#buyers + 1] = q end -- (one out of scope gets what those of the plan leave)
        end
        was = WorkLeft(p, list)
        return FM.EditedAgain(p, list, buyers)
    end)
    if not fewer then return p end
    local q = Judge()
    if q then
        q.took = FM.TrialTook(q)
        local now = Beside(q, WorkLeft)
        if now.made == was.made and now.lists == was.lists and NoMore(now.crafts, was.crafts) and NoMore(now.buys, was.buys) then return q end
    end
    for sk, a in pairs(PP.P.edited.asked) do
        if a.left then PP.P.stockLeft[sk] = a.left end
    end
    q = Judge()
    q.took = FM.TrialTook(q)
    return q
end

-- The plan shown keeps what its frozen picks took (out.pickFrozenTook) for the picks edited later: a pick planned again alone
-- took what its own plan says (e nil), one put in anew (FM.PlaceFrozen) is known to have moved or to be new
function FM.NoteTook(out, key, e)
    local all = {}
    for k, was in pairs(type(out.pickFrozenTook) == "table" and out.pickFrozenTook or EMPTY) do all[k] = was end
    all[key] = e
    out.pickFrozenTook = next(all) and all or nil
end

-- One pick of the plan shown made again alone, the others as they are: one out of scope (FRV-188, review round 1 of PR
-- 90) or one of the plan (FRV-646, with Auto-refresh on too since FRV-673). With your number (e, its set pick entry) or
-- by its own numbers (e nil: your number taken away), as of the plan's own moment and with its settings
-- (FM.WithPlanInputs), in its place.
--   * out of scope: judged as the plan judged it, on its own with one pick's share of the gold; a number set there takes
--     nothing and changes nothing, also when the scan or your listings moved since the plan
--   * in the plan: judged after the picks before it; for more units than it had after all the others, which keep the
--     cheap listings and the materials they were planned with. Your number may go over the budget, as in a plan. Without
--     it the pick has the gold the plan gave it (planInvest), also more than one pick's share; where the plan never had a
--     number of its own for it, one share, or all that is left when a share does not pay for it
--   * an item that is not shown joins the plan with your number ("Add item to Picks..."): at ctx.place, else its saved place
--   * e of FM.PlanPin (e.grow, FRV-1124): the units an AH search gives or leaves a flip, judged as your number is, but not
--     shown as one; what it buys is the gold it has from then on. More units that turn out to be none change nothing
-- ctx as FM.ComputePicks takes it for a plan made again (FM.ReplanPicks builds it). Returns the new pick (already in
-- out.picks), or nil and why
function FM.RemakePick(out, ctx, key, e)
    local index, old, inPlan = nil, nil, 0
    for i, p in ipairs(type(out) == "table" and out.picks or EMPTY) do
        if p.key == key then index, old = i, p elseif not (p.extra or p.waits) then inPlan = inPlan + 1 end
    end
    if not (old or e) then return nil, "it is not in the plan shown" end
    local extra = old ~= nil and old.extra == true
    if e and (e.added or not old) then extra = e.extra == true end
    local at = not ctx.place and old and (old.extra == true) == extra and index
        or extra and #out.picks + 1
        or math_max(1, math_min(ctx.place or tonumber(e.pos) or 1, inPlan + 1))
    StartPass(ctx)
    local ok, pick, reason = pcall(function()
        PP.P.profit = out.pickProfit or PP.P.profit -- the plan's Profit: a changed one waits for Refresh
        -- a station's Blueprint as the plan judges it (FRV-463): your number too, not only Candidates' own pick
        FM.PicksCampRows(out)
        -- on its own: one pick's share of the plan's gold, the one its plan judged its picks out of scope with (FRV-240:
        -- larger when the plan was planned again with the places it filled)
        PP.P.perPick = tonumber(out.pickShare) or PP.P.budget / math_max(1, PP.P.slots)
        -- the gold the plan gave it, before your number
        local own = not extra and old and not old.extra and (old.planInvest or not old.amountSet and old.invest) or nil
        if own then PP.P.perPick = math_max(PP.P.perPick, own + 0.5) end
        if not extra then
            local more = not ctx.place and (not e or old ~= nil and (tonumber(e.n) or 0) > (tonumber(old.amount) or 0))
            FM.ApplyShown(out, ctx, key, not more and at - 1 or nil)
            LeftOnly()
            PP.P.camp.at = FM.CampTaken(out.picks, key) -- (FRV-952; with your number a material it crafts keeps to it, FRV-1003)
        end
        local c
        if e then
            local left, doneSince, unitsSince
            c, left, doneSince, unitsSince = FM.SetPickFor(out, e, PP.P.asOf)
            if left < 1 then return nil, "it is done already" end
            if not c then return nil, "the numbers now have no such pick of it" end
            c.set, c.left = e, left
            -- (one of yours that waits for its station crafts its materials there too, FRV-1215)
            c.waits = not (extra or e.pin) and FM.CampWaiting(out.picks, { key = key, kind = c.kind, row = c.row, amountSet = true }) or nil
            PP.P.want[key] = left
            if e.from == "craft" or e.from == "learn" then
                PP.P.carry = PP.P.carry or {}
                PP.P.carry[key] = { target = e.n, since = e.since, held = e.held, done = doneSince, units = unitsSince, char = e.char }
            end
        else
            for _, d in ipairs(Candidates(out, {})) do
                if d.row.key == key and d.kind == old.from then
                    c = d
                    break
                end
            end
            if not c then return nil, "the numbers now have no such pick of it" end
            -- without your number it is the plan's own again: it needs no other station than the rest, and none while
            -- the cooldown runs (FRV-952)
            if not extra then
                local campOut = FM.CampOut(c)
                if campOut then return nil, campOut end
            end
        end
        local share = PP.P.perPick
        local function Judge()
            PP.P.perPick = share
            local p, why = (extra and FM.PicksAlone or Evaluate)(c) -- (FRV-1141)
            if not p and not (e or extra or own) and ShareRefused(why) then
                PP.P.perPick = math_max(PP.P.perPick, PP.P.budgetLeft)
                p, why = Evaluate(c)
            end
            return p, why
        end
        -- (the plan shown has it in its place meanwhile: what was bought is shared by its picks)
        local function Beside(p, Do)
            local picks, list = out.picks, {}
            for _, q in ipairs(picks) do
                if q ~= old then list[#list + 1] = q end
            end
            table.insert(list, math_min(at, #list + 1), p)
            out.picks = list
            local looked, answer = pcall(Do, p, list)
            out.picks = picks
            if not looked then error(answer, 0) end
            return answer
        end
        local p, why = Judge()
        for _ = 1, 8 do
            if not (PP.P.edited and next(PP.P.edited.asked)) then break end
            local again
            if p then
                p.took = FM.TrialTook(p)
                again = Beside(p, FM.EditedAgain)
            else
                -- (none of it with these: with what is there beside the pick as it was, else with all the plan left)
                again = old and not old.extra and FM.EditedAgain(old, out.picks) or FM.EditedWhole()
            end
            if not again then break end
            p, why = Judge()
        end
        if not p then return nil, why end
        if PP.P.edited and next(PP.P.edited.asked) and not PP.P.holder then p = FM.OwnPurchases(p, Judge, Beside) end
        if e then
            p.planInvest = own
        end
        if e and not p.amountEdit then return nil, "nothing more of it can be made or bought now" end
        p.rate = Rate(p)
        p.rank = at
        if extra then
            FM.PickRemark(p)
            p.extra = true
        else
            Commit(p, at)
        end
        if e and e.pin then
            ShowSet(p, c)
            if FM.PinShown(p, e) and e.whole then return nil, "fewer of it can be made of what there was at its plan" end
            p.planInvest = nil
            if e.grow > 0 and p.amount <= old.amount then return nil, "no more of it can be bought now" end
        elseif e then
            ShowSet(p, c)
            p.waits = not extra and FM.CampWaiting(out.picks, p) or nil
            local logged, err = pcall(LogPlan, { p }, true, true) -- one line of it: the plan's own lines stay
            if not logged and geterrorhandler then geterrorhandler()(err) end
        end
        return p
    end)
    PP.P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(pick) end
        return nil, "an error stopped it"
    end
    if not pick then return nil, reason or "it is no pick now" end
    if extra then
        -- why it is out of scope: the plan's own lines of it are kept for the pick it becomes again (ownNotes)
        local own = old and old.ownNotes
        if not own and old and not old.amountSet and old.outNotes and old.reasons then
            own = {}
            for i = 1, old.outNotes do own[i] = old.reasons[i] end
        end
        pick.reasons = pick.reasons or {}
        pick.campLater = old and old.campLater -- (FRV-1215: its lines are among them)
        pick.madeRoom = old and old.madeRoom -- (FRV-1146: one that made room for yours comes back once it has no number of yours)
        if e and not e.pin then
            FM.PickAmountOut(pick)
            pick.ownNotes = own
        else
            local lines = own or EMPTY
            for i = #lines, 1, -1 do table.insert(pick.reasons, 1, lines[i]) end
            pick.outNotes = #lines
            if not lines[1] and pick.campLater then pick.outNotes = FM.CampOutNote(pick) end
        end
    end
    Finish(pick)
    pick.listPos = old and old.listPos
    if old then table.remove(out.picks, index) end
    table.insert(out.picks, math_min(at, #out.picks + 1), pick)
    FM.NoteTook(out, key, nil)
    FM.NumberPicks(out)
    return pick
end

-- A pick you froze or accepted put into the plan shown as its saved copy has it, the others as they are (FRV-646): one
-- from out of scope as the plan's last pick, one with a new target or hidden until now in its place; one that needs another
-- crafting station than the plan's waits for it (FRV-1215). Returns the pick, or nil when it has no saved copy
function FM.PlaceFrozen(out, ctx, key)
    local index, old, inPlan = nil, nil, 0
    for i, p in ipairs(out.picks) do
        if p.key == key then index, old = i, p elseif not (p.extra or p.waits) then inPlan = inPlan + 1 end
    end
    StartPass(ctx)
    local ok, pick, needs = pcall(function()
        local all, mine = {}, nil
        for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
            local p = not PP.P.hidden[e.key] and FM.FrozenPassPick(e, nil)
            if p and e.key == key then
                mine = p
                if p.done then p = FM.FrozenPassPick(e, nil) end -- (a copy, for what it needed at the plan's moment)
                all[#all + 1] = p
            elseif p and not p.done then
                all[#all + 1] = p
            end
        end
        if not mine then return nil end
        FM.FrozenNeeds(all)
        -- the frozen picks before it buy first, then it: whether the AH still has what it needs (frozenShort)
        for _, p in ipairs(all) do
            local still = p.key == key and (FM.FrozenCopy(p.frozenKeep) or {}) or nil
            for _, b in ipairs(still and p.frozenLeft or EMPTY) do still[b.key] = (still[b.key] or 0) + (b.keep or 0) end
            if still then LeftOnly() end
            FM.FrozenTake(p)
            -- (all it still needs of yours, also what another frozen pick has now: that one can be unfrozen)
            if still then return mine, still end
        end
    end)
    PP.P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(pick) end
        return nil
    end
    if not pick then return nil end
    pick.row = old and old.row or FM.PickRowOf and FM.PickRowOf(out, pick) or nil
    pick.listPos = old and old.listPos
    pick.waits = not pick.done and FM.CampWaiting(out.picks, pick) or nil
    local at = old and not old.extra and index or math_min(pick.frozenPos or 1, inPlan + 1)
    if old then table.remove(out.picks, index) end
    table.insert(out.picks, at, pick)
    -- what the plan's entry says of it stays, also over a time it was hidden, until it gets a new target
    local was = type(out.pickFrozenTook) == "table" and out.pickFrozenTook[key] or nil
    local there = old and not old.extra
    if not (was or there) then
        FM.NoteTook(out, key, { out = true, stock = needs }) -- the plan did not count it: the units it still needed then
    elseif there and not (old.planAt == pick.planAt and old.amount == pick.amount)
        or not there and (tonumber(pick.planAt) or 0) > (ctx.asOf or math.huge) then
        -- (used: it still takes its listings before the plan's own picks)
        was = was or EMPTY
        FM.NoteTook(out, key, { moved = true, out = was.out, stock = was.out and was.stock or nil, used = not was.done and was.used or nil })
    end
    FM.NumberPicks(out)
    return pick
end

-- A frozen or accepted pick made again for a new target (FRV-626: Change amount, Reset amount): as of now, after the
-- other frozen picks took what they still need, for what is left of the target: n less what it has done already (done:
-- the units of its goal so far, 0 for a recipe to learn). n nil: the plan's own number, what the plan would do now on
-- top of it. own: n is the plan's own total, not your number (FRV-652). prices: your max prices of "Add item to
-- Picks...", they hold for your new number too. ctx as FM.ComputePicks takes it (trade/calc/Light.lua's FM.PicksNow builds
-- it, frozen = all frozen picks).
-- Returns the pick, its target and whether the number is yours; or nil and why
function FM.RemakeFrozen(out, ctx, old, done, n, prices, own)
    StartPass(ctx)
    local ok, pick, target = pcall(function()
        FM.PicksCampRows(out) -- a station's Blueprint as the plan judges it (FRV-463)
        local others, mine = {}, nil
        for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
            local p = not PP.P.hidden[e.key] and FM.FrozenPassPick(e, nil)
            if p and e.key == old.key then mine = p end
            if p and not p.done then others[#others + 1] = p end
        end
        FM.FrozenNeeds(others) -- with its own: they share the purchases
        for _, p in ipairs(others) do
            if p ~= mine then FM.FrozenTake(p) end
        end
        -- the plan's other picks stay as they are (FRV-646): they keep what they were planned with
        for i, p in ipairs(out.picks or EMPTY) do
            -- (also one that made room for yours, FRV-1146: it can come back as it is)
            if not (p.extra and not p.madeRoom) and not p.frozen and not p.hiddenNow and p.key ~= old.key and type(p.took) == "table" then
                FM.KeepTaken(p, i)
                KeepBought(p)
            end
        end
        LeftOnly()
        PP.P.camp.at = FM.CampTaken(out.picks or EMPTY, old.key) -- the station the others need (FRV-1003)
        -- the materials it has for its crafts still to make are its own: at least those, also while a purchase is on its
        -- way and your bags and mail do not show it yet
        for _, b in ipairs(mine and not mine.done and mine.kind ~= "flip" and mine.frozenLeft or EMPTY) do
            local sk = FM.PicksStockKey(b.key)
            PP.P.stockLeft[sk] = math_max(PP.P.stockLeft[sk] or StockOf(b.key), math_floor(tonumber(b.keep) or 0))
        end
        PP.P.perPick = tonumber(out.pickShare) or PP.P.budget / math_max(1, PP.P.slots)
        local e = { key = old.key, from = old.from, n = 1, since = tonumber(old.since) or PP.P.now, at = PP.P.now, held = tonumber(old.heldOwn) or 0,
            prices = n ~= nil and prices or nil, crafter = FM.PickMaker(old) or PP.P.me, own = own }
        local c = SetCandidate(out, e)
        if not c then return nil, "the numbers now have no such pick of it" end
        local yours = n ~= nil and not own
        if n == nil then
            -- (a Stock pick's amount is what you hold, it makes or buys none)
            local free, reason = FM.PicksAlone(c)
            local more = free and free.amountEdit and math_floor(tonumber(free.amount) or 0) or 0
            if more < 1 then return nil, reason or "the plan has no number for it now" end
            n = done + more
        end
        local left = n - done
        e.n, c.set, c.left = n, e, left
        PP.P.want[old.key] = left
        if e.from == "craft" or e.from == "learn" then
            local sure, char = FM.SureMakesOf(e.key), FM.CraftOtherChar(c.row.craft)
            PP.P.carry = PP.P.carry or {}
            PP.P.carry[old.key] = { target = n, since = e.since, held = e.held, done = done, char = char,
                units = sure and FM.CraftedSince and FM.CraftedSince(e.key, e.since, nil, true, char) or done }
        end
        local p, reason = Evaluate(c)
        if not p then return nil, reason or "it is no pick for that amount" end
        if not p.amountEdit then return nil, "nothing more of it can be made or bought now" end
        p.rate = Rate(p)
        ShowSet(p, c)
        if not yours then p.amountSet, p.amountWant, p.amountNote, p.amountWhy, p.ownPrices = nil, nil, nil, nil, nil end
        Commit(p, tonumber(old.rank) or 1)
        return p, n
    end)
    PP.P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(pick) end
        return nil, "an error stopped it"
    end
    if not pick then return nil, target end
    Finish(pick)
    return pick, target
end

-- The pick an item would be with your number (FRV-381, FRV-382: ui/AddPick.lua's "Add item to Picks..." and "Snipe
-- materials..."), judged as the first pick of a plan made now: nothing of the plan shown before it (the cheapest
-- listings, all your units), your number made whatever the filters say, as a set pick is. from: "craft", "learn",
-- "flip" or "vendor"; n nil: the number the plan gives it on its own (one pick's share of the gold, the plan's rules),
-- at least 1; prices: your max price by material ({ [key] = copper }, nil: the plan's own "up to"). ctx as
-- FM.ComputePicks takes it (trade/calc/Light.lua's FM.PickPreview builds it), with crafter = the character whose recipe it is
-- (a Level up route's; nil: any) and kept = your units that are spoken for, by key (FM.SentKept). Returns { pick, n, own = the
-- plan's own number (nil: it gives it none), row = its candidate's row, kind = its candidate's kind, need = what its recipe
-- takes while it is not learned (FM.LearnNeedText) }, or nil and why
function FM.PreviewPick(out, ctx, key, from, n, prices)
    StartPass(ctx)
    local ok, res, why = pcall(function()
        FM.PicksCampRows(out) -- a station's Blueprint as the plan judges it (FRV-463)
        PP.P.perPick = tonumber(out.pickShare) or PP.P.budget / math_max(1, PP.P.slots)
        local e = { key = key, from = from, n = 1, crafter = ctx.crafter }
        local c = SetCandidate(out, e)
        if not c then return nil, FM.PicksNoRow(out, key, ctx.crafter) end
        if ctx.kept then
            FM.PicksHolder(FM.CraftOtherChar(c.row.craft) and c.row.craft.char or nil)
            for k, units in pairs(ctx.kept) do PP.P.stockLeft[FM.PicksStockKey(k)] = math_max(0, StockOf(k) - units) end
        end
        local own
        local first = FM.PicksAlone(c)
        if first and first.amountEdit and (tonumber(first.amount) or 0) >= 1 then own = math_floor(first.amount) end
        n = math_max(1, math_floor(tonumber(n) or own or 1))
        e.n, e.prices = n, type(prices) == "table" and next(prices) ~= nil and prices or nil
        c.set, c.left = e, n
        PP.P.want[key] = n
        PP.P.shortKey = nil
        local pick, reason = Evaluate(c)
        if not pick and PP.P.shortKey then
            return nil, string_format("the AH has too few %s for one craft now, and no vendor sells it", Name(PP.P.shortKey))
        end
        if not pick then return nil, reason or "it is no pick for that amount" end
        return { pick = pick, n = n, own = own, row = c.row, kind = c.kind, need = c.need }
    end)
    PP.P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(res) end
        return nil, "an error stopped it"
    end
    if not res then return nil, why end
    return res
end

-- What judges one pick for the plan shown (out) reads the settings that plan was made with, whoever calls it: a change
-- that waits for the next plan is not half applied (FRV-646, FM.WithPlanInputs in trade/PickState.lua)
for _, name in ipairs({ "RemakePick", "PlaceFrozen", "RemakeFrozen", "PreviewPick" }) do
    local judge = FM[name]
    FM[name] = function(out, ...)
        if not FM.WithPlanInputs then return judge(out, ...) end
        return FM.WithPlanInputs(out, judge, out, ...)
    end
end

-- What the crafts of the plan shown leave a flip pick of the purchases of its item since it was planned (buysAt). A craft
-- out of scope comes after the plan's flip, as after the plan's crafts (BoughtFor), and before a flip out of scope: each
-- purchase counts for one pick; what a craft of an older plan got before the flip was planned is none of them, nor what
-- an accepted flip of the item got that left while this plan was made (trade.pickSpent). logged and upTo as in
-- FM.PickBuysLeft
function FM.FlipBoughtFor(pick, key, logged, upTo)
    local flight = not logged and FM.SnipeInFlight and FM.SnipeInFlight(key) or 0
    local later = upTo and FM.BoughtSince and FM.BoughtSince(key, upTo) or 0
    local bought = BoughtSince(key, pick.buysAt) - later + flight
    if bought <= 0 then return 0 end
    local crafts = 0
    for _, p in ipairs(FM.SharingPicks(FM.trade and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY)) do
        if type(p) == "table" and p.key ~= pick.key and type(p.planAt) == "number" and (pick.extra or p.frozen or not p.extra) then
            for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
                if b.key == key then
                    local n = math_min(b.ah or 0, BoughtFor(p, key, p.planAt, logged, upTo))
                    if p.planAt < pick.buysAt then
                        n = n - math_min(b.ah or 0, BoughtFor(p, key, p.planAt, true, pick.buysAt))
                    end
                    crafts = crafts + math_max(0, n)
                end
            end
        elseif type(p) == "table" and p.spent and p.kind == "flip" and p.key == pick.key then
            local picks = FM.trade.picks
            crafts = crafts + math_max(0, FM.FrozenBoughtFor(p, key, pick.buysAt, 0, picks, upTo)
                - FM.FrozenBoughtFor(p, key, pick.buysAt, 0, picks, pick.buysAt))
        end
    end
    return math_max(0, bought - crafts)
end

-- A pick's AH purchases with what is still to buy of each: its plan's units less what was bought for it since the plan
-- (BoughtFor, as FM.PickPurchases counts it). The sniper follows the plan shown with these (FM.SnipeFollowPlan: after an
-- edit, and after a purchase by hand of an item it buys for a pick, FRV-189), and a Shift+click tops a pick up to them
-- (FRV-608). An AH flip has no plan time and no progress in its steps line, so its purchases are none of BoughtFor's
-- sharing (review round 6 of PR 69: a flip took purchases from a craft buying the same item). What the plan's crafts
-- leave of the purchases since it was planned (buysAt; a set one's since you set it, and what ShowSet took off its buys
-- already, buysOff) is the flip's (FRV-608, FM.FlipBoughtFor: its units stayed whole, so a Shift+click could not tell
-- what the sniper had bought for it). logged: without a purchase that waits for the server's answer (FM.SnipeInFlight),
-- for what is saved; upTo: as of that moment, without the purchases of the log since (FrozenOf in trade/PickState.lua).
-- What it takes from your other picks it does not buy (FRV-722), and the units of its own that are not there any more it
-- buys again (FRV-739: lost, part of ah; also an item its plan buys none of), but in those two. Last the crafting station
-- its plan buys (FRV-740: station = true, 1 unit or 0), or what is missing of the materials of the one it crafts (FRV-1064:
-- mat = the station's item, cap = what a price threshold may raise top to); these not by the log (logged, upTo)
function FM.PickBuysLeft(pick, logged, upTo)
    local list = {}
    local done = type(pick) == "table" and FM.PickDone(pick) -- a completed pick buys nothing more (FRV-626)
        or type(pick) == "table" and pick.noFlip ~= nil and not (logged or upTo) -- nor a flip that is none any more (FRV-1124)
    local lost = {}
    for _, e in ipairs(not (logged or upTo) and type(pick) == "table" and FM.PickLost(pick) or EMPTY) do
        if not e.vendor then lost[#lost + 1], lost[e.key] = e, e end
    end
    for _, b in ipairs(type(pick) == "table" and pick.buys or EMPTY) do
        local linked = not (done or logged or upTo) and FM.LinkedUnits(pick, b.key) or 0
        local again = lost[b.key] and lost[b.key].n or nil
        lost[b.key] = nil
        list[#list + 1] = { key = b.key, top = b.top, lost = again,
            ah = done and 0 or math_max(0, math_max(0, (b.ah or 0) - FM.UnitsBought(pick, b.key, logged, upTo)) + (again or 0) - linked) }
    end
    -- what its plan buys none of, but has to now
    for _, e in ipairs(lost) do
        if lost[e.key] then
            list[#list + 1] = { key = e.key, top = e.top, lost = e.n, ah = math_max(0, e.n - FM.LinkedUnits(pick, e.key)) }
        end
    end
    -- the crafting station its plan buys (FRV-740, trade/Stations.lua)
    for _, s in ipairs(type(pick) == "table" and pick.kind ~= "level" and type(pick.stations) == "table" and pick.stations or EMPTY) do
        if s.how == "buy" then
            list[#list + 1] = { key = s.key, top = s.price, station = true, ah = done and 0 or FM.StationToBuy(pick, s, logged, upTo) }
        end
        for _, m in ipairs(not (done or logged or upTo) and FM.StationMats(pick, s) or EMPTY) do
            if m.left > 0 and not m.craft and not m.vendor then
                list[#list + 1] = { key = m.key, top = m.top, cap = m.cap, mat = s.key, ah = m.left }
            end
        end
    end
    return list
end

-- What a pick of the plan shown still has to buy of one item (FM.PickBuysLeft; a material listed twice summed up, at its
-- dearer price), what its plan buys of it in all (buysOff: what a set flip had bought already, trade/picks/Progress.lua ShowSet;
-- without what your other picks make for it, FRV-722; with what it buys again, FRV-739), the price, the units it buys
-- again because they are gone from your bags, and for its crafting station (FRV-740) or a material of the one it crafts
-- (FRV-1064) that station's item, the units for it and, for one bought for the station alone, its cap
function FM.PickBuysOf(pick, key)
    local need, planned, top, lost, station, part, cap = 0, 0, nil, 0, nil, 0, nil
    for _, b in ipairs(FM.PickBuysLeft and FM.PickBuysLeft(pick) or pick.buys or EMPTY) do
        if b.key == key then
            need, lost = need + (b.ah or 0), lost + (b.lost or 0)
            if b.station then planned, station, part = planned + 1, key, part + (b.ah or 0) end
            if b.mat then planned, station, part, cap = planned + b.ah, b.mat, part + b.ah, b.cap end
            if type(b.top) == "number" and (not top or b.top > top) then top = b.top end
        end
    end
    for _, b in ipairs(pick.buys or EMPTY) do
        if b.key == key then planned = planned + (b.ah or 0) end
    end
    if key == pick.key then planned = planned + (tonumber(pick.buysOff) or 0) end
    if FM.LinkedUnits then planned = planned - FM.LinkedUnits(pick, key) end
    return need, math_max(need, planned + lost), top, lost, station, part, need == part and cap or nil
end

-- The items a pick buys at the AH, each once: those of its plan, then those it buys only because units of yours it was to
-- use are gone (FRV-739) and those for its crafting station (FM.PickBuysLeft)
function FM.PickBuyKeys(pick)
    local keys, seen = {}, {}
    for _, list in ipairs({ pick.buys or EMPTY, FM.PickBuysLeft and FM.PickBuysLeft(pick) or EMPTY }) do
        for _, b in ipairs(list) do
            if not seen[b.key] then seen[b.key], keys[#keys + 1] = true, b.key end
        end
    end
    return keys
end

-- What was bought of an item for a pick's AH purchase of it (FM.PickBuysLeft)
function FM.UnitsBought(pick, key, logged, upTo)
    if type(pick.planAt) == "number" then return BoughtFor(pick, key, pick.planAt, logged, upTo) end
    if pick.kind == "flip" and (pick.frozen or pick.boughtAt) then
        -- a frozen flip (FRV-404) stays after you bought it: what you bought for it is its own, as its live check counts
        -- it (FM.FlipLiveState); also one you unfroze, in the plan held
        return FM.FrozenFlipBought(pick, key, upTo, nil, not logged and FM.SnipeInFlight and FM.SnipeInFlight(key) or 0)
    end
    if type(pick.buysAt) ~= "number" then return 0 end
    return math_max(0, FM.FlipBoughtFor(pick, key, logged, upTo) - (pick.buysOff or 0))
end

-- The units of an item bought for a frozen flip (FRV-404, FRV-626): what its plan had given it when it was frozen
-- (frozenBought, where the buyouts of an item sold per auction are added too, FM.PickBought: no log keeps those) and its
-- share of the purchases since (FM.FrozenBoughtFor, with the picks of the plan shown or those given: a craft of the plan
-- can buy the item too); one frozen before 1.167 counts all of them from the scan it came from. upTo: only those before
-- it; flight: units just bought that the purchase log does not have yet
function FM.FrozenFlipBought(p, key, upTo, picks, flight)
    local Since = FM.BoughtSince
    flight = flight or 0
    if not Since then return flight end
    if p.boughtAt or type(p.frozenAt) == "number" and p.goalBase then
        local from = tonumber(p.frozenAt) or p.boughtAt
        picks = picks or (type(FM.trade) == "table" and FM.trade.picks)
        for _, other in ipairs(type(picks) == "table" and picks or EMPTY) do
            if other == p or type(other) == "table" and p.frozen and other.frozen and other.kind == "flip" and other.key == p.key
                and other.goalBase and other.frozenAt == p.frozenAt then
                return FM.FrozenBoughtFor(p, key, from, 0, picks, upTo, flight)
            end
        end
        return FM.FrozenBoughtFor(p, key, from, 0, { p }, upTo, flight) -- not in that plan (yet)
    end
    local from = tonumber(p.seenAt)
    if not from then return flight end
    return math_max(0, flight + (Since(key, from) or 0) - (upTo and Since(key, upTo) or 0))
end

---------------------------------------------------------------- vendor flips of the Flip tab (FRV-327)

-- The Vendor tab's rows are Flip rows since 1.89 ("Vendor flip", FRV-327), and their units follow the demand rules of a
-- vendor pick (EvaluateVendor): the room (the settings panel's share of C/24h), one 8h listing's batch less what you list
-- already, at most 7 days of stock listed by others, the vendor's units at most 20% of what others list. Not the plan's:
-- no budget, gold, units you hold or minimum profit, as the tab's AH flips have none. Never more than the vendor's limited
-- stock. They are listed for 8h as a vendor pick's are (FM.PickLength, FRV-1025): none without a fair chance or a profit.
-- ctx = { view, now, nowMinutes } of the pass. Returns a function(row) -> { max, price, chance, dep (a unit's), line (the price
-- rule's), commodity }, or nil and why the item has no vendor flip. Each call runs with its own pass state (P) and puts the one
-- before back
function FM.VendorFlipSizer(ctx)
    local s = FM.GetSettings()
    local lag = ctx.view.source == "api" and FEED_LAG or SNAPSHOT_LAG
    local listings, listInfo = FM.OwnListings(ctx.view.t and not ctx.view.pack and ctx.view.t - lag or nil)
    local circPct, firstPct = tonumber(s.tableCircPct), tonumber(s.tableFirstPct)
    local state = { view = ctx.view, now = ctx.now, nowMinutes = ctx.nowMinutes, today = DayOf(ctx.now), demand = {},
        listings = listings, listInfo = listInfo, yours = {}, book = FM.ListingsRecord(ctx.nowMinutes),
        deposits = DepositShares(),
        circShare = (circPct and math_max(1, math_min(100, circPct)) or CIRC_PCT) / 100,
        firstShare = (firstPct and math_max(1, math_min(100, firstPct)) or FIRST_PCT) / 100 }
    local function Size(row)
        local d = Demand(row.key)
        local room, noRoom = Room(row, 1)
        if not room then return nil, noRoom end
        local others = (row.qty or 0) - (row.own or 0)
        local dep = Deposit8(row.key, row.sell)
        local b, noBatch = Batch(row, d, row.sell * (1 - AH_CUT) - row.vendorUnit, dep, room)
        if not b then return nil, noBatch end
        local buyers = BuyersPerDay(d, b)
        if (buyers > 0 and others / buyers or 99) > 7 then return nil, "over 7 days of stock listed by others" end
        local units = math_min(b.batch, math_max(1, math_floor(VENDOR_LISTED_SHARE * others)))
        if units < 1 then return nil, BatchShort(b, room, 1) end
        units = math_floor(math_min(units, row.offer and tonumber(row.offer.limited) or units))
        if units < 1 then return nil, "the vendor has none" end
        local L = FM.PickLength(row, units, b.listed, row.vendorUnit, { hours = PP.LISTING_HOURS })
        local none = PP.NoFairChance(L, L.q)
        if none or L.why then return nil, none or "no profit left after the cut and deposits" end
        return { max = units, price = L.price, chance = L.q, dep = L.dep, line = L.line, commodity = d.commodity and true or false }
    end
    return function(row)
        local saved = PP.P
        PP.P = state
        local ok, a, b = pcall(Size, row)
        PP.P = saved
        if not ok then error(a, 0) end
        return a, b
    end
end
