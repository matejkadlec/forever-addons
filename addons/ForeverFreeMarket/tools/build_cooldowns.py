#!/usr/bin/env python3
"""Builds trade/CooldownData.lua: each recipe's cooldown and the group that shares it (FRV-520), so a Picks plan never
asks for more casts than the cooldown allows (Transmute: Arcanite once in 47 hours, Mooncloth once in 95); and the
crafts made by using an item, which no profession window lists (FRV-544: the Salt Shaker, once in 71).

The WoW: Forever client's own tables: SkillLineAbility keeps the spells of the seven professions ForeverFreeMarket reads;
SpellEffect (Effect 24: create item) keeps of them the recipes, the spells that make an item (a profession line also
holds the use spells of its items, such as a Mechanical Dragonling's, and Cooking's Basic Campfire); SpellCooldowns
gives a spell's own cooldown (RecoveryTime) and its category's (CategoryRecoveryTime), in milliseconds, and
SpellCategories its category. A recipe whose cooldown is its category's (all transmutes of Alchemy share category 310
"Transmute - Alchemy") puts every recipe of that category on cooldown when it is cast: that category is its group.
Only cooldowns of a minute or more are kept.

A craft made by using an item (use_crafts): an item that asks for one of these professions (ItemSparse RequiredSkill,
RequiredSkillRank) and whose use (ItemXItemEffect, ItemEffect: TriggerType 0, a spell that is no recipe of a skill line)
makes an item from reagents (SpellEffect, SpellReagents) and leaves the item itself, when the AH takes what it makes:
not bound (ItemSparse Bonding) and worth something to a vendor (SellPrice, which a toy's Snowball is not; the client's
tables do not say what is sold on the AH). Its cooldown is the item's (ItemEffect) or the spell's, the longest; its cast
time comes from SpellMisc and SpellCastTimes.

wago.tools serves the client's tables as CSV, its builds as product
"wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_cooldowns.py                        # the newest wowf build from wago.tools
  python3 build_cooldowns.py --build 1.60.1.71346   # one build
  python3 build_cooldowns.py --dir <folder> --build 1.60.1.71346
                                                    # the CSVs of TABLES already downloaded into one folder
  --out <file>                                      # another file than the AddOn's trade/CooldownData.lua (the tests)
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
}

EFFECT_CREATE_ITEM = 24 # SpellEffect.Effect that creates an item: the spell is a recipe
MIN_COOLDOWN_MS = 60000 # a minute: shorter cooldowns never limit a plan
TRIGGER_USE = 0         # ItemEffect.TriggerType of an item you use (6: one that teaches its spell)
BOUND = (1, 4, 5)       # ItemSparse.Bonding of an item the AH never takes: on pickup, quest items

TABLES = ("SkillLineAbility", "SpellEffect", "SpellCooldowns", "SpellCategories", "ItemSparse", "ItemEffect",
          "ItemXItemEffect", "SpellReagents", "SpellMisc", "SpellCastTimes")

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
    csv.field_size_limit(10 ** 9)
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


def use_crafts(t):
    """[item ID] = the craft made by using it: { name, spell, line, skill, cooldown (seconds, 0 under a minute), cast
    (ms), product, product_name, makes, reagents = [(item ID, count, name)] }."""
    recipes = {int(r["Spell"]) for r in t["SkillLineAbility"]}
    items = {int(r["ID"]): r for r in t["ItemSparse"]}
    effects = {int(r["ID"]): r for r in t["ItemEffect"] if int(r["TriggerType"]) == TRIGGER_USE}
    makes = {}
    for r in t["SpellEffect"]:
        if int(r["Effect"]) == EFFECT_CREATE_ITEM and int(r["EffectItemType"]) > 0:
            count = max(1, int(float(r["EffectBasePointsF"] or 0)))
            makes.setdefault(int(r["SpellID"]), (int(r["EffectItemType"]), count))
    reagents = {}
    for r in t["SpellReagents"]:
        reagents[int(r["SpellID"])] = [(int(r["Reagent_%d" % i]), int(r["ReagentCount_%d" % i])) for i in range(8)
                                       if int(r["Reagent_%d" % i]) > 0 and int(r["ReagentCount_%d" % i]) > 0]
    times = {int(r["ID"]): int(r["Base"]) for r in t["SpellCastTimes"]}
    cooldown, misc = by_spell(t["SpellCooldowns"]), by_spell(t["SpellMisc"])
    out = {}
    for link in t["ItemXItemEffect"]:
        item, use = int(link["ItemID"]), effects.get(int(link["ItemEffectID"]))
        tool = items.get(item)
        if not (use and tool) or int(tool["RequiredSkill"]) not in SKILL_LINES:
            continue
        spell = int(use["SpellID"])
        mats = reagents.get(spell)
        if spell in recipes or spell not in makes or not mats:
            continue
        # the item stays: not one of its own reagents, not used up by its charges
        if item in [m[0] for m in mats] or int(use["Charges"]) != 0:
            continue
        product, count = makes[spell]
        made = items.get(product)
        if not made or int(made["Bonding"]) in BOUND or int(made["SellPrice"]) <= 0:
            continue
        own = cooldown.get(spell)
        longest = max(int(use["CoolDownMSec"]), int(use["CategoryCoolDownMSec"]),
                      int(own["RecoveryTime"]) if own else 0, int(own["CategoryRecoveryTime"]) if own else 0)
        out[item] = {
            "name": tool["Display_lang"], "spell": spell, "line": int(tool["RequiredSkill"]),
            "skill": int(tool["RequiredSkillRank"]), "cooldown": longest // 1000 if longest >= MIN_COOLDOWN_MS else 0,
            "cast": times.get(int(misc[spell]["CastingTimeIndex"]), 0) if spell in misc else 0,
            "product": product, "product_name": made["Display_lang"], "makes": count,
            "reagents": [(i, n, items[i]["Display_lang"] if i in items else "?") for i, n in mats],
        }
    return out


def text(s):
    """A Lua string."""
    return '"%s"' % s.replace("\\", "\\\\").replace('"', '\\"')


def lua(secs, groups, build, uses=None):
    uses = uses or {}
    secs = dict(secs)
    secs.update({u["spell"]: u["cooldown"] for u in uses.values() if u["cooldown"] > 0})
    professions = ", ".join(sorted(SKILL_LINES.values()))
    out = [
        "local _, FM = ...",
        "",
        "-- Recipe cooldowns (FRV-520), from the WoW: Forever client's own tables (build %s, read through wago.tools," % build,
        "-- product wowf): the recipes (SpellEffect Effect %d) of the professions in SkillLineAbility" % EFFECT_CREATE_ITEM,
        "-- (%s)" % professions,
        "-- whose cooldown (SpellCooldowns: RecoveryTime, or CategoryRecoveryTime) is a minute or more, and the use crafts'",
        "-- below.",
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
    out += [
        "",
        "-- The crafts made by using an item (FRV-544), which no profession window lists: the items of these professions",
        "-- whose use makes an item the AH takes from reagents and leaves the item (tools/build_cooldowns.py use_crafts).",
        "-- trade/sources/ makes each a craft of its profession. [item ID] = { name, spell = the use's, line = the skill",
        "-- line it asks for, skill = the rank, cast = ms, product, productName, makes, reagents }, the names in English;",
        "-- its cooldown is its spell's in FM.RECIPE_COOLDOWN",
        "FM.USE_CRAFTS = {",
    ]
    for item in sorted(uses):
        u = uses[item]
        out += [
            "    [%d] = { name = %s, spell = %d, line = %d, skill = %d, cast = %d," % (
                item, text(u["name"]), u["spell"], u["line"], u["skill"], u["cast"]),
            "        product = %d, productName = %s, makes = %d," % (u["product"], text(u["product_name"]), u["makes"]),
            "        reagents = { %s } }," % ", ".join(
                "{ id = %d, n = %d, name = %s }" % (i, n, text(name)) for i, n, name in u["reagents"]),
        ]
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
    uses = use_crafts(t)
    out = args.out or OUT
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(lua(secs, groups, build, uses))
    print("%d recipes with a cooldown, %d of them in a group, and %d crafts made by using an item, of build %s -> %s"
          % (len(secs), len(groups), len(uses), build, os.path.normpath(out)))


if __name__ == "__main__":
    main()
