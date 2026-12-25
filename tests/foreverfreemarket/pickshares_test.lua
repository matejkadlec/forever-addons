-- ForeverFreeMarket trade/Picks.lua, trade/PickState.lua: whose purchases are whose (FRV-626, review rounds 1 to 4 of PR
-- 233). Random plans of crafts that buy the same three materials and of AH flips of those, with purchases, accepted picks
-- and every way one leaves or starts its count again, against a ledger of its own that gives each unit to a pick once,
-- when it is bought:
--   * the accepted (frozen) picks first, in the order accepted, then the plan's other crafts, the oldest plan first, then
--     its flip, each up to what it buys; what nobody needs is free: the picks of a plan made later that count from before
--     the purchase have it (a pass takes seconds, and you buy meanwhile), until one is accepted with it
--   * a unit stays with its pick: when a pick leaves (completed, marked as completed), is hidden, unfrozen or gets a new
--     target, none of its units falls to another pick, and one you unfreeze gets none of another's, also while a pass runs
--   * a hidden pick takes nothing until it is back, also when another character of the realm hid it or showed it again; a
--     new plan's own picks start with nothing
--   * a purchase the server has not answered yet counts as one that is made (FM.SnipeInFlight)
--   * a pick out of scope has what the plan's picks do not need, the crafts before a flip; a purchase accepts only a flip
--     of the item that no pick of the plan needs; once accepted it is the plan's
--   * an item sold per auction (AUCTION, only flips buy it) is in no purchase log: a buyout is the flip's that is shown and
--     not done yet, else free
--   * in every second run one material is sold by a vendor (FRV-634): its purchases are shared by the same rules, only
--     they accept no pick but the vendor flip of the item, which has them before the plan's crafts
--   * as of the plan's own moment an accepted pick has what it had then (a plan made again in place)
-- After every step FM.PickBuysLeft of each pick shown (at a vendor: FM.UnitsBought, as its buy step counts) must say what the ledger says. SHARES_RUNS=6000 runs more of them
-- (after a change of FM.FrozenBoughtFor, FM.FlipBoughtFor, FM.KeepShares, FM.SpendShare, FM.SyncPauses), SHARES_ONE=<seed>
-- one with its steps
local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local RUNS = tonumber(os.getenv("SHARES_RUNS") or "80")
local ITEMS = { "900", "901", "902" }
local AUCTION = "903"

