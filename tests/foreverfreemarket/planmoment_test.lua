-- ForeverFreeMarket trade/picks/: a plan is one of its moment, whatever is bought while it is being made (FRV-608).
-- FM.ComputePicks is the last step of a pass that takes seconds, the sniper goes on buying meanwhile, and what a pick
-- still has to buy (FM.PickBuysLeft, which the sniper follows) is its plan's units less the purchases since the pass
-- began. Rules:
--   * a new plan reads your stock and a flip's listings as of the pass's start: a purchase made after it changes none of
--     the plan's numbers and comes off what its pick still has to buy, once
--   * a plan made again after an edit is one of its own moment too: the units of a flip you bought since, which a newer
--     search no longer lists, are back in its listings
--   * a purchase after that search is still listed in it and comes off once as well
--   * your number of a flip counts the purchases since you set it once, also those made while the plan was computed
--   * it counts from when you set it: units bought before that are gone from the listings your number can buy
--   * your gold is the pass's start's too: what was paid at the AH since is not missing from the budget
--   * a frozen pick holds back nothing more for a purchase made while the plan was computed
--   * a buyout of an item sold per auction counts like a commodity's purchase

local H = require("harness")
local F = require("fixtures")
local AH = require("test_ah")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "scan/Search.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Cost.lua", "trade/picks/", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local FLIP_KEY, MATERIAL = "105", "900"

-- Four records, 6 hours apart, 27 units bought in each interval (as flipcheck_test.lua)
local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(27), B(3)
        f[22] = B(27)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- Nothing in the bags: what you hold is what the purchase log says you bought, waiting in your mail (FM.InMail)
-- w: the files run at a test Auction House (AH.With), nil: without one
local function Setup(w)
    local FM, env
    if w then FM, env = w.FM, w.env else FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES) end
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    if not w then
        env.clock = FM.EPOCH + NOW_MINUTES * 60
        env.GetMoney = function() return 1000000 end
    end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.StockKnown = function() return false end -- this world does not put what is bought into the bags: not known what is gone (FRV-739)
    FM.InMail = function(key) local n = FM.BoughtSince(key, 0) return n, n end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    for _, key in ipairs({ FLIP_KEY, "201", "202" }) do FM.R().items[key] = { d = Records() } end
    return FM, env
end

-- The flip of flipcheck_test.lua: 2 at 40s and 3 at 60s under a usual price of 1g
local function Flip()
    return { key = FLIP_KEY, kind = "under", sell = 9999, usual = 10000, top = 6000, units = 5, support = 55, wall = 10000,
        qty = 60, sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true } }
end
local LADDER = { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }

-- A learned craft of one material at 10s, sold at 16s
local function Craft(key)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" },
        learned = true, sell = 1600, usual = 1600, cost = 1000, profit = 1600 * 0.95 - 1000, qty = 50, own = 0,
        sold12 = 200, parts = { { key = MATERIAL, n = 1, unit = 1000, src = "ah" } } }
end

-- A plan of a pass that began at `at` (the clock may have gone on since), or with again = an earlier plan that plan made
-- again as of its moment, as FM.ReplanPicks does; w: the test Auction House whose clock runs meanwhile
local function Plan(FM, env, at, rows, more, again, w)
    local out = {}
    for k, v in pairs(rows) do out[k] = v end
    local view = { t = at - 120, source = "fm", Get = function(key)
        if key == FLIP_KEY then return { ladder = LADDER, qty = 60, own = 0 } end
        if key == MATERIAL then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 1600, 50 } }, qty = 50, own = 0 }
    end }
    local ctx = { view = view, sources = { profs = {} }, now = at, nowMinutes = math.floor((at - FM.EPOCH) / 60) }
    if again then
        ctx.asOf, ctx.owned, ctx.funds, ctx.listed, ctx.now = again.pickNow, again.pickOwned, again.pickFunds, again.pickListed, env.clock
    end
    for k, v in pairs(more or {}) do ctx[k] = v end
    local done = false
    FM.ComputePicks(out, ctx, function() done = true end)
    if w then w.Until(function() return done end, 10) else env.FlushTimers() end
    H.eq(done, true, "the pass finished")
    FM.trade = out
    return out
