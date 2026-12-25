local _, ns = ...

local ipairs = ipairs
local type = type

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
--              "totem": the totem that stands in `slot`, followed by Totems.lua; the bar has its name and icon
--   spellIDs   every rank's spell ID; the first one gives the sample bars their icon and name
--   matchName  true: a cast of an unlisted spell with the first ID's name counts too ("cast" entries only). Not for
--              a spell whose hits or other effects share its name: each of them could start the bar again
--   duration   seconds (of an "aura" spell: what a cast in combat starts with until the buff could be read once)
--   durations  [spell ID] = seconds, for the ranks that last another time than duration (nil: none does)
--   points     in place of duration, for a finishing move: { base, perPoint, max, talent, perRank }, base seconds and
--              perPoint more for each combo point, at most max; each rank of the talent makes that longer by the part perRank
--              (ComboPoints.lua). A cast whose points nobody knows starts no bar until its buff can be read
--   slot       for a totem: 1 fire, 2 earth, 3 water, 4 air
--   talents    [spell ID] = { talent, perRank }, for the totems that stand perRank seconds longer with each rank of a talent
--              (nil: none does). A cast whose rank nobody knows starts no bar until the totem can be read
--   max        how many can run at once, one more replaces the one that ends first
--   color      the default bar color
--   enabled    on by default

