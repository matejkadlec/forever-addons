# ForeverCampFeatures (`addons/ForeverCampFeatures/`)

> **Scope:** the ForeverCampFeatures AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, a way of finding objects, the channel, the order of the alerts, the waypoints and their arrow, the saved data, a slash command or the game facts it rests on change; the user-facing description lives in the root [`README.md`](../../README.md) and in this folder's [`README.md`](README.md), the player's guide that ships with the AddOn. Every version has its section in [`CHANGELOG.md`](CHANGELOG.md).

Alerts to camp objects nearby: campfires, the Iron Oven, the Tanning Rack and every profession's camp features (label `forever-camp-features`, shortname FCF, `/fcf`, also `/campfeatures`). Standalone, TomTom optional, All Rights Reserved, on CurseForge. The game facts it rests on are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md) (Camping).

## Files

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua`, `Media/JimsForeverAddOns.tga` | The shared file of every first-party AddOn and its icon: identical copies, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `JimsForeverSettings.lua` | The shared settings code: an identical copy, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-settings-jimsforeversettingslua)) |
| `Locale.lua` | Every shown text (`ns.L`) |
| `Data.lua` | Every camp object (`ns.OBJECTS`: key, name, priority, profession, item, recipe, probes) and the professions; the fields are described at its top. A `key` is part of the saved data and of the shared messages: never change or reuse one |
| `Core.lua` | Pure logic without game calls: the shared message's format and checks, the rate limit per sender, the list of known objects (merging, expiry, alerting once), distances, the priorities, the timing records, a GUID's parts |
| `SettingsList.lua` | Every setting declared once for the shared settings code (per character, import and export; FRV-581) |
| `ForeverCampFeatures.lua` | The saved data, the objects' names, your position, the list of known objects, what a change of the settings does, the check 4 times a second, the slash commands |
| `Alert.lua` | The text on the screen, the sound, the chat lines, the TomTom waypoint and arrow |
| `Detect.lua` | How the AddOn finds objects itself |
| `Share.lua` | The reports of other players: the hidden channel, guild and group, sending and receiving |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Camp Features` |
| `README.md`, `CHANGELOG.md`, `LICENSE` | The player's guide, what changed in each version and the copy of the root `LICENSE`, all in the release zip |

Tests in `tests/forevercampfeatures/`: `core_test.lua` (the logic), `addon_test.lua` (the whole AddOn on a faked client), `settings_test.lua` (the settings).

## How an object is found

As soon as the client tells, with a check 4 times a second for what comes without an event (FRV-262):

- **In range:** a known recipe's spell focus requirement is met (`C_TradeSkillUI.GetRecipeRequirements`); or the soft interact target names it, while the player's interact key is on or with a gamepad. The AddOn changes no CVar
- **Hover:** the object's world tooltip, read again when its name arrives (`TOOLTIP_DATA_UPDATE`) and by the checks. The client gives no position of it, so the find stands where you stood
- **In sight:** a nameplate names one
- **Placed:** your own cast that places an object
- **Shared:** reports of other players who run the AddOn, over the hidden AddOn channel, or over guild and group
- An object found expires after 15 minutes. `/fcf debug timing` measures each alert's delay

## The channel (FRV-287)

- A temporary channel (`JoinTemporaryChannel`), joined once the channel list is quiet and kept behind the player's own channels, so none of them changes its number: while there are free numbers between them, placeholder channels of the AddOn hold them until the channel is joined, then they are left (FRV-1150)
- It is in no chat window: chat filters drop its messages and notices
- The permanent channel of a version before 1.6.0, which took number 1, is moved behind the others and left, once per character
- `/fcf off`, or both sharing options off, leaves the channel at once. `Share with` guild and group only leaves it too (FRV-591)

## The alerts

- **Priority** (`Data.lua`, FRV-263): fixed per feature, 1 the highest to 3, no setting. It orders the lines on the screen and in the chat and picks the arrow's target
- **Many at once** (FRV-265): at most 3 alert lines with a smaller "... and X more Camp Features" line under them; one sound and at most 3 chat lines per burst, then one for the rest
- **The text** stands on a rounded background, by default a quarter of the screen above the center: font, size, text color, background color with opacity, the place by a Move preview, Test
- **The sound** is picked from every `SOUNDKIT` sound, Raid Warning by default
- **Once:** each known object alerts once, also when you come back to its zone (`Alert me only once per feature`, on by default); `/fcf debug reset` lets them alert once more
- **`Hold alerts until the fight is over`** holds the text and the sound, not the waypoint or the chat line. Shared finds have a distance limit (FRV-591)

## The waypoint and the arrow

- With TomTom each find gets a waypoint, a hover find's where you stood. Without TomTom its coordinates go to the chat (`Chat line`: without a waypoint, always or never)
- **A waypoint never takes TomTom's arrow by itself** (FRV-264). Unless `Point TomTom's arrow at it` is off, the arrow points at the find of your zone with the highest priority, then the nearest, then the newest
- It moves on by the same rule when you reach the find (TomTom's arrival distance), its waypoint is removed or it expires. It never points at a find where you stand: in range, soft target, hover and nameplate finds count as reached at once
- While TomTom's own arrow is disabled the settings say so in a red note. That switch is only read

## The settings page and the saved data

- The feature list is grouped by profession with a line between the groups; a click on a profession's name switches its group. The search greys out what does not match
- `ForeverCampFeaturesSettings` (account): the declared settings as All characters use them, `characters` with the sets of characters with their own, and beside them, one for the account and in no set or export: `alertPosition`, `known` (the known objects), `placeSpells` (the placement spells learned), `chars` (what each character's recipes need nearby), `debugTiming` and `timings`
