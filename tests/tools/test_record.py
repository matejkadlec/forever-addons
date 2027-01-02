#!/usr/bin/env python3
"""ForeverFreeMarket's tools/fm_record.py (FRV-1042) on a small saved file: a record of a purchase as the AddOn writes it
(tests/foreverfreemarket/record_test.lua) printed as a timeline with the time of day to 10 ms, every kind of line, a line
that cannot be read, the record of a number, the newest one, the list, a file without records. Standard library only; run
from the repository root (tests/run.sh).
"""
import contextlib
import datetime
import importlib.util
import io
import os
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverFreeMarket", "tools", "fm_record.py")
    spec = importlib.util.spec_from_file_location("fm_record", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fr = load_tool()
SAVED = 1798900000
BUY = [
    "107.00,o,open",
    "107.30,o,show,buy",
    "116.00,k,buy,LeftButton,1,2488,11,1,1,Buy 1",
    "116.00,w,buy,begin,2488,11",
    "116.00,c,PlaceBid,11,500",
    "116.00,e,s",
    "116.00,s,buy.button,Buying...",
    "116.00,s,buy,Buying [Gladius], one moment...",
    "116.43,o,gold,49999500",
    "116.43,e,AUCTION_HOUSE_PURCHASE_COMPLETED,11",
    "116.43,w,buy,bought,2488,11",
    "116.43,e,r",
    "116.91,e,y",
]
REST = [
    "1.00,k,auctions,RightButton,0,,,0,0,Cancel undercut, all",
    "2.00,c,SendSearchQuery,,1",
    "3.00,w,post,still,2318",
    "4.00,w,buy,refused,2488,11,3",
    "5.00,s,chat,[FFM] Hello",
    "6.00,s,auctions.scan,",
    "7.00,o,hide,sell",
    "8.00,o,bags,12",
    "9.00,o,combat,1",
    "10.00,z,what,ever",
    "broken",
    "11.00,k,buy",
]


def record(n, lines, up, note=None, who="Ada"):
    fields = ['["n"] = %d' % n, '["t"] = %d' % SAVED, '["up"] = %s' % up, '["v"] = "1.288.0"', '["who"] = "%s"' % who,
              '["lines"] = "%s"' % "\\n".join(lines)]
    if note:
        fields.append('["note"] = "%s"' % note)
    return "{\n%s,\n}" % ",\n".join(fields)


def saved(records):
    return 'ForeverMarketDB = {\n["realms"] = {\n["Realm-Horde"] = {\n%s},\n["Empty-Horde"] = {\n},\n},\n}\n' % records


class RecordTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = os.path.join(folder.name, "ForeverFreeMarket.lua")
        self.write(saved('["records"] = {\n["n"] = 3,\n["auto"] = {\n%s, -- [1]\n},\n["mine"] = {\n%s, -- [1]\n%s, -- [2]\n},\n},\n' % (
            record(2, REST, 11, "buy: noanswer"), record(1, BUY, 120.5, "test", "Zoë"), record(3, ["1.00,o,closed"], 2))))

    def write(self, text):
        with open(self.path, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)

    def run_tool(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = fr.main([self.path] + list(args))
        return code, out.getvalue().splitlines()

    def clock(self, before):
        """The time of day `before` seconds before the save"""
        at = datetime.datetime.fromtimestamp(SAVED - before)
        return at.strftime("%H:%M:%S.") + "%02d" % (at.microsecond // 10000)

    def test_a_purchase(self):
        code, lines = self.run_tool("1")
        self.assertEqual(code, 0)
        self.assertIn('Record 1  ', lines[0])
        self.assertIn('Zoë, Realm-Horde  version 1.288.0  13 lines  saved by hand  "test"', lines[0])
        self.assertEqual([line[12:] for line in lines[1:]], [
            "   107.00  the Auction House opens",
            "   107.30  Buying shows",
            "   116.00  CLICK Buy 1 on Buying: LMB, item 2488, auction 11, throttle ready, the client knows the auction",
            "   116.00    buy: the wait begins, item 2488, auction 11",
            "   116.00  call PlaceBid(11, 500)",
            "   116.00    throttle: the message is sent",
            "   116.00    Buying button: Buying...",
            "   116.00    Buying says: Buying [Gladius], one moment...",
            "   116.43  gold: 49999500 copper",
            "   116.43    event AUCTION_HOUSE_PURCHASE_COMPLETED(11)",
            "   116.43    buy: bought, item 2488, auction 11",
            "   116.43    throttle: a response came",
            "   116.91    throttle: the throttle is ready",
        ])
        self.assertEqual(lines[1][:11], self.clock(13.5), "the time of day, to 10 ms")

    def test_every_other_line(self):
        _, lines = self.run_tool("2")
        self.assertIn('saved by itself  "buy: noanswer"', lines[0])
        self.assertEqual([line[23:] if line[0] != "(" else line for line in lines[1:]], [
            "CLICK Cancel undercut, all on Cancelling: RMB, DISABLED, throttle busy, the client does NOT know the auction",
            "call SendSearchQuery(nil, 1)",
            "  post: NO ANSWER: still in the bags, item 2318",
            "  buy: refused, item 2488, auction 11, error 3",
            "  chat: [FFM] Hello",
            "  Cancelling scan button: (nothing)",
            "Selling hides",
            "bags changed: 12 free slots",
            "combat begins",
            "z,what,ever",
            "(a line that cannot be read: broken)",
            "(a line that cannot be read: 11.00,k,buy)",
        ])

    def test_which_one(self):
        code, lines = self.run_tool()
        self.assertEqual((code, lines[0][:9], lines[1][23:]), (0, "Record 3 ", "the Auction House closes"), "the newest")
        code, lines = self.run_tool("--list")
        self.assertEqual((code, [line[:8] for line in lines]), (0, ["Record 1", "Record 2", "Record 3"]))
        code, lines = self.run_tool("7")
        self.assertEqual((code, lines), (1, ["No record 7 in this file. It has: 1, 2, 3"]))

    def test_no_records(self):
        self.write(saved(""))
        code, lines = self.run_tool()
        self.assertEqual((code, lines), (1, ["No records in this file. In the game: /ffm record at the Auction House, then /reload."]))


if __name__ == "__main__":
    unittest.main(verbosity=2)
