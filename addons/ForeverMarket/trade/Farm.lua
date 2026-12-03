local _, FM = ...

-- Farm tab: which mobs give the most gold per hour.
--   * mobs: Questie's database (level, rank, spawns per zone); only mobs hostile to you (FM.FarmHostile) with a spawn
--     point outside dungeons, or with no spawn known when you killed them (FM.FarmSpawnsListed); within the Mob level
--     range of the Farm filters (your level -15 to +2 until you set one, FM.FarmLevelRange) and of rank 0, with the
--     Elites checkbox also rank 1 (FM.FarmRankListed; FRV-298)
--   * drops: Questie's drop rates (Wowhead data for ~2000 items that quests use: cloth, leather, meat...)
--     and, once you killed a mob 20+ times, what it really dropped for you (scan/FarmLog.lua)
--   * coins: your own kills of that mob after 5, else your average at that level; other loot (FRV-299): while a row's
--     drops are not your own, your average of every other item per corpse at that level (FM.FarmAverage)
--   * skins: when you skin, from ForeverArtisan's skinning log (which mobs, what yield), else your farm log's skins
--   * prices: the latest deep scan (others' cheapest - 1c, the usual price when only a few are listed,
--     after the 5% cut), or the vendor price when that is more. An AH good counts at that price only for a share of
--     its buyers per day, the rest of what a 2 hour session brings at the vendor price (FRV-297, FM.FarmDepthValue)
--   * kills per hour: yours (over 30+ minutes of farming), else 60; an elite's yours over 30+ minutes of elite kills,
--     else 25 (FM.FarmPace); at most 12 per spawn point
--   * Sure (FRV-299, FM.FarmSure): "yours", "rates" or "guess", how much of a row is measured
-- Computed when the Farm tab opens after a new scan, and again when its filters change. Everything reads other AddOns
-- through pcall: without Questie the tab still shows the mobs from your own farm log.

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local AH_CUT = 0.05
local DEFAULT_KPH = 60
local ELITE_KPH = 25          -- an elite's kills per hour until the farm log holds 30 minutes of yours (FRV-298)
local MIN_ACTIVE = 1800       -- your kills per hour count after 30 minutes of farming
local RESPAWN_PER_HOUR = 12   -- a spawn point gives at most a kill every 5 minutes
local OWN_DROPS_FROM = 20     -- your own drops replace Questie's after 20 kills
local OWN_COINS_FROM = 5
local MIN_DROP_VALUE = 5      -- copper per kill from drops to look at a mob at all
local MAX_ROWS = 60
local LEVEL_BELOW, LEVEL_ABOVE = 15, 2 -- the Mob level range that follows your level (FRV-298)
local AVERAGE_LEVELS = 3      -- your average loot: corpses of mobs within 3 levels
local AVERAGE_FROM = 10       -- ... out of at least 10 corpses
local FARM_SESSION_HOURS = 2  -- FRV-297: what one session farms ...
local FARM_BUYER_SHARE = 0.25 -- ... sells at the AH price to at most this share of an item's buyers per day
FM.FARM_SESSION_HOURS = FARM_SESSION_HOURS -- the row tooltip names it

---------------------------------------------------------------- the rules (pure functions, FRV-297 to FRV-299)

-- What `units` of an item bring (FRV-297): at the AH value for at most a quarter of its buyers per day, the rest at
-- the vendor value (0 without one). perDay nil (no buyers figure): all at the AH value, as before. Returns the value,
-- whether the share cut it, and the units the share takes at the AH value
function FM.FarmDepthValue(units, ahValue, vendorValue, perDay)
    units, ahValue, vendorValue = tonumber(units) or 0, tonumber(ahValue) or 0, tonumber(vendorValue) or 0
    if units <= 0 then return 0, false, 0 end
    if type(perDay) ~= "number" then return units * ahValue, false, units end
    local sellable = FARM_BUYER_SHARE * math_max(0, perDay)
    if units <= sellable then return units * ahValue, false, units end
    return sellable * ahValue + (units - sellable) * vendorValue, true, sellable
