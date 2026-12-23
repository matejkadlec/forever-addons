# CurseForge page: Forever PvP Gearing

For the maintainer: what to enter when you create the project ([`docs/releasing.md`](../../docs/releasing.md#adding-an-addon-to-curseforge)). This file is not in the release zip (`## X-Release-Exclude:`).

- **Name:** Forever PvP Gearing
- **Summary:** Picks your next PvP reward in WoW: Forever and tells you what is missing for it: Honor, marks, rank, and how many battlegrounds that takes.
- **License:** All Rights Reserved
- **Relations:** nothing to enter. Pawn, TomTom and Auctionator are named in the `.toc` (`## X-Curse-Optional-Dependencies:`) and go with each upload
- **Source and issues:** https://github.com/matejkadlec/forever-addons and https://github.com/matejkadlec/forever-addons/issues

## Description

Paste everything between the two lines as Markdown.

---

**Forever PvP Gearing** picks the next PvP reward worth buying for your character in **WoW: Forever** and tells you what is missing for it: the Honor, the marks, the rank, and about how many battlegrounds that takes. It weighs what each reward of your class adds to the gear you wear against the time it costs you, and plans the purchases after it too.

It only reads the game: it never buys, queues or uses an item for you.

### What you get

- **One line that says what to do:** "Premier Chainmail Pauldrons: 3,350 Honor and 6 Arathi Basin marks to go, about 4 Arathi Basin games (about 1 h 10 min at your rates)"
- **A plan** of your next purchases, with set bonuses, ranks and the Honor cap counted. Pin a reward as your aim, or skip one you do not want
- **What to queue for,** and what each battleground gives you: win rate, Honor an hour, Rank Points and marks, from the games you played
- **Gear that Honor does not buy:** for Tarnished Undermine Reals, from quests and for reputation, when it beats the Honor reward of its slot
- **The weekly Field of Honor quest** that is open to you, and the marks your plan does not need, with who takes them
- **The three best enchants** for each slot, with their materials and cost, and which of your characters can make them
- **All your characters** on one tab: the Honor, marks and rank of each as last seen, what is nearly full, and its next reward. Click one to see its plan
- **A small tracker** on the screen with your Honor and marks for the next reward
- **Alerts** when you can buy it, after each battleground, and when your Honor, your marks or the week's Rank Points are nearly full or at their cap. Each has its own switch
- **The way to the vendor,** your next reward highlighted in the vendor's window, and "Sold by" with the place and price on the tooltip of every PvP item

It works for every class, Alliance and Horde.

### First steps

1. Type `/fpg` to open the window
2. Visit your PvP quartermasters once (Champion's Hall in Stormwind, Hall of Legends in Orgrimmar) and open their windows, so that their prices are confirmed
3. Open your bank once, so that marks you keep there count
4. Play three battlegrounds to the end. From then on it can tell you how long each reward takes

### Optional AddOns

It needs none of them.

- [Pawn](https://www.curseforge.com/wow/addons/pawn): your items are judged by your own scale. Recommended for every class but hunters, whose built-in weights are the only ones that come from a player
- [TomTom](https://www.curseforge.com/wow/addons/tomtom): the way to the vendor as a waypoint, else it is a pin on the map
- [Auctionator](https://www.curseforge.com/wow/addons/auctionator): what an enchant's materials cost

### Good to know

- The prices that come with the AddOn were seen in the game at the Alliance's quartermasters on a hunter. For other classes and the Horde they come from other players, and so do the places of the Horde's quartermasters. A price you see at your vendor always wins
- Without Pawn the values of your items are simple built-in weights, an estimate for every class but hunters
- The AddOn's texts are in English

### Commands and settings

`/fpg` opens the window, `/fpg options` the settings, `/fpg help` lists all commands. The `README.md` in the download explains everything in detail.

### Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), [idea](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml).

---

## Screenshots worth taking

Hide names first with `/ftw anon` (ForeverTweaks).

1. **The window with a plan:** `/fpg`, your aim with its line, a few purchases under Next, and a reward selected so that the right side shows what it adds and its enchants. The best one for the project's first picture
2. **The Battlegrounds tab:** after a week with a few games in each battleground, so that the table has numbers and no `?`
3. **The Characters tab:** with a few characters of different classes, one of them with something orange
4. **The Enchants tab:** with Auctionator, so that the costs show, and a row selected
5. **The tracker:** in the game world with a bar partly full, or green when you can buy your aim
6. **The alert:** the text on the screen, `Test` in the settings' Alerts tab
7. **At the vendor:** the highlighted reward in the vendor's window, with the "Sold by" lines on its tooltip
