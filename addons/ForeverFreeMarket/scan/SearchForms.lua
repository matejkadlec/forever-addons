local _, FM = ...

-- Which search of the Auction House fits an item: whether it stacks or is sold per auction (FM.SearchKind), the item keys
-- the AH showed, the sorts and the browse queries, and the forms a search of an item sold per auction can take
-- (ItemForms). Out of scan/SearchQueue.lua (FRV-1040), which sends the searches and takes from FM.searchForms what is a
-- local here; loaded right after scan/VariantKeys.lua

local type = type
local ipairs = ipairs
local pcall = pcall

---------------------------------------------------------------- which search fits an item (FRV-726)

-- The kind of an item's newest saved search record ("s<time>,<kind>,..."), nil without one
local function SavedKind(key)
    local r = FM.R and FM.R()
    local item = r and type(r.items) == "table" and r.items[key]
    local s = type(item) == "table" and item.s
    if type(s) ~= "string" then return nil end
    -- the newest record starts after the last ";" (matched from the end: no walk over every record)
    local kind = s:match("^s[^,;]*,(%a),", s:match(".*;()") or 1)
    return (kind == "c" or kind == "i") and kind or nil
end

-- What tells an item's kind without the item in your bags, and what told it
local function KindOf(key, variant)
    local stacks = FM.ItemStacks and FM.ItemStacks(key)
    if stacks ~= nil then return stacks and "c" or "i", "stack" end
    if variant or (FM.IsGear and FM.IsGear(key)) or (FM.HasVariants and FM.HasVariants(key)) then return "i", "gear" end
    local saved = SavedKind(key)
    if saved then return saved, "saved" end
    local itemID = FM.ItemIDFromKey(key)
    local ah = C_AuctionHouse
    if itemID and ah and ah.MakeItemKey and ah.GetItemKeyInfo then
        local ok, info = pcall(function() return ah.GetItemKeyInfo(ah.MakeItemKey(itemID)) end)
        if ok and type(info) == "table" then
            local commodity = info.isCommodity
            if not FM.IsSecret(commodity) and type(commodity) == "boolean" then return commodity and "c" or "i", "key" end
        end
    end
    return nil, nil
end

-- "c" a stackable good (SendSearchQuery), "i" sold per auction (SendSellSearchQuery of the bare item ID), nil while
-- nothing tells. loc: the item's place in your bags; variant: the row is one "of the ..." of it. Second value what told:
-- "ah" the AH itself for the bag item (2 commodity, 1 item, 0 its data is not loaded), "stack" the stack size, "gear"
-- weapons, armor and items with variants, "saved" the item's last search, "key" the AH's info of the item key (not yet
-- seen in game for a bare item ID, so it comes last). Third value true: the AH was asked for the bag item and has not
-- told yet (the Sell tab posts nothing then). What it told once counts for the session: a stack that was just split or moved
-- is "not loaded" for a moment (FRV-933)
local ahWord = {} -- [key] = "c" / "i"
function FM.SearchKind(key, loc, variant)
    local ah, waits = C_AuctionHouse, nil
    if FM.ahOpen and loc and ah and ah.GetItemCommodityStatus then
        local ok, status = pcall(ah.GetItemCommodityStatus, loc)
        if ok then
            local known = not FM.IsSecret(status)
            if known and status == 2 then ahWord[key] = "c" end
            if known and status == 1 then ahWord[key] = "i" end
            if ahWord[key] then return ahWord[key], "ah" end
            waits = true
        end
    end
    local kind, told = KindOf(key, variant)
    return kind, told, waits
end

-- The client loads the item's data (its stack size tells the kind)
function FM.SearchLoadItem(key)
    local itemID = FM.ItemIDFromKey(key)
    local load = C_Item and C_Item.RequestLoadItemDataByID
    if itemID and load then pcall(load, itemID) end
end

---------------------------------------------------------------- the searches

local SORTS
local function Sorts()
    if not SORTS then
        local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
        SORTS = { { sortOrder = order, reverseSort = false } }
    end
    return SORTS
end

-- The sorts Blizzard's pages of an item sold per auction send (Buyout, then Bid; Blizzard_AuctionHouseFrame.lua). Until
-- 1.191 the item search asked for Price, the sort of stackable goods and of browse searches: in the maintainer's log 54 of
-- its 55 searches got no answer at all, while Blizzard's Sell page was answered for the same items (FRV-744)
local ITEM_SORTS
function FM.ItemSearchSorts()
    if not ITEM_SORTS then
        local E = Enum and Enum.AuctionHouseSortOrder
        ITEM_SORTS = { { sortOrder = E and E.Buyout or 4, reverseSort = false }, { sortOrder = E and E.Bid or 3, reverseSort = false } }
    end
    return ITEM_SORTS
end

-- Whether an item sold per auction is a piece of gear, as Blizzard's Sell page asks before its search (isEquipment of its
-- item key), else by its item class; nil while nothing tells
local function Equipment(itemID, itemKey)
    local ah = C_AuctionHouse
    if ah.GetItemKeyInfo then
        local ok, info = pcall(ah.GetItemKeyInfo, itemKey)
        local is = ok and type(info) == "table" and info.isEquipment
        if not FM.IsSecret(is) and type(is) == "boolean" and info then return is end
    end
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not instant then return nil end
    local ok, id, _, _, _, _, classID = pcall(instant, itemID)
    if not ok or id == nil or type(classID) ~= "number" then return nil end
    return classID == 2 or classID == 4
end

