local H = require("harness")

-- ForeverSpellTimers' reminders without the client (FRV-857): the registry, how a buff stands while the client shows it
-- and in a fight where it does not, the lines that makes and their order, and the saved settings.

local MIGHT, WISDOM, GREATER_MIGHT, DEVOTION, RETRIBUTION, COMMAND = 19740, 19742, 25782, 465, 7294, 20375
local NO_BLESSING, NO_AURA, NO_SEAL = "You don't have an active Blessing", "You don't have an active Aura",
    "You don't have an active Seal"

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "JimsForeverSettings.lua", "Spells.lua", "Reminders.lua", "Core.lua",
        "SealTexts.lua", "Conditions.lua", "ReminderCore.lua", "SettingsList.lua" }))
end

-- The registry's reminder with this key
local function Entry(ns, key)
    for _, entry in ipairs(ns.REMINDERS) do
        if entry.key == key then return entry end
    end
end

-- An engine with these reminders on, each known by the character
local function NewState(ns, ...)
    local state, entries = ns.NewReminderState(), {}
    for index, key in ipairs({ ... }) do entries[index] = Entry(ns, key) end
    ns.SetReminders(state, entries)
    for _, entry in ipairs(entries) do state.learned[entry] = entry.spells[1].ids[1] end
    return state
end

-- What a buff list says: { spellID, expires, isOwn } each; complete unless said otherwise
local function Buffs(auras, isHidden, readable)
    local list = { auras = {}, isComplete = not isHidden, readable = readable or {} }
    for index, aura in ipairs(auras) do
        list.auras[index] = { spellID = aura[1], expires = aura[2], isOwn = aura[3] }
    end
    return list
end

-- The lines' texts at a time, and when they change; more: other facts
local function Lines(ns, state, now, more)
    local facts = { now = now, warnBefore = 60, inCombat = true, hasEnemy = true, seal = "unknown" }
    for key, value in pairs(more or {}) do facts[key] = value end
    local lines, changesAt = ns.ListReminderLines(state, facts)
    local texts = {}
    for index, line in ipairs(lines) do
        texts[index] = ns.DescribeReminder(line, function(id) return id == MIGHT and "Segen der Macht" or nil end)
    end
    return texts, changesAt
end

