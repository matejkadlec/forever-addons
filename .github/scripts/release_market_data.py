#!/usr/bin/env python3
"""Builds the data AddOn "Forever Free Market [Market Data]" from the feed server's Market Data packs and uploads it to
CurseForge (FRV-818): the "Market Data" workflow (.github/workflows/market-data.yml) runs it. The maintainer's guide is
docs/releasing.md, the packs' format and how the AddOn hands them over is in services/forever-market-feed/README.md.

Subcommands, run by the workflow in this order; what they make lies in dist/market-data/:
  build     fetches every auction house's pack (FEED_PACKS_TOKEN), checks each with the format's own check and writes
            the zip; anything that is missing or wrong stops the run, so a zip always holds every house
            the server collects
  check     luac5.1 -p on every Lua file of the zip, then loads them as the game does and compares what came out
  metadata  the changelog and the CurseForge game version of the upload; without CURSEFORGE_API_TOKEN a dry run goes on
  upload    sends the zip to the CurseForge project; refused in a dry run (UPLOAD is not "true")

The AddOn is no folder of addons/: nothing of it is in the repository. It has a small index and a load-on-demand folder
per region, because a player needs one house, and the game loads a folder whole. Neither token is ever printed.
Standard library only; tested by tests/github/test_release_market_data.py (tests/run.sh).
"""

import http.client
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.parse
import zipfile
from datetime import datetime, timezone

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "services", "forever-market-feed"))
import feed  # noqa: E402
import release_addon as ra  # noqa: E402

SERVER = "https://market.matejkadlec.cz"
PROJECT_ID = "1906897"  # the maintainer's CurseForge project (FRV-818)
MAIN_ADDON = "ForeverFreeMarket"
ADDON = "ForeverFreeMarket_MarketData"
GLOBAL = "ForeverFreeMarketMarketData"  # the one global of the AddOn; its reader takes it away again
INDEX_VERSION = 1
DIST = os.path.join("dist", "market-data")
RELEASE_TYPES = ("alpha", "beta", "release")

# The server makes a pack every 3 hours: one older than this has stopped
FRESH_SECONDS = 24 * 3600
# A server that has just begun again knows few houses; 36 had auctions in December 2026
MIN_HOUSES = 20
# All packs of a full week are 21 MB of text (measured on 31 December 2026; the feed's README, Budget): over this limit,
# one AddOn for every region is the wrong shape, and what to do instead is the maintainer's choice
MAX_TEXT = 25_000_000
ATTEMPTS = 3

REGION_RE = re.compile(r"^[a-z]{2}$")

TOC = """## Interface: {interface}
## Title: |cFFFF8000Forever|r Free Market |cFF69CCF0[Market Data{suffix}]|r
## Notes: {notes}
## Category: Jim's Forever AddOns
## Group: ForeverFreeMarket
## IconTexture: Interface\\Icons\\INV_Misc_Coin_02
## Author: Matej Kadlec (https://github.com/matejkadlec)
## Version: {version}
## X-License: All Rights Reserved
## X-Data-Source: {source}
## X-Repository: https://github.com/matejkadlec/forever-addons
## X-Curse-Project-ID: {project}
## Dependencies: {dependencies}
## LoadOnDemand: 1

{files}
"""

README = """# Forever Free Market [Market Data]

Auction house prices for [Forever Free Market](https://github.com/matejkadlec/forever-addons), so that it knows the
prices of the last week on the first day you use it. It does nothing by itself: Forever Free Market loads the part of
your region when it needs it.

- **What is in it:** for every auction house of WoW: Forever that has auctions, the newest prices, the usual price of
  the last 72 hours and the prices of the last days. `{addon}` is the index, `{addon}_EU` and the others hold one region
  each
- **Where it comes from:** Blizzard's public Battle.net API, the source of all its auction data. The data is
  Blizzard Entertainment's
- **Nothing of any player is in it:** no name, no character, no auction's seller, and it sends nothing anywhere
- **Keep it up to date:** old prices mislead, so let the CurseForge app update it

Bugs and ideas: https://github.com/matejkadlec/forever-addons/issues
"""

