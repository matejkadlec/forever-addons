# ForeverPvPGearing (`addons/ForeverPvPGearing/`)

> **Scope:** the ForeverPvPGearing AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, the reward data or its generator, the saved data, a slash command or the game facts it rests on change; the user-facing description lives in the root [`README.md`](../../README.md) and in this folder's [`README.md`](README.md).

An AddOn that will pick the next PvP reward to aim for and say how to get it (designed in FRV-663; label `forever-pvp-gearing`, shortname FPG, `/fpg`). So far it holds the groundwork (FRV-675), the reward data (FRV-676), the prices with their confirmation at the vendor (FRV-677) and the readings of what a character has (FRV-678); the plan that uses them comes next (FRV-680). The game facts it rests on are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#pvp-honor-ranks-marks-and-battlegrounds).

**It only reads.** It never buys, queues or uses an item: no code here calls a function that spends Honor, marks or gold.

## Files

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua`, `Media/JimsForeverAddOns.tga` | The shared file of every first-party AddOn and its icon: identical copies, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `Locale.lua` | Every shown text (`ns.L`), the battlegrounds' names by their `BattlemasterList` ID. `/fpg debug`'s lines are plain English in `ForeverPvPGearing.lua` |
| `Data/Items.lua` | The reward data, generated: never edited by hand ([The data](#the-data)) |
| `Data/Prices.lua`, `Data/Vendors.lua` | Written by hand: the price per kind (`armor`, `seal`, `accessory`, `weapon`) and slot, and the vendors with their place and what they sell |
| `Core.lua` | Pure logic, no game calls: the settings' defaults and cleanup (`ns.CleanSettings`), the saved data (`ns.CleanDB`, `ns.CharacterKey`, `ns.CharacterTable`), prices (`ns.PriceOf`, `ns.PriceFromCost`, `ns.RecordPrice`, `ns.PriceText`, `ns.PriceList`, `ns.VendorOf`), what a character owns (`ns.HeldItems`, `ns.OwnedRewards`), purchases and seals from two readings (`ns.StartWatch`, `ns.StepWatch`, `ns.SealsUsed`), Rank Points a week (`ns.NoteWeek`, `ns.RankPace`), the parsing of `/fpg` (`ns.ParseCommand`) |
| `ForeverPvPGearing.lua` | Messages, the guards for what the client answers (`ns.Ask`, `ns.Number`, `ns.IsSecret`), events, `ns.GetDB`, `ns.GetStore`, `ns.GetCharacter`, `ns.SetAddonEnabled`, `/fpg` and `/fpg debug` |
| `Character.lua` | Reads what the character has and saves it (`ns.ReadCharacter`), notices purchases and seals, `ns.CharacterPace`, `ns.ClassAndFaction` |
| `Vendor.lua` | Reads the open merchant's prices (`ns.ReadMerchant`), `/fpg prices` |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`: only the enable checkbox (the whole page is FRV-688) |
| `tools/build_data.py` | The generator of `Data/Items.lua`; left out of the release zip (`## X-Release-Exclude:`) |
| `README.md` | The player's short description, for a later release |

