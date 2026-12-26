# Changelog: Forever Free Market

## 1.237.2

- The guided tour (`/ffm tour`) is easier to follow: the window a step explains comes to the front and goes grey but for the part explained, and no tooltip covers the text any more
- The sniper is paused while the tour explains it, so the mouse wheel buys nothing meanwhile. It goes on by itself afterwards
- The step about rows shows an example row while your list is still empty

## 1.236.3

- An auction you cancelled while Forever Free Market was off no longer counts as sold. Your next visit to the mailbox decides: without its sale mail, Picks takes it as not sold. Batches of the last days that were counted wrong are corrected too

## 1.236.2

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
- **Shared market data:** the copies of all players on your realm and faction talk over a hidden channel. This is always on and has no setting. This version sends only its version number; a later one that sends more says so in its changelog. Your character's name is on every message. What is sent and what never is: "Shared market data" in the README
- The first plan needs about two hours of scans. `/ffm tour` shows you around, `/ffm help` explains everything
- Optional: Auctionator, Pawn (for Upgrades), Questie (for Farm), TomTom and Forever Craft Queue
- Settings: `/ffm options`