# Loads the AddOn's files in the order of their .toc files, the index first, and writes out what a reader finds
LOADER = """
for i = 1, #arg do dofile(arg[i]) end
local data = %s
assert(data.v == %d and data.source == %s)
local n = 0
for _ in pairs(data.packs) do n = n + 1 end
assert(n == #data.houses, "the index and the packs differ")
for _, h in ipairs(data.houses) do
    local pack = data.packs[h.region .. "-" .. h.house]
    io.write(h.region, " ", h.house, " ", h.addon, " ", h.t, " ", #pack, "\\n", pack)
end
"""


def key_of(house):
    return "%s-%d" % (house["region"], house["house"])


def addon_of(region):
    """The load-on-demand AddOn with a region's packs"""
    return "%s_%s" % (ADDON, region.upper())


def utc(seconds, form="%Y-%m-%d %H:%M UTC"):
    return datetime.fromtimestamp(seconds, timezone.utc).strftime(form)


def ask(path, token, get=feed.http_json, sleep=time.sleep):
    """One answer of the server's API; a short outage is waited out"""
    for attempt in range(1, ATTEMPTS + 1):
        try:
            return get(SERVER + path, token)
        except (RuntimeError, OSError, ValueError, http.client.HTTPException) as error:
            if "HTTP 401" in str(error):
                raise ra.ReleaseError("the feed server refused FEED_PACKS_TOKEN: the repository secret and the server's "
                                      "api.env must hold the same token (docs/releasing.md, Market Data)")
            if attempt == ATTEMPTS:
                raise ra.ReleaseError("the feed server did not answer %s: %s" % (path.split("?")[0], error))
            sleep(5 * attempt)


def houses_to_take(entries, now):
    """The (region, house) of every pack the AddOn gets, sorted, from GET /v1/packs; what is left out gets a line in the
    run. ReleaseError when a pack that should be there is not: the last good file stays then. The server makes a pack
    right after a house's first snapshot, so a house that is still collected and has none has one that failed"""
    taken, regions = [], {}
    for entry in entries:
        region, house, pack = entry["region"], entry["house"], entry["pack"]
        if not (isinstance(region, str) and REGION_RE.fullmatch(region) and type(house) is int and house > 0):
            raise ra.ReleaseError("the feed server names an auction house %r-%r" % (region, house))
        regions.setdefault(region, 0)
        if pack and now - pack["t"] <= FRESH_SECONDS:
            regions[region] += 1
            taken.append((region, house))
        elif entry["latest"] is None or now - entry["latest"] <= FRESH_SECONDS:
            # its snapshots go on (the configured house, whose time is not listed, always counts as one that goes on)
            raise ra.ReleaseError("%s-%d has %s though the house is still collected: the server's log says why it makes "
                                  "no new one" % (region, house, "a pack from " + utc(pack["t"]) if pack else "no pack"))
        else:
            ra.warning("%s-%d has had no snapshot since %s, so the house is gone: left out"
                       % (region, house, utc(entry["latest"])))
    if not any(entry["latest"] is None for entry in entries):
        # the server lists its configured house only while it has a pack, and it alone without a time
        raise ra.ReleaseError("the server's configured house has no pack: the server's log says why")
    for region, fresh in sorted(regions.items()):
        if not fresh:
            raise ra.ReleaseError("no house of the region %s has a new pack: the server does not collect it" % region)
    if len(set(taken)) != len(taken):
        raise ra.ReleaseError("the feed server names an auction house twice")
    if len(taken) < MIN_HOUSES:
        raise ra.ReleaseError("the feed server has packs of only %d auction houses (at least %d are expected): it has "
                              "just begun again, or it lost houses" % (len(taken), MIN_HOUSES))
    return sorted(taken)


