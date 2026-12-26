local _, FM = ...

-- The item keys of the "of the ..." variants of gear (FRV-759). The AH answers a search of a variant only by the variant's
-- own key (itemSuffix, docs/forever-api-notes.md), and no link holds it: a link names a variant by its bonus IDs ("bonus" in
-- these files, core/Codec.lua FM.GearBonusKey). This file keeps the keys the AH showed this session (browse rows, your
-- auctions, the bag item, an answer's rows) and tells which bonus each one is. A key is never made up here.
--   * A key's bonus is told by a link beside it (an answer's row, your auction, the bag item), else by its name: the client
--     names a key ("Gladius of the Boar") and an item string with bonus IDs the same way (FM.VariantName)
--   * The item without a suffix, listed beside its variants, goes by the stand-in "s0" in a request of it alone (FRV-1123)
--   * A key whose bonus nobody told yet goes by its stand-in "s<itemSuffix>" ("s61"), which stands wherever a bonus does
-- The search queue picks the keys of a check from here (scan/SearchQueue.lua), the Buy tab its browse rows (trade/Buy.lua).

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber

-- [itemID] = { [itemSuffix] = { suffix, itemKey, bonus (nil: not told, false: told differently by two links),
-- min, qty, seen (the cheapest listing and the units of the newest browse answer, and that answer's number) } }; suffix 0:
-- the item without a suffix, as a browse answer listed it
local store = {}
local answer = 0 -- the number of the browse answer being read

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v)
end

-- The suffix of a key and its item ID, nil when the client hides one of them
local function Parts(itemKey)
    if type(itemKey) ~= "table" or not IsNumber(itemKey.itemID) then return nil end
    local suffix = itemKey.itemSuffix or 0
    if not IsNumber(suffix) then return nil end
    return itemKey.itemID, suffix
end

local function Entry(itemID, suffix, itemKey)
    local of = store[itemID] or {}
    store[itemID] = of
    local e = of[suffix]
    if not e then
        e = { suffix = suffix }
        of[suffix] = e
    end
    local function Field(name) return IsNumber(itemKey[name]) and itemKey[name] or 0 end
    -- (a key without an item level tells less than one with it)
    if not e.itemKey or Field("itemLevel") > 0 or e.itemKey.itemLevel == 0 then
        e.itemKey = { itemID = itemID, itemLevel = Field("itemLevel"), itemSuffix = suffix,
            battlePetSpeciesID = Field("battlePetSpeciesID") }
    end
    return e
end

-- The AH showed this key; bonus: the bonus IDs of the link beside it, nil when there is none or its name is not loaded
function FM.LearnVariantKey(itemKey, bonus)
    local itemID, suffix = Parts(itemKey)
    if not itemID or suffix == 0 then return end
    local e = Entry(itemID, suffix, itemKey)
    if type(bonus) ~= "string" or bonus == "" then return end
    if e.bonus ~= nil and e.bonus ~= bonus then bonus = false end
    e.bonus = bonus
end

-- A new browse query went out: its answer's rows are counted apart from the last one's. Returns its number
function FM.VariantBrowse()
    answer = answer + 1
    return answer
end

-- The number of the newest browse query
function FM.VariantAnswer()
    return answer
end

-- A row of a browse answer: the key's cheapest listing and its units
function FM.VariantSeen(itemKey, min, qty)
    local itemID, suffix = Parts(itemKey)
    if not itemID then return end
    local e = Entry(itemID, suffix, itemKey)
    if not IsNumber(min) or min <= 0 then min = nil end
    qty = IsNumber(qty) and qty or 0
    if e.seen == answer then
        -- (one suffix at two item levels)
        if min and (not e.min or min < e.min) then e.min = min end
        e.qty = e.qty + qty
    else
        e.seen, e.min, e.qty = answer, min, qty
    end
end

-- What that browse answer listed of an item: { { suffix, itemKey, min }, ... }, the cheapest first
function FM.VariantsSeen(itemID, number)
    local out = {}
    for _, e in pairs(store[itemID] or {}) do
        if e.seen == number then out[#out + 1] = { suffix = e.suffix, itemKey = e.itemKey, min = e.min } end
    end
    table.sort(out, function(a, b)
        local x, y = a.min or math.huge, b.min or math.huge
        if x ~= y then return x < y end
        return a.suffix < b.suffix
    end)
    return out
end

-- Whether the AH showed a key with a suffix of the item
function FM.VariantsKnown(itemID)
    for suffix in pairs(store[itemID] or {}) do
        if suffix ~= 0 then return true end
    end
    return false
end

-- The name the client gives a key ("Gladius of the Boar"), nil while it is not loaded (asking loads it)
function FM.ItemKeyName(itemKey)
    local ah = C_AuctionHouse
    if not (ah and ah.GetItemKeyInfo) or type(itemKey) ~= "table" then return nil end
    local ok, info = pcall(ah.GetItemKeyInfo, itemKey)
    local name = ok and type(info) == "table" and info.itemName
    return type(name) == "string" and not FM.IsSecret(name) and name ~= "" and name or nil
end

-- The item's own name without a suffix, nil while the client has not loaded it
function FM.ItemBaseName(itemID)
    local get = C_Item and C_Item.GetItemNameByID
    if not get then return nil end
    local ok, name = pcall(get, itemID)
    return ok and type(name) == "string" and not FM.IsSecret(name) and name ~= "" and name or nil
end

-- The suffix a stand-in names, nil for a bonus
local function SuffixOf(bonus)
    return type(bonus) == "string" and tonumber(bonus:match("^s(%d+)$")) or nil
end

-- The bonus of a key: the bonus IDs a link told, else those of the latest snapshot's listings whose name is the key's,
-- else its stand-in; nil for a key without a suffix
function FM.VariantBonus(itemKey)
    local itemID, suffix = Parts(itemKey)
    if not itemID or suffix == 0 then return nil end
    local e = store[itemID] and store[itemID][suffix]
    if e and type(e.bonus) == "string" then return e.bonus end
    local name = not (e and e.bonus == false) and FM.ItemKeyName(itemKey)
    if name and name ~= FM.ItemBaseName(itemID) and FM.VariantName then
        local key = tostring(itemID)
        for _, l in ipairs(FM.GearListings and FM.HouseListings(key) or {}) do
            if l.bonus ~= "" and FM.VariantName(key, l.bonus) == name then
                if e then e.bonus = l.bonus end
                return l.bonus
            end
        end
    end
    return "s" .. suffix
end

-- The key of a variant ("s0": of the item without a suffix): { suffix, itemKey, bonus }, nil when the AH showed none of it. Second value: the keys that may be
-- it, since neither a link nor a name told what they are, the cheapest of the newest browse answer first
function FM.VariantKeyOf(itemID, bonus)
    local of = store[itemID]
    if not of or type(bonus) ~= "string" or bonus == "" then return nil, {} end
    local suffix = SuffixOf(bonus)
    if suffix then return of[suffix], {} end
    for s, e in pairs(of) do
        if s ~= 0 and e.bonus == bonus then return e, {} end
    end
    local wanted, base = FM.VariantName and FM.VariantName(tostring(itemID), bonus), FM.ItemBaseName(itemID)
    if wanted == base then wanted = nil end
    local untold = {}
    for s, e in pairs(of) do
        if s ~= 0 then
            local name = FM.ItemKeyName(e.itemKey)
            if name and name == base then name = nil end -- (a name without the suffix tells nothing)
            -- (also one a link told: two sets of bonus IDs with one name are one variant to a player)
            if name and name == wanted then return e, {} end
            if type(e.bonus) ~= "string" and not (name and wanted) then untold[#untold + 1] = e end
        end
    end
    table.sort(untold, function(a, b)
        if (a.seen or 0) ~= (b.seen or 0) then return (a.seen or 0) > (b.seen or 0) end
        local x, y = a.min or math.huge, b.min or math.huge
        if x ~= y then return x < y end
        return a.suffix < b.suffix
    end)
    return nil, untold
end

-- The name of a key by its stand-in (FM.VariantName of "s61")
function FM.VariantStandInName(itemID, bonus)
    local suffix = SuffixOf(bonus)
    local e = suffix and store[itemID] and store[itemID][suffix]
    return e and FM.ItemKeyName(e.itemKey) or nil
end
