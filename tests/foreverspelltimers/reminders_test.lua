local H = require("harness")

-- ForeverSpellTimers' reminders without the client (FRV-857): the registry, how a buff stands while the client shows it
-- and in a fight where it does not, the lines that makes and their order, and the saved settings; the spec from the talent
-- trees, Righteous Fury by it and the Blessing the player wants (FRV-862); the Hunter's Aspects and Trueshot Aura (FRV-863),
-- the hints from his shots and the signs of melee (FRV-864), his tracking, pet and ammo (FRV-865); what is on the weapons
-- (FRV-983), a buff's charges and the warning time of a short one (FRV-984), a form that should be on in a fight (FRV-985)
-- and prepared items in the bags (FRV-976), these with reminders of these tests alone; the Priest's buffs and Shadowform
-- (FRV-977), Inner Fire and Shadowguard by their charges (FRV-978); the Mage's (FRV-979, FRV-980), the Warlock's
-- (FRV-981, FRV-982), the Rogue's poisons (FRV-988), the Shaman's imbue and shield (FRV-991), the line for
-- a missing totem (FRV-992, how the totems are followed: totems_test.lua), the Warrior's stance and shield (FRV-987) and the
-- Druid's buffs and forms (FRV-990).

local MIGHT, WISDOM, GREATER_MIGHT, DEVOTION, RETRIBUTION, COMMAND = 19740, 19742, 25782, 465, 7294, 20375
local NO_BLESSING, NO_AURA, NO_SEAL = "You don't have an active Blessing", "You don't have an active Aura",
    "You don't have an active Seal"

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "JimsForeverSettings.lua", "Spells.lua", "reminders/", "Core.lua",
        "Totems.lua", "SealTexts.lua", "Conditions.lua", "ReminderCore.lua", "ReminderChecks.lua", "SettingsList.lua", "Spec.lua" }))
end

-- The registry's reminder with this key
local function Entry(ns, key)
    for _, entry in ipairs(ns.REMINDERS) do
        if entry.key == key then return entry end
    end
end

-- The default options with others in place of some
local function Options(ns, more)
    local options = ns.DefaultReminders().options
    for key, value in pairs(more or {}) do options[key] = value end
    return options
end

-- An engine with these reminders on, each known by the character
local function NewState(ns, ...)
    local state, entries = ns.NewReminderState(), {}
    for index, key in ipairs({ ... }) do entries[index] = Entry(ns, key) end
    ns.SetReminders(state, entries, Options(ns))
    for _, entry in ipairs(entries) do
        state.learned[entry] = entry.needs and entry.needs[1] or entry.spells and entry.spells[1].ids[1] or true
    end
    return state
end

-- What a buff list says: { spellID, expires, isOwn, duration, count } each; complete unless said otherwise
local function Buffs(auras, isHidden, readable)
    local list = { auras = {}, isComplete = not isHidden, readable = readable or {} }
    for index, aura in ipairs(auras) do
        list.auras[index] = { spellID = aura[1], expires = aura[2], isOwn = aura[3], duration = aura[4], count = aura[5] }
    end
    return list
end

-- What the tracking of Spells.lua says of whatever is asked for: its status and when that ends
local function Tracked(status, ends)
    return function() return status, ends end
end

