#!/usr/bin/env python3
"""Builds Data/Enchants.lua: every enchant and every item that improves a piece of gear for good (armor kits, scopes,
arcanums, mantles, ...), with its stats, reagents and skill (FRV-684), from the WoW: Forever client's own tables.

What it reads, and the traps in it:
  - An enchanting recipe is a spell of SkillLine 333 with a SpellEffect of kind 53 (enchant an item for good); its
    EffectMiscValue_0 is the enchantment, the ID an item's link carries. An item does the same with its Use spell.
  - An enchantment (SpellItemEnchantment) has up to three effects: 2 weapon damage, 4 armor and 5 a stat carry their
    number themselves; 3 is a spell worn with the item, whose auras (SpellEffect) carry the numbers; 1 is a chance on
    hit and 7 a use, whose worth is no number (unknown = true; Data/EnchantValues.lua names one for some of them).
  - Its text may hold $k1 to $k3 (the numbers of its own effects) and $<spell>s1 or M1 (an effect of that spell).
  - Text and effect disagree for a few. The recipe's or the item's own description decides, and the tool prints it.
  - The skill of a recipe is the one its formula item asks for. A trainer's recipe has none in the tables: it gets the
    skill at which it turns yellow (SkillLineAbility), marked yellow = true.
  - The recipes of the category "SEASON OF DISCOVERY" are leftovers of another game, "QAEnchant ..." and "[PH] ..."
    are Blizzard's tests: left out, like what only helps a profession or the mount.

wago.tools serves the client's tables as CSV, its builds as product "wowf". Standard library only, Python 3.8+.

Usage (from anywhere; rerun it after a client patch and bump the AddOn's version):
  python3 build_enchants.py                        # the newest wowf build from wago.tools
  python3 build_enchants.py --build 1.60.1.71542   # one build
  python3 build_enchants.py --dir tables --build 1.60.1.71542   # tables downloaded before
"""

import argparse
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_data import by_id, class_bits, newest_build, rows  # noqa: E402

TABLES = ("ItemSparse", "ItemEffect", "ItemXItemEffect", "Spell", "SpellName", "SpellEffect", "SpellEquippedItems",
          "SpellItemEnchantment", "SpellReagents", "SkillLine", "SkillLineAbility", "TradeSkillCategory", "ChrClasses")

ENCHANTING = 333
OLD_CATEGORY = "SEASON OF DISCOVERY"
TEST_NAMES = ("QAEnchant", "[PH]")

ENCHANT_ITEM, APPLY_AURA, CREATE_ITEM, CREATE_LOOT = 53, 6, 24, 157     # SpellEffect.Effect
ON_USE, TEACHES = 0, 6                                                  # ItemEffect.TriggerType
HIT_SPELL, DAMAGE, WORN_SPELL, ARMOR, STAT = 1, 2, 3, 4, 5              # SpellItemEnchantment.Effect_<n>

# InventoryType -> our slot; the hands' places go by the item class instead
SLOTS = {1: "head", 2: "neck", 3: "shoulder", 5: "chest", 20: "chest", 6: "waist", 7: "legs", 8: "feet", 9: "wrist",
         10: "hands", 16: "back", 14: "shield", 23: "held"}
WEAPON, ARMOR_CLASS, SHIELD = 2, 4, 6
# The weapon kinds (Item.SubclassID) of a place; thrown weapons, wands and fishing poles take no enchant
KINDS = {"onehand": (0, 4, 7, 13, 15), "twohand": (1, 5, 6, 8, 10), "ranged": (2, 3, 18)}
ORDER = ("head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "onehand", "twohand",
         "ranged", "shield", "held")

# The argument of an enchantment's stat effect -> our stats
MODS = {3: "AGILITY", 4: "STRENGTH", 5: "INTELLECT", 6: "SPIRIT", 7: "STAMINA", 12: "DEFENSE_SKILL", 38: "ATTACK_POWER",
        41: "SPELL_HEALING_DONE", 42: "SPELL_DAMAGE_DONE", 43: "MANA_REGENERATION", 45: "SPELL_POWER",
        51: "FIRE_RESISTANCE", 84: "HOLY_DAMAGE", 86: "NATURE_DAMAGE", 89: "ARCANE_DAMAGE"}
