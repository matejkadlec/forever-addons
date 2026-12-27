-- ForeverFreeMarket's live check of a Buy row, end to end (FRV-726): the tab's loop (ui/buy/Queue.lua), the search queue
-- (scan/SearchQueue.lua), the search call, the client's answer event, the capture (scan/Search.lua), the row, the bar.
-- The whole AddOn loaded as the client loads it, on a clock the test steps, with a stubbed AH that answers as the client
-- does: the item search (SendSellSearchQuery of the bare item ID) lists every auction of an item sold per auction, the
-- plain search (SendSearchQuery of it) finds a stackable good, and no piece of gear (its AH key has an item level).
-- Rules:
--   * a piece of gear sent from Upgrades turns live from the tab's own check, also while the client tells no stack size
--   * an item of unknown kind waits up to 2 seconds for its data, then the item search goes out first, never the plain
--     one; that one follows once when the item search finds nothing, and only then the row reads "none listed"
--   * no answer, or a call the client refuses: the search goes out once more, then the bar says so, Refresh is on and the
--     item does not count as checked; Refresh starts a new check and its state shows at once
--   * the tab hidden: a check without an answer is not sent again; the tab shown again checks that row once more, else nothing
--   * nothing by time (FRV-729): a row sent, clicked or moved on to after a purchase is searched once, Check all searches
--     every row of the list once, a purchase its row once more
--   * one check per selected row (FRV-934): Buy is off until its answer comes, then on however old the prices get, also while
--     Refresh or another search runs; without an answer in 8 s, or after a failed check, an older live price can be bought
--     at and the bar says how old it is; a newer snapshot starts one check; no row stays selected after the AH closed
--   * an answer of one "of the ..." variant alone (FRV-727: Blizzard's Buy page of it; its item key has a suffix) changes
--     that variant only: the others keep their listings and the item its time; without an answer of the whole item it
--     prices that variant's row and nothing else; its empty answer removes its listings; no search record is saved
--   * gear with variants as the AH answers it (FRV-759; World(true)): the sell search by the bare item ID gets no answer. A
--     row of one variant: a browse search of the item's name once, then the search of the variant's own key; the next
--     variant of the item needs no browse search. The client's names of the keys, else the links of their answers, tell
--     which key is the variant's. One a complete browse answer does not list reads "none listed", a part of one tells
--     nothing. The item as a whole: its three cheapest variants, its listings known up to the first one left out
--   * a variant's answer slower than the queue waits (FRV-792; SlowWorld): the check's while it runs, alone no news
--   * a watched piece of gear with variants while the sniper window is open (FRV-778; WatchWorld): the same searches, one
--     per turn of a watched item; a part of its variants meets a watch, and never tells that nothing is listed; a hit stops
--     it; your own browse list is left alone for 5 minutes
--   * a search of a category (FRV-732; World(true)): each variant the AH lists is a row with its name and the browse's price
--     until it is selected, its own search needs no browse search first; more rows come while the list is at its end
--   * only an answer the tab can use spares an item its own check: not the first batch another asker's search brought
-- Whether the client answers the calls like this is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local NOW_MINUTES = 400000
local SWORD, BAG, CLOTH = 2488, 4499, 2589 -- gear; a bag: sold per auction, no gear; a stackable good
local NAMES = { ["2488"] = "Gladius", ["4499"] = "Huge Brown Sack", ["2589"] = "Linen Cloth" }
local NOT_ANSWERED = "The AH did not answer the check of this item. Refresh tries again."

local FILES = AH.FILES -- every file of the .toc, the tab library too

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Link(id, name, bonusID)
    return "|cff1eff00|Hitem:" .. id .. "::::::::22::::1:" .. bonusID .. "|h[" .. name .. "]|h|r"
end
local GORILLA, BOAR = Link(SWORD, "Gladius of the Gorilla", 6660), Link(SWORD, "Gladius of the Boar", 6661)
local SUFFIX = { [GORILLA] = 60, [BOAR] = 61 } -- their item keys' suffixes
local OF = { [60] = "Gladius of the Gorilla", [61] = "Gladius of the Boar", [62] = "Gladius of the Whale", [63] = "Gladius of Power" }
for suffix = 62, 63 do SUFFIX[Link(SWORD, OF[suffix], 6600 + suffix)] = suffix end
local PLAIN = "|cff1eff00|Hitem:" .. SWORD .. "::::::::22:::::|h[Gladius]|h|r" -- the item without a suffix, beside its variants
SUFFIX[PLAIN] = 0
local WHALE, POWER = Link(SWORD, OF[62], 6662), Link(SWORD, OF[63], 6663)

-- At the AH with the marketplace open. w.ah.stack[id] = the stack size the client tells (nil: it tells none),
-- w.ah.auctions[id] = an item's auctions, w.ah.units[id] = a commodity's rows, w.ah.part = an answer is only the first
-- batch of a longer one, w.ah.silent / w.ah.refuse = no answer / an error from the call; w.ah.sent = the calls ("item
-- 2488", "plain 2488", one variant's key "plain 2488:60", "browse Gladius", "more" of its rows).
-- browses: the AH as it answers gear with variants (FRV-759): no word to the item search, a browse search lists each key;
-- w.ah.unnamed = the client has no names of the keys, w.ah.page = the rows of a browse answer's first batch
local function World(browses)
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    local w = { FM = FM, env = env, ah = { stack = {}, auctions = {}, units = {}, sent = {} } }
    local ah, timers, tickers = w.ah, {}, {}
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
    env.GetMoney = function() return 10000000 end
    w.started = {} -- a stackable good's purchases the client was asked for
    env.InCombatLockdown = function() return false end
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemMaxStackSizeByID = function(id) return ah.stack[id] end
    env.C_Item.RequestLoadItemDataByID = function(id) ah.loaded = id end
    env.C_Item.GetItemInfo, env.GetItemInfo = nil, function() return nil end
    env.C_Item.GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id == SWORD and 2 or 1 end

    -- the AH: a search answers 0.4 s later; ah.slow[suffix]: the seconds each of the next answers of that suffix takes
    local results = {}
    local function Sig(itemKey) return itemKey.itemID .. ":" .. (itemKey.itemSuffix or 0) end
    local api = env.C_AuctionHouse or {}
    env.C_AuctionHouse = api
    api.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
    api.IsThrottledMessageSystemReady = function() return true end
    local function Search(call)
        return function(itemKey)
            local id = itemKey.itemID
            local suffix = itemKey.itemSuffix or 0
            ah.sent[#ah.sent + 1] = call .. " " .. id .. (suffix ~= 0 and ":" .. suffix or "")
            ah.last = id .. ":" .. suffix
            if ah.refuse then error("refused") end
            if ah.silent or ah.deaf and ah.deaf[suffix] or browses and call == "item" then return end
            env.C_Timer.After(ah.slow and ah.slow[suffix] and table.remove(ah.slow[suffix], 1) or 0.4, function()
                if call == "plain" and ah.units[id] then
                    results[id] = ah.units[id]
                    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
                elseif itemKey.itemSuffix ~= 0 then -- one variant's own key: that variant's auctions
                    local list = {}
                    for _, a in ipairs(ah.auctions[id] or {}) do
                        if a.itemKey.itemSuffix == itemKey.itemSuffix then list[#list + 1] = a end
                    end
                    results[Sig(itemKey)] = list
                    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
                else
                    results[Sig(itemKey)] = (call == "item" or id ~= SWORD) and ah.auctions[id] or {}
                    for _, a in ipairs(browses and ah.auctions[id] or {}) do -- (its key without a suffix: those without one)
                        if id == SWORD and a.itemKey.itemSuffix == 0 then table.insert(results[Sig(itemKey)], a) end
                    end
                    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
                end
            end)
        end
    end
    api.SendSearchQuery, api.SendSellSearchQuery = Search("plain"), Search("item")
    api.GetNumItemSearchResults = function(itemKey) return #(results[Sig(itemKey)] or {}) end
    api.GetItemSearchResultInfo = function(itemKey, i) return results[Sig(itemKey)][i] end
    api.HasFullItemSearchResults = function() return not ah.partItems end
    api.GetNumCommoditySearchResults = function(id) return #(results[id] or {}) end
    api.GetCommoditySearchResultInfo = function(id, i) return results[id][i] end
    api.HasFullCommoditySearchResults = function() return not ah.part end
    api.PlaceBid = function() end
    api.StartCommoditiesPurchase = function(id, qty) w.started[#w.started + 1] = id .. "x" .. qty end
    api.ConfirmCommoditiesPurchase, api.CancelCommoditiesPurchase = function() end, function() end
    api.GetBrowseResults = function() return ah.browsed end
    api.HasFullBrowseResults = function() return false end
    if browses then
        local rows, shown = {}, 0
        env.C_Item.GetItemNameByID = function(id) return NAMES[tostring(id)] end
        env.C_Item.GetItemInfo = function(item) -- an item string with bonus IDs, as the client names it
            local suffix = type(item) == "string" and tonumber(item:match(":1:66(%d%d)"))
            return suffix and OF[suffix] or nil
        end
        api.GetItemKeyInfo = function(itemKey)
            return not ah.unnamed and { itemName = OF[itemKey.itemSuffix] or NAMES[tostring(itemKey.itemID)], isEquipment = true } or nil
        end
        local function Shows(event)
            local from = shown
            shown = math.min(#rows, shown + (ah.page or #rows))
            ah.browsed = {}
            for i = 1, shown do ah.browsed[i] = rows[i] end
            if event == "ADDED" then
                env.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { unpack(rows, from + 1, shown) })
            else
                env.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
            end
        end
        api.SendBrowseQuery = function(query)
            ah.sent[#ah.sent + 1] = "browse " .. query.searchString
            if ah.silent then return end
            local at = {}
            rows, shown = {}, 0
            for _, a in ipairs(ah.auctions[SWORD]) do
                local row = at[a.itemKey.itemSuffix]
                if not row then
                    row = { itemKey = a.itemKey, minPrice = a.buyoutAmount, totalQuantity = 0 }
                    at[a.itemKey.itemSuffix] = row
                    rows[#rows + 1] = row
                end
                row.minPrice, row.totalQuantity = math.min(row.minPrice, a.buyoutAmount), row.totalQuantity + 1
            end
            table.sort(rows, function(a, b) return a.minPrice < b.minPrice end)
            env.C_Timer.After(0.4, function() Shows("UPDATED") end)
        end
        api.RequestMoreBrowseResults = function()
            ah.sent[#ah.sent + 1] = "more"
            env.C_Timer.After(0.4, function() Shows("ADDED") end)
        end
        api.HasFullBrowseResults = function() return shown >= #rows end
    end
    function w.Auction(id, price, link)
        return { auctionID = id, buyoutAmount = price, itemLink = link, quantity = 1, timeLeftSeconds = 7200, owners = { "Someone" },
            containsOwnerItem = false, itemKey = { itemID = SWORD, itemLevel = 24, itemSuffix = SUFFIX[link] } }
    end
    ah.auctions[SWORD] = { w.Auction(101, 5100, BOAR), w.Auction(102, 5200, GORILLA), w.Auction(103, 5300, GORILLA) }

    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    Timers()
    local r = FM.R()
    r.names = r.names or {}
    for key, name in pairs(NAMES) do r.names[key] = name end
    r.last = { t = env.clock - 120, fp = {}, source = "fm" } -- a snapshot 2 minutes old
    FM.OnDeepScanSaved()
    Timers()
    AH.Frame(env)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    Timers()

    -- Time passes: the timers every 0.1 s, the tab's loop every 0.5 s
    function w.Wait(seconds)
        for i = 1, math.floor(seconds * 10 + 0.5) do
            env.clock = env.clock + 0.1
            Timers()
            if i % 5 == 0 then FM.BuyDrive() end
        end
        FM.RefreshTable()
        FM.BuyUpdateBar()
    end
    -- One item sent to the tab as a click on its row does (item: the Selection list's entry), selected
    function w.Send(item)
        H.eq(FM.BuyShowSelection(NAMES[item.key], { item }), true, "the Buy tab shows it")
        w.Wait(0)
    end
    -- Blizzard's own window: the Browse list shows the variant, its Buy page searches it alone
    function w.BlizzardBuys(link)
        local itemKey = { itemID = SWORD, itemLevel = 24, itemSuffix = SUFFIX[link] }
        ah.browsed = { { itemKey = itemKey, minPrice = 5000, totalQuantity = 1 } }
        env.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        env.C_AuctionHouse.SendSearchQuery(itemKey, {}, true)
    end
    function w.Info() return Plain(FM.AHPageView("buy").frame.buyPanel.info:GetText()) end
    function w.Row()
        for _, row in ipairs(FM.TableRowsOf("buy")) do
            if row.key then return row end
        end
    end
    function w.Cheapest() return Plain(FM.BUY_COLUMNS[4].text(w.Row())) end
    function w.Line() return Plain(FM.AHPageView("buy").frame.buyBar.line:GetText()) end
    function w.Button()
        local buy = FM.AHPageView("buy").frame.buyBar.buy
        return Plain(buy:GetText()) .. (buy.enabled == true and "" or " (off)")
    end
    function w.Press() UI.Fire(FM.AHPageView("buy").frame.buyBar.buy, "OnClick") end
    function w.Refresh() return FM.AHPageView("buy").frame.buyPanel.refresh end
    function w.Note() return (FM.BuyFooterNote():match("%d+ of %d+ checked live")) end
    function w.Sent() return table.concat(ah.sent, ", ") end
    function w.Ends() -- the trace's calls and ends
        local out = {}
        for i, line in ipairs(r.searchLog or {}) do
            local f = FM.Split(line, ",")
            out[i] = f[6] .. " " .. f[7]
        end
        return table.concat(out, ", ")
    end
    return w
end

local function Gear(w, link)
    return { key = tostring(SWORD), name = "Gladius of the Gorilla", need = 1, price = 5200,
        bonus = link and w.FM.GearBonusKey(w.FM.GearVariant(link)) or nil }
end

H.test("a piece of gear sent from Upgrades turns live, also while the client tells no stack size", function()
    for _, case in ipairs({ { "its stack size known, one of the ...", 1, GORILLA }, { "not known, one of the ...", nil, GORILLA },
        { "not known, no variant", nil, nil } }) do
        local w = World()
        w.ah.stack[SWORD] = case[2]
        w.Send(Gear(w, case[3]))
        H.same({ w.Row().live, w.Note() }, { false, "0 of 1 checked live" }, case[1] .. ": the scan's price at first")
        w.Wait(2)
        H.eq(w.Sent(), "item 2488", case[1] .. ": one item search, no plain one")
        H.same({ w.Row().live, w.Row().cheapest, w.Button(), w.Note() },
            { true, case[3] and 5200 or 5100, "Buy 1", "1 of 1 checked live" }, case[1] .. ": live, Buy on")
    end
end)

H.test("an item of unknown kind: its data first, then the item search, no plain one before it; live from its answer", function()
    local w = World()
    w.ah.auctions[BAG] = { { auctionID = 7, buyoutAmount = 9000, itemLink = "|Hitem:4499|h[Huge Brown Sack]|h", quantity = 1,
        timeLeftSeconds = 7200, owners = { "Someone" }, containsOwnerItem = false } }
    w.Send({ key = tostring(BAG), need = 1 })
    w.Wait(1)
    H.same({ w.Sent(), w.ah.loaded, w.Line() }, { "", BAG, "Loading the item's data..." }, "the client is asked for its data first")
    w.Wait(3)
    H.eq(w.Sent(), "item 4499", "still unknown: the item search")
    H.same({ w.Row().live, w.Row().cheapest, w.Button() }, { true, 9000, "Buy 1" }, "live")
    H.eq(w.Ends(), "item rows", "the trace")
end)

H.test("an item of unknown kind whose data comes in time: the search that fits it at once", function()
    local w = World()
    w.ah.units[CLOTH] = { { auctionID = 1, unitPrice = 90, quantity = 40, numOwnerItems = 0, owners = { "Someone" } } }
    w.Send({ key = tostring(CLOTH), need = 20 })
    w.Wait(1)
    H.eq(w.Sent(), "", "it waits")
    w.ah.stack[CLOTH] = 20
    w.Wait(2)
    H.same({ w.Sent(), w.Row().live, w.Button() }, { "plain 2589", true, "Buy 20" }, "a stackable good: the plain search")
end)

H.test("an item of unknown kind the item search does not find: the plain search once, then \"none listed\"", function()
    local w = World()
    w.Send({ key = tostring(BAG), need = 1 })
    w.Wait(3.1) -- asked at 0.5 s, 2 s for its data, answered 0.4 s later, read 0.6 s after that
    H.same({ w.Sent(), w.Row().live }, { "item 4499", false }, "the item search")
    w.Wait(0.5)
    H.same({ w.Cheapest(), w.Row().live }, { "-", false }, "its empty answer proves nothing yet")
    w.Wait(2)
    H.eq(w.Sent(), "item 4499, plain 4499", "the plain one follows once")
    H.same({ w.Row().live, w.Cheapest(), w.Note() }, { true, "none listed", "1 of 1 checked live" }, "both found nothing")
    H.eq(w.Ends(), "item empty, plain empty", "the trace")
    -- a stackable good that no item search finds: the plain one lists it
    w = World()
    w.ah.units[CLOTH] = { { auctionID = 1, unitPrice = 90, quantity = 40, numOwnerItems = 0, owners = { "Someone" } } }
    w.Send({ key = tostring(CLOTH), need = 20 })
    w.Wait(6)
    H.same({ w.Sent(), w.Row().live, w.Row().cheapest, w.Button() }, { "item 2589, plain 2589", true, 90, "Buy 20" },
        "found the second time")
end)

H.test("a known kind with nothing listed: one search, then \"none listed\"", function()
    local w = World()
    w.ah.auctions[SWORD] = nil
    w.Send(Gear(w))
    w.Wait(3)
    H.same({ w.Sent(), w.Cheapest(), w.Note() }, { "item 2488", "none listed", "1 of 1 checked live" }, "none listed")
end)

H.test("no answer: once more by itself, then the bar says so, Refresh is on, the item is not checked; Refresh checks again", function()
    local w = World()
    w.ah.silent = true
    w.Send(Gear(w, GORILLA))
    w.Wait(2)
    H.same({ w.Line(), w.Refresh().enabled }, { "Checking the price at the AH...", true }, "the first search is on its way")
    w.Wait(2.5)
    H.same({ w.Sent(), w.Line() }, { "item 2488, item 2488", "Checking the price at the AH..." }, "the second one")
    w.Wait(3)
    H.same({ w.Line(), w.Refresh().enabled, w.Button() }, { NOT_ANSWERED, true, "Buy (off)" }, "failed: no live price, nothing to buy")
    H.same({ w.Row().live, w.Cheapest(), w.Note() }, { false, "~ 52s 0c", "0 of 1 checked live" }, "the scan's price, not checked")
    w.Wait(30)
    H.eq(#w.ah.sent, 2, "not asked over and over")
    H.eq(w.Ends(), "item no answer, item no answer", "the trace")
    w.ah.silent = false
    UI.Fire(w.Refresh(), "OnClick")
    H.same({ #w.ah.sent, w.Line(), w.Refresh().enabled }, { 3, "Checking the price at the AH...", true }, "Refresh: a new check, shown at once")
    w.Wait(2)
    H.same({ w.Row().live, w.Button() }, { true, "Buy 1" }, "live")
end)

H.test("prices over a minute old: Buy stays on; the row clicked again whose check fails: on again, the bar says so (FRV-934)", function()
    local w = World()
    w.Send(Gear(w, GORILLA))
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "(live)")
    w.ah.silent = true
    w.Wait(70)
    H.same({ w.Button(), #w.ah.sent }, { "Buy 1", 1 }, "old: still on, nothing by itself")
    w.FM.BuySelect(w.Row())
    H.same({ w.Button(), w.Line() }, { "Buy (off)", "Checking the price at the AH..." }, "clicked again: checked again, Buy waits")
    w.Wait(8)
    H.same({ w.Button(), w.Line(), #w.ah.sent }, { "Buy 1", "The AH did not answer: these prices are 1m old.", 3 },
        "it failed: the price known can be bought at")
end)

-- Stackable goods with one auction each of 40 units at 90, told by their stack size
local function Goods(w, n)
    local items = {}
    for i = 1, n do
        local id = 7000 + i
        w.ah.stack[id] = 20
        w.ah.units[id] = { { auctionID = i, unitPrice = 90, quantity = 40, numOwnerItems = 0, owners = { "Someone" } } }
        w.FM.R().names[tostring(id)] = "Good " .. i
        items[i] = { key = tostring(id), need = 10, price = 100 }
    end
    return items
end

H.test("the selected row's check that takes long: after 8 s an older price can be bought at; its late answer sets Up to (FRV-934)", function()
    local w = World()
    local item = Goods(w, 1)[1]
    item.price = nil -- (without a max price of its own)
    w.Send(item)
    w.Wait(70)
    H.eq(w.Button(), "Buy 10", "(checked)")
    w.FM.SearchRequestAsked = function() return true end -- the AH is busy: the request waits its turn
    local ask = w.FM.SearchRequest
    w.FM.SearchRequest = function() return true end
    w.FM.BuySelect(w.Row())
    w.Wait(7)
    H.eq(w.Button(), "Buy (off)", "waiting")
    w.Wait(2)
    H.eq(w.Button(), "Buy 10", "not longer than 8 s")
    w.FM.SearchRequest = ask
    w.ah.units[7001][1].unitPrice = 120
    w.FM.SearchRequest("7001", "c", "undercut")
    local paused
    for _ = 1, 30 do
        w.Wait(0.1)
        if w.FM.buyState.form.upTo == 120 then
            paused = w.Button()
            break
        end
    end
    H.eq(paused, "Buy 10 (off)", "dearer: off for a moment, a click meant for 90 does not buy at 120")
    w.Wait(1)
    w.Press()
    H.same(w.started, { "7001x10" }, "then at the price shown")
end)

H.test("a newer snapshot takes the selected row's live price away: one check, no matter whether it is answered (FRV-934)", function()
    local w = World()
    w.Send(Goods(w, 1)[1])
    w.Wait(5)
    H.same({ #w.ah.sent, w.Button() }, { 1, "Buy 10" }, "(checked)")
    local r = w.FM.R()
    r.last = { t = w.FM.Now(), fp = {}, source = "fm" }
    w.FM.RefreshTable(w.FM.AHPageView("buy"))
    w.Wait(3)
    H.same({ #w.ah.sent, w.Button() }, { 2, "Buy 10" }, "checked again by itself")
    w.ah.silent = true
    r.last = { t = w.FM.Now(), fp = {}, source = "fm" }
    w.Wait(60)
    H.same({ #w.ah.sent, w.Button() }, { 4, "Buy (off)" }, "no answer: the search and its second try, then it waits for you")
end)

H.test("the client refuses the call: once more, then the failed state", function()
    local w = World()
    w.ah.refuse = true
    w.Send(Gear(w, GORILLA))
    w.Wait(3)
    H.same({ w.Sent(), w.Line(), w.Refresh().enabled, w.Note() },
        { "item 2488, item 2488", NOT_ANSWERED, true, "0 of 1 checked live" }, "failed")
    H.eq(w.Ends(), "item refused, item refused", "the trace")
    w.ah.refuse = false
    w.FM.BuySelect(w.Row()) -- a click on the row asks again too
    w.Wait(2)
    H.eq(w.Row().live, true, "live")
end)

H.test("the tab hidden while a check has no answer: it is not sent again, and shown again the row is checked once", function()
    local w = World()
    w.ah.silent = true
    w.Send(Gear(w, GORILLA))
    w.Wait(1)
    H.eq(#w.ah.sent, 1, "(asked)")
    AH.Leave(w.env)
    w.Wait(8)
    H.eq(#w.ah.sent, 1, "nothing more")
    w.ah.silent = false
    w.FM.OpenTable("buy")
    w.Wait(2)
    H.same({ #w.ah.sent, w.Row().live, w.Button() }, { 2, true, "Buy 1" }, "its price was still missing")
    AH.Leave(w.env)
    w.Wait(90)
    w.FM.OpenTable("buy")
    w.Wait(30)
    H.same({ #w.ah.sent, w.Button() }, { 2, "Buy 1" }, "checked before: hidden and shown it asks nothing")
end)

H.test("another asker's check that brought only a first batch: the tab asks the item itself, unless it waited for it too", function()
    for _, when in ipairs({ "read before the tab opens", "on its way while the tab opens" }) do
        local w = World()
        w.ah.stack[CLOTH], w.ah.part = 20, true
        w.ah.units[CLOTH] = { { auctionID = 1, unitPrice = 90, quantity = 40, numOwnerItems = 0, owners = { "Someone" } } }
        w.FM.SearchRequest(tostring(CLOTH), "c", "undercut")
        if when == "read before the tab opens" then w.Wait(3) end
        H.eq(w.Sent(), "plain 2589", when .. " (Undercut scan's search)")
        w.Send({ key = tostring(CLOTH), need = 20 })
        w.Wait(4)
        -- one on its way is the tab's too (FRV-728: two askers of one item share its search)
        local searches = when == "read before the tab opens" and "plain 2589, plain 2589" or "plain 2589"
        H.same({ w.Sent(), w.Row().live, w.Button() }, { searches, true, "Buy 20" }, when)
        w.Wait(20)
        H.eq(w.Sent(), searches, when .. ": its own first batch is an answer")
    end
end)

H.test("a row is priced while Blizzard's Post page shows another item, and no bar shows another's check (FRV-728)", function()
    local w = World()
    w.env.AuctionHouseFrame.CommoditiesSellFrame = { IsShown = function() return true end }
    w.FM.SnipePageInTheWay = function() return "sell" end
    w.Send(Gear(w, GORILLA))
    w.Wait(2)
    H.same({ w.Row().live, w.Button() }, { true, "Buy 1" }, "within seconds")
    -- another asker's check of the same item, over the fresh price: the bar does not change
    w.FM.SnipePageInTheWay = nil
    w.env.AuctionHouseFrame.CommoditiesSellFrame = nil
    w.ah.silent = true
    w.FM.SearchRequest(tostring(SWORD), "i", "undercut")
    w.Wait(1)
    H.same({ #w.ah.sent, w.Button() }, { 2, "Buy 1" }, "Undercut scan's search is not the bar's")
end)

local function Select(w, key)
    for _, row in ipairs(w.FM.AHPageView("buy").rowsCache) do
        if row.key == key then return w.FM.BuySelect(row) end
    end
    error("no row " .. key)
end

H.test("five minutes at the AH with a list of five and one row selected: one search, none later (FRV-729)", function()
    local w = World()
    w.FM.BuyShowSelection("Five", Goods(w, 5))
    w.Wait(2)
    H.same({ w.Sent(), w.Button(), w.Note() }, { "plain 7001", "Buy 10", "1 of 5 checked live" }, "the row sent")
    w.Wait(300)
    H.same({ w.Sent(), w.Button() }, { "plain 7001", "Buy 10" }, "nothing by time, and Buy stays on")
    w.Press()
    w.Press()
    H.same({ w.started, #w.ah.sent }, { { "7001x10" }, 1 }, "the click buys: the AH names its price now")
    -- another row by a click: once, and not again while its price is younger than a minute
    w.env.FireEvent("COMMODITY_PURCHASE_FAILED")
    w.Wait(3)
    local before = #w.ah.sent
    Select(w, "7003")
    w.Wait(2)
    Select(w, "7001")
    Select(w, "7003")
    w.Wait(2)
    H.eq(#w.ah.sent, before + 1, "one search of the row clicked")
end)

H.test("Buy never goes off by itself: Refresh, another tab's search and the time leave it on (FRV-934)", function()
    local w = World()
    w.Send(Goods(w, 1)[1])
    w.Wait(2)
    H.eq(w.Button(), "Buy 10", "(checked)")
    for i = 1, 1200 do
        if i % 150 == 0 then UI.Fire(w.Refresh(), "OnClick") end
        if i % 170 == 0 then w.FM.SearchRequest("7001", "c", "undercut") end
        w.Wait(0.1)
        H.eq(w.Button(), "Buy 10", "after " .. i / 10 .. " s")
    end
    H.eq(#w.ah.sent > 8, true, "(they did search)")
end)

H.test("Check all: every row once, a second click stops it, so does another list (FRV-729)", function()
    local w = World()
    local FM = w.FM
    FM.BuyShowSelection("Five", Goods(w, 5))
    local button = FM.AHPageView("buy").frame.buyControls.checkAll
    w.Wait(2)
    H.same({ button:GetText(), button.enabled, #w.ah.sent }, { "Check all", true, 1 }, "(the selected row is checked)")
    UI.Fire(button, "OnClick")
    H.eq(button:GetText(), "Stop", "it runs")
    w.Wait(20)
    H.same({ w.Sent(), w.Note(), button:GetText() },
        { "plain 7001, plain 7001, plain 7002, plain 7003, plain 7004, plain 7005", "5 of 5 checked live", "Check all" }, "each row once, in order")
    w.Wait(120)
    H.eq(#w.ah.sent, 6, "and no more")
    -- stopped: the one on its way is the last one
    UI.Fire(button, "OnClick")
    w.Wait(0.2)
    UI.Fire(button, "OnClick")
    H.eq(button:GetText(), "Check all", "stopped")
    w.Wait(20)
    H.same({ #w.ah.sent, FM.SearchRequestCount("buy") }, { 7, 0 }, "nothing waits")
    -- another list chosen, and the tab hidden
    for _, how in ipairs({ "another list", "hidden" }) do
        FM.BuyShowSelection("Five", Goods(w, 5))
        w.Wait(2)
        UI.Fire(button, "OnClick")
        w.Wait(0.2)
        local sent = #w.ah.sent
        if how == "hidden" then AH.Leave(w.env) else FM.BuySetList("favs") end
        w.Wait(20)
        FM.OpenTable("buy")
        w.Wait(5)
        H.same({ #w.ah.sent - sent, FM.SearchRequestCount("buy"), button:GetText() }, { 0, 0, "Check all" }, how)
    end
end)

H.test("Check all: one item without an answer does not hold up the rest; what it waits for shows in the footer (FRV-729)", function()
    local w = World()
    local FM = w.FM
    FM.BuyShowSelection("Three", Goods(w, 3))
    local button = FM.AHPageView("buy").frame.buyControls.checkAll
    w.Wait(2)
    FM.SnipePageInTheWay = function() return "sell" end -- Blizzard's Post page of another item
    UI.Fire(button, "OnClick")
    w.Wait(3)
    H.same({ #w.ah.sent, button:GetText() }, { 1, "Stop" }, "its checks wait for the page")
    H.eq(FM.BuyFooterNote():find("the check waits until you leave it", 1, true) ~= nil, true, FM.BuyFooterNote())
    Select(w, "7002")
    w.Wait(2)
    H.same({ #w.ah.sent, w.Row() and w.Button() }, { 2, "Buy 10" }, "a row you click does not")
    FM.SnipePageInTheWay = nil
    w.ah.units[7001] = nil -- (its answers stay away)
    local search = w.env.C_AuctionHouse.SendSearchQuery
    w.env.C_AuctionHouse.SendSearchQuery = function(itemKey, ...)
        w.ah.silent = itemKey.itemID == 7001
        return search(itemKey, ...)
    end
    w.Wait(25)
    H.eq(w.Sent(), "plain 7001, plain 7002, plain 7001, plain 7001, plain 7003", "7001 twice without an answer, 7002 was answered since, 7003")
    H.same({ button:GetText(), FM.BuyFooterNote():find("waits", 1, true) }, { "Check all", nil }, "over")
end)

H.test("Favorites' \"Search all at the AH\": the Buy tab with Check all started (FRV-729)", function()
    local w = World()
    local FM, favorites = w.FM, {}
    for _, item in ipairs(Goods(w, 3)) do favorites[item.key] = true end
    FM.GetSettings().favorites = favorites
    w.Wait(5)
    FM.TableUI.SearchFavorites()
    w.Wait(10)
    H.same({ w.Sent(), w.Note() }, { "plain 7001, plain 7002, plain 7003", "3 of 3 checked live" }, "each once")
end)

H.test("the panel's age behind the Market Data's prices: a variant's of your own snapshot, the item's of theirs (FRV-817)", function()
    local w = World()
    local FM = w.FM
    local item = Gear(w, GORILLA)
    local key, price = item.key, FM.Enc(5200)
    local own = { t = FM.Now() - 30 * 3600, source = "fm", fp = { [key] = "?:1:" .. price .. ":3" },
        gear = { [key] = FM.GearVariant(GORILLA) .. "=" .. price .. ":1:3" } }
    FM.R().last = { t = FM.Now() - 3600, source = "pack", own = own, fp = { [key] = "p:1:" .. FM.Enc(4000) .. ":3" },
        gear = { [key] = "=" .. FM.Enc(4000) .. ":1:3" } }
    FM.R().items[key] = { v = 1 }
    w.ah.silent = true
    w.Send(item)
    w.Wait(8)
    H.eq(w.Info(), "Snapshot of " .. FM.FormatAge(30 * 3600) .. " ago  ·  not checked live", "the variant's row")
    w.Send({ key = key, name = item.name, need = 1 })
    w.Wait(8)
    H.eq(w.Info(), "Snapshot of " .. FM.FormatAge(3600) .. " ago  ·  not checked live", "the item's row: its price is the pack's")
end)

H.test("a purchase: one more check of its row, and one of the row the selection moves on to (FRV-729, FRV-934)", function()
    local w = World()
    local FM, env = w.FM, w.env
    FM.BuyShowSelection("Two", Goods(w, 2))
    w.Wait(2)
    w.Press()
    env.FireEvent("COMMODITY_PRICE_UPDATED", 90, 900)
    env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
    w.Wait(1)
    H.same({ FM.buyState.selKey, #w.started }, { "7002", 1 }, "moved on")
    w.Wait(60)
    H.same({ w.Sent(), w.Button() }, { "plain 7001, plain 7002, plain 7001", "Buy 10" }, "each once, the next one is ready")
end)

H.test("Refresh searches again also when the price is fresh, the AH opened again checks nothing (FRV-729)", function()
    local w = World()
    w.Send(Goods(w, 1)[1])
    w.Wait(2)
    UI.Fire(w.Refresh(), "OnClick")
    w.Wait(2)
    H.eq(#w.ah.sent, 2, "searched again")
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    w.Wait(1)
    w.env.FireEvent("AUCTION_HOUSE_SHOW")
    w.FM.OpenTable("buy")
    w.Wait(90)
    H.same({ #w.ah.sent, w.FM.buyState.selected }, { 2, nil }, "another visit: nothing by itself, no row selected")
end)

H.test("a variant's panel: its own auctions and how many others; before a check its snapshot price (FRV-730)", function()
    local w = World()
    w.ah.silent = true
    w.Send(Gear(w, GORILLA))
    local panel = w.FM.AHPageView("buy").frame.buyPanel
    local function Lines()
        local out = {}
        for i, frame in ipairs(panel.box.rows) do out[i] = frame.line.state .. (frame.line.unit or frame.line.n) end
        return table.concat(out, " ")
    end
    w.Wait(8)
    H.same({ Lines(), w.Info() }, { "old5200", "Snapshot of 2m ago  ·  not checked live" }, "the row's own price")
    w.ah.silent = false
    UI.Fire(w.Refresh(), "OnClick")
    w.Wait(2)
    H.same({ Lines(), w.Info() }, { "buy5200 buy5300 others1", "Checked 0m ago  ·  2 listed" }, "its two auctions, the Boar's counted")
end)

H.test("what the tab's check waits for shows in the bar; Refresh stays on and puts it first again (FRV-728)", function()
    local w = World()
    local combat = true
    w.env.InCombatLockdown = function() return combat end
    w.Send(Gear(w, GORILLA))
    w.Wait(1)
    H.same({ w.Sent(), w.Refresh().enabled }, { "", true }, "in combat nothing goes")
    H.eq(w.FM.SearchRequestText(tostring(SWORD), "buy", Gear(w, GORILLA).bonus), "In combat: the check waits.", "why")
    w.FM.SearchRequest("2589", "c", "sell", true)
    UI.Fire(w.Refresh(), "OnClick")
    H.eq(w.FM.searchQueue.requests[1].key, tostring(SWORD), "first again")
    combat = false
    w.Wait(2)
    H.eq(w.Row().live, true, "then it goes")
end)

---------------------------------------------------------------- one variant's answer (FRV-727)

local function Bonus(w, link) return w.FM.GearBonusKey(w.FM.GearVariant(link)) end

H.test("a variant's own answer after the item's: that variant changes, the other keeps its listings, the item its time", function()
    local w = World()
    local FM, key = w.FM, tostring(SWORD)
    local watched = {}
    FM.WatchOf = function() return { d = 5000 } end
    FM.WatchSearched = function(_, ladder) watched[#watched + 1] = ladder[1] and ladder[1][1] or "none" end
    w.Send(Gear(w, GORILLA))
    w.Wait(2)
    local whole = FM.live[key]
    H.same({ w.Row().cheapest, w.Row().listed, whole.qty, w.Info():match("%d+ listed") }, { 5200, 2, 3, "2 listed" },
        "the item's answer: the row and the panel count its variant")
    local saved = FM.R().items[key].s
    AH.Leave(w.env) -- (the tab's own checks rest)
    w.Wait(10)
    -- "of the Boar" searched alone: a new, cheaper one
    w.ah.auctions[SWORD] = { w.Auction(104, 4000, BOAR), w.Auction(101, 5100, BOAR) }
    w.BlizzardBuys(BOAR)
    w.Wait(1.5)
    local live = FM.live[key]
    H.same(live.ladder, { { 4000, 1 }, { 5100, 1 }, { 5200, 1 }, { 5300, 1 } }, "its rows in, the others' stay")
    H.same({ live.bonus[Bonus(w, BOAR)], live.bonus[Bonus(w, GORILLA)] }, { { { 4000, 1 }, { 5100, 1 } }, { { 5200, 1 }, { 5300, 1 } } }, "each variant's")
    H.same({ live.t, live.qty, live.aids[104], live.aids[103] }, { whole.t, 4, 1, 1 }, "the item as old as before")
    H.eq(live.bonusAt[Bonus(w, BOAR)] > whole.t + 9, true, "the variant just now")
    H.eq(watched[#watched], 4000, "the watch hears of the cheaper one")
    H.eq(FM.R().items[key].s, saved, "no search record")
    local _, at = FM.BuyPriceOf(key, Bonus(w, BOAR))
    H.same({ at, (select(2, FM.BuyPriceOf(key))) }, { live.bonusAt[Bonus(w, BOAR)], whole.t }, "a row of it is newer than one of the item")
    -- all of them gone: its empty answer takes its listings only
    w.ah.auctions[SWORD] = {}
    w.BlizzardBuys(BOAR)
    w.Wait(1.5)
    H.same(FM.live[key].ladder, { { 5200, 1 }, { 5300, 1 } }, "the other variant's stay")
    -- an item key no browse search listed proves nothing
    w.env.C_AuctionHouse.SendSearchQuery({ itemID = SWORD, itemLevel = 7, itemSuffix = SUFFIX[GORILLA] }, {}, true)
    w.Wait(1.5)
    H.same(FM.live[key].ladder, { { 5200, 1 }, { 5300, 1 } }, "nothing changes")
    -- a scan since: the merged listings are no news for the watch
    FM.R().last = { t = w.env.clock, fp = {}, source = "fm" }
    local n = #watched
    w.Wait(1)
    w.ah.auctions[SWORD] = { w.Auction(105, 3000, BOAR) }
    w.BlizzardBuys(BOAR)
    w.Wait(1.5)
    H.eq(#watched, n, "older than the scan")
end)

H.test("a variant's own answer without one of the item: that variant's row is live, nothing else is judged by it", function()
    local w = World()
    local FM, key = w.FM, tostring(SWORD)
    local watched = 0
    FM.WatchOf = function() return { d = 5000 } end
    FM.WatchSearched = function() watched = watched + 1 end
    w.BlizzardBuys(GORILLA)
    w.Wait(1.5)
    H.same({ FM.live[key], FM.livePartial[key], FM.R().items[key] and FM.R().items[key].s, watched }, { nil, nil, nil, 0 },
        "no listings of the item, no record, no watch")
    w.ah.partItems = true
    w.BlizzardBuys(BOAR)
    w.Wait(1.5)
    H.eq(FM.liveVariant[key].bonusAt[Bonus(w, BOAR)], nil, "the first batch of a longer answer changes nothing: its sort is not known")
    w.ah.partItems, w.ah.silent = nil, true -- what the rows show without a search of their own
    local gorilla = Gear(w, GORILLA)
    gorilla.upTo = 5200
    w.Send(gorilla)
    w.Wait(0.5)
    H.same({ w.Row().live, w.Row().cheapest, w.Row().listed, w.Button(), w.Info():match("%d+ listed") }, { true, 5200, 2, "Buy (off)", "2 listed" },
        "its row; Buy waits, the client's list is the other variant's (FRV-1123)")
    local boar = Gear(w, BOAR)
    boar.price = 5150
    w.Send(boar)
    w.Wait(0.5)
    H.same({ w.Row().live, w.Cheapest() }, { false, "~ 51s 50c" }, "the other variant's row keeps the scan's price")
    w.Send(Gear(w))
    w.Wait(0.5)
    H.same({ w.Row().live, w.Cheapest() }, { false, "-" }, "a row of the item as a whole too, never \"none listed\"")
    -- the item's own answer ends it
    w.ah.silent = false
    UI.Fire(w.Refresh(), "OnClick")
    w.Wait(5)
    H.same({ w.Row().live, w.Row().cheapest, FM.liveVariant[key] }, { true, 5100, nil }, "the whole item")
end)

H.test("a variant's answer does not end the tab's own check of the item", function()
    local w = World()
    w.ah.silent = true
    w.Send(Gear(w, GORILLA))
    w.Wait(0.6)
    H.eq(w.Sent(), "item 2488", "(asked)")
    w.env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = SWORD, itemLevel = 24, itemSuffix = 61 })
    w.Wait(0.5)
    H.eq(w.FM.SearchRequestState(tostring(SWORD), "buy", Gear(w, GORILLA).bonus), "sent", "still waiting for its answer")
end)

---------------------------------------------------------------- variants searched by their own keys (FRV-759)

H.test("a variant's row: the item's name browsed once, then the variant's own key; the next variant needs no browse", function()
    local w = World(true)
    w.Send(Gear(w, GORILLA))
    w.Wait(4)
    H.eq(w.Sent(), "browse Gladius, plain 2488:60", "the keys, then the Gorilla's")
    H.same({ w.Row().live, w.Row().cheapest, w.Row().listed, w.Button() }, { true, 5200, 2, "Buy 1" }, "live")
    H.eq(w.Ends(), "browse rows, variant rows", "the trace")
    local live, at = w.FM.LiveAnswer(tostring(SWORD), Gear(w, BOAR).bonus, 0)
    H.same({ live, at, w.FM.live[tostring(SWORD)] }, { nil, nil, nil }, "no word of the Boar nor of the item")
    local boar = Gear(w, BOAR)
    boar.price = 5150
    w.Send(boar)
    H.eq(w.Cheapest(), "~ 51s 50c", "the Boar's row keeps the scan's price")
    w.Wait(3)
    H.eq(w.Sent(), "browse Gladius, plain 2488:60, plain 2488:61", "its key is known")
    H.same({ w.Row().live, w.Row().cheapest, w.Row().listed }, { true, 5100, 1 }, "live too")
end)

H.test("a variant's row whose key no name tells: the links of the answers do, the cheapest key first", function()
    local w = World(true)
    w.ah.unnamed = true
    w.Send(Gear(w, GORILLA))
    w.Wait(8)
    H.eq(w.Sent(), "browse Gladius, plain 2488:61, plain 2488:60", "the Boar's answer is another variant's")
    H.same({ w.Row().live, w.Row().cheapest, w.Row().listed }, { true, 5200, 2 }, "the Gorilla's")
    local boar = w.FM.LiveAnswer(tostring(SWORD), Gear(w, BOAR).bonus, 0)
    H.same(boar.bonus[Gear(w, BOAR).bonus], { { 5100, 1 } }, "what the first answer told counts for the Boar")
end)

H.test("a variant's answer with a listing whose link tells another variant: never offered as the one asked for", function()
    local w = World(true)
    local stray = w.Auction(104, 100, WHALE)
    stray.itemKey.itemSuffix = SUFFIX[GORILLA] -- (cheap, and under the Gorilla's key)
    w.ah.auctions[SWORD][4] = stray
    w.Send(Gear(w, GORILLA))
    w.Wait(4)
    H.same({ w.Row().live, w.Row().cheapest, w.Row().listed }, { true, 5200, 2 }, "the Gorilla's own")
    H.eq(w.FM.BuyClick(), true, "a click buys")
    H.eq(w.FM.PurchasePending().auctionID, 102, "the Gorilla's cheapest")
end)

H.test("a variant nobody lists: none listed after a complete browse answer, not checked after a part of one", function()
    local w = World(true)
    w.Send(Gear(w, WHALE))
    w.Wait(6)
    H.same({ w.Sent(), w.Row().live, w.Cheapest() }, { "browse Gladius", true, "none listed" }, "not among the keys")
    H.same({ w.FM.live[tostring(SWORD)], w.FM.LiveAnswer(tostring(SWORD), nil, 0) }, { nil, nil }, "the item itself is not called unlisted")
    w = World(true)
    w.ah.page = 1
    w.env.C_AuctionHouse.HasFullBrowseResults = function() return false end -- (its end never comes)
    w.Send(Gear(w, WHALE))
    w.Wait(12)
    H.same({ w.Sent(), w.Row().live, w.Line() }, { "browse Gladius, more, more, more", false, NOT_ANSWERED }, "four batches at most")
end)

H.test("a long browse answer: more is asked for only until the variant's key is there", function()
    local w = World(true)
    w.ah.auctions[SWORD][4] = w.Auction(104, 9000, WHALE)
    w.ah.page = 1
    w.Send(Gear(w, GORILLA))
    w.Wait(5)
    H.eq(w.Sent(), "browse Gladius, more, plain 2488:60", "the Gorilla's is the second row")
    H.eq(w.Row().live, true, "live")
end)

H.test("no answer to a variant's key: once more, then the bar says so; Refresh asks again", function()
    local w = World(true)
    w.ah.deaf = { [60] = true }
    w.Send(Gear(w, GORILLA))
    w.Wait(9)
    H.same({ w.Sent(), w.Row().live, w.Line() }, { "browse Gladius, plain 2488:60, plain 2488:60", false, NOT_ANSWERED }, "twice")
    w.ah.deaf = nil
    UI.Fire(w.Refresh(), "OnClick")
    w.Wait(2)
    H.eq(w.Row().live, true, "answered")
end)

H.test("the item as a whole: its variants' answers together; the cheapest three tell the listings up to the fourth", function()
    local w = World(true)
    local key = tostring(SWORD)
    w.Send(Gear(w))
    w.Wait(6)
    H.eq(w.Sent(), "browse Gladius, plain 2488:61, plain 2488:60, plain 2488:61",
        "each key, the cheapest first; then the one Buy takes again, as the client sells from its last list only (FRV-1123)")
    H.same({ w.Row().live, w.Row().cheapest, w.Row().listed }, { true, 5100, 3 }, "all of them")
    H.same(w.FM.live[key].ladder, { { 5100, 1 }, { 5200, 1 }, { 5300, 1 } }, "a full answer")
    H.eq(w.FM.R().items[key] and w.FM.R().items[key].s, nil, "no search record of answers put together")
    w = World(true)
    local list = w.ah.auctions[SWORD]
    list[4], list[5], list[6] = w.Auction(104, 5250, WHALE), w.Auction(105, 5280, POWER), w.Auction(106, 5290, BOAR)
    w.Send(Gear(w))
    w.Wait(8)
    H.eq(w.Sent(), "browse Gladius, plain 2488:61, plain 2488:60, plain 2488:62, plain 2488:61", "three keys, then the cheapest one's")
    H.eq(w.FM.live[key], nil, "not the item's whole list")
    local part = w.FM.livePartial[key]
    H.same({ part.ladder, part.partial, part.upTo }, { { { 5100, 1 }, { 5200, 1 }, { 5250, 1 } }, true, 5279 }, "every listing under Power's")
    H.same({ w.Row().live, w.Row().cheapest }, { true, 5100 }, "enough for the row")
end)

H.test("the item as a whole: a variant that does not answer ends what is known at its price, the cheapest one everything", function()
    local w = World(true)
    local key = tostring(SWORD)
    w.ah.deaf = { [60] = true }
    w.Send(Gear(w))
    w.Wait(10)
    H.same({ w.FM.live[key], w.FM.livePartial[key].upTo, w.Row().cheapest }, { nil, 5199, 5100 }, "up to the Gorilla's")
    w = World(true)
    w.ah.deaf = { [61] = true }
    w.Send(Gear(w))
    w.Wait(10)
    H.same({ w.FM.live[key], w.FM.livePartial[key], w.Row().live, w.Line() }, { nil, nil, false, NOT_ANSWERED }, "nothing under the Boar's is known")
end)

H.test("a part of the item's variants put together says nothing of one it leaves out: its row keeps its own answer", function()
    local w = World(true)
    local list = w.ah.auctions[SWORD]
    list[4], list[5] = w.Auction(104, 5250, WHALE), w.Auction(105, 5280, POWER)
    local key, power = tostring(SWORD), Gear(w, POWER)
    power.name, power.price = OF[63], 5000
    w.Send(power)
    w.Wait(4)
    H.same({ w.Row().live, w.Row().cheapest }, { true, 5280 }, "checked")
    w.Send(Gear(w))
    w.Wait(8)
    H.eq(w.FM.livePartial[key].upTo, 5279, "the item as a whole: every listing under Power's")
    w.Send(power)
    H.same({ w.Row().live, w.Row().cheapest, w.Cheapest():find("none") }, { true, 5280, nil }, "still its own price")
    -- no answer of its own: not live, never "none listed"
    w.FM.liveVariant[key] = nil
    H.same({ w.Row().live, w.Cheapest():find("none") }, { false, nil }, "not told")
    H.eq(w.FM.LiveAnswer(key, Gear(w, BOAR).bonus, 0, true), w.FM.livePartial[key], "one it lists is told")
end)

---------------------------------------------------------------- a watched item with variants, the sniper window open (FRV-778)

-- The world with the sniper window open and a watch on the sword (spec), the marketplace's Buy tab without a check of its own
local function WatchWorld(spec)
    local w = World(true)
    local FM, env = w.FM, w.env
    w.ah.stack[SWORD], w.ah.stack[CLOTH] = 1, 20
    FM.MarkVariants(tostring(SWORD))
    H.eq(FM.WatchSave(tostring(SWORD), spec, env.clock), true, "the watch is saved")
    FM.GetSettings().snipeRequireUnits = false
    FM.snipeWindowShown = true
    function w.Start() FM.SnipeStart() end
    function w.Watch() return FM.WatchOf(tostring(SWORD)) end
    return w
end

H.test("a watched item with variants: its variants' own keys while the sniper window is open, never the bare item ID", function()
    local w = WatchWorld({ d = 5150 })
    w.Start()
    w.Wait(8)
    H.eq(w.Sent(), "browse Gladius, plain 2488:61, plain 2488:60", "one search a turn, the cheapest variant first")
    H.same({ w.Watch().pr, w.Watch().un, w.Watch().cs, w.Watch().m.d ~= nil }, { 5100, 1, "search", true }, "Drops to 51s 50c is met")
    H.eq(w.Ends(), "browse rows, variant rows, variant rows", "the first check of the visit is in the search log")
    w.Wait(20)
    H.eq(#w.ah.sent, 3, "not again at once")
    w.Wait(20)
    H.eq(select(2, w.Sent():gsub("browse Gladius", "")), 2, "checked again half a minute later: " .. w.Sent())
    H.eq(select(2, w.Ends():gsub("browse", "")), 1, "not logged again")
    H.eq(w.Sent():find("item ", 1, true), nil, "the bare item ID is never searched")
end)

H.test("a watched item with more variants than a check reads: the cheapest of them meets the watch", function()
    local w = WatchWorld({ d = 5150, u = 5000 })
    local list = w.ah.auctions[SWORD]
    list[4], list[5] = w.Auction(104, 5250, WHALE), w.Auction(105, 5280, POWER)
    w.Start()
    w.Wait(11)
    H.same({ w.FM.live[tostring(SWORD)], w.Watch().pr, w.Watch().m.d ~= nil, w.Watch().m.u ~= nil }, { nil, 5100, true, true }, "a part of the item's list")
end)

H.test("a watched item: listings of an earlier check that are gone never meet it again while its variants are read", function()
    local w = WatchWorld({ d = 5150, u = 7000 })
    local seen, Searched = {}, w.FM.WatchSearched
    w.FM.WatchSearched = function(key, ladder, ...)
        seen[#seen + 1] = ladder[1] and ladder[1][1] or "none"
        return Searched(key, ladder, ...)
    end
    w.Start()
    w.Wait(8)
    H.same({ seen, w.FM.live[tostring(SWORD)] ~= nil, w.Watch().m.d ~= nil }, { { 5100 }, true, true }, "the whole list, told once")
    -- all sold, four other listings at 80s and more: a check reads three of the four variants
    w.ah.auctions[SWORD] = { w.Auction(111, 8000, WHALE), w.Auction(112, 8100, POWER), w.Auction(113, 8200, BOAR),
        w.Auction(114, 8300, GORILLA) }
    w.Wait(45)
    H.same({ seen, w.Watch().pr, w.Watch().m.d }, { { 5100, 8000 }, 8000, nil }, "only what the check put together: " .. w.Sent())
    -- the one variant known sells before its own search, another one is listed: never "none listed"
    w = WatchWorld({ a = true })
    w.ah.auctions[SWORD] = { w.Auction(101, 5100, BOAR) }
    w.Start()
    w.Wait(8)
    H.eq(w.Watch().pr, 5100, "the Boar's alone")
    w.ah.auctions[SWORD] = { w.Auction(101, 5100, BOAR), w.Auction(102, 9000, GORILLA) }
    for _ = 1, 400 do
        if select(2, w.Sent():gsub("browse", "")) == 2 then break end
        w.Wait(0.1)
    end
    w.Wait(0.5)
    w.ah.auctions[SWORD] = { w.Auction(102, 9000, GORILLA) }
    w.Wait(8)
    H.same({ w.Watch().pr, w.Watch().ag }, { 9000, nil }, "the other one is listed: " .. w.Sent())
end)

H.test("a watched item checked on the Buy tab meanwhile: that check is an ordinary one, it ends without the sniper", function()
    local key = tostring(SWORD)
    -- during the watch's browse search, and between two of its turns
    for _, wait in ipairs({ "sent", "turn" }) do
        local w = WatchWorld({ d = 5150 })
        local q = w.FM.searchQueue
        w.Start()
        for _ = 1, 100 do
            if wait == "sent" and q.waiting or wait == "turn" and q.watch and q.watch.ready then break end
            w.Wait(0.05)
        end
        H.eq(q.watch ~= nil, true, wait .. ": the watch's check runs")
        w.Send(Gear(w))
        w.FM.BuyDrive() -- (the tab asks at its half second)
        w.FM.SnipeStop()
        H.eq(q.watch, nil, wait .. ": it is the Buy tab's now")
        H.eq(w.FM.SearchRequestState(key, "buy") ~= nil, true, wait .. ": the bar has a state to show")
        w.Wait(10)
        H.same({ w.Row().live, w.Row().cheapest, w.Watch().pr }, { true, 5100, 5100 }, wait .. ": live, the watch knows it: " .. w.Sent())
    end
end)

H.test("a watched item: an answer that is not complete never says that nothing is listed", function()
    -- fewer units known than the watch counts
    local w = WatchWorld({ u = 90000, a = true, n = 4 })
    local list = w.ah.auctions[SWORD]
    list[4], list[5] = w.Auction(104, 5250, WHALE), w.Auction(105, 5280, POWER)
    list[3] = w.Auction(103, 5300, GORILLA)
    w.Start()
    w.Wait(11)
    H.same({ w.FM.livePartial[tostring(SWORD)].qty, w.Watch().pr, w.Watch().ct, w.Watch().ag, w.Watch().at }, { 3, nil, nil, nil, nil },
        "3 units known, 4 asked for: nothing told")
    -- the cheapest variant does not answer
    w = WatchWorld({ u = 90000, a = true })
    w.ah.deaf = { [61] = true }
    w.Start()
    w.Wait(30)
    H.same({ w.Watch().pr, w.Watch().ct, w.Watch().ag }, { nil, nil, nil }, "nothing told")
    H.eq(w.Sent(), "browse Gladius, plain 2488:61, plain 2488:61, plain 2488:60", "once more, then it rests")
    w.ah.deaf = nil
    w.Wait(120)
    H.eq(w.Watch().pr, 5100, "checked again 2 minutes later")
    -- no answer to the browse search
    w = WatchWorld({ a = true })
    w.ah.silent = true
    w.Start()
    w.Wait(20)
    H.same({ w.Sent(), w.Watch().pr, w.Watch().ag }, { "browse Gladius, browse Gladius", nil, nil }, "nothing told")
end)

-- FRV-792: the sword was checked (the Boar at 51s), then everything sold and one Boar and one Gorilla came at 80s and 82s;
-- the next check's searches of the Boar take slow seconds each. seen: the cheapest price of every list the watch was told
local function SlowWorld(slow)
    local w = WatchWorld({ d = 5150 })
    w.seen = {}
    local Searched = w.FM.WatchSearched
    w.FM.WatchSearched = function(key, ladder, ...)
        w.seen[#w.seen + 1] = ladder[1] and ladder[1][1] or "none"
        return Searched(key, ladder, ...)
    end
    w.env.C_AuctionHouse.IsThrottledMessageSystemReady = function() return not w.hold end
    w.Start()
    w.Wait(8)
    H.same({ w.seen, w.Watch().pr }, { { 5100 }, 5100 }, "the first check")
    w.ah.auctions[SWORD] = { w.Auction(111, 8000, BOAR), w.Auction(112, 8200, GORILLA) }
    w.ah.slow, w.ah.sent = { [61] = slow }, {}
    -- until the search `n` of the check went out
    function w.Until(n)
        for _ = 1, 600 do
            if #w.ah.sent >= n then return end
            w.Wait(0.1)
        end
        error("never sent: " .. w.Sent())
    end
    return w
end

H.test("a watched item: a variant's answer that comes late, before the search goes out again, is the check's (FRV-792)", function()
    local w = SlowWorld({ 4 })
    w.Until(2)
    w.hold = true -- (the AH's throttle keeps the next search back)
    w.Wait(3.5)
    H.same({ w.FM.searchQueue.watch.ready, w.FM.searchQueue.watch.tries }, { true, 1 }, "given up, it waits to go out again")
    w.Wait(1.5)
    H.same({ w.seen, w.Watch().pr }, { { 5100 }, 5100 }, "the answer alone tells the watch nothing")
    w.hold = false
    w.Wait(8)
    H.eq(w.Sent(), "browse Gladius, plain 2488:61, plain 2488:60", "no second search of it")
    H.same({ w.seen, w.Watch().pr, w.Watch().m.d }, { { 5100, 8000 }, 8000, nil }, "what the check put together, told once")
end)

H.test("a watched item: a variant given up is still the check's when its answer comes between two turns (FRV-792)", function()
    local w = SlowWorld({ 13, 60 })
    w.Until(3)
    w.Wait(2.5)
    w.hold = true
    w.Wait(4)
    H.same({ w.FM.searchQueue.watch.ready, w.FM.searchQueue.watch.tries }, { true, 0 }, "searched twice, the next variant is due")
    H.eq(w.Sent(), "browse Gladius, plain 2488:61, plain 2488:61", "(both of the Boar)")
    w.Wait(4)
    w.hold = false
    w.Wait(4)
    H.same({ w.seen, w.Watch().pr }, { { 5100, 8000 }, 8000 }, "its listings are in the check: " .. w.Sent())
end)

H.test("a watched item: a variant's late answer while the check waits for the next one's (FRV-792)", function()
    local w = SlowWorld({ 7.5, 60 })
    w.ah.slow[60] = { 2.8 }
    w.Until(4)
    for _ = 1, 100 do -- until the Boar's came, the Gorilla's still on its way
        if w.FM.live[tostring(SWORD)].ladder[1][1] ~= 5100 then break end
        w.Wait(0.1)
    end
    H.same({ w.FM.searchQueue.waiting ~= nil, w.seen }, { true, { 5100 } }, "the check runs, nothing told yet")
    w.Wait(8)
    H.same({ w.seen, w.Watch().pr }, { { 5100, 8000 }, 8000 }, "both variants are in the check: " .. w.Sent())
end)

H.test("a watched item: a variant's answer no check can take any more tells the watch nothing (FRV-792)", function()
    -- the Boar never answers in time: the check ends knowing nothing under its price, then both answers come
    local w = SlowWorld({ 14, 14 })
    w.Until(4)
    w.Wait(4)
    H.eq(w.FM.searchQueue.watch, nil, "the check is over")
    w.Wait(12)
    H.same({ w.seen, w.Watch().pr, w.Watch().m.d ~= nil }, { { 5100 }, 5100, true }, "nothing told: " .. w.Sent())
    H.eq(w.FM.live[tostring(SWORD)].ladder[1][1], 8000, "the item's live list has the Boar's own listing now")
    H.eq(next(w.FM.searchQueue.lone), nil, "nothing left over")
    -- somebody's search of the variant afterwards tells the watch, as before
    w.ah.slow = nil
    w.Wait(35)
    local told = #w.seen
    w.env.C_AuctionHouse.SendSearchQuery({ itemID = SWORD, itemLevel = 24, itemSuffix = 61 }, {}, true)
    w.Wait(1.2)
    H.eq(#w.seen > told, true, "Blizzard's Buy page of the Boar")
end)

H.test("a watched item a complete browse answer does not list: none listed", function()
    local w = WatchWorld({ a = true })
    w.ah.auctions[SWORD] = {}
    w.Start()
    w.Wait(4)
    H.same({ w.Sent():match("^browse Gladius"), w.Watch().pr, w.Watch().ag }, { "browse Gladius", false, true }, "gone")
end)

H.test("a watched item's browse answer in several batches: each takes a turn", function()
    local w = WatchWorld({ d = 5150 })
    w.ah.page = 1
    w.Start()
    w.Wait(3)
    H.eq(w.Sent(), "browse Gladius, more", "the next rows 2 s later, not at once")
    w.Wait(6)
    H.eq(w.Sent(), "browse Gladius, more, plain 2488:61, plain 2488:60", "then its variants")
    H.eq(w.Watch().pr, 5100, "checked")
end)

H.test("a watched item's browse search leaves the list of your own search alone for 5 minutes", function()
    local w = WatchWorld({ d = 5150 })
    w.env.C_AuctionHouse.SendBrowseQuery({ searchString = "Linen" })
    w.Start()
    w.Wait(290)
    H.eq(w.Sent(), "browse Linen", "nothing of the watch goes out, also not the search nobody answers")
    w.Wait(20)
    H.eq(w.Sent(), "browse Linen, browse Gladius, plain 2488:61, plain 2488:60", "then it is checked")
    -- your search in the middle of a check: the check ends, your list stays
    w = WatchWorld({ d = 5150 })
    w.ah.silent = true
    w.Start()
    w.Wait(1)
    w.ah.silent = nil
    w.env.C_AuctionHouse.SendBrowseQuery({ searchString = "Linen" })
    w.Wait(60)
    H.eq(w.Sent(), "browse Gladius, browse Linen", "no second one over yours")
end)

H.test("a watched item with variants keeps to the sniper's round and waits for a hit", function()
    local w = WatchWorld({ d = 5150 })
    local FM = w.FM
    w.ah.units[CLOTH] = { { unitPrice = 500, quantity = 5, numOwnerItems = 0 } }
    FM.SnipeSet(tostring(CLOTH), 100)
    w.Start()
    w.Wait(12)
    local searches, row = {}, 0
    for i, sent in ipairs(w.ah.sent) do
        row = sent == "plain 2589" and 0 or row + 1
        searches[i] = row
    end
    H.eq(math.max(unpack(searches)), 1, "never two searches of the watch in a row: " .. w.Sent())
    H.eq(w.Sent():find("plain 2488:60", 1, true) ~= nil, true, "its check gets through")
    -- a hit in the middle of a check
    w = WatchWorld({ d = 5150 })
    FM = w.FM
    w.ah.units[CLOTH] = { { unitPrice = 500, quantity = 5, numOwnerItems = 0 } }
    FM.SnipeSet(tostring(CLOTH), 100)
    w.Start()
    for _ = 1, 50 do
        if w.Sent():find("browse", 1, true) then break end
        w.Wait(0.1)
    end
    w.ah.units[CLOTH] = { { unitPrice = 90, quantity = 5, numOwnerItems = 0 } }
    w.Wait(15)
    H.eq(next(FM.snipeState.hits), tostring(CLOTH), "a hit waits for the wheel")
    H.eq(w.Sent():find("2488:", 1, true), nil, "the check goes no further: " .. w.Sent())
    FM.SnipeBuyClick()
    H.eq(w.started[1], "2589x5", "the hit is bought")
end)

H.test("Check all: two variants of one item are two checks, one browse search", function()
    local w = World(true)
    H.eq(w.FM.BuyShowSelection("Gladius", { Gear(w, GORILLA), Gear(w, BOAR) }), true, "two rows")
    w.Wait(0)
    w.FM.BuyCheckAll()
    w.Wait(8)
    H.eq(w.Note(), "2 of 2 checked live", "both")
    H.eq(#w.ah.sent, 3, w.Sent())
    H.eq(w.Sent():find("browse.*browse"), nil, "one browse search")
end)

H.test("an item listed with and without a suffix: Buy only on the list of the auction's own key (FRV-1123)", function()
    -- the client sells an auction only from the list of its own key, the last one searched
    local function Client(prices)
        local w = World(true)
        w.ah.auctions[SWORD] = {}
        for i, a in ipairs(prices) do w.ah.auctions[SWORD][i] = w.Auction(100 + i, a[1], a[2]) end
        w.bids = {}
        w.env.C_AuctionHouse.PlaceBid = function(id)
            for i, a in ipairs(w.ah.auctions[SWORD]) do
                if a.auctionID == id then
                    local taken = w.ah.last == SWORD .. ":" .. a.itemKey.itemSuffix
                    w.bids[#w.bids + 1] = id .. (taken and "" or " not taken")
                    if not taken then return end
                    table.remove(w.ah.auctions[SWORD], i)
                    w.env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
                    w.env.C_Timer.After(0.3, function() w.env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", id) end)
                    return
                end
            end
        end
        w.env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
        return w
    end
    for case, prices in pairs({
        ["the one without a suffix the cheapest, a variant searched last"] = { { 5000, PLAIN }, { 5100, GORILLA }, { 5200, BOAR } },
        ["a variant the cheapest, the one without a suffix searched last"] = { { 5000, BOAR }, { 5100, GORILLA }, { 5200, PLAIN } },
        ["the one without a suffix in the middle"] = { { 5000, BOAR }, { 5100, PLAIN }, { 5200, GORILLA } },
    }) do
        local w = Client(prices)
        local item = Gear(w)
        item.need, item.upTo = 3, 6000
        w.Send(item)
        for n = 1, 3 do
            w.Wait(8)
            H.eq(w.Button(), "Buy 1", case .. ", click " .. n .. ": " .. w.Sent())
            w.Press()
            w.Wait(0.5)
        end
        H.eq(table.concat(w.bids, ", "), "101, 102, 103", case .. ": each with one click")
        local n = #w.ah.sent
        w.Wait(20)
        H.eq(#w.ah.sent - n <= 4, true, case .. ": and no search without end")
    end
    -- one ignored click on the one without a suffix: its own key alone is searched again, then Buy
    local w = Client({ { 5000, PLAIN }, { 5100, GORILLA }, { 5200, BOAR } })
    w.Send(Gear(w))
    w.Wait(8)
    local place, sent = w.env.C_AuctionHouse.PlaceBid, #w.ah.sent
    w.env.C_AuctionHouse.PlaceBid = function() end
    w.Press()
    w.env.C_AuctionHouse.PlaceBid = place
    w.Wait(3)
    H.same({ #w.ah.sent - sent, w.ah.sent[#w.ah.sent], w.Button() }, { 1, "plain 2488", "Buy 1" }, "one search: " .. w.Sent())
    H.eq(w.Line():find("Checked again: click Buy.", 1, true), 1, w.Line())
    -- it is gone from that list: the next one, and the other variants stay
    w.ah.auctions[SWORD][1].buyoutAmount = 5000
    w.env.C_AuctionHouse.PlaceBid = function() end
    w.Press()
    table.remove(w.ah.auctions[SWORD], 1)
    w.Wait(8)
    H.same({ w.Row().cheapest, w.Row().listed }, { 5100, 2 }, "the variants alone: " .. w.Sent())
    -- the Upgrades buy window on the one without a suffix, while the check of the item ends with a variant's key
    w = Client({ { 5000, PLAIN }, { 5100, GORILLA }, { 5200, BOAR } })
    w.FM.UpgradeBuyOpen({ id = "x", key = tostring(SWORD), itemID = SWORD, bonus = "", name = "Gladius", price = 5000 })
    w.FM.ListTouch("upgrade")
    w.Wait(10)
    local state = w.FM.UpgradeBuyState()
    H.same({ state.state, state.buy, w.ah.last }, { "found", true, SWORD .. ":0" }, "its own list: " .. w.Sent())
    local n = #w.ah.sent
    w.Wait(10)
    H.eq(#w.ah.sent, n, "and no search after it")
    w.FM.UpgradeBuyClick()
    w.Wait(1)
    H.same({ table.concat(w.bids, ", "), w.FM.UpgradeBuyState().state }, { "101", "bought" }, "one click")
end)

H.test("the Upgrades buy window finds its listing by the variant's key (FRV-759)", function()
    local w = World(true)
    local row = { id = "x", key = tostring(SWORD), itemID = SWORD, bonus = Gear(w, GORILLA).bonus, name = OF[60], price = 5200 }
    w.FM.UpgradeBuyOpen(row)
    H.eq(w.FM.UpgradeBuyState().state, "searching", "it looks")
    w.Wait(4)
    H.eq(w.Sent(), "browse Gladius, plain 2488:60", "by the queue")
    local state = w.FM.UpgradeBuyState()
    H.same({ state.state, state.found }, { "found", { auctionID = 102, buyout = 5200, listed = 1 } }, "the cheapest Gorilla")
    w.ah.auctions[SWORD] = { w.Auction(101, 5100, BOAR) }
    w.FM.UpgradeBuyOpen(row)
    w.Wait(4)
    H.same({ w.FM.UpgradeBuyState().state, w.FM.UpgradeGone(row) }, { "gone", true }, "sold meanwhile: its key's answer is empty")
end)

H.test("a category searched: its variants as rows at the browse's prices, one selected turns live, more at the list's end (FRV-732)", function()
    local w = World(true)
    local FM = w.FM
    local HEAD = { classID = 2, subClassID = 7 }
    w.env.AuctionCategories = { { name = "Weapons", filters = { { classID = 2 } }, subCategories = { { name = "Sword", filters = { HEAD } } } },
        { name = "Armor", filters = { { classID = 4 } } } }
    local queries, send = {}, w.env.C_AuctionHouse.SendBrowseQuery
    w.env.C_AuctionHouse.SendBrowseQuery = function(q)
        queries[#queries + 1] = q
        return send(q)
    end
    FM.GetSettings().buyList = "search"
    FM.OpenTable("buy")
    w.Wait(1)
    local f = FM.AHPageView("buy").frame
    local c = f.buyControls
    H.same({ c.category.enabled, c.searchButton.enabled }, { true, true }, "on at the AH")
    -- the category menu's entries by name, two levels
    local entries = {}
    local function Menu()
        return { CreateRadio = function(_, name, isSelected, choose, data)
            entries[#entries + 1] = { name = name, on = function() return isSelected(data) end, pick = function() choose(data) end }
            return Menu()
        end }
    end
    c.category.fillMenu(c.category, Menu())
    local names = {}
    for i, e in ipairs(entries) do names[i] = e.name .. (e.on() and "*" or "") end
    H.eq(table.concat(names, ", "), "All categories*, Weapons, Sword, Armor", "every level, none chosen")
    entries[3].pick()
    H.same({ FM.BuyFilter().path, entries[3].on(), entries[1].on() }, { { "Weapons", "Sword" }, true, false }, "chosen")
    H.eq(#queries, 0, "choosing asks for nothing")
    c.min:SetText("30")
    c.max:SetText("20")
    w.ah.page = 1
    UI.Fire(c.searchButton, "OnClick")
    H.same({ #queries, queries[1].searchString, queries[1].minLevel, queries[1].maxLevel, queries[1].itemClassFilters },
        { 1, "", 20, 30, { HEAD } }, "one query, without a text")
    w.Wait(0)
    H.eq(FM.BuyEmptyText(), "The Auction House is asked...", "on its way")
    w.Wait(0.4)
    w.Wait(0.1) -- (under half a second each: the tab's loop has not asked for more)
    H.eq(#FM.TableRowsOf("buy"), 1, "its first batch")
    H.eq(FM.BuyFooterCount(1), "1 item, more on scrolling", "there is more")
    w.Wait(2)
    H.eq(w.Sent(), "browse , more", "asked for, as the list is at its end")
    local rows = {}
    for i, row in ipairs(FM.TableRowsOf("buy")) do
        rows[i] = row.name .. " " .. tostring(row.cheapest) .. " " .. tostring(row.listed) .. " " .. Plain(FM.BUY_COLUMNS[4].text(row)):sub(1, 1)
    end
    H.same(rows, { "Gladius of the Boar 5100 1 ~", "Gladius of the Gorilla 5200 2 ~" }, "a row per variant, the browse's prices")
    H.eq(FM.BuyFooterCount(2), "All 2 items", "all of it")
    -- one row selected: its own key searched, the other row as it was
    FM.BuySelect(FM.TableRowsOf("buy")[2])
    w.Wait(2)
    local boar, gorilla = unpack(FM.TableRowsOf("buy"))
    H.eq(w.Sent(), "browse , more, plain 2488:60", "its key is known: no other browse search")
    H.same({ gorilla.live, gorilla.cheapest, gorilla.listed, boar.live, boar.cheapest }, { true, 5200, 2, false, 5100 }, "live, the other not")
    H.eq(w.Button(), "Buy 1", "as any row of the tab")
    -- Recent
    H.eq(FM.BuySearchText(FM.BuyHistory()[1]), "Weapons > Sword (level 20 to 30)", "kept")
    local again
    local root = { CreateButton = function(_, text, fn) again = again or { text = text, fn = fn } end, CreateDivider = function() end,
        SetScrollMode = function() end, CreateTitle = function() end }
    FM.BuySetFilter({})
    c.recent.fillMenu(c.recent, root)
    again.fn()
    H.same({ #queries, queries[2].minLevel, queries[2].itemClassFilters, #FM.BuyHistory() }, { 2, 20, { HEAD }, 1 }, "picked: searched again")
    -- away from the AH
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    FM.BuyShow(f, true)
    H.same({ c.category.enabled, c.searchButton.enabled }, { false, false }, "off")
end)

-- An item's auctions as a snapshot keeps them (scan/Diff.lua): { units, unit price, mine } each
local function Fps(w, auctions)
    local out = {}
    for i, a in ipairs(auctions) do
        out[i] = (a[3] and "@" or "s" .. i) .. ":" .. w.FM.Enc(a[1]) .. ":" .. w.FM.Enc(a[1] * a[2]) .. ":3"
    end
    return table.concat(out, ",")
end

-- The list's rows as "key@cheapest x listed", "*" behind a live one
local function Listed(w)
    local out = {}
    for i, row in ipairs(w.FM.TableRowsOf("buy")) do
        out[i] = row.key .. "@" .. tostring(row.cheapest) .. "x" .. tostring(row.listed) .. (row.live and "*" or "")
    end
    return table.concat(out, " ")
end

-- At the AH with All items shown and a snapshot of three goods and the sword; the levels of its sort (nil: the tab's own)
local function AllWorld()
    local w = World()
    Goods(w, 3)
    local FM = w.FM
    FM.R().last = { t = FM.Now(), source = "fm", fp = {
        ["7001"] = Fps(w, { { 20, 90 }, { 5, 70 }, { 3, 60, true } }), -- the cheapest ones are yours
        ["7002"] = Fps(w, { { 10, 40 } }),
        ["7003"] = Fps(w, { { 2, 55, true } }), -- only yours
        ["2488"] = Fps(w, { { 1, 5100 }, { 1, 5300 } }),
        ["2589"] = "", -- none listed any more
    } }
    FM.OnDeepScanSaved()
    FM.GetSettings().buyList = "search"
    FM.OpenTable("buy")
    w.Wait(0.2)
    return w
end

H.test("All items: with an empty search box every item of the latest snapshot, its cheapest and units of others (FRV-936)", function()
    local w = AllWorld()
    local FM = w.FM
    H.same({ FM.BUY_LISTS[1], FM.BUY_LISTS[2], FM.BUY_LIST_NAMES.search, FM.DEFAULTS and FM.DEFAULTS.buyList or "plan" },
        { "search", "plan", "All items", "plan" }, "the first of the List menu, above Plan; a new install still opens Plan")
    local rows = {}
    for row in Listed(w):gmatch("%S+") do rows[#rows + 1] = row end
    table.sort(rows)
    H.same(rows, { "2488@5100x2", "7001@70x25", "7002@40x10", "7003@nilx0" }, "no item that is not listed; yours are no offer")
    H.eq(w.Sent(), "", "nothing is asked of the AH")
    H.eq(FM.BuyFooterCount(4), nil, "the plain count")
    H.eq(FM.BuyFooterNote(), "  ·  prices of the latest scan, 0 checked live", "where the prices are from")
    -- the same numbers as the row of a search by name
    local view = FM.FpView(FM.R().last)
    for _, row in ipairs(FM.TableRowsOf("buy")) do
        local p = view.Get(row.key)
        H.same({ row.cheapest, row.listed }, { p.ladder[1] and p.ladder[1][1], p.qty - p.own }, row.key .. ": as FM.ParseFps reads them")
    end
end)

H.test("All items: a row selected is checked and stands at its new place; the others stay as they are (FRV-936)", function()
    local w = AllWorld()
    local FM = w.FM
    local byPrice
    for i, col in ipairs(FM.BUY_COLUMNS) do if col.title == "Cheapest" then byPrice = i end end
    H.eq(type(byPrice), "number", "(the column)")
    local levels = { { col = byPrice, desc = false } }
    local function Order()
        local out = {}
        for i, row in ipairs(FM.BuyTabRows(levels, FM.BUY_COLUMNS, true)) do
            out[i] = row.key
            H.eq(row.listPos, i, "its place, for the footer")
        end
        return table.concat(out, " ")
    end
    H.eq(Order(), "7002 7001 2488 7003", "the cheapest first, no price last")
    local was = FM.BuyTabRows(levels, FM.BUY_COLUMNS, true)
    H.eq(FM.BuyTabRows(levels, FM.BUY_COLUMNS, true), was, "nothing changed: the same rows, not made again")
    w.ah.units[7002][1].unitPrice = 6000
    for _, row in ipairs(FM.TableRowsOf("buy")) do if row.key == "7002" then FM.BuySelect(row) end end
    w.Wait(3)
    H.same({ w.Sent(), w.Button() }, { "plain 7002", "Buy 1" }, "one search, of the row you selected")
    H.eq(Order(), "7001 2488 7002 7003", "dearer now: behind the sword")
    H.eq(FM.BuyFooterNote(), "  ·  prices of the latest scan, 1 checked live", "counted")
    local seen = {}
    for _, row in ipairs(FM.BuyTabRows(levels, FM.BUY_COLUMNS, true)) do
        H.eq(seen[row.key], nil, "each item once")
        seen[row.key] = true
    end
end)

H.test("All items: Check all is off for the whole snapshot; a text or category searches as before (FRV-936)", function()
    local w = AllWorld()
    local FM = w.FM
    local f = FM.AHPageView("buy").frame
    H.eq(f.buyControls.checkAll.enabled, false, "not thousands of searches")
    FM.BuyCheckAll()
    w.Wait(5)
    H.eq(w.Sent(), "", "also not by a call")
    FM.AHPageView("buy").search.buy = "Good 1"
    w.Wait(0.5)
    H.eq(Listed(w), "7001@70x25", "typed: the items of that name")
    H.eq(f.buyControls.checkAll.enabled, true, "Check all is on for them")
    FM.AHPageView("buy").search.buy = nil
    FM.BuyFilter().min = 20
    w.Wait(0.5)
    H.eq(#FM.TableRowsOf("buy"), 0, "a filter alone lists no unfiltered items")
    FM.BuyFilter().min = nil
    w.Wait(0.5)
    H.eq(#FM.TableRowsOf("buy"), 4, "all of them again")
end)

H.test("All items: read in slices; a new snapshot shows once it is read, until then the last one's items (FRV-936)", function()
    local w = AllWorld()
    local FM = w.FM
    local fp = {}
    for i = 1, 450 do fp[tostring(9000 + i)] = Fps(w, { { i, 10 } }) end
    local run = {}
    local after = w.env.C_Timer.After
    w.env.C_Timer.After = function(delay, fn)
        if delay == 0 then run[#run + 1] = fn else after(delay, fn) end
    end
    FM.R().last = { t = FM.Now() + 60, source = "fm", fp = fp }
    H.eq(#FM.BuyTabRows(nil, FM.BUY_COLUMNS, true), 4, "the last snapshot's items while the new one is read")
    local slices = 0
    while FM.buyAll.work do
        slices = slices + 1
        for _, fn in ipairs((function() local due = run run = {} return due end)()) do fn() end
        if slices > 50 then break end
    end
    H.eq(slices, 5, "100 items a frame without the client's clock")
    H.eq(#FM.BuyTabRows(nil, FM.BUY_COLUMNS, true), 450, "then the new one's")
    -- no snapshot at all
    FM.R().last = nil
    H.same({ #FM.BuyTabRows(nil, FM.BUY_COLUMNS, true), (FM.BuyEmptyText():match("^No scan of the Auction House yet")) },
        { 0, "No scan of the Auction House yet" }, "none: the text says so")
end)
