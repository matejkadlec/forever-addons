#!/usr/bin/env python3
"""tools/build_cooldowns.py (FRV-520, FRV-544), the recipe cooldowns read from the client's tables: on small made-up
tables, a profession's recipe keeps its cooldown (its own or its category's, the longer, in seconds), a recipe whose cooldown is
its category's gets that category as its group, the spells that make no item, the other skill lines and the cooldowns
under a minute are left out, and the row of difficulty 0 wins. The crafts made by using an item: the Salt Shaker, with its
materials, skill, cast time and the item's cooldown; not an item whose product is bound or worth nothing to a vendor, that
asks for no profession's skill, whose spell is a recipe of a skill line, that teaches its spell, or that its use takes.
The file it writes is Lua that ForeverFreeMarket loads.
Standard library only; run from the repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import os
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ADDON = os.path.join(ROOT, "addons", "ForeverFreeMarket")


def load_tool():
    path = os.path.join(ADDON, "tools", "build_cooldowns.py")
    spec = importlib.util.spec_from_file_location("build_cooldowns", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bc = load_tool()

ALCHEMY, TAILORING, MINING = 171, 197, 186

# spell -> (skill line, makes an item, own cooldown ms, category cooldown ms, category)
SPELLS = {
    17187: (ALCHEMY, True, 0, 169200000, 310),      # Transmute: Arcanite, 47 h, the transmutes' category
    25146: (ALCHEMY, True, 0, 600000, 310),         # Transmute: Elemental Fire, 10 min, the same category
    11479: (ALCHEMY, True, 3600000, 0, 0),          # Transmute: Iron to Gold, 1 h of its own
    18560: (TAILORING, True, 342000000, 0, 0),      # Mooncloth, 95 h of its own
    3172: (ALCHEMY, True, 0, 0, 0),                 # Minor Healing Potion: no cooldown
    2330: (ALCHEMY, True, 1500, 0, 0),              # a cooldown under a minute
    12345: (ALCHEMY, False, 3600000, 0, 0),         # an item's use spell on the Alchemy line: makes no item
    14891: (MINING, True, 3600000, 0, 0),           # Smelt: not one of the seven professions
    22430: (ALCHEMY, True, 7200000, 3600000, 1234), # its own cooldown longer than its category's: no group
}


def tables():
    t = {"SkillLineAbility": [], "SpellEffect": [], "SpellCooldowns": [], "SpellCategories": []}
    for spell, (line, item, own, shared, category) in SPELLS.items():
        t["SkillLineAbility"].append({"Spell": str(spell), "SkillLine": str(line)})
        t["SpellEffect"].append({"SpellID": str(spell), "Effect": "24" if item else "6",
                                 "EffectItemType": "1000" if item else "0"})
        if own or shared:
            t["SpellCooldowns"].append({"SpellID": str(spell), "DifficultyID": "0", "RecoveryTime": str(own),
                                        "CategoryRecoveryTime": str(shared)})
        t["SpellCategories"].append({"SpellID": str(spell), "DifficultyID": "0", "Category": str(category)})
    return t


SHAKER, SALT, REFINED = 15846, 8150, 15409


def item(i, name, skill=0, rank=0, bond=0, sell=100):
    return {"ID": str(i), "Display_lang": name, "RequiredSkill": str(skill), "RequiredSkillRank": str(rank),
            "Bonding": str(bond), "SellPrice": str(sell)}


# tool item -> (its skill, trigger type, charges, use spell, the product); every use takes one Deeprock Salt
USES = {
    SHAKER: (165, 0, 0, 19566, REFINED),
    900: (165, 0, 0, 501, 800),       # its product is bound on pickup
    901: (202, 0, 0, 502, 801),       # a toy's: no vendor pays for what it makes
    902: (0, 0, 0, 503, REFINED),     # asks for no skill
    903: (393, 0, 0, 504, REFINED),   # Skinning: not one of the professions
    904: (171, 0, 0, 17187, REFINED), # its spell is a recipe of a skill line
    905: (165, 6, 0, 505, REFINED),   # teaches its spell
    906: (165, 0, -1, 506, REFINED),  # used up by its charge
    SALT: (165, 0, 0, 507, REFINED),  # its own reagent
}


def use_tables(t):
    """The tables with the use crafts' rows added."""
    t = dict(t)
    t["SpellEffect"] = [dict(r, EffectBasePointsF="1") for r in t["SpellEffect"]]
    t["ItemSparse"] = [item(REFINED, "Refined Deeprock Salt", sell=1000), item(800, "Bound", bond=1), item(801, "Snowball", sell=0)]
    t["ItemEffect"], t["ItemXItemEffect"], t["SpellReagents"], t["SpellMisc"] = [], [], [], []
    for n, (i, (skill, trigger, charges, spell, product)) in enumerate(USES.items(), 1):
        t["ItemSparse"].append(item(i, {SHAKER: "Salt Shaker", SALT: "Deeprock Salt"}.get(i, "Tool %d" % i), skill, 250))
        t["ItemEffect"].append({"ID": str(n), "TriggerType": str(trigger), "Charges": str(charges), "CoolDownMSec": "0",
                                "CategoryCoolDownMSec": "255600000", "SpellID": str(spell)})
        t["ItemXItemEffect"].append({"ItemID": str(i), "ItemEffectID": str(n)})
        t["SpellEffect"].append({"SpellID": str(spell), "Effect": "24", "EffectItemType": str(product),
                                 "EffectBasePointsF": "0"})
        t["SpellReagents"].append(dict({"SpellID": str(spell)}, **{
            k % j: v for j in range(8) for k, v in (("Reagent_%d", str(SALT) if j == 0 else "0"),
                                                    ("ReagentCount_%d", "1" if j == 0 else "0"))}))
        t["SpellMisc"].append({"SpellID": str(spell), "DifficultyID": "0", "CastingTimeIndex": "37"})
    t["SpellCastTimes"] = [{"ID": "37", "Base": "25000"}]
    return t


