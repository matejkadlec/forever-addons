#!/usr/bin/env python3
"""Builds trade/RequirementData.lua: what a recipe needs besides its materials, by ID (FRV-522, FRV-523, FRV-532,
FRV-545, FRV-740), so it holds in any client language where a match by name cannot.

The WoW: Forever client's own tables: SkillLineAbility keeps the spells of the professions ForeverFreeMarket reads;
SpellCastingRequirements (RequiresSpellFocus) the object a recipe must be cast near, SpellFocusObject its name: the
camp feature of that name serves it (the Iron Oven, FRV-545), or the one ALIASES names ("Alchemy Lab" is the Alchemy
Laboratory); FREE_FOCUSES and PLACE_FOCUSES the focuses the world provides (a city's Anvil or Forge; the Black Anvil of
Blackrock Depths), which win over a camp feature of the same name (a placed Anvil); SpellTotems
(RequiredTotemCategoryID, Totem) the tools a recipe needs, TotemCategory and ItemSparse (TotemCategoryID, Bonding,
BuyPrice) the items that are such a tool and what a vendor asks for them, SpellEffect (Effect 24: create item) whether
a recipe makes them; ItemEffect / ItemXItemEffect (SpellCategoryID 97 "Camping Feature") the camp features, which
share one cooldown, and the spell that places each (SpellID). wago.tools serves the client's tables as CSV, its builds as product "wowf". Standard library only,
Python 3.8+.

Every tool gets its items (FRV-532: any Blacksmith Hammer serves, the Gnomish Army Knife too), and the ones none of
whose items can be bought (every item bound on pickup and made by a recipe: the Philosopher's Stone of the transmutes)
are marked crafted: ForeverFreeMarket checks them by these items and never looks for them on the AH or at a vendor.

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

# A spell focus a camp feature of another name serves: focus ID -> (the camp feature's item ID, the evidence). One of
# the same name is found by it (focus_items)
ALIASES = {
    663: (279990, 'the focus "Alchemy Lab" (SpellFocusObject 663) is served by the camp feature "Alchemy Laboratory" '
                  '(item 279990, made by the Alchemy recipe 1263078): warcraft.wiki.gg, Camping: "crafting station for '
                  'recipes requiring an Alchemy Lab"; not verified in game'),
}

# Spell focuses the world provides to anyone, wherever a profession is trained (FRV-532): focus ID -> the evidence. A
# recipe that needs one needs no station and no tool you hold
FREE_FOCUSES = {
    1: 'the "Anvil" stands in every city and in many villages and camps: QuestieDB\'s Forever data lists 193 spawns of '
       'objects named "Anvil" in 36 zones (Orgrimmar 5, Loch Modan 20, The Barrens 13); not verified in game',
    3: 'the "Forge" stands in every city: QuestieDB\'s Forever data lists 70 spawns of objects named "Forge" in 33 zones '
       '(Stormwind City 4, Ironforge 3, Orgrimmar 3, Undercity 3); not verified in game',
    4: 'a "Cooking Fire" is any fire: every cook lights one (Basic Campfire, spell 818, taught with Cooking), and '
       'fires stand in inns and camps; not verified in game',
}

# Spell focuses the world has in certain places only (FRV-532): focus ID -> (the place, "" when it is more than one or
# no source names it: the line then names the focus alone; the evidence). A recipe that needs one names the place and
# buys nothing for it. Not listed, so its tool keeps "could not check": 2232 Radiant Forge (8 Blacksmithing recipes),
# which no source places
PLACE_FOCUSES = {
    543: ("Blackrock Depths", 'QuestieDB\'s Forever data lists one object "The Black Forge" (174045), in Blackrock '
                              'Depths (area 1585); not verified in game'),
    623: ("Blackrock Depths", 'QuestieDB\'s Forever data lists one object "The Black Anvil" (172911), in Blackrock '
                              'Depths (area 1585); not verified in game'),
    1362: ("Naxxramas", 'QuestieDB\'s Forever data lists the object "Icebellow Anvil" (181234) twice, both in Naxxramas '
                        '(area 3456); not verified in game'),
    883: ("", 'the "Moonwell" (Mooncloth): QuestieDB\'s Forever data lists moonwells in Moonglade, Ashenvale, Feralas, '
              'Teldrassil, Stormwind City and Felwood; not verified in game'),
    2230: ("", 'the "Crusader\'s Loom" (8 Tailoring recipes) is no camp feature, and no source names where it stands; '
               'not verified in game'),
    2231: ("", 'the "Crusader\'s Tanning Rack" (16 Leatherworking recipes) is no camp feature, and no source names '
               'where it stands; not verified in game'),
}

EFFECT_CREATE_ITEM = 24  # SpellEffect.Effect that creates an item
MINING = 186             # Mining's skill line (FRV-537)
BIND_ON_PICKUP = 1       # ItemSparse.Bonding
CAMP_CATEGORY = 97       # ItemEffect.SpellCategoryID of the camp features ("Camping Feature")
CAMP_COOLDOWN_MS = 3600000  # their shared cooldown: the texts of FM.CampNotes (trade/sources/CraftStations.lua) say "1 hour"

TABLES = ("SkillLineAbility", "SpellCastingRequirements", "SpellFocusObject", "SpellTotems", "TotemCategory",
          "ItemSparse", "SpellEffect", "ItemEffect", "ItemXItemEffect", "SpellName")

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
    """The spells of the professions ForeverFreeMarket reads (SkillLineAbility); of Mining only those that make an item (its
    smelts and camp features: its gathering spells are no recipes)."""
    makers = {int(r["SpellID"]) for r in t["SpellEffect"] if int(r["Effect"]) == EFFECT_CREATE_ITEM}
    spells = {int(r["Spell"]) for r in t["SkillLineAbility"] if int(r["SkillLine"]) in SKILL_LINES
              and (int(r["SkillLine"]) != MINING or int(r["Spell"]) in makers)}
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


def camp_spells(t):
    """[use spell ID] = the camp feature it places (ItemEffect SpellID), for the cast that tells you placed one."""
    effects = {int(r["ID"]): int(r["SpellID"]) for r in t["ItemEffect"] if int(r["SpellCategoryID"]) == CAMP_CATEGORY}
    out = {}
    for r in t["ItemXItemEffect"]:
        spell, item = effects.get(int(r["ItemEffectID"])), int(r["ItemID"])
        if spell:
            if out.get(spell, item) != item:
                sys.exit("use spell %d places the camp features %d and %d" % (spell, out[spell], item))
            out[spell] = item
    return out


def focus_items(t, spells, camps, made):
    """[focus ID] = the item ID of the camp feature that serves it (FRV-545), for the focuses the recipes need: the one
    of the focus' own name (SpellFocusObject, ItemSparse: English) that a recipe makes, or the one ALIASES names. None
    for a focus the world provides: the camp feature "Anvil" is no station a recipe needs."""
    for focus, (item, _) in ALIASES.items():
        if item not in camps:
            sys.exit("alias of focus %d: item %d is no camp feature" % (focus, item))
        if not made.get(item):
            sys.exit("alias of focus %d: no recipe makes item %d" % (focus, item))
    by_name = {}
    for r in t["ItemSparse"]:
        item = int(r["ID"])
        if item in camps and made.get(item) and r["Display_lang"]:
            # of two with one name the lower ID, so every run writes the same
            by_name[r["Display_lang"]] = min(item, by_name.get(r["Display_lang"], item))
    names = {int(r["ID"]): r["Name_lang"] for r in t["SpellFocusObject"]}
    needed = {int(r["RequiresSpellFocus"]) for r in t["SpellCastingRequirements"] if int(r["SpellID"]) in spells}
    out = {}
    for focus in needed - set(FREE_FOCUSES) - set(PLACE_FOCUSES):
        if focus in ALIASES:
            out[focus] = ALIASES[focus][0]
        elif names.get(focus) in by_name:
            out[focus] = by_name[names[focus]]
    return out


def stations(t, spells, focuses):
    """[recipe spell] = the item ID of the camp feature that serves its spell focus (focuses: focus_items)."""
    out = {}
    for r in t["SpellCastingRequirements"]:
        spell, focus = int(r["SpellID"]), int(r["RequiresSpellFocus"])
        if spell in spells and focus in focuses:
            out[spell] = focuses[focus]
    return out


def world_focuses(t, spells):
    """[recipe spell] = True for a spell focus free in the world, else the place it stands in ("" for none named)."""
    both = set(FREE_FOCUSES) & set(PLACE_FOCUSES)
    if both:
        sys.exit("focus %s is free and place-bound at once" % sorted(both))
    aliased = (set(FREE_FOCUSES) | set(PLACE_FOCUSES)) & set(ALIASES)
    if aliased:
        sys.exit("focus %s is a world focus and a camp feature's alias at once" % sorted(aliased))
    out = {}
    for r in t["SpellCastingRequirements"]:
        spell, focus = int(r["SpellID"]), int(r["RequiresSpellFocus"])
        if spell in spells:
            if focus in FREE_FOCUSES:
                out[spell] = True
            elif focus in PLACE_FOCUSES:
                out[spell] = PLACE_FOCUSES[focus][0]
    return out


def tool_items(t, spells, made):
    """The tools of the recipes: ([recipe spell] = its tools in the client's order, the required tool categories, then
    the required items; [tool] = (its items, crafted)). A tool is ("category", ID) or ("item", ID); its items are every
    item that is such a tool (the required item, or of the required tool category: the same type, its mask within the
    item category's), crafted when every one of them is bound on pickup and made by a recipe (never bought)."""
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

    by_spell, tools = {}, {}
    for r in t["SpellTotems"]:
        spell = int(r["SpellID"])
        if spell not in spells:
            continue
        needs = [("category", int(r["RequiredTotemCategoryID_%d" % i])) for i in range(2)
                 if int(r["RequiredTotemCategoryID_%d" % i]) > 0]
        needs += [("item", int(r["Totem_%d" % i])) for i in range(2) if int(r["Totem_%d" % i]) > 0]
        mine = []
        for tool in needs:
            if tool not in tools:
                items = in_category(tool[1]) if tool[0] == "category" else [tool[1]]
                if not items:
                    sys.exit("recipe %d: no item is its tool %s %d" % (spell, tool[0], tool[1]))
                crafted = all(bonding.get(i) == BIND_ON_PICKUP and made.get(i) for i in items)
                tools[tool] = (items, crafted)
            if tool not in mine:
                mine.append(tool)
        if mine:
            by_spell[spell] = mine
    return by_spell, tools


def tool_prices(t, tools):
    """[item ID] = what a vendor asks for it (ItemSparse BuyPrice, copper), for the items of a tool that are not bound on
    pickup and have a price; ForeverFreeMarket uses it only for an item a vendor is known to sell."""
    wanted = {i for items, _ in tools.values() for i in items}
    out = {}
    for r in t["ItemSparse"]:
        item = int(r["ID"])
        if item in wanted and int(r["Bonding"]) != BIND_ON_PICKUP and int(r.get("BuyPrice") or 0) > 0:
            out[item] = int(r["BuyPrice"])
    return out


def tool_local(tool):
    """The Lua local that holds a tool's items: T<category ID> or I<item ID>."""
    return ("T%d" if tool[0] == "category" else "I%d") % tool[1]


def render(build, station, tools, camps, spell_names, item_names, world=None, prices=None, cat_names=None,
           focuses=None, uses=None):
    """The Lua file's lines. tools: (by spell, by tool) as tool_items returns them; focuses: focus_items', listed in the
    header; uses: camp_spells'."""
    by_spell, tool_set = tools
    world, prices, cat_names = world or {}, prices or {}, cat_names or {}
    out = [
        "local _, FM = ...",
        "",
        "-- What a recipe needs besides its materials, by ID (FRV-522, FRV-523, FRV-532, FRV-545, FRV-740), from the WoW:",
        "-- Forever client's own tables (build %s, read through wago.tools, product wowf), so it holds in any" % build,
        "-- client language.",
        "-- Made by tools/build_requirements.py: never edit by hand, run it again after a client patch.",
        "",
        "-- The camp feature that serves a recipe's spell focus by ID (SpellCastingRequirements), the Camping recipe",
        "-- trade/sources/ takes as its station when none of the recipe's tools names it (Cooking's recipes list no tool,",
        "-- FRV-545). A focus is served by the camp feature of its own name:",
    ]
    for focus, item in sorted((focuses or {}).items()):
        if focus not in ALIASES:
            out.append("--   focus %d -> item %d, %s" % (focus, item, item_names.get(item, "?")))
    out.append("-- or by one of another name (the generator's aliases):")
    for focus, (item, source) in sorted(ALIASES.items()):
        text = textwrap.wrap("focus %d -> item %d: %s" % (focus, item, source), 110)
        out += ["--   " + text[0]] + ["--     " + line for line in text[1:]]
    out += ["-- [recipe spell ID] = the camp feature's item ID", "FM.CRAFT_STATION = {"]
    for spell in sorted(station):
        out.append("    [%d] = %d, -- %s" % (spell, station[spell], spell_names.get(spell, "?")))
    out += [
        "}",
        "",
        "-- The spell focus a recipe needs that the world provides (FRV-532; SpellCastingRequirements and the generator's",
        "-- lists), which is no station and no tool to hold:",
    ]
    for f, source in sorted(FREE_FOCUSES.items()):
        text = textwrap.wrap("focus %d, free: %s" % (f, source), 110)
        out += ["--   " + text[0]] + ["--     " + line for line in text[1:]]
    for f, (place, source) in sorted(PLACE_FOCUSES.items()):
        text = textwrap.wrap("focus %d, only in %s: %s" % (f, place or "certain places", source), 110)
        out += ["--   " + text[0]] + ["--     " + line for line in text[1:]]
    out += ["-- [recipe spell ID] = true (free in the world), else the place it stands in (\"\": not named)",
            "FM.CRAFT_FOCUS = {"]
    for spell in sorted(world):
        value = "true" if world[spell] is True else '"%s"' % world[spell]
        out.append("    [%d] = %s, -- %s" % (spell, value, spell_names.get(spell, "?")))
    out += [
        "}",
        "",
        "-- The tools a recipe needs (SpellTotems with TotemCategory and ItemSparse TotemCategoryID): each the items that",
        "-- serve as that tool, any one of them held will do; crafted = true when every one is bound on pickup and made by",
        "-- a recipe, so it is never bought (a Philosopher's Stone). trade/picks/ checks them by ID",
    ]
    for tool in sorted(tool_set, key=lambda x: (x[0], x[1])):
        items, crafted = tool_set[tool]
        name = cat_names.get(tool[1], "?") if tool[0] == "category" else item_names.get(tool[1], "?")
        out.append("local %s = { %s%s } -- %s" % (tool_local(tool), ", ".join(str(i) for i in items),
                                                ", crafted = true" if crafted else "", name))
    out += ["-- [recipe spell ID] = its tools in the client's order", "FM.CRAFT_TOOL = {"]
    for spell in sorted(by_spell):
        out.append("    [%d] = { %s }, -- %s" % (spell, ", ".join(tool_local(x) for x in by_spell[spell]),
                                                 spell_names.get(spell, "?")))
    out += [
        "}",
        "",
        "-- What a vendor asks for a tool's item (ItemSparse BuyPrice, in copper; FRV-532), for one a vendor is known to",
        "-- sell when ForeverArtisan's contacts saw no price: [item ID] = copper",
        "FM.CRAFT_TOOL_PRICE = {",
    ]
    for item in sorted(prices):
        out.append("    [%d] = %d, -- %s" % (item, prices[item], item_names.get(item, "?")))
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
    out += [
        "}",
        "",
        "-- The spell that places a camp feature (ItemEffect SpellID), by which trade/Stations.lua knows that you placed one",
        "-- (FRV-740): [use spell ID] = its item ID",
        "FM.CAMP_USE = {",
    ]
    for spell, item in sorted((uses or {}).items(), key=lambda e: (e[1], e[0])):
        out.append("    [%d] = %d, -- %s" % (spell, item, item_names.get(item, "?")))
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
    focuses = focus_items(t, spells, camps, made)
    station = stations(t, spells, focuses)
    tools = tool_items(t, spells, made)
    focus = world_focuses(t, spells)
    prices = tool_prices(t, tools[1])
    spell_names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"]}
    item_names = {int(r["ID"]): r["Display_lang"] for r in t["ItemSparse"]}
    cat_names = {int(r["ID"]): r["Name_lang"] for r in t["TotemCategory"]}
    lines = render(build, station, tools, camps, spell_names, item_names, focus, prices, cat_names, focuses,
                   camp_spells(t))
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("%d recipes with a station, %d world focuses, %d recipes with tools (%d tools), %d camp features of build %s -> %s"
          % (len(station), len(focus), len(tools[0]), len(tools[1]), len(camps), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
