local _, FM = ...

-- The Buy tab's logic (FRV-97; ui/Buy.lua draws it): its lists, the name search over Forever Marketplace's own data and
-- the AH's browse answer, the search history, what the bar's units take from the listings, and which items the search
-- queue checks next. Nothing of Auctionator's code is used.
--   * Lists (FM.BuyGroups), each a list of groups of items { key, need, upTo; an Upgrades row's also bonus (its "of the
--     ..."), name and price }:
--       Plan: one group per pick of the plan shown (not the picks out of its scope): its AH purchases with what is
--         still to buy (FM.PickBuysLeft) and the plan's max price; vendor and bag materials are none of them. A
--         material two picks share is in both groups, each with its own units
--       Flips: the Flip tab's AH flip rows (its filters too), their units and the price they buy up to
--       Favorites, Watchlist: no number; an item's price watch gives its "Drops to" price as Up to
--       Selection: what a click on a row or its menu's "Show on Buy tab" sent (that row's shopping list; a pick's and a
--         flip's with its units and price, an Upgrades row's one piece of its variant, FRV-503)
--       Search: the items whose name holds the search box's text, from the names Forever Marketplace knows (at once),
--         and what one browse query of the AH found (FM.BuyBrowse: C_AuctionHouse.SendBrowseQuery, its answer by
--         AUCTION_HOUSE_BROWSE_RESULTS_UPDATED / _ADDED and GetBrowseResults)
--   * The search history: the last HISTORY_MAX texts searched, newest first, for the account (settings.buyHistory)
--   * FM.BuyTake: what the bar's units take from a ladder of others, cheapest first, up to its price and your gold
--   * FM.BuyBought: units you just bought leave the Need of Selection and Flips (the plan's picks count their own)
--   * FM.BuyOpenInAH: the item on Blizzard's own Buy page, after the game blocked a purchase from here (FRV-496)
--   * FM.BuyQueueOrder: the selected row first, then the list's order; an item checked live less than RECHECK seconds
--     ago waits (Refresh checks the selected one at once)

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

local LISTS = { "plan", "flips", "favs", "watch", "selection", "search" }
local LIST_NAMES = { plan = "Plan", flips = "Flips", favs = "Favorites", watch = "Watchlist", selection = "Selection",
    search = "Search" }
FM.BUY_LISTS, FM.BUY_LIST_NAMES = LISTS, LIST_NAMES

local HISTORY_MAX = 30 -- the search texts kept
local SEARCH_MAX = 200 -- the most items the name search lists
local RECHECK = 60     -- seconds before an item is checked live again
FM.BUY_RECHECK = RECHECK

-- selection = { title, items } sent from a row's menu; browse = the browse query sent last ({ text, at, mine, keys =
-- { [key] = { min, qty } } }): mine = no other browse query came after it; flips[key] = { n, live, part }: units bought since
-- those answers, which the Flip tab's units do not know of yet
local B = { selection = nil, browse = nil, flips = {} }
FM.buyData = B -- for the tests

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Name(key)
    return FM.GetName and FM.GetName(key) or tostring(key)
end

---------------------------------------------------------------- the lists

-- The plan's picks in its scope, each a group of its AH purchases (a material listed twice summed up)
local function PlanGroups()
    local groups = {}
    local trade = FM.trade
    local picks = type(trade) == "table" and type(trade.picks) == "table" and trade.picks or {}
    local n = 0
    for _, pick in ipairs(picks) do
        if type(pick) == "table" and not pick.extra and not pick.hiddenNow and type(pick.key) == "string" then
            n = n + 1
            local left = FM.PickBuysLeft and FM.PickBuysLeft(pick) or {}
            local items, at = {}, {}
            for _, b in ipairs(left) do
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
        if bought.live ~= (FM.live and FM.live[key]) or bought.part ~= (FM.livePartial and FM.livePartial[key]) then
            B.flips[key] = nil -- a newer answer: the flip's units are what is left now
        elseif at[key] then
            at[key].need = math_max(0, at[key].need - bought.n)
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

local function WatchSet()
    local r = FM.R and FM.R()
    local set = {}
    for key, w in pairs(r and type(r.watchlist) == "table" and r.watchlist or {}) do
        if type(w) == "table" then set[key] = true end
    end
    return set
end

-- The items whose name holds text (any case): the names Forever Marketplace knows (R.names), sorted by name, at most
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

