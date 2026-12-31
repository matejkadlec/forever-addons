#!/usr/bin/env python3
"""What goes out by itself (.github/scripts/release_due.py, the "Due releases" workflow, FRV-1086): each rule for a
Beta and for a Release, the hold, the button's types, and whole release jobs against a GitHub and a CurseForge kept in
memory, with a run that fails before, during and after the upload: every version reaches CurseForge once. Standard
library and git only; run from the repository root (tests/run.sh).
"""
import base64
import contextlib
import datetime
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOWS = os.path.join(ROOT, ".github", "workflows")
sys.path.insert(0, os.path.join(ROOT, ".github", "scripts"))
import release_addon as ra  # noqa: E402
import release_due as due  # noqa: E402

HEAD = "a" * 40
NOW = datetime.datetime(2027, 1, 20, 4, 23, tzinfo=datetime.timezone.utc)


def ago(days, hours=0):
    return (NOW - datetime.timedelta(days=days, hours=hours)).strftime("%Y-%m-%dT%H:%M:%SZ")


def quiet(function, *args, **kwargs):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        result = function(*args, **kwargs)
    return result, out.getvalue()


class Response:
    def __init__(self, status, answer):
        self.status, self.answer = status, answer

    def read(self):
        return json.dumps(self.answer).encode("utf-8")

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class World:
    """GitHub and CurseForge in memory, answering the scripts' real requests, and a repository folder for master."""

    def __init__(self):
        self.root = tempfile.mkdtemp(prefix="due-test-")
        self.write("LICENSE", "All Rights Reserved\n")
        self.releases, self.tags, self.runs = [], {}, {HEAD: [self.run()]}
        self.files = {}        # CurseForge: file ID -> {"name", "type", "display"}
        self.approved = set()  # the IDs its public list shows
        self.uploads, self.updates = [], []
        self.upload_answer = self.update_answer = None  # a status, or an exception after the file arrived
        self.public_down = False
        self.broken_patches = 0
        # GitHub refuses the workflow's token a tag on an older commit once a workflow file has changed since
        self.may_tag = {HEAD}
        self.lose_tag_answer = False
        self.github = ra.GitHub("owner/repo", "gh-token", opener=self.open_github, sleep=lambda seconds: None)

    def close(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def write(self, path, text):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as handle:
            handle.write(text)

    def addon(self, version, changelog, name="Camp", project="123456"):
        self.write("addons/%s/%s.toc" % (name, name), "## Interface: 16001\n## Title: Test %s\n## Version: %s\n%sCore.lua\n" % (
            name, version, "## X-Curse-Project-ID: %s\n" % project if project else ""))
        self.write("addons/%s/Core.lua" % name, "local x = 1\n")
        self.write("addons/%s/CHANGELOG.md" % name, changelog)

    @staticmethod
    def run(conclusion="success", status="completed", event="push", branch="master", at="2027-01-19T10:00:00Z"):
        return {"conclusion": conclusion, "status": status, "event": event, "head_branch": branch, "created_at": at}

    def out(self, version, when, sha=None, state="uploaded", file_id=None, name="Camp"):
        """A version an earlier run sent, in the given state."""
        tag = "%s-v%s" % (name, version)
        file_id = file_id or 1000 + len(self.files)
        detail = "%d %s" % (file_id, when) if state == "uploaded" else when if state == "started" else ""
        if state == "uploaded":
            self.files[file_id] = {"name": ra.zip_names(name, version)[0], "type": "beta" if "beta" in version else "release"}
        self.tags[tag] = sha or ("%x" % (len(self.tags) + 1)) * 40
        self.runs.setdefault(self.tags[tag][:40], [self.run()])
        self.tags[tag] = self.tags[tag][:40]
        if version.endswith("-beta"):  # its run made the tag of the Release too
            self.tags.setdefault(tag[:-len("-beta")], self.tags[tag])
        self.releases.append({"id": len(self.releases) + 1, "tag_name": tag, "draft": False, "published_at": when,
                              "assets": [], "body": ra.with_mark("- x", state, detail)})

    # GitHub
    def open_github(self, request, timeout=None):
        path = request.full_url[len("https://api.github.com/repos/owner/repo/"):]
        if request.get_method() == "PATCH":
            if self.broken_patches:
                self.broken_patches -= 1
                raise urllib.error.HTTPError(request.full_url, 403, "no", {}, io.BytesIO(b""))
            release = next(r for r in self.releases if r["id"] == int(path.split("/")[1]))
            release.update(json.loads(request.data.decode("utf-8")))
            return Response(200, release)
        if request.get_method() == "POST":
            assert path == "git/refs", path
            data = json.loads(request.data.decode("utf-8"))
            tag = data["ref"][len("refs/tags/"):]
            if tag in self.tags or data["sha"] not in self.may_tag:
                raise urllib.error.HTTPError(request.full_url, 422 if tag in self.tags else 403, "no", {}, io.BytesIO(b""))
            self.tags[tag] = data["sha"]
            if self.lose_tag_answer:
                self.lose_tag_answer = False
                raise TimeoutError("timed out")
            return Response(201, {})
        answer = self.get(path)
        if answer is None:
            raise urllib.error.HTTPError(request.full_url, 404, "not found", {}, io.BytesIO(b""))
        return Response(200, json.loads(json.dumps(answer)))

    def get(self, path):
        if path.startswith("releases?"):
            page = int(re.search(r"&page=(\d+)", path).group(1))
            return self.releases[(page - 1) * 100:page * 100]
        if path.startswith("releases/tags/"):
            return next((r for r in self.releases if r["tag_name"] == path[len("releases/tags/"):]), None)
        if path.startswith("git/ref/tags/"):
            sha = self.tags.get(path[len("git/ref/tags/"):])
            # annotated, as his own tags may be: the ref names the tag object first
            return sha and {"object": {"type": "tag", "sha": "tag-" + sha}}
        if path.startswith("git/tags/tag-"):
            return {"object": {"type": "commit", "sha": path[len("git/tags/tag-"):]}}
        if path.startswith("contents/"):
            with open(os.path.join(self.root, path[len("contents/"):].split("?")[0]), "rb") as handle:
                return {"content": base64.encodebytes(handle.read()).decode("ascii")}
        if path.startswith("actions/workflows/tests.yml/runs?head_sha="):
            return {"workflow_runs": self.runs.get(path.split("head_sha=")[1].split("&")[0], [])}
        raise AssertionError(path)

    # CurseForge
    def open_curseforge(self, request, timeout=None):
        if request.full_url.endswith("/game/wow/versions"):
            return Response(200, [{"id": 13002, "gameVersionTypeID": 88568, "name": "1.60.1"}])
        metadata = json.loads(request.data.split(b'name="metadata"\r\n\r\n')[1].split(b"\r\n--")[0])
        update = request.full_url.endswith("/update-file")
        answer = self.update_answer if update else self.upload_answer
        if isinstance(answer, int):
            raise urllib.error.HTTPError(request.full_url, answer, "no", {}, io.BytesIO(b"no"))
        if update:
            file_id = metadata["fileID"]
            self.updates.append(metadata)
            self.files[file_id].update(type=metadata["releaseType"])
        else:
            file_id = 5000 + len(self.uploads)
            name = re.search(rb'filename="([^"]+)"', request.data).group(1).decode("ascii")
            self.uploads.append((name, metadata["releaseType"], metadata["changelog"]))
            self.files[file_id] = {"name": name, "type": metadata["releaseType"]}
        if answer is not None:
            raise answer
        return Response(200, {"id": file_id})

    def open_public(self, request, timeout=None):
        if self.public_down:
            raise urllib.error.HTTPError(request.full_url, 503, "down", {}, io.BytesIO(b""))
        kinds = {"release": 1, "beta": 2, "alpha": 3}
        return Response(200, {"data": [{"id": file_id, "fileName": entry["name"], "releaseType": kinds[entry["type"]]}
                                       for file_id, entry in self.files.items() if file_id in self.approved]})

    # Whole runs, as the workflows do them
    def plan(self, now=NOW, **env):
        path = os.path.join(self.root, "outputs")
        if os.path.exists(path):
            os.remove(path)
        env = dict({"GITHUB_SHA": HEAD, "GITHUB_REF": due.MASTER, "GITHUB_OUTPUT": path}, **env)
        code, printed = quiet(due.main, ["plan"], root=self.root, env=env, github=self.github, now=now)
        if code:
            return printed
        with open(path, encoding="utf-8") as handle:
            values = dict(line.rstrip("\n").split("=", 1) for line in handle)
        self.rows = json.loads(values["rows"])
        return json.loads(values["items"])

    def results(self, name="Camp"):
        row = next(row for row in self.rows if row["addon"] == name)
        return {part["kind"]: (part["status"], part["why"]) for part in row["results"]}

    def job(self, item, now=NOW, automatic=True, break_before=None, **env):
        """The steps of release.yml for one tag; return (exit code, what was printed)."""
        env = dict({"RELEASE_TAG": item["tag"], "DRY_RUN": "false", "AUTOMATIC": "true" if automatic else "false",
                    "CODE_SHA": item["sha"], "GITHUB_SHA": HEAD, "CURSEFORGE_API_TOKEN": "cf-token",
                    "GITHUB_OUTPUT": os.path.join(self.root, "job-outputs")}, **env)
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True)
        subprocess.run(["git", "add", "addons"], cwd=self.root, check=True)
        printed = ""

        def step(command, script=ra):
            nonlocal printed
            if command == break_before:
                return 1
            options = {"root": self.root, "env": env, "github": self.github}
            if script is due:
                options.update(code_root=self.root, now=now)
            else:
                options.update(opener=self.open_curseforge, public_opener=self.open_public)
            code, text = quiet(script.main, [command], **options)
            printed += text
            return code

        open(env["GITHUB_OUTPUT"], "w").close()
        if step("prepare") or step("state", due):
            return 1, printed
        with open(env["GITHUB_OUTPUT"], encoding="utf-8") as handle:
            if "go=true\n" not in handle.read():
                return 0, printed
        if step("build") or step("cf-metadata"):
            return 1, printed
        if step("tags"):
            return 1, printed
        release = self.github.release(item["tag"])
        if release is None:  # gh release create --verify-tag
            assert item["tag"] in self.tags, item["tag"]
            with open(os.path.join(self.root, "dist", "release-notes.md"), encoding="utf-8") as handle:
                self.releases.append({"id": len(self.releases) + 1, "tag_name": item["tag"], "draft": False,
                                      "published_at": now.strftime("%Y-%m-%dT%H:%M:%SZ"), "body": handle.read(),
                                      "assets": [{"name": os.path.basename(ra.load_info(self.root)["zip"])}]})
        elif step("mark"):
            return 1, printed
        return step("cf-upload"), printed

    def state_of(self, tag):
        release = self.github.release(tag)
        return ra.release_state(release)[0] if release else None

    def report(self, now=NOW, **env):
        env = dict({"ROWS": json.dumps(self.rows)}, **env)
        return quiet(due.main, ["report"], root=self.root, env=env, github=self.github, public_opener=self.open_public, now=now)


