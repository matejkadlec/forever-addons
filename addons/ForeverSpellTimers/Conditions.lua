local _, ns = ...

-- When a text of the AddOn may show, without game calls (tests/foreverspelltimers/ runs it outside the client): the
-- conditions a player ticks, their check, and which of them holds. The settings belong to whoever shows the text; what
-- the client tells is read in ConditionState.lua.
--
-- A state is a plain table:
--   inCombat      in a fight
--   sinceCombat   seconds since the last fight ended, nil before the first one after a login or loading screen
--   instanceType  the second answer of IsInInstance(), nil when it is not known
--   isDead        dead or a ghost
--   isOnTaxi      on a flight path
--   hasStacks     stacks are left; only the one who shows the text knows it

local ipairs = ipairs
local math_floor = math.floor
local pairs = pairs
local tonumber = tonumber
local type = type

-- "Seconds after combat"
ns.AFTER_COMBAT = { min = 5, max = 120 }

-- Instance types that are a battleground; every other one but "none" counts as a dungeon or raid
local BATTLEGROUNDS = { pvp = true, arena = true }

-- True for the seconds after a fight that the settings ask for
local function IsAfterCombat(settings, state)
    return settings.inCombat and settings.afterCombat and state.sinceCombat ~= nil
        and state.sinceCombat < settings.afterCombatSeconds
end

-- The conditions in the settings' order. key: its setting, name: its label
-- isChild: it extends another one and does nothing alone
local CONDITIONS = {
    { key = "always", name = "Always", Holds = function() return true end },
    { key = "inCombat", name = "In combat", Holds = function(_, state) return state.inCombat end },
    { key = "afterCombat", name = "Keep showing after combat", isChild = true, Holds = IsAfterCombat },
    { key = "stacksLeft", name = "While stacks are left", Holds = function(_, state) return state.hasStacks end },
    {
        key = "inDungeon", name = "In a dungeon or raid",
        Holds = function(_, state)
            return state.instanceType ~= nil and state.instanceType ~= "none" and not BATTLEGROUNDS[state.instanceType]
        end
    },
    {
        key = "inBattleground", name = "In a battleground",
        Holds = function(_, state) return BATTLEGROUNDS[state.instanceType or "none"] end
    }
}

-- The label of each condition: [key] = name
ns.CONDITION_NAMES = {}
for _, condition in ipairs(CONDITIONS) do
    ns.CONDITION_NAMES[condition.key] = condition.name
end

-- The default conditions; afterCombatSeconds is the number of afterCombat
function ns.DefaultConditions()
    return {
        always = false, inCombat = true, afterCombat = false, afterCombatSeconds = 30, stacksLeft = true,
        inDungeon = true, inBattleground = true
    }
end

-- One setting checked: the number whole and in its limits, the others true or false; nil if the value is not valid
function ns.CleanCondition(key, value)
    if key == "afterCombatSeconds" then
        value = tonumber(value)
        if not value or value ~= value then
            return nil
        end
        local limit = ns.AFTER_COMBAT
        value = math_floor(value + 0.5)
        return value < limit.min and limit.min or value > limit.max and limit.max or value
    end
    if ns.CONDITION_NAMES[key] and type(value) == "boolean" then
        return value
    end
    return nil
end

-- Check saved conditions in place, broken or missing ones get their defaults; returns the table
function ns.CleanConditions(saved)
    if type(saved) ~= "table" then
        saved = {}
    end
    for key, default in pairs(ns.DefaultConditions()) do
        local checked = ns.CleanCondition(key, saved[key])
        if checked == nil then
            checked = default
        end
        saved[key] = checked
    end
    return saved
end

-- Which condition lets the text show: its key, nil when none holds or the player is dead or on a flight path
function ns.FindCondition(settings, state)
    if state.isDead or state.isOnTaxi then
        return nil
    end
    for _, condition in ipairs(CONDITIONS) do
        if settings[condition.key] and condition.Holds(settings, state) then
            return condition.key
        end
    end
    return nil
end

-- The same as words, for /fst debug
function ns.DescribeCondition(settings, state)
    local key = ns.FindCondition(settings, state)
    return key and "shown by \"" .. ns.CONDITION_NAMES[key] .. "\""
        or state.isDead and "hidden, you are dead or a ghost"
        or state.isOnTaxi and "hidden, you are on a flight path"
        or "hidden, no condition holds"
end

-- Seconds until a condition ends by time alone, with no event to tell it; nil without such an end
function ns.ConditionEndsIn(settings, state)
    return not state.inCombat and IsAfterCombat(settings, state) and settings.afterCombatSeconds - state.sinceCombat or nil
end

-- True if at least one condition is on that can show the text
function ns.HasCondition(settings)
    for _, condition in ipairs(CONDITIONS) do
        if settings[condition.key] and not condition.isChild then
            return true
        end
    end
    return false
end
