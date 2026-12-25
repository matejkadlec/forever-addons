local _, ns = ...

-- The Druid's reminders: the buffs on the Druid and the form.
-- What an entry can hold is explained in reminders/Registry.lua

local JoinLists = ns.JoinLists

-- Seconds from a cast to the end (build 1.60.1.71619): Mark and Gift of the Wild, Thorns
local MARK_OF_THE_WILD_SECONDS = 3600
local THORNS_SECONDS = 600

-- The Druid's forms, and the talent tree of the two he fights in
local CAT_FORM, BEAR_FORM, DIRE_BEAR_FORM = { ids = { 768 } }, { ids = { 5487 } }, { ids = { 9634 } }
local MOONKIN_FORM = { ids = { 24858 } }
local DRUID_FORMS = { BEAR_FORM, DIRE_BEAR_FORM, { ids = { 1066 } }, CAT_FORM, { ids = { 783 } }, MOONKIN_FORM } -- Aquatic, Travel
local FERAL_COMBAT = 134

-- The options several of the reminders go by; they stand above them on the class's tab
ns.REMINDER_CLASS_OPTIONS.DRUID = {
    {
        key = "druidFormDelay", kind = "number", name = "Warn after seconds out of form", default = 8,
        min = 3, max = 30, unit = " s",
        note = "How long you can be out of your form before the line shows, so you have time to heal and go back: 3 to 30 "
            .. "seconds. The seconds before a fight count too, so you see it at once when you start one without the form."
    }
}

local REMINDERS = {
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
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.DRUID = {
    missing = { text = "You don't have an active {buff}", spellID = 1126, name = "Mark of the Wild" },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 467, name = "Thorns" },
    wrong = { text = "Switch to {buff}", spellID = 768, name = "Cat Form" }
}