CHANGELOG = "## 1.2.0\n\n- a fix\n\n## 1.1.0\n\n- before\n"


class Case(unittest.TestCase):
    def setUp(self):
        self.world = World()
        self.addCleanup(self.world.close)
        real = ra.utc_now
        ra.utc_now = lambda: NOW.strftime("%Y-%m-%dT%H:%M:%SZ")
        self.addCleanup(setattr, ra, "utc_now", real)

    def tags(self, **env):
        items = self.world.plan(**env)
        self.assertIsInstance(items, list, items)
        return [item["tag"] for item in items]


class TakingPartTests(Case):
    def test_an_addon_without_a_project(self):
        self.world.addon("1.2.0", CHANGELOG, project="")
        self.assertEqual(self.tags(), [])
        self.assertIn("not on CurseForge", self.world.results()[""][1])

    def test_the_first_release_never_goes_out_by_itself(self):
        self.world.addon("1.2.0", CHANGELOG)
        for mode in (due.WHAT_IS_DUE, due.BETA_NOW, due.RELEASE_NOW):
            self.assertEqual(self.tags(MODE=mode), [], mode)
            self.assertIn("never released", self.world.results()[""][1])
        # neither when his own first try failed half way, nor an alpha alone
        self.world.out("1.2.0", ago(1), state="pending")
        self.world.out("1.1.0-alpha", ago(9))
        self.assertEqual(self.tags(), [])
        self.assertIn("run it again", self.world.results()[""][1])

    def test_after_a_first_beta_by_hand_the_first_release_is_still_his(self):
        self.world.addon("1.2.0", CHANGELOG)
        self.world.out("1.1.0-beta", ago(9))
        self.assertEqual(self.tags(), ["Camp-v1.2.0-beta"])
        self.assertIn("the first one is the maintainer's step", self.world.results()["Release"][1])
        self.assertEqual(self.tags(MODE=due.RELEASE_NOW), [])

    def test_a_version_released_by_hand_counts(self):
        self.world.addon("1.2.0", CHANGELOG.replace("## 1.1.0", "## 1.1.0 (released 2026-12-16)"))
        self.assertEqual(self.tags(), ["Camp-v1.2.0-beta"])

    def test_hold(self):
        self.world.addon("1.2.0", CHANGELOG)
        self.world.addon("1.2.0", CHANGELOG, name="Mail")
        for name in ("Camp", "Mail"):
            self.world.out("1.1.0", ago(9), name=name)
        self.assertEqual(self.tags(RELEASE_HOLD="camp"), ["Mail-v1.2.0-beta"])
        self.assertEqual(self.world.results("Camp")[""][0], due.ON_HOLD)
        self.assertIn("On hold (repository variable `RELEASE_HOLD`): Camp", self.world.report(SHOW_ONLY="true", RELEASE_HOLD="Camp")[1])
        self.assertEqual(self.tags(RELEASE_HOLD="Camp, Mail"), [])
        self.assertEqual(self.tags(RELEASE_HOLD="all", MODE=due.RELEASE_NOW), [], "the button too")
        self.assertIn("names 'Cmap', which is no AddOn", self.world.plan(RELEASE_HOLD="Cmap"), "a typo holds everything")

    def test_one_broken_addon_does_not_stop_the_others(self):
        self.world.addon("1.2.0", "## Next\n- x\n")
        self.world.addon("1.2.0", CHANGELOG, name="Mail")
        for name in ("Camp", "Mail"):
            self.world.out("1.1.0", ago(9), name=name)
        self.assertEqual(self.tags(), ["Mail-v1.2.0-beta"])
        self.assertEqual(self.world.results("Camp")[""][0], due.FAILED)
        self.assertEqual(self.world.report()[0], 1, "the run is red")