end

-- The Mob level range of the Farm filters (FRV-298): from and to as set (farmMinLevel, farmMaxLevel), 0 follows your
-- level (15 below it, at least 1, and 2 above it); a from above the to swaps them
function FM.FarmLevelRange(set, level)
    level = tonumber(level) or 1
    local from = type(set) == "table" and tonumber(set.farmMinLevel) or 0
    local to = type(set) == "table" and tonumber(set.farmMaxLevel) or 0
    local lo = from > 0 and from or math_max(1, level - LEVEL_BELOW)
    local hi = to > 0 and to or level + LEVEL_ABOVE
    if lo > hi then lo, hi = hi, lo end
    return lo, hi
end

-- Whether a mob of these levels is in the range: any of its levels in it
function FM.FarmLevelFits(minL, maxL, lo, hi)
    return type(minL) == "number" and type(maxL) == "number" and maxL >= lo and minL <= hi
end

-- Whether a mob of Questie's rank is listed (FRV-298): 0 (or none) always, 1 (elite) with the Elites checkbox; 2 (rare
-- elite), 3 (boss) and 4 (rare) never: one kill per long respawn is no rate per hour
function FM.FarmRankListed(rank, elites)
    rank = rank or 0
    if rank == 0 then return true end
    return rank == 1 and elites == true
end

-- Kills per hour from the farm log (FRV-298): yours once it holds 30 minutes of farming with a kill, else the default.
-- Returns the pace and whether it is yours
function FM.FarmPace(active, kills, default)
    active, kills = tonumber(active) or 0, tonumber(kills) or 0
    if active >= MIN_ACTIVE and kills > 0 then return kills / (active / 3600), true end
    return default, false
end

