local _, ns = ...

-- The Paladin's reminders: his Blessing, his own Aura and seal, and Righteous Fury.
-- What an entry can hold is explained in reminders/Registry.lua

local TrackedSpells = ns.TrackedSpells

-- Seconds from a cast to the end, the same for every rank (build 1.60.1.71427)
local BLESSING_SECONDS = 3600
local RIGHTEOUS_FURY_SECONDS = 1800

local REMINDERS = {
    {
        key = "paladinBlessing",
        class = "PALADIN",
        name = "Blessing",
        note = "A line while no Blessing of Might, Wisdom or Kings is on you, from any Paladin, Greater Blessings "
            .. "included, and one before the Blessing you have runs out. Blessing of Freedom or Protection on yourself takes "
            .. "the place of your own Blessing, so the line comes at once.",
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
        -- Freedom and every rank of Protection (build 1.60.1.71619): "only one Blessing on them per Paladin at any one time"
        -- (their spell texts). Blessing of Sacrifice goes only on somebody else
        replacedBy = { 1044, 1022, 5599, 10278 },
        choice = { option = "paladinBlessing", missing = "You don't have an active {buff}" },
        noun = "a Blessing",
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
        noun = "an Aura",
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
        noun = "a seal",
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
            .. "is on and somebody else in the party or raid tanks, because it draws enemies to you.",
        check = "expected",
        -- it lands only on the Paladin who casts it
        spells = { { ids = { 25780 }, duration = RIGHTEOUS_FURY_SECONDS } },
        expected = { option = "paladinRighteousFury", spec = 267, offOption = "paladinRighteousFuryOffWhen" },
        reads = { "group" },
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
                key = "paladinRighteousFuryOffWhen", kind = "choice", name = "Tell me to turn it off", default = "tank",
                note = "When somebody else tanks: only while another member of your party or raid has the game's Tank role. "
                    .. "In a dungeon or raid a Warrior, Druid or Paladin without a role counts too. In any group: in every "
                    .. "party or raid. Always: also alone. While your own role is Tank there is no line, and a "
                    .. "battleground's team does not count.",
                choices = {
                    { value = "tank", name = "When somebody else tanks" }, { value = "group", name = "In any group" },
                    { value = "always", name = "Always" }
                },
                WhyUnused = function(options)
                    return options.paladinRighteousFury == "always"
                        and "Not used with \"Expect Righteous Fury\" on Always." or nil
                end
            }
        },
        enabled = true
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.PALADIN = {
    missing = { text = "You don't have an active Blessing", spellID = 19740 },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 19742, name = "Blessing of Wisdom" },
    wrong = { text = "Turn off {buff}", spellID = 25780, name = "Righteous Fury" }
}