def fetch_packs(token, now, get=feed.http_json, sleep=time.sleep):
    """Every house's pack, checked: [{"region", "house", "faction", "name", "t", "from", "pack"}], sorted. from: the
    start of its oldest day"""
    packs = []
    try:
        for region, house in houses_to_take(ask("/v1/packs", token, get, sleep)["packs"], now):
            query = urllib.parse.urlencode({"region": region, "house": house})
            text = ask("/v1/pack?" + query, token, get, sleep)["pack"]
            try:
                head = feed.check_pack(text, now)["head"]
            except ValueError as error:
                raise ra.ReleaseError("the pack of %s-%d fails the format's check: %s" % (region, house, error))
            if (head["region"], head["house"]) != (region, house):
                raise ra.ReleaseError("the server sent the pack of %s-%d for %s-%d"
                                      % (head["region"], head["house"], region, house))
            packs.append({"region": region, "house": house, "faction": head["faction"], "name": head["name"],
                          "t": head["t"], "from": feed.FM_EPOCH + (head["day"] - head["days"]) * 86400, "pack": text})
    except (KeyError, TypeError, AttributeError) as error:
        raise ra.ReleaseError("the feed server's answer has another shape than expected (%s: %s)"
                              % (type(error).__name__, error))
    size = sum(len(pack["pack"]) for pack in packs)
    if size > MAX_TEXT:
        by_region = {}
        for pack in packs:
            by_region[pack["region"]] = by_region.get(pack["region"], 0) + len(pack["pack"])
        raise ra.ReleaseError("the packs of %d houses are %d bytes of text, over the %d one AddOn may have (%s): one "
                              "AddOn per region, or fewer days, is the maintainer's choice"
                              % (len(packs), size, MAX_TEXT, ", ".join("%s %d" % part for part in sorted(by_region.items()))))
    return packs


def render_index(packs, generated):
    lines = ["-- Written by forever-addons/.github/scripts/release_market_data.py. Do not edit.",
             "%s = {" % GLOBAL,
             "    v = %d, generated = %d, source = %s," % (INDEX_VERSION, generated, feed.lua_string(feed.PACK_SOURCE)),
             "    houses = {"]
    for pack in packs:
        lines.append("        { region = %s, house = %d, faction = %s, name = %s, t = %d, addon = %s },"
                     % (feed.lua_string(pack["region"]), pack["house"], feed.lua_string(pack["faction"]),
                        feed.lua_string(pack["name"]), pack["t"], feed.lua_string(addon_of(pack["region"]))))
    return "\n".join(lines + ["    },", "    packs = {},", "}"]) + "\n"


def render_pack(pack):
    """check_pack passed no bracket, so nothing in the text can end the long string; Lua drops its first line break"""
    return '%s.packs["%s"] = [==[\n%s]==]\n' % (GLOBAL, key_of(pack), pack["pack"])


def addon_files(packs, generated, interface, version, licence):
    """{path in the zip: text}: the index AddOn, then one AddOn per region"""
    def toc(notes, dependencies, files, suffix=""):
        return TOC.format(interface=interface, suffix=suffix, notes=notes, version=version, source=feed.PACK_SOURCE,
                          project=PROJECT_ID, dependencies=dependencies, files="\n".join(files))

    files = {
        "%s/%s.toc" % (ADDON, ADDON): toc("Auction house prices of the last week for Forever Free Market, which loads "
                                          "them on demand. Source: Blizzard's Battle.net API.", MAIN_ADDON, ["Index.lua"]),
        ADDON + "/Index.lua": render_index(packs, generated),
        ADDON + "/README.md": README.format(addon=ADDON),
        ADDON + "/LICENSE": licence,
    }
    for region in sorted({pack["region"] for pack in packs}):
        own = [pack for pack in packs if pack["region"] == region]
        name = addon_of(region)
        files["%s/%s.toc" % (name, name)] = toc(
            "The auction houses of the region %s for Forever Free Market, which loads them on demand. Source: "
            "Blizzard's Battle.net API." % region.upper(), "%s, %s" % (MAIN_ADDON, ADDON),
            [key_of(pack) + ".lua" for pack in own], " " + region.upper())
        for pack in own:
            files["%s/%s.lua" % (name, key_of(pack))] = render_pack(pack)
    return files


def write_zip(path, files, now):
    """The zip, a folder's entry before its files (as release_addon.py does it)"""
    stamp = time.gmtime(now)[:6]
    folders = set()
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, text in files.items():
            folder = name.split("/")[0] + "/"
            if folder not in folders:
                folders.add(folder)
                entry = zipfile.ZipInfo(folder, stamp)
                entry.external_attr = ra.FOLDER_ATTR
                archive.writestr(entry, b"")
            entry = zipfile.ZipInfo(name, stamp)
            entry.compress_type, entry.external_attr = zipfile.ZIP_DEFLATED, 0o100644 << 16
            archive.writestr(entry, text.encode("utf-8"))


