#!/usr/bin/env python3
"""Builds trade/MiningData.lua: Mining's recipes by spell (FRV-537): the smelts and Mining's camp features. ForeverArtisan
saves no Mining recipes (its Mining module keeps veins and a skill log), so ForeverMarket builds them from this table
(trade/Sources.lua) and reads which ones a character knows from the client (C_SpellBook.IsSpellKnown).

The WoW: Forever client's own tables: SkillLineAbility keeps Mining's spells (skill line 186); SpellEffect (Effect 24:
create item, EffectItemType and EffectBasePointsF) and SpellReagents what each makes and needs; SpellCastingRequirements
(RequiresSpellFocus) and SpellFocusObject the object it is cast near ("Forge", "Black Forge", "Molten Foundry");
SpellMisc (CastingTimeIndex) and SpellCastTimes its cast time; ItemEffect / ItemXItemEffect (SpellCategoryID 97 "Camping
Feature") whether it makes a camp feature; SpellName its English name. wago.tools serves the client's tables as CSV, its
builds as product "wowf". Standard library only, Python 3.8+.

The skill at which a trainer teaches each smelt is not in the client's tables: TRAINER_SKILL below is written by hand.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_mining.py                        # the newest wowf build from wago.tools
  python3 build_mining.py --build 1.60.1.71346   # one build
  python3 build_mining.py --dir <folder> --build 1.60.1.71346
                                                 # the CSVs of TABLES already downloaded into one folder
"""

import argparse
import csv
import io
import json
import os
import sys
import urllib.request

MINING = 186             # Mining's skill line
EFFECT_CREATE_ITEM = 24  # SpellEffect.Effect that creates an item
CAMP_CATEGORY = 97       # ItemEffect.SpellCategoryID of the camp features ("Camping Feature")

# The skill at which a Mining trainer teaches a recipe: recipe spell -> skill. Source: the Mining trainer ForeverArtisan's
# Trade Contacts saw in Duskwood (npc 3137, the maintainer's saved data of 2026-12-12: "Tin Bar" Mining 65 ... "Heavy
# Thorium Bar" Mining 300, "Lodestone" Mining 20) and FRV-531's analysis (part 1, section 5). Smelt Copper comes with
# Apprentice Mining. Not listed, so no trainer route: Smelt Dark Iron (14891; that trainer, who teaches every other smelt,
# does not), Smelt Elementium and the Obsidian-Infused Thorium Bar, and the Blueprints' camp features (Rock Garden,
# Molten Foundry: their Blueprint is the way to learn them). A trainer ForeverArtisan's contacts saw wins over this list
TRAINER_SKILL = {
    2657: 1,        # Smelt Copper
    3304: 65,       # Smelt Tin
    2659: 65,       # Smelt Bronze
    2658: 75,       # Smelt Silver
    3307: 125,      # Smelt Iron
    3308: 155,      # Smelt Gold
    3569: 165,      # Smelt Steel
    10097: 175,     # Smelt Mithril
    10098: 230,     # Smelt Truesilver
    16153: 250,     # Smelt Thorium
    1249637: 275,   # Smelt Azerothium
    1306126: 300,   # Smelt Heavy Thorium
    1230161: 20,    # Lodestone (a camp feature)
}

TABLES = ("SkillLineAbility", "SpellEffect", "SpellReagents", "SpellCastingRequirements", "SpellFocusObject", "SpellMisc",
          "SpellCastTimes", "ItemEffect", "ItemXItemEffect", "SpellName")

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trade", "MiningData.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_mining.py"})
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


def mining_spells(t):
    """Mining's spells (SkillLineAbility, skill line 186)."""
    spells = {int(r["Spell"]) for r in t["SkillLineAbility"] if int(r["SkillLine"]) == MINING}
    if not spells:
        sys.exit("no Mining spell found: is the CSV SkillLineAbility?")
    return spells


def recipes(t, spells):
    """[spell] = [made item, count, material, n, ...] of the spells that make an item from materials."""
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
        sys.exit("no Mining recipe found: are the CSVs SpellEffect and SpellReagents?")
    unknown = sorted(set(TRAINER_SKILL) - set(out))
    if unknown:
        sys.exit("TRAINER_SKILL names spells that are no Mining recipe: %s" % ", ".join(map(str, unknown)))
    return out


