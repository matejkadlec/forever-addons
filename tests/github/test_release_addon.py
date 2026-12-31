#!/usr/bin/env python3
"""The release script (.github/scripts/release_addon.py, the "Release" workflow, FRV-129): the tag
against the AddOn's .toc, the checks, the zip with only the AddOn's folder at its top (without what
## X-Release-Exclude names, FRV-429), the changelog (every CHANGELOG.md section since the AddOn's
previous release, FRV-667; none stops a tag run, FRV-431), the AddOns on CurseForge with their
CHANGELOG.md (FRV-666), the CurseForge game version lookup and upload with the API faked, and that the
workflow names no AddOn and uploads nothing before the checks. Standard library and git only; run from
the repository root (tests/run.sh).
"""
import contextlib
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import urllib.error
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "release.yml")


def load_script():
    path = os.path.join(ROOT, ".github", "scripts", "release_addon.py")
    spec = importlib.util.spec_from_file_location("release_addon", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


ra = load_script()

TOC = (
    "## Interface: 16001\n"
    "## Title: |cFFFF8000Forever|r Test Camp\n"
    "## Version: 1.2.3\n"
    "## X-Curse-Project-ID: 123456\n"
    "Core.lua\n"
)


def git(root, *args):
    return subprocess.run(
        ["git", "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false",
         "-c", "tag.gpgsign=false"] + list(args),
        cwd=root, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    ).stdout.decode("utf-8")


class Repo:
    """A throwaway Git repository shaped like this one."""

    def __init__(self):
        self.root = tempfile.mkdtemp(prefix="release-test-")
        git(self.root, "init", "-q")

    def write(self, path, text, mode="w"):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, mode) as handle:
            handle.write(text)

    def commit(self):
        git(self.root, "add", "-A")
        git(self.root, "commit", "-q", "-m", "files")

    def close(self):
        shutil.rmtree(self.root, ignore_errors=True)


def addon_repo(toc=TOC, addon="TestCamp", license_text="All Rights Reserved own\n"):
    repo = Repo()
    repo.write("LICENSE", "All Rights Reserved root\n")
    repo.write("addons/%s/%s.toc" % (addon, addon), toc)
    repo.write("addons/%s/Core.lua" % addon, "local x = 1\n")
    repo.write("addons/%s/ui/Panel.lua" % addon, "local y = 2\n")
    repo.write("addons/%s/README.md" % addon, "# Test\n")
    repo.write("addons/%s/AGENTS.md" % addon, "agent guide\n")
    repo.write("addons/%s/CLAUDE.md" % addon, "@AGENTS.md\n")
    repo.write("addons/%s/ui/AGENTS.md" % addon, "deeper: an AddOn file\n")
    if license_text is not None:
        repo.write("addons/%s/LICENSE" % addon, license_text)
    repo.write("addons/OtherAddOn/OtherAddOn.toc", "## Interface: 16001\n## Version: 9.9.9\n")
    repo.write("tests/testcamp/core_test.lua", "-- test\n")
    repo.write("tests/run.lua", "print(\"1 tests, 0 failed\")\n")
    repo.write("docs/README.md", "docs\n")
    repo.commit()
    return repo


