#!/usr/bin/env python3
"""Builds trade/ItemSetData.lua: how many pieces each item set's bonuses need (FRV-289).

The WoW: Forever client's own table ItemSetSpell holds one row per set bonus: its set (ItemSetID), the piece count it
needs (Threshold) and its spell. The item tooltip lists a set's bonuses in that order, one line per bonus; a bonus not
active yet reads "(3) Set: ...", so its count is on the line. Where a line carries no count (an active bonus, if the
client writes it as "Set: ..."), ForeverFreeMarket takes it from this table (trade/UpgradeSets.lua). ItemSet names the
sets (a comment per line). wago.tools serves the client's tables as CSV, its builds as product "wowf". Standard library
only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_itemsets.py                        # the newest wowf build from wago.tools
  python3 build_itemsets.py --build 1.60.1.71309   # one build
  python3 build_itemsets.py --spells ItemSetSpell.csv --sets ItemSet.csv --build 1.60.1.71309
                                                   # CSVs already downloaded
"""

import argparse
import csv
import io
import json
import os
import sys
import urllib.request

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "ItemSetData.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_itemsets.py"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode("utf-8")


def newest_build():
    builds = json.loads(fetch("https://wago.tools/api/builds"))
    return builds["wowf"][0]["version"]


def table_text(path, name, build):
    """A client table's CSV: the file given, else wago.tools' copy of that build."""
    if path:
        with open(path, encoding="utf-8") as f:
            return f.read()
    return fetch("https://wago.tools/db2/%s/csv?build=%s" % (name, build))


def thresholds(text):
    """[set ID] = the piece counts of its bonuses, ascending (one per bonus, a count twice for two bonuses at it)."""
    sets = {}
    for row in csv.DictReader(io.StringIO(text)):
        if int(row["ChrSpecID"]) != 0:
            continue  # a bonus of one specialization only: vanilla sets have none
        count = int(row["Threshold"])
        if count > 0:
            sets.setdefault(int(row["ItemSetID"]), []).append(count)
    if not sets:
        sys.exit("no set bonus found: is the CSV ItemSetSpell?")
    for counts in sets.values():
        counts.sort()
    return sets


def set_names(text):
    """[set ID] = its name, for the comments."""
    names = {}
    for row in csv.DictReader(io.StringIO(text)):
        names[int(row["ID"])] = row["Name_lang"]
    if not names:
        sys.exit("no set found: is the CSV ItemSet?")
    return names


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71309 (default: the newest)")
    ap.add_argument("--spells", help="an ItemSetSpell CSV already downloaded (needs --build for the header)")
    ap.add_argument("--sets", help="an ItemSet CSV already downloaded (needs --build for the header)")
    args = ap.parse_args()
    build = args.build or newest_build()
    sets = thresholds(table_text(args.spells, "ItemSetSpell", build))
    names = set_names(table_text(args.sets, "ItemSet", build))

    out = [
        "local _, FM = ...",
        "",
        "-- How many pieces each item set's bonuses need, from the WoW: Forever client's own table ItemSetSpell (build",
        "-- %s, read through wago.tools, product wowf; ItemSet names the sets): [set ID] = the counts of its" % build,
        "-- bonuses, ascending, one per bonus, in the order the item tooltip lists them. trade/UpgradeSets.lua reads a",
        "-- bonus line's count from the line itself and takes it from here only for a line without one (FRV-289).",
        "-- Made by tools/build_itemsets.py: never edit by hand, run it again after a client patch.",
        "FM.ITEM_SET_THRESHOLDS = {",
    ]
    for set_id in sorted(sets):
        name = names.get(set_id, "?").replace("\n", " ")
        out.append('    [%d] = "%s", -- %s' % (set_id, ",".join(str(c) for c in sets[set_id]), name))
    out.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("%d sets of build %s -> %s" % (len(sets), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