def focuses(t, spells):
    """[spell] = the English name of the spell focus it is cast near (SpellCastingRequirements, SpellFocusObject)."""
    names = {int(r["ID"]): r["Name_lang"] for r in t["SpellFocusObject"]}
    out = {}
    for r in t["SpellCastingRequirements"]:
        spell, focus = int(r["SpellID"]), int(r["RequiresSpellFocus"])
        if spell in spells and focus > 0:
            if not names.get(focus):
                sys.exit("spell %d: spell focus %d has no name in SpellFocusObject" % (spell, focus))
            out[spell] = names[focus]
    return out


def cast_times(t, spells):
    """[spell] = its cast time in milliseconds (SpellMisc CastingTimeIndex, SpellCastTimes Base), 0 for none."""
    base = {int(r["ID"]): int(r["Base"]) for r in t["SpellCastTimes"]}
    out = {}
    for r in t["SpellMisc"]:
        spell = int(r["SpellID"])
        if spell in spells and int(r["DifficultyID"]) == 0:
            out[spell] = base.get(int(r["CastingTimeIndex"]), 0)
    return out


def camp_items(t):
    """The camp features' item IDs: items whose use spell is in the spell category "Camping Feature" (97)."""
    effects = {int(r["ID"]) for r in t["ItemEffect"] if int(r["SpellCategoryID"]) == CAMP_CATEGORY}
    items = {int(r["ItemID"]) for r in t["ItemXItemEffect"] if int(r["ItemEffectID"]) in effects}
    if not items:
        sys.exit("no camp feature found: are the CSVs ItemEffect and ItemXItemEffect?")
    return items


def lua_string(text):
    return '"%s"' % text.replace("\\", "\\\\").replace('"', '\\"')


def render(build, made, focus, cast, camps, names):
    out = [
        "local _, FM = ...",
        "",
        "-- Mining's recipes (FRV-537), from the WoW: Forever client's own tables (build %s, read through wago.tools," % build,
        "-- product wowf): the spells of skill line %d (SkillLineAbility) that make an item (SpellEffect Effect %d) from" % (MINING, EFFECT_CREATE_ITEM),
        "-- materials (SpellReagents). ForeverArtisan saves no Mining recipes, so trade/Sources.lua builds a miner's recipes",
        "-- from this table. name: the spell's English name (the client's own, C_Spell.GetSpellName, comes first); cast: its",
        "-- cast time in ms (SpellMisc, SpellCastTimes); focus: the English name of the object it is cast near",
        "-- (SpellCastingRequirements, SpellFocusObject; trade/RequirementData.lua says by ID what each one is); learn: the",
        "-- skill at which a Mining trainer teaches it (written by hand in the generator, the client's tables do not hold it:",
        "-- a trainer ForeverArtisan's contacts saw wins); camp: it makes a camp feature (a Camping recipe, taught by its",
        "-- Blueprint or a trainer).",
        "-- Made by tools/build_mining.py: never edit by hand, run it again after a client patch.",
        "-- [recipe spell ID] = { made item ID, count, material item ID, count, ..., name, cast, focus, learn, camp }",
        "FM.MINING_RECIPES = {",
    ]
    for spell in sorted(made):
        fields = [str(v) for v in made[spell]]
        fields.append("name = %s" % lua_string(names.get(spell, "")))
        if cast.get(spell):
            fields.append("cast = %d" % cast[spell])
        if spell in focus:
            fields.append("focus = %s" % lua_string(focus[spell]))
        if spell in TRAINER_SKILL:
            fields.append("learn = %d" % TRAINER_SKILL[spell])
        if made[spell][0] in camps:
            fields.append("camp = true")
        out.append("    [%d] = { %s }," % (spell, ", ".join(fields)))
    out.append("}")
    return "\n".join(out) + "\n"


def build_all(t):
    spells = mining_spells(t)
    made = recipes(t, spells)
    focus = focuses(t, set(made))
    cast = cast_times(t, set(made))
    camps = camp_items(t)
    names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"] if int(r["ID"]) in made}
    return made, focus, cast, camps, names


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71346 (default: the newest)")
    ap.add_argument("--dir", help="a folder with the tables' CSVs already downloaded (needs --build for the header)")
    args = ap.parse_args()
    build = args.build or newest_build()
    t = {name: rows(args.dir, name, build) for name in TABLES}
    made, focus, cast, camps, names = build_all(t)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(render(build, made, focus, cast, camps, names))
    print("%d Mining recipes (%d with a focus, %d camp features, %d taught at a trainer) of build %s -> %s"
          % (len(made), len(focus), sum(1 for s in made if made[s][0] in camps), len(TRAINER_SKILL), build,
             os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