def quiet(function, *args, **kwargs):
    """Run function with stdout captured; return (result, printed text)."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        result = function(*args, **kwargs)
    return result, out.getvalue()


def set_released(root, *versions):
    """What release_due.py state adds between prepare and build: the versions already released."""
    ra.save_info(root, dict(ra.load_info(root), released=list(versions)))


class FakeResponse:
    def __init__(self, status, body):
        self.status = status
        self._body = body.encode("utf-8") if isinstance(body, str) else body

    def read(self):
        return self._body

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class FakeApi:
    """Answers the CurseForge calls by URL and records each request."""

    def __init__(self, versions=None, upload=(200, '{"id": 4242}')):
        self.versions = versions if versions is not None else [
            {"id": 13001, "gameVersionTypeID": 88568, "name": "1.60.0", "slug": "1-60-0"},
            {"id": 13002, "gameVersionTypeID": 88568, "name": "1.60.1", "slug": "1-60-1"},
            {"id": 9001, "gameVersionTypeID": 67408, "name": "1.60.1", "slug": "1-60-1"},
            {"id": 9002, "gameVersionTypeID": 517, "name": "11.2.7", "slug": "11-2-7"},
        ]
        self.upload = upload
        self.requests = []

    def __call__(self, request, timeout=None):
        self.requests.append(request)
        if request.full_url.endswith("/game/wow/versions"):
            return FakeResponse(200, json.dumps(self.versions))
        status, body = self.upload
        if status != 200:
            raise urllib.error.HTTPError(request.full_url, status, "error", {}, io.BytesIO(body.encode("utf-8")))
        return FakeResponse(status, body)


class TagTests(unittest.TestCase):
    def test_release_tag(self):
        self.assertEqual(ra.parse_tag("ForeverCampFeatures-v1.1.3"), ("ForeverCampFeatures", "1.1.3", "1.1.3", "release"))

    def test_pre_release_tags_set_their_type(self):
        self.assertEqual(ra.parse_tag("ForeverCampFeatures-v1.2.0-beta"), ("ForeverCampFeatures", "1.2.0-beta", "1.2.0", "beta"))
        self.assertEqual(ra.parse_tag("ForeverCampFeatures-v1.2.0-beta.2")[3], "beta")
        self.assertEqual(ra.parse_tag("ForeverCampFeatures-v1.2.0-alpha3")[1:], ("1.2.0-alpha3", "1.2.0", "alpha"))

    def test_other_tags_are_refused(self):
        for tag in ("", "ForeverCampFeatures", "ForeverCampFeatures-1.1.3", "ForeverCampFeatures-vabc",
                    "Skada-v2.6.2-forever4", "../etc-v1.0.0", "Forever.Camp-v1.0.0", "Camp-v1.0.0-rc1"):
            with self.assertRaises(ra.ReleaseError, msg=tag):
                ra.parse_tag(tag)


class TocTests(unittest.TestCase):
    def test_byte_order_mark_crlf_and_first_key(self):
        repo = Repo()
        try:
            repo.write("A.toc", "﻿## Interface: 16001\r\n## Version:  1.0.0 \r\n## Version: 2.0.0\r\n", mode="w")
            self.assertEqual(ra.read_toc(os.path.join(repo.root, "A.toc")), {"Interface": "16001", "Version": "1.0.0"})
        finally:
            repo.close()

    def test_title_without_codes(self):
        self.assertEqual(ra.clean_title("|cFFFF8000Forever|r Camp Features"), "Forever Camp Features")
        self.assertEqual(ra.clean_title("|TInterface\\Icons\\X:16|t |cff00ff00Big|r  Name"), "Big Name")

    def test_forever_game_versions(self):
        self.assertEqual(ra.interface_to_version("16001"), "1.60.1")
        self.assertEqual(ra.forever_game_versions("16001"), ["1.60.1"])
        self.assertEqual(ra.forever_game_versions("11507, 16001, 16102"), ["1.60.1", "1.61.2"])
        self.assertEqual(ra.forever_game_versions("110200"), [])
        self.assertEqual(ra.forever_game_versions(""), [])


class PrepareTests(unittest.TestCase):
    def setUp(self):
        self.repo = addon_repo()

    def tearDown(self):
        self.repo.close()

    def test_release_info(self):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        self.assertEqual(info["display_name"], "Forever Test Camp 1.2.3")
        self.assertEqual(info["zip"], "dist/TestCamp-1.2.3.zip")
        self.assertEqual(info["game_versions"], ["1.60.1"])
        self.assertEqual(info["project_id"], "123456")
        self.assertEqual((info["release_type"], info["prerelease"]), ("release", False))

    def test_version_must_match_the_toc(self):
        with self.assertRaisesRegex(ra.ReleaseError, r"1\.2\.2 is not the \.toc's ## Version: 1\.2\.3"):
            ra.prepare(self.repo.root, "TestCamp-v1.2.2")

    def test_pre_release_of_the_toc_version(self):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3-beta")
        self.assertEqual((info["release_type"], info["prerelease"], info["version"]), ("beta", True, "1.2.3-beta"))
        self.assertEqual(info["display_name"], "Forever Test Camp 1.2.3-beta")
        with self.assertRaises(ra.ReleaseError):
            ra.prepare(self.repo.root, "TestCamp-v1.2.4-beta")

    def test_the_zip_of_a_beta_is_named_like_its_release(self):
        # FRV-1316: CurseForge changes the Beta's type and display name later, never its file name
        for version, name in (("1.2.3-beta", "1.2.3"), ("1.2.3", "1.2.3"), ("1.2.3-beta2", "1.2.3-beta2"),
                              ("1.2.3-beta.2", "1.2.3-beta.2"), ("1.2.3-alpha", "1.2.3-alpha")):
            self.assertEqual(ra.prepare(self.repo.root, "TestCamp-v" + version)["zip"], "dist/TestCamp-%s.zip" % name, version)
        self.assertEqual(ra.zip_names("TestCamp", "1.2.3-beta"), ["TestCamp-1.2.3.zip", "TestCamp-1.2.3-beta.zip"])
        self.assertEqual(ra.zip_names("TestCamp", "1.2.3"), ["TestCamp-1.2.3.zip", "TestCamp-1.2.3-release.zip"])
        self.assertEqual(ra.zip_names("TestCamp", "1.2.3-alpha"), ["TestCamp-1.2.3-alpha.zip"])

    def test_unknown_folder_and_backports(self):
        self.repo.write("backports/Skada/Skada.toc", "## Interface: 16001\n## Version: 1.0.0\n")
        for tag in ("Unknown-v1.0.0", "testcamp-v1.2.3", "Skada-v1.0.0"):
            with self.assertRaisesRegex(ra.ReleaseError, "there is no AddOn addons/", msg=tag):
                ra.prepare(self.repo.root, tag)

    def test_without_project_id(self):
        self.repo.write("addons/TestCamp/TestCamp.toc", TOC.replace("## X-Curse-Project-ID: 123456\n", ""))
        self.assertEqual(ra.prepare(self.repo.root, "TestCamp-v1.2.3")["project_id"], "")

    def test_relations(self):
        self.assertEqual(ra.prepare(self.repo.root, "TestCamp-v1.2.3")["relations"], [], "none declared")
        self.repo.write("addons/TestCamp/TestCamp.toc", TOC + "## X-Curse-Required-Dependencies: foreverartisan, libstub\n"
                        "## X-Curse-Optional-Dependencies: tomtom\n")
        self.assertEqual(ra.prepare(self.repo.root, "TestCamp-v1.2.3")["relations"], [
            {"slug": "foreverartisan", "type": "requiredDependency"},
            {"slug": "libstub", "type": "requiredDependency"},
            {"slug": "tomtom", "type": "optionalDependency"},
        ])

    def test_bad_relations(self):
        cases = (
            ("## X-Curse-Required-Dependencies: ForeverArtisan_Core\n", "is not a CurseForge project slug"),
            ("## X-Curse-Required-Dependencies: tomtom\n## X-Curse-Optional-Dependencies: tomtom\n", "twice"),
        )
        for extra, error in cases:
            self.repo.write("addons/TestCamp/TestCamp.toc", TOC + extra)
            with self.assertRaisesRegex(ra.ReleaseError, error):
                ra.prepare(self.repo.root, "TestCamp-v1.2.3")

    def test_bad_toc_fields(self):
        cases = (
            (TOC.replace("123456", "test-camp"), "is not a number"),
            (TOC.replace("16001", "11507"), "no WoW: Forever interface"),
            (TOC.replace("## Version: 1.2.3\n", ""), "has no ## Version:"),
        )
        for toc, error in cases:
            self.repo.write("addons/TestCamp/TestCamp.toc", toc)
            with self.assertRaisesRegex(ra.ReleaseError, error):
                ra.prepare(self.repo.root, "TestCamp-v1.2.3")

    def test_every_addon_of_the_repository_by_its_tag_alone(self):
        addons = sorted(name for name in os.listdir(os.path.join(ROOT, "addons"))
                        if os.path.isfile(os.path.join(ROOT, "addons", name, name + ".toc")))
        self.assertTrue(addons)
        with open(WORKFLOW, encoding="utf-8") as handle:
            # what the workflow runs: no comment and no input description (they give an example tag)
            workflow = "\n".join(line for line in handle.read().splitlines()
                                  if not line.strip().startswith(("#", "description:")))
        for addon in addons:
            version = ra.read_toc(os.path.join(ROOT, "addons", addon, addon + ".toc"))["Version"]
            info = ra.prepare(ROOT, "%s-v%s" % (addon, version))
            self.assertEqual(info["game_versions"], ["1.60.1"], addon)
            self.assertNotIn(addon, workflow, "the workflow names %s" % addon)


class BuildTests(unittest.TestCase):
    def setUp(self):
        self.repo = addon_repo()

    def tearDown(self):
        self.repo.close()

    def build(self, message="- a change"):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        entries, printed = quiet(ra.build, self.repo.root, info, message)
        with zipfile.ZipFile(os.path.join(self.repo.root, info["zip"])) as archive:
            names = archive.namelist()
            files = {name: archive.read(name).decode("utf-8") for name in names if not name.endswith("/")}
        return entries, names, files, printed

    def test_only_the_addon_folder_at_the_top(self):
        self.repo.write("addons/TestCamp/untracked.lua", "local z = 3\n")
        entries, names, files, _ = self.build()
        self.assertEqual(entries, names)
        self.assertEqual({name.split("/")[0] for name in names}, {"TestCamp"})
        self.assertEqual(sorted(files), [
            "TestCamp/Core.lua", "TestCamp/LICENSE", "TestCamp/README.md", "TestCamp/TestCamp.toc",
            "TestCamp/ui/AGENTS.md", "TestCamp/ui/Panel.lua",
        ])
        self.assertIn("TestCamp/", names)
        self.assertIn("TestCamp/ui/", names)
        self.assertEqual(files["TestCamp/LICENSE"], "All Rights Reserved own\n")
        # folders extract as drwxr-xr-x with unzip on Linux and macOS, never as mode 000
        with zipfile.ZipFile(os.path.join(self.repo.root, "dist", "TestCamp-1.2.3.zip")) as archive:
            for name in ("TestCamp/", "TestCamp/ui/"):
                attr = archive.getinfo(name).external_attr
                self.assertEqual(attr >> 16, 0o40755, name)
                self.assertTrue(attr & 0x10, name)

    def test_the_repository_license_when_the_addon_has_none(self):
        self.repo.close()
        self.repo = addon_repo(license_text=None)
        _, _, files, printed = self.build()
        self.assertEqual(files["TestCamp/LICENSE"], "All Rights Reserved root\n")
        self.assertIn("::notice::addons/TestCamp/ has no LICENSE of its own", printed)
        self.assertIn("the repository's LICENSE (All Rights Reserved)", printed)

    def test_release_notes(self):
        self.build("Fixed the alert")
        with open(os.path.join(self.repo.root, "dist", "changelog.md"), encoding="utf-8") as handle:
            self.assertEqual(handle.read(), "Fixed the alert\n")
        with open(os.path.join(self.repo.root, "dist", "release-notes.md"), encoding="utf-8") as handle:
            notes = handle.read()
        self.assertTrue(notes.startswith("Fixed the alert\n"))
        self.assertIn("copy the `TestCamp` folder of `TestCamp-1.2.3.zip`", notes)


class ChangelogTests(unittest.TestCase):
    def setUp(self):
        self.repo = addon_repo()
        self.folder = os.path.join(self.repo.root, "addons", "TestCamp")

    def tearDown(self):
        self.repo.close()

    def changelog(self, text, tagged=(), tag="TestCamp-v1.2.3"):
        self.repo.write("addons/TestCamp/CHANGELOG.md", text)
        return ra.build_changelog(self.folder, ra.prepare(self.repo.root, tag), "tag message", tagged=tagged)

    def test_the_sections_of_the_file(self):
        text = ("# Changelog\r\n\r\n## 1.2.4\r\n- later\r\n\r\n## 1.2.3 (released 2026-12-16)\r\n\r\n- the fix\r\n### Details\r\n"
                "- more\r\n")
        self.assertEqual(ra.changelog_sections(text, "x"), [
            {"version": "1.2.4", "marked": "", "replaces": "", "body": "- later"},
            {"version": "1.2.3", "marked": "2026-12-16", "replaces": "", "body": "- the fix\n### Details\n- more"},
        ])

    def test_a_section_that_replaces_versions(self):
        text = "## 1.2.10 (replaces 1.2.8)\n- fix\n## 1.2.9\n- b\n## 1.2.8\n- a\n## 1.2.7 (released 2026-12-16) (replaces 1.2.6)\n- c\n"
        sections = ra.changelog_sections(text, "x")
        self.assertEqual([section["replaces"] for section in sections], ["1.2.8", "", "", "1.2.6"])
        self.assertEqual(sections[3]["marked"], "2026-12-16")
        for version, by in (("1.2.10", None), ("1.2.9", "1.2.10"), ("1.2.8-beta", "1.2.10"), ("1.2.7", None), ("1.2.6", "1.2.7")):
            self.assertEqual(ra.replaced_by(version, sections), by, version)
        for heading in ("## 1.2.3 (replaces 1.2.3)", "## 1.2.3 (replaces 1.3.0)"):
            with self.assertRaisesRegex(ra.ReleaseError, "not older than its own", msg=heading):
                ra.changelog_sections(heading + "\n- x\n", "x")
        # the mark is for the workflow: players read the version alone
        self.assertTrue(self.changelog("## 1.2.3 (replaces 1.2.2)\n- fix\n## 1.2.2\n- bad\n")[0].startswith("## 1.2.3\n\n- fix"))

    def test_a_heading_that_is_no_version_stops_the_run(self):
        # its text would be lost, or a mark with a typo would publish everything before it again
        for heading in ("## Version 1.2.2", "## 1.2.2 (relased 2026-12-16)", "## 1.2.2 (released)", "## Unreleased",
                        "## 1.2.2 (replaces)", "## 1.2.2 (replaced 1.2.1)"):
            with self.assertRaisesRegex(ra.ReleaseError, "CHANGELOG.md: the heading .* is no version", msg=heading):
                self.changelog("## 1.2.3\n- new\n\n%s\n- old\n" % heading)

    def test_version_order(self):
        versions = ["1.2.0-alpha", "1.2.0-beta", "1.2.0-beta2", "1.2.0-beta.10", "1.2.0", "1.2.1", "1.10.0"]
        self.assertEqual(sorted(reversed(versions), key=ra.version_key), versions)
        self.assertEqual(ra.version_key("1.2"), ra.version_key("1.2.0"))

    def test_one_section_since_the_last_tag(self):
        changelog, source = self.changelog("# Title\n\n## 1.2.3\n\n- new\n\n## 1.2.2\n\n- old\n", tagged=["1.2.3", "1.2.2"])
        self.assertEqual(changelog, "- new", "its version is the file's name already: no heading")
        self.assertEqual(source, "addons/TestCamp/CHANGELOG.md, 1.2.3 (since the release of 1.2.2)")

    def test_every_section_since_the_last_tag_newest_first(self):
        # 1.2.2 and 1.2.1 never got released; the order is the versions', not the file's
        text = "## 1.2.1\n- one\n## 1.2.3\n- three\n## 1.2.2\n- two\n## 1.2.0\n- tagged\n## 1.1.0\n- older\n"
        changelog, source = self.changelog(text, tagged=["1.2.3", "1.1.0", "1.2.0"])
        self.assertEqual(changelog, "## 1.2.3\n\n- three\n\n## 1.2.2\n\n- two\n\n## 1.2.1\n\n- one")
        self.assertIn("1.2.3, 1.2.2, 1.2.1 (since the release of 1.2.0)", source)

    def test_a_first_release_marked_by_hand(self):
        text = "## 1.2.3\n- three\n## 1.2.2\n- two\n## 1.2.1 (released 2026-12-16)\n- First release on CurseForge\n"
        changelog, source = self.changelog(text, tagged=["1.2.3"])
        self.assertEqual(changelog, "## 1.2.3\n\n- three\n\n## 1.2.2\n\n- two")
        self.assertIn("since the release of 1.2.1", source)
        # a tag after the marked version is the newer release
        self.assertEqual(self.changelog(text, tagged=["1.2.3", "1.2.2"])[0], "- three")

    def test_no_release_before_publishes_every_section(self):
        changelog, source = self.changelog("## 1.2.3\n- three\n## 1.2.2\n- two\n", tagged=["1.2.3"])
        self.assertEqual(changelog, "## 1.2.3\n\n- three\n\n## 1.2.2\n\n- two")
        self.assertIn("no release before it", source)

    def test_newer_sections_and_releases_stay_out(self):
        # an older version tagged again after a later release
        text = "## 1.2.4 (released 2026-12-16)\n- later\n## 1.2.3\n- three\n## 1.2.2\n- two\n"
        self.assertEqual(self.changelog(text, tagged=["1.2.2", "1.3.0"])[0], "- three")

    def test_pre_releases(self):
        text = "## 1.2.3\n- three\n## 1.2.2\n- two\n## 1.2.1\n- one\n"
        both = "## 1.2.3\n\n- three\n\n## 1.2.2\n\n- two"
        # a beta takes the section of the version it leads to, and does not count as the previous release
        self.assertEqual(self.changelog(text, tagged=["1.2.1"], tag="TestCamp-v1.2.3-beta")[0], both)
        self.assertEqual(self.changelog(text, tagged=["1.2.1", "1.2.3-beta"])[0], both)

    def test_what_counts_as_released(self):
        def release(tag, body="", assets=(), **more):
            return dict({"tag_name": tag, "body": body, "assets": [{"name": name} for name in assets]}, **more)
        releases = [
            release("TestCamp-v1.2.0", "- from before the marks", ["TestCamp-1.2.0.zip"]),
            release("TestCamp-v1.2.1", "- x\n\n" + ra.mark("uploaded", "42 2026-12-26T04:23:00Z"), ["TestCamp-1.2.1.zip"]),
            release("TestCamp-v1.2.2", "- x\n\n" + ra.mark("pending"), ["TestCamp-1.2.2.zip"]),
            release("TestCamp-v1.2.3", "- x\n\n" + ra.mark("started", "2026-12-26T04:23:00Z"), ["TestCamp-1.2.3.zip"]),
            release("TestCamp-v1.2.4", "made by hand, its run is not done"),
            release("TestCamp-v1.2.5", ra.mark("none")),
            release("TestCamp-v1.2.6", ra.mark("uploaded", "43"), draft=True),
            release("TestCampTwo-v5.0.0", ra.mark("uploaded", "44")), release("other"),
            release("TestCamp-v1.1.9-beta", "- from before the marks", ["TestCamp-1.1.9-beta.zip"]),
        ]
        entries = ra.addon_releases(releases, "TestCamp")
        self.assertEqual([entry["state"] for entry in entries], ["uploaded", "uploaded", "pending", "started", "pending", "none",
                                                                     "uploaded"])
        self.assertEqual(ra.released_versions(entries, "123456"), ["1.2.0", "1.2.1", "1.1.9-beta"])
        self.assertEqual(ra.released_versions(entries, ""), ["1.2.0", "1.2.1", "1.2.5", "1.1.9-beta"], "GitHub is all it needs")

    def test_the_mark_of_a_release_changes_and_its_text_stays(self):
        body = ra.with_mark("- the fix\n", "pending")
        self.assertEqual(body, "- the fix\n\n<!-- curseforge: pending -->\n")
        self.assertEqual(ra.with_mark(body, "uploaded", "42 x"), "- the fix\n\n<!-- curseforge: uploaded 42 x -->\n")

    def test_the_build_reads_what_is_released_and_ships_the_file(self):
        self.repo.write("addons/TestCamp/CHANGELOG.md", "## 1.2.3\n- three\n## 1.2.2\n- two\n## 1.2.1\n- one\n")
        self.repo.commit()
        git(self.repo.root, "tag", "TestCamp-v1.2.2")  # the tag of a run that failed is no release
        info = dict(ra.prepare(self.repo.root, "TestCamp-v1.2.3"), released=["1.2.1"])
        entries, _ = quiet(ra.build, self.repo.root, info, "")
        for name in ("CHANGELOG.md", "LICENSE", "README.md"):
            self.assertIn("TestCamp/" + name, entries)
        both = "## 1.2.3\n\n- three\n\n## 1.2.2\n\n- two\n"
        for name in ("changelog.md", "release-notes.md"):
            with open(os.path.join(self.repo.root, "dist", name), encoding="utf-8") as handle:
                text = handle.read()
            self.assertTrue(text.startswith(both), name)
            self.assertEqual("<!-- curseforge: pending -->" in text, name == "release-notes.md", "only GitHub gets the mark")

    def test_changelog_file_first(self):
        self.repo.write("addons/TestCamp/CHANGELOG.md", "## 1.2.3\n- from the file\n")
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        self.assertEqual(ra.build_changelog(self.folder, info, "tag message")[0], "- from the file")
        beta = ra.prepare(self.repo.root, "TestCamp-v1.2.3-beta")
        self.assertEqual(ra.build_changelog(self.folder, beta, "")[0], "- from the file")

    def test_changelog_file_without_the_version_fails(self):
        self.repo.write("addons/TestCamp/CHANGELOG.md", "## 1.2.2\n- old\n")
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        with self.assertRaisesRegex(ra.ReleaseError, "has no section for 1.2.3"):
            ra.build_changelog(self.folder, info, "tag message")
        with self.assertRaisesRegex(ra.ReleaseError, "has no section for 1.2.3, or an empty one"):
            self.changelog("## 1.2.3\n\n## 1.2.2\n- old\n", tagged=["1.2.1"])

    def test_tag_message_without_changelog_file(self):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        self.assertEqual(ra.build_changelog(self.folder, info, "- tagged")[0], "- tagged")
        self.assertEqual(ra.build_changelog(self.folder, info, "- tagged", dry_run=True)[0], "- tagged")

    def test_no_changelog_text_stops_a_tag_run(self):
        # FRV-431: CurseForge wants a change log with every file, so the display name is never sent as one
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        with self.assertRaises(ra.ReleaseError) as caught:
            ra.build_changelog(self.folder, info, "")
        error = str(caught.exception)
        self.assertIn("no changelog text for Forever Test Camp 1.2.3", error)
        self.assertIn('git tag -a TestCamp-v1.2.3 -m "<the changes>"', error)
        self.assertIn("a section for 1.2.3 in addons/TestCamp/CHANGELOG.md", error)
        self.assertIn("Nothing was uploaded", error)

    def test_no_changelog_text_only_warns_in_a_dry_run(self):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        (changelog, source), printed = quiet(ra.build_changelog, self.folder, info, "", dry_run=True)
        self.assertEqual(changelog, "Forever Test Camp 1.2.3")
        self.assertIn("dry run only", source)
        self.assertIn("::warning::No changelog text: a real release of Forever Test Camp 1.2.3 would stop here", printed)
        self.assertIn('git tag -a TestCamp-v1.2.3 -m "<the changes>"', printed)

    def test_tag_message_of_annotated_tags_only(self):
        git(self.repo.root, "tag", "-a", "TestCamp-v1.2.3", "-m", "Fixed the alert\n\n- one\n- two")
        git(self.repo.root, "tag", "TestCamp-v1.2.4")
        self.assertEqual(ra.tag_message(self.repo.root, "TestCamp-v1.2.3"), "Fixed the alert\n\n- one\n- two")
        self.assertEqual(ra.tag_message(self.repo.root, "TestCamp-v1.2.4"), "")
        self.assertEqual(ra.tag_message(self.repo.root, "TestCamp-v9.9.9"), "")


class RepositoryChangelogTests(unittest.TestCase):
    """The rule of AGENTS.md (FRV-666): an AddOn on CurseForge has a CHANGELOG.md with a section for its version."""

    def test_every_addon_on_curseforge(self):
        on_curseforge = []
        for addon in sorted(os.listdir(os.path.join(ROOT, "addons"))):
            toc_path = os.path.join(ROOT, "addons", addon, addon + ".toc")
            if not os.path.isfile(toc_path) or not ra.read_toc(toc_path).get("X-Curse-Project-ID"):
                continue
            on_curseforge.append(addon)
            path = os.path.join(ROOT, "addons", addon, "CHANGELOG.md")
            self.assertTrue(os.path.isfile(path), "addons/%s is on CurseForge and has no CHANGELOG.md" % addon)
            with open(path, encoding="utf-8") as handle:
                sections = ra.changelog_sections(handle.read(), "addons/%s/CHANGELOG.md" % addon)
            versions = [section["version"] for section in sections]
            self.assertEqual(versions[:1], [ra.read_toc(toc_path)["Version"]],
                             "addons/%s/CHANGELOG.md: the top section is the .toc's ## Version:" % addon)
            keys = [ra.version_key(version) for version in versions]
            self.assertEqual(keys, sorted(set(keys), reverse=True), "%s: newest first, each version once" % addon)
            for section in sections:
                self.assertTrue(section["body"], "%s %s has no text" % (addon, section["version"]))
        self.assertTrue(on_curseforge)


class ExcludeTests(unittest.TestCase):
    """## X-Release-Exclude (FRV-429): the developer files an AddOn's zip leaves out."""

    def setUp(self):
        self.repo = addon_repo()
        self.repo.write("addons/TestCamp/tools/fm_analyze.py", "print(1)\n")
        self.repo.write("addons/TestCamp/tools/sub/build.py", "print(2)\n")
        self.repo.write("addons/TestCamp/toolset/keep.txt", "kept\n")
        self.repo.write("addons/TestCamp/REFERENCE.md", "# Developer reference\n")
        self.repo.write("addons/TestCamp/Bindings.xml", "<Bindings/>\n")
        self.repo.write("addons/TestCamp/Media/Icon.tga", "tga")
        self.repo.commit()

    def tearDown(self):
        self.repo.close()

    def with_field(self, value, toc=TOC):
        self.repo.write("addons/TestCamp/TestCamp.toc", toc + "## X-Release-Exclude: %s\n" % value)

    def zip_files(self, info):
        _, printed = quiet(ra.build, self.repo.root, info, "- a change")
        with zipfile.ZipFile(os.path.join(self.repo.root, info["zip"])) as archive:
            return archive.namelist(), printed

    def test_no_field_ships_every_tracked_file(self):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        self.assertEqual(info["exclude"], [])
        names, printed = self.zip_files(info)
        for name in ("TestCamp/tools/fm_analyze.py", "TestCamp/REFERENCE.md", "TestCamp/Bindings.xml"):
            self.assertIn(name, names)
        self.assertNotIn("Left out of the zip", printed)

    def test_an_excluded_folder_and_file(self):
        self.with_field("tools, REFERENCE.md")
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        self.assertEqual(info["exclude"], ["tools", "REFERENCE.md"])
        names, printed = self.zip_files(info)
        self.assertEqual([name for name in names if "tools/" in name or "REFERENCE" in name], [])
        # a name that only starts like the folder stays; everything the game reads is there
        for name in ("TestCamp/toolset/keep.txt", "TestCamp/TestCamp.toc", "TestCamp/Core.lua", "TestCamp/ui/Panel.lua",
                     "TestCamp/Bindings.xml", "TestCamp/Media/Icon.tga", "TestCamp/LICENSE", "TestCamp/README.md"):
            self.assertIn(name, names)
        self.assertIn("::notice::Left out of the zip by ## X-Release-Exclude: tools/ (2 files), REFERENCE.md (1 file)",
                      printed)

    def test_path_forms(self):
        self.with_field("tools/ ,, ui\\Panel.lua, tools")
        self.assertEqual(ra.prepare(self.repo.root, "TestCamp-v1.2.3")["exclude"], ["tools", "ui/Panel.lua"])

    def test_a_path_that_does_not_exist_fails(self):
        self.repo.write("addons/TestCamp/untracked.md", "not in Git\n")
        for value, name in (("tools, tool", "'tool'"), ("reference.md", "'reference.md'"), ("untracked.md", "'untracked.md'")):
            self.with_field(value)
            with self.assertRaisesRegex(ra.ReleaseError, "X-Release-Exclude: %s in addons/TestCamp/TestCamp.toc names no "
                                        "folder or file that Git tracks" % name, msg=value):
                ra.prepare(self.repo.root, "TestCamp-v1.2.3")

    def test_a_path_outside_the_folder_fails(self):
        for value in ("../OtherAddOn", "/etc", "tools//sub", "./tools", "."):
            self.with_field(value)
            with self.assertRaisesRegex(ra.ReleaseError, "is no path inside addons/TestCamp/", msg=value):
                ra.prepare(self.repo.root, "TestCamp-v1.2.3")

    def test_what_the_game_loads_cannot_be_left_out(self):
        toc = TOC + "ui\\Panel.lua\n"
        for value, loaded in (("ui", "ui/Panel.lua"), ("Core.lua", "Core.lua"), ("TestCamp.toc", "TestCamp.toc"),
                              ("Bindings.xml", "Bindings.xml")):
            self.with_field(value, toc=toc)
            with self.assertRaisesRegex(ra.ReleaseError, "leaves out %s, which the game loads" % loaded, msg=value):
                ra.prepare(self.repo.root, "TestCamp-v1.2.3")

    def test_the_workflow_steps_carry_the_field(self):
        self.with_field("tools")
        self.repo.commit()
        git(self.repo.root, "tag", "-a", "TestCamp-v1.2.3", "-m", "- the fix")
        env = {"RELEASE_TAG": "TestCamp-v1.2.3", "DRY_RUN": "true"}
        self.assertEqual(quiet(ra.main, ["prepare"], root=self.repo.root, env=env)[0], 0)
        set_released(self.repo.root)
        result, printed = quiet(ra.main, ["build"], root=self.repo.root, env=env)
        self.assertEqual(result, 0)
        self.assertNotIn("TestCamp/tools/", printed)
        self.assertIn("Left out of the zip by ## X-Release-Exclude: tools/ (2 files)", printed)