class BetaTests(Case):
    def setUp(self):
        super().setUp()
        self.world.addon("1.2.0", CHANGELOG)
        self.world.out("1.1.0", ago(1))

    def test_what_is_new_on_master(self):
        self.assertEqual(self.world.plan(), [{"tag": "Camp-v1.2.0-beta", "sha": HEAD}])
        self.assertEqual(self.tags(MODE=due.BETA_NOW), ["Camp-v1.2.0-beta"])

    def test_nothing_newer_than_a_beta_or_a_release(self):
        self.world.out("1.2.0-beta", ago(1))
        self.assertEqual(self.tags(), [])
        self.assertIn("nothing newer than 1.2.0-beta", self.world.results()["Beta"][1])

    def test_internal_changes_wait_for_the_next_news(self):
        text = "## 1.1.2\n\n- Internal: tidied\n  over two lines\n\n### Notes\n- **Internal:** more\n\n## 1.1.1\n- internal: x\n\n## 1.1.0\n- before\n"
        self.world.addon("1.1.2", text)
        self.assertEqual(self.tags(), [])
        self.assertIn("only Internal:", self.world.results()["Beta"][1])
        self.assertEqual(self.tags(MODE=due.RELEASE_NOW), [])
        # they go out with the next version that brings something, and the changelog has them all
        self.world.addon("1.1.3", "## 1.1.3\n- a fix\n\n" + text)
        item = self.world.plan()[0]
        self.assertEqual(item["tag"], "Camp-v1.1.3-beta")
        self.assertEqual(self.world.job(item)[0], 0)
        name, kind, changelog = self.world.uploads[0]
        self.assertEqual((name, kind), ("Camp-1.1.3.zip", "beta"))
        self.assertTrue(changelog.startswith("## 1.1.3\n\n- a fix\n\n## 1.1.2\n\n- Internal: tidied"))
        self.assertNotIn("before", changelog)

    def test_a_section_with_news_beside_internal_lines(self):
        self.assertTrue(due.has_news("- Internal: a\n- a fix"))
        self.assertTrue(due.has_news("First release"))
        self.assertFalse(due.has_news("- Internal: a\n  - detail\n\n"))

    def test_tests_must_be_green_on_the_very_commit(self):
        run = self.world.run
        cases = (
            ([], "has not run"), ([run(event="pull_request", branch="frv-1")], "has not run"),
            ([run(status="in_progress", conclusion=None)], "still running"), ([run("failure")], "not green"),
            ([run("success", at="2027-01-19T10:00:00Z"), run("failure", at="2027-01-19T11:00:00Z")], "not green"),
            # a run that was stopped says what to do, and nothing goes out either (FRV-1184)
            ([run("cancelled")], "Tests was cancelled on its commit: run it again"),
            ([run("timed_out")], "Tests ran out of time on its commit: run it again"),
            ([run("success", at="2027-01-19T10:00:00Z"), run("cancelled", at="2027-01-19T11:00:00Z")], "run it again"),
        )
        for runs, why in cases:
            self.world.runs[HEAD] = runs
            self.world.runs["b" * 40] = [run()]
            for mode in (due.WHAT_IS_DUE, due.RELEASE_NOW):
                self.assertEqual(self.tags(MODE=mode), [], why)
                self.assertIn(why, self.world.results()["Beta" if mode == due.WHAT_IS_DUE else "Release"][1])

    def test_the_changelog_of_a_second_beta_starts_at_the_last_release(self):
        self.world.out("1.2.0-beta", ago(1))
        self.world.addon("1.3.0", "## 1.3.0\n- new\n\n" + CHANGELOG)
        self.assertEqual(self.world.job(self.world.plan()[0])[0], 0)
        self.assertEqual(self.world.uploads[0][2], "## 1.3.0\n\n- new\n\n## 1.2.0\n\n- a fix")


