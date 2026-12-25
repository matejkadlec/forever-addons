#!/usr/bin/env python3
"""Builds trade/SkillUpData.lua: where each recipe turns yellow and gray (FRV-291) and the skill each pattern asks for
(FRV-359).

The WoW: Forever client's own table SkillLineAbility holds, per recipe spell, TrivialSkillLineRankLow (the skill
where the recipe turns yellow) and TrivialSkillLineRankHigh (where it turns gray); green starts halfway between them.
Its tables Item (ClassID 9: a recipe item) and ItemSparse (RequiredSkill, RequiredSkillRank) hold the profession and
skill each pattern, plan, recipe, formula, schematic or manual asks for before it teaches its recipe.
wago.tools serves the client's tables as CSV, its builds as product "wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_skillup.py                        # the newest wowf build from wago.tools
  python3 build_skillup.py --build 1.60.1.71309   # one build
  python3 build_skillup.py --csv SkillLineAbility.csv --item Item.csv --item-sparse ItemSparse.csv --build 1.60.1.71309
                                                  # CSVs already downloaded
"""

import argparse
import csv
import io
import json
import os
import sys
import urllib.request

# The professions ForeverFreeMarket reads (trade/sources/Patterns.lua PROFESSIONS): skill line ID -> name
SKILL_LINES = {
    164: "Blacksmithing",
    165: "Leatherworking",
    171: "Alchemy",
    185: "Cooking",
    197: "Tailoring",
    202: "Engineering",
    129: "First Aid",
    186: "Mining",
}

# Item.ClassID of a recipe item (Enum.ItemClass.Recipe)
RECIPE_CLASS = 9

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "SkillUpData.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_skillup.py"})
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


def skill_up_bands(text):
    """[recipe spell] = (yellow, gray) of the seven professions."""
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
    return bands


def pattern_skills(item_text, sparse_text):
    """[recipe item ID] = (skill line, skill) of the recipe items of the seven professions."""
    recipe_items = set()
    for row in csv.DictReader(io.StringIO(item_text)):
        if int(row["ClassID"]) == RECIPE_CLASS:
            recipe_items.add(int(row["ID"]))
    if not recipe_items:
        sys.exit("no recipe item found: is the CSV Item?")
    skills = {}
    for row in csv.DictReader(io.StringIO(sparse_text)):
        item, line, rank = int(row["ID"]), int(row["RequiredSkill"]), int(row["RequiredSkillRank"])
        if item in recipe_items and line in SKILL_LINES and rank > 0:
            if rank > 999:
                sys.exit("item %d asks for skill %d: does not fit line * 1000 + skill" % (item, rank))
            skills[item] = (line, rank)
    if not skills:
        sys.exit("no pattern with a required skill found: is the CSV ItemSparse?")
    return skills


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71309 (default: the newest)")
    ap.add_argument("--csv", help="a SkillLineAbility CSV already downloaded (needs --build for the header)")
    ap.add_argument("--item", help="an Item CSV already downloaded (needs --build for the header)")
    ap.add_argument("--item-sparse", help="an ItemSparse CSV already downloaded (needs --build for the header)")
    args = ap.parse_args()
    build = args.build or newest_build()
    bands = skill_up_bands(table_text(args.csv, "SkillLineAbility", build))
    patterns = pattern_skills(table_text(args.item, "Item", build), table_text(args.item_sparse, "ItemSparse", build))
    professions = ", ".join(sorted(SKILL_LINES.values()))
    out = [
        "local _, FM = ...",
        "",
        "-- Where each recipe turns yellow and gray, from the WoW: Forever client's own table SkillLineAbility (build",
        "-- %s, read through wago.tools, product wowf): TrivialSkillLineRankLow (yellow) and" % build,
        "-- TrivialSkillLineRankHigh (gray) of the recipes of %s." % professions,
        "-- [recipe spell ID] = yellow * 1000 + gray; green starts halfway (trade/SkillUp.lua, FRV-291).",
        "-- Made by tools/build_skillup.py: never edit by hand, run it again after a client patch.",
        "FM.SKILL_UP_BANDS = {",
    ]
    for spell in sorted(bands):
        low, high = bands[spell]
        out.append("    [%d] = %d," % (spell, low * 1000 + high))
    out.append("}")
    out += [
        "",
        "-- The skill each recipe item (pattern, plans, recipe, formula, schematic, manual) asks for before it teaches its",
        "-- recipe (FRV-359), from the same client's tables Item (ClassID %d) and ItemSparse (RequiredSkill," % RECIPE_CLASS,
        "-- RequiredSkillRank): [item ID] = skill line * 1000 + skill. The skill lines by the professions' names",
        "-- (trade/sources/Patterns.lua PROFESSIONS); FM.PatternSkill (trade/SkillUp.lua) reads them.",
        "FM.PATTERN_SKILL_LINES = {",
    ]
    for line in sorted(SKILL_LINES):
        out.append('    [%d] = "%s",' % (line, SKILL_LINES[line]))
    out.append("}")
    out.append("FM.PATTERN_SKILL = {")
    for item in sorted(patterns):
        line, rank = patterns[item]
        out.append("    [%d] = %d," % (item, line * 1000 + rank))
    out.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("%d recipes and %d patterns of build %s -> %s" % (len(bands), len(patterns), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
