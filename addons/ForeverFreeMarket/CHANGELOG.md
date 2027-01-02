# Changelog: Forever Free Market

## 1.293.1

- **A smaller saved file:** the detailed price records of the last 72 hours are saved in a shorter form that holds the same numbers, about a third less. Nothing is converted: new records are written that way, the old ones are gone after three days. If you go back to an older version of the AddOn, it cannot read the new records and says at login that the saved data is from a newer one. Do not scan with it: when you update again, the detailed prices of up to three days can be lost. The daily and monthly prices already saved stay
- **Realms you do not play now:** their detailed price records older than 72 hours become daily prices at each login, as they always did for the realm you are on. Until now they stayed until your next visit there
- **Settings > About, Realms:** every realm and faction with its size and when it was last written, and a button that deletes its market data and logs. It says what goes and asks first. Your characters, settings and price watches stay

## 1.292.0

- **The guided tour is now the tutorial, and it goes on where you closed it:** `/ffm tutorial` continues one you did not finish, else it begins; `/ffm tutorial restart` starts over. `/ffm tour` still works
- **Settings > About and the help page's First steps:** both have the same buttons, "Begin tutorial", or "Start over" and "Continue tutorial" for one you began. When Continue needs the Auction House or the sniper, it says so beside the buttons; the marketplace it opens by itself

## 1.291.0

- **A smaller saved file:** daily prices are kept for 30 days in place of 60, older ones as one line a month. That is up to 7 MB less, so the game loads and saves it a little faster and uses less memory. Shortly after the first login, the older days go into their months: only which day of the month a price was from is lost. Everything that decides what to buy, craft or sell reads the last days as before
- **Item history:** the Daily and Weekly graphs go back 30 days, Monthly still a year. For an item last listed before those 30 days they say so
- **Items, Last seen:** for an item last listed 31 to 60 days ago it is now about right ("~45d"), and so is its last price: the average of that month
- **Price watches:** "Cheapest of the last N days" goes up to 30 days. A watch with more goes down to 30
- **Profit:** a purchase over the usual price is named in a dot's tooltip only while the purchase is at most 30 days old

## 1.290.0

- **How large your saved data is:** `/ffm status` and Settings > About show the size of the saved file and what takes it (price records, price history, the latest snapshot, logs and more). `/ffm status` also shows the size of each realm and faction you are not logged in on, and how much memory the AddOn uses

## 1.289.0

- **A record for a bug report:** something went wrong on Buying, Selling or Cancelling? Click the small red dot in the tab's bottom right corner, or type `/ffm record` with a few words of your own. It saves your last minutes at the Auction House: what you clicked, what was asked, what the Auction House answered and what the tabs said. Then `/reload` and send the saved file with the number from the chat. When a click gets no answer at all, a record is saved by itself and the chat gives its number (at most 3 per session). It stays on your computer: nothing is sent

## 1.288.1

- **Settings, a search box:** "Search settings" at the top right of the page finds a setting on every tab by its name, its group, the choices of its dropdown and its tooltip; "sniper sound" works in any order. A click on a result opens the tab at that setting and lights its row for a moment, and a click on the box brings the results back. Esc or the X empties it
- **Settings, what is set in the marketplace:** the search also lists the choices of the marketplace's tabs, such as the budget row of Picks and the Filters windows. A click opens the marketplace on that tab, with its Filters window where the choice is there

## 1.287.1

- **Picks, items you sold before:** whether an item is worth making is now judged by what became of your units in the end, over all their listings of the last 14 days, in place of the chance of one 8h listing. An item that sells after three or four listings is a pick again when it pays, and one that keeps coming back is not, however good one listing looks. Its tooltip says so: "88%: 16 of your last 16 sold, after 4 listings and 2 days on average", with the chance of one listing and what each is expected to bring under it, all deposits counted. Needs 4 units whose end is known; any other item is judged as before
- **Picks, the order:** the days such an item takes to sell push it back only while your gold does not pay for both it and a quicker one
- **Craft:** a recipe's tooltip has the same lines for an item you sold before
- **"Others answer your price within minutes":** a listing that sold out no longer counts as a sign, and one that sold in part counts by the rest. Marks from before are judged again. When the mark alone leaves an item without a price, its reason says so and how to drop it

## 1.286.7

- **Picks, flips keep their place:** a Dip or Buy-out no longer drops out of Picks ("48 cheaper listings would stay under ...") when something of yours changes, such as a purchase, your mail or a craft. The same goes for a number you set on such a flip: it is bought as that flip, in place of being refused

## 1.286.6 (replaces 1.284.2)

- **Selling, the length of a post:** the dropdown could say "Length" although a row with 8 hours was selected, until you clicked it. It shows the row's length again. Only the text was wrong: Post always used the right length

## 1.286.4

