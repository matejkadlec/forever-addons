# ForeverPvPGearing (`addons/ForeverPvPGearing/`)

> **Scope:** the ForeverPvPGearing AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, the reward data or its generator, the saved data, a slash command or the game facts it rests on change; the user-facing description lives in the root [`README.md`](../../README.md) and in this folder's [`README.md`](README.md).

An AddOn that picks the next PvP reward to aim for and says what is missing for it (designed in FRV-663; label `forever-pvp-gearing`, shortname FPG, `/fpg`). It holds the groundwork (FRV-675), the reward data (FRV-676), the prices with their confirmation at the vendor (FRV-677), the readings of what a character has (FRV-678), the battleground log (FRV-679), the plan (FRV-680), its window (FRV-681) and the line that says what to do, the way to the vendor and the alerts (FRV-682). The game facts it rests on are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#pvp-honor-ranks-marks-and-battlegrounds).

**It only reads.** It never buys, queues or uses an item: no code here calls a function that spends Honor, marks or gold.

## Files

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua`, `Media/JimsForeverAddOns.tga` | The shared file of every first-party AddOn and its icon: identical copies, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `Locale.lua` | Every shown text (`ns.L`), the battlegrounds' names by their `BattlemasterList` ID. `/fpg debug`'s lines are plain English in the files that make them |
| `Data/Items.lua` | The reward data, generated: never edited by hand ([The data](#the-data)) |
| `Data/Prices.lua`, `Data/Vendors.lua` | Written by hand: the price per kind (`armor`, `seal`, `accessory`, `weapon`) and slot, and the vendors with their place and what they sell |
| `Data/Ranks.lua`, `Data/Weights.lua` | Written by hand: the Rank Points of each rank and the rank each season week's cap reaches; the built-in stat weights (`ns.WEIGHTS`, only `ranged` measured, the others `estimate = true`), each class's profile, how much of a rating is 1%, the flat worth of a set bonus without stats and of the trinket |
| `Core.lua` | Pure logic, no game calls: the settings' defaults and cleanup (`ns.CleanSettings`), the saved data (`ns.CleanDB`, `ns.CharacterKey`, `ns.CharacterTable`), prices (`ns.PriceOf`, `ns.PriceFromCost`, `ns.RecordPrice`, `ns.PriceText`, `ns.ShortPriceText`, `ns.PriceList`, `ns.VendorOf`), what a character owns (`ns.HeldItems`, `ns.OwnedRewards`), purchases and seals from two readings (`ns.StartWatch`, `ns.StepWatch`, `ns.SealsUsed`), Rank Points a week (`ns.NoteWeek`, `ns.RankPace`), a battleground's record (`ns.StartGame`, `ns.ReadGame`, `ns.GameResult`, `ns.KeepScore`, `ns.EndGame`, `ns.ReadGameLate`) and the rates (`ns.GameRates`, `ns.AllRates`, `ns.WeekHours`), the parsing of `/fpg` (`ns.ParseCommand`) |
| `Plan.lua` | The plan's logic, no game calls: `ns.MakePlan(state)` (the state and the result are described above it), `ns.StatsValue`, `ns.PlayRates` (what battlegrounds pay), `ns.RankHours` and `ns.PlanPace` (when a rank is reached) |
| `Advice.lua` | What the plan means for the player, no game calls: the status bar's numbers (`ns.StatusOf`), a set's progress (`ns.SetPiece`), the line (`ns.StepLine`, `ns.ToGoText`), a step's vendor and offers (`ns.StepVendor`, `ns.VendorPlace`, `ns.OffersOf`), the lines of an item's tooltip (`ns.SoldByLines`), the alerts' list and which are due (`ns.ALERTS`, `ns.DueAlerts`) |
| `ForeverPvPGearing.lua` | Messages, the guards for what the client answers (`ns.Ask`, `ns.Number`, `ns.IsSecret`), events, `ns.GetDB`, `ns.GetStore`, `ns.GetCharacter`, `ns.SetAddonEnabled`, `/fpg`, the key binding's function and `/fpg debug` |
| `Character.lua` | Reads what the character has and saves it (`ns.ReadCharacter`), notices purchases and seals, `ns.CharacterPace`, `ns.ClassAndFaction`, `ns.ItemText` (a link) and `ns.ItemName` (in its color) |
| `Vendor.lua` | Reads the open merchant's prices (`ns.ReadMerchant`), highlights the aim's offers there (`ns.UpdateHighlights`), the way to a vendor (`ns.ShowWay`, `/fpg way`), `/fpg prices` |
| `Battlegrounds.lua` | The battleground log's events: entering, the result, the scoreboard row, leaving, the queue's wait (`ns.NoteGame`, `ns.StopGame`, `ns.Games`), the chat line after a game, `/fpg games`, `/fpg rates` |
| `Planner.lua` | The plan in the game: the items' values (Pawn or the item's stats), the state for `ns.MakePlan`, `ns.GetPlan`, `ns.PlanChanged` and `ns.OnPlanChanged`, `ns.LineContext`, `ns.SetPin`, `ns.SetSkipped`, `/fpg plan`, `pin`, `unpin`, `skip`, `weights`, `trinket` |
| `Alerts.lua` | The alerts in the game: chat lines, the text on the screen and the sound, `ns.AimLeftText` (the line after a game), `ns.SetAlert` |
| `Tooltip.lua` | Where a PvP item is sold, on its tooltip, in place of ForeverArtisan's line ([The item tooltip](#the-item-tooltip)), `ns.SetSoldByTooltip` |
| `Window.lua` | The window: the status bar, the list, the selected reward, the tabs (`TABS`: a later tab is one entry with `create` and `refresh`), `ns.ShowWindow`, `ns.ToggleWindow` |
| `Bindings.xml` | The key binding that opens and closes the window, category "Jim's Forever AddOns" |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`: enable, the PvP trinket first, the item tooltip's block, what values the items, the alerts, `Defaults` (the whole page is FRV-688) |
| `tools/build_data.py` | The generator of `Data/Items.lua`; left out of the release zip (`## X-Release-Exclude:`) |
| `README.md` | The player's short description, for a later release |

