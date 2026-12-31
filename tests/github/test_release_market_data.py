#!/usr/bin/env python3
"""The data AddOn "Forever Free Market [Market Data]" (.github/scripts/release_market_data.py, the "Market Data"
workflow, FRV-818): what the zip holds and that lua5.1 loads it, which houses it takes, every failing step stopping
before an upload, and the workflow. The feed server and CurseForge are faked. Standard library and lua5.1 only; run from
anywhere (tests/run.sh)."""
import contextlib
import importlib.util
import io
import json
import os
import re
import shutil
import sys
import tempfile
import unittest
import urllib.error
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "market-data.yml")
SPEC = importlib.util.spec_from_file_location(
    "release_market_data", os.path.join(ROOT, ".github", "scripts", "release_market_data.py"))
md = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(md)

DAY = 86400
TODAY = 1767225600 + 360 * DAY          # 2026-12-27 00:00 UTC, day 360 of FM.EPOCH
NOW = TODAY + 10 * 3600 + 5 * 60
NEWEST = TODAY + 9 * 3600
PACKS_TOKEN, CURSE_TOKEN = "packs-token-" + "p" * 24, "curse-token-" + "c" * 24


def pack_text(region, house, t=NEWEST, days=7, generated=None, faction="Alliance", item="25|2s,1,5|3,,5|2s,2s,1"):
    day = (t - 1767225600) // DAY
    return ("v=1|region=%s|house=%d|faction=%s|name=%s Auction House|rulesets=1,2|generated=%d|t=%d|day=%d|days=%d|items=1|"
            "source=Blizzard Battle.net API\n%s\n" % (region, house, faction, faction, generated or t + 60, t, day, days, item))


class Server:
    """GET /v1/packs and /v1/pack of 24 houses in four regions"""

    def __init__(self):
        self.packs = {(region, house): pack_text(region, house)
                      for region in ("us", "eu", "kr", "tw") for house in range(110, 116)}
        self.listed = {key: {"region": key[0], "house": key[1], "latest": NEWEST, "meta": {},
                             "pack": {"t": NEWEST, "generated": NEWEST + 60, "items": 1, "bytes": 1}} for key in self.packs}
        self.listed[("eu", 110)].update(latest=None, meta=None)  # the configured house
        self.failures = {}  # path: errors it answers with before the real answer
        self.asked = []

    def old(self, key, pack_t, latest):
        self.listed[key]["pack"]["t"], self.listed[key]["latest"] = pack_t, latest

    def get(self, url, token):
        assert url.startswith("https://market.matejkadlec.cz/v1/"), url
        path = url[len("https://market.matejkadlec.cz"):]
        self.asked.append(path)
        if token != PACKS_TOKEN:
            raise RuntimeError("%s: HTTP 401 Unauthorized" % path)
        if self.failures.get(path):
            raise self.failures[path].pop(0)
        if path == "/v1/packs":
            return {"packs": list(self.listed.values())}
        region, house = re.fullmatch(r"/v1/pack\?region=(\w+)&house=(\d+)", path).groups()
        return {"region": region, "house": int(house), "t": NEWEST, "generated": NEWEST + 60,
                "pack": self.packs[(region, int(house))]}


class CurseForge:
    """The upload API: the game versions, and the uploads it got"""

    def __init__(self, status=200, answer=b'{"id": 777}'):
        self.status, self.answer, self.uploads = status, answer, []

    def __call__(self, request, timeout=None):
        assert request.get_header("X-api-token") == CURSE_TOKEN
        if request.full_url.endswith("/game/wow/versions"):
            return self.response(json.dumps([{"id": 9, "name": "1.60.1", "gameVersionTypeID": 88568}]).encode())
        self.uploads.append((request.full_url, request.data))
        if self.status != 200:
            raise urllib.error.HTTPError(request.full_url, self.status, "refused", {}, io.BytesIO(b"no"))
        return self.response(self.answer)

    @staticmethod
    def response(body):
        class Response(io.BytesIO):
            status = 200
        return Response(body)


