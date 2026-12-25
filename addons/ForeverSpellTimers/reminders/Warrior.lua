local _, ns = ...

-- The Warrior's reminders: Battle Shout, the stance and the shield.
-- What an entry can hold is explained in reminders/Registry.lua

-- Seconds from a cast to the end (build 1.60.1.71619): Battle Shout
local BATTLE_SHOUT_SECONDS = 180

-- The Warrior's stances, one of which is always on, and the talent tree that wants him to tank
local BATTLE_STANCE, DEFENSIVE_STANCE, BERSERKER_STANCE = { ids = { 2457 } }, { ids = { 71 } }, { ids = { 2458 } }
local STANCES = { BATTLE_STANCE, DEFENSIVE_STANCE, BERSERKER_STANCE }
local PROTECTION_WARRIOR = 257
local SHIELD_BLOCK = 2565

-- The options several of the reminders go by; they stand above them on the class's tab
ns.REMINDER_CLASS_OPTIONS.WARRIOR = {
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
}

local REMINDERS = {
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
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.WARRIOR = {
    missing = { text = "You don't have an active {buff}", spellID = 6673, name = "Battle Shout" },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 6673, name = "Battle Shout" },
    wrong = { text = "Switch to {buff}", spellID = 71, name = "Defensive Stance" }
}