class ReleaseTests(Case):
    def setUp(self):
        super().setUp()
        self.text = "## 1.1.0\n- before\n"
        self.world.out("1.1.0", ago(30))

    def betas(self, *versions, **replaces):
        """Betas (version, days ago), oldest first, with master at the last one."""
        for version, days in versions:
            mark = " (replaces %s)" % replaces["r" + version.replace(".", "_")] if "r" + version.replace(".", "_") in replaces else ""
            self.text = "## %s%s\n- change %s\n\n%s" % (version, mark, version, self.text)
            self.world.out(version + "-beta", ago(days))
        self.world.addon(versions[-1][0], self.text)

    def test_a_beta_of_three_days(self):
        self.betas(("1.2.0", 2))
        self.assertEqual(self.tags(), [])
        self.assertIn("1.2.0-beta is a Beta since 2027-01-18, 3 days are needed", self.world.results()["Release"][1])
        self.world.releases.pop()
        del self.world.tags["Camp-v1.2.0"]
        self.world.out("1.2.0-beta", ago(3, -1), sha="b" * 40)  # the daily run was an hour late then
        self.assertEqual(self.world.plan(), [{"tag": "Camp-v1.2.0", "sha": "b" * 40}], "the Beta's own commit")

    def test_a_beta_of_a_late_run_is_due_at_a_punctual_run_three_days_later(self):
        self.betas(("1.2.0", 9))
        self.world.releases.pop()
        self.world.out("1.2.0-beta", ago(3, -9))
        self.assertEqual(self.tags(), ["Camp-v1.2.0"])

    def test_no_beta_is_due_two_days_later(self):
        self.betas(("1.2.0", 9))
        self.world.releases.pop()
        self.world.out("1.2.0-beta", ago(2, -9))
        self.assertEqual(self.tags(), [], "a late run, then a punctual one")
        self.world.releases.pop()
        self.world.out("1.2.0-beta", ago(2))
        self.assertEqual(self.world.plan(now=NOW + datetime.timedelta(hours=9)), [], "a punctual run, then a late one")

    def test_a_release_of_a_late_run_holds_the_next_one_for_three_days_only(self):
        self.betas(("1.2.0", 6), ("1.2.1", 4))
        self.world.out("1.2.0", ago(3, -9))
        self.assertEqual(self.tags(), ["Camp-v1.2.1"])

    def test_the_newest_of_several(self):
        self.betas(("1.2.0", 6), ("1.2.1", 5), ("1.2.2", 4), ("1.2.3", 2), ("1.2.4", 1))
        self.assertEqual(self.tags(), ["Camp-v1.2.2"])

    def test_three_days_between_releases(self):
        self.betas(("1.2.0", 6), ("1.2.1", 4))
        self.world.out("1.2.0", ago(2))
        self.assertEqual(self.tags(), [])
        self.assertIn("the last Release 1.2.0 is from 2027-01-18", self.world.results()["Release"][1])
        self.assertEqual([item["tag"] for item in self.world.plan(now=NOW + datetime.timedelta(days=1))], ["Camp-v1.2.1"])

    def test_a_replaced_version_never_becomes_a_release(self):
        self.betas(("1.2.0", 9), ("1.2.1", 8), ("1.2.2", 7), ("1.2.3", 1), r1_2_3="1.2.1")
        self.assertEqual(self.tags(), ["Camp-v1.2.0"], "1.2.1 and 1.2.2 are taken back, the one before is not")
        self.world.out("1.2.0", ago(8))
        self.assertEqual(self.tags(), [])
        self.assertIn("1.2.3-beta is a Beta since", self.world.results()["Release"][1])

    def test_replaced_before_its_fix_is_out(self):
        self.betas(("1.2.0", 9))
        self.world.addon("1.2.1", "## 1.2.1 (replaces 1.2.0)\n- fix\n\n" + self.text)
        self.assertEqual(self.tags(), ["Camp-v1.2.1-beta"])
        self.assertIn("1.2.0-beta is replaced by 1.2.1", self.world.results()["Release"][1])

    def test_replaced_after_the_plan(self):
        # an old run started again: the changelog on master now says that the version is bad
        self.betas(("1.2.0", 9))
        item = self.world.plan()[0]
        self.world.addon("1.2.0", self.text)
        real, self.world.github.text = self.world.github.text, lambda path, ref: "## 1.2.1 (replaces 1.2.0)\n- fix\n" + self.text
        code, printed = self.world.job(item)
        self.world.github.text = real
        self.assertEqual((code, self.world.uploads, self.world.updates), (0, [], []))
        self.assertIn("replaced by 1.2.1", printed)

    def test_a_release_and_the_next_beta_in_one_run(self):
        self.betas(("1.2.0", 4))
        self.world.addon("1.3.0", "## 1.3.0\n- new\n\n" + self.text)
        self.assertEqual(self.tags(), ["Camp-v1.2.0", "Camp-v1.3.0-beta"], "the Release first: the Beta's changelog starts there")

    def test_the_betas_file_becomes_the_release(self):
        self.betas(("1.2.0", 4))
        file_id = max(self.world.files)
        self.assertEqual(self.world.job(self.world.plan()[0])[0], 0)
        self.assertEqual(self.world.uploads, [])
        self.assertEqual(self.world.updates, [{"fileID": file_id, "changelog": "- change 1.2.0", "changelogType": "markdown",
                                               "displayName": "Test Camp 1.2.0", "releaseType": "release"}])
        self.assertEqual(self.world.files[file_id], {"name": "Camp-1.2.0.zip", "type": "release"})
        self.assertEqual(self.world.state_of("Camp-v1.2.0"), "uploaded")
        self.assertEqual(self.tags(), [])

    def test_a_beta_of_the_old_name_becomes_the_release(self):
        self.betas(("1.2.0", 4))
        file_id = max(self.world.files)
        self.world.files[file_id]["name"] = "Camp-1.2.0-beta.zip"
        self.world.approved.add(file_id)
        self.assertEqual(self.world.job(self.world.plan()[0])[0], 0)
        self.assertEqual((self.world.uploads, self.world.files[file_id]["type"]), ([], "release"))
        self.assertEqual(self.world.state_of("Camp-v1.2.0"), "uploaded")

    def test_a_refused_change_uploads_the_same_code(self):
        self.betas(("1.2.0", 4))
        self.world.update_answer = 400
        code, printed = self.world.job(self.world.plan()[0])
        self.assertEqual(code, 0)
        self.assertIn("::warning::CurseForge refused", printed)
        self.assertEqual(self.world.uploads, [("Camp-1.2.0-release.zip", "release", "- change 1.2.0")])

    def test_a_refused_change_does_not_take_the_betas_file_for_the_release(self):
        self.betas(("1.2.0", 4))
        beta = max(self.world.files)
        self.world.approved.add(beta)  # the public list has a file of the Release's name: the Beta
        self.world.update_answer, self.world.upload_answer = 400, TimeoutError("timed out")
        item = self.world.plan()[0]
        self.assertEqual(self.world.job(item)[0], 1)
        self.assertEqual([name for name, _, _ in self.world.uploads], ["Camp-1.2.0-release.zip"])
        # its answer was lost: the Beta's file does not settle it, and nothing is sent again
        self.world.upload_answer = None
        code, printed = self.world.job(self.world.plan()[0])
        self.assertEqual((code, len(self.world.uploads), self.world.state_of("Camp-v1.2.0")), (1, 1, "started"))
        self.assertIn('sent Camp-1.2.0-release.zip ("Test Camp 1.2.0") to CurseForge', printed)
        self.world.approved.add(5000)
        self.assertEqual((self.world.job(self.world.plan()[0])[0], len(self.world.uploads)), (0, 1))
        self.assertIn("uploaded 5000 ", self.world.github.release("Camp-v1.2.0")["body"])

    def test_two_files_of_one_name_do_not_hide_each_other(self):
        # should CurseForge take a second file of the name, the Release is found whichever the list names first
        self.betas(("1.2.0", 4))
        for beta, release in ((1, 2), (4, 3)):
            self.world.files = {number: {"name": "Camp-1.2.0.zip", "type": "beta" if number == beta else "release"}
                                for number in sorted((beta, release))}
            self.world.approved = {beta, release}
            self.world.releases = [entry for entry in self.world.releases if entry["tag_name"] != "Camp-v1.2.0"]
            self.world.out("1.2.0", ago(0), state="started")
            code, _ = self.world.job({"tag": "Camp-v1.2.0", "sha": self.world.tags["Camp-v1.2.0"]}, automatic=False)
            self.assertEqual((code, self.world.uploads), (0, []))
            self.assertIn("uploaded %d " % release, self.world.github.release("Camp-v1.2.0")["body"])

    def test_a_release_by_hand_after_its_beta_has_a_name_of_its_own(self):
        self.betas(("1.2.0", 1))
        for public_down in (False, True):
            self.world.public_down = public_down
            self.assertEqual(self.world.job({"tag": "Camp-v1.2.0", "sha": ""}, automatic=False)[0], 0)
            self.assertEqual(self.world.uploads.pop()[:2], ("Camp-1.2.0-release.zip", "release"))
            self.world.releases.pop()
        # the Beta's GitHub release was deleted: its file is still in the public list
        self.world.public_down = False
        self.world.releases.pop()
        self.world.approved = set(self.world.files)
        for entry in self.world.files.values():
            entry["type"] = "beta"
        self.assertEqual(self.world.job({"tag": "Camp-v1.2.0", "sha": ""}, automatic=False)[0], 0)
        self.assertEqual(self.world.uploads.pop()[:2], ("Camp-1.2.0-release.zip", "release"))

    def test_a_beta_that_never_arrived_leaves_the_name_free(self):
        self.betas(("1.2.0", 1))
        self.world.releases[-1]["body"] = ra.with_mark("x", "pending")
        self.assertEqual(self.world.job({"tag": "Camp-v1.2.0", "sha": ""}, automatic=False)[0], 0)
        self.assertEqual(self.world.uploads[0][:2], ("Camp-1.2.0.zip", "release"))

    def test_a_change_without_an_answer_is_tried_again_and_uploads_nothing(self):
        self.betas(("1.2.0", 4))
        item = self.world.plan()[0]
        for answer in (TimeoutError("timed out"), 503, 403):
            self.world.update_answer = answer
            self.assertEqual(self.world.job(item)[0], 1)
            self.assertEqual(self.world.state_of("Camp-v1.2.0"), "pending")
        self.world.update_answer = None
        self.assertEqual(self.world.job(self.world.plan()[0])[0], 0)
        self.assertEqual(self.world.uploads, [])

    def test_a_beta_with_its_tag_gone(self):
        self.betas(("1.2.0", 4), ("1.2.1", 1))
        del self.world.tags["Camp-v1.2.0-beta"], self.world.tags["Camp-v1.2.0"]
        self.assertEqual(self.tags(), [])
        self.assertEqual(self.world.results()["Release"][0], due.FAILED)


