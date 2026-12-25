#!/usr/bin/env python3
"""The report of your batches in `fm_analyze.py listings` (FRV-445, addons/ForeverFreeMarket/tools/fm_analyze.py): the port
of Picks' share that sells (sell_share, FM.SellShare of trade/calc/SellShare.lua) against the shared cases of
tests/fixtures/sell_share_cases.txt, which tests/foreverfreemarket/sellshare_test.lua holds the Lua function to; the port of
FM.UsualPrice (usual_price); the batches (share_batches), each of posts of one length, 8h or 2h (FRV-829), and the tables
with the share's error and the 2h factor (share_tables) on a small fixture of listing rows. Standard library only; run from the repository root (tests/run.sh).
"""
import calendar
import importlib.util
import os
import re
import time
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FIXTURE = os.path.join(ROOT, "tests", "fixtures", "sell_share_cases.txt")


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()


def cases():
    out = []
    with open(FIXTURE, encoding="utf-8") as f:
        for line in f:
            w = line.split("#", 1)[0].split()
            if not w or w[0] != "case":
                continue
            case = {"name": w[1]}
            for word in w[2:]:
                k, v = word.split("=", 1)
                case[k] = None if v == "none" else float(v)
            out.append(case)
    return out


class PortTest(unittest.TestCase):
    def test_the_shared_cases(self):
        cs = cases()
        self.assertGreaterEqual(len(cs), 20)
        for c in cs:
            q, _ = fa.sell_share(c["n"], c["listed"], c["perDay"], c["commodity"] == 1, c["price"], c["usual"])
            self.assertAlmostEqual(q, c["share"], places=6, msg=c["name"])

    def test_how_it_came_about(self):
        q, info = fa.sell_share(5, 5, 30, False, 1200, 1000)
        self.assertEqual((info["units"], info["listed"], info["b8"], info["load"]), (10, 5, 10, 1))
        self.assertAlmostEqual(info["over"], 0.2)
        self.assertAlmostEqual(q, 0.9 / 1.4 / 1.44)
        _, info = fa.sell_share(5, 0, None, False, 1000, 1000)
        self.assertTrue(info["noBuyers"])


def local_noon(y, m, d):
    return time.mktime((y, m, d, 12, 0, 0, 0, 0, -1))


def utc_day(y, m, d):
    """the day of a daily rollup: UTC days since fa.EPOCH"""
    return (calendar.timegm((y, m, d, 0, 0, 0)) - fa.EPOCH) // 86400