-- How sure a row is (FRV-299), p = { drops = "yours" (20+ of your kills: drops and coins), "rates" (Questie's) or nil,
-- average = your average of coins and other loot at that level was there, paceOwn = the kills per hour are yours,
-- noBuyers = drops (skin items too) at the AH price without a buyers figure, cut = drops the market's depth cut }:
-- "guess" when any part is an estimate, else "yours" or "rates"
function FM.FarmSure(p)
    if not p.paceOwn or (p.noBuyers or 0) > 0 or (p.cut or 0) > 0 then return "guess" end
    if p.drops == "yours" then return "yours" end
    if p.drops == "rates" and p.average then return "rates" end
    return "guess"
end

-- Your average loot per corpse around a level (FRV-299): the farm log's mobs within 3 levels of lv that you looted,
-- their corpses, coins and every item, AH or vendor, but none of exclude (the items Questie's drop table rates mob by
-- mob: a row counts them from its own rates, so nothing counts twice). nil under 10 corpses; else { kills, coins
-- (per corpse), items = { [key] = units in all } }
function FM.FarmAverage(mobs, lv, exclude)
    local kills, coins, items = 0, 0, {}
    for _, mob in pairs(type(mobs) == "table" and mobs or {}) do
        local looted = type(mob) == "table" and tonumber(mob.l) or 0
        if looted > 0 and type(mob.lv) == "number" and math.abs(mob.lv - lv) <= AVERAGE_LEVELS then
            kills = kills + looted
            coins = coins + (tonumber(mob.c) or 0)
            for key, n in pairs(type(mob.d) == "table" and mob.d or {}) do
                if type(n) == "number" and not (exclude and exclude[key]) then items[key] = (items[key] or 0) + n end
            end
        end
    end
    if kills < AVERAGE_FROM then return nil end
    return { kills = kills, coins = coins / kills, items = items }
end

---------------------------------------------------------------- other AddOns

local function Questie(module)
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
    local ok, m = pcall(loader.ImportModule, loader, module)
    return ok and type(m) == "table" and m or nil
end

function FM.QuestieNPC(id)
    local db = Questie("QuestieDB")
    if not (db and db.GetNPC and id) then return nil end
    local ok, npc = pcall(db.GetNPC, db, id)
    return ok and type(npc) == "table" and npc or nil
end

local function AreaName(id)
    if C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, id)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return "zone " .. tostring(id)
end

-- Whether an area is a dungeon, by Questie's ZoneDB (false without it)
local function IsDungeon(areaId)
    local zoneDB = Questie("ZoneDB")
    if not (zoneDB and zoneDB.IsDungeonZone) then return false end
    local ok, yes = pcall(zoneDB.IsDungeonZone, areaId)
    return ok and yes == true
end

-- Whether a mob is hostile to you (FRV-296), from QuestieDB's raw friendlyToFaction: "A", "H", "AH", or nil when it
-- is hostile to both factions. Questie's own npc.friendly is true for nil too, so it hid every ordinary mob. Hostile:
-- nil, or only the other faction's letter; a faction that cannot be read takes only nil
function FM.FarmHostile(friendlyToFaction, faction)
    if friendlyToFaction == nil then return true end
    if faction == "Alliance" then return friendlyToFaction == "H" end
    if faction == "Horde" then return friendlyToFaction == "A" end
    return false
end

-- A mob's spawn points outside dungeons: how many, the area with the most of them and their count. spawns is
-- QuestieDB's { [areaId] = { { x, y }, ... } }, isDungeon(areaId) tells a dungeon
function FM.FarmWorldSpawns(spawns, isDungeon)
    local total, bestZone, bestCount = 0, nil, 0
    if type(spawns) ~= "table" then return total, bestZone, bestCount end
    for areaId, points in pairs(spawns) do
        local n = type(points) == "table" and #points or 0
        if n > 0 and not isDungeon(areaId) then
            total = total + n
            if n > bestCount then bestZone, bestCount = areaId, n end
        end
    end
    return total, bestZone, bestCount
end

-- Whether the Farm tab lists a mob QuestieDB knows, by its spawns (FRV-296), and FM.FarmWorldSpawns' values: a spawn
-- point outside dungeons lists it; a mob of a dungeon never; one with no spawn at all only when you killed it (Questie's
-- drop table also holds NPCs that are not in Forever's world, with rates and no spawn: Season of Discovery's)
function FM.FarmSpawnsListed(spawns, isDungeon, killed)
    local total, bestZone, bestCount = FM.FarmWorldSpawns(spawns, isDungeon)
    if total > 0 then return true, total, bestZone, bestCount end
    for areaId in pairs(type(spawns) == "table" and spawns or {}) do
        if isDungeon(areaId) then return false, 0, nil, 0 end
    end
    return killed == true, 0, nil, 0
end

local function UiMap(areaId)
    local zoneDB = Questie("ZoneDB")
    if zoneDB and zoneDB.GetUiMapIdByAreaId then
        local ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, areaId)
        if ok and type(map) == "number" then return map end
    end
    return nil
end

local function VendorSell(key)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local id = tonumber(key)
    if not (getInfo and id) then return nil end
    local ok, _, _, _, _, _, _, _, _, _, _, price = pcall(getInfo, id)
    return (ok and type(price) == "number" and price > 0) and price or nil
end

-- Skinnable mobs and what one skin gives, from ForeverArtisan's skinning log
local function SkinLog()
    local db = _G.ForeverArtisanSkinningDB
    local raw = type(db) == "table" and db.raw
    local byMob, byLevel = {}, {}
    if type(raw) ~= "table" then return byMob, byLevel end
    for _, skin in pairs(raw) do
        if type(skin) == "table" and type(skin.mob) == "string" then
            local items = {}
            for _, it in pairs(type(skin.items) == "table" and skin.items or {}) do
                if type(it) == "table" and it.id then items[tostring(it.id)] = (items[tostring(it.id)] or 0) + (it.n or 1) end
            end
            local m = byMob[skin.mob] or { n = 0, items = {} }
            byMob[skin.mob] = m
            m.n = m.n + 1
            for key, n in pairs(items) do m.items[key] = (m.items[key] or 0) + n end
            local lv = skin.level
            if type(lv) == "number" then
                local l = byLevel[lv] or { n = 0, items = {} }
                byLevel[lv] = l
                l.n = l.n + 1
                for key, n in pairs(items) do l.items[key] = (l.items[key] or 0) + n end
            end
        end
    end
    return byMob, byLevel
