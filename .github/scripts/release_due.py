#!/usr/bin/env python3
"""Which AddOns are due for a Beta or a Release (FRV-1086): the "Due releases" workflow
(.github/workflows/release-due.yml) runs it once a day and from its button, the "Release" workflow (release.yml) runs
its "state" step. The maintainer's guide is docs/releasing.md.

Subcommands:
  plan    decides for every AddOn of addons/ (or the one in ADDON) and hands the tags to send, with their commits, to
          the workflow
  state   in a release job, after release_addon.py prepare: adds the versions already out to dist/release.json and says
          whether the job goes on: never for a version that is on CurseForge, and for a due one only while it is still
          due (another run, or a tag by hand, may have been faster)
  report  after the release jobs: the run's table, and a warning for a file that CurseForge has not approved after
          DAYS days; fails when an AddOn failed

What is new on master is due as a Beta, and a Beta that was out for DAYS days is due as the Release, from the same
commit; the rules are in beta_part() and release_part(). They read master's .toc and CHANGELOG.md files, the GitHub
releases with their marks (release_addon.py, MARK_RE), the tags and the runs of Tests; nothing is released here.
Standard library only; tested by tests/github/test_release_due.py (tests/run.sh).
"""

import datetime
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import release_addon as ra  # noqa: E402

# The checkout of master with this script; release_addon's ROOT is the code that is released
MASTER_ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
TESTS_WORKFLOW = "tests.yml"
MASTER = "refs/heads/master"
# The days a version stays a Beta before it becomes the Release, the days between two Releases of an AddOn, and how
# long a file may wait for CurseForge's review before the daily run warns
DAYS = 3
# The daily run has started 5 minutes to 9 hours after its planned time (docs/releasing.md, When it really starts). So
# on the third day a Beta can be 9 hours short of DAYS days, and on the second at most 9 hours over 2: half a day is
# between the two (FRV-1262)
SLACK = datetime.timedelta(hours=12)

DUE, NOT_DUE, ON_HOLD, FAILED, OUT = "due", "not due", "on hold", "failed", "out now"
# The button's types
WHAT_IS_DUE, BETA_NOW, RELEASE_NOW = "what is due", "Beta now", "Release now"

BULLET_RE = re.compile(r"^(?P<indent>\s*)(?:[-*+]\s+)?(?P<text>.*)$")


def all_addons(root):
    folder = os.path.join(root, "addons")
    return sorted(name for name in os.listdir(folder) if os.path.isfile(os.path.join(folder, name, name + ".toc")))


def parse_hold(value, addons):
    """The AddOns on hold from RELEASE_HOLD: folder names separated by commas or spaces, or "all". A name that is no
    AddOn stops the run: a typo must not release what he meant to hold."""
    by_name = {addon.lower(): addon for addon in addons}
    held = set()
    for name in re.split(r"[\s,;]+", value or ""):
        if name.lower() == "all":
            held.update(addons)
        elif name.lower() in by_name:
            held.add(by_name[name.lower()])
        elif name:
            raise ra.ReleaseError(
                "the repository variable RELEASE_HOLD names %r, which is no AddOn folder of addons/: nothing goes out "
                "until it is corrected (folder names separated by commas, or all)" % name
            )
    return held


def has_news(body):
    """Whether a CHANGELOG.md section has a line for players: any but headings and "Internal:" entries (with the
    lines indented below them)."""
    internal_indent = None
    for line in body.split("\n"):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        match = BULLET_RE.match(line)
        indent = len(match.group("indent").expandtabs(4))
        if internal_indent is not None and indent > internal_indent:
            continue
        if match.group("text").lstrip("*_ ").lower().startswith("internal:"):
            internal_indent = indent
            continue
        return True
    return False


