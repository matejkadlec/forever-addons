#!/usr/bin/env python3
"""Builds trade/SkillUpData.lua: where each recipe turns yellow and gray (FRV-291).

The WoW: Forever client's own table SkillLineAbility holds, per recipe spell, TrivialSkillLineRankLow (the skill
where the recipe turns yellow) and TrivialSkillLineRankHigh (where it turns gray); green starts halfway between them.
wago.tools serves the client's tables as CSV, its builds as product "wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_skillup.py                        # the newest wowf build from wago.tools
  python3 build_skillup.py --build 1.60.1.71139   # one build
  python3 build_skillup.py --csv SkillLineAbility.csv --build 1.60.1.71139   # a CSV already downloaded
"""

import argparse
import csv
import io
import json
import os
import sys
import urllib.request

# The professions ForeverMarket reads (trade/Sources.lua PROFESSIONS): skill line ID -> name
SKILL_LINES = {
    164: "Blacksmithing",
    165: "Leatherworking",
    171: "Alchemy",
    185: "Cooking",
    197: "Tailoring",
    202: "Engineering",
    129: "First Aid",
}

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "SkillUpData.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_skillup.py"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode("utf-8")


def newest_build():
    builds = json.loads(fetch("https://wago.tools/api/builds"))
    return builds["wowf"][0]["version"]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71139 (default: the newest)")
    ap.add_argument("--csv", help="a SkillLineAbility CSV already downloaded (needs --build for the header)")
    args = ap.parse_args()
    build = args.build or newest_build()
    if args.csv:
        with open(args.csv, encoding="utf-8") as f:
            text = f.read()
    else:
        text = fetch("https://wago.tools/db2/SkillLineAbility/csv?build=" + build)
    bands, clash = {}, []
    for row in csv.DictReader(io.StringIO(text)):
        line = int(row["SkillLine"])
        low, high = int(row["TrivialSkillLineRankLow"]), int(row["TrivialSkillLineRankHigh"])
        if line not in SKILL_LINES or high <= 0:
            continue
        spell = int(row["Spell"])
        if low > high:
            low = high
        if spell in bands and bands[spell] != (low, high):
            clash.append(spell)
        bands[spell] = (low, high)
    if not bands:
        sys.exit("no recipe found: is the CSV SkillLineAbility?")
    if clash:
        sys.exit("spells with two different bands: %s" % ", ".join(map(str, sorted(set(clash)))))
    out = [
        "local _, FM = ...",
        "",
        "-- Where each recipe turns yellow and gray, from the WoW: Forever client's own table SkillLineAbility (build",
        "-- %s, read through wago.tools, product wowf): TrivialSkillLineRankLow (yellow) and" % build,
        "-- TrivialSkillLineRankHigh (gray) of the recipes of %s." % ", ".join(sorted(SKILL_LINES.values())),
        "-- [recipe spell ID] = yellow * 1000 + gray; green starts halfway (trade/SkillUp.lua, FRV-291).",
        "-- Made by tools/build_skillup.py: never edit by hand, run it again after a client patch.",
        "FM.SKILL_UP_BANDS = {",
    ]
    for spell in sorted(bands):
        low, high = bands[spell]
        out.append("    [%d] = %d," % (spell, low * 1000 + high))
    out.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("%d recipes of build %s -> %s" % (len(bands), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
