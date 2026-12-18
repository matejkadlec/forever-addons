#!/usr/bin/env python3
"""Builds Data/Items.lua: every PvP reward that is bought with Honor and marks, for every class and both factions
(FRV-676), from the WoW: Forever client's own tables.

What it reads, and the traps in it:
  - The rewards are the items named "Premier ..." (ItemSparse) and the two insignia trinkets. The tables have no
    faction on them. A set piece takes its set's faction: the set's name starts with a PvP rank title ("Champion's
    Pursuit"), and the client's strings name each title's faction (GlobalStrings PVP_RANK_<n>_<0 Horde | 1 Alliance>;
    "Sergeant" is in both and decides nothing). An item of no set takes the faction of the rank title in its own name
    ("Premier Legionnaire's Magus Sash"), else of the set pieces it shares its first word with ("Premier Magus Belt",
    "Premier Magus Crown"), else of FACTION_BY_HAND; one that gets none stops the tool.
  - A blue piece and the epic one its seal makes of it (ns.ITEMS[blue].epic) share class, faction, slot and that first
    word. Wrist and waist pieces belong to no set but pair the same way.
  - A set may list a piece ItemSparse does not hold (the Horde hunter's blue helmet 272491 in build 1.60.1.71427): its
    slot comes from Item, the rest from its set.
  - Weapons and shields are open to every class in ItemSparse; who can use one is in SkillRaceClassInfo (the weapon
    skill's classes; the left hand also needs Dual Wield).
  - The rank a reward needs is in RenownRewards of the PvP faction's covenant, by its English name.
Prices are not in the tables (the vendor's data), and item stats are read in the game: neither is written.

wago.tools serves the client's tables as CSV, its builds as product "wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_data.py                        # the newest wowf build from wago.tools
  python3 build_data.py --build 1.60.1.71427   # one build
  python3 build_data.py --dir <folder> --build 1.60.1.71427
                                               # the CSVs of TABLES already downloaded into one folder
"""

import argparse
import csv
import io
import json
import os
import re
import sys
import urllib.request

TABLES = ("ItemSparse", "Item", "ItemSet", "ItemSetSpell", "SpellEffect", "RenownRewards", "Covenant", "GlobalStrings",
          "CurrencyTypes", "BattlemasterList", "BattlemasterListXMap", "SkillRaceClassInfo", "ChrClasses")

PREFIX = "Premier "
BLUE, EPIC = 3, 4
FACTIONS = {"0": "Horde", "1": "Alliance"}  # the last part of PVP_RANK_<n>_<faction>
PVP_FACTION = 2800                          # "PvP Rank Points", the major faction

# InventoryType -> our slot
SLOTS = {1: "head", 2: "neck", 3: "shoulder", 5: "chest", 20: "chest", 6: "waist", 7: "legs", 8: "feet", 9: "wrist",
         10: "hands", 12: "trinket", 16: "back", 13: "onehand", 21: "mainhand", 22: "offhand", 17: "twohand",
         15: "ranged", 26: "ranged", 14: "shield", 23: "held"}
ARMOR = ("head", "shoulder", "chest", "wrist", "hands", "waist", "legs", "feet")  # the slots a seal upgrades
WEAPONS = ("onehand", "mainhand", "offhand", "twohand", "ranged", "shield", "held")

# "Premier Emboldened <word> Seal" -> the slot it upgrades
SEAL_NAME = re.compile(r"^Premier Emboldened (\w+) Seal$")
SEAL_SLOTS = {"Head": "head", "Shoulder": "shoulder", "Chest": "chest", "Wrist": "wrist", "Hands": "hands",
              "Belt": "waist", "Legs": "legs", "Feet": "feet"}

# RenownRewards.Description_lang -> what it unlocks: a slot, "weapon", or a seal's slot
RANK_REWARDS = {"Insignia Trinket": "trinket", "Faction Cloak": "back", "Faction Necklace": "neck",
                "Weapon Arsenal": "weapon"}
