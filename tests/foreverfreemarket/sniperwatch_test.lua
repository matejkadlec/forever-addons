-- ForeverFreeMarket scan/sniper/: watched items join the sniper's search round (FRV-151).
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
local AH = require("test_ah")
local Sn = require("ah_sniper")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/SearchQueue.lua", "scan/sniper/",
    "trade/Watch.lua" }
local LEATHER, THICK, SWORD = 2318, 4304, 2488 -- two commodities and an item sold per auction
local W1, W2, W3 = 2589, 2592, 4306 -- watched commodities (keys sort as "2589" < "2592" < "4306")
local MORE = AH.Goods({ [THICK] = "Thick Leather", [W2] = "Wool Cloth", [W3] = "Silk Cloth", [2934] = "Ruined Leather Scraps",
    [2319] = "Medium Leather" })
-- An hour in which the AH takes the next search 1 s after the last one: the banner's round is as many seconds as searches
local STEADY = { delay = { search = { 0.15, 0.15, 0.15 } }, throttleWait = { 0.8, 0.8 } }

-- The sniper searching by itself at the open AH. Searched(): the items of its plain searches so far; Searches(n): until n
-- more of them went out
local function Load(options)
    local o = { searches = true, items = MORE }
    for k, v in pairs(options or {}) do o[k] = v end
    local w = Sn.World(FILES, o)
    local FM, env = w.FM, w.env
    -- the capture's part (scan/Search.lua): it reads an answer's rows after the event
    FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
        env.C_Timer.After(0.6, function() FM.SearchRead(itemID, 0, true, true) end)
    end)
    local function Searched()
        local list = {}
        for i, call in ipairs(w.Calls("SendSearchQuery")) do list[i] = call.args[1].itemID end
        return list
    end
    local function Searches(n)
        local target = #w.Calls("SendSearchQuery") + n
        H.eq(w.Until(function() return #w.Calls("SendSearchQuery") >= target end, 5 * n), true, n .. " more searches")
    end
    return FM, env, w, Searched, Searches
end

local function Watch(FM, env, ...)
    for _, id in ipairs({ ... }) do H.eq(FM.WatchSave(tostring(id), { d = 100 }, env.clock), true, "watch " .. id) end
end

local function Has(list, id)
    for _, v in ipairs(list) do if v == id then return true end end
    return false
end

H.test("sniper and watches: one watched item per round after the sniped ones, the next in the next round", function()
    local FM, env, _, Searched, Searches = Load(STEADY)
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W3, W1, W2)
    Searches(9)
    H.same(Searched(), { LEATHER, THICK, W1, LEATHER, THICK, W2, LEATHER, THICK, W3 }, "the snipes, then one watched item")
    Searches(3)
    local all = Searched()
    H.same({ all[10], all[11], all[12] }, { LEATHER, THICK, W1 }, "the turn comes round again")
    local text = FM.SnipeStatus()
    H.eq(text, "Sniping 2 items  ·  a round takes about 3 s  ·  also checking 3 watched items",
        "a round grows by one search; the banner names the watched items")
end)

H.test("sniper and watches: with nothing to snipe, a watched item about every 2 s", function()
    local FM, env, w, Searched = Load()
    Watch(FM, env, W1, W2)
    w.Run(6)
    H.same(Searched(), { W1, W2, W1 }, "every 2 s, in turn")
    H.eq(FM.SnipeStatus(), "Checking 2 watched items", "the banner")
    -- every sniped item paused: the same pace
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSetPaused(tostring(LEATHER), true)
    w.Run(4)
    H.eq(#Searched(), 5, "still every 2 s")
    H.eq(Has(Searched(), LEATHER), false, "the paused snipe is not searched")
end)

H.test("sniper and watches: a sniped watched item is searched once, by its snipe; a paused watch is not searched", function()
    local FM, env, _, Searched, Searches = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    Watch(FM, env, LEATHER, W1, W2)
    FM.WatchSetPaused(tostring(W1), true)
    Searches(6)
    H.same(Searched(), { LEATHER, W2, LEATHER, W2, LEATHER, W2 }, "Heavy Leather by its snipe, the paused watch never")
    H.eq((FM.SnipeStatus()):find("also checking 1 watched item", 1, true) ~= nil, true, "the count leaves both out")
end)

H.test("sniper and watches: no watched item while a hit waits; the hit is bought as fast as today", function()
    local FM, env, w, Searched = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W1)
    w.List(LEATHER, { { 90, 5 } })
    w.Run(9) -- at most 30 s (FRV-615, below)
    H.eq(Has(Searched(), W1), false, "the watched item waits while a hit waits")
    H.eq(#Searched() >= 9, true, "the snipes keep their pace: " .. #Searched() .. " in 9 s")
    w.Step()
    H.same(w.Started()[1], { LEATHER, 5 }, "the wheel buys the hit")
    w.Run(3)
    H.eq(#w.bought, 1, "and the AH sells it")
end)

H.test("sniper and watches: a hit older than its item is hot keeps the watched item waiting too", function()
    local FM, env, w, Searched, Searches = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    Watch(FM, env, W1)
    w.List(LEATHER, { { 90, 5 } })
    local function Hit() return FM.snipeState.hits[tostring(LEATHER)] end
    H.eq(w.Until(function() return Hit() ~= nil end, 5), true, "(a hit)")
    w.Hold(true) -- the AH is busy for 12 s: the item is hot for 10, its hit is bought for 30
    w.Run(12)
    H.eq(Hit() ~= nil and env.GetTime() - FM.snipeState.hot[tostring(LEATHER)] > 10, true, "(the hit waits, its item is not hot any more)")
    local n = #Searched()
    w.Hold(false)
    Searches(1)
    H.eq(Searched()[n + 1], LEATHER, "the next search is the snipe's")
end)

H.test("sniper and watches: no watched item on a Blizzard page, with the setting off, or once the sniper stops", function()
    local FM, env, w, Searched, Searches = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    Watch(FM, env, W1)
    local shown = { IsShown = function() return true end }
    env.AuctionHouseFrame = { ItemBuyFrame = shown }
    Searches(4)
    H.same(Searched(), { LEATHER, LEATHER, LEATHER, LEATHER }, "an item's Buy page: only the snipe")
    env.AuctionHouseFrame = { AuctionsFrame = shown }
    Searches(2)
    H.eq(Has(Searched(), W1), false, "the Auctions tab: neither")
    env.AuctionHouseFrame = nil
    FM.GetSettings().watchLiveCheck = false
    Searches(4)
    H.eq(Has(Searched(), W1), false, "the setting off: no watched item")
    H.eq(FM.SnipeStatus(), "Sniping 1 item  ·  a round takes about 1 s", "the banner names none")
    FM.GetSettings().watchLiveCheck = true
    FM.GetSettings().marketEnabled = false
    Searches(4)
    H.eq(Has(Searched(), W1), false, "the marketplace off: no watched item")
    FM.GetSettings().marketEnabled = true
    Searches(3)
    H.eq(Has(Searched(), W1), true, "on again: it is searched")
    FM.SnipeStop()
    local n = #Searched()
    w.Run(4)
    H.eq(#Searched(), n, "the sniper stopped: nothing")
end)

H.test("sniper and watches: a watched piece of gear is searched as the Sell tab does, with no sniper error", function()
    -- by the key of its item level; by the bare item ID while the client does not tell the level (the AH answers few of those)
    for _, case in ipairs({ { "SendSearchQuery", 22 }, { "SendSellSearchQuery", false } }) do
        local call, level = case[1], case[2]
        local items = { [SWORD] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = level or nil } }
        local FM, env, w = Load({ items = items, sellSearchOfGear = true })
        w.OtherPosts(SWORD, 5000)
        Watch(FM, env, SWORD)
        w.Run(1.9)
        local calls = w.Calls(call)
        H.eq(#calls, 1, call .. ": searched as an item sold per auction")
        H.same({ calls[1].args[1].itemID, calls[1].args[1].itemLevel }, { SWORD, level or 0 }, call .. ": by its key")
        H.eq(w.fired.ITEM_SEARCH_RESULTS_UPDATED, 1, call .. ": answered")
        H.eq(#env.printed, 0, call .. ": its answer is no \"cannot be sniped\" error")
        H.eq(FM.snipeState.waiting, nil, call .. ": its wait is over")
        w.Run(2)
        H.eq(#w.Calls(call), 2, call .. ": checked again 2 s later")
    end
end)

H.test("sniper and watches: the answer to a watched item's search is logged once per 10 minutes", function()
    local FM, env, w, Searched = Load()
    Watch(FM, env, W1)
    w.Run(1)
    local key = tostring(W1)
    H.eq(FM.SnipeSkipCapture(key), false, "the first answer is logged")
    FM.SnipeCaptured(key)
    w.Run(5 * 60)
    H.eq(#Searched() > 100, true, "searched again and again: " .. #Searched())
    H.eq(FM.SnipeSkipCapture(key), true, "an answer 5 minutes later is not")
    w.Searches(false)
    w.Run(10)
    H.eq(FM.SnipeSkipCapture(key), false, "a search of yours or another AddOn's is logged as ever")
    w.Searches(true)
    w.Run(6 * 60)
    H.eq(env.clock - FM.snipeState.watchAsked[W1] < 3, true, "searched a moment ago")
    H.eq(FM.SnipeSkipCapture(key), false, "10 minutes on: logged again")
end)

H.test("sniper and watches: a watched item and the Sell tab wait for a busy item 30 s at most, then as before (FRV-615)", function()
    local FM, env, w, _, Searches = Load()
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W1)
    local n = 0
    -- when each search of an item went out, in seconds since now
    local from = env.clock
    local function At(id)
        local at = {}
        for _, call in ipairs(w.Calls("SendSearchQuery")) do
            if call.args[1].itemID == id then at[#at + 1] = call.at - from end
        end
        return at
    end
    local function Busy(seconds) -- every answer of the first one shows other units: a new hit, never bought
        for _ = 1, seconds do
            n = n + 1
            w.List(LEATHER, { { 90, 5 + n } })
            w.Run(1)
        end
    end
    Busy(2)
    FM.SearchRequest(tostring(W2), "c") -- the Sell tab's, 2 s after the start
    Busy(70)
    local w1, w2 = At(W1), At(W2)
    H.eq(#w1, 2, "the watched item twice in 72 s")
    H.eq(w1[1] >= 30 and w1[1] <= 34 and w1[2] - w1[1] >= 30 and w1[2] - w1[1] <= 34, true,
        "every 30 s: " .. table.concat(w1, ", "))
    H.eq(#w2 == 1 and w2[1] >= 30 and w2[1] <= 36, true, "the Sell tab's price after 30 s: " .. w2[1])
    H.eq(#At(LEATHER) >= 30 and #At(THICK) >= 30, true, "the two snipes take turns meanwhile")
    -- its units gone: 10 s later one a round again
    w.List(LEATHER, {})
    w.Run(12)
    local before = #At(W1)
    Searches(6)
    H.eq(#At(W1), before + 2, "a watched item a round")
    FM.SearchRequest(tostring(W2), "c")
    w.Run(4)
    H.eq(#At(W2), 2, "the Sell tab's price after a few seconds")
end)

H.test("sniper and watches: a watched item searched in the middle of a busy round takes no turn at its end (FRV-615)", function()
    local FM, env, w, Searched, Searches = Load()
    for _, id in ipairs({ LEATHER, THICK, 2934, 2319 }) do FM.SnipeSet(tostring(id), 100) end
    Watch(FM, env, W1)
    -- one item busy for a time that ends at every point of a round: afterwards the snipes keep their pace
    local n = 0
    for busy = 16, 30 do
        for _ = 1, busy do
            n = n + 1
            w.List(LEATHER, { { 90, 5 + n % 7 } })
            w.Run(1)
        end
        w.List(LEATHER, {})
        w.Run(20) -- no longer busy
        local from = #Searched()
        Searches(20)
        local watched, all = 0, Searched()
        for i = from + 1, from + 20 do
            if all[i] == W1 then watched = watched + 1 end
        end
        H.eq(watched, 4, "busy for " .. busy .. " s: one of five searches is the watched item's")
    end
end)

H.test("sniper and watches: the banner's round stays right while no watched item may go (FRV-615)", function()
    local FM, env, w, _, Searches = Load(STEADY)
    FM.SnipeSet(tostring(LEATHER), 100)
    FM.SnipeSet(tostring(THICK), 300)
    Watch(FM, env, W1)
    Searches(6)
    env.AuctionHouseFrame = { AuctionsFrame = { IsShown = function() return true end } }
    w.Run(300)
    H.eq((FM.SnipeStatus()):find("a round takes about 2 s", 1, true) ~= nil, true, "the Auctions tab open: " .. FM.SnipeStatus())
    env.AuctionHouseFrame = nil
    Searches(2)
    H.eq((FM.SnipeStatus()):find("a round takes about [23] s") ~= nil, true, "closed again: " .. FM.SnipeStatus())
    Searches(6)
    H.eq((FM.SnipeStatus()):find("a round takes about 3 s", 1, true) ~= nil, true, "with the watched item: " .. FM.SnipeStatus())
end)
