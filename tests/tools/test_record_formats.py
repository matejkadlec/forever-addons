#!/usr/bin/env python3
"""tools/fm_analyze.py and the two formats of an item's per-scan records (FRV-883, ForeverFreeMarket 1.292: a full deep record
behind another one is saved compact, core/Records.lua). The reader gives a compact record the fields the old format has, on the
cases the AddOn's own test shares (tests/fixtures/record_cases.txt), and reads an item that holds both, as an older saved copy
beside a new one does. Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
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


def cases():
    """[(name, the record before, the record in the old format, as it is saved)]"""
    out, before, name = [], None, None
    with open(os.path.join(ROOT, "tests", "fixtures", "record_cases.txt"), encoding="utf-8") as fh:
        for line in fh:
            word, _, rest = line.rstrip("\n").partition(" ")
            if word == "before":
                before = rest
            elif word == "case":
                name = rest
            elif word == "old":
                old, _, new = rest.partition(" new ")
                out.append((name, before, old, new))
    return out


def market(detail):
    """a Market without a saved variables file: one item's detail records"""
    mk = object.__new__(fa.Market)
    mk.items = {"2589": {"d": detail}}
    return mk


class RecordFormatsTest(unittest.TestCase):
    def test_the_shared_cases_read_back(self):
        found = cases()
        self.assertGreaterEqual(len(found), 15)
        for name, before, old, new in found:
            with self.subTest(name):
                self.assertEqual(",".join(fa.detail_records(before + ";" + new)[1]), old)

    def test_a_mixed_item_gives_the_records_of_an_old_one(self):
        # every case behind the first record, the compact ones each after one in the old format
        for name, before, old, new in cases():
            with self.subTest(name):
                self.assertEqual(market(before + ";" + new + ";b9zzz,b4,5").records("2589"),
                                 market(before + ";" + old + ";b9zzz,b4,5").records("2589"))

    def test_compact_records_without_one_before_them_are_left_out(self):
        _, before, old, new = cases()[0]
        self.assertEqual(new[0], "c")
        self.assertEqual(fa.detail_records(new + ";" + before), [before.split(",")])
        self.assertEqual(fa.detail_records(new), [])
        self.assertEqual(fa.detail_records(None), [])


if __name__ == "__main__":
    unittest.main()