end

-- Skinnable mobs ForeverArtisan saw, by name: levels, the zone you skinned them most in, the map spot
local function SkinMobs()
    local db = _G.ForeverArtisanSkinningDB
    local zones = type(db) == "table" and db.zones
    local out = {}
    if type(zones) ~= "table" then return out end
    for _, z in pairs(zones) do
        if type(z) == "table" and type(z.mobs) == "table" then
            for name, m in pairs(z.mobs) do
                if type(m) == "table" and (not out[name] or (m.n or 0) > out[name].n) then
                    out[name] = { n = m.n or 0, minL = m.minL, maxL = m.maxL or m.minL, zone = z.zone or "?", map = z.mapID }
                end
            end
        end
    end
    local raw = type(db.raw) == "table" and db.raw or {}
    local sums = {}
    for _, skin in pairs(raw) do
        local m = type(skin) == "table" and out[skin.mob]
        if m and skin.mapID == m.map and skin.x and skin.y then
            local sm = sums[skin.mob] or { 0, 0, 0 }
            sums[skin.mob] = sm
            sm[1], sm[2], sm[3] = sm[1] + skin.x, sm[2] + skin.y, sm[3] + 1
        end
    end
    for name, sm in pairs(sums) do out[name].x, out[name].y = sm[1] / sm[3], sm[2] / sm[3] end
    return out
end

-- Skinning skill a mob needs
local function SkinReq(level)
    if level <= 10 then return 1 end
    if level <= 20 then return (level - 10) * 10 end
    return level * 5
end

---------------------------------------------------------------- the pass

local state = { rows = nil, t = nil, busy = false }
FM.farm = state

function FM.FarmBusy()
    return state.busy
end

-- The Farm filters now: the Mob level range for this level and whether elites are listed (FRV-298)
local function FarmFilters(level)
    local set = FM.FilterSet and FM.FilterSet("farm") or {}
    local lo, hi = FM.FarmLevelRange(set, level)
    return lo, hi, set.farmElites == true
end

