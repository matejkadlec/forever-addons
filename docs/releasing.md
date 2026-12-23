# Releasing an AddOn

> **Authority:** how an AddOn of `addons/` gets released: the `Release` workflow ([`.github/workflows/release.yml`](../.github/workflows/release.yml), which runs [`.github/scripts/release_addon.py`](../.github/scripts/release_addon.py)), its one-time setup, a release step by step, and what to check afterwards.
>
> **Maintenance:** update this guide with the workflow and the script; their tests are [`tests/github/test_release_addon.py`](../tests/github/test_release_addon.py) (in `tests/run.sh`).

Releasing is the maintainer's step: agents never push a release tag unless he asks for it ([AGENTS.md, Releases](../AGENTS.md#releases)).

## What a release does

When you push a tag `<AddOnFolder>-v<version>`, for example `ForeverCampFeatures-v1.1.3`, the workflow runs these steps in order. It stops at the first failure, and nothing is uploaded before every check has passed:

1. **The tag against the `.toc`:** `addons/<AddOnFolder>/<AddOnFolder>.toc` must exist (the folder name exactly as it is spelled), and its `## Version:` must be the tag's version. Backports (`backports/`) are not released this way
2. **The checks:** `luac5.1 -p` on every Lua file of the AddOn, then its Lua tests in `tests/<addonfolder>/` (lower case, for example `tests/forevercampfeatures/`) when it has any
3. **The changelog and the zip:** first the changelog text ([The changelog](#the-changelog)): a tag with neither a `CHANGELOG.md` section nor a message stops the run here. Then `<AddOnFolder>-<version>.zip`, with only `<AddOnFolder>/` at its top: the AddOn's files as Git tracks them, its `LICENSE` (or the repository's All Rights Reserved `LICENSE` when its folder has none), its `README.md` and its `CHANGELOG.md`. Nothing else of the repository, not the agent guide files (`AGENTS.md`, `CLAUDE.md`) at the AddOn's top level, and not the developer files its `.toc` names ([What the zip leaves out](#what-the-zip-leaves-out))
4. **The CurseForge game version:** the WoW: Forever game version of the `.toc`'s `## Interface:` (`16001` = `1.60.1`), looked up through the CurseForge API. When CurseForge has no such version, or the token is missing, the run stops here
5. **The GitHub release** of the tag, with the zip and the changelog. When the job runs again, the zip on it is replaced
6. **The CurseForge upload** to the project in the `.toc`'s `## X-Curse-Project-ID:`. An AddOn without that line gets only the GitHub release, with a notice in the run

The CurseForge file has:

- **Display name:** the `.toc` Title without its color codes and the version, `Forever Camp Features 1.1.3`
- **Release type:** `release`. A tag ending in `-beta` or `-alpha` (also `-beta2`, `-beta.2`) sets that type, and its GitHub release is a pre-release. Its `.toc` may hold the full version (`1.2.0-beta`) or only the version it leads to (`1.2.0`)
- **Relations** (FRV-175): the other CurseForge projects the AddOn needs, from its `.toc`: `## X-Curse-Required-Dependencies:` (Required Dependency: the CurseForge app installs it with the AddOn) and `## X-Curse-Optional-Dependencies:` (Optional Dependency), each a comma separated list of project slugs, the end of the project's URL (`curseforge.com/wow/addons/<slug>`, lower case). They go with every upload as the API's `relations` (`{"projects": [{"slug": ..., "type": "requiredDependency"}]}`, the shape the BigWigs packager sends for `.pkgmeta`'s `required-dependencies`); a value that is no slug stops the run at its first step. ForeverMarket declares `## X-Curse-Required-Dependencies: foreverartisan` (it does not load without ForeverArtisan_Core, its `## Dependencies:`), so its project's files carry ForeverArtisan as a Required Dependency, and `## X-Curse-Optional-Dependencies: pawn, auctionator, questie, tomtom` for the AddOns it uses when they are there (FRV-430). A `## Dependencies:` line names folders, not projects: the relation is declared apart
- **Changelog** (FRV-431): CurseForge wants a change log with every file, so every release needs a text that says what changed:
  - **The AddOn's `CHANGELOG.md`**, which every AddOn on CurseForge has: every section since its previous release ([The changelog](#the-changelog)). When the folder has the file, it wins: the tag's message is not used, and a file without a section for the tagged version stops the run (a dry run too)
  - **The message of an annotated tag**, for an AddOn without a `CHANGELOG.md`: `git tag -a ForeverTweaks-v1.9.0 -m "<the changes>"`
  - With neither (no `CHANGELOG.md`, and a tag made without `-a` or without a message) the run stops at the zip step with `no changelog text`, before anything is uploaded. A dry run only warns that a real release would stop, and shows the display name where the changelog goes

The workflow is the same for every AddOn: an AddOn takes part through its tag and its `.toc` alone.

### The changelog

Every AddOn on CurseForge (a `## X-Curse-Project-ID:` in its `.toc`) has a `CHANGELOG.md` in its folder (FRV-666), and the change that adds the project ID creates it. Every change that bumps the AddOn's version adds a section for the new version at the top, written for players ([AGENTS.md, Coding Rules](../AGENTS.md#coding-rules)). AddOns not on CurseForge need none.

```markdown
# Changelog: Forever Enhanced Mailbox

## 1.4.3

- This changelog is new: from now on it lists what changed in every version

## 1.4.2

- Internal: preparation for automatic updates on CurseForge, nothing changes in the game

## 1.4.1 (released 2026-12-16)

First release on CurseForge.
```

- **What a release publishes** (FRV-667): every section newer than the AddOn's previous release, newest first, on CurseForge and on the GitHub release. The tag `ForeverEnhancedMailbox-v1.4.3` publishes 1.4.3 and 1.4.2 from the example, since 1.4.1 is the release before it. Several sections keep their version as a heading; a single one is its text alone
- **The previous release** is the newest of these below the tagged version; without any, the release publishes the whole file up to its own section:
  - the AddOn's release tags (`<AddOnFolder>-v*`). A tag counts even when its run failed, so delete the tag of a failed release ([A wrong tag](#when-a-run-fails)), or its changes are missing from the next changelog
  - the sections marked as released, for a version you uploaded by hand, which has no tag: `(released <YYYY-MM-DD>)` after the version in the heading. A tagged release needs no mark
  - A pre-release (`-alpha`, `-beta`) does not count: the next release still lists everything since the last full one
- **The headings:** every `## ` heading is a version, with or without the mark, and nothing else. Any other one (a typo in the mark too) stops the run, since its text would be lost or old sections would go out again
- The tagged version must have its section with some text, otherwise the run stops. `tests/run.sh` finds that earlier: it fails when the top section of an AddOn on CurseForge is not its `.toc` version

### What the zip leaves out

An AddOn names the developer files a player has no use for (analysis tools, a developer reference) in its `.toc` (FRV-429), as folders and files relative to its folder, comma separated:

```ini
## X-Release-Exclude: tools, REFERENCE.md
```

- The zip leaves them out, and the zip step lists them in a notice of the run, a dry run included: `Left out of the zip by ## X-Release-Exclude: tools/ (4 files), REFERENCE.md (1 file)`
- A name stops the run at its first step, before anything is built, when it names no folder or file that Git tracks in the AddOn's folder (spelling and case count, so a typo cannot ship what it meant to leave out), when it leads outside the folder (`..`, a leading `/`), or when it leaves out what the game loads: the `.toc`, a file the `.toc` lists, or `Bindings.xml`
- An AddOn without the line ships every file Git tracks in its folder
- The line changes only the release: `scripts/sync-addons.sh` still copies the whole folder into your game (only the agent guide files stay out), since your game folder is no release
- Adding or changing the line is a change of the AddOn's `.toc`, so it comes with a version bump

## One-time setup

### The CurseForge API token

1. Sign in to the CurseForge authors console (https://authors.curseforge.com) with the account that owns the projects
2. Open **Settings -> API tokens** (https://authors.curseforge.com/#/settings/api-tokens) and generate a token, named for example `forever-addons release`. Copy it; CurseForge shows it only once
3. On GitHub, add it to the repository: **Settings -> Secrets and variables -> Actions -> New repository secret**. Name it `CURSEFORGE_API_TOKEN` and paste the token as the value. With the GitHub CLI you can run this instead, and paste the token when it asks:

   ```bash
   gh secret set CURSEFORGE_API_TOKEN --repo matejkadlec/forever-addons
   ```

The token can upload to every project of the account. Keep it only in that secret: never in a file, a commit, a ticket or a chat. If it leaks, delete it in the same CurseForge page, then generate a new one and set the secret again.

### Adding an AddOn to CurseForge

1. **Create the project** in the authors console: game World of Warcraft, the AddOn's name, license All Rights Reserved (like its `## X-License:` and the `LICENSE` in its folder), and a description (the `README.md` of ForeverCampFeatures and of ForeverMarket is written for it; ForeverPvPGearing's is longer, so its `CURSEFORGE.md` holds a shorter text to paste, with the project's summary and the screenshots worth taking). CurseForge reviews a new project before it goes public
2. **Copy its Project ID**, shown in the project's "About Project" box
3. **Put it into the AddOn's `.toc`** next to `## X-Repository:`, as `## X-Curse-Project-ID: 123456`. This changes an AddOn file, so it comes with a version bump, through a pull request like any change (an agent may make it when you give it the ID). The same change creates the AddOn's `CHANGELOG.md`, whose section says "First release on CurseForge" with a few lines on what the AddOn does (ForeverPvPGearing has its one already: rename that section to the new version). An AddOn that needs another CurseForge project declares it there too (Relations above; ForeverMarket already does), and after the first upload the project's Relations tab shows it
4. **The first file:** the workflow can upload it once the project exists. If you would rather put the first file up by hand, run a dry run (below) and download its artifact, `<AddOn>-<version>-dry-run.zip`. GitHub wraps every artifact in a zip of its own: extract it once and upload the `<AddOn>-<version>.zip` inside it, the same zip the workflow would send (never the wrapper itself, whose top holds a zip instead of the AddOn's folder). A file you upload by hand leaves no tag, so mark its version in the `CHANGELOG.md` ([The changelog](#the-changelog)): `## 1.4.1 (released 2026-12-16)`

## Releasing a version

1. **Bump `## Version:`** of the AddOn's `.toc`. Every change does this already ([AGENTS.md, Coding Rules](../AGENTS.md#coding-rules)), so the version on `master` is the one to release. An AddOn on CurseForge gets its `CHANGELOG.md` section for that version in the same change. Read the sections since the last release once more: they are what players will see
2. **Merge** the pull request into `master`
3. **Optional dry run:** Actions -> Release -> Run workflow, branch `master`, tag `ForeverCampFeatures-v1.1.3`. It runs the same checks, builds the zip, prints the zip's files, the changelog (with the sections it took and the release before them) and the metadata it would send to CurseForge (with the game version ID when the token is set), and keeps the zip as the run's artifact `<AddOn>-<version>-dry-run` for 7 days (it downloads as a zip that holds the release zip). Nothing is released
4. **Tag `master` and push the tag** (run one command at a time). With a `CHANGELOG.md` the tag needs no message; for an AddOn without one the message is the changelog, so tag it with `git tag -a <tag> -m "<the changes>"` instead:

   ```bash
   git switch master && git pull --ff-only
   ```

   ```bash
   git tag ForeverCampFeatures-v1.1.3
   ```

   ```bash
   git push origin ForeverCampFeatures-v1.1.3
   ```

5. **Watch the run** under Actions -> Release. Its log ends with the CurseForge file's ID

## Afterwards on CurseForge

- **Files:** the project's Files tab lists the new file with its display name, the game version `1.60.1` (WoW: Forever) and its release type. a new file can wait for CurseForge's review before it can be downloaded: wait until it shows as approved
- **The zip:** download it once. It must hold one folder, `ForeverCampFeatures/`, with the `.toc`, the Lua files, `LICENSE`, `README.md` and `CHANGELOG.md`, and nothing of what its `## X-Release-Exclude:` names
- **The project page:** the description and the license (All Rights Reserved) are right, and the source link points to this repository
- **GitHub:** the release of the tag (this repository's Releases page) carries the same zip
- **The README, once the project's page is public** (FRV-670): its CurseForge link goes into the root `README.md`, into Get the AddOns and near the top of the AddOn's own section. The page is public when `https://www.curseforge.com/api/v1/mods/<project ID>/files` lists a file; with an empty `data` no file of it is approved yet, and the link waits
- **After the first GitHub release:** in `README.md`, Get the AddOns, replace the "coming soon" of GitHub Releases with the link to the Releases page

## When a run fails

| The run says | Do |
| --- | --- |
| `... is not a release tag` | The tag is not `<AddOnFolder>-v<version>`. Delete it (below) and tag again |
| `there is no AddOn addons/...` | The folder name in the tag is spelled differently (case counts), or it is a backport. Delete the tag and tag again |
| `the tag's version ... is not the .toc's ## Version: ...` | You tagged another version than `master` holds. Delete the tag, then tag the right version or bump the `.toc` first |
| `check(s) failed` | `luac5.1` or a test failed (the annotations name the file). Fix it through a pull request, delete the tag and tag the fixed version |
| `## X-Release-Exclude: ...` (`names no folder or file`, `is no path inside`, `which the game loads`) | The `.toc`'s list of left-out files is wrong ([What the zip leaves out](#what-the-zip-leaves-out)). Fix it through a pull request with a version bump, delete the tag and tag the fixed version |
| `no changelog text for ...` | The AddOn has no `CHANGELOG.md` and the tag no message. Delete the tag (below), then tag again with `git tag -a <tag> -m "..."`, or add a `CHANGELOG.md` section for the version through a pull request first |
| `CHANGELOG.md has no section for ...` | The AddOn's `CHANGELOG.md` lacks the version's section, or it is empty. Add it through a pull request, delete the tag and tag again |
| `CHANGELOG.md: the heading ... is no version` | A `## ` heading there is not `## 1.4.2` or `## 1.4.1 (released 2026-12-16)`. Fix it through a pull request, delete the tag and tag again |
| `CURSEFORGE_API_TOKEN is missing` | Add the secret (One-time setup), then **Re-run jobs** |
| `CurseForge has no WoW: Forever game version ...` | CurseForge does not list the client's version yet (a new patch). Re-run the job once it does |
| `CurseForge has no project ...` | The `## X-Curse-Project-ID:` is wrong: fix it through a pull request with a version bump, delete the tag and its GitHub release (below), since a tag left from a failed run cuts the next changelog short, and release the new version |
| `CurseForge refused the token` | The token is wrong, deleted, or its account may not upload to that project: set a new token, then re-run |

**Re-running** the job replaces the zip on the GitHub release and uploads to CurseForge again. Re-run only when the CurseForge upload itself failed; otherwise CurseForge gets the file twice (delete the extra one on its Files tab).

**A wrong tag** is deleted on both sides, together with the GitHub release it made:

```bash
gh release delete ForeverCampFeatures-v1.1.3 --repo matejkadlec/forever-addons --yes
```

```bash
git push origin :refs/tags/ForeverCampFeatures-v1.1.3 && git tag -d ForeverCampFeatures-v1.1.3
```

A file that already reached CurseForge is deleted on the project's Files tab.
