-- ForeverFreeMarket trade/Calc.lua, scan/Search.lua, trade/Picks.lua: the Flip tab and Picks judge a flip on the same AH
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
--   * at the AH the flip check searches an item sold per auction with the sell search
-- What the AH answers is the in-game test's job.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "scan/Search.lua", "scan/SearchQueue.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Week.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua",
    "trade/Picks.lua" }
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

-- The AddOn with a snapshot of item 700 taken snapshotAge seconds ago (2 minutes by default), and a pass on it
local function Setup(snapshotAge)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    H.AutoRefresh(FM, true) -- Auto-refresh on
    FM.FilterSet("picks").noDip = false
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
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
    FM.R().last = { t = env.clock - (snapshotAge or SNAPSHOT_AGE), fp = { [KEY] = Fp(LADDER) } }
    return FM, env
end

-- A pass that plans Picks again: the plan you ask for (FRV-455: with Auto-refresh on a pass plans by itself only after
-- new AH data, a search shows in the plan held)
local function Pass(FM, env)
    FM.RequestPass("inputs")
    env.FlushTimers()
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

-- A full search of item 700 as the capture hands it over: one auction of others per level, your own as "@"
local function Search(FM, ladder, own)
    local rows = {}
    for i, level in ipairs(ladder) do
        rows[i] = { aid = i, qty = level[2], buyout = level[1] * level[2], left = 3600, owner = "?" }
    end
    if own then rows[#rows + 1] = { aid = 99, qty = own, buyout = 9000 * own, left = 3600, owner = "@" } end
    FM.SearchLive(KEY, rows, true, "c")
end

local function Clock(t) return os.date("%H:%M", t) end

H.test("flip tab: without a newer search the row is the snapshot's, old after 15 minutes", function()
    local FM, env = Setup()
    Pass(FM, env)
    local row = RowOf(FM)
    H.eq(row and row.kind, "under", "an Underpriced flip")
    H.same({ row.units, row.top, row.t, row.live }, { 5, 6000, env.clock - SNAPSHOT_AGE, nil }, "5 up to 60s, from the snapshot")
    -- a search older than the snapshot counts for nothing
    FM.live[KEY] = { t = env.clock - SNAPSHOT_AGE - 60, ladder = { { 10000, 55 } }, qty = 55, own = 0 }
    Pass(FM, env)
    H.eq(RowOf(FM) and RowOf(FM).units, 5, "an older search: the snapshot's row")
    env.clock = env.clock + 15 * 60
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
        local FM, env = Setup()
        -- 2 at 70s under 40 at 99s, the usual price 1g: an Underpriced flip of the 2 for 1g 40s; the plan has 1g
        FM.R().last.fp[KEY] = Fp({ { 7000, 2 }, { 9900, 40 } })
        FM.FlipSignals = function()
            return { u72 = 10000, u7d = case[2], u7dDays = case[3], buyers = 108, listed72 = 42, swing = 0.2, fresh = true }
        end
        FM.Owned = function(key)
            if key == KEY then return 5, 5, 5, 5 end
            return 0, 0, 0, 0
        end
        env.GetMoney = function() return 10000 end
        Pass(FM, env)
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
            local FM, env = Setup()
            Pass(FM, env)
            H.AutoRefresh(FM, auto)
            env.clock = env.clock + 3600
            FM.R().last = { t = env.clock, fp = { [KEY] = listed and Fp(listed) or nil } }
            env.clock = env.clock + 60
            Search(FM, found)
            local row = RowOf(FM)
            H.same({ row and row.units, row and row.top }, { units, top }, what .. ": the row")
            H.eq(FM.trade.flipGoneWhy and FM.trade.flipGoneWhy[KEY] ~= nil or false, units == nil, what .. ": its reason when gone")
        end
    end
end)

H.test("flip tab: a newer search without the cheap units takes the row away at once, Picks says the same", function()
    local FM, env = Setup()
    Pass(FM, env)
    H.eq(PickOf(FM) and PickOf(FM).kind, "flip", "a Flip pick of it")
    env.clock = env.clock + 30
    Search(FM, { { 10000, 55 } })
    local why = "its cheap listings are gone: the AH search at " .. Clock(env.clock) .. " shows none that earn the margin"
    H.eq(RowOf(FM), nil, "the row is gone from the tab at once")
    H.eq(FM.trade.flipGoneWhy[KEY], why, "with its reason")
    -- the plan and the next pass judge it the same
    Pass(FM, env)
    H.eq(RowOf(FM), nil, "the next pass: no row")
    H.eq(PickOf(FM), nil, "no Flip pick")
    H.eq(FM.trade.pickWhy[KEY], why, "Picks' reason is the Flip tab's")
end)

H.test("flip tab: a search with fewer cheap units shows the smaller flip, by the search's time", function()
    local FM, env = Setup()
    Pass(FM, env)
    env.clock = env.clock + 30
    Search(FM, { { 4000, 2 }, { 10000, 55 } })
    local row = RowOf(FM)
    H.same({ row and row.units, row and row.top }, { 2, 4000 }, "only the 2 at 40s")
    H.same({ row.t, row.live, row.qty, row.own }, { env.clock, env.clock, 57, 0 }, "its prices and On AH from the search")
    H.eq(row.sold12 ~= nil, true, "its sales kept")
    Pass(FM, env)
    local pick = PickOf(FM)
    H.eq(pick and pick.kind, "flip", "still a Flip pick")
    H.same({ pick.buys[1].ah, pick.mainTop }, { 2, 4000 }, "Picks buys the same 2 at 40s")
    H.eq(RowOf(FM).units, 2, "the pass makes the same row")
end)

H.test("flip tab: a search that still shows the whole buy makes an old row fresh", function()
    local FM, env = Setup(3600)
    Pass(FM, env)
    H.eq((FM.FlipStale(RowOf(FM))), true, "an hour old: old")
    Search(FM, LADDER)
    local row = RowOf(FM)
    H.same({ row.units, row.t, row.live }, { 5, env.clock, env.clock }, "the same flip, from the search")
    H.eq((FM.FlipStale(row)), false, "fresh")
end)

H.test("flip tab: an empty answer is none listed, only yours too; units you bought are no gone", function()
    local FM, env = Setup()
    Pass(FM, env)
    env.clock = env.clock + 30
    Search(FM, {})
    H.eq(RowOf(FM), nil, "nothing listed: no row")
    H.eq(FM.trade.flipGoneWhy[KEY], "its listings are gone: the AH search at " .. Clock(env.clock) .. " shows none listed",
        "the reason")
    FM, env = Setup()
    Pass(FM, env)
    Search(FM, {}, 3)
    H.eq(FM.trade.flipGoneWhy[KEY], "its listings are gone: the AH search at " .. Clock(env.clock) .. " shows only yours listed",
        "only your own left")
    FM, env = Setup()
    Pass(FM, env)
    env.bought = 5
    Search(FM, { { 10000, 55 } })
    H.eq(RowOf(FM), nil, "no row")
    H.eq(FM.trade.flipGoneWhy[KEY], "you bought 5 since the scan: list them once they are in your bags", "your own purchase")
    Pass(FM, env)
    H.eq(FM.trade.pickWhy[KEY], "you bought 5 since the scan: list them once they are in your bags", "Picks says the same")
end)

H.test("flip tab: a search answered while a pass runs is judged once it is done", function()
    local FM, env = Setup()
    Pass(FM, env)
    FM.RequestPass("scan")
    env.clock = env.clock + 30
    Search(FM, { { 10000, 55 } })
    env.FlushTimers()
    H.eq(RowOf(FM), nil, "no row after the pass")
    H.eq(FM.trade.flipGoneWhy[KEY] ~= nil, true, "with its reason")
end)

---------------------------------------------------------------- browse searches (FRV-391)

local function BrowseRow(id, minPrice, qty, extra)
    local itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0 }
    for k, v in pairs(extra or {}) do itemKey[k] = v end
    return { itemKey = itemKey, minPrice = minPrice, totalQuantity = qty or 1, containsOwnerItem = false }
