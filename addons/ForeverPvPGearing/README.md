# Forever PvP Gearing

For **WoW: Forever**. It picks the next PvP reward to aim for and tells you what is missing for it.

- `/fpg` opens and closes the window ([The window](#the-window)), and so do a key of your choice (`Esc -> Options -> Keybindings -> Jim's Forever AddOns`) and `PvP Gearing` in the menu of the Jim's Forever AddOns minimap button
- One line says what to do for your next reward: "Premier Chainmail Pauldrons: 3,350 Honor and 6 Arathi Basin marks to go, about 4 Arathi Basin games (about 1 h 10 min at your rates)". When only Honor is missing it names the battleground that pays you best, when a rank is missing the Rank Points and weeks to it, and when you can buy it, the vendor and where they stand
- It speaks up when it matters ([Alerts](#alerts)), and shows the way to the vendor: `Show the way` in the window or `/fpg way`
- A small tracker on the screen shows your aim and how far you are while you play ([The tracker](#the-tracker)), and the window's second tab what each battleground gives you ([The Battlegrounds tab](#the-battlegrounds-tab))
- At the PvP vendor your next reward is highlighted in the vendor's window, also with the AddOn Extended Vendor UI
- The tooltip of every PvP item sold for Honor or marks says where to buy it: "Sold by: Captain Dirgehammer", "Champion's Hall, Stormwind", "10 WSG Marks + 7,500 Honor" (WSG: Warsong Gulch, AB: Arathi Basin, AV: Alterac Valley, DI: Darkspear Islands). "(not confirmed)" stands behind a price you have not seen at that vendor yet. With ForeverArtisan its own long "Sold by" line stays away from these items, and only from these. `Show where to buy PvP items on their tooltips` in the settings turns it off
- An item of your plan also says on its tooltip where it stands there: "PvP Gearing: step 3 of your plan, 3,350 Honor and 6 Arathi Basin marks to go", or "your aim". For a later step that is what is left to earn once the steps before it are bought. What you own already says nothing. `Show the place in your plan on tooltips` in the settings, or `/fpg tooltip`, turns it off
- `/fpg plan` prints your next PvP reward, what it costs, the line above and the five purchases after it
- It also knows gear that Honor does not buy: for Tarnished Undermine Reals, from quests and for reputation ([Also worth getting](#also-worth-getting)). `/fpg picks` turns that on or off
- `/fpg enchants <slot>` lists the three best enchants for a slot (`feet`, `hands`, `onehand`, ...) by the same values as your gear, with what they do and where they come from. Armor kits and scopes count too. `/fpg enchants` alone lists the slots. The window shows them with materials and cost ([The enchants](#the-enchants))
- `/fpg pin <item>` makes a reward your aim until you buy it, `/fpg unpin` lets the plan choose again, `/fpg skip <item>` leaves a reward or a pick out (again: brings it back). Write the item's name or a part of it, or Shift+click it into the chat
- `/fpg games` lists your last battlegrounds and what each gave you, `/fpg rates` what each battleground gives you a game and an hour. After each battleground one line in the chat says what it gave and what is left for your next reward
- `/fpg weights` lists what can value your items and chooses it, `/fpg trinket` turns "Buy the PvP trinket first" on or off (both are also in the settings)
- `/fpg prices` lists what every PvP reward of your class costs, in Honor, marks and gold, and who sells it. The prices come with the AddOn and are confirmed at the vendor: open the PvP vendors of your faction once and the list says "confirmed". When a vendor asks another price, that one counts from then on, and the chat tells you once
- It notices when you buy a PvP reward or use a seal, and tells you in the chat
- It remembers for each character the Honor, marks, rank, PvP gear and last 500 battlegrounds you have. Open your bank once so that marks and gear kept there count too
- `/fpg debug` prints your PvP rank and Rank Points, your Honor, your marks of honor (in your bags, and with your bank), the rewards you own, what the game tells about a battleground and which AddOn restrictions the game has in force
- `/fpg on` and `/fpg off` enable and disable the AddOn, `/fpg help` shows the commands
- Settings: `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`, or `/fpg options` ([The settings](#the-settings))

It only reads: it never buys, queues or uses an item for you.

## The window

- **At the top** are your Honor against its cap, your rank with the Rank Points in it, and your marks. They turn orange when they are nearly full (Honor from 90% of its cap, marks from 28 of 30)
- **Your aim** is the reward to get next, with the line that says what to do for it. **Next** are the purchases after it in their order, each with its rank and price. **Also worth getting** is what Honor does not buy. **Done** is what you own already, **Left out** what you skipped
- Point at an item for its tooltip and why it stands there. **Click** it to see it on the right: what it adds to your gear, the set bonus it completes, what you have of its price and rank, and who sells it
- **Right-click** an item: `Pin as my next aim`, `Skip this item`, and `Remove pin` or `Remove skip` to take it back. **Shift+click** puts its link in the chat, **Ctrl+click** shows it in the Dressing Room
- `Show the way` sets a TomTom waypoint when you have [TomTom](https://www.curseforge.com/wow/addons/tomtom), else a pin on the game's map, else it writes the place in the chat. It never replaces or removes a pin or waypoint of yours, and takes its own away when you open that vendor
- The gear at the top opens the settings. Drag the window where you want it, Escape closes it

## The Battlegrounds tab

The second tab at the bottom of the window, made of the battlegrounds the AddOn has recorded for this character (the last 500).

- **What to queue for.** While your aim lacks marks, the battleground that gives them: "Queue Arathi Basin: you need 6 of its marks (about 4 games)". Else the one that pays you the most Honor an hour, the queue counted: "Warsong Gulch pays you best: 1,530 Honor an hour over your last 9 games". "An estimate" stands where you have not played that battleground three times yet. When you have reached this week's cap of Rank Points it says that more games give Honor and marks only
- **Your Rank Points this week** against what the week's cap leaves room for, and when the next rank comes at your pace: the next one your plan waits for, else the one after yours. In your first week with the AddOn it says "or more", since it did not see how the week began
- **The table** has a row for each battleground and one for all of them, for **This week** (the PvP week, from one weekly reset to the next), the **Last 7 days** or **All time**
  - A `?` stands where fewer than 3 games tell the number
  - `Length` is the time from entering to leaving. `Honor`, `Rank Pts` and `Marks` are what one game gives on average, games you left early included
  - `Honor/h` is Honor an hour. `With queue time` counts your waiting too, where the game told it; without it only the time inside counts
  - Games that ended at the Honor cap are left out of both Honor numbers, those that ended at the week's cap of Rank Points or with full marks out of those: they would make a battleground look worse than it is. `Leave games at the Honor cap out of the averages` in the settings, when off, counts the first kind
  - Point at a row for its draws, the games you left early and how many games the Honor comes from
- **Your last 20 games:** when, where, the result, the length, the wait in the queue, what it gave, and your killing blows (KB), honorable kills (HK), deaths, damage and healing. The last five are empty where the game did not tell them
- Click a column's name to sort by it, again for the other way round
- `Reset statistics` deletes the recorded battlegrounds of this character after you confirm it. The plan's times start again too, since they come from the same games. Your other characters keep theirs

## The enchants

Select an item in the plan and **Enchants for this slot**, below its details, lists the three best enchants for you: what each does, its materials, what they cost, and who can make it.

The **Enchants tab** has a row for each piece you wear that takes an enchant: the enchant it has now ("no enchant" in orange), the best one and its cost, or "done" when it has the best one. Click a row for that slot's three best.

- **The cost** is the sum of the materials at the prices of the [Auctionator](https://www.curseforge.com/wow/addons/auctionator) AddOn: what a vendor sells without limit at the vendor's price, the rest at the Auction House's. "At least" means that a material has no price yet, and names it. Without Auctionator it says "price unknown"
- **Who can make it:** open the profession window once on each character who crafts. From then on it says "Elfiehu can make it", else what the recipe needs, for example "needs Enchanting 280, from a formula". Only your characters of the same realm and faction count, and a search or filter in the profession window hides recipes from the AddOn too. A profession you give up is not forgotten
- **"Enchant after the seal"** stands beside a blue piece whose seal is in your plan: it is not known yet whether the seal keeps the enchant
- Point at a material for its tooltip. **Shift+click** an enchant puts its materials into the open chat box
- In the settings: `Show enchant advice` (`/fpg enchants advice`), and `Only enchants my characters can make` (`/fpg enchants mine`, off at first), which also counts for `/fpg enchants <slot>`

## The tracker

A small frame with your aim, a bar for its Honor and one for each kind of mark it needs, and what to do in a few words: "about 4 Arathi Basin games", "needs Rank 9", "you can buy it now".

- It is **green** when you can buy your aim, **orange** when your Honor is nearly full (90% of its cap, yours to change in the settings)
- **Drag** it where you want it. **Click** it for the window. **Right-click** it for `Show the way to the vendor`, `Lock` and `Hide the tracker`
- In the settings, or with `/fpg tracker` (shows or hides it), `/fpg tracker lock`, `/fpg tracker combat` (hides it in a fight, off at first), `/fpg tracker scale 120` (50 to 200) and `/fpg tracker opacity 80` (20 to 100)
- It is not there when there is nothing to aim for, or while the game does not tell your PvP rank

## Also worth getting

Some of the best gear is not sold for Honor. The list shows what would improve yours, what it adds and what is left for it:

- **Tarnished Undermine Reals:** "43 Tarnished Undermine Real to go: 1 per boss in level 55+ dungeons, once a day per boss; Pix Xizzix, Booty Bay", with `Show the way`. It names one purchase at a time, since you cannot hold enough Reals for many
- **Quests:** "quest Falrin's Vendetta in Dire Maul: 25 Ogre Warbeads, you have 11"
- **Reputation:** "Honored with the Stormpike Guard, 2,150 reputation to go"

When one of them is better than everything Honor buys for its slot, that reward leaves the plan, and **Left out** says why: "Howler's Furs is better: 43 Reals to go". You do not want to farm it? Right-click it and choose `I will not get this`: the Honor reward comes back. `I may get this` takes that back.

The list for hunters is the most complete. Other classes have the items for Reals and the reputation rewards of the battlegrounds. Drops from dungeons and raids are not in it. `Include picks not bought with Honor` in the settings, or `/fpg picks`, turns it off.

## Alerts

Each can be turned off in the settings or with `/fpg alerts <name>`; `/fpg alerts` lists them.

| Name | When |
| --- | --- |
| `aim` | Your aim can be bought: one chat line with the vendor, a text on the screen (`text`) and a sound (`sound`), once for each aim |
| `game` | After each battleground: what it gave and what is left for your aim |
| `honor` | Your Honor reaches 90% of its cap (50 to 100% in the settings): what to buy now, or that nothing can be bought yet. Also when your Tarnished Undermine Reals reach the same share of theirs and something is worth buying for them |
| `marks` | You have 28 or more of a mark (10 to 30 in the settings; you can carry 30), those in the bank included |
| `rank` | You reached this week's cap of Rank Points |
| `vendor` | The highlight of your aim in the vendor's window |

In a battleground and in a fight there is only the chat line; the text and the sound come afterwards. The settings let you pick the sound and `Test` it with the text.

## The settings

`/fpg options`, the gear in the window, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`. Point at a setting for what it does and its default.

- **General:** the AddOn's switch, and the window's key
- **Plan:** the PvP trinket first, epic pieces as aims (off: the plan stops at the blue ones), the picks not bought with Honor, whether the bank counts, what values your items, and the items you pinned or skipped, to take back one by one or all at once
- **Alerts:** each alert, its sound, and from when Honor and marks count as nearly full
- **Tracker:** the small frame, and the lines on item tooltips
- **Battlegrounds:** whether they are recorded, what the averages count, and `Reset statistics`
- **Enchants:** the advice, and only what your characters can make

`Settings for` at the top gives a character its own settings; `Import` and `Export` copy them to another character, account or player; `Defaults` asks first and can be undone. What values your items, the pinned and skipped items and the statistics always belong to the character you play: neither `Defaults` nor an import touches them.

## How the plan chooses

1. **What a reward is worth.** With the [Pawn](https://www.curseforge.com/wow/addons/pawn) AddOn it is Pawn's value by one of your scales: one with "PvP" in its name if you have one, else your first. Without Pawn it is the item's stats by built-in weights for your class. Only those for hunters come from a player's own weights, the others are estimates, and the plan says so
2. **What it adds.** Its worth less that of the item you wear in that slot. A set bonus it completes counts too, and one you lose by replacing a piece is taken off. An epic piece is the blue one and its seal
3. **What it takes.** The hours of battlegrounds until you can pay it, from what your own games gave you, or until your rank allows it, whichever is longer. Queues count
4. **The aim** is what adds the most for its time. Up to three pieces of a set are also weighed together, because two pieces and their bonus can beat each one alone, and so is a blue piece with its seal
5. **The PvP trinket comes first**, because no stats show what it is worth. With that setting off the plan leaves the trinket out, unless you pin it
6. **While the aim waits for a rank**, something else goes first if it is worth more than the delay it causes. When your Honor is nearly full and would be lost, the best thing you can buy now goes first

Until you have played three battlegrounds to their end with the AddOn the times are not known, and the order goes by what a reward adds for its Honor. A battleground you have not played three times yet counts with the average of your games and an estimate of its marks.

Not counted: gear in your bags other than PvP rewards and what "Also worth getting" knows, the set bonuses of other gear you wear, and limits such as the most hit that is useful.

Bugs and ideas: [GitHub issues](https://github.com/matejkadlec/forever-addons/issues). All Rights Reserved, see `LICENSE`.
