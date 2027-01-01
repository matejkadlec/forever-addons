#!/usr/bin/env python3
"""The port of the flip rule (flip_rule in addons/ForeverFreeMarket/tools/fm_analyze.py, FRV-139) against the shared cases of
tests/fixtures/flip_cases.txt, which tests/foreverfreemarket/flips_test.lua holds FM.FlipRule (trade/calc/FlipRule.lua, FRV-135) to:
both must give the same rows and reasons. Standard library only; run from the repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FIXTURE = os.path.join(ROOT, "tests", "fixtures", "flip_cases.txt")
FLAGS = {"commodity", "fresh", "any", "thin"}


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()


def values(words):
    out = {}
    for w in words:
        name, value = w.split("=", 1)
        if value == "none":
            out[name] = None
        elif name in FLAGS:
            out[name] = value == "1"
        elif name == "kind":
            out[name] = value
        else:
            out[name] = float(value) if "." in value else int(value)
    return out


def cases():
    out, case = [], None
    with open(FIXTURE, encoding="utf-8") as f:
        for line in f:
            text = line.split("#", 1)[0].strip()
            if not text:
                continue
            w = text.split()
            if w[0] == "case":
                case = {"name": w[1], "ladder": [], "lim": None}
                out.append(case)
            elif w[0] == "ladder":
                case["ladder"] = [tuple(int(x) for x in level.split("x")) for level in w[1:]]
            elif w[0] in ("st", "lim", "expect"):
                case[w[0]] = values(w[1:])
                if w[0] == "st":
                    case["st"].setdefault("conf", 0.80)   # the Confidence of a flip listed now (FRV-1025)
            elif w[0] == "none":
                case["none"] = text[len("none"):].strip()
    return out


class FlipRuleTest(unittest.TestCase):
    def test_cases(self):
        all_cases = cases()
        self.assertGreaterEqual(len(all_cases), 25)
        for case in all_cases:
            with self.subTest(case["name"]):
                got = fa.flip_rule(case["ladder"], dict(case["st"]), dict(case["lim"]) if case["lim"] else None)
                row, why = got[0], got[1]
                if "none" in case:
                    self.assertIsNone(row)
                    self.assertEqual(why, case["none"])
                else:
                    self.assertIsNotNone(row, why)
                    for name, value in case["expect"].items():
                        self.assertEqual(row[name], value, name)

    def test_robust_price(self):
        # 100 listed: 2 units near the cheapest are needed; your auction cheapest: the cheapest of others
        self.assertEqual(fa.flip_robust({"min": 1000, "qty": 100, "q5": 2}), 1000)
        self.assertEqual(fa.flip_robust({"min": 1000, "qty": 100, "q5": 1, "q20": 2}), 1100)
        self.assertEqual(fa.flip_robust({"min": 1000, "qty": 100, "q5": 1, "q20": 1, "median": 2200}), 1500)
        self.assertEqual(fa.flip_robust({"min": 900, "qty": 100, "q5": 5, "minOther": 1000}), 1000)
        self.assertIsNone(fa.flip_robust({"qty": 100}))

    def test_outcome(self):
        # FRV-1025: a flip listed now by the Confidence of its listing: what sells earns the price after the cut less its
        # cost, what does not loses its deposit; the worst case: nothing sells in 8h, all of it later at 85%
        late = 0.85 * 9999 * 0.95 - 700
        for kind, commodity, q in (("under", False, 0.55), ("buyout", True, 0.40), ("buyout", False, 0.9)):
            e, w, chance, hours, _ = fa.flip_outcome({"kind": kind, "sell": 9999, "chance": q, "batch": 2}, commodity, 700, 5, 20000)
            self.assertAlmostEqual(e, q * (5 * 9999 * 0.95 - 20000) - (1 - q) * 5 * 700)
            self.assertAlmostEqual(w, 5 * late - 20000)
            self.assertEqual((chance, hours), (q, 0))
        self.assertEqual(fa.FLIP["LEAST"], fa.confidence_constants(os.path.join(ROOT, "addons", "ForeverFreeMarket"))["PRICE"]["LEAST"])
        # a Dip's cell by its depth: a commodity behind 8 to 12 hours of buyers after a slide, an item behind up to 8
        far = fa.FLIP["WAIT"][True]["slid"][4]
        e2, w2, c2, h2, cell = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": far}, True, 100, 10, 50000)
        self.assertEqual((c2, h2, cell), (0.78, 20, far))
        near = fa.FLIP["WAIT"][False]["near"]
        e3, w3, c3, h3, _ = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": near}, False, 100, 10, 50000)
        self.assertEqual((c3, h3), (0.95, 4))
        # FRV-341, FRV-375: a Dip's listing once the price is back by what such listings brought (FLIP BACK): a
        # commodity's deep Dip's unit 98% of the target after the cut less 0.4 deposits, its shallow Dip's 100% less 0.3,
        # an item's 94% less 0.9; the price not back: 85% of the price at the buy, the deposit lost, which is also the
        # worst case
        miss = 10 * (0.85 * 6000 * 0.95 - 100) - 50000
        back = 10 * (0.98 * 9500 * 0.95 - 0.4 * 100) - 50000
        self.assertAlmostEqual(e2, 0.78 * back + 0.22 * miss)
        self.assertAlmostEqual(w2, miss)
        back = 10 * (0.94 * 9500 * 0.95 - 0.9 * 100) - 50000
        self.assertAlmostEqual(e3, 0.95 * back + 0.05 * miss)
        self.assertAlmostEqual(w3, miss)
        e5, w5, _, _, _ = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": far, "shallow": True}, True,
                                          100, 10, 50000)
        back = 10 * (1.00 * 9500 * 0.95 - 0.3 * 100) - 50000
        self.assertAlmostEqual(e5, 0.78 * back + 0.22 * miss)
        self.assertAlmostEqual(w5, miss)
        # shallow is a commodity's alone: an item's row with it counts as an item's Dip
        self.assertAlmostEqual(fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": near, "shallow": True},
                                               False, 100, 10, 50000)[0], e3)
        # units beyond one listing (those you hold, in a pick) count at half the list price, as for any flip
        e4 = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": near, "batch": 4}, False, 100, 10, 50000)[0]
        back = 4 * (0.94 * 9500 * 0.95 - 0.9 * 100) + 6 * (0.5 * 9500 * 0.95 - 100) - 50000
        self.assertAlmostEqual(e4, 0.95 * back + 0.05 * miss)
        # FRV-853: the second batch of a commodity's clean Dip at 0.96 of the first's yield, the units over two at half
        for units, second, rest in ((4, 0, 0), (7, 3, 0), (8, 4, 0), (10, 4, 2)):
            got = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": far, "batch": 4, "batches": 2}, True, 100,
                                  units, 5000 * units)
            back = (4 * (0.98 * 9500 * 0.95 - 0.4 * 100) + second * (0.96 * 0.98 * 9500 * 0.95 - 0.4 * 100)
                    + rest * (0.5 * 9500 * 0.95 - 100) - 5000 * units)
            miss = units * (0.85 * 6000 * 0.95 - 100) - 5000 * units
            self.assertAlmostEqual(got[0], 0.78 * back + 0.22 * miss, msg=units)
            self.assertAlmostEqual(got[1], miss, msg=units)
        self.assertEqual((fa.FLIP["DIP_BATCHES"], fa.FLIP["SECOND"]), (2, 0.96))
        self.assertEqual(fa.FLIP["BACK"], {False: {"yield": 0.94, "deposits": 0.9}, True: {"yield": 0.98, "deposits": 0.4},
                                           "shallow": {"yield": 1.00, "deposits": 0.3}})
        # the rule picks the cell: 8 of others under the target are 6.4h of 30 buyers a day (near), 107 of 134 buyers
        # 19h (far)
        row, _ = fa.flip_rule([(6000, 3), (6500, 10)], {"u72": 10000, "buyers": 30, "listed72": 13, "swing": 0.3,
                                                         "fresh": True})[:2]
        self.assertEqual((row["kind"], row["depth"], row["wait"]), ("dip", 8, near))
        self.assertAlmostEqual(row["depthHours"], 6.4)
        self.assertEqual(row["hours"], 7)   # not back before the 6.4h of buyers (FRV-831)
        # FM.FlipWait's port, an item: the hours the cell's or the depth's; 240 buyers a day, so 10 units are an hour
        # (tests/foreverfreemarket/flipdepth_test.lua's cases)
        for depth, name, hours in ((0, "near", 4), (41, "near", 5), (80, "near", 8), (81, "far", 10), (166, "far", 17)):
            cell, wait, behind = fa.flip_wait(False, depth, 240)
            self.assertEqual((cell, wait), (fa.FLIP["WAIT"][False][name], hours), depth)
            self.assertAlmostEqual(behind, depth / 10)
        self.assertEqual(fa.flip_wait(False, 50, 0)[1:], (4, 0))

    def test_commodity_wait(self):
        # FRV-852: a commodity's cell by the hours of buyers under its target and a slide before it, the measured table;
        # 240 buyers a day, so 10 units are an hour. Each band at its upper edge and one unit over it
        steady = ((0.84, 0.94, 0.97, 2), (0.72, 0.91, 0.97, 4), (0.62, 0.88, 0.97, 5), (0.48, 0.73, 0.89, 9),
                  (0.44, 0.70, 0.81, 11), (0.26, 0.63, 0.81, 13), (0.17, 0.50, 0.69, 24))
        slid = ((0.68, 0.88, 0.92, 4), (0.45, 0.75, 0.91, 10), (0.40, 0.75, 0.85, 10), (0.31, 0.60, 0.78, 15),
                (0.30, 0.55, 0.78, 20), (0.20, 0.54, 0.72, 24), (0.12, 0.45, 0.63, 27))
        edges = (2, 4, 6, 8, 12, 16, 24)

        def of(depth, *args):
            cell, wait, behind = fa.flip_wait(True, depth, 240, *args)
            self.assertAlmostEqual(behind, depth / 10)
            return cell["p8"], cell["p24"], cell["p48"], wait
        for rows, slide in ((steady, False), (slid, True), (slid, None)):   # (not known: as after a slide)
            for k, (p8, p24, p48, hours) in enumerate(rows):
                self.assertEqual(of(10 * edges[k], slide, 5000), (p8, p24, p48, max(hours, edges[k])), (slide, edges[k]))
                p8, p24, p48, hours = rows[min(k + 1, 6)]
                self.assertEqual(of(10 * edges[k] + 1, slide, 5000), (p8, p24, p48, max(hours, edges[k] + 1)),
                                 (slide, edges[k], "and one unit more"))
        # over 1g the dear cells where they promise less within 48h, else the depth's; exactly 1g is not dear
        self.assertEqual(of(90, True, 10001), (0.20, 0.34, 0.57, 41))
        self.assertEqual(of(240, True, 10001), (0.20, 0.34, 0.57, 41))
        self.assertEqual(of(10, False, 10001), (0.48, 0.62, 0.81, 11))
        self.assertEqual(of(90, False, 10001), (0.44, 0.70, 0.81, 11), "no less: the depth's")
        self.assertEqual(of(240, False, 10001), (0.17, 0.50, 0.69, 24))
        self.assertEqual(of(90, True, 10000), (0.30, 0.55, 0.78, 20))
        # the signals' slide: under 95% of usual the day before, or not known
        self.assertEqual([fa.flip_slid({"med24": m}, 10000) for m in (9499, 9500, None)], [True, False, True])
        self.assertTrue(fa.flip_slid({}, 10000))


def enc36(n):
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"
    out = ""
    while True:
        n, d = divmod(n, 36)
        out = digits[d] + out
        if n == 0:
            return out


T0 = 1795000000   # 2026-11-18 11:06 UTC, after the deposit floor's cut
HOUR = 3600


def record(t, **over):
    """one hourly deep record of an item: 20 listed at 10s, one unit bought in the hour (24 buyers a day)"""
    r = {"t": t, "min": 1000, "qty": 20, "n": 20, "q5": 10, "q20": 15, "median": 1000, "gap": 60, "sold": 1,
         "soldLow": 1, "new": 0}
    r.update(over)
    return r


def series(recs):
    return fa.FlipSeries("123", recs, [], False, lambda units, price, t=None: None)


class FlipBacktestTest(unittest.TestCase):
    def test_deposit_floor_by_the_listing_time(self):
        # FRV-272: a commodity listing paid at least 1s before 2026-11-18 06:11 CET (trade/Cost.lua FLOOR_UNTIL), 1c
        # since; 5 units at 3c each are 15c
        per_unit = fa._flip_deposit({2: {1: 3, 2: 0}}, True)
        cut = fa.FLIP_FLOOR_UNTIL
        self.assertEqual(cut, 1794978660)
        self.assertEqual(per_unit(5, 999, cut - 60), 100 / 5)
        self.assertEqual(per_unit(5, 999, cut), 15 / 5)
        self.assertEqual(per_unit(5, 999), 15 / 5)   # a listing now
        self.assertEqual(per_unit(50, 999, cut - 60), 150 / 50)   # over the floor: the rate
        # what the calculator said for one unit stays the least either side; an item pays its own rate per unit
        self.assertEqual(fa._flip_deposit({2: {1: 3, 2: 20}}, True)(5, 999, cut + 60), 20 / 5)
        self.assertEqual(fa._flip_deposit({2: {1: 3, 2: 0}}, False)(5, 999, cut - 60), 3)
        # a rate under 1c a unit (the calculator's 1c for 1,000 units) is a rate too: 50 units pay the least, 1c since
        # the cut and 1s before it (not 7% of the price, the rule's guess for an unknown deposit)
        cheap = fa._flip_deposit({2: {1: 0.001, 2: 1}}, True)
        self.assertEqual(cheap(50, 999, cut + 60), 1 / 50)
        self.assertEqual(cheap(50, 999, cut - 60), 100 / 50)
        self.assertIsNone(fa._flip_deposit({2: {2: 1}}, True)(50, 999))   # no rate measured: unknown
        # the signals of a record hand the rule a deposit at that record's time
        recs = [record(cut - 30 * HOUR + k * HOUR) for k in range(60)]
        s = fa.FlipSeries("123", recs, [], True, per_unit)
        before, after = s.idx(cut - 60), s.idx(cut + 2 * HOUR)
        self.assertLess(s.T[before], cut)
        self.assertGreaterEqual(s.T[after], cut)
        self.assertEqual(s.signals(before)["deposit"](5, 999), 100 / 5)
        self.assertEqual(s.signals(after)["deposit"](5, 999), 15 / 5)
        # a Dip found before the cut (its rule's deposit 20c a unit) and listed after it pays its listing's 3c: 5 units
        # at 9s 99c that nothing buys (the robust price 10s keeps the price), three 8h listings each lose the deposit,
        # what is left counts at half its price
        quiet = fa.FlipSeries("123", [record(cut - 30 * HOUR + k * HOUR, sold=0, soldLow=0) for k in range(70)], [],
                              True, per_unit)
        out = fa._flip_follow(quiet, {"units": 5, "cost": 1000, "dep": 20.0}, cut + HOUR, 999)
        listed = -1000 - 3 * 5 * 3 + 5 * 0.5 * 999 * (1 - fa.AH_CUT)
        self.assertAlmostEqual(out["g_strict"], listed)
        self.assertAlmostEqual(out["g_new"], listed)

    def test_one_flip_per_item_per_8h(self):
        # FRV-281: the same Underpriced flip on ladders 1 hour apart counts once, and again on a ladder 9 hours later
        s = series([record(T0 + k * HOUR) for k in range(120)])
        fps = "1:1:%s,1:a:%s" % (enc36(500), enc36(10000))   # 1 unit at 5s, 10 at 10s
        moments = [{"t": T0 + h * HOUR, "fp": {"123": fps}} for h in (96, 97, 105)]
        once = fa.flip_rule([(500, 1), (1000, 10)], dict(s.signals(s.idx(moments[0]["t"] + 60)), floor=100))[0]
        self.assertEqual((once["kind"], once["units"], once["sell"]), ("under", 1, 999))
        rows = fa._flip_rows({"123": s}, moments)
        self.assertEqual([r["t"] for r in rows], [T0 + 96 * HOUR, T0 + 105 * HOUR])
        self.assertTrue(all(r.get("after") for r in rows), "followed: 9h of records after each")
        # the newest ladder's table runs the rule with no item busy
        self.assertEqual(len(fa._flip_rows({"123": s}, moments, follow=False)), 3)

    def test_second_strict_count_relists_under_new_listings(self):
        # 2 units listed at 9s 99c that nothing buys; the real timeline still shows the 5s level the flip bought, and
        # one new listing at 8s comes 10h later: the robust count relists at 4s 99c, the second one at 7s 99c
        t1 = T0 + 30 * HOUR
        recs = [record(T0 + k * HOUR, sold=0, soldLow=0) for k in range(31)]
        recs += [record(t1 + k * HOUR, min=500, qty=5, q5=5, sold=0, soldLow=0,
                        **({"new": 1, "newMin": 800} if k == 10 else {})) for k in range(1, 31)]
        s = series(recs)
        cut = 1 - fa.AH_CUT
        strict = s.follow(t1, 2, 999, 1000, 0)["g_strict"]
        self.assertAlmostEqual(strict, -1000 + 2 * 0.5 * 499 * cut)
        self.assertAlmostEqual(s.strict_new(t1, 2, 999, 1000, 0), -1000 + 2 * 0.5 * 799 * cut)
        # with no new listing under the price it stays at the list price
        quiet = series([dict(r, new=0, newMin=None) for r in recs])
        self.assertAlmostEqual(quiet.strict_new(t1, 2, 999, 1000, 0), -1000 + 2 * 0.5 * 999 * cut)
        # fewer than 24.5h of records after the listing: no strict count
        self.assertIsNone(s.strict_new(T0 + 50 * HOUR, 2, 999, 1000, 0))


def night_series(end=80):
    """FRV-355: hourly records with one buyer an hour, a night without scans from hour 30 to 42 (one record after it,
    gap 12h: the diff counts no sale over such an interval), then hourly records again to hour `end`"""
    recs = [record(T0 + k * HOUR) for k in range(31)]
    recs.append(record(T0 + 42 * HOUR, gap=12 * 60, sold=0, soldLow=0))
    recs += [record(T0 + k * HOUR) for k in range(43, end + 1)]
    return series(recs)


class CoveredHoursTest(unittest.TestCase):
    """FRV-355 (measured in FRV-342): a listing's clock runs only inside record intervals of at most 8h"""

    def test_a_listing_before_a_night_finds_the_buyers_after_it(self):
        s = night_series()
        t1 = T0 + 26 * HOUR
        # 4 covered hours before the night, none in it, 4 after it: 8 buyers, and the listing ends 4h after the night
        sold, t_end, ran = s.listing(t1, 100, 999)
        self.assertAlmostEqual(sold, 8)
        self.assertEqual((t_end, ran), (T0 + 46 * HOUR, 8))
        # by the clock (the count until 1.100) the 8h end in the night: 4 buyers
        self.assertAlmostEqual(s.simulate(t1, 100, 999, covered=False), 4)
        # a listing made at the night's start runs in the 8 covered hours after it
        self.assertEqual(s.listing(T0 + 30 * HOUR, 100, 999)[:2], (8, T0 + 50 * HOUR))
        # the 24h after t1: 12h of them in the night
        self.assertEqual(s.uncovered(t1, 24), (12, 24))
        self.assertEqual(s.next_covered(T0 + 35 * HOUR), T0 + 42 * HOUR)
        # 10 units, a 10c deposit: the first listing sells 8, the second at 9s 99c the last 2; by the clock the first
        # sells 4, the second (in the night) none, the third the last 6, losing the deposit of 6 units twice
        cut = 1 - fa.AH_CUT
        out = s.follow(t1, 10, 999, 5000, 10)
        self.assertAlmostEqual(out["g_strict"], 10 * 999 * cut - 5000 - 2 * 10)
        self.assertAlmostEqual(out["g_clock"], 10 * 999 * cut - 5000 - 6 * 10 - 6 * 10)
        self.assertAlmostEqual(s.strict_new(t1, 10, 999, 5000, 10), 10 * 999 * cut - 5000 - 2 * 10)
        # the simulator's own count: the 8 of the first listing at 9s 99c, the 2 left at the robust price where it ended
        self.assertAlmostEqual(out["sold"], 8)
        self.assertAlmostEqual(out["g_sim"], 10 * 999 * cut - 5000 - 2 * 10)

    def test_a_row_whose_records_end_before_its_listings_is_left_out(self):
        # the records end 30h after the listing, 18 covered hours of them: no strict count on covered hours, though
        # it sells out in two hours; the clock's count (24.5h of records) has one
        s = night_series(end=50)
        t1 = T0 + 20 * HOUR
        self.assertEqual(s.covered_hours(t1, 24), 18)
        out = s.follow(t1, 2, 999, 1000, 10)
        self.assertIsNone(out["g_strict"])
        self.assertIsNone(s.strict_new(t1, 2, 999, 1000, 10))
        self.assertIsNotNone(out["g_clock"])
        # the strategies table counts it beside the strict rows: 1 row, 0 of them with the strict count, 1 left out
        row = {"kind": "under", "units": 2, "cost": 1000, "expected": 100, "chance": 0.8,
               "after": dict(out, g_new=None, norec=s.uncovered(t1, 24))}
        cells = fa._flip_cell([row], 1)
        self.assertEqual(cells[fa.FLIP_CELL_HEAD.index("strict: gold, gain") + 2], "-")
        kept = dict(row, after=dict(row["after"], g_strict=500.0, g_clock=-200.0))
        cells = fa._flip_cell([kept, row], 1)
        head = fa.FLIP_CELL_HEAD
        self.assertTrue(cells[head.index("strict: gold, gain") + 2].endswith("1 rows, 1 left out"))
        self.assertTrue(cells[head.index("by the clock (lower bound)") + 2].startswith("-2s"))
        self.assertEqual(cells[head.index("no records") + 2], "50%")   # of each row's 24h, 12 in the night

    def test_a_series_without_long_intervals_counts_as_before(self):
        # hourly records, prices and buyers moving, new listings under the list price now and then: the covered count
        # is the count by the clock, the listing the clock's listing
        recs = []
        for k in range(90):
            p = 1000 - 20 * (k % 7)
            recs.append(record(T0 + k * HOUR, min=p, median=p, sold=k % 3, soldLow=k % 3,
                               **({"new": 2, "newMin": p - 30} if k % 5 == 0 else {})))
        s = series(recs)
        for start, n, z in ((20, 5, 999), (31, 12, 985), (44, 30, 1010), (60, 3, 960)):
            t1 = T0 + start * HOUR + 600
            self.assertAlmostEqual(s.listing(t1, n, z)[0], s.simulate(t1, n, z, covered=False))
            self.assertEqual(s.listing(t1, n, z, covered=False)[1], t1 + 8 * HOUR)
            out = s.follow(t1, n, z, 4000, 15)
            self.assertIsNotNone(out["g_strict"])
            self.assertAlmostEqual(out["g_strict"], out["g_clock"])
            self.assertEqual(s.uncovered(t1, 24), (0, 24))


