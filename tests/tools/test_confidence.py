#!/usr/bin/env python3
"""tools/fm_analyze.py's `confidence` (FRV-1026), the Confidence of FRV-1020 measured again on closed listings: the constants
read from trade/Confidence.lua, the port of FM.ConfidenceOf on tests/fixtures/confidence_cases.txt, which
tests/foreverfreemarket/confidence_test.lua holds the Lua function to, what a small made-up save tells of a post, and one
row of every table. Standard library only; run from the repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import math
import os
import re
import shutil
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addons", "ForeverFreeMarket")
FIXTURE = os.path.join(ROOT, "tests", "fixtures", "confidence_cases.txt")
PRICES = os.path.join(ROOT, "tests", "fixtures", "list_price_cases.txt")


def load_tool():
    spec = importlib.util.spec_from_file_location("fm_analyze", os.path.join(ADDON, "tools", "fm_analyze.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()
C = fa.confidence_constants(ADDON)
DAY = 1440
NOW = 364 * DAY + 11 * 60   # 11:00 UTC on 30 December 2026: midday of one local day in Europe and in UTC


def b36(n):
    """Own encoder, so the lines do not reuse the code under test"""
    digits, s, n = "0123456789abcdefghijklmnopqrstuvwxyz", "", int(n)
    while True:
        n, rest = divmod(n, 36)
        s = digits[rest] + s
        if n == 0:
            return s


def lua(v):
    """a value as the client writes it into a SavedVariables file"""
    if isinstance(v, dict):
        return "{ %s }" % ", ".join('["%s"] = %s' % (k, lua(x)) for k, x in v.items())
    if isinstance(v, list):
        return "{ %s }" % ", ".join(lua(x) for x in v)
    return '"%s"' % v if isinstance(v, str) else repr(v)


def deep(ago, price, sold=0, new=0, ladder="", qty=1000):
    """an hourly scan `ago` minutes before now: `sold` units bought at the cheapest price, `new` auctions listed at it"""
    f = [""] * 22
    f[0], f[1], f[2], f[3] = "r" + b36(NOW - ago), b36(price), b36(qty), b36(qty)
    f[8], f[9], f[10], f[14], f[15] = b36(60), b36(sold), b36(sold), b36(new), b36(price) if new else ""
    f[16], f[21] = ladder, b36(sold)
    return ",".join(f)


def post(ago, key, units, price, kind, hours=8):
    return ",".join([b36(NOW - ago), "Tester", key, b36(units), b36(price), {2: "1", 8: "2", 24: "3"}[hours], kind, ""])


def mail(ago, key, units, total):
    t = b36(NOW - ago)
    return ",".join([t, "Tester", "seller", "item:" + key, "", b36(units), b36(total), "1", "0", "0", t])


def plan(ago, key, rank, *price):
    """a plan line; price: the pick's price and its Confidence in percent (since 1.259)"""
    f = [b36(NOW - ago), "Tester", key, "craft", "1", "10000", "9000", "80", str(rank), "", "", "optimized", ""]
    return ",".join(f + [str(x) for x in price])


# Items 100 and 101: 2g each, bought for 1g; an hourly scan with one sale, every other one with an answer, 3 units of others
# at the price. Commodity 200: 1s each, 50 sold an hour. Its 60 listings bring nothing, one every 90 minutes
HOURS = range(0, 144)
ITEM = ";".join(deep(60 * h, 20000, 1, 1 - h % 2, "%s:3:1/%s:7:1" % (b36(20000), b36(22000)), 10) for h in reversed(HOURS))
GOODS = ";".join(deep(60 * h, 100, 50) for h in reversed(HOURS))
POSTS = ([post(100 * 60 - 90 * n, "200", 2, 100, "c") for n in range(60)]
         + [post(50 * 60 + 30, "100", 1, 20000, "i"), post(40 * 60 + 30, "100", 1, 20000, "i"),
            post(30 * 60 + 30, "101", 1, 20000, "i"), post(30 * 60 + 25, "100", 2, 20000, "i"),
            post(30 * 60 + 20, "100", 1, 20000, "i", 2)])