def tests_verdict(runs):
    """Why the Tests workflow does not allow a commit to go out, or None when it is green. Only runs on master count
    (a pull request's run tests a merge that is not this commit), and the newest one decides."""
    runs = [run for run in runs if run.get("head_branch") == "master" and run.get("event") in ("push", "workflow_dispatch")]
    if not runs:
        return "Tests has not run on its commit on master"
    newest = max(runs, key=lambda run: run.get("created_at") or "")
    if newest.get("status") != "completed":
        return "Tests is still running on its commit"
    # A run that was stopped (GitHub ends one at its time limit as cancelled) says nothing about the tests
    if newest.get("conclusion") == "cancelled":
        return "Tests was cancelled on its commit: run it again"
    if newest.get("conclusion") == "timed_out":
        return "Tests ran out of time on its commit: run it again"
    if newest.get("conclusion") != "success":
        return "Tests is not green on its commit (%s)" % newest.get("conclusion")
    return None


def parse_time(text):
    try:
        moment = datetime.datetime.fromisoformat((text or "").replace("Z", "+00:00"))
    except ValueError:
        return None
    return moment if moment.tzinfo else moment.replace(tzinfo=datetime.timezone.utc)


def sent_at(entry):
    """When a version went out: the time in its mark, else that of its GitHub release."""
    return parse_time(entry["detail"].split(" ")[-1]) or parse_time(entry["published"])


def old_enough(moment, now):
    return moment is not None and now - moment >= datetime.timedelta(days=DAYS) - SLACK


def day(moment):
    return moment.strftime("%Y-%m-%d") if moment else "an unknown day"


class AddOn:
    """What the decision knows about one AddOn: master's version and changelog, and what went out."""

    def __init__(self, root, name, releases):
        self.root, self.name = root, name
        toc = ra.read_toc(os.path.join(root, "addons", name, name + ".toc"))
        self.version, self.project_id = toc.get("Version", ""), toc.get("X-Curse-Project-ID", "").strip()
        self.entries = [dict(entry, kind=ra.VERSION_RE.match(entry["version"]).group("pre") or "release")
                        for entry in ra.addon_releases(releases, name)]
        self.sections, self.error = [], None
        path = os.path.join(root, "addons", name, "CHANGELOG.md")
        if self.project_id and os.path.isfile(path):
            with open(path, encoding="utf-8-sig") as handle:
                try:
                    self.sections = ra.changelog_sections(handle.read(), "addons/%s/CHANGELOG.md" % name)
                except ra.ReleaseError as error:
                    self.error = error
        # Every Release and Beta that is out: (version, when), in the order of their versions
        self.releases = sorted(
            [(entry["version"], sent_at(entry)) for entry in self.entries if entry["kind"] == "release" and entry["state"] == "uploaded"]
            + [(section["version"], parse_time(section["marked"])) for section in self.sections
               if section["marked"] and not ra.VERSION_RE.match(section["version"]).group("pre")],
            key=lambda out: ra.version_key(out[0]))
        self.betas = sorted(
            [(entry["version"], sent_at(entry)) for entry in self.entries if entry["kind"] == "beta" and entry["state"] == "uploaded"],
            key=lambda out: ra.version_key(out[0]))
        self.release = self.releases[-1][0] if self.releases else None
        self.beta = self.betas[-1][0] if self.betas else None

    def entry(self, version):
        return next((entry for entry in self.entries if entry["version"] == version), None)

    def unfinished(self, version):
        """Whether an earlier run sent this version half way: its GitHub release is there, its CurseForge file not."""
        entry = self.entry(version)
        return entry is not None and entry["state"] in ("pending", "started")

    def news_since(self, version):
        """The sections newer than a version, up to master's, newest first; ReleaseError without master's own."""
        chosen = [section for section in self.sections if ra.base_key(section["version"]) > ra.base_key(version)
                  and ra.base_key(section["version"]) <= ra.base_key(self.version)]
        if not any(section["version"] == self.version and section["body"] for section in chosen):
            raise ra.ReleaseError("addons/%s/CHANGELOG.md has no section for %s, or an empty one" % (self.name, self.version))
        return chosen


