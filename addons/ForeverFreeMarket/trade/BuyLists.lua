local _, FM = ...

-- The Buy tab's named lists (FRV-500; ui/BuyLists.lua draws their menus and dialog, trade/Buy.lua lists them): lists of
-- items you name yourself, for every character of the account.
--   * Saved in settings.buyLists, an array of { id, name, items = { { key, need, upTo, bonus, name }, ... } }; need and
--     upTo (the units to buy and the most to pay per unit, copper) only where you typed them on the tab's bar; bonus and
--     name of one "of the ..." variant of an item. An item (a variant) stands in a list once, also when it was saved by its
--     stand-in (scan/VariantKeys.lua) and the AH told its bonus IDs since (FRV-900)
--   * A list's ID on the tab (settings.buyList, FM.BuyGroups) is "list:<id>"; an id is never given twice
--   * What you buy on the tab from a list's row leaves its Need until you log out or reload, the number saved stays: the
--     list is there to be bought again (FM.BuyListBought). A number typed counts from there
--   * Export and import: one line per item, "<item ID>, <number>, <price>, <name>", an empty field for what it lacks:
--     "2318, 20, 1g 50s, Light Leather"; a variant's ID is "<item ID>/<bonus>". The name is read only for a variant, whose
--     name the client cannot tell. A line that cannot be read is skipped and counted, a blank one is nothing
--   * From Auctionator (FRV-811): one of its shopping lists by its name, read through its public API alone
--     (Auctionator.API.v1.GetShoppingListItems, ConvertFromSearchString). A search whose text is an item's exact name (any
--     case; its filters do not matter then) is that item, its quantity the units; any other one is skipped and counted
-- Plain Lua: no frame, no event.

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local string_format = string.format
local string_lower = string.lower
local math_floor = math.floor
local math_max = math.max
local table_remove = table.remove
local table_sort = table.sort

local PREFIX = "list:"
local NAME_MAX = 30      -- a list's name, in letters (the dialog's box)
local NEED_MAX = 999999  -- the bar's box takes six digits
local PRICE_MAX = 99999999999 -- 9999999g 99s 99c
FM.BUY_LIST_NAME_MAX = NAME_MAX

