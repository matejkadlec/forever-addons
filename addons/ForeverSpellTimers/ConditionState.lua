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
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED" }
-- The client can tell these before UnitOnTaxi and UnitIsDeadOrGhost answer the new way: read once more so much later
local READ_AGAIN = { PLAYER_DEAD = true, PLAYER_ALIVE = true, PLAYER_UNGHOST = true, PLAYER_CONTROL_LOST = true,
    PLAYER_CONTROL_GAINED = true }
local READ_AGAIN_DELAY = 0.5
-- The timer of a timed condition runs this much longer, so the time is surely over then
local END_MARGIN = 0.05

local frame = CreateFrame("Frame")
-- [consumer] = true; a consumer: { GetSettings(): its conditions, OnChange(): the answer may have changed }
local consumers = {}
local inCombat = false
local combatEndedAt = nil -- GetTime() of the last fight's end, nil before the first one, after death or a loading screen
local instanceType = nil
local isDead, isOnTaxi = false, false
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
    if isDead then
        combatEndedAt = nil
    end
end

-- Start over: a login, a loading screen, or nobody listened until now
local function ReadAll()
    inCombat = IsTrue(InCombatLockdown())
    combatEndedAt = nil
    ReadPlayer()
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
    state.sinceCombat = combatEndedAt and GetTime() - combatEndedAt or nil
    state.instanceType = instanceType
    state.isDead = isDead
    state.isOnTaxi = isOnTaxi
    return state
end

local function TellConsumers()
    for consumer in pairs(consumers) do
        consumer.OnChange()
    end
end

-- A timed condition ends without an event: a timer tells every consumer whose text it keeps up now
local function ScheduleEnds()
    endCheck = endCheck + 1
    local check = endCheck
    local state = ns.GetConditionState()
    for consumer in pairs(consumers) do
        local seconds = ns.ConditionEndsIn(consumer.GetSettings(), state)
        if seconds then
            C_Timer.After(seconds + END_MARGIN, function()
                if check == endCheck and consumers[consumer] then
                    consumer.OnChange()
                end
            end)
        end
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
        ReadAll()
    elseif next(consumers) == nil then
        frame:UnregisterAllEvents()
        inCombat = false
    end
    ScheduleEnds()
end

frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat, combatEndedAt = true, nil
        ReadPlayer()
    elseif event == "PLAYER_REGEN_ENABLED" then
        combatEndedAt = inCombat and GetTime() or combatEndedAt
        inCombat = false
        -- a fight that ended with the player's death has nothing after it
        ReadPlayer()
    elseif event == "PLAYER_ENTERING_WORLD" then
        ReadAll()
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
