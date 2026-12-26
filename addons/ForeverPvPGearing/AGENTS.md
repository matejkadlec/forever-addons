# ForeverPvPGearing (`addons/ForeverPvPGearing/`)

> **Scope:** the ForeverPvPGearing AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, the reward data or its generator, the saved data, a slash command or the game facts it rests on change; the user-facing description lives in the root [`README.md`](../../README.md) and in this folder's [`README.md`](README.md), whose Commands table lists every command of `PrintHelp`. Every version has its section in [`CHANGELOG.md`](CHANGELOG.md) ([Release](#release)).

An AddOn that picks the next PvP reward to aim for and says what is missing for it (designed in FRV-663; label `forever-pvp-gearing`, shortname FPG, `/fpg`). It holds the groundwork (FRV-675), the reward data (FRV-676), the prices, a vendor's before the shipped ones (FRV-677), the readings of what a character has (FRV-678), the battleground log (FRV-679), the plan (FRV-680), its window (FRV-681), the line that says what to do, the way to the vendor and the alerts (FRV-682), the picks not bought with Honor (FRV-683), the enchants (FRV-684) with their materials, cost and makers in the window (FRV-685), the statistics of the battlegrounds (FRV-686), the tracker with the plan's line on tooltips (FRV-687), the settings page with settings per character (FRV-688), the Field of Honor weeks with the marks to hand in (FRV-690) and the page of all characters (FRV-692). It is prepared for CurseForge (FRV-689), not released yet. The game facts it rests on are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#pvp-honor-ranks-marks-and-battlegrounds).

## Safety rules