class UsualPriceTest(unittest.TestCase):
    # the moment: 10 December, noon; its 7 days are 3 to 9 December (8 days, 2 to 9 December, until 1.139: FRV-487)
    T = local_noon(2026, 12, 10)

    def recs(self, *days_prices):
        out = []
        for day, prices in days_prices:
            for k, p in enumerate(prices):
                out.append({"t": local_noon(2026, 12, day) + 60 * k, "min": p})
        return out

    def test_the_median_of_the_daily_lows(self):
        # 9 Dec: lows 100, 300, 200 -> 200; 8 Dec: 150, 90 -> 150 (the upper middle, as Lua's Median); 5 Dec: 400, 100 ->
        # their average, 250
        recs = self.recs((9, [100, 300, 200]), (8, [150, 90]), (5, [400, 100]))
        self.assertEqual(fa.usual_price(recs, [], self.T), 200)
        recs = self.recs((9, [300]), (8, [150, 90]), (5, [400, 100]))
        self.assertEqual(fa.usual_price(recs, [], self.T), 250)

    def test_a_day_keeps_its_price_while_its_scans_are_folded(self):
        # FRV-886, the case of tests/foreverfreemarket/prices_test.lua: 7 Dec at 1s, then 3s (2s on average, once per scan);
        # 8 Dec 5s, 9 Dec 1s
        noon = [dict(x, kind="r", scans=s) for x, s in zip(self.recs((7, [100, 100, 300, 300])), (1, 1, 1, 1))]
        rest = self.recs((8, [500, 500]), (9, [100, 900, 100]))
        for folded in range(len(noon) + 1):
            gone, left = noon[:folded], noon[folded:]
            rolls = [{"day": utc_day(2026, 12, 7), "nMin": folded, "sumMin": sum(x["min"] for x in gone)}] if gone else []
            rolls = fa.whole_rolls(rolls, left)
            self.assertEqual([z["avgMin"] for z in rolls], [200] if gone else [])
            self.assertEqual(fa.usual_price(left + rest, rolls, self.T), 200, folded)
        # a record of two merged scans counts twice
        rolls = fa.whole_rolls([{"day": utc_day(2026, 12, 7), "nMin": 1, "sumMin": 100}], [dict(noon[3], scans=2)])
        self.assertAlmostEqual(rolls[0]["avgMin"], 700 / 3)
        # a scan of UTC's 7 Dec that is 8 Dec here counts on 8 Dec until it is folded; one that is 6 Dec here is folded today
        end, start = (calendar.timegm((2026, 12, 7, h, m, 0)) for h, m in ((23, 59), (0, 1)))
        for t in (end, start):
            [z] = fa.whole_rolls([{"day": utc_day(2026, 12, 7), "nMin": 1, "sumMin": 100}], [{"kind": "r", "t": t, "min": 300}])
            self.assertEqual(z["nMin"], 1 if time.localtime(t).tm_mday == 8 else 2)

    def test_a_rollup_keeps_others_prices_apart(self):
        day = utc_day(2026, 12, 7)
        mine = dict(self.recs((7, [50]))[0], kind="r", ownMin=50, minOther=300)
        alone = dict(self.recs((7, [70]))[0], kind="r", ownMin=70, minOther=None)
        [z] = fa.whole_rolls([{"day": day, "nMin": 2, "sumMin": 200}], [mine, alone])
        self.assertEqual((z["nMin"], z["sumMin"], z["nOth"], z["sumOth"]), (4, 320, 3, 500))
        # a rollup of a build that kept no sum stays as it is
        self.assertIsNone(fa.whole_rolls([{"day": day, "nMin": None, "sumMin": None}], [mine])[0]["avgMin"])

    def test_an_even_number_of_days_takes_the_lower_middle(self):
        # FRV-781, the Gloves of the Greatfather (tests/foreverfreemarket/week_test.lua's case): 4 days
        recs = self.recs((6, [106449]), (7, [50000]), (8, [46998]), (9, [72800]))
        self.assertEqual(fa.usual_price(recs, [], self.T), 50000)

    def test_three_days_at_least_and_only_the_7_days_before(self):
        # today's, 1 and 2 December's records do not count: two days are left
        recs = self.recs((10, [50]), (1, [60]), (2, [70]), (9, [100]), (8, [200]))
        self.assertIsNone(fa.usual_price(recs, [], self.T))
        recs += self.recs((3, [300]))
        self.assertEqual(fa.usual_price(recs, [], self.T), 200)

    def test_the_8th_day_back_is_left_out(self):
        # FRV-487, the days of tests/foreverfreemarket/flips_test.lua's case: 2 December (8 days back) 3s, 3 to 6 December
        # 1s, 7 to 9 December 3s: the 7 days give 1s (with 2 December the upper middle of 8 was 3s)
        recs = self.recs((2, [300]), (3, [100]), (4, [100]), (5, [100]), (6, [100]), (7, [300]), (8, [300]), (9, [300]))
        self.assertEqual(fa.usual_price(recs, [], self.T), 100)
        # 2, 8 and 9 December: 2 days in the window, none (the 8 days had 3)
        recs = self.recs((2, [100]), (8, [100]), (9, [100]))
        self.assertIsNone(fa.usual_price(recs, [], self.T))

    def test_the_window_is_trade_calc_luas(self):
        # the port reads the days FM.UsualPrice and FM.FlipSignals read
        with open(os.path.join(ROOT, "addons", "ForeverFreeMarket", "trade", "calc", "Usual.lua"), encoding="utf-8") as fh:
            got = re.search(r"^local USUAL_DAYS, USUAL_MIN_DAYS = (\d+), (\d+)$", fh.read(), re.M)
        self.assertIsNotNone(got)
        self.assertEqual((fa.USUAL_DAYS, fa.USUAL_MIN_DAYS), (int(got.group(1)), int(got.group(2))))
        self.assertEqual((fa.USUAL_DAYS, fa.USUAL_MIN_DAYS), (7, 3))

    def test_a_day_without_records_takes_its_rollup(self):
        rolls = [{"day": utc_day(2026, 12, 7), "avgMin": 500}, {"day": utc_day(2026, 12, 9), "avgMin": 9999}]
        recs = self.recs((9, [100]), (8, [200]))
        # 9 Dec has records: its rollup is not read; 7 Dec's is: 100, 200, 500 -> 200
        self.assertEqual(fa.usual_price(recs, rolls, self.T), 200)
        self.assertIsNone(fa.usual_price(recs, rolls[1:], self.T))


