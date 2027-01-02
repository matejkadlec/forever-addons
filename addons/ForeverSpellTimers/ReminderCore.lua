local _, ns = ...

-- The reminders without game calls (tests/foreverspelltimers/ runs it outside the client): their default settings, how
-- each buff stands, and which lines that makes. In a fight the client hides the player's buffs, so what was read last
-- stays and follows the player's own casts, death and the time; the stance bar tells some of them there too. What nobody
-- could tell yet is unknown, and unknown shows nothing. The reminders that go by more than buffs have their checks in
-- ReminderChecks.lua.

local ipairs = ipairs
local math_abs = math.abs
local math_max = math.max
local math_min = math.min
local pairs = pairs
local tostring = tostring

-- The kinds of line in the settings' order, each with its own look; color: the default one, a name of ns.TEXT_COLORS
ns.REMINDER_KINDS = {
    { key = "missing", name = "Missing", color = "Red" },
    { key = "expiring", name = "Expiring", color = "Yellow" },
    { key = "wrong", name = "Wrong", color = "Orange" }
}
-- The kinds from the top line down
local LINE_ORDER = { "missing", "wrong", "expiring" }

-- "Warn before a buff runs out", and for a short buff never earlier than this part of its length: a tenth
ns.WARN_BEFORE = { min = 10, max = 600 }
local WARN_PART = 10

-- A buff read at most this many seconds after it began still has all its charges
local FRESH_SECONDS = 2
-- Two ends of the same spell's buff this close to each other are one and the same buff
local SAME_END_SECONDS = 2

-- The options that several reminders of a class go by, above them on its tab
function ns.ClassReminderOptions(class)
    return ns.REMINDER_CLASS_OPTIONS[class] or {}
end

-- True if a reminder goes by an option of its class
function ns.UsesReminderOption(entry, key)
    return entry.combatDelay == key or entry.petOption == key
        or entry.needsOption ~= nil and entry.needsOption.option == key
        or entry.switchTo ~= nil and entry.switchTo.option == key
        or entry.expected ~= nil and entry.expected.option == key
        or entry.form ~= nil and entry.form.delay == key
end

-- True if a reminder counts with these options (its needsOption)
local function IsUsed(entry, options)
    return not entry.needsOption or options[entry.needsOption.option] == entry.needsOption.value
end

-- Why a reminder does not count with these options, nil when it does
function ns.WhyReminderUnused(entry, options)
    local needed = entry.needsOption
    if IsUsed(entry, options) then
        return nil
    end
    for _, option in ipairs(ns.ClassReminderOptions(entry.class)) do
        for _, choice in ipairs(option.key == needed.option and option.choices or {}) do
            if choice.value == needed.value then
                return "Needs \"" .. option.name .. "\" on " .. choice.name .. "."
            end
        end
    end
end

-- The default settings: "Enable reminders", their own "Enable conditions" (Conditions.lua), "Warn before a buff runs
-- out", "Show icons", "Move with the timer bars", which reminders show, the options some of them have and the look of
-- each kind; x and y, their own place as an offset from the screen center, are only there once they stood apart from the
-- bars
function ns.DefaultReminders()
    local reminders = {
        enabled = true, warnBefore = 60, showIcon = true, withBars = true, show = {}, options = {},
        conditions = { always = false, inCombat = true, afterCombat = false, afterCombatSeconds = 30, inDungeon = true,
            inBattleground = true }
    }
    local function AddDefaults(options)
        for _, option in ipairs(options) do
            reminders.options[option.key] = option.default
        end
    end
    for _, options in pairs(ns.REMINDER_CLASS_OPTIONS) do
        AddDefaults(options)
    end
    for _, entry in ipairs(ns.REMINDERS) do
        reminders.show[entry.key] = entry.enabled
        AddDefaults(entry.options or {})
    end
    for _, kind in ipairs(ns.REMINDER_KINDS) do
        reminders[kind.key] = ns.DefaultTextStyle(kind.color)
    end
    return reminders
end

-- The registry's reminders of one class, in its order
function ns.RemindersOfClass(class)
    return ns.SpellsOfClass(ns.REMINDERS, class)
end

-- A line's icon is a little higher than its text
function ns.ReminderIconSize(textSize)
    return math_max(16, textSize + 5)
end

--------------------------------------------------------------------------------
-- How the buffs stand
--------------------------------------------------------------------------------

