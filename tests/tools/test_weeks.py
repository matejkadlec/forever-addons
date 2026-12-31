#!/usr/bin/env python3
"""tools/fm_analyze.py's `weeks` (FRV-753), FRV-724's analysis as a command: the constants of FM.WEEK read from
trade/Week.lua, the weighted week of a recipe (its weights, a missing day, too few days), the cheapest source of a
material, the two verdicts of a recipe-day and what it earned, a fall that counts and those that do not, and your pace.
Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addons", "ForeverFreeMarket")


def load_tool():
    spec = importlib.util.spec_from_file_location("fm_analyze", os.path.join(ADDON, "tools", "fm_analyze.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()

HOUR = 3600
G = 10000   # a gold in copper
WEEK = {"DAYS": 7, "RECENT_DAYS": 3, "RECENT": 100, "OLDER": 50, "MIN_DAYS": 3, "SHARE": 0.8, "PAID_MIN": 5, "PAID_ODD": 1.3, "PAID_OUT": 0.4}
CASES = os.path.join(ROOT, "tests", "fixtures", "week_paid_cases.txt")


class ConstantsTest(unittest.TestCase):
    def test_read_from_the_addon(self):
        week = fa.week_constants(ADDON)
        self.assertIsNotNone(week)
        for name in fa.WEEK_CONSTANTS:
            self.assertGreater(week[name], 0, name)
        # the guard's steps, the most buyers first, as FM.JudgedPrice walks them
        self.assertEqual(week["GUARD"], sorted(week["GUARD"], reverse=True))
        self.assertGreater(len(week["GUARD"]), 1)

    def test_comments_hold_no_constants_and_a_missing_one_reads_as_none(self):
        text = ("FM.WEEK = {\n    DAYS = 7, -- RECENT = 9\n    RECENT_DAYS = 3,\n    RECENT = 100,\n    OLDER = 50,\n"
                "    MIN_DAYS = 3,\n    SHARE = 0.8,\n    DAY_CLIP = 1.25,\n    DAY_FLOOR = 0.5,\n    NOW = 0.5,\n"
                "    CAP = 1.5,\n    PAID_MIN = 5,\n    PAID_ODD = 1.3,\n"
                "    PAID_OUT = 0.4,\n    GUARD = { { 30, 1 }, { 10, 0.7 } }, -- { 2, 0.2 }\n    -- the rest\n    OTHER = 4,\n}\n")
        with tempfile.TemporaryDirectory() as addon:
            self.assertIsNone(fa.week_constants(addon))   # no file
            os.mkdir(os.path.join(addon, "trade"))
            path = os.path.join(addon, "trade", "Week.lua")
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(text)
            week = fa.week_constants(addon)
            self.assertEqual((week["DAYS"], week["RECENT"], week["OTHER"]), (7, 100, 4))
            self.assertEqual(week["GUARD"], [(30, 1), (10, 0.7)])
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(text.replace("    CAP = 1.5,\n", ""))
            self.assertIsNone(fa.week_constants(addon))


class WeightedWeekTest(unittest.TestCase):
    def test_the_last_three_days_weigh_double(self):
        # 3 recent days at 2g, 4 older at 1g, each crafted for 1g: (300 x 2g + 200 x 1g) / 500 = 1g 60s; the older days
        # lose the cut, so 300 of 500 of the weight is in profit
        days = [(b, 2 * G if b <= 3 else G, G) for b in range(1, 8)]
        sell, profit, share = fa.weighted_week(days, WEEK)
        self.assertAlmostEqual(sell, 1.6 * G)
        self.assertAlmostEqual(profit, 1.6 * G * 0.95 - G)
        self.assertAlmostEqual(share, 0.6)

    def test_a_missing_day_takes_its_weight_along(self):
        # yesterday has no price: 200 of recent weight against 200 of older
        days = [(b, 2 * G if b <= 3 else G, G) for b in range(2, 8)]
        sell, _, share = fa.weighted_week(days, WEEK)
        self.assertAlmostEqual(sell, 1.5 * G)
        self.assertAlmostEqual(share, 0.5)

    def test_two_days_are_no_week(self):
        self.assertIsNone(fa.weighted_week([(1, G, 1), (2, G, 1)], WEEK))
        self.assertIsNotNone(fa.weighted_week([(1, G, 1), (2, G, 1), (7, G, 1)], WEEK))


def paid_cases():
    """the cases of week_paid_cases.txt: (name, {ago: listing}, [(ago, units, copper)], units, {ago: price} or None, sell)"""
    out = []
    with open(CASES, encoding="utf-8") as fh:
        for text in fh:
            if not text.startswith("case "):
                continue
            words = text.split()
            got = dict(w.split("=", 1) for w in words[2:])

            def days(field):
                return {ago: float(p) for ago, p in enumerate(got[field].split(","), 1) if p != "-"}
            sales = []
            for sale in [] if got["sales"] == "none" else got["sales"].split(";"):
                ago, rest = sale.split(":")
                n, unit = rest.split("@")
                sales.append((int(ago), int(n), int(n) * int(unit)))
            out.append((words[1], days("listed"), sales, int(got["units"]),
                        None if got["counted"] == "none" else days("counted"), float(got["sell"])))
    return out


class PaidWeekTest(unittest.TestCase):
    def test_the_shared_cases(self):
        week = fa.week_constants(ADDON)
        cases = paid_cases()
        self.assertGreaterEqual(len(cases), 13)
        for name, listed, sales, units, counted, sell in cases:
            days, scans = {}, {}
            for ago in range(1, 8):
                mine = [(n, copper) for a, n, copper in sales if a == ago]
                days[7 - ago] = (listed.get(ago), sum(n for n, _ in mine), sum(c for _, c in mine))
                if ago <= fa.WEEKS_SCANS:
                    scans[7 - ago] = mine
            got, sold, prices = fa.CraftDays({"1": days}, {}, {}, {"1": scans}).week_prices("1", 7, week)
            self.assertEqual(sold, units, name)
            if counted is None:
                self.assertIsNone(got, name)
            else:
                self.assertEqual(sorted(got), sorted(7 - ago for ago in counted), name)
                for ago, price in counted.items():
                    self.assertAlmostEqual(got[7 - ago], price, places=5, msg="%s, %d days ago" % (name, ago))
            used = got or prices
            self.assertAlmostEqual(fa.weighted_week([(7 - d, p, 0) for d, p in used.items()], week)[0], sell, places=5, msg=name)

    def test_a_day_whose_scans_miss_a_sale_counts_as_its_sum(self):
        book = fa.CraftDays({"1": {0: (1000, 5, 5000)}}, {}, {}, {"1": {0: [(2, 1800)]}})
        self.assertEqual(book.sales("1", 0, True), [(5, 5000)])
        book.scans["1"][0].append((3, 3200))
        self.assertEqual(book.sales("1", 0, True), [(2, 1800), (3, 3200)])
        self.assertEqual(book.sales("1", 0, False), [(5, 5000)])
        self.assertEqual(book.sales("1", 1, True), [])

    def test_the_table_compares_both_weeks_with_the_next_sales(self):
        # listed at 2g, bought at 1g 50s all along: the week by the listings a third too high, the paid one right
        days = {"1": {d: (2 * G, 2, 3 * G) for d in range(13)}, "2": {d: (G, 0, 0) for d in range(13)}}
        rows = fa.recipe_days(fa.CraftDays(days, {}, {"1": {"makes": 1, "mats": [("2", 1)]}}), WEEK, 1000)
        self.assertEqual({(x["units"], x["listedSell"], x["weekSell"], x["next"]) for x in rows}, {(14, 2 * G, 1.5 * G, 1.5 * G)})
        self.assertEqual({x["week"] for x in rows}, {True})   # 1g 50s after the cut over 1g of materials
        (_, sold), (_, cost) = fa.paid_tables(rows, 5)
        want = [2, 1, "33.3%", "0.0%", "+33.3%", "+0.0%", "100% of 2"]
        self.assertEqual(sold[0], ["5 to 20"] + want)
        self.assertEqual(cost[1], ["1 to 5g"] + want)
        self.assertEqual(sold[1], ["20 to 50", 0, 0] + ["-"] * 5)
        # --listed: the week by its listings alone
        rows = fa.recipe_days(fa.CraftDays(days, {}, {"1": {"makes": 1, "mats": [("2", 1)]}}), dict(WEEK, PAID_MIN=fa.math.inf), 1000)
        self.assertEqual({x["weekSell"] for x in rows}, {2 * G})


class MaterialTest(unittest.TestCase):
    def book(self, bar=900, ore=100, vendor=None):
        # a sword of 2 bars; 1 bar smelted of 3 ore; ore made of dust, which one level down does not look at
        recipes = {"sword": {"makes": 1, "mats": [("bar", 2)]}, "bar": {"makes": 1, "mats": [("ore", 3)]},
                   "ore": {"makes": 1, "mats": [("dust", 1)]}}
        days = {"ore": {0: (ore, 0)}, "dust": {0: (1, 0)}}
        if bar:
            days["bar"] = {0: (bar, 0)}
        return fa.CraftDays(days, vendor or {}, recipes)

    def test_the_cheapest_of_market_vendor_and_craft(self):
        self.assertEqual(self.book(bar=250).cost("sword", 0), 500)                    # the auction house
        self.assertEqual(self.book(vendor={"bar": 200.0}).cost("sword", 0), 400)      # the vendor
        self.assertEqual(self.book().cost("sword", 0), 600)                           # smelted from 3 ore of 1s
        self.assertEqual(self.book(bar=None).cost("sword", 0), 600)                   # nobody lists a bar
        self.assertEqual(self.book(vendor={"ore": 50.0}).cost("sword", 0), 300)       # the ore of the vendor

    def test_only_one_level_down_and_no_price_no_cost(self):
        self.assertEqual(self.book().material("bar", 0), 300)   # 3 ore bought, not 3 dust
        self.assertIsNone(self.book().cost("sword", 1))         # a day without prices

    def test_the_yield_shares_the_cost(self):
        book = fa.CraftDays({"herb": {0: (30, 0)}}, {}, {"flask": {"makes": 5, "mats": [("herb", 10)]}})
        self.assertEqual(book.cost("flask", 0), 60)


def recipe_book(price_at, cost_at, days=13, sold=1):
    """a product of one material: its price and the material's on days 0 to days - 1 (None: not listed)"""
    return fa.CraftDays({"1": {d: (price_at(d), sold) for d in range(days) if price_at(d)},
                         "2": {d: (cost_at(d), 0) for d in range(days)}}, {}, {"1": {"makes": 1, "mats": [("2", 1)]}})


