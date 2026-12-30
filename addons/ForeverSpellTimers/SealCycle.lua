local _, ns = ...

-- The seal cycle of the Paladin talent Unsealed Wrath without game calls (tests/foreverspelltimers/ runs it outside
-- the client): which two seals a weapon wants, how many Echo stacks there are and what to do next.
--
-- Each melee swing that lands stores a copy of the active seal as that seal's Echo buff. A landed swing without that
-- seal active uses up all its stacks. The client hides the Echo buffs in combat, so there the stacks are counted from
-- the player's swings and the change of the player's buffs that each landed swing brings; a buff that can be read always
-- wins over the count.
-- At low mana Seal of Wisdom takes the place of the next seal to cast (FRV-1066), at low health Seal of Light (FRV-1206).
-- When the mana is low is decided here too; when the health is, only the client knows (SealHealth.lua). Three stacks of
-- either are released with another seal, whatever the mana and the health (FRV-1252).

local ipairs = ipairs
local math_abs = math.abs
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
-- A swing that lands changes an Echo buff, and the client tells that change (UNIT_AURA of the player) on the swing's
-- own frame or one server tick later; a miss, dodge or parry changes none. In the maintainer's fight log (FRV-846) it
-- came 2 to 110 ms after PLAYER_SWING for 27 of 27 landed swings and never for the 2 avoided ones, while the hit itself
-- (UNIT_COMBAT) was told 0.47 to 1.49 s after the swing, or not at all
local AURA_WINDOW = 0.25
ns.SWING_WINDOW = AURA_WINDOW
-- The talent stores at most one copy in this time
local PROC_GAP = 0.1
-- An Echo buff that ends this much later than before was refreshed
local REFRESH_GAP = 0.5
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

-- The seals for low mana (FRV-1066) and low health (FRV-1206), which are none of the cycle: a swing with one of them up
-- releases the cycle's stacks. action: the step while it is up and there are none
ns.NEED_SEALS = {
    wisdom = { name = "Seal of Wisdom", spellIDs = { 20166, 20356, 20357 }, echo = 1328206, action = "mana" },
    light = { name = "Seal of Light", spellIDs = { 20165, 20347, 20348, 20349 }, echo = 1328198, action = "health" }
}