Tests, on the faked client of `tests/lib/pvp_client.lua`: `tests/foreverpvpgearing/addon_test.lua` (the AddOn's groundwork, the shipped data), `prices_test.lua` (prices and the vendor), `core_test.lua` (what a character has), and `tests/tools/test_build_data.py` (the generator on small tables).

## Saved data

- `ForeverPvPGearingSettings`: the options; a missing or wrong value gets its default at load, an unknown key is dropped
- `ForeverPvPGearingDB`: `{ version = 1, characters = { ["<realm>-<name>"] = {} }, prices = {} }`. A migration compares `version` with `>=` (the root guide's Coding Rules)
  - The realm is the server's number in the character's GUID, for example `6842-Elfiehu Ntress`: `GetRealmName()` is empty on Forever. The name is the first name and the surname
  - `ns.GetCharacter()` gives this character's table and creates it once; nil while the client does not tell who the character is, so check it
  - `prices[item ID]`, for all characters: `{ honor, marks = { [mark item] = count }, gold (copper), vendor (NPC ID), time }` as a vendor showed it, and for the open question of the rank lock `purchasable` (`isPurchasable`), `rankLine` (the rank the offer's tooltip asks for, 0 without such a line, nil while the item was not loaded) and `myRank` (the character's rank then)
  - A character: `class`, `faction`, `time` (of the last reading), `honor` and `real` (`{ amount, cap }`), `rank` (`{ level, points, needed, total, weekLevel, weekCap }`), `weeks` (`{ [the week's end] = { start, last, partial, drop } }`, Rank Points in total), `worn` (`{ [slot] = link }`), `bags` and `bank` (`{ [item] = count }` of rewards, seals and marks; `bankTime`), `history` (`{ item, count, honor, marks, gold, time }` for a purchase, `{ item, from, time }` for a seal)

## The data

`Data/Items.lua` holds `ns.ITEMS` (every Honor reward: slot, quality, faction, classes, set, the epic piece of a blue one), `ns.SETS` (pieces and bonuses with their stats), `ns.SEALS` and `ns.RANKS` (the rank each slot needs), `ns.MARKS`, `ns.CURRENCIES`, `ns.RANK_FACTION`, `ns.CLASS_BITS` and `ns.DATA_BUILD`. The file's comments describe each field.

- **Run it again after a client patch** that may change the rewards (new PvP items, sets or ranks), bump the version and read the diff of `Data/Items.lua`:

  ```bash
  python3 addons/ForeverPvPGearing/tools/build_data.py
  ```

  It downloads the tables of the newest `wowf` build from wago.tools; `--build <version>` takes another build, `--dir <folder>` CSVs already downloaded
- It stops with a message rather than guess: an item without a faction (look where it is sold, then add it to `FACTION_BY_HAND`), a blue piece without its epic one, a slot without a rank or seal, a currency or mark of another name. How it finds each field, and the traps in the tables, are at the top of the script
- Not in the data: prices (the vendor's, on the server: `Data/Prices.lua`) and the items' own stats (read in game). That a seal turns the blue piece of its slot into `epic` is not verified in game

## Prices and the character's readings

- **Prices:** `ns.PriceOf(prices, id)` gives what a vendor showed, else the shipped price, and whether it is confirmed. An offer is saved only when every cost entry was read: an entry that is hidden, not loaded or neither Honor nor a mark leaves the whole offer out, and offers not loaded are read again while the merchant is open. Gold 10% lower is the reputation discount, not another price. An epic armor piece has no price: it is its blue piece and the slot's seal
- **Vendors:** the Horde's are from the web and marked `unverified`. Pix Xizzix sells for Reals, nothing of hers is in the reward data, so the scan saves nothing there
- **The character is read, never counted:** everything is read again at login and 0.5 s after an event, so it cannot drift. A value that is hidden, missing or fails leaves the last good reading in place; bags without a single item, and gear with nothing worn at a session's first reading, are not loaded yet. The bank is read only while it is open
- **A purchase** is a reward or seal more (worn, bags and bank together) and less Honor while a merchant is open or just closed. The half that the game tells first waits 5 s for the other. Its price in the history is `ns.PriceOf`'s. **A seal** is a blue piece gone and its epic one there between two readings. Nothing is noticed before the session has read both bags and gear, so what changed while the AddOn was off is owned without a history line
- **Rank Points a week** are the average of at most the last four whole weeks; a week without a reading counts as 0. A total below the week's start is a new season only when a second reading confirms it. The week ends at the weekly reset (`C_DateAndTime.GetSecondsUntilWeeklyReset`)

## `/fpg debug`

Prints what the client answers now: rank and Rank Points (`C_MajorFactions.GetMajorFactionProgressionInfo`, the numbers of the Character window's PvP page), Honor, the marks in the bags and with the bank, the AddOn restrictions in force (`C_RestrictedActions.IsAddOnRestrictionActive`), what is saved of the character after a fresh reading, and how many offers with and without a rank line the vendors showed as not purchasable (the question of the rank lock). Every value goes through `issecretvalue` and prints as `secret` when hidden. None of it is verified in game yet.
