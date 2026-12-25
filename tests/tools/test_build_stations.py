#!/usr/bin/env python3
"""ForeverCraftQueue's tools/build_stations.py (FRV-1061) on small client tables: the station of each recipe by its
spell focus (the same name, the Alchemy Lab's alias), Enchanting's Arcane Forge included, never what the world provides
(an Anvil) nor a recipe of another skill line; each station's profession and the skill it asks for from its item; the
spell that places every camp feature; the checks that stop it; and the Lua it writes. How the tables are read is
ForeverFreeMarket's build_requirements.py (test_build_requirements.py). Standard library only; run from the repository root
(tests/run.sh).
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverCraftQueue", "tools", "build_stations.py")
    spec = importlib.util.spec_from_file_location("build_stations", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bs = load_tool()


def rows(*dicts):
    """CSV rows: every value a string, as csv.DictReader gives them."""
    return [{k: str(v) for k, v in d.items()} for d in dicts]


def item(i, name, line=0, rank=0):
    return {"ID": i, "Display_lang": name, "RequiredSkill": line, "RequiredSkillRank": rank}


def tables():
    """Devilsaur Leggings (19097, Leatherworking, the Sewing Machine), Flask of the Titans (17635, Alchemy, the "Alchemy
    Lab"), an enchanter's recipe (25125, the Arcane Forge), a smith's at an Anvil (2660), Dusky Boots (9207, no focus), a
    spell of a skill line that is no profession (99999), and four camp features: those three stations and a Greenhouse."""
    camp = {"SpellCategoryID": 97, "CategoryCoolDownMSec": 3600000}
    return {
        "SkillLineAbility": rows({"Spell": 19097, "SkillLine": 165}, {"Spell": 9207, "SkillLine": 165},
                                 {"Spell": 17635, "SkillLine": 171}, {"Spell": 25125, "SkillLine": 333},
                                 {"Spell": 2660, "SkillLine": 164}, {"Spell": 99999, "SkillLine": 777}),
        "SpellCastingRequirements": rows({"SpellID": 19097, "RequiresSpellFocus": 2264},
                                         {"SpellID": 17635, "RequiresSpellFocus": 663},
                                         {"SpellID": 25125, "RequiresSpellFocus": 2266},
                                         {"SpellID": 2660, "RequiresSpellFocus": 1},
                                         {"SpellID": 99999, "RequiresSpellFocus": 2264}),
        "SpellFocusObject": rows({"ID": 1, "Name_lang": "Anvil"}, {"ID": 663, "Name_lang": "Alchemy Lab"},
                                 {"ID": 2264, "Name_lang": "Sewing Machine"}, {"ID": 2266, "Name_lang": "Arcane Forge"}),
        "ItemSparse": rows(item(279945, "Sewing Machine", 165, 300), item(279990, "Alchemy Laboratory", 171, 300),
                           item(279987, "Arcane Forge", 333, 300), item(279960, "Greenhouse", 182, 125),
                           item(4471, "Flint and Tinder")),
        "SpellEffect": rows(*({"SpellID": 1263000 + n, "Effect": 24, "EffectItemType": made}
                              for n, made in enumerate((279945, 279990, 279987, 279960)))),
        "ItemEffect": rows({"ID": 1, "SpellID": 1307391, **camp}, {"ID": 2, "SpellID": 1307172, **camp},
                           {"ID": 3, "SpellID": 1307300, **camp}, {"ID": 4, "SpellID": 1307301, **camp},
                           {"ID": 5, "SpellID": 11, "SpellCategoryID": 4, "CategoryCoolDownMSec": 120000}),
        "ItemXItemEffect": rows({"ItemID": 279945, "ItemEffectID": 1}, {"ItemID": 279990, "ItemEffectID": 2},
                                {"ItemID": 279987, "ItemEffectID": 3}, {"ItemID": 279960, "ItemEffectID": 4},
                                {"ItemID": 118, "ItemEffectID": 5}),
        "SpellName": rows({"ID": 19097, "Name_lang": "Devilsaur Leggings"}),
    }


class BuildStations(unittest.TestCase):
    def test_recipes_stations_and_uses(self):
        recipes, stations, uses = bs.build(tables())
        self.assertEqual(recipes, {19097: 279945, 17635: 279990, 25125: 279987})
        self.assertEqual(stations, {279945: (165, 300), 279990: (171, 300), 279987: (333, 300)})
        # every camp feature shares the cooldown, a station or not
        self.assertEqual(uses, {1307391: 279945, 1307172: 279990, 1307300: 279987, 1307301: 279960})

    def test_a_station_of_another_profession_or_without_a_skill_stops(self):
        for change in ({"RequiredSkill": "197"}, {"RequiredSkillRank": "0"}):
            t = tables()
            t["ItemSparse"][0].update(change)
            with self.assertRaises(SystemExit):
                bs.build(t)

    def test_no_recipe_or_no_station_stops(self):
        t = tables()
        t["SkillLineAbility"] = rows({"Spell": 99999, "SkillLine": 777})
        with self.assertRaises(SystemExit):
            bs.build(t)
        t = tables()
        t["SkillLineAbility"] = rows({"Spell": 9207, "SkillLine": 165})
        with self.assertRaises(SystemExit):
            bs.build(t)

    def test_the_lua(self):
        t = tables()
        names = {int(r["ID"]): r["Display_lang"] for r in t["ItemSparse"]}
        text = "\n".join(bs.render("1.60.1.1", *bs.build(t), {19097: "Devilsaur Leggings"}, names))
        self.assertIn("-- 1.60.1.1, read through wago.tools", text)
        self.assertIn('    [279945] = { name = "Sewing Machine", skillLine = 165, profession = "Leatherworking", skill = 300 },',
                      text)
        self.assertIn("    [19097] = 279945, -- Devilsaur Leggings", text)
        self.assertIn("    [17635] = 279990, -- ?", text)
        self.assertIn("cooldown of 60 minutes", text)
        self.assertIn("    [1307301] = 279960, -- Greenhouse", text)
        self.assertLess(text.index("[279945] = {"), text.index("[279987] = {"))


if __name__ == "__main__":
    unittest.main()
