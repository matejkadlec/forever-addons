# Forever Addons

## Context

- This project contains multiple WoW AddOns for **WoW: Forever** (Blizzard's vanilla-based game, internal project name **Camelot**)
- WoW: Forever runs the **modern Mainline client and API** (retail 12.x FrameXML) with Camelot overrides, while the game content (classes, spells, talents, creature types) is vanilla
  - `WOW_PROJECT_ID == WOW_PROJECT_CAMELOT` (`18`), `.toc` interface version `16001` (client 1.60.x)
  - NOT WotLK 3.3.5a, NOT Classic Era, NOT plain retail: AddOn access to combat data is restricted (secret values, no combat log)
- First-party AddOns live in `addons/`; third-party backported AddOns live in `backports/`
- `services/` holds programs that run outside the game: `services/forever-market-feed` feeds ForeverMarket from the Battle.net API and has a deployed server part (see its guide)
- `art/` holds the sources of the AddOns' own art, kept out of the AddOn folders so no release zip ships them: `jims-forever-addons-icon-512.png`, the source of the minimap button's icon ([`addons/AGENTS.md`](addons/AGENTS.md#shared-file-jimsforeveraddonslua))
- `tests/` holds the tests of logic that runs without the game client (ForeverMarket's diff and records, shared with the feed service): `tests/run.sh`, details in [`tests/README.md`](tests/README.md)
- `.github/` holds the workflows (among them `Release`, which packages an AddOn from a tag and uploads it to CurseForge, [Releases](#releases)), the issue forms players report through and their labeler, and the pull request template ([GitHub Issues](#github-issues)); [`README.md`](README.md) is written for visitors (getting the AddOns, feedback, licenses), [`CONTRIBUTING.md`](CONTRIBUTING.md) for contributors (rules for pull requests, the development setup)
- There is no copy of the Blizzard UI source in this repository

## Guide Map

This file holds the rules for the whole repository. Before changing a subtree, also read the nearest nested guide; a nested guide adds rules for its subtree and never weakens this file.

| Guide | Holds |
| ----- | ----- |
| [`addons/AGENTS.md`](addons/AGENTS.md) | First-party AddOns: naming and `.toc`, chat messages, settings panels, slash commands, the shared file `JimsForeverAddOns.lua` (login line, `/jfa`, minimap button) |
| [`addons/ForeverMarket/AGENTS.md`](addons/ForeverMarket/AGENTS.md) | ForeverMarket: feature inventory, `/fm` commands, data, coupling with the feed |
| [`addons/ForeverCraftQueue/AGENTS.md`](addons/ForeverCraftQueue/AGENTS.md) | ForeverCraftQueue: files, the profession window it hooks, Process queue's steps, its API for other AddOns, saved data, the ATSW rule |
| [`addons/ForeverEnhancedMailbox/AGENTS.md`](addons/ForeverEnhancedMailbox/AGENTS.md) | ForeverEnhancedMailbox: files, the mail frame it hooks, a collection's steps and stops, its automatic start, the selection of mails, the row colors, the recipient list, the safety rules (COD, no delete or return, the take calls as globals) |
| [`addons/ForeverGamepadRebind/AGENTS.md`](addons/ForeverGamepadRebind/AGENTS.md) | ForeverGamepadRebind: files, why the pad's keybindings did not fire with the Gamepad UI, the rules of Save (nothing overwritten, only its own removed), the override keybindings, the window, `/fgr debug` |
| [`addons/ForeverPvPGearing/AGENTS.md`](addons/ForeverPvPGearing/AGENTS.md) | ForeverPvPGearing: files, the reward and enchant data and their generators, the picks not bought with Honor, the saved data, prices and the character's readings, the battleground log, the plan's rules, `/fpg debug`, the rule that it only reads |
| [`backports/AGENTS.md`](backports/AGENTS.md) | Backported AddOns: rules and the port details of Quartz and Skada |
| [`services/forever-market-feed/AGENTS.md`](services/forever-market-feed/AGENTS.md) | The feed service: what it is, checks, deploy, documentation duties |
| [`docs/AGENTS.md`](docs/AGENTS.md) | Rules for the documents in `docs/`; index in [`docs/README.md`](docs/README.md) |

- [`SKILLS.md`](SKILLS.md) describes the reusable workflows; agent delivery (taking tickets from Jira to a merged pull request) follows [`docs/ai-development-flow.md`](docs/ai-development-flow.md) through the skills `flow1`, `flow2`, `qa1`, `qa2` and `finalize-pr` in `.claude/skills/`, with the read-only reviewer `.claude/agents/pr-reviewer.md`. Starting one of them authorizes its commits, pushes, pull requests, merges of its own pull requests, Jira updates, and the comments on and closing of GitHub issues that [GitHub Issues](#github-issues) describes
- [`CLAUDE.md`](CLAUDE.md) imports this file and adds what only Claude Code sessions need; the shared Claude Code configuration (hooks) is versioned in `.claude/`
- Each folder with a nested guide also has a one line `CLAUDE.md` (`@AGENTS.md`), so Claude Code loads the guide when it works in that folder: add one next to every new nested guide
- The agent guide files `AGENTS.md` and `CLAUDE.md` directly in an AddOn's folder (`addons/<AddOn>/`, `backports/<AddOn>/`) are not AddOn files: they are not synced into the game and need no version bump; anywhere deeper in an AddOn they count as AddOn files, so keep them at the top

---

## Core Rules (VERY IMPORTANT)

- ALWAYS verify APIs against the `forever` branch of https://github.com/Gethe/wow-ui-source
  - Clone it shallowly outside the repository or into the gitignored `untracked/` folder, never commit it:
    `git clone --depth 1 --branch forever https://github.com/Gethe/wow-ui-source untracked/wow-ui-source`
  - API documentation: `Interface/AddOns/Blizzard_APIDocumentationGenerated/` (functions, events, secret value flags, restrictions)
  - Camelot overrides: `Camelot/` folders and `[Game]` entries in Blizzard `.toc` files take precedence over `Mainline/`
- Read `docs/forever-api-notes.md` before writing code, it lists verified Forever-specific behavior
- IMPORTANT: Keep this file, the nested guides, `README.md` and `CONTRIBUTING.md` updated when AddOns are added, removed, renamed, backported, or when user-facing behavior, slash commands, settings, installation/sync behavior, screenshots, or documentation-relevant details change; [Tests and Documentation](#tests-and-documentation) says which document a change owes

### Interpretation Rules

- If a function or event is documented in `Blizzard_APIDocumentationGenerated/` or used by Blizzard's Lua → it **exists**
- If it is NOT there → assume it does not exist on Forever, or that it is protected (for example `CastSpellByName`)
- Check the documentation flags before using a function:
  - `SecretWhen...` / `SecretReturns` → results can be secret values, guard them with `issecretvalue`
  - `HasRestrictions` → only call it from user actions (clicks) and never in combat
- Retail API exists on Forever, retail **game data** does not (spell IDs, talents, creature types are vanilla)

### API Safety Rules

- NEVER hallucinate API functions
- NEVER assume an API works on Forever just because it exists on retail; check secret value flags and restrictions
- NEVER assume Classic Era API (`GetTrackingTexture`, `CombatLogGetCurrentEventInfo`, `UnitAura`, ...) exists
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
- Split large addon main files into folders/modules when adding a substantial subsystem, but avoid tiny one-off files
- Keep code compatible with the Lua 5.1 dialect used by WoW
- Add simple yet descriptive one line comments to the code
- Never write fields onto Blizzard frames that handle secret data and never replace Blizzard functions; use `hooksecurefunc` and `HookScript` (see `docs/forever-api-notes.md`, Taint)
- Every value that can be secret is checked with `issecretvalue` before it is compared or used in math
- Bump `## Version:` (semantic versioning) whenever any file of an AddOn changes; the `pre-commit` hook enforces it
- **Changelog of an AddOn on CurseForge** (FRV-666): every AddOn with a `## X-Curse-Project-ID:` has a `CHANGELOG.md` in its folder; AddOns not on CurseForge need none
  - Every change that bumps such an AddOn's version adds a section for the new version at the top: `## <version>` and, below it, what changed for the player in plain words, without ticket keys or internal names; a change a player cannot see gets one short line (`- Internal: ...`)
  - One section per merged change: when the version goes up again on the same branch (a review fix, `master` merged in), its section's heading goes up with it
  - The change that gives an AddOn its project ID (its first release) also creates its `CHANGELOG.md`
  - A release publishes every section since the AddOn's previous release, so a missing section is a change the players never hear of; format and marks: [`docs/releasing.md`](docs/releasing.md#the-changelog). `tests/run.sh` fails when an AddOn on CurseForge has no file or no section for its `.toc` version
- **CurseForge link of an AddOn** (FRV-670): once an AddOn's CurseForge page is public, its link goes into the root `README.md`, both into Get the AddOns and near the top of the AddOn's own section; while the project waits for CurseForge's approval it is left out. How to tell that it is public: [`docs/releasing.md`](docs/releasing.md#afterwards-on-curseforge)
- Update `## Interface:` when the WoW: Forever client changes its interface version (first-party and backported AddOns alike)
- Licenses: the first-party AddOns and the rest of the repository are All Rights Reserved (the root [`LICENSE`](LICENSE)); every first-party `.toc` carries `## X-License: All Rights Reserved`, and an AddOn released on its own (CurseForge) has a copy of the root `LICENSE` in its folder ([`addons/AGENTS.md`](addons/AGENTS.md#naming-and-toc-rules)). Backported AddOns and third-party code embedded in a first-party AddOn (a `Libs/` folder) keep their own license file and headers untouched and are listed with their licenses in the root `LICENSE` and the README's Licenses section; a newly embedded library is added to both
- A one-time migration, repair or cleanup of saved data marks the data it has done with a version number (ForeverMarket's `r.buysRepair`). A build synced into the game runs on the maintainer's live data at his next `/reload`, also in the middle of a review, so when the migration's logic changes after a build with it was synced (a review fix, a `qa2` revision), bump the mark and give data at the earlier mark a path to the fixed result; when the earlier result cannot be mended, tell him and offer the backup (see Sync). Otherwise the fixed build skips the data the earlier one already marked (FRV-102)
- A one-time repair or migration compares its mark with `>=`, never `==`: data at its number or above is left alone, so an older release a player goes back to does not repair again what a newer build repaired, nor write its lower number over the newer one (FRV-437)

---

## Current AddOn Inventory

### First-Party AddOns (`addons/`)

| AddOn | Shortname | Slash command | Notes |
| ----- | --------- | ------------- | ----- |
| ForeverTweaks | FTW | `/ftw` | Minimap zone text size/hide, chat input font size, chat history on plain Up/Down, world map and minimap player arrow size, anonymous mode for screenshots (`/ftw anon`: player and pet names, chat and player tooltips hidden, the name CVars saved in `ForeverTweaksDB` and restored exactly); settings panel `Tweaks` |
| ForeverTrackingAid | FTA | `/fta` | Hunter tracking switcher by target creature type (renamed from ForeverTracking `/ftr` in 2.0.0); Hunters only; settings panel `Tracking Aid` |
| ForeverRangeIndicator | FRI | `/fri` | Colored marker above the target's nameplate (Plater or Blizzard) for Auto Shot range: in range, close to min/max range, too close, too far; shape/size/offset/colors configurable; embeds LibRangeCheck-3.0 (MIT); Hunters only; settings panel `Range Indicator` |
| ForeverSpellTimers | FST | `/fst` | Countdown bars for timed spells of the player's class (ForeverHawkTimer `/fht` until 1.3.4, FRV-644): the registry `Spells.lua` holds one entry per tracked spell (class, spell IDs, `aura` or `cast` tracking, duration, how many at once, color, texts) and is all a new spell needs; `Core.lua` the tracking without game calls (tested); now Paladin seals (one bar with the seal's icon and name, the time from the buff, in combat, where the client hides the buff, from the cast, and the buff's aura instance ID tells when it ends) and Summon Hawk (up to 2 hawks, 18 s each, from the player's `UNIT_SPELLCAST_SUCCEEDED`); the Unsealed Wrath helper above the seal bar (FRV-833, Paladins with that talent): the next step of the seal cycle for the main hand's base speed (`SealCycle.lua`: the seal pair, the Echo stacks and the steps without game calls, tested; `SealHelper.lua`: its frame, talent, weapon speed from the tooltip, in combat the stacks counted from `PLAYER_SWING` and `UNIT_COMBAT`), one on/off setting; one group of bars, the one that ends first on top, moved in Edit Mode (own overlay on the `EditMode.Enter`/`Exit` callbacks, snaps to the screen's horizontal center within Blizzard's magnetism range when `Snap to Elements` is on), shared width/height/icon, on/off and color per spell; settings panel `Spell Timers` with a tab General and one per class of `Spells.lua` (FRV-834) |
| ForeverMarket | FM | `/fm` | "Forever Marketplace [Core]" (FRV-1, 1.50): Auction House logger and marketplace (deep scans, your posts and sales, sniper window on key `Y` (both default keys taken at the first login, also from another action, the chat naming what lost its key, FRV-414), marketplace window on key `U` with Blizzard's tabs at its bottom edge (FRV-25) in four colored groups, Market, Auction House, Character and Overview (FRV-329), each one joined piece (FRV-333), each tab hideable in the settings' Tabs tab (FRV-330), main filters in the filter row (FRV-326), a Sell tab that posts what you hold from the table (FRV-50), a Buy tab of lists (the plan's AH purchases, flips, Favorites, Watchlist, a row's "Show on Buy tab", a search that also asks the AH) with live prices that stay while you buy, the selected item's listings and a bar that adds up its units (FRV-97) and buys them, a commodity with one click and single auctions one per click (FRV-496), where a click on any other tab's row leads at the AH (FRV-503), tooltips on hover (those of inputs, dropdowns and checkboxes only while Shift is held, as an option, FRV-604), a character dropdown beside the profession one on Picks, Craft and Learn with a Character column (whose recipes count; one character, the logged-in one by default, or all, FRV-622), one switch for every tab, Auto-refresh: off, only Refresh makes a plan; on, also the triggers ticked in Settings > General, among them what you set on any tab (Refresh glows while something waits, FRV-673, FRV-721, FRV-765), an amount per pick you can set (the next plan is made around it, kept by new plans with "Keep edits", a status icon after Expected, FRV-188), "Freeze this plan" in a pick's row menu (that pick stays as shown while the others update, saved per character, FRV-404), a pick you act on accepted: frozen, with its progress "3/10" and a green row once completed (FRV-626), "Hide plan from Picks" for a set time (FRV-627), a pick that uses the units another pick makes before it buys them (FRV-722), row tooltips whose sections the settings' Tooltips tab chooses per tab (FRV-546), sticky row tooltips on Ctrl+Alt+click, a craft row's recipe in its profession window on Ctrl+click, the row clicks yours to change in Settings > General > Keybinds (`core/Clicks.lua`, FRV-709, FRV-710) and per-tab filters dialogs (the global filters gone in 1.78, FRV-277), a row menu in groups with an "Add item to Picks..." dialog (your number and max price per material as a set pick) and a "Snipe materials..." dialog (the missing units to the sniper within its budget left today), "Add plan to sniper" on Picks (FRV-381 to FRV-383), a Rarities dropdown on Picks, Craft, Flip and Items (FRV-278), item tooltip cost section by origin ("You have N": bought, crafted, from a vendor, held before Forever Marketplace (FRV-423) and looted at no cost; FRV-395, FRV-396) from the moving average cost of the units you hold (FRV-88) with one Sell at least per unit, what they cost after the AH cut without a deposit, a priority setting each for the Marketplace and the Sniper window (Standard, Above the game's windows, Above all windows; FRV-219), material prices never under their average cheapest price of the last 8 hours (FRV-196), a plan that chooses its own number of picks unless "Let the plan choose the number of picks" is off (FRV-268), its picks ordered by the Picks formula of a dropdown on the Picks tab (Optimized profit, Maximize PPG, Maximize PPH: gold against a pick's time, FRV-368, FRV-369), an Upgrades tab of gear on the AH that beats what you wear, scored by the optional Pawn (its Upgrade checkbox also lists the gear that is none, FRV-244; its Set checkbox counts item set bonuses and lists set bundles, FRV-289), with a buy window on Shift+click at the AH (`/fm upgrades`, FRV-203 to FRV-205), BIS (the biggest upgrade of each slot) or BCS (the best deal of each slot, FRV-605), the gear in your bags and bank only a set bundle's free piece (FRV-206, no row since FRV-605), a Level up list on Learn, a route to a skill (Profitable, Cheapest, Balanced or Fastest; `trade/Leveling.lua`, `ui/LevelUp.lua`, FRV-539), an Items tab of every item with prices ("Database" until 1.88), found by Ctrl+Click on any item (FRV-77; the Inventory actions on an item anywhere, with keys for the item under the mouse, FRV-711 to FRV-713), whose dropdown shows the Watchlist, Favorites and Ignored lists instead, the tabs they were until 1.88 (FRV-328), an Auctions tab of your auctions (time left, Undercut and Ahead from the newest full view of the item, per "of the ..." variant for gear, sold ones green and expired ones red until you open your mailbox, only what the AH told, FRV-136; cancelled at the AH by a row's ban icon or one per click by Cancel undercut, an Undercut scan for fresh prices each time the AH opens, FRV-51), a Flip tab of the three strategies a backtest on the saved data kept (Underpriced, Buy-out, Dip; FRV-135, FRV-279, measured in FRV-274; one rule with Flip picks, `tools/fm_analyze.py flips` measuring it again, FRV-139, FRV-281) and the Vendor flips (the Vendor tab until 1.88, FRV-327), price watches (Drops to, Rises to, Changes by, from any row's menu or `/fm watch`, checked after scans, feed imports and searches, one chat line per check with links; FRV-145; a text on the screen, a sound and an optional taskbar flash, FRV-147; their levels on the item history's chart, FRV-148; "Snipe at <price>" from a watch, "Watch price instead" on a sniper row and a sniped item's Drops to silent, FRV-149) and their Watchlist, a list of the Items tab (`/fm watchlist`, FRV-146), a Farm tab of farming areas, the places of a zone where many mobs worth killing stand together, from Questie's map (`trade/FarmAreas.lua`, FRV-700, FRV-701), a gather log of your herb picks and ore vein hits whose herb nodes and ore veins the Farm tab lists (FRV-524, FRV-525, FRV-538), a seed log of your herb seed plants and combines (FRV-526) and a herb seed's worth in its tooltip, Sell, Plant, Combine 2 and Best, which Farm's herb nodes count it at (FRV-528), Auctionator price feed, a guided tour for a new player: `/fm tour` or Start the tour on the settings' About tab, offered once on a new install, FRV-159 to FRV-161, and a help page: the `?` in the marketplace's title bar, `/fm help` or the settings' Open help, which shows it above the settings, read from the help source `core/Guide.lua`, FRV-448 to FRV-450, FRV-459); requires ForeverArtisan (`ForeverArtisan_Core`, FRV-175); SavedVariables `ForeverMarketDB`; settings panel `Marketplace` (also the gear in the marketplace's title bar, FRV-249) with "Enable marketplace" / "Enable sniper" (`/fm on`, `/fm off`, `/fm market`, `/fm sniper`; FRV-253) and a Settings scope, All characters or This character, for its plan settings (FRV-254), the tabs' filters being always each character's own (FRV-674); full inventory in [`addons/ForeverMarket/AGENTS.md`](addons/ForeverMarket/AGENTS.md) |
| ForeverCampFeatures | FCF | `/fcf` (also `/campfeatures`) | Alerts to camp objects nearby (campfires, Iron Oven, Tanning Rack, every profession's camp features) found as soon as the client tells (checks 4 a second): a known recipe's spell focus requirement met (in range), the soft interact target while the player's interact key is on or with a gamepad (in range, no CVar changed), an object's world tooltip, read again when its name arrives (`TOOLTIP_DATA_UPDATE`) and by the checks (hover), a nameplate naming one (in sight), reports of other players running it over a hidden AddOn channel or guild and group (shared), the channel a temporary one joined once the channel list is quiet, kept behind the player's own channels (moved with `C_ChatInfo.SwapChatChannelsByChannelIndex`), in no chat window (chat filters), an earlier version's permanent channel on number 1 moved behind and left once per character (FRV-287), and left at once by `/fcf off` or both sharing options off; a fixed priority per feature in `Data.lua` (1 highest to 3, FRV-263) orders at most 3 alert lines with a smaller "... and X more Camp Features" line, one sound per burst, the chat's 3 lines per burst, and picks TomTom's arrow (the highest-priority find of your zone, then the nearest, then the newest, FRV-264); `/fcf debug timing` measures each alert's delay (FRV-262); text on a rounded background a quarter of the screen above the center (font, size, text and background color with opacity, position by a Move preview, Test), a sound picked from every `SOUNDKIT` sound (Raid Warning by default), TomTom waypoint (a hover find's where you stood; a waypoint never takes TomTom's arrow by itself: unless `TomTom waypoint arrows` is off, the arrow points at the find picked by priority as above and moves to the next by the same rule when you reach it (TomTom's arrival distance), its waypoint is removed or it expires, never at a find where you stand (in range, soft target, hover or nameplate: reached at once), with a red note in the settings while TomTom's own arrow is disabled) or chat coordinates without TomTom, each known object alerting once, also when you come back to its zone (`Alert me only once per feature`, on by default, with `Reset on reload` under it), 15 minute expiry; scrolling settings page whose feature list is grouped by profession (a line between the groups, a click on a profession's name switches its group) and has a search that greys out what does not match; standalone, TomTom optional, All Rights Reserved, written for CurseForge (player README in its folder); SavedVariables `ForeverCampFeaturesSettings`; settings panel `Camp Features` |
| ForeverCraftQueue | FCQ | `/fcq` | Crafting queue across all professions: two rows above Create All in the profession window, Add All to Queue (Create All's count) and Open Queue, then Add to Queue (the count box's number, as Blizzard's Create; FRV-384), the add buttons setting a queued recipe to their count and off with materials for none, queue panel opened on request (or automatically by option, off by default), docked right of the profession window or free (rows with count, up / down, remove, short materials with their tooltip, counted with what the rows above use and make, and orange with a click that queues what you can craft from your bags above the row, FRV-789, Clear queue with an in-panel confirmation), Process queue (button and key binding) crafts the queue row after row, each row as one batch, another profession opened when a row needs it (`C_TradeSkillUI.CraftRecipe` / `OpenTradeSkill`, FRV-220); the game blocks a craft without a key press (seen in game, FRV-238), so after each batch the run waits with "Continue", its key or a mouse wheel step, and a refusal it learned stays over client updates, Stop after the current batch, a status line that names why a run stopped, a bag space line when the queue's products do not fit (the queue played through craft by craft with the slots it frees: orange with what to stack or move to the Reagent Bag, red with the slots missing; `Space.lua`, `Bags.lua`, FRV-653), crafts leave the queue on `UNIT_SPELLCAST_SUCCEEDED`, done line and sound; idea from ATSW, no ATSW code; a small API for other AddOns (`ForeverCraftQueueAPI`, FRV-647), with which ForeverMarket's Ctrl+click adds its craft picks; SavedVariables `ForeverCraftQueueSettings`, per character `ForeverCraftQueueDB`; settings panel `Craft Queue`; details in [`addons/ForeverCraftQueue/AGENTS.md`](addons/ForeverCraftQueue/AGENTS.md) |
| ForeverEnhancedMailbox | FEM | `/fem` | More ways to collect mail from the default inbox: an arrow right of Open All opens a menu with "Collect gold" (the money of every mail) and "Collect items" (every item while the free slots of the normal bags stay above "Keep free bag slots", 0 to 20, default 5, special bags and the reagent bag never counted, FRV-656, and past it an item that fits whole into a stack you carry, FRV-349), "Collect gold and items" (per mail its money, then its items; at the bag limit the money of the mails left, `/fem all`, FRV-351), each with what waits, and "Mail types" (AH sold, won, expired, cancelled, outbid, other mail; the three take only from the types switched on, `/fem types`, FRV-348); items and gold are also collected by themselves once per visit when the mailbox opens (a setting each, both on by default, FRV-603, FRV-661); a checkbox on each inbox row selects mails for "Collect selected (N)" (everything in them; "Clear selection", `/fem selected`, `/fem clear`; the selection follows a mail by its header, not its index, cleared when the mailbox closes; `Selection.lua`, FRV-352); a run that has taken the list shown waits for the next inbox list and goes on (`CanCheckInbox` / `CheckInbox`, FRV-350); one take per step from `OnUpdate` (0.3 s apart and no command pending, like Open All), COD and GM mail never touched (COD read from the index's header right before every call), no mail deleted or returned, `TakeInboxMoney` / `TakeInboxItem` called as globals at call time, a mail that does not empty in two tries skipped, one chat line per run (what was collected, from how many mails, why it stopped, what is left); the arrow is a stop sign while a run goes; a line in an inbox row's tooltip names the modified click that takes the whole mail (Blizzard's own Shift+click); the inbox rows colored by the days the mail has left (green, orange under the warning threshold, red under 1 day; `RowColors.lua`, FRV-657); a recipient list on Send Mail from an arrow right of the To box (all your alts of the realm, also those only the game's own list of your characters names, FRV-660, the recorded ones of the other faction left out, and beside them the last recipients, with level and class; `Recipients.lua`, `RecipientList.lua`, FRV-658); a mail with gold, nothing attached and no subject gets the subject "gold" by itself (`GoldSubject.lua`, FRV-672); no dependency on ForeverMarket; SavedVariables `ForeverEnhancedMailboxSettings`, `ForeverEnhancedMailboxDB` (characters, recipients, players seen); settings panel `Enhanced Mailbox` with the tabs General, Inbox and Send Mail; details in [`addons/ForeverEnhancedMailbox/AGENTS.md`](addons/ForeverEnhancedMailbox/AGENTS.md) |
| ForeverGamepadRebind | FGR | `/fgr` | The keyboard layout on the gamepad (FRV-227): a table of keyboard keys whose actions get a pad button or chord (LT = Shift, RT = Ctrl) as their **second** keybinding, the maintainer's layout as the default; edited in its own movable window while you play (`/fgr`, the Jim's Forever AddOns menu, a key binding): press the chord on the pad or pick it from a list, Save writes into the keybindings in use (account or character, shown in Options > Keybindings), never overwrites one (red rows say why), removes only what it wrote (a cleared row, `/fgr off`), waits for the end of combat; with the Gamepad UI on the bound rows are also priority override keybindings of its own frame, so they win over the Gamepad UI's context while no gamepad menu has the pad, and LT/RT's action set switching is blocked; the right mouse button's row runs Interact With Mouseover; `/fgr debug` prints every pad press and what it runs; changes no CVar; SavedVariables `ForeverGamepadRebindSettings`; settings panel `Gamepad Rebind`; details in [`addons/ForeverGamepadRebind/AGENTS.md`](addons/ForeverGamepadRebind/AGENTS.md) |
| ForeverPvPGearing | FPG | `/fpg` | Picks the next PvP reward to aim for (designed in FRV-663): a window (`/fpg`, a key binding, the Jim's Forever AddOns menu; `Window.lua`, FRV-681) with Honor, rank and marks, the aim, the next steps, what is owned and the selected reward's details (right-click pins or skips), one line that says what to do for a step (`Advice.lua`, FRV-682), alerts each with a switch (the aim can be bought, after a battleground, Honor, marks and the week's Rank Points at their caps; `Alerts.lua`, `/fpg alerts`), the way to the vendor (TomTom, else the map's pin; `/fpg way`) and the aim's offer highlighted in the merchant window; the plan, also by `/fpg plan` (FRV-680), from what a reward adds to the gear (Pawn's scale, else built-in weights; set bonuses; bundles of a set's pieces, a blue piece with its seal) for the hours until it can be paid and its rank is reached, with the PvP trinket first as an option, `/fpg pin`, `unpin`, `skip`, `weights`, `trinket`; gear that Honor does not buy (Undermine Reals, quests, reputation; `Data/Picks.lua`, `Picks.lua`, FRV-683), which competes with the Honor rewards for its slot, with an option (`/fpg picks`); the three best enchants of a slot (`/fpg enchants <slot>`; `Data/Enchants.lua` generated by `tools/build_enchants.py`, `Data/EnchantValues.lua`, FRV-684), in the window beside the selected reward and in the Enchants tab for what is worn, with materials, cost by Auctionator's prices and which of the player's characters can make it (`EnchantAdvice.lua`, `Recipes.lua`, `EnchantsTab.lua`, `/fpg enchants advice`, `mine`, FRV-685); a log of the last 500 battlegrounds per character from the readings before and after each (result, length, queue, Honor, marks, Rank Points, the own scoreboard row where the client lets it be read), one chat line after each, `/fpg games` and `/fpg rates` (per game and hour, with and without the queue; FRV-679); the window's Battlegrounds tab (`Stats.lua`, `StatsTab.lua`, FRV-686: what to queue for, the week's Rank Points against the cap, a table per battleground for this week, 7 days or all time, the last 20 games, a reset); a tracker on the screen with the aim's Honor, marks and short line (`Tracker.lua`, `/fpg tracker`, FRV-687) and the item's place in the plan on its tooltip (`/fpg tooltip`); a three-line "Sold by" block (vendor, place, price) on the tooltip of every PvP item, in place of ForeverArtisan's long line on these items only (`Tooltip.lua`, FRV-775); `/fpg prices` (what every reward of your class costs; shipped per slot in `Data/Prices.lua`, confirmed by reading the PvP vendor, whose price wins, FRV-677), what each character has read from the game at login and on change (Honor, marks in bags and bank, rank, Rank Points a week, owned rewards) with purchases and used seals noticed in the chat and a history (`Character.lua`, FRV-678), `/fpg debug` (what the client answers now and what is saved; hidden values as "secret") and the reward data of every class and both factions (`Data/Items.lua`, generated from the client's tables by `tools/build_data.py`, FRV-676: items, sets with their bonuses, the seals, the ranks, marks and currencies); it only reads, it never buys, queues or uses an item; SavedVariables `ForeverPvPGearingSettings`, `ForeverPvPGearingDB` (a table per character, the prices seen); settings panel `PvP Gearing`; details in [`addons/ForeverPvPGearing/AGENTS.md`](addons/ForeverPvPGearing/AGENTS.md) |

- Every first-party AddOn carries the shared file `JimsForeverAddOns.lua`: one `[JFA]` login line in place of each AddOn's own "loaded" line, `/jfa` (the loaded AddOns with their versions) and one "Jim's Forever AddOns" minimap button (an orange J, `Media/JimsForeverAddOns.tga` in each of them; click: the overview page, right-click: a menu of the AddOns' settings, Gamepad Rebind's entry opening its table, collected by MinimapButtonButton), with `Show minimap button` on the overview page; SavedVariables `JimsForeverAddOnsDB` in each of them ([`addons/AGENTS.md`](addons/AGENTS.md#shared-file-jimsforeveraddonslua))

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

- AUTOMATIC SYNC (VERY IMPORTANT): at the end of EVERY change to AddOn files inside `addons/` or `backports/`, sync the changed AddOns into the game yourself, without asking and before replying to the user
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
- ONE COPY PER ADDON (VERY IMPORTANT): the game holds one copy of each AddOn, while up to two pieces of work on one AddOn may be in flight at once ([Pull Requests and Code Review](#pull-requests-and-code-review)). So the automatic sync above has these limits, checked again before each sync:
  - A run syncs its branch's build only while no other piece of work on that AddOn is in flight (no other open pull request that changes it, and no ticket of another batch for it In Progress), and only when its branch holds what `master` has of the AddOn: after a fetch, `git diff --name-only HEAD...origin/master -- <AddOn folder>` lists nothing. A branch that lacks merged work on the AddOn brings `master` in first (a rebase before publication, a merge once its pull request is open, as The one that merges second says), else its sync waits. A sync that waits comes from `master` after the merge, so the game ends on the merged state and never runs a build older than `master`'s copy, also not on saved data a merged migration has already changed
  - Right after the merge of its own pull request, a local run syncs `master`'s copy of the AddOns its batch changed, also when it synced its branch before: from the batch's worktree, switched to `origin/master` before it is removed ([`finalize-pr`](.claude/skills/finalize-pr/SKILL.md), After the merge)
  - While a pull request of that AddOn waits for his in-game test (label `in-game-qa`), its build stays in the game: nothing else of that AddOn is synced, neither another branch nor `master` after another merge, until he has answered. Its own handoff syncs its head ([In-Game QA](#in-game-qa)), and its merge brings `master`'s copy afterwards
  - A tools-only batch ([Pull Requests and Code Review](#pull-requests-and-code-review)) in flight does not hold back another batch's sync. It syncs nothing itself while another piece of work on the AddOn is in flight, also not `master` right after its merge: that would replace the other branch's build in the game for scripts the game never loads, and the other merge brings them anyway
  - The saved data backup below applies to every one of these syncs: the first sync that brings a migration, repair or cleanup into the game takes it, from a branch or from `master`
  - A cloud run keeps the same limits in the commands it gives him ([Ending a response](#ending-a-response))
- SAVED DATA BACKUP (VERY IMPORTANT): before a sync brings a build that migrates, repairs or cleans up an AddOn's saved data into the game (a new SavedVariables format, a one-time repair, a new pruning rule), back up that AddOn's saved data yourself; never make the copy a step for the maintainer when you can reach his game folder
  - Why: the synced build runs on his live data at his next `/reload`, before he reads any step of What to test, and WoW's own `<AddOn>.lua.bak` keeps the state before it only until the next save
  - The files: `<AddOn>.lua` and `<AddOn>.lua.bak` in each `WTF/Account/<account>/SavedVariables/` folder that has them, and for an AddOn with `## SavedVariablesPerCharacter` (Skada) also in each `WTF/Account/<account>/<realm>/<character>/SavedVariables/`
  - The `WTF` folder sits next to `Interface` in the `_forever_` folder: `$SYNC_ADDONS_DEST_DIR/../../WTF`, with `SYNC_ADDONS_DEST_DIR` read the way `scripts/sync-addons.sh` reads it (source the main checkout's `.env.sync-addons`, which holds only the game path and no secret, and strip a trailing `\r`)
  - Where: the main checkout's git-ignored `untracked/backups/<branch>/<YYYY-MM-DD-HHMM>/`, each file under its path below `WTF/Account/` (`<account>/SavedVariables/...`), a new dated folder for each copy; never overwrite or delete an earlier copy, the batch's first one holds the data before any build of the batch ran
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
6. Update the documents the change owes in the same change ([Tests and Documentation](#tests-and-documentation)): `README.md` when what the player sees or does changes (features, commands, settings, setup/sync behavior), the AddOn's inventory in `AGENTS.md` (this file and its nested guide) when files, modules or shared functions are added, removed or renamed, and every text the change makes wrong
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
- **`README.md`** (the root one, and the AddOn's own where it has one): for what the player sees and does: a feature, a window or tab, a command, a setting, installation and sync; ForeverMarket keeps its details in its `REFERENCE.md`, next to a short player's `README.md` ([its guide](addons/ForeverMarket/AGENTS.md) says which one a change owes)
- **`CHANGELOG.md`** of an AddOn on CurseForge: with every version bump, whatever the change is ([Coding Rules](#coding-rules))
- **The AddOn's inventory in `AGENTS.md`** (its row in [Current AddOn Inventory](#current-addon-inventory), and the inventory and file tables of its own guide): only when files, modules or shared functions are added, removed or renamed; a new, renamed or removed AddOn is such a change
  - A change of layout, colors or text adds nothing there
- **ForeverMarket's help source** (`addons/ForeverMarket/core/Guide.lua`, FRV-448): when a change adds, renames or removes a tab, a list of Items, a key binding, a modified click, a mouse gesture or a slash command of ForeverMarket, its entry changes in the same change; the help page and `/fm` read it, and `tests/run.sh` fails while one is missing ([`addons/ForeverMarket/AGENTS.md`](addons/ForeverMarket/AGENTS.md), Help source)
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
  - Ticket text an agent wrote does not decide it, whether written before this rule or after: an "In-game QA: needed" or "gated" line in a ticket's Notes, a `🤖` comment, a description an agent wrote from his request (unless it quotes him asking for the test). Classify by this rule, not by such text
  - When he says in the ticket or the chat that he does not want to test something, it is the optional kind, also in case 1
  - Whether a call or flow is verified in game is read from `docs/forever-api-notes.md`; any other doubt you decide yourself, without asking, and a doubtful case is the optional kind
  - When one pull request mixes kinds, the stricter kind counts
- Jira: only a gated batch uses the label `in-game-qa` and the `🎮 In-game QA handoff` comment. Its ticket stays In Review with the label while the pull request waits for his test, so the board shows what needs his attention; remove the label when he has answered and add it again when a fix waits for his retest
- He answers a gated pull request with `qa1` (it works: the pull request is merged) or `qa2` and what is wrong (the same branch is revised, reviewed again and handed back); the procedure is [`docs/ai-development-flow.md`](docs/ai-development-flow.md#in-game-qa-handoff)

---

## Issue Tracking (Jira)

- All improvements, bugs and analyses go to Jira, in English: project **FRV** "Forever AddOns" on `envelopment.atlassian.net` (board: https://envelopment.atlassian.net/jira/software/projects/FRV/boards/100/backlog); the Atlassian MCP tools reach it
- Jira is not reachable at the start of a session: in every session the Atlassian tools attach only after a few minutes
  - When a task needs Jira and the tools are missing, wait and check again every minute, and start the Jira work as soon as they are there
  - Never report Jira as unavailable and never skip or postpone the Jira step because of a first failed check; work that needs no Jira can go on while waiting
  - When the tools are still missing after 10 checks (10 minutes), tell the maintainer and keep checking every minute
- The project holds several AddOns: label every ticket with its AddOn's label ([AddOn Labels](#addon-labels); `tooling` for work on the repository itself, `all-addons` for work on every first-party AddOn at once); a ticket whose pull request waits for his in-game test also carries `in-game-qa` (see In-Game QA); a ticket that waits for the maintainer's decision carries `decision` and is never implemented before he has decided
- Priority: every ticket has one; agents take To Do tickets by Priority first, then by the board order, and give a new ticket the priority he names or else the default of [docs/ai-development-flow.md](docs/ai-development-flow.md#issues) (High for a fix, Medium for a change, Low for a change of the look)
- Work types: Epic (a larger goal), Task (a change or an analysis; analyses start with `Analysis:`), Bug, Subtask; label `fable-5.2` = must be done with the Fable 5.2 model
- Statuses: To Do -> In Progress (work started) -> In Review (pull request open, under review) -> Done (merged)
- Work on a ticket happens on a branch named after it (for example `frv-13-table-batch`); commit messages and the pull request title start with the key (`FRV-13: ...`), the pull request links the ticket
- When the maintainer asks for something in the chat, file it as a ticket first (or with the work) and keep it in step with the pull request

### AddOn Labels

Jira tickets and GitHub issues use the same label for an AddOn:

| AddOn | Label |
| ----- | ----- |
| ForeverTweaks | `forever-tweaks` |
| ForeverTrackingAid | `forever-tracking-aid` |
| ForeverRangeIndicator | `forever-range-indicator` |
| ForeverSpellTimers | `forever-spell-timers` |
| ForeverMarket | `forever-marketplace` |
| ForeverCampFeatures | `forever-camp-features` |
| ForeverCraftQueue | `forever-craft-queue` |
| ForeverEnhancedMailbox | `forever-enhanced-mailbox` |
| ForeverGamepadRebind | `forever-gamepad-rebind` |
| ForeverPvPGearing | `forever-pvp-gearing` |
| Quartz | `quartz` |
| Skada | `skada` |

- A label is the AddOn's folder name in lower case with hyphens between the words; `forever-marketplace` is ForeverMarket's older name and stays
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
- Never switch, reset, stash or clean a checkout that holds uncommitted changes you did not make, and never discard work you did not create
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

---

## Pull Requests and Code Review

- Never commit to `master` directly: every new piece of work goes on its own branch from the latest `origin/master` and into a pull request; fixes for an open pull request go on its branch
  - **Up to two open pieces of work per AddOn** (FRV-292): two batches may work on the same AddOn at once, each on its own branch from `origin/master` with its own pull request; a third waits until one of them has merged. A piece of work is open from its claim to its merge: tickets In Progress or In Review, or an open pull request that changes the AddOn. Claims keep two runs off the same ticket: a ticket another batch claimed is never taken. Work that needs another open pull request's changes may build on that pull request's branch when necessary and safe (a dependency in flight, [flow document, Dependencies](docs/ai-development-flow.md#dependencies)) or when the maintainer asks for it, and is merged only after that pull request (or targets its branch)
    - **A tools-only batch is not such a piece of work** (FRV-624): its only changes in the AddOn's folder are in `tools/` (scripts the game never loads), the version bump and the documentation of those tools. It neither waits for a free place nor takes one. A change of any other file of the AddOn, data a generator in `tools/` writes included, makes it an ordinary piece of work. All the rest holds for it: its own branch, claim, pull request and review, The one that merges second between it and every other batch, and its own limits in [Sync](#sync)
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
  - These rules (FRV-256) apply to a pull request that was already open from its next round: its recorded rounds count as reviewed, so that round reads only the diff since the last reviewed head
- Once the review has passed and the pull request's checks are green, merge your own pull request yourself (merge commit, the way the maintainer merges) without waiting for the maintainer
  - A pull request that needs the maintainer before it may be merged (a step on the host, a new secret or config file, his decision, his in-game test (see In-Game QA), a "do not merge before ..." note in its description) is not merged: leave it open and tell him what it waits for
  - Your own = GitHub shows `matejkadlec` as the author, the head branch is in this repository (not a fork) and the Claude Code attribution ends the description; anyone else's pull requests, made with Claude Code or not, are left to the maintainer
  - Checks: the REST endpoint `repos/{owner}/{repo}/commits/{sha}/check-runs`; every pull request waits for its `Tests` run to appear and pass (`.github/workflows/tests.yml`), and one touching the `market-feed.yml` paths also for its `Checks` run; other checks not reported count as green, pending checks are waited for, failing checks keep the pull request open like a failed review
- Tell the maintainer what was merged; when a review could not run or did not pass, leave the pull request open and say why
- A merged change in `services/forever-market-feed/**` or `.github/workflows/market-feed.yml` deploys the feed server: say so, check the workflow run and report a failed run to the maintainer
- The automatic sync into the game still happens after every change, before the review and merge, within the limits of [Sync](#sync) (ONE COPY PER ADDON), and a local run syncs `master`'s copy of its AddOns right after its merge

---

## Releases

- The `Release` workflow (`.github/workflows/release.yml`, running `.github/scripts/release_addon.py`) releases one AddOn of `addons/` from a pushed tag `<AddOnFolder>-v<version>`: the tag checked against the `.toc`, the AddOn's checks, a zip with only its folder at the top, a GitHub release of the tag and the upload to its CurseForge project (`## X-Curse-Project-ID:` in its `.toc`). The maintainer's guide is [`docs/releasing.md`](docs/releasing.md)
- Agents never create or push a release tag on their own, and never run the workflow as a real release: tagging is the maintainer's step, or his explicit request in the chat or a ticket. A dry run (Actions -> Release -> Run workflow) releases nothing and may be used to check a change of the workflow
- `## X-Curse-Project-ID:` names his CurseForge project: it is added or changed only with the ID he gives, with the AddOn's version bump. The token lives only in the repository secret `CURSEFORGE_API_TOKEN`, which he sets
- A release's changelog on CurseForge and GitHub is every section of the AddOn's `CHANGELOG.md` since its previous release: its newest release tag before, or the newest section marked as released for a version the maintainer uploaded by hand (`## 1.4.1 (released 2026-12-16)`; FRV-667). Set such a mark only for a version he says he uploaded, and never remove one
- A change of the workflow or the script keeps `docs/releasing.md` and `tests/github/test_release_addon.py` in step; the workflow names no AddOn, everything per AddOn comes from its tag and its `.toc`

---

## External Sources

- https://github.com/Gethe/wow-ui-source/tree/forever
- https://github.com/Questie/Questie
- https://warcraft.wiki.gg/wiki/World_of_Warcraft_API
- https://www.wowhead.com/classic
