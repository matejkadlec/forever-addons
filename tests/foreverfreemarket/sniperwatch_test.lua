-- ForeverFreeMarket scan/Sniper.lua: watched items join the sniper's search round (FRV-151).
-- Rules:
--   * while the sniper window is open at the AH and "Check watched items while the sniper window is open" is on, the
--     watched items are searched too: one per round, after the sniped items, the next one in the following round (a
--     round grows by one search, the snipes keep their pace); with nothing to snipe, one about every 2 s
--   * a watched item that is also sniped is searched once, by its snipe; a paused watch is not searched; an item sold
--     per auction is searched as the Sell tab does (nothing is bought), its answer is no "cannot be sniped" error
--   * no watched item is searched while a hit waits for the wheel, on a Blizzard Buy or Sell page or its Auctions tab,
--     with the setting off or the marketplace off, or once the sniper stops (its window closed)
--   * FRV-615: while an item is hot (a hit, a purchase or a refused quote of it in the last 10 s) no watched item and no
--     request of the Sell tab goes out, but one of each after it waited 30 s, also while a hit waits; as before once no
--     item is hot any more
--   * the banner names them: "Sniping 2 items · a round takes about 3 s · also checking 3 watched items", with nothing
--     sniped "Checking 2 watched items"
--   * the answer to such a search is logged once per 10 minutes per item, as a sniped item's
-- Whether sniping stays as fast and the AH does not throttle is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua", "scan/Sniper.lua", "trade/Watch.lua" }
local LEATHER, THICK, SWORD = 2318, 4304, 2488 -- two commodities and an item sold per auction
local W1, W2, W3 = 2589, 2592, 4306 -- watched commodities (keys sort as "2589" < "2592" < "4306")

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    -- the rules before FRV-506 (an item without a number buys what the budget allows) hold with Require max units in
    -- sniper off; the requirement's own tests turn it on
    FM.GetSettings().snipeRequireUnits = false
    env.clock = 1795100000
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.SetOverrideBindingClick = function() end
    env.ClearOverrideBindings = function() end
    env.GetMoney = function() return 1000000 end
    env.C_Item = { GetItemMaxStackSizeByID = function(id) return id == SWORD and 1 or 20 end }
    local ah = { results = {}, started = {}, searched = {}, sold = {} }
    ah.GetNumCommoditySearchResults = function(id) return #(ah.results[id] or {}) end
    ah.GetCommoditySearchResultInfo = function(id, i) return ah.results[id][i] end
    ah.StartCommoditiesPurchase = function(id, qty) ah.started[#ah.started + 1] = { id, qty } end
    ah.ConfirmCommoditiesPurchase = function() end
    ah.CancelCommoditiesPurchase = function() end
    ah.MakeItemKey = function(id) return { itemID = id } end
    ah.SendSearchQuery = function(itemKey) ah.searched[#ah.searched + 1] = itemKey.itemID end
    ah.SendSellSearchQuery = function(itemKey) ah.sold[#ah.sold + 1] = itemKey.itemID end
    env.C_AuctionHouse = ah
    local tick
    env.C_Timer.NewTicker = function(_, fn)
        tick = fn
        return { Cancel = function() end }
    end
    FM.ahOpen = true
    FM.snipeWindowShown = true
    FM.SnipeStart()
    -- one tick a second, each search answered at once (nothing listed, or what ah.results holds)
    local function Ticks(n)
        for _ = 1, n do
            env.clock = env.clock + 1
            local before = #ah.searched
            tick()
            if #ah.searched > before then
                env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", ah.searched[#ah.searched])
                FM.SearchRead(ah.searched[#ah.searched], 0, true, true) -- the capture's part (scan/Search.lua)
            end
        end
    end
    return FM, env, ah, Ticks
end

local function Watch(FM, env, ...)
    for _, id in ipairs({ ... }) do H.eq(FM.WatchSave(tostring(id), { d = 100 }, env.clock), true, "watch " .. id) end
end

local function Has(list, id)
    for _, v in ipairs(list) do if v == id then return true end end
    return false
end

H.test("sniper and watches: one watched item per round after the sniped ones, the next in the next round", function()
    local FM, env, ah, Ticks = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W3, W1, W2)
    Ticks(9)
    H.same(ah.searched, { LEATHER, THICK, W1, LEATHER, THICK, W2, LEATHER, THICK, W3 }, "the snipes, then one watched item")
    Ticks(3)
    H.same({ ah.searched[10], ah.searched[11], ah.searched[12] }, { LEATHER, THICK, W1 }, "the turn comes round again")
    local text = FM.SnipeStatus()
    H.eq(text, "Sniping 2 items  ·  a round takes about 3 s  ·  also checking 3 watched items",
        "a round grows by one search; the banner names the watched items")
end)

H.test("sniper and watches: with nothing to snipe, a watched item about every 2 s", function()
    local FM, env, ah, Ticks = Load()
    Watch(FM, env, W1, W2)
    Ticks(6)
    H.same(ah.searched, { W1, W2, W1 }, "every 2 s, in turn")
    H.eq(FM.SnipeStatus(), "Checking 2 watched items", "the banner")
    -- every sniped item paused: the same pace
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSetPaused(tostring(LEATHER), true)
    Ticks(4)
    H.eq(#ah.searched, 5, "still every 2 s")
    H.eq(Has(ah.searched, LEATHER), false, "the paused snipe is not searched")
end)

H.test("sniper and watches: a sniped watched item is searched once, by its snipe; a paused watch is not searched", function()
    local FM, env, ah, Ticks = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    Watch(FM, env, LEATHER, W1, W2)
    FM.WatchSetPaused(tostring(W1), true)
    Ticks(6)
    H.same(ah.searched, { LEATHER, W2, LEATHER, W2, LEATHER, W2 }, "Heavy Leather by its snipe, the paused watch never")
    H.eq((FM.SnipeStatus()):find("also checking 1 watched item", 1, true) ~= nil, true, "the count leaves both out")
end)

H.test("sniper and watches: no watched item while a hit waits; the hit is bought as fast as today", function()
    local FM, env, ah, Ticks = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W1)
    ah.results[LEATHER] = { { unitPrice = 90, quantity = 5, numOwnerItems = 0 } }
    Ticks(9) -- at most 30 s (FRV-615, below)
    H.eq(Has(ah.searched, W1), false, "the watched item waits while a hit waits")
    H.eq(#ah.searched, 9, "the snipes keep their pace")
    FM.SnipeBuyClick()
    H.same(ah.started[1], { LEATHER, 5 }, "the wheel buys the hit")
end)

H.test("sniper and watches: no watched item on a Blizzard page, with the setting off, or once the sniper stops", function()
    local FM, env, ah, Ticks = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    Watch(FM, env, W1)
    local shown = { IsShown = function() return true end }
    env.AuctionHouseFrame = { ItemBuyFrame = shown }
    Ticks(4)
    H.same(ah.searched, { LEATHER, LEATHER, LEATHER, LEATHER }, "an item's Buy page: only the snipe")
    env.AuctionHouseFrame = { AuctionsFrame = shown }
    Ticks(2)
    H.eq(Has(ah.searched, W1), false, "the Auctions tab: neither")
    env.AuctionHouseFrame = nil
    FM.GetSettings().watchLiveCheck = false
    Ticks(4)
    H.eq(Has(ah.searched, W1), false, "the setting off: no watched item")
    H.eq(FM.SnipeStatus(), "Sniping 1 item  ·  a round takes about 1 s", "the banner names none")
    FM.GetSettings().watchLiveCheck = true
    FM.GetSettings().marketEnabled = false
    Ticks(4)
    H.eq(Has(ah.searched, W1), false, "the marketplace off: no watched item")
    FM.GetSettings().marketEnabled = true
    Ticks(2)
    H.eq(Has(ah.searched, W1), true, "on again: it is searched")
    FM.SnipeStop()
    local n = #ah.searched
    Ticks(4)
    H.eq(#ah.searched, n, "the sniper stopped: nothing")
end)

H.test("sniper and watches: a watched piece of gear is searched as the Sell tab does, with no sniper error", function()
    local FM, env, ah, Ticks = Load()
    Watch(FM, env, SWORD)
    Ticks(2)
    H.same(ah.sold, { SWORD }, "searched as an item sold per auction")
    local mark = #env.printed
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = SWORD })
    H.eq(#env.printed, mark, "its answer is no \"cannot be sniped\" error")
    H.eq(FM.snipeState.waiting, nil, "its wait is over")
    Ticks(2)
    H.same(ah.sold, { SWORD, SWORD }, "checked again 2 s later")
end)

H.test("sniper and watches: the answer to a watched item's search is logged once per 10 minutes", function()
    local FM, env, ah, Ticks = Load()
    Watch(FM, env, W1)
    Ticks(1)
    local key = tostring(W1)
    H.eq(FM.SnipeSkipCapture(key), false, "the first answer is logged")
    FM.SnipeCaptured(key)
    env.clock = env.clock + 5 * 60
    FM.snipeState.watchAsked[W1] = env.clock -- searched again
    H.eq(FM.SnipeSkipCapture(key), true, "an answer 5 minutes later is not")
    env.clock = env.clock + 10
    H.eq(FM.SnipeSkipCapture(key), false, "a search of yours or another AddOn's is logged as ever")
    env.clock = env.clock + 6 * 60
    FM.snipeState.watchAsked[W1] = env.clock
    H.eq(FM.SnipeSkipCapture(key), false, "10 minutes on: logged again")
end)

H.test("sniper and watches: a watched item and the Sell tab wait for a busy item 30 s at most, then as before (FRV-615)", function()
    local FM, env, ah, Ticks = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W1)
    local n = 0
    -- when each search went out, in seconds since the first tick
    local from, at = env.clock, {}
    local send = ah.SendSearchQuery
    ah.SendSearchQuery = function(itemKey)
        local id = itemKey.itemID
        at[id] = at[id] or {}
        at[id][#at[id] + 1] = env.clock - from
        send(itemKey)
    end
    local function Busy(seconds) -- every answer of the first one shows other units: a new hit, never bought
        for _ = 1, seconds do
            n = n + 1
            ah.results[LEATHER] = { { unitPrice = 90, quantity = 5 + n, numOwnerItems = 0 } }
            Ticks(1)
        end
    end
    Busy(2)
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end -- the request list's own tick: not while sniping
    FM.SearchRequest(tostring(W2), "c") -- the Sell tab's, 2 s after the start
    Busy(70)
    H.eq(#at[W1], 2, "the watched item twice in 72 s")
    H.eq(at[W1][1] >= 30 and at[W1][1] <= 34 and at[W1][2] - at[W1][1] >= 30 and at[W1][2] - at[W1][1] <= 34, true,
        "every 30 s: " .. table.concat(at[W1], ", "))
    H.eq(#at[W2] == 1 and at[W2][1] >= 30 and at[W2][1] <= 36, true, "the Sell tab's price after 30 s: " .. at[W2][1])
    H.eq(#at[LEATHER] >= 30 and #at[THICK] >= 30, true, "the two snipes take turns meanwhile")
    -- its units gone: 10 s later one a round again
    ah.results[LEATHER] = {}
    Ticks(12)
    local before = #at[W1]
    Ticks(6)
    H.eq(#at[W1], before + 2, "a watched item a round")
    FM.SearchRequest(tostring(W2), "c")
    Ticks(4)
    H.eq(#at[W2], 2, "the Sell tab's price after a few seconds")
end)

H.test("sniper and watches: a watched item searched in the middle of a busy round takes no turn at its end (FRV-615)", function()
    local FM, env, ah, Ticks = Load()
    for _, id in ipairs({ LEATHER, THICK, 2934, 2319 }) do FM.SnipeSet(tostring(id), 100) end
    Watch(FM, env, W1)
    -- one item busy for a time that ends at every point of a round: afterwards the snipes keep their pace
    local n = 0
    for busy = 16, 30 do
        for _ = 1, busy do
            n = n + 1
            ah.results[LEATHER] = { { unitPrice = 90, quantity = 5 + n % 7, numOwnerItems = 0 } }
            Ticks(1)
        end
        ah.results[LEATHER] = {}
        Ticks(20) -- no longer busy
        local from = #ah.searched
        Ticks(20)
        local watched = 0
        for i = from + 1, #ah.searched do
            if ah.searched[i] == W1 then watched = watched + 1 end
        end
        H.eq(watched, 4, "busy for " .. busy .. " s: one of five searches is the watched item's")
    end
end)

H.test("sniper and watches: the banner's round stays right while no watched item may go (FRV-615)", function()
    local FM, env, ah, Ticks = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W1)
    Ticks(6)
    env.AuctionHouseFrame = { AuctionsFrame = { IsShown = function() return true end } }
    Ticks(300)
    H.eq((FM.SnipeStatus()):find("a round takes about 2 s", 1, true) ~= nil, true, "the Auctions tab open: " .. FM.SnipeStatus())
    env.AuctionHouseFrame = nil
    Ticks(2)
    H.eq((FM.SnipeStatus()):find("a round takes about [23] s") ~= nil, true, "closed again: " .. FM.SnipeStatus())
    Ticks(6)
    H.eq((FM.SnipeStatus()):find("a round takes about 3 s", 1, true) ~= nil, true, "with the watched item: " .. FM.SnipeStatus())
end)
