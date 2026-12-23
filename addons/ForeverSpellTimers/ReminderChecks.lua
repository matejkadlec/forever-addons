local _, ns = ...

-- The reminders that go by more than the player's buffs, without game calls (tests/foreverspelltimers/ runs it outside the
-- client): what the shots and the signs of melee of the last seconds say about a fight (FRV-864), the tracking, the pet and
-- the ammo (FRV-865). ReminderReads.lua asks the client for all of it; what it hides or does not answer is nil here and
-- shows nothing.

local ipairs = ipairs
local math_max = math.max

--------------------------------------------------------------------------------
-- Shots and signs of melee
--------------------------------------------------------------------------------

-- A series of shots or of signs of melee goes on while the next one comes this many seconds after it is due at the latest
local SERIES_SLACK = 1
-- Two events so close to each other can tell of the same shot or swing, so they are no series yet
local ONE_MOMENT = 0.5

-- What the fight signs know: the shots and the signs of melee, a series each:
--   first, last   when the series that goes on began, and its newest one; nil before the first
--   duration      seconds from one to the next, as the newest auto attack told; nil: not known
function ns.NewFightSigns()
    return { shots = {}, melee = {} }
end

-- When a series is over if nothing comes any more: the delay after its last one, or after the time a slow weapon needs for
-- the next
local function SeriesEnd(series, delay)
    return series.last + math_max(delay, series.duration or 0) + SERIES_SLACK
end

-- Note a shot or a sign of melee; delay: the window in seconds, duration: seconds to the next auto attack, nil for what is
-- none. Returns whether there was none inside the window before, so the lines can be others now
function ns.AddFightSign(series, now, delay, duration)
    local isFirst = not series.last or now >= series.last + delay
    if not series.last or now >= SeriesEnd(series, delay) then
        series.first = now
    end
    series.last = now
    series.duration = duration or series.duration
    return isFirst
end

-- What the last seconds say, by the reminders' sign: (signs, now, delay) -> whether it holds, and when that changes by time
-- alone (nil: only a new shot or sign of melee changes it). The window is the delay up to now: what was exactly the delay
-- ago is not inside it any more
ns.FIGHT_SIGNS = {}

-- No shot for the delay, and a sign of melee inside it. A weapon slower than the delay counts until its next swing is due,
-- else the line would blink between two swings
function ns.FIGHT_SIGNS.stuckInMelee(signs, now, delay)
    local shots, melee = signs.shots, signs.melee
    local meleeEnds = melee.last and melee.last + math_max(delay, melee.duration or 0)
    if not meleeEnds or now >= meleeEnds then
        return false, nil
    end
    local shotEnds = shots.last and shots.last + delay
    if shotEnds and now < shotEnds then
        return false, shotEnds
    end
    return true, meleeEnds
end

-- Shots for the delay, still going on, and no sign of melee inside it
function ns.FIGHT_SIGNS.shooting(signs, now, delay)
    local shots, melee = signs.shots, signs.melee
    if not shots.last or now >= SeriesEnd(shots, delay) then
        return false, nil
    end
    local from = math_max(shots.first, melee.last or shots.first) + delay
    if now < from then
        return false, from
    end
    return shots.last - shots.first >= ONE_MOMENT, SeriesEnd(shots, delay)
end

-- Signs of melee for the delay, still going on
function ns.FIGHT_SIGNS.inMelee(signs, now, delay)
    local melee = signs.melee
    if not melee.last or now >= SeriesEnd(melee, delay) then
        return false, nil
    end
    local from = melee.first + delay
    if now < from then
        return false, from
    end
    return melee.last - melee.first >= ONE_MOMENT, SeriesEnd(melee, delay)
end

--------------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------------

-- What the minimap tracks, from its list: { isSpell, isActive, spellID } each, a field nil while the client hides it. The
-- filters for the town's people are active all the time and are no spells, so only spells count. "active", "none", or
-- "unknown": something is hidden, or no spell is listed although the character knows one
function ns.GetTrackingState(list)
    local hasSpell, isSure = false, true
    for _, info in ipairs(list or {}) do
        if info.isSpell and info.isActive then
            return "active"
        end
        hasSpell = hasSpell or info.isSpell == true
        -- a hidden one could be the active one
        isSure = isSure and (info.isSpell == false or info.isActive == false)
    end
    return hasSpell and isSure and "none" or "unknown"
