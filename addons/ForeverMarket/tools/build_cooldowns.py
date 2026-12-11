#!/usr/bin/env python3
"""Builds trade/CooldownData.lua: each recipe's cooldown and the group that shares it (FRV-520), so a Picks plan never
asks for more casts than the cooldown allows (Transmute: Arcanite once in 47 hours, Mooncloth once in 95).

The WoW: Forever client's own tables: SkillLineAbility keeps the spells of the seven professions ForeverMarket reads;
SpellEffect (Effect 24: create item) keeps of them the recipes, the spells that make an item (a profession line also
holds the use spells of its items, such as a Mechanical Dragonling's, and Cooking's Basic Campfire); SpellCooldowns
gives a spell's own cooldown (RecoveryTime) and its category's (CategoryRecoveryTime), in milliseconds, and
SpellCategories its category. A recipe whose cooldown is its category's (all transmutes of Alchemy share category 310
"Transmute - Alchemy") puts every recipe of that category on cooldown when it is cast: that category is its group.
Only cooldowns of a minute or more are kept. wago.tools serves the client's tables as CSV, its builds as product
"wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_cooldowns.py                        # the newest wowf build from wago.tools
  python3 build_cooldowns.py --build 1.60.1.71346   # one build
  python3 build_cooldowns.py --dir <folder> --build 1.60.1.71346
                                                    # SkillLineAbility.csv, SpellEffect.csv, SpellCooldowns.csv and
                                                    # SpellCategories.csv already downloaded into one folder
  --out <file>                                      # another file than the AddOn's trade/CooldownData.lua (the tests)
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

EFFECT_CREATE_ITEM = 24 # SpellEffect.Effect that creates an item: the spell is a recipe
MIN_COOLDOWN_MS = 60000 # a minute: shorter cooldowns never limit a plan

TABLES = ("SkillLineAbility", "SpellEffect", "SpellCooldowns", "SpellCategories")

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "CooldownData.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_cooldowns.py"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read().decode("utf-8")


def newest_build():
    builds = json.loads(fetch("https://wago.tools/api/builds"))
    return builds["wowf"][0]["version"]


def rows(folder, name, build):
    """A client table's rows: the CSV in the folder given, else wago.tools' copy of that build."""
    if folder:
        with open(os.path.join(folder, name + ".csv"), encoding="utf-8") as f:
            text = f.read()
    else:
        text = fetch("https://wago.tools/db2/%s/csv?build=%s" % (name, build))
    out = list(csv.DictReader(io.StringIO(text)))
    if not out:
        sys.exit("%s is empty" % name)
    return out


def by_spell(table):
    """[spell ID] = its row; of several rows (one per difficulty) the one of DifficultyID 0 wins."""
    out = {}
    for r in table:
        spell = int(r["SpellID"])
        if spell not in out or int(r.get("DifficultyID") or 0) == 0:
            out[spell] = r
    return out


def cooldowns(t):
    """[recipe spell] = cooldown in seconds, and [recipe spell] = its group (the spell category whose cooldown it is),
    for the recipes of the seven professions whose cooldown is a minute or more."""
    profession = {int(r["Spell"]) for r in t["SkillLineAbility"] if int(r["SkillLine"]) in SKILL_LINES}
    if not profession:
        sys.exit("no profession spell found: is the CSV SkillLineAbility?")
    recipes = {int(r["SpellID"]) for r in t["SpellEffect"]
               if int(r["Effect"]) == EFFECT_CREATE_ITEM and int(r["EffectItemType"]) > 0} & profession
    times, categories = by_spell(t["SpellCooldowns"]), by_spell(t["SpellCategories"])
    secs, groups = {}, {}
    for spell in recipes:
        cd = times.get(spell)
        if not cd:
            continue
        own, shared = int(cd["RecoveryTime"]), int(cd["CategoryRecoveryTime"])
        longest = max(own, shared)
        if longest < MIN_COOLDOWN_MS:
            continue
        secs[spell] = longest // 1000
        category = int(categories[spell]["Category"]) if spell in categories else 0
        # the cooldown is its category's: one cast of any recipe of that category starts it for all of them
        if category > 0 and shared > 0 and shared >= own:
            groups[spell] = category
    if not secs:
        sys.exit("no recipe with a cooldown found: are the CSVs SpellCooldowns and SpellCategories?")
    return secs, groups


def lua(secs, groups, build):
    professions = ", ".join(sorted(SKILL_LINES.values()))
    out = [
        "local _, FM = ...",
        "",
        "-- Recipe cooldowns (FRV-520), from the WoW: Forever client's own tables (build %s, read through wago.tools," % build,
        "-- product wowf): the recipes (SpellEffect Effect %d) of the professions in SkillLineAbility" % EFFECT_CREATE_ITEM,
        "-- (%s)" % professions,
        "-- whose cooldown (SpellCooldowns: RecoveryTime, or CategoryRecoveryTime) is a minute or more.",
        "-- Made by tools/build_cooldowns.py: never edit by hand, run it again after a client patch.",
        "-- [recipe spell ID] = its cooldown in seconds",
        "FM.RECIPE_COOLDOWN = {",
    ]
    for spell in sorted(secs):
        out.append("    [%d] = %d," % (spell, secs[spell]))
    out.append("}")
    out += [
        "",
        "-- The recipes whose cooldown is their spell category's (SpellCategories): a cast of one puts every recipe of the",
        "-- category on cooldown for the cast recipe's time (trade/Cooldowns.lua). [recipe spell ID] = the category",
        "FM.RECIPE_COOLDOWN_GROUP = {",
    ]
    for spell in sorted(groups):
        out.append("    [%d] = %d," % (spell, groups[spell]))
    out.append("}")
    return "\n".join(out) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71346 (default: the newest)")
    ap.add_argument("--dir", help="a folder with the tables' CSVs already downloaded (needs --build for the header)")
    ap.add_argument("--out", help="the file to write (default: the AddOn's trade/CooldownData.lua)")
    args = ap.parse_args()
    build = args.build or newest_build()
    t = {name: rows(args.dir, name, build) for name in TABLES}
    secs, groups = cooldowns(t)
    out = args.out or OUT
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(lua(secs, groups, build))
    print("%d recipes with a cooldown, %d of them in a group, of build %s -> %s"
          % (len(secs), len(groups), build, os.path.normpath(out)))


if __name__ == "__main__":
    main()
