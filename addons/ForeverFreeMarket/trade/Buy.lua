local _, FM = ...

-- The Buy tab's logic (FRV-97; ui/buy/ draws it): its lists, the name search over Forever Free Market's own data and
-- the AH's browse answer, the search history, what the bar's units take from the listings, and which items Check all
-- asks the search queue for next. Nothing of Auctionator's code is used.
--   * Lists (FM.BuyGroups), each a list of groups of items { key, need, upTo; an Upgrades row's also bonus (its "of the
--     ..."), name and price }:
--       Plan: one group per pick of the plan shown (not the picks out of its scope): its AH purchases with what is
--         still to buy (FM.PickBuysLeft) and the plan's max price; vendor and bag materials are none of them. A
--         material two picks share is in both groups, each with its own units. First in it the pattern of a recipe to learn
--         while the AH sells it, without a number: the plan's purchases and sums do not count it (FRV-1333)
--       Flips: the Flip tab's AH flip rows (its filters too), their units and the price they buy up to
--       Disenchant (FRV-1327, trade/BuyDisenchant.lua): the gear listed for less than its materials sell for, up to that;
--         only with an enchanter (FM.BuyListOffered)
--       Favorites, Watchlist: no number; an item's price watch gives its "Drops to" price as Up to
--       Selection: what a click on a row or its menu's "Show on Buy tab" sent (that row's shopping list; a pick's and a
--         flip's with its units and price, an Upgrades row's one piece of its variant, FRV-503). A pick's numbers are the
--         plan's at every draw, as on Plan, while the plan shown has the pick (FRV-897); all others are a copy
--       A named list ("list:<id>", FRV-500, trade/BuyLists.lua): its items with the numbers and prices saved with them,
--         else an item's watch price as Up to; an ignored item stays in it
--       All items ("search"; named Search until 1.223): with an empty search box and no filter every item of the latest
--         snapshot (FM.BuyIsAll, trade/BuyAll.lua); else the items whose name holds the search box's text, from the names Forever Free Market knows (at once),
--         and what one browse query of the AH found (FM.BuyBrowse: C_AuctionHouse.SendBrowseQuery, its answer by
--         AUCTION_HOUSE_BROWSE_RESULTS_UPDATED / _ADDED and GetBrowseResults). A search narrowed by a category, a level
--         range or a filter (FRV-732) lists the AH's answer alone: the names known tell none of that. Each "of the ..."
--         variant the AH answers is an item of its own (its key's bonus, scan/VariantKeys.lua)
--   * The search's filter (B.filter, this session): { path = the category's names from the top ({ "Armor", "Plate" }; nil:
--     all), min, max (levels, 0: none), usable, off = { [quality] = true } (0 to 4; 4, Epic, stands for the better ones
--     too) }. The category is looked up by its names in Blizzard's AuctionCategories whenever it is needed, read only
--   * A long answer comes in batches: the rest is asked for as the list is scrolled to its end (FM.BuyBrowseMore)
--   * The search history: the last HISTORY_MAX searches, newest first, for the account (settings.buyHistory): the text, or
--     for a narrowed one a filter's table with its text
--   * FM.BuyTake: what the bar's units take from a ladder of others, cheapest first, up to its price and your gold
--   * FM.BuyBought: units you just bought leave the Need of Flips and of the Selection they were bought from (the plan's
--     picks count their own)
--   * FM.BuyOpenInAH: the item on Blizzard's own Buy page, after the game blocked a purchase from here (FRV-496)
--   * FM.BuyCheckAllNext: which rows of the list Check all asks the search queue for next (FRV-729)

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local math_min = math.min
local math_max = math.max
local math_floor = math.floor
local string_lower = string.lower
local string_find = string.find
local table_sort = table.sort

local LISTS = { "search", "plan", "flips", "disenchant", "favs", "watch", "selection" } -- in the order of the List menu
local LIST_NAMES = { search = "All items", plan = "Plan", flips = "Flips", disenchant = "Disenchant", favs = "Favorites",
    watch = "Watchlist", selection = "Selection" }
FM.BUY_LISTS, FM.BUY_LIST_NAMES = LISTS, LIST_NAMES

-- Whether the tab has this list of its own now: Disenchant needs an enchanter among your characters
function FM.BuyListOffered(id)
    return LIST_NAMES[id] ~= nil and (id ~= "disenchant" or FM.HasEnchanter ~= nil and FM.HasEnchanter())