-- The Search list: the name search, then what the browse query of this text found that it lacks
local function SearchGroups(text)
    local keys, seen = {}, {}
    for _, key in ipairs(FM.BuyNameSearch(text)) do
        seen[key] = true
        keys[#keys + 1] = key
    end
    local browse = B.browse
    local needle = type(text) == "string" and string_lower(strtrim and strtrim(text) or text) or ""
    if browse and needle ~= "" and browse.text == needle and type(browse.keys) == "table" then
        local more = {}
        for key in pairs(browse.keys) do
            if not seen[key] then more[#more + 1] = key end
        end
        table_sort(more, function(a, b) return Name(a) < Name(b) end)
        for _, key in ipairs(more) do keys[#keys + 1] = key end
    end
    local items = {}
    for _, key in ipairs(keys) do items[#items + 1] = { key = key, upTo = DropsTo(key) } end
    return items[1] and { { id = "search", title = "Search", items = items } } or {}
end

-- The groups of a list ({ { id, title, items = { { key, need, upTo } } } }); text: the search box's (Search)
function FM.BuyGroups(listId, text)
    if listId == "plan" then return PlanGroups() end
    if listId == "flips" then return FlipGroups() end
    if listId == "favs" then return SetGroup("favs", "Favorites", FM.GetSettings().favorites) end
    if listId == "watch" then return SetGroup("watch", "Watchlist", WatchSet(), true) end
    if listId == "selection" then
        local sel = B.selection
        if not (sel and sel.items and sel.items[1]) then return {} end
        return { { id = "selection", title = sel.title or "Selection", items = sel.items } }
    end
    if listId == "search" then return SearchGroups(text) end
    return {}
end

-- A row sent here (a click at the AH or "Show on Buy tab", ui/table/Actions.lua): keys (item keys or { key, name, need,
-- upTo, bonus, price }) become the Selection list, titled after the row; a pick's (pick: its row) with what is still to
-- buy and its max prices. Two variants of one item are two rows, the same one twice (a set's two rings) is one
function FM.BuySetSelection(title, keys, pick)
    local need = {}
    if type(pick) == "table" and FM.PickBuysLeft then
        for _, b in ipairs(FM.PickBuysLeft(pick)) do
            if type(b.key) == "string" then
                local e = need[b.key] or { need = 0 }
                e.need = e.need + (IsNumber(b.ah) and b.ah or 0)
                if IsNumber(b.top) and (not e.upTo or b.top > e.upTo) then e.upTo = b.top end
                need[b.key] = e
            end
        end
    end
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
                item = { key = key, need = IsNumber(e.need) and e.need or nil, upTo = (IsNumber(e.upTo) and e.upTo) or DropsTo(key),
                    bonus = sent.bonus, name = sent.bonus and sent.name or nil, price = sent.bonus and sent.price or nil }
                seen[id] = item
                items[#items + 1] = item
            end
        end
    end
    B.selection = { title = title, items = items }
    return #items
end

-- Units of an item (of this variant) just bought on the tab: Selection's and Flips' Need follow at once. The plan's groups
-- count the purchase log themselves (FM.PickBuysLeft)
function FM.BuyBought(key, units, bonus)
    for _, item in ipairs(B.selection and B.selection.items or {}) do
        if item.key == key and item.bonus == bonus and item.need then item.need = math_max(0, item.need - units) end
    end
    local live, part = FM.live and FM.live[key], FM.livePartial and FM.livePartial[key]
    local was = B.flips[key]
    local n = was and was.live == live and was.part == part and was.n or 0
    B.flips[key] = { n = n + units, live = live, part = part }
end

---------------------------------------------------------------- the search history

-- The saved texts, newest first (a table, never nil)
function FM.BuyHistory()
    local s = FM.GetSettings()
    if not FM.db then
        B.history = B.history or {}
        return B.history
    end
    if type(s.buyHistory) ~= "table" then s.buyHistory = {} end
    return s.buyHistory
end

-- A text searched goes first in the history (the same text in another case once), at most HISTORY_MAX kept
function FM.BuyRemember(text)
    if type(text) ~= "string" then return false end
    text = strtrim and strtrim(text) or text
    if text == "" then return false end
    local list = FM.BuyHistory()
    local lower = string_lower(text)
    for i = #list, 1, -1 do
        if type(list[i]) ~= "string" or string_lower(list[i]) == lower then table.remove(list, i) end
    end
    table.insert(list, 1, text)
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

-- One browse query of the AH for the text (the item names that hold it, every quality, no level range), its answer
-- added to the Search list; true when it went out, else false and why
function FM.BuyBrowse(text)
    if type(text) ~= "string" then return false, "no text" end
    text = strtrim and strtrim(text) or text
    if text == "" then return false, "no text" end
    local why = FM.BuyBrowseHeld()
    if why then return false, why end
    B.browse = { text = string_lower(text), at = GetTime(), mine = true, keys = {} }
    sending = true
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, { searchString = text, sorts = Sorts() })
    sending = false
    if not ok then
        B.browse = nil
        return false, "the AH refused it"
    end
    return true
end

-- The rows of a browse answer into the browse query's keys: every quality and variant of an item ID is one key, its
-- cheapest listing and all its units. full: every row so far (GetBrowseResults; the keys start again), else the rows
-- a later batch added (AUCTION_HOUSE_BROWSE_RESULTS_ADDED). Returns how many new keys it added
function FM.BuyBrowseRows(rows, full)
    local browse = B.browse
    if not (browse and browse.mine) then return 0 end
    if full then browse.keys = {} end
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
            if IsNumber(row.minPrice) and row.minPrice > 0 and (not e.min or row.minPrice < e.min) then e.min = row.minPrice end
            if IsNumber(row.totalQuantity) then e.qty = e.qty + row.totalQuantity end
        end
    end
    if (n > 0 or full) and FM.BuyBrowsed then FM.BuyBrowsed() end
    return n
end

-- What the browse answer said of an item: { min, qty }, nil when it did not list it
function FM.BuyBrowseOf(key)
    local browse = B.browse
    return browse and browse.keys and browse.keys[key] or nil
end

local browseHooked = false
local function HookBrowse()
    local ah = C_AuctionHouse
    if browseHooked or not (ah and ah.SendBrowseQuery and hooksecurefunc) then return end
    browseHooked = true
    -- anyone else's browse query (Blizzard's search bar, another AddOn): its answer is not ours
    hooksecurefunc(ah, "SendBrowseQuery", function()
        if not sending and B.browse then B.browse.mine = false end
    end)
end

FM.On("AUCTION_HOUSE_SHOW", HookBrowse)

FM.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
    local browse = B.browse
    local ah = C_AuctionHouse
    if not (browse and browse.mine and ah and ah.GetBrowseResults) then return end
    local ok, rows = pcall(ah.GetBrowseResults)
    if ok then FM.BuyBrowseRows(rows, true) end
end)

FM.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added)
    FM.BuyBrowseRows(added, false)
end)

-- One item on Blizzard's own Buy page: C_AuctionHouse.SearchForItemKeys with its bare item ID, whose answer Blizzard's
-- browse list shows (seen in game, FRV-47). Nothing of AuctionHouseFrame is called, so the player opens that page
-- themselves. true when the search went out
function FM.BuyOpenInAH(key)
    local ah = C_AuctionHouse
    local id = FM.ItemIDFromKey(key)
    if not (id and FM.ahOpen and ah and ah.SearchForItemKeys and ah.MakeItemKey) then return false end
    local ok, itemKey = pcall(ah.MakeItemKey, id)
    return ok and type(itemKey) == "table" and (pcall(ah.SearchForItemKeys, { itemKey }, Sorts())) or false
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

-- The keys the search queue checks next, in order: the selected one first, then the rows' (in the list's order), each
-- once. checked(key) -> the GetTime() of its last live check (running, answered, or ended without an answer), nil when
-- never; one under RECHECK seconds ago waits, unless it is force (Refresh). max: at most this many keys
function FM.BuyQueueOrder(rows, selected, now, checked, force, max)
    local out, seen = {}, {}
    local function add(key, forced)
        if type(key) ~= "string" or seen[key] then return end
        seen[key] = true
        local at = checked and checked(key)
        if not forced and IsNumber(at) and now - at < RECHECK then return end
        out[#out + 1] = key
    end
    add(selected, force and selected ~= nil)
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        if max and #out >= max then break end
        if type(row) == "table" and not row.section then add(row.key, false) end
    end
    if max then
        for i = #out, max + 1, -1 do out[i] = nil end
    end
    return out
end
