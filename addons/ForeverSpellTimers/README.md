# Forever Spell Timers

Countdown bars for timed spells in **WoW: Forever**, so you see when one runs out without looking for it among your buffs.

## Who it is for

- **Paladins:** a bar for your active seal, and a reminder for a missing Blessing, Aura or seal and for Righteous Fury. With the talent Unsealed Wrath also a text with the next step of your seal cycle
- **Hunters:** a reminder for a missing or wrong Aspect, Trueshot Aura, your tracking, your pet and your ammo. With the talent Summon Hawk also a bar for each of your hawks
- **Priests:** a bar for Weakened Soul, and a reminder for missing Fortitude, Inner Fire, Divine Spirit and Shadowform. For Humans also one to cast Feedback when a spell hits them
- **Mages:** a bar for Ice Barrier, and a reminder for missing Arcane Intellect, armor, Ice Barrier and mana gem
- **Warlocks:** a bar for Banish and Subjugate Demon, and a reminder for a missing demon, armor, Soul Link, Healthstone, Soulstone and weapon stone, and for low Soul Shards
- **Warriors:** a bar for Death Wish, Recklessness, Shield Wall and Last Stand, and a reminder for a missing Battle Shout, the wrong stance and a tank without a shield
- **Rogues:** a bar for Slice and Dice, Blade Flurry, Adrenaline Rush and Evasion, and a reminder for a weapon without a poison, or with one that is about to run out
- **Druids:** a bar for Barkskin, Innervate, Tiger's Fury and Frenzied Regeneration, and a reminder for missing Mark of the Wild and Thorns and for a fight out of Cat, Bear or Moonkin Form
- **Shamans:** a bar for your short totems, Rage of the Farseer and Lightning Mastery, and a reminder for a missing weapon imbue, for Water Shield or Lightning Shield once you have learned Water Shield, and in a group for a fight without a totem

## What you see

It works without any setting. The bars stand a little below the middle of your screen:

- **Your seal:** its icon, its name and the time left. A new seal replaces it, and the same seal cast again starts over
- **Your hawks:** up to 2 bars of 18 seconds each. A third cast replaces the bar of the oldest hawk
- **Your Power Word: Shield:** 15 seconds until the target of your last shield can be shielded again. Bars for Power Infusion and Fade can be switched on in the settings
- **Your Ice Barrier:** 60 seconds, as long as its bonus to your Frost damage. Bars for Arcane Power and Ice Block can be switched on in the settings
- **Your Banish and Subjugate Demon:** 20 or 30 seconds by the rank of your Banish, and 5 minutes at most until the demon is free again
- **Your Death Wish, Recklessness, Shield Wall and Last Stand:** 30, 15, 12 and 20 seconds. Bars for Retaliation, Sweeping Strikes, Shield Block and Battle Shout can be switched on in the settings
- **Your Slice and Dice:** 9 to 21 seconds by your combo points, longer with Improved Slice and Dice. Blade Flurry, Adrenaline Rush and Evasion have 15 seconds each; a bar for Sprint can be switched on in the settings
- **Your Barkskin, Innervate, Tiger's Fury and Frenzied Regeneration:** 15, 20, 6 and 10 seconds. Bars for Nature's Grasp and Dash can be switched on in the settings
- **Your totems:** a bar for each element, with the name and icon of the totem that stands there. By default only for totems that last under a minute, such as Searing, Earthbind, Mana Tide or Grounding Totem; switch `Only totems that last under a minute` off to see them all
- **Unsealed Wrath:** a line above the seal's bar tells you what to do next: `Cast Seal of Righteousness`, `Keep hitting 1/3`, `Hit to release 3`. It finds out in your fights whether Seal of Righteousness or Seal of Command does more damage with your weapon, and has you stack that one; until it knows, it goes by your weapon's speed. With a fast weapon (2.5 or faster) that is Seal of Righteousness and Seal of Fury, so fight with Seal of Command yourself for a while if you want it compared. Uncheck `Enable dynamic seal switching` in the settings to always go by the speed. It shows in a fight, in dungeons, raids and battlegrounds, and after a fight while you have stacks left, but out of a fight not while you are mounted or in a city; you can change that in the settings, also to show it in a group or with an enemy as your target
  - **Out of mana:** in a fight with less than 10% of your mana it tells you to `Cast Seal of Wisdom` in place of the next damage seal, then to `Keep hitting for mana 1/3`, until you are back at 20%. Both numbers are in the settings, and `Prefer Seal of Wisdom when out of mana` switches it off
  - **Low health:** in a fight with less than 35% of your health it tells you to `Cast Seal of Light` in place of the next damage seal, then to `Keep hitting for health 1/3`, until you are back at 55%. Both numbers are in the settings, and `Prefer Seal of Light at low health` switches it off. With little mana too, Seal of Light comes first while you have the mana for it
  - **3 stacks of Wisdom or Light:** the text tells you to cast another seal, whose first hit releases them, also while your mana or health is still low; after that seal's own 3 hits it is the turn of Seal of Wisdom or Seal of Light again. Normally it names the damage seal you stack, with both mana and health low the other one of the two. Without the mana for that seal you keep hitting. `Prefer to consume stacks of Wisdom` and `Prefer to consume stacks of Light` switch it off
