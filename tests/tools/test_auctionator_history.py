#!/usr/bin/env python3
"""tools/fm_analyze.py's reader of Auctionator's saved price database (Market.auctionator, FRV-502): a realm's entry is
one CBOR string or, for a big database, a table of several next to serialized = true, whose items belong together. The
realm with the most data counts, a database nothing can be read from says so in one line, and the vendor prices of the
same file never depend on it. Standard library only; run from the repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import os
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

NOT_READABLE = "(Auctionator history not readable"
FOREVERFREEMARKET = '''ForeverMarketDB = {
["realms"] = { ["PvP Alliance"] = {
["items"] = { ["2318"] = { ["d"] = "" }, ["2319"] = { ["d"] = "" } },
["names"] = { ["2318"] = "Light Leather", ["2319"] = "Medium Leather" },
} } }
'''


def cbor(value):
    """Own encoder, as WoW's serializer writes a table: strings as byte strings, an empty table as an empty array"""
    def head(major, n):
        if n < 24:
            return bytes([major << 5 | n])
        size, info = next((size, info) for size, info in ((1, 24), (2, 25), (4, 26)) if n < 256 ** size)
        return bytes([major << 5 | info]) + n.to_bytes(size, "big")
    if isinstance(value, dict):
        if not value:
            return head(4, 0)
        return head(5, len(value)) + b"".join(cbor(k) + cbor(v) for k, v in value.items())
    if isinstance(value, str):
        return head(2, len(value)) + value.encode("latin-1")
    return head(0, value)


def lua_string(raw):
    """the bytes as the client writes them into a SavedVariables file"""
    escapes = {0: b"\\000", 10: b"\\n", 13: b"\\r", 34: b'\\"', 92: b"\\\\"}
    return b'"' + b"".join(escapes.get(byte, bytes([byte])) for byte in raw) + b'"'


def one_string(items):
    return lua_string(cbor(items))


def table_of(*strings):
    return b"{\n" + b"".join(string + b",\n" for string in strings) + b'["serialized"] = true,\n}'


def in_parts(*parts):
    return table_of(*map(one_string, parts))


# day 2539 after 2020-01-01 is 2026-12-14; the quantities 34 and 92 are the bytes of " and \ in the string
LIGHT = {"2318": {"m": 120, "h": {"2538": 150, "2539": 120}, "l": {"2538": 110}, "a": {"2538": 34, "2539": 92}}}
MEDIUM = {"2319": {"m": 480, "h": {"2539": 480}, "l": {}, "a": {"2539": 7}}}


class AuctionatorHistory(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name
        self.sv = os.path.join(self.folder, "ForeverFreeMarket.lua")
        with open(self.sv, "w", encoding="utf-8") as fh:
            fh.write(FOREVERFREEMARKET)

    def save(self, **realms):
        """Auctionator.lua with these realms' entries (name with _ for a space) and one vendor price"""
        with open(os.path.join(self.folder, "Auctionator.lua"), "wb") as fh:
            fh.write(b'AUCTIONATOR_PRICE_DATABASE = {\n["__dbversion"] = 8,\n')
            for name, entry in realms.items():
                fh.write(b'["' + name.replace("_", " ").encode() + b'"] = ' + entry + b",\n")
            fh.write(b'}\nAUCTIONATOR_VENDOR_PRICE_CACHE = {\n["2320"] = 10,\n}\n')

    def read(self):
        """(the items read, what was printed, the Market)"""
        market, out = fa.Market(self.sv), io.StringIO()
        with contextlib.redirect_stdout(out):
            items = market.auctionator()
        return items, out.getvalue(), market

    def history(self, query):
        """the lines `item <query> --history` prints under its daily history, None without one"""
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            fa.main(["--sv", self.sv, "item", query, "--history"])
        _, title, rest = out.getvalue().partition("Auctionator daily history:\n")
        return [line.split() for line in rest.splitlines()] if title else None

    def test_one_string(self):
        self.save(PvP_Alliance=one_string({**LIGHT, **MEDIUM}))
        items, printed, _ = self.read()
        self.assertEqual((items, printed), ({**LIGHT, "2319": {**MEDIUM["2319"], "l": []}}, ""))
        self.assertEqual([line[0] for line in self.history("Light Leather")], ["13.12.", "14.12."])

    def test_parts_belong_together(self):
        self.save(PvP_Alliance=in_parts(LIGHT, MEDIUM))
        items, printed, _ = self.read()
        self.assertEqual((items, printed), ({**LIGHT, "2319": {**MEDIUM["2319"], "l": []}}, ""))

    def test_item_prints_the_history_of_every_part(self):
        self.save(PvP_Alliance=in_parts(LIGHT, MEDIUM))
        first, second = self.history("Light Leather"), self.history("Medium Leather")
        self.assertEqual([(line[0], line[-1]) for line in first], [("13.12.", "34"), ("14.12.", "92")])
        self.assertEqual([(line[0], line[-1]) for line in second], [("14.12.", "7")])
        self.assertIn(fa.money(150), " ".join(first[0]), "the day's high")
        self.assertIn(fa.money(110), " ".join(first[0]), "the day's low")

    def test_an_empty_part_costs_nothing(self):
        self.save(PvP_Alliance=in_parts({}, LIGHT))
        items, printed, _ = self.read()
        self.assertEqual((items, printed), (LIGHT, ""))

    def test_the_realm_with_the_most_data_counts_all_its_parts(self):
        # the other realm's one string is longer than either part, the two parts together are longer than it
        other = {"9999": {"m": 1, "h": {str(day): 1 for day in range(2500, 2510)}}}
        sizes = [len(cbor(items)) for items in (LIGHT, MEDIUM, other)]
        self.assertGreater(sizes[2], max(sizes[:2]))
        self.assertLess(sizes[2], sum(sizes[:2]))
        for realms in ({"A": one_string(other), "B": in_parts(LIGHT, MEDIUM)},
                       {"A": in_parts(LIGHT, MEDIUM), "B": one_string(other)}):
            self.save(**realms)
            self.assertEqual(sorted(self.read()[0]), ["2318", "2319"])

    def test_a_database_of_another_form_says_so_once(self):
        self.save(PvP_Alliance=b'{\n["2318"] = {\n["m"] = 120,\n},\n}')
        items, printed, market = self.read()
        self.assertEqual(items, {})
        self.assertEqual(printed.count(NOT_READABLE), 1)
        self.assertEqual(len(printed.splitlines()), 1)
        again = io.StringIO()
        with contextlib.redirect_stdout(again):
            market.auctionator()
            self.assertEqual(market.vendor_price("2320"), 10, "the vendor prices are read all the same")
        self.assertEqual(again.getvalue(), "")
        self.assertIsNone(self.history("Light Leather"))

    def test_a_broken_part_says_so_and_leaves_the_vendor_prices(self):
        self.save(PvP_Alliance=table_of(lua_string(cbor(LIGHT)[:20])))
        _, printed, market = self.read()
        self.assertEqual(printed.count(NOT_READABLE), 1)
        self.assertEqual(market.vendor_price("2320"), 10)

    def test_nothing_saved_says_nothing(self):
        items, printed, _ = self.read()
        self.assertEqual((items, printed), ({}, ""), "no Auctionator.lua")
        self.save()
        items, printed, market = self.read()
        self.assertEqual((items, printed), ({}, ""), "no realm in it yet")
        self.assertEqual(market.vendor_price("2320"), 10)


if __name__ == "__main__":
    unittest.main(verbosity=1)
