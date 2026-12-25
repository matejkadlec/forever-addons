-- ForeverFreeMarket trade/BuyLists.lua: the Buy tab's named lists (FRV-500).
-- Rules:
--   * a list has a name of its own (any case), never one of the tab's lists; an ID is never given twice
--   * an item stands in a list once, two "of the ..." variants of it are two rows; a number and a price typed for a row
--     are saved, 0 or nothing takes them away; what is bought from the list's row leaves its Need for the session, the
--     saved number stays
--   * a variant saved by its stand-in ("s61") is the same item by its bonus IDs once the AH told them, and the other way
--     round (FRV-900)
--   * saved for the account: the same after a relog, also on another character
--   * export: "<item ID>, <number>, <price>, <name>" a line; importing it gives the same rows; a line that cannot be read
--     is skipped and counted, a blank one is nothing
--   * from Auctionator (FRV-811): a search that is one item's exact name is that item with its quantity, the others are
--     skipped and counted; a list of yours of that name gets only what it lacks
-- The menus, the dialog and the bar of the tab: buyclick_test.lua.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/VariantKeys.lua", "scan/Search.lua",
    "scan/SearchQueue.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua",
    "trade/Picks.lua", "trade/Watch.lua", "trade/Buy.lua", "trade/BuyAll.lua", "trade/BuyLists.lua" }
local NAMES = { ["2318"] = "Light Leather", ["2589"] = "Linen Cloth", ["2488"] = "Gladius", ["4234"] = "Heavy Leather" }

-- saved: the saved variables of an earlier session (a copy, as the client writes and reads them); char: who logs in
local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end
local function Load(saved, char)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = Copy(saved)
    if char then
        env.UnitName = function() return char end
        env.UnitGUID = function() return "Player-1-" .. char end
    end
    FM.InitializeSavedData()
    FM.GetName = function(key) return NAMES[key] or key end
    return FM, env
end

local function Names(FM)
    local out = {}
    for i, list in ipairs(FM.BuyLists()) do out[i] = list.name .. "=" .. list.count end
    return table.concat(out, " ")
end

