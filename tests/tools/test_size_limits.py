#!/usr/bin/env python3
"""The size rule of the AddOns' hand-written Lua files (AGENTS.md, Coding Rules, File size; FRV-1067).

Every .lua file under addons/ that the rule counts has at most 1,200 lines and 160 locals at its top level, and each of
its functions at most 400 lines and 50 upvalues. What was over on the day of the rule is listed in
tests/fixtures/size_limits.txt (its head explains the lines); a file or function over a limit without a line there fails,
and so does a line that is no longer needed. Standard library and luac5.1; run from anywhere (tests/run.sh).
"""
import os
import re
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LIST = os.path.join("tests", "fixtures", "size_limits.txt")

LIMITS = {"lines": 1200, "locals": 160, "upvalues": 50, "function": 400}
SHARED = ("JimsForeverAddOns.lua", "JimsForeverSettings.lua")

HEAD = re.compile(r"^(main|function) <.*?:(\d+),(\d+)> \(\d+ instructions?, ")
UPVALUES = re.compile(r"^\d+\+? params?, \d+ slots?, (\d+) upvalues?, ")
LOCAL = re.compile(r"^\t\d+\t[^\t]+\t(\d+)\t(\d+)$")
NAME = re.compile(r"^\s*(?:local\s+)?(?:function\s+([\w.:]+)|([\w.]+)\s*=\s*function\b)")

GENERATED = re.compile(r"^generated (\S+) (\S+)$")
HEAD_LINES = 15  # a generated file names its generator within these first lines
ENTRY = re.compile(r"^(\S+) (?:(lines|locals)|(upvalues|function) (\S+)) (?:(\d+)|until FRV-\d+)$")


def counted_files(root):
    """The .lua files under addons/ that the rule may count, as paths from the root: no Libs/, no tools/, no shared file."""
    found = []
    for folder, folders, names in os.walk(os.path.join(root, "addons")):
        folders[:] = [name for name in folders if name not in ("Libs", "tools")]
        for name in names:
            if name.endswith(".lua") and name not in SHARED:
                found.append(os.path.relpath(os.path.join(folder, name), root).replace(os.sep, "/"))
    return sorted(found)


def most_active(ranges):
    """The most locals active at once, from the first and last instruction of each: what Lua's limit of 200 counts."""
    last = max((end for _, end in ranges), default=0)  # what lives to the end of the file is still there after its last code
    steps = sorted([(start, 1) for start, _ in ranges] + [(end, -1) for _, end in ranges if end < last])
    most = active = 0
    for _, step in steps:
        active += step
        most = max(most, active)
    return most


def measure(root, path):
    """The sizes of a file: {("lines", None): n, ("locals", None): n, ("upvalues", name): n, ("function", name): n}.

    Of two functions with one name the larger counts. Raises ValueError when the file does not compile."""
    with open(os.path.join(root, path), "rb") as handle:
        data = handle.read()
    if data.startswith(b"\xef\xbb\xbf"):  # WoW accepts a byte order mark, luac5.1 does not
        data = data[3:]
    run = subprocess.run(["luac5.1", "-l", "-l", "-p", "-"], input=data, capture_output=True)
    if run.returncode:
        raise ValueError(run.stderr.decode("utf-8", "replace").strip())
    source = data.decode("utf-8", "replace").split("\n")
    sizes = {("lines", None): len(data.splitlines())}
    name, ranges, in_locals = None, [], False
    for line in run.stdout.decode("utf-8", "replace").split("\n"):
        head = HEAD.match(line)
        if head:
            name = None  # the main chunk, which is printed first
            if head.group(1) == "function":
                start, end = int(head.group(2)), int(head.group(3))
                named = NAME.match(source[start - 1])
                name = (named.group(1) or named.group(2)) if named else "(without a name, line %d)" % start
                sizes["function", name] = max(sizes.get(("function", name), 0), end - start + 1)
            continue
        upvalues = UPVALUES.match(line)
        if upvalues:
            if name:
                sizes["upvalues", name] = max(sizes.get(("upvalues", name), 0), int(upvalues.group(1)))
        elif re.match(r"^(constants|locals|upvalues) \(", line):
            in_locals = line.startswith("locals")
        elif in_locals and name is None:
            active = LOCAL.match(line)
            if active:
                ranges.append((int(active.group(1)), int(active.group(2))))
    sizes["locals", None] = most_active(ranges)
    return sizes