-- The state of the engine:
--   entries   the reminders that are on, in the registry's order
--   learned   [entry] = a spell the character knows of those it needs, true when it needs none, nil: it does not count
--             (ns.REMINDERS, spells and needs)
--   knows     [spell ID] = whether the character knows it, for every spell of the entries
--   lastKnows the same, but a spell the client denies now counts as known until a second look has confirmed the loss
--   groups    [entry] = how its buffs stand, for every entry whose buffs the engine follows itself: status ("present",
--             "absent" or "unknown"), spellID (the last one that was up), expires (nil: never), source ("read", "bar", "cast",
--             "death", "end", "hits", "pet", "cancel", for an unknown one "click" or nil) and at, when that was, isOwn (the
--             player's own, nil: not known); duration: the
--             buff's whole length, count: its charges (nil: not known) and countSource, where they are known from ("read",
--             "cast", "hits"); spells: spell ID -> its spell of the entry, wanted: the choice that alone counts (nil: every
--             spell), charges: the entry's, full: spell -> the charges of a fresh buff as read (SetRead), hitAt: when a hit took
--             the last charge; since: when its status or spell last changed; shown: [spell ID] = true for one whose buff the
--             client has shown; other: somebody else's buff last seen beside or in place of the player's own, for an entry
--             with replacedBy. For the check "form" also right: [spell ID] = true for the right forms, lastRight: the one
--             that was on last, offSince: when it went off, or when it was first known that none is on (nil: one is on, or
--             unknown)
--   byID      spell ID -> a list of { group, spell, isReplacing (true: one of the entry's replacedBy) }
--   heldKind, heldSince   [entry] = the kind of line its state asks for and since when
function ns.NewReminderState()
    return { entries = {}, learned = {}, knows = {}, lastKnows = {}, groups = {}, byID = {}, heldKind = {}, heldSince = {} }
end

-- Find out which reminders count for the character; IsKnown(spellID): the client's answer; isSecondLook: true when it was
-- asked again after a loss, which confirms every loss seen before this look. Returns whether a spell that was known is not
-- any more: what a line says can go by each of them
function ns.ReadLearned(state, IsKnown, isSecondLook)
    local wasLearned, didKnow, didLastKnow, isLess = state.learned, state.knows, state.lastKnows, false
    local learned, knows, lastKnows = {}, {}, {}
    local function FindKnown(ids, found)
        for _, spellID in ipairs(ids) do
            if knows[spellID] == nil then
                knows[spellID] = IsKnown(spellID)
                isLess = isLess or didKnow[spellID] == true and not knows[spellID]
                -- one lost only in this look has had no second look yet
                lastKnows[spellID] = knows[spellID]
                    or didLastKnow[spellID] == true and (not isSecondLook or didKnow[spellID] == true)
            end
            found = found or knows[spellID] and spellID or nil
        end
        return found
    end
    for _, entry in ipairs(state.entries) do
        local found = nil
        for _, spell in ipairs(entry.spells or {}) do
            found = FindKnown(spell.ids, found)
        end
        if entry.needs then
            found = FindKnown(entry.needs, nil)
        elseif entry.form then
            found = nil
            for _, spell in ipairs(entry.form.right) do
                found = FindKnown(spell.ids, found)
            end
        elseif not entry.spells then
            found = true
        end
        learned[entry] = found
        isLess = isLess or wasLearned[entry] ~= nil and found == nil
    end
    state.learned, state.knows, state.lastKnows = learned, knows, lastKnows
    return isLess
end

-- Why a reminder that is known does not count for the character: "level" (under its minLevel, or a level nobody knows),
-- "spell" (without the one of its onlyWith); nil when it counts
function ns.WhyNotForCharacter(state, entry, options, level)
    local with = entry.onlyWith
    if entry.minLevel and not (level and level >= entry.minLevel) then
        return "level"
    elseif with and not (state.knows[with.spellID] or options[with.unless]) then
        return "spell"
    end
    return nil
end

-- True if a spell of a group is one the player wants
local function Counts(group, spell)
    return group.wanted == nil or spell.choice == group.wanted
end

-- What a spell of an entry's replacedBy is for the engine: its cast counts only on the player himself
local REPLACING = { onOthers = true }

-- Set which reminders are on, with the settings' reminders.options; those that stay keep what is known about them
function ns.SetReminders(state, entries, options)
    local groups, byID = {}, {}
    for _, entry in ipairs(entries) do
        if entry.spells and not (entry.tracks or entry.items) then
            local group = state.groups[entry] or { status = "unknown" }
            local wanted = entry.choice and options[entry.choice.option]
            wanted = wanted ~= "any" and wanted or nil
            if group.wanted ~= wanted then
                -- what was known was about other spells: only one that is up and counts now too, or that none at all was
                -- up, still holds
                local isNone = group.status == "absent" and group.wanted == nil
                group.wanted, group.other = wanted, nil
                if not isNone and not (group.status == "present" and Counts(group, group.spells[group.spellID])) then
                    group.status = "unknown"
                end
            end
            group.spells, group.charges, group.full, group.shown = {}, entry.charges, group.full or {}, group.shown or {}
            group.right = entry.form and {} or nil
            for _, spell in ipairs(entry.form and entry.form.right or {}) do
                for _, spellID in ipairs(spell.ids) do
                    group.right[spellID] = true
                end
            end
            groups[entry] = group
            for _, spell in ipairs(entry.spells) do
                for _, spellID in ipairs(spell.ids) do
                    group.spells[spellID] = spell
                    byID[spellID] = byID[spellID] or {}
                    byID[spellID][#byID[spellID] + 1] = { group = group, spell = spell }
                end
            end
            for _, spellID in ipairs(entry.replacedBy or {}) do
                byID[spellID] = byID[spellID] or {}
                byID[spellID][#byID[spellID] + 1] = { group = group, spell = REPLACING, isReplacing = true }
            end
        end
    end
    state.entries, state.groups, state.byID = entries, groups, byID
end

-- Follow since when no right form is on. What was unknown in between starts anew: a right one can have been on
local function NoteRightForm(group, now)
    if group.status == "present" and group.right[group.spellID] then
        group.lastRight, group.offSince = group.spellID, nil
    elseif group.status == "unknown" then
        group.offSince = nil
    else
        group.offSince = group.offSince or now
    end
end

-- Note how a group stands now; the length of its buff and its charges are not known until they are set
local function SetGroup(group, status, spellID, expires, source, now, isOwn)
    if group.status ~= status or group.spellID ~= spellID then
        group.since = now
    end
    group.status, group.spellID, group.expires, group.source, group.at = status, spellID, expires, source, now
    group.isOwn = isOwn
    group.duration, group.count, group.countSource = nil, nil, nil
    if group.right then
        NoteRightForm(group, now)
    end
end

-- True if a buff that was read is the one a group already knows
local function IsSameBuff(group, aura)
    if group.status ~= "present" or group.spellID ~= aura.spellID then
        return false
    elseif group.expires and aura.expires then
        return math_abs(group.expires - aura.expires) <= SAME_END_SECONDS
    end
    return group.expires == aura.expires
end

-- Take over a buff that the client shows. One that does not tell its charges keeps those known of the same buff. A fresh one
-- tells how many a full set has. In a fight it can have lost some before the first look, so fewer than known counts only
-- when no fight touched it (isUntouched) and no hit was counted
local function SetRead(group, aura, now, isUntouched)
    local count, countSource = aura.count, "read"
    local isSame = IsSameBuff(group, aura)
    -- a second look at a fresh buff can come after its first hit
    local isFirstLook = not (isSame and group.countSource == "read")
    local isWhole = isUntouched and not (isSame and group.countSource == "hits")
    if not count and isSame then
        count, countSource = group.count, group.countSource
    end
    local spell = group.spells[aura.spellID]
    SetGroup(group, "present", aura.spellID, aura.expires, "read", now, aura.isOwn)
    group.duration = aura.duration or spell.duration
    group.count, group.countSource = count, count and countSource
    group.shown[aura.spellID] = true
    if isFirstLook and aura.count and aura.expires and aura.duration
        and aura.expires - now >= aura.duration - FRESH_SECONDS then
        local known = group.full[spell] or group.charges and group.charges.full
        if isWhole or not known or aura.count > known then
            group.full[spell] = aura.count
        end
    end
end

-- True for a buff that ends later than another one (nil: there is none yet); without an end it lasts longest
local function LastsLonger(aura, other)
    return not other or (other.expires ~= nil and (aura.expires == nil or aura.expires > other.expires))
end

-- True if the client says of every spell of a group that counts that it would not hide its buff
local function IsAllReadable(group, readable)
    for spellID, spell in pairs(group.spells) do
        if Counts(group, spell) and not readable[spellID] then
            return false
        end
    end
    return true
end

-- True if a buff that is not there says that its spell is off. A form may have no buff at all (a Warrior's stances), so
-- only one whose buff was seen can be missed among them. Once every form of the group has shown one (Shadowform, the only
-- one of its group), none of them is on, also after one was left in a fight unseen
local function IsMissedAsBuff(group)
    if not group.right or group.status == "present" and group.shown[group.spellID] then
        return true
    end
    for spellID in pairs(group.spells) do
        if not group.shown[spellID] then
            return false
        end
    end
    return true
end

-- What the client shows of the player's buffs:
--   auras       { spellID, expires (nil: never), duration (its whole length), isOwn (nil: hidden), count (its charges, nil:
--               hidden or none) } of each readable buff of a followed spell
--   isComplete  no buff of the player was hidden: what is not in auras is not there
--   readable    [spell ID] = true: this spell's buff is not hidden now, whatever the others are
--   sinceCombat   seconds since the last fight, 0 in one, nil: there was none
-- A group that this says nothing about keeps what was known
function ns.OnReminderBuffs(state, list, now)
    local isUntouched = not list.sinceCombat or list.sinceCombat > FRESH_SECONDS
    for entry, group in pairs(state.groups) do
        local longest, other, isProven = nil, nil, true
        for _, aura in ipairs(list.auras) do
            local spell = group.spells[aura.spellID]
            if spell and Counts(group, spell) then
                if entry.replacedBy and aura.isOwn == false and LastsLonger(aura, other) then
                    other = aura
                end
                if entry.own and not aura.isOwn then
                    -- somebody else's; with a hidden owner it could be the player's
                    isProven = isProven and aura.isOwn == false
                elseif LastsLonger(aura, longest) then
                    longest = aura
                end
            end
        end
        if other or list.isComplete then
            group.other = other
        end
        if longest then
            SetRead(group, longest, now, isUntouched)
        elseif isProven and (list.isComplete or IsAllReadable(group, list.readable)) and IsMissedAsBuff(group) then
            SetGroup(group, "absent", group.spellID, nil, "read", now)
        end
    end
end

-- The stance bar, which shows some of the player's own buffs as forms: { spellID, isActive } each, nil what is hidden.
-- For a group with a form there it is the truth, also in a fight; only of a spell that is up and has no form there it
-- says nothing
function ns.OnStanceBar(state, forms, now)
    for _, group in pairs(state.groups) do
        local current = group.status == "present" and group.spells[group.spellID] or nil
        local hasForm, active, isSure = false, nil, true
        local isCurrentThere = current == nil
        for _, form in ipairs(forms) do
            local spell = form.spellID and group.spells[form.spellID]
            isCurrentThere = isCurrentThere or not form.spellID or spell == current
            if spell then
                hasForm = true
                active = active or (form.isActive and form.spellID) or nil
                isSure = isSure and form.isActive ~= nil
            elseif not form.spellID then
                -- a hidden form could be one of the group's
                isSure = isSure and form.isActive == false
            end
        end
        if active then
            SetGroup(group, "present", active, nil, "bar", now, true)
        elseif hasForm and isCurrentThere and isSure then
            SetGroup(group, "absent", group.spellID, nil, "bar", now)
        end
    end
end

-- A form that changes comes at most this many seconds after what changes it: the player's cast or death, or that he
-- turned its buff off
local EXPLAINS_FORM = { cast = 1, death = 1, cancel = 1 }

-- The client told that the player's form changed, after its buffs and the stance bar were looked at. Leaving a form is no
-- cast: a group of the check "form" that neither of them told about at this moment, and no cast just before, is unknown now
function ns.OnFormChange(state, now)
    for _, group in pairs(state.groups) do
        if group.right and group.status ~= "unknown" and now - group.at > (EXPLAINS_FORM[group.source] or 0) then
            SetGroup(group, "unknown", group.spellID, nil, nil, now)
        end
    end
end

-- The player's own buff of a group gave way to another spell of his ("cast") or was turned off ("cancel"): somebody else's
-- that was seen beside it still stands
local function SetReplaced(group, source, now)
    local other = group.other
    if other and not (other.expires and other.expires <= now) then
        SetGroup(group, "present", other.spellID, other.expires, "read", now, false)
        group.duration = other.duration
    else
        SetGroup(group, "absent", group.spellID, nil, source, now)
    end
end

-- The player cast a spell; target: "self", "other", nil when the client does not tell. Returns whether it is followed
function ns.OnReminderCast(state, spellID, target, now)
    local uses = state.byID[spellID]
    if not uses then
        return false
    end
    for _, use in ipairs(uses) do
        local spell, group = use.spell, use.group
        local isOnPlayer = not spell.onOthers or target == "self"
        -- one with a hidden target may have landed on the player or not
        if isOnPlayer or target ~= "other" or spell.isGreater then
            if not use.isReplacing and Counts(group, spell) then
                -- it also takes the place of another spell of its group
                if isOnPlayer then
                    SetGroup(group, "present", spellID, spell.duration and now + spell.duration or nil, "cast", now, true)
                    group.duration = spell.duration
                    if group.charges then
                        group.count, group.countSource = group.full[spell] or group.charges.full, "cast"
                    end
                else
                    SetGroup(group, "unknown", group.spellID, nil, nil, now)
                end
            elseif group.status == "present" and group.isOwn ~= false then
                -- one the player does not want takes the place of the own one that counts, never of somebody else's
                if isOnPlayer and group.isOwn then
                    SetReplaced(group, "cast", now)
                else
                    SetGroup(group, "unknown", group.spellID, nil, nil, now)
                end
            end
        end
    end
    return true
end

-- The player turned a buff off (a right-click on it, /cancelaura); IsCancelled(spellID): whether it was this one. Returns
-- whether one that is followed is off now
function ns.OnReminderCancel(state, IsCancelled, now)
    local isNews = false
    for _, group in pairs(state.groups) do
        if group.other and IsCancelled(group.other.spellID) then
            group.other = nil
        end
        if group.status == "present" and IsCancelled(group.spellID) then
            SetReplaced(group, "cancel", now)
            isNews = true
        end
    end
    return isNews
end

-- The player right-clicked a buff and the client hides which one: a buff he should not have, which a line may just have
-- told him to turn off, can be it, so it is unknown now. Every other one counts as up: more likely it was not that one, and
-- no line may come from a guess. Returns whether there is such a buff; facts: as for the checks
function ns.OnReminderUnsureCancel(state, facts, now)
    local isNews = false
    for entry, group in pairs(state.groups) do
        if entry.check == "expected" and group.status == "present" and not ns.IsExpected(entry.expected, facts) then
            SetGroup(group, "unknown", group.spellID, nil, "click", now)
            isNews = true
        end
    end
    return isNews
end

-- The player died: every buff is gone
function ns.OnReminderDeath(state, now)
    for _, group in pairs(state.groups) do
        SetGroup(group, "absent", group.spellID, nil, "death", now)
        group.other = nil
    end
end

-- The player's pet is gone, or another one is out: a buff that goes with it is off, until the client shows it again or the
-- player casts it. Returns whether there is one
function ns.OnReminderPetChange(state, now)
    local isFollowed = false
    for entry, group in pairs(state.groups) do
        if entry.endsWithPet then
            SetGroup(group, "absent", group.spellID, nil, "pet", now)
            isFollowed = true
        end
    end
    return isFollowed
end

-- The player summoned a demon of ns.DEMONS: the buff of Demonic Sacrifice ends, with Demonic Pact only that of the same demon.
-- hasPact: whether the player has that talent, nil: not known. Where nobody can tell, the buff is unknown now
function ns.OnReminderSummon(state, demon, hasPact, now)
    for _, group in pairs(state.groups) do
        local spellID = group.spellID
        if group.status == "present" and group.spells[demon.effect] then
            if hasPact == false or spellID == demon.effect then
                SetGroup(group, "absent", spellID, nil, "cast", now)
            elseif hasPact == nil or spellID == ns.DEMONIC_SACRIFICE then
                SetGroup(group, "unknown", spellID, nil, nil, now)
            end
        end
    end
end

-- How the buffs of a reminder stand now; one whose end has passed is gone
function ns.GetReminderBuff(state, entry, now)
    local group = state.groups[entry]
    if group.status == "present" and group.expires and group.expires <= now then
        SetGroup(group, "absent", group.spellID, nil, "end", group.expires)
    end
    return group
end

-- What UNIT_COMBAT calls a hit without damage (Blizzard's CombatFeedback.lua). Whether an absorbed one takes a charge is
-- not known: it takes none here, for a count that stays too high only shows its line late
local NO_DAMAGE = { ABSORB = true, BLOCK = true, RESIST = true }

-- True if a UNIT_COMBAT of the player is a hit taken: its event and flagText, both plain
function ns.IsHitTaken(event, flagText)
    return event == "WOUND" and not NO_DAMAGE[flagText]
end

-- True if a reminder counts the hits taken in a fight with these options
function ns.CountsHits(entry, options)
    local hits = entry.charges and entry.charges.hits
    return hits ~= nil and (not hits.option or options[hits.option] == true)
end

-- The player took a hit: it uses up one charge of each buff whose entry counts such hits, while the client hides the buff
-- (IsReadable(spellID) false: else its charges are read). Without a charge left the buff is gone. Returns whether a count
-- changed
function ns.OnReminderHit(state, options, isPhysical, IsReadable, now)
    local isNews = false
    for entry in pairs(state.groups) do
        if ns.CountsHits(entry, options) and (isPhysical or not entry.charges.hits.isPhysical) then
            local group, recovery = ns.GetReminderBuff(state, entry, now), entry.charges.hits.recovery or 0
            if group.status == "present" and group.count and not (group.hitAt and now < group.hitAt + recovery)
                and not IsReadable(group.spellID) then
                isNews, group.hitAt = true, now
                group.count, group.countSource = group.count - 1, "hits"
                if group.count <= 0 then
                    SetGroup(group, "absent", group.spellID, nil, "hits", now)
                end
            end
        end
    end
    return isNews
end

--------------------------------------------------------------------------------
-- The lines
--------------------------------------------------------------------------------

-- How a reminder stands, by its entry's check: (state, entry, facts) -> the kind of line it asks for (nil: none), when
-- that changes by time alone (nil: never), the spell it is about (nil: any of the entry's), which of the entry's
-- moreTexts says it (nil: the text of the kind), and a table with what else its line says (nil: nothing): count, hand, icon
-- (a texture instead of the spell's), name (for a spell whose name the client does not tell), buff (a name instead of the
-- spell's), item (the item ID behind {item}). facts:
--   now            the time
--   warnBefore     "Warn before a buff runs out"
--   options        the settings' reminders.options
--   inCombat, combatStartedAt, hasEnemy   as in Conditions.lua
--   isGrouped      in a party or raid of the player's own
--   isMounted, isBattleground, instanceType   where the player is
--   level          the player's level, nil: not known
--   spec           the skill line of the player's spec (Spec.lua), nil without one
--   GetTracked(key)   how the tracking of an entry of Spells.lua stands ("present", "absent", "unknown") and when that ends
--   hasSealHelper  the Unsealed Wrath text looks after the seals
--   HasTalent(spellID)   whether the player has a talent of ns.REMINDER_TALENTS, nil: not known (Spec.lua)
--   signs, tracking, pet, ammo, weapons, items, itemsAtStart, soulstone, shield, group   what the entries' reads name
--                  (ReminderReads.lua), in the form ReminderChecks.lua takes
--   totems         what is known of the Shaman's totems (Totems.lua), nil while nobody follows them
--   spellHitAt     when a spell hit the player last, nil: none did
--   IsSpellReady(spellID)   whether a spell is off cooldown and there is mana for it, nil: not known (ReminderReads.lua)
ns.REMINDER_CHECKS = {}

-- True if the charges are known and under the number of the entry's option for them
function ns.AreChargesLow(entry, count, options)
    local limit = entry.charges and options[entry.charges.option]
    return limit ~= nil and count ~= nil and count > 0 and count < limit
end

-- When the warning for a group's buff begins, one with an end
local function GetWarnAt(group, warnBefore)
    return group.expires - (group.duration and math_min(warnBefore, group.duration / WARN_PART) or warnBefore)
end

-- The spell the line for a missing buff is about: the one that was up last. A Greater Blessing or a Prayer, which the
-- character may not know, gives way to the first spell of the entry that he does know (nil)
local function GetMissingSpell(group)
    local spell = group.spells[group.spellID]
    return not (spell and spell.isGreater) and group.spellID or nil
end

function ns.REMINDER_CHECKS.buff(state, entry, facts)
    local group = ns.GetReminderBuff(state, entry, facts.now)
    if group.status == "absent" then
        return "missing", nil, not entry.namesBest and GetMissingSpell(group) or nil
    elseif group.status == "present" then
        local warnAt = group.expires and GetWarnAt(group, facts.warnBefore)
        if warnAt and facts.now >= warnAt then
            return "expiring", group.expires, group.spellID
        elseif ns.AreChargesLow(entry, group.count, facts.options) then
            return "expiring", warnAt, group.spellID, "charges", { count = group.count }
        end
        return nil, warnAt
    end
    return nil
end

-- Whether a buff, form or shield should be there, for an entry's expected: true, false, or nil when only the spec could
-- tell and there is none
function ns.IsExpected(expected, facts)
    local mode = facts.options[expected.option]
    if mode == "talents" then
        if not facts.spec then
            return nil
        end
        return facts.spec == expected.spec
    end
    return mode == "always"
end

-- Whether the player wants to be told now to turn a buff off that he should not have. In a battleground the client's roles
-- are the team's, which does not count
local function IsToldToTurnOff(entry, facts)
    local when = facts.options[entry.expected.offOption]
    local group = facts.isGrouped and not ns.BATTLEGROUNDS[facts.instanceType or "none"] and facts.group or nil
    if group and group.player.role == "TANK" then
        return false
    elseif when == "tank" then
        return group ~= nil and ns.HasOtherTank(group, facts.instanceType)
    end
    return when == "always" or facts.isGrouped
end

-- A buff that only some should have: for them as every buff, for the others wrong while it is up
function ns.REMINDER_CHECKS.expected(state, entry, facts)
    local isExpected = ns.IsExpected(entry.expected, facts)
    if isExpected then
        return ns.REMINDER_CHECKS.buff(state, entry, facts)
    end
    local group = ns.GetReminderBuff(state, entry, facts.now)
    if isExpected == false and group.status == "present" and IsToldToTurnOff(entry, facts) then
        return "wrong", group.expires, group.spellID
    end
    return nil
end

-- The spell a wrong one gives way to: the first of the entry's that the character knows, else the last
local function GetSwitchTo(state, entry, options)
    local list = entry.switchTo
    list = list.option and list[options[list.option]] or list
    for _, spell in ipairs(list) do
        for _, spellID in ipairs(spell.ids) do
            if state.knows[spellID] then
                return spell.ids[1]
            end
        end
    end
    return list[#list].ids[1]
end

-- One of the entry's spells is up that should not be now, or should not while its sign holds
function ns.REMINDER_CHECKS.wrongSpell(state, entry, facts)
    local group = ns.GetReminderBuff(state, entry, facts.now)
    if group.status ~= "present" or not entry.wrongSpells[group.spellID] then
        return nil
    end
    local isWrong, changesAt = true, group.expires
    if entry.sign then
        if not (facts.inCombat and facts.hasEnemy) then
            return nil
        end
        isWrong, changesAt = ns.FIGHT_SIGNS[entry.sign](facts.signs, facts.now, facts.options[entry.combatDelay])
    end
    if isWrong then
        return "wrong", changesAt, GetSwitchTo(state, entry, facts.options)
    end
    return nil, changesAt
end

-- The right form a line is about: the one that was on last while the character still knows it, else the first known one;
-- nil when none is known
local function GetRightForm(state, entry, group)
    if group.lastRight and state.knows[group.lastRight] then
        return group.lastRight
    end
    for _, spell in ipairs(entry.form.right) do
        for _, spellID in ipairs(spell.ids) do
            if state.knows[spellID] then
                return spellID
            end
        end
    end
    return nil
end

-- Since when no right form is on, and no shield either where the entry asks for that; nil while one is or nobody knows
local function GetOffSince(form, group, shield)
    if not form.noShield then
        return group.offSince
    elseif group.offSince and shield and shield.isWorn == false then
        return math_max(group.offSince, shield.since)
    end
    return nil
end

-- No right form has been on for a while in a fight: another one of the set is, or none
function ns.REMINDER_CHECKS.form(state, entry, facts)
    local form, group = entry.form, ns.GetReminderBuff(state, entry, facts.now)
    local offSince = GetOffSince(form, group, facts.shield)
    if not offSince or not facts.inCombat or form.needsEnemy and not facts.hasEnemy
        or entry.expected and ns.IsExpected(entry.expected, facts) ~= not entry.expected.isNot then
        return nil
    end
    local spellID = GetRightForm(state, entry, group)
    if not spellID then
        return nil
    end
    local showsAt = offSince + facts.options[form.delay]
    if facts.now < showsAt then
        return nil, showsAt
    end
    return group.status == "present" and "wrong" or "missing", nil, spellID
end

-- What lasts a minute at most (a seal, Ice Barrier) is only worth a line in a fight, with an enemy to hit
function ns.REMINDER_CHECKS.tracked(_, entry, facts)
    if not (facts.inCombat and facts.hasEnemy) then
        return nil
    end
    local status, ends = facts.GetTracked(entry.tracks)
    if status == "absent" then
        return "missing"
    end
    return nil, ends
end

-- The same for the seals, silent while the Unsealed Wrath text looks after them
function ns.REMINDER_CHECKS.seal(state, entry, facts)
    if facts.hasSealHelper then
        return nil
    end
    return ns.REMINDER_CHECKS.tracked(state, entry, facts)
end

-- True if the character knows a rank of a spell
local function KnowsSpell(state, spell)
    for _, spellID in ipairs(spell.ids) do
        if state.knows[spellID] then
            return true
        end
    end
    return false
end

-- The first rank of the spell the player chose for an entry, nil without a choice: of several spells of that choice the
-- first one the character knows. Second return: true when none is known and nobody else can cast it on the player
function ns.GetWantedSpell(state, entry)
    local wanted = state.groups[entry] and state.groups[entry].wanted
    local first = nil
    for _, spell in ipairs(wanted and entry.spells or {}) do
        if spell.choice == wanted then
            if KnowsSpell(state, spell) then
                return spell.ids[1], false
            end
            first = first or spell
        end
    end
    return first and first.ids[1], first ~= nil and not first.onOthers
end

-- When a reminder may show from: now, or once the fight has lasted as long as its entry asks for; nil out of one
local function ShowsFrom(entry, facts)
    if not entry.combatDelay then
        return facts.now
    end
    return facts.combatStartedAt and facts.combatStartedAt + facts.options[entry.combatDelay]
end

-- The lines the reminders ask for now, from the top: { id, entry, kind, text, spellID } each, with what else their check
-- told (count, hand, icon, name, buff, item). Second return: when that changes by time alone, nil for never
function ns.ListReminderLines(state, facts)
    local now = facts.now
    local asked, isAsked, changesAt = {}, {}, nil
    local function ChangesAt(at)
        if at and (not changesAt or at < changesAt) then
            changesAt = at
        end
    end
    for _, entry in ipairs(state.entries) do
        local kind, at, spellID, more, about = nil, nil, nil, nil, nil
        local wanted, isOutOfReach = ns.GetWantedSpell(state, entry)
        local isUsed = state.learned[entry] and not isOutOfReach and IsUsed(entry, facts.options)
            and (not entry.needsTalent or facts.HasTalent(entry.needsTalent))
            and not ns.WhyNotForCharacter(state, entry, facts.options, facts.level)
        local from = isUsed and ShowsFrom(entry, facts) or nil
        if from and from <= now then
            kind, at, spellID, more, about = ns.REMINDER_CHECKS[entry.check](state, entry, facts)
            kind = kind and entry.texts[kind] and kind or nil
        else
            at = from
        end
        ChangesAt(at)
        if state.heldKind[entry] ~= kind then
            state.heldKind[entry], state.heldSince[entry] = kind, now
        end
        if kind then
            local showsAt = state.heldSince[entry] + (entry.after or 0)
            if now >= showsAt then
                local text = entry.texts[kind]
                if more then
                    text, spellID = entry.moreTexts[more].text, entry.moreTexts[more].spellID or spellID
                elseif kind == "missing" and wanted then
                    text, spellID = entry.choice.missing, wanted
                end
                isAsked[entry.key] = true
                local line = about or {}
                line.id, line.entry, line.kind, line.text = entry.key, entry, kind, text
                line.spellID = spellID or entry.icon or state.learned[entry]
                asked[#asked + 1] = line
            else
                ChangesAt(showsAt)
            end
        end
    end
    local lines = {}
    for _, kind in ipairs(LINE_ORDER) do
        for _, line in ipairs(asked) do
            if line.kind == kind and not isAsked[line.entry.yieldsTo] then
                lines[#lines + 1] = line
            end
        end
    end
    return lines, changesAt
end

-- The sample line of a kind for a class, a Paladin's for one without reminders or without one of this kind
function ns.GetSampleLine(class, kind)
    local samples = ns.REMINDER_SAMPLES
    local sample = samples[class] and samples[class][kind] or samples.PALADIN[kind]
    return { id = "sample " .. kind, kind = kind, text = sample.text, spellID = sample.spellID, name = sample.name }
end

-- The lines with a class's sample of every kind of its reminders that has none, in the same order (Edit Mode, /fst test)
function ns.AddSampleLines(lines, class)
    local list, samples = {}, ns.REMINDER_SAMPLES[class] or ns.REMINDER_SAMPLES.PALADIN
    for _, kind in ipairs(LINE_ORDER) do
        local count = #list
        for _, line in ipairs(lines) do
            if line.kind == kind then
                list[#list + 1] = line
            end
        end
        if #list == count and samples[kind] then
            list[count + 1] = ns.GetSampleLine(class, kind)
        end
    end
    return list
end

-- What the settings page says beside a reminder to a character that knows none of the spells it counts for (the same ones
-- as in ns.ReadLearned), nil for one that knows one and for a reminder without any; IsKnown(spellID): the client's answer
function ns.DescribeUnlearnedReminder(entry, IsKnown)
    local spells = entry.needs and { { ids = entry.needs } } or entry.form and entry.form.right or entry.spells
    if not spells then
        return nil
    end
    for _, spell in ipairs(spells) do
        for _, spellID in ipairs(spell.ids) do
            if IsKnown(spellID) then
                return nil
            end
        end
    end
    return "Your character has not learned " .. (entry.noun or entry.name) .. " yet."
end

-- What a line says; GetName(spellID), GetItemName(itemID): a name in the client's language, nil when it does not tell. The
-- second is needed only for a line about an item
function ns.DescribeReminder(line, GetName, GetItemName)
    local text = line.text
    if line.count == 1 then
        text = text:gsub("{count} charges", "1 charge")
    end
    text = text:gsub("{buff}", function()
        return line.buff or GetName(line.spellID) or line.name or line.entry.name
    end)
    text = text:gsub("{item}", function()
        return line.item and GetItemName(line.item) or line.entry.itemName
    end)
    text = text:gsub("{hand}", line.hand or "")
    return (text:gsub("{count}", tostring(line.count)))
end
