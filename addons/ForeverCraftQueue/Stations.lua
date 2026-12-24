local _, ns = ...

-- The crafting station a row's recipe needs nearby (FRV-1061): a camp feature you place, such as the Sewing Machine.
-- Which recipe needs which, and the skill that places it, is StationData.lua's. The first part decides without game
-- calls (ns.StationState, ns.CampCooldown), the second reads what it asks for: your skill, your bags, the station near
-- you, and the cooldown that all camp features share, from the game or from the placement seen last.

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local string_format = string.format
local table_concat = table.concat

local L = ns.L

-- Seconds a placed camp feature stands, and the cooldown of all of them once one is placed; the Legacy perk Field Guide
-- takes up to a quarter off, which no API tells
local STANDS = 900
local COOLDOWN, SHORTEST_COOLDOWN = 3600, 2700
-- An item's cooldown up to this is the global one, which says nothing
local GLOBAL_COOLDOWN = 2
-- 2^32 ms: the client's clock starts with the computer, so a cooldown that began before it can come as a time ahead of
-- GetTime() by this much
local CLOCK_WRAP = 4294967.296

--------------------------------------------------------------------------------
-- What decides (no game calls)
--------------------------------------------------------------------------------

-- Where you stand with a station: "near" (nothing is left to do), "skill" (yours cannot place it), "cooldown" (no camp
-- feature can be placed now), "bags" (you can place the one in your bags) or "none" (you can place one but have none).
-- facts: near (true, false, or nil when the game does not say: then the one you placed yourself counts while it
-- stands), placed (seconds since you placed this station, nil: not seen), rank (your skill, false: you do not have the
-- profession, nil: not known, which is no reason), skill (what it asks for), cooldown (seconds left, nil: none), bags
function ns.StationState(facts)
    local near = facts.near
    if near == nil then
        near = facts.placed ~= nil and facts.placed >= 0 and facts.placed < STANDS
    end
    if near then
        return "near"
    end
    if facts.rank == false or (facts.rank and facts.rank < facts.skill) then
        return "skill"
    end
    if facts.cooldown then
        return "cooldown"
    end
    return facts.bags > 0 and "bags" or "none"
end

-- Seconds left of the camp features' shared cooldown, or nil. live: the game's answer for a camp feature you hold
-- (seconds, false: none runs, nil: no answer); since: seconds since you placed one (nil: not seen). A running cooldown
-- of the game wins. Its "none" counts only once the shortest cooldown is over: right after a login the client says so
-- before it knows (FRV-640)
function ns.CampCooldown(live, since)
    if live then
        return live
    end
    if not since or since < 0 or since >= (live == false and SHORTEST_COOLDOWN or COOLDOWN) then
        return nil
    end
    return COOLDOWN - since
end

-- The placement saved last ({ item, at }), or nil when it is broken, from the future or too old to matter
function ns.CleanPlaced(saved, now)
    if type(saved) ~= "table" or not ns.IsPositiveInteger(saved.item) or type(saved.at) ~= "number"
        or not (saved.at <= now and now - saved.at < COOLDOWN) then
        return nil
    end
    return { item = saved.item, at = saved.at }
end

-- A station's lines in the tooltip: how it stands, and the cooldown when it is what you wait for
function ns.StationLines(station)
    local lines = {}
    if station.state == "near" then
        return { string_format(L.STATION_NEAR, station.name) }
    end
    if station.state == "skill" then
        lines[1] = station.rank
            and string_format(L.STATION_SKILL, station.name, station.profession, station.skill, station.rank)
            or string_format(L.STATION_NO_PROFESSION, station.name, station.profession, station.skill)
    elseif station.bags > 0 then
        lines[1] = string_format(L.STATION_BAGS, station.name)
    elseif station.bank > 0 then
        lines[1] = string_format(L.STATION_BANK, station.name, station.bank)
    else
        lines[1] = string_format(L.STATION_NONE, station.name)
    end
    if station.cooldown then
        lines[2] = string_format(L.STATION_COOLDOWN, ns.FormatDuration(station.cooldown))
    end
    return lines
end

--------------------------------------------------------------------------------
-- What the game says
--------------------------------------------------------------------------------

-- A number the client shows, else nil
local function Num(value)
    if type(value) ~= "number" or ns.IsSecret(value) then
        return nil
    end
    return value
end

-- Your units of an item in your bags (the Reagent Bag is one of them), and in your bank
local function Held(itemID)
    local count = C_Item and C_Item.GetItemCount
    if not count then
        return 0, 0
    end
    local bags = Num(count(itemID)) or 0
    local all = Num(count(itemID, true, false, true)) or 0
    return bags, all > bags and all - bags or 0
end