SKINNING_MOD = 114
ATTRIBUTES = {0: "STRENGTH", 1: "AGILITY", 2: "STAMINA", 3: "INTELLECT", 4: "SPIRIT"}
# A school's bit -> its name
SCHOOLS = {2: "HOLY", 4: "FIRE", 8: "NATURE", 16: "FROST", 32: "SHADOW", 64: "ARCANE"}
MAGIC = 126
# The auras of a worn spell with one meaning -> our stat
AURAS = {34: "HEALTH", 35: "MANA", 85: "MANA_REGENERATION", 49: "DODGE_PERCENT", 51: "BLOCK_PERCENT",
         52: "CRIT_PERCENT", 57: "SPELL_CRIT_PERCENT", 54: "HIT_PERCENT", 55: "SPELL_HIT_PERCENT", 290: "CRIT_PERCENT",
         274: "BLOCK_VALUE", 31: "SPEED_PERCENT", 154: "STEALTH", 10: "THREAT_PERCENT", 674: "ARMOR"}
# The auras of attack and casting speed -> whose it is
HASTES = {319: {"MELEE"}, 140: {"RANGED"}, 342: {"MELEE", "RANGED"}, 65: {"SPELL"}}
AURA_STAT, AURA_RESISTANCE, AURA_AP, AURA_RAP, AURA_DAMAGE, AURA_HEALING, AURA_SKILL, AURA_MOUNT = \
    29, 22, 99, 124, 13, 135, 30, 130
DEFENSE = 95

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Data", "Enchants.lua")


def grouped(table, key):
    out = {}
    for r in table:
        out.setdefault(int(r[key]), []).append(r)
    return out


def number(text):
    """A CSV number: an int where it is whole."""
    value = float(text)
    return int(value) if value == int(value) else value


class Tables:
    """The client's tables by the IDs the tool looks them up with."""

    def __init__(self, t):
        self.items = by_id(t["ItemSparse"])
        self.enchantments = by_id(t["SpellItemEnchantment"])
        self.names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"]}
        self.descriptions = {int(r["ID"]): r["Description_lang"] for r in t["Spell"]}
        self.effects = grouped(t["SpellEffect"], "SpellID")
        self.fits = {int(r["SpellID"]): r for r in t["SpellEquippedItems"]}
        self.reagents = {int(r["SpellID"]): r for r in t["SpellReagents"]}
        self.abilities = grouped(t["SkillLineAbility"], "Spell")
        self.skills = {int(r["ID"]): r["DisplayName_lang"] for r in t["SkillLine"]}
        self.old = {int(r["ID"]) for r in t["TradeSkillCategory"] if r["Name_lang"] == OLD_CATEGORY}
        if not self.old:
            sys.exit("no category %s: is the CSV TradeSkillCategory?" % OLD_CATEGORY)
        self.every_class = sum(class_bits(t).values())
        effects = by_id(t["ItemEffect"])
        self.uses, self.teachers = {}, {}   # [spell] = the items that use it, teach it
        for r in t["ItemXItemEffect"]:
            item, effect = int(r["ItemID"]), effects.get(int(r["ItemEffectID"]))
            if effect and item in self.items:
                group = {ON_USE: self.uses, TEACHES: self.teachers}.get(int(effect["TriggerType"]))
                if group is not None:
                    group.setdefault(int(effect["SpellID"]), []).append(item)
        self.makers = {}                    # [item] = the recipes that make it
        for spell, effect_rows in self.effects.items():
            for e in effect_rows:
                if int(e["Effect"]) in (CREATE_ITEM, CREATE_LOOT) and spell in self.abilities:
                    self.makers.setdefault(int(e["EffectItemType"]), []).append(spell)

    def enchantment_of(self, spell):
        """The enchantment a spell puts on an item for good, None when it does none."""
        for e in self.effects.get(spell, ()):
            if int(e["Effect"]) == ENCHANT_ITEM:
                return int(e["EffectMiscValue_0"])
        return None

    def worn_effects(self, spell):
        return sorted(self.effects.get(spell, ()), key=lambda e: int(e["EffectIndex"]))