RANK_SEALS = {"Elite Wrist Upgrade": "wrist", "Elite Waist Upgrade": "waist", "Elite Boot Upgrade": "feet",
              "Elite Glove Upgrade": "hands", "Elite Leg Upgrade": "legs", "Elite Shoulder Upgrade": "shoulder",
              "Elite Chest Upgrade": "chest", "Elite Helmet Upgrade": "head"}

# The items whose names tell no faction: the cloaks ("Sergeant" is a rank of both). 272698 and 272699 are on the
# Stormwind quartermaster's list (the maintainer's vendor record of 2026-12-15); the other two are then the Horde's
FACTION_BY_HAND = {272578: "Horde", 272589: "Horde", 272698: "Alliance", 272699: "Alliance"}

# The PvP trinkets: every plan's first purchase, they have no stats to be judged by
TRINKETS = {274444: "Greater Insignia of the Horde", 274445: "Greater Insignia of the Alliance"}

# The marks of honor; the battleground is the name in front of MARK_NAME
MARKS = (20558, 20559, 20560, 274895)
MARK_NAME = " Mark of Honor"

# Our name -> (currency ID, its name)
CURRENCIES = (("honor", 1792, "Honor Points"), ("rankPoints", 3468, "Rank Points"),
              ("real", 3469, "Tarnished Undermine Real"))
REAL_ITEM = 226404

# Item.SubclassID of a weapon (ClassID 2) -> its SkillLine; a shield is ClassID 4, SubclassID 6
WEAPON_SKILLS = {0: 44, 1: 172, 2: 45, 3: 46, 4: 54, 5: 160, 6: 229, 7: 43, 8: 55, 10: 136, 13: 473, 15: 173, 16: 176,
                 18: 226, 19: 228}
SHIELD_SKILL = 433
DUAL_WIELD = 118

APPLY_AURA = 6      # SpellEffect.Effect
AURA_STAT = 29      # EffectMiscValue_0: the stat
AURA_ATTACK_POWER = 99
AURA_RANGED_ATTACK_POWER = 124
AURA_DAMAGE = 13    # EffectMiscValue_0: the schools
AURA_HEALING = 135
MAGIC = 126         # every school but physical
STATS = {0: "STRENGTH", 1: "AGILITY", 2: "STAMINA", 3: "INTELLECT", 4: "SPIRIT"}

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Data", "Items.lua")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "build_data.py"})
    with urllib.request.urlopen(req, timeout=300) as r:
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


def by_id(table):
    return {int(r["ID"]): r for r in table}


def rank_titles(t):
    """[rank title] = its faction, of the titles only one faction has."""
    found = {}
    for r in t["GlobalStrings"]:
        m = re.match(r"^PVP_RANK_\d+_([01])$", r["BaseTag"])
        if m:
            found.setdefault(r["TagText_lang"], set()).add(FACTIONS[m.group(1)])
    titles = {title: next(iter(f)) for title, f in found.items() if len(f) == 1}
    if not titles:
        sys.exit("no rank title found: is the CSV GlobalStrings?")
    return titles


def split_title(name, titles):
    """(the rank title the name starts with or None, the name behind it)."""
    for title in titles:
        if name.startswith(title + "'s "):
            return title, name[len(title) + 3:]
    return None, name


def stem_of(name, titles):
    """The word a reward shares with the others of its line: "Premier Legionnaire's Magus Sash" -> "Magus"."""
    return split_title(name[len(PREFIX):], titles)[1].split(" ")[0]


def class_bits(t):
    """[class file] = its bit in the class masks."""
    return {r["Filename"]: 1 << (int(r["ID"]) - 1) for r in t["ChrClasses"]}


def skill_masks(t):
    """[skill line] = the mask of the classes that can learn it."""
    out = {}
    for r in t["SkillRaceClassInfo"]:
        out[int(r["SkillID"])] = out.get(int(r["SkillID"]), 0) | int(r["ClassMask"])
    return out


