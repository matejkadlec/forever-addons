-- ForeverFreeMarket core/House.lua: which Auction House is open and whose bucket takes what is read there (FRV-896).
-- Rules:
--   * the neutral houses (Booty Bay, Gadgetzan, Everlook) are told by the auctioneer's NPC ID, else by the map or a map
--     around it; anything unknown, secret or failing is your faction's house, as before. The faction the client gives the
--     auctioneer decides nothing
--   * at a neutral house nothing read changes your faction's bucket: a deep scan, a browse scan, a search, a post, a list
--     of your auctions, a cancel or the AH's word on one go to realms["<realm>-Neutral"]; Auctionator's prices, price
--     watches, the flips and the measured deposits are left alone
--   * a save goes into the bucket of the house it was read at, also when that house closed since
--   * FM.R() is your faction's everywhere else; the live answers are the open house's, your faction's wait for it
--   * at your faction's house everything is written as before and no neutral bucket is made
--   * what you listed at a neutral house still counts as yours: your posts, deposits, sales and units (FM.Ledgers)
-- The AH is the shared test AH (lib/test_ah.lua), with auctions of its own for each house (Open).
-- What the client answers for an auctioneer is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Auctionator.lua",
    "scan/Search.lua", "scan/AHTraffic.lua", "scan/Ledger.lua", "scan/Worth.lua", "scan/Characters.lua", "scan/SearchQueue.lua",
    "trade/Crafts.lua", "trade/Cost.lua", "trade/Basis.lua", "trade/Performance.lua" }
local NOW = 400000 -- minutes since FM.EPOCH
local CLOTH, SWORD = 4306, 2488
local BEARDO, CHILTON = 8661, 8670 -- the auctioneers of Gadgetzan and Stormwind
local HOUSE = { "items", "last", "scans", "gearDays", "depth", "owned", "scanLog", "posts", "events", "batches" }

local function Guid(npc)
    return "Creature-0-6842-0-1-" .. npc .. "-00001A2B3C"
end

local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Copy(v) end
    return out
end

