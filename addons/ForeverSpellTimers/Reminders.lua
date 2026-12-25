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
--   spells     { ids, duration, onOthers, isGreater, choice } each; it counts for a character that knows one of them. nil
--              for one that goes by no buff
--     ids        every rank's spell ID
--     duration   seconds from a cast to its end, for a cast whose buff the client hides (nil: it never ends)
--     onOthers   true: it can land on somebody else, so a cast counts only when it names the player as its target
--     isGreater  true: cast on somebody else it can land on the player too
--     choice     the value of the option below that picks this spell
--   needs      { spell ID, ... }: it counts only for a character that knows one of these (nil: one of its spells; every
--              character of the class when it has none either)
--   minLevel   it counts only from this level on (nil: from the first)
--   onlyWith   { spellID, unless }: it counts only for a character that knows this one of its spells, or with the boolean
--              option unless on (nil: for every one that knows any of them)
--   needsOption   { option, value }: it counts only while that option has this value
--   needsTalent   the spell ID of a talent of ns.REMINDER_TALENTS: it counts only for a character that has it, not while
--              that is not known
--   reads      what it goes by besides buffs, as ReminderReads.lua names it: "signs" (the shots and what tells of melee),
--              "tracking", "pet", "ammo", "weapon" (what is on the weapons), "items" (what is in the bags), "soulstone" (its
--              cooldown), "shield" (whether one is in the off hand)
--   own        true: only a buff the player cast counts (nil: anybody's)
--   tracks     the key of the entry of Spells.lua whose tracking says how its spells stand, for the checks "tracked" (a
--              line in a fight with a living enemy as the target while none of the player's own runs) and "seal" (nil: the
--              engine follows their buffs itself)
--   choice     { option, missing }: the key of an option that lets the player pick one of the spells, "any" for none; then
--              only that one counts, and missing is what its line says, about the first spell of that choice the character
--              knows. A choice that lands only on the player and is not learned yet gives no line
--   namesBest  for the check "buff", true: its line for a missing buff is about the first of the spells that the character
--              knows, the best one first (nil: about the one that was up last)
--   endsWithPet   true: its buff goes with the pet, so it is off once the pet is gone or another one is out
--   expected   { option, spec, groupOption, isNot }, for the checks "expected", "form" and "shield": the key of the option
--              with ns.EXPECT, the skill line of the talent tree that wants the buff, form or shield (Spec.lua), for
--              "expected" only the key of the option "Only in a group" (nil: anywhere) and, for "form" only, isNot, true:
--              it counts for those who should not have it, never without a spec to tell
--   form       { right, delay, needsEnemy, noShield }, for the check "form", a line in a fight while no right stance or form is on;
--              spells holds every form of the set, so a cast of any of them is followed. Without expected it counts for every
--              character that knows a right form. Its line is "wrong" while another form of the set is on, "missing" while
--              none is, and about the right form that was on last
--     right       the spells of the set that are right, { ids } each; until one was on, the line is about the first of them
--                 that the character knows
--     delay       the key of a number option: the seconds since the last right form went off, also before the fight, until
--                 the line shows
--     needsEnemy  true: only with a living enemy as the target
--     noShield    true: only without a shield, with reads = { "shield" }; the seconds count from when it was taken off too
--   items      { item ID, ... }, for the check "items" with reads = { "items" }: the items in the bags that count, added up.
--              None of them is "missing". Its spells say only who gets the reminder, no buff of theirs is followed
--   bestOnly   for the check "items", true: each item is made by the spell at its place in spells, the best first, and only
--              the one of the first spell the character knows counts; the line is about that spell and {item}
--   itemName   what {item} is until the client has loaded the item's name
--   low        for the check "items": the key of a number option; fewer than that, but not none, is "expiring" (nil: never)
--   quietWhenUsed   for the check "items", true: in a fight a line only when there was none left already at its start, so
--              what is used up in a fight is missed after it
--   wrongSpells, switchTo   for the check "wrongSpell": [spell ID] = true of those that are wrong, and the spells to
--              switch to, { ids } each: the first the character knows, else the last; the line is about it. With an
--              option it is { option, [value] = such a list }
--   sign       for the check "wrongSpell": which of ns.FIGHT_SIGNS (ReminderChecks.lua) has to hold as well, with a living
--              enemy as the target
--   petOption, noPetTalent, contentOption   for the pet's checks: the option with ns.EXPECT (nil: a pet is always wanted),
--              the talent that wants no pet out, and the option "Also when it is only content"
--   demonOption   for the check "demon": the option with the demon the player wants, a key of ns.DEMONS or "any". Its spells
--              are Demonic Sacrifice and its buffs: no demon is missed while one of them is on
--   soulstone  { uses, items, seconds }, for the check "soulstone" with reads = { "soulstone" }: [spell ID] = true for what
--              the player casts when he uses a Soulstone, its items and their cooldown, which is as long as the stone waits
--   totems     { delay, groupOption }, for the check "totems": the key of the number option with the seconds without a totem
--              until the line shows, and of the option "Only in a group"
--   trackingSpell   for the check "battlegroundTracking": the tracking to use there
--   limitOption     for the check "ammo": the option with the number under which it is low
--   charges    { option, full, hits }, for a buff or a weapon coating with charges: option is the key of a number option;
--              with fewer charges left than that it asks for its "expiring" line, with the text moreTexts.charges; without
--              an option few charges ask for no line. For a buff also full, the charges of a fresh one, for a cast before
--              the client has shown one, and hits (nil: only what the client shows changes the count): the hits the player
--              takes in a fight use the charges up
--     hits     { isPhysical (true: only physical hits), recovery (seconds in which only one hit counts, nil: every one),
--              option (the key of a boolean option, nil: always) }
--   weapon     { families, wants, hands, onlyWanted, makes }, for the check "weapon" with reads = { "weapon" }: the keys of
--              the families of ns.COATINGS that count, the keys of the options with the family the player wants on each hand,
--              { main, off } (nil: any; an option's value that is no family means any), and the hands that count, { "main" }
--              (nil: both). Its moreTexts.wanted is the "missing" line for a hand with a wish (nil: the general text)
--     onlyWanted  true: with a wish another family is as good as none, so its line is "missing" too (nil: "wrong")
--     makes       [family key] = the spells that make it: a wish for one of which the character knows none gives no line
--                 (nil: every wish counts)
--   yieldsTo   the key of another reminder: no line of this one while that one has one, they would contradict each other
--   combatDelay   the key of an option in seconds: the line shows only in a fight that has lasted that long
--   texts      what a line says: missing, expiring, wrong; a kind without a text shows nothing. {buff}: the name of the
--              spell the line is about, in the client's language; {count}: how much ammo, how many charges or items are left
--              ("{count} charges" is "1 charge" for the last one); {hand}: "main hand", "off hand" or, for both, "weapons";
--              {item}: the name of the item it is about, in the client's language
--   moreTexts  { [name] = { text, spellID } }: other texts of the same kinds, which its check picks by name, each with
--              the spell its line is about (nil: the one the check names)
--   icon       the spell whose icon its lines have when they are about none (nil: a spell of it the character knows)
--   after      seconds its state has to last before the line shows (nil: at once)
--   options    settings of its own under its checkbox (reminders.options.<key>): { key, kind, name, note, default } each,
--              for a "choice" choices, for a "number" min, max and unit; WhyUnused(options): why it does not count now.
--              One that several reminders go by stands in ns.REMINDER_CLASS_OPTIONS instead
--   noun       what "Your character has not learned ... yet" beside its checkbox calls its spells, for a character that knows
--              none of them (nil: the name)
--   enabled    on by default

-- Seconds from a cast to the end, the same for every rank (build 1.60.1.71427)
local BLESSING_SECONDS = 3600
local RIGHTEOUS_FURY_SECONDS = 1800
local TRUESHOT_AURA_SECONDS = 1800
-- The Priest's (build 1.60.1.71619): Fortitude and Divine Spirit with their Prayers, and what lasts 10 minutes
local PRIEST_BUFF_SECONDS = 3600
local PRIEST_SHORT_SECONDS = 600
local PRAYER_OF_SHADOW_PROTECTION_SECONDS = 1200
-- The Mage's (build 1.60.1.71619): Arcane Intellect with Arcane Brilliance, and every armor
local MAGE_INTELLECT_SECONDS = 3600
local MAGE_ARMOR_SECONDS = 1800
-- The Warlock's (build 1.60.1.71619): every armor, what Demonic Sacrifice gives, a Spellstone or Firestone on the weapon,
-- and the cooldown of every Soulstone
local WARLOCK_ARMOR_SECONDS = 1800
local DEMONIC_SACRIFICE_SECONDS = 7200
local WARLOCK_STONE_SECONDS = 7200
local SOULSTONE_SECONDS = 1800
-- The Shaman's (build 1.60.1.71619): Water Shield and Lightning Shield
local SHAMAN_SHIELD_SECONDS = 600
-- The Warrior's and the Druid's (build 1.60.1.71619): Battle Shout, Mark and Gift of the Wild, Thorns
local BATTLE_SHOUT_SECONDS = 180
local MARK_OF_THE_WILD_SECONDS = 3600
local THORNS_SECONDS = 600

-- Whether a buff should be there: by the spec, or whatever the talents are
ns.EXPECT = {
    { value = "talents", name = "By talents" },
    { value = "always", name = "Always" },
    { value = "never", name = "Never" }
}

-- What a Rogue, a Shaman or a Warlock puts on a weapon: a family for each poison, imbue or stone, for the check "weapon"
-- (FRV-983)
--   key        its name in an entry's weapon.families and the value of the option that wants it
--   name       what it is called where the client does not tell the spell's name
--   spellID    a spell of it, for its name and icon
--   duration   its whole length in seconds, for /fst debug reminders only: when it ends is always read
--   enchants   the enchant ID of each rank, from the client's SpellItemEnchantment and the spells that apply them (build
--              1.60.1.71619)
--   charges    the charges of each rank when fresh, for /fst debug reminders only; nil: it has none
local POISON_SECONDS = 1800
local IMBUE_SECONDS = 3600
ns.COATINGS = {
    { key = "instantPoison", name = "Instant Poison", spellID = 8679, duration = POISON_SECONDS,
        enchants = { 323, 324, 325, 623, 624, 625 }, charges = { 60, 85, 105, 130, 150, 250 } },
    { key = "deadlyPoison", name = "Deadly Poison", spellID = 2823, duration = POISON_SECONDS,
        enchants = { 7, 8, 626, 627, 2630 }, charges = { 90, 115, 135, 240, 240 } },
    { key = "woundPoison", name = "Wound Poison", spellID = 13219, duration = POISON_SECONDS,
        enchants = { 703, 704, 705, 706 }, charges = { 90, 115, 135, 240 } },
    { key = "mindNumbingPoison", name = "Mind-numbing Poison", spellID = 5761, duration = POISON_SECONDS,
        enchants = { 35, 23, 643 }, charges = { 75, 115, 225 } },
    { key = "cripplingPoison", name = "Crippling Poison", spellID = 3408, duration = POISON_SECONDS,
        enchants = { 22, 603 } },
    { key = "rockbiterWeapon", name = "Rockbiter Weapon", spellID = 8017, duration = IMBUE_SECONDS,
        enchants = { 29, 6, 1, 503, 1663, 683, 1664 } },
    { key = "flametongueWeapon", name = "Flametongue Weapon", spellID = 8024, duration = IMBUE_SECONDS,
        enchants = { 5, 4, 3, 523, 1665, 1666 } },
    { key = "frostbrandWeapon", name = "Frostbrand Weapon", spellID = 8033, duration = IMBUE_SECONDS,
        enchants = { 2, 12, 524, 1667, 1668 } },
    { key = "windfuryWeapon", name = "Windfury Weapon", spellID = 8232, duration = IMBUE_SECONDS,
        enchants = { 283, 284, 525, 1669 } },
    { key = "spellstone", name = "Spellstone", spellID = 1237152, duration = WARLOCK_STONE_SECONDS,
        enchants = { 8059, 8060, 8061 } },
    { key = "firestone", name = "Firestone", spellID = 758, duration = WARLOCK_STONE_SECONDS,
        enchants = { 1803, 1823, 1824, 1825 } }
}

-- The Hunter's Aspects, one at a time: every rank of his skill lines in the client's data (build 1.60.1.71427). The last
-- three come from another version of the game; whether a Hunter can learn them on Forever is not known, and one who
-- cannot never meets them
local ASPECT_OF_THE_HAWK = { ids = { 13165, 14318, 14319, 14320, 14321, 14322, 25296 } }
local ASPECT_OF_THE_MONKEY = { ids = { 13163 } }
local ASPECT_OF_THE_CHEETAH = { ids = { 5118 } }
local ASPECT_OF_THE_PACK = { ids = { 13159 } }
local ASPECT_OF_THE_BEAST = { ids = { 13161, 1299445, 1299446, 1299447 } }
local ASPECT_OF_THE_WILD = { ids = { 20043, 20190 } }
local ASPECT_OF_THE_VIPER = { ids = { 415423 } }
local ASPECT_OF_THE_FALCON = { ids = { 469145 } }
local HEART_OF_THE_LION = { ids = { 409580 } }
local ASPECTS = { ASPECT_OF_THE_HAWK, ASPECT_OF_THE_MONKEY, ASPECT_OF_THE_CHEETAH, ASPECT_OF_THE_PACK, ASPECT_OF_THE_BEAST,
    ASPECT_OF_THE_WILD, ASPECT_OF_THE_VIPER, ASPECT_OF_THE_FALCON, HEART_OF_THE_LION }

-- [spell ID] = true for every rank of these spells
local function RanksOf(...)
    local ranks = {}
    for _, spell in ipairs({ ... }) do
        for _, spellID in ipairs(spell.ids) do
            ranks[spellID] = true
        end
    end
    return ranks
end

-- The Hunter's shots that are casts, every rank of his skill lines (build 1.60.1.71619). Auto Shot (75) is left out:
-- PLAYER_SWING tells each of its shots, and its cast may be only the player switching it on
ns.SHOT_SPELLS = RanksOf(
    { ids = { 3044, 14281, 14282, 14283, 14284, 14285, 14286, 14287 } }, -- Arcane Shot
    { ids = { 19434, 20900, 20901, 20902, 20903, 20904 } }, -- Aimed Shot
    { ids = { 2643, 14288, 14289, 14290, 25294 } }, -- Multi-Shot
    { ids = { 1310687, 1310785, 1310786 } }, -- Sniper Shot
    { ids = { 409433 } }, -- Chimera Shot
    { ids = { 5116 } }, -- Concussive Shot
    { ids = { 20736, 14274, 15629, 15630, 15631, 15632 } }, -- Distracting Shot
    { ids = { 19503 } }, -- Scatter Shot
    { ids = { 19801 } }, -- Tranquilizing Shot
    { ids = { 3674, 14296 } }, -- Black Arrow
    { ids = { 1510, 14294, 14295 } }, -- Volley
    { ids = { 1978, 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295, 425728, 425729, 425730, 425732, 425733, 425734,
        425735, 425736, 425737 } }, -- Serpent Sting
    { ids = { 3043 } }, -- Scorpid Sting
    { ids = { 3034, 14279, 14280 } } -- Viper Sting
)

-- Wing Clip, whose range tells whether the target is in melee
ns.MELEE_RANGE_SPELLS = { 2974, 14267, 14268 }

-- What the minimap can track by a spell: Beasts, Demons, Dragonkin, Elementals, Giants, Humanoids, Undead, Hidden; Find
-- Herbs, Find Minerals, Find Treasure
local TRACK_HUMANOIDS = 19883
ns.TRACKING_SPELLS = { 1494, 19878, 19879, 19880, 19882, TRACK_HUMANOIDS, 19884, 19885, 2383, 8387, 2580, 8388, 2481 }

local CALL_PET, REVIVE_PET, FEED_PET, AUTO_SHOT = 883, 982, 6991, 75
local LONE_WOLF = 415370 -- more damage while no pet is active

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

-- What a Rogue can want on a hand: a family of ns.COATINGS, or any
local POISON_CHOICES = {
    { value = "any", name = "Any" }, { value = "instantPoison", name = "Instant Poison" },
    { value = "deadlyPoison", name = "Deadly Poison" }, { value = "woundPoison", name = "Wound Poison" },
    { value = "mindNumbingPoison", name = "Mind-numbing Poison" }, { value = "cripplingPoison", name = "Crippling Poison" }
}

-- The spells that put each imbue on a weapon, and Water Shield, a Restoration talent on Forever
local ROCKBITER_WEAPON = { 8017, 8018, 8019, 10399, 16314, 16315, 16316 }
local FLAMETONGUE_WEAPON = { 8024, 8027, 8030, 16339, 16341, 16342 }
local FROSTBRAND_WEAPON = { 8033, 8038, 10456, 16355, 16356 }
local WINDFURY_WEAPON = { 8232, 8235, 10486, 16362 }
local WATER_SHIELD = 408510

-- The Warrior's stances, one of which is always on, and the talent tree that wants him to tank
local BATTLE_STANCE, DEFENSIVE_STANCE, BERSERKER_STANCE = { ids = { 2457 } }, { ids = { 71 } }, { ids = { 2458 } }
local STANCES = { BATTLE_STANCE, DEFENSIVE_STANCE, BERSERKER_STANCE }
local PROTECTION_WARRIOR = 257
local SHIELD_BLOCK = 2565

-- The Druid's forms, and the talent tree of the two he fights in
local CAT_FORM, BEAR_FORM, DIRE_BEAR_FORM = { ids = { 768 } }, { ids = { 5487 } }, { ids = { 9634 } }
local MOONKIN_FORM = { ids = { 24858 } }
local DRUID_FORMS = { BEAR_FORM, DIRE_BEAR_FORM, { ids = { 1066 } }, CAT_FORM, { ids = { 783 } }, MOONKIN_FORM } -- Aquatic, Travel
local FERAL_COMBAT = 134

-- One list with the values of all of these
local function JoinLists(...)
    local joined = {}
    for _, list in ipairs({ ... }) do
        for _, value in ipairs(list) do
            joined[#joined + 1] = value
        end
    end
    return joined
end

-- The talents a class's reminders ask for (Spec.lua, ns.HasTalent)
ns.REMINDER_TALENTS = { HUNTER = { LONE_WOLF }, WARLOCK = { ns.DEMONIC_PACT } }

-- The options several reminders of a class go by; they stand above its reminders on its tab
ns.REMINDER_CLASS_OPTIONS = {
    HUNTER = {
        {
            key = "hunterFightingStyle", kind = "choice", name = "Fighting style", default = "ranged",
            note = "Ranged: a line for Aspect of the Monkey when you are stuck in melee, and one for Aspect of the Hawk when "
                .. "you shoot with a melee Aspect on. Melee: neither of them, and the lines name Aspect of the Beast "
                .. "instead (Aspect of the Monkey until you know it).",
            choices = { { value = "ranged", name = "Ranged" }, { value = "melee", name = "Melee" } }
        },
        {
            key = "hunterCombatDelay", kind = "number", name = "Warn after seconds in combat", default = 3,
            min = 1, max = 10, unit = " s",
            note = "How long a fight has to last before the lines for a wrong Aspect and a pet on Passive show, and how long "
                .. "you have to be without a shot, or shoot, for the lines that go by your shots: 1 to 10 seconds."
        },
        {
            key = "hunterExpectPet", kind = "choice", name = "Expect a pet", default = "talents",
            note = "By talents: with Lone Wolf there is no line for a missing or dead pet, and one to dismiss it while it is "
                .. "out. Always: a pet should be out, whatever your talents are. Never: no line about a pet at all.",
            choices = ns.EXPECT
        }
    },
    WARLOCK = {
        {
            key = "warlockCombatDelay", kind = "number", name = "Warn after seconds in combat", default = 3,
            min = 1, max = 10, unit = " s",
            note = "How long a fight has to last before the line for a demon on Passive shows: 1 to 10 seconds."
        }
    },
    WARRIOR = {
        {
            key = "warriorTank", kind = "choice", name = "Fight as a tank", default = "talents",
            note = "By talents: you are a tank with most of your points in Protection. With no points, or as many in two "
                .. "trees, there is no line about your stance or shield. Always: you are one, whatever your talents are. "
                .. "Never: you are none.",
            choices = ns.EXPECT
        },
        {
            key = "warriorStanceDelay", kind = "number", name = "Warn after seconds in the wrong stance", default = 5,
            min = 1, max = 20, unit = " s",
            note = "How long you can be in the wrong stance before its line shows, so a short change and back stays quiet: 1 "
                .. "to 20 seconds. For a tank the seconds before a fight count too."
        }
    },
    DRUID = {
        {
            key = "druidFormDelay", kind = "number", name = "Warn after seconds out of form", default = 8,
            min = 3, max = 30, unit = " s",
            note = "How long you can be out of your form before the line shows, so you have time to heal and go back: 3 to 30 "
                .. "seconds. The seconds before a fight count too, so you see it at once when you start one without the form."
        }
    }
}

-- Every totem of Spells.lua
local function ListTotems()
    local lists = {}
    for _, entry in ipairs(ns.SPELLS) do
        if entry.track == "totem" then
            lists[#lists + 1] = entry.spellIDs
        end
    end
    return JoinLists(unpack(lists))
end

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
        noun = "an Aspect",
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
        wrongSpells = RanksOf(ASPECT_OF_THE_CHEETAH, ASPECT_OF_THE_PACK),
        switchTo = { option = "hunterFightingStyle", ranged = { ASPECT_OF_THE_HAWK },
            melee = { ASPECT_OF_THE_BEAST, ASPECT_OF_THE_MONKEY } },
        combatDelay = "hunterCombatDelay",
        yieldsTo = "hunterStuckInMelee",
        noun = "an Aspect",
        texts = { wrong = "Switch to {buff}" },
        enabled = true
    },
    {
        key = "hunterStuckInMelee",
        class = "HUNTER",
        name = "Stuck in melee",
        note = "A line in a fight when you have not shot for a while and your target is in melee range or you swing your "
            .. "weapon, while an Aspect other than the Monkey is on. It leaves with your next shot. Running, or a target out "
            .. "of range, gives no line.",
        check = "wrongSpell",
        spells = ASPECTS,
        needs = ASPECT_OF_THE_MONKEY.ids,
        needsOption = { option = "hunterFightingStyle", value = "ranged" },
        reads = { "signs" },
        own = true,
        wrongSpells = RanksOf(ASPECT_OF_THE_HAWK, ASPECT_OF_THE_CHEETAH, ASPECT_OF_THE_PACK, ASPECT_OF_THE_BEAST,
            ASPECT_OF_THE_WILD, ASPECT_OF_THE_VIPER, ASPECT_OF_THE_FALCON, HEART_OF_THE_LION),
        switchTo = { ASPECT_OF_THE_MONKEY },
        combatDelay = "hunterCombatDelay",
        sign = "stuckInMelee",
        noun = "Aspect of the Monkey",
        texts = { wrong = "Switch to {buff}" },
        enabled = true
    },
    {
        key = "hunterMeleeAspect",
        class = "HUNTER",
        name = "Shooting with a melee Aspect",
        note = "A line in a fight when you have been shooting for a while, out of melee, and Aspect of the Monkey or of the "
            .. "Beast is still on.",
        check = "wrongSpell",
        spells = ASPECTS,
        needs = ASPECT_OF_THE_HAWK.ids,
        needsOption = { option = "hunterFightingStyle", value = "ranged" },
        reads = { "signs" },
        own = true,
        wrongSpells = RanksOf(ASPECT_OF_THE_MONKEY, ASPECT_OF_THE_BEAST),
        switchTo = { ASPECT_OF_THE_HAWK },
        combatDelay = "hunterCombatDelay",
        sign = "shooting",
        noun = "Aspect of the Hawk",
        texts = { wrong = "Switch to {buff}" },
        enabled = true
    },
    {
        key = "hunterHawkInMelee",
        class = "HUNTER",
        name = "Melee with Aspect of the Hawk",
        note = "For the melee Hunter: a line in a fight when you have been in melee for a while and Aspect of the Hawk is "
            .. "on, which helps only your shots.",
        check = "wrongSpell",
        spells = ASPECTS,
        needs = { 13163, 13161, 1299445, 1299446, 1299447 }, -- Monkey or Beast
        needsOption = { option = "hunterFightingStyle", value = "melee" },
        reads = { "signs" },
        own = true,
        wrongSpells = RanksOf(ASPECT_OF_THE_HAWK),
        switchTo = { ASPECT_OF_THE_BEAST, ASPECT_OF_THE_MONKEY },
        combatDelay = "hunterCombatDelay",
        sign = "inMelee",
        noun = "Aspect of the Monkey or of the Beast",
        texts = { wrong = "Switch to {buff}" },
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
    },
    {
        key = "hunterTracking",
        class = "HUNTER",
        name = "Tracking",
        note = "For a Hunter who knows a tracking spell: a line while the minimap tracks nothing. Any tracking counts, also "
            .. "Find Herbs or Find Minerals.",
        check = "tracking",
        needs = ns.TRACKING_SPELLS,
        reads = { "tracking" },
        yieldsTo = "hunterTrackHumanoids",
        noun = "a tracking spell",
        texts = { missing = "You don't have an active Tracking" },
        enabled = true
    },
    {
        key = "hunterTrackHumanoids",
        class = "HUNTER",
        name = "Track Humanoids in a battleground",
        note = "A line in a battleground while the minimap tracks something else, or nothing.",
        check = "battlegroundTracking",
        needs = { TRACK_HUMANOIDS },
        reads = { "tracking" },
        trackingSpell = TRACK_HUMANOIDS,
        noun = "Track Humanoids",
        texts = { wrong = "Switch to {buff}" },
        enabled = true
    },
    {
        key = "hunterPet",
        class = "HUNTER",
        name = "Pet",
        note = "A line while your pet is dead, also after its body is gone, and one while it is dismissed and you are not "
            .. "mounted. A Hunter who never had a pet sees none.",
        check = "pet",
        needs = { CALL_PET },
        reads = { "pet" },
        petOption = "hunterExpectPet",
        noPetTalent = LONE_WOLF,
        noun = "Call Pet",
        texts = { missing = "You don't have an active Pet", wrong = "Dismiss your pet (Lone Wolf)" },
        moreTexts = { dead = { text = "Your pet is dead", spellID = REVIVE_PET } },
        -- the pet needs a moment to come back after the mount or a loading screen
        after = 2,
        enabled = true
    },
    {
        key = "hunterPetHappiness",
        class = "HUNTER",
        name = "Unhappy pet",
        note = "A line while your pet is unhappy: it does less damage and can run away. Feed it.",
        check = "petHappiness",
        needs = { CALL_PET },
        reads = { "pet" },
        petOption = "hunterExpectPet",
        noPetTalent = LONE_WOLF,
        contentOption = "hunterPetContent",
        icon = FEED_PET,
        noun = "Call Pet",
        texts = { wrong = "Your pet is unhappy" },
        moreTexts = { content = { text = "Your pet is not happy", spellID = FEED_PET } },
        options = {
            {
                key = "hunterPetContent", kind = "boolean", name = "Also when it is only content", default = false,
                note = "A line also while your pet is content, the step between unhappy and happy."
            }
        },
        enabled = true
    },
    {
        key = "hunterPetPassive",
        class = "HUNTER",
        name = "Pet on Passive",
        note = "A line in a fight while your pet is on Passive: it does not fight back and does not attack by itself.",
        check = "petPassive",
        needs = { CALL_PET },
        reads = { "pet" },
        petOption = "hunterExpectPet",
        noPetTalent = LONE_WOLF,
        combatDelay = "hunterCombatDelay",
        noun = "Call Pet",
        texts = { wrong = "Your pet is on Passive" },
        enabled = true
    },
    {
        key = "hunterAmmo",
        class = "HUNTER",
        name = "Ammo",
        note = "A line while you have no arrows or bullets for your weapon, and one while you are low on them. A weapon that "
            .. "needs none gives no line.",
        check = "ammo",
        reads = { "ammo" },
        limitOption = "hunterAmmoLimit",
        icon = AUTO_SHOT,
        texts = { missing = "You have no ammo", expiring = "You are low on ammo ({count} left)" },
        options = {
            {
                key = "hunterAmmoLimit", kind = "number", name = "Warn under this much ammo", default = 200,
                min = 50, max = 1000,
                note = "With fewer arrows or bullets than this you are low on ammo: 50 to 1000."
            }
        },
        enabled = true
    },
    -- the Priest's: every rank of his skill lines in the client's data (build 1.60.1.71619)
    {
        key = "priestFortitude",
        class = "PRIEST",
        name = "Fortitude",
        note = "A line while no Power Word: Fortitude or Prayer of Fortitude is on you, from any Priest, and one before "
            .. "the one you have runs out.",
        check = "buff",
        spells = {
            { ids = { 1243, 1244, 1245, 2791, 10937, 10938 }, duration = PRIEST_BUFF_SECONDS, onOthers = true },
            -- Prayer of Fortitude
            { ids = { 21562, 21564 }, duration = PRIEST_BUFF_SECONDS, onOthers = true, isGreater = true }
        },
        noun = "Power Word: Fortitude",
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = true
    },
    {
        key = "priestInnerFire",
        class = "PRIEST",
        name = "Inner Fire",
        note = "A line while Inner Fire is not on you, and one before it runs out or while it has few charges left. In a fight "
            .. "the game hides its charges, so there each melee or ranged hit you take counts as one used up.",
        check = "buff",
        spells = { { ids = { 588, 7128, 602, 1006, 10951, 10952 }, duration = PRIEST_SHORT_SECONDS } },
        -- Improved Inner Fire gives more, which a fresh buff tells
        charges = { option = "priestInnerFireCharges", full = 20, hits = { isPhysical = true } },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        moreTexts = { charges = { text = "Refresh your {buff} ({count} charges left)" } },
        options = {
            {
                key = "priestInnerFireCharges", kind = "number", name = "Warn under this many charges", default = 5,
                min = 1, max = 20,
                note = "With fewer charges than this you are told to refresh Inner Fire: 1 to 20. With 1 you never are, only "
                    .. "once it is gone."
            }
        },
        enabled = true
    },
    {
        key = "priestDivineSpirit",
        class = "PRIEST",
        name = "Divine Spirit",
        note = "A line while no Divine Spirit or Prayer of Spirit is on you, from any Priest, and one before the one you have "
            .. "runs out.",
        check = "buff",
        spells = {
            { ids = { 14752, 14818, 14819, 27841 }, duration = PRIEST_BUFF_SECONDS, onOthers = true },
            -- Prayer of Spirit
            { ids = { 27681 }, duration = PRIEST_BUFF_SECONDS, onOthers = true, isGreater = true }
        },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = true
    },
    {
        key = "priestShadowform",
        class = "PRIEST",
        name = "Shadowform",
        note = "For a Priest with the talent: a line in a fight, with a living enemy as your target, once you have been out of "
            .. "Shadowform for some seconds, so you have time to heal and go back.",
        check = "form",
        spells = { { ids = { 15473 } } },
        form = { right = { { ids = { 15473 } } }, delay = "priestShadowformDelay", needsEnemy = true },
        texts = { missing = "You don't have an active {buff}" },
        options = {
            {
                key = "priestShadowformDelay", kind = "number", name = "Warn after seconds out of Shadowform", default = 8,
                min = 3, max = 30, unit = " s",
                note = "How long you can be out of Shadowform before the line shows: 3 to 30 seconds. The seconds before a "
                    .. "fight count too, so you see it at once when you start one without the form."
            }
        },
        enabled = true
    },
    {
        key = "priestShadowProtection",
        class = "PRIEST",
        name = "Shadow Protection",
        note = "A line while no Shadow Protection or Prayer of Shadow Protection is on you, from any Priest, and one "
            .. "before the one you have runs out.",
        check = "buff",
        spells = {
            { ids = { 976, 10957, 10958 }, duration = PRIEST_SHORT_SECONDS, onOthers = true },
            -- Prayer of Shadow Protection
            { ids = { 27683 }, duration = PRAYER_OF_SHADOW_PROTECTION_SECONDS, onOthers = true, isGreater = true }
        },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = false
    },
    {
        key = "priestShadowguard",
        class = "PRIEST",
        name = "Shadowguard (Trolls)",
        note = "For a Troll: a line while Shadowguard is not on you, and one before it runs out. It has 3 charges. In a fight "
            .. "the game hides them, so there each hit you take counts as one used up.",
        check = "buff",
        spells = { { ids = { 18137, 19308, 19309, 19310, 19311, 19312 }, duration = PRIEST_SHORT_SECONDS } },
        charges = { full = 3, hits = {} },
        noun = "Shadowguard",
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = false
    },
    {
        key = "priestTouchOfWeakness",
        class = "PRIEST",
        name = "Touch of Weakness (Undead)",
        note = "For an Undead: a line while Touch of Weakness is not on you, and one before it runs out. The next melee "
            .. "hit you take uses it up; in a fight that is seen only after it.",
        check = "buff",
        spells = { { ids = { 2652, 19261, 19262, 19264, 19265, 19266 }, duration = PRIEST_SHORT_SECONDS } },
        noun = "Touch of Weakness",
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = false
    },
    -- the Mage's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "mageArcaneIntellect",
        class = "MAGE",
        name = "Arcane Intellect",
        note = "A line while no Arcane Intellect or Arcane Brilliance is on you, from any Mage, and one before the one you "
            .. "have runs out.",
        check = "buff",
        spells = {
            { ids = { 1459, 1460, 1461, 10156, 10157 }, duration = MAGE_INTELLECT_SECONDS, onOthers = true },
            -- Arcane Brilliance
            { ids = { 23028 }, duration = MAGE_INTELLECT_SECONDS, onOthers = true, isGreater = true }
        },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = true
    },
    {
        key = "mageArmor",
        class = "MAGE",
        name = "Armor",
        note = "A line while no Frost Armor, Ice Armor or Mage Armor is on you, and one before the one you have runs out.",
        check = "buff",
        -- Ice Armor before Frost Armor: whoever has learned it is told to cast it
        spells = {
            { ids = { 7302, 7320, 10219, 10220 }, choice = "ice", duration = MAGE_ARMOR_SECONDS }, -- Ice Armor
            { ids = { 168, 7300, 7301 }, choice = "ice", duration = MAGE_ARMOR_SECONDS }, -- Frost Armor
            { ids = { 6117, 22782, 22783 }, choice = "mage", duration = MAGE_ARMOR_SECONDS } -- Mage Armor
        },
        choice = { option = "mageArmor", missing = "You don't have an active {buff}" },
        noun = "an armor spell",
        texts = {
            missing = "You don't have an active Armor",
            expiring = "Refresh your {buff} before it expires"
        },
        options = {
            {
                key = "mageArmor", kind = "choice", name = "Armor I want", default = "any",
                note = "Any: every armor counts. Frost or Ice Armor, or Mage Armor: only that one counts, so the line also "
                    .. "shows while the other one is on you. One you have not learned yet gives no line.",
                choices = {
                    { value = "any", name = "Any" }, { value = "ice", name = "Frost or Ice Armor" },
                    { value = "mage", name = "Mage Armor" }
                }
            }
        },
        enabled = true
    },
    {
        key = "mageIceBarrier",
        class = "MAGE",
        name = "Ice Barrier",
        note = "For a Mage with the talent: a line in a fight, with a living enemy as your target, while none of your own Ice "
            .. "Barriers runs. In a fight it cannot see the shield break, so there it goes by the 60 seconds from your cast.",
        check = "tracked",
        spells = TrackedSpells("mageIceBarrier"),
        tracks = "mageIceBarrier",
        texts = { missing = "You don't have an active {buff}" },
        -- one that ran out is cast again within one global cooldown
        after = 1.5,
        enabled = true
    },
    {
        key = "mageManaGem",
        class = "MAGE",
        name = "Mana gem",
        note = "A line while the best mana gem you can conjure is not in your bags; a lesser one does not count. One you use in "
            .. "a fight is missed after it.",
        check = "items",
        reads = { "items" },
        -- Conjure Mana Ruby, Citrine, Jade and Agate, each with its gem
        spells = { { ids = { 10054 } }, { ids = { 10053 } }, { ids = { 3552 } }, { ids = { 759 } } },
        items = { 8008, 8007, 5513, 5514 },
        bestOnly = true,
        itemName = "mana gem",
        noun = "a Conjure Mana spell",
        quietWhenUsed = true,
        texts = { missing = "You have no {item}" },
        enabled = true
    },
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
    },
    -- the Rogue's: his poisons are items, so there is no spell to know (client tables of 1.60.1.71619)
    {
        key = "roguePoison",
        class = "ROGUE",
        name = "Poison",
        note = "A line while a weapon of yours has no poison on it, and one before the poison runs out or while it has few "
            .. "charges left. It counts from level 20, the level of the first poison.",
        check = "weapon",
        reads = { "weapon" },
        minLevel = 20,
        weapon = { families = { "instantPoison", "deadlyPoison", "woundPoison", "mindNumbingPoison", "cripplingPoison" },
            wants = { main = "roguePoisonMain", off = "roguePoisonOff" } },
        charges = { option = "roguePoisonCharges" },
        icon = 8679, -- Instant Poison
        texts = {
            missing = "You don't have a poison on your {hand}",
            expiring = "Refresh the poison on your {hand} before it expires",
            wrong = "Apply {buff} to your {hand}"
        },
        moreTexts = {
            wanted = { text = "You don't have {buff} on your {hand}" },
            charges = { text = "Refresh the poison on your {hand} ({count} charges left)" }
        },
        options = {
            {
                key = "roguePoisonMain", kind = "choice", name = "Main hand poison I want", default = "any",
                note = "Any: every poison counts. With one chosen a line also shows while another poison is on your main hand.",
                choices = POISON_CHOICES
            },
            {
                key = "roguePoisonOff", kind = "choice", name = "Off hand poison I want", default = "any",
                note = "Any: every poison counts. With one chosen a line also shows while another poison is on your off hand.",
                choices = POISON_CHOICES
            },
            {
                key = "roguePoisonCharges", kind = "number", name = "Warn under this many charges", default = 10,
                min = 1, max = 50,
                note = "With fewer charges than this you are told to refresh the poison: 1 to 50. With 1 you never are, only "
                    .. "once it is gone. Crippling Poison has no charges."
            }
        },
        enabled = true
    },
    -- the Shaman's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "shamanImbue",
        class = "SHAMAN",
        name = "Weapon imbue",
        note = "A line while a weapon of yours has no Rockbiter, Flametongue, Frostbrand or Windfury Weapon on it, and one "
            .. "before the one it has runs out.",
        check = "weapon",
        needs = JoinLists(ROCKBITER_WEAPON, FLAMETONGUE_WEAPON, FROSTBRAND_WEAPON, WINDFURY_WEAPON),
        reads = { "weapon" },
        weapon = { families = { "rockbiterWeapon", "flametongueWeapon", "frostbrandWeapon", "windfuryWeapon" },
            wants = { main = "shamanImbue", off = "shamanImbue" },
            makes = { rockbiterWeapon = ROCKBITER_WEAPON, flametongueWeapon = FLAMETONGUE_WEAPON,
                frostbrandWeapon = FROSTBRAND_WEAPON, windfuryWeapon = WINDFURY_WEAPON } },
        noun = "a weapon imbue",
        texts = {
            missing = "You don't have a weapon imbue on your {hand}",
            expiring = "Refresh your {buff} before it expires",
            wrong = "Switch to {buff} on your {hand}"
        },
        moreTexts = { wanted = { text = "You don't have {buff} on your {hand}" } },
        options = {
            {
                key = "shamanImbue", kind = "choice", name = "Imbue I want", default = "any",
                note = "Any: every imbue counts. With one chosen a line also shows while another imbue is on a weapon of yours. "
                    .. "One you have not learned yet gives no line.",
                choices = {
                    { value = "any", name = "Any" }, { value = "rockbiterWeapon", name = "Rockbiter Weapon" },
                    { value = "flametongueWeapon", name = "Flametongue Weapon" },
                    { value = "frostbrandWeapon", name = "Frostbrand Weapon" },
                    { value = "windfuryWeapon", name = "Windfury Weapon" }
                }
            }
        },
        enabled = true
    },
    {
        key = "shamanShield",
        class = "SHAMAN",
        name = "Water Shield or Lightning Shield",
        note = "For a Shaman who has learned Water Shield: a line while neither shield is on you, and one before the one you "
            .. "have runs out or at its last charge. In a fight the game hides its charges, so there it goes by your cast and "
            .. "its 10 minutes.",
        check = "buff",
        -- Water Shield first: whoever has learned it is told to cast it. The other spells named Lightning Shield are the
        -- damage of its orbs, and 408511 is the mana of Water Shield
        spells = {
            { ids = { WATER_SHIELD }, duration = SHAMAN_SHIELD_SECONDS },
            { ids = { 324, 325, 905, 945, 8134, 10431, 10432 }, duration = SHAMAN_SHIELD_SECONDS } -- Lightning Shield
        },
        own = true,
        namesBest = true,
        onlyWith = { spellID = WATER_SHIELD, unless = "shamanShieldWithoutWater" },
        -- the client's tables: no charge is used within 3.5 seconds of the last one
        charges = { option = "shamanShieldCharges", full = 3, hits = { recovery = 3.5, option = "shamanShieldInFight" } },
        noun = "Lightning Shield",
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        moreTexts = { charges = { text = "Refresh your {buff} ({count} charges left)" } },
        options = {
            {
                key = "shamanShieldCharges", kind = "number", name = "Warn under this many charges", default = 2,
                min = 1, max = 3,
                note = "With fewer charges than this you are told to refresh the shield: 1 to 3. With 2 that is at its last "
                    .. "charge, with 1 only once it is gone."
            },
            {
                key = "shamanShieldWithoutWater", kind = "boolean", name = "Also without Water Shield", default = false,
                note = "The lines also show while you have not learned Water Shield, about Lightning Shield. Three hits use it up "
                    .. "and each cast costs mana, so you would see one at almost every pull."
            },
            {
                key = "shamanShieldInFight", kind = "boolean", name = "Also when it is used up in a fight", default = false,
                note = "Counts the hits you take in a fight, one charge in 3.5 seconds at most, and shows a line once the shield "
                    .. "is low or used up. The game hides the charges there, so the count can be off until the fight ends. A "
                    .. "critical result of one of your own spells also uses up a charge of Water Shield; that is not counted."
            }
        },
        enabled = true
    },
    {
        key = "shamanTotems",
        class = "SHAMAN",
        name = "Totems",
        note = "A line in a fight with a living enemy as your target, once none of your totems has stood for some seconds. "
            .. "Where the game does not tell what stands, after a /reload in a fight for example, there is no line.",
        check = "totems",
        needs = ListTotems(),
        totems = { delay = "shamanTotemsDelay", groupOption = "shamanTotemsInGroup" },
        noun = "a totem",
        texts = { missing = "You don't have an active Totem" },
        options = {
            {
                key = "shamanTotemsDelay", kind = "number", name = "Warn after seconds without a totem", default = 5,
                min = 1, max = 20, unit = " s",
                note = "How long no totem of yours has to stand before the line shows: 1 to 20 seconds. The time before the "
                    .. "fight counts too."
            },
            {
                key = "shamanTotemsInGroup", kind = "boolean", name = "Only in a group", default = true,
                note = "The line shows only while you are in a party or raid; a battleground's team is none."
            }
        },
        enabled = true
    },
    -- the Warrior's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "warriorBattleShout",
        class = "WARRIOR",
        name = "Battle Shout",
        note = "A line while no Battle Shout is on you, from any Warrior, and one before the one you have runs out: 18 seconds "
            .. "before its end at the earliest.",
        check = "buff",
        spells = { { ids = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }, duration = BATTLE_SHOUT_SECONDS } },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = true
    },
    {
        key = "warriorTankStance",
        class = "WARRIOR",
        name = "Defensive Stance as a tank",
        note = "For a tank: a line in a fight once you have been out of Defensive Stance for some seconds.",
        check = "form",
        needs = DEFENSIVE_STANCE.ids,
        spells = STANCES,
        form = { right = { DEFENSIVE_STANCE }, delay = "warriorStanceDelay" },
        expected = { option = "warriorTank", spec = PROTECTION_WARRIOR },
        noun = "Defensive Stance",
        texts = { wrong = "Switch to {buff}" },
        enabled = true
    },
    {
        key = "warriorShield",
        class = "WARRIOR",
        name = "Shield as a tank",
        note = "For a tank: a line in a fight while you have no shield in your off hand.",
        check = "shield",
        reads = { "shield" },
        expected = { option = "warriorTank", spec = PROTECTION_WARRIOR },
        icon = SHIELD_BLOCK,
        texts = { missing = "You don't have a shield equipped" },
        enabled = true
    },
    {
        key = "warriorDamageStance",
        class = "WARRIOR",
        name = "Defensive Stance as a damage dealer",
        note = "For a Warrior who is no tank: a line in a fight once you have been in Defensive Stance without a shield for some "
            .. "seconds. It names the stance you were in before. With a shield on, Defensive Stance is taken as meant.",
        check = "form",
        needs = DEFENSIVE_STANCE.ids,
        reads = { "shield" },
        spells = STANCES,
        form = { right = { BERSERKER_STANCE, BATTLE_STANCE }, delay = "warriorStanceDelay", noShield = true },
        expected = { option = "warriorTank", spec = PROTECTION_WARRIOR, isNot = true },
        combatDelay = "warriorStanceDelay",
        noun = "Defensive Stance",
        texts = { wrong = "Switch to {buff}" },
        enabled = true
    },
    -- the Druid's: every rank of the skill lines in the client's data (build 1.60.1.71619)
    {
        key = "druidMark",
        class = "DRUID",
        name = "Mark of the Wild",
        note = "A line while no Mark of the Wild or Gift of the Wild is on you, from any Druid, and one before the one you have "
            .. "runs out.",
        check = "buff",
        spells = {
            { ids = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, duration = MARK_OF_THE_WILD_SECONDS, onOthers = true },
            -- Gift of the Wild
            { ids = { 21849, 21850 }, duration = MARK_OF_THE_WILD_SECONDS, onOthers = true, isGreater = true }
        },
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        enabled = true
    },
    {
        key = "druidThorns",
        class = "DRUID",
        name = "Thorns",
        note = "For a Feral Druid a line while no Thorns is on you, from any Druid, and one before the one you have runs out.",
        check = "expected",
        spells = { { ids = { 467, 782, 1075, 8914, 9756, 9910 }, duration = THORNS_SECONDS, onOthers = true } },
        expected = { option = "druidThorns", spec = FERAL_COMBAT },
        -- no text for "wrong": Thorns on somebody who does not need it does no harm
        texts = {
            missing = "You don't have an active {buff}",
            expiring = "Refresh your {buff} before it expires"
        },
        options = {
            {
                key = "druidThorns", kind = "choice", name = "Expect Thorns", default = "talents",
                note = "By talents: you should have it with most of your points in Feral Combat. With no points, or as many in two "
                    .. "trees, there is no line. Always: you should have it, whatever your talents are. Never: no line.",
                choices = ns.EXPECT
            }
        },
        enabled = true
    },
    {
        key = "druidFeralForm",
        class = "DRUID",
        name = "Cat or Bear Form in a fight",
        note = "For a Feral Druid: a line in a fight, with a living enemy as your target, once you have been out of Cat and Bear "
            .. "Form for some seconds. It names the form you were in last.",
        check = "form",
        needs = JoinLists(CAT_FORM.ids, BEAR_FORM.ids, DIRE_BEAR_FORM.ids),
        spells = DRUID_FORMS,
        form = { right = { CAT_FORM, DIRE_BEAR_FORM, BEAR_FORM }, delay = "druidFormDelay", needsEnemy = true },
        expected = { option = "druidFeralForm", spec = FERAL_COMBAT },
        noun = "Cat Form or Bear Form",
        texts = { missing = "You are not in {buff}", wrong = "Switch to {buff}" },
        options = {
            {
                key = "druidFeralForm", kind = "choice", name = "Expect Cat or Bear Form", default = "talents",
                note = "By talents: you should fight in one with most of your points in Feral Combat. With no points, or as many in "
                    .. "two trees, there is no line. Always: you should, whatever your talents are. Never: no line.",
                choices = ns.EXPECT
            }
        },
        enabled = true
    },
    {
        key = "druidMoonkinForm",
        class = "DRUID",
        name = "Moonkin Form in a fight",
        note = "For a Druid with the talent: a line in a fight, with a living enemy as your target, once you have been out of "
            .. "Moonkin Form for some seconds.",
        check = "form",
        needs = MOONKIN_FORM.ids,
        spells = DRUID_FORMS,
        form = { right = { MOONKIN_FORM }, delay = "druidFormDelay", needsEnemy = true },
        noun = "Moonkin Form",
        texts = { missing = "You are not in {buff}", wrong = "Switch to {buff}" },
        enabled = true
    }
}