class TagTests(Case):
    def setUp(self):
        super().setUp()
        self.world.addon("1.2.0", CHANGELOG)

    def test_a_beta_brings_the_tag_of_its_release(self):
        self.world.out("1.1.0", ago(30))
        self.assertEqual(self.world.job(self.world.plan()[0])[0], 0)
        self.assertEqual((self.world.tags["Camp-v1.2.0-beta"], self.world.tags["Camp-v1.2.0"]), (HEAD, HEAD))
        self.assertEqual(self.tags(), [], "the tag alone is no Release")
        self.assertEqual(self.world.results()["Beta"][1], "master has nothing newer than 1.2.0-beta")
        # 3 days later master's workflows have changed, and the Release still goes out from the Beta's commit
        self.world.may_tag, later = set(), NOW + datetime.timedelta(days=3)
        item, = self.world.plan(now=later)
        self.assertEqual(item, {"tag": "Camp-v1.2.0", "sha": HEAD})
        self.assertEqual(self.world.job(item, now=later)[0], 0)
        self.assertEqual((len(self.world.uploads), self.world.updates[0]["releaseType"]), (1, "release"))

    def test_the_first_releases_tag_stays_his(self):
        self.world.out("1.1.0-beta", ago(9))
        self.assertEqual(self.world.job(self.world.plan()[0])[0], 0)
        self.assertNotIn("Camp-v1.2.0", self.world.tags)

    def test_a_beta_by_hand(self):
        self.world.out("1.1.0", ago(30))
        for may_tag, made in ((set(), False), ({"b" * 40}, True)):
            self.world.tags["Camp-v1.2.0-beta"], self.world.may_tag = "b" * 40, may_tag
            code, printed = self.world.job({"tag": "Camp-v1.2.0-beta", "sha": ""}, automatic=False)
            self.assertEqual((code, len(self.world.uploads)), (0, 1))
            self.assertEqual("Camp-v1.2.0" in self.world.tags, made)
            self.assertEqual("may not become the Release by itself" in printed, not made)
            self.world.uploads.clear()
            self.world.releases.pop()

    def test_a_tag_that_github_refuses_sends_nothing(self):
        self.world.out("1.1.0", ago(30))
        item, = self.world.plan()
        self.world.may_tag = set()
        code, printed = self.world.job(item)
        self.assertEqual((code, self.world.uploads, len(self.world.releases)), (1, [], 1))
        self.assertIn("GitHub refused to make the tag Camp-v1.2.0 ", printed)

    def test_a_lost_answer_and_a_run_that_broke_between_the_tags(self):
        self.world.out("1.1.0", ago(30))
        self.world.lose_tag_answer = True
        self.assertEqual(self.world.job(self.world.plan()[0])[0], 0)
        self.world.releases.pop()
        del self.world.tags["Camp-v1.2.0-beta"]
        self.world.tags["Camp-v1.2.0"] = "b" * 40
        self.world.runs["b" * 40] = [self.world.run()]
        self.assertEqual(self.world.plan(), [{"tag": "Camp-v1.2.0-beta", "sha": "b" * 40}], "the commit of the tag that is there")

    def test_a_tag_is_never_moved(self):
        self.world.tags["Camp-v1.2.0"] = "b" * 40
        with self.assertRaisesRegex(ra.ReleaseError, "is on the commit b+, not on a+"):
            self.world.github.ensure_tag("Camp-v1.2.0", HEAD)