class Decision:
    """The rules, with what they need from GitHub: the commits of tags and the verdict of Tests on a commit."""

    def __init__(self, github, head, now, tests=True):
        self.github, self.head, self.now, self.tests = github, head, now, tests
        self.verdicts = {}

    def verdict(self, sha):
        if not self.tests:
            return None
        if sha not in self.verdicts:
            self.verdicts[sha] = tests_verdict(self.github.workflow_runs(TESTS_WORKFLOW, sha))
        return self.verdicts[sha]

    def send(self, addon, kind, version, sha, why, promotes=""):
        """The result for a version that may go out from this commit, once Tests is green on it."""
        tag = "%s-v%s" % (addon.name, version)
        if sha == self.head:
            ra.prepare(addon.root, tag)  # a broken .toc shows in the table, before any job starts
        refused = self.verdict(sha)
        if refused:
            return result(kind, NOT_DUE, "%s: %s" % (version, refused))
        if addon.unfinished(version):
            why += "; finishes the run that failed"
        return dict(result(kind, DUE, "%s, %s" % (version, why)), tag=tag, sha=sha, promotes=promotes)

    def beta_part(self, addon):
        """A Beta is due when master's version is newer than everything that is out, brings something for players, and
        Tests is green on its commit."""
        version = addon.version
        newest = max((out for out in (addon.release, addon.beta) if out), key=ra.base_key)
        if ra.base_key(version) <= ra.base_key(newest):
            return result("Beta", NOT_DUE, "master has nothing newer than %s" % newest)
        beta = version + "-beta"
        news = addon.news_since(newest)
        if not addon.unfinished(beta) and not any(has_news(section["body"]) for section in news):
            return result("Beta", NOT_DUE, "only Internal: changes since %s" % newest)
        # A failed run may have left a tag, the Beta's or the one of the Release it becomes: then that commit goes out
        sha = next(filter(None, (self.github.tag_commit("%s-v%s" % (addon.name, tag)) for tag in (beta, version))), self.head)
        return self.send(addon, "Beta", beta, sha, "changes since %s" % newest)

    def release_from(self, addon, version, why):
        """The Release of a version: from its own tag, which its Beta's run made (release_addon.py, make_tags) or a
        failed run left, else from the commit of its Beta, else from master's. On the Beta's commit the Beta's file on
        CurseForge becomes the Release."""
        own = self.github.tag_commit("%s-v%s" % (addon.name, version))
        betas = [beta for beta, _ in addon.betas if ra.base_key(beta) == ra.base_key(version)]
        beta_sha = self.github.tag_commit("%s-v%s" % (addon.name, betas[-1])) if betas else None
        sha = own or beta_sha or self.head
        if sha == self.head and ra.base_key(version) != ra.base_key(addon.version):
            raise ra.ReleaseError("the tag of the Beta %s is gone, so its code is unknown" % version)
        file_id = addon.entry(betas[-1])["detail"].split(" ")[0] if beta_sha and sha == beta_sha else ""
        return self.send(addon, "Release", version, sha, why, promotes=file_id if file_id.isdigit() else "")

    def release_part(self, addon):
        """A Release is due when a Beta newer than the newest Release was out for DAYS days, no later version replaces
        it, and that Release is DAYS days old itself. Of several the newest counts."""
        if not addon.release:
            return result("Release", NOT_DUE, "no Release yet: the first one is the maintainer's step")
        newer = [entry["version"] for entry in addon.entries if entry["kind"] == "release" and addon.unfinished(entry["version"])
                 and ra.base_key(entry["version"]) > ra.base_key(addon.release)
                 and not ra.replaced_by(entry["version"], addon.sections)]
        if newer:
            return self.release_from(addon, max(newer, key=ra.version_key), "started before")
        waiting = [(beta, since) for beta, since in addon.betas if ra.base_key(beta) > ra.base_key(addon.release)]
        if not waiting:
            return result("Release", NOT_DUE, "no Beta after %s" % addon.release)
        good = [(beta, since) for beta, since in waiting if not ra.replaced_by(beta, addon.sections)]
        if not good:
            beta = waiting[-1][0]
            return result("Release", NOT_DUE, "%s is replaced by %s" % (beta, ra.replaced_by(beta, addon.sections)))
        ripe = [beta for beta, since in good if old_enough(since, self.now)]
        if not ripe:
            return result("Release", NOT_DUE, "%s is a Beta since %s, %d days are needed" % (good[0][0], day(good[0][1]), DAYS))
        released = max((when for version, when in addon.releases if version == addon.release and when), default=None)
        if released and not old_enough(released, self.now):
            return result("Release", NOT_DUE, "the last Release %s is from %s, %d days are needed" % (addon.release, day(released), DAYS))
        version = ra.VERSION_RE.match(ripe[-1]).group("base")
        return self.release_from(addon, version, "a Beta for %d days" % DAYS)

    def release_now(self, addon):
        """The button's Release now: master's version, without the days as a Beta."""
        if not addon.release:
            return result("Release", NOT_DUE, "no Release yet: the first one is the maintainer's step")
        if ra.base_key(addon.version) <= ra.base_key(addon.release):
            return result("Release", NOT_DUE, "master has nothing newer than %s" % addon.release)
        news = addon.news_since(addon.release)
        if not addon.unfinished(addon.version) and not any(has_news(section["body"]) for section in news):
            return result("Release", NOT_DUE, "only Internal: changes since %s" % addon.release)
        return self.release_from(addon, addon.version, "changes since %s, right now" % addon.release)

    def answered(self, addon, answer, about=""):
        """The upload without a clear answer that the maintainer's word is about: the newest Beta or Release of them that
        nothing newer followed, since an older file sent now would be the newest one for players. A Release that the
        changelog has taken back is never sent either, only recorded when it is there. With a Beta and a Release open he
        names the tag (about)."""
        betas_and_releases = [version for version, _ in addon.releases + addon.betas]
        open_ones, followed = {}, []
        for entry in sorted((entry for entry in addon.entries if entry["state"] == "started"),
                            key=lambda entry: ra.version_key(entry["version"])):
            out = [version for version, _ in addon.releases] if entry["kind"] == "release" else betas_and_releases
            newest = max(out, key=ra.version_key, default=None)
            replaced = entry["kind"] == "release" and ra.replaced_by(entry["version"], addon.sections)
            if newest and ra.version_key(newest) > ra.version_key(entry["version"]):
                followed.append("%s, which %s followed" % (entry["version"], newest))
            elif replaced and answer != ra.ANSWER_THERE:
                followed.append("%s, which %s replaces" % (entry["version"], replaced))
            else:
                open_ones[entry["kind"]] = "%s-v%s" % (addon.name, entry["version"])
        tags = [tag for tag in open_ones.values() if about in ("", tag)]
        if len(tags) > 1:
            raise ra.ReleaseError("more than one upload has no clear answer: run it again with the tag the answer is about "
                                  "in place of the AddOn's folder, %s" % " or ".join(sorted(tags)))
        if not tags:
            raise ra.ReleaseError("no upload of %s waits for an answer%s" % (
                about or addon.name, ": nothing is sent for " + "; ".join(followed) if followed else ""))
        version = ra.TAG_RE.match(tags[0]).group("version")
        kind = "Release" if ra.VERSION_RE.match(version).group("pre") is None else "Beta"
        return [dict(result(kind, DUE, "%s, takes up the unclear upload" % version), tag=tags[0],
                     sha=self.github.tag_commit(tags[0]))]

    def results(self, addon, held, mode, answer, about=""):
        if not addon.project_id:
            return [result("", NOT_DUE, "not on CurseForge (no X-Curse-Project-ID)")]
        if held:
            return [result("", ON_HOLD, "RELEASE_HOLD")]
        if addon.error:
            raise addon.error
        match = ra.VERSION_RE.match(addon.version)
        if not match:
            raise ra.ReleaseError("## Version: %r is no version" % addon.version)
        if answer:
            return self.answered(addon, answer, about)
        if not addon.release and not addon.beta:
            return [result("", NOT_DUE, "never released: the first release is the maintainer's step"
                           + (" (its run failed: run it again)" if any(addon.unfinished(entry["version"]) for entry in addon.entries)
                              else ""))]
        if match.group("pre"):
            return [result("", NOT_DUE, "the .toc's version is a pre-release itself: its tags are the maintainer's step")]
        parts = []
        if mode != BETA_NOW:
            parts.append(self.guarded("Release", self.release_now if mode == RELEASE_NOW else self.release_part, addon))
        if mode != RELEASE_NOW:
            going = parts and parts[0]["status"] == DUE and parts[0]["tag"] == "%s-v%s" % (addon.name, addon.version)
            parts.append(result("Beta", NOT_DUE, "%s goes out as the Release" % addon.version) if going
                         else self.guarded("Beta", self.beta_part, addon))
        return parts

    def guarded(self, kind, part, addon):
        try:
            return part(addon)
        except ra.ReleaseError as error:
            return result(kind, FAILED, str(error))

    def row(self, root, name, releases, held=(), mode=WHAT_IS_DUE, answer="", about=""):
        """The AddOn's row of the table: {"addon", "version", "beta", "release", "results"}."""
        addon = AddOn(root, name, releases)
        row = {"addon": name, "version": addon.version, "beta": addon.beta or "", "release": addon.release or ""}
        try:
            row["results"] = self.results(addon, name in held, mode, answer, about)
        except ra.ReleaseError as error:
            row["results"] = [result("", FAILED, str(error))]
        return row