def read_list(text):
    """The list's lines: ({(path, kind, name): ceiling or None for "until"}, {generated path: generator}, problems)."""
    entries, generated, problems = {}, {}, []
    for number, line in enumerate(text.split("\n"), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        made, entry = GENERATED.match(line), ENTRY.match(line)
        if made:
            key, target, value = made.group(1), generated, made.group(2)
        elif entry:
            path, whole, part, name, ceiling = entry.groups()
            key, target, value = (path, whole or part, name), entries, int(ceiling) if ceiling else None
        else:
            problems.append("line %d of the list cannot be read: %s" % (number, line))
            continue
        if key in target:
            problems.append("line %d of the list is there twice: %s" % (number, line))
        target[key] = value
    return entries, generated, problems


def label(path, kind, name):
    return "%s %s%s" % (path, kind, " " + name if name else "")


def check(root, text):
    """What breaks the rule in the tree at root, with the list's text: one line per problem."""
    entries, generated, problems = read_list(text)
    for path, generator in sorted(generated.items()):
        if not os.path.isfile(os.path.join(root, path)):
            problems.append("%s is listed as generated but does not exist" % path)
            continue
        if not os.path.isfile(os.path.join(root, generator)):
            problems.append("%s: its generator %s does not exist" % (path, generator))
        with open(os.path.join(root, path), encoding="utf-8", errors="replace") as handle:
            head = "".join(handle.readline() for _ in range(HEAD_LINES))
        if "tools/" + os.path.basename(generator) not in head or "never edit by hand" not in head:
            problems.append("%s: its head does not name tools/%s and say \"never edit by hand\"" % (
                path, os.path.basename(generator)))
    files = [path for path in counted_files(root) if path not in generated]
    sizes = {}
    for path in files:
        try:
            measured = measure(root, path)
        except ValueError as error:
            problems.append("%s does not compile: %s" % (path, error))
            entries = {key: ceiling for key, ceiling in entries.items() if key[0] != path}
            continue
        sizes.update({(path, kind, name): size for (kind, name), size in measured.items()})
    for key, size in sorted(sizes.items(), key=lambda item: (item[0][0], item[0][1], item[0][2] or "")):
        limit = LIMITS[key[1]]
        if size <= limit:
            continue
        if key not in entries:
            problems.append("%s: %d, the limit is %d: split it first (addons/AGENTS.md, Splitting a file)" % (
                label(*key), size, limit))
        elif entries[key] is not None and size > entries[key]:
            problems.append("%s: %d, its ceiling is %d: split it first (addons/AGENTS.md, Splitting a file)" % (
                label(*key), size, entries[key]))
    for key in entries:
        if key[0] not in files:
            problems.append("%s: the file does not exist or is not counted, its line must go" % label(*key))
        elif sizes.get(key, 0) <= LIMITS[key[1]]:
            problems.append("%s: %d, no longer over the limit of %d, its line must go" % (
                label(*key), sizes.get(key, 0), LIMITS[key[1]]))
    return problems


def function(name, lines, inside=""):
    """The code of a function of that many lines."""
    return "local function %s()\n%s%s\nend\n" % (name, inside, "\n" * (lines - 3))


def upvalues(name, count):
    """The code of a function that reads that many of its file's locals."""
    names = ["u%d" % n for n in range(count)]
    return "local %s\nlocal function %s()\nreturn %s\nend\n" % (", ".join(names), name, ", ".join(names))


class RepositoryTest(unittest.TestCase):
    def test_no_file_or_function_is_over_its_limit(self):
        with open(os.path.join(ROOT, LIST), encoding="utf-8") as handle:
            problems = check(ROOT, handle.read())
        self.assertEqual([], problems, "\n" + "\n".join(problems))


class CheckTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = folder.name

    def write(self, path, text):
        path = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(text if isinstance(text, bytes) else text.encode("utf-8"))

    def problems(self, *lines):
        return check(self.root, "\n".join(lines))

    def assertProblem(self, start, *lines):
        """Exactly one problem, and it starts so."""
        problems = self.problems(*lines)
        self.assertEqual(1, len(problems), problems)
        self.assertTrue(problems[0].startswith(start), problems[0])

    def test_lines_of_a_file(self):
        self.write("addons/A/One.lua", "\n" * 1200)
        self.assertEqual([], self.problems())
        self.write("addons/A/One.lua", "\n" * 1201)
        self.assertProblem("addons/A/One.lua lines: 1201, the limit is 1200")
        # a last line without its line break counts, a byte order mark does not
        self.write("addons/A/One.lua", b"\xef\xbb\xbf" + b"\n" * 1200 + b"-- end")
        self.assertProblem("addons/A/One.lua lines: 1201,")

    def test_locals_at_the_top_level(self):
        self.write("addons/A/One.lua", "local a\n" * 160)
        self.assertEqual([], self.problems())
        self.write("addons/A/One.lua", "local a\n" * 161)
        self.assertProblem("addons/A/One.lua locals: 161, the limit is 160")

    def test_only_locals_active_at_once_count(self):
        blocks = "do\n" + "local a\n" * 100 + "end\n"
        inside = "local function F()\n" + "local a\n" * 100 + "end\n"
        self.write("addons/A/One.lua", blocks * 2 + "local a\n" * 100 + inside)
        self.assertEqual([], self.problems())

    def test_upvalues_of_a_function(self):
        self.write("addons/A/One.lua", upvalues("Reads", 50))
        self.assertEqual([], self.problems())
        self.write("addons/A/One.lua", upvalues("Reads", 51))
        self.assertProblem("addons/A/One.lua upvalues Reads: 51, the limit is 50")

    def test_lines_of_a_function(self):
        self.write("addons/A/One.lua", function("Long", 400))
        self.assertEqual([], self.problems())
        self.write("addons/A/One.lua", function("Long", 401))
        self.assertProblem("addons/A/One.lua function Long: 401, the limit is 400")

    def test_names_of_functions(self):
        body = "()\n" + "\n" * 400 + "end\n"
        for code, name in (("function FM.Pass" + body, "FM.Pass"), ("function Frame:OnShow" + body, "Frame:OnShow"),
                           ("local Step = function" + body, "Step"), ("FM.Step = function" + body, "FM.Step"),
                           ("local function Outer()\n    local function Inner" + body + "end\n", "Inner")):
            self.write("addons/A/One.lua", "local FM, Frame = {}, {}\n" + code)
            self.assertIn("addons/A/One.lua function %s: 402, the limit is 400" % name,
                          [problem.split(": split")[0] for problem in self.problems()])
        self.write("addons/A/One.lua", "hooksecurefunc('Name', function" + body[:-1] + ")\n")
        self.assertProblem("addons/A/One.lua function (without a name, line 1): 402,")

    def test_the_larger_of_two_functions_with_one_name_counts(self):
        self.write("addons/A/One.lua", function("Twin", 401) + function("Twin", 5))
        self.assertProblem("addons/A/One.lua function Twin: 401,")

    def test_a_ceiling(self):
        self.write("addons/A/One.lua", "\n" * 1300)
        self.assertEqual([], self.problems("addons/A/One.lua lines 1300"))
        self.assertEqual([], self.problems("addons/A/One.lua lines 1310"))
        self.assertProblem("addons/A/One.lua lines: 1300, its ceiling is 1299", "addons/A/One.lua lines 1299")

    def test_until_a_ticket_has_no_ceiling(self):
        self.write("addons/A/One.lua", "\n" * 1300)
        self.assertEqual([], self.problems("# a comment", "", "addons/A/One.lua lines until FRV-1"))

    def test_every_kind_of_entry(self):
        self.write("addons/A/One.lua", function("Long", 401) + upvalues("Reads", 51) + "local a\n" * 110)
        self.assertEqual(3, len(self.problems()))
        self.assertEqual([], self.problems("addons/A/One.lua function Long 401", "addons/A/One.lua upvalues Reads 51",
                                           "addons/A/One.lua locals until FRV-1"))
        # an entry stands for its own function and kind only
        self.assertEqual(4, len(self.problems("addons/A/One.lua function Reads 401")))

    def test_an_entry_no_longer_needed(self):
        self.write("addons/A/One.lua", "\n" * 1200)
        for entry in ("lines 1300", "lines until FRV-1", "locals 170", "function Gone 500", "upvalues Gone until FRV-1"):
            kind = re.sub(r" (\d+|until FRV-1)$", "", entry)
            self.assertProblem("addons/A/One.lua %s: %d, no longer over the limit" % (kind, 1200 if kind == "lines" else 0),
                               "addons/A/One.lua " + entry)

    def test_an_entry_of_a_file_that_is_gone(self):
        self.write("addons/A/One.lua", "")
        self.assertProblem("addons/A/Two.lua lines: the file does not exist", "addons/A/Two.lua lines until FRV-1")

    def test_what_is_not_counted(self):
        for path in ("addons/A/Libs/Lib/Lib.lua", "addons/A/tools/check.lua", "addons/A/JimsForeverAddOns.lua",
                     "addons/A/JimsForeverSettings.lua", "backports/B/B.lua", "addons/A/notes.txt"):
            self.write(path, "\n" * 1300)
        self.assertEqual([], self.problems())

    def test_a_generated_file(self):
        entry = "generated addons/A/Data.lua addons/A/tools/build.py"
        head = "-- Made by tools/build.py: never edit by hand.\n"
        self.write("addons/A/Data.lua", head + "\n" * 1300)
        self.assertEqual(2, len(self.problems(entry.replace("Data", "Other"))))  # Other.lua is gone, Data.lua is counted
        self.assertProblem("addons/A/Data.lua: its generator addons/A/tools/build.py does not exist", entry)
        self.write("addons/A/tools/build.py", "")
        self.assertEqual([], self.problems(entry))
        self.write("addons/A/Data.lua", "--\n" * (HEAD_LINES - 1) + head + "\n" * 1300)  # the head's last line
        self.assertEqual([], self.problems(entry))
        self.write("addons/A/Data.lua", "--\n" * HEAD_LINES + head + "\n" * 1300)  # below the head
        self.assertProblem("addons/A/Data.lua: its head does not name tools/build.py", entry)
        self.write("addons/A/Data.lua", "-- Written by hand.\n" + "\n" * 1300)
        self.assertProblem("addons/A/Data.lua: its head does not name tools/build.py", entry)

    def test_a_list_that_cannot_be_read(self):
        self.write("addons/A/One.lua", "\n" * 1300)
        for line in ("addons/A/One.lua", "addons/A/One.lua lines", "addons/A/One.lua lines until later",
                     "addons/A/One.lua function 500", "addons/A/One.lua size 1300"):
            self.assertProblem("line 1 of the list cannot be read", line, "addons/A/One.lua lines 1300")
        self.assertProblem("line 2 of the list is there twice", *["addons/A/One.lua lines 1300"] * 2)

    def test_a_file_that_does_not_compile(self):
        self.write("addons/A/One.lua", "local = 1\n")
        self.assertProblem("addons/A/One.lua does not compile:", "addons/A/One.lua lines 1300")


if __name__ == "__main__":
    unittest.main()