NOW = 10000   # minutes since fa.EPOCH


def row(key, t, n, sold, unit, kind="i", hours=8, buyers=30, listed=0, open_=False, cancelled=0, i=0):
    return {"key": key, "kind": kind, "t": t, "i": i, "tE": fa.EPOCH + t * 60, "hours": hours, "n": n, "sold": sold,
            "unit": unit, "open": open_, "cancelled": cancelled, "buyers": buyers, "listed": listed}


# A: two posts 60 minutes apart (one batch of 5, sold out at the usual price), then 20 one minute later (a new batch,
# 5 sold); a 24h post, a batch still running and one whose 8 hours are not past are left out. B: 5 at 120% of its
# usual price, none sold; a cancelled batch is left out. C: its buyers not known. D: a commodity's small lot of 30
# (sold out) and a larger one of 200 (80 sold)
ROWS = [
    row("100", 1000, 3, 3, 1000, i=1), row("100", 1060, 2, 2, 1000, i=2), row("100", 1061, 20, 5, 1000, i=3),
    row("100", 1500, 4, 4, 1000, hours=24, i=4), row("100", 5000, 4, 0, 1000, open_=True, i=5),
    row("100", NOW - 400, 4, 4, 1000, i=6),
    row("200", 3000, 5, 0, 1200, i=7), row("200", 3500, 6, 1, 1200, cancelled=5, i=8),
    row("300", 4000, 4, 2, 1000, buyers=None, i=9),
    row("400", 6000, 30, 30, 1000, kind="c", buyers=3000, i=10), row("400", 7000, 200, 80, 1000, kind="c", buyers=3000, i=11),
]
USUAL = {"100": 1000, "200": 1000}


def priced(batches):
    for b in batches:
        b["usual"] = USUAL.get(b["key"]) if b["kind"] == "i" else None
        b["q8"], b["info"] = fa.sell_share(b["N"], b["listed"], b["buyers"], b["kind"] == "c", b["unit"], b["usual"])
        b["q"] = fa.length_share(b["q8"], b["hours"], b["kind"])
    return batches


