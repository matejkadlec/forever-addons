#!/usr/bin/env python3
"""The feed server's several auction houses (FRV-815, services/forever-market-feed/server.py): which houses it finds,
what one that fails does to the others, when each is asked, and what the API answers. Without a database and without
the driver: the stores are kept in memory. Standard library only; run from anywhere (tests/run.sh)."""
import copy
import json
import logging
import os
import sys
import types
import unittest
import urllib.error
from contextlib import contextmanager
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "services", "forever-market-feed"))
if "psycopg" not in sys.modules:
    driver = types.ModuleType("psycopg")
    driver.OperationalError = type("OperationalError", (Exception,), {})
    driver.errors = types.SimpleNamespace(UndefinedTable=type("UndefinedTable", (Exception,), {}))
    driver.connect = mock.Mock(side_effect=AssertionError("no test may reach a database"))
    sys.modules["psycopg"] = driver

import feed  # noqa: E402
import server  # noqa: E402

NAMES = {110: "Alliance Auction House", 113: "Horde Auction House", 116: "Blackwater Auction House"}
START = 1797440570


def auctions(n):
    return [{"item": {"id": 25}, "quantity": 1, "buyout": 100 + i, "time_left": "LONG"} for i in range(n)]


class FakeApi:
    """The answers of one region: rulesets {ruleset: [house IDs]}, auctions {house: count}, broken paths"""

    def __init__(self, region, rulesets, sizes):
        self.region, self.rulesets, self.sizes = region, rulesets, sizes
        self.broken, self.asked, self.t = set(), [], START

    def get(self, path, since=None):
        self.asked.append(path)
        if any(part in path for part in self.broken):
            raise urllib.error.URLError("no answer")
        if path == "/data/wow/ruleset/index":
            return {"rulesets": [{"id": r} for r in self.rulesets]}, self.t
        parts = path.strip("/").split("/")  # data wow ruleset <id> auctions [<house> [commodities]]
        if len(parts) == 5:
            return {"auctions": [{"id": h, "name": NAMES[h]} for h in self.rulesets[int(parts[3])]]}, self.t
        if len(parts) == 6 and since and since >= self.t:
            raise feed.NotModified()
        n = self.sizes[int(parts[5])]
        if len(parts) == 7:
            return {"auctions": [{"item": {"id": 40}, "quantity": 5, "unit_price": 7, "time_left": "LONG"}] * n}, self.t
        return {"auctions": auctions(n), "commodities": {"href": path + "/commodities"}}, self.t


class MemoryStore:
    saved = {}      # {(region, house): {"state", "snapshots", "keep_days"}}, both kinds of store
    broken = set()  # houses whose save fails

    def __init__(self, kind):
        self.kind = kind

    @contextmanager
    def open(self, house):
        yield self

    def load(self, conn, house):
        return copy.deepcopy(self.saved.get(server.key_of(house), {}).get("state", {}))

    def save(self, conn, house, snapshot, state, keep_days):
        if server.key_of(house) in self.broken:
            raise RuntimeError("disk full")
        entry = self.saved.setdefault(server.key_of(house), {"snapshots": []})
        entry.update(state=copy.deepcopy(state), keep_days=keep_days, kind=self.kind)
        if snapshot:
            entry["snapshots"].append(snapshot)

    def heads(self, conn, house, since):
        return [(s["t"], s["n"]) for s in self.saved[server.key_of(house)]["snapshots"] if s["t"] >= since]

    def records(self, conn, house, since):
        return ((s["t"], s["recs"]) for s in self.saved[server.key_of(house)]["snapshots"] if s["t"] >= since)


class HouseTest(unittest.TestCase):
    def setUp(self):
        MemoryStore.saved, MemoryStore.broken = {}, set()
        self.eu = FakeApi("eu", {15: [110, 113, 116], 1: [110, 113, 116]}, {110: 20, 113: 10, 116: 0})
        self.us = FakeApi("us", {1: [110, 113]}, {110: 30, 113: 5})
        self.packs, self.forgotten = {}, []
        houses = lambda: MemoryStore("houses")  # noqa: E731
        houses.forget = self.forgotten.append
        houses.packs_made = lambda: {}
        houses.save_pack = lambda house, t, generated, items, pack: self.packs.update({server.key_of(house): pack})
        for patch in (mock.patch.object(server, "OwnStore", lambda: MemoryStore("own")),
                      mock.patch.object(server, "HouseStore", houses),
                      mock.patch.object(server, "migrate_houses"),
                      mock.patch.object(server.time, "time", lambda: self.eu.t + 60)):
            patch.start()
            self.addCleanup(patch.stop)
        logging.disable(logging.CRITICAL)
        self.addCleanup(logging.disable, logging.NOTSET)

    def collector(self, **settings):
        own = {"region": "eu", "ruleset": 1, "house": 110, "name": NAMES[110], "faction": "Alliance",
               "bucket": "Realm-Alliance", "href": "/data/wow/ruleset/1/auctions/110"}
        return server.Collector(own, {"eu": self.eu, "us": self.us}, {
            "record_hours": 4, "interval": 1800, "keep_days": 30, "regions": ["us", "eu"], "skip": set(),
            "pack_days": 7, "pack_hours": 3, "houses_keep_days": 9, **settings})