def bits(mask, names):
    return [names[b] for b in sorted(names) if mask & b]


def stats_of_spell(t, spell, stats):
    """Add the stats of a spell worn with the item. Returns (whether every effect was one, whether it is only of use for
    a profession or the mount)."""
    known, off_topic = True, False
    damage, healing, powers, haste = {}, 0, {}, {}
    for e in t.worn_effects(spell):
        amount, misc, aura = number(e["EffectBasePointsF"]), int(e["EffectMiscValue_0"]), int(e["EffectAura"])
        if int(e["Effect"]) != APPLY_AURA:
            known = False
        elif aura == AURA_STAT:
            for stat in ATTRIBUTES.values() if misc == -1 else [ATTRIBUTES[misc]]:
                stats[stat] = stats.get(stat, 0) + amount
        elif aura == AURA_RESISTANCE:
            for school in bits(misc, SCHOOLS):
                stats[school + "_RESISTANCE"] = amount
        elif aura in (AURA_AP, AURA_RAP):
            powers[aura] = amount
        elif aura == AURA_DAMAGE:
            damage[misc] = amount
        elif aura == AURA_HEALING:
            healing = amount
        elif aura == AURA_SKILL and misc == DEFENSE:
            stats["DEFENSE_SKILL"] = amount
        elif aura in (AURA_SKILL, AURA_MOUNT):
            off_topic = True
        elif aura in HASTES:
            for kind in HASTES[aura]:
                haste[kind] = amount
        elif aura in AURAS:
            stats[AURAS[aura]] = amount
        else:
            known = False
    # attack power for both kinds of attacks is one stat on an item
    if AURA_AP in powers:
        stats["ATTACK_POWER"] = powers[AURA_AP]
    elif AURA_RAP in powers:
        stats["RANGED_ATTACK_POWER"] = powers[AURA_RAP]
    if "MELEE" in haste and "RANGED" in haste:
        stats["HASTE_PERCENT"] = haste.pop("MELEE")
        del haste["RANGED"]
    for kind, amount in haste.items():
        stats[kind + "_HASTE_PERCENT"] = amount
    for mask, amount in damage.items():
        if mask & MAGIC != MAGIC:
            for school in bits(mask, SCHOOLS):
                stats[school + "_DAMAGE"] = amount
        elif amount == healing:
            stats["SPELL_POWER"], healing = amount, 0
        else:
            stats["SPELL_DAMAGE_DONE"] = amount
    if healing:
        stats["SPELL_HEALING_DONE"] = healing
    return known, off_topic


def resolve(t, text, amounts):
    """The enchantment's text with its numbers put in."""
    def own(m):
        n = int(m.group(1)) - 1
        return str(amounts[n]) if n < len(amounts) else m.group(0)

    def other(m):
        for e in t.effects.get(int(m.group(1)), ()):
            if int(e["EffectIndex"]) == int(m.group(2)) - 1:
                return str(number(e["EffectBasePointsF"]))
        return m.group(0)

    return re.sub(r"\$(\d+)[sSmM](\d)", other, re.sub(r"\$k(\d)", own, text))


