local _, ns = ...

-- The reminders: a line under the bars for what is missing, running out or wrong (FRV-857), one entry each. A new
-- reminder for a buff is one new entry in its class's file, reminders/<Class>.lua (its texts included), and nothing else:
-- the engine (ReminderCore.lua), the lines (ReminderBlock.lua), the settings and /fst debug reminders all read the table
-- ns.REMINDERS. This file holds what the classes share and says what an entry can hold; the class files follow it in the
-- .toc (FRV-1077; one Reminders.lua until 2.28.0). The order of the entries in a class's file is the order of its lines of
-- the same kind on the screen (the kinds: LINE_ORDER in ReminderCore.lua); the order of the class files is only the order
-- in which the classes are listed (ns.TrackedClasses, ns.ListTrackedClasses).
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
--              cooldown), "shield" (whether one is in the off hand), "group" (the roles in the party or raid), "spellHits"
--              (the spells that hit the player, and whether the entry's own spells are ready)
--   own        true: only a buff the player cast counts (nil: anybody's)
--   replacedBy   { spell ID, ... }: spells that count for nothing here, but cast by the player on himself take the place of
--              his own buff of this entry (nil: none)
--   tracks     the key of the entry of Spells.lua whose tracking says how its spells stand, for the checks "tracked" (a
--              line in a fight with a living enemy as the target while none of the player's own runs) and "seal" (nil: the
--              engine follows their buffs itself)
--   choice     { option, missing }: the key of an option that lets the player pick one of the spells, "any" for none; then
--              only that one counts, and missing is what its line says, about the first spell of that choice the character
--              knows. A choice that lands only on the player and is not learned yet gives no line
--   namesBest  for the check "buff", true: its line for a missing buff is about the first of the spells that the character
--              knows, the best one first (nil: about the one that was up last)
--   endsWithPet   true: its buff goes with the pet, so it is off once the pet is gone or another one is out
--   expected   { option, spec, offOption, isNot }, for the checks "expected", "form" and "shield": the key of the option
--              with ns.EXPECT, the skill line of the talent tree that wants the buff, form or shield (Spec.lua), for
--              "expected" only the key of the option that says when the line to turn it off shows ("tank": somebody else
--              tanks, with reads = { "group" }, "group" or "always") and, for "form" only, isNot, true: it counts for those
--              who should not have it, never without a spec to tell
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
--   reaction   for the check "reaction" with reads = { "spellHits" }, a spell to cast as the answer to a spell that hit the
--              player: the key of the number option with the seconds the line stays after the last hit. It is about the
--              highest rank the character knows, and shows only while that is ready and its own buff is not up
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
--   minLevel   the level its first rank can be used at, for one that no spell tells (the required level of the poison's
--              item): a wish for it counts as any below that (nil: from the first)
local POISON_SECONDS = 1800
local IMBUE_SECONDS = 3600
local WARLOCK_STONE_SECONDS = 7200
ns.COATINGS = {
    { key = "instantPoison", name = "Instant Poison", spellID = 8679, duration = POISON_SECONDS,
        enchants = { 323, 324, 325, 623, 624, 625 }, charges = { 60, 85, 105, 130, 150, 250 }, minLevel = 20 },
    { key = "deadlyPoison", name = "Deadly Poison", spellID = 2823, duration = POISON_SECONDS,
        enchants = { 7, 8, 626, 627, 2630 }, charges = { 90, 115, 135, 240, 240 }, minLevel = 30 },
    { key = "woundPoison", name = "Wound Poison", spellID = 13219, duration = POISON_SECONDS,
        enchants = { 703, 704, 705, 706 }, charges = { 90, 115, 135, 240 }, minLevel = 32 },
    { key = "mindNumbingPoison", name = "Mind-numbing Poison", spellID = 5761, duration = POISON_SECONDS,
        enchants = { 35, 23, 643 }, charges = { 75, 115, 225 }, minLevel = 24 },
    { key = "cripplingPoison", name = "Crippling Poison", spellID = 3408, duration = POISON_SECONDS,
        enchants = { 22, 603 }, minLevel = 20 },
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

-- [class] = the talents its reminders ask for (Spec.lua, ns.HasTalent)
ns.REMINDER_TALENTS = {}

-- [class] = the options several of its reminders go by; they stand above its reminders on its tab
ns.REMINDER_CLASS_OPTIONS = {}

-- The spell IDs of an entry of Spells.lua
local function TrackedSpells(key)
    for _, entry in ipairs(ns.SPELLS) do
        if entry.key == key then
            return { { ids = entry.spellIDs, duration = entry.duration } }
        end
    end
end

-- Every entry; each class file adds its own at the end
ns.REMINDERS = {}

-- [class] = what each kind of line looks like in the settings, in Edit Mode and for /fst test: the kinds its reminders have
ns.REMINDER_SAMPLES = {}

-- What the class files use
ns.RanksOf = RanksOf
ns.JoinLists = JoinLists
ns.TrackedSpells = TrackedSpells
