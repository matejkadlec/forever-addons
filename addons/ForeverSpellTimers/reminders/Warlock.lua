local _, ns = ...

-- The Warlock's reminders: the armor, the demon, Healthstone, Soul Shards, Soulstone and the stone on the weapon.
-- What an entry can hold is explained in reminders/Registry.lua

local RanksOf = ns.RanksOf

-- Seconds from a cast to the end (build 1.60.1.71619): every armor, what Demonic Sacrifice gives, and the cooldown of
-- every Soulstone
local WARLOCK_ARMOR_SECONDS = 1800
local DEMONIC_SACRIFICE_SECONDS = 7200
local SOULSTONE_SECONDS = 1800

-- The Warlock's demons (client tables of 1.60.1.71619)
--   key        the value of the option that wants it
--   name       what its line calls it
--   summons    the spells that summon it
--   creatures  its creature IDs
--   effect     the buff that Demonic Sacrifice gives for it
ns.DEMONS = {
    { key = "imp", name = "Imp", summons = { 688 }, creatures = { 416 }, effect = 18789 },
    { key = "voidwalker", name = "Voidwalker", summons = { 697 }, creatures = { 1860 }, effect = 18792 },
    { key = "succubus", name = "Succubus or Incubus", summons = { 712, 713 }, creatures = { 1863, 185317 }, effect = 18791 },
    { key = "felhunter", name = "Felhunter", summons = { 691 }, creatures = { 417 }, effect = 18790 }
}
local SUMMONS = { 688, 697, 712, 713, 691 }
-- Subjugate Demon: whichever demon was out, it is another one now
ns.SUBJUGATE_SPELLS = RanksOf({ ids = { 1098, 11725, 11726 } })

local SOUL_LINK = 19028
-- Demonic Sacrifice, the talent with which its buff stays while another demon is out, and the spell with the buff it gives
-- for each demon; the cast does not tell which
ns.DEMONIC_SACRIFICE, ns.DEMONIC_PACT = 18788, 425464
local SACRIFICE_BUFFS = {
    { ids = { ns.DEMONIC_SACRIFICE, 18789, 18790, 18791, 18792 }, duration = DEMONIC_SACRIFICE_SECONDS }
}
local CREATE_SPELLSTONE, CREATE_FIRESTONE = { 2362, 17727, 17728 }, { 6366, 17951, 17952, 17953 }

ns.REMINDER_TALENTS.WARLOCK = { ns.DEMONIC_PACT }

-- The options several of the reminders go by; they stand above them on the class's tab
ns.REMINDER_CLASS_OPTIONS.WARLOCK = {
    {
        key = "warlockCombatDelay", kind = "number", name = "Warn after seconds in combat", default = 3,
        min = 1, max = 10, unit = " s",
        note = "How long a fight has to last before the line for a demon on Passive shows: 1 to 10 seconds."
    }
}

