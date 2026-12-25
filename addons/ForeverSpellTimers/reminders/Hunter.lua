local _, ns = ...

-- The Hunter's reminders: his Aspects, Trueshot Aura, his tracking, pet and ammo.
-- What an entry can hold is explained in reminders/Registry.lua

local RanksOf = ns.RanksOf

-- Seconds from a cast to the end, the same for every rank (build 1.60.1.71427)
local TRUESHOT_AURA_SECONDS = 1800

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

ns.REMINDER_TALENTS.HUNTER = { LONE_WOLF }

-- The options several of the reminders go by; they stand above them on the class's tab
ns.REMINDER_CLASS_OPTIONS.HUNTER = {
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
}

local REMINDERS = {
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
    }
}
for _, entry in ipairs(REMINDERS) do
    ns.REMINDERS[#ns.REMINDERS + 1] = entry
end

ns.REMINDER_SAMPLES.HUNTER = {
    missing = { text = "You don't have an active Aspect", spellID = 13165 },
    expiring = { text = "Refresh your {buff} before it expires", spellID = 19506, name = "Trueshot Aura" },
    wrong = { text = "Switch to {buff}", spellID = 13165, name = "Aspect of the Hawk" }
}
