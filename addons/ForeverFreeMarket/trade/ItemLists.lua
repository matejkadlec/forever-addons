local _, FM = ...

-- The lists of items behind the dialog of ui/ItemListDialog.lua, one component for both (FRV-1320, FRV-1342):
--   * "vendor": Settings > Sniper > Vendor items > "Only snipe selected vendor items" (trade/VendorSnipe.lua)
--   * "sell": the items removed from Selling (ui/sell/, ui/table/Rows.lua); Ignored is another list and says nothing there
-- Each is a setting { [item key] = true } of FM.CHAR_SETTINGS, so it follows the Settings scope, and is changed in place. By item:
-- an "of the ..." variant goes with its item. Text form: a line per item, "14341, Rune Thread"; only the item ID is read, so a
-- list of the Buying tab (trade/BuyLists.lua) reads too.
-- Plain Lua: no frame, no event.

local type = type
local pairs = pairs
local ipairs = ipairs
local next = next
local pcall = pcall
local tonumber = tonumber
local string_find = string.find
local string_format = string.format
local string_lower = string.lower
local table_concat = table.concat
local table_sort = table.sort

local SEARCH_ROWS = 10 -- suggestions at most

-- title: the dialog's; setting: where it is saved; offers(key): whether its search offers the item, refused: what is said of one it
-- does not; changed(keys): after items were put on it
local LISTS = {
    vendor = { title = "Vendor items to snipe", setting = "snipeVendorList",
        offers = function(key) return FM.VendorSold(key) ~= nil end, refused = "No vendor is known to sell %s." },
    sell = { title = "Removed from Selling", setting = "sellRemoved",
        offers = function() return true end, changed = function() if FM.SellListGrew then FM.SellListGrew() end end },
}
FM.ITEM_LISTS = LISTS

local function Saved(id)
    local s, key = FM.GetSettings(), LISTS[id].setting
    if type(s[key]) ~= "table" then s[key] = {} end
    return s[key]
end

function FM.ItemListHas(id, key)
    local set = FM.GetSettings()[LISTS[id].setting]
    return type(set) == "table" and set[key] == true
end

function FM.ItemListCount(id)
    local n = 0
    for _ in pairs(Saved(id)) do n = n + 1 end
    return n
end

local function Changed(id, grew)
    if grew and LISTS[id].changed then LISTS[id].changed() end
    if FM.RefreshTable then FM.RefreshTable() end -- (the rows and the button's count)
    if FM.ItemListShown then FM.ItemListShown(id) end -- the dialog, open on it
end

-- Puts an item on a list; returns whether it was not there yet
function FM.ItemListAdd(id, key)
    local set = Saved(id)
    if set[key] then return false end
    set[key] = true
    Changed(id, true)
    return true
end

function FM.ItemListRemove(id, key)
    Saved(id)[key] = nil
    Changed(id)
end

function FM.ItemListClear(id)
    local set = Saved(id)
    for key in pairs(set) do set[key] = nil end
    Changed(id)
end

-- Items on a list together (an import's keys); replace: these alone. Returns how many it did not have
function FM.ItemListImport(id, keys, replace)
    local set, had, added = Saved(id), {}, 0
    for key in pairs(set) do
        had[key] = true
        if replace then set[key] = nil end
    end
    for _, key in ipairs(keys) do
        if not had[key] then added = added + 1 end
        set[key] = true
    end
    Changed(id, true)
    return added
end

-- A list's items as the dialog's rows, unsorted: { key, name, vendor = a vendor's price, avg = its usual price at the AH }
function FM.ItemListRows(id)
    local rows, now = {}, FM.Now()
    for key in pairs(Saved(id)) do
        local avg = FM.UsualPrice and FM.UsualPrice(key, now)
        rows[#rows + 1] = { key = key, name = FM.GetName(key) or key, vendor = FM.VendorUnit and (FM.VendorUnit(key)) or nil,
            avg = type(avg) == "number" and avg or nil }
    end
    return rows
end

-- Rows by a column ("name", "vendor", "avg"); one without the number comes last either way, the same ones by name
function FM.ItemListSort(rows, by, down)
    table_sort(rows, function(a, b)
        local x, y = a[by], b[by]
        if by == "name" then x, y = string_lower(x), string_lower(y) end
        if x ~= y then
            if x == nil or y == nil then return y == nil end
            if down then return x > y end
            return x < y
        end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return rows
end

-- The items a list's search offers for a text of 2 letters or more: names with it, those that start with it first, the shorter
-- ones before. { key, name } each; an exact name alone is its item
function FM.ItemListFind(id, text)
    text = string_lower(type(text) == "string" and text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local found, out = {}, {}
    if #text < 2 then return out end
    for key, name in pairs(FM.R().names) do
        if type(name) == "string" and not string_find(name, "^item:") then
            local at = string_find(string_lower(name), text, 1, true)
            if at then found[#found + 1] = { key = key, name = name, starts = at == 1 } end
        end
    end
    table_sort(found, function(a, b)
        if a.starts ~= b.starts then return a.starts end
        if #a.name ~= #b.name then return #a.name < #b.name end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    for _, item in ipairs(found) do
        if LISTS[id].offers(item.key) then
            out[#out + 1] = item
            if #out >= SEARCH_ROWS then break end
        end
    end
    return out
end

-- Why an item cannot be put on a list by hand, nil when it can
function FM.ItemListRefuses(id, key)
    local list = LISTS[id]
    return not list.offers(key) and string_format(list.refused, FM.GetName(key) or key) or nil
end

---------------------------------------------------------------- as text

-- A list as text, a line per item by name
function FM.ItemListExport(id)
    local rows, lines = {}, {}
    for key in pairs(Saved(id)) do rows[#rows + 1] = { key = key, name = FM.GetName(key) or key } end
    for i, row in ipairs(FM.ItemListSort(rows, "name")) do lines[i] = row.key .. ", " .. row.name end
    return table_concat(lines, "\n")
end

-- Whether the client has an item of this ID; true when it cannot tell
local function Exists(itemID)
    if not (C_Item and C_Item.DoesItemExistByID) then return true end
    local ok, exists = pcall(C_Item.DoesItemExistByID, itemID)
    return not ok or FM.IsSecret(exists) or exists ~= false
end

-- The items of a text (each once) and how many of its lines could not be read. A line is an item ID, alone or before a comma, a
-- semicolon or a tab; "ID/bonus", a variant on a list of the Buying tab, is its item
function FM.ItemListRead(text)
    local keys, seen, skipped = {}, {}, 0
    for line in (type(text) == "string" and text or ""):gmatch("[^\r\n]+") do
        if line:find("%S") then
            local first = line:match("^%s*([^,;\t]*)"):gsub("%s+$", "")
            local id = tonumber(first:match("^%d+$") or first:match("^(%d+)/s?[%d%.]+$"))
            if id and id >= 1 and id <= 2147483647 and Exists(id) then
                local key = string_format("%.0f", id)
                if not seen[key] then keys[#keys + 1], seen[key] = key, true end
            else
                skipped = skipped + 1
            end
        end
    end
    return keys, skipped
end

---------------------------------------------------------------- Selling's

-- Whether an item is removed from Selling (FRV-1342)
function FM.SellRemoved(key)
    local set = FM.GetSettings().sellRemoved
    return type(set) == "table" and next(set) ~= nil and set[key] == true
end
