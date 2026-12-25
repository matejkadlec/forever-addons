-- ForeverFreeMarket scan/Search.lua: the unit price of an item search's row (FRV-276). Rules:
--   * on Forever a row of an item search (an item sold per auction) groups auctions of one unit each: `quantity` is how
--     many it holds and `buyoutAmount` the price of one of them (docs/forever-api-notes.md). The row's unit price is
--     buyoutAmount, its total buyoutAmount x quantity: in the live listings, the saved last auctions (item.a), the
--     search record's ladder and others' cheapest, and the price handed to Auctionator
--   * a buyout (PlaceBid) of a row's auction counts one unit bought, also when the row groups several
--   * once per bucket (r.itemSearchRepair) the saved last auctions of an item search are mended: each row's buyout
--     times its count; those of a commodity search and rows of one stay as they were
--   * a search record of an item search from before that repair keeps its old unit: its readers (the price graph,
--     the tooltip's outlier check) take from it only a price level of one unit, which a single auction made
-- What the AH answers is the in-game test's job.

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Search.lua",
    "trade/Performance.lua", "trade/PriceHistory.lua" }
local QUIVER = 264043 -- Craftsman's Writ: Heavy Quiver
local KEY = tostring(QUIVER)
local LINK = "|cff1eff00|Hitem:264043::::::::40:::::::::|h[Craftsman's Writ: Heavy Quiver]|h|r"

