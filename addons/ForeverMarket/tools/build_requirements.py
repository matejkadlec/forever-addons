#!/usr/bin/env python3
"""Builds trade/RequirementData.lua: what a recipe needs besides its materials, by ID (FRV-522, FRV-523), so it holds
in any client language where a match by name cannot.

The WoW: Forever client's own tables: SkillLineAbility keeps the spells of the seven professions ForeverMarket reads;
SpellCastingRequirements (RequiresSpellFocus) the object a recipe must be cast near, and ALIASES below the camp
feature that serves such a focus under another name ("Alchemy Lab" is the Alchemy Laboratory); SpellTotems
(RequiredTotemCategoryID, Totem) the tools a recipe needs, TotemCategory and ItemSparse (TotemCategoryID, Bonding) the
items that are such a tool, SpellEffect (Effect 24: create item) whether a recipe makes them; ItemEffect / ItemXItemEffect (SpellCategoryID
97 "Camping Feature") the camp features, which share one cooldown. wago.tools serves the client's tables as CSV, its
builds as product "wowf". Standard library only, Python 3.8+.

Only tools none of whose items can be bought get an entry (every item bound on pickup and made by a recipe: the
Philosopher's Stone of the transmutes): ForeverMarket's check by name looks for a tool among the items on the AH, and
such a tool is never there. Every other tool (Blacksmith Hammer, Arclight Spanner, Flint and Tinder) keeps that check.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_requirements.py                        # the newest wowf build from wago.tools
  python3 build_requirements.py --build 1.60.1.71346   # one build
  python3 build_requirements.py --dir <folder> --build 1.60.1.71346
                                                       # the CSVs of TABLES already downloaded into one folder
"""

import argparse
import csv
import io
import json
import os
import sys
import textwrap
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

# A spell focus a camp feature of another name serves: focus ID -> (the camp feature's item ID, the evidence)
ALIASES = {
    663: (279990, 'the focus "Alchemy Lab" (SpellFocusObject 663) is served by the camp feature "Alchemy Laboratory" '
                  '(item 279990, made by the Alchemy recipe 1263078): warcraft.wiki.gg, Camping: "crafting station for '
                  'recipes requiring an Alchemy Lab"; not verified in game'),
}

EFFECT_CREATE_ITEM = 24  # SpellEffect.Effect that creates an item
BIND_ON_PICKUP = 1       # ItemSparse.Bonding
CAMP_CATEGORY = 97       # ItemEffect.SpellCategoryID of the camp features ("Camping Feature")
CAMP_COOLDOWN_MS = 3600000  # their shared cooldown: the texts of FM.CampNotes (trade/Sources.lua) say "1 hour"

TABLES = ("SkillLineAbility", "SpellCastingRequirements", "SpellTotems", "TotemCategory", "ItemSparse", "SpellEffect",
          "ItemEffect", "ItemXItemEffect", "SpellName")

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "RequirementData.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_requirements.py"})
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
    csv.field_size_limit(10 ** 9)
    out = list(csv.DictReader(io.StringIO(text)))
    if not out:
        sys.exit("%s is empty" % name)
    return out


def recipe_spells(t):
    """The spells of the seven professions (SkillLineAbility)."""
    spells = {int(r["Spell"]) for r in t["SkillLineAbility"] if int(r["SkillLine"]) in SKILL_LINES}
    if not spells:
        sys.exit("no recipe found: is the CSV SkillLineAbility?")
    return spells


def made_by(t):
    """[item ID] = the spells that create it (SpellEffect Effect 24)."""
    out = {}
    for r in t["SpellEffect"]:
        if int(r["Effect"]) == EFFECT_CREATE_ITEM and int(r["EffectItemType"]) > 0:
            out.setdefault(int(r["EffectItemType"]), set()).add(int(r["SpellID"]))
    return out


def camp_items(t):
    """The camp features' item IDs: items whose use spell is in the spell category "Camping Feature" (97)."""
    effects = {int(r["ID"]): r for r in t["ItemEffect"] if int(r["SpellCategoryID"]) == CAMP_CATEGORY}
    items = set()
    for r in t["ItemXItemEffect"]:
        e = effects.get(int(r["ItemEffectID"]))
        if e:
            if int(e["CategoryCoolDownMSec"]) != CAMP_COOLDOWN_MS:
                sys.exit("camp feature %s: its cooldown is %s ms, not %d: change the texts of FM.CampNotes and "
                         "CAMP_COOLDOWN_MS" % (r["ItemID"], e["CategoryCoolDownMSec"], CAMP_COOLDOWN_MS))
            items.add(int(r["ItemID"]))
    if not items:
        sys.exit("no camp feature found: are the CSVs ItemEffect and ItemXItemEffect?")
    return items


def stations(t, spells, camps, made):
    """[recipe spell] = the camp feature's item ID, for the recipes whose spell focus an alias serves."""
    for focus, (item, _) in ALIASES.items():
        if item not in camps:
            sys.exit("alias of focus %d: item %d is no camp feature" % (focus, item))
        if not made.get(item):
            sys.exit("alias of focus %d: no recipe makes item %d" % (focus, item))
    out = {}
    for r in t["SpellCastingRequirements"]:
        spell, focus = int(r["SpellID"]), int(r["RequiresSpellFocus"])
        if spell in spells and focus in ALIASES:
            out[spell] = ALIASES[focus][0]
    return out