-- A character with market data of its faction, in front of no auctioneer yet
local function Load()
    local items = { [CLOTH] = { name = "Silk Cloth", stack = 20, vendor = 10, class = 7 } }
    local w = AH.With(FILES, { items = items, wholeSeconds = true })
    local FM, env = w.FM, w.env
    env.clock = FM.EPOCH + NOW * 60
    env.UnitGUID = function(unit)
        if unit == "npc" then return env.npc and Guid(env.npc) or nil end
        return "Player-1-00AA"
    end
    FM.InitializeSavedData()
    FM.dataVersion = 0
    env.fed = {}
    env.Auctionator = { Database = { SetPrice = function(_, key) env.fed[#env.fed + 1] = key end } }
    w.houses = {}
    w.open = true -- (the AH's word on your auctions comes wherever you are)
    w.Fire("PLAYER_LOGIN")
    w.Run(6)
    return w, FM.R()
end

-- What the server has from now on is the house of this auctioneer: the neutral ones share their auctions, as your faction's do
local function At(w, npc)
    local name = (npc == CHILTON or not npc) and "home" or "neutral"
    w.houses[name] = w.houses[name] or { auctions = {}, ids = {}, sales = {} }
    for k, v in pairs(w.houses[name]) do w.server[k] = v end
end

local function Open(w, npc)
    w.env.npc = npc
    At(w, npc)
    w.Fire("AUCTION_HOUSE_SHOW")
    w.FM.ahOpen, w.FM.ahOpenedAt = true, w.FM.Now()
end

-- ForeverFreeMarket.lua, the last file, leaves the house after every other handler
local function Close(w)
    w.FM.ahOpen = false
    w.Fire("AUCTION_HOUSE_CLOSED")
    w.FM.LeaveHouse()
end

local function Scan(w, unit, wait)
    local FM = w.FM
    local snap = FM.NewSnapshot("fm")
    FM.SnapshotAdd(snap, tostring(CLOTH), "Silk Cloth", 5, 5 * unit)
    if not wait then
        if FM.FeedAuctionator then FM.FeedAuctionator(snap, function() end) end
        FM.FinalizeSnapshot(snap)
        w.Run(1)
    end
    return snap
end

-- Somebody's search of the cloth, answered: others list `qty` at `unit`. The AddOn reads the answer in the next frame
local function Search(w, unit, qty)
    w.List(CLOTH, { { unit, qty } })
    H.eq(w.Search(CLOTH), true, "a search's answer")
end

-- You post `qty` cloth; the auction's ID
local function Post(w, qty, unit)
    local n = #w.server.posted
    w.Settle()
    w.Give(CLOTH, qty)
    w.env.C_AuctionHouse.PostCommodity(w.env.ItemLocation:CreateFromBagAndSlot(0, #w.bags), 3, qty, unit)
    H.eq(w.Until(function() return #w.server.posted > n end, 10), true, "posted")
    w.Settle()
    return w.server.posted[n + 1].id
end

-- Anyone asks for the list of your auctions, and the AddOn takes it
local function Owned(w)
    w.Owned()
    w.Run(1)
end

local function House(r)
    local out = {}
    for _, name in ipairs(HOUSE) do out[name] = Copy(r[name]) end
    return out
end

H.test("house: a neutral one by its auctioneer, else by the map; whatever is not known is your faction's", function()
    local w = Load()
    local FM, env = w.FM, w.env
    env.maps = { [1414] = { name = "Kalimdor", mapType = 2 }, [1446] = { name = "Tanaris", mapType = 3, parentMapID = 1414 },
        [9001] = { name = "Gadgetzan", mapType = 5, parentMapID = 1446 }, [1453] = { name = "Stormwind City", mapType = 3 } }
    local function HouseAt(npc, map)
        env.playerMap = map
        Open(w, npc)
        local house = FM.openHouse
        Close(w)
        H.eq(FM.openHouse, nil, "closed")
        return house
    end
    for _, npc in ipairs({ 15677, 9858, 15681, BEARDO }) do H.eq(HouseAt(npc, nil), "Neutral", "auctioneer " .. npc) end
    H.eq(HouseAt(99999, 1446), "Neutral", "an auctioneer not listed in Tanaris")
    H.eq(HouseAt(nil, 9001), "Neutral", "no auctioneer's ID, a town's own map inside Tanaris")
    H.eq(HouseAt(CHILTON, 1453), nil, "Stormwind")
    H.eq(HouseAt(99999, 1453), nil, "an auctioneer not listed in Stormwind")
    H.eq(HouseAt(nil, nil), nil, "nothing known")
    env.UnitFactionGroup = function(unit) return unit == "npc" and "Neutral" or "Alliance" end
    H.eq(HouseAt(CHILTON, 1453), nil, "the faction the client gives decides nothing")
    H.eq(FM.HouseStatus():find("faction Neutral", 1, true) ~= nil, true, "/ffm status says it: " .. FM.HouseStatus())
    -- secret values and an error
    FM.IsSecret = function(v) return v == Guid(BEARDO) or v == 1446 end
    H.eq(HouseAt(BEARDO, 1446), nil, "both secret")
    FM.IsSecret = function() return false end
    env.C_Map.GetBestMapForUnit = function() error("no map") end
    H.eq(HouseAt(99999, 1446), nil, "an error")
end)

H.test("house: what is read at a neutral one leaves your faction's data as it was", function()
    local w, r = Load()
    local FM, env = w.FM, w.env
    -- a day at your faction's house first
    Open(w, CHILTON)
    Scan(w, 100)
    Search(w, 100, 7)
    w.Run(1)
    local home = Post(w, 10, 120)
    Owned(w)
    H.eq(r.owned.Tester.list:find(B(home), 1, true) ~= nil, true, "your auction there")
    Close(w)
    H.eq(FM.NeutralBucket(), nil, "no neutral bucket from your own house")
    H.eq(#env.fed > 0, true, "Auctionator got its prices")
    H.eq(FM.live[tostring(CLOTH)].ladder[1][1], 100, "the live answer")
    local before, settings = House(r), Copy(r.settings)
    env.fed = {}
    local watched, flips, moved = 0, 0, {}
    FM.WatchOf = function() return {} end
    FM.WatchSearched = function() watched = watched + 1 end
    FM.FlipFollowSearch = function() flips = flips + 1 end
    FM.OnDeepScanSaved = function() moved[#moved + 1] = "scan" end

    w.Run(600)
    Open(w, BEARDO)
    H.eq(next(FM.live), nil, "no live answer of your faction's house")
    H.eq(FM.HomeLive("live")[tostring(CLOTH)].ladder[1][1], 100, "which waits")
    Scan(w, 900)
    FM.ProcessBrowseScan({ { itemKey = { itemID = SWORD, itemLevel = 0, itemSuffix = 0 }, minPrice = 77, totalQuantity = 2 } }, "aucb")
    Search(w, 950, 3)
    w.Run(1)
    local kept, given = Post(w, 4, 940), Post(w, 2, 930)
    Owned(w)
    env.C_AuctionHouse.CancelAuction(given)
    -- (looked at right at the event: the list read 3 s later would log the cancel as well)
    H.eq(w.Until(function() return w.fired.AUCTION_CANCELED == 1 end, 5), true, "one cancelled")
    H.same(House(FM.R()), before, "your faction's bucket")
    H.eq(FM.R(), r, "is the bucket everywhere else")

    local n = FM.NeutralBucket()
    H.eq(n, env.ForeverMarketDB.realms["TestRealm-Neutral"], "the neutral one's key")
    H.eq(n.items[tostring(CLOTH)].d ~= nil and n.items[tostring(CLOTH)].a ~= nil, true, "its scan and search")
    H.eq(n.items[tostring(SWORD)] ~= nil, true, "its browse scan")
    H.eq(n.last.source, "fm", "its snapshot")
    H.eq(#n.scans, 2, "its scans")
    H.eq(#n.posts, 2, "its posts")
    H.eq(FM.Split(n.posts[1], ",")[8], B(kept), "with their auction IDs")
    H.eq(n.owned.Tester.list:find(B(kept), 1, true) ~= nil, true, "its auctions")
    H.eq(FM.Split(n.events[1], ",")[3], "ocancel", "the cancel")
    H.eq(#n.events, 1, "alone")
    H.eq(n.names, nil, "names are your faction's bucket's")
    H.eq(FM.live[tostring(CLOTH)].ladder[1][1], 950, "the live answer is the open house's")
    H.eq(FM.HouseR().last, n.last, "and so is what its pages read")
    H.same({ #env.fed, watched, flips, #moved }, { 0, 0, 0, 0 }, "Auctionator, watches, flips and the plan")
    H.same(r.settings, settings, "settings")

    Close(w)
    H.eq(FM.live[tostring(CLOTH)].ladder[1][1], 100, "closed: your faction's live answer is back")
    H.eq(FM.HouseR(), r, "and its bucket")
    -- the AH's word finds the auction wherever you are
    w.OtherBuys(kept)
    w.Run(1)
    H.eq(FM.Split(n.events[2], ",")[3], "nsold", "sold at the neutral house")
    H.same(r.events, before.events, "not at yours")
    At(w, CHILTON)
    w.OtherBuys(home)
    w.Run(1)
    H.eq(FM.Split(r.events[#r.events], ",")[3], "nsold", "one of yours sold at your faction's")
end)

H.test("house: a save goes to the house it was read at, also after that one closed or another opened", function()
    local w, r = Load()
    local FM, env = w.FM, w.env
    Open(w, CHILTON)
    Scan(w, 100)
    Close(w)
    local before = House(r)
    Open(w, BEARDO)
    local snap = Scan(w, 900, true)
    FM.feedImporting = true -- the save waits for a feed import
    FM.FinalizeSnapshot(snap)
    Close(w)
    w.Run(5)
    H.eq(FM.NeutralBucket().last, nil, "not yet")
    FM.feedImporting = false
    w.Run(5)
    H.eq(FM.NeutralBucket().last.t, snap.t, "saved there")
    H.same(House(r), before, "your faction's as it was")
    -- the other way round
    w.Run(600)
    Open(w, CHILTON)
    local own = Scan(w, 110, true)
    Close(w)
    Open(w, BEARDO)
    FM.FinalizeSnapshot(own)
    w.Run(1)
    H.eq(r.last.t, own.t, "your faction's own scan")
    H.eq(FM.NeutralBucket().last.t, snap.t, "not in the neutral bucket")
    -- a search's answer still on its way when the neutral house closed is no answer of your faction's
    w.List(CLOTH, { { 950, 3 } })
    w.Settle()
    env.C_AuctionHouse.SendSearchQuery(env.C_AuctionHouse.MakeItemKey(CLOTH))
    local closed = false
    FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function() -- (its rows would be read in the next frame)
        if closed then return end
        closed = true
        Close(w)
    end)
    H.eq(w.Until(function() return closed end, 10), true, "it came, and the house closed in that frame")
    w.Run(2)
    H.eq(FM.live[tostring(CLOTH)], nil, "dropped")
    H.eq(r.items[tostring(CLOTH)].a, nil, "and not saved")
end)

H.test("house: code for a house reads its bucket and gives your faction's back, also after an error", function()
    local w, r = Load()
    local FM = w.FM
    Open(w, BEARDO)
    H.eq(FM.InHouse("Neutral", function(a, b) return a + b end, 1, 2), 3, "arguments and results")
    local ok, err = pcall(FM.InHouse, "Neutral", function() error("broken", 0) end)
    H.same({ ok, err }, { false, "broken" }, "the error goes on")
    H.eq(FM.houseScope, nil, "the scope does not")
    local later
    FM.InHouse("Neutral", function()
        later = FM.KeepHouse(function() return FM.R() end)
        H.eq(FM.InHouse(nil, FM.R), r, "your faction's inside")
    end)
    Close(w)
    H.eq(later() ~= r, true, "a later step stays in the neutral house")
    H.eq(later().names, r.names, "with your faction's names")
    local view = later()
    view.lastReplicateT = 5
    H.eq(r.lastReplicateT, 5, "the server's 15 minutes are shared")
end)

H.test("house: a scan of a neutral one that ends after it closed is not Auctionator's, and the next login is your faction's", function()
    local w, r = Load()
    local FM, env = w.FM, w.env
    Open(w, BEARDO)
    local snap = Scan(w, 900, true)
    Close(w)
    FM.FeedAuctionator(snap, function() end)
    FM.FinalizeSnapshot(snap)
    w.Run(1)
    H.eq(#env.fed, 0, "nothing fed")
    -- a new session on the saved data
    local FM2, env2 = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env2.clock = env.clock + 86400
    env2.ForeverMarketDB = env.ForeverMarketDB
    FM2.InitializeSavedData()
    env2.C_Timer.NewTicker = function() return { Cancel = function() end } end
    env2.FireEvent("PLAYER_LOGIN")
    env2.FlushTimers()
    H.eq(FM2.R(), r, "your faction's bucket")
    H.eq(FM2.NeutralBucket().last.t, snap.t, "the neutral one still there")
end)

H.test("house: your auctions at a neutral house count as yours", function()
    local w, r = Load()
    local FM, env = w.FM, w.env
    FM.Deposit = function(_, n) return n * 10 end
    local since = FM.Now()
    Open(w, BEARDO)
    Post(w, 4, 940)
    w.Run(120)
    Owned(w)
    Close(w)
    H.eq(FM.PostedSince(tostring(CLOTH), since - 120), 4, "a pick's posted units")
    H.eq(FM.PostedSince(tostring(CLOTH), since), 4, "in the minute of its plan too")
    local ledgers = FM.Ledgers(r)
    H.eq(#ledgers, 2, "two ledgers")
    H.eq(ledgers[1], r, "your faction's first")
    H.eq(ledgers[2].posts, FM.NeutralBucket().posts, "then the neutral one's posts")
    H.eq(ledgers[2].invoices, r.invoices, "with the same mail")
    H.eq(#FM.Ledgers({}), 1, "another bucket has its own alone")
    r.events[#r.events + 1] = "1,Tester,ocancel"
    r.events[#r.events + 1] = "2,Tester,mexpired,x"
    FM.NeutralBucket().events[1] = "3,Tester,nsold"
    H.same(FM.Ledgers(r)[2].events, { "2,Tester,mexpired,x", "3,Tester,nsold" }, "its events and the mail, which names no house")
    r.events, FM.NeutralBucket().events = {}, {}
    FM.BagIndex = function() return { [6948] = { all = 1, free = 1 } } end
    env.GetMoney = function() return 5000 end
    local parts = select(6, FM.WorthNow(true))
    H.eq(#parts.all.running, 1, "one auction running in what you hold")
    H.same({ parts.all.running[1].key, parts.all.running[1].qty }, { tostring(CLOTH), 4 }, "the four units there")
    H.eq(parts.own.list, nil, "the reading names your faction's list alone, not read yet")
    H.eq(next((FM.OwnListings())), nil, "not listed at your faction's house: Picks plans on")
    H.eq(FM.InHouse("Neutral", FM.OwnListings)[tostring(CLOTH)].n, 4, "Selling there knows them")
end)

H.test("house: a neutral post of your other faction's character is not in this faction's Profit, purchases or activity", function()
    local w, r = Load()
    local FM = w.FM
    FM.Deposit = function(_, n) return n * 10 end
    r.charInfo = r.charInfo or {}
    r.charInfo.Alt = { seen = FM.Now() }
    Open(w, BEARDO)
    Post(w, 4, 940)
    Close(w)
    local n = FM.NeutralBucket()
    local mine = n.posts[1]
    n.posts[2] = (mine:gsub(",Tester,", ",Alt,"))    -- a character of this faction
    n.posts[3] = (mine:gsub(",Tester,", ",Hordie,")) -- one of the other
    local function Chars(char)
        local out = {}
        for who in pairs(FM.PerfIntake(r, char, 0).posts) do out[#out + 1] = who end
        table.sort(out)
        return table.concat(out, " ")
    end
    H.eq(Chars(nil), "Alt Tester", "all characters")
    H.eq(Chars("Tester"), "Tester", "one")
    local view = FM.Ledgers(r)[2]
    H.same({ FM.LedgerHas(view, "Tester"), FM.LedgerHas(view, "Alt"), FM.LedgerHas(view, "Hordie"), FM.LedgerHas(r, "Hordie") },
        { true, true, false, true }, "whose lines: your faction's own log is taken whole")
    -- an alt deleted or renamed: its logs stay and count (its Profit history tells whose it was)
    r.worth = { Alt = { FM.Stamp() .. ",1,0,hbmc4" } }
    FM.ForgetCharacter("Alt")
    H.eq(r.charInfo.Alt, nil, "forgotten")
    H.eq(Chars(nil), "Alt Tester", "its neutral posts still count")
end)

H.test("house: a cancel at a neutral one gives its units back to the purchase they came from", function()
    local w, r = Load()
    local FM, env = w.FM, w.env
    env.C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 0, 0, 1 end -- a consumable
    FM.Deposit = function() return 0 end
    local key, hour, now = tostring(CLOTH), 3600, FM.Now()
    local function Line(t, ...) return table.concat({ FM.Stamp(t), "Tester", ... }, ",") end
    -- 20 to trade, listed at the neutral house and cancelled there; 20 more for yourself; the first 20 at your faction's
    r.buys = { (now - 9 * hour) .. "," .. key .. ",20,2000,Tester", (now - 5 * hour) .. "," .. key .. ",20,2000,Tester" }
    FM.InHouse("Neutral", FM.R)
    local n = FM.NeutralBucket()
    n.posts[1] = Line(now - 8 * hour, key, B(20), B(500), "2", "c", "")
    n.events[1] = Line(now - 7 * hour, "ocancel", key, B(20), B(500), B(601), FM.Stamp(now - 8 * hour))
    r.posts[1] = Line(now - 4 * hour, key, B(20), B(500), "2", "c", "")
    local own = {}
    for _, e in ipairs(FM.OwnUse(r, now, {}).list) do own[#own + 1] = { e.t, e.units } end
    H.same(own, { { now - 5 * hour, 20 } }, "the second purchase alone is your own use")
end)

H.test("house: /ffm status names it, /ffm wipe confirm deletes what was read there", function()
    local w = AH.With({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "core/SlashCommands.lua" })
    local FM, env = w.FM, w.env
    env.clock = FM.EPOCH + NOW * 60
    env.UnitGUID = function(unit) return unit == "npc" and Guid(BEARDO) or "Player-1-00AA" end
    FM.InitializeSavedData()
    FM.dataVersion = 0
    local function Said(text)
        for _, line in ipairs(env.printed) do
            if line:find(text, 1, true) then return true end
        end
        return false
    end
    env.SlashCmdList = {}
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
    slash("status")
    H.eq(Said("Auction House:"), false, "none opened yet")
    w.Fire("AUCTION_HOUSE_SHOW")
    Scan(w, 900)
    slash("status")
    H.eq(Said("auctioneer 8661") and Said("Neutral Auction House:"), true, "the house and the auctioneer's ID")
    H.eq(FM.NeutralBucket() ~= nil, true, "saved")
    slash("wipe confirm")
    H.eq(FM.NeutralBucket(), nil, "gone")
    H.eq(FM.InHouse("Neutral", FM.R).last, nil, "a new one starts empty")
end)
