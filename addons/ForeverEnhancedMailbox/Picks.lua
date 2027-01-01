local _, ns = ...

-- What Forever Free Market tells of its picks (FRV-1247), read from its global ForeverFreeMarketAPI (trade/Api.lua there): whether
-- it can be asked now, and what each pick still needs. Nothing here runs until the "#" button is on and its state, its menu
-- or /fem pick asks. Another AddOn's answers are never trusted: each call is protected, each value checked

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local math_floor = math.floor

local MARKET = "ForeverFreeMarket"
-- What the AddOn must offer
local CALLS = { "IsEnabled", "HasPicks", "GetPickNeeds", "ItemKey" }

-- A function of its API called with these arguments: its answer and a second one, nil for an error
local function Ask(name, ...)
    local api = ForeverFreeMarketAPI
    local ok, answer, more = pcall(api[name], ...)
    if ok then
        return answer, more
    end
    return nil
end

local function IsLoaded()
    local _, loaded = C_AddOns.IsAddOnLoaded(MARKET)
    return loaded == true
end

-- Whether picks can be asked for: nil when they can, else why not: "missing" (not installed), "disabled" (not enabled in the
-- AddOns list for this character), "unloaded" (enabled, the game did not load it), "old" (it has no such API), "off" (its
-- marketplace is switched off), "empty" (the AH was never scanned), "none" (scanned, but there is no plan with picks now)
function ns.PicksBlocked()
    if not IsLoaded() then
        if not C_AddOns.DoesAddOnExist(MARKET) then
            return "missing"
        end
        local state = C_AddOns.GetAddOnEnableState(MARKET, UnitName("player"))
        return (type(state) ~= "number" or state > 0) and "unloaded" or "disabled"
    end
    local api = ForeverFreeMarketAPI
    for _, name in ipairs(CALLS) do
        if type(api) ~= "table" or type(api[name]) ~= "function" then
            return "old"
        end
    end
    if not Ask("IsEnabled") then
        return "off"
    end
    local has, scanned = Ask("HasPicks")
    return not has and (scanned and "none" or "empty") or nil
end

-- A whole number of 1 or more, else nil
local function Whole(value)
    return type(value) == "number" and value >= 1 and value < 1e9 and math_floor(value) or nil
end

-- One pick as it was told, with only what is whole: { rank, itemID, name, quality, amount, needs = { { key, itemID, name,
-- count, shared }, ... } }, nil for one that says too little
local function Clean(told)
    if type(told) ~= "table" or type(told.name) ~= "string" or not Whole(told.rank) or type(told.needs) ~= "table" then
        return nil
    end
    local pick = { rank = Whole(told.rank), itemID = told.itemID, name = told.name, quality = told.quality,
        amount = Whole(told.amount) or 1, needs = {} }
    for _, need in ipairs(told.needs) do
        if type(need) == "table" and type(need.key) == "string" and Whole(need.itemID) and Whole(need.count) then
            pick.needs[#pick.needs + 1] = { key = need.key, itemID = need.itemID, name = tostring(need.name or need.itemID),
                count = Whole(need.count), shared = need.shared == true }
        end
    end
    return pick
end

-- Every pick with what it still needs, in the order of Free Market's Picks tab; an empty list while it cannot be asked
function ns.ReadPicks()
    local list = {}
    local told = not ns.PicksBlocked() and Ask("GetPickNeeds")
    for _, one in ipairs(type(told) == "table" and told or {}) do
        list[#list + 1] = Clean(one)
    end
    return list
end

-- Name the attachments of a reading the way the needs of a pick (ns.NewPick) do: an item whose "of the ..." variants differ
-- has a key of its own, read from its link. One whose link the game has not loaded gets a key no need has
function ns.KeyItems(snapshot, pick)
    local wanted = {}
    for _, need in pairs(pick.needs) do
        wanted[need.itemID] = true
    end
    for _, mail in ipairs(snapshot.mails) do
        for _, item in ipairs(mail.items) do
            if item.itemID and wanted[item.itemID] then
                local link = GetInboxItemLink(mail.index, item.slot)
                local key = not ns.IsSecret(link) and Ask("ItemKey", item.itemID, link)
                item.key = type(key) == "string" and key or "?"
            end
        end
    end
end