- **Reminders:** a line under the bars when something is missing, wrong or about to run out. They show in a fight, in dungeons, raids and battlegrounds; when, how they look and which ones you want is in the settings
  - **Paladins:** `You don't have an active Blessing`, `You don't have an active Aura`, `Refresh your Blessing of Might before it expires`, and in a fight `You don't have an active Seal`. Pick a `Blessing I want` in the settings and only that one counts
  - **Righteous Fury** goes by your talents: with most points in Protection you are told when it is missing or about to run out, with most in Holy or Retribution to `Turn off Righteous Fury`. The line to turn it off shows only while somebody else in your party or raid tanks, and goes as soon as you turn the buff off, also in a fight. `Expect Righteous Fury` sets it to `Always` or `Never` instead, and `Tell me to turn it off` can show that line `In any group` or `Always`
  - **Hunters:** `You don't have an active Aspect`, `You don't have an active Trueshot Aura` if you have learned it, and `Switch to Aspect of the Hawk` when Cheetah or Pack is still on 3 seconds into a fight; you can set 1 to 10 seconds
    - **Your shots:** stuck in melee without a shot for 3 seconds you are told to `Switch to Aspect of the Monkey`, and back to the Hawk once you shoot again. Do you fight in melee by choice? Set `Fighting style` to `Melee`, and the lines name Aspect of the Beast instead
    - **Tracking:** `You don't have an active Tracking` while the minimap tracks nothing, and `Switch to Track Humanoids` in a battleground
    - **Your pet:** a line while it is dead, dismissed, unhappy or on Passive in a fight. With the talent Lone Wolf it is the other way round: `Dismiss your pet (Lone Wolf)`. `Expect a pet` sets it to `Always` or `Never` instead
    - **Ammo:** `You have no ammo`, and `You are low on ammo` with fewer than 200 left; you can set 50 to 1000
  - **Priests:** `You don't have an active Power Word: Fortitude`, `Inner Fire` or `Divine Spirit`, and a line before each runs out. Another Priest's Fortitude or Spirit counts, Prayers too
    - **Inner Fire's charges:** `Refresh your Inner Fire (4 charges left)` with fewer than 5 left, so you can renew it before a pull; you can set 1 to 20
    - **Shadowform:** a line in a fight once you have been out of it for 8 seconds, so you have time to heal and go back; you can set 3 to 30
    - **Feedback (Humans):** `Cast Feedback` for 5 seconds after a spell hits you, also one your shield absorbs, while Feedback is ready and you have the mana for it; you can set 2 to 15. No line while none of the enemies around you has mana
    - Shadow Protection, Shadowguard (Trolls) and Touch of Weakness (Undead) can be switched on
  - **Mages:** `You don't have an active Arcane Intellect` or `Armor`, and a line before each runs out. Another Mage's Arcane Intellect counts, Arcane Brilliance too. Pick an `Armor I want` in the settings and only that one counts
    - **Ice Barrier:** a line in a fight with an enemy as your target while it is not up, if you have the talent
    - **Mana gem:** `You have no Mana Ruby` while the best gem you can conjure is not in your bags. One you use in a fight is missed after it
  - **Warlocks:** `You don't have an active Demon` while none is out, `You don't have an active Demon Armor` while no armor is on you, and a line before it runs out. Pick a `Demon I want` in the settings and you are also told to `Summon your Voidwalker` while another one is out
    - **In a fight:** `Your demon is on Passive` 3 seconds into it; you can set 1 to 10 seconds
    - **Soul Link:** a line while a demon is out without it, if you have the talent. It goes with the demon, so cast it again for each new one
    - **Demonic Sacrifice:** no demon is missed while its buff is on you. With the talent Demonic Pact you are told when the buff is missing or about to run out
    - **Before the pull:** `You have no Healthstone`, `You are low on Soul Shards (2 left)` with fewer than 3 (you can set 1 to 10), and `Your weapon has no Spellstone or Firestone`. Pick a `Stone I want` and only that one counts
    - **Soulstone:** in dungeons, raids and battlegrounds a line while none of yours is in use. One counts for the 30 minutes after you used it, whoever has it
  - **Rogues:** `You don't have a poison on your main hand` from level 20, and a line before a poison runs out or with fewer than 10 charges left (you can set 1 to 50). Pick a `Main hand poison I want` and an `Off hand poison I want`, and you are also told to `Apply Deadly Poison to your main hand` while another one is on it
  - **Shamans:** `You don't have a weapon imbue on your main hand`, and a line before it runs out. Pick an `Imbue I want` and only that one counts
    - **Water Shield or Lightning Shield:** a line while neither is on you, before it runs out and at its last charge, once you have learned Water Shield. `Also without Water Shield` has it earlier, about Lightning Shield; three hits use that up, so expect a line at almost every pull
    - **Totems:** `You don't have an active Totem` in a fight once none of yours has stood for 5 seconds (you can set 1 to 20). Only in a party or raid, unless you switch `Only in a group` off
  - **Warriors:** `You don't have an active Battle Shout`, and a line before it runs out. Another Warrior's counts
    - **Tanks:** in a fight `You don't have a shield equipped`, and `Switch to Defensive Stance` once you have been out of it for 5 seconds; you can set 1 to 20
    - **Everybody else:** `Switch to Berserker Stance` (or the stance you were in before) once you have been in Defensive Stance without a shield that long
    - You count as a tank with most of your points in Protection. `Fight as a tank` sets it to `Always` or `Never` instead, for example to quest with a two-hander
  - **Druids:** `You don't have an active Mark of the Wild`, and a line before it runs out. Another Druid's counts, Gift of the Wild too. With most of your points in Feral Combat the same for Thorns; `Expect Thorns` sets it to `Always` or `Never` instead
    - **Your form:** a line in a fight once you have been out of it for 8 seconds, so you have time to heal and go back; you can set 3 to 30. For Cat or Bear Form with most of your points in Feral Combat (`Expect Cat or Bear Form` changes that), for Moonkin Form if you have the talent

