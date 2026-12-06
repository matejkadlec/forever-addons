#!/usr/bin/env python3
"""The readers of ForeverMarket's plan log (R.plans) in addons/ForeverMarket/tools/fm_analyze.py against the lines of
every format: since 1.103 (FRV-368) a line names the plan's Picks formula as its 12th field (the 11th, a flip's
strategy, left empty for any other pick); a line before it has 10 or 11 fields and was ordered by score per gold
(Maximize PPG, "ppg"). The plans report (_plans) and the flips report's reader (_plan_flips) read both. Standard library
only; run from the repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverMarket", "tools", "fm_analyze.py")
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
        summary = [r[:4] for r in rows if r and r[0] in ("ppg", "optimized", "pph")]
        self.assertEqual(summary, [["optimized", "stock", "plan", "1"], ["ppg", "craft", "also", "good"],
                                   ["ppg", "craft", "plan", "1"], ["ppg", "flip", "plan", "1"],
                                   ["pph", "craft", "also", "good"], ["pph", "flip", "plan", "1"]])
        # the last plans name each pick's formula
        last = [r for r in rows if len(r) > 2 and r[2] in ("ppg", "optimized", "pph")]
        self.assertEqual([r[2] for r in last], ["ppg", "ppg", "ppg", "pph", "pph", "optimized"])

    def test_empty_log(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa._plans(Realm([]), Book(), 5)
        self.assertIn("The plan log is empty", out.getvalue())


if __name__ == "__main__":
    unittest.main()
