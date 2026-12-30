-- ForeverFreeMarket trade/calc/, scan/Search.lua, trade/picks/: the Flip tab and Picks judge a flip on the same AH
-- search (FRV-390), and searches that find nothing count (FRV-391). Rules:
--   * a Flip row is judged on the listings of the newest full AH search of its item that is newer than the snapshot
--     (FM.live), as a Flip pick is: no flip left, no row (Picks' "Not in the picks" says why: "its cheap listings are
--     gone: the AH search at HH:MM shows ..."); a smaller flip left, the row shows it; the whole buy there, the row is
--     fresh by the search's time; no newer search, the row is the snapshot's (old after FLIP.STALE)
--   * units you bought since the snapshot are no "gone": "you bought N since the scan"
--   * the Flip tab follows a search at once (FM.FlipFollowSearch), also one answered while a pass runs
--   * an empty answer is an empty live entry: a commodity's full one (as before), an item's full one when the search is
--     a sell search of its bare item ID, or an item search with no level range of an item key a browse search listed;
--     never one of an "of the ..." variant
--   * a complete browse search whose term is an item's whole name (any case, Blizzard's quotes too), with no level range,
--     category or filter other than the qualities (and the item's among them), that lacks a flip's item: none listed;
--     a part of a name or a narrowed search proves nothing
--   * a browse row's cheapest listing (FM.liveMin) ends a flip whose "up to" price it is above; it never confirms one
--   * at the AH the flip check searches an item sold per auction by its own key, whose empty answer proves nothing, then
--     with the sell search
-- The AH is the shared test AH (lib/test_ah.lua); what the real one answers is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "scan/Search.lua", "scan/SearchQueue.lua", "trade/sources/", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua",
    "trade/picks/" }
local B = F.Base36
local NOW_MINUTES = 400000
local KEY = "700"
local SNAPSHOT_AGE = 120

-- Four deep scan records, 6h apart, 27 bought in each: 108 buyers a day at 1g
local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3], f[9], f[10], f[11], f[22] = B(10000), B(50), B(360), B(27), B(3), B(27)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A snapshot's fingerprints of a ladder: one auction of others per level ("owner:count:buyout:band", base 36)
local function Fp(ladder)
    local parts = {}
    for i, level in ipairs(ladder) do parts[i] = ":" .. B(level[2]) .. ":" .. B(level[1] * level[2]) .. ":1" end
    return table.concat(parts, ",")
end

-- 2 at 40s and 3 at 60s under 55 at 1g, the usual price 1g: an Underpriced flip of 5 up to 60s
local LADDER = { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }

local function Item(name, stack, more)
    local item = { name = name, stack = stack, vendor = 10, class = 7 }
    for k, v in pairs(more or {}) do item[k] = v end
    return item
end

-- The AddOn at an AH that lists nothing, with a snapshot of item 700 taken snapshotAge seconds ago (2 minutes by default).
-- items: those of the test AH, else three commodities
local function Setup(snapshotAge, items)
    local w = AH.With(FILES, { money = 1000000, frame = 0.1, wholeSeconds = true, items = items
        or AH.Goods({ [700] = "Mithril Bar", [701] = "Mithril Casing", [12359] = "Mithril Bar Mold" }) })
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    H.AutoRefresh(FM, true) -- Auto-refresh on
    FM.FilterSet("picks").noDip = false
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.C_Item.GetItemQualityByID = function() return 1 end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return true end
    env.bought = 0
    FM.BoughtSince = function(key) return key == KEY and env.bought or 0 end
    -- the signals of the rule's own tests: a usual price of 1g, 108 buyers a day, a steady market
    FM.FlipSignals = function()
        return { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true }
    end
    FM.R().items[KEY] = { d = Records() }
    FM.R().last = { t = FM.Now() - (snapshotAge or SNAPSHOT_AGE), fp = { [KEY] = Fp(LADDER) } }
    FM.Hash = function() return "abcd" end
    FM.IsOwnChar = function() return false end
    FM.KeepDepth, FM.FeedAuctionatorItem = function() end, function() end
    FM.dataVersion = FM.dataVersion or 0
    FM.SearchHook() -- (the AddOn sees every search that goes out)
    return FM, w, env