class VerdictTest(unittest.TestCase):
    def row(self, price_at, cost_at=lambda d: G, week=WEEK, least=5000, day=7, **kw):
        return {x["day"]: x for x in fa.recipe_days(recipe_book(price_at, cost_at, **kw), week, least)}.get(day)

    def test_a_steady_recipe_passes_both(self):
        x = self.row(lambda d: 2 * G)
        self.assertEqual((x["today"], x["week"]), (True, True))
        self.assertAlmostEqual(x["ahead"], 9000)
        self.assertAlmostEqual(x["wait"], 9000)

    def test_rows_need_a_week_before_and_three_whole_days_after(self):
        rows = fa.recipe_days(recipe_book(lambda d: 2 * G, lambda d: G), WEEK)
        self.assertEqual([x["day"] for x in rows], [7, 8])   # days 0 to 12, the 12th maybe half recorded
        self.assertEqual(fa.recipe_days(recipe_book(lambda d: 2 * G, lambda d: G, sold=0), WEEK), [])   # nothing sold

    def test_a_price_down_for_a_day_is_the_weeks_alone(self):
        x = self.row(lambda d: 12000 if d == 7 else 2 * G)
        self.assertEqual((x["today"], x["week"]), (False, True))   # 14s now, 90s over the week
        self.assertAlmostEqual(x["ahead"], 9000)

    def test_cheap_materials_of_a_day_are_todays_alone(self):
        x = self.row(lambda d: 2 * G, lambda d: G if d >= 7 else 2 * G)
        self.assertEqual((x["today"], x["week"]), (True, False))   # a loss on every day of the week

    def test_a_risen_price_is_no_profit_at_the_usual_one(self):
        x = self.row(lambda d: 3 * G if d == 7 else G)
        self.assertFalse(x["today"])
        self.assertAlmostEqual(x["ahead"], G * 0.95 - G)

    def test_the_weeks_price_that_never_comes_back(self):
        x = self.row(lambda d: 15000 if d >= 7 else 2 * G)
        self.assertAlmostEqual(x["wait"], 15000 * 0.95 - G)   # the last day's price
        x = self.row(lambda d: (15000 if d in (7, 8, 9) else 2 * G))
        self.assertAlmostEqual(x["wait"], 9000)               # back on the third day after

    def test_the_share_and_the_minimum_are_arguments(self):
        # in profit on the 3 recent days alone: 60% of the weight, (300 x 90s - 200 x 10s) / 500 = 50s on average
        cost = lambda d: G if d >= 4 else 2 * G
        self.assertFalse(self.row(lambda d: 2 * G, cost)["week"])
        self.assertTrue(self.row(lambda d: 2 * G, cost, dict(WEEK, SHARE=0.6), least=4999)["week"])
        self.assertFalse(self.row(lambda d: 2 * G, cost, dict(WEEK, SHARE=0.6), least=5001)["week"])
        # equal weights: 3 of 7 days
        self.assertAlmostEqual(self.row(lambda d: 2 * G, cost, dict(WEEK, OLDER=100))["weekShare"], 3 / 7)

    def test_the_table_splits_what_the_week_adds(self):
        rows = fa.recipe_days(recipe_book(lambda d: 12000 if d == 7 else 2 * G, lambda d: G), WEEK)
        title, lines = fa.week_tables(rows)[0]
        counts = {line[0].strip(): line[1] for line in lines}
        self.assertEqual(counts["today yes, week yes"], 1)   # day 8
        self.assertEqual(counts["today no, week yes"], 1)    # day 7, at 60% of the week's price
        self.assertEqual(counts["price under 70%"], 1)
        self.assertEqual(counts["in profit on the whole week"], 1)