class CheckTests(unittest.TestCase):
    def setUp(self):
        self.repo = addon_repo()
        self.repo.write("addons/TestCamp/Bom.lua", "﻿local b = 1\n")
        self.repo.commit()
        self.calls = []

    def tearDown(self):
        self.repo.close()

    def fake_run(self, failing=()):
        def run(args, input=None, cwd=None, **kwargs):
            self.calls.append((args, input, cwd))
            failed = (input is not None and input in failing) or (ra.LUA_RUNNER in args and "tests" in failing)
            return subprocess.CompletedProcess(args, 1 if failed else 0, stdout=b"stdin:1: error" if failed else b"")
        return run

    def test_luac_on_every_lua_file_then_the_tests(self):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        failures, _ = quiet(ra.check, self.repo.root, info, run=self.fake_run())
        self.assertEqual(failures, 0)
        luac = [call for call in self.calls if call[0][0] == "luac5.1"]
        self.assertEqual(sorted(call[1] for call in luac), [b"local b = 1\n", b"local x = 1\n", b"local y = 2\n"])
        self.assertTrue(os.path.isfile(ra.LUA_RUNNER))
        self.assertEqual(self.calls[-1][0], [sys.executable, "-B", ra.LUA_RUNNER, os.path.join("tests", "testcamp", "core_test.lua")])
        self.assertEqual(self.calls[-1][2], self.repo.root)

    def test_failures_are_counted(self):
        info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")
        failures, printed = quiet(ra.check, self.repo.root, info, run=self.fake_run(failing=(b"local x = 1\n", "tests")))
        self.assertEqual(failures, 2)
        self.assertIn("::error file=addons/TestCamp/Core.lua::luac5.1 -p: stdin:1: error", printed)

    def test_an_addon_without_tests(self):
        self.repo.write("addons/OtherAddOn/A.lua", "local a\n")
        self.repo.commit()
        info = ra.prepare(self.repo.root, "OtherAddOn-v9.9.9")
        failures, printed = quiet(ra.check, self.repo.root, info, run=self.fake_run())
        self.assertEqual(failures, 0)
        self.assertIn("No Lua tests in tests/otheraddon/", printed)
        self.assertEqual([call[0][0] for call in self.calls], ["luac5.1"])