- **Market Data is out:** [Forever Free Market \[Market Data\]](https://www.curseforge.com/wow/addons/forever-free-market-market-data) brings the last week of prices for every Auction House, several times a day, so a new player has prices and picks right after the first scan at the Auction House, without days of scans. That first scan tells which Auction House is yours. The CurseForge app now installs it together with Forever Free Market. Without it everything works as before, from your own scans alone

## 1.286.2

- **Your picks in the mailbox:** Forever Enhanced Mailbox (1.8.2 or newer) can now ask what your picks still need, and takes exactly that out of your mail. Without that AddOn nothing changes

## 1.285.1

- **Upgrades, who can make it:** the tooltip of a crafted item says which of your characters can craft it or can learn to now: "Crafted · Elfiehu (+1) can craft it, Shapri can learn it". Hold Shift to see every name. Gear on Favorites and Ignored says it too

## 1.284.3

- **Items no longer costs a short hitch in the background:** some seconds after a login, after a deep scan and at the end of a Data Feed import, its list of items is now made over many frames instead of in one

## 1.284.2

- **Cancelling no longer costs a short hitch every second:** while nothing about your auctions changes, the tab works out nothing again. What Cancel undercut cancels is still looked up at your click
- The marketplace window opens faster, and each of its redraws does less
- With the Auction House closed, Selling, Cancelling and the price checks do nothing in the background any more
- Closing the Auction House while Undercut scan runs no longer costs a short hitch. The scan button's tooltip then says how many items were checked, without the number of undercut auctions

## 1.284.1

- **Picks, Dip flips:** a Dip no longer drops out of Picks because of its second batch. Where buying two batches would fall under your minimum profit and one batch passes it, the pick buys one
- **Flip:** a Dip that would earn less with a second batch than with the first alone now buys one. The tooltip's "The buy is ..." line says why it is one batch
- **Picks, faster plans:** when your picks can choose between two crafting stations, a new plan is made in about half the time. The picks stay the same

## 1.283.0

- **Gear to disenchant, on Buying:** while one of your characters is an enchanter, the List dropdown has a new list, Disenchant: the green and blue gear of the latest scan that is listed for less than its materials sell for. Each row buys up to what the materials bring after the Auction House cut, the best deals stand first, and the line above them says how many pieces there are and what they bring in all. Buy them there as anything else. Epics are left out, and what disenchanting gives is an estimate

## 1.282.0

- Picks: with several boxes ticked under "Exclude already listed items", you can now choose whether an item has to reach all of them (as before) or at least one. The choice is in Settings > Picks, "Exclude already listed items": "All must apply" or "At least one must apply"
- With "At least one must apply", a ticked "at least 1 units" leaves out everything you list: raise its number or untick it. The line in the Filters window and the reason in a pick's tooltip follow your choice
- Picks: "at least [N] units" has a second number for items that stack, for example 5 for gear and 200 for food and leather. Empty, as at first, the first number counts for every item
- Settings > Picks: the dropdowns show their choices in full

## 1.281.0

- **Item tooltips show where the Disenchant value comes from:** "Disenchant: ~4s 36c" with a line under it for each material: its chance, how many, and what one brings when you sell it. "Show what it can give" in Settings > Tooltips hides these lines until you hold Shift
- **Its color says whether it is worth it:** green when it brings as much as selling the piece (on the Auction House after the cut, or to a vendor; a soulbound piece only to a vendor), white when it is about even, red when it is not worth it
- **You choose what "about even" means:** Settings > Tooltips > Disenchanting. Optimized (the default) accepts a small loss while disenchanting still gives skill points, up to 60; Maximize profit accepts less, Maximize leveling more
- **No Disenchant line on a character without Enchanting:** it showed on all your characters as soon as one of them was an enchanter. "Show disenchant value" still shows it on every character
- A material without a price no longer hides the whole value: the line says "at least" and counts the others

## 1.280.0

- **The sniper gets vendor items too:** what a pick or a craft needs from a vendor goes to the sniper with the rest, at most 1s above the vendor's price, so a thread somebody lists on the Auction House saves you the walk. What it buys counts for the vendor step, and what you buy at the vendor it buys that many fewer. Settings > Sniper > Vendor items sets how much above the vendor's price it may go (a %, an amount or both), or switches it off
- **Only the vendor items you choose:** "Only snipe selected vendor items" there keeps it to a list of your own, with search, export and import
- **Selling has an ignore list of its own:** right-click a row > "Remove from Selling tab", and "Show ignored" above Refresh lists what you removed and brings it back. You can add items there you do not hold yet
- **Items you ignore are back on Selling:** "Ignore this item" hides an item from the other tabs and the picks, no longer from Selling. Remove it from Selling if you do not want it there either
- **Right-click on a removed item in your bags** still opens it on Selling, until you select another row
- **Snipe materials no longer says that you hold every unit** while a crafting station still needs something from a vendor

## 1.279.5

- **Tooltips:** when the list changes under your resting mouse and a group's title becomes an item there, the item's tooltip shows at once, without moving the mouse

## 1.279.3

- Internal: the guides in the AddOn's folder say when Refresh glows and what was checked in the game

## 1.279.2

- **Learn, Level up crafts one item for a good while before the next one**, as a leveling guide does: at least 15 crafts, then after about 30 (50 while your skill is under 75) it compares every recipe again. Fewer only where the route ends, or for the last points before the next recipe can be learned. So you buy the materials of a few items in place of a dozen
- **A new recipe is a trip:** each one to learn from a trainer or vendor adds 3 minutes to the time, and where two routes cost nearly the same, Cheapest and Profitable take the one with fewer recipes to learn
- **Three recipes to choose from per span:** the best one is ticked, the next best stand under it with their own numbers. Tick another one, or several: two or three ticked craft an equal part each, and the line above the list, the later spans, the craft queue and the sniper follow. Ctrl+click a box to tick only that one
- **Your choice stays** while you craft through the span, also after a Refresh or a /reload, and so does the recipe you are crafting now. "Reset choices" in the list's Filters ticks the best ones again
- **Settings > Learn:** Min. crafts per item (15; 1 gives the routes of before), Usual crafts per item (30, and 50 under skill 75) and Options per skill span (3, 1 to 5)

## 1.278.0

- **Skill up on Craft and Picks no longer hides what you can level with next:** a recipe you cannot learn yet counts by the color it has once you can learn it, nearly always orange. With Orange and "Over skill level" on, its cap alone says how far above your skill the list goes, also past your rank: the row's tooltip then names the rank to train ("Needs Artisan Tailoring")
- **The list says what it leaves out:** the line under Craft names how far it goes ("up to skill 215"), and a search for an item a filter hides says which one ("Hidden by your filters: Soul Pouch (Skill up)")
- **What Picks buys, crafts and learns does not change:** these recipes are "Level for" information there
- **Learn, Level up is easier to read:** a row says from which skill you can learn its recipe ("from 215"), its tooltip starts with the skill it needs and the skills where its color changes, the Skill column is no longer cut off, and a rank to train has its profession's icon and is light blue
- **Settings: two new tabs, Learn and Upgrades**, with the route and "Sell products to vendors only" of Level up, and with Only upgrades, BIS, BCS and Set bonuses. They are the same choices as in the marketplace. The row of tabs scrolls with arrows or the mouse wheel where it is too long, and the tab you open is always fully visible

## 1.277.5

- **Selling, Check price:** Confirm in "Are you sure?" posts your auction again. The game blocked that click, so nothing was listed
- Should the game still block it, Selling keeps your yes: the button reads "Post at 11s 28c" and a click on it posts exactly what the window showed. Change the price, the length or the units and it asks again
- **Clearer messages:** a blocked post now names the item, "Failed to post Green Woolen Vest: the game blocked the click.", in place of "UNKNOWN()". It is no longer listed among your auctions or counted as posted

## 1.277.3

- **A recipe to learn lists its pattern on Buying whenever the Auction House sells one**, also when a vendor or a trainer is cheaper: a click on its row in Craft, Learn, Level up or Picks puts the pattern first, before the materials. The line under the list and the row's tooltip say who is cheaper ("Gina MacGregor (Westfall) sells it for 4s 0c"), so you can choose between the gold and the walk
- **A pick's plan stays the same:** its pattern is an extra row without a number. Invest, the sums, the sniper and what is left to buy still count the cheapest way to learn
- **Bought the pattern after all?** With it in your bags, bank or mailbox the pick's step says to learn it from there, no longer to go to the vendor

## 1.277.2

- **The same vendor or trainer on every tab:** Picks, Craft, Flip, Learn, Level up, the craft queue and Track now all name the one nearest to you that is known to sell the item or teach the recipe: first in your zone, then on your continent by distance, then the others. Level up no longer sends you to another continent for a recipe a trainer in your city teaches, also for a rank to train. Its own price is the one shown and counted
- **The name follows you:** walk into another city and the rows, steps and tooltips name the vendor or trainer there, without a Refresh and without a new plan
- **Tooltips say why:** "nearest to you: ..., also ... (Ironforge), 9 more" or "the only one known", now also behind a material on Craft and Learn that a vendor sells
- **Trainers you have not opened yet** (with Questie): a nearer one of the right rank shows as "maybe also ... (Stormwind City), not opened yet". The row itself names only who is known to teach the recipe
- **Learn's Where to get** is the way its Cost counts: a pattern that is cheaper on the Auction House than at a vendor or trainer shows as "Pattern on the AH"

## 1.276.2

- **Learn, Level up shows the ranks to train:** a row of its own where your profession stops until you train Journeyman, Expert or Artisan, with the trainer (or the book, or the quest), the place and the price, which counts in the route's result. It turns orange once your skill stands there and red while your level is too low; its tooltip says from which skill and level you can already do it on the way
- **Learn, Level up has a Filters button** with a set of its own:
  - **Recipes from:** vendors, trainers or the Auction House, each on by default. What you know always counts
  - **Craft over character level**, on by default: untick it for products the character could use itself
  - **Learn over character level**, off by default: the route uses what the character's level can learn and ends at the skill it can train to. Tick it to plan past that
  - **Sell products to vendors only** is the former "Vendor only" checkbox, with the value you left it at

## 1.275.1 (replaces 1.270.1)

- **Craft queue:** a pick you Ctrl+click after a Level up stretch no longer gets too few crafted materials. What you already crafted for the stretch stays the stretch's, so the queue holds all the cured leather or bars both need, and the last row no longer stops with "materials missing"

## 1.275.0

- **Learn, a new filter "Exclude BoP"**, on by default: a recipe whose pattern only drops and binds when picked up (Wild Leather Armor Kit) is left out, since gold cannot buy it. Recipes a trainer, a vendor or the Auction House sells and those a quest gives always show. The line at the bottom says how many it hides; untick it in Learn's Filters to see them again

## 1.274.8

- **Profit, Expected:** while two auctions of the same item were out, a past day could be a little wrong until both were settled
  - The deposit of an auction that still runs no longer counts as lost when a newer auction of the item sells first
  - A stack that sold counts on its own day again when you read its mail only after you put up the next one at the same price. Mails of expired auctions now tell which goods came back
  - The last dot and the Realized result are the same

## 1.274.6

- **Item tooltips** appear faster, above all the first time you point at an item and on the rows of Items with Shift held. A new price, a purchase or a post still shows at once
- **During a fight** the addon no longer reads the cooldowns of your items, it does so once when the fight is over. A minute after login it no longer holds up a frame while it checks the size of its saved data

## 1.274.4

- **Selling:** the price boxes fill themselves for every item again. Where no price has a fair chance and pays, they were empty and the row said "no price that pays". Now it is 1c under the cheapest listing of others (your own price while nobody is cheaper, the usual price while none is listed), with You get and Profit
  - The line under the bar and the row's tooltip say why: "Disenchanting gives ~57g 00s (an estimate), this price 51g 88s after the cut.", "Under what it cost you", "A vendor pays more", "Others answer your price within minutes" or "Under 15% to sell within 8h at this price."
  - Post posts it. A price under what the item cost you still reads Check price, and one a vendor beats is not posted
  - After a post, such a row is still not the next one by itself
- **Item tooltip:** a length says "disenchanting gives more" where that is the reason, in place of "no price that pays"

## 1.274.3

- **Buying, a click right after a purchase:** when the list changed just before your click on Buy or Bid, the bar now says that nothing was bought or bid and that the list was checked again. Until now such a click could do nothing without a word
- **Buying, several units of one row:** while the name of the rest of that row still loads and another item was searched at the Auction House, the row is looked up again, by itself or by "Check". Until now Buy could stay off until you clicked Refresh or a listing

## 1.274.2

- **Profit, Expected:** the line no longer falls because your goods are at the Auction House and not sold yet. A day now counts the goods you put up for sale by then, whenever they sell: with what they really brought, or with what they should still bring. It falls only when something is really lost: sold under cost, a lost deposit, goods used up
  - The past days are drawn anew from your logs, so they differ from before. The last dot and the Realized result are the same
  - An item listed several times counts on the day you first put it up, its lost deposits with it
  - A dot's tooltip shows "Sold by then", "Sold later" and "Still for sale, expected", and how many items of that day are still for sale

## 1.273.2

- **Buying, several units of one row:** when you select units of a row of equal auctions, the rest of the row stays selected after each purchase. Until now the selection was lost after the first one, and the next click bought an auction you did not select. If the rest is gone or cannot be told from another auction, Buy takes nothing until you choose again, and the bar says so
- **Buying, names still loading:** the row is looked up again after another item was searched at the Auction House, until now it could stay stuck on "The names of these auctions are still loading"

## 1.273.1

- **Deep scan:** the game runs smoothly while the Auction House's list is read, until now each frame stood still for a moment. In return a deep scan can take some seconds longer
- Login and `/reload` no longer wait for the Data Feed's import or the Market Data. Both are read in small steps right after it, and a marketplace you open in that first second waits until the Market Data's prices are there

## 1.272.0

- **All tabs:** smoother while the numbers are computed. A click on Refresh, a saved deep scan and an import no longer hold the game for a moment at their start, and the recipes, vendors and Learn are worked out in small steps like the rest. The rows and picks are the same
- **Profit:** no more hitch at the start and end of computing while this tab is open. What you hold is read again only when something of it changed
- After you learn a recipe or gain a skill point, the recipes are read again in the background, so the next click or tooltip does not wait for them

## 1.271.1

- **Learn:** the profit of the last 7 days counts what buyers paid. Until now each day counted at its cheapest listing, also in a night when nobody bought. Timbermaw Brawlers read 86g while buyers paid 78g, so a craft showed 20g of profit instead of 13g. Pays back, PPD, PPG and Profitable follow it
  - The row tooltip's "Last 7 days" shows both: "Buyers paid 78g 35s (23 sold, 3.3 a day)" and "Listed from 85g 89s"
  - A day without a sale counts at what buyers paid over the week. A listing cheaper than that still counts as it is, and one odd sale hardly moves the week
  - With fewer than 5 sold in the 7 days it stays at the listings, and the tooltip says so: "few sales: at the listed price"
  - "Price now is 19% under" compares with the week's listings, as before, and now says so
- **Picks:** a recipe to learn is judged by the same week, so one that pays only at the listings is no pick any more. Everything else on Picks is as before

## 1.270.3

- **Learn, Level up, Picks, Track:** with characters of both factions on one account, the other faction's trainers and recipe vendors are no longer offered as ways to learn a recipe. Neutral ones, in Booty Bay or Gadgetzan for example, still are, whichever of your characters opened them last
- **Learn:** a vendor's "You must be Honored with this faction." no longer counts as a faction named "this faction", which kept that way to learn over your reputation level whatever your standing was

## 1.270.1

- **Learn, Level up:** Ctrl+click adds the row to Forever Craft Queue, as on Picks. A Level up row goes in with its crafts. A row of Recipes asks how many items to make first. The bars, bolts and other materials you craft for it go before it
  - Also a recipe you have not learned yet, whatever your skill. The queue shows it in red and passes over it until you learn it. That needs Forever Craft Queue 1.12.0
  - A second click on a row sets its number, it adds nothing on top. A recipe in two stretches of the route gets the crafts of both, and the chat says so
  - The recipe's profession window is now "Open recipe" in the row's menu there. You can also give it a click of its own in Settings > General > Keybinds. Without Forever Craft Queue, Ctrl+click opens the recipe as before
- **Picks:** a pick whose recipe you still have to learn can go into the craft queue too

## 1.269.2

- **Learn, Level up, Craft, Items:** what you ask for yourself is no longer stopped by your skill, character level or reputation. Shift+click with "Items to make", "Snipe materials..." and "Add item to Picks..." now take a recipe you cannot learn yet, so you can buy the materials of a leveling route ahead. "You can't learn its recipe now" is gone
  - An orange line says what the recipe takes: "You can make it from Alchemy 130 (you have 58). Recipe: Pattern on the AH, 2g 49s."
  - Such a pick stays in Picks over new plans and a reload. Its steps are the materials first, then the recipe with the skill it needs, then the crafts. Its status sign says what is still missing
  - A loss, few buyers or a product the Auction House has no price for is said, it stops no number. What still refuses says why, for example the material nobody has a price for
  - Picks chooses by itself only what you can learn now, as before
- **Learn, Level up:** the row menu's "Snipe materials..." opens with the number of items of the stretch, and a route of one character stays with that character's recipe, also when another one knows it
- **Sniper:** when you send the materials of one craft after another, what you hold is taken off only once. The second one buys its own, and the chat says what was kept for the first. It is free again once you crafted those items (or the bolt, bar or leather it goes into), removed the material from the sniper, started its count again (Shift+right-click) or after a day
- **Sniper:** the chat also names what you need from a vendor for the items you make

## 1.268.1

- **Flip, Picks:** more flips of items sold one per auction (gear, recipes and the like), as 46 days of prices showed that they pay:
  - A Buy-out, where you buy every cheap one and list them right away, is also shown for an item whose price moves up and down more: up to 80% around its middle, 60% until now. A Dip still wants the calmer price
  - An item that few players buy (3 to 10 a day) gets its Buy-out however much its price moves. It still pays at most 40% of the usual price and 5g
  - An item with 7 to 10 buyers a day can be a Dip too. Until now it needed 10
  - The Backtest lines of the tooltips are measured again with these rules

## 1.267.0

- **`/ffm perf`** says more about why the marketplace computed and what slowed it down:
  - Why it computed everything where a new plan would have done, or made a new plan where the one shown could have been kept ("the rows had changed (item data)")
  - How long it was held by a fight, a deep scan or an import, apart from the time it worked, and the frame rate as it started
  - The tab you had open as it ended, and the time the table took to draw meanwhile
  - For Upgrades: what made it score again, how many of the rows had a score before, and for how many of Pawn's scales

## 1.266.0

- **Buying:** an auction whose item the game has not loaded yet no longer reads "[]". It shows the item's name from the list on the left, in the listings and in the bar, and gets its full name as soon as the game has loaded it, without a new search. Selling's listings show the name too
- **Buying:** gear whose "of the ..." is not known yet is marked "loading". Buy leaves it out until it is known, so it never buys another variant than the one you want. On a row of the whole item a click on that auction still buys it
- **Upgrades:** the "Buy this listing" window keeps its item loaded, as Buying does. Buy waits up to 3 seconds for it ("Loading the item..."), and the window says while the game is still loading the scan's list
- **Upgrades:** when an auction has to be looked up again before you can buy it, the window says so ("Buy waits: the list is checked.") and no longer speaks of a click without an answer

## 1.265.0

- **Flip, Picks:** more flips of commodities (materials, potions and other goods sold by the unit), as 46 days of prices showed that they pay:
  - A commodity whose price moves up and down a lot is flipped too when it is cheap (Dip and Buy-out). Until now it was left out as "the price swings too much for a usual price". An item sold per auction still is
  - A shallow Dip buys units up to 84% of the usual price, 82% until now
  - A commodity needs 50 buyers a day, 100 until now
  - The Backtest lines of the tooltips are measured again with these rules
- **Price watch:** "% under its usual price" follows the same rule, so it also tells you about a commodity whose price moves a lot

## 1.264.5

- **Picks:** a new plan is made with less work and leaves far less memory for the game to clean up, so the game stutters less while it is computed. What it picks, and at which prices, is the same as before

## 1.264.4

- **Buying, Selling, Cancelling, Upgrades and the check of flips:** a price check no longer hangs for seconds in the minutes after a deep scan. The game ignores one search in four then. Forever Free Market now notices it at once and searches again right away, and it first makes sure that the game has the item loaded ("Loading the item's data...", at most a second)

## 1.264.0

- **Picks, Craft, Learn:** the profession dropdown now starts with "Any profession (this character)", the default, and "Any profession (all characters)", in place of "All professions". Each of them sets the character dropdown beside it too, and changing that one changes the entry shown, so the two always say the same
- **Level up:** it shows a route right away. The profession is always one the chosen character has: the one you picked there last, else the one your other tabs show, else the first that still has skill to gain. Picking one there no longer changes Picks, Craft and Recipes
- **Level up:** a character without a crafting profession, or whose recipes were never read, is named with what to do
- The two dropdowns no longer reach over the controls beside them when the row is full

## 1.263.1

- **Buying:** clicks on Buy and Bid no longer lead nowhere in the minutes after a deep scan. The game goes on loading the scan's list for 3 to 6 minutes and ignores clicks meanwhile. Forever Free Market now keeps the item you are buying loaded, and Buy waits up to 3 seconds for it ("Loading the item...")
- **Buying, Upgrades:** when the game ignores a click all the same, one more click is all it takes: Buy stays on, nothing is searched again and nothing gets locked. After five ignored clicks in a row a button "Open in the AH" shows beside Buy
- **Buying:** the bar says while the game is still loading the scan's list
- **Buying, Upgrades:** an auction the game does not know any more is looked up again before you can click it, instead of a click that does nothing
- Internal: the logs of purchases, searches and deep scans keep what the game had loaded, and a new one keeps the clicks on Post and Cancel

## 1.262.2

- **Selling:** List at and Length now come from the same rule as the item tooltip's prices with Shift: the price that brings the most for its Confidence, the real chance that it sells, for 2, 8 or 24 hours. A longer listing is chosen only when it earns its deposit. Until now List at was always one copper under the cheapest
- **Selling:** what has no price worth a post is no longer offered one: the row says "no price that pays" or "no price with a fair chance", and after a post the selection goes past it. Click it to post it at a price of your own
- **Selling:** the row's tooltip shows the price and the Confidence of 2, 8 and 24 hours, and under 50% what lowers it, in place of how long it takes to sell
- **Cancelling:** "Repost at" follows the same rule and says when there is no price worth a repost
- **Flip:** the new column Conf. takes the place of "Sells". It is the real chance that this very listing sells in 8 hours, as on Picks; until now every flip of a kind showed the same share. List at follows the same rule as Picks and Selling, and Profit counts with both, also for Vendor flips
- **Flip:** a flip under 15% Confidence is no longer listed. More markets under their usual price are bought out and listed at once instead of waiting as a Dip
- **Flip:** the backtest numbers in the tooltips now cover 46 days. For items that are sold per auction the Profit shown is higher than what such flips brought in the backtest, so read it as a good case

## 1.260.3

- **Items:** scrolling through and refreshing the thousands of rows is much faster. The list keeps its order while the prices are being worked out and is sorted once at the end; until now the rows moved to other places every second
- **Items:** the prices are ready sooner after a scan and need far less memory for it
- The other tables and the sniper window do far less work each time they refresh

## 1.260.0

- **Picks:** the Profit % now counts what does not sell. A craft sold per auction is planned at only as many units as are each expected to bring your minimum profit once the unsold ones and their deposits are counted, so a thin profit is no longer planned at a large batch. When not even one unit brings it, it is no pick, and the item's tooltip says so. Stackable items, a number you set and plans you froze or started keep their units
- **Picks, item tooltips:** when others go under your price within 30 minutes of your post, or you cancel it within that time, the item is marked for 3 days. Its Confidence then counts everyone near the cheapest price as cheaper than you, and it gets no price while more of them stand there than buyers come. The tooltip says why: "others answer your price within minutes, seen 2h ago (counted until 12/26 14:00)". It is read from your own listings only and asks the Auction House for nothing
- **Every tab:** right-click a marked item > "Forget: answered within minutes" drops the mark
- Internal: the analysis script outside the game counts the mark as well

## 1.259.5

- Internal: the analysis script outside the game can measure how often listings sold against what "Conf." said

## 1.259.1

- **Picks:** "Conf." is now the real chance that a pick sells at the price it tells you to list at, in the hours of its listing. It takes the place of "Sells" and of the old "Conf.", which only said how far the numbers could be trusted. Under 50% the tooltip says what lowers it the most
- **Picks:** the price to list at is the one that brings the most for its chance to sell, no longer always one copper under the cheapest. It is never under what a unit cost you
- **Picks:** what hardly sells is no pick any more. Under 15% the item's tooltip says "no fair chance to sell: 5% at 49g 89s 97c"
- **Picks:** the plan counts the chance to sell more than before: 1g at 90% stands before 50g at 10%, and of two picks about as sure the one with the higher profit comes first. Expect other picks and a lower Expected than before. Plans you froze or accepted keep what they showed
- **Item tooltips:** hold Shift to see at which price to list what you hold, one line each for 2, 8 and 24 hours with its Confidence, the real chance that it sells in that time ("8h: 1g 11s 95c (69% Conf.)"). It never goes under "Sell at least", and it says so when the market leaves no price that pays or none with a fair chance. While 8 hours are under 50%, a grey line says what lowers the Confidence the most, like few buyers or sellers who answer faster than buyers come. A grey price line means the longer listing is not worth its deposit. These lines take the place of the grey explanations Shift showed before

## 1.257.0

- **Buying, Selling:** a click on a row shows its listings and price almost at once. Forever Free Market used to wait nearly a second after the Auction House had answered
- **Cancelling:** the Undercut scan is a little faster too
- Internal: two clocks no longer run while nothing needs them, and the check of the plan's flips has a file of its own

## 1.256.1

- **Item tooltips:** green, blue and epic weapons and armor show what disenchanting gives, "Disenchant: about 7s 40c (estimate)", once one of your characters is an enchanter. Soulbound pieces and quest rewards have the line too, so you can choose between a vendor and disenchanting. It is green when disenchanting gives more than the piece brings otherwise. Hold Shift to see which materials it can give. The chances are those of Classic, nobody has measured them on Forever yet
- **Settings > Tooltips:** "Show disenchant value" shows the line without an enchanter too (off by default)
- **Sell at least and Level up:** with an enchanter, a piece of gear counts at what disenchanting gives when that is more than a vendor pays, and the tooltip says so. Without one nothing changes

## 1.255.1

- Internal: the measured chance that a listing sells within 2, 8 or 24 hours is worked out, from now on also with each day's buyers and answers to a price; no window shows it yet
- Internal: your listings that others undercut or you cancelled within 30 minutes are noted, to measure how fast a price is answered
- Internal: the code of the daily and monthly price history lines has a file of its own

## 1.254.0

- **Profession window:** "To Craft" shows for every recipe as soon as you open the window, enchants and recipes you just learned included, without opening the marketplace first. "no price yet" is gone: a material without a price is named ("no price for Strange Dust")
- **Profession window:** "Profit" shows only for what you can sell on the Auction House. Enchants and soulbound items have "To Craft" alone, and an item nobody has listed yet says "never seen on the AH"

## 1.253.4

- **Selling, Buying, Cancelling:** the message under the list is a little larger. It is yellow when it says why the button is off and you can do something about it, for example "A vendor pays more: 1g 20s 0c per unit after the 5% cut." White means it is only for a moment, orange is a warning, and how old a price is stays grey. A message too long for the larger size keeps the size it had

## 1.253.3

- **Picks, Materials:** a craft pick's tooltip shows what you have and what you need of each material, "80/80" or "17/20", what to do about the rest ("craft 3", "buy 9 at Edna Mullby") and how many crafts it is enough for. The first line gives the answer: "You can make 8 of 10 now. Missing: 9 Salt (Edna Mullby, Trade District)"
- **Picks, What to do:** a new part of the tooltip lists every step, with the finished ones ticked and an arrow at the next: buy, take from the mailbox, craft the materials, place your station, craft, list. The row itself shows only the next step and what follows
- **Picks, Amount:** when the Auction House has a material for fewer crafts than planned, the plan first pays more for it as long as the pick still meets your Profit setting. Only then the amount falls, for example from 10 to 7, and it rises again when enough is listed. A number you typed yourself stays. The long red warning is now one short line that names the material
- **Craft queue:** the hint on a pick names the materials the click adds too

## 1.252.6

- Internal: the check that no text runs past its window's edge covers the "Are you sure?" window of Selling's Check price too

## 1.252.5

- **Picks:** "You don't have enough gold for this plan!" no longer shows when your gold is enough and the plan only needs more than the budget you set. An orange line says so now: "Over the budget's scope: Using 88% of your gold (80% planned)". The red line stays for a plan that needs more than all your gold
- Internal: a sentence of 1.248.6 below says more exactly how much time a new plan saves

## 1.252.4

- **Cancel a computing:** "Computing..." has a Cancel button under "Started by". A click stops it at once and the table is as it was before: the same rows, plan, amounts and progress. It does not start again by itself: Refresh glows and its tooltip says why, a click on it computes everything. What you buy, craft, post or take from the mail meanwhile still counts in your plan. A new deep scan, or a filter you change, computes again as usual
- **Upgrades, Farm and Level up** have the button too. On Upgrades the gear scored so far stays and the line at the bottom says how far it was; Farm keeps its spots and Level up its route

## 1.251.0

- **Cancelling:** what your auctions bring stands at the top right now, above Cancel undercut: "Total on AH: 317g 5s 6c (incoming 84g 17s 5c)". Incoming is the money of your sold auctions until you open your mailbox; hover the text to see how much of it is in your mailbox already. The footer keeps the counts, without the gold
- **Buying:** "Total" is as large as the numbers in the "Up to" boxes. The price per unit stays small behind it; when both don't fit, hover the total to see it
- **Profession window:** the cart under the favorite star is gone. "To Craft" and "Profit" stay as they are

## 1.250.0

- **Row tooltips:** the long list of blue lines about what each click does is gone from the bottom of every row's tooltip, on the marketplace's tabs and on Buying, Selling and Cancelling. One line stands there now: "Hold Shift to show details". While you hold Shift over the row, the list is back in its place, and the tooltip shows every section as before
- **Settings > Tooltips:** Shift lists the clicks also with "Show full tooltip while holding Shift" off, only the unticked sections stay away then. With "Click hints" off the new line is gone too

## 1.249.4

- **Picks:** a plan never asks one character for two different crafting stations any more, also not for picks you accepted, froze, added or set. Crafting stations share a cooldown of 1 hour, so such a pick now waits at the top of "Also good, but out of scope". It stays yours: its number, its progress, the materials you bought for it and the gold it still needs are kept, and another pick can use its place in the plan
- **Picks:** a pick that waits says from when you can make it, in its row and its tooltip: "Later: needs a Tanning Rack, at the earliest 1 hour after you place the Sewing Machine (picks #4 and #5)", and once that one is placed "Later: needs a Tanning Rack, from 23:31 (in 57 min)". The minutes run on their own. A Tanning Rack someone else placed works at once
- **Picks:** when the hour is over and the picks of the first station are done, the pick that waited is back in the plan by itself
- **Picks:** which station comes first: the one you placed, else the one whose accepted picks bring more together. It stays the same from plan to plan

## 1.248.6

- **Speed:** changing a filter, buying, reading your mail or crafting no longer makes the marketplace compute every tab again. After the first look of a session only the plan is made new, in about half the time. Until now the AddOn asked the game for the same few thousand items each time, because the game forgets them within seconds
- **Craft, Learn:** a deposit or a required level that was missing on some rows can now appear, because the game's answer is kept
- **Speed:** the short freeze about 40 seconds after every login is gone: the AddOn's first look at what you hold for the Profit tab is spread over many frames. It and the check of your equipped gear never run in a fight, they wait for its end

## 1.248.2

- Internal: the analysis tool outside the game measures the waits and sizes of a commodity's Dip flips again on new days

## 1.248.1

- **Craft, Learn, Level up:** Shift+LMB on a craft now asks how many **items to make** and sends all the materials you still need for them to the sniper, the same as "Snipe materials..." in the row's menu. Until now it asked for a number of units of one material. The same goes for a craft on Items, Favorites, the Watchlist and Ignored, and Shift+RMB does it with the counts from 0. When there is nothing to send, the small window stays open and says why
- **Level up:** that window starts with the number of items the route makes there
- **Sniper:** the small window that asks for a number has an X, and the chat line says what the materials are for: "Sniping 3 materials for 5 Warbear Harness"
- **Settings > General > At the Auction House:** "Right-click an item while the AH is open" chooses where an item you right-click in your bags goes: into Selling, as now, or into Blizzard's own Sell page

## 1.247.2

- Internal: a test counts how often the AddOn works in the background, so a later version cannot get slower unnoticed

## 1.247.1

- **Picks:** the red note on an accepted or frozen pick ("only 28 of 40 listed at its price") counts what the pick still has to buy now, the same number Buying shows. It goes at once when all is bought, takes your purchases off the listings too, and follows a newer search of the item. Until now it kept the numbers of the last plan, so it could say that too few are listed of a material you had already bought
- **Picks:** when several picks need the same material from a vendor, each says how many to buy for all of them: "buy 9 Salt (18 with pick #3)". When what you bought went to another pick first, both picks say so in their tooltips, and the step reads "buy 9 more Salt (9 went to pick #3)"
- **Picks:** units of a vendor's material in your bags that no pick has are used before a pick asks you to buy more
- **What you paid:** two purchases of the same item within a few minutes that both cost less than their quotes now each get the price from their own mail

## 1.247.0

- **Selling:** a right-click on an item in your bags at the Auction House now always opens Selling with the item selected and its price checked, also when one of Blizzard's own pages showed. Until now Blizzard's Sell page stayed in front then, with a price made from what a vendor pays. It still opens for items Selling can't list, when Selling is switched off, and for an item you drag onto it
- **Selling:** when the price it filled in is less than the item cost you, the button now reads **Check price** and a click posts nothing; the line beside it and the button's tooltip say what it cost you and what you would lose. Change the price and Post is back, or right-click the button to sell at that price anyway: a small window asks once more. A price you type yourself is never asked about
- **Selling:** an item whose cost is not known is checked the same way when the price is under half of its usual price
- **Settings > Marketplace:** "Check price before selling at a loss", on by default

## 1.246.1

- **Dip flips:** the chances and hours of a commodity's Dip now go by how many hours of buyers are listed before yours in seven steps instead of two, and by whether its price was already sliding the day before. They were measured on 1,055 Dips. A commodity over 1g has lower chances of its own. Items stay as they were
- **Dip flips:** a commodity's Dip now buys up to two listings' worth when its price was not sliding before and at most 8 hours of buyers are left before yours. In the measurements the second one paid too (+13%). Your gold, your limits and an amount you set still come first
- **Picks:** units of a Dip you already hold wait by all the cheaper units listed before yours. Until now the ones a new Dip would buy were left out, so the hours could be too few and the chance too high
- **Picks:** a Dip's tooltip says where its amount comes from: "two batches: a short wait and no slide before it", or "one batch: 6% of the buyers of 8h"

## 1.245.20

- **First login:** the chat line with the keys of the marketplace and the sniper window now comes after the two default keys were given, so it names them. Until now a new player's first line said to type `/ffm`
- **Marketplace:** a command that opens a tab, such as `/ffm upgrades`, computes that tab at once also when the window is already open on another one
- **Farm:** when Questie is installed but its data cannot be read, the empty tab says so. Until now it said that Questie was still reading, for as long as you waited
- **Farm:** your skinning skill is known without ForeverArtisan's Skinning module too, from the game's own profession list
- **Tour:** when you skip the first scan, the next step no longer says that one was made
- **Game in other languages:** the reputation a vendor asks for is read in German, French, Spanish, Russian and Portuguese, and on a German client kills are also counted from the experience message
- **Questie:** its database is read the way its newest version offers it. An older Questie works as before
- Internal: item tooltips are marked without writing to the game's own tooltip, and Farm's reads of Questie are in a file of their own

## 1.245.18

- **Upgrades:** in the window that buys a listing, Buy comes back by itself within a second when a purchase of another listing has ended. Until now it could stay grey without a reason. While it waits for that purchase, the window says so
- **Your sales:** when you post the same stackable item twice within 25 minutes, or on two characters, and only one of the two expires, the other one keeps its sales. Until now the expired units could be taken off the post that had sold out, so Picks counted too few of your sales

## 1.245.17

- **Picks:** when you hold cheap units of an item, its pick no longer adds as many new ones as fit just because yours earn well. If one more unit earns less than the deposit of an 8 hour listing, the pick now makes or buys new ones only up to half of what it would list, and still lists all of yours. Until now the extra units lowered what the pick earned
- Internal: the plan log no longer keeps the same plan twice after a `/reload`

## 1.245.16

- **Profit:** auctions that expired unsold stay in Real losses with their lost deposit for as long as your posts are kept. Until now they disappeared from every day and week older than about 10 days. Those that are already gone cannot be brought back
- **Gold of your other characters:** a character now shows the gold it logged out with, on Profit, in `/ffm chars` and in Picks with Gold of all characters. Until now it could be the gold it had when it logged in

## 1.245.14

- **Profit:** when you cancel or buy an auction right after you posted one, before the Auction House has answered the post, the post keeps the deposit the game quoted for it. Until now that deposit was lost and had to be estimated
- **Your posts:** once your post log is full (10,000 posts, after months of play), every post is still matched to its auction. Without this fix, one post in about 100 would have lost its match and could have counted as sold out when it was not

## 1.245.13

- **What you paid:** a stackable item bought at the Auction House counts at the gold the game really took. When somebody lists cheaper units in the moment before your purchase goes through, the game takes less than the price you confirmed, and only the mail with the items says so. Now that mail sets the purchase: your average cost, Sell at least and Bought on Profit follow it. Until now they stayed at the price you confirmed. Purchases whose mail you had already read stay as they are

## 1.245.11

- **Picks:** a pick whose amount you change after you bought its materials shows the right Invest beside a frozen pick you lowered or raised. Until now some of the units you had bought for the pick itself counted as units you already had, so its Invest was too low, down to 0. What is still to buy was right and stays the same

## 1.245.9 (replaces 1.244.1)

- **Buying and Cancelling:** Check all, Undercut scan and the price check of flips no longer stand still for up to minutes at a quiet Auction House. It happened after a background check the game did nothing with: the next one then waited as long as the Auction House had been idle before

## 1.245.8

- **Prices:** very expensive items get the right average price for a day. When a day's scans of an item added up to more than 429,496g, for example 60,000g seen ten times, the day's average came out far too low, and the usual price and the price graph with it. Days already saved with a wrong average stay as they are

## 1.245.7

- **Buying:** a piece of gear that is listed only as "of the ..." variants gets its price also when no scan has seen its variants yet. Until now its row said "The AH did not answer the check of this item", and Refresh did not help
- **Buying:** a stackable item whose gold leaves only in the last 2 seconds of the 15 second wait counts as bought and is in the purchase log. Until now the bar said "No answer from the AH", and your picks and Profit did not know of the purchase

## 1.245.6

- **Selling:** when another seller is at exactly the price of your own cheapest auction, List at is now that same price. Until now it went 1c lower, under your own auction, and each new post went another copper down. When somebody is really cheaper than you, List at is 1c under them as before

## 1.245.5

- **Picks:** a pick to list items you hold keeps its count after a `/reload` or a new login. When you had posted its units within the same minute the plan was made, "20/20" fell back to "0/20", and the pick stayed in every new plan
- **Picks:** an item's buyers are called "estimated from older records" only when they are. Until now an item nobody had touched for a while could be called that for a few hours, which lowered the confidence of its first batch

## 1.245.1

- New: Forever Free Market reads the prices of a second AddOn, **Forever Free Market [Market Data]**, when you have it. It is not out yet. It brings the last week of prices for every Auction House, from Blizzard's Battle.net API, so a new player has prices, usual prices, Craft's week and picks at his first login and flips after his first scan, without days of scans
- Your own scans, searches and records always count first, and the prices of Market Data show their age like a scan's
- Your first scan tells which Auction House is yours. Nothing is guessed: until then Market Data is not used
- `/ffm debug market` and Settings > About say whether Market Data is used, and if not, why

## 1.244.1

- **Buying, Selling and Cancelling:** a click on a button that looks enabled now always does something: it goes to the Auction House, or the tab tells you why not. Until now some clicks were lost without a word
- **Selling:** Post turns grey the moment the Auction House is busy, and a click that lands just then says "The AH was busy this instant: click again."
- **Selling:** a double click on Post no longer answers the button's own question. "Post at X?", Confirm and the next item's Post take a click only after half a second, and the game's warning is shown beside Confirm
- **Selling:** your auctions are no longer read in the background while you are listing items, so Post stays ready
- **Cancelling:** quick clicks on several auctions no longer cost each other. The game keeps one click while it is busy, so the next one asks you to click again in a moment
- When the game does not take a click on Post or Cancel, the tab says so at once and you can click again
- Waits show how many seconds they last at most, and end as soon as the outcome is known. After a purchase without an answer that is 30 seconds, no longer 60
- **Buying:** a search the Auction House does not answer says "The AH did not answer: press Search again."
- Background price checks leave the Auction House free for your clicks at least half of the time, so Undercut scan and Check all take a little longer
- **Cancelling:** the buttons no longer stay grey for the whole visit when Auctionator's own scan never gets an answer

## 1.242.3

- "Checked 2m ago" now counts from the moment the Auction House was asked, not from when its answer was read. A list from before your purchase, post or cancel is drawn pale and says so, and a new one is asked for at once
- **Buying:** the units you just bought are no longer listed again for a moment after a purchase
- **Cancelling:** Cancel undercut acts only on what the Auction House said in the last 5 minutes (an hour until now). An older "Yes" is grey with its age, the button counts it apart, "Cancel undercut (2, 1 old)", and an Undercut scan makes it count again. The row's own icon still cancels it
- **Cancelling:** when somebody bids again between your two clicks on an auction with a bid, the second click tells you the new charge and cancels nothing. Click once more to accept it
- **Cancelling:** when the Auction House does not send all of your auctions, the running ones it left out no longer disappear and no longer count as sold in Profit
- A price check the game dropped goes out again at once, no longer after 3 seconds, and two checks of one item at the same time no longer lose one of them

## 1.241.4

- When you cancel only some of the pieces you posted together, the ones still up no longer count as not sold at once. Picks learns from such a listing only when all of it is over, so it no longer takes an item for a slow seller because you took a few pieces down

## 1.241.1

- Internal: a note for the developers, nothing changes in the game

## 1.241.0

- Picks: when an amount you set takes the plan over its budget, the plan's last picks now make room for it: they go to "Also good, but out of scope" until the rest fits, with a note that says for what. Your frozen and accepted picks and those with your own amount stay. Lower or reset the amount, and the picks that fit come back. The same happens for a pick you add, freeze from out of scope or give a new target
- Picks: an amount is red for the budget only while your own picks alone need more than it, and light blue again as soon as they fit. Until now it could stay red although the plan fitted
- Picks: "Also good, but out of scope" lists good picks however few picks the plan has. One big pick in the plan no longer makes most of them disappear

## 1.240.2

- **Selling** no longer waits for the Auction House after a click on Post: the next row is selected at once and every row can be clicked. The bar says "Sent", and "Posted" once the units have left your bags. It no longer says "Failed to post" of units that went up all the same, which made the next click post more of them
- **Cancelling** no longer says "Failed to cancel" of a cancel that went through. A cancel without an answer keeps its dots, your auctions are read again, and the row then shows what is true, also when you closed the Auction House right after the click
- An auction cancelled just before you closed the Auction House no longer counts as sold in Profit
- **Buying:** a purchase the Auction House answers very late no longer makes you buy two when you need one: Buy tries the same auction again before a cheaper one
- **Buying:** a purchase in the game's own window no longer counts as one of Buying's that never got an answer

## 1.239.3

- Your saved data stays small enough for the game to load. The game loads nothing at all of a file with too many values, which players with several big realms could reach. From 90% of that limit on the AddOn now drops the oldest market data by itself, first that of realms you are not logged in on. Your own posts, sales, purchases, Profit history, lists and settings are never dropped
- `/ffm status` and Settings > About show how full the file is. From 70% on a chat line at login says so, at most once a week
- Should the game ever not load your saved data, the AddOn says so at login and names the two files to copy before you log out

## 1.238.1

- Internal: this changelog has a section for each version again, nothing changes in the game

## 1.238.0

- The tour (`/ffm tour`): the window a step explains comes to the front and goes grey except for the part the step is about, so no tooltip covers the tour's text any more
- The sniper pauses during its part of the tour and buys nothing. It goes on by itself afterwards
- An empty list shows an example row while the tour explains the rows

## 1.237.0

First release on CurseForge. It needs ForeverArtisan, which the CurseForge app installs with it.

- Records the Auction House while you have it open: a full scan by itself when you open it and every 15 minutes after that. From these scans it works out what sells, how fast and at which price on your realm
- **The marketplace** (`U` or `/ffm`):
  - Picks: a plan for your gold, step by step: what to craft, flip, buy from vendors or list from your bags
  - Craft, Flip and Learn: what your recipes earn, what to buy and list again, and which recipes are worth learning
  - Farm and Upgrades: where to farm, and gear on the Auction House that beats what you wear
  - Profit and Items: what the Auction House earned you, and the prices of every item with their history
- **Buying, Selling and Cancelling** in the Auction House window: buy with live prices, post what you hold, and see and cancel the auctions somebody undercut
- **The sniper** (`Y`) searches your items over and over. While its window is open at the Auction House, one step of the mouse wheel buys an offer at or under your price, never above it and never more than its budget. Read its section in the README before you use it
- **Item tooltips** say what your units cost you, the least to sell one for, how many of them sold and what crafting one costs now. Price watches tell you when an item drops to a price or rises to one
- **Shared market data:** a dialog after your first login offers a deal: share the prices your scans see and get those of all players on your realm and faction, or neither. Nothing is sent or received before you say yes, and "Share market data" in the settings changes your answer at any time. This version sends only its version number; a later one that sends more says so in its changelog. Your character's name is on every message. What is sent and what never is: "Shared market data" in the README
- The first plan needs about two hours of scans. `/ffm tour` shows you around, `/ffm help` explains everything
- Optional: Auctionator, Pawn (for Upgrades), Questie (for Farm), TomTom and Forever Craft Queue
- Settings: `/ffm options`
