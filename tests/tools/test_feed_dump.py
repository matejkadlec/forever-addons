#!/usr/bin/env python3
"""tools/fm_analyze.py flips --feed-dump (FRV-247): the dump of the feed server's snapshot records read as an item's
records, joined with the saved ones without counting an hour twice, what came from where by day, and the check that
leaves out records which cannot be a Dip changing no row. Standard library only; run from the repository root
(tests/run.sh).
"""
import contextlib
import gzip
import importlib.util
import io
import json
import os
import random
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()

T0 = fa.EPOCH + 460000 * 60   # a whole minute of ForeverFreeMarket's stamps
HOUR = 3600


def base36(n):
    """Own encoder, so the records do not reuse the code under test"""
    digits, s, n = "0123456789abcdefghijklmnopqrstuvwxyz", "", int(n)
    while True:
        n, rest = divmod(n, 36)
        s = digits[rest] + s
        if n == 0:
            return s


def line(t, gap=60, price=1000, sold=1):
    """a deep record as the feed writes it: 20 listed at `price`, one bought; no seller fields"""
    f = ["r" + base36((t - fa.EPOCH) // 60), price, 20, 20, 10, 15, price, "", gap, sold, sold, sold * price, "", "", "",
         "", "", "", "", "", "", sold]
    return ",".join(x if isinstance(x, str) else base36(x) for x in f)


def snapshot(t, house=110, **recs):
    return {"house": house, "t": t, "gap": 60, "auctions": 1, "items": len(recs), "sold": 0,
            "recs": ";".join("%s|%s" % (k.lstrip("i"), r) for k, r in recs.items())}


def rec(hour, gap=60, **over):
    r = {"t": T0 + int(hour * HOUR), "min": 1000, "qty": 20, "n": 20, "q5": 10, "q20": 15, "median": 1000, "gap": gap,
         "sold": 1, "soldLow": 1}
    r.update(over)
    return r


def hours(recs):
    return [(r["t"] - T0) / HOUR for r in recs]


class DumpFileTest(unittest.TestCase):
    def write(self, rows, packed=False):
        fd, path = tempfile.mkstemp()
        os.close(fd)
        self.addCleanup(os.remove, path)
        with (gzip.open if packed else open)(path, "wt", encoding="utf-8") as fh:
            fh.write("".join((r if isinstance(r, str) else json.dumps(r)) + "\n" for r in rows))
        return path

    def test_the_records_of_an_item_over_the_snapshots(self):
        rows = [snapshot(T0 + 7, i2589=line(T0), i4306=line(T0, price=50)), snapshot(T0 + HOUR),
                "", snapshot(T0 + 2 * HOUR, i2589=line(T0 + 2 * HOUR, gap=120, price=900, sold=3))]
        for packed in (False, True):
            dump = fa.FeedDump(self.write(rows, packed))
            self.assertEqual((dump.snapshots, dump.first, dump.last), (3, T0 + 7, T0 + 2 * HOUR))
            self.assertEqual(sorted(dump.items), ["2589", "4306"])
            got = [fa._DumpRecord(r) for r in dump.records("2589")]
            self.assertEqual([(r["t"], r["min"], r["gap"], r.get("soldLow")) for r in got],
                             [(T0, 1000, 60, 1), (T0 + 2 * HOUR, 900, 120, 3)])
            self.assertEqual((got[0].get("minOther"), got[0].get("own")), (None, 0))
            self.assertEqual(dump.records("1"), [])

    def test_a_file_that_is_no_dump_is_refused(self):
        for rows, says in (([], "no snapshot in it"), (["706"], "line 1"), (["psql: error"], "line 1"),
                           ([snapshot(T0), {"t": T0 + HOUR}], "line 2"),
                           ([snapshot(T0), snapshot(T0 + HOUR, house=111)], "second auction house"),
                           ([snapshot(T0 + HOUR), snapshot(T0)], "order of their time")):
            with self.assertRaises(SystemExit) as stop:
                fa.FeedDump(self.write(rows))
            self.assertIn(says, str(stop.exception))


class JoinTest(unittest.TestCase):
    def test_the_days_before_the_first_saved_record(self):
        dumped = [rec(h) for h in range(8)]
        # the first saved record covers hours 4 to 5: the dump's fifth is its own hour, the later ones are saved
        saved = [rec(h) for h in (5, 6, 7)]
        self.assertEqual(hours(fa._dump_fills(saved, dumped)), [0, 1, 2, 3, 4])
        # it covers hours 3 to 5: the dump's record of hour 4 would count its buyer again
        saved[0]["gap"] = 120
        self.assertEqual(hours(fa._dump_fills(saved, dumped)), [0, 1, 2, 3])
        self.assertEqual(hours(fa._dump_fills([], dumped)), list(range(8)))

    def test_a_night_without_scans(self):
        # saved to hour 2, then nothing until a scan at hour 12.5 with a gap of 10.5h (it counts no sale)
        dumped = [rec(h) for h in range(16)]
        saved = [rec(h) for h in (0, 1, 2)] + [rec(12.5, gap=630), rec(13.5), rec(14.5)]
        fills = fa._dump_fills(saved, dumped)
        # hour 13's interval reaches into the saved one from 12.5 on; 15's into the one to 14.5
        self.assertEqual(hours(fills), list(range(3, 13)))
        s = fa.FlipSeries("1", sorted(saved + fills, key=lambda r: r["t"]), [], False, lambda u, p, t=None: None)
        self.assertEqual(s.uncovered(T0, 14.5), (0.5, 14.5))   # only the half hour up to the scan at 12.5
        # the interval of a pending record of the dump (4 hours) that a saved record already covers in part
        self.assertEqual(hours(fa._dump_fills(saved, [rec(5, gap=240), rec(9, gap=240)])), [9])

    def test_a_minute_of_rounding_is_no_overlap(self):
        minute = 1 / 60
        saved = [rec(5), rec(6)]
        self.assertEqual(hours(fa._dump_fills(saved, [rec(4 + minute), rec(7 - minute)])), [4 + minute, 7 - minute])
        self.assertEqual(fa._dump_fills(saved, [rec(4 + 2 * minute), rec(7 - 2 * minute), rec(5)]), [])

    def test_a_saved_span_that_starts_in_the_records_last_minute(self):
        # an in-game scan at half past four, then an imported record whose rounded gap starts a minute before five: the
        # dump's record of hour 5 overlaps the span before that one
        minute = 1 / 60
        saved = [rec(4.5), rec(6, gap=61)]
        self.assertEqual(hours(fa._dump_fills(saved, [rec(5)])), [])
        # a later saved record that reaches back over two spans joins them
        saved = [rec(2), rec(4), rec(5, gap=235)]
        self.assertEqual(hours(fa._dump_fills(saved, [rec(1 + minute), rec(2.5), rec(3), rec(6)])), [1 + minute, 6])

    def test_no_hour_counts_twice(self):
        # random records on both sides: each saved one stays, and no two clean intervals overlap by over a minute
        rng = random.Random(247)
        for _ in range(300):
            def walk():
                out, h = [], rng.randrange(120) / 4
                while h < 80:
                    # quarter hours, the gaps a minute off as rounding leaves them, pauses between the spans
                    gap = rng.choice((15, 30, 60, 60, 120, 240, 900))
                    h += gap / 60 + rng.choice((0, 0, 0.25, 0.5, 0.75, 20))
                    gap += rng.choice((-1, 0, 1))
                    out.append(rec(round(h * 60) / 60, gap=gap))
                return out
            saved, dumped = walk(), walk()
            fills = fa._dump_fills(saved, dumped)
            every = sorted((r["t"] - r["gap"] * 60, r["t"]) for r in saved + fills if r["gap"] <= fa.CLEAN_GAP_MIN)
            for (_, end), (start, _) in zip(every, every[1:]):
                self.assertLessEqual(end, start + 60)

    def test_what_came_from_where(self):
        day = 24
        dumped = [rec(h) for h in range(3 * day)]
        saved = [rec(h) for h in range(2 * day, 3 * day)]
        saved[5].update(minOther=1500, own=1)   # your own auction was the cheapest
        use = fa._DumpUse()
        use.add(saved, fa._dump_fills(saved, dumped))
        self.assertEqual(sum(x[3] for x in use.spans()), 2 * day)
        self.assertEqual(sum(x[4] for x in use.spans()), day)
        self.assertEqual([x[2] for x in (use.spans()[0], use.spans()[-1])], ["the dump", "the saved variables"])
        self.assertEqual((use.own, use.moved), (1, 1))

    def test_the_report(self):
        mk = object.__new__(fa.Market)
        mk.items = {"1": {"d": ";".join(line(T0 + h * HOUR) for h in range(50, 60))}}
        mk.r = {}
        dump = object.__new__(fa.FeedDump)
        dump.items = {k: {"d": ";".join(line(T0 + h * HOUR) for h in range(60))} for k in ("1", "2", "3")}
        dump.snapshots, dump.first, dump.last = 60, T0, T0 + 59 * HOUR
        use = fa._DumpUse()
        series, moments, first, last = fa._flip_data(mk, [], {"3"}, dump, use)
        # an item only the dump has joins, a random suffix item stays out
        self.assertEqual(sorted(series), ["1", "2"])
        self.assertEqual([len(series[k].T) for k in ("1", "2")], [60, 60])
        self.assertEqual((first, last, moments), (T0, T0 + 59 * HOUR, []))
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa._flip_dump_report(dump, use)
        text = " ".join(out.getvalue().split())
        self.assertIn("110 records of the dump, 10 of the saved variables", text)
        self.assertIn("The buyers can read higher or lower. Higher: an auction you took down", text)
        self.assertIn("Lower: an auction of yours that was bought", text)
        self.assertIn("is not measured", text)
        self.assertNotIn("the robust price moves", text)   # no saved record shows auctions of yours


class NoDipTest(unittest.TestCase):
    def test_the_highest_price_of_three_days(self):
        rng = random.Random(5)
        recs = [rec(h, min=rng.choice((None, 500, 800, 1000, 1500)), gap=60) for h in range(200)]
        s = fa.FlipSeries("1", recs, [], False, lambda u, p, t=None: None)
        for i in range(200):
            self.assertEqual(s.high(i), max(p or 0 for p in s.RP[s.lo(i, 72):i + 1]))

    def test_leaving_records_out_changes_no_row(self):
        # random prices with dips of every depth: the same rows with the check off (the highest price unbounded)
        rng = random.Random(11)
        kinds = set()
        for commodity in (False, True):
            data = {}
            for k in range(12):
                recs = []
                for h in range(400):
                    low = rng.random() < 0.06
                    p = int(1000 * (rng.uniform(0.5, 0.9) if low else rng.uniform(0.95, 1.05)))
                    recs.append(rec(h, min=p, median=p, qty=200, q5=100, q20=150, n=20 if commodity else 200, sold=20,
                                    soldLow=20))
                data[str(k)] = fa.FlipSeries(str(k), recs, [], commodity, lambda u, p, t=None: 1)
            for change in ({}, {"SHALLOW_BUY": 0.84}, {"MARGIN": 0.10}):
                c = dict(fa.FLIP, **change)
                rows = fa._flip_dips(data, c)
                for s in data.values():
                    s._high = [float("inf")] * len(s.T)
                self.assertEqual(repr(fa._flip_dips(data, c)), repr(rows))
                for s in data.values():
                    s._high = None
                self.assertTrue(rows)
                kinds.update((r["c"], bool(r.get("shallow"))) for r in rows)
        self.assertEqual(kinds, {(False, False), (True, False), (True, True)})


if __name__ == "__main__":
    unittest.main()