EXPIRED = [",".join([b36(NOW - 100 * 60 + 90 * n + 485), "Tester", "mexpired", "item:200 (2)"]) for n in range(60)]
MAILS = [mail(39 * 60, "100", 1, 20000), mail(29 * 60, "100", 1, 20000)]


def realm(**more):
    r = {"scans": ["r" + b36(NOW)], "names": {k: "item:" + k for k in ("100", "101", "200")},
         "items": {"100": {"d": ITEM}, "101": {"d": ITEM}, "200": {"d": GOODS}},
         "posts": sorted(POSTS, key=lambda line: int(line.split(",")[0], 36)), "invoices": MAILS, "events": EXPIRED,
         "owned": {"Tester": {"t": fa.EPOCH + NOW * 60, "list": "", "v": 2}},
         "buys": ["%d,%s,10,100000" % (fa.EPOCH + (NOW - 60 * 60) * 60, key) for key in ("100", "101")]}
    r.update(more)
    return r


class SaveTest(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.folder)

    def save(self, r, name="ForeverFreeMarket.lua", ago=0):
        path = os.path.join(self.folder, name)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("ForeverMarketDB = %s\n" % lua({"realms": {"Realm": r}}))
        os.utime(path, (fa.EPOCH + (NOW - ago) * 60,) * 2)
        return path

    def run_command(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa.main(["confidence"] + list(argv))
        return out.getvalue()


class ListPriceTest(unittest.TestCase):
    def test_shared_cases(self):
        """confidence_prices on tests/fixtures/list_price_cases.txt, which the Lua tests hold FM.ConfidencePrices to"""
        count = 0
        with open(PRICES, encoding="utf-8") as fh:
            lines = [line.split() for line in fh if line.startswith("case ")]
        for words in lines:
            w = dict(x.split("=", 1) for x in words[2:] if "=" in x)
            num = {k: None if v == "none" else float(v) for k, v in w.items() if k != "ladder" and v not in ("fair", "pays")}
            ladder = [] if w["ladder"] == "none" else [tuple(int(x) for x in level.split("x")) for level in w["ladder"].split("/")]
            market = {k: num[k] for k in ("perDay", "usual", "bought", "answers")}
            market["commodity"] = w["commodity"] == "1"
            got = fa.confidence_prices(market, int(w["units"]), num["cost"], ladder, C, {h: num["d%d" % h] for h in (2, 8, 24)},
                                       num["floor"], 24, int(w["least"]))
            with self.subTest(words[1]):
                self.assertEqual(got is None, words[-1] == "nothing")
                for h in (2, 8, 24) if got else ():
                    self.assertEqual(str(got[h].get("price") or got[h]["why"]), w["p%d" % h])
                    self.assertAlmostEqual(got[h].get("chance") or 0, num["c%d" % h] or 0, places=6)
                    if got[h].get("price"):
                        self.assertAlmostEqual(got[h]["gain"], num["g%d" % h], places=2)
                # a shorter question gives the same line (`flips` asks for 8 hours only)
                if got:
                    short = fa.confidence_prices(market, int(w["units"]), num["cost"], ladder, C,
                                                 {h: num["d%d" % h] for h in (2, 8)}, num["floor"], 8, int(w["least"]))
                    self.assertEqual(sorted(short), [2, 8])
                    self.assertEqual(short[8], got[8])
            count += 1
        self.assertGreaterEqual(count, 40)


class ConstantsTest(unittest.TestCase):
    def test_read_from_the_addon(self):
        self.assertIsNotNone(C)
        self.assertEqual(C["VIEW_AGE"], 90 * 60)
        self.assertEqual(C["UNSOLD_DAYS"], 3 * DAY)
        self.assertEqual((C["NEAR"], C["MARK_FULL"], C["MARK_GONE"]), (1.02, 24, 72))
        with open(os.path.join(ADDON, "trade", "Confidence.lua"), encoding="utf-8") as fh:
            text = fh.read()
        # every constant of the two tables is one the port reads: a new term cannot come in unnoticed
        for kind, name in (("i", "ITEM"), ("c", "COMMODITY")):
            block = re.sub(r"--[^\n]*", "", re.search(r"^local %s = \{\n(.*?)^\}" % name, text, re.M | re.S).group(1))
            used = {"start", "load", "over", "unknown", "h2", "h24"} | (
                {"race", "overMax", "unsold", "gain", "loss", "noCost", "view", "ahead"} if kind == "i" else set())
            self.assertEqual(set(re.findall(r"(\w+)\s*=", block)), used, name)
            self.assertEqual(set(C[kind]), used, name)

    def test_a_missing_file_or_constant_reads_as_none(self):
        with open(os.path.join(ADDON, "trade", "Confidence.lua"), encoding="utf-8") as fh:
            text = fh.read()
        with open(os.path.join(ADDON, "scan", "AnsweredLog.lua"), encoding="utf-8") as fh:
            log = fh.read()
        with tempfile.TemporaryDirectory() as addon:
            self.assertIsNone(fa.confidence_constants(addon))
            os.mkdir(os.path.join(addon, "trade"))
            os.mkdir(os.path.join(addon, "scan"))
            for name, content in (("trade/Confidence.lua", text), ("scan/AnsweredLog.lua", log.replace("MARK_GONE =", "GONE ="))):
                self.assertIsNone(fa.confidence_constants(addon))   # (a file still missing)
                with open(os.path.join(addon, name), "w", encoding="utf-8") as fh:
                    fh.write(content)
            self.assertIsNone(fa.confidence_constants(addon))
            with open(os.path.join(addon, "scan", "AnsweredLog.lua"), "w", encoding="utf-8") as fh:
                fh.write(log)
            for old, new in (("", ""), ("FLOW_DAYS =", "FLOW ="), ("race =", "raced ="), ("local LEAST, MOST", "local LOW, HIGH")):
                self.assertTrue(old in text, old)
                with open(os.path.join(addon, "trade", "Confidence.lua"), "w", encoding="utf-8") as fh:
                    fh.write(text.replace(old, new) if old else text)
                self.assertEqual(fa.confidence_constants(addon), None if old else C, old)


class PortTest(unittest.TestCase):
    def test_the_cases_shared_with_the_lua_function(self):
        count = 0
        with open(FIXTURE, encoding="utf-8") as fh:
            for line in fh:
                w = line.split("#", 1)[0].split()
                if not w:
                    continue
                f = dict(x.split("=") for x in w[2:])
                i = {k: None if v == "none" else float(v) for k, v in f.items() if k not in ("h2", "h8", "h24")}
                for hours in (2, 8, 24):
                    self.assertAlmostEqual(fa.confidence_of(i, hours, C)[0], float(f["h%d" % hours]), 6, "%s, %dh" % (w[1], hours))
                count += 1
        self.assertGreaterEqual(count, 15)


class InputsTest(SaveTest):
    def test_what_the_save_tells_of_a_post(self):
        m = fa.Market(self.save(realm()))
        book = fa.listings_book(m)
        rows, every, early, untold = fa.confidence_rows(m, fa.ConfidenceData(m), book, C)
        self.assertEqual((len(rows), len(every), early, untold), (65, 65, 0, 0))
        first, second, third, short = [x for x in rows if x["key"] == "100"]
        i = second["i"]
        self.assertEqual((i["units"], i["listed"], i["unsold"], i["usual"], i["cost"], i["under"], i["at"]),
                         (1, 0, 1, 20000, 10000, 0, 3))
        self.assertAlmostEqual(i["perDay"], 24)
        self.assertAlmostEqual(i["bought"], 24)
        self.assertAlmostEqual(i["answers"], 12, delta=0.5)   # (the first scan has none before it)
        self.assertEqual(second["said"], fa.confidence_of(i, 8, C)[0])
        self.assertEqual([x["sold"] for x in (first, second, third, short)], [0, 1, 0.5, 0])
        # the 2h listing 5 minutes after the 8h one is a batch of its own over 2 listed units; the first one is still unsold
        self.assertEqual((third["i"]["unsold"], short["i"]["units"], short["i"]["listed"]), (1, 1, 2))
        self.assertEqual((third["i"]["at"], short["i"]["at"]), (3, 3))   # the scan before them shows none of yours
        goods = [x for x in rows if x["key"] == "200"]
        self.assertEqual((goods[9]["i"]["units"], goods[9]["i"]["listed"], goods[9]["i"]["median"]), (2, 10, 100))
        self.assertAlmostEqual(goods[9]["i"]["perDay"], 1200)

    def rows_of(self, r, *older):
        m = fa.Market(self.save(r))
        return fa.confidence_rows(m, fa.ConfidenceData(m, older), fa.listings_book(m), C)

    def test_a_view_holds_yours_that_were_up_when_it_was_taken(self):
        # the first one ran out 20 minutes after the scan of 33 hours ago, 10 minutes before the second one went up
        ran_out = 33 * 60 - 20
        posts = [post(ran_out + 480, "100", 1, 20000, "i"), post(ran_out - 10, "100", 1, 20000, "i")]
        first, second = self.rows_of(realm(posts=posts, invoices=[]))[0]
        self.assertEqual((first["i"]["at"], second["i"]["at"], second["i"]["listed"]), (3, 2, 0))

    def test_an_item_answered_within_minutes_counts_others_near_the_cheapest_as_under(self):
        # 3 units of others at 2g, 7 at 2g 20s; a post 30:30 hours ago at 2g, or at 1g 99s, 2g 1s, 2g 10s
        def under(ago, price=20000, key="100"):
            sign = ",".join([b36(NOW - ago), key, b36(20000), "1", "5", "", "c"])
            rows = self.rows_of(realm(posts=[post(30 * 60 + 30, "100", 1, price, "i")], invoices=[], answered=[sign]))[0]
            return rows[0]["i"]["under"], rows[0]["i"]["at"], rows[0]["said"]
        post_ago = 30 * 60 + 30
        plain = under(post_ago - 1)   # (a sign after the post)
        self.assertEqual(plain[:2], (0, 3))
        self.assertEqual(under(post_ago + 1, key="101"), plain)
        whole = under(post_ago + 24 * 60)
        self.assertEqual(whole[:2], (3, 0))
        self.assertLess(whole[2], plain[2])
        self.assertEqual(under(post_ago + 48 * 60)[:2], (1.5, 1.5))
        self.assertEqual(under(post_ago + 72 * 60), plain)
        self.assertEqual(under(post_ago + 60, 19900)[:2], (3, 0))   # one step under them is answered as well
        self.assertEqual(under(post_ago + 60, 20100)[:2], (3, 0))   # they are cheaper anyway
        self.assertEqual(under(post_ago + 60, 21000)[:2], (3, 0))   # those at 2g 20s are not near the cheapest

    def test_a_sign_counts_by_what_its_listing_did_not_sell(self):
        # a listing of 2 units 32 hours ago with its sign; a post 30:30 hours ago at the others' 2g (FRV-1358)
        def under(sold):
            ago = 32 * 60
            sign = ",".join([b36(NOW - ago + 5), "100", b36(20000), "2", "5", "", "o"])
            posts = [post(ago, "100", 2, 20000, "i"), post(30 * 60 + 30, "100", 1, 20000, "i")]
            m = fa.Market(self.save(realm(posts=posts, invoices=[], answered=[sign])))
            data, book = fa.ConfidenceData(m), fa.listings_book(m)
            first = book.by_key["100"][0]
            first["sold"], first["times"] = sold, [(first["t"] + 10, sold)]
            return data.mark("100", first["t"] + 90, C, book), data.mark("100", first["t"] + 8 * 60, C, book)
        self.assertEqual(under(2), (0, 0))         # sold out, before its time is over
        self.assertEqual(under(1), (1, 0.5))       # it runs: whole; over: the half that did not sell
        self.assertEqual(under(0), (1, 1))

    def test_a_listing_counts_once_its_character_has_looked_since(self):
        seen = {"Tester": {"t": fa.EPOCH + (NOW - 35 * 60) * 60, "list": "", "v": 2}}
        rows, every, early, untold = self.rows_of(realm(owned=seen, posts=[x for x in POSTS if ",100," in x or ",101," in x]))
        # the one of 40:30 hours ago sold, but its 8 hours ended after the look too
        self.assertEqual((len(rows), len(every), early, untold), (1, 5, 0, 4))
        self.assertEqual([x["told"] for x in every].count(True), 1)
        text = self.run_command(self.save(realm(owned=seen)))
        self.assertIn("more are left out: nothing tells their outcome yet", text)

    def test_a_cost_is_one_known_at_the_post(self):
        def craft(ago, copper):
            return "%d,100,1,,,,300:1:%d" % (fa.EPOCH + (NOW - ago) * 60, copper)

        def cost(*crafts):
            r = realm(buys=[], crafts=list(crafts), posts=[post(30 * 60 + 30, "100", 1, 20000, "i")], invoices=[])
            return self.rows_of(r)[0][0]["i"]["cost"]
        self.assertIsNone(cost(craft(60, 9000)))   # crafted for the first time a day later
        self.assertEqual(cost(craft(60, 9000), craft(100 * 60, 7000), craft(90 * 60, 8000)), 8000)
        self.assertEqual(cost(craft(100 * 60, 7000), craft(40 * 60, 8000)), 8000)

    def test_an_older_copy_tells_the_materials_of_a_recipe(self):
        with open(os.path.join(self.folder, "ForeverArtisan_Smithing.lua"), "w", encoding="utf-8") as fh:
            fh.write('ForeverArtisanSmithingDB = { ["chars"] = { ["Me"] = { ["recipes"] = { { ["itemId"] = 100, '
                     '["makes"] = 1, ["reagents"] = { { ["id"] = 300, ["n"] = 2 } } } } } } }\n')
        r = realm(buys=[], posts=[post(30 * 60 + 30, "100", 1, 20000, "i")], invoices=[])
        self.assertIsNone(self.rows_of(r)[0][0]["i"]["cost"])
        old = self.save(realm(items={"300": {"d": deep(31 * 60, 4000, 1)}}), "older.lua", 1000)
        self.assertEqual(self.rows_of(r, old)[0][0]["i"]["cost"], 8000)

    def test_your_own_answer_and_a_dearer_new_auction_do_not_count(self):
        r = realm(items={"100": {"d": ";".join([deep(180, 1000, 1), deep(120, 1000, 1, 1), deep(60, 1000, 1, 1)])}},
                  posts=[post(90, "100", 1, 1000, "i")])
        data = fa.ConfidenceData(fa.Market(self.save(r)))
        since, until = (fa.EPOCH + (NOW - ago) * 60 for ago in (300, 0))
        self.assertEqual(data.flow("100", since, until), (3, 1, 180))   # the answer 60 minutes ago is your own post
        data.recs["100"][1]["newMin"] = 1001
        self.assertEqual(data.flow("100", since, until), (3, 0, 180))

    def test_a_hole_between_two_copies_is_no_market_without_buyers(self):
        r = realm(items={}, posts=[post(30, "100", 1, 1000, "i")])
        data = fa.ConfidenceData(fa.Market(self.save(r)), [self.save(realm(items={}), "older.lua", 100 * 60)])

        def reach(ago):
            return NOW - (data.reach("100", fa.EPOCH + (NOW - ago) * 60) - fa.EPOCH) / 60
        self.assertEqual([reach(60 * h) / 60 for h in (0, 71, 72, 90, 101, 180)], [72, 72, 72, 90, 172, 180])
        # a daily line tells its day: here the one the hole begins in, up to the records of the newer copy
        data.spans["100"].append((fa.EPOCH + (NOW - 110 * 60) * 60, fa.EPOCH + (NOW - 72 * 60) * 60, True))
        self.assertEqual([reach(60 * h) / 60 for h in (0, 90)], [172, 90])   # (nothing of a post in that day)
        # a file copied later than its data ends tells nothing of the hours between
        old = realm(items={}, scans=["r" + b36(NOW - 100 * 60)], owned={"Tester": {"t": fa.EPOCH + (NOW - 99 * 60) * 60, "list": ""}})
        data = fa.ConfidenceData(fa.Market(self.save(r)), [self.save(old, "copied.lua", 80 * 60)])
        self.assertEqual([reach(60 * h) / 60 for h in (0, 90, 99)], [72, 90, 152])

    def test_a_save_long_after_its_last_scan_tells_only_the_hours_it_kept(self):
        # the last scan and look were 24 hours before the save, which had pruned what was older than 72 hours by then
        r = realm(items={}, scans=["r" + b36(NOW - 24 * 60)], owned={"Tester": {"t": fa.EPOCH + (NOW - 24 * 60) * 60, "list": ""}},
                  posts=[post(75 * 60, "100", 1, 1000, "i"), post(61 * 60, "100", 1, 1000, "i")])
        rows, every, early, untold = self.rows_of(r)
        self.assertEqual((len(rows), early, untold), (1, 1, 0))
        self.assertEqual(rows[0]["t"], NOW - 61 * 60)

    def test_a_post_on_a_day_only_its_own_line_tells_is_left_out(self):
        day = NOW // DAY - 5   # five days ago; posts at 15:00 of that day and 11:00 of the next, no records of either
        line = ",".join(["D" + b36(day), "1", "1", "1", "1", "1", "0", "0", "0", b36(DAY), "", "", "", b36(48), b36(24)])
        posts = [post(NOW - (day * DAY + at), "100", 1, 1000, "i") for at in (15 * 60, DAY + 5)]
        rows, every, early, untold = self.rows_of(realm(items={"100": {"r": line}}, posts=posts))
        self.assertEqual((len(rows), early), (0, 2))   # the second one 5 minutes into a day nothing tells
        line = line + ";" + line.replace("D" + b36(day), "D" + b36(day + 1), 1)
        rows, every, early, untold = self.rows_of(realm(items={"100": {"d": deep(60, 1000), "r": line}},
                                                        posts=[post(NOW - (day + 2) * DAY, "100", 1, 1000, "i")]))
        self.assertEqual((len(rows), early, rows[0]["i"]["perDay"]), (1, 0, 48))

    def test_daily_lines_fill_the_days_without_records(self):
        day, midnight = NOW // DAY, 11 * 60   # minutes since the UTC day began

        def line(ago, bought, answers, gap=DAY):
            return ",".join(["D" + b36(day - ago), "1", "1", "1", "1", "1", "0", "0", "0", b36(gap), "", "", "", b36(bought),
                             b36(answers)])
        # the records begin at 6:00 of yesterday: its line holds the 5 hours before; the day before has only its line
        begin = midnight + 18 * 60
        records = [deep(ago, 1000, 1) for ago in range(begin, -1, -60)]
        lines = [",".join(line(3, 9, 4).split(",")[:13]), line(2, 48, 24), line(1, 10, 5, 300)]
        r = realm(items={"100": {"d": ";".join(records), "r": ";".join(lines)}}, posts=[post(30, "100", 1, 1000, "i")])
        data = fa.ConfidenceData(fa.Market(self.save(r)))
        hours = len(records)

        def flow(days_ago):
            return data.flow("100", fa.EPOCH + (day - days_ago) * 86400, fa.EPOCH + NOW * 60)
        self.assertEqual(flow(7), (48 + 10 + hours, 24 + 5, DAY + 300 + 60 * hours))   # a line of an older version tells none
        self.assertEqual(flow(1), (10 + hours, 5, 300 + 60 * hours))
        self.assertEqual(flow(0)[1], 0)
        # nothing after the post: a line whose day ends later is left out
        self.assertEqual(data.flow("100", fa.EPOCH + (day - 7) * 86400, fa.EPOCH + (day - 2) * 86400 + 3600), (0, 0, 0))
        # an older copy still has the records of the day the newer one tells in its line: they are read, never both
        old = realm(items={"100": {"d": ";".join(deep(begin + 60 * n, 1000, 2) for n in range(30, 0, -1))}})
        data = fa.ConfidenceData(fa.Market(self.save(r)), [self.save(old, "older.lua", 3000)])
        self.assertEqual(data.copies, 2)
        self.assertEqual(flow(1)[:2], (hours + 2 * 5, 0))   # (the scan of midnight tells the hour before it)


class TablesTest(SaveTest):
    def row(self, text, start, nth=0):
        """the cells of the nth line that starts with `start`, after it"""
        lines = [line for line in text.splitlines() if line.startswith(start)]
        self.assertGreater(len(lines), nth, "%s in\n%s" % (start, text))
        return lines[nth][len(start):].split()

    def test_one_row_of_each_table(self):
        plans = [plan(31 * 60, "101", 1, 20000, 10), plan(31 * 60, "100", 2, 20000, 90),
                 plan(41 * 60, "100", 1)]   # (the last one is of a build before 1.259)
        answered = [",".join([b36(NOW - 45 * 60), "100", b36(20000), "1", "5", "0", "o"])]
        text = self.run_command(self.save(realm(plans=plans, answered=answered)))
        self.assertIn("65 closed listings of yours measured", text)

        said = self.row(text, "commodities 8h, all")
        self.assertEqual((said[0], said[1], said[3], said[6]), ("60", "120", "0%", "0%"))
        self.assertEqual(int(said[4]), -int(said[2][:-1]))
        self.assertEqual(self.row(text, "items 8h, all")[:2], ["4", "5"])
        self.assertEqual(self.row(text, "items 2h, all")[:2], ["1", "1"])
        self.assertIn("Not measured, no listing: items 24h, commodities 2h, commodities 24h", text)
        # "Conf." of the older plan's listing, "Sells" and the Confidence on it, then those listed at a planned price
        self.assertEqual([self.row(text, "items, all", n)[2] for n in (0, 3)], ["80%", "50%"])
        self.assertEqual([self.row(text, "items, all", n)[0] for n in range(4)], ["1", "1", "1", "2"])
        # the newest third: 21 of 65
        parts = [self.row(text, "%s, newest third" % part)[0] for part in ("items 8h", "items 2h", "commodities 8h")]
        self.assertEqual(sum(int(n) for n in parts), 21)
        self.assertEqual(self.row(text, "yours of 3 days at the price, not sold out: 1 ")[0], "3")
        self.assertEqual(self.row(text, "price above the week's median: at it or under")[0], "60")
        # the order: the plan put the one that did not sell first; a quarter of the 4g is all of it, its deposit lost
        # by Confidence x profit it is 1g of the other pick's 3g, two of whose listings are one pick
        planned, best = self.row(text, "optimized", 0), self.row(text, "optimized", 1)
        self.assertEqual(planned[:4] + planned[-1:], ["as", "planned", "1", "2", "(+18%)"])
        self.assertEqual([x for x in planned if "%" in x][0], "(-8%)")
        self.assertEqual([x for x in best if "%" in x], ["(+27%)", "(+27%)", "(+18%)"])
        self.assertIn("1 sign on 1 item", text)
        self.assertEqual(self.row(text, "within a day of a sign")[0], "3")
        self.assertEqual(self.row(text, "no sign before it")[0], "1")
        ending = text[text.index("== Off by more than 5 points on 50 listings or more"):]
        self.assertIn("commodities 8h, all: said ", ending)
        self.assertIn("sold 0% (60 listings, ", ending)
        self.assertNotIn("items ", ending)
        self.assertIn("Candidates for a new fit", ending)

    def test_a_save_without_the_new_lines_says_what_it_could_not_measure(self):
        text = self.run_command(self.save(realm(posts=[line for line in POSTS if ",200," not in line])))
        self.assertIn("5 closed listings", text)
        self.assertIn("how far its numbers could be trusted: not measured, no such listing", text)
        self.assertIn("Not measured: the plan log has no line with a price and its Confidence (plans since 1.259)", text)
        self.assertIn("Not measured: the log is empty", text)
        self.assertIn("none: no new fit needed", text)

    def test_a_save_without_a_listing_or_without_records(self):
        self.assertIn("Nothing to measure", self.run_command(self.save(realm(posts=[]))))
        # a save tells the 72 hours before it, also that an item had no auction; 26 listings are over 62 hours old
        text = self.run_command(self.save(realm(items={})))
        self.assertIn("39 closed listings of yours measured", text)
        self.assertIn("26 more are left out", text)
        self.assertEqual(self.row(text, "your units a buyer of 8 hours: buyers not known", 1)[0], "34")
        text = self.run_command(self.save(realm(items={}, posts=[post(63 * 60, "100", 1, 1000, "i")])))
        self.assertIn("Nothing to measure", text)


class RulesTest(unittest.TestCase):
    def test_units_that_came_back_count_for_the_listing_they_were_first_in(self):
        def listing(i, t, n, sold, **over):
            x = {"i": i, "t": t, "finish": t + 480, "char": "Me", "key": "1", "n": n, "sold": sold, "expired": n - sold,
                 "cancelled": 0, "unit": 1000, "dep8": 10, "hours": 8}
            x.update(over)
            return x
        ends = fa.listing_ends([listing(1, 0, 4, 1), listing(2, 500, 5, 5), listing(3, 500 + 8 * DAY, 1, 0)])
        self.assertEqual([ends[i]["n"] for i in (1, 2, 3)], [4, 2, 1])   # 3 of the second one's 5 came back from the first
        self.assertEqual([ends[i]["sold"] for i in (1, 2, 3)], [4, 2, 0])
        self.assertAlmostEqual(ends[1]["back"], 4 * 950)
        self.assertAlmostEqual(ends[1]["deposits"], 30)   # the three that sold later lost one deposit each
        self.assertAlmostEqual(ends[3]["deposits"], 10)

    def test_the_record_of_an_item_follows_its_units(self):
        """as the cases of tests/foreverfreemarket/endrecord_test.lua (FRV-1359)"""
        E = fa.end_constants(os.path.dirname(os.path.dirname(fa.__file__)))
        now = 400000

        def listing(ago, n, sold, cancels=(), char="Me"):
            t = now - ago
            return {"i": -ago, "t": t, "finish": t + 480, "char": char, "n": n, "sold": sold, "unit": 900, "hours": 8,
                    "times": [(t + 30, sold)] if sold else [], "cancels": [t + c for c in cancels],
                    "expired": n - sold - len(cancels) if t + 480 <= now else 0}

        def record(*listings):
            rec = fa.end_record(list(listings), now, lambda x: 1000, E)
            return rec and tuple(None if rec[k] is None else round(rec[k], 2) for k in ("n", "sold", "share", "lost", "price", "lists"))
        self.assertEqual(record(listing(3000, 4, 1), listing(2400, 3, 2), listing(1800, 1, 1)), (4, 4, 1, 1, 0.9, 2))
        self.assertEqual(record(listing(3000, 4, 1)), (4, 1, 0.25, 0.75, 0.9, 1))
        self.assertEqual(record(listing(3000, 4, 1), listing(100, 3, 0))[:3], (4, 1, 0.25))
        self.assertEqual(record(listing(3000, 4, 1), listing(2000, 5, 5))[:2], (6, 6))
        self.assertEqual(record(listing(3000, 4, 0), listing(2000, 4, 4, char="Other"))[:3], (8, 4, 0.52))
        self.assertEqual(record(listing(1000, 4, 0, [5] * 4), listing(990, 4, 0, [10] * 4), listing(970, 4, 4)), (4, 4, 1, 2, 0.9, 1))
        self.assertEqual(record(listing(1000, 4, 0, [60] * 4), listing(900, 4, 4)), (4, 4, 1, 1, 0.9, 2))
        self.assertIsNone(record(listing(1000, 4, 0, [5] * 4)))
        self.assertIsNone(record(listing(3000, 3, 3)))
        self.assertIsNone(record(listing(100, 8, 2)))
        self.assertEqual(record(listing(5 * 1440 + 600, 4, 0), listing(600, 4, 4, char="Other"))[2], 0.67)
        self.assertEqual(record(listing(15 * 1440, 4, 0), listing(600, 4, 4))[:3], (4, 4, 1))

    def test_a_batch_is_an_hour_of_one_item_and_length(self):
        rows = [{"i": n, "t": t, "key": "1", "hours": hours, "n": units}
                for n, (t, hours, units) in enumerate([(0, 8, 1), (60, 8, 2), (61, 8, 4), (30, 2, 8)])]
        self.assertEqual(fa.confidence_batches(rows), {0: (3, 0), 1: (3, 0), 2: (4, 61), 3: (8, 30)})

    def test_a_step_takes_its_lower_end(self):
        rows = [{"n": 1, "said": said, "sold": 1} for said in (0.0999, 0.1, 0.3, 0.99, 1.0)]
        steps, mean = fa.confidence_steps(rows)
        self.assertEqual([(name, c["n"]) for name, c in steps], [("0 to 10%", 1), ("10 to 20%", 1), ("30 to 40%", 1), ("90 to 100%", 2)])
        self.assertTrue(math.isclose(mean, (90.01 + 90 + 70 + 2 * 0.5) / 5))


if __name__ == "__main__":
    unittest.main()
