local _, ns = ...

-- The game side of Conditions.lua: one frame that reads what the conditions go by and tells everyone who shows a text by
-- them when the answer may have changed. It listens only while there is such a text.

-- Cache frequently used functions
local next = next
local pairs = pairs
local CreateFrame = CreateFrame
local GetTime = GetTime

local IsSecret = ns.IsSecret

local EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
    "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_UPDATE_RESTING", "PLAYER_TARGET_CHANGED", "GROUP_JOINED", "GROUP_LEFT",
    "GROUP_ROSTER_UPDATE" }
-- The client can tell these before UnitOnTaxi, UnitIsDeadOrGhost, IsMounted and IsResting answer the new way: read once
-- more so much later
local READ_AGAIN = { PLAYER_DEAD = true, PLAYER_ALIVE = true, PLAYER_UNGHOST = true, PLAYER_CONTROL_LOST = true,
    PLAYER_CONTROL_GAINED = true, PLAYER_MOUNT_DISPLAY_CHANGED = true, PLAYER_UPDATE_RESTING = true }
local READ_AGAIN_DELAY = 0.5
-- The timer of a timed condition runs this much longer, so the time is surely over then
local END_MARGIN = 0.05
-- The player's own party or raid; a battleground's team is of the other category
local HOME_GROUP = LE_PARTY_CATEGORY_HOME or 1

local frame = CreateFrame("Frame")
-- [consumer] = true; a consumer: { GetSettings(): its conditions, OnChange(): the answer may have changed }
local consumers = {}
local inCombat = false
local combatStartedAt = nil -- GetTime() of this fight's start, or of the first look at it; nil out of one
local combatEndedAt = nil -- GetTime() of the last fight's end, nil before the first one, after death or a loading screen
local instanceType = nil
local isDead, isOnTaxi = false, false
local isMounted, isResting = false, false
local isAttackable, hasEnemy = false, false -- the target: one the player can attack, and one of them that lives
local groupJoinedAt = nil -- GetTime() of joining the group, or of the first look at it; nil without a group
local endCheck = 0 -- number of the newest end timer, older ones do nothing

-- A yes or no of the client; a hidden one counts as no
local function IsTrue(value)
    return not IsSecret(value) and value == true
end

-- Read where and how the player is
local function ReadPlayer()
    local _, kind = IsInInstance()
    instanceType = not IsSecret(kind) and kind or nil
    isDead = IsTrue(UnitIsDeadOrGhost("player"))
    isOnTaxi = IsTrue(UnitOnTaxi("player"))
    isMounted = IsTrue(IsMounted())
    isResting = IsTrue(IsResting())
    if isDead then
        combatEndedAt = nil
    end
end

-- Read whether the target is a living enemy; returns whether the answer is another one. The target's UNIT_HEALTH says
-- only when to ask again whether it lives (it dies, it is revived), so it is listened to while the target can be attacked
local function ReadTarget()
    local wasAttackable, hadEnemy = isAttackable, hasEnemy
    isAttackable = IsTrue(UnitExists("target")) and IsTrue(UnitCanAttack("player", "target"))
    hasEnemy = false
    if isAttackable then
        local isTargetDead = UnitIsDead("target")
        hasEnemy = not IsSecret(isTargetDead) and not isTargetDead
    end
    if isAttackable and not wasAttackable then
        frame:RegisterUnitEvent("UNIT_HEALTH", "target")
    elseif wasAttackable and not isAttackable then
        frame:UnregisterEvent("UNIT_HEALTH")
    end
    return hasEnemy ~= hadEnemy
end

-- Read whether the player is in a group; the time in one that is known already goes on
local function ReadGroup()
    if IsTrue(IsInGroup(HOME_GROUP)) then
        groupJoinedAt = groupJoinedAt or GetTime()
    else
        groupJoinedAt = nil
    end
end

-- Start over: a login, a loading screen, or nobody listened until now
local function ReadAll()
    inCombat = IsTrue(InCombatLockdown())
    combatStartedAt = inCombat and GetTime() or nil
    combatEndedAt = nil
    ReadPlayer()
    ReadTarget()
    ReadGroup()
end

-- True in a fight, as the client's events tell it
function ns.IsInCombat()
    return inCombat
