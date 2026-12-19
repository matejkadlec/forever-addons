local _, ns = ...

-- What a stat is worth, for players without the Pawn AddOn (FRV-680), written by hand. Only "ranged" comes from a
-- player's own weights (the maintainer's PvP hunter, FRV-663); the other four are starting values nobody measured
-- (estimate = true), and the plan says so.

-- [profile] = { stats = { [stat] = its worth }, estimate }. A stat is the name C_Item.GetItemStats gives without its
-- ITEM_MOD_ and _SHORT; ARMOR is the armor, MELEE_DPS and RANGED_DPS are a weapon's damage per second. A rating is
-- worth that much per 1% (ns.RATINGS)
ns.WEIGHTS = {
    ranged = { stats = { AGILITY = 1, ATTACK_POWER = 0.31, RANGED_ATTACK_POWER = 0.31, RANGED_DPS = 4.28, MELEE_DPS = 0.3,
        INTELLECT = 0.45, STAMINA = 0.7, SPIRIT = 0.15, STRENGTH = 0.05, CRIT_RATING = 10.8, HIT_RATING = 12,
        HASTE_RATING = 7, DODGE_RATING = 1.5, ARMOR = 0.02 } },
    agility = { estimate = true, stats = { AGILITY = 1, STRENGTH = 0.5, ATTACK_POWER = 0.45, MELEE_DPS = 4, STAMINA = 0.7,
        CRIT_RATING = 11, HIT_RATING = 12, HASTE_RATING = 7, DODGE_RATING = 2, ARMOR = 0.01 } },
    strength = { estimate = true, stats = { STRENGTH = 1, AGILITY = 0.6, ATTACK_POWER = 0.5, MELEE_DPS = 5, STAMINA = 0.8,
        CRIT_RATING = 13, HIT_RATING = 12, HASTE_RATING = 7, DODGE_RATING = 2, PARRY_RATING = 2, INTELLECT = 0.05,
        BLOCK_VALUE = 0.1, ARMOR = 0.015 } },
    caster = { estimate = true, stats = { SPELL_POWER = 1, SPELL_DAMAGE_DONE = 1, SPELL_HEALING_DONE = 0.05,
        INTELLECT = 0.5, STAMINA = 0.8, SPIRIT = 0.15, MANA_REGENERATION = 0.7, CRIT_RATING = 9, HIT_RATING = 10,
        HASTE_RATING = 7, SPELL_PENETRATION = 0.4, ARMOR = 0.01 } },
    healer = { estimate = true, stats = { SPELL_POWER = 0.6, SPELL_HEALING_DONE = 0.5, SPELL_DAMAGE_DONE = 0.1,
        INTELLECT = 0.7, STAMINA = 0.8, SPIRIT = 0.4, MANA_REGENERATION = 2, CRIT_RATING = 6, HASTE_RATING = 7,
        ARMOR = 0.01 } }
}
ns.WEIGHTS_ORDER = { "ranged", "agility", "strength", "caster", "healer" }

-- [class] = its profile until the player picks one
ns.CLASS_WEIGHTS = {
    WARRIOR = "strength",
    PALADIN = "strength",
    HUNTER = "ranged",
    ROGUE = "agility",
    PRIEST = "healer",
    SHAMAN = "caster",
    MAGE = "caster",
    WARLOCK = "caster",
    DRUID = "healer"
}

-- [rating] = how much of it is 1% (at level 60: 14 is the rating on the rewards whose vanilla item has 1% critical
-- strike, 10 the one on Beads of Ogre Might for its 1% hit, 12 the one for 1% dodge; the others from later games)
ns.RATINGS = { CRIT_RATING = 14, HIT_RATING = 10, HASTE_RATING = 10, DODGE_RATING = 12, PARRY_RATING = 15 }
-- [a rating for one kind of attack] = the one its worth is read from
ns.RATING_OF = { CRIT_MELEE_RATING = "CRIT_RATING", CRIT_RANGED_RATING = "CRIT_RATING", CRIT_SPELL_RATING = "CRIT_RATING",
    HIT_MELEE_RATING = "HIT_RATING", HIT_RANGED_RATING = "HIT_RATING", HIT_SPELL_RATING = "HIT_RATING" }

-- A set bonus that is no stat, and the PvP trinket, in the points of "ranged" (about 15 and 60 Agility)
ns.FLAT_BONUS = 15
ns.TRINKET_VALUE = 60