SALT_CRAFT = {"name": "Salt Shaker", "spell": 19566, "line": 165, "skill": 250, "cooldown": 255600, "cast": 25000,
              "product": REFINED, "product_name": "Refined Deeprock Salt", "makes": 1,
              "reagents": [(SALT, 1, "Deeprock Salt")]}


def write_csvs(folder, t):
    for name, rows in t.items():
        keys = list(rows[0].keys())
        with open(os.path.join(folder, name + ".csv"), "w", encoding="utf-8", newline="") as f:
            f.write(",".join(keys) + "\n")
            for r in rows:
                f.write(",".join(r[k] for k in keys) + "\n")


class CooldownsTest(unittest.TestCase):
    def test_seconds_and_groups(self):
        secs, groups = bc.cooldowns(tables())
        self.assertEqual(secs, {17187: 169200, 25146: 600, 11479: 3600, 18560: 342000, 22430: 7200})
        self.assertEqual(groups, {17187: 310, 25146: 310})

    def test_difficulty_zero_wins(self):
        t = tables()
        # a second row of another difficulty for Arcanite, before and after the one of difficulty 0
        t["SpellCooldowns"].insert(0, {"SpellID": "17187", "DifficultyID": "1", "RecoveryTime": "0",
                                       "CategoryRecoveryTime": "60000"})
        t["SpellCooldowns"].append({"SpellID": "17187", "DifficultyID": "2", "RecoveryTime": "0",
                                    "CategoryRecoveryTime": "120000"})
        secs, _ = bc.cooldowns(t)
        self.assertEqual(secs[17187], 169200)

    def test_nothing_found_stops(self):
        t = tables()
        t["SpellCooldowns"] = [{"SpellID": "1", "DifficultyID": "0", "RecoveryTime": "0", "CategoryRecoveryTime": "0"}]
        with self.assertRaises(SystemExit):
            bc.cooldowns(t)

    def test_use_crafts(self):
        self.assertEqual(bc.use_crafts(use_tables(tables())), {SHAKER: SALT_CRAFT})

    def test_use_craft_cooldown_is_the_longest(self):
        t = use_tables(tables())
        t["SpellCooldowns"] = t["SpellCooldowns"] + [{"SpellID": "19566", "DifficultyID": "0", "RecoveryTime": "300000000",
                                                      "CategoryRecoveryTime": "0"}]
        self.assertEqual(bc.use_crafts(t)[SHAKER]["cooldown"], 300000)
        # under a minute it never limits a plan: no entry among the cooldowns
        t = use_tables(tables())
        for r in t["ItemEffect"]:
            r["CategoryCoolDownMSec"] = "30000"
        uses = bc.use_crafts(t)
        self.assertEqual(uses[SHAKER]["cooldown"], 0)
        self.assertNotIn("[19566] =", bc.lua({}, {}, "1.60.1.71346", uses))

    def test_file_from_csvs(self):
        with tempfile.TemporaryDirectory() as folder:
            write_csvs(folder, use_tables(tables()))
            out = os.path.join(folder, "CooldownData.lua")
            argv = sys.argv
            sys.argv = ["build_cooldowns.py", "--dir", folder, "--build", "1.60.1.71346", "--out", out]
            try:
                with contextlib.redirect_stdout(io.StringIO()) as said:
                    bc.main()
            finally:
                sys.argv = argv
            self.assertIn("5 recipes with a cooldown, 2 of them in a group, and 1 crafts made by using an item, of build "
                          "1.60.1.71346", said.getvalue())
            with open(out, encoding="utf-8") as f:
                text = f.read()
        self.assertTrue(text.startswith("local _, FM = ...\n"))
        self.assertIn("build 1.60.1.71346", text)
        self.assertIn("FM.RECIPE_COOLDOWN = {\n    [11479] = 3600,\n    [17187] = 169200,\n    [18560] = 342000,\n"
                      "    [19566] = 255600,\n    [22430] = 7200,\n    [25146] = 600,\n}\n", text)
        self.assertIn("FM.RECIPE_COOLDOWN_GROUP = {\n    [17187] = 310,\n    [25146] = 310,\n}\n", text)
        self.assertIn('FM.USE_CRAFTS = {\n    [15846] = { name = "Salt Shaker", spell = 19566, line = 165, skill = 250, '
                      'cast = 25000,\n        product = 15409, productName = "Refined Deeprock Salt", makes = 1,\n'
                      '        reagents = { { id = 8150, n = 1, name = "Deeprock Salt" } } },\n}\n', text)
        self.assertTrue(all(len(line) <= 120 for line in text.splitlines()), "no line over 120 characters")


if __name__ == "__main__":
    unittest.main()
