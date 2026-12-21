#!/usr/bin/env python3
"""ForeverPvPGearing's tools/build_enchants.py (FRV-684) on small made-up tables: an enchanting recipe's slots,
enchantment, stats, reagents and skill; an amount its text takes from the effect; the formula item; an armor kit read
from its item; a shield's and a weapon's places; what is left out (tests, another game's leftovers, what only helps a
profession); an amount nobody knows; a text and effect that disagree; the Lua file it writes. Standard library only; run
from the repository root (tests/run.sh).
"""
import importlib.util
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverPvPGearing", "tools", "build_enchants.py")
    spec = importlib.util.spec_from_file_location("build_enchants", path)
    module = importlib.util.module_from_spec(spec)
    sys.modules["build_enchants"] = module
    spec.loader.exec_module(module)
    return module


be = load_tool()

LEATHERWORKING = 165
FEET, WRIST, HANDS, CHEST = 1 << 8, 1 << 9, 1 << 10, 1 << 5
WORN, STAT, HIT = be.WORN_SPELL, be.STAT, be.HIT_SPELL
AGILITY, STAMINA = 3, 7


def rows(*dicts):
    """CSV rows: every value a string, as csv.DictReader gives them."""
    return [{k: str(v) for k, v in d.items()} for d in dicts]


class World:
    """The tables, filled enchant by enchant."""

    def __init__(self):
        self.items, self.item_effects, self.links = [], [], []
        self.names, self.texts, self.effects, self.fits = [], [], [], []
        self.enchantments, self.reagents, self.abilities = [], [], []
        self.recipe(100, "Enchant Boots - Agility", 904, FEET, skill=255, reagents=((11175, 1),))
        self.enchantment(904, "Agility +$k1", (STAT, 5, AGILITY))

    def item(self, i, name, spell=None, trigger=be.ON_USE, rank=0, classes=-1):
        self.items.append({"ID": i, "Display_lang": name, "RequiredSkillRank": rank, "AllowableClass": classes})
        if spell:
            self.item_effects.append({"ID": 5000 + i, "TriggerType": trigger, "SpellID": spell})
            self.links.append({"ItemID": i, "ItemEffectID": 5000 + i})

    def effect(self, spell, kind=be.APPLY_AURA, aura=0, amount=0, misc=0, index=0, makes=0):
        self.effects.append({"SpellID": spell, "Effect": kind, "EffectAura": aura, "EffectBasePointsF": float(amount),
                             "EffectMiscValue_0": misc, "EffectIndex": index, "EffectItemType": makes})

    def spell(self, i, name, text=""):
        self.names.append({"ID": i, "Name_lang": name})
        self.texts.append({"ID": i, "Description_lang": text})

    def ability(self, spell, line, skill, category=1):
        self.abilities.append({"Spell": spell, "SkillLine": line, "TradeSkillCategoryID": category,
                               "TrivialSkillLineRankLow": skill})

    def needs(self, spell, reagents):
        row = {"SpellID": spell}
        for n in range(8):
            row["Reagent_%d" % n], row["ReagentCount_%d" % n] = reagents[n] if n < len(reagents) else (0, 0)
        self.reagents.append(row)

    def enchants(self, spell, enchant, slots, item_class=be.ARMOR_CLASS, kinds=0):
        self.effect(spell, be.ENCHANT_ITEM, misc=enchant)
        self.fits.append({"SpellID": spell, "EquippedItemClass": item_class, "EquippedItemInvTypes": slots,
                          "EquippedItemSubclass": kinds})

    def recipe(self, spell, name, enchant, slots, skill=1, reagents=(), category=1, text="", **fit):
        self.spell(spell, name, text)
        self.enchants(spell, enchant, slots, **fit)
        self.ability(spell, be.ENCHANTING, skill, category)
        self.needs(spell, reagents)

    def enchantment(self, i, text, *effects):
        row = {"ID": i, "Name_lang": text}
        for n in range(3):
            kind, amount, arg = effects[n] if n < len(effects) else (0, 0, 0)
            row.update({"Effect_%d" % n: kind, "EffectPointsMin_%d" % n: amount, "EffectArg_%d" % n: arg})
        self.enchantments.append(row)

    def tables(self):
        return {
            "ItemSparse": rows(*self.items), "ItemEffect": rows(*self.item_effects),
            "ItemXItemEffect": rows(*self.links), "Spell": rows(*self.texts), "SpellName": rows(*self.names),
            "SpellEffect": rows(*self.effects), "SpellEquippedItems": rows(*self.fits),
            "SpellItemEnchantment": rows(*self.enchantments), "SpellReagents": rows(*self.reagents),
            "SkillLine": rows({"ID": be.ENCHANTING, "DisplayName_lang": "Enchanting"},
                              {"ID": LEATHERWORKING, "DisplayName_lang": "Leatherworking"}),
            "SkillLineAbility": rows(*self.abilities),
            "TradeSkillCategory": rows({"ID": 1, "Name_lang": "Boots"}, {"ID": 9, "Name_lang": be.OLD_CATEGORY}),
            "ChrClasses": rows({"ID": 3, "Filename": "HUNTER"}, {"ID": 8, "Filename": "MAGE"}),
        }

    def read(self):
        return be.enchants(self.tables())