- **It only reads.** It never buys, sells, equips, queues or uses an item, nor takes or hands in a quest: no code here calls a function that spends Honor, marks or gold, moves an item, answers a quest giver, or joins or leaves a battleground. The player README promises it
- **No chat parsing.** No chat event is registered: what a battleground gave comes from the readings before and after it ([The battleground log](#the-battleground-log)), a purchase from what is held ([Prices and the character's readings](#prices-and-the-characters-readings)). Chat lines can be hidden in a battleground and are in the client's language
- **Every value the client can hide goes through `issecretvalue`** before it is compared, added or saved, each field of the scoreboard by itself: a hidden one leaves its number out or the last good reading in place
- **Nothing is sent to other players:** no chat or AddOn message. Shift+click writes only into a chat box the player has opened
- **Every text a player sees is in `Locale.lua`,** names from the game's data apart. `/fpg debug`'s lines are plain English in the code, they are for bug reports

## Files

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua`, `Media/JimsForeverAddOns.tga` | The shared file of every first-party AddOn and its icon: identical copies, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `JimsForeverSettings.lua` | The settings code every first-party AddOn shares, an identical copy too ([`addons/AGENTS.md`](../AGENTS.md#shared-settings-jimsforeversettingslua)) |
| `Locale.lua` | Every shown text (`ns.L`), the battlegrounds' names by their `BattlemasterList` ID. `/fpg debug`'s lines are plain English in the files that make them |
| `Data/Items.lua` | The reward data, generated: never edited by hand ([The data](#the-data)) |
| `Data/Prices.lua`, `Data/Vendors.lua` | Written by hand: the price per kind (`armor`, `seal`, `accessory`, `weapon`) and slot, and the vendors with their place and what they sell |
| `Data/Ranks.lua`, `Data/Weights.lua` | Written by hand: the Rank Points of each rank and the rank each season week's cap reaches; the built-in stat weights (`ns.WEIGHTS`, only `ranged` measured, the others `estimate = true`), each class's profile, how much of a rating is 1%, the flat worth of a set bonus without stats and of the trinket |
| `Data/Enchants.lua` | The enchants and the items that improve gear for good, generated: never edited by hand ([The enchants](#the-enchants)) |
| `Data/EnchantValues.lua` | Written by hand: what an enchant that is no stat is worth (Speed, Crusader, ...), the schools each class hurts with, the usual weapon speeds |
| `Data/Picks.lua` | Written by hand: the gear worth getting that Honor does not buy (`ns.PICKS`), with the reputations (`ns.REPUTATIONS`) and quests (`ns.QUESTS`) it needs ([The picks](#the-picks-not-bought-with-honor)) |
| `Data/Weekly.lua` | Written by hand: the Field of Honor quests with their objectives (`ns.WEEKLY_QUESTS`), the quests that take marks at level 60 (`ns.MARK_TURN_INS`) and the quest givers (`ns.QUEST_GIVERS`) ([Field of Honor and marks to hand in](#field-of-honor-and-marks-to-hand-in)) |
| `Core.lua` | Pure logic, no game calls: the colors of every text and of the chat (`ns.TEXT_COLORS`, `ns.COLOR`, `ns.ToDo`, `ns.Plain`), the settings' defaults and limits (`ns.DEFAULTS`, `ns.LIMITS`), the sounds' names (`ns.SoundName`, `ns.SoundList`), the saved data (`ns.CleanDB`, `ns.CharacterKey`, `ns.CharacterTable`, `ns.ClaimCharacter`), prices (`ns.PriceOf`, `ns.PriceFromCost`, `ns.RecordPrice`, `ns.PriceText`, `ns.ShortPriceText`, `ns.PriceList`, `ns.VendorOf`), what a character owns (`ns.HeldItems` and `ns.GameReading`, both with or without the bank, `ns.OwnedRewards`), purchases and seals from two readings (`ns.StartWatch`, `ns.StepWatch`, `ns.SealsUsed`), Rank Points a week (`ns.NoteWeek`, `ns.RankPace`), a battleground's record (`ns.StartGame`, `ns.ReadGame`, `ns.GameResult`, `ns.KeepScore`, `ns.EndGame`, `ns.ReadGameLate`) and the rates (`ns.GameRates`, `ns.AllRates`, `ns.WeekHours`), the enchants' ranking (`ns.RankEnchants`, `ns.EnchantValue`, `ns.LinkEnchant`, `ns.EnchantStatus`, `ns.BetterEnchant`), the parsing of `/fpg` (`ns.ParseCommand`) |
| `EnchantAdvice.lua` | What the window says about enchants, no game calls: `ns.TopEnchants`, the materials' cost and texts (`ns.EnchantCost`, `ns.CostText`, `ns.MaterialsText`), who can make one (`ns.EnchantRecipe`, `ns.EnchantMakers`, `ns.MakersText`), `ns.SealInPlan` |
| `Picks.lua` | The picks not bought with Honor, no game calls: whose they are (`ns.PicksOf`), what is left for one (`ns.PickProgress`) and the texts (`ns.PickLine`, `ns.PickLeft`, `ns.BetterText`), `ns.RealPick` (the one purchase for Reals that comes first), `ns.SlotOf` and `ns.SlotText` for rewards and picks alike |
| `Plan.lua` | The plan's logic, no game calls: `ns.MakePlan(state)` (the state and the result are described above it), `ns.StatsValue`, `ns.PlayRates` (what battlegrounds pay), `ns.RankHours` and `ns.PlanPace` (when a rank is reached) |
| `Weekly.lua` | Field of Honor and the marks to hand in, no game calls: `ns.OpenWeek`, its texts (`ns.WeekText`, `ns.WeekTip`) and what the advice adds of it (`ns.WeekSuffix`, `ns.WeekAdvice`), the spare marks (`ns.SpareMark`, `ns.SpareMarks`, `ns.SpareText`, `ns.TurnInText`, `ns.SpareTip`), what a turn-in gave (`ns.StartTurnIn`, `ns.TurnInGain`, `ns.EndTurnIn`) and the Rank Points a week they bring (`ns.TurnInPace`) |
| `Advice.lua` | What the plan means for the player, no game calls: the status bar's numbers (`ns.StatusOf`), a set's progress (`ns.SetPiece`), the step to work for now (`ns.StepToDo`), the line (`ns.StepLine`, `ns.ToGoText`), the chat's words for Honor, marks and Rank Points (`ns.ChatParts`), a step's vendor and offers (`ns.StepVendor`, `ns.VendorPlace`, `ns.OffersOf`), the lines of an item's tooltip (`ns.SoldByLines`, `ns.PlanTipLine`), the tracker (`ns.TrackerView`, `ns.ShortLine`) and the bars (`ns.StepNeeds`), the alerts' list and which are due (`ns.ALERTS`, `ns.DueAlerts`) |
| `Stats.lua` | The battlegrounds' statistics, no game calls: a period's start (`ns.PeriodStart`), the table's rows (`ns.StatRows`), the columns of both tables (`ns.STAT_COLUMNS`, `ns.GAME_COLUMNS`, `ns.CellText`, `ns.SortBy`), `ns.LastGames`, what to queue for (`ns.QueueAdvice`), the week's Rank Points (`ns.PaceLine`), `ns.ResetGames`, `ns.ShortNumber` |
| `Characters.lua` | The page of all characters, no game calls: the rows from the saved data (`ns.CharacterRows`) with their texts (`ns.CharacterCells`, `ns.CharacterTip`, `ns.CharacterWarnings`, `ns.SeenText`), what the plan of a character that is not played needs (`ns.NeedsLogin`, `ns.SavedWeights`, `ns.RankNow`, `ns.HoldsTwoWeapons`), `ns.ForgetCharacter` ([The Characters tab](#the-characters-tab)) |
| `SettingsList.lua` | Every setting, declared once for the shared settings code: default, range, label, what follows a change (`Apply`); `ns.LoadSettings` |
| `ForeverPvPGearing.lua` | Messages (`ns.PrintLine`: a line below one with the prefix), the guards for what the client answers (`ns.Ask`, `ns.Number`, `ns.IsSecret`), events, `ns.GetDB`, `ns.GetDBOf` (another character's settings), `ns.GetStore`, `ns.GetCharacter`, `ns.SetAddonEnabled`, `ns.SetOption` (the one way a setting changes: from the page, a command or a menu), `ns.ApplySwitches` (what the AddOn's and the recording's switch start and stop), `/fpg`, the key binding's function and `/fpg debug` |
| `Widgets.lua` | Small parts of the AddOn's own frames, shared by the window and the tracker: `ns.CreateText`, `ns.CreateBar`, `ns.SetBar`, `ns.SetTip`, `ns.SetItemIcon`, `ns.CreateConfirm` (a question with its two buttons on a tab), `ns.CreateScroll`, the bars' colors |
| `Character.lua` | Reads what the character has, what its picks need (quests, standings) and the states of the Field of Honor quests, and saves it (`ns.ReadCharacter`), notices purchases and seals, `ns.QuestsKnown` (whether "not done" counts yet after a login), `ns.CharacterPace`, `ns.ClassAndFaction`, `ns.ItemText` (a link) and `ns.ItemName` (in its color) |
| `Vendor.lua` | Reads the open merchant's prices (`ns.ReadMerchant`), highlights the aim's offers there (`ns.UpdateHighlights`), the way to a vendor or quest giver (`ns.ShowWay`, `ns.EndWayHere`, `/fpg way`), `/fpg prices` |
| `Battlegrounds.lua` | The battleground log's events: entering, the result, the scoreboard row, leaving, the queue's wait (`ns.NoteGame`, `ns.StopGame`, `ns.StopLateGame`, `ns.ForgetGames`, `ns.Games`), the chat line after a game, `/fpg games`, `/fpg rates` |
| `TurnIns.lua` | The turn-ins' events: reads what a Field of Honor week or marks gave and tells a week's in the chat, ends the way at a quest giver, `ns.TurnInDebugLines` |
| `Planner.lua` | The plan in the game: the items' values (Pawn or the item's stats), the state for `ns.MakePlan`, `ns.GetPlan`, `ns.PlanOf` (any saved character's plan), `ns.PlanChanged`, `ns.OthersChanged` and `ns.OnPlanChanged`, `ns.LineContext`, `ns.SetPin`, `ns.SetSkipped`, `ns.PinsAndSkips`, `ns.ClearPinsAndSkips`, the weights (`ns.WeightsList`, `ns.SetWeights`, `ns.ChosenWeights`: what was chosen, `ns.CurrentWeights`: what counts), `ns.EnchantBasis` (what `ns.RankEnchants` values by), `/fpg plan`, `pin`, `unpin`, `skip`, `weights`, `trinket`, `picks`, `enchants` |
| `Recipes.lua` | What the enchant advice asks the game and Auctionator: `ns.MaterialPrice`, the recipes read from the open profession window, `ns.MakersOf`, `ns.EnchantFilter` (the option "Only enchants my characters can make"), the worn pieces that take an enchant (`ns.TakesEnchant`, `ns.EnchantableGear`), `ns.MaterialName` |
| `Alerts.lua` | The alerts in the game: chat lines, the text on the screen and the sound, `ns.AimLeftText` (the line after a game), `ns.TestAlert` and `ns.TrySound` (the settings page) |
| `Tooltip.lua` | Where a PvP item is sold, on its tooltip, in place of ForeverArtisan's line, and its place in the plan ([The item tooltip](#the-item-tooltip)) |
| `Tracker.lua` | The tracker: `ns.RefreshTracker`, its place, menu and hiding in a fight ([The tracker](#the-tracker)) |
| `StatsTab.lua` | The window's Battlegrounds tab: `ns.CreateStatsTab`, `ns.RefreshStatsTab` ([The Battlegrounds tab](#the-battlegrounds-tab)) |
| `CharactersTab.lua` | The window's Characters tab: `ns.CreateCharactersTab`, `ns.RefreshCharactersTab`, a row's menu and the question before one is forgotten |
| `EnchantsTab.lua` | The section of a slot's best enchants (`ns.CreateEnchants`, `ns.RefreshEnchants`), used by the plan's detail side and by the window's Enchants tab (`ns.CreateEnchantsTab`, `ns.RefreshEnchantsTab`) |
| `Window.lua` | The window: the status bar, the list, the selected reward, the tabs (`TABS`: a later tab is one entry with `create` and `refresh`; only the last one may have an `option` that hides it, else a gap stays), `ns.ShowWindow`, `ns.ToggleWindow`, `ns.RefreshWindow`, `ns.ViewCharacter` (another character's plan on the Plan tab) |
| `Bindings.xml` | The key binding that opens and closes the window, category "Jim's Forever AddOns" |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing` (FRV-688): the shared header and the tabs General, Plan, Alerts, Tracker, Battlegrounds and Enchants, built like Forever Spell Timers' page ([The settings page](#the-settings-page)) |
| `tools/build_data.py`, `tools/build_enchants.py` | The generators of `Data/Items.lua` and `Data/Enchants.lua`; left out of the release zip (`## X-Release-Exclude:`) |
| `README.md` | The player's guide, in the release zip: first steps, each tab, how the plan chooses, commands, limits |
| `CHANGELOG.md` | What changed for the player in each version ([Release](#release)) |
| `CURSEFORGE.md` | The text for the CurseForge project page and the screenshots worth taking, for the maintainer; left out of the release zip |

Tests, on the faked client of `tests/lib/pvp_client.lua`: `tests/foreverpvpgearing/addon_test.lua` (the AddOn's groundwork, the shipped data), `fresh_install_test.lua` (a fresh install of every class and faction: a plan with an aim, every tab of the window, the settings page and the listing commands, a second login), `prices_test.lua` (prices and the vendor), `core_test.lua` (what a character has), `games_test.lua` (the battleground log and the rates), `plan_test.lua` (the plan, with FRV-663's hunter as the fixture), `line_test.lua` (the line and its short form, the tracker's view, the tooltip's plan line, the alerts, the way and the highlight), `stats_test.lua` (the statistics and their tab), `characters_test.lua` (the page of all characters, the plan from a saved state, the read-only view), `tracker_test.lua` (the tracker, its commands and settings), `tooltip_test.lua` (the item tooltip, with and without ForeverArtisan), `settingspanel_test.lua` (the settings page: every setting both ways, a character's own set, Defaults, export and import), `window_test.lua` (the window), `picks_test.lua` (the picks: data, plan, lines, window), `weekly_test.lua` (the open week, the spare marks, a turn-in and the pace, the window's rows and the reminder), `enchants_test.lua` (the enchants' ranking on the shipped data), `enchantcost_test.lua` (the enchants' cost, makers and status, the recipes read, the Enchants tab), and `tests/tools/test_build_data.py` and `test_build_enchants.py` (the generators on small tables).

## The settings page

- **A new setting** takes four places: its default in `ns.DEFAULTS` (a number also its range in `ns.LIMITS`), its line in `SettingsList.lua`, its label and tooltip in `L.OPTION_NAMES` and `L.OPTION_TIPS`, its row in `SettingsPanel.lua`. `settingspanel_test.lua` fails when one is missing
- **What belongs to the character you play is no setting:** the weights, the pinned and skipped items and the recorded battlegrounds stay in its table of `ForeverPvPGearingDB`. No other character's set, `Defaults`, export or import touches them, and their rows are greyed with the reason while the page shows a set the character does not use (`WhyNotMine`)
- **A setting that belongs to another** is greyed while that one is off, its tooltip says which one it needs (`WhyWithout`)
- **The bank:** `countBank` decides what counts for the plan and the numbers shown. The warning about full marks and the owned rewards always count the bank: the game's limit does too

## Saved data

- `ForeverPvPGearingSettings`: the options (`enabled`, `trinketFirst`, `includePicks`, `soldByTooltip`, `planTooltip`, `showTracker`, `lockTracker`, `hideTrackerInCombat`, `trackerScale` and `trackerOpacity` in percent, `queueTime`, `enchantAdvice`, `onlyMyEnchants`, `highlightAim`, `aimEpics`, `countBank`, `recordGames`, `leaveCapped`, `alertSoundKit` (a `SOUNDKIT` key), `honorWarning` (percent of the cap), `marksWarning` (marks) and the `alert...` ones of `ns.ALERTS`), as All characters use them; `characters` holds the sets of characters with their own (the shared settings code). At load a missing or wrong value gets its default and a number is brought into `ns.LIMITS`; an unknown key is left alone. Read them only through `ns.GetDB()`, the set the character uses
- `ForeverPvPGearingDB`: `{ version = 1, characters = { ["<realm>-<name>"] = {} }, prices = {} }`, `window` and `tracker` (`{ point, relPoint, x, y }`) once each was moved (the tracker's `x` and `y` are in the screen's units, whatever its scale), and `rewards` (`{ [quest] = { honor, rank, time } }`, what a Field of Honor week or a mark turn-in paid as measured) once one was handed in. A migration compares `version` with `>=` (the root guide's Coding Rules)
  - The realm is the server's number in the character's GUID, for example `6842-Elfiehu Ntress`: `GetRealmName()` is empty on Forever. The name is the first name and the surname
  - `ns.GetCharacter()` gives this character's table and creates it once; nil while the client does not tell who the character is, so check it
  - **`guid` ties a table to its character** (FRV-1089, `ns.ClaimCharacter`, once a login): a character that logs in under a new name gets its table moved to the new key. A table with another GUID under the key it logs in with makes way into `replaced` (`{ [GUID] = the character's table }`, missing until then): its character was deleted, or renamed and not seen since, and then gets it back at its next login. A table saved without a `guid` stays and gets the GUID of who logs in under its key; the former names the shared settings code knows (`JimsForeverAddOns.characters[name].former`) find such a one after a rename. Nothing reads `replaced` otherwise
  - `prices[item ID]`, for all characters: `{ honor, marks = { [mark item] = count }, gold (copper), vendor (NPC ID), time }` as a vendor showed it, and for the open question of the rank lock `purchasable` (`isPurchasable`), `rankLine` (the rank the offer's tooltip asks for, 0 without such a line, nil while the item was not loaded) and `myRank` (the character's rank then)
  - A character: `guid`, `class`, `faction`, `level`, `dual` (it can hold two weapons, FRV-692; missing until its first login since), `time` (of the last reading), `honor` and `real` (`{ amount, cap }`), `rank` (`{ level, points, needed, total, weekLevel, weekCap }`), `weeks` (`{ [the week's end] = { start, last, partial, missed, drop } }`, Rank Points in total; `missed` = what came in during the weeks without a reading before it, which only the average of the weeks counts, FRV-1097), `worn` (`{ [slot] = link }`), `bags` and `bank` (`{ [item] = count }` of rewards, seals, marks, picks and what their quests ask for; `bankTime`), `quests` (`{ [quest] = "done", "on" or "off" }`, of the picks and, from level 60 on, the Field of Honor weeks, these also `"ready"`: to be handed in), `standings` (`{ [faction] = the reputation, all of it counted }`) of the picks, `turnIns` (`{ [quest] = { time, rank } }`, the Rank Points of each week handed in), `history` (`{ item, count, honor, marks, gold, time }` for a purchase, `{ item, from, time }` for a seal)
  - `recipes` (`{ [recipe spell] = true }`, FRV-685): the recipes of the enchant data this character knows, only ever added to
  - Also a character's: `pin` (the reward pinned), `skip` (`{ [reward or pick] = true }`), `weights` (`{ scale = Pawn's name }` or `{ profile = a key of ns.WEIGHTS }`, nil for the default), `told` (what the alerts told for good: `{ aims = { [its items' IDs] = true }, weekCap = the week's cap told }`)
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

## The enchants

`Data/Enchants.lua` holds `ns.ENCHANTS`, each enchanting recipe and each item whose Use improves gear for good (armor kits, scopes, arcanums), by its spell: the enchantment an item's link carries, its slots, stats, reagents and skill. The file's comments describe each field, the tool's docstring the traps in the tables.

- **Run it again after a client patch**, bump the version and read the diff and the notes it prints (a text and an effect that disagree):

  ```bash
  python3 addons/ForeverPvPGearing/tools/build_enchants.py
  ```

  `--build` and `--dir` work as in `build_data.py`
- `unknown = true` is an amount the tables do not give (a chance on hit, a use). Such an enchant is worth only what `ns.ENCHANT_VALUES` says by its enchantment; without an entry there it is listed last, without a number. A recipe taught by a trainer has no skill in the tables: it has the one at which it turns yellow (`yellow = true`)
- **Worth** (`ns.EnchantValue`) is on the same scale as the plan's: Pawn's, or the built-in weights. Of the same worth the lower skill comes first, so a hunter's third on the boots is the Wild Leather Armor Kit (Stamina +10), before Agility +5

- **An entry with an `item`** is keyed by the item's Use; `recipe` is the spell that makes the item, the one a character knows (`ns.EnchantRecipe`)
- **Prices** come from `Auctionator.API.v1` (`GetVendorPriceByItemID`, which Auctionator fills only from merchants visited and for offers without limit, then `GetAuctionPriceByItemID`), asked each time the window draws. No dependency on ForeverFreeMarket
- **Who can make it** is read from the open profession window: `C_TradeSkillUI.GetFilteredRecipeIDs` with `GetRecipeInfo(id).learned`, since Forever has no `GetAllRecipeIDs`. That list leaves out what a search or filter hides, so a recipe is only added, never taken away: a profession given up stays saved. Windows of others (linked, guild, NPC) are not read. Only characters of the same realm and faction are named
- **Not known: whether a seal keeps the enchant.** Until the maintainer has seen it, the window says "Enchant after the seal when the seal is close" (`ns.SealInPlan`). Record the answer here and change `L.ENCHANT_AFTER_SEAL`

## The picks not bought with Honor

`ns.PICKS` (FRV-683) holds three sources: `real` (Tarnished Undermine Reals, currency 3469, from Pix Xizzix), `quest` and `reputation` (the battlegrounds' and a few others' rewards). No dungeon drop is in it. The hunter's list is FRV-663's; the other classes have the Undermine items of their class and the battlegrounds' rewards.

- **A pick competes for its slot** (`AddPicks` in `Plan.lua`) with the best that Honor can buy there. One that is better counts as worn from then on, so the reward it beats is no gain, leaves the plan and is named with the reason (`plan.beaten`). A weaker one is only listed, at most two for a slot. Picks are never weighed by their hours: nobody knows how long a Real or a quest takes
- A pinned reward's slot and the PvP trinket's are not touched; a skipped pick gives the slot back
- `flat` is what a Use or a relic is worth besides its stats, an estimate in points of the class's built-in profile. `unique` names items of which only one can be had or worn: one that is held is replaced by the other, whose gain is only the difference, and of those to get only the best is listed
- **One purchase for Reals at a time** (`entry.after`): the cap of 165 does not let two be saved for
- A pick the game does not know (`C_Item.GetItemInfo` stays nil) is hidden; while one loads it is counted in `info.pending`, not `info.loading`: the window does not say that a reward loads. The alerts wait for both, since a pick can change the aim, until the tries are used up ([The plan](#the-plan))
- The gold of a reputation reward is the vendor's price in the tables and changes with the standing, so the texts say "about"

## Field of Honor and marks to hand in

FRV-690. The quests, what was checked where and what is not known are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#pvp-honor-ranks-marks-and-battlegrounds).

- **The open week** (`ns.OpenWeek`) comes from the quests' states: one in the quest log, else the first not done, since each needs the one before it. No week later than the season's week by the Rank Point cap is taken for open; that the quests open by that count is inferred, not seen. A state the game did not tell, or a level below 60, means no week
- **"Not done" is not believed right after a login** (FRV-1118): the client can answer it for finished quests then. `Character.lua` looks every half second from entering the world until `C_QuestLog.GetAllCompletedQuestIDs` names a quest that `IsQuestFlaggedCompleted` calls finished too, and 5 seconds later `ns.QuestsKnown` is true (35 seconds after entering the world for a character that has finished none). Until then "off" is not saved, the login line waits, and a pick whose quest was never read is not in the plan yet. All quests read here can be done only once, so a saved "done" is never replaced
- **Weeks 9 and 10** (96920, 96921) have no `kind`: what they ask for is not known. The window says "may be open", the login reminder leaves them out. Add the objective here once it is seen
- **No reward is in the data.** What a quest pays is measured at the player's own turn-in and saved in `rewards`; until then the texts say "not known yet". It is kept as measured only at level 60, when nothing else was handed in within those seconds and neither cap cut it. Below level 60 a spare mark's tooltip says a plain "not known": nothing is measured there (FRV-994)
- **A turn-in** is measured against the last reading before `QUEST_TURNED_IN`, taken anew at `QUEST_COMPLETE`, and read 3 s after it, up to three times while a part is missing. It ends the late readings of a battleground just left (`ns.StopLateGame`), so its Rank Points never enter a game's record or the rates: they are `turnIns`, a source of their own in `ns.PlanPace`
- **Spare marks** are those held above `plan.total.marks`, what all the plan's steps take. The rows wait until every item has its value, since the plan does not know its marks before
- The quests that take marks are those of level 60, the first one and the repeatable one; lower levels have others (Alterac Valley's are the same from level 51 on), and one takes 3 of each kind at once: neither is in the data

## Chat lines

- **Colors** (FRV-1116, the maintainer's own rule for this AddOn, an exception to [`addons/AGENTS.md`](../AGENTS.md#wow-chat-message-rules)): `[FPG]` orange and nothing else orange; what the line is about yellow; the rest white; what is still to do or missing light blue (`ns.ToDo`); an item in its link's color; "Won" green and "Lost" red; errors red
- An item's link ends with `|r`, which takes the line's color away: put `COLOR.WHITE` behind every link that text follows
- The texts shared with the window, the tracker and the tooltips get their light blue only for the chat, by an argument (`context.todo`, `todo`): without it they have no color codes
- After a battleground and after a turn-in the chat writes "Honor Points" and "Arathi Basin Marks" out (`ns.ChatParts`); the other texts keep the short words
- `tests/lib/pvp_client.lua` checks every line a test prints for orange behind the prefix and for a link without a color behind it

## Prices and the character's readings

- **Prices:** `ns.PriceOf(prices, id)` gives what a vendor showed, else the shipped price. The shipped ones count as they are, and no text calls a price unconfirmed (FRV-1115); one that differs at the vendor is told once in the chat. An offer is saved only when every cost entry was read: an entry that is hidden, not loaded or neither Honor nor a mark leaves the whole offer out, and offers not loaded are read again while the merchant is open. Gold 10% lower is the reputation discount, not another price. An epic armor piece has no price: it is its blue piece and the slot's seal
- **Vendors:** the Horde's are from the web and marked `unverified`. Pix Xizzix sells for Reals, nothing of hers is in the reward data, so the scan saves nothing there
- **The character is read, never counted:** everything is read again at login and 0.5 s after an event, so it cannot drift. A value that is hidden, missing or fails leaves the last good reading in place; bags without a single item, and gear with nothing worn at a session's first reading, are not loaded yet. The bank is read only while it is open
- **A purchase** is a reward or seal more (worn, bags and bank together) and less Honor while a merchant is open or just closed. The half that the game tells first waits 5 s for the other. Its price in the history is `ns.PriceOf`'s. **A seal** is a blue piece gone and its epic one there between two readings. Nothing is noticed before the session has read both bags and gear, so what changed while the AddOn was off is owned without a history line
- **Rank Points a week** are the average of at most the last four whole weeks; a week without a reading counts as 0. A total below the week's start is a new season only when a second reading confirms it. The week ends at the weekly reset (`C_DateAndTime.GetSecondsUntilWeeklyReset`)

## The battleground log

- **What a game gave** is the reading after it against the one as the player entered (`ns.GameReading`: Honor, the Rank Points in total, marks in bags and bank), never a chat line. Readings go on for 30 s after leaving, since marks come late, and stop when Honor or a mark gets less (spent). The chat line waits 6 s
- **From entering to leaving**, by the instance map at `PLAYER_ENTERING_WORLD`. A `/reload` or a login inside goes on with the saved `game`; a login elsewhere ends it as it was last read; a game without its first reading (the AddOn installed or switched on inside) is not recorded
- **The result** comes when the match is complete; left before that it is "left". `GetBattlefieldWinner` counts only from `Engaged` on: while the gates are closed it can still be the last match's
- **The scoreboard row** is read at the end and again 1 and 3 s later: every field of it can be hidden, each is kept only when `issecretvalue` lets it
- **Rates** are made of the newest 20 games of a battleground and `known` from 3 played to their end (the plan fills fewer up, `ns.PlayRates`); games at a cap are left out of that average (`capped`, `rankCapped`, `marksFull`). An hour is an hour inside, "with the queue" adds the wait, of which only the part after the game before counts

## The plan

The rules, as FRV-680 and FRV-663 (part 2) define them, are in the comments of `Plan.lua`; `README.md` tells them to the player. What to know before changing them:

- **A state goes in, a plan comes out** (`ns.MakePlan`): it picks the next purchase, lets the time pass that it takes, and picks again until nothing is a gain. The fixture in `plan_test.lua` gives the same order as FRV-663's simulation (`week 1, 10 hours` and `week 7 with the gauntlets`)
- **Worth** is on Pawn's scale or the built-in weights; `ns.FLAT_BONUS` and `ns.TRINKET_VALUE` are points of the class's built-in profile and are turned into Pawn's by the set bonuses both can value. An item the game has not loaded has no worth: it is left out, asked for, and `/fpg plan` waits up to 5 s for it
- **The gear** is what is worn and the PvP rewards held. A worn reward is one of those owned, never both. An epic piece held counts as its blue one too, for what can still be bought; only the better of the two is worn
- **What the games pay** (`ns.PlayRates`, FRV-1117) is never nil: `n` own games count `n / 3` and the average of all the rest, own ones alone from 3 on, a built-in game (400 Honor in 20 minutes) before the first. `best` is only a battleground with games of its own, else `"any"`: then a step's `games.any` are games of no battleground in particular and bring no marks. `own` counts the battlegrounds with games of their own; the texts compare ("pays you best") only from two on. The Battlegrounds tab's table, the Honor in its advice and the known rates of `/fpg rates` are what the games gave, never a mixed number; the marks behind the advice's number of games and the marks estimate of `/fpg rates` (fewer than three games) are the plan's
- **The cap rule** (from 90% of the Honor cap) rests while the aim can be paid before Honor is lost, and never spends a pinned aim's Honor
- **The two hands together** (FRV-1098): `Options` also tries a weapon with a shield, an item held or (with `dual`) a second weapon, but only when both gain more together than each by itself, which is so against a two-hander: else the two single purchases are the plan's, one after the other
- **Nothing costs more Honor than the cap** (FRV-1102): `Options` drops a purchase above it, so three dear pieces of a set come as singles and pairs. Pieces that only all three together would make a gain are then not in the plan. `After` never lets more Honor than the cap be carried on, whether games for marks or the wait for a rank bring it (FRV-1103)
- **What costs the aim nothing** (FRV-1099): while the aim's rank is not in sight or not told (`hours` nil), and for a pinned one from 90% of the cap on, what can be bought now goes first when it leaves the aim's whole price, Honor and marks. Only while a pinned aim's rank is in sight may the saving rule spend its Honor too, when that is earned again before the rank is reached
- **The aim's own blue piece goes first** (FRV-1101, `BlueFirst`) when the aim is a pair that waits for its seal's rank, and the blue piece is a gain by itself and can be paid before that rank: it is a part of the aim's price, so it delays nothing. `plan.aim` is then the epic piece alone, as it stands with the blue one owned. Only with the Honor nearly full and the blue piece's marks missing do the other rules go before it, and the aim is the pair until then, so its missing marks are told. What tells the player what to do now (the line, the tracker, the aim's alert, the queue advice, the highlight, the way, a row of the Characters tab) goes by `ns.StepToDo(plan)`, never by `plan.aim` itself
- **The PvP trinket and a pin** (FRV-1100): the trinket is no reward of `Options`; for a pinned aim `Pick` puts it at their head, so it goes before the pin when it costs that nothing
- **Hours** are hours of battlegrounds with their queues. A week has as many as the log shows, 10 until it is a week old. Rank Points a week: the games' with the turn-ins' (`ns.TurnInPace`), or the last whole weeks', which hold both, whichever is more; at the weekly cap, the cap's; nothing known yet, an estimate, and the plan says so
- **Cost:** 4 ms on average and up to 22 ms for a class with three set lines (Lua 5.1 on the maintainer's PC), the picks add 1 to 6 ms. The worst case, every reward a gain and none owned, takes 15 ms on average and up to 40 ms (a shaman), with the hands' pairs as without them: a pair is priced only after its worth was found to be a gain. `ns.GetPlan` makes it when asked after `ns.PlanChanged()` or a minute later
- **After a change** `ns.PlanChanged()` tells those who show the plan (`ns.OnPlanChanged`: the window, the highlight, the alerts) once, 0.5 s later, 5 s in a fight or battleground. A reading of the character is a change only when it brings something new. While values are missing it tries again each second, ten times; an item the game fails to load three times is one it does not have (the Horde hunter's 272491) and no longer counts as loading

## The line, the alerts and the window

- **One line per state** (`ns.StepLine`), made of the plan's numbers only; the texts are in `Locale.lua` and `line_test.lua` holds each word for word. A step's numbers count from the step before it, so the line is shown for what comes first (the aim, or the purchase before it); the window says of a later step only when it comes
- **An alert is told once:** the aim's once per aim for good (`told.aims`), the week's cap once a week, the open Field of Honor week once a login, Honor's once per purchase it names, the Reals' (with the `honor` switch) once per pick and marks' once per mark until the next `/reload`. One that is switched off is not taken as told. They wait until every item's value is there, since the aim may be another until then. `Alerts.lua` never reads the character: a reading is what calls it
- **In a fight or battleground** only the chat line comes; the text and the sound wait for its end and stay away when the aim is no longer the same or can no longer be bought
- **Blizzard's frames** are only read: the highlight is an own child frame of the offer's frame, shown or hidden after `MerchantFrame_Update` ran. Extended Vendor UI (Krowi), which the maintainer uses, hides `MerchantItem<i>` and pages its own slots: `Vendor.lua` is a plugin of it (`KrowiEVU.PluginsApi`, in `## OptionalDeps`) and marks those
- **The way:** only a waypoint or pin this AddOn has set is moved or removed. A map pin of the player's own is never replaced: then the place goes to the chat

## The Battlegrounds tab

- **The table** is `ns.GameRates` with a start time: every game entered since then, not only the newest 20, while the plan, `/fpg rates` and the advice stay with those 20. A queue's wait still counts from the end of the game before, also when that one is outside the period
- **"?"** is per number: fewer than 3 games (`ns.RATE_KNOWN`) that count for it, so a battleground with five games of which three ended at the Honor cap has no Honor average
- **The advice** always counts the queue, whatever the table's switch (`queueTime`) says
- **The Rank Points' line** names the first rank the plan's steps wait for, else the next one. A `partial` week (the first one read, or one after weeks without a reading) has no known start: "or more"
- **Reset** empties `games` only. The running `game` stays and is recorded at its end; `weeks` stays, it holds no game

## The Characters tab

- **Everything comes from the saved data** (FRV-692): the rows, and the plan of a character that is not played, made by the same `State` and `ns.MakePlan` as one's own. `characters_test.lua` holds that both are the same for the same state
- **`State(char, other)` only reads** the table of another character. What it may not ask of the game, since the answer is that of the character played: `CanDualWield` (`dual`), Pawn (`ns.SavedWeights`), the week's cap (`ns.RankNow`, the season's week is the same for all; the open Field of Honor week goes by it too) and the pace, which counts to its last reading, not to now
- **A table without a `time` is no row** of another character (FRV-1090): it was never read, since the AddOn is off there. `PLAYER_LOGIN` creates the table all the same, `/fpg pin` and the other commands work while the AddOn is off
- **"by built-in weights"** stands in a row only when that character may use a Pawn scale (`mayUsePawn`: Pawn is loaded, or a scale is its saved choice): without Pawn its own plan is the same (FRV-1091)
- **Its settings** are its own set, else All characters' (`ns.GetDBOf`), as when it is played
- **A plan is kept** until something changes that concerns the others too: `ns.PlanChanged(true)` says that only the played character's data changed. `ns.OthersChanged()` that only theirs did: the settings' `OnRefresh` calls it, since a change of a set the played character does not use runs no `Apply`. A change of prices or settings makes all of them again when they are asked for, a loaded item only those that still miss a value (12 characters take about 170 ms)
- **A changed format of a saved part** makes `ns.NeedsLogin` true for the old one ("Log in to refresh") unless a migration brings it up to date: a part the plan starts to read is added to its check
- **The view on the Plan tab is read only:** no pin or skip, no way to a vendor and no enchants (these are valued for the character played). It ends with `Back to my plan`, a closed window or a forgotten character. The other tabs, the tracker, the alerts and the tooltips always stay with the character played
- **Forgetting** takes the whole table out, `games` and `recipes` with it, never that of the character played: its next reading would write it again

## The tracker

- **It follows `ns.OnPlanChanged`** and keeps what it shows while values of items are missing. It reads nothing from the game
- **An own, unprotected frame:** it may show, hide and move in a fight. Never anchor a protected frame to it or parent one to it
- **Whether a fight is on** is told by `PLAYER_REGEN_DISABLED` and `PLAYER_REGEN_ENABLED`, not asked while they are handled
- Hidden without an aim and while `char.rank` is nil (the game never told a rank)

## The item tooltip

- **The block** (`ns.SoldByLines`, FRV-775) stands on the tooltip of every item `ns.KindOf` knows: rewards and seals, not an epic armor piece, which no vendor sells. At most three lines, each wrapped, so none makes the tooltip wider; `tooltip_test.lua` holds every item's lines to 45 characters. A reward has the vendor of its own faction, a seal that of the player's. It says nothing of an `unverified` vendor
- **ForeverArtisan** (read in its 0.9.62) adds its "Sold by" in an item post-call on `GameTooltip` and `ItemRefTooltip` and asks `ForeverArtisan.TipOn("sold")` each time (`ForeverArtisan_Contacts/Finder.lua`, `addToTooltip`). Its settings page and slash command ask the same function. `Tooltip.lua` wraps it at the login: an item pre-call notes whether the tooltip being built gets the block, and the answer is no only for "sold" and only in that build's frame (`GetTime()`). A post-call cannot end it: the order of the AddOns' post-calls is not ours. The worn item's tooltips are left out, as ForeverArtisan leaves them out: they can be built in between
- **The place in the plan** (`ns.PlanTipLine`, FRV-687) is one more wrapped line of the same post-call, with its own option (`planTooltip`), and also on the epic pieces, which have no block. It uses the plan `ns.OnPlanChanged` told last: a tooltip never has a plan made. A later step's numbers are those once the steps before it are bought, as everywhere, so "you can buy it now" is said only of the aim and the first step
- After a ForeverArtisan update that brings its line back on PvP items, look at those two places first

## `/fpg debug`

Prints what the client answers now: rank and Rank Points (`C_MajorFactions.GetMajorFactionProgressionInfo`, the numbers of the Character window's PvP page), Honor, the marks in the bags and with the bank, the AddOn restrictions in force (`C_RestrictedActions.IsAddOnRestrictionActive`), what is saved of the character after a fresh reading, the match's state, winner and side by every function that tells them with the own scoreboard row, what the plan is made of and how long it took, and how many offers with and without a rank line the vendors showed as not purchasable (the question of the rank lock). Every value goes through `issecretvalue` and prints as `secret` when hidden. The character's readings are seen in game (2026-12-19), the vendors' and the battlegrounds' not yet. It also says how many seconds after the login or `/reload` the client told the first finished quest (FRV-1118).

## Release

- **State:** prepared for CurseForge, not released. The project and its ID are the maintainer's step; `## X-Curse-Project-ID:` is added only with the ID he gives ([`docs/releasing.md`](../../docs/releasing.md#adding-an-addon-to-curseforge))
- **Until the first release** the changelog holds one section, "First release on CurseForge": a change before it renames that section to its version and adds what the player should know to its list, since nobody had an earlier version. After the first release every version has its own section, as on every AddOn on CurseForge
- `CURSEFORGE.md` is the short text, `README.md` the long one. A change that makes either wrong corrects it
