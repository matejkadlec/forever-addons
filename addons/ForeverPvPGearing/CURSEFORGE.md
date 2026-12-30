# CurseForge page: Forever PvP Gearing

For the maintainer: the texts of the project's page ([`docs/releasing.md`](../../docs/releasing.md#adding-an-addon-to-curseforge)). A change here reaches the page only when you paste it there. This file is not in the release zip (`## X-Release-Exclude:`).

- **Project:** Forever PvP Gearing, ID 1903902
- **Summary:** Picks your next PvP reward in WoW: Forever and tells you what is missing for it: Honor, marks, rank, and how many battlegrounds that takes.
- **Categories:** main PvP; additional Battleground, HUDs, Tooltip
- **License:** All Rights Reserved
- **Relations:** nothing to enter. Pawn, TomTom and Auctionator are named in the `.toc` (`## X-Curse-Optional-Dependencies:`) and go with each upload
- **Source and issues:** https://github.com/matejkadlec/forever-addons and https://github.com/matejkadlec/forever-addons/issues

## Description

Everything inside the block, pasted as Markdown:

```markdown
**Forever PvP Gearing picks the next PvP reward worth buying for your character and tells you what is missing for it:** the Honor, the marks, the rank, and about how many battlegrounds that takes. It weighs what each reward adds to the gear you wear against the time it costs you, and plans the purchases after it too.

It only reads the game: it never buys, queues or uses an item for you.

## Features

* **One line that says what to do:** "Premier Chainmail Pauldrons: 3,350 Honor and 6 Arathi Basin marks to go, about 4 Arathi Basin games"
* **A plan** of your next purchases, with set bonuses, ranks and the Honor cap counted. Pin a reward as your aim, or skip one
* **What to queue for,** and what each battleground gives you: win rate, Honor an hour, Rank Points and marks, from your own games. This week's Call to Arms battleground is named too
* **Gear that Honor does not buy:** for Tarnished Undermine Reals, from quests and for reputation
* **Every PvP quest on one tab:** Field of Honor, marks for Honor and the battlegrounds' own quests, with what to do, where, what they pay and how far you are
* **Your fastest way to Honor:** one battleground again and again or all four, with their marks handed in, by your own games. And which marks to hand in now, for how much Honor and where
* **The three best enchants** for each slot, with materials, cost and which of your characters can make them
* **All your characters** on one tab with their Honor, marks, rank and next reward
* **A small tracker** on the screen, and alerts when you can buy your reward or your Honor or marks are nearly full
* **The way to the vendor,** your next reward highlighted there, and "Sold by" on the tooltip of every PvP item

It works for every class, Alliance and Horde.

## First steps

1. Type `/fpg` to open the window
2. Open your bank once, so marks you keep there count
3. Play battlegrounds to the end. From the first one on it learns how long each reward takes you; until then it goes by an average game

## Optional AddOns

* **Pawn:** your items are judged by your own scale. Recommended for every class but Hunters
* **TomTom:** the way to the vendor as a waypoint instead of a pin on the map
* **Auctionator:** what an enchant's materials cost

## Good to know

* The rewards in the plan are for level 55 to 60
* Without Pawn the values of your items are built-in estimates; only the Hunter's come from a player
* A price you see at your vendor always wins over the one that comes with the AddOn
* The AddOn's texts are in English

## Commands

* `/fpg`: open the window
* `/fpg options`: open the settings
* `/fpg help`: list all commands

Bugs and ideas: https://github.com/matejkadlec/forever-addons/issues
```

## Screenshots worth taking

Hide names first with `/fas` (Forever Anonymous Screenshots).

1. **The window with a plan:** `/fpg`, your aim with its line, a few purchases under Next, and a reward selected so that the right side shows what it adds and its enchants. The best one for the project's first picture
2. **The Battlegrounds tab:** after a week with a few games in each battleground, so that the table has numbers and no `?`
3. **The Quests tab:** with a quest in the quest log, so that a row shows its progress
4. **The Characters tab:** with a few characters of different classes, one of them with something orange
5. **The Enchants tab:** with Auctionator, so that the costs show, and a row selected
6. **The tracker:** in the game world with a bar partly full, or green when you can buy your aim
7. **The alert:** the text on the screen, `Test` in the settings' Alerts tab
8. **At the vendor:** the highlighted reward in the vendor's window, with the "Sold by" lines on its tooltip