class Case(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="market-data-test-")
        self.addCleanup(shutil.rmtree, self.root)
        os.makedirs(os.path.join(self.root, "addons", "ForeverFreeMarket"))
        with open(os.path.join(self.root, "addons", "ForeverFreeMarket", "ForeverFreeMarket.toc"), "w") as handle:
            handle.write("## Interface: 16001\n## Version: 1.0.0\n")
        with open(os.path.join(self.root, "LICENSE"), "w") as handle:
            handle.write("All Rights Reserved\n")
        self.server, self.curse, self.output = Server(), CurseForge(), ""

    def step(self, command, now=NOW, **env):
        env = {"FEED_PACKS_TOKEN": PACKS_TOKEN, "CURSEFORGE_API_TOKEN": CURSE_TOKEN, **env}
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = md.main([command], root=self.root, env=env, now=now, get=self.server.get, opener=self.curse,
                           sleep=lambda seconds: None)
        self.output = out.getvalue()
        self.assertNotIn(PACKS_TOKEN, self.output)
        self.assertNotIn(CURSE_TOKEN, self.output)
        return code

    def run_all(self, **env):
        """The workflow's steps: each only after the one before; the name of the one that failed, or None"""
        for command in ("build", "check", "metadata", "upload"):
            if command == "upload" and env.get("UPLOAD") != "true":
                continue
            if self.step(command, **env) != 0:
                return command
        return None

    def refused(self, step, words, **env):
        """The run ends in this step with these words, and nothing was uploaded"""
        self.assertEqual(self.run_all(UPLOAD="true", **env), step, self.output)
        self.assertIn("::error::", self.output)
        self.assertIn(words, self.output)
        self.assertEqual(self.curse.uploads, [])

    def zip_path(self):
        folder = os.path.join(self.root, "dist", "market-data")
        return os.path.join(folder, next(name for name in os.listdir(folder) if name.endswith(".zip")))

    def zipped(self):
        with zipfile.ZipFile(self.zip_path()) as archive:
            return {name: archive.read(name).decode("utf-8") for name in archive.namelist()}


