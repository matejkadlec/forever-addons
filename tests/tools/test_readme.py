"""tests/README.md names every test file once, each on its own line, in file name order (FRV-1079).

Two branches that each add a test file then change two different lines, and their merge has no conflict.
"""

import re
import unittest
from pathlib import Path

TESTS = Path(__file__).resolve().parents[1]
TEST_FILE = re.compile(r"\b(?:\w+_test\.lua|test_\w+\.py)\b")


class ReadmeTest(unittest.TestCase):
    def setUp(self):
        self.lines = (TESTS / "README.md").read_text(encoding="utf-8").split("\n")

    def test_every_test_file_has_its_entry_in_name_order(self):
        listed, folder = {}, None
        for line in self.lines:
            heading = re.match(r"#+ (?:`(\w+)/`$)?", line)
            if heading:
                folder = heading.group(1)
            entry = re.match(r"- `([\w.]+)`", line)
            if entry and folder and TEST_FILE.fullmatch(entry.group(1)):
                listed.setdefault(folder, []).append(entry.group(1))
        found = {}
        for path in sorted([*TESTS.glob("*/*_test.lua"), *TESTS.glob("*/test_*.py")], key=lambda p: p.name):
            found.setdefault(path.parent.name, []).append(path.name)
        self.maxDiff = None
        self.assertEqual(listed, found)

    def test_a_test_file_is_named_nowhere_but_in_its_entry(self):
        self.assertEqual([], [line[:120] for line in self.lines
                              if len(TEST_FILE.findall(line)) > (1 if re.match(r"- `(?:\w+_test\.lua|test_\w+\.py)`", line) else 0)])


if __name__ == "__main__":
    unittest.main()
