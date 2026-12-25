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
-- What the server answers and what the calls do to taint is in-game QA.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua", "ui/AHButton.lua" }
local QUALITIES = { 6, 7, 8, 9, 10, 11, 12 } -- Enum.AuctionHouseFilter.PoorQuality to ArtifactQuality
local BUY, ITEM_SELL = { "BrowseResultsFrame" }, { "ItemSellFrame" }

-- The AH as AddOn code sees it: searches, display mode changes and the search box are recorded
local function Load(displayMode, savedSorts)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.R().names = { ["2318"] = "Light Leather", ["4234"] = "Heavy Leather", ["10077"] = "Engraved Pauldrons" }
    local ah = { searches = {}, queries = {}, modes = {}, box = "left from before", ready = true, rows = {}, full = true }
    env.C_AuctionHouse = {
        MakeItemKey = function(itemID, itemLevel)
            return { itemID = itemID, itemLevel = itemLevel or 0, itemSuffix = 0, battlePetSpeciesID = 0 }
        end,
        GetItemKeyInfo = function(itemKey) return { isCommodity = not ah.gear, isEquipment = ah.gear and ah.gear[itemKey.itemID] or false } end,
        IsThrottledMessageSystemReady = function() return ah.ready end,
        GetBrowseResults = function() return ah.rows end,
        HasFullBrowseResults = function() return ah.full end,
        SearchForItemKeys = function(itemKeys, sorts)
            if ah.fail then error("throttled") end
            ah.searches[#ah.searches + 1] = { keys = itemKeys, sorts = sorts }
        end,
        SendBrowseQuery = function(query)
            if ah.fail then error("throttled") end
            ah.queries[#ah.queries + 1] = query
        end,
    }
    env.Enum = { AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4 } }
    env.AuctionHouseSearchContext = { BrowseAll = 1, AllAuctions = 18 }
    env.g_auctionHouseSortsBySearchContext = savedSorts
    env.AuctionHouseFrameDisplayMode = { Buy = BUY, ItemSell = ITEM_SELL }
    env.AuctionHouseFrame = {
        displayMode = displayMode,
        GetDisplayMode = function(self) return self.displayMode end,
        SetDisplayMode = function(self, mode)
            ah.modes[#ah.modes + 1] = mode
            self.displayMode = mode
            ah.box = "" -- the search bar showing empties its box
        end,
        SetSearchText = function(self, text)
            if self.displayMode ~= BUY then return false end
            ah.box = text
            return true
        end,
    }
    FM.ahOpen = true
    local ticks = {}
    env.C_Timer.NewTicker = function(_, fn)
        local t = { fn = fn }
        function t:Cancel() self.fn = nil end
        ticks[#ticks + 1] = t
        return t
    end
    -- seconds later: the tickers that still run, once
    function ah.Later(seconds)
        env.clock = env.clock + seconds
        for i = 1, #ticks do
            if ticks[i].fn then ticks[i].fn() end
        end
    end
    -- the answer of the AH: these rows (count), all of them unless part
    function ah.Answer(count, part)
        ah.rows, ah.full = {}, not part
        for i = 1, count do ah.rows[i] = { itemKey = { itemID = i } } end
        env.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    end
    return FM, env, ah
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
    local FM, _, ah = Load(BUY, { [1] = { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = true } } })
    H.eq(FM.SearchAH({ { key = "2318" } }), 1, "one item searched")
    H.same(ah.queries, { { searchString = "Light Leather", sorts = { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = true } },
        minLevel = 0, maxLevel = 0, filters = QUALITIES } },
        "one browse query of the name with the Buy list's saved sorts, every quality and no level range, as Enter sends it")
    H.same({ ah.box, #ah.modes, #ah.searches }, { "Light Leather", 0, 0 }, "in the box; on the Buy list the page is left alone")
    -- a row's own name of its variant
    FM.SearchAH({ { key = "10077", name = "Engraved Pauldrons of Power" } })
    H.same({ ah.queries[2].searchString, ah.box }, { "Engraved Pauldrons of Power", "Engraved Pauldrons of Power" }, "the variant's name")
    H.eq(FM.SearchAH({ "4234" }), 1, "an entry that is the item key alone")
    H.eq(table.remove(ah.queries).searchString, "Heavy Leather", "its name")
    FM.SearchAH({ { key = "10077", name = "" } })
    H.eq(ah.queries[3].searchString, "Engraved Pauldrons", "an empty name is none")
end)

H.test("AH search: without saved sorts, price then name, as Blizzard's browse does by default", function()
    local FM, _, ah = Load(BUY, nil)
    FM.SearchAH({ { key = "2318" } })
    H.same(ah.queries[1].sorts, { { sortOrder = 0, reverseSort = false }, { sortOrder = 1, reverseSort = false } }, "price, name")
end)

H.test("AH search: another page of the AH shows the Buy list first, then the box is filled", function()
    local FM, _, ah = Load(ITEM_SELL)
    FM.SearchAH({ { key = "2318" } })
    H.same({ #ah.modes, ah.modes[1] == BUY, ah.box }, { 1, true, "Light Leather" }, "the Buy list, the name in its box")
end)

H.test("AH search: several items, and one without a known name: one search by item ID, the box empty", function()
    local FM, _, ah = Load(BUY)
    H.eq(FM.SearchAH({ "2318", { key = "4234" }, { key = "2318" }, "x" }), 2, "two items")
    H.eq(#ah.searches, 1, "one call")
    H.same(IDs(ah.searches[1].keys), { 2318, 4234 }, "item keys of the bare item IDs, each once")
    H.same({ #ah.queries, ah.box }, { 0, "" }, "no name in the box")
    ah.box = "left from before"
    H.eq(FM.SearchAH({ { key = "999999" } }), 1, "a name not known yet")
    H.same({ IDs(ah.searches[2].keys), ah.box }, { { 999999 }, "" }, "by its item ID")
end)

H.test("AH search: nothing to search sends nothing; the AH closed or a failed call: the chat says why", function()
    local FM, env, ah = Load(ITEM_SELL)
    local function Said() return env.printed[#env.printed] or "" end
    H.eq(FM.SearchAH({}), 0, "no items: 0")
    FM.ahOpen = false
    H.eq(FM.SearchAtAH({ { key = "2318" } }), nil, "the AH closed")
    H.eq(Said():find("Open the Auction House to search it.", 1, true) ~= nil, true, Said())
    FM.ahOpen = true
    ah.fail = true
    H.eq(FM.SearchAtAH({ { key = "2318" } }), nil, "a failed call")
    H.eq(Said():find("Failed to search the AH", 1, true) ~= nil and Said():find("throttled", 1, true) ~= nil, true, Said())
    H.same({ #ah.queries, #ah.modes, ah.box }, { 0, 0, "left from before" }, "the page left alone")
    ah.fail = false
    H.eq(FM.SearchAtAH({ { key = "2318" } }), 1, "then it goes")
end)

H.test("AH search: gear is asked for by its own key too, the one the AH showed or one of its item level (FRV-762)", function()
    local FM, env, ah = Load(BUY)
    ah.gear = { [14684] = true, [2033] = true }
    env.C_Item = env.C_Item or {}
    env.C_Item.GetDetailedItemLevelInfo = function(itemID) return itemID == 14684 and 39 or nil end
    local function Keys(search)
        local out = {}
        for i, k in ipairs(search.keys) do out[i] = k.itemID .. ":" .. (k.itemLevel or 0) end
        return table.concat(out, " ")
    end
    FM.SearchAH({ "14684", "2318", "2033" })
    H.eq(Keys(ah.searches[1]), "14684:0 14684:39 2318:0 2033:0", "its item level's key; none while the client does not tell it")
    FM.LearnItemKey({ itemID = 2033, itemLevel = 12, itemSuffix = 0, battlePetSpeciesID = 0 })
    FM.SearchAH({ "14684", "2033" })
    H.eq(Keys(ah.searches[2]), "14684:0 14684:39 2033:0 2033:12", "the key the AH showed")
end)

H.test("AH search: the AH's throttle busy: the name is in the box at once, the query goes out when it is free (FRV-762)", function()
    local FM, env, ah = Load(BUY)
    env.InCombatLockdown = function() return false end
    env.C_AuctionHouse.SendSearchQuery = function() end
    env.clock = env.clock + 10 -- (a search went out long ago)
    H.eq(FM.SearchHeld(), nil, "the marketplace's own searches may go out")
    ah.ready = false
    H.eq(FM.SearchAH({ "2318" }), 1, "one item searched")
    H.same({ #ah.queries, ah.box, FM.AHSearchWaits() }, { 0, "Light Leather", true }, "it waits")
    H.same({ FM.SearchHeld(), FM.SearchBusy("sniper") }, { "answer", true }, "the other searches let it go first")
    ah.Later(0.2)
    H.eq(#ah.queries, 0, "still busy")
    ah.ready = true
    env.FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    H.eq(#ah.queries, 1, "out as soon as it is free")
    ah.Answer(3)
    H.same({ FM.AHSearchWaits(), Log(FM) }, { false, { "2318 click name rows 3" } }, "answered")
    ah.Later(10)
    H.same({ #ah.queries, FM.SearchHeld() }, { 1 }, "nothing more; the others may go")
    -- a throttle that never says it is free
    ah.ready = false
    FM.SearchAH({ "4234" })
    ah.Later(2.9)
    H.eq(#ah.queries, 1, "not yet")
    ah.Later(0.2)
    H.eq(ah.queries[2].searchString, "Heavy Leather", "after 3 seconds it goes out all the same")
end)

H.test("AH search: an empty or missing answer: once more, never a third time (FRV-762)", function()
    local FM, env, ah = Load(BUY)
    FM.SearchAH({ "2318" })
    ah.Answer(0, true)
    H.eq(#ah.queries, 1, "no row yet, more to come: it waits")
    ah.Answer(0)
    H.same({ #ah.queries, ah.queries[2].searchString }, { 2, "Light Leather" }, "nothing found: the same query again")
    ah.Answer(0)
    H.same({ #ah.queries, FM.AHSearchWaits() }, { 2, false }, "then nothing is listed")
    H.same(Log(FM), { "2318 click name empty 0", "2318 click name empty 0" }, "both in the log")
    -- no answer at all, then a dropped one
    FM.SearchAH({ "4234" })
    ah.Later(2.9)
    H.eq(#ah.queries, 3, "it may still come")
    ah.Later(0.2)
    H.eq(#ah.queries, 4, "lost: again")
    ah.Later(3)
    ah.Later(3)
    H.same({ #ah.queries, FM.AHSearchWaits() }, { 4, false }, "and then given up")
    FM.SearchAH({ "2318", "4234" })
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    ah.Later(0.2)
    H.same({ #ah.searches, Log(FM)[5] }, { 2, "2318 click keys dropped " }, "dropped by the throttle: again at once")
end)

H.test("AH search: another browse search, a newer click or the AH closed ends the one before (FRV-762)", function()
    local FM, env, ah = Load(BUY)
    FM.SearchAH({ "2318" })
    env.C_AuctionHouse.SendBrowseQuery({ searchString = "Wool", sorts = {} }) -- typed into Blizzard's box
    ah.Answer(0)
    ah.Later(5)
    H.same({ #ah.queries, FM.AHSearchWaits() }, { 2, false }, "the list is the player's own search now")
    FM.SearchAH({ "2318" })
    FM.SearchAH({ "4234" })
    ah.Answer(0)
    H.eq(ah.queries[#ah.queries].searchString, "Heavy Leather", "the newer click's is the one asked again")
    ah.Answer(2)
    FM.SearchAH({ "2318" })
    local sent = #ah.queries
    FM.ahOpen = false
    ah.Later(5)
    H.same({ #ah.queries, FM.AHSearchWaits() }, { sent, false }, "away from the AH nothing is sent")
end)
