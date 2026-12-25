#!/usr/bin/env python3
"""tools/fm_analyze.py's `levels` (FRV-316), the market's level mix by day: the client's item tables read by their
header, the level of an item (its required level, else its item level, else none) and its bracket, a small market's
gold, shares, units and price index per bracket and day, and the last third of the days against the first. Standard
library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()


class LevelTest(unittest.TestCase):
    def test_required_level_else_item_level_else_none(self):
        self.assertEqual(fa.item_level({"req": 45, "ilvl": 50}), 45)
        self.assertEqual(fa.item_level({"req": 0, "ilvl": 35}), 35)   # trade goods: the level of their zone
        self.assertIsNone(fa.item_level({"req": 0, "ilvl": 0}))
        self.assertIsNone(fa.item_level({"class": 7}))                # a row of Item.csv alone
        self.assertIsNone(fa.item_level(None))                        # no row in the tables

    def test_brackets(self):
        self.assertEqual([fa.level_bracket(x) for x in (1, 19, 20, 29, 30, 45, 50, 60)],
                         ["1-19", "1-19", "20-29", "20-29", "30-39", "40-49", "50-60", "50-60"])
        self.assertEqual([fa.level_bracket(x) for x in (None, 0, 61)], [None, None, None])

    def test_item_tables_by_their_header(self):
        with tempfile.TemporaryDirectory() as tmp:
            sparse, item, other = (os.path.join(tmp, n) for n in ("ItemSparse.csv", "Item.csv", "Other.csv"))
            with open(sparse, "w", encoding="utf-8") as fh:
                fh.write('ID,Display_lang,RequiredLevel,ItemLevel\n2589,"Linen Cloth, a test",0,5\n'
                         "12345,Blade,55,60\nbad,x,1,1\n")
            with open(item, "w", encoding="utf-8") as fh:
                fh.write("ID,ClassID,SubclassID\n2589,7,5\n12345,2,7\n777,0,0\n")
            info = fa.read_item_tables([sparse, item])
            self.assertEqual(info["2589"], {"req": 0, "ilvl": 5, "class": 7})
            self.assertEqual(info["12345"], {"req": 55, "ilvl": 60, "class": 2})
            self.assertEqual(info["777"], {"class": 0})
            self.assertNotIn("bad", info)
            with open(other, "w", encoding="utf-8") as fh:
                fh.write("ID,Name\n1,x\n")
            with self.assertRaises(SystemExit):
                fa.read_item_tables([other])


class LevelTableTest(unittest.TestCase):
    INFO = {"1": {"req": 10, "ilvl": 12, "class": 4},    # gear of level 10
            "2": {"req": 55, "ilvl": 58, "class": 2},    # a weapon of level 55
            "3": {"req": 0, "ilvl": 55, "class": 7},     # a trade good of a level 55 zone
            "4": {"req": 0, "ilvl": 0, "class": 15}}     # no level
    ROWS = {"1": {1: (100, 2), 2: (100, 2), 3: (200, 2)},   # (the day's price, buyers a day)
            "2": {1: (1000, 1), 3: (1000, 3)},              # no price on day 2: no index
            "3": {1: (50, 4), 2: (50, 4), 3: (50, 4), 9: (70, 4)},
            "4": {1: (10, 10)},
            "5": {1: (10, 10)}}                             # no row in the tables

    def setUp(self):
        self.keep_min = fa.LEVEL_INDEX_MIN
        fa.LEVEL_INDEX_MIN = 1   # a price index of one item, for the fixture

    def tearDown(self):
        fa.LEVEL_INDEX_MIN = self.keep_min

    def test_gold_shares_units_and_index(self):
        t = fa.level_table(self.ROWS, self.INFO, [1, 2, 3])
        self.assertEqual(t["items"], {"1-19": 1, "20-29": 0, "30-39": 0, "40-49": 0, "50-60": 2})
        self.assertEqual(t["total"], [1400, 400, 3600])   # day 1: 2 x 1s + 1 x 10s + 4 x 50c
        self.assertEqual(t["gold"]["50-60"], [1200, 200, 3200])
        self.assertEqual(t["units"]["50-60"], [5, 4, 7])
        self.assertAlmostEqual(t["share"]["1-19"][0], 200 / 1400)
        self.assertIsNone(t["share"]["20-29"][0] or None)
        # the index: each item's day price against its own median over the days, of the items priced every day
        self.assertEqual(t["index"]["1-19"], [1.0, 1.0, 2.0])
        self.assertEqual(t["index"]["50-60"], [1.0, 1.0, 1.0])   # the weapon has no price on day 2: left out
        self.assertEqual(t["index"]["30-39"], [None, None, None])
        # a day outside the kept ones (day 9) counts for nothing; fewer items than LEVEL_INDEX_MIN print no index
        fa.LEVEL_INDEX_MIN = 2
        self.assertEqual(fa.level_table(self.ROWS, self.INFO, [1, 2, 3])["index"]["1-19"], [None, None, None])

    def test_a_table_of_gear_only(self):
        gear = dict(fa.LEVEL_TABLES)["gear a player wears (armor and weapons with a required level)"]
        t = fa.level_table(self.ROWS, self.INFO, [1, 2, 3], gear)
        self.assertEqual(t["items"]["50-60"], 1)   # the trade good is not gear
        self.assertEqual(t["gold"]["50-60"], [1000, 0, 3000])
        self.assertEqual(t["total"], [1200, 200, 3400])

    def test_last_third_against_the_first(self):
        self.assertAlmostEqual(fa.level_trend([1, 1, 1, 5, 5, 5, 2, 2, 2]), 1.0)
        self.assertAlmostEqual(fa.level_trend([4, None, 4, 4, 0, 0, 0, 3, 3, 3]), -0.25)   # None days skipped
        self.assertIsNone(fa.level_trend([1] * 8))   # under 9 days


class LevelDaysTest(unittest.TestCase):
    def test_days_with_6h_of_clean_records(self):
        days = {1: {"rp": [100, 120, 110], "bought": 30.0, "cover": 720.0},
                2: {"rp": [100], "bought": 5.0, "cover": 300.0},     # 5h: too short
                3: {"rp": [], "bought": 5.0, "cover": 900.0}}       # nothing listed
        self.assertEqual(fa.level_days(days), {1: (110, 60.0)})


if __name__ == "__main__":
    unittest.main(verbosity=1)
