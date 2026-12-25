-- ForeverFreeMarket's bids on the Buy tab (FRV-735), end to end: the capture of auctions without a buyout (scan/Search.lua), the
-- listings panel and the bar's Bid (ui/Buy.lua, ui/Listings.lua), the bid's step (trade/Purchase.lua). The whole AddOn loaded
-- as the client loads it, on a clock the test steps, with an AH that keeps auctions, answers a search 0.4 s later and takes
-- or refuses a bid as the server does, and money boxes that tell of a change after the write.
-- Rules:
--   * an auction without a buyout is listed with its bid; the ladder, Cheapest, Listed and the saved record hold buyouts only
--   * the Bid button and its box show for the auction clicked in the panel; the box starts at its lowest bid. Off with the
--     reason under the lowest bid, at or above the buyout, over your gold, with your bid the highest, in combat, until
--     the row's one price check is answered (FRV-934); Buy never buys another auction than the one clicked
--   * one click: one PlaceBid with the auction's ID and the amount in the box
--   * a bid is no purchase, whatever the AH answers: nothing booked, Need unchanged; the row is checked once after it
--   * until a newer answer lists it, the auction reads "your bid" (taken), or Bid and Buy wait (refused, no answer), the bar
--     saying which until the next click; gold that left with the bid's amount is a bid taken; an answer to a search sent
--     before the click ended tells nothing (FRV-1034)
-- Which event the live client answers a bid with, and the mail of an auction won, are the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local NOW_MINUTES = 400000
local SWORD, CLOTH, ME = 2488, 2589, "Player-1-0000000A"
local NAMES = { ["2488"] = "Gladius", ["2589"] = "Linen Cloth" }
local K = tostring(SWORD)

local FILES = AH.FILES -- every file of the .toc, the tab library too

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Link(name, bonusID)
    return "|cff1eff00|Hitem:" .. SWORD .. "::::::::22::::" .. (bonusID and ("1:" .. bonusID) or "") .. "|h[" .. name .. "]|h|r"
end
local PLAIN, GORILLA, BOAR = Link("Gladius"), Link("Gladius of the Gorilla", 6660), Link("Gladius of the Boar", 6661)

