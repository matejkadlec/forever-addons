local _, ns = ...

-- The reminders that go by more than the player's buffs, without game calls (tests/foreverspelltimers/ runs it outside the
-- client): what the shots and the signs of melee of the last seconds say about a fight (FRV-864), the tracking, the pet and
-- the ammo (FRV-865), what is on the weapons (FRV-983) and in the bags (FRV-976), the Warlock's demon (FRV-981) and his
-- Soulstone (FRV-982), the Shaman's totems (FRV-992), a tank's shield (FRV-987), who else tanks (FRV-1240) and the
-- answer to a spell that hit the player (FRV-1353).
-- ReminderReads.lua asks the client for all of it but the totems, which are TotemReads.lua's; what it hides or does not
-- answer is nil here and shows nothing.

local ipairs = ipairs
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local tonumber = tonumber
local type = type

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
--   guid        its GUID as last told, nil: not told since it is out
--   demon       which of ns.DEMONS it is, its key; nil: not known, none of them or no pet
--   summonedAt  when the player last summoned one of them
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

-- Whether the player wants a pet out, for an entry's petOption (without one always): true, false, or nil while the talent
-- that decides it is not known
local function IsPetWanted(entry, facts)
    if not entry.petOption then
        return true
    end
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
-- The Warlock's demon
--------------------------------------------------------------------------------

-- A demon comes at most this many seconds after its cast; without a pet that long after it, the cast says nothing any more
local SUMMON_SECONDS = 3

local demonByKey, demonByCreature, demonBySummon = {}, {}, {}
for _, demon in ipairs(ns.DEMONS) do
    demonByKey[demon.key] = demon
    for _, creatureID in ipairs(demon.creatures) do
        demonByCreature[creatureID] = demon
    end
    for _, spellID in ipairs(demon.summons) do
        demonBySummon[spellID] = demon
    end
end

-- The demon of ns.DEMONS that a spell summons, nil for every other spell
function ns.FindSummonedDemon(spellID)
    return demonBySummon[spellID]
end

-- The creature ID in a pet's GUID ("Pet-0-<server>-<instance>-<zone>-<creature>-<spawn>"), nil without one
function ns.GetCreatureID(guid)
    return tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
end

-- Take over which pet is out, after ns.OnPetRead; before: the status up to then, guid: nil while the client hides it.
-- Returns whether the pet that was out is gone or is another one now
function ns.OnDemonRead(pet, before, guid, now)
    local isGone = before == "alive" and (pet.status == "none" or pet.status == "dead")
        or before == "none" and pet.status == "alive"
    if pet.status == "none" then
        pet.guid = nil
        if not pet.summonedAt or now - pet.summonedAt > SUMMON_SECONDS then
            pet.demon = nil
        end
    elseif pet.status ~= "unknown" and guid then
        isGone = isGone or pet.guid ~= nil and pet.guid ~= guid
        local demon = demonByCreature[ns.GetCreatureID(guid)]
        pet.guid, pet.demon = guid, demon and demon.key
    end
    return isGone
end

-- The player summoned a demon (nil: subjugated one), which takes the place of the one that was out
function ns.OnDemonCast(pet, demon, now)
    pet.guid, pet.demon, pet.summonedAt = nil, demon and demon.key, demon and now
end

-- The first spell the character knows that summons a demon, nil when he knows none
local function GetSummon(state, demon)
    for _, spellID in ipairs(demon and demon.summons or {}) do
        if state.knows[spellID] then
            return spellID
        end
    end
    return nil
end

-- No demon out, or another one than the player wants. A demon given up for its buff is not missed while that is on, nor
-- while nobody knows whether it is
function ns.REMINDER_CHECKS.demon(state, entry, facts)
    local pet = facts.pet
    if facts.isMounted or pet.status == "unknown" then
        return nil
    end
    local demon = demonByKey[facts.options[entry.demonOption]]
    local summon = GetSummon(state, demon)
    if pet.status == "alive" then
        if summon and pet.demon and pet.demon ~= demon.key then
            return "wrong", nil, summon, nil, { buff = demon.name }
        end
        return nil
    end
    local buff = ns.GetReminderBuff(state, entry, facts.now)
    if buff.status == "present" then
        return nil, buff.expires
    elseif buff.status == "unknown" and state.knows[ns.DEMONIC_SACRIFICE] then
        return nil
    end
    return "missing", nil, summon
