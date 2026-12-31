local _, ns = ...

-- The PvP items that Honor does not buy (FRV-683), written by hand from what PvP guides name (FRV-663) and checked by
-- their names in the client's tables and on Wowhead: from Pix Xizzix for Tarnished Undermine Reals, from quests, and
-- for the standing with a battleground's faction (for hunters also two of Mount Hyjal). How they enter the plan:
-- Plan.lua; what is left for one and its line: Picks.lua. Of the battleground vendors' stock (FRV-1256: the maintainer's own
-- records of two of them, ForeverDB for the others) every piece of gear is here in its highest version. Left out, with the
-- table on FRV-1256: the versions for lower levels, ammo, food, potions and bandages (used up), tabards, mounts, battle
-- standards and quest starters.

local pairs = pairs

-- The standings as the game counts them (Friendly 5 ... Exalted 8)
local FRIENDLY, HONORED, REVERED, EXALTED = 5, 6, 7, 8

-- What an effect without a stat is worth, in the built-in weights' points (ns.FLAT_BONUS has the same scale): a
-- trinket's use, run speed as the enchant of it, a relic for who plays that way ({ [profile] = points })
local USED, FASTER = { flat = 15 }, { flat = 4.5 }
-- 5 mana every 5 seconds; what the item adds in some areas only is not counted
local MANA = { flat = { caster = 3.5, healer = 10 } }
-- What holds a hunter's ammo: for bows and crossbows, for guns
local QUIVER = { effect = "ranged_speed", weapons = { [2] = true, [18] = true } }
local POUCH = { effect = "ranged_speed", weapons = { [3] = true } }
local CASTER_RELIC, HEALER_RELIC, MELEE_RELIC = { caster = 10 }, { healer = 10 }, { agility = 10, strength = 10 }

-- The classes that use an item: by what it gives, by its armor, by the weapon
local DRUID = { DRUID = true }
local HUNTER = { HUNTER = true }
local MAGE = { MAGE = true }
local PALADIN = { PALADIN = true }
local PRIEST = { PRIEST = true }
local ROGUE = { ROGUE = true }
local SHAMAN = { SHAMAN = true }
local WARRIOR = { WARRIOR = true }
local DAGGER_USERS = { HUNTER = true, ROGUE = true }
local FIRE_USERS = { MAGE = true, WARLOCK = true }
local LEATHER = { ROGUE = true, DRUID = true }
local MAIL = { HUNTER = true, SHAMAN = true }
local PLATE = { WARRIOR = true, PALADIN = true }
local SHADOW_USERS = { PRIEST = true, WARLOCK = true }
local BOW_USERS = { WARRIOR = true, HUNTER = true, ROGUE = true }
local CLOTH = { PRIEST = true, MAGE = true, WARLOCK = true }
local STRONG_AXE = { WARRIOR = true, PALADIN = true, SHAMAN = true }
local STRONG_MACE = { WARRIOR = true, PALADIN = true, ROGUE = true, SHAMAN = true }
local ONE_HAND_MACE = { WARRIOR = true, ROGUE = true, SHAMAN = true }
local SHIELD_USERS = { WARRIOR = true, PALADIN = true, SHAMAN = true }
local HEALING = { PALADIN = true, SHAMAN = true, DRUID = true, PRIEST = true }
local MACE_USERS = { WARRIOR = true, PALADIN = true, SHAMAN = true, DRUID = true }
local STAFF_USERS = { SHAMAN = true, DRUID = true, PRIEST = true, MAGE = true, WARLOCK = true }
local MAGIC = { PALADIN = true, SHAMAN = true, DRUID = true, PRIEST = true, MAGE = true, WARLOCK = true }
local PHYSICAL = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, SHAMAN = true, DRUID = true }
local ALL = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, SHAMAN = true, DRUID = true, PRIEST = true,
    MAGE = true, WARLOCK = true }