def usable_by(item, slot, allowable, masks, every):
    """The mask of the classes that can use a reward, None for every class."""
    if allowable != -1:
        return allowable & every
    if int(item["ClassID"]) == 2:
        sub = int(item["SubclassID"])
        if sub not in WEAPON_SKILLS:
            sys.exit("item %s: weapon subclass %d is not in WEAPON_SKILLS" % (item["ID"], sub))
        mask = masks.get(WEAPON_SKILLS[sub], 0)
        if slot == "offhand":
            mask &= masks.get(DUAL_WIELD, 0)
    elif slot == "shield":
        mask = masks.get(SHIELD_SKILL, 0)
    else:
        return None
    if not mask & every:
        sys.exit("item %s: no class can use it (is the CSV SkillRaceClassInfo?)" % item["ID"])
    return mask & every


def reward_sets(t, titles):
    """[set ID] = { name, faction, pieces } of the sets that hold a Premier item."""
    ours = {int(r["ItemSet"]) for r in t["ItemSparse"] if r["Display_lang"].startswith(PREFIX)} - {0}
    out = {}
    for r in t["ItemSet"]:
        sid = int(r["ID"])
        if sid in ours:
            title = split_title(r["Name_lang"], titles)[0]
            if not title:
                sys.exit("set %d %s: no rank title of one faction in its name" % (sid, r["Name_lang"]))
            pieces = [int(r["ItemID_%d" % i]) for i in range(17)]
            out[sid] = {"name": r["Name_lang"], "faction": titles[title], "pieces": sorted(p for p in pieces if p > 0)}
    missing = ours - set(out)
    if missing:
        sys.exit("sets not in ItemSet: %s" % sorted(missing))
    return out


def rewards(t, sets, titles):
    """[item ID] = { name, slot, quality, classes, faction, set, stem, epic } of every reward but the seals."""
    items, sparse = by_id(t["Item"]), by_id(t["ItemSparse"])
    every = sum(class_bits(t).values())
    masks = skill_masks(t)

    def slot_of(i):
        inventory = int(items[i]["InventoryType"]) if i in items else 0
        if inventory not in SLOTS:
            sys.exit("item %d: inventory type %d is no slot of SLOTS" % (i, inventory))
        return SLOTS[inventory]

    out = {}
    for i, r in sorted(sparse.items()):
        name = r["Display_lang"]
        if not name.startswith(PREFIX) or SEAL_NAME.match(name):
            continue
        slot, sid = slot_of(i), int(r["ItemSet"])
        if sid and i not in sets[sid]["pieces"]:
            sys.exit("item %d %s: its set %d does not list it" % (i, name, sid))
        quality = int(r["OverallQualityID"])
        if quality not in (BLUE, EPIC):
            sys.exit("item %d %s: quality %d" % (i, name, quality))
        out[i] = {"name": name, "slot": slot, "quality": quality, "set": sid or None, "stem": stem_of(name, titles),
                  "classes": usable_by(items[i], slot, int(r["AllowableClass"]), masks, every)}

    # a piece only its set knows: quality, classes and stem are those of the set's other pieces
    for sid, s in sorted(sets.items()):
        known = [out[p] for p in s["pieces"] if p in out]
        alike = {(k["quality"], k["classes"], k["stem"]) for k in known}
        if len(alike) != 1:
            sys.exit("set %d %s: its pieces differ in quality, class or name: %s" % (sid, s["name"], sorted(alike, key=str)))
        s["quality"], s["classes"], stem = alike.pop()
        for p in s["pieces"]:
            if p not in out:
                out[p] = {"name": "(%s, not in ItemSparse)" % s["name"], "slot": slot_of(p), "quality": s["quality"],
                          "set": sid, "stem": stem, "classes": s["classes"]}

    for i, name in TRINKETS.items():
        if i not in sparse or sparse[i]["Display_lang"] != name:
            sys.exit("item %d is not %s" % (i, name))
        out[i] = {"name": name, "slot": slot_of(i), "quality": int(sparse[i]["OverallQualityID"]), "set": None,
                  "stem": None, "classes": None, "faction": name.rsplit(" ", 1)[1], "essential": True}

    add_factions(out, sets, titles)
    add_epics(out)
    return out


