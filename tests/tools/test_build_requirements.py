#!/usr/bin/env python3
"""tools/build_requirements.py (FRV-522, FRV-523) on small client tables: the station of a recipe whose spell focus a
camp feature of another name serves (focus 663 "Alchemy Lab" -> the Alchemy Laboratory, only the seven professions'
recipes), the items of a tool that can never be bought (every item of it, by the tool category's type and mask, bound on
pickup and made by a recipe: the Philosopher's Stone; never the Blacksmith Hammer, which a vendor sells, nor a tool
item), the camp features (spell category 97, one cooldown of 1 hour), the checks that stop it, and the Lua it writes.
Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverMarket", "tools", "build_requirements.py")
    spec = importlib.util.spec_from_file_location("build_requirements", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


br = load_tool()


def rows(*dicts):
    """CSV rows: every value a string, as csv.DictReader gives them."""
    return [{k: str(v) for k, v in d.items()} for d in dicts]


def item(i, cat=0, bond=0, name="?"):
    return {"ID": i, "TotemCategoryID": cat, "Bonding": bond, "Display_lang": name}


def totems(spell, cat0=0, cat1=0, item0=0, item1=0):
    return {"SpellID": spell, "RequiredTotemCategoryID_0": cat0, "RequiredTotemCategoryID_1": cat1, "Totem_0": item0,
            "Totem_1": item1}


def tables():
    """Flask of the Titans (17635, Alchemy, focus 663), Transmute: Arcanite (17187, a Philosopher's Stone), a smith's
    recipe (2660, Blacksmithing, the Anvil and a Blacksmith Hammer), a cook's (2538, Flint and Tinder), a spell of no
    profession with focus 663 (99999), and the camp features Alchemy Laboratory and Tanning Rack."""
    return {
        "SkillLineAbility": rows({"Spell": 17635, "SkillLine": 171}, {"Spell": 17187, "SkillLine": 171},
                                 {"Spell": 2660, "SkillLine": 164}, {"Spell": 2538, "SkillLine": 185},
                                 {"Spell": 99999, "SkillLine": 333}),
        "SpellCastingRequirements": rows({"SpellID": 17635, "RequiresSpellFocus": 663},
                                         {"SpellID": 2660, "RequiresSpellFocus": 1},
                                         {"SpellID": 99999, "RequiresSpellFocus": 663}),
        "SpellTotems": rows(totems(17187, cat0=12), totems(2660, cat0=162), totems(2538, item0=4471),
                            totems(99999, cat0=12)),
        "TotemCategory": rows({"ID": 12, "TotemCategoryType": 22, "TotemCategoryMask": 1},
                              {"ID": 162, "TotemCategoryType": 24, "TotemCategoryMask": 4},
                              {"ID": 161, "TotemCategoryType": 24, "TotemCategoryMask": 7}),
        "ItemSparse": rows(item(9149, 12, 1, "Philosopher's Stone"), item(13503, 12, 1, "Alchemist's Stone"),
                           item(5956, 162, 0, "Blacksmith Hammer"), item(285281, 162, 1, "Arcanite Blacksmith Hammer"),
                           item(260811, 161, 0, "Gnomish Army Knife"), item(4471, 0, 0, "Flint and Tinder"),
                           item(279990, 0, 0, "Alchemy Laboratory"), item(279941, 0, 0, "Tanning Rack")),
        "SpellEffect": rows({"SpellID": 11459, "Effect": 24, "EffectItemType": 9149},
                            {"SpellID": 17632, "Effect": 24, "EffectItemType": 13503},
                            {"SpellID": 1317964, "Effect": 24, "EffectItemType": 285281},
                            {"SpellID": 1263078, "Effect": 24, "EffectItemType": 279990},
                            {"SpellID": 1263000, "Effect": 6, "EffectItemType": 279941}),
        "ItemEffect": rows({"ID": 1, "SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000},
                           {"ID": 2, "SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000},
                           {"ID": 3, "SpellCategoryID": 4, "CategoryCoolDownMSec": 120000}),
        "ItemXItemEffect": rows({"ItemID": 279990, "ItemEffectID": 1}, {"ItemID": 279941, "ItemEffectID": 2},
                                {"ItemID": 118, "ItemEffectID": 3}),
        "SpellName": rows({"ID": 17635, "Name_lang": "Flask of the Titans"},
                          {"ID": 17187, "Name_lang": "Transmute: Arcanite"}),
    }


def build(t):
    spells = br.recipe_spells(t)
    made = br.made_by(t)
    camps = br.camp_items(t)
    return spells, made, camps, br.stations(t, spells, camps, made), br.tool_items(t, spells, made)


class BuildRequirements(unittest.TestCase):
    def test_station_by_alias(self):
        _, _, _, station, _ = build(tables())
        # the flask: the Laboratory; the smith's Anvil (focus 1) has no alias; a spell of no profession is left out
        self.assertEqual(station, {17635: 279990})

    def test_tools_that_cannot_be_bought(self):
        _, _, _, _, tools = build(tables())
        # the Stone: both items bound on pickup and made by a recipe; the hammer: a vendor's Blacksmith Hammer and the
        # Gnomish Army Knife (a wider category: its mask holds the hammer's) are not; Flint and Tinder is no such tool
        self.assertEqual(tools, {17187: [9149, 13503]})

    def test_a_wider_category_counts_as_the_tool(self):
        t = tables()
        # without the vendor's hammer and the Army Knife, the hammer is only the Arcanite one: bound and made
        t["ItemSparse"] = [r for r in t["ItemSparse"] if r["ID"] not in ("5956", "260811")]
        _, _, _, _, tools = build(t)
        self.assertEqual(tools, {17187: [9149, 13503], 2660: [285281]})
        # the Army Knife back, bound and made: it is a hammer too (category 161, mask 7 holds 4)
        t["ItemSparse"] += rows(item(260811, 161, 1, "Gnomish Army Knife"))
        t["SpellEffect"] += rows({"SpellID": 1266924, "Effect": 24, "EffectItemType": 260811})
        _, _, _, _, tools = build(t)
        self.assertEqual(tools[2660], [260811, 285281])

    def test_camp_features(self):
        _, _, camps, _, _ = build(tables())
        self.assertEqual(camps, {279990, 279941})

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
        t["SpellTotems"] = rows(totems(17187, cat0=12, item1=9149))
        with self.assertRaises(SystemExit):
            build(t)  # two tools that cannot be bought: not supported

    def test_lua_it_writes(self):
        t = tables()
        _, _, camps, station, tools = build(t)
        names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"]}
        items = {int(r["ID"]): r["Display_lang"] for r in t["ItemSparse"]}
        lines = br.render("1.60.1.71346", station, tools, camps, names, items)
        self.assertEqual(lines[0], "local _, FM = ...")
        self.assertIn("FM.CRAFT_STATION = {", lines)
        self.assertIn("    [17635] = 279990, -- Flask of the Titans", lines)
        self.assertIn("    [17187] = { 9149, 13503 }, -- Transmute: Arcanite", lines)
        self.assertIn("    [279941] = true, -- Tanning Rack", lines)
        self.assertTrue(any("focus 663 -> item 279990" in line for line in lines), "the alias and its evidence")
        self.assertTrue(all(len(line) <= 120 for line in lines), "lines of 120 characters at most")
        # every table closes
        self.assertEqual(sum(1 for line in lines if line.endswith("= {")), sum(1 for line in lines if line == "}"))


if __name__ == "__main__":
    unittest.main()