end

-- A pass that plans Picks again: the plan you ask for (FRV-455: with Auto-refresh on a pass plans by itself only after
-- new AH data, a search shows in the plan held)
local function Pass(FM, w)
    FM.RequestPass("inputs")
    H.eq(w.Until(function() return not FM.TradeBusy() end, 30), true, "(the pass ends)")
    H.eq(FM.trade.err, nil, "the pass ran through")
end

local function RowOf(FM)
    for _, row in ipairs(FM.trade.flips or {}) do
        if row.key == KEY then return row end
    end
    return nil
end

local function PickOf(FM)
    for _, pick in ipairs(FM.trade.picks or {}) do
        if pick.key == KEY then return pick end
    end
    return nil
end

-- The AH lists these price levels of others of item 700 (own: and so many of yours) and answers a search of it, up to the
-- moment the AddOn has read its rows; returns when the search went out, which is the answer's time
local function Search(w, ladder, own)
    local FM = w.FM
    local before, sent = FM.live[KEY], #w.Calls("SendSearchQuery") + 1
    w.List(700, ladder)
    if own then w.MyAuction(700, 9000, own) end
    H.eq(w.Search(700), true, "(the search is answered)")
    H.eq(w.Until(function() return FM.live[KEY] ~= before end, 5), true, "(its rows are read)")
    return math.floor(w.Calls("SendSearchQuery")[sent].at)
end

-- A long time in which nothing happens: longer frames
local function Wait(w, seconds)
    local frame = w.o.frame
    w.o.frame = 1
    w.Run(seconds)
    w.o.frame = frame
end

-- The answer to a browse search is there: its event
local function Browsed(w, event)
    event = event or "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"
    local before = w.fired[event] or 0
    H.eq(w.Until(function() return (w.fired[event] or 0) > before end, 10), true, "(" .. event .. " comes)")
end

-- A browse search is answered; returns when it went out
local function Browse(w, query)
    w.Settle()
    w.env.C_AuctionHouse.SendBrowseQuery(query)
    local at = w.FM.Now()
    Browsed(w)
    return at
end

local function Query(term, extra)
    local q = { searchString = term, sorts = {}, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {} }
    for k, v in pairs(extra or {}) do q[k] = v end
    return q
end

local function Clock(t) return os.date("%H:%M", t) end

H.test("flip tab: without a newer search the row is the snapshot's, old after 15 minutes", function()
    local FM, w = Setup()
    Pass(FM, w)
    local row = RowOf(FM)
    H.eq(row and row.kind, "under", "an Underpriced flip")
    H.same({ row.units, row.top, row.t, row.live }, { 5, 6000, FM.R().last.t, nil }, "5 up to 60s, from the snapshot")
    -- a search older than the snapshot counts for nothing
    Search(w, { { 10000, 55 } })
    H.eq(RowOf(FM), nil, "(a newer search counts)")
    w.Run(60)
    FM.R().last = { t = FM.Now(), fp = { [KEY] = Fp(LADDER) } }
    Pass(FM, w)
    H.eq(RowOf(FM) and RowOf(FM).units, 5, "an older search: the snapshot's row")
    Wait(w, 15 * 60)
    H.eq((FM.FlipStale(RowOf(FM))), true, "15 minutes later: old")
end)

