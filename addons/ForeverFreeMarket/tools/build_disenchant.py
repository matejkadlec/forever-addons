#!/usr/bin/env python3
"""Builds trade/DisenchantData.lua: which weapons and armor can be disenchanted and what each gives on average (FRV-550).

Three sources:
  * the bands, from the WoW: Forever client's own table ItemDisenchantLoot: per item class (2 weapon, 4 armor) and
    quality (2 green, 3 blue, 4 epic) the ranges of item level that can be disenchanted. It names no material: what a
    band gives is the server's.
  * the single pieces of these the game refuses to disenchant all the same (the enchanters' own wands, PvP rank gear, ...),
    from the client's ItemSparse (Flags_0, bit 0x8000) and Item (their class).
  * the materials, chances and counts per band: Classic's published table (LOOT below, from
    https://warcraft.wiki.gg/wiki/Disenchanting_tables). Nobody has measured it on Forever yet, so whatever is made from
    it is an estimate.

Every band of the client has to lie within one entry of LOOT: the script stops at one it has no materials for.

wago.tools serves the client's tables as CSV, its builds as product "wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_disenchant.py                       # the newest Forever build
  python3 build_disenchant.py --build 1.60.1.71346  # a fixed one
  python3 build_disenchant.py --dir <folder> --build 1.60.1.71346
                                                    # the three tables' CSV already downloaded into a folder
  --out <file>                                      # another file than the AddOn's trade/DisenchantData.lua (the tests)
"""

import argparse
import csv
import io
import json
import os
import sys
import urllib.request

TABLE = "ItemDisenchantLoot"
NO_DISENCHANT = 0x8000 # ItemSparse Flags_0: this item cannot be disenchanted
PER_LINE = 16 # item IDs a line of the file holds
WEAPON, ARMOR = 2, 4
GREEN, BLUE, EPIC = 2, 3, 4
CLASSES = {WEAPON: "weapons", ARMOR: "armor"}
QUALITIES = {GREEN: "green", BLUE: "blue", EPIC: "epic"}
TOP = 65 # the last item level of Classic's table: what it says of its highest band counts for the client's 61 to 99

MATERIALS = {
    "Strange Dust": 10940, "Soul Dust": 11083, "Vision Dust": 11137, "Dream Dust": 11176, "Illusion Dust": 16204,
    "Lesser Magic Essence": 10938, "Greater Magic Essence": 10939,
    "Lesser Astral Essence": 10998, "Greater Astral Essence": 11082,
    "Lesser Mystic Essence": 11134, "Greater Mystic Essence": 11135,
    "Lesser Nether Essence": 11174, "Greater Nether Essence": 11175,
    "Lesser Eternal Essence": 16202, "Greater Eternal Essence": 16203,
    "Small Glimmering Shard": 10978, "Large Glimmering Shard": 11084,
    "Small Glowing Shard": 11138, "Large Glowing Shard": 11139,
    "Small Radiant Shard": 11177, "Large Radiant Shard": 11178,
    "Small Brilliant Shard": 14343, "Large Brilliant Shard": 14344,
    "Nexus Crystal": 20725,
}


def green(low, high, armor, weapon, dust, essence, shard=None):
    """One band of green gear: armor and weapon = the chances in % of (dust, essence, shard); a material = (name, least,
    most)."""
    def drops(chances):
        return [(m[0], c, m[1], m[2]) for m, c in zip((dust, essence, shard), chances) if m]
    return [(ARMOR, GREEN, low, high, drops(armor)), (WEAPON, GREEN, low, high, drops(weapon))]


def both(quality, low, high, *drops):
    return [(c, quality, low, high, list(drops)) for c in (WEAPON, ARMOR)]


USUAL_ARMOR, USUAL_WEAPON, LATE_WEAPON = (75, 20, 5), (20, 75, 5), (22, 75, 3)