-- The spells of a "totem" entry from its totems, { ids, seconds, talent, perRank } each: its spellIDs, durations and talents
local function JoinTotems(...)
    local spellIDs, durations, talents = {}, {}, {}
    for _, totem in ipairs({ ... }) do
        for index, spellID in ipairs(totem.ids) do
            spellIDs[#spellIDs + 1] = spellID
            durations[spellID] = type(totem.seconds) == "table" and totem.seconds[index] or totem.seconds
            talents[spellID] = totem.talent and { talent = totem.talent, perRank = totem.perRank }
        end
    end
    return spellIDs, durations, talents
end

-- The Shaman's totems by element: every rank of the skill lines in the client's data and how long it stands (build
-- 1.60.1.71619). The first of each element is one that lasts under a minute: it is the entry's sample
local FIRE_TOTEMS, FIRE_SECONDS, FIRE_TALENTS = JoinTotems(
    { ids = { 3599, 6363, 6364, 6365, 10437, 10438 }, seconds = { 30, 35, 40, 45, 50, 55 } }, -- Searing Totem
    { ids = { 8190, 10585, 10586, 10587 }, seconds = 20, talent = 16086, perRank = 10 }, -- Magma Totem, Trial by Fire
    { ids = { 8227, 8249, 10526, 16387 }, seconds = 300 }, -- Flametongue Totem
    { ids = { 8181, 10478, 10479 }, seconds = 300 } -- Frost Resistance Totem
)
local EARTH_TOTEMS, EARTH_SECONDS = JoinTotems(
    { ids = { 2484 }, seconds = 45 }, -- Earthbind Totem
    { ids = { 5730, 6390, 6391, 6392, 10427, 10428 }, seconds = 15 }, -- Stoneclaw Totem
    { ids = { 8071, 8154, 8155, 10406, 10407, 10408 }, seconds = 300 }, -- Stoneskin Totem
    { ids = { 8075, 8160, 8161, 10442, 25361 }, seconds = 300 }, -- Strength of Earth Totem
    { ids = { 8143 }, seconds = 300 } -- Tremor Totem
)
local WATER_TOTEMS, WATER_SECONDS = JoinTotems(
    { ids = { 16190, 17354, 17359, 1325256 }, seconds = 13 }, -- Mana Tide Totem, a second longer than it gives mana
    { ids = { 5394, 6375, 6377, 10462, 10463 }, seconds = 300 }, -- Healing Stream Totem
    { ids = { 5675, 10495, 10496, 10497 }, seconds = 300 }, -- Mana Spring Totem
    { ids = { 8184, 10537, 10538 }, seconds = 300 }, -- Fire Resistance Totem
    { ids = { 8166 }, seconds = 300 }, -- Poison Cleansing Totem
    { ids = { 8170 }, seconds = 300 } -- Disease Cleansing Totem
)
local AIR_TOTEMS, AIR_SECONDS = JoinTotems(
    { ids = { 8177 }, seconds = 45 }, -- Grounding Totem
    { ids = { 8512, 10613, 10614 }, seconds = 300 }, -- Windfury Totem
    { ids = { 8835, 10627, 25359 }, seconds = 300 }, -- Grace of Air Totem
    { ids = { 10595, 10600, 10601 }, seconds = 300 }, -- Nature Resistance Totem
    { ids = { 15107, 15111, 15112 }, seconds = 300 }, -- Windwall Totem
    { ids = { 6495 }, seconds = 300 } -- Sentry Totem
)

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
    },
    -- the Warrior's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "warriorDeathWish",
        class = "WARRIOR",
        name = "Death Wish",
        note = "How long your Death Wish lasts, 30 seconds.",
        track = "aura",
        spellIDs = { 12328 },
        duration = 30,
        max = 1,
        color = { r = 0.9, g = 0.25, b = 0.25 },
        enabled = true
    },
    {
        key = "warriorRecklessness",
        class = "WARRIOR",
        name = "Recklessness",
        note = "How long your Recklessness lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 1719 },
        duration = 15,
        max = 1,
        color = { r = 1, g = 0.5, b = 0.15 },
        enabled = true
    },
    {
        key = "warriorShieldWall",
        class = "WARRIOR",
        name = "Shield Wall",
        note = "How long your Shield Wall lasts, 12 seconds.",
        track = "aura",
        spellIDs = { 871 },
        duration = 12,
        max = 1,
        color = { r = 0.6, g = 0.65, b = 0.75 },
        enabled = true
    },
    {
        key = "warriorLastStand",
        class = "WARRIOR",
        name = "Last Stand",
        note = "How long your Last Stand keeps the extra health, 20 seconds from your cast.",
        track = "cast",
        spellIDs = { 12975 },
        duration = 20,
        max = 1,
        color = { r = 0.35, g = 0.85, b = 0.4 },
        enabled = true
    },
    {
        key = "warriorRetaliation",
        class = "WARRIOR",
        name = "Retaliation",
        note = "How long your Retaliation lasts, 15 seconds. It ends earlier once it has struck back 30 times. In a fight "
            .. "the game hides that, so there the bar shows the longest it can last.",
        track = "aura",
        spellIDs = { 20230 },
        duration = 15,
        max = 1,
        color = { r = 0.8, g = 0.45, b = 0.9 },
        enabled = false
    },
    {
        key = "warriorSweepingStrikes",
        class = "WARRIOR",
        name = "Sweeping Strikes",
        note = "How long your Sweeping Strikes lasts, 20 seconds. It ends earlier with your fifth attack. In a fight the "
            .. "game hides that, so there the bar shows the longest it can last.",
        track = "aura",
        spellIDs = { 12292 },
        duration = 20,
        max = 1,
        color = { r = 1, g = 0.85, b = 0.3 },
        enabled = false
    },
    {
        key = "warriorShieldBlock",
        class = "WARRIOR",
        name = "Shield Block",
        note = "How long your Shield Block lasts, 7 seconds. It ends earlier with the second attack you block. In a fight "
            .. "the game hides that, so there the bar shows the longest it can last.",
        track = "aura",
        spellIDs = { 2565 },
        duration = 7,
        max = 1,
        color = { r = 0.35, g = 0.6, b = 1 },
        enabled = false
    },
    {
        key = "warriorBattleShout",
        class = "WARRIOR",
        name = "Battle Shout",
        note = "How long your own Battle Shout lasts, 3 minutes.",
        track = "aura",
        spellIDs = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 },
        duration = 180,
        max = 1,
        color = { r = 0.85, g = 0.6, b = 0.4 },
        enabled = false
    },
    -- the Rogue's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "rogueSliceAndDice",
        class = "ROGUE",
        name = "Slice and Dice",
        note = "How long your Slice and Dice lasts: 9 seconds with 1 combo point, 21 with 5, and longer with Improved "
            .. "Slice and Dice. In a fight the bar goes by the combo points of your cast; when the game hides them, "
            .. "there is none.",
        track = "aura",
        spellIDs = { 5171, 6774 },
        points = { base = 6, perPoint = 3, max = 21, talent = 14165, perRank = 0.15 }, -- Improved Slice and Dice
        max = 1,
        color = { r = 0.9, g = 0.3, b = 0.3 },
        enabled = true
    },
    {
        key = "rogueBladeFlurry",
        class = "ROGUE",
        name = "Blade Flurry",
        note = "How long your Blade Flurry lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 13877 },
        duration = 15,
        max = 1,
        color = { r = 1, g = 0.55, b = 0.2 },
        enabled = true
    },
    {
        key = "rogueAdrenalineRush",
        class = "ROGUE",
        name = "Adrenaline Rush",
        note = "How long your Adrenaline Rush lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 13750 },
        duration = 15,
        max = 1,
        color = { r = 1, g = 0.9, b = 0.3 },
        enabled = true
    },
    {
        key = "rogueEvasion",
        class = "ROGUE",
        name = "Evasion",
        note = "How long your Evasion lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 5277 },
        duration = 15,
        max = 1,
        color = { r = 0.45, g = 0.75, b = 1 },
        enabled = true
    },
    {
        key = "rogueSprint",
        class = "ROGUE",
        name = "Sprint",
        note = "How long your Sprint lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 2983, 8696, 11305 },
        duration = 15,
        max = 1,
        color = { r = 0.6, g = 0.9, b = 0.5 },
        enabled = false
    },
    -- the Druid's: every rank of the skill lines in the client's data (build 1.60.1.71619). The client lists Tiger's Fury in a
    -- way that leaves open whether a Druid can learn it; one who cannot only sees its greyed card
    {
        key = "druidBarkskin",
        class = "DRUID",
        name = "Barkskin",
        note = "How long your Barkskin lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 22812 },
        duration = 15,
        max = 1,
        color = { r = 0.7, g = 0.5, b = 0.3 },
        enabled = true
    },
    {
        key = "druidInnervate",
        class = "DRUID",
        name = "Innervate",
        note = "20 seconds from your Innervate, whoever got it.",
        track = "cast",
        spellIDs = { 29166 },
        duration = 20,
        max = 1,
        color = { r = 0.35, g = 0.6, b = 1 },
        enabled = true
    },
    {
        key = "druidTigersFury",
        class = "DRUID",
        name = "Tiger's Fury",
        note = "How long your Tiger's Fury lasts, 6 seconds.",
        track = "aura",
        spellIDs = { 5217 },
        duration = 6,
        max = 1,
        color = { r = 1, g = 0.55, b = 0.15 },
        enabled = true
    },
    {
        key = "druidFrenziedRegeneration",
        class = "DRUID",
        name = "Frenzied Regeneration",
        note = "How long your Frenzied Regeneration lasts, 10 seconds.",
        track = "aura",
        spellIDs = { 22842 },
        duration = 10,
        max = 1,
        color = { r = 0.9, g = 0.3, b = 0.35 },
        enabled = true
    },
    {
        key = "druidNaturesGrasp",
        class = "DRUID",
        name = "Nature's Grasp",
        note = "How long your Nature's Grasp waits for an attacker, 45 seconds. It ends earlier with the first hit that "
            .. "sets it off. In a fight the game hides that, so there the bar shows the longest it can last.",
        track = "aura",
        spellIDs = { 16689, 16810, 16811, 16812, 16813, 17329 },
        duration = 45,
        max = 1,
        color = { r = 0.4, g = 0.8, b = 0.35 },
        enabled = false
    },
    {
        key = "druidDash",
        class = "DRUID",
        name = "Dash",
        note = "How long your Dash lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 1850, 9821 },
        duration = 15,
        max = 1,
        color = { r = 1, g = 0.9, b = 0.5 },
        enabled = false
    },
    -- the Shaman's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "shamanRageOfTheFarseer",
        class = "SHAMAN",
        name = "Rage of the Farseer",
        note = "How long your Rage of the Farseer lasts, 25 seconds.",
        track = "aura",
        spellIDs = { 425336 },
        duration = 25,
        max = 1,
        color = { r = 0.6, g = 0.4, b = 1 },
        enabled = true
    },
    {
        key = "shamanLightningMastery",
        class = "SHAMAN",
        name = "Lightning Mastery",
        note = "How long your Lightning Mastery lasts, 15 seconds.",
        track = "aura",
        spellIDs = { 16166 },
        duration = 15,
        max = 1,
        color = { r = 1, g = 0.95, b = 0.4 },
        enabled = true
    },
    {
        key = "shamanFireTotem",
        class = "SHAMAN",
        name = "Fire totem",
        noun = "a fire totem",
        note = "How long your fire totem still stands, with its name and icon: "
            .. "Searing Totem 30 to 55 seconds, Magma Totem 20, 10 longer with each point in Trial by Fire. In a fight the bar "
            .. "follows your casts and what the game tells about your totems.",
        track = "totem",
        slot = 1,
        spellIDs = FIRE_TOTEMS,
        duration = 300,
        durations = FIRE_SECONDS,
        talents = FIRE_TALENTS,
        max = 1,
        color = { r = 1, g = 0.4, b = 0.15 },
        enabled = true
    },
    {
        key = "shamanEarthTotem",
        class = "SHAMAN",
        name = "Earth totem",
        noun = "an earth totem",
        note = "How long your earth totem still stands, with its name and icon: "
            .. "Earthbind Totem 45 seconds, Stoneclaw Totem 15. In a fight the bar follows your "
            .. "casts and what the game tells about your totems.",
        track = "totem",
        slot = 2,
        spellIDs = EARTH_TOTEMS,
        duration = 300,
        durations = EARTH_SECONDS,
        max = 1,
        color = { r = 0.65, g = 0.5, b = 0.25 },
        enabled = true
    },
    {
        key = "shamanWaterTotem",
        class = "SHAMAN",
        name = "Water totem",
        noun = "a water totem",
        note = "How long your water totem still stands, with its name and icon: "
            .. "Mana Tide Totem 13 seconds. In a fight the bar follows your "
            .. "casts and what the game tells about your totems.",
        track = "totem",
        slot = 3,
        spellIDs = WATER_TOTEMS,
        duration = 300,
        durations = WATER_SECONDS,
        max = 1,
        color = { r = 0.2, g = 0.55, b = 1 },
        enabled = true
    },
    {
        key = "shamanAirTotem",
        class = "SHAMAN",
        name = "Air totem",
        noun = "an air totem",
        note = "How long your air totem still stands, with its name and icon: "
            .. "Grounding Totem 45 seconds. In a fight the bar follows your "
            .. "casts and what the game tells about your totems.",
        track = "totem",
        slot = 4,
        spellIDs = AIR_TOTEMS,
        duration = 300,
        durations = AIR_SECONDS,
        max = 1,
        color = { r = 0.75, g = 0.9, b = 0.95 },
        enabled = true
    }
}