class ButtonTests(Case):
    def setUp(self):
        super().setUp()
        self.world.addon("1.2.0", CHANGELOG)
        self.world.out("1.1.0", ago(1))

    def test_release_now_of_a_version_that_was_no_beta(self):
        # also one day after the last Release
        self.assertEqual(self.world.plan(MODE=due.RELEASE_NOW), [{"tag": "Camp-v1.2.0", "sha": HEAD}])
        self.assertEqual(self.world.job(self.world.plan(MODE=due.RELEASE_NOW)[0], MODE=due.RELEASE_NOW)[0], 0)
        self.assertEqual(self.world.uploads, [("Camp-1.2.0.zip", "release", "- a fix")])
        self.assertEqual(self.tags(), [], "no Beta after it")

    def test_release_now_of_a_beta(self):
        self.world.out("1.2.0-beta", ago(0, 1), sha="b" * 40)
        self.assertEqual(self.world.plan(MODE=due.RELEASE_NOW), [{"tag": "Camp-v1.2.0", "sha": "b" * 40}])
        self.assertEqual(self.tags(MODE=due.BETA_NOW), [])

    def test_beta_now_sends_no_release(self):
        self.world.out("1.1.5-beta", ago(5))
        self.world.releases[0]["body"] = ra.with_mark("x", "uploaded", "1 " + ago(9))
        self.assertEqual(self.tags(), ["Camp-v1.1.5", "Camp-v1.2.0-beta"])
        self.assertEqual(self.tags(MODE=due.BETA_NOW), ["Camp-v1.2.0-beta"])

    def test_one_addon_and_only_show(self):
        self.world.addon("1.2.0", CHANGELOG, name="Mail")
        self.world.out("1.1.0", ago(9), name="Mail")
        self.assertEqual(self.tags(ADDON="mail"), ["Mail-v1.2.0-beta"])
        self.assertIn("is no AddOn folder", self.world.plan(ADDON="Mial"))
        self.assertEqual(self.tags(SHOW_ONLY="true"), [])
        code, printed = self.world.report(SHOW_ONLY="true")
        self.assertEqual(code, 0)
        self.assertIn("| Camp | 1.2.0 | - | 1.1.0 | Release not due: no Beta after 1.1.0<br>Beta **due**: 1.2.0-beta, changes since 1.1.0 |", printed)

    def test_real_releases_from_master_only(self):
        self.assertIn("from master only", self.world.plan(GITHUB_REF="refs/heads/frv-1"))
        self.assertEqual(self.tags(GITHUB_REF="refs/heads/frv-1", SHOW_ONLY="true"), [])