-- The lines' texts at a time, and when they change; more: other facts
local function Lines(ns, state, now, more)
    local facts = { now = now, warnBefore = 60, inCombat = true, hasEnemy = true, options = Options(ns),
        GetTracked = Tracked("unknown") }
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
        for _, class in ipairs(ns.TrackedClasses(ns.REMINDERS)) do
            local isUsed = false
            for _, entry in ipairs(ns.RemindersOfClass(class)) do isUsed = isUsed or entry.texts[kind.key] ~= nil end
            H.eq(ns.REMINDER_SAMPLES[class][kind.key] ~= nil, isUsed, class .. " " .. kind.key .. ": a sample for a kind it has")
            H.eq(type(ns.GetSampleLine(class, kind.key).text), "string", class .. " " .. kind.key .. ": its look on the page")
        end
        H.same(ns.GetSampleLine("MONK", kind.key), ns.GetSampleLine("PALADIN", kind.key), "one for the others")
    end
    local options = {}
    local function AddOptions(list)
        for _, option in ipairs(list) do
            H.eq(options[option.key], nil, option.key .. ": once")
            options[option.key] = option
            H.eq(type(option.name) == "string" and type(option.note), "string", option.key .. ": its texts")
        end
    end
    for class, list in pairs(ns.REMINDER_CLASS_OPTIONS) do
        AddOptions(list)
        for _, option in ipairs(list) do
            local isUsed = false
            for _, entry in ipairs(ns.RemindersOfClass(class)) do isUsed = isUsed or ns.UsesReminderOption(entry, option.key) end
            H.eq(isUsed, true, option.key .. ": a reminder goes by it")
        end
    end
    for _, entry in ipairs(ns.REMINDERS) do
        H.eq(keys[entry.key], nil, "a key of its own")
        keys[entry.key] = true
        for _, field in ipairs({ "class", "name", "note" }) do H.eq(type(entry[field]), "string", entry.key .. "." .. field) end
        H.eq(type(ns.REMINDER_CHECKS[entry.check]), "function", entry.key .. ": its check")
        H.eq(type(entry.enabled), "boolean", entry.key .. ": on or off by default")
        for kind in pairs(entry.texts) do H.eq(kinds[kind], true, entry.key .. ": a kind of text") end
        AddOptions(entry.options or {})
        for name, more in pairs(entry.moreTexts or {}) do
            H.eq(type(more.text) == "string" and type(more.spellID or 0), "number", entry.key .. "." .. name)
        end
        H.eq(entry.spells ~= nil or entry.reads ~= nil or entry.totems ~= nil, true, entry.key .. ": what it goes by")
        H.eq((entry.spells or entry.needs or entry.icon) ~= nil, true, entry.key .. ": an icon")
        for _, what in ipairs(entry.reads or {}) do
            H.eq(({ signs = true, tracking = true, pet = true, ammo = true, weapon = true, items = true, soulstone = true,
                shield = true, group = true, spellHits = true })[what], true,
                entry.key .. ": a read")
        end
        if entry.charges then
            H.eq(entry.moreTexts ~= nil and entry.moreTexts.charges ~= nil, entry.charges.option ~= nil,
                entry.key .. ": a text for few charges when it has the option")
            H.eq(type(entry.weapon and 1 or entry.charges.full), "number", entry.key .. ": the charges of a fresh buff")
        end
        for _, key in ipairs(entry.weapon and entry.weapon.families or {}) do
            local isThere = false
            for _, family in ipairs(ns.COATINGS) do isThere = isThere or family.key == key end
            H.eq(isThere, true, entry.key .. ": the family " .. key)
        end
        H.eq((entry.check == "form") == (entry.form ~= nil), true, entry.key .. ": the fields of its check")
        if entry.check == "shield" or entry.form and entry.form.noShield then
            H.same(entry.reads, { "shield" }, entry.key .. ": it goes by the shield")
        end
        H.eq((entry.check == "totems") == (entry.totems ~= nil), true, entry.key .. ": its totems")
        H.eq((entry.check == "reaction") == (entry.reaction ~= nil), true, entry.key .. ": the fields of its check")
        if entry.reaction then
            H.same({ entry.reads, #entry.spells }, { { "spellHits" }, 1 }, entry.key .. ": it goes by the hits, for one spell")
        end
        H.eq((entry.check == "items") == (entry.items ~= nil), true, entry.key .. ": its items")
        H.eq((entry.check == "soulstone") == (entry.soulstone ~= nil), true, entry.key .. ": its Soulstones")
        if entry.needsTalent then
            local isAsked = false
            for _, spellID in ipairs(ns.REMINDER_TALENTS[entry.class]) do isAsked = isAsked or spellID == entry.needsTalent end
            H.eq(isAsked, true, entry.key .. ": its talent is read")
        end
        if entry.bestOnly then
            H.same({ #entry.spells, type(entry.itemName) }, { #entry.items, "string" }, entry.key .. ": a spell for each item")
        end
        H.eq((entry.check == "tracked" or entry.check == "seal") == (entry.tracks ~= nil), true, entry.key .. ": what it tracks")
        if entry.sign then
            H.eq(type(ns.FIGHT_SIGNS[entry.sign]) == "function" and entry.reads[1], "signs", entry.key .. ": its sign")
        end
        local ids = {}
        for _, spell in ipairs(entry.spells or {}) do
            for _, spellID in ipairs(spell.ids) do
                H.eq(ids[spellID], nil, entry.key .. ": " .. spellID .. " once")
                ids[spellID] = true
            end
        end
        for _, spellID in ipairs(entry.replacedBy or {}) do
            H.eq(ids[spellID], nil, entry.key .. ": " .. spellID .. " counts for nothing itself")
        end
    end
    for _, entry in ipairs(ns.REMINDERS) do
        local expected = entry.expected or {}
        local needsOption, switchTo = entry.needsOption or {}, entry.switchTo or {}
        local charges, wants = entry.charges or {}, entry.weapon and entry.weapon.wants or {}
        for _, key in pairs({ a = entry.choice and entry.choice.option, b = entry.combatDelay, c = expected.option,
            d = expected.offOption, e = needsOption.option, f = switchTo.option, g = entry.petOption, h = entry.contentOption,
            i = entry.limitOption, j = charges.option, k = charges.hits and charges.hits.option, l = wants.main, m = wants.off,
            n = entry.form and entry.form.delay, o = entry.low, p = entry.demonOption,
            q = entry.onlyWith and entry.onlyWith.unless, r = entry.reaction }) do
            H.eq(options[key] ~= nil, true, entry.key .. ": the option " .. key)
        end
        if entry.onlyWith then
            local isKnown = false
            for _, spell in ipairs(entry.spells) do
                for _, spellID in ipairs(spell.ids) do isKnown = isKnown or spellID == entry.onlyWith.spellID end
            end
            H.eq(isKnown, true, entry.key .. ": whether that spell is learned is read")
        end
        H.eq(entry.yieldsTo == nil or keys[entry.yieldsTo], true, entry.key .. ": the one it yields to")
        if needsOption.option then
            H.eq(ns.WhyReminderUnused(entry, { [needsOption.option] = needsOption.value }), nil, entry.key .. ": counts")
            H.eq(ns.WhyReminderUnused(entry, {}):find("^Needs \"Fighting style\" on %a+%.$"), 1, entry.key .. ": why not")
        end
        for _, spell in ipairs(entry.choice and entry.spells or {}) do
            H.eq(type(spell.choice), "string", entry.key .. ": which choice picks each spell")
        end
    end
    H.same({ #ns.RemindersOfClass("PALADIN"), #ns.RemindersOfClass("HUNTER"), #ns.RemindersOfClass("PRIEST"),
        #ns.RemindersOfClass("MAGE"), #ns.RemindersOfClass("WARLOCK"), #ns.RemindersOfClass("ROGUE"),
        #ns.RemindersOfClass("SHAMAN"), #ns.RemindersOfClass("WARRIOR"), #ns.RemindersOfClass("DRUID") },
        { 4, 12, 8, 4, 9, 1, 3, 4, 4 }, "per class")
    local isOff = {}
    for _, entry in ipairs(ns.REMINDERS) do isOff[#isOff + 1] = not entry.enabled and entry.key or nil end
    H.same(isOff, { "priestShadowProtection", "priestShadowguard", "priestTouchOfWeakness" }, "off by default")
    H.same(Entry(ns, "paladinSeal").spells[1].ids, ns.SpellsOfClass(ns.SPELLS, "PALADIN")[1].spellIDs, "the bars' seals")

    -- a buff reminder for another class, only as an entry
    ns.REMINDERS[#ns.REMINDERS + 1] = { key = "test", class = "ROGUE", name = "Aspect", note = "", check = "buff", own = true,
        spells = { { ids = { 13165 }, duration = 100 } }, texts = { missing = "No Aspect", expiring = "Soon" }, enabled = false }
    local state = NewState(ns, "test")
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.same(Lines(ns, state, 0), { "No Aspect" }, "missing")
    ns.OnReminderCast(state, 13165, nil, 0)
    H.same(Lines(ns, state, 10), {}, "up")
    H.same(Lines(ns, state, 89.9), {}, "a buff of 100 s: up until a tenth of it is left")
    H.same(Lines(ns, state, 90), { "Soon" }, "running out")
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
    ns.SetReminders(state, { Entry(ns, "paladinAura") }, Options(ns))
    H.same(Lines(ns, state, 3), { NO_AURA }, "one switched off")
    ns.SetReminders(state, { Entry(ns, "paladinBlessing"), Entry(ns, "paladinAura") }, Options(ns))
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
    ns.OnReminderCast(state, 19746, nil, 5)
    ns.OnStanceBar(state, { { spellID = DEVOTION, isActive = false } }, 6)
    H.same(Lines(ns, state, 6), {}, "an Aura that has no form there: the bar cannot say that it is gone")
    ns.OnReminderCast(state, 10290, nil, 7)
    ns.OnStanceBar(state, { { spellID = DEVOTION, isActive = false } }, 8)
    H.same(Lines(ns, state, 8), { NO_AURA }, "one that has, by another rank")
end)

--------------------------------------------------------------------------------
-- The spec, Righteous Fury and the Blessing the player wants (FRV-862)
--------------------------------------------------------------------------------

local HOLY, PROTECTION, RETRIBUTION_TREE = 594, 267, 184

H.test("the spec: the tree with the most points, none for a tie, no points or a tree that is not known (FRV-862)", function()
    local ns = Load()
    -- the points of Holy, Protection and Retribution; false: no such tree
    local function Spec(holy, protection, retribution, class)
        local trees = {}
        for index, skillLine in ipairs({ HOLY, PROTECTION, RETRIBUTION_TREE }) do
            local points = ({ holy, protection, retribution })[index]
            if points ~= false then trees[#trees + 1] = { skillLine = skillLine, points = points } end
        end
        return ns.FindSpec(class or "PALADIN", trees)
    end
    H.eq(Spec(5, 31, 15), PROTECTION, "Protection")
    H.eq(Spec(31, 5, 15), HOLY, "Holy")
    H.eq(Spec(0, 0, 1), RETRIBUTION_TREE, "one point")
    H.eq(Spec(20, 20, 11), nil, "a tie for the lead")
    H.eq(Spec(0, 25, 25), nil, "another one")
    H.eq(Spec(17, 17, 17), nil, "three alike")
    H.eq(Spec(10, 31, 10), PROTECTION, "a tie behind the lead")
    H.eq(Spec(0, 0, 0), nil, "no points")
    H.eq(Spec(5, 31, false), nil, "a missing tree")
    H.eq(Spec(5, 31, nil), nil, "a tree whose points are not known")
    H.eq(ns.FindSpec("PALADIN", {}), nil, "a read that failed")
    H.eq(Spec(5, 31, 15, "MAGE"), nil, "a class whose trees are not known")
    H.eq(ns.FindSpec("HUNTER", { { skillLine = 50, points = 3 }, { skillLine = 163, points = 30 }, { skillLine = 51, points = 18 } }),
        163, "a Hunter's Marksmanship")
end)

local FURY = 25780
local NO_FURY, FURY_ENDS, FURY_OFF = "You don't have an active Righteous Fury",
    "Refresh your Righteous Fury before it expires", "Turn off Righteous Fury"

H.test("Righteous Fury: each mode and spec against present, absent, about to run out and unknown (FRV-862)", function()
    local ns = Load()
    -- what the line says with these options and this spec for: unknown, absent, present, 60 s left
    local function Cases(options, spec, more)
        local result = {}
        for index, buffs in ipairs({ false, {}, { { FURY, 1000, true } }, { { FURY, 160, true } } }) do
            local state = NewState(ns, "paladinRighteousFury")
            if buffs then ns.OnReminderBuffs(state, Buffs(buffs), 100) end
            local facts = { options = Options(ns, options), spec = spec }
            for key, value in pairs(more or {}) do facts[key] = value end
            result[index] = Lines(ns, state, 100, facts)[1] or ""
        end
        return result
    end
    local WANTED, UNWANTED, NOTHING = { "", NO_FURY, "", FURY_ENDS }, { "", "", FURY_OFF, FURY_OFF }, { "", "", "", "" }
    local ALWAYS, NEVER = { paladinRighteousFury = "always" }, { paladinRighteousFury = "never",
        paladinRighteousFuryOffWhen = "always" }
    H.same(Cases(nil, PROTECTION), WANTED, "By talents, Protection")
    H.same(Cases({ paladinRighteousFuryOffWhen = "always" }, HOLY), UNWANTED, "Holy")
    H.same(Cases({ paladinRighteousFuryOffWhen = "always" }, RETRIBUTION_TREE), UNWANTED, "Retribution")
    H.same(Cases(nil, nil), NOTHING, "no spec")
    for _, spec in ipairs({ PROTECTION, HOLY, false }) do
        H.same(Cases(ALWAYS, spec or nil), WANTED, "Always, whatever the talents are")
        H.same(Cases(NEVER, spec or nil), UNWANTED, "Never, too")
    end
    local grouped = { paladinRighteousFuryOffWhen = "group" }
    H.same(Cases(grouped, HOLY), NOTHING, "In any group, alone")
    H.same(Cases(grouped, HOLY, { isGrouped = true }), UNWANTED, "in a group")
    H.same(Cases(grouped, PROTECTION), WANTED, "it is only about turning it off")

    local state = NewState(ns, "paladinRighteousFury")
    ns.OnReminderCast(state, FURY, nil, 100)
    local texts, changesAt = Lines(ns, state, 100, { spec = PROTECTION })
    H.same(texts, {}, "cast in a fight")
    H.eq(changesAt, 100 + 1800 - 60, "it runs for half an hour")
    local always = Options(ns, { paladinRighteousFuryOffWhen = "always" })
    texts, changesAt = Lines(ns, state, 100, { spec = HOLY, options = always })
    H.same(texts, { FURY_OFF }, "the wrong one")
    H.eq(changesAt, 1900, "until it ends")
    H.same(Lines(ns, state, 1900, { spec = HOLY, options = always }), {}, "by itself")
    state.learned = {}
    H.same(Lines(ns, state, 1901, { spec = PROTECTION }), {}, "a Paladin who has not learned it")
end)

-- A group in the form ns.HasOtherTank takes: the player's role, then { role, class, isOffline } of each other
local function GroupOf(role, ...)
    local group = { player = { role = role, class = "PALADIN", isOnline = true }, others = {} }
    for index, member in ipairs({ ... }) do
        group.others[index] = { role = member[1], class = member[2], isOnline = not member[3] }
    end
    return group
end

H.test("Righteous Fury: who tells to turn it off, for each choice, alone and in every kind of group (FRV-1240)", function()
    local ns = Load()
    local TANK, MAGE, WARRIOR = { "TANK", "WARRIOR" }, { "DAMAGER", "MAGE" }, { "NONE", "WARRIOR" }
    -- each case: the group (nil: alone), the instance, then the line for "tank", "group" and "always"
    local cases = {
        { nil, "none", false, false, true, "alone" },
        { GroupOf("NONE", MAGE), "none", false, true, true, "with a Mage" },
        { GroupOf("NONE", { "NONE", "MAGE" }), "none", false, true, true, "with a Mage without a role" },
        { GroupOf("DAMAGER", MAGE, TANK), "none", true, true, true, "with a tank" },
        { GroupOf("DAMAGER", { "TANK", "MAGE" }), "none", true, true, true, "the role counts, not the class" },
        { GroupOf("DAMAGER", { "TANK", "WARRIOR", true }), "none", false, true, true, "a tank who is offline" },
        { GroupOf("NONE", WARRIOR), "none", false, true, true, "a Warrior without a role outside" },
        { GroupOf("NONE", WARRIOR), "party", true, true, true, "in a dungeon" },
        { GroupOf("NONE", WARRIOR), "raid", true, true, true, "in a raid" },
        { GroupOf("NONE", { "NONE", "DRUID" }), "party", true, true, true, "a Druid there" },
        { GroupOf("NONE", { "NONE", "PALADIN" }), "party", true, true, true, "a Paladin there" },
        { GroupOf("NONE", { "NONE", "WARRIOR", true }), "party", false, true, true, "a Warrior who is offline" },
        { GroupOf("NONE", { "NONE", "MAGE" }, { "NONE", "PRIEST" }), "party", false, true, true, "only Mages and Priests" },
        { GroupOf("NONE", { "DAMAGER", "WARRIOR" }), "party", false, true, true, "a Warrior who deals damage" },
        { GroupOf("NONE", { nil, "WARRIOR" }), "party", false, true, true, "a role that is not known" },
        { GroupOf("TANK", MAGE), "party", false, false, false, "the player tanks" },
        { GroupOf("TANK", TANK), "raid", false, false, false, "the player tanks beside another tank" },
        { GroupOf("NONE", TANK), "pvp", false, true, true, "a battleground's team" },
        { GroupOf("NONE", TANK), "arena", false, true, true, "another kind of battleground" }
    }
    for _, spec in ipairs({ HOLY, RETRIBUTION_TREE }) do
        for _, mode in ipairs({ "talents", "never" }) do
            for _, case in ipairs(cases) do
                for index, when in ipairs({ "tank", "group", "always" }) do
                    local state = NewState(ns, "paladinRighteousFury")
                    ns.OnReminderBuffs(state, Buffs({ { FURY, 1000, true } }), 100)
                    H.same(Lines(ns, state, 100, { spec = spec, group = case[1], isGrouped = case[1] ~= nil,
                        instanceType = case[2], options = Options(ns, { paladinRighteousFury = mode,
                        paladinRighteousFuryOffWhen = when }) }), case[2 + index] and { FURY_OFF } or {},
                        spec .. ", " .. mode .. ", " .. when .. ": " .. case[6])
                end
            end
        end
    end
    local state = NewState(ns, "paladinRighteousFury")
    ns.OnReminderBuffs(state, Buffs({ { FURY, 1000, true } }), 100)
    H.same(Lines(ns, state, 100, { spec = HOLY, isGrouped = true }), {}, "a group nobody has read yet")
    ns.OnReminderBuffs(state, Buffs({}), 100)
    H.same(Lines(ns, state, 100, { spec = PROTECTION, isGrouped = true, group = GroupOf("TANK", TANK) }), { NO_FURY },
        "a Protection Paladin is told that it is missing, whoever tanks")
end)

H.test("a buff the player turns off: a known one is off at once, an unsure click only ends the line to turn one off (FRV-1240)",
    function()
        local ns = Load()
        local always = Options(ns, { paladinRighteousFuryOffWhen = "always" })
        local function Is(wanted) return function(spellID) return spellID == wanted end end
        -- the lines of a Paladin with this spec whose Righteous Fury and Blessing were seen before the fight
        local function New(spec)
            local state = NewState(ns, "paladinRighteousFury", "paladinBlessing")
            ns.OnReminderBuffs(state, Buffs({ { FURY, 1000, true }, { MIGHT, 2000, true } }), 100)
            return state, function(now) return Lines(ns, state, now, { spec = spec, options = always }) end
        end
        local state, Now = New(HOLY)
        H.same(Now(100), { FURY_OFF }, "it is on")
        H.eq(ns.OnReminderCancel(state, Is(1), 101), false, "a buff nobody follows")
        H.same(Now(101), { FURY_OFF }, "changes nothing")
        H.eq(ns.OnReminderCancel(state, Is(FURY), 102), true, "turned off")
        H.same(Now(102), {}, "the line goes")
        ns.OnReminderBuffs(state, Buffs({}, true), 110)
        H.same(Now(110), {}, "and stays away while the client hides the buffs")
        H.eq(ns.OnReminderCancel(state, Is(FURY), 111), false, "it is off already")
        ns.OnReminderCast(state, FURY, nil, 120)
        H.same(Now(120), { FURY_OFF }, "cast again")

        H.eq(ns.OnReminderUnsureCancel(state, { spec = HOLY, options = always }, 121), true, "some buff was right-clicked")
        H.same(Now(121), {}, "the line goes, the Blessing is not missed")
        H.eq(ns.OnReminderUnsureCancel(state, { spec = HOLY, options = always }, 122), false, "nothing is left to forget")
        ns.OnReminderBuffs(state, Buffs({ { FURY, 1000, true }, { MIGHT, 2000, true } }), 130)
        H.same(Now(130), { FURY_OFF }, "it was another buff: right again once the buffs can be read")

        state, Now = New(PROTECTION)
        H.eq(ns.OnReminderUnsureCancel(state, { spec = PROTECTION, options = always }, 101), false, "Protection wants it")
        H.same(Now(941), { FURY_ENDS }, "so it counts as up until its end")
        ns.OnReminderCancel(state, Is(FURY), 942)
        H.same(Now(942), { NO_FURY }, "turned off for sure it is missing")
        ns.OnReminderCancel(state, Is(MIGHT), 943)
        H.eq(#Now(943), 2, "and so is a Blessing")

        state = NewState(ns, "paladinBlessing")
        ns.OnReminderBuffs(state, Buffs({ { MIGHT, 2000, false }, { WISDOM, 1500, true } }), 100)
        ns.OnReminderCancel(state, Is(WISDOM), 101)
        H.same(Lines(ns, state, 101), {}, "another Paladin's Blessing still stands")
        ns.OnReminderCancel(state, Is(MIGHT), 102)
        H.eq(#Lines(ns, state, 102), 1, "until it is turned off as well")
    end)

H.test("Only in a group of older versions becomes the choice of when to turn Righteous Fury off (FRV-1240)", function()
    local ns = Load()
    local function Old(value) return { reminders = { options = { paladinRighteousFuryInGroup = value } } } end
    for _, case in ipairs({ { true, "group" }, { false, "tank" }, { nil, "tank" }, { "yes", "tank" } }) do
        local options = ns.CleanSettings(Old(case[1])).reminders.options
        H.eq(options.paladinRighteousFuryOffWhen, case[2], "saved as " .. tostring(case[1]))
        H.eq(options.paladinRighteousFuryInGroup, nil, "the old one is gone")
    end
    local both = Old(true)
    both.reminders.options.paladinRighteousFuryOffWhen = "always"
    H.eq(ns.CleanSettings(both).reminders.options.paladinRighteousFuryOffWhen, "always", "one chosen since then stays")
    local saved = Old(true)
    saved.characters = { ["Off - Realm"] = Old(false), ["On - Realm"] = Old(true), ["Broken - Realm"] = 5 }
    local cleaned = ns.CleanSettings(saved)
    H.eq(cleaned.reminders.options.paladinRighteousFuryOffWhen, "group", "All characters")
    H.eq(cleaned.characters["Off - Realm"].reminders.options.paladinRighteousFuryOffWhen, "tank",
        "a character's own set keeps its own, not that of All characters")
    H.eq(cleaned.characters["On - Realm"].reminders.options.paladinRighteousFuryOffWhen, "group", "another one's")
    H.eq(cleaned.characters["Off - Realm"].reminders.options.paladinRighteousFuryInGroup, nil, "the old one is gone there")
end)

H.test("Blessing I want: only that one and its Greater form count, Any as before (FRV-862)", function()
    local ns = Load()
    local KINGS = 20217
    local NAMED = { [MIGHT] = "Blessing of Might", [GREATER_MIGHT] = "Greater Blessing of Might",
        [WISDOM] = "Blessing of Wisdom", [KINGS] = "Blessing of Kings" }
    local function Say(state, now)
        local line = ns.ListReminderLines(state, { now = now, warnBefore = 60, options = Options(ns) })[1]
        return line and ns.DescribeReminder(line, function(id) return NAMED[id] end) or "", line and line.spellID
    end
    -- the state of a Paladin who wants one Blessing and had these buffs before the fight
    local function Want(wanted, buffs)
        local state = NewState(ns, "paladinBlessing")
        ns.SetReminders(state, state.entries, Options(ns, { paladinBlessing = wanted }))
        ns.OnReminderBuffs(state, Buffs(buffs), 0)
        return state
    end
    H.same({ Say(Want("might", {}), 0) }, { "You don't have an active Blessing of Might", MIGHT }, "none, with its name and icon")
    H.same({ Say(Want("kings", { { MIGHT, 3000, true } }), 0) }, { "You don't have an active Blessing of Kings", KINGS }, "another one is up")
    H.eq(Say(Want("any", { { MIGHT, 3000, true } }), 0), "", "Any: every one counts")
    H.eq(Say(Want("any", {}), 0), NO_BLESSING, "Any, none")
    H.eq(Say(Want("might", { { MIGHT, 3000, false } }), 0), "", "from another Paladin")
    H.eq(Say(Want("might", { { GREATER_MIGHT, 3000, true } }), 0), "", "its Greater form")
    H.eq(Say(Want("might", { { MIGHT, 50, true }, { WISDOM, 3000, false } }), 0), "Refresh your Blessing of Might before it expires",
        "the one that lasts longer does not count")
    H.eq(Say(Want("might", { { GREATER_MIGHT, 50, true } }), 60), "You don't have an active Blessing of Might", "gone: the plain one's name")

    -- in a fight: what the player casts himself
    local state = Want("might", { { MIGHT, 3000, true } })
    ns.OnReminderCast(state, WISDOM, "other", 1)
    H.eq(Say(state, 1), "", "Wisdom for somebody else")
    ns.OnReminderCast(state, WISDOM, "self", 2)
    H.eq(Say(state, 2), "You don't have an active Blessing of Might", "it takes the place of the own one")
    ns.OnReminderCast(state, GREATER_MIGHT, "self", 3)
    H.eq(Say(state, 3), "", "cast again")
    ns.OnReminderCast(state, WISDOM, nil, 4)
    H.eq(Say(state, 4), "", "a hidden target: unknown")
    H.eq(state.groups[Entry(ns, "paladinBlessing")].status, "unknown", "and not present")
    state = Want("might", { { MIGHT, 3000, false } })
    ns.OnReminderCast(state, WISDOM, "self", 1)
    H.eq(state.groups[Entry(ns, "paladinBlessing")].status, "present", "somebody else's stays next to the own one")
    state = Want("might", {})
    ns.OnReminderCast(state, WISDOM, "self", 1)
    H.eq(Say(state, 1), "You don't have an active Blessing of Might", "missing before, missing after")
    ns.OnReminderBuffs(state, Buffs({}, true, { [MIGHT] = true }), 2)
    H.eq(Say(state, 2), "You don't have an active Blessing of Might", "hidden buffs change nothing")

    -- the choice changes in a fight
    state = Want("any", { { MIGHT, 3000, true } })
    ns.SetReminders(state, state.entries, Options(ns, { paladinBlessing = "might" }))
    H.eq(state.groups[Entry(ns, "paladinBlessing")].status, "present", "to the one that is up")
    ns.SetReminders(state, state.entries, Options(ns, { paladinBlessing = "kings" }))
    H.eq(Say(state, 1), "", "to another one: not known until the client shows the buffs")
    state = Want("any", {})
    ns.SetReminders(state, state.entries, Options(ns, { paladinBlessing = "kings" }))
    H.eq(Say(state, 1), "You don't have an active Blessing of Kings", "with none at all up it is known")
    ns.SetReminders(state, state.entries, Options(ns))
    H.eq(Say(state, 1), "", "back to Any: another one could be up")
end)

H.test("Blessing of Freedom or Protection on himself in a fight takes the place of his own Blessing (FRV-1111)", function()
    local ns = Load()
    local FREEDOM, PROTECTION_3 = 1044, 10278
    -- the Blessings read before a fight in which the client hides them; second return: the line at a time
    local function Fight(wanted, buffs)
        local state = NewState(ns, "paladinBlessing")
        local options = { paladinBlessing = wanted }
        ns.SetReminders(state, state.entries, Options(ns, options))
        ns.ReadLearned(state, function() return true end)
        ns.OnReminderBuffs(state, Buffs(buffs), 0)
        ns.OnReminderBuffs(state, Buffs({}, true), 1)
        return state, function(now)
            return Lines(ns, state, now, { options = Options(ns, options) })[1] or ""
        end
    end
    for _, spellID in ipairs({ FREEDOM, 1022, 5599, PROTECTION_3 }) do
        local state, Say = Fight("might", { { MIGHT, 3000, true } })
        H.eq(Say(1), "", "his own Might")
        H.eq(ns.OnReminderCast(state, spellID, "other", 2), true, "followed")
        H.eq(Say(2), "", "on somebody else it changes nothing")
        ns.OnReminderCast(state, spellID, "self", 3)
        H.eq(Say(3), "You don't have an active Segen der Macht", spellID .. " on himself, Might wanted: at once")
        state, Say = Fight("any", { { MIGHT, 3000, true } })
        ns.OnReminderCast(state, spellID, "self", 3)
        H.eq(Say(3), NO_BLESSING, spellID .. " on himself, any wanted: at once")
        ns.OnReminderCast(state, WISDOM, "self", 14)
        H.eq(Say(14), "", "a new one")
    end

    local state, Say = Fight("any", { { MIGHT, 3000, false } })
    ns.OnReminderCast(state, FREEDOM, "self", 2)
    H.eq(Say(2), "", "somebody else's Might stays")
    H.eq(state.groups[Entry(ns, "paladinBlessing")].status, "present", "and is known to")
    state, Say = Fight("any", { { MIGHT, 3000, true } })
    ns.OnReminderCast(state, FREEDOM, nil, 2)
    H.eq(Say(2), "", "a hidden target")
    H.eq(state.groups[Entry(ns, "paladinBlessing")].status, "unknown", "the own one is unknown then")
    state, Say = Fight("any", {})
    ns.OnReminderCast(state, FREEDOM, "self", 2)
    H.eq(Say(2), NO_BLESSING, "none before, none after")

    -- his own one beside another Paladin's
    state, Say = Fight("any", { { MIGHT, 3000, true }, { WISDOM, 1000, false } })
    ns.OnReminderCast(state, PROTECTION_3, "self", 2)
    H.same({ Say(2), Say(950), Say(1000) }, { "", "Refresh your Blessing before it expires", NO_BLESSING }, "the other one stays")
    state, Say = Fight("any", { { MIGHT, 3000, true }, { WISDOM, 1000, false } })
    ns.OnReminderCast(state, PROTECTION_3, "self", 1000)
    H.eq(Say(1000), NO_BLESSING, "the other one is over too")
    state, Say = Fight("any", { { MIGHT, 3000, true }, { WISDOM, 1000, false } })
    ns.OnReminderDeath(state, 2)
    ns.OnReminderCast(state, MIGHT, "self", 3)
    ns.OnReminderCast(state, FREEDOM, "self", 4)
    H.eq(Say(4), NO_BLESSING, "death took the other one")
    ns.OnReminderBuffs(state, Buffs({ { FREEDOM, 14, true } }), 5)
    H.eq(Say(5), NO_BLESSING, "a buff the client shows, but none that counts")
end)

--------------------------------------------------------------------------------
-- The Hunter's reminders (FRV-863)
--------------------------------------------------------------------------------

local HAWK, CHEETAH, PACK, WILD, TRUESHOT = 13165, 5118, 13159, 20043, 19506
local NO_ASPECT, NO_TRUESHOT, TRUESHOT_ENDS = "You don't have an active Aspect", "You don't have an active Trueshot Aura",
    "Refresh your Trueshot Aura before it expires"

H.test("an Aspect counts only as the Hunter's own, and one takes the place of another in a fight (FRV-863)", function()
    local ns = Load()
    local state = NewState(ns, "hunterAspect")
    H.same(Lines(ns, state, 0), {}, "never read: unknown")
    ns.OnReminderBuffs(state, Buffs({ { PACK, nil, false }, { WILD, nil, false } }), 0)
    H.same(Lines(ns, state, 0), { NO_ASPECT }, "another Hunter's Pack and Wild")
    for _, spell in ipairs(Entry(ns, "hunterAspect").spells) do
        for _, spellID in ipairs(spell.ids) do
            ns.OnReminderDeath(state, 1)
            H.same(Lines(ns, state, 1), { NO_ASPECT }, "dead")
            ns.OnReminderCast(state, spellID, nil, 2)
            local texts, changesAt = Lines(ns, state, 99999)
            H.same(texts, {}, spellID .. " cast in a fight")
            H.eq(changesAt, nil, "without an end")
        end
    end
    ns.OnReminderBuffs(state, Buffs({ { PACK, nil, true } }), 3)
    H.same(Lines(ns, state, 3), {}, "his own Pack")
end)

H.test("Cheetah or Pack in a fight: after the delay, until he switches or the fight ends (FRV-863)", function()
    local ns = Load()
    local state = NewState(ns, "hunterTravelAspect")
    local function Say(now, startedAt, delay)
        return Lines(ns, state, now, { combatStartedAt = startedAt, inCombat = startedAt ~= nil,
            options = Options(ns, { hunterCombatDelay = delay }) })
    end
    H.same(Say(50, 10), {}, "unknown says nothing")
    for _, spellID in ipairs({ CHEETAH, PACK }) do
        ns.OnReminderBuffs(state, Buffs({ { spellID, nil, true } }), 0)
        local texts, changesAt = Say(100, nil)
        H.same({ #texts, changesAt }, { 0 }, spellID .. ": out of a fight never")
        texts, changesAt = Say(100, 100)
        H.same({ #texts, changesAt }, { 0, 103 }, "a fight begins")
        H.same(Say(102.9, 100), {}, "2.9 s")
        H.same(Say(103, 100), { "Switch to Cheetah or Pack in a fight" }, "3 s; the name of the Aspect is the client's")
        H.same(Say(103, 100, 5), {}, "a longer delay")
        H.same(Say(105, 100, 5), { "Switch to Cheetah or Pack in a fight" }, "5 s")
        local line = ns.ListReminderLines(state, { now = 110, options = Options(ns), combatStartedAt = 100 })[1]
        H.same({ line.kind, line.spellID, ns.DescribeReminder(line, function(id) return id == HAWK and "Aspect of the Hawk" end) },
            { "wrong", HAWK, "Switch to Aspect of the Hawk" }, "orange, with the Hawk's name and icon")
        H.same(Say(111, nil), {}, "the fight is over")
        ns.OnReminderCast(state, HAWK, nil, 112)
        H.same(Say(112, 100), {}, "he switched")
        ns.OnReminderCast(state, spellID, nil, 113)
        H.eq(#Say(113, 100), 1, "and back, late in the fight")
        ns.OnReminderDeath(state, 114)
        H.same(Say(114, 100), {}, "death takes it")
    end
    ns.OnReminderBuffs(state, Buffs({ { PACK, nil, false } }), 200)
    H.same(Say(300, 200), {}, "another Hunter's Pack is not his to switch")
end)

H.test("Trueshot Aura: anybody's counts, only for a Hunter who knows it (FRV-863)", function()
    local ns = Load()
    local state = NewState(ns, "hunterTrueshotAura")
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.same(Lines(ns, state, 0), { NO_TRUESHOT }, "none")
    ns.OnReminderBuffs(state, Buffs({ { 20906, 1000, false } }), 1)
    H.same(Lines(ns, state, 1), {}, "another Hunter's")
    H.same(Lines(ns, state, 940), { TRUESHOT_ENDS }, "60 s left")
    ns.OnReminderCast(state, TRUESHOT, nil, 950)
    local texts, changesAt = Lines(ns, state, 950)
    H.same(texts, {}, "his own, cast in a fight")
    H.eq(changesAt, 950 + 1800 - 60, "for half an hour")
    state.learned = {}
    H.same(Lines(ns, state, 5000), {}, "a Hunter without the talent")
end)

H.test("the Seal: only in a fight with an enemy, after 1.5 s, never beside the Unsealed Wrath text", function()
    local ns = Load()
    local state = NewState(ns, "paladinSeal")
    local gone, up = { GetTracked = Tracked("absent") }, { GetTracked = Tracked("present", 42) }
    local texts, changesAt = Lines(ns, state, 10, gone)
    H.same(texts, {}, "gone just now")
    H.eq(changesAt, 11.5, "and in a moment")
    H.same(Lines(ns, state, 11.5, gone), { NO_SEAL }, "for 1.5 s")
    H.same(Lines(ns, state, 12, up), {}, "cast again")
    H.eq(select(2, Lines(ns, state, 12, up)), 42, "looked at again at its end")
    H.same(Lines(ns, state, 42, gone), {}, "its 1.5 s start over")
    H.same(Lines(ns, state, 50, gone), { NO_SEAL }, "still gone")
    for what, facts in pairs({ ["out of a fight"] = { inCombat = false }, ["without an enemy"] = { hasEnemy = false },
        ["unknown"] = { GetTracked = Tracked("unknown") }, ["beside the helper"] = { hasSealHelper = true } }) do
        facts.GetTracked = facts.GetTracked or Tracked("absent")
        H.same(Lines(ns, state, 60, facts), {}, what)
        H.same(Lines(ns, state, 90, facts), {}, what .. ", later too")
    end
    -- whatever condition shows the reminders, the Seal's own rule stays
    local settings = ns.DefaultReminders().conditions
    for _, case in ipairs({ { instanceType = "party" }, { instanceType = "pvp" }, { always = true }, { inCombat = true } }) do
        settings.always = case.always or false
        H.eq(ns.FindCondition(settings, case) ~= nil, true, "the reminders show")
        Lines(ns, state, 100, { GetTracked = Tracked("absent"), inCombat = case.inCombat or false })
        H.same(Lines(ns, state, 110, { GetTracked = Tracked("absent"), inCombat = case.inCombat or false }),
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
    ns.SetReminders(state, entries, Options(ns))
    for _, entry in ipairs(entries) do state.learned[entry] = 1 end
    H.same(Lines(ns, state, 0), { "c missing", "e missing", "b wrong", "a expiring", "d expiring" }, "the order")

    local function Kinds(lines)
        local kinds = {}
        for index, line in ipairs(ns.AddSampleLines(lines, "PALADIN")) do kinds[index] = line.kind .. (line.entry and "" or " sample") end
        return kinds
    end
    H.same(Kinds({}), { "missing sample", "wrong sample", "expiring sample" }, "samples alone")
    H.same(Kinds({ { kind = "wrong", entry = entries[2] } }), { "missing sample", "wrong", "expiring sample" }, "around a real one")
    H.eq(ns.DescribeReminder(ns.AddSampleLines({}, "HUNTER")[3], function() return "100% %1" end), "Refresh your 100% %1 before it expires",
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
    mine.options.paladinBlessing, mine.options.paladinRighteousFuryOffWhen, mine.options.hunterCombatDelay = "kings", "always", 7
    mine.x, mine.y = -20, 80
    local copy = ns.CleanSettings({ reminders = mine }).reminders
    H.same({ copy.enabled, copy.warnBefore, copy.showIcon, copy.withBars, copy.show.paladinAura, copy.show.paladinSeal,
        copy.conditions.afterCombat, copy.missing.effect, copy.wrong.size, copy.x, copy.y },
        { false, 300, false, false, false, true, true, "pulse", 30, -20, 80 }, "chosen ones")
    H.same(copy.options, { paladinBlessing = "kings", paladinRighteousFury = "talents", paladinRighteousFuryOffWhen = "always",
        hunterCombatDelay = 7, hunterFightingStyle = "ranged", hunterExpectPet = "talents", hunterPetContent = false,
        hunterAmmoLimit = 200, priestInnerFireCharges = 5, priestShadowformDelay = 8, priestFeedbackSeconds = 5, mageArmor = "any",
        warlockCombatDelay = 3, warlockDemon = "any", warlockSoulShardLimit = 3, warlockStone = "any",
        roguePoisonMain = "any", roguePoisonOff = "any", roguePoisonCharges = 10, shamanImbue = "any",
        shamanShieldCharges = 2, shamanShieldWithoutWater = false, shamanShieldInFight = false,
        shamanTotemsDelay = 5, shamanTotemsInGroup = true, warriorTank = "talents", warriorStanceDelay = 5,
        druidFormDelay = 8, druidThorns = "talents", druidFeralForm = "talents" },
        "the options of single reminders")
    H.same(ns.CleanSettings({ reminders = { options = { paladinBlessing = "salvation", paladinRighteousFury = 1,
        paladinRighteousFuryOffWhen = "healer", hunterCombatDelay = 99, hunterFightingStyle = "both", hunterExpectPet = true, hunterPetContent = "no",
        hunterAmmoLimit = 5, priestInnerFireCharges = 21, priestShadowformDelay = 2, priestFeedbackSeconds = 1, mageArmor = "frost",
        warlockCombatDelay = 0, warlockDemon = "infernal", warlockSoulShardLimit = 0, warlockStone = 1,
        roguePoisonMain = "windfuryWeapon", roguePoisonOff = 2, roguePoisonCharges = 99, shamanImbue = "deadlyPoison",
        shamanShieldCharges = 0, shamanShieldWithoutWater = 1, shamanShieldInFight = "yes",
        shamanTotemsDelay = 0, shamanTotemsInGroup = 0, warriorTank = true, warriorStanceDelay = 0, druidFormDelay = 31,
        druidThorns = "feral", druidFeralForm = 1 } } }).reminders.options, {
        paladinBlessing = "any", paladinRighteousFury = "talents",
        paladinRighteousFuryOffWhen = "tank", hunterCombatDelay = 10, hunterFightingStyle = "ranged",
        hunterExpectPet = "talents", hunterPetContent = false, hunterAmmoLimit = 50,
        priestInnerFireCharges = 20, priestShadowformDelay = 3, priestFeedbackSeconds = 2, mageArmor = "any",
        warlockCombatDelay = 1, warlockDemon = "any", warlockSoulShardLimit = 1, warlockStone = "any",
        roguePoisonMain = "any", roguePoisonOff = "any", roguePoisonCharges = 50, shamanImbue = "any",
        shamanShieldCharges = 1, shamanShieldWithoutWater = false, shamanShieldInFight = false,
        shamanTotemsDelay = 1, shamanTotemsInGroup = true, warriorTank = "talents", warriorStanceDelay = 1,
        druidFormDelay = 30, druidThorns = "talents", druidFeralForm = "talents" }, "broken ones")
    for _, place in ipairs({ { 5 }, { nil, 5 }, { "left", 5 }, { 0 / 0, 5 } }) do
        local cleaned = ns.CleanSettings({ reminders = { x = place[1], y = place[2] } }).reminders
        H.eq(cleaned.x == nil and cleaned.y == nil, true, "half a place is none")
    end
    for _, case in ipairs({ { 1, 10 }, { 10, 10 }, { 600, 600 }, { 9999, 600 }, { "90", 90 }, { "soon", nil } }) do
        H.eq(ns.settings:Check("reminders.warnBefore", case[1]), case[2], "Warn before " .. tostring(case[1]))
    end
end)

--------------------------------------------------------------------------------
-- The Hunter's hints from the shots and the signs of melee (FRV-864)
--------------------------------------------------------------------------------

local MONKEY, BEAST, BEAST_4 = 13163, 13161, 1299447
local NAMES = { [HAWK] = "Hawk", [MONKEY] = "Monkey", [BEAST] = "Beast" }

H.test("the fight signs: a shot, a sign of melee, both, neither, and the edges of the window (FRV-864)", function()
    local ns = Load()
    -- what a sign says at a time; shots, melee: { time, seconds to the next auto attack } each
    local function Ask(sign, now, shots, melee, delay)
        local signs = ns.NewFightSigns()
        for _, shot in ipairs(shots) do ns.AddFightSign(signs.shots, shot[1], delay or 3, shot[2]) end
        for _, one in ipairs(melee) do ns.AddFightSign(signs.melee, one[1], delay or 3, one[2]) end
        return { ns.FIGHT_SIGNS[sign](signs, now, delay or 3) }
    end
    for sign in pairs(ns.FIGHT_SIGNS) do H.same(Ask(sign, 10, {}, {}), { false }, sign .. ": neither") end

    H.same(Ask("stuckInMelee", 10, {}, { { 9 } }), { true, 12 }, "melee, never a shot; until the window has passed it")
    H.same(Ask("stuckInMelee", 12, {}, { { 9 } }), { false }, "exactly the delay ago is not inside")
    H.same(Ask("stuckInMelee", 11.9, { { 9 } }, { { 11 } }), { false, 12 }, "a shot 2.9 s ago")
    H.same(Ask("stuckInMelee", 12, { { 9 } }, { { 11 } }), { true, 14 }, "3 s ago")
    H.same(Ask("stuckInMelee", 12, { { 9 } }, {}), { false }, "no shot, but no melee either: running, out of range")
    H.same(Ask("stuckInMelee", 12.4, { { 5 } }, { { 9, 3.5 } }), { true, 12.5 }, "a slow weapon until its next swing is due")
    H.same(Ask("stuckInMelee", 12, { { 6 } }, { { 11 } }, 5), { true, 16 }, "a longer delay")
    H.same(Ask("stuckInMelee", 10.9, { { 6 } }, { { 10 } }, 5), { false, 11 }, "and before it is over")

    H.same(Ask("shooting", 12.9, { { 10 }, { 12 } }, {}), { false, 13 }, "shooting for 2.9 s")
    H.same(Ask("shooting", 13, { { 10 }, { 12 } }, {}), { true, 16 }, "for 3 s, until the series is over")
    H.same(Ask("shooting", 16, { { 10 }, { 12 } }, {}), { false }, "he stopped")
    H.same(Ask("shooting", 13, { { 10 } }, {}), { false, 14 }, "one shot is no series")
    H.same(Ask("shooting", 13, { { 10 }, { 10.2 } }, {}), { false, 14.2 }, "nor two events of one shot")
    H.same(Ask("shooting", 14, { { 10, 3.4 }, { 13.4, 3.4 } }, {}), { true, 17.8 }, "a slow bow")
    H.same(Ask("shooting", 14, { { 5 }, { 6 }, { 13 } }, {}), { false, 16 }, "a pause begins it anew")
    H.same(Ask("shooting", 13, { { 10 }, { 12 } }, { { 11 } }), { false, 14 }, "melee inside the window")
    H.same(Ask("shooting", 14, { { 10 }, { 12 } }, { { 11 } }), { true, 16 }, "and just out of it")

    H.same(Ask("inMelee", 12.9, {}, { { 10 }, { 12 } }), { false, 13 }, "in melee for 2.9 s")
    H.same(Ask("inMelee", 13, { { 12 } }, { { 10 }, { 12 } }), { true, 16 }, "for 3 s, shots between do not count")
    H.same(Ask("inMelee", 13.5, {}, { { 10, 3.5 } }), { false, 14.5 }, "one swing is no series")
    H.same(Ask("inMelee", 16, {}, { { 10 }, { 12 } }), { false }, "over")

    local series = {}
    H.eq(ns.AddFightSign(series, 1, 3), true, "the first one is news")
    H.eq(ns.AddFightSign(series, 3.9, 3), false, "one inside the window is not")
    H.eq(ns.AddFightSign(series, 6.9, 3), true, "one after it is")
end)

H.test("each hint against each Aspect, in both fighting styles (FRV-864)", function()
    local ns = Load()
    local HINTS = { "hunterTravelAspect", "hunterStuckInMelee", "hunterMeleeAspect", "hunterHawkInMelee" }
    local state = NewState(ns, unpack(HINTS))
    local melee, shooting = ns.NewFightSigns(), ns.NewFightSigns()
    for at = 0, 10, 0.5 do
        ns.AddFightSign(melee.melee, at, 3)
        ns.AddFightSign(shooting.shots, at, 3)
    end
    -- the lines 10 s into a fight; aspect: a spell ID, false: none, nil: unknown
    local function Say(aspect, signs, style, more)
        state.groups = {}
        ns.SetReminders(state, state.entries, Options(ns))
        if aspect ~= nil then ns.OnReminderBuffs(state, Buffs(aspect and { { aspect, nil, true } } or {}), 0) end
        local facts = { now = 10, combatStartedAt = 0, inCombat = true, hasEnemy = true, warnBefore = 60, signs = signs,
            options = Options(ns, { hunterFightingStyle = style }) }
        for key, value in pairs(more or {}) do facts[key] = value end
        local texts = {}
        for index, line in ipairs((ns.ListReminderLines(state, facts))) do
            texts[index] = ns.DescribeReminder(line, function(id) return NAMES[id] end)
            H.eq(line.kind, "wrong", "orange")
        end
        return table.concat(texts, ", ")
    end
    state.knows = { [MONKEY] = true, [BEAST_4] = true, [HAWK] = true }
    local TO_HAWK, TO_MONKEY, TO_BEAST = "Switch to Hawk", "Switch to Monkey", "Switch to Beast"
    -- aspect -> the line stuck in melee and the one shooting with "Ranged", the same with "Melee"
    for _, case in ipairs({
        { HAWK, TO_MONKEY, "", TO_BEAST, "" },
        { 25296, TO_MONKEY, "", TO_BEAST, "" },
        { MONKEY, "", TO_HAWK, "", "" },
        { BEAST, TO_MONKEY, TO_HAWK, "", "" },
        { BEAST_4, TO_MONKEY, TO_HAWK, "", "" },
        -- one line, not two that contradict each other
        { CHEETAH, TO_MONKEY, TO_HAWK, TO_BEAST, TO_BEAST },
        { PACK, TO_MONKEY, TO_HAWK, TO_BEAST, TO_BEAST },
        { WILD, TO_MONKEY, "", "", "" }, { 415423, TO_MONKEY, "", "", "" }, { 469145, TO_MONKEY, "", "", "" },
        { 409580, TO_MONKEY, "", "", "" },
        -- no Aspect at all is the other reminder's line
        { false, "", "", "", "" }
    }) do
        local aspect = case[1]
        H.same({ Say(aspect, melee, "ranged"), Say(aspect, shooting, "ranged"), Say(aspect, melee, "melee"),
            Say(aspect, shooting, "melee") }, { case[2], case[3], case[4], case[5] }, "Aspect " .. tostring(aspect))
    end
    H.eq(Say(nil, melee, "ranged") .. Say(nil, shooting, "ranged") .. Say(nil, melee, "melee"), "", "an unknown Aspect")
    for _, style in ipairs({ "ranged", "melee" }) do
        H.eq(Say(HAWK, melee, style, { hasEnemy = false }), "", style .. ": no living enemy as the target")
        H.eq(Say(HAWK, melee, style, { combatStartedAt = 8 }), "", style .. ": the fight is younger than the delay")
        H.eq(Say(HAWK, melee, style, { combatStartedAt = false, inCombat = false }), "", style .. ": out of a fight")
        H.eq(Say(HAWK, ns.NewFightSigns(), style), "", style .. ": he stands still, the target out of range")
    end
    H.eq(Say(MONKEY, shooting, "ranged", { hasEnemy = false }), "", "shooting without an enemy as the target")
    state.knows = { [MONKEY] = true, [HAWK] = true }
    H.eq(Say(CHEETAH, melee, "melee"), TO_MONKEY, "a Hunter who does not know the Beast")
    H.eq(Say(HAWK, melee, "melee"), TO_MONKEY, "nor for the Hawk")
    state.learned[Entry(ns, "hunterStuckInMelee")] = nil
    H.eq(Say(HAWK, melee, "ranged"), "", "one who does not know the Monkey")
    H.eq(Say(CHEETAH, melee, "ranged"), TO_HAWK, "gets the other line instead")
end)

H.test("a reminder counts for a character that knows what it needs; one without needs for all (FRV-864, FRV-865)", function()
    local ns = Load()
    local state = NewState(ns, "hunterAspect", "hunterStuckInMelee", "hunterTracking", "hunterPet", "hunterAmmo")
    local asked = {}
    local known = { [14318] = true, [2383] = true }
    local function IsKnown(spellID)
        asked[spellID] = (asked[spellID] or 0) + 1
        return known[spellID] == true
    end
    local function Learned()
        local list = {}
        for index, entry in ipairs(state.entries) do list[index] = tostring(state.learned[entry]) end
        return list
    end
    H.eq(ns.ReadLearned(state, IsKnown), true, "some that counted do not any more")
    H.same(Learned(), { "14318", "nil", "2383", "nil", "true" }, "the Hawk's second rank, Find Herbs")
    for spellID, count in pairs(asked) do H.eq(count, 1, spellID .. " is asked for once") end
    known[MONKEY], known[883] = true, true
    H.eq(ns.ReadLearned(state, IsKnown), false, "none is lost")
    H.same(Learned(), { "14318", tostring(MONKEY), "2383", "883", "true" }, "all of them")
    known[13165] = true
    H.eq(ns.ReadLearned(state, IsKnown), false, "another rank")
    known[13165] = nil
    H.eq(ns.ReadLearned(state, IsKnown), true, "one of several ranks lost, whose reminder still counts")
    H.same(Learned()[1], "14318", "by the other one")
end)

--------------------------------------------------------------------------------
-- The Hunter's tracking, pet and ammo (FRV-865)
--------------------------------------------------------------------------------

-- The lines of these reminders with these facts, joined
local function SayFacts(ns, state, facts, options)
    local all = { options = Options(ns, options), pet = ns.NewPetState(), HasTalent = function() return false end }
    for key, value in pairs(facts) do all[key] = value end
    return table.concat((Lines(ns, state, facts.now or 100, all)), ", ")
end

H.test("the tracking list: any spell counts, the town's filters do not, a hidden one is not known (FRV-865)", function()
    local ns = Load()
    local FILTER, HERBS, HUMANOIDS = { isSpell = false, isActive = true }, 2383, 19883
    local function Spell(spellID, isActive) return { isSpell = true, isActive = isActive, spellID = spellID } end
    for _, case in ipairs({
        { nil, "unknown", "never read" }, { {}, "unknown", "an empty list" }, { { FILTER }, "unknown", "no spell listed" },
        { { FILTER, Spell(HERBS, false), Spell(HUMANOIDS, false) }, "none", "all off" },
        { { FILTER, Spell(HERBS, true), Spell(HUMANOIDS, false) }, "active", "Find Herbs" },
        { { Spell(HERBS, false), Spell(HUMANOIDS, nil) }, "unknown", "one hidden" },
        { { Spell(HERBS, nil), Spell(HUMANOIDS, true) }, "active", "one hidden, another on" },
        { { Spell(HERBS, false), {} }, "unknown", "an entry the client did not give" },
        { { Spell(HERBS, false), { isActive = false } }, "none", "a hidden kind that is off" }
    }) do
        H.eq(ns.GetTrackingState(case[1]), case[2], case[3])
    end
    H.same({ ns.IsTracking({ Spell(HERBS, true), Spell(HUMANOIDS, false) }, HUMANOIDS), ns.IsTracking({ Spell(HUMANOIDS, true) },
        HUMANOIDS), tostring(ns.IsTracking({ Spell(HUMANOIDS, nil) }, HUMANOIDS)), tostring(ns.IsTracking({}, HUMANOIDS)),
        tostring(ns.IsTracking(nil, HUMANOIDS)) }, { false, true, "nil", "nil", "nil" }, "one spell")

    local state = NewState(ns, "hunterTracking", "hunterTrackHumanoids")
    local NO_TRACKING, TO_HUMANOIDS = "You don't have an active Tracking", "Switch to Track Humanoids in a battleground"
    local off, herbs, humanoids = { Spell(HERBS, false), Spell(HUMANOIDS, false) }, { Spell(HERBS, true), Spell(HUMANOIDS, false) },
        { Spell(HERBS, false), Spell(HUMANOIDS, true) }
    H.eq(SayFacts(ns, state, { tracking = off }), NO_TRACKING, "none")
    H.eq(SayFacts(ns, state, { tracking = herbs }), "", "another one outside a battleground")
    H.eq(SayFacts(ns, state, { tracking = herbs, isBattleground = true }), TO_HUMANOIDS, "in one")
    H.eq(SayFacts(ns, state, { tracking = off, isBattleground = true }), TO_HUMANOIDS, "none in one: the line that says which")
    H.eq(SayFacts(ns, state, { tracking = humanoids, isBattleground = true }), "", "the right one")
    H.eq(SayFacts(ns, state, { isBattleground = true }), "", "hidden")
    state = NewState(ns, "hunterTracking")
    H.eq(SayFacts(ns, state, { tracking = off, isBattleground = true }), NO_TRACKING, "the battleground's one is off")
end)

H.test("the pet: dead, gone, called, revived, never had one, by its states in time (FRV-865)", function()
    local ns = Load()
    local NO_PET, DEAD = "You don't have an active Pet", "Your pet is dead"
    local state = NewState(ns, "hunterPet")
    local pet = ns.NewPetState()
    local clock = 0
    -- what the line says two seconds after the client answered; reads: { exists, isDead } each, one after another
    local function After(reads, more, options)
        for _, read in ipairs(reads) do ns.OnPetRead(pet, read[1], read[2]) end
        local facts = { pet = pet }
        for key, value in pairs(more or {}) do facts[key] = value end
        facts.now = clock
        SayFacts(ns, state, facts, options)
        clock = clock + 2
        facts.now = clock
        return SayFacts(ns, state, facts, options)
    end
    H.eq(After({}), "", "never read")
    H.eq(After({ { false } }), "", "a Hunter who never had one")
    H.eq(After({ { true, false } }), "", "it is out")
    H.eq(After({ { false } }), NO_PET, "dismissed")
    H.eq(After({}, { isMounted = true }), "", "mounted")
    H.eq(After({}), NO_PET, "off the mount")
    H.eq(After({ { true, false } }), "", "called")
    H.eq(After({ { true, true } }), DEAD, "it died")
    H.eq(After({ { false } }), DEAD, "its body is gone")
    H.eq(After({}, { isMounted = true }), DEAD, "a mount does not bring it back")
    H.eq(After({ { true, false }, { false } }), NO_PET, "revived, then dismissed")
    H.eq(After({ { true, true }, { nil } }), "", "a hidden answer")
    H.eq(After({ { true, nil } }), "", "there, but dead or not is hidden")
    H.eq(After({ { false } }), DEAD, "what was known before that still holds")
    H.same({ ns.NewPetState(true, true).hasPet, ns.NewPetState(true, true).wasDead, ns.NewPetState().hasPet }, { true, true, false },
        "what a character remembers")

    -- a moment without the pet, after the mount or a loading screen, is no line yet
    ns.OnPetRead(pet, true, false)
    SayFacts(ns, state, { pet = pet, now = 200 })
    ns.OnPetRead(pet, false)
    local _, changesAt = Lines(ns, state, 200, { pet = pet, HasTalent = function() return false end })
    H.eq(changesAt, 202, "2 s later")
    local line = ns.ListReminderLines(state, { now = 202, pet = pet, options = Options(ns), HasTalent = function() return false end })[1]
    H.same({ line.kind, line.spellID }, { "missing", 883 }, "red, with the icon of Call Pet")
    ns.OnPetRead(pet, true, true)
    line = ns.ListReminderLines(state, { now = 203, pet = pet, options = Options(ns), HasTalent = function() return false end })[1]
    H.same({ line.kind, line.spellID }, { "missing", 982 }, "Revive Pet")
end)

H.test("Expect a pet: by the talents, always, never, for each of the pet's reminders (FRV-865)", function()
    local ns = Load()
    local state = NewState(ns, "hunterPet", "hunterPetHappiness", "hunterPetPassive")
    for _, entry in ipairs(state.entries) do H.eq(entry.noPetTalent, 415370, "Lone Wolf") end
    local function Pet(status, more)
        local pet = { status = status, hasPet = true, wasDead = status == "dead" }
        for key, value in pairs(more or {}) do pet[key] = value end
        return pet
    end
    local bad = Pet("alive", { happiness = 1, isPassive = true })
    -- what each mode says about a pet not out, a dead one and one that is out, unhappy and on Passive
    local function Say(mode, hasLoneWolf)
        local result = {}
        for index, pet in ipairs({ Pet("none"), Pet("dead"), bad }) do
            local facts = { pet = pet, HasTalent = function() return hasLoneWolf end, combatStartedAt = 0 }
            state.heldKind, state.heldSince = {}, {}
            facts.now = 100
            SayFacts(ns, state, facts, { hunterExpectPet = mode })
            facts.now = 102
            result[index] = SayFacts(ns, state, facts, { hunterExpectPet = mode })
        end
        return result
    end
    local NO_PET, DEAD, BAD = "You don't have an active Pet", "Your pet is dead", "Your pet is unhappy, Your pet is on Passive"
    H.same(Say("talents", false), { NO_PET, DEAD, BAD }, "By talents, without Lone Wolf")
    H.same(Say("talents", true), { "", "", "Dismiss your pet (Lone Wolf)" }, "with it")
    H.same(Say("talents", nil), { "", "", BAD }, "not known: only what is wrong with the one that is out")
    H.same(Say("always", true), { NO_PET, DEAD, BAD }, "Always")
    H.same(Say("never", false), { "", "", "" }, "Never")

    state = NewState(ns, "hunterPetHappiness")
    local function Happy(happiness, content) return SayFacts(ns, state, { pet = Pet("alive", { happiness = happiness }) },
        { hunterPetContent = content }) end
    H.same({ Happy(1), Happy(2), Happy(3), Happy(nil) }, { "Your pet is unhappy", "", "", "" }, "only unhappy")
    H.same({ Happy(1, true), Happy(2, true), Happy(3, true) }, { "Your pet is unhappy", "Your pet is not happy", "" }, "also content")

    state = NewState(ns, "hunterPetPassive")
    local function Passive(now, isPassive, startedAt) return SayFacts(ns, state, { now = now, combatStartedAt = startedAt,
        pet = Pet("alive", { isPassive = isPassive }) }) end
    H.same({ Passive(102.9, true, 100), Passive(103, true, 100), Passive(103, false, 100), Passive(103, nil, 100), Passive(103, true) },
        { "", "Your pet is on Passive", "", "", "" }, "3 s into a fight")
end)

H.test("ammo: none, few, enough, none needed (FRV-865)", function()
    local ns = Load()
    local state = NewState(ns, "hunterAmmo")
    local function Say(count, limit) return SayFacts(ns, state, { ammo = count }, { hunterAmmoLimit = limit }) end
    H.same({ Say(nil), Say(0), Say(1), Say(199), Say(200), Say(4000) }, { "", "You have no ammo", "You are low on ammo (1 left)",
        "You are low on ammo (199 left)", "", "" }, "the default, 200")
    H.same({ Say(999, 1000), Say(1000, 1000), Say(50, 50), Say(49, 50) }, { "You are low on ammo (999 left)", "", "",
        "You are low on ammo (49 left)" }, "the setting")
    local line = ns.ListReminderLines(state, { now = 200, ammo = 3, options = Options(ns) })[1]
    H.same({ line.kind, line.spellID }, { "expiring", 75 }, "yellow, with the icon of Auto Shot")
end)

--------------------------------------------------------------------------------
-- The warning time of a short buff, and charges (FRV-984)
--------------------------------------------------------------------------------

local SHIELD, SHIELD_2 = 324, 325

-- An engine with one reminder that the registry does not have, known by the character
local function NewTestState(ns, entry, options)
    entry.class, entry.name, entry.enabled = entry.class or "SHAMAN", entry.name or "Test", true
    local state = ns.NewReminderState()
    ns.SetReminders(state, { entry }, options or {})
    state.learned[entry] = true
    return state
end

-- A buff with charges: 10 minutes, 3 of them when fresh; hits: how those the player takes count
local function Shield(hits)
    return { key = "test", check = "buff", own = true, spells = { { ids = { SHIELD, SHIELD_2 }, duration = 600 } },
        charges = { option = "low", full = 3, hits = hits }, texts = { missing = "No shield", expiring = "Refresh your shield" },
        moreTexts = { charges = { text = "Shield: {count} charges left" } } }
end

-- The one line of a state, "" without one, with its kind before it; second return: when that changes
local function Say(ns, state, facts, options)
    facts.options, facts.warnBefore, facts.now = options or {}, facts.warnBefore or 60, facts.now or 0
    local lines, changesAt = ns.ListReminderLines(state, facts)
    H.eq(#lines < 2, true, "one line at most")
    return lines[1] and lines[1].kind .. ": " .. ns.DescribeReminder(lines[1], function() end) or "", changesAt, lines[1]
end

H.test("a buff warns at the setting's time, a short one never earlier than a tenth of its length (FRV-984)", function()
    local ns = Load()
    local function WarnsAt(duration, warnBefore)
        local entry = Shield()
        entry.charges, entry.spells[1].duration = nil, 9999
        local state = NewTestState(ns, entry)
        ns.OnReminderBuffs(state, Buffs({ { SHIELD, duration and 10000, true, duration } }), 0)
        local _, changesAt = Say(ns, state, { warnBefore = warnBefore })
        return changesAt and 10000 - changesAt
    end
    H.same({ WarnsAt(3600), WarnsAt(1800), WarnsAt(600), WarnsAt(180), WarnsAt(20) }, { 60, 60, 60, 18, 2 }, "a minute")
    H.same({ WarnsAt(3600, 10), WarnsAt(180, 10), WarnsAt(3600, 600), WarnsAt(1800, 600) }, { 10, 10, 360, 180 }, "the setting")
    H.eq(WarnsAt(nil), nil, "one without an end: never")

    local state = NewTestState(ns, Shield())
    ns.OnReminderCast(state, SHIELD, nil, 0)
    H.same({ Say(ns, state, { now = 1, warnBefore = 300 }) }, { "", 540 }, "a cast: the length its entry gives")

    -- the reminders there are: their buffs last ten minutes or longer, so nothing changes with the default; Battle Shout alone
    -- lasts 3 minutes, its line comes 18 s before its end
    for _, entry in ipairs(ns.REMINDERS) do
        for _, spell in ipairs(entry.spells or {}) do
            H.eq(not entry.texts.expiring or (spell.duration or 600) >= 600, entry.key ~= "warriorBattleShout",
                entry.key .. ": as before")
        end
    end
end)

H.test("few charges: a line under the option's number, the time's text first, the last one in the singular (FRV-984)", function()
    local ns = Load()
    local state = NewTestState(ns, Shield())
    local function With(count, low, now)
        ns.OnReminderBuffs(state, Buffs({ { SHIELD, 600, true, 600, count } }), 100)
        return (Say(ns, state, { now = now or 100 }, { low = low }))
    end
    H.same({ With(9, 8), With(8, 8), With(7, 8), With(2, 8), With(1, 8) }, { "", "", "expiring: Shield: 7 charges left",
        "expiring: Shield: 2 charges left", "expiring: Shield: 1 charge left" }, "above, at and under the number")
    H.eq(With(1, 1), "", "a number of 1 never warns")
    H.eq(With(2, 8, 540), "expiring: Refresh your shield", "its time is nearly over as well")
    H.eq(select(2, Say(ns, state, { now = 100 }, { low = 8 })), 540, "few charges: the time still brings the other text")
    H.eq(select(2, Say(ns, state, { now = 540 }, { low = 8 })), 600, "until its end")

    state = NewTestState(ns, Shield())
    ns.OnReminderBuffs(state, Buffs({ { SHIELD, 600, true, 600 } }), 100)
    H.eq(Say(ns, state, { now = 100 }, { low = 8 }), "", "never told how many: only the time counts")
    H.eq(Say(ns, state, { now = 540 }, { low = 8 }), "expiring: Refresh your shield", "which still does")
end)

H.test("where the charges are known from: the buff, a cast's full set, the last fresh buff (FRV-984)", function()
    local ns = Load()
    local state = NewTestState(ns, Shield())
    local group = state.groups[state.entries[1]]
    local function Known() return { group.count or "unknown", group.countSource or "" } end
    ns.OnReminderCast(state, SHIELD, nil, 0)
    H.same(Known(), { 3, "cast" }, "a cast before any look: the entry's number")
    ns.OnReminderBuffs(state, Buffs({ { SHIELD, 600.5, true, 600, nil } }), 1)
    H.same(Known(), { 3, "cast" }, "the same buff without a number: what was known stays")
    ns.OnReminderBuffs(state, Buffs({ { SHIELD, 900, true, 600, nil } }), 300)
    H.same(Known(), { "unknown", "" }, "another one: not known")
    ns.OnReminderBuffs(state, Buffs({ { SHIELD, 900, true, 600, 2 } }), 310)
    H.same(Known(), { 2, "read" }, "read; not a fresh one")
    ns.OnReminderCast(state, SHIELD, nil, 320)
    H.same(Known(), { 3, "cast" }, "so a cast still brings the entry's number")
    ns.OnReminderBuffs(state, Buffs({ { SHIELD, 920, true, 600, 5 } }), 321)
    H.same(Known(), { 5, "read" }, "a fresh one: a talent gives more")
    ns.OnReminderBuffs(state, Buffs({ { SHIELD, 920, true, 600, 4 } }), 321.5)
    H.same(Known(), { 4, "read" }, "hit right after the cast: fewer now, but not a full set")
    ns.OnReminderBuffs(state, Buffs({}, true), 322)
    H.same(Known(), { 4, "read" }, "hidden: as before")
    ns.OnReminderCast(state, SHIELD_2, nil, 330)
    H.same(Known(), { 5, "cast" }, "from now on every rank brings as many")
    ns.SetReminders(state, state.entries, {})
    ns.OnReminderCast(state, SHIELD, nil, 340)
    H.same(Known(), { 5, "cast" }, "also after the settings changed")
    ns.OnReminderDeath(state, 350)
    H.same(Known(), { "unknown", "" }, "death")
    ns.OnReminderCast(state, SHIELD, nil, 360)
    ns.GetReminderBuff(state, state.entries[1], 960)
    H.same(Known(), { "unknown", "" }, "its end")
end)

H.test("a full set is learned from a fresh buff that lost no charge: fewer count only when no fight touched it (FRV-1029)", function()
    local ns = Load()
    local options = {}
    -- A cast at 0, hits, and the first look at its buff: its charges and the seconds since the last fight then. Returns the
    -- charges the next cast is taken for
    local function NextCast(count, sinceCombat, hits, known)
        local state = NewTestState(ns, Shield({}), options)
        local group = state.groups[state.entries[1]]
        if known then
            ns.OnReminderBuffs(state, Buffs({ { SHIELD, 0, true, 600, known } }), -600)
        end
        ns.OnReminderCast(state, SHIELD, nil, 0)
        for _ = 1, hits or 0 do ns.OnReminderHit(state, options, true, function() return false end, 0.5) end
        local list = Buffs({ { SHIELD, 600, true, 600, count } })
        list.sinceCombat = sinceCombat
        ns.OnReminderBuffs(state, list, 1)
        H.same({ group.count, group.countSource }, { count, "read" }, "the buff itself is as read")
        ns.OnReminderCast(state, SHIELD, nil, 700)
        return group.count
    end
    H.same({ NextCast(2, 0), NextCast(2, 0.2), NextCast(2, 2) }, { 3, 3, 3 }, "a hit nobody counted, in a fight and right after it")
    H.same({ NextCast(2, 0.2, 1), NextCast(1, 0.2, 1), NextCast(2, nil, 1) }, { 3, 3, 3 }, "a counted hit, also out of a fight")
    H.same({ NextCast(4, 0.2, nil, 5), NextCast(4, 0.2, 1, 5) }, { 5, 5 }, "what a fresh buff told before stays")
    H.same({ NextCast(5, 0), NextCast(4, 0.2, 1) }, { 5, 4 }, "more than known always count")
    H.same({ NextCast(2), NextCast(2, 2.1), NextCast(4, 60, nil, 5) }, { 2, 2, 4 }, "no fight touched it: a number too high is put right")
end)

H.test("hits in a fight use the charges up: the recovery, the school, the option, none left, a cast (FRV-984)", function()
    local ns = Load()
    local options, isShown = { low = 3, counts = true }, false
    local function Hits(hits, times)
        local state = NewTestState(ns, Shield(hits), options)
        ns.OnReminderCast(state, SHIELD, nil, 0)
        for _, hit in ipairs(times) do
            ns.OnReminderHit(state, options, hit[2] ~= "magic", function() return isShown end, hit[1])
        end
        return state.groups[state.entries[1]].count or "none", (Say(ns, state, { now = 100 }, options)), state
    end
    H.eq((Hits(nil, { { 1 }, { 2 } })), 3, "an entry that does not ask for it")
    local count, line = Hits({}, { { 1 }, { 1 } })
    H.same({ count, line }, { 1, "expiring: Shield: 1 charge left" }, "without a recovery every hit counts")
    count, line = Hits({}, { { 1 }, { 2, "magic" }, { 3 } })
    H.same({ count, line }, { "none", "missing: No shield" }, "the last one")
    count = Hits({ recovery = 3 }, { { 1 }, { 2 }, { 3.9 }, { 4 } })
    H.eq(count, 1, "a recovery of 3 s: two of four")
    count = Hits({ isPhysical = true }, { { 1, "magic" }, { 2 } })
    H.eq(count, 2, "only physical ones")
    H.eq((Hits({ option = "counts" }, { { 1 } })), 2, "an option that is on")
    options.counts = false
    H.eq((Hits({ option = "counts" }, { { 1 } })), 3, "and off")
    isShown = true
    H.eq((Hits({}, { { 1 } })), 3, "a buff the client shows is read, not counted")
    isShown = false

    local state = select(3, Hits({}, { { 1 }, { 2 }, { 3 }, { 4 } }))
    local group = state.groups[state.entries[1]]
    H.same({ group.status, group.source, group.at }, { "absent", "hits", 3 }, "a hit without a shield changes nothing")
    ns.OnReminderCast(state, SHIELD, nil, 5)
    H.same({ Say(ns, state, { now = 5 }, options), group.count }, { "", 3 }, "a new cast: full again")

    ns.OnReminderBuffs(state, Buffs({ { SHIELD, 900, true, 600 } }), 310)
    H.eq(ns.OnReminderHit(state, options, true, function() return false end, 311), false, "not known how many: nothing to count")
    H.eq(group.status, "present", "and it is not gone")

    H.same({ ns.IsHitTaken("WOUND", ""), ns.IsHitTaken("WOUND", "CRITICAL"), ns.IsHitTaken("WOUND", "ABSORB"),
        ns.IsHitTaken("WOUND", "BLOCK"), ns.IsHitTaken("MISS", ""), ns.IsHitTaken("HEAL", "") },
        { true, true, false, false, false, false }, "what is a hit")
end)

--------------------------------------------------------------------------------
-- What is on the weapons (FRV-983)
--------------------------------------------------------------------------------

local INSTANT, INSTANT_6, DEADLY, CRIPPLING, WINDFURY, STONE = 323, 625, 7, 22, 283, 40

-- A reminder of the poisons, with a wish for each hand and charges
local function Poison(more)
    local entry = { key = "test", class = "ROGUE", name = "Weapon poison", check = "weapon", reads = { "weapon" },
        weapon = { families = { "instantPoison", "deadlyPoison", "cripplingPoison" }, wants = { main = "main", off = "off" } },
        charges = { option = "low" },
        texts = { missing = "No poison on your {hand}", wrong = "{buff} belongs on your {hand}", expiring = "Refresh your {hand}" },
        moreTexts = { wanted = { text = "No {buff} on your {hand}" }, charges = { text = "{count} charges on your {hand}" } } }
    for key, value in pairs(more or {}) do entry[key] = value end
    return entry
end

-- A hand with a weapon and what is on it: { enchant ID, end, charges, isImbue } each
local function Hand(...)
    local hand = { counts = true, enchants = {} }
    for index, enchant in ipairs({ ... }) do
        hand.enchants[index] = { id = enchant[1], expires = enchant[2], charges = enchant[3], isImbue = enchant[4],
            icon = 1000 + enchant[1] }
    end
    return hand
end

local NO_WEAPON = { counts = false, enchants = {} }

H.test("the coatings: every enchant once, a rank's charges for each, a name and a spell (FRV-983)", function()
    local ns = Load()
    local keys, ids = {}, {}
    for _, family in ipairs(ns.COATINGS) do
        H.eq(keys[family.key], nil, family.key .. ": once")
        keys[family.key] = true
        H.same({ type(family.name), type(family.spellID), type(family.duration) }, { "string", "number", "number" }, family.key)
        H.eq(#(family.charges or family.enchants), #family.enchants, family.key .. ": charges for each rank")
        for rank, enchantID in ipairs(family.enchants) do
            H.eq(ids[enchantID], nil, enchantID .. ": once")
            ids[enchantID] = true
            H.same({ ns.FindCoatingFamily(enchantID) }, { family, rank }, enchantID .. ": found")
        end
    end
    H.same({ ns.FindCoatingFamily(STONE) }, {}, "a sharpening stone is none")
end)

H.test("each hand alone: missing, wrong, running out by time and by charges, and when that changes (FRV-983)", function()
    local ns = Load()
    local state = NewTestState(ns, Poison())
    local options = {}
    local function Main(...) return (Say(ns, state, { weapons = { main = Hand(...), off = NO_WEAPON } }, options)) end
    local function Off(...) return (Say(ns, state, { weapons = { main = NO_WEAPON, off = Hand(...) } }, options)) end
    H.same({ Main(), Off() }, { "missing: No poison on your main hand", "missing: No poison on your off hand" }, "nothing on it")
    H.eq(Main({ STONE, 900 }), "missing: No poison on your main hand", "a stone is no poison")
    H.eq(Main({ STONE, 900 }, { INSTANT, 900 }), "", "one beside it is")
    H.eq(Main({ WINDFURY, 900 }), "missing: No poison on your main hand", "nor is another reminder's family")
    H.same({ Main({ INSTANT, 60.1 }), Main({ INSTANT, 60 }), Main({ INSTANT, 0 }), Main({ INSTANT }) },
        { "", "expiring: Refresh your main hand", "missing: No poison on your main hand", "" }, "its time: also over, and none")

    options.low = 20
    H.same({ Main({ INSTANT, 900, 20 }), Main({ INSTANT, 900, 19 }), Main({ INSTANT, 900, 1 }), Main({ INSTANT, 30, 5 }),
        Main({ CRIPPLING, 900 }) }, { "", "expiring: 19 charges on your main hand", "expiring: 1 charge on your main hand",
        "expiring: Refresh your main hand", "" }, "its charges; the time first; one without any")

    options.main, options.off = "deadlyPoison", "any"
    H.same({ Main(), Off() }, { "missing: No Deadly Poison on your main hand", "missing: No poison on your off hand" }, "a wish")
    H.same({ Main({ INSTANT, 900 }), Main({ DEADLY, 900 }), Off({ INSTANT, 900 }) },
        { "wrong: Deadly Poison belongs on your main hand", "", "" }, "another one than the wish")
    H.eq(Main({ INSTANT, 900 }, { DEADLY, 900 }), "", "both on it")
    H.eq(Main({ INSTANT, 30, 1 }), "wrong: Deadly Poison belongs on your main hand", "wrong before running out")

    local function ChangesAt(...) return (select(2, Say(ns, state, { weapons = { main = Hand(...), off = NO_WEAPON } }, options))) end
    H.same({ ChangesAt({ DEADLY, 900 }), ChangesAt({ DEADLY, 50 }), ChangesAt({ INSTANT, 900 }) }, { 840, 50, 900 },
        "the warning, the end, the end of the wrong one")
    H.eq(ChangesAt(), nil, "nothing on it: by no time")
    H.eq(select(2, Say(ns, state, { weapons = { main = Hand({ DEADLY, 900 }), off = Hand({ INSTANT, 500 }) } }, options)), 440,
        "the hand that is first")

    local icon = select(3, Say(ns, state, { weapons = { main = Hand({ DEADLY, 50 }), off = NO_WEAPON } }, options))
    H.same({ icon.icon, icon.spellID }, { 1000 + DEADLY, 2823 }, "running out: the picture of what is on it")
    icon = select(3, Say(ns, state, { weapons = { main = Hand({ INSTANT, 900 }), off = NO_WEAPON } }, options))
    H.same({ icon.icon or "", icon.spellID }, { "", 2823 }, "wrong: that of the wish")
end)

H.test("both hands: the worst one gets the line, the same on both is about the weapons (FRV-983)", function()
    local ns = Load()
    local state = NewTestState(ns, Poison())
    local options = { low = 20 }
    local function Both(main, off) return (Say(ns, state, { weapons = { main = main, off = off } }, options)) end
    local GOOD, NONE, SOON = Hand({ INSTANT, 900, 100 }), Hand(), Hand({ INSTANT_6, 40, 100 })
    H.same({ Both(GOOD, GOOD), Both(NONE, NONE), Both(SOON, SOON) }, { "", "missing: No poison on your weapons",
        "expiring: Refresh your weapons" }, "the same on both")
    H.same({ Both(NONE, SOON), Both(SOON, NONE), Both(GOOD, SOON), Both(NONE, GOOD) }, { "missing: No poison on your main hand",
        "missing: No poison on your off hand", "expiring: Refresh your off hand", "missing: No poison on your main hand" },
        "missing before running out")
    H.eq(Both(Hand({ INSTANT, 900, 12 }), Hand({ INSTANT, 900, 7 })), "expiring: 7 charges on your weapons", "the lower number")
    H.eq(Both(Hand({ INSTANT, 900, 12 }), SOON), "expiring: Refresh your weapons", "one by charges, one by time")

    options.main, options.off = "deadlyPoison", "deadlyPoison"
    H.same({ Both(NONE, NONE), Both(GOOD, GOOD), Both(NONE, GOOD), Both(GOOD, NONE) }, { "missing: No Deadly Poison on your weapons",
        "wrong: Deadly Poison belongs on your weapons", "missing: No Deadly Poison on your main hand",
        "missing: No Deadly Poison on your off hand" }, "one wish for both, wrong before nothing else")
    options.off = "cripplingPoison"
    H.same({ Both(NONE, NONE), Both(GOOD, GOOD) }, { "missing: No poison on your weapons",
        "wrong: Deadly Poison belongs on your main hand" }, "two wishes: the general text, or one hand at a time")
    options.off = "any"
    H.eq(Both(NONE, NONE), "missing: No poison on your weapons", "a wish for one hand")

    -- a text that names the coating is about one of two different ones: the one that ends first
    options = {}
    state = NewTestState(ns, Poison({ texts = { missing = "", expiring = "Refresh {buff} on your {hand}" } }))
    H.eq(Both(Hand({ INSTANT, 50 }), Hand({ DEADLY, 40 })), "expiring: Refresh Deadly Poison on your off hand", "the off hand's")
    H.eq(Both(Hand({ INSTANT, 30 }), Hand({ DEADLY, 40 })), "expiring: Refresh Instant Poison on your main hand", "the main hand's")
    H.eq(Both(Hand({ INSTANT, 30 }), Hand({ INSTANT_6, 40 })), "expiring: Refresh Instant Poison on your weapons", "two ranks of one")
end)

H.test("both hands low on charges with another coating each: the one with fewer gets the line, else the time (FRV-1029)", function()
    local ns = Load()
    local state = NewTestState(ns, Poison({ texts = { expiring = "Refresh {buff} on your {hand}" },
        moreTexts = { charges = { text = "{buff}: {count} charges on your {hand}" } } }))
    local function Both(main, off) return (Say(ns, state, { weapons = { main = main, off = off } }, { low = 20 })) end
    H.same({ Both(Hand({ INSTANT, 900, 19 }), Hand({ DEADLY, 1000, 3 })), Both(Hand({ INSTANT, 1000, 3 }), Hand({ DEADLY, 900, 19 })) },
        { "expiring: Deadly Poison: 3 charges on your off hand", "expiring: Instant Poison: 3 charges on your main hand" },
        "fewer charges, although the other one ends first")
    H.same({ Both(Hand({ INSTANT, 900, 3 }), Hand({ DEADLY, 1000, 3 })), Both(Hand({ INSTANT, 1000, 3 }), Hand({ DEADLY, 900, 3 })) },
        { "expiring: Instant Poison: 3 charges on your main hand", "expiring: Deadly Poison: 3 charges on your off hand" },
        "as many on both: the one that ends first")
    H.same({ Both(Hand({ INSTANT, 50, 19 }), Hand({ DEADLY, 1000, 3 })), Both(Hand({ INSTANT, 900, 3 }), Hand({ DEADLY, 50, 19 })) },
        { "expiring: Refresh Instant Poison on your main hand", "expiring: Refresh Deadly Poison on your off hand" },
        "one of them by its time: the time decides")
    H.eq(Both(Hand({ INSTANT, 900, 12 }), Hand({ INSTANT_6, 1000, 7 })), "expiring: Instant Poison: 7 charges on your weapons",
        "two ranks of one: about both")
end)

H.test("what is no weapon or not known gives no line; an unknown imbue, one hand only, a kind without a text (FRV-983)", function()
    local ns = Load()
    local state = NewTestState(ns, Poison())
    local options = {}
    local function Both(main, off) return (Say(ns, state, { weapons = { main = main, off = off } }, options)) end
    H.eq(Say(ns, state, {}, options), "", "never read")
    H.eq(Both(NO_WEAPON, NO_WEAPON), "", "a fishing pole or empty hands, a shield")
    H.eq(Both({ counts = true }, { enchants = {} }), "", "hidden what is on it, hidden what it is")
    H.eq(Both({ counts = true }, Hand()), "missing: No poison on your off hand", "the other hand still counts")

    H.eq(Both(Hand({ 9999, 900, nil, true }), NO_WEAPON), "", "an imbue of an unknown rank is one")
    options.main = "deadlyPoison"
    H.eq(Both(Hand({ 9999, 900, nil, true }), NO_WEAPON), "wrong: Deadly Poison belongs on your main hand", "never the wanted one")
    H.eq(Both(Hand({ 9999, 900, nil, true }, { DEADLY, 900 }), NO_WEAPON), "", "beside the wanted one")
    options.main = nil
    state = NewTestState(ns, Poison({ texts = { expiring = "Refresh {buff}" } }))
    H.eq(Both(Hand({ 9999, 40, nil, true }), NO_WEAPON), "expiring: Refresh Weapon poison", "without a name: the reminder's")
    H.eq(Both(Hand(), NO_WEAPON), "", "no text for a missing one")

    local entry = Poison({ moreTexts = { charges = { text = "" } } })
    entry.weapon.hands = { "main" }
    state = NewTestState(ns, entry)
    H.same({ Both(Hand({ INSTANT, 900 }), Hand()), Both(Hand(), Hand()) }, { "", "missing: No poison on your main hand" },
        "a reminder of the main hand")
    options.main = "deadlyPoison"
    H.eq(Both(Hand(), Hand()), "missing: No poison on your main hand", "a wish without a text of its own")
end)

--------------------------------------------------------------------------------
-- A stance or form that should be on in a fight (FRV-985)
--------------------------------------------------------------------------------

local BEAR, DIRE_BEAR, CAT, TRAVEL, MOONKIN = 5487, 9634, 768, 783, 24858
local FERAL, BALANCE = 134, 574
local FORM_NAMES = { [BEAR] = "Bear Form", [DIRE_BEAR] = "Dire Bear Form", [CAT] = "Cat Form", [TRAVEL] = "Travel Form",
    [MOONKIN] = "Moonkin Form" }

-- A Druid's reminder for Cat or Bear Form who knows these forms (nil: all); more: other fields of its form
local function NewForms(ns, known, more, expected)
    local cat, bear, direBear = { ids = { CAT } }, { ids = { BEAR } }, { ids = { DIRE_BEAR } }
    local form = { right = { cat, bear, direBear }, delay = "seconds", needsEnemy = true }
    for key, value in pairs(more or {}) do form[key] = value end
    local entry = { key = "test", class = "DRUID", name = "Form", check = "form", form = form, expected = expected, enabled = true,
        spells = { cat, bear, direBear, { ids = { TRAVEL } }, { ids = { MOONKIN } } },
        texts = { missing = "You are not in {buff}", wrong = "Switch to {buff}" } }
    local state = ns.NewReminderState()
    ns.SetReminders(state, { entry }, {})
    ns.ReadLearned(state, function(spellID)
        for _, id in ipairs(known or { BEAR, DIRE_BEAR, CAT, TRAVEL, MOONKIN }) do
            if id == spellID then return true end
        end
        return false
    end)
    return state, entry
end

-- What the stance bar says when this form is on, 0 for none; nil: everything about it is hidden
local function Bar(active)
    local forms = {}
    for index, spellID in ipairs({ BEAR, CAT, TRAVEL, MOONKIN }) do
        forms[index] = active and { spellID = spellID, isActive = spellID == active } or {}
    end
    return forms
end

-- The line at a time in a fight with an enemy, 8 s after the form went off by default; second return: when that changes
local function FormLine(ns, state, now, more)
    local facts = { now = now, warnBefore = 60, inCombat = true, hasEnemy = true, options = { seconds = 8 } }
    for key, value in pairs(more or {}) do facts[key] = value end
    local lines, changesAt = ns.ListReminderLines(state, facts)
    local line = lines[1]
    return line and line.kind .. ": " .. ns.DescribeReminder(line, function(id) return FORM_NAMES[id] end) or "", changesAt
end

H.test("a form: right, another one, none; the line after the seconds, gone when a right one is on (FRV-985)", function()
    local ns = Load()
    local state = NewForms(ns)
    H.same({ FormLine(ns, state, 50) }, { "" }, "never read: unknown")
    ns.OnStanceBar(state, Bar(CAT), 100)
    H.same({ FormLine(ns, state, 1000) }, { "" }, "a right one, for as long as it is on")
    ns.OnStanceBar(state, Bar(0), 1000)
    H.same({ FormLine(ns, state, 1007.9) }, { "", 1008 }, "left, within the seconds")
    H.same({ FormLine(ns, state, 1008) }, { "missing: You are not in Cat Form" }, "past them")
    ns.OnStanceBar(state, Bar(TRAVEL), 1009)
    H.eq(FormLine(ns, state, 1009), "wrong: Switch to Cat Form", "another form of the set: the seconds go on")
    ns.OnStanceBar(state, Bar(0), 1010)
    H.eq(FormLine(ns, state, 1010), "missing: You are not in Cat Form", "none again")
    ns.OnStanceBar(state, Bar(BEAR), 1011)
    H.eq(FormLine(ns, state, 1011), "", "back in a right one")
    ns.OnReminderCast(state, TRAVEL, nil, 1012)
    H.same({ FormLine(ns, state, 1012) }, { "", 1020 }, "a cast: the seconds from the start")
    H.eq(FormLine(ns, state, 1020), "wrong: Switch to Bear Form", "about the one that was on last")
    ns.OnReminderCast(state, CAT, nil, 1021)
    H.eq(FormLine(ns, state, 1021), "", "a cast of a right one")
    ns.OnReminderDeath(state, 1022)
    H.eq(FormLine(ns, state, 1030), "missing: You are not in Cat Form", "death takes it")
end)

H.test("a form: only in a fight, with an enemy when it asks for one, the seconds also from before the fight (FRV-985)", function()
    local ns = Load()
    local state = NewForms(ns)
    ns.OnStanceBar(state, Bar(CAT), 90)
    ns.OnStanceBar(state, Bar(0), 100)
    H.same({ FormLine(ns, state, 200, { inCombat = false }) }, { "" }, "out of a fight")
    H.eq(FormLine(ns, state, 200), "missing: You are not in Cat Form", "forgotten: at the fight's start")
    H.eq(FormLine(ns, state, 104), "", "left just before it: the rest of the seconds")
    H.same({ FormLine(ns, state, 200, { hasEnemy = false }) }, { "" }, "no enemy targeted")
    H.eq(FormLine(ns, state, 100, { options = { seconds = 0 } }), "missing: You are not in Cat Form", "no seconds: at once")
    state = NewForms(ns, nil, { needsEnemy = false })
    ns.OnStanceBar(state, Bar(TRAVEL), 100)
    H.eq(FormLine(ns, state, 108, { hasEnemy = false }), "wrong: Switch to Cat Form", "an entry that needs none")
end)

H.test("a form: who is expected to have it, and which right ones are known (FRV-985)", function()
    local ns = Load()
    local state = NewForms(ns, nil, nil, { option = "expect", spec = FERAL })
    ns.OnStanceBar(state, Bar(0), 0)
    local function Expect(mode, spec)
        return FormLine(ns, state, 10, { spec = spec, options = { seconds = 8, expect = mode } })
    end
    local LINE = "missing: You are not in Cat Form"
    H.same({ Expect("talents", FERAL), Expect("talents", BALANCE), Expect("talents", nil) }, { LINE, "", "" }, "By talents")
    H.same({ Expect("always", BALANCE), Expect("always", nil) }, { LINE, LINE }, "Always")
    H.same({ Expect("never", FERAL), Expect("never", nil) }, { "", "" }, "Never")

    local function Knows(known)
        local other = NewForms(ns, known)
        ns.OnStanceBar(other, Bar(0), 0)
        return FormLine(ns, other, 10)
    end
    H.eq(Knows({ BEAR, TRAVEL }), "missing: You are not in Bear Form", "the first right one he knows")
    H.eq(Knows({ TRAVEL, MOONKIN }), "", "no right one learned: no reminder")

    state = NewForms(ns)
    ns.OnStanceBar(state, Bar(BEAR), 0)
    ns.OnStanceBar(state, Bar(0), 1)
    H.eq(FormLine(ns, state, 10), "missing: You are not in Bear Form", "the last one")
    ns.ReadLearned(state, function(spellID) return spellID == CAT end)
    H.eq(FormLine(ns, state, 10), "missing: You are not in Cat Form", "which he has unlearned")
end)

H.test("a form with a hidden stance bar: a change that no cast explains makes it unknown (FRV-985)", function()
    local ns = Load()
    -- the client tells of a change and shows nothing
    local function Change(state, now, forms)
        ns.OnStanceBar(state, forms or Bar(nil), now)
        ns.OnFormChange(state, now)
        return state.groups[state.entries[1]].status
    end
    local state = NewForms(ns)
    ns.OnReminderCast(state, TRAVEL, nil, 100)
    H.eq(Change(state, 100.2), "present", "his own cast explains it")
    H.eq(FormLine(ns, state, 108), "wrong: Switch to Cat Form", "and the line comes")
    H.eq(Change(state, 109), "unknown", "he left it: no cast")
    H.same({ FormLine(ns, state, 200) }, { "" }, "unknown shows nothing")
    ns.OnReminderCast(state, CAT, nil, 201)
    H.eq(Change(state, 201), "present", "the next cast")
    H.eq(Change(state, 210), "unknown", "a right one left")
    H.eq(Change(state, 211), "unknown", "and again")
    ns.OnStanceBar(state, Bar(0), 220)
    H.same({ FormLine(ns, state, 227) }, { "", 228 }, "readable again: the seconds from here")
    H.eq(Change(state, 230, Bar(0)), "absent", "a bar that tells")
    H.eq(FormLine(ns, state, 230), "missing: You are not in Cat Form", "keeps the seconds")
    ns.OnReminderDeath(state, 231)
    H.eq(Change(state, 231.5), "absent", "death explains it")

    ns.OnReminderCast(state, DIRE_BEAR, nil, 240)
    H.eq(Change(state, 250, Bar(0)), "unknown", "a form that is not on the bar")

    -- a reminder of another check stays as it was
    state = NewState(ns, "paladinAura")
    ns.OnReminderCast(state, DEVOTION, nil, 0)
    H.eq(Change(state, 10), "present", "an Aura")
end)

H.test("a form in the buff list: one there is on, one missing is off only when its buff was seen before (FRV-985)", function()
    local ns = Load()
    local state = NewForms(ns)
    local group = state.groups[state.entries[1]]
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.eq(group.status, "unknown", "no form in the list: it may have no buff")
    ns.OnReminderCast(state, TRAVEL, nil, 1)
    ns.OnReminderBuffs(state, Buffs({}), 2)
    H.same({ group.status, group.spellID }, { "present", TRAVEL }, "a cast, and no buff of it")
    ns.OnReminderBuffs(state, Buffs({ { CAT, nil, true } }), 3)
    H.same({ group.status, group.spellID, group.source }, { "present", CAT, "read" }, "a buff")
    ns.OnFormChange(state, 3)
    H.eq(group.status, "present", "which explains the change")
    ns.OnReminderBuffs(state, Buffs({}), 4)
    H.same({ group.status, group.offSince }, { "absent", 4 }, "gone")
    ns.SetReminders(state, state.entries, {})
    H.eq(FormLine(ns, state, 12), "missing: You are not in Cat Form", "the seconds outlast a changed setting")
end)

--------------------------------------------------------------------------------
-- Prepared items in the bags (FRV-976)
--------------------------------------------------------------------------------

H.test("items: none, few, enough, several added up, a hidden count, who knows none of the spells (FRV-976)", function()
    local ns = Load()
    local CREATE, STONE, STONE_2 = 6201, 5512, 19004
    local function Stones(more)
        local entry = { key = "test", check = "items", items = { STONE, STONE_2 }, spells = { { ids = { CREATE } } }, low = "low",
            texts = { missing = "No stone", expiring = "Few stones ({count} left)" } }
        for key, value in pairs(more or {}) do entry[key] = value or nil end
        return NewTestState(ns, entry)
    end
    local state = Stones()
    local function With(one, two, low)
        return (Say(ns, state, { items = { [STONE] = one, [STONE_2] = two } }, { low = low or 3 }))
    end
    H.same({ With(0, 0), With(1, 0), With(0, 1), With(1, 1), With(1, 2), With(20, 0) }, { "missing: No stone",
        "expiring: Few stones (1 left)", "expiring: Few stones (1 left)", "expiring: Few stones (2 left)", "", "" }, "added up")
    H.same({ With(1, 0, 1), With(0, 0, 1), With(9, 0, 10), With(10, 0, 10) }, { "", "missing: No stone",
        "expiring: Few stones (9 left)", "" }, "the option's bounds")
    H.same({ With(nil, 0), With(0, nil), With(nil, nil) }, { "", "", "" }, "a hidden count: unknown")
    H.eq(Say(ns, state, {}, { low = 3 }), "", "never read")
    H.eq(select(3, Say(ns, state, { items = { [STONE] = 0, [STONE_2] = 0 } }, { low = 3 })).spellID, true, "about the known spell")
    H.eq(next(state.byID), nil, "no buff of its spells is followed")

    state = Stones({ low = false })
    H.same({ With(1, 0), With(0, 0) }, { "", "missing: No stone" }, "without a number: only none")
    ns.ReadLearned(state, function(spellID) return spellID == CREATE end)
    H.eq(With(0, 0), "missing: No stone", "who knows the spell")
    ns.ReadLearned(state, function() return false end)
    H.eq(With(0, 0), "", "who knows none has no reminder")
end)

H.test("items: what is used up in a fight stays quiet until it is over (FRV-976)", function()
    local ns = Load()
    local GEM = 5514
    local function Line(isQuiet, count, before, inCombat)
        local state = NewTestState(ns, { key = "test", check = "items", items = { GEM }, quietWhenUsed = isQuiet, low = "low",
            texts = { missing = "No gem", expiring = "Few gems" } })
        return (Say(ns, state, { items = { [GEM] = count }, itemsAtStart = before and { [GEM] = before }, inCombat = inCombat },
            { low = 3 }))
    end
    H.eq(Line(true, 0, 0, true), "missing: No gem", "none at the start of the fight")
    H.eq(Line(true, 0, 1, true), "", "used up in it")
    H.eq(Line(true, 0, 1, false), "missing: No gem", "after it")
    H.eq(Line(true, 0, nil, true), "", "not known how many there were, as after a /reload in the fight")
    H.eq(Line(true, 1, 2, true), "", "few left, used in it")
    H.eq(Line(true, 1, 2, false), "expiring: Few gems", "after it")
    H.eq(Line(false, 0, 1, true), "missing: No gem", "one that does not ask for it")
end)

--------------------------------------------------------------------------------
-- The Priest (FRV-977), Inner Fire and Shadowguard by their charges (FRV-978)
--------------------------------------------------------------------------------

local FORTITUDE, FORTITUDE_6, PRAYER, INNER_FIRE, INNER_FIRE_6, SHADOWGUARD, SHADOWFORM = 1243, 10938, 21564, 588, 10952, 18137, 15473
local PRIEST_NAMES = { [FORTITUDE] = "Power Word: Fortitude", [FORTITUDE_6] = "Power Word: Fortitude",
    [PRAYER] = "Prayer of Fortitude", [INNER_FIRE] = "Inner Fire", [INNER_FIRE_6] = "Inner Fire",
    [SHADOWGUARD] = "Shadowguard", [SHADOWFORM] = "Shadowform" }

-- The Priest's lines at a time in a fight with an enemy, and when they change; more: other facts
local function PriestLines(ns, state, now, more)
    local facts = { now = now, warnBefore = 60, inCombat = true, hasEnemy = true, options = Options(ns),
        GetTracked = Tracked("unknown") }
    for key, value in pairs(more or {}) do facts[key] = value end
    local lines, changesAt = ns.ListReminderLines(state, facts)
    local texts = {}
    for index, line in ipairs(lines) do texts[index] = ns.DescribeReminder(line, function(id) return PRIEST_NAMES[id] end) end
    return texts, changesAt
end

H.test("Fortitude: from any Priest, a Prayer cast on anybody; the missing line names the Priest's own spell (FRV-977)", function()
    local ns = Load()
    local state = NewState(ns, "priestFortitude")
    local MISSING = "You don't have an active Power Word: Fortitude"
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.same(PriestLines(ns, state, 0), { MISSING }, "none")
    ns.OnReminderBuffs(state, Buffs({ { FORTITUDE_6, 3600, false, 3600 } }), 0)
    H.same({ PriestLines(ns, state, 0) }, { {}, 3540 }, "another Priest's")
    H.same(PriestLines(ns, state, 3540), { "Refresh your Power Word: Fortitude before it expires" }, "a minute left")
    ns.OnReminderBuffs(state, Buffs({ { PRAYER, 3600, false, 3600 } }), 0)
    H.same(PriestLines(ns, state, 3540), { "Refresh your Prayer of Fortitude before it expires" }, "a Prayer that runs out")
    H.same(PriestLines(ns, state, 3600), { MISSING }, "gone: a Prayer he may not know is not what he misses")

    ns.OnReminderCast(state, FORTITUDE, "other", 3601)
    H.same(PriestLines(ns, state, 3601), { MISSING }, "Fortitude for somebody else")
    ns.OnReminderCast(state, PRAYER, "other", 3602)
    H.same(PriestLines(ns, state, 3602), {}, "a Prayer on somebody else lands on the group")
    ns.OnReminderDeath(state, 3610)
    ns.OnReminderCast(state, PRAYER, "self", 3611)
    H.same({ PriestLines(ns, state, 3611) }, { {}, 3611 + 3540 }, "a Prayer on himself")
end)

H.test("Shadowform: off before the fight, within the pause, past it, back on, no enemy, no talent, a hidden bar (FRV-977)", function()
    local ns = Load()
    local LINE = "You don't have an active Shadowform"
    local function Bar(isActive) return { { spellID = SHADOWFORM, isActive = isActive } } end
    local function New(isKnown)
        local state = NewState(ns, "priestShadowform")
        ns.ReadLearned(state, function(spellID) return isKnown ~= false and spellID == SHADOWFORM end)
        return state
    end
    local state = New()
    H.same(PriestLines(ns, state, 50), {}, "never read: unknown")
    ns.OnStanceBar(state, Bar(true), 60)
    H.same(PriestLines(ns, state, 99), {}, "in it")
    ns.OnStanceBar(state, Bar(false), 100)
    H.same({ PriestLines(ns, state, 107.9) }, { {}, 108 }, "a heal: within the 8 seconds")
    ns.OnStanceBar(state, Bar(true), 107.9)
    H.same(PriestLines(ns, state, 120), {}, "and back into it")
    ns.OnStanceBar(state, Bar(false), 200)
    H.same(PriestLines(ns, state, 203, { options = Options(ns, { priestShadowformDelay = 3 }) }), { LINE }, "his own number")
    H.same(PriestLines(ns, state, 208), { LINE }, "past them")
    H.same(PriestLines(ns, state, 300, { inCombat = false }), {}, "never out of a fight")
    H.same(PriestLines(ns, state, 300, { hasEnemy = false }), {}, "nor without an enemy")
    H.same(PriestLines(ns, state, 300), { LINE }, "forgotten before the fight: at its start")
    ns.OnReminderCast(state, SHADOWFORM, nil, 301)
    H.same(PriestLines(ns, state, 301), {}, "cast")

    -- a bar that hides it: the cast tells that it is on, leaving it is not seen
    ns.OnStanceBar(state, { {} }, 310)
    ns.OnFormChange(state, 310)
    H.same({ PriestLines(ns, state, 400) }, { {} }, "left with a hidden bar: unknown")
    -- a client whose bar has no Shadowform: its buff tells, once it was seen
    ns.OnReminderBuffs(state, Buffs({ { SHADOWFORM, nil, true } }), 410)
    ns.OnReminderBuffs(state, Buffs({}), 420)
    H.same({ PriestLines(ns, state, 427), PriestLines(ns, state, 428) }, { {}, { LINE } }, "by its buff out of a fight")
    ns.OnReminderBuffs(state, Buffs({}), 430)
    ns.OnFormChange(state, 430)
    H.same(PriestLines(ns, state, 430), { LINE }, "a form change that its missing buff explains")
    ns.OnReminderCast(state, SHADOWFORM, nil, 440)
    ns.OnReminderBuffs(state, Buffs({}, true), 450)
    ns.OnFormChange(state, 450)
    H.same({ PriestLines(ns, state, 470) }, { {} }, "left in a fight, its buff hidden: unknown")
    ns.OnReminderBuffs(state, Buffs({}), 480)
    H.same({ PriestLines(ns, state, 487), PriestLines(ns, state, 488) }, { {}, { LINE } }, "and known again after it")

    state = New(false)
    ns.OnStanceBar(state, Bar(false), 0)
    H.same({ PriestLines(ns, state, 100) }, { {} }, "without the talent")
end)

H.test("Inner Fire: few charges, hits in a fight, a cast, death, a count nobody knows (FRV-978)", function()
    local ns = Load()
    local options = Options(ns)
    local function Hit(state, count, isPhysical, isShown)
        for _ = 1, count do ns.OnReminderHit(state, options, isPhysical ~= false, function() return isShown == true end, 10) end
    end
    local MISSING = "You don't have an active Inner Fire"
    local state = NewState(ns, "priestInnerFire")
    ns.OnReminderBuffs(state, Buffs({ { INNER_FIRE_6, 500, true, 600, 5 } }), 1)
    H.same({ PriestLines(ns, state, 1) }, { {}, 440 }, "5 left: enough")
    ns.OnReminderBuffs(state, Buffs({ { INNER_FIRE_6, 500, true, 600, 4 } }), 2)
    H.same(PriestLines(ns, state, 2, { inCombat = false }), { "Refresh your Inner Fire (4 charges left)" }, "before a pull")
    H.same(PriestLines(ns, state, 440), { "Refresh your Inner Fire before it expires" }, "its time first")
    ns.OnReminderCast(state, INNER_FIRE_6, nil, 5)
    H.same(PriestLines(ns, state, 5), {}, "a cast removes it")
    Hit(state, 5, false)
    Hit(state, 5, true, true)
    Hit(state, 15)
    H.same(PriestLines(ns, state, 11), {}, "spells and readable hits count nothing: 15 of 20 used")
    Hit(state, 1)
    H.same(PriestLines(ns, state, 11), { "Refresh your Inner Fire (4 charges left)" }, "16")
    Hit(state, 3)
    H.same(PriestLines(ns, state, 11), { "Refresh your Inner Fire (1 charge left)" }, "19")
    Hit(state, 1)
    H.same(PriestLines(ns, state, 11), { MISSING }, "used up")
    ns.OnReminderCast(state, INNER_FIRE, nil, 12)
    H.same({ PriestLines(ns, state, 12) }, { {}, 552 }, "a cast in the fight")

    -- Improved Inner Fire: what a fresh buff showed is the full set from then on
    ns.OnReminderBuffs(state, Buffs({ { INNER_FIRE_6, 700, true, 600, 32 } }), 100)
    ns.OnReminderCast(state, INNER_FIRE_6, nil, 200)
    Hit(state, 31)
    H.same(PriestLines(ns, state, 201), { "Refresh your Inner Fire (1 charge left)" }, "32 charges")
    ns.OnReminderDeath(state, 202)
    H.same(PriestLines(ns, state, 202), { MISSING }, "death")

    ns.OnReminderBuffs(state, Buffs({ { INNER_FIRE_6, 900, true, 600 } }), 303)
    Hit(state, 40)
    H.same({ PriestLines(ns, state, 304) }, { {}, 840 }, "a count nobody knows: by its time alone")
end)

H.test("Shadowguard: 3 charges, any hit takes one, no line for few of them (FRV-978)", function()
    local ns = Load()
    local options = Options(ns)
    local state = NewState(ns, "priestShadowguard")
    ns.OnReminderCast(state, SHADOWGUARD, nil, 0)
    local function Hit(isPhysical)
        ns.OnReminderHit(state, options, isPhysical, function() return false end, 1)
        return (PriestLines(ns, state, 1))
    end
    H.same({ Hit(true), Hit(false) }, { {}, {} }, "a melee hit, a spell: one left, and no line")
    H.same(Hit(true), { "You don't have an active Shadowguard" }, "the third")
    ns.OnReminderCast(state, SHADOWGUARD, nil, 2)
    H.same(PriestLines(ns, state, 2), {}, "cast again")
end)

H.test("a hit by a spell: absorbed counts, resisted, physical and no school do not; who can have cast it (FRV-1353)", function()
    local ns = Load()
    for _, case in ipairs({ { "WOUND", "", 16, true }, { "WOUND", "CRITICAL", 4, true }, { "WOUND", "ABSORB", 32, true },
        { "ABSORB", "", 16, true }, { "WOUND", "RESIST", 16, false }, { "RESIST", "", 16, false }, { "MISS", "", 16, false },
        { "HEAL", "", 2, false }, { "WOUND", "", 1, false }, { "WOUND", "ABSORB", 1, false }, { "WOUND", "", 0, false } }) do
        H.eq(ns.IsSpellHit(case[1], case[2], case[3]), case[4], table.concat({ case[1], case[2], case[3] }, " "))
    end
    H.eq(ns.IsHitTaken("WOUND", "ABSORB"), false, "Inner Fire's rule is another one")
    for _, case in ipairs({ { {}, true }, { { {} }, true }, { { { hasMana = false } }, false },
        { { { hasMana = false }, { hasMana = true } }, true }, { { { hasMana = false }, {} }, true },
        { { { hasMana = false }, { hasMana = false } }, false } }) do
        H.eq(ns.MayHaveMana(case[1]), case[2], #case[1] .. " enemies")
    end
end)

H.test("Feedback: for some seconds after a hit, while it is ready; its highest rank, gone with the cast (FRV-1353)", function()
    local ns = Load()
    local state, isReady, asked = NewState(ns, "priestFeedback"), true, nil
    state.knows = { [13896] = true, [19271] = true }
    local function At(now, hitAt, seconds)
        return PriestLines(ns, state, now, { spellHitAt = hitAt, options = Options(ns, { priestFeedbackSeconds = seconds }),
            IsSpellReady = function(spellID) asked = spellID return isReady end })
    end
    local LINE = { "Cast Feedback (Humans)" } -- the client tells no name here
    H.same({ At(10) }, { {} }, "never hit: no line, nothing to wait for")
    H.same({ At(10, 10) }, { LINE, 10.5 }, "hit")
    H.eq(asked, 19271, "the highest rank is asked for")
    H.same({ At(14.9, 10) }, { LINE, 15 }, "to the end")
    H.same({ At(15, 10) }, { {} }, "5 s later")
    H.same({ At(11.9, 10, 2), At(12, 10, 2) }, { LINE, {} }, "his own 2 s")
    isReady = false
    H.same({ At(11, 10) }, { {}, 11.5 }, "not ready: looked at again")
    isReady = nil
    H.same({ At(11, 10) }, { {}, 11.5 }, "not known")
    isReady = true
    ns.OnReminderCast(state, 19271, nil, 11)
    H.same(At(11, 11), {}, "cast, although the client still calls it ready")
    ns.OnReminderDeath(state, 12)
    H.same(At(12), {}, "dead")
    state.learned = {}
    H.same(At(12, 12), {}, "not learned")
    H.eq(ns.DescribeUnlearnedReminder(Entry(ns, "priestFeedback"), function() return false end),
        "Your character has not learned Feedback yet.", "what the card says")
end)

H.test("the samples: only the kinds a class has; a Priest and a Mage have nothing wrong to show (FRV-977, FRV-979)", function()
    local ns = Load()
    local function Kinds(class)
        local kinds = {}
        for index, line in ipairs(ns.AddSampleLines({}, class)) do kinds[index] = line.kind end
        return table.concat(kinds, " ")
    end
    H.same({ Kinds("PRIEST"), Kinds("MAGE"), Kinds("HUNTER"), Kinds("WARLOCK"), Kinds("ROGUE"),
        Kinds("SHAMAN"), Kinds("MONK"), Kinds("WARRIOR"), Kinds("DRUID") }, { "missing expiring", "missing expiring", "missing wrong expiring", "missing wrong expiring", "missing wrong expiring",
        "missing wrong expiring", "missing wrong expiring", "missing wrong expiring", "missing wrong expiring" }, "per class")
end)

--------------------------------------------------------------------------------
-- The Mage's buffs and Ice Barrier (FRV-979), the mana gem (FRV-980)
--------------------------------------------------------------------------------

local INTELLECT, BRILLIANCE, FROST_ARMOR, ICE_ARMOR, ICE_ARMOR_2, MAGE_ARMOR, ICE_BARRIER = 1459, 23028, 168, 7302, 7320, 6117, 11426
local AGATE_SPELL, JADE_SPELL, CITRINE_SPELL, RUBY_SPELL = 759, 3552, 10053, 10054
local AGATE, JADE, CITRINE, RUBY = 5514, 5513, 8007, 8008
local MAGE_NAMES = { [INTELLECT] = "Arcane Intellect", [BRILLIANCE] = "Arcane Brilliance", [FROST_ARMOR] = "Frost Armor",
    [ICE_ARMOR] = "Ice Armor", [ICE_ARMOR_2] = "Ice Armor", [MAGE_ARMOR] = "Mage Armor", [ICE_BARRIER] = "Ice Barrier" }
local ITEM_NAMES = { [JADE] = "Mana Jade", [CITRINE] = "Mana Citrine", [RUBY] = "Mana Ruby" }

-- A Mage who knows these spells, with the reminder on
local function NewMage(ns, key, options, ...)
    local known, state = {}, ns.NewReminderState()
    for _, spellID in ipairs({ ... }) do known[spellID] = true end
    ns.SetReminders(state, { Entry(ns, key) }, Options(ns, options))
    ns.ReadLearned(state, function(spellID) return known[spellID] == true end)
    return state
end

-- The Mage's one line at a time in a fight with an enemy, "" without one, and when that changes; more: other facts
local function MageLine(ns, state, now, more)
    local facts = { now = now, warnBefore = 60, inCombat = true, hasEnemy = true, options = Options(ns),
        GetTracked = Tracked("unknown") }
    for key, value in pairs(more or {}) do facts[key] = value end
    local lines, changesAt = ns.ListReminderLines(state, facts)
    H.eq(#lines < 2, true, "one line at most")
    return lines[1] and ns.DescribeReminder(lines[1], function(id) return MAGE_NAMES[id] end,
        function(id) return ITEM_NAMES[id] end) or "", changesAt, lines[1]
end

H.test("Arcane Intellect: from any Mage, Brilliance cast on anybody; the line names the Mage's own spell (FRV-979)", function()
    local ns = Load()
    local state = NewMage(ns, "mageArcaneIntellect", nil, INTELLECT)
    local MISSING = "You don't have an active Arcane Intellect"
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.eq(MageLine(ns, state, 0), MISSING, "none")
    ns.OnReminderBuffs(state, Buffs({ { BRILLIANCE, 3600, false, 3600 } }), 0)
    H.same({ MageLine(ns, state, 0) }, { "", 3540 }, "another Mage's Brilliance")
    H.eq(MageLine(ns, state, 3540), "Refresh your Arcane Brilliance before it expires", "a minute before its end")
    H.eq(MageLine(ns, state, 3600), MISSING, "ran out: about the spell this Mage knows")
    ns.OnReminderCast(state, INTELLECT, "other", 3600)
    H.eq(MageLine(ns, state, 3600), MISSING, "cast on somebody else")
    ns.OnReminderCast(state, BRILLIANCE, "other", 3600)
    H.eq(MageLine(ns, state, 3600), "", "a Brilliance on somebody else lands on the group")
    ns.OnReminderCast(state, INTELLECT, "self", 3601)
    H.same({ MageLine(ns, state, 3601) }, { "", 3601 + 3540 }, "an hour from the cast")
end)

H.test("Armor I want: any of them, or one kind also beside the other; the line names what the Mage knows (FRV-979)", function()
    local ns = Load()
    local NONE, NO_FROST, NO_ICE, NO_MAGE = "You don't have an active Armor", "You don't have an active Frost Armor",
        "You don't have an active Ice Armor", "You don't have an active Mage Armor"
    -- the line without a buff and with each one on, for a choice and what the Mage knows
    local function Each(choice, ...)
        local list = {}
        for index, spellID in ipairs({ 0, FROST_ARMOR, ICE_ARMOR_2, MAGE_ARMOR }) do
            local state = NewMage(ns, "mageArmor", { mageArmor = choice }, ...)
            ns.OnReminderBuffs(state, Buffs(spellID > 0 and { { spellID, 1800, true, 1800 } } or {}), 0)
            list[index] = MageLine(ns, state, 0)
        end
        return list
    end
    H.same(Each("any", FROST_ARMOR), { NONE, "", "", "" }, "Any")
    H.same(Each("ice", FROST_ARMOR), { NO_FROST, "", "", NO_FROST }, "Frost or Ice Armor before Ice Armor is learned")
    H.same(Each("ice", FROST_ARMOR, ICE_ARMOR_2, MAGE_ARMOR), { NO_ICE, "", "", NO_ICE }, "and once it is, whatever its rank")
    H.same(Each("mage", FROST_ARMOR, MAGE_ARMOR), { NO_MAGE, NO_MAGE, NO_MAGE, "" }, "Mage Armor")
    H.same(Each("mage", FROST_ARMOR), { "", "", "", "" }, "one not learned yet")
    H.same(Each("any"), { "", "", "", "" }, "a Mage who knows none")

    local state = NewMage(ns, "mageArmor", { mageArmor = "mage" }, ICE_ARMOR, MAGE_ARMOR)
    ns.OnReminderCast(state, MAGE_ARMOR, "self", 0)
    H.same({ MageLine(ns, state, 0) }, { "", 1740 }, "cast in a fight: half an hour")
    H.eq(MageLine(ns, state, 1740), "Refresh your Mage Armor before it expires", "a minute before its end")
    ns.OnReminderCast(state, ICE_ARMOR, "self", 1750)
    H.eq(MageLine(ns, state, 1750), NO_MAGE, "the other one takes its place")
end)

H.test("Ice Barrier: only in a fight with an enemy, by its tracking, after 1.5 s, once learned (FRV-979)", function()
    local ns = Load()
    local state = NewMage(ns, "mageIceBarrier", nil, ICE_BARRIER)
    local NO_BARRIER = "You don't have an active Ice Barrier"
    local asked
    local over = { GetTracked = function(key) asked = key return "absent" end }
    H.same({ MageLine(ns, state, 10, over) }, { "", 11.5 }, "its bar is over: gone just now")
    H.eq(asked, "mageIceBarrier", "the tracking of its own bar")
    H.eq(MageLine(ns, state, 11.5, over), NO_BARRIER, "for 1.5 s")
    H.same({ MageLine(ns, state, 12, { GetTracked = Tracked("present", 72) }) }, { "", 72 }, "its bar runs")
    for what, facts in pairs({ ["outside a fight"] = { inCombat = false }, ["no enemy"] = { hasEnemy = false },
        ["not known"] = { GetTracked = Tracked("unknown") } }) do
        facts.GetTracked = facts.GetTracked or over.GetTracked
        MageLine(ns, state, 80, facts)
        H.eq(MageLine(ns, state, 90, facts), "", what)
    end
    local untalented = NewMage(ns, "mageIceBarrier", nil, INTELLECT)
    MageLine(ns, untalented, 0, over)
    H.eq(MageLine(ns, untalented, 10, over), "", "a Mage without the talent")
    over.hasSealHelper = true
    MageLine(ns, state, 100, over)
    H.eq(MageLine(ns, state, 110, over), NO_BARRIER, "the seals' text has no say in it")
end)

H.test("the mana gem: the one of the best spell the Mage knows counts, a lesser one does not (FRV-980)", function()
    local ns = Load()
    local entry = Entry(ns, "mageManaGem")
    -- the line with these gems in the bags
    local function With(state, bags, more)
        local facts = { items = { [AGATE] = 0, [JADE] = 0, [CITRINE] = 0, [RUBY] = 0 } }
        for itemID, count in pairs(bags) do facts.items[itemID] = count or nil end
        for key, value in pairs(more or { inCombat = false }) do facts[key] = value end
        return MageLine(ns, state, 0, facts)
    end
    local ruby = NewMage(ns, "mageManaGem", nil, AGATE_SPELL, JADE_SPELL, CITRINE_SPELL, RUBY_SPELL)
    H.eq(With(ruby, { [CITRINE] = 1 }), "You have no Mana Ruby", "a Citrine and no Ruby")
    H.eq(With(ruby, { [RUBY] = 1 }), "", "conjured")
    local _, _, line = With(ruby, {})
    H.same({ line.spellID, line.item }, { RUBY_SPELL, RUBY }, "about the spell that makes it")
    for _, case in ipairs({ { { AGATE_SPELL, JADE_SPELL, CITRINE_SPELL }, "You have no Mana Citrine", CITRINE },
        { { AGATE_SPELL, JADE_SPELL }, "You have no Mana Jade", JADE },
        { { AGATE_SPELL }, "You have no mana gem", AGATE } }) do
        local state = NewMage(ns, "mageManaGem", nil, unpack(case[1]))
        H.eq(With(state, {}), case[2], "the best of " .. #case[1] .. " spells; without a name from the client a general one")
        H.eq(With(state, { [case[3]] = 1 }), "", "in the bags")
    end
    H.eq(With(NewMage(ns, "mageManaGem", nil, INTELLECT), {}), "", "a Mage who knows none of the spells")
    H.eq(With(ruby, { [RUBY] = false }), "", "a hidden count")
    H.eq(With(ruby, { [CITRINE] = false }), "You have no Mana Ruby", "a hidden count of a gem that does not count")
    H.eq(With(ruby, {}, { items = false }), "", "never read")

    H.eq(With(ruby, {}, { itemsAtStart = { [RUBY] = 1 } }), "", "used in the fight")
    H.eq(With(ruby, {}, { itemsAtStart = { [RUBY] = 1 }, inCombat = false }), "You have no Mana Ruby", "after it")
    H.eq(With(ruby, {}, { itemsAtStart = { [RUBY] = 0, [CITRINE] = 1 } }), "You have no Mana Ruby", "none at its start")
    H.eq(With(ruby, {}), "You have no Mana Ruby", "out of a fight")

    local function Known(...)
        local known = {}
        for _, spellID in ipairs({ ... }) do known[spellID] = true end
        return function(spellID) return known[spellID] == true end
    end
    H.eq(ns.DescribeUnlearnedReminder(entry, Known(INTELLECT)), "Your character has not learned a Conjure Mana spell yet.",
        "what stands beside its checkbox")
    H.eq(ns.DescribeUnlearnedReminder(entry, Known(AGATE_SPELL)), nil, "one is enough")
    H.eq(ns.DescribeUnlearnedReminder(Entry(ns, "mageIceBarrier"), Known()), "Your character has not learned Ice Barrier yet.",
        "without a noun the name")
end)

--------------------------------------------------------------------------------
-- The Warlock's armor, demon, Soul Link and Demonic Sacrifice (FRV-981)
--------------------------------------------------------------------------------

local DEMON_SKIN, DEMON_ARMOR, DEMON_ARMOR_2, FEL_ARMOR = 687, 706, 1086, 403619
local IMP, VOIDWALKER, SUCCUBUS, INCUBUS, FELHUNTER = 688, 697, 712, 713, 691
local SACRIFICE, SHADOW, STAMINA, FIRE, ENERGY, PACT = 18788, 18789, 18790, 18791, 18792, 425464
local SOUL_LINK, SOUL_LINK_BUFF = 19028, 25228
local NO_DEMON, NO_LINK, NO_SACRIFICE = "You don't have an active Demon", "You don't have an active Soul Link",
    "You don't have an active Demonic Sacrifice"
local WARLOCK_NAMES = { [DEMON_SKIN] = "Demon Skin", [DEMON_ARMOR] = "Demon Armor", [DEMON_ARMOR_2] = "Demon Armor",
    [FEL_ARMOR] = "Fel Armor", [SOUL_LINK] = "Soul Link", [SOUL_LINK_BUFF] = "Soul Link", [1237152] = "Spellstone",
    [758] = "Firestone" }

-- The GUID of a pet with this creature ID
local function PetGUID(creatureID, spawn)
    return "Pet-0-4469-0-71-" .. creatureID .. "-0" .. (spawn or 1) .. "00000001"
end

-- A Warlock who knows these spells, with these reminders on, and what follows his pet. Its functions:
--   Pet(status, creatureID, spawn)   the client tells of a pet ("alive", "dead", "none"), its GUID hidden without an ID
--   Cast(spellID)                    he cast it
--   Buffs(...)                       his buffs, all shown: { spellID, expires, isOwn, duration } each
--   Say(more)                        the lines now, joined, and when they change; Later(more): the same 2 seconds later
local function NewWarlock(ns, keys, options, ...)
    local known, entries, state = {}, {}, ns.NewReminderState()
    for _, spellID in ipairs({ ... }) do known[spellID] = true end
    for index, key in ipairs(keys) do entries[index] = Entry(ns, key) end
    options = Options(ns, options)
    ns.SetReminders(state, entries, options)
    ns.ReadLearned(state, function(spellID) return known[spellID] == true end)
    local lock = { state = state, pet = ns.NewPetState(), now = 1000, talent = false }
    function lock.Pet(status, creatureID, spawn)
        local before = lock.pet.status
        ns.OnPetRead(lock.pet, status ~= "none", status == "dead")
        if ns.OnDemonRead(lock.pet, before, creatureID and PetGUID(creatureID, spawn), lock.now) then
            ns.OnReminderPetChange(state, lock.now)
        end
    end
    function lock.Cast(spellID)
        local demon = ns.FindSummonedDemon(spellID)
        if demon then
            ns.OnReminderSummon(state, demon, lock.talent, lock.now)
            ns.OnReminderPetChange(state, lock.now)
            ns.OnDemonCast(lock.pet, demon, lock.now)
        end
        ns.OnReminderCast(state, spellID, nil, lock.now)
    end
    function lock.Buffs(...) ns.OnReminderBuffs(state, Buffs({ ... }), lock.now) end
    function lock.Say(more)
        local facts = { now = lock.now, warnBefore = 60, inCombat = true, hasEnemy = true, options = options, pet = lock.pet,
            combatStartedAt = 0, HasTalent = function(spellID) H.eq(spellID, PACT, "the talent asked for") return lock.talent end }
        for key, value in pairs(more or {}) do facts[key] = value end
        local lines, changesAt = ns.ListReminderLines(state, facts)
        local texts = {}
        for index, line in ipairs(lines) do
            texts[index] = ns.DescribeReminder(line, function(id) return WARLOCK_NAMES[id] end, function() end)
        end
        return table.concat(texts, ", "), changesAt, lines[1]
    end
    function lock.Later(more)
        lock.Say(more)
        lock.now = lock.now + 2
        return lock.Say(more)
    end
    return lock
end

H.test("the Warlock's armor: any counts, a missing one is called by the best he knows (FRV-981)", function()
    local ns = Load()
    local function Missing(...)
        local lock = NewWarlock(ns, { "warlockArmor" }, nil, ...)
        lock.Buffs({ DEMON_SKIN, lock.now + 1800, true, 1800 })
        H.eq(lock.Say(), "", "Demon Skin is on")
        lock.Buffs()
        return (lock.Say())
    end
    H.same({ Missing(DEMON_SKIN), Missing(DEMON_SKIN, DEMON_ARMOR), Missing(DEMON_SKIN, DEMON_ARMOR, FEL_ARMOR) },
        { "You don't have an active Demon Skin", "You don't have an active Demon Armor", "You don't have an active Fel Armor" },
        "whatever was on last")
    local lock = NewWarlock(ns, { "warlockArmor" }, nil, DEMON_SKIN, DEMON_ARMOR)
    lock.Cast(DEMON_ARMOR)
    H.same({ lock.Say() }, { "", 1000 + 1740 }, "cast in a fight: half an hour")
    lock.now = 1000 + 1740
    H.eq(lock.Say(), "Refresh your Demon Armor before it expires", "a minute before its end")
end)

H.test("the demon: none, dead, dismissed, mounted, one of any kind, no Summon spell (FRV-981)", function()
    local ns = Load()
    local lock = NewWarlock(ns, { "warlockDemon" }, nil, IMP)
    lock.Buffs()
    H.eq(lock.Later(), "", "not read yet")
    lock.Pet("none")
    H.same({ lock.Say() }, { "", 1004 }, "none: in 2 s")
    H.eq(lock.Later(), NO_DEMON, "never summoned one")
    H.eq(select(3, lock.Say()).spellID, IMP, "the icon of a Summon spell he knows")
    H.eq(lock.Later({ isMounted = true }), "", "mounted")
    lock.Pet("alive", 416)
    H.eq(lock.Later(), "", "summoned")
    lock.Pet("dead", 416)
    H.eq(lock.Later(), NO_DEMON, "it died")
    lock.Pet("none")
    H.eq(lock.Say(), NO_DEMON, "its body is gone: the same line goes on")
    lock.Pet("alive", 89)
    H.eq(lock.Later(), "", "an Infernal")
    lock.Pet("alive")
    H.eq(lock.Later(), "", "one the client does not name")
    ns.OnPetRead(lock.pet, nil)
    H.eq(lock.Later(), "", "a hidden answer")
    lock = NewWarlock(ns, { "warlockDemon" }, nil, DEMON_SKIN)
    lock.Pet("none")
    H.eq(lock.Later(), "", "he knows no Summon spell")
end)

H.test("the demon given up for Demonic Sacrifice is not missed while its buff lasts (FRV-981)", function()
    local ns = Load()
    local function Sacrificed(hidden)
        local lock = NewWarlock(ns, { "warlockDemon" }, nil, IMP, VOIDWALKER, SACRIFICE)
        lock.Pet("alive", 416)
        if hidden then lock.Cast(SACRIFICE) else lock.Buffs({ SHADOW, lock.now + 7200, true, 7200 }) end
        lock.Pet("none")
        return lock
    end
    for _, isHidden in ipairs({ true, false }) do
        local lock = Sacrificed(isHidden)
        local text, changesAt = lock.Later()
        H.same({ text, changesAt }, { "", 1000 + 7200 }, "on, from the cast in a fight or from the buff")
        lock.now = 1000 + 7200
        H.eq(lock.Later(), NO_DEMON, "two hours later")
        lock = Sacrificed(isHidden)
        ns.OnReminderDeath(lock.state, lock.now)
        H.eq(lock.Later(), NO_DEMON, "he died")
        lock = Sacrificed(isHidden)
        lock.Cast(VOIDWALKER)
        lock.Pet("alive")
        H.eq(lock.Later(), "", "another demon")
        lock.Pet("dead")
        H.eq(lock.Later(), NO_DEMON, "summoning it ended the buff")
    end
    local lock = Sacrificed(false)
    lock.Buffs()
    H.eq(lock.Later(), NO_DEMON, "the buff is gone")

    -- nobody knows whether the buff is on: after a /reload in a fight
    lock = NewWarlock(ns, { "warlockDemon" }, nil, IMP, SACRIFICE)
    lock.Pet("none")
    H.eq(lock.Later(), "", "with Demonic Sacrifice")
    lock = NewWarlock(ns, { "warlockDemon" }, nil, IMP)
    lock.Pet("none")
    H.eq(lock.Later(), NO_DEMON, "without it there is nothing to know")
end)

H.test("Demon I want: another one that is known, by its GUID or the last Summon cast, never a guess (FRV-981)", function()
    local ns = Load()
    H.same({ ns.GetCreatureID(PetGUID(416)), ns.GetCreatureID("Player-1-0A"), ns.GetCreatureID("") }, { 416 }, "a GUID")
    local function With(choice, ...)
        local lock = NewWarlock(ns, { "warlockDemon" }, { warlockDemon = choice }, ...)
        lock.Buffs()
        return lock
    end
    local lock = With("voidwalker", IMP, VOIDWALKER)
    lock.Pet("alive", 416)
    H.eq(lock.Later(), "Summon your Voidwalker", "an Imp")
    local _, _, line = lock.Say()
    H.same({ line.kind, line.spellID }, { "wrong", VOIDWALKER }, "orange, with the icon of its spell")
    lock.Pet("alive")
    H.eq(lock.Say(), "Summon your Voidwalker", "the same Imp, its GUID hidden from now on")
    lock.Pet("alive", 1860, 2)
    H.eq(lock.Later(), "", "the wanted one")
    lock.Pet("alive", 89, 3)
    H.eq(lock.Later(), "", "an Infernal is none of them")
    lock.Pet("none")
    H.eq(lock.Later(), NO_DEMON, "none at all")

    -- in a fight, where the client hides the GUID
    lock = With("voidwalker", IMP, VOIDWALKER)
    lock.Pet("alive")
    H.eq(lock.Later(), "", "after a /reload: nobody knows which")
    lock.Cast(IMP)
    lock.Pet("alive")
    H.eq(lock.Later(), "Summon your Voidwalker", "he summoned an Imp")
    ns.OnDemonCast(lock.pet, nil, lock.now)
    H.eq(lock.Later(), "", "subjugated another one")
    lock.Pet("none")
    lock.Cast(IMP)
    lock.Pet("none")
    lock.Pet("alive")
    H.eq(lock.Later(), "Summon your Voidwalker", "it came a moment after its cast")
    lock.now = lock.now + 60
    lock.Pet("none")
    lock.Pet("alive")
    H.eq(lock.Later(), "", "back without a cast: nobody knows which")

    for _, case in ipairs({ { "any", 416 }, { "succubus", 1863 }, { "succubus", 185317 }, { "imp", 416 }, { "felhunter", 416 } }) do
        lock = With(case[1], IMP, SUCCUBUS)
        lock.Pet("alive", case[2])
        H.eq(lock.Later(), "", case[1] .. " with " .. case[2] .. "; a Felhunter is not learned")
    end
    lock = With("succubus", IMP, INCUBUS)
    lock.Pet("alive", 416)
    H.eq(lock.Later(), "Summon your Succubus or Incubus", "who knows only the Incubus")
end)

H.test("Soul Link: only with a demon out, off once the demon goes or changes, also in a fight (FRV-981)", function()
    local ns = Load()
    local lock = NewWarlock(ns, { "warlockSoulLink" }, nil, SOUL_LINK)
    lock.Buffs()
    lock.Pet("none")
    H.eq(lock.Later(), "", "no demon")
    lock.Pet("alive", 416)
    H.eq(lock.Later(), NO_LINK, "a demon without it")
    lock.Buffs({ SOUL_LINK_BUFF, nil, true })
    H.eq(lock.Later(), "", "shown")
    lock.Pet("alive", 1860, 2)
    H.eq(lock.Later(), NO_LINK, "another demon")
    lock.Buffs({ SOUL_LINK, nil, true })
    H.eq(lock.Later(), "", "shown under the ID of the spell")
    -- in a fight, all hidden
    lock.Pet("dead")
    H.eq(lock.Later(), "", "it died: no line without a demon")
    lock.Pet("none")
    lock.Cast(IMP)
    lock.Pet("alive")
    H.eq(lock.Later(), NO_LINK, "a new demon in the fight")
    lock.Cast(SOUL_LINK)
    H.eq(lock.Later(), "", "cast")
    lock.Cast(IMP)
    lock.Pet("alive")
    H.eq(lock.Later(), NO_LINK, "replaced without a moment between them")
    lock.Pet("none")
    lock.Cast(SOUL_LINK)
    lock.Pet("alive")
    H.eq(lock.Later(), NO_LINK, "a cast without a demon out turns nothing on")
    lock.Pet("alive", 89, 5)
    H.eq(lock.Later(), "", "an Infernal is none of the demons it is for")

    lock = NewWarlock(ns, { "warlockSoulLink" }, nil, SOUL_LINK)
    lock.Pet("alive", 416)
    H.eq(lock.Later(), "", "after a /reload in a fight: not known")
    lock = NewWarlock(ns, { "warlockSoulLink" }, nil, IMP)
    lock.Buffs()
    lock.Pet("alive", 416)
    H.eq(lock.Later(), "", "without the talent")
end)

H.test("Demonic Sacrifice: only with Demonic Pact, whose buff outlives another demon but not the same one (FRV-981)", function()
    local ns = Load()
    local function New(hasPact)
        local lock = NewWarlock(ns, { "warlockDemonicSacrifice" }, nil, IMP, VOIDWALKER, SACRIFICE)
        lock.talent = hasPact
        lock.Buffs()
        return lock
    end
    H.same({ (New(true).Say()), (New(false).Say()), (New(nil).Say()) }, { NO_SACRIFICE, "", "" }, "with the Pact, without, not known")
    for _, spellID in ipairs({ SHADOW, STAMINA, FIRE, ENERGY }) do
        local lock = New(true)
        lock.Buffs({ spellID, lock.now + 7200, true, 7200 })
        H.same({ lock.Say() }, { "", 1000 + 7140 }, "any of the four")
        lock.now = 1000 + 7140
        H.eq(lock.Say(), "Refresh your Demonic Sacrifice before it expires", "a minute before its end")
    end
    local lock = New(true)
    lock.Buffs({ SHADOW, lock.now + 7200, true, 7200 })
    lock.Cast(VOIDWALKER)
    H.eq(lock.Say(), "", "a Voidwalker after the Imp was given up")
    lock.Cast(IMP)
    H.eq(lock.Say(), NO_SACRIFICE, "the Imp again")
    lock.Cast(SACRIFICE)
    H.eq(lock.Say(), "", "given up in a fight")
    lock.Cast(VOIDWALKER)
    H.eq(lock.Say(), "", "nobody knows which one it was")
    H.eq(ns.GetReminderBuff(lock.state, Entry(ns, "warlockDemonicSacrifice"), lock.now).status, "unknown", "so it is unknown")
end)

H.test("the demon on Passive: once the fight has lasted as long as the option says (FRV-981)", function()
    local ns = Load()
    local lock = NewWarlock(ns, { "warlockDemonPassive" }, { warlockCombatDelay = 5 }, IMP)
    lock.Pet("alive", 416)
    lock.pet.isPassive = true
    H.same({ lock.Say({ combatStartedAt = 996 }) }, { "", 1001 }, "4 s into a fight")
    H.eq(lock.Say({ combatStartedAt = 995 }), "Your demon is on Passive", "5 s")
    H.eq(lock.Say({ combatStartedAt = false }), "", "out of a fight")
    lock.pet.isPassive = nil
    H.eq(lock.Say(), "", "hidden")
    lock.pet.isPassive = true
    lock.Pet("dead")
    H.eq(lock.Say(), "", "dead")
end)

--------------------------------------------------------------------------------
-- The Warlock's stones and shards (FRV-982)
--------------------------------------------------------------------------------

local CREATE_HEALTHSTONE, DRAIN_SOUL, CREATE_SOULSTONE, CREATE_SPELLSTONE, CREATE_FIRESTONE = 6201, 1120, 693, 2362, 6366

H.test("Healthstones and Soul Shards: any stone counts, one used in a fight is missed after it, few shards (FRV-982)", function()
    local ns = Load()
    local NO_STONE = "You have no Healthstone"
    local lock = NewWarlock(ns, { "warlockHealthstone" }, nil, CREATE_HEALTHSTONE)
    -- the counts of all its items, with one of them another
    local function Bags(key, itemID, count)
        local items = {}
        for _, id in ipairs(Entry(ns, key).items) do items[id] = 0 end
        if itemID then items[itemID] = count end
        return items
    end
    H.eq(#Entry(ns, "warlockHealthstone").items, 15, "five stones, three of each")
    H.eq(lock.Say({ items = Bags("warlockHealthstone"), inCombat = false }), NO_STONE, "none")
    for _, itemID in ipairs(Entry(ns, "warlockHealthstone").items) do
        H.eq(lock.Say({ items = Bags("warlockHealthstone", itemID, 1), inCombat = false }), "", itemID .. " counts")
    end
    H.eq(lock.Say({ items = Bags("warlockHealthstone"), itemsAtStart = Bags("warlockHealthstone", 5512, 1) }), "", "used up")
    H.eq(lock.Say({ items = Bags("warlockHealthstone"), itemsAtStart = Bags("warlockHealthstone") }), NO_STONE, "none before")
    local hidden = Bags("warlockHealthstone")
    hidden[9421] = nil
    H.eq(lock.Say({ items = hidden, inCombat = false }), "", "a hidden count")

    lock = NewWarlock(ns, { "warlockSoulShards" }, nil, DRAIN_SOUL)
    local function Shards(count) return (lock.Say({ items = Bags("warlockSoulShards", 6265, count),
        itemsAtStart = Bags("warlockSoulShards", 6265, 5) })) end
    H.same({ Shards(0), Shards(1), Shards(2), Shards(3) }, { "You have no Soul Shards", "You are low on Soul Shards (1 left)",
        "You are low on Soul Shards (2 left)", "" }, "also in a fight")
    lock = NewWarlock(ns, { "warlockSoulShards" }, { warlockSoulShardLimit = 1 }, DRAIN_SOUL)
    H.same({ Shards(0), Shards(1) }, { "You have no Soul Shards", "" }, "the option on 1")
    lock = NewWarlock(ns, { "warlockHealthstone", "warlockSoulShards" }, nil, IMP)
    H.eq(lock.Say({ items = Bags("warlockHealthstone") }), "", "neither spell learned")
end)

H.test("the Soulstone's cooldown from the client: a long one on any item, none only when all are loaded (FRV-982)", function()
    local ns = Load()
    local function Read(...)
        local list = {}
        for index, cooldown in ipairs({ ... }) do
            list[index] = { start = cooldown[1] or nil, duration = cooldown[2] or nil, isLoaded = cooldown[3] }
        end
        return ns.ReadSoulstoneEnd(list, 1800, 1000)
    end
    H.eq(Read({ 0, 0, true }, { 500, 1800, true }), 2300, "it runs")
    H.eq(Read({ 0, 0, false }, { 500, 1800, false }), 2300, "also on an item that is not loaded")
    H.eq(Read({ 0, 0, true }, { -300, 1800, true }), 1500, "it began before the computer's last start: below 0")
    H.eq(Read({ 0, 0, true }, { 4294967.296 - 300, 1800, true }), 1500, "or 2^32 ms ahead of the clock")
    H.eq(Read({ 0, 0, true }, { -900, 1800, true }), 0, "over")
    H.eq(Read({ 0, 0, true }, { 50000, 1800, true }), nil, "a time that fits nothing")
    H.eq(Read({ 0, 0, true }, { 0, 0, true }), 0, "none")
    H.eq(Read({ 990, 1.5, true }, { 0, 0, true }), 0, "the global cooldown is none")
    H.eq(Read({ 0, 0, true }, { 0, 0, false }), nil, "one is not loaded")
    H.eq(Read({ 0, 0, true }, { false, false, true }), nil, "a hidden answer")
    H.eq(Read({ 0, 0, true }, { 0, 0, nil }), nil, "hidden whether it is loaded")
end)

H.test("the Soulstone's use saved with the time of day: the rest of it, over, another day's clock, a broken one (FRV-982)", function()
    local ns = Load()
    local function Restore(savedUntil) return ns.RestoreSoulstoneEnd(savedUntil, 1800, 50000, 1000) end
    H.same({ Restore(50600), Restore(51800) }, { 1600, 2800 }, "what is left")
    for _, savedUntil in ipairs({ 50000, 49000, 51801, 0 / 0, "soon", false }) do
        H.eq(Restore(savedUntil), nil, tostring(savedUntil))
    end
    H.eq(Restore(nil), nil, "never used one")
end)

H.test("the Soulstone: in use for 30 minutes from his own use or by the cooldown, missed only in an instance (FRV-982)", function()
    local ns = Load()
    local NO_STONE = "You don't have an active Soulstone"
    local lock = NewWarlock(ns, { "warlockSoulstone" }, nil, CREATE_SOULSTONE)
    local function Say(stone, instanceType) return lock.Say({ soulstone = stone, instanceType = instanceType or "party" }) end
    H.eq(Say({}), "", "nothing seen, nothing readable")
    H.eq(Say({ readUntil = 0 }), NO_STONE, "no cooldown")
    H.same({ Say({ readUntil = 1500 }) }, { "", 1500 }, "after a /reload: it runs")
    H.eq(Say({ readUntil = 1000 }), NO_STONE, "it is over")
    H.same({ Say({ usedUntil = 2800 }) }, { "", 2800 }, "he used one")
    H.same({ Say({ usedUntil = 2800, readUntil = 0 }) }, { "", 2800 }, "whatever the client says")
    H.eq(Say({ usedUntil = 1000 }), NO_STONE, "30 minutes over, nothing readable")
    for instanceType, line in pairs({ raid = NO_STONE, pvp = NO_STONE, none = "", scenario = "" }) do
        H.eq(Say({ readUntil = 0 }, instanceType), line, instanceType)
    end
    H.eq(lock.Say({ soulstone = { readUntil = 0 } }), "", "not known where he is")
    lock = NewWarlock(ns, { "warlockSoulstone" }, nil, IMP)
    H.eq(Say({ readUntil = 0 }), "", "Create Soulstone not learned")
end)

H.test("the weapon's stone: either one, or only the one he wants and can make; its last minute (FRV-982)", function()
    local ns = Load()
    local SPELLSTONE_3, FIRESTONE_1 = 8061, 1803
    local NONE, NO_SPELLSTONE, NO_FIRESTONE = "Your weapon has no Spellstone or Firestone", "Your weapon has no Spellstone",
        "Your weapon has no Firestone"
    -- the line with nothing, another enchant, a Spellstone and a Firestone on the main hand
    local function Each(choice, ...)
        local lock = NewWarlock(ns, { "warlockWeaponStone" }, { warlockStone = choice }, ...)
        local list = {}
        for index, hand in ipairs({ Hand(), Hand({ STONE, 5000 }), Hand({ SPELLSTONE_3, 5000 }), Hand({ FIRESTONE_1, 5000 }) }) do
            list[index] = lock.Say({ weapons = { main = hand, off = Hand() } })
        end
        return list
    end
    H.same(Each("any", CREATE_FIRESTONE), { NONE, NONE, "", "" }, "Any")
    H.same(Each("spellstone", CREATE_SPELLSTONE), { NO_SPELLSTONE, NO_SPELLSTONE, "", NO_SPELLSTONE }, "Spellstone")
    H.same(Each("firestone", CREATE_SPELLSTONE, CREATE_FIRESTONE), { NO_FIRESTONE, NO_FIRESTONE, NO_FIRESTONE, "" }, "Firestone")
    H.same(Each("spellstone", CREATE_FIRESTONE), { "", "", "", "" }, "one he cannot make yet")
    H.same(Each("any", IMP), { "", "", "", "" }, "neither spell learned")

    local lock = NewWarlock(ns, { "warlockWeaponStone" }, nil, CREATE_SPELLSTONE)
    local function Main(hand) return lock.Say({ weapons = { main = hand, off = Hand() } }) end
    H.same({ (Main(NO_WEAPON)), (Main({ counts = true })) }, { "", "" }, "no weapon; hidden what is on it")
    H.same({ Main(Hand({ SPELLSTONE_3, 1061 })) }, { "", 1001 }, "61 s left")
    H.eq(Main(Hand({ SPELLSTONE_3, 1060 })), "Refresh your Spellstone before it expires", "a minute")
    H.eq(Main(Hand({ FIRESTONE_1, 1030 })), "Refresh your Firestone before it expires", "the other one")
    H.eq(Main(Hand({ FIRESTONE_1, 1000 })), NONE, "ran out")
end)

H.test("what the Warlock's reminders need: the spell that makes it is not learned (FRV-982)", function()
    local ns = Load()
    local function Why(key, ...)
        local known = {}
        for _, spellID in ipairs({ ... }) do known[spellID] = true end
        return ns.DescribeUnlearnedReminder(Entry(ns, key), function(spellID) return known[spellID] == true end)
    end
    for key, case in pairs({ warlockHealthstone = { "Create Healthstone", 11730 }, warlockSoulShards = { "Drain Soul", 11675 },
        warlockSoulstone = { "Create Soulstone", 20757 }, warlockWeaponStone = { "Create Spellstone or Create Firestone", 6366 } }) do
        H.eq(Why(key, IMP), "Your character has not learned " .. case[1] .. " yet.", key)
        H.eq(Why(key, case[2]), nil, key .. ": one rank is enough")
    end
    H.eq(Why("warlockDemon"), "Your character has not learned to summon a demon yet.", "any demon")
end)

H.test("\"not learned yet\" goes by the same spells as the lines, for every reminder (FRV-1044)", function()
    local ns = Load()
    local never = {}
    for _, entry in ipairs(ns.REMINDERS) do
        -- the one spell the character knows, false for none
        local ids = { false }
        for _, list in ipairs({ { { ids = entry.needs or {} } }, entry.spells or {}, entry.form and entry.form.right or {} }) do
            for _, spell in ipairs(list) do
                for _, spellID in ipairs(spell.ids) do ids[#ids + 1] = spellID end
            end
        end
        for _, known in ipairs(ids) do
            local function IsKnown(spellID) return spellID == known end
            local state = { entries = { entry }, learned = {}, knows = {}, lastKnows = {} }
            ns.ReadLearned(state, IsKnown)
            H.eq(ns.DescribeUnlearnedReminder(entry, IsKnown) == nil, state.learned[entry] ~= nil, entry.key .. ": " .. tostring(known))
        end
        never[#never + 1] = not ns.DescribeUnlearnedReminder(entry, function() return false end) and entry.key or nil
    end
    H.same(never, { "hunterAmmo", "roguePoison", "warriorShield" }, "the ones that need no spell")
end)

--------------------------------------------------------------------------------
-- The Rogue's poisons (FRV-988), the Shaman's weapon imbue and shield (FRV-991)
--------------------------------------------------------------------------------

local LIGHTNING_SHIELD, LIGHTNING_SHIELD_7, WATER_SHIELD, ROCKBITER_1, WINDFURY_1, FLAMETONGUE_1 = 324, 10432, 408510, 8017, 8232, 8024
local SHAMAN_NAMES = { [LIGHTNING_SHIELD] = "Lightning Shield", [LIGHTNING_SHIELD_7] = "Lightning Shield", [WATER_SHIELD] = "Water Shield" }

-- A character that knows these spells with one of the registry's reminders on; second return: its line at a time, "" without
-- one, when that changes and the line itself. more: other facts
local function NewCharacter(ns, key, options, ...)
    local known, state = {}, ns.NewReminderState()
    for _, spellID in ipairs({ ... }) do known[spellID] = true end
    options = Options(ns, options)
    ns.SetReminders(state, { Entry(ns, key) }, options)
    ns.ReadLearned(state, function(spellID) return known[spellID] == true end)
    return state, function(now, more)
        local facts = { now = now, warnBefore = 60, inCombat = true, hasEnemy = true, options = options, level = 60 }
        for name, value in pairs(more or {}) do facts[name] = value end
        local lines, changesAt = ns.ListReminderLines(state, facts)
        H.eq(#lines < 2, true, "one line at most")
        return lines[1] and ns.DescribeReminder(lines[1], function(id) return SHAMAN_NAMES[id] end) or "", changesAt, lines[1]
    end, options
end

H.test("the Rogue's poisons: every state of the two hands, without and with a poison wanted (FRV-988)", function()
    local ns = Load()
    local GOOD, OTHER, NONE = Hand({ INSTANT, 5000, 60 }), Hand({ CRIPPLING, 5000 }), Hand()
    local SOON, FEW, LAST = Hand({ INSTANT, 1060, 60 }), Hand({ INSTANT, 5000, 9 }), Hand({ INSTANT, 5000, 1 })
    local function Rogue(options)
        local _, Say = NewCharacter(ns, "roguePoison", options)
        return function(main, off) return (Say(1000, { weapons = { main = main, off = off } })) end
    end
    local Any = Rogue()
    H.same({ Any(GOOD, OTHER), Any(OTHER, GOOD), Any(GOOD, NO_WEAPON), Any(NO_WEAPON, NO_WEAPON) }, { "", "", "", "" }, "all is well")
    H.same({ Any(NONE, NONE), Any(NONE, GOOD), Any(GOOD, NONE), Any(Hand({ STONE, 5000 }), GOOD), Any(NONE, NO_WEAPON) }, {
        "You don't have a poison on your weapons", "You don't have a poison on your main hand",
        "You don't have a poison on your off hand", "You don't have a poison on your main hand",
        "You don't have a poison on your main hand" }, "missing")
    H.same({ Any(SOON, SOON), Any(SOON, GOOD), Any(GOOD, SOON) }, { "Refresh the poison on your weapons before it expires",
        "Refresh the poison on your main hand before it expires", "Refresh the poison on your off hand before it expires" },
        "running out")
    H.same({ Any(FEW, GOOD), Any(GOOD, LAST), Any(FEW, LAST), Any(Hand({ INSTANT, 5000, 10 }), GOOD) }, {
        "Refresh the poison on your main hand (9 charges left)", "Refresh the poison on your off hand (1 charge left)",
        "Refresh the poison on your weapons (1 charge left)", "" }, "few charges: under 10")
    H.same({ Any({ counts = true }, GOOD), Any(GOOD, { counts = true }) }, { "", "" }, "hidden what is on it")

    local Wish = Rogue({ roguePoisonMain = "deadlyPoison", roguePoisonOff = "cripplingPoison" })
    local RIGHT = Hand({ DEADLY, 5000, 90 })
    H.same({ Wish(RIGHT, OTHER), Wish(NONE, OTHER), Wish(RIGHT, NONE), Wish(GOOD, OTHER), Wish(RIGHT, GOOD) }, { "",
        "You don't have Deadly Poison on your main hand", "You don't have Crippling Poison on your off hand",
        "Apply Deadly Poison to your main hand", "Apply Crippling Poison to your off hand" }, "one wanted for each hand")
    H.same({ Wish(Hand({ DEADLY, 1030, 90 }), OTHER), Wish(Hand({ DEADLY, 5000, 5 }), OTHER) }, {
        "Refresh the poison on your main hand before it expires", "Refresh the poison on your main hand (5 charges left)" },
        "the wanted one, running out")
    local One = Rogue({ roguePoisonMain = "woundPoison", roguePoisonCharges = 1 })
    H.same({ One(GOOD, GOOD), One(NONE, GOOD), One(Hand({ 703, 5000, 1 }), LAST) }, { "Apply Wound Poison to your main hand",
        "You don't have Wound Poison on your main hand", "" }, "one hand only; no line for few charges with 1")
end)

H.test("the Rogue's poisons count from level 20, and never while the level is not known (FRV-988)", function()
    local ns = Load()
    local state, Say, options = NewCharacter(ns, "roguePoison")
    local entry, NONE = Entry(ns, "roguePoison"), { main = Hand(), off = NO_WEAPON }
    H.same({ (Say(0, { weapons = NONE, level = 19 })), (Say(0, { weapons = NONE, level = 20 })), (Say(0, { weapons = NONE, level = false })) },
        { "", "You don't have a poison on your main hand", "" }, "19, 20, hidden")
    H.same({ ns.WhyNotForCharacter(state, entry, options, 19), ns.WhyNotForCharacter(state, entry, options, nil),
        ns.WhyNotForCharacter(state, entry, options, 20) or "counts" }, { "level", "level", "counts" }, "why")
end)

H.test("a poison the Rogue wants counts from the level he can use it at, until then every poison does (FRV-1110)", function()
    local ns = Load()
    local NONE, GOOD, POOR = Hand(), Hand({ INSTANT, 5000, 60 }), Hand({ INSTANT, 5000, 9 })
    local function At(level, wanted, main, off)
        local _, Say = NewCharacter(ns, "roguePoison", { roguePoisonMain = wanted, roguePoisonOff = wanted })
        return (Say(1000, { weapons = { main = main, off = off }, level = level }))
    end
    for _, case in ipairs({ { "deadlyPoison", "Deadly Poison", 30 }, { "woundPoison", "Wound Poison", 32 },
        { "mindNumbingPoison", "Mind-numbing Poison", 24 } }) do
        local key, name, level = case[1], case[2], case[3]
        H.same({ At(level - 1, key, GOOD, GOOD), At(level - 1, key, NONE, NONE), At(level - 1, key, NONE, GOOD),
            At(level - 1, key, POOR, GOOD) }, { "", "You don't have a poison on your weapons",
            "You don't have a poison on your main hand", "Refresh the poison on your main hand (9 charges left)" },
            name .. " a level too early")
        H.same({ At(level, key, GOOD, GOOD), At(level, key, NONE, NONE), At(level, key, NONE, GOOD) }, {
            "Apply " .. name .. " to your weapons", "You don't have " .. name .. " on your weapons",
            "You don't have " .. name .. " on your main hand" }, name .. " from its level on")
    end
    H.same({ At(20, "instantPoison", NONE, NONE), At(20, "cripplingPoison", GOOD, GOOD), At(19, "instantPoison", NONE, NONE) }, {
        "You don't have Instant Poison on your weapons", "Apply Crippling Poison to your weapons", "" }, "the first ones, from 20")
    for _, key in ipairs(Entry(ns, "roguePoison").weapon.families) do
        for _, family in ipairs(ns.COATINGS) do
            H.eq(family.key ~= key or type(family.minLevel) == "number", true, key .. ": its level")
        end
    end
end)

H.test("the Shaman's weapon imbue: both hands, one wanted for both, one not learned, no charges (FRV-991)", function()
    local ns = Load()
    local FLAMETONGUE = 5
    local NONE, FLAME, WIND = Hand(), Hand({ FLAMETONGUE, 5000 }), Hand({ WINDFURY, 5000 })
    local function Shaman(choice, ...)
        local _, Say = NewCharacter(ns, "shamanImbue", { shamanImbue = choice }, ...)
        return function(main, off) return (Say(1000, { weapons = { main = main, off = off } })) end
    end
    local Any = Shaman("any", ROCKBITER_1)
    H.same({ Any(FLAME, WIND), Any(NONE, NO_WEAPON), Any(FLAME, NONE), Any(NONE, NONE), Any(Hand({ INSTANT, 5000 }), NO_WEAPON) }, { "",
        "You don't have a weapon imbue on your main hand", "You don't have a weapon imbue on your off hand",
        "You don't have a weapon imbue on your weapons", "You don't have a weapon imbue on your main hand" }, "Any")
    H.same({ Any(Hand({ WINDFURY, 1060 }), NO_WEAPON), Any(Hand({ WINDFURY, 1061 }), NO_WEAPON), Any(Hand({ WINDFURY, 5000, 1 }), NO_WEAPON) },
        { "Refresh your Windfury Weapon before it expires", "", "" }, "its last minute; charges are none of it")
    local Windfury = Shaman("windfuryWeapon", ROCKBITER_1, WINDFURY_1)
    H.same({ Windfury(WIND, WIND), Windfury(NONE, NO_WEAPON), Windfury(FLAME, WIND), Windfury(FLAME, FLAME) }, { "",
        "You don't have Windfury Weapon on your main hand", "Switch to Windfury Weapon on your main hand",
        "Switch to Windfury Weapon on your weapons" }, "Windfury Weapon")
    local Early = Shaman("windfuryWeapon", ROCKBITER_1, FLAMETONGUE_1)
    H.same({ Early(NONE, NO_WEAPON), Early(FLAME, NO_WEAPON) }, { "", "" }, "one not learned yet")
    H.eq(Shaman("any", LIGHTNING_SHIELD)(NONE, NO_WEAPON), "", "a Shaman without any imbue")
    H.eq(ns.DescribeUnlearnedReminder(Entry(ns, "shamanImbue"), function() return false end),
        "Your character has not learned a weapon imbue yet.", "what stands beside its checkbox")
end)

H.test("the Shaman's shield: only with Water Shield unless the option is on, either one counts, its last charge (FRV-991)", function()
    local ns = Load()
    local NO_WATER, NO_LIGHTNING = "You don't have an active Water Shield", "You don't have an active Lightning Shield"
    local function Without(options, ...)
        local state, Say = NewCharacter(ns, "shamanShield", options, ...)
        ns.OnReminderBuffs(state, Buffs({}), 0)
        return (Say(0))
    end
    local ALSO = { shamanShieldWithoutWater = true }
    H.same({ Without(nil, LIGHTNING_SHIELD), Without(ALSO, LIGHTNING_SHIELD), Without(nil, LIGHTNING_SHIELD, WATER_SHIELD),
        Without(ALSO, LIGHTNING_SHIELD, WATER_SHIELD), Without(ALSO, ROCKBITER_1) }, { "", NO_LIGHTNING, NO_WATER, NO_WATER, "" },
        "none on, by what is learned")

    -- the line with this buff on and the option for its charges
    local function With(spellID, ends, count, limit, isOwn)
        local state, Say = NewCharacter(ns, "shamanShield", { shamanShieldCharges = limit }, LIGHTNING_SHIELD_7, WATER_SHIELD)
        ns.OnReminderBuffs(state, Buffs({ { spellID, ends, isOwn ~= false, 600, count } }), 0)
        return (Say(0))
    end
    H.same({ With(WATER_SHIELD, 600, 3), With(LIGHTNING_SHIELD_7, 600, 3), With(WATER_SHIELD, 600, 2) }, { "", "", "" }, "either one")
    H.eq(With(LIGHTNING_SHIELD, 600, 3, 2, false), NO_WATER, "another Shaman's")
    H.eq(With(26363, 600, 3), NO_WATER, "the damage of its orbs is no shield")
    H.same({ With(WATER_SHIELD, 600, 1), With(LIGHTNING_SHIELD_7, 600, 1), With(WATER_SHIELD, 600, 2, 3), With(WATER_SHIELD, 600, 1, 1) },
        { "Refresh your Water Shield (1 charge left)", "Refresh your Lightning Shield (1 charge left)",
        "Refresh your Water Shield (2 charges left)", "" }, "few charges, by the option")
    H.eq(With(WATER_SHIELD, 60, 3), "Refresh your Water Shield before it expires", "a minute")
end)

H.test("the Shaman's shield in a fight: by the cast and its 10 minutes, or by the hits with the option on (FRV-991)", function()
    local ns = Load()
    local function Fight(options)
        local state, Say, all = NewCharacter(ns, "shamanShield", options, LIGHTNING_SHIELD, WATER_SHIELD)
        ns.OnReminderCast(state, WATER_SHIELD, nil, 0)
        return function(...)
            for _, at in ipairs({ ... }) do ns.OnReminderHit(state, all, at % 2 == 0, function() return false end, at) end
            return Say(select("#", ...) > 0 and select(-1, ...) or 0)
        end, state, Say
    end
    local Hits, state, Say = Fight()
    H.same({ Hits(1, 5, 9, 13, 17) }, { "", 540 }, "off: hits count nothing, its time does")
    H.eq((Say(540)), "Refresh your Water Shield before it expires", "a minute before its end")
    ns.OnReminderDeath(state, 550)
    H.eq((Say(550)), "You don't have an active Water Shield", "death")

    Hits, state, Say = Fight({ shamanShieldInFight = true })
    H.eq((Hits(1, 2, 3, 4)), "", "one in 3.5 seconds: one of four, melee or spell")
    H.eq((Hits(5)), "Refresh your Water Shield (1 charge left)", "the second")
    H.eq((Hits(9)), "You don't have an active Water Shield", "the third")
    ns.OnReminderCast(state, LIGHTNING_SHIELD, nil, 10)
    H.eq((Say(10)), "", "cast again")
end)

H.test("the missing totem: empty, standing and unknown slots, the delay, alone and in a group, no enemy (FRV-992)", function()
    local ns = Load()
    local entry = Entry(ns, "shamanTotems")
    -- the slots' states: a number is when an empty one became empty
    local function Say(now, slots, more)
        local totems = ns.NewTotems()
        for index, since in ipairs(slots) do
            local slot = totems.slots[index]
            if type(since) == "number" then
                slot.status, slot.since = "empty", since
            elseif since then
                slot.status, slot.spellID, slot.expires, slot.duration = "totem", 8143, since.ends, 300
            end
        end
        local facts = { now = now, inCombat = true, hasEnemy = true, isGrouped = true, options = Options(ns), totems = totems }
        for key, value in pairs(more or {}) do facts[key] = value end
        return { ns.REMINDER_CHECKS.totems(nil, entry, facts) }
    end
    H.same(Say(14, { 3, 10, 0, 0 }), { nil, 15 }, "the last one went 4 s ago")
    H.same(Say(15, { 3, 10, 0, 0 }), { "missing" }, "5 s")
    H.same(Say(15, { 3, 10, 0, { ends = 40 } }), { nil, 40 }, "one stands")
    H.same(Say(44, { 3, 10, 0, { ends = 40 } }), { nil, 45 }, "it ended")
    H.same(Say(15, { 3, 10, 0, false }), {}, "one is unknown")
    H.same(Say(15, { 3, 10, 0, 0 }, { isGrouped = false }), {}, "alone")
    H.same(Say(15, { 3, 10, 0, 0 }, { isGrouped = false, options = Options(ns, { shamanTotemsInGroup = false }) }), { "missing" },
        "alone with the option off")
    H.same(Say(15, { 3, 10, 0, 0 }, { hasEnemy = false }), {}, "no enemy")
    H.same(Say(15, { 3, 10, 0, 0 }, { inCombat = false }), {}, "no fight")
    H.same({ ns.REMINDER_CHECKS.totems(nil, entry, { now = 9, inCombat = true, hasEnemy = true, isGrouped = true,
        options = Options(ns) }) }, {}, "nobody follows the totems")
end)

--------------------------------------------------------------------------------
-- The Warrior's Battle Shout, stance and shield (FRV-987)
--------------------------------------------------------------------------------

local BATTLE, DEFENSIVE, BERSERKER, SHOUT_2 = 2457, 71, 2458, 5242
local ARMS, FURY_TREE, PROTECTION_WARRIOR = 26, 256, 257
local NO_SHIELD, TO_BATTLE, TO_DEFENSIVE, TO_BERSERKER = "You don't have a shield equipped", "Switch to Battle Stance",
    "Switch to Defensive Stance", "Switch to Berserker Stance"
for spellID, name in pairs({ [BATTLE] = "Battle Stance", [DEFENSIVE] = "Defensive Stance", [BERSERKER] = "Berserker Stance",
    [SHOUT_2] = "Battle Shout", [6673] = "Battle Shout" }) do
    SHAMAN_NAMES[spellID] = name
end

-- The stance bar of a Warrior with this stance on; nil: everything about it is hidden
local function Stances(active)
    local forms = {}
    for index, spellID in ipairs({ BATTLE, DEFENSIVE, BERSERKER }) do
        forms[index] = active and { spellID = spellID, isActive = spellID == active } or {}
    end
    return forms
end

H.test("Battle Shout: from any Warrior, its last 18 seconds, an unknown one shows nothing (FRV-987)", function()
    local ns = Load()
    local state, Say = NewCharacter(ns, "warriorBattleShout", nil, SHOUT_2)
    H.eq(Say(0), "", "never read")
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.eq(Say(0), "You don't have an active Battle Shout", "none")
    ns.OnReminderBuffs(state, Buffs({ { 6673, 180, false, 180 } }), 0)
    H.same({ Say(161) }, { "", 162 }, "another Warrior's")
    H.eq(Say(162), "Refresh your Battle Shout before it expires", "18 s left")
    ns.OnReminderCast(state, SHOUT_2, nil, 170)
    H.same({ Say(331) }, { "", 332 }, "his own cast")
end)

H.test("a tank's stance: by the talents and each choice, after the seconds, not below level 10 (FRV-987)", function()
    local ns = Load()
    local KEY = "warriorTankStance"
    local state, Say, options = NewCharacter(ns, KEY, nil, BATTLE, DEFENSIVE, BERSERKER)
    local TANK = { spec = PROTECTION_WARRIOR }
    H.eq(Say(0, TANK), "", "the stance is not known yet")
    ns.OnStanceBar(state, Stances(DEFENSIVE), 0)
    H.eq(Say(50, TANK), "", "in it")
    ns.OnStanceBar(state, Stances(BATTLE), 100)
    H.same({ Say(104.9, TANK) }, { "", 105 }, "a dance")
    local _, _, line = Say(105, TANK)
    H.same({ Say(105, TANK), line.kind, line.spellID }, { TO_DEFENSIVE, "wrong", DEFENSIVE }, "5 s")
    H.eq(Say(105, { spec = PROTECTION_WARRIOR, hasEnemy = false }), TO_DEFENSIVE, "no enemy is needed")
    H.eq(Say(105, { spec = PROTECTION_WARRIOR, inCombat = false }), "", "out of a fight")
    H.same({ Say(105, { spec = ARMS }), Say(105, { spec = FURY_TREE }), (Say(105)) }, { "", "", "" }, "no tank, no spec")
    options.warriorTank = "always"
    H.same({ (Say(105)), (Say(105, { spec = ARMS })) }, { TO_DEFENSIVE, TO_DEFENSIVE }, "Always")
    options.warriorTank = "never"
    H.eq(Say(105, TANK), "", "Never")
    options.warriorTank, options.warriorStanceDelay = "talents", 20
    H.same({ Say(119, TANK) }, { "", 120 }, "his own number")

    state, Say = NewCharacter(ns, KEY, { warriorTank = "always" }, BATTLE)
    ns.OnStanceBar(state, Stances(BATTLE), 0)
    H.eq(Say(100, TANK), "", "Defensive Stance not learned")
end)

H.test("a tank's shield: worn, none, hidden, never read, for whom and only in a fight (FRV-987)", function()
    local ns = Load()
    local _, Say, options = NewCharacter(ns, "warriorShield")
    local function With(isWorn, spec, inCombat)
        return (Say(10, { spec = spec, inCombat = inCombat ~= false, shield = { isWorn = isWorn, since = 9 } }))
    end
    H.eq(With(false, PROTECTION_WARRIOR), NO_SHIELD, "a tank without one, at once")
    H.eq(select(3, Say(10, { spec = PROTECTION_WARRIOR, shield = { isWorn = false, since = 9 } })).kind, "missing", "a red line")
    H.eq(With(true, PROTECTION_WARRIOR), "", "with one")
    H.eq(With(nil, PROTECTION_WARRIOR), "", "hidden")
    H.eq(Say(10, { spec = PROTECTION_WARRIOR }), "", "never read")
    H.eq(With(false, PROTECTION_WARRIOR, false), "", "out of a fight")
    H.same({ With(false, ARMS), With(false, nil) }, { "", "" }, "no tank, no spec")
    options.warriorTank = "always"
    H.same({ With(false, ARMS), With(false, nil), With(true, ARMS) }, { NO_SHIELD, NO_SHIELD, "" }, "Always")
    options.warriorTank = "never"
    H.eq(With(false, PROTECTION_WARRIOR), "", "Never")
end)

H.test("a damage dealer in Defensive Stance: no shield, the seconds, the stance before, for whom (FRV-987)", function()
    local ns = Load()
    local KEY = "warriorDamageStance"
    local state, Say, options = NewCharacter(ns, KEY, nil, BATTLE, DEFENSIVE, BERSERKER)
    -- what it says in a fight since 0 without a shield since 0; more: other facts
    local function Fury(now, more)
        local facts = { spec = FURY_TREE, hasEnemy = false, combatStartedAt = 0, shield = { isWorn = false, since = 0 } }
        for key, value in pairs(more or {}) do facts[key] = value end
        return Say(now, facts)
    end
    ns.OnStanceBar(state, Stances(BATTLE), 0)
    H.eq(Fury(50), "", "in Battle Stance")
    ns.OnStanceBar(state, Stances(DEFENSIVE), 100)
    H.same({ Fury(104.9) }, { "", 105 }, "within the seconds")
    H.eq(Fury(105), TO_BATTLE, "past them, to the stance before")
    H.eq(select(3, Fury(105)).kind, "wrong", "an orange line")
    ns.OnStanceBar(state, Stances(BERSERKER), 110)
    ns.OnStanceBar(state, Stances(DEFENSIVE), 120)
    H.eq(Fury(125), TO_BERSERKER, "from Berserker Stance")

    H.eq(Fury(200, { shield = { isWorn = true, since = 0 } }), "", "with a shield it is meant")
    H.eq(Fury(200, { shield = { since = 0 } }), "", "hidden whether there is one")
    H.eq(Fury(200, { shield = false }), "", "never read")
    H.same({ Fury(200, { shield = { isWorn = false, since = 198 } }) }, { "", 203 }, "taken off 2 s ago")
    H.same({ Fury(200, { combatStartedAt = 197 }) }, { "", 202 }, "the fight is 3 s old")
    H.eq(Fury(202, { combatStartedAt = 197 }), TO_BERSERKER, "5 s old")
    H.eq(Say(200, { spec = FURY_TREE, inCombat = false, shield = { isWorn = false, since = 0 } }), "", "out of a fight")

    H.eq(Fury(200, { spec = PROTECTION_WARRIOR }), "", "a tank")
    H.eq(Fury(200, { spec = false }), "", "no spec")
    H.eq(Fury(200, { spec = ARMS }), TO_BERSERKER, "Arms")
    options.warriorTank = "never"
    H.same({ (Fury(200, { spec = PROTECTION_WARRIOR })), (Fury(200, { spec = false })) }, { TO_BERSERKER, TO_BERSERKER }, "Never a tank")
    options.warriorTank = "always"
    H.eq(Fury(200), "", "always one")

    for _, case in ipairs({ { TO_BERSERKER, BATTLE, DEFENSIVE, BERSERKER }, { TO_BATTLE, BATTLE, DEFENSIVE },
        { "", BATTLE, BERSERKER } }) do
        state, Say = NewCharacter(ns, KEY, nil, select(2, unpack(case)))
        ns.OnStanceBar(state, Stances(DEFENSIVE), 0)
        H.eq(Fury(200), case[1], "no stance seen before: " .. #case - 1 .. " stances")
    end
    state, Say = NewCharacter(ns, KEY, nil, BATTLE, DEFENSIVE)
    ns.OnStanceBar(state, Stances(DEFENSIVE), 0)
    ns.OnStanceBar(state, Stances(nil), 210)
    ns.OnFormChange(state, 210)
    H.eq(Fury(300), "", "a change with a hidden stance bar")
end)

--------------------------------------------------------------------------------
-- The Druid's Mark of the Wild, Thorns and forms (FRV-990)
--------------------------------------------------------------------------------

local MARK, GIFT, THORNS, RESTORATION = 1126, 21849, 467, 573
for spellID, name in pairs(FORM_NAMES) do SHAMAN_NAMES[spellID] = name end
SHAMAN_NAMES[MARK], SHAMAN_NAMES[GIFT], SHAMAN_NAMES[THORNS] = "Mark of the Wild", "Gift of the Wild", "Thorns"

H.test("Mark of the Wild: from any Druid, the Gift too, the line names the Druid's own spell (FRV-990)", function()
    local ns = Load()
    local state, Say = NewCharacter(ns, "druidMark", nil, MARK)
    ns.OnReminderBuffs(state, Buffs({}), 0)
    H.eq(Say(0), "You don't have an active Mark of the Wild", "none")
    ns.OnReminderBuffs(state, Buffs({ { GIFT, 3600, false, 3600 } }), 0)
    H.same({ Say(3539) }, { "", 3540 }, "another Druid's Gift")
    H.eq(Say(3540), "Refresh your Gift of the Wild before it expires", "a minute left")
end)

H.test("Thorns: who is expected to have it, and no line when somebody else has it on (FRV-990)", function()
    local ns = Load()
    local LINE, SOON = "You don't have an active Thorns", "Refresh your Thorns before it expires"
    for _, case in ipairs({ { "talents", FERAL, true }, { "talents", BALANCE }, { "talents", RESTORATION }, { "talents" },
        { "always", nil, true }, { "always", BALANCE, true }, { "never", FERAL } }) do
        local mode, spec, isExpected = case[1], case[2], case[3]
        local what = mode .. " " .. tostring(spec)
        local state, Say = NewCharacter(ns, "druidThorns", { druidThorns = mode }, THORNS)
        H.eq(Say(0, { spec = spec }), "", what .. ": never read")
        ns.OnReminderBuffs(state, Buffs({}), 0)
        H.eq(Say(0, { spec = spec }), isExpected and LINE or "", what .. ": none")
        ns.OnReminderBuffs(state, Buffs({ { THORNS, 600, false, 600 } }), 0)
        H.eq(Say(10, { spec = spec }), "", what .. ": another Druid's")
        H.eq(Say(540, { spec = spec }), isExpected and SOON or "", what .. ": a minute left")
    end
end)

H.test("the Druid's forms: a Feral Druid's by the spec, Moonkin Form for who has it, after the seconds (FRV-990)", function()
    local ns = Load()
    for _, case in ipairs({ { "talents", FERAL, true }, { "talents", BALANCE }, { "talents", RESTORATION }, { "talents" },
        { "always", BALANCE, true }, { "never", FERAL } }) do
        local state, Say = NewCharacter(ns, "druidFeralForm", { druidFeralForm = case[1] }, BEAR, CAT, MOONKIN)
        ns.OnStanceBar(state, Bar(0), 0)
        H.eq(Say(8, { spec = case[2] }), case[3] and "You are not in Cat Form" or "", case[1] .. " " .. tostring(case[2]))
    end
    local FERAL_DRUID = { spec = FERAL }
    local state, Say = NewCharacter(ns, "druidFeralForm", nil, BEAR, CAT, TRAVEL)
    ns.OnStanceBar(state, Bar(BEAR), 0)
    H.eq(Say(50, FERAL_DRUID), "", "in Bear Form")
    ns.OnStanceBar(state, Bar(TRAVEL), 100)
    H.same({ Say(107, FERAL_DRUID) }, { "", 108 }, "within the seconds")
    H.eq(Say(108, FERAL_DRUID), "Switch to Bear Form", "the one before, from another form")
    H.eq(Say(108, { spec = FERAL, hasEnemy = false }), "", "no enemy targeted")
    H.eq(Say(108, { spec = FERAL, inCombat = false }), "", "out of a fight")
    ns.OnStanceBar(state, Bar(nil), 110)
    ns.OnFormChange(state, 110)
    H.eq(Say(200, FERAL_DRUID), "", "a change with a hidden stance bar")
    state, Say = NewCharacter(ns, "druidFeralForm", nil, TRAVEL)
    ns.OnStanceBar(state, Bar(0), 0)
    H.eq(Say(100, FERAL_DRUID), "", "neither form learned")

    state, Say = NewCharacter(ns, "druidMoonkinForm", nil, BEAR, MOONKIN)
    ns.OnStanceBar(state, Bar(0), 0)
    H.same({ Say(7) }, { "", 8 }, "7 s")
    H.eq(Say(8), "You are not in Moonkin Form", "no spec is asked")
    ns.OnStanceBar(state, Bar(BEAR), 9)
    H.eq(Say(9), "Switch to Moonkin Form", "in Bear Form")
    ns.OnStanceBar(state, Bar(MOONKIN), 10)
    H.eq(Say(100), "", "in it")
    state, Say = NewCharacter(ns, "druidMoonkinForm", nil, BEAR)
    ns.OnStanceBar(state, Bar(0), 0)
    H.eq(Say(100), "", "without the talent")
end)