class ZipTests(Case):
    def test_a_folder_per_region_and_the_index(self):
        self.assertIsNone(self.run_all(), self.output)
        files = self.zipped()
        self.assertEqual({name.split("/")[0] for name in files},
                         {"ForeverFreeMarket_MarketData"} | {"ForeverFreeMarket_MarketData_" + r for r in ("US", "EU", "KR", "TW")})
        self.assertEqual({name for name in files if name.startswith("ForeverFreeMarket_MarketData/")},
                         {"ForeverFreeMarket_MarketData/" + n for n in
                          ("", "ForeverFreeMarket_MarketData.toc", "Index.lua", "README.md", "LICENSE")})
        eu = "ForeverFreeMarket_MarketData_EU/"
        self.assertEqual(files[eu + "eu-110.lua"],
                         'ForeverFreeMarketMarketData.packs["eu-110"] = [==[\n%s]==]\n' % self.server.packs[("eu", 110)])
        self.assertEqual(os.path.basename(self.zip_path()), "ForeverFreeMarket_MarketData-2026.12.27.1005.zip")

    def test_the_toc_files(self):
        self.step("build")
        files = self.zipped()
        for name, dependencies, listed in (
                ("ForeverFreeMarket_MarketData", "ForeverFreeMarket", ["Index.lua"]),
                ("ForeverFreeMarket_MarketData_EU", "ForeverFreeMarket, ForeverFreeMarket_MarketData",
                 ["eu-%d.lua" % house for house in range(110, 116)])):
            path = os.path.join(self.root, "test.toc")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(files["%s/%s.toc" % (name, name)])
            toc = md.ra.read_toc(path)
            self.assertEqual({key: toc[key] for key in ("Interface", "Version", "X-Curse-Project-ID", "LoadOnDemand",
                                                        "Dependencies", "Group", "X-License", "X-Data-Source")},
                             {"Interface": "16001", "Version": "2026.12.27.1005", "X-Curse-Project-ID": "1906897",
                              "LoadOnDemand": "1", "Dependencies": dependencies, "Group": "ForeverFreeMarket",
                              "X-License": "All Rights Reserved", "X-Data-Source": "Blizzard Battle.net API"})
            self.assertEqual(md.ra.toc_file_list(path), listed)
        self.assertEqual(md.ra.clean_title(toc["Title"]), "Forever Free Market [Market Data EU]")

    def test_it_stands_beside_the_maintainers_feed(self):
        self.step("build")
        files = self.zipped()
        self.assertFalse([name for name in files if name.startswith(md.feed.FEED_ADDON)])
        self.assertFalse([name for name, text in files.items() if "ForeverMarketFeedData" in text])

    def test_what_a_player_and_the_maintainer_read(self):
        self.assertIsNone(self.run_all(GITHUB_STEP_SUMMARY=os.path.join(self.root, "summary"),
                                       GITHUB_OUTPUT=os.path.join(self.root, "output")))
        with open(os.path.join(self.root, "summary"), encoding="utf-8") as handle:
            summary = handle.read()
        self.assertIn("dry run", summary)
        self.assertIn("24 (EU 6, KR 6, TW 6, US 6)", summary)
        self.assertIn("before 2027-01-19", summary)  # its oldest day, 20 December, and 30 days
        with open(os.path.join(self.root, "output"), encoding="utf-8") as handle:
            self.assertIn("zip=dist/market-data/ForeverFreeMarket_MarketData-2026.12.27.1005.zip\n", handle.read())
        with open(os.path.join(self.root, "dist", "market-data", "curseforge.json"), encoding="utf-8") as handle:
            metadata = json.load(handle)
        self.assertEqual((metadata["releaseType"], metadata["gameVersions"], metadata["displayName"]),
                         ("alpha", [9], "Forever Free Market [Market Data] 2026.12.27.1005"))
        self.assertIn("as of 2026-12-27 09:00 UTC", metadata["changelog"])
        self.assertIn("Source: Blizzard Battle.net API", metadata["changelog"])
        self.assertIn("This is an Alpha", metadata["changelog"])


class HousesTests(Case):
    def taken(self):
        self.assertEqual(self.step("build"), 0, self.output)
        return set(re.findall(r"/(\w\w-\d+)\.lua", "\n".join(self.zipped())))

    def test_a_house_that_is_gone_is_left_out(self):
        self.server.old(("us", 111), NEWEST - 3 * DAY, NEWEST - 3 * DAY)
        self.server.listed[("us", 112)].update(latest=NEWEST - 3 * DAY, pack=None)
        taken = self.taken()
        self.assertEqual(len(taken), 22)
        self.assertFalse(taken & {"us-111", "us-112"})
        self.assertIn("::warning::us-111 has had no snapshot since", self.output)
        self.assertIn("::warning::us-112 has had no snapshot since", self.output)
        self.assertEqual(self.step("check"), 0, self.output)

    def test_a_short_outage_is_waited_out(self):
        self.server.failures = {"/v1/packs": [RuntimeError("HTTP 503")],
                                "/v1/pack?region=eu&house=110": [TimeoutError(), ValueError("no JSON")]}
        self.assertEqual(len(self.taken()), 24)


