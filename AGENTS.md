# Forever Addons

## Context

- This project contains multiple WoW AddOns for **WoW: Forever** (Blizzard's vanilla-based game, internal project name **Camelot**)
- WoW: Forever runs the **modern Mainline client and API** (retail 12.x FrameXML) with Camelot overrides, while the game content (classes, spells, talents, creature types) is vanilla
  - `WOW_PROJECT_ID == WOW_PROJECT_CAMELOT` (`18`), `.toc` interface version `16001` (client 1.60.x)
  - NOT WotLK 3.3.5a, NOT Classic Era, NOT plain retail: AddOn access to combat data is restricted (secret values, no combat log)
- First-party AddOns live in `addons/`; third-party backported AddOns live in `backports/`
- `services/` holds programs that run outside the game: `services/forever-market-feed` feeds ForeverFreeMarket from the Battle.net API and has a deployed server part (see its guide)
- `art/` holds the sources of the AddOns' own art, kept out of the AddOn folders so no release zip ships them: `jims-forever-addons-icon-512.png`, the source of the minimap button's icon ([`addons/AGENTS.md`](addons/AGENTS.md#shared-file-jimsforeveraddonslua))
- `tests/` holds the tests of logic that runs without the game client, a folder per first-party AddOn, and those of the feed service, the tools and the GitHub scripts: `tests/run.sh`, details in [`tests/README.md`](tests/README.md)
- `.github/` holds the workflows (among them `Release`, which packages an AddOn from a tag and uploads it to CurseForge, [Releases](#releases)), the issue forms players report through and their labeler, and the pull request template ([GitHub Issues](#github-issues)); [`README.md`](README.md) is a short overview for visitors (what each AddOn is and where to get it, feedback, licenses), [`CONTRIBUTING.md`](CONTRIBUTING.md) for contributors (rules for pull requests, the development setup)
- There is no copy of the Blizzard UI source in this repository

## Guide Map

This file holds the rules for the whole repository. Before changing a subtree, also read the nearest nested guide; a nested guide adds rules for its subtree and never weakens this file.

| Guide | Holds |
| ----- | ----- |
| [`addons/AGENTS.md`](addons/AGENTS.md) | First-party AddOns: naming and `.toc`, chat messages, settings panels, slash commands, the shared files `JimsForeverAddOns.lua` (login line, `/jfa`, minimap button) and `JimsForeverSettings.lua` (settings per character, the settings pages' header) |
| [`addons/ForeverFreeMarket/AGENTS.md`](addons/ForeverFreeMarket/AGENTS.md) | ForeverFreeMarket: feature inventory, `/ffm` commands, data, coupling with the feed |
| [`addons/ForeverCraftQueue/AGENTS.md`](addons/ForeverCraftQueue/AGENTS.md) | ForeverCraftQueue: files, the profession window it hooks, Process queue's steps, its API for other AddOns, saved data, the ATSW rule |
| [`addons/ForeverEnhancedMailbox/AGENTS.md`](addons/ForeverEnhancedMailbox/AGENTS.md) | ForeverEnhancedMailbox: files, the mail frame it hooks, a collection's steps and stops, its automatic start, the selection of mails, the row colors, the recipient list, the deleting of empty letters, the collection for a pick of ForeverFreeMarket, the safety rules (COD, no mail from a player deleted, none returned, the take calls as globals) |
| [`addons/ForeverGamepadRebind/AGENTS.md`](addons/ForeverGamepadRebind/AGENTS.md) | ForeverGamepadRebind: files, why the pad's keybindings did not fire with the Gamepad UI, the rules of Save (nothing overwritten, only its own removed), the override keybindings, the window, `/fgr debug` |
| [`addons/ForeverPvPGearing/AGENTS.md`](addons/ForeverPvPGearing/AGENTS.md) | ForeverPvPGearing: files, the reward and enchant data and their generators, the picks not bought with Honor, the saved data, prices and the character's readings, the battleground log, the plan's rules, `/fpg debug`, the rule that it only reads |
| [`addons/ForeverSpellTimers/AGENTS.md`](addons/ForeverSpellTimers/AGENTS.md) | ForeverSpellTimers: files, the tracked spells and how the time is told, the Unsealed Wrath helper and the seal meter, the reminders and how a new one is added, moving in Edit Mode, saved data |
| [`addons/ForeverCampFeatures/AGENTS.md`](addons/ForeverCampFeatures/AGENTS.md) | ForeverCampFeatures: files, how an object is found, the hidden channel, the alerts and their order, the waypoints and TomTom's arrow, saved data |
| [`addons/ForeverSpecBars/AGENTS.md`](addons/ForeverSpecBars/AGENTS.md) | ForeverSpecBars: files, when a macro leaves its slot and returns, the safety rules (slots 1 to 180, never in combat), commands, saved data |
| [`backports/AGENTS.md`](backports/AGENTS.md) | Backported AddOns: rules and the port details of Quartz and Skada |
| [`services/forever-market-feed/AGENTS.md`](services/forever-market-feed/AGENTS.md) | The feed service: what it is, checks, deploy, documentation duties |
| [`docs/AGENTS.md`](docs/AGENTS.md) | Rules for the documents in `docs/`; index in [`docs/README.md`](docs/README.md) |

- [`SKILLS.md`](SKILLS.md) describes the reusable workflows; agent delivery (taking tickets from Jira to a merged pull request) follows [`docs/ai-development-flow.md`](docs/ai-development-flow.md) through the skills `flow1`, `flow2`, `qa1`, `qa2` and `finalize-pr` in `.claude/skills/`, with the read-only reviewer `.claude/agents/pr-reviewer.md`. Starting one of them authorizes its commits, pushes, pull requests, merges of its own pull requests, Jira updates, and the comments on and closing of GitHub issues that [GitHub Issues](#github-issues) describes
- [`CLAUDE.md`](CLAUDE.md) imports this file and adds what only Claude Code sessions need; the shared Claude Code configuration (hooks) is versioned in `.claude/`
- Each folder with a nested guide also has a one line `CLAUDE.md` (`@AGENTS.md`), so Claude Code loads the guide when it works in that folder: add one next to every new nested guide
- The agent guide files `AGENTS.md` and `CLAUDE.md` directly in an AddOn's folder (`addons/<AddOn>/`, `backports/<AddOn>/`) are not AddOn files: they are not synced into the game and need no version bump; anywhere deeper in an AddOn they count as AddOn files, so keep them at the top

---

## Core Rules

- Verify every API against the `forever` branch of https://github.com/Gethe/wow-ui-source
  - Clone it shallowly outside the repository or into the gitignored `untracked/` folder, never commit it:
    `git clone --depth 1 --branch forever https://github.com/Gethe/wow-ui-source untracked/wow-ui-source`
  - API documentation: `Interface/AddOns/Blizzard_APIDocumentationGenerated/` (functions, events, secret value flags, restrictions)
  - Camelot overrides: `Camelot/` folders and `[Game]` entries in Blizzard `.toc` files take precedence over `Mainline/`
- Read `docs/forever-api-notes.md` before writing code, it lists verified Forever-specific behavior
- Keep this file, the nested guides, `README.md` (its screenshots included) and `CONTRIBUTING.md` in step with the changes that affect them; [Tests and Documentation](#tests-and-documentation) decides which document a change owes and which it does not

### Interpretation Rules

- If a function or event is documented in `Blizzard_APIDocumentationGenerated/` or used by Blizzard's Lua → it **exists**
- If it is NOT there → assume it does not exist on Forever, or that it is protected (for example `CastSpellByName`)
- Check the documentation flags before using a function:
  - `SecretWhen...` / `SecretReturns` → results can be secret values, guard them with `issecretvalue`
  - `HasRestrictions` → only call it from user actions (clicks) and never in combat
- Retail API exists on Forever, retail **game data** does not (spell IDs, talents, creature types are vanilla)

### API Safety Rules

- Use only API functions and events you found in the `forever` source; a call that does not exist is a Lua error in the game that no check here catches
- Never assume an API works on Forever just because it exists on retail; check secret value flags and restrictions
- Never assume Classic Era API (`GetTrackingTexture`, `CombatLogGetCurrentEventInfo`, `UnitAura`, ...) exists
- If unsure:
  - search the `forever` branch of wow-ui-source
  - search AddOns with official Forever support (e.g. https://github.com/Questie/Questie)
  - if not found → say it's unsupported

### Allowed Sources (priority order)

1. `forever` branch of https://github.com/Gethe/wow-ui-source (PRIMARY, most reliable)
2. `docs/forever-api-notes.md` in this repository
3. Existing AddOns that officially support Forever (`_Camelot.toc` / `_Forever.toc`), for example Questie or Ace3 (pattern reference)
4. https://warcraft.wiki.gg (retail API reference, verify against 1.)
5. https://www.wowhead.com/classic (LOW priority, game data such as spell IDs)

---

## Coding Rules

These apply to all Lua in `addons/` and `backports/`.

- Prefer **existing patterns** from Blizzard's FrameXML over inventing new solutions
- Reuse Blizzard-style structures (frames, events, handlers, mixins)
- Avoid unnecessary abstractions
- **File size** (FRV-1063): a hand-written Lua file of an AddOn has at most 1,200 lines; a new file aims for 800 or fewer
  - Before a change would take a file past 1,200 lines, split the file first, in commits of their own that only move code, then make the change. A file that is already above 1,200 lines gets no new lines: it is split first, the same way
  - Split by responsibility, never by size alone: each part has one job that a sentence can name. Avoid tiny one-off files
  - Lua 5.1's limits count with it: at most 160 locals at a file's top level (the compiler stops at 200), at most 50 upvalues in one function (it stops at 60), and a function has at most 400 lines
  - Not counted: generated data files (their head names their generator in `tools/` and says that they are never edited by hand), third-party code (`backports/`, every `Libs/` folder), the shared files `JimsForeverAddOns.lua` and `JimsForeverSettings.lua` (one file each by design) and `tools/`
  - Hand-written data counts (settings defaults, help texts, locale tables, a registry with one entry per spell or reminder): split it by class or topic
  - How to split: [`addons/AGENTS.md`](addons/AGENTS.md#splitting-a-file)
  - `tests/run.sh` fails when a file or a function is over a limit and is not listed in `tests/fixtures/size_limits.txt`. That list holds what was over on the day of the rule, each with its size then as its ceiling or with the ticket that splits it (`until FRV-<n>`, no ceiling until then); an entry leaves when its file is under the limit, and none is ever added for new code (a split or a rename moves a line to the new path, with its size then as the ceiling)
- Keep code compatible with the Lua 5.1 dialect used by WoW
- Add simple yet descriptive one line comments to the code
- Never write fields onto Blizzard frames that handle secret data and never replace Blizzard functions; use `hooksecurefunc` and `HookScript` (see `docs/forever-api-notes.md`, Taint)
- Every value that can be secret is checked with `issecretvalue` before it is compared or used in math
- Bump `## Version:` (semantic versioning) whenever any file of an AddOn changes; the `pre-commit` hook enforces it
- **Changelog of an AddOn on CurseForge** (FRV-666): every AddOn with a `## X-Curse-Project-ID:` has a `CHANGELOG.md` in its folder; AddOns not on CurseForge need none
  - Every change that bumps such an AddOn's version adds a section for the new version at the top: `## <version>` and, below it, what changed for the player in plain words, without ticket keys or internal names; a change a player cannot see gets one short line (`- Internal: ...`). A line that starts with `Internal:` causes no release: a version with nothing else waits for the next one that brings news ([Releases](#releases)), so never mark a change a player notices that way
  - A version that fixes something an earlier version broke, one that is not a Release on CurseForge yet, names it in its heading: `## 1.9.4 (replaces 1.9.3)`, with the first version that has the bug. No version from that one up to the fix then becomes a Release by itself. The agent that makes the fix finds that version and sets the mark; the last Release is in the summary of the newest `Due releases` run and on the repository's Releases page (one without "Pre-release"; a tag alone proves nothing, a Beta's run makes the Release's tag too)
  - One section per merged change: when the version goes up again on the same branch (a review fix, `master` merged in), its section's heading goes up with it
  - The change that gives an AddOn its project ID (its first release) also creates its `CHANGELOG.md`
  - A release publishes every section since the AddOn's previous release, so a missing section is a change the players never hear of; format and marks: [`docs/releasing.md`](docs/releasing.md#the-changelog). `tests/run.sh` fails when an AddOn on CurseForge has no file or no section for its `.toc` version
- **CurseForge link of an AddOn** (FRV-670): once an AddOn's CurseForge page is public, its link goes into the AddOn's section of the root `README.md`; while the project waits for CurseForge's approval it is left out. How to tell that it is public: [`docs/releasing.md`](docs/releasing.md#afterwards-on-curseforge)
- Update `## Interface:` when the WoW: Forever client changes its interface version (first-party and backported AddOns alike)
- Licenses: the first-party AddOns and the rest of the repository are All Rights Reserved (the root [`LICENSE`](LICENSE)); every first-party `.toc` carries `## X-License: All Rights Reserved`, and an AddOn released on its own (CurseForge) has a copy of the root `LICENSE` in its folder ([`addons/AGENTS.md`](addons/AGENTS.md#naming-and-toc-rules)). Backported AddOns and third-party code embedded in a first-party AddOn (a `Libs/` folder) keep their own license file and headers untouched and are listed with their licenses in the root `LICENSE` and the README's Licenses section; a newly embedded library is added to both
- A one-time migration, repair or cleanup of saved data marks the data it has done with a version number (ForeverFreeMarket's `r.buysRepair`). A build synced into the game runs on the maintainer's live data at his next `/reload`, also in the middle of a review, so when the migration's logic changes after a build with it was synced (a review fix, a `qa2` revision), bump the mark and give data at the earlier mark a path to the fixed result; when the earlier result cannot be mended, tell him and offer the backup (see Sync). Otherwise the fixed build skips the data the earlier one already marked (FRV-102)
- A one-time repair or migration compares its mark with `>=`, never `==`: data at its number or above is left alone, so an older release a player goes back to does not repair again what a newer build repaired, nor write its lower number over the newer one (FRV-437)

---

## Current AddOn Inventory

### First-Party AddOns (`addons/`)

A row is short: what the AddOn is, its slash command, its saved variables, its settings panel and the link to its guide, which holds everything else (FRV-1056). An AddOn without a guide of its own has its details in its row.

| AddOn | Shortname | Slash command | Notes |
| ----- | --------- | ------------- | ----- |
| ForeverAnonymousScreenshots | FAS | `/fas` | Anonymous mode for screenshots (FRV-224; a part of ForeverTweaks until FRV-1181): the bare command or a key binding hides player and pet names, player tooltips and the chat windows, the last as an option (`Also hide the chat windows`, FRV-590); one switch for all characters. `AnonymousMode.lua`: the name CVars saved in `ForeverAnonymousScreenshotsSettings` and restored exactly, the copy and the repair of names a lost session left hidden (`/fas reset`, FRV-1129); `Api.lua`: the global `ForeverAnonymousScreenshotsAPI` (`IsChatHidden`, `OnChatChanged`), by which ForeverEnhancedChat copies nothing from a chat that is hidden; `SettingsPanel.lua`: its page, not on the shared settings code since it has no setting per character; settings panel `Anonymous Screenshots` |
| ForeverEnhancedChat | FEC | `/fec` | Tweaks of the default chat (a part of ForeverTweaks until FRV-1181): chat input font size (`ChatInput.lua`), chat history on plain Up/Down (`ChatHistory.lua`), chat lines copied as plain text (`ChatCopy.lua`, FRV-1113, FRV-1156: a click into a line's text, `/fec copy` and a key binding; one switch over all of it); `Core.lua`: the registry of the tweaks, each applied by itself; settings declared in `SettingsList.lua` for the shared settings code (per character, import and export, FRV-580); SavedVariables `ForeverEnhancedChatSettings`; settings panel `Enhanced Chat` |
| ForeverMapTweaks | FMT | `/fmt` | Tweaks of the default maps (a part of ForeverTweaks until FRV-1181): minimap zone text size/hide (`ZoneText.lua`), world map and minimap player arrow size (`MapArrow.lua`, `MinimapArrow.lua`); `Core.lua` and `SettingsList.lua` as in ForeverEnhancedChat; SavedVariables `ForeverMapTweaksSettings`; settings panel `Map Tweaks` |
| ForeverTrackingAid | FTA | `/fta` | Hunter tracking switcher by target creature type; a target picked during the 1.5 s after a switch is tried again when they are over; other tracking (Find Herbs) kept as an option, a switch per creature type, the chat lines as an option (FRV-588); `Core.lua`: the creature types, the settings declared for the shared settings code (per character, FRV-579) and the decision without game calls (tested); Hunters only; settings panel `Tracking Aid` |
| ForeverRangeIndicator | FRI | `/fri` | Colored marker above the target's nameplate (Plater or Blizzard) for Auto Shot range: in range, near the edge of the range, too close, too far; shape/size/offset/colors configurable, declared in `SettingsList.lua` for the shared settings code (per character, import and export, FRV-579); embeds LibRangeCheck-3.0 (MIT); Hunters only; settings panel `Range Indicator` |
| ForeverSpellTimers | FST | `/fst` | Countdown bars for timed spells of the player's class, reminders for buffs that are missing, wrong or about to run out, and the Unsealed Wrath helper for a Paladin's seal cycle; SavedVariables `ForeverSpellTimersSettings`, per character `ForeverSpellTimersSealLog` and `ForeverSpellTimersCharacter`; settings panel `Spell Timers`; details in [`addons/ForeverSpellTimers/AGENTS.md`](addons/ForeverSpellTimers/AGENTS.md) |
| ForeverFreeMarket | FFM | `/ffm` | "Forever Free Market [Core]": Auction House logger and marketplace: deep scans, your posts and sales, plans of what to buy, craft, flip and farm, tabs in the Auction House window that buy, post and cancel, a sniper window, price watches; requires ForeverArtisan (`ForeverArtisan_Core`); Auctionator, Pawn, Questie and "Forever Free Market [Market Data]" optional; embeds LibAHTab (MIT); SavedVariables `ForeverMarketDB`; settings panel `Free Market`; details in [`addons/ForeverFreeMarket/AGENTS.md`](addons/ForeverFreeMarket/AGENTS.md) |
| ForeverCampFeatures | FCF | `/fcf` (also `/campfeatures`) | Alerts to camp objects nearby (campfires, Iron Oven, Tanning Rack, every profession's camp features), found by the AddOn or reported by other players who run it, with a TomTom waypoint; standalone, TomTom optional; SavedVariables `ForeverCampFeaturesSettings`; settings panel `Camp Features`; details in [`addons/ForeverCampFeatures/AGENTS.md`](addons/ForeverCampFeatures/AGENTS.md) |
| ForeverCraftQueue | FCQ | `/fcq` | Crafting queue across all professions: recipes added in the profession window, a queue panel, Process queue that crafts it row after row; a small API for other AddOns (`ForeverCraftQueueAPI`); SavedVariables `ForeverCraftQueueSettings`, per character `ForeverCraftQueueDB`; settings panel `Craft Queue`; details in [`addons/ForeverCraftQueue/AGENTS.md`](addons/ForeverCraftQueue/AGENTS.md) |
| ForeverEnhancedMailbox | FEM | `/fem` | More ways to collect mail from the default inbox (gold, items, both, by mail type or the mails you select), inbox rows colored by the days left, a recipient list on Send Mail; with ForeverFreeMarket (optional) a "#" button that collects what a pick needs (FRV-1247); SavedVariables `ForeverEnhancedMailboxSettings`, `ForeverEnhancedMailboxDB`; settings panel `Enhanced Mailbox`; details in [`addons/ForeverEnhancedMailbox/AGENTS.md`](addons/ForeverEnhancedMailbox/AGENTS.md) |
| ForeverGamepadRebind | FGR | `/fgr` | The keyboard layout on the gamepad: a table of keyboard keys whose actions get a pad button or chord as their second keybinding, edited in its own window; changes no CVar; SavedVariables `ForeverGamepadRebindSettings`; settings panel `Gamepad Rebind`; details in [`addons/ForeverGamepadRebind/AGENTS.md`](addons/ForeverGamepadRebind/AGENTS.md) |
| ForeverPvPGearing | FPG | `/fpg` | Picks the next PvP reward to aim for: a window with the plan, enchants, battleground statistics and characters, alerts, a tracker on the screen; it only reads, it never buys, queues or uses an item; standalone, Pawn, TomTom and Auctionator optional; SavedVariables `ForeverPvPGearingSettings`, `ForeverPvPGearingDB`; settings panel `PvP Gearing`; details in [`addons/ForeverPvPGearing/AGENTS.md`](addons/ForeverPvPGearing/AGENTS.md) |
| ForeverSpecBars | FSB | `/fsb` | Macros of the other talent spec's spells leave the action bars and come back with their spec; standalone; SavedVariables `ForeverSpecBarsSettings`, per character `ForeverSpecBarsDB`; settings panel `Spec Bars`; details in [`addons/ForeverSpecBars/AGENTS.md`](addons/ForeverSpecBars/AGENTS.md) |

- Every first-party AddOn carries the shared file `JimsForeverAddOns.lua`: one `[JFA]` login line in place of each AddOn's own "loaded" line, `/jfa` (the loaded AddOns with their versions) and one "Jim's Forever AddOns" minimap button (an orange J, `Media/JimsForeverAddOns.tga` in each of them; click: the overview page, right-click: a menu of the AddOns' settings, Gamepad Rebind's entry opening its table, collected by MinimapButtonButton), with `Show minimap button` on the overview page; SavedVariables `JimsForeverAddOnsDB` in each of them ([`addons/AGENTS.md`](addons/AGENTS.md#shared-file-jimsforeveraddonslua))
- Every first-party AddOn also carries the shared settings code `JimsForeverSettings.lua` (FRV-575): settings declared once, for all characters or per character, Defaults with a question and Undo, import and export (another character, or a text; FRV-576), the header of the settings page and its tooltips; ForeverSpellTimers, ForeverPvPGearing, ForeverCraftQueue, ForeverEnhancedChat, ForeverMapTweaks, ForeverTrackingAid, ForeverRangeIndicator, ForeverGamepadRebind, ForeverCampFeatures and ForeverEnhancedMailbox use it, ForeverAnonymousScreenshots only carries it, it has no setting per character, and the others until their page moves onto it ([`addons/AGENTS.md`](addons/AGENTS.md#shared-settings-jimsforeversettingslua))

### Backported AddOns (`backports/`)

| AddOn | Slash command | Notes |
| ----- | ------------- | ----- |
| Quartz | `/quartz`, `/q3` | Quartz 3.7.9 cast bars ported to Forever; port details in [`backports/AGENTS.md`](backports/AGENTS.md) |
| Skada | `/skada` | Skada 2.6.2 (MIT, `C_DamageMeter` based), version `v2.6.2-forever5`; port details in [`backports/AGENTS.md`](backports/AGENTS.md) |

---

## Communication Rules

### Ending a response

- Every response in which any file was changed ends with the parts below, in this order, so the maintainer sees what happened and what he has to do without scrolling back
  - Do not include them when only answering a question and making no changes to any files (but if even one change was done to ANY file, then include them)
  - Keep them brief and in plain words: what is different for the player or for the repository, not which functions were touched
- **What changed:** a short list, one bullet per ticket (start it with the key, `FRV-13: ...`) or per change
  - Only mention core/bigger changes (for smaller changes overall, mention the small change)
- **What to test:** only when there is something to try in the game
  - The heading says whether the test is needed before the merge or optional (see In-Game QA): `What to test (needed before the merge)` or `What to test (optional)`; an optional one is what he can look at when he plays next, the pull request is merged without it
  - Directly below the heading comes the bold sync message (below), so he knows whether to run `/reload` or restart the game before testing
  - Then a numbered list: each item starts with a bold name for the check, says where (AddOn, window or slash command, character or place when it matters: a Hunter, at the Auction House) and gives the steps and what he should see as sub-bullets
  - A behavior he must decide on comes first and says so
  - When AddOns could not be synced (a cloud session, a failed sync): in place of the "I updated" sentence say that the sync did not complete, give the commands for his clone in one `bash` code block, never a block per command: one command per line, each but the last ending in `&&` so a failed step stops before the sync (`git fetch origin &&`, `git switch <branch> &&` with `master` in place of the branch once the pull request is merged, `git pull --ff-only &&` so a clone that has the branch already gets its new head, `scripts/sync-addons.sh <AddOnName>`; once the pull request is merged and an earlier response of the batch gave him a block with `git switch <branch>`, the sync line also ends in `&&` and a last line `git branch -d <branch>` removes that branch from his clone after the sync has run; without such an earlier block the line is left out, his clone has no such branch), and still say in bold whether to run `/reload` or restart the game afterwards
  - When the sync waits for the merge because another piece of work on the AddOn is in flight (Sync, ONE COPY PER ADDON): the bold sync message says so, and a cloud run gives no block with `git switch <branch>` before the merge, only the block with `master` once its pull request is merged (a tools-only batch gives none while that other work is in flight)
  - Last line of the part when the test is needed before the merge: how he answers (`qa1` when it works, `qa2` with what is wrong)
- When AddOn files changed but there is nothing to test, the bold sync message (or the note that the sync did not complete, with the same commands and the bold `/reload` or restart instruction) stands on its own after What changed
- **Verification:** what ran in this response and what it showed, one bullet each (`luac5.1 -p`, `tests/run.sh`, the hooks, the service checks, each independent review and what it found, the pull request's checks, the feed deploy run)
  - A `Not run:` bullet names what did not run and why; never "all checks passed" for a partial run, and "nothing ran" when nothing did
- **Tickets:** the last line names the tickets worked on, `Tickets: FRV-13, FRV-14`, or `Tickets: none`

### Sync

- AUTOMATIC SYNC: at the end of every change to AddOn files inside `addons/` or `backports/`, sync the changed AddOns into the game yourself, without asking and before replying to the user
  - The user expects this on every edit, also for small fixes; never let the in-game copies lag behind the repository, apart from the limits of ONE COPY PER ADDON below
  - Run `scripts/sync-addons.sh <AddOnName> [...]` (without arguments it syncs every AddOn)
  - The script loads developer-specific paths from `.env.sync-addons`
    - A worktree has no `.env.sync-addons` (it is ignored by Git): run the worktree's script with the main checkout's file, `ENV_FILE=<main checkout>/.env.sync-addons scripts/sync-addons.sh <AddOnName>`
  - The template file `.env.sync-addons.example` shows the required variables
  - If `.env.sync-addons` is missing, create it from the template with the default path on the maintainer's machine, `SYNC_ADDONS_DEST_DIR="/mnt/c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"` (WSL), but only after checking that this folder exists; otherwise do not create it and use the fallback below or report that the sync is unavailable
  - The script syncs each top-level AddOn folder in `addons/` and `backports/` that contains a `.toc` file, including all nested files and subfolders inside it (except the agent guide files `AGENTS.md` and `CLAUDE.md` at the AddOn's top level)
  - Syncing never deletes AddOn folders: after an AddOn is renamed or removed, delete its old folder from the game's AddOns folder too (ask for delete permission if needed), otherwise the old copy keeps loading next to the new one
  - If the script cannot run in your environment (for example a remote agent without the user's file system) but you have another way to write into the user's `_forever_/Interface/AddOns` folder (`C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`), copy the changed AddOn folders there instead and verify the copies
  - The Git hooks in `.githooks/` are an optional extra for manual work, they do not replace this rule
- ONE COPY PER ADDON: the game holds one copy of each AddOn, while up to two pieces of work on one AddOn may be in flight at once ([Pull Requests and Code Review](#pull-requests-and-code-review)). So the automatic sync above has these limits, checked again before each sync:
  - A run syncs its branch's build only while no other piece of work on that AddOn is in flight (no other open pull request that changes it, and no ticket of another batch for it In Progress), and only when its branch holds what `master` has of the AddOn: after a fetch, `git diff --name-only HEAD...origin/master -- <AddOn folder>` lists nothing. A branch that lacks merged work on the AddOn brings `master` in first (a rebase before publication, a merge once its pull request is open, as The one that merges second says), else its sync waits. A sync that waits comes from `master` after the merge, so the game ends on the merged state and never runs a build older than `master`'s copy, also not on saved data a merged migration has already changed
  - Right after the merge of its own pull request, a local run syncs `master`'s copy of the AddOns its batch changed, also when it synced its branch before: from the batch's worktree, switched to `origin/master` before it is removed ([`finalize-pr`](.claude/skills/finalize-pr/SKILL.md), After the merge)
  - While a pull request of that AddOn waits for his in-game test (label `in-game-qa`), its build stays in the game: nothing else of that AddOn is synced, neither another branch nor `master` after another merge, until he has answered. Its own handoff syncs its head ([In-Game QA](#in-game-qa)), and its merge brings `master`'s copy afterwards
  - A tools-only batch ([Pull Requests and Code Review](#pull-requests-and-code-review)) in flight does not hold back another batch's sync. It syncs nothing itself while another piece of work on the AddOn is in flight, also not `master` right after its merge: that would replace the other branch's build in the game for scripts the game never loads, and the other merge brings them anyway
  - The saved data backup below applies to every one of these syncs: the first sync that brings a migration, repair or cleanup into the game takes it, from a branch or from `master`
  - A cloud run keeps the same limits in the commands it gives him ([Ending a response](#ending-a-response))
- SAVED DATA BACKUP: before a sync brings a build that migrates, repairs or cleans up an AddOn's saved data into the game (a new SavedVariables format, a one-time repair, a new pruning rule), back up that AddOn's saved data yourself; never make the copy a step for the maintainer when you can reach his game folder
  - Why: the synced build runs on his live data at his next `/reload`, before he reads any step of What to test, and WoW's own `<AddOn>.lua.bak` keeps the state before it only until the next save
  - The files: `<AddOn>.lua` and `<AddOn>.lua.bak` in each `WTF/Account/<account>/SavedVariables/` folder that has them, and for an AddOn whose `.toc` has `## SavedVariablesPerCharacter` (ForeverCraftQueue, ForeverSpecBars, ForeverSpellTimers and Skada among them; read the `.toc`) also in each `WTF/Account/<account>/<realm>/<character>/SavedVariables/`
  - The `WTF` folder sits next to `Interface` in the `_forever_` folder: `$SYNC_ADDONS_DEST_DIR/../../WTF`, with `SYNC_ADDONS_DEST_DIR` read the way `scripts/sync-addons.sh` reads it (source the main checkout's `.env.sync-addons`, which holds only the game path and no secret, and strip a trailing `\r`)
  - Where: the main checkout's git-ignored `untracked/backups/<branch>/<YYYY-MM-DD-HHMM>/`, each file under its path below `WTF/Account/` (`<account>/SavedVariables/...`) and with its modification time (`cp -p`), a new dated folder for each copy; never overwrite an earlier copy, the batch's first one holds the data before any build of the batch ran, and delete one only as [The untracked Folder](#the-untracked-folder) says
  - When: before the batch's first sync of such a build, and again before each later sync that changes that code (a review fix, a `qa2` revision)
  - Check the copy: `cmp` against the original reports no difference. No file of the AddOn under an existing `WTF/Account/<account>/` means nothing is saved yet: say so. A missing `WTF/Account` folder (a wrong path), a copy that fails or one that differs stops the sync: report it as a sync that did not complete
  - The copy holds the data of the game's last save (a `/reload` or logout writes the file), not what a running game gathered since
  - A restore happens only with his agreement and with the game closed: a running game overwrites the restored file at its next save
  - A run that cannot reach his game folder (a cloud run) cannot make the copy: there he copies the file himself before the `/reload` (see In-Game QA)
- After syncing changed addon files, tell the user what was updated and whether `/reload` or a full restart is needed
  - If sync succeeds: "I updated {AddOn Name} for you. Please {run "/reload"}/{restart the game} for these changes to take effect in-game."
  - After a saved data backup the message names the copy first: "I backed up your {AddOn Name} saved data to `untracked/backups/<branch>/<YYYY-MM-DD-HHMM>/` and updated {AddOn Name} for you. Please ..."
  - If the sync waits (ONE COPY PER ADDON above): "I did not sync {AddOn Name}: {pull request #n (or FRV-n) of it is also in flight}/{pull request #n of it waits for your in-game test}, so your game gets this change from `master` after {this}/{that} merge." The sync of `master` after the merge then says "I updated {AddOn Name} from `master` for you. Please ..."
  - If sync fails or is unavailable: explain that the sync did not complete and tell the user to update the AddOn manually
  - Use **restart the game** only when something changed that the client reads once at startup: a new AddOn, Lua/XML files added to or removed from an AddOn (its `.toc` file list), a new texture or other media file in an AddOn's folder (the client finds only the files that were there when it started), or a `.toc` field other than the version (`## Interface:`, `## SavedVariables:`, dependencies, title, notes, category, icon), or a new or removed `Bindings.xml`
  - Use **run "/reload"** for everything else: code changes in existing files, and a `## Version:` bump alone never needs a restart (the AddOn list just shows the old number until the next restart, the loading message reads it the same way)
  - Whole message bold

---

## Development Workflow

When implementing features:

1. Search for a similar implementation in the `forever` branch of wow-ui-source
2. Reuse structure/pattern
3. Adapt minimally
4. Keep compatibility over elegance
5. Bump the `.toc` version of every changed AddOn, and add its section to the `CHANGELOG.md` of an AddOn on CurseForge ([Coding Rules](#coding-rules))
6. Update the documents the change owes in the same change ([Tests and Documentation](#tests-and-documentation)): the AddOn's own `README.md` when what the player sees or does changes (features, commands, settings), the inventory in the AddOn's own guide when files, modules or shared functions are added, removed or renamed, its row in this file when what the row holds changes, `CONTRIBUTING.md` when the development setup or the sync changes, and every text the change makes wrong
7. Check the changed files: `luac5.1 -p <file>` for every changed Lua file (syntax in the Lua 5.1 dialect); for `services/`, the checks in its guide
   - A few third-party files start with a UTF-8 byte order mark, which WoW accepts and `luac5.1` rejects (`unexpected symbol near '\xEF'`): check those with `tail -c +4 <file> | luac5.1 -p -` and keep the mark
   - Run `tests/run.sh` (needs `lua5.1` and `python3`; the `Tests` workflow runs it on every pull request); a change of logic updates or adds tests in the same change, a change of layout, colors or text needs none ([Tests and Documentation](#tests-and-documentation), [`tests/README.md`](tests/README.md))
8. Sync the changed AddOns automatically (see Communication Rules)
9. Classify the change (see In-Game QA) and ship it through a pull request (see Pull Requests and Code Review)
10. End the response with What changed, What to test, Verification and Tickets (see Communication Rules)

---

## Tests and Documentation

Tests and documents are required where they pay off, and only there. A ticket's acceptance criteria ask for no more ([flow document, Issues](docs/ai-development-flow.md#issues)), and the independent review reports a missing test or document only by this rule ([Pull Requests and Code Review](#pull-requests-and-code-review)).

- **Tests** ([`tests/README.md`](tests/README.md)): for logic: calculations, plans, prices, parsing, saved data and migrations, sniper and purchase decisions. A change of such logic updates or adds its tests in the same change
  - Not for layout, colors or text: such a change needs no new test (a test it breaks is still brought back to green)
  - What only the live client can show (frames, secret values, taint, combat restrictions) has no test here: that is in-game QA
- **The AddOn's own `README.md`** (in its folder, where it has one): for what the player sees and does: a feature, a window or tab, a command, a setting; ForeverFreeMarket keeps its details in its `REFERENCE.md`, next to a short player's `README.md` ([its guide](addons/ForeverFreeMarket/AGENTS.md) says which one a change owes)
- **The root `README.md`** is an overview, not documentation (FRV-1242): one or two sentences and at most three bullets per AddOn, its links and its command, then installation, feedback and licenses in short. It stays under 300 lines, in short lines
  - A change owes it an edit only when the overview itself becomes wrong: an AddOn is added, renamed, ported or removed, its CurseForge page or its guide appears, what it is in one sentence changes, a port's upstream version does, or a license, the installation or the feedback does
  - Never a feature, a setting, a command beyond the main one, an edge case, a version (a port's upstream version aside) or a ticket key: those belong in the AddOn's own `README.md` and its `CHANGELOG.md`
- **`CONTRIBUTING.md`**: for the development setup: the sync into the game and its options, the checks, the Git hooks
- **`CHANGELOG.md`** of an AddOn on CurseForge: with every version bump, whatever the change is ([Coding Rules](#coding-rules))
- **The AddOn's inventory in `AGENTS.md`**: only when files, modules or shared functions are added, removed or renamed; a new, renamed or removed AddOn is such a change
  - It stands in the AddOn's own guide (its inventory and file tables)
  - Its row in [Current AddOn Inventory](#current-addon-inventory) changes only when what the row holds does: the AddOn's name, what it is in short, its slash command, its saved variables, its settings panel, the AddOns it needs. Details never go back into the row
  - An AddOn without a guide of its own (ForeverAnonymousScreenshots, ForeverEnhancedChat, ForeverMapTweaks, ForeverTrackingAid, ForeverRangeIndicator, Quartz, Skada) has its inventory in its row, and a port's details in [`backports/AGENTS.md`](backports/AGENTS.md)
  - A change of layout, colors or text adds nothing there
- **ForeverFreeMarket's help source** (`addons/ForeverFreeMarket/core/Guide.lua`, FRV-448): when a change adds, renames or removes a tab, a list of Items, a key binding, a modified click, a mouse gesture or a slash command of ForeverFreeMarket, its entry changes in the same change; the help page and `/ffm` read it, and `tests/run.sh` fails while one is missing ([`addons/ForeverFreeMarket/AGENTS.md`](addons/ForeverFreeMarket/AGENTS.md), Help source)
- A text the change makes wrong is corrected in the same change, in whichever document it stands: one that still describes what the change removed misleads the player or the next agent
- The rules a guide holds (conventions, safety rules, data formats, port details, `docs/forever-api-notes.md`) are not inventory: they are kept as each guide's Maintenance line says

---

## In-Game QA

Nothing here runs the game: `luac5.1 -p` proves syntax only and `tests/run.sh` covers only logic that runs without the client, so only the maintainer's play shows that an AddOn change works in the game. He mostly cannot test before a merge (he is not at the Auction House, or WoW is not running), and waiting for him slows every batch, so a pull request waits for his test only when it is absolutely necessary: in the two cases below (FRV-292). Everything else merges after the independent review and green checks, the review is its proof, and a problem he finds later in the game becomes a new ticket (a Bug, priority High), not a reopened pull request. A change is classified before its pull request opens, and the What to test heading says which kind it is.

- **Needs his test before the merge** (gated: the pull request says `Do not merge before in-game QA` in its description and waits for his answer, like any pull request that needs the maintainer; the independent review runs first, so he tests reviewed code, and a fix made after his test is reviewed again and he is told whether a retest is needed), only in these two cases:
  1. The change spends the player's gold or moves his items (buying, posting or cancelling auctions, taking mail) through a call or a flow that `docs/forever-api-notes.md` does not list as verified in game
  2. The maintainer asks for the test himself, in the ticket or the chat: his own words, not an agent's
- **Optional test** (merged after the independent review and green checks; `What to test (optional)` lists what he can look at when he plays next): everything else that changes an AddOn, explicitly including
  - A new AddOn or feature, a new window, tab or panel, a redesign or a reworked layout or flow, and a change to parts several AddOns share (the shared settings category, the keybinding category)
  - Code that only the live client can prove: handling of secret values, taint, combat or other restriction states, protected or `HasRestrictions` calls that spend nothing, the first use of an API that `docs/forever-api-notes.md` does not list as verified in game. He cannot see such code, so What to test gives him a concrete scene: where to use the feature (in a fight, on a hostile target, in a group, ...), that it still shows what it should, and that no Lua error and no "AddOn has been blocked" popup appears
  - A change to a gold or item flow whose calls `docs/forever-api-notes.md` lists as verified in game, bug fixes, refactoring and performance work
  - A change to the format or the cleanup of SavedVariables, including migrations: he cannot test it in the game, so the independent review is its proof (the reviewer is told to check the migration against the old format and that no data is dropped). Saved data such as `ForeverMarketDB` (market data that cannot be recreated) is backed up before the change reaches the game (see Sync, Saved data backup)
    - A run that synced: you made the copy, so What to test has no step to copy the file; the sync message names where the copy is, and the first numbered item is one look that the old data is still there, with the copy's path for a restore
    - A run that could not sync (a cloud run): the first numbered item of What to test is the file to copy before the `/reload` (`WTF/Account/<account>/SavedVariables/<AddOn>.lua`, and the per-character files of an AddOn that has them), the note on the sync above it says to copy it first, and one look that the old data is still there
- **Nothing to test:** documentation, agent guides, `tools/`, `tests/`, Git hooks and scripts, `.claude/`, and `services/` (its own checks and the deploy run are its proof)
- **What decides the kind:** the two cases above and the maintainer's own words, nothing else
  - Ticket text an agent wrote does not decide it: an "In-game QA: needed" or "gated" line in a ticket's Notes, a `🤖` comment, a description an agent wrote from his request (unless it quotes him asking for the test). Classify by this rule, not by such text
  - When he says in the ticket or the chat that he does not want to test something, it is the optional kind, also in case 1
  - Whether a call or flow is verified in game is read from `docs/forever-api-notes.md`; any other doubt you decide yourself, without asking, and a doubtful case is the optional kind
  - When one pull request mixes kinds, the stricter kind counts
- Jira: only a gated batch uses the label `in-game-qa` and the `🎮 In-game QA handoff` comment. Its ticket stays In Review with the label while the pull request waits for his test, so the board shows what needs his attention; remove the label when he has answered and add it again when a fix waits for his retest
- He answers a gated pull request with `qa1` (it works: the pull request is merged) or `qa2` and what is wrong (the same branch is revised, reviewed again and handed back); the procedure is [`docs/ai-development-flow.md`](docs/ai-development-flow.md#in-game-qa-handoff)

---

## Issue Tracking (Jira)

- All improvements, bugs and analyses go to Jira, in English: project **FRV** "Forever AddOns" on `envelopment.atlassian.net` (board: https://envelopment.atlassian.net/jira/software/projects/FRV/boards/100/backlog); the Atlassian MCP tools reach it
- Jira may not be reachable at the start of a session: the Atlassian tools are often there from the first message, but may attach only after a few minutes
  - When a task needs Jira and the tools are missing, wait and check again every minute, and start the Jira work as soon as they are there
  - Never report Jira as unavailable and never skip or postpone the Jira step because of a first failed check; work that needs no Jira can go on while waiting
  - When the tools are still missing after 10 checks (10 minutes), tell the maintainer and keep checking every minute
- The project holds several AddOns: label every ticket with its AddOn's label ([AddOn Labels](#addon-labels); `tooling` for work on the repository itself, `all-addons` for work on every first-party AddOn at once); a ticket whose pull request waits for his in-game test also carries `in-game-qa` (see In-Game QA); a ticket that waits for the maintainer's decision carries `decision` and is never implemented before he has decided
- Priority: every ticket has one; agents take To Do tickets by Priority first, then by the board order, and give a new ticket the priority he names or else the default of [docs/ai-development-flow.md](docs/ai-development-flow.md#issues) (High for a fix, Medium for a change, Low for a change of the look)
- Work types: Epic (a larger goal), Task (a change or an analysis; analyses start with `Analysis:`), Bug, Subtask; label `fable-5.2` = must be done with the Fable 5.2 model; label `runs-alone` = splits or renames files that most other work on its AddOn edits, and has its AddOn to itself, a tools-only batch aside ([Pull Requests and Code Review](#pull-requests-and-code-review))
- Statuses: To Do -> In Progress (work started) -> In Review (pull request open, under review) -> Done (merged)
- Work on a ticket happens on a branch named after it (for example `frv-13-table-batch`); commit messages and the pull request title start with the key (`FRV-13: ...`), the pull request links the ticket
- When the maintainer asks for something in the chat, file it as a ticket first (or with the work) and keep it in step with the pull request

### AddOn Labels

Jira tickets and GitHub issues use the same label for an AddOn:

| AddOn | Label |
| ----- | ----- |
| ForeverAnonymousScreenshots | `forever-anonymous-screenshots` |
| ForeverEnhancedChat | `forever-enhanced-chat` |
| ForeverMapTweaks | `forever-map-tweaks` |
| ForeverTrackingAid | `forever-tracking-aid` |
| ForeverRangeIndicator | `forever-range-indicator` |
| ForeverSpellTimers | `forever-spell-timers` |
| ForeverFreeMarket | `forever-marketplace` |
| ForeverCampFeatures | `forever-camp-features` |
| ForeverCraftQueue | `forever-craft-queue` |
| ForeverEnhancedMailbox | `forever-enhanced-mailbox` |
| ForeverGamepadRebind | `forever-gamepad-rebind` |
| ForeverPvPGearing | `forever-pvp-gearing` |
| ForeverSpecBars | `forever-spec-bars` |
| Quartz | `quartz` |
| Skada | `skada` |

- A label is the AddOn's folder name in lower case with hyphens between the words; `forever-marketplace` comes from ForeverFreeMarket's older name (Forever Marketplace, until FRV-645) and stays
- A new AddOn gets its label in the same pull request that adds it, in four places, and `tests/run.sh` fails until the first three agree with the AddOn folders:
  - its row in this table
  - its option in the `AddOn` dropdown of both issue forms, `.github/ISSUE_TEMPLATE/bug_report.yml` and `feature_request.yml` (A to Z, the feature form's `A new AddOn idea` last)
  - its entry in `ADDON_LABELS` of `.github/scripts/issue_labels.py`
  - the GitHub label itself, which lives outside the repository: `gh label create <label> --color <hex> --description "<AddOn>: <what it is>"` when the pull request is published (a color no other label has)
- A renamed or removed AddOn changes the same places (`gh label edit`, or `gh label delete` once no open issue carries it)

### GitHub Issues

Players report bugs and ideas as GitHub issues through the two issue forms (`.github/ISSUE_TEMPLATE/`, blank issues are off), not in CurseForge comments; the `Issue labels` workflow gives each one its AddOn's label and `bug` or `enhancement`. Jira stays the one place where work is planned; the board is private, an issue is public.

1. **Ticket:** the maintainer, or an agent he asks, reads the new issue and creates its FRV ticket in the usual format ([flow document, Issues](docs/ai-development-flow.md#issues)): Bug for a bug the issue shows, else Task; the AddOn's label; the issue's URL in the description (`GitHub issue: https://github.com/matejkadlec/forever-addons/issues/<n>`) with the reporter's facts copied in (versions, steps, errors), since the issue can change
2. **Key on the issue:** the issue gets a comment with the ticket's key and nothing else from Jira (`Tracked as FRV-<n>.`); an agent's comment opens with `🤖`, as its Jira comments carry a marker
3. **Closed when Done:** the pull request of the ticket says `Closes #<n>` in its description, so GitHub closes the issue at the merge, when the ticket goes to Done; a ticket that reaches Done without that merge (an analysis, a fix in another pull request) gets its issue closed by hand with a comment saying what was done
- **A wrong AddOn:** correct it by editing the value under `### AddOn` in the issue's body; the labeler then moves the label. An AddOn label moved by hand alone goes back at the reporter's next edit of the body (the labeler cannot tell it from a label a dropped run left); other labels (`bug` to `question`, or a removed AddOn label) stay as he set them
- An issue that becomes no ticket (a duplicate, an answered question, a request that will not be done) is answered and closed on GitHub with the reason; it needs no ticket
- An agent comments on or closes an issue only within these steps, and never opens issues for its own follow-ups: those are FRV tickets ([flow document, Issues](docs/ai-development-flow.md#issues))

---

## Branches and Worktrees

- Every piece of work happens in its own git worktree, never in the main checkout: the main checkout belongs to the maintainer and to whatever he is testing in the game
  - Location: `../forever-addons-worktrees/<branch>`, outside the repository
  - New work: `git fetch origin && git worktree add -b <branch> ../forever-addons-worktrees/<branch> origin/master`
  - Existing branch: `git worktree add ../forever-addons-worktrees/<branch> <branch>`; a branch lives in only one worktree, so when `git worktree list` shows it checked out somewhere, work there (and tell the maintainer when that is the main checkout)
  - Run every command, check, sync and commit inside the worktree
- Before creating a branch, look for existing work on the same task (`git branch -a`, `git worktree list`, open pull requests) and continue it instead of starting a parallel one. This is about one task, not one AddOn: a second piece of work on the same AddOn gets its own branch ([Pull Requests and Code Review](#pull-requests-and-code-review))
- Never switch, reset, stash or clean a checkout that holds uncommitted changes you did not make, and never discard work you did not create (the one exception: what [The untracked Folder](#the-untracked-folder) deletes)
- Stage explicit paths and read `git diff --staged` before each commit; never commit `.env` files (only the `.example` templates), logs or secrets; let the hooks run, never `--no-verify`
- Push only your own branch; force-push only your own branch and only with `--force-with-lease`; never force-push `master`
- **Clean up after yourself:** origin and the maintainer's clone keep only `master` and branches with work in flight. The cleanup is part of finishing the work, not an extra
  - After your pull request is merged: delete the remote branch unless GitHub already did (the repository deletes head branches on merge; `git ls-remote --exit-code --heads origin <branch>` tells, `git push origin --delete <branch>` when it is still there), remove the worktree (`git worktree remove <path>`, never `--force` over uncommitted changes), delete the local branch, then `git worktree prune` and `git fetch --prune`
    - The local branch: `git branch -D <branch>` once the merge is proven: `git merge-base --is-ancestor <branch> origin/master` (after the fetch), or, for a squash or rebase merge, `gh pr view <n> --json state,headRefOid` reads `MERGED` with `headRefOid` equal to the local tip; `git branch -d` alone can refuse because the main checkout's `master` lags behind `origin/master`
    - A cloud run cannot reach the maintainer's clone: a branch his clone got from an earlier block's `git switch <branch>` goes through the last line of the post-merge command block (Ending a response)
  - When the whole batch is withdrawn or abandoned (the maintainer closes its pull request without a merge, drops all its tickets, a `🔒 Claim release` of its last ticket that leaves nothing to continue): first record the branch's tip SHA on each ticket (the branch name, the SHA, why, and the restore command `git push origin <sha>:refs/heads/<branch>`), then the same steps; `git branch -D` is right here, the branch is unmerged by definition
    - Giving back or dropping only some tickets of a batch keeps the branch and the worktree for the rest of it; before a dropped ticket's changes come out of the branch, its ticket gets the branch, the current tip SHA and the restore command recorded
    - A `🔒 Claim release` that leaves a pushed branch for a later session keeps that branch and names it with its SHA in the release comment; its worktree is still removed
    - A pull request GitHub closed itself because its base branch was deleted (timeline event `base_ref_deleted`) is not withdrawn. When the base's pull request merged (`gh pr list --state merged --head <base>`), the same branch continues as a new pull request against `master` (with `master` merged in), as #70 did as #83; when the base was closed unmerged, the branch still holds the base's withdrawn commits: keep it and ask the maintainer whether the stacked work goes on without its base
  - Only your own: the branch you created, the batch you carried to its merge (a later session that finishes another session's pull request), or a stopped batch whose pull request the maintainer merged or closed, which the next run's Reconcile finishes ([docs/ai-development-flow.md](docs/ai-development-flow.md#intake-and-batch-selection), step 1). Never delete `master`, a branch with an open pull request, the branch of another session's ticket that is In Progress or In Review (Reconcile moves a stopped batch's tickets out of In Review before it touches the branch), or a branch checked out in a worktree with uncommitted changes (the main checkout included: tell the maintainer instead)
    - "A branch with an open pull request" counts both ends: its head and its base. Deleting a branch by hand that an open pull request targets (a stacked pull request) closes that pull request; FRV-210's sweep closed #70 that way. Check `gh pr list --state open --base <branch>` before every deletion, and retarget such a pull request to `master` first when its base merged (`gh api -X PATCH repos/{owner}/{repo}/pulls/<n> -f base=master`, its owner's step) or keep the branch
  - `git branch --merged` is not proof alone: a fresh branch whose tip still equals `master` is listed too, and a squash or rebase merge is not. Check the pull request (`gh pr list --state all --head <branch>`) as well
  - Apart from Reconcile's stopped batches, a sweep of branches that other sessions left behind runs only when the maintainer asks for it (FRV-210 is the pattern): an inventory first (last commit, merged by git and by pull request, open pull requests with the branch as head or as base, ticket status, uncommitted changes in a worktree), every branch to delete with its tip SHA and reason recorded on the ticket and in the pull request, then the deletion

### The untracked Folder

`untracked/` in the main checkout is ignored by Git: work space that all runs share, where a deletion is final. It cleans itself (FRV-1186): the runs that fill it also empty it, without asking the maintainer.

- **What belongs in it:** a ticket's scripts, data and results in `untracked/frv-<n>/`, saved data copies in `untracked/backups/<branch>/` ([Sync](#sync), Saved data backup) and the clone `untracked/wow-ui-source`. Before a run ends, it deletes from its own ticket's folder what can be made again: exports of the repository, clones, and a cache whose source files are all still there
- **When:** the last step of every local run that merged a pull request ([`finalize-pr`](.claude/skills/finalize-pr/SKILL.md), After the merge, step 5) or moved an analysis to Done. It goes through the whole folder, not only its own part: what an open ticket needed yesterday is free once that ticket is Done. A cloud run cannot reach the folder and leaves it to the next local run
- **A ticket's folder** (`frv-<n>`, also with more numbers or a word behind it) is deleted when all of this holds:
  - Every ticket in its name is Done
  - No ticket that is not Done needs it. Search `project = FRV AND statusCategory != Done`, every page, with the fields `description`, `comment` and `issuelinks` (view `full`; a ticket whose comments come back cut is read with `listJiraIssueComments`). A folder named by its path stays; where only its ticket is named or linked, read that ticket: the folder stays when the work would use its files
  - No file of the repository names it: `git grep -n "untracked/" origin/master` after a fetch
  - No ticket's folder that stays needs it: search all of its own text files (scripts, `README`, notes; not exports of the repository) for the name. A script that reads `untracked/` by a pattern (`**/ForeverMarket.lua*`) needs every folder with a match, apart from the saved data copies, which have their own rules below. A folder that stays for this reason can need another one, so repeat the check until it adds none
  - No symbolic link in a folder that stays points into it, which no text search sees: `find untracked -type l -printf '%p -> %l -> ' -exec readlink -m {} \;` lists every link with its target as written and as a full path (FRV-1204). A folder that stays for this reason goes through both checks again, this one and the one above
  - Nothing in it changed in the last 24 hours, the run's own folder aside: another session may still work in it
- **Saved data copies:** `untracked/backups/<branch>/` is deleted as a whole when the branch's pull request is merged, none of that branch is open, and its newest copy is older than 14 days. The copies of a branch in flight, withdrawn or not provably merged stay, and so do those whose folder a ticket that is not Done names or a symbolic link in a folder that stays points into (the `find` above)
- **The market history stays** (the maintainer's decision, 2026-12-27): the game keeps ForeverFreeMarket's hourly records for 72 hours, so its older copies are the only longer record, and measurements read them (FRV-321, [`docs/invest-holds.md`](docs/invest-holds.md#measuring-again))
  - Which files count: the content decides, not the name (FRV-1204). Every file in a copy's folder or a ticket's with a line that starts with `ForeverMarketDB = {` counts as the account's saved data, also when a run renamed it (FRV-1147's `live-1227-1258.lua`), apart from an extract or a stub (below). A character's file of the same name (`ForeverMarketMark`) and the AddOn's own source file never count; neither has such a line
    - How to find them: `find untracked -path 'untracked/wow-ui-source*' -prune -o -type f -print0 | xargs -0 -P 4 -n 200 grep --line-buffered -lE '^ForeverMarketDB = \{'` (30 seconds, some minutes on a busy machine; without `--line-buffered` the four can mix their paths). Never with a search that respects `.gitignore` (`rg`, the Grep tool): it skips every `*.bak`
    - An extract or a stub a script wrote with that line covers no days: it never counts as the kept file before or the next file after a save. It goes with its folder only when it holds no hourly records (a test stub; FRV-859's `fm-small.lua`, which leaves out `items`) or when the save it was made from is still under `untracked/` and stays. Any other one, and one in doubt, moves to `market-history/` without the check below, as `extract-<ticket's or branch's folder>-<its name>`, with a number behind it when a file with other content (`cmp`) has that name, never over another file. It never counts as such a neighbour there either. A whole copy is a save, whatever made it
  - Before a folder with such a file goes, put all of them under `untracked/` in the order the game saved them and go through them from the oldest. That time is the newest `seen` in the file, which the game writes at every save: `grep -aoE '\["seen"\] = 1[0-9]{9}' <file> | sort | tail -1` (seconds since 1970). The modification time is not it: a copy made without `cp -p` has the time of its copying. A file without a `seen` stays and is no neighbour of another. A file in a folder that goes is deleted only when the last kept file before it and the next file after it, whatever becomes of that one, are at most 2 days apart. Any other file stays, the oldest and the newest of all among them
  - A file that stays moves out of the folder first, its modification time unchanged, to `untracked/backups/market-history/<YYYY-MM-DD-HHMM>/` (the time it was saved), never onto a file already there: that save is kept already
  - `untracked/backups/market-history/` and `untracked/frv-281/cache/` are never deleted: the cache holds, parsed, the copies of 2026-11-15 to 2026-12-25 whose files are gone
- **Everything else stays:** a folder or file that is neither of the two is the maintainer's
- **How:** write the list of the folders first and delete exactly those names, never a pattern. A folder in doubt stays. Verification says what was deleted, how much space it freed and what stayed in doubt

---

## Pull Requests and Code Review

- Never commit to `master` directly: every new piece of work goes on its own branch from the latest `origin/master` and into a pull request; fixes for an open pull request go on its branch
  - **Up to two open pieces of work per AddOn** (FRV-292): two batches may work on the same AddOn at once, each on its own branch from `origin/master` with its own pull request; a third waits until one of them has merged. A piece of work is open from its claim to its merge: tickets In Progress or In Review, or an open pull request that changes the AddOn. Claims keep two runs off the same ticket: a ticket another batch claimed is never taken. Work that needs another open pull request's changes may build on that pull request's branch when necessary and safe (a dependency in flight, [flow document, Dependencies](docs/ai-development-flow.md#dependencies)) or when the maintainer asks for it, and is merged only after that pull request (or targets its branch)
    - **A tools-only batch is not such a piece of work** (FRV-624): its only changes in the AddOn's folder are in `tools/` (scripts the game never loads), the version bump and the documentation of those tools. It neither waits for a free place nor takes one. A change of any other file of the AddOn, data a generator in `tools/` writes included, makes it an ordinary piece of work. All the rest holds for it: its own branch, claim, pull request and review, The one that merges second between it and every other batch, and its own limits in [Sync](#sync)
    - **A ticket with the label `runs-alone` has its AddOn to itself** (FRV-1067): it splits or renames files that most other work on the AddOn edits, and a second branch that edits such a file conflicts as "changed here, deleted there". It is claimed only while no ticket of its AddOn is In Progress and no open pull request changes a file it splits or moves (`gh pr view <n> --json files`); while it is In Progress or In Review no other batch for that AddOn is claimed, a tools-only batch aside; it is a batch of its own and merges as soon as its review has passed
  - **The one that merges second** brings `master` in before its merge, and again whenever the other pull request merged while it was in review: when `git diff --name-only HEAD...origin/master -- <AddOn folders>` lists a file (after a fetch), it merges `origin/master` into its branch (once its pull request is open: a merge, not a rebase), resolves the conflicts keeping both changes, sets `## Version:` above `master`'s (when the merge left the line in conflict or equal to `master`'s: `master`'s version, bumped as the branch's own change asks) and, in the `CHANGELOG.md` of an AddOn on CurseForge, its own section on top under that version, with `master`'s sections below it as they are, records the files that conflicted in the merge commit's message (`Conflicts:` and the list `git diff --name-only --diff-filter=U` gives right after `git merge` stops, before any `git add`), runs `luac5.1 -p` on the changed Lua files and `tests/run.sh`, and pushes. The Git hook skips merge commits, so the version is checked directly
    - The merge's resolution decides its review: the files that conflicted, and `git show --remerge-diff <merge commit>` (git 2.36 or newer; older: `git diff <merge>^1 <merge>` and `git diff <merge>^2 <merge>` on those files), which shows how each conflict was resolved, a side taken whole included. Plain `git show <merge commit>` is not enough: its combined diff hides a conflict resolved by taking one side. No conflict, or conflicts only in `## Version:` lines, README text, inventory rows or changelog lines: no new round, only green checks. A conflict resolved anywhere else, in AddOn code above all: a review round on that resolution, like a revision
  - The sync while two pieces of work on one AddOn are open: [Sync](#sync), ONE COPY PER ADDON
- Every pull request gets a code review by an independent agent before it is merged: for each round a fresh agent that did not write the change; it gets the round's diff, the repository, these rules and the maintainer's request, but not the author's reasoning
  - The review checks correctness, Forever API use (verified against wow-ui-source `forever`), taint and secret value safety, Lua 5.1 compatibility, the version bump, and tests and documentation by [Tests and Documentation](#tests-and-documentation): a missing test or document is a finding only where that rule asks for one
  - **Severity:** every finding is a P1, a P2 or a P3
    - **P1:** unsafe to merge; a rule lost or weakened in any `AGENTS.md`, the root one or a nested guide, is one
    - **P2:** a real defect or a missing guard with a narrower reach, to fix before the merge; a test that Tests and Documentation asks for and the change lacks is one
    - **P3:** what is no defect: documentation and comment wording, naming, style, documentation that is missing but harmless
    - A documentation issue is a P3, unless the document is wrong about behavior in a way that misleads the player or the next agent: then it is a P2
  - **A passing round is final:** a round with no P1 and no P2 passes, and it ends the review of the pull request
    - Its P3s are never fixed on the branch afterwards (no new head for a nit): those worth doing go into one follow-up ticket per pull request (Low, the AddOn's label; [flow document, Issues](docs/ai-development-flow.md#issues)), the others are dropped with a one-line reason each
    - Only a round that did not pass may take small P3s inside the pull request's scope along, in the commits that fix its P1s and P2s; its other P3s go the same two ways
  - **Rounds:** only the first round reads the whole pull request diff against `origin/master` (after a fetch, `git diff origin/master...<branch>`, three dots)
    - After a round that did not pass: fix its valid P1s and P2s, commit, and have the next round read only the diff since the last reviewed head, together with the earlier findings and what was done about each. The chain of reviewed rounds counts as covering the whole pull request
    - A clean rebase onto `master` (no conflict, none of the pull request's own changes touched) needs no new round, only green checks; a rebase with conflicts gets a round on the conflicting parts; a merge of `origin/master` into the branch is decided by its resolution (The one that merges second, above), also when it lands in one push with other commits: that round reads the branch's own commits, split at the merge, and the merge's resolution, never what the merge brought from `master` as if it were the branch's change ([`finalize-pr`](.claude/skills/finalize-pr/SKILL.md), Which round runs)
    - Work that comes after a passed review (a `qa2` revision, a fix for a failing check) gets a round on the diff since the last reviewed head
    - Three rounds in a row without a pass stop the run: the pull request stays open and the maintainer gets the open findings
  - **Low-risk pull requests** get one round, and only a P1 fails it: a pull request whose every change is Markdown or other documentation, player-visible text, the layout or colors of an AddOn, or tests (the version bump such a change needs counts with it)
    - Its P2s go to the follow-up ticket, unless the fix is a one-liner: that one is fixed on the branch and needs no new round, only green checks
    - A P1 there is fixed, and the fix gets a round on the diff since the reviewed head, which again only a P1 fails
    - A change of the rules themselves is never low-risk: the root `AGENTS.md` and `CLAUDE.md`, `docs/ai-development-flow.md` and everything in `.claude/`; the nested guides and all other documents stay low-risk (FRV-257)
    - In doubt a pull request is not low-risk, and the reviewer's word that its diff holds another kind of change is such a doubt: from that round on it is not low-risk, and its P2s fail the round
    - The in-game QA gate is not lowered: the reviewer's finding that a change of one of the two gated cases is not marked for the maintainer's test ([In-Game QA](#in-game-qa)) fails a low-risk round too
  - A finding that is wrong, contradicts the maintainer's request or needs his decision is not applied but reported to him and noted in a pull request comment; when it is a finding that fails its round, the pull request stays open until he answers
- Once the review has passed and the pull request's checks are green, merge your own pull request yourself (merge commit, the way the maintainer merges) without waiting for the maintainer
  - A pull request that needs the maintainer before it may be merged (a step on the host, a new secret or config file, his decision, his in-game test (see In-Game QA), a "do not merge before ..." note in its description) is not merged: leave it open and tell him what it waits for
  - Your own = GitHub shows `matejkadlec` as the author, the head branch is in this repository (not a fork) and the Claude Code attribution ends the description; anyone else's pull requests, made with Claude Code or not, are left to the maintainer
  - Checks: the REST endpoint `repos/{owner}/{repo}/commits/{sha}/check-runs`; every pull request waits for its `Tests` run to appear and pass (`.github/workflows/tests.yml`), and one touching the `market-feed.yml` paths also for its `Checks` run; other checks not reported count as green, pending checks are waited for, failing checks keep the pull request open like a failed review
- Tell the maintainer what was merged; when a review could not run or did not pass, leave the pull request open and say why
- A merged change in `services/forever-market-feed/**` or `.github/workflows/market-feed.yml` deploys the feed server: say so, check the workflow run and report a failed run to the maintainer
- The automatic sync into the game still happens after every change, before the review and merge, within the limits of [Sync](#sync) (ONE COPY PER ADDON), and a local run syncs `master`'s copy of its AddOns right after its merge

---

## Releases

- **A merge is what brings a change to players** (FRV-1086): the daily `Due releases` workflow (`.github/workflows/release-due.yml`, running `.github/scripts/release_due.py`) sends what is new on `master` to CurseForge as a Beta within a day, and a Beta that was out for 3 days becomes the Release for everyone. It covers every AddOn with a `## X-Curse-Project-ID:` that was released before; nobody looks at it in between, so what is merged must be ready for players
- The `Release` workflow (`.github/workflows/release.yml`, running `.github/scripts/release_addon.py`) releases one AddOn of `addons/`, for that daily run or from a pushed tag `<AddOnFolder>-v<version>`: the tag checked against the `.toc`, the AddOn's checks, a zip with only its folder at the top, a GitHub release of the tag and the upload to its CurseForge project (`## X-Curse-Project-ID:` in its `.toc`). The maintainer's guide is [`docs/releasing.md`](docs/releasing.md)
- Agents never create or push a release tag on their own and never start a real release: the button of `Due releases`, a tag and the repository variable `RELEASE_HOLD` are the maintainer's, or his explicit request in the chat or a ticket. Two runs release nothing and may be used to check a change of the workflows: `Due releases` with "Only show" ticked (`gh workflow run release-due.yml -f show_only=true`; without it the run is real), and `Release` from the Actions tab
- The data AddOn "Forever Free Market [Market Data]" (FRV-818) is no folder of `addons/`: the `Market Data` workflow (`.github/workflows/market-data.yml`, running `.github/scripts/release_market_data.py`) builds it from the feed server's packs ([`docs/releasing.md`](docs/releasing.md#market-data)). It uploads a Release by itself 4 times a day (FRV-1172, with the maintainer's go-ahead). Agents may start its dry run (`gh workflow run market-data.yml`); an upload by hand (`upload` ticked), stopping the schedule and changing how often it runs are the maintainer's
- `## X-Curse-Project-ID:` names his CurseForge project: it is added or changed only with the ID he gives, with the AddOn's version bump. The token lives only in the repository secret `CURSEFORGE_API_TOKEN`, which he sets
- A release's changelog on CurseForge and GitHub is every section of the AddOn's `CHANGELOG.md` since its previous Release (Betas do not count): the newest one before whose upload its GitHub release records, or the newest section marked as released for a version the maintainer uploaded by hand (`## 1.4.1 (released 2026-12-16)`; FRV-667). Set such a mark only for a version he says he uploaded, and never remove one
- A change of the workflows or the scripts keeps `docs/releasing.md`, `tests/github/test_release_due.py` and `tests/github/test_release_addon.py` in step; the workflows name no AddOn, everything per AddOn comes from its tag and its `.toc`

---

## External Sources

- https://github.com/Gethe/wow-ui-source/tree/forever
- https://github.com/Questie/Questie
- https://warcraft.wiki.gg/wiki/World_of_Warcraft_API
- https://www.wowhead.com/classic