class OnceTests(Case):
    def setUp(self):
        super().setUp()
        self.world.addon("1.2.0", CHANGELOG)
        self.world.out("1.1.0", ago(1))
        self.item = self.world.plan()[0]

    def uploads(self):
        return len(self.world.uploads)

    def test_a_run_that_went_well(self):
        self.assertEqual(self.world.job(self.item)[0], 0)
        self.assertEqual(self.world.state_of("Camp-v1.2.0-beta"), "uploaded")
        code, printed = self.world.report()
        self.assertEqual(code, 0)
        self.assertIn("**out now**: 1.2.0-beta, changes since 1.1.0, CurseForge file 5000", printed)
        # the second of two runs at the same time waited for the first, and a tag by hand comes late
        for automatic in (True, False):
            code, printed = self.world.job(self.item, automatic=automatic)
            self.assertEqual((code, self.uploads()), (0, 1))
            self.assertIn("on CurseForge already", printed)

    def test_a_failure_before_the_release_exists(self):
        self.assertEqual(self.world.job(self.item, break_before="build")[0], 1)
        self.assertEqual(self.world.report()[0], 1)
        self.assertEqual(self.world.plan(), [self.item])

    def test_a_failure_between_the_release_and_the_upload(self):
        self.assertEqual(self.world.job(self.item, break_before="cf-upload")[0], 1)
        self.assertEqual(self.world.state_of(self.item["tag"]), "pending", "it does not count as out")
        code, printed = self.world.report()
        self.assertEqual(code, 1)
        self.assertIn("it did not go out", printed)
        self.assertEqual(self.world.plan(), [self.item])
        self.assertIn("finishes the run that failed", self.world.results()["Beta"][1])
        self.assertEqual((self.world.job(self.item)[0], self.uploads()), (0, 1))

    def test_a_version_that_failed_stays_in_the_next_changelog(self):
        self.world.job(self.item, break_before="cf-upload")
        self.world.addon("1.3.0", "## 1.3.0\n- new\n\n" + CHANGELOG)
        self.assertEqual(self.world.job(self.world.plan(MODE=due.RELEASE_NOW)[0], MODE=due.RELEASE_NOW)[0], 0)
        self.assertEqual(self.world.uploads[0][2], "## 1.3.0\n\n- new\n\n## 1.2.0\n\n- a fix")

    def test_a_refused_upload_is_sent_again(self):
        self.world.upload_answer = 403
        self.assertEqual(self.world.job(self.item)[0], 1)
        self.assertEqual(self.world.state_of(self.item["tag"]), "pending")
        self.world.upload_answer = None
        self.assertEqual((self.world.job(self.item)[0], self.uploads()), (0, 1))

    def test_a_lost_answer_is_never_sent_again_unasked(self):
        self.world.upload_answer = TimeoutError("timed out")
        self.assertEqual(self.world.job(self.item)[0], 1)
        self.world.upload_answer = None
        self.assertEqual((self.world.state_of(self.item["tag"]), self.uploads()), ("started", 1))
        self.assertIn("it is unclear whether it reached CurseForge", self.world.report()[1])
        for automatic in (True, False):  # the next daily run, or the job started again
            code, printed = self.world.job(self.world.plan()[0], automatic=automatic)
            self.assertEqual((code, self.uploads()), (1, 1))
            self.assertIn("got no clear answer", printed)
        # once CurseForge has approved the file, the next run sees it there and is done
        self.world.approved.add(5000)
        self.assertEqual((self.world.job(self.item)[0], self.uploads()), (0, 1))
        self.assertEqual(self.world.state_of(self.item["tag"]), "uploaded")

    def test_his_answer(self):
        self.world.upload_answer = 502
        self.world.job(self.item)
        self.world.upload_answer = None
        self.world.addon("1.2.0", CHANGELOG, name="Mail")
        self.assertIn("is about one AddOn", self.world.plan(ANSWER=ra.ANSWER_THERE))
        for answer, uploads in ((ra.ANSWER_THERE, 0), (ra.ANSWER_NOT_THERE, 1)):
            self.world.releases[-1]["body"] = ra.with_mark("x", "started", ago(0))
            item, = self.world.plan(ANSWER=answer, ADDON="Camp")
            self.assertEqual(item, self.item)
            self.assertEqual((self.world.job(item, ANSWER=answer)[0], self.uploads()), (0, uploads), answer)
            self.assertEqual(self.world.state_of(item["tag"]), "uploaded")
        self.assertEqual(self.world.plan(ANSWER=answer, ADDON="Camp"), [])
        self.assertIn("no upload of Camp waits for an answer", self.world.results()[""][1])

    def test_an_answer_about_a_version_that_was_followed_sends_nothing(self):
        # an older file sent now would be the newest one for players
        for old, new in (("1.2.0-beta", "1.3.0-beta"), ("1.2.0-beta", "1.2.0"), ("1.2.0", "1.3.0")):
            del self.world.releases[1:]
            self.world.out(old, ago(3), state="started")
            self.world.out(new, ago(1))
            for answer in (ra.ANSWER_THERE, ra.ANSWER_NOT_THERE):
                for about in ("Camp", "Camp-v" + old):
                    self.assertEqual(self.world.plan(ANSWER=answer, ADDON=about), [], (old, new))
                    self.assertIn("%s, which %s followed" % (old, new), self.world.results()[""][1])

    def test_an_unclear_release_with_only_a_newer_beta_waits_for_the_answer(self):
        self.world.out("1.2.0", ago(5), state="started")
        self.world.out("1.3.0-beta", ago(4))
        self.world.addon("1.3.0", "## 1.3.0\n- new\n\n" + CHANGELOG)
        self.assertEqual(self.tags(), ["Camp-v1.2.0"], "asked about on every run, before any later Release")
        self.assertEqual(self.tags(ANSWER=ra.ANSWER_NOT_THERE, ADDON="Camp"), ["Camp-v1.2.0"])

    def test_an_answer_never_sends_a_release_that_was_taken_back(self):
        self.world.out("1.2.0", ago(5), state="started", sha=HEAD)
        item, = self.world.plan(ANSWER=ra.ANSWER_NOT_THERE, ADDON="Camp")
        text = "## 1.2.1 (replaces 1.2.0)\n- fix\n\n" + CHANGELOG
        # the button's run started before the fix was merged, or is started again: master's changelog decides
        real, self.world.github.text = self.world.github.text, lambda path, ref: text
        self.assertEqual((self.world.job(item, ANSWER=ra.ANSWER_NOT_THERE)[0], self.uploads()), (0, 0))
        self.world.github.text = real
        self.world.addon("1.2.1", text)
        self.world.out("1.2.1-beta", ago(1))
        self.assertEqual(self.tags(ANSWER=ra.ANSWER_NOT_THERE, ADDON="Camp"), [])
        self.assertIn("1.2.0, which 1.2.1 replaces", self.world.results()[""][1])
        self.assertEqual(self.tags(), [], "and the daily run does not ask about it")
        self.assertEqual(self.tags(ANSWER=ra.ANSWER_THERE, ADDON="Camp"), ["Camp-v1.2.0"], "it may be recorded")

    def test_an_answer_with_several_unclear_uploads(self):
        # two Betas: the newest is asked about, the older one is in its changelog
        self.world.out("1.2.0-beta", ago(3), state="started")
        self.world.out("1.2.1-beta", ago(2), state="started", sha=HEAD)
        self.world.addon("1.2.1", "## 1.2.1\n- b\n\n" + CHANGELOG)
        self.assertEqual(self.tags(ANSWER=ra.ANSWER_THERE, ADDON="Camp"), ["Camp-v1.2.1-beta"])
        # a Beta and a Release: he says which one, and the job keeps to it
        self.world.out("1.1.5", ago(2), state="started")
        env = {"ANSWER": ra.ANSWER_NOT_THERE, "ADDON": "Camp"}
        self.assertEqual(self.tags(**env), [])
        self.assertIn("Camp-v1.1.5 or Camp-v1.2.1-beta", self.world.results()[""][1])
        self.assertEqual(self.tags(ANSWER=ra.ANSWER_NOT_THERE, ADDON="Camp-v1.1.5"), ["Camp-v1.1.5"])
        item, = self.world.plan(ANSWER=ra.ANSWER_NOT_THERE, ADDON="Camp-v1.2.1-beta")
        self.assertEqual(item, {"tag": "Camp-v1.2.1-beta", "sha": HEAD})
        self.assertEqual((self.world.job(item, ANSWER=ra.ANSWER_NOT_THERE)[0], self.uploads()), (0, 1))
        self.assertEqual([self.world.state_of(tag) for tag in ("Camp-v1.2.1-beta", "Camp-v1.1.5")], ["uploaded", "started"])
        self.assertEqual(self.world.report(ADDON="Camp-v1.2.1-beta", ANSWER=ra.ANSWER_NOT_THERE)[0], 0)
        self.assertIn("is no AddOn folder", self.world.plan(ADDON="Camp-v1.2.1-beta"), "a tag without an answer")

    def test_the_answer_changes_nothing_for_a_clear_state(self):
        self.world.job(self.item, break_before="cf-upload")
        release = self.world.releases[-1]
        info = dict(ra.load_info(self.world.root))
        metadata = {"changelog": "x", "changelogType": "markdown", "displayName": "x", "gameVersions": [1], "releaseType": "beta"}
        quiet(ra.upload_once, self.world.github, info, metadata, b"zip", "t", ra.ANSWER_THERE,
              self.world.open_curseforge, self.world.open_public)
        self.assertEqual((self.uploads(), ra.release_state(release)[0]), (1, "uploaded"))

    def test_an_upload_that_could_not_be_recorded(self):
        self.world.job(self.item, break_before="cf-upload")
        real = self.world.open_curseforge

        def upload(request, timeout=None):
            answer = real(request, timeout)
            if request.full_url.endswith("upload-file"):
                self.world.broken_patches = 1
            return answer
        self.world.open_curseforge = upload
        code, printed = self.world.job(self.item)
        self.assertEqual((code, self.uploads()), (1, 1))
        self.assertIn("as file 5000", printed)
        self.world.open_curseforge = real
        self.assertEqual((self.world.job(self.item)[0], self.uploads()), (1, 1), "it asks, it does not send again")

    def test_nothing_leaves_before_it_is_recorded(self):
        self.world.job(self.item, break_before="cf-upload")
        self.world.broken_patches = 1
        self.assertEqual((self.world.job(self.item)[0], self.uploads()), (1, 0))

    def test_a_public_list_that_is_down_stops_nothing(self):
        self.world.public_down = True
        self.assertEqual((self.world.job(self.item)[0], self.uploads()), (0, 1))

    def test_a_file_already_in_the_public_list(self):
        # its GitHub release was deleted, or he uploaded it by hand and forgot the changelog's mark; also under the name
        # from before FRV-1316, and when he made that file the Release himself
        self.world.approved.add(77)
        for name, kind in (("Camp-1.2.0.zip", "beta"), ("Camp-1.2.0-beta.zip", "beta"), ("Camp-1.2.0.zip", "release")):
            self.world.files[77] = {"name": name, "type": kind}
            self.assertEqual((self.world.job(self.item)[0], self.uploads()), (0, 0), (name, kind))
            self.assertEqual(self.world.state_of(self.item["tag"]), "uploaded")
            self.world.releases.pop()

    def test_a_job_that_is_no_longer_due(self):
        for env in ({"RELEASE_HOLD": "Camp"}, {"CODE_SHA": "c" * 40}):
            code, printed = self.world.job(self.item, **env)
            self.assertEqual((code, self.uploads()), (0, 0))
            self.assertIn("is no longer due", printed)

    def test_the_failed_tag_is_the_commit_that_goes_out(self):
        self.world.job(self.item, break_before="cf-upload")
        self.world.tags[self.item["tag"]] = "d" * 40
        self.assertEqual(self.world.plan(), [])
        self.assertIn("Tests has not run", self.world.results()["Beta"][1])
        self.world.runs["d" * 40] = [self.world.run()]
        self.assertEqual(self.world.plan(), [{"tag": self.item["tag"], "sha": "d" * 40}])