end

local function PickOf(out, key)
    for _, p in ipairs(out.picks) do
        if p.key == key then return p end
    end
    return nil
end

-- A full search of the flip's item shows these listings of others now
local function Search(FM, ladder, kind)
    local rows = {}
    for i, level in ipairs(ladder) do
        rows[i] = { aid = i, auctionID = 100 + i, qty = level[2], buyout = level[1] * level[2], left = 3600, owner = "?" }
    end
    FM.SearchLive(FLIP_KEY, rows, true, kind)
end

-- What a pick's plan buys of its first AH purchase, and what is still to buy of it
local function Buys(FM, pick)
    return { pick and pick.buys[1].ah, pick and FM.PickBuysLeft(pick)[1].ah }
end

H.test("plan's moment: materials bought while the plan is computed come off once", function()
    local FM, env = Setup()
    local at = env.clock
    local alone = PickOf(Plan(FM, env, at, { crafts = { Craft("201") } }), "201")
    local need = alone.buys[1].ah
    H.eq(need > 3, true, "it buys more than 3: " .. need)
    env.clock = at + 2
    FM.LogPurchase(MATERIAL, 3, 3000) -- the sniper, for the plan shown until now
    env.clock = at + 4
    local pick = PickOf(Plan(FM, env, at, { crafts = { Craft("201") } }), "201")
    H.same(Buys(FM, pick), { need, need - 3 }, "the plan as without it, 3 of its units bought")
    -- bought before the pass began: your stock, as ever
    env.clock = at + 60
    pick = PickOf(Plan(FM, env, at + 60, { crafts = { Craft("201") } }), "201")
    H.same(Buys(FM, pick), { pick.buys[1].ah, pick.buys[1].ah }, "a later plan: nothing bought since")
    H.eq(pick.took.stock[MATERIAL], 3, "it uses the 3 you hold")
end)

H.test("plan's moment: a flip bought in part while the plan is computed buys the rest, not less", function()
    local FM, env = Setup()
    local at = env.clock
    env.clock = at + 2
    FM.LogPurchase(FLIP_KEY, 2, 8000)
    env.clock = at + 3
    Search(FM, { { 6000, 3 }, { 10000, 55 } }) -- the sniper's next search: the 2 are gone
    env.clock = at + 4
    local pick = PickOf(Plan(FM, env, at, { flips = { Flip() } }), FLIP_KEY)
    H.same(Buys(FM, pick), { 5, 3 }, "5 as of its start, 3 still to buy")
    -- a purchase after that search
    env.clock = at + 5
    FM.LogPurchase(FLIP_KEY, 1, 6000)
    H.same(Buys(FM, pick), { 5, 2 }, "one more")
end)

H.test("plan's moment: a plan made again after an edit keeps a flip you bought a part of", function()
    local FM, env = Setup()
    local at = env.clock
    local out = Plan(FM, env, at, { flips = { Flip() } })
    H.same(Buys(FM, PickOf(out, FLIP_KEY)), { 5, 5 }, "the plan")
    env.clock = at + 600
    FM.LogPurchase(FLIP_KEY, 2, 8000)
    env.clock = at + 605
    Search(FM, { { 6000, 3 }, { 10000, 55 } })
    out = Plan(FM, env, at, { flips = { Flip() } }, nil, out)
    H.same(Buys(FM, PickOf(out, FLIP_KEY)), { 5, 3 }, "made again: the same 5, 3 left")
    -- bought since that search, which still lists them
    env.clock = at + 610
    FM.LogPurchase(FLIP_KEY, 3, 18000)
    out = Plan(FM, env, at, { flips = { Flip() } }, nil, out)
    H.same(Buys(FM, PickOf(out, FLIP_KEY)), { 5, 0 }, "all bought")
    -- and after the next search, which lists none of them: still the plan's flip, bought
    env.clock = at + 615
    Search(FM, { { 10000, 55 } })
    out = Plan(FM, env, at, { flips = { Flip() } }, nil, out)
    H.same(Buys(FM, PickOf(out, FLIP_KEY)), { 5, 0 }, "the pick stays, nothing left to buy")
end)

