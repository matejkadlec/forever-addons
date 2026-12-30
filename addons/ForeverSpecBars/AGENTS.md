# ForeverSpecBars (`addons/ForeverSpecBars/`)

> **Scope:** the ForeverSpecBars AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, the rule for taking a macro off or putting it back, a safety rule, the saved data, a slash command or the game facts it rests on change; the user-facing description lives in this folder's [`README.md`](README.md), the player's guide. Every version has its section in [`CHANGELOG.md`](CHANGELOG.md).

Macros of the other talent spec's spells leave the action bars and come back with their spec (FRV-931; label `forever-spec-bars`, shortname FSB, `/fsb`). Standalone: it needs no other AddOn. The API facts it rests on are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md) (Action bars and dual spec); seen working in game by the maintainer (FRV-1187), what is still to be measured stands at the end of that section.

## Files

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua`, `Media/JimsForeverAddOns.tga` | The shared file of every first-party AddOn and its icon: identical copies, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `JimsForeverSettings.lua` | The shared settings code: an identical copy, never edited here alone. This AddOn only carries it, its page does not use it yet ([`addons/AGENTS.md`](../AGENTS.md#shared-settings-jimsforeversettingslua)) |
| `Locale.lua` | Every shown text (`ns.L`) |
| `Core.lua` | The rule without game calls: a macro's spells (`ns.ParseMacro`), the verdict (`ns.Decide`, `ns.Verdict`), which macro a slot or a record means (`ns.Candidates`, `ns.PickedMacro`, `ns.FindMacro`), the records (`ns.PutBack`, `ns.AddHeld`, `ns.RemoveHeld`), the spells the game pushed on a swap (`ns.NotePush`, `ns.StartSwap`, `ns.PushesLanded`, `ns.SwapPush`, `ns.CastsSpell`), the settle wait (`ns.SettleDue`), the chat lines, the log's lines, the cleanup of the saved data |
| `ForeverSpecBarsClient.lua` | What it reads from the client: talent specs, spells, macros, action slots, the cursor (`ns.Client`) |
| `ForeverSpecBars.lua` | A run and its steps, the debug log, the events and the slash commands |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spec Bars` |
| `README.md`, `CHANGELOG.md`, `LICENSE` | The player's guide, what changed in each version and the copy of the root `LICENSE` |

Tests in `tests/foreverspecbars/`: `core_test.lua` (the rule), `addon_test.lua` (the whole AddOn on a faked client).

## A run

- **When:** after a dual spec swap (`ACTIVE_TALENT_GROUP_CHANGED`) and after a login or `/reload`, once the bars, spells and macros were quiet for `ns.QUIET_SECONDS` (1 s), at most `ns.MAX_WAIT_SECONDS` (10 s) later; `/fsb run` runs it at once. Every run, that one too, waits until the last spell the game pushed is `ns.PUSH_LAND_SECONDS` (2.5 s) old: the game writes it into its slot, over whatever is there, up to 1.6 s after it told of it
- **A macro goes off its slot** when none of the spells its text names is known now and one of them is known in another talent spec: seen known while that spec was active, or a talent bought in it (read with `C_Traits`). The spells are those of its `#showtooltip` / `#show`, `/cast`, `/use`, `/castsequence`, `/castrandom` and `/userandom` lines
- **Never touched:** a macro without a spell, and a macro of spells that no spec has learned
- **It returns to its slot** when that spec is active again, and also when the active spec has learned its spell since (the setting `restore`). An empty slot gets it back, also one that the same run has just emptied of the other spec's macro; a macro that is gone gives the record up with a chat line, whatever its slot holds
- **A slot in use keeps what it holds, and the record waits** (FRV-1250): it is never forgotten for that, the chat says it once (`told` in the record; a run the player asks for says it again), and a later run puts the macro back when the slot is free. So a slot can have several records of one spec, of macros of different names: the newest goes first
- **A spell the game pushed during the swap does not count as in use** (FRV-1250): a swap teaches the spec's talent spells again, and the game puts them into empty slots, those this AddOn emptied included (`SPELL_PUSHED_TO_ACTIONBAR`)
  - Such a push is one from `ns.PUSH_LEAD_SECONDS` (3 s) before `ACTIVE_TALENT_GROUP_CHANGED` to the end of the swap's run, however long that waits (`swapOpen`, `pushes`)
  - In a held macro's slot the spell gives way to the macro. In another slot it goes when a macro that casts it came back in this run and is on the bars
  - Only while the slot still holds that very spell (its ID, or its name under another rank's ID). Any other pushed spell stays, it may really be new
- **A macro is found by its name,** by its text among several of that name, never by its index: indices shift

## Safety rules

- **Only the slots 1 to 180 are ever asked or changed** (`ns.MAX_SLOT`, `ns.ValidSlot`): `PlaceAction` on a slot that does not exist can crash the client
- **A spell is taken off only when the swap pushed it** (above); every other spell or item stays where it is
- **Nothing changes in combat** (the run waits for the fight's end), while something is on the cursor, or before the spell book has spells: until then every spell would look unknown
- A slot, a macro or the cursor that the client does not tell, or hides as a secret value, changes nothing
- **A spell is different:** one the client does not tell or hides counts as not known now, so its macro can go when another spec knows the spell. Only the check that the spell book has spells guards against that

## Settings, commands and saved data

- One chat line for each run that changed something. `Chat messages`: Off, Changes (the default), All (also why a run changed nothing). A run you asked for always answers
- `/fsb status`: what is held for each talent spec. `/fsb undo`: what the last run took off goes back. `/fsb off`: every macro it holds goes back
- `/fsb debug`: starts or stops a log of the events and slot changes around a swap, at most `ns.LOG_LIMIT` (4000) lines, saved per character
- `ForeverSpecBarsSettings` (account): `enabled`, `restore`, `chat`
- `ForeverSpecBarsDB` (per character, cleaned by `ns.CleanCharacter`): `held` (the records by the talent spec they go back in, each with `told` once the chat has said that it waits), `known` (the macros' spells seen known in each spec), `last` (what the last run took off, for `/fsb undo`), `debug` and `log`