class UsualDaysTest(unittest.TestCase):
    """FRV-487: the flip signals' price of the days before today (u7d) reads the 7 days before today, as FM.FlipSignals
    does (8 until 1.139); the days of tests/foreverfreemarket/flips_test.lua's case, one record a day at this time of day"""

    NOW = T0 + 10 * 86400

    def u7d(self, prices):
        """prices: days ago -> the day's record's cheapest (its robust price); the signals of a record now"""
        recs = [record(self.NOW - ago * 86400, min=p, median=p) for ago, p in sorted(prices.items(), reverse=True)]
        recs.append(record(self.NOW, min=500, median=500))   # today's: never counted
        return series(recs).signals(len(recs) - 1)["u7d"]

    def test_the_8th_day_back_is_left_out(self):
        # 8 days ago 3s, 7 to 4 days ago 1s, 3 to 1 days ago 3s: the 7 days give 1s (with the 8th day: 2s)
        self.assertEqual(self.u7d({8: 300, 7: 100, 6: 100, 5: 100, 4: 100, 3: 300, 2: 300, 1: 300}), 100)
        # 8, 2 and 1 days ago: 2 days in the window, none (the 8 days had 3)
        self.assertIsNone(self.u7d({8: 100, 2: 100, 1: 100}))

    def test_a_day_keeps_its_price_while_its_scans_are_folded(self):
        # FRV-886, the case of tests/foreverfreemarket/flips_test.lua: three days ago 1s, then yours at 50c under others' 3s
        old = self.NOW - 3 * 86400
        noon = [dict(record(old + k * 600, min=100, median=100), kind="r") for k in range(4)]
        noon += [dict(record(old + (4 + k) * 600, min=50, median=300, ownMin=50, minOther=300), kind="r") for k in range(4)]
        rest = [record(self.NOW - 2 * 86400, min=500, median=500), record(self.NOW - 86400, min=100, median=100),
                record(self.NOW, min=700, median=700)]
        for folded in range(len(noon) + 1):
            gone, left = noon[:folded], noon[folded:]
            others = [r.get("minOther") or r["min"] for r in gone]
            rolls = [{"day": int((old - fa.EPOCH) // 86400), "nMin": folded, "sumMin": sum(r["min"] for r in gone),
                      "nOth": folded, "sumOth": sum(others)}] if gone else []
            s = fa.FlipSeries("123", left + rest, fa.whole_rolls(rolls, left), False, lambda units, price, t=None: None)
            self.assertEqual(s.signals(len(s.T) - 1)["u7d"], 200, folded)


class FlipGuardsTest(unittest.TestCase):
    """FRV-310, FRV-311: the gates of a dear item's Dip in the tool's own parts (the rule's cases are in the shared
    file), and the variants of a commodity's shallow Dip (FRV-319) that `flips` measures"""

    LADDER = [(65000, 3), (66000, 12), (100000, 20)]   # 65% of 10g; 15 units under the target: no Buy-out

    def item(self, day, newest):
        """an item at 10g for 4 days, 30 listed, its last 24 hourly records at `day` and the newest one at `newest`"""
        recs = [record(T0 + k * HOUR, min=100000, median=100000, qty=30) for k in range(96)]
        recs += [record(T0 + (96 + k) * HOUR, min=day, median=day, qty=30) for k in range(23)]
        recs.append(record(T0 + 119 * HOUR, min=newest, median=newest, qty=30))
        s = series(recs)
        return dict(s.signals(len(recs) - 1), floor=100)

    def test_slide_guard_reads_the_day_before_the_newest_record(self):
        # the last day at 9g, the newest record the dip itself: the 23 records before it tell the slide (90% of usual)
        st = self.item(90000, 65000)
        self.assertEqual((st["u72"], st["u7d"], st["med24"], st["fresh"]), (100000, 100000, 90000, True))
        self.assertEqual(fa.flip_rule(self.LADDER, st)[:2], (None, "under usual for a day: a slide, not a dip"))
        # the day at 10g and only the newest record down: the dip does not count as its own slide
        st = self.item(100000, 65000)
        self.assertEqual(st["med24"], 100000)
        row = fa.flip_rule(self.LADDER, st)[0]
        self.assertEqual((row["kind"], row["units"], row["sell"]), ("dip", 4, 95000))
        # a single record has no day before it: no guard, FM.FlipSignals says the same (nil)
        one = series([record(T0)])
        self.assertIsNone(one.signals(0)["med24"])

    def test_shallow_dip_variants(self):
        # the guards table's variants of a commodity's shallow Dip (FRV-319; the rule's cases are in the shared file):
        # a commodity at 82% of its 2g, 300 buyers a day, one batch of 6 at 1g 64s is 9g 84s; clean, but its second batch
        # would take its Expected under that of the one (FRV-1235)
        st = {"commodity": True, "u72": 20000, "buyers": 300, "listed72": 150, "swing": 0.3, "fresh": True,
              "med24": 20000}
        ladder = [(16400, 10), (16600, 40), (20000, 100)]
        # the rule takes a lot up to 10g (FRV-376); the lot up to 5g (the rule until 1.135) refuses it, naming its gold
        row = fa.flip_rule(ladder, dict(st))[0]
        self.assertEqual((row["kind"], row["units"], row["cost"], row["shallow"], row["single"]),
                         ("dip", 6, 98400, True, "expected"))
        # one batch of every Dip (the rule until FRV-853)
        row = fa.flip_rule(ladder, dict(st), c=dict(fa.FLIP, DIP_BATCHES=1))[0]
        self.assertEqual((row["kind"], row["units"], row["cost"], row["shallow"]), ("dip", 6, 98400, True))
        self.assertEqual(fa.flip_rule(ladder, dict(st), c=dict(fa.FLIP, SHALLOW_COST=50000))[:2],
                         (None, "a shallow dip: a buy over 5g"))
        # a lot of any gold
        row = fa.flip_rule(ladder, dict(st), c=dict(fa.FLIP, SHALLOW_COST=None))[0]
        self.assertEqual((row["kind"], row["units"], row["cost"], row["shallow"]), ("dip", 6, 98400, True))
        # its units up to 82% of usual (the rule until 1.264, FRV-1284)
        few = [(16400, 3), (16600, 47), (20000, 100)]
        self.assertEqual(fa.flip_rule(few, dict(st))[0]["units"], 6)
        row = fa.flip_rule(few, dict(st), c=dict(fa.FLIP, SHALLOW_BUY=0.82))[0]
        self.assertEqual((row["kind"], row["units"], row["cost"]), ("dip", 3, 49200))
        # the swing gate per kind (FRV-1285): none for a commodity, 0.6 of an item in a variant (the rule until 1.264)
        swung = dict(st, swing=0.9)
        self.assertEqual(fa.flip_rule(ladder, dict(swung))[0]["kind"], "dip")
        self.assertEqual(fa.flip_rule(ladder, dict(swung), c=dict(fa.FLIP, SWING={False: 0.6, True: 0.6}))[:2],
                         (None, "the price swings too much for a usual price"))
        # an item's gates (FRV-1286, FRV-1288): its Buy-out, a thin market's and its Dip from 7 buyers, each as until 1.267
        swings = (None, "the price swings too much for a usual price")
        item = {"commodity": False, "u72": 10000, "buyers": 30, "listed72": 10, "swing": 0.7, "fresh": True,
                "med24": 10000, "conf": 0.80}
        self.assertEqual(fa.flip_rule([(7000, 10)], dict(item))[0]["kind"], "buyout")
        self.assertEqual(fa.flip_rule([(7000, 10)], dict(item), c=dict(fa.FLIP, BUYOUT_SWING=0.6))[:2], swings)
        # a Dip's swing wider than the Buy-out's (the sweep of SWING): the Buy-out's gate refuses no Dip
        wide = dict(item, swing=0.9, listed72=40)
        wider = dict(fa.FLIP, SWING={False: 1.0, True: None})
        for market in ([(7000, 20), (10000, 20)], [(7000, 10)]):   # the second is a Buy-out at a swing under 0.8
            for strategies in (("under", "buyout", "dip"), ("dip",)):
                self.assertEqual(fa.flip_rule(market, dict(wide), c=wider, strategies=strategies)[0]["kind"], "dip")
                self.assertEqual(fa.flip_rule(market, dict(wide), strategies=strategies)[:2], swings)
        thin = dict(item, buyers=5, listed72=2)
        for swing in (0.7, None):
            self.assertEqual(fa.flip_rule([(3000, 1)], dict(thin, swing=swing))[0]["thin"], True)
            self.assertEqual(fa.flip_rule([(3000, 1)], dict(thin, swing=swing), c=dict(fa.FLIP, THIN_SWING=0.6))[:2],
                             swings)
        slow = dict(item, buyers=8, listed72=8, swing=0.3)
        dip = [(7000, 3), (10000, 5)]
        self.assertEqual(fa.flip_rule(dip, dict(slow))[0]["kind"], "dip")
        self.assertEqual(fa.flip_rule(dip, dict(slow), strategies=("dip",))[0]["kind"], "dip", "on the hourly records")
        self.assertEqual(fa.flip_rule(dip, dict(slow), c=dict(fa.FLIP, DIP_BUYERS=10))[:2],
                         (None, "a thin market: no unit at 40% of the usual price or under"))
        # the slide guard the shallow Dip had until 1.135 (SHALLOW_SLIDE, the port's alone): after a day at 94% of
        # usual, and without a price of the day before, the rule's row stays, the variant refuses it
        slid = dict(st, med24=18800)
        self.assertEqual(fa.flip_rule(ladder, dict(slid))[0]["kind"], "dip")
        guard = dict(fa.FLIP, SHALLOW_SLIDE=fa.FLIP["SLIDE"])
        self.assertEqual(fa.flip_rule(ladder, dict(slid), c=guard)[:2],
                         (None, "under usual for a day: a slide, not a dip"))
        blind = dict(st)
        del blind["med24"]
        self.assertEqual(fa.flip_rule(ladder, dict(blind))[0]["kind"], "dip")
        self.assertEqual(fa.flip_rule(ladder, dict(blind), c=guard)[:2],
                         (None, "a shallow dip: no price of the day before"))
        self.assertEqual(fa.flip_rule(ladder, dict(st), c=guard)[0]["kind"], "dip", "the day at usual: no slide")
        # without the shallow Dip (the line at the dip line: the rule until 1.91) it is no dip
        self.assertEqual(fa.flip_rule(ladder, dict(st), c=dict(fa.FLIP, SHALLOW=fa.FLIP["DIP"]))[:2],
                         (None, "no cheap units under a wall"))
        # bought with the margin: units over 75.2% of usual (95% x 0.95 / 1.20) are no buy
        self.assertAlmostEqual(fa.FLIP_MARGIN_BUY, 0.752083, places=6)
        margin = dict(fa.FLIP, SHALLOW_BUY=fa.FLIP_MARGIN_BUY)
        self.assertEqual(fa.flip_rule(ladder, dict(st), c=margin)[:2],
                         (None, "a shallow dip: no unit at 84% of the usual price or under"))
        # a dip under the rule's own line is the rule's Dip either way, with the margin's units
        deep = [(14000, 60), (20000, 100)]
        plain = fa.flip_rule(deep, dict(st))[0]
        none = fa.flip_rule(deep, dict(st), c=dict(fa.FLIP, SHALLOW=fa.FLIP["DIP"]))[0]
        self.assertEqual((plain["kind"], plain["units"], plain["cost"], plain["shallow"]), ("dip", 12, 168000, None))
        self.assertEqual((none["units"], none["cost"], none["shallow"]), (12, 168000, None))
        # the hourly records run the Dip alone: a shallow one too; without the Dip there is none
        st1 = dict(st, u72=10000, med24=10000)
        cheap = [(8200, 10), (8300, 40), (10000, 100)]
        self.assertEqual(fa.flip_rule(cheap, dict(st1), strategies=("dip",))[0]["shallow"], True)
        self.assertEqual(fa.flip_rule(cheap, dict(st1), strategies=("under", "buyout"))[:2],
                         (None, "no cheap units under a wall"))

    def test_sweeps_hold_the_rule(self):
        # each constant is measured at the rule's own value too, the pairs of FLIP_PER_KIND as an item's and a commodity's
        for name, _, values, _ in fa.SWEEPS:
            rule = fa.FLIP[name]
            self.assertIn((rule[False], rule[True]) if name in fa.FLIP_PER_KIND else rule, values, name)
        self.assertEqual(fa._sweep_value((0.6, None), "SWING"), "0.6/off")

    def test_halves_and_bootstrap(self):
        def row(key, t, cost, gold):
            return {"key": key, "t": t, "cost": cost, "after": {"g_strict": gold}}
        rows = [row("a", 10, 100, 10), row("a", 20, 100, 10), row("b", 30, 100, -10), row("c", 40, 100, None),
                {"key": "d", "t": 50, "cost": 100}]
        # the split: the median time of the rows with a strict count; of the hourly Dips where the ladders have none
        self.assertEqual(fa._flip_split(rows, []), 20)
        self.assertEqual(fa._flip_split([], rows[:2]), 15)
        self.assertIsNone(fa._flip_split([rows[3]], []))
        # the bootstrap draws items: a (+20 on 200) and b (-10 on 100); both a: +10%, a and b: +3%, both b: -10%
        share, lo, hi = fa._flip_boot(rows, draws=2000)
        self.assertAlmostEqual(share, 0.75, delta=0.03)
        self.assertAlmostEqual(lo, -0.10)
        self.assertAlmostEqual(hi, 0.10)
        self.assertEqual(fa._flip_boot(rows, draws=2000), (share, lo, hi), "the same seed: the same draws")
        self.assertIsNone(fa._flip_boot(rows[3:]))
        # a table line: rows with a strict count, gold in, strict gold, the halves (rows), the draws
        cells = fa._flip_guard_cells(rows, 20)
        self.assertEqual(cells[:4], [3, "3s 00c", "10c (+3%)", "+10% (2) / -10% (1)"])
        self.assertEqual(fa._flip_guard_cells(rows[3:], 20)[0], 0)


class DipCellsTest(unittest.TestCase):
    """FRV-855: the section "Commodity Dips by depth and slide" of `flips`"""

    # a commodity at 10s with 240 buyers a day (10 units are an hour of buyers), 200 listed
    PRICE, DOWN = 1000, 700

    def recs(self, hours, dip=(), **at):
        """hourly records from T0 on; at the hours of `dip` the price is DOWN; at: {"h100": fields} of single records"""
        out = []
        for h in range(hours):
            p = self.DOWN if h in dip else self.PRICE
            out.append(record(T0 + h * HOUR, min=p, median=p, qty=200, n=5, q5=100, q20=150, sold=10, soldLow=10))
            out[-1].update(at.get("h%d" % h, {}))
        return out

    def commodity(self, *args, **kw):
        return fa.FlipSeries("9", self.recs(*args, **kw), [], True, lambda units, price, t=None: 0)

    def row(self, hour, **over):
        r = {"key": "9", "t": T0 + hour * HOUR, "U": self.PRICE, "sell": 950, "kind": "dip"}
        r.update(over)
        return r

    def test_the_wait_and_the_chances(self):
        # back at hour 103 of a Dip found at 100; 7 units under the target listed in its second hour, 5 over it in the third
        new = {"h102": {"new": 7, "newMin": 600, "newLadder": [(600, 7)]},
               "h103": {"new": 5, "newMin": 990, "newLadder": [(990, 5)]}}
        back = fa._dip_wait(self.commodity(200, range(100, 103), **new), self.row(100))
        self.assertEqual(back, {"back": True, "hours": 3.0, "follow": 3.0, "inflow": 7})
        # never back: followed to the 48 hours, a price that comes back in the 49th does not count
        never = fa._dip_wait(self.commodity(200, range(100, 149)), self.row(100))
        self.assertEqual((never["back"], never["hours"], never["follow"]), (False, None, 48))
        self.assertTrue(fa._dip_wait(self.commodity(200, range(100, 148)), self.row(100))["back"], "in the 48th it does")
        # the records end 10 hours on
        ends = fa._dip_wait(self.commodity(111, range(100, 111)), self.row(100))
        self.assertEqual((ends["back"], ends["follow"]), (False, 10.0))
        # Kaplan-Meier: 1 of 3 back at 3h; the one whose records end counts until 10h; the one back at 20h is then 1 of 2
        late = {"back": True, "hours": 20.0, "follow": 20.0}
        rows = [{"waited": w} for w in (back, never, ends)]
        self.assertEqual(fa._dip_back(rows), ["33%", "33%", "33%", "over 48h"])
        self.assertEqual(fa._dip_back(rows + [{"waited": late}]), ["25%", "62%", "62%", "20h"])
        self.assertEqual(fa._dip_back([]), ["-"] * 4)

    def test_the_band_and_the_slide_at_the_edges(self):
        edges = (2, 4, 6, 8, 12, 16, 24)
        self.assertEqual([fa._dip_band(h) for h in edges], list(range(7)))
        self.assertEqual([fa._dip_band(h + 0.01) for h in edges], [1, 2, 3, 4, 5, 6, 6])
        self.assertEqual(fa._dip_band(0), 0)
        # the band is the one of the rule's own cell, and a Dip stands in the line of its slide; a usual price of
        # exactly 1g is not dear
        rows = [{"key": "9", "band": fa._dip_band(h), "slid": slid, "U": U}
                for h, slid, U in ((2, False, 10000), (2.01, False, 10001), (24, True, 10001))]
        cells = {name: (rs, w) for name, rs, w in fa._dip_cells(rows)}
        for name, want, args in (("no slide, up to 2h", rows[:1], (20, False)), ("no slide, 2 to 4h", rows[1:2], (40, False)),
                                 ("after a slide, 16 to 24h", rows[2:], (240, True))):
            self.assertEqual(cells[name][0], want, name)
            self.assertIs(cells[name][1], fa.flip_wait(True, args[0], 240, args[1])[0], name)
        self.assertEqual(cells["no slide, all"], (rows[:2], None))
        self.assertEqual(cells["usual over 1g 00s 00c, no slide"], (rows[1:2], fa.FLIP["WAIT"][True]["dear"]["steady"]))
        self.assertEqual(cells["usual over 1g 00s 00c, after a slide"][0], rows[2:])
        self.assertEqual(sum(len(rs) for rs, w in cells.values()), 3 + 3 + 2, "each once in a band, once in all")

    def test_the_step_of_a_second_batch(self):
        def dip(*sizes):
            return {"t": 1, "sizes": {k: dict(zip(("units", "cost", "g_strict", "g_new"), size))
                                      for k, size in zip(fa.DIP_STEPS, sizes)}}
        rows = [dip((4, 400, 40, 30), (8, 900, 100, 50), (9, 1000, 90, None), (9, 1000, 90, None)),
                dip((4, 400, 20, 10), (8, 800, 5, 5), (8, 800, 5, 5), (8, 800, 5, 5)),    # the second loses, no third
                dip((3, 300, 10, 10), (3, 300, 10, 10), (3, 300, 10, 10), (3, 300, 10, 10)),   # one batch is all there is
                dip((4, 400, None, None), (8, 800, None, None), (8, 800, None, None), (8, 800, None, None)),   # not counted
                {"t": 1, "sizes": {}}]   # not followed
        # Dips, the step's gold in, its strict gold, with a gain, the second strict count and its gold in
        self.assertEqual(fa._dip_step(rows, 1), (3, 1100, 70, 3, 50, 1100))
        self.assertEqual(fa._dip_step(rows, 2), (2, 900, 45, 1, 15, 900))
        self.assertEqual(fa._dip_step(rows, 3), (1, 100, -10, 0, 0, 0))
        self.assertEqual(fa._dip_step(rows, 5)[0], 0, "no more units: no step")

    def test_a_ladder_in_two_copies_counts_once(self):
        recs = self.recs(170, range(100, 104))
        fps = ",".join("1:%s:%s" % (enc36(q), enc36(q * p)) for q, p in ((3, 700), (30, 710), (20, 900), (147, 1000)))

        class Copy:   # what _flip_data reads of a Market
            def __init__(self, t):
                self.items, self.r = {"9": {}}, {"last": {"t": t, "fp": {"9": fps}}}

            def records(self, key):
                return [dict(r, kind="r") for r in recs]
        t = T0 + 100 * HOUR
        for older in ([], [Copy(t)], [Copy(t), Copy(t)]):
            series, moments = fa._flip_data(Copy(t), older)[:2]
            self.assertEqual([mo["t"] for mo in moments], [t])
            rows = fa._dip_rows(series, moments)
            self.assertEqual(len(rows), 1)
        # one batch is 4 units (6% of the buyers of 8h); 53 units under 9s 50c less those are 4.9 hours of buyers
        r = rows[0]
        self.assertEqual((r["units"], r["depth"], r["band"], r["slid"]), (4, 49, 2, False))
        self.assertEqual((r["waited"]["back"], r["waited"]["hours"]), (True, 4.0))
        # the sizes: the cheapest units up to the margin's 7s 52c
        self.assertEqual({k: (z["units"], z["cost"]) for k, z in r["sizes"].items()},
                         {1: (4, 2810), 2: (8, 5650), 3: (12, 8490), 5: (20, 14170)})
        self.assertAlmostEqual(r["sizes"][1]["g_strict"], r["after"]["g_strict"])
        # the report prints its four tables
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa._dip_report(rows, moments)
            fa._dip_report([], moments)
        for part in ("1. The cells", "2. The size", "3. The Dips of one moment", "4. The units newly listed", "No commodity Dip"):
            self.assertEqual(out.getvalue().count(part), 1, part)


if __name__ == "__main__":
    unittest.main()
