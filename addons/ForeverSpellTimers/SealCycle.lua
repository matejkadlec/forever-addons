local _, ns = ...

-- The seal cycle of the Paladin talent Unsealed Wrath without game calls (tests/foreverspelltimers/ runs it outside
-- the client): which two seals a weapon wants, how many Echo stacks there are and what to do next.
--
-- Each melee swing that lands stores a copy of the active seal as that seal's Echo buff. A landed swing without that
-- seal active uses up all its stacks. The client hides the Echo buffs in combat, so there the stacks are counted from
-- the player's swings and what came of them; a buff that can be read always wins over the count.

local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local next = next
local pairs = pairs
local string_format = string.format
local string_match = string.match
local table_concat = table.concat
local table_remove = table.remove
local tonumber = tonumber
local type = type

-- An Echo buff in the client's data (build 1.60.1.71346): 15 seconds, at most 3 stacks
local ECHO_DURATION = 15
local ECHO_MAX_STACKS = 3
-- What came of a swing is told with its hit on the screen, some tenths of a second later (FRV-839): it belongs to the
-- swing for this many seconds, or when it came just before the swing's own event
local OUTCOME_WINDOW = 0.6
local OUTCOME_LEAD = 0.1
ns.OUTCOME_WINDOW = OUTCOME_WINDOW
-- The talent stores at most one copy in this time
local PROC_GAP = 0.1
-- The last swings kept for /fst debug
local KEPT_SWINGS = 6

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
    { minSpeed = 2.6, stack = "righteousness", target = 3, release = "command" },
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
-- swings: the last swings, { at, seal, landed, avoided, told, toldAt } each: whether a hit or a miss was told in time,
-- and the first thing told with its time (for /fst debug); pending: the one not counted yet
-- lastLanded, lastAvoided: the last outcomes told while no swing waited for one, { event, at }
-- speed: seconds from one swing to the next, as the last swing told it
function ns.NewSealCycle()
    return { echoes = {}, swings = {} }
end

-- The stacks of one seal's Echo
function ns.GetEchoStacks(cycle, sealKey, now)
    local echo = cycle.echoes[sealKey]
    return echo and echo.expires > now and echo.stacks or 0
end

-- How long the stacks of one seal's Echo still last: whole seconds, the last one is 1; nil without stacks
function ns.GetEchoSecondsLeft(cycle, sealKey, now)
    if ns.GetEchoStacks(cycle, sealKey, now) == 0 then
        return nil
    end
    -- the sum of a float and 15 can end a hair past 15 seconds from now
    return math_min(ECHO_DURATION, math_ceil(cycle.echoes[sealKey].expires - now))
end

-- Forget the stacks (the player died)
function ns.ClearEchoes(cycle)
    cycle.echoes = {}
    cycle.pending = nil
end

-- Take over the Echo buffs as the client shows them; echoes: [seal key] = { stacks, expires } of every one that is up.
-- Returns false for an empty answer in a fight: it can mean a hidden buff, so the count goes on
function ns.SetEchoes(cycle, echoes, now, inFight)
    if inFight and next(echoes) == nil then
        return false
    end
    local pending = cycle.pending
    if pending and pending.seal then
        local stacks = echoes[pending.seal] and echoes[pending.seal].stacks or 0
        if stacks > ns.GetEchoStacks(cycle, pending.seal, now) then
            -- the buff already holds the stack of the last swing, it must not count twice
            cycle.pending = nil
        end
    end
    cycle.echoes = echoes
    return true
end

-- Give a swing an outcome that was told just before it; returns whether there was one
local function TakeEarlyOutcome(swing, previous, outcome)
    if not outcome or swing.at - outcome.at > OUTCOME_LEAD then
        return false
    end
    if previous and previous.toldAt == outcome.at then
        -- it was noted for the swing before, which was the last one then
        previous.told, previous.toldAt = nil, nil
    end
    if not swing.told then
        swing.told, swing.toldAt = outcome.event, outcome.at
    end
    return true
end

