#!/usr/bin/env python3
"""The port of the flip rule (flip_rule in addons/ForeverMarket/tools/fm_analyze.py, FRV-139) against the shared cases of
tests/fixtures/flip_cases.txt, which tests/forevermarket/flips_test.lua holds FM.FlipRule (trade/Calc.lua, FRV-135) to:
both must give the same rows and reasons. Standard library only; run from the repository root (tests/run.sh).
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FIXTURE = os.path.join(ROOT, "tests", "fixtures", "flip_cases.txt")
FLAGS = {"commodity", "fresh", "any"}


def load_tool():
    path = os.path.join(ROOT, "addons", "ForeverMarket", "tools", "fm_analyze.py")
    spec = importlib.util.spec_from_file_location("fm_analyze", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


fa = load_tool()


def values(words):
    out = {}
    for w in words:
        name, value = w.split("=", 1)
        if value == "none":
            out[name] = None
        elif name in FLAGS:
            out[name] = value == "1"
        elif name == "kind":
            out[name] = value
        else:
            out[name] = float(value) if "." in value else int(value)
    return out


def cases():
    out, case = [], None
    with open(FIXTURE, encoding="utf-8") as f:
        for line in f:
            text = line.split("#", 1)[0].strip()
            if not text:
                continue
            w = text.split()
            if w[0] == "case":
                case = {"name": w[1], "ladder": [], "lim": None}
                out.append(case)
            elif w[0] == "ladder":
                case["ladder"] = [tuple(int(x) for x in level.split("x")) for level in w[1:]]
            elif w[0] in ("st", "lim", "expect"):
                case[w[0]] = values(w[1:])
            elif w[0] == "none":
                case["none"] = text[len("none"):].strip()
    return out


class FlipRuleTest(unittest.TestCase):
    def test_cases(self):
        all_cases = cases()
        self.assertGreaterEqual(len(all_cases), 25)
        for case in all_cases:
            with self.subTest(case["name"]):
                got = fa.flip_rule(case["ladder"], dict(case["st"]), dict(case["lim"]) if case["lim"] else None)
                row, why = got[0], got[1]
                if "none" in case:
                    self.assertIsNone(row)
                    self.assertEqual(why, case["none"])
                else:
                    self.assertIsNotNone(row, why)
                    for name, value in case["expect"].items():
                        self.assertEqual(row[name], value, name)

    def test_robust_price(self):
        # 100 listed: 2 units near the cheapest are needed; your auction cheapest: the cheapest of others
        self.assertEqual(fa.flip_robust({"min": 1000, "qty": 100, "q5": 2}), 1000)
        self.assertEqual(fa.flip_robust({"min": 1000, "qty": 100, "q5": 1, "q20": 2}), 1100)
        self.assertEqual(fa.flip_robust({"min": 1000, "qty": 100, "q5": 1, "q20": 1, "median": 2200}), 1500)
        self.assertEqual(fa.flip_robust({"min": 900, "qty": 100, "q5": 5, "minOther": 1000}), 1000)
        self.assertIsNone(fa.flip_robust({"qty": 100}))

    def test_outcome(self):
        e, w, chance, hours, _ = fa.flip_outcome({"kind": "under", "sell": 9999}, False, 700, 2, 8000)
        late = 0.85 * 9999 * 0.95 - 700
        self.assertAlmostEqual(e, 2 * (0.75 * 9999 * 0.95 + 0.25 * late) - 8000)
        self.assertAlmostEqual(w, 2 * late - 8000)
        self.assertEqual((chance, hours), (0.75, 0))
        # FRV-279: a buy over one batch: the units beyond it at half the list price, less their deposit
        e, w, chance, hours, _ = fa.flip_outcome({"kind": "buyout", "sell": 9999, "batch": 2}, False, 700, 5, 20000)
        half = 0.5 * 9999 * 0.95 - 700
        self.assertAlmostEqual(e, 2 * (0.75 * 9999 * 0.95 + 0.25 * late) + 3 * half - 20000)
        self.assertAlmostEqual(w, 2 * late + 3 * half - 20000)
        self.assertEqual((chance, hours), (0.75, 0))
        # a Dip's cell by its depth: a commodity behind 8 to 24 hours of buyers, an item behind up to 8
        far = fa.FLIP["WAIT"][True]["far"]
        _, _, c2, h2, cell = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": far}, True, 100, 10, 50000)
        self.assertEqual((c2, h2, cell), (0.78, 11, far))
        near = fa.FLIP["WAIT"][False]["near"]
        _, _, c3, h3, _ = fa.flip_outcome({"kind": "dip", "sell": 9500, "rp": 6000, "wait": near}, False, 100, 10, 50000)
        self.assertEqual((c3, h3), (0.95, 4))
        # the rule picks the cell: 8 of others under the target are 6.4h of 30 buyers a day (near), 107 of 134 buyers
        # 19h (far)
        row, _ = fa.flip_rule([(6000, 3), (6500, 10)], {"u72": 10000, "buyers": 30, "listed72": 13, "swing": 0.3,
                                                         "fresh": True})[:2]
        self.assertEqual((row["kind"], row["depth"], row["wait"]), ("dip", 8, near))
        self.assertAlmostEqual(row["depthHours"], 6.4)

if __name__ == "__main__":
    unittest.main()
