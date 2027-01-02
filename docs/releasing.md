# Releasing an AddOn

> **Authority:** how an AddOn of `addons/` gets released: the daily `Due releases` workflow ([`.github/workflows/release-due.yml`](../.github/workflows/release-due.yml), which runs [`.github/scripts/release_due.py`](../.github/scripts/release_due.py)), the `Release` workflow it starts for each version ([`.github/workflows/release.yml`](../.github/workflows/release.yml) with [`.github/scripts/release_addon.py`](../.github/scripts/release_addon.py)), the one-time setup, a release by hand, and what to check afterwards. Also the data AddOn [Market Data](#market-data), which is no folder of `addons/` and has a workflow of its own.
>
> **Maintenance:** update this guide with the workflows and the scripts; their tests are [`tests/github/test_release_due.py`](../tests/github/test_release_due.py) and [`tests/github/test_release_addon.py`](../tests/github/test_release_addon.py) (in `tests/run.sh`), for Market Data [`tests/github/test_release_market_data.py`](../tests/github/test_release_market_data.py).

Releases run by themselves (FRV-1086): what is merged into `master` goes to CurseForge as a Beta within a day and becomes the Release some days later. Agents never push a release tag and never start a real release ([AGENTS.md, Releases](../AGENTS.md#releases)).

## The daily run

Once a day the workflow looks at every AddOn. It is planned for 04:23 UTC (5:23 Czech time in winter, 6:23 in summer), but [GitHub starts it later](#when-it-really-starts), some days by minutes, some by hours. One takes part when its `.toc` has a `## X-Curse-Project-ID:`, it was released before, and it is not [on hold](#holding-an-addon).

- **A Beta goes out** (tag `<AddOnFolder>-v<version>-beta`) when the version on `master` is newer than everything that is out, its `CHANGELOG.md` sections since then hold at least one line for players, and the `Tests` workflow is green on exactly that commit. When the table says that `Tests` was cancelled or ran out of time there, the run did not get to its end: open that run in the Actions tab, `Re-run all jobs`, and start `Due releases` once it is green (or leave it to the next daily run). Sections with only `Internal:` lines wait and go out with the next real news
- **A Beta becomes the Release** (tag `<AddOnFolder>-v<version>`) when it was out for 3 days, the last Release is 3 days old too, and no later version [replaces](#a-bad-beta) it. Of several such Betas the newest counts. It is the code of that Beta, built from its commit
  - No second file is uploaded: the Beta's file on CurseForge gets the type Release, the name without `-beta` and the changelog (`update-file` of the upload API). CurseForge never changes a file's name, so a Beta's zip is named like the Release it becomes, `<AddOnFolder>-<version>.zip` (FRV-1316; the older ones keep their `-beta.zip`). When CurseForge refuses the change, the same code is uploaded as a Release, `<AddOnFolder>-<version>-release.zip`, with a warning in the run
  - Its tag is made together with the Beta's, on the same commit, because GitHub does not let the workflow's token tag an older commit once a workflow file has changed on `master`. So a tag without `-beta` alone is no Release yet: the Releases page and the run's summary say what is out
  - The 3 days are `DAYS` in `release_due.py`; 12 hours are forgiven (`SLACK`), since the daily run has started up to 9 hours late: a Beta from a late run still becomes the Release at a punctual run 3 days later. So a Beta is at least 2 and a half days old when it becomes the Release, also with the button's `what is due`, and the last Release is at least that old too

What the types mean for players: the CurseForge app gives everyone the Releases, and the Betas only to players who chose to receive Beta files.

**The summary** of each run (Actions -> Due releases -> the run) is a table: every AddOn with its version on `master`, its last Beta and Release, and what went out now, is not due and why, is on hold, or failed. The run also warns when a version that went out more than 3 days ago is still not in CurseForge's public file list: then its review hangs, so look at the project's Files tab. That list is not documented; when it cannot be read, nothing fails.

**What still needs you:** a new project and its ID ([Adding an AddOn to CurseForge](#adding-an-addon-to-curseforge)) and the first Release of an AddOn, by a tag ([Releasing a version by hand](#releasing-a-version-by-hand)). After a first Beta by hand, Betas follow by themselves, but the first Release is still your tag. A failed run ([When a run fails](#when-a-run-fails)) mails you: GitHub mails the last person who changed the schedule. GitHub also switches off the schedule of a repository without any activity for 60 days; Actions -> Due releases -> Enable workflow brings it back.

### When it really starts

GitHub does not promise the start of a planned run: it can be delayed when GitHub Actions is busy, and [GitHub says](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule) that a run can even be dropped. The first five planned runs, all planned for 04:23 UTC (FRV-1192):

| Day | Started (UTC) | Czech time | Late by |
| --- | --- | --- | --- |
| 26 December 2026 | 11:05 | 12:05 | 6 h 42 min |
| 27 December 2026 | 11:15 | 12:15 | 6 h 52 min |
| 28 December 2026 | 13:22 | 14:22 | 8 h 59 min |
| 29 December 2026 | 04:36 | 5:36 | 13 min |
| 30 December 2026 | 04:28 | 5:28 | 5 min |

So expect it between about 5:30 and 14:30 Czech time in winter. **The run releases what is on `master` when it starts**, not what was there at the planned time: a merge in the morning can still go out the same day, and nobody can count on it. What has to go out now goes out with the button.

### Right now: the button

Actions -> Due releases -> Run workflow, branch `master`:

- **AddOn folder, or all**
- **What goes out:**
  - `what is due`: what the daily run would do
  - `Beta now`: only Betas, no Release
  - `Release now`: the version on `master` becomes the Release at once
- **Only show:** the table, and nothing goes out. The type counts here too

**A hotfix that everyone needs at once:** merge it, wait until `Tests` is green on `master`, then run it with the AddOn's folder and `Release now`. It skips the days as a Beta and the days since the last Release, but no check: the `Tests` run, the hold and the line for players still count.

### Holding an AddOn

Set the repository variable `RELEASE_HOLD` (Settings -> Secrets and variables -> Actions -> Variables) to AddOn folder names separated by commas, or to `all`. With the GitHub CLI:

```bash
gh variable set RELEASE_HOLD --repo matejkadlec/forever-addons --body "ForeverCraftQueue"
```

It counts for the daily run and the button, for Betas and Releases alike; delete the variable to go on. A name that is no AddOn folder stops the whole run, so a typo releases nothing. A tag you push by hand is not held.

### A bad Beta

A version that fixes something an earlier version broke, one that is no Release yet, says so in its heading: `## 1.9.4 (replaces 1.9.3)`. Then no version from 1.9.3 up to the one before 1.9.4 becomes a Release by itself. The agent that makes the fix sets it, since it knows from which version on the bug is there. The Beta stays on CurseForge, and players with Betas get 1.9.4 with the next run.

### Every version once

The GitHub release of each tag records how far the version got, in a hidden last line of its text (`<!-- curseforge: ... -->`, seen when you edit the release): `pending` until the upload, `started` right before it, `uploaded` with the file's ID after it. Only `uploaded` counts as out, so a run that failed half way is finished by the next one, and its changes stay in the next changelog. Two runs of one tag wait for each other, and the second finds the version there.

When CurseForge gives no clear answer to an upload (`started` stays), nothing is sent again by itself: see [When a run fails](#when-a-run-fails).

## What a release does

The daily run and the button start these steps for each version that is due. They also run when you push a tag `<AddOnFolder>-v<version>` yourself, for example `ForeverCampFeatures-v1.1.3`. The workflow stops at the first failure, and nothing is uploaded before every check has passed:

1. **The tag against the `.toc`:** `addons/<AddOnFolder>/<AddOnFolder>.toc` must exist (the folder name exactly as it is spelled), and its `## Version:` must be the tag's version. Backports (`backports/`) are not released this way
2. **The checks:** `luac5.1 -p` on every Lua file of the AddOn, then its Lua tests in `tests/<addonfolder>/` (lower case, for example `tests/forevercampfeatures/`) when it has any
3. **The changelog and the zip:** first the changelog text ([The changelog](#the-changelog)): a tag with neither a `CHANGELOG.md` section nor a message stops the run here. Then `<AddOnFolder>-<version>.zip` (without the `-beta` of a Beta's tag; `-beta2`, `-beta.2` and `-alpha` stay in the name), with only `<AddOnFolder>/` at its top: the AddOn's files as Git tracks them, its `LICENSE` (or the repository's All Rights Reserved `LICENSE` when its folder has none), its `README.md` and its `CHANGELOG.md`. Nothing else of the repository, not the agent guide files (`AGENTS.md`, `CLAUDE.md`) at the AddOn's top level, and not the developer files its `.toc` names ([What the zip leaves out](#what-the-zip-leaves-out))
4. **The CurseForge game version:** the WoW: Forever game version of the `.toc`'s `## Interface:` (`16001` = `1.60.1`), looked up through the CurseForge API. When CurseForge has no such version, or the token is missing, the run stops here
5. **The GitHub release** of the tag, with the zip and the changelog; for a version that was due, it also makes the tag. When the job runs again, the zip on it is replaced
6. **The CurseForge upload**, once per version ([Every version once](#every-version-once)), to the project in the `.toc`'s `## X-Curse-Project-ID:`. An AddOn without that line gets only the GitHub release, with a notice in the run

The CurseForge file has:

- **Display name:** the `.toc` Title without its color codes and the version, `Forever Camp Features 1.1.3`
- **File name:** the zip's. A Release whose Beta was uploaded before as a file of its own (you pushed the Release's tag yourself, or CurseForge refused to change the Beta's type) is uploaded as `<AddOnFolder>-<version>-release.zip`, since the Beta has the plain name
- **Release type:** `release`. A tag ending in `-beta` or `-alpha` (also `-beta2`, `-beta.2`) sets that type, and its GitHub release is a pre-release. Its `.toc` may hold the full version (`1.2.0-beta`) or only the version it leads to (`1.2.0`)
- **Relations** (FRV-175): the other CurseForge projects the AddOn needs, from its `.toc`: `## X-Curse-Required-Dependencies:` (Required Dependency: the CurseForge app installs it with the AddOn) and `## X-Curse-Optional-Dependencies:` (Optional Dependency), each a comma separated list of project slugs, the end of the project's URL (`curseforge.com/wow/addons/<slug>`, lower case). They go with every upload as the API's `relations` (`{"projects": [{"slug": ..., "type": "requiredDependency"}]}`, the shape the BigWigs packager sends for `.pkgmeta`'s `required-dependencies`); a value that is no slug stops the run at its first step. ForeverFreeMarket declares `## X-Curse-Required-Dependencies: foreverartisan, forever-free-market-market-data` (it does not load without ForeverArtisan_Core, its `## Dependencies:`; it loads without [Market Data](#market-data), which the CurseForge app is meant to install with it, FRV-1314), so its project's files carry both as Required Dependencies, and `## X-Curse-Optional-Dependencies: pawn, auctionator, questie, tomtom, forever-craft-queue` for the AddOns it uses when they are there (FRV-430). A `## Dependencies:` line names folders, not projects: the relation is declared apart
- **Changelog** (FRV-431): CurseForge wants a change log with every file, so every release needs a text that says what changed:
  - **The AddOn's `CHANGELOG.md`**, which every AddOn on CurseForge has: every section since its previous release ([The changelog](#the-changelog)). When the folder has the file, it wins: the tag's message is not used, and a file without a section for the tagged version stops the run (a dry run too)
  - **The message of an annotated tag**, for an AddOn without a `CHANGELOG.md`: `git tag -a ForeverNewAddOn-v1.9.0 -m "<the changes>"`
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
  - the AddOn's GitHub releases whose upload is recorded ([Every version once](#every-version-once)). A tag whose run failed does not count, so its changes are in the next changelog
  - the sections marked as released, for a version you uploaded by hand, which has no tag: `(released <YYYY-MM-DD>)` after the version in the heading. A tagged release needs no mark
  - A pre-release (`-alpha`, `-beta`) does not count: the next release still lists everything since the last full one
- **The headings:** every `## ` heading is a version, with or without a mark (`(released <date>)`, or `(replaces <version>)` for [a bad Beta](#a-bad-beta)), and nothing else. Any other one (a typo in the mark too) stops the run, since its text would be lost or old sections would go out again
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

1. **Create the project** in the authors console: game World of Warcraft, the AddOn's name, license All Rights Reserved (like its `## X-License:` and the `LICENSE` in its folder), and a description (the `README.md` of ForeverCampFeatures and of ForeverFreeMarket is written for it; ForeverPvPGearing's is longer, so its `CURSEFORGE.md` holds a shorter text to paste, with the project's summary and the screenshots worth taking). CurseForge reviews a new project before it goes public
2. **Copy its Project ID**, shown in the project's "About Project" box
3. **Put it into the AddOn's `.toc`** next to `## X-Repository:`, as `## X-Curse-Project-ID: 123456`. This changes an AddOn file, so it comes with a version bump, through a pull request like any change (an agent may make it when you give it the ID). The same change creates the AddOn's `CHANGELOG.md`, whose section says "First release on CurseForge" with a few lines on what the AddOn does. An AddOn that needs another CurseForge project declares it there too (Relations above; ForeverFreeMarket already does), and after the first upload the project's Relations tab shows it
4. **The first file:** the workflow can upload it once the project exists. If you would rather put the first file up by hand, run a dry run (below) and download its artifact, `<AddOn>-<version>-dry-run.zip`. GitHub wraps every artifact in a zip of its own: extract it once and upload the `<AddOn>-<version>.zip` inside it, the same zip the workflow would send (never the wrapper itself, whose top holds a zip instead of the AddOn's folder). A file you upload by hand leaves no tag, so mark its version in the `CHANGELOG.md` ([The changelog](#the-changelog)): `## 1.4.1 (released 2026-12-16)`

## Releasing a version by hand

Needed only for the first release of an AddOn, and for an Alpha (a tag ending in `-alpha`): everything else goes out by itself, and the [button](#right-now-the-button) is the way to release at once. A version that went out as a Beta by itself has its Release's tag already, so pushing that tag starts nothing: use the button.

1. **Bump `## Version:`** of the AddOn's `.toc`. Every change does this already ([AGENTS.md, Coding Rules](../AGENTS.md#coding-rules)), so the version on `master` is the one to release. An AddOn on CurseForge gets its `CHANGELOG.md` section for that version in the same change. Read the sections since the last release once more: they are what players will see
2. **Merge** the pull request into `master`
3. **Optional dry run:** Actions -> Release -> Run workflow, branch `master`, tag `ForeverCampFeatures-v1.1.3`. It runs the same checks, builds the zip, prints the zip's files, the changelog (with the sections it took and the release before them) and the metadata it would send to CurseForge (with the game version ID when the token is set), and keeps the zip as the run's artifact `<AddOn>-<version>-dry-run` for 7 days (it downloads as a zip that holds the release zip). Nothing is released
4. **Tag `master` and push the tag**, `-beta` or `-alpha` at its end for a pre-release (run one command at a time). With a `CHANGELOG.md` the tag needs no message; for an AddOn without one the message is the changelog, so tag it with `git tag -a <tag> -m "<the changes>"` instead:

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
- **GitHub:** the release of the tag (this repository's Releases page) carries the same zip (for a Release that was a Beta, the same files in a zip of the same name, built again)
- **The README, once the project's page is public** (FRV-670): its CurseForge link goes into the AddOn's section of the root `README.md`. The page is public when `https://www.curseforge.com/api/v1/mods/<project ID>/files` lists a file; with an empty `data` no file of it is approved yet, and the link waits

## Market Data

"Forever Free Market [Market Data]" (CurseForge project 1906897, FRV-818) carries the auction house prices the feed server collects to every player, so a new one has a week of prices on the first day. The `Market Data` workflow ([`.github/workflows/market-data.yml`](../.github/workflows/market-data.yml) with [`.github/scripts/release_market_data.py`](../.github/scripts/release_market_data.py)) fetches every house's pack from the server, checks each, builds the zip, loads it in Lua 5.1 and uploads it. No tag, no GitHub release and no `CHANGELOG.md` belong to it: its version is the time it was built (`2026.12.27.1005`, UTC), and `Due releases` and `RELEASE_HOLD` do not know it. What is in the zip: [the feed's README](../services/forever-market-feed/README.md#the-market-data-addon).

**It runs by itself** (FRV-1172): 4 times a day, planned for 2:41, 8:41, 14:41 and 20:41 UTC (an hour later in the Czech Republic in winter, two in summer), and each run uploads a file of the type `release`, so the CurseForge app gives it to everyone. GitHub starts a run later than planned, now and then by hours, and can leave one out. The marketplace reads the data since 1.245.1.

**A player gets a new file** through the CurseForge app; the game then reads its prices at the next `/reload` or login. The first installation, and a file with an auction house that was not there before, need a restart of the game, as every new AddOn or new file does.

### Its token, once

The packs are behind the server's token. The workflow gets one of its own, `FEED_PACKS_TOKEN`, which opens the packs and nothing else.

1. Make a token (in WSL) and copy it:

   ```bash
   openssl rand -hex 32
   ```

2. Give it to GitHub: paste it when it asks

   ```bash
   gh secret set FEED_PACKS_TOKEN --repo matejkadlec/forever-addons
   ```

3. On the feed's host, give it to the server: paste it at the silent prompt

   ```bash
   read -rsp 'FEED_PACKS_TOKEN: ' VALUE && echo && printf 'FEED_PACKS_TOKEN=%s\n' "$VALUE" | sudo -u fmf-deploy sh -c \
     'umask 077 && cd /etc/forever-market-feed && { grep -v "^FEED_PACKS_TOKEN=" api.env; cat; } > api.env.new && mv api.env.new api.env' \
     && unset VALUE
   ```

4. Still on the host, start the API again with it (a deployment of `master` by hand; the automatic one skips a commit that changes nothing)

   ```bash
   sudo -u fmf-deploy /usr/local/libexec/forever-market-feed-deploy deploy "$(git ls-remote https://github.com/matejkadlec/forever-addons.git refs/heads/master | cut -f1)"
   ```

The upload uses the same `CURSEFORGE_API_TOKEN` as every AddOn.

### A file

The schedule needs nothing from you. By hand, for a check or a file right now:

1. **Dry run:** Actions -> Market Data -> Run workflow, branch `master`, `Upload` unticked. Its summary shows the houses per region, the time of the newest prices, the size, and the day by which the file must be replaced. The zip is the run's artifact for 7 days (GitHub wraps it in a zip of its own)
2. **Upload:** the same with `Upload` ticked and the type:
   - `alpha`, the default: the file is on the website, and the CurseForge app gives it to nobody: for a test
   - `release`: what the schedule uploads, for everyone

The marketplace names the data as an AddOn it needs (from 1.286.4 on, FRV-1314), so the CurseForge app installs both. So the project must always have a public file of the type `release`: without one it would stand in the way of the marketplace's own installation. CurseForge approved each of the first seven within 4 to 12 minutes.

### 30 days

Blizzard's terms allow no data older than 30 days. A file's oldest day is 7 days old when it is built, so it must be **replaced or archived about 3 weeks later**; the run's summary names the day. The schedule keeps that by itself: each file replaces the one before within hours. Only when no run has uploaded for about 3 weeks (the schedule stopped, or every run red) is it yours again: upload a new file. When no new file can be made, first release a version of ForeverFreeMarket without `forever-free-market-market-data` in `## X-Curse-Required-Dependencies`, then archive the old files on the project's Files tab: without a public file the required project would stand in the way of the marketplace's own installation.

### Stopping it, and a bad file

- **Stop:** Actions -> Market Data -> the three dots -> Disable workflow; Enable workflow on the same page starts it again. The last file stays on CurseForge, so mind its [30 days](#30-days). `RELEASE_HOLD` does not stop it
- **A bad file:** stop the schedule when the next file would be bad too, archive the bad one on the project's Files tab, then upload a good one with a new run. The players' apps then take the newest file that is left
- **A failed run** uploaded nothing, and the last good file stays: every step before the upload stops the run. It is red under Actions, and GitHub tells you as your notification settings for Actions say. The next scheduled run tries again by itself; when several in a row are red, the table below says what to do. Only an upload `without a file ID`, with an `HTTP 5..` answer or a broken connection may have arrived all the same: look at the Files tab. A second file does no harm, the newer one counts

| The run says | Do |
| --- | --- |
| `FEED_PACKS_TOKEN is missing`, `refused FEED_PACKS_TOKEN` | [Its token](#its-token-once): the secret and the server's `api.env` must hold the same one, and the API must have been started again |
| `did not answer` | The server or its tunnel is down: look at the monitor ([the feed's README](../services/forever-market-feed/README.md#monitoring-and-logs)), then run it again |
| `though the house is still collected`, `configured house has no pack`, `no house of the region ... has a new pack`, `packs of only ... auction houses` | The server makes no pack of that house, or it has just begun again: its collector's log says why (`no new pack: ...`). Run it again once `GET /v1/packs` is complete. A house whose log says `no usable snapshot`, or whose packs stay old though they are made, has no auctions any more: leave it out with `FEED_SKIP_HOUSES` ([the feed's README](../services/forever-market-feed/README.md#the-auction-houses)); a day later the runs go on without it |
| `fails the format's check` | The pack is broken or older than 30 days: look at the server |
| `over the ... one AddOn may have` | The packs have outgrown one AddOn. Decide: one AddOn per region, or fewer days (`FEED_PACK_DAYS`) |
| `luac5.1 -p`, `does not load`, `does not come out of the AddOn`, `the index does not fit` | A mistake in the script: a ticket |

## When a run fails

**A red `Due releases` run:** its summary names the AddOn that failed, and the AddOn's job says why. The others went out. Most failures need nothing from you: the next daily run finishes what is not out yet, and **Re-run failed jobs** or the [button](#right-now-the-button) does it now. A cause that stays (the table below) is fixed first.

**"got no clear answer":** the connection broke during the upload, so the file may or may not be on CurseForge, and nothing is sent again until that is clear. The daily run stays red until CurseForge's public list shows the file, or until you answer. Nothing is left to answer, and the old file is not sent, once

- an unclear Beta was followed by any newer version, or an unclear Release by a newer Release: its changes are in that one's changelog. An unclear Release with only a newer Beta after it still needs your answer, and no later Release goes out before it
- a later version [replaces](#a-bad-beta) an unclear Release: it can then only be recorded as there

To answer:

1. Look at the project's Files tab in the authors console: is the version there, in any state? A Beta and its Release can have the same file name: go by the display name (a Beta's ends in `-beta`) and the type
2. Actions -> Due releases -> Run workflow with the AddOn's folder and the answer `it is on CurseForge` (it is recorded, nothing is uploaded) or `it is not on CurseForge` (it is uploaded). When a Beta and a Release of the AddOn both wait, the run asks for the tag the answer is about: give it in place of the folder

| The run says | Do |
| --- | --- |
| `RELEASE_HOLD names ..., which is no AddOn folder` | Correct the repository variable ([Holding an AddOn](#holding-an-addon)): until then nothing goes out |
| `the tag of the Beta ... is gone` | The Beta's tag was deleted, so its code is unknown. The next Beta takes over, or `Release now` releases `master`'s version |
| `CurseForge did not change the type of file ...` | The Beta could not become the Release now. The next run tries again; when it stays, look at the token and at the file on the Files tab, where you can also change its type by hand |
| `GitHub did not answer` | Run it again |
| `GitHub refused to make the tag ...` | A workflow file changed on `master` after that commit. For a Beta, run it again: it takes the newest commit, unless its Release's tag was already made on the old one (delete that tag then). For the Release of a Beta that you tagged by hand, push the tag yourself: `git push origin "<AddOn>-v<version>-beta^{commit}:refs/tags/<AddOn>-v<version>"` |
| `... is not a release tag` | The tag is not `<AddOnFolder>-v<version>`. Delete it (below) and tag again |
| `there is no AddOn addons/...` | The folder name in the tag is spelled differently (case counts), or it is a backport. Delete the tag and tag again |
| `the tag's version ... is not the .toc's ## Version: ...` | You tagged another version than `master` holds. Delete the tag, then tag the right version or bump the `.toc` first |
| `check(s) failed` | `luac5.1` or a test failed (the annotations name the file). Fix it through a pull request, delete the tag and tag the fixed version (a version sent by the daily run: only the fix) |
| `## X-Release-Exclude: ...` (`names no folder or file`, `is no path inside`, `which the game loads`) | The `.toc`'s list of left-out files is wrong ([What the zip leaves out](#what-the-zip-leaves-out)). Fix it through a pull request with a version bump, delete the tag and tag the fixed version |
| `no changelog text for ...` | The AddOn has no `CHANGELOG.md` and the tag no message. Delete the tag (below), then tag again with `git tag -a <tag> -m "..."`, or add a `CHANGELOG.md` section for the version through a pull request first |
| `CHANGELOG.md has no section for ...` | The AddOn's `CHANGELOG.md` lacks the version's section, or it is empty. Add it through a pull request, delete the tag and tag again |
| `CHANGELOG.md: the heading ... is no version` | A `## ` heading there is not `## 1.4.2` or `## 1.4.1 (released 2026-12-16)`. Fix it through a pull request, delete the tag and tag again |
| `CURSEFORGE_API_TOKEN is missing` | Add the secret (One-time setup), then **Re-run jobs** |
| `CurseForge has no WoW: Forever game version ...` | CurseForge does not list the client's version yet (a new patch). Re-run the job once it does |
| `CurseForge has no project ...` | The `## X-Curse-Project-ID:` is wrong: fix it through a pull request with a version bump, delete the tag and its GitHub release (below), and release the new version |
| `CurseForge refused the token` | The token is wrong, deleted, or its account may not upload to that project: set a new token, then re-run |

**Re-running** a job is safe: it finishes what is missing and never uploads a version that is on CurseForge already. Only a run from before FRV-1086 (merged on 2026-12-25) uploads again: it runs the workflow of its time.

**A wrong tag** is deleted on both sides, together with the GitHub release it made. The record that the version is out goes with it, so the daily run sends the version again while it is the newest on `master`: put the AddOn on [hold](#holding-an-addon) first when it should not go out:

```bash
gh release delete ForeverCampFeatures-v1.1.3 --repo matejkadlec/forever-addons --yes
```

```bash
git push origin :refs/tags/ForeverCampFeatures-v1.1.3 && git tag -d ForeverCampFeatures-v1.1.3
```

A Beta that went out by itself has two tags, with and without `-beta`: delete both. A file that already reached CurseForge is deleted on the project's Files tab.
