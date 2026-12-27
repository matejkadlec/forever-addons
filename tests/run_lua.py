#!/usr/bin/env python3
"""Runs Lua test files beside each other: one `lua5.1 tests/run.lua <file>` per file, as many at once as the machine has
cores (FRV-1185). tests/run.sh gives it every tests/*/*_test.lua, .github/scripts/release_addon.py those of one AddOn.
Usage from the repository root: python3 tests/run_lua.py tests/foreverfreemarket/diff_test.lua ...

Prints each file's output in the order the files were given, then the sum of their tests and the files that failed. A
file fails when its process ends with an error or without its closing line "<n> tests, <n> failed": a file that breaks
while loading, a process that dies and one that leaves early all count. Exits with 1 when a file failed or none was given.
"""

import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

SUMMARY = re.compile(r"(\d+) tests, (\d+) failed")


def run_file(path):
    """One file in its own process: its output without the closing line, its tests, its failed tests, why it failed or None."""
    done = subprocess.run(["lua5.1", "tests/run.lua", path], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    lines = done.stdout.decode("utf-8", "replace").splitlines()
    summary = SUMMARY.fullmatch(lines[-1]) if lines else None
    if not summary:
        return lines, 0, 0, "ended before its tests were done (exit code %d)" % done.returncode
    count, failed = int(summary.group(1)), int(summary.group(2))
    problem = None
    if failed:
        problem = "%d of %d tests failed" % (failed, count)
    elif done.returncode != 0:
        problem = "exit code %d" % done.returncode
    return lines[:-1], count, failed, problem


def main(files):
    if not files:
        print("No test files given. Run tests/run.sh from the repository root.")
        return 1
    count, failed, problems = 0, 0, []
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 1) as pool:
        for path, (lines, file_count, file_failed, problem) in zip(files, pool.map(run_file, files)):
            for line in lines:
                print(line)
            sys.stdout.flush()
            count += file_count
            failed += file_failed
            if problem:
                problems.append("FAILED FILE  %s: %s" % (path, problem))
    for problem in problems:
        print(problem)
    print("%d tests in %d files, %d failed, %d files failed" % (count, len(files), failed, len(problems)))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