-- The whole item keys the AH itself showed this session ([itemID] = { itemID, itemLevel, itemSuffix, battlePetSpeciesID };
-- browse rows, your auctions (scan/Ledger.lua), an answer's rows): what a search by key asks for. several: the AH showed
-- the item at more than one item level, so no one key finds all of its auctions
local itemKeys, several = {}, {}
-- bonus: the bonus IDs of the link beside it, for a key of one variant (scan/VariantKeys.lua)
function FM.LearnItemKey(itemKey, bonus)
    FM.LearnVariantKey(itemKey, bonus)
    if type(itemKey) ~= "table" or type(itemKey.itemID) ~= "number" or FM.IsSecret(itemKey.itemID) or FM.IsSecret(itemKey.itemLevel)
        or not FM.WholeItemKey(itemKey) then
        return
    end
    local id, level = itemKey.itemID, itemKey.itemLevel or 0
    local was = itemKeys[id]
    if was and was.itemLevel > 0 then
        if level == 0 then return end -- (a bare key tells less)
        if was.itemLevel ~= level then several[id] = true end
    end
    itemKeys[id] = { itemID = id, itemLevel = level, itemSuffix = 0,
        battlePetSpeciesID = not FM.IsSecret(itemKey.battlePetSpeciesID) and itemKey.battlePetSpeciesID or 0 }
end

-- The key the item's auctions most likely have while the AH showed none yet: its own item level; nil while the client
-- does not tell it
local function LevelKey(itemID)
    local levelOf = C_Item and C_Item.GetDetailedItemLevelInfo
    if not levelOf then return nil end
    local ok, level = pcall(levelOf, itemID)
    if not ok or type(level) ~= "number" or FM.IsSecret(level) or level <= 0 then return nil end
    local okKey, itemKey = pcall(C_AuctionHouse.MakeItemKey, itemID, level)
    return okKey and type(itemKey) == "table" and itemKey or nil
end

-- The item keys a browse search by item ID asks for (C_AuctionHouse.SearchForItemKeys): the bare one, and for gear beside
-- it the key its auctions have, the AH's own or one of its own item level (FRV-762: by the bare key alone the AH hardly
-- ever answered for gear, FRV-758). Empty when the client makes none
function FM.BrowseKeys(itemID)
    local ok, bare = pcall(C_AuctionHouse.MakeItemKey, itemID)
    if not ok or type(bare) ~= "table" then return {} end
    local own = itemKeys[itemID]
    if not (own and own.itemLevel > 0) then own = Equipment(itemID, bare) and LevelKey(itemID) or nil end
    return { bare, own }
end

-- The browse query of a text as Blizzard's own search box sends it on Enter with its filters untouched
-- (AuctionHouseSearchBarMixin:StartSearch, AUCTION_HOUSE_DEFAULT_FILTERS): no level range and every quality, each named.
-- Until 1.198 ours named neither, and a click's search of an item Enter found came back empty (FRV-762)
local QUALITIES = { "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact" }
function FM.BrowseQuery(text, sorts)
    local enum = Enum and Enum.AuctionHouseFilter or {}
    local filters = {}
    for i, name in ipairs(QUALITIES) do filters[i] = enum[name .. "Quality"] or 5 + i end
    return { searchString = text, sorts = sorts, minLevel = 0, maxLevel = 0, filters = filters }
end

-- The forms a search of an item sold per auction can take (FRV-744, FRV-758), the first to try first:
--   * "key": SendSearchQuery of the item's own key with your auctions apart, as Blizzard's Buy page sends it: the key the
--     AH showed, else (no gear) the bare one
--   * "level": the same with a key made of the item's own item level, while the AH showed none (NeedsLevel: the request
--     waits for the item's data first); its empty answer proves nothing. For no gear it is the second try: the sell search
--     is gear's
--   * "item": the Sell page's SendSellSearchQuery of the bare item ID, every "of the ..." variant in one answer. In the
--     maintainer's log of 2026-12-17 to 19 one of 66 such searches got an answer, and that one may have been Blizzard's own
--     page's, while a search by key was answered for one of the items in the same minute (docs/forever-api-notes.md)
-- Gear with "of the ..." variants, and an item the AH shows at several item levels, has no one key: "item" only (a request
-- of the first takes other ways before it, NextSearch: "variant", the search by a variant's own key as "key" sends it, and
-- "browse"). The form that brought listings last (Q.worked) goes first. plain: no variant of the item is listed
local function ItemForms(itemID, itemKey, key, plain)
    local forms
    local known = itemKeys[itemID]
    if several[itemID] or not plain and FM.HasVariants and FM.HasVariants(key) then
        forms = { "item" }
    elseif known and known.itemLevel > 0 then
        forms = { "key", "item" }
    elseif Equipment(itemID, itemKey) == false then
        forms = { "key", LevelKey(itemID) and "level" or "item" }
    else
        forms = { LevelKey(itemID) and "level" or "item", "item" }
    end
    if #forms > 1 and forms[2] == FM.searchQueue.worked then forms[1], forms[2] = forms[2], forms[1] end
    return forms
end

-- A piece of gear whose own key the AH did not show and whose item level the client does not tell yet: its data is needed
-- for the search by key (an unloaded item has none; review round 1 of PR 285)
local function NeedsLevel(key)
    local itemID = FM.ItemIDFromKey(key)
    if not (itemID and C_Item and C_Item.GetDetailedItemLevelInfo) or itemKeys[itemID] or several[itemID]
        or FM.HasVariants and FM.HasVariants(key) or LevelKey(itemID) then
        return false
    end
    local ok, itemKey = pcall(C_AuctionHouse.MakeItemKey, itemID)
    return ok and Equipment(itemID, itemKey) ~= false
end

-- Handed on to scan/SearchQueue.lua
FM.searchForms = { Sorts = Sorts, Equipment = Equipment, itemKeys = itemKeys, LevelKey = LevelKey, ItemForms = ItemForms,
    NeedsLevel = NeedsLevel }