-- The last search of Heavy Quiver in the maintainer's saved data of 2026-11-29 (item.a): auction ID, rows' quantity,
-- buyoutAmount; the deep scan of the same hour listed each of them as single auctions of 1 at that price
local QUIVER_ROWS = { { 101, 5, 4399 }, { 102, 2, 4400 }, { 103, 8, 4499 }, { 104, 2, 5108 }, { 105, 4, 5200 },
    { 106, 1, 5600 }, { 107, 2, 5800 }, { 108, 1, 5898 } }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + 400000 * 60
    FM.InitializeSavedData()
    FM.dataVersion = 0 -- scan/Snapshot.lua starts it in the game
    FM.ItemStacks = function() return false end
    env.fed = {}
    FM.FeedAuctionatorItem = function(key, unit, qty) env.fed[#env.fed + 1] = { key = key, unit = unit, qty = qty } end
    return FM, env, FM.R()
end

-- The AH answering an item search of Heavy Quiver with these rows (others' auctions), complete
local function Answer(FM, env, rows)
    local results = {}
    for i, row in ipairs(rows) do
        results[i] = { auctionID = row[1], quantity = row[2], buyoutAmount = row[3], itemLink = LINK, owners = { "Seller" .. i },
            timeLeftSeconds = 7200, containsOwnerItem = false }
    end
    env.C_AuctionHouse = {
        GetNumItemSearchResults = function() return #results end,
        GetItemSearchResultInfo = function(_, i) return results[i] end,
        HasFullItemSearchResults = function() return true end,
    }
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = QUIVER, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
    env.FlushTimers()
end

H.test("item search: a row of 5 at 43s 99c is 5 units at 43s 99c each, not one at 8s 80c", function()
    local FM, env, r = Load()
    Answer(FM, env, QUIVER_ROWS)
    local live = FM.live[KEY]
    H.same(live.ladder[1], { 4399, 5 }, "the cheapest level of the live listings")
    H.same(live.ladder[2], { 4400, 2 }, "the next level")
    H.eq(live.qty, 25, "every unit")
    local item = r.items[KEY]
    H.eq(item.a:match("|1|(.-),"), B(101) .. ":5:" .. B(4399 * 5) .. ":" .. B(7200) .. ":" .. FM.Hash("Seller1"),
        "the saved row's buyout is all of its units")
    local record = FM.Split(item.s, ",")
    H.eq(record[2], "i", "an item search")
    H.eq(record[5]:match("^([^/]+)"), B(4399) .. ":5", "the record's ladder starts at 43s 99c")
    H.eq(FM.Dec(record[11]), 4399, "others' cheapest")
    H.same(env.fed[1], { key = KEY, unit = 4399, qty = 25 }, "Auctionator gets 43s 99c")
end)

H.test("item search: a row of yours and others' at one price counts theirs, and offers no auction of it to buy (FRV-744)", function()
    local FM, env = Load()
    local results = {
        { auctionID = 7, quantity = 3, buyoutAmount = 500, itemLink = LINK, owners = { "player", "Other" }, totalNumberOfOwners = 2,
            timeLeftSeconds = 7200, containsOwnerItem = true },
        { auctionID = 8, quantity = 2, buyoutAmount = 600, itemLink = LINK, owners = { "player" }, totalNumberOfOwners = 1,
            timeLeftSeconds = 7200, containsOwnerItem = true },
    }
    env.C_AuctionHouse = { GetNumItemSearchResults = function() return #results end,
        GetItemSearchResultInfo = function(_, i) return results[i] end, HasFullItemSearchResults = function() return true end }
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = QUIVER, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
    env.FlushTimers()
    local live = FM.live[KEY]
    H.same({ live.ladder, live.own, live.ownMin }, { { { 500, 1 } }, 4, 500 }, "one unit of the other seller at 5s, four yours")
    for _, e in ipairs(live.list) do H.eq(e.auctionID, nil, "its auction may be yours") end
    -- a row all yours keeps its number apart: Undercut and Ahead find your auction by it (FRV-1005, FRV-1016)
    local own = {}
    for _, e in ipairs(live.list) do own[#own + 1] = e.unit .. ":" .. tostring(e.ownID) end
    H.eq(table.concat(own, ","), "500:nil,500:nil,600:8", "the numbers of yours")
end)

H.test("item search: a buyout of a row that groups 5 auctions counts one unit", function()
    local FM, env = Load()
    local bid
    env.hooksecurefunc = function(_, name, hook) if name == "PlaceBid" then bid = hook end end
    Answer(FM, env, QUIVER_ROWS)
    env.C_AuctionHouse.PlaceBid = function() end
    env.FireEvent("AUCTION_HOUSE_SHOW")
    H.eq(type(bid), "function", "PlaceBid is hooked")
    bid(101, 4399)
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 101)
    H.eq(FM.ItemBoughtSince(KEY, 0), 1, "one unit bought")
end)

H.test("repair: the last auctions of an item search are mended once, a commodity's are not", function()
    local FM, _, r = Load()
    r.itemSearchRepair, r.itemSearchRepaired = nil, nil
    local stamp = B(399000)
    -- as 1.76 saved them: the row's buyoutAmount, the price of one of its auctions
    r.items[KEY] = { s = "s" .. B(398000) .. ",i,1,1," .. B(4399) .. ":1;s" .. stamp .. ",i,1,3," .. B(880) .. ":5/" .. B(4400) .. ":1",
        a = stamp .. "|1|" .. B(101) .. ":5:" .. B(4399) .. ":" .. B(7200) .. ":ab," .. B(106) .. ":1:" .. B(4400) .. ":" .. B(7200) .. ":cd" }
    -- a commodity search: its rows' buyout is already the total
    r.items["2318"] = { s = "s" .. stamp .. ",c,1,1," .. B(50) .. ":20", a = stamp .. "|1|" .. B(9) .. ":20:" .. B(1000) .. ":0:?" }
    FM.RepairItemSearches(r)
    H.eq(r.items[KEY].a, stamp .. "|1|" .. B(101) .. ":5:" .. B(4399 * 5) .. ":" .. B(7200) .. ":ab," .. B(106) .. ":1:"
        .. B(4400) .. ":" .. B(7200) .. ":cd", "the row of 5 holds 5 x 43s 99c, the row of 1 stays")
    H.eq(r.items["2318"].a, stamp .. "|1|" .. B(9) .. ":20:" .. B(1000) .. ":0:?", "the commodity's row stays")
    H.eq(r.itemSearchRepair, FM.ITEM_SEARCH_REPAIR, "marked")
    H.eq(r.itemSearchRepaired.rows, 1, "one row mended")
    FM.RepairItemSearches(r)
    H.eq(r.items[KEY].a:match(":5:([^:]+):"), B(4399 * 5), "a second run changes nothing")
end)

H.test("old item search records: the price graph takes others' cheapest only where one auction of one made it", function()
    local FM, env, r = Load()
    local repairT = env.clock - 3600
    r.itemSearchRepaired = { t = repairT, rows = 0 }
    local function Stamp(t) return "s" .. B(math.floor((t - FM.EPOCH) / 60)) end
    local before, after = repairT - 2 * 3600, repairT + 1800
    r.items[KEY] = { s = table.concat({
        -- before the repair: 5 at "8s 80c" (one row of 5 divided by 5) is no price; a level of 1 unit at 52s is exact
        Stamp(before - 3 * 3600) .. ",i,1,2," .. B(880) .. ":5/" .. B(4400) .. ":2,,,,,," .. B(880),
        Stamp(before) .. ",i,1,2," .. B(5200) .. ":1/" .. B(5300) .. ":4,,,,,," .. B(5200),
        -- after it: in one unit
        Stamp(after) .. ",i,1,1," .. B(4399) .. ":5,,,,,," .. B(4399),
    }, ";") }
    H.eq(FM.OldItemSearch("i", before), true, "an item search before the repair")
    H.eq(FM.OldItemSearch("c", before), false, "a commodity search is never old")
    H.eq(FM.OldItemSearch("i", after), false, "an item search after it")
    H.eq(FM.SearchLevelQty(B(5200) .. ":1/" .. B(5300) .. ":4", 5300), 4, "the units of a level")
    local searches, low = 0, nil
    for _, p in ipairs(FM.PriceSeries(KEY, "day").periods) do
        searches = searches + (p.searches or 0)
        if p.low and (not low or p.low < low) then low = p.low end
    end
    H.eq(searches, 2, "the exact old search and the new one")
    H.eq(low, 4399, "the lowest price is 43s 99c, not 8s 80c")
end)

-- FRV-51: the Auctions tab judges an item with "of the ..." variants on your auction's variant only, so a full search
-- keeps the listings of others per variant (their bonus IDs sorted) and those whose link had no name yet apart
H.test("item search: the listings of others per \"of the ...\" variant, those whose link was not loaded apart", function()
    local FM, env = Load()
    local OWL = "|cff1eff00|Hitem:264043::::::::40::::1:12726:::|h[Heavy Quiver of the Owl]|h|r"
    local BEAR = "|cff1eff00|Hitem:264043::::::::40::::1:12751:::|h[Heavy Quiver of the Bear]|h|r"
    local UNREAD = "|cff1eff00|Hitem:264043::::::::40::::1:12751:::|h[]|h|r"
    local rows = { { 201, 2, 4000, OWL }, { 202, 1, 4200, OWL }, { 203, 3, 3900, BEAR }, { 204, 1, 3800, UNREAD } }
    local results = {}
    for i, row in ipairs(rows) do
        results[i] = { auctionID = row[1], quantity = row[2], buyoutAmount = row[3], itemLink = row[4], owners = { "Seller" .. i },
            timeLeftSeconds = 7200, containsOwnerItem = false }
    end
    env.C_AuctionHouse = {
        GetNumItemSearchResults = function() return #results end,
        GetItemSearchResultInfo = function(_, i) return results[i] end,
        HasFullItemSearchResults = function() return true end,
    }
    env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = QUIVER, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
    env.FlushTimers()
    local live = FM.live[KEY]
    H.same(live.bonus["12726"], { { 4000, 2 }, { 4200, 1 } }, "the Owls")
    H.same(live.bonus["12751"], { { 3900, 3 } }, "the Bears")
    H.same(live.unread, { { 3800, 1 } }, "the one whose link had no name yet")
    H.eq(live.ladder[1][1], 3800, "the item's ladder still holds them all")
end)
