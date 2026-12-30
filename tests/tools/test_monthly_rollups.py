#!/usr/bin/env python3
"""tools/fm_analyze.py's reader of the monthly rollups (Market.months, FRV-317): a month line written before 1.90
("M<month>,days,sumDay,low,scans,n,sumQty") reads as before with its demand not known, a line from 1.90 on adds the
sold units, their value and the measured days, and a line without a measured day knows no demand either (None, never
0). And of the daily ones (Market.rollups): the day's buyers and answers at a line's end (FRV-1020), None on a line without
them. Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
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


def market(m):
    """A Market without a saved variables file: only the one item's monthly rollups"""
    mk = object.__new__(fa.Market)
    mk.items = {"2318": {"m": m}}
    return mk


def line(month, days, sum_day, low, scans, n, sum_qty, *demand):
    return ",".join(["M" + base36(month)] + [base36(x) for x in (days, sum_day, low, scans, n, sum_qty) + demand])


class MonthlyRollups(unittest.TestCase):
    def test_old_line_reads_as_before_without_demand(self):
        # October 2026 (month 9): 3 days with a price of others averaging 100 each, lowest 90, 6 records, 60 units
        (mo,) = market(line(9, 3, 300, 90, 5, 6, 60)).months("2318")
        self.assertEqual((mo["year"], mo["mon"], mo["days"], mo["avg"], mo["low"]), (2026, 10, 3, 100, 90))
        self.assertEqual(mo["avgQty"], 10)
        self.assertIsNone(mo["sold"], "a line before 1.90: demand not known")
        self.assertIsNone(mo["soldVal"])
        self.assertIsNone(mo["soldDays"])

    def test_new_line_has_demand(self):
        # November 2026 (month 10): 40 units left the AH for 5000 copper on 2 measured days
        (mo,) = market(line(10, 2, 200, 95, 4, 4, 40, 40, 5000, 2)).months("2318")
        self.assertEqual((mo["mon"], mo["sold"], mo["soldVal"], mo["soldDays"]), (11, 40, 5000, 2))

    def test_new_line_without_a_measured_day_knows_no_demand(self):
        (mo,) = market(line(10, 1, 100, 100, 1, 1, 5, 0, 0, 0)).months("2318")
        self.assertIsNone(mo["sold"], "no measured day: not known, never 0")

    def test_both_forms_side_by_side(self):
        months = market(";".join([line(9, 1, 100, 100, 1, 1, 5), line(10, 1, 120, 120, 1, 1, 5, 3, 360, 1)])).months("2318")
        self.assertEqual([mo["sold"] for mo in months], [None, 3])

    def test_no_monthly_rollups(self):
        self.assertEqual(market("").months("2318"), [])
        self.assertEqual(market(None).months("2318"), [])


class DailyRollups(unittest.TestCase):
    def rolls(self, *lines):
        mk = object.__new__(fa.Market)
        mk.items = {"2318": {"r": ";".join(lines)}}
        return mk.rollups("2318")

    def test_buyers_and_answers(self):
        # day 300: 2 records at 100 and 110, 40 units listed in all, 5 gone for 520, 1 not told, 120 minutes
        day = ",".join(["D" + base36(300)] + [base36(x) for x in (2, 2, 100, 210, 40, 5, 520, 1, 120)])
        both, others, no_answer, old, old_others = self.rolls(
            day + ",,,,4,2", day + "," + base36(1) + "," + base36(110) + "," + base36(110) + ",4,2", day + ",,,,0", day,
            day + "," + base36(1) + "," + base36(110) + "," + base36(110))
        self.assertEqual([(z["bought"], z["answers"]) for z in (both, others, no_answer, old, old_others)],
                         [(4, 2), (4, 2), (0, 0), (None, None), (None, None)])
        for z in (both, others, no_answer, old, old_others):
            self.assertEqual((z["day"], z["n"], z["avgMin"], z["avgQty"], z["sold"], z["soldVal"], z["gap"]),
                             (300, 2, 105, 20, 5, 520, 120), "the rest reads as before")


if __name__ == "__main__":
    unittest.main(verbosity=1)
