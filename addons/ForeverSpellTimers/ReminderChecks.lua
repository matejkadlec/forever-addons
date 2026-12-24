local _, ns = ...

-- The reminders that go by more than the player's buffs, without game calls (tests/foreverspelltimers/ runs it outside the
-- client): what the shots and the signs of melee of the last seconds say about a fight (FRV-864), the tracking, the pet and
-- the ammo (FRV-865), what is on the weapons (FRV-983) and in the bags (FRV-976). ReminderReads.lua asks the
-- client for all of it; what it hides or does not answer is nil here and shows nothing.

local ipairs = ipairs
local math_huge = math.huge
local math_max = math.max
local math_min = math.min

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
    if facts.ammo < facts.options[entry.limitOption] then
        return "expiring", nil, nil, nil, { count = facts.ammo }
    end
    return nil
end

--------------------------------------------------------------------------------
-- Prepared items in the bags
--------------------------------------------------------------------------------

-- Where the item stands that alone counts for an entry with bestOnly: at the place of the first of its spells that the
-- character knows, nil when none is known; knows: [spell ID] = whether the character knows it, the state's lastKnows, so
-- a spell the client denies for a moment does not make a lesser item count
function ns.FindBestItem(entry, knows)
    for index, spell in ipairs(entry.spells) do
        for _, spellID in ipairs(spell.ids) do
            if knows[spellID] then
                return index
            end
        end
    end
    return nil
end

-- How many of an entry's items that count there are, of counts: [item ID] = its count, nil while the client hides it; nil
-- when one of them, or all of it, is not known
function ns.CountItems(entry, counts, knows)
    local first, last = 1, #entry.items
    if entry.bestOnly then
        first = ns.FindBestItem(entry, knows)
        last = first
        if not first then
            return nil
        end
    end
    local total = 0
    for index = first, last do
        local count = counts and counts[entry.items[index]]
        if not count then
            return nil
        end
        total = total + count
    end
    return total
end

-- facts.items: the counts now, facts.itemsAtStart: those read last before this fight
function ns.REMINDER_CHECKS.items(state, entry, facts)
    local count = ns.CountItems(entry, facts.items, state.lastKnows)
    if not count
        or entry.quietWhenUsed and facts.inCombat and ns.CountItems(entry, facts.itemsAtStart, state.lastKnows) ~= 0 then
        return nil
    end
    local best = entry.bestOnly and ns.FindBestItem(entry, state.lastKnows)
    local spellID, item = best and entry.spells[best].ids[1] or nil, best and entry.items[best] or nil
    if count == 0 then
        return "missing", nil, spellID, nil, item and { item = item }
    elseif entry.low and count < facts.options[entry.low] then
        return "expiring", nil, spellID, nil, { count = count, item = item }
    end
    return nil
end

--------------------------------------------------------------------------------
-- What is on the weapons
--------------------------------------------------------------------------------

local HANDS = { "main", "off" }
local HAND_NAMES = { main = "main hand", off = "off hand" }
local BOTH_HANDS = "weapons"
local WORST = { missing = 1, wrong = 2, expiring = 3 }

local familyByKey = {}  -- [family key] = a family of ns.COATINGS
local familyByID = {}   -- [enchant ID] = the same
local rankByID = {}     -- [enchant ID] = which rank of its family
for _, family in ipairs(ns.COATINGS) do
    familyByKey[family.key] = family
    for rank, enchantID in ipairs(family.enchants) do
        familyByID[enchantID], rankByID[enchantID] = family, rank
    end
end

-- The family of coatings an enchant belongs to and its rank in it, nil for every other enchant
function ns.FindCoatingFamily(enchantID)
    return familyByID[enchantID], rankByID[enchantID]
end

-- True if a family is one of an entry's
local function HasFamily(entry, family)
    for _, key in ipairs(entry.weapon.families) do
        if key == family.key then
            return true
        end
    end
    return false
end