-- FRV-781, review round 1 of PR 305: units you hold of a flip this plan's gold cannot pay for wait by Picks' own rule,
-- which wants a price on all 7 days. The flip's usual price may be the 72h median, which counts no days: that takes the
-- week's days from no row
H.test("flip rows: units you hold wait with a price on all 7 days, whichever usual price is the lower (FRV-781)", function()
    for _, case in ipairs({
        -- the 7 days' price, its days, whether the 5 held wait, the days the tooltip names
        { "the 72h median is lower, 7 days", 10200, 7, true, nil },
        { "the 72h median is lower, 4 days", 10200, 4, false, nil },
        { "the 7 days' price is lower, 7 days", 9900, 7, true, 7 },
        { "the 7 days' price is lower, 6 days", 9900, 6, false, 6 },
        { "the 72h median alone, under 3 days", nil, nil, false, nil },
    }) do
        local FM, w = Setup()
        -- 2 at 70s under 40 at 99s, the usual price 1g: an Underpriced flip of the 2 for 1g 40s; the plan has 1g
        FM.R().last.fp[KEY] = Fp({ { 7000, 2 }, { 9900, 40 } })
        FM.FlipSignals = function()
            return { u72 = 10000, u7d = case[2], u7dDays = case[3], buyers = 108, listed72 = 42, swing = 0.2, fresh = true }
        end
        FM.Owned = function(key)
            if key == KEY then return 5, 5, 5, 5 end
            return 0, 0, 0, 0
        end
        w.money = 10000
        Pass(FM, w)
        local row, pick = RowOf(FM), PickOf(FM)
        H.same({ row and row.kind, row and row.cost, row and row.usualDays }, { "under", 14000, case[5] }, case[1] .. ": the row")
        H.eq(pick and FM.PickKind(pick) == "swait" or false, case[4], case[1] .. ": Stock, wait, not "
            .. tostring(pick and FM.PickKind(pick) or FM.trade.pickWhy and FM.trade.pickWhy[KEY]))
    end
end)

-- FRV-673: with Auto-refresh off a newer snapshot makes no pass, so the rows stay of the one before until Refresh
H.test("flip tab: a search after a newer snapshot no pass has read still judges its item (FRV-673)", function()
    for _, case in ipairs({
        -- the newer snapshot's listings, the search's, the units and price limit the row shows then (nil: no row)
        { "the units still there", LADDER, LADDER, 5, 6000 },
        { "only the 2 cheapest left", LADDER, { { 4000, 2 }, { 10000, 55 } }, 2, 4000 },
        { "none left", LADDER, { { 10000, 55 } } },
        { "none listed in the snapshot either", nil, {} },
        { "not in the snapshot, relisted dear", nil, { { 10000, 55 } } },
    }) do
        local what, listed, found, units, top = case[1], case[2], case[3], case[4], case[5]
        for _, auto in ipairs({ false, true }) do
            local FM, w = Setup()
            Pass(FM, w)
            H.AutoRefresh(FM, auto)
            Wait(w, 3600)
            FM.R().last = { t = FM.Now(), fp = { [KEY] = listed and Fp(listed) or nil } }
            Wait(w, 60)
            Search(w, found)
            local row = RowOf(FM)
            H.same({ row and row.units, row and row.top }, { units, top }, what .. ": the row")
            H.eq(FM.trade.flipGoneWhy and FM.trade.flipGoneWhy[KEY] ~= nil or false, units == nil, what .. ": its reason when gone")
        end
    end
end)

H.test("flip tab: a newer search without the cheap units takes the row away at once, Picks says the same", function()
    local FM, w = Setup()
    Pass(FM, w)
    H.eq(PickOf(FM) and PickOf(FM).kind, "flip", "a Flip pick of it")
    w.Run(30)
    local at = Search(w, { { 10000, 55 } })
    local why = "its cheap listings are gone: the AH search at " .. Clock(at) .. " shows none that earn the margin"
    H.eq(RowOf(FM), nil, "the row is gone from the tab at once")
    H.eq(FM.trade.flipGoneWhy[KEY], why, "with its reason")
    -- the plan and the next pass judge it the same
    Pass(FM, w)
    H.eq(RowOf(FM), nil, "the next pass: no row")
    H.eq(PickOf(FM), nil, "no Flip pick")
    H.eq(FM.trade.pickWhy[KEY], why, "Picks' reason is the Flip tab's")
end)

H.test("flip tab: a search with fewer cheap units shows the smaller flip, by the search's time", function()
    local FM, w = Setup()
    Pass(FM, w)
    w.Run(30)
    local at = Search(w, { { 4000, 2 }, { 10000, 55 } })
    local row = RowOf(FM)
    H.same({ row and row.units, row and row.top }, { 2, 4000 }, "only the 2 at 40s")
    H.same({ row.t, row.live, row.qty, row.own }, { at, at, 57, 0 }, "its prices and On AH from the search")
    H.eq(row.sold12 ~= nil, true, "its sales kept")
    Pass(FM, w)
    local pick = PickOf(FM)
    H.eq(pick and pick.kind, "flip", "still a Flip pick")
    H.same({ pick.buys[1].ah, pick.mainTop }, { 2, 4000 }, "Picks buys the same 2 at 40s")
    H.eq(RowOf(FM).units, 2, "the pass makes the same row")
end)

