#!/usr/bin/env python3
"""The readers of ForeverFreeMarket's plan log (R.plans) in addons/ForeverFreeMarket/tools/fm_analyze.py against the lines of
every format: since 1.103 (FRV-368) a line names the plan's Picks formula as its 12th field (the 11th, a flip's
strategy, left empty for any other pick); a line before it has 10 or 11 fields and was ordered by score per gold
(Maximize PPG, "ppg"); since 1.220 (FRV-830) a pick listed for 2h has a 13th field, "2"; since 1.259 (FRV-1022) every line
has 15: the 13th empty for 8h, the planned price in copper and the Confidence of the listing at it in percent. The plans
report (_plans) and the flips report's reader (_plan_flips) read all of them. Standard library only; run from the
repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()


def base36(n):
    """Own encoder, so the lines do not reuse the code under test"""
    digits, s, n = "0123456789abcdefghijklmnopqrstuvwxyz", "", int(n)
    while True:
        n, rest = divmod(n, 36)
        s = digits[rest] + s
        if n == 0:
            return s


T1, T2, T3 = base36(400000), base36(400600), base36(401200)
LINES = [
    # 1.40 to 1.57: 9 or 10 fields
    ",".join([T1, "Ada", "100", "craft", "5", "11000", "4900", "80", "1", ""]),
    # 1.58 to 1.102: a flip's strategy as the 11th field
    ",".join([T2, "Ada", "810", "flip", "13", "83000", "23600", "70", "1", "", "buyout"]),
    ",".join([T2, "Ada", "100", "craft", "5", "11000", "4900", "80", "2", "x", ""]),
    # 1.103: the formula as the 12th
    ",".join([T3, "Ada", "810", "flip", "13", "83000", "23600", "70", "1", "", "buyout", "pph"]),
    ",".join([T3, "Ada", "100", "craft", "5", "11000", "4900", "80", "2", "x", "", "pph"]),
    ",".join([T3, "Ada", "200", "stock", "4", "0", "900", "90", "3", "", "", "optimized"]),
]
# 1.220: a 13th field for a pick listed for 2h; the same item for 8h in the plan before it
HOURS = [
    ",".join([T1, "Ada", "300", "craft", "10", "9000", "2000", "80", "1", "", "", "ppg"]),
    ",".join([T3, "Ada", "300", "craft", "10", "9000", "1500", "80", "1", "", "", "ppg", "2"]),
]
# 1.259: the planned price and its Confidence as the 14th and 15th; the 13th is empty for 8h
PRICED = [
    ",".join([T1, "Ada", "300", "craft", "10", "9000", "2000", "75", "1", "", "", "ppg", "", "11095", "75"]),
    ",".join([T1, "Ada", "810", "flip", "13", "83000", "23600", "51", "2", "", "dip", "ppg", "", "20000", "83"]),
    ",".join([T3, "Ada", "300", "craft", "10", "9000", "1500", "60", "1", "", "", "ppg", "2", "10995", "60"]),
]


class Realm:
    def __init__(self, plans, buys=None):
        self.r = {"plans": plans, "buys": buys or []}

    def name(self, key):
        return "item " + key


class Book:
    by_key = {}

    def sold_before(self, listing, t):
        return 0


class PlanLogTest(unittest.TestCase):
    def test_formula_field(self):
        self.assertEqual(fa.plan_formula(LINES[0].split(",")), "ppg", "a line of 1.40")
        self.assertEqual(fa.plan_formula(LINES[1].split(",")), "ppg", "a line of 1.58 to 1.102")
        self.assertEqual(fa.plan_formula(LINES[3].split(",")), "pph", "a line of 1.103")
        self.assertEqual(fa.plan_formula(LINES[5].split(",")), "optimized", "Optimized profit")
        self.assertEqual(fa.plan_formula(("x," * 11 + ",").split(",")), "ppg", "an empty 12th field")

    def test_flips_reader(self):
        flips = fa._plan_flips(Realm(LINES), Book())
        self.assertEqual([(f["key"], f["strategy"], f["formula"]) for f in flips],
                         [("810", "buyout", "ppg"), ("810", "buyout", "pph")], "only the flips, old and new")

    def test_plans_report(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa._plans(Realm(LINES), Book(), 5)
        text = out.getvalue()
        self.assertIn("The plan log (3 plans, 6 picks)", text)
        rows = [line.split() for line in text.splitlines()]
        # the summary by formula, kind and part: Maximize PPG's three picks and the two of Maximize PPH apart
        summary = [r[:5] for r in rows if r and r[0] in ("ppg", "optimized", "pph")]
        self.assertEqual(summary, [["optimized", "stock", "8h", "plan", "1"], ["ppg", "craft", "8h", "also", "good"],
                                   ["ppg", "craft", "8h", "plan", "1"], ["ppg", "flip", "8h", "plan", "1"],
                                   ["pph", "craft", "8h", "also", "good"], ["pph", "flip", "8h", "plan", "1"]])
        # the last plans name each pick's formula
        last = [r for r in rows if len(r) > 2 and r[2] in ("ppg", "optimized", "pph")]
        self.assertEqual([r[2] for r in last], ["ppg", "ppg", "ppg", "pph", "pph", "optimized"])

    def test_hours_field(self):
        self.assertEqual([fa.plan_hours(line.split(",")) for line in LINES + HOURS], [8] * 6 + [8, 2])
        self.assertEqual(fa.plan_formula(HOURS[1].split(",")), "ppg", "the 12th field stays the formula")
        self.assertEqual(fa._plan_flips(Realm(HOURS), Book()), [], "no flips")

    def test_plans_report_by_length(self):
        """each pick's sales within its own length: of 10 posted, 6 sold in 2h and 8 in 8h"""
        class Sold(Book):
            by_key = {"300": [{"t": t, "n": 10, "unit": 100} for t in (400010, 401210)]}

            def sold_before(self, listing, t):
                return 6 if t - listing["t"] == 120 else 8 if t - listing["t"] == 480 else 0
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa._plans(Realm(HOURS), Sold(), 5)
        rows = [line.split() for line in out.getvalue().splitlines()]
        self.assertEqual([r for r in rows if r and r[0] == "ppg"],
                         [["ppg", "craft", "2h", "plan", "1", "1", "10", "10", "6", "60%"],
                          ["ppg", "craft", "8h", "plan", "1", "1", "10", "10", "8", "80%"]])
        last = [r for r in rows if len(r) > 2 and r[2] == "ppg"]
        self.assertEqual([[x for x in r if x in ("2h", "8h")] for r in last], [["8h"], ["2h"]], "each pick's length")

    def test_price_and_confidence_fields(self):
        """old lines have neither; the other fields stay where they were"""
        self.assertEqual([fa.plan_price(line.split(",")) for line in LINES + HOURS], [(None, None)] * 8)
        self.assertEqual([fa.plan_price(line.split(",")) for line in PRICED], [(11095, 75), (20000, 83), (10995, 60)])
        self.assertEqual([fa.plan_hours(line.split(",")) for line in PRICED], [8, 8, 2])
        self.assertEqual([fa.plan_formula(line.split(",")) for line in PRICED], ["ppg"] * 3)
        self.assertEqual([(f["key"], f["strategy"]) for f in fa._plan_flips(Realm(PRICED), Book())], [("810", "dip")])

    def test_plans_report_with_prices(self):
        """a line with a price shows it and its Confidence, one before it neither"""
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa._plans(Realm(HOURS[:1] + PRICED[2:]), Book(), 5)
        last = [line for line in out.getvalue().splitlines() if " ppg " in line and "item 300" in line]
        self.assertEqual(len(last), 2, out.getvalue())
        self.assertNotIn("60%", last[0])
        self.assertIn("60%", last[1])

    def test_empty_log(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa._plans(Realm([]), Book(), 5)
        self.assertIn("The plan log is empty", out.getvalue())


if __name__ == "__main__":
    unittest.main()
