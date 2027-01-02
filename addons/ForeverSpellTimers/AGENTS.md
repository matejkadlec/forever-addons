# ForeverSpellTimers (`addons/ForeverSpellTimers/`)

> **Scope:** the ForeverSpellTimers AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, a tracked spell or reminder, a way of tracking, the Unsealed Wrath helper, the seal meter, the moving in Edit Mode, the saved data, a slash command or the game facts it rests on change; the user-facing description lives in this folder's [`README.md`](README.md), the player's guide. Every version has its section in [`CHANGELOG.md`](CHANGELOG.md).

Countdown bars for timed spells of the player's class, a line for each buff that is missing, wrong or about to run out, and a helper for the Paladin's seal cycle (label `forever-spell-timers`, shortname FST, `/fst`). The game facts it rests on, and which of them are seen in game, are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md).

## Files

Files marked "no game calls" are run by `tests/foreverspelltimers/` outside the client: keep them so, and put what asks the client into the file beside them.

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua`, `Media/JimsForeverAddOns.tga` | The shared file of every first-party AddOn and its icon: identical copies, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `JimsForeverSettings.lua` | The shared settings code: an identical copy, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-settings-jimsforeversettingslua)) |
| `Spells.lua` | The registry of the tracked spells ([The bars](#the-bars)); its fields are described at its top |
| `reminders/Registry.lua` | The registry of the reminders ([The reminders](#the-reminders-frv-857)): an entry's fields, described at its top, and what the classes share (FRV-1077) |
| `reminders/<Class>.lua` | One file per class (`Paladin`, `Hunter`, `Priest`, `Mage`, `Warlock`, `Rogue`, `Shaman`, `Warrior`, `Druid`): its reminders, the settings several of them share, its talents and its sample lines |
| `Core.lua` | The bars' tracking and the default settings, no game calls |
| `ComboPoints.lua` | How long a finishing move lasts by its combo points and a talent's rank: the rule and the points of a cast without game calls, and their reads (FRV-989) |
| `Totems.lua`, `TotemReads.lua` | What stands in each totem slot, no game calls; its reads and events (FRV-992) |
| `SealCycle.lua` | The seal cycle, no game calls: the seal pair, the Echo stacks, the steps, Seal of Wisdom at low mana with its limits (FRV-1066), Seal of Light at low health (FRV-1206), the release of their own stacks (FRV-1252) |
| `SealTexts.lua` | The helper's three kinds of text (cast, swing, last swing) with their settings, defaults and checks, no game calls |
| `SealHelper.lua` | The helper's frame and reads: the talent, the weapon's speed from its tooltip, the stacks in a fight, the mana |
| `SealHealth.lua` | Which of the helper's two texts shows, the step at enough health or the one at low health ([The Unsealed Wrath helper](#the-unsealed-wrath-helper), FRV-1206) |
| `SealLog.lua`, `SealMeter.lua` | The seal meter's log (a fight's sums, the averages, the cycle values), no game calls; its events, the damage meter's totals and `/fst seals` (FRV-848) |
| `Conditions.lua`, `ConditionState.lua` | When a text shows (its "Enable conditions", their check, which one holds or hides it), no game calls; the one frame that reads what they go by for every such text (FRV-875) |
| `TextEffects.lua` | A text with its icon, font, size, color and effect: for the helper, the reminders and the settings' samples |
| `ReminderCore.lua` | How each buff stands, the lines and their order, the reminders' default settings, no game calls |
| `ReminderChecks.lua` | The checks that go by no buff, no game calls: shots and signs of melee inside a window, the tracking list, the pet in time, the shield, the ammo, the bags, the weapons, who else tanks, the answer to a spell that hit the player |
| `ReminderReads.lua` | What the client tells for these checks, each only while a reminder that is on asks for it; what a character remembers of its pet and its Soulstone |
| `ReminderBlock.lua` | What the client tells about buffs, casts, the stance bar and the buffs the player turns off, the block of lines, `/fst reminders`, `/fst debug reminders` |
| `Spec.lua` | The spec: the talent tree with the most points, chosen without game calls (FRV-862); whether the player has a talent (`ns.HasTalent`, FRV-865) and the rank in one (`ns.GetTalentRank`, FRV-989) |
| `EditMode.lua` | Moving a frame in Edit Mode: `ns.CreateMover`, one per piece that can stand on its own |
| `FightReads.lua` | For `/fst debug` only: what a fight lets the helper read, and the test texts of `/fst debug health <number>` that the client switches by the target's health (FRV-840) |
| `SettingsList.lua` | Every setting declared once for the shared settings code (FRV-575), with what follows its change |
| `ForeverSpellTimers.lua` | The bars' frames, the events, the client's answers, the slash commands |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spell Timers`: the page, its tabs (General and one per class of `Spells.lua` and `reminders/`) and which cards they hold |
| `SettingsCards.lua` | The page's cards: a card, a row of each kind and the groups of a card's texts, handed over in `ns.SettingsCards` (FRV-1077) |
| `README.md`, `CHANGELOG.md`, `LICENSE` | The player's guide, what changed in each version and the copy of the root `LICENSE` |

