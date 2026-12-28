local _, ns = ...

-- When a text of the AddOn may show, without game calls (tests/foreverspelltimers/ runs it outside the client): the
-- conditions a player ticks and which of them holds. The settings belong to whoever shows the text; what
-- the client tells is read in ConditionState.lua.
--
-- A state is a plain table:
--   inCombat      in a fight
--   combatStartedAt   GetTime() of its start, nil out of one; no condition goes by it, the reminders do
--   sinceCombat   seconds since the last fight ended, nil before the first one after a login or loading screen
--   instanceType  the second answer of IsInInstance(), nil when it is not known
--   isDead        dead or a ghost
--   isOnTaxi      on a flight path
--   hasStacks     stacks are left; only the one who shows the text knows it
--   groupSeconds  seconds in the party or raid the player is in, nil without one; a battleground's own team is none
--   hasEnemy      the target is a living enemy the player can attack
--   isMounted     on a mount
--   isResting     in a city or an inn

local ipairs = ipairs

-- "Seconds after combat"
ns.AFTER_COMBAT = { min = 5, max = 120 }
-- "Seconds in the group first"
ns.IN_GROUP_FIRST = { min = 0, max = 60 }

-- Instance types that are a battleground; every other one but "none" counts as a dungeon or raid
local BATTLEGROUNDS = { pvp = true, arena = true }
ns.BATTLEGROUNDS = BATTLEGROUNDS

-- True for the seconds after a fight that the settings ask for
local function IsAfterCombat(settings, state)
    return settings.inCombat and settings.afterCombat and state.sinceCombat ~= nil
        and state.sinceCombat < settings.afterCombatSeconds
end

-- True in a group that the player has been in for the seconds the settings ask for (FRV-876)
local function IsInGroupLongEnough(settings, state)
    return state.groupSeconds ~= nil and state.groupSeconds >= settings.inGroupSeconds
end

-- The conditions in the settings' order. key: its setting, name: its label
-- isChild: it extends another one and does nothing alone
-- isHiding: it works the other way round (FRV-877): out of combat it hides the text, whatever else holds
local CONDITIONS = {
    { key = "always", name = "Always", Holds = function() return true end },
    { key = "inCombat", name = "In combat", Holds = function(_, state) return state.inCombat end },
    { key = "afterCombat", name = "Keep showing after combat", isChild = true, Holds = IsAfterCombat },
    { key = "stacksLeft", name = "While stacks are left", Holds = function(_, state) return state.hasStacks end },
    { key = "inGroup", name = "In a group", Holds = IsInGroupLongEnough },
    {
        key = "inDungeon", name = "In a dungeon or raid",
        Holds = function(_, state)
            return state.instanceType ~= nil and state.instanceType ~= "none" and not BATTLEGROUNDS[state.instanceType]
        end
    },
    {
        key = "inBattleground", name = "In a battleground",
        Holds = function(_, state) return BATTLEGROUNDS[state.instanceType or "none"] end
    },
    { key = "enemyTargeted", name = "With an enemy targeted", Holds = function(_, state) return state.hasEnemy end },
    { key = "hideMounted", name = "Hide while mounted", isHiding = true, Holds = function(_, state) return state.isMounted end },
    { key = "hideResting", name = "Hide in cities and inns", isHiding = true, Holds = function(_, state) return state.isResting end }
}

-- The label of each condition: [key] = name
ns.CONDITION_NAMES = {}
for _, condition in ipairs(CONDITIONS) do
    ns.CONDITION_NAMES[condition.key] = condition.name
end

-- The default conditions; afterCombatSeconds is the number of afterCombat, inGroupSeconds the one of inGroup
function ns.DefaultConditions()
    return {
        always = false, inCombat = true, afterCombat = false, afterCombatSeconds = 30, stacksLeft = true,
        inGroup = false, inGroupSeconds = 15, inDungeon = true, inBattleground = true, enemyTargeted = false,
        hideMounted = true, hideResting = true
    }
end

-- The key of the first condition that is on and holds: of those that hide, or of those that show; nil without one
local function FindHolding(settings, state, isHiding)
    for _, condition in ipairs(CONDITIONS) do
        if (condition.isHiding or false) == isHiding and settings[condition.key] and condition.Holds(settings, state) then
            return condition.key
        end
    end
    return nil
end

-- Which condition lets the text show: its key, nil when none holds, one hides it, or the player is dead or on a flight
-- path. Second return: the key of the one that hides it. "Always" is always, and nothing hides a text in combat
-- A setting that whoever shows the text does not have (nil) does not count
function ns.FindCondition(settings, state)
    if state.isDead or state.isOnTaxi then
        return nil
    end
    local key = FindHolding(settings, state, false)
    if key and key ~= "always" and not state.inCombat then
        local hiddenBy = FindHolding(settings, state, true)
        if hiddenBy then
            return nil, hiddenBy
        end
    end
    return key
end

-- The same as words, for /fst debug
function ns.DescribeCondition(settings, state)
    local key, hiddenBy = ns.FindCondition(settings, state)
    return key and "shown by \"" .. ns.CONDITION_NAMES[key] .. "\""
        or state.isDead and "hidden, you are dead or a ghost"
        or state.isOnTaxi and "hidden, you are on a flight path"
        or hiddenBy and "hidden by \"" .. ns.CONDITION_NAMES[hiddenBy] .. "\""
        or "hidden, no condition holds"
end

-- Seconds until a condition ends by time alone, with no event to tell it; nil without such an end
function ns.ConditionEndsIn(settings, state)
    return not state.inCombat and IsAfterCombat(settings, state) and settings.afterCombatSeconds - state.sinceCombat or nil
end

-- Seconds until a condition starts to hold by time alone, the wait in a group; nil without such a start
function ns.ConditionStartsIn(settings, state)
    return settings.inGroup and state.groupSeconds ~= nil and not IsInGroupLongEnough(settings, state)
        and settings.inGroupSeconds - state.groupSeconds or nil
end

-- True if at least one condition is on that can show the text
function ns.HasCondition(settings)
    for _, condition in ipairs(CONDITIONS) do
        if settings[condition.key] and not condition.isChild and not condition.isHiding then
            return true
        end
    end
    return false
end