end

-- A buff that needs one of ns.DEMONS out; a pet whose GUID names another creature gets no line, one that is not known does
function ns.REMINDER_CHECKS.petBuff(state, entry, facts)
    local pet = facts.pet
    if pet.status ~= "alive" or pet.guid and not pet.demon then
        return nil
    end
    return ns.REMINDER_CHECKS.buff(state, entry, facts)
end

--------------------------------------------------------------------------------
-- The Warlock's Soulstone
--------------------------------------------------------------------------------

-- Where a Soulstone makes sense: a dungeon, a raid, a battleground
local SOULSTONE_INSTANCES = { party = true, raid = true, pvp = true }
-- 2^32 ms: the client's clock starts with the computer, so a cooldown that began before its last start can come as a time
-- ahead of the clock by this much, or below 0
local CLOCK_WRAP = 4294967.296

-- When the Soulstone in use ends: 0 when none is in use, nil while nobody knows. stone: { usedUntil (the end of the own use
-- that was seen, nil: none), readUntil (the end the client gives, 0: no cooldown runs, nil: it does not tell) }. A use that
-- was seen counts whatever the client says
function ns.GetSoulstoneEnd(stone, now)
    if not (stone.usedUntil or stone.readUntil) then
        return nil
    end
    local ends = math_max(stone.usedUntil or 0, stone.readUntil or 0)
    return ends > now and ends or 0
end

-- The end of a Soulstone's cooldown from what the client says of each of its items: { start, duration, isLoaded } each, a
-- field nil while it is hidden. A shorter one (the global cooldown) is none. nil: not known; no cooldown counts only for an
-- item whose data the client has loaded
function ns.ReadSoulstoneEnd(cooldowns, seconds, now)
    local isSure = true
    for _, cooldown in ipairs(cooldowns) do
        if not (cooldown.start and cooldown.duration) then
            isSure = false
        elseif cooldown.duration > seconds / 2 then
            local isAhead = cooldown.start > now + 1
            local ends = cooldown.start + cooldown.duration - (isAhead and CLOCK_WRAP or 0)
            if ends > now then
                return ends
            end
            -- times that do not fit each other say nothing
            isSure = isSure and not isAhead
        elseif not cooldown.isLoaded then
            isSure = false
        end
    end
    return isSure and 0 or nil
end