local REMINDERS = {
    -- the Warlock's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "warlockArmor",
        class = "WARLOCK",
        name = "Demon Armor",
        note = "A line while no Demon Skin, Demon Armor or Fel Armor is on you, which names the best one you know, and one "
            .. "before the one you have runs out.",
        check = "buff",
        spells = {
            { ids = { 403619 }, duration = WARLOCK_ARMOR_SECONDS }, -- Fel Armor
            { ids = { 706, 1086, 11733, 11734, 11735 }, duration = WARLOCK_ARMOR_SECONDS }, -- Demon Armor
            { ids = { 687, 696 }, duration = WARLOCK_ARMOR_SECONDS } -- Demon Skin
        },
        namesBest = true,
        noun = "Demon Skin",
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = true
    },
    {
        key = "warlockDemon",
        class = "WARLOCK",
        name = "Demon",
        note = "A line while no demon is out: dead, dismissed or not summoned yet. A subjugated demon and an Infernal count as "
            .. "one. None while you are mounted, and none while the buff of Demonic Sacrifice is on you.",
        check = "demon",
        needs = SUMMONS,
        reads = { "pet" },
        spells = SACRIFICE_BUFFS,
        demonOption = "warlockDemon",
        noun = "to summon a demon",
        texts = { missing = "You don't have an active Demon", wrong = "Summon your {buff}" },
        -- the demon needs a moment to come back after the mount or a loading screen
        after = 2,
        options = {
            {
                key = "warlockDemon", kind = "choice", name = "Demon I want", default = "any",
                note = "Any: every demon counts. With one chosen a line also shows while another of these demons is out. One "
                    .. "you have not learned to summon yet, and a demon the game does not name, give no line.",
                choices = {
                    { value = "any", name = "Any" }, { value = "imp", name = "Imp" },
                    { value = "voidwalker", name = "Voidwalker" }, { value = "succubus", name = "Succubus or Incubus" },
                    { value = "felhunter", name = "Felhunter" }
                }
            }
        },
        enabled = true
    },
    {
        key = "warlockSoulLink",
        class = "WARLOCK",
        name = "Soul Link",
        note = "For a Warlock with the talent: a line while a demon is out and Soul Link is off. It ends with the demon, so you "
            .. "have to cast it again for the next one.",
        check = "petBuff",
        needs = { SOUL_LINK },
        reads = { "pet" },
        -- the second one is the buff it gives
        spells = { { ids = { SOUL_LINK, 25228 } } },
        endsWithPet = true,
        texts = { missing = "You don't have an active {buff}" },
        -- the buff needs a moment to come back with the demon after the mount or a loading screen
        after = 2,
        enabled = true
    },
    {
        key = "warlockDemonicSacrifice",
        class = "WARLOCK",
        name = "Demonic Sacrifice",
        note = "For a Warlock with the talent Demonic Pact, who keeps the buff of Demonic Sacrifice while another demon is out: "
            .. "a line while none of its buffs is on you, and one before the one you have runs out.",
        check = "buff",
        needsTalent = ns.DEMONIC_PACT,
        spells = SACRIFICE_BUFFS,
        texts = {
            missing = "You don't have an active Demonic Sacrifice",
            expiring = "Refresh your Demonic Sacrifice before it expires"
        },
        enabled = true
    },
    {
        key = "warlockDemonPassive",
        class = "WARLOCK",
        name = "Demon on Passive",
        note = "A line in a fight while your demon is on Passive: it does not fight back and does not attack by itself.",
        check = "petPassive",
        needs = SUMMONS,
        reads = { "pet" },
        combatDelay = "warlockCombatDelay",
        noun = "to summon a demon",
        texts = { wrong = "Your demon is on Passive" },
        enabled = true
    },
    {
        key = "warlockHealthstone",
        class = "WARLOCK",
        name = "Healthstone",
        note = "A line while you have no Healthstone in your bags; any of them counts. One you use in a fight is missed after it.",
        check = "items",
        reads = { "items" },
        spells = { { ids = { 6201, 6202, 5699, 11729, 11730 } } },
        -- Minor, Lesser, Healthstone, Greater and Major, each also as Improved Healthstone makes it
        items = { 5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011, 9421, 19012, 19013 },
        noun = "Create Healthstone",
        quietWhenUsed = true,
        texts = { missing = "You have no Healthstone" },
        enabled = true
    },
    {
        key = "warlockSoulShards",
        class = "WARLOCK",
        name = "Soul Shards",
        note = "A line while you have no Soul Shards, and one while you are low on them, also in a fight.",
        check = "items",
        reads = { "items" },
        spells = { { ids = { 1120, 8288, 8289, 11675 } } }, -- Drain Soul
        items = { 6265 },
        low = "warlockSoulShardLimit",
        noun = "Drain Soul",
        texts = { missing = "You have no Soul Shards", expiring = "You are low on Soul Shards ({count} left)" },
        options = {
            {
                key = "warlockSoulShardLimit", kind = "number", name = "Warn under this many Soul Shards", default = 3,
                min = 1, max = 10,
                note = "With fewer Soul Shards than this you are low on them: 1 to 10. With 1 you only see the line for none."
            }
        },
        enabled = true
    },
    {
        key = "warlockSoulstone",
        class = "WARLOCK",
        name = "Soulstone",
        note = "A line in a dungeon, raid or battleground while no Soulstone of yours is in use. One counts as in use for the 30 "
            .. "minutes after you used it, whoever has it: as long as its cooldown runs.",
        check = "soulstone",
        needs = { 693, 20752, 20755, 20756, 20757 }, -- Create Soulstone
        reads = { "soulstone" },
        soulstone = {
            uses = RanksOf({ ids = { 20707, 20762, 20763, 20764, 20765 } }), -- Soulstone Resurrection
            items = { 5232, 16892, 16893, 16895, 16896 },
            seconds = SOULSTONE_SECONDS
        },
        noun = "Create Soulstone",
        texts = { missing = "You don't have an active Soulstone" },
        enabled = true
    },
    {
        key = "warlockWeaponStone",
        class = "WARLOCK",
        name = "Spellstone or Firestone",
        note = "A line while the weapon in your main hand has no Spellstone or Firestone on it, and one before the one it has "
            .. "runs out.",
        check = "weapon",
        needs = { 2362, 17727, 17728, 6366, 17951, 17952, 17953 },
        reads = { "weapon" },
        weapon = { families = { "spellstone", "firestone" }, hands = { "main" }, wants = { main = "warlockStone" },
            onlyWanted = true, makes = { spellstone = CREATE_SPELLSTONE, firestone = CREATE_FIRESTONE } },
        noun = "Create Spellstone or Create Firestone",
        texts = {
            missing = "Your weapon has no Spellstone or Firestone",
            expiring = "Refresh your {buff} before it expires"
        },
        moreTexts = { wanted = { text = "Your weapon has no {buff}" } },
        options = {
            {
                key = "warlockStone", kind = "choice", name = "Stone I want", default = "any",
                note = "Any: both stones count. Spellstone or Firestone: only that one counts, so the line also shows while the "
                    .. "other one is on your weapon. One you have not learned to make yet gives no line.",
                choices = {
                    { value = "any", name = "Any" }, { value = "spellstone", name = "Spellstone" },
                    { value = "firestone", name = "Firestone" }
                }
            }
        },
        enabled = true
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.WARLOCK = {
    missing = { text = "You don't have an active Demon", spellID = 688 },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 706, name = "Demon Armor" },
    wrong = { text = "Your demon is on Passive", spellID = 697 }
}
