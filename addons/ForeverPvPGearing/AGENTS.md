# ForeverPvPGearing (`addons/ForeverPvPGearing/`)

> **Scope:** the ForeverPvPGearing AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, the reward data or its generator, the saved data, a slash command or the game facts it rests on change; the user-facing description lives in the root [`README.md`](../../README.md) and in this folder's [`README.md`](README.md).

An AddOn that will pick the next PvP reward to aim for and say how to get it (designed in FRV-663; label `forever-pvp-gearing`, shortname FPG, `/fpg`). So far it holds the groundwork (FRV-675) and the reward data (FRV-676); nothing uses the data yet. The game facts it rests on are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#pvp-honor-ranks-marks-and-battlegrounds).

**It only reads.** It never buys, queues or uses an item: no code here calls a function that spends Honor, marks or gold.

## Files

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua`, `Media/JimsForeverAddOns.tga` | The shared file of every first-party AddOn and its icon: identical copies, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `Locale.lua` | Every shown text (`ns.L`), the battlegrounds' names by their `BattlemasterList` ID. `/fpg debug`'s lines are plain English in `ForeverPvPGearing.lua` |
| `Data/Items.lua` | The reward data, generated: never edited by hand ([The data](#the-data)) |
| `Core.lua` | Pure logic, no game calls: the settings' defaults and cleanup (`ns.CleanSettings`), the saved data (`ns.CleanDB`, `ns.CharacterKey`, `ns.CharacterTable`), the parsing of `/fpg` (`ns.ParseCommand`) |
| `ForeverPvPGearing.lua` | Messages, events, `ns.GetDB`, `ns.GetCharacter`, `ns.SetAddonEnabled`, `/fpg` and `/fpg debug` |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`: only the enable checkbox (the whole page is FRV-688) |
| `tools/build_data.py` | The generator of `Data/Items.lua`; left out of the release zip (`## X-Release-Exclude:`) |
| `README.md` | The player's short description, for a later release |

Tests: `tests/foreverpvpgearing/addon_test.lua` (the whole AddOn on a faked client, the shipped data) and `tests/tools/test_build_data.py` (the generator on small tables).

## Saved data

- `ForeverPvPGearingSettings`: the options; a missing or wrong value gets its default at load, an unknown key is dropped
- `ForeverPvPGearingDB`: `{ version = 1, characters = { ["<realm>-<name>"] = {} } }`. A migration compares `version` with `>=` (the root guide's Coding Rules)
  - The realm is the server's number in the character's GUID, for example `6842-Elfiehu Ntress`: `GetRealmName()` is empty on Forever. The name is the first name and the surname
  - `ns.GetCharacter()` gives this character's table and creates it once; nil while the client does not tell who the character is, so check it

## The data

`Data/Items.lua` holds `ns.ITEMS` (every Honor reward: slot, quality, faction, classes, set, the epic piece of a blue one), `ns.SETS` (pieces and bonuses with their stats), `ns.SEALS` and `ns.RANKS` (the rank each slot needs), `ns.MARKS`, `ns.CURRENCIES`, `ns.RANK_FACTION`, `ns.CLASS_BITS` and `ns.DATA_BUILD`. The file's comments describe each field.

- **Run it again after a client patch** that may change the rewards (new PvP items, sets or ranks), bump the version and read the diff of `Data/Items.lua`:

  ```bash
  python3 addons/ForeverPvPGearing/tools/build_data.py
  ```

  It downloads the tables of the newest `wowf` build from wago.tools; `--build <version>` takes another build, `--dir <folder>` CSVs already downloaded
- It stops with a message rather than guess: an item without a faction (look where it is sold, then add it to `FACTION_BY_HAND`), a blue piece without its epic one, a slot without a rank or seal, a currency or mark of another name. How it finds each field, and the traps in the tables, are at the top of the script
- Not in the data: prices (the vendor's, on the server; FRV-663 has those seen in game) and the items' own stats (read in game). That a seal turns the blue piece of its slot into `epic` is not verified in game

## `/fpg debug`

Prints what the client answers now: rank and Rank Points (`C_MajorFactions.GetMajorFactionProgressionInfo`, the numbers of the Character window's PvP page), Honor, the marks in the bags and with the bank, and the AddOn restrictions in force (`C_RestrictedActions.IsAddOnRestrictionActive`). Every value goes through `issecretvalue` and prints as `secret` when hidden. None of it is verified in game yet.
