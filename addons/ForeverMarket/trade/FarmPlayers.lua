local _, FM = ...

-- Farm's counts of other players (FRV-699): what a mob you have not killed often gives, read in the game from the optional
-- AddOn "Forever Drop Tables Data" (folder DropTables_Data, github.com/valcheffnet/DropTables), which merges the kills and
-- skins its users send in. Its data is under CC BY-SA 4.0: the row tooltip and the README credit it, and none of it is
-- ever copied into this AddOn or its saved data.
--   * its global is DropTablesData: format (the layout's number, 1) and GetMob(npcId), the raw counts of one mob:
--     buckets[group size] = { kills, lootable (kills that left a lootable corpse), opened (corpses looted), money =
--     { copper }, items = { [item id] = { drops (corpses that held it), qty (units) } } }, skins = { skinned, items }
--   * only the kills of a solo player count (group size 1): a group shares coins and drops
--   * quest items are left out of its counts: trade/Farm.lua adds them at Questie's rates
--   * every field is checked: another layout, a field that is missing or of another type gives nothing, and Farm's row is
--     the estimate it is without the AddOn
-- trade/Farm.lua decides where they count: after your own 20 kills or 5 skins, before Questie's rates and the averages.

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local math_min = math.min

local LAYOUT = 1         -- the layout this file reads; its author raises it when a reader of the old one breaks
local SOLO = 1           -- the bucket of a solo player's kills
local CORPSES_FROM = 20  -- looted corpses from which they count, as many as your own kills need
local SKINS_FROM = 10    -- skins from which they count: every item of them, also one seen once. Out of 10 skins drawn from
                         -- the 90 mobs with 80 and more, that is 27% off on average; without the items seen once or twice
                         -- 33%, and too low
local QUEST_CLASS = 12   -- the item class of quest items

FM.FARM_PLAYERS_MISSING = "Forever Drop Tables Data is not installed."
FM.FARM_PLAYERS_CREDIT = "Drop chances from Forever Drop Tables, CC BY-SA 4.0"

local function Data()
    local data = _G.DropTablesData
    if type(data) ~= "table" or data.format ~= LAYOUT or type(data.GetMob) ~= "function" then return nil end
    return data
end

-- Whether the AddOn is there with the layout this file reads
function FM.FarmPlayersInstalled()
    return Data() ~= nil
end

-- Whether its counts are used: it is there and "Use Forever Drop Tables Data" (farmDropTables, on by default) is on
function FM.FarmPlayersOn()
    return Data() ~= nil and FM.GetSettings().farmDropTables ~= false
end

-- A list of items as the AddOn counts them: { [item id] = { drops, qty } } to { { key, n = units, seen = corpses that held
-- it }, ... } by item ID; nil when an entry is not what it should be
local function Items(items)
    if type(items) ~= "table" then return nil end
    local out = {}
    for id, count in pairs(items) do
        id = tonumber(id)
        local seen = type(count) == "table" and count.drops
        if not id or type(seen) ~= "number" then return nil end
        local units = count.qty
        if units == nil then units = seen end
        if type(units) ~= "number" then return nil end
        if seen > 0 and units > 0 then out[#out + 1] = { key = tostring(id), id = id, n = units, seen = seen } end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- What a corpse of the mob gives a solo player, per kill (the share of the kills that left a lootable corpse times what a
-- looted one held): { corpses, coins, drops = { { key, rate = units a kill, chance = kills with it, seen }, ... } }
local function Corpse(mob)
    local solo = type(mob.buckets) == "table" and mob.buckets[SOLO]
    if type(solo) ~= "table" then return nil end
    local kills, lootable, opened = solo.kills, solo.lootable, solo.opened
    if type(kills) ~= "number" or type(lootable) ~= "number" or type(opened) ~= "number" or opened < CORPSES_FROM then return nil end
    local copper = type(solo.money) == "table" and solo.money.copper
    local items = Items(solo.items)
    if type(copper) ~= "number" or not items then return nil end
    local share = kills > 0 and math_min(1, lootable / kills) or 1
    local drops = {}
    for i, item in ipairs(items) do
        drops[i] = { key = item.key, rate = share * item.n / opened, chance = share * item.seen / opened, seen = item.seen }
    end
    return { corpses = opened, coins = share * copper / opened, drops = drops }
end

-- What its skins gave: { n = skins, items = { [item key] = units } }, as the farm log's
local function Skins(mob)
    local skins = mob.skins
    if type(skins) ~= "table" or type(skins.skinned) ~= "number" or skins.skinned < SKINS_FROM then return nil end
    local items = Items(skins.items)
    if not items or not items[1] then return nil end
    local log = { n = skins.skinned, items = {} }
    for _, item in ipairs(items) do log.items[item.key] = item.n end
    return log
end

-- What other players' counts say about a mob: { corpse (Corpse's, from 20 looted corpses), skins (Skins', from 10) },
-- either nil; nil without both
function FM.FarmPlayersMob(npcId)
    local data = Data()
    if not (data and npcId) then return nil end
    local ok, mob = pcall(data.GetMob, npcId)
    if not ok or type(mob) ~= "table" then return nil end
    local out = { corpse = Corpse(mob), skins = Skins(mob) }
    return (out.corpse or out.skins) and out or nil
end

-- Whether an item is a quest item, which the AddOn never counts (the client tells without loading the item)
function FM.FarmQuestItem(key)
    local id = tonumber(key)
    if not (id and C_Item and C_Item.GetItemInfoInstant) then return false end
    local ok, _, _, _, _, _, class = pcall(C_Item.GetItemInfoInstant, id)
    return ok and class == QUEST_CLASS
end
