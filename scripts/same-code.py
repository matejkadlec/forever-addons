#!/usr/bin/env python3
"""Proof that a refactor only moved code: every function compiles to the same Lua 5.1 bytecode before and after (FRV-1068).

    scripts/same-code.py <before rev> <after rev> <path>...
    scripts/same-code.py origin/master HEAD addons/ForeverFreeMarket/trade

The paths are files or folders from the repository's root; both revisions are read from Git, so uncommitted changes do
not count. Each function of the .lua files under them is compiled with `luac5.1 -l -l`, its listing stripped of line
numbers, addresses and the function's place in its file, and the two sets of listings are compared. A function moved to
another file, with the locals it reads handed over under the same names, is the same on both sides. What is listed is
what a reviewer has to read: a function that exists only before (removed or changed) or only after (new or changed).

The code of a file outside any function (its main chunk) is not compared: there the hand-over lines are the change.
Numbers are compared as luac prints them, with 14 digits.
Which nested function a function creates where is not compared either, only that each one exists on both sides: two
nested functions whose bodies change places (`a.x = function() return 1 end; a.y = function() return 2 end` with the 1
and the 2 swapped) are "the same".

Exit code: 0 when every function is the same, 1 when one differs, 2 when the comparison could not run.
"""
import re
import subprocess
import sys

HEAD = re.compile(r"^(main|function) <.*?:(\d+),\d+> \((\d+) instructions?, \d+ bytes at 0x[0-9a-f]+\)$")
# where a listing holds a source line or an address; a "0x..." inside a string constant is code and stays
LINE = re.compile(r"^(\t\d+\t)\[(?:\d+|-)\]")
CLOSURE = re.compile(r"^(\t\d+\t\tCLOSURE .*; )0x[0-9a-f]+$")
SECTION = re.compile(r"^((?:constants|locals|upvalues) \(\d+\) for )0x[0-9a-f]+:$")


class Failed(Exception):
    """The comparison cannot run: a wrong revision or path, a file that does not compile."""


def git(*args):
    run = subprocess.run(["git", *args], capture_output=True)
    if run.returncode:
        raise Failed("git %s: %s" % (" ".join(args), run.stderr.decode("utf-8", "replace").strip()))
    return run.stdout


def lua_files(rev, paths):
    """The .lua files under the paths in a revision, as paths from the repository's root."""
    out = git("ls-tree", "-r", "-z", "--name-only", "--full-tree", rev, "--", *paths)
    return [name for name in out.decode("utf-8").split("\0") if name.endswith(".lua")]


def functions(rev, path):
    """Every function of a file: where it starts, its first line of code, and its listing without lines and addresses."""
    data = git("show", "%s:%s" % (rev, path))
    if data.startswith(b"\xef\xbb\xbf"):  # WoW accepts a byte order mark, luac5.1 does not
        data = data[3:]
    run = subprocess.run(["luac5.1", "-l", "-l", "-p", "-"], input=data, capture_output=True)
    if run.returncode:
        raise Failed("%s:%s does not compile: %s" % (rev, path, run.stderr.decode("utf-8", "replace").strip()))
    source = data.decode("utf-8", "replace").split("\n")
    found, current = [], None
    for line in run.stdout.decode("utf-8", "replace").split("\n"):
        head = HEAD.match(line)
        if head:
            current = None
            if head.group(1) == "function":
                start = int(head.group(2))
                current = {"file": path, "line": start, "text": source[start - 1].strip()[:70],
                           "code": ["%s instructions" % head.group(3)]}
                found.append(current)
        elif current:
            line = LINE.sub(r"\1", line)
            line = CLOSURE.sub(r"\1", line)
            current["code"].append(SECTION.sub(r"\1", line))
    return found


def collect(rev, files):
    """The functions of the files by their listing."""
    by_code = {}
    for path in files:
        for function in functions(rev, path):
            by_code.setdefault("\n".join(function["code"]), []).append(function)
    return by_code


def pair(before, after):
    """Functions of one listing on both sides: those in one file first, then the rest as moved ones.

    Returns how many are the same, how many of those moved, and what is left on each side."""
    left_before, left_after, same = [], list(after), 0
    for function in before:
        twin = next((other for other in left_after if other["file"] == function["file"]), None)
        if twin:
            left_after.remove(twin)
            same += 1
        else:
            left_before.append(function)
    moved = min(len(left_before), len(left_after))
    return same + moved, moved, left_before[moved:], left_after[moved:]


def main(args):
    if len(args) < 3 or args[0].startswith("-"):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    before_rev, after_rev, paths = args[0], args[1], args[2:]
    try:
        before_files, after_files = lua_files(before_rev, paths), lua_files(after_rev, paths)
        for path in paths:  # a mistyped path would compare nothing and look like a proof
            inside = path.rstrip("/") + "/"
            if not any(name == path or name.startswith(inside) for name in before_files + after_files):
                raise Failed("no .lua file at %s in either revision" % path)
        before, after = collect(before_rev, before_files), collect(after_rev, after_files)
    except (Failed, OSError) as error:
        print("same-code: %s" % error, file=sys.stderr)
        return 2
    same = moved = 0
    only_before, only_after = [], []
    for code in {**before, **after}:
        both, elsewhere, gone, new = pair(before.get(code, []), after.get(code, []))
        same, moved = same + both, moved + elsewhere
        only_before += gone
        only_after += new
    print("%d functions before, %d after: %d the same (%d of them in another file)" % (
        same + len(only_before), same + len(only_after), same, moved))
    for label, rows in (("only before", only_before), ("only after", only_after)):
        for function in sorted(rows, key=lambda f: (f["file"], f["line"])):
            print("  %-11s %s:%d  %s" % (label, function["file"], function["line"], function["text"]))
    return 1 if only_before or only_after else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