def result(kind, status, why):
    return {"kind": kind, "status": status, "why": why, "tag": "", "sha": "", "promotes": ""}


def truth(value):
    return (value or "").lower() == "true"


def utc(now):
    return now or datetime.datetime.now(datetime.timezone.utc)


def button(env):
    """(the type, the answer) of a run; the daily run gives neither."""
    mode = env.get("MODE") or WHAT_IS_DUE
    if mode not in (WHAT_IS_DUE, BETA_NOW, RELEASE_NOW):
        raise ra.ReleaseError("%r is no type: use one of %s" % (mode, ", ".join((WHAT_IS_DUE, BETA_NOW, RELEASE_NOW))))
    answer = env.get("ANSWER") or ""
    return mode, answer if answer in (ra.ANSWER_THERE, ra.ANSWER_NOT_THERE) else ""


def answered_tag(env):
    """The tag an answer is about, when he gave one in place of the AddOn's folder, else ""."""
    wanted = (env.get("ADDON") or "").strip()
    return wanted if button(env)[1] and ra.TAG_RE.match(wanted) else ""


def chosen_addons(root, env):
    addons = all_addons(root)
    wanted = answered_tag(env)
    wanted = ra.TAG_RE.match(wanted).group("addon") if wanted else (env.get("ADDON") or "all").strip()
    chosen = addons if wanted.lower() == "all" else [addon for addon in addons if addon.lower() == wanted.lower()]
    if not chosen:
        raise ra.ReleaseError("%r is no AddOn folder of addons/: use one of %s, or all" % (wanted, ", ".join(addons)))
    return chosen


