#!/usr/bin/env python3
"""The port of the flip rule (flip_rule in addons/ForeverMarket/tools/fm_analyze.py, FRV-139) against the shared cases of
tests/fixtures/flip_cases.txt, which tests/forevermarket/flips_test.lua holds FM.FlipRule (trade/Calc.lua, FRV-135) to:
both must give the same rows and reasons. Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FIXTURE = os.path.join(ROOT, "tests", "fixtures", "flip_cases.txt")
FLAGS = {"commodity", "fresh", "any"}


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverMarket", "tools", "fm_analyze.py")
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
        e, w, chance, hours, _ = fa.flip_outcome({"kind": "under", "sell": 9999}, False, 700, 2, 8000)
        late = 0.85 * 9999 * 0.95 - 700
        self.assertAlmostEqual(e, 2 * (0.75 * 9999 * 0.95 + 0.25 * late) - 8000)
        self.assertAlmostEqual(w, 2 * late - 8000)
        self.assertEqual((chance, hours), (0.75, 0))
        # FRV-279: a buy over one batch: the units beyond it at half the list price, less their deposit
        e, w, chance, hours, _ = fa.flip_outcome({"kind": "buyout", "sell": 9999, "batch": 2}, False, 700, 5, 20000)
        half = 0.5 * 9999 * 0.95 - 700
        self.assertAlmostEqual(e, 2 * (0.75 * 9999 * 0.95 + 0.25 * late) + 3 * half - 20000)
        self.assertAlmostEqual(w, 2 * late + 3 * half - 20000)
        self.assertEqual((chance, hours), (0.75, 0))
        # a Dip's cell by its depth: a commodity behind 8 to 24 hours of buyers, an item behind up to 8
        far = fa.FLIP["WAIT"][True]["far"]
        _, _, c2, h2, cell = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": far}, True, 100, 10, 50000)
        self.assertEqual((c2, h2, cell), (0.78, 11, far))
        near = fa.FLIP["WAIT"][False]["near"]
        _, _, c3, h3, _ = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": near}, False, 100, 10, 50000)
        self.assertEqual((c3, h3), (0.95, 4))
        # the rule picks the cell: 8 of others under the target are 6.4h of 30 buyers a day (near), 107 of 134 buyers
        # 19h (far)
        row, _ = fa.flip_rule([(6000, 3), (6500, 10)], {"u72": 10000, "buyers": 30, "listed72": 13, "swing": 0.3,
                                                         "fresh": True})[:2]
        self.assertEqual((row["kind"], row["depth"], row["wait"]), ("dip", 8, near))
        self.assertAlmostEqual(row["depthHours"], 6.4)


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


if __name__ == "__main__":
    unittest.main()
