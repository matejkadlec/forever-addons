#!/usr/bin/env python3
"""Builds trade/PatternData.lua: the recipe each pattern teaches, what that recipe makes, the reputation the pattern asks
for (FRV-458), the specialization it asks for (FRV-536) and whether it binds when picked up (FRV-1282), by item ID, so a
pattern is matched to its recipe in any client language.

The WoW: Forever client's own tables: Item (ClassID 9: a recipe item) and ItemXItemEffect / ItemEffect (TriggerType 6:
the spell the item teaches) give the recipe spell of each pattern, plan, recipe, formula, schematic, manual and
blueprint; SkillLineAbility keeps the spells of the seven professions ForeverFreeMarket reads; SpellEffect (Effect 24:
create item, EffectItemType and EffectBasePointsF) and SpellReagents give what that recipe makes and needs; ItemSparse
(MinFactionID, MinReputation) the reputation the pattern asks for, (RequiredAbility) the spell its reader must know,
a profession's specialization ("Armorsmith", "Tribal Leatherworking"), and (Bonding) whether it binds when picked up. wago.tools serves the client's tables as CSV,
its builds as product "wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_patterns.py                        # the newest wowf build from wago.tools
  python3 build_patterns.py --build 1.60.1.71309   # one build
  python3 build_patterns.py --dir <folder> --build 1.60.1.71309
                                                   # Item.csv, ItemEffect.csv, ItemXItemEffect.csv, ItemSparse.csv,
                                                   # SkillLineAbility.csv, SpellEffect.csv and SpellReagents.csv
                                                   # already downloaded into one folder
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

RECIPE_CLASS = 9        # Item.ClassID of a recipe item (Enum.ItemClass.Recipe)
TRIGGER_LEARN = 6       # ItemEffect.TriggerType of an item that teaches its spell
EFFECT_CREATE_ITEM = 24 # SpellEffect.Effect that creates an item
STANDINGS = 8           # Hated (MinReputation 0) to Exalted (7)
BIND_ON_PICKUP = 1      # ItemSparse.Bonding of an item that binds when picked up

TABLES = ("Item", "ItemEffect", "ItemXItemEffect", "ItemSparse", "SkillLineAbility", "SpellEffect", "SpellReagents")

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "PatternData.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_patterns.py"})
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


def pattern_spells(t):
    """[pattern item ID] = the recipe spell it teaches, of the seven professions."""
    recipe_items = {int(r["ID"]) for r in t["Item"] if int(r["ClassID"]) == RECIPE_CLASS}
    effects = {int(r["ID"]): int(r["SpellID"]) for r in t["ItemEffect"] if int(r["TriggerType"]) == TRIGGER_LEARN}
    lines = {}
    for r in t["SkillLineAbility"]:
        lines.setdefault(int(r["Spell"]), set()).add(int(r["SkillLine"]))
    spells = {}
    for r in t["ItemXItemEffect"]:
        item, spell = int(r["ItemID"]), effects.get(int(r["ItemEffectID"]))
        if item in recipe_items and spell and lines.get(spell, set()) & set(SKILL_LINES):
            if item in spells and spells[item] != spell:
                sys.exit("item %d teaches two spells: %d and %d" % (item, spells[item], spell))
            spells[item] = spell
    if not spells:
        sys.exit("no pattern found: are the CSVs Item, ItemEffect, ItemXItemEffect and SkillLineAbility?")
    return spells


def recipes(t, spells):
    """[recipe spell] = [made item, count, reagent, n, reagent, n, ...] of the spells the patterns teach."""
    made = {}
    for r in t["SpellEffect"]:
        spell = int(r["SpellID"])
        if spell in spells and int(r["Effect"]) == EFFECT_CREATE_ITEM and int(r["EffectItemType"]) > 0:
            count = max(1, int(round(float(r["EffectBasePointsF"] or 0))))
            # the first create-item effect (EffectIndex 0) is the recipe's product
            if spell not in made or int(r["EffectIndex"]) < made[spell][2]:
                made[spell] = (int(r["EffectItemType"]), count, int(r["EffectIndex"]))
    out = {}
    for r in t["SpellReagents"]:
        spell = int(r["SpellID"])
        if spell not in made:
            continue
        entry = [made[spell][0], made[spell][1]]
        for i in range(8):
            reagent, n = int(r["Reagent_%d" % i]), int(r["ReagentCount_%d" % i])
            if reagent > 0 and n > 0:
                entry += [reagent, n]
        if len(entry) > 2:
            out[spell] = entry
    if not out:
        sys.exit("no recipe found: are the CSVs SpellEffect and SpellReagents?")
    return out


def pattern_reps(t, spells):
    """[pattern item ID] = (faction ID, standing 1 Hated to 8 Exalted) of the patterns that ask for one."""
    out = {}
    for r in t["ItemSparse"]:
        item, faction, rep = int(r["ID"]), int(r["MinFactionID"]), int(r["MinReputation"])
        if item in spells and faction > 0:
            if not 0 <= rep < STANDINGS:
                sys.exit("item %d asks for standing %d" % (item, rep))
            out[item] = (faction, rep + 1)
    return out


def pattern_abilities(t, spells):
    """[pattern item ID] = the spell its reader must know (ItemSparse RequiredAbility), of the patterns that ask for one."""
    out, of_recipe = {}, {}
    for r in t["ItemSparse"]:
        item, ability = int(r["ID"]), int(r["RequiredAbility"])
        if item in spells and ability > 0:
            # trade/sources/ asks for one specialization per recipe, whichever of its patterns is read
            spell = spells[item]
            if of_recipe.setdefault(spell, ability) != ability:
                sys.exit("recipe %d: its patterns ask for two abilities, %d and %d" % (spell, of_recipe[spell], ability))
            out[item] = ability
    return out


def pattern_bop(t, spells):
    """The pattern item IDs that bind when picked up (ItemSparse Bonding); one without a row there is not known."""
    return {int(r["ID"]) for r in t["ItemSparse"] if int(r["ID"]) in spells and int(r["Bonding"]) == BIND_ON_PICKUP}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71309 (default: the newest)")
    ap.add_argument("--dir", help="a folder with the tables' CSVs already downloaded (needs --build for the header)")
    args = ap.parse_args()
    build = args.build or newest_build()
    t = {name: rows(args.dir, name, build) for name in TABLES}
    spells = pattern_spells(t)
    made = recipes(t, spells.values())
    reps = pattern_reps(t, spells)
    abilities = pattern_abilities(t, spells)
    bop = pattern_bop(t, spells)
    professions = ", ".join(sorted(SKILL_LINES.values()))
    out = [
        "local _, FM = ...",
        "",
        "-- The recipe each pattern teaches (FRV-458), from the WoW: Forever client's own tables (build %s, read" % build,
        "-- through wago.tools, product wowf): the recipe items (Item, ClassID %d) of %s" % (RECIPE_CLASS, professions),
        "-- and the spell each teaches (ItemXItemEffect, ItemEffect TriggerType %d; SkillLineAbility). A pattern is matched" % TRIGGER_LEARN,
        "-- to its recipe by that spell (ForeverArtisan's recipe id), in any client language (trade/sources/).",
        "-- Made by tools/build_patterns.py: never edit by hand, run it again after a client patch.",
        "-- [pattern item ID] = recipe spell ID",
        "FM.PATTERN_SPELL = {",
    ]
    for item in sorted(spells):
        out.append("    [%d] = %d," % (item, spells[item]))
    out.append("}")
    out += [
        "",
        "-- What each of those recipes makes and needs (SpellEffect Effect %d, SpellReagents), for a recipe ForeverArtisan" % EFFECT_CREATE_ITEM,
        "-- does not list (FRV-199): [recipe spell ID] = { made item ID, count, material item ID, count, ... }",
        "FM.PATTERN_RECIPE = {",
    ]
    for spell in sorted(made):
        out.append("    [%d] = { %s }," % (spell, ", ".join(str(v) for v in made[spell])))
    out.append("}")
    out += [
        "",
        "-- The reputation a pattern asks for (ItemSparse MinFactionID, MinReputation; FRV-246):",
        "-- [pattern item ID] = faction ID * 10 + standing (1 Hated to 8 Exalted)",
        "FM.PATTERN_REP = {",
    ]
    for item in sorted(reps):
        faction, standing = reps[item]
        out.append("    [%d] = %d," % (item, faction * 10 + standing))
    out.append("}")
    out += [
        "",
        "-- The specialization a pattern asks for (ItemSparse RequiredAbility; FRV-536): [pattern item ID] = the spell its",
        "-- reader must know (trade/sources/Specs.lua SPECS names them)",
        "FM.PATTERN_ABILITY = {",
    ]
    for item in sorted(abilities):
        out.append("    [%d] = %d," % (item, abilities[item]))
    out.append("}")
    out += [
        "",
        "-- The patterns that bind when picked up (ItemSparse Bonding %d; FRV-1282): [pattern item ID] = true. One that is not" % BIND_ON_PICKUP,
        "-- here binds later or never, or the client's data does not say",
        "FM.PATTERN_BOP = {",
    ]
    for item in sorted(bop):
        out.append("    [%d] = true," % item)
    out.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("%d patterns, %d recipes, %d reputations, %d required abilities, %d bind when picked up, of build %s -> %s"
          % (len(spells), len(made), len(reps), len(abilities), len(bop), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
