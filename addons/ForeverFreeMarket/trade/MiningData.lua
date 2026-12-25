local _, FM = ...

-- Mining's recipes (FRV-537), from the WoW: Forever client's own tables (build 1.60.1.71346, read through wago.tools,
-- product wowf): the spells of skill line 186 (SkillLineAbility) that make an item (SpellEffect Effect 24) from
-- materials (SpellReagents). ForeverArtisan saves no Mining recipes, so trade/Sources.lua builds a miner's recipes
-- from this table. name: the spell's English name (the client's own, C_Spell.GetSpellName, comes first); cast: its
-- cast time in ms (SpellMisc, SpellCastTimes); focus: the English name of the object it is cast near
-- (SpellCastingRequirements, SpellFocusObject; trade/RequirementData.lua says by ID what each one is); learn: the
-- skill at which a Mining trainer teaches it (written by hand in the generator, the client's tables do not hold it:
-- a trainer ForeverArtisan's contacts saw wins); camp: it makes a camp feature (a Camping recipe, taught by its
-- Blueprint or a trainer).
-- Made by tools/build_mining.py: never edit by hand, run it again after a client patch.
-- [recipe spell ID] = { made item ID, count, material item ID, count, ..., name, cast, focus, learn, camp }
FM.MINING_RECIPES = {
    [2657] = { 2840, 1, 2770, 1, name = "Smelt Copper", cast = 3000, focus = "Forge", learn = 1 },
    [2658] = { 2842, 1, 2775, 1, name = "Smelt Silver", cast = 3000, focus = "Forge", learn = 75 },
    [2659] = { 2841, 2, 2840, 1, 3576, 1, name = "Smelt Bronze", cast = 3000, focus = "Forge", learn = 65 },
    [3304] = { 3576, 1, 2771, 1, name = "Smelt Tin", cast = 3000, focus = "Forge", learn = 65 },
    [3307] = { 3575, 1, 2772, 1, name = "Smelt Iron", cast = 3000, focus = "Forge", learn = 125 },
    [3308] = { 3577, 1, 2776, 1, name = "Smelt Gold", cast = 3000, focus = "Forge", learn = 155 },
    [3569] = { 3859, 1, 3575, 1, 3857, 1, name = "Smelt Steel", cast = 3000, focus = "Forge", learn = 165 },
    [10097] = { 3860, 1, 3858, 1, name = "Smelt Mithril", cast = 3000, focus = "Forge", learn = 175 },
    [10098] = { 6037, 1, 7911, 1, name = "Smelt Truesilver", cast = 3000, focus = "Forge", learn = 230 },
    [14891] = { 11371, 1, 11370, 8, name = "Smelt Dark Iron", cast = 3000, focus = "Black Forge" },
    [16153] = { 12359, 1, 10620, 1, name = "Smelt Thorium", cast = 3000, focus = "Forge", learn = 250 },
    [22967] = { 17771, 1, 18562, 1, 12360, 10, 17010, 1, 18567, 3, name = "Smelt Elementium", cast = 10000, focus = "Forge" },
    [1213638] = { 234003, 1, 12655, 2, 22203, 2, name = "Smelt Obsidian-Infused Thorium Bar", cast = 10000, focus = "Forge" },
    [1230161] = { 279960, 1, 2835, 1, 2840, 1, name = "Lodestone", cast = 10000, learn = 20, camp = true },
    [1249637] = { 249726, 1, 249426, 2, 3857, 1, name = "Smelt Azerothium", cast = 5000, focus = "Forge", learn = 275 },
    [1262975] = { 279948, 1, 2838, 2, 2772, 1, 2842, 1, name = "Rock Garden", cast = 10000, camp = true },
    [1263071] = { 279952, 1, 12359, 5, 12365, 2, 6037, 1, name = "Molten Foundry", cast = 10000, camp = true },
    [1306126] = { 251291, 1, 248815, 1, name = "Smelt Heavy Thorium", cast = 3000, focus = "Molten Foundry", learn = 300 },
}

-- The ore veins by object ID (FRV-538), for the Farm tab's vein rows: the Mining skill each asks for is the client's
-- (Lock), which lock an object has, its ore and its name are written by hand in the generator. kind: the object its
-- veins are counted under, since several objects share one name. A vein that is not here goes by the lowest skill you
-- mined one at
-- [object ID] = { Mining skill, ore item ID, name, kind }
FM.VEINS = {
    [324] = { 245, 10620, "Small Thorium Vein" },
    [1610] = { 65, 3340, "Incendicite Mineral Vein" },
    [1667] = { 65, 3340, "Incendicite Mineral Vein", kind = 1610 },
    [1731] = { 1, 2770, "Copper Vein" },
    [1732] = { 65, 2771, "Tin Vein" },
    [1733] = { 75, 2775, "Silver Vein" },
    [1734] = { 155, 2776, "Gold Vein" },
    [1735] = { 125, 2772, "Iron Deposit" },
    [2040] = { 175, 3858, "Mithril Deposit" },
    [2047] = { 230, 7911, "Truesilver Deposit" },
    [2054] = { 65, 2771, "Tin Vein", kind = 1732 },
    [2055] = { 1, 2770, "Copper Vein", kind = 1731 },
    [2653] = { 75, 4278, "Lesser Bloodstone Deposit" },
    [3763] = { 1, 2770, "Copper Vein", kind = 1731 },
    [3764] = { 65, 2771, "Tin Vein", kind = 1732 },
    [19903] = { 150, 5833, "Indurium Mineral Vein" },
    [73939] = { 125, 2772, "Ooze Covered Iron Deposit" },
    [73940] = { 75, 2775, "Ooze Covered Silver Vein" },
    [73941] = { 155, 2776, "Ooze Covered Gold Vein" },
    [103711] = { 65, 2771, "Tin Vein", kind = 1732 },
    [103713] = { 1, 2770, "Copper Vein", kind = 1731 },
    [105569] = { 75, 2775, "Silver Vein", kind = 1733 },
    [123309] = { 230, 7911, "Ooze Covered Truesilver Deposit" },
    [123310] = { 175, 3858, "Ooze Covered Mithril Deposit" },
    [123848] = { 245, 10620, "Ooze Covered Thorium Vein" },
    [150079] = { 175, 3858, "Mithril Deposit", kind = 2040 },
    [150080] = { 155, 2776, "Gold Vein", kind = 1734 },
    [150081] = { 230, 7911, "Truesilver Deposit", kind = 2047 },
    [150082] = { 245, 10620, "Small Thorium Vein", kind = 324 },
    [165658] = { 230, 11370, "Dark Iron Deposit" },
    [175404] = { 275, 10620, "Rich Thorium Vein" },
    [176643] = { 245, 10620, "Small Thorium Vein", kind = 324 },
    [176645] = { 175, 3858, "Mithril Deposit", kind = 2040 },
    [177388] = { 275, 10620, "Ooze Covered Rich Thorium Vein" },
    [181108] = { 230, 7911, "Truesilver Deposit", kind = 2047 },
    [181109] = { 155, 2776, "Gold Vein", kind = 1734 },
    [181248] = { 1, 2770, "Copper Vein", kind = 1731 },
    [181249] = { 65, 2771, "Tin Vein", kind = 1732 },
    [562111] = { 1, 2770, "Poor Copper Vein" },
    [566779] = { 300, 248815, "Heavy Thorium Vein" },
}
