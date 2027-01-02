# Forever Free Market [Core]

An AddOn for **WoW: Forever** that records the Auction House over time and works out from it what sells, how fast and at which price: what to craft, what to buy and list again, which recipes to learn, what your items are worth. Everything happens in the game, in one window, the marketplace, with a sniper window next to it.

The AddOn's folder is `ForeverFreeMarket` and its command is `/ffm` (also `/foreverfreemarket`).

## What you need

- **[ForeverArtisan: All Tradeskills](https://www.curseforge.com/wow/addons/foreverartisan)** (required): the recipes of your professions come from it. Without it, or with it disabled, the game does not load Forever Free Market at all; the AddOn list then shows the missing dependency. The CurseForge app installs it with Forever Free Market
- Optional AddOns, each used when it is installed and enabled:

| AddOn | What it adds |
| --- | --- |
| [Auctionator](https://www.curseforge.com/wow/addons/auctionator) | Forever Free Market writes its prices into Auctionator's price database after every scan, so Auctionator's tooltip line and selling tab agree with it (on by default; `/ffm auctionator off` stops it). Both add tabs to the Auction House window, only one set shows: Forever Free Market's, or Auctionator's with Settings > Tabs > "Use Auctionator tabs on the auction house". While Auctionator's are hidden, what another AddOn sends to Auctionator's search shows on Buying. |
| [Pawn](https://www.curseforge.com/wow/addons/pawn) | The Upgrades tab: gear on the Auction House that beats what you wear, scored by Pawn for your spec |
| [Questie](https://www.curseforge.com/wow/addons/questie) | The Farm tab (places to farm, from Questie's map of where mobs stand and its drop data) and, on Learn, the recipes sold by vendors you have not visited yet and where the patterns nobody sells drop |
| [Forever Drop Tables](https://github.com/valcheffnet/DropTables) (its part "Forever Drop Tables Data") | The Farm tab: what mobs you have not killed often give, measured by other players, in place of an estimate. Learn: how likely a pattern that only drops is on which mob, and about how long one takes. Items: which mobs drop an item and how often (Settings > Marketplace > Farm switches all of it off) |
| [TomTom](https://www.curseforge.com/wow/addons/tomtom) | Arrows to farm spots, dungeon entrances and vendors or trainers ("Track" in a row's menu) |
| [Forever Free Market \[Market Data\]](https://www.curseforge.com/wow/addons/forever-free-market-market-data) (from the same author; the CurseForge app installs it with Forever Free Market) | The last week of prices for your Auction House, so you do not start with nothing ([Market Data](#market-data)) |
| [Forever Craft Queue](https://www.curseforge.com/wow/addons/forever-craft-queue) | Ctrl+click a craft pick on Picks (or "Add plan to queue" in its menu) and its crafts go into the crafting queue, the materials its steps craft first. On Learn, Ctrl+click adds a Level up row's crafts, or a recipe with the number you type, also one you have not learned yet |

## Shared market data

Forever Free Market has a hidden channel for its players on your realm and faction, over which their copies share market data. What goes over it are hidden data messages between the copies, which nobody sees in the chat.

**It is your choice, and it works both ways:** share your data and get everyone's, or neither. A dialog asks you once, some seconds after your first login (once the tutorial is over, if you take it):

- **Share and receive:** your copy joins the channel, sends what is listed below and receives the same from the others
- **No, thanks**, or no answer yet: your copy does not join the channel, sends nothing and receives nothing. Everything else in the AddOn works the same

You can change your answer at any time, without a `/reload`: "Share market data" in the settings (`/ffm options`, General). Close the dialog with Esc and it asks again at your next login. A version that would send anything beyond this list asks you again. Turning the marketplace off with `/ffm off` leaves the channel too.

**What your game sends to other players' copies when you share**

- Now: the version number of your copy, nothing else
- With later versions, each named in the changelog:
  - **Auction House prices** from your full scans: the item, its cheapest price and how many units are listed near that price. A full scan shows no sellers, so nothing of you is in it
  - **How your own listings ended**, once a day: the item, the unit price, the units, the duration, whether you crafted or bought them, how many sold, whether the rest expired or was cancelled, roughly how long the sale took, and the day
  - **Vendor prices** you saw: the item, the price and the vendor

**What is never sent**

- Anything about a purchase, whether you bought to sell again or for yourself
- What anything cost you, your profit, your gold
- The names of buyers and sellers
- Your bags, bank, recipes, professions and characters
- Which items you search for, watch or snipe

**What cannot be hidden**

- The game puts your character's name on every one of these messages and lists your character in the channel while you are online and share. Forever Free Market neither shows nor saves these names, but another player's AddOn could read them
- So other players can find out that your character uses Forever Free Market and, once later versions send them, when it scanned the Auction House and how its listings of a day ended

**What your game receives:** the same from the other players, now their version numbers. Forever Free Market buys and posts only at prices your own game has read at the Auction House at that moment.

`/ffm share` shows whether sharing is on, whether the channel is joined and what was sent and received. The channel is in no chat window and takes a number behind your own channels, so `/1`, `/2` and the others stay as they are.

## Install

The CurseForge app installs and updates it for you. From a zip: copy the `ForeverFreeMarket` folder (the zip's only folder) into `World of Warcraft/_forever_/Interface/AddOns`, next to ForeverArtisan's folders, keep its name as it is, and restart the game if it was running.

## First steps

The AddOn knows nothing about your realm until it has scanned the Auction House, unless you have [Market Data](#market-data). The help page (below) shows these steps with the ones you have done ticked:

1. Open each of your profession windows once: their recipes are read then
2. Go to an Auction House and keep it open for a few seconds: the first scan runs by itself
3. Press `U`: the marketplace. Items works at once
4. Visit your trainers and recipe vendors, open your mailbox and your bank once and log in your other characters: Learn, the vendor flips and what you hold come from them
5. Come back after about two hours of scans (one per 15 minutes while the Auction House is open): the sales columns and the first plan need them. Picks makes its plan after a scan by itself (with "Auto-refresh" unchecked: press Refresh). A scan counts only when it comes at most 8 hours after the one before
6. Flip fills once an item has 24 scans within 72 hours (6 hours at the Auction House), its vendor flips once there are prices on 3 of the 7 days before today; with [Market Data](#market-data) both after your first scan
7. Before you use the sniper, read its section below: **the mouse wheel buys**
8. `/ffm tutorial` shows you around in about three minutes; it is also offered when you first log in with the AddOn, and it goes on where you closed it

## What it records

- **Deep scans:** the whole Auction House, by itself when you open it and every 15 minutes while it stays open (the server allows one every 15 minutes; `FFM: scan` in the Auction House's title bar or `/ffm scan` starts one by hand). A scan takes a few seconds with the Auction House open; closing it stops the scan. Forever does not tell who sells an auction, so what was bought is worked out by comparing each scan with the one before
- **Searches:** every item the Auction House shows you, with every price
- **Your own trade:** your posts, auctions, sales, purchases and mail from the Auction House, and every craft with what its materials cost you
- **Your characters:** gold, bags, bank and mailbox of each character of the realm and faction, as last seen on it, and the prices of the vendors you open

Only prices of your own realm and faction are used: what the AddOn saw itself and, where it saw nothing yet, [Market Data](#market-data). The neutral Auction Houses (Booty Bay, Gadgetzan, Everlook) are a market of their own: what you scan, search and post there is kept apart and never changes your faction's prices.

## Market Data

**[Forever Free Market \[Market Data\]](https://www.curseforge.com/wow/addons/forever-free-market-market-data)** is a second AddOn with the prices of the last week for every Auction House of Forever, updated several times a day. The CurseForge app installs it with Forever Free Market; if you install by hand, get it from its page. Forever Free Market also works without it, from your own scans alone.

- **What you get:** after your first scan, which tells which Auction House is yours, every tab has prices (at the first login where your Auction House is known already): what items cost, their usual price, how much of them sells, Craft's week and the first picks. Flip fills then too, no longer after 6 hours of scans and 3 days
- **Where the data comes from:** Blizzard. The prices are what Blizzard publishes in its Battle.net API, collected by the author's server. Nothing of any player is in it, and it sends nothing anywhere
- **Your own data comes first:** a day, an hour or an item you have scanned or searched yourself is never replaced. Market Data fills only the days without a scan of yours, and its newest prices show only while your last scan is missing or at least 12 hours older than they are. The line at the top right of the marketplace then says "Market Data 14h ago"
- **Your Auction House** is found by your first scan: its prices are those of one house in the data. Until then Market Data is not used, except where the house of your realm is known already
- **How old it is:** as old as the AddOn's last update, and never used past 30 days. At the Auction House the live prices are read as always, and nothing is bought on Market Data's prices alone
- `/ffm debug market` or Settings > About says whether it is used, for which house, and if not, why

It adds nothing to your saved data but the name of your Auction House.

## The marketplace

`U`, `/ffm`, or `FFM: table` in the Auction House's title bar. Its tabs sit at the bottom edge in three colored groups; the Auction House group's are in the Auction House window, right of Blizzard's own. Settings > Tabs hides the ones you do not use.

| Group | Tab | What it shows | It fills |
| --- | --- | --- | --- |
| Market | **Picks** | The plan: what to craft, flip, buy from vendors or list from your bags with your budget, step by step | After about two hours of scans, each at most 8 hours after the one before, with your recipes read |
| Market | **Craft** | Every recipe you know (and, if you like, those still to learn) with what a craft earns per hour and per gold; Mining's smelts too, without opening a window | After the first scan, with your recipes read |
| Market | **Flip** | Items to buy and list again: cheap listings, markets under their usual price, and items vendors sell for less than the Auction House pays | Once an item has 24 scans within 72 hours; vendor flips with prices on 3 of the 7 days before today, from vendors you opened |
| Auction House | **Buying** (in the Auction House window) | What to buy (the plan's purchases, flips, gear to disenchant, your Favorites, Watchlist and own lists, a search) with live prices that stay while you buy | Only while the Auction House is open |
| Auction House | **Selling** (in the Auction House window) | What you hold with a price to list at, and the button that posts it. Right-click > "Remove from Selling tab" hides an item there alone; "Show ignored" lists those and brings them back | Only while the Auction House is open |
| Auction House | **Cancelling** (in the Auction House window) | Your auctions: running, sold and expired, which are undercut and by how much; cancel them from here | Only while the Auction House is open; sold and expired ones stay until you open your mailbox |
| Character | **Learn** | Every recipe still to learn, what it costs, after how many crafts (and days) it pays back and where to get it; a recipe behind a reputation with the AH turn-ins that buy the standing, a pattern that only drops with its chance ("1 in 25 kills") when Forever Drop Tables Data is installed. Its dropdown shows **Level up** instead: a route from your skill in a profession to a target skill, Profitable, Cheapest, Balanced or Fastest, which recipe from which skill to which (and from which skill you can learn it), at least 15 crafts of one before the next, with the next best recipes of each span to tick instead or as well, its crafts, materials and what comes back, and the ranks to train on the way; its Filters say where its recipes may come from and whether your level limits it | With your recipes read and the trainers and vendors you opened once |
| Character | **Farm** | Farming areas: places where many mobs worth killing stand together, ranked by the gold of an ordinary hour from their drops and your own kills, with the mobs to skip, how many spots like it the zone has and a warning where elites are near; rare drops apart as Luck, one line per zone with By zone; after 30 minutes of kills in an area your own pace there ("Only what I measured" lists those); herb nodes and ore veins from your own gathers (20 or more of a node in one zone, with your Herbalism or Mining). The Elites checkbox adds elites, also those with only a few spawn points in their zone, as Un'Goro's devilsaurs: a Route row of their own, at most the kills their points give back. The Dungeons checkbox adds the dungeons you ran alone twice or more, with your gold and runs per hour, and the mobs of dungeons | Needs Questie for the areas (TomTom for the arrows) |
| Character | **Upgrades** | Gear on the Auction House that beats what you wear: the biggest upgrade (BIS) or the best deal (BCS) of each slot, weapons by what both your hands hold | Needs Pawn |
| Overview | **Profit** | A graph of your Auction House result: sales after the cut, less what the sold items cost you | With your sales and purchases at the Auction House |
| Overview | **Items** | Every item with its prices, in the tooltip also which mobs drop it and how often ("1 in 25 kills") when Forever Drop Tables Data is installed; its dropdown shows your Watchlist, Favorites or Ignored items instead | After the first scan |

A row is a button. Its tooltip adds what the columns do not show; hold **Shift** and it lists at the bottom what the clicks do (LMB, RMB and MMB are the left, right and middle mouse button, as everywhere in the AddOn):

- **LMB** (click): search what the row buys at the Auction House
- **Shift+LMB:** snipe what it buys, at the Auction House or not (see The sniper); a craft asks how many items to make first; a pick on Picks: its plan goes to the sniper. Any other row with nothing to snipe, and every row while you are typing in the chat: link the item in the chat
- **Ctrl+LMB:** open the profession window on its recipe; a craft pick on Picks: add its crafts to Forever Craft Queue (its recipe opens with a plain click, away from the Auction House); a row on Learn: add it to Forever Craft Queue too, when you have that AddOn (its recipe is "Open recipe" in the row's menu)
- **Alt+LMB** on a pick: freeze its plan, or unfreeze it
- **Ctrl+Alt+LMB:** keep the tooltip open as a window of its own; its **All** checkbox shows the full tooltip there, and **Ctrl+Alt+Shift+LMB** opens it full
- **MMB** (middle click): its price history
- **Shift held:** what each click does, and the full tooltip: every section, also those you switched off in Settings > Tooltips (its checkbox "Show full tooltip while holding Shift"; off, Shift lists the clicks alone)
- **RMB** (right-click): watch its price, add it to Favorites or a list of your own, ignore it (hidden from the other tabs and the picks, not from Selling), snipe its materials, add it to Picks, show what it buys on the Buying tab, track its vendor, its price history, link it to the chat and more

On any item in the game (bags, bank, the character window, a chat link, the Auction House, the profession window):

- **Ctrl+LMB:** the Items tab with that item found. On gear the Dressing Room closes again; uncheck "Also apply for gear items" to have the Dressing Room there instead
- **MMB** (middle click): its price history
- **Add item to sniper** and **Open price watch** have no click until you give them one. Add item to sniper opens Snipe materials... for an item you can craft, else the sniper window with the item, for you to type its max price and units; two checkboxes under it choose when it takes the materials

All of these clicks, except the plain right-click on a row, are yours to change: **Settings > General > Keybinds**. An orange text there says what else the game or another AddOn does with a click.

Hold **Shift** over a button, tab, box, dropdown or checkbox to see what it does; Settings > Tooltips > "Tooltips only while Shift is held" turned off shows it as soon as you point at one.

At the Auction House an item's tooltip opens at the right edge of the window, on Buying, Selling and Cancelling as on Blizzard's own tabs. Hold Shift to see the item you wear beside it. An item you right-click in your bags goes into Selling; Settings > General > "Right-click an item while the AH is open" can send it to Blizzard's own Sell page instead.

Picks, Craft and Learn have two dropdowns left of Refresh: a profession, and the character whose recipes count. The profession dropdown starts with "Any profession (this character)" and "Any profession (all characters)", which set both dropdowns at once; on Learn > Level up it lists only what the chosen character has and keeps its own choice. The character you play is the default; "All characters" lists what any of them can make or learn, and the Character column says who. The row's tooltip names each of them with its level, class and skill.

While a tab computes, "Computing..." stands over its list with what started it and a **Cancel** button. Cancel stops it at once and the list is as it was before (on Upgrades with the gear scored so far). It does not start again by itself then: Refresh glows, and a click on it computes everything. Purchases, crafts and mail still count in your plan meanwhile; a new deep scan or a filter you change computes again as usual.

Picks, Craft, Learn and Farm have a **Filters** button that opens the tab's filters; **Restore defaults** at the top of that window sets them all back to their defaults at once.

### Picks

Picks makes a plan for your budget (90% of your gold by default) of picks, each one 8 hour listing of an item. By default the plan chooses how many picks it has, from your budget and what the Auction House offers (gold left then can still buy an item too dear for one pick's share, for at most half the budget); with "Let the plan choose the number of picks" off (Settings > Picks) it has the number you set, 3 at first. The line under a pick says what to do next and what follows; its tooltip lists every step under **What to do**, those you have done ticked off: learn, buy, take from the mailbox, craft the materials, place your station, craft, wait, list. What comes from a vendor is bought at the one nearest to you ("Buy 15 Heavy Silken Thread at Edna Mullby (Trade District)"; after you moved, a Refresh names another); without Questie only the vendors you opened are known, and where none is it says "at vendor". Every pick names the price to list at and its **Confidence**, the real chance that it sells at that price in the hours of its listing (see Item tooltips); nothing under 15% is a pick. Its Expected is the profit of that listing: what sells at its profit, less the deposits of what does not. An item you sold before is judged by your own record instead: once the end of 4 of your units is known (first listed in the last 14 days), what counts is how many of them sold in the end, over all their listings, at what price and after how many lost deposits: "88%: 16 of your last 16 sold, after 4 listings and 2 days on average". So an item that needs a few listings but always sells is a pick, and one that keeps coming back is none. **Profit** is the least a pick must earn, 10% of what a unit costs you at first: a craft sold per auction is planned at only as many units as are each expected to bring it, so a thin profit gets a small batch or none. The plan puts first what brings the most and sells the surest: 1g at 90% stands before 50g at 10%, and of two picks about as sure the one with the higher profit. The plan uses the materials of the character that crafts first (with "Stock of all characters" in the Filters also those of your other characters: a step says who mails what to whom), and stays as it is while you carry it out: Refresh makes a new one. With "Auto-refresh" in the title bar, checked at first, a finished deep scan, a changed filter or setting, and a recipe, skill or character that came or went make a new one by themselves. Settings > General > "Auto-refresh triggers" has each of them to untick and more to tick. Your mail, purchases, crafts, bags and gold are among those to tick: they then keep the plan and update its steps ("buy 20" becomes "use 20 from your bags"), with a new one only when a pick no longer works out, your gold has room for one more, or something you got is worth selling or making; unticked, press Refresh after them. Your level, gear and farming (for Farm and Upgrades), a login and your auctions are the others, and nothing else ever makes a plan. Refresh glows when the plan is behind a changed filter or setting, newer Auction House data or a change of your recipes. After a purchase, craft, mail or bag change whose trigger is unticked it does not glow: its tooltip then says what changed since the plan. A pick's Amount you type changes that pick alone. When one pick makes a material another one needs, the other uses it before it buys the rest ("use 1 Refined Deeprock Salt you make (pick #1)"), and the first lists only what is left. The dropdown left of the profession picks what the plan optimizes: profit for your gold and time (the default), profit per gold, or profit per hour.

The tooltip of a craft also answers how far your materials go, "You can make 8 of 10 now. Missing: 9 Salt (Edna Mullby, Trade District)", with what you have and need of each, "17/20", and what to do about the rest. When the Auction House has too few of a material at a price that still pays, the pick makes fewer: "0/10" becomes "0/7", one line names the material, and the number goes up again once enough is listed. A number you typed yourself stays.

Once you act on a pick (add it to the sniper, search it at the Auction House, buy what it needs, craft it, learn its recipe) it is **accepted**: its target stays while the rest of the plan may change, and its Amount shows how far you are, "3/10" (what you buy at a vendor counts too). A flip takes more units when a search shows more of them under its list price ("0/1" becomes "0/3"), unless you typed its Amount or froze it from the menu. The plan stays as it is over a `/reload`, a layer swap and a restart, until you press Refresh or a trigger you ticked makes a new one. At "10/10" its row turns green; it leaves at the next new plan, or at once with a Shift+click. Since crafting stations share a cooldown of 1 hour, a plan needs only one station you have to place: a pick you accepted that needs another one waits under "Also good, but out of scope" with everything it has, says from when it can be made ("Later: needs a Tanning Rack, from 23:31 (in 57 min)"), and comes back by itself. A pick's right-click menu can also freeze it without acting on it, hide it for a while ("Hide plan from Picks", 2 hours unless you choose another time in the settings) or mark it as completed.

When a price is well under its usual level and should come back, a craft becomes **Craft and wait** (craft now, list once the price is back), a recipe worth learning can wait the same way, and units you hold **Stock, wait**.

### Flip

Three strategies, each held up by a backtest on days of saved market data:

- **Underpriced:** buy the cheap listings under the price that stays, list them again now
- **Buy-out:** the whole market fell under its usual price and its units fit two listings: buy them all, list now
- **Dip:** the whole market fell under its usual price: buy one listing's worth now (of a commodity up to two, when the wait is short and its price was not sliding before), list once the price is back (hidden by default: Flip's "Exclude dip flips")

Next to them, **Vendor flips**: items a vendor sells for less than the Auction House pays; the row's tooltip names the vendor and where it is.

The numbers in a Flip row's Backtest section, and the chances that a Dip's or a Craft and wait pick's price comes back, were measured on the author's realm, from November to December 2026. On your realm, with its own players and prices, they are an estimate, not a measurement of your market. Which rows are flips and which picks wait is decided on your own data.

### Buying

Buying is a tab of the Auction House window, right of Blizzard's own. It lists what to buy. Its List dropdown picks the list:

- **All items:** every item of the latest scan. Type a name into the search box to narrow it; Enter or the Search button also asks the Auction House, and Recent keeps your last 30 searches
- **Plan:** what the plan's picks buy at the Auction House, one group per pick, with what is still to buy and the plan's max price
- **Flips:** the Flip tab's Auction House flips
- **Disenchant** (only while one of your characters is an enchanter): the green and blue gear of the latest scan that is listed for less than its materials sell for after the Auction House cut, the largest gain per piece first. That value is the most to pay, and the line above the list adds up the pieces and the gain. It is an estimate, as on the [item's tooltip](#item-tooltips); epics are not on it
- **Favorites** and **Watchlist:** your lists; a watch's "Drops to" price is the most to pay
- **Selection:** what you sent from any tab with a row's right-click > Show on Buying tab
- **Your own lists:** New list... makes one, a row's right-click > Add to list fills it from any tab; every character of the account has them. The units and the price you type in the bar are kept with the list. Rename, export, import and delete are in the same dropdown; an export is text, one line per item (item ID, number, price), to keep or to give to someone

The line under the search box narrows what Search asks for: a **category** of the Auction House's own (Armor > Plate, also without any name), a **Level** range, and **Filter** (only what you can use, and the qualities). Each "of the ..." variant found is a row of its own. A long list loads more as you scroll to its end; the line at the bottom of the window says when you have all of it.

Cheapest is green at or under the most to pay, orange above it, and has a grey "~" until it was checked live. Click a row: its price is checked at the Auction House, its listings show on the right, cheapest first, and the bar under them adds up what your units cost. **Check all** checks every row of the list once, **Refresh** the selected one again; nothing is checked by itself. The Auction House sells a single auction only from the item it was asked for last, so while you buy an item sold per auction the sniper and the other price checks rest, until a minute after your last click on Buying; if the button then reads **Check**, a click looks the item up again and Buy is back. A click on a price of a stackable item on the right sets the bar to buy down to it, a click on an auction selects it to buy or bid on; any other line says in its tooltip why it takes no click. At the Auction House a click on a row of the marketplace opens what it buys here too (with Buying hidden in Settings > Tabs, it searches it on the Auction House's own Buy tab; with Auctionator's tabs in use, on its Shopping tab).

**Buy** buys it. Stackable items: one click buys all the units at the total shown; when the Auction House asks more, the button names the new total and a second click confirms it. Gear and other items sold one by one: one auction per click, the cheapest first or the ones you selected on the right. The price is checked once, when you select the item: Buy is grey until the answer comes and stays on after it. It never buys above "Up to" (an auction you select raises it to its price), never your own auctions, and not in combat. Once you have all you need of an item, the next one to buy is selected and the button stays in the same place.

**Select** on the right what to buy; the green lines are what Buy takes:

- **Gear and other items sold one by one:** click an auction to select it alone, Shift+click to select it and all above it, right-click a green one to unselect it, Shift+right-click to unselect it and all green ones below it
- **Stackable items:** click a price to buy down to it, right-click a green one to leave it and the dearer ones out. The Auction House always sells the cheapest units first, so a dearer price cannot be bought alone.

**Bid** shows with a money box beside Buy while the only auction you selected takes bids. One click places one bid: at least its lowest bid (the box starts there), less than its buyout. An auction without a buyout only takes bids. The gold leaves at once: it comes back by mail when someone outbids you, else you get the item when the auction ends.

## The sniper

`Y`, `/ffm snipe`, or `FFM: snipe` in the Auction House's title bar. While its window is open at the Auction House, it searches your items over and over, and when someone lists one at or under your price:

- **One step of the mouse wheel, anywhere on the screen, buys it.** Over every window, the marketplace and the chat too, the wheel buys and does not scroll. Hold Shift to scroll instead: Shift + wheel never buys. A row with an offer also has a Buy button
- It never pays more than the price you set, on average over the units it buys: the server's price is checked before any gold leaves. When what it found is already gone, it still buys other units at or under your price, and a lower price is taken at once
- It spends at most its budget, all items together: 50% of your gold by default, taken again every time the window opens, or an amount you set
- It buys only stackable items (commodities) and never your own auctions. It pauses in combat and during a deep scan
- The Auction House sometimes shows units that are no longer there. When the server refuses to sell the same units twice while the Auction House still lists them, the sniper ignores them and buys the next ones at your price; the chat says so once and the row's tooltip lists what it ignores
- Settings > Sniper can ask for a second wheel step before every purchase, play a sound for a new offer and one for a purchase (both off by default; each with its own sound, sound channel and time between sounds for the same item), and flash the game's taskbar icon on a new offer while the game is in the background (off by default)

Add an item by typing its name, by Shift+clicking it in your bags, a chat link or the Auction House, or by dragging it onto the window; set its price per unit and the most units to buy ("max units"). From the marketplace, Shift+click a row (a craft asks how many **items to make** and sends all the materials you still need for them), or use "Add plan to sniper" or "Snipe materials..." in a row's right-click menu. A pick clicked again adds only what the sniper is short of for it, and nothing when it has everything the pick still needs. The `?` in the window's title bar repeats these rules, the gear beside it opens Settings > Sniper.

**Price thresholds** (Settings > Sniper > Price thresholds). A snipe from the marketplace goes in a little over the row's price, so an offer the price moved by a few copper since is still bought: 1% by default, rounded up to a whole copper (a Flip row at 13s 69c goes in at 13s 83c), shown in the click's hint and the chat line. Each tab it comes from (Picks, Craft, Learn, Flip, Items) can use the Global section or its own: a % (one decimal) and / or an amount, with both checked the higher, the lower or their sum. Picks by default snipes each purchase at the highest price at which the pick still earns your Profit minimum, never under the plan's price and at most 1.5 times it; a pick you added with your own max prices keeps them. Prices you type yourself (the sniper window, a watch's "Snipe at", the "Add item to Picks..." and "Snipe materials..." dialogs) go in as they are.

**Vendor items** (Settings > Sniper > Vendor items). What a pick or a craft needs from a vendor goes to the sniper too, at the vendor's price and a little more: 1s by default, or a %, or both. The price thresholds above are not added to it. The units count once: what the sniper buys is done in the pick's vendor step, and what you buy at the vendor the sniper buys that many fewer. An item whose vendor price is not known yet, or one sold per auction, is never sent; the chat line names it. "Only snipe selected vendor items" keeps it to the items on a list: **Show list** opens it, with a search, Export and Import.

**Max units** (Settings > Sniper > Max units). "Every sniped item needs max units" is on by default: every sniped item needs its max units, so a single item can never spend the whole budget by mistake. A pick sends its units with it. An item without a plan (a pick without Auction House purchases, a price watch's "Snipe at"; also one you sniped before and cleared from the list) asks for them in a small **Amount** window with the item's name: type the number and press Enter to add it, Esc, the X or an empty box adds nothing. "After adding an item without a plan to the sniper" can instead add the item and open the sniper window with its max units box ready to type in: until you set them it buys nothing and its row says "set max units". The third choice, adding it without max units, is greyed out while they are required, and is not recommended: one item can then spend your whole budget. Items you sniped before without max units stay in the list but buy nothing until you set them; the chat names them once per session.

## Item tooltips

Every item that can go to the Auction House gets its price (Auctionator's own line when Auctionator is installed, else the same line from Forever Free Market) and a cost section: how many you have (bags, bank and the Auction House) and what they cost you, the least to sell one for after the Auction House's cut, how many of them sold in the last 30 days, what crafting one costs now, and which of your other characters hold it.

Hold Shift for the price to list what you hold at: one line each for a listing of 2, 8 and 24 hours, "8h: 1g 11s 95c (69% Conf.)". The Confidence is the real chance that it sells in that time, measured on thousands of listings: how many buyers come, how fast other sellers answer, whether the price is over the usual one and whether your last listings sold. It never goes under your "Sell at least"; when the market is under it, the line says "no price that pays" (or "disenchanting gives more", where the market covers what you paid), and "no price with a fair chance" when nothing reaches 15%. Under 50% a grey line says what lowers it the most. When others go under your price within 30 minutes of your post, or you cancel it within that time, the item is marked, unless that listing sells out all the same: for 3 days (fading after the first) everyone near the cheapest price counts as cheaper than you, and the line says "others answer your price within minutes, seen 2h ago (counted until 12/26 14:00)". Right-click its row in the marketplace > "Forget: answered within minutes" drops the mark. A line in grey means that the longer listing is not worth its deposit.

A herb seed's tooltip also says what the seed is worth: sold, planted in a Greenhouse (someone else's, or your own less what one costs) and combined two at a time in a Seed Hybridizer, and which of them is best. It starts from a guess and learns from your own plants and combines, which Forever Free Market logs for you.

On a character with Enchanting, a green, blue or epic weapon or piece of armor shows what disenchanting gives, "Disenchant: ~4s 36c", with a line under it for each material: its chance, its count and what one brings when you sell it. Soulbound pieces and quest rewards have it too, so you can choose between selling and disenchanting. Green means that it brings as much as selling the piece (on the Auction House after the cut or to a vendor, a soulbound piece only to a vendor), white that it is about even, red that it is not worth it. "Disenchanting" in Settings > Tooltips sets how small a loss still counts as even: Optimized (the default), Maximize profit or Maximize leveling. The "~" stands for an estimate: the chances are Classic's. In the same place "Show what it can give" hides the materials until you hold Shift, and "Show disenchant value" shows the line on characters without Enchanting too.

## Price watches

Right-click a row > Watch item price..., or `/ffm watch <item>`: get told when an item drops to a price, rises to one, changes by a percent, falls well under its usual price, is the cheapest of the last days, or is listed again. A met watch gives one chat line, a text on the screen and a sound (each can be switched off in Settings > Watchlist). The Items tab's Watchlist lists your watches.

## Keys and commands

`U` opens the marketplace and `Y` the sniper window, given at your first login (also when another action had the key: the chat then names that action, so you can give it a new key). Change them in `Esc -> Options -> Keybindings -> Jim's Forever AddOns`. There you can also give a key to what the clicks on an item do, for the item under your mouse: open in Forever Free Market, add to sniper, show price history, open price watch (no keys by default).

| Command | What it does |
| --- | --- |
| `/ffm` | Opens or closes the marketplace |
| `/ffm on`, `/ffm off` | Turns the marketplace and the sniper on or off (the scans, the logs and the tooltips go on, the shared channel is left) |
| `/ffm market <on\|off>`, `/ffm sniper <on\|off>` | Turns one of the two on or off |
| `/ffm snipe` | Opens or closes the sniper window |
| `/ffm upgrades` | The Upgrades tab (needs Pawn) |
| `/ffm watch <item>`, `/ffm watchlist` | An item's price watch; the list of your watches |
| `/ffm scan` | A deep scan now (the Auction House open, once per 15 minutes) |
| `/ffm exclude <items>`, `/ffm include <items>`, `/ffm excluded` | Ignores items in the marketplace and its picks, brings them back, lists them |
| `/ffm item <item>` | One item's market summary and its price history |
| `/ffm chars`, `/ffm forget <name>` | Your characters on this realm and faction; forgets a deleted, renamed or moved one (also "Forget <name>..." in the character dropdowns); one the game no longer lists as yours is forgotten by itself |
| `/ffm tooltip`, `/ffm autoscan`, `/ffm rescan`, `/ffm auctionator` `<on\|off>` | The tooltip lines, the scan when the Auction House opens, the scan every 15 minutes while it stays open, the prices written into Auctionator |
| `/ffm options` | The settings, in tabs: General, Marketplace, Picks, Learn, Upgrades, Sniper, Watchlist, Tabs, Tooltips, About (the row scrolls with its arrows or the mouse wheel where it does not fit) |
| `/ffm tutorial`, `/ffm tutorial restart`, `/ffm tutorial stop` | The tutorial: begin or continue it, start over, close it |
| `/ffm wipe confirm` | Deletes all data of this realm and faction: the market data, your own logs, the Profit history, your picks and the sniper's list |
| `/ffm help` | The commands, and the help page |
| `/ffm status`, `/ffm scanlog`, `/ffm held` | What is stored, its size, the AddOn's memory, the last scans and what the Profit tab holds (for bug reports) |
| `/ffm share`, `/ffm share probe` | Shared market data: whether sharing is on and the channel joined, what was sent and received, how many players were heard (no names); `probe` tests how many messages the game lets through (about 40 seconds) |
| `/ffm perf`, `/ffm perf <on\|off>` | How long the marketplace's last computing and the last gear scoring took, step by step, and what the last ones took by kind and by what started them (for reports of a slow window); `on`: a chat line after each one (also Settings > General > Chat > "Chat line after each computing") |
| `/ffm record [note]` | Saves your last minutes at the Auction House for a report of a problem: your clicks on Buying, Selling and Cancelling, what was asked, what came back and what the tabs and the chat said. The red dot in the three tabs' bottom right corner does the same. Then `/reload` and name the number the chat gives. The last 5 are kept, and up to 3 that are saved by themselves when a click got no answer; nothing is sent anywhere |
| `/ffm debug layout` | Lists every text that reaches past the edge of a window you have open (for a report of a text outside its window) |
| `/ffm debug market` | Whether [Market Data](#market-data) is used, for which Auction House, and if not, why |

**The help page** (the `?` in the marketplace's title bar, or `/ffm help`) lists the first steps, every tab with what it needs, every click and key, the sniper's rules, every command, the words the AddOn uses and what is shared with other players.

## Settings

`Esc -> Options -> AddOns -> Jim's Forever AddOns -> Free Market`, or the gear in the marketplace's title bar. One page with tabs: **General** (the marketplace and the sniper on or off, what happens by itself at the Auction House, window priorities, each window's scale (70 to 130 %) and "Reset window positions", the date format, chat lines, Auctionator), **Marketplace** (what its lists show, how long the Selling tab lists, Min. Craft profit and Min. Flip profit, other players' drop counts on Farm, your other characters, material prices), **Picks** (budget and plan), **Sniper** (offer and purchase sounds, the second wheel step, chat lines, max units, price thresholds), **Watchlist** (how a met watch tells you), **Tabs** (which tabs show, their size and font), **Tooltips** (what each tab's row tooltip shows, section by section, and the item tooltips) and **About**. On General you can have the marketplace open with the Auction House (and close with it), hide the `FFM:` buttons in its title bar, and switch off the deep scan, the Undercut scan, the check of your plan's flips or the chat lines of what runs by itself. "Settings scope" at the top right chooses whether this character shares its plan settings and tabs with your other characters (the default) or keeps its own; the filters of the tabs are always each character's own.

**Search settings** under it finds a setting on every tab by its name, its group, the choices of its dropdown or its tooltip (two letters or more, several words in any order); a click on a result opens the tab at that setting and lights its row for a moment, and a click on the box brings the results back. Under "In the marketplace" it lists what is set in the marketplace's own windows, such as the budget row of Picks and the Filters windows; a click opens that tab. Esc or the X empties the box.

## Your data

Everything is saved in `WTF/Account/<account>/SavedVariables/ForeverFreeMarket.lua`, one part per realm and faction, shared by your characters there. It grows with your scans: detailed records are kept for 72 hours (scans less than half an hour apart share one record, so an item keeps usually at most two an hour however often you scan; a price drop of a quarter or more keeps its own), daily prices for 30 days, monthly ones for a year and your item searches for 14 days. Shortly after each login, whatever has passed these limits is cleared, also for items that are no longer on the Auction House and for the realms and factions you are not logged in on. The author's file, with the market read every half hour around the clock, was about 30 MB after four weeks; since 1.293 the detailed records take about a third less. Settings > About lists every realm and faction with its size and when it was last written, each with a button that deletes its market data and logs (it asks first; your characters, settings and price watches stay). `/ffm wipe confirm` does the same for the realm and faction you play.

The game loads a saved file only up to 262,143 different values, and nothing of it above that. One realm stays far below; with several big realms the AddOn takes care of it:

- `/ffm status` and Settings > About show how full the file is and its size in MB, by part. From 70% on a chat line at login says so, at most once a week
- Above 90% it drops the oldest market data by itself, first that of realms and factions you are not logged in on. Your own posts, sales, purchases, Profit history, lists and settings are never dropped
- Should the game not load the data anyway, the AddOn says so at login and names the two files to copy before you log out

## Good to know

- The AddOn's texts are in English. Recipes and patterns are matched by their item IDs, so it works on a game client in any language
- It never buys, posts or cancels anything without your click or wheel step, and never in combat
- Single items are never priced under 1s (Forever's server drops cheaper posts)
- It shares a small piece of code with the other Jim's Forever AddOns, so with one of them or several you get, once:
  - A minimap button "Jim's Forever AddOns" (an orange J): a click opens their overview page in the settings, a right-click a menu of their settings pages; drag it around the minimap's edge, or let MinimapButtonButton collect it. "Show minimap button" on the overview page (`Esc -> Options -> AddOns -> Jim's Forever AddOns`) hides it
  - One login line in place of a line per AddOn (with several of them: how many, and `[versions]` to click)
  - `/jfa`, the list of them with their versions

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml) (the AddOn's version (`/jfa` prints it), the game's version, what happened, and the output of `/ffm status` or `/ffm scanlog` when it is about scans)
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons

Drop chances from [Forever Drop Tables](https://github.com/valcheffnet/DropTables), [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/): with its AddOn installed the Farm, Learn and Items tabs read them from it while you play; none of them is part of this download.