Tests, on the faked client of `tests/lib/pvp_client.lua`: `tests/foreverpvpgearing/addon_test.lua` (the AddOn's groundwork, the shipped data), `prices_test.lua` (prices and the vendor), `core_test.lua` (what a character has), `games_test.lua` (the battleground log and the rates), `plan_test.lua` (the plan, with FRV-663's hunter as the fixture), `line_test.lua` (the line, the alerts, the way and the highlight), `tooltip_test.lua` (the item tooltip, with and without ForeverArtisan), `window_test.lua` (the window), and `tests/tools/test_build_data.py` (the generator on small tables).

## Saved data

- `ForeverPvPGearingSettings`: the options (`enabled`, `trinketFirst`, `soldByTooltip`, `highlightAim` and the `alert...` ones of `ns.ALERTS`); a missing or wrong value gets its default at load, an unknown key is dropped
- `ForeverPvPGearingDB`: `{ version = 1, characters = { ["<realm>-<name>"] = {} }, prices = {} }`, and `window` (`{ point, relPoint, x, y }`) once the window was moved. A migration compares `version` with `>=` (the root guide's Coding Rules)
  - The realm is the server's number in the character's GUID, for example `6842-Elfiehu Ntress`: `GetRealmName()` is empty on Forever. The name is the first name and the surname
  - `ns.GetCharacter()` gives this character's table and creates it once; nil while the client does not tell who the character is, so check it
  - `prices[item ID]`, for all characters: `{ honor, marks = { [mark item] = count }, gold (copper), vendor (NPC ID), time }` as a vendor showed it, and for the open question of the rank lock `purchasable` (`isPurchasable`), `rankLine` (the rank the offer's tooltip asks for, 0 without such a line, nil while the item was not loaded) and `myRank` (the character's rank then)
  - A character: `class`, `faction`, `time` (of the last reading), `honor` and `real` (`{ amount, cap }`), `rank` (`{ level, points, needed, total, weekLevel, weekCap }`), `weeks` (`{ [the week's end] = { start, last, partial, drop } }`, Rank Points in total), `worn` (`{ [slot] = link }`), `bags` and `bank` (`{ [item] = count }` of rewards, seals and marks; `bankTime`), `history` (`{ item, count, honor, marks, gold, time }` for a purchase, `{ item, from, time }` for a seal)
  - Also a character's: `pin` (the reward pinned), `skip` (`{ [reward] = true }`), `weights` (`{ scale = Pawn's name }` or `{ profile = a key of ns.WEIGHTS }`, nil for the default), `told` (what the alerts told for good: `{ aims = { [its items' IDs] = true }, weekCap = the week's cap told }`)
  - `games`, oldest first, the newest 500: `{ battleground, entered, left, length (the match's seconds), queue (seconds), group (size of the own group), result ("win", "loss", "draw", "left", "unknown"), honor, rank, marks = { [mark item] = count }, capped, rankCapped, marksFull, kills, honorable, deaths, damage, healing }`; what was not told is missing. `game` is the one running: the same with `before`, `last` (readings) and `seen`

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

## The battleground log

- **What a game gave** is the reading after it against the one as the player entered (`ns.GameReading`: Honor, the Rank Points in total, marks in bags and bank), never a chat line. Readings go on for 30 s after leaving, since marks come late, and stop when Honor or a mark gets less (spent). The chat line waits 6 s
- **From entering to leaving**, by the instance map at `PLAYER_ENTERING_WORLD`. A `/reload` or a login inside goes on with the saved `game`; a login elsewhere ends it as it was last read; a game without its first reading (the AddOn installed or switched on inside) is not recorded
- **The result** comes when the match is complete; left before that it is "left". `GetBattlefieldWinner` counts only from `Engaged` on: while the gates are closed it can still be the last match's
- **The scoreboard row** is read at the end and again 1 and 3 s later: every field of it can be hidden, each is kept only when `issecretvalue` lets it
- **Rates** are made of the newest 20 games of a battleground and known from 3 played to their end; games at a cap are left out of that average (`capped`, `rankCapped`, `marksFull`). An hour is an hour inside, "with the queue" adds the wait, of which only the part after the game before counts

## The plan

The rules, as FRV-680 and FRV-663 (part 2) define them, are in the comments of `Plan.lua`; `README.md` tells them to the player. What to know before changing them:

- **A state goes in, a plan comes out** (`ns.MakePlan`): it picks the next purchase, lets the time pass that it takes, and picks again until nothing is a gain. The fixture in `plan_test.lua` gives the same order as FRV-663's simulation (`week 1, 10 hours` and `week 7 with the gauntlets`)
- **Worth** is on Pawn's scale or the built-in weights; `ns.FLAT_BONUS` and `ns.TRINKET_VALUE` are points of the class's built-in profile and are turned into Pawn's by the set bonuses both can value. An item the game has not loaded has no worth: it is left out, asked for, and `/fpg plan` waits up to 5 s for it
- **The gear** is what is worn and the PvP rewards held. A worn reward is one of those owned, never both. An epic piece held counts as its blue one too, for what can still be bought; only the better of the two is worn
- **The cap rule** (from 90% of the Honor cap) rests while the aim can be paid before Honor is lost, and never spends a pinned aim's Honor
- **Hours** are hours of battlegrounds with their queues. A week has as many as the log shows, 10 until it is a week old. Rank Points a week: the games' or the last whole weeks', whichever is more; at the weekly cap, the cap's; nothing known yet, an estimate, and the plan says so
- **Cost:** 4 ms on average and up to 22 ms for a class with three set lines (Lua 5.1 on the maintainer's PC). `ns.GetPlan` makes it when asked after `ns.PlanChanged()` or a minute later
- **After a change** `ns.PlanChanged()` tells those who show the plan (`ns.OnPlanChanged`: the window, the highlight, the alerts) once, 0.5 s later, 5 s in a fight or battleground. A reading of the character is a change only when it brings something new. While values are missing it tries again each second, ten times; an item the game fails to load three times is one it does not have (the Horde hunter's 272491) and no longer counts as loading

## The line, the alerts and the window

- **One line per state** (`ns.StepLine`), made of the plan's numbers only; the texts are in `Locale.lua` and `line_test.lua` holds each word for word. A step's numbers count from the step before it, so the line is shown for what comes first (the aim, or the purchase before it); the window says of a later step only when it comes
- **An alert is told once:** the aim's once per aim for good (`told.aims`), the week's cap once a week, Honor's once per purchase it names and marks' once per mark until the next `/reload`. One that is switched off is not taken as told. They wait until every item's value is there, since the aim may be another until then. `Alerts.lua` never reads the character: a reading is what calls it
- **In a fight or battleground** only the chat line comes; the text and the sound wait for its end and stay away when the aim is no longer the same or can no longer be bought
- **Blizzard's frames** are only read: the highlight is an own child frame of the offer's frame, shown or hidden after `MerchantFrame_Update` ran. Extended Vendor UI (Krowi), which the maintainer uses, hides `MerchantItem<i>` and pages its own slots: `Vendor.lua` is a plugin of it (`KrowiEVU.PluginsApi`, in `## OptionalDeps`) and marks those
- **The way:** only a waypoint or pin this AddOn has set is moved or removed. A map pin of the player's own is never replaced: then the place goes to the chat

## The item tooltip

- **The block** (`ns.SoldByLines`, FRV-775) stands on the tooltip of every item `ns.KindOf` knows: rewards and seals, not an epic armor piece, which no vendor sells. At most three lines, each wrapped, so none makes the tooltip wider; `tooltip_test.lua` holds every item's lines to 45 characters. A reward has the vendor of its own faction, a seal that of the player's. "(not confirmed)" stays until a vendor showed the price, and with an `unverified` vendor until that one did (`price.vendor`)
- **ForeverArtisan** (read in its 0.9.62) adds its "Sold by" in an item post-call on `GameTooltip` and `ItemRefTooltip` and asks `ForeverArtisan.TipOn("sold")` each time (`ForeverArtisan_Contacts/Finder.lua`, `addToTooltip`). Its settings page and slash command ask the same function. `Tooltip.lua` wraps it at the login: an item pre-call notes whether the tooltip being built gets the block, and the answer is no only for "sold" and only in that build's frame (`GetTime()`). A post-call cannot end it: the order of the AddOns' post-calls is not ours. The worn item's tooltips are left out, as ForeverArtisan leaves them out: they can be built in between
- After a ForeverArtisan update that brings its line back on PvP items, look at those two places first

## `/fpg debug`

Prints what the client answers now: rank and Rank Points (`C_MajorFactions.GetMajorFactionProgressionInfo`, the numbers of the Character window's PvP page), Honor, the marks in the bags and with the bank, the AddOn restrictions in force (`C_RestrictedActions.IsAddOnRestrictionActive`), what is saved of the character after a fresh reading, the match's state, winner and side by every function that tells them with the own scoreboard row, what the plan is made of and how long it took, and how many offers with and without a rank line the vendors showed as not purchasable (the question of the rank lock). Every value goes through `issecretvalue` and prints as `secret` when hidden. The character's readings are seen in game (2026-12-19), the vendors' and the battlegrounds' not yet.