class CurseForgeTests(unittest.TestCase):
    def setUp(self):
        self.repo = addon_repo()
        self.info = ra.prepare(self.repo.root, "TestCamp-v1.2.3")

    def tearDown(self):
        self.repo.close()

    def test_game_version_of_the_forever_type(self):
        api = FakeApi()
        metadata = ra.curseforge_metadata(self.info, "- the fix", "secret-token", opener=api)
        self.assertEqual(metadata, {"changelog": "- the fix", "changelogType": "markdown",
                                    "displayName": "Forever Test Camp 1.2.3", "gameVersions": [13002],
                                    "releaseType": "release"})
        self.assertEqual(api.requests[0].full_url, "https://wow.curseforge.com/api/game/wow/versions")
        self.assertEqual(api.requests[0].get_header("X-api-token"), "secret-token")

    def test_relations_go_with_the_upload(self):
        info = dict(self.info, relations=[{"slug": "foreverartisan", "type": "requiredDependency"}])
        metadata = ra.curseforge_metadata(info, "x", "", opener=FakeApi())
        self.assertEqual(metadata["relations"], {"projects": [{"slug": "foreverartisan", "type": "requiredDependency"}]})
        self.assertNotIn("relations", ra.curseforge_metadata(self.info, "x", "", opener=FakeApi()), "none declared: no key")

    def test_no_forever_game_version_fails(self):
        api = FakeApi(versions=[{"id": 9001, "gameVersionTypeID": 67408, "name": "1.60.1"},
                                {"id": 13001, "gameVersionTypeID": 88568, "name": "1.60.0"}])
        with self.assertRaisesRegex(ra.ReleaseError, r"no WoW: Forever game version 1\.60\.1.*has: 1\.60\.0"):
            ra.curseforge_metadata(self.info, "x", "secret-token", opener=api)

    def test_without_token_no_request(self):
        api = FakeApi()
        self.assertEqual(ra.curseforge_metadata(self.info, "x", "", opener=api)["gameVersions"], [])
        self.assertEqual(api.requests, [])

    def test_upload(self):
        api = FakeApi()
        file_id = ra.curseforge_upload(self.info, {"gameVersions": [13002]}, b"PK zip", "secret-token", opener=api)
        self.assertEqual(file_id, 4242)
        request = api.requests[0]
        self.assertEqual(request.full_url, "https://wow.curseforge.com/api/projects/123456/upload-file")
        self.assertEqual(request.get_method(), "POST")
        boundary = request.get_header("Content-type").split("boundary=")[1]
        body = request.data
        self.assertIn(b'name="metadata"\r\n\r\n{"gameVersions": [13002]}\r\n', body)
        self.assertIn(b'name="file"; filename="TestCamp-1.2.3.zip"\r\nContent-Type: application/zip\r\n\r\nPK zip\r\n', body)
        self.assertTrue(body.startswith(("--" + boundary).encode()))
        self.assertTrue(body.endswith(("--" + boundary + "--\r\n").encode()))

    def test_upload_errors(self):
        for status, error, refused in ((404, "has no project 123456", True), (403, "refused the token", True),
                                       (500, r"HTTP 500\): boom", False), (302, r"HTTP 302\): boom", True)):
            api = FakeApi(upload=(status, "boom"))
            with self.assertRaisesRegex(ra.ReleaseError, error) as caught:
                ra.curseforge_upload(self.info, {"gameVersions": [1]}, b"zip", "secret-token", opener=api)
            self.assertEqual(isinstance(caught.exception, ra.NotUploaded), refused, "%d: whether it may be sent again" % status)

    def test_a_broken_connection(self):
        for error, never_sent in ((urllib.error.URLError(ConnectionRefusedError()), True), (urllib.error.URLError(TimeoutError()), False),
                                  (TimeoutError("timed out"), False), (ConnectionResetError(), False)):
            def opener(request, timeout=None):
                raise error
            with self.assertRaises(ra.ReleaseError) as caught:
                ra.curseforge_upload(self.info, {"gameVersions": [1]}, b"zip", "secret-token", opener=opener)
            self.assertEqual(isinstance(caught.exception, ra.NotUploaded), never_sent, repr(error))

    def test_an_answer_without_a_file_id_is_no_upload(self):
        for body in ("<html>Sign in</html>", "{}", '{"id": "4242"}', '{"id": true}', "[]"):
            api = FakeApi(upload=(200, body))
            with self.assertRaisesRegex(ra.ReleaseError, "without a file ID", msg=body):
                ra.curseforge_upload(self.info, {"gameVersions": [1]}, b"zip", "secret-token", opener=api)

    def test_the_upload_follows_no_redirect(self):
        handler = ra._NoRedirect()
        self.assertIsNone(handler.redirect_request(None, None, 302, "Found", {}, "https://example.invalid/"))


