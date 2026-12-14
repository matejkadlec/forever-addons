-- ForeverMarket trade/Picks.lua, trade/PickState.lua: whose purchases are whose (FRV-626, review round 1 of PR 233). Random
-- plans of picks that buy the same three materials, with purchases, accepted picks and every way one leaves or starts its
-- count again, against a ledger of its own that gives each unit to a pick once, when it is bought:
--   * the accepted (frozen) picks first, in the order accepted, then the plan's others in their order, each up to what it
--     buys; what nobody buys is nobody's
--   * a unit stays with its pick: when a pick leaves (completed, marked as completed), is hidden, unfrozen or gets a new
--     target, none of its units falls to another pick
--   * a hidden pick takes nothing until it is back; a new plan's own picks start with nothing
-- After every step FM.PickBuysLeft of each pick shown must say what the ledger says. SHARES_RUNS=6000 runs more of them
-- (after a change of FM.FrozenBoughtFor, FM.KeepShares, FM.SpendShare), SHARES_ONE=<seed> one with its steps
local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local RUNS = tonumber(os.getenv("SHARES_RUNS") or "60")
local ITEMS = { "900", "901", "902" }

local function Run(seed, trace)
    math.randomseed(seed)
    local R = math.random
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    env.GetMoney = function() return 1e12 end
    FM.IsExcluded = function() return false end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.PicksLocked = function() return true end
    local steps = {}
    local function Say(...) steps[#steps + 1] = env.clock % 1000 .. " " .. string.format(...) end
    local serial = 100

    -- what each pick has of each material by the ledger: has[pick key][material], need the same, order = the accepted ones
    local has, need, order, hidden = {}, {}, {}, {}
    local function Buys(planAt)
        local buys = {}
        for _, k in ipairs(ITEMS) do
            if R(4) > 1 then buys[#buys + 1] = { key = k, ah = R(1, 9), top = 1000 } end
        end
        if not buys[1] then buys[1] = { key = ITEMS[R(3)], ah = R(1, 9), top = 1000 } end
        return buys
    end
    local function Set(pick)
        has[pick.key], need[pick.key] = {}, {}
        for _, b in ipairs(pick.buys) do has[pick.key][b.key], need[pick.key][b.key] = 0, b.ah end
    end
    local function NewPick()
        serial = serial + 1
        local buys = Buys()
        local p = { key = tostring(serial), kind = "craft", from = "craft", amountEdit = true, amount = 50, buys = buys,
            purchases = FM.FrozenCopy(buys), planAt = env.clock, steps = {}, reasons = {}, invest = 0 }
        Set(p)
        return p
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
    local function NewPlan()
        FM.KeptFrozenPicks()
        local picks = Frozen()
        for _ = 1, R(1, 3) do picks[#picks + 1] = NewPick() end
        FM.trade = { picks = Rank(picks), pickAt = env.clock, pickNow = env.clock, t = env.clock }
    end
    -- a plan made again in place: the frozen ones from their saved copies, the others as they were
    FM.ReplanPicks = function()
        local picks = Frozen()
        for _, p in ipairs(FM.trade.picks) do
            if not p.frozen and not (FM.trade.pickRemoved or {})[p.key] and not p.hiddenNow then picks[#picks + 1] = p end
        end
        FM.trade.picks = Rank(picks)
        return true
    end
    FM.PicksNow = function() return {} end
    FM.RemakeFrozen = function(_, _, old, done, n)
        local buys = Buys()
        return { key = old.key, kind = "craft", from = "craft", amountEdit = true, amount = n or done + 50, buys = buys,
            purchases = FM.FrozenCopy(buys), planAt = env.clock, steps = {}, reasons = {}, invest = 0 }, n
    end
    local function Shown(test)
        local list = {}
        for _, p in ipairs(FM.trade.picks) do
            if not test or test(p) then list[#list + 1] = p end
        end
        return list[1] and list[R(#list)] or nil
    end
    local function IsFrozen(p) return p.frozen end
    local function Forget(key)
        for i = #order, 1, -1 do if order[i] == key then table.remove(order, i) end end
    end
    local function Accepted(key)
        for _, k in ipairs(order) do if k == key then return end end
        order[#order + 1] = key
    end
    local function Buy(k, n)
        local left, hit = n, {}
        local function Give(key)
            local want = math.max(0, (need[key][k] or 0) - (has[key][k] or 0))
            local take = math.min(left, want)
            if take > 0 then
                has[key][k], left = has[key][k] + take, left - take
                hit[#hit + 1] = key
            end
        end
        for _, key in ipairs(order) do if not hidden[key] then Give(key) end end
        for _, p in ipairs(FM.trade.picks) do if not p.frozen then Give(p.key) end end
        FM.LogPurchase(k, n, n * 900)
        for _, key in ipairs(hit) do Accepted(key) end
    end
    local function Check(what)
        if trace then
            local parts = {}
            for _, p in ipairs(FM.trade.picks) do
                for _, b in ipairs(FM.PickBuysLeft(p)) do
                    parts[#parts + 1] = p.key .. (p.frozen and "f" or "") .. ":" .. b.key .. "=" .. b.ah .. "/" .. (need[p.key][b.key] - has[p.key][b.key])
                end
            end
            what = what .. "   " .. table.concat(parts, " ")
        end
        Say("%s", what)
        for _, p in ipairs(FM.trade.picks) do
            for _, b in ipairs(FM.PickBuysLeft(p)) do
                local want = need[p.key][b.key] - has[p.key][b.key]
                if b.ah ~= want then
                    error(string.format("seed %d, %s: pick %s still buys %d of %s, the ledger says %d\n%s", seed, what, p.key, b.ah, b.key,
                        want, trace and table.concat(steps, "\n") or ""), 0)
                end
            end
        end
    end

    NewPlan()
    for _ = 1, R(10, 50) do
        env.clock = env.clock + R(1, 4)
        local what = R(12)
        if what <= 5 then
            local k, n = ITEMS[R(3)], R(1, 8)
            Buy(k, n)
            Check("bought " .. n .. " of " .. k)
        elseif what == 6 then
            local p = Shown()
            if p then
                FM.AcceptPick(p.key)
                Accepted(p.key)
                Check("accepted " .. p.key)
            end
        elseif what == 7 then
            NewPlan()
            Check("a new plan")
        elseif what == 8 then
            local p = Shown(IsFrozen)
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
            hidden = {}
            FM.ReplanPicks()
            Check("the hidden ones are back")
        elseif what == 12 then
            local p = Shown(IsFrozen)
            if p then
                FM.UnfreezePick(p.key)
                Forget(p.key)
                NewPlan() -- its item is the new plan's to choose
                Check("unfroze " .. p.key)
            end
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