-- The player's main hand swung with this seal active (nil: none); speed: seconds until the next swing, if known
-- Returns true if it is known to have landed, so it can be counted at once
function ns.OnSwing(cycle, sealKey, now, speed)
    cycle.speed = speed or cycle.speed
    local swings = cycle.swings
    local last = swings[#swings]
    if last and now - last.at <= PROC_GAP then
        -- an extra attack stores no second copy
        return false
    end
    -- the swing before this one, if it was not counted yet
    ns.SettleSwing(cycle, now, true)
    local swing = { at = now, seal = sealKey }
    swing.landed = TakeEarlyOutcome(swing, last, cycle.lastLanded)
    swing.avoided = TakeEarlyOutcome(swing, last, cycle.lastAvoided)
    cycle.pending = swing
    swings[#swings + 1] = swing
    if #swings > KEPT_SWINGS then
        table_remove(swings, 1)
    end
    return swing.landed
end

-- The client told what came of a hit on the target: event as UNIT_COMBAT names it
-- Returns true if the swing that waits is known to have landed, so it can be counted at once
function ns.OnHitOutcome(cycle, event, isPhysical, now)
    -- the holy damage of a seal is no swing
    local hasLanded = LANDED[event] and isPhysical
    if not hasLanded and not AVOIDED[event] then
        return false
    end
    local last = cycle.swings[#cycle.swings]
    if last and not last.told then
        last.told, last.toldAt = event, now
    end
    local pending = cycle.pending
    if not pending or now - pending.at > OUTCOME_WINDOW then
        cycle[hasLanded and "lastLanded" or "lastAvoided"] = { event = event, at = now }
        return false
    end
    pending[hasLanded and "landed" or "avoided"] = true
    return pending.landed
end

-- Count the swing that waits; before OUTCOME_WINDOW is over only one that is known to have landed, unless isOver
function ns.SettleSwing(cycle, now, isOver)
    local pending = cycle.pending
    if not pending or not (pending.landed or isOver or now - pending.at >= OUTCOME_WINDOW) then
        return
    end
    cycle.pending = nil
    -- Only a miss that was told is one: most swings land, and the client can tell nothing at all. With a hit and a miss
    -- told, one of them is someone else's: that counts as landed too
    if pending.avoided and not pending.landed then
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

-- The last swings for /fst debug, the newest last: "WOUND +0.31 s, DODGE -0.02 s, nothing told"
function ns.DescribeSwings(cycle)
    local list = {}
    for i, swing in ipairs(cycle.swings) do
        list[i] = swing.told and string_format("%s %+.2f s", swing.told, swing.toldAt - swing.at) or "nothing told"
    end
    return #list > 0 and table_concat(list, ", ") or "none"
end

--------------------------------------------------------------------------------
-- What to do next
--------------------------------------------------------------------------------

-- True if the stacks end before the swings that are still needed for the target have landed, while the next swing can
-- still release them; speed: seconds from one swing to the next
local function RunsOut(cycle, sealKey, swings, now, speed)
    local echo = cycle.echoes[sealKey]
    if not speed or not echo then
        return false
    end
    local last = cycle.swings[#cycle.swings]
    local nextAt = last and math_max(now, last.at + speed) or now
    -- a swing whose outcome is not known yet is one of those that are needed
    local isCounting = cycle.pending and not cycle.pending.avoided
    local doneAt = (isCounting and cycle.pending.at or nextAt) + (swings - 1) * speed
    return doneAt > echo.expires and nextAt <= echo.expires
end

-- The next step for a pair and the active seal: { action, seal, stacks, target, swings, secondsLeft }
--   "start"    cast the seal to stack
--   "stack"    it is active: `swings` more hits
--   "switch"   enough stacks, or they would end before there are enough: cast the seal that releases them
--   "release"  it is active and the stacks are still there: the next hit releases them
-- secondsLeft: how long the stacks still last, nil without any
-- weaponSpeed: the weapon's speed, for as long as no swing told the real one
function ns.NextSealStep(cycle, pair, activeSeal, now, weaponSpeed)
    local stacks = ns.GetEchoStacks(cycle, pair.stack, now)
    local step = { stacks = stacks, target = pair.target, swings = math_max(1, pair.target - stacks),
        secondsLeft = ns.GetEchoSecondsLeft(cycle, pair.stack, now) }
    if activeSeal == pair.release and stacks > 0 then
        step.action, step.seal, step.swings = "release", pair.release, 1
    elseif stacks >= pair.target or (stacks > 0 and activeSeal == pair.stack
        and RunsOut(cycle, pair.stack, step.swings, now, cycle.speed or weaponSpeed)) then
        step.action, step.seal = "switch", pair.release
    elseif activeSeal == pair.stack then
        step.action, step.seal = "stack", pair.stack
    else
        step.action, step.seal = "start", pair.stack
    end
    return step
end