-- A list's rows on the tab: "key[/bonus]=need@up to"
local function Rows(FM, id)
    local out = {}
    for _, group in ipairs(FM.BuyGroups(id)) do
        for _, item in ipairs(group.items) do
            out[#out + 1] = item.key .. (item.bonus and "/" .. item.bonus or "") .. "=" .. tostring(item.need) .. "@" .. tostring(item.upTo)
        end
    end
    return table.concat(out, " ")
end

H.test("lists: made, renamed, deleted; a name once, none of the tab's own; an ID never given twice", function()
    local FM = Load()
    local raid, alts = FM.BuyListCreate("  Raid   |cFFFF0000night|r "), FM.BuyListCreate("alts")
    H.eq(Names(FM), "alts=0 Raid night=0", "by name; a plain line without codes and spaces around it")
    H.same({ raid, alts, FM.BuyListName(raid), FM.BuyListName("plan") }, { "list:1", "list:2", "Raid night", "Plan" }, "their IDs and names")
    for _, text in ipairs({ "", "   ", "RAID NIGHT", "favorites" }) do
        local id, why = FM.BuyListCreate(text)
        H.same({ id, type(why) }, { nil, "string" }, "no list \"" .. text .. "\", and why")
    end
    H.eq(FM.BuyListRename(raid, "Raid Night"), true, "its own name in another case")
    H.eq((FM.BuyListRename(raid, "Alts")), false, "another list's name")
    H.eq(FM.BuyListDelete(alts), true, "deleted")
    H.same({ Names(FM), FM.BuyListName(alts), FM.BuyListDelete(alts) }, { "Raid Night=0", nil, false }, "gone")
    H.eq(FM.BuyListCreate("New"), "list:3", "the ID of a deleted list is not given again")
    H.same(FM.BuyGroups(alts), {}, "nothing of a list that is gone")
    H.eq((FM.BuyListRename(alts, "x")), false, "nor a new name")
end)

H.test("lists: an item once, a variant a row of its own; removed alone; Favorites stay as they are", function()
    local FM = Load()
    FM.GetSettings().favorites = { ["4234"] = true }
    local id = FM.BuyListCreate("Raid")
    H.eq(FM.BuyListAdd(id, "2318"), true, "added")
    H.eq(FM.BuyListAdd(id, "2318", ""), false, "there already (\"\": no variant)")
    H.eq(FM.BuyListAdd(id, "2488", "12.7", "Gladius of the Bear"), true, "a variant")
    H.eq(FM.BuyListAdd(id, "2488", "9", "Gladius of Power"), true, "another one")
    H.eq(Rows(FM, id), "2318=nil@nil 2488/12.7=nil@nil 2488/9=nil@nil", "three rows, no number")
    local group = FM.BuyGroups(id)[1]
    H.same({ group.id, group.title, group.items[2].name }, { id, "Raid", "Gladius of the Bear" }, "titled by the list, the variant's name")
    H.same({ FM.BuyListHas(id, "2488"), FM.BuyListHas(id, "2488", "9") }, { false, true }, "the item as a whole is none of them")
    H.eq(FM.BuyListRemove(id, "2488", "12.7"), true, "removed")
    H.eq(FM.BuyListRemove(id, "2488"), false, "not on it")
    H.eq(Rows(FM, id), "2318=nil@nil 2488/9=nil@nil", "only that variant")
    H.same(FM.GetSettings().favorites, { ["4234"] = true }, "the favorites untouched")
    FM.SetExcluded("2318", true)
    H.eq(Rows(FM, id), "2318=nil@nil 2488/9=nil@nil", "an ignored item stays on a list you put it on")
end)

H.test("lists: a number and a price are kept, a watch's price where none is; a purchase counts for the session", function()
    local FM = Load()
    local id, other = FM.BuyListCreate("Raid"), FM.BuyListCreate("Alts")
    FM.BuyListAdd(id, "2318")
    FM.BuyListAdd(other, "2318")
    FM.R().watchlist = { ["2318"] = { d = 85 } }
    H.eq(Rows(FM, id), "2318=nil@85", "the watch's Drops to")
    local item = FM.BuyGroups(id)[1].items[1].saved
    FM.BuyListSet(item, "need", 20)
    FM.BuyListSet(item, "upTo", 90)
    H.eq(Rows(FM, id), "2318=20@90", "as typed")
    FM.BuyBought("2318", 5, nil, id)
    H.same({ Rows(FM, id), item.need }, { "2318=15@90", 20 }, "5 bought: 15 left, the number saved stays")
    H.eq(Rows(FM, other), "2318=nil@85", "the other list has its own")
    FM.BuyBought("2318", 3, nil, "pick:4234")
    H.eq(Rows(FM, id), "2318=15@90", "bought for a pick: not from this list")
    FM.BuyBought("2318", 40, nil, id)
    H.eq(Rows(FM, id), "2318=0@90", "never under 0")
    FM.BuyListSet(item, "need", 8)
    H.eq(Rows(FM, id), "2318=8@90", "a number typed counts from there")
    FM.BuyListSet(item, "need", 0)
    FM.BuyListSet(item, "upTo", nil)
    H.eq(Rows(FM, id), "2318=nil@85", "0 or nothing takes it away")
end)

H.test("lists: the same after a relog and on another character of the account", function()
    local FM, env = Load()
    local id = FM.BuyListCreate("Raid")
    FM.BuyListAdd(id, "2318")
    FM.BuyListAdd(id, "2488", "12.7", "Gladius of the Bear")
    FM.BuyListSet(FM.BuyGroups(id)[1].items[1].saved, "need", 20)
    FM.BuyListSet(FM.BuyGroups(id)[1].items[1].saved, "upTo", 90)
    FM.BuyBought("2318", 5, nil, id)
    for _, char in ipairs({ "Testa", "Other" }) do
        local again = Load(env.ForeverMarketDB, char)
        H.eq(Rows(again, id), "2318=20@90 2488/12.7=nil@nil", char .. ": its rows with the numbers given")
        H.eq(again.BuyListName(id), "Raid", "its name")
    end
end)

H.test("export and import: the same rows, one line per item", function()
    local FM = Load()
    local id = FM.BuyListCreate("Raid")
    FM.BuyListAdd(id, "2318")
    FM.BuyListAdd(id, "2589")
    FM.BuyListAdd(id, "2488", "12.7", "Gladius of the Bear, the Old")
    FM.BuyListAdd(id, "2488", "s61", "Gladius of Power")
    FM.BuyListAdd(id, "4234")
    local items = FM.BuyGroups(id)[1].items
    for i, e in ipairs({ { 20, 15020 }, { 999999 }, { 1, 99999999999 }, { nil, 100 }, {} }) do
        FM.BuyListSet(items[i].saved, "need", e[1])
        FM.BuyListSet(items[i].saved, "upTo", e[2])
    end
    local text = FM.BuyListExport(id)
    H.eq(text, table.concat({ "2318, 20, 1g 50s 20c, Light Leather", "2589, 999999, , Linen Cloth",
        "2488/12.7, 1, 9999999g 99s 99c, Gladius of the Bear, the Old", "2488/s61, , 1s, Gladius of Power", "4234, , , Heavy Leather" }, "\n"),
        "the text")
    local read, skipped = FM.BuyListRead(text)
    H.eq(skipped, 0, "every line read")
    local copy = FM.BuyListCreate("Copy", read)
    H.eq(Rows(FM, copy), Rows(FM, id), "the same rows")
    H.eq(FM.BuyGroups(copy)[1].items[3].name, "Gladius of the Bear, the Old", "a variant's name")
    H.eq(FM.BuyListExport(copy), text, "and the same text again")
    H.eq(FM.BuyListExport("list:99"), "", "a list that is gone: nothing")
end)

H.test("import: what can be read is read, the other lines are skipped and counted, blank ones are nothing", function()
    local FM, env = Load()
    env.C_Item = env.C_Item or {}
    env.C_Item.DoesItemExistByID = function(id) return id ~= 99999999 end
    local items, skipped = FM.BuyListRead(table.concat({
        "2318", "  2589 ,20 ", "", "   ", "\t", "4234;5;2G 3c", "2488\t3\t 50s ", -- four items, three blank lines
        "Light Leather, 20", "-5, 1", "0, 1", "2318x", "2318, many", "2318, -3", "2318, 1.5", "2318, 0", "2318, 1234567", "2318, 1, 50",
        "2318, 1, 5s 1g", "2318, 1, 0c", "2318, 1, cheap", "99999999, 1", "12345678901234567890", "|cFFFF0000|Hitem:2318|h[Light Leather]|h|r",
    }, "\r\n"))
    H.eq(#items, 4, "four items")
    H.same(items[1], { key = "2318" }, "an ID alone")
    H.same(items[2], { key = "2589", need = 20 }, "spaces around")
    H.same(items[3], { key = "4234", need = 5, upTo = 20003 }, "semicolons, a price without silver")
    H.same(items[4], { key = "2488", need = 3, upTo = 5000 }, "tabs, as a spreadsheet copies them")
    H.eq(skipped, 16, "every other line but the blank ones")
    -- an item twice: once, as its last line says
    items, skipped = FM.BuyListRead("2318, 20\n2589\n2318, 5, 1s")
    H.same({ items, skipped }, { { { key = "2318", need = 5, upTo = 100 }, { key = "2589" } }, 0 }, "in its first place")
    for _, text in ipairs({ "", "  \n \n" }) do
        items, skipped = FM.BuyListRead(text)
        H.same({ #items, skipped }, { 0, 0 }, "nothing in it")
    end
    items, skipped = FM.BuyListRead(nil)
    H.same({ #items, skipped }, { 0, 0 }, "nor in no text")
end)

-- The AH showed the key of Gladius' suffix 61; bonus: what a link beside it told
local function Told(FM, bonus)
    FM.LearnVariantKey({ itemID = 2488, itemLevel = 0, itemSuffix = 61 }, bonus)
end

H.test("lists: a variant is one item by its stand-in and by its bonus IDs, once the AH told them (FRV-900)", function()
    for _, saved in ipairs({ "s61", "12.7" }) do
        local other = saved == "s61" and "12.7" or "s61"
        local FM = Load()
        local id = FM.BuyListCreate("Swords")
        Told(FM)
        H.eq(FM.BuyListAdd(id, "2488", saved, "Gladius of the Boar"), true, saved .. ": added")
        H.eq(FM.BuyListHas(id, "2488", other), false, saved .. ": nobody told yet that " .. other .. " is the same")
        Told(FM, "12.7")
        H.same({ FM.BuyListHas(id, "2488", saved), FM.BuyListHas(id, "2488", other) }, { true, true }, saved .. ": known by both names")
        H.same({ FM.BuyListAdd(id, "2488", other), FM.BuyListMerge(id, { { key = "2488", bonus = other } }) }, { false, 0 }, saved .. ": not added again")
        H.same({ FM.BuyListHas(id, "2488"), FM.BuyListHas(id, "2488", "9"), FM.BuyListHas(id, "2488", "s62") }, { false, false, false },
            saved .. ": the item without a suffix and other variants are not it")
        FM.BuyListSet(FM.BuyListItems(id)[1].saved, "need", 3)
        FM.BuyListBought(id, "2488", 1, other)
        H.eq(Rows(FM, id), "2488/12.7=2@nil", saved .. ": one row, a purchase leaves its Need")
        H.eq(FM.BuyListRemove(id, "2488", other), true, saved .. ": removed by its other name")
        H.eq(Rows(FM, id), "", saved .. ": gone")
    end
end)

H.test("lists: of a variant saved under both names before the AH told them, the row asked for is removed (FRV-900)", function()
    for _, case in ipairs({ { remove = "s61", left = "2488/12.7=5@100" }, { remove = "12.7", left = "2488/12.7=20@nil" } }) do
        local FM = Load()
        local id = FM.BuyListCreate("Swords")
        Told(FM)
        FM.BuyListAdd(id, "2488", "s61", "Gladius of the Boar")
        FM.BuyListAdd(id, "2488", "12.7", "Gladius of the Boar")
        local rows = FM.BuyListItems(id)
        FM.BuyListSet(rows[1].saved, "need", 20)
        FM.BuyListSet(rows[2].saved, "need", 5)
        FM.BuyListSet(rows[2].saved, "upTo", 100)
        Told(FM, "12.7")
        H.eq(FM.BuyListRemove(id, "2488", case.remove), true, case.remove .. ": removed")
        H.eq(Rows(FM, id), case.left, case.remove .. ": the other row stays with its number")
    end
end)

H.test("import: a variant under both of its names is one item, as its last line says (FRV-900)", function()
    local FM = Load()
    local text = "2488/s61, 1\n2318\n2488/12.7, 4, 1s\n2488/s62"
    Told(FM)
    H.eq(#(FM.BuyListRead(text)), 4, "(two items while nobody told)")
    Told(FM, "12.7")
    local items, skipped = FM.BuyListRead(text)
    H.same({ #items, skipped }, { 3, 0 }, "three items")
    H.same(items[1], { key = "2488", need = 4, upTo = 100, bonus = "12.7" }, "in its first place")
    H.same({ items[2].key, items[3].bonus }, { "2318", "s62" }, "the others as they are")
end)

-- Auctionator's two public functions over lists = { [name] = { search, ... } }: a search is "name;...;quantity" as its own,
-- 14 fields; an unknown list raises an error
local function Auctionator(env, lists)
    env.Auctionator = { API = { v1 = {
        GetShoppingListItems = function(caller, name)
            assert(type(caller) == "string" and caller ~= "", "a caller")
            return lists[name] or error("List does not exist: " .. name)
        end,
        ConvertFromSearchString = function(_, search)
            local f = {}
            for field in (search .. ";"):gmatch("([^;]*);") do f[#f + 1] = field end
            local quantity = tonumber(f[14])
            return { searchString = (f[1]:gsub('^"(.*)"$', "%1")), isExact = f[1]:find('^".*"$') ~= nil, categoryKey = f[2] or "",
                quantity = quantity ~= 0 and quantity or nil }
        end,
    } } }
end
local function Names811(FM)
    local names = FM.R().names
    for key, name in pairs(NAMES) do names[key] = name end
    names["5001"], names["5002"] = "Twin Blade", "Twin Blade"
end

H.test("from Auctionator: exact names with their quantity, filters or not; every other search skipped and counted (FRV-811)", function()
    local FM, env = Load()
    Names811(FM)
    H.eq(FM.BuyListAuctionator(), false, "not without Auctionator")
    H.eq((FM.BuyListReadAuctionator("Raid")), nil, "nor read, without an error")
    Auctionator(env, { Raid = { "Light Leather", '"linen cloth";;;;;;;;;;;;;20', '"Gladius";Weapons;10;20;;;;;1;5;3;;;2', -- three items
        "Leather", ";Armor;10;20;;;;;;;;;;", "Thunderfury", "Twin Blade", "Heavy Leather;;;;;;;;;;;;;1.5" }, Empty = {} })
    H.eq(FM.BuyListAuctionator(), true, "with its two functions")
    local items, skipped = FM.BuyListReadAuctionator("Raid")
    H.same(items, { { key = "2318" }, { key = "2589", need = 20 }, { key = "2488", need = 2 } }, "the items, no price")
    H.eq(skipped, 5, "a part of a name, filters alone, an unknown name, one of two items, half a unit")
    for name, says in pairs({ raid = "no list", Nope = "no list", Empty = "empty" }) do
        local none, why = FM.BuyListReadAuctionator(name)
        H.same({ none, why:find(says, 1, true) ~= nil }, { nil, true }, name .. ": " .. says)
    end
    env.Auctionator.API.v1.ConvertFromSearchString = nil
    H.eq(FM.BuyListAuctionator(), false, "not without one of the two")
    env.Auctionator = { API = {} }
    H.eq(FM.BuyListAuctionator(), false, "nor with another API")
end)

H.test("from Auctionator: a search twice is one item; a list you have gets what it lacks; a long name is cut (FRV-811)", function()
    local FM, env = Load()
    Names811(FM)
    Auctionator(env, { Raid = { "Light Leather;;;;;;;;;;;;;3", "Linen Cloth", "Light Leather;;;;;;;;;;;;;8" } })
    local items = FM.BuyListReadAuctionator("Raid")
    H.same(items, { { key = "2318", need = 8 }, { key = "2589" } }, "as its last search says, in its first place")
    local id = FM.BuyListCreate("raid")
    FM.BuyListAdd(id, "2318")
    FM.BuyListSet(FM.BuyGroups(id)[1].items[1].saved, "need", 40)
    H.same({ FM.BuyListOfName(" RAID "), FM.BuyListOfName("Plan") }, { id, nil }, "found in any case")
    H.eq(FM.BuyListMerge(id, items), 1, "one is new")
    H.eq(Rows(FM, id), "2318=40@nil 2589=nil@nil", "the one there keeps its number")
    H.eq(FM.BuyListShortName("  A |cFFFF0000red|r  list "), "A red list", "a plain line")
    H.eq(FM.BuyListShortName(("\195\169"):rep(31)), ("\195\169"):rep(30), "30 letters, none cut in half")
end)
