#!/usr/bin/env python3
"""The Market Data pack (FRV-816, services/forever-market-feed/feed.py: build_pack, check_pack) on the fixture its
readers share (tests/fixtures/pack_cases.txt). Standard library only; run from anywhere (tests/run.sh)."""
import importlib.util
import logging
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = importlib.util.spec_from_file_location("forever_market_feed",
                                              os.path.join(ROOT, "services", "forever-market-feed", "feed.py"))
feed = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(feed)

HOUR, DAY = 60, 1440


def base36(n):
    """Own encoder (the record format), so the records do not reuse the code under test"""
    digits, s = "0123456789abcdefghijklmnopqrstuvwxyz", ""
    while True:
        n, rest = divmod(n, 36)
        s = digits[rest] + s
        if n == 0:
            return s


def seconds(minutes):
    return 1767225600 + minutes * 60


def record(minutes, price, listed, near, near20, median, bought=0):
    fields = ["r" + base36(minutes), base36(price) if listed else "", base36(listed), base36(1 if listed else 0)]
    fields += [base36(near), base36(near20), base36(median)] if listed else ["", "", ""]
    return ",".join(fields + ["", base36(60), base36(bought) if bought else ""]).rstrip(",")


def load_case():
    case = {"snapshots": {}, "records": {}, "pack": [], "reads": []}
    with open(os.path.join(ROOT, "tests", "fixtures", "pack_cases.txt"), encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            w = line.split("#", 1)[0].split()
            if not w:
                continue
            if w[0] == "house":
                case["house"] = {"region": w[1], "house": int(w[2]), "faction": w[3], "name": " ".join(w[5:]),
                                 "ruleset": 1, "rulesets": [int(r) for r in w[4].split(",")]}
            elif w[0] in ("days", "generated"):
                case[w[0]] = int(w[1])
            elif w[0] == "snapshots":
                for minutes in range(int(w[1]), int(w[2]) + 1, int(w[3])):
                    case["snapshots"][minutes] = int(w[4])
            elif w[0] == "every":
                for minutes in range(int(w[2]), int(w[3]) + 1, int(w[4])):
                    case["records"].setdefault(minutes, {})[w[1]] = record(minutes, *(int(v) for v in w[5:]))
            elif w[0] == "pack":
                case["pack"].append(line[len("pack "):])
            elif w[0] == "reads":
                case["reads"].append(w[1:])
            else:
                raise ValueError("unknown line: " + line)
    return case


def rows_of(case):
    return [(seconds(m), ";".join("%s|%s" % r for r in case["records"].get(m, {}).items()))
            for m in sorted(case["snapshots"])]


def build(case, days=None, generated=None, rows=None):
    heads = [(seconds(m), n) for m, n in sorted(case["snapshots"].items())]
    return feed.build_pack(case["house"], heads, iter(rows if rows is not None else rows_of(case)),
                           days or case["days"], generated or seconds(case["generated"]))


def items_of(case, **options):
    return feed.check_pack(build(case, **options)[0])["items"]


class FixtureTest(unittest.TestCase):
    def setUp(self):
        self.case = load_case()

    def test_the_pack_is_the_fixtures(self):
        self.assertEqual(build(self.case)[0].split("\n"), self.case["pack"] + [""])

    def test_a_reader_gets_the_week_the_24_scans_and_the_8_hours(self):
        pack = feed.check_pack("\n".join(self.case["pack"]) + "\n", seconds(self.case["generated"]))
        today = pack["head"]["day"]
        seen = set()
        for key, what, *values in self.case["reads"]:
            item = pack["items"][key]
            seen.add(what)
            if what == "week":
                self.assertEqual({today - d: v[0] for d, v in ((today - day, v) for day, v in item["days"].items()
                                                               if day < today)},
                                 {today - int(d): int(p) for d, p in (v.split("=") for v in values)}, key)
            elif what == "usual":
                self.assertEqual((item["recent"]["scans"], item["recent"]["usual"]), tuple(map(int, values)), key)
            elif what == "ref":
                self.assertEqual(item["recent"]["ref"], int(values[0]), key)
            elif what == "now":
                self.assertEqual(item["now"], tuple(map(int, values)), key)
        self.assertEqual(seen, {"week", "usual", "ref", "now"})
        # the week needs 3 days, the usual price 24 scans, the material's floor the average itself
        self.assertGreaterEqual(len([d for d in pack["items"]["2589"]["days"] if d < today]), 3)
        self.assertGreaterEqual(pack["items"]["2589"]["recent"]["scans"], 24)

    def test_an_item_gone_has_no_newest_price(self):
        self.assertIsNone(items_of(self.case)["4306"]["now"])


class DaysTest(unittest.TestCase):
    """The number of days is one setting"""

    def setUp(self):
        self.case = load_case()

    def test_two_days(self):
        pack = feed.check_pack(build(self.case, days=2)[0])
        self.assertEqual(pack["head"]["days"], 2)
        self.assertEqual(sorted(pack["items"]["2589"]["days"]), [98, 99, 100])

    def test_never_data_older_than_30_days(self):
        case = {"house": self.case["house"], "snapshots": {}, "records": {}}
        for m in range(60 * DAY, 100 * DAY + 12 * HOUR + 1, 3 * HOUR):
            case["snapshots"][m] = 1000
            case["records"][m] = {"2589": record(m, 100, 10, 10, 10, 100)}
        generated = seconds(100 * DAY + 12 * HOUR + 10)
        pack = feed.check_pack(build(case, days=99, generated=generated)[0], generated)
        # 30 days before day 100, 12:10 is day 70, 12:10: day 71 is the first whose data is all younger
        self.assertEqual(min(pack["items"]["2589"]["days"]), 71)
        self.assertEqual(pack["head"]["days"], 29)

    def test_a_pack_that_grew_old_is_refused(self):
        text = build(self.case)[0]
        feed.check_pack(text, seconds(self.case["generated"]))
        with self.assertRaisesRegex(ValueError, "older than 30 days"):
            feed.check_pack(text, seconds(self.case["generated"] + 24 * DAY))


class BrokenInputTest(unittest.TestCase):
    """A broken input never gets into a pack: the pack is built without it, or not at all"""

    def setUp(self):
        self.case = load_case()

    def change(self, minutes, key, text):
        self.case["records"].setdefault(minutes, {})[key] = text

    def test_a_cut_short_snapshot_is_left_out(self):
        # day 99, 10:00: an answer with half the auctions, in which everything looks cheap and sold
        at = 99 * DAY + 10 * HOUR
        self.case["snapshots"][at] = 500
        self.change(at, "2589", record(at, 1, 1, 1, 1, 1, 999))
        text, info = build(self.case)
        self.assertEqual(info["snapshots_left_out"], 1)
        self.assertEqual(feed.check_pack(text)["items"]["2589"]["days"][99], (100, 100, 5))

    def test_after_a_snapshot_left_out_an_item_waits_for_its_next_record(self):
        at = 99 * DAY + 10 * HOUR
        self.case["snapshots"][at] = 500
        # its record at 12:00 comes next: 10:00 (left out) and 11:00 are not counted for it, 22 of 24 stay
        scans = items_of(self.case)["2589"]["recent"]["scans"]
        self.assertEqual(scans, 72 - 2)

    def test_a_house_that_shrank_for_good_goes_on_after_two_days(self):
        heads = [(seconds(h * HOUR), 1000 if h < 5 else 300) for h in range(60)]
        usable = feed.usable_snapshots(heads)
        self.assertEqual(usable[:6], [seconds(h * HOUR) for h in range(5)] + [seconds(53 * HOUR)])

    def test_a_day_without_enough_snapshots_is_no_day(self):
        for hour in range(5, 24):  # day 98 keeps 5 of its 24 snapshots
            del self.case["snapshots"][98 * DAY + hour * HOUR]
        days = items_of(self.case)["2589"]["days"]
        self.assertNotIn(98, days)
        self.assertEqual(sorted(days), [96, 97, 99, 100])

    def test_values_out_of_range_are_left_out(self):
        at = 100 * DAY + 11 * HOUR
        for bad in (record(at, 10 ** 11 + 1, 200, 40, 60, 10 ** 11 + 2),   # more gold than there is
                    record(at, 160, 10 ** 9 + 1, 40, 60, 170),             # units
                    record(at, 160, 200, 40, 60, 170, 10 ** 9 + 1),        # bought
                    record(at, 160, 200, 201, 201, 170),                   # more units near the price than listed
                    record(at, 160, 200, 40, 60, 150),                     # a median under the cheapest
                    "r1,-5,5,1,5,5,5", "r1,4g,5k,1,14,1o,?!"):
            self.case["records"].pop(at, None)
            self.change(at, "2589", bad)
            text, info = build(self.case)
            item = feed.check_pack(text)["items"]["2589"]
            self.assertEqual(info["bad_records"], 1, bad)
            # what it is now nobody knows: no newest price, and the hours before keep theirs (2 at 160, 100 before)
            self.assertIsNone(item["now"], bad)
            self.assertEqual(item["recent"]["scans"], 70, bad)

    def test_a_key_that_is_no_item(self):
        at = 100 * DAY
        one = record(at, 5, 5, 5, 5, 5)
        for entry in ("0|" + one, "x|" + one, "|" + one, "99999999|" + one, "-5|" + one, "1", "1|", "1|" + one[1:]):
            rows = [(t, recs + (";" + entry if t == seconds(at) else "")) for t, recs in rows_of(self.case)]
            text, info = build(self.case, rows=rows)
            self.assertEqual(info["bad_records"], 1, entry)
            self.assertEqual(sorted(feed.check_pack(text)["items"]), ["2589", "4306", "7005"], entry)

    def test_nothing_to_build_from(self):
        with self.assertRaisesRegex(ValueError, "no usable snapshot"):
            feed.build_pack(self.case["house"], [], iter(()), 7, seconds(self.case["generated"]))


class BudgetTest(unittest.TestCase):
    def test_the_part_that_grew_is_named(self):
        case, budget = load_case(), feed.PACK_BUDGET
        try:
            for part in ("now", "72h", "days"):
                feed.PACK_BUDGET = {**budget, part: 1}
                with self.assertRaisesRegex(ValueError, 'eu-110 over its budget: the part "%s"' % part):
                    build(case)
        finally:
            feed.PACK_BUDGET = budget

    def test_the_days_budget_is_per_day(self):
        """So the number of days stays one setting: a house that fits with 2 days fits with 14 and with 29"""
        case, budget = {"house": load_case()["house"], "snapshots": {}, "records": {}}, feed.PACK_BUDGET
        for m in range(70 * DAY, 100 * DAY + 12 * HOUR + 1, 3 * HOUR):
            case["snapshots"][m] = 1000
            case["records"][m] = {str(key): record(m, 100, 10, 10, 10, 100, 1) for key in range(1, 21)}
        generated = seconds(100 * DAY + 12 * HOUR + 10)
        try:
            for days in (2, 14, 29):
                size = build(case, days, generated)[1]["size"]["days"]
                feed.PACK_BUDGET = {**budget, "days": -(-size // (days + 1))}
                build(case, days, generated)
                feed.PACK_BUDGET = {**budget, "days": size // (days + 1) - 1}
                with self.assertRaisesRegex(ValueError, 'the part "days" .* %d full days' % days):
                    build(case, days, generated)
                feed.PACK_BUDGET = budget
        finally:
            feed.PACK_BUDGET = budget


class CheckTest(unittest.TestCase):
    """The format's own check: anything the format does not have is refused"""

    def test_refused(self):
        good = "\n".join(load_case()["pack"]) + "\n"
        feed.check_pack(good)
        for name, old, new in (
                ("cut short", "rs,rs\n", "rs,"),
                ("another version", "v=1|", "v=2|"),
                ("no source", "|source=Blizzard Battle.net API", ""),
                ("another source", "Blizzard Battle.net", "Somebody"),
                ("a header that breaks out", "Alliance Auction House", "Alliance]==]"),
                ("a line missing", "4306||z,3uw,a,3uw,3uw|;;3uw,3uw;3uw,3uw\n", ""),
                ("items out of order", "7005|", "705|"),
                ("Lua in a line", "7005|rs,1,1e", "7005|]]os()"),
                ("a number too many", "|rs,1,1e|", "|rs,1,1e,1|"),
                ("more near the price than listed", "|rs,1,1e|", "|rs,1f,1e|"),
                ("a lowest price over the average", "|3a,2s,5;", "|3a,3b,5;"),
                ("more days than named", "days=7", "days=3"),
                ("another day", "day=100", "day=101")):
            self.assertEqual(good.count(old), 1, name)
            with self.assertRaises(ValueError, msg=name):
                feed.check_pack(good.replace(old, new))


class GuardTest(unittest.TestCase):
    """process_snapshot's guard against a cut short answer, and the way out of it"""

    def setUp(self):
        logging.disable(logging.CRITICAL)
        self.addCleanup(logging.disable, logging.NOTSET)

    @staticmethod
    def auctions(n):
        items = [{"item": {"id": 1}, "quantity": 1, "buyout": 100, "time_left": "LONG"}] * (n - 1)
        return items, [{"item": {"id": 2}, "quantity": 1, "unit_price": 5, "time_left": "LONG"}]

    def test_a_smaller_answer_waits_two_days(self):
        state, start = {}, seconds(DAY)
        self.assertIsNotNone(feed.process_snapshot(state, *self.auctions(100), start, start, 4))
        for hours in (1, 48):
            t = start + hours * 3600
            self.assertIsNone(feed.process_snapshot(state, *self.auctions(50), t, t, 4), hours)
        t = start + 49 * 3600
        snapshot = feed.process_snapshot(state, *self.auctions(50), t, t, 4)
        self.assertEqual((snapshot["n"], snapshot["sold"], snapshot["gap"]), (50, 0, 0))  # nothing counts as sold

    def test_an_empty_answer_never_counts(self):
        state, start = {}, seconds(DAY)
        feed.process_snapshot(state, *self.auctions(100), start, start, 4)
        self.assertIsNone(feed.process_snapshot(state, [], [], start + 10 ** 6, start + 10 ** 6, 4))


if __name__ == "__main__":
    unittest.main()
