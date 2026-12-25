#!/usr/bin/env python3
"""tools/build_requirements.py (FRV-522, FRV-523, FRV-532, FRV-545) on small client tables: the station of a recipe whose
spell focus a camp feature serves, of the same name (the Iron Oven, the Molten Foundry) or another one by its alias
(focus 663 "Alchemy Lab" -> the Alchemy Laboratory), only the read professions' recipes; the focuses the world provides
(free: the Anvil, though a camp feature has its name, and the Cooking Fire; place-bound: the Black Anvil of Blackrock
Depths, the Moonwell; never a camp feature's), every tool's items (by the tool category's type and mask, or the one item required), crafted
when every item is bound on pickup and made by a recipe (the Philosopher's Stone; never the Blacksmith Hammer, which a
vendor sells), what a vendor asks for a tool's item that is not bound, the camp features (spell category 97, one
cooldown of 1 hour) and the spell that places each, Mining's recipes (FRV-537: its smelts and camp features, never its gathering spells), the checks that stop it, and the Lua it writes. Standard library only; run from the repository
root (tests/run.sh).
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "build_requirements.py")
    spec = importlib.util.spec_from_file_location("build_requirements", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


br = load_tool()


def rows(*dicts):
    """CSV rows: every value a string, as csv.DictReader gives them."""
    return [{k: str(v) for k, v in d.items()} for d in dicts]


def item(i, cat=0, bond=0, name="?", buy=0):
    return {"ID": i, "TotemCategoryID": cat, "Bonding": bond, "Display_lang": name, "BuyPrice": buy}


def totems(spell, cat0=0, cat1=0, item0=0, item1=0):
    return {"SpellID": spell, "RequiredTotemCategoryID_0": cat0, "RequiredTotemCategoryID_1": cat1, "Totem_0": item0,
            "Totem_1": item1}


def tables():
    """Flask of the Titans (17635, Alchemy, focus 663), Transmute: Arcanite (17187, a Philosopher's Stone), a smith's
    recipe (2660, Blacksmithing, the Anvil and a Blacksmith Hammer), Dark Iron Mail (15293, the Black Anvil and a hammer),
    Hammer of the Titans (16988, the Master Forge, a camp feature's focus), a cook's (2538, Flint and Tinder), an
    engineer's (3926, a hammer and an Arclight Spanner), a spell of no read profession with focus 663 and focus 1
    (99999), a cook's Iron Oven recipe (18244) and one of a Cooking Fire (2539), Mooncloth (18560, the Moonwell), Mining's
    Smelt Copper (2657, the Forge), Smelt Heavy Thorium (1306126, the Molten Foundry), the Molten
    Foundry's recipe (1263071) and a gathering spell (2575, a Mining Pick, makes nothing), and the camp features Alchemy
    Laboratory, Tanning Rack (no recipe makes it), Molten Foundry, Iron Oven and Anvil."""
    return {
        "SkillLineAbility": rows({"Spell": 17635, "SkillLine": 171}, {"Spell": 17187, "SkillLine": 171},
                                 {"Spell": 2660, "SkillLine": 164}, {"Spell": 2538, "SkillLine": 185},
                                 {"Spell": 15293, "SkillLine": 164}, {"Spell": 16988, "SkillLine": 164},
                                 {"Spell": 3926, "SkillLine": 202}, {"Spell": 99999, "SkillLine": 333},
                                 {"Spell": 18244, "SkillLine": 185}, {"Spell": 2539, "SkillLine": 185},
                                 {"Spell": 18560, "SkillLine": 197}, {"Spell": 3778, "SkillLine": 165},
                                 {"Spell": 2657, "SkillLine": 186}, {"Spell": 1306126, "SkillLine": 186},
                                 {"Spell": 1263071, "SkillLine": 186}, {"Spell": 2575, "SkillLine": 186}),
        "SpellCastingRequirements": rows({"SpellID": 17635, "RequiresSpellFocus": 663},
                                         {"SpellID": 2660, "RequiresSpellFocus": 1},
                                         {"SpellID": 15293, "RequiresSpellFocus": 623},
                                         {"SpellID": 16988, "RequiresSpellFocus": 2261},
                                         {"SpellID": 3926, "RequiresSpellFocus": 1},
                                         {"SpellID": 99999, "RequiresSpellFocus": 663},
                                         {"SpellID": 18244, "RequiresSpellFocus": 2257},
                                         {"SpellID": 2539, "RequiresSpellFocus": 4},
                                         {"SpellID": 18560, "RequiresSpellFocus": 883},
                                         {"SpellID": 3778, "RequiresSpellFocus": 2249},
                                         {"SpellID": 2657, "RequiresSpellFocus": 3},
                                         {"SpellID": 1306126, "RequiresSpellFocus": 2259}),
        "SpellFocusObject": rows({"ID": 1, "Name_lang": "Anvil"}, {"ID": 3, "Name_lang": "Forge"},
                                 {"ID": 4, "Name_lang": "Cooking Fire"}, {"ID": 623, "Name_lang": "Black Anvil"},
                                 {"ID": 663, "Name_lang": "Alchemy Lab"}, {"ID": 883, "Name_lang": "Moonwell"},
                                 {"ID": 2249, "Name_lang": "Tanning Rack"}, {"ID": 2257, "Name_lang": "Iron Oven"},
                                 {"ID": 2258, "Name_lang": "Iron Oven"}, {"ID": 2259, "Name_lang": "Molten Foundry"},
                                 {"ID": 2261, "Name_lang": "Master Forge"}),
        "SpellTotems": rows(totems(17187, cat0=12), totems(2660, cat0=162), totems(2538, item0=4471),
                            totems(15293, cat0=162), totems(3926, cat0=162, cat1=14), totems(99999, cat0=12),
                            totems(2575, cat0=165)),
        "TotemCategory": rows({"ID": 12, "TotemCategoryType": 22, "TotemCategoryMask": 1, "Name_lang": "Philosopher's Stone"},
                              {"ID": 162, "TotemCategoryType": 24, "TotemCategoryMask": 4, "Name_lang": "Blacksmith Hammer"},
                              {"ID": 14, "TotemCategoryType": 24, "TotemCategoryMask": 1, "Name_lang": "Arclight Spanner"},
                              {"ID": 161, "TotemCategoryType": 24, "TotemCategoryMask": 7, "Name_lang": "Gnomish Army Knife"}),
        "ItemSparse": rows(item(9149, 12, 1, "Philosopher's Stone", 1000), item(13503, 12, 1, "Alchemist's Stone"),
                           item(5956, 162, 0, "Blacksmith Hammer", 18), item(285281, 162, 1, "Arcanite Blacksmith Hammer", 130932),
                           item(6219, 14, 0, "Arclight Spanner", 721),
                           item(260811, 161, 0, "Gnomish Army Knife"), item(4471, 0, 0, "Flint and Tinder", 135),
                           item(279990, 0, 0, "Alchemy Laboratory"), item(279941, 0, 0, "Tanning Rack"),
                           item(279952, 0, 0, "Molten Foundry"), item(279982, 0, 0, "Iron Oven"),
                           item(279988, 0, 0, "Anvil")),
        "SpellEffect": rows({"SpellID": 11459, "Effect": 24, "EffectItemType": 9149},
                            {"SpellID": 17632, "Effect": 24, "EffectItemType": 13503},
                            {"SpellID": 1317964, "Effect": 24, "EffectItemType": 285281},
                            {"SpellID": 1263078, "Effect": 24, "EffectItemType": 279990},
                            {"SpellID": 1263000, "Effect": 6, "EffectItemType": 279941},
                            {"SpellID": 2657, "Effect": 24, "EffectItemType": 2840},
                            {"SpellID": 1306126, "Effect": 24, "EffectItemType": 251291},
                            {"SpellID": 1263071, "Effect": 24, "EffectItemType": 279952},
                            {"SpellID": 1263067, "Effect": 24, "EffectItemType": 279982},
                            {"SpellID": 1263041, "Effect": 24, "EffectItemType": 279988}),
        "ItemEffect": rows({"ID": 1, "SpellID": 1307172, "SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000},
                           {"ID": 2, "SpellID": 1307395, "SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000},
                           {"ID": 3, "SpellCategoryID": 4, "CategoryCoolDownMSec": 120000, "SpellID": 11},
                           {"ID": 4, "SpellID": 1307264, "SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000},
                           {"ID": 5, "SpellID": 1307226, "SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000},
                           {"ID": 6, "SpellID": 1307175, "SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000}),
        "ItemXItemEffect": rows({"ItemID": 279990, "ItemEffectID": 1}, {"ItemID": 279941, "ItemEffectID": 2},
                                {"ItemID": 118, "ItemEffectID": 3}, {"ItemID": 279952, "ItemEffectID": 4},
                                {"ItemID": 279982, "ItemEffectID": 5}, {"ItemID": 279988, "ItemEffectID": 6}),
        "SpellName": rows({"ID": 17635, "Name_lang": "Flask of the Titans"},
                          {"ID": 17187, "Name_lang": "Transmute: Arcanite"},
                          {"ID": 1306126, "Name_lang": "Smelt Heavy Thorium"}),
    }


def build(t):
    spells = br.recipe_spells(t)
    made = br.made_by(t)
    camps = br.camp_items(t)
    return spells, made, camps, br.stations(t, spells, br.focus_items(t, spells, camps, made)), br.tool_items(t, spells, made)


HAMMER, STONE, SPANNER, FLINT = ("category", 162), ("category", 12), ("category", 14), ("item", 4471)


class BuildRequirements(unittest.TestCase):
    def test_station_by_name_and_by_alias(self):
        t = tables()
        spells, made, camps, station, _ = build(t)
        # the flask: the Laboratory by its alias; Smelt Heavy Thorium and the salmon: the camp feature of the focus' own
        # name; the smith's Anvil is the world's, though a camp feature has its name; no camp feature is named Master
        # Forge here, and no recipe makes the Tanning Rack; a spell of no read profession is left out
        self.assertEqual(station, {17635: 279990, 1306126: 279952, 18244: 279982})
        # the focuses the recipes need only (no recipe is cast near focus 2258)
        self.assertEqual(br.focus_items(t, spells, camps, made), {663: 279990, 2259: 279952, 2257: 279982})

    def test_mining_recipes_only(self):
        # Mining's smelts and camp features are recipes, its gathering spell (it makes nothing) is none (FRV-537)
        spells = br.recipe_spells(tables())
        self.assertTrue({2657, 1306126, 1263071} <= spells)
        self.assertNotIn(2575, spells)

    def test_every_tool_by_its_items(self):
        _, _, _, _, (by_spell, tools) = build(tables())
        # each recipe's tools in the client's order; a spell of no read profession is left out
        self.assertEqual(by_spell, {17187: [STONE], 2660: [HAMMER], 15293: [HAMMER], 2538: [FLINT],
                                    3926: [HAMMER, SPANNER]})
        # the Stone: both items bound on pickup and made by a recipe, so crafted; the hammer: the vendor's, the Gnomish
        # Army Knife (a wider category: its mask holds the hammer's) and the Arcanite one, buyable; Flint and Tinder:
        # the one item required
        self.assertEqual(tools[STONE], ([9149, 13503], True))
        self.assertEqual(tools[HAMMER], ([5956, 260811, 285281], False))
        self.assertEqual(tools[SPANNER], ([6219, 260811], False))
        self.assertEqual(tools[FLINT], ([4471], False))

    def test_a_wider_category_counts_as_the_tool(self):
        t = tables()
        # without the vendor's hammer and the Army Knife, the hammer is only the Arcanite one: bound and made
        t["ItemSparse"] = [r for r in t["ItemSparse"] if r["ID"] not in ("5956", "260811")]
        _, _, _, _, (_, tools) = build(t)
        self.assertEqual(tools[HAMMER], ([285281], True))
        # the Army Knife back, bound and made: it is a hammer too (category 161, mask 7 holds 4)
        t["ItemSparse"] += rows(item(260811, 161, 1, "Gnomish Army Knife"))
        t["SpellEffect"] += rows({"SpellID": 1266924, "Effect": 24, "EffectItemType": 260811})
        _, _, _, _, (_, tools) = build(t)
        self.assertEqual(tools[HAMMER], ([260811, 285281], True))

    def test_world_focuses(self):
        t = tables()
        spells = br.recipe_spells(t)
        # the Anvil, the Forge and the Cooking Fire free, the Black Anvil in Blackrock Depths, the Moonwell in places the
        # line does not name; the Master Forge, the Alchemy Lab, the Iron Oven and the Molten Foundry (camp features) and
        # a spell of no read profession get none
        self.assertEqual(br.world_focuses(t, spells), {2660: True, 3926: True, 15293: "Blackrock Depths", 2657: True,
                                                       2539: True, 18560: ""})

    def test_vendor_prices_of_the_tools(self):
        _, _, _, _, (_, tools) = build(tables())
        # the items that are not bound and have a price; the Stones and the Arcanite hammer are bound, the Army Knife
        # has no price
        self.assertEqual(br.tool_prices(tables(), tools), {5956: 18, 6219: 721, 4471: 135})

    def test_camp_features(self):
        _, _, camps, _, _ = build(tables())
        self.assertEqual(camps, {279990, 279941, 279952, 279982, 279988})

    def test_the_spell_that_places_a_camp_feature(self):
        t = tables()
        self.assertEqual(br.camp_spells(t), {1307172: 279990, 1307395: 279941, 1307264: 279952, 1307226: 279982,
                                             1307175: 279988})
        t["ItemEffect"][1]["SpellID"] = "1307172"
        with self.assertRaises(SystemExit):
            br.camp_spells(t)  # one spell for two camp features: the cast would not tell which stands

    def test_checks_that_stop_it(self):
        t = tables()
        t["ItemXItemEffect"] = [r for r in t["ItemXItemEffect"] if r["ItemID"] != "279990"]
        with self.assertRaises(SystemExit):
            build(t)  # the alias' item is no camp feature
        t = tables()
        t["SpellEffect"] = [r for r in t["SpellEffect"] if r["EffectItemType"] != "279990"]
        with self.assertRaises(SystemExit):
            build(t)  # no recipe makes the alias' item
        t = tables()
        t["ItemEffect"][1]["CategoryCoolDownMSec"] = "2700000"
        with self.assertRaises(SystemExit):
            build(t)  # the camp cooldown is no longer 1 hour: the texts would be wrong
        t = tables()
        t["SpellTotems"] = rows(totems(17187, cat0=99))
        with self.assertRaises(SystemExit):
            build(t)  # a tool category no item serves
        for free, place in (({1: "x"}, {1: ("Here", "y")}), ({663: "x"}, {})):
            old = br.FREE_FOCUSES, br.PLACE_FOCUSES
            br.FREE_FOCUSES, br.PLACE_FOCUSES = free, place
            try:
                with self.assertRaises(SystemExit):
                    br.world_focuses(tables(), {2660})  # free and place-bound at once; a camp feature's alias
            finally:
                br.FREE_FOCUSES, br.PLACE_FOCUSES = old

    def test_lua_it_writes(self):
        t = tables()
        spells, made, camps, station, tools = build(t)
        names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"]}
        items = {int(r["ID"]): r["Display_lang"] for r in t["ItemSparse"]}
        cats = {int(r["ID"]): r["Name_lang"] for r in t["TotemCategory"]}
        world = br.world_focuses(t, spells)
        lines = br.render("1.60.1.71346", station, tools, camps, names, items, world, br.tool_prices(t, tools[1]), cats,
                          br.focus_items(t, spells, camps, made), br.camp_spells(t))
        self.assertEqual(lines[0], "local _, FM = ...")
        self.assertIn("FM.CRAFT_STATION = {", lines)
        self.assertIn("    [17635] = 279990, -- Flask of the Titans", lines)
        self.assertIn("    [1306126] = 279952, -- Smelt Heavy Thorium", lines)
        self.assertIn("local T12 = { 9149, 13503, crafted = true } -- Philosopher's Stone", lines)
        self.assertIn("local T162 = { 5956, 260811, 285281 } -- Blacksmith Hammer", lines)
        self.assertIn("local I4471 = { 4471 } -- Flint and Tinder", lines)
        self.assertIn("    [17187] = { T12 }, -- Transmute: Arcanite", lines)
        self.assertIn("    [3926] = { T162, T14 }, -- ?", lines)
        self.assertIn("FM.CRAFT_FOCUS = {", lines)
        self.assertIn("    [2660] = true, -- ?", lines)
        self.assertIn('    [15293] = "Blackrock Depths", -- ?', lines)
        self.assertIn("    [5956] = 18, -- Blacksmith Hammer", lines)
        self.assertTrue(any("focus 1, free:" in line for line in lines), "a free focus and its evidence")
        self.assertTrue(any("focus 623, only in Blackrock Depths:" in line for line in lines), "a place and its evidence")
        # the tools' tables come before the table that names them
        self.assertLess(lines.index("local T162 = { 5956, 260811, 285281 } -- Blacksmith Hammer"), lines.index("FM.CRAFT_TOOL = {"))
        self.assertIn("    [279941] = true, -- Tanning Rack", lines)
        self.assertIn("    [1307395] = 279941, -- Tanning Rack", lines)
        self.assertTrue(any("focus 663 -> item 279990" in line for line in lines), "the alias and its evidence")
        self.assertIn("--   focus 2257 -> item 279982, Iron Oven", lines)
        self.assertIn("    [18244] = 279982, -- ?", lines)
        self.assertIn('    [18560] = "", -- ?', lines)
        self.assertTrue(all(len(line) <= 120 for line in lines), "lines of 120 characters at most")
        # every table closes
        self.assertEqual(sum(1 for line in lines if line.endswith("= {")), sum(1 for line in lines if line == "}"))


if __name__ == "__main__":
    unittest.main()
