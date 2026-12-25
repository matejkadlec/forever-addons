#!/usr/bin/env python3
"""scripts/same-code.py (FRV-1068) on a throwaway Git repository: a function moved to another file is the same, one whose
upvalue became a table field is listed on both sides, so is a changed constant (also one that looks like an address), the
code outside any function does not count, a byte order mark is read over; and the exit codes. Standard library, Git and
luac5.1; run from the repository root (tests/run.sh).
"""
import os
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCRIPT = os.path.join(ROOT, "scripts", "same-code.py")

ONE_FILE = """local addonName, ns = ...
local count = 0

local function Add(n)
    count = count + n
    return count
end

function ns.Twice(n)
    return Add(n) + Add(n)
end

function ns.Color()
    return "0xff8800"
end
"""


class SameCodeTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repo = folder.name
        self.git("init", "-q")
        self.before = self.commit({"addon/One.lua": ONE_FILE})

    def git(self, *args):
        # the machine's own Git settings (hooks, signing, line endings) stay out of it
        env = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        run = subprocess.run(["git", "-c", "user.name=Test", "-c", "user.email=test@example.com", *args], cwd=self.repo,
                             env=env, capture_output=True, text=True, check=True)
        return run.stdout.strip()

    def commit(self, files):
        """Writes the files (None: deletes one), commits them and returns the commit."""
        for name, text in files.items():
            path = os.path.join(self.repo, name)
            if text is None:
                os.remove(path)
                continue
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as handle:
                handle.write(text if isinstance(text, bytes) else text.encode("utf-8"))
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "change")
        return self.git("rev-parse", "HEAD")

    def compare(self, *args):
        run = subprocess.run(["python3", "-B", SCRIPT, *args], cwd=self.repo, capture_output=True, text=True)
        return run.returncode, run.stdout.splitlines(), run.stderr

    def test_no_change(self):
        after = self.commit({"addon/notes.txt": "no Lua"})
        code, lines, _ = self.compare(self.before, after, "addon")
        self.assertEqual((code, lines), (0, ["3 functions before, 3 after: 3 the same (0 of them in another file)"]))

    def test_moved_to_another_file(self):
        # Twice moves, the local it reads is handed over under its name; One.lua's main chunk changes with that
        one = ONE_FILE.replace("function ns.Twice(n)\n    return Add(n) + Add(n)\nend\n", "ns.Add = Add\n")
        two = "local addonName, ns = ...\nlocal Add = ns.Add\n\nfunction ns.Twice(n)\n    return Add(n) + Add(n)\nend\n"
        after = self.commit({"addon/One.lua": one, "addon/Two.lua": two})
        code, lines, _ = self.compare(self.before, after, "addon")
        self.assertEqual((code, lines), (0, ["3 functions before, 3 after: 3 the same (1 of them in another file)"]))

    def test_upvalue_became_a_field(self):
        two = ONE_FILE.replace("local count = 0", "ns.state = { count = 0 }")
        two = two.replace("    count = count + n\n    return count", "    ns.state.count = ns.state.count + n\n    return ns.state.count")
        after = self.commit({"addon/One.lua": None, "addon/Two.lua": two})
        code, lines, _ = self.compare(self.before, after, "addon/One.lua", "addon/Two.lua")
        self.assertEqual((code, lines), (1, [
            "3 functions before, 3 after: 2 the same (2 of them in another file)",
            "  only before addon/One.lua:4  local function Add(n)",
            "  only after  addon/Two.lua:4  local function Add(n)"]))

    def test_changed_constant(self):
        after = self.commit({"addon/One.lua": ONE_FILE.replace("0xff8800", "0xff8801")})
        code, lines, _ = self.compare(self.before, after, "addon")
        self.assertEqual((code, lines), (1, [
            "3 functions before, 3 after: 2 the same (0 of them in another file)",
            "  only before addon/One.lua:13  function ns.Color()",
            "  only after  addon/One.lua:13  function ns.Color()"]))

    def test_new_function_and_twins(self):
        # two functions of the same code: the one in the same file is not the one that moved
        after = self.commit({"addon/Two.lua": "local ns = {}\nfunction ns.Color()\n    return \"0xff8800\"\nend\n"})
        code, lines, _ = self.compare(self.before, after, "addon")
        self.assertEqual((code, lines), (1, [
            "3 functions before, 4 after: 3 the same (0 of them in another file)",
            "  only after  addon/Two.lua:2  function ns.Color()"]))

    def test_byte_order_mark_and_lines(self):
        after = self.commit({"addon/One.lua": b"\xef\xbb\xbf-- a comment\n\n" + ONE_FILE.encode("utf-8")})
        self.assertEqual(self.compare(self.before, after, "addon")[0], 0)

    def test_cannot_run(self):
        broken = self.commit({"addon/One.lua": "function ("})
        for args, words in (
                ((self.before, broken, "addon"), "does not compile"),
                ((self.before, self.before, "adon"), "no .lua file at adon"),
                ((self.before, "no-such-rev", "addon"), "no-such-rev"),
                ((self.before, self.before), "<before rev> <after rev> <path>")):
            code, lines, err = self.compare(*args)
            self.assertEqual((code, lines), (2, []))
            self.assertIn(words, err)


if __name__ == "__main__":
    unittest.main()
