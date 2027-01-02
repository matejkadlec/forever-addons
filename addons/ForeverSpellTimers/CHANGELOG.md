# Changelog: Forever Spell Timers

## 2.33.0

- Human Priests: `Cast Feedback` shows for 5 seconds after a spell hits you, while Feedback is ready and you have the mana for it. A hit your Power Word: Shield absorbs counts too. There is no line while none of the enemies around you has mana
- On the Priest tab you can switch it off (`Feedback (Humans)`) or set how long the line stays, 2 to 15 seconds

## 2.32.0

- Priests: no bar for Vampiric Embrace any more. It is a debuff on your target, and the bars are for what is on you or belongs to you

## 2.31.0

- Paladins with Unsealed Wrath: with 3 stacks of Seal of Wisdom or Seal of Light the text now tells you to cast another seal, whose first hit releases them, also while your mana or health is still low. Then it goes on in turns: 3 hits with the damage seal, 3 with Seal of Wisdom or Seal of Light
- The text counts these stacks: `Keep hitting for mana 1/3`, `Keep hitting for health 2/3`
- `Prefer to consume stacks of Wisdom` and `Prefer to consume stacks of Light` on the Paladin tab switch it off, each for its seal
- `/fst seals` names Seal of Wisdom and Seal of Light where it said "another seal"

## 2.30.0

- Holy and Retribution Paladins: `Turn off Righteous Fury` shows only while somebody else in your party or raid tanks: a member with the Tank role, or in a dungeon or raid a Warrior, Druid or Paladin without a role. Alone, or with a Mage, there is no line any more
- `Only in a group` is now `Tell me to turn it off`: `When somebody else tanks` (the new default), `In any group` or `Always`. If you had `Only in a group` on, you now have `In any group`
- The line goes as soon as you turn Righteous Fury off, also in a fight, with a right-click on the buff or with `/cancelaura`

## 2.29.0

- Paladins with Unsealed Wrath: in a fight with less than 35% health the text tells you to "Cast Seal of Light" in place of the next damage seal, then to "Keep hitting for health" until you are back at 55%. A seal you have already cast is finished first, and stacks you have left are released
- The settings are on the Paladin tab: `Prefer Seal of Light at low health` switches it off, and you can change both numbers. You need to have learned Seal of Light (level 30)

## 2.28.9

- Internal: a comment in the settings code the AddOns share

## 2.28.8

- Test bars (`/fst test` and the Test button) also show while a spell runs whose bar you switched off, such as a Mage's Ice Barrier, and casting such a spell no longer ends them

## 2.28.7

First release on CurseForge.

- Countdown bars for timed spells of nine classes: a Paladin's seal, a Hunter's hawks, a Priest's Weakened Soul, a Mage's Ice Barrier, a Warlock's Banish, a Rogue's Slice and Dice, a Shaman's short totems, and the big cooldowns of Warriors and Druids. Each bar can be switched off and has its own color
- Paladins with Unsealed Wrath: a text above the bars names the next step of your seal cycle, such as "Cast Seal of Righteousness" or "Hit to release 3"
- The seal meter measures in your fights which seal does more damage with your weapon, and the text goes by it. `/fst seals` shows the numbers
- Reminders: a line when a buff, pet, demon, poison, weapon imbue, stance or form is missing, wrong or about to run out
- Move everything in Edit Mode. When and how each part shows is in the settings, for all characters or for each one
- Settings: `/fst options`