-- [faction's key] = the faction of the Alliance and of the Horde, with its ID and its name as the line says it
ns.REPUTATIONS = {
    valley = { Alliance = { id = 730, name = "the Stormpike Guard" },
        Horde = { id = 729, name = "the Frostwolf Clan" } },
    gulch = { Alliance = { id = 890, name = "the Silverwing Sentinels" },
        Horde = { id = 889, name = "the Warsong Outriders" } },
    basin = { Alliance = { id = 509, name = "the League of Arathor" }, Horde = { id = 510, name = "the Defilers" } },
    islands = { Alliance = { id = 2799, name = "the Theramore Expeditionary Force" },
        Horde = { id = 2798, name = "the Darkspear Raiders" } },
    city = { Alliance = { id = 47, name = "Ironforge" }, Horde = { id = 76, name = "Orgrimmar" } },
    watchers = { Alliance = { id = 2819, name = "the Watchers" }, Horde = { id = 2819, name = "the Watchers" } },
    barkskin = { Alliance = { id = 2747, name = "Barkskin Burrow" }, Horde = { id = 2747, name = "Barkskin Burrow" } }
}
-- [battleground] = the faction whose reputation its games give
ns.BATTLEGROUND_REPUTATION = { [1] = "valley", [2] = "gulch", [3] = "basin", [1157] = "islands" }

-- [quest] = its name, where it is done, and the items it asks for when it counts some
ns.QUESTS = {
    [8949] = { name = "Falrin's Vendetta", place = "Dire Maul", item = 21982, itemName = "Ogre Warbeads", count = 25 },
    [5944] = { name = "In Dreams", place = "the Plaguelands" },
    [5102] = { name = "General Drakkisath's Demise", place = "Blackrock Spire" },
    [4974] = { name = "For The Horde!", place = "Blackrock Spire" }
}

-- A pick: { slot and faction (nil: both) as in Data/Items.lua, classes = { [class] = true }, source, what it needs }.
-- extra: flat = what it gives besides its stats, unique = only one of these can be worn, relic = true, effect = a key of
-- ns.L.PICK_EFFECTS: no weights tell what this one is worth, so it is only listed, weapons = { [weapon subclass] = true }
-- of the ranged weapons it is for
local function Pick(source, slot, classes, extra)
    local pick = { source = source, slot = slot, classes = classes }
    for key, value in pairs(extra or {}) do
        pick[key] = value
    end
    return pick
end

-- For Tarnished Undermine Reals: reals = the price
local function Real(slot, classes, reals, extra)
    local pick = Pick("real", slot, classes, extra)
    pick.reals = reals
    return pick
end

-- A quest's reward: quest = { [the player's faction] = a quest of ns.QUESTS }
local function Quest(slot, classes, alliance, horde, extra)
    local pick = Pick("quest", slot, classes, extra)
    pick.quest = { Alliance = alliance, Horde = horde }
    return pick
end

-- Sold for gold from a standing on: reputation = a key of ns.REPUTATIONS, standing, gold = the price in copper
local function Standing(slot, classes, reputation, standing, gold, faction, extra)
    local pick = Pick("reputation", slot, classes, extra)
    pick.reputation, pick.standing, pick.gold, pick.faction = reputation, standing, gold, faction
    return pick
end