**To move them,** open Edit Mode (`Esc -> Edit Mode`) and drag the highlighted bars. The text and the reminders move with the bars unless you give them a place of their own.

**To change them,** open the settings: `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spell Timers`, or `/fst options`. There you set the size of the bars, their icon, their colors with the opacity, and a warning color for the last seconds (`Warning color under`), switch each spell and reminder on or off, and set when the Unsealed Wrath text and the reminders show and how they look. A line beside a spell or reminder tells you when your character has not learned its spell yet; you can set it all the same.

**Settings per character:** all your characters share one set of settings until you pick one in `Settings for` at the top of the page and give it its own. The place of the bars is always the same for all. `Import` and `Export` next to it copy the settings to another character, or make a text of them for another account.

## Commands

| Command | What it does |
| --- | --- |
| `/fst` or `/fst help` | Lists the commands |
| `/fst on`, `/fst off` | Switches the AddOn on or off |
| `/fst options` | Opens the settings (not in a fight) |
| `/fst test` | Shows sample bars and reminders |
| `/fst reminders` | Switches the reminders on or off |
| `/fst seals` | Paladins with Unsealed Wrath: what each seal did with the weapon you hold, over your last fights alone. `/fst seals reset` empties the record |
| `/fst debug` | Prints what the AddOn sees, for a bug report |

