#!/usr/bin/env python3
"""tools/build_mining.py (FRV-537), Mining's recipes read from the client's tables: on small made-up tables, a smelt
keeps what it makes (and how many: Bronze makes 2), its materials, its spell focus by name, its cast time and the
trainer's skill of the hand-written list; a camp feature's recipe is marked; Mining's gathering spell (it makes nothing)
and another skill line's spells are left out; a spell of the trainer list that is no Mining recipe stops it. The ore
veins (FRV-538) take the Mining skill of their lock, the objects of one name the first one as their kind; a lock that is
no Mining lock, or an object named twice, stops it. The file it writes is Lua that ForeverFreeMarket loads. Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addons", "ForeverFreeMarket")


def load_tool():
    path = os.path.join(ADDON, "tools", "build_mining.py")
    spec = importlib.util.spec_from_file_location("build_mining", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bm = load_tool()


def rows(*dicts):
    """CSV rows: every value a string, as csv.DictReader gives them."""
    return [{k: str(v) for k, v in d.items()} for d in dicts]


def reagents(spell, *pairs):
    row = {"SpellID": spell}
    for i in range(8):
        item, n = pairs[i] if i < len(pairs) else (0, 0)
        row["Reagent_%d" % i], row["ReagentCount_%d" % i] = item, n
    return row


def lock(lock_id, *slots):
    """A Lock row: (type, index, skill) of its first slots."""
    row = {"ID": lock_id}
    for i in range(8):
        kind, index, skill = slots[i] if i < len(slots) else (0, 0, 0)
        row["Type_%d" % i], row["_Index_%d" % i], row["Skill_%d" % i] = kind, index, skill
    return row


def tables():
    """Smelt Bronze (2659: a Copper Bar and a Tin Bar make 2 Bronze Bars at the Forge), Smelt Dark Iron (14891: 8 ore at
    the Black Forge), Lodestone (1230161: a camp feature, no focus, 10 s), the gathering spell Mining (2575: makes
    nothing), and a Blacksmithing recipe (2660) that is no Mining recipe."""
    return {
        "SkillLineAbility": rows({"Spell": 2659, "SkillLine": 186}, {"Spell": 14891, "SkillLine": 186},
                                 {"Spell": 1230161, "SkillLine": 186}, {"Spell": 2575, "SkillLine": 186},
                                 {"Spell": 2660, "SkillLine": 164}),
        "SpellEffect": rows({"SpellID": 2659, "Effect": 24, "EffectItemType": 2841, "EffectBasePointsF": 2, "EffectIndex": 0},
                            {"SpellID": 14891, "Effect": 24, "EffectItemType": 11371, "EffectBasePointsF": 1,
                             "EffectIndex": 0},
                            {"SpellID": 1230161, "Effect": 24, "EffectItemType": 279960, "EffectBasePointsF": 0,
                             "EffectIndex": 0},
                            {"SpellID": 2575, "Effect": 33, "EffectItemType": 0, "EffectBasePointsF": 0, "EffectIndex": 0},
                            {"SpellID": 2660, "Effect": 24, "EffectItemType": 2862, "EffectBasePointsF": 1,
                             "EffectIndex": 0}),
        "SpellReagents": rows(reagents(2659, (2840, 1), (3576, 1)), reagents(14891, (11370, 8)),
                              reagents(1230161, (2835, 1), (2840, 1)), reagents(2660, (2835, 1))),
        "SpellCastingRequirements": rows({"SpellID": 2659, "RequiresSpellFocus": 3},
                                         {"SpellID": 14891, "RequiresSpellFocus": 543},
                                         {"SpellID": 2660, "RequiresSpellFocus": 1}),
        "SpellFocusObject": rows({"ID": 1, "Name_lang": "Anvil"}, {"ID": 3, "Name_lang": "Forge"},
                                 {"ID": 543, "Name_lang": "Black Forge"}),
        "SpellMisc": rows({"SpellID": 2659, "DifficultyID": 0, "CastingTimeIndex": 5},
                          {"SpellID": 14891, "DifficultyID": 0, "CastingTimeIndex": 5},
                          {"SpellID": 1230161, "DifficultyID": 0, "CastingTimeIndex": 7},
                          {"SpellID": 1230161, "DifficultyID": 1, "CastingTimeIndex": 5}),
        "SpellCastTimes": rows({"ID": 5, "Base": 3000}, {"ID": 7, "Base": 10000}),
        "ItemEffect": rows({"ID": 1, "SpellCategoryID": 97}, {"ID": 2, "SpellCategoryID": 4}),
        "ItemXItemEffect": rows({"ItemID": 279960, "ItemEffectID": 1}, {"ItemID": 118, "ItemEffectID": 2}),
        "SpellName": rows({"ID": 2659, "Name_lang": "Smelt Bronze"}, {"ID": 14891, "Name_lang": "Smelt Dark Iron"},
                          {"ID": 1230161, "Name_lang": "Lodestone"}, {"ID": 2660, "Name_lang": "Rough Sharpening Stone"}),
        # 38: Mining 1 or a key (type 1); 39: the skill in the second place; 29: Herbalism (index 2); 5: a key of item 3
        "Lock": rows(lock(38, (2, 3, 1), (1, 872, 0)), lock(39, (1, 872, 0), (2, 3, 65)), lock(29, (2, 2, 1)),
                     lock(5, (1, 3, 9))),
    }


class BuildMining(unittest.TestCase):
    def setUp(self):
        self.trainer, self.veins = bm.TRAINER_SKILL, bm.VEINS
        bm.TRAINER_SKILL = {2659: 65, 1230161: 20}
        bm.VEINS = (("Copper Vein", 2770, 38, (1731, 2055)), ("Tin Vein", 2771, 39, (1732,)))

    def tearDown(self):
        bm.TRAINER_SKILL, bm.VEINS = self.trainer, self.veins

    def test_recipes(self):
        made, focus, cast, camps, names, _ = bm.build_all(tables())
        # Mining's recipes that make an item; the gathering spell and the smith's recipe are left out
        self.assertEqual(made, {2659: [2841, 2, 2840, 1, 3576, 1], 14891: [11371, 1, 11370, 8],
                                1230161: [279960, 1, 2835, 1, 2840, 1]})
        self.assertEqual(focus, {2659: "Forge", 14891: "Black Forge"})
        # difficulty 0's cast time
        self.assertEqual(cast, {2659: 3000, 14891: 3000, 1230161: 10000})
        self.assertEqual(camps, {279960})
        self.assertEqual(names[2659], "Smelt Bronze")
        self.assertNotIn(2660, names)

    def test_checks_that_stop_it(self):
        bm.TRAINER_SKILL = {2660: 1}  # a spell that is no Mining recipe
        with self.assertRaises(SystemExit):
            bm.build_all(tables())
        bm.TRAINER_SKILL = {2659: 65}
        t = tables()
        t["SpellFocusObject"] = rows({"ID": 3, "Name_lang": "Forge"})
        with self.assertRaises(SystemExit):
            bm.build_all(t)  # a focus without a name
        t = tables()
        t["SkillLineAbility"] = rows({"Spell": 2660, "SkillLine": 164})
        with self.assertRaises(SystemExit):
            bm.build_all(t)  # no Mining spell

    def test_veins(self):
        self.assertEqual(bm.veins(tables()), {1731: (1, 2770, "Copper Vein", None), 2055: (1, 2770, "Copper Vein", 1731),
                                              1732: (65, 2771, "Tin Vein", None)})
        for wrong in ((("Peacebloom", 2447, 29, (1618,)),), (("Chest", 1, 5, (7,)),), (("Gone", 1, 999, (8,)),),
                      (("Copper Vein", 2770, 38, (1731,)), ("Tin Vein", 2771, 39, (1731,)))):
            bm.VEINS = wrong  # Herbalism's lock, a key's lock, no such lock, an object twice
            with self.assertRaises(SystemExit):
                bm.veins(tables())

    def test_lua_it_writes(self):
        text = bm.render("1.60.1.71346", *bm.build_all(tables()))
        lines = text.splitlines()
        self.assertEqual(lines[0], "local _, FM = ...")
        self.assertIn('    [2659] = { 2841, 2, 2840, 1, 3576, 1, name = "Smelt Bronze", cast = 3000, focus = "Forge", '
                      'learn = 65 },', lines)
        # not in the trainer list: no learn
        self.assertIn('    [14891] = { 11371, 1, 11370, 8, name = "Smelt Dark Iron", cast = 3000, focus = "Black Forge" },',
                      lines)
        self.assertIn('    [1230161] = { 279960, 1, 2835, 1, 2840, 1, name = "Lodestone", cast = 10000, learn = 20, '
                      'camp = true },', lines)
        self.assertIn('    [1731] = { 1, 2770, "Copper Vein" },', lines)
        self.assertIn('    [2055] = { 1, 2770, "Copper Vein", kind = 1731 },', lines)
        self.assertTrue(all(len(line) <= 120 for line in lines), "lines of 120 characters at most")
        # Lua 5.1 reads it, when a compiler is installed
        with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as f:
            f.write(text)
        try:
            try:
                result = subprocess.run(["luac5.1", "-p", f.name], capture_output=True, text=True)
            except FileNotFoundError:
                return
            self.assertEqual(result.returncode, 0, result.stderr)
        finally:
            os.unlink(f.name)


if __name__ == "__main__":
    unittest.main()
