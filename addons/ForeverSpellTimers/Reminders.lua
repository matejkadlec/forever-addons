local _, ns = ...

-- The reminders: a line under the bars for what is missing, running out or wrong (FRV-857), one entry each. A new
-- reminder for a buff is one new entry here (its texts included) and nothing else: the engine (ReminderCore.lua), the
-- lines (ReminderBlock.lua), the settings and /fst debug reminders all read this table.
--
--   key        its name in the saved settings (reminders.show.<key>), never changed once released
--   class      the class token whose characters get it (UnitClass: "PALADIN", ...)
--   name       what the settings page and /fst debug reminders call it
--   note       the tooltip of its checkbox on the settings page
--   check      which function of ns.REMINDER_CHECKS (ReminderCore.lua) says how it stands: "buff" for a buff on the
--              player; one that needs another answer gets a function of its own there and its name here
--   spells     { ids, duration, onOthers, isGreater, choice } each; it counts for a character that knows one of them
--     ids        every rank's spell ID
--     duration   seconds from a cast to its end, for a cast whose buff the client hides (nil: it never ends)
--     onOthers   true: it can land on somebody else, so a cast counts only when it names the player as its target
--     isGreater  true: cast on somebody else it can land on the player too
--     choice     the value of the option below that picks this spell
--   own        true: only a buff the player cast counts (nil: anybody's)
--   tracks     the key of the entry of Spells.lua whose tracking says how its spells stand (nil: the engine follows
--              their buffs itself)
--   choice     { option, missing }: the key of an option that lets the player pick one of the spells, "any" for none; then
--              only that one counts, and missing is what its line says
--   expected   { option, spec, groupOption }, for the check "expected": the key of the option with ns.EXPECT, the skill
--              line of the talent tree that wants the buff (Spec.lua) and the key of the option "Only in a group"
--   wrongSpells, switchTo   for the check "wrongSpell": [spell ID] = true of those that are wrong, and the spell to
--              switch to, which is the one the line is about
--   combatDelay   the key of an option in seconds: the line shows only in a fight that has lasted that long
--   texts      what a line says: missing, expiring, wrong; a kind without a text shows nothing. {buff}: the name of the
--              spell the line is about, in the client's language
--   after      seconds its state has to last before the line shows (nil: at once)
--   options    settings of its own under its checkbox (reminders.options.<key>): { key, kind, name, note, default } each,
--              for a "choice" choices, for a "number" min, max and unit; WhyUnused(options): why it does not count now
--   enabled    on by default

-- Seconds from a cast to the end, the same for every rank (build 1.60.1.71427)
local BLESSING_SECONDS = 3600
local RIGHTEOUS_FURY_SECONDS = 1800
local TRUESHOT_AURA_SECONDS = 1800

-- Whether a buff should be there: by the spec, or whatever the talents are
ns.EXPECT = {
    { value = "talents", name = "By talents" },
    { value = "always", name = "Always" },
    { value = "never", name = "Never" }
}

-- The Hunter's Aspects, one at a time: every rank of his skill lines in the client's data (build 1.60.1.71427). The last
-- three come from another version of the game; whether a Hunter can learn them on Forever is not known, and one who
-- cannot never meets them
local ASPECT_OF_THE_HAWK, ASPECT_OF_THE_CHEETAH, ASPECT_OF_THE_PACK = 13165, 5118, 13159
local ASPECTS = {
    { ids = { ASPECT_OF_THE_HAWK, 14318, 14319, 14320, 14321, 14322, 25296 } },
    { ids = { 13163 } }, -- Monkey
    { ids = { ASPECT_OF_THE_CHEETAH } },
    { ids = { ASPECT_OF_THE_PACK } },
    { ids = { 13161, 1299445, 1299446, 1299447 } }, -- Beast
    { ids = { 20043, 20190 } }, -- Wild
    { ids = { 415423 } }, -- Viper
    { ids = { 469145 } }, -- Falcon
    { ids = { 409580 } } -- Heart of the Lion
}

-- The spell IDs of an entry of Spells.lua
local function TrackedSpells(key)
    for _, entry in ipairs(ns.SPELLS) do
        if entry.key == key then
            return { { ids = entry.spellIDs, duration = entry.duration } }
        end
    end
end

ns.REMINDERS = {
    {
        key = "paladinBlessing",
        class = "PALADIN",
        name = "Blessing",
        note = "A line while no Blessing of Might, Wisdom or Kings is on you, from any Paladin, Greater Blessings "
            .. "included, and one before the Blessing you have runs out.",
        check = "buff",
        -- every rank of the Paladin's skill lines in the client's data (build 1.60.1.71427)
        spells = {
            { ids = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 }, choice = "might", duration = BLESSING_SECONDS,
                onOthers = true },
            { ids = { 19742, 19850, 19852, 19853, 19854, 25290 }, choice = "wisdom", duration = BLESSING_SECONDS,
                onOthers = true },
            { ids = { 20217 }, choice = "kings", duration = BLESSING_SECONDS, onOthers = true },
            -- the Greater ones
            { ids = { 25782, 25916 }, choice = "might", duration = BLESSING_SECONDS, onOthers = true, isGreater = true },
            { ids = { 25894, 25918 }, choice = "wisdom", duration = BLESSING_SECONDS, onOthers = true, isGreater = true },
            { ids = { 25898 }, choice = "kings", duration = BLESSING_SECONDS, onOthers = true, isGreater = true }
        },
        choice = { option = "paladinBlessing", missing = "You don't have an active {buff}" },
        texts = {
            missing = "You don't have an active Blessing",
            expiring = "Refresh your {buff} before it expires"
        },
        options = {
            {
                key = "paladinBlessing", kind = "choice", name = "Blessing I want", default = "any",
                note = "Any: every Blessing counts. Might, Wisdom or Kings: only that one and its Greater Blessing count, "
                    .. "so the line also shows while another Blessing is on you.",
                choices = {
                    { value = "any", name = "Any" }, { value = "might", name = "Might" },
                    { value = "wisdom", name = "Wisdom" }, { value = "kings", name = "Kings" }
                }
            }
        },
        enabled = true
    },
    {
        key = "paladinAura",
        class = "PALADIN",
        name = "Aura",
        note = "A line while none of your own Auras is on. Another Paladin's Aura does not count.",
        check = "buff",
        spells = {
            { ids = { 465, 10290, 643, 10291, 1032, 10292, 10293 } }, -- Devotion Aura
            { ids = { 7294, 10298, 10299, 10300, 10301 } }, -- Retribution Aura
            { ids = { 19746 } }, -- Concentration Aura
            { ids = { 19876, 19895, 19896 } }, -- Shadow Resistance Aura
            { ids = { 19888, 19897, 19898 } }, -- Frost Resistance Aura
            { ids = { 19891, 19899, 19900 } } -- Fire Resistance Aura
        },
        own = true,
        texts = { missing = "You don't have an active Aura" },
        enabled = true
    },
    {
        key = "paladinSeal",
        class = "PALADIN",
        name = "Seal",
        note = "A line while no seal is up in a fight and your target is a living enemy. It stays silent while the "
            .. "Unsealed Wrath text tells you which seal to cast.",
        check = "seal",
        spells = TrackedSpells("paladinSeals"),
        tracks = "paladinSeals",
        texts = { missing = "You don't have an active Seal" },
        -- a seal that ran out or was used up is cast again within one global cooldown
        after = 1.5,
        enabled = true
    },
    {
        key = "paladinRighteousFury",
        class = "PALADIN",
        name = "Righteous Fury",
        note = "For a Protection Paladin a line while Righteous Fury is off, and one before it runs out: Improved "
            .. "Righteous Fury and Iron Creed work only while it is on. For a Holy or Retribution Paladin a line while it "
            .. "is on, because it draws enemies to you.",
        check = "expected",
        -- it lands only on the Paladin who casts it
        spells = { { ids = { 25780 }, duration = RIGHTEOUS_FURY_SECONDS } },
        expected = { option = "paladinRighteousFury", spec = 267, groupOption = "paladinRighteousFuryInGroup" },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires",
            wrong = "Turn off {buff}"
        },
        options = {
            {
                key = "paladinRighteousFury", kind = "choice", name = "Expect Righteous Fury", default = "talents",
                note = "By talents: it should be on with most of your points in Protection, and off with most in Holy or "
                    .. "Retribution. With no points, or as many in two trees, there is no line. Always: it should be on. "
                    .. "Never: it should be off.",
                choices = ns.EXPECT
            },
            {
                key = "paladinRighteousFuryInGroup", kind = "boolean", name = "Only in a group", default = false,
                note = "The line to turn Righteous Fury off shows only while you are in a party or raid. A battleground's "
                    .. "team does not count.",
                WhyUnused = function(options)
                    return options.paladinRighteousFury == "always"
                        and "Not used with \"Expect Righteous Fury\" on Always." or nil
                end
            }
        },
        enabled = true
    },
    {
        key = "hunterAspect",
        class = "HUNTER",
        name = "Aspect",
        note = "A line while none of your own Aspects is on. An Aspect of the Pack or of the Wild from another Hunter does "
            .. "not count.",
        check = "buff",
        spells = ASPECTS,
        own = true,
        texts = { missing = "You don't have an active Aspect" },
        enabled = true
    },
    {
        key = "hunterTravelAspect",
        class = "HUNTER",
        name = "Cheetah or Pack in a fight",
        note = "A line in a fight while your own Aspect of the Cheetah or of the Pack is still on: a hit dazes everyone "
            .. "who has it.",
        check = "wrongSpell",
        spells = ASPECTS,
        own = true,
        wrongSpells = { [ASPECT_OF_THE_CHEETAH] = true, [ASPECT_OF_THE_PACK] = true },
        switchTo = ASPECT_OF_THE_HAWK,
        combatDelay = "hunterCombatDelay",
        texts = { wrong = "Switch to {buff}" },
        options = {
            {
                key = "hunterCombatDelay", kind = "number", name = "Warn after seconds in combat", default = 3,
                min = 1, max = 10, unit = " s",
                note = "How long a fight has to last before the line shows: 1 to 10 seconds."
            }
        },
        enabled = true
    },
    {
        key = "hunterTrueshotAura",
        class = "HUNTER",
        name = "Trueshot Aura",
        note = "For a Hunter who has learned it: a line while no Trueshot Aura is on you, from any Hunter, and one before "
            .. "the one you have runs out.",
        check = "buff",
        spells = { { ids = { 1299346, 1299348, 19506, 20905, 20906 }, duration = TRUESHOT_AURA_SECONDS } },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = true
    }
}

-- What each kind of line looks like in the settings, in Edit Mode and for /fst test, per class
ns.REMINDER_SAMPLES = {
    PALADIN = {
        missing = { text = "You don't have an active Blessing", spellID = 19740 },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 19742, name = "Blessing of Wisdom" },
        wrong = { text = "Turn off {buff}", spellID = 25780, name = "Righteous Fury" }
    },
    HUNTER = {
        missing = { text = "You don't have an active Aspect", spellID = ASPECT_OF_THE_HAWK },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 19506, name = "Trueshot Aura" },
        wrong = { text = "Switch to {buff}", spellID = ASPECT_OF_THE_HAWK, name = "Aspect of the Hawk" }
    }
}