H.test("the registry: every reminder complete, keys and spell IDs unique, one buff entry is all a new one needs", function()
    local ns = Load()
    local keys, kinds = {}, {}
    for _, kind in ipairs(ns.REMINDER_KINDS) do
        kinds[kind.key] = true
        H.eq(type(ns.REMINDER_SAMPLES[kind.key].text), "string", kind.key .. ": a sample")
    end
    for _, entry in ipairs(ns.REMINDERS) do
        H.eq(keys[entry.key], nil, "a key of its own")
        keys[entry.key] = true
        for _, field in ipairs({ "class", "name", "note" }) do H.eq(type(entry[field]), "string", entry.key .. "." .. field) end
        H.eq(type(ns.REMINDER_CHECKS[entry.check]), "function", entry.key .. ": its check")
        H.eq(entry.enabled, true, entry.key .. ": on by default")
        for kind in pairs(entry.texts) do H.eq(kinds[kind], true, entry.key .. ": a kind of text") end
        local ids = {}
        for _, spell in ipairs(entry.spells) do
            for _, spellID in ipairs(spell.ids) do
                H.eq(ids[spellID], nil, entry.key .. ": " .. spellID .. " once")
                ids[spellID] = true
            end
        end
    end
    H.same({ #ns.RemindersOfClass("PALADIN"), #ns.RemindersOfClass("HUNTER") }, { 3, 0 }, "per class")
    H.same(Entry(ns, "paladinSeal").spells[1].ids, ns.SpellsOfClass(ns.SPELLS, "PALADIN")[1].spellIDs, "the bars' seals")

    -- a buff reminder for another class, only as an entry
    ns.REMINDERS[#ns.REMINDERS + 1] = { key = "test", class = "HUNTER", name = "Aspect", note = "", check = "buff", own = true,
        spells = { { ids = { 13165 }, duration = 100 } }, texts = { missing = "No Aspect", expiring = "Soon" }, enabled = false }
    local state = NewState(ns, "test")
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.same(Lines(ns, state, 0), { "No Aspect" }, "missing")
    ns.OnReminderCast(state, 13165, nil, 0)
    H.same(Lines(ns, state, 10), {}, "up")
    H.same(Lines(ns, state, 50), { "Soon" }, "running out")
    H.eq(ns.DefaultReminders().show.test, false, "off by default when its entry says so")
end)

H.test("a buff the client shows: there, about to run out, gone; the one that lasts longest decides", function()
    local ns = Load()
    local state = NewState(ns, "paladinBlessing")
    H.same(Lines(ns, state, 0), {}, "never read: unknown, nothing")
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.same(Lines(ns, state, 0), { NO_BLESSING }, "none")
    ns.OnReminderBuffs(state, Buffs({ { MIGHT, 1000, false } }), 1)
    local texts, changesAt = Lines(ns, state, 1)
    H.same(texts, {}, "one of another Paladin")
    H.eq(changesAt, 940, "until a minute before its end")
    H.same(Lines(ns, state, 901, { warnBefore = 100 }), { "Refresh your Segen der Macht before it expires" }, "the setting")
    H.same(Lines(ns, state, 939.9), {}, "61 s")
    texts, changesAt = Lines(ns, state, 940)
    H.same(texts, { "Refresh your Segen der Macht before it expires" }, "60 s, with the client's name for it")
    H.eq(changesAt, 1000, "until its end")
    H.same(Lines(ns, state, 985, { warnBefore = 10 }), {}, "the setting, short")
    ns.OnReminderBuffs(state, Buffs({ { MIGHT, 1000 }, { WISDOM, 3000 } }), 990)
    H.same(Lines(ns, state, 990), {}, "a second one lasts longer")
    ns.OnReminderBuffs(state, Buffs({ { WISDOM }, { MIGHT, 1000 } }), 990)
    H.same(Lines(ns, state, 990), {}, "one without an end lasts longest")
    ns.OnReminderBuffs(state, Buffs({ { WISDOM, 1000 } }), 991)
    H.same(Lines(ns, state, 991), { "Refresh your Blessing before it expires" }, "no name from the client: the reminder's")
    H.same(Lines(ns, state, 1000), { NO_BLESSING }, "its end has passed")
end)

H.test("an Aura counts only as the player's own", function()
    local ns = Load()
    local state = NewState(ns, "paladinAura")
    ns.OnReminderBuffs(state, Buffs({ { DEVOTION, nil, false } }), 0)
    H.same(Lines(ns, state, 0), { NO_AURA }, "another Paladin's")
    ns.OnReminderBuffs(state, Buffs({ { DEVOTION, nil, false }, { RETRIBUTION, nil, true } }), 1)
    H.same(Lines(ns, state, 1), {}, "the own one")
    ns.OnReminderBuffs(state, Buffs({ { DEVOTION } }), 2)
    H.same(Lines(ns, state, 2), {}, "a hidden owner says nothing: as before")
end)

H.test("buffs the client hides: the last look stays, an answer per spell counts where it is one", function()
    local ns = Load()
    local state = NewState(ns, "paladinBlessing", "paladinAura")
    ns.OnReminderBuffs(state, Buffs({}, true), 0)
    H.same(Lines(ns, state, 0), {}, "never read, as after a /reload in a fight")
    ns.OnReminderBuffs(state, Buffs({ { MIGHT, 1000 } }), 1)
    ns.OnReminderBuffs(state, Buffs({}, true), 2)
    H.same(Lines(ns, state, 2), { NO_AURA }, "the Blessing from before the fight stays, so does the missing Aura")
    H.same(Lines(ns, state, 1001), { NO_BLESSING, NO_AURA }, "until its own end")

    ns.OnReminderBuffs(state, Buffs({ { DEVOTION, nil, true } }, true, { [DEVOTION] = true }), 1002)
    H.same(Lines(ns, state, 1002), { NO_BLESSING }, "one buff that is never hidden")
    ns.OnReminderBuffs(state, Buffs({}, true, { [DEVOTION] = true }), 1003)
    H.same(Lines(ns, state, 1003), { NO_BLESSING }, "gone, but it could be another Aura")
    local all = {}
    for _, spell in ipairs(Entry(ns, "paladinAura").spells) do
        for _, spellID in ipairs(spell.ids) do all[spellID] = true end
    end
    ns.OnReminderBuffs(state, Buffs({}, true, all), 1004)
    H.same(Lines(ns, state, 1004), { NO_BLESSING, NO_AURA }, "every Aura can be read and none is there")
end)

H.test("a cast in a fight: on the player, on somebody else, with a hidden target", function()
    local ns = Load()
    local state = NewState(ns, "paladinBlessing", "paladinAura")
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.eq(ns.OnReminderCast(state, 20271, "self", 1), false, "a spell no reminder follows")
    H.eq(ns.OnReminderCast(state, DEVOTION, nil, 1), true, "an Aura")
    H.same(Lines(ns, state, 1), { NO_BLESSING }, "it needs no target")
    ns.OnReminderCast(state, MIGHT, "other", 2)
    H.same(Lines(ns, state, 2), { NO_BLESSING }, "a Blessing on somebody else changes nothing")
    ns.OnReminderCast(state, MIGHT, nil, 3)
    H.same(Lines(ns, state, 3), {}, "a hidden target: unknown")
    ns.OnReminderCast(state, MIGHT, "self", 4)
    local texts, changesAt = Lines(ns, state, 4)
    H.same(texts, {}, "on the player")
    H.eq(changesAt, 4 + 3600 - 60, "it runs for an hour")
    ns.OnReminderCast(state, WISDOM, "self", 100)
    H.same(Lines(ns, state, 3550), {}, "another Blessing took its place")
    H.same(Lines(ns, state, 3650), { "Refresh your Blessing before it expires" }, "with its own end")
    ns.OnReminderCast(state, MIGHT, "other", 3651)
    H.same(Lines(ns, state, 3651), { "Refresh your Blessing before it expires" }, "one for somebody else keeps it")
    ns.OnReminderCast(state, GREATER_MIGHT, "other", 3652)
    H.same(Lines(ns, state, 3652), {}, "a Greater one for somebody else may have landed on the player")
    ns.OnReminderCast(state, GREATER_MIGHT, "self", 3653)
    H.same(Lines(ns, state, 3653), {}, "on the player")
end)

H.test("death takes every buff, a loaded reminder keeps what is known when the settings change", function()
    local ns = Load()
    local state = NewState(ns, "paladinBlessing", "paladinAura")
    ns.OnReminderBuffs(state, Buffs({ { MIGHT, 5000 }, { DEVOTION, nil, true } }), 0)
    H.same(Lines(ns, state, 1), {}, "both up")
    ns.OnReminderDeath(state, 2)
    H.same(Lines(ns, state, 2), { NO_BLESSING, NO_AURA }, "both gone")
    ns.SetReminders(state, { Entry(ns, "paladinAura") })
    H.same(Lines(ns, state, 3), { NO_AURA }, "one switched off")
    ns.SetReminders(state, { Entry(ns, "paladinBlessing"), Entry(ns, "paladinAura") })
    H.same(Lines(ns, state, 4), { NO_AURA }, "on again: unknown until the client shows it")
    state.learned = {}
    H.same(Lines(ns, state, 5), {}, "a character that knows none of the spells")
end)

H.test("the stance bar: the truth for a group with a form there, unless something about it is hidden", function()
    local ns = Load()
    local state = NewState(ns, "paladinBlessing", "paladinAura")
    ns.OnStanceBar(state, {}, 0)
    H.same(Lines(ns, state, 0), {}, "no forms: nothing is known")
    ns.OnStanceBar(state, { { spellID = DEVOTION, isActive = false }, { spellID = RETRIBUTION, isActive = false } }, 1)
    H.same(Lines(ns, state, 1), { NO_AURA }, "none active; it says nothing about Blessings")
    ns.OnStanceBar(state, { { spellID = DEVOTION, isActive = false }, { spellID = RETRIBUTION, isActive = true } }, 2)
    H.same(Lines(ns, state, 2), {}, "one active")
    for _, forms in ipairs({ { { spellID = DEVOTION } }, { { spellID = DEVOTION, isActive = false }, { isActive = true } },
        { { spellID = DEVOTION, isActive = false }, {} }, { { isActive = false } } }) do
        ns.OnStanceBar(state, forms, 3)
        H.same(Lines(ns, state, 3), {}, "hidden: as before")
    end
    ns.OnStanceBar(state, { { spellID = DEVOTION, isActive = false }, { isActive = false } }, 4)
    H.same(Lines(ns, state, 4), { NO_AURA }, "a hidden form that is not active changes nothing about it")
end)

H.test("the Seal: only in a fight with an enemy, after 1.5 s, never beside the Unsealed Wrath text", function()
    local ns = Load()
    local state = NewState(ns, "paladinSeal")
    local gone = { seal = "absent" }
    local texts, changesAt = Lines(ns, state, 10, gone)
    H.same(texts, {}, "gone just now")
    H.eq(changesAt, 11.5, "and in a moment")
    H.same(Lines(ns, state, 11.5, gone), { NO_SEAL }, "for 1.5 s")
    H.same(Lines(ns, state, 12, { seal = "present", sealEnds = 42 }), {}, "cast again")
    H.eq(select(2, Lines(ns, state, 12, { seal = "present", sealEnds = 42 })), 42, "looked at again at its end")
    H.same(Lines(ns, state, 42, gone), {}, "its 1.5 s start over")
    H.same(Lines(ns, state, 50, gone), { NO_SEAL }, "still gone")
    for what, facts in pairs({ ["out of a fight"] = { inCombat = false }, ["without an enemy"] = { hasEnemy = false },
        ["unknown"] = { seal = "unknown" }, ["beside the helper"] = { hasSealHelper = true } }) do
        facts.seal = facts.seal or "absent"
        H.same(Lines(ns, state, 60, facts), {}, what)
        H.same(Lines(ns, state, 90, facts), {}, what .. ", later too")
    end
    -- whatever condition shows the reminders, the Seal's own rule stays
    local settings = ns.DefaultReminders().conditions
    for _, case in ipairs({ { instanceType = "party" }, { instanceType = "pvp" }, { always = true }, { inCombat = true } }) do
        settings.always = case.always or false
        H.eq(ns.FindCondition(settings, case) ~= nil, true, "the reminders show")
        Lines(ns, state, 100, { seal = "absent", inCombat = case.inCombat or false })
        H.same(Lines(ns, state, 110, { seal = "absent", inCombat = case.inCombat or false }),
            case.inCombat and { NO_SEAL } or {}, "in a fight only")
    end
end)

H.test("the seal tracking says how a seal stands: known by a list, a cast or death, unknown before", function()
    local ns = Load()
    local seals = ns.SpellsOfClass(ns.SPELLS, "PALADIN")
    local key = seals[1].key
    local function List(auras, hidden)
        local list = { ids = {}, auras = auras, other = {}, hidden = hidden }
        for _, aura in ipairs(auras) do list.ids[aura.id] = true end
        return list
    end
    local state = ns.NewState()
    ns.SetEntries(state, seals)
    H.eq(ns.GetStatus(state, key, 0), "unknown", "after a login")
    ns.OnAuras(state, List({}, 2), 0)
    H.eq(ns.GetStatus(state, key, 0), "unknown", "hidden buffs")
    ns.OnAuras(state, List({}, 0), 1)
    H.eq(ns.GetStatus(state, key, 1), "absent", "all buffs seen")
    ns.OnAuras(state, List({ { id = 7, spellID = COMMAND, expires = 31, duration = 30 } }, 0), 2)
    H.same({ ns.GetStatus(state, key, 2) }, { "present", 31 }, "up")
    H.eq(ns.GetStatus(state, key, 31), "absent", "ran out in a fight")
    ns.SetEntries(state, seals, { [seals[1]] = true })
    H.eq(ns.GetStatus(state, key, 31), "absent", "still known without its bar")
    ns.SetEntries(state, {})
    ns.SetEntries(state, seals)
    H.eq(ns.GetStatus(state, key, 32), "unknown", "tracked anew")
    ns.OnCast(state, seals[1], COMMAND, 33)
    H.same({ ns.GetStatus(state, key, 34) }, { "present", 63 }, "cast in a fight")
    H.eq(ns.GetStatus(state, key, 63), "absent", "and over")
    ns.SetEntries(state, {})
    ns.SetEntries(state, seals)
    ns.OnDeath(state)
    H.eq(ns.GetStatus(state, key, 64), "absent", "death")
end)

H.test("the lines: missing, then wrong, then expiring, in the registry's order; samples fill the kinds that have none", function()
    local ns = Load()
    local function Say(key, kind)
        ns.REMINDER_CHECKS[key] = function() return kind end
        return { key = key, class = "MAGE", name = key, check = key, spells = { { ids = { 1 } } }, tracks = "none",
            texts = { missing = key .. " missing", wrong = key .. " wrong", expiring = key .. " expiring" } }
    end
    local entries = { Say("a", "expiring"), Say("b", "wrong"), Say("c", "missing"), Say("d", "expiring"), Say("e", "missing"), Say("f") }
    entries[7] = Say("g", "wrong")
    entries[7].texts.wrong = nil
    local state = ns.NewReminderState()
    ns.SetReminders(state, entries)
    for _, entry in ipairs(entries) do state.learned[entry] = 1 end
    H.same(Lines(ns, state, 0), { "c missing", "e missing", "b wrong", "a expiring", "d expiring" }, "the order")

    local function Kinds(lines)
        local kinds = {}
        for index, line in ipairs(ns.AddSampleLines(lines)) do kinds[index] = line.kind .. (line.entry and "" or " sample") end
        return kinds
    end
    H.same(Kinds({}), { "missing sample", "wrong sample", "expiring sample" }, "samples alone")
    H.same(Kinds({ { kind = "wrong", entry = entries[2] } }), { "missing sample", "wrong", "expiring sample" }, "around a real one")
    H.eq(ns.DescribeReminder(ns.AddSampleLines({})[3], function() return "100% %1" end), "Refresh your 100% %1 before it expires",
        "a name with a percent sign")
end)

H.test("saved settings: the defaults, broken ones mended, chosen ones kept, the place both or none", function()
    local ns = Load()
    local fresh = ns.CleanSettings(nil).reminders
    H.same(fresh, ns.DefaultReminders(), "a new install")
    H.same({ fresh.enabled, fresh.warnBefore, fresh.showIcon, fresh.withBars }, { true, 60, true, true }, "the defaults")
    for kind, color in pairs({ missing = { r = 1, g = 0.2, b = 0.2 }, expiring = { r = 1, g = 0.9, b = 0.1 },
        wrong = { r = 1, g = 0.5, b = 0 } }) do
        H.same(fresh[kind], { font = ns.DEFAULT_FONT, size = 15, color = color, effect = "none", repeatMode = "loop",
            repeatCount = 3, speed = "medium" }, kind)
    end
    H.same(ns.CleanSettings({ reminders = "yes" }).reminders, ns.DefaultReminders(), "no table")
    H.same(ns.CleanSettings({ reminders = { enabled = 1, warnBefore = {}, show = 5, conditions = false, missing = { size = "big",
        effect = "dance" } } }).reminders, ns.DefaultReminders(), "broken ones")
    local mine = ns.DefaultReminders()
    mine.enabled, mine.warnBefore, mine.showIcon, mine.withBars = false, 300, false, false
    mine.show.paladinAura, mine.conditions.afterCombat, mine.missing.effect, mine.wrong.size = false, true, "pulse", 30
    mine.x, mine.y = -20, 80
    local copy = ns.CleanSettings({ reminders = mine }).reminders
    H.same({ copy.enabled, copy.warnBefore, copy.showIcon, copy.withBars, copy.show.paladinAura, copy.show.paladinSeal,
        copy.conditions.afterCombat, copy.missing.effect, copy.wrong.size, copy.x, copy.y },
        { false, 300, false, false, false, true, true, "pulse", 30, -20, 80 }, "chosen ones")
    for _, place in ipairs({ { 5 }, { nil, 5 }, { "left", 5 }, { 0 / 0, 5 } }) do
        local cleaned = ns.CleanSettings({ reminders = { x = place[1], y = place[2] } }).reminders
        H.eq(cleaned.x == nil and cleaned.y == nil, true, "half a place is none")
    end
    for _, case in ipairs({ { 1, 10 }, { 10, 10 }, { 600, 600 }, { 9999, 600 }, { "90", 90 }, { "soon", nil } }) do
        H.eq(ns.settings:Check("reminders.warnBefore", case[1]), case[2], "Warn before " .. tostring(case[1]))
    end
end)