class DiscoverTest(HouseTest):
    def test_a_house_every_ruleset_lists_is_one_house(self):
        found = server.discover_houses(self.eu, {})
        self.assertEqual(sorted(found), [110, 113, 116])
        self.assertEqual((found[113]["ruleset"], found[113]["rulesets"]), (1, [1, 15]))
        self.assertEqual(found[113]["href"], "/data/wow/ruleset/1/auctions/113")
        self.assertEqual([found[h]["faction"] for h in (110, 113, 116)], ["Alliance", "Horde", "Neutral"])

    def test_a_ruleset_that_does_not_answer_drops_no_house(self):
        known = server.discover_houses(self.eu, {})
        self.eu.rulesets[15] = [110]
        self.eu.broken = {"/ruleset/1/auctions/"}
        self.assertEqual(sorted(server.discover_houses(self.eu, known)), [110, 113, 116])

    def test_no_list_at_all_is_an_error(self):
        self.eu.rulesets = {}
        with self.assertRaises(ValueError):
            server.discover_houses(self.eu, {})

    def test_the_settings(self):
        with mock.patch.dict(os.environ, {"FEED_REGIONS": "KR, us,xx", "FEED_SKIP_HOUSES": "eu-116, us-110,what"}):
            self.assertEqual(server.regions_config(), ["us", "kr"])
            self.assertEqual(server.skipped_config(), {("eu", 116), ("us", 110)})
        with mock.patch.dict(os.environ, {"FEED_REGIONS": "none", "FEED_SKIP_HOUSES": ""}):
            self.assertEqual((server.regions_config(), server.skipped_config()), ([], set()))
        with mock.patch.dict(os.environ, {"FEED_REGIONS": ""}):
            self.assertEqual(server.regions_config(), ["us", "eu", "kr", "tw"])


class KeepDaysTest(unittest.TestCase):
    """FRV-1081: Blizzard's API terms allow no data older than 30 days"""

    def test_the_configured_house_is_kept_30_days_by_default(self):
        with mock.patch.dict(os.environ, {}, clear=True):
            self.assertEqual(server.collector_settings()["keep_days"], 30)
        with mock.patch.dict(os.environ, {"FEED_KEEP_DAYS": "14"}, clear=True):
            self.assertEqual(server.collector_settings()["keep_days"], 14)

    def test_the_server_says_the_same(self):
        with open(os.path.join(ROOT, "services", "forever-market-feed", "compose.yml"), encoding="utf-8") as handle:
            self.assertRegex(handle.read(), r'(?m)^ +FEED_KEEP_DAYS: "30"( |$)')


class PassTest(HouseTest):
    def test_every_house_with_auctions_is_stored(self):
        done = self.collector().one_pass()
        self.assertEqual(done, dict.fromkeys([("eu", 110), ("us", 110), ("us", 113), ("eu", 113), ("eu", 116)], True))
        # the same ID in another region is another house; the one without auctions has nothing stored
        self.assertEqual({key: (e["kind"], e["keep_days"], e["snapshots"][0]["n"]) for key, e in MemoryStore.saved.items()},
                         {("eu", 110): ("own", 30, 40), ("us", 110): ("houses", 9, 60), ("us", 113): ("houses", 9, 10),
                          ("eu", 113): ("houses", 9, 20)})

    def test_one_that_fails_does_not_stop_the_others(self):
        for broken_api, broken_store in (({"/auctions/110"}, set()), (set(), {("us", 110)})):
            MemoryStore.saved, MemoryStore.broken = {}, broken_store
            self.us.broken = broken_api
            done = self.collector().one_pass()
            self.assertEqual([key for key, ok in done.items() if not ok], [("us", 110)])
            self.assertEqual(sorted(MemoryStore.saved), [("eu", 110), ("eu", 113), ("us", 113)])

    def test_a_region_that_fails_does_not_stop_the_others(self):
        self.us.broken = {"/ruleset/index"}
        self.assertEqual(sorted(self.collector().one_pass()), [("eu", 110), ("eu", 113), ("eu", 116)])

    def test_the_configured_house_needs_no_houses_database(self):
        server.migrate_houses.side_effect = RuntimeError("no database")
        self.assertEqual(self.collector().one_pass(), {("eu", 110): True})
        self.assertEqual(MemoryStore.saved[("eu", 110)]["snapshots"][0]["n"], 40)

    def test_only_the_configured_house(self):
        self.assertEqual(self.collector(regions=[]).one_pass(), {("eu", 110): True})
        self.assertFalse(server.migrate_houses.called)

    def test_a_short_answer_is_skipped_in_its_house_alone(self):
        collector = self.collector()
        collector.one_pass()
        for api in (self.eu, self.us):
            api.t += 3600
        self.us.sizes[110] = 15  # half of what it was
        collector.one_pass()
        self.assertEqual({key: len(e["snapshots"]) for key, e in MemoryStore.saved.items()},
                         {("eu", 110): 2, ("us", 110): 1, ("us", 113): 2, ("eu", 113): 2})

    def test_unchanged_is_asked_once_with_its_time(self):
        collector = self.collector()
        collector.one_pass()
        self.us.asked.clear()
        collector.one_pass()
        self.assertEqual([p for p in self.us.asked if "/auctions/1" in p],
                         ["/data/wow/ruleset/1/auctions/110", "/data/wow/ruleset/1/auctions/113"])  # no commodities