## Limits

- The AddOn's texts are in English. The names of the seals come from your game, in its language
- In a fight the game hides your buffs from AddOns. A seal that ends early there (dispelled or cancelled) keeps its bar until its time is over, you cast the next seal or the fight ends
- For the same reason the reminders go in a fight by what was up before it, your own casts and your stance bar. A Blessing that another player casts on you in a fight is seen only after it. A buff that you turn off there with `/cancelaura` counts as off at once; of a right-click the game does not tell which buff it was, so `Turn off Righteous Fury` goes and any other buff counts as up until the fight ends
- The lines about your shots need a target that is a living enemy, and one of Wing Clip or a swing of your weapon to know that you are in melee
- In a fight the charges of Inner Fire and Shadowguard are counted by the hits you take, not read from the buff, so they can be off by a few until the fight ends
- The line for Feedback needs a spell that does damage: a fear or a curse is not seen. Each tick of a damage over time spell counts as a hit, the game does not tell them apart. It does not say who hit you either, so the line goes by whether your target, its target or an enemy with a nameplate in a fight has mana
- In a fight a Shaman's shield counts as up for the 10 minutes from your cast, even when hits have used it up. `Also when it is used up in a fight` counts the hits you take instead, which can be off until the fight ends. A critical result of one of your own spells also uses up a charge of Water Shield; that is not counted
- The bar for Weakened Soul follows your cast. One that ends early keeps its bar until its time is over
- In a fight the game does not tell when your Ice Barrier breaks. Its bar and its reminder go by the 60 seconds from your cast there
- Slice and Dice needs your combo points to know how long it lasts. If the game hides them from AddOns in a fight, a cast there has no bar until the fight ends
- Retaliation, Sweeping Strikes, Shield Block and Nature's Grasp can end early, when their attacks or hits are used up. The game hides that in a fight, so their bars show the longest they can last
- In a fight the game may hide your totems. Their bars and the reminder then follow your own casts and Totemic Recall. After a Call of the Elements, Ancestors or Spirits in a fight nobody tells which totems it placed, so they have no bar until the fight ends
- The Warlock's bars follow your casts: a target that resisted Banish, or a demon that breaks free early, keeps its bar until its time is over
- A Soulstone counts as in use as long as its 30 minute cooldown runs, also when it was already used up. One you used while the AddOn was off is known only by that cooldown, as far as the game tells it
- In a fight the game may hide which demon you have out. The reminder then goes by the last one you summoned, and says nothing when it does not know
- In a fight the game may hide your mana. The Unsealed Wrath text then goes by which of your spells you still have the mana for, so its two limits are the costs of the spells closest to your numbers; the tooltips of the two settings say which
- The hawks' bars follow your casts, not the hawks. A hawk that dies early keeps its bar until its time is over

## Coming from Hawk Timer

This AddOn replaces Forever Hawk Timer. Delete the folder `ForeverHawkTimer` from `Interface/AddOns`, or you get two sets of hawk bars. The bars start at their default place and color once, and `/fht` is now `/fst`.

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fst debug`
- An idea, or a spell you miss: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