H.test("flip tab: a search that still shows the whole buy makes an old row fresh", function()
    local FM, w = Setup(3600)
    Pass(FM, w)
    H.eq((FM.FlipStale(RowOf(FM))), true, "an hour old: old")
    local at = Search(w, LADDER)
    local row = RowOf(FM)
    H.same({ row.units, row.t, row.live }, { 5, at, at }, "the same flip, from the search")
    H.eq((FM.FlipStale(row)), false, "fresh")
end)

H.test("flip tab: an empty answer is none listed, only yours too; units you bought are no gone", function()
    local FM, w = Setup()
    Pass(FM, w)
    w.Run(30)
    local at = Search(w, {})
    H.eq(RowOf(FM), nil, "nothing listed: no row")
    H.eq(FM.trade.flipGoneWhy[KEY], "its listings are gone: the AH search at " .. Clock(at) .. " shows none listed",
        "the reason")
    FM, w = Setup()
    Pass(FM, w)
    at = Search(w, {}, 3)
    H.eq(FM.trade.flipGoneWhy[KEY], "its listings are gone: the AH search at " .. Clock(at) .. " shows only yours listed",
        "only your own left")
    FM, w = Setup()
    Pass(FM, w)
    w.env.bought = 5
    Search(w, { { 10000, 55 } })
    H.eq(RowOf(FM), nil, "no row")
    H.eq(FM.trade.flipGoneWhy[KEY], "you bought 5 since the scan: list them once they are in your bags", "your own purchase")
    Pass(FM, w)
    H.eq(FM.trade.pickWhy[KEY], "you bought 5 since the scan: list them once they are in your bags", "Picks says the same")
end)

H.test("flip tab: a search answered while a pass runs is judged once it is done", function()
    local FM, w = Setup()
    Pass(FM, w)
    -- the search is answered after the pass made its rows and before it is done
    local answered, compute = false, FM.ComputePicks
    FM.ComputePicks = function(out, ctx, fn)
        return compute(out, ctx, function(...)
            local args, n = { ... }, select("#", ...)
            w.List(700, { { 10000, 55 } })
            w.env.C_AuctionHouse.SendSearchQuery(w.env.C_AuctionHouse.MakeItemKey(700))
            w.env.C_Timer.After(2, function()
                answered = FM.live[KEY] ~= nil and FM.TradeBusy()
                fn(unpack(args, 1, n))
            end)
        end)
    end
    FM.RequestPass("scan")
    H.eq(w.Until(function() return not FM.TradeBusy() end, 30), true, "(the pass ends)")
    H.eq(answered, true, "(answered while it ran)")
    H.eq(RowOf(FM), nil, "no row after the pass")
    H.eq(FM.trade.flipGoneWhy[KEY] ~= nil, true, "with its reason")
end)

---------------------------------------------------------------- browse searches (FRV-391)

H.test("flip tab: a browse row's cheapest listing above the flip's price ends it, at or under it never confirms it", function()
    local FM, w = Setup(3600)
    Pass(FM, w)
    w.List(700, { { 6000, 58 } })
    Browse(w, Query("Mithril"))
    local row = RowOf(FM)
    H.eq(row and row.units, 5, "at the flip's 60s: the row stays")
    H.same({ row.t, row.live }, { FM.R().last.t, nil }, "never confirmed: still the snapshot's")
    w.Run(30)
    w.List(700, { { 6001, 55 } })
    local at = Browse(w, Query("Mithril"))
    H.eq(RowOf(FM), nil, "the cheapest above 60s: gone")
    H.eq(FM.trade.flipGoneWhy[KEY], "its cheap listings are gone: the AH search at " .. Clock(at)
        .. " shows none at or under " .. FM.FormatMoney(6000), "the reason")
    H.same(FM.liveMin[KEY], { t = at, min = 6001, qty = 55 }, "kept")
    -- a full search after it knows the whole ladder: the browse row counts for nothing
    w.Run(30)
    Search(w, LADDER)
    H.eq(RowOf(FM) and RowOf(FM).units, 5, "the full search shows the flip again")
end)

