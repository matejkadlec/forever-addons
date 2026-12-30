-- ForeverFreeMarket trade/Buy.lua and ui/buy/: the Buy tab (FRV-97).
-- Rules:
--   * Plan: one group per pick of the plan (not the picks out of its scope), its AH purchases with what is still to buy
--     (FM.PickBuysLeft: bought units go to the plan's picks in their order) and the plan's max price as Up to; a
--     material two picks share is in both groups, each with its own units
--   * Flips: the Flip tab's AH flips as it lists them, their units and the price they buy up to; Vendor flips and
--     ignored items are none of them
--   * Favorites and Watchlist: no number; a watch's "Drops to" price is Up to
--   * Search: the items whose name holds the text, any case, sorted by name, then what the browse query of that text
--     found; a browse answer after another query of anyone else is not ours
--   * a search with a category, levels or filters (FRV-732): its query as Blizzard builds it, the AH's answer alone, the
--     next batch only once the one before came; Recent keeps them, reads as one line, takes the texts of before
--   * the history: the newest text first, the same text in another case once, at most 30
--   * the bar: its units take the cheapest listings of others up to its price and your gold; what is short is said
--   * Selection keeps the units and price sent with an item, two "of the ..." variants of one item are two rows; what you
--     just bought from it leaves its Need, and a flip's units until the item's next answer (FRV-496)
--   * a pick's Selection shows what the Plan list shows, whoever bought the units, while the plan has the pick (FRV-897)
--   * after a blocked purchase the item opens on Blizzard's own Buy page by one search of its item ID (FRV-496)
--   * the queue: the selected row first, then the list's order, none checked live within a minute (Refresh: the
--     selected one at once; the selected one again after 40 s, FRV-496); the tab keeps two of its own requests in the search queue while it shows at the AH and
--     takes them out when it hides
--   * "Only what is left to buy" hides the rows whose Need is 0; a group keeps its rows together under its heading
--   * the row tooltip holds what no column shows (FRV-551): the listings of others, yours, the units at or under Up to,
--     where the prices are from; no Need, Up to or Listed line
-- The AH is the shared test AH (lib/test_ah.lua). Whether the client takes the browse query and the searches is the in-game
-- test's job.

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/ItemList.lua", "scan/Diff.lua",
    "scan/Auctionator.lua", "scan/Search.lua", "scan/SearchQueue.lua", "trade/sources/", "trade/Places.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Watch.lua", "trade/Buy.lua", "trade/BuyAll.lua",
    "trade/BuyLists.lua", "trade/Purchase.lua", "ui/Filters.lua", "ui/buy/" }

local NAMES = { ["2318"] = "Light Leather", ["2319"] = "Medium Leather", ["4234"] = "Heavy Leather",
    ["2589"] = "Linen Cloth", ["2592"] = "Wool Cloth", ["818"] = "Tigerseye", ["5500"] = "Iridescent Pearl",
    ["2488"] = "Gladius" }

-- what the test AH sells besides its own goods
local ITEMS = AH.Goods({ [2319] = "Medium Leather", [4234] = "Heavy Leather", [4304] = "Thick Leather", [2592] = "Wool Cloth" })

local function Load()
    local w = AH.With(FILES, { items = ITEMS, frame = 0.1 })
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    w.t0 = env.clock
    local r = FM.R()
    r.names = r.names or {}
    for key, name in pairs(NAMES) do r.names[key] = name end
    FM.GetName = function(key) return NAMES[key] or key end
    return FM, env, w
end

-- The next browse answer is there and the next message may go
local function BrowseAnswer(w, event)
    event = event or "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"
    local before = w.fired[event] or 0
    H.eq(w.Until(function() return (w.fired[event] or 0) > before end, 10), true, "(" .. event .. " comes)")
    w.Settle()
end

local function Keys(group)
    local out = {}
    for i, item in ipairs(group.items) do
        out[i] = item.key .. "=" .. tostring(item.need) .. "@" .. tostring(item.upTo)
    end
    return table.concat(out, " ")
end