end

local HISTORY_MAX = 30 -- the search texts kept
local SEARCH_MAX = 200 -- the most items the name search lists

-- selection = { title, items, pick = { key, flip } of the pick it was sent for } sent from a row's menu; browse = the browse query sent last ({ text, narrow (it had a filter),
-- at, t, mine, keys = { [key] = { min, qty } }, rows = { { key, bonus, itemKey, min, qty }, ... } in the AH's order, byId =
-- these by key and bonus, full (all of it came), asked (when more was asked for), answered, failed (no answer
-- came: "Press Search again") }): mine = no other browse query came
-- after it; filter: above; flips[key] = { n, live, part }: units bought since
-- those answers, which the Flip tab's units do not know of yet
local B = { selection = nil, browse = nil, filter = {}, flips = {} }
FM.buyData = B -- for the tests

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Name(key)
    return FM.GetName and FM.GetName(key) or tostring(key)
end

---------------------------------------------------------------- the lists

-- A pick's AH purchases with what is still to buy and its max prices (a material listed twice summed up); second value
-- the same by key
local function PickItems(pick)
    local items, at = {}, {}
    for _, b in ipairs(FM.PickBuysLeft and FM.PickBuysLeft(pick) or {}) do
        if type(b.key) == "string" then
            local need = IsNumber(b.ah) and math_max(0, b.ah) or 0
            local top = IsNumber(b.top) and b.top or nil
            local item = at[b.key]
            if item then
                item.need = item.need + need
                if top and (not item.upTo or top > item.upTo) then item.upTo = top end
            else
                item = { key = b.key, need = need, upTo = top }
                at[b.key] = item
                items[#items + 1] = item
            end
        end
    end
    return items, at
end

-- The item of a recipe's pattern (FRV-1333), first in its group: cheaper = who sells or teaches it for less
local function PatternItem(key, cheaper)
    return { key = key, pattern = true, cheaper = cheaper }
end

-- The plan's picks in its scope, each a group of its AH purchases, and the pattern of its recipe
local function PlanGroups()
    local groups = {}
    local trade = FM.trade
    local picks = type(trade) == "table" and type(trade.picks) == "table" and trade.picks or {}
    local n = 0
    for _, pick in ipairs(picks) do
        if type(pick) == "table" and not pick.extra and not pick.hiddenNow and type(pick.key) == "string" then
            n = n + 1
            local items, at = PickItems(pick)
            local pattern, of
            if FM.PickPattern then pattern, of = FM.PickPattern(pick) end
            if pattern and not at[pattern] then table.insert(items, 1, PatternItem(pattern, FM.PatternCheaper(of))) end
            if items[1] then
                groups[#groups + 1] = { id = "pick:" .. pick.key, title = string.format("Pick %d: %s", n, Name(pick.key)),
                    items = items }
            end
        end
    end
    return groups
end

-- The Flip tab's rows as it lists them (its filters, ui/table/Render.lua FM.TableTabRows), else the pass's AH flips
local function FlipRows()
    if FM.TableTabRows then
        local ok, rows = pcall(FM.TableTabRows, "flips")
        if ok and type(rows) == "table" then return rows end
    end
    local trade = FM.trade
    return type(trade) == "table" and type(trade.flips) == "table" and trade.flips or {}
end

local function FlipGroups()
    local items, at = {}, {}
    for _, row in ipairs(FlipRows()) do
        if type(row) == "table" and row.kind ~= "vendor" and type(row.key) == "string" and not FM.IsExcluded(row.key) then
            local need = IsNumber(row.units) and row.units or 0
            local top = IsNumber(row.top) and row.top or nil
            local item = at[row.key]
            if item then
                item.need = item.need + need
                if top and (not item.upTo or top > item.upTo) then item.upTo = top end
            else
                item = { key = row.key, need = need, upTo = top }
                at[row.key] = item
                items[#items + 1] = item
            end
        end
    end
    for key, bought in pairs(B.flips) do
        -- an answer asked for after them: the flip's units are what is left now
        local sent = FM.AnswerSent(FM.live and FM.live[key])
        local part = FM.AnswerSent(FM.livePartial and FM.livePartial[key])
        if part and (not sent or part > sent) then sent = part end
        local n = FM.BoughtAfter(bought, sent)
        if n < 1 then
            B.flips[key] = nil
        elseif at[key] then
            at[key].need = math_max(0, at[key].need - n)
        end
    end
    return items[1] and { { id = "flips", title = "Flips", items = items } } or {}
end

-- An item's "Drops to" price of its watch, nil without one
local function DropsTo(key)
    local w = FM.WatchOf and FM.WatchOf(key)
    return type(w) == "table" and IsNumber(w.d) and w.d or nil
end

-- A set of keys as one group sorted by name: no number, a watch's Drops to as Up to
local function SetGroup(id, title, set, keepIgnored)
    local keys = {}
    for key, on in pairs(type(set) == "table" and set or {}) do
        if on and type(key) == "string" and (keepIgnored or not FM.IsExcluded(key)) then keys[#keys + 1] = key end
    end
    table_sort(keys, function(a, b) return Name(a) < Name(b) end)
    local items = {}
    for _, key in ipairs(keys) do items[#items + 1] = { key = key, upTo = DropsTo(key) } end
    return items[1] and { { id = id, title = title, items = items } } or {}
end

-- A named list (FRV-500): its items with their own numbers, a watch's Drops to as Up to where none is saved
local function NamedGroup(id)
    local items = FM.BuyListItems(id)
    for _, item in ipairs(items) do item.upTo = item.upTo or DropsTo(item.key) end
    return items[1] and { { id = id, title = FM.BuyListName(id), items = items } } or {}
end

local function WatchSet()
    local r = FM.R and FM.R()
    local set = {}
    for key, w in pairs(r and type(r.watchlist) == "table" and r.watchlist or {}) do
        if type(w) == "table" then set[key] = true end
    end
    return set
end

-- The items whose name holds text (any case): the names Forever Free Market knows (R.names), sorted by name, at most
-- SEARCH_MAX; nil text or "" finds nothing
function FM.BuyNameSearch(text)
    if type(text) ~= "string" then return {} end
    local needle = string_lower(strtrim and strtrim(text) or text)
    if needle == "" then return {} end
    local r = FM.R and FM.R()
    local found = {}
    for key, name in pairs(r and type(r.names) == "table" and r.names or {}) do
        if type(key) == "string" and type(name) == "string" and string_find(string_lower(name), needle, 1, true) then
            found[#found + 1] = key
        end
    end
    table_sort(found, function(a, b)
        local na, nb = Name(a), Name(b)
        if na ~= nb then return na < nb end
        return a < b
    end)
    for i = #found, SEARCH_MAX + 1, -1 do found[i] = nil end
    return found
end

-- The items of exact names (any case): name in lower case -> key; false for a name two items share
function FM.BuyNamedItems(texts)
    local wanted, found = {}, {}
    for _, text in ipairs(texts) do wanted[string_lower(text)] = true end
    local r = FM.R and FM.R()
    for key, name in pairs(r and type(r.names) == "table" and r.names or {}) do
        local lower = type(key) == "string" and type(name) == "string" and string_lower(name)
        if lower and wanted[lower] then found[lower] = found[lower] == nil and key end
    end
    return found
end

-- A row of the browse answer as an item of the list: one variant with the name the client gives its key
local function BrowseItem(row)
    local item = { key = row.key, upTo = DropsTo(row.key) }
    if row.bonus then
        item.bonus, item.price = row.bonus, row.min
        item.name = FM.ItemKeyName(row.itemKey) or Name(row.key)
    end
    return item
end

-- Whether All items lists every item of the latest snapshot: no text in the search box, no category, level or filter
function FM.BuyIsAll(text)
    return (type(text) ~= "string" or (strtrim and strtrim(text) or text) == "") and not FM.BuyNarrow(B.filter)
end

-- All items with something searched: of a narrowed search what the AH answered; else the name search, then what the browse query of this
-- text found that it lacks. An item whose variants the AH answered is listed by them
local function SearchGroups(text)
    local needle = type(text) == "string" and string_lower(strtrim and strtrim(text) or text) or ""
    local browse = B.browse
    if not (browse and browse.text == needle) then browse = nil end
    local items = {}
    if browse and browse.narrow then
        for _, row in ipairs(browse.rows) do items[#items + 1] = BrowseItem(row) end
    elseif browse or not FM.BuyNarrow(B.filter) then
        local variants, more, seen = {}, {}, {}
        for _, row in ipairs(browse and browse.rows or {}) do
            if row.bonus then variants[row.key] = {} end
        end
        for _, row in ipairs(browse and browse.rows or {}) do
            if variants[row.key] then table.insert(variants[row.key], row) end
        end
        local keys = FM.BuyNameSearch(text)
        for _, key in ipairs(keys) do seen[key] = true end
        for key in pairs(browse and needle ~= "" and browse.keys or {}) do
            if not seen[key] then more[#more + 1] = key end
        end
        table_sort(more, function(a, b) return Name(a) < Name(b) end)
        for _, key in ipairs(more) do keys[#keys + 1] = key end
        for _, key in ipairs(keys) do
            for _, row in ipairs(variants[key] or { { key = key } }) do items[#items + 1] = BrowseItem(row) end
        end
    end
    return items[1] and { { id = "search", title = LIST_NAMES.search, items = items } } or {}
end

-- The Selection's items: a pick's with what the pick still buys now, whoever bought the rest (the sniper, Blizzard's buy
-- window; FRV-897), while the plan shown has it: a new plan's pick of the item too (a flip is no craft of it). Second
-- value whether it has; else the numbers are the last ones known
local function SelectionItems(sel)
    -- a recipe's pattern bought by now: nothing left of it (FRV-1333)
    for _, item in ipairs(sel.items) do
        if item.craft and FM.PatternHeld(item.craft) then item.need = 0 end
    end
    local trade, of = FM.trade, sel.pick
    for _, pick in ipairs(of and type(trade) == "table" and type(trade.picks) == "table" and trade.picks or {}) do
        if type(pick) == "table" and pick.key == of.key and (pick.kind == "flip") == of.flip then
            local _, at = PickItems(pick)
            for _, item in ipairs(sel.items) do
                local buys = at[item.key]
                if buys then
                    item.need, item.upTo, item.ofPick = buys.need, buys.upTo or item.upTo, true
                elseif item.ofPick then
                    item.need = 0 -- the pick buys none of it any more
                end
            end
            return sel.items, true
        end
    end
    return sel.items, false
end

-- The groups of a list ({ { id, title, items = { { key, need, upTo } } } }); text: the search box's (Search)
function FM.BuyGroups(listId, text)
    if listId == "plan" then return PlanGroups() end
    if listId == "flips" then return FlipGroups() end
    if listId == "disenchant" then return FM.BuyDisenchantGroups(FM.BuyDisenchantRead) end
    if listId == "favs" then return SetGroup("favs", "Favorites", FM.GetSettings().favorites) end
    if listId == "watch" then return SetGroup("watch", "Watchlist", WatchSet(), true) end
    if listId == "selection" then
        local sel = B.selection
        if not (sel and sel.items and sel.items[1]) then return {} end
        return { { id = "selection", title = sel.title or "Selection", items = (SelectionItems(sel)) } }
    end
    if listId == "search" then return SearchGroups(text) end
    return NamedGroup(listId)
end

-- A row sent here (a click at the AH or "Show on Buy tab", ui/table/Actions.lua): keys (item keys or { key, name, need,
-- upTo, bonus, price }) become the Selection list, titled after the row; a pick's (pick: its row) with what is still to
-- buy and its max prices; the recipe's pattern among them (keys.pattern, FM.ShoppingList) first. Two variants of one item
-- are two rows, the same one twice (a set's two rings) is one
function FM.BuySetSelection(title, keys, pick)
    local need = {}
    if type(pick) == "table" then need = select(2, PickItems(pick)) end
    local items, seen = {}, {}
    for _, k in ipairs(type(keys) == "table" and keys or {}) do
        local sent = type(k) == "table" and k or { key = k }
        local key = sent.key
        if type(key) == "string" then
            local id = key .. ":" .. tostring(sent.bonus)
            local item = seen[id]
            if item then
                if item.need and IsNumber(sent.need) then item.need = item.need + sent.need end
            else
                local e = need[key] or sent
                local pattern = type(keys.pattern) == "table" and keys.pattern.key == key and keys.pattern or nil
                item = { key = key, pattern = pattern and true, cheaper = pattern and pattern.cheaper, craft = pattern and pattern.craft,
                    need = IsNumber(e.need) and e.need or nil, upTo = (IsNumber(e.upTo) and e.upTo) or DropsTo(key),
                    bonus = sent.bonus, name = sent.bonus and sent.name or nil, price = sent.bonus and sent.price or nil,
                    ofPick = need[key] ~= nil or nil }
                seen[id] = item
                items[#items + 1] = item
            end
        end
    end
    B.selection = { title = title, items = items,
        pick = type(pick) == "table" and { key = pick.key, flip = pick.kind == "flip" } or nil }
    return #items
end

-- Units of an item (of this variant) just bought on the tab: Flips' and Disenchant's Need follows at once, and that of the Selection or the
-- named list they were bought from (group: the row's). The plan's groups, and the Selection of a pick the plan shown has,
-- count the purchases themselves (FM.PickBuysLeft)
function FM.BuyBought(key, units, bonus, group)
    if group then FM.BuyListBought(group, key, units, bonus) end
    if group == "selection" and B.selection then
        local items, counted = SelectionItems(B.selection)
        for _, item in ipairs(counted and {} or items) do
            if item.key == key and item.bonus == bonus and item.need then item.need = math_max(0, item.need - units) end
        end
    end
    if FM.BuyDisenchantBought then FM.BuyDisenchantBought(key, units, bonus) end
    B.flips[key] = B.flips[key] or {}
    table.insert(B.flips[key], { at = GetTime(), n = units })
end

---------------------------------------------------------------- the search's category and filters (FRV-732)

local QUALITIES = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic" }
local BEST = 4 -- Epic: Legendary and Artifact go with it

-- The filter of the search as the controls have it (the table itself)
function FM.BuyFilter()
    return B.filter
end

-- Whether a filter leaves anything out
function FM.BuyNarrow(filter)
    return filter.path ~= nil or (filter.min or 0) > 0 or (filter.max or 0) > 0 or filter.usable == true
        or filter.off ~= nil and next(filter.off) ~= nil
end

-- A copy with only what a filter holds (a saved one may be of anybody's making)
local function CopyFilter(from)
    local out = {}
    if type(from) ~= "table" then return out end
    for _, name in ipairs(type(from.path) == "table" and from.path or {}) do
        if type(name) ~= "string" then break end
        out.path = out.path or {}
        out.path[#out.path + 1] = name
    end
    for _, field in ipairs({ "min", "max" }) do
        if IsNumber(from[field]) and from[field] > 0 then out[field] = math_floor(from[field]) end
    end
    if from.usable == true then out.usable = true end
    for quality = 0, BEST do
        if type(from.off) == "table" and from.off[quality] == true then
            out.off = out.off or {}
            out.off[quality] = true
        end
    end
    return out
end

function FM.BuySetFilter(filter)
    B.filter = CopyFilter(filter)
end

-- Blizzard's categories as they are now ({} while its Auction House is not loaded), without the WoW Token's, which no
-- browse query asks for. Read only: nothing is written into them or kept of them
local function Categories(of)
    local list = of and of.subCategories
    if not of then list = _G.AuctionCategories end
    local out = {}
    for _, category in ipairs(type(list) == "table" and list or {}) do
        local token = type(category.flags) == "table" and category.flags.WOW_TOKEN_FLAG
        if type(category.name) == "string" and not token then out[#out + 1] = category end
    end
    return out
end
FM.BuyCategories = Categories

-- The category of these names from the top, nil when there is none now
local function CategoryOf(path)
    local category
    for _, name in ipairs(path) do
        local found
        for _, sub in ipairs(Categories(category)) do
            if sub.name == name then
                found = sub
                break
            end
        end
        if not found then return nil end
        category = found
    end
    return category
end

-- The browse query of a text and a filter, built as Blizzard's does (AuctionHouseFrameMixin:SendBrowseQueryInternal): the
-- category's item classes, its implicit filter after the checked ones, the level range. nil and why when it asks for nothing
function FM.BuyQuery(text, filter, sorts)
    if text == "" and not filter.path then return nil, "type a name or choose a category" end
    local query = FM.BrowseQuery(text, sorts)
    local enum = Enum and Enum.AuctionHouseFilter or {}
    local filters = {}
    if filter.usable then filters[1] = enum.UsableOnly or 2 end
    for i, quality in ipairs(query.filters) do -- (Poor is the first)
        if not (filter.off and filter.off[math_min(i - 1, BEST)]) then filters[#filters + 1] = quality end
    end
    if #filters == (filter.usable and 1 or 0) then return nil, "no quality is checked in Filter" end
    query.filters = filters
    local min, max = filter.min or 0, filter.max or 0
    if max > 0 and min > max then min, max = max, min end
    query.minLevel, query.maxLevel = min, max
    if filter.path then
        local category = CategoryOf(filter.path)
        if not category then return nil, "it has no category " .. table.concat(filter.path, " > ") .. " now" end
        if category.implicitFilter then filters[#filters + 1] = category.implicitFilter end
        if type(category.filters) == "table" then
            query.itemClassFilters = {}
            for i, of in ipairs(category.filters) do
                query.itemClassFilters[i] = { classID = of.classID, subClassID = of.subClassID, inventoryType = of.inventoryType }
            end
        end
    end
    return query
end

-- A filter's levels, "level 20 to 30", "level 20 and up", "up to level 30"; nil without any
local function LevelText(filter)
    local min, max = filter.min or 0, filter.max or 0
    if max > 0 and min > max then min, max = max, min end
    if min > 0 and max > 0 then return "level " .. min .. " to " .. max end
    if min > 0 then return "level " .. min .. " and up" end
    return max > 0 and "up to level " .. max or nil
end

-- A search as Recent shows it: "silver", "Armor > Plate: silver", "Armor > Plate (level 20 to 30, usable only, no Poor)"
function FM.BuySearchText(search)
    if type(search) == "string" then return search end
    local text, filter = type(search.text) == "string" and search.text or "", CopyFilter(search)
    local path = filter.path and table.concat(filter.path, " > ")
    local out = path and (text ~= "" and path .. ": " .. text or path) or text
    local more = { LevelText(filter) }
    if filter.usable then more[#more + 1] = "usable only" end
    for quality = 0, BEST do
        if filter.off and filter.off[quality] then more[#more + 1] = "no " .. QUALITIES[quality] end
    end
    return out .. (more[1] and " (" .. table.concat(more, ", ") .. ")" or "")
end
FM.BUY_QUALITIES = QUALITIES

---------------------------------------------------------------- the search history

-- The saved searches, newest first (a table, never nil): texts, and tables { text, path, min, max, usable, off }
function FM.BuyHistory()
    local s = FM.GetSettings()
    if not FM.db then
        B.history = B.history or {}
        return B.history
    end
    if type(s.buyHistory) ~= "table" then s.buyHistory = {} end
    return s.buyHistory
end

-- A search goes first in the history (the same one in another case once), at most HISTORY_MAX kept; filter: nil for none
function FM.BuyRemember(text, filter)
    if type(text) ~= "string" then return false end
    text = strtrim and strtrim(text) or text
    filter = CopyFilter(filter)
    if text == "" and not filter.path then return false end
    local search = text
    if FM.BuyNarrow(filter) then
        filter.text = text
        search = filter
    end
    local list = FM.BuyHistory()
    local lower = string_lower(FM.BuySearchText(search))
    for i = #list, 1, -1 do
        local old = list[i]
        if type(old) ~= "string" and type(old) ~= "table" or string_lower(FM.BuySearchText(old)) == lower then table.remove(list, i) end
    end
    table.insert(list, 1, search)
    for i = #list, HISTORY_MAX + 1, -1 do list[i] = nil end
    return true
end

---------------------------------------------------------------- the browse query

local SORTS
local function Sorts()
    if not SORTS then
        local E = Enum and Enum.AuctionHouseSortOrder
        SORTS = { { sortOrder = E and E.Price or 0, reverseSort = false }, { sortOrder = E and E.Name or 1, reverseSort = false } }
    end
    return SORTS
end

local sending = false -- our own SendBrowseQuery is on the stack (its hook below tells ours from anyone else's)

-- Why a browse query may not go out now (nil = it may)
function FM.BuyBrowseHeld()
    if not FM.ahOpen then return "the AH is closed" end
    if FM.SearchDeepScanBusy and FM.SearchDeepScanBusy() then return "a deep scan" end
    local ah = C_AuctionHouse
    if not (ah and ah.SendBrowseQuery and ah.GetBrowseResults) then return "no browse search" end
    if ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then return "the AH's throttle" end
    return nil
end

local ANSWER_WAIT = 10 -- seconds without an answer to a browse query until the list says so

-- The browse query got no answer: the list says to press Search again (one that comes later still counts)
local function NoAnswer(browse)
    if not browse or browse ~= B.browse or not browse.mine or browse.answered or browse.failed then return end
    browse.failed = true
    if FM.BuyBrowsed then FM.BuyBrowsed() end
end

-- One browse query of the AH for the text (the item names that hold it) and the filter, its answer added to the Search
-- list; true when it went out, else false and why
function FM.BuyBrowse(text)
    if type(text) ~= "string" then return false, "no text" end
    text = strtrim and strtrim(text) or text
    local query, no = FM.BuyQuery(text, B.filter, Sorts())
    if not query then return false, no end
    local why = FM.BuyBrowseHeld()
    if why then return false, why end
    B.browse = { text = string_lower(text), narrow = FM.BuyNarrow(B.filter), at = GetTime(), t = FM.Now(), mine = true, keys = {},
        rows = {}, byId = {} }
    sending = true
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, query)
    sending = false
    if not ok then
        B.browse = nil
        return false, "the AH refused it"
    end
    local browse = B.browse
    C_Timer.After(ANSWER_WAIT, function() NoAnswer(browse) end)
    return true
end

-- A row added to what the list shows of the answer: each variant by itself, the same one at two item levels once
local function AddRow(browse, key, itemKey, min, qty)
    local bonus = FM.VariantBonus and FM.VariantBonus(itemKey) or nil
    local id = key .. "|" .. (bonus or "")
    local row = browse.byId[id]
    if not row then
        row = { key = key, bonus = bonus, itemKey = itemKey, qty = 0 }
        browse.byId[id] = row
        browse.rows[#browse.rows + 1] = row
    end
    if min and (not row.min or min < row.min) then row.min = min end
    row.qty = row.qty + qty
end

-- The rows of a browse answer into the browse query's keys: every quality and variant of an item ID is one key, its
-- cheapest listing and all its units; and into its rows, one per variant. full: every row so far (GetBrowseResults; the keys
-- start again), else the rows a later batch added (AUCTION_HOUSE_BROWSE_RESULTS_ADDED). Returns how many new keys it added
function FM.BuyBrowseRows(rows, full)
    local browse = B.browse
    if not (browse and browse.mine) then return 0 end
    if full then browse.keys, browse.rows, browse.byId = {}, {}, {} end
    local n = 0
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local itemKey = type(row) == "table" and row.itemKey
        local id = type(itemKey) == "table" and itemKey.itemID
        if IsNumber(id) then
            local key = tostring(id)
            local e = browse.keys[key]
            if not e then
                e = { qty = 0 }
                browse.keys[key] = e
                n = n + 1
            end
            local min = IsNumber(row.minPrice) and row.minPrice > 0 and row.minPrice or nil
            local qty = IsNumber(row.totalQuantity) and row.totalQuantity or 0
            if min and (not e.min or min < e.min) then e.min = min end
            e.qty = e.qty + qty
            AddRow(browse, key, itemKey, min, qty)
        end
    end
    browse.answered, browse.asked, browse.failed = true, nil, nil
    local ok, all = pcall(function() return C_AuctionHouse.HasFullBrowseResults() end)
    browse.full = not ok or FM.IsSecret(all) or all ~= false -- (not told: nothing more is asked for)
    if FM.BuyBrowsed then FM.BuyBrowsed() end
    return n
end

-- What the browse answer said of an item, or of one variant of it (bonus): { min, qty }, nil when it did not list it; second
-- value when the search went out
function FM.BuyBrowseOf(key, bonus)
    local browse = B.browse
    if not browse then return nil end
    return bonus and browse.byId[key .. "|" .. bonus] or not bonus and browse.keys[key] or nil, browse.t
end

-- How the answer of the list's search stands: "asked" (on its way), "failed" (none came), "more" (longer than what came), "all"; nil without
-- one for this text, or once another browse query took its place before its end
function FM.BuyBrowseState(text)
    local browse = B.browse
    if not browse or browse.text ~= string_lower(strtrim and strtrim(text) or text) then return nil end
    if browse.full then return "all" end
    if not browse.mine then return nil end
    return browse.answered and "more" or browse.failed and "failed" or "asked"
end

-- Whether the list's answer is a narrowed search's: the list is it alone
function FM.BuyBrowseNarrow()
    return B.browse ~= nil and B.browse.narrow
end

local MORE_WAIT = 5 -- seconds without the next batch: it may be asked for again

-- The list is scrolled to its end: the next batch of a longer answer, as Blizzard's list asks for it. true when it went out
function FM.BuyBrowseMore()
    local browse, ah = B.browse, C_AuctionHouse
    if not (browse and browse.mine and browse.answered and not browse.full and ah.RequestMoreBrowseResults) then return false end
    if browse.asked and GetTime() - browse.asked < MORE_WAIT or FM.BuyBrowseHeld() then return false end
    browse.asked = GetTime()
    return (pcall(ah.RequestMoreBrowseResults))
end

local browseHooked = false
local function HookBrowse()
    local ah = C_AuctionHouse
    if browseHooked or not (ah and ah.SendBrowseQuery and hooksecurefunc) then return end
    browseHooked = true
    -- anyone else's browse query (Blizzard's search bar, another AddOn, the search queue's): its answer is not ours
    for _, name in ipairs({ "SendBrowseQuery", "SearchForFavorites", "SearchForItemKeys" }) do
        if ah[name] then
            hooksecurefunc(ah, name, function()
                if not sending and B.browse then B.browse.mine = false end
            end)
        end
    end
end

FM.On("AUCTION_HOUSE_SHOW", HookBrowse)

FM.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
    local browse = B.browse
    local ah = C_AuctionHouse
    if not (browse and browse.mine and ah and ah.GetBrowseResults) then return end
    local ok, rows = pcall(ah.GetBrowseResults)
    if ok then FM.BuyBrowseRows(rows, true) end
end)

-- (it can answer another request too: the search's own answer, should it come after all, still counts)
FM.On("AUCTION_HOUSE_BROWSE_FAILURE", function() NoAnswer(B.browse) end)

FM.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added)
    FM.BuyBrowseRows(added, false)
end)

-- The client loaded a key's data: a variant's row gets its name
FM.On("ITEM_KEY_ITEM_INFO_RECEIVED", function(itemID)
    local browse = B.browse
    if browse and IsNumber(itemID) and browse.keys[tostring(itemID)] and FM.BuyBrowsed then FM.BuyBrowsed() end
end)

-- One item on Blizzard's own Buy page: C_AuctionHouse.SearchForItemKeys with its item keys (FM.BrowseKeys), whose answer
-- Blizzard's browse list shows (seen in game, FRV-47). Nothing of AuctionHouseFrame is called, so the player opens that
-- page themselves. true when the search went out
function FM.BuyOpenInAH(key)
    local ah = C_AuctionHouse
    local id = FM.ItemIDFromKey(key)
    if not (id and FM.ahOpen and ah and ah.SearchForItemKeys and ah.MakeItemKey) then return false end
    local itemKeys = FM.BrowseKeys(id)
    return itemKeys[1] ~= nil and (pcall(ah.SearchForItemKeys, itemKeys, Sorts())) or false
end

---------------------------------------------------------------- the bar and the queue

-- What units take from a ladder of others ({ { unit, qty } } cheapest first) up to upTo (nil: any price) and for at most
-- gold copper (nil: any): { units (taken), total, avg, levels (how many levels it reaches), last (the price of the last
-- unit taken), short (units it could not take), poor (true: the gold ended it) }
function FM.BuyTake(ladder, units, upTo, gold)
    local want = IsNumber(units) and math_max(0, units) or 0
    local out = { units = 0, total = 0, avg = nil, levels = 0, last = nil, short = 0 }
    for _, level in ipairs(type(ladder) == "table" and ladder or {}) do
        if out.units >= want then break end
        local unit, qty = level[1], level[2]
        if not (IsNumber(unit) and IsNumber(qty)) then break end
        if upTo and unit > upTo then break end
        local take = math_min(qty, want - out.units)
        if gold and unit > 0 and out.total + take * unit > gold then
            take = math_floor((gold - out.total) / unit)
            out.poor = true
        end
        if take > 0 then
            out.units = out.units + take
            out.total = out.total + take * unit
            out.levels = out.levels + 1
            out.last = unit
        end
        if out.poor then break end
    end
    out.short = want - out.units
    if out.units > 0 then out.avg = out.total / out.units end
    return out
end

-- Check all (FRV-729): the next keys to ask the search queue for, at most max of them. keys: those of the rows when it was
-- clicked, in their order; shown[key]: still in the list (a row that left it is not checked). state(key): "done" once its
-- check ended or an answer came since the click, "running", nil = not asked yet. Second value: how many are not done
function FM.BuyCheckAllNext(keys, shown, state, max)
    local out, left = {}, 0
    for _, key in ipairs(keys) do
        local is = not shown[key] and "done" or state(key)
        if is ~= "done" then
            left = left + 1
            if is == nil and #out < max then out[#out + 1] = key end
        end
    end
    return out, left
end
