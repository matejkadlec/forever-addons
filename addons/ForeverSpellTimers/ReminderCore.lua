local _, ns = ...

-- The reminders without game calls (tests/foreverspelltimers/ runs it outside the client): their default settings, how
-- each buff stands, and which lines that makes. In a fight the client hides the player's buffs, so what was read last
-- stays and follows the player's own casts, death and the time; the stance bar tells some of them there too. What nobody
-- could tell yet is unknown, and unknown shows nothing. The reminders that go by more than buffs have their checks in
-- ReminderChecks.lua.

local ipairs = ipairs
local math_max = math.max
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

-- "Warn before a buff runs out"
ns.WARN_BEFORE = { min = 10, max = 600 }

-- The options that several reminders of a class go by, above them on its tab
function ns.ClassReminderOptions(class)
    return ns.REMINDER_CLASS_OPTIONS[class] or {}
end

-- True if a reminder goes by an option of its class
function ns.UsesReminderOption(entry, key)
    return entry.combatDelay == key or entry.petOption == key
        or entry.needsOption ~= nil and entry.needsOption.option == key
        or entry.switchTo ~= nil and entry.switchTo.option == key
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
--   groups    [entry] = how its buffs stand, for every entry whose buffs the engine follows itself: status ("present",
--             "absent" or "unknown"), spellID (the last one that was up), expires (nil: never), source ("read", "bar", "cast",
--             "death", "end") and at, when that was, isOwn (the player's own, nil: not known); spells: spell ID -> its
--             spell of the entry, wanted: the choice that alone counts (nil: every spell)
--   byID      spell ID -> a list of { group, spell }
--   heldKind, heldSince   [entry] = the kind of line its state asks for and since when
function ns.NewReminderState()
    return { entries = {}, learned = {}, knows = {}, groups = {}, byID = {}, heldKind = {}, heldSince = {} }
end

-- Find out which reminders count for the character; IsKnown(spellID): the client's answer. Returns whether one that
-- counted does not any more
function ns.ReadLearned(state, IsKnown)
    local wasLearned, isLess = state.learned, false
    local learned, knows = {}, {}
    local function FindKnown(ids, found)
        for _, spellID in ipairs(ids) do
            if knows[spellID] == nil then
                knows[spellID] = IsKnown(spellID)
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
        elseif not entry.spells then
            found = true
        end
        learned[entry] = found
        isLess = isLess or wasLearned[entry] ~= nil and found == nil
    end
    state.learned, state.knows = learned, knows
    return isLess
end

-- True if a spell of a group is one the player wants
local function Counts(group, spell)
    return group.wanted == nil or spell.choice == group.wanted
end

-- Set which reminders are on, with the settings' reminders.options; those that stay keep what is known about them
function ns.SetReminders(state, entries, options)
    local groups, byID = {}, {}
    for _, entry in ipairs(entries) do
        if entry.spells and not entry.tracks then
            local group = state.groups[entry] or { status = "unknown" }
            local wanted = entry.choice and options[entry.choice.option]
            wanted = wanted ~= "any" and wanted or nil
            if group.wanted ~= wanted then
                -- what was known was about other spells: only one that is up and counts now too, or that none at all was
                -- up, still holds
                local isNone = group.status == "absent" and group.wanted == nil
                group.wanted = wanted
                if not isNone and not (group.status == "present" and Counts(group, group.spells[group.spellID])) then
                    group.status = "unknown"
                end
            end
            group.spells = {}
            groups[entry] = group
            for _, spell in ipairs(entry.spells) do
                for _, spellID in ipairs(spell.ids) do
                    group.spells[spellID] = spell
                    byID[spellID] = byID[spellID] or {}
                    byID[spellID][#byID[spellID] + 1] = { group = group, spell = spell }
                end
            end
        end
    end
    state.entries, state.groups, state.byID = entries, groups, byID
end

-- Note how a group stands now
local function SetGroup(group, status, spellID, expires, source, now, isOwn)
    group.status, group.spellID, group.expires, group.source, group.at = status, spellID, expires, source, now
    group.isOwn = isOwn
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

-- What the client shows of the player's buffs:
--   auras       { spellID, expires (nil: never), isOwn (nil: hidden) } of each readable buff of a followed spell
--   isComplete  no buff of the player was hidden: what is not in auras is not there
--   readable    [spell ID] = true: this spell's buff is not hidden now, whatever the others are
-- A group that this says nothing about keeps what was known
function ns.OnReminderBuffs(state, list, now)
    for entry, group in pairs(state.groups) do
        local longest, isProven = nil, true
        for _, aura in ipairs(list.auras) do
            local spell = group.spells[aura.spellID]
            if spell and Counts(group, spell) then
                if entry.own and not aura.isOwn then
                    -- somebody else's; with a hidden owner it could be the player's
                    isProven = isProven and aura.isOwn == false
                elseif LastsLonger(aura, longest) then
                    longest = aura
                end
            end
        end
        if longest then
            SetGroup(group, "present", longest.spellID, longest.expires, "read", now, longest.isOwn)
        elseif isProven and (list.isComplete or IsAllReadable(group, list.readable)) then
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
            if Counts(group, spell) then
                -- it also takes the place of another spell of its group
                if isOnPlayer then
                    SetGroup(group, "present", spellID, spell.duration and now + spell.duration or nil, "cast", now, true)
                else
                    SetGroup(group, "unknown", group.spellID, nil, nil, now)
                end
            elseif group.status == "present" and group.isOwn ~= false then
                -- one the player does not want takes the place of the own one that counts, never of somebody else's
                local isReplaced = isOnPlayer and group.isOwn
                SetGroup(group, isReplaced and "absent" or "unknown", group.spellID, nil, isReplaced and "cast" or nil, now)
            end
        end
    end
    return true
end

-- The player died: every buff is gone
function ns.OnReminderDeath(state, now)
    for _, group in pairs(state.groups) do
        SetGroup(group, "absent", group.spellID, nil, "death", now)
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

--------------------------------------------------------------------------------
-- The lines
--------------------------------------------------------------------------------

-- How a reminder stands, by its entry's check: (state, entry, facts) -> the kind of line it asks for (nil: none), when
-- that changes by time alone (nil: never), the spell it is about (nil: any of the entry's) and which of the entry's
-- moreTexts says it (nil: the text of the kind). facts:
--   now            the time
--   warnBefore     "Warn before a buff runs out"
--   options        the settings' reminders.options
--   inCombat, combatStartedAt, hasEnemy   as in Conditions.lua
--   isGrouped      in a party or raid of the player's own
--   isMounted, isBattleground   where the player is
--   spec           the skill line of the player's spec (Spec.lua), nil without one
--   seal, sealEnds       how the seal tracking stands ("present", "absent", "unknown") and when the seal ends
--   hasSealHelper  the Unsealed Wrath text looks after the seals
--   HasTalent(spellID)   whether the player has a talent of ns.REMINDER_TALENTS, nil: not known (Spec.lua)
--   signs, tracking, pet, ammo   what the entries' reads name (ReminderReads.lua), in the form ReminderChecks.lua takes
ns.REMINDER_CHECKS = {}

function ns.REMINDER_CHECKS.buff(state, entry, facts)
    local group = ns.GetReminderBuff(state, entry, facts.now)
    if group.status == "absent" then
        return "missing", nil, group.spellID
    elseif group.status == "present" and group.expires then
        local warnAt = group.expires - facts.warnBefore
        if facts.now >= warnAt then
            return "expiring", group.expires, group.spellID
        end
        return nil, warnAt
    end
    return nil
end

-- Whether a buff should be there, for an entry's expected: true, false, or nil when only the spec could tell and there is
-- none
local function IsExpected(expected, facts)
    local mode = facts.options[expected.option]
    if mode == "talents" then
        return facts.spec and facts.spec == expected.spec
    end
    return mode == "always"
end

-- A buff that only some should have: for them as every buff, for the others wrong while it is up
function ns.REMINDER_CHECKS.expected(state, entry, facts)
    local isExpected = IsExpected(entry.expected, facts)
    if isExpected then
        return ns.REMINDER_CHECKS.buff(state, entry, facts)
    end
    local group = ns.GetReminderBuff(state, entry, facts.now)
    if isExpected == false and group.status == "present"
        and (facts.isGrouped or not facts.options[entry.expected.groupOption]) then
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

-- A seal lasts half a minute: only worth a line in a fight, with an enemy to hit
function ns.REMINDER_CHECKS.seal(_, _, facts)
    if facts.hasSealHelper or not (facts.inCombat and facts.hasEnemy) then
        return nil
    elseif facts.seal == "absent" then
        return "missing"
    end
    return nil, facts.sealEnds
end

-- The first rank of the spell the player chose for an entry, nil without a choice
local function GetWantedSpell(state, entry)
    local wanted = state.groups[entry] and state.groups[entry].wanted
    for _, spell in ipairs(wanted and entry.spells or {}) do
        if spell.choice == wanted then
            return spell.ids[1]
        end
    end
    return nil
end

-- When a reminder may show from: now, or once the fight has lasted as long as its entry asks for; nil out of one
local function ShowsFrom(entry, facts)
    if not entry.combatDelay then
        return facts.now
    end
    return facts.combatStartedAt and facts.combatStartedAt + facts.options[entry.combatDelay]
end

-- The lines the reminders ask for now, from the top: { id, entry, kind, text, spellID, count } each. Second return: when
-- that changes by time alone, nil for never
function ns.ListReminderLines(state, facts)
    local now = facts.now
    local asked, isAsked, changesAt = {}, {}, nil
    local function ChangesAt(at)
        if at and (not changesAt or at < changesAt) then
            changesAt = at
        end
    end
    for _, entry in ipairs(state.entries) do
        local kind, at, spellID, more = nil, nil, nil, nil
        local isUsed = state.learned[entry] and IsUsed(entry, facts.options)
        local from = isUsed and ShowsFrom(entry, facts) or nil
        if from and from <= now then
            kind, at, spellID, more = ns.REMINDER_CHECKS[entry.check](state, entry, facts)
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
                local text, wanted = entry.texts[kind], GetWantedSpell(state, entry)
                if more then
                    text, spellID = entry.moreTexts[more].text, entry.moreTexts[more].spellID
                elseif kind == "missing" and wanted then
                    text, spellID = entry.choice.missing, wanted
                end
                isAsked[entry.key] = true
                asked[#asked + 1] = { id = entry.key, entry = entry, kind = kind, text = text,
                    spellID = spellID or entry.icon or state.learned[entry], count = facts.ammo }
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

-- The sample line of a kind for a class, a Paladin's for one without reminders
function ns.GetSampleLine(class, kind)
    local sample = (ns.REMINDER_SAMPLES[class] or ns.REMINDER_SAMPLES.PALADIN)[kind]
    return { id = "sample " .. kind, kind = kind, text = sample.text, spellID = sample.spellID, name = sample.name }
end

-- The lines with a class's sample of every kind that has none, in the same order (Edit Mode, /fst test)
function ns.AddSampleLines(lines, class)
    local list = {}
    for _, kind in ipairs(LINE_ORDER) do
        local count = #list
        for _, line in ipairs(lines) do
            if line.kind == kind then
                list[#list + 1] = line
            end
        end
        if #list == count then
            list[count + 1] = ns.GetSampleLine(class, kind)
        end
    end
    return list
end

-- What a line says; GetName(spellID): a spell's name in the client's language, nil when it does not tell
function ns.DescribeReminder(line, GetName)
    local text = line.text:gsub("{buff}", function()
        return GetName(line.spellID) or line.name or line.entry.name
    end)
    return (text:gsub("{count}", tostring(line.count)))
end
