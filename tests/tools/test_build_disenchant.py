#!/usr/bin/env python3
"""tools/build_disenchant.py (FRV-550), what disenchanting gives by the client's bands of item levels: on small made-up
tables, a band gets the materials of the entry of Classic's table that holds it, the client's open top band (61 to 99) those of
its highest one, the bands come out in order, and the script stops at a band no entry holds, at a class or quality it does not
know, at a row for one subclass alone and at two bands that overlap. The weapons and armor the client flags as not to be
disenchanted are listed apart, nothing else with that flag is, and no flagged one at all stops the script. Classic's table itself: every entry's chances add up to
100% and every material has its item ID. The file it writes is Lua that ForeverFreeMarket loads.
Standard library only; run from the repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addons", "ForeverFreeMarket")


def load_tool():
    path = os.path.join(ADDON, "tools", "build_disenchant.py")
    spec = importlib.util.spec_from_file_location("build_disenchant", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bd = load_tool()


def row(item_class, quality, low, high, subclass=-1):
    return {"Class": str(item_class), "Quality": str(quality), "MinLevel": str(low), "MaxLevel": str(high),
            "Subclass": str(subclass), "SkillRequired": "0"}


class Bands(unittest.TestCase):
    def test_a_band_gets_its_materials(self):
        out = bd.bands([row(4, 2, 16, 20), row(4, 2, 5, 15), row(2, 2, 5, 15), row(4, 3, 61, 99)])
        self.assertEqual([b[:2] for b in out[(4, 2)]], [(5, 15), (16, 20)])
        self.assertEqual(out[(4, 2)][0][2], [("Strange Dust", 80, 1, 2), ("Lesser Magic Essence", 20, 1, 2)])
        self.assertEqual(out[(2, 2)][0][2], [("Strange Dust", 20, 1, 2), ("Lesser Magic Essence", 80, 1, 2)])
        self.assertEqual(out[(4, 3)][0], (61, 99, [("Large Brilliant Shard", 99.5, 1, 1), ("Nexus Crystal", 0.5, 1, 1)]))

    def test_it_stops_at_what_it_does_not_know(self):
        for table in ([row(4, 2, 14, 17)], [row(4, 5, 5, 15)], [row(7, 2, 5, 15)], [row(4, 2, 5, 15, 3)],
                      [row(4, 4, 30, 39)], [row(4, 3, 5, 15), row(4, 3, 15, 20)]):
            with self.assertRaises(SystemExit):
                bd.bands(table)


def items(*rows):
    """The rows of ItemSparse and Item of (ID, class, quality, Flags_0)"""
    return ([{"ID": str(i), "OverallQualityID": str(q), "Flags_0": str(f)} for i, _, q, f in rows],
            [{"ID": str(i), "ClassID": str(c)} for i, c, _, _ in rows])


class Refused(unittest.TestCase):
    def test_flagged_weapons_and_armor_only(self):
        sparse, item = items((30, 4, 3, 0x8000 | 0x80), (11, 2, 2, 0x8000), (12, 2, 2, 0x80), (13, 0, 2, 0x8000), (14, 4, 1, 0x8000))
        self.assertEqual(bd.refused(sparse, item), [11, 30])

    def test_none_flagged_stops(self):
        with self.assertRaises(SystemExit):
            bd.refused(*items((12, 2, 2, 0x80)))


class ClassicTable(unittest.TestCase):
    def test_chances_and_materials(self):
        for item_class, quality, low, high, drops in bd.LOOT:
            self.assertAlmostEqual(sum(d[1] for d in drops), 100, msg=str((item_class, quality, low)))
            for name, _, least, most in drops:
                self.assertIn(name, bd.MATERIALS)
                self.assertTrue(1 <= least <= most)


class Written(unittest.TestCase):
    def test_the_file(self):
        with tempfile.TemporaryDirectory() as folder:
            table = [row(4, 2, 5, 15), row(2, 4, 61, 99)]
            sparse, item = items((11287, 2, 2, 0x8000), (12, 2, 2, 0))
            for name, content in (("ItemDisenchantLoot", table), ("ItemSparse", sparse), ("Item", item)):
                with open(os.path.join(folder, name + ".csv"), "w", encoding="utf-8") as f:
                    f.write(",".join(content[0]) + "\n" + "".join(",".join(r.values()) + "\n" for r in content))
            out = os.path.join(folder, "DisenchantData.lua")
            argv, sys.argv = sys.argv, ["build_disenchant.py", "--dir", folder, "--build", "1.60.1.1", "--out", out]
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    bd.main()
            finally:
                sys.argv = argv
            with open(out, encoding="utf-8") as f:
                text = f.read()
            self.assertIn("build 1.60.1.1", text)
            self.assertIn("never edit by hand", text)
            self.assertIn("{ 5, 15, { 10940, 0.8, 1, 2 }, { 10938, 0.2, 1, 2 } },", text)
            self.assertIn("{ 61, 99, { 20725, 1, 1, 2 } },", text)
            self.assertIn("ipairs({\n    11287,\n}) do FM.NO_DISENCHANT[id] = true end", text)
            if shutil.which("luac5.1"):
                subprocess.run(["luac5.1", "-p", out], check=True)


if __name__ == "__main__":
    unittest.main()
