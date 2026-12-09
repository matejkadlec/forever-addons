#!/usr/bin/env python3
"""tools/fm_analyze.py and merged deep records (FRV-436, ForeverMarket 1.136: the record of a scan that came soon after
the one before joins the item's newest record, core/Store.lua FM.MergeDetail). The reader takes the scans a record holds
(field 23 of a full record, the fourth field of an unchanged one, 1 without), the flip rule's port counts them as
FM.FlipSignals does, and the buyers of Picks and of the flip rule never cap a merged record's units again: the merge
capped them scan by scan (FM.BoughtUnits). Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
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

FIELD = {"min": 2, "qty": 3, "gap": 9, "sold": 10, "soldN": 11, "new": 15, "soldLow": 22, "scans": 23}
START = 450000   # minutes since 2026-01-01 UTC


def base36(n):
    """Own encoder, so the records do not reuse the code under test"""
    digits, s, n = "0123456789abcdefghijklmnopqrstuvwxyz", "", int(n)
    while True:
        n, rest = divmod(n, 36)
        s = digits[rest] + s
        if n == 0:
            return s


def full(minutes, **fields):
    """a full deep record "r<minutes>,..." with the named fields, trailing empty fields left out"""
    f = ["r" + base36(minutes)] + [""] * 22
    for name, value in fields.items():
        f[FIELD[name] - 1] = base36(value)
    while f[-1] == "":
        f.pop()
    return ",".join(f)


def unchanged(minutes, gap, scans=None):
    return "r%s,=,%s" % (base36(minutes), base36(gap)) + ("," + base36(scans) if scans else "")


def market(*records):
    """a Market without a saved variables file: one item's detail records"""
    mk = object.__new__(fa.Market)
    mk.items = {"2589": {"d": ";".join(records)}}
    return mk


class MergedRecordsTest(unittest.TestCase):
    def test_the_reader_takes_the_scans_a_record_holds(self):
        recs = market(full(START, min=100, qty=40, gap=15), full(START + 30, min=100, qty=40, gap=30, scans=2),
                      unchanged(START + 75, 45, 3), unchanged(START + 90, 15)).records("2589")
        self.assertEqual([r["scans"] for r in recs], [1, 2, 3, 1])
        self.assertEqual([r["gap"] for r in recs], [15, 30, 45, 15])

    def test_picks_buyers_never_cap_a_merged_record_again(self):
        # 100 listed, an unchanged hour, then 30 minutes in which 50 went and 35 came new: as one scan a relist burst
        # (capped at 15% of the 100 listed), as two merged scans the 24 units the merge counted scan by scan
        def buyers(scans):
            m = market(full(START, min=100, qty=100, gap=60), unchanged(START + 60, 60),
                       full(START + 90, min=100, qty=85, gap=30, sold=50, soldN=5, new=35, soldLow=24, scans=scans))
            return fa.picks_buyers(m, "2589", fa.EPOCH + (START + 90) * 60)[0]
        cover = 60 + 60 + 30
        self.assertAlmostEqual(buyers(2), 24 / cover * 1440)
        self.assertAlmostEqual(buyers(1), 15 / cover * 1440)

    def test_the_flip_port_counts_scans_and_never_caps_a_merged_record(self):
        def rec(k, **over):
            r = {"t": fa.EPOCH + (START + 60 * k) * 60, "min": 1000, "qty": 100, "n": 20, "q5": 10, "q20": 15,
                 "median": 1000, "gap": 60, "sold": 1, "soldLow": 1, "new": 0, "scans": 4}
            r.update(over)
            return r
        recs = [rec(k) for k in range(8)] + [rec(8, sold=50, new=35, soldLow=24)]
        s = fa.FlipSeries("2589", recs, [], False, lambda units, price, t=None: None)
        self.assertEqual(s.signals(len(recs) - 1)["records"], 36)   # 9 records of 4 scans: a usual price's 24
        self.assertIsNotNone(s.signals(len(recs) - 1)["u72"])
        self.assertEqual(s.B[-1], 24)
        recs[-1]["scans"] = 1
        self.assertEqual(fa.FlipSeries("2589", recs, [], False, lambda units, price, t=None: None).B[-1], 15)


if __name__ == "__main__":
    unittest.main(verbosity=2)