def output(env, **values):
    if env.get("GITHUB_OUTPUT"):
        with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as handle:
            for key, value in values.items():
                handle.write("%s=%s\n" % (key, value))


def plan(root, env, github, now=None):
    """The rows of every AddOn, with the tags to send handed to the workflow (none when it only shows)."""
    chosen, held = chosen_addons(root, env), parse_hold(env.get("RELEASE_HOLD"), all_addons(root))
    mode, answer = button(env)
    show_only = truth(env.get("SHOW_ONLY"))
    if answer and len(chosen) != 1:
        raise ra.ReleaseError("the answer \"%s\" is about one AddOn: name it" % answer)
    if not show_only and env.get("GITHUB_REF") != MASTER:
        raise ra.ReleaseError("releases go out from master only: choose the branch master, or only show what is due")
    releases = github.releases()
    decision = Decision(github, env.get("GITHUB_SHA", ""), utc(now))
    rows = [decision.row(root, addon, releases, held, mode, answer, answered_tag(env)) for addon in chosen]
    print(table(rows))
    # A Release before the Beta of the same AddOn: the jobs run one after the other, and a Beta's changelog starts there
    items = [] if show_only else [{"tag": part["tag"], "sha": part["sha"]} for row in rows for part in row["results"]
                                  if part["status"] == DUE]
    output(env, items=json.dumps(items), rows=json.dumps(rows))
    return rows


