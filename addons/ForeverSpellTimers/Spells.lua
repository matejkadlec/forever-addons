local _, ns = ...

-- The tracked spells: one entry each. A new spell is one new entry here (its texts included) and nothing else: the
-- tracking, the bars, the settings card, /fst test and /fst debug all read this table.
--
--   key        its name in the saved settings, never changed once released
--   class      the class token whose characters track it (UnitClass: "HUNTER", "PALADIN", ...)
--   name       what the settings page and /fst debug call it
--   noun       what "Your character has not learned ... yet" on its settings card calls it (nil: the name)
--   note       the tooltip of its checkbox on the settings page
--   label      the text on its bars (nil: the name of the spell that runs, in the client's language)
--   track      "aura": a buff on the player, the time left comes from the buff itself where the client shows it
--              "cast": no buff, every cast starts a bar of `duration` seconds
--   spellIDs   every rank's spell ID; the first one gives the sample bars their icon and name
--   matchName  true: a cast of an unlisted spell with the first ID's name counts too ("cast" entries only). Not for
--              a spell whose hits or other effects share its name: each of them could start the bar again
--   duration   seconds (of an "aura" spell: what a cast in combat starts with until the buff could be read once)
--   durations  [spell ID] = seconds, for the ranks that last another time than duration (nil: none does)
--   max        how many can run at once, one more replaces the one that ends first
--   color      the default bar color
--   enabled    on by default
ns.SPELLS = {
    {
        key = "summonHawk",
        class = "HUNTER",
        name = "Summon Hawk",
        note = "A bar for each of your hawks: 18 seconds each, up to 2 at once. A third cast replaces the bar of the "
            .. "oldest hawk. The bars follow your casts and cannot see a hawk that leaves early.",
        label = "Hawk",
        track = "cast",
        -- a Beast Mastery talent of WoW: Forever only, ranks 1 to 4
        spellIDs = { 1293241, 1293525, 1293526, 1293527 },
        matchName = true,
        duration = 18,
        max = 2,
        color = { r = 0, g = 1, b = 1 },
        enabled = true
    },
    {
        key = "paladinSeals",
        class = "PALADIN",
        name = "Seals",
        noun = "a seal",
        note = "Your active seal with its icon, name and time left. The bar leaves when the seal ends, and a new seal "
            .. "replaces it.",
        track = "aura",
        -- every seal of the Paladin's skill lines in the client's data (build 1.60.1.71346), 30 seconds each; the
        -- extra damage of a seal's hits is a spell of the same name with another ID, so only these IDs count
        spellIDs = {
            21084, 20154, 20287, 20288, 20289, 20290, 20291, 20292, 20293, -- Seal of Righteousness
            21082, 20162, 20305, 20306, 20307, 20308, -- Seal of the Crusader
            1311649, 1311656, 20163, 20419, 20421, 20422, 20423, -- Seal of Fury (ranks 1 and 2 are Forever's own)
            20164, -- Seal of Justice
            20165, 20347, 20348, 20349, -- Seal of Light
            20166, 20356, 20357, -- Seal of Wisdom
            20375, 20915, 20918, 20919, 20920, -- Seal of Command
            407798 -- Seal of Martyrdom
        },
        duration = 30,
        max = 1,
        color = { r = 1, g = 0.8, b = 0.2 },
        enabled = true
    },
    -- the Priest's: every rank of his skill lines in the client's data (build 1.60.1.71619)
    {
        key = "priestWeakenedSoul",
        class = "PRIEST",
        name = "Weakened Soul",
        noun = "Power Word: Shield",
        note = "15 seconds from your last Power Word: Shield, whoever got it: until that target can be shielded again. The bar "
            .. "follows your cast and cannot see Weakened Soul end early (a heal with Renewed Hope, Divine Grace).",
        label = "Weakened Soul",
        track = "cast",
        spellIDs = { 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901 }, -- Power Word: Shield
        duration = 15,
        max = 1,
        color = { r = 0.5, g = 0.75, b = 1 },
        enabled = true
    },
    {
        key = "priestVampiricEmbrace",
        class = "PRIEST",
        name = "Vampiric Embrace",
        note = "30 seconds from your cast: how long it stays on the target, and its cooldown is as long, so you can cast it "
            .. "again when the bar ends. The bar cannot see a target that dies.",
        track = "cast",
        spellIDs = { 15286 },
        duration = 30,
        max = 1,
        color = { r = 0.65, g = 0.35, b = 0.95 },
        enabled = true
    },
    {
        key = "priestPowerInfusion",
        class = "PRIEST",
        name = "Power Infusion",
        note = "Your own Power Infusion on you, 15 seconds. In a fight the game hides who has it, so there the bar also "
            .. "runs for one you cast on somebody else.",
        track = "aura",
        spellIDs = { 10060 },
        duration = 15,
        max = 1,
        color = { r = 1, g = 0.9, b = 0.45 },
        enabled = false
    },
    {
        key = "priestFade",
        class = "PRIEST",
        name = "Fade",
        note = "How long your Fade still lowers your threat, 10 seconds.",
        track = "aura",
        spellIDs = { 586, 9578, 9579, 9592, 10941, 10942 },
        duration = 10,
        max = 1,
        color = { r = 0.75, g = 0.75, b = 0.75 },
        enabled = false
    },
    -- the Mage's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "mageIceBarrier",
        class = "MAGE",
        name = "Ice Barrier",
        note = "60 seconds from your Ice Barrier, as long as its bonus to your Frost damage lasts. In a fight the bar cannot "
            .. "see the shield break and goes on, as that bonus does.",
        track = "aura",
        spellIDs = { 11426, 13031, 13032, 13033 },
        duration = 60,
        max = 1,
        color = { r = 0.4, g = 0.8, b = 1 },
        enabled = true
    },
    {
        key = "mageArcanePower",
        class = "MAGE",
        name = "Arcane Power",
        note = "How long your Arcane Power lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 12042 },
        duration = 15,
        max = 1,
        color = { r = 0.85, g = 0.45, b = 1 },
        enabled = false
    },
    {
        key = "mageIceBlock",
        class = "MAGE",
        name = "Ice Block",
        note = "How long your Ice Block lasts, 10 seconds.",
        track = "aura",
        spellIDs = { 11958 },
        duration = 10,
        max = 1,
        color = { r = 0.7, g = 0.95, b = 1 },
        enabled = false
    },
    -- the Warlock's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "warlockBanish",
        class = "WARLOCK",
        name = "Banish",
        note = "How long your Banish holds the target: 20 seconds with rank 1, 30 with rank 2. The bar follows your cast and "
            .. "cannot see that the target resisted it.",
        track = "cast",
        spellIDs = { 710, 18647 },
        duration = 20,
        durations = { [18647] = 30 },
        max = 1,
        color = { r = 0.45, g = 0.85, b = 0.35 },
        enabled = true
    },
    {
        key = "warlockSubjugateDemon",
        class = "WARLOCK",
        name = "Subjugate Demon",
        note = "5 minutes from your Subjugate Demon: at the latest then the demon is free again. The bar follows your cast and "
            .. "cannot see the demon break free earlier.",
        track = "cast",
        spellIDs = { 1098, 11725, 11726 },
        duration = 300,
        max = 1,
        color = { r = 0.75, g = 0.4, b = 0.9 },
        enabled = true
    }
}