end

H.test("flip tab: a browse row's cheapest listing above the flip's price ends it, at or under it never confirms it", function()
    local FM, env = Setup(3600)
    Pass(FM, env)
    FM.SearchBrowse({ BrowseRow(700, 6000, 58) })
    local row = RowOf(FM)
    H.eq(row and row.units, 5, "at the flip's 60s: the row stays")
    H.same({ row.t, row.live }, { env.clock - 3600, nil }, "never confirmed: still the snapshot's")
    env.clock = env.clock + 30
    FM.SearchBrowse({ BrowseRow(700, 6001, 55) })
    H.eq(RowOf(FM), nil, "the cheapest above 60s: gone")
    H.eq(FM.trade.flipGoneWhy[KEY], "its cheap listings are gone: the AH search at " .. Clock(env.clock)
        .. " shows none at or under " .. FM.FormatMoney(6000), "the reason")
    H.same(FM.liveMin[KEY], { t = env.clock, min = 6001, qty = 55 }, "kept")
    -- a full search after it knows the whole ladder: the browse row counts for nothing
    env.clock = env.clock + 30
    Search(FM, LADDER)
    H.eq(RowOf(FM) and RowOf(FM).units, 5, "the full search shows the flip again")
end)

H.test("flip picks: a browse row above a pick's price makes it gone, one at its price leaves it unconfirmed", function()
    local FM, env = Setup()
    Pass(FM, env)
    local pick = PickOf(FM)
    H.eq(pick and pick.unconfirmed, true, "a Flip pick, not confirmed")
    FM.SearchBrowse({ BrowseRow(700, 5000, 58) })
    H.eq(FM.FlipLiveState(pick), nil, "under its price: no answer")
    env.clock = env.clock + 30
    FM.liveMin[KEY] = { t = env.clock, min = 7000, qty = 55 }
    H.eq(FM.FlipLiveState(pick), "gone", "above its price: gone")
    env.bought = 5
    H.eq(FM.FlipLiveState(pick), nil, "you bought them: not gone")
    env.bought = 0
    Pass(FM, env)
    H.eq(PickOf(FM), nil, "the next plan: no pick")
    H.eq(FM.trade.pickWhy[KEY], "its cheap listings are gone: the AH search at " .. Clock(env.clock)
        .. " shows none at or under " .. FM.FormatMoney(6000), "the reason")
end)

