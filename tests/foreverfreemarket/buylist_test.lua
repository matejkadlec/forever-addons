-- ForeverFreeMarket scan/ItemList.lua with the Buying tab, the search queue and the flip check, end to end (FRV-1123): the
-- client sells an auction only from its last item search. The whole AddOn on a clock the test steps, with a stubbed AH that
-- takes a PlaceBid only for an auction of the item searched last, else does nothing at all, as the live client did.
-- Rules:
--   * while an item sold per auction is selected no flip check, Undercut scan or Check all goes out and the sniper rests,
--     until 60 s after the last click on the tab, the tab hidden or a stackable item selected; your own click on Check all goes
--   * another item searched by anyone: Buy and Bid go off, the row is searched again without a click and the next click buys;
--     after the 60 s the button reads "Check" and one click brings Buy back
--   * a click the client did not take: the item is searched again without a click, then the bar asks for the next one; after
--     two in a row the button is "Open in the AH" until Refresh, a click on the row or another item
--   * Need 1 never buys two, also when the answer to such a click comes late after all
--   * several auctions in a row: one click each, none waits for a search
--   * R.buyLog has what the client's list was at the click
-- Whether the live client works like this stub is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local SWORD, BELT, CLOTH, FLIP = 2488, 4500, 2589, 4499
local NAMES = { ["2488"] = "Gladius", ["4500"] = "Traveler's Belt", ["2589"] = "Linen Cloth", ["4499"] = "Huge Brown Sack" }

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- w.auctions[item] = its auctions { id, buyout, quantity (nil: 1), minBid }; w.sent = the searched items; w.bids = each
-- PlaceBid { id, taken }; w.bought = the auctions sold. ah.ignore = so many calls the client does nothing with;
-- ah.late = seconds after which an ignored call is answered all the same; ah.answer = seconds to a taken call's answer
local function World()
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    local w = { FM = FM, env = env, sent = {}, bids = {}, bought = {}, lines = {}, auctions = {}, answer = 0.3, ignore = 0 }
    local timers, tickers = {}, {}
    env.C_Timer.After = function(delay, fn) timers[#timers + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    env.C_Timer.NewTicker = function(every, fn)
        local t = { every = every, fn = fn, at = env.clock + every }
        tickers[#tickers + 1] = t
        function t:Cancel() self.dead = true end
        return t
    end
    local function Timers()
        for _ = 1, 100000 do
            local due
            for i, t in ipairs(timers) do
                if t.at <= env.clock then
                    due = i
                    break
                end
            end
            if not due then break end
            table.remove(timers, due).fn()
        end
        for _, t in ipairs(tickers) do
            if not t.dead and t.at <= env.clock then
                t.at = env.clock + t.every
                t.fn()
            end
        end
    end
    w.gold = 10000000
    env.GetMoney = function() return w.gold end
    env.InCombatLockdown, env.IsShiftKeyDown = function() return false end, function() return false end
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemMaxStackSizeByID = function(id) return id == CLOTH and 20 or 1 end
    env.C_Item.RequestLoadItemDataByID = function() end
    env.C_Item.GetItemInfo, env.GetItemInfo = nil, function() return nil end
    env.C_Item.GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id == CLOTH and 7 or 2 end

    local api = env.C_AuctionHouse or {}
    env.C_AuctionHouse = api
    local current -- the item searched last
    local function Throttle(what) env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_" .. what) end
    local function Search(itemKey)
        local id = itemKey.itemID
        w.sent[#w.sent + 1] = id
        current = id
        Throttle("SENT")
        env.C_Timer.After(0.4, function()
            env.FireEvent(id == CLOTH and "COMMODITY_SEARCH_RESULTS_UPDATED" or "ITEM_SEARCH_RESULTS_UPDATED", id == CLOTH and id or itemKey)
        end)
    end
    local function Rows(itemKey)
        local rows = {}
        for _, a in ipairs(w.auctions[itemKey.itemID] or {}) do
            rows[#rows + 1] = { auctionID = a[1], buyoutAmount = a[2], quantity = a[3] or 1, minBid = a[4], timeLeftSeconds = 7200,
                itemLink = "|Hitem:" .. itemKey.itemID .. "|h[" .. NAMES[tostring(itemKey.itemID)] .. "]|h", owners = { "Someone" },
                containsOwnerItem = false, itemKey = itemKey }
        end
        return rows
    end
    api.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
    api.IsThrottledMessageSystemReady = function() return true end
    api.SendSearchQuery, api.SendSellSearchQuery = Search, Search
    api.GetNumItemSearchResults = function(itemKey) return #Rows(itemKey) end
    api.GetItemSearchResultInfo = function(itemKey, i) return Rows(itemKey)[i] end
    api.HasFullItemSearchResults, api.HasFullCommoditySearchResults = function() return true end, function() return true end
    api.GetNumCommoditySearchResults = function() return 1 end
    api.GetCommoditySearchResultInfo = function() return { auctionID = 1, unitPrice = 90, quantity = 40, numOwnerItems = 0, owners = { "Someone" } } end
    api.SearchForItemKeys = function(keys) w.opened = keys[1].itemID end
    api.GetAuctionInfoByID = function(id)
        for _, a in ipairs(w.auctions[current] or {}) do
            if a[1] == id then return { auctionID = id } end
        end
    end
    local function Sell(id, item, amount)
        for i, a in ipairs(w.auctions[item]) do
            if a[1] == id then
                if amount < (a[2] or math.huge) then
                    env.FireEvent("AUCTION_HOUSE_SHOW_NOTIFICATION", 0, nil, id)
                    return
                end
                a[3] = (a[3] or 1) - 1
                if a[3] < 1 then table.remove(w.auctions[item], i) end
                w.bought[#w.bought + 1], w.gold = id, w.gold - amount
                env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", id)
                env.FireEvent("PLAYER_MONEY")
                return
            end
        end
        env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    end
    api.PlaceBid = function(id, amount)
        local item
        for of, list in pairs(w.auctions) do
            for _, a in ipairs(list) do
                if a[1] == id then item = of end
            end
        end
        local taken = item ~= nil and item == current and w.ignore < 1
        if w.ignore > 0 then w.ignore = w.ignore - 1 end
        w.bids[#w.bids + 1] = { id, taken }
        if taken then Throttle("SENT") end
        local after = taken and w.answer or w.late
        if after then env.C_Timer.After(after, function() Sell(id, item, amount) end) end
    end
    api.StartCommoditiesPurchase, api.ConfirmCommoditiesPurchase = function() end, function() end
    api.CancelCommoditiesPurchase = function() end

    for _, file in ipairs(AH.FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    Timers()
    local r = FM.R()
    r.names = r.names or {}
    for key, name in pairs(NAMES) do r.names[key] = name end
    r.last = { t = env.clock - 120, fp = {}, source = "fm" }
    FM.OnDeepScanSaved()
    Timers()
    AH.Frame(env)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    Timers()
    w.auctions[SWORD] = { { 11, 500 }, { 12, 520 }, { 13, 540 }, { 14, 560 } }
    w.auctions[BELT] = { { 21, 300 }, { 22, 320 } }
    w.auctions[FLIP] = { { 31, 700 } }

    -- Time passes: the timers every 0.1 s, the tab's loop every 0.5 s; w.lines = every text the bar's line had
    local steps = 0
    function w.Wait(seconds)
        for _ = 1, math.floor(seconds * 10 + 0.5) do
            env.clock, steps = env.clock + 0.1, steps + 1
            Timers()
            if steps % 5 == 0 then FM.BuyDrive() end
            FM.BuyUpdateBar()
            local line = w.Line()
            if w.lines[#w.lines] ~= line then w.lines[#w.lines + 1] = line end
        end
        FM.RefreshTable()
        FM.BuyUpdateBar()
    end
    function w.Show(...)
        H.eq(FM.BuyShowSelection("List", { ... }), true, "the tab shows")
        w.Wait(2)
    end
    function w.Bar() return FM.AHPageView("buy").frame.buyBar end
    function w.Line() return Plain(w.Bar().line:GetText()) end
    function w.Button() return Plain(w.Bar().buy:GetText()) .. (w.Bar().buy.enabled == true and "" or " (off)") end
    -- a click counts only on a button that is on
    function w.Press()
        if w.Bar().buy.enabled == true then UI.Fire(w.Bar().buy, "OnClick") end
    end
    function w.Row(key)
        for _, row in ipairs(FM.TableRowsOf("buy")) do
            if row.key == key then return row end
        end
    end
    function w.Said(text)
        local n = 0
        for _, line in ipairs(w.lines) do
            if line:find(text, 1, true) then n = n + 1 end
        end
        return n
    end
    function w.Count(item)
        local n = 0
        for _, id in ipairs(w.sent) do
            if id == item then n = n + 1 end
        end
        return n
    end
    -- somebody else searches an item
    function w.Other(item) api.SendSearchQuery(api.MakeItemKey(item)) end
    -- the plan has a flip the marketplace checks at the AH
    function w.Flips()
        FM.trade = { picks = { { kind = "flip", key = tostring(FLIP), seenAt = 0 } } }
        FM.TableShown = function() return true end
        FM.GetSettings().flipCheck = true
        FM.TradeBusy = function() return false end
        env.C_Timer.NewTicker(1, FM.FlipCheckTick)
    end
    return w
end

local function Sword(need) return { key = tostring(SWORD), need = need or 1, upTo = 600 } end

H.test("buying an auction with flip checks on: the first click buys, no other item is searched meanwhile (FRV-1123)", function()
    local w = World()
    w.Flips()
    w.Show(Sword())
    w.Wait(10)
    H.same({ w.Button(), w.Count(FLIP), w.FM.ListHeldBy() }, { "Buy 1", 0, "buy" }, "the list is kept")
    w.Press()
    w.Wait(1)
    H.same({ w.bids, w.bought }, { { { 11, true } }, { 11 } }, "one click, bought")
end)

H.test("the hold: over a minute after the last click, with the tab hidden or a stackable item selected; then \"Check\"", function()
    local w = World()
    local FM = w.FM
    w.Flips()
    w.Show(Sword(), { key = tostring(CLOTH), need = 5, upTo = 100 })
    H.same({ FM.SnipePageInTheWay(), w.Count(FLIP) }, { "buying", 0 }, "the sniper rests")
    w.Wait(62)
    H.same({ FM.SnipePageInTheWay(), w.Count(FLIP), w.Button() }, { nil, 1, "Check" }, "a minute later the flip is checked")
    H.eq(w.Line(), "Another item was searched at the AH since: Check looks this one up again, then Buy is on.", "the bar says why")
    local searched = w.Count(SWORD)
    w.Wait(20)
    H.eq(w.Count(SWORD), searched, "the row is not searched by itself any more")
    w.Press()
    H.same({ #w.bids, FM.ListHeldBy() }, { 0, "buy" }, "the click only checks")
    w.Wait(1.5)
    H.eq(w.Button(), "Buy 1", "checked")
    w.Press()
    w.Wait(1)
    H.same(w.bought, { 11 }, "bought")
    -- a stackable item
    w = World()
    w.Show(Sword(), { key = tostring(CLOTH), need = 5, upTo = 100 })
    w.FM.BuySelect(w.Row(tostring(CLOTH)))
    w.Wait(2)
    H.same({ w.FM.ListHeldBy(), w.Button() }, { nil, "Buy 5" }, "a stackable item needs no list")
    w.Other(FLIP)
    w.Wait(1)
    H.eq(w.Button(), "Buy 5", "whatever is searched")
    w.FM.BuySelect(w.Row(tostring(SWORD)))
    w.Wait(2)
    H.same({ w.FM.ListHeldBy(), w.Button() }, { "buy", "Buy 1" }, "the item sold per auction again, searched anew")
    AH.Leave(w.env)
    H.eq(w.FM.ListHeldBy(), nil, "the tab hidden")
end)

H.test("Check all is your own click: it goes out, a click on a row stops the rest for a while", function()
    local w = World()
    w.Show(Sword(), { key = tostring(BELT), need = 1, upTo = 600 }, { key = tostring(FLIP), need = 1, upTo = 800 })
    w.FM.BuyCheckAll()
    w.Wait(6)
    H.same({ w.Count(BELT), w.Count(FLIP) }, { 1, 1 }, "every row searched")
    w.FM.BuyCheckAll()
    w.Wait(0.2)
    w.FM.BuySelect(w.Row(tostring(SWORD)))
    w.Wait(2)
    local n = #w.sent
    w.Wait(20)
    H.same({ #w.sent - n, w.Button() }, { 0, "Buy 1" }, "the row clicked has the list")
    H.eq(w.FM.BuyFooterNote():find("you buy an auction: the check waits", 1, true) ~= nil, true, w.FM.BuyFooterNote())
    w.Wait(45)
    H.eq(#w.sent > n, true, "a minute later the rest follows")
end)

H.test("another item searched by anyone: Buy and Bid go off, the row is searched again without a click, the next click counts", function()
    local w = World()
    w.auctions[SWORD][1][4] = 400 -- takes bids
    w.Show(Sword())
    H.eq(w.Button(), "Buy 1", "(on)")
    local n = w.Count(SWORD)
    w.Other(BELT)
    w.Wait(0.1)
    H.eq(w.Button(), "Buy (off)", "off at once")
    UI.Fire(w.Bar().buy, "OnClick")
    H.eq(#w.bids, 0, "not even a click that was on its way")
    w.Wait(2)
    H.same({ w.Count(SWORD) - n, w.Button() }, { 1, "Buy 1" }, "searched once, by itself")
    -- Bid
    H.eq(w.FM.BuyLineClick(w.FM.buyState.lines[1]), true, "(the auction selected)")
    w.Wait(0.6)
    H.eq(w.Bar().bid.enabled, true, "Bid is on")
    w.Other(BELT)
    w.Wait(0.1)
    H.eq(w.Bar().bid.enabled, false, "off")
    w.Wait(2)
    H.eq(w.Bar().bid.enabled, true, "on again")
    UI.Fire(w.Bar().bid, "OnClick")
    w.Wait(1)
    H.same({ w.bids, w.bought }, { { { 11, true } }, {} }, "the bid is taken")
    w.Other(BELT)
    w.Wait(2.5)
    w.Press()
    w.Wait(1)
    H.same(w.bought, { 11 }, "and Buy buys")
end)

H.test("a click the client did not take: the item is searched again without a click, the second one buys", function()
    local w = World()
    w.Show(Sword())
    w.ignore = 1
    local n = w.Count(SWORD)
    w.Press()
    w.Wait(0.2)
    H.same({ w.Line(), w.Button(), w.Count(SWORD) - n }, { "The AH did not take the click. Checking the listing...", "Buy (off)", 1 }, "checked at once")
    w.Wait(2)
    H.same({ w.Line():find("Checked again: click Buy.", 1, true), w.Button() }, { 1, "Buy 1" }, w.Line())
    w.Press()
    w.Wait(1)
    H.same({ w.bids, w.bought }, { { { 11, false }, { 11, true } }, { 11 } }, "the second click")
    H.eq(w.Said("click again"), 0, "it never asks for the same click")
end)

H.test("a client that takes no click: after two the button opens the item in the AH; Refresh or another item brings Buy back", function()
    local w = World()
    w.Show(Sword(), { key = tostring(BELT), need = 1, upTo = 600 })
    w.ignore = 100
    for _ = 1, 2 do
        H.eq(w.Button(), "Buy 1", "a click can try it")
        w.Press()
        w.Wait(3)
    end
    H.same({ w.Button(), (w.Line():find("The AH did not take two clicks in a row for this item", 1, true)) }, { "Open in the AH", 1 }, w.Line())
    H.same({ w.Said("Checked again: click Buy."), w.Said("click again") }, { 1, 0 }, "asked for once")
    H.eq(w.FM.ListHeldBy(), nil, "the other searches go on")
    w.Press()
    H.same({ w.opened, #w.bids }, { SWORD, 2 }, "the AH's own window")
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "Refresh: Buy again")
    for _ = 1, 2 do
        w.Press()
        w.Wait(3)
    end
    H.eq(w.Button(), "Open in the AH", "(twice again)")
    w.FM.BuySelect(w.Row(tostring(SWORD)))
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "a click on the row searches it: Buy again")
    for _ = 1, 2 do
        w.Press()
        w.Wait(3)
    end
    w.FM.BuySelect(w.Row(tostring(BELT)))
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "another item")
    -- one that was taken in between: the count starts anew
    w = World()
    w.Show(Sword(3))
    for _, ignored in ipairs({ 1, 0, 1 }) do
        w.ignore = ignored
        w.Press()
        w.Wait(3)
    end
    H.same({ w.Button(), w.bought }, { "Buy 1", { 11 } }, "never two in a row")
end)

H.test("Need 1 buys one, also when a click the client seemed not to take is answered late", function()
    for _, late in ipairs({ 0.2, 0.5, 0.9, 1.5, 3 }) do
        for _, auctions in ipairs({ { { 11, 500 }, { 12, 520 } }, { { 11, 500, 2 }, { 12, 520 } } }) do
            local w = World()
            w.auctions[SWORD] = auctions
            w.Show(Sword())
            w.ignore, w.late = 1, late
            w.Press()
            -- a click every 0.1 s, as soon as the button takes one. (A row of two auctions of one price bought from after
            -- the second it takes to answer, a click later than that could take its other one: nothing tells the two apart)
            for _ = 1, 60 do
                w.Wait(0.1)
                if late < 1 or not auctions[1][3] then w.Press() end
            end
            H.eq(#w.bought, 1, "late " .. late .. ", " .. (auctions[1][3] and "a row of two" or "single auctions"))
        end
    end
end)

H.test("several auctions in a row: one click each, no wait for a search", function()
    local w = World()
    w.Flips()
    w.Show(Sword(4))
    for i = 1, 4 do
        H.eq(w.Button(), "Buy 1", "click " .. i)
        w.Press()
        w.Wait(0.4) -- (the answer after 0.3 s)
    end
    w.Wait(2)
    H.same(w.bought, { 11, 12, 13, 14 }, "4 clicks in 1.6 s")
end)

H.test("the log: what the client's list was at the click", function()
    local w = World()
    w.Show(Sword())
    w.FM.deep.listAt = w.env.clock - 90
    w.Wait(3)
    w.Press()
    w.Wait(1)
    local line = w.FM.R().buyLog[1]
    local f = w.FM.Split(line, ",")
    H.same({ f[2], f[4], f[7], f[11], f[12], f[13] }, { "i", "11", "bought", tostring(SWORD), "93.0", "1" }, line)
    H.eq(tonumber(f[10]) >= 3 and tonumber(f[10]) < 6, true, "seconds since its own search: " .. line)
end)

H.test("the list by variant: another \"of the ...\" of the item is another list, so is the item without a suffix", function()
    local w = World()
    local FM, api = w.FM, w.env.C_AuctionHouse
    local function Key(suffix) return { itemID = SWORD, itemLevel = 24, itemSuffix = suffix } end
    FM.LearnVariantKey(Key(60), "6660")
    FM.LearnVariantKey(Key(61), "6661")
    H.eq(FM.ListShows(tostring(SWORD), "6660"), true, "no search seen yet: nothing against it")
    api.SendSearchQuery(Key(60))
    H.eq(FM.ListShows(tostring(SWORD), "6660"), false, "not answered yet")
    w.Wait(0.5)
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), "6661"), FM.ListShows(tostring(SWORD), nil), FM.ListShows(tostring(BELT)) },
        { true, false, true, false }, "its own variant's")
    api.SendSearchQuery(Key(61))
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), "6661") }, { false, false }, "the other one's before its answer: neither")
    api.SendSearchQuery(Key(60))
    w.Wait(0.5)
    H.eq(FM.ListShows(tostring(SWORD), "6660"), true, "(answered)")
    api.SendSellSearchQuery(Key(0))
    w.Wait(0.5)
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), "6661"), FM.ListShows(tostring(SWORD), "") }, { true, true, true },
        "the Sell page's search of the bare item ID, answered: every one's")
    api.SendSearchQuery(Key(0))
    H.eq(FM.ListShows(tostring(SWORD), "6660"), false, "the key without a suffix")
    w.Wait(0.5)
    H.same({ FM.ListShows(tostring(SWORD), "6660"), FM.ListShows(tostring(SWORD), ""), FM.ListShows(tostring(SWORD), "6699") }, { false, true, true },
        "its own auctions, and those nobody told a key of")
    H.same({ FM.ListBonus(tostring(SWORD), ""), FM.ListBonus(tostring(SWORD), "6660") }, { nil, "6660" }, "no key of it shown: the item as a whole")
    FM.VariantSeen(Key(0), 500, 1)
    api.SendSearchQuery(Key(61))
    w.Wait(0.5)
    H.same({ FM.ListShows(tostring(SWORD), ""), FM.ListBonus(tostring(SWORD), "") }, { false, "s0" }, "shown: a request of it alone")
end)