-- [a list's item] = its units bought since you logged in
local bought = setmetatable({}, { __mode = "k" })

-- The saved lists
local function Lists()
    local s = FM.GetSettings()
    if type(s.buyLists) ~= "table" then s.buyLists = {} end
    return s.buyLists
end

-- The list of an ID of the tab ("list:3"), its place among the saved ones
local function ListOf(id)
    local n = type(id) == "string" and tonumber(id:match("^list:(%d+)$"))
    for i, list in ipairs(n and Lists() or {}) do
        if list.id == n then return list, i end
    end
    return nil
end

-- A text typed or pasted as one plain line: no color codes or links, no spaces around it
local function Plain(text)
    text = type(text) == "string" and text or ""
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|[Hh].-|h", ""):gsub("|.?", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

-- A variant's bonus, its stand-in (scan/VariantKeys.lua) as its bonus IDs once the AH told them
local function BonusNow(key, bonus)
    if not (bonus and bonus:find("^s%d+$") and FM.VariantKeyOf) then return bonus end
    local e = FM.VariantKeyOf(FM.ItemIDFromKey(key), bonus)
    return e and FM.VariantBonus(e.itemKey) or bonus
end

-- Whether a list's item is this one, a variant by either of its names
local function SameItem(item, key, bonus)
    return item.key == key and BonusNow(key, item.bonus) == BonusNow(key, bonus)
end

-- "" (an item without a suffix) is no variant
local function Bonus(bonus)
    return type(bonus) == "string" and bonus ~= "" and bonus or nil
end

-- The lists as { id, name, count } sorted by name
function FM.BuyLists()
    local out = {}
    for i, list in ipairs(Lists()) do out[i] = { id = PREFIX .. list.id, name = list.name, count = #list.items } end
    table_sort(out, function(a, b)
        local x, y = string_lower(a.name), string_lower(b.name)
        if x ~= y then return x < y end
        return a.id < b.id
    end)
    return out
end

-- The name of a list of the tab, one of its own (Plan, Flips, ...) or a named one; nil for none, or one not offered now
function FM.BuyListName(id)
    local list = ListOf(id)
    return FM.BuyListOffered(id) and FM.BUY_LIST_NAMES[id] or list and list.name or nil
end

-- A name as it is saved, nil and why when it cannot be one; id: of the list that gets it (its own name is free)
local function NameFor(text, id)
    local name = Plain(text)
    if name == "" then return nil, "Enter a name." end
    local wanted = string_lower(name)
    for _, own in ipairs(FM.BUY_LISTS) do
        if string_lower(FM.BUY_LIST_NAMES[own]) == wanted then return nil, "The Buying tab has a list of this name already." end
    end
    for _, list in ipairs(Lists()) do
        if PREFIX .. list.id ~= id and string_lower(list.name) == wanted then return nil, "You have a list of this name already." end
    end
    return name
end

-- The ID of your list of this name (any case), nil without one
function FM.BuyListOfName(text)
    local wanted = string_lower(Plain(text))
    for _, list in ipairs(Lists()) do
        if string_lower(list.name) == wanted then return PREFIX .. list.id end
    end
    return nil
end

-- A new list; returns its ID, or nil and why. items: an import's
function FM.BuyListCreate(text, items)
    local name, why = NameFor(text)
    if not name then return nil, why end
    local s, lists = FM.GetSettings(), Lists()
    local last = tonumber(s.buyListLast) or 0
    for _, list in ipairs(lists) do last = math_max(last, list.id) end
    s.buyListLast = last + 1
    lists[#lists + 1] = { id = last + 1, name = name, items = items or {} }
    return PREFIX .. (last + 1)
end

-- Returns whether it is renamed, else why not
function FM.BuyListRename(id, text)
    local list = ListOf(id)
    if not list then return false, "This list is gone." end
    local name, why = NameFor(text, id)
    if not name then return false, why end
    list.name = name
    return true
end

function FM.BuyListDelete(id)
    local _, at = ListOf(id)
    if at then table_remove(Lists(), at) end
    return at ~= nil
end

-- A list's item, its place in it: the one saved by this very name first, a list can hold a variant by both of its names
local function ItemOf(id, key, bonus)
    local list = ListOf(id)
    local items = list and list.items or {}
    bonus = Bonus(bonus)
    for i, item in ipairs(items) do
        if item.key == key and item.bonus == bonus then return item, i, list end
    end
    for i, item in ipairs(items) do
        if SameItem(item, key, bonus) then return item, i, list end
    end
    return nil
end

function FM.BuyListHas(id, key, bonus)
    return ItemOf(id, key, bonus) ~= nil
end

-- An item into a list (bonus, name: of one variant); false when it is there already or the list is gone
function FM.BuyListAdd(id, key, bonus, name)
    local list = ListOf(id)
    if not list or type(key) ~= "string" or FM.BuyListHas(id, key, bonus) then return false end
    bonus = Bonus(bonus)
    list.items[#list.items + 1] = { key = key, bonus = bonus, name = bonus and name or nil }
    return true
end

function FM.BuyListRemove(id, key, bonus)
    local _, at, list = ItemOf(id, key, bonus)
    if at then table_remove(list.items, at) end
    return at ~= nil
end

-- A list's items as the tab lists them: { key, need (less what you bought of it), upTo, bonus, name, saved (the saved
-- item, for FM.BuyListSet and FM.BuyListRemove) }
function FM.BuyListItems(id)
    local list, out = ListOf(id), {}
    for i, item in ipairs(list and list.items or {}) do
        out[i] = { key = item.key, upTo = item.upTo, bonus = BonusNow(item.key, item.bonus), name = item.name, saved = item,
            need = item.need and math_max(0, item.need - (bought[item] or 0)) or nil }
    end
    return out
end

-- What you typed on the bar for a list's row is kept with the list: field "need" or "upTo", value nil or 0: none
function FM.BuyListSet(item, field, value)
    value = type(value) == "number" and value > 0 and math_floor(value) or nil
    item[field] = value
    if field == "need" then bought[item] = nil end
end

-- Units bought from a row of a list (id, the row's group): its Need follows
function FM.BuyListBought(id, key, units, bonus)
    local list = ListOf(id)
    for _, item in ipairs(list and list.items or {}) do
        if SameItem(item, key, Bonus(bonus)) then
            bought[item] = (bought[item] or 0) + units
            return
        end
    end
end

---------------------------------------------------------------- export and import

local function PriceText(copper)
    if not copper then return "" end
    local parts = {}
    for _, coin in ipairs({ { 10000, "g" }, { 100, "s" }, { 1, "c" } }) do
        local n = math_floor(copper / coin[1])
        copper = copper - n * coin[1]
        if n > 0 then parts[#parts + 1] = string_format("%.0f%s", n, coin[2]) end
    end
    return table.concat(parts, " ")
end

-- "1g 50s 20c" (any of the three, in this order) in copper; nil for "", false for what is no price
local function ReadPrice(text)
    text = string_lower(text):gsub(" ", "")
    if text == "" then return nil end
    local total, rest = 0, text
    for _, coin in ipairs({ { 10000, "g" }, { 100, "s" }, { 1, "c" } }) do
        local n, after = rest:match("^(%d+)" .. coin[2] .. "(.*)$")
        if n then total, rest = total + tonumber(n) * coin[1], after end
    end
    return rest == "" and total > 0 and total <= PRICE_MAX and total
end

local function ReadNeed(text)
    if text == "" then return nil end
    local n = text:match("^%d+$") and tonumber(text)
    return n and n > 0 and n <= NEED_MAX and n or false
end

-- Whether the client has an item of this ID; true when it cannot tell
local function Exists(itemID)
    if not (C_Item and C_Item.DoesItemExistByID) then return true end
    local ok, exists = pcall(C_Item.DoesItemExistByID, itemID)
    return not ok or FM.IsSecret(exists) or exists ~= false
end

-- One line of an import as a list's item, nil when it cannot be read
local function ReadLine(line)
    local f = {}
    for i = 1, 3 do
        local field, rest = line:match("^([^,;\t]*)[,;\t](.*)$")
        f[i] = Plain(field or line)
        line = rest or ""
    end
    local id, bonus = f[1]:match("^(%d+)/(s?[%d%.]+)$")
    id = tonumber(id or f[1]:match("^%d+$"))
    local need, upTo = ReadNeed(f[2]), ReadPrice(f[3])
    if not id or id < 1 or id > 2147483647 or need == false or upTo == false or not Exists(id) then return nil end
    local name = bonus and Plain(line):sub(1, 80)
    return { key = string_format("%.0f", id), need = need, upTo = upTo, bonus = bonus, name = name ~= "" and name or nil }
end

-- A list as text, one line per item
function FM.BuyListExport(id)
    local list, lines = ListOf(id), {}
    for i, item in ipairs(list and list.items or {}) do
        lines[i] = table.concat({ item.key .. (item.bonus and "/" .. item.bonus or ""), tostring(item.need or ""), PriceText(item.upTo),
            Plain(item.name or FM.GetName(item.key)) }, ", ")
    end
    return table.concat(lines, "\n")
end

-- The items of a text as FM.BuyListExport writes it, and how many of its lines could not be read. An item that comes
-- twice stands once, with its last line's number and price
function FM.BuyListRead(text)
    local items, skipped = {}, 0
    for line in (type(text) == "string" and text or ""):gmatch("[^\r\n]+") do
        if line:find("%S") then
            local item = ReadLine(line)
            local there
            for i, e in ipairs(item and items or {}) do
                if SameItem(e, item.key, item.bonus) then there = i end
            end
            if item then items[there or #items + 1] = item else skipped = skipped + 1 end
        end
    end
    return items, skipped
end

---------------------------------------------------------------- import from Auctionator

-- Auctionator's public API with the two functions an import reads, nil without them
local function AuctionatorAPI()
    local auctionator = _G.Auctionator
    local api = type(auctionator) == "table" and type(auctionator.API) == "table" and auctionator.API.v1
    if type(api) == "table" and type(api.GetShoppingListItems) == "function" and type(api.ConvertFromSearchString) == "function" then
        return api
    end
    return nil
end

-- Whether a list of Auctionator's can be imported: not while its tabs are used in place of Buying
function FM.BuyListAuctionator()
    return AuctionatorAPI() ~= nil and not FM.UseAuctionatorTabs()
end

-- An Auctionator list's name as one of yours: a plain line of at most NAME_MAX letters (UTF-8)
function FM.BuyListShortName(text)
    local name, letters = Plain(text), 0
    for i = 1, #name do
        local byte = name:byte(i)
        if byte < 128 or byte >= 192 then letters = letters + 1 end
        if letters > NAME_MAX then return Plain(name:sub(1, i - 1)) end
    end
    return name
end

-- The items of Auctionator's shopping list of this exact name and how many of its searches are no item; nil and why when
-- it cannot be read
function FM.BuyListReadAuctionator(name)
    local api = AuctionatorAPI()
    if not api then return nil, "Auctionator is not loaded." end
    -- (it raises an error for a name it has no list of)
    local ok, searches = pcall(api.GetShoppingListItems, FM.ADDON_FULL_NAME, name)
    if not ok or type(searches) ~= "table" then return nil, "Auctionator has no list of this name (capital letters count)." end
    if not searches[1] then return nil, "This Auctionator list is empty." end
    local terms, texts = {}, {}
    for i, search in ipairs(searches) do
        local read, term = pcall(api.ConvertFromSearchString, FM.ADDON_FULL_NAME, search)
        local text = read and type(term) == "table" and Plain(term.searchString) or ""
        terms[i] = { text = string_lower(text), need = read and type(term) == "table" and term.quantity or nil }
        if text ~= "" then texts[#texts + 1] = text end
    end
    local keys = FM.BuyNamedItems(texts)
    local items, at, skipped = {}, {}, 0
    for _, term in ipairs(terms) do
        local key = keys[term.text]
        local need = ReadNeed(term.need and tostring(term.need) or "")
        if key and need ~= false then
            at[key] = at[key] or #items + 1
            items[at[key]] = { key = key, need = need }
        else
            skipped = skipped + 1
        end
    end
    return items, skipped
end

-- An import's items into a list of yours; one that is there already stays as it is. Returns how many came
function FM.BuyListMerge(id, items)
    local list, added = ListOf(id), 0
    for _, item in ipairs(list and items or {}) do
        if not FM.BuyListHas(id, item.key, item.bonus) then
            list.items[#list.items + 1] = item
            added = added + 1
        end
    end
    return added
end
