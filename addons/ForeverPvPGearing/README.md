# Forever PvP Gearing

For **WoW: Forever**. It picks the next PvP reward worth buying for your character and tells you what is missing for it: the Honor, the marks, the rank, and about how many battlegrounds that takes. It weighs what each reward of your class adds to the gear you wear against the time it costs you, and plans the purchases after it too. It only reads the game: it never buys, queues or uses an item for you.

## First steps

1. **Type `/fpg`.** The window opens with your next reward at the top and one line that says what to do for it. The prices come with the AddOn
2. **Open your bank once,** so that marks and PvP gear you keep there count too
3. **Play battlegrounds to the end.** Each one tells the plan what a game gives you and how long it takes, from the first one on. Until then it counts with an average game, the same in every battleground, and says that its times are an estimate
4. **Not a hunter? Install [Pawn](https://www.curseforge.com/wow/addons/pawn)** if you can: with it your items are judged by your own scale. The AddOn's own values are only estimates for the other classes ([Limits](#limits))

## What to do next

One line says it for your aim, in the window and with `/fpg plan`:

| What is missing | What it says, for example |
| --- | --- |
| Marks | "Premier Chainmail Pauldrons: 3,350 Honor and 6 Arathi Basin marks to go, about 4 Arathi Basin games (about 1 h 10 min at your rates)" |
| Only Honor | "Insignia of the Alliance: 2,100 Honor to go: Warsong Gulch pays you best (about 1,585 an hour with its marks handed in), about 1 h 20 min". While you have played only one battleground: "about 1,050 Honor an hour in Arathi Basin, the only one I know yet" |
| Gold | "Insignia of the Alliance: 50s to go", when that is all you lack for a reward that costs gold too |
| A rank | "Premier Emboldened Feet Seal for your Premier Chainmail Boots needs Rank 9. You are Rank 7 with 2,850 Rank Points to go; this week's cap allows Rank 8: about 2 weeks" |
| Nothing | That you can buy it now, from whom and where they stand |

`Show the way` in the window, or `/fpg way`, leads you to the vendor. At the vendor your next reward is highlighted.

## The window

`/fpg` opens and closes it, and so do a key of your choice (`Esc -> Options -> Keybindings -> Jim's Forever AddOns`) and `PvP Gearing` in the menu of the Jim's Forever AddOns minimap button. It has five tabs: the plan, the [battlegrounds](#the-battlegrounds-tab), the [quests](#the-quests-tab), your [characters](#the-characters-tab) and the [enchants](#the-enchants).

- **At the top** are your Honor against its cap, your rank with the Rank Points in it, and your marks. They turn orange when they are nearly full (Honor from 90% of its cap, marks from 28 of 30)
- **Also to do**, below your aim, names the open Field of Honor week, and marks that are nearly full but better kept
- **Your aim** is the reward to get next. When it is more than one piece, the heading says why, "Your aim (both for the set bonus)": each row has the price of its own piece, and you can buy them one at a time. **Next** are the purchases after it in their order, each with its rank and price. **Also worth getting** is what Honor does not buy. **Done** is what you own already, **Left out** what you skipped
- **Below your aim** stands how you get its Honor fastest, "Fastest Honor for you: Warsong Gulch, and hand in every 3 marks (about 1,585 an hour)", and which [marks to hand in](#marks-for-honor) now. Point at the first line to compare your ways to Honor
- Point at an item for its tooltip and why it stands there. **Click** it to see it on the right: what it adds to your gear, the set bonus it completes, what you have of its price and rank (for pieces that belong together: of all of them), who sells it, and the best enchants for its slot
- **Right-click** an item: `Pin as my next aim`, `Skip this item`, and `Remove pin` or `Remove skip` to take it back. **Shift+click** puts its link in the chat, **Ctrl+click** shows it in the Dressing Room
- `Show the way` sets a TomTom waypoint when you have TomTom, else a pin on the game's map, else it writes the place in the chat. It never replaces or removes a pin or waypoint of yours, and takes its own away when you open that vendor or talk to that quest giver
- The gear at the top opens the settings. Drag the window where you want it, Escape closes it

## How the plan chooses

1. **What a reward is worth.** With Pawn it is Pawn's value by one of your scales: one with "PvP" in its name if you have one, else your first. Without Pawn it is the item's stats by built-in weights for your class. `/fpg weights` or the settings let you choose
2. **What it adds.** Its worth less that of the item you wear in that slot. A set bonus it completes counts too, and one you lose by replacing a piece is taken off. An epic piece is the blue one and its seal
3. **What it takes.** The hours of battlegrounds until you can pay it, or until your rank allows it, whichever is longer. Only what you still miss counts: the Honor and marks you have already make a reward come sooner. What a game pays comes from your own games in that battleground, queues counted, and its [marks handed in](#marks-for-honor) count as Honor when your plan does not need them. Until there are three of them, your average of all battlegrounds fills them up to three, so one lucky game moves the plan but does not decide it alone. Before your first game it is an average game, the same in every battleground
4. **The aim** is what adds the most for its time. Up to three pieces of a set are also weighed together, because two pieces and their bonus can beat each one alone, and so is a blue piece with its seal. While that seal waits for its rank, the blue piece is bought first and your aim is the epic one: the window, the tracker and the alerts tell you what to do for the blue piece until you have it. A weapon and a shield, an off-hand item or a second weapon are weighed together too when both add more than each by itself, as they do against a two-hander. Pieces that cost more Honor together than you can hold are never one aim
5. **The PvP trinket comes first,** because no stats show what it is worth. With that setting off the plan leaves the trinket out, unless you pin it. A reward you pinned goes before it, but while that one waits for its rank the trinket comes first when it does not delay it
6. **While the aim waits for a rank,** something else goes first if it is worth more than the delay it causes. When your Honor is nearly full and would be lost, the best thing you can buy now goes first. For a reward you pinned that is only what takes none of the Honor and marks it needs, also while you still lack some of its marks; the same goes for an aim whose rank is out of sight at your pace

You have the last word: pin a reward and it stays your aim until you buy it, skip one and the plan leaves it out. Both are kept for each character.

## The Battlegrounds tab

The second tab of the window, made of the battlegrounds the AddOn has recorded for this character (the last 500).

- **What to queue for.** While your aim lacks marks, the battleground that gives them: "Queue Arathi Basin: you need 6 of its marks (about 4 games)". Else your fastest way to Honor, the queue and the marks counted, as on the plan: "Fastest Honor for you: Warsong Gulch, and hand in every 3 marks (about 1,585 an hour)". That can also be all four battlegrounds for 3 marks of each. When your aim still waits for a rank, it names the best of those that give Rank Points: Alterac Valley gives none, won or lost. Until you have played a second battleground it says "The only battleground I know yet: Arathi Basin", since it cannot compare. "An estimate" stands where you have not played that battleground to its end three times yet. When you have reached this week's cap of Rank Points it says that more games give Honor and marks only. A battleground that your open [Field of Honor week](#the-quests-tab) asks for is named too: "... and it counts for Field of Honor week 4"
- **Marks for Honor.** While your aim still lacks Honor and you hold marks to hand in, up to two lines below say which: "Now: hand in 6 Arathi Basin marks for 200 Honor at Alliance Brigadier General (Stormwind)" ([more](#marks-for-honor))
- **Call to Arms.** One battleground a week gives more Honor and Rank Points, and no quest is needed for it. The same line names it: "... and it is this week's Call to Arms", or "This week's Call to Arms: Darkspear Islands (more Honor and Rank Points)" when it is another one. Its row in the table has a mark whose tooltip tells until when. It does not change what is advised, and no number is promised, since Blizzard has not published how much more it is. It comes from the game's calendar; when that names none, nothing is shown
- **Your Rank Points this week** against what the week's cap leaves room for, and when the next rank comes at your pace: the next one your plan waits for, else the one after yours. In your first week with the AddOn, and in the first one after weeks without it, it says "or more", since it did not see how the week began
- **The table** has a row for each battleground and one for all of them, for **This week** (the PvP week, from one weekly reset to the next), the **Last 7 days** or **All time**
  - The numbers show from your first game on. Those that fewer than 3 games tell are grey, since the next game can still change them a lot; the row's tooltip says so too
  - `-` stands for a battleground you have not played, `?` where none of your games tells the number, mostly because every one ended at a cap (Honor, the week's Rank Points or full marks). The row's tooltip then names the cap
  - `Length` is the time from entering to leaving. `Honor`, `Rank Pts` and `Marks` are what one game gives on average, games you left early included
  - `Honor/h` is Honor an hour. `With queue time` counts your waiting too; without it only the time inside counts. A battleground whose queue was never read counts with the average wait of your other battlegrounds: its number is marked, "~750", and the row's tooltip says so. Where no queue was read at all, the numbers have none, and the tooltip of `With queue time` tells you
  - Games that ended at the Honor cap are left out of both Honor numbers, those that ended at the week's cap of Rank Points or with full marks out of those: they would make a battleground look worse than it is. `Leave games at the Honor cap out of the averages` in the settings, when off, counts the first kind
  - Point at a row for its draws, the games you left early and how many games the Honor comes from
- **Your last 20 games:** when, where, the result, the length, the wait in the queue, what it gave, and your killing blows (KB), honorable kills (HK), deaths, damage and healing. The last five are empty where the game did not tell them
  - The `#` after damage and after healing is your place in your own team, 1 for the most; players with the same number share the better place. Point at it to see of how many. It is empty when you dealt or healed nothing, in games you left early, and in games recorded before version 1.5.0
- Click a column's name to sort by it, again for the other way round
- `Reset statistics` deletes the recorded battlegrounds of this character after you confirm it. The plan's times start again too, since they come from the same games. Your other characters keep theirs

`/fpg games` and `/fpg rates` print the same games and rates in the chat.

## The Quests tab

The third tab of the window has every PvP quest your character can take, for its faction and level. Each one says without a click what to do, who has it and where, what it pays and how it stands: to take, in your quest log (with how far you are), to hand in, or from when on you can take it.

- **Field of Honor** are the ten weekly quests for level 60 of Wizzik Dustfizz in Gadgetzan. Each needs the one before it and opens with its week of the season; one you missed can still be done. Those you have done are one line, a click opens it. What week 10 asks for is not known yet. Take the quest before you play for it: only what you do after that counts
- **Marks for Honor** are the quests that take 3 marks of a battleground, or 3 of each, with how often your marks are enough
- **The battlegrounds' own quests** of Alterac Valley, Arathi Basin and Darkspear Islands. One that follows another shows up when that one is done ("may need the level 50 quest" when you did that one at a lower level: whether it counts is not known), and one that needs a standing says which
- **Done** at the bottom holds what you have finished. Click it to open it
- **Click a quest** for the way to who has it. Shift+click links it in the chat
- **What it pays** comes with the AddOn; "not known yet" stands where I found no source. When you hand in a quest that pays Honor, what it really gave counts from then on, and for a week of Field of Honor the chat tells you: "Field of Honor week 4 handed in: +300 Honor Points, +750 Rank Points"
- **The plan and what to queue for** count the open week in: the plan names it under **Also to do**, and the Battlegrounds tab says so when a battleground serves it

## The Characters tab

The fourth tab of the window lists every character of your account that you have logged in on with this AddOn, the one you play first.

- **Each row** shows the character's Honor against its cap, its marks of each battleground (the bank counted as in the settings), its rank with the Rank Points in it, the next reward its plan would get and what is missing for that, and when it was last seen. The numbers are those of its last login
- **Orange** is what was nearly full then: Honor from 90% of its cap, marks from 28 of 30. Point at the row to read it
- **Click a row** to see that character's whole plan on the first tab. A bar at the top says whose plan it is, and `Back to my plan` returns to yours, as closing the window does. It is for looking only: pin and skip items on the character itself
- **The values of its items** come from the weights you chose for that character, else from its class's built-in ones. Pawn tells its scales only for the character you play, so a character that uses Pawn may see another plan when you log in on it: the row names the built-in weights when that can be
- **Right-click a row** for `Forget this character`. After you confirm it, everything saved of that character is deleted, its recorded battlegrounds and known recipes too; only settings of its own stay (`Settings for` removes those). It comes back with the next login on it. The character you play cannot be forgotten
- **A renamed character** keeps everything saved of it: it moves to the new name at the next login. A character made again under the name of a deleted one starts empty
- A character on which the AddOn was always off is not listed
- `Log in to refresh` stands where what is saved is not enough for a plan, or comes from an older version of the AddOn
- The game tells AddOns the server only as a number, so that is what stands below the name

## Marks for Honor

Marks can be handed in for Honor, 3 at a time, to the Alliance Brigadier General in Stormwind or the Horde Warbringer in Orgrimmar. From level 51 on, 3 marks of each battleground together pay the most.

- **It is a part of the plan.** What a battleground pays you is its Honor and what its marks bring. The plan compares every battleground played again and again with all four played for 3 marks of each, by your own games, and goes by the fastest. Point at "Fastest Honor for you" to see them side by side
- **Where you see what to hand in:** below your aim and in `/fpg plan`, on the Battlegrounds tab while your aim lacks Honor, and in the chat when a mark is nearly full. All of them say the same. Click a line for the way
- **What is offered:** never the marks your aim needs, and not more than your Honor has room for. Marks for a later purchase are offered when your games until then bring them back anyway, so handing them in never makes a purchase of your plan come later
- **At 27 marks and more** the next game's can be lost, since you can carry 30. When a later purchase needs them, it tells you to hand in 3 before your next game there
- **Handing in marks brings no Rank Points.** When your aim waits for its rank, it says so
- **Your Legacy perk For Great Honor** counts: with it a turn-in pays up to 10% more
- **Point at a line** for the quest's name, how many turn-ins it takes, what they pay (the first one of a kind gives more reputation than those after it) and about how much time in battlegrounds it saves you

## Also worth getting

Some of the best gear is not sold for Honor. A green line below your aim names it, "Also worth getting: Don Julio's Band and 3 more": point at it for all of them, click it to go to them in the list. There they stand by where they come from, the best first, each with what it adds and what is left for it:

- **Reputation:** "Finger, Exalted with the Stormpike Guard: 31,560 reputation to go", and below it who sells it and for how much: "Thanthaldis Snowgleam, Alterac Mountains, about 68g". Select it for `Show the way`, for about how many battlegrounds that takes at the reputation your own games give you (from your third game there on), and for what else gives some

- **Tarnished Undermine Reals:** "43 Tarnished Undermine Real to go: 1 per boss in level 55+ dungeons, once a day per boss; Pix Xizzix, Booty Bay", with `Show the way`. It names one purchase at a time, since you cannot hold enough Reals for many
- **Quests:** "quest Falrin's Vendetta in Dire Maul: 25 Ogre Warbeads, you have 11"

Select a ring or trinket to see it against both of those you wear: "+11.0 against your Blackstone Ring, +2.6 against your Cutthroat's Signet". A quiver or bandolier has no number, since stat weights cannot tell what attack speed is worth: it is listed for hunters whose weapon it fits, for you to compare.

**Other gear not bought with Honor**, the grey line at the end, opens the rest with the reason it is not in your plan: "4.1 less than your Signet Ring".

When one of them is better than everything Honor buys for its slot, that reward leaves the plan, and **Left out** says why: "Howler's Furs is better: 43 Reals to go". You do not want to farm it? Right-click it and choose `I will not get this`: the Honor reward comes back. `I may get this` takes that back.

An item that would make your gear worse now, because wearing it breaks a set bonus you have, stands there too and takes nothing out of the plan.

`Include picks not bought with Honor` in the settings, or `/fpg picks`, turns it off.

## The enchants

Select an item in the plan and **Enchants for this slot**, below its details, lists the three best enchants for you, by the same values as your gear: what each does, its materials, what they cost, and who can make it. Armor kits and scopes count too.

The **Enchants tab** has a row for each piece you wear that takes an enchant: the enchant it has now ("no enchant" in orange), the best one and its cost, or "done" when it has the best one. Click a row for that slot's three best. `/fpg enchants feet` prints those of a slot in the chat.

- **The cost** is the sum of the materials at the prices of the [Auctionator](https://www.curseforge.com/wow/addons/auctionator) AddOn: what a vendor sells without limit at the vendor's price, the rest at the Auction House's. "At least" means that a material has no price yet, and names it. Without Auctionator it says "price unknown"
- **Who can make it:** open the profession window once on each character who crafts. From then on their name stands beside what they can make, else what the recipe needs, for example "needs Enchanting 280, from a formula". Only your characters of the same realm and faction count, and a search or filter in the profession window hides recipes from the AddOn too. A profession you give up is not forgotten
- **Raids that are not open yet:** enchants from them are left out, since nobody can have them. Where only those would help you, as on the shoulders now, it says "nothing better can be had yet"
- **"Enchant after the seal"** stands beside a blue piece whose seal is in your plan: it is not known yet whether the seal keeps the enchant
- Point at a material for its tooltip. **Shift+click** an enchant puts its materials into the open chat box
- In the settings: `Show enchant advice` (`/fpg enchants advice`), and `Only enchants my characters can make` (`/fpg enchants mine`, off at first), which also counts for `/fpg enchants <slot>`

## The tracker

A small frame on the screen with your aim, a bar for its Honor and one for each kind of mark it needs, and what to do in a few words: "about 4 Arathi Basin games", "needs Rank 9", "you can buy it now".

- It is **green** when you can buy your aim, **orange** when your Honor is nearly full (90% of its cap, yours to change in the settings)
- **Drag** it where you want it. **Click** it for the window. **Right-click** it for `Show the way to the vendor`, `Lock` and `Hide the tracker`
- It can hide in a fight (off at first), and its size and opacity are yours to set
- It is not there when there is nothing to aim for, or while the game does not tell your PvP rank

## Alerts

Each can be turned off in the settings or with `/fpg alerts <name>`; `/fpg alerts` lists them.

| Name | When |
| --- | --- |
| `aim` | Your aim can be bought, or you hold the seal for it: one chat line with the vendor (none for a seal you hold), a text on the screen (`text`) and a sound (`sound`), once for each aim |
| `game` | After each battleground: what it gave and what is left for your aim, such as "Lost Arathi Basin: +189 Honor Points, +1 Arathi Basin Mark, +25 Rank Points: 843 Honor Points and 10 Arathi Basin Marks to go for" and the item. "Won" is green and "Lost" red |
| `honor` | Your Honor reaches 90% of its cap (50 to 100% in the settings): what to buy now, or that nothing can be bought yet. Also when your Tarnished Undermine Reals reach the same share of theirs and something is worth buying for them |
| `marks` | You have 28 or more of a mark (10 to 30 in the settings; you can carry 30), those in the bank included: how many you can hand in for how much Honor, or why not |
| `rank` | You reached this week's cap of Rank Points |
| `weekly` | At login while a [Field of Honor](#the-quests-tab) week is open to you: where to take it, what is left of it, or who takes it once it is finished |
| `vendor` | The highlight of your aim in the vendor's window |

In the chat, light blue is what is still missing or to do.

In a battleground and in a fight there is only the chat line; the text and the sound come afterwards. The settings let you pick the sound and `Test` it with the text.

It also says in the chat when you bought a PvP reward or used a seal.

## On item tooltips

- **Where to buy it,** on every PvP item sold for Honor or marks: "Sold by: Captain Dirgehammer", "Champion's Hall, Stormwind", "10 WSG Marks + 7,500 Honor" (WSG: Warsong Gulch, AB: Arathi Basin, AV: Alterac Valley, DI: Darkspear Islands). With ForeverArtisan its own long "Sold by" line stays away from these items, and only from these
- **Its place in your plan:** "PvP Gearing: your aim, 3,350 Honor and 6 Arathi Basin marks to go", or "step 3 of your plan". For a later step that is what is left to earn once the steps before it are bought. What you own already says nothing

Each has its switch in the settings, under Tracker.

## The settings

`/fpg options`, the gear in the window, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`. Point at a setting for what it does and its default.

- **General:** the AddOn's switch, and the window's key
- **Plan:** the PvP trinket first, epic pieces as aims (off: the plan stops at the blue ones), the picks not bought with Honor, whether the bank counts, what values your items, and the items you pinned or skipped, to take back one by one or all at once
- **Alerts:** each alert, its sound, and from when Honor and marks count as nearly full
- **Tracker:** the small frame, and the lines on item tooltips
- **Battlegrounds:** whether they are recorded, what the averages count, and `Reset statistics`
- **Enchants:** the advice, and only what your characters can make

`Settings for` at the top gives a character its own settings; `Import` and `Export` copy them to another character, account or player; `Defaults` asks first and can be undone. What values your items, the pinned and skipped items and the statistics always belong to the character you play: neither `Defaults` nor an import touches them.

## Commands

For `<item>` write its name or a part of it, or Shift+click it into the chat.

| Command | What it does |
| --- | --- |
| `/fpg` | Opens or closes the window |
| `/fpg plan` | Prints your next reward, its price, what to do for it and the five purchases after it |
| `/fpg pin <item>`, `/fpg unpin` | Makes a reward your aim until you buy it, or lets the plan choose again |
| `/fpg skip <item>` | Leaves a reward out, or brings it back. Alone it lists those left out |
| `/fpg way` | Shows the way to the vendor of your aim |
| `/fpg prices` | Lists what each PvP reward of your class costs and who sells it |
| `/fpg games`, `/fpg rates` | Lists your last battlegrounds, or what each battleground gives you a game and an hour |
| `/fpg enchants <slot>` | Lists the three best enchants for a slot (`feet`, `hands`, `onehand`, ...). Alone it lists the slots |
| `/fpg enchants advice`, `/fpg enchants mine` | Turns the enchants in the window on or off, or shows only those your characters can make |
| `/fpg weights <name>` | Chooses what values your items: a Pawn scale or built-in weights. Alone it lists them |
| `/fpg trinket`, `/fpg picks` | Turns "Buy the PvP trinket first" or the gear not bought with Honor on or off |
| `/fpg alerts <name>` | Turns an alert on or off. Alone it lists them |
| `/fpg tracker` | Shows or hides the tracker |
| `/fpg tracker lock`, `/fpg tracker combat` | Locks its place, or hides it in a fight |
| `/fpg tracker scale <50-200>`, `/fpg tracker opacity <20-100>` | Sets its size and opacity in percent |
| `/fpg tooltip` | Turns the line about your plan on item tooltips on or off |
| `/fpg queue` | Counts the queue time in the Battlegrounds tab's Honor an hour, or not |
| `/fpg on`, `/fpg off` | Switches the AddOn on or off |
| `/fpg options` | Opens the settings (not in a fight) |
| `/fpg debug` | Prints what the AddOn sees, for a bug report |
| `/fpg help` | Lists the commands |

## AddOns it works with

It needs none of them.

| AddOn | What it adds |
| --- | --- |
| [Pawn](https://www.curseforge.com/wow/addons/pawn) | Your items are judged by your own scale, instead of the built-in weights |
| [TomTom](https://www.curseforge.com/wow/addons/tomtom) | The way to the vendor is a waypoint with TomTom's arrow, instead of a pin on the map |
| [Auctionator](https://www.curseforge.com/wow/addons/auctionator) | What an enchant's materials cost |
| Extended Vendor UI | Your next reward is highlighted in its vendor window too |

## What it never does

- It never buys, sells, equips or uses an item, and never spends Honor, marks or gold
- It never queues for a battleground, accepts an invitation or leaves one
- It never takes a quest or hands one in
- It sends nothing to other players. Shift+click only writes into a chat box you have opened

## Limits

- **The built-in weights are simple.** Only those for hunters come from a player's own weights. Those for the other classes are estimates, chosen by class, not by talents: a feral druid or a shadow priest should pick others with `/fpg weights`, or use Pawn. The plan says so when it uses an estimate
- **The shipped prices were seen in the game at the Alliance's quartermasters on a hunter.** That the other classes and the Horde pay the same comes from other players, and the names and places of the Horde's quartermasters come from the web. If a vendor stands somewhere else, please [tell me](#bugs-and-ideas)
- **The vendors of the battlegrounds' factions:** the Stormpike and the League of Arathor vendors were seen in the game, the places of the other six come from the web and say "about". Prices and the reputation needed correct themselves when you open the vendor's window
- **The quests, the places of who has them and what most of them pay** come from the game's files and from other players, not from my own game yet. That is why the places say "about"
- **The AddOn reads a PvP vendor's prices while their window is open.** When one asks another price than the AddOn knew, theirs counts from then on, and the chat tells you once
- **Times are estimates** from your own last games. A battleground you have not played three times to its end counts partly with your average of all battlegrounds and an estimate of its marks, one you never played only with those. Before your first game the plan counts 400 Honor in 20 minutes everywhere
- **Not counted in the plan:** gear in your bags other than PvP rewards and what "Also worth getting" knows, the set bonuses of other gear you wear, and limits such as the most hit that is useful
- **"Also worth getting" is most complete for hunters.** Other classes have the items for Reals and the reputation rewards of the battlegrounds. Drops from dungeons and raids are not in it
- **Enchants from raids that are not open on Forever yet** (Zul'Gurub, Molten Core, Ahn'Qiraj, Naxxramas) are left out. When one opens, its enchants come with an update of the AddOn. For four new enchants (Critical Strike and Excellent Stamina on shields, Superior Intellect and Excellent Spirit on off-hands) nobody has told yet where the formula comes from: they are listed
- The game hides some numbers from AddOns, the scoreboard's above all. What it does not tell stays empty
- The AddOn's texts are in English. The names of items come from your game, in its language

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fpg debug`
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