def changelog_of(info):
    lines = ["Auction house prices of %d auction houses (%s), as of %s."
             % (sum(info["regions"].values()),
                ", ".join("%s %d" % (region.upper(), n) for region, n in sorted(info["regions"].items())),
                utc(info["newest"])),
             "", "Source: %s. Nothing of any player is in it." % feed.PACK_SOURCE]
    if info["release_type"] == "alpha":
        lines += ["", "This is an Alpha, a test: the CurseForge app gives it to nobody."]
    return "\n".join(lines)


def build(root, token, release_type, now, get=feed.http_json, sleep=time.sleep):
    """Fetch, check and write the zip; return what the later steps need (dist/market-data/release.json)"""
    if release_type not in RELEASE_TYPES:
        raise ra.ReleaseError("%r is no release type: %s" % (release_type, ", ".join(RELEASE_TYPES)))
    if not token:
        raise ra.ReleaseError("the repository secret FEED_PACKS_TOKEN is missing (docs/releasing.md, Market Data)")
    toc = ra.read_toc(os.path.join(root, "addons", MAIN_ADDON, MAIN_ADDON + ".toc"))
    game_versions = ra.forever_game_versions(toc.get("Interface", ""))
    if not game_versions:
        raise ra.ReleaseError("addons/%s/%s.toc has no WoW: Forever interface" % (MAIN_ADDON, MAIN_ADDON))
    packs = fetch_packs(token, now, get, sleep)
    version = utc(now, "%Y.%m.%d.%H%M")
    with open(os.path.join(root, "LICENSE"), encoding="utf-8") as handle:
        files = addon_files(packs, int(now), toc["Interface"], version, handle.read())
    regions = {}
    for pack in packs:
        regions[pack["region"]] = regions.get(pack["region"], 0) + 1
    info = {
        "addon": ADDON, "version": version, "release_type": release_type, "project_id": PROJECT_ID,
        "display_name": "Forever Free Market [Market Data] " + version,
        "zip": "%s/%s-%s.zip" % (DIST.replace(os.sep, "/"), ADDON, version), "game_versions": game_versions,
        "regions": regions, "newest": max(pack["t"] for pack in packs), "text": sum(len(p["pack"]) for p in packs),
        # Blizzard's terms: no data older than 30 days. The file must be gone from CurseForge by then
        "replace_by": min(pack["from"] for pack in packs) + feed.PACK_MAX_DAYS * 86400,
    }
    os.makedirs(os.path.join(root, DIST), exist_ok=True)
    write_zip(os.path.join(root, info["zip"]), files, now)
    save(root, "release.json", info)
    return info


