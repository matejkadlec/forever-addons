local _, ns = ...

-- The Shaman's reminders: the weapon imbue, the shield and the totems.
-- What an entry can hold is explained in reminders/Registry.lua

local JoinLists = ns.JoinLists

-- Seconds from a cast to the end (build 1.60.1.71619): Water Shield and Lightning Shield
local SHAMAN_SHIELD_SECONDS = 600

-- The spells that put each imbue on a weapon, and Water Shield, a Restoration talent on Forever
local ROCKBITER_WEAPON = { 8017, 8018, 8019, 10399, 16314, 16315, 16316 }
local FLAMETONGUE_WEAPON = { 8024, 8027, 8030, 16339, 16341, 16342 }
local FROSTBRAND_WEAPON = { 8033, 8038, 10456, 16355, 16356 }
local WINDFURY_WEAPON = { 8232, 8235, 10486, 16362 }
local WATER_SHIELD = 408510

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

local REMINDERS = {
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
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.SHAMAN = {
    missing = { text = "You don't have a weapon imbue on your main hand", spellID = 8017 },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 324, name = "Lightning Shield" },
    wrong = { text = "Switch to {buff} on your main hand", spellID = 8232, name = "Windfury Weapon" }
}
