local _, ns = ...

-- What Data/Enchants.lua cannot tell by its stats (FRV-684), written by hand.

-- [enchantment] = its worth in PvP, for an effect that is no stat, on top of the stats it has: one number for everybody
-- or { [profile of ns.WEIGHTS] = number }, a profile not named gets nothing from it. In the points of that profile,
-- about what so much of its main stat is worth. Estimates: nobody measured them
ns.ENCHANT_VALUES = {
    -- Boots: Speed comes before every stat, Minor Speed after the good ones
    [8737] = 15,
    [911] = 4.5,
    -- Weapons: Crusader, Lifestealing, Fiery Weapon, Icy Chill, Unholy Weapon, the Weapon Chain (cannot be disarmed)
    [1900] = { strength = 30, agility = 22 },
    [1898] = { strength = 14, agility = 14 },
    [803] = { strength = 12, agility = 13 },
    [1894] = { strength = 12, agility = 12 },
    [1899] = { strength = 8, agility = 8 },
    [37] = { strength = 16, agility = 12 },
    -- Shields: the Thorium, Mithril and Iron Spike
    [1704] = { strength = 6 },
    [463] = { strength = 4 },
    [43] = { strength = 2 },
    -- Cloak: Stealth
    [910] = { agility = 4 }
}

-- [spell of ns.ENCHANTS] = the content it waits for: nobody can have it on Forever yet, so it is never offered (FRV-1148).
-- The client's tables hold these enchants all the same. Delete a raid's lines when it opens. Not open on 26 Dec 2026:
-- all raids but Barrow Deeps, Hyjal Summit and Onyxia's Lair
ns.ENCHANTS_NOT_OPEN = {
    -- Head and legs, one for each class: Zandalar Tribe, with a Punctured Voodoo Doll
    [24149] = "Zul'Gurub",
    [24160] = "Zul'Gurub",
    [24161] = "Zul'Gurub",
    [24162] = "Zul'Gurub",
    [24163] = "Zul'Gurub",
    [24164] = "Zul'Gurub",
    [24165] = "Zul'Gurub",
    [24167] = "Zul'Gurub",
    [24168] = "Zul'Gurub",
    -- Shoulders: the Signets of the Zandalar
    [24420] = "Zul'Gurub",
    [24421] = "Zul'Gurub",
    [24422] = "Zul'Gurub",
    -- Savage Guard, from Zanza the Restless
    [28161] = "Zul'Gurub",
    -- Shoulders, from Sapphiron
    [29467] = "Naxxramas",
    [29475] = "Naxxramas",
    [29480] = "Naxxramas",
    [29483] = "Naxxramas",
    -- Core Armor Kit, Weapon - Spell Power and Healing Power, Biznicks 247x128 Accurascope
    [22725] = "Molten Core",
    [22749] = "Molten Core",
    [22750] = "Molten Core",
    [22779] = "Molten Core",
    -- Gloves: Threat, Shadow, Frost, Fire and Healing Power, Superior Agility
    [25072] = "Ahn'Qiraj",
    [25073] = "Ahn'Qiraj",
    [25074] = "Ahn'Qiraj",
    [25078] = "Ahn'Qiraj",
    [25079] = "Ahn'Qiraj",
    [25080] = "Ahn'Qiraj",
    -- Cloak: Stealth, Subtlety, Dodge
    [25083] = "Ahn'Qiraj",
    [25084] = "Ahn'Qiraj",
    [25086] = "Ahn'Qiraj",
    -- Wolfshead Trophy: a leftover of another game, sold only by vendors Forever does not have
    [432190] = "Season of Discovery"
}

-- The schools a class hurts with, for an enchant of one school ("Frost Damage +20")
ns.CLASS_SCHOOLS = {
    MAGE = { FROST = true, FIRE = true, ARCANE = true },
    WARLOCK = { SHADOW = true, FIRE = true },
    PRIEST = { SHADOW = true, HOLY = true },
    SHAMAN = { NATURE = true, FIRE = true, FROST = true },
    DRUID = { NATURE = true, ARCANE = true },
    PALADIN = { HOLY = true }
}

-- The usual seconds between two hits of a weapon: "Weapon Damage +7" is that much over them as damage per second
ns.WEAPON_SPEEDS = { onehand = 2.5, twohand = 3.4, ranged = 2.9 }
-- So much of these is worth one point of a stat that has a weight
ns.STAT_AS = { HEALTH = { "STAMINA", 10 }, MANA = { "INTELLECT", 15 } }