## The bars

- **A new spell is one new entry in `Spells.lua`** and nothing else: class, spell IDs, the way of tracking, duration, how many at once, color, texts. Its `key` is in the saved settings: never change one that was released
- **What gets a bar** (the maintainer's rule, FRV-1352): what is on the player or belongs to the player (a buff, a totem, a pet), not a debuff on an enemy, such as Vampiric Embrace or Devouring Plague. Banish and Subjugate Demon stay until he says otherwise, they time an enemy under control; so does Weakened Soul, which tells when the shield can be cast on that target again
- **Tracking:** `aura` (the time from the buff itself), `cast` (each cast starts a bar) or `totem` (what stands in a slot)
- **A buff in combat:** the client hides the player's buffs there, so the time runs from the cast, and the buff's aura instance ID tells when it ends
- One group of bars, the one that ends first on top. Width, height and icon are shared, on/off and color are per spell
- **Tracked now:**
  - Hunter: Summon Hawk, up to 2 hawks, 18 s each, from the player's `UNIT_SPELLCAST_SUCCEEDED`
  - Paladin: the seals, one bar with the seal's icon and name
  - Priest (FRV-977): Weakened Soul, Power Infusion, Fade
  - Mage (FRV-979): Ice Barrier, Arcane Power, Ice Block
  - Warlock (FRV-981): Banish, Subjugate Demon
  - Warrior, Rogue, Druid and Shaman (FRV-986): their cooldown buffs, some off by default
  - Rogue (FRV-989): Slice and Dice, whose length goes by the combo points of the cast and a talent's rank
  - Shaman (FRV-992): the totems, a bar per element, by default only those that last under a minute. What stands is the client's answer, in a fight the player's casts and the events, else unknown

## The Unsealed Wrath helper

For Paladins with that talent (FRV-833, FRV-834): one text with the seal's icon above the place of the seal bar, the next step of the seal cycle. It shows also with that bar off.

- **The seal to stack** is the one the seal meter measured as stronger with the weapon (`Enable dynamic seal switching`, FRV-843), or the one of the main hand's base speed
- **The stacks** are counted in combat from `PLAYER_SWING` and the player's `UNIT_AURA` that a landed swing brings (FRV-846)
- **Low mana** (FRV-1066): Seal of Wisdom takes the place of the next seal. The mana is read, or told by the spell costs where the client hides it
- **Low health** (FRV-1206): Seal of Light takes the place of the next seal. The client never tells the health, so the helper draws two texts at one place, and the client shows one of them: it looks the health up in a curve whose alpha goes unread into the frame of each text. Which of the two limits counts goes by whether Seal of Light is up
- **Three stacks of Wisdom or Light** (FRV-1252, `Prefer to consume stacks of Wisdom` / `of Light`): that seal is not preferred while they are up, so the text names the seal it would name without it, if there is mana for that one. Each of the two has its own key in the count (`ns.SealKey`); `other` is only Seal of Justice and Seal of the Crusader, and in fights logged before 2.31.0 also these two
- **The seal meter** (FRV-848) logs each fight's swings and takes the totals from `C_DamageMeter` after it. `/fst seals` prints it

## When a text shows

The helper and the reminders show by conditions the player ticks (`Conditions.lua`). `ConditionState.lua` reads combat, instance, death, flight path, the group (FRV-876), the target, the mount and resting (FRV-877) once for all of them.

## The reminders (FRV-857)

A line under the bars for each buff that is missing, wrong or about to run out.

- **A new buff reminder is one new entry in its class's file in `reminders/`:** class, spells, own or anybody's, the check that says how it stands, texts, options of its own. The settings that several reminders of the class share stand there too. A reminder that needs another answer gets a check of its own
- **The order:** the entries of a class's file are in the order of their lines of the same kind. `reminders/Registry.lua` comes before the class files in the `.toc`; the order of those is only the order in which the classes are listed
- **How a buff stands** is read, or in a fight told by the player's own cast, death, the stance bar or that he turned the buff off (FRV-1240: `/cancelaura` by its name or ID; a right-click whose buff the client hides makes only a buff he should not have unknown, so no line comes from a guess). Else it is unknown, and **unknown shows nothing**
- **Reminders now:**
  - Paladin: a Blessing (any, or the one he picks), his own Aura, a Seal, Righteous Fury by the spec (FRV-862), the line to turn it off while somebody else tanks (FRV-1240)
  - Hunter: his own Aspect, Cheetah or Pack in a fight, Trueshot Aura (FRV-863); the Aspect that fits his shots or the melee he is stuck in, by his `Fighting style` (FRV-864); his tracking, pet and ammo (FRV-865)
  - Priest: Fortitude, Inner Fire, Divine Spirit, Shadowform and three that are off by default (FRV-977); Inner Fire and Shadowguard also by their charges (FRV-978); for a Human Feedback as the answer to a spell that hit him (FRV-1353)
  - Mage: Arcane Intellect, armor, Ice Barrier (FRV-979), the best mana gem (FRV-980)
  - Warlock: his demon, armor, Soul Link, Demonic Sacrifice (FRV-981); Healthstone, Soul Shards, Soulstone, weapon stone (FRV-982)
  - Rogue: the poisons, per hand (FRV-988)
  - Shaman: the weapon imbue, Water Shield or Lightning Shield (FRV-991), a fight without a totem (FRV-992)
  - Warrior: Battle Shout, his stance and shield as a tank or none (FRV-987)
  - Druid: Mark of the Wild, Thorns, the forms (FRV-990)

## Places

- Everything is moved in Edit Mode with an overlay of the AddOn's own, shown on the `EditMode.Enter` / `Exit` callbacks. It snaps to the screen's horizontal center within Blizzard's magnetism range while `Snap to Elements` is on
- The helper's text and the reminders are one object with the bars by default. With `Move with the seal bar` (FRV-845) or `Move with the timer bars` off they stand apart, each with its own mover

## Settings and saved data

- `ForeverSpellTimersSettings` (account): the declared settings as All characters use them, and `characters` with the sets of characters with their own. The places of the bars, the helper's text and the reminders, and `timingLog` (`/fst debug timing`), are one for the account: they are not declared
- `ForeverSpellTimersSealLog` (per character): the seal meter's log, at most 200 fights; its fields are described at the top of `SealLog.lua`
- `ForeverSpellTimersCharacter` (per character): what the character remembers of its pet and its Soulstone, and `durations`, the times of spells read from the client that differ from the usual ones (`ns.LearnDuration`)
