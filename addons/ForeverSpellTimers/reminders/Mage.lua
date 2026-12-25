local _, ns = ...

-- The Mage's reminders: Arcane Intellect, the armor, Ice Barrier and the mana gem.
-- What an entry can hold is explained in reminders/Registry.lua

local TrackedSpells = ns.TrackedSpells

-- Seconds from a cast to the end (build 1.60.1.71619): Arcane Intellect with Arcane Brilliance, and every armor
local MAGE_INTELLECT_SECONDS = 3600
local MAGE_ARMOR_SECONDS = 1800

local REMINDERS = {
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
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.MAGE = {
    missing = { text = "You don't have an active {buff}", spellID = 1459, name = "Arcane Intellect" },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 7302, name = "Ice Armor" }
}