function FM.ComputeFarm(onDone)
    if state.busy then
        state.again = true -- a filter changed while a pass runs: one more pass when it ends
        return
    end
    state.busy = true
    state.again = false
    local r = FM.R()
    local view = FM.FpView(r.last)
    local now = FM.Now()
    local nowMinutes = math_floor((now - (FM.EPOCH or 0)) / 60)
    local farm = r.farm or {}
    local mobs = farm.mobs or {}
    local level = UnitLevel and UnitLevel("player") or 1
    if FM.IsSecret(level) or type(level) ~= "number" then level = 1 end
    local lo, hi, elites = FarmFilters(level)
    local skinSkill = FM.SkinningSkill and FM.SkinningSkill() or 0
    local skinByMob, skinByLevel = SkinLog()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if FM.IsSecret(faction) then faction = nil end

    -- what one unit of an item is worth to you: the value, where it sells ("AH" or "vendor") and the vendor's price
    local values = {}
    local function Value(key)
        local v = values[key]
        if v then return v[1], v[2], v[3] end
        local value, src = 0, nil
        local p = view.Get(key)
        if p and p.ladder[1] then
            local others = p.qty - (p.own or 0)
            local sell = math_max(FM.MinListPrice(key, p), p.ladder[1][1] - 1)
            if others < 3 then
                -- a lone listing says little: the usual price when it is lower
                local usual = FM.UsualPrice and FM.UsualPrice(key, now)
                if usual and usual < sell then sell = usual end
            end
            value, src = sell * (1 - AH_CUT), "AH"
        end
        local vendor = VendorSell(key) or 0
        if vendor > value then value, src = vendor, "vendor" end
        values[key] = { value, src, vendor }
        return value, src, vendor
    end

    -- buyers of an item per day (FM.Buyers in trade/Calc.lua, as Picks and the flip rule read them), false without a
    -- figure
    local buyers = {}
    local function Buyers(key)
        local b = buyers[key]
        if b ~= nil then return b or nil end
        b = false
        local item = type(r.items) == "table" and r.items[key]
        if item and FM.Buyers and FM.DetailRecords then
            local ok, out = pcall(FM.Buyers, FM.DetailRecords(item), nowMinutes)
            if ok and type(out) == "table" and type(out.perDay) == "number" then b = out.perDay end
        end
        buyers[key] = b
        return b or nil
    end

    -- one item of a row (FRV-297): rate = units per kill at kph kills per hour. { key, rate, value (one unit), per (a
    -- kill's worth with the market's depth), paper (without it), noBuyers (an AH good without a buyers figure), cut
    -- (the depth cut it: perDay, units of a session, sellable = the units sold at the AH price) }
    local function Part(key, rate, kph)
        local value, src, vendor = Value(key)
        local part = { key = key, rate = rate, value = value, per = rate * value, paper = rate * value }
        if src == "AH" and rate > 0 and value > 0 then
            local perDay = Buyers(key)
            if perDay == nil then
                part.noBuyers = true
            else
                local units = kph * FARM_SESSION_HOURS * rate
                local total, cut, sellable = FM.FarmDepthValue(units, value, vendor, perDay)
                if cut then
                    part.per = total / units * rate
                    part.cut, part.perDay, part.units, part.sellable = true, perDay, units, sellable
                end
            end
        end
        return part
    end

    -- what one skin is worth per kill at a row's pace; the most valuable skin item goes to row.skinKey / row.skinPer,
    -- every item to row.skinParts
    local function SkinValue(log, row, kph)
        local skin, paper = 0, 0
        row.skinParts = {}
        for key, n in pairs(log.items) do
            local part = Part(key, n / log.n, kph)
            skin, paper = skin + part.per, paper + part.paper
            row.skinParts[#row.skinParts + 1] = part
            if part.per > (row.skinPer or 0) then row.skinKey, row.skinPer = key, part.per end
        end
        table.sort(row.skinParts, function(a, b) return a.per > b.per end)
        return skin, paper
    end

    -- kills per hour: yours, and an elite's (FRV-298)
    local kph, kphOwn = FM.FarmPace(farm.active, farm.kills, DEFAULT_KPH)
    local eliteKph, eliteOwn = FM.FarmPace(farm.eliteActive, farm.eliteKills, ELITE_KPH)

    local candidates, rows = {}, {}
    local rejected = {} -- names of mobs left out as friendly, of a dungeon or of a rank not listed: no skin row either
    local questieItems = {} -- items Questie's drop table rates mob by mob: never in your average (FRV-299)
    local wowhead
    local dropDB = Questie("DropDB")
    if dropDB then wowhead = dropDB.tableWowhead end
    state.questie = type(wowhead) == "table"

    -- your average coins and other loot per corpse at a level, valued at a pace (FRV-299): { coins, loot, paper,
    -- kills, cut (how many of its items the market's depth cut) }, nil under 10 corpses
    local averages, averageValues = {}, {}
    local function AverageAt(lv, pace)
        local a = averages[lv]
        if a == nil then
            a = FM.FarmAverage(mobs, lv, questieItems) or false
            averages[lv] = a
        end
        if not a then return nil end
        local id = lv .. ":" .. math_floor(pace + 0.5)
        local v = averageValues[id]
        if v then return v end
        local loot, paper, cut = 0, 0, 0
        for key, n in pairs(a.items) do
            local part = Part(key, n / a.kills, pace)
            loot, paper = loot + part.per, paper + part.paper
            if part.cut then cut = cut + 1 end
        end
        v = { coins = a.coins, loot = loot, paper = paper, kills = a.kills, cut = cut }
        averageValues[id] = v
        return v
    end

    -- a row's kills per hour: yours or an elite's, at most 12 per spawn point; and why
    local function RowPace(row)
        local rate, own = kph, kphOwn
        if row.elite then rate, own = eliteKph, eliteOwn end
        row.paceOwn = own
        if row.spawns and row.spawns > 0 and row.spawns * RESPAWN_PER_HOUR < rate then
            rate, row.spawnCapped = row.spawns * RESPAWN_PER_HOUR, true
        end
        row.kph = rate
    end

    -- a row's sums: per kill and per hour with the market's depth, the same without it (paper), and how sure it is
    local function Finish(row, paper)
        row.perKill = row.items + row.coins + row.loot + row.skin
        row.gph = row.kph * row.perKill
        row.paperGph = row.kph * (paper + row.coins)
        local noBuyers, cut = 0, 0
        for _, list in ipairs({ row.parts, row.skinParts or {} }) do
            for _, part in ipairs(list) do
                if part.noBuyers then noBuyers = noBuyers + 1 end
                if part.cut then cut = cut + 1 end
            end
        end
        row.noBuyers, row.cutParts = noBuyers, cut -- the tooltip says why a row is a guess
        row.sure = FM.FarmSure({ drops = row.dropSource == "your kills" and "yours" or row.dropSource == "Questie" and "rates" or nil,
            average = row.lootKills ~= nil, paceOwn = row.paceOwn, noBuyers = noBuyers, cut = cut })
    end

    local function Steps()
        -- 1. drops per NPC from Questie's table
        local perNpc = {}
        local items = {}
        if type(wowhead) == "table" then
            for itemId in pairs(wowhead) do
                items[#items + 1] = itemId
                questieItems[tostring(itemId)] = true
            end
        end
        FM.RunSliced(items, 150, function(itemId)
            local ok, err = pcall(function()
            local key = tostring(itemId)
            local value = Value(key)
            if value <= 0 then return end
            for npcId, rate in pairs(wowhead[itemId]) do
                if type(rate) == "number" and rate > 0 and type(npcId) == "number" then
                    local e = perNpc[npcId]
                    if not e then
                        e = { value = 0, drops = {} }
                        perNpc[npcId] = e
                    end
                    e.value = e.value + rate / 100 * value
                    e.drops[#e.drops + 1] = { key = key, rate = rate / 100 }
                end
            end
            end)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end, function()
            -- 2. mobs worth a look: enough drop value, or ones you killed yourself
            for npcId, e in pairs(perNpc) do
                if e.value >= MIN_DROP_VALUE then candidates[#candidates + 1] = { id = npcId, q = e } end
            end
            for npc, mob in pairs(mobs) do
                local id = tonumber(npc)
                if id and not perNpc[id] and FM.FarmKills(mob) >= OWN_COINS_FROM then
                    candidates[#candidates + 1] = { id = id }
                end
            end
            FM.RunSliced(candidates, 120, function(c)
                local ok, err = pcall(function()
                local info = FM.QuestieNPC(c.id)
                local own = mobs[tostring(c.id)]
                local minL = info and info.minLevel or (own and own.lv)
                local maxL = info and info.maxLevel or minL
                if not minL then return end
                if not FM.FarmLevelFits(minL, maxL, lo, hi) then return end
                local name = (info and info.name) or (own and own.n) or ("NPC " .. c.id)
                local kills = own and FM.FarmKills(own) or 0
                -- where: the zone with the most spawn points outside dungeons
                local bestZone, bestCount = nil, 0
                if info then
                    -- rare, rare elite and boss never, an elite with the Elites checkbox (FRV-298); no skin row by its
                    -- name below either
                    if not FM.FarmRankListed(info.rank, elites) then
                        rejected[name] = true
                        return
                    end
                    local hostile = FM.FarmHostile(info.friendlyToFaction, faction)
                    local listed, worldSpawns
                    if hostile then
                        listed, worldSpawns, bestZone, bestCount = FM.FarmSpawnsListed(info.spawns, IsDungeon, kills > 0)
                    end
                    if not listed then
                        -- friendly, or spawns only in dungeons: no skin row by its name below either (a mob with no
                        -- spawn known can share its name with one of the world)
                        if not hostile or (type(info.spawns) == "table" and next(info.spawns) ~= nil) then
                            rejected[name] = true
                        end
                        return
                    end
                end
                local avgLevel = (minL + maxL) / 2
                local row = { npc = c.id, mobName = name, minL = minL, maxL = maxL, parts = {},
                    elite = info ~= nil and info.rank == 1 }
                row.zone = bestZone and AreaName(bestZone) or (own and own.z) or "?"
                row.zoneId, row.spawns = bestZone, bestCount
                if bestZone and info.spawns[bestZone] then
                    local sx, sy, n = 0, 0, 0
                    for _, pt in ipairs(info.spawns[bestZone]) do
                        if type(pt) == "table" and pt[1] and pt[2] then
                            sx, sy, n = sx + pt[1], sy + pt[2], n + 1
                        end
                    end
                    if n > 0 then row.x, row.y = sx / n, sy / n end
                end
                RowPace(row)
                -- drops: yours after enough kills, else Questie's rates; each valued with the market's depth
                row.kills = kills
                local items, paper, mainKey, mainValue = 0, 0, nil, 0
                local function AddPart(key, rate)
                    local part = Part(key, rate, row.kph)
                    if part.paper <= 0 then return end
                    items, paper = items + part.per, paper + part.paper
                    row.parts[#row.parts + 1] = part
                    if part.per > mainValue then mainKey, mainValue = key, part.per end
                end
                if own and kills >= OWN_DROPS_FROM then
                    row.dropSource = "your kills"
                    for key, n in pairs(own.d or {}) do AddPart(key, n / kills) end
                elseif c.q then
                    row.dropSource = "Questie"
                    for _, d in ipairs(c.q.drops) do AddPart(d.key, d.rate) end
                end
                -- coins: yours with this mob, else your average at its level; while the drops are not yours, your
                -- average of the other loot at its level too (FRV-299)
                local coins, loot = 0, 0
                if own and kills >= OWN_COINS_FROM then
                    coins, row.coinsSource = (own.c or 0) / kills, "your kills"
                end
                if row.dropSource ~= "your kills" then
                    local avg = AverageAt(avgLevel, row.kph)
                    if avg then
                        if not row.coinsSource then coins, row.coinsSource = avg.coins, "your average" end
                        loot, paper = avg.loot, paper + avg.paper
                        row.lootKills, row.lootPaper, row.lootCut = avg.kills, avg.paper, avg.cut
                    end
                end
                -- skins: ForeverArtisan's skinning log when it has the mob, your farm log's skins only otherwise
                -- (FRV-295: both tell a skin by the Skinning cast now, ForeverArtisan's holds the skins from before)
                local skin = 0
                if skinSkill > 0 and skinSkill >= SkinReq(maxL) then
                    local log, source = skinByMob[name], "ForeverArtisan"
                    if not (log and log.n > 0) and own and (own.s or 0) >= 5 then
                        log, source = { n = own.s, items = own.sk or {} }, "your skins"
                    end
                    if log and log.n > 0 then
                        local skinPaper
                        skin, skinPaper = SkinValue(log, row, row.kph)
                        paper = paper + skinPaper
                        row.skinSource = source
                    end
                end
                row.items, row.coins, row.loot, row.skin = items, coins, loot, skin
                Finish(row, paper)
                if row.perKill <= 0 then return end
                row.key = mainKey or (own and next(own.d or {})) or "0"
                table.sort(row.parts, function(a, b) return a.per > b.per end)
                rows[#rows + 1] = row
                end)
                if not ok and geterrorhandler then geterrorhandler()(err) end
            end, function()
                -- beasts with no drops worth a note but skins: from ForeverArtisan's skinning log (not one the pass
                -- left out as friendly, of a dungeon or of a rank not listed; the log has names only, so the rank of
                -- one the farm log knows by its NPC ID is read here, FRV-298)
                if skinSkill > 0 then
                    local listed = {}
                    for name in pairs(rejected) do listed[name] = true end
                    for _, row in ipairs(rows) do listed[row.mobName] = true end
                    for name, m in pairs(SkinMobs()) do
                        local log = skinByMob[name]
                        if not listed[name] and m.minL and FM.FarmLevelFits(m.minL, m.maxL, lo, hi) and log and log.n > 0
                            and skinSkill >= SkinReq(m.maxL) then
                            local ownId = farm.names and farm.names[name]
                            local info = ownId and FM.QuestieNPC(tonumber(ownId))
                            if not info or FM.FarmRankListed(info.rank, elites) then
                                local own = ownId and mobs[ownId]
                                local kills = own and FM.FarmKills(own) or 0
                                local row = { mobName = name, minL = m.minL, maxL = m.maxL, zone = m.zone,
                                    uiMap = m.map, x = m.x, y = m.y, parts = {}, items = 0, loot = 0,
                                    skinSource = "ForeverArtisan", dropSource = "-", kills = kills,
                                    elite = info ~= nil and info.rank == 1 }
                                RowPace(row)
                                local skin, paper = SkinValue(log, row, row.kph)
                                row.coins = (own and kills >= OWN_COINS_FROM) and (own.c or 0) / kills or 0
                                if row.coins > 0 then row.coinsSource = "your kills" end
                                row.skin = skin
                                Finish(row, paper)
                                if row.perKill > 0 then
                                    row.key = row.skinKey or next(log.items) or "0"
                                    rows[#rows + 1] = row
                                end
                            end
                        end
                    end
                end
                table.sort(rows, function(a, b) return a.gph > b.gph end)
                for i = #rows, MAX_ROWS + 1, -1 do rows[i] = nil end
                for i, row in ipairs(rows) do row.rank = i end
                state.rows = rows
                state.t = r.last and r.last.t
                state.at = now
                state.kph, state.kphOwn = kph, kphOwn
                state.eliteKph, state.eliteOwn = eliteKph, eliteOwn
                state.level = level
                state.lo, state.hi, state.elites = lo, hi, elites
                state.skinSkill = skinSkill
                state.busy = false
                if FM.RefreshTable then FM.RefreshTable() end
                if onDone then onDone() end
                -- the filters changed while it ran: once more with them
                if state.again then FM.ComputeFarm() end
            end)
        end)
    end
    local ok, err = pcall(Steps)
    if not ok then
        state.busy = false
        if geterrorhandler then geterrorhandler()(err) end
    end
end

-- The Farm tab wants rows: compute after a new scan, a level-up, a change of its filters, or 10 minutes
function FM.EnsureFarm()
    local r = FM.R()
    local level = UnitLevel and UnitLevel("player") or 1
    if FM.IsSecret(level) or type(level) ~= "number" then level = 1 end
    if state.busy then return end
    local lo, hi, elites = FarmFilters(level)
    if not state.rows or state.t ~= (r.last and r.last.t) or state.level ~= level or FM.Now() - (state.at or 0) > 600
        or state.lo ~= lo or state.hi ~= hi or state.elites ~= elites then
        FM.ComputeFarm()
    end
end

-- A Farm filter changed (ui/Table.lua, FRV-298): the pass again with the new range or elites (once more after the one
-- that runs)
function FM.FarmFiltersChanged()
    FM.ComputeFarm()
end

-- Click on a farm row: a TomTom arrow to the middle of the mob's spawns
function FM.FarmWaypoint(row)
    local tomtom = _G.TomTom
    if not (row and (row.zoneId or row.uiMap) and row.x and row.y) then
        FM.Print("No spawn points known for " .. (row and row.mobName or "?") .. ".")
        return
    end
    local map = row.uiMap or UiMap(row.zoneId)
    if tomtom and tomtom.AddWaypoint and map then
        local ok = pcall(tomtom.AddWaypoint, tomtom, map, row.x / 100, row.y / 100, { title = row.mobName, persistent = false })
        if ok then
            FM.Print(string.format("TomTom arrow: %s, %s (%.1f, %.1f)", row.mobName, row.zone, row.x, row.y))
            return
        end
    end
    FM.Print(string.format("%s: %s (%.1f, %.1f)", row.mobName, row.zone, row.x, row.y))
end