-- [item] = its pick
ns.PICKS = {
    -- Pix Xizzix, Booty Bay: cloaks
    [272414] = Real("back", PHYSICAL, 75), -- Howler's Furs
    [272415] = Real("back", PHYSICAL, 75), -- Stalwart Cloak
    [272411] = Real("back", MAGIC, 75), -- Arcanoweave Cloak
    [272413] = Real("back", HEALING, 75), -- Drape of Recovery
    -- rings
    [272408] = Real("finger", PHYSICAL, 75), -- Cutthroat's Signet
    [272409] = Real("finger", PLATE, 75), -- Ring of Awareness
    [272406] = Real("finger", MAGIC, 75), -- Channeler's Ring
    [272407] = Real("finger", HEALING, 75), -- Blessed Band of Light
    -- belts, one or more for each class
    [272403] = Real("waist", WARRIOR, 100), -- Valiant's Waistguard
    [272404] = Real("waist", PALADIN, 100), -- Vindicator's Belt
    [272405] = Real("waist", PALADIN, 100), -- Redeemer's Waistcord
    [272397] = Real("waist", HUNTER, 100), -- Ranger's Belt
    [272395] = Real("waist", ROGUE, 100), -- Assassin's Waistguard
    [272410] = Real("waist", SHAMAN, 100), -- Windseeker's Belt
    [272399] = Real("waist", SHAMAN, 100), -- Stormseeker's Girdle
    [272402] = Real("waist", SHAMAN, 100), -- Prophet's Waistcord
    [272396] = Real("waist", DRUID, 100), -- Shifter's Belt
    [272401] = Real("waist", DRUID, 100), -- Elunite Cord
    [272398] = Real("waist", DRUID, 100), -- Caretaker's Cord
    [272393] = Real("waist", CLOTH, 100), -- Magician's Cord
    [272394] = Real("waist", PRIEST, 100), -- Penitent's Cinch
    -- trinkets: one of them can be worn
    [272437] = Real("trinket", PHYSICAL, 125, { unique = "undermine", flat = 15 }), -- Adaptive Combat Assistant
    [272440] = Real("trinket", PLATE, 125, { unique = "undermine", flat = 15 }), -- Defender's Grip Stabilizer
    [272438] = Real("trinket", MAGIC, 125, { unique = "undermine", flat = 15 }), -- Weakness Analyzer
    [272439] = Real("trinket", HEALING, 125, { unique = "undermine", flat = 15 }), -- Serenity Field
    -- relics
    [272427] = Real("ranged", DRUID, 50, { flat = CASTER_RELIC, relic = true }), -- Howling Idol
    [272428] = Real("ranged", DRUID, 50, { flat = MELEE_RELIC, relic = true }), -- Enraged Idol
    [272429] = Real("ranged", DRUID, 50, { flat = HEALER_RELIC, relic = true }), -- Idol of Synthesis
    [272430] = Real("ranged", DRUID, 50, { flat = CASTER_RELIC, relic = true }), -- Swarming Idol
    [272431] = Real("ranged", SHAMAN, 50, { flat = HEALER_RELIC, relic = true }), -- Tidal Totem
    [272432] = Real("ranged", SHAMAN, 50, { flat = MELEE_RELIC, relic = true }), -- Totem of the Maelstrom
    [272433] = Real("ranged", SHAMAN, 50, { flat = CASTER_RELIC, relic = true }), -- Burning Totem
    [272434] = Real("ranged", PALADIN, 50, { flat = MELEE_RELIC, relic = true }), -- Sentinel's Libram
    [272435] = Real("ranged", PALADIN, 50, { flat = MELEE_RELIC, relic = true }), -- Libram of Law
    [272436] = Real("ranged", PALADIN, 50, { flat = HEALER_RELIC, relic = true }), -- Libram of Economy
    -- Quests: the Beads of Ogre, and those a hunter takes besides
    [22150] = Quest("neck", PHYSICAL, 8949, 8949), -- Beads of Ogre Might
    [22149] = Quest("neck", MAGIC, 8949, 8949), -- Beads of Ogre Mojo
    [15411] = Quest("neck", HUNTER, 5944, 5944), -- Mark of Fordring
    [13965] = Quest("trinket", HUNTER, 5102, 4974, USED), -- Blackhand's Breadth
    [13966] = Quest("trinket", HUNTER, 5102, 4974, USED), -- Mark of Tyranny
    -- Alterac Valley
    [19097] = Standing("neck", PHYSICAL, "valley", HONORED, 71648, "Alliance"), -- Stormpike Soldier's Pendant
    [19095] = Standing("neck", PHYSICAL, "valley", HONORED, 71648, "Horde"), -- Frostwolf Legionnaire's Pendant
    [19098] = Standing("neck", MAGIC, "valley", HONORED, 71648, "Alliance"), -- Stormpike Sage's Pendant
    [19096] = Standing("neck", MAGIC, "valley", HONORED, 71648, "Horde"), -- Frostwolf Advisor's Pendant
    [19084] = Standing("back", PHYSICAL, "valley", HONORED, 75500, "Alliance"), -- Stormpike Soldier's Cloak
    [19083] = Standing("back", PHYSICAL, "valley", HONORED, 75224, "Horde"), -- Frostwolf Legionnaire's Cloak
    [19086] = Standing("back", MAGIC, "valley", HONORED, 76045, "Alliance"), -- Stormpike Sage's Cloak
    [19085] = Standing("back", MAGIC, "valley", HONORED, 75776, "Horde"), -- Frostwolf Advisor's Cloak
    [19091] = Standing("waist", PLATE, "valley", HONORED, 47443, "Alliance"), -- Stormpike Plate Girdle
    [19087] = Standing("waist", PLATE, "valley", HONORED, 50881, "Horde"), -- Frostwolf Plate Belt
    [19092] = Standing("waist", MAIL, "valley", HONORED, 71165, "Alliance"), -- Stormpike Mail Girdle
    [19088] = Standing("waist", MAIL, "valley", HONORED, 76597, "Horde"), -- Frostwolf Mail Belt
    [19093] = Standing("waist", LEATHER, "valley", HONORED, 59304, "Alliance"), -- Stormpike Leather Girdle
    [19089] = Standing("waist", LEATHER, "valley", HONORED, 59304, "Horde"), -- Frostwolf Leather Belt
    [19094] = Standing("waist", CLOTH, "valley", HONORED, 47443, "Alliance"), -- Stormpike Cloth Girdle
    [19090] = Standing("waist", CLOTH, "valley", HONORED, 51428, "Horde"), -- Frostwolf Cloth Belt
    [19100] = Standing("onehand", DAGGER_USERS, "valley", REVERED, 316503, "Alliance"), -- Electrified Dagger
    [19099] = Standing("onehand", DAGGER_USERS, "valley", REVERED, 315329, "Horde"), -- Glacial Blade
    [19102] = Standing("twohand", STAFF_USERS, "valley", REVERED, 398525, "Alliance"), -- Crackling Staff
    [19101] = Standing("twohand", STAFF_USERS, "valley", REVERED, 397057, "Horde"), -- Whiteout Staff
    [19104] = Standing("onehand", STRONG_MACE, "valley", REVERED, 321137, "Alliance"), -- Stormstrike Hammer
    [19103] = Standing("onehand", STRONG_AXE, "valley", REVERED, 319995, "Horde"), -- Frostbite
    [19319] = Standing("quiver", HUNTER, "valley", REVERED, 350000, nil, QUIVER), -- Harpy Hide Quiver
    [19320] = Standing("pouch", HUNTER, "valley", REVERED, 350000, nil, POUCH), -- Gnoll Skin Bandolier
    [19325] = Standing("finger", PHYSICAL, "valley", EXALTED, 755555, nil, { unique = "don" }), -- Don Julio's Band
    [21563] = Standing("finger", MAGIC, "valley", EXALTED, 755555, nil, { unique = "don" }), -- Don Rodrigo's Band
    [19323] = Standing("twohand", MACE_USERS, "valley", EXALTED, 1564900), -- The Unstoppable Force
    [19321] = Standing("shield", SHIELD_USERS, "valley", EXALTED, 795297), -- The Immovable Object
    [19324] = Standing("onehand", ROGUE, "valley", EXALTED, 1256618), -- The Lobotomizer
    [19308] = Standing("held", MAGE, "valley", EXALTED, 500000), -- Tome of Arcane Domination
    [19309] = Standing("held", SHADOW_USERS, "valley", EXALTED, 500000), -- Tome of Shadow Force
    [19310] = Standing("held", MAGE, "valley", EXALTED, 500000), -- Tome of the Ice Lord
    [19311] = Standing("held", FIRE_USERS, "valley", EXALTED, 500000), -- Tome of Fiery Arcana
    [19312] = Standing("held", HEALING, "valley", EXALTED, 500000), -- Lei of the Lifegiver
    [19315] = Standing("held", MAGIC, "valley", EXALTED, 500000), -- Therazane's Touch
    -- Warsong Gulch
    [21565] = Standing("trinket", MAGIC, "gulch", FRIENDLY, 40000), -- Rune of Perfection
    [21567] = Standing("trinket", ALL, "gulch", FRIENDLY, 40000), -- Rune of Duty
    [19514] = Standing("finger", PHYSICAL, "gulch", HONORED, 75000, "Alliance"), -- Protector's Band
    [19510] = Standing("finger", PHYSICAL, "gulch", HONORED, 75000, "Horde"), -- Legionnaire's Band
    [19522] = Standing("finger", MAGIC, "gulch", HONORED, 75000, "Alliance"), -- Lorekeeper's Ring
    [19518] = Standing("finger", MAGIC, "gulch", HONORED, 75000, "Horde"), -- Advisor's Ring
    [19538] = Standing("neck", PHYSICAL, "gulch", HONORED, 75000, "Alliance"), -- Sentinel's Medallion
    [19534] = Standing("neck", PHYSICAL, "gulch", HONORED, 75000, "Horde"), -- Scout's Medallion
    [19530] = Standing("back", HEALING, "gulch", HONORED, 85492, "Alliance"), -- Caretaker's Cape
    [19526] = Standing("back", HEALING, "gulch", HONORED, 90580, "Horde"), -- Battle Healer's Cloak
    [19546] = Standing("onehand", DAGGER_USERS, "gulch", REVERED, 280715, "Alliance"), -- Sentinel's Blade
    [19542] = Standing("onehand", DAGGER_USERS, "gulch", REVERED, 297673, "Horde"), -- Scout's Blade
    [19554] = Standing("onehand", PLATE, "gulch", REVERED, 274611, "Alliance"), -- Protector's Sword
    [19550] = Standing("onehand", PLATE, "gulch", REVERED, 274611, "Horde"), -- Legionnaire's Sword
    [19562] = Standing("ranged", BOW_USERS, "gulch", REVERED, 205958, "Alliance"), -- Outrunner's Bow
    [19558] = Standing("ranged", BOW_USERS, "gulch", REVERED, 220059, "Horde"), -- Outrider's Bow
    [19570] = Standing("twohand", STAFF_USERS, "gulch", REVERED, 356148, "Alliance"), -- Lorekeeper's Staff
    [19566] = Standing("twohand", STAFF_USERS, "gulch", REVERED, 350857, "Horde"), -- Advisor's Gnarled Staff
    [19578] = Standing("wrist", PLATE, "gulch", EXALTED, 88497), -- Berserker Bracers
    [19582] = Standing("wrist", MAIL, "gulch", EXALTED, 121103), -- Windtalker's Wristguards
    [19587] = Standing("wrist", LEATHER, "gulch", EXALTED, 100919), -- Forest Stalker's Bracers
    [19595] = Standing("wrist", CLOTH, "gulch", EXALTED, 87549), -- Dryad's Wrist Bindings
    [22672] = Standing("legs", PLATE, "gulch", EXALTED, 166347, "Alliance"), -- Sentinel's Plate Legguards
    [22651] = Standing("legs", PLATE, "gulch", EXALTED, 165737, "Horde"), -- Outrider's Plate Legguards
    [22753] = Standing("legs", PALADIN, "gulch", EXALTED, 171358, "Alliance"), -- Sentinel's Lamellar Legguards
    [22748] = Standing("legs", MAIL, "gulch", EXALTED, 242207, "Alliance"), -- Sentinel's Chain Leggings
    [22673] = Standing("legs", MAIL, "gulch", EXALTED, 250460, "Horde"), -- Outrider's Chain Leggings
    [22676] = Standing("legs", SHAMAN, "gulch", EXALTED, 253253, "Horde"), -- Outrider's Mail Leggings
    [22749] = Standing("legs", LEATHER, "gulch", EXALTED, 211086, "Alliance"), -- Sentinel's Leather Pants
    [22740] = Standing("legs", LEATHER, "gulch", EXALTED, 219678, "Horde"), -- Outrider's Leather Pants
    [22750] = Standing("legs", DRUID, "gulch", EXALTED, 211869, "Alliance"), -- Sentinel's Lizardhide Pants
    [22741] = Standing("legs", DRUID, "gulch", EXALTED, 220461, "Horde"), -- Outrider's Lizardhide Pants
    [22752] = Standing("legs", CLOTH, "gulch", EXALTED, 170748, "Alliance"), -- Sentinel's Silk Leggings
    [22747] = Standing("legs", CLOTH, "gulch", EXALTED, 167633, "Horde"), -- Outrider's Silk Leggings
    -- Arathi Basin
    [20071] = Standing("trinket", ALL, "basin", FRIENDLY, 41230, "Alliance", USED), -- Talisman of Arathor
    [20072] = Standing("trinket", ALL, "basin", FRIENDLY, 41230, "Horde", USED), -- Defiler's Talisman
    [20073] = Standing("back", PHYSICAL, "basin", EXALTED, 121395, "Alliance"), -- Cloak of the Honor Guard
    [20068] = Standing("back", PHYSICAL, "basin", EXALTED, 131769, "Horde"), -- Deathguard's Cloak
    [20041] = Standing("waist", WARRIOR, "basin", HONORED, 56764, "Alliance"), -- Highlander's Plate Girdle
    [20204] = Standing("waist", WARRIOR, "basin", HONORED, 56148, "Horde"), -- Defiler's Plate Girdle
    [20048] = Standing("feet", WARRIOR, "basin", REVERED, 89656, "Alliance", FASTER), -- Highlander's Plate Greaves
    [20208] = Standing("feet", WARRIOR, "basin", REVERED, 85492, "Horde", FASTER), -- Defiler's Plate Greaves
    [20057] = Standing("shoulder", WARRIOR, "basin", EXALTED, 123274, "Alliance"), -- Highlander's Plate Spaulders
    [20212] = Standing("shoulder", WARRIOR, "basin", EXALTED, 127540, "Horde"), -- Defiler's Plate Spaulders
    [20042] = Standing("waist", PALADIN, "basin", HONORED, 56972, "Alliance"), -- Highlander's Lamellar Girdle
    [20049] = Standing("feet", PALADIN, "basin", REVERED, 89975, "Alliance", FASTER), -- Highlander's Lamellar Greaves
    [20058] = Standing("shoulder", PALADIN, "basin", EXALTED, 123744, "Alliance"), -- Highlander's Lamellar Spaulders
    [20043] = Standing("waist", HUNTER, "basin", HONORED, 88066, "Alliance"), -- Highlander's Chain Girdle
    [20150] = Standing("waist", HUNTER, "basin", HONORED, 83877, "Horde"), -- Defiler's Chain Girdle
    [20050] = Standing("feet", HUNTER, "basin", REVERED, 136031, "Alliance", FASTER), -- Highlander's Chain Greaves
    [20154] = Standing("feet", HUNTER, "basin", REVERED, 128288, "Horde", FASTER), -- Defiler's Chain Greaves
    [20055] = Standing("shoulder", HUNTER, "basin", EXALTED, 184337, "Alliance"), -- Highlander's Chain Pauldrons
    [20158] = Standing("shoulder", HUNTER, "basin", EXALTED, 196466, "Horde"), -- Defiler's Chain Pauldrons
    [20195] = Standing("waist", SHAMAN, "basin", HONORED, 87729, "Horde"), -- Defiler's Mail Girdle
    [20199] = Standing("feet", SHAMAN, "basin", REVERED, 134092, "Horde", FASTER), -- Defiler's Mail Greaves
    [20203] = Standing("shoulder", SHAMAN, "basin", EXALTED, 199928, "Horde"), -- Defiler's Mail Pauldrons
    [20045] = Standing("waist", ROGUE, "basin", HONORED, 73921, "Alliance"), -- Highlander's Leather Girdle
    [20190] = Standing("waist", ROGUE, "basin", HONORED, 71783, "Horde"), -- Defiler's Leather Girdle
    [20052] = Standing("feet", ROGUE, "basin", REVERED, 102849, "Alliance", FASTER), -- Highlander's Leather Boots
    [20186] = Standing("feet", ROGUE, "basin", REVERED, 103227, "Horde", FASTER), -- Defiler's Leather Boots
    [20059] = Standing("shoulder", ROGUE, "basin", EXALTED, 159473, "Alliance"), -- Highlander's Leather Shoulders
    [20194] = Standing("shoulder", ROGUE, "basin", EXALTED, 160616, "Horde"), -- Defiler's Leather Shoulders
    [20046] = Standing("waist", DRUID, "basin", HONORED, 74180, "Alliance"), -- Highlander's Lizardhide Girdle
    [20171] = Standing("waist", DRUID, "basin", HONORED, 70149, "Horde"), -- Defiler's Lizardhide Girdle
    [20053] = Standing("feet", DRUID, "basin", REVERED, 103238, "Alliance", FASTER), -- Highlander's Lizardhide Boots
    [20167] = Standing("feet", DRUID, "basin", REVERED, 103637, "Horde", FASTER), -- Defiler's Lizardhide Boots
    [20060] = Standing("shoulder", DRUID, "basin", EXALTED, 160061, "Alliance"), -- Highlander's Lizardhide Shoulders
    [20175] = Standing("shoulder", DRUID, "basin", EXALTED, 161219, "Horde"), -- Defiler's Lizardhide Shoulders
    [20047] = Standing("waist", CLOTH, "basin", HONORED, 59557, "Alliance"), -- Highlander's Cloth Girdle
    [20163] = Standing("waist", CLOTH, "basin", HONORED, 60191, "Horde"), -- Defiler's Cloth Girdle
    [20054] = Standing("feet", CLOTH, "basin", REVERED, 82910, "Alliance", FASTER), -- Highlander's Cloth Boots
    [20159] = Standing("feet", CLOTH, "basin", REVERED, 89016, "Horde", FASTER), -- Defiler's Cloth Boots
    [20061] = Standing("shoulder", CLOTH, "basin", EXALTED, 128505, "Alliance"), -- Highlander's Epaulets
    [20176] = Standing("shoulder", CLOTH, "basin", EXALTED, 129445, "Horde"), -- Defiler's Epaulets
    [20069] = Standing("twohand", STAFF_USERS, "basin", EXALTED, 550995, "Alliance"), -- Ironbark Staff
    [20220] = Standing("twohand", STAFF_USERS, "basin", EXALTED, 504598, "Horde"), -- Ironbark Staff
    [20070] = Standing("mainhand", STAFF_USERS, "basin", EXALTED, 442362, "Alliance"), -- Sageclaw
    [20214] = Standing("mainhand", STAFF_USERS, "basin", EXALTED, 428268, "Horde"), -- Mindfang
    -- Darkspear Islands
    [271903] = Standing("trinket", MAGIC, "islands", FRIENDLY, 69357, "Alliance", MANA), -- Enriched Seal
    [272061] = Standing("trinket", MAGIC, "islands", FRIENDLY, 70578, "Horde", MANA), -- Darkspear Voodoo Seal
    [271906] = Standing("trinket", ALL, "islands", FRIENDLY, 70106, "Alliance"), -- Volunteer's Lucky Seal
    [272060] = Standing("trinket", ALL, "islands", FRIENDLY, 70335, "Horde"), -- Relentless Raider's Seal
    [271908] = Standing("finger", PHYSICAL, "islands", HONORED, 120578, "Alliance"), -- Theramore Signet
    [272064] = Standing("finger", PHYSICAL, "islands", HONORED, 113345, "Horde"), -- Insurgent's Band
    [271913] = Standing("finger", MAGIC, "islands", HONORED, 111169, "Alliance"), -- Militant's Band
    [272068] = Standing("finger", MAGIC, "islands", HONORED, 115038, "Horde"), -- Darkspear Signet
    [271917] = Standing("neck", MAGIC, "islands", HONORED, 112862, "Alliance"), -- Seal of the Expedition
    [272072] = Standing("neck", MAGIC, "islands", HONORED, 116720, "Horde"), -- Darkspear Warding Pendant
    [271907] = Standing("back", MAGIC, "islands", HONORED, 90110, "Alliance"), -- Expeditionary's Cape
    [272063] = Standing("back", MAGIC, "islands", HONORED, 84689, "Horde"), -- Darkspear Raider's Cloak
    [271924] = Standing("twohand", SHIELD_USERS, "islands", REVERED, 371475, "Alliance"), -- Rebels' Rugged Reaper
    [272079] = Standing("twohand", SHIELD_USERS, "islands", REVERED, 347545, "Horde"), -- Darkspear Raider's Reaper
    [271928] = Standing("mainhand", STAFF_USERS, "islands", REVERED, 301415, "Alliance"), -- Clever Expeditionary's Spellblade
    [272083] = Standing("mainhand", STAFF_USERS, "islands", REVERED, 282265, "Horde"), -- Darkspear Insurgent's Spellblade
    [271932] = Standing("held", MAGIC, "islands", REVERED, 110730, "Alliance"), -- Insurgent's Manifesto
    [272087] = Standing("held", MAGIC, "islands", REVERED, 114585, "Horde"), -- Tome of the Darkspear Prophecy
    [271936] = Standing("mainhand", ONE_HAND_MACE, "islands", REVERED, 288690, "Alliance"), -- Guerrilla's Jagged Mace
    [272091] = Standing("mainhand", ONE_HAND_MACE, "islands", REVERED, 290705, "Horde"), -- Darkspear Skirmisher's Bludgeon
    [271953] = Standing("shoulder", CLOTH, "islands", EXALTED, 125885, "Alliance"), -- Theramore Shoulderpads
    [272103] = Standing("shoulder", CLOTH, "islands", EXALTED, 124455, "Horde"), -- Darkspear Shoulderpads
    [271954] = Standing("shoulder", DRUID, "islands", EXALTED, 158370, "Alliance"), -- Theramore Shoulders
    [272104] = Standing("shoulder", DRUID, "islands", EXALTED, 156570, "Horde"), -- Darkspear Shoulders
    [271955] = Standing("shoulder", LEATHER, "islands", EXALTED, 158959, "Alliance"), -- Theramore Pauldrons
    [272105] = Standing("shoulder", LEATHER, "islands", EXALTED, 157161, "Horde"), -- Darkspear Pauldrons
    [271956] = Standing("shoulder", MAIL, "islands", EXALTED, 191775, "Alliance"), -- Theramore Epaulets
    [272106] = Standing("shoulder", MAIL, "islands", EXALTED, 189615, "Horde"), -- Darkspear Epaulets
    [271957] = Standing("shoulder", PALADIN, "islands", EXALTED, 223145, "Alliance"), -- Theramore Mantle
    [272107] = Standing("shoulder", PALADIN, "islands", EXALTED, 220640, "Horde"), -- Darkspear Mantle
    [271959] = Standing("shoulder", PLATE, "islands", EXALTED, 224765, "Alliance"), -- Theramore Spaulders
    [272108] = Standing("shoulder", PLATE, "islands", EXALTED, 221460, "Horde"), -- Darkspear Spaulders
    [271940] = Standing("hands", PLATE, "islands", EXALTED, 151569, "Alliance"), -- Theramore Gauntlets
    [272095] = Standing("hands", PLATE, "islands", EXALTED, 141647, "Horde"), -- Raider Gauntlets
    [271945] = Standing("hands", CLOTH, "islands", EXALTED, 87667, "Alliance"), -- Theramore Handwraps
    [272097] = Standing("hands", CLOTH, "islands", EXALTED, 81107, "Horde"), -- Raider Handwraps
    [271948] = Standing("hands", LEATHER, "islands", EXALTED, 111630, "Alliance"), -- Theramore Gloves
    [272099] = Standing("hands", LEATHER, "islands", EXALTED, 102970, "Horde"), -- Raider Gloves
    [271950] = Standing("hands", SHAMAN, "islands", EXALTED, 121125, "Alliance"), -- Theramore Handguards
    [272101] = Standing("hands", SHAMAN, "islands", EXALTED, 123525, "Horde"), -- Raider Handguards
    -- Mount Hyjal, for hunters
    [275981] = Standing("finger", HUNTER, "watchers", EXALTED, 200000), -- Warden's Signet of Ferocity
    [274419] = Standing("twohand", HUNTER, "barkskin", REVERED, 279616) -- Bear Poking Stick
}