def check(root, info, run=subprocess.run):
    """Every Lua file of the zip compiles, and what the game would load is what the server sent"""
    with tempfile.TemporaryDirectory() as folder:
        with zipfile.ZipFile(os.path.join(root, info["zip"])) as archive:
            archive.extractall(folder)
        addons = [ADDON] + [addon_of(region) for region in sorted(info["regions"])]
        if sorted(os.listdir(folder)) != sorted(addons):
            raise ra.ReleaseError("the zip has other folders than %s" % ", ".join(addons))
        files = [os.path.join(folder, addon, name) for addon in addons
                 for name in ra.toc_file_list(os.path.join(folder, addon, addon + ".toc"))]
        result = run(["luac5.1", "-p"] + files, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if result.returncode != 0:
            raise ra.ReleaseError("luac5.1 -p: " + result.stdout.decode("utf-8", "replace").strip())
        loader = os.path.join(folder, "load.lua")
        with open(loader, "w", encoding="utf-8") as handle:
            handle.write(LOADER % (GLOBAL, INDEX_VERSION, feed.lua_string(feed.PACK_SOURCE)))
        result = run(["lua5.1", loader] + files, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if result.returncode != 0:
            raise ra.ReleaseError("the AddOn does not load: " + result.stderr.decode("utf-8", "replace").strip())
    out, counted, seen = result.stdout.decode("utf-8"), {}, set()
    while out:
        line, _, out = out.partition("\n")
        region, house, addon, t, size = line.split(" ")
        text, out = out[:int(size)], out[int(size):]
        try:
            head = feed.check_pack(text)["head"]
        except ValueError as error:
            raise ra.ReleaseError("%s-%s does not come out of the AddOn as it went in: %s" % (region, house, error))
        fits = (head["region"], str(head["house"]), str(head["t"]), addon_of(region)) == (region, house, t, addon)
        if not fits or (region, house) in seen:
            raise ra.ReleaseError("the index does not fit the pack of %s-%s" % (region, house))
        seen.add((region, house))
        counted[region] = counted.get(region, 0) + 1
    if counted != info["regions"]:
        raise ra.ReleaseError("the AddOn loads the houses %s, not %s" % (counted, info["regions"]))
    return len(files)


def save(root, name, data):
    with open(os.path.join(root, DIST, name), "w", encoding="utf-8") as handle:
        json.dump(data, handle, indent=2)


def load(root, name):
    with open(os.path.join(root, DIST, name), encoding="utf-8") as handle:
        return json.load(handle)


def summary(info, zip_size, dry_run):
    return "\n".join([
        "### %s (%s%s)" % (info["display_name"], info["release_type"], ", dry run: nothing is uploaded" if dry_run else ""),
        "",
        "- **Auction houses:** %d (%s)" % (sum(info["regions"].values()), ", ".join(
            "%s %d" % (region.upper(), n) for region, n in sorted(info["regions"].items()))),
        "- **Newest prices:** %s" % utc(info["newest"]),
        "- **Size:** %.1f MB of text, %.1f MB as a zip" % (info["text"] / 1e6, zip_size / 1e6),
        "- **On CurseForge, replace or archive it before %s:** its oldest day is 30 days old then, and Blizzard's terms "
        "allow no older data" % utc(info["replace_by"], "%Y-%m-%d"),
    ]) + "\n"


def main(argv=None, root=ROOT, env=None, now=None, get=feed.http_json, opener=None, sleep=time.sleep):
    argv = sys.argv[1:] if argv is None else argv
    env = os.environ if env is None else env
    command = argv[0] if argv else ""
    dry_run = env.get("UPLOAD", "").lower() != "true"
    token = env.get("CURSEFORGE_API_TOKEN", "")
    try:
        if command == "build":
            info = build(root, env.get("FEED_PACKS_TOKEN", ""), env.get("RELEASE_TYPE") or "alpha",
                         time.time() if now is None else now, get, sleep)
            text = summary(info, os.path.getsize(os.path.join(root, info["zip"])), dry_run)
            print(text)
            if env.get("GITHUB_STEP_SUMMARY"):
                with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as handle:
                    handle.write(text)
            if env.get("GITHUB_OUTPUT"):
                with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as handle:
                    handle.write("zip=%s\nname=%s-%s\n" % (info["zip"], ADDON, info["version"]))
            return 0
        if command == "check":
            info = load(root, "release.json")
            print("%d Lua files of %s load, every pack passes the format's check" % (check(root, info), info["zip"]))
            return 0
        if command == "metadata":
            info = load(root, "release.json")
            if not token and not dry_run:
                raise ra.ReleaseError("the repository secret CURSEFORGE_API_TOKEN is missing (docs/releasing.md)")
            if not token:
                ra.notice("No CURSEFORGE_API_TOKEN secret: the dry run skips the game version lookup")
            metadata = ra.curseforge_metadata(info, changelog_of(info), token, **({"opener": opener} if opener else {}))
            save(root, "curseforge.json", metadata)
            print("CurseForge project %s gets this metadata:\n%s" % (PROJECT_ID, json.dumps(metadata, indent=2)))
            return 0
        if command == "upload":
            if dry_run:
                raise ra.ReleaseError("a dry run uploads nothing")
            if not token:
                raise ra.ReleaseError("the repository secret CURSEFORGE_API_TOKEN is missing (docs/releasing.md)")
            info, metadata = load(root, "release.json"), load(root, "curseforge.json")
            if not metadata["gameVersions"]:
                raise ra.ReleaseError("the metadata has no game version: run metadata with the token first")
            with open(os.path.join(root, info["zip"]), "rb") as handle:
                zip_bytes = handle.read()
            file_id = ra.curseforge_upload(info, metadata, zip_bytes, token, **({"opener": opener} if opener else {}))
            ra.notice("Uploaded %s to CurseForge project %s as file %d (%s)"
                      % (os.path.basename(info["zip"]), PROJECT_ID, file_id, info["release_type"]))
            return 0
        raise ra.ReleaseError("usage: release_market_data.py build|check|metadata|upload")
    except ra.ReleaseError as error:
        ra.annotate("error", error)
        return 1


if __name__ == "__main__":
    sys.exit(main())