class ListTest(HouseTest):
    def test_new_and_gone_houses(self):
        collector = self.collector()
        collector.refresh(0)
        self.assertEqual(sorted(collector.houses), [("eu", 110), ("eu", 113), ("eu", 116), ("us", 110), ("us", 113)])
        self.us.rulesets = {1: [110, 116]}
        collector.refresh(100)
        self.assertEqual(sorted(collector.houses), [("eu", 110), ("eu", 113), ("eu", 116), ("us", 110), ("us", 116)])
        self.assertEqual(sorted(collector.due), sorted(collector.houses))
        # what is past its days goes for every house, listed or not
        self.assertEqual(self.forgotten[-1], self.eu.t + 60 - 9 * 86400)

    def test_the_configured_house_stays_when_the_api_does_not_list_it(self):
        self.eu.rulesets = {1: [113]}
        collector = self.collector()
        collector.refresh(0)
        self.assertIn(("eu", 110), collector.houses)

    def test_a_house_left_out(self):
        collector = self.collector(skip={("us", 110)})
        collector.refresh(0)
        self.assertNotIn(("us", 110), collector.houses)

    def test_the_calls_are_spread_over_the_interval(self):
        collector = self.collector()
        collector.refresh(1000)
        due = sorted(d for key, d in collector.due.items() if key != ("eu", 110))
        self.assertEqual(due, [1000, 1450, 1900, 2350])

    def test_a_failed_house_is_asked_again_in_5_minutes(self):
        collector, clock, runs = self.collector(), [0.0], []
        self.us.broken = {"/auctions/110"}

        class Stop:
            def is_set(self):
                return clock[0] >= 3600

            def wait(self, seconds):
                clock[0] += seconds
                return self.is_set()

        run = collector.run
        collector.run = lambda key: runs.append((round(clock[0]), key)) or run(key)
        with mock.patch.object(server.time, "monotonic", lambda: clock[0]):
            collector.loop(Stop())
        self.assertEqual([t for t, key in runs if key == ("eu", 110)], [0, 1800])
        self.assertEqual([t for t, key in runs if key == ("us", 113)], [450, 2250])
        self.assertEqual([t for t, key in runs if key == ("us", 110)], list(range(0, 3600, 300)))


class PackTest(HouseTest):
    def test_every_house_gets_its_pack_and_not_every_hour(self):
        collector = self.collector()
        collector.one_pass()
        # the configured house comes before the houses' database is ready: its pack follows with its next snapshot
        self.assertEqual(sorted(self.packs), [("eu", 113), ("us", 110), ("us", 113)])
        for hours in (1, 2):
            self.eu.t = self.us.t = START + hours * 3600
            collector.one_pass()
        head = {key: feed.check_pack(pack)["head"] for key, pack in self.packs.items()}
        self.assertEqual({key: h["t"] for key, h in head.items()},
                         {("eu", 110): START + 3600, ("eu", 113): START, ("us", 110): START, ("us", 113): START})
        self.assertEqual((head[("eu", 113)]["region"], head[("eu", 113)]["faction"], head[("eu", 113)]["rulesets"]),
                         ("eu", "Horde", "1,15"))
        self.assertNotIn("Realm-Alliance", self.packs[("eu", 110)])  # nothing of the maintainer's own realm bucket
        self.eu.t = self.us.t = START + 3 * 3600
        collector.one_pass()
        self.assertEqual(feed.check_pack(self.packs[("us", 110)])["head"]["t"], START + 3 * 3600)

    def test_a_pack_over_its_budget_leaves_the_one_before(self):
        collector = self.collector(pack_hours=0)
        collector.one_pass()
        before = dict(self.packs)
        self.eu.t = self.us.t = START + 3600
        with mock.patch.object(feed, "PACK_BUDGET", {"now": 1, "72h": 1, "days": 1}):
            self.assertTrue(all(collector.one_pass().values()))
        self.assertEqual(self.packs, before)
        self.assertEqual(len(MemoryStore.saved[("us", 110)]["snapshots"]), 2)  # the snapshot is stored all the same


