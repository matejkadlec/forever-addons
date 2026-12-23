local _, ns = ...

-- The reminders without game calls (tests/foreverspelltimers/ runs it outside the client): their default settings, how
-- each buff stands, and which lines that makes. In a fight the client hides the player's buffs, so what was read last
-- stays and follows the player's own casts, death and the time; the stance bar tells some of them there too. What nobody
-- could tell yet is unknown, and unknown shows nothing.

local ipairs = ipairs
local math_max = math.max
local pairs = pairs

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

-- The default settings: "Enable reminders", their own "Enable conditions" (Conditions.lua), "Warn before a buff runs
-- out", "Show icons", "Move with the timer bars", which reminders show and the look of each kind; x and y, their own
-- place as an offset from the screen center, are only there once they stood apart from the bars
function ns.DefaultReminders()
    local reminders = {
        enabled = true, warnBefore = 60, showIcon = true, withBars = true, show = {},
        conditions = { always = false, inCombat = true, afterCombat = false, afterCombatSeconds = 30, inDungeon = true,
            inBattleground = true }
    }
    for _, entry in ipairs(ns.REMINDERS) do
        reminders.show[entry.key] = entry.enabled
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
--   learned   [entry] = a spell of it that the character knows, nil: it does not count (ns.REMINDERS, spells)
--   groups    [entry] = how its buffs stand, for every entry the engine follows itself: status ("present", "absent" or
--             "unknown"), spellID (the last one that was up), expires (nil: never), source ("read", "bar", "cast",
--             "death", "end") and at, when that was
--   byID      spell ID -> a list of { group, spell }
--   heldKind, heldSince   [entry] = the kind of line its state asks for and since when
function ns.NewReminderState()
    return { entries = {}, learned = {}, groups = {}, byID = {}, heldKind = {}, heldSince = {} }
end

-- Set which reminders are on; those that stay keep what is known about them
function ns.SetReminders(state, entries)
    local groups, byID = {}, {}
    for _, entry in ipairs(entries) do
        if not entry.tracks then
            local group = state.groups[entry] or { status = "unknown" }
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
local function SetGroup(group, status, spellID, expires, source, now)
    group.status, group.spellID, group.expires, group.source, group.at = status, spellID, expires, source, now
end

-- True for a buff that ends later than another one (nil: there is none yet); without an end it lasts longest
local function LastsLonger(aura, other)
    return not other or (other.expires ~= nil and (aura.expires == nil or aura.expires > other.expires))
end

-- True if the client says of every spell of a group that it would not hide its buff
local function IsAllReadable(group, readable)
    for spellID in pairs(group.spells) do
        if not readable[spellID] then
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
            if group.spells[aura.spellID] then
                if entry.own and not aura.isOwn then
                    -- somebody else's; with a hidden owner it could be the player's
                    isProven = isProven and aura.isOwn == false
                elseif LastsLonger(aura, longest) then
                    longest = aura
                end
            end
        end
        if longest then
            SetGroup(group, "present", longest.spellID, longest.expires, "read", now)
        elseif isProven and (list.isComplete or IsAllReadable(group, list.readable)) then
            SetGroup(group, "absent", group.spellID, nil, "read", now)
        end
    end
end

-- The stance bar, which shows some of the player's own buffs as forms: { spellID, isActive } each, nil what is hidden.
-- For a group with a form there it is the truth, also in a fight
function ns.OnStanceBar(state, forms, now)
    for _, group in pairs(state.groups) do
        local hasForm, active, isSure = false, nil, true
        for _, form in ipairs(forms) do
            if form.spellID and group.spells[form.spellID] then
                hasForm = true
                active = active or (form.isActive and form.spellID) or nil
                isSure = isSure and form.isActive ~= nil
            elseif not form.spellID then
                -- a hidden form could be one of the group's
                isSure = isSure and form.isActive == false
            end
        end
        if active then
            SetGroup(group, "present", active, nil, "bar", now)
        elseif hasForm and isSure then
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
        local spell = use.spell
        if not spell.onOthers or target == "self" then
            -- it also takes the place of another spell of its group
            SetGroup(use.group, "present", spellID, spell.duration and now + spell.duration or nil, "cast", now)
        elseif target ~= "other" or spell.isGreater then
            -- it may have landed on the player or not
            SetGroup(use.group, "unknown", use.group.spellID, nil, nil, now)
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
-- that changes by time alone (nil: never), and the spell it is about (nil: any of the entry's). facts:
--   now            the time
--   warnBefore     "Warn before a buff runs out"
--   inCombat, hasEnemy   as in Conditions.lua
--   seal, sealEnds       how the seal tracking stands ("present", "absent", "unknown") and when the seal ends
--   hasSealHelper  the Unsealed Wrath text looks after the seals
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

-- A seal lasts half a minute: only worth a line in a fight, with an enemy to hit
function ns.REMINDER_CHECKS.seal(_, _, facts)
    if facts.hasSealHelper or not (facts.inCombat and facts.hasEnemy) then
        return nil
    elseif facts.seal == "absent" then
        return "missing"
    end
    return nil, facts.sealEnds
end

-- The lines the reminders ask for now, from the top: { id, entry, kind, spellID } each. Second return: when that changes
-- by time alone, nil for never
function ns.ListReminderLines(state, facts)
    local now = facts.now
    local byKind, changesAt = {}, nil
    local function ChangesAt(at)
        if at and (not changesAt or at < changesAt) then
            changesAt = at
        end
    end
    for _, entry in ipairs(state.entries) do
        local kind, at, spellID = nil, nil, nil
        if state.learned[entry] then
            kind, at, spellID = ns.REMINDER_CHECKS[entry.check](state, entry, facts)
            kind = kind and entry.texts[kind] and kind or nil
        end
        ChangesAt(at)
        if state.heldKind[entry] ~= kind then
            state.heldKind[entry], state.heldSince[entry] = kind, now
        end
        if kind then
            local showsAt = state.heldSince[entry] + (entry.after or 0)
            if now >= showsAt then
                byKind[kind] = byKind[kind] or {}
                byKind[kind][#byKind[kind] + 1] = { id = entry.key, entry = entry, kind = kind,
                    spellID = spellID or state.learned[entry] }
            else
                ChangesAt(showsAt)
            end
        end
    end
    local lines = {}
    for _, kind in ipairs(LINE_ORDER) do
        for _, line in ipairs(byKind[kind] or {}) do
            lines[#lines + 1] = line
        end
    end
    return lines, changesAt
end

-- The lines with a sample of every kind that has none, in the same order (Edit Mode, /fst test)
function ns.AddSampleLines(lines)
    local list = {}
    for _, kind in ipairs(LINE_ORDER) do
        local count = #list
        for _, line in ipairs(lines) do
            if line.kind == kind then
                list[#list + 1] = line
            end
        end
        if #list == count then
            list[count + 1] = { id = "sample " .. kind, kind = kind, spellID = ns.REMINDER_SAMPLES[kind].spellID }
        end
    end
    return list
end

-- What a line says; GetName(spellID): a spell's name in the client's language, nil when it does not tell
function ns.DescribeReminder(line, GetName)
    local source = line.entry and { text = line.entry.texts[line.kind], name = line.entry.name }
        or ns.REMINDER_SAMPLES[line.kind]
    return (source.text:gsub("{buff}", function()
        return GetName(line.spellID) or source.name
    end))
end
