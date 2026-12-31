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
--   * the other way round (FRV-799): FM.FarmPlayersItem(key), the mobs that dropped an item and its chance on each, for
--     Learn's dropped patterns and the row tooltips of Items (FRV-800, FM.ItemDrops). All group sizes count there: one
--     corpse holds one pattern, whoever takes it. Its table mobs ([NPC ID] = what GetMob returns) says which mobs there
--     are; it is read once a session, in slices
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
local SKINS_FROM = 5     -- skins from which they count, as many as your own need (FRV-798; 10 until 1.213): every item of
                         -- them, also one seen once. Between two builds 4 days apart what a skin is worth moved by a
                         -- typical 1.10 times from 5 to 9 skins and by 1.05 from 10 to 19; a corpse's of 20 to 29 looted
                         -- ones, which count, by 1.30
local KIND_SKINS_FROM = 10 -- FRV-798: ... and those of all the mobs known for one leather together from 10
local DROPS_FROM = 3     -- FRV-799: an item's chance is a number from 3 corpses that held it (and CORPSES_FROM looted ones)
local INDEX_SLICE = 200  -- mobs read per frame for it without the client's clock (else what a frame has time for)
local QUEST_CLASS = 12   -- the item class of quest items
local LOADS_A_STEP = 100 -- item data requests every tenth of a second (FM.FarmPlayersLoad) ...
local LOAD_WAIT = 8      -- ... and the seconds their answers may take, as for the deep scan's gear links (FRV-215)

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

-- What its skins gave, however few: { n = skins, items = { [item key] = units } }, as the farm log's
local function SkinLog(mob)
    local skins = mob.skins
    if type(skins) ~= "table" or type(skins.skinned) ~= "number" then return nil end
    local items = Items(skins.items)
    if not items then return nil end
    local log = { n = skins.skinned, items = {} }
    for _, item in ipairs(items) do log.items[item.key] = item.n end
    return log
end

-- The counts of one mob as the AddOn has them, nil without any
local function Mob(npcId)
    local data = Data()
    if not (data and npcId) then return nil end
    local ok, mob = pcall(data.GetMob, npcId)
    return ok and type(mob) == "table" and mob or nil
end