class AnswerTest(unittest.TestCase):
    """What the API answers, without a socket"""

    def ask(self, path, token="t" * 24, packs_token=""):
        handler = server.Handler.__new__(server.Handler)
        handler.packs_token = packs_token
        handler.path, handler.command, handler.token = path, "GET", "t" * 24
        handler.headers = {"Authorization": "Bearer " + token}
        handler.send_json = lambda code, payload: answers.append((code, payload))
        answers = []
        handler.do_GET()
        return answers[0]

    def test_packs(self):
        with mock.patch.object(server, "packs_data", lambda: {"packs": []}), \
                mock.patch.object(server, "pack_data", lambda region, house: {"house": house} if house == 110 else None):
            self.assertEqual(self.ask("/v1/packs"), (200, {"packs": []}))
            self.assertEqual(self.ask("/v1/pack?region=eu&house=110"), (200, {"house": 110}))
            self.assertEqual(self.ask("/v1/pack?region=eu&house=1")[0], 404)
            for query in ("", "?region=eu", "?region=xx&house=110", "?region=eu&house=x"):
                self.assertEqual(self.ask("/v1/pack" + query)[0], 400, query)
            for path in ("/v1/packs", "/v1/pack?region=eu&house=110"):
                self.assertEqual(self.ask(path, "wrong")[0], 401, path)

    def test_the_packs_token_reads_the_packs_alone(self):
        packs = "p" * 24
        with mock.patch.object(server, "packs_data", lambda: {"packs": []}), \
                mock.patch.object(server, "pack_data", lambda region, house: {"house": house}):
            for path in ("/v1/packs", "/v1/pack?region=eu&house=110"):
                self.assertEqual(self.ask(path, packs, packs)[0], 200, path)
                self.assertEqual(self.ask(path, packs_token=packs)[0], 200, path)  # the PC's token still does
                self.assertEqual(self.ask(path, packs)[0], 401, path)  # not set on the server
                self.assertEqual(self.ask(path, "")[0], 401, path)  # no token never matches an unset one
        for path in ("/v1/status", "/v1/feed?since=0", "/v1/packs/", "/v1/else"):
            self.assertEqual(self.ask(path, packs, packs)[0], 401, path)

    def test_a_short_packs_token_is_not_accepted_and_stops_nothing(self):
        for given, accepted in (("", ""), ("p" * 23, ""), ("p" * 24, "p" * 24)):
            stub = types.SimpleNamespace(server_address=("", 8080), serve_forever=lambda: None)
            with mock.patch.dict(os.environ, {"FEED_API_TOKEN": "t" * 24, "FEED_PACKS_TOKEN": given}), \
                    mock.patch.object(server, "ThreadingHTTPServer", lambda *_: stub), \
                    mock.patch.object(server.signal, "signal"), \
                    mock.patch.object(server.Handler, "token", ""), mock.patch.object(server.Handler, "packs_token", ""):
                self.assertEqual(server.serve(), 0)
                self.assertEqual((server.Handler.token, server.Handler.packs_token), ("t" * 24, accepted))

    def test_the_pcs_answers_read_the_configured_houses_tables_alone(self):
        asked = []
        state = {"prev": {"t": START, "fp": {"25": "?:1:2s:2"}, "gear": {}}, "variants": ["25"]}
        meta = {"region": "eu", "ruleset": 1, "house": 110, "name": NAMES[110], "faction": "Alliance", "bucket": "R-A"}

        class Connection:
            def execute(self, sql, values=()):
                asked.append(sql)
                rows = [(START, 60, 40, 2, 1, "25|r1,2s")] if "from feed_snapshot" in sql else None
                one = (110, server.gzip.compress(json.dumps(state).encode()), meta, START)
                return types.SimpleNamespace(fetchone=lambda: one, fetchall=lambda: rows)

        @contextmanager
        def connect(**options):
            self.assertEqual(options, {})  # never the houses' database
            yield Connection()

        server.psycopg.IsolationLevel = types.SimpleNamespace(REPEATABLE_READ=1)
        with mock.patch.object(server, "connect", connect):
            data = server.feed_data(0, START + 60)
        self.assertEqual(data, {"house": meta, "last": state["prev"], "variants": ["25"], "snapshots": [
            {"t": START, "gap": 60, "n": 40, "items": 2, "sold": 1, "recs": "25|r1,2s"}]})
        self.assertFalse([sql for sql in asked if "house_" in sql])


if __name__ == "__main__":
    unittest.main()