-- What a weapon carries that an entry goes by: the family the player wants before the entry's others, those before an imbue
-- of no known family; nil: none. Second return: its family
local function FindCoating(entry, enchants, wanted, now)
    local found, foundFamily, foundRank = nil, nil, 0
    for _, enchant in ipairs(enchants) do
        local family, rank = familyByID[enchant.id], 0
        if family then
            rank = HasFamily(entry, family) and (family == wanted and 3 or 2) or 0
        elseif enchant.isImbue then
            rank = 1
        end
        -- one whose time is over is gone, whatever was read before
        if rank > foundRank and not (enchant.expires and enchant.expires <= now) then
            found, foundFamily, foundRank = enchant, family, rank
        end
    end
    return found, foundFamily
end

-- How one hand stands: { kind (nil: all is well), changesAt, family (the one its line is about, nil: not known), more, hand,
-- count, icon, expires }; nil for a hand that does not count or that nobody knows about
local function CheckHand(entry, key, facts)
    local hand, options = facts.weapons[key], facts.options
    if not (hand and hand.counts and hand.enchants) then
        return nil
    end
    local wanted = entry.weapon.wants and familyByKey[options[entry.weapon.wants[key]]]
    local coating, family = FindCoating(entry, hand.enchants, wanted, facts.now)
    local result = { hand = HAND_NAMES[key] }
    if not coating then
        result.kind, result.family = "missing", wanted or familyByKey[entry.weapon.families[1]]
        result.more = wanted and entry.moreTexts and entry.moreTexts.wanted and "wanted" or nil
    elseif wanted and family ~= wanted then
        result.kind, result.family, result.changesAt = "wrong", wanted, coating.expires
    else
        local warnAt = coating.expires and coating.expires - facts.warnBefore
        result.family, result.count, result.icon, result.expires = family, coating.charges, coating.icon, coating.expires
        result.changesAt = warnAt
        if warnAt and facts.now >= warnAt then
            result.kind, result.changesAt = "expiring", coating.expires
        elseif ns.AreChargesLow(entry, coating.charges, options) then
            result.kind, result.more = "expiring", "charges"
        end
    end
    if not entry.texts[result.kind] then
        result.kind = nil
    end
    return result
end

-- The one line of two hands that ask for the same kind: about both, or about the one whose turn is first when the text names
-- the coating and each hand has another one: the one with fewer charges when both ask by those, else the one that ends first
local function JoinHands(entry, main, off)
    local isSame = main.family == off.family
    local more = main.more == off.more and (isSame or main.more ~= "wanted") and main.more or nil
    local text = more and entry.moreTexts[more].text or entry.texts[main.kind]
    if not isSame and text:find("{buff}", 1, true) then
        local isOffFirst = main.kind == "expiring" and (off.expires or math_huge) < (main.expires or math_huge)
        if more == "charges" and main.count ~= off.count then
            isOffFirst = off.count < main.count
        end
        return isOffFirst and off or main
    end
    main.hand, main.more = BOTH_HANDS, more
    if main.count and off.count then
        main.count = math_min(main.count, off.count)
    end
    return main
end

-- What is on the weapons, for an entry's weapon. facts.weapons, nil until it was read: main and off, each { counts (it holds
-- a weapon to coat, nil: not known), enchants (nil: hidden) }, an enchant { id, isImbue, expires (nil: never), charges, icon }
function ns.REMINDER_CHECKS.weapon(_, entry, facts)
    local worst, changesAt = nil, nil
    for _, key in ipairs(facts.weapons and (entry.weapon.hands or HANDS) or {}) do
        local hand = CheckHand(entry, key, facts)
        if hand and hand.changesAt then
            changesAt = math_min(changesAt or hand.changesAt, hand.changesAt)
        end
        if hand and hand.kind then
            if worst and worst.kind == hand.kind then
                worst = JoinHands(entry, worst, hand)
            elseif not worst or WORST[hand.kind] < WORST[worst.kind] then
                worst = hand
            end
        end
    end
    if not worst then
        return nil, changesAt
    end
    local family = worst.family or familyByKey[entry.weapon.families[1]]
    return worst.kind, changesAt, family.spellID, worst.more, { hand = worst.hand, count = worst.count, icon = worst.icon,
        name = family.name, buff = not worst.family and entry.name or nil }
end
