-- ForeverFreeMarket ui/AHButton.lua: the search in Blizzard's own Auction House window, where a click on a row goes while the
-- Buy tab is hidden (FRV-738; every click's until FRV-503). Rules of FM.SearchAH(entries), an entry an item key or
-- { key, name }:
--   * one item: C_AuctionHouse.SendBrowseQuery of its name, the row's own of its variant first, with what Enter in
--     Blizzard's search box sends beside it while its filters are untouched: no level range, every quality (FRV-762)
--   * several items, or one whose name is not known: one C_AuctionHouse.SearchForItemKeys with the item key of the bare
--     item ID per item (each once), for gear its own key as well, the one the AH showed or one of its item level
--   * the sorts of Blizzard's Buy list (its saved browse sorts, else price, then name)
--   * Blizzard's Buy list shows (AuctionHouseFrame:SetDisplayMode, only from another page), then its search box holds the
--     name; empty for several
--   * it goes out at the click, or once the AH's message throttle is free (3 seconds at most); no answer in 3 seconds, a
--     dropped one, or an answer without a row: once more, never a third time; another browse search takes the list over.
--     The marketplace's other searches wait meanwhile; each end is a line of R.searchLog (asker "click")
-- FM.SearchAtAH says in the chat why nothing was searched.
-- The searches go to the test Auction House (tests/lib/test_ah.lua), which answers with what is listed there. What the real
-- one answers and what the calls do to taint is in-game QA.

local H = require("harness")
local AH = require("test_ah")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua", "ui/AHButton.lua" }
local QUALITIES = { 6, 7, 8, 9, 10, 11, 12 } -- Enum.AuctionHouseFilter.PoorQuality to ArtifactQuality
local BUY, ITEM_SELL = { "BrowseResultsFrame" }, { "ItemSellFrame" }

local LEATHER, HEAVY = 2318, 4234
local GEAR, UNTOLD = 14684, 2033 -- gear; the client does not tell the item level of the second

local ITEMS = AH.Goods({ [HEAVY] = "Heavy Leather" })
for id, name in pairs({ [7281] = "Light Leather Bracers", [7282] = "Light Leather Pants" }) do
    ITEMS[id] = { name = name, stack = 1, vendor = 50, class = 4 }
end
ITEMS[10077] = { name = "Engraved Pauldrons", stack = 1, vendor = 900, class = 4, gear = true, level = 40,
    variants = { [7] = { name = "Engraved Pauldrons of Power", bonus = 6607 } } }
ITEMS[GEAR] = { name = "Test Cloak", stack = 1, vendor = 900, class = 4, gear = true, level = 39 }
ITEMS[UNTOLD] = { name = "Test Boots", stack = 1, vendor = 100, class = 4, gear = true, level = 12 }

-- The files at an open AH, whose window shows this display mode; the changes of its display mode (w.modes) and its search
-- box (w.box) are recorded. Others list a Light Leather, a Heavy Leather and Pauldrons of Power
local function Load(displayMode, savedSorts)
    local w = AH.With(FILES, { items = ITEMS })
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    FM.R().names = { ["2318"] = "Light Leather", ["4234"] = "Heavy Leather", ["10077"] = "Engraved Pauldrons" }
    w.List(LEATHER, { { 100, 20 } })
    w.List(HEAVY, { { 200, 20 } })
    w.List(10077, { { 9000, 1, variant = 7 } })
    w.modes, w.box = {}, "left from before"
    env.AuctionHouseSearchContext = { BrowseAll = 1, AllAuctions = 18 }
    env.g_auctionHouseSortsBySearchContext = savedSorts
    env.AuctionHouseFrameDisplayMode = { Buy = BUY, ItemSell = ITEM_SELL }
    env.AuctionHouseFrame = {
        displayMode = displayMode,
        GetDisplayMode = function(self) return self.displayMode end,
        SetDisplayMode = function(self, mode)
            w.modes[#w.modes + 1] = mode
            self.displayMode = mode
            w.box = "" -- the search bar showing empties its box
        end,
        SetSearchText = function(self, text)
            if self.displayMode ~= BUY then return false end
            w.box = text
            return true
        end,
    }
    w.open, FM.ahOpen = true, true -- (scan/DeepScan.lua keeps the second)
    return FM, env, w
end

-- The browse queries so far, and the searches by item keys: { keys, sorts } each
local function Queries(w)
    local out = {}
    for i, call in ipairs(w.Calls("SendBrowseQuery")) do out[i] = call.args[2] end
    return out
end
local function Searches(w)
    local out = {}
    for i, call in ipairs(w.Calls("SearchForItemKeys")) do out[i] = { keys = call.args[2], sorts = call.args[3] } end
    return out
end

-- What the log keeps of the clicks' searches: item, form, end, rows
local function Log(FM)
    local out = {}
    for i, line in ipairs(FM.R().searchLog or {}) do
        local f = {}
        for field in (line .. ","):gmatch("(.-),") do f[#f + 1] = field end
        out[i] = f[2] .. " " .. f[3] .. " " .. f[6] .. " " .. f[7] .. " " .. f[8]
    end
    return out
end

local function IDs(itemKeys)
    local out = {}
    for i, k in ipairs(itemKeys) do out[i] = k.itemID end
    return out
end

H.test("AH search: one item by its name, Blizzard's browse sorts, every quality, the name in its search box", function()
    local FM, _, w = Load(BUY, { [1] = { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = true } } })
    H.eq(FM.SearchAH({ { key = "2318" } }), 1, "one item searched")
    H.same(Queries(w), { { searchString = "Light Leather",
        sorts = { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = true } },
        minLevel = 0, maxLevel = 0, filters = QUALITIES } },
        "one browse query of the name with the Buy list's saved sorts, every quality and no level range, as Enter sends it")
    H.same({ w.box, #w.modes, #Searches(w) }, { "Light Leather", 0, 0 }, "in the box; on the Buy list the page is left alone")
    w.Settle()
    -- a row's own name of its variant
    FM.SearchAH({ { key = "10077", name = "Engraved Pauldrons of Power" } })
    H.eq(Queries(w)[2].searchString, "Engraved Pauldrons of Power", "the variant's name")
    H.eq(w.box, "Engraved Pauldrons of Power", "in the box too")
    w.Settle()
    H.eq(FM.SearchAH({ "4234" }), 1, "an entry that is the item key alone")
    H.eq(Queries(w)[3].searchString, "Heavy Leather", "its name")
    w.Settle()
    FM.SearchAH({ { key = "10077", name = "" } })
    H.eq(Queries(w)[4].searchString, "Engraved Pauldrons", "an empty name is none")
end)

H.test("AH search: without saved sorts, price then name, as Blizzard's browse does by default", function()
    local FM, _, w = Load(BUY, nil)
    FM.SearchAH({ { key = "2318" } })
    H.same(Queries(w)[1].sorts, { { sortOrder = 0, reverseSort = false }, { sortOrder = 1, reverseSort = false } }, "price, name")
end)

H.test("AH search: another page of the AH shows the Buy list first, then the box is filled", function()
    local FM, _, w = Load(ITEM_SELL)
    FM.SearchAH({ { key = "2318" } })
    H.same({ #w.modes, w.modes[1] == BUY, w.box }, { 1, true, "Light Leather" }, "the Buy list, the name in its box")
end)

H.test("AH search: several items, and one without a known name: one search by item ID, the box empty", function()
    local FM, _, w = Load(BUY)
    H.eq(FM.SearchAH({ "2318", { key = "4234" }, { key = "2318" }, "x" }), 2, "two items")
    H.eq(#Searches(w), 1, "one call")
    H.same(IDs(Searches(w)[1].keys), { 2318, 4234 }, "item keys of the bare item IDs, each once")
    H.same({ #Queries(w), w.box }, { 0, "" }, "no name in the box")
    w.Settle()
    w.box = "left from before"
    H.eq(FM.SearchAH({ { key = "999999" } }), 1, "a name not known yet")
    H.same({ IDs(Searches(w)[2].keys), w.box }, { { 999999 }, "" }, "by its item ID")
end)

H.test("AH search: nothing to search sends nothing; the AH closed or a failed call: the chat says why", function()
    local FM, env, w = Load(ITEM_SELL)
    local function Said() return env.printed[#env.printed] or "" end
    H.eq(FM.SearchAH({}), 0, "no items: 0")
    FM.ahOpen = false
    H.eq(FM.SearchAtAH({ { key = "2318" } }), nil, "the AH closed")
    H.eq(Said():find("Open the Auction House to search it.", 1, true) ~= nil, true, Said())
    FM.ahOpen = true
    w.raises.SendBrowseQuery = "once"
    H.eq(FM.SearchAtAH({ { key = "2318" } }), nil, "a failed call")
    H.eq(Said():find("Failed to search the AH", 1, true) ~= nil, true, Said())
    H.eq(Said():find("refuses this SendBrowseQuery", 1, true) ~= nil, true, "with the client's reason: " .. Said())
    H.same({ w.client.sent, #w.modes, w.box }, { 0, 0, "left from before" }, "the page left alone")
    H.eq(FM.SearchAtAH({ { key = "2318" } }), 1, "then it goes")
    H.eq(w.client.sent, 1, "to the server")
end)

H.test("AH search: gear is asked for by its own key too, the one the AH showed or one of its item level (FRV-762)", function()
    local FM, env, w = Load(BUY)
    w.List(UNTOLD, { { 700, 1 } })
    local LevelOf = env.C_Item.GetDetailedItemLevelInfo
    env.C_Item.GetDetailedItemLevelInfo = function(itemID) return itemID ~= UNTOLD and LevelOf(itemID) or nil end
    local function Keys(search)
        local out = {}
        for i, k in ipairs(search.keys) do out[i] = k.itemID .. ":" .. (k.itemLevel or 0) end
        return table.concat(out, " ")
    end
    FM.SearchAH({ "14684", "2318", "2033" })
    H.eq(Keys(Searches(w)[1]), "14684:0 14684:39 2318:0 2033:0", "its item level's key; none while the client does not tell it")
    w.Settle()
    for _, row in ipairs(env.C_AuctionHouse.GetBrowseResults()) do FM.LearnItemKey(row.itemKey) end -- (as scan/Search.lua reads them)
    FM.SearchAH({ "14684", "2033" })
    H.eq(Keys(Searches(w)[2]), "14684:0 14684:39 2033:0 2033:12", "the key the AH showed")
end)

H.test("AH search: the AH's throttle busy: the name is in the box at once, the query goes out when it is free (FRV-762)", function()
    local FM, _, w = Load(BUY)
    w.List(7281, { { 300, 1 } })
    w.List(7282, { { 400, 1 } })
    H.eq(FM.SearchHeld(), nil, "the marketplace's own searches may go out")
    w.Hold(true)
    H.eq(FM.SearchAH({ "2318" }), 1, "one item searched")
    H.same({ #Queries(w), w.box, FM.AHSearchWaits() }, { 0, "Light Leather", true }, "it waits")
    H.same({ FM.SearchHeld(), FM.SearchBusy("sniper") }, { "answer", true }, "the other searches let it go first")
    w.Run(0.2)
    H.eq(#Queries(w), 0, "still busy")
    w.Hold(false)
    H.eq(#Queries(w), 1, "out as soon as it is free")
    w.Settle()
    H.same({ FM.AHSearchWaits(), Log(FM) }, { false, { "2318 click name rows 3" } }, "answered")
    w.Run(10)
    H.same({ #Queries(w), FM.SearchHeld() }, { 1 }, "nothing more; the others may go")
    -- a throttle that never says it is free
    w.Hold(true)
    FM.SearchAH({ "4234" })
    w.Run(2.9)
    H.eq(#Queries(w), 1, "not yet")
    w.Run(0.4) -- (it looks every 0.2 s)
    H.eq(#Queries(w) == 2 and Queries(w)[2].searchString, "Heavy Leather", "after 3 seconds it goes out all the same")
end)

H.test("AH search: an empty or missing answer: once more, never a third time (FRV-762)", function()
    local FM, _, w = Load(BUY)
    w.o.batch.browse = 0 -- (an answer whose rows the client does not have yet)
    FM.SearchAH({ "2318" })
    w.Settle()
    H.eq(w.fired.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED, 1, "(answered)")
    H.same({ #Queries(w), FM.AHSearchWaits() }, { 1, true }, "no row yet, more to come: it waits")
    w.o.batch.browse = nil
    w.Until(function() return not FM.AHSearchWaits() end, 10)
    H.same(Log(FM), { "2318 click name no answer ", "2318 click name rows 1" }, "they never came: asked again after 3 seconds")
    w.Settle()
    w.List(LEATHER, {})
    FM.SearchAH({ "2318" })
    H.eq(#Queries(w), 3, "a new search")
    w.Until(function() return #Queries(w) > 3 end, 2.5)
    H.eq(#Queries(w), 4, "nothing found: again")
    H.eq(Queries(w)[4].searchString, "Light Leather", "the same query")
    w.Run(10)
    H.same({ #Queries(w), FM.AHSearchWaits() }, { 4, false }, "then nothing is listed")
    H.same({ unpack(Log(FM), 3) }, { "2318 click name empty 0", "2318 click name empty 0" }, "both in the log")
    -- no answer at all, then a dropped one
    w.o.lost.browse = 1
    w.o.silentFree = 0.5 -- (the throttle is free again long before the answer is given up)
    FM.SearchAH({ "4234" })
    w.Run(2.9)
    H.eq(#Queries(w), 5, "it may still come")
    w.Run(0.4)
    H.eq(#Queries(w), 6, "lost: again")
    w.Run(10)
    H.same({ #Queries(w), FM.AHSearchWaits() }, { 6, false }, "and then given up")
    w.o.lost.browse = nil
    w.Hold(true) -- (the client drops a message only on a busy throttle, where a click's goes out after 3 seconds)
    w.nextDrop = true
    FM.SearchAH({ "2318", "4234" })
    w.Until(function() return #Searches(w) > 0 end, 5)
    H.same({ w.client.sent, Log(FM)[7] }, { 6, "2318 click keys dropped " }, "dropped by the throttle")
    w.Hold(false)
    H.same({ #Searches(w), w.client.sent }, { 2, 7 }, "again as soon as it is free")
    w.Settle()
    H.same({ Log(FM)[8], FM.AHSearchWaits() }, { "2318 click keys rows 1", false }, "and answered")
end)

H.test("AH search: another browse search, a newer click or the AH closed ends the one before (FRV-762)", function()
    local FM, env, w = Load(BUY)
    w.List(LEATHER, {})
    w.List(HEAVY, {})
    FM.SearchAH({ "2318" })
    env.C_AuctionHouse.SendBrowseQuery({ searchString = "Wool", sorts = {} }) -- typed into Blizzard's box
    w.Run(8)
    H.eq(w.fired.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED, 2, "(both are answered, without a row)")
    H.same({ #Queries(w), FM.AHSearchWaits() }, { 2, false }, "the list is the player's own search now")
    FM.SearchAH({ "2318" })
    FM.SearchAH({ "4234" })
    w.Until(function() return #Queries(w) == 5 end, 5)
    local names = {}
    for i, query in ipairs(Queries(w)) do names[i] = query.searchString end
    H.same({ unpack(names, 3) }, { "Light Leather", "Heavy Leather", "Heavy Leather" }, "the newer click's is the one asked again")
    w.List(HEAVY, { { 200, 20 } })
    w.Settle()
    H.eq(FM.AHSearchWaits(), false, "(answered)")
    w.nextLost.browse = true
    FM.SearchAH({ "2318" })
    local sent = #Queries(w)
    w.open, FM.ahOpen = false, false
    w.Run(8)
    H.same({ sent, #Queries(w), FM.AHSearchWaits() }, { 6, 6, false }, "away from the AH nothing is sent")
end)