end

-- Whether the minimap tracks a spell; nil when the client does not tell
function ns.IsTracking(list, spellID)
    for _, info in ipairs(list or {}) do
        if info.spellID == spellID then
            return info.isActive
        end
    end
    return nil
end

function ns.REMINDER_CHECKS.tracking(_, _, facts)
    return ns.GetTrackingState(facts.tracking) == "none" and "missing" or nil
end

function ns.REMINDER_CHECKS.battlegroundTracking(_, entry, facts)
    if facts.isBattleground and ns.IsTracking(facts.tracking, entry.trackingSpell) == false then
        return "wrong", nil, entry.trackingSpell
    end
    return nil
end

--------------------------------------------------------------------------------
-- The pet
--------------------------------------------------------------------------------

-- What is known about the pet; hasPet, wasDead: what was remembered of an earlier session
--   status      "alive", "dead", "none" (no pet is out) or "unknown"
--   hasPet      the character has a pet: one was out before, or the client listed one
--   wasDead     the last pet that was out was dead when it was seen last
--   happiness   1 unhappy, 2 content, 3 happy, nil: not known or no pet
--   isPassive   its Passive stance is the active one, nil: not known or no pet
function ns.NewPetState(hasPet, wasDead)
    return { status = "unknown", hasPet = hasPet == true, wasDead = wasDead == true }
end

-- Take over what the client says: whether a pet is there and whether it is dead (nil: hidden)
function ns.OnPetRead(pet, exists, isDead)
    if exists == false then
        pet.status = "none"
    elseif exists and isDead ~= nil then
        pet.status = isDead and "dead" or "alive"
        pet.wasDead = isDead
    else
        pet.status = "unknown"
    end
    pet.hasPet = pet.hasPet or exists == true
end

-- Whether the player wants a pet out, for an entry's petOption: true, false, or nil while the talent that decides it is
-- not known
local function IsPetWanted(entry, facts)
    local mode = facts.options[entry.petOption]
    if mode == "talents" then
        local hasTalent = facts.HasTalent(entry.noPetTalent)
        if hasTalent == nil then
            return nil
        end
        return not hasTalent
    end
    return mode == "always"
end

-- Dead, or not out; out although a talent wants none
function ns.REMINDER_CHECKS.pet(_, entry, facts)
    local pet, isWanted = facts.pet, IsPetWanted(entry, facts)
    if isWanted then
        if pet.status == "dead" or pet.status == "none" and pet.wasDead then
            return "missing", nil, nil, "dead"
        elseif pet.status == "none" and pet.hasPet and not facts.isMounted then
            return "missing"
        end
    elseif isWanted == false and facts.options[entry.petOption] == "talents" and pet.status == "alive" then
        return "wrong"
    end
    return nil
end

-- A pet that is out and is not one to dismiss; while the talent is not known it counts too, for it is out
local function HasWantedPet(entry, facts)
    return facts.pet.status == "alive" and IsPetWanted(entry, facts) ~= false
end

function ns.REMINDER_CHECKS.petHappiness(_, entry, facts)
    if HasWantedPet(entry, facts) then
        if facts.pet.happiness == 1 then
            return "wrong"
        elseif facts.pet.happiness == 2 and facts.options[entry.contentOption] then
            return "wrong", nil, nil, "content"
        end
    end
    return nil
end

function ns.REMINDER_CHECKS.petPassive(_, entry, facts)
    return HasWantedPet(entry, facts) and facts.pet.isPassive and "wrong" or nil
end

--------------------------------------------------------------------------------
-- Ammo
--------------------------------------------------------------------------------

-- facts.ammo is nil for a weapon that needs none
function ns.REMINDER_CHECKS.ammo(_, entry, facts)
    if not facts.ammo then
        return nil
    elseif facts.ammo == 0 then
        return "missing"
    end
    return facts.ammo < facts.options[entry.limitOption] and "expiring" or nil
end
