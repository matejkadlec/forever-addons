-- ForeverMarket ui/AHButton.lua: the search in Blizzard's own Auction House window, where a click on a row goes while the
-- Buy tab is hidden (FRV-738; every click's until FRV-503). Rules of FM.SearchAH(entries), an entry an item key or
-- { key, name }:
--   * one item: C_AuctionHouse.SendBrowseQuery of its name, the row's own of its variant first, without any filter
--   * several items, or one whose name is not known: one C_AuctionHouse.SearchForItemKeys with one item key of the bare
--     item ID per item (each once)
--   * the sorts of Blizzard's Buy list (its saved browse sorts, else price, then name)
--   * Blizzard's Buy list shows (AuctionHouseFrame:SetDisplayMode, only from another page), then its search box holds the
--     name; empty for several
-- FM.SearchAtAH says in the chat why nothing was searched.
-- What the server answers and what the calls do to taint is in-game QA.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "ui/AHButton.lua" }
local BUY, ITEM_SELL = { "BrowseResultsFrame" }, { "ItemSellFrame" }

-- The AH as AddOn code sees it: searches, display mode changes and the search box are recorded
local function Load(displayMode, savedSorts)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.R().names = { ["2318"] = "Light Leather", ["4234"] = "Heavy Leather", ["10077"] = "Engraved Pauldrons" }
    local ah = { searches = {}, queries = {}, modes = {}, box = "left from before" }
    env.C_AuctionHouse = {
        MakeItemKey = function(itemID) return { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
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
    return FM, env, ah
end

local function IDs(itemKeys)
    local out = {}
    for i, k in ipairs(itemKeys) do out[i] = k.itemID end
    return out
end

H.test("AH search: one item by its name, Blizzard's browse sorts, no filter, the name in its search box", function()
    local FM, _, ah = Load(BUY, { [1] = { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = true } } })
    H.eq(FM.SearchAH({ { key = "2318" } }), 1, "one item searched")
    H.same(ah.queries, { { searchString = "Light Leather", sorts = { { sortOrder = 1, reverseSort = false }, { sortOrder = 0, reverseSort = true } } } },
        "one browse query of the name with the Buy list's saved sorts")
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
