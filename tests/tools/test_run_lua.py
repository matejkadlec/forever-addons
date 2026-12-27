#!/usr/bin/env python3
"""tests/run_lua.py (FRV-1185) on small made-up test files: the sum of the tests and the order of the output, and each way
a file fails the run: a failed test, an error while loading, a process that dies or leaves before its tests are done, a
file that is not there, no file at all. Standard library and lua5.1; run from anywhere (tests/run.sh).
"""
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GOOD = 'local H = require("harness")\nH.test("%s", function() H.eq(1, 1) end)\n'


class RunLuaTest(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)

    def file(self, name, source):
        path = os.path.join(self.folder.name, name)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(source)
        return path

    def run_files(self, *files):
        done = subprocess.run([sys.executable, "-B", "tests/run_lua.py", *files], cwd=ROOT, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT)
        return done.returncode, done.stdout.decode("utf-8").splitlines()

    def assert_fails(self, source, why, tests=1, failed=0):
        """The file fails the run beside a good one, whose test still runs, and is named with the reason."""
        bad = self.file("bad_test.lua", source)
        code, lines = self.run_files(bad, self.file("good_test.lua", GOOD % "fine"))
        self.assertEqual(code, 1)
        self.assertEqual(lines[-2], "FAILED FILE  %s: %s" % (bad, why))
        self.assertEqual(lines[-1], "%d tests in 2 files, %d failed, 1 files failed" % (tests, failed))
        return lines

    def test_the_sum_and_the_order_of_the_files(self):
        slow = self.file("slow_test.lua", "local stop = os.clock() + 0.3\nwhile os.clock() < stop do end\n" + GOOD % "slow"
                         + 'H.test("second", function() end)\n')
        fast = self.file("fast_test.lua", GOOD % "fast")
        code, lines = self.run_files(slow, fast)
        self.assertEqual(code, 0)
        self.assertEqual(lines, ["ok    %s: slow" % slow, "ok    %s: second" % slow, "ok    %s: fast" % fast,
                                 "3 tests in 2 files, 0 failed, 0 files failed"])

    def test_a_failed_test(self):
        lines = self.assert_fails(GOOD % "holds" + 'H.test("breaks", function() H.eq(1, 2) end)\n', "1 of 2 tests failed",
                                  tests=3, failed=1)
        self.assertTrue(any(line.startswith("FAIL  ") and line.endswith("bad_test.lua: breaks") for line in lines), lines)

    def test_a_file_that_breaks_while_loading(self):
        lines = self.assert_fails(GOOD % "never runs" + 'error("broken on load")\n',
                                  "ended before its tests were done (exit code 1)")
        self.assertTrue(any("broken on load" in line for line in lines), lines)

    def test_a_process_that_leaves_with_0_before_its_tests(self):
        self.assert_fails(GOOD % "never runs" + "os.exit(0)\n", "ended before its tests were done (exit code 0)")

    def test_a_process_that_dies(self):
        self.assert_fails('local H = require("harness")\nH.test("dies", function()\n'
                          '    local pid = io.open("/proc/self/stat"):read("*n")\n    os.execute("kill -9 " .. pid)\nend)\n',
                          "ended before its tests were done (exit code -9)")

    def test_a_file_that_is_not_there_and_no_file(self):
        self.assertEqual(self.run_files(os.path.join(self.folder.name, "gone_test.lua"))[0], 1)
        self.assertEqual(self.run_files()[0], 1)


if __name__ == "__main__":
    unittest.main()
