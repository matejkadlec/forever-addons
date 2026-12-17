-- ForeverMarket's live check of a Buy row, end to end (FRV-726): the tab's loop (ui/Buy.lua), the search queue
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
--   * the tab hidden: a check without an answer is not sent again
--   * only an answer the tab can use spares an item its own check: not the first batch another asker's search brought
-- Whether the client answers the calls like this is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")

local ADDON = "addons/ForeverMarket"
local NOW_MINUTES = 400000
local SWORD, BAG, CLOTH = 2488, 4499, 2589 -- gear; a bag: sold per auction, no gear; a stackable good
local NAMES = { ["2488"] = "Gladius", ["4499"] = "Huge Brown Sack", ["2589"] = "Linen Cloth" }
local NOT_ANSWERED = "The AH did not answer the check of this item. Refresh tries again."

local FILES = {}
for line in io.lines(ADDON .. "/ForeverMarket.toc") do
    local file = line:match("^([%w_\\]+%.lua)%s*$")
    if file then FILES[#FILES + 1] = (file:gsub("\\", "/")) end
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Link(id, name, bonusID)
    return "|cff1eff00|Hitem:" .. id .. "::::::::22::::1:" .. bonusID .. "|h[" .. name .. "]|h|r"
end
local GORILLA, BOAR = Link(SWORD, "Gladius of the Gorilla", 6660), Link(SWORD, "Gladius of the Boar", 6661)

-- At the AH with the marketplace open. w.ah.stack[id] = the stack size the client tells (nil: it tells none),
-- w.ah.auctions[id] = an item's auctions, w.ah.units[id] = a commodity's rows, w.ah.part = an answer is only the first
-- batch of a longer one, w.ah.silent / w.ah.refuse = no answer / an error from the call; w.ah.sent = the calls ("item
-- 2488", "plain 2488")
local function World()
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
    env.InCombatLockdown = function() return false end
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemMaxStackSizeByID = function(id) return ah.stack[id] end
    env.C_Item.RequestLoadItemDataByID = function(id) ah.loaded = id end
    env.C_Item.GetItemInfo, env.GetItemInfo = nil, function() return nil end
    env.C_Item.GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id == SWORD and 2 or 1 end

    -- the AH: a search answers 0.4 s later
    local results = {}
    local api = env.C_AuctionHouse or {}
    env.C_AuctionHouse = api
    api.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
    api.IsThrottledMessageSystemReady = function() return true end
    local function Search(call)
        return function(itemKey)
            local id = itemKey.itemID
            ah.sent[#ah.sent + 1] = call .. " " .. id
            if ah.refuse then error("refused") end
            if ah.silent then return end
            env.C_Timer.After(0.4, function()
                if call == "plain" and ah.units[id] then
                    results[id] = ah.units[id]
                    env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
                else
                    results[id] = (call == "item" or id ~= SWORD) and ah.auctions[id] or {}
                    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
                end
            end)
        end
    end
    api.SendSearchQuery, api.SendSellSearchQuery = Search("plain"), Search("item")
    api.GetNumItemSearchResults = function(itemKey) return #(results[itemKey.itemID] or {}) end
    api.GetItemSearchResultInfo = function(itemKey, i) return results[itemKey.itemID][i] end
    api.HasFullItemSearchResults = function() return true end
    api.GetNumCommoditySearchResults = function(id) return #(results[id] or {}) end
    api.GetCommoditySearchResultInfo = function(id, i) return results[id][i] end
    api.HasFullCommoditySearchResults = function() return not ah.part end
    for i, link in ipairs({ BOAR, GORILLA, GORILLA }) do
        ah.auctions[SWORD] = ah.auctions[SWORD] or {}
        ah.auctions[SWORD][i] = { auctionID = 100 + i, buyoutAmount = 5000 + i * 100, itemLink = link, quantity = 1,
            timeLeftSeconds = 7200, owners = { "Someone" }, containsOwnerItem = false }
    end

    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverMarket", FM)
    end
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.FireEvent("ADDON_LOADED", "ForeverMarket")
    env.FireEvent("PLAYER_LOGIN")
    Timers()
    local r = FM.R()
    r.names = r.names or {}
    for key, name in pairs(NAMES) do r.names[key] = name end
    r.last = { t = env.clock - 120, fp = {}, source = "fm" } -- a snapshot 2 minutes old
    FM.OnDeepScanSaved()
    Timers()
    env.CreateFrame("Frame", "AuctionHouseFrame", env.UIParent, "PortraitFrameTemplate")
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
    function w.Row()
        for _, row in ipairs(FM.TableRowsOf("buy")) do
            if row.key then return row end
        end
    end
    function w.Cheapest() return Plain(FM.BUY_COLUMNS[4].text(w.Row())) end
    function w.Line() return Plain(FM.TableUI.frame.buyBar.line:GetText()) end
    function w.Button()
        local buy = FM.TableUI.frame.buyBar.buy
        return Plain(buy:GetText()) .. (buy.enabled == true and "" or " (off)")
    end
    function w.Refresh() return FM.TableUI.frame.buyPanel.refresh end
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

H.test("a piece of gear from Upgrades turns live by itself, also while the client tells no stack size", function()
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
    H.same({ w.Line(), w.Refresh().enabled }, { "Checking the price at the AH...", false }, "the first search is on its way")
    w.Wait(2.5)
    H.same({ w.Sent(), w.Line() }, { "item 2488, item 2488", "Checking the price at the AH..." }, "the second one")
    w.Wait(3)
    H.same({ w.Line(), w.Refresh().enabled, w.Button() }, { NOT_ANSWERED, true, "Buy (off)" }, "failed")
    H.same({ w.Row().live, w.Cheapest(), w.Note() }, { false, "~ 52s 0c", "0 of 1 checked live" }, "the scan's price, not checked")
    w.Wait(30)
    H.eq(#w.ah.sent, 2, "not asked over and over")
    H.eq(w.Ends(), "item no answer, item no answer", "the trace")
    w.ah.silent = false
    UI.Fire(w.Refresh(), "OnClick")
    H.same({ #w.ah.sent, w.Line(), w.Refresh().enabled }, { 3, "Checking the price at the AH...", false }, "Refresh: a new check, shown at once")
    w.Wait(2)
    H.same({ w.Row().live, w.Button() }, { true, "Buy 1" }, "live")
end)

H.test("prices over a minute old whose check fails: the bar says so", function()
    local w = World()
    w.Send(Gear(w, GORILLA))
    w.Wait(2)
    H.eq(w.Button(), "Buy 1", "(live)")
    w.ah.silent = true
    w.Wait(70)
    H.same({ w.Button(), w.Line() }, { "Buy (off)", NOT_ANSWERED }, "the old prices buy nothing")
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

H.test("the tab hidden while a check has no answer: it is not sent again, and shown again it starts over", function()
    local w = World()
    w.ah.silent = true
    w.Send(Gear(w, GORILLA))
    w.Wait(1)
    H.eq(#w.ah.sent, 1, "(asked)")
    w.FM.OpenTable("picks")
    w.Wait(8)
    H.eq(#w.ah.sent, 1, "nothing more")
    w.ah.silent = false
    w.FM.OpenTable("buy")
    w.Wait(2)
    H.same({ #w.ah.sent, w.Row().live }, { 2, true }, "checked at once")
end)

H.test("another asker's check that brought only a first batch: the tab asks the item itself, at once", function()
    for _, when in ipairs({ "read before the tab opens", "on its way while the tab opens" }) do
        local w = World()
        w.ah.stack[CLOTH], w.ah.part = 20, true
        w.ah.units[CLOTH] = { { auctionID = 1, unitPrice = 90, quantity = 40, numOwnerItems = 0, owners = { "Someone" } } }
        w.FM.SearchRequest(tostring(CLOTH), "c", "undercut")
        if when == "read before the tab opens" then w.Wait(3) end
        H.eq(w.Sent(), "plain 2589", when .. " (Undercut scan's search)")
        w.Send({ key = tostring(CLOTH), need = 20 })
        w.Wait(4)
        H.same({ w.Sent(), w.Row().live, w.Button() }, { "plain 2589, plain 2589", true, "Buy 20" }, when)
        w.Wait(20)
        H.eq(#w.ah.sent, 2, when .. ": its own first batch is an answer")
    end
end)