-- The spells whose costs tell the mana where the client hides it: "not enough mana" for one means less than its cost.
-- Only spells that nothing but the mana should keep from being cast (no target's state, reagent, shield or fight), and
-- none that is always cheaper than Seal of Wisdom; the cycle's seals are added below
ns.MANA_PROBES = {
    1026, 1042, 3472, 10328, 10329, 25292, -- Holy Light
    26573, 20116, 20922, 20923, 20924, -- Consecration
    20473, 20929, 20930, -- Holy Shock
    25780, 20164 -- Righteous Fury, Seal of Justice
}

-- The pair for a weapon's base speed, the slowest first: stack with one seal, release with the other. How many stacks is
-- the setting "Switch seals at", the same for every speed (FRV-856), or 3 in the dynamic mode (ns.SwitchAt)
local SEAL_PAIRS = {
    { minSpeed = 3.3, stack = "command", release = "righteousness" },
    { minSpeed = 2.6, stack = "righteousness", release = "command" },
    { minSpeed = 0, stack = "righteousness", release = "fury" }
}
-- The two seals that the dynamic mode measures (FRV-843), by the one it stacks; the other one releases
local MEASURED_PAIRS = { command = SEAL_PAIRS[1], righteousness = SEAL_PAIRS[2] }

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

-- True if the character knows both seals of a pair; known: [seal key] = anything but nil for each one
local function IsKnownPair(pair, known)
    return known[pair.stack] ~= nil and known[pair.release] ~= nil
end

-- The pair for a weapon's base speed out of the seals the character knows (FRV-940): the speed's own pair when both of
-- its seals are known, else the first known one from the fast weapons' pair on; nil without a weapon or a known pair
function ns.PickKnownPair(speed, known)
    local pair = ns.PickSealPair(speed)
    if not pair or IsKnownPair(pair, known) then
        return pair
    end
    for index = #SEAL_PAIRS, 1, -1 do
        if IsKnownPair(SEAL_PAIRS[index], known) then
            return SEAL_PAIRS[index]
        end
    end
    return nil
end

-- True if the character knows both seals that the dynamic mode chooses from
function ns.IsMeasurable(known)
    return IsKnownPair(MEASURED_PAIRS.command, known)
end

-- The pair that stacks this seal, "righteousness" or "command", and releases with the other one
function ns.PickMeasuredPair(sealKey)
    return MEASURED_PAIRS[sealKey]
end

-- True if the character knows the seals of at least one pair, whatever the weapon
function ns.HasKnownPair(known)
    return ns.PickKnownPair(0, known) ~= nil
end

local sealKeys = {}
-- The Echo buff of every seal whose stacks count: [seal key] = spell ID
ns.ECHOES = {}
for key, seal in pairs(ns.CYCLE_SEALS) do
    ns.ECHOES[key] = seal.echo
    for _, spellID in ipairs(seal.spellIDs) do
        sealKeys[spellID] = key
        ns.MANA_PROBES[#ns.MANA_PROBES + 1] = spellID
    end
end

-- The seal that a step of the cycle names (step.seal)
function ns.GetStepSeal(key)
    return ns.NEED_SEALS[key] or ns.CYCLE_SEALS[key]
end

local needKeys = {}
for key, seal in pairs(ns.NEED_SEALS) do
    ns.ECHOES[key] = seal.echo
    for _, spellID in ipairs(seal.spellIDs) do
        needKeys[spellID] = key
    end
end

-- The seal for low mana or low health that a spell ID belongs to: a key of NEED_SEALS, nil for any other spell
function ns.NeedSealKey(spellID)
    return spellID and needKeys[spellID]
end

-- The seal a spell ID belongs to: a key of CYCLE_SEALS or NEED_SEALS, "other" for every other seal, nil without a seal
function ns.SealKey(spellID)
    return spellID and (sealKeys[spellID] or needKeys[spellID] or "other")
end

--------------------------------------------------------------------------------
-- The Echo stacks
--------------------------------------------------------------------------------

-- echoes: [seal key] = { stacks, expires }
-- swings: the last swings, { at, seal, landedAt } each: when the change of the buffs said that it landed (for
-- /fst debug); pending: the one whose change has not come yet
-- auraAt: when the client last told a change of the player's buffs that no swing waited for
-- speed: seconds from one swing to the next, as the last swing told it
function ns.NewSealCycle()
    return { echoes = {}, swings = {} }
end

-- The stacks of one seal's Echo
function ns.GetEchoStacks(cycle, sealKey, now)
    local echo = cycle.echoes[sealKey]
    return echo and echo.expires > now and echo.stacks or 0
end

-- The stacks of every seal that has some: [seal key] = stacks
function ns.GetAllStacks(cycle, now)
    local all = {}
    for key in pairs(cycle.echoes) do
        local stacks = ns.GetEchoStacks(cycle, key, now)
        if stacks > 0 then
            all[key] = stacks
        end
    end
    return all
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

-- True if the readable Echo buffs show that the swing which waits for its change landed: its own seal's Echo has the new
-- stack, or the stacks of another seal are gone before their time, which only a landed swing does (FRV-851)
local function ShowsLanding(cycle, swing, echoes, now)
    local echo = swing.seal and echoes[swing.seal]
    if echo and (echo.stacks > ns.GetEchoStacks(cycle, swing.seal, now)
        or echo.expires > cycle.echoes[swing.seal].expires + REFRESH_GAP) then
        -- a third stack is only refreshed
        return true
    end
    if now - swing.at > AURA_WINDOW then
        -- the change of a landed swing comes sooner, so stacks that are gone now went another way
        return false
    end
    for key, known in pairs(cycle.echoes) do
        -- stacks this close to their end can have run out
        if key ~= swing.seal and not echoes[key] and known.expires > now + REFRESH_GAP then
            return true
        end
    end
    return false
end

-- Take over the Echo buffs as the client shows them; echoes: [seal key] = { stacks, expires } of every one that is up.
-- Returns false for an empty answer in a fight: it can mean a hidden buff, so the count goes on
function ns.SetEchoes(cycle, echoes, now, inFight)
    if inFight and next(echoes) == nil then
        return false
    end
    local pending = cycle.pending
    if pending and ShowsLanding(cycle, pending, echoes, now) then
        -- the buffs already hold what the last swing did, it must not count twice
        pending.landedAt = now
        cycle.pending = nil
    end
    cycle.echoes = echoes
    return true
end

-- Count a swing that landed: one stack more on its seal's Echo, the stacks of every other seal used up
local function CountSwing(cycle, swing, now)
    swing.landedAt = now
    local stacks = swing.seal and ns.GetEchoStacks(cycle, swing.seal, now) or 0
    cycle.echoes = {}
    if swing.seal then
        stacks = math_min(stacks + 1, ECHO_MAX_STACKS)
        cycle.echoes[swing.seal] = { stacks = stacks, expires = swing.at + ECHO_DURATION }
    end
end

-- The player's main hand swung with this seal active (nil: none); speed: seconds until the next swing, if known
-- Returns true if it was counted at once: the change of the buffs came on the same frame, just before it
function ns.OnSwing(cycle, sealKey, now, speed)
    cycle.speed = speed or cycle.speed
    local swings = cycle.swings
    local last = swings[#swings]
    if last and now - last.at <= PROC_GAP then
        -- an extra attack stores no second copy
        return false
    end
    local swing = { at = now, seal = sealKey }
    swings[#swings + 1] = swing
    if #swings > KEPT_SWINGS then
        table_remove(swings, 1)
    end
    -- a swing before it whose change never came did not land
    cycle.pending = nil
    if cycle.auraAt == now then
        cycle.auraAt = nil
        CountSwing(cycle, swing, now)
        return true
    end
    cycle.pending = swing
    return false
end

-- What a UNIT_AURA on a cast's frame tells beyond the cast's own change of the buffs (FRV-1112).
-- kinds: { added, updated, removed }, true for each kind of change the event carries; nil when the client hides that
-- cast: { changesBuffs, seal }: whether the cast changes the player's buffs by itself, and the seal it put up. A new
-- seal or blessing is added and takes the old one away, so only "updated" is not its own; a seal cast again while it
-- is up can be updated too. A cast that changes none (Holy Strike, Judgement) leaves every kind to something else
function ns.ChangeBeyondCast(cycle, cast, kinds)
    if not kinds or not cast.changesBuffs then
        return kinds
    end
    local pending = cycle.pending
    return { updated = kinds.updated and not (cast.seal and pending and pending.seal == cast.seal) }
end

-- True if a change holds what this swing does to the Echo buffs when it lands: it takes another seal's stacks away,
-- else it adds to its own Echo that is up, else it puts that up
local function IsSwingsChange(cycle, swing, change, now)
    for key in pairs(cycle.echoes) do
        if key ~= swing.seal and ns.GetEchoStacks(cycle, key, now) > 0 then
            return change.removed
        end
    end
    if not swing.seal then
        return false
    elseif ns.GetEchoStacks(cycle, swing.seal, now) > 0 then
        return change.updated
    end
    return change.added
end

-- The client told a change of the player's buffs (UNIT_AURA) while it hides them. Returns true if it was the change of
-- the swing that waited for it, which is counted at once; a change after AURA_WINDOW is something else's.
-- isCastFrame: an instant the player sent succeeded on this frame. Its change comes on that frame, after it, so the
-- event counts a swing of that frame. The client tells one server batch as one event, so the late change of a swing of
-- an earlier frame can be in it too: that swing counts when `change` (ns.ChangeBeyondCast) holds what it does to the
-- Echo buffs, else it goes on waiting for its own change
function ns.OnAuraChange(cycle, now, isCastFrame, change)
    local pending = cycle.pending
    if isCastFrame and not (pending and (pending.at == now or change and now - pending.at <= AURA_WINDOW
        and IsSwingsChange(cycle, pending, change, now))) then
        return false
    end
    cycle.pending = nil
    if pending and now - pending.at <= AURA_WINDOW then
        CountSwing(cycle, pending, now)
        return true
    end
    cycle.auraAt = now
    return false
end

-- The last swings for /fst debug, the newest last: "landed +0.00 s, no buff change, landed +0.11 s"
function ns.DescribeSwings(cycle)
    local list = {}
    for i, swing in ipairs(cycle.swings) do
        list[i] = swing.landedAt and string_format("landed %+.2f s", swing.landedAt - swing.at) or "no buff change"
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
    -- a swing with this seal whose change of the buffs can still come is one of those that are needed
    local pending = cycle.pending
    local isWaiting = pending and pending.seal == sealKey and now - pending.at <= AURA_WINDOW
    local doneAt = (isWaiting and pending.at or nextAt) + (swings - 1) * speed
    return doneAt > echo.expires and nextAt <= echo.expires
end

-- The next step for a pair and the active seal: { action, seal, stacks, target, swings, secondsLeft }; maximum is only set
-- by ns.PreferSeal
--   "start"    cast the seal to stack
--   "stack"    it is active: `swings` more hits
--   "switch"   enough stacks, or they would end before there are enough: cast the seal that releases them
--   "release"  it is active, or another seal by mistake, and the stacks are still there: the next hit releases them
-- secondsLeft: how long the stacks still last, nil without any
-- target: how many stacks to collect before the switch
-- weaponSpeed: the weapon's speed, for as long as no swing told the real one
-- releaseFrom: with another seal up than the one to stack, a mistake is released from this many stacks on
-- (ns.ReleaseFrom, FRV-878), 1 without it
-- Whether the releasing seal is up by mistake is not remembered: it is up on purpose exactly while the plan wants the
-- release, and until the next swing that does not depend on the seal that is up
-- step: a table of an earlier call to fill again, so asking every frame makes no new one (FRV-945); a new one without it
function ns.NextSealStep(cycle, pair, target, activeSeal, now, weaponSpeed, releaseFrom, step)
    local stacks = ns.GetEchoStacks(cycle, pair.stack, now)
    step = step or {}
    step.stacks, step.target, step.swings = stacks, target, math_max(1, target - stacks)
    step.secondsLeft, step.maximum = ns.GetEchoSecondsLeft(cycle, pair.stack, now), nil
    -- the plan wants the release: enough stacks, or they would end before there are enough. Without a seal the stacks
    -- need a cast either way, so there only enough of them count
    local wantsRelease = stacks >= target or (stacks > 0 and activeSeal ~= nil
        and RunsOut(cycle, pair.stack, step.swings, now, cycle.speed or weaponSpeed))
    local isWrongSeal = activeSeal ~= nil and activeSeal ~= pair.stack
    if isWrongSeal and stacks > 0
        and (stacks >= (releaseFrom or 1) or (wantsRelease and activeSeal == pair.release)) then
        step.action, step.seal, step.swings = "release", pair.release, 1
    elseif wantsRelease then
        step.action, step.seal = "switch", pair.release
    elseif activeSeal == pair.stack then
        step.action, step.seal = "stack", pair.stack
    else
        step.action, step.seal = "start", pair.stack
    end
    return step
end

--------------------------------------------------------------------------------
-- Low mana (FRV-1066)
--------------------------------------------------------------------------------

-- The two limits are kept at least this far apart, in percent, when the first one had to be raised
local MANA_GAP = 5

-- The limits in mana: low mana begins under the first one and ends from the second one on.
-- maximum: the player's maximum mana; wisdomCost, sealCost: what Seal of Wisdom and the dearer seal of the pair cost.
-- The first limit is never below both together: after one more damage seal Seal of Wisdom would be out of reach
function ns.ManaLimits(settings, maximum, wisdomCost, sealCost)
    local under, back = settings.wisdomUnder, ns.ManaBack(settings)
    local low = math_max(under * maximum / 100, (wisdomCost or 0) + (sealCost or 0))
    local high = math_max(back * maximum / 100, low + math_min(back - under, MANA_GAP) * maximum / 100)
    return low, math_min(high, maximum)
end

-- The entry whose cost is closest to a limit, of those that cost more than `above` and less than `below` (nil: any)
local function ClosestCost(costs, limit, above, below)
    local best = nil
    for _, entry in ipairs(costs) do
        if entry.cost > above and (not below or entry.cost < below)
            and (not best or math_abs(entry.cost - limit) < math_abs(best.cost - limit)) then
            best = entry
        end
    end
    return best
end

-- The spells whose costs stand for the two limits, two different costs above Seal of Wisdom's; nil without two such.
-- costs: { spellID, cost } of each learned spell of ns.MANA_PROBES
function ns.PickManaProbes(costs, low, high, wisdomCost)
    wisdomCost = wisdomCost or 0
    local cheapest = ClosestCost(costs, wisdomCost, wisdomCost)
    local back = cheapest and ClosestCost(costs, high, cheapest.cost)
    if not back then
        return nil
    end
    return ClosestCost(costs, low, wisdomCost, back.cost), back
end

-- Whether the mana is low now: under the first limit it is, from the second one on it is not, between them, or while
-- nobody can tell (nil), it stays what it was
function ns.IsManaLow(wasLow, isUnderLow, isUnderHigh)
    if isUnderLow then
        return true
    elseif isUnderHigh == false then
        return false
    end
    return wasLow
end

-- The seal with the most stacks to release while the seal `key` is up, and how many; nil and 0 without any: a seal of the
-- cycle, or the other one of NEED_SEALS when its stacks are to be released (consumed)
local function FindStacked(cycle, key, now, consumed)
    local stacked, stacks = nil, 0
    for other in pairs(ns.ECHOES) do
        if other ~= key and (ns.CYCLE_SEALS[other] or consumed and consumed[other]) then
            local count = ns.GetEchoStacks(cycle, other, now)
            if count > stacks then
                stacked, stacks = other, count
            end
        end
    end
    return stacked, stacks
end

-- Change the next step (ns.NextSealStep) for low mana or low health: the seal for it (key: one of NEED_SEALS) in place of
-- the next seal to cast, and while it is up the hits, first the one that releases the stacks. A seal of the cycle that was
-- paid for is finished
--   "release"         the seal is up and there are stacks
--   "mana", "health"  it is up without any (its action); with `consumed` stacks counts its own up to maximum
-- canCast: there is enough mana for the seal, else the step stays as it is
-- consumed: [key of NEED_SEALS] = true for a seal whose own stacks are to be released (FRV-1252): with three of them it is
-- not preferred, so the step names the seal it would name without it. CanCastSeal(seal key): whether there is mana for
-- that one, else the hits go on; only asked with three stacks
-- At low mana and low health together this is asked for Seal of Wisdom first and for Seal of Light last: that one wins,
-- also over a Seal of Wisdom that is up and has nothing to release
function ns.PreferSeal(cycle, step, key, isUp, canCast, now, consumed, CanCastSeal)
    local isCounted = consumed ~= nil and consumed[key] == true
    local own = isCounted and ns.GetEchoStacks(cycle, key, now) or 0
    if isUp then
        local stacked, stacks = FindStacked(cycle, key, now, consumed)
        if stacked then
            step.action, step.seal, step.stacks, step.swings = "release", key, stacks, 1
            step.secondsLeft, step.maximum = ns.GetEchoSecondsLeft(cycle, stacked, now), nil
            return step
        end
    end
    if own >= ECHO_MAX_STACKS and CanCastSeal(step.seal) then
        return step
    elseif isUp then
        step.action, step.seal, step.stacks = ns.NEED_SEALS[key].action, key, own
        step.swings = isCounted and ECHO_MAX_STACKS - own or 1
        step.secondsLeft = isCounted and ns.GetEchoSecondsLeft(cycle, key, now) or nil
        step.maximum = isCounted and ECHO_MAX_STACKS or nil
    elseif canCast and (step.action == "start" or step.action == "switch" or step.action == "mana") then
        step.action, step.seal = "start", key
    end
    return step
end