class ReviewTests(Case):
    def warned(self):
        self.world.plan(SHOW_ONLY="true")
        code, printed = self.world.report(SHOW_ONLY="true")
        self.assertEqual(code, 0, "a warning only")
        return "::warning::" in printed, printed

    def test_a_file_that_waits_for_approval(self):
        self.world.addon("1.1.0", "## 1.1.0\n- x\n")
        self.world.out("1.0.0", ago(30), file_id=1)
        self.world.out("1.1.0", ago(2), file_id=2)
        self.world.approved.add(1)
        self.assertFalse(self.warned()[0], "two days are fine")
        self.world.releases[-1]["body"] = ra.with_mark("x", "uploaded", "2 " + ago(4))
        warned, printed = self.warned()
        self.assertTrue(warned)
        self.assertIn("Camp 1.1.0: out for more than 3 days", printed)
        self.world.approved = {2}
        self.assertFalse(self.warned()[0], "an older version than the newest listed was followed, not forgotten")

    def test_a_release_that_is_still_listed_as_a_beta(self):
        self.world.addon("1.1.0", "## 1.1.0\n- x\n")
        self.world.out("1.1.0-beta", ago(9), file_id=1)
        self.world.out("1.1.0", ago(4), file_id=1)
        self.world.approved = {1, 2}
        for name in ("Camp-1.1.0.zip", "Camp-1.1.0-beta.zip"):  # the second from before FRV-1316
            self.world.files = {1: {"name": name, "type": "beta"}}
            self.assertIn("as a Release", self.warned()[1], name)
            self.world.files[1]["type"] = "release"
            self.assertFalse(self.warned()[0], name)
        # a Release that is a file of its own beside its Beta
        for name in ("Camp-1.1.0.zip", "Camp-1.1.0-release.zip"):
            for first, second in (("beta", "release"), ("release", "beta")):
                names = {"beta": "Camp-1.1.0.zip", "release": name}
                self.world.files = {1: {"name": names[first], "type": first}, 2: {"name": names[second], "type": second}}
                self.assertFalse(self.warned()[0], (name, first))

    def test_a_list_that_cannot_be_read(self):
        self.world.addon("1.1.0", "## 1.1.0\n- x\n")
        self.world.out("1.1.0", ago(9))
        self.world.public_down = True
        warned, printed = self.warned()
        self.assertFalse(warned)
        self.assertIn("::notice::CurseForge's public file list of project 123456 could not be read", printed)


class GitHubTests(Case):
    def test_every_page_of_releases(self):
        self.world.releases = [{"id": number, "tag_name": "x%d" % number} for number in range(205)]
        self.assertEqual(len(self.world.github.releases()), 205)

    def test_a_short_outage_is_waited_out(self):
        failures = [TimeoutError(), urllib.error.HTTPError("x", 502, "bad", {}, io.BytesIO(b""))]

        def opener(request, timeout=None):
            if failures:
                raise failures.pop()
            return Response(200, [])
        self.assertEqual(ra.GitHub("o/r", "t", opener=opener, sleep=lambda seconds: None).releases(), [])

    def test_a_long_outage_stops_the_run(self):
        def opener(request, timeout=None):
            raise TimeoutError("timed out")
        with self.assertRaisesRegex(ra.ReleaseError, "GitHub did not answer"):
            ra.GitHub("o/r", "t", opener=opener, sleep=lambda seconds: None).releases()


class WorkflowTests(unittest.TestCase):
    def read(self, name):
        with open(os.path.join(WORKFLOWS, name), encoding="utf-8") as handle:
            return handle.read()

    def test_the_daily_run(self):
        workflow = self.read("release-due.yml")
        minute, hour = re.search(r"cron: '(\d+) (\d+) \* \* \*'", workflow).groups()
        self.assertNotEqual(int(minute), 0)
        self.assertIn(int(hour), (3, 4), "early morning in the Czech Republic, summer and winter")
        self.assertIn("fail-fast: false", workflow)
        for text in (due.WHAT_IS_DUE, due.BETA_NOW, due.RELEASE_NOW, ra.ANSWER_THERE, ra.ANSWER_NOT_THERE):
            self.assertIn("          - %s\n" % text, workflow)

    def test_it_names_no_addon(self):
        workflow = self.read("release-due.yml")
        for addon in due.all_addons(ROOT):
            self.assertNotIn(addon, workflow)

    def test_every_action_is_pinned_to_a_commit(self):
        for name in ("release.yml", "release-due.yml"):
            for uses in re.findall(r"uses: (\S+)", self.read(name)):
                self.assertRegex(uses, r"^(\./\.github/workflows/release\.yml|[\w/-]+@[0-9a-f]{40})$")

    def test_the_curseforge_token_only_where_it_is_needed(self):
        workflow = self.read("release.yml")
        steps = [step for step in workflow.split("      - ") if "secrets.CURSEFORGE_API_TOKEN" in step]
        self.assertEqual([re.search(r"release_addon.py (\S+)", step).group(1) for step in steps], ["cf-metadata", "cf-upload"])

    def test_this_repository_can_be_decided(self):
        world = World()
        self.addCleanup(world.close)
        decision = due.Decision(world.github, HEAD, NOW)
        for addon in due.all_addons(ROOT):
            for part in decision.row(ROOT, addon, [])["results"]:
                self.assertNotEqual(part["status"], due.FAILED, "%s: %s" % (addon, part["why"]))


if __name__ == "__main__":
    unittest.main(verbosity=1, argv=[sys.argv[0]])