class MainTests(unittest.TestCase):
    def setUp(self):
        self.repo = addon_repo()
        git(self.repo.root, "tag", "-a", "TestCamp-v1.2.3", "-m", "- the fix")
        self.outputs = os.path.join(self.repo.root, "outputs.txt")

    def tearDown(self):
        self.repo.close()

    def run_main(self, command, api, **env):
        values = {"RELEASE_TAG": "TestCamp-v1.2.3", "DRY_RUN": "false", "GITHUB_OUTPUT": self.outputs}
        values.update(env)
        outcome = quiet(ra.main, [command], root=self.repo.root, env=values, opener=api)
        if command == "prepare" and outcome[0] == 0:
            set_released(self.repo.root)
        return outcome

    def test_tag_run_end_to_end(self):
        api = FakeApi()
        for command in ("prepare", "build"):
            self.assertEqual(self.run_main(command, api)[0], 0, command)
        with open(self.outputs, encoding="utf-8") as handle:
            outputs = handle.read()
        self.assertIn("zip=dist/TestCamp-1.2.3.zip\n", outputs)
        self.assertIn("display_name=Forever Test Camp 1.2.3\n", outputs)
        self.assertIn("prerelease=false\n", outputs)
        result, printed = self.run_main("cf-metadata", api, CURSEFORGE_API_TOKEN="secret-token")
        self.assertEqual(result, 0)
        self.assertNotIn("secret-token", printed)
        # the upload itself, with its record on GitHub: test_release_due.py

    def test_build_needs_what_is_released(self):
        self.run_main("prepare", FakeApi())
        info = ra.load_info(self.repo.root)
        del info["released"]
        ra.save_info(self.repo.root, info)
        result, printed = self.run_main("build", FakeApi())
        self.assertEqual(result, 1)
        self.assertIn("run release_due.py state before build", printed)

    def test_missing_token_fails_before_any_request(self):
        api = FakeApi()
        self.run_main("prepare", api)
        self.run_main("build", api)
        result, printed = self.run_main("cf-metadata", api)
        self.assertEqual(result, 1)
        self.assertIn("CURSEFORGE_API_TOKEN is missing", printed)
        self.assertEqual(api.requests, [])

    def test_dry_run_uploads_nothing(self):
        api = FakeApi()
        for command in ("prepare", "build"):
            self.run_main(command, api, DRY_RUN="true")
        result, printed = self.run_main("cf-metadata", api, DRY_RUN="true")
        self.assertEqual(result, 0)
        self.assertIn("dry run skips the game version lookup", printed)
        self.assertEqual(self.run_main("cf-upload", api, DRY_RUN="true", CURSEFORGE_API_TOKEN="secret-token")[0], 1)
        self.assertEqual(api.requests, [])

    def test_a_dry_run_of_a_beta(self):
        self.repo.write("addons/TestCamp/CHANGELOG.md", "## 1.2.3\n- the fix\n")
        env = {"DRY_RUN": "true", "RELEASE_TAG": "TestCamp-v1.2.3-beta"}
        for command in ("prepare", "build", "cf-metadata"):
            result, printed = self.run_main(command, FakeApi(), **env)
            self.assertEqual(result, 0, command)
        self.assertIn("CurseForge project 123456 gets TestCamp-1.2.3.zip with this metadata", printed)
        self.assertIn('"displayName": "Forever Test Camp 1.2.3-beta"', printed)
        self.assertIn('"releaseType": "beta"', printed)
        self.assertTrue(os.path.exists(os.path.join(self.repo.root, "dist", "TestCamp-1.2.3.zip")))
        with open(os.path.join(self.repo.root, "dist", "release-notes.md"), encoding="utf-8") as handle:
            self.assertIn("folder of `TestCamp-1.2.3.zip`", handle.read())

    def test_without_project_id_nothing_goes_to_curseforge(self):
        self.repo.write("addons/TestCamp/TestCamp.toc", TOC.replace("## X-Curse-Project-ID: 123456\n", ""))
        api = FakeApi()
        result, printed = self.run_main("prepare", api)
        self.assertEqual(result, 0)
        self.assertIn("::notice::addons/TestCamp/TestCamp.toc has no ## X-Curse-Project-ID: it is released on GitHub only", printed)
        self.run_main("build", api)
        self.assertEqual(self.run_main("cf-metadata", api)[0], 0)
        self.assertEqual(self.run_main("cf-upload", api)[0], 0)
        self.assertEqual(api.requests, [])

    def test_a_failed_check_stops_the_run(self):
        self.repo.write("addons/TestCamp/Core.lua", "local = \n")
        self.repo.commit()
        api = FakeApi()
        self.run_main("prepare", api)
        if shutil.which("luac5.1") and shutil.which("lua5.1"):
            result, printed = self.run_main("check", api)
            self.assertEqual(result, 1)
            self.assertIn("::error file=addons/TestCamp/Core.lua::luac5.1 -p:", printed)
            self.assertRegex(printed, r"::error::\d check\(s\) failed: nothing is uploaded")

    def test_a_tag_run_without_changelog_text_builds_nothing(self):
        git(self.repo.root, "tag", "-d", "TestCamp-v1.2.3")
        git(self.repo.root, "tag", "TestCamp-v1.2.3")  # a lightweight tag: no message
        api = FakeApi()
        self.assertEqual(self.run_main("prepare", api)[0], 0)
        result, printed = self.run_main("build", api)
        self.assertEqual(result, 1)
        self.assertIn("::error::no changelog text for Forever Test Camp 1.2.3", printed)
        # the step fails before the zip exists, so the GitHub release and the CurseForge upload after it have nothing
        self.assertFalse(os.path.exists(os.path.join(self.repo.root, "dist", "TestCamp-1.2.3.zip")))
        self.assertFalse(os.path.exists(os.path.join(self.repo.root, "dist", "changelog.md")))
        self.assertEqual(api.requests, [])

    def test_a_tag_run_with_a_changelog_section_and_no_tag_message(self):
        git(self.repo.root, "tag", "-d", "TestCamp-v1.2.3")
        git(self.repo.root, "tag", "TestCamp-v1.2.3")
        self.repo.write("addons/TestCamp/CHANGELOG.md", "# Changelog\n\n## 1.2.3\n- from the file\n")
        self.repo.commit()
        api = FakeApi()
        self.run_main("prepare", api)
        result, printed = self.run_main("build", api)
        self.assertEqual(result, 0)
        self.assertIn("Changelog from addons/TestCamp/CHANGELOG.md, 1.2.3 (no release before it):\n- from the file", printed)

    def test_a_dry_run_without_changelog_text_warns_and_builds(self):
        git(self.repo.root, "tag", "-d", "TestCamp-v1.2.3")  # a dry run before the tag is pushed
        api = FakeApi()
        self.run_main("prepare", api, DRY_RUN="true")
        result, printed = self.run_main("build", api, DRY_RUN="true")
        self.assertEqual(result, 0)
        self.assertIn("::warning::No changelog text: a real release of Forever Test Camp 1.2.3 would stop here", printed)
        self.assertTrue(os.path.exists(os.path.join(self.repo.root, "dist", "TestCamp-1.2.3.zip")))
        self.assertEqual(self.run_main("cf-metadata", api, DRY_RUN="true")[0], 0)

    def test_a_wrong_tag_stops_at_prepare(self):
        result, printed = self.run_main("prepare", FakeApi(), RELEASE_TAG="TestCamp-v1.2.2")
        self.assertEqual(result, 1)
        self.assertFalse(os.path.exists(os.path.join(self.repo.root, "dist", "release.json")))