class StopTests(Case):
    """Whatever fails, nothing is uploaded: the last good file stays"""

    def test_the_server_does_not_answer(self):
        self.server.failures = {"/v1/packs": [OSError("down")] * 3}
        self.refused("build", "did not answer /v1/packs")

    def test_one_pack_does_not_come(self):
        self.server.failures = {"/v1/pack?region=kr&house=113": [RuntimeError("HTTP 500")] * 3}
        self.refused("build", "did not answer /v1/pack:")

    def test_tokens(self):
        self.refused("build", "FEED_PACKS_TOKEN is missing", FEED_PACKS_TOKEN="")
        self.refused("build", "refused FEED_PACKS_TOKEN", FEED_PACKS_TOKEN="another")
        self.assertEqual(len(self.server.asked), 1)  # a refused token is not tried again
        self.refused("metadata", "CURSEFORGE_API_TOKEN is missing", CURSEFORGE_API_TOKEN="")

    def test_a_pack_that_fails_its_check(self):
        good = self.server.packs[("tw", 112)]
        for broken, words in ((good[:-3], "cut short"), (good.replace("25|", "25]==]|"), "unexpected line"),
                              (good.replace("v=1|", "v=2|"), "version 1"), (good.replace("house=112", "house=113"), "tw-113 for tw-112"),
                              (pack_text("tw", 112, days=30), "older than 30 days")):
            self.server.packs[("tw", 112)] = broken
            self.refused("build", words)

    def test_an_old_pack_of_a_house_that_goes_on(self):
        self.server.old(("us", 111), NEWEST - 3 * DAY, NEWEST)
        self.refused("build", "no new one")
        self.server = Server()
        self.server.old(("eu", 110), NEWEST - 3 * DAY, None)  # the configured house has no time in the list
        self.refused("build", "eu-110")

    def test_a_house_that_goes_on_without_a_pack(self):
        # the server makes one after the first snapshot: it failed, or its old one was deleted after its days
        self.server.listed[("us", 113)]["pack"] = None
        self.refused("build", "us-113 has no pack though")
        self.server = Server()
        for house in range(110, 116):
            self.server.listed[("kr", house)]["pack"] = None
        self.refused("build", "kr-110 has no pack though")
        self.server = Server()
        del self.server.listed[("eu", 110)]  # the configured house is listed only with a pack
        self.refused("build", "configured house has no pack")

    def test_a_region_without_a_new_pack(self):
        for house in range(110, 116):
            self.server.old(("kr", house), NEWEST - 3 * DAY, NEWEST - 3 * DAY)
        self.refused("build", "no house of the region kr")
        for house in range(110, 116):
            self.server.listed[("kr", house)]["pack"] = None
        self.refused("build", "no house of the region kr")

    def test_a_server_that_lost_houses(self):
        self.server.listed = {key: entry for key, entry in self.server.listed.items() if key[1] < 114}
        self.refused("build", "only 16 auction houses")

    def test_an_answer_of_another_shape(self):
        del self.server.listed[("us", 110)]["pack"]
        self.refused("build", "another shape")
        self.server = Server()
        self.server.listed[("us", 110)]["region"] = "../us"
        self.refused("build", "names an auction house")

    def test_packs_too_large_for_one_addon(self):
        limit, md.MAX_TEXT = md.MAX_TEXT, 1000
        try:
            self.refused("build", "the maintainer's choice")
        finally:
            md.MAX_TEXT = limit

    def test_a_zip_that_does_not_load(self):
        def change(name, old, new):
            files = self.zipped()
            self.assertIn(old, files[name])
            files[name] = files[name].replace(old, new)
            md.write_zip(self.zip_path(), {n: text for n, text in files.items() if not n.endswith("/")}, NOW)
        index, pack = "ForeverFreeMarket_MarketData/Index.lua", "ForeverFreeMarket_MarketData_EU/eu-110.lua"
        for name, old, new, words in ((pack, "]==]", "", "luac5.1 -p"), (pack, "eu-110", "eu-999", "does not load"),
                                      (pack, "25|2s", "25|2s,,,,,", "does not come out"),
                                      # one house named twice, so another's pack would never be read
                                      (index, '"eu", house = 110', '"eu", house = 111', "does not fit the pack of eu-111"),
                                      (index, '"eu", house = 110', '"eu", house = 999', "does not load")):
            self.assertEqual(self.step("build"), 0)
            change(name, old, new)
            self.assertEqual(self.step("check"), 1, words)
            self.assertIn(words, self.output)

    def test_curseforge_refuses(self):
        for curse, words in ((CurseForge(403), "refused the token"), (CurseForge(404), "no project 1906897"),
                             (CurseForge(500), "HTTP 500"), (CurseForge(answer=b"{}"), "without a file ID")):
            self.curse = curse
            self.assertEqual(self.run_all(UPLOAD="true"), "upload")
            self.assertIn(words, self.output)
            self.assertEqual(len(curse.uploads), 1)  # never sent twice: the next run makes a newer file

    def test_an_unknown_type(self):
        self.refused("build", "no release type", RELEASE_TYPE="final")