-- The AH as the capture sees it: browse answers, item answers, the calls hooked
local function AH(FM, env)
    local ah = { browse = {}, browseFull = true, items = 0, itemFull = true, sent = {} }
    env.C_AuctionHouse = {
        MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end,
        SendSellSearchQuery = function(itemKey) ah.sent[#ah.sent + 1] = "sell " .. itemKey.itemID end,
        SendSearchQuery = function(itemKey) ah.sent[#ah.sent + 1] = "search " .. itemKey.itemID end,
        RefreshItemSearchResults = function() end,
        SendBrowseQuery = function() end,
        SearchForFavorites = function() end,
        SearchForItemKeys = function() end,
        GetBrowseResults = function() return ah.browse end,
        HasFullBrowseResults = function() return ah.browseFull end,
        GetNumItemSearchResults = function() return ah.items end,
        GetItemSearchResultInfo = function() return nil end,
        HasFullItemSearchResults = function() return ah.itemFull end,
        IsThrottledMessageSystemReady = function() return true end,
    }
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemNameByID = function(id) return ({ [700] = "Mithril Bar", [701] = "Mithril Casing" })[id] end
    env.C_Item.GetItemQualityByID = function() return 1 end
    FM.SearchHook()
    return ah
end

local function Browse(env, ah, query, rows)
    env.C_AuctionHouse.SendBrowseQuery(query)
    ah.browse = rows or {}
    env.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end

local function Query(term, extra)
    local q = { searchString = term, sorts = {}, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {} }
    for k, v in pairs(extra or {}) do q[k] = v end
    return q
end

H.test("browse: an exact name search without a flip's item is none listed, its row and pick go", function()
    local FM, env = Setup()
    Pass(FM, env)
    local ah = AH(FM, env)
    env.clock = env.clock + 30
    Browse(env, ah, Query("mithril BAR"), { BrowseRow(12359, 900, 20) })
    H.same(FM.live[KEY] and FM.live[KEY].ladder, {}, "an empty live entry")
    H.eq(RowOf(FM), nil, "the row goes")
    H.eq(FM.trade.flipGoneWhy[KEY], "its listings are gone: the AH search at " .. Clock(env.clock) .. " shows none listed",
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
        local FM, env = Setup()
        Pass(FM, env)
        local ah = AH(FM, env)
        Browse(env, ah, case[2], {})
        H.eq(FM.live[KEY], nil, case[1] .. ": nothing recorded")
        H.eq(RowOf(FM) ~= nil, true, case[1] .. ": the row stays")
    end
    -- the item's own quality among the filters, an exact match filter and Blizzard's quotes do count
    local FM, env = Setup()
    Pass(FM, env)
    local ah = AH(FM, env)
    Browse(env, ah, Query('"Mithril Bar"', { filters = { 5, 7, 8 } }), {})
    H.same(FM.live[KEY] and FM.live[KEY].ladder, {}, "the common quality, exact, quoted: none listed")
end)

H.test("browse: only a complete answer counts, once per query; the item among the rows is no absence", function()
    local FM, env = Setup()
    Pass(FM, env)
    local ah = AH(FM, env)
    ah.browseFull = false
    Browse(env, ah, Query("Mithril Bar"), { BrowseRow(12359, 900, 20) })
    H.eq(FM.live[KEY], nil, "not complete yet: nothing")
    -- the rest comes and holds the item
    ah.browseFull = true
    env.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { BrowseRow(700, 4000, 60) })
    H.eq(FM.live[KEY], nil, "the item is listed: no absence")
    H.eq(RowOf(FM) ~= nil, true, "the row stays")
    -- a search of favorites answers by no name
    env.C_AuctionHouse.SendBrowseQuery(Query("Mithril Bar"))
    env.C_AuctionHouse.SearchForFavorites({})
    ah.browse = {}
    env.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    H.eq(FM.live[KEY], nil, "favorites: nothing")
end)

---------------------------------------------------------------- empty item answers (FRV-391)

local function ItemAnswer(env, itemKey)
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
    env.FlushTimers()
end

H.test("item search: an empty full answer counts after a sell search of its item ID or for a key a browse listed", function()
    local FM, env = Setup()
    local ah = AH(FM, env)
    ah.items = 0
    -- a search by some other call: its empty answer is left alone
    ItemAnswer(env, { itemID = 700, itemLevel = 0, itemSuffix = 0 })
    H.eq(FM.live[KEY], nil, "no sell search: nothing")
    -- the sell search of its bare item ID (the Sell tab, the Upgrades buy window, the flip check)
    env.C_AuctionHouse.SendSellSearchQuery({ itemID = 700, itemLevel = 0, itemSuffix = 0 }, {}, true)
    ah.itemFull = false
    ItemAnswer(env, { itemID = 700, itemLevel = 0, itemSuffix = 0 })
    H.eq(FM.live[KEY], nil, "a partial answer: nothing")
    ah.itemFull = true
    ItemAnswer(env, { itemID = 700, itemLevel = 0, itemSuffix = 0 })
    H.same({ FM.live[KEY] and FM.live[KEY].ladder, FM.live[KEY] and FM.live[KEY].qty }, { {}, 0 }, "an empty live entry")
    -- 10 s later the sell search is no longer the answer's
    env.C_AuctionHouse.SendSellSearchQuery({ itemID = 701 }, {}, true)
    env.clock = env.clock + 11
    ItemAnswer(env, { itemID = 701, itemLevel = 0, itemSuffix = 0 })
    H.eq(FM.live["701"], nil, "an answer 11 s later: nothing")
    -- an "of the ..." variant's key tells nothing of the item
    env.C_AuctionHouse.SendSellSearchQuery({ itemID = 702 }, {}, true)
    ItemAnswer(env, { itemID = 702, itemLevel = 0, itemSuffix = 1200 })
    H.eq(FM.live["702"], nil, "a variant: nothing")
    -- the key of a browse row, searched with no level range (Blizzard's Buy page searches it, Auctionator's buy view too)
    local key703 = { itemID = 703, itemLevel = 45, itemSuffix = 0 }
    FM.SearchBrowse({ BrowseRow(703, 50000, 1, { itemLevel = 45 }) })
    ItemAnswer(env, key703)
    H.eq(FM.live["703"], nil, "a browse row's key no item search asked for: nothing")
    env.C_AuctionHouse.SendSearchQuery(key703, {}, false, 0, 0)
    ItemAnswer(env, key703)
    H.same(FM.live["703"] and FM.live["703"].ladder, {}, "a browse row's key: none listed")
    -- review round 1 of PR 158: Blizzard's Buy page sends the search bar's saved level range; an answer of such a search
    -- may leave the item out
    local key704 = { itemID = 704, itemLevel = 30, itemSuffix = 0 }
    FM.SearchBrowse({ BrowseRow(704, 50000, 1, { itemLevel = 30 }) })
    env.C_AuctionHouse.SendSearchQuery(key704, {}, false, 50, 60)
    ItemAnswer(env, key704)
    H.eq(FM.live["704"], nil, "searched with a level range: nothing")
    env.C_AuctionHouse.RefreshItemSearchResults(key704, 0, 60)
    ItemAnswer(env, key704)
    H.eq(FM.live["704"], nil, "refreshed with a level range: nothing")
    env.C_AuctionHouse.RefreshItemSearchResults(key704)
    ItemAnswer(env, key704)
    H.same(FM.live["704"] and FM.live["704"].ladder, {}, "refreshed with none: none listed")
end)

H.test("flip check: an item sold per auction is searched with the sell search, a commodity as before", function()
    local FM, env = Setup()
    local ah = AH(FM, env)
    FM.ahOpen = true
    FM.TableShown = function() return true end
    env.C_Timer.NewTicker = function(_, fn) -- the search queue's
        ah.tick = fn
        return { Cancel = function() end }
    end
    FM.trade = { picks = { { key = KEY, kind = "flip", seenAt = env.clock - SNAPSHOT_AGE, mainTop = 6000, listUnits = 5, held = 0 } } }
    FM.ItemStacks = function() return false end
    H.eq(FM.FlipCheckTick(), KEY, "searched")
    H.same(ah.sent, { "sell 700" }, "the sell search")
    -- its empty answer is none listed
    ah.items = 0
    ItemAnswer(env, { itemID = 700, itemLevel = 0, itemSuffix = 0 })
    H.same(FM.live[KEY] and FM.live[KEY].ladder, {}, "none listed")
    -- a commodity's flip pick: the item search, as the sniper's
    FM.trade = { picks = { { key = "701", kind = "flip", seenAt = env.clock - SNAPSHOT_AGE, mainTop = 6000, listUnits = 5, held = 0 } } }
    FM.ItemStacks = function() return true end
    env.clock = env.clock + 10
    H.eq(FM.FlipCheckTick(), "701", "searched")
    H.same(ah.sent, { "sell 700", "search 701" }, "a commodity: the item search")
    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 701)
    FM.SearchRead(701, 1, true, true)
    -- one the client tells nothing of waits for its data (FRV-726): the wrong search's empty answer would end its flip
    FM.trade = { picks = { { key = "702", kind = "flip", seenAt = env.clock - SNAPSHOT_AGE, mainTop = 6000, listUnits = 5, held = 0 },
        { key = "703", kind = "flip", seenAt = env.clock - SNAPSHOT_AGE, mainTop = 6000, listUnits = 5, held = 0 } } }
    FM.ItemStacks = function(key) if key == "703" then return true end return nil end
    env.clock = env.clock + 10
    H.eq(FM.FlipCheckTick(), "702", "asked")
    H.same({ FM.SearchRequestState("702", "flips"), #ah.sent }, { "loading", 2 }, "nothing sent yet")
    FM.ItemStacks = function(key) return key == "703" end
    env.clock = env.clock + 1
    ah.tick()
    H.eq(ah.sent[3], "sell 702", "searched once the client tells what it is")
    H.eq(FM.FlipCheckTick(), nil, "one at a time")
    ItemAnswer(env, { itemID = 702, itemLevel = 0, itemSuffix = 0 })
    env.clock = env.clock + 1
    H.eq(FM.FlipCheckTick(), "703", "then the next one")
    H.same({ ah.sent[4], #ah.sent }, { "search 703", 4 }, "with the search that fits it")
end)