class FallsTest(unittest.TestCase):
    T0 = fa.EPOCH + 20 * 86400

    def falls(self, price_at, hours=range(60)):
        recs = {self.T0 + h * HOUR: (price_at(h), 0, 0) for h in hours}
        return fa.price_falls(fa.WaitSeries("1", recs, {d: 1000 for d in range(10, 30)}, False))

    def test_a_fall_that_comes_back(self):
        got = self.falls(lambda h: 1000 if h < 5 or h >= 9 else (800 if h == 6 else 900))
        self.assertEqual(got, [{"usual": 1000, "depth": 0.8, "back": 4.0}])

    def test_never_back_and_the_depth_of_the_first_three_hours(self):
        got = self.falls(lambda h: 1000 if h < 5 else (900 if h <= 8 else 500))
        self.assertEqual(got, [{"usual": 1000, "depth": 0.9, "back": None}])

    def test_no_stand_before_it_is_no_fall(self):
        self.assertEqual(self.falls(lambda h: 900 if h < 9 else 1000), [])
        # stood at 95%+, but the record before is over a day old
        self.assertEqual(self.falls(lambda h: 1000 if h in (0, 40) else 900, [0] + list(range(25, 85))), [
            {"usual": 1000, "depth": 0.9, "back": None}])   # only the one after hour 40

    def test_one_fall_in_48_hours_with_records_after_it(self):
        self.assertEqual(len(self.falls(lambda h: 900 if h in (5, 20) else 1000)), 1)
        self.assertEqual(len(self.falls(lambda h: 900 if h in (5, 60) else 1000, range(120))), 2)
        self.assertEqual(self.falls(lambda h: 900 if h == 5 else 1000, range(40)), [])                # 34h of records
        self.assertEqual(self.falls(lambda h: 900 if h == 5 else 1000, list(range(10)) + list(range(17, 60))), [])  # a gap