-- What each kind of line looks like in the settings, in Edit Mode and for /fst test, per class: the kinds its reminders have
ns.REMINDER_SAMPLES = {
    PALADIN = {
        missing = { text = "You don't have an active Blessing", spellID = 19740 },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 19742, name = "Blessing of Wisdom" },
        wrong = { text = "Turn off {buff}", spellID = 25780, name = "Righteous Fury" }
    },
    HUNTER = {
        missing = { text = "You don't have an active Aspect", spellID = 13165 },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 19506, name = "Trueshot Aura" },
        wrong = { text = "Switch to {buff}", spellID = 13165, name = "Aspect of the Hawk" }
    },
    PRIEST = {
        missing = { text = "You don't have an active {buff}", spellID = 1243, name = "Power Word: Fortitude" },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 588, name = "Inner Fire" }
    },
    MAGE = {
        missing = { text = "You don't have an active {buff}", spellID = 1459, name = "Arcane Intellect" },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 7302, name = "Ice Armor" }
    },
    WARLOCK = {
        missing = { text = "You don't have an active Demon", spellID = 688 },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 706, name = "Demon Armor" },
        wrong = { text = "Your demon is on Passive", spellID = 697 }
    },
    ROGUE = {
        missing = { text = "You don't have a poison on your main hand", spellID = 8679 },
        expiring = { text = "Refresh the poison on your main hand before it expires", spellID = 8679 },
        wrong = { text = "Apply {buff} to your main hand", spellID = 2823, name = "Deadly Poison" }
    },
    SHAMAN = {
        missing = { text = "You don't have a weapon imbue on your main hand", spellID = 8017 },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 324, name = "Lightning Shield" },
        wrong = { text = "Switch to {buff} on your main hand", spellID = 8232, name = "Windfury Weapon" }
    },
    WARRIOR = {
        missing = { text = "You don't have an active {buff}", spellID = 6673, name = "Battle Shout" },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 6673, name = "Battle Shout" },
        wrong = { text = "Switch to {buff}", spellID = 71, name = "Defensive Stance" }
    },
    DRUID = {
        missing = { text = "You don't have an active {buff}", spellID = 1126, name = "Mark of the Wild" },
        expiring = { text = "Refresh your {buff} before it expires", spellID = 467, name = "Thorns" },
        wrong = { text = "Switch to {buff}", spellID = 768, name = "Cat Form" }
    }
}