H.test("plan's moment: a flip's listings without a purchase of yours are the search's", function()
    local FM = Setup()
    local ladder = { { 6000, 3 }, { 10000, 55 } }
    local t = FM.Now()
    H.eq(FM.LadderAsOf(ladder, FLIP_KEY, t - 60, t), ladder, "nothing bought")
    FM.R().buys = { (t - 90) .. ",105,4,16000," .. FM.PlayerName(), (t - 30) .. ",105,2,8000,Banker",
        (t - 30) .. ",106,2,8000," .. FM.PlayerName(), (t - 20) .. ",105,2,8000," .. FM.PlayerName(),
        (t - 10) .. ",105,1,6000," .. FM.PlayerName(), t .. ",105,1,6000," .. FM.PlayerName() }
    H.same(FM.LadderAsOf(ladder, FLIP_KEY, t - 60, t), { { 4000, 2 }, { 6000, 4 }, { 10000, 55 } },
        "yours since then and before the search, at their price, one level per price")
    H.same(ladder, { { 6000, 3 }, { 10000, 55 } }, "the search's own listings are not written to")
    H.eq(FM.LadderAsOf(ladder, FLIP_KEY, t, t - 60), ladder, "listings older than the plan's moment still hold them")
end)

H.test("plan's moment: your number of a flip counts what you bought since you set it once", function()
    local FM, env = Setup()
    local at = env.clock
    FM.SaveSetPick(FLIP_KEY, { n = 5, from = "flip", pos = 1, at = at - 60 })
    env.clock = at - 30
    FM.LogPurchase(FLIP_KEY, 1, 4000)
    env.clock = at - 20
    Search(FM, { { 4000, 1 }, { 6000, 3 }, { 10000, 55 } })
    env.clock = at + 2
    FM.LogPurchase(FLIP_KEY, 2, 10000)
    env.clock = at + 4
    local pick = PickOf(Plan(FM, env, at, { flips = { Flip() } }, { set = FM.SetPickList() }), FLIP_KEY)
    H.same({ pick.amount, FM.PickBuysLeft(pick)[1].ah }, { 5, 2 }, "5 set, 1 bought before the plan and 2 while it was made")
    env.clock = at + 6
    FM.LogPurchase(FLIP_KEY, 1, 6000)
    H.eq(FM.PickBuysLeft(pick)[1].ah, 1, "one more")
end)

H.test("plan's moment: your number set after a part was bought buys what is listed now", function()
    local FM, env = Setup()
    local at = env.clock
    local out = Plan(FM, env, at, { flips = { Flip() } })
    env.clock = at + 600
    FM.LogPurchase(FLIP_KEY, 2, 8000)
    env.clock = at + 605
    Search(FM, { { 6000, 3 }, { 10000, 55 } })
    env.clock = at + 700
    FM.SaveSetPick(FLIP_KEY, { n = 3, from = "flip", pos = 1, at = env.clock })
    out = Plan(FM, env, at, { flips = { Flip() } }, { set = FM.SetPickList() }, out)
    local pick = PickOf(out, FLIP_KEY)
    H.same({ pick.amount, pick.buys[1].top, pick.amountNote, FM.PickBuysLeft(pick)[1].ah }, { 3, 6000, nil, 3 },
        "the 3 at 60s, none of the 40s that are gone")
    -- 1 of them bought, its search, the plan made again once more
    env.clock = at + 710
    FM.LogPurchase(FLIP_KEY, 1, 6000)
    env.clock = at + 715
    Search(FM, { { 6000, 2 }, { 10000, 55 } })
    out = Plan(FM, env, at, { flips = { Flip() } }, { set = FM.SetPickList() }, out)
    pick = PickOf(out, FLIP_KEY)
    H.same({ pick.amount, FM.PickBuysLeft(pick)[1].ah }, { 3, 2 }, "2 of your 3 left")
end)

