-- ForeverMarket scan/Search.lua, trade/Picks.lua (FM.FlipSearched), trade/PickState.lua (FM.PickGone, FM.PicksSettle): an
-- AH flip pick whose units a search shows gone leaves the plan, the same way every time (FRV-625). Rules:
--   * every answer of a search of its item counts, whoever searched (Blizzard's Buy page, the sniper, a click on the
--     row, our own check): none of its units left: the pick leaves; fewer left at its buy price: it is cut to those. The
--     others stay as planned, its gold is theirs with the next plan (FRV-673). Auto-refresh on or off, Keep edits on or off
--   * a commodity and an item sold per auction alike; an empty answer, one with only bids, one whose cheapest listing is
--     above its buy price
--   * a partial answer sorted by price counts as far as it tells: it shows every listing under its dearest price
--   * an answer that comes while a plan is made is judged on that plan once it is done
--   * a pick whose amount you set, or that is frozen or accepted, is cut the same way; one with nothing left and nothing
--     bought leaves with a chat line, what you bought for it stays
--   * out of scope: that pick alone, the plan stays
--   * your own purchase is no gone: the answer and the purchase come together, so the plan follows a second later
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua", "scan/Search.lua",
    "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local LADDER = { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }

local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The plan of a snapshot 2 minutes old: the flip of item 105 (2 at 40s, 3 at 60s under a usual price of 1g) and a craft,
-- shown on Picks at the AH; w.Commodity and w.Item are what the AH answers
local function World(settings)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksLock = false -- Auto-refresh on
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 100000, 2
    for key, value in pairs(settings or {}) do s[key] = value end
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    FM.R().items["105"], FM.R().items["201"] = { d = Records(27) }, { d = Records(270) }
    local w = { FM = FM, env = env, buys = {}, commodity = {}, item = {}, full = true }
    FM.BoughtSince = function(key, since)
        local n = 0
        for _, b in ipairs(w.buys) do
            if b.key == key and b.t >= since then n = n + b.n end
        end
        return n
    end
    FM.Hash = function() return "abcd" end
    FM.IsOwnChar = function() return false end
    FM.KeepDepth, FM.FeedAuctionatorItem = function() end, function() end
    FM.KeyFromLink = function() return nil end
    FM.KeyFromItemKey = function(k) return tostring(k.itemID) end
    FM.dataVersion = 0
    env.C_AuctionHouse = {
        PlaceBid = function() end,
        SendSellSearchQuery = function() end,
        GetNumCommoditySearchResults = function() return #w.commodity end,
        GetCommoditySearchResultInfo = function(_, i)
            local level = w.commodity[i]
            return level and { auctionID = i, unitPrice = level[1], quantity = level[2], numOwnerItems = 0, owners = {} }
        end,
        HasFullCommoditySearchResults = function() return w.full end,
        GetNumItemSearchResults = function() return #w.item end,
        GetItemSearchResultInfo = function(_, i)
            local a = w.item[i]
            return a and { auctionID = 100 + i, buyoutAmount = a.buyout, bidAmount = a.bid, quantity = 1, owners = {}, timeLeft = 3 }
        end,
        HasFullItemSearchResults = function() return w.full end,
    }
    env.FireEvent("AUCTION_HOUSE_SHOW")
    FM.ahOpen = true
    local craft = { key = "201", craft = { makes = 1, prof = "lw", recipe = "Recipe 201", profName = "Leatherworking" }, learned = true,
        sell = 10000, usual = 10000, cost = 1000, profit = 8500, qty = 50, own = 0, sold12 = 215,
        parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
    local flip = { key = "105", kind = "under", sell = 9999, usual = 10000, top = 6000, units = 5, support = 55, wall = 10000,
        qty = 60, sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true } }
    local snapshot = env.clock - 120
    local view = { t = snapshot, source = "fm", Get = function(key)
        if key == "105" then return { ladder = LADDER, qty = 60, own = 0 } end
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    w.flip, w.craft, w.view = flip, craft, view
    -- a plan as a pass makes it; runs to its end unless open is set
    function w.Plan(open)
        local out = { flips = { flip }, crafts = { craft } }
        local frozen = FM.KeptFrozenPicks()
        FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
            frozen = frozen, set = FM.KeptSetPicks() }, function()
            out.t, out.pickAt, out.pickT = snapshot, env.clock, snapshot
            FM.trade = out
        end)
        if not open then env.FlushTimers() end
        return out
    end
    local replan = FM.ReplanPicks
    w.replans = 0
    FM.ReplanPicks = function(edited, v, extra, place)
        w.replans = w.replans + 1
        return replan(edited, v or view, extra, place)
    end
    local picksNow = FM.PicksNow
    FM.PicksNow = function(trade, v) return picksNow(trade, v or view) end
    FM.R().last = { t = snapshot, fp = {} }
    FM.sources = { profs = {} }
    w.Plan()
    env.clock = env.clock + 30
    -- The AH answers a search of the commodity (or of the item sold per auction); the second the plan waits is over
    function w.Commodity(rows, partial)
        w.commodity, w.full = rows, not partial
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 105)
        env.FlushTimers()
        env.clock = env.clock + 5
    end
    function w.Item(rows, partial)
        w.item, w.full = rows, not partial
        env.C_AuctionHouse.SendSellSearchQuery({ itemID = 105, itemLevel = 0, itemSuffix = 0 })
        env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 105, itemLevel = 0, itemSuffix = 0 })
        env.FlushTimers()
        env.clock = env.clock + 5
    end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do
            if p.key == (key or "105") then return p end
        end
        return nil
    end
    local p = w.Pick()
    H.same({ p and p.kind, p and p.amount, p and p.invest, p and p.extra }, { "flip", 5, 26000 }, "the plan's flip: 5 for 2g 60s")
    H.eq(w.Pick("201") ~= nil, true, "and a craft")
    return w
