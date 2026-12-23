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
--   spells     { ids, duration, onOthers, isGreater } each; it counts for a character that knows one of them
--     ids        every rank's spell ID
--     duration   seconds from a cast to its end, for a cast whose buff the client hides (nil: it never ends)
--     onOthers   true: it can land on somebody else, so a cast counts only when it names the player as its target
--     isGreater  true: cast on somebody else it can land on the player too
--   own        true: only a buff the player cast counts (nil: anybody's)
--   tracks     the key of the entry of Spells.lua whose tracking says how its spells stand (nil: the engine follows
--              their buffs itself)
--   texts      what a line says: missing, expiring, wrong; a kind without a text shows nothing. {buff}: the name of the
--              buff that runs, in the client's language
--   after      seconds its state has to last before the line shows (nil: at once)
--   enabled    on by default

-- A Blessing lasts an hour in every rank (build 1.60.1.71427)
local BLESSING_SECONDS = 3600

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
            { ids = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 }, duration = BLESSING_SECONDS, onOthers = true }, -- Might
            { ids = { 19742, 19850, 19852, 19853, 19854, 25290 }, duration = BLESSING_SECONDS, onOthers = true }, -- Wisdom
            { ids = { 20217 }, duration = BLESSING_SECONDS, onOthers = true }, -- Kings
            { ids = { 25782, 25916 }, duration = BLESSING_SECONDS, onOthers = true, isGreater = true }, -- Greater, Might
            { ids = { 25894, 25918 }, duration = BLESSING_SECONDS, onOthers = true, isGreater = true }, -- Greater, Wisdom
            { ids = { 25898 }, duration = BLESSING_SECONDS, onOthers = true, isGreater = true } -- Greater, Kings
        },
        texts = {
            missing = "You don't have an active Blessing",
            expiring = "Refresh your {buff} before it expires"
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
    }
}

-- What each kind of line looks like in the settings, in Edit Mode and for /fst test
ns.REMINDER_SAMPLES = {
    missing = { text = "You don't have an active Blessing", spellID = 19740 },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 19742, name = "Blessing of Wisdom" },
    wrong = { text = "Your Blessing is not the one you want", spellID = 20217 }
}