def tool_items(t, spells, made):
    """[recipe spell] = the item IDs of its tool, for a tool none of whose items can be bought: every item that is
    such a tool (a required item, or of the required tool category: the same type, its mask within the item
    category's) is bound on pickup and made by a recipe. A recipe with two such tools is not supported."""
    cats = {int(r["ID"]): (int(r["TotemCategoryType"]), int(r["TotemCategoryMask"])) for r in t["TotemCategory"]}
    bonding, of_cat = {}, {}
    for r in t["ItemSparse"]:
        item, cat = int(r["ID"]), int(r["TotemCategoryID"])
        bonding[item] = int(r["Bonding"])
        if cat in cats:
            of_cat.setdefault(cat, []).append(item)

    def in_category(need):
        kind, mask = cats.get(need, (None, 0))
        found = []
        for cat, items in of_cat.items():
            ckind, cmask = cats[cat]
            if ckind == kind and mask and (cmask & mask) == mask:
                found += items
        return sorted(found)

    out = {}
    for r in t["SpellTotems"]:
        spell = int(r["SpellID"])
        if spell not in spells:
            continue
        needs = [in_category(int(r["RequiredTotemCategoryID_%d" % i])) for i in range(2)
                 if int(r["RequiredTotemCategoryID_%d" % i]) > 0]
        needs += [[int(r["Totem_%d" % i])] for i in range(2) if int(r["Totem_%d" % i]) > 0]
        unbuyable = [items for items in needs
                     if items and all(bonding.get(i) == BIND_ON_PICKUP and made.get(i) for i in items)]
        if len(unbuyable) > 1:
            sys.exit("recipe %d needs two tools that cannot be bought: not supported" % spell)
        if unbuyable:
            out[spell] = unbuyable[0]
    return out


def render(build, station, tools, camps, spell_names, item_names):
    """The Lua file's lines."""
    out = [
        "local _, FM = ...",
        "",
        "-- What a recipe needs besides its materials, by ID (FRV-522, FRV-523), from the WoW: Forever client's own tables",
        "-- (build %s, read through wago.tools, product wowf), so it holds in any client language." % build,
        "-- Made by tools/build_requirements.py: never edit by hand, run it again after a client patch.",
        "",
        "-- The camp feature that serves a recipe's spell focus under another name (SpellCastingRequirements; the",
        "-- generator's aliases), the Camping recipe trade/Sources.lua takes as its station:",
    ]
    for focus, (item, source) in sorted(ALIASES.items()):
        text = textwrap.wrap("focus %d -> item %d: %s" % (focus, item, source), 110)
        out += ["--   " + text[0]] + ["--     " + line for line in text[1:]]
    out += ["-- [recipe spell ID] = the camp feature's item ID", "FM.CRAFT_STATION = {"]
    for spell in sorted(station):
        out.append("    [%d] = %d, -- %s" % (spell, station[spell], spell_names.get(spell, "?")))
    out += [
        "}",
        "",
        "-- The items of a tool a recipe needs that can never be bought (SpellTotems with TotemCategory and ItemSparse",
        "-- TotemCategoryID: every item bound on pickup and made by a recipe), which trade/Picks.lua checks by ID:",
        "-- [recipe spell ID] = { item ID, ... }",
        "FM.CRAFT_TOOL = {",
    ]
    for spell in sorted(tools):
        out.append("    [%d] = { %s }, -- %s" % (spell, ", ".join(str(i) for i in tools[spell]),
                                                 spell_names.get(spell, "?")))
    out += [
        "}",
        "",
        "-- The camp features (ItemEffect SpellCategoryID %d \"Camping Feature\": one cooldown of %d minutes for all), whose"
        % (CAMP_CATEGORY, CAMP_COOLDOWN_MS // 60000),
        "-- running cooldown FM.CampCooldownLeft reads: [item ID] = true",
        "FM.CAMP_ITEMS = {",
    ]
    for item in sorted(camps):
        out.append("    [%d] = true, -- %s" % (item, item_names.get(item, "?")))
    out.append("}")
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71346 (default: the newest)")
    ap.add_argument("--dir", help="a folder with the tables' CSVs already downloaded (needs --build for the header)")
    args = ap.parse_args()
    build = args.build or newest_build()
    t = {name: rows(args.dir, name, build) for name in TABLES}
    spells = recipe_spells(t)
    made = made_by(t)
    camps = camp_items(t)
    station = stations(t, spells, camps, made)
    tools = tool_items(t, spells, made)
    spell_names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"]}
    item_names = {int(r["ID"]): r["Display_lang"] for r in t["ItemSparse"]}
    lines = render(build, station, tools, camps, spell_names, item_names)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("%d stations by alias, %d tools, %d camp features of build %s -> %s"
          % (len(station), len(tools), len(camps), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