-- Seconds an item's cooldown still runs, false when none runs, nil when the answer says nothing (none, a secret one, a
-- cooldown on hold, the global cooldown, times that do not fit each other)
local function ItemCooldown(itemID)
    local get = C_Container and C_Container.GetItemCooldown
    if not get then
        return nil
    end
    local ok, start, duration, enable = pcall(get, itemID)
    start, duration, enable = Num(start), Num(duration), Num(enable)
    if not (ok and start and duration and enable) then
        return nil
    end
    if duration <= 0 then
        return false
    end
    if enable == 0 or duration <= GLOBAL_COOLDOWN then
        return nil
    end
    local now = GetTime()
    local ahead = start > now + 1
    if ahead then
        start = start - CLOCK_WRAP
    end
    local left = start + duration - now
    if left > duration + 1 or (ahead and left <= 0) then
        return nil
    end
    return left > 0 and left or false
end

-- The game's answer for the first camp feature in your bags that has one (they share the cooldown)
local function LiveCooldown()
    for _, itemID in pairs(ns.CAMP_USE) do
        if Held(itemID) > 0 then
            local left = ItemCooldown(itemID)
            if left ~= nil then
                return left
            end
        end
    end
    return nil
end

-- Whether a recipe's station stands near you: the recipe has one spell focus, and the game says whether it is met; nil
-- when it does not say
local function IsNear(recipeID)
    local api = C_TradeSkillUI
    if not (api and api.GetRecipeRequirements) then
        return nil
    end
    local ok, requirements = pcall(api.GetRecipeRequirements, recipeID)
    if not ok or ns.IsSecret(requirements) or type(requirements) ~= "table" then
        return nil
    end
    local focus = Enum.RecipeRequirementType and Enum.RecipeRequirementType.SpellFocus or 0
    for _, requirement in ipairs(requirements) do
        if type(requirement) == "table" and not ns.IsSecret(requirement.type) and requirement.type == focus
            and not ns.IsSecret(requirement.met) and type(requirement.met) == "boolean" then
            return requirement.met
        end
    end
    return nil
end

-- The camp feature you placed last ({ item, at }, at in time()'s seconds), or nil
local function Placed()
    return type(ForeverCraftQueueDB) == "table" and ForeverCraftQueueDB.placed or nil
end

-- A successful cast of yours: when it placed a camp feature, its cooldown starts now and it stands near you
function ns.StationCast(spellID)
    if ns.IsSecret(spellID) or type(spellID) ~= "number" or not ns.CAMP_USE[spellID] then
        return
    end
    ForeverCraftQueueDB.placed = { item = ns.CAMP_USE[spellID], at = time() }
    ns.RequestRefresh()
end

-- The stations' names asked of the client once
local asked = {}

-- A station's name in the client's language, its English one until the client has the item's data
local function StationName(itemID)
    local name = ns.NameOf(itemID)
    if not name and not asked[itemID] and C_Item and C_Item.RequestLoadItemDataByID then
        asked[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return name or ns.STATIONS[itemID].name
end

-- The last answer of ns.Stations
local stations

-- How every row of the queue stands with its station: { rows = { [recipeID] = { name, state, profession, skill, rank,
-- bags, bank, cooldown, near } } (no entry for a recipe without a station), queued = { [recipeID] = true }, key = the
-- whole answer as a text (a new one asks for a redraw) }. Nothing is asked in a fight: the last answer stays, unless a
-- row came in since
function ns.Stations()
    local queue = ns.Queue()
    if stations and InCombatLockdown() then
        local keep = true
        for _, row in ipairs(queue) do
            keep = keep and stations.queued[row.recipeID]
        end
        if keep then
            return stations
        end
    end
    local rows, queued, parts = {}, {}, {}
    local placed = Placed()
    local since = placed and time() - placed.at
    local cooldown
    for _, row in ipairs(queue) do
        local itemID = ns.RECIPE_STATION[row.recipeID]
        queued[row.recipeID] = true
        if itemID then
            if cooldown == nil then
                cooldown = ns.CampCooldown(LiveCooldown(), since) or false
            end
            local data = ns.STATIONS[itemID]
            local bags, bank = Held(itemID)
            local station = {
                name = StationName(itemID), profession = row.profession, skill = data.skill,
                rank = ns.SkillOf(data.skillLine), bags = bags, bank = bank, cooldown = cooldown or nil,
                near = IsNear(row.recipeID), placed = placed and placed.item == itemID and since or nil
            }
            station.state = ns.StationState(station)
            rows[row.recipeID] = station
            parts[#parts + 1] = table_concat({ row.recipeID, station.name, station.state, tostring(station.rank), bags,
                bank, cooldown and ns.FormatDuration(cooldown) or "-" }, ":")
        end
    end
    stations = { rows = rows, queued = queued, key = table_concat(parts, ",") }
    return stations
end
