# First-Party AddOns (`addons/`)

> **Scope:** the first-party Forever AddOns in this folder. The root [`AGENTS.md`](../AGENTS.md) (API verification, coding rules, version bump, automatic sync, pull requests) applies here and is not repeated.
>
> **Maintenance:** update this guide when a naming, `.toc`, chat, settings panel or slash command convention changes, the lists of current icons and slash commands when an AddOn changes them, and the shared files' sections when `JimsForeverAddOns.lua` or `JimsForeverSettings.lua` changes.

The AddOn inventory is in the root guide. ForeverMarket, ForeverCraftQueue, ForeverEnhancedMailbox, ForeverGamepadRebind and ForeverPvPGearing have their own guides: [`ForeverMarket/AGENTS.md`](ForeverMarket/AGENTS.md), [`ForeverCraftQueue/AGENTS.md`](ForeverCraftQueue/AGENTS.md), [`ForeverEnhancedMailbox/AGENTS.md`](ForeverEnhancedMailbox/AGENTS.md), [`ForeverGamepadRebind/AGENTS.md`](ForeverGamepadRebind/AGENTS.md), [`ForeverPvPGearing/AGENTS.md`](ForeverPvPGearing/AGENTS.md).

---

## Naming and `.toc` Rules

- First-party AddOns are named `Forever{AddonName}`, for example `ForeverTweaks` or `ForeverTrackingAid`; the name part does not have to be two words
- Each AddOn picks a unique three letter shortname starting with `F` (used for the chat prefix and the slash command)
- Each AddOn is fully standalone, no cross-AddOn dependencies; the one exception is ForeverMarket, which requires the third-party ForeverArtisan (`## Dependencies: ForeverArtisan_Core` since 1.48, the maintainer's decision on FRV-164, FRV-175)
- `## X-Curse-Required-Dependencies:` / `## X-Curse-Optional-Dependencies:` (comma separated CurseForge project slugs) declare the relations the `Release` workflow sends with an upload ([`docs/releasing.md`](../docs/releasing.md)); `## Dependencies:` names folders, a relation names a project, so an AddOn that requires another declares both
- `## X-Release-Exclude:` (comma separated folders and files relative to the AddOn's folder, for example `tools, REFERENCE.md`) names the developer files that the `Release` workflow leaves out of the AddOn's zip (FRV-429, [`docs/releasing.md`](../docs/releasing.md#what-the-zip-leaves-out)); a name Git does not track there, or one that the game loads (the `.toc`, a file it lists, `Bindings.xml`), stops the release, and the sync still copies everything into the game
- Each AddOn carries the shared file `JimsForeverAddOns.lua` as the first file of its `.toc`, its icon `Media/JimsForeverAddOns.tga` and `JimsForeverAddOnsDB` in its `## SavedVariables:` (see [Shared file](#shared-file-jimsforeveraddonslua))
- Required `.toc` fields for first-party AddOns:
  ```ini
  ## Interface: 16001
  ## Title: |cFFFF8000Forever|r {Addon Name}
  ## Notes: One sentence description.
  ## Category: Jim's Forever AddOns
  ## IconTexture: Interface\Icons\{IconName}
  ## Author: Matej Kadlec (https://github.com/matejkadlec)
  ## Version: 1.0.0
  ## X-License: All Rights Reserved
  ## X-Repository: https://github.com/matejkadlec/forever-addons
  ## SavedVariables: Forever{AddonName}Settings, JimsForeverAddOnsDB
  ```
  - `## X-License: All Rights Reserved`: first-party AddOns are All Rights Reserved, like the rest of the repository (the root `LICENSE`); an AddOn released on its own (CurseForge, `## X-Curse-Project-ID:`) also carries a copy of the root `LICENSE` in its folder, as ForeverCampFeatures, ForeverCraftQueue, ForeverEnhancedMailbox, ForeverMarket, ForeverPvPGearing and ForeverSpellTimers do, so the notice travels with its download. A third-party library embedded in an AddOn (`Libs/`) keeps its own license file and header and is listed in the root `LICENSE` and the README's Licenses section
  - `## X-Curse-Project-ID: <id>` (after `## X-Repository:`) only for an AddOn the maintainer put on CurseForge: the `Release` workflow uploads its releases to that project ([`docs/releasing.md`](../docs/releasing.md)); it is set only with the ID he gives, and an AddOn without it is released on GitHub only. The change that adds it also creates the AddOn's `CHANGELOG.md` (below)
  - `ForeverTweaks` keeps its historical `ForeverTweaksDB` SavedVariables name, `ForeverMarket` uses `ForeverMarketDB` (it stores market data, not only settings)
  - `ForeverMarket`'s title is `|cFFFF8000Forever|r Marketplace |cFF0070DD[Core]|r` (FRV-1, 1.50): the AddOn is named "Forever Marketplace [Core]", the blue `[Core]` sets it apart from its planned modules (FRV-53) and is not part of its window titles ("Forever Marketplace", "Forever Marketplace Sniper"); its folder, `ForeverMarketDB` and `/fm` keep their names
  - `## Category: Jim's Forever AddOns` groups all first-party AddOns under one collapsible header in the AddOn list (`Blizzard_AddOnList/AddonList.lua`, the header's right-click menu enables/disables the whole category); keep the exact same text in every AddOn
  - `## IconTexture:` gives every AddOn its own icon in the AddOn list instead of the question mark; use the icon of a spell or item that exists in WoW: Forever (vanilla icons or the icons of Forever's own spells), current icons: Tweaks `Trade_Engineering`, Tracking Aid `Ability_Tracking`, Range Indicator `Ability_Hunter_EagleEye`, Spell Timers `INV_Misc_PocketWatch_01`, Marketplace `INV_Misc_Coin_02`, Camp Features `Spell_Fire_Fire` (the campfire icon), Craft Queue `INV_Misc_Note_01`, Enhanced Mailbox `INV_Letter_15`, Gamepad Rebind `INV_Misc_Gear_01`, PvP Gearing `INV_Jewelry_TrinketPVP_01` (the Alliance insignia), Spec Bars `Ability_DualWield`
- Key bindings go in the AddOn's `Bindings.xml` (the client loads it from the AddOn folder, it is not listed in the `.toc`) with `category="Jim's Forever AddOns"`, names in `BINDING_NAME_*` globals
- Bump `## Version:` (semantic versioning) whenever any file of an AddOn changes; the `pre-commit` hook enforces it
- An AddOn with a `## X-Curse-Project-ID:` (now ForeverCampFeatures, ForeverCraftQueue and ForeverEnhancedMailbox) has a `CHANGELOG.md` in its folder, and every version bump adds a section for the new version at the top (FRV-666; the rule is in the root guide's [Coding Rules](../AGENTS.md#coding-rules)). An AddOn not on CurseForge needs none; ForeverPvPGearing has one already, for its first release ([its guide](ForeverPvPGearing/AGENTS.md#release)). The file ships in the release zip, and players read it on CurseForge:
  ```markdown
  ## 1.5.0

  - Other AddOns can now add recipes to your queue
  ```
  - One line per change the player can notice, from their side ("Mails about to expire are red"), without ticket keys, file, function or event names
  - Nothing they can notice: one line such as `- Internal: preparation for automatic updates on CurseForge, nothing changes in the game`
  - A heading holds the version and nothing else; only a version the maintainer uploaded by hand also has `(released <date>)` ([`docs/releasing.md`](../docs/releasing.md#the-changelog))
- Once its CurseForge page is public, an AddOn's link goes into the root `README.md`, into Get the AddOns and near the top of its own section (FRV-670; the rule is in the root guide's [Coding Rules](../AGENTS.md#coding-rules)). The player README in an AddOn's folder is an AddOn file: a link there comes with a version bump
- Update `## Interface:` when the WoW: Forever client changes its interface version

---

## WoW Chat Message Rules

- These rules apply to first-party Forever AddOns in `addons/`
- Backported AddOns in `backports/` keep their original chat/message style unless intentionally fixed
- All addon chat messages use a `[SHORTNAME]` prefix
- Prefix `[SHORTNAME]` is **all orange** (`|cFFFF8000`)
  - Format: `|cFFFF8000[PREFIX]`
- Regular message text: **yellow** (`|cFFFFFF00`)
- Important values (names, creature types, numbers): **orange** (`|cFFFF8000`)
- Error text: **red** (`|cFFFF0000`) with same orange prefix, body starts with `Failed to ...`
- Messages are built by a `FormatMessage(prefix, msg, value)` / `FormatErrorMessage(prefix, msg)` pair (ForeverTweaks wraps them with a fixed prefix as `FTW.FormatMessage(msg, value)` / `FTW.Print`)
- No AddOn prints a loading message of its own: the shared file prints one line for all of them at every load (`[JFA] Jim's Forever AddOns: 5 loaded [versions]`, with one AddOn `[JFA] Jim's Forever AddOns: ForeverTweaks v1.8.0 loaded`; see [Shared file](#shared-file-jimsforeveraddonslua))
  - The versions are read from the `.toc` via `C_AddOns.GetAddOnMetadata`
  - An AddOn that has something to say at every load registers one line, printed right under the `[JFA]` line with the `[JFA]` prefix in the chat colors above: `JimsForeverAddOns:RegisterLoginLine(addonName, "Name: ...")`, or a function that returns the text when it is printed (nil: nothing). ForeverMarket's key line (FRV-1, FRV-176) is a function that prints its line itself with `FM.Print` (`[FM] Forever Marketplace: press U to open the marketplace, Y to open the sniper window`, from the current bindings: FRV-1 asks for the AddOn's own chat style) and returns nil, so the shared file adds nothing; while the bindings are not loaded at `PLAYER_LOGIN` it prints the same line once they load. A later `VERSION` keeps calling a registered function only where its line belongs (`PrintLoginLines`), since ForeverMarket's prints when it is called

---

## Settings Panel Rules

- First-party AddOns with settings register under `Esc -> Options -> AddOns -> Jim's Forever AddOns` (same name as the AddOn list category)
- The shared `Jim's Forever AddOns` parent category is created by whichever AddOn loads first (global frame `JimsForeverAddOnsSettingsPanel`, category stored in `.foreverCategory`), every AddOn adds itself to its overview page (`.foreverEntries`) with a button that opens its own panel (two exceptions, whose buttons open their window because their tickets ask for it in the Jim's Forever AddOns menu: ForeverGamepadRebind's its binding table, FRV-227, the page in the category's list and behind `/fgr options`; ForeverPvPGearing's its plan window, FRV-681, the page in the list and behind the window's gear)
- Use one child panel per AddOn with the short display name, for example `Tweaks`, `Tracking Aid`, `Range Indicator` or `Spell Timers`
- The entries of `.foreverEntries` (`{ name, button }`) are also the minimap button's right-click menu (the shared file sorts them by name and opens a page with a click on its overview button; Gamepad Rebind's entry opens its table, see above), so registering the settings this way is all an AddOn does to be in the menu; the shared file adds `Show minimap button` to the overview page below the entries
- **Settings on the shared code** (FRV-575, now ForeverSpellTimers; the other AddOns follow, each with a ticket of its own): the AddOn declares its settings once with `JimsForeverAddOns:NewSettings` ([Shared settings](#shared-settings-jimsforeversettingslua)) and its page takes the header from it: title `Forever {Addon Name}` with the version, one line of what the AddOn does, `Defaults` and `Settings for [character]` at the top right, orange lines under it, and the scrolling body or the tabs below
  - The first control is the switch `Enable Forever {Addon Name}`; a label is short and in sentence case, a button names its action (`Reset position`, `Test`), a unit stands after its value
  - Every control has a tooltip through `settings:AddTip`: its label, what it does, the default, and last, while it is greyed, why (`Needs "In combat".`)
  - Grey explains, orange warns, red says that something does not work as set
  - `Defaults` asks first and never touches the Enable switch, saved data or the place of a window; `panel.OnDefault` is `settings:OnGameDefaults()`
- The panels not on the shared code yet follow the warmane-addons style: large title `Forever {Addon Name}` with the version, `User Settings` header, enable checkbox first, indented child options below it
- Everything that can be set with a slash command must also be settable in the panel
- Child options are greyed out while the AddOn is disabled
- Implement `panel.OnRefresh` and `panel.OnDefault` (called by the Settings panel's "Restore All Defaults")
- Canvas pages get no Blizzard `Defaults` button; panels with more than the enable checkbox add their own `Defaults` button (top right)
- The exceptions: ForeverMarket's page `Marketplace` has tabs (1.85, FRV-255: General, Marketplace, Picks, Sniper, Watchlist, Tabs (1.89, FRV-330), Tooltips (1.151, FRV-546), About; Blizzard's `PanelTopTabButtonTemplate`, one `ScrollFrameTemplate` per tab), the same header on every tab (the title with the version, the description, `Defaults` and its "Settings scope" at the top right) and, on each tab, groups in bordered boxes with a gold header; short labels with the explanation in the tooltip, sliders for percentages and hours. Its "Enable marketplace" and "Enable sniper" (two parts, no single enable checkbox) sit in the General tab's first group ([`ForeverMarket/AGENTS.md`](ForeverMarket/AGENTS.md), Settings panel). ForeverEnhancedMailbox's page `Enhanced Mailbox` is built the same way since 1.3 (FRV-659: General, Inbox, Send Mail; text one size larger), with its enable checkbox in the General tab's first card. ForeverSpellTimers' page `Spell Timers` too since 2.2 (FRV-834): General and a tab per class of its `Spells.lua`, each settable on every character; the Unsealed Wrath card is greyed, never hidden, with the reason on it where the talent is missing. ForeverPvPGearing's page `PvP Gearing` too since 0.9 (FRV-688: General, Plan, Alerts, Tracker, Battlegrounds, Enchants)

---

## Slash Command Rules

- These rules apply to first-party Forever AddOns in `addons/` that expose slash commands
- Backported AddOns in `backports/` keep their original slash commands and parser behavior unless the user asks to normalize them
- Register using Blizzard pattern: `SLASH_NAME1 = "/cmd"` + `SlashCmdList["NAME"]`
- Command name is the AddOn shortname in lowercase (e.g. `/ftw`, `/fta`, `/fri`, `/fst`); no extra aliases, short ones like `/ft` are ambiguous between Forever AddOns
- Typing `/cmd` with no arguments shows help (list of available subcommands)
- `help` subcommand also shows the same help output
- All first-party slash commands include `on` and `off` subcommands that enable/disable the AddOn without requiring a UI reload
- Keep slash commands small; setting subcommands are fine when they mirror settings panel options (ForeverTweaks)
- In help output, `on` and `off` are listed immediately after the bare `/cmd` entry, `help` is listed last
- Help format: one line per subcommand, indented with two spaces:
  - `  |cFFFF8000/cmd subcommand |cFFFFFF00- Description of the subcommand|r`
- Unknown subcommand → error: `"find subcommand 'X'. Use /cmd help to see available commands"`
- Wrong argument count → error: `"execute command. Wrong number of arguments for 'X' (expected N)"`
- Invalid argument value → error: `"execute command. Invalid value 'V' for 'X' (expected ...)"`
- Error messages use `FormatErrorMessage` (orange prefix, red body)
- Input is trimmed and lowercased before command lookup
- Define subcommands in a `SUBCOMMANDS` table with `handler` and `args` (or `minArgs`/`maxArgs`) fields
- Current first-party slash commands:
  - `/ftw`: bare command behaves like `help`; `on`, `off`, `zone`, `chat`, `history`, `arrow`, `anon` (bare toggles; `on`, `off`, `status`; FRV-224), `help`
  - `/fta`: bare command behaves like `help`; `on`, `off`, `help`
  - `/fri`: bare command behaves like `help`; `on`, `off`, `debug` (prints the raw range readings of the target), `help`
  - `/fst`: bare command behaves like `help`; `on`, `off`, `options` (the settings panel), `test` (sample bars of the class's tracked spells), `debug` (the tracked spells, what the client tells about the player's buffs, the running bars, the last tracked cast, the spell IDs seen and ignored duplicate events, for a Paladin what the Unsealed Wrath helper goes by, which condition shows its text (FRV-875) and which values the client lets it read right now, plain or secret: the target's health, the player's stats, whether Judgement and Holy Strike are ready), `debug timing` (on or off: when the client tells what in a fight and when the Unsealed Wrath text follows, saved in `ForeverSpellTimersSettings.timingLog`, FRV-846), `debug health <number>` (a test text that the client switches at that health of the target, FRV-840), `debug health off` (ends it), `debug help` (lists the forms of `debug`; the bare `/fst` names only `debug`, FRV-946), `seals` (what the seal meter measured with the main-hand weapon) and `seals reset` (empties its log, FRV-848), `help`
  - `/fcf` (also `/campfeatures`; the alias and the bare command's list were asked for in FRV-116): bare command lists the known camp objects of the current zone and prints nothing else (the pointer to `/fcf help` after the list went on the maintainer's request, FRV-181); `on`, `off`, `test` (a sample alert), `options` (the settings panel), `debug` (what each way of finding objects sees right now: the recipes asked and their answers, the last world tooltip, the last placement, the channel, what was sent and received, the soft target with its object ID and the interact key's CVar, the nameplates, TomTom, the waypoints and the arrow's find, the timing of the last alerts), `debug objects` (every object with its item and placement spell), `debug timing` (on or off: a chat line per alert with its delay and when each way noticed the object; the last 20 records kept in the saved settings, FRV-262), `help`
  - `/fcq` (the bare command opening the queue panel was asked for in FRV-131): bare command shows or hides the queue panel; `on`, `off`, `clear` (empties the queue, asking first in the panel while that option is on), `options` (the settings panel), `debug` (the profession window's state, the run and what the game allowed without a key press, the next step, the last call to the game, the last successful casts, the queue and the end of the run's trace), `help`
  - `/fem`: bare command behaves like `help`; `on`, `off`, `gold` (Collect gold), `items` (Collect items), `all` (Collect gold and items), `selected` (Collect selected), `clear` (clears the selection), `stop` (stops the collection that runs), `keep <n>` (Keep free bag slots, 0 to 20), `types` (the mail types), `type <type> <on|off>` (switches one), `stacks <on|off>` (top up stacks past the free slots limit), `refresh <on|off>` (go on after the inbox refreshes), `options` (the settings panel), `debug` (the state, the last step, the inbox as the collection sees it and the selection), `help`
  - `/fgr` (the bare command opening the table was asked for in FRV-227): bare command shows or hides the binding table; `on` (writes the saved table into the keybindings), `off` (removes only what it wrote), `options` (the settings panel), `debug` (the state, then every pad button pressed and what it runs, until typed again), `help`
  - `/fpg` (the bare command opening the window was asked for in FRV-681): bare command shows or hides the plan window; `on`, `off`, `plan` (the next PvP reward and what comes after), `pin <item>`, `unpin`, `skip <item>` (an item's link, ID or name; bare: those left out), `weights` (lists what can value the items; with a number or name: chooses it), `trinket` (toggles the PvP trinket first), `way` (the way to the aim's vendor), `alerts` (lists the alerts; with a name: switches one), `tracker` (toggles the tracker; `lock`, `combat`, `scale <50-200>`, `opacity <20-100>`: its options), `tooltip` (toggles the plan's line on item tooltips), `queue` (toggles the queue time in the Battlegrounds tab's Honor an hour), `enchants <slot>` (the slot's best enchants; `advice`, `mine`: the options of the enchants in the window), `games` (the last battlegrounds), `rates` (what each gives), `prices` (what every PvP reward of your class costs, confirmed at the vendor or not), `debug` (rank, Rank Points, Honor, marks, the active AddOn restrictions, what is saved of the character, the prices read, the reward data's build), `help`
  - `/fsb`: bare command behaves like `help`; `on`, `off` (puts back every macro it holds), `status` (the macros held for each talent spec), `run` (the rule now, without the wait for the bars to settle), `undo` (puts back what the last run took off), `options` (the settings panel), `debug` (starts or stops the log of the events and slot changes around a spec swap, kept in `ForeverSpecBarsDB.log`), `help`
  - `/jfa` (the shared file, not an AddOn: no `on` / `off`): bare command lists the loaded Jim's Forever AddOns with their versions (asked for in FRV-180), `help`
  - `/fm` (also `/forevermarket`, predates these rules; one handler per word in `SUBCOMMANDS` since FRV-448, each word an entry of ForeverMarket's help source `core/Guide.lua`): bare command (and `table`) opens/closes the marketplace; `on`, `off` (the marketplace and the sniper, FRV-253: no longer an AddOn without them), `market <on|off>`, `sniper <on|off>`, `snipe`, `upgrades`, `watch <item>` (the price watch's dialog, FRV-145; until 1.80 `watch` / `unwatch` kept full depth, FRV-144), `watchlist` (Items with the Watchlist, FRV-146, FRV-328), `status`, `scan`, `scanlog`, `exclude`, `include`, `excluded`, `chars`, `forget <name>`, `item`, `held`, `perf [on|off]` (what the marketplace's computing took, FRV-564), `debug layout` (the texts past an open window's edge, FRV-793), `tooltip`, `autoscan`, `rescan`, `auctionator`, `options` (also `config`), `tour [stop]` (the guided tour, FRV-161; debug forms `reset`, `check`, `show <step>`), `wipe confirm`, `help` (also opens ForeverMarket's help page, FRV-449)

---

## Shared file (`JimsForeverAddOns.lua`)

One file, the same in every first-party AddOn (FRV-120, FRV-180), so whichever of them are installed share one login line, one `/jfa` and one minimap button, and still none needs another:

- **Copies:** every AddOn's copy is byte for byte the same, and so is the button's icon `Media/JimsForeverAddOns.tga` that each of them ships next to it (FRV-245); `tests/jimsforeveraddons/copies_test.lua` fails when a copy of either differs, when an AddOn lacks one, when the icon is not a 64 x 64 32-bit uncompressed TGA, when any AddOn's code writes out a path into another AddOn's folder, when it is not the first file of the `.toc`, when `JimsForeverAddOnsDB` is missing from `## SavedVariables:`, or when a carrier still prints its own `v%s loaded` line
- **Versions, like LibStub:** the copies meet in the global table `JimsForeverAddOns`; each copy registers the AddOn that carries it (`carriers`), the newest `VERSION` present defines the code and older copies step aside. A change of the file raises `VERSION` and goes into every carrier in the same change (each gets its `## Version:` bump). A player who updates only some of the AddOns runs older copies next to the newer one, and an older copy may have run first: that is why every version keeps the fields of the table, the shape of `JimsForeverAddOnsDB` and `RegisterLoginLine(addonName, line)` as they are
- **The login line:** at `PLAYER_LOGIN` (login and every `/reload`) the newest code prints one `[JFA]` line, then each AddOn's registered line in the list's order. The list is every loaded AddOn whose `## Category:` is `Jim's Forever AddOns` and that is not loaded on demand (so ForeverMarket_Feed, ForeverMarket's data, is not one), read through `C_AddOns`: AddOns that do not carry the file yet are listed too. `[versions]` is an `addon:JimsForeverAddOns:versions` link; Blizzard hands its clicks to `EventRegistry`'s `SetItemRef` callbacks, and the click prints the list `/jfa` prints
- **The minimap button** `JimsForeverAddOnsMinimapButton`, a child of `Minimap` in the usual look of minimap buttons, placed by the shared file's own code since FRV-211 (`VERSION` 2: on the circle where the minimap is round, on the square's edge where a corner is square, read from the `GetMinimapShape()` name, in place of the shape table and placement taken from LibDBIcon-1.0 before); the look and the drag (the cursor's angle around the minimap's center) follow the common practice of minimap buttons: MinimapButtonButton collects `Minimap` children whose name holds `MinimapButton` (and does not end in a digit), so it lands in its panel; without it the button sits on the minimap's edge and is dragged around it. Click: the overview page (`Settings.OpenToCategory`, never in combat: a `[JFA]` message instead), right-click: `MenuUtil.CreateContextMenu` with one entry per `.foreverEntries` entry. The icon (FRV-245) is an orange J on the navy of the GitHub banner: `ICON` is `Interface\AddOns\<addonName>\Media\JimsForeverAddOns`, built from the folder of the AddOn whose copy runs, so the icon always comes from a loaded AddOn that ships it (the code that runs is that of the newest copy present, and every AddOn with that copy has the file; an outdated AddOn's older copy steps aside with its Blizzard icon). It fills the slot the Blizzard icon had (17 x 17 at (7, -6), the same border and background); `ICON_COORDS` shows the part of the texture that puts its center, the J, on the round border's center, which sits about 1 px right of and 1.6 px below the slot's center (`docs/forever-api-notes.md`, Minimap). Its source is [`art/jims-forever-addons-icon-512.png`](../art/jims-forever-addons-icon-512.png) (512 x 512); a redrawn icon is exported as a 64 x 64, 32-bit uncompressed TGA with alpha (the format of `ForeverRangeIndicator/Media/*.tga`), copied into every carrier's `Media/` and shipped like a change of the file (`VERSION` raised, every carrier's version bumped); keep the J at the texture's center, or change `ICON_COORDS`
- **Shared settings** (`showButton`, `minimapPos`, `updated`): `JimsForeverAddOnsDB` is in every carrier's `## SavedVariables:`, so the client keeps a copy of it in each carrier's file; at each carrier's `ADDON_LOADED` the copy with the newest `updated` wins, so an AddOn that was disabled for a while does not bring back old settings, and from login on the one table in use is saved into every carrier's file. `Show minimap button` on the overview page sets `showButton`

---

## Shared settings (`JimsForeverSettings.lua`)

The settings code all first-party AddOns share (FRV-575, designed in FRV-561). Every AddOn carries it as the second file of its `.toc`; until an AddOn declares its settings with it, its copy only takes part in keeping the list of characters.

- **Copies and versions** as with `JimsForeverAddOns.lua`: byte for byte the same in every AddOn (`copies_test.lua`), the newest `VERSION` present runs, a change raises it and goes into every copy with a version bump each. The code hangs on the same global table: `JFA.SettingsMixin` holds the methods of every AddOn's settings, so an object an older copy made gets the newest ones. Every version keeps the fields of these objects, the shape of `saved.characters` and that of `JimsForeverAddOnsDB.characters`
- **The declaration** is the one source for a setting's default, its range or choices, its label, what `Defaults` covers and what a character's set holds: `path` (its place in the saved table, `wrathHelper.cast.size`), `kind` (`boolean`, `number` with `min`, `max`, `step`, `choice` with `choices`, `color`, `string`), `default`, `label`, `unit`, `Format(value)`, `isSwitch` for the Enable switch. The head of the file shows a whole one; `ForeverSpellTimers/SettingsList.lua` is the first in use. An AddOn may add fields of its own (Spell Timers: `Apply`, what follows a change)
- **The sets:** "All characters" is the AddOn's saved table as it always was, no key moves. A character's own set is `saved.characters["First Surname"]`, a whole copy of the declared settings made when the player asks for it. A character uses its own set when it has one, else All characters; a setting a later version adds is taken from All characters once. `settings:Used()` is what the AddOn plays by, `settings:Shown()` what the page shows and edits; `Set` and `Change` return whether the set is the one in use, and only then the AddOn applies the change
- What is not declared stays one for the account in the saved table (`settings.saved`): places of windows and bars, logs, marks of migrations. Migrations run before `settings:Load(saved)`
- **The characters** (`JimsForeverAddOnsDB.characters`: class, GUID, when last seen, former names) are merged one by one from every AddOn's saved copy, the entry seen last wins. A name is "First Surname", without unique names in the region "Name - Realm". A renamed character is known by its GUID: its entry and its sets move to the new name
- **Defaults and Undo:** a reset keeps the values it took until the next `/reload`; the chat line's `[Undo]` (an `addon:JimsForeverAddOns:undo:` link) brings back the last one of that AddOn. The game's own Defaults resets the set in use without a question, the game has asked
- **Import and Export** (FRV-576): `hasTransfer = true` in the declaration puts the two menu buttons into the page's header; the rule is about 10 settings or more (now Spell Timers and PvP Gearing). `From` / `To another character` copy a whole set after a question. Each entry's `group` says before its label what it belongs to where all settings are listed (`Cast / Pre-cast text: Font size`)
  - **The text:** `!JFA<format>!<AddOn folder, or * for several>!` and then CBOR, Deflate, Base64 (`C_EncodingUtil`), or the same table as JSON written and read by our own code: `{ format, from, date, addons = { [folder] = { version, settings = { [path] = value } } } }`. It holds the declared settings alone, by their `path`: no places, no saved data
  - **Versioned by `FORMAT`:** raise it only when older code would read a text wrongly; it refuses a higher one ("Made by a newer version"). A new, removed or renamed setting needs no new format: a path the AddOn does not know is skipped and listed, one the text lacks keeps its value. So a `path` is part of the format: never give an old one another meaning
  - **What comes from outside is checked:** another AddOn's text is refused by name; each value goes through the declaration's check (out of range: brought in, orange; of another kind or no choice: skipped); names and texts are shown without markup; nothing is written before the click on Import, and never in combat
  - The set as it was is kept like a reset's, one step for all three: `Undo last import` or the chat line's `[Undo]`
  - `Export all` and `Import...` on the overview page take every AddOn on the shared settings