-- The end of a use seen before the last login or /reload, on the client's clock, from the time of day it was saved with; nil
-- once it is over, and for one further away than a Soulstone lasts (the computer's time was changed)
function ns.RestoreSoulstoneEnd(savedUntil, seconds, today, now)
    local left = type(savedUntil) == "number" and savedUntil - today or 0
    return left > 0 and left <= seconds and now + left or nil
end

function ns.REMINDER_CHECKS.soulstone(_, _, facts)
    local ends = ns.GetSoulstoneEnd(facts.soulstone, facts.now)
    if not ends or not SOULSTONE_INSTANCES[facts.instanceType] then
        return nil
    elseif ends == 0 then
        return "missing"
    end
    return nil, ends
end

--------------------------------------------------------------------------------
-- The Shaman's totems
--------------------------------------------------------------------------------

-- In a fight with an enemy to hit, once every slot has been empty for the time of the entry's option; a slot nobody knows
-- shows nothing
function ns.REMINDER_CHECKS.totems(_, entry, facts)
    if not (facts.totems and facts.inCombat and facts.hasEnemy)
        or facts.options[entry.totems.groupOption] and not facts.isGrouped then
        return nil
    end
    local since, ends = ns.GetNoTotemSince(facts.totems, facts.now)
    if not since then
        return nil, ends
    end
    local showsAt = since + facts.options[entry.totems.delay]
    if facts.now < showsAt then
        return nil, showsAt
    end
    return "missing"
end

--------------------------------------------------------------------------------
-- Who else tanks
--------------------------------------------------------------------------------

-- Where a group has a tank although nobody gave the roles out, and the classes that can be it
local TANK_INSTANCES = { party = true, raid = true }
local TANK_CLASSES = { WARRIOR = true, DRUID = true, PALADIN = true }

-- True if somebody else in the player's group tanks: one with the game's Tank role, in a dungeon or raid also a class that
-- can without any role. group: { player, others }, a member each { role ("TANK", "HEALER", "DAMAGER", "NONE" or nil: not
-- known), class, isOnline }
function ns.HasOtherTank(group, instanceType)
    for _, member in ipairs(group.others) do
        if member.isOnline and (member.role == "TANK"
            or member.role == "NONE" and TANK_INSTANCES[instanceType] and TANK_CLASSES[member.class]) then
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- The shield
--------------------------------------------------------------------------------

-- In a fight without a shield, for who should have one. facts.shield, nil until it was read: { isWorn (nil: hidden), since
-- (when that was first read) }
function ns.REMINDER_CHECKS.shield(_, entry, facts)
    local isMissing = facts.inCombat and facts.shield and facts.shield.isWorn == false
    return isMissing and ns.IsExpected(entry.expected, facts) and "missing" or nil
end

--------------------------------------------------------------------------------
-- The answer to a spell that hit the player
--------------------------------------------------------------------------------

-- Enum.Damageclass.MaskPhysical
local PHYSICAL = 1
-- How often a line that could show asks again whether its spell is ready: mana comes without an event of its own here
local READY_SECONDS = 0.5

-- True if a UNIT_COMBAT of the player is a hit by a spell: its event, flagText and schoolMask, all plain. An absorbed one
-- counts, a resisted one does not. ns.IsHitTaken asks something else: what takes a charge
function ns.IsSpellHit(event, flagText, schoolMask)
    return (event == "ABSORB" or event == "WOUND" and flagText ~= "RESIST") and schoolMask > 0 and schoolMask ~= PHYSICAL
end

-- Whether the attacker, whom the client does not name, can have mana: false only when every enemy around tells that it has
-- none. enemies: { hasMana } each, nil: not known
function ns.MayHaveMana(enemies)
    for _, enemy in ipairs(enemies) do
        if enemy.hasMana ~= false then
            return true
        end
    end
    return #enemies == 0
end

-- The highest rank the character knows of an entry's only spell
local function GetHighestRank(state, entry)
    local highest = nil
    for _, spellID in ipairs(entry.spells[1].ids) do
        highest = state.knows[spellID] and spellID or highest
    end
    return highest
end

-- A spell hit the player a moment ago and his answer is ready
function ns.REMINDER_CHECKS.reaction(state, entry, facts)
    local ends = facts.spellHitAt and facts.spellHitAt + facts.options[entry.reaction]
    if not ends or facts.now >= ends then
        return nil
    end
    local spellID = GetHighestRank(state, entry)
    local changesAt = math_min(ends, facts.now + READY_SECONDS)
    -- right after the cast the client may not tell its cooldown yet, but the cast itself is known
    local isUp = ns.GetReminderBuff(state, entry, facts.now).status == "present"
    if spellID and not isUp and facts.IsSpellReady(spellID) then
        return "missing", changesAt, spellID
    end
    return nil, changesAt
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

-- True if the character knows a spell that makes a family, or the entry does not tell which do
local function CanMake(state, entry, family)
    local makes = entry.weapon.makes and entry.weapon.makes[family.key]
    for _, spellID in ipairs(makes or {}) do
        if state.knows[spellID] then
            return true
        end
    end
    return not makes
end

-- How one hand stands: { kind (nil: all is well), changesAt, family (the one its line is about, nil: not known), more, hand,
-- count, icon, expires }; nil for a hand that does not count or that nobody knows about, and for one whose coating the
-- character cannot make
local function CheckHand(state, entry, key, facts)
    local hand, options = facts.weapons[key], facts.options
    if not (hand and hand.counts and hand.enchants) then
        return nil
    end
    local wanted = entry.weapon.wants and familyByKey[options[entry.weapon.wants[key]]]
    if wanted and wanted.minLevel and facts.level and facts.level < wanted.minLevel then
        -- one the character cannot use yet: until then every family counts
        wanted = nil
    end
    if wanted and not CanMake(state, entry, wanted) then
        return nil
    end
    local coating, family = FindCoating(entry, hand.enchants, wanted, facts.now)
    local result = { hand = HAND_NAMES[key] }
    if not coating or wanted and family ~= wanted and entry.weapon.onlyWanted then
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
function ns.REMINDER_CHECKS.weapon(state, entry, facts)
    local worst, changesAt = nil, nil
    for _, key in ipairs(facts.weapons and (entry.weapon.hands or HANDS) or {}) do
        local hand = CheckHand(state, entry, key, facts)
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
