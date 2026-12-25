#!/usr/bin/env python3
"""tools/fm_analyze.py's `waits` (FRV-127), the price dips behind Picks' Craft and wait measured again: Picks' wait
table read from its file, the dips of a made-up series (one at a time, back at 95% of usual, a dip not back censored
where its records end, only with a price on all 7 days before, the newest days' from their records: FRV-795), the cell of a dip in Picks' order, the Kaplan-Meier chance and median with censoring, the
materials' price at a moment (the vendor's when cheaper, the usual price for a thin cheapest, none from a stale record)
and the three ways a dip of a crafted product earned. Standard library only; run from the repository root
(tests/run.sh).
"""
import importlib.util
import os
import random
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addons", "ForeverFreeMarket")


def load_tool():
    path = os.path.join(ADDON, "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()

DAY = 10                         # the records' day: days 3 to 9 hold the daily lows, so usual is their median
T0 = fa.EPOCH + DAY * 86400 + 3600


def series(prices, qty=None, q5=None, key="1", commodity=False, lows=None, step=3600):
    """One item's hourly records from T0 with the daily lows of the 7 days before (100 by default)"""
    n = len(prices)
    qty = qty or [20] * n
    q5 = q5 or [2] * n
    recs = {T0 + i * step: (prices[i], qty[i], q5[i]) for i in range(n)}
    days = lows if lows is not None else {d: 100 for d in range(DAY - 7, DAY)}
    return fa.WaitSeries(key, recs, days, commodity)


def dip(key, back, hours=None, follow=0.0):
    return {"key": key, "back": back, "hours": hours, "follow": follow}


class PicksConstants(unittest.TestCase):
    def test_reads_the_wait_table_in_use(self):
        picks = fa.picks_wait_constants(ADDON)
        self.assertIsNotNone(picks)
        for kind in ("item", "commodity"):
            self.assertEqual(len(picks[kind]), len(fa.WAIT_CELLS))
            for p48, hours in picks[kind]:
                self.assertTrue(0 < p48 <= 1 and hours > 0)
        # the report's own dip rule is Picks' TARGET and FLOOD; a change there must reach the report too
        self.assertEqual(picks["TARGET"], fa.WAIT_BACK)
        self.assertEqual(picks["FLOOD"], fa.WAIT_FLOOD)
        self.assertIn("CHEAP_MATERIALS", picks)

    def test_cells_in_picks_order(self):
        # WaitInfo picks WAIT_TABLE[kind][band * 2 + (flood and 2 or 1)]: the report's cells must keep that order
        with open(os.path.join(ADDON, "trade", "picks", "Candidates.lua"), encoding="utf-8") as fh:
            self.assertIn("[band * 2 + (w.flood and 2 or 1)]", fh.read())

    def test_unreadable_table(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(fa.picks_wait_constants(tmp))   # no trade/picks/Base.lua
            os.makedirs(os.path.join(tmp, "trade", "picks"))
            with open(os.path.join(tmp, "trade", "picks", "Base.lua"), "w", encoding="utf-8") as fh:
                fh.write("local WAIT_TABLE = {\n    item = { { 0.89, 3 }, { 0.84, 3 } },\n"
                         "    commodity = { { 0.95, 2 } },\n}\nlocal CHEAP_MATERIALS = 0.85\n")
            self.assertIsNone(fa.picks_wait_constants(tmp))   # fewer cells than the report's
            with open(os.path.join(tmp, "trade", "picks", "Base.lua"), "w", encoding="utf-8") as fh:
                cells = ", ".join("{ 0.%d, %d }" % (90 - i, i + 1) for i in range(6))
                fh.write("local WAIT_TABLE = {\n    item = { %s },\n    commodity = { %s },\n}\n"
                         "local CHEAP_MATERIALS = 0.85\n" % (cells, cells))
            picks = fa.picks_wait_constants(tmp)
            self.assertEqual(picks["item"][2], (0.88, 3.0))
            self.assertEqual(picks["CHEAP_MATERIALS"], 0.85)
            self.assertNotIn("TARGET", picks)


class Dips(unittest.TestCase):
    def test_usual_needs_three_days(self):
        self.assertEqual(series([100]).usual(T0), 100)
        self.assertEqual(series([100], lows={3: 80, 5: 100, 9: 120}).usual(T0), 100)
        self.assertIsNone(series([100], lows={8: 100, 9: 100}).usual(T0))
        self.assertIsNone(series([100], lows={d: 100 for d in range(DAY - 12, DAY - 7)}).usual(T0))   # older than 7 days
        # FRV-487: the 7 days before (8 until 1.139): day 2 is out, so 2, 8 and 9 are 2 days, none
        self.assertIsNone(series([100], lows={2: 100, 8: 100, 9: 100}).usual(T0))

    def test_one_dip_at_a_time_and_censored(self):
        s = series([100, 100, 85, 88, 89, 96, 100, 80, 82, 92],
                   qty=[20, 20, 40, 20, 20, 20, 20, 20, 20, 20], q5=[2, 2, 12, 2, 2, 2, 2, 1, 2, 2])
        got = fa.wait_dips(s)
        self.assertEqual(len(got), 2)   # 88 and 89 stay in the first dip, 82 in the second
        first, second = got
        self.assertEqual(first["t"], T0 + 2 * 3600)
        self.assertAlmostEqual(first["depth"], 0.15)
        self.assertTrue(first["back"])
        self.assertEqual(first["hours"], 3)            # back at the 96, 3 hours on
        self.assertEqual(first["follow"], 7)
        self.assertAlmostEqual(first["qty_ratio"], 2.0)   # 40 against the mean of the records before
        self.assertEqual((first["qty"], first["q5"], first["kind"]), (40, 12, "i"))
        self.assertFalse(second["back"])                # 92 is under 95: not back, censored at the end
        self.assertIsNone(second["hours"])
        self.assertEqual(second["follow"], 2)

    def test_a_dip_starts_only_after_a_record_above(self):
        self.assertEqual(fa.wait_dips(series([85, 84, 100])), [])   # the first record has none before it
        self.assertEqual(len(fa.wait_dips(series([100, 90, 100]))), 1)   # at 90% counts
        self.assertEqual(fa.wait_dips(series([100, 91, 100])), [])
        self.assertEqual(fa.wait_dips(series([100, 80], lows={})), [])   # no usual price, no dip
        self.assertEqual(fa.wait_dips(series([100, 80], commodity=True))[0]["kind"], "c")

    def newest_days(self, first, lows):
        """hourly records at 100 of the days `first` to DAY, on DAY a dip to 80 at its third hour; lows: the rolled up days"""
        start = fa.EPOCH + first * 86400
        n = (DAY - first) * 24 + 5
        recs = {start + i * 3600: (100, 20, 2) for i in range(n)}
        self.at = start + (n - 3) * 3600
        recs[self.at] = (80, 20, 2)
        return fa.WaitSeries("1", recs, {d: 100 for d in lows}, False)

    def test_a_dip_of_the_newest_day(self):
        # FRV-795: the AddOn has no rollup of the last 3 days yet, their records are their price
        s = self.newest_days(DAY - 3, range(DAY - 7, DAY - 3))
        self.assertTrue(s.full_week(self.at))
        got = fa.wait_dips(s)
        self.assertEqual([x["t"] for x in got], [self.at])
        self.assertAlmostEqual(got[0]["depth"], 0.2)
        # the same dip with a price on 6 of the 7 days: Picks would not wait for it
        s = self.newest_days(DAY - 3, range(DAY - 6, DAY - 3))
        self.assertFalse(s.full_week(self.at))
        self.assertEqual(fa.wait_dips(s), [])
        self.assertEqual(s.usual(self.at), 100)          # a material's usual price needs 3 days as before

    def test_a_day_of_records_alone(self):
        # its price is the median of its records (the upper of two), a rollup of the day goes first
        recs = {fa.EPOCH + 9 * 86400 + h * 3600: (p, 20, 2) for h, p in enumerate((90, 120, 100, 300))}
        self.assertEqual(fa.WaitSeries("1", recs, {}, False).days, {9: 120})
        self.assertEqual(fa.WaitSeries("1", recs, {9: 50, 8: 60}, False).days, {8: 60, 9: 50})
        rolled = {8: 60}
        fa.WaitSeries("1", recs, rolled, False)
        self.assertEqual(rolled, {8: 60})                # the caller's rollups stay as they were

    def test_cell(self):
        def cell(q5, qty, ratio):
            return fa.wait_cell({"q5": q5, "qty": qty, "qty_ratio": ratio})
        self.assertEqual(cell(4, 100, 1.0), 0)     # under 5%, as usual
        self.assertEqual(cell(4, 100, 1.5), 1)     # under 5%, flood
        self.assertEqual(cell(5, 100, 1.49), 2)    # 5 to 25%
        self.assertEqual(cell(24, 100, 2.0), 3)
        self.assertEqual(cell(25, 100, 1.0), 4)    # 25%+
        self.assertEqual(cell(3, 0, 1.6), 5)       # nothing listed counts as one unit


class KaplanMeier(unittest.TestCase):
    def test_censored_dips_leave_the_risk_set(self):
        steps = fa.wait_km([dip("a", True, 2), dip("b", False, follow=3), dip("c", True, 4), dip("d", True, 6)])
        self.assertEqual([h for h, _ in steps], [2, 4, 6])
        self.assertAlmostEqual(steps[0][1], 0.75)
        self.assertAlmostEqual(steps[1][1], 0.375)     # 2 left at risk after the censored one at 3h
        self.assertAlmostEqual(steps[2][1], 0.0)
        self.assertAlmostEqual(fa.wait_back(steps, 1), 0.0)
        self.assertAlmostEqual(fa.wait_back(steps, 3), 0.25)
        self.assertAlmostEqual(fa.wait_back(steps, 4), 0.625)
        self.assertEqual(fa.wait_median(steps), 4)

    def test_ties_and_no_median(self):
        steps = fa.wait_km([dip("a", True, 2), dip("b", True, 2), dip("c", False, follow=1), dip("d", False, follow=9),
                            dip("e", False, follow=9)])
        self.assertEqual(len(steps), 1)
        self.assertAlmostEqual(steps[0][1], 0.5)       # two back of the four still at risk at 2h
        self.assertEqual(fa.wait_median(steps), 2)
        steps = fa.wait_km([dip("a", True, 5), dip("b", False, follow=9), dip("c", False, follow=9)])
        self.assertIsNone(fa.wait_median(steps))       # fewer than half back by the end
        self.assertEqual(fa.wait_km([]), [])
        self.assertEqual(fa.wait_back([], 48), 0.0)

    def test_resamples_keep_an_item_together(self):
        dips = [dip("a", True, 2), dip("a", False, follow=9)]
        lo, hi = fa._wait_boot(dips, lambda ds: fa.wait_back(fa.wait_km(ds), 48), 20, random.Random(1))
        self.assertEqual((lo, hi), (0.5, 0.5))          # one item: every resample is the same two dips
        self.assertEqual(fa._wait_boot([], len, 20, random.Random(1)), (None, None))


class Materials(unittest.TestCase):
    def costs(self, vendor=None):
        mats = {"m": series([50, 60], q5=[10, 3], key="m", lows={d: 70 for d in range(DAY - 8, DAY)}),
                "p": series([100, 80], key="p")}
        return fa.WaitCosts(mats, vendor or {}, {"p": {"makes": 2, "mats": [("m", 1), ("v", 2)]}})

    def test_price_at_a_moment(self):
        c = self.costs()
        self.assertEqual(c.price("m", T0), 50)                  # 10 units within 5%: the cheapest counts
        self.assertEqual(c.price("m", T0, need=3), 70)          # fewer than 5 crafts' units: usual, being higher
        self.assertEqual(c.price("m", T0 + 3600), 70)           # 3 units under 5: usual
        self.assertEqual(c.price("m", T0 + 3600 + fa.WAIT_MAT_STALE), 70)
        self.assertIsNone(c.price("m", T0 + 3600 + fa.WAIT_MAT_STALE + 1))   # its last record is stale
        self.assertIsNone(c.price("m", T0 - 1))                 # before the first record
        self.assertIsNone(c.price("v", T0))                     # never seen
        c = self.costs({"m": 40, "v": 5})
        self.assertEqual(c.price("m", T0), 40)                  # the vendor's price, being cheaper
        self.assertEqual(c.price("v", T0), 5)
        self.assertEqual(c.usual("m", T0), 40)
        self.assertEqual(self.costs({"m": 90}).usual("m", T0), 70)

    def test_cost_per_unit(self):
        c = self.costs({"v": 5})
        self.assertEqual(c.cost("p", T0), (50 + 2 * 5) / 2)
        self.assertEqual(c.cost("p", T0, now=False), (70 + 2 * 5) / 2)
        self.assertIsNone(self.costs().cost("p", T0))           # one material without a price

    def test_ways(self):
        net = 1 - fa.AH_CUT
        r = {"u": 100, "p0": 80, "T": 95, "c0": 50, "back": True, "hours": 10, "c_back": 60, "follow": 60}
        now_wait, later, sell_now, back = fa.wait_ways(r)
        self.assertAlmostEqual(now_wait, (95 * net - 50) / 100)
        self.assertAlmostEqual(later, (95 * net - 60) / 100)
        self.assertAlmostEqual(sell_now, (80 * net - 50) / 100)
        self.assertTrue(back)
        self.assertIsNone(fa.wait_ways(dict(r, c_back=None)))    # back, but the later materials have no price
        late = dict(r, hours=49, p_48=85)                         # back only after 48h: sold at the price 48h on
        now_wait, later, _, back = fa.wait_ways(late)
        self.assertAlmostEqual(now_wait, (85 * net - 50) / 100)
        self.assertEqual((later, back), (0.0, False))
        self.assertIsNone(fa.wait_ways(dict(r, back=False, hours=None)))   # no price 48h on
        # under 48h of records after the dip: not counted even when back, else only the dips back would count
        self.assertIsNone(fa.wait_ways(dict(r, follow=47)))
        self.assertIsNone(fa.wait_ways(dict(r, back=False, hours=None, follow=47, p_48=85)))
        self.assertTrue(fa.wait_pays(r))
        self.assertFalse(fa.wait_pays(dict(r, c0=90)))                # 90.25 after the cut is under 92.7

    def test_threshold_gain(self):
        rows = [({"ratio": 0.8}, (0.4, 0.3, 0, True)), ({"ratio": 1.0}, (0.1, 0.3, 0, True))]
        self.assertAlmostEqual(fa._wait_threshold_gain(rows, 0.9), 0.05)    # only the cheap one crafted now
        self.assertAlmostEqual(fa._wait_threshold_gain(rows, 1.05), -0.05)
        self.assertAlmostEqual(fa._wait_threshold_gain(rows, 0.5), 0.0)
        self.assertEqual(fa._wait_threshold_gain([], 0.9), 0.0)
        self.assertAlmostEqual(fa._wait_threshold_gain(rows, fa.WAIT_THRESHOLDS[-1]), -0.05)   # no threshold: all now

    def test_material_rows(self):
        p = series([100, 100, 80, 85, 96] + [97] * 50, key="p")
        m = series([60] * 55, q5=[10] * 55, key="m")
        costs = fa.WaitCosts({"p": p, "m": m}, {}, {"p": {"makes": 1, "mats": [("m", 1)]}})
        x = fa.wait_dips(p)[0]
        self.assertAlmostEqual(x["depth"], 0.2)
        rows = fa.wait_material_rows([x, dict(x, depth=0.12), dict(x, key="q")], {"p": p, "m": m}, costs)
        self.assertEqual(len(rows), 1)                  # under 15% and a product without a recipe are left out
        r = rows[0]
        self.assertAlmostEqual(r["p0"], 80)
        self.assertAlmostEqual(r["T"], 95)
        self.assertEqual((r["c0"], r["ratio"], r["c_back"], r["hours"]), (60, 0.6, 60, 2))
        self.assertEqual(r["p_48"], 97)


if __name__ == "__main__":
    unittest.main()