def read_enchantment(t, enchant, description, notes):
    """{ text, stats, unknown } of an enchantment; None for one that only helps a profession or the mount."""
    row = t.enchantments[enchant]
    stats, amounts, unknown = {}, [], False
    for n in range(3):
        kind, amount, arg = (int(row["%s_%d" % (k, n)]) for k in ("Effect", "EffectPointsMin", "EffectArg"))
        amounts.append(amount)
        if kind == DAMAGE:
            stats["WEAPON_DAMAGE"] = amount
        elif kind == ARMOR:
            stats["ARMOR"] = stats.get("ARMOR", 0) + amount
        elif kind == STAT and arg == SKINNING_MOD:
            return None
        elif kind == STAT and arg in MODS:
            stats[MODS[arg]] = stats.get(MODS[arg], 0) + amount
        elif kind == WORN_SPELL:
            known, off_topic = stats_of_spell(t, arg, stats)
            if off_topic:
                return None
            unknown = unknown or not known
        elif kind != 0:
            unknown = True
    healing = stats.get("SPELL_HEALING_DONE")
    if healing and healing == stats.get("SPELL_DAMAGE_DONE"):
        stats["SPELL_POWER"] = stats.pop("SPELL_HEALING_DONE")
        del stats["SPELL_DAMAGE_DONE"]
    text = resolve(t, row["Name_lang"], amounts)
    if "$" in text:
        unknown = True
    said = re.findall(r"\d+", text)
    if not unknown and len(stats) == 1 and len(said) == 1:
        stat, amount = next(iter(stats.items()))
        if int(said[0]) != abs(amount):
            # the description has the last word; the effect counts when it names neither
            if re.search(r"\b%s\b" % said[0], description) and not re.search(r"\b%s\b" % abs(amount), description):
                stats[stat] = int(said[0])
            else:
                text = text.replace(said[0], str(abs(amount)))
            notes.append("enchantment %d: its text says %s, its effect %s; by the description %s" % (
                enchant, said[0], amount, stats[stat]))
    return {"text": text, "stats": {k: v for k, v in stats.items() if v}, "unknown": unknown}


def places(fit):
    """(the slots a spell's enchant goes on, the weapon kinds when it does not take every kind of those slots)."""
    item_class, slots, kinds = (int(fit[k]) for k in ("EquippedItemClass", "EquippedItemInvTypes", "EquippedItemSubclass"))
    if item_class == WEAPON:
        found, some = [], []
        for place, subclasses in KINDS.items():
            taken = [s for s in subclasses if kinds >> s & 1]
            if taken:
                found.append(place)
                some += taken if len(taken) < len(subclasses) else []
        return found, some
    if item_class != ARMOR_CLASS:
        return [], []
    found = {SLOTS[i] for i in SLOTS if slots >> i & 1}
    if not slots and kinds >> SHIELD & 1:
        found.add("shield")
    return [s for s in ORDER if s in found], []


def reagents_of(t, spell):
    row, out = t.reagents.get(spell), []
    for n in range(8):
        if row and int(row["Reagent_%d" % n]) > 0:
            out.append((int(row["Reagent_%d" % n]), int(row["ReagentCount_%d" % n])))
    return out


def learned(t, spell, entry):
    """Put a recipe's skill, its formula (or pattern, ...) and its reagents in an entry."""
    teachers = sorted(i for i in t.teachers.get(spell, ()) if not t.items[i]["Display_lang"].startswith(TEST_NAMES))
    if teachers:
        entry["formula"] = teachers[0]
        entry["skill"] = int(t.items[teachers[0]]["RequiredSkillRank"])
    else:
        entry["skill"], entry["yellow"] = int(t.abilities[spell][0]["TrivialSkillLineRankLow"]), True
    entry["reagents"] = reagents_of(t, spell)


def is_test(name):
    return name.startswith(TEST_NAMES)


