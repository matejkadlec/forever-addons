#!/usr/bin/env python3
"""Builds StationData.lua: which crafting station a recipe needs nearby, by ID (FRV-1061), so it holds in any client
language and without another AddOn.

A crafting station is a camp feature a player places (Sewing Machine, Iron Oven, ...). The WoW: Forever client's own
tables say which recipe needs which (SpellCastingRequirements RequiresSpellFocus, and the camp feature of that focus'
name), what a station asks for to be placed (ItemSparse RequiredSkill and RequiredSkillRank of the station's item, its
"Requires Leatherworking (300)" line) and which spell places each camp feature (ItemEffect SpellID, spell category 97:
one cooldown for all). How they are read is ForeverFreeMarket's generator, tools/build_requirements.py, used here from the
repository; Enchanting, which ForeverFreeMarket does not read, is added for the Arcane Forge. Anvils, forges and cooking
fires are no stations: the world provides them. wago.tools serves the client's tables as CSV, its builds as product
"wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_stations.py                        # the newest wowf build from wago.tools
  python3 build_stations.py --build 1.60.1.71619   # one build
  python3 build_stations.py --dir <folder> --build 1.60.1.71619
                                                   # the CSVs of TABLES already downloaded into one folder
"""

import argparse
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "StationData.lua")
TABLES = ("SkillLineAbility", "SpellCastingRequirements", "SpellFocusObject", "ItemSparse", "SpellEffect", "ItemEffect",
          "ItemXItemEffect", "SpellName")
ENCHANTING = 333


def load_requirements():
    """ForeverFreeMarket's generator as a module (its folder is no package)."""
    path = os.path.join(HERE, "..", "..", "ForeverFreeMarket", "tools", "build_requirements.py")
    spec = importlib.util.spec_from_file_location("build_requirements", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


req = load_requirements()
SKILL_LINES = dict(req.SKILL_LINES)
SKILL_LINES[ENCHANTING] = "Enchanting"


def recipe_lines(t):
    """[spell] = its profession's skill line (SkillLineAbility), for the professions of SKILL_LINES."""
    out = {}
    for r in t["SkillLineAbility"]:
        if int(r["SkillLine"]) in SKILL_LINES:
            out[int(r["Spell"])] = int(r["SkillLine"])
    if not out:
        sys.exit("no recipe found: is the CSV SkillLineAbility?")
    return out


def build(t):
    """The recipes' stations ([recipe spell] = item ID), the stations ([item ID] = (skill line, skill to place one)) and
    the use spells of all camp features ([use spell] = item ID). A row names the skill to place its station by its own
    profession, so a station of another profession than its recipes' stops it."""
    lines = recipe_lines(t)
    camps = req.camp_items(t)
    recipes = req.stations(t, set(lines), req.focus_items(t, set(lines), camps, req.made_by(t)))
    skills = {int(r["ID"]): (int(r["RequiredSkill"]), int(r["RequiredSkillRank"])) for r in t["ItemSparse"]
              if int(r["ID"]) in camps}
    stations = {}
    for spell, item in recipes.items():
        line, rank = skills[item]
        if line != lines[spell] or rank < 1:
            sys.exit("station %d asks for skill line %d (%d), its recipe %d is of skill line %d"
                     % (item, line, rank, spell, lines[spell]))
        stations[item] = (line, rank)
    if not stations:
        sys.exit("no recipe with a station found")
    return recipes, stations, req.camp_spells(t)


def render(build_name, recipes, stations, uses, spell_names, item_names):
    """The Lua file's lines."""
    out = [
        "local _, ns = ...",
        "",
        "-- The crafting stations of the recipes, by ID (FRV-1061), from the WoW: Forever client's own tables (build",
        "-- %s, read through wago.tools, product wowf), so it holds in any client language." % build_name,
        "-- Made by tools/build_stations.py: never edit by hand, run it again after a client patch.",
        "",
        "-- The stations: [item ID] = its English name, the profession and skill it asks for to be placed (its \"Requires",
        "-- Leatherworking (300)\" line), which is also the profession of its recipes",
        "ns.STATIONS = {",
    ]
    for item, (line, rank) in sorted(stations.items()):
        out.append('    [%d] = { name = "%s", skillLine = %d, profession = "%s", skill = %d },'
                   % (item, item_names[item], line, SKILL_LINES[line], rank))
    out += ["}", "", "-- The station a recipe must be crafted at: [recipe ID] = the station's item ID", "ns.RECIPE_STATION = {"]
    for spell in sorted(recipes):
        out.append("    [%d] = %d, -- %s" % (spell, recipes[spell], spell_names.get(spell, "?")))
    out += [
        "}",
        "",
        "-- Every camp feature (they share one cooldown of %d minutes): [the spell that places it] = its item ID"
        % (req.CAMP_COOLDOWN_MS // 60000),
        "ns.CAMP_USE = {",
    ]
    for spell, item in sorted(uses.items(), key=lambda e: (e[1], e[0])):
        out.append("    [%d] = %d, -- %s" % (spell, item, item_names.get(item, "?")))
    out.append("}")
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71619 (default: the newest)")
    ap.add_argument("--dir", help="a folder with the tables' CSVs already downloaded (needs --build for the header)")
    args = ap.parse_args()
    build_name = args.build or req.newest_build()
    t = {name: req.rows(args.dir, name, build_name) for name in TABLES}
    recipes, stations, uses = build(t)
    spell_names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"]}
    item_names = {int(r["ID"]): r["Display_lang"] for r in t["ItemSparse"]}
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(render(build_name, recipes, stations, uses, spell_names, item_names)) + "\n")
    print("%d recipes with a station, %d stations, %d camp features of build %s -> %s"
          % (len(recipes), len(stations), len(uses), build_name, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
