#!/usr/bin/env python3
"""tools/fm_analyze.py's `rises` (FRV-785), FRV-776's analysis as a command: a line of the craft history, the joining of
the copies (records, rollups and craft scans, a newer copy first), a product's usual price and history as the AddOn
reads them, a rise with its length and what followed, the list prices between the usual price and the cheapest, what
units listed there brought (behind the units already cheaper, relisted, the rest at half or at the market), the guard's
steps of FM.JudgedPrice, the picks of the cap and of the rule, and the usual price against the days after.
Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverMarket", "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()

HOUR = 3600
CUT = 1 - fa.AH_CUT
DEPOSIT = 5
WEEK = {"DAYS": 7, "RECENT_DAYS": 3, "RECENT": 100, "OLDER": 50, "MIN_DAYS": 3, "SHARE": 0.8, "DAY_CLIP": 1.25,
        "DAY_FLOOR": 0.5, "NOW": 0.5, "CAP": 1.5, "GUARD": [(30, 1), (10, 0.7), (5, 0.4), (2, 0.2)]}
# local noon of a day, so that the hours below stay on known local days in every time zone
D0 = fa._day_index(1795000000)
NOON = next(t for t in range(1795000000 - 86400, 1795000000 + 86400, 900)
            if fa._day_index(t) == D0 and fa.time.localtime(t).tm_hour == 12)


def b36(n):
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"
    out = ""
    while True:
        n, r = divmod(n, 36)
        out = digits[r] + out
        if not n:
            return out


def record(t, price, buys=0, **over):
    """an hourly record of 20 units at one price: 5 at it, 5 at 105%, 5 at 120% (ladder's estimate), none new"""
    r = {"kind": "r", "t": t, "min": price, "qty": 20 if price else 0, "n": 20 if price else 0, "q5": 10, "q20": 15,
         "median": price, "gap": 60, "sold": buys, "soldLow": buys, "new": 0}
    r.update(over)
    return r


def craft(price_at, hours, lows=None, buys=0):
    recs = [record(NOON + h * HOUR, price_at(h), buys) for h in hours]
    s = fa.FlipSeries("1", recs, [], False, lambda units, price, t=None: DEPOSIT)
    return fa.RiseSeries(s, lows if lows is not None else {d: 1000.0 for d in range(D0 - 9, D0)})


class CopiesTest(unittest.TestCase):
    def test_a_line_of_the_craft_history(self):
        line = "%s||12:%s:%s:-5:2:%s;13:%s:%s:1:1;14:%s:::0:;15::a:b:c:d" % (
            b36(7000), b36(500), b36(1000), b36(1200), b36(80), b36(90), b36(70))
        self.assertEqual(fa.track_line(line), (7000, "", {"12": (500, 1200), "13": (80, None)}))
        self.assertIsNone(fa.track_line("nothing"))
        self.assertIsNone(fa.track_line(5))

    def test_a_newer_copy_wins_and_a_scans_own_line_beats_an_estimate(self):
        def deep(hour, price):
            f = [""] * 22
            f[0:5] = ["r" + b36(hour * 60), b36(price), "5", "5", "5"]
            f[8] = b36(60)
            return ",".join(f)

        def day(d, price):
            return "d%s,1,1,%s,%s,5,0,0,0,0" % (b36(d), b36(price), b36(price))

        def save(folder, mtime, recs, days, track):
            path = os.path.join(folder, "ForeverMarket.lua")
            quoted = ", ".join('"%s"' % line for line in track)
            with open(path, "w", encoding="utf-8") as fh:
                fh.write('ForeverMarketDB = { ["realms"] = { ["Realm"] = { ["scans"] = { "r1" }, ["items"] = { ["1"] = { '
                         '["d"] = "%s", ["r"] = "%s" }, ["9"] = { ["d"] = "%s" } }, ["track"] = { ["h"] = { %s } } } } }\n'
                         % (";".join(recs), ";".join(days), deep(1, 7), quoted))
            os.utime(path, (mtime, mtime))
            return path

        def scan(minute, flag, cost):
            return "%s|%s|1:%s:%s:1:1:%s" % (b36(minute), flag, b36(cost), b36(50), b36(60))
        with tempfile.TemporaryDirectory() as new, tempfile.TemporaryDirectory() as mid, \
                tempfile.TemporaryDirectory() as old:
            first = save(new, 3000, [deep(5, 100), deep(6, 110)], [day(3, 30)], [scan(60, "~", 10), scan(120, "", 11)])
            older = [save(old, 1000, [deep(3, 3), deep(4, 4)], [day(1, 11), day(2, 12)], [scan(60, "", 30), scan(9, "", 9)]),
                     save(mid, 2000, [deep(4, 90), deep(5, 95)], [day(2, 20), day(3, 25)],
                          [scan(60, "", 20), scan(120, "", 21)])]
            older.append(older[1])   # given twice, read once
            with open(os.path.join(new, "ForeverArtisan_Smithing.lua"), "w", encoding="utf-8") as fh:
                fh.write('ForeverArtisanSmithingDB = { ["chars"] = { ["Me"] = { ["recipes"] = { { ["itemId"] = 1, '
                         '["makes"] = 2, ["reagents"] = { { ["id"] = 2, ["n"] = 1 } } } } } } }\n')
            data = fa.RiseData(fa.Market(first), older)
            weeks = fa.WeekData(fa.Market(first), older)
        self.assertEqual((data.copies, weeks.copies), (3, 3))
        self.assertEqual(sorted(data.recs), ["1"])   # only what a recipe makes
        minimum = fa.HOLD_FIELDS.index("min")
        self.assertEqual({(t - fa.EPOCH) // HOUR: r[minimum] for t, r in data.recs["1"].items()},
                         {3: 3, 4: 90, 5: 100, 6: 110})
        self.assertEqual({d: r["sumMin"] for d, r in data.rolls["1"].items()}, {1: 11, 2: 20, 3: 30})
        self.assertEqual({minute: (flag, rows["1"][0]) for minute, (flag, rows) in data.scans.items()},
                         {9: ("", 9), 60: ("", 20), 120: ("", 11)})
        # weeks joins the same way
        self.assertEqual({d: v[0] for d, v in weeks.days["1"].items()}, {1: 11, 2: 20, 3: 30})
        self.assertEqual([p[0] for _, p in sorted(weeks.prices["1"].items())], [3, 90, 100, 110])

    def test_the_neutral_house_is_read_only_when_named(self):
        def bucket(minute):
            return '{ ["scans"] = { "r%s" }, ["items"] = {} }' % b36(minute)
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "ForeverMarket.lua")
            with open(path, "w", encoding="utf-8") as fh:   # scanned last at the neutral Auction House (FRV-896)
                fh.write('ForeverMarketDB = { ["realms"] = { ["Realm-Neutral"] = %s, ["Realm-Alliance"] = %s } }\n'
                         % (bucket(900), bucket(60)))
            keys = [fa.Market(path, realm).realm_key for realm in (None, "realm", "neutral")]
        self.assertEqual(keys, ["Realm-Alliance", "Realm-Alliance", "Realm-Neutral"])

    def test_a_day_half_folded_counts_the_scans_its_copy_still_has(self):
        def deep(t, price, scans=""):
            f = [""] * 23
            f[0:5] = ["r" + b36((t - fa.EPOCH) // 60), b36(price), "5", "5", "5"]
            f[8], f[22] = b36(60), scans
            return ",".join(f)
        day = (NOON - fa.EPOCH) // 86400
        local = fa._day_index(fa.EPOCH + day * 86400 + 43200)

        def save(folder, mtime, recs, roll):
            path = os.path.join(folder, "ForeverMarket.lua")
            with open(path, "w", encoding="utf-8") as fh:
                fh.write('ForeverMarketDB = { ["realms"] = { ["Realm"] = { ["scans"] = { "r1" }, ["items"] = { ["1"] = { '
                         '["d"] = "%s", ["r"] = "%s" } } } } }\n' % (";".join(recs), roll))
            os.utime(path, (mtime, mtime))
            return path
        with tempfile.TemporaryDirectory() as new, tempfile.TemporaryDirectory() as old:
            # the newer copy folded the day's first scan (1600), the older one has it as a record still
            first = save(new, 2000, [deep(NOON, 1000), deep(NOON + HOUR, 900, "2"), deep(NOON + 86400, 5000)],
                         "D%s,1,1,%s,%s,5,,,," % (b36(day), b36(1600), b36(1600)))
            older = [save(old, 1000, [deep(NOON - HOUR, 1600), deep(NOON, 1000)], "")]
            with open(os.path.join(new, "ForeverArtisan_Smithing.lua"), "w", encoding="utf-8") as fh:
                fh.write('ForeverArtisanSmithingDB = { ["chars"] = { ["Me"] = { ["recipes"] = { { ["itemId"] = 1, '
                         '["makes"] = 1, ["reagents"] = { { ["id"] = 2, ["n"] = 1 } } } } } } }\n')
            data = fa.RiseData(fa.Market(first), older)
        self.assertEqual(data.lows["1"], {local: (1600 + 1000 + 2 * 900) / 4})
        # without a rollup: the records, each once per scan it holds
        s = fa.FlipSeries("1", [record(NOON - 86400, 1000), record(NOON - 82800, 700, scans=2)], [], False,
                          lambda units, price, t=None: DEPOSIT)
        self.assertEqual(fa.RiseSeries(s, {}).day_average(D0 - 1), 800)

    def test_the_first_path_is_the_file_and_the_others_are_older(self):
        def run(argv):
            with mock.patch.object(fa, "Market"), mock.patch.object(fa, "cmd_rises") as cmd:
                fa.main(argv)
            args = cmd.call_args[0][1]
            return os.path.basename(args.sv), args.older
        self.assertEqual(run(["rises", "a.lua", "b.lua", "c.lua"]), ("a.lua", ["b.lua", "c.lua"]))
        self.assertEqual(run(["rises", "a.lua", "--older", "d.lua"]), ("a.lua", ["d.lua"]))
        self.assertEqual(run(["--sv", "s.lua", "rises", "a.lua"]), ("s.lua", ["a.lua"]))


class PricesTest(unittest.TestCase):
    def test_the_usual_price_as_the_addon_reads_it(self):
        lows = {D0 - 1: 1000.0, D0 - 2: 1200.0, D0 - 3: 5000.0, D0 - 4: 1100.0}
        c = craft(lambda h: 900, [0], lows)
        self.assertEqual(c.usual(NOON), 1100)   # the lower one in the middle of 4 days (FRV-781)
        rolls = [{"day": (NOON - fa.EPOCH) // 86400 - k, "avgMin": lows[D0 - k]} for k in range(1, 5)]
        self.assertEqual(fa.usual_price(c.s.recs, rolls, NOON), 1100)
        self.assertIsNone(craft(lambda h: 900, [0], {D0 - 1: 1000.0, D0 - 2: 1200.0}).usual(NOON))

    def test_a_days_own_records_come_before_its_rollup(self):
        c = craft(lambda h: {-24: 700, -23: 800, -22: 900}.get(h, 1000), [-24, -23, -22, 0])
        self.assertEqual(c.day_low(D0 - 1), 800)
        self.assertEqual(c.day_low(D0 - 2), 1000)   # no record: the rollup

    def test_the_history_weighs_and_holds_the_days(self):
        # usual 1000; yesterday 4000 counts as 1250, 5 days ago 100 as 500: (100 x (1250 + 1000 + 1000) + 50 x (1000 +
        # 500 + 1000 + 1000)) / 500 = 1000
        lows = {D0 - k: 1000.0 for k in range(1, 8)}
        lows[D0 - 1], lows[D0 - 5] = 4000.0, 100.0
        self.assertEqual(craft(lambda h: 1000, [0], lows).history(NOON, WEEK), 1000)
        del lows[D0 - 5]
        self.assertEqual(craft(lambda h: 1000, [0], lows).history(NOON, WEEK), 1056)   # (325000 + 150000) / 450
        self.assertIsNone(craft(lambda h: 1000, [0], {D0 - 1: 1000.0, D0 - 2: 1000.0}).history(NOON, WEEK))

    def test_the_guards_steps(self):
        judged = lambda now, bought, units=1: fa.judged_price(now, 1000, bought, units, WEEK)
        # half of the rise of 1000, by the units bought in 8 hours per unit judged
        self.assertEqual([judged(2000, n) for n in (0, 1, 2, 4, 5, 9, 10, 29, 30, 99)],
                         [1000, 1000, 1100, 1100, 1200, 1200, 1350, 1350, 1500, 1500])
        self.assertEqual(judged(2000, 30, 3), 1350)          # 10 a unit
        self.assertEqual(judged(9000, 99), 1500)             # the cap
        self.assertEqual(judged(900, 99), 900)               # not risen
        self.assertEqual(fa.judged_price(2000, None, 99, 1, WEEK), 2000)   # no history
        self.assertEqual(fa.halfway_price(1600, 1000, WEEK), 1300)         # halfway whoever buys
        self.assertEqual(fa.halfway_price(9000, 1000, WEEK), 1500)

    def test_the_list_prices_of_a_moment(self):
        self.assertEqual(fa.level_prices(2000, 1000), {0: 1000, 0.25: 1250, 0.5: 1500, 0.75: 1750, 0.9: 1900, 1: 2000})
        self.assertEqual(fa.level_prices(1050, 1000), {1: 1050})   # nothing in between
        self.assertEqual(fa.level_prices(700, 1000), {1: 700})


class RisesTest(unittest.TestCase):
    def test_a_rise_its_length_and_what_followed(self):
        # 1000 usual; at 1500 for 5 hours, then 1100
        c = craft(lambda h: 1500 if 2 <= h < 7 else 1100, range(100), {d: 1000.0 for d in range(D0 - 9, D0 + 9)})
        c.day_low = lambda d: 1000
        hours, above, rises = fa.price_rises(c)
        self.assertEqual((hours, above, len(rises)), (100, 5, 1))
        e = rises[0]
        self.assertEqual((e["ratio"], e["hours"], e["empty"]), (1.5, 4.0, False))
        self.assertEqual((e[8], e[24], e[72]), (1.1, 1.1, 1.1))

    def test_over_from_the_first_record_is_no_rise_and_an_empty_ah_before_it_is_one(self):
        c = craft(lambda h: 1500, range(5))
        self.assertEqual(fa.price_rises(c)[:2], (5, 5))
        self.assertEqual(fa.price_rises(c)[2], [])
        c = craft(lambda h: {0: 1000, 1: None}.get(h, 1500), range(5))
        [e] = fa.price_rises(c)[2]
        self.assertTrue(e["empty"])
        self.assertIsNone(e["hours"])   # it still stood there at the last record
        self.assertIsNone(e[8])


class SaleTest(unittest.TestCase):
    def test_behind_the_cheaper_units_then_relisted(self):
        # 10 units under 10s 60c and a buyer an hour: 8 hours sell none, the relisting at 9s 99c sells at once
        c = craft(lambda h: 1000, range(40), buys=1)
        strict, marked, sold = fa.level_sale(c.s, NOON, 1, 1060, DEPOSIT)
        self.assertAlmostEqual(strict, 999 * CUT - DEPOSIT)
        self.assertEqual((strict, sold), (marked, 1))
        # nothing under 10s: sold in the first hour, no deposit lost
        self.assertAlmostEqual(fa.level_sale(c.s, NOON, 1, 1000, DEPOSIT)[0], 1000 * CUT)

    def test_nobody_buys_half_or_the_markets_price(self):
        c = craft(lambda h: 1000, range(40))
        strict, marked, sold = fa.level_sale(c.s, NOON, 2, 1000, DEPOSIT)
        lost = DEPOSIT * (1 + 0.999 + 0.999)   # a unit's deposit three times, in step with its price
        self.assertAlmostEqual(strict, 999 * 0.5 * CUT - lost)
        self.assertAlmostEqual(marked, 999 * CUT - lost)
        self.assertEqual(sold, 0)

    def test_no_count_without_a_day_of_covered_hours(self):
        self.assertIsNone(fa.level_sale(craft(lambda h: 1000, range(24)).s, NOON, 1, 1000, DEPOSIT))
        self.assertIsNotNone(fa.level_sale(craft(lambda h: 1000, range(25)).s, NOON, 1, 1000, DEPOSIT))

    def test_a_price_between_two_levels(self):
        e = {"now": 2000, "usual": 1000, "sales": {(w, 1): (v, v + 1, 1) for w, v in (
            (0, 900), (0.25, 1000), (0.5, 1200), (0.75, 1300), (0.9, 1320), (1, 1100))}}
        self.assertEqual(fa.sale_at(e, 1500, 1, 0), 1200)
        self.assertEqual(fa.sale_at(e, 1500, 1, 1), 1201)
        self.assertAlmostEqual(fa.sale_at(e, 1375, 1, 0), 1100)   # between 25% and halfway
        self.assertAlmostEqual(fa.sale_at(e, 1950, 1, 0), 1210)   # between 90% and the cheapest
        self.assertEqual(fa.sale_at(e, 2000, 1, 0), 1100)
        self.assertAlmostEqual(fa.sale_at(e, 800, 1, 0), 720)     # under the usual price: in proportion

    def test_moments_are_four_hours_apart_with_all_their_sales(self):
        c = craft(lambda h: 1500, range(-12, 40), buys=1)
        scans = [(NOON + h * HOUR + 60, 500, 1499) for h in range(-12, 40)] + [(NOON + 90 * HOUR, 500, 1499)]
        seen = fa.craft_moments(c, scans)
        self.assertEqual(seen[0]["t"], NOON - 7 * HOUR + 60)   # the sixth price
        self.assertEqual(seen[-1]["t"], NOON + 39 * HOUR + 60)   # the last scan has no record near it
        got = fa.listed_moments(c, seen, WEEK)
        self.assertEqual([(e["t"] - got[0]["t"]) // HOUR for e in got], [0, 4, 8, 12, 16, 20])
        self.assertEqual(len(got[0]["sales"]), 18)
        self.assertEqual((got[2]["bought"], got[2]["history"]), (8, 1000))
        self.assertAlmostEqual(got[2]["buyers"], 8)


class RuleTest(unittest.TestCase):
    PROFIT = {"pct": 10, "amount": 5000, "logic": "either"}

    def moment(self, now, cost, bought=30, history=1000):
        e = {"now": now, "usual": 1000, "cost": cost, "bought": bought, "history": history,
             "sales": {(w, 1): (v * CUT, v * CUT, 1) for w, v in fa.level_prices(now, 1000).items()}}
        e["prices"] = {1: fa.rule_prices(e, 1, WEEK)}
        return e

    def test_the_cap_and_the_rule(self):
        self.assertEqual(fa.rule_prices(self.moment(2000, 1), 1, WEEK), {"cap": 1000, "rule": 1500, "half": 1500})
        self.assertEqual(fa.rule_prices(self.moment(2000, 1, bought=0), 1, WEEK), {"cap": 1000, "rule": 1000, "half": 1500})
        # up to 125% of usual the cap counts the price now, the rule only half of the rise
        self.assertEqual(fa.rule_prices(self.moment(1200, 1), 1, WEEK), {"cap": 1200, "rule": 1100, "half": 1100})

    def test_who_picks_what(self):
        new = self.moment(2000, 900)       # 50c earned at usual, under 10%; 5s 25c at 15s
        same = self.moment(2000, 500)
        dropped = self.moment(1200, 940, history=900)   # 9s 50c after the cut at usual, 8s 55c at the history: a loss
        loss = self.moment(2000, 960)      # no profit at the usual price
        cap, rule = fa.rise_picks([new, same, dropped, loss], 1, self.PROFIT)
        self.assertEqual([e["cost"] for e in rule], [900, 500])
        self.assertEqual([e["cost"] for e in cap], [500, 940])
        k, strict, marked, back, lose = fa._pick_stats([same], "rule", 1)
        self.assertEqual((k, lose), (1, 0))
        self.assertAlmostEqual(strict, 1500 * CUT - 500)
        self.assertAlmostEqual(back, (1500 * CUT - 500) / 500)


class UsualFitTest(unittest.TestCase):
    def test_one_row_a_day_against_the_median_after_it(self):
        lows = {D0 - 1: 1000.0, D0 - 2: 1200.0, D0 - 3: 5000.0, D0 - 4: 1500.0}
        c = craft(lambda h: 1000, range(-3, 80), lows)
        moments = [{"t": NOON + h * HOUR, "i": h + 3, "usual": 1200} for h in (0, 1)]
        self.assertEqual(fa.usual_fit(c, moments), [(4, 1.2, 1.5)])   # the lower and the upper middle day
        # 4 days ago the day's records have a median of 15s, its rollup says 30s: the game keeps only the rollup
        c = craft(lambda h: 1500 if h < -90 else 1000, list(range(-98, -92)) + list(range(80)),
                  {D0 - 1: 1000.0, D0 - 2: 1200.0, D0 - 4: 3000.0})
        self.assertEqual(c.usual_days(NOON), [1000, 1200, 1500])
        self.assertEqual(fa.usual_fit(c, [{"t": NOON, "i": 6, "usual": 1200}]), [(3, 1.2, 1.2)])
        self.assertEqual(c.usual_days(NOON, fa.RISE_KEPT), [1000, 1200, 3000])
        self.assertEqual(fa.usual_fit(c, [{"t": NOON + 20 * HOUR, "i": 23, "usual": 1200}]), [])   # 60h of records left


if __name__ == "__main__":
    unittest.main()
