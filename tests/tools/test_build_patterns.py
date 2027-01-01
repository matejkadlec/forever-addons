#!/usr/bin/env python3
"""tools/build_patterns.py: on small made-up tables, a pattern gives the recipe spell it teaches when that is one of the
professions read, and the specialization it asks for (FRV-536: ItemSparse RequiredAbility) when it asks for one; an item
that is no pattern and a profession that is not read are left out; a recipe whose patterns ask for two different
specializations stops it, one whose second pattern asks for none does not. A pattern that binds when picked up (FRV-1282:
ItemSparse Bonding 1) is listed, one that binds later or has no row there is not. Standard library only; run from the
repository root (tests/run.sh).
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "build_patterns.py")
    spec = importlib.util.spec_from_file_location("build_patterns", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bp = load_tool()


def rows(*dicts):
    """CSV rows: every value a string, as csv.DictReader gives them."""
    return [{k: str(v) for k, v in d.items()} for d in dicts]


def tables(*abilities):
    """Plans 101 and 102 teach the Blacksmithing recipe 9001, pattern 103 the Leatherworking recipe 9002, plan 104 the
    Blacksmithing recipe 9003, formula 105 an Enchanting recipe (not read); 106 is no recipe item. abilities =
    (item, RequiredAbility) pairs, 0 for the others."""
    asks = dict(abilities)
    teaches = {101: 9001, 102: 9001, 103: 9002, 104: 9003, 105: 9004, 106: 9001}
    return {
        "Item": rows(*({"ID": i, "ClassID": 0 if i == 106 else 9} for i in teaches)),
        "ItemEffect": rows(*({"ID": i, "SpellID": s, "TriggerType": 6} for i, s in teaches.items())),
        "ItemXItemEffect": rows(*({"ItemID": i, "ItemEffectID": i} for i in teaches)),
        "SkillLineAbility": rows({"Spell": 9001, "SkillLine": 164}, {"Spell": 9002, "SkillLine": 165},
                                 {"Spell": 9003, "SkillLine": 164}, {"Spell": 9004, "SkillLine": 333}),
        "ItemSparse": rows(*({"ID": i, "RequiredAbility": asks.get(i, 0)} for i in teaches)),
    }


class BuildPatterns(unittest.TestCase):
    def test_abilities_of_patterns(self):
        t = tables((101, 9788), (103, 10660), (105, 1), (106, 9788))
        spells = bp.pattern_spells(t)
        self.assertEqual(spells, {101: 9001, 102: 9001, 103: 9002, 104: 9003})
        # the Enchanting formula and the item that is no pattern are left out; 102 and 104 ask for nothing
        self.assertEqual(bp.pattern_abilities(t, spells), {101: 9788, 103: 10660})

    def test_two_abilities_of_one_recipe_stop_it(self):
        t = tables((101, 9788), (102, 9788))
        self.assertEqual(bp.pattern_abilities(t, bp.pattern_spells(t)), {101: 9788, 102: 9788})
        t = tables((101, 9788), (102, 9787))
        with self.assertRaises(SystemExit):
            bp.pattern_abilities(t, bp.pattern_spells(t))

    def test_patterns_that_bind_when_picked_up(self):
        t = tables()
        spells = bp.pattern_spells(t)
        binds = {101: 1, 102: 0, 103: 2, 105: 1, 106: 1}  # 104 has no row
        t["ItemSparse"] = rows(*({"ID": i, "Bonding": b} for i, b in binds.items()))
        self.assertEqual(bp.pattern_bop(t, spells), {101})


if __name__ == "__main__":
    unittest.main()
