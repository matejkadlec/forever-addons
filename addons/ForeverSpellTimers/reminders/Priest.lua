local _, ns = ...

-- The Priest's reminders: the buffs on the Priest, their charges, Shadowform, and Feedback as the answer to a spell.
-- What an entry can hold is explained in reminders/Registry.lua

-- Seconds from a cast to the end (build 1.60.1.71619): Fortitude and Divine Spirit with their Prayers, and what lasts 10 minutes
local PRIEST_BUFF_SECONDS = 3600
local PRIEST_SHORT_SECONDS = 600
local PRAYER_OF_SHADOW_PROTECTION_SECONDS = 1200
local FEEDBACK_SECONDS = 15

local REMINDERS = {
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
        key = "priestFeedback",
        class = "PRIEST",
        name = "Feedback (Humans)",
        note = "For a Human: a line for some seconds after a spell hits you, also one your shield absorbs, while Feedback is "
            .. "ready and you have the mana for it. No line while none of the enemies around you has mana. A spell without "
            .. "damage (a fear, a curse) is not seen, and each tick of a damage over time spell counts as a hit.",
        check = "reaction",
        spells = { { ids = { 13896, 19271, 19273, 19274, 19275 }, duration = FEEDBACK_SECONDS } },
        reads = { "spellHits" },
        reaction = "priestFeedbackSeconds",
        noun = "Feedback",
        texts = { missing = "Cast {buff}" },
        options = {
            {
                key = "priestFeedbackSeconds", kind = "number", name = "Show for seconds after a spell hits you", default = 5,
                min = 2, max = 15, unit = " s",
                note = "How long the line stays after a spell hits you: 2 to 15 seconds. Each further hit starts the time "
                    .. "again."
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
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.PRIEST = {
    missing = { text = "You don't have an active {buff}", spellID = 1243, name = "Power Word: Fortitude" },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 588, name = "Inner Fire" }
}