# (class, quality, item level from, to, [(material, chance in %, least, most)])
LOOT = (
    green(1, 15, (80, 20), (20, 80), ("Strange Dust", 1, 2), ("Lesser Magic Essence", 1, 2))
    + green(16, 20, USUAL_ARMOR, USUAL_WEAPON, ("Strange Dust", 2, 3), ("Greater Magic Essence", 1, 2),
            ("Small Glimmering Shard", 1, 1))
    + green(21, 25, (75, 15, 10), (15, 75, 10), ("Strange Dust", 4, 6), ("Lesser Astral Essence", 1, 2),
            ("Small Glimmering Shard", 1, 1))
    + green(26, 30, USUAL_ARMOR, USUAL_WEAPON, ("Soul Dust", 1, 2), ("Greater Astral Essence", 1, 2),
            ("Large Glimmering Shard", 1, 1))
    + green(31, 35, USUAL_ARMOR, USUAL_WEAPON, ("Soul Dust", 2, 5), ("Lesser Mystic Essence", 1, 2),
            ("Small Glowing Shard", 1, 1))
    + green(36, 40, USUAL_ARMOR, USUAL_WEAPON, ("Vision Dust", 1, 2), ("Greater Mystic Essence", 1, 2),
            ("Large Glowing Shard", 1, 1))
    + green(41, 45, USUAL_ARMOR, USUAL_WEAPON, ("Vision Dust", 2, 5), ("Lesser Nether Essence", 1, 2),
            ("Small Radiant Shard", 1, 1))
    + green(46, 50, USUAL_ARMOR, USUAL_WEAPON, ("Dream Dust", 1, 2), ("Greater Nether Essence", 1, 2),
            ("Large Radiant Shard", 1, 1))
    + green(51, 55, USUAL_ARMOR, LATE_WEAPON, ("Dream Dust", 2, 5), ("Lesser Eternal Essence", 1, 2),
            ("Small Brilliant Shard", 1, 1))
    + green(56, 60, USUAL_ARMOR, LATE_WEAPON, ("Illusion Dust", 1, 2), ("Greater Eternal Essence", 1, 2),
            ("Large Brilliant Shard", 1, 1))
    + green(61, TOP, USUAL_ARMOR, LATE_WEAPON, ("Illusion Dust", 2, 5), ("Greater Eternal Essence", 2, 3),
            ("Large Brilliant Shard", 1, 1))
    + both(BLUE, 1, 25, ("Small Glimmering Shard", 100, 1, 1))
    + both(BLUE, 26, 30, ("Large Glimmering Shard", 100, 1, 1))
    + both(BLUE, 31, 35, ("Small Glowing Shard", 100, 1, 1))
    + both(BLUE, 36, 40, ("Large Glowing Shard", 100, 1, 1))
    + both(BLUE, 41, 45, ("Small Radiant Shard", 100, 1, 1))
    + both(BLUE, 46, 50, ("Large Radiant Shard", 100, 1, 1))
    + both(BLUE, 51, 55, ("Small Brilliant Shard", 100, 1, 1))
    + both(BLUE, 56, TOP, ("Large Brilliant Shard", 99.5, 1, 1), ("Nexus Crystal", 0.5, 1, 1))
    + both(EPIC, 40, 45, ("Small Radiant Shard", 100, 2, 4))
    + both(EPIC, 46, 50, ("Large Radiant Shard", 100, 2, 4))
    + both(EPIC, 51, 55, ("Small Brilliant Shard", 100, 2, 4))
    + both(EPIC, 56, 60, ("Nexus Crystal", 100, 1, 1))
    + both(EPIC, 61, TOP, ("Nexus Crystal", 100, 1, 2))
)


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_disenchant.py"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read().decode("utf-8")


def newest_build():
    builds = json.loads(fetch("https://wago.tools/api/builds"))
    return builds["wowf"][0]["version"]


def rows(folder, build, table=TABLE):
    """A client table's rows: the CSV in the folder given, else wago.tools' copy of that build."""
    if folder:
        with open(os.path.join(folder, table + ".csv"), encoding="utf-8") as f:
            text = f.read()
    else:
        text = fetch("https://wago.tools/db2/%s/csv?build=%s" % (table, build))
    out = list(csv.DictReader(io.StringIO(text)))
    if not out:
        sys.exit("%s is empty" % table)
    return out


def drops_of(item_class, quality, low, high):
    """What Classic's table says of a band of the client; None when no entry holds all of it."""
    for c, q, first, last, drops in LOOT:
        if (c, q) == (item_class, quality) and first <= low and (high <= last or last == TOP and low <= TOP):
            return drops
    return None