H.test("plan's moment: gold paid while the plan is computed is not asked for twice", function()
    local FM, env = Setup()
    local at = env.clock
    local gold = 20000 -- 2g: the two picks want all of it
    env.GetMoney = function() return gold end
    local function Made()
        local out = Plan(FM, env, at, { crafts = { Craft("201"), Craft("202") } })
        local shape = {}
        for _, p in ipairs(out.picks) do shape[#shape + 1] = { p.key, p.extra, p.buys[1].ah } end
        return { shape, out.pickGold, out.pickFunds.budget, out.pickFunds.chars[1].copper }, out
    end
    local before = Made()
    env.clock = at + 2
    FM.LogPurchase(MATERIAL, 10, 10000)
    gold = gold - 10000
    env.clock = at + 4
    local after, out = Made()
    H.same(after, before, "the same picks within the same gold")
    H.eq(FM.SpentSince(at), 10000, "what was paid since the start")
    H.eq(FM.SpentSince(at + 3), 0, "nothing later")
    local left = 0
    for _, p in ipairs(out.picks) do left = left + (p.extra and 0 or FM.PickBuysLeft(p)[1].ah) end
    H.eq(left * 1000 <= gold, true, "what is still to buy costs no more than the gold left: " .. left)
end)

H.test("plan's moment: a purchase while the plan is computed changes nothing beside a frozen pick", function()
    local FM, env = Setup()
    local at = env.clock
    local rows = { crafts = { Craft("201"), Craft("202") } }
    Plan(FM, env, at, rows)
    H.eq(FM.FreezePick("201"), true, "frozen")
    local function Made(now)
        local out = Plan(FM, env, now, rows, { frozen = FM.KeptFrozenPicks() })
        local a, b = PickOf(out, "201"), PickOf(out, "202")
        return { a.frozen, a.frozenNeed, b.buys[1].ah, b.took.stock[MATERIAL] or 0, out.pickNeed }, a
    end
    env.clock = at + 60
    local before = Made(at + 60)
    env.clock = at + 62
    FM.LogPurchase(MATERIAL, 3, 3000)
    env.clock = at + 64
    local after, frozen = Made(at + 60)
    H.same(after, before, "the same plan")
    H.eq(FM.PickBuysLeft(frozen)[1].ah, frozen.buys[1].ah - 3, "the 3 are the frozen pick's")
end)

H.test("plan's moment: a buyout of an item sold per auction is back in the listings too", function()
    local w = AH.With(FILES, { seed = 608, money = 1000000, clock = 1767225600 + NOW_MINUTES * 60, -- (FM.EPOCH)
        items = { [105] = { name = "Test Relic", stack = 1, vendor = 10, class = 7 } } })
    local FM, env = Setup(w)
    FM.FeedAuctionatorItem = function() end -- (its file is not loaded)
    w.Fire("AUCTION_HOUSE_SHOW")
    w.List(105, { { 4000, 1 }, { 4000, 1 }, { 6000, 1 }, { 6000, 1 }, { 6000, 1 }, { 10000, 55 } })
    -- a search of the item, read by scan/Search.lua
    local function Read()
        H.eq(w.Search(105), true, "(the search is answered)")
        w.Run(1)
    end
    Read()
    local at = env.clock
    local out = Plan(FM, env, at, { flips = { Flip() } }, nil, nil, w)
    H.same(Buys(FM, PickOf(out, FLIP_KEY)), { 5, 5 }, "the plan")
    w.Run(50)
    local first = w.server.Truth(105)[1]
    w.inClick = true
    env.C_AuctionHouse.PlaceBid(first.id, 4000)
    w.inClick = nil
    H.eq(w.Until(function() return w.fired.AUCTION_HOUSE_PURCHASE_COMPLETED end, 3), true, "(bought)")
    H.same(FM.BoughtLevels(FLIP_KEY, at, env.clock + 1), { { 4000, 1 } }, "bought at its price")
    H.eq(FM.SpentSince(at), 4000, "and paid")
    w.Run(5)
    Read()
    out = Plan(FM, env, at, { flips = { Flip() } }, nil, out, w)
    H.same(Buys(FM, PickOf(out, FLIP_KEY)), { 5, 4 }, "made again: the same 5, 4 left")
end)
