#!/usr/bin/env python3
"""tools/fm_analyze.py's `holds` (FRV-314), FRV-285's hold backtest as a command: the usual price and trend of a day,
the strict sale (three 8h listings 1c under the robust price then, never above the one before, the deposits of the
units left, the rest at half), the dip hold's sale on made-up series (a dip back within the wait and sold, one never
back, one back with nobody buying), when the price was back, the days of the whole market, and the gate's line.
Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import math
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

T0 = 1795000000   # 2026-11-18 11:06 UTC
HOUR = 3600
CUT = 1 - fa.AH_CUT
DEPOSIT = 5       # every listing pays 5c a unit in these series


def record(t, **over):
    """one hourly deep record: 20 listed at 10s (the robust price 10s), one unit bought in the hour"""
    r = {"t": t, "min": 1000, "qty": 20, "n": 20, "q5": 10, "q20": 15, "median": 1000, "gap": 60, "sold": 1,
         "soldLow": 1, "new": 0}
    r.update(over)
    return r


def series(price_at, buyers_from=None, hours=150):
    """an item's hourly records from T0: the cheapest price of hour k is price_at(k), a buyer an hour from hour
    buyers_from on (None: nobody buys)"""
    recs = []
    for k in range(hours):
        buys = 1 if buyers_from is not None and k >= buyers_from else 0
        p = price_at(k)
        recs.append(record(T0 + k * HOUR, min=p, median=p, sold=buys, soldLow=buys))
    return fa.FlipSeries("123", recs, [], False, lambda units, price, t=None: DEPOSIT)


class UsualPriceTest(unittest.TestCase):
    def test_usual_trend_and_yesterday(self):
        d = 100
        prices = {d - 7: 1000, d - 6: 1100, d - 5: 1210, d - 4: 1331}   # +10% a day, 4 of the 7 days
        U, slope, y1 = fa.hold_usual(prices, d)
        self.assertEqual(U, (1100 + 1210) / 2)
        self.assertAlmostEqual(slope, math.log(1.1))
        self.assertIsNone(y1)   # no price yesterday
        prices[d - 1] = 990
        self.assertAlmostEqual(fa.hold_usual(prices, d)[2], 0.9)   # 9s 90c against the median of 5 days, 11s
        # fewer than 4 days priced: no usual price; a day's own price never counts for its usual one
        self.assertIsNone(fa.hold_usual({d - 3: 1000, d - 2: 1000, d - 1: 1000, d: 1000}, d))

    def test_day_price_from_records_else_the_rollup(self):
        s = series(lambda k: 1000, hours=30)
        days = fa.hold_days(s)
        first = min(days)
        s.rolls = {first: 777, first - 1: 900}
        prices = fa.hold_prices(s, days)
        self.assertEqual(prices[first], 1000)        # 4+ robust prices on the day: their median
        self.assertEqual(prices[first - 1], 900)     # a day without records: its rollup
        thin = {d: dict(e, rp=e["rp"][:3]) for d, e in days.items()}
        self.assertEqual(fa.hold_prices(s, thin)[first], 777)   # 3 prices are too few: the rollup


class StrictSaleTest(unittest.TestCase):
    def test_three_listings_never_above_the_one_before_then_half(self):
        # nobody buys; the price is 10s, then 9s for the second listing, back at 10s for the third: the listings ask
        # 9s 99c, 8s 99c and 8s 99c (never above the one before), each loses 2 deposits, the rest counts at half
        start = 40
        s = series(lambda k: 900 if start + 8 <= k < start + 16 else 1000)
        gold, price, sold = fa.hold_dump(s, T0 + start * HOUR, 2)
        self.assertEqual((price, sold), (899, 0))
        self.assertAlmostEqual(gold, -3 * 2 * DEPOSIT + 2 * 0.5 * 899 * CUT)

    def test_sold_units_pay_no_deposit(self):
        s = series(lambda k: 1000, buyers_from=0)
        gold, price, sold = fa.hold_dump(s, T0 + 40 * HOUR, 2)
        self.assertEqual((price, sold), (999, 2))   # one buyer an hour: both gone within the first listing
        self.assertAlmostEqual(gold, 2 * 999 * CUT)


class DipHoldTest(unittest.TestCase):
    U, T_BUY, UNITS = 1000, T0 + 30 * HOUR, 2

    def sell(self, s, days=2):
        return fa.hold_sell(s, self.T_BUY, self.UNITS, self.U, 2, self.T_BUY + days * 86400)

    def test_back_within_the_wait_and_sold(self):
        # at 8s until 8h after the buy, then back at 10s with a buyer an hour: the first listing (8h after the buy)
        # asks the lower of 9s 99c and usual, and sells both units
        s = series(lambda k: 800 if k < 38 else 1000, buyers_from=38)
        out = self.sell(s)
        self.assertEqual((out["first"], out["sold"], out["left"], out["lost"]), (8.0, 2, 0.0, 0.0))
        self.assertAlmostEqual(out["gold"], 2 * 999 * CUT)
        self.assertAlmostEqual(out["market"], out["gold"])
        self.assertEqual(fa.hold_back(s, s.idx(self.T_BUY), self.U, 48), 8.0)

    def test_never_back_the_strict_sale_at_the_deadline(self):
        # at 8s for good, nobody buys: no listing while it waits; at the deadline three 8h listings at 7s 99c each lose
        # the deposits of both units, then both count at half
        s = series(lambda k: 800)
        out = self.sell(s)
        self.assertEqual((out["first"], out["sold"], out["left"], out["lost"]), (None, 0, 2, 0.0))
        self.assertAlmostEqual(out["gold"], -3 * 2 * DEPOSIT + 2 * 0.5 * 799 * CUT)
        self.assertAlmostEqual(out["market"], 2 * 800 * CUT)   # the rest at the deadline's robust price, no haircut
        self.assertIsNone(fa.hold_back(s, s.idx(self.T_BUY), self.U, 48))

    def test_back_but_nobody_buys(self):
        # back at 10s 8h after the buy, but nobody buys: a listing every 8h until the deadline (5 in 2 days), each
        # losing both deposits, then the strict sale of the rest
        s = series(lambda k: 800 if k < 38 else 1000)
        out = self.sell(s)
        self.assertEqual((out["first"], out["sold"], out["left"]), (8.0, 0, 2))
        self.assertAlmostEqual(out["lost"], 5 * 2 * DEPOSIT)
        self.assertAlmostEqual(out["gold"], -5 * 2 * DEPOSIT - 3 * 2 * DEPOSIT + 2 * 0.5 * 999 * CUT)
        # a longer wait lists more often: 8 listings in 3 days
        self.assertAlmostEqual(self.sell(s, days=3)["lost"], 8 * 2 * DEPOSIT)


class GateTest(unittest.TestCase):
    def rows(self, first_gold, second_gold, items=10):
        out = []
        for k in range(items):
            out.append({"key": str(k), "t": 100, "gold": first_gold, "cost": 100})
            out.append({"key": str(k), "t": 300, "gold": second_gold, "cost": 100})
        return out

    def test_passes_in_both_halves_and_the_draws_on_enough_days(self):
        g = fa.hold_gate(self.rows(10, 10), 200, 50, draws=200)
        self.assertTrue(g["pass"])
        self.assertEqual(fa.hold_gate_line("Dip hold, wait up to 3 days", g, 200),
                         "Dip hold, wait up to 3 days: PASSES. 20 rows, strict gold 2s 00c on 20s 00c (+10%), first "
                         "half +10%, second half +10%, a gain in 100% of 200 draws; 50 days of hourly records of the "
                         "whole market (45+ asked for a pass)")

    def test_too_few_days(self):
        g = fa.hold_gate(self.rows(10, 10), 200, 20, draws=200)
        self.assertTrue(g["gold_ok"])
        self.assertFalse(g["pass"])
        self.assertIn(": NOT YET (the gold passes, the days do not). ", fa.hold_gate_line("x", g, 200))

    def test_fails_with_a_losing_half(self):
        # the whole earns (+15 - 5 a pair), but the second half lost
        g = fa.hold_gate(self.rows(15, -5), 200, 50, draws=200)
        self.assertGreater(g["gold"], 0)
        self.assertFalse(g["gold_ok"] or g["pass"])
        line = fa.hold_gate_line("x", g, 200)
        self.assertIn(": FAILS. ", line)
        self.assertIn("first half +15%, second half -5%", line)

    def test_fails_without_rows_or_items_to_draw(self):
        self.assertIn("x: FAILS. 0 rows", fa.hold_gate_line("x", fa.hold_gate([], 0, 50), 200))
        few = fa.hold_gate(self.rows(10, 10, items=7), 200, 50, draws=200)   # under 8 items: no bootstrap
        self.assertFalse(few["pass"])
        self.assertIn("a gain in - (under 8 items) of 200 draws", fa.hold_gate_line("x", few, 200))


class WholeMarketDaysTest(unittest.TestCase):
    def test_a_day_with_under_half_the_items_of_the_fullest_is_left_out(self):
        self.assertEqual(fa.whole_market_days({1: 10, 2: 4, 3: 5, 4: 9}), ([1, 3, 4], [2]))
        self.assertEqual(fa.whole_market_days({}), ([], []))


if __name__ == "__main__":
    unittest.main(verbosity=1)