-- What other players' counts say about a mob: { corpse (Corpse's, from 20 looted corpses), skins (SkinLog's, from 5) },
-- either nil; nil without both
function FM.FarmPlayersMob(npcId)
    local mob = Mob(npcId)
    if not mob then return nil end
    local skins = SkinLog(mob)
    if skins and (skins.n < SKINS_FROM or next(skins.items) == nil) then skins = nil end
    local out = { corpse = Corpse(mob), skins = skins }
    return (out.corpse or out.skins) and out or nil
end

-- What other players' skins of all the mobs known for one leather gave, counted together (FRV-798): npcs = their NPC IDs
-- (trade/Farm.lua KNOWN_SKINS; one rate holds over such a group, not over every mob that ever gave a leather). Returns
-- { n, items, mobs = how many of them were skinned } as FM.FarmSkinPool sums them, nil under 10 skins
function FM.FarmPlayersKind(npcs)
    local logs = {}
    for _, npcId in ipairs(npcs) do
        local mob = Mob(npcId)
        logs[#logs + 1] = { own = mob and SkinLog(mob) }
    end
    local pool = FM.FarmSkinPool(logs)
    return pool.n >= KIND_SKINS_FROM and next(pool.items) ~= nil and pool or nil
end

---------------------------------------------------------------- an item's chance (FRV-799)

-- [item ID] = the NPC IDs of the mobs that dropped it, read once a session; nil until then. Only the IDs are kept: the
-- numbers are read from the AddOn's own table when an item is asked for
local index
local reading = false
local asked = {} -- [item ID] = the answer FM.FarmPlayersItem gave

-- Reads the index in slices, then draws the marketplace once: a row drawn meanwhile had no chance yet. One that is done
-- within the call needs no drawing: its caller has the answer
local function ReadIndex()
    local data = Data()
    if reading or not data then return end
    local ids = {}
    for npcId in pairs(type(data.mobs) == "table" and data.mobs or {}) do
        if type(npcId) == "number" then ids[#ids + 1] = npcId end
    end
    table.sort(ids)
    reading = true
    local out, within = {}, true
    FM.RunSliced(ids, INDEX_SLICE, function(npcId)
        local mob = Mob(npcId)
        for _, bucket in pairs(mob and type(mob.buckets) == "table" and mob.buckets or {}) do
            local items = type(bucket) == "table" and bucket.items
            for item in pairs(type(items) == "table" and items or {}) do
                if type(item) == "number" then
                    local mobs = out[item] or {}
                    out[item] = mobs
                    if mobs[#mobs] ~= npcId then mobs[#mobs + 1] = npcId end -- once, in however many group sizes it dropped
                end
            end
        end
    end, function()
        index, reading = out, false
        if not within and FM.RefreshTable then FM.RefreshTable() end
    end)
    within = false
end

-- The map most kills of a mob were counted on (a uiMapID), nil when it names none
local function MainMap(mob)
    local best, most
    for map, kills in pairs(type(mob.maps) == "table" and mob.maps or {}) do
        map = tonumber(map)
        if map and type(kills) == "number" and (not best or kills > most or (kills == most and map < best)) then
            best, most = map, kills
        end
    end
    return best
end

-- One mob's drops of an item over all group sizes, as the AddOn's own GetChance counts them; nil for none or a field that
-- is not what it should be
local function Dropped(npcId, item)
    local mob = Mob(npcId)
    if not mob or type(mob.buckets) ~= "table" then return nil end
    local kills, lootable, opened, drops = 0, 0, 0, 0
    for _, bucket in pairs(mob.buckets) do
        if type(bucket) ~= "table" or type(bucket.kills) ~= "number" or type(bucket.lootable) ~= "number"
            or type(bucket.opened) ~= "number" or type(bucket.items) ~= "table" then return nil end
        local count = bucket.items[item]
        local held = count == nil and 0 or type(count) == "table" and count.drops
        if type(held) ~= "number" then return nil end
        kills, lootable, opened, drops = kills + bucket.kills, lootable + bucket.lootable, opened + bucket.opened, drops + held
    end
    if drops <= 0 or opened <= 0 then return nil end
    local chance
    if opened >= CORPSES_FROM and drops >= DROPS_FROM then
        chance = (kills > 0 and math_min(1, lootable / kills) or 1) * math_min(1, drops / opened)
    end
    return { npc = npcId, name = type(mob.name) == "string" and mob.name ~= "" and mob.name or nil, map = MainMap(mob),
        corpses = opened, drops = drops, chance = chance and chance > 0 and chance or nil }
end

-- The mobs that dropped an item for other players, the likeliest first: { { npc, name, map (either nil when it is not
-- known), corpses = looted ones, drops = those that held it, chance = per kill, nil under 20 looted corpses or 3 drops:
-- one or two drops say that it falls there, not how often }, ... }; those without a chance come last, the most drops
-- first. Empty when nobody saw it drop. nil without the AddOn, with the setting off and while the counts are read (the
-- first call starts that)
function FM.FarmPlayersItem(key)
    if not FM.FarmPlayersOn() then return nil end
    local item = tonumber(key) or FM.ItemIDFromKey(key)
    if not item then return nil end
    if not index then ReadIndex() end
    if not index then return nil end
    local out = asked[item]
    if out then return out end
    out = {}
    for _, npcId in ipairs(index[item] or {}) do out[#out + 1] = Dropped(npcId, item) end
    table.sort(out, function(a, b)
        if a.chance ~= b.chance then return (a.chance or 0) > (b.chance or 0) end
        if a.drops ~= b.drops then return a.drops > b.drops end
        if a.corpses ~= b.corpses then return a.corpses < b.corpses end
        return a.npc < b.npc
    end)
    asked[item] = out
    return out
end

-- A chance in words: "1 in 25 kills"
function FM.DropChanceText(chance)
    local kills = math.floor(1 / chance + 0.5)
    return kills <= 1 and "nearly every kill" or string.format("1 in %s kills", FM.FormatCount(kills))
end

---------------------------------------------------------------- the client's item data

-- The vendor price of an item is unknown until the client has loaded its data, and most of these items are drops of mobs
-- you never looted: a grey claw worth 14s would count as nothing for the whole pass. The pass waits for the items of other
-- players' counts and of your dungeon runs here, and asks for all others once its rows show (FRV-757). Asks for the ones it
-- has not loaded, then onDone() once every answer came (also "no such item") or after LOAD_WAIT seconds, at once when all
-- are loaded
local open -- the wait under way: { ids = { [item ID] = true while its answer is out }, left = how many are }
function FM.FarmPlayersLoad(keys, onDone)
    local cached, request = C_Item and C_Item.IsItemDataCachedByID, C_Item and C_Item.RequestLoadItemDataByID and FM.LoadItemData
    local queue, mine = {}, { ids = {}, left = 0 }
    if cached and request then
        for _, key in ipairs(keys) do
            local id = tonumber(key)
            if id and not mine.ids[id] then
                local ok, loaded = pcall(cached, id)
                if ok and not FM.IsSecret(loaded) and loaded == false then
                    queue[#queue + 1] = id
                    mine.ids[id], mine.left = true, mine.left + 1
                end
            end
        end
    end
    if not queue[1] then return onDone() end
    open = mine -- before the first request: an answer can come within it
    local sent, started = 0, GetTime()
    local function Step()
        local stop = math_min(#queue, sent + LOADS_A_STEP)
        for i = sent + 1, stop do request(queue[i]) end
        sent = stop
        if sent < #queue or (mine.left > 0 and GetTime() - started < LOAD_WAIT) then
            C_Timer.After(0.1, Step)
            return
        end
        if open == mine then open = nil end
        onDone()
    end
    Step()
end

-- The client has an item's data, or says there is none
local function Answered(itemID)
    if not open or FM.IsSecret(itemID) or not open.ids[itemID] then return end
    open.ids[itemID], open.left = nil, open.left - 1
end
FM.On("ITEM_DATA_LOAD_RESULT", Answered)
FM.On("GET_ITEM_INFO_RECEIVED", Answered)

-- Whether an item is a quest item, which the AddOn never counts (the client tells without loading the item)
function FM.FarmQuestItem(key)
    local id = tonumber(key)
    if not (id and C_Item and C_Item.GetItemInfoInstant) then return false end
    local ok, _, _, _, _, _, class = pcall(C_Item.GetItemInfoInstant, id)
    return ok and class == QUEST_CLASS
end