def state(root, env, github, code_root=None, now=None):
    """Add the released versions to dist/release.json (the changelog starts after the newest Release), and the
    CurseForge file of the Beta that becomes this Release, or the tag of the Release this Beta becomes; return whether
    to go on."""
    code_root = code_root or ra.ROOT
    info = ra.load_info(code_root)
    releases = github.releases()
    entries = ra.addon_releases(releases, info["addon"])
    info["released"] = ra.released_versions(entries, info["project_id"])
    own = next((entry["state"] for entry in entries if entry["version"] == info["version"]), None)
    go = True
    if truth(env.get("DRY_RUN")):
        if own == "uploaded":
            ra.notice("%s is out already: a real run would do nothing" % info["tag"])
    elif own == "uploaded":
        ra.notice("%s is on CurseForge already: nothing to do" % info["tag"])
        go = False
    elif truth(env.get("AUTOMATIC")):
        mode, answer = button(env)
        # The plan's verdict of Tests stands: this job has the plan's commit
        decision = Decision(github, env.get("GITHUB_SHA", ""), utc(now), tests=False)
        row = decision.row(root, info["addon"], releases, parse_hold(env.get("RELEASE_HOLD"), all_addons(root)), mode, answer,
                           info["tag"] if answer else "")
        still = next((part for part in row["results"] if part["status"] == DUE and part["tag"] == info["tag"]
                      and part["sha"] == env.get("CODE_SHA")), None)
        # An old run started again has an old changelog: whether the version was replaced since, master says
        path = "addons/%s/CHANGELOG.md" % info["addon"]
        replaced = info["release_type"] == "release" and answer != ra.ANSWER_THERE and ra.replaced_by(
            info["version"], ra.changelog_sections(github.text(path, "master"), path))
        if still is None or replaced:
            why = "replaced by %s" % replaced if replaced else "; ".join(describe(part) for part in row["results"])
            ra.notice("%s is no longer due (%s): nothing goes out" % (info["tag"], why))
            go = False
        else:
            info["promotes"] = still["promotes"]
    if go and info["release_type"] == "beta" and AddOn(root, info["addon"], releases).release:
        # Never before the first Release, whose tag is his to push
        info["release_tag"] = "%s-v%s" % (info["addon"], ra.VERSION_RE.match(info["version"]).group("base"))
    ra.save_info(code_root, info)
    output(env, go="true" if go else "false")
    return go


def review_warnings(root, addons, releases, now, public_opener=None):
    """A warning line for every AddOn whose newest Release or Beta CurseForge's public list still lacks after DAYS days.
    The list is not documented, so one that cannot be read is only noted."""
    lines = []
    for name in addons:
        addon = AddOn(root, name, releases)
        out = [entry for entry in addon.entries if entry["state"] == "uploaded" and entry["kind"] != "alpha"]
        if not addon.project_id or not out:
            continue
        try:
            listed = ra.public_files(addon.project_id, public_opener)
        except ra.ReleaseError as error:
            ra.notice("%s. Whether its files are approved was not checked" % error)
            continue
        shown = {"release": [], "beta": []}
        for file_name, _, kind in listed:
            # Every form of ra.zip_names(): what a file is says its type, not its name
            match = re.match("^" + re.escape(name) + "-(" + ra.VERSION + r")(?:-release)?\.zip$", file_name)
            if match:
                key = ra.base_key(match.group(1))
                shown["beta"].append(key)  # a version that is there at all is approved
                if kind == "release":
                    shown["release"].append(key)
        # An older version than the newest one listed was followed, not forgotten
        late = [entry["version"] for entry in out
                if sent_at(entry) and now - sent_at(entry) > datetime.timedelta(days=DAYS)
                and ra.base_key(entry["version"]) > max(shown[entry["kind"]], default=ra.version_key("0"))]
        if late:
            lines.append("%s %s: out for more than %d days and still not in CurseForge's public list%s. Look at the Files "
                         "tab of project %s in the authors console" % (
                             name, ", ".join(sorted(late, key=ra.version_key)), DAYS,
                             " as a Release" if any("-" not in version for version in late) else "", addon.project_id))
    return lines