class PaceTest(unittest.TestCase):
    def post(self, t, sold=0, times=(), **over):
        return dict({"key": "1", "name": "Gloves", "kind": "i", "open": False, "cost_src": "craft", "t": t,
                     "finish": t + 480, "n": 2, "unit": G, "sold": sold, "times": list(times), "buyers": 8.0}, **over)

    def test_sold_against_the_rule_and_the_time_listed(self):
        # 3 days from the first post to the last finish; up for 2h (sold out), 8h and 8h of them
        rows = [self.post(0, 2, [(60, 1), (120, 1)]), self.post(1440, 1, [(1500, 1)]), self.post(3840)]
        [x] = fa.craft_pace(rows)
        self.assertEqual((x["posts"], x["days"], x["sold"]), (3, 3, 3))
        self.assertAlmostEqual(x["rule"], 0.375 * 8 * 3)
        self.assertAlmostEqual(x["listed"], 18 / 72)

    def test_listings_side_by_side_count_once(self):
        [x] = fa.craft_pace([self.post(0), self.post(240), self.post(3840)])
        self.assertAlmostEqual(x["listed"], (12 + 8) / 72)

    def test_what_stays_out(self):
        rows = [self.post(0), self.post(1440), self.post(3840)]
        self.assertEqual(fa.craft_pace(rows[1:]), [])                                            # 2 posts
        self.assertEqual(fa.craft_pace([dict(x, cost_src="bought") for x in rows]), [])
        self.assertEqual(fa.craft_pace([dict(x, kind="c") for x in rows]), [])
        self.assertEqual(fa.craft_pace(rows[:2] + [dict(rows[2], open=True)]), [])
        self.assertEqual(fa.craft_pace([self.post(0), self.post(60), self.post(120)]), [])       # one day
        self.assertEqual(fa.craft_pace([dict(x, buyers=None) for x in rows]), [])


if __name__ == "__main__":
    unittest.main()