def enchants(tables):
    """([spell] = the entry of an enchant or of an item's Use, the notes to print)."""
    t, out, notes = Tables(tables), {}, []

    def entry(spell, name):
        enchant = t.enchantment_of(spell)
        if enchant not in t.enchantments or spell not in t.fits:
            return None
        slots, kinds = places(t.fits[spell])
        read = read_enchantment(t, enchant, t.descriptions.get(spell, ""), notes) if slots else None
        if read:
            read.update(name=name, enchant=enchant, slots=slots, kinds=kinds)
        return read

    for spell, abilities in t.abilities.items():
        name = t.names.get(spell, "")
        if int(abilities[0]["SkillLine"]) != ENCHANTING or is_test(name) \
                or int(abilities[0]["TradeSkillCategoryID"]) in t.old:
            continue
        one = entry(spell, name)
        if one:
            one["profession"] = t.skills[ENCHANTING]
            learned(t, spell, one)
            out[spell] = one
    for spell, items in t.uses.items():
        if spell in t.abilities or is_test(t.names.get(spell, "")):
            continue
        items = sorted(i for i in items if not is_test(t.items[i]["Display_lang"]))
        # one a profession makes comes before one of the same Use that nobody does
        items.sort(key=lambda i: i not in t.makers)
        one = items and entry(spell, t.items[items[0]]["Display_lang"])
        if one:
            one["item"] = items[0]
            classes = int(t.items[items[0]]["AllowableClass"]) & t.every_class
            if classes != t.every_class:
                one["classes"] = classes
            maker = min(t.makers.get(items[0], ()), default=None)
            if maker:
                one["profession"] = t.skills[int(t.abilities[maker][0]["SkillLine"])]
                learned(t, maker, one)
                one["recipe"] = maker
            out[spell] = one
    if not out:
        sys.exit("no enchant found: are the CSVs of the Forever client?")
    return out, notes


def lua_string(text):
    return '"%s"' % text.replace("\\", "\\\\").replace('"', '\\"')


def build_lua(tables, build):
    """(the Lua file, the entries, the notes)."""
    found, notes = enchants(tables)
    lines = ["local _, ns = ...", "",
             "-- Made by tools/build_enchants.py from the client's tables (build %s): never edit by hand." % build, "",
             "-- [spell] = an enchant, or the Use of an item that improves gear for good: { name, enchant = the ID an",
             "-- item's link carries, slots (onehand, twohand and ranged for weapons; kinds = the weapon subclasses when",
             "-- not every kind of them), text = the game's, stats = { [stat] = amount }, unknown = true: the text's",
             "-- amount is not known, item = the one used, classes = a mask when not every class can use it, profession,",
             "-- skill = the one to learn it, yellow = true: the one at which a trainer's recipe turns yellow, the tables",
             "-- do not hold more, formula = the item that teaches it, recipe = the spell that makes the item (without",
             "-- one the enchant's own spell is the recipe), reagents = { { item, count }, ... } }. An item without a",
             "-- profession is from a quest or a drop",
             "ns.ENCHANTS = {"]
    for spell in sorted(found):
        e = found[spell]
        parts = ["name = " + lua_string(e["name"]), "enchant = %d" % e["enchant"],
                 "slots = { %s }" % ", ".join(lua_string(s) for s in e["slots"])]
        if e["kinds"]:
            parts.append("kinds = { %s }" % ", ".join("[%d] = true" % k for k in sorted(e["kinds"])))
        parts.append("text = " + lua_string(e["text"]))
        parts.append("stats = { %s }" % ", ".join("%s = %s" % (k, v) for k, v in sorted(e["stats"].items()))
                     if e["stats"] else "stats = {}")
        if e["unknown"]:
            parts.append("unknown = true")
        for key in ("item", "classes", "profession", "skill", "yellow", "formula", "recipe"):
            if key in e:
                value = e[key]
                parts.append("%s = %s" % (key, "true" if value is True else lua_string(value)
                                          if isinstance(value, str) else value))
        if e.get("reagents"):
            parts.append("reagents = { %s }" % ", ".join("{ %d, %d }" % r for r in e["reagents"]))
        lines.append("    [%d] = { %s }," % (spell, ", ".join(parts)))
    lines[-1] = lines[-1][:-1]
    lines += ["}", ""]
    return "\n".join(lines), found, notes


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", help="wowf build, e.g. 1.60.1.71542 (default: the newest)")
    ap.add_argument("--dir", help="a folder with the tables' CSVs already downloaded (needs --build for the header)")
    args = ap.parse_args()
    if args.dir and not args.build:
        ap.error("--dir needs --build (the build the CSVs are from)")
    build = args.build or newest_build()
    text, found, notes = build_lua({name: rows(args.dir, name, build) for name in TABLES}, build)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    for note in notes:
        print(note)
    print("%d enchants and items, %d with an amount not known, of build %s -> %s" % (
        len(found), sum(e["unknown"] for e in found.values()), build, os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