class BuildEnchants(unittest.TestCase):
    def test_a_trainers_recipe(self):
        found, _ = World().read()
        self.assertEqual(found[100], {
            "name": "Enchant Boots - Agility", "enchant": 904, "slots": ["feet"], "kinds": [], "text": "Agility +5",
            "stats": {"AGILITY": 5}, "unknown": False, "profession": "Enchanting", "skill": 255, "yellow": True,
            "reagents": [(11175, 1)]})

    def test_a_formula_gives_the_skill(self):
        w = World()
        w.item(289560, "Formula: Enchant Boots - Agility", 100, be.TEACHES, rank=280)
        w.item(1, "[PH] Formula", 100, be.TEACHES, rank=1)
        found, _ = w.read()
        self.assertEqual((found[100]["formula"], found[100]["skill"], "yellow" in found[100]), (289560, 280, False))

    def test_the_stats_of_a_worn_spell(self):
        w = World()
        w.recipe(101, "Enchant Bracer - Stats", 905, WRIST)
        w.enchantment(905, "All Stats +$700s1", (WORN, 0, 700))
        w.effect(700, aura=be.AURA_STAT, amount=4, misc=-1)
        found, _ = w.read()
        self.assertEqual(found[101]["text"], "All Stats +4")
        self.assertEqual(found[101]["stats"], {s: 4 for s in be.ATTRIBUTES.values()})

    def test_an_armor_kit_from_its_item(self):
        w = World()
        w.item(279258, "Wild Armor Kit", 200, classes=4)
        w.item(279307, "Pattern: Wild Armor Kit", 300, be.TEACHES, rank=300)
        w.spell(200, "Wild Armor Kit")
        w.enchants(200, 8719, CHEST | HANDS | FEET)
        w.enchantment(8719, "Stamina +10", (STAT, 10, STAMINA))
        w.spell(300, "Wild Armor Kit")
        w.ability(300, LEATHERWORKING, 310)
        w.effect(300, be.CREATE_ITEM, makes=279258)
        w.needs(300, ((248825, 22),))
        found, _ = w.read()
        kit = found[200]
        self.assertEqual((kit["item"], kit["profession"], kit["skill"], kit["formula"], kit["reagents"], kit["classes"]),
                         (279258, "Leatherworking", 300, 279307, [(248825, 22)], 4))
        self.assertEqual(kit["slots"], ["chest", "hands", "feet"])
        self.assertNotIn(300, found)
        # a character knows the recipe, not the item's Use
        self.assertEqual(kit["recipe"], 300)
        self.assertNotIn("recipe", found[100])

    def test_weapons_and_shields(self):
        w = World()
        w.recipe(102, "Enchant Weapon - A", 904, 0, item_class=be.WEAPON, kinds=sum(1 << k for k in be.KINDS["onehand"]))
        w.recipe(103, "Scope", 904, 0, item_class=be.WEAPON, kinds=1 << 3)
        w.recipe(104, "Enchant Shield - A", 904, 0, kinds=1 << be.SHIELD)
        found, _ = w.read()
        self.assertEqual((found[102]["slots"], found[102]["kinds"]), (["onehand"], []))
        self.assertEqual((found[103]["slots"], found[103]["kinds"]), (["ranged"], [3]))
        self.assertEqual(found[104]["slots"], ["shield"])

    def test_what_is_left_out(self):
        w = World()
        w.recipe(110, "QAEnchant Boots +100", 904, FEET)
        w.recipe(111, "Enchant Boots - Old", 904, FEET, category=9)
        w.recipe(112, "Enchant Gloves - Skinning", 906, HANDS)
        w.enchantment(906, "Skinning +5", (STAT, 5, be.SKINNING_MOD))
        w.recipe(113, "Enchant Gloves - Riding", 907, HANDS)
        w.enchantment(907, "Mount Speed", (WORN, 0, 701))
        w.effect(701, aura=be.AURA_MOUNT, amount=2)
        found, _ = w.read()
        self.assertEqual(sorted(found), [100])

    def test_an_amount_not_known(self):
        w = World()
        w.recipe(120, "Enchant Weapon - Fire", 908, 0, item_class=be.WEAPON, kinds=1 << 7)
        w.enchantment(908, "Fiery Weapon", (HIT, 0, 702))
        w.recipe(121, "Enchant Boots - Odd", 909, FEET)
        w.enchantment(909, "Agility +$999s1", (STAT, 5, AGILITY))
        found, _ = w.read()
        self.assertTrue(found[120]["unknown"] and found[121]["unknown"])
        self.assertEqual(found[121]["text"], "Agility +$999s1")

    def test_text_and_effect_disagree(self):
        w = World()
        w.recipe(130, "Enchant Boots - A", 910, FEET, text="to give +7 Agility")
        w.enchantment(910, "Agility +7", (STAT, 6, AGILITY))
        w.recipe(131, "Enchant Boots - B", 911, FEET, text="to increase Agility")
        w.enchantment(911, "Agility +7", (STAT, 6, AGILITY))
        found, notes = w.read()
        self.assertEqual((found[130]["stats"], found[130]["text"]), ({"AGILITY": 7}, "Agility +7"))
        self.assertEqual((found[131]["stats"], found[131]["text"]), ({"AGILITY": 6}, "Agility +6"))
        self.assertEqual(len(notes), 2)

    def test_the_file(self):
        text, _, _ = be.build_lua(World().tables(), "1.2.3.4")
        self.assertIn("(build 1.2.3.4)", text)
        self.assertIn('    [100] = { name = "Enchant Boots - Agility", enchant = 904, slots = { "feet" }, '
                      'text = "Agility +5", stats = { AGILITY = 5 }, profession = "Enchanting", skill = 255, '
                      'yellow = true, reagents = { { 11175, 1 } } }\n}\n', text)

    def test_the_wrong_tables_stop_it(self):
        t = World().tables()
        t["TradeSkillCategory"] = []
        with self.assertRaises(SystemExit):
            be.enchants(t)


if __name__ == "__main__":
    unittest.main()