def bands(table):
    """[(class, quality)] = [(item level from, to, drops)] of the client's rows, in order. A row of another class or
    quality, or for one subclass alone, is a change of the client this script does not know: it stops."""
    out = {}
    for r in table:
        item_class, quality = int(r["Class"]), int(r["Quality"])
        low, high = int(r["MinLevel"]), int(r["MaxLevel"])
        what = "class %d, quality %d, item level %d to %d" % (item_class, quality, low, high)
        if int(r["Subclass"]) != -1:
            sys.exit("a band of one subclass only: " + what)
        drops = drops_of(item_class, quality, low, high)
        if not drops:
            sys.exit("no materials known for " + what)
        out.setdefault((item_class, quality), []).append((low, high, drops))
    for key, group in out.items():
        group.sort(key=lambda b: b[:2])
        for one, two in zip(group, group[1:]):
            if two[0] <= one[1]:
                sys.exit("two bands of class %d, quality %d overlap at item level %d" % (key + (two[0],)))
    return out


def refused(sparse, items):
    """The IDs of the weapons and armor of these qualities the game refuses to disenchant, in order."""
    classes = {r["ID"]: int(r["ClassID"]) for r in items}
    out = sorted(int(r["ID"]) for r in sparse if int(r["Flags_0"]) & NO_DISENCHANT
                 and int(r["OverallQualityID"]) in QUALITIES and classes.get(r["ID"]) in CLASSES)
    if not out:
        sys.exit("no item is flagged as not to be disenchanted: the flag's place has changed")
    return out


def number(value):
    return ("%.4f" % value).rstrip("0").rstrip(".")


def lua(groups, no, build):
    out = [
        "local _, FM = ...",
        "",
        "-- What disenchanting gives (FRV-550). Which weapons and armor, by item level: the WoW: Forever client's own table",
        "-- %s (build %s, read through wago.tools, product wowf). The materials with their chance and count:" % (TABLE, build),
        "-- Classic's published table (https://warcraft.wiki.gg/wiki/Disenchanting_tables), not measured on Forever: an estimate.",
        "-- Made by tools/build_disenchant.py: never edit by hand, run it again after a client patch.",
        "-- [item class][quality] = { { item level from, to, { material's item ID, chance, least, most }, ... }, ... }",
        "FM.DISENCHANT = {",
    ]
    names = {i: n for n, i in MATERIALS.items()}
    for item_class in sorted({c for c, _ in groups}):
        out.append("    [%d] = { -- %s" % (item_class, CLASSES[item_class]))
        for quality in sorted(q for c, q in groups if c == item_class):
            out.append("        [%d] = { -- %s" % (quality, QUALITIES[quality]))
            for low, high, drops in groups[(item_class, quality)]:
                out.append("            { %d, %d, %s }, -- %s" % (low, high, ", ".join(
                    "{ %d, %s, %d, %d }" % (MATERIALS[n], number(c / 100.0), least, most) for n, c, least, most in drops),
                    ", ".join(names[MATERIALS[d[0]]] for d in drops)))
            out.append("        },")
        out.append("    },")
    out.append("}")
    out.append("")
    out.append("-- The weapons and armor the game refuses to disenchant all the same: the client's ItemSparse, Flags_0 bit 0x8000")
    out.append("FM.NO_DISENCHANT = {}")
    out.append("for _, id in ipairs({")
    for i in range(0, len(no), PER_LINE):
        out.append("    " + ", ".join(map(str, no[i:i + PER_LINE])) + ",")
    out.append("}) do FM.NO_DISENCHANT[id] = true end")
    return "\n".join(out) + "\n"


OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "DisenchantData.lua")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71346 (default: the newest)")
    ap.add_argument("--dir", help="a folder with %s.csv, ItemSparse.csv and Item.csv already downloaded "
                    "(needs --build for the header)" % TABLE)
    ap.add_argument("--out", help="the file to write (default: the AddOn's trade/DisenchantData.lua)")
    args = ap.parse_args()
    build = args.build or newest_build()
    groups = bands(rows(args.dir, build))
    no = refused(rows(args.dir, build, "ItemSparse"), rows(args.dir, build, "Item"))
    out = args.out or OUT
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(lua(groups, no, build))
    print("%d bands and %d items not to be disenchanted of build %s -> %s" % (sum(len(g) for g in groups.values()), len(no), build, os.path.normpath(out)))


if __name__ == "__main__":
    main()