H.test("Plan: a group per pick with what is still to buy and the max price; a shared material in both", function()
    local FM = Load()
    local planAt = 5000
    -- two picks of one plan share Light Leather: 4 for the first, 6 for the second; 5 bought since the plan
    local p1 = { key = "2319", planAt = planAt, buys = { { key = "2318", ah = 4, top = 120 }, { key = "2589", ah = 10, top = 30 } },
        purchases = { { key = "2318", ah = 4 }, { key = "2589", ah = 10 } } }
    local p2 = { key = "4234", planAt = planAt, buys = { { key = "2318", ah = 6, top = 140 } }, purchases = { { key = "2318", ah = 6 } } }
    local out = { key = "818", extra = true, planAt = planAt, buys = { { key = "2592", ah = 3, top = 50 } } }
    local hidden = { key = "5500", hiddenNow = true, planAt = planAt, buys = { { key = "2592", ah = 3, top = 50 } } }
    FM.trade = { picks = { p1, p2, out, hidden } }
    FM.BoughtSince = function(key, since) return (key == "2318" and since == planAt) and 5 or 0 end
    local groups = FM.BuyGroups("plan")
    H.eq(#groups, 2, "the picks of the plan, not the ones out of its scope or hidden")
    H.same({ groups[1].id, groups[1].title, groups[2].title }, { "pick:2319", "Pick 1: Medium Leather", "Pick 2: Heavy Leather" },
        "each titled by its place and its item")
    H.eq(Keys(groups[1]), "2318=0@120 2589=10@30", "the first pick's leather is bought, its linen still to buy")
    H.eq(Keys(groups[2]), "2318=5@140", "the second pick has 5 left of 6: the 5 bought went to the first pick's 4 first")
    -- a material listed twice in one pick is one row, its units summed, the higher price
    p1.buys[3] = { key = "2589", ah = 2, top = 40 }
    H.eq(Keys(FM.BuyGroups("plan")[1]), "2318=0@120 2589=12@40", "summed in its pick")
    FM.trade = nil
    H.same(FM.BuyGroups("plan"), {}, "no plan: no group")
end)

H.test("Flips: the Flip tab's AH flips with their units and price, no vendor flip, no ignored item", function()
    local FM = Load()
    FM.TableTabRows = function(id)
        H.eq(id, "flips", "the Flip tab's rows")
        return { { key = "2318", kind = "under", units = 20, top = 90 }, { key = "2589", kind = "vendor", units = 5, top = 10 },
            { key = "4234", kind = "dip", units = 3, top = 400 }, { key = "2592", kind = "buyout", units = 7, top = 60 } }
    end
    FM.GetSettings().excluded = { ["2592"] = true }
    local groups = FM.BuyGroups("flips")
    H.eq(#groups, 1, "one group")
    H.eq(Keys(groups[1]), "2318=20@90 4234=3@400", "the AH flips in the tab's order, vendor and ignored left out")
    -- without the table (its file not loaded): the pass's AH flips
    FM.TableTabRows = nil
    FM.trade = { flips = { { key = "2319", kind = "under", units = 2, top = 70 } } }
    H.eq(Keys(FM.BuyGroups("flips")[1]), "2319=2@70", "the pass's flips")
end)

H.test("Favorites and Watchlist: no number, a watch's Drops to as Up to, sorted by name", function()
    local FM = Load()
    local s = FM.GetSettings()
    s.favorites = { ["4234"] = true, ["2318"] = true, ["2592"] = true }
    s.excluded = { ["2592"] = true }
    FM.R().watchlist = { ["2318"] = { d = 85 }, ["818"] = { c = 10 } }
    H.eq(Keys(FM.BuyGroups("favs")[1]), "4234=nil@nil 2318=nil@85", "Heavy before Light, an ignored favorite left out")
    H.eq(Keys(FM.BuyGroups("watch")[1]), "2318=nil@85 818=nil@nil", "every watch, a Changes by one without a price")
end)

H.test("Selection: a row's shopping list, a pick's with its units; the same item once", function()
    local FM = Load()
    H.same(FM.BuyGroups("selection"), {}, "nothing sent yet")
    FM.R().watchlist = { ["2592"] = { d = 55 } }
    H.eq(FM.BuySetSelection("Gladius", { "2318", { key = "2592", name = "Wool Cloth" }, "2318" }), 2, "two items")
    local g = FM.BuyGroups("selection")[1]
    H.same({ g.id, g.title }, { "selection", "Gladius" }, "titled after the row")
    H.eq(Keys(g), "2318=nil@nil 2592=nil@55", "no number without a pick; a watch's price")
    local pick = { key = "2319", buys = { { key = "2318", ah = 6, top = 120 } } }
    FM.BuySetSelection("Medium Leather", { "2318", "2589" }, pick)
    H.eq(Keys(FM.BuyGroups("selection")[1]), "2318=6@120 2589=nil@nil", "a pick's units and max price")
end)

H.test("Selection: units and price sent with an item, a variant a row of its own; a purchase leaves its Need (FRV-496)", function()
    local FM, env, w = Load()
    FM.BuySetSelection("Set", { { key = "2488", bonus = "b1", name = "Gladius of Power", need = 1, price = 900 },
        { key = "2488", bonus = "b2", name = "Gladius of the Bear", need = 1 }, { key = "2488", bonus = "b1", need = 1 }, { key = "2318", need = 8, upTo = 90 } })
    local items = FM.BuyGroups("selection")[1].items
    H.eq(Keys(FM.BuyGroups("selection")[1]), "2488=2@nil 2488=1@nil 2318=8@90", "the same variant twice: two of it")
    H.same({ items[1].name, items[1].price, items[3].name }, { "Gladius of Power", 900, nil }, "a variant with its name and price")
    FM.BuyBought("2488", 1, "b1", "selection")
    FM.BuyBought("2318", 5, nil, "selection")
    H.eq(Keys(FM.BuyGroups("selection")[1]), "2488=1@nil 2488=1@nil 2318=3@90", "only that variant, that item")
    FM.BuyBought("2318", 2, nil, "pick:4234")
    FM.BuyBought("2318", 1, nil, "flips")
    H.eq(FM.BuyGroups("selection")[1].items[3].need, 3, "bought from another list: not for this one (FRV-897)")
    FM.BuyBought("2318", 5, nil, "selection")
    H.eq(FM.BuyGroups("selection")[1].items[3].need, 0, "never under 0")
    -- a flip's units until the item's next answer, whose flip counts what is left itself
    FM.TableTabRows = function() return { { key = "2318", kind = "under", units = 20, top = 90 } } end
    FM.live["2318"] = { t = 1, sent = env.clock }
    H.eq(Keys(FM.BuyGroups("flips")[1]), "2318=20@90", "an answer after those purchases: the flip as it is")
    w.Run(1)
    FM.BuyBought("2318", 5)
    FM.BuyBought("2318", 2)
    H.eq(Keys(FM.BuyGroups("flips")[1]), "2318=13@90", "7 bought")
    FM.live["2318"] = { t = 2, sent = env.clock - 1 }
    H.eq(Keys(FM.BuyGroups("flips")[1]), "2318=13@90", "an answer asked for before them (FRV-1040)")
    FM.live["2318"] = { t = 2, sent = env.clock }
    H.eq(Keys(FM.BuyGroups("flips")[1]), "2318=20@90", "the next answer")
end)

H.test("Selection of a pick: what the pick still buys, whoever bought the rest; its own purchase counts once (FRV-897)", function()
    local FM = Load()
    local function Craft(planAt, leather, top)
        return { key = "2319", kind = "craft", extra = true, planAt = planAt, buys = { { key = "2318", ah = leather, top = top }, { key = "2589", ah = 10, top = 30 } },
            purchases = { { key = "2318", ah = leather }, { key = "2589", ah = 10 } } }
    end
    local function Selected() return Keys(FM.BuyGroups("selection")[1]) end
    local bought = {}
    FM.BoughtSince = function(key) return bought[key] or 0 end
    local pick = Craft(5000, 51, 120)
    -- a flip of the pick's item stands before it in the plan: another pick
    local flip = { key = "2319", kind = "flip", buys = { { key = "2319", ah = 7, top = 400 } } }
    FM.trade = { picks = { flip, pick } }
    -- (the pattern on the AH is none of its purchases: no number)
    FM.BuySetSelection("Medium Leather", { "2318", "2589", "5500" }, pick)
    H.eq(Selected(), "2318=51@120 2589=10@30 5500=nil@nil", "as sent")
    bought["2318"] = 4 -- the sniper's, or Blizzard's buy window: the purchase log alone knows of it
    H.eq(Selected(), "2318=47@120 2589=10@30 5500=nil@nil", "4 fewer to buy")
    -- the tab's own purchase from the list: in the log before the tab is told
    bought["2318"] = 7
    FM.BuyBought("2318", 3, nil, "selection")
    H.eq(Selected(), "2318=44@120 2589=10@30 5500=nil@nil", "3 more, once")
    -- a new plan's pick of the item: its numbers; what it buys none of any more is bought
    FM.trade = { picks = { flip, { key = "2319", kind = "wait", planAt = 6000, buys = { { key = "2318", ah = 60, top = 110 } },
        purchases = { { key = "2318", ah = 60 } } } } }
    bought = {}
    H.eq(Selected(), "2318=60@110 2589=0@30 5500=nil@nil", "as the new plan has it")
    -- the plan has no pick of it any more: the last numbers, lowered by what is bought from the list
    FM.trade = { picks = { flip } }
    FM.BuyBought("2318", 5, nil, "plan")
    H.eq(Selected(), "2318=60@110 2589=0@30 5500=nil@nil", "kept")
    FM.BuyBought("2318", 5, nil, "selection")
    H.eq(Selected(), "2318=55@110 2589=0@30 5500=nil@nil", "5 bought from it")
    -- the flip itself, sent with its number; a material listed twice, one of it bought over its number
    FM.BuySetSelection("Medium Leather", { { key = "2319", need = 7, upTo = 400 } }, flip)
    H.eq(Selected(), "2319=7@400", "the flip's units, not the craft's")
    FM.trade = nil
    FM.PickBuysLeft = function() return { { key = "2318", ah = -3, top = 90 }, { key = "2318", ah = 5, top = 95 } } end
    FM.BuySetSelection("Medium Leather", { "2318" }, pick)
    H.eq(Selected(), "2318=5@95", "never under 0 per purchase, as on Plan")
end)

H.test("after a blocked purchase: one search of the item ID for Blizzard's own Buy page (FRV-496)", function()
    local FM, _, w = Load()
    local function Sent()
        local sent = {}
        for i, call in ipairs(w.Calls("SearchForItemKeys")) do sent[i] = { call.args[2][1].itemID, #call.args[2], call.args[3][1].sortOrder } end
        return sent
    end
    H.eq(FM.BuyOpenInAH("2318"), false, "not away from the AH")
    FM.ahOpen = true
    H.same({ FM.BuyOpenInAH("2318"), Sent() }, { true, { { 2318, 1, 0 } } }, "by price")
end)

H.test("Search: names that hold the text in any case, by name; the browse query's finds after them", function()
    local FM, env, w = Load()
    H.same(FM.BuyNameSearch("  "), {}, "an empty text finds nothing")
    H.eq(table.concat(FM.BuyNameSearch("LEATHER"), " "), "4234 2318 2319", "Heavy, Light, Medium")
    H.eq(table.concat(FM.BuyNameSearch("cloth"), " "), "2589 2592", "Linen, Wool")
    -- the browse query at the AH
    FM.ahOpen = true
    w.List(4304, { { 900, 40 } })
    w.List(2318, { { 50, 300 } })
    w.List(2592, { { 10, 5 } })
    H.same({ FM.BuyBrowse(" Leather ") }, { true }, "it goes out")
    local sent = w.Calls("SendBrowseQuery")[1].args[2]
    H.same({ sent.searchString, sent.sorts[1].sortOrder, sent.sorts[2].sortOrder }, { "Leather", 0, 1 },
        "the text, by price then name")
    H.same({ sent.minLevel, sent.maxLevel, sent.filters }, { 0, 0, { 6, 7, 8, 9, 10, 11, 12 } },
        "no level range, every quality, as Blizzard's search box sends it (FRV-762)")
    BrowseAnswer(w)
    H.same({ (FM.BuyBrowseOf("4304")), (FM.BuyBrowseOf("2318")) }, { { qty = 40, min = 900 }, { qty = 300, min = 50 } }, "its rows are read")
    -- one item at two item levels (rows by hand: the test AH has one level per item)
    local added = FM.BuyBrowseRows({ { itemKey = { itemID = 4304 }, minPrice = 900, totalQuantity = 40 },
        { itemKey = { itemID = 4304, itemSuffix = 0 }, minPrice = 800, totalQuantity = 2 },
        { itemKey = { itemID = 2318 }, minPrice = 50, totalQuantity = 300 } }, true)
    H.eq(added, 2, "two items")
    H.same(FM.BuyBrowseOf("4304"), { qty = 42, min = 800 }, "every row of an item ID: its cheapest, all its units")
    NAMES["4304"] = "Thick Leather"
    local g = FM.BuyGroups("search", "leather")[1]
    H.eq(Keys(g), "4234=nil@nil 2318=nil@nil 2319=nil@nil 4304=nil@nil", "the known names first, then the AH's find")
    H.same(FM.BuyGroups("search", "cloth")[1].items[3], nil, "another text: not this answer's")
    -- someone else's browse query (Blizzard's search bar): its answer is not ours
    w.Fire("AUCTION_HOUSE_SHOW")
    env.C_AuctionHouse.SendBrowseQuery({ searchString = "Wool" })
    BrowseAnswer(w)
    local rows = env.C_AuctionHouse.GetBrowseResults()
    H.same({ #rows, rows[1].itemKey.itemID, FM.BuyBrowseOf("2592"), FM.BuyBrowseRows(rows, true) }, { 1, 2592, nil, 0 }, "ignored")
    FM.ahOpen = false
    H.same({ FM.BuyBrowse("Leather") }, { false, "the AH is closed" }, "not while the AH is closed")
    NAMES["4304"] = nil
end)

H.test("the history: newest first, a text in another case once, at most 30", function()
    local FM = Load()
    H.eq(FM.BuyRemember("  "), false, "an empty text is not kept")
    FM.BuyRemember("leather")
    FM.BuyRemember("Linen")
    FM.BuyRemember("Leather ")
    H.eq(table.concat(FM.BuyHistory(), ","), "Leather,Linen", "the newest first, the older spelling gone")
    for i = 1, 40 do FM.BuyRemember("text " .. i) end
    local list = FM.BuyHistory()
    H.same({ #list, list[1], list[30] }, { 30, "text 40", "text 11" }, "30 kept")
    H.eq(FM.GetSettings().buyHistory, list, "saved for the account")
end)

-- Blizzard's categories as its file makes them: names, filters, subcategories, an implicit filter, the WoW Token's flag
local PLATE = { { classID = 4, subClassID = 4, inventoryType = 1 }, { classID = 4, subClassID = 4, inventoryType = 5 } }
local function Categories()
    return {
        { name = "Weapons", filters = { { classID = 2 } } },
        { name = "Armor", filters = { { classID = 4 } }, subCategories = {
            { name = "Plate", filters = PLATE, subCategories = { { name = "Head", filters = { PLATE[1] } } } },
            { name = "Old", filters = { { classID = 4, subClassID = 9 } }, implicitFilter = 4 } } },
        { name = "WoW Token", flags = { WOW_TOKEN_FLAG = true } },
    }
end

H.test("Search: the query of a category, levels and filters, as Blizzard's browse query (FRV-732)", function()
    local FM, env = Load()
    env.AuctionCategories = Categories()
    local function Query(text, filter) return FM.BuyQuery(text, filter, {}) end
    local all = { 6, 7, 8, 9, 10, 11, 12 }
    local q = Query("", { path = { "Armor", "Plate" } })
    H.same(q, { searchString = "", sorts = {}, minLevel = 0, maxLevel = 0, filters = all, itemClassFilters = PLATE }, "a category alone")
    H.eq(q.itemClassFilters ~= PLATE and q.itemClassFilters[1] ~= PLATE[1], true, "a copy: Blizzard's table is never handed on")
    H.same(Query("", { path = { "Armor", "Plate", "Head" } }).itemClassFilters, { PLATE[1] }, "its last level")
    H.same(Query("silver", { path = { "Armor", "Old" }, usable = true }).filters, { 2, 6, 7, 8, 9, 10, 11, 12, 4 },
        "Usable only, the qualities, the category's implicit filter last")
    q = Query("silver", { min = 30, max = 20, off = { [0] = true, [4] = true } })
    H.same({ q.minLevel, q.maxLevel, q.filters, q.itemClassFilters == nil }, { 20, 30, { 7, 8, 9 }, true },
        "a range the wrong way round, no Poor, no Epic nor better; no category")
    q = Query("silver", { min = 30 })
    H.same({ q.minLevel, q.maxLevel }, { 30, 0 }, "from 30 on")
    H.same({ Query("", {}) }, { nil, "type a name or choose a category" }, "nothing to ask for")
    H.same({ Query("", { min = 20 }) }, { nil, "type a name or choose a category" }, "a level alone is no search")
    H.same({ Query("a", { off = { [0] = true, true, true, true, true } }) }, { nil, "no quality is checked in Filter" }, "no quality")
    H.same({ Query("", { path = { "Armor", "Cloth" } }) }, { nil, "it has no category Armor > Cloth now" }, "a category that is gone")
    env.AuctionCategories = nil
    H.same({ FM.BuyCategories(), Query("", { path = { "Armor" } }) }, { {}, nil, "it has no category Armor now" }, "the AH not loaded")
    env.AuctionCategories = Categories()
    local names = {}
    for i, category in ipairs(FM.BuyCategories()) do names[i] = category.name end
    H.same(names, { "Weapons", "Armor" }, "without the WoW Token")
    H.same(env.AuctionCategories, Categories(), "and nothing written into them")
end)

H.test("Search: a narrowed one lists the AH's answer alone, more of it as it is asked for (FRV-732)", function()
    local FM, env, w = Load()
    env.AuctionCategories = Categories()
    w.o.batch.browse = 2 -- (an answer comes in parts of two rows, the cheapest item first)
    w.List(4234, { { 40, 1 } })
    w.List(2318, { { 50, 2 } })
    w.List(2589, { { 60, 5 } })
    FM.ahOpen = true
    w.Fire("AUCTION_HOUSE_SHOW")
    local function Asked() return #w.Calls("RequestMoreBrowseResults") end
    FM.BuySetFilter({ path = { "Armor", "Plate" } })
    H.same(FM.BuyGroups("search", "leather"), {}, "the names known tell no category: nothing before the answer")
    H.eq(FM.BuyBrowseState(""), nil, "nothing asked")
    H.same({ FM.BuyBrowse("") }, { true }, "asked without a text")
    H.same({ FM.BuyBrowseState(""), FM.BuyBrowseMore(), Asked() }, { "asked", false, 0 }, "no more before its first rows")
    BrowseAnswer(w)
    H.eq(Keys(FM.BuyGroups("search", "")[1]), "4234=nil@nil 2318=nil@nil", "the AH's, in its order")
    H.same(FM.BuyGroups("search", "x"), {}, "another text is another search")
    w.nextLost.browse = true
    H.same({ FM.BuyBrowseState(""), FM.BuyBrowseMore(), FM.BuyBrowseMore(), Asked() }, { "more", true, false, 1 }, "one batch at a time")
    w.Run(6)
    H.same({ FM.BuyBrowseMore(), Asked() }, { true, 2 }, "one that never came is asked for again")
    BrowseAnswer(w, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    H.eq(Keys(FM.BuyGroups("search", "")[1]), "4234=nil@nil 2318=nil@nil 2589=nil@nil", "added to the rows")
    H.same({ FM.BuyBrowseState(""), FM.BuyBrowseMore(), Asked() }, { "all", false, 2 }, "all of it came: no more")
    -- another browse query took its place: no more rows of ours can come
    FM.BuyBrowse("")
    BrowseAnswer(w)
    H.eq(FM.BuyBrowseState(""), "more", "(it is longer than what came)")
    env.C_AuctionHouse.SendBrowseQuery({ searchString = "Wool" })
    BrowseAnswer(w)
    H.same({ FM.BuyBrowseState(""), FM.BuyBrowseMore(), Asked() }, { nil, false, 2 }, "its rest is gone")
    H.eq(#FM.BuyGroups("search", "")[1].items, 2, "its rows stay")
end)

H.test("Recent: a search keeps its category and filters, reads as one line, stands once; texts of before stay (FRV-732)", function()
    local FM = Load()
    FM.GetSettings().buyHistory = { "leather", 5, { text = "silver", path = { "Armor", "Plate" } } }
    H.eq(FM.BuySearchText(FM.BuyHistory()[3]), "Armor > Plate: silver", "a category and a text")
    FM.BuyRemember("Silver", { path = { "Armor", "Plate" } })
    FM.BuyRemember("", { path = { "Armor" }, min = 20, max = 30, usable = true, off = { [0] = true } })
    FM.BuyRemember("silver", {})
    FM.BuyRemember("wool", { min = 40 })
    FM.BuyRemember("wool", { max = 40 })
    H.eq(FM.BuyRemember("", { min = 20 }), false, "no text and no category: no search")
    local texts = {}
    for i, search in ipairs(FM.BuyHistory()) do texts[i] = FM.BuySearchText(search) end
    H.eq(table.concat(texts, " | "), "wool (up to level 40) | wool (level 40 and up) | silver"
        .. " | Armor (level 20 to 30, usable only, no Poor) | Armor > Plate: Silver | leather", "newest first, each once")
    local saved = FM.BuyHistory()[4]
    FM.BuySetFilter(saved)
    H.same(FM.BuyFilter(), { path = { "Armor" }, min = 20, max = 30, usable = true, off = { [0] = true } }, "picked: its filter again")
    FM.BuyFilter().path[1] = "Weapons"
    H.eq(saved.path[1], "Armor", "a copy: the saved search stays")
    FM.BuySetFilter("leather")
    H.eq(FM.BuyNarrow(FM.BuyFilter()), false, "a text alone: every filter off")
end)

H.test("the bar: its units take the cheapest listings of others up to its price", function()
    local FM = Load()
    local ladder = { { 100, 5 }, { 110, 10 }, { 150, 20 } }
    H.same(FM.BuyTake(ladder, 8, 120), { units = 8, total = 5 * 100 + 3 * 110, avg = (500 + 330) / 8, levels = 2, last = 110,
        short = 0 }, "8 units: all of the first level, 3 of the second")
    local t = FM.BuyTake(ladder, 30, 120)
    H.same({ t.units, t.total, t.short, t.last }, { 15, 1600, 15, 110 }, "Up to 120 stops before 150: 15 short")
    t = FM.BuyTake(ladder, 30, nil)
    H.same({ t.units, t.total, t.short }, { 30, 500 + 1100 + 15 * 150, 0 }, "no price: any")
    H.same({ FM.BuyTake(ladder, 0, 120).units, FM.BuyTake(nil, 5, 120).short }, { 0, 5 }, "nothing asked; nothing listed")
    t = FM.BuyTake(ladder, 15, 120, 725)
    H.same({ t.units, t.total, t.short, t.poor }, { 7, 720, 8, true }, "7g 25c pays 5 at 100 and 2 at 110")
    H.same({ FM.BuyTake(ladder, 15, 120, 1600).poor, FM.BuyTake(ladder, 15, 120, 99).units }, { nil, 0 }, "enough; not even one")
    -- the listings panel marks what the take reaches; yours are listed apart
    local lines = FM.BuyListingLines({ ladder = ladder, ownLevels = { [105] = 4 } }, FM.BuyTake(ladder, 8, 120))
    local text = {}
    for i, l in ipairs(lines) do text[i] = l.unit .. "x" .. l.qty .. (l.state == "own" and "own" or "") .. ":" .. tostring(l.mark) .. ":" .. l.sum end
    H.eq(table.concat(text, " "), "100x5:5:5 105x4own:nil:5 110x10:3:15 150x20:nil:35", "cheapest first, the take marked")
end)

H.test("the listings panel: what a click on each line does, or why it does nothing (FRV-730)", function()
    local FM = Load()
    local function States(lines)
        local out = {}
        for i, l in ipairs(lines) do
            out[i] = l.state == "others" and ("+" .. l.n) or (l.unit .. "x" .. l.qty .. ":" .. l.state .. (l.upto and ":" .. l.upto or ""))
        end
        return table.concat(out, " ")
    end
    -- a stackable good: its prices, live and from the snapshot
    local goods = { kind = "c", ladder = { { 100, 5 }, { 110, 10 } }, ownLevels = { [100] = 4 } }
    H.eq(States(FM.BuyListingLines(goods, nil, nil, true)), "100x5:level:5 100x4:own:5 110x10:level:15", "live: every unit of others down to a price")
    H.eq(States(FM.BuyListingLines(goods)), "100x5:old:5 100x4:own:5 110x10:old:15", "the snapshot's take no click")
    -- a search's list of a stackable good names an auction per line too: a price level all the same; two lines of one price
    local list = { kind = "c", list = { { unit = 100, qty = 5, auctionID = 1 }, { unit = 100, qty = 7, auctionID = 2 }, { unit = 120, qty = 1, auctionID = 3 } } }
    H.eq(States(FM.BuyListingLines(list, nil, nil, true)), "100x5:level:12 100x7:level:12 120x1:level:13", "both lines of 1s: all 12 units at it")
    -- an item sold per auction
    local item = { kind = "i", list = { { unit = 500, qty = 1, auctionID = 11, bonus = "a", ghost = true }, { unit = 510, qty = 1, auctionID = 12, bonus = "a" },
        { unit = 520, qty = 2, auctionID = 13, bonus = "b" }, { unit = 530, qty = 1, own = true }, { unit = 540, qty = 1, auctionID = 14 } } }
    H.eq(States(FM.BuyListingLines(item, nil, nil, true)), "500x1:buy:0 510x1:buy:1 520x2:buy:3 530x1:own:3 540x1:buy:4", "one the server does not find counts in no sum; to buy; yours")
    -- a variant's row: its own auctions, yours whose variant is not told, the others counted in the last line
    H.eq(States(FM.BuyListingLines(item, nil, "a", true)), "500x1:buy:0 510x1:buy:1 530x1:own:1 +3", "the a variant")
    H.eq(States(FM.BuyListingLines(item, nil, "c", true)), "530x1:own:0 +4", "a variant nobody lists: such a one counts nowhere")
    -- its purchase without a clear answer yet (FRV-1034): no click, not the take's
    FM.AuctionTried = function(id) return id == 12 and "noanswer" or nil, false end
    local lines = FM.BuyListingLines(item, { units = 1 }, "a", true)
    H.same({ States(lines), lines[2].mark, lines[2].tried }, { "500x1:buy:0 510x1:unsure:1 530x1:own:1 +3", nil, "noanswer" }, "undecided")
    -- before a search: the variant's own snapshot prices, never the ladder that mixes every variant
    H.eq(States(FM.BuyListingLines(goods, nil, "a", false, { 480, 520 })), "480x0:old:0 520x0:old:0", "its prices")
    H.eq(States(FM.BuyListingLines(nil, nil, "a", false, {})), "", "none known")
    H.eq(States(FM.BuyListingLines(nil)), "", "nothing seen")
end)

-- take.first: the auction Buy tries again before cheaper ones; a line can be several identical auctions under one ID
H.test("the listings panel: the auction Buy tries again gets the first mark, the rest go cheapest first (FRV-1178)", function()
    local FM = Load()
    FM.AuctionTried = function(id) return id == 2 and "again" or nil, false end
    local function Marks(list, units)
        local out, sum = {}, 0
        for i, l in ipairs(FM.BuyListingLines({ kind = "i", list = list }, { units = units, first = 2 }, nil, true)) do
            out[i] = l.mark or 0
            sum = sum + out[i]
        end
        H.eq(sum, units, "as many marked as Buy takes")
        return table.concat(out, " ")
    end
    local several = { { unit = 700, qty = 3, auctionID = 2 }, { unit = 900, qty = 1, auctionID = 3 } }
    H.eq(Marks(several, 1), "1 0", "one of three identical ones")
    H.eq(Marks(several, 3), "3 0", "all three of them, never the dearer one")
    H.eq(Marks(several, 4), "3 1", "then the dearer one")
    local cheaper = { { unit = 500, qty = 1, auctionID = 1 }, { unit = 700, qty = 3, auctionID = 2 }, { unit = 900, qty = 1, auctionID = 3 } }
    H.eq(Marks(cheaper, 1), "0 1 0", "before a cheaper one")
    H.eq(Marks(cheaper, 2), "1 1 0", "then the cheaper one")
    H.eq(Marks(cheaper, 4), "1 3 0", "then the rest of its line")
end)

H.test("Check all: the rows in their order, at most so many at a time, each once (FRV-729)", function()
    local FM = Load()
    local keys, shown, state = { "a", "b", "c", "d" }, { a = true, b = true, c = true, d = true }, {}
    local function Next(max)
        local ask, left = FM.BuyCheckAllNext(keys, shown, function(key) return state[key] end, max)
        return table.concat(ask, " ") .. ":" .. left
    end
    H.eq(Next(2), "a b:4", "the first two")
    state.a, state.b = "running", "running"
    H.eq(Next(0), ":4", "no more while they run")
    state.a = "done"
    H.eq(Next(1), "c:3", "then the next one")
    shown.d = nil
    state.b, state.c = "done", "done"
    H.eq(Next(2), ":0", "a row that left the list is not checked: done")
end)

H.test("the tab's rows: groups under headings, Need 0 hidden by Only what is left to buy, sorted within a group", function()
    local FM = Load()
    local s = FM.GetSettings()
    H.same({ s.buyList, s.buyLeftOnly }, { "plan", true }, "Plan and only what is left by default")
    local planAt = 5000
    FM.trade = { picks = {
        { key = "2319", planAt = planAt, buys = { { key = "2318", ah = 4, top = 120 }, { key = "2589", ah = 10, top = 30 } },
            purchases = { { key = "2318", ah = 4 }, { key = "2589", ah = 10 } } },
        { key = "4234", planAt = planAt, buys = { { key = "2592", ah = 2, top = 60 }, { key = "2318", ah = 6, top = 140 } },
            purchases = { { key = "2592", ah = 2 }, { key = "2318", ah = 6 } } } } }
    FM.BoughtSince = function(key) return key == "2318" and 5 or 0 end
    local nameSort = { { col = 1 } }
    local function Shown(rows)
        local out = {}
        for _, row in ipairs(rows) do out[#out + 1] = row.section and ("[" .. row.sectionText .. "]") or (row.key .. ":" .. tostring(row.need)) end
        return table.concat(out, " ")
    end
    H.eq(Shown(FM.BuyTabRows(nameSort, FM.BUY_COLUMNS)), "[Pick 1: Medium Leather] 2589:10 [Pick 2: Heavy Leather] 2318:5 2592:2",
        "the first pick's bought leather hidden; Light before Wool by name")
    s.buyLeftOnly = false
    H.eq(Shown(FM.BuyTabRows(nameSort, FM.BUY_COLUMNS)), "[Pick 1: Medium Leather] 2318:0 2589:10 [Pick 2: Heavy Leather] 2318:5 2592:2",
        "unchecked: every row")
    H.eq(Shown(FM.BuyTabRows({ { col = 2, desc = true } }, FM.BUY_COLUMNS)),
        "[Pick 1: Medium Leather] 2589:10 2318:0 [Pick 2: Heavy Leather] 2318:5 2592:2", "by Need, most first, within each pick")
    H.eq(Shown(FM.BuyTabRows(nameSort, FM.BUY_COLUMNS, true)), "2318:0 2589:10 2318:5 2592:2", "a lookup: no headings")
    -- a row is one per group and item, priced from the latest snapshot until a search answers
    local rows = FM.BuyTabRows(nameSort, FM.BUY_COLUMNS, true)
    H.same({ rows[1].id, rows[3].id, rows[1].live }, { "pick:2319|2318", "pick:4234|2318", false }, "its id; not checked live")
    -- one group of a list other than Plan: no heading
    s.favorites = { ["2318"] = true }
    s.buyList = "favs"
    H.eq(Shown(FM.BuyTabRows(nameSort, FM.BUY_COLUMNS)):find("[", 1, true), nil, "Favorites: one group, no heading")
end)

H.test("the tab's rows: a search answer prices the row, only a row you select is asked, the tab's requests leave with it", function()
    local FM, _, w = Load()
    FM.ahOpen = true
    FM.SearchHook() -- (the AddOn sees every search that goes out)
    local s = FM.GetSettings()
    s.buyList = "favs"
    s.favorites = { ["2318"] = true, ["2589"] = true, ["2592"] = true }
    local rows = FM.BuyTabRows({ { col = 1 } }, FM.BUY_COLUMNS)
    H.eq(#rows, 3, "three favorites")
    -- a live answer newer than any snapshot: Cheapest and Listed from others
    w.MyAuction(2318, 200, 2)
    local function Answer(unit)
        w.List(2318, { { unit, 4 } })
        H.eq(w.Search(2318), true, "(the search is answered)")
        w.Run(0.7) -- (its rows are read)
    end
    Answer(90)
    rows = FM.BuyTabRows({ { col = 1 } }, FM.BUY_COLUMNS)
    local light
    for _, row in ipairs(rows) do if row.key == "2318" then light = row end end
    H.same({ light.cheapest, light.listed, light.live }, { 90, 4, true }, "priced live")
    -- the bar: a favorite has no Need and no Up to: 1 unit, up to the cheapest price now
    local form = FM.BuyForm(light)
    H.same({ form.units, form.upTo }, { 1, 90 }, "1 unit up to the cheapest")
    Answer(85)
    H.eq(FM.BuyForm(light).upTo, 85, "a cheaper one: it follows")
    Answer(95)
    H.eq(FM.BuyForm(light).upTo, 85, "a dearer listing next: it stays")
    w.Run(60)
    H.eq(FM.BuyForm(light).upTo, 85, "nor does its age raise it")
    form.upTo, form.upToSet = 120, true
    Answer(80)
    H.eq(FM.BuyForm(light).upTo, 120, "a typed price stays")
    -- the tab shown at the AH: nothing is asked by itself (FRV-729)
    local visible = true
    FM.buyState.page = { frame = { IsVisible = function() return visible end } } -- (its page in the Auction House window)
    local asked, state = {}, {}
    FM.SearchRequest = function(key, kind, who, lead)
        asked[#asked + 1] = key .. ":" .. who .. (lead and ":lead" or "")
        state[key] = "queued"
        return true
    end
    FM.SearchRequestCount = function() return 0 end
    FM.SearchRequestState = function(key) return state[key] end
    FM.BuyDrive()
    H.eq(#asked, 0, "no row is checked because it is in the list")
    -- a click selects a row and asks it first unless it was checked within a minute
    FM.RefreshTable = function() end
    FM.BuySelect(rows[1])
    H.eq(FM.BuyIsSelected(rows[1]), true, "selected")
    H.eq(#asked, 0, "Light was checked live just now: not again")
    w.Run(61)
    FM.BuySelect(rows[1])
    H.eq(asked[1], "2318:buy:lead", "a minute later: first in the queue")
    -- the tab hidden: its requests leave the queue
    local dropped
    FM.SearchRequestDrop = function(who) dropped, state = who, {} end
    visible = false
    FM.BuyDrive()
    H.eq(dropped, "buy", "dropped")
    -- shown again: the selected row's check goes on, once (FRV-934)
    asked = {}
    visible = true
    FM.BuyDrive()
    H.same(asked, { "2318:buy:lead" }, "its check had no answer yet")
    w.Run(300)
    FM.BuyDrive()
    H.eq(#asked, 1, "and nothing minutes later")
end)

H.test("the row tooltip: what no column shows, no Need, Up to or Listed line (FRV-551)", function()
    local FM = Load()
    local lines = {}
    local tip = { AddLine = function(_, text) lines[#lines + 1] = (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end }
    FM.BuyTooltipLines(tip, { key = "2318", group = "plan", groupTitle = "For Medium Leather", need = 4, upTo = 120,
        listed = 30, cheapest = 100, live = true, p = { ladder = { { 100, 10 }, { 130, 20 } }, own = 2 } })
    local text = table.concat(lines, "\n")
    for _, gone in ipairs({ "Need:", "Up to:", "Listed:" }) do
        local found
        for _, line in ipairs(lines) do if line:sub(1, #gone) == gone then found = line end end
        H.eq(found, nil, "no " .. gone .. " line: its column shows it")
    end
    for _, kept in ipairs({ "Others now:", "Yours:  2", "At or under Up to:  10 units" }) do
        H.eq(text:find(kept, 1, true) ~= nil, true, kept .. " stays")
    end
    -- the first batch of a longer answer (FRV-899): more may be listed at or under Up to, unless the batch goes above it
    for upTo, units in pairs({ [130] = "30+ units", [120] = "10 units" }) do
        lines = {}
        FM.BuyTooltipLines(tip, { key = "2318", group = "plan", need = 40, upTo = upTo, at = FM.Now(), live = true,
            p = { ladder = { { 100, 10 }, { 130, 20 } }, own = 0, partial = true, upTo = 130 } })
        H.eq(table.concat(lines, "\n"):find("At or under Up to:  " .. units, 1, true) ~= nil, true, "Up to " .. upTo .. ": " .. units)
    end
end)

---------------------------------------------------------------- from an answer to the screen (FRV-1223), the whole AddOn

local FRAME = 0.05

-- Buying open at the test AH with these goods, the first one selected and priced; w.drawn: the times of its draws since,
-- w.came: when the last results event came
local function Tab(again)
    local w = AH.New({ seed = 7, frame = FRAME, settings = { undercutOnOpen = false }, again = again })
    w.OtherPosts(2589, 100, 30, "Seller1")
    w.OtherPosts(9001, 300, 50, "Seller2")
    w.drawn = {}
    w.Open("buy")
    w.Run(3)
    local Draw, page = w.FM.RefreshTable, w.FM.AHPageView("buy")
    w.FM.RefreshTable = function(v)
        if v == page then w.drawn[#w.drawn + 1] = w.Now() end
        return Draw(v)
    end
    w.FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function() w.came, w.events = w.Now(), (w.events or 0) + 1 end)
    -- the frames from the results event to the first draw after it
    function w.Frames()
        w.drawn = {}
        local n = w.events or 0
        H.eq(w.Until(function() return (w.events or 0) > n end, 5), true, "(answered)")
        for i = #w.drawn, 1, -1 do
            if w.drawn[i] < w.came then table.remove(w.drawn, i) end
        end
        H.eq(w.Until(function() return #w.drawn > 0 end, 3), true, "(drawn)")
        return math.floor((w.drawn[1] - w.came) / FRAME + 0.5)
    end
    return w
end

H.test("Buying: the selected row's answer is on screen two frames after its event at most, once (FRV-1223)", function()
    local w = Tab({ 0.3, 0.9 })
    w.FM.BuyShowSelection("Goods", { { key = "2589", need = 40, upTo = 120 }, { key = "9001", need = 5, upTo = 400 } })
    local frames = w.Frames()
    H.eq(frames <= 2, true, frames .. " frames")
    local shown = Sc.Buy(w)
    H.same({ shown.row.key, shown.row.live, shown.row.cheapest, #Sc.BuyLines(w), shown.text }, { "2589", true, 100, 1, "Buy 30" }, "the row, its listings and the bar")
    local n = #w.drawn
    w.Run(2)
    H.same({ w.events, #w.drawn }, { 3, n }, "the same answer's two later events draw nothing")
    -- another row's answer keeps its 0.25 s: Check all's answers come one by one
    w.FM.SearchRequest("9001", "c", "flips")
    frames = w.Frames()
    H.eq(frames >= 5 and frames <= 6, true, "another row: " .. frames .. " frames")
end)

H.test("Buying: a draw for the selected row takes the place of one that is due for another (FRV-1223)", function()
    local w = Tab()
    w.FM.BuyShowSelection("Goods", { { key = "2589", need = 40, upTo = 120 }, { key = "9001", need = 5, upTo = 400 } })
    w.Run(3)
    w.drawn = {}
    w.FM.BuySearched("9001") -- (as the capture tells of an answer)
    w.Run(0.1)
    H.eq(#w.drawn, 0, "the other row's waits")
    w.FM.BuySearched("2589")
    w.Run(FRAME)
    H.eq(#w.drawn, 1, "the selected one's is drawn")
    w.Run(0.3)
    H.eq(#w.drawn, 1, "for both")
end)

H.test("Buying: its clock runs while the AH is open, also with the tab hidden, and not after it (FRV-1223)", function()
    local w = Tab()
    w.Hold(true) -- (the AH stays busy: the row's check waits in the queue)
    w.FM.BuyShowSelection("Goods", { { key = "2589", need = 40, upTo = 120 } })
    w.Run(1)
    H.eq(w.FM.SearchRequestState("2589", "buy"), "queued", "the check waits")
    w.Page("sell")
    w.Run(0.7)
    H.eq(w.FM.SearchRequestState("2589", "buy"), nil, "the tab hidden: its request leaves the queue")
end)
