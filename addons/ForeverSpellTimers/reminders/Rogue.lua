local _, ns = ...

-- The Rogue's reminders: the poisons on the weapons.
-- What an entry can hold is explained in reminders/Registry.lua

-- What a Rogue can want on a hand: a family of ns.COATINGS, or any
local POISON_CHOICES = {
    { value = "any", name = "Any" }, { value = "instantPoison", name = "Instant Poison" },
    { value = "deadlyPoison", name = "Deadly Poison" }, { value = "woundPoison", name = "Wound Poison" },
    { value = "mindNumbingPoison", name = "Mind-numbing Poison" }, { value = "cripplingPoison", name = "Crippling Poison" }
}

-- What the note of both choices ends with: the levels of ns.COATINGS
local POISON_LEVELS = " A poison counts from the level you can use it at: Instant and Crippling Poison from 20, Mind-numbing "
    .. "Poison from 24, Deadly Poison from 30, Wound Poison from 32. Until then every poison counts."

local REMINDERS = {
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
                note = "Any: every poison counts. With one chosen a line also shows while another poison is on your main hand."
                    .. POISON_LEVELS,
                choices = POISON_CHOICES
            },
            {
                key = "roguePoisonOff", kind = "choice", name = "Off hand poison I want", default = "any",
                note = "Any: every poison counts. With one chosen a line also shows while another poison is on your off hand."
                    .. POISON_LEVELS,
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
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.ROGUE = {
    missing = { text = "You don't have a poison on your main hand", spellID = 8679 },
    expiring = { text = "Refresh the poison on your main hand before it expires", spellID = 8679 },
    wrong = { text = "Apply {buff} to your main hand", spellID = 2823, name = "Deadly Poison" }
}