def add_factions(items, sets, titles):
    """The faction of each reward (this file's head says from what); one that gets none stops the tool."""
    stems = {}
    for r in items.values():
        if r["set"]:
            r["faction"] = sets[r["set"]]["faction"]
            stems.setdefault(r["stem"], set()).add(r["faction"])
    for i, r in sorted(items.items()):
        if "faction" in r:
            continue
        title = split_title(r["name"][len(PREFIX):], titles)[0]
        shared = stems.get(r["stem"], set())
        if title:
            r["faction"] = titles[title]
        elif len(shared) == 1:
            r["faction"] = next(iter(shared))
        elif i in FACTION_BY_HAND:
            r["faction"] = FACTION_BY_HAND[i]
        else:
            sys.exit("item %d %s: no faction in its name: look where it is sold and add it to FACTION_BY_HAND"
                     % (i, r["name"]))


def add_epics(items):
    """r["epic"] of every blue armor piece: the epic one of the same class, faction, slot and line."""
    def key(r):
        return r["classes"], r["faction"], r["slot"], r["stem"]

    epics = {}
    for i, r in sorted(items.items()):
        if r["slot"] in ARMOR and r["quality"] == EPIC:
            if key(r) in epics:
                sys.exit("items %d and %d: two epic pieces of one line and slot" % (epics[key(r)], i))
            epics[key(r)] = i
    for i, r in sorted(items.items()):
        if r["slot"] in ARMOR and r["quality"] == BLUE:
            if key(r) not in epics:
                sys.exit("item %d %s: no epic counterpart, or two blue pieces share one" % (i, r["name"]))
            r["epic"] = epics.pop(key(r))
    if epics:
        sys.exit("epic pieces without a blue one: %s" % sorted(epics.values()))


def set_bonuses(t, sets):
    """[set ID] = [(pieces needed, spell ID, { stat: amount } or {}), ...]; a bonus that is no stat has none."""
    bonuses = {sid: [] for sid in sets}
    for r in t["ItemSetSpell"]:
        if int(r["ItemSetID"]) in bonuses:
            bonuses[int(r["ItemSetID"])].append((int(r["Threshold"]), int(r["SpellID"])))
    wanted = {spell for b in bonuses.values() for _, spell in b}
    effects = {}
    for r in t["SpellEffect"]:
        if int(r["SpellID"]) in wanted:
            effects.setdefault(int(r["SpellID"]), []).append(r)
    out = {}
    for sid, b in bonuses.items():
        if not b:
            sys.exit("set %d %s: no bonus (is the CSV ItemSetSpell?)" % (sid, sets[sid]["name"]))
        out[sid] = [(pieces, spell, bonus_stats(effects.get(spell, []))) for pieces, spell in sorted(b)]
    return out


def bonus_stats(effects):
    """A bonus spell's stats by the names C_Item.GetItemStats gives an item's; {} when any part of it is no stat."""
    stats, damage, healing, melee, ranged = {}, 0, 0, 0, 0
    for r in effects:
        if int(r["Effect"]) != APPLY_AURA:
            return {}
        aura, misc, amount = int(r["EffectAura"]), int(r["EffectMiscValue_0"]), int(round(float(r["EffectBasePointsF"])))
        if aura == AURA_STAT and misc in STATS:
            stats["ITEM_MOD_%s_SHORT" % STATS[misc]] = amount
        elif aura == AURA_ATTACK_POWER:
            melee = amount
        elif aura == AURA_RANGED_ATTACK_POWER:
            ranged = amount
        elif aura == AURA_DAMAGE and misc == MAGIC:
            damage = amount
        elif aura == AURA_HEALING:
            healing = amount
        else:
            return {}
    # an item's attack power counts for melee and ranged, its spell power for damage and healing: equal parts are one
    for both, one, other, name_one, name_other in (
            ("ATTACK_POWER", melee, ranged, "MELEE_ATTACK_POWER", "RANGED_ATTACK_POWER"),
            ("SPELL_POWER", damage, healing, "SPELL_DAMAGE_DONE", "SPELL_HEALING_DONE")):
        if one and one == other:
            stats["ITEM_MOD_%s_SHORT" % both] = one
        else:
            if one:
                stats["ITEM_MOD_%s_SHORT" % name_one] = one
            if other:
                stats["ITEM_MOD_%s_SHORT" % name_other] = other
    return stats