local function Run(seed, trace)
    math.randomseed(seed)
    local R = math.random
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    env.GetMoney = function() return 1e12 end
    FM.IsExcluded = function() return false end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.StockKnown = function() return false end -- this world does not put what is bought into the bags: not known what is gone (FRV-739)
    FM.AutoRefresh = function() return false end
    local flight = {}
    FM.SnipeInFlight = function(key) return flight[key] or 0 end
    local steps = {}
    local serial = 100
    -- the material a vendor sells, every second run
    local VENDOR = seed % 2 == 0 and "902" or nil
    FM.VendorBoughtSince = function(key, since)
        local n = 0
        for _, e in ipairs(FM.R().sold or {}) do if e[1] == key and e[2] >= since then n = n + e[3] end end
        return n
    end
    -- a craft's AH purchases and all its purchases of a list of materials; what a pick buys of each, the vendor's too
    local function Lists(all)
        local buys, purchases = {}, {}
        for _, b in ipairs(all) do
            if b.key == VENDOR then
                purchases[#purchases + 1] = { key = b.key, ah = 0, vendor = b.ah }
            else
                buys[#buys + 1], purchases[#purchases + 1] = b, { key = b.key, ah = b.ah, top = b.top }
            end
        end
        return buys, purchases
    end
    local function All(p)
        if p.kind == "vendor" then return { { key = p.key, ah = p.listUnits } } end -- a vendor flip (FRV-634)
        local all = {}
        for _, b in ipairs(p.buys) do all[#all + 1] = b end
        for _, e in ipairs(p.purchases or {}) do if e.vendor then all[#all + 1] = { key = e.key, ah = e.vendor } end end
        return all
    end
    local function Left(p, logged, upTo)
        if p.kind == "vendor" then return { { key = p.key, ah = math.max(0, p.listUnits - FM.VendorFlipBought(p, upTo)) } } end
        local left = FM.PickBuysLeft(p, logged, upTo)
        for _, e in ipairs(p.purchases or {}) do
            if e.vendor then
                left[#left + 1] = { key = e.key, ah = FM.PickDone(p) and 0
                    or math.max(0, e.vendor - FM.UnitsBought(p, FM.VendorKey(e.key), true, upTo)) }
            end
        end
        return left
    end

    -- what each pick has of each item by the ledger: has[pick key][item], need the same, order = the accepted ones
    local has, need, order, hidden = {}, {}, {}, {}
    local free = { ["900"] = {}, ["901"] = {}, ["902"] = {}, [AUCTION] = {} } -- { { t, units }, ... }: bought and no pick's yet
    local loose = {} -- { pick key, t, units } of the vendor's material: one you unfroze is not accepted by it again, so what it
                     -- got while a pass ran is the new plan's when it leaves with the old one
    local asOf = {} -- what each pick had at the moment of the plan shown
    local Has
    local buyouts = {}
    FM.ItemBoughtSince = function(key, since)
        local n = 0
        for _, t in ipairs(key == AUCTION and buyouts or {}) do if t >= (since or 0) then n = n + 1 end end
        return n
    end
    local busy = nil -- the moment of the plan a pass makes
    FM.TradeBusy = function() return busy ~= nil end
    FM.PlanMoment = function() return busy end
    FM.ItemBuyouts = function(key, since)
        local out = {}
        for _, t in ipairs(key == AUCTION and buyouts or {}) do if t >= since then out[#out + 1] = { key = key, t = t, n = 1 } end end
        return out
    end
    local function Buys()
        local buys = {}
        for _, k in ipairs(ITEMS) do
            if R(4) > 1 then buys[#buys + 1] = { key = k, ah = R(1, 9), top = 1000 } end
        end
        if not buys[1] then buys[1] = { key = ITEMS[R(3)], ah = R(1, 9), top = 1000 } end
        return buys
    end
    local function Set(pick)
        has[pick.key], need[pick.key] = {}, {}
        for _, b in ipairs(All(pick)) do has[pick.key][b.key], need[pick.key][b.key] = 0, b.ah end
    end
    local function NewPick(at)
        serial = serial + 1
        local buys, purchases = Lists(Buys())
        local p = { key = tostring(serial), kind = "craft", from = "craft", amountEdit = true, amount = 50, buys = buys,
            purchases = purchases, planAt = at, steps = {}, reasons = {}, invest = 0 }
        Set(p)
        return p
    end
    local function NewFlip(key, at)
        local n = R(1, 9)
        local p = { key = key, kind = "flip", from = "flip", amountEdit = true, amount = n, buys = { { key = key, ah = n, top = 1000 } },
            buysAt = at, seenAt = at, steps = { "buy " .. n }, reasons = {}, invest = 0 }
        return p -- (the ledger has it once its plan is shown: the plan before can have a flip of the item)
    end
    local function NewVendorFlip(at)
        local n = R(1, 9)
        return { key = VENDOR, kind = "vendor", from = "vendor", amountEdit = true, amount = n, listUnits = n, held = 0, goalFrom = at,
            steps = { "buy " .. n }, reasons = {}, invest = 0 }
    end
    local function Rank(list)
        for i, p in ipairs(list) do p.rank = i end
        return list
    end
    -- the frozen picks of a plan as it puts them back, less the hidden ones
    local function Frozen()
        local list = {}
        for _, e in ipairs(FM.FrozenPickList()) do
            if not FM.HiddenPicks()[e.key] then list[#list + 1] = FM.FrozenPassPick(e, nil) end
        end
        return list
    end
    local function Forget(key)
        for i = #order, 1, -1 do if order[i] == key then table.remove(order, i) end end
    end
    -- a new plan: its pass starts, takes the frozen picks and ends; Meanwhile runs twice in between
    local function NewPlan(Meanwhile)
        local start, snap = env.clock, {}
        for key, items in pairs(has) do snap[key] = FM.FrozenCopy(items) end
        for _, p in ipairs(FM.trade and FM.trade.picks or {}) do
            snap[p.key] = {}
            for _, b in ipairs(All(p)) do snap[p.key][b.key] = Has(p, b.key) end
        end
        busy = start
        if Meanwhile then Meanwhile() end
        local _, _, spent = FM.KeptFrozenPicks()
        FM.SyncPauses() -- StartPass does it
        local picks = Frozen()
        for i = #order, 1, -1 do if not FM.FrozenPickEntry(order[i]) then Forget(order[i]) end end -- a completed flip left
        for _ = 1, R(1, 3) do picks[#picks + 1] = NewPick(start) end
        if R(2) == 1 then
            local key = ITEMS[R(3)]
            if key ~= VENDOR and not FM.FrozenPickEntry(key) and not FM.HiddenPicks()[key] then table.insert(picks, R(#picks + 1), NewFlip(key, start)) end
        end
        if VENDOR and R(2) == 1 and not FM.FrozenPickEntry(VENDOR) and not FM.HiddenPicks()[VENDOR] then
            table.insert(picks, R(#picks + 1), NewVendorFlip(start))
        end
        if R(2) == 1 and not FM.FrozenPickEntry(AUCTION) and not FM.HiddenPicks()[AUCTION] then
            picks[#picks + 1] = NewFlip(AUCTION, start)
        end
        for _ = 1, R(0, 2) do
            picks[#picks + 1] = NewPick(start)
            picks[#picks].extra = true
        end
        if R(3) == 1 then
            local key, there = ITEMS[R(3)], false
            for _, p in ipairs(picks) do there = there or p.key == key end
            if key ~= VENDOR and not there and not FM.FrozenPickEntry(key) and not FM.HiddenPicks()[key] then
                picks[#picks + 1] = NewFlip(key, start)
                picks[#picks].extra = true
            end
        end
        if Meanwhile then Meanwhile() end
        busy = nil
        for _, l in ipairs(loose) do
            if l[2] >= start and not FM.FrozenPickEntry(l[1]) then free[VENDOR][#free[VENDOR] + 1] = { l[2], l[3] } end
        end
        table.sort(VENDOR and free[VENDOR] or {}, function(a, b) return a[1] < b[1] end)
        loose = {}
        FM.trade = { picks = Rank(picks), pickAt = env.clock, pickNow = start, t = env.clock, pickSpent = spent }
        for _, p in ipairs(picks) do
            if (p.kind == "flip" or p.kind == "vendor") and not p.frozen and not FM.FrozenPickEntry(p.key) then Set(p) end
            if not p.frozen and not FM.FrozenPickEntry(p.key) then snap[p.key] = {} end
        end
        asOf = snap
        FM.PicksSettle(true) -- those accepted meanwhile join it
        if Meanwhile then FM.ReplanPicks() end
    end
    -- a plan made again in place: the frozen ones from their saved copies, the others as they were
    FM.ReplanPicks = function()
        local picks = Frozen()
        for _, p in ipairs(FM.trade.picks) do
            if not p.frozen and not FM.FrozenPickEntry(p.key) and not (FM.trade.pickRemoved or {})[p.key] and not p.hiddenNow then
                picks[#picks + 1] = p
            end
        end
        FM.trade.picks = Rank(picks)
        return true
    end
    FM.PicksNow = function() return {} end
    FM.RemakeFrozen = function(_, _, old, done, n)
        if old.kind == "vendor" then
            local p = NewVendorFlip(env.clock)
            p.amount = done + p.listUnits
            return p, n
        end
        if old.kind == "flip" then
            local more = R(1, 9)
            return { key = old.key, kind = "flip", from = "flip", amountEdit = true, amount = done + more, steps = { "buy " .. more },
                buys = { { key = old.key, ah = more, top = 1000 } }, buysAt = env.clock, seenAt = env.clock, reasons = {}, invest = 0 }, n
        end
        local buys, purchases = Lists(Buys())
        return { key = old.key, kind = "craft", from = "craft", amountEdit = true, amount = n or done + 50, buys = buys,
            purchases = purchases, planAt = env.clock, steps = {}, reasons = {}, invest = 0 }, n
    end
    local function Shown(test)
        local list = {}
        for _, p in ipairs(FM.trade.picks) do
            if not test or test(p) then list[#list + 1] = p end
        end
        return list[1] and list[R(#list)] or nil
    end
    local function IsFrozen(p) return p.frozen end
    local function Accepted(key)
        for _, k in ipairs(order) do if k == key then return end end
        order[#order + 1] = key
    end
    -- the picks shown that are not accepted, in the order they share a purchase (one you unfroze keeps its older plan)
    local function Plain()
        local plain = {}
        for i, p in ipairs(FM.trade.picks) do
            if not p.frozen then
                plain[#plain + 1] = { key = p.key, p = p, at = p.planAt or 0, i = i, flip = p.kind == "flip" and 1 or p.kind == "vendor" and -1 or 0, extra = p.extra and 1 or 0 }
            end
        end
        table.sort(plain, function(a, b)
            if a.extra ~= b.extra then return a.extra < b.extra end
            if a.flip ~= b.flip then return a.flip < b.flip end
            if a.at ~= b.at then return a.at < b.at end
            return a.i < b.i
        end)
        return plain
    end
    -- the free units of an item the plan's own picks have for now, in that order, the oldest units first: { [pick key] =
    -- units }, and from which purchases: { [pick key] = { [index in free] = units } }
    local function Fill(k)
        local rest, got, from = {}, {}, {}
        for i, e in ipairs(free[k]) do rest[i] = e[1] >= FM.trade.pickNow and e[2] or 0 end
        for _, e in ipairs(Plain()) do
            if not e.p.boughtAt then
                got[e.key], from[e.key] = 0, {}
                for i, n in ipairs(rest) do
                    local take = math.min(n, (need[e.key][k] or 0) - got[e.key])
                    rest[i], got[e.key], from[e.key][i] = n - take, got[e.key] + take, take
                end
            end
        end
        return got, from
    end
    function Has(p, k)
        if p.frozen or p.boughtAt then return has[p.key][k] or 0 end
        return Fill(k)[p.key] or 0
    end
    -- the picks accepted at once keep what they have (all of them read before any free unit is taken)
    local function Keep(picks)
        local took = {}
        for _, p in ipairs(picks) do
            for _, b in ipairs(All(p)) do
                if not p.frozen and not p.boughtAt then
                    local got, from = Fill(b.key)
                    took[#took + 1] = { p.key, b.key, got[p.key], from[p.key] }
                end
            end
        end
        for _, t in ipairs(took) do
            has[t[1]][t[2]] = t[3]
            for i, n in pairs(t[4]) do free[t[2]][i][2] = free[t[2]][i][2] - n end
        end
    end
    -- who gets n units of an item: { [pick key] = units }, and what is left (free: then those out of scope have it, one
    -- on its way too, outside)
    local function Share(k, n, outside)
        local left, got = n, {}
        local function Give(key, had)
            local take = math.min(left, math.max(0, (need[key][k] or 0) - had))
            if take > 0 then got[key], left = take, left - take end
        end
        for _, key in ipairs(order) do if not hidden[key] then Give(key, has[key][k] or 0) end end
        for _, e in ipairs(Plain()) do if outside or not e.p.extra then Give(e.key, Has(e.p, k)) end end
        return got, left
    end
    local function Buy(k, n)
        local got, left = Share(k, n)
        if k == VENDOR then
            -- it accepts no pick: what is for one not accepted stays free, the plan's own picks have it for now
            -- (but the vendor flip of the item: any purchase of it does, the one that went to another pick too)
            for _, p in ipairs(FM.trade.picks) do
                if p.kind == "vendor" and not p.frozen and not p.hiddenNow then
                    Keep({ p })
                    Accepted(p.key)
                elseif not (p.frozen or p.boughtAt) and got[p.key] then got[p.key], left = nil, left + got[p.key] end
            end
            for key, take in pairs(got) do
                has[key][k] = has[key][k] + take
                if key ~= VENDOR then loose[#loose + 1] = { key, env.clock, take } end -- (the flip is accepted by it)
            end
            if left > 0 then free[k][#free[k] + 1] = { env.clock, left } end
            FM.PicksBeforeVendor()
            local r = FM.R()
            r.sold = r.sold or {}
            r.sold[#r.sold + 1] = { k, env.clock, n }
            FM.PickVendorBought(k)
            return
        end
        -- (several picks by one purchase: accepted in the order of the plan)
        local picks = {}
        for _, p in ipairs(FM.trade.picks) do if got[p.key] then picks[#picks + 1] = p end end
        Keep(picks)
        for key, take in pairs(got) do has[key][k] = has[key][k] + take end
        if left > 0 then free[k][#free[k] + 1] = { env.clock, left } end
        if not picks[1] then
            -- no pick of the plan needs it: the flip of the item out of scope is accepted
            for _, p in ipairs(FM.trade.picks) do if p.extra and not p.frozen and p.key == k and not p.hiddenNow then picks[1] = p end end
            Keep(picks)
        end
        FM.LogPurchase(k, n, n * 900)
        for _, p in ipairs(picks) do Accepted(p.key) end
    end
    -- one auction of AUCTION bought out (the game's event: the session's count, then the pick it was for)
    local function BuyOut()
        local hit
        for _, p in ipairs(FM.trade.picks) do
            if p.key == AUCTION and (not p.frozen or has[AUCTION][AUCTION] < need[AUCTION][AUCTION]) then hit = p end
        end
        if hit and (hit.frozen or hit.boughtAt) then
            has[AUCTION][AUCTION] = math.min(need[AUCTION][AUCTION], has[AUCTION][AUCTION] + 1)
        else
            free[AUCTION][#free[AUCTION] + 1] = { env.clock, 1 }
            if hit then Keep({ hit }) end
        end
        buyouts[#buyouts + 1] = env.clock
        FM.PickBought(AUCTION, nil, 1)
        if hit then Accepted(AUCTION) end
    end
    local function Accept()
        local p = Shown()
        if not p then return nil end
        Keep({ p })
        if FM.AcceptPick(p.key) then Accepted(p.key) end -- (not a completed one that left the next plan already)
        return p
    end
    local function Check(what, k, coming)
        if trace then
            local parts = {}
            for _, p in ipairs(FM.trade.picks) do
                for _, b in ipairs(Left(p)) do
                    parts[#parts + 1] = p.key .. (p.frozen and "f" or p.boughtAt and "u" or "") .. ":" .. b.key .. "=" .. b.ah .. "/"
                        .. (need[p.key][b.key] - Has(p, b.key) - (b.key == k and coming[p.key] or 0))
                end
            end
            steps[#steps + 1] = env.clock % 10000 .. " " .. what .. "   " .. table.concat(parts, " ")
        end
        for _, p in ipairs(FM.trade.picks) do
            for _, b in ipairs(Left(p)) do
                local want = need[p.key][b.key] - Has(p, b.key) - (b.key == k and coming[p.key] or 0)
                if b.ah ~= want then
                    error(string.format("seed %d, %s: pick %s still buys %d of %s, the ledger says %d\n%s", seed, what, p.key, b.ah, b.key,
                        want, table.concat(steps, "\n")), 0)
                end
            end
            for _, b in ipairs(p.frozen and asOf[p.key] and not FM.PickDone(p) and Left(p, true, FM.trade.pickNow) or {}) do
                local want = need[p.key][b.key] - (asOf[p.key][b.key] or 0)
                if b.ah ~= want then
                    error(string.format("seed %d, %s: pick %s as of the plan still bought %d of %s, the ledger says %d\n%s", seed, what, p.key,
                        b.ah, b.key, want, table.concat(steps, "\n")), 0)
                end
            end
        end
    end
    -- the hidden picks whose time is over or that were shown again are back
    local function Back()
        hidden = {}
        for key in pairs(FM.HiddenPicks()) do hidden[key] = true end
    end

    NewPlan()
    for _ = 1, R(10, 60) do
        local what = R(17)
        -- (several things in one second, too; a plan's own start and a new target count from a second of their own)
        if R(4) > 1 or what == 7 or what == 9 or what == 14 then env.clock = env.clock + R(1, 4) end
        if what <= 5 then
            local k, n = ITEMS[R(3)], R(1, 8)
            Buy(k, n)
            Check("bought " .. n .. " of " .. k)
        elseif what == 6 then
            local p = Accept()
            if p then Check("accepted " .. p.key) end
        elseif what == 7 then
            NewPlan(R(2) == 1 and function()
                for _ = 1, R(0, 3) do
                    env.clock = env.clock + R(1, 2)
                    if R(4) == 1 then
                        BuyOut()
                        Check("a pass runs: an auction bought out")
                    elseif R(4) == 1 then
                        local p = Accept()
                        if p then Check("a pass runs: accepted " .. p.key) end
                    else
                        local k, n = ITEMS[R(3)], R(1, 8)
                        Buy(k, n)
                        Check("a pass runs: bought " .. n .. " of " .. k)
                    end
                end
                env.clock = env.clock + 1
            end or nil)
            Check("a new plan")
        elseif what == 8 then
            local p = Shown(function(p) return p.frozen or p.boughtAt end)
            if p then
                FM.CompletePick(p.key)
                Forget(p.key)
                Check("marked as completed " .. p.key)
            end
        elseif what == 9 then
            local p = Shown(IsFrozen)
            if p then
                FM.SetPickAmount(p.key, 60)
                Forget(p.key)
                order[#order + 1] = p.key
                Set(FM.FrozenPickEntry(p.key).pick)
                asOf[p.key] = nil -- (it counts from now)
                Check("a new target for " .. p.key)
            end
        elseif what == 10 then
            local p = Shown(IsFrozen)
            if p then
                FM.HidePick(p.key)
                hidden[p.key] = true
                Check("hid " .. p.key)
            end
        elseif what == 11 and next(hidden) then
            if R(2) == 1 then FM.ShowHiddenPicks() else env.clock = env.clock + 7200 end
            Back()
            FM.ReplanPicks()
            Check("the hidden ones are back")
        elseif what == 12 then
            local p = Shown(IsFrozen)
            if p then
                FM.UnfreezePick(p.key)
                Forget(p.key)
                Check("unfroze " .. p.key)
            end
        elseif what >= 16 then
            BuyOut()
            Check("an auction bought out")
        elseif what == 13 then
            -- the sniper confirmed a purchase, the server has not answered
            local k, n = ITEMS[R(VENDOR and 2 or 3)], R(1, 8)
            flight[k] = n
            Check("on its way: " .. n .. " of " .. k, k, (Share(k, n, true)))
            flight[k] = nil
            if R(2) == 1 then
                Buy(k, n)
                Check("answered: " .. n .. " of " .. k)
            end
        elseif what == 14 then
            -- another character of the realm hides a pick of this one, or shows the hidden ones again
            local r = FM.R()
            local p = Shown(IsFrozen)
            if next(hidden) and R(2) == 1 then
                r.hiddenPicks = nil
            elseif p then
                r.hiddenPicks = r.hiddenPicks or {}
                r.hiddenPicks[p.key] = { t = env.clock, till = env.clock + 7200 }
            end
            env.clock = env.clock + 5
            Back()
            NewPlan() -- this one logs in
            Check("another character was here")
        end
    end
end

H.test("purchases: each unit stays with the pick it was bought for, whatever leaves, is hidden, unfrozen or gets a new target (FRV-626)", function()
    if os.getenv("SHARES_ONE") then return Run(tonumber(os.getenv("SHARES_ONE")), true) end
    local bad, first = 0, nil
    for seed = 1, RUNS do
        local ok, err = pcall(Run, seed)
        if not ok then
            bad = bad + 1
            first = first or err
        end
    end
    H.eq(bad, 0, "failed runs of " .. RUNS .. ", the first: " .. tostring(first))
end)