class BatchesTest(unittest.TestCase):
    def test_the_batches(self):
        got = [(b["key"], b["t"], b["N"], b["S"], b["unit"]) for b in fa.share_batches(ROWS, NOW)]
        self.assertEqual(got, [("100", 1000, 5, 5, 1000), ("100", 1061, 20, 5, 1000), ("200", 3000, 5, 0, 1200),
                               ("300", 4000, 4, 2, 1000), ("400", 6000, 30, 30, 1000), ("400", 7000, 200, 80, 1000)])

    def test_a_batch_reads_its_first_post_and_the_mean_price(self):
        rows = [row("500", 1000, 4, 4, 1000, buyers=60, listed=7, i=1), row("500", 1030, 6, 3, 2000, buyers=10, listed=0, i=2)]
        b = fa.share_batches(rows, NOW)[0]
        self.assertEqual((b["N"], b["S"], b["buyers"], b["listed"], b["unit"]), (10, 7, 60, 7, 1600))

    def test_an_hour_with_both_lengths_gives_two_batches(self):
        # FRV-829: 5 and 2 for 8h, 3 and 4 for 2h within an hour of the first of their length; a 24h post is no batch
        rows = [row("500", 1000, 5, 5, 1000, i=1), row("500", 1010, 3, 1, 1000, hours=2, i=2),
                row("500", 1020, 2, 0, 1000, i=3), row("500", 1065, 4, 2, 1000, hours=2, i=4),
                row("500", 1005, 9, 9, 1000, hours=24, i=5)]
        got = [(b["t"], b["hours"], b["N"], b["S"]) for b in fa.share_batches(rows, NOW)]
        self.assertEqual(got, [(1000, 8, 7, 5), (1010, 2, 7, 3)])

    def test_a_2h_batch_is_closed_after_its_2_hours(self):
        rows = [row("500", NOW - 121, 4, 1, 1000, hours=2, i=1), row("600", NOW - 119, 4, 1, 1000, hours=2, i=2),
                row("700", NOW - 121, 4, 1, 1000, i=3)]
        self.assertEqual([b["key"] for b in fa.share_batches(rows, NOW)], ["500"])


# E: 10 for 8h (75% counted, 6 sold) and 10 for 2h (60% counted, 3 sold); F: 10 for 2h, 9 sold. G: a commodity's 2h lot
LENGTH_ROWS = [
    row("100", 1000, 5, 3, 1000, i=1), row("100", 2000, 5, 1, 1000, hours=2, i=2),
    row("200", 3000, 5, 4, 1000, hours=2, i=3),
    row("400", 6000, 200, 60, 1000, kind="c", hours=2, buyers=3000, i=4),
]


class LengthTest(unittest.TestCase):
    """FRV-829: the table by the length of the posts, and the 2h factor the batches show"""

    def setUp(self):
        self.t = fa.share_tables(priced(fa.share_batches(LENGTH_ROWS, NOW)))

    def test_the_share_of_a_length(self):
        self.assertEqual(fa.length_share(0.5, 8, "i"), 0.5)
        self.assertAlmostEqual(fa.length_share(0.5, 2, "i"), 0.4)
        self.assertAlmostEqual(fa.length_share(0.4, 2, "c"), 0.3)

    def test_the_factors_are_trade_calc_luas(self):
        with open(os.path.join(ROOT, "addons", "ForeverFreeMarket", "trade", "calc", "SellShare.lua"), encoding="utf-8") as fh:
            block = re.search(r"^FM\.SELL_2H = \{(.*?)^\}", fh.read(), re.M | re.S)
        self.assertIsNotNone(block)
        got = {k: float(v) for k, v in re.findall(r"^\s*(ITEM|COMMODITY) = ([\d.]+)", block.group(1), re.M)}
        self.assertEqual(got, {"ITEM": fa.SELL_2H["i"], "COMMODITY": fa.SELL_2H["c"]})

    def test_the_rows(self):
        def near(got, want):
            self.assertEqual(got[:4], want[:4])
            for a, b in zip(got[4:], want[4:]):
                self.assertAlmostEqual(a, b, places=6, msg=got[0])
        items = self.t["length"]["i"]
        self.assertEqual(len(items), 2)
        # [length, batches, items, units, sold, the share for the length, sold / it, the 8h share, sold / that]
        near(items[0], ["8h", 1, 1, 5, 0.6, 0.75, 0.8, 0.75, 0.8])
        near(items[1], ["2h", 2, 2, 10, 0.5, 0.6, 0.5 / 0.6, 0.75, 0.5 / 0.75])
        near(self.t["length"]["c"][0], ["2h", 1, 1, 200, 0.3, 0.3, 1.0, 0.4, 0.75])

    def test_the_factor(self):
        self.assertAlmostEqual(self.t["factor"]["i"], (0.5 / 0.75) / (0.6 / 0.75))
        self.assertIsNone(self.t["factor"]["c"], "no 8h batch of a commodity")
        old = fa.share_tables(priced(fa.share_batches(ROWS, NOW)))
        self.assertIsNone(old["factor"]["i"], "no 2h batch")
        self.assertEqual([r[0] for r in old["length"]["i"]], ["8h"])

    def test_the_other_tables_and_the_error_count_a_2h_batch_for_its_length(self):
        self.assertEqual([r[:4] for r in self.t["load"]["i"]], [["0.5 - 1", 3, 2, 15]])
        self.assertAlmostEqual(self.t["load"]["i"][0][5], (0.75 + 0.6 + 0.6) / 3)
        n, rule, flat = self.t["error"]["i"]
        self.assertEqual(n, 15)
        # the flat 75% is the rule's share here (a load of 0.5 at the usual price), for 2h 60% of it both
        want = (5 * 0.15 ** 2 + 5 * 0.4 ** 2 + 5 * 0.2 ** 2) / 15
        self.assertAlmostEqual(rule, want, places=9)
        self.assertAlmostEqual(flat, want, places=9)