class UploadTests(Case):
    def test_the_zip_and_its_type_reach_the_project(self):
        self.assertIsNone(self.run_all(UPLOAD="true", RELEASE_TYPE="beta"), self.output)
        self.assertIn("as file 777 (beta)", self.output)
        (url, body), = self.curse.uploads
        self.assertTrue(url.endswith("/projects/1906897/upload-file"), url)
        self.assertIn(b'"releaseType": "beta"', body)
        with open(self.zip_path(), "rb") as handle:
            self.assertIn(handle.read(), body)

    def test_a_release_as_the_schedule_uploads_it(self):
        self.assertIsNone(self.run_all(UPLOAD="true", RELEASE_TYPE="release"), self.output)
        (_, body), = self.curse.uploads
        self.assertIn(b'"releaseType": "release"', body)
        self.assertNotIn(b"Alpha", body)

    def test_a_dry_run_uploads_nothing(self):
        for upload in ("", "false"):
            self.assertIsNone(self.run_all(UPLOAD=upload))
            self.assertEqual(self.step("upload", UPLOAD=upload), 1)
        self.assertIsNone(self.run_all(CURSEFORGE_API_TOKEN=""))
        self.assertEqual(self.curse.uploads, [])


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        with open(WORKFLOW, encoding="utf-8") as handle:
            self.text = handle.read()

    def test_the_steps_in_order(self):
        order = [self.text.index("release_market_data.py " + command) for command in ("build", "check", "metadata", "upload")]
        self.assertEqual(order, sorted(order))
        self.assertLess(self.text.index("actions/upload-artifact"), order[-1])
        self.assertNotIn("continue-on-error", self.text)
        self.assertNotIn("always()", self.text)

    def test_the_schedule_uploads_a_release_2_to_4_times_a_day(self):
        crons = re.findall(r"(?m)^    - cron: '(.*)'$", self.text)
        self.assertEqual(len(crons), 1)
        minute, hours, *days = crons[0].split(" ")
        self.assertEqual(days, ["*", "*", "*"])
        self.assertRegex(minute, r"^\d+$")
        self.assertRegex(hours, r"^\d+(,\d+)*$")
        self.assertTrue(2 <= len(set(hours.split(","))) <= 4, hours)
        # inputs are empty in a scheduled run
        self.assertIn("      UPLOAD: ${{ github.event_name == 'schedule' || inputs.upload == true }}\n", self.text)
        self.assertIn("      RELEASE_TYPE: ${{ github.event_name == 'schedule' && 'release' || inputs.type }}\n", self.text)

    def test_only_the_schedule_and_his_button_upload(self):
        head = self.text[:self.text.index("\njobs:")]
        triggers = head[head.index("\non:\n"):head.index("\npermissions:")]
        self.assertEqual(re.findall(r"(?m)^  (\w+):", triggers), ["schedule", "workflow_dispatch"])
        self.assertRegex(head, r"upload:\n        description: .*\n        default: false\n")
        self.assertRegex(head, r"default: alpha\n")
        self.assertRegex(self.text, r"- name: Upload to CurseForge\n        if: env.UPLOAD == 'true'\n")
        self.assertIn("github.ref != 'refs/heads/master'", self.text)

    def test_each_token_only_in_its_steps(self):
        self.assertEqual(self.text.count("secrets.FEED_PACKS_TOKEN"), 1)
        self.assertEqual(self.text.count("secrets.CURSEFORGE_API_TOKEN"), 2)
        self.assertNotIn("FEED_API_TOKEN", self.text)

    def test_every_action_is_pinned_to_a_commit(self):
        for action in re.findall(r"uses: (\S+)", self.text):
            self.assertRegex(action, r"^[\w./-]+@[0-9a-f]{40}$")


if __name__ == "__main__":
    unittest.main()