def rank_locks(t):
    """({ slot: rank }, { a seal's slot: rank }) from the PvP faction's renown rewards."""
    covenants = {int(r["ID"]) for r in t["Covenant"] if int(r["FactionID"]) == PVP_FACTION}
    ranks, seals = {}, {}
    for r in t["RenownRewards"]:
        if int(r["CovenantID"]) not in covenants:
            continue
        what, rank = r["Description_lang"], int(r["Level"])
        if what in RANK_SEALS:
            seals[RANK_SEALS[what]] = rank
        elif what in RANK_REWARDS:
            kind = RANK_REWARDS[what]
            for slot in WEAPONS if kind == "weapon" else (kind,):
                ranks[slot] = rank
    missing = (set(WEAPONS) | {"trinket", "back", "neck"}) - set(ranks) | set(ARMOR) - set(seals)
    if missing:
        sys.exit("no rank in RenownRewards for: %s" % ", ".join(sorted(missing)))
    return ranks, seals


def seals(t, locks):
    """[slot] = (the seal's item ID, the rank it needs)."""
    out = {}
    for r in t["ItemSparse"]:
        m = SEAL_NAME.match(r["Display_lang"])
        if m:
            slot = SEAL_SLOTS.get(m.group(1))
            if not slot or slot in out:
                sys.exit("item %s %s: a seal of no slot of SEAL_SLOTS, or a second one" % (r["ID"], r["Display_lang"]))
            out[slot] = (int(r["ID"]), locks[slot])
    missing = set(ARMOR) - set(out)
    if missing:
        sys.exit("no seal for: %s" % ", ".join(sorted(missing)))
    return out


def marks(t):
    """[(item ID, battleground ID, instance map ID, the battleground's name), ...]"""
    sparse = by_id(t["ItemSparse"])
    grounds = {r["Name_lang"]: int(r["ID"]) for r in t["BattlemasterList"]}
    maps = {}
    for r in t["BattlemasterListXMap"]:
        maps.setdefault(int(r["BattlemasterListID"]), []).append(int(r["MapID"]))
    out = []
    for item in MARKS:
        name = sparse[item]["Display_lang"] if item in sparse else ""
        ground = grounds.get(name[:-len(MARK_NAME)]) if name.endswith(MARK_NAME) else None
        if not ground or len(maps.get(ground, [])) != 1:
            sys.exit("item %d %r: no battleground of that name with one map" % (item, name))
        out.append((item, ground, maps[ground][0], name[:-len(MARK_NAME)]))
    return out


def check_currencies(t):
    names = {int(r["ID"]): r["Name_lang"] for r in t["CurrencyTypes"]}
    for _, i, name in CURRENCIES:
        if names.get(i) != name:
            sys.exit("currency %d is %r, not %s" % (i, names.get(i), name))