class TablesTest(unittest.TestCase):
    def setUp(self):
        self.t = fa.share_tables(priced(fa.share_batches(ROWS, NOW)))

    def check(self, got, want):
        self.assertEqual([r[:4] for r in got], [w[:4] for w in want])
        for g, w in zip(got, want):
            for a, b in zip(g[4:], w[4:]):
                self.assertAlmostEqual(a, b, places=6, msg=g[0])

    def test_items_by_the_load(self):
        q_b = 0.75 / 1.44   # B: a load of 0.5 at 120% of usual
        self.check(self.t["load"]["i"], [
            ["0.5 - 1", 2, 2, 10, 0.5, (5 * 0.75 + 5 * q_b) / 10, 0.5 / ((5 * 0.75 + 5 * q_b) / 10)],
            ["2 - 3", 1, 1, 20, 0.25, 0.5, 0.5],
            ["buyers not known", 1, 1, 4, 0.5, 0.5, 1.0]])

    def test_commodities_by_the_load(self):
        self.check(self.t["load"]["c"], [["0 - 0.05", 1, 1, 30, 1.0, 0.9, 1 / 0.9], ["0.05 - 0.25", 1, 1, 200, 0.4, 0.4, 1.0]])

    def test_items_by_the_price_against_usual(self):
        self.check(self.t["price"], [
            ["95% - 105%", 2, 1, 25, 0.4, 0.55, 0.4 / 0.55],
            ["115% - 125%", 1, 1, 5, 0.0, 0.75 / 1.44, 0.0],
            ["no usual price", 1, 1, 4, 0.5, 0.5, 1.0]])

    def test_the_error_against_the_flat_share(self):
        q_b = 0.75 / 1.44
        n, rule, flat = self.t["error"]["i"]
        self.assertEqual(n, 34)
        self.assertAlmostEqual(rule, (5 * 0.25 ** 2 + 20 * 0.25 ** 2 + 5 * q_b ** 2 + 0) / 34, places=9)
        self.assertAlmostEqual(flat, (5 * 0.25 ** 2 + 20 * 0.5 ** 2 + 5 * 0.75 ** 2 + 4 * 0.25 ** 2) / 34, places=9)
        n, rule, flat = self.t["error"]["c"]
        self.assertEqual(n, 230)
        self.assertAlmostEqual(rule, 30 * 0.1 ** 2 / 230, places=9)
        self.assertAlmostEqual(flat, 30 * 0.6 ** 2 / 230, places=9)


if __name__ == "__main__":
    unittest.main(verbosity=1)
