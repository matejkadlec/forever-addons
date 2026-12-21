local _, ns = ...

-- The seal cycle of the Paladin talent Unsealed Wrath without game calls (tests/foreverspelltimers/ runs it outside
-- the client): which two seals a weapon wants, how many Echo stacks there are and what to do next.
--
-- Each melee swing that lands stores a copy of the active seal as that seal's Echo buff. A landed swing without that
-- seal active uses up all its stacks. The client hides the Echo buffs in combat, so there the stacks are counted from
-- the player's swings and what came of them; a buff that can be read always wins over the count.

local ipairs = ipairs
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local pairs = pairs
local string_match = string.match
local tonumber = tonumber
local type = type

-- An Echo buff in the client's data (build 1.60.1.71346): 15 seconds, at most 3 stacks
local ECHO_DURATION = 15
local ECHO_MAX_STACKS = 3
-- What came of a swing is told at most this many seconds before or after the swing itself
local OUTCOME_WINDOW = 0.1
ns.OUTCOME_WINDOW = OUTCOME_WINDOW

-- The talent, a passive spell with one rank
ns.UNSEALED_WRATH = 1310735

-- The seals of the cycle: the spell IDs of every rank (all of them are in Spells.lua's Seals entry too) and the Echo
ns.CYCLE_SEALS = {
    righteousness = {
        name = "Seal of Righteousness",
        spellIDs = { 21084, 20154, 20287, 20288, 20289, 20290, 20291, 20292, 20293 },
        echo = 1311704
    },
    command = {
        name = "Seal of Command",
        spellIDs = { 20375, 20915, 20918, 20919, 20920 },
        echo = 1311703
    },
    fury = {
        name = "Seal of Fury",
        spellIDs = { 1311649, 1311656, 20163, 20419, 20421, 20422, 20423 },
        echo = 1311701
    }
}

-- The pair for a weapon's base speed, the slowest first: stack `target` times with one seal, release with the other
local SEAL_PAIRS = {
    { minSpeed = 3.3, stack = "command", target = 3, release = "righteousness" },
    { minSpeed = 2.6, stack = "righteousness", target = 2, release = "command" },
    { minSpeed = 0, stack = "righteousness", target = 3, release = "fury" }
}

-- What the client says about a hit on the target when it did not land (UNIT_COMBAT)
local AVOIDED = { MISS = true, DODGE = true, PARRY = true, EVADE = true, IMMUNE = true, DEFLECT = true, REFLECT = true }
local LANDED = { WOUND = true, BLOCK = true, ABSORB = true }

--------------------------------------------------------------------------------
-- The weapon and the seals
--------------------------------------------------------------------------------

-- The speed in the right half of a weapon tooltip's damage line ("Speed 3.30", "Tempo 3,30"), nil in any other text
function ns.ParseWeaponSpeed(text)
    if type(text) ~= "string" then
        return nil
    end
    local whole, fraction = string_match(text, "(%d+)[.,](%d+)")
    local speed = whole and tonumber(whole .. "." .. fraction)
    return speed and speed >= 1 and speed < 10 and speed or nil
end

-- The seal pair for a weapon's base speed, nil without a weapon
function ns.PickSealPair(speed)
    if type(speed) ~= "number" then
        return nil
    end
    -- the limits have one decimal, like the speeds of the items
    speed = math_floor(speed * 10 + 0.5) / 10
    for _, pair in ipairs(SEAL_PAIRS) do
        if speed >= pair.minSpeed then
            return pair
        end
    end
    return nil
end

local sealKeys = {}
for key, seal in pairs(ns.CYCLE_SEALS) do
    for _, spellID in ipairs(seal.spellIDs) do
        sealKeys[spellID] = key
    end
end

-- The seal a spell ID belongs to: a key of CYCLE_SEALS, "other" for every other seal, nil without a seal
function ns.SealKey(spellID)
    return spellID and (sealKeys[spellID] or "other")
end

--------------------------------------------------------------------------------
-- The Echo stacks
--------------------------------------------------------------------------------

-- echoes: [seal key] = { stacks, expires }
-- pending: { at, seal }, a swing whose outcome is not known yet; landedAt, avoidedAt: the last outcomes told
-- hasOutcomes: the client has told what came of a swing at least once
function ns.NewSealCycle()
    return { echoes = {}, hasOutcomes = false, landed = 0, avoided = 0, silent = 0 }
end

-- The stacks of one seal's Echo
function ns.GetEchoStacks(cycle, sealKey, now)
    local echo = cycle.echoes[sealKey]
    return echo and echo.expires > now and echo.stacks or 0
end

-- Forget the stacks (the player died)
function ns.ClearEchoes(cycle)
    cycle.echoes = {}
    cycle.pending = nil
end

-- Take over the Echo buffs as the client shows them; echoes: [seal key] = { stacks, expires } of every one that is up
function ns.SetEchoes(cycle, echoes, now)
    local pending = cycle.pending
    if pending and pending.seal then
        local stacks = echoes[pending.seal] and echoes[pending.seal].stacks or 0
        if stacks > ns.GetEchoStacks(cycle, pending.seal, now) then
            -- the buff already holds the stack of the last swing, it must not count twice
            cycle.pending = nil
        end
    end
    cycle.echoes = echoes
end

-- The player's main hand swung with this seal active (nil: none)
function ns.OnSwing(cycle, sealKey, now)
    if cycle.pending and now - cycle.pending.at <= OUTCOME_WINDOW then
        -- an extra attack: the talent stores one copy within 0.1 seconds
        return
    end
    -- the swing before this one, if it was not counted yet
    ns.SettleSwing(cycle, now)
    cycle.pending = { at = now, seal = sealKey }
end

-- True if a time belongs to a swing
local function IsNear(time, swingAt)
    return time ~= nil and math_abs(time - swingAt) <= OUTCOME_WINDOW
end

-- The time to keep for an outcome: one that belongs to the swing not counted yet stays, whoever hits after it
local function KeepOutcome(cycle, last, now)
    return cycle.pending and IsNear(last, cycle.pending.at) and last or now
end

-- The client told what came of a hit on the target: event as UNIT_COMBAT names it
function ns.OnHitOutcome(cycle, event, isPhysical, now)
    if AVOIDED[event] then
        cycle.avoidedAt = KeepOutcome(cycle, cycle.avoidedAt, now)
    elseif LANDED[event] and isPhysical then
        -- the holy damage of a seal is no swing
        cycle.landedAt = KeepOutcome(cycle, cycle.landedAt, now)
    end
end

-- Whether the pending swing landed. In a group others hit the target at the same moment: then it counts as landed
local function HasLanded(cycle, swingAt)
    if IsNear(cycle.landedAt, swingAt) then
        cycle.hasOutcomes = true
        cycle.landed = cycle.landed + 1
        return true
    elseif IsNear(cycle.avoidedAt, swingAt) then
        cycle.hasOutcomes = true
        cycle.avoided = cycle.avoided + 1
        return false
    end
    -- silence says that nothing was hit only on a client that tells the outcomes
    cycle.silent = cycle.silent + 1
    return not cycle.hasOutcomes
end

-- Count the pending swing; before OUTCOME_WINDOW is over it stays pending
function ns.SettleSwing(cycle, now)
    local pending = cycle.pending
    if not pending or now - pending.at < OUTCOME_WINDOW then
        return
    end
    cycle.pending = nil
    if not HasLanded(cycle, pending.at) then
        return
    end
    -- the stacks of every other seal are used up
    local stacks = pending.seal and ns.GetEchoStacks(cycle, pending.seal, now) or 0
    cycle.echoes = {}
    if pending.seal then
        stacks = math_min(stacks + 1, ECHO_MAX_STACKS)
        cycle.echoes[pending.seal] = { stacks = stacks, expires = pending.at + ECHO_DURATION }
    end
end

--------------------------------------------------------------------------------
-- What to do next
--------------------------------------------------------------------------------

-- The next step for a pair and the active seal: { action, seal, stacks, target }
--   "start"    cast the seal to stack
--   "stack"    it is active: keep hitting
--   "switch"   enough stacks: cast the seal that releases them
--   "release"  it is active and the stacks are still there: the next hit releases them
function ns.NextSealStep(cycle, pair, activeSeal, now)
    local stacks = ns.GetEchoStacks(cycle, pair.stack, now)
    local step = { stacks = stacks, target = pair.target }
    if activeSeal == pair.release and stacks > 0 then
        step.action, step.seal = "release", pair.release
    elseif stacks >= pair.target then
        step.action, step.seal = "switch", pair.release
    elseif activeSeal == pair.stack then
        step.action, step.seal = "stack", pair.stack
    else
        step.action, step.seal = "start", pair.stack
    end
    return step
end

-- The line for a step; sealName: the seal's name in the client's language
function ns.DescribeSealStep(step, sealName)
    if step.action == "stack" then
        return "Keep hitting " .. step.stacks .. "/" .. math_max(step.target, step.stacks)
    elseif step.action == "release" then
        return "Hit to release " .. step.stacks
    end
    return "Cast " .. sealName
end

-- True if the step asks for a cast
function ns.IsCastStep(step)
    return step.action == "start" or step.action == "switch"
end
