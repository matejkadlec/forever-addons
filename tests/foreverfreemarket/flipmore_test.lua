-- ForeverFreeMarket trade/picks/Flip.lua (FM.FlipSearched, FM.FlipsJudged, FM.FlipPin), trade/PickState.lua
-- (FM.SetFrozenAmount), trade/picks/Remake.lua: an AH search judges a flip pick upwards too (FRV-1124). Rules:
--   * more units of others under its list price than it buys: the flip rule runs again on the listings found; when it buys
--     more than the pick has left, the pick takes its amount, its "up to" and its list price, 0/1 becomes 0/3; Invest,
--     Expected, the summary and the Buying tab's Need follow at once
--   * an accepted pick too, after a /reload and after a new plan; also after its last unit was bought: 1/1 becomes 1/3
--   * a number you typed and a plan you froze from the menu keep their amount and say "2 more at this price"
--   * at most one listing's worth (6 here) and your gold less what your accepted picks still buy; over Invest is fine
--   * never a part under its price: with gold for one of three it is no flip, says so and buys nothing
--   * units that disappear lower it as before; nothing jumps while the AH does not change; no search is sent for it
--   * Underpriced and Buy-out only (a Dip buys one listing's worth already)
local H = require("harness")
local F = require("fixtures")

local SNIPER = { "scan/SearchQueue.lua", "scan/sniper/" }
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua", "scan/Search.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Buy.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local KEY = "105"
-- the Sword of Corruption: 3g 26s 90c, 3g 26s 93c, 3g 26s 96c, then nothing under 6g 26s 96c; usual price 4g
local A, C, D, WALL = 32690, 32693, 32696, 62696
local LIST = 44000 -- 110% of the usual price
local PLANNED = { { D, 1 }, { WALL, 6 } }
local THREE = { { A, 1 }, { C, 1 }, { D, 1 }, { WALL, 6 } }

local function Records(price, listed, perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(price), B(listed)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- A plan of a snapshot 2 minutes old, shown at the AH: the flip of item 105 as planned (opt.planned, else one unit) and a
-- craft (opt.alone: without it); opt: gold, settings, st (the flip's signals), saved and clock (a session before: a /reload),
-- sniper (with the sniper, which takes the item for a commodity)
local function World(opt)
    opt = opt or {}
    local files = {}
    for _, f in ipairs(FILES) do files[#files + 1] = f end
    for _, f in ipairs(opt.sniper and SNIPER or {}) do files[#files + 1] = f end
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files)
    env.ForeverMarketDB = opt.saved
    FM.InitializeSavedData()
    H.AutoRefresh(FM, true)
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 390000, 2
    for key, value in pairs(opt.settings or {}) do s[key] = value end
    env.clock = opt.clock or FM.EPOCH + NOW_MINUTES * 60
    local w = { FM = FM, env = env, buys = opt.buys or {}, item = {}, full = true, gold = opt.gold or 490000, searches = 0 }
    env.GetMoney = function() return w.gold end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return false end
    FM.R().items[KEY], FM.R().items["201"] = { d = Records(40000, 7, 9) }, { d = Records(10000, 50, 270) }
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
        SendSellSearchQuery = function() w.searches = w.searches + 1 end,
        GetNumItemSearchResults = function() return #w.item end,
        GetItemSearchResultInfo = function(_, i)
            local a = w.item[i]
            return a and { auctionID = 100 + i, buyoutAmount = a, quantity = 1, owners = {}, timeLeft = 3 }
        end,
        HasFullItemSearchResults = function() return w.full end,
    }
    if opt.sniper then
        env.C_Timer.NewTicker = function() return { Cancel = function() end } end
        env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
        env.SetOverrideBindingClick, env.ClearOverrideBindings = function() end, function() end
        env.InCombatLockdown = function() return false end
    end
    env.FireEvent("AUCTION_HOUSE_SHOW")
    FM.ahOpen = true
    w.craft = { key = "201", craft = { makes = 1, prof = "lw", recipe = "Recipe 201", profName = "Leatherworking" }, learned = true,
        sell = 10000, usual = 10000, cost = 1000, profit = 8500, qty = 50, own = 0, sold12 = 215,
        parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
    w.ladder = opt.planned or PLANNED
    w.flip = { key = KEY, kind = opt.kind or "under", sell = LIST, usual = 40000, top = D, units = 1, support = 6, wall = WALL,
        qty = 7, sold12 = 10, st = opt.st or { u72 = 40000, buyers = 37, listed72 = 7, swing = 0.2, fresh = true } }
    w.snapshot = env.clock - 120
    local view = { source = "fm", Get = function(key)
        if key == KEY then return { ladder = w.ladder, qty = 7, own = 0 } end
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    w.view = view
    -- a plan as a pass makes it, ladder: of a new snapshot; then what a pass does at its end
    function w.Plan(ladder)
        if ladder then w.ladder, w.snapshot = ladder, env.clock end
        view.t = w.snapshot
        FM.R().last = { t = w.snapshot, fp = {} }
        local out = { flips = { w.flip }, crafts = { not opt.alone and w.craft or nil } }
        FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
            frozen = FM.KeptFrozenPicks(), set = FM.KeptSetPicks() }, function()
            out.t, out.pickAt, out.pickT = w.snapshot, env.clock, w.snapshot
            FM.trade = out
        end)
        env.FlushTimers()
        FM.FlipsJudged()
        env.clock = env.clock + 5
        return out
    end
    local replan = FM.ReplanPicks
    w.replans = 0
    FM.ReplanPicks = function(edited, v, extra, place, pin)
        w.replans = w.replans + 1
        return replan(edited, v or view, extra, place, pin)
    end
    local picksNow = FM.PicksNow
    FM.PicksNow = function(trade, v) return picksNow(trade, v or view) end
    FM.sources = { profs = {} }
    -- The AH answers a search of the item with these price levels; the second the plan waits is over
    function w.Search(ladder, partial)
        env.clock = env.clock + 5
        w.item, w.full = {}, not partial
        for _, level in ipairs(ladder) do
            for _ = 1, level[2] do w.item[#w.item + 1] = level[1] end
        end
        env.C_AuctionHouse.SendSellSearchQuery({ itemID = 105, itemLevel = 0, itemSuffix = 0 })
        w.searches = 0
        env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 105, itemLevel = 0, itemSuffix = 0 })
        env.FlushTimers()
        env.clock = env.clock + 5
    end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do
            if p.key == (key or KEY) then return p end
        end
        return nil
    end
    -- "1/3": what the Amount column shows of it
    function w.Amount()
        local p = w.Pick()
        if not p then return nil end
        local done, target = FM.PickGoal(p)
        return done .. "/" .. target
    end
    -- the Buying tab's Need and Up to of the item in the plan's groups
    function w.Need()
        for _, group in ipairs(FM.BuyGroups("plan")) do
            for _, item in ipairs(group.items) do
                if item.key == KEY then return item.need, item.upTo end
            end
        end
        return nil
    end
    function w.Buy(n)
        env.clock = env.clock + 5
        local mark = FM.PickMark(KEY)
        w.buys[#w.buys + 1] = { key = KEY, t = env.clock, n = n }
        FM.PickBought(KEY, mark)
        env.clock = env.clock + 5
    end
    function w.Steps() return Plain(FM.PickStepsText(w.Pick())) end
    -- the session after a /reload: the saved data and nothing else
    function w.Reload(ladder)
        return World({ saved = env.ForeverMarketDB, clock = env.clock + 60, buys = w.buys, gold = w.gold, settings = opt.settings,
            planned = ladder or w.ladder, reloaded = true })
    end
    w.Plan()
    if not opt.reloaded then
        local p = w.Pick()
        H.same({ p and p.kind, p and p.flipKind, p and p.extra }, { "flip", opt.kind or "under" }, "the plan's flip")
        H.eq(w.Pick("201") ~= nil, not opt.alone, "and a craft")
    end
    return w
end

local function Has(text, part, what)
    H.eq(tostring(text):find(part, 1, true) ~= nil, true, what .. ": " .. tostring(text))
end

local function HasNot(text, part, what)
    H.eq(tostring(text):find(part, 1, true), nil, what .. ": " .. tostring(text))
end

-- The pick buys all three of the case
local function IsThree(w, what)
    local p = w.Pick()
    H.same({ p and p.amount, p and p.mainTop, p and p.listAt, p and p.invest }, { 3, D, LIST, A + C + D },
        what .. ": 3 up to 3g 26s 96c, listed at 4g 40s")
end

H.test("flip more: three at the price where the plan had one: 0/1 becomes 0/3, everything of it follows (FRV-1124)", function()
    local w = World()
    local FM = w.FM
    H.same({ w.Amount(), w.Pick().invest, w.Pick().listAt }, { "0/1", D, LIST }, "as planned: one")
    H.same({ w.Need() }, { 1, D }, "Need 1")
    local expected, need, craft = w.Pick().expected, FM.trade.pickNeed, w.Pick("201")
    w.Search(THREE)
    IsThree(w, "after the search")
    H.eq(w.Amount(), "0/3", "0/3")
    H.same({ w.Need() }, { 3, D }, "the Buying tab: Need 3")
    H.eq(w.Pick().expected > 2 * expected, true, "Expected of all three")
    H.eq(FM.trade.pickNeed, need - D + A + C + D, "the summary's gold needed")
    H.eq(w.Pick("201").amount, craft.amount, "the craft stays as planned")
    Has(w.Steps(), "uy 3 up to 3g 26s", "its steps")
    Has(w.Steps(), "(2 more since the plan, confirmed ", "why it is more")
    H.same({ w.Pick().amountSet, w.Pick().frozen }, { nil, nil }, "no number of yours, not frozen")
    H.eq(w.searches, 0, "no search is sent for it")
end)

H.test("flip more: an accepted pick takes them too, and keeps them after a new plan and a /reload (FRV-1124)", function()
    local w = World()
    local FM = w.FM
    H.eq(FM.AcceptPick(KEY), true, "accepted by a click on its row")
    w.Search(THREE)
    IsThree(w, "accepted")
    H.same({ w.Amount(), w.Pick().frozen, w.Pick().accepted ~= nil }, { "0/3", true, true }, "still accepted")
    H.same({ w.Need() }, { 3, D }, "Need 3")
    Has(w.Steps(), "Frozen: buy 3 up to 3g 26s (2 more since the plan, confirmed ", "its steps")
    H.eq(FM.FrozenPickEntry(KEY).pick.amount, 3, "saved")
    w.Plan(THREE)
    IsThree(w, "in a new plan")
    local again = w.Reload(THREE)
    IsThree(again, "after a /reload")
    Has(again.Steps(), "(2 more since the plan, not confirmed yet)", "and says so still")
    again.Search(THREE)
    Has(again.Steps(), "(2 more since the plan, confirmed ", "and once a search came")
    -- a plan of the snapshot from before the search: what the search shows counts
    again = w.Reload(PLANNED)
    IsThree(again, "after a /reload on the old snapshot")
    again.Search(THREE)
    IsThree(again, "and a search")
    HasNot(again.Steps(), "listed at its price", "all three are there")
end)

H.test("flip more: accepted at one, then a /reload or a new plan, then the search (FRV-1124)", function()
    for _, reload in ipairs({ false, true }) do
        local what = reload and "after a /reload" or "after a new plan"
        local w = World()
        w.FM.AcceptPick(KEY)
        w.Plan(PLANNED)
        if reload then w = w.Reload(PLANNED) end
        H.eq(w.Amount(), "0/1", what .. ": one, as accepted")
        w.Search(THREE)
        IsThree(w, what)
        H.eq(w.Amount(), "0/3", what .. ": 0/3")
    end
end)

H.test("flip more: one of three bought is 1/3; bought in full, another one listed at that price is 3/4, up to 6 (FRV-1124)", function()
    local w = World()
    w.Search(THREE)
    w.Buy(1)
    H.same({ w.Amount(), (w.Need()) }, { "1/3", 2 }, "one bought: 1/3")
    H.eq(w.Pick().accepted ~= nil, true, "which accepts it")
    w.Search({ { C, 1 }, { D, 1 }, { WALL, 6 } })
    H.same({ w.Amount(), (w.Need()) }, { "1/3", 2 }, "the search after it changes nothing")
    w.Buy(2)
    H.same({ w.Amount(), w.FM.PickDone(w.Pick()) }, { "3/3", true }, "completed")
    w.Search({ { WALL, 6 } })
    H.eq(w.Amount(), "3/3", "none left: it stays completed")
    w.Search({ { D, 1 }, { WALL, 6 } })
    H.same({ w.Amount(), w.FM.PickDone(w.Pick()), (w.Need()) }, { "3/4", false, 1 }, "one more at its price: 3/4")
    H.eq(w.Pick().invest, D, "the gold it still needs")
    w.Search({ { D, 3 }, { WALL, 6 } })
    H.eq(w.Amount(), "3/6", "three: one listing's worth, 6")
    w.Search({ { D, 4 }, { WALL, 6 } })
    H.same({ w.Amount(), (w.Need()) }, { "3/6", 3 }, "a fourth is more than one listing sells: not above 6")
    w.Buy(3)
    w.Search({ { D, 1 }, { WALL, 6 } })
    H.eq(w.Amount(), "6/6", "nor once these are bought")
end)

H.test("flip more: the last one bought, two more there: 1/1 becomes 1/3 (FRV-1124)", function()
    local w = World()
    w.Search(PLANNED)
    w.Buy(1)
    H.eq(w.Amount(), "1/1", "completed")
    w.Search({ { A, 1 }, { C, 1 }, { WALL, 6 } })
    H.same({ w.Amount(), (w.Need()) }, { "1/3", 2 }, "1/3")
    H.eq(w.Pick().listAt, LIST, "its list price")
end)

H.test("flip more: a number you typed and a plan frozen from the menu keep their amount and name the units left (FRV-1124)", function()
    local w = World()
    H.eq(w.FM.SetPickAmount(KEY, 1), true, "your number")
    w.Search(THREE)
    H.same({ w.Amount(), w.Pick().amountSet, (w.Need()) }, { "0/1", true, 1 }, "your 1 stays")
    Has(w.Steps(), "(2 more at this price, confirmed ", "and names the others")
    -- accepted with your number
    w.FM.AcceptPick(KEY)
    w.Search(THREE)
    H.eq(w.Amount(), "0/1", "accepted, your number: it stays")
    Has(w.Steps(), "(2 more at this price, confirmed ", "accepted too")
    -- frozen from the menu
    w = World()
    H.same({ w.FM.FreezePick(KEY) }, { true }, "frozen from the menu")
    w.Search(THREE)
    H.same({ w.Amount(), (w.Need()) }, { "0/1", 1 }, "frozen: 1 stays")
    Has(w.Steps(), "Frozen: buy 1 up to 3g 26s (2 more at this price, confirmed ", "and names the others")
    w.Plan()
    Has(w.Steps(), "(2 more at this price, confirmed ", "in a new plan too")
    w.Search(PLANNED)
    HasNot(w.Steps(), "more at this price", "they are gone")
    w.Search({ { D, 1 }, { 40000, 1 }, { WALL, 6 } })
    Has(w.Steps(), "(1 more under your list price, confirmed ", "a dearer one under 4g 40s")
end)

H.test("flip more: a plan frozen from the menu keeps its amount when you act on it later, until you unfreeze it (FRV-1124)", function()
    local w = World()
    w.FM.FreezePick(KEY)
    H.eq(w.FM.AcceptPick(KEY), true, "a click on its row at the AH")
    w.Search(THREE)
    H.same({ w.Amount(), (w.Need()) }, { "0/1", 1 }, "still the 1 you froze")
    Has(w.Steps(), "(2 more at this price, confirmed ", "it names the others")
    w.Plan()
    w.Search(THREE)
    H.eq(w.Amount(), "0/1", "after a new plan")
    -- another number of yours, then the plan's own again
    w.Search(PLANNED)
    H.same({ w.FM.SetPickAmount(KEY, 1), w.Pick().amountSet }, { true, true }, "your number")
    H.same({ w.FM.SetPickAmount(KEY, nil), w.Pick().amountSet }, { true, nil }, "the plan's again")
    w.Search(THREE)
    H.eq(w.Amount(), "0/1", "still frozen from the menu")
    w = w.Reload(THREE)
    w.Search(THREE)
    H.eq(w.Amount(), "0/1", "after a /reload")
    w.Buy(1)
    w.Search({ { A, 1 }, { C, 1 }, { WALL, 6 } })
    H.eq(w.Amount(), "1/1", "and once it is bought")
    -- unfrozen and acted on: accepted as any pick
    w = World()
    w.FM.FreezePick(KEY)
    w.FM.AcceptPick(KEY)
    H.same({ w.FM.UnfreezePick(KEY) }, { true }, "unfrozen")
    w.FM.AcceptPick(KEY)
    w.Search(THREE)
    H.eq(w.Amount(), "0/3", "it takes the others")
end)

H.test("flip more: with gold for one it is no flip and buys nothing; with the gold for all it is one again (FRV-1124)", function()
    for _, accept in ipairs({ false, true }) do
        local what = accept and "accepted" or "in the plan"
        local w = World({ gold = 50000, alone = true })
        local FM = w.FM
        if accept then FM.AcceptPick(KEY) end
        w.Search(PLANNED)
        H.same({ w.Amount(), (w.Need()) }, { "0/1", 1 }, what .. ": one there, gold for one")
        local expected = FM.PickExpected(w.Pick())
        w.Search(THREE)
        H.same({ w.Amount(), (w.Need()) }, { "0/1", 0 }, what .. ": two would stay under its price: Need 0")
        HasNot(w.Steps(), "buy 1", what .. ": no \"buy 1\"")
        HasNot(w.Steps(), "confirmed", what .. ": no \"confirmed\"")
        Has(w.Steps(), "No flip now: your gold pays for 1 of the 3 listed under its price of 4g 40s (AH search at ", what .. ": it says so")
        H.same({ FM.PickInvest(w.Pick()), FM.PickExpected(w.Pick()) }, { 0, 0 }, what .. ": no Invest, no Expected")
        local need = FM.trade.pickNeed
        w.Search(THREE)
        H.same({ w.Amount(), FM.trade.pickNeed }, { "0/1", need }, what .. ": the same again")
        -- the two others are gone
        w.Search(PLANNED)
        H.same({ (w.Need()), FM.PickInvest(w.Pick()), FM.PickExpected(w.Pick()) }, { 1, D, expected }, what .. ": alone it is a flip again")
        Has(w.Steps(), "uy 1 up to 3g 26s (confirmed ", what .. ": as planned")
        -- they are back, and the gold for all is there
        w.gold = 490000
        w.Search(THREE)
        H.same({ w.Amount(), (w.Need()) }, { "0/3", 3 }, what .. ": with the gold for all three")
    end
end)

H.test("flip more: the gold your accepted picks still need is not there for it (FRV-1124)", function()
    local w = World({ gold = 100000 })
    local FM = w.FM
    FM.AcceptPick("201")
    H.eq(FM.PickInvest(w.Pick("201")), 10000, "the craft leaves 9g, two units' worth")
    w.Search(THREE)
    H.same({ w.Amount(), (w.Need()) }, { "0/1", 0 }, "no part of it")
    Has(w.Steps(), "your gold pays for 2 of the 3", "it says so")
    -- the plan's own craft is no reason: the next plan evens it out
    w = World({ gold = 100000 })
    w.Search(THREE)
    H.eq(w.Amount(), "0/3", "a pick that is not accepted gives way")
end)

H.test("flip more: units that disappear again lower it, in the plan and accepted (FRV-1124)", function()
    for _, accept in ipairs({ false, true }) do
        local what = accept and "accepted" or "in the plan"
        local w = World({ settings = { tableInvestAmount = 60000 }, alone = true })
        if accept then w.FM.AcceptPick(KEY) end
        w.Search(THREE)
        H.eq(w.Amount(), "0/3", what .. ": three, over Invest")
        w.Search({ { A, 1 }, { C, 1 }, { WALL, 6 } })
        H.same({ w.Amount(), (w.Need()) }, { "0/2", 2 }, what .. ": two left")
        H.eq(math.floor(w.FM.trade.pickNeed + 0.5), math.floor(w.FM.PickInvest(w.Pick()) + 0.5), what .. ": the summary's gold follows")
        Has(w.Steps(), "1 more since the plan", what .. ": one more than planned")
        w.Search({ { WALL, 6 } })
        H.eq(w.Pick(), nil, what .. ": none left, it leaves")
    end
end)

H.test("flip more: a pick cut to the units left says and does what fits those (FRV-1124)", function()
    -- frozen from the menu, five there, then two: none is left to name
    local w = World({ planned = { { D, 3 }, { WALL, 6 } } })
    w.FM.FreezePick(KEY)
    w.Search({ { D, 5 }, { WALL, 6 } })
    Has(w.Steps(), "buy 3 up to 3g 26s (2 more at this price, confirmed ", "two more than it buys")
    w.Search({ { D, 2 }, { WALL, 6 } })
    H.eq(w.Amount(), "0/2", "cut to two")
    Has(w.Steps(), "buy 2 up to 3g 26s (confirmed ", "and nothing else at this price")
    -- no flip, then one alone: a flip again
    w = World({ gold = 100000, alone = true })
    w.FM.AcceptPick(KEY)
    w.Search({ { A, 1 }, { C, 1 }, { WALL, 6 } })
    H.eq(w.Amount(), "0/2", "two")
    w.gold = 50000
    w.Search(THREE)
    H.same({ w.Amount(), (w.Need()) }, { "0/2", 0 }, "gold for one of three: no flip")
    w.Search({ { A, 1 }, { WALL, 6 } })
    H.same({ w.Amount(), (w.Need()), w.Pick().invest }, { "0/1", 1, (A + C) / 2 }, "one left, and the gold for it")
    HasNot(w.Steps(), "No flip now", "it buys that one")
    H.eq(w.FM.PickExpected(w.Pick()) > 0, true, "with its Expected")
    -- one left at its price and two a little dearer: judged at once, not at the next search
    for _, accept in ipairs({ false, true }) do
        w = World()
        if accept then w.FM.AcceptPick(KEY) end
        w.Search(THREE)
        w.Search({ { A, 1 }, { 33000, 2 }, { WALL, 6 } })
        H.same({ w.Amount(), w.Pick().mainTop, w.Pick().invest }, { "0/3", 33000, A + 66000 }, "all three, up to 3g 30s")
    end
end)

H.test("flip more: nothing jumps while the AH does not change (FRV-1124)", function()
    for _, accept in ipairs({ false, true }) do
        local what = accept and "accepted" or "in the plan"
        local w = World()
        if accept then w.FM.AcceptPick(KEY) end
        w.Search(THREE)
        local replans, pick = w.replans, w.Pick()
        for _ = 1, 3 do w.Search(THREE) end
        H.same({ w.Amount(), w.replans, w.Pick() == pick }, { "0/3", replans, true }, what .. ": the same pick, not made again")
        w.FM.FlipsJudged()
        H.same({ w.Amount(), w.replans }, { "0/3", replans }, what .. ": nor at a pass's end")
    end
    -- a listing just under its list price that earns no margin is none it buys
    local w = World()
    w.Search({ { D, 1 }, { 43000, 1 }, { WALL, 6 } })
    H.same({ w.Amount(), (w.Need()) }, { "0/1", 1 }, "one at 4g 30s: still the one flip")
end)

H.test("flip more: more cheap units than one listing sells are the market, no flip (FRV-1124)", function()
    local w = World()
    w.Search({ { D, 8 }, { WALL, 6 } })
    H.same({ w.Amount(), (w.Need()) }, { "0/1", 0 }, "8 there, one listing sells 6")
    Has(w.Steps(), "No flip now: 7 more listed under its price of 4g 40s", "it says so")
    w.Search({ { D, 6 }, { WALL, 6 } })
    H.eq(w.Amount(), "0/6", "6 fit")
end)

H.test("flip more: a purchase on its way waits, and units bought after the answer are not counted twice (FRV-1124)", function()
    local w = World()
    local FM, flight = w.FM, 1
    FM.AcceptPick(KEY)
    FM.SnipeInFlight = function(key) return key == KEY and flight or 0 end
    w.Search(THREE)
    H.eq(w.Amount(), "0/1", "the sniper buys one now: the next answer judges")
    flight = 0
    w.Buy(1)
    FM.FlipSearched(KEY)
    H.eq(w.Amount(), "1/1", "the old answer still shows the one you bought")
    w.Search({ { A, 1 }, { C, 1 }, { WALL, 6 } })
    H.eq(w.Amount(), "1/3", "the next one tells")
end)

H.test("flip more: a purchase of the answer's own second waits a second, then it is judged (FRV-1124)", function()
    local w = World()
    local FM, env = w.FM, w.env
    FM.AcceptPick(KEY)
    -- the unit is bought and the answer that shows the two others comes in the same second
    local mark = FM.PickMark(KEY)
    w.buys[1] = { key = KEY, t = env.clock + 5, n = 1 }
    env.clock = env.clock + 5
    FM.PickBought(KEY, mark)
    w.item = { A, C, WALL, WALL, WALL, WALL, WALL, WALL }
    env.C_AuctionHouse.SendSellSearchQuery({ itemID = 105, itemLevel = 0, itemSuffix = 0 })
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 105, itemLevel = 0, itemSuffix = 0 })
    H.eq(w.Amount(), "1/1", "not in that second")
    env.clock = env.clock + 1
    env.FlushTimers()
    H.same({ w.Amount(), (w.Need()) }, { "1/3", 2 }, "a second later")
end)

H.test("flip more: the sniper click says of a pick that is no flip now why it adds nothing (FRV-1124)", function()
    local w = World({ gold = 50000, alone = true, sniper = true })
    local FM = w.FM
    local function Status() return select(4, FM.TableSnipeTargets(w.Pick())) end
    H.eq(FM.TableSnipeTargets(w.Pick())[1].units, 1, "as planned: one to snipe")
    w.Search(THREE)
    H.same({ FM.TableSnipeTargets(w.Pick()), Status() }, { nil, "noflip" }, "nothing to snipe, and why: not that it was bought")
    w.gold = 490000
    w.Search(THREE)
    w.Buy(3)
    H.eq(Status(), "bought", "all bought")
end)

H.test("flip more: the sniper buys the new units of a pick you sniped too, at the price you sniped it at (FRV-1124)", function()
    for _, back in ipairs({ false, true }) do
        local what = back and "given back to the plan" or "accepted"
        local w = World({ sniper = true })
        local FM, env = w.FM, w.env
        local function Sniped()
            local saved = FM.SnipeSaved(KEY)
            return { FM.IsSniped(KEY), saved.n - (saved.got or 0), FM.SnipeTrace(KEY) and FM.SnipeTrace(KEY)[1].left }
        end
        FM.SnipeFromPlan("Sword", { { key = KEY, price = D, units = 1 } }, KEY, "add", { pick = KEY, at = FM.trade.pickAt })
        FM.AcceptPick(KEY)
        if back then H.same({ FM.UnfreezePick(KEY) }, { true }, "unfrozen") end
        H.same(Sniped(), { true, 1, 1 }, what .. ": one to buy")
        env.printed = {}
        w.Search(THREE)
        H.eq(w.Amount(), "0/3", what .. ": the pick")
        H.same(Sniped(), { true, 3, 3 }, what .. ": three to buy")
        H.eq(FM.SnipePriceText(KEY), FM.FormatMoney(D), what .. ": at the same price")
        Has(table.concat(env.printed, " "), "3 left (was 1), an AH search shows more of it", what .. ": the chat says so")
        w.Search(THREE)
        H.same(Sniped(), { true, 3, 3 }, what .. ": once")
        w.Search({ { A, 1 }, { C, 1 }, { WALL, 6 } })
        H.same(Sniped(), { true, 2, 2 }, what .. ": two left")
    end
    -- one you did not snipe is not put in its list; no flip any more: it buys nothing
    local w = World({ sniper = true })
    w.Search(THREE)
    H.eq(w.FM.IsSniped(KEY), false, "not in the sniper")
    w = World({ sniper = true, gold = 50000, alone = true })
    w.FM.SnipeFromPlan("Sword", { { key = KEY, price = D, units = 1 } }, KEY, "add", { pick = KEY, at = w.FM.trade.pickAt })
    w.Search(THREE)
    H.eq(w.FM.IsSniped(KEY), false, "with gold for one of three it leaves the sniper")
end)

H.test("flip more: an answer that comes while a plan is made is judged at its end (FRV-1124)", function()
    local w = World()
    local FM, env = w.FM, w.env
    FM.AcceptPick(KEY)
    local answered, compute, shown = false, FM.ComputePicks, FM.trade
    FM.BuildSources = function() return setmetatable({}, { __index = function() return {} end }) end -- the pass's rows are this world's
    FM.ComputePicks = function(out, ctx, fn)
        out.flips, out.crafts, ctx.view = { w.flip }, { w.craft }, w.view
        return compute(out, ctx, function(...)
            if not answered then
                answered = true
                w.item = { A, C, D, WALL, WALL, WALL, WALL, WALL, WALL }
                env.C_AuctionHouse.SendSellSearchQuery({ itemID = 105, itemLevel = 0, itemSuffix = 0 })
                env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 105, itemLevel = 0, itemSuffix = 0 })
                H.eq(FM.TradeBusy(), true, "a plan is being made")
            end
            fn(...)
        end)
    end
    FM.RequestPass("inputs")
    env.FlushTimers()
    H.same({ answered, FM.trade ~= shown }, { true, true }, "the answer came, the new plan is shown")
    IsThree(w, "at its end")
end)

H.test("flip more: a partial answer that knows every listing under its price counts, another one does not (FRV-1124)", function()
    local w = World()
    w.Search({ { A, 1 }, { C, 1 }, { D, 1 } }, true)
    H.eq(w.Amount(), "0/1", "it ends at 3g 26s 96c: more can come")
    w.Search(THREE, true)
    H.eq(w.Amount(), "0/3", "it goes on to 6g 26s 96c")
end)

H.test("flip more: a Buy-out takes them too, up to two listings' worth (FRV-1124)", function()
    -- the market itself is at 2g of 4g: no wall under it, 1.4 times as many
    local st = { u72 = 40000, buyers = 37, listed72 = 20, swing = 0.2, fresh = true }
    local w = World({ planned = { { 20000, 3 } }, kind = "buyout", st = st })
    H.same({ w.Amount(), w.Pick().listAt }, { "0/3", 38000 }, "all three there, listed at the Dip's target")
    w.Search({ { 20000, 5 } })
    H.eq(w.Amount(), "0/5", "five")
    w.Search({ { 20000, 12 } })
    H.eq(w.Amount(), "0/12", "two listings' worth")
    w.Search({ { 20000, 13 } })
    H.eq(w.Amount(), "0/12", "never more")
end)
