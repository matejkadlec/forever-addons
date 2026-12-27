#!/usr/bin/env python3
"""No test file builds an Auction House of its own (FRV-1043).

Every test that needs C_AuctionHouse takes it from tests/lib/test_ah.lua, which answers late, never or wrong like the real
one. A test file outside tests/lib/ that assigns C_AuctionHouse or one of its functions fails here, unless LEFT or
EXCEPTIONS names it, and so does a line there that is no longer needed. Standard library; run from anywhere (tests/run.sh).
"""
import re
import unittest
from pathlib import Path

TESTS = Path(__file__).resolve().parents[1]

# Files that still wait for their move, each with the ticket that moves it. No file is ever added
LEFT = {
    "FRV-1196": ("actionkey", "buy", "buybid", "buycheck", "buyclick", "buylist", "flipcheck", "flipfollow", "flipgone",
                 "flipmore", "itemsearch", "planmoment", "upgradebuy"),
    "FRV-1197": ("ahclicks", "auctions", "auctionscancel", "cancelopen", "cancelwords", "deposits", "held", "house", "listage",
                 "ownedquery", "postdeposit", "sell", "selllistings", "variants"),
    "FRV-1198": ("ahsearch", "ahtabs", "deepscan", "gearvariants", "itemtip", "pricegraph", "searchqueue", "triggers"),
}
# Pure unit tests that call no function of the AH: { "<folder>/<file>": "why it needs one of its own" }
EXCEPTIONS = {}

ALIAS = re.compile(r"\blocal\s+([\w\s,]+?)\s*=(?!=)(.*)")
TARGET = r"\s*(?:,[^=<>~()]*)?=(?!=)"  # what follows the name when it is assigned, alone or in a list


def assigned(text):
    """The numbers of the lines that assign C_AuctionHouse, one of its functions, or one through a local that holds it."""
    names, found = [], []
    for number, line in enumerate(text.split("\n"), 1):
        line = re.sub(r"--.*", "", line)
        table = "|".join([r"\bC_AuctionHouse"] + [r"(?<![\w.])%s(?=[.\[])" % name for name in names])
        key = r"(?:\s*\.\s*\w+|\s*\[[^\]]*\])"
        if (re.search(r"(?:%s)%s?%s" % (table, key, TARGET), line)
                or re.search(r"""\[\s*["']C_AuctionHouse["']\s*\]%s?%s""" % (key, TARGET), line)
                or re.search(r"\bfunction\s+(?:[\w.]+\.)?(?:%s)[.:]\w+\s*\(" % table, line)
                or re.search(r"""\brawset\s*\(.*\bC_AuctionHouse\b""", line)):
            found.append(number)
        alias = ALIAS.search(line)
        if alias:
            values = alias.group(2).split(",")
            for name, value in zip(alias.group(1).split(","), values):
                if re.search(r"\bC_AuctionHouse\b(?!\s*[.\[(])", value) and name.strip() not in names:
                    names.append(name.strip())
    return found


class OwnAuctionHouseTest(unittest.TestCase):
    maxDiff = None

    def test_no_test_file_builds_an_auction_house_of_its_own(self):
        listed = {"foreverfreemarket/%s_test.lua" % name for names in LEFT.values() for name in names} | set(EXCEPTIONS)
        found = {}
        for path in sorted(TESTS.glob("**/*.lua")):
            name = path.relative_to(TESTS).as_posix()
            if not name.startswith("lib/"):
                lines = assigned(path.read_text(encoding="utf-8"))
                if lines:
                    found[name] = lines
        new = ["tests/%s:%d" % (name, lines[0]) for name, lines in found.items() if name not in listed]
        self.assertEqual([], new, "a C_AuctionHouse of its own: take it from tests/lib/test_ah.lua (tests/README.md, "
                                  "Writing an Auction House test)")
        self.assertEqual([], sorted(listed - set(found)), "no longer needed: take the line out of tests/tools/test_own_ah.py")

    def test_what_counts_as_an_assignment(self):
        for line in ("env.C_AuctionHouse = {", "env.C_AuctionHouse = env.C_AuctionHouse or {}", "w.env.C_AuctionHouse.PlaceBid = f",
                     "env.C_AuctionHouse.A, env.C_AuctionHouse.B = 1, 2", "local env = { C_AuctionHouse = {} }",
                     "function env.C_AuctionHouse.PlaceBid(id) end", 'env["C_AuctionHouse"] = {}', 'rawset(env, "C_AuctionHouse", {})',
                     'env.C_AuctionHouse["PlaceBid"] = f',
                     "local ah = env.C_AuctionHouse or {}\nah.PlaceBid = f", "local n, api = 1, w.env.C_AuctionHouse\nfunction api.PlaceBid() end"):
            self.assertTrue(assigned(line), line)
        for line in ("w.env.C_AuctionHouse.PlaceBid(1, 2)", "if env.C_AuctionHouse == nil then", "local ready = env.C_AuctionHouse.IsReady()",
                     "-- env.C_AuctionHouse = {", "local ah = env.C_AuctionHouse\nlocal n = ah.GetNumOwnedAuctions()",
                     "local ah = env.C_AuctionHouse\nw.ah.n = 1", "local list = env.C_AuctionHouse.GetBrowseResults()\nlist.n = 1"):
            self.assertEqual([], assigned(line), line)


if __name__ == "__main__":
    unittest.main()