class WorkflowTests(unittest.TestCase):
    def test_nothing_is_uploaded_before_the_checks(self):
        with open(WORKFLOW, encoding="utf-8") as handle:
            workflow = handle.read()
        order = [workflow.index(step) for step in (
            "release_addon.py prepare", "release_due.py state", "release_addon.py check", "release_addon.py build",
            "release_addon.py cf-metadata", "gh release create", "release_addon.py cf-upload")]
        self.assertEqual(order, sorted(order))
        self.assertIn("tags: ['*-v*']", workflow)


class FetchStepTests(unittest.TestCase):
    """The workflow's own fetch step, run the way the runner does (bash -e) in a clone like its checkout (FRV-669)."""

    def setUp(self):
        self.repo = addon_repo()
        self.clone = tempfile.mkdtemp(prefix="release-clone-")
        git(self.clone, "init", "-q")
        git(self.clone, "remote", "add", "origin", "file://" + self.repo.root)
        with open(WORKFLOW, encoding="utf-8") as handle:
            lines = handle.read().splitlines()
        start = lines.index("        run: |", lines.index("      - name: Fetch the tag"))
        script = []
        for line in lines[start + 1:]:
            if line and not line.startswith(" " * 10):
                break
            script.append(line[10:])
        self.script = os.path.join(self.clone, "step.sh")
        with open(self.script, "w", encoding="utf-8") as handle:
            handle.write("\n".join(script) + "\n")

    def tearDown(self):
        self.repo.close()
        shutil.rmtree(self.clone, ignore_errors=True)

    def step(self, dry_run):
        git(self.clone, "fetch", "-q", "--no-tags", "--depth=1", "origin", "HEAD")
        return self.run_script(dry_run)

    def run_script(self, dry_run):
        env = dict(os.environ, RELEASE_TAG="TestCamp-v1.2.3", DRY_RUN=dry_run, GITHUB_REF_NAME="master")
        result = subprocess.run(["bash", "-e", self.script], cwd=self.clone, env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        return result.returncode, git(self.clone, "tag").split()

    def test_a_dry_run_without_any_tag(self):
        git(self.repo.root, "tag", "OtherAddOn-v9.9.9")
        self.assertEqual(self.step("true"), (0, []))

    def test_the_tag_with_its_message(self):
        git(self.repo.root, "tag", "OtherAddOn-v9.9.9")
        self.assertNotEqual(self.step("false")[0], 0, "a tag run needs its tag")
        git(self.repo.root, "tag", "-a", "TestCamp-v1.2.3", "-m", "x")
        self.assertEqual(self.run_script("false"), (0, ["TestCamp-v1.2.3"]))
        self.assertEqual(ra.tag_message(self.clone, "TestCamp-v1.2.3"), "x")


class RepositoryLicenseTests(unittest.TestCase):
    """The license every first-party package carries (FRV-211): this repository's own files, not a throwaway repo."""

    def addons(self):
        folder = os.path.join(ROOT, "addons")
        return sorted(name for name in os.listdir(folder)
                      if os.path.isfile(os.path.join(folder, name, name + ".toc")))

    def test_every_first_party_toc_is_all_rights_reserved(self):
        self.assertTrue(self.addons())
        for addon in self.addons():
            with open(os.path.join(ROOT, "addons", addon, addon + ".toc"), encoding="utf-8-sig") as handle:
                licenses = [line.strip() for line in handle if line.startswith("## X-License:")]
            self.assertEqual(licenses, ["## X-License: All Rights Reserved"], addon)

    def test_an_addon_license_file_is_the_repository_one(self):
        with open(os.path.join(ROOT, "LICENSE"), encoding="utf-8") as handle:
            root_license = handle.read()
        self.assertIn("All rights reserved.", root_license)
        for addon in self.addons():
            path = os.path.join(ROOT, "addons", addon, "LICENSE")
            if os.path.isfile(path):
                with open(path, encoding="utf-8") as handle:
                    self.assertEqual(handle.read(), root_license, addon)


if __name__ == "__main__":
    unittest.main(verbosity=1, argv=[sys.argv[0]])