def describe(part):
    return "%s%s, %s" % (part["kind"] + " " if part["kind"] else "", part["status"], part["why"])


def table(rows):
    def cell(text):
        return str(text or "-").replace("|", "\\|").replace("\n", " ")

    lines = ["| AddOn | Version on master | Last Beta | Last Release | Result |", "| --- | --- | --- | --- | --- |"]
    for row in rows:
        parts = []
        for part in row["results"]:
            status = part["status"] if part["status"] == NOT_DUE else "**%s**" % part["status"]
            parts.append("%s%s: %s" % (part["kind"] + " " if part["kind"] else "", status, cell(part["why"])))
        lines.append("| %s | %s | %s | %s | %s |" % (cell(row["addon"]), cell(row["version"]), cell(row["beta"]),
                                                     cell(row["release"]), "<br>".join(parts)))
    return "\n".join(lines)


def report(root, env, github, public_opener=None, now=None):
    """Write the run's table; return the rows with what became of the due versions."""
    held = parse_hold(env.get("RELEASE_HOLD"), all_addons(root))
    show_only = truth(env.get("SHOW_ONLY"))
    rows = json.loads(env["ROWS"])
    for row in rows:
        for part in row["results"]:
            if part["status"] != DUE or show_only:
                continue
            release = github.release(part["tag"])
            how, detail = ra.release_state(release) if release else (None, "")
            if how == "uploaded":
                file_id = detail.split(" ")[0]
                part.update(status=OUT, why=part["why"] + (", CurseForge file " + file_id if file_id.isdigit() else ""))
            elif row["addon"] in held:
                part.update(status=ON_HOLD, why="RELEASE_HOLD")
            else:
                part.update(status=FAILED, why="%s: %s, see its job in this run" % (
                    part["why"], "it is unclear whether it reached CurseForge" if how == "started" else "it did not go out"))
    warnings = review_warnings(root, chosen_addons(root, env), github.releases(), utc(now), public_opener)
    text = ["## Due releases" + (" (only shown, nothing went out)" if show_only else ""), "", table(rows), ""]
    if held:
        text += ["On hold (repository variable `RELEASE_HOLD`): " + ", ".join(sorted(held)), ""]
    for line in warnings:
        ra.warning(line)
        text += ["Warning: " + line, ""]
    text = "\n".join(text)
    print(text)
    if env.get("GITHUB_STEP_SUMMARY"):
        with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as handle:
            handle.write(text)
    return rows


def main(argv=None, root=MASTER_ROOT, env=None, github=None, public_opener=None, now=None, code_root=None):
    argv = sys.argv[1:] if argv is None else argv
    env = os.environ if env is None else env
    github = github or ra.GitHub(env.get("GITHUB_REPOSITORY", ""), env.get("GH_TOKEN", ""))
    command = argv[0] if argv else ""
    try:
        if command == "plan":
            plan(root, env, github, now)
        elif command == "state":
            state(root, env, github, code_root, now)
        elif command == "report":
            failed = [(row, part) for row in report(root, env, github, public_opener, now) for part in row["results"]
                      if part["status"] == FAILED]
            for row, part in failed:
                ra.annotate("error", "%s: %s" % (row["addon"], part["why"]))
            return 1 if failed else 0
        else:
            raise ra.ReleaseError("usage: release_due.py plan|state|report")
        return 0
    except ra.ReleaseError as error:
        ra.annotate("error", error)
        return 1


if __name__ == "__main__":
    sys.exit(main())