def build_lua(t, build):
    """The whole of Data/Items.lua."""
    titles = rank_titles(t)
    sets = reward_sets(t, titles)
    items = rewards(t, sets, titles)
    bonuses = set_bonuses(t, sets)
    ranks, seal_ranks = rank_locks(t)
    seal_items = seals(t, seal_ranks)
    check_currencies(t)
    out = [
        "local _, ns = ...",
        "",
        "-- The PvP rewards bought with Honor and marks (FRV-676), from the WoW: Forever client's own tables (build",
        "-- %s, read through wago.tools, product wowf)." % build,
        "-- Made by tools/build_data.py: never edit by hand, run it again after a client patch (AGENTS.md, The data).",
        "",
        'ns.DATA_BUILD = "%s"' % build,
        "",
        "-- [class file] = its bit in the class masks below",
        "ns.CLASS_BITS = {",
    ]
    for name, bit in sorted(class_bits(t).items(), key=lambda c: c[1]):
        out.append("    %s = %d," % (name, bit))
    out += [
        "}",
        "",
        "-- [item ID] = { slot, quality (3 blue, 4 epic), faction, classes = the mask of the classes that can use it (none:",
        "-- every class), set = its item set (none: no set), epic = the epic piece a seal makes of this blue one (by name,",
        "-- class and slot), essential = the PvP trinket }. The rank a reward needs: ns.RANKS by its slot (a blue armor piece",
        "-- needs none), an epic armor piece ns.SEALS by its slot",
        "ns.ITEMS = {",
    ]
    for i in sorted(items):
        r = items[i]
        fields = ['slot = "%s"' % r["slot"], "quality = %d" % r["quality"], 'faction = "%s"' % r["faction"]]
        fields += ["%s = %d" % (k, r[k]) for k in ("classes", "set", "epic") if r.get(k)]
        if r.get("essential"):
            fields.append("essential = true")
        out.append("    [%d] = { %s }, -- %s" % (i, ", ".join(fields), r["name"]))
    out += [
        "}",
        "",
        "-- [item set ID] = { quality, faction, classes, pieces = item IDs, bonuses = { { pieces = how many are needed,",
        "-- spell, stats = { by the names C_Item.GetItemStats gives }, none for a bonus that is no stat }, ... } }",
        "ns.SETS = {",
    ]
    for sid in sorted(sets):
        s = sets[sid]
        out.append("    [%d] = { -- %s" % (sid, s["name"]))
        out.append('        quality = %d, faction = "%s", classes = %d,' % (s["quality"], s["faction"], s["classes"]))
        out.append("        pieces = { %s }," % ", ".join(str(p) for p in s["pieces"]))
        out.append("        bonuses = {")
        for pieces, spell, stats in bonuses[sid]:
            text = ", stats = { %s }" % ", ".join("%s = %d" % kv for kv in sorted(stats.items())) if stats else ""
            out.append("            { pieces = %d, spell = %d%s }," % (pieces, spell, text))
        out += ["        },", "    },"]
    out += [
        "}",
        "",
        "-- [armor slot] = { item = the seal that makes the blue piece of that slot its epic one, rank = the rank it needs }",
        "ns.SEALS = {",
    ]
    for slot in ARMOR:
        out.append("    %s = { item = %d, rank = %d }," % ((slot,) + seal_items[slot]))
    out += [
        "}",
        "",
        "-- [slot] = the rank its reward needs (RenownRewards)",
        "ns.RANKS = {",
    ]
    for slot in ("trinket", "back", "neck") + WEAPONS:
        out.append("    %s = %d," % (slot, ranks[slot]))
    out += [
        "}",
        "",
        "-- The marks of honor: { item, battleground = its BattlemasterList ID, map = its instance map }",
        "ns.MARKS = {",
    ]
    for item, ground, instance, name in marks(t):
        out.append("    { item = %d, battleground = %d, map = %d }, -- %s" % (item, ground, instance, name))
    out += [
        "}",
        "",
        "-- Currency IDs (their caps are read in the game)",
        "ns.CURRENCIES = {",
    ]
    for key, i, name in CURRENCIES:
        out.append("    %s = %d, -- %s" % (key, i, name))
    out += [
        "}",
        "-- The major faction whose renown level is the PvP rank",
        "ns.RANK_FACTION = %d" % PVP_FACTION,
        "-- An item also named Tarnished Undermine Real; in the live game the Reals are the currency above",
        "ns.REAL_ITEM = %d" % REAL_ITEM,
    ]
    return "\n".join(out) + "\n", items, sets


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71427 (default: the newest)")
    ap.add_argument("--dir", help="a folder with the tables' CSVs already downloaded (needs --build for the header)")
    args = ap.parse_args()
    if args.dir and not args.build:
        ap.error("--dir needs --build (the build the CSVs are from)")
    build = args.build or newest_build()
    text, items, sets = build_lua({name: rows(args.dir, name, build) for name in TABLES}, build)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("%d rewards, %d sets of build %s -> %s" % (len(items), len(sets), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