-- w.auctions: what the AH holds, { id, minBid, buyout (nil: none), own, bidder, link }. w.answer: how the client tells of a bid
-- taken: "notification", "formatted", "list" (its list of your bids), "completed", "none"; w.lag: an item search still
-- shows the auctions as they were
local function World()
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    local w = { FM = FM, env = env, gold = 10000000, auctions = {}, placed = {}, sent = {}, answer = "notification" }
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
    w.Timers = Timers
    env.GetMoney = function() return w.gold end
    env.UnitGUID = function() return ME end
    env.IsShiftKeyDown = function() return false end
    env.InCombatLockdown = function() return w.combat == true end
    local SetCopper = env.MoneyInputFrame_SetCopper
    env.MoneyInputFrame_SetOnValueChangedFunc = function(m, fn) m.changed = fn end
    env.MoneyInputFrame_SetCopper = function(m, copper)
        SetCopper(m, copper)
        if m.changed then env.C_Timer.After(0, m.changed) end
    end
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemMaxStackSizeByID = function(id) return id == CLOTH and 20 or 1 end
    env.C_Item.RequestLoadItemDataByID = function() end
    env.C_Item.GetItemInfo, env.GetItemInfo = nil, function() return nil end
    env.C_Item.GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id == SWORD and 2 or 1 end

    local results = {}
    local api = env.C_AuctionHouse or {}
    env.C_AuctionHouse = api
    api.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
    api.IsThrottledMessageSystemReady = function() return true end
    local function Rows()
        local out = {}
        for i, a in ipairs(w.auctions) do
            out[i] = { auctionID = a.id, buyoutAmount = a.buyout, minBid = a.minBid, bidAmount = a.bid, bidder = a.bidder,
                itemLink = a.link or PLAIN, quantity = 1, timeLeftSeconds = 7200, owners = { a.own and "player" or "Someone" },
                containsOwnerItem = a.own or false, totalNumberOfOwners = 1,
                itemKey = { itemID = SWORD, itemLevel = 24, itemSuffix = a.link == BOAR and 61 or a.link == GORILLA and 60 or 0 } }
        end
        table.sort(out, function(a, b) return (a.buyoutAmount or 1e12) < (b.buyoutAmount or 1e12) end)
        return out
    end
    local function Search(itemKey)
        w.sent[#w.sent + 1] = itemKey.itemID
        if w.silent then return end
        env.C_Timer.After(0.4, function()
            if itemKey.itemID == CLOTH then
                results[CLOTH] = { { itemID = CLOTH, unitPrice = 90, quantity = 40, numOwnerItems = 0, owners = { "Someone" }, auctionID = 1 } }
                return env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", CLOTH)
            end
            if not w.lag then results[SWORD] = Rows() end
            env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
        end)
    end
    api.SendSearchQuery, api.SendSellSearchQuery = Search, Search
    api.GetNumItemSearchResults = function(itemKey) return #(results[itemKey.itemID] or {}) end
    api.GetItemSearchResultInfo = function(itemKey, i) return results[itemKey.itemID][i] end
    api.HasFullItemSearchResults = function() return not w.part end
    api.GetNumCommoditySearchResults = function(id) return #(results[id] or {}) end
    api.GetCommoditySearchResultInfo = function(id, i) return results[id][i] end
    api.HasFullCommoditySearchResults = function() return true end

    -- the server: takes, refuses (its error) or sells
    local function Find(id)
        for i, a in ipairs(w.auctions) do if a.id == id then return a, i end end
    end
    w.Find = Find
    local function Mine()
        local out = {}
        for _, a in ipairs(w.auctions) do if a.bidder == ME then out[#out + 1] = a end end
        return out
    end
    api.GetNumBids = function() return #Mine() end
    api.GetBidInfo = function(i)
        local a = Mine()[i]
        return a and { auctionID = a.id, bidder = a.bidder, bidAmount = a.bid, minBid = a.minBid }
    end
    api.PlaceBid = function(id, amount)
        w.placed[#w.placed + 1] = id .. ":" .. amount
        if w.block then return env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.PlaceBid()") end
        if w.refuse then error("refused") end
        env.C_Timer.After(0.3, function()
            local a, i = Find(id)
            local err = not a and 4 or a.own and 3 or amount > w.gold and 0 or nil
            if not err and a.buyout and amount >= a.buyout then
                table.remove(w.auctions, i)
                w.gold = w.gold - a.buyout
                w.bought = (w.bought or 0) + 1
                return env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", id)
            end
            err = err or a.bidder == ME and 23 or amount < a.minBid and 1 or nil
            if err then return env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", err) end
            a.bid, a.bidder, a.minBid = amount, ME, amount + math.max(1, math.floor(amount / 20))
            w.gold = w.gold - amount
            w.taken = (w.taken or 0) + 1
            if not w.mute then env.FireEvent("PLAYER_MONEY") end
            if w.answer == "notification" then env.FireEvent("AUCTION_HOUSE_SHOW_NOTIFICATION", 0)
            elseif w.answer == "formatted" then env.FireEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 0, "Gladius", id)
            elseif w.answer == "list" then env.FireEvent("BIDS_UPDATED")
            elseif w.answer == "completed" then env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", id) end
        end)
    end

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
    r.last = { t = env.clock - 120, fp = {}, source = "fm" }
    FM.OnDeepScanSaved()
    Timers()
    AH.Frame(env)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    Timers()
    function w.Wait(seconds)
        for i = 1, math.floor(seconds * 10 + 0.5) do
            env.clock = env.clock + 0.1
            Timers()
            if i % 5 == 0 then FM.BuyDrive() end
        end
        FM.RefreshTable()
        FM.BuyUpdateBar()
        Timers()
    end
    function w.Open(...)
        H.eq(FM.BuyShowSelection("List", { ... }), true, "the Buy tab shows them")
        w.Wait(3)
    end
    function w.Bar() return FM.AHPageView("buy").frame.buyBar end
    function w.Rows()
        local out = {}
        for _, row in ipairs(FM.TableRowsOf("buy")) do if row.key then out[#out + 1] = row end end
        return out
    end
    function w.Lines() -- "<state> <bid>/<buyout>" of each line of the panel, "!" the one that stands out, "*" your bid
        local out = {}
        for i, frame in ipairs(FM.AHPageView("buy").frame.buyPanel.box.rows or {}) do
            local l = frame.line
            out[i] = l.state .. " " .. (l.n or ((l.minBid or "-") .. "/" .. (l.unit or "-"))) .. (l.myBid and "*" or "") .. (l.next and "!" or "")
        end
        return table.concat(out, ", ")
    end
    function w.Cells(i)
        local out = {}
        for k, cell in ipairs(FM.AHPageView("buy").frame.buyPanel.box.rows[i].cells) do out[k] = Plain(cell:GetText() or "") end
        return out
    end
    function w.Info() return Plain(FM.AHPageView("buy").frame.buyPanel.info:GetText()):match("·  (.*)$") end
    function w.Click(id, button)
        for _, frame in ipairs(FM.AHPageView("buy").frame.buyPanel.box.rows or {}) do
            if frame.line.auctionID == id then
                UI.Fire(frame, "OnClick", button or "LeftButton")
                Timers()
                return true
            end
        end
        return false
    end
    function w.Line() return Plain(w.Bar().line:GetText()) end
    function w.Buy() return Plain(w.Bar().buy:GetText()) .. (w.Bar().buy.enabled and "" or " (off)") end
    function w.Bid() -- the box and the button: "500", "500 (off)", "-" hidden
        if not w.Bar().bid:IsShown() then return "-" end
        return FM.MoneyInput.Read(w.Bar().bidBox) .. (w.Bar().bid.enabled and "" or " (off)")
    end
    function w.Press(which)
        local button = w.Bar()[which]
        if button.enabled and button:IsShown() then UI.Fire(button, "OnClick") end
        Timers()
    end
    function w.Type(copper)
        local m = w.Bar().bidBox
        m.copper:SetFocus()
        SetCopper(m, copper)
        m.changed()
        Timers()
    end
    function w.Booked() return #FM.ItemBuyouts(K, 0) end
    return w
end

local function Sword(need) return { key = K, need = need or 2 } end

local function Auctions()
    return { { id = 1, minBid = 500, buyout = 5000 }, { id = 2, minBid = 300 }, { id = 3, minBid = 200 },
        { id = 4, buyout = 6000 }, { id = 5, minBid = 400, buyout = 7000, own = true }, { id = 6, minBid = 100, own = true } }
end

H.test("bid: auctions without a buyout are listed with their bid, no price of the item reads them", function()
    local w = World()
    w.auctions = Auctions()
    w.Open(Sword())
    H.eq(w.Lines(), "buy 500/5000!, buy -/6000, own 400/7000, own 100/-, bid 200/-, bid 300/-", "the priced ones, then by bid")
    H.same({ w.Cells(1), w.Cells(5) }, { { PLAIN:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "5s 0c", "50s 0c", "2h" },
        { PLAIN:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "2s 0c", "-", "2h" } }, "Auction, Bid, Buyout, Time left")
    H.eq(w.Info(), "3 listed, 1 yours, 2 without a buyout", "counted apart")
    local live, row = w.FM.live[K], w.Rows()[1]
    H.same({ live.ladder, live.qty, live.own, #live.list, #live.bids }, { { { 5000, 1 }, { 6000, 1 } }, 2, 1, 3, 3 }, "the ladder holds buyouts only")
    H.same({ row.cheapest, row.listed, w.Buy() }, { 5000, 2, "Buy 1" }, "the row too")
    H.eq(w.Bid(), "-", "no bid box before an auction is clicked")
end)

H.test("bid: an item with bids only has no price; the clicked auction takes a bid, Buy buys nothing", function()
    local w = World()
    w.auctions = { { id = 2, minBid = 300 }, { id = 3, minBid = 200 } }
    w.Open(Sword())
    H.same({ Plain(w.FM.BUY_COLUMNS[4].text(w.Rows()[1])), w.Rows()[1].cheapest, #w.FM.live[K].ladder, w.Buy() }, { "only bids", nil, 0, "Buy (off)" }, "no price")
    H.eq(w.Line(), "Only auctions without a buyout: click one on the right to bid on it.", "what to do")
    H.eq(w.Click(2), true, "clicked")
    H.same({ w.Lines(), w.Bid(), w.Buy() }, { "bid 200/-, bid 300/-!", "300", "Buy (off)" }, "its lowest bid in the box")
    H.eq(w.Line(), "No buyout: this auction only takes bids.", "why Buy is off")
    w.Press("buy")
    w.Press("bid")
    H.same(w.placed, { "2:300" }, "one call: the bid")
end)

H.test("bid: several auctions selected: no bid box; Buy takes those with a buyout, then the one left can be bid on (FRV-756)", function()
    local w = World()
    w.auctions = Auctions()
    w.Open(Sword())
    local shift = false
    w.env.IsShiftKeyDown = function() return shift end
    w.Click(1)
    H.same({ w.Bid(), w.Buy() }, { "500", "Buy 1" }, "one that takes both")
    shift = true
    w.Click(3) -- the first without a buyout, below the two priced ones
    shift = false
    H.same({ w.Bid(), w.Buy(), w.Line() }, { "-", "Buy 1", "Next: " .. Plain(w.FM.buyState.offer.auction.link) .. " for 50s 0c, one per click, 2 to go" }, "three: no bid box")
    w.Click(1, "RightButton")
    w.Click(4, "RightButton")
    H.same({ w.Bid(), w.Buy() }, { "200", "Buy (off)" }, "the one left")
    shift = true
    w.Click(2)
    shift = false
    w.Click(1, "RightButton")
    w.Click(4, "RightButton")
    H.same({ w.Bid(), w.Buy(), w.Line() }, { "-", "Buy (off)", "No buyout: select one of these auctions to bid on it." }, "two without a buyout")
    w.Press("bid")
    H.same(w.placed, {}, "nothing placed")
end)

H.test("bid: the button's reasons: under the lowest bid, at the buyout, over your gold, combat, old prices", function()
    local w = World()
    w.auctions = Auctions()
    w.Open(Sword())
    w.Click(4)
    H.eq(w.Bid(), "-", "an auction that takes no bids")
    w.Click(1)
    H.same({ w.Bid(), w.Buy() }, { "500", "Buy 1" }, "the clicked one, beside Buy")
    local function Says(amount, why)
        w.Type(amount)
        H.same({ w.Bid(), w.Line() }, { amount .. " (off)", why }, "at " .. amount)
        w.Press("bid")
    end
    Says(499, "The lowest bid on this auction is 5s 0c.")
    Says(0, "The lowest bid on this auction is 5s 0c.")
    Says(5000, "Use Buy: the bid reaches the buyout.")
    Says(9000, "Use Buy: the bid reaches the buyout.")
    -- an emptied box
    for _, box in ipairs(w.FM.MoneyInput.Boxes(w.Bar().bidBox)) do box:SetText("") end
    w.Bar().bidBox.changed()
    H.same({ w.Bid(), w.Line() }, { "0 (off)", "The lowest bid on this auction is 5s 0c." }, "an empty box")
    w.gold = 800
    Says(900, "Your gold does not pay this bid.")
    w.Type(800)
    H.eq(w.Bid(), "800", "all your gold")
    w.combat = true
    w.env.FireEvent("PLAYER_REGEN_DISABLED")
    H.same({ w.Bid(), w.Line() }, { "800 (off)", "Not in combat: buy once the fight is over." }, "in combat")
    w.Press("bid")
    w.FM.BuyBidClick()
    w.combat = false
    w.env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(w.Bid(), "800", "after it")
    w.Wait(61)
    H.same(w.placed, {}, "no call in any of them")
    H.same({ w.Bid(), w.Buy() }, { "800", "Buy (off)" }, "prices over a minute old: Bid stays on (your gold does not pay the buyout)")
    w.FM.BuySelect(w.Rows()[1])
    H.eq(w.Bid(), "800 (off)", "the row clicked again: it is checked first")
    w.Press("bid")
    w.FM.BuyBidClick()
    H.same(w.placed, {}, "no call meanwhile")
    w.Wait(2)
    H.eq(w.Bid(), "800", "checked: your typed bid stays")
end)

H.test("bid: one click one call, whatever the client answers; no purchase is booked, the row is checked once", function()
    for _, answer in ipairs({ "notification", "formatted", "list", "completed" }) do
        local w = World()
        w.answer = answer
        w.auctions = Auctions()
        w.Open(Sword())
        w.Click(1)
        w.Type(650)
        local searches = #w.sent
        w.Press("bid")
        H.same({ w.Bid(), w.Buy(), w.Line():sub(1, 10) }, { "650 (off)", "Bidding... (off)", "Bidding on" }, answer .. ": on its way")
        w.Press("bid")
        w.FM.BuyBidClick()
        w.Wait(0.5)
        H.same({ w.placed, w.Bid() }, { { "1:650" }, "650 (off)" }, answer .. ": one call")
        H.eq(w.Line():find("^Bid 6s 50c on ") ~= nil, true, answer .. ": " .. w.Line())
        H.eq(w.Lines():match("^[^,]+"), "buy 500/5000*!", answer .. ": your bid at once")
        H.eq(w.Cells(1)[1]:sub(1, 8), "your bid", answer .. ": the line says so")
        H.same({ w.Booked(), w.Rows()[1].need, (tostring(w.FM.AHBusyReason()):find("purchase", 1, true)) }, { 0, 2 }, answer .. ": no purchase")
        w.Wait(4)
        H.same({ #w.sent - searches, w.Lines():match("^[^,]+"), w.Bid() }, { 1, "buy 682/5000*!", "682 (off)" }, answer .. ": checked once, the next bid")
        w.Wait(13)
        H.eq(w.Line():match("·  (.*)$"), "Your bid is the highest on this auction.", answer .. ": why Bid is off, beside your bid")
        local log = w.FM.R().buyLog
        local f = w.FM.Split(log[1], ",")
        H.same({ f[2], f[3], f[4], f[5], f[6], f[7], f[8] }, { "b", K, "1", "650", "500", "5000", "placed" }, answer .. ": the log")
        -- buying it out is still a purchase
        w.Press("buy")
        w.Wait(1)
        H.same({ w.placed[2], w.Booked(), w.Rows()[1].need }, { "1:5000", 1, 1 }, answer .. ": its buyout books one")
    end
end)

H.test("bid: refused, gone and unanswered: no bid counted, Bid waits for the next answer", function()
    local w = World()
    w.auctions = Auctions()
    w.Open(Sword())
    w.env.AuctionHouseUtil = { GetErrorText = function(err) return "error " .. err end }
    w.Click(2)
    w.Find(2).minBid, w.Find(2).bidder = 900, "Player-1-0000000B"
    w.Press("bid")
    w.Wait(0.4)
    H.same({ w.Line(), w.Bid() }, { "The AH says: error 1. The list is checked before anything else is bought.", "300 (off)" }, "someone bid more: refused")
    w.Wait(3.5)
    H.same({ w.Bid(), #w.placed }, { "900", 1 }, "its new lowest bid")
    H.eq(w.Line(), "No bid placed: error 1. It is still listed: Bid tries it again.", "why")
    table.remove(w.auctions, select(2, w.Find(2)))
    w.Press("bid")
    w.Wait(0.4)
    H.same({ w.Line(), w.Bid():match("off") }, { "The AH did not find that auction. The list is checked before anything else is bought.", "off" }, "not found")
    w.Wait(3.5)
    H.eq(w.Lines():find("300", 1, true), nil, "not listed any more")
    H.eq(w.Line():find("No bid placed: it is not listed any more, and your gold is still there.", 1, true), 1, w.Line())
    -- no word from the AH, but the bid's amount left your gold
    w.answer = "none"
    w.Click(3)
    w.Press("bid")
    w.Wait(1)
    H.eq(w.Buy(), "Bidding... (off)", "it waits")
    w.Wait(6)
    H.same({ w.Lines():match("bid [^,]+"), w.Bid(), #w.placed }, { "bid 210/-*!", "210 (off)", 3 }, "your gold tells: it was taken")
    H.same({ w.Booked(), w.Rows()[1].need }, { 0, 2 }, "nothing bought")
    -- nothing tells at first; the list does
    w.Wait(3)
    w.mute = true -- (no event of the gold either)
    w.Click(1)
    w.Press("bid")
    w.lag = true
    w.Wait(9)
    H.eq(w.Buy(), "Bidding... (off)", "it waits")
    w.lag = false
    w.Wait(3)
    H.same({ w.Lines():match("^[^,]+"), w.Line():sub(1, 4), #w.placed }, { "buy 525/5000*!", "Bid ", 4 }, "the list shows your bid: it was taken")
    -- the answer comes after the wait
    w.Find(1).bidder, w.Find(1).bid = nil, nil
    w.Wait(1)
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    w.Wait(3)
    w.Press("bid")
    w.lag = true
    w.Wait(10.2)
    w.env.FireEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 0, "Gladius", 1)
    H.same({ w.Lines():match("^[^,]+"), w.Bid(), w.Line():sub(1, 4) }, { "buy 525/5000*!", "525 (off)", "Bid " }, "a late answer counts")
end)

H.test("buy: a list the AH made before the click ended decides nothing, the next search does (FRV-1034)", function()
    local w = World()
    w.auctions = { { id = 1, buyout = 5000 }, { id = 2, buyout = 6000 } }
    w.Open(Sword())
    -- the server sells the auction, and its answer never comes: not even your gold tells
    w.env.C_AuctionHouse.PlaceBid = function(id, amount)
        w.placed[#w.placed + 1] = id .. ":" .. amount
        table.remove(w.auctions, select(2, w.Find(id)))
        w.gold = w.gold - amount
    end
    w.Press("buy")
    w.Wait(9.8)
    H.eq(w.Buy(), "Buying... (off)", "it waits")
    -- somebody's search goes out before the wait ends, and its answer comes after it, with the list of before
    w.lag = true
    w.env.C_AuctionHouse.SendSearchQuery(w.env.C_AuctionHouse.MakeItemKey(SWORD), {}, false)
    local sent = #w.sent
    w.Wait(0.3)
    H.eq(w.FM.PurchaseUndecided(K) ~= nil, true, "no answer")
    for _ = 1, 4 do
        if #w.sent > sent then break end
        w.Wait(0.5)
    end
    w.lag = false -- (the next search asks for the list as it is now)
    H.same({ #w.sent, w.FM.PurchaseUndecided(K) ~= nil, w.Buy() }, { sent + 1, true, "Buy (off)" }, "the old list still showed it: that tells nothing")
    w.Press("buy")
    H.same(w.placed, { "1:5000" }, "nothing is bought")
    w.Wait(3)
    H.eq(w.FM.PurchaseUndecided(K), nil, "the next search tells")
    H.eq(w.Lines():find("5000", 1, true), nil, "it is not listed any more")
end)

H.test("bid: a notification that names no auction is the waiting bid's, never an earlier one's", function()
    for _, case in ipairs({ "refused", "noanswer" }) do
        local w = World()
        w.auctions = Auctions()
        w.Open(Sword())
        w.Click(2)
        w.Find(2).minBid = 900
        if case == "noanswer" then w.env.C_AuctionHouse.PlaceBid, w.PlaceBid = function() end, w.env.C_AuctionHouse.PlaceBid end
        w.Press("bid")
        w.Wait(case == "refused" and 4 or 13)
        if w.PlaceBid then w.env.C_AuctionHouse.PlaceBid = w.PlaceBid end
        local function Placed()
            local ids = {}
            for _, line in ipairs(w.FM.R().buyLog or {}) do
                local f = w.FM.Split(line, ",")
                if f[2] == "b" and f[8] == "placed" then ids[#ids + 1] = f[4] end
            end
            return table.concat(ids, ",")
        end
        -- a bid on another auction, from Blizzard's own page
        w.env.FireEvent("AUCTION_HOUSE_SHOW_NOTIFICATION", 0)
        H.same({ Placed(), w.Lines():find("*", 1, true) }, { "", nil }, case .. ": not the earlier bid's")
        -- the next bid's answer, told twice
        w.answer = "list"
        w.Click(3)
        w.Press("bid")
        w.Wait(0.4)
        w.env.FireEvent("AUCTION_HOUSE_SHOW_NOTIFICATION", 0)
        w.env.FireEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", 0, "Gladius")
        H.same({ Placed(), w.Line():sub(1, 10) }, { "3", "Bid 2s 0c " }, case .. ": only the one that was taken")
    end
end)

H.test("bid: a call the client refuses or the game blocks", function()
    local w = World()
    w.auctions = Auctions()
    w.Open(Sword())
    w.Click(3)
    w.refuse = true
    w.Press("bid")
    H.same({ w.Line(), #w.placed }, { "No bid placed: the client refused the call.", 1 }, "an error from the call")
    w.refuse = nil
    w.Wait(3)
    w.block = true
    w.Press("bid")
    w.Wait(1)
    H.same({ w.Bid(), w.Buy(), w.FM.PurchaseBlocked() }, { "200 (off)", "Open in the AH", true }, "blocked: off until /reload")
    w.Press("bid")
    H.eq(#w.placed, 2, "no further call")
end)

H.test("bid: a new answer, another row or auction, an amount the bar does not know: no bid at another number", function()
    local w = World()
    w.auctions = Auctions()
    w.Open(Sword(), { key = tostring(CLOTH), need = 5 })
    w.Click(2)
    -- someone bids: the untyped bid follows, and takes no click for a moment
    w.Find(2).minBid = 330
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    for _ = 1, 30 do
        w.Wait(0.1)
        if w.Bid():find("^330") then break end
    end
    H.eq(w.Bid(), "330 (off)", "the click meant for 300 counts for nothing")
    w.Wait(0.6)
    H.eq(w.Bid(), "330", "then it does")
    -- a typed one stays, with the reason once it is too low
    w.Type(340)
    w.Find(2).minBid = 400
    UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    w.Wait(2)
    H.same({ w.Bid(), w.Line() }, { "340 (off)", "The lowest bid on this auction is 4s 0c." }, "typed")
    w.Click(3)
    H.same({ w.Bid(), w.Bar().bidBox.copper:HasFocus() }, { "200", false }, "another auction: its own lowest bid")
    -- the box changed and the client has not told yet
    local box = w.Bar().bidBox
    local changed = box.changed
    box.changed = nil
    w.env.MoneyInputFrame_SetCopper(box, 250)
    w.Press("bid")
    H.same(w.placed, {}, "not at a number the bar did not take")
    box.changed = changed
    w.Wait(0.1)
    w.Click(3, "RightButton") -- unselected: none chosen
    H.same({ w.Bid(), w.Buy() }, { "-", "Buy (off)" }, "unchosen")
    w.Click(3)
    for _, row in ipairs(w.Rows()) do if row.key == tostring(CLOTH) then w.FM.BuySelect(row) end end
    w.Wait(2)
    H.same({ w.Bid(), w.Buy(), w.FM.BuyBidClick() }, { "-", "Buy 5", false }, "a stackable item takes none")
end)

H.test("bid: a variant's row lists and bids on its own auctions; the saved record and the Sell tab know no bids", function()
    local w = World()
    w.auctions = { { id = 1, minBid = 500, buyout = 5000, link = GORILLA }, { id = 2, minBid = 300, link = GORILLA }, { id = 3, minBid = 200, link = BOAR } }
    local bonus = w.FM.GearBonusKey(w.FM.GearVariant(GORILLA))
    w.Open({ key = K, name = "Gladius of the Gorilla", need = 1, price = 5200, bonus = bonus })
    H.eq(w.Lines(), "buy 500/5000!, bid 300/-, others 1", "the Boar's only counted")
    H.eq(w.Info(), "1 listed, 1 without a buyout", "its own")
    w.Click(2)
    w.Press("bid")
    w.Wait(4)
    H.same({ w.placed, w.Lines() }, { { "2:300" }, "buy 500/5000, bid 315/-*!, others 1" }, "its bid")
    local record = w.FM.R().items[K]
    H.eq(tostring(record and record.q):find("315", 1, true), nil, "(not saved)")
    local lines = w.FM.SellListings({ key = K, at = w.env.clock, p = w.FM.live[K] })
    H.same({ #lines, lines[1].unit }, { 1, 5000 }, "Sell's panel: the priced one only")
end)

H.test("bid: whatever is clicked, typed and answered: one call per click, at the number shown, no bid booked (random)", function()
    local seed = tonumber(os.getenv("SEED") or "") or 735
    local runs = tonumber(os.getenv("RUNS") or "") or 12
    local bids = 0
    for run = 1, runs do
        math.randomseed(seed + run)
        local R = math.random
        local w = World()
        local nextID = 1
        local function Add()
            local minBid, buyout = R(5) > 1 and R(50, 4000) or nil, nil
            if not minBid or R(2) == 1 then buyout = (minBid or 2000) + R(0, 3000) end
            w.auctions[#w.auctions + 1] = { id = nextID, minBid = minBid, buyout = buyout, own = R(6) == 1 or nil }
            nextID = nextID + 1
        end
        for _ = 1, 6 do Add() end
        w.gold = R(2000, 60000)
        w.Open(Sword(50), { key = tostring(CLOTH), need = 5 })
        local done = {}
        for step = 1, 90 do
            local what = R(16)
            done[#done + 1] = what
            local where = "seed " .. seed + run .. ", step " .. step .. " of " .. table.concat(done, " ")
            local rows = w.FM.AHPageView("buy").frame.buyPanel.box.rows or {}
            if what == 1 then
                Add()
            elseif what == 2 and #w.auctions > 0 then
                local i = R(#w.auctions)
                local a = w.auctions[i]
                if R(3) == 1 then
                    table.remove(w.auctions, i)
                elseif a.minBid and not a.own then
                    if a.bidder == ME then w.gold = w.gold + a.bid end -- outbid
                    a.minBid, a.bidder = a.minBid + R(1, 300), "Player-1-0000000B"
                    if a.buyout and a.minBid > a.buyout then a.minBid = a.buyout end
                end
            elseif what == 3 or what == 4 then
                local frame = rows[R(math.max(1, #rows))]
                if frame and frame.line.auctionID then w.Click(frame.line.auctionID) end
            elseif what == 5 and w.Bar().bid:IsShown() and not w.FM.PurchasePending() then
                w.Type(R(1, 6000))
            elseif what == 6 then
                UI.Fire(w.FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
            elseif what == 7 then
                w.Wait(R(1, 40) / 10)
            elseif what == 8 then
                w.answer = ({ "notification", "formatted", "list", "completed", "none" })[R(5)]
                w.silent = R(8) == 1
            elseif what == 9 and R(4) == 1 then
                w.Wait(R(50, 70))
            elseif what == 10 then
                local list = w.Rows()
                w.FM.BuySelect(list[R(#list)])
                w.Wait(0)
            else
                local which = R(5) == 1 and "buy" or "bid"
                local before, shown, off = #w.placed, w.Bid(), not w.Bar()[which].enabled
                local chosen
                for _, frame in ipairs(rows) do if frame.line.next then chosen = frame.line end end
                w.Press(which)
                local call = w.placed[before + 1]
                H.eq(#w.placed - before <= 1, true, "one call: " .. where)
                if call then
                    local id, amount = call:match("^(%d+):(%d+)$")
                    amount = tonumber(amount)
                    H.eq(off, false, "from a button that was on: " .. where)
                    H.eq(chosen and tostring(chosen.auctionID), id, "the auction that stood out: " .. where)
                    H.eq(chosen.state ~= "own" and amount <= w.gold, true, "never yours, within your gold: " .. where)
                    if which == "bid" then
                        bids = bids + 1
                        H.eq(tostring(amount), shown, "the number shown: " .. where)
                        H.eq(amount >= chosen.minBid and (not chosen.unit or amount < chosen.unit) and not chosen.myBid, true, "a bid: " .. where)
                        H.eq(w.FM.BuyBidClick(), false, "a double click: " .. where)
                    else
                        H.eq(amount, chosen.unit, "Buy takes the buyout: " .. where)
                    end
                end
            end
            for _, level in ipairs(w.FM.live[K] and w.FM.live[K].ladder or {}) do
                H.eq(type(level[1]) == "number" and level[1] > 0, true, "the ladder: " .. where)
            end
            -- purchases booked: the buyouts the server sold, never a bid (one on its way is not told yet)
            if not w.FM.PurchasePending() then H.eq(w.Booked() <= (w.bought or 0), true, "no bid booked: " .. where) end
        end
        w.Wait(12)
        H.eq(w.Booked(), w.bought or 0, "every buyout, no bid: seed " .. seed + run)
    end
    H.eq(bids * 2 >= runs, true, "(the runs bid: " .. bids .. ")")
end)
