#!/usr/bin/env python3
"""ForeverPvPGearing's tools/build_data.py (FRV-676) on small made-up tables: a set piece's class, faction and set; the
faction of an item of no set by its rank title, by its line's sets and by the list, and the stop when it gets none; a
blue piece's epic counterpart; a piece ItemSparse does not hold; who can use a weapon; a seal's slot and rank; the rank
locks; a set bonus' stats; the Lua file it writes. Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverPvPGearing", "tools", "build_data.py")
    spec = importlib.util.spec_from_file_location("build_data", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bd = load_tool()

HUNTER, ROGUE, SHAMAN = 4, 8, 64
HEAD, WRIST, HELD, BACK, TRINKET, OFFHAND, TWOHAND, SHIELD = 1, 9, 23, 16, 12, 22, 17, 14


def rows(*dicts):
    """CSV rows: every value a string, as csv.DictReader gives them."""
    return [{k: str(v) for k, v in d.items()} for d in dicts]


class World:
    """The tables, filled item by item."""

    def __init__(self):
        self.items, self.sparse, self.sets, self.bonuses, self.effects = [], [], [], [], []
        # both insignia, always there
        for i, name in bd.TRINKETS.items():
            self.item(i, name, TRINKET, 3)
        for k, (word, slot) in enumerate(bd.SEAL_SLOTS.items()):
            self.item(900 + k, "Premier Emboldened %s Seal" % word, 0, 4)
        # the Alliance hunter's blue and epic helmet and bracers; the bracers are in no set
        self.item(1, "Premier Chain Helmet", HEAD, 3, HUNTER, 70)
        self.item(2, "Premier Chain Armguards", WRIST, 3, HUNTER)
        self.item(3, "Premier Marshal's Chain Helmet", HEAD, 4, HUNTER, 71)
        self.item(4, "Premier Marshal's Chain Armguards", WRIST, 4, HUNTER)
        self.set(70, "Lieutenant Commander's Pursuit", (1,))
        self.set(71, "Marshal's Pursuit", (3,))

    def item(self, i, name, inventory, quality, classes=-1, set_id=0, kind=(4, 3), sparse=True):
        self.items.append({"ID": i, "ClassID": kind[0], "SubclassID": kind[1], "InventoryType": inventory})
        if sparse:
            self.sparse.append({"ID": i, "Display_lang": name, "OverallQualityID": quality, "AllowableClass": classes,
                                "ItemSet": set_id})

    def set(self, i, name, pieces):
        row = {"ID": i, "Name_lang": name}
        row.update({"ItemID_%d" % k: pieces[k] if k < len(pieces) else 0 for k in range(17)})
        self.sets.append(row)
        self.bonus(i, 2, 5000)

    def bonus(self, set_id, pieces, spell):
        self.bonuses.append({"ItemSetID": set_id, "Threshold": pieces, "SpellID": spell})

    def tables(self):
        marks = [(20558, "Gulch", 2, 489), (20559, "Basin", 3, 529), (20560, "Valley", 1, 30), (274895, "Isles", 9, 99)]
        renown = [(what, 2 + k) for k, what in enumerate(bd.RANK_REWARDS)]
        renown += [(what, 8 + k) for k, what in enumerate(bd.RANK_SEALS)]
        return {
            "Item": rows(*self.items),
            "ItemSparse": rows(*self.sparse, *({"ID": i, "Display_lang": name + bd.MARK_NAME, "OverallQualityID": 1,
                                                "AllowableClass": -1, "ItemSet": 0} for i, name, _, _ in marks)),
            "ItemSet": rows(*self.sets),
            "ItemSetSpell": rows(*self.bonuses),
            "SpellEffect": rows(*self.effects),
            "Covenant": rows({"ID": 50, "FactionID": bd.PVP_FACTION}, {"ID": 51, "FactionID": 1}),
            # another faction's reward of the same name does not count
            "RenownRewards": rows({"CovenantID": 51, "Description_lang": "Faction Cloak", "Level": 99},
                                  *({"CovenantID": 50, "Description_lang": w, "Level": n} for w, n in renown)),
            "GlobalStrings": rows({"BaseTag": "PVP_RANK_6_1", "TagText_lang": "Sergeant"},
                                  {"BaseTag": "PVP_RANK_6_0", "TagText_lang": "Sergeant"},
                                  {"BaseTag": "PVP_RANK_15_1", "TagText_lang": "Marshal"},
                                  {"BaseTag": "PVP_RANK_12_1", "TagText_lang": "Lieutenant Commander"},
                                  {"BaseTag": "PVP_RANK_12_0", "TagText_lang": "Champion"},
                                  {"BaseTag": "PVP_RANK_15_0", "TagText_lang": "Warlord"},
                                  {"BaseTag": "PVP_RANK_15_0_FEMALE", "TagText_lang": "Nobody"}),
            "CurrencyTypes": rows(*({"ID": i, "Name_lang": name} for _, i, name in bd.CURRENCIES)),
            "BattlemasterList": rows(*({"ID": g, "Name_lang": name} for _, name, g, _ in marks)),
            "BattlemasterListXMap": rows(*({"BattlemasterListID": g, "MapID": m} for _, _, g, m in marks)),
            # polearms: hunter (two rows of one skill add up with the rogue's); Dual Wield: rogue; shields: shaman
            "SkillRaceClassInfo": rows({"SkillID": 229, "ClassMask": HUNTER}, {"SkillID": 173, "ClassMask": HUNTER},
                                       {"SkillID": 173, "ClassMask": ROGUE}, {"SkillID": 118, "ClassMask": ROGUE},
                                       {"SkillID": 433, "ClassMask": SHAMAN}),
            "ChrClasses": rows({"ID": 3, "Filename": "HUNTER"}, {"ID": 4, "Filename": "ROGUE"},
                               {"ID": 7, "Filename": "SHAMAN"}),
        }

    def read(self):
        """(items, sets) as the tool reads them."""
        t = self.tables()
        titles = bd.rank_titles(t)
        sets = bd.reward_sets(t, titles)
        return bd.rewards(t, sets, titles), sets


def effect(spell, aura, amount, misc=0, kind=6):
    return {"SpellID": spell, "Effect": kind, "EffectAura": aura, "EffectMiscValue_0": misc, "EffectBasePointsF": amount}


class BuildData(unittest.TestCase):
    def test_a_set_piece_and_its_epic_counterpart(self):
        items, sets = World().read()
        helmet = items[1]
        self.assertEqual((helmet["slot"], helmet["quality"], helmet["classes"], helmet["faction"], helmet["set"]),
                         ("head", 3, HUNTER, "Alliance", 70))
        self.assertEqual(helmet["epic"], 3)
        self.assertEqual((sets[71]["faction"], sets[71]["quality"], sets[71]["classes"]), ("Alliance", 4, HUNTER))
        # the bracers are in no set: the epic one by its rank title, the blue one by its line's sets, paired all the same
        self.assertEqual((items[2]["faction"], items[4]["faction"], items[2]["epic"]), ("Alliance", "Alliance", 4))
        self.assertEqual(items[2]["set"], None)
        # the seals are no rewards
        self.assertNotIn(900, items)

    def test_the_trinkets(self):
        items, _ = World().read()
        self.assertEqual((items[274445]["faction"], items[274444]["faction"]), ("Alliance", "Horde"))
        self.assertTrue(items[274445]["essential"])

    def test_the_faction_of_an_item_of_no_set(self):
        w = World()
        w.item(20, "Premier Warlord's Tome", HELD, 4, kind=(4, 0))
        w.item(272698, "Premier Sergeant's Cloak", BACK, 3, kind=(4, 1))
        items, _ = w.read()
        self.assertEqual(items[20]["faction"], "Horde")
        self.assertEqual(items[272698]["faction"], "Alliance")  # by the list: "Sergeant" is a rank of both
        self.assertEqual(items[272698]["classes"], None)
        w.item(21, "Premier Sergeant's Cloak", BACK, 3, kind=(4, 1))
        with self.assertRaisesRegex(SystemExit, "item 21 .*FACTION_BY_HAND"):
            w.read()

    def test_a_line_both_factions_share_decides_nothing(self):
        w = World()
        w.item(30, "Premier Chain Coif", HEAD, 3, ROGUE, 72)
        w.item(31, "Premier Warlord's Chain Coif", HEAD, 4, ROGUE, 73)
        w.set(72, "Champion's Pursuit", (30,))
        w.set(73, "Warlord's Pursuit", (31,))
        with self.assertRaisesRegex(SystemExit, "item 2 "):
            w.read()

    def test_a_blue_piece_without_an_epic_one_stops_it(self):
        w = World()
        w.item(5, "Premier Chain Coif", HEAD, 3, ROGUE, 74)
        w.set(74, "Lieutenant Commander's Other", (5,))
        with self.assertRaisesRegex(SystemExit, "item 5 .*no epic counterpart"):
            w.read()

    def test_a_piece_only_its_set_knows(self):
        w = World()
        w.item(40, "Premier Mail Bracers", WRIST, 3, SHAMAN, 75)
        w.item(41, "", HEAD, 0, sparse=False)
        w.item(42, "Premier Warlord's Mail Bracers", WRIST, 4, SHAMAN, 76)
        w.item(43, "Premier Warlord's Mail Helm", HEAD, 4, SHAMAN, 76)
        w.set(75, "Champion's Quake", (40, 41))
        w.set(76, "Warlord's Quake", (42, 43))
        items, _ = w.read()
        self.assertEqual({k: items[41][k] for k in ("slot", "quality", "classes", "faction", "set", "epic")},
                         {"slot": "head", "quality": 3, "classes": SHAMAN, "faction": "Horde", "set": 75, "epic": 43})

    def test_who_can_use_a_weapon(self):
        w = World()
        w.item(50, "Premier Marshal's Spear", TWOHAND, 4, kind=(2, 6))
        w.item(51, "Premier Marshal's Dirk", OFFHAND, 4, kind=(2, 15))
        w.item(52, "Premier Marshal's Wall", SHIELD, 4, kind=(4, 6))
        items, _ = w.read()
        self.assertEqual([items[i]["classes"] for i in (50, 51, 52)], [HUNTER, ROGUE, SHAMAN])

    def test_rank_locks_and_seals(self):
        t = World().tables()
        ranks, seal_ranks = bd.rank_locks(t)
        self.assertEqual((ranks["trinket"], ranks["back"], ranks["neck"]), (2, 3, 4))
        self.assertEqual({ranks[slot] for slot in bd.WEAPONS}, {5})
        self.assertEqual((seal_ranks["wrist"], seal_ranks["waist"], seal_ranks["head"]), (8, 9, 15))
        seals = bd.seals(t, seal_ranks)
        belt = 900 + list(bd.SEAL_SLOTS).index("Belt")
        self.assertEqual(seals["waist"], (belt, 9))  # "Belt" is the waist's seal
        t["RenownRewards"] = [r for r in t["RenownRewards"] if r["Description_lang"] != "Elite Helmet Upgrade"]
        with self.assertRaisesRegex(SystemExit, "head"):
            bd.rank_locks(t)

    def test_a_set_bonus_with_its_stats(self):
        w = World()
        w.bonus(70, 4, 5001)
        w.bonus(70, 6, 5002)
        w.effects = [effect(5000, 99, 40), effect(5000, 124, 40), effect(5001, 107, -50), effect(5002, 29, 20, misc=2)]
        _, sets = w.read()
        self.assertEqual(bd.set_bonuses(w.tables(), sets)[70],
                         [(2, 5000, {"ITEM_MOD_ATTACK_POWER_SHORT": 40}), (4, 5001, {}),
                          (6, 5002, {"ITEM_MOD_STAMINA_SHORT": 20})])

    def test_bonus_stats(self):
        def stats(*effects):
            return bd.bonus_stats(rows(*effects))
        self.assertEqual(stats(effect(1, 13, 23, misc=126), effect(1, 135, 23, misc=126)),
                         {"ITEM_MOD_SPELL_POWER_SHORT": 23})
        self.assertEqual(stats(effect(1, 13, 15, misc=126), effect(1, 135, 44, misc=126)),
                         {"ITEM_MOD_SPELL_DAMAGE_DONE_SHORT": 15, "ITEM_MOD_SPELL_HEALING_DONE_SHORT": 44})
        # a stat next to something that is none: the bonus is not judged by half of it
        self.assertEqual(stats(effect(1, 29, 20, misc=2), effect(1, 42, 1)), {})
        self.assertEqual(stats(effect(1, 29, 20, misc=2, kind=64)), {})

    def test_the_file(self):
        w = World()
        w.effects = [effect(5000, 99, 40), effect(5000, 124, 40)]
        text, items, sets = bd.build_lua(w.tables(), "1.2.3.4")
        self.assertEqual((len(items), len(sets)), (6, 2))
        for line in (
                'ns.DATA_BUILD = "1.2.3.4"',
                '    [1] = { slot = "head", quality = 3, faction = "Alliance", classes = 4, set = 70, epic = 3 }, '
                '-- Premier Chain Helmet',
                '    [274445] = { slot = "trinket", quality = 3, faction = "Alliance", essential = true }, '
                '-- Greater Insignia of the Alliance',
                '            { pieces = 2, spell = 5000, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },',
                '    head = { item = 900, rank = 15 },',
                '    { item = 20558, battleground = 2, map = 489 }, -- Gulch'):
            self.assertIn(line + "\n", text)


if __name__ == "__main__":
    unittest.main()
