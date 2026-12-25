#!/usr/bin/env python3
"""tools/fm_analyze.py's `holds` (FRV-314), FRV-285's hold backtest as a command: the usual price and trend of a day,
the strict sale (three listings of 8 covered hours 1c under the robust price then, never above the one before, the
deposits of the units left, the rest at half; no count without 24 covered hours of records after it, FRV-355), the dip
hold's sale on made-up series (a dip back within the wait and sold, one never back, one back with nobody buying, one
left out near the records' end), when the price was back, the rule that decides the holds (what a dip hold buys, one
hold of an item at a time, the records a sale needs after it, a hold left out and counted, the trend hold and its stock
gate), held stock's sale left out and counted, the days of the whole market, and the gate's line.
Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import math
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


def series(price_at, buyers_from=None, hours=150, buys=1, **over):
    """an item's hourly records from T0: the cheapest price of hour k is price_at(k), `buys` buyers an hour from hour
    buyers_from on (None: nobody buys); `over` sets other fields of every record"""
    recs = []
    for k in range(hours):
        n = buys if buyers_from is not None and k >= buyers_from else 0
        p = price_at(k)
        recs.append(record(T0 + k * HOUR, min=p, median=p, sold=n, soldLow=n, **over))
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
        full = min(d for d in days if len(days[d]["rp"]) >= 4)   # the local first day may hold fewer records
        before = min(days) - 1
        s.rolls = {full: 777, before: 900}
        prices = fa.hold_prices(s, days)
        self.assertEqual(prices[full], 1000)         # 4+ robust prices on the day: their median
        self.assertEqual(prices[before], 900)        # a day without records: its rollup
        thin = {d: dict(e, rp=e["rp"][:3]) for d, e in days.items()}
        self.assertEqual(fa.hold_prices(s, thin)[full], 777)   # 3 prices are too few: the rollup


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

    def test_a_night_without_scans_gives_no_time(self):
        # FRV-355: one buyer an hour, no records from hour 44 to 56 (one record after it, gap 12h, no sale counted): 10
        # units listed at hour 40 sell 4 before the night and 4 after it in their first listing, which ends at hour 60,
        # and the last 2 in the second; one deposit of 2 units lost
        recs = [record(T0 + k * HOUR) for k in range(45)]
        recs.append(record(T0 + 56 * HOUR, gap=12 * 60, sold=0, soldLow=0))
        recs += [record(T0 + k * HOUR) for k in range(57, 120)]
        s = fa.FlipSeries("123", recs, [], False, lambda units, price, t=None: DEPOSIT)
        gold, price, sold = fa.hold_dump(s, T0 + 40 * HOUR, 10)
        self.assertEqual((price, sold), (999, 10))
        self.assertAlmostEqual(gold, 10 * 999 * CUT - 2 * DEPOSIT)

    def test_no_count_without_24_covered_hours_after_it(self):
        # FRV-355: the strict sale counts only with three listings' covered hours of records after it, as the strict
        # count of flips: 2 hours before the records end there are none; at hour 80 the clock has 39 hours left, but a
        # night without scans from hour 100 to 112 (all of it uncovered) leaves 27 covered hours, and at hour 90 only 17
        s = series(lambda k: 1000, buyers_from=0, hours=120)
        self.assertIsNone(fa.hold_dump(s, T0 + 118 * HOUR, 30))
        recs = [record(T0 + k * HOUR) for k in range(101)]
        recs.append(record(T0 + 112 * HOUR, gap=12 * 60, sold=0, soldLow=0))
        recs += [record(T0 + k * HOUR) for k in range(113, 120)]
        s = fa.FlipSeries("123", recs, [], False, lambda units, price, t=None: DEPOSIT)
        self.assertIsNotNone(fa.hold_dump(s, T0 + 80 * HOUR, 2))
        self.assertIsNone(fa.hold_dump(s, T0 + 90 * HOUR, 2))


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

    def test_left_out_without_24_covered_hours_after_the_deadline(self):
        # FRV-355: the deadline (hour 78) is followed by 19 hours of records: no count, also for a hold that sold out
        # before it (else the rows near the records' end that sold would stay and the others go)
        self.assertIsNone(self.sell(series(lambda k: 800, hours=98)))
        sold_out = series(lambda k: 800 if k < 38 else 1000, buyers_from=38, hours=98)
        self.assertIsNone(self.sell(sold_out))
        self.assertIsNotNone(self.sell(series(lambda k: 800 if k < 38 else 1000, buyers_from=38, hours=103)))


class HoldRowsTest(unittest.TestCase):
    """hold_rows, the rule that decides the holds of an item, on 220 hourly records with the day prices given"""

    def rows(self, s, price_of_day):
        days = fa.hold_days(s)
        first = min(days)
        return fa.hold_rows(s, {d: price_of_day(d - first) for d in range(first - 10, max(days) + 1)})

    def test_a_dip_buys_one_listing_under_the_limit(self):
        # usual 10s; at 8s from hour 40 to 50 (the estimated ladder: 5 units at 8s, the next at 8s 40c), then back at
        # 10s. The limit is 95% of usual x 0.95 / 1.10 = 8s 20c: with a buyer an hour one 8h listing (4 units) is less
        # than the 5 under it, with two an hour (8 units) the limit stops at 5
        for buys, units in ((1, 4), (2, 5)):
            s = series(lambda k: 800 if 40 <= k < 50 else 1000, buyers_from=0, hours=220, buys=buys)
            r = self.rows(s, lambda d: 1000)[("dip", 2)][0]
            self.assertEqual((r["t"], r["units"], r["cost"]), (T0 + 40 * HOUR, units, units * 800))
            self.assertEqual((r["U"], r["thin"], r["back"]), (1000, False, 10.0))
            sale = fa.hold_sell(s, r["t"], units, 1000, 4 * buys, r["t"] + 2 * 86400)
            self.assertAlmostEqual(r["gold"], sale["gold"] - r["cost"])
            self.assertAlmostEqual(r["gold"], units * 999 * CUT - units * 800)   # listed 16h after the buy, all sold

    def test_one_hold_of_an_item_at_a_time_and_the_records_after_it(self):
        # dips at hours 40, 70 and 120. Wait 2 days: busy until 40 + 48 + 24 = 112h, so the dip at 70 adds nothing and
        # the one at 120 a second hold; 3 and 5 days are busy past 120; 7 days needs 7 x 24 + 24.5 hours of records
        # after its entry and 180 are left
        s = series(lambda k: 800 if 40 <= k < 50 or 70 <= k < 80 or 120 <= k < 130 else 1000, buyers_from=0,
                   hours=220)
        rows = self.rows(s, lambda d: 1000)
        self.assertEqual({v: [(r["t"] - T0) / HOUR for r in rs] for v, rs in rows.items() if v[0] == "dip"},
                         {("dip", 2): [40.0, 120.0], ("dip", 3): [40.0], ("dip", 5): [40.0], ("dip", 7): []})
        # nobody buys: under a fifth of the Flip's MIN_BUYERS, no hold at all
        s = series(lambda k: 800 if 40 <= k < 50 else 1000, hours=220)
        self.assertEqual([r for rs in self.rows(s, lambda d: 1000).values() for r in rs], [])

    def test_a_trend_hold_and_its_stock_gate(self):
        # the day prices rose 5% a day and the price stays at 10s (98% of usual on the second day): a trend hold buys
        # one listing at the first record it reads (hour 24) and sells by the strict sale 3 days later
        rising = lambda d: int(800 * 1.05 ** (d + 8))
        s = series(lambda k: 1000, buyers_from=0, hours=220)
        r = self.rows(s, rising)[("trend", 3)][0]
        self.assertEqual((r["t"], r["units"], r["cost"]), (T0 + 24 * HOUR, 4, 4000))
        self.assertAlmostEqual(r["gold"], fa.hold_dump(s, r["t"] + 3 * 86400, 4)[0] - 4000)
        # others list 60 units against 24 buyers a day, more than 2 days of them: no trend hold
        s = series(lambda k: 1000, buyers_from=0, hours=220, qty=60, n=60)
        self.assertEqual(self.rows(s, rising)[("trend", 3)], [])

    def test_a_hold_without_covered_hours_after_its_sale_is_left_out_and_counted(self):
        # FRV-355: the dip at hour 40 of a 2-day hold has its deadline at hour 88; the records end at hour 118, 78 hours
        # after the dip (the clock's quick check asks for 72.5), but a night without scans from hour 100 to 112 leaves
        # 18 covered hours after the deadline: the hold is left out and counted once (its item stays busy)
        recs = [record(T0 + k * HOUR, min=800 if 40 <= k < 50 else 1000, median=800 if 40 <= k < 50 else 1000)
                for k in range(101)]
        recs.append(record(T0 + 112 * HOUR, gap=12 * 60, sold=0, soldLow=0))
        recs += [record(T0 + k * HOUR) for k in range(113, 119)]
        s = fa.FlipSeries("123", recs, [], False, lambda units, price, t=None: DEPOSIT)
        days = fa.hold_days(s)
        first = min(days)
        skipped = {}
        rows = fa.hold_rows(s, {d: 1000 for d in range(first - 10, max(days) + 1)}, waits=(2,), trends=(),
                            skipped=skipped)
        self.assertEqual((rows[("dip", 2)], skipped), ([], {("dip", 2): 1}))


class HeldStockTest(unittest.TestCase):
    def test_a_sale_without_covered_hours_after_it_is_left_out_and_counted(self):
        # FRV-355: stock held from 12:00 of each day (the first row at hour 24 or 25, as the local clock falls), sold
        # now or in a day; the records end at hour 130 after a night without scans from hour 100 to 112. The last row
        # (hour 72 or 73) passes the clock's check, sells now on covered hours, but its sale a day later has 21 or 22
        # covered hours after it: that sale is left out and counted, the row stays
        recs = [record(T0 + k * HOUR) for k in range(101)]
        recs.append(record(T0 + 112 * HOUR, gap=12 * 60, sold=0, soldLow=0))
        recs += [record(T0 + k * HOUR) for k in range(113, 131)]
        s = fa.FlipSeries("123", recs, [], False, lambda units, price, t=None: DEPOSIT)
        days = fa.hold_days(s)
        prices = {d: 1000 for d in range(min(days) - 10, max(days) + 1)}
        skipped = {}
        rows = fa.hold_stock(s, prices, hours=(1,), skipped=skipped)
        clean = fa.hold_stock(series(lambda k: 1000, buyers_from=0, hours=131), prices, hours=(1,))
        self.assertEqual(skipped, {1: 1})
        self.assertEqual([r["t"] for r in rows], [r["t"] for r in clean])
        self.assertEqual([1 in r["later"] for r in rows], [True] * (len(rows) - 1) + [False])
        self.assertTrue(all(1 in r["later"] for r in clean))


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