end

-- One auction of one unit for each unit of a ladder
local function Auctions(ladder)
    local list = {}
    for _, level in ipairs(ladder) do
        for _ = 1, level[2] do list[#list + 1] = { buyout = level[1] } end
    end
    return list
end

local GONE = { { 10000, 55 } }
local LESS = { { 4000, 2 }, { 10000, 55 } }

H.test("flip gone: no unit left at its price: it leaves; its gold waits for the next plan, Auto-refresh on or off (FRV-625, FRV-673)", function()
    for _, lock in ipairs({ true, false }) do
        for _, edits in ipairs({ true, false }) do
            local what = (lock and "Auto-refresh off" or "Auto-refresh on") .. (edits and ", Keep edits" or "")
            local w = World({ tablePicksLock = lock, tablePicksLockManual = edits })
            local craft, at = w.Pick("201").invest, w.FM.trade.pickAt
            w.Commodity(GONE)
            H.eq(w.Pick(), nil, what .. ": out of the plan")
            H.eq(w.Pick("201").invest, craft, what .. ": the craft stays as planned")
            H.same({ #w.FM.trade.pickLeft, w.FM.trade.pickLeft[1].key }, { 1, "105" }, what .. ": the summary names the one that left")
            H.eq(w.FM.PlanWaits(), "the gold of a pick that left is free", what .. ": Refresh glows for its gold")
            H.eq(w.FM.trade.pickAt, at, what .. ": the same plan")
            H.eq(tostring(w.FM.trade.pickWhy["105"]):find("its cheap listings are gone", 1, true) ~= nil, true,
                what .. ": the reason: " .. tostring(w.FM.trade.pickWhy["105"]))
        end
    end
end)

H.test("flip gone: fewer units left at its price: cut to those (FRV-625)", function()
    local w = World()
    w.Commodity(LESS)
    local p = w.Pick()
    H.same({ p and p.amount, p and p.invest, p and p.mainTop }, { 2, 8000, 4000 }, "the 2 at 40s are left")
    H.eq(p.gone, nil, "no grey pick")
    -- and once those are gone too, the pick
    w.Commodity(GONE)
    H.eq(w.Pick(), nil, "then none")
end)

H.test("flip gone: an empty answer and one that starts above its price are the same news (FRV-625)", function()
    local w = World()
    w.Commodity({})
    H.eq(w.Pick(), nil, "nothing listed: out")
    w = World()
    w.Commodity({ { 6001, 5 }, { 10000, 55 } })
    H.eq(w.Pick() == nil or w.Pick().mainTop > 6000, true, "dearer than it buys: not the old pick")
end)

H.test("flip gone: an item sold per auction: gone, fewer, none listed, only bids (FRV-625)", function()
    local w = World()
    w.Item(Auctions(GONE))
    H.eq(w.Pick(), nil, "none at its price: out")
    w = World()
    w.Item(Auctions(LESS))
    H.eq(w.Pick() and w.Pick().amount, 2, "2 left: cut to 2")
    w = World()
    w.Item({})
    H.eq(w.Pick(), nil, "no auction: out")
    w = World()
    w.Item({ { bid = 3000 }, { bid = 4000 } })
    H.eq(w.Pick(), nil, "auctions without a buyout: nothing to buy, out")
end)

H.test("flip gone: a partial answer sorted by price counts as far as it tells (FRV-625)", function()
    local w = World()
    w.Commodity({ { 9000, 1 }, { 10000, 10 } }, true)
    H.eq(w.Pick() == nil or w.Pick().mainTop > 6000, true, "it starts above its price: the cheap ones are gone")
    w = World()
    w.Commodity({ { 4000, 2 }, { 9000, 1 } }, true)
    H.eq(w.Pick() and w.Pick().amount, 2, "2 under its dearest row: cut to 2")
    w = World()
    w.Commodity({ { 4000, 2 }, { 5000, 1 } }, true)
    H.same({ w.Pick().amount, w.Pick().gone, w.replans }, { 5, nil, 0 }, "it ends under the pick's price: the rest is not known, it stays")
    w = World()
    w.Commodity({ { 4000, 2 }, { 6000, 3 } }, true)
    H.same({ w.Pick().amount, w.Pick().liveState, w.replans }, { 5, "confirmed", 0 }, "all its units in it: confirmed")
    -- not sorted by price (an item's list can be sorted by another column): it tells nothing
    w = World()
    w.Item({ { buyout = 10000 }, { buyout = 9000 }, { buyout = 9500 } }, true)
    H.same({ w.Pick().amount, w.Pick().gone, w.replans }, { 5, nil, 0 }, "another order: it stays")
    w = World()
    w.Item({ { buyout = 9000 }, { buyout = 9500 }, { buyout = 10000 } }, true)
    H.eq(w.Pick() == nil or w.Pick().mainTop > 6000, true, "an item's, sorted by price: out")
end)

H.test("flip gone: an answer that comes while a plan is made counts for that plan (FRV-625)", function()
    local w = World()
    local FM, env = w.FM, w.env
    -- a new plan is made and the answer comes in the middle
    local done = false
    local compute = FM.ComputePicks
    FM.BuildSources = function() return setmetatable({}, { __index = function() return {} end }) end -- the pass's rows are this world's
    FM.ComputePicks = function(out, ctx, fn)
        out.flips, out.crafts, ctx.view = { w.flip }, { w.craft }, w.view
        return compute(out, ctx, function()
            -- the answer, after the plan read the listings and before it is shown
            if not done then
                done = true
                w.commodity, w.full = GONE, true
                env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 105)
                H.eq(FM.TradeBusy(), true, "a plan is being made")
            end
            fn()
        end)
    end
    FM.PlanPicks("refresh")
    env.FlushTimers()
    H.eq(done, true, "the answer came")
    H.eq(w.Pick(), nil, "the new plan lost the pick too")
end)

H.test("flip gone: a pick whose amount you set is cut like the plan's own, gone with its listings (FRV-625)", function()
    local w = World()
    local FM = w.FM
    FM.SetPickAmount("105", 5)
    w.env.FlushTimers()
    H.same({ w.Pick().amount, w.Pick().amountSet }, { 5, true }, "your 5")
    w.Commodity(LESS)
    H.same({ w.Pick() and w.Pick().amount, w.Pick() and w.Pick().amountWant }, { 2, 5 }, "2 left of your 5, your number kept for more")
    w.Commodity(GONE)
    H.same({ w.Pick(), FM.SetPickEntry("105") }, { nil, nil }, "none left: the pick and your number go")
end)

H.test("flip gone: a frozen or accepted pick is cut to what it has and what is left; with nothing it leaves (FRV-625, FRV-626)", function()
    for _, accept in ipairs({ false, true }) do
        local what = accept and "accepted" or "frozen"
        local w = World()
        local FM, env = w.FM, w.env
        H.same({ FM.FreezePick("105", accept) }, { true }, what)
        w.Commodity(GONE)
        H.same({ w.Pick(), FM.FrozenPickEntry("105") }, { nil, nil }, what .. ": nothing left, nothing bought: out")
        H.eq(tostring(env.printed[#env.printed]):find("its cheap listings are gone from the AH, it left the plan.", 1, true) ~= nil, true,
            "the chat says so: " .. tostring(env.printed[#env.printed]))
        -- 2 bought, 1 still listed at its price
        w = World()
        FM, env = w.FM, w.env
        FM.FreezePick("105", accept)
        w.buys[1] = { key = "105", t = env.clock + 1, n = 2 }
        env.clock = env.clock + 10
        w.Commodity({ { 6000, 1 }, { 10000, 55 } })
        local p = w.Pick()
        H.same({ p and p.frozen, p and p.amount, (FM.PickGoal(p)) }, { true, 3, 2 }, what .. ": 2 / 3")
        H.eq(FM.PickBuysLeft(p)[1].ah, 1, "1 still to buy")
        w.Commodity(GONE)
        p = w.Pick()
        H.same({ p and p.amount, p and FM.PickDone(p) }, { 2, true }, what .. ": the last one gone: done with its 2")
    end
end)

H.test("flip gone: out of scope it leaves alone, the plan stays (FRV-625)", function()
    local w = World({ tableInvestPicks = 2 })
    local FM = w.FM
    FM.GetSettings().tableInvestPicks = 1
    w.Plan()
    local p = w.Pick()
    if not (p and p.extra) then
        -- the flip is the better one: give the craft the place by hiding nothing, set the craft's amount
        FM.SetPickAmount("201", 5)
        w.env.FlushTimers()
        p = w.Pick()
    end
    H.eq(p and p.extra, true, "the flip is out of scope")
    local craft = w.Pick("201")
    w.env.clock = w.env.clock + 5
    w.Commodity(GONE)
    H.eq(w.Pick(), nil, "gone from the list")
    H.same({ w.Pick("201").amount, w.Pick("201").invest }, { craft.amount, craft.invest }, "the plan's craft as before")
end)

H.test("flip gone: your own purchase is no gone, whichever comes first (FRV-625)", function()
    local w = World()
    local FM, env = w.FM, w.env
    -- the search's answer without the units you bought comes before the purchase is logged
    w.commodity, w.full = GONE, true
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 105)
    w.buys[1] = { key = "105", t = env.clock, n = 5 }
    env.FlushTimers()
    H.same({ w.Pick() ~= nil, w.Pick() and w.Pick().gone, w.replans }, { true, nil, 0 }, "5 bought by you: the pick stays")
    H.eq(FM.FlipLiveState(w.Pick()), "confirmed", "confirmed by your purchase")
end)