end

-- The state for ns.FindCondition; a consumer adds what only it knows
-- state: its table of an earlier call to fill again, so asking every frame makes no new one (FRV-945); a new one
-- without it
function ns.GetConditionState(state)
    state = state or {}
    state.inCombat = inCombat
    state.combatStartedAt = combatStartedAt
    state.sinceCombat = combatEndedAt and GetTime() - combatEndedAt or nil
    state.instanceType = instanceType
    state.isDead = isDead
    state.isOnTaxi = isOnTaxi
    state.groupSeconds = groupJoinedAt and GetTime() - groupJoinedAt or nil
    state.hasEnemy = hasEnemy
    state.isMounted = isMounted
    state.isResting = isResting
    return state
end

local function TellConsumers()
    for consumer in pairs(consumers) do
        consumer.OnChange()
    end
end

-- A timed condition ends or starts without an event: a timer tells every consumer whose text it keeps up now, or whose
-- text it will bring
local function ScheduleEnds()
    endCheck = endCheck + 1
    local check = endCheck
    local state = ns.GetConditionState()
    local function TellIn(consumer, seconds)
        if seconds then
            C_Timer.After(seconds + END_MARGIN, function()
                if check == endCheck and consumers[consumer] then
                    -- never by a group whose end was not told
                    ReadGroup()
                    consumer.OnChange()
                end
            end)
        end
    end
    for consumer in pairs(consumers) do
        local settings = consumer.GetSettings()
        TellIn(consumer, ns.ConditionEndsIn(settings, state))
        TellIn(consumer, ns.ConditionStartsIn(settings, state))
    end
end

-- A consumer's conditions changed: the end of a timed one is another now
function ns.RefreshConditions()
    ScheduleEnds()
    TellConsumers()
end

-- Tell a consumer of changes from now on, or no longer
function ns.WatchConditions(consumer, isOn)
    isOn = isOn and true or nil
    if consumers[consumer] == isOn then
        return
    end
    local wasIdle = next(consumers) == nil
    consumers[consumer] = isOn
    if isOn and wasIdle then
        for _, event in pairs(EVENTS) do
            frame:RegisterEvent(event)
        end
        -- a target that turns hostile or friendly while it is the target: a duel, an NPC (as Blizzard's TargetFrame.lua)
        frame:RegisterUnitEvent("UNIT_FACTION", "player", "target")
        ReadAll()
    elseif next(consumers) == nil then
        frame:UnregisterAllEvents()
        inCombat, isAttackable, hasEnemy, groupJoinedAt, combatStartedAt = false, false, false, nil, nil
    end
    ScheduleEnds()
end

-- Follow the group: only the player's own party or raid counts, and joining one starts its time
local function OnGroupEvent(event, groupKind)
    if event == "GROUP_ROSTER_UPDATE" or IsSecret(groupKind) then
        -- also a group that was there at a login before the client told it
        ReadGroup()
    elseif groupKind == HOME_GROUP then
        groupJoinedAt = event == "GROUP_JOINED" and GetTime() or nil
    end
end

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "UNIT_HEALTH" or event == "UNIT_FACTION" or event == "PLAYER_TARGET_CHANGED" then
        -- often in a fight, and mostly it changes nothing; no condition is timed by the target
        if ReadTarget() then
            TellConsumers()
        end
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat, combatStartedAt, combatEndedAt = true, GetTime(), nil
        ReadPlayer()
        ReadTarget()
    elseif event == "PLAYER_REGEN_ENABLED" then
        combatEndedAt = inCombat and GetTime() or combatEndedAt
        inCombat, combatStartedAt = false, nil
        -- a fight that ended with the player's death has nothing after it
        ReadPlayer()
    elseif event == "PLAYER_ENTERING_WORLD" then
        ReadAll()
    elseif event == "GROUP_JOINED" or event == "GROUP_LEFT" or event == "GROUP_ROSTER_UPDATE" then
        OnGroupEvent(event, ...)
    else
        ReadPlayer()
        if READ_AGAIN[event] then
            C_Timer.After(READ_AGAIN_DELAY, function()
                ReadPlayer()
                TellConsumers()
            end)
        end
    end
    ScheduleEnds()
    TellConsumers()
end)