H.test("flip picks: a browse row above a pick's price makes it gone, one at its price leaves it unconfirmed", function()
    local FM, w = Setup()
    Pass(FM, w)
    local pick = PickOf(FM)
    H.same({ pick and pick.kind, FM.FlipLiveState(pick) }, { "flip", nil }, "a Flip pick, not confirmed")
    w.List(700, { { 5000, 58 } })
    Browse(w, Query("Mithril"))
    H.eq(FM.FlipLiveState(pick), nil, "under its price: no answer")
    w.Run(30)
    w.List(700, { { 7000, 55 } })
    local at = Browse(w, Query("Mithril"))
    H.eq(FM.FlipLiveState(pick), "gone", "above its price: gone")
    w.env.bought = 5
    H.eq(FM.FlipLiveState(pick), nil, "you bought them: not gone")
    w.env.bought = 0
    Pass(FM, w)
    H.eq(PickOf(FM), nil, "the next plan: no pick")
    H.eq(FM.trade.pickWhy[KEY], "its cheap listings are gone: the AH search at " .. Clock(at)
        .. " shows none at or under " .. FM.FormatMoney(6000), "the reason")
end)

H.test("browse: an exact name search without a flip's item is none listed, its row and pick go", function()
    local FM, w = Setup()
    Pass(FM, w)
    w.Run(30)
    w.List(12359, { { 900, 20 } })
    local at = Browse(w, Query("mithril BAR"))
    H.eq(#w.env.C_AuctionHouse.GetBrowseResults(), 1, "(another item's row)")
    H.same(FM.live[KEY] and FM.live[KEY].ladder, {}, "an empty live entry")
    H.eq(RowOf(FM), nil, "the row goes")
    H.eq(FM.trade.flipGoneWhy[KEY], "its listings are gone: the AH search at " .. Clock(at) .. " shows none listed",
        "the reason")
end)

H.test("browse: a part of the name, a level range, a category, a narrowing filter or another quality prove nothing", function()
    local cases = {
        { "a part of the name", Query("Mithril") },
        { "a level range", Query("Mithril Bar", { minLevel = 10 }) },
        { "a category", Query("Mithril Bar", { itemClassFilters = { { classID = 7 } } }) },
        { "usable only", Query("Mithril Bar", { filters = { 2 } }) },
        { "another quality only", Query("Mithril Bar", { filters = { 8 } }) },
    }
    for _, case in ipairs(cases) do
        local FM, w = Setup()
        Pass(FM, w)
        Browse(w, case[2])
        H.eq(FM.live[KEY], nil, case[1] .. ": nothing recorded")
        H.eq(RowOf(FM) ~= nil, true, case[1] .. ": the row stays")
    end
    -- the item's own quality among the filters, an exact match filter and Blizzard's quotes do count
    local FM, w = Setup()
    Pass(FM, w)
    Browse(w, Query('"Mithril Bar"', { filters = { 5, 7, 8 } }))
    H.same(FM.live[KEY] and FM.live[KEY].ladder, {}, "the common quality, exact, quoted: none listed")
end)

H.test("browse: only a complete answer counts, once per query; the item among the rows is no absence", function()
    local FM, w = Setup()
    Pass(FM, w)
    local ah = w.env.C_AuctionHouse
    w.o.batch.browse = 1
    w.List(12359, { { 900, 20 } })
    w.List(700, { { 4000, 60 } })
    Browse(w, Query("Mithril Bar"))
    H.same({ #ah.GetBrowseResults(), ah.HasFullBrowseResults() }, { 1, false }, "(the other item's row alone)")
    H.eq(FM.live[KEY], nil, "not complete yet: nothing")
    -- the rest comes and holds the item
    w.Settle()
    ah.RequestMoreBrowseResults()
    Browsed(w, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    H.eq(ah.HasFullBrowseResults(), true, "(complete)")
    H.eq(FM.live[KEY], nil, "the item is listed: no absence")
    H.eq(RowOf(FM) ~= nil, true, "the row stays")
    -- a search of favorites answers by no name
    w.o.batch.browse = nil
    w.List(700, {})
    w.Settle()
    ah.SendBrowseQuery(Query("Mithril Bar"))
    ah.SearchForFavorites({})
    Browsed(w)
    H.eq(ah.HasFullBrowseResults(), true, "(complete, without the item)")
    H.eq(FM.live[KEY], nil, "favorites: nothing")
end)

---------------------------------------------------------------- empty item answers (FRV-391)

-- The answer to an item search is there and its rows are read
local function ItemAnswer(w)
    local before = w.fired.ITEM_SEARCH_RESULTS_UPDATED or 0
    H.eq(w.Until(function() return (w.fired.ITEM_SEARCH_RESULTS_UPDATED or 0) > before end, 15), true, "(answered)")
    w.Run(0.7)
    w.Settle()
end

H.test("item search: an empty full answer counts after a sell search of its item ID or for a key a browse listed", function()
    local FM, w = Setup(nil, { [700] = Item("Mithril Bar", 1), [701] = Item("Mithril Casing", 1),
        [702] = Item("Test Blade", 1, { variants = { [1200] = { name = "Test Blade of the Bear", bonus = 6661 } } }),
        [703] = Item("Test Shield", 1, { gear = true, level = 45, class = 4 }),
        [704] = Item("Test Helm", 1, { gear = true, level = 30, class = 4 }) })
    local ah = w.env.C_AuctionHouse
    -- a search by some other call: its empty answer is left alone
    ah.SendSearchQuery(ah.MakeItemKey(700), {}, false)
    ItemAnswer(w)
    H.eq(FM.live[KEY], nil, "no sell search: nothing")
    -- the sell search of its bare item ID (the Sell tab, the Upgrades buy window, the flip check)
    w.List(700, { { 5000, 1 } })
    w.o.batch.item = 0 -- (an answer without its rows yet)
    ah.SendSellSearchQuery(ah.MakeItemKey(700), {}, true)
    ItemAnswer(w)
    H.eq(FM.live[KEY], nil, "a partial answer: nothing")
    w.o.batch.item = nil
    w.List(700, {})
    ah.SendSellSearchQuery(ah.MakeItemKey(700), {}, true)
    ItemAnswer(w)
    H.same({ FM.live[KEY] and FM.live[KEY].ladder, FM.live[KEY] and FM.live[KEY].qty }, { {}, 0 }, "an empty live entry")
    -- 10 s later the sell search is no longer the answer's
    w.nextLate.search = 11
    ah.SendSellSearchQuery(ah.MakeItemKey(701), {}, true)
    ItemAnswer(w)
    H.eq(FM.live["701"], nil, "an answer 11 s later: nothing")
    -- an "of the ..." variant's key tells nothing of the item (its sell search is never answered)
    w.nextLost.search = true
    ah.SendSellSearchQuery(ah.MakeItemKey(702), {}, true)
    w.Settle()
    ah.SendSearchQuery(ah.MakeItemKey(702, 0, 1200), {}, false)
    ItemAnswer(w)
    H.eq(w.env.clock - w.Calls("SendSellSearchQuery")[4].at < 10, true, "(within its 10 s)")
    H.eq(FM.live["702"], nil, "a variant: nothing")
    -- the key of a browse row, searched with no level range (Blizzard's Buy page searches it, Auctionator's buy view too)
    local key703 = ah.MakeItemKey(703, 45)
    ah.SendSearchQuery(key703, {}, false, 0, 0)
    ItemAnswer(w)
    H.eq(FM.live["703"], nil, "a key no browse listed: nothing")
    w.List(703, { { 50000, 1 } })
    Browse(w, Query("Test"))
    w.List(703, {})
    w.Run(11)
    w.Fire("ITEM_SEARCH_RESULTS_UPDATED", key703) -- (by hand: an event that belongs to no search)
    w.Run(0.7)
    H.eq(FM.live["703"], nil, "a browse row's key no item search asked for: nothing")
    ah.SendSearchQuery(key703, {}, false, 0, 0)
    ItemAnswer(w)
    H.same(FM.live["703"] and FM.live["703"].ladder, {}, "a browse row's key: none listed")
    -- review round 1 of PR 158: Blizzard's Buy page sends the search bar's saved level range; an answer of such a search
    -- may leave the item out
    local key704 = ah.MakeItemKey(704, 30)
    w.List(704, { { 50000, 1 } })
    Browse(w, Query("Test"))
    w.List(704, {})
    w.Settle()
    ah.SendSearchQuery(key704, {}, false, 50, 60)
    ItemAnswer(w)
    H.eq(FM.live["704"], nil, "searched with a level range: nothing")
    ah.RefreshItemSearchResults(key704, 0, 60)
    ItemAnswer(w)
    H.eq(FM.live["704"], nil, "refreshed with a level range: nothing")
    ah.RefreshItemSearchResults(key704)
    ItemAnswer(w)
    H.same(FM.live["704"] and FM.live["704"].ladder, {}, "refreshed with none: none listed")
end)

H.test("flip check: an item sold per auction is searched with the sell search, a commodity as before", function()
    local FM, w = Setup(nil, { [700] = Item("Mithril Bar", 1), [701] = Item("Mithril Casing", 20), [702] = Item("Test Sack", 1),
        [703] = Item("Test Herb", 20) })
    w.List(701, { { 5000, 5 } })
    w.List(703, { { 5000, 5 } })
    FM.ahOpen = true
    FM.TableShown = function() return true end
    local function Pick(key)
        return { key = key, kind = "flip", seenAt = FM.Now() - SNAPSHOT_AGE, mainTop = 6000, listUnits = 5, held = 0,
            expected = 1000 }
    end
    local function Sent()
        local sent = {}
        for _, call in ipairs(w.calls) do
            local how = call.name == "SendSellSearchQuery" and "sell " or call.name == "SendSearchQuery" and "search "
            if how then sent[#sent + 1] = how .. call.args[1].itemID end
        end
        return sent
    end
    local function Read(key) H.eq(w.Until(function() return FM.live[key] ~= nil end, 10), true, "(" .. key .. " is answered)") end
    FM.trade = { picks = { Pick(KEY) } }
    FM.ItemStacks = function() return false end
    H.eq(FM.FlipCheckTick(), KEY, "searched")
    -- its own key finds nothing, which proves nothing; the sell search's empty answer is none listed
    Read(KEY)
    H.same(Sent(), { "search 700", "sell 700" }, "the sell search")
    H.same(FM.live[KEY] and FM.live[KEY].ladder, {}, "none listed")
    -- a commodity's flip pick: the item search, as the sniper's
    FM.trade = { picks = { Pick("701") } }
    FM.ItemStacks = function() return true end
    w.Run(10)
    H.eq(FM.FlipCheckTick(), "701", "searched")
    Read("701")
    w.Run(4)
    H.same(Sent(), { "search 700", "sell 700", "search 701" }, "a commodity: the item search")
    -- one the client tells nothing of waits for its data (FRV-726): the wrong search's empty answer would end its flip
    FM.trade = { picks = { Pick("702"), Pick("703") } }
    FM.ItemStacks = function(key) if key == "703" then return true end return nil end
    w.unnamed = true -- (the client has loaded nothing of the item yet)
    w.Run(10)
    H.eq(FM.FlipCheckTick(), "702", "asked")
    H.same({ FM.SearchRequestState("702", "flips"), #Sent() }, { "loading", 3 }, "nothing sent yet")
    w.Run(1)
    H.eq(#Sent(), 3, "nor a second later")
    FM.ItemStacks = function(key) return key == "703" end
    w.unnamed = nil
    H.eq(w.Until(function() return #Sent() > 3 end, 0.5), true, "searched once the client tells what it is")
    H.eq(FM.FlipCheckTick(), nil, "one at a time")
    Read("702")
    H.same({ Sent()[4], Sent()[5] }, { "search 702", "sell 702" }, "as an item sold per auction")
    w.Run(1)
    H.eq(FM.FlipCheckTick(), "703", "then the next one")
    Read("703")
    w.Run(4)
    H.same({ Sent()[6], #Sent() }, { "search 703", 6 }, "with the search that fits it")
end)
